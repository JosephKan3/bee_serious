--[[
  robot_world.lua — the REAL-HARDWARE world backend for core/ (the drop-in
  core/world/interface.md promises next to sim/world/fake_world.lua).

  Strategy: wrap, don't rewrite. Every hardware-touching method delegates to
  the legacy function that is already proven on the in-game robot
  (legacy/bee_keeper_manager.lua + bee_keeper_nav.lua, deployed in the
  robot's home), then refreshes the ctx.state shapes the core/ nodes and
  guards read. That keeps the node graph's decisions separate from I/O
  (the rewrite's whole point) without re-deriving hardware quirks the
  legacy code already learned the hard way (product slots 3..N, honeydew
  drawer side, per-slot inventory_controller costs, ...).

  Coverage (v1, 2026-11-28):
    REAL   initializeInventory, scanAllStorage, visitAllApiaries,
           getNavPosition, extractInputOutputBees, depositToStorage,
           scanNewBees, refuelFromHoneyBarrel, consolidateCargo,
           restockFromStorage, needCharge, chargeAtHome
    REAL   traitmax climb (T7 / Climb / S1): T7 = legacy traitmaxTarget
           logic; c0 = legacy buildSchedulerState over the merged
           storage+cargo census (so core's s1_scheduler_core picks the job);
           fetchJobParents + enqueueBreedingJob talk to the hardware.
    REAL   perfect-bee loop (core/nodes/pb.lua) and spread loop S2
           (core/nodes/s2.lua), both from cargo + storage-cache pools
    STUB   rainbow/species modes:
           returns "mc_todo:<name>", records the call in
           ctx.state.mcTodo, and does NOTHING to the world. A probe run
           therefore can never load an apiary or trash a bee by accident.
           Port these one at a time, each verified in-game with
           tools/world/dumpstate.lua before/after.

  Dependencies are injected (opts) so this file is testable off-hardware
  with fakes; mc/run.lua wires the real ones.
--]]

local M = {}
local SC = require("mc.world.storage_cache")
local PBC = require("core.nodes.pb_core")
local Stage = require("mc.stage")
-- every mc/run start: drop any os.sleep wrapper an older build left behind
-- (it pinned a whole previous run in memory; see timing.resetSleep)
pcall(function() require("mc.world.timing").resetSleep() end)
local S1C = require("core.nodes.s1_scheduler_core")

-- --------------------------------------------------------------------- --
-- cargo snapshot helpers
-- --------------------------------------------------------------------- --

-- MEMORY: OC hands back each bee's genome as nested tables, every species
-- entry with a dozen fields; the storage cache holds ~250 of them and the
-- robot (2 MB) ran out of RAM. Keep only what the code reads: item fields,
-- isAnalyzed, and per allele the traits (species trimmed to name/uid).
local KEEP_TRAITS = {
  species = true, fertility = true, speed = true, lifespan = true, flowering = true,
  flowerProvider = true, temperatureTolerance = true, humidityTolerance = true, nocturnal = true,
  tolerantFlyer = true, caveDwelling = true, effect = true, territory = true,
}
local function trimAllele(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k in pairs(KEEP_TRAITS) do
    local v = t[k]
    if k == "species" and type(v) == "table" then v = { name = v.name, uid = v.uid } end
    o[k] = v
  end
  return o
end
local function compactStack(st)
  if not st or st.name == nil then return st end
  local c = {}
  for k, v in pairs(st) do
    if k ~= "individual" and type(v) ~= "table" then c[k] = v end -- item fields (all scalars)
  end
  local ind = st.individual
  if ind then
    c.individual = { isAnalyzed = ind.isAnalyzed, displayName = ind.displayName,
                     active = trimAllele(ind.active), inactive = trimAllele(ind.inactive) }
  end
  return c
end
M._compactStack = compactStack

local function isHoney(stack)
  if not stack then return false end
  local n = (stack.name or ""):lower()
  return n:find("honey") ~= nil
end
-- honey the robot can feed itself with (drops, honeydew), never a comb:
-- harvested honey is HELD, not ejected (user 2026-12-02, Molly)
local function isHoneyFood(stack)
  if not stack then return false end
  local s = ((stack.name or "") .. " " .. (stack.label or "")):lower()
  if s:find("comb", 1, true) then return false end
  return s:find("honeydew", 1, true) ~= nil or s:find("honeydrop", 1, true) ~= nil
    or s:find("honey drop", 1, true) ~= nil
end
M._isHoneyFood = isHoneyFood

-- Re-reads the robot's whole inventory, one inventory_controller call per
-- slot (no batch read exists on this hardware). Mirrors the shape the
-- core/ guards expect: ctx.state.cargo = { [slot] = stack-or-nil },
-- ctx.state.cargoSize, ctx.state.honeyCount.
local function readCargo(ctx)
  local w = ctx.world
  local size = w.robotLib.inventorySize()
  local cargo, honey = {}, 0
  -- content memo: a slot whose stack is unchanged (genome signature + size)
  -- keeps its old table, so the per-stack derived data and the record list
  -- are reused; cargoGen only moves when the contents actually changed
  local prev, prevSig, sigs, changed = ctx.state.cargo or {}, w._cargoSig or {}, {}, false
  for slot = 1, size do
    local stack = compactStack(w.ic.getStackInInternalSlot(slot))
    if stack then
      local sig = (SC.signature(stack) or "") .. "#" .. tostring(stack.size)
      sigs[slot] = sig
      if prevSig[slot] ~= sig then changed = true elseif prev[slot] then stack = prev[slot] end
    elseif prevSig[slot] then
      changed = true
    end
    if stack and slot == w.config.honeySlot and isHoney(stack) then
      honey = honey + (stack.size or 0)
    elseif stack then
      cargo[slot] = stack
    end
  end
  ctx.state.cargo = cargo
  -- generation counter for the record memo: tostring(table) is an address,
  -- which Lua REUSES after GC, so a fresh read could look unchanged
  -- (in-game the robot loaded the wrong bees from stale slot records)
  w._cargoSig = sigs
  if changed or not ctx.state.cargoGen then ctx.state.cargoGen = (ctx.state.cargoGen or 0) + 1 end
  -- the honey slot is not usable cargo space, so it doesn't count
  ctx.state.cargoSize = size - (w.config.honeySlot and 1 or 0)
  ctx.state.honeyCount = honey
  w.stats.slotQueries = w.stats.slotQueries + size
  return size
end
M.readCargo = readCargo

local function bump(ctx, key)
  ctx.state.mcCalls = ctx.state.mcCalls or {}
  ctx.state.mcCalls[key] = (ctx.state.mcCalls[key] or 0) + 1
end


-- --------------------------------------------------------------------- --
-- storage cache (mc/world/storage_cache.lua): when enabled (opts.storageCache),
-- every storage read/write goes through one in-memory slot map instead of
-- legacy's re-read-the-whole-chest-per-bee calls. Legacy's census fields
-- (config._bankCensus & co.) are refreshed FROM the map so legacy planning
-- code that reads them stays consistent.
-- --------------------------------------------------------------------- --

-- Legacy classifyBee semantics (bee_keeper_manager.lua classifyBee), from
-- the functions legacy exports.
local function legacyClassify(w)
  local L, Cfg = w.legacy, w.traitCfg
  return function(stack)
    local ind = L.readIndividual and L.readIndividual(stack)
    if not (ind and ind.active and ind.active.species and ind.inactive and ind.inactive.species) then
      return nil
    end
    local n = (stack.name or ""):lower()
    local role = (n:find("princess") or n:find("queen")) and "princess" or (n:find("drone") and "drone" or nil)
    if not role then return nil end
    local a, i = Cfg.speciesKey(ind.active.species), Cfg.speciesKey(ind.inactive.species)
    return { species = a, role = role, pure = (a == i), alleles = { [a] = true, [i] = true }, size = stack.size or 1 }
  end
end

local function storage(ctx)
  local w = ctx.world
  if not w.storageCache then return nil end
  if not w._store then
    local down = w.sides.down
    w._store = SC.new({
      stores = w.legacy.storagePositions(w.config),
      io = {
        gotoXZ = function(x, z) return w.nav.gotoXZ(x, z) end,
        size = function() return w.ic.getInventorySize(down) end,
        get = function(s) return compactStack(w.ic.getStackInSlot(down, s)) end,
        drop = function(s) return w.ic.dropIntoSlot(down, s) end,
        suck = function(s, n) return w.ic.suckFromSlot(down, s, n) end,
        select = function(s) return w.robotLib.select(s) end,
        cargoGet = function(s) return compactStack(w.ic.getStackInInternalSlot(s)) end,
      },
      classify = w.classify or legacyClassify(w),
      isBank = function(i) return w.legacy.isBankStore and w.legacy.isBankStore(w.config, i) or false end,
      log = print,
    })
  end
  return w._store
end
M._storage = storage

-- push the map's census into legacy's cached fields; count the cache's
-- chest reads into the run's slotQueries stat
local function syncFromCache(ctx, st)
  local w = ctx.world
  local cen = st:census()
  w.config._bankCensus = cen.summary
  w.config._bankConvertible = cen.convertible
  w.config._bankConvertibleDrones = cen.convertibleDrones
  w.config._bankSlotsByKey = cen.slotsByKey
  w.stats.slotQueries = w.stats.slotQueries + (st.stats.reads - (w._storeReadsCounted or 0))
  w._storeReadsCounted = st.stats.reads
  return cen
end

local function censusKeys(bee)
  if bee.role == "princess" and bee.pure then return { "P:" .. bee.species } end
  if bee.role == "drone" and bee.pure then return { "D:" .. bee.species } end
  local k, pre = {}, bee.role == "princess" and "V:" or "W:"
  for a in pairs(bee.alleles) do k[#k + 1] = pre .. a end
  return k
end

-- Which stores a bee should try, in order. No bank store configured (the
-- test pen): all stores in configured order. With bank stores (legacy
-- depositBeesAcrossStores): a PURE bee whose species is still short of its
-- reserve in the bank goes bank-first; everything else only to working
-- stores. A bank-routed bee that doesn't fit spills into working stores.
local function depositOrder(st, bee, bankRoom)
  local bank, work = {}, {}
  for i = 1, #st.stores do
    if st.isBank(i) then bank[#bank + 1] = i else work[#work + 1] = i end
  end
  if #bank == 0 then return nil end
  -- BANK CHEST (user, 2026-11-29): only M.syncBankChest puts bees in the
  -- bank, in its princess + drones rows; every deposit goes to working stores
  return work
end

-- legacy offloadSurplus's policy (only under cargo pressure; keep the job's
-- parents, residentPrincessTarget princesses and the biggest
-- workingDroneStacks drone stacks; deposit the rest), with the deposit done
-- through the cache. Returns stacks deposited, stacks left in cargo.
local function offloadWithCache(ctx, st)
  local w = ctx.world
  local cfg, L = w.config, w.legacy
  if L.cargoFreeSlots(cfg) >= (cfg.extractReserve or 3) then return 0, 0 end
  local protect = {}
  local spec = ctx.state.currentJobSpec
  if spec then
    for _, k in ipairs({ spec.pKey, spec.pAltKey, spec.dKey, spec.dAltKey }) do
      if k then protect[k] = true end
    end
  end
  local princesses, drones = {}, {}
  for _, cslot in ipairs(cfg.workingSlots) do
    if cslot ~= cfg.honeySlot then
      local stack = w.ic.getStackInInternalSlot(cslot)
      local bee = stack and st.classify(stack)
      if bee then
        local prot = false
        for _, k in ipairs(censusKeys(bee)) do if protect[k] then prot = true end end
        local rec = { slot = cslot, size = bee.size, protected = prot, bee = bee }
        if bee.role == "princess" then princesses[#princesses + 1] = rec else drones[#drones + 1] = rec end
      end
    end
  end
  local function keepRank(x, y)
    if x.protected ~= y.protected then return x.protected end
    if x.size ~= y.size then return x.size > y.size end
    return x.slot < y.slot
  end
  table.sort(princesses, keepRank)
  table.sort(drones, keepRank)
  -- cfg.residentPrincesses overrides legacy's target (tools: 0 = offload all)
  local keepP = cfg.residentPrincesses or L.residentPrincessTarget(cfg)
  local keepD = cfg.workingDroneStacks or 4
  local toDeposit = {}
  for i, p in ipairs(princesses) do if i > keepP then toDeposit[#toDeposit + 1] = p end end
  for i, d in ipairs(drones) do if i > keepD then toDeposit[#toDeposit + 1] = d end end
  if #toDeposit == 0 then return 0, 0 end

  -- bank reserve room per pure key, from the map (only used with bank stores)
  local gb = cfg.genebank or {}
  local minP, minD = gb.minPrincesses or 1, gb.minDrones or 8
  local bankRoom = {}
  for key, list in pairs(st:census().slotsByKey) do
    local kind = key:sub(1, 2)
    if kind == "P:" or kind == "D:" then
      local have = 0
      for _, e in ipairs(list) do
        if e.bank then have = have + ((st.stores[e.pos].slots[e.slot] or {}).size or 0) end
      end
      bankRoom[key] = (kind == "P:" and minP or minD) - have
    end
  end
  for _, e in ipairs(toDeposit) do
    local key = e.bee.pure and ((e.bee.role == "princess" and "P:" or "D:") .. e.bee.species)
    if key and bankRoom[key] == nil then bankRoom[key] = (e.bee.role == "princess") and minP or minD end
  end

  local dropped, left = 0, {}
  for _, e in ipairs(toDeposit) do
    local moved = st:deposit(e.slot, depositOrder(st, e.bee, bankRoom))
    if moved > 0 then dropped = dropped + 1 end
    local rest = w.ic.getStackInInternalSlot(e.slot)
    if rest and rest.name then
      left[#left + 1] = string.format("s%d:%s x%d", e.slot, tostring(rest.label), rest.size or 0)
    end
  end
  if #left > 0 then
    print(string.format("[storage full] %d stack(s) had no room in any store (kept in cargo): %s",
      #left, table.concat(left, ", ")))
  end
  return dropped, #left
end

-- --------------------------------------------------------------------- --
-- REAL methods
-- --------------------------------------------------------------------- --

function M.initializeInventory(ctx)
  bump(ctx, "initializeInventory")
  local size = readCargo(ctx)
  local n = 0
  for _ in pairs(ctx.state.cargo) do n = n + 1 end
  return string.format("cargo_read:%d/%d_honey:%d", n, size, ctx.state.honeyCount)
end

function M.scanAllStorage(ctx)
  bump(ctx, "scanAllStorage")
  local L = ctx.world.legacy
  local summary, convertible, slotsByKey
  local st = storage(ctx)
  if st then
    st:scanAll()
    local cen = syncFromCache(ctx, st)
    summary, convertible, slotsByKey = cen.summary, cen.convertible, cen.slotsByKey
  else
    summary, convertible, slotsByKey = L.scanStorageCensus(ctx.world.config)
  end
  ctx.state.storage = ctx.state.storage or {}
  ctx.state.storage.census = summary or {}
  ctx.state.storage.convertible = convertible or {}
  ctx.state.storage.slotsByKey = slotsByKey or {}
  local keys = 0
  for _ in pairs(ctx.state.storage.census) do keys = keys + 1 end
  return "storage_scanned:" .. keys .. "_species"
end

-- Harvest until a pass comes back empty (at most 4 passes). An apiary has
-- 7 output slots; offspring + combs beyond that wait in an internal
-- buffer and only drop into the output on a LATER tick, after the first
-- pass freed room. One pass left the PRINCESS behind more than once
-- in-game ("princess none" in the offspring log, then a princess sitting
-- in the output after Billy had flown off).
local function harvestFully(w, site)
  local total = w.legacy.harvestSite(w.config, site) or 0
  local n, pass = total, 1
  while n > 0 and pass < 4 do
    if os and os.sleep then os.sleep(0.25) end -- let the apiary flush its buffer
    n = w.legacy.harvestSite(w.config, site) or 0
    total, pass = total + n, pass + 1
  end
  return total
end
M._harvestFully = harvestFully

function M.visitAllApiaries(ctx)
  bump(ctx, "visitAllApiaries")
  local w = ctx.world
  local total, empty = 0, 0
  ctx.state.apiaries = ctx.state.apiaries or {}
  for _, site in ipairs(w.config.sites) do
    local n = harvestFully(w, site)
    total = total + n
    local key = site.name or (site.x .. ":" .. site.z)
    if n > 0 and ctx.state.pendingGrowQueens then ctx.state.pendingGrowQueens[key] = nil end
    if n > 0 and ctx.state.pendingPerfectQueens then ctx.state.pendingPerfectQueens[key] = nil end
    if n > 0 and ctx.state.siteJobs then ctx.state.siteJobs[key] = nil end
    ctx.state.apiaries[site.name or (site.x .. ":" .. site.z)] = { harvested = n }
    -- the robot is above it now: no queen and no pair loaded = no output
    -- expected, so round 1 doesn't fly straight back to it
    local okG, guard = pcall(w.legacy.apiaryLoadGuard, w.sides.down, site)
    if okG and guard == nil and not (ctx.state.siteJobs and ctx.state.siteJobs[key]) then
      M.markEmpty(ctx, site, 0)
      empty = empty + 1
    end
  end
  readCargo(ctx)
  return "apiaries_visited:" .. #w.config.sites .. "_harvested:" .. total .. "_empty:" .. empty
end

function M.getNavPosition(ctx)
  return ctx.world.nav.getPos()
end

function M.extractInputOutputBees(ctx)
  bump(ctx, "extractInputOutputBees")
  local w = ctx.world
  local site = ctx.state.currentSite
  if not site then return "no_current_site" end
  -- fresh read first (ctx.state.cargo can be stale after trash/fetch steps)
  readCargo(ctx)
  -- make room first: a harvest into a full cargo leaves the offspring (the
  -- PRINCESS included) in the apiary (in-game two pure Cultivated princesses
  -- sat in the outputs for a whole run while cargo was full)
  local used = 0
  for _ in pairs(ctx.state.cargo or {}) do used = used + 1 end
  if (ctx.state.cargoSize or 0) - used < 4 then
    if w.config.discardJunkDrones then print("[harvest] making room: " .. M.discardSurplus(ctx)) end
    print("[harvest] making room: " .. M.depositToStorage(ctx))
    if not w.nav.gotoXZ(site.x, site.z) then return "nav_failed_to_apiary" end
    readCargo(ctx)
  end
  local before = {}
  for slot, st in pairs(ctx.state.cargo or {}) do before[slot] = st end
  local n = harvestFully(w, site)
  -- offspring came out: a pending grow / perfect queen at this site has returned
  local key = site.name or (site.x .. ":" .. site.z)
  if n > 0 and ctx.state.pendingGrowQueens then ctx.state.pendingGrowQueens[key] = nil end
  if n > 0 and ctx.state.pendingPerfectQueens then ctx.state.pendingPerfectQueens[key] = nil end
  -- this apiary's climb job is over: release its claim (S1C.isBusy)
  if n > 0 and ctx.state.siteJobs then ctx.state.siteJobs[key] = nil end
  readCargo(ctx)
  -- remember which cargo slots got offspring, so scanNewBees can log them
  local new = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    local b = before[slot]
    if not b or b.name ~= st.name or b.label ~= st.label or SC.signature(b) ~= SC.signature(st) then new[slot] = st.size or 1
    elseif (st.size or 0) > (b.size or 0) then new[slot] = (st.size or 0) - (b.size or 0) end
  end
  ctx.state.harvestNew = { site = key, slots = new }
  return "harvested:" .. n
end

-- --------------------------------------------------------------------- --
-- COMBS (config.trashCombs, default off): Apiarist's Chests only take bees,
-- so harvested combs pile up in cargo until it is full (in-game: 7 comb
-- stacks blocked every fetch). With the toggle on they are dropped into the
-- trash block (config.trashPos, e.g. a Trash Can). Never touches a bee.
-- --------------------------------------------------------------------- --
local function isComb(stack)
  if not stack or stack.name == nil or stack.individual then return false end
  local n = ((stack.name or "") .. " " .. (stack.label or "")):lower()
  return n:find("comb", 1, true) ~= nil
end
M._isComb = isComb

-- drop these cargo slots into the trash block (config.trashPos); refuses
-- if that block isn't an inventory, so nothing is ever dropped into the world
local function toTrash(ctx, slots, what)
  local w = ctx.world
  if #slots == 0 then return 0, 0 end
  local pos = w.config.trashPos
  if not pos then return nil, "no trashPos configured" end
  if not w.nav.gotoXZ(pos.x, pos.z) then return nil, "nav_failed_to_trash" end
  local down = w.sides.down
  local size = w.ic.getInventorySize(down)
  if not size or size < 1 then
    print("[" .. what .. "] the block at trashPos is not an inventory: keeping them")
    return nil, "trash_not_an_inventory"
  end
  table.sort(slots)
  local stacks, items = 0, 0
  for _, slot in ipairs(slots) do
    local st = w.ic.getStackInInternalSlot(slot)
    w.robotLib.select(slot)
    for s = 1, size do
      if w.ic.dropIntoSlot(down, s) then
        stacks, items = stacks + 1, items + ((st and st.size) or 0)
        break
      end
    end
  end
  readCargo(ctx)
  return stacks, items
end

-- --------------------------------------------------------------------- --
-- PRODUCTS (user 2026-12-01): every non-bee item a harvest brings out
-- (combs, honeydew, jelly, pollen, ...) is EJECTED into the product dump
-- (config.productPositions, or the sites file's productPositions from the
-- setup scan: inventories whose geolyzer name is in config.productBlockNames,
-- e.g. an Iron Chest / ME Interface). What doesn't fit, or everything when
-- no dump exists, goes to the trash (config.trashCombs). Never a bee.
-- --------------------------------------------------------------------- --
local function isBeeStack(stack)
  if stack.individual then return true end
  local n = ((stack.name or "") .. " " .. (stack.label or "")):lower()
  if not n:find("bee", 1, true) then return false end
  return n:find("drone", 1, true) or n:find("princess", 1, true) or n:find("queen", 1, true)
    or n:find("larva", 1, true)
end
-- tools the robot keeps in cargo: never products (user 2026-12-02: a
-- transvector binder put into Kenny / Molly for the alveary dislocators)
local KEEP = { "[Bb]inder", "[Tt]ransvector" }
local function isKeptTool(stack)
  local s = tostring(stack.name or "") .. "|" .. tostring(stack.label or "")
  for _, pat in ipairs(KEEP) do if s:find(pat) then return true end end
  return false
end
M._isKeptTool = isKeptTool
local function isProduct(stack)
  return stack ~= nil and stack.name ~= nil and not isBeeStack(stack) and not isKeptTool(stack)
    and not isHoneyFood(stack)
end
M._isProduct = isProduct

local function productPositions(w)
  local p = w.config.productPositions or (w.config.productPos and { w.config.productPos })
  if p then return p end
  if w._productPos == nil then
    w._productPos = false
    -- the c21e413 run.lua copies don't pass the sites file's key through
    local ok, ser = pcall(require, "serialization")
    local f = ok and io and io.open and io.open(w.config.sitesFile or "/home/bee_keeper_sites.dat", "r")
    if f then
      local ok2, saved = pcall(ser.unserialize, f:read("*a"))
      f:close()
      if ok2 and type(saved) == "table" and type(saved.productPositions) == "table" then
        w._productPos = saved.productPositions
      end
    end
  end
  return w._productPos or nil
end
M._productPositions = productPositions

-- drop the cargo slots into the product dump(s); returns what is left over
local function toProducts(ctx, slots, positions)
  local w = ctx.world
  local left, moved = slots, 0
  for _, pos in ipairs(positions or productPositions(w) or {}) do
    if #left == 0 then break end
    if not w.nav.gotoXZ(pos.x, pos.z) then
      print(string.format("[products] nav failed to the product dump at %d,%d", pos.x, pos.z))
    else
      local down = w.sides.down
      local size = w.ic.getInventorySize(down)
      if size and size > 0 then
        local rest = {}
        for _, slot in ipairs(left) do
          w.robotLib.select(slot)
          local st = w.ic.getStackInInternalSlot(slot)
          local before = (st and st.size) or 0
          -- try every dump slot until this stack is gone (merges fill partly)
          for s = 1, size do
            local cur = w.ic.getStackInInternalSlot(slot)
            if not cur then break end
            w.ic.dropIntoSlot(down, s)
          end
          local after = w.ic.getStackInInternalSlot(slot)
          moved = moved + before - ((after and after.size) or 0)
          if after then rest[#rest + 1] = slot end
        end
        left = rest
      else
        print(string.format("[products] the block at %d,%d is not an inventory", pos.x, pos.z))
      end
    end
  end
  return left, moved
end
M._toProducts = toProducts

function M.trashCombs(ctx, force)
  local w = ctx.world
  if not w.config.trashCombs then return "products: kept (config.trashCombs off)" end
  readCargo(ctx)
  local honeyNote = M.keepHoney(ctx, force)
  local slots = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    if slot ~= w.config.honeySlot and isProduct(st) then slots[#slots + 1] = slot end
  end
  if #slots == 0 then return "products: none" .. honeyNote end
  -- BATCHED (2026-12-01 timing: a ~6 s trip every round for 1-2 items): the
  -- end-of-round call waits for config.productEjectStacks product stacks,
  -- unless cargo is short of room; under cargo pressure it always goes
  local used = 0
  for _ in pairs(ctx.state.cargo or {}) do used = used + 1 end
  local free = (ctx.state.cargoSize or 0) - used
  local batch = tonumber(w.config.productEjectStacks) or 3
  if not force and #slots < batch and free >= 4 then
    return string.format("products: %d stack(s) held (ejected at %d)", #slots, batch)
  end
  table.sort(slots)
  local n0 = #slots
  local left, moved = toProducts(ctx, slots)
  local msg = string.format("products: ejected %d item(s) from %d stack(s)", moved, n0 - #left)
  if #left == 0 then readCargo(ctx); return msg end
  local stacks, items = toTrash(ctx, left, "products")
  if not stacks then return msg .. "; " .. #left .. " kept: " .. tostring(items) end
  return msg .. string.format("; trashed %d stack(s), %d item(s)", stacks, items)
end
M._toTrash = toTrash

-- Harvested honey drops / honeydew: top up the honey slot, and the rest goes
-- into the honey chest (config.honeyStoragePos) once cargo needs the room or
-- on a forced (end-of-round) eject. Never into products or the trash.
function M.keepHoney(ctx, force)
  local w = ctx.world
  local hs = w.config.honeySlot
  local slots = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    if slot ~= hs and isHoneyFood(st) then slots[#slots + 1] = slot end
  end
  if #slots == 0 then return "" end
  table.sort(slots)
  local topped = 0
  if hs then
    for _, slot in ipairs(slots) do
      local before = w.ic.getStackInInternalSlot(slot)
      w.robotLib.select(slot)
      w.robotLib.transferTo(hs)
      local after = w.ic.getStackInInternalSlot(slot)
      topped = topped + ((before and before.size) or 0) - ((after and after.size) or 0)
    end
    w.robotLib.select(1)
    readCargo(ctx)
  end
  local rest = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    if slot ~= hs and isHoneyFood(st) then rest[#rest + 1] = slot end
  end
  local stored = 0
  local used = 0
  for _ in pairs(ctx.state.cargo or {}) do used = used + 1 end
  local free = (ctx.state.cargoSize or 0) - used
  if #rest > 0 and w.config.honeyStoragePos and (force or free < 4) then
    table.sort(rest)
    local _, moved = toProducts(ctx, rest, { w.config.honeyStoragePos })
    stored = moved
    readCargo(ctx)
  end
  if topped == 0 and stored == 0 then return "" end
  return string.format("; honey kept: %d into the honey slot, %d into the honey chest", topped, stored)
end

function M.depositToStorage(ctx)
  bump(ctx, "depositToStorage")
  local w = ctx.world
  if w.config.trashCombs then print("[combs] " .. M.trashCombs(ctx, true)) end
  -- FULL-CARGO HONEY DEADLOCK (in-game 2026-12-01, Fister + Sherlock: cargo
  -- 31-32/32 of unanalyzed bees, honey 0, "analyzed 0 of 28" every visit):
  -- a full cargo routes ex -> ins, so newb (analyze) and its honey refuel
  -- never ran, and unanalyzed bees can't be offloaded. Refuel and analyze
  -- here first, then offload.
  local pending = 0
  for _, s in pairs(ctx.state.cargo or {}) do
    if s.individual and not s.individual.isAnalyzed then pending = pending + 1 end
  end
  if pending > 0 then
    -- a BEE IN THE HONEY SLOT (in-game Fister: slot 1 held a Diligent once
    -- the honey ran out) makes restockHoney refuse for good: move it out to
    -- a free cargo slot, or with a full cargo into a working store
    local hs = w.config.honeySlot
    local hst = hs and w.ic.getStackInInternalSlot(hs)
    if hst and not isHoney(hst) then
      local free
      for slot = 1, w.robotLib.inventorySize() do
        if slot ~= hs and w.ic.getStackInInternalSlot(slot) == nil then free = slot; break end
      end
      w.robotLib.select(hs)
      local moved
      if free then
        moved = w.robotLib.transferTo(free)
      else
        local st0 = storage(ctx)
        if st0 then
          local order = {}
          for i = 1, #st0.stores do if not (st0.isBank and st0.isBank(i)) then order[#order + 1] = i end end
          moved = (st0:deposit(hs, #order > 0 and order or nil) or 0) > 0
          syncFromCache(ctx, st0)
        end
      end
      w.robotLib.select(1)
      readCargo(ctx)
      print(string.format("[honey] %s in the honey slot: %s", tostring(hst.label or hst.name),
        moved and (free and ("moved to cargo slot " .. free) or "stored") or "could not move it"))
    end
    if (ctx.state.honeyCount or 0) <= 0 then print("[honey] " .. M.refuelFromHoneyBarrel(ctx)) end
    if (ctx.state.honeyCount or 0) > 0 then
      local an = M.analyzePending(ctx)
      if an then print("[analyze] " .. an) end
    end
  end
  -- legacy keeps a resident working set and only offloads surplus (bank
  -- reserve first) -- the real cargo-pressure valve
  local st = storage(ctx)
  if st then
    local dropped, left = offloadWithCache(ctx, st)
    syncFromCache(ctx, st)
    readCargo(ctx)
    return "deposited:" .. dropped .. (left > 0 and ("_kept:" .. left) or "")
  end
  local dropped = w.legacy.offloadSurplus(w.config) or 0
  readCargo(ctx)
  return "deposited:" .. dropped
end

function M.scanNewBees(ctx)
  bump(ctx, "scanNewBees")
  local w = ctx.world
  local n = w.legacy.analyzeWorkingSlots(w.config) or 0
  readCargo(ctx)
  -- [offspring] log: what the harvest produced (princesses first)
  local hn = ctx.state.harvestNew
  ctx.state.harvestNew = nil
  if hn and next(hn.slots) then pcall(function()
    local classify, ps, ds = legacyClassify(w), {}, {}
    for slot, k in pairs(hn.slots) do
      local b = classify(w.ic.getStackInInternalSlot(slot) or {})
      if b then
        local ind = w.legacy.readIndividual(w.ic.getStackInInternalSlot(slot))
        local i = w.traitCfg.speciesKey(ind.inactive.species)
        local s = b.species .. "/" .. i .. (k > 1 and (" x" .. k) or "")
        if b.role == "princess" then ps[#ps + 1] = s else ds[#ds + 1] = s end
      end
    end
    print(string.format("[offspring] %s: princess %s | drones %s", hn.site,
      #ps > 0 and table.concat(ps, ", ") or "none", #ds > 0 and table.concat(ds, ", ") or "none"))
  end) end
  return "analyzed:" .. n
end

-- Analyze any UNANALYZED bee in cargo. Records skip unanalyzed bees, so a
-- princess that reached cargo outside a harvest scan was invisible to the
-- planner (in-game: two hybrid princesses sat unanalyzed in cargo while S2
-- reported "no spendable princess"). Cheap: uses the cargo already read.
function M.analyzePending(ctx)
  local w = ctx.world
  local pending = 0
  for _, st in pairs(ctx.state.cargo or {}) do
    if st.individual and not st.individual.isAnalyzed then pending = pending + 1 end
  end
  if pending == 0 then return nil end
  local n = w.legacy.analyzeWorkingSlots(w.config) or 0
  readCargo(ctx)
  return string.format("analyzed %d of %d unanalyzed cargo bee(s)", n, pending)
end

function M.refuelFromHoneyBarrel(ctx)
  bump(ctx, "refuelFromHoneyBarrel")
  local w = ctx.world
  local ok = w.legacy.restockHoney(w.config)
  readCargo(ctx)
  return (ok and "honey_restocked:" or "honey_restock_failed:") .. ctx.state.honeyCount
end

-- Merge cargo stacks that really stack. Replaces legacy consolidateCargo,
-- which (seen in-game) "merged" ~30 times EVERY round: its genes-only match
-- treats look-alike stacks with different hidden NBT as equal, and OC's
-- transferTo SWAPS two different stacks and reports success, so it shuffled
-- the same pairs back and forth each round (plus ~500 nested slot reads).
-- Here: one cargo read, merge only stacks with the identical visible genome
-- (storage_cache signature), check each transfer with two reads, and when a
-- transfer swapped instead of merging, swap back and remember that genome
-- as non-mergeable for the rest of the run.
function M.consolidateCargo(ctx)
  bump(ctx, "consolidateCargo")
  local w = ctx.world
  readCargo(ctx)
  ctx.state.unmergeable = ctx.state.unmergeable or {}
  local groups, order = {}, {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    local sig = SC.signature(st)
    if sig and (st.maxSize or 64) > 1 and (st.size or 1) < (st.maxSize or 64)
        and not ctx.state.unmergeable[sig] then
      if not groups[sig] then groups[sig] = {}; order[#order + 1] = sig end
      table.insert(groups[sig], slot)
    end
  end
  table.sort(order)
  local merged, swappedBack = 0, 0
  for _, sig in ipairs(order) do
    local slots = groups[sig]
    table.sort(slots)
    local target = slots[1]
    for k = 2, #slots do
      local src = slots[k]
      local before = w.ic.getStackInInternalSlot(target)
      local srcBefore = w.ic.getStackInInternalSlot(src)
      if not (before and srcBefore) then break end
      if (before.size or 1) >= (before.maxSize or 64) then break end
      w.robotLib.select(src)
      w.robotLib.transferTo(target)
      local after = w.ic.getStackInInternalSlot(target)
      local left = w.ic.getStackInInternalSlot(src)
      -- a real merge empties the source or fills the target to maxSize;
      -- anything else means the two stacks SWAPPED (a swap also "grows"
      -- the target when the source was bigger, so size alone can't tell)
      local full = after and (after.size or 0) >= (after.maxSize or 64)
      if after and (left == nil or full) and (after.size or 0) > (before.size or 0) then
        merged = merged + 1
        if full then break end
      else
        if left and after then
          -- swapped, not merged: put them back and stop trying this genome
          w.robotLib.select(src)
          w.robotLib.transferTo(target)
          swappedBack = swappedBack + 1
        end
        ctx.state.unmergeable[sig] = true
        break
      end
    end
  end
  w.robotLib.select(1)
  readCargo(ctx)
  return "merged:" .. merged .. (swappedBack > 0 and ("_swappedBack:" .. swappedBack) or "")
end

function M.restockFromStorage(ctx)
  bump(ctx, "restockFromStorage")
  local w = ctx.world
  local n = w.legacy.restockFromStorage(w.config) or 0
  local st = storage(ctx)
  if st and n > 0 then st:scanAll(); syncFromCache(ctx, st) end -- legacy moved bees itself
  readCargo(ctx)
  return "restocked:" .. n
end

function M.needCharge(ctx)
  local threshold = (ctx.state.config and ctx.state.config.chargeThreshold)
    or ctx.world.config.chargeThreshold or 0.2
  return ctx.world.nav.needCharge(threshold)
end

function M.chargeAtHome(ctx)
  bump(ctx, "chargeAtHome")
  local w = ctx.world
  local ok, reason = w.nav.chargeAtHome(w.config.chargerPos)
  return ok and "charged" or ("charge_failed:" .. tostring(reason))
end

-- --------------------------------------------------------------------- --
-- S1 / traitmax climb (v1): planning on legacy's REAL census + data,
-- hardware only in fetchJobParents / enqueueBreedingJob
-- --------------------------------------------------------------------- --

-- Storage census (cached by legacy, refreshed by Scan + incremental deltas)
-- merged with a fresh cargo census -- exactly the inputs legacy
-- runGenebankSchedule feeds its scheduler (bee_keeper_manager.lua:1769).
local function refreshCensus(ctx)
  local w = ctx.world
  local L, config = w.legacy, w.config
  local st = storage(ctx)
  if st then
    if not (st.stores[1] and st.stores[1].scanned) then st:scanAll() end
    syncFromCache(ctx, st)
  elseif not config._bankCensus then
    L.scanStorageCensus(config)
  end
  -- CENSUS MEMO (2026-12-01 timing: ~1.5 s a call, 5-29 calls a round):
  -- the cargo census only depends on the cargo contents, so it is rebuilt
  -- only when a fresh read shows the cargo changed (slot-exact signature)
  readCargo(ctx)
  -- readCargo moves cargoGen exactly when a slot's contents changed (the
  -- slot-exact signature compare), so it is the key: no big string to
  -- build (a concatenated signature key ran Billy's 2 MB out of memory)
  local key = ctx.state.cargoGen
  local memo = w._cargoCensusMemo
  local cSum, cConv, cKeys, cConvD
  if memo and memo.key == key then
    cSum, cConv, cKeys, cConvD = memo[1], memo[2], memo[3], memo[4]
  else
    cSum, cConv, cKeys, cConvD = L.cargoCensus(config)
    w._cargoCensusMemo = { key = key, cSum, cConv, cKeys, cConvD }
  end
  local summary = L.mergeCensus(config._bankCensus, cSum)
  -- Queens of GROW jobs (pure x pure, one species) are in an apiary, not in
  -- storage/cargo, so the census can't see them. But a grow cross ALWAYS
  -- returns a pure princess of that species, so count each one as a pending
  -- pure princess until that site's offspring is harvested. Without this, a
  -- donor whose only pure princess is breeding looks UNBANKED: T7 flips
  -- back to it and the other site blocks on parents that are sitting in the
  -- apiary (seen in-game, cycle 12, Cultivated).
  local pending = ctx.state.pendingGrowQueens
  if pending and next(pending) then
    local copy = {}
    for sp, rec in pairs(summary) do
      copy[sp] = { purePrincesses = rec.purePrincesses or 0, pureDrones = rec.pureDrones or 0 }
    end
    for _, sp in pairs(pending) do
      copy[sp] = copy[sp] or { purePrincesses = 0, pureDrones = 0 }
      copy[sp].purePrincesses = copy[sp].purePrincesses + 1
    end
    summary = copy
  end
  local cen = {
    summary = summary,
    convertible = L.mergeConvertible(config._bankConvertible, cConv),
    convertibleDrones = L.mergeConvertible(config._bankConvertibleDrones, cConvD),
    cargoKeys = cKeys,
    storageKeys = config._bankSlotsByKey or {},
  }
  ctx.state.census = cen
  ctx.state.cargoKeys = cKeys
  -- mode_guards.perfectBeeBanked reads ctx.state.bank
  ctx.state.bank = cen.summary
  return cen
end
M.refreshCensus = refreshCensus

-- T7: legacy traitmaxTarget (bee_keeper_manager.lua:1745), verbatim logic,
-- using the legacy graph/templates/trait modules deployed on the robot.
function M.shortestMutatePathToPerfectAlleles(ctx)
  bump(ctx, "shortestMutatePathToPerfectAlleles")
  local w = ctx.world
  local graph = w.config.mutationGraph
  if not graph then
    ctx.state.climbSteps = {}
    return "traitmax_no_mutation_graph"
  end
  local cen = refreshCensus(ctx)
  local owned, banked = {}, {}
  for sp, s in pairs(cen.summary) do
    if (graph.leaves or {})[sp] then owned[sp] = true end
    if (s.purePrincesses or 0) >= 1 then banked[sp] = true end
  end
  local plan = w.traitmax.plan(graph, owned, w.config.templates or {},
    w.traitCfg.activeTraits(), w.traitCfg.isGoodValue, banked)
  ctx.state.traitmaxPlan = plan
  local target = w.traitmax.nextDonor(graph, owned, banked, plan.donorSet)
  ctx.state.donorsBanked = (target == nil)
  if not target then
    ctx.state.climbSteps = {}
    return string.format("traitmax_donors_banked:combine (%d uncoverable)", #(plan.uncoverable or {}))
  end
  ctx.state.climbSteps = { target }
  return string.format("traitmax next donor: %s (%d donor(s), %d remaining)", target,
    #(plan.donors or {}), w.traitmax.remaining(plan.donorSet, banked) or -1)
end

-- Climb: pop the deepest unmet step (same as fake_world; pure).
function M.selectNextParentSpecies(ctx)
  local steps = ctx.state.climbSteps
  if not steps or #steps == 0 then
    ctx.state.currentClimbTarget = nil
    return "climb_no_steps_pending"
  end
  local step = table.remove(steps)
  ctx.state.currentClimbTarget = step
  return string.format("selected parent species step: %s (%d remaining)", step, #steps)
end

function M._siteKey(site)
  if not site then return nil end
  return site.name or (site.x .. ":" .. site.z)
end

-- the current apiary's load guard (queen / pair already loaded), or nil when
-- it can take a load. Read from above the apiary (core/nodes/req.lua).
function M.apiaryBusy(ctx)
  local w, site = ctx.world, ctx.state.currentSite
  if not site then return "no_site" end
  if M.knownEmpty(ctx, site) then return nil end -- nothing loaded since: no flight
  if not w.nav.gotoXZ(site.x, site.z) then return "nav_failed_to_apiary" end
  return w.legacy.apiaryLoadGuard(w.sides.down, site)
end

-- PARALLEL BANK GROWS (user 2026-12-02, Molly's fresh start: "I want to see
-- the well-structured banking (1/16)"): a species another housing is GROWING
-- stays open here while its bank is still short of genebank.minDrones and a
-- spare pure princess + a pure drone are free (the census counts a growing
-- queen as a pending princess, so free = census - housings growing it).
-- Every other claim (mutations, converts, the climb's steps) stays one
-- housing per species. Each grow spends only its own princess (she returns).
function M._growingCount(ctx, sp)
  local n = 0
  for _, g in pairs(ctx.state.pendingGrowQueens or {}) do if g == sp then n = n + 1 end end
  return n
end
-- drones the bank will hold once the running grows come back
-- (genebank.growYield per grow, default 2: a fertility-2 queen nets 1-2)
function M._projectedDrones(ctx, sp, rec)
  local gb = (ctx.world and ctx.world.config.genebank) or {}
  return (rec and rec.pureDrones or 0) + M._growingCount(ctx, sp) * (gb.growYield or 2)
end

function M._parallelGrowOK(ctx, j)
  if not (j and (j.type == "grow" or j.type == "bankStack") and j.species) then return false end
  local cen = ctx.state.census
  local rec = cen and cen.summary and cen.summary[j.species]
  if not rec then return false end
  local minD = ((ctx.world and ctx.world.config.genebank) or {}).minDrones or 8
  if (rec.pureDrones or 0) < 1 then return false end
  local growing = M._growingCount(ctx, j.species)
  -- the grows already running count toward the bank: never more housings
  -- than the reserve still needs (Molly overbuilt Forest to 32 of 16)
  if M._projectedDrones(ctx, j.species, rec) >= minD then return false end
  return (rec.purePrincesses or 0) - growing >= 1
end

-- APIARY CLAIMS (user, 2026-11-30): the species (or "@perfect", the
-- perfect-bee line) every OTHER apiary's loaded job is raising. Parallel
-- apiaries only for a parallel use case: another bank, a separate tree.
function M._busyElsewhere(ctx)
  local here = M._siteKey(ctx.state.currentSite)
  local busy = {}
  for key, j in pairs(ctx.state.siteJobs or {}) do
    if key ~= here and j.species and not M._parallelGrowOK(ctx, j) then busy[j.species] = true end
  end
  -- a target whose load failed this round (fetch / cargo / swap) is taken
  -- for the rest of the round too: in-game (Timmy, rounds 53-62) three
  -- apiaries a round chose Forest, each failing on the same fetch
  for sp in pairs(ctx.state.failedThisRound or {}) do busy[sp] = true end
  -- species this pen can't breed (mc/features/envcheck: climate / biome /
  -- foundation / dimension / date) are taken for good: the user breeds them
  -- by hand from the pair in the output chest (in-game, Martin's apiaries
  -- retried "grow Sinister" every round with no princess to grow from)
  for sp in pairs(ctx.state.envBlocked or {}) do busy[sp] = true end
  -- an alveary pen: species this housing's climate refused (envRefused)
  for sp in pairs((ctx.state.siteRefused or {})[here or ""] or {}) do busy[sp] = true end
  -- steps whose job needed a princess this housing's climate refuses, this
  -- round (fetchJobParents: refused BEFORE any trip; mc/run re-plans).
  -- Judged by the job's PRINCESS, not the result species (user 2026-12-02,
  -- Molly idle 10+ rounds, all 9 alvearies empty: "mutate White" needs a
  -- Wintry princess, refused at the 5 pure ones, and White was ruled out
  -- at the cold one because WHITE can't live there -- but the queen is the
  -- Wintry princess, so the cold alveary is where that mutation works)
  for sp in pairs((ctx.state.siteSkip or {})[here or ""] or {}) do busy[sp] = true end
  return busy
end

-- the species a princess key names ("P:Forest" -> Forest), nil for carriers
local function princessSpecies(spec)
  return spec and spec.pSpecies or (spec and tostring(spec.pKey or ""):match("^P:(.+)$"))
end

-- the ACTIVE species of the princess a census index entry points at (her
-- label "X Princess"): a carrier key ("V:Cultivated") can point at a Frigid
-- princess carrying Cultivated, and SHE is what the housing's climate judges
-- (Kenny, 2026-12-02: "fix Cultivated" picked a Frigid/Cultivated princess
-- at every pure alveary, refused at each, and the bank fill never ran)
local function entryStack(ctx, e)
  if not e then return nil end
  if e.stack then return e.stack end
  local st
  if e.pos == "cargo" or e.pos == nil then
    st = ctx.world.ic.getStackInInternalSlot(e.slot)
  else
    local s = storage(ctx)
    local store = s and s.stores[e.pos]
    st = store and store.slots[e.slot] or nil
  end
  return st
end

local function entrySpecies(ctx, e)
  local st = entryStack(ctx, e)
  return st and tostring(st.label or ""):match("^(.-) Princess$") or nil
end

-- may this entry's princess work in the current housing's climate?
local function climateOk(ctx, e)
  local w, site = ctx.world, ctx.state.currentSite
  if not (w.envRefuse and site) then return true end
  local st = entryStack(ctx, e)
  local sp = st and tostring(st.label or ""):match("^(.-) Princess$")
  if not sp then return true end
  -- her own genome's tolerance, not just her species' template
  return w.envRefuse(sp, site, st) == nil
end
M._climateOk = climateOk

local function usableList(ctx, list)
  local out = {}
  for _, e in ipairs(list or {}) do if climateOk(ctx, e) then out[#out + 1] = e end end
  return out
end

-- a princess for this key the current housing can take, in cargo or storage
function M._princessUsable(ctx, cen, key)
  if not key then return false end
  for _, idx in ipairs({ cen.cargoKeys or {}, cen.storageKeys or {} }) do
    for _, e in ipairs(idx[key] or {}) do if climateOk(ctx, e) then return true end end
  end
  return false
end

-- SPREAD PRINCESS RESERVATION (2026-11-30, user: "the spread fully uses
-- parallelism across all apiaries"): a princess a spread job picked this
-- round is that job's, loaded or not. A loaded one leaves her slot; a failed
-- load left her there, and every later apiary picked the same best princess
-- (in-game all 5 chose Machinist s39 while 6 other spendable princesses
-- sat unused). Keyed by where/store/slot for the round (run.lua clears it).
local function recKey(r)
  if not r or r.where == "apiary" or not r.slot then return nil end
  return tostring(r.where) .. ":" .. tostring(r.store) .. ":" .. tostring(r.slot)
end
M._recKey = recKey

local function untaken(ctx, recs)
  local t = ctx.state.princessTakenThisRound
  if not (t and next(t)) then return recs end
  local out = {}
  for _, r in ipairs(recs) do
    if not (r.role == "princess" and t[recKey(r) or ""]) then out[#out + 1] = r end
  end
  return out
end
M._untaken = untaken

-- LOAD GUARD (mc/features/envcheck sets w.envRefuse): never put a princess
-- of a species that can't work in this pen's climate into an apiary. Her
-- queen would sit there for good (in-game, Martin: Sinister, Fiendish,
-- Demonic and two Marshy queens held all 5 apiaries, making nothing).
-- Asked BEFORE the drone goes in. -> nil | "env_refused:<sp> (<why>)"
local function envRefused(ctx, slot)
  local w = ctx.world
  if not (w.envRefuse and slot) then return nil end
  local st = w.ic.getStackInInternalSlot(slot)
  local sp = st and tostring(st.label or ""):match("^(.-) Princess$")
  local site = ctx.state.currentSite
  local why, siteOnly = nil, false
  if sp then why, siteOnly = w.envRefuse(sp, site, st) end
  if not why then return nil end
  if siteOnly and site then
    -- an alveary pen: only THIS housing's climate is wrong for her; it skips
    -- the species for the run, the others still breed it (stage 2)
    local k = M._siteKey(site)
    ctx.state.siteRefused = ctx.state.siteRefused or {}
    ctx.state.siteRefused[k] = ctx.state.siteRefused[k] or {}
    ctx.state.siteRefused[k][sp] = true
  else
    ctx.state.failedThisRound = ctx.state.failedThisRound or {}
    ctx.state.failedThisRound[sp] = true
  end
  return "env_refused:" .. sp .. " (" .. tostring(why) .. ")"
end
M._envRefused = envRefused

-- EXPECTED OUTPUT (user 2026-12-02: "cache which alvearies have content in
-- them and shouldn't visit unless there is an expected output"): a housing
-- left with nothing loaded is EMPTY until the robot itself loads it. Kept
-- for the run only: a restart visits every housing once (bees added by
-- hand need a restart, as before).
function M.markEmpty(ctx, site, round)
  ctx.state.emptySites = ctx.state.emptySites or {}
  ctx.state.emptySites[M._siteKey(site)] = { round = round }
end

-- the empty record, or nil when this housing may hold output (unknown,
-- loaded, or claimed by a job whose offspring is still due)
function M.knownEmpty(ctx, site)
  local key = M._siteKey(site)
  local e = key and ctx.state.emptySites and ctx.state.emptySites[key]
  if not e then return nil end
  if ctx.state.siteJobs and ctx.state.siteJobs[key] then return nil end
  return e
end

local function claimSite(ctx, site, jobType, species)
  if not site then return end
  -- something went in: output is expected here again
  if ctx.state.emptySites then ctx.state.emptySites[M._siteKey(site)] = nil end
  ctx.state.loadedHere = M._siteKey(site)
  if not species then return end
  ctx.state.siteJobs = ctx.state.siteJobs or {}
  ctx.state.siteJobs[M._siteKey(site)] = { type = jobType, species = species }
end
M._claimSite = claimSite

-- CARRIERS THIS HOUSING TAKES (Kenny stall, 2026-12-02): a carrier
-- princess (V:X) is judged by her OWN active species, so Frigid/Forest
-- counts as a Forest carrier but only works in a cold housing. The
-- scheduler counted her at every pure alveary: "mutate Blue (p=V:Forest)"
-- / "convert Forest", the fetch refused her (climateOk), every round, and
-- nothing loaded. The scheduler now sees only the carriers it can load
-- here: the same climate check the fetch and the load use.
function M._convertibleHere(ctx, cen)
  local w, site = ctx.world, ctx.state.currentSite
  local conv = cen.convertible or {}
  if not (w.envRefuse and site) then return conv end
  local out = {}
  for sp, n in pairs(conv) do
    local key, usable = "V:" .. sp, 0
    for _, idx in ipairs({ cen.cargoKeys or {}, cen.storageKeys or {} }) do
      for _, e in ipairs(idx[key] or {}) do
        if climateOk(ctx, e) then usable = usable + (e.size or 1) end
      end
    end
    if usable > 0 then out[sp] = math.min(n, usable) end
  end
  return out
end

-- c0: legacy M.buildSchedulerState -> ctx.state.s1 (identical shape to what
-- core/nodes/s1_scheduler_core.lua was ported 1:1 from).
function M.buildSchedulerState(ctx)
  bump(ctx, "buildSchedulerState")
  local w = ctx.world
  local target = ctx.state.currentClimbTarget
  if not w.config.mutationGraph then return "no_mutation_graph" end
  local cen = refreshCensus(ctx)
  local state, plan = w.legacy.buildSchedulerState(w.config, ctx.state.currentSite,
    cen.summary, M._convertibleHere(ctx, cen), target, cen.convertibleDrones)
  ctx.state.s1 = state
  ctx.state.climbPlan = plan
  -- APIARY CLAIMS: species another apiary's loaded climb job is raising.
  -- Parallel apiaries only for a parallel use case (another bank's restock,
  -- a separate tree), never two on the same species / bank princess.
  if state then
    state.busy = M._busyElsewhere(ctx)
    -- a job whose parents couldn't be fetched this round: don't send the
    -- next apiary after the same parents (cleared at each round start)
    for sp in pairs(ctx.state.failedThisRound or {}) do state.busy[sp] = true end
  end
  -- fertility-1 species among the plan's (s1_scheduler_core.buildDroneJob
  -- breeds their drones from fertile carriers instead of a no-gain grow)
  if state and M._fert1Map then
    local ok, f1 = pcall(M._fert1Map, ctx, state.steps)
    state.fert1 = ok and f1 or nil
    if not ok then print("[s1] fertility-1 check failed: " .. tostring(f1)) end
  end
  return string.format("scheduler state built for target '%s' (%d step(s))",
    tostring(target), #(state.steps or {}))
end


local function freeCargoSlot(ctx, exclude)
  local w = ctx.world
  for slot = 1, w.robotLib.inventorySize() do
    if slot ~= w.config.honeySlot and not (exclude and exclude[slot])
        and w.ic.getStackInInternalSlot(slot) == nil then
      return slot
    end
  end
  return nil
end

local function firstEntry(index, key)
  local list = key and index[key]
  return list and list[1] or nil
end

-- Pull ONE parent (princess: 1 bee; drone: the whole stack, like legacy, so
-- probabilistic retries stay resident) from storage into a free cargo slot.
-- allowBank: true = any bank slot (grow); "one" = ONE bee from a bank
-- slot (a species' SURPLUS pure drone that the bank-chest sync stacked in
-- with its reserve: the stack stays put, the bank keeps its 16)
local function pullParent(ctx, keys, wholeStack, allowBank, okFn)
  local w = ctx.world
  local cen = ctx.state.census
  okFn = okFn or function() return true end
  for _, key in ipairs(keys) do
    for _, e in ipairs(cen.cargoKeys[key] or {}) do
      if okFn(ctx, e) then return "resident:" .. key end
    end
  end
  local st = storage(ctx)
  if st then
    for _, key in ipairs(keys) do
      for _, e in ipairs(cen.storageKeys[key] or {}) do
        if (allowBank or not e.bank) and okFn(ctx, e) then
          local free = freeCargoSlot(ctx)
          if not free then return nil, "cargo_full" end
          local one = (not wholeStack) or (e.bank and allowBank == "one")
          local moved = st:withdraw(e.pos, e.slot, one and 1 or nil, free)
          if moved and moved > 0 then
            syncFromCache(ctx, st)
            return "fetched:" .. key .. "x" .. moved
          end
        end
      end
    end
    syncFromCache(ctx, st)
    return nil, "no " .. table.concat(keys, "/")
  end
  local down = w.sides.down
  for _, key in ipairs(keys) do
    for _, e in ipairs(cen.storageKeys[key] or {}) do
      if allowBank or not e.bank then
        local pos = w.legacy.storagePositions(w.config)[e.pos]
        local free = freeCargoSlot(ctx)
        if not free then return nil, "cargo_full" end
        if pos and w.nav.gotoXZ(pos.x, pos.z) then
          local before = w.ic.getStackInSlot(down, e.slot)
          if before then
            w.robotLib.select(free)
            local want = wholeStack and (before.size or 1) or 1
            local moved = w.ic.suckFromSlot(down, e.slot, want)
            if moved then
              local after = w.ic.getStackInSlot(down, e.slot)
              local n = (before.size or 0) - (after and after.size or 0)
              w.legacy.censusApplyStack(w.config, e.pos, e.slot, before, n, true, after == nil)
              return "fetched:" .. key .. "x" .. n
            end
          end
        end
      end
    end
  end
  return nil, "no " .. table.concat(keys, "/")
end

-- ---------------------------------------------------------------------------
-- FIXED CLIMB LIST + FOUNDATIONS (Watson, user 2026-11-30: "targetting the A-S
-- tier plains bees instead of a BFS" + the transvector dislocator).
-- config.climbListData (mc/run loads mc/<climbList>_targets.lua) names every
-- species to breed with its ONE recipe; world.foundation (mc/run, when
-- /home/foundation/dislocate_config.lua exists) = { cfg, core, site, ensure }.

-- the listed step for X, or nil (no list / X not on it)
local function climbStep(ctx, X)
  local list = ctx.world.config.climbListData
  if not (list and X) then return nil end
  for _, st in ipairs(list.steps or {}) do
    if st.result == X then return st end
  end
  return nil
end
M._climbStep = climbStep

local function isFoundationSite(ctx, site)
  local fd = ctx.world.foundation
  -- an alveary pen has a rig per specialty alveary (mc/stage2/foundation2)
  if fd and fd.isSite then return site ~= nil and fd.isSite(site) end
  return fd ~= nil and site ~= nil and site.x == fd.site.x and site.z == fd.site.z
end

-- special conditions, site-aware: a foundation condition is met only at the
-- foundation apiary (the dislocator swaps the block in at load) and only for a
-- block the array has; every other condition goes to legacy's gate (the user's
-- mc/accept list). Without a dislocator this is legacy's gate unchanged.
local function specialGate(ctx, conds, X)
  local w = ctx.world
  if not conds or #conds == 0 then return true end
  local rest = conds
  local fd = w.foundation
  if fd then
    local want, missing = fd.core.needs(fd.cfg.blocks, conds)
    if #missing > 0 or #want > 1 then return false end
    if #want == 1 then
      if not isFoundationSite(ctx, ctx.state.currentSite) then return false end
      rest = {}
      for _, c in ipairs(conds) do
        if not fd.core.foundationOf(c) then rest[#rest + 1] = c end
      end
      if #rest == 0 then return true end
    end
  end
  return w.legacy.gateSpecialConditions and w.legacy.gateSpecialConditions(w.config, rest, X) and true or false
end
M._specialGate = specialGate

-- the foundation block a P x D load at `site` needs for result X (nil = none)
local function foundationFor(ctx, site, P, D, X, conds)
  local fd = ctx.world.foundation
  if not isFoundationSite(ctx, site) then return nil end
  if conds then return (fd.core.needs(fd.cfg.blocks, conds))[1] end
  local graph = ctx.world.config.mutationGraph
  local st = climbStep(ctx, X)
  for _, m in ipairs(st and { st } or (graph and graph.byResult and graph.byResult[X]) or {}) do
    if m.princess == P and m.drone == D then
      local key = (fd.core.needs(fd.cfg.blocks, m.conditions))[1]
      if key then return key end
    end
  end
  return nil
end
M._foundationFor = foundationFor

-- swap the needed block in before loading the foundation apiary. The queen
-- mutates when she dies, so the block must stay until her young are
-- harvested: it only ever changes here, at a load. nil = go ahead.
local function ensureFoundation(ctx, site, P, D, X, conds)
  local key = foundationFor(ctx, site, P, D, X, conds)
  if not key then return nil end
  local ok, why = ctx.world.foundation.ensure(key, site)
  print(string.format("[foundation] %s for %s x %s -> %s: %s", key, tostring(P), tostring(D), tostring(X),
    tostring(why)))
  if not ok then return "foundation_swap_failed:" .. tostring(why) end
  return nil
end
M._ensureFoundation = ensureFoundation

-- Special-condition gate for mutate jobs (legacy runGenebankSchedule:1846):
-- the mutation needs something the robot can't provide (foundation block,
-- biome, climate, time window). Delegates to legacy gateSpecialConditions,
-- which honours config.confirmCondition (mc/run installs a non-blocking
-- "defer" override unless run interactively). Returns a status string when
-- the job must wait, nil when it may proceed.
local function conditionGate(ctx)
  local w, job = ctx.world, ctx.state.currentJob
  if not job or job.type ~= "mutate" then return nil end
  local plan = ctx.state.climbPlan
  local conds
  for _, st in ipairs(plan and plan.steps or {}) do
    if st.result == job.result then conds = st.conditions end
  end
  if conds and #conds > 0 and not specialGate(ctx, conds, job.result) then
    return "awaiting_special_condition:" .. table.concat(conds, "; ")
  end
  return nil
end
M._conditionGate = conditionGate

-- LOOKAHEAD (user, 2026-11-30, Sherlock idling 3 of 5 apiaries on a Forest x
-- Meadows climb while Marshy sat unbred: "if spare capacity, then breed up").
-- The LOWEST tier, tried only when this apiary has no job for the current
-- climb target (c3 blocked / c4 found nothing): the next targets' trees --
-- the traitmax plan's other donors, then config.climbListData's targets, in
-- order -- each through the same base-phase / deepest-unmet-step scheduler.
-- PRIORITY BEES TAKE PRIORITY: every species of the current target's tree
-- (its bases, parents and results) is off limits on top of the apiary
-- claims, so spare capacity never spends what the priority climb needs. At
-- the foundation apiary a lookahead job is tried after every targeted job
-- there (c4 runs it last), so a targeted foundation mutation always wins the
-- next load; one whose special condition isn't met at THIS apiary is skipped.
-- Swaps ctx.state.s1 / climbPlan to the lookahead tree (the fetch and the
-- load read them). Returns job, target, why -- or nil.
function M.lookaheadJob(ctx)
  local w = ctx.world
  local cur = ctx.state.s1
  if not (cur and w.config.mutationGraph) then return nil end
  local cen = ctx.state.census or refreshCensus(ctx)
  -- off: what no lookahead job may RAISE (claims + the priority tree);
  -- tree: what it may not even USE as a parent (the priority climb's own
  -- bees). A species another housing is growing is still a fine parent:
  -- the job spends only bank surplus (user 2026-12-02, Molly: Forest and
  -- Meadows were banked, but their grow queens blocked Common for good)
  local off, tree = {}, {}
  for sp in pairs(cur.busy or {}) do off[sp] = true end
  for _, st in ipairs(cur.steps or {}) do
    for _, sp in ipairs({ st.princess, st.drone, st.result }) do off[sp] = true; tree[sp] = true end
  end
  if cur.target then off[cur.target] = true; tree[cur.target] = true end
  local cands, seen = {}, {}
  local plan = ctx.state.traitmaxPlan
  for _, sp in ipairs(plan and plan.donors or {}) do cands[#cands + 1] = sp end
  local list = w.config.climbListData
  for _, t in ipairs(list and list.targets or {}) do cands[#cands + 1] = t.species end
  for _, X in ipairs(cands) do
    if X and not seen[X] and not off[X] then
      seen[X] = true
      -- up to ~30 plans per idle visit: yield between them (OC kills a
      -- machine that runs too long without yielding)
      if os.sleep then os.sleep(0) end
      local ok, state, cplan = pcall(w.legacy.buildSchedulerState, w.config, ctx.state.currentSite,
        cen.summary, cen.convertible, X, cen.convertibleDrones)
      if ok and state and state.steps and not S1C.reachedTarget(state) then
        state.busy = off
        if M._fert1Map then
          local ok2, f1 = pcall(M._fert1Map, ctx, state.steps)
          state.fert1 = ok2 and f1 or nil
        end
        local job, why = S1C.basePhaseJob(state), "base"
        if not job or job.type == "blocked" then
          local u = S1C.deepestUnmetStep(state)
          job = u and u.job
          why = u and ("step " .. tostring(u.step.result) .. ", tier " .. tostring(u.tier)) or nil
        end
        local conds
        if job and job.type == "mutate" then
          for _, st in ipairs(cplan and cplan.steps or {}) do
            if st.result == job.result then conds = st.conditions end
          end
        end
        -- any species the job names (parents too: the scheduler only checks a
        -- step's result against the claims) must be off the priority tree
        local clash = false
        for _, k in ipairs({ "species", "to", "result" }) do
          if type(job and job[k]) == "string" and off[job[k]] then clash = true end
        end
        for _, k in ipairs({ "princess", "drone", "carrier" }) do
          if type(job and job[k]) == "string" and tree[job[k]] then clash = true end
        end
        -- a princess for it that THIS housing's climate takes must exist
        -- (else the load is refused here and the bank fill never runs)
        local pOk = true
        if job and job.type ~= "blocked" then
          local okS, spec = pcall(function() return require("core.nodes.s1_parent_spec").jobParentSpec(job) end)
          if okS and spec and spec.pKey and M._princessUsable then
            pOk = M._princessUsable(ctx, cen, spec.pKey) or M._princessUsable(ctx, cen, spec.pAltKey)
          end
        end
        if job and job.type ~= "blocked" and S1C.jobSpecies(job) and not clash and pOk
          and not (conds and #conds > 0 and not specialGate(ctx, conds, job.result)) then
          job.lookahead = X
          ctx.state.s1, ctx.state.climbPlan = state, cplan
          return job, X, why
        end
      end
    end
  end
  local j, X, why = M._bankFillJob(ctx, off, cen)
  if j then return j, X, why end
  return M._bankStackJob(ctx, cur.busy or {}, cen)
end

-- BANK STACK (user 2026-12-02, Molly: "why isn't molly working on banking
-- Cultivated in parallel?"): the pure bank is ONE identical stack of
-- genebank.minDrones (the bank report's "pure bank"). Cultivated had 2 pure
-- princesses and 17 pure drones, each a different genome: the climb and the
-- bank fill counted 17 >= 16 and called it banked, the report said
-- "building", and the spread's bank cross (the only thing that builds the
-- stack) waits for the climb to finish, so 5-6 alvearies sat idle. Here an
-- idle housing runs that bank cross (PBC.spreadClass "build": a free pure
-- princess x the pure drone closest to the bank genome) for any species,
-- the climb tree's included, while a pure princess beyond the reserve is
-- free (the reserve one stays for the climb). Never a species claimed
-- elsewhere / refused here (busy), a fertility-1 one, or one whose princess
-- this housing's climate refuses. Smallest bank stack first.
function M._bankStackJob(ctx, busy, cen)
  local w, site = ctx.world, ctx.state.currentSite
  local gb = w.config.genebank or {}
  local minP = gb.minPrincesses or 1
  if not (M._pbTraits and #M._pbTraits(ctx) > 0) then return nil end
  local cands = {}
  for sp, s in pairs((cen and cen.summary) or {}) do
    local free = (s.purePrincesses or 0) - M._growingCount(ctx, sp)
    if not busy[sp] and free - minP >= 1 and (s.pureDrones or 0) >= 1 then
      cands[#cands + 1] = sp
    end
  end
  table.sort(cands)
  local best, bestD, bestWhy
  for _, sp in ipairs(cands) do
    if os.sleep then os.sleep(0) end
    local ok, job, class, st = pcall(M._spreadJob, ctx, sp)
    if ok and class == "build" and job and job.type == "imprint" and job.princess and job.drone then
      local pSp = job.princess.species
      local refused = w.envRefuse and site and pSp and w.envRefuse(pSp, site)
      local d = st and (st.bankD or st.pureD) or 0
      if not refused and (not best or d < bestD) then
        job.donor, job.bankStack, job.kind = sp, true, "bank stack"
        best, bestD = job, d
        bestWhy = string.format("bank stack: %s has %d of %d identical drones (%d pure)", sp, d,
          gb.minDrones or 8, st and st.pureD or 0)
      end
    end
  end
  if best then return best, best.donor, bestWhy end
  return nil
end

-- BANK FILL (user 2026-12-02, Kenny: "why ... not even breeding Meadows in
-- parallel?"): the last spare-capacity tier. The Cultivated climb used
-- Forest + Wintry, so Meadows (1P/4D) and Rocky had no job in any tree while
-- six alvearies stood empty. Here an idle housing grows a species we hold
-- pure (>= 1 princess, >= 1 drone) whose drones are still short of the bank
-- reserve (genebank.minDrones, the 1/16 rule): fewest drones first. Never a
-- species another housing is raising, one of the current climb's tree, one
-- this housing's climate refuses (all in `off`), or a fertility-1 species
-- (a grow gives back only the one drone it spent).
function M._bankFillJob(ctx, off, cen)
  local gb = ctx.world.config.genebank or {}
  local minD = gb.minDrones or 8
  local cands = {}
  for sp, s in pairs((cen and cen.summary) or {}) do
    local d = s.pureDrones or 0
    if not off[sp] and (s.purePrincesses or 0) >= 1 and d >= 1 and M._projectedDrones(ctx, sp, s) < minD then
      cands[#cands + 1] = { sp = sp, d = d }
    end
  end
  if #cands == 0 then return nil end
  table.sort(cands, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.sp < b.sp end)
  local recs
  for _, c in ipairs(cands) do
    local f1 = false
    local ok, v = pcall(function()
      recs = recs or M._beeRecords(ctx, M._pbTraits(ctx))
      return M._fert1Species(ctx, recs, c.sp)
    end)
    f1 = ok and v and true or false
    if not f1 then
      return { type = "grow", species = c.sp, bankFill = true }, c.sp,
        string.format("bank fill: %s has %d of %d drones", c.sp, c.d, minD)
    end
  end
  return nil
end

-- fetchTrip: real storage trip for whichever parents aren't resident.
function M.fetchJobParents(ctx)
  bump(ctx, "fetchJobParents")
  local spec = ctx.state.currentJobSpec
  local job = ctx.state.currentJob
  if not spec then return "no_spec" end
  -- don't move bees for a step that can't run (legacy gates before fetching)
  local waiting = conditionGate(ctx)
  if waiting then ctx.state.parentsReady = false; return waiting end
  -- the load guard's climate question, asked BEFORE the storage trip: a
  -- princess this housing refuses is never fetched for it
  local pSp = princessSpecies(spec)
  local w0, site0 = ctx.world, ctx.state.currentSite
  if pSp and w0.envRefuse and site0 then
    local why, siteOnly = w0.envRefuse(pSp, site0)
    if why then
      if siteOnly then
        local k = M._siteKey(site0)
        ctx.state.siteRefused = ctx.state.siteRefused or {}
        ctx.state.siteRefused[k] = ctx.state.siteRefused[k] or {}
        ctx.state.siteRefused[k][pSp] = true
      else
        ctx.state.failedThisRound = ctx.state.failedThisRound or {}
        ctx.state.failedThisRound[pSp] = true
      end
      ctx.state.parentsReady = false
      -- this step is off for this housing this round: plan the next one
      local jsp = S1C.jobSpecies(job)
      if jsp then
        local k = M._siteKey(site0)
        ctx.state.siteSkip = ctx.state.siteSkip or {}
        ctx.state.siteSkip[k] = ctx.state.siteSkip[k] or {}
        ctx.state.siteSkip[k][jsp] = true
        ctx.state.replanHere = true
      end
      ctx.state.fetchRefusal = "env_refused_before_fetch:" .. pSp .. " (" .. tostring(why) .. ")"
      return ctx.state.fetchRefusal
    end
  end
  refreshCensus(ctx)
  local isGrow = job and (job.type == "grow")
  local pKeys = { spec.pKey }
  if spec.pAltKey then pKeys[2] = spec.pAltKey end
  local dKeys = { spec.dKey }
  if spec.dAltKey then dKeys[2] = spec.dAltKey end
  -- the princess must be one this housing's climate takes (a carrier key
  -- can name a princess of another species)
  local pr, pWhy = pullParent(ctx, pKeys, false, isGrow, climateOk)
  refreshCensus(ctx)
  -- a pure X drone above X's reserve may come out of the bank chest, one
  -- bee (the bank sync stacks surplus in with the reserve; in-game Bobby
  -- looped "convert Diligent: no D:Diligent" on all 5 apiaries)
  local dBank = isGrow or ((spec.dKey or ""):sub(1, 2) == "D:" and spec.dSpecies
    and ctx.state.s1 and S1C.droneSurplus(ctx.state.s1, spec.dSpecies) and "one") or false
  local dr, dWhy = pullParent(ctx, dKeys, true, dBank)
  refreshCensus(ctx)
  readCargo(ctx)
  ctx.state.parentsReady = (pr ~= nil and dr ~= nil)
  if not ctx.state.parentsReady then
    -- the other apiaries try something else this round (APIARY CLAIMS)
    local sp = S1C.jobSpecies(job)
    if sp then
      ctx.state.failedThisRound = ctx.state.failedThisRound or {}
      ctx.state.failedThisRound[sp] = true
    end
    return "fetch_failed:" .. tostring(pWhy or pr) .. "," .. tostring(dWhy or dr)
  end
  return "parents " .. pr .. " + " .. dr
end

-- Enq1: load the job's princess + ONE drone into the current site's
-- apiary (legacy executeJobAtApiary's swapQueen/swapDrone sequence).
-- v1 SIMPLIFICATION (grain of salt): takes the FIRST matching cargo
-- princess/drone; legacy ranks princesses by purity and drones by
-- BB.selectBestDrone. Mutate jobs pass the special-condition gate first.

-- --------------------------------------------------------------------- --
-- PERFECT-BEE loop (core/nodes/pb.lua): combine the banked donors' good
-- alleles into one bee. Genetics from legacy (bee_trait_config
-- normalizeGenotype, bee_breeding isPurebred/selectBestDrone, manager
-- purityOf); the reserve rule + counting from core pb_core. Storage bees
-- are visible only through the storage cache (free, no I/O).
-- --------------------------------------------------------------------- --

local function pbTraits(ctx)
  local w = ctx.world
  local plan = ctx.state.traitmaxPlan
  return PBC.coverableTraits(w.traitCfg.activeTraits(), plan and plan.uncoverable)
end
M._pbTraits = function(ctx) return pbTraits(ctx) end

-- every chromosome as plain comparable values (for the one-genome LINE)
local function lineKeys(w)
  local keys = { "species" }
  for _, t in ipairs(w.traitCfg.allTraits or {}) do keys[#keys + 1] = t end
  return keys
end
local function plainValue(w, k, v)
  if k == "species" then return tostring(w.traitCfg.speciesKey(v)) end
  if type(v) == "table" then return tostring(v.uid or v.name or v.displayName or "?") end
  return tostring(v)
end
local function geneOf(w, ind)
  local g = {}
  for n, k in ipairs(lineKeys(w)) do
    g[2 * n - 1] = plainValue(w, k, ind.active[k])
    g[2 * n] = plainValue(w, k, ind.inactive[k])
  end
  return g
end

-- one record per analyzed bee stack in cargo + storage
-- MEMORY (the robot ran out of RAM mid-run): the derived per-stack data
-- (classification, genotype, gene) is computed once per stack table and
-- reused (weak keys: it goes away with the stack), and the record list
-- itself is reused until cargo or storage actually changes.
local function beeRecords(ctx, traitList)
  local w = ctx.world
  local st0 = storage(ctx)
  local version = tostring(ctx.state.cargoGen or 0) .. "|" .. (st0 and (st0.stats.drops .. ":" .. st0.stats.sucks
    .. ":" .. st0.stats.rescans .. ":" .. st0.stats.reads) or "-") .. "|" .. table.concat(traitList, ",")
  -- traits compared BY VALUE: pbTraits builds a new table per call, and an
  -- identity check recomputed every bee's genotype on every rebuild (the
  -- discard step alone took ~350 KiB in-game and ran the robot out of RAM)
  local tkey = table.concat(traitList, ",")
  if w._recs and w._recsVersion == version then return w._recs end
  local classify = (st0 or {}).classify or legacyClassify(w)
  w._derived = w._derived or setmetatable({}, { __mode = "k" })
  local out = {}
  local function add(stack, where, slot, store)
    local d = w._derived[stack]
    if d == nil or (d and d.tkey ~= tkey) then
      local bee = stack and classify(stack)
      if not bee then w._derived[stack] = false; return end
      local ind = w.legacy.readIndividual(stack)
      -- interned (shared read-only, storage_cache.intern): a genotype is
      -- good/bad per trait, so most bees' tables are identical
      d = { bee = bee, tkey = tkey,
            genotype = SC.intern(w.traitCfg.normalizeGenotype(traitList, ind.active, ind.inactive, nil)),
            gene = SC.intern(geneOf(w, ind)) }
      w._derived[stack] = d
    end
    if not d then return end
    out[#out + 1] = {
      role = d.bee.role, size = d.bee.size, species = d.bee.species, pure = d.bee.pure,
      genotype = d.genotype, where = where, slot = slot, store = store, alleles = d.bee.alleles,
      stack = stack, gene = d.gene,
    }
  end
  for slot, stack in pairs(ctx.state.cargo or {}) do add(stack, "cargo", slot) end
  local st = storage(ctx)
  if st then
    for i, store in ipairs(st.stores) do
      for s = 1, store.size do
        if store.slots[s] then add(store.slots[s], "storage", s, i) end
      end
    end
  end
  w._recs, w._recsVersion = out, version
  return out
end
M._beeRecords = beeRecords

local function reserve(ctx)
  local gb = ctx.world.config.genebank or {}
  -- 3rd value: the perfect bee's "giga bank" = its princess + about one
  -- stack of perfect drones (user policy, 2026-11-28)
  return gb.minPrincesses or 1, gb.minDrones or 8, gb.perfectBankDrones or 64
end

-- perfect princesses sitting in apiaries as queens (T11 runs BEFORE the
-- harvest, so without this a queened perfect princess hides the bank)
local function pendingPerfect(ctx)
  local n = 0
  for _ in pairs(ctx.state.pendingPerfectQueens or {}) do n = n + 1 end
  return n
end

-- the one-genome LINE over these bees: target genome T + an isLine(bee)
local function lineOf(ctx, bees, traits)
  local w = ctx.world
  local keys = lineKeys(w)
  -- computed once per record-list version (it tallies every perfect drone)
  local T
  if bees == w._recs and w._lineVersion == w._recsVersion then
    T = w._lineT
  else
    T = PBC.lineTarget(bees, function(g) return w.breeding.isPurebred(traits, g) end, keys)
    if bees == w._recs then w._lineT, w._lineVersion = T, w._recsVersion end
  end
  return T, keys, function(b) return PBC.isLine(b, T, keys) end
end

-- X's own one-genome traitmax LINE (user, 11-29: a species' traitmax bank
-- is "an actual set" = ONE stack of identical drones + its princess): the
-- line target over X's pure bees only, cached per record-list version.
local function speciesLine(ctx, recs, traits, X)
  local w = ctx.world
  local keys = lineKeys(w)
  w._spLine = (w._spLineV == w._recsVersion and recs == w._recs) and w._spLine or {}
  w._spLineV = w._recsVersion
  local c = w._spLine[X]
  if c == nil then
    local sub = {}
    for _, r in ipairs(recs) do if r.pure and r.species == X then sub[#sub + 1] = r end end
    c = PBC.lineTarget(sub, function(g) return w.breeding.isPurebred(traits, g) end, keys) or false
    w._spLine[X] = c
  end
  local T = c or nil
  return T, keys, function(b) return T ~= nil and PBC.isLine(b, T, keys) end
end
M._speciesLine = speciesLine

-- good alleles a bee carries on the coverable traits (0..2 per trait)
local function goodCount(r, traits)
  local score = 0
  for _, t in ipairs(traits) do
    local gt = r.genotype[t]
    if gt and gt.active == "good" then score = score + 1 end
    if gt and gt.inactive == "good" then score = score + 1 end
  end
  return score
end

-- X's PURE BANK STACK genome (PBC.bankTarget: the largest identical
-- homozygous group of pure X drones, any traits), cached per record-list
-- version; + isBank(bee)
local function speciesBankStack(ctx, recs, X)
  local w = ctx.world
  local keys = lineKeys(w)
  local traits = pbTraits(ctx)
  local _, minD = reserve(ctx)
  w._spBank = (w._spBankV == w._recsVersion and recs == w._recs) and w._spBank or {}
  w._spBankV = w._recsVersion
  local c = w._spBank[X]
  if c == nil then
    c = PBC.bankTarget(recs, X, keys, function(b) return goodCount(b, traits) end, minD) or false
    w._spBank[X] = c
  end
  local T = c or nil
  return T, keys, function(b) return T ~= nil and PBC.isLine(b, T, keys) end
end
M._speciesBankStack = speciesBankStack

-- T11 / Chk3: enough perfect princesses + drones exist (any species)
function M.perfectBeeBanked(ctx)
  local w = ctx.world
  if not w.breeding then return false end
  -- T11 runs BEFORE T7 on a run's first descent: plan the donor set now so a
  -- run started from a perfect-banked state goes straight to the spread loop
  if not ctx.state.traitmaxPlan and w.config.mutationGraph and w.traitmax then
    M.shortestMutatePathToPerfectAlleles(ctx)
  end
  if not ctx.state.traitmaxPlan then return false end
  local traits = pbTraits(ctx)
  if #traits == 0 then return false end
  local minP, _, bankD = reserve(ctx)
  -- giga banked = ONE stack: >= bankD drones of the one homozygous line
  -- genome + a princess of it (a queened line princess counts)
  local bees = beeRecords(ctx, traits)
  local T, keys = lineOf(ctx, bees, traits)
  local ok = PBC.lineBanked(bees, T, keys, minP, bankD, pendingPerfect(ctx))
  return ok
end

local fert1Species -- defined below (the X traitmax breed); used by p1 and p3
-- p1: traits, census, and whether a donor needs growing first
function M.computePerfectTraits(ctx)
  bump(ctx, "computePerfectTraits")
  local w = ctx.world
  readCargo(ctx)
  local traits = pbTraits(ctx)
  local bees = beeRecords(ctx, traits)
  local minP, minD, bankD = reserve(ctx)
  local stock = PBC.pureStock(bees)
  local p, d = PBC.perfectCount(bees, function(g) return w.breeding.isPurebred(traits, g) end)
  p = p + pendingPerfect(ctx)
  local T, keys, isLine = lineOf(ctx, bees, traits)
  local _, lp, ld = PBC.lineBanked(bees, T, keys, minP, bankD, pendingPerfect(ctx))
  ctx.state.pb = { traits = traits, bees = bees, T = T, keys = keys, isLine = isLine }
  -- a donor is only worth spending once it has a DRONE surplus; grow it
  -- (pure x pure of its own species: the princess returns pure) until then
  ctx.state.pbGrowSpecies = nil
  local donors = {}
  for sp in pairs((ctx.state.traitmaxPlan or {}).donorSet or {}) do donors[#donors + 1] = sp end
  table.sort(donors)
  -- a grow cross spends one drone and returns `fertility` drones, so a donor
  -- whose pure bees have fertility 1 can never grow its drone count (in-game:
  -- Rocky, 25 grow cycles stuck at 16 drones). Skip growing it: PB then works
  -- its alleles in through a SPARE princess or surplus instead.
  local function canGrow(sp)
    for _, b in ipairs(bees) do
      if b.pure and b.species == sp and b.stack then
        local ind = w.legacy.readIndividual(b.stack)
        local fa, fi = ind and ind.active and ind.active.fertility, ind and ind.inactive and ind.inactive.fertility
        if type(fa) == "number" and type(fi) == "number" then return math.max(fa, fi) >= 2 end
      end
    end
    return true
  end
  -- DONOR ALLELES FIRST (user, 2026-11-30, tools/donor_sim.lua): a donor
  -- counts as banked by species alone, but the combine needs the allele it
  -- was chosen for. Species-only breeding (mutation hybrid -> pure) keeps
  -- the species and silently drops a recessive donated allele (Machinist's
  -- Fastest under Industrious' dominant Slower: ~36% of "banked" donors had
  -- no Fastest left). Until a donor has a pure princess AND a pure drone
  -- homozygous good on every trait it donates, it gets the X TRAITMAX BREED
  -- over species + those traits (the Rocky logic: ~90-95% in ~17 rounds).
  -- Applies to every donor and every trait the config puts in the traitmax.
  -- PARALLEL: each apiary takes the failing donor with the fewest OTHER
  -- apiaries already breeding it (claims), at most config.donorApiaries
  -- (default 2, what tools/donor_sim.lua ran) per donor; past that the
  -- apiary does the normal loop below.
  ctx.state.pbDonorSpecies, ctx.state.pbDonorTraits = nil, nil
  local here, onIt = M._siteKey(ctx.state.currentSite), {}
  for key, j in pairs(ctx.state.siteJobs or {}) do
    if key ~= here and j.species then onIt[j.species] = (onIt[j.species] or 0) + 1 end
  end
  local cap, bestN = tonumber(w.config.donorApiaries) or 2, nil
  for _, sp in ipairs(donors) do
    local dt = M.donorTraits(ctx, sp, traits)
    local n = onIt[sp] or 0
    -- a FERTILITY-1 donor is never re-bred: its pure bees can't multiply,
    -- so the combine spends them directly (selectQualityDrone) and its bank
    -- running out is expected, not a lost allele
    if #dt > 0 and n < cap and (bestN == nil or n < bestN) and not fert1Species(ctx, bees, sp)
        and not M.donorAllelesBanked(bees, sp, dt) and M.hasCarrierPrincess(bees, sp) then
      ctx.state.pbDonorSpecies, ctx.state.pbDonorTraits, bestN = sp, dt, n
    end
  end
  for _, sp in ipairs(donors) do
    local r = stock[sp]
    if not ctx.state.pbDonorSpecies and r and r.princesses >= 1 and r.drones >= 1 and r.drones <= minD
        and canGrow(sp) then
      ctx.state.pbGrowSpecies = sp
      break
    end
  end
  return string.format("pb: %d coverable trait(s), perfect %dP/%dD, line (one identical stack) %dP/%dD of %d/%d%s%s",
    #traits, p, d, lp, ld, minP, bankD,
    ctx.state.pbDonorSpecies and string.format(", donor %s lacks banked %s", ctx.state.pbDonorSpecies,
      table.concat(ctx.state.pbDonorTraits, "/")) or "",
    ctx.state.pbGrowSpecies and (", grow donor " .. ctx.state.pbGrowSpecies) or "")
end

-- the traits donor species `sp` supplies (traitmaxPlan.perTrait), limited to
-- the coverable traits the loop works on
function M.donorTraits(ctx, sp, traits)
  local per = (ctx.state.traitmaxPlan or {}).perTrait or {}
  local active, out = {}, {}
  for _, t in ipairs(traits or {}) do active[t] = true end
  for t, d in pairs(per) do if d == sp and active[t] then out[#out + 1] = t end end
  table.sort(out)
  return out
end

local function ggOn(r, dt)
  for _, t in ipairs(dt) do
    local g = r.genotype and r.genotype[t]
    if not (g and g.active == "good" and g.inactive == "good") then return false end
  end
  return true
end
M._ggOn = ggOn

-- a donor's bank carries what it donates: >= 1 pure princess and >= 1 pure
-- drone (outside apiaries) homozygous good on every donated trait. A pure
-- GG x pure GG grow then only ever breeds pure GG offspring.
function M.donorAllelesBanked(bees, sp, dt)
  local p, d = false, false
  for _, r in ipairs(bees) do
    if r.pure and r.species == sp and r.where ~= "apiary" and ggOn(r, dt) then
      if r.role == "princess" then p = true elseif r.role == "drone" then d = true end
    end
  end
  return p and d
end

-- any princess carrying sp (pure or hybrid): the donor breed has material
function M.hasCarrierPrincess(bees, sp)
  for _, r in ipairs(bees) do
    if r.role == "princess" and r.where ~= "apiary" and (r.species == sp or (r.alleles or {})[sp]) then
      return true
    end
  end
  return false
end

-- pbDonor: the X traitmax breed on the donor over species + donated traits
function M.donorBreedJob(ctx)
  bump(ctx, "donorBreedJob")
  local sp, dt = ctx.state.pbDonorSpecies, ctx.state.pbDonorTraits or {}
  local recs = (ctx.state.pb or {}).bees or beeRecords(ctx, pbTraits(ctx))
  local job = M._xTraitmaxJob(ctx, sp, recs, dt, { pureInPool = true, carrierOnly = true })
  if job.type == "imprint" then
    job.donor = sp
    -- the pair's alleles on what the breed scores (species + donated
    -- traits): the load line only names the drone's ACTIVE species, so a
    -- "Common" drone could be a Common/Industrious hybrid carrying Fastest
    local function alle(r)
      local ind = r and r.stack and ctx.world.legacy.readIndividual(r.stack)
      if not ind then return "?" end
      local a, i = ind.active or {}, ind.inactive or {}
      local function nm(v) return type(v) == "table" and (v.name or v.uid) or v end
      local parts = { tostring(nm(a.species)) .. "/" .. tostring(nm(i.species)) }
      for _, t in ipairs(dt) do parts[#parts + 1] = t .. " " .. tostring(nm(a[t])) .. "/" .. tostring(nm(i[t])) end
      return table.concat(parts, " ")
    end
    print(string.format("[donor] %s: princess %s x drone %s", sp, alle(job.princess), alle(job.drone)))
  end
  if job.type == "imprint" then job.kind = "donor breed " .. sp .. " + " .. table.concat(dt, "/") .. " (" .. job.kind .. ")" end
  ctx.state.currentJob = job
  if job.type == "blocked" then return "donor breed " .. sp .. ": " .. tostring(job.need) .. " -- combine instead" end
  return "job = " .. job.kind
end

-- p2: the apiary's own unmated princess, else the best spendable princess
function M.selectQualityPrincess(ctx)
  bump(ctx, "selectQualityPrincess")
  local w, site = ctx.world, ctx.state.currentSite
  local pb = ctx.state.pb or {}
  ctx.state.pbPrincess, ctx.state.pbBlocked = nil, nil
  if not site then return "no_site" end
  local purity = function(g) return w.legacy.purityOf(pb.traits, g) end
  -- a housing known EMPTY (nothing loaded since it was found empty) has no
  -- queen and no princess of its own: plan from here, no flight. Before,
  -- every traitmax descent flew to every housing just to read its empty
  -- princess slot (Molly 2026-12-02: "visiting every alveary even though
  -- there's nothing in them"); the load (enqueueQuality) flies there itself.
  local ind
  if not M.knownEmpty(ctx, site) then
    if not w.nav.gotoXZ(site.x, site.z) then return "nav_failed_to_apiary" end
    local down = w.sides.down
    local guard = w.legacy.apiaryLoadGuard(down, site)
    if guard then ctx.state.pbBlocked = guard; return "apiary busy: " .. tostring(guard) end
    ind = w.legacy.readSideSlot(down, 1)
  end
  if ind then
    local g = w.traitCfg.normalizeGenotype(pb.traits, ind.active, ind.inactive, nil)
    ctx.state.pbPrincess = { role = "princess", where = "apiary", genotype = g, size = 1, ind = ind }
    return string.format("princess: the apiary's own (purity %.2f)", purity(g))
  end
  -- APIARY CLAIMS: the perfect bee is ONE tree; a second apiary on it is
  -- not a parallel use case
  if M._busyElsewhere(ctx)["@perfect"] then
    ctx.state.pbBlocked = "idle: no parallel job (perfect bee in another apiary)"
    return "idle: no parallel job (perfect bee in another apiary)"
  end
  local minP, minD, bankD = reserve(ctx)
  -- once the perfect bank is met, its last perfect princess is reserve too:
  -- re-queening her every round hid her from T11 (which runs before the
  -- harvest), so the robot never left this loop (in-game, rounds 3-7)
  local isPerfect = function(g) return w.breeding.isPurebred(pb.traits, g) end
  local banked = pb.T and PBC.lineBanked(pb.bees or {}, pb.T, pb.keys, minP, bankD, pendingPerfect(ctx))
  local guardFn = banked and isPerfect or nil
  local princesses = PBC.spendable(pb.bees or {}, minP, minD, guardFn,
    { perfectMinD = bankD, bankFn = banked and pb.isLine or nil })
  -- the USER'S PRINCESS SCORE (2026-11-30, pb_core.princessScore) first;
  -- among equal scores, the one closest to the line genome (converges the
  -- perfect line on ONE stackable genome)
  local pscore = {}
  for _, b in ipairs(princesses) do
    local ind = b.stack and w.legacy.readIndividual(b.stack)
    pscore[b] = PBC.princessScore(b.genotype or {}, pb.traits or {}, PBC.fert1Alleles(ind))
  end
  local byGeno = {}
  for _, b in ipairs(princesses) do if b.genotype then byGeno[b.genotype] = pscore[b] end end
  local best = PBC.pickPrincess(princesses, function(g) return byGeno[g] or 0 end)
  if best and pb.T then
    local top = pscore[best]
    for _, b in ipairs(princesses) do
      if pscore[b] == top and PBC.lineScore(b, pb.T, pb.keys) > PBC.lineScore(best, pb.T, pb.keys) then
        best = b
      end
    end
  end
  local score = best and purity(best.genotype) or 0
  if not best then
    ctx.state.pbBlocked = "no spendable princess"
    print("[pb-diag] no spendable princess: " ..
      table.concat(PBC.explainPrincesses(pb.bees or {}, minP, minD, guardFn), "; "))
    return "no spendable princess (reserves are never used)"
  end
  ctx.state.pbPrincess = best
  return string.format("princess: %s %s s%d (purity %.2f, line %d/%d, %d candidate(s))", best.species,
    best.where, best.slot, score, PBC.lineScore(best, pb.T, pb.keys or {}), 2 * #(pb.keys or {}), #princesses)
end

-- p3: BB.selectBestDrone over every spendable drone -> the quality job
function M.selectQualityDrone(ctx)
  bump(ctx, "selectQualityDrone")
  local w = ctx.world
  local pb, princess = ctx.state.pb or {}, ctx.state.pbPrincess
  if not princess then
    ctx.state.currentJob = { type = "blocked", need = ctx.state.pbBlocked or "no princess" }
    return "job = blocked: " .. ctx.state.currentJob.need
  end
  local minP, minD, bankD = reserve(ctx)
  local banked = pb.T and PBC.lineBanked(pb.bees or {}, pb.T, pb.keys, minP, bankD, pendingPerfect(ctx))
  -- a fertility-1 DONOR's drones are free to spend (PBC.spendable freeSpecies)
  local free = {}
  for sp in pairs((ctx.state.traitmaxPlan or {}).donorSet or {}) do
    if fert1Species(ctx, pb.bees or {}, sp) then free[sp] = true end
  end
  local _, drones = PBC.spendable(pb.bees or {}, minP, minD, nil,
    { perfectMinD = bankD, bankFn = banked and pb.isLine or nil, freeSpecies = free, stackKeys = lineKeys(w),
      stackRank = function(b) return goodCount(b, pbTraits(ctx)) end })
  -- CONVERGE: a perfect princess gets the perfect drone closest to the line
  -- genome (homozygous T on every chromosome = identical, stackable young)
  if pb.T and princess.gene and w.breeding.isPurebred(pb.traits, princess.genotype) then
    -- LINE FLOOR (user, 2026-12-01): converge may dip into the 64-drone
    -- giga line, but never below lineFloorDrones (16) line drones in storage
    local floor = (w.config.genebank or {}).lineFloorDrones or 16
    local lineD = 0
    for _, b in ipairs(pb.bees or {}) do
      if b.role == "drone" and b.where ~= "apiary" and pb.isLine and pb.isLine(b) then
        lineD = lineD + (b.size or 1)
      end
    end
    local best, bs
    for _, b in ipairs(drones) do
      if w.breeding.isPurebred(pb.traits, b.genotype)
          and (lineD > floor or not (pb.isLine and pb.isLine(b))) then
        local s = PBC.lineScore(b, pb.T, pb.keys) * 1000 + b.size
        if not best or s > bs then best, bs = b, s end
      end
    end
    if best then
      ctx.state.currentJob = { type = "quality", princess = princess, drone = best, score = 0 }
      return string.format("job = converge line: princess %s(%s) line %d/%d x drone %s %s s%d line %d/%d",
        tostring(princess.species), princess.where, PBC.lineScore(princess, pb.T, pb.keys), 2 * #pb.keys,
        best.species, best.where, best.slot, PBC.lineScore(best, pb.T, pb.keys), 2 * #pb.keys)
    end
  end
  local pool = {}
  for i, b in ipairs(drones) do pool[#pool + 1] = { id = "d" .. i, genotype = b.genotype, _rec = b } end
  if #pool == 0 then
    ctx.state.currentJob = { type = "blocked", need = "no spendable drone" }
    return "job = blocked: no spendable drone"
  end
  local endgame = w.breeding.isPhenotypicallyPerfect(pb.traits, princess.genotype)
  local best, score, all = w.breeding.selectBestDrone(pb.traits, princess.genotype, pool, endgame,
    w.traitCfg.weights)
  -- INFERTILITY TIEBREAK (tools/strategy_sim.lua, 2026-11-29): -0.5 per
  -- fertility-1 allele on the DRONE, so among drones offering the same new
  -- alleles a fertile one wins (sim: 85% -> 92% of runs finish). Never on
  -- the princess: an infertile princess (Rocky) can be the only source of a
  -- trait, and ranking her down deadlocked every sim run.
  local penalty = tonumber(w.config.infertileDronePenalty) or 0.5
  -- LINE TIEBREAK (tools/traitmax_sim.lua "+line", 2026-11-30): + up to
  -- config.lineTiebreak (0.4) for a drone whose non-target chromosomes
  -- match the princess's, so the young converge on one stackable genome
  local lineW = tonumber(w.config.lineTiebreak) or 0.4
  if (penalty > 0 or lineW > 0) and all then
    local pInd = princess.ind or (princess.stack and w.legacy.readIndividual(princess.stack))
    local bs
    for _, e in ipairs(all) do
      local rec = e.drone._rec
      local ind = rec and rec.stack and w.legacy.readIndividual(rec.stack)
      local s = e.score - penalty * PBC.fert1Alleles(ind) + lineW * PBC.neutralMatch(pInd, ind, pb.traits)
      if not bs or s > bs then best, bs, score = e.drone, s, e.score end
    end
  end
  if not best then
    ctx.state.currentJob = { type = "blocked", need = "no viable drone" }
    return "job = blocked: no viable drone"
  end
  local d = best._rec
  ctx.state.currentJob = { type = "quality", princess = princess, drone = d, score = score }
  return string.format("job = quality: princess %s(%s) x drone %s %s s%d (score %.1f%s)",
    tostring(princess.species or "apiary"), princess.where, d.species, d.where, d.slot, score or 0,
    endgame and ", endgame" or "")
end

-- bring a chosen storage bee into cargo (princess: 1; drone: whole stack)
local function intoCargo(ctx, rec, wholeStack)
  if rec.where == "cargo" then return rec.slot end
  local st = storage(ctx)
  if rec.where ~= "storage" or not st then return nil, "not_in_cargo" end
  local free = freeCargoSlot(ctx)
  if not free then return nil, "cargo_full" end
  local moved = st:withdraw(rec.store, rec.slot, (not wholeStack) and 1 or nil, free)
  syncFromCache(ctx, st)
  if not moved or moved <= 0 then return nil, "withdraw_failed" end
  return free
end

local function enqueueQuality(ctx)
  local w, job, site = ctx.world, ctx.state.currentJob, ctx.state.currentSite
  local pSlot, dSlot, why
  if job.princess.where ~= "apiary" then
    pSlot, why = intoCargo(ctx, job.princess, false)
    if not pSlot then readCargo(ctx); return "quality_fetch_princess_failed:" .. tostring(why) end
  end
  dSlot, why = intoCargo(ctx, job.drone, true)
  if not dSlot and why == "cargo_full" then
    -- make room the way the climb path does (offload surplus to storage),
    -- keeping the princess we just fetched, then retry once (in-game every
    -- upgrade failed on a full cargo for a whole run)
    local keep = pSlot and w.ic.getStackInInternalSlot(pSlot)
    print("[quality] cargo full: " .. M.depositToStorage(ctx))
    if pSlot and keep then
      -- the princess may have been offloaded: find her again by signature
      local sig, found = SC.signature(keep), nil
      for slot = 1, w.robotLib.inventorySize() do
        local st = w.ic.getStackInInternalSlot(slot)
        if st and SC.signature(st) == sig then found = slot; break end
      end
      if not found then readCargo(ctx); return "quality_princess_offloaded_while_making_room" end
      pSlot = found
    end
    dSlot, why = intoCargo(ctx, job.drone, true)
  end
  if not dSlot then readCargo(ctx); return "quality_fetch_drone_failed:" .. tostring(why) end
  local refused = envRefused(ctx, pSlot)
  if refused then readCargo(ctx); return refused end
  local fwait = ensureFoundation(ctx, site, job.princess.species, job.drone.species, ctx.state.currentSpreadTarget)
  if fwait then readCargo(ctx); return fwait end
  if not w.nav.gotoXZ(site.x, site.z) then return "nav_failed_to_apiary" end
  local down = w.sides.down
  local guard = w.legacy.apiaryLoadGuard(down, site)
  if guard then readCargo(ctx); return guard end
  -- DRONE FIRST, then the princess: Forestry mates a princess with
  -- whatever sits in the drone slot the moment she lands in the queen
  -- slot. Princess-first mated her with the previous load's leftover drone
  -- (in-game: "x Diligent" bred Machinist offspring, grow pairs of pure
  -- Cultivated gave Noble/Diligent hybrids, and every apiary kept a lone
  -- unused drone -- the one we meant to load).
  local dStack = w.ic.getStackInInternalSlot(dSlot)
  if dStack and (dStack.size or 1) > 1 then
    local free = freeCargoSlot(ctx, pSlot and { [pSlot] = true } or nil)
    if not free then readCargo(ctx); return "cargo_full_cannot_split_drone_stack" end
    w.robotLib.select(dSlot)
    w.robotLib.transferTo(free, 1)
    dSlot = free
  end
  w.robotLib.select(dSlot)
  if not w.beekeeper.swapDrone(down) then readCargo(ctx); return "swap_drone_failed" end
  if pSlot then
    w.robotLib.select(pSlot)
    if not w.beekeeper.swapQueen(down) then readCargo(ctx); return "swap_queen_failed" end
  end
  if job.upgrade then
    -- pure X x pure X: the princess comes back pure X, so count her as a
    -- pending pure princess while she breeds (like a grow queen)
    ctx.state.pendingGrowQueens = ctx.state.pendingGrowQueens or {}
    ctx.state.pendingGrowQueens[site.name or (site.x .. ":" .. site.z)] = job.upgrade
  end
  -- APIARY CLAIMS: a spread job claims its species, a perfect-bee job the
  -- perfect line ("@perfect"), until this apiary's offspring is harvested
  claimSite(ctx, site, job.bankStack and "bankStack" or job.type,
    job.donor or (job.type == "imprint" and ctx.state.currentSpreadTarget) or "@perfect")
  local traits = pbTraits(ctx)
  local T, keys = nil, nil
  if w.breeding and #traits > 0 then T, keys = lineOf(ctx, beeRecords(ctx, traits), traits) end
  if T and job.princess.gene and PBC.isLine(job.princess, T, keys) then
    ctx.state.pendingPerfectQueens = ctx.state.pendingPerfectQueens or {}
    ctx.state.pendingPerfectQueens[site.name or (site.x .. ":" .. site.z)] = true
  end
  readCargo(ctx)
  return string.format("loaded %s at %s: princess %s x drone %s (score %.1f)", job.type, tostring(site.name),
    pSlot and ("s" .. pSlot) or "(apiary's own)", job.drone.species, job.score or 0)
end

-- --------------------------------------------------------------------- --
-- SPREAD loop (core/nodes/s2.lua): imprint the perfect bee's good alleles
-- onto each banked species X, one trait at a time (legacy runPerfectSite's
-- INTRODUCE / HOMOZYGIZE selection, core s2_combine_core + s2_pair_select).
-- Pools come from cargo + storage (storage cache, no I/O). Same genebank
-- reserve rule as the perfect-bee loop: a species' last pure princesses /
-- last minD pure drones are never bred away.
-- --------------------------------------------------------------------- --

local function w_isPerfect(ctx, traits, genotype)
  return ctx.world.breeding ~= nil and #traits > 0 and ctx.world.breeding.isPurebred(traits, genotype)
end

local function combineOpts(ctx, target)
  local w = ctx.world
  return { target = target, traitOrder = pbTraits(ctx), isGood = w.traitCfg.isGoodValue,
           speciesKey = w.traitCfg.speciesKey }
end

-- Combine genomes for ONE target species X (memory: the robot ran out of
-- RAM building one for every bee on every call):
--   full   = X's pure bees (all q1's stage / done check looks at)
--   usable = spendable princesses + spendable drones that carry X or a
--            good allele (all q2-q5 can pick)
-- { species=, [trait]= raw values, _princess=, _rec=<pb_core record> },
-- built on the fly and dropped after the descent.
local function combinePools(ctx, target)
  local w = ctx.world
  local traits = pbTraits(ctx)
  local recs = untaken(ctx, beeRecords(ctx, traits))
  local minP, minD, bankD = reserve(ctx)
  -- the perfect bank (line princess + bankD line drones) is reserve; every
  -- species' bank princess is never bred, only replaced by a pure
  -- traitmaxxed one (pb_core.spendable's bank princess rule)
  local _, _, isLine = lineOf(ctx, recs, traits)
  local sp, sd = PBC.spendable(recs, minP, minD,
    function(g) return w.breeding.isPurebred(traits, g) end,
    { perfectMinD = bankD, bankFn = isLine, stackKeys = lineKeys(w),
      stackRank = function(b) return goodCount(b, pbTraits(ctx)) end })
  local spendable = {}
  for _, r in ipairs(sp) do spendable[r] = true end
  for _, r in ipairs(sd) do spendable[r] = true end
  local function hasGood(r)
    for _, t in ipairs(traits) do
      local gt = r.genotype[t]
      if gt and (gt.active == "good" or gt.inactive == "good") then return true end
    end
    return false
  end
  local function genome(r)
    local ind = r.stack and w.legacy.readIndividual(r.stack)
    if not ind then return nil end
    local g = { species = { active = ind.active.species, inactive = ind.inactive.species },
                _princess = (r.role == "princess"), _rec = r }
    for _, t in ipairs(traits) do g[t] = { active = ind.active[t], inactive = ind.inactive[t] } end
    return g
  end
  local full, usable = {}, {}
  -- MEMORY: drones with an identical genome are interchangeable for the
  -- selectors, so only the first of each enters the usable pool (in-game the
  -- pool held 186 entries, mostly look-alike Diligent stacks, and the S2
  -- descent left 13 KiB free)
  local seenDrone = {}
  for _, r in ipairs(recs) do
    local pureX = r.pure and r.species == target
    local carriesX = (r.alleles or {})[target] ~= nil
    local want = spendable[r] and (r.role == "princess" or carriesX or hasGood(r))
    if want and r.role ~= "princess" and not pureX then
      local key = r.stack and SC.signature(r.stack)
      if key then
        if seenDrone[key] then want = false else seenDrone[key] = true end
      end
    end
    if pureX or want then
      local g = genome(r)
      if g then
        if pureX then full[#full + 1] = g end
        if want then usable[#usable + 1] = g end
      end
    end
  end
  return full, usable
end

-- Reach: the spread targets = every species already banked (>= 1 pure
-- princess, apiary grow queens included). Unowned species need the climb
-- (rainbow) first; that is not this loop's job.
-- The species the CLIMB banked: base species + every species on the
-- mutation paths to the traitmax donors (legacy planBreedingTree via
-- buildSchedulerState). A species that turns up by chance (in-game:
-- Diligent) is not a spread target; it waits for the next climb.
local function climbSpecies(ctx, cen)
  local w = ctx.world
  local set = {}
  local plan = ctx.state.traitmaxPlan
  if not (plan and w.config.mutationGraph) then return nil end
  for donor in pairs(plan.donorSet or {}) do
    local st = w.legacy.buildSchedulerState(w.config, ctx.state.currentSite, cen.summary, cen.convertible,
      donor, cen.convertibleDrones)
    set[donor] = true
    for sp in pairs(st.baseSpecies or {}) do set[sp] = true end
    for _, step in ipairs(st.steps or {}) do
      set[step.result], set[step.princess], set[step.drone] = true, true, true
    end
  end
  return set
end

function M.getAllReachableSpecies(ctx)
  bump(ctx, "getAllReachableSpecies")
  readCargo(ctx)
  local cen = refreshCensus(ctx)
  local climbed = climbSpecies(ctx, cen)
  local set, n, skipped, gone = {}, 0, {}, {}
  if climbed then
    -- EVERY species the climb banked stays a target until it is perfected,
    -- whether or not it still has a pure princess: perfecting X may breed X's
    -- reserve princess away (her offspring can come back hybrid), and the
    -- old "has a pure princess" filter then silently dropped X from the list
    -- (in-game: spread_complete with 0 pure species left). X is re-seeded from
    -- its reserve drones / carriers; a species with no bee at all is skipped.
    for sp in pairs(climbed) do
      local rec = (cen.summary or {})[sp] or {}
      local present = (rec.purePrincesses or 0) + (rec.pureDrones or 0)
        + ((cen.convertible or {})[sp] or 0) + ((cen.convertibleDrones or {})[sp] or 0)
      if present > 0 then set[sp] = true; n = n + 1 else gone[#gone + 1] = sp end
    end
    -- BFS CLIMB (user, 2026-11-29): every other species with a pure bee
    -- (banked by the BFS climb, or turned up by chance) is a target too, so
    -- its 1/16 traitmax bank is built like the climbed ones. Species with no
    -- recipe and no drone (a spawned princess) are kept off the list.
    local graph = ctx.world.config.mutationGraph or {}
    ctx.state.bfsSpecies = {}
    for sp, rec in pairs(cen.summary or {}) do
      local pP, pD = rec.purePrincesses or 0, rec.pureDrones or 0
      if not climbed[sp] and (pP + pD) > 0 then
        if pD > 0 or (graph.byResult or {})[sp] then
          set[sp] = true; n = n + 1; ctx.state.bfsSpecies[sp] = true
        else
          skipped[#skipped + 1] = sp
        end
      end
    end
  else
    for sp, rec in pairs(cen.summary or {}) do
      if (rec.purePrincesses or 0) >= 1 then set[sp] = true; n = n + 1 end
    end
  end
  -- STAGE 1 (mc/stage.lua, user 2026-12-02): only the stage targets
  -- (Imperial) get the traitmax spread; the other banked species stay pure
  -- banks. An unbanked target is climbed by Sel2's BFS climb (the climb list
  -- is cut down to its tree).
  local stageNote = ""
  if Stage.isStageOne(ctx.world.config) then
    local kept, dropped = {}, 0
    for sp in pairs(set) do
      if Stage.isTarget(ctx.world.config, sp) then kept[sp] = true else dropped = dropped + 1 end
    end
    set, n = kept, 0
    for _ in pairs(kept) do n = n + 1 end
    local bs = {}
    for sp in pairs(ctx.state.bfsSpecies or {}) do if kept[sp] then bs[sp] = true end end
    ctx.state.bfsSpecies = bs
    stageNote = string.format(" [stage 1: %s only, %d other banked species not spread]",
      table.concat(Stage.settings(ctx.world.config).targets, ","), dropped)
  end
  table.sort(skipped)
  table.sort(gone)
  ctx.state.reachable = set
  local nb = 0
  for _ in pairs(ctx.state.bfsSpecies or {}) do nb = nb + 1 end
  return string.format("spread targets: %d species (%d by the BFS climb)%s%s%s", n, nb,
    #skipped > 0 and (" (no recipe, no drone: " .. table.concat(skipped, ",") .. ")") or "",
    #gone > 0 and (" (NO bees left of: " .. table.concat(gone, ",") .. ")") or "", stageNote)
end

-- Sel2 (user bank policy, 2026-11-29): every spread target gets a class
-- (pb_core.spreadClass): done / wait / build / rebank / upgrade / imprint /
-- seed. Work order: BUILD a species below its 1/16 pure bank first, then
-- REBANK one with no pure drone, then spread traitmax onto banked ones
-- (upgrade, imprint), then seed. A species is DONE with a 1/16 TRAITMAX
-- bank. A target whose job is blocked (no spare princess, no recipe) or a
-- seed target with no X drone goes last, so it never stalls the others.
function M.selectNextTargetSpecies(ctx)
  bump(ctx, "selectNextTargetSpecies")
  local targets = {}
  for sp in pairs(ctx.state.reachable or {}) do targets[#targets + 1] = sp end
  table.sort(targets)
  local traits = pbTraits(ctx)
  local hasDrone = {}
  for _, r in ipairs(beeRecords(ctx, traits)) do
    if r.role == "drone" then
      for a in pairs(r.alleles or { [r.species] = true }) do hasDrone[a] = true end
    end
  end
  ctx.state.spreadBanked = ctx.state.spreadBanked or {}
  local pick, pickRank, left, notes, waits = nil, nil, 0, {}, {}
  -- APIARY CLAIMS: a species another apiary is already breeding is not
  -- this apiary's job (one apiary per species / bank)
  local busy, busyList = M._busyElsewhere(ctx), {}
  ctx.state.spreadIdle = nil
  -- THE WIKI METHOD runs in PARALLEL (user, 2026-12-01: "parallelize a bunch
  -- of traitmaxxed princesses, then each one is only 'used' once"): a target
  -- at its traitmax stage may take several apiaries, each with its own
  -- princess (princessTakenThisRound), after the targets no apiary is on yet
  local wikiPar = ctx.world.config.traitmaxMethod == "wiki"
  local failed = ctx.state.failedThisRound or {}
  for _, sp in ipairs(targets) do
    local class = M._spreadStatus(ctx, sp)
    local shared = busy[sp] and wikiPar and class == "imprint" and not failed[sp]
    if shared then
      local job = M._spreadJob(ctx, sp)
      if not job or job.type == "blocked" then shared = false end
    end
    if class == "done" then
      ctx.state.spreadBanked[sp] = true
    elseif shared then
      left = left + 1
      local rank = (PBC.SPREAD_ORDER[class] or 9) + 5
      notes[#notes + 1] = sp .. "=" .. tostring(class) .. "(wiki, shared)"
      if not pickRank or rank < pickRank then pick, pickRank = sp, rank end
    elseif busy[sp] then
      left = left + 1
      busyList[#busyList + 1] = sp
    elseif class == "wait" then
      left = left + 1
      waits[#waits + 1] = sp
    else
      left = left + 1
      local rank = PBC.SPREAD_ORDER[class] or 9
      local blocked
      local bfsSeed = class == "seed" and (ctx.state.bfsSpecies or {})[sp]
      if class == "rebank" or class == "build" or bfsSeed then -- build: a fertility-1 princess blocks (Rocky)
        local job = M._spreadJob(ctx, sp)
        if not job or job.type == "blocked" then blocked = job and job.need or "blocked" end
      elseif class == "seed" and not hasDrone[sp] then
        blocked = "no drones"
      end
      if blocked then rank = rank + 10 end
      notes[#notes + 1] = sp .. "=" .. tostring(class) .. (blocked and ("(" .. blocked .. ")") or "")
      if not pickRank or rank < pickRank then pick, pickRank = sp, rank end
    end
  end
  -- BFS CLIMB: nothing left to spread onto (all done, breeding, or blocked)
  -- -> climb one layer out to a new species. It joins the targets and is
  -- bred like a rebank: spare princess -> parent A -> A x B -> fix carriers.
  local climbNote
  if not pick or pickRank >= 10 then
    local X, frontier = M.bfsClimbTarget(ctx)
    -- the first frontier species no other apiary is already climbing
    if X and busy[X] then
      X = nil
      for _, e in ipairs(frontier or {}) do
        if not busy[e.species] then X = e.species; break end
      end
    end
    if X then
      ctx.state.bfsSpecies = ctx.state.bfsSpecies or {}
      ctx.state.bfsSpecies[X] = true
      local job = M._spreadJob(ctx, X)
      if job and job.type ~= "blocked" or not pick then
        pick, pickRank = X, 0
        ctx.state.reachable = ctx.state.reachable or {}
        ctx.state.reachable[X] = true
        left = left + 1
        climbNote = " BFS climb -> " .. X .. (job and job.type == "blocked" and (" (" .. tostring(job.need) .. ")") or "")
      end
    end
  end
  -- HARVEST-ONLY PICK (2026-11-30, Billy rounds 101-117): the only target
  -- left was waiting on its own queen (Resilient's bank cross) and every BFS
  -- candidate was deferred, so Sel2 picked nothing -> no Visit2 -> the queen's
  -- young were never harvested -> it waited forever. Pick the waiting target:
  -- Visit2 harvests, q1 reports "is wait" and loads nothing.
  if not pick and #waits > 0 then
    pick, pickRank = waits[1], 99
    climbNote = (climbNote or "") .. " (harvest-only: " .. waits[1] .. " is breeding)"
  end
  -- every open target is claimed by another apiary: still visit this one
  -- (harvest its young), but load nothing (q1 reads spreadIdle)
  if not pick and #busyList > 0 then
    pick, pickRank = busyList[1], 99
    ctx.state.spreadIdle = true
    climbNote = (climbNote or "") .. " (idle: no parallel job, other apiaries on "
      .. table.concat(busyList, ",") .. ")"
  end
  ctx.state.currentSpreadTarget = pick
  local tail = (#notes > 0 and (" [" .. table.concat(notes, ", ") .. "]") or "")
    .. (#waits > 0 and (" waiting: " .. table.concat(waits, ",")) or "")
    .. (#busyList > 0 and (" elsewhere: " .. table.concat(busyList, ",")) or "") .. (climbNote or "")
  if not pick then
    if left > 0 then return "spread: every remaining target is breeding" .. tail end
    return "spread_complete (" .. #targets .. " species have a 1/16 traitmax bank)"
  end
  ctx.state.combineOpts = combineOpts(ctx, pick)
  local full, usable = combinePools(ctx, pick)
  ctx.state.combinePoolFull = full
  ctx.state.combinePool = usable -- q2-q5 select ONLY from spendable bees
  return string.format("spread target: %s (%d remaining, pool %d spendable / %d)%s", pick, left,
    #usable, #full, tail)
end

-- q1: stage over ALL bees (a reserve X-pure bee still shows how far X got)
-- the upgrade pair for species X: a plain pure X princess (not in an
-- apiary) and the pure X drone with the most good alleles (a perfect one
-- first). Only starts once X has a perfect pure bee (drone or princess
-- offspring of an earlier upgrade); after that the best pure X drone keeps
-- it going (in-game the one perfect drone was spent on the first cross and
-- the loop stalled with half-good offspring). nil = nothing to upgrade.
-- drone quality for the bank cross / rebank: traitmax first, then good
-- alleles; a LINE drone (the giga bank's one genome) beats other traitmax
-- drones so line x line stays one identical stack
-- traitmax drones rank by X's line next: a line drone first, then the
-- closest to the line genome, so the bank converges on ONE stack
-- BT (the BUILD): a non-traitmax drone ranks by closeness to X's bank stack
-- genome first (so the 16 converge on ONE identical stack), good alleles
-- as the tiebreak
local function droneScore(ctx, traits, isLine, T, keys, BT)
  return function(b)
    if not w_isPerfect(ctx, traits, b.genotype) then
      if BT then return PBC.lineScore(b, BT, keys) + goodCount(b, traits) / 100 end
      return goodCount(b, traits)
    end
    return 100 + ((isLine and b.gene and isLine(b)) and 100 or 0) + (T and PBC.lineScore(b, T, keys) or 0)
  end
end

-- X's bank class (pb_core.spreadClass) + its stock
function M._spreadStatus(ctx, X)
  if not X then return nil end
  local traits = pbTraits(ctx)
  if #traits == 0 then return nil end
  local recs = beeRecords(ctx, traits)
  local isPerfect = function(g) return w_isPerfect(ctx, traits, g) end
  local pending = 0
  for _, sp in pairs(ctx.state.pendingGrowQueens or {}) do if sp == X then pending = pending + 1 end end
  local _, _, isLineX = speciesLine(ctx, recs, traits, X)
  -- bankD: the pure bank is ONE identical stack (user, 2026-12-01)
  local minP, minD = reserve(ctx)
  local s = PBC.speciesBank(recs, X, isPerfect, pending, isLineX, lineKeys(ctx.world),
    function(b) return goodCount(b, traits) end, minD)
  -- covered: X's free pure bees (drones + a free princess) together carry a
  -- good allele on every trait, so pure x pure crosses can reach traitmax
  -- without other species
  local covered = {}
  for _, r in ipairs(recs) do
    if r.pure and r.species == X and r.where ~= "apiary" then
      for _, t in ipairs(traits) do
        local gt = r.genotype[t]
        if gt and (gt.active == "good" or gt.inactive == "good") then covered[t] = true end
      end
    end
  end
  local all = true
  for _, t in ipairs(traits) do if not covered[t] then all = false end end
  -- STAGE 1 (mc/stage.lua): a stage target (Imperial) is done at its gigamax
  -- bank (4P / 64D of its one traitmax line), not at 1/16
  return PBC.spreadClass(s, minP, minD, all, Stage.bankGoal(ctx.world.config, X)), s
end

-- the mutation recipe to breed X again: A (princess, allele1) x B (drone).
-- Prefers parents with pure drones to spend, no special conditions, then
-- the best chance. nil if X has no recipe (in-game: Enderium).
local function rebankRecipe(ctx, X, recs)
  local w = ctx.world
  local graph = w.config.mutationGraph
  local list = graph and graph.byResult and graph.byResult[X]
  -- a fixed climb list breeds X by its listed recipe only
  local st = climbStep(ctx, X)
  if st then list = { st } end
  if not list then return nil end
  local pureD = {}
  for _, r in ipairs(recs) do
    if r.role == "drone" and r.pure then pureD[r.species] = (pureD[r.species] or 0) + (r.size or 1) end
  end
  local best, bs
  for _, m in ipairs(list) do
    local conds = m.conditions or {}
    local ok = #conds == 0 or specialGate(ctx, conds, X)
    if ok then
      local sc = ((pureD[m.princess] or 0) > 1 and 1000 or 0) + ((pureD[m.drone] or 0) > 1 and 1000 or 0)
        + (#conds == 0 and 100 or 0) + (m.chance or 0)
      if not best or sc > bs then best, bs = m, sc end
    end
  end
  return best
end

-- the BFS climb's next species (PBC.bfsFrontier): one layer out from the
-- species that can parent a mutation (a pure princess + 2 pure drones, so
-- rebankJob may spend one and keep one), not already a spread target.
-- Special conditions go through legacy gateSpecialConditions (the pen's
-- biome / foundation; per-site foundation routing is still to do).
function M.bfsClimbTarget(ctx)
  local w = ctx.world
  local graph = w.config.mutationGraph
  if not (graph and graph.byResult) then return nil end
  local cen = ctx.state.census or refreshCensus(ctx)
  local have = {}
  for sp, rec in pairs(cen.summary or {}) do
    if (rec.purePrincesses or 0) >= 1 and (rec.pureDrones or 0) >= 2 then have[sp] = true end
  end
  local progress = {}
  for _, r in ipairs(beeRecords(ctx, pbTraits(ctx))) do
    if not r.pure then
      for a in pairs(r.alleles or {}) do progress[a] = (progress[a] or 0) + (r.size or 1) end
    end
  end
  local gate = function(conds, X) return specialGate(ctx, conds, X) end
  -- config.climbList (Watson: "plains"): the listed species only, by their
  -- listed recipe, in list order -- not every species one layer out
  local allow, order = PBC.climbListOpts(w.config.climbListData)
  local f = PBC.bfsFrontier(graph.byResult, have, { progress = progress, gate = gate,
    skip = ctx.state.reachable or {}, allow = allow, order = order })
  ctx.state.bfsFrontier = f
  return f[1] and f[1].species or nil, f
end

-- every free pure X princess has active fertility 1 (in-game: Rocky). A
-- pure x pure cross then returns one drone for the one it spends, so X's
-- bank can never grow; X needs fertility bred IN.
function fert1Species(ctx, recs, X)
  local any = false
  for _, r in ipairs(recs) do
    if r.pure and r.species == X and r.role == "princess" and r.where ~= "apiary" then
      local ind = r.stack and ctx.world.legacy.readIndividual(r.stack)
      local f = ind and ind.active and ind.active.fertility
      if type(f) ~= "number" or f >= 2 then return false end
      any = true
    end
  end
  return any
end
M._fert1Species = fert1Species

-- the fertility-1 species among a climb plan's steps (buildSchedulerState)
function M._fert1Map(ctx, steps)
  local recs = beeRecords(ctx, pbTraits(ctx))
  local f1 = {}
  for _, step in ipairs(steps or {}) do
    for _, sp in ipairs({ step.result, step.princess, step.drone }) do
      if sp and f1[sp] == nil then f1[sp] = fert1Species(ctx, recs, sp) or false end
    end
  end
  for sp, v in pairs(f1) do if not v then f1[sp] = nil end end
  return f1
end

-- X TRAITMAX BREED (user, 2026-11-29: "Rocky needs to be traitmaxxed /
-- purified in one set of breeding rules"; tools/strategy_sim.lua scenario
-- 'rocky': 100% in ~17 rounds). Species is one more trait: the best
-- SPENDABLE princess by fixed traits over {species=X, traits...} x the best
-- drone by selectBestDrone over the same list (-0.5 per fertility-1 drone
-- allele). Pool = spendable carriers / good-allele drones + X's pure drones,
-- of which ONE is kept (the bank princess stays put; the last pure drone
-- goes only to SEED the first carriers: the base start is 1 princess + 1
-- drone of each base species).
-- THE GTNH WIKI METHOD (user, 2026-12-01: "Let's not re-invent the wheel";
-- config.traitmaxMethod = "wiki"; tools/traitmax_sim.lua strategy "wiki").
-- Species is just another trait. Princess classes, best first:
--   1 FINISH    X GG, every other trait GG   x  the best X GG / X-carrier perfect drone
--   2 HET x HET X carrier, every other GG    x  an X-carrier drone perfect on the rest
--   3 STARTER   a GIGAMAX LINE princess (the giga bank's one genome, no X; user
--               2026-12-01 "tighten": not any traitmaxed princess -- a hybrid
--               starter carries stray alleles on the unscored chromosomes)
--                                            x  the X-carrier drone MISSING THE FEWEST
--               (no good copy = 10, one copy = 1; the newest of a tie)
--   4 CARRIER   X carrier, others missing    x  a STARTER drone (no X, the rest GG; a
--               giga line drone first): repairs her, spreads X into her litter
--   5 RECYCLE   no X, not a line princess    x  a starter drone: back to a starter
-- Many starters are bred in parallel and each one is only used once before
-- going back through 4 / 5 (user: "each one is only 'used' once before
-- needing to be repaired"). No X carrier anywhere: a pure X drone RESCUEs a
-- starter (above the rescue floor), as in the normal breed.
function M._wikiTraitmaxJob(ctx, X, recs, traits)
  local w = ctx.world
  local TL = { "species" }
  for _, t in ipairs(traits) do TL[#TL + 1] = t end
  local function geno(r)
    local ind = r.stack and w.legacy.readIndividual(r.stack)
    if not ind then return nil, nil end
    return w.traitCfg.normalizeGenotype(TL, ind.active, ind.inactive, X), ind
  end
  local function copies(g, t)
    local x = g[t] or {}
    return (x.active == "good" and 1 or 0) + (x.inactive == "good" and 1 or 0)
  end
  local function restPerfect(g)
    for _, t in ipairs(traits) do if copies(g, t) < 2 then return false end end
    return true
  end
  local function missing(g)
    local n = 0
    for _, t in ipairs(TL) do local c = copies(g, t); n = n + (c == 0 and 10 or c == 1 and 1 or 0) end
    return n
  end
  local minP, minD, bankD = reserve(ctx)
  local _, _, isLine = lineOf(ctx, recs, traits)
  local sp, sd = PBC.spendable(recs, minP, minD, function(g) return w.breeding.isPurebred(traits, g) end,
    { perfectMinD = bankD, bankFn = isLine, stackKeys = lineKeys(w),
      stackRank = function(b) return goodCount(b, pbTraits(ctx)) end })
  -- drones: the spendable ones, never a pure X drone (X's bank / rescue reserve)
  local drones, seen = {}, {}
  local function add(r, rescue)
    local key = r.stack and SC.signature(r.stack) or r
    if seen[key] then return end
    local g, ind = geno(r)
    if g then seen[key] = true; drones[#drones + 1] = { r = r, g = g, ind = ind, rescue = rescue } end
  end
  for _, r in ipairs(sd) do
    if r.role == "drone" and r.where ~= "apiary" and not (r.pure and r.species == X) then add(r) end
  end
  local penalty = tonumber(w.config.infertileDronePenalty) or 0.5
  local lineW = tonumber(w.config.lineTiebreak) or 0.4
  local function pick(ok, score, pInd)
    local best, bs
    for _, d in ipairs(drones) do
      if ok(d) then
        local s = score(d) - penalty * PBC.fert1Alleles(d.ind) + lineW * PBC.neutralMatch(pInd, d.ind, TL)
        if not bs or s > bs then best, bs = d, s end
      end
    end
    return best
  end
  local function carrier(d) return copies(d.g, "species") > 0 end
  local function starterDrone(d) return copies(d.g, "species") == 0 and restPerfect(d.g) end
  local function nearStarter(d) return copies(d.g, "species") == 0 end
  local function good(d) return goodCount(d.r, traits) + ((isLine and isLine(d.r)) and 10 or 0) end
  -- princesses by class
  local P = {}
  for _, r in ipairs(sp) do
    if r.role == "princess" and r.where ~= "apiary" then
      local g, ind = geno(r)
      if g then
        local x, rest = copies(g, "species"), restPerfect(g)
        local starter = x == 0 and rest and isLine ~= nil and isLine(r)
        local c = (x == 2 and rest) and 1 or (x == 1 and rest) and 2 or starter and 3 or (x > 0) and 4 or 5
        P[#P + 1] = { r = r, g = g, ind = ind, c = c, n = goodCount(r, traits) }
      end
    end
  end
  if #P == 0 then return { type = "blocked", need = "traitmax " .. X .. " (wiki): no spendable princess" } end
  table.sort(P, function(a, b) if a.c ~= b.c then return a.c < b.c end return a.n > b.n end)
  local NAME = { "finish", "het x het", "starter x fewest-missing carrier", "carrier x starter drone",
                 "recycle x starter drone" }
  local lineGrow = false
  local rescueFloor = fert1Species(ctx, recs, X) and 1 or math.max(1, minD - (tonumber(w.config.rescueFromBank) or 2))
  for _, p in ipairs(P) do
    local d, rescue
    if p.c == 1 then
      d = pick(function(e) return copies(e.g, "species") == 2 and restPerfect(e.g) end,
        function(e) return 2 * PBC.neutralMatch(p.ind, e.ind, TL) end, p.ind)
        or pick(function(e) return carrier(e) and restPerfect(e.g) end, function() return 0 end, p.ind)
    elseif p.c == 2 then
      d = pick(function(e) return carrier(e) and restPerfect(e.g) end,
        function(e) return 10 * copies(e.g, "species") end, p.ind)
    elseif p.c == 3 then
      d = pick(carrier, function(e) return -missing(e.g) end, p.ind)
      if not d then
        -- RESCUE: nothing carries X but X's pure drones
        local pureX, nPure = {}, 0
        for _, r in ipairs(recs) do
          if r.role == "drone" and r.where ~= "apiary" and r.pure and r.species == X then
            pureX[#pureX + 1] = r; nPure = nPure + (r.size or 1)
          end
        end
        local anyCarrierP = false
        for _, q in ipairs(P) do if q.c == 4 then anyCarrierP = true end end
        if not anyCarrierP and nPure > rescueFloor then
          local _, _, isBankX = speciesBankStack(ctx, recs, X)
          table.sort(pureX, function(a, b) return (isBankX(a) and 1 or 0) < (isBankX(b) and 1 or 0) end)
          add(pureX[1], true)
          d = drones[#drones]
          rescue = d and d.rescue
        end
      end
    else
      -- a starter drone = a giga LINE drone (recycling onto anything else
      -- never makes a line-genome starter)
      -- the giga bank is its reserve: a line drone only beyond bankD of
      -- them (in-game the perfect-drone count let Lenny's line go 64 -> 62)
      local lineD = 0
      for _, r in ipairs(recs) do
        if r.role == "drone" and r.where ~= "apiary" and isLine and isLine(r) then lineD = lineD + (r.size or 1) end
      end
      if lineD > bankD then
        d = pick(function(e) return starterDrone(e) and isLine ~= nil and isLine(e.r) end, good, p.ind)
      end
      if not d and not lineGrow then
        -- LINE GROW (in-game, Lenny 2026-12-01: the line had exactly its 64
        -- reserve drones, none spendable): breed the line's bank princess
        -- with a line drone (pure x pure: +fertility-1 line drones, the
        -- princess comes back as her identical daughter) -- one apiary
        lineGrow = true
        local lineSp
        for _, r in ipairs(recs) do if r.role == "drone" and isLine and isLine(r) then lineSp = r.species; break end end
        if lineSp then
          local TR, keysR, isLineR = speciesLine(ctx, recs, traits, lineSp)
          local isPerfect = function(g) return w_isPerfect(ctx, traits, g) end
          local pair = PBC.bankCross(recs, lineSp, isPerfect, droneScore(ctx, traits, isLineR, TR, keysR), isLineR)
          if pair and isLine(pair.princess) and isLine(pair.drone) then
            return { type = "imprint", princess = pair.princess, drone = pair.drone, score = 0,
                     kind = "traitmax breed (wiki: grow the giga line for starter drones, " .. X .. ")",
                     upgrade = lineSp }
          end
        end
      end
      d = d or pick(starterDrone, good, p.ind) or pick(nearStarter, good, p.ind)
    end
    if d then
      return { type = "imprint", princess = p.r, drone = d.r, score = 0,
               kind = "traitmax breed (wiki " .. p.c .. ": " .. NAME[p.c] .. ", " .. X
                 .. (rescue and ", RESCUE: pure " .. X .. " drone" or "") .. ")" }
    end
  end
  return { type = "blocked", need = "traitmax " .. X .. " (wiki): no princess has a drone" }
end

function M._xTraitmaxJob(ctx, X, recs, traits, opts)
  local w = ctx.world
  if w.config.traitmaxMethod == "wiki" and not opts then return M._wikiTraitmaxJob(ctx, X, recs, traits) end
  local TL = { "species" }
  for _, t in ipairs(traits) do TL[#TL + 1] = t end
  local function geno(r)
    local ind = r.stack and w.legacy.readIndividual(r.stack)
    if not ind then return nil, nil end
    return w.traitCfg.normalizeGenotype(TL, ind.active, ind.inactive, X), ind
  end
  local minP, minD, bankD = reserve(ctx)
  local _, _, isLine = lineOf(ctx, recs, traits)
  local sp, sd = PBC.spendable(recs, minP, minD, function(g) return w.breeding.isPurebred(traits, g) end,
    { perfectMinD = bankD, bankFn = isLine, stackKeys = lineKeys(w),
      stackRank = function(b) return goodCount(b, pbTraits(ctx)) end })
  -- princess: the USER'S SCORE (2026-11-30, pb_core.princessScore; the
  -- species-first +100 is gone: tools/traitmax_sim.lua found no reliability
  -- gain from it), ties -> most good alleles
  local princess, pg, ps, pInd
  for _, r in ipairs(sp) do
    if r.role == "princess" and r.where ~= "apiary" then
      local g, ind = geno(r)
      -- DONOR BREED (opts.carrierOnly): only a princess carrying X. Else a
      -- non-X princess GG on a donated trait ties a one-copy X princess on
      -- the score and wins the allele tiebreak (in-game: Cultivated's breed
      -- took a Machinist/Industrious princess, spending Machinist's carrier
      -- on a cross that cannot keep either species)
      local sx = g and g.species or {}
      if g and opts and opts.carrierOnly and sx.active ~= "good" and sx.inactive ~= "good" then g = nil end
      if g then
        local n = PBC.princessScore(g, TL, PBC.fert1Alleles(ind))
        for _, t in ipairs(TL) do
          local x = g[t] or {}
          n = n + 0.001 * ((x.active == "good" and 1 or 0) + (x.inactive == "good" and 1 or 0))
        end
        if not ps or n > ps then princess, pg, ps, pInd = r, g, n, ind end
      end
    end
  end
  if not princess then return { type = "blocked", need = "traitmax " .. X .. ": no spendable princess" } end
  local pureX = {}
  for _, r in ipairs(recs) do
    if r.role == "drone" and r.where ~= "apiary" and r.pure and r.species == X then pureX[#pureX + 1] = r end
  end
  local nPure = 0
  for _, r in ipairs(pureX) do nPure = nPure + (r.size or 1) end
  -- X's BANK STACK (one identical genome) is spent last: off-stack pure
  -- drones first, a stack drone only beyond minD of it
  local _, _, isBankX = speciesBankStack(ctx, recs, X)
  local stackN = 0
  for _, r in ipairs(pureX) do if isBankX(r) then stackN = stackN + (r.size or 1) end end
  local offStack = {}
  for _, r in ipairs(pureX) do if not isBankX(r) then offStack[#offStack + 1] = r end end
  for _, r in ipairs(pureX) do if isBankX(r) then offStack[#offStack + 1] = r end end
  pureX = offStack
  local function stackOk(r) return not isBankX(r) or stackN > minD end
  local pool, seen = {}, {}
  local function add(r)
    local key = r.stack and SC.signature(r.stack) or r
    if seen[key] then return end
    local g, ind = geno(r)
    if g then seen[key] = true; pool[#pool + 1] = { genotype = g, _rec = r, _ind = ind } end
  end
  -- the normal pool never holds a pure X drone: those are the RESCUE
  -- reserve (below)
  for _, r in ipairs(sd) do
    if r.role == "drone" and not (r.pure and r.species == X) then add(r) end
  end
  -- DONOR BREED (opts.pureInPool): the donor's pure drones lack the donated
  -- allele but carry the species GG -- they ARE the material being upgraded,
  -- so they compete in the normal pool (above the rescue floor), as
  -- tools/donor_sim.lua's winning rule had them. Without them a princess
  -- with ONE species copy was paired with a junk drone (in-game: Cultivated/
  -- Common x Common/Common, losing Cultivated in half the offspring).
  if opts and opts.pureInPool then
    local floor = fert1Species(ctx, recs, X) and 1
      or math.max(1, minD - (tonumber(w.config.rescueFromBank) or 2))
    if nPure > floor then for _, r in ipairs(pureX) do if stackOk(r) then add(r) end end end
  end
  -- a princess without X: SEED with an X-carrying drone; if no drone
  -- carries X any more, RESCUE with a pure X drone (user, 2026-11-30:
  -- tools/traitmax_sim.lua -- every failure was the species dying out in
  -- rounds 3-7; a 2-drone rescue reserve took Rocky 89% -> 99.94%, X to
  -- 100%). Rescue may dip into X's bank by config.rescueFromBank (default
  -- 2: the bank cross regrows them), a fertility-1 X down to 1 drone.
  local px = pg.species or {}
  local rescue = false
  if px.active ~= "good" and px.inactive ~= "good" then
    local xp = {}
    for _, e in ipairs(pool) do
      local gx = e.genotype.species or {}
      if gx.active == "good" or gx.inactive == "good" then xp[#xp + 1] = e end
    end
    if #xp > 0 then
      pool = xp
    else
      local floor = fert1Species(ctx, recs, X) and 1
        or math.max(1, minD - (tonumber(w.config.rescueFromBank) or 2))
      if nPure > floor then
        pool, seen = {}, {}
        add(pureX[1])
        rescue = true
      else
        return { type = "blocked", need = string.format("traitmax %s: no %s carrier and the rescue reserve is spent (%d pure drone(s), floor %d)",
          X, X, nPure, floor) }
      end
    end
  end
  if #pool == 0 then return { type = "blocked", need = "traitmax " .. X .. ": no drone" } end
  local weights = {}
  for k, v in pairs(w.traitCfg.weights or {}) do weights[k] = v end
  weights.species = math.max(weights.species or 1, 3)
  local endgame = w.breeding.isPhenotypicallyPerfect and w.breeding.isPhenotypicallyPerfect(TL, pg) or false
  local _, _, all = w.breeding.selectBestDrone(TL, pg, pool, endgame, weights)
  local penalty = tonumber(w.config.infertileDronePenalty) or 0.5
  local lineW = tonumber(w.config.lineTiebreak) or 0.4
  local best, bs
  for _, e in ipairs(all or {}) do
    local ind = e.drone._ind
    local s = e.score - penalty * PBC.fert1Alleles(ind) + lineW * PBC.neutralMatch(pInd, ind, TL)
    if not bs or s > bs then best, bs = e.drone, s end
  end
  if not best then return { type = "blocked", need = "traitmax " .. X .. ": no drone" } end
  return { type = "imprint", princess = princess, drone = best._rec, score = 0,
           kind = "traitmax breed (" .. (fert1Species(ctx, recs, X) and "fertility-1 " or "") .. X
             .. (rescue and ", RESCUE: pure " .. X .. " drone" or "") .. ")" }
end

-- the spread's next breeding job for X: the BANK CROSS (build / upgrade)
-- or a REBANK step; nil for imprint / seed (the q2-q5 path) and done.
-- A fertility-1 X (build / upgrade / imprint) takes the X TRAITMAX BREED.
function M._spreadJob(ctx, X)
  local class, s = M._spreadStatus(ctx, X)
  local traits = pbTraits(ctx)
  if class == "build" or class == "upgrade" or class == "imprint" then
    local recs = untaken(ctx, usableList(ctx, beeRecords(ctx, traits)))
    -- the X TRAITMAX BREED: a fertility-1 X for every class, and EVERY X's
    -- imprint stage (user, 2026-11-30: implement the sim's winner --
    -- tools/traitmax_sim.lua models this combined breed, not the older
    -- one-trait-at-a-time q2-q5 path)
    if fert1Species(ctx, recs, X) or class == "imprint" then
      ctx.state.fert1Working = ctx.state.fert1Working or {}
      ctx.state.fert1Working[X] = true
      return M._xTraitmaxJob(ctx, X, recs, traits), class, s
    end
  end
  -- a BFS-climb species with no pure princess yet is bred like a rebank
  -- (spare princess -> parent A -> A x B -> fix the X carriers)
  if class == "seed" and (ctx.state.bfsSpecies or {})[X] then class = "rebank" end
  if class ~= "build" and class ~= "upgrade" and class ~= "rebank" then return nil, class, s end
  local recs = untaken(ctx, usableList(ctx, beeRecords(ctx, traits)))
  local isPerfect = function(g) return w_isPerfect(ctx, traits, g) end
  local _, _, isLine = lineOf(ctx, recs, traits)
  local TX, keysX, isLineX = speciesLine(ctx, recs, traits, X)
  local BT = class == "build" and speciesBankStack(ctx, recs, X) or nil
  local score = droneScore(ctx, traits, isLineX, TX, keysX, BT)
  if class ~= "rebank" then
    local pair = PBC.bankCross(recs, X, isPerfect, score, isLineX)
    if not pair then return { type = "blocked", need = class .. " " .. X .. ": no pair" }, class, s end
    -- UPGRADE GAIN (in-game 2026-12-01, Timmy): the most-good-alleles drone
    -- was a 199-drone stack GG on everything but lifespan, the princess the
    -- same, so every cross copied her (+4 drones a round, no progress) while
    -- the one Shortest-lifespan drone sat unused. Upgrade first takes the
    -- drone bringing a good allele on the most traits the princess lacks.
    if class == "upgrade" and pair.princess.genotype then
      local pg = pair.princess.genotype
      local function gain(d)
        local n = 0
        for _, t in ipairs(traits) do
          local a, b = pg[t], d.genotype and d.genotype[t]
          local pGG = a and a.active == "good" and a.inactive == "good"
          if not pGG and b and (b.active == "good" or b.inactive == "good") then n = n + 1 end
        end
        return n
      end
      local best, bg, bs = pair.drone, gain(pair.drone), score(pair.drone)
      for _, r in ipairs(recs) do
        if r.pure and r.species == X and r.role == "drone" and r.where ~= "apiary" then
          local g, sc = gain(r), score(r)
          if g > bg or (g == bg and g > 0 and sc > bs) then best, bg, bs = r, g, sc end
        end
      end
      pair.drone = best
    end
    return { type = "imprint", princess = pair.princess, drone = pair.drone, score = 0,
             kind = class, upgrade = X }, class, s
  end
  local minP, minD, bankD = reserve(ctx)
  local spare = PBC.spendable(recs, minP, minD, isPerfect, { perfectMinD = bankD, bankFn = isLine })
  local m = rebankRecipe(ctx, X, recs)
  -- the giga bank is its own reserve: a line drone only beyond bankD (in-game
  -- the first rebank step took a Diligent drone from the 64-drone line)
  local lineD = 0
  for _, r in ipairs(recs) do if r.role == "drone" and isLine(r) then lineD = lineD + (r.size or 1) end end
  local canSpend = function(b) return not isLine(b) or lineD > bankD end
  local j, why, refill = PBC.rebankJob(recs, X, { A = m and m.princess, B = m and m.drone, spare = spare,
                                                  score = score, keep = 1, canSpend = canSpend })
  if not j and refill then
    -- REFILL the parent (user: "as the bank dips below 16 ... refill them by
    -- breeding traitmaxxed drones with their traitmaxxed princess"): its own
    -- bank cross, pure x pure (for the giga line: line x line)
    local TR, keysR, isLineR = speciesLine(ctx, recs, traits, refill)
    local pair = PBC.bankCross(recs, refill, isPerfect, droneScore(ctx, traits, isLineR, TR, keysR), isLineR)
    if pair then
      return { type = "imprint", princess = pair.princess, drone = pair.drone, score = 0,
               kind = "rebank refill " .. refill .. " drones", upgrade = refill }, class, s
    end
  end
  if not j then return { type = "blocked", need = "rebank " .. X .. ": " .. tostring(why) }, class, s end
  return { type = "imprint", princess = j.princess, drone = j.drone, score = 0, kind = j.kind }, class, s
end

-- kept for the tests / log: the bank-cross pair when X is build / upgrade
function M._upgradePair(ctx, X)
  local job = M._spreadJob(ctx, X)
  if job and job.type == "imprint" and job.upgrade then return { princess = job.princess, drone = job.drone } end
  return nil
end

function M.computeWorkingTrait(ctx)
  bump(ctx, "computeWorkingTrait")
  local Combine = require("core.nodes.s2_combine_core")
  -- rebuild the pools AFTER Visit2: Sel2 built them before the harvest, so
  -- the offspring princess just collected here was missing and q2 reported
  -- "no spendable princess" with one sitting in cargo (in-game, 4 of 16)
  readCargo(ctx)
  ctx.state.combinePoolFull, ctx.state.combinePool = nil, nil -- free Sel2's copy first
  local full, usable = combinePools(ctx, ctx.state.currentSpreadTarget)
  ctx.state.combinePoolFull, ctx.state.combinePool = full, usable
  -- BANK CROSS / REBANK (user bank policy, 2026-11-29): build X to its
  -- 1/16 pure bank, breed it again when it has no pure drone, and fill the
  -- 1/16 traitmax bank with pure x pure crosses. Only an X with a full
  -- pure bank and a missing allele takes the imprint path below.
  local X = ctx.state.currentSpreadTarget
  if ctx.state.spreadIdle then
    ctx.state.workingTrait, ctx.state.workingIndex, ctx.state.combineStage = nil, nil, nil
    ctx.state.currentJob = { type = "blocked", need = "idle: no parallel job" }
    return "spread: idle, no parallel job (every open target is in another apiary)"
  end
  local job, class = M._spreadJob(ctx, X)
  if class == "done" or class == "wait" then
    ctx.state.workingTrait, ctx.state.workingIndex, ctx.state.combineStage = nil, nil, nil
    ctx.state.currentJob = { type = "blocked", need = tostring(X) .. " is " .. tostring(class) }
    return "spread " .. tostring(X) .. ": " .. tostring(class)
  end
  if job then
    ctx.state.workingTrait, ctx.state.workingIndex, ctx.state.combineStage = nil, nil, nil
    ctx.state.currentJob = job
    if job.type == "blocked" then return "spread " .. tostring(X) .. " (" .. class .. "): blocked: " .. job.need end
    return string.format("%s %s (%s): princess %s %s s%d x drone %s %s s%d", class, tostring(X), job.kind,
      tostring(job.princess.species), job.princess.where, job.princess.slot,
      tostring(job.drone.species), job.drone.where, job.drone.slot)
  end
  local trait, working, stage = Combine.workingTrait(ctx.state.combinePoolFull or {}, ctx.state.combineOpts)
  ctx.state.workingTrait, ctx.state.workingIndex, ctx.state.combineStage = trait, working, stage
  if not trait then
    ctx.state.currentJob = nil
    return "combine already done for " .. tostring(ctx.state.currentSpreadTarget)
  end
  return string.format("working trait: %s (stage %d/%d)", trait, stage, #ctx.state.combineOpts.traitOrder)
end

-- q2: prefer an X-carrier princess (xFit); if NONE is spendable, SEED one:
-- the best-fit spendable princess will be crossed with an X drone (q4/q5
-- then pick the X drone), so the offspring carry X plus the good alleles
function M.selectImprintPrincess(ctx)
  bump(ctx, "selectImprintPrincess")
  local Select = require("core.nodes.s2_pair_select")
  local opts = ctx.state.combineOpts
  local p = Select.selectPrincess(ctx.state.combinePool or {}, opts, ctx.state.workingIndex)
  ctx.state.imprintPrincess = p
  ctx.state.imprintSeedX = p ~= nil and Select.xAlleles(p, opts) == 0
  if not p then
    local w = ctx.world
    local traits = pbTraits(ctx)
    local minP, minD = reserve(ctx)
    print("[s2-diag] no spendable princess: " .. table.concat(PBC.explainPrincesses(
      beeRecords(ctx, traits), minP, minD, function(g) return w.breeding.isPurebred(traits, g) end), "; "))
    return "perfect_need_princess:restock (no spendable princess)"
  end
  return string.format("princess: %s %s s%d (xAlleles=%d%s)", tostring(p._rec.species), p._rec.where,
    p._rec.slot, Select.xAlleles(p, opts), ctx.state.imprintSeedX and ", SEED an X-carrier" or "")
end

-- best X-carrier drone (most X alleles, then fitness): the seed cross
local function seedDrone(ctx)
  local Select = require("core.nodes.s2_pair_select")
  local opts, best, bs = ctx.state.combineOpts, nil, nil
  for _, g in ipairs(ctx.state.combinePool or {}) do
    if not g._princess and Select.xAlleles(g, opts) >= 1 then
      local s = Select.xAlleles(g, opts) * 1000 + Select.xFit(g, opts, ctx.state.workingIndex)
      if not best or s > bs then best, bs = g, s end
    end
  end
  return best
end

local function imprintJob(ctx, drone, kind)
  local p = ctx.state.imprintPrincess
  ctx.state.imprintDrone = drone
  if not (p and drone) then
    ctx.state.currentJob = { type = "blocked", need = p and ("no " .. kind .. " drone") or "no spendable princess" }
    return "job = blocked: " .. ctx.state.currentJob.need
  end
  ctx.state.currentJob = { type = "imprint", princess = p._rec, drone = drone._rec, score = 0, kind = kind }
  return string.format("job = imprint %s (%s): princess %s %s s%d x drone %s %s s%d",
    tostring(ctx.state.currentSpreadTarget), kind, tostring(p._rec.species), p._rec.where, p._rec.slot,
    tostring(drone._rec.species), drone._rec.where, drone._rec.slot)
end

-- q4: INTRODUCE -- a donor drone carrying the working trait's good allele
function M.selectIntroduceDrone(ctx)
  bump(ctx, "selectIntroduceDrone")
  if ctx.state.imprintSeedX then return imprintJob(ctx, seedDrone(ctx), "seed X-carrier") end
  local Select = require("core.nodes.s2_pair_select")
  local d = Select.selectIntroduceDrone(ctx.state.combinePool or {}, ctx.state.combineOpts,
    ctx.state.workingIndex, ctx.state.workingTrait)
  return imprintJob(ctx, d, "introduce " .. tostring(ctx.state.workingTrait))
end

-- q5: HOMOZYGIZE -- the best X-carrier drone that has the good allele
function M.selectHomozygizeDrone(ctx)
  bump(ctx, "selectHomozygizeDrone")
  if ctx.state.imprintSeedX then return imprintJob(ctx, seedDrone(ctx), "seed X-carrier") end
  local Select = require("core.nodes.s2_pair_select")
  local d = Select.selectHomozygizeDrone(ctx.state.combinePool or {}, ctx.state.combineOpts,
    ctx.state.workingIndex, ctx.state.workingTrait)
  return imprintJob(ctx, d, "homozygize " .. tostring(ctx.state.workingTrait))
end

-- Chk2: X has its 1/16 TRAITMAX bank (pb_core.spreadClass "done")
function M.targetSpeciesBanked(ctx)
  local target = ctx.state.currentSpreadTarget
  if not target then return false end
  return M._spreadStatus(ctx, target) == "done"
end

-- Cross2: X is perfected. Its perfect bee is already in cargo/storage (the
-- bank lives in storage; cargo pressure offloads it), so nothing moves:
-- record it so Sel2 rotates on.
function M.crossbreedPerfectOntoTarget(ctx)
  bump(ctx, "crossbreedPerfectOntoTarget")
  local target = ctx.state.currentSpreadTarget
  if not target then return "cross2_no_target" end
  ctx.state.spreadBanked = ctx.state.spreadBanked or {}
  ctx.state.spreadBanked[target] = true
  return "perfected " .. target .. " (1/16 traitmax bank)"
end

-- --------------------------------------------------------------------- --
-- BANK REPORT: the stored bank as a human-readable file (+ a one-line
-- summary for the run log). From cargo + the storage cache: no chest reads.
-- Per species: pure princesses/drones, traitmax-pure ones (species-pure AND
-- homozygous good on every coverable trait), carriers, and a status:
--   TRAITMAX BANK  the 1/16 traitmax bank: minP traitmax pure princesses +
--                  minD traitmax pure drones (the spread's "done")
--   traitmaxing    some traitmax pure bee, the traitmax bank not full yet
--   pure bank      the 1/16 pure bank (minP pure princesses + minD pure drones)
--   building       a pure princess, pure drones below minD
--   carriers only  only hybrids carry it
-- Plus the perfect-bee bank (princess + perfectBankDrones) and its largest
-- STACKABLE run (perfect drones with one identical visible genome).
-- --------------------------------------------------------------------- --

-- emit(line): called once per line, so the report STREAMS to its file
-- (building it as one string ran the robot out of memory mid-run). Without
-- emit, the lines are collected and returned as one string (tests).
function M.bankReport(ctx, emit)
  local collected
  if not emit then collected = {}; emit = function(l) collected[#collected + 1] = l end end
  local w = ctx.world
  readCargo(ctx)
  local traits = pbTraits(ctx)
  local haveGenetics = w.breeding ~= nil and #traits > 0
  local isPerfect = function(g) return haveGenetics and w.breeding.isPurebred(traits, g) end
  local recs = beeRecords(ctx, traits)
  local minP, minD, bankD = reserve(ctx)

  local sp = {}
  local function row(name)
    sp[name] = sp[name] or { pP = 0, pD = 0, tP = 0, tD = 0, cP = 0, cD = 0 }
    return sp[name]
  end
  local perfP, perfD, stacks = 0, 0, {}
  for _, r in ipairs(recs) do
    local perfect = isPerfect(r.genotype)
    local princess = r.role == "princess"
    if r.pure then
      local x = row(r.species)
      if princess then x.pP = x.pP + r.size else x.pD = x.pD + r.size end
      if perfect then
        if princess then x.tP = x.tP + r.size else x.tD = x.tD + r.size end
      end
    else
      for a in pairs(r.alleles or { [r.species] = true }) do
        local x = row(a)
        if princess then x.cP = x.cP + r.size else x.cD = x.cD + r.size end
      end
    end
    if perfect then
      if princess then perfP = perfP + r.size
      else
        perfD = perfD + r.size
        local sig = r.stack and SC.signature(r.stack) or "?"
        stacks[sig] = (stacks[sig] or 0) + r.size
      end
    end
  end
  perfP = perfP + pendingPerfect(ctx)
  local bestStack = 0
  for _, n in pairs(stacks) do if n > bestStack then bestStack = n end end
  local T, keys, isLine = nil, {}, function() return false end
  if haveGenetics then T, keys, isLine = lineOf(ctx, recs, traits) end
  local giga, lineP, lineD = PBC.lineBanked(recs, T, keys, minP, bankD, pendingPerfect(ctx))
  local tDesc = {}
  for n, k in ipairs(keys) do if T and T[n] then tDesc[#tDesc + 1] = k .. "=" .. T[n] end end

  local names = {}
  for name in pairs(sp) do names[#names + 1] = name end
  table.sort(names)
  emit("BANK REPORT  " .. tostring(os.time()) .. "   (cargo + storage; apiary queens not listed)")
  emit(string.format("coverable traits: %s", haveGenetics and table.concat(traits, ", ") or "(no traitmax plan yet)"))
  emit(string.format("perfect bees: %dP / %dD (homozygous good on the coverable traits)", perfP, perfD))
  emit(string.format("giga bank (ONE identical stack): line %dP / %dD of %d / %d  -> %s", lineP, lineD, minP, bankD,
    giga and "GIGA BANKED" or "building"))
  emit("line genome (homozygous target): " .. (#tDesc > 0 and table.concat(tDesc, ", ") or "(none yet)"))
  emit("")
  emit(string.format("%-16s %-14s %8s %8s %9s %9s %9s", "species", "status", "pureP", "pureD", "traitmaxP",
    "traitmaxD", "carriers"))
  local counts = {}
  for _, name in ipairs(names) do
    local x = sp[name]
    local status
    local cls, st = nil, nil
    if haveGenetics then cls, st = M._spreadStatus(ctx, name) end
    if cls == "done" then status = "TRAITMAX BANK"
    elseif x.tP + x.tD >= 1 then status = "traitmaxing"
    -- the pure bank = ONE identical stack of minD (st.bankD)
    elseif x.pP >= minP and x.pD >= minD and (not st or (st.bankD or x.pD) >= minD) then status = "pure bank"
    elseif x.pP >= 1 then status = "building"
    else status = "carriers only" end
    counts[status] = (counts[status] or 0) + 1
    emit(string.format("%-16s %-14s %8d %8d %9d %9d %5dP/%dD", name, status, x.pP, x.pD,
      x.tP, x.tD, x.cP, x.cD))
  end
  emit("")
  emit("stacks (where slot: role species/inactive x size [LINE / PERFECT]):")
  table.sort(recs, function(a, b)
    if a.where ~= b.where then return a.where < b.where end
    if (a.store or 0) ~= (b.store or 0) then return (a.store or 0) < (b.store or 0) end
    return a.slot < b.slot
  end)
  for _, r in ipairs(recs) do
    local other = r.species
    for a in pairs(r.alleles or {}) do if a ~= r.species then other = a end end
    emit(string.format("  %s%s s%-3d %-8s %s/%s x%d%s", r.where, r.store and tostring(r.store) or "",
      r.slot, r.role, tostring(r.species), tostring(other), r.size,
      isLine(r) and "  LINE" or (isPerfect(r.genotype) and "  PERFECT" or "")))
  end
  local summary = string.format("[bank] line %dP/%dD of %d/%d (%s); perfect %dP/%dD; species (bank %d/%d): %d traitmax bank, %d traitmaxing, %d pure bank, %d building, %d carriers-only",
    lineP, lineD, minP, bankD, giga and "GIGA BANKED" or "building", perfP, perfD, minP, minD,
    counts["TRAITMAX BANK"] or 0, counts.traitmaxing or 0, counts["pure bank"] or 0, counts.building or 0,
    counts["carriers only"] or 0)
  if collected then return table.concat(collected, "\n"), summary end
  return true, summary
end

-- --------------------------------------------------------------------- --
-- DISCARD (config.discardJunkDrones; config.keepWorkingDrones, default on):
-- every drone that isn't part of a bank goes to the trash (user, 11-29).
-- Kept: pure drones (species banks), the perfect line, and (keepWorking)
-- hybrids carrying a species the climb / spread works on or perfect on the
-- coverable traits. Princesses are never discarded.
-- --------------------------------------------------------------------- --
local function triageInfo(ctx, traits, recs)
  local w = ctx.world
  if not ctx.state.traitmaxPlan and w.config.mutationGraph and w.traitmax then
    M.shortestMutatePathToPerfectAlleles(ctx)
  end
  -- WORKING = species the loops still need carriers of: a climb species /
  -- donor that is NOT banked yet (no pure princess, or < minD pure drones),
  -- plus the spread target. In-game the first version kept carriers of
  -- EVERY climb species (nearly every species in the pen), purged nothing,
  -- and full storage left the offspring stuck in the apiaries.
  local working = {}
  local plan = ctx.state.traitmaxPlan
  local cen = refreshCensus(ctx)
  local minP, minD = reserve(ctx)
  local needs = {}
  for sp in pairs((plan or {}).donorSet or {}) do needs[sp] = true end
  for sp in pairs(climbSpecies(ctx, cen) or {}) do needs[sp] = true end
  for sp in pairs(needs) do
    local rec = (cen.summary or {})[sp] or {}
    if (rec.purePrincesses or 0) < minP or (rec.pureDrones or 0) < minD then working[sp] = true end
  end
  if ctx.state.currentSpreadTarget then working[ctx.state.currentSpreadTarget] = true end
  -- DONE = X has its clean line bank (minP line princesses + minD drones of
  -- ONE identical genome). Its off-line pure drones and the traitmax hybrids
  -- carrying only done species are junk (user: a gene bank "clean of a bunch
  -- of random single stacks").
  local done, lineFns = {}, {}
  do
    local isPerfect = function(g) return w_isPerfect(ctx, traits, g) end
    local seen = {}
    for _, r in ipairs(recs) do
      if r.pure and not seen[r.species] then
        seen[r.species] = true
        local _, _, f = speciesLine(ctx, recs, traits, r.species)
        lineFns[r.species] = f
        local s = PBC.speciesBank(recs, r.species, isPerfect, 0, f)
        if s.lineP >= minP and s.lineD >= minD then done[r.species] = true end
      end
    end
  end
  -- a fertility-1 species' carriers are its traitmax breed's raw material
  -- (until its bank is done)
  for sp in pairs(ctx.state.fert1Working or {}) do
    if not done[sp] then working[sp] = true end
  end
  for sp in pairs(done) do if sp ~= ctx.state.currentSpreadTarget then working[sp] = nil end end
  local _, _, isLine = lineOf(ctx, recs, traits)
  -- RARE CARRIERS (before the giga bank): a drone carrying a good allele on
  -- a coverable trait that fewer than rareCopies drone stacks carry is PB
  -- raw material, not junk (in-game the Rocky x line hybrids were the only
  -- nocturnal / tolerant-flyer / cave carriers, and Rocky is banked, so they
  -- counted as junk)
  local rare
  if not M.perfectBeeBanked(ctx) then
    local need = tonumber(w.config.rareCopies) or 4
    local count = {}
    for _, r in ipairs(recs) do
      if r.role == "drone" then
        for _, t in ipairs(traits) do
          local gt = r.genotype[t]
          if gt and (gt.active == "good" or gt.inactive == "good") then count[t] = (count[t] or 0) + 1 end
        end
      end
    end
    rare = function(b)
      for _, t in ipairs(traits) do
        local gt = b.genotype and b.genotype[t]
        if gt and (gt.active == "good" or gt.inactive == "good") and (count[t] or 0) < need then return true end
      end
      return false
    end
  end
  -- SURPLUS PURE DRONES (config.pureDroneKeep, default minD + 4 -- the
  -- bank's own 16 + 4 to spend; minD on 2026-11-30 made every spent drone
  -- re-trigger a build; was 2 x minD until 2026-11-30, when Timmy's working chest
  -- filled with ~100 single unstackable pure drones under that cap and every
  -- spread fetch failed on cargo_full for 10+ rounds; false =
  -- keep every pure drone): a species' bank is its line / perfect pure
  -- drones plus its best pureDroneKeep others; the rest aren't part of a
  -- bank (user: those are discarded). In-game 220 stacks of pure drones
  -- filled both chests, so harvests couldn't collect the princesses waiting
  -- in the apiaries. Applies BEFORE the giga bank too (2026-11-30: Bobby,
  -- no perfect bee yet, had 100 pure Common + 52 Noble filling both chests
  -- and 24 unstackable drones stuck in cargo, so every fetch failed with
  -- cargo full - a livelock). keepN >= 2 x minD, so the reserve (minD) is
  -- never touched; before the giga bank a pure drone carrying a RARE good
  -- allele is kept whatever the count (it is PB raw material).
  local pureJunk
  if w.config.pureDroneKeep ~= false then
    local keepN = math.max(tonumber(w.config.pureDroneKeep) or (minD + 4), minD)
    local by, bankFns = {}, {}
    for _, r in ipairs(recs) do
      if r.role == "drone" and r.pure then
        local perfect = w_isPerfect(ctx, traits, r.genotype)
        local f = lineFns[r.species]
        if not bankFns[r.species] then
          local _, _, fb = speciesBankStack(ctx, recs, r.species)
          bankFns[r.species] = fb
        end
        by[r.species] = by[r.species] or {}
        table.insert(by[r.species], { r = r, perfect = perfect, good = goodCount(r, traits),
                                      line = perfect and (f == nil or f(r)) or false,
                                      bank = bankFns[r.species](r) })
      end
    end
    -- the good alleles (by trait) a kept drone carries
    local function goods(r, into)
      for _, t in ipairs(traits) do
        local gt = r.genotype and r.genotype[t]
        if gt and (gt.active == "good" or gt.inactive == "good") then into[t] = true end
      end
    end
    local function addsGood(r, have)
      for _, t in ipairs(traits) do
        local gt = r.genotype and r.genotype[t]
        if gt and (gt.active == "good" or gt.inactive == "good") and not have[t] then return true end
      end
      return false
    end
    -- THE BANK IS ONE STACK (user, 2026-12-01: "a single stack of 16 with
    -- identical traits, just like the traitmax logic"): X's bank stack
    -- (speciesBankStack) and its traitmax line are always kept -- each is
    -- one slot -- and count toward keepN up to minD; then the best others
    -- up to keepN (the spare drones to spend). KEEP-ASIDE (user: "we still
    -- would need to keep aside important alleles like shortest lifespan"):
    -- beyond the cap, the best drone carrying a good allele no kept drone
    -- has is kept too (one per missing allele).
    -- Others: line first, then perfect, then most good alleles, then the
    -- biggest stack; the cap applies to perfect drones too (in-game ~20 single
    -- perfect Cultivated drones that don't stack kept cargo full). Junk is
    -- keyed by STACK table, which survives record rebuilds (purge reuses
    -- this info).
    pureJunk = {}
    for _, list in pairs(by) do
      table.sort(list, function(a, b)
        if a.line ~= b.line then return a.line end
        if a.perfect ~= b.perfect then return a.perfect end
        if a.good ~= b.good then return a.good > b.good end
        return (a.r.size or 1) > (b.r.size or 1)
      end)
      local n, have = 0, {}
      for _, e in ipairs(list) do
        if (e.line or e.bank) and not done[e.r.species] then n = n + (e.r.size or 1); goods(e.r, have) end
      end
      -- ONE STACK ONLY (user, 2026-12-01: "the bank should only have 1
      -- stack of min 16"): once the bank stack / line holds minD, the spare
      -- drones go -- only the KEEP-ASIDE carriers stay off the stack (in-game
      -- Lenny's Diligent: a 19-stack + 4 unstackable singles under keepN 20)
      local full = n >= minD
      n = math.min(n, minD)
      for _, e in ipairs(list) do
        if done[e.r.species] then
          -- a done species keeps its line (one stack) and nothing off it
          if not e.line and e.r.stack then pureJunk[e.r.stack] = true end
        elseif e.line or e.bank then -- kept above
        -- the reserve count (minD) is met whatever the stack sizes; past it
        -- a spare stack is kept only if it fits under keepN
        elseif not full and (n < minD or n + (e.r.size or 1) <= keepN) then n = n + (e.r.size or 1); goods(e.r, have)
        elseif addsGood(e.r, have) then goods(e.r, have) -- kept: KEEP-ASIDE allele
        elseif rare and rare(e.r) then -- kept: rare good allele (pre giga bank)
        elseif e.r.stack then pureJunk[e.r.stack] = true end
      end
    end
  end
  return {
    isLine = isLine, working = working, keepWorking = w.config.keepWorkingDrones ~= false,
    isPerfect = function(g) return w_isPerfect(ctx, traits, g) end, pureJunk = pureJunk, isRare = rare,
    done = done,
  }
end

function M.discardSurplus(ctx)
  bump(ctx, "discardSurplus")
  local w = ctx.world
  if not w.config.discardJunkDrones then return "discard: off (config.discardJunkDrones)" end
  readCargo(ctx)
  local traits = pbTraits(ctx)
  local recs = beeRecords(ctx, traits)
  local info = triageInfo(ctx, traits, recs)
  local slots = {}
  for _, r in ipairs(recs) do
    if r.where == "cargo" and PBC.droneTriage(r, info) == "junk" then slots[#slots + 1] = r.slot end
  end
  if #slots == 0 then return "discard: no junk drones in cargo" end
  local stacks, items = toTrash(ctx, slots, "discard")
  if not stacks then return "discard: " .. tostring(items) end
  return string.format("discard: trashed %d junk drone stack(s) (%d drones) from cargo", stacks, items)
end

-- Purge junk drones from the CHESTS, at most `budget` stacks per call:
-- pull them into free cargo slots (storage cache), then trash them.
function M.purgeStorage(ctx, budget)
  local w = ctx.world
  local st = storage(ctx)
  if not (w.config.discardJunkDrones and st) then return "purge: off" end
  budget = budget or w.config.purgeStacksPerRound or 24
  local traits = pbTraits(ctx)
  local done, items = 0, 0
  -- triage ONCE per call (memory: per-iteration triage ran Billy out of
  -- RAM); its junk set is keyed by stack tables, valid across rebuilds
  readCargo(ctx)
  local info = triageInfo(ctx, traits, beeRecords(ctx, traits))
  while done < budget do
    readCargo(ctx)
    local recs = beeRecords(ctx, traits)
    local pulled = {}
    for _, r in ipairs(recs) do
      if done + #pulled >= budget then break end
      if r.where == "storage" and PBC.droneTriage(r, info) == "junk" then
        local free = freeCargoSlot(ctx)
        if not free then break end
        local moved = st:withdraw(r.store, r.slot, nil, free)
        if moved and moved > 0 then pulled[#pulled + 1] = free end
      end
    end
    syncFromCache(ctx, st)
    if #pulled == 0 then break end
    local stacks, n = toTrash(ctx, pulled, "purge")
    if not stacks then return "purge: " .. tostring(n) end
    done, items = done + stacks, items + n
  end
  return string.format("purge: trashed %d junk drone stack(s) (%d drones) from the chests", done, items)
end

-- BANK CHEST SYNC (user, 2026-11-29: "a specific chest that is reserved for
-- banked bees ... the bank should have princess and their drones next to
-- each other"). Lays the bank chest out per PBC.bankPlan: one row per
-- species, bank princess in column 1, its line drones merged into ONE stack
-- beside her (plus best pure drones while the line is short). Anything else
-- in the bank chest goes to the working stores. At most `budget` stack
-- moves per call, so a messy chest converges over a few rounds.
function M.syncBankChest(ctx, budget)
  bump(ctx, "syncBankChest")
  local w = ctx.world
  local st = storage(ctx)
  if not st then return "bank: off (no storage cache)" end
  local B, work = nil, {}
  for i = 1, #st.stores do
    if st.isBank(i) then B = B or i else work[#work + 1] = i end
  end
  if not B then return "bank: off (no bank chest configured)" end
  budget = budget or tonumber(w.config.bankSyncMovesPerRound) or 16
  local traits = pbTraits(ctx)
  if #traits == 0 then return "bank: no traits yet" end
  readCargo(ctx)
  local recs = beeRecords(ctx, traits)
  local _, minD = reserve(ctx)
  local cols = tonumber(w.config.bankColumns) or 5
  local lineFns = {}
  local plan = PBC.bankPlan(recs, {
    bankStore = B, slots = st.stores[B].size, cols = cols, minD = minD,
    lineFn = function(sp)
      if lineFns[sp] == nil then
        local _, _, f = speciesLine(ctx, recs, traits, sp)
        lineFns[sp] = f
      end
      return lineFns[sp]
    end,
    isPerfect = function(g) return w_isPerfect(ctx, traits, g) end,
    good = function(r) return goodCount(r, traits) end,
    -- identical stacks (same item + genome) share a bank column and merge
    sameKey = function(r) return r.stack and SC.signature(r.stack) or nil end,
    fertile = function(r)
      local f = r.genotype and r.genotype.fertility
      return f ~= nil and f.active == "good"
    end,
  })
  -- coordinates only: the cache replaces stack tables as things move
  local place, evict = {}, {}
  -- IN-ROW SHUFFLES (2026-12-01 [bank-moves]: Bobby's Rocky singles rotated
  -- B7->B9->B8->B10 and Forest x19/x1 swapped B12<->B13 every round): a
  -- drone already in its row whose target column holds a DIFFERENT stack
  -- would only bounce back into a free column of the same row. Column order
  -- within a row is cosmetic, so it stays put; an identical target (merge)
  -- or an empty one still moves.
  local Bslots = st.stores[B].slots
  local function settledInRow(r, t)
    if (r.slot - 1) % cols == 0 or (t - 1) % cols == 0 then return false end
    if math.floor((r.slot - 1) / cols) ~= math.floor((t - 1) / cols) then return false end
    local occ = Bslots[t]
    if not occ then return false end
    return not (r.stack and SC.signature(occ) == SC.signature(r.stack))
  end
  for _, r in ipairs(recs) do
    local t = plan.target[r]
    local inB = r.where == "storage" and r.store == B
    if t and inB and r.slot ~= t and settledInRow(r, t) then
      t = r.slot
    end
    if t and not (inB and r.slot == t) then
      place[#place + 1] = { where = r.where, store = r.store, slot = r.slot, target = t, size = r.size or 1,
        sig = r.stack and SC.signature(r.stack) or nil,
        what = string.format("%s%s %s x%d", r.role == "princess" and "P" or "D", r.pure and "" or "~",
          tostring(r.species), r.size or 1) }
    elseif inB and not t then
      evict[#evict + 1] = { store = B, slot = r.slot,
        what = string.format("%s%s %s x%d", r.role == "princess" and "P" or "D", r.pure and "" or "~",
          tostring(r.species), r.size or 1) }
    end
  end
  -- non-bee junk sitting in the bank chest (combs etc.) is evicted too
  local seenB = {}
  for _, r in ipairs(recs) do if r.where == "storage" and r.store == B then seenB[r.slot] = true end end
  for s = 1, st.stores[B].size do
    if st.stores[B].slots[s] and not seenB[s] then evict[#evict + 1] = { store = B, slot = s } end
  end
  local function workRoom()
    local n = 0
    for _, i in ipairs(work) do n = n + st:freeSlots(i) end
    return n
  end
  local moves, stuck, skipped = 0, 0, 0
  local moveLog = {}
  -- REFUSED PLACEMENTS (2026-12-01 timing: Bobby moved the same 4 look-alike
  -- stacks -- hidden NBT differs, the row's drone columns taken -- out of
  -- the working chest and back every round, ~23 s a round): a genome whose
  -- placement bounced is left alone for bankRetryRounds rounds
  ctx.state.bankSyncRound = (ctx.state.bankSyncRound or 0) + 1
  local round = ctx.state.bankSyncRound
  ctx.state.bankRefused = ctx.state.bankRefused or {}
  local refused = ctx.state.bankRefused
  local retry = tonumber(w.config.bankRetryRounds) or 10
  -- 1. evict what isn't bank (a mixed chest that became the bank: in-game
  --    storage 2 held ~40 working stacks)
  for _, e in ipairs(evict) do
    if moves >= budget then break end
    if workRoom() == 0 then stuck = stuck + 1; break end
    local free = freeCargoSlot(ctx)
    if not free then break end
    local moved = st:withdraw(e.store, e.slot, nil, free)
    if moved and moved > 0 then
      moves = moves + 1
      moveLog[#moveLog + 1] = "out " .. tostring(e.what or "?") .. " B" .. e.slot
      st:deposit(free, work)
    end
  end
  -- 2. bring each bank bee to its row slot (identical line stacks merge)
  for _, p in ipairs(place) do
    if moves >= budget then break end
    local bounced = p.sig and refused[p.sig]
    if bounced and round - bounced < retry and p.where ~= "cargo" then
      skipped = skipped + 1
      goto nextPlace
    end
    local cslot
    if p.where == "cargo" then
      cslot = p.slot
    else
      cslot = freeCargoSlot(ctx)
      if not cslot then break end
      local moved = st:withdraw(p.store, p.slot, nil, cslot)
      if not moved or moved <= 0 then cslot = nil end
    end
    if cslot then
      moves = moves + 1
      moveLog[#moveLog + 1] = string.format("in %s %s%s->B%d", p.what or "?",
        p.where == "cargo" and "c" or ("s" .. tostring(p.store) .. ":"), tostring(p.slot), p.target)
      local moved = st:placeInto(B, p.target, cslot)
      local left = w.ic.getStackInInternalSlot(cslot)
      if left and left.name then
        -- refused (hidden NBT differs) or the slot is taken: the next empty
        -- drone column of the same row, else back to working storage. Either
        -- way the plan's slot refused it: a chest stack is left alone for
        -- bankRetryRounds (a look-alike landing in another free column of
        -- the row was re-planned every round otherwise)
        if p.sig and p.where ~= "cargo" then refused[p.sig] = round end
        local row0 = math.floor((p.target - 1) / cols) * cols
        for c = 2, cols do
          if not st.stores[B].slots[row0 + c] then
            st:placeInto(B, row0 + c, cslot)
            left = w.ic.getStackInInternalSlot(cslot)
            if not (left and left.name) then break end
          end
        end
        if left and left.name and p.where ~= "cargo" then
          st:deposit(cslot, work); stuck = stuck + 1
          if p.sig then refused[p.sig] = round end
        end
      end
    end
    ::nextPlace::
  end
  readCargo(ctx)
  syncFromCache(ctx, st)
  if #moveLog > 0 and w.config.bankMoveLog ~= false then
    print("[bank-moves] " .. table.concat(moveLog, ", "))
  end
  local left = math.max(0, #place + #evict - moves - skipped)
  return string.format("bank: chest %d holds %d species row(s); moved %d stack(s)%s%s", B, #plan.rows, moves,
    left > 0 and (", " .. left .. " still to sort") or ", sorted",
    stuck > 0 and (" (" .. stuck .. " stuck: refused or working storage full)") or "")
    .. (skipped > 0 and (" (" .. skipped .. " refused earlier, retried in " .. retry .. " rounds)") or "")
end

function M.enqueueBreedingJob(ctx)
  bump(ctx, "enqueueBreedingJob")
  local w = ctx.world
  local job, spec, site = ctx.state.currentJob, ctx.state.currentJobSpec, ctx.state.currentSite
  if not job then return "no_job" end
  if job.type == "done" then return "job_done:" .. tostring(ctx.state.currentClimbTarget) end
  if job.type == "blocked" then return "blocked:" .. tostring(job.need) end
  if job.type == "quality" or job.type == "imprint" then
    if not site then return "no_site" end
    local k = recKey(job.princess)
    if k then
      ctx.state.princessTakenThisRound = ctx.state.princessTakenThisRound or {}
      ctx.state.princessTakenThisRound[k] = true
    end
    local r = enqueueQuality(ctx)
    if not tostring(r):match("^loaded") then
      -- (a perfect-bee "quality" job's species is the line, not a target)
      local sp = job.donor or (job.type == "imprint" and ctx.state.currentSpreadTarget) or nil
      if sp then
        ctx.state.failedThisRound = ctx.state.failedThisRound or {}
        ctx.state.failedThisRound[sp] = true
      end
    end
    return r
  end
  if not spec or not site then return "no_spec_or_site" end
  -- refused before the fetch (climate): nothing to load here
  if ctx.state.fetchRefusal then
    local r = ctx.state.fetchRefusal
    ctx.state.fetchRefusal = nil
    return r
  end
  local waiting = conditionGate(ctx)
  if waiting then return waiting end
  local cen = refreshCensus(ctx)
  local pKeyUsed, dKeyUsed = spec.pKey, spec.dKey
  -- only princesses this housing's climate takes
  local pe = usableList(ctx, cen.cargoKeys[spec.pKey])[1]
  if not pe and spec.pAltKey then pe = usableList(ctx, cen.cargoKeys[spec.pAltKey])[1]; pKeyUsed = spec.pAltKey end
  local de = firstEntry(cen.cargoKeys, spec.dKey)
  if not de and spec.dAltKey then de = firstEntry(cen.cargoKeys, spec.dAltKey); dKeyUsed = spec.dAltKey end
  -- GROW pairing (user, 11-29): a pure princess may take a pure or a pure
  -- traitmax drone; a banked pure TRAITMAX princess only a pure traitmax
  -- drone (else her offspring loses the traits). Prefer a plain pure
  -- princess so the traitmax bank is only bred when it has to be.
  if job.type == "grow" and pe and de then
    local traits = pbTraits(ctx)
    if traits and #traits > 0 then
      local recs, bySlot = beeRecords(ctx, traits), {}
      for _, r in ipairs(recs) do if r.where == "cargo" then bySlot[r.slot] = r end end
      local function tm(e)
        local r = e and bySlot[e.slot]
        return r ~= nil and w_isPerfect(ctx, traits, r.genotype)
      end
      local plist, dlist = usableList(ctx, cen.cargoKeys[pKeyUsed]), cen.cargoKeys[dKeyUsed] or {}
      -- a DONOR's grow pairs parents homozygous good on what it donates
      -- first (GG x GG only breeds GG: the donated allele can't drift out)
      local dt = M.donorTraits(ctx, job.species, traits)
      if #dt > 0 then
        local function ggFirst(list)
          local a, b = {}, {}
          for _, e in ipairs(list) do
            local r = bySlot[e.slot]
            if r and ggOn(r, dt) then a[#a + 1] = e else b[#b + 1] = e end
          end
          for _, e in ipairs(b) do a[#a + 1] = e end
          return a
        end
        plist, dlist = ggFirst(plist), ggFirst(dlist)
      end
      local bp, bd
      if job.traitmaxOnly then
        -- a REQUEST grow (core/nodes/req.lua): traitmax x traitmax only, so
        -- every offspring drone is the traitmaxed genome the user ordered
        for _, e in ipairs(plist) do if tm(e) then bp = e; break end end
        if not bp then return "request_blocked: no traitmax princess in cargo" end
        for _, e in ipairs(dlist) do if tm(e) then bd = e; break end end
        if not bd then return "request_blocked: no traitmax drone in cargo" end
      else
      for _, e in ipairs(plist) do if not tm(e) then bp = e; break end end
      end
      if job.traitmaxOnly then -- picked above
      elseif bp then
        for _, e in ipairs(dlist) do if not tm(e) then bd = e; break end end
        bd = bd or dlist[1]
      else
        bp = plist[1]
        for _, e in ipairs(dlist) do if tm(e) then bd = e; break end end
        if not bd then return "grow_blocked: a traitmax princess needs a traitmax drone" end
      end
      pe, de = bp or pe, bd or de
    end
  end
  -- the princess is in cargo but this housing's climate refuses her (the
  -- resident-cargo path skips fetchJobParents' pre-check; Molly 2026-12-02:
  -- "seedPrincess White" with a Wintry princess at the 5 pure alvearies,
  -- job_parents_missing_in_cargo for 10 rounds, nothing loaded): the step is
  -- off here this round, plan again
  if not pe and ((cen.cargoKeys[spec.pKey] and #cen.cargoKeys[spec.pKey] > 0)
      or (spec.pAltKey and cen.cargoKeys[spec.pAltKey] and #cen.cargoKeys[spec.pAltKey] > 0)) then
    local jsp = S1C.jobSpecies(job)
    if jsp then
      local k = M._siteKey(site)
      ctx.state.siteSkip = ctx.state.siteSkip or {}
      ctx.state.siteSkip[k] = ctx.state.siteSkip[k] or {}
      ctx.state.siteSkip[k][jsp] = true
      ctx.state.replanHere = true
    end
    return "env_refused_resident:" .. tostring(spec.pKey)
  end
  if not pe or not de then return "job_parents_missing_in_cargo" end
  local refused = envRefused(ctx, pe.slot)
  if refused then return refused end
  if job.type == "mutate" then
    local conds
    for _, st in ipairs(ctx.state.climbPlan and ctx.state.climbPlan.steps or {}) do
      if st.result == job.result then conds = st.conditions end
    end
    local fwait = ensureFoundation(ctx, site, nil, nil, job.result, conds or {})
    if fwait then return fwait end
  end
  if not w.nav.gotoXZ(site.x, site.z) then return "nav_failed_to_apiary" end
  local down = w.sides.down
  local guard = w.legacy.apiaryLoadGuard(down, site)
  if guard then return guard end
  -- DRONE FIRST, then the princess: Forestry mates a princess with
  -- whatever sits in the drone slot the moment she lands in the queen
  -- slot. Princess-first mated her with the previous load's leftover drone
  -- (in-game: "x Diligent" bred Machinist offspring, grow pairs of pure
  -- Cultivated gave Noble/Diligent hybrids, and every apiary kept a lone
  -- unused drone -- the one we meant to load).
  local dSlot = de.slot
  local dStack = w.ic.getStackInInternalSlot(dSlot)
  if dStack and (dStack.size or 1) > 1 then
    local free = freeCargoSlot(ctx, { [pe.slot] = true })
    if not free then readCargo(ctx); return "cargo_full_cannot_split_drone_stack" end
    w.robotLib.select(dSlot)
    w.robotLib.transferTo(free, 1)
    dSlot = free
  end
  w.robotLib.select(dSlot)
  if not w.beekeeper.swapDrone(down) then readCargo(ctx); return "swap_drone_failed" end
  w.robotLib.select(pe.slot)
  if not w.beekeeper.swapQueen(down) then readCargo(ctx); return "swap_queen_failed" end
  if job.type == "grow" then
    ctx.state.pendingGrowQueens = ctx.state.pendingGrowQueens or {}
    ctx.state.pendingGrowQueens[site.name or (site.x .. ":" .. site.z)] = job.species
  end
  -- claim the species for this apiary until its offspring is harvested
  claimSite(ctx, site, job.type, S1C.jobSpecies(job))
  readCargo(ctx)
  return string.format("loaded %s at %s: %s(s%d) x %s(s%d)", job.type, tostring(site.name),
    pKeyUsed, pe.slot, dKeyUsed, de.slot)
end

-- Chk1: has the climb target met the banking reserve? (BOOLEAN -- the sim's
-- version returns the truthy string "no_target" when there is no target,
-- which makes Chk1 -> Bank fire with nothing to bank; not repeated here.)
function M.targetSpeciesMetBankingReq(ctx)
  local target = ctx.state.currentClimbTarget
  if not target then return false end
  local rec = (ctx.state.census and ctx.state.census.summary or {})[target]
  local s1 = ctx.state.s1 or {}
  return rec ~= nil and (rec.purePrincesses or 0) >= (s1.minPrincesses or 1)
    and (rec.pureDrones or 0) >= (s1.minDrones or 8)
end

function M.buildPerfectBeeBank(ctx)
  local target = ctx.state.currentClimbTarget
  if not target then return "bank_no_target" end
  return "banked donor: " .. target .. " (bank lives in storage; nothing to move)"
end

-- --------------------------------------------------------------------- --
-- STUBS: not yet ported to real hardware
-- --------------------------------------------------------------------- --

M.TODO = {
  "rainbowCollect", "speciesClimb",
}

for _, name in ipairs(M.TODO) do
  M[name] = function(ctx)
    ctx.state.mcTodo = ctx.state.mcTodo or {}
    ctx.state.mcTodo[name] = (ctx.state.mcTodo[name] or 0) + 1
    return "mc_todo:" .. name
  end
end

-- --------------------------------------------------------------------- --
-- MVP REQUESTS (mc/features/requests.lua, user 2026-12-01): the menu chest
-- holds one traitmaxed drone token per finished bank, the request chest is
-- where the user puts tokens, the output chest gets a stack of traitmaxed
-- drones per request. These are the world-side primitives; the planning is
-- in the feature. Only SURPLUS above the bank reserve is ever handed out.
-- --------------------------------------------------------------------- --

M.isFoundationSite = isFoundationSite

-- per species: traitmaxed (perfect) princesses / drones in cargo + storage,
-- and the storage drone records (largest stack first) to withdraw from
function M.traitmaxStock(ctx)
  local traits = pbTraits(ctx)
  local out = {}
  if #traits == 0 then return out end
  for _, r in ipairs(beeRecords(ctx, traits)) do
    if r.species and w_isPerfect(ctx, traits, r.genotype) then
      local s = out[r.species] or { princesses = 0, drones = 0, droneRecs = {} }
      out[r.species] = s
      if r.role == "princess" then s.princesses = s.princesses + (r.size or 1)
      elseif r.role == "drone" then
        s.drones = s.drones + (r.size or 1)
        if r.where == "storage" then s.droneRecs[#s.droneRecs + 1] = r end
      end
    end
  end
  for _, s in pairs(out) do
    table.sort(s.droneRecs, function(a, b) return (a.size or 0) > (b.size or 0) end)
  end
  return out
end

-- the bank reserve in drones (1/16 policy: config.genebank.minDrones)
function M.reserveDrones(ctx)
  local _, d = reserve(ctx)
  return d
end

-- {slot, stack} of every stack in the chest at pos (flies there)
function M.chestStacks(ctx, pos)
  local w = ctx.world
  if not (pos and w.nav.gotoXZ(pos.x, pos.z)) then return nil, "nav_failed" end
  local down = w.sides.down
  local size = w.ic.getInventorySize(down)
  if not size or size <= 0 then return nil, "not_an_inventory" end
  local out = {}
  for s = 1, size do
    local st = w.ic.getStackInSlot(down, s)
    if st then out[#out + 1] = { slot = s, stack = st } end
  end
  return out
end

-- the species name of a bee item (analyzed or not), or nil
function M.beeSpeciesOf(ctx, stack)
  local w = ctx.world
  local st0 = storage(ctx)
  local classify = (st0 or {}).classify or legacyClassify(w)
  local bee = stack and classify(stack)
  return bee and bee.species or nil, bee and bee.role or nil
end

-- suck one chest slot (robot must be above that chest) into a free cargo slot
function M.suckChestSlot(ctx, slot)
  local w = ctx.world
  local free = freeCargoSlot(ctx)
  if not free then return nil, "cargo_full" end
  w.robotLib.select(free)
  local ok = w.ic.suckFromSlot(w.sides.down, slot)
  readCargo(ctx)
  if not ok then return nil, "suck_failed" end
  return free
end

-- drop cargo slots into the chest at pos; returns items moved, slots left over
function M.dropCargoAt(ctx, pos, slots)
  local w = ctx.world
  if not (pos and w.nav.gotoXZ(pos.x, pos.z)) then return 0, slots end
  local down = w.sides.down
  local size = w.ic.getInventorySize(down) or 0
  local moved, rest = 0, {}
  for _, slot in ipairs(slots) do
    w.robotLib.select(slot)
    local st = w.ic.getStackInInternalSlot(slot)
    local before = (st and st.size) or 0
    for s = 1, size do
      if not w.ic.getStackInInternalSlot(slot) then break end
      w.ic.dropIntoSlot(down, s)
    end
    local after = w.ic.getStackInInternalSlot(slot)
    moved = moved + before - ((after and after.size) or 0)
    if after then rest[#rest + 1] = slot end
  end
  readCargo(ctx)
  return moved, rest
end

-- withdraw n traitmaxed drones of X from storage into cargo; never below
-- `keep` (the reserve) counting every traitmaxed X drone. Returns the cargo
-- slots and how many came out.
function M.withdrawTraitmaxDrones(ctx, X, n, keep)
  local st = storage(ctx)
  if not st then return {}, 0, "no_storage_cache" end
  local stock = M.traitmaxStock(ctx)[X]
  if not stock then return {}, 0, "none" end
  local spare = stock.drones - (keep or 0)
  local want = math.min(n, spare)
  local slots, got = {}, 0
  for _, r in ipairs(stock.droneRecs) do
    if got >= want then break end
    local free = freeCargoSlot(ctx)
    if not free then break end
    local take = math.min(want - got, r.size or 1)
    local moved = st:withdraw(r.store, r.slot, take, free)
    syncFromCache(ctx, st)
    if moved and moved > 0 then slots[#slots + 1] = free; got = got + moved end
  end
  readCargo(ctx)
  return slots, got
end

-- --------------------------------------------------------------------- --
-- construction
-- --------------------------------------------------------------------- --

--[[ opts:
  legacy   = require("bee_keeper_manager")   (required)
  nav      = require("bee_keeper_nav")       (required, setHome already called)
  config   = legacy config table with sites/storage resolved (required)
  ic       = component.inventory_controller  (required)
  robotLib = require("robot")                (required)
  -- needed by the S1/traitmax port (optional for the I/O-only probe):
  beekeeper = component.beekeeper
  sides     = require("sides")
  traitmax  = require("bee_traitmax")         (legacy)
  traitCfg  = require("bee_trait_config")     (legacy)
--]]
function M.new(opts)
  assert(opts and opts.legacy and opts.nav and opts.config and opts.ic and opts.robotLib,
    "robot_world.new: legacy, nav, config, ic and robotLib are all required")
  local world = {
    legacy = opts.legacy,
    nav = opts.nav,
    config = opts.config,
    ic = opts.ic,
    robotLib = opts.robotLib,
    beekeeper = opts.beekeeper,
    sides = opts.sides or { down = 0 },
    traitmax = opts.traitmax,
    traitCfg = opts.traitCfg,
    stats = { slotQueries = 0 },
    storageCache = opts.storageCache, -- route storage through mc/world/storage_cache
    breeding = opts.breeding,         -- legacy bee_breeding (perfect-bee loop)
    classify = opts.classify,         -- optional override of legacy classifyBee
    foundation = opts.foundation,     -- Watson's dislocator (mc/run; see specialGate)
    backend = "mc",
  }
  -- SLOT CACHE (config.slotCache, default on): the robot's own inventory
  -- read once until something may have changed it (mc/world/slot_cache.lua)
  local SlotCache = require("mc.world.slot_cache")
  SlotCache.install(opts.config.slotCache ~= false)
  -- TIMING (config.timing): time every world step + the hardware under it,
  -- one [timing] block per round (mc/world/timing.lua)
  local T
  if opts.config.timing then
    local Timing = require("mc.world.timing")
    T = Timing.new()
    world.timing = T
    world.nav = T.wrapLib(world.nav, "nav")
    world.legacy = T.wrapLib(world.legacy, "legacy")
    -- the component proxies themselves, IN PLACE: legacy code reaches them
    -- through component.* directly, so per-method cost shows up everywhere
    local okC, component = pcall(require, "component")
    if okC and type(component) == "table" then
      for _, name in ipairs({ "inventory_controller", "robot", "beekeeper", "geolyzer" }) do
        local okP, p = pcall(function() return component[name] end)
        if okP and type(p) == "table" then Timing.wrapProxy(p, "c." .. name) end
      end
    else
      world.ic = T.wrapLib(world.ic, "ic")
      world.robotLib = T.wrapLib(world.robotLib, "robot")
      world.beekeeper = T.wrapLib(world.beekeeper, "beekeeper")
    end
    Timing.wrapSleep()
    -- the heavy internal steps too (rebinding the locals: every closure
    -- in this file reads them through the same upvalue)
    readCargo = T.api("fn.readCargo", readCargo)
    syncFromCache = T.api("fn.syncFromCache", syncFromCache)
    offloadWithCache = T.api("fn.offloadWithCache", offloadWithCache)
    refreshCensus = T.api("fn.refreshCensus", refreshCensus)
    pbTraits = T.api("fn.pbTraits", pbTraits)
    beeRecords = T.api("fn.beeRecords", beeRecords)
    speciesLine = T.api("fn.speciesLine", speciesLine)
    triageInfo = T.api("fn.triageInfo", triageInfo)
    if PBC and not PBC._timed then
      PBC._timed = true
      for _, k in ipairs({ "bankPlan", "spreadClass", "droneTriage" }) do
        local f, name = PBC[k], "pb_core." .. k
        if f then PBC[k] = function(...) return Timing.timedCall(name, f, ...) end end
      end
    end
  end
  for k, v in pairs(M) do
    if type(v) == "function" and k ~= "new" and k ~= "readCargo" and k ~= "refreshCensus"
        and k ~= "_conditionGate" and k ~= "_storage" and k ~= "bankReport" then
      if T and k:sub(1, 1) ~= "_" then
        local f = T.api(k, v)
        if k == "syncBankChest" then
          -- the end of a round: print where its time went
          world[k] = function(...)
            local r = table.pack(f(...))
            if T.depth == 0 then print(T.report("round")); print("[timing]   " .. SlotCache.report()) end
            return table.unpack(r, 1, r.n)
          end
        else
          world[k] = f
        end
      else
        world[k] = v
      end
    end
  end
  return world
end

return M

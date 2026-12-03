--[[
  mc/features/envcheck.lua -- OWNED BY THE ENVCHECK SESSION (MVP, 2026-12-01).
  Hooks: see mc/features.lua. The decisions are mc/features/envcheck_core.lua
  (pure, unit-tested); this file gathers the data and moves the bees.

  1. UNBREEDABLE MUTATIONS. Every round (and once at startup) it works out
     which species the robot is after but can't produce in this pen (climate,
     biome, foundation block, dimension, date: envcheck_core.analyze), chained
     parents first. Then:
       - ctx.state.envBlocked = that set: mc/world/robot_world treats those
         species as taken (APIARY CLAIMS), so no apiary keeps retrying them
         and the rest of the climb carries on
       - a mutation_manual notice per species says exactly what to do
       - the parent pair (princess + a few drones), from SURPLUS only (never
         a bank slot, never below the reserve), goes into the OUTPUT chest
         (config.outputPos, setup role 'o'), once per species and role;
         output_full when it doesn't fit (the bees stay put)
  2. INPUT CHEST (config.inputPos, setup role 'i'), on the user command
     scan_input: princesses and drones are taken into cargo, analysed and
     stored (pure ones reach the bank at the bank sync); input_scanned says
     what was found. Queens and anything else stay in the chest.

  Settings (all optional), config.envcheck = {
    temp = "Normal", hum = "Normal",  -- the pen's climate (Plains: Normal/Normal)
    biomes = { "plains" },            -- biome tags the pen meets (default: plains
                                      -- if mc_accepted has plains_biome)
    allow = { "Clay" },               -- never block these
    block = { "Common" },             -- always block these (a mutation that fails here)
    drones = 4,                       -- drones per delivered pair
  }
  3. LOAD GUARD: a princess of a species that can't work in this pen's
     climate never goes into an apiary (f.world.envRefuse, asked by
     mc/world/robot_world right before a load). A queen already sitting in an
     apiary that can't work here gets a notice telling the user to take her
     out (the robot can't take queens out); it clears once she is gone.
     In-game (Martin, before the guard): Sinister, Fiendish, Demonic and two
     Marshy queens held all 5 apiaries, making nothing.
  State: /home/envcheck.dat = { delivered = { [species] = { princess = true, drone = n } } }
--]]
local C = require("mc.features.envcheck_core")

local M = {}
M.STATE_FILE = "/home/envcheck.dat"
M.SPECIES_FILE = "/home/bee_species.dat"
M.ACCEPTED_FILE = "/home/mc_accepted.txt"

local function ser() return require("serialization") end

local function readState(io_)
  local f = (io_ or io).open(M.STATE_FILE, "r")
  if not f then return { delivered = {} } end
  local s = f:read("*a"); f:close()
  local ok, t = pcall(ser().unserialize, s)
  if ok and type(t) == "table" then t.delivered = t.delivered or {}; return t end
  return { delivered = {} }
end

local function writeState(st, io_)
  local f = (io_ or io).open(M.STATE_FILE, "w")
  if f then f:write(ser().serialize(st)); f:close() end
end

-- species -> { temp, hum } from bee_species.dat (one line per species)
local climateCache
local function loadClimate(io_)
  if climateCache then return climateCache end
  climateCache = {}
  local f = (io_ or io).open(M.SPECIES_FILE, "r")
  if not f then return climateCache end
  for line in f:lines() do
    local name = line:match('name="(.-)"')
    local t, h = line:match('temperature="(%a+)"'), line:match('humidity="(%a+)"')
    if name and t and h and not climateCache[name] then climateCache[name] = { t, h } end
  end
  f:close()
  return climateCache
end

local function canon(s) return (tostring(s):upper():gsub("[^A-Z0-9]", "")) end

-- species -> { tempTol, humTol } from config.templates (bee_templates.dat)
local function tolFn(config)
  local byCanon
  return function(sp)
    if not config.templates then return nil end
    if not byCanon then
      byCanon = {}
      for key, t in pairs(config.templates) do
        local tr = type(t) == "table" and t.traits
        if tr and (tr.temperatureTolerance or tr.humidityTolerance) then
          byCanon[canon(key)] = { tr.temperatureTolerance, tr.humidityTolerance }
        end
      end
    end
    return byCanon[canon(sp)]
  end
end

local function accepted(io_)
  local set = {}
  local f = (io_ or io).open(M.ACCEPTED_FILE, "r")
  if f then
    for line in f:lines() do if line ~= "" then set[line] = true end end
    f:close()
  end
  return set
end

-- the pen as envcheck_core sees it
function M.pen(f, io_)
  local ec = f.config.envcheck or {}
  local acc = accepted(io_)
  local biomes = {}
  for _, b in ipairs(ec.biomes or (acc.plains_biome and { "plains" }) or {}) do biomes[b:lower()] = true end
  local found = {}
  local fd = f.world and f.world.foundation
  for _, b in pairs(fd and fd.cfg and fd.cfg.blocks or {}) do
    if b.label then found[b.label] = true end
  end
  return { temp = ec.temp or "Normal", hum = ec.hum or "Normal", biomes = biomes,
    -- an alveary pen (stage 2): one climate per kind of alveary in it
    climates = ec.climates,
    foundations = found, gtMachine = acc.gt_machine and true or false }
end

-- what the robot is after: the climb list (targets, steps and their parents,
-- imports), the traitmax plan's donors, and every species in the pen
function M.wanted(f, cen)
  local list, seen = {}, {}
  local function add(sp) if sp and not seen[sp] then seen[sp] = true; list[#list + 1] = sp end end
  local cl = f.config.climbListData
  for _, st in ipairs(cl and cl.steps or {}) do add(st.princess); add(st.drone); add(st.result) end
  for _, t in ipairs(cl and cl.targets or {}) do add(t.species) end
  for _, sp in ipairs(cl and cl.imports or {}) do add(sp) end
  local plan = f.ctx and f.ctx.state and f.ctx.state.traitmaxPlan
  for _, sp in ipairs(plan and plan.donors or {}) do add(sp) end
  local names = {}
  for sp in pairs(cen and cen.summary or {}) do names[#names + 1] = sp end
  table.sort(names)
  for _, sp in ipairs(names) do add(sp) end
  return list
end

-- a listed step's ONE recipe (what the climb uses), else the graph's
function M.recipesOf(f)
  local cl, graph = f.config.climbListData, f.config.mutationGraph
  local listed = {}
  for _, st in ipairs(cl and cl.steps or {}) do listed[st.result] = { st } end
  return function(X)
    if listed[X] then return listed[X] end
    local out = {}
    for _, r in ipairs(graph and graph.byResult and graph.byResult[X] or {}) do
      out[#out + 1] = { princess = r.princess, drone = r.drone, chance = r.chance, conditions = r.conditions }
    end
    return out
  end
end

local function haveFn(cen)
  return function(sp)
    local h = cen and cen.summary and cen.summary[sp]
    return { P = h and h.purePrincesses or 0, D = h and h.pureDrones or 0 }
  end
end

-- analyse and hand the blocked set to the scheduler; logs changes
function M.check(f, cen, io_)
  local ec = f.config.envcheck or {}
  local allow = {}
  for _, sp in ipairs(ec.allow or {}) do allow[sp] = true end
  local block = {}
  for _, sp in ipairs(ec.block or {}) do block[sp] = true end
  local res = C.analyze({
    wanted = M.wanted(f, cen), recipesOf = M.recipesOf(f), pen = M.pen(f, io_),
    data = { climate = function(sp) return loadClimate(io_)[sp] end, tol = tolFn(f.config) },
    have = haveFn(cen), allow = allow, block = block,
  })
  local new = C.blockedSet(res)
  local old = f.ctx.state.envBlocked or {}
  local changed = false
  for k in pairs(new) do if not old[k] then changed = true end end
  for k in pairs(old) do if not new[k] then changed = true end end
  f.ctx.state.envBlocked = new
  if changed then
    if #res.order == 0 then
      f.out.say("[envcheck] no blocked mutations")
    else
      f.out.say("[envcheck] %d blocked mutation(s); details:", #res.order)
    end
    for _, X in ipairs(res.order) do
      local info = res.blocked[X]
      local detail = C.blockedMutationText(X, info)
      f.out.say("[envcheck] blocked mutation: %s", detail)
      f.out.dbg("[envcheck] blocked mutation: %s", detail)
    end
  end
  return res
end

-- notices: one per blocked species; a species no longer blocked loses its notice
local function updateNotices(f, res, st)
  local N = require("mc.notices")
  local now = os.time and os.time() or 0
  local noOut = f.config.outputPos == nil
  for _, X in ipairs(res.order) do
    N.add(f.notices, C.notice(X, res.blocked[X], res.neededBy, st.delivered[X], noOut), now)
  end
  for _, n in ipairs(f.notices.list) do
    local X = n.kind == "mutation_manual" and n.key:match("^mutation:(.+)$")
    if X and not res.blocked[X] then N.remove(f.notices, n.key) end
  end
end

-- ------------------------------------------------------------------------
-- hardware: output chest delivery
-- ------------------------------------------------------------------------

local function freeCargoSlot(f)
  local w = f.world
  for slot = 1, w.robotLib.inventorySize() do
    if slot ~= f.config.honeySlot and w.ic.getStackInInternalSlot(slot) == nil then return slot end
  end
  return nil
end

-- free slots in the chest below
local function chestFree(f)
  local w = f.world
  local down = f.sides.down
  local size = w.ic.getInventorySize(down) or 0
  local free = 0
  for s = 1, size do if w.ic.getStackInSlot(down, s) == nil then free = free + 1 end end
  return free, size
end

-- a cargo slot holding a pure (sp, role) stack, or nil
local function cargoSource(f, st, sp, role)
  local RW = require("mc.world.robot_world")
  RW.readCargo(f.ctx)
  for slot, stack in pairs(f.ctx.state.cargo or {}) do
    local b = st.classify(stack)
    if b and b.pure and b.species == sp and b.role == role then return slot end
  end
  return nil
end

-- bring `count` pure (sp, role) bees into ONE cargo slot; -> slot, n | nil, why
-- The count is re-checked against the reserve on a fresh census first.
-- Princesses never come out of the bank chest. Drones may, up to the
-- surplus: the bank sync stacks a species' surplus drones in with its
-- reserve (decision_flow "Surplus drones in the bank chest"), so the 16
-- stay. In-game (Martin): 20 scanned Meadows drones all went to bank B17.
local function gather(f, sp, role, count, reserve)
  local RW = require("mc.world.robot_world")
  local st = RW._storage(f.ctx)
  if not st then return nil, "no storage cache" end
  local cen = RW.refreshCensus(f.ctx)
  local h = cen.summary and cen.summary[sp] or {}
  local have = role == "princess" and (h.purePrincesses or 0) or (h.pureDrones or 0)
  count = math.min(count, have - (role == "princess" and reserve.P or reserve.D))
  if count < 1 then return nil, "no surplus left" end
  local slot = cargoSource(f, st, sp, role)
  if slot then
    local stack = f.world.ic.getStackInInternalSlot(slot)
    return slot, math.min(count, stack and stack.size or 0)
  end
  local key = (role == "princess" and "P:" or "D:") .. sp
  for pass = 1, 2 do
    for _, e in ipairs(cen.storageKeys[key] or {}) do
      if (pass == 1 and not e.bank) or (pass == 2 and e.bank and role == "drone") then
        local free = freeCargoSlot(f)
        if not free then return nil, "cargo full" end
        local moved = st:withdraw(e.pos, e.slot, count, free)
        RW.refreshCensus(f.ctx)
        if moved and moved > 0 then return free, moved end
      end
    end
  end
  return nil, "no spare " .. key
end

function M.deliver(f, res, st, cen)
  local ec = f.config.envcheck or {}
  local gb = f.config.genebank or {}
  local reserve = { P = gb.minPrincesses or 1, D = gb.minDrones or 16 }
  local plan = C.deliveryPlan(res, haveFn(cen), reserve, st.delivered, ec.drones or 4)
  if #plan == 0 then return 0 end
  local out = f.config.outputPos
  if not out then
    f.out.dbg("[envcheck] %d parent stack(s) to deliver, but no output chest is set up (setup role 'o')", #plan)
    return 0
  end
  local N = require("mc.notices")
  -- room first: never take bees out of storage for a chest that is full
  if not f.nav.gotoXZ(out.x, out.z) then return 0, "nav: output chest unreachable" end
  local free = chestFree(f)
  if free < #plan then
    N.add(f.notices, { key = "output_full:envcheck", kind = "output_full",
      text = string.format("The output chest is full: %d parent stack(s) for manual mutations are waiting", #plan),
      todo = "Empty the output chest (take the bees out); the robot puts the parents in next round",
      reopen = true }, os.time and os.time() or 0)
    f.out.say("[envcheck] output chest full (%d free, %d needed): parents not delivered", free, #plan)
    return 0
  end
  N.remove(f.notices, "output_full:envcheck")
  local done = 0
  for _, item in ipairs(plan) do
    local slot, n = gather(f, item.parent, item.role, item.count, reserve)
    if slot and n and n > 0 then
      if not f.nav.gotoXZ(out.x, out.z) then break end
      local w = f.world
      local before = w.ic.getStackInInternalSlot(slot)
      w.robotLib.select(slot)
      w.robotLib.dropDown(n)
      local after = w.ic.getStackInInternalSlot(slot)
      local moved = (before and before.size or 0) - (after and after.size or 0)
      w.robotLib.select(1)
      if moved > 0 then
        local d = st.delivered[item.species] or {}
        if item.role == "princess" then d.princess = true else d.drone = moved end
        st.delivered[item.species] = d
        done = done + 1
        f.out.say("[envcheck] output chest: %d %s %s for %s", moved, item.parent, item.role, item.species)
      else
        f.out.say("[envcheck] output chest refused %s %s (kept in cargo)", item.parent, item.role)
      end
    else
      f.out.dbg("[envcheck] %s %s for %s: %s", item.parent, item.role, item.species, tostring(n))
    end
  end
  require("mc.world.robot_world").refreshCensus(f.ctx)
  return done
end

-- ------------------------------------------------------------------------
-- hardware: input chest scan
-- ------------------------------------------------------------------------

function M.scanInput(f)
  local N = require("mc.notices")
  local now = os.time and os.time() or 0
  local inp = f.config.inputPos
  if not inp then
    N.add(f.notices, { key = "input_scanned", kind = "input_scanned", reopen = true,
      text = "Input chest scan: no input chest is set up", todo = "Mark a chest as input (setup role 'i')" }, now)
    return "no input chest"
  end
  local w, down = f.world, f.sides.down
  local okNav, why = f.nav.gotoXZ(inp.x, inp.z)
  if not okNav then
    -- something in the way (a player standing in the flight layer, say):
    -- keep the scan queued for next round instead of dropping it silently
    require("mc.user_cmds").push(f.cmds, "scan_input")
    f.out.say("[envcheck] input chest unreachable (%s): scan kept for next round", tostring(why))
    return "nav: input chest unreachable"
  end
  local size = w.ic.getInventorySize(down) or 0
  local found, left, taken = {}, {}, {}
  for s = 1, size do
    local stack = w.ic.getStackInSlot(down, s)
    if stack then
      local role = C.inputRole(stack)
      local label = tostring(stack.label or stack.name)
      if role == "princess" or role == "drone" then
        local slot = freeCargoSlot(f)
        if not slot then
          left[#left + 1] = { label = label, size = stack.size or 1, why = "cargo full" }
        else
          w.robotLib.select(slot)
          w.ic.suckFromSlot(down, s, stack.size or 64)
          local got = w.ic.getStackInInternalSlot(slot)
          if got then
            found[#found + 1] = { label = label, size = got.size or 1 }
            taken[#taken + 1] = slot
          else
            left[#left + 1] = { label = label, size = stack.size or 1, why = "could not take" }
          end
        end
      else
        left[#left + 1] = { label = label, size = stack.size or 1, why = role == "queen" and "queen" or "not a bee" }
      end
    end
  end
  w.robotLib.select(1)
  -- analyse, then into the working stores (the bank sync moves pure ones
  -- into the bank, reserve first)
  local RW = require("mc.world.robot_world")
  RW.readCargo(f.ctx)
  if #taken > 0 then
    local an = f.world.analyzePending(f.ctx)
    if an then f.out.dbg("[envcheck] " .. an) end
    local st = RW._storage(f.ctx)
    if st then
      local order = {}
      for i = 1, #st.stores do if not st.isBank(i) then order[#order + 1] = i end end
      for _, slot in ipairs(taken) do st:deposit(slot, #order > 0 and order or nil) end
    end
    RW.refreshCensus(f.ctx)
    if f.world.syncBankChest then f.out.dbg("[envcheck] " .. tostring(f.world.syncBankChest(f.ctx))) end
  end
  local text = C.inputSummary(found, left)
  N.add(f.notices, { key = "input_scanned", kind = "input_scanned", reopen = true, text = text,
    todo = #found > 0 and "Nothing to do: the bees are in storage" or "Put princesses / drones in the input chest" }, now)
  f.out.say("[envcheck] " .. text)
  return text
end

-- ------------------------------------------------------------------------
-- hooks
-- ------------------------------------------------------------------------

-- ------------------------------------------------------------------------
-- load guard + queens that can't work here
-- ------------------------------------------------------------------------

local function allowSet(f)
  local allow = {}
  for _, sp in ipairs((f.config.envcheck or {}).allow or {}) do allow[sp] = true end
  return allow
end

-- fn(sp) -> nil | why: robot_world asks it before every princess goes into an
-- apiary (envcheck_core.refuseLoad)
function M.refuser(f, io_)
  local pen, allow = M.pen(f, io_), allowSet(f)
  local data = { climate = function(sp) return loadClimate(io_)[sp] end, tol = tolFn(f.config) }
  -- site (optional): an alveary pen gives every housing its own climate
  -- (config.siteClimates[site.name] = { temp, hum }). A refusal there that
  -- another housing would take is LOCAL (2nd result true): only this housing
  -- passes on that species, the rest of the pen still breeds it
  local siteClimates = f.config.siteClimates
  -- stack (optional): the bee itself; her analyzed genome's active
  -- tolerance alleles decide instead of her species' template (a hybrid can
  -- carry a narrower tolerance than her active species' template gives)
  return function(sp, site, stack)
    local own = stack and C.ownTolerance(stack)
    local d = data
    if own then d = { climate = data.climate, tol = function() return own end } end
    local cl = site and siteClimates and siteClimates[site.name or ""]
    if cl and sp and not allow[sp] then
      local here = { temp = cl[1], hum = cl[2], biomes = pen.biomes }
      local ok, need = C.works(sp, here, d)
      if not ok then
        local why = C.refuseLoad(sp, pen, d, allow)
        if why then return why, false end
        return "can't work in this alveary's climate " .. cl[1] .. "/" .. cl[2] .. " (needs " .. need
          .. (own and (", tolerance " .. own[1] .. "/" .. own[2]) or "") .. ")", true
      end
      return nil
    end
    return C.refuseLoad(sp, pen, d, allow)
  end
end

-- look at every apiary's queen slot (all of them the first time, then only
-- the ones with a stuck queen, to clear the notice once the user took her out)
function M.checkQueens(f, all)
  local N = require("mc.notices")
  local now = os.time and os.time() or 0
  local refuse = f.world.envRefuse or M.refuser(f)
  local stuck = 0
  for _, site in ipairs(f.config.sites or {}) do
    local name = site.name or (site.x .. ":" .. site.z)
    local key = "queen:" .. name
    local had = false
    for _, n in ipairs(f.notices.list) do if n.key == key then had = true end end
    -- mc/run records each housing's queen slot as it visits (ctx.state.
    -- seenQueen): judge from that, no extra flight. Before, round 1 ended with
    -- a tour of every housing that read the queen slot and harvested nothing
    -- (Kenny 2026-12-02: a finished alveary visited, left full, emptied a
    -- round later). Without the record (tests, older callers): fly and look.
    local seen = f.ctx and f.ctx.state and f.ctx.state.seenQueen
    local look
    if seen then
      if seen[name] ~= nil then look = seen[name] or false end
    elseif (all or had) and f.nav.gotoXZ(site.x, site.z) then
      look = f.world.ic.getStackInSlot(f.sides.down, 1) or false
    end
    if look ~= nil then
      local sp, role = C.beeOf(look or nil)
      local why = role == "queen" and refuse(sp, site, look or nil)
      if why then
        stuck = stuck + 1
        if N.add(f.notices, C.stuckQueenNotice(name, nil, sp, why), now) then
          f.out.say("[envcheck] apiary %s: %s queen %s (notice raised)", name, sp, why)
        end
      elseif had then
        N.remove(f.notices, key)
        f.out.say("[envcheck] apiary %s: stuck queen gone", name)
      end
    end
  end
  return stuck
end

function M.startup(f)
  f.world.envRefuse = M.refuser(f)
  -- no census yet (the storage scan comes after): block on the environment
  -- alone, so round 1 doesn't send apiaries after what can't be bred
  M.check(f, nil)
end

function M.roundEnd(f, round)
  local cmds = require("mc.user_cmds").takeFor(f.cmds, "envcheck")
  for _, c in ipairs(cmds) do
    if c == "scan_input" then M.scanInput(f) end
  end
  M.checkQueens(f, not f.envQueensSwept) -- f is per run (a module flag would outlive it)
  f.envQueensSwept = true
  local RW = require("mc.world.robot_world")
  local cen = RW.refreshCensus(f.ctx)
  local res = M.check(f, cen)
  local st = readState()
  M.deliver(f, res, st, cen)
  writeState(st)
  updateNotices(f, res, st)
end

M._readState, M._writeState = readState, writeState
return M

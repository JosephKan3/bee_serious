--[[
  robot_world_pb_test.lua -- the PERFECT-BEE loop (core/nodes/pb.lua) on
  robot_world with the storage cache on, the REAL legacy genetics
  (bee_trait_config, bee_breeding, manager readIndividual/purityOf/census)
  and faked hardware. Starts from the `dbank` shape saved in-game: every
  donor banked with exactly ONE pure princess each.

  Run from the repo root: lua mc/world/robot_world_pb_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path

-- ------------------------------------------------------------ fake pen
local CHEST = { x = 0, z = 3 }
local CHEST2 = { x = 1, z = 3 }   -- the BANK CHEST (only when bankTest is on)
local bankTest = false
local TRASH = { x = 4, z = 3 }
local trash = { voided = 0 }
local PROD = { x = 3, z = 3 }      -- the product dump (only when config.productPositions is set)
local prod = { inv = {}, size = 0 }
local SITE = { name = "site1", x = 2, z = 2, mode = "traitmax" }
local chest, cargo, apiary = {}, {}, {}
local chest2 = {}
local navAt = { x = 0, z = 0 }
local selected = 1
local swaps = {}

local function here()
  if navAt.x == CHEST.x and navAt.z == CHEST.z then return chest, 125 end
  if bankTest and navAt.x == CHEST2.x and navAt.z == CHEST2.z then return chest2, 125 end
  if navAt.x == SITE.x and navAt.z == SITE.z then return apiary, 12 end
  if navAt.x == TRASH.x and navAt.z == TRASH.z then return trash.inv or {}, trash.size or 1 end
  if navAt.x == PROD.x and navAt.z == PROD.z then return prod.inv, prod.size end
  return {}, 0
end
local function copy(t) if not t then return nil end local c = {} for k, v in pairs(t) do c[k] = v end return c end

local ic = {
  getStackInInternalSlot = function(s) return copy(cargo[s]) end,
  getStackInSlot = function(_, s) local inv = here(); return copy(inv[s]) end,
  getInventorySize = function() local _, n = here(); return n end,
  dropIntoSlot = function(_, s)
    if navAt.x == TRASH.x and navAt.z == TRASH.z then -- a trash can voids
      if not cargo[selected] then return false end
      trash.voided = trash.voided + cargo[selected].size
      cargo[selected] = nil
      return true
    end
    local inv = here()
    if not cargo[selected] then return false end
    if inv[s] then
      -- identical stacks merge (same genome as OC shows it + same hidden NBT)
      local SCm = require("mc.world.storage_cache")
      local a, b = inv[s], cargo[selected]
      if a.hidden ~= b.hidden or SCm.signature(a) ~= SCm.signature(b) then return false end
      local k = math.min(b.size, (a.maxSize or 64) - a.size)
      if k <= 0 then return false end
      a.size, b.size = a.size + k, b.size - k
      if b.size == 0 then cargo[selected] = nil end
      return true
    end
    inv[s], cargo[selected] = cargo[selected], nil
    return true
  end,
  suckFromSlot = function(_, s, n)
    local inv = here(); local st = inv[s]
    if not st or cargo[selected] then return false end
    local take = math.min(n or st.size, st.size)
    local got = copy(st); got.size = take
    cargo[selected] = got
    st.size = st.size - take
    if st.size == 0 then inv[s] = nil end
    return true
  end,
}
local robotLib = {
  inventorySize = function() return 16 end,
  select = function(s) if s then selected = s end return selected end,
  -- OC semantics: into an empty slot -> move; same item + identical hidden
  -- NBT -> merge (up to maxSize); a DIFFERENT item -> the two stacks SWAP
  -- (and transferTo still returns true)
  transferTo = function(to, n)
    local st = cargo[selected]
    if not st then return false end
    n = n or st.size
    local dst = cargo[to]
    if not dst then
      local part = copy(st); part.size = n
      cargo[to] = part
      st.size = st.size - n
      if st.size == 0 then cargo[selected] = nil end
      return true
    end
    local same = dst.name == st.name and dst.hidden == st.hidden and dst.label == st.label
    if same then
      local k = math.min(n, (dst.maxSize or 64) - dst.size)
      if k <= 0 then return false end
      dst.size = dst.size + k
      st.size = st.size - k
      if st.size == 0 then cargo[selected] = nil end
      return true
    end
    cargo[to], cargo[selected] = st, dst
    swaps = swaps or {}
    return true
  end,
}
package.loaded["sides"] = { down = 0, bottom = 0, up = 1 }
package.loaded["component"] = {
  inventory_controller = ic, robot = robotLib,
  isAvailable = function(n) return n == "robot" end,
}

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
require("core.nodes.init_scan")
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")
require("core.nodes.pb")
local RW = require("mc.world.robot_world")
local L = require("bee_keeper_manager")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- a real-shaped analyzed bee: only fertility (good >= 4) and lifespan
-- (good <= 10) are coverable in this plan; everything else stays bad
local function genes(sp, fert, life)
  return { species = { name = sp }, fertility = fert, lifespan = life, flowering = 5,
           flowerProvider = "flowersVanilla", temperatureTolerance = "NONE", humidityTolerance = "NONE",
           nocturnal = false, tolerantFlyer = false, caveDwelling = false, speed = 1, effect = "none",
           territory = 9 }
end
local function bee(role, sp1, sp2, n, a, b)
  return {
    name = role == "princess" and "Forestry:beePrincessGE" or "Forestry:beeDroneGE",
    label = sp1 .. (role == "princess" and " Princess" or " Drone"), size = n or 1, maxSize = 64,
    individual = { isAnalyzed = true, active = genes(sp1, a[1], a[2]), inactive = genes(sp2, b[1], b[2]) },
  }
end
local GOOD, BAD = { 4, 10 }, { 2, 40 }

local function resetPen()
  for k in pairs(chest) do chest[k] = nil end
  for k in pairs(cargo) do cargo[k] = nil end
  for k in pairs(apiary) do apiary[k] = nil end
  swaps = {}
  cargo[1] = { name = "Forestry:honeydew", size = 64 }
  cargo[16] = { name = "Forestry:beeCombs", label = "Honey Comb", size = 40, maxSize = 64 } -- non-bee cargo
  -- dbank: each donor exactly one pure princess (= reserve)
  chest[1] = bee("princess", "Majestic", "Majestic", 1, { 2, 10 }, { 2, 10 })       -- lifespan good
  chest[2] = bee("drone", "Majestic", "Majestic", 6, { 2, 10 }, { 2, 10 })
  chest[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, { 4, 40 })      -- fertility good
  chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 4, 40 }, { 4, 40 })
  chest[5] = bee("drone", "Common", "Common", 65, BAD, BAD)
  chest[6] = bee("princess", "Common", "Noble", 1, BAD, BAD)                      -- hybrid: spendable
end

local legacy = setmetatable({
  storagePositions = function() return bankTest and { CHEST, CHEST2 } or { CHEST } end,
  isBankStore = function(_, i) return bankTest and i == 2 end,
  harvestSite = function() return 0 end,
  analyzeWorkingSlots = function() return 0 end,
  restockHoney = function() return true end,
  apiaryLoadGuard = function()
    if apiary[1] and apiary[2] then return "pair already loaded" end
    return nil
  end,
  readSideSlot = function(_, s)
    local st = apiary[s]
    return st and st.individual or nil
  end,
}, { __index = L })
local beekeeper = {
  swapQueen = function() swaps[#swaps + 1] = "Q:" .. tostring(cargo[selected] and cargo[selected].label)
    apiary[1], cargo[selected] = cargo[selected], apiary[1]; return true end,
  swapDrone = function() swaps[#swaps + 1] = "D:" .. tostring(cargo[selected] and cargo[selected].label)
    apiary[2], cargo[selected] = cargo[selected], apiary[2]; return true end,
}
local nav = {
  getPos = function() return { x = navAt.x, z = navAt.z } end,
  gotoXZ = function(x, z) navAt = { x = x, z = z }; return true end,
  needCharge = function() return false end,
}

-- perfectBankDrones = 8 keeps the older scenarios' small stacks meaningful;
-- the user's real policy (64, the default) has its own checks at the end
local config = { honeySlot = 1, stage = "full", genebank = { minPrincesses = 1, minDrones = 8, perfectBankDrones = 8 },
                 workingSlots = {}, sites = { SITE } }
for s = 1, 16 do config.workingSlots[#config.workingSlots + 1] = s end

local PLAN = {
  donorSet = { Majestic = true, Cultivated = true },
  uncoverable = { "flowering", "flowerProvider", "temperatureTolerance", "humidityTolerance",
                  "nocturnal", "tolerantFlyer", "caveDwelling" },
}

local function newRun()
  local world = RW.new({
    legacy = legacy, nav = nav, config = config, ic = ic, robotLib = robotLib, beekeeper = beekeeper,
    sides = { down = 0 }, traitCfg = require("bee_trait_config"), breeding = require("bee_breeding"),
    storageCache = true,
  })
  local ctx = Context.new(world, { config = {} })
  world.initializeInventory(ctx)
  world.scanAllStorage(ctx)
  ctx.state.traitmaxPlan = PLAN
  ctx.state.currentSite = SITE
  return world, ctx
end

local function descendFromVisit3(ctx)
  local trace, name, n = {}, "Visit3", 0
  while name and n < 30 do
    local r = Engine.step(ctx, name)
    trace[#trace + 1] = r.node .. ": " .. tostring(r.status)
    n = n + 1
    if r.node == "Enq3" then break end
    name = r.next
  end
  return trace
end

-- ------------------------------------------- 1. dbank: grow a donor first
resetPen()
local world, ctx = newRun()
local trace = descendFromVisit3(ctx)
for _, t in ipairs(trace) do print("   " .. t) end
check("coverable traits = active minus uncoverable (fertility, lifespan)",
  #ctx.state.pb.traits == 2, table.concat(ctx.state.pb.traits, ","))
check("Majestic has 6 drones (<= reserve 8) -> the loop GROWS it first",
  ctx.state.pbGrowSpecies == "Majestic", tostring(ctx.state.pbGrowSpecies))
check("grow loaded the pure Majestic pair (queen comes back pure)",
  #swaps == 2 and swaps[1] == "D:Majestic Drone" and swaps[2] == "Q:Majestic Princess", table.concat(swaps, ","))

-- a donor with fertility 1 can't grow its drone count (grow spends one drone,
-- returns one): it is not grown (in-game: Rocky stuck 25 cycles at 16 drones)
resetPen()
chest[1] = bee("princess", "Majestic", "Majestic", 1, { 1, 10 }, { 1, 10 })
chest[2] = bee("drone", "Majestic", "Majestic", 6, { 1, 10 }, { 1, 10 })
world, ctx = newRun()
world.computePerfectTraits(ctx)
check("fertility-1 donor (Majestic) is NOT grown", ctx.state.pbGrowSpecies ~= "Majestic",
  tostring(ctx.state.pbGrowSpecies))

-- ------------------------- 2. donors have surplus: combine, reserve intact
resetPen()
chest[2].size = 12
world, ctx = newRun()
trace = descendFromVisit3(ctx)
for _, t in ipairs(trace) do print("   " .. t) end
local job = ctx.state.currentJob or {}
check("no donor needs growing -> quality job", job.type == "quality", tostring(job.type))
check("RESERVE: the princess is the hybrid, never a donor's only pure princess",
  job.princess and job.princess.species == "Common" and not job.princess.pure,
  job.princess and (job.princess.species .. tostring(job.princess.pure)) or "nil")
check("the drone carries good alleles (Majestic or Cultivated, not the bad Common)",
  job.drone and (job.drone.species == "Majestic" or job.drone.species == "Cultivated"),
  job.drone and job.drone.species or "nil")
check("loaded: hybrid princess as queen + exactly one drone",
  #swaps == 2 and swaps[2] == "Q:Common Princess" and swaps[1]:sub(1, 2) == "D:" and apiary[2] and apiary[2].size == 1, table.concat(swaps, ","))
check("both donors' pure princesses still in the chest", chest[1] ~= nil and chest[3] ~= nil)

-- -------------------------------------------- 3. perfect bee banked
resetPen()
chest[7] = bee("princess", "Noble", "Noble", 1, GOOD, GOOD)             -- a homozygous LINE pair
chest[8] = bee("drone", "Noble", "Noble", 8, GOOD, GOOD)
world, ctx = newRun()
check("1 line princess + 8 identical line drones -> perfectBeeBanked", world.perfectBeeBanked(ctx) == true)
chest[8].size = 7
world, ctx = newRun()
check("only 7 perfect drones -> not yet", world.perfectBeeBanked(ctx) == false)


-- ================================================================ S2
require("core.nodes.s2")
local function descendFrom(ctx, start)
  local trace, name, n = {}, start, 0
  while name and n < 30 do
    local r = Engine.step(ctx, name)
    trace[#trace + 1] = r.node .. ": " .. tostring(r.status)
    n = n + 1
    if r.node == "Enq2" then break end
    name = r.next
  end
  return trace
end

-- the `perfect` shape: a perfect (but species-hybrid) princess + perfect
-- drones; every donor still has exactly its one reserve pure princess
local function perfectPen()
  resetPen()
  chest[2].size = 12                                                     -- Majestic drones, surplus
  chest[7] = bee("princess", "Noble", "Noble", 1, GOOD, GOOD)            -- the LINE princess (perfect, homozygous)
  chest[8] = bee("drone", "Noble", "Noble", 12, GOOD, GOOD)              -- line drones (identical: one stack)
  chest[9] = bee("drone", "Cultivated", "Common", 3, GOOD, BAD)          -- Cultivated carrier drone
end

perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 }) -- no good lifespan in the pure bank: imprint
world, ctx = newRun()
check("S2 entry: T11 sees the perfect bee banked", world.perfectBeeBanked(ctx) == true)
trace = descendFrom(ctx, "Reach")
for _, t in ipairs(trace) do print("   " .. t) end
check("Reach: spread targets = the banked species only (Common has no pure princess here)",
  ctx.state.reachable and ctx.state.reachable.Majestic and ctx.state.reachable.Cultivated
  and not ctx.state.reachable.Common, "")
check("Sel2: first unperfected species by name (Cultivated)", ctx.state.currentSpreadTarget == "Cultivated",
  tostring(ctx.state.currentSpreadTarget))
job = ctx.state.currentJob or {}
check("an imprint job was built and loaded", job.type == "imprint" and #swaps == 2, tostring(job.type))
-- (2026-11-30: the imprint stage is the X TRAITMAX BREED for every species)
check("BANK RULE: the target's own bank princess is NEVER bred; a spare one takes the traitmax breed",
  job.princess and job.princess.slot ~= 3 and tostring(job.kind):find("traitmax breed") ~= nil,
  job.princess and (job.princess.species .. tostring(job.princess.pure) .. " s" .. job.princess.slot
    .. " " .. tostring(job.kind)) or "nil")
check("...a princess without Cultivated is SEEDED with a Cultivated-carrying drone",
  job.drone and job.drone.slot == 9, job.drone and (tostring(job.drone.species) .. " s" .. tostring(job.drone.slot)) or "nil")
check("RESERVE: no species' bank princess is used",
  not (job.princess and job.princess.pure))

-- once a spendable Cultivated-carrier princess exists, she is preferred
-- over the (higher-fitness) non-carrier and no seeding happens
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 }) -- no good lifespan in the pure bank: imprint
chest[10] = bee("princess", "Cultivated", "Common", 1, GOOD, BAD)       -- V:Cultivated carrier
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
trace = descendFrom(ctx, "Sel2")
for _, t in ipairs(trace) do print("   " .. t) end
job = ctx.state.currentJob or {}
check("a Cultivated CARRIER princess is chosen (never the bank princess)",
  job.princess and job.princess.slot == 10, job.princess and tostring(job.princess.slot) or "nil")
check("...and, carrying Cultivated, she takes the best TRAIT drone (the perfect Noble line), no seed",
  job.drone and job.drone.species == "Noble" and not tostring(job.kind):find("RESCUE"),
  job.drone and (tostring(job.drone.species) .. " " .. tostring(job.kind)) or "nil")

-- RESCUE RESERVE (2026-11-30, tools/traitmax_sim.lua): no drone carries
-- Cultivated any more and the spare princess has none -> a pure Cultivated
-- drone (bank 9 > floor minD-2 = 6) seeds her; at the floor -> blocked
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 })
chest[9] = nil                                                           -- no Cultivated carrier drone
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
ctx.state.currentSpreadTarget = "Cultivated"
world.computeWorkingTrait(ctx)
job = ctx.state.currentJob or {}
check("RESCUE: no Cultivated carrier left -> a pure Cultivated drone seeds the spare princess",
  job.type == "imprint" and job.drone and job.drone.slot == 4 and tostring(job.kind):find("RESCUE") ~= nil
  and job.princess and job.princess.slot ~= 3, tostring(job.kind) .. " " .. tostring(job.need))
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 })
chest[9] = nil
chest[4].size = 6                                                        -- at the rescue floor
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
ctx.state.currentSpreadTarget = "Cultivated"
world.computeWorkingTrait(ctx)
job = ctx.state.currentJob or {}
check("RESCUE dipped the bank below 1/16 -> the BANK CROSS regrows it first (pure x pure), no rescue",
  job.type == "imprint" and job.kind == "build" and job.princess and job.princess.slot == 3
  and job.drone and job.drone.slot == 4, tostring(job.type) .. " " .. tostring(job.kind))

-- the perfect bank is a reserve: with ONE perfect princess, S2 must not
-- queen her (T11 would flip back to the perfect-bee loop)
perfectPen()
chest[10] = bee("princess", "Noble", "Common", 1, BAD, BAD)              -- a plain spendable hybrid
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
trace = descendFrom(ctx, "Sel2")
job = ctx.state.currentJob or {}
check("perfect bank reserve: the only perfect princess is NOT used; another princess is",
  job.princess and job.princess.slot ~= 7, job.princess and tostring(job.princess.slot) or "nil")
check("...and the perfect bee is still banked afterwards", world.perfectBeeBanked(ctx) == true)

-- PB once the perfect bank is met: its only perfect princess is not re-queened
resetPen()
chest[2].size = 12
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, { 4, 40 })
chest[7] = bee("princess", "Noble", "Noble", 1, GOOD, GOOD)             -- the only LINE princess
chest[8] = bee("drone", "Noble", "Noble", 12, GOOD, GOOD)
world, ctx = newRun()
check("(setup) perfect bank met", world.perfectBeeBanked(ctx) == true)
local trace3 = descendFromVisit3(ctx)
job = ctx.state.currentJob or {}
check("PB with the bank met: the only perfect princess stays out of the apiary",
  job.princess == nil or job.princess.slot ~= 7, job.princess and tostring(job.princess.slot) or "nil")
check("...so T11 still sees the perfect bee banked", world.perfectBeeBanked(ctx) == true)

-- q1 sees bees harvested by Visit2 (Sel2's pool predates the harvest)
perfectPen()
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
world.selectNextTargetSpecies(ctx)
local before = #ctx.state.combinePool
cargo[12] = bee("princess", "Cultivated", "Common", 1, GOOD, BAD) -- "harvested" offspring
world.computeWorkingTrait(ctx)
check("q1 rebuilds the pool after the harvest (the fresh princess is a candidate)",
  #ctx.state.combinePool == before + 1, before .. " -> " .. #ctx.state.combinePool)
local seen = false
for _, g in ipairs(ctx.state.combinePool) do if g._princess and g._rec.slot == 12 then seen = true end end
check("...and she is a q2 candidate", seen)

-- pool dedupe: identical drone stacks enter the usable pool once
perfectPen()
cargo[13] = bee("drone", "Diligent", "Diligent", 9, GOOD, GOOD)
cargo[14] = bee("drone", "Diligent", "Diligent", 9, GOOD, GOOD)       -- same genome, other stack (18 > minD: spendable)
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
world.selectNextTargetSpecies(ctx)
local dup = 0
for _, g in ipairs(ctx.state.combinePool) do
  if g._rec.where == "cargo" and (g._rec.slot == 13 or g._rec.slot == 14) then dup = dup + 1 end
end
check("spread pool: two identical drone stacks enter it once (memory)", dup == 1, "entries " .. dup)

-- SEED still happens when the target has no breedable princess of its own
-- (its pure princess queened elsewhere) and no carrier princess
perfectPen()
chest[3] = nil                                                           -- Cultivated princess "in an apiary"
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
ctx.state.reachable = { Cultivated = true }
trace = descendFrom(ctx, "Sel2")
job = ctx.state.currentJob or {}
check("no Cultivated princess anywhere -> SEED: best princess x the most-Cultivated drone",
  ctx.state.imprintSeedX == true and job.drone and job.drone.slot == 4,
  string.format("seed=%s drone=%s", tostring(ctx.state.imprintSeedX), job.drone and tostring(job.drone.slot) or "nil"))

-- UPGRADE: a perfect pure drone alone is not "done" -- q1 breeds the
-- plain pure bank princess with it (pure x pure: she comes back pure)
perfectPen()
chest[11] = bee("drone", "Cultivated", "Cultivated", 1, GOOD, GOOD)      -- perfect Cultivated-pure drone
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
ctx.state.reachable = { Cultivated = true }
world.selectNextTargetSpecies(ctx)
local umsg = world.computeWorkingTrait(ctx)
local uj = ctx.state.currentJob or {}
check("upgrade: Cultivated bank princess x the perfect Cultivated drone",
  uj.kind == "upgrade" and uj.princess and uj.princess.slot == 3 and uj.drone and uj.drone.slot == 11
  and ctx.state.workingTrait == nil, umsg)

-- upgrade continues with the best pure drone once the perfect one is spent
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, { 4, 40 })  -- fertility homozygous good, lifespan half
chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 2, 10 }, { 4, 40 }) -- carries good lifespan + fertility
world, ctx = newRun()
local up2 = world._upgradePair(ctx, "Cultivated")
check("upgrade: no perfect drone left -> the best pure drone (all good alleles covered)",
  up2 and up2.princess.slot == 3 and up2.drone.slot == 4)
chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 2, 40 }, { 2, 40 }) -- nothing good
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 }) -- no good lifespan anywhere
world, ctx = newRun()
check("upgrade: a good allele missing from every pure bee -> no upgrade (imprint's job)",
  world._upgradePair(ctx, "Cultivated") == nil)
-- UPGRADE GAIN (Timmy, 2026-12-01): a big stack GG on fertility only and
-- ONE drone carrying the good lifespan the princess lacks -> that drone
chest[4] = bee("drone", "Cultivated", "Cultivated", 30, { 4, 40 }, { 4, 40 })   -- the stack: copies her
chest[12] = bee("drone", "Cultivated", "Cultivated", 1, { 2, 10 }, { 2, 40 })   -- good lifespan, het
world, ctx = newRun()
local up3 = world._upgradePair(ctx, "Cultivated")
check("UPGRADE GAIN: the drone bringing the princess's missing allele, not the bigger good stack",
  up3 and up3.drone.slot == 12, up3 and tostring(up3.drone.slot) or "nil")
chest[12] = nil

-- Sel2 prefers a target that can be upgraded right now
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 }) -- no good lifespan in the pure bank: imprint
chest[11] = bee("drone", "Majestic", "Majestic", 2, GOOD, GOOD)         -- perfect Majestic drone
world, ctx = newRun()
ctx.state.reachable = { Cultivated = true, Majestic = true }
world.selectNextTargetSpecies(ctx)
check("Sel2: an upgradable target (Majestic) comes before Cultivated", ctx.state.currentSpreadTarget == "Majestic",
  tostring(ctx.state.currentSpreadTarget))

-- DONE = a 1/16 TRAITMAX bank (user, 11-29): a traitmax princess alone is not done
perfectPen()
chest[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, GOOD)    -- traitmax Cultivated princess
chest[4] = bee("drone", "Cultivated", "Cultivated", 2, GOOD, GOOD)       -- only 2 traitmax drones (< minD 8)
chest[12] = bee("drone", "Cultivated", "Cultivated", 9, { 4, 40 }, { 4, 40 }) -- plain pure drones
world, ctx = newRun()
check("traitmax princess + 2 traitmax drones: NOT done (needs minD traitmax drones)",
  world._spreadStatus(ctx, "Cultivated") == "upgrade", tostring(world._spreadStatus(ctx, "Cultivated")))
local tp = world._upgradePair(ctx, "Cultivated")
check("...the traitmax princess takes a traitmax drone (not the plain stack)",
  tp and tp.princess.slot == 3 and tp.drone.slot == 4)
chest[4].size = 4
chest[13] = bee("drone", "Cultivated", "Cultivated", 4, GOOD, GOOD)
chest[13].individual.active.flowering, chest[13].individual.inactive.flowering = 10, 10 -- other genome
world, ctx = newRun()
check("8 traitmax drones in TWO genomes (4 + 4, no single stack) -> not done yet",
  world._spreadStatus(ctx, "Cultivated") ~= "done", tostring(world._spreadStatus(ctx, "Cultivated")))
chest[13] = nil
chest[4].size = 8                                                        -- 8 identical traitmax drones = minD
world, ctx = newRun()
world.getAllReachableSpecies(ctx)
world.selectNextTargetSpecies(ctx)
check("Cultivated already perfected -> Sel2 moves on to Majestic",
  ctx.state.currentSpreadTarget == "Majestic" and ctx.state.spreadBanked.Cultivated == true,
  tostring(ctx.state.currentSpreadTarget))
ctx.state.reachable = { Cultivated = true }
world.selectNextTargetSpecies(ctx)
check("every target perfected -> spread complete", ctx.state.currentSpreadTarget == nil)

-- a target with only its princess (no X drone anywhere) is skipped while
-- another target has drones; it stays the fallback when nothing else is left
perfectPen()
chest[20] = bee("princess", "Industrious", "Industrious", 1, BAD, BAD)  -- 1P/0D
world, ctx = newRun()
ctx.state.reachable = { Industrious = true, Majestic = true }
local smsg = world.selectNextTargetSpecies(ctx)
check("Sel2: a REBANK target with no recipe (Industrious) is blocked and goes after Majestic",
  ctx.state.currentSpreadTarget == "Majestic" and smsg:find("Industrious=rebank") ~= nil
  and smsg:find("no mutation recipe") ~= nil, smsg)
ctx.state.reachable = { Industrious = true }
world.selectNextTargetSpecies(ctx)
check("...and falls back to it when it is the only target left", ctx.state.currentSpreadTarget == "Industrious")

-- BUILD before spreading: a species below its 1/16 pure bank is built up
-- first (bank princess x best pure drone) -- before any imprint / upgrade
perfectPen()
chest[2].size = 3                                                        -- Majestic 1P / 3D (< minD 8)
chest[11] = bee("drone", "Cultivated", "Cultivated", 1, GOOD, GOOD)      -- Cultivated upgradable
world, ctx = newRun()
ctx.state.reachable = { Cultivated = true, Majestic = true }
local bmsg = world.selectNextTargetSpecies(ctx)
check("Sel2: BUILD (Majestic, 3 pure drones) comes before an upgrade (Cultivated)",
  ctx.state.currentSpreadTarget == "Majestic" and bmsg:find("Majestic=build") ~= nil, bmsg)
world.computeWorkingTrait(ctx)
local bj = ctx.state.currentJob or {}
check("build job: Majestic bank princess x a pure Majestic drone (pure x pure, counted as pending)",
  bj.type == "imprint" and bj.kind == "build" and bj.upgrade == "Majestic" and bj.princess.slot == 1
  and bj.drone.slot == 2, tostring(bj.kind))

-- FERTILITY-1 species (Rocky): a pure x pure cross can't grow it, so it
-- takes the X TRAITMAX BREED (species is one more trait) with a spare princess
local function rockyPen()
  perfectPen()
  chest[30] = bee("princess", "Rocky", "Rocky", 1, { 1, 40 }, { 1, 40 })
  chest[31] = bee("drone", "Rocky", "Rocky", 3, { 1, 40 }, { 1, 40 })
end
rockyPen()
world, ctx = newRun()
ctx.state.reachable = { Rocky = true }
local rkmsg = world.selectNextTargetSpecies(ctx)
local rkw = world.computeWorkingTrait(ctx)
local rk = ctx.state.currentJob or {}
check("fertility-1 Rocky: traitmax breed with a SPARE princess (the bank princess stays)",
  rk.type == "imprint" and tostring(rk.kind):find("traitmax breed") ~= nil and rk.princess.slot ~= 30
  and rk.drone ~= nil and rk.drone.species == "Rocky", rkmsg .. " | " .. tostring(rkw))
print("  rocky job: " .. tostring(rk.princess and rk.princess.species) .. "/" .. tostring(rk.princess and rk.princess.slot) .. " x " .. tostring(rk.drone and rk.drone.species) .. (rk.drone and rk.drone.pure and " pure" or ""))
check("fertility-1 Rocky: its carriers are kept as working material",
  ctx.state.fert1Working and ctx.state.fert1Working.Rocky == true)
rockyPen()
chest[33] = bee("princess", "Rocky", "Common", 1, GOOD, BAD)             -- a Rocky CARRIER princess
world, ctx = newRun()
ctx.state.reachable = { Rocky = true }
world.selectNextTargetSpecies(ctx)
world.computeWorkingTrait(ctx)
rk = ctx.state.currentJob or {}
check("...a Rocky carrier princess is preferred over trait-richer spares (species first)",
  rk.princess and rk.princess.slot == 33, tostring(rk.princess and rk.princess.slot))
rockyPen()
chest[32] = bee("princess", "Rocky", "Rocky", 1, GOOD, GOOD)             -- a FERTILE pure Rocky princess
world, ctx = newRun()
ctx.state.reachable = { Rocky = true }
world.selectNextTargetSpecies(ctx)
world.computeWorkingTrait(ctx)
rk = ctx.state.currentJob or {}
check("...a fertile pure Rocky princess -> plain bank cross with HER (the bank can grow now)",
  rk.type == "imprint" and rk.upgrade == "Rocky" and rk.princess.slot == 32, tostring(rk.kind))

-- THE WIKI METHOD (config.traitmaxMethod = "wiki", user 2026-12-01)
local function wikiJob(extra)
  perfectPen()
  chest[3] = bee("princess", "Cultivated", "Cultivated", 1, { 4, 40 }, { 4, 40 }) -- imprint
  if extra then extra() end
  config.traitmaxMethod = "wiki"
  world, ctx = newRun()
  world.getAllReachableSpecies(ctx)
  world.selectNextTargetSpecies(ctx)
  local msg = world.computeWorkingTrait(ctx)
  config.traitmaxMethod = nil
  return ctx.state.currentJob or {}, msg
end
local wj, wm = wikiJob(function() chest[11] = bee("princess", "Noble", "Noble", 1, GOOD, GOOD) end)
check("wiki: a spare STARTER princess (perfect, no X) x the X-carrier drone missing the fewest",
  tostring(wj.kind):find("wiki 3") ~= nil and wj.princess.species == "Noble" and wj.drone and wj.drone.slot == 9, wm)
wj, wm = wikiJob(function() chest[10] = bee("princess", "Cultivated", "Common", 1, GOOD, BAD) end)
check("wiki: no starter -> the X-carrier princess x a STARTER drone (giga line drone)",
  tostring(wj.kind):find("wiki 4") ~= nil and wj.princess.slot == 10 and wj.drone and wj.drone.slot == 8, wm)
wj, wm = wikiJob()
check("wiki: no starter, no carrier princess -> RECYCLE a spare princess with a starter drone",
  tostring(wj.kind):find("wiki 5") ~= nil and wj.princess.slot == 6 and wj.drone and wj.drone.slot == 8, wm)
wj, wm = wikiJob(function()
  chest[11] = bee("princess", "Noble", "Noble", 1, GOOD, GOOD)
  chest[12] = bee("princess", "Cultivated", "Noble", 1, GOOD, GOOD)     -- X het, the rest perfect
  chest[13] = bee("drone", "Cultivated", "Noble", 1, GOOD, GOOD)
end)
check("wiki: a princess perfect but for species (X het) goes first: HET x HET",
  tostring(wj.kind):find("wiki 2") ~= nil and wj.princess.slot == 12 and wj.drone and wj.drone.slot == 13, wm)

wj, wm = wikiJob(function() chest[11] = bee("princess", "Majestic", "Majestic", 1, GOOD, GOOD) end)
check("wiki: a traitmaxed princess that is NOT the giga line genome is no starter (recycled instead)",
  tostring(wj.kind):find("wiki 3") == nil and wj.princess and wj.princess.species ~= "Noble", wm)
wj, wm = wikiJob(function() chest[8].size = 8 end)                   -- line drones = the 8 reserve: none spendable
check("wiki: no spendable giga line drone -> GROW the line (bank princess x line drone), reserve kept",
  tostring(wj.kind):find("grow the giga line") ~= nil and wj.princess.slot == 7 and wj.drone and wj.drone.slot == 8, wm)
do -- the wiki method runs in parallel: a claimed traitmax target stays pickable
  perfectPen()
  config.traitmaxMethod = "wiki"
  world, ctx = newRun()
  local RW = require("mc.world.robot_world")
  local realStatus, realJob, realBfs = RW._spreadStatus, RW._spreadJob, RW.bfsClimbTarget
  RW.bfsClimbTarget = function() return nil end
  RW._spreadStatus = function(_, sp) return sp == "Majestic" and "imprint" or "done", {} end
  RW._spreadJob = function() return { type = "imprint" }, "imprint" end
  ctx.state.currentSite = { name = "site1", x = 2, z = 2 }
  ctx.state.reachable = { Majestic = true, Cultivated = true }
  ctx.state.siteJobs = { site2 = { type = "imprint", species = "Majestic" } }
  local msg = world.selectNextTargetSpecies(ctx)
  check("wiki: a traitmax target in another apiary is SHARED, not idle",
    ctx.state.currentSpreadTarget == "Majestic" and not ctx.state.spreadIdle
    and tostring(msg):find("wiki, shared") ~= nil, tostring(msg))
  config.traitmaxMethod = nil
  msg = world.selectNextTargetSpecies(ctx)
  check("...without the wiki switch it stays one apiary per species (idle)", ctx.state.spreadIdle == true, tostring(msg))
  RW._spreadStatus, RW._spreadJob, RW.bfsClimbTarget = realStatus, realJob, realBfs
end

-- BFS CLIMB: nothing left to spread onto -> one layer out to a new species,
-- bred like a rebank (spare princess -> parent -> mutate)
perfectPen()
config.mutationGraph = { byResult = {
  Blue = { { princess = "Noble", drone = "Majestic", chance = 10, conditions = {} } },
  Deep = { { princess = "Blue", drone = "Noble", chance = 40, conditions = {} } },
} }
world, ctx = newRun()
ctx.state.reachable = {}
local bmsg = world.selectNextTargetSpecies(ctx)
local bw = world.computeWorkingTrait(ctx)
local bj = ctx.state.currentJob or {}
print("   " .. bmsg .. " | " .. tostring(bw))
check("BFS climb: the frontier species (Blue, not the 2-layer Deep) is picked when nothing is left",
  ctx.state.currentSpreadTarget == "Blue" and bmsg:find("BFS climb %-> Blue") ~= nil, bmsg)
check("BFS climb: Blue is bred like a rebank, never with a bank princess",
  bj.type == "imprint" and tostring(bj.kind):find("rebank") ~= nil and not (bj.princess and bj.princess.pure),
  tostring(bj.kind) .. " " .. tostring(bj.need))

-- FIXED CLIMB LIST (Watson, config.climbList = "plains"): only listed species,
-- by their listed recipe; a foundation recipe only at the dislocator's apiary
perfectPen()
config.mutationGraph = { byResult = {
  Blue = { { princess = "Noble", drone = "Majestic", chance = 40, conditions = {} } },
  Green = { { princess = "Majestic", drone = "Noble", chance = 5, conditions = {} },
            { princess = "Noble", drone = "Majestic", chance = 9, conditions = { "Requires Clay as a foundation." } } },
} }
config.climbListData = { steps = {
  { result = "Green", princess = "Noble", drone = "Majestic", chance = 9,
    conditions = { "Requires Clay as a foundation." } } } }
local DC = require("foundation.dislocator_core")
local ensured = {}
local function withFoundation(w, site)
  w.foundation = { cfg = { blocks = { clay = { label = "Clay", name = "minecraft:clay" } } }, core = DC,
                   site = site, ensure = function(key) ensured[#ensured + 1] = key; return true, "swapped" end }
end
config.confirmCondition = function() return false end -- mc/run's unattended "defer"
world, ctx = newRun()
ctx.state.reachable = {}
local cmsg = world.selectNextTargetSpecies(ctx)
check("climb list, no dislocator: Green's listed recipe needs Clay -> deferred; Blue (not listed) never climbed",
  not tostring(cmsg):find("BFS climb %-> Blue") and not tostring(cmsg):find("BFS climb %-> Green"), cmsg)
world, ctx = newRun()
withFoundation(world, { x = SITE.x, z = SITE.z })
ctx.state.reachable = {}
cmsg = world.selectNextTargetSpecies(ctx)
check("climb list + dislocator at THIS apiary: Green is climbed (by the listed recipe)",
  ctx.state.currentSpreadTarget == "Green" and tostring(cmsg):find("BFS climb %-> Green") ~= nil, cmsg)
world, ctx = newRun()
withFoundation(world, { x = 9, z = 9 })
ctx.state.reachable = {}
cmsg = world.selectNextTargetSpecies(ctx)
check("climb list + dislocator at ANOTHER apiary: Green is not climbed here",
  not tostring(cmsg):find("BFS climb %-> Green"), cmsg)
world, ctx = newRun()
withFoundation(world, { x = SITE.x, z = SITE.z })
check("load: the listed Noble x Majestic cross for Green swaps Clay in first",
  world._ensureFoundation(ctx, SITE, "Noble", "Majestic", "Green") == nil and ensured[#ensured] == "clay",
  tostring(ensured[#ensured]))
local before = #ensured
check("load: a fix cross (Green x Green) or another apiary swaps nothing",
  world._ensureFoundation(ctx, SITE, "Green", "Green", "Green") == nil
  and world._ensureFoundation(ctx, { x = 9, z = 9 }, "Noble", "Majestic", "Green") == nil and #ensured == before)
world.foundation.ensure = function() return false, "no clay in any array cell" end
check("load: a failed swap blocks the load",
  tostring(world._ensureFoundation(ctx, SITE, "Noble", "Majestic", "Green")):find("foundation_swap_failed") ~= nil)
config.climbListData = nil
config.mutationGraph = nil
config.confirmCondition = nil

-- REBANK (pure princess, no pure drone): never breed the bank princess out
local function rebankPen(graphParents)
  perfectPen()
  chest[6] = nil                                                          -- no spare princess yet
  chest[20] = bee("princess", "Industrious", "Industrious", 1, BAD, BAD)  -- 1P / 0D
  config.mutationGraph = { byResult = { Industrious = {
    { princess = "Cultivated", drone = "Majestic", chance = 8, conditions = {} } } } }
end
local function rebankJob()
  world, ctx = newRun()
  ctx.state.reachable = { Industrious = true }
  world.selectNextTargetSpecies(ctx)
  local msg = world.computeWorkingTrait(ctx)
  return ctx.state.currentJob or {}, msg
end
rebankPen()
local rj, rmsg = rebankJob()
check("rebank: no spare princess -> blocked (the bank princess is never used)",
  rj.type == "blocked" and rmsg:find("spare princess") ~= nil, rmsg)
rebankPen()
chest[21] = bee("princess", "Common", "Noble", 1, BAD, BAD)              -- a spare hybrid princess
rj, rmsg = rebankJob()
check("rebank step 1: spare princess x pure Cultivated drone (seed the A parent princess)",
  rj.type == "imprint" and rj.princess.slot == 21 and rj.drone.species == "Cultivated" and rj.drone.pure, rmsg)
chest[21] = bee("princess", "Cultivated", "Noble", 1, BAD, BAD)          -- now a Cultivated carrier
rj, rmsg = rebankJob()
check("rebank step 2: the Cultivated carrier x pure Cultivated drone (make her a pure Cultivated)",
  rj.princess and rj.princess.slot == 21 and rj.drone.species == "Cultivated", rmsg)
chest[21] = bee("princess", "Cultivated", "Cultivated", 1, BAD, BAD)     -- a 2nd pure Cultivated (spare)
rj, rmsg = rebankJob()
check("rebank step 3: a pure Cultivated princess (one stays banked) x pure Majestic drone (A x B -> mutation)",
  rj.princess and rj.princess.species == "Cultivated" and rj.princess.pure and rj.drone.species == "Majestic" and rj.drone.pure, rmsg)
chest[2].size = 1                                                        -- Majestic down to 1 pure drone
rj, rmsg = rebankJob()
check("rebank: the B parent (Majestic) has 1 pure drone left -> REFILL it first (Majestic bank cross)",
  rj.type == "imprint" and rj.upgrade == "Majestic" and rj.princess.slot == 1 and rj.drone.slot == 2, rmsg)
chest[2].size = 12
chest[21] = bee("princess", "Industrious", "Cultivated", 1, BAD, BAD)    -- the mutation: a carrier
chest[22] = bee("drone", "Industrious", "Majestic", 2, BAD, BAD)
rj, rmsg = rebankJob()
check("rebank step 4: carrier princess x carrier drone (fix toward a pure Industrious drone)",
  rj.princess and rj.princess.slot == 21 and rj.drone and rj.drone.slot == 22, rmsg)
chest[22] = bee("drone", "Industrious", "Industrious", 1, BAD, BAD)      -- the first pure drone
rj, rmsg = rebankJob()
check("...the first pure Industrious drone -> BUILD: bank princess x that drone",
  rj.kind == "build" and rj.princess.slot == 20 and rj.drone.slot == 22, rmsg)
config.mutationGraph = nil

-- =========================================== the user's banking policy
config.genebank.perfectBankDrones = nil -- default: the 64-drone "giga bank"
perfectPen()                                                             -- 1 perfect princess + 12 perfect drones
world, ctx = newRun()
check("POLICY: 12 perfect drones is NOT the giga bank (needs ~1 stack = 64)", world.perfectBeeBanked(ctx) == false)
chest[8].size = 64
world, ctx = newRun()
check("POLICY: 1 line princess + 64 identical line drones = banked", world.perfectBeeBanked(ctx) == true)

-- ONE identical stack: 64 perfect drones of MIXED genomes is not the bank
chest[8].size = 30
chest[18] = bee("drone", "Common", "Common", 34, GOOD, GOOD)              -- perfect, other genome
world, ctx = newRun()
check("POLICY: 64 perfect drones in two genomes (30 + 34) is NOT one stack", world.perfectBeeBanked(ctx) == false)
chest[18] = nil
chest[8].size = 64

-- converge: a perfect princess gets the drone closest to the line genome
config.genebank.perfectBankDrones = 100
chest[8].size = 20                                                       -- line Noble/Noble x20 (target)
chest[19] = bee("drone", "Noble", "Common", 30, GOOD, GOOD)              -- perfect but not homozygous
chest[20] = bee("princess", "Noble", "Common", 1, GOOD, GOOD)            -- perfect hybrid princess, spendable
world, ctx = newRun()
local tr = descendFromVisit3(ctx)
for _, t in ipairs(tr) do print("   " .. t) end
job = ctx.state.currentJob or {}
check("CONVERGE: perfect princess x the line drone (homozygous target genome)",
  job.drone and job.drone.slot == 8, job.drone and tostring(job.drone.slot) or "nil")
-- LINE FLOOR: at 16 line drones converge leaves the line alone
perfectPen()
chest[8].size = 16
chest[19] = bee("drone", "Noble", "Common", 30, GOOD, GOOD)
chest[20] = bee("princess", "Noble", "Common", 1, GOOD, GOOD)
world, ctx = newRun()
descendFromVisit3(ctx)
job = ctx.state.currentJob or {}
check("LINE FLOOR: 16 line drones -> converge uses no line drone",
  not (job.drone and job.drone.slot == 8), job.drone and tostring(job.drone.slot) or "nil")
chest[8].size = 20
chest[19], chest[20] = nil, nil
config.genebank.perfectBankDrones = nil
local recs = {}
do
  local PBC = require("core.nodes.pb_core")
  local perf = function(g) return g.p end
  local list = {
    { role = "drone", size = 64, species = "Noble", pure = false, genotype = { p = true } },
    { role = "drone", size = 3, species = "Noble", pure = false, genotype = { p = true } },
  }
  local _, ds = PBC.spendable(list, 1, 8, perf, { perfectMinD = 64 })
  check("POLICY: perfect drones beyond the 64-drone bank are spendable (67 > 64)", #ds == 2)
  list[2].size = 0
  _, ds = PBC.spendable(list, 1, 8, perf, { perfectMinD = 64 })
  check("POLICY: exactly the bank (64) -> none spendable", #ds == 0)
  local ps = PBC.spendable({
    { role = "princess", size = 1, species = "Common", pure = true, genotype = { p = false } },
    { role = "princess", size = 1, species = "Common", pure = true, genotype = { p = true } },
  }, 1, 8, perf)
  check("BANK RULE: a pure TRAITMAXXED princess replaces the bank -> the old pure princess is free",
    #ps == 1 and ps[1].genotype.p == false)
  ps = PBC.spendable({
    { role = "princess", size = 1, species = "Common", pure = true, genotype = { p = false } },
  }, 1, 8, perf)
  check("BANK RULE: without a traitmaxxed replacement the bank princess stays", #ps == 0)
end
config.genebank.perfectBankDrones = 8

-- spread targets = the species the CLIMB banked (real mutation graph): a
-- stray pure Diligent princess is not a target yet
perfectPen()
chest[12] = bee("princess", "Forest", "Forest", 1, BAD, BAD)
chest[13] = bee("princess", "Meadows", "Meadows", 1, BAD, BAD)
chest[14] = bee("princess", "Diligent", "Diligent", 1, BAD, BAD)
chest[15] = bee("princess", "Noble", "Noble", 1, BAD, BAD)
assert(L.loadMutationGraph(config, "legacy/bee_mutations.dat"), "graph")
world, ctx = newRun()
local msg = world.getAllReachableSpecies(ctx)
print("   " .. msg)
local r = ctx.state.reachable or {}
check("climb species are targets (Forest, Meadows, Noble, Majestic, Cultivated)",
  r.Forest and r.Meadows and r.Noble and r.Majestic and r.Cultivated, msg)
check("BFS climb: a species the climb never needed (Diligent) is a target too", r.Diligent, msg)
chest[16] = bee("princess", "Nosuchbee", "Nosuchbee", 1, BAD, BAD)
world, ctx = newRun()
msg = world.getAllReachableSpecies(ctx)
check("BFS climb: a spawned princess with no recipe and no drone (Nosuchbee) is not",
  not (ctx.state.reachable or {}).Nosuchbee and msg:find("Nosuchbee") ~= nil, msg)
chest[16] = nil
-- a climbed species whose pure princess was bred away (only drones left) stays a target
chest[3] = nil                                                           -- Cultivated's pure princess gone
world, ctx = newRun()
msg = world.getAllReachableSpecies(ctx)
check("a climbed species with no pure princess left (only drones) is STILL a target",
  (ctx.state.reachable or {}).Cultivated == true, msg)
config.mutationGraph = nil

-- bank report: per-species pure / traitmax-pure status + the perfect bank
perfectPen()
chest[16] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, GOOD)   -- traitmax-pure Cultivated
chest[17] = bee("drone", "Cultivated", "Cultivated", 8, GOOD, GOOD)
world, ctx = newRun()
local text, summary = RW.bankReport(ctx)
print("   " .. summary)
check("bank report: traitmax princess + minD traitmax drones -> TRAITMAX BANK",
  text:find("Cultivated%s+TRAITMAX BANK") ~= nil)
check("bank report: Majestic 1P / 12D (>= minD 8) -> pure bank", text:find("Majestic%s+pure bank") ~= nil)
chest[17].size = 2
world, ctx = newRun()
text = RW.bankReport(ctx)
check("bank report: only 2 traitmax drones -> traitmaxing", text:find("Cultivated%s+traitmaxing") ~= nil)
check("bank report: the giga bank (one identical stack) line vs 1/8",
  text:find("giga bank %(ONE identical stack%): line 1P / 12D of 1 / 8  %-> GIGA BANKED") ~= nil)
check("bank report: the line genome is spelled out", text:find("line genome %(homozygous target%): species=Noble") ~= nil)
check("bank report: every stack listed, line stacks flagged",
  text:find("storage1 s8 +drone +Noble/Noble x12  LINE") ~= nil)
check("bank summary line for the run log", summary:match("^%[bank%] line 1P/12D of 1/8 %(GIGA BANKED%)") ~= nil, summary)

-- consolidateCargo: real merges merge; look-alikes that would SWAP are
-- swapped back and not retried
resetPen()
cargo[5] = bee("drone", "Common", "Common", 3, BAD, BAD)
cargo[6] = bee("drone", "Common", "Common", 4, BAD, BAD)                 -- identical -> merges
cargo[7] = bee("drone", "Noble", "Common", 2, BAD, BAD)
cargo[8] = bee("drone", "Noble", "Common", 5, BAD, BAD); cargo[8].hidden = "h-other" -- look-alike
world, ctx = newRun()
local st = world.consolidateCargo(ctx)
print("   " .. st)
check("consolidate: identical stacks merge (3 + 4 -> 7)", cargo[5] and cargo[5].size == 7 and cargo[6] == nil, st)
check("consolidate: a look-alike pair that swapped is swapped BACK (slots unchanged)",
  cargo[7] and cargo[7].size == 2 and cargo[8] and cargo[8].size == 5 and cargo[8].hidden == "h-other", st)
check("consolidate: that genome is remembered and not retried next round",
  world.consolidateCargo(ctx) == "merged:0" and cargo[7].size == 2 and cargo[8].size == 5)

-- combs: trashed when config.trashCombs is on, never a bee
resetPen()
cargo[9] = bee("drone", "Common", "Common", 3, BAD, BAD)
config.trashPos = TRASH
config.trashCombs = false
world, ctx = newRun()
local cst = world.trashCombs(ctx, true)
check("trashCombs off: combs are kept", cargo[16] ~= nil and cst:find("kept") ~= nil, cst)
config.trashCombs = true
cst = world.trashCombs(ctx, true)
check("trashCombs on: the comb stack goes into the trash", cargo[16] == nil and trash.voided == 40, cst)
check("...bees and the honey slot are untouched", cargo[9] and cargo[9].size == 3 and cargo[1] ~= nil)
trash.size = 0
cargo[16] = { name = "Forestry:beeCombs", label = "Honey Comb", size = 5, maxSize = 64 }
cst = world.trashCombs(ctx, true)
check("trash block not an inventory -> keep the combs (never drop into the world)",
  cargo[16] ~= nil and cst:find("not_an_inventory") ~= nil, cst)
trash.size = 1

-- products: pollen / royal jelly (not "comb") are products too; no dump -> trash
cargo[14] = { name = "Forestry:pollen", label = "Pollen Cluster", size = 7, maxSize = 64 }
cargo[15] = { name = "Forestry:royalJelly", label = "Royal Jelly", size = 3, maxSize = 64 }
trash.voided = 0
cst = world.trashCombs(ctx, true)
check("PRODUCTS: pollen + royal jelly + combs are trashed when no product dump exists",
  cargo[14] == nil and cargo[15] == nil and cargo[16] == nil and trash.voided == 15, cst)
check("...the bee stays", cargo[9] and cargo[9].size == 3, cst)
-- with a dump: products go into it; what doesn't fit goes to the trash
config.productPositions = { PROD }
prod.inv, prod.size = {}, 2
prod.inv[1] = { name = "Forestry:pollen", label = "Pollen Cluster", size = 60, maxSize = 64 }
cargo[14] = { name = "Forestry:pollen", label = "Pollen Cluster", size = 7, maxSize = 64 }
cargo[15] = { name = "Forestry:royalJelly", label = "Royal Jelly", size = 3, maxSize = 64 }
cargo[16] = { name = "Forestry:beeCombs", label = "Honey Comb", size = 5, maxSize = 64 }
trash.voided = 0
cst = world.trashCombs(ctx, true)
check("PRODUCT DUMP: pollen merges (4) then fills slot 2 (3), jelly + comb don't fit -> trash",
  prod.inv[1].size == 64 and prod.inv[2] and prod.inv[2].name == "Forestry:pollen" and prod.inv[2].size == 3
  and cargo[14] == nil and cargo[15] == nil and cargo[16] == nil and trash.voided == 8, cst)
prod.inv, prod.size = {}, 27
cargo[15] = { name = "Forestry:royalJelly", label = "Royal Jelly", size = 3, maxSize = 64 }
trash.voided = 0
cst = world.trashCombs(ctx, true)
check("PRODUCT DUMP: room -> nothing trashed", prod.inv[1] and prod.inv[1].size == 3 and trash.voided == 0, cst)
-- BATCHED: the end-of-round call (no force) holds 1-2 product stacks while cargo has room
config.productPositions = nil
cargo[15] = { name = "Forestry:royalJelly", label = "Royal Jelly", size = 3, maxSize = 64 }
trash.voided = 0
cst = world.trashCombs(ctx)
check("PRODUCTS BATCHED: 1 stack with room in cargo -> held, no trip", cargo[15] ~= nil and trash.voided == 0, cst)
cargo[14] = { name = "Forestry:pollen", label = "Pollen Cluster", size = 2, maxSize = 64 }
cargo[16] = { name = "Forestry:beeCombs", label = "Honey Comb", size = 5, maxSize = 64 }
cst = world.trashCombs(ctx)
check("PRODUCTS BATCHED: 3 stacks -> ejected", cargo[14] == nil and cargo[15] == nil and cargo[16] == nil
  and trash.voided == 10, cst)
config.trashCombs = nil

-- discard: drones that aren't part of a bank go to the trash
resetPen()
config.trashPos = TRASH
trash.voided = 0
cargo[16] = nil
cargo[2] = bee("drone", "Diligent", "Red", 5, BAD, BAD)                  -- junk hybrid
cargo[3] = bee("drone", "Cultivated", "Common", 4, BAD, BAD)             -- working: carries Cultivated (not banked yet)
cargo[7] = bee("drone", "Majestic", "Common", 2, BAD, BAD)               -- junk: Majestic + Common are both banked
chest[2].size = 12                                                       -- Majestic bank: P1 + 12 pure drones
chest[3] = nil                                                           -- Cultivated NOT banked (as in-game): no pure princess
cargo[4] = bee("drone", "Forest", "Forest", 7, BAD, BAD)                 -- pure: a species bank
cargo[5] = bee("drone", "Noble", "Noble", 3, GOOD, GOOD)                 -- the line / perfect
cargo[6] = bee("princess", "Diligent", "Red", 1, BAD, BAD)               -- a princess: never discarded
chest[20] = bee("drone", "Unweary", "Red", 9, BAD, BAD)                  -- junk in the chest
chest[21] = bee("drone", "Red", "Diligent", 2, BAD, BAD)                 -- junk in the chest
config.discardJunkDrones = false
world, ctx = newRun()
check("discardJunkDrones off: nothing trashed", world.discardSurplus(ctx):find("off") ~= nil and cargo[2] ~= nil)
config.discardJunkDrones = true
local dmsg = world.discardSurplus(ctx)
print("   " .. dmsg)
check("discard: the junk hybrid drone (Diligent/Red) is trashed", cargo[2] == nil, dmsg)
check("discard: a hybrid of BANKED species only (Majestic/Common) is junk too", cargo[7] == nil, dmsg)
check("discard: a working hybrid (carries the donor Cultivated) is kept", cargo[3] ~= nil)
check("discard: pure drones (bank) and perfect/line drones are kept", cargo[4] ~= nil and cargo[5] ~= nil)
check("discard: princesses are never discarded", cargo[6] ~= nil)
local pmsg = world.purgeStorage(ctx)
print("   " .. pmsg)
check("purge: junk drone stacks in the CHESTS are pulled and trashed",
  chest[20] == nil and chest[21] == nil and trash.voided == 5 + 2 + 9 + 2, pmsg .. " voided=" .. trash.voided)
check("purge: banked chest stacks are untouched", chest[2] ~= nil and chest[4] ~= nil and chest[5] ~= nil)
config.keepWorkingDrones = false
world, ctx = newRun()
world.discardSurplus(ctx)
check("keepWorkingDrones = false: the working hybrid goes too (only banks + line survive)",
  cargo[3] == nil and cargo[4] ~= nil and cargo[5] ~= nil)
config.keepWorkingDrones, config.discardJunkDrones = nil, nil

-- grow pairing (user, 11-29): a pure TRAITMAX princess only takes a
-- pure traitmax drone; a plain pure princess is preferred for grow
local function growAt()
  for k in pairs(apiary) do apiary[k] = nil end
  ctx.state.currentJob = { type = "grow", species = "Cultivated" }
  ctx.state.currentJobSpec = { pKey = "P:Cultivated", dKey = "D:Cultivated" }
  ctx.state.currentSite = SITE
  return world.enqueueBreedingJob(ctx)
end
resetPen()
cargo[16] = nil
cargo[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, GOOD)   -- traitmax pure princess
cargo[4] = bee("drone", "Cultivated", "Cultivated", 5, BAD, BAD)        -- plain pure drones
world, ctx = newRun()
local g = growAt()
check("grow: a traitmax princess with only plain pure drones is refused", g:find("grow_blocked") ~= nil and apiary[1] == nil, g)
cargo[5] = bee("drone", "Cultivated", "Cultivated", 3, GOOD, GOOD)      -- traitmax pure drones
world, ctx = newRun()
g = growAt()
check("grow: ...and paired with a traitmax drone once there is one",
  apiary[1] and apiary[2] and apiary[2].individual.active.fertility == 4, g)
check("load order: the drone goes in BEFORE the princess (Forestry mates on queen insert)",
  swaps[#swaps - 1] and swaps[#swaps - 1]:sub(1, 2) == "D:" and swaps[#swaps]:sub(1, 2) == "Q:",
  table.concat(swaps, " "))
cargo[3], cargo[4], cargo[5] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, GOOD),
  bee("drone", "Cultivated", "Cultivated", 5, BAD, BAD), bee("drone", "Cultivated", "Cultivated", 3, GOOD, GOOD)
cargo[6] = bee("princess", "Cultivated", "Cultivated", 1, BAD, BAD)     -- a plain pure princess
world, ctx = newRun()
g = growAt()
check("grow: a plain pure princess is preferred (the traitmax bank stays put)",
  apiary[1] and apiary[1].individual.active.fertility == 2 and cargo[3] ~= nil, g)

-- record memo: two look-alike drones swapping slots must not reuse stale
-- records (in-game a "Diligent" drone bred as Cultivated), and an unchanged
-- inventory must reuse the record list (memory)
resetPen()
cargo[16] = nil
cargo[3] = bee("drone", "Cultivated", "Cultivated", 2, GOOD, GOOD)
cargo[4] = bee("drone", "Cultivated", "Cultivated", 2, BAD, BAD)
world, ctx = newRun()
local function recAt(slot)
  for _, r in ipairs(RW._beeRecords(ctx, { "fertility", "lifespan" })) do
    if r.where == "cargo" and r.slot == slot then return r end
  end
end
local r1 = RW._beeRecords(ctx, { "fertility", "lifespan" })
RW.readCargo(ctx)
check("memo: an unchanged inventory reuses the record list", RW._beeRecords(ctx, { "fertility", "lifespan" }) == r1)
local function fert(r) local f = r.genotype.fertility; return type(f) == "table" and tostring(f[1] or f.active) or tostring(f) end
local f3 = fert(recAt(3))
cargo[3], cargo[4] = cargo[4], cargo[3]
RW.readCargo(ctx)
check("memo: swapped look-alike drones get fresh records",
  fert(recAt(3)) ~= f3 and RW._beeRecords(ctx, { "fertility", "lifespan" }) ~= r1)

-- analyzePending: an unanalyzed cargo bee is analyzed before planning
resetPen()
cargo[16] = nil
cargo[7] = bee("princess", "Imperial", "Forest", 1, BAD, BAD)
cargo[7].individual.isAnalyzed = false
local analyzeCalls = 0
legacy.analyzeWorkingSlots = function()
  analyzeCalls = analyzeCalls + 1
  for _, st in pairs(cargo) do if st.individual then st.individual.isAnalyzed = true end end
  return 1
end
world, ctx = newRun()
local amsg = world.analyzePending(ctx)
check("analyzePending: an unanalyzed cargo princess gets analyzed", analyzeCalls == 1 and amsg ~= nil
  and cargo[7].individual.isAnalyzed == true, tostring(amsg))
check("analyzePending: nothing pending -> no analyzer call", world.analyzePending(ctx) == nil and analyzeCalls == 1)
legacy.analyzeWorkingSlots = function() return 0 end

-- harvestFully: keeps harvesting while passes return bees (apiary buffer)
do
  local passes, yields = 0, { 7, 1, 0 }
  local fake = { config = {}, legacy = { harvestSite = function() passes = passes + 1; return yields[passes] or 0 end } }
  local total = RW._harvestFully(fake, SITE)
  check("harvestFully: a second pass picks up the buffered princess, stops on an empty pass",
    total == 8 and passes == 3, "total " .. total .. " passes " .. passes)
  passes, yields = 0, { 0 }
  check("harvestFully: an empty apiary takes one pass", RW._harvestFully(fake, SITE) == 0 and passes == 1)
end

-- surplus PURE drones go once the giga bank exists: keep the BANK STACK
-- (one identical genome; user 2026-12-01) and the perfect line, plus the
-- best pureDroneKeep others per species
perfectPen()
config.trashPos = TRASH
config.discardJunkDrones = true
config.pureDroneKeep = 8
trash.voided = 0
chest[20] = bee("drone", "Common", "Common", 10, BAD, BAD)               -- the bank stack (identical)
chest[21] = bee("drone", "Common", "Common", 10, { 4, 40 }, { 2, 40 })   -- mixed: can't stack, surplus
chest[22] = bee("drone", "Common", "Common", 1, GOOD, GOOD)              -- perfect: always kept
world, ctx = newRun()
check("(setup) giga bank met", world.perfectBeeBanked(ctx) == true)
local ppm = world.purgeStorage(ctx)
check("surplus pure drones: the mixed Common stack is purged, the bank stack + the perfect stay",
  chest[20] ~= nil and chest[21] == nil and chest[22] ~= nil, ppm)
check("...and the giga bank line stays", chest[8] ~= nil)
config.pureDroneKeep = false
chest[20] = bee("drone", "Common", "Common", 10, BAD, BAD)
world, ctx = newRun()
world.purgeStorage(ctx)
check("pureDroneKeep = false keeps every pure drone", chest[20] ~= nil)
config.pureDroneKeep, config.discardJunkDrones = nil, nil

-- ...and BEFORE the giga bank too (2026-11-30, Bobby: 100 pure Common + 52
-- Noble filled both chests with no perfect bee yet, cargo jammed, every
-- fetch failed). Keep = minD + 4 = 12 here (the default since 2026-12-01);
-- a rare good allele is kept. The bank stack is chest[20] (a FULL stack with
-- good alleles), not the bigger bad 65 + 5 group.
resetPen()
config.trashPos = TRASH
config.discardJunkDrones = true
trash.voided = 0
chest[20] = bee("drone", "Common", "Common", 20, { 4, 40 }, { 4, 40 })   -- best: 20 >= keep
chest[21] = bee("drone", "Common", "Common", 1, { 2, 10 }, BAD)          -- rare lifespan carrier
chest[22] = bee("drone", "Common", "Common", 5, BAD, BAD)                 -- surplus (over the 4 spare)
-- chest[5] (65 BAD pure Common) is surplus now as well
world, ctx = newRun()
check("(setup) no perfect bee banked", world.perfectBeeBanked(ctx) == false)
local spm = world.purgeStorage(ctx)
check("pre-perfect surplus pure drones: the worst Common stacks are purged",
  chest[5] == nil and chest[22] == nil, spm)
check("...the best pureDroneKeep (>= the reserve) stay", chest[20] ~= nil and chest[20].size == 20)
check("...a pure drone carrying a RARE good allele stays", chest[21] ~= nil)
check("...species under the keep are untouched (Majestic 6, Cultivated 9)", chest[2] ~= nil and chest[4] ~= nil)
check("...princesses stay", chest[1] ~= nil and chest[3] ~= nil and chest[6] ~= nil)
config.discardJunkDrones = nil

-- the default keep is the bank's own minD (2026-11-30, Timmy: under the old
-- 2 x minD cap ~100 single pure drones filled the working chest and every
-- spread fetch failed on cargo_full): 10 + 5 pure Common, minD 8 -> the 10
-- stack covers the bank, the 5 goes (2 x minD = 16 would have kept both)
resetPen()
config.trashPos = TRASH
config.discardJunkDrones = true
chest[5] = nil
chest[20] = bee("drone", "Common", "Common", 10, { 4, 40 }, { 4, 40 })
chest[21] = bee("drone", "Common", "Common", 5, BAD, BAD)
world, ctx = newRun()
local dkm = world.purgeStorage(ctx)
check("default pureDroneKeep = minD + 4: a stack past the bank's 8 + 4 spare is purged",
  chest[20] ~= nil and chest[21] == nil, dkm)
config.discardJunkDrones = nil

-- THE PURE BANK IS ONE STACK (user, 2026-12-01: "a single stack of 16 with
-- identical traits, just like the traitmax logic works")
resetPen()
chest[5] = nil
chest[7] = bee("princess", "Common", "Common", 1, BAD, BAD)
chest[20] = bee("drone", "Common", "Common", 5, BAD, BAD)                 -- the one homozygous group
chest[21] = bee("drone", "Common", "Common", 5, { 4, 40 }, { 2, 40 })     -- mixed
chest[22] = bee("drone", "Common", "Common", 5, { 2, 40 }, { 4, 40 })     -- mixed
world, ctx = newRun()
do
  local cls, st = world._spreadStatus(ctx, "Common")
  check("one-stack bank: 15 pure Common but the identical stack is 5 -> build",
    cls == "build" and st.bankD == 5 and st.pureD == 15, tostring(cls) .. " " .. tostring(st and st.bankD))
  local job = world._spreadJob(ctx, "Common")
  check("one-stack bank: the build drone is the bank stack's genome (converge on ONE stack)",
    job and job.type == "imprint" and job.drone.slot == 20,
    job and (tostring(job.type) .. " " .. tostring(job.drone and job.drone.slot) .. " " .. tostring(job.need)) or "nil")
end
chest[20].size = 9
world, ctx = newRun()
check("one-stack bank: an identical stack of 9 (>= minD 8) is a full pure bank",
  world._spreadStatus(ctx, "Common") ~= "build")

-- A spread job must select only princesses this alveary can breed.
resetPen()
for slot in pairs(chest) do chest[slot] = nil end
chest[7] = bee("princess", "Rocky", "Rocky", 1, BAD, BAD)
chest[8] = bee("princess", "Forest", "Forest", 1, BAD, BAD)
chest[9] = bee("drone", "Forest", "Forest", 2, BAD, BAD)
world, ctx = newRun()
world.envRefuse = function(sp) return sp == "Rocky" and "needs Normal/Normal" or nil end
local oldSpreadStatus, oldTraitmaxJob = RW._spreadStatus, RW._xTraitmaxJob
local spreadRecords
RW._spreadStatus = function() return "imprint", {} end
RW._xTraitmaxJob = function(_, _, recs) spreadRecords = recs; return { type = "blocked" } end
local spreadOk, spreadErr = pcall(RW._spreadJob, ctx, "Forest")
RW._spreadStatus, RW._xTraitmaxJob = oldSpreadStatus, oldTraitmaxJob
local sawRocky, sawForest, sawDrone = false, false, false
for _, r in ipairs(spreadRecords or {}) do
  if r.role == "princess" and r.species == "Rocky" then sawRocky = true end
  if r.role == "princess" and r.species == "Forest" then sawForest = true end
  if r.role == "drone" and r.species == "Forest" then sawDrone = true end
end
check("spread filters climate-incompatible princesses but keeps compatible parents",
  spreadOk and not sawRocky and sawForest and sawDrone, tostring(spreadErr))

-- KEEP-ASIDE (user: "we still would need to keep aside important alleles
-- like shortest lifespan"): past the keep, the best carrier of a good allele
-- no kept drone has stays (giga banked: no rare-carrier rule)
perfectPen()
config.trashPos = TRASH
config.discardJunkDrones = true
trash.voided = 0
chest[5] = nil
chest[20] = bee("drone", "Common", "Common", 12, { 4, 40 }, { 4, 40 })   -- the bank stack (fertility)
chest[23] = bee("drone", "Common", "Common", 4, { 2, 40 }, { 4, 40 })    -- spare: the stack is full -> goes
chest[22] = bee("drone", "Common", "Common", 1, { 2, 10 }, BAD)          -- the only short lifespan
chest[21] = bee("drone", "Common", "Common", 4, BAD, BAD)                -- surplus
world, ctx = newRun()
local kam = world.purgeStorage(ctx)
check("ONE STACK: a full bank stack (12 >= 8) keeps no spares -- stack kept, spare + surplus purged",
  chest[20] ~= nil and chest[23] == nil and chest[21] == nil, kam)
check("keep-aside: the lone short-lifespan carrier stays past the cap", chest[22] ~= nil)
config.discardJunkDrones = nil

-- SPREAD RESERVATION (2026-11-30, Timmy: all 5 apiaries picked Machinist s39
-- and failed on it, with 6 other spendable princesses unused; 3 a round
-- chose Forest): a princess a spread job picked this round is off the pool,
-- loaded or not, and a target whose load failed is taken for the round
do
  local recs = {
    { role = "princess", where = "storage", store = 1, slot = 39, species = "Machinist" },
    { role = "princess", where = "storage", store = 1, slot = 2, species = "Machinist" },
    { role = "drone", where = "storage", store = 1, slot = 39, species = "Forest" },
  }
  local c = { state = { princessTakenThisRound = { [RW._recKey(recs[1])] = true } } }
  local left = RW._untaken(c, recs)
  check("reservation: a princess picked this round is off the spread pool",
    #left == 2 and left[1].slot == 2 and left[2].role == "drone")
  c.state.princessTakenThisRound = nil
  check("reservation: nothing reserved -> pool unchanged", #RW._untaken(c, recs) == 3)
  check("reservation: an apiary's own princess has no key", RW._recKey({ where = "apiary", slot = 1 }) == nil)
  local c2 = { state = { currentSite = { name = "site2" }, failedThisRound = { Forest = true },
                         siteJobs = { site1 = { species = "Common" } } } }
  local busy = RW._busyElsewhere(c2)
  check("reservation: a target whose load failed this round is busy for the next apiary",
    busy.Forest == true and busy.Common == true)
  c2.state.envBlocked = { Sinister = true } -- mc/features/envcheck: can't be bred in this pen
  check("envcheck: a species this pen can't breed is busy for every apiary", RW._busyElsewhere(c2).Sinister == true)
  -- LOAD GUARD: a princess that can't work in this pen never goes in
  local cargo = { [3] = { label = "Sinister Princess", size = 1 }, [4] = { label = "Forest Princess", size = 1 } }
  local c3 = { state = {}, world = { ic = { getStackInInternalSlot = function(s) return cargo[s] end },
    envRefuse = function(sp) return sp == "Sinister" and "can't work in this pen's climate (needs Hellish/Arid)" or nil end } }
  local r = RW._envRefused(c3, 3)
  check("envcheck guard: Sinister princess load refused", tostring(r):match("^env_refused:Sinister") ~= nil, tostring(r))
  check("envcheck guard: refused species busy for the round", c3.state.failedThisRound and c3.state.failedThisRound.Sinister == true)
  check("envcheck guard: Forest princess loads", RW._envRefused(c3, 4) == nil)
  c3.world.envRefuse = nil
  check("envcheck guard: off without envcheck", RW._envRefused(c3, 3) == nil)
end

-- a queened perfect princess still counts for T11 (it runs before the harvest)
perfectPen()
world, ctx = newRun()
chest[7] = nil                                                           -- she is in an apiary now
ctx.state.pendingPerfectQueens = { site1 = true }
check("a line princess queened in an apiary still counts as banked", world.perfectBeeBanked(ctx) == true)
ctx.state.currentSite = SITE
legacy.harvestSite = function() return 3 end
world.extractInputOutputBees(ctx)
legacy.harvestSite = function() return 0 end
check("...until that site's offspring are harvested", ctx.state.pendingPerfectQueens.site1 == nil)

-- BANK CHEST SYNC: chest 2 is the bank -> one row per species, princess in
-- column 1, its identical line drones merged into ONE stack beside her;
-- whatever else sat in the bank chest goes to the working chest
bankTest = true
for k in pairs(chest) do chest[k] = nil end
for k in pairs(chest2) do chest2[k] = nil end
for k in pairs(cargo) do cargo[k] = nil end
chest[1] = bee("princess", "Majestic", "Majestic", 1, GOOD, GOOD)
chest[2] = bee("drone", "Majestic", "Majestic", 10, GOOD, GOOD)
chest[3] = bee("drone", "Majestic", "Majestic", 6, GOOD, GOOD)       -- same genome: merges
chest[4] = bee("drone", "Majestic", "Majestic", 1, GOOD, { 4, 40 })  -- off the line
chest[5] = bee("princess", "Cultivated", "Cultivated", 1, BAD, BAD)
chest[6] = bee("drone", "Cultivated", "Cultivated", 9, BAD, BAD)
chest2[7] = bee("drone", "Common", "Noble", 5, BAD, BAD)              -- not bank: evicted
world, ctx = newRun()
local smsg = world.syncBankChest(ctx)
print("   " .. smsg)
local function lab(t) return t and (t.label .. " x" .. t.size) or "-" end
check("bank sync: Cultivated row 0 = princess + its drones",
  chest2[1] and chest2[1].label == "Cultivated Princess" and chest2[2] and chest2[2].label == "Cultivated Drone",
  lab(chest2[1]) .. " | " .. lab(chest2[2]))
check("bank sync: Majestic row 1 = princess + ONE merged stack of 16 line drones",
  chest2[6] and chest2[6].label == "Majestic Princess" and chest2[7] and chest2[7].size == 16
  and chest2[8] == nil, lab(chest2[6]) .. " | " .. lab(chest2[7]) .. " | " .. lab(chest2[8]))
local evicted, offline = false, false
for _, v in pairs(chest) do
  if v.label == "Common Drone" then evicted = true end
  if v.label == "Majestic Drone" and v.size == 1 then offline = true end
end
check("bank sync: the non-bank stack left the bank chest; the off-line drone stays in working",
  evicted and offline, smsg)
check("bank sync: a second sync has nothing to move", world.syncBankChest(ctx):find("moved 0") ~= nil)
-- REFUSED PLACEMENT: a look-alike line stack (hidden NBT differs) with no
-- free drone column bounces once, then is left alone (no move every round)
config.bankColumns = 2
for k in pairs(chest) do chest[k] = nil end
for k in pairs(chest2) do chest2[k] = nil end
chest[1] = bee("princess", "Majestic", "Majestic", 1, GOOD, GOOD)
chest[2] = bee("drone", "Majestic", "Majestic", 10, GOOD, GOOD)
world, ctx = newRun()
world.syncBankChest(ctx)
chest[20] = bee("drone", "Majestic", "Majestic", 3, GOOD, GOOD); chest[20].hidden = "h-other"
world, ctx = newRun()
local m1 = world.syncBankChest(ctx)
local m2 = world.syncBankChest(ctx)
local still = false
for _, v in pairs(chest) do if v.label == "Majestic Drone" and v.size == 3 then still = true end end
check("bank sync: a refused look-alike bounces once (stuck) ...", m1:find("stuck") ~= nil and still, m1)
check("...and the next round leaves it alone (no move)", m2:find("moved 0") ~= nil and m2:find("refused earlier") ~= nil, m2)
config.bankColumns = nil
-- IN-ROW SHUFFLE (Bobby [bank-moves]: Forest x19/x1 swapped B12<->B13 every
-- round): two different drone stacks already in their row stay where they are
for k in pairs(chest) do chest[k] = nil end
for k in pairs(chest2) do chest2[k] = nil end
chest2[6] = bee("princess", "Majestic", "Majestic", 1, GOOD, GOOD)
chest2[7] = bee("drone", "Majestic", "Majestic", 3, GOOD, GOOD); chest2[7].hidden = "h-other"
chest2[8] = bee("drone", "Majestic", "Majestic", 10, GOOD, GOOD)
world, ctx = newRun()
local r1 = world.syncBankChest(ctx)
local r2 = world.syncBankChest(ctx)
print("   " .. r1 .. " / " .. r2)
check("bank sync: different stacks already in their row are not shuffled",
  r2:find("moved 0") ~= nil and chest2[6] and chest2[6].label == "Majestic Princess", r2)
bankTest = false

-- HARVEST-ONLY PICK (Billy, rounds 101-117): the only target left is
-- breeding (wait) and the BFS climb has nothing -> still pick it, so Visit2
-- harvests the queen's young
do
  perfectPen()
  world, ctx = newRun()
  local RW = require("mc.world.robot_world")
  local realStatus, realBfs = RW._spreadStatus, RW.bfsClimbTarget
  RW._spreadStatus = function(_, sp) return sp == "Majestic" and "wait" or "done", {} end
  RW.bfsClimbTarget = function() return nil end
  ctx.state.reachable = { Majestic = true, Cultivated = true }
  local msg = world.selectNextTargetSpecies(ctx)
  RW._spreadStatus, RW.bfsClimbTarget = realStatus, realBfs
  check("Sel2: everything left is breeding -> pick it anyway (harvest-only), never nil",
    ctx.state.currentSpreadTarget == "Majestic" and tostring(msg):find("harvest%-only") ~= nil, tostring(msg))
end

-- APIARY CLAIMS on the spread (Sel2): one apiary per species
do
  perfectPen()
  world, ctx = newRun()
  local RW = require("mc.world.robot_world")
  local realStatus, realBfs = RW._spreadStatus, RW.bfsClimbTarget
  RW.bfsClimbTarget = function() return nil end
  ctx.state.currentSite = { name = "site1", x = 2, z = 2 }
  ctx.state.reachable = { Majestic = true, Cultivated = true }
  -- both open; another apiary is breeding Majestic
  RW._spreadStatus = function(_, sp) return "upgrade", {} end
  ctx.state.siteJobs = { site2 = { type = "imprint", species = "Majestic" } }
  local msg = world.selectNextTargetSpecies(ctx)
  check("claims (Sel2): Majestic in another apiary -> this one takes Cultivated",
    ctx.state.currentSpreadTarget == "Cultivated" and not ctx.state.spreadIdle
    and tostring(msg):find("elsewhere: Majestic") ~= nil, tostring(msg))
  -- this apiary's OWN claim never blocks it
  ctx.state.siteJobs = { site1 = { type = "imprint", species = "Cultivated" } }
  world.selectNextTargetSpecies(ctx)
  check("claims (Sel2): an apiary's own claim doesn't block it", ctx.state.currentSpreadTarget == "Cultivated")
  -- only Majestic open, and it's claimed: visit (harvest) but load nothing
  RW._spreadStatus = function(_, sp) return sp == "Majestic" and "upgrade" or "done", {} end
  ctx.state.siteJobs = { site2 = { type = "imprint", species = "Majestic" } }
  msg = world.selectNextTargetSpecies(ctx)
  check("claims (Sel2): everything open is elsewhere -> harvest-only visit, idle",
    ctx.state.currentSpreadTarget == "Majestic" and ctx.state.spreadIdle == true
    and tostring(msg):find("idle: no parallel job") ~= nil, tostring(msg))
  local q1 = world.computeWorkingTrait(ctx)
  check("claims (q1): an idle visit loads nothing",
    ctx.state.currentJob and ctx.state.currentJob.type == "blocked"
    and tostring(ctx.state.currentJob.need):find("^idle") ~= nil, tostring(q1))
  -- BFS climb: the first frontier species is claimed -> take the next one
  RW._spreadStatus = function() return "done", {} end
  RW.bfsClimbTarget = function()
    return "Lapis", { { species = "Lapis" }, { species = "Emerald" } }
  end
  ctx.state.siteJobs = { site2 = { type = "imprint", species = "Lapis" } }
  ctx.state.spreadIdle = nil
  msg = world.selectNextTargetSpecies(ctx)
  check("claims (BFS): Lapis climbed elsewhere -> climb Emerald here",
    ctx.state.currentSpreadTarget == "Emerald" and tostring(msg):find("BFS climb %-> Emerald") ~= nil, tostring(msg))
  RW._spreadStatus, RW.bfsClimbTarget = realStatus, realBfs
  ctx.state.siteJobs, ctx.state.spreadIdle = nil, nil
  -- the perfect bee is ONE tree: a second apiary idles
  local realSide = world.legacy.readSideSlot
  world.legacy.readSideSlot = function() return nil end
  ctx.state.pb = { traits = {} }
  ctx.state.siteJobs = { site2 = { type = "quality", species = "@perfect" } }
  local pmsg = world.selectQualityPrincess(ctx)
  check("claims (PB): perfect bee in another apiary -> idle",
    tostring(ctx.state.pbBlocked):find("^idle") ~= nil, tostring(pmsg))
  world.legacy.readSideSlot = realSide
  ctx.state.siteJobs, ctx.state.pb, ctx.state.pbBlocked = nil, nil, nil
end

-- DONOR ALLELES FIRST (2026-11-30, tools/donor_sim.lua): a donor whose pure
-- bank lost the allele it donates gets the X traitmax breed over species +
-- its donated traits before the combine spends it
do
  PLAN.perTrait = { fertility = "Cultivated", lifespan = "Majestic" }
  -- Cultivated's pure drones lost good fertility; a hybrid Cultivated/Common
  -- princess still carries both Cultivated and good fertility
  resetPen()
  chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 2, 40 }, { 2, 40 })
  chest[7] = bee("princess", "Cultivated", "Common", 1, { 4, 40 }, { 2, 40 })
  local world, ctx = newRun()
  local trace = descendFromVisit3(ctx)
  for _, t in ipairs(trace) do print("   " .. t) end
  local job = ctx.state.currentJob or {}
  check("donor Cultivated (no pure GG-fertility drone) -> donor breed first",
    ctx.state.pbDonorSpecies == "Cultivated" and job.type == "imprint"
      and tostring(job.kind):find("donor breed Cultivated", 1, true) ~= nil, tostring(job.kind))
  check("...over species + its donated trait only (fertility)",
    table.concat(ctx.state.pbDonorTraits or {}, ",") == "fertility")
  check("...the donor's only pure princess stays put: the hybrid carrier is bred",
    job.princess and job.princess.species == "Cultivated" and not job.princess.pure,
    job.princess and (job.princess.species .. tostring(job.princess.pure)) or "nil")
  check("...and it is loaded (Enq3)", trace[#trace]:find("^Enq3: ") ~= nil, trace[#trace])
  check("...her drone is a pure Cultivated (keeps the species), not a junk Common/Common",
    job.drone and job.drone.species == "Cultivated" and job.drone.pure,
    job.drone and (job.drone.species .. tostring(job.drone.pure)) or "nil")

  -- a NON-Cultivated princess GG on fertility ties a one-copy Cultivated
  -- princess on the score: the donor breed still takes the carrier
  resetPen()
  chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 2, 40 }, { 2, 40 })
  chest[7] = bee("princess", "Cultivated", "Common", 1, { 2, 40 }, { 2, 40 })
  chest[9] = bee("princess", "Majestic", "Common", 1, { 4, 40 }, { 4, 40 })
  world, ctx = newRun()
  descendFromVisit3(ctx)
  job = ctx.state.currentJob or {}
  check("donor breed takes a Cultivated carrier princess, never another species' GG-trait princess",
    job.princess and job.princess.species == "Cultivated",
    job.princess and tostring(job.princess.species) or tostring(job.need))

  -- both donors' pure banks carry their alleles (Cultivated fertility GG,
  -- Majestic lifespan GG): no donor breed, the normal loop runs
  resetPen()
  world, ctx = newRun()
  world.computePerfectTraits(ctx)
  check("donor banks carry their donated alleles -> no donor breed", ctx.state.pbDonorSpecies == nil,
    tostring(ctx.state.pbDonorSpecies))
  check("...and the drone-surplus grow still applies (Majestic 6 <= 8)", ctx.state.pbGrowSpecies == "Majestic",
    tostring(ctx.state.pbGrowSpecies))
  check("donorTraits maps the plan's perTrait per donor",
    table.concat(world.donorTraits(ctx, "Majestic", ctx.state.pb.traits), ",") == "lifespan")

  -- PARALLEL: both donors fail; each apiary takes the donor with the fewest
  -- other apiaries on it, at most 2 (config.donorApiaries) per donor
  resetPen()
  chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 2, 40 }, { 2, 40 })
  chest[7] = bee("princess", "Cultivated", "Common", 1, { 4, 40 }, { 2, 40 })
  chest[2] = bee("drone", "Majestic", "Majestic", 6, { 2, 40 }, { 2, 40 })
  chest[8] = bee("princess", "Majestic", "Common", 1, { 2, 10 }, { 2, 40 })
  world, ctx = newRun()
  world.computePerfectTraits(ctx)
  check("parallel: no claims -> the first failing donor (Cultivated)", ctx.state.pbDonorSpecies == "Cultivated",
    tostring(ctx.state.pbDonorSpecies))
  ctx.state.siteJobs = { siteA = { type = "imprint", species = "Cultivated" } }
  world.computePerfectTraits(ctx)
  check("parallel: Cultivated taken elsewhere -> this apiary breeds Majestic", ctx.state.pbDonorSpecies == "Majestic",
    tostring(ctx.state.pbDonorSpecies))
  ctx.state.siteJobs = { siteA = { species = "Cultivated" }, siteB = { species = "Cultivated" },
                         siteC = { species = "Majestic" }, siteD = { species = "Majestic" } }
  world.computePerfectTraits(ctx)
  check("parallel: every failing donor has 2 apiaries -> none here (normal loop)", ctx.state.pbDonorSpecies == nil,
    tostring(ctx.state.pbDonorSpecies))
  ctx.state.siteJobs = nil
  local trace2 = descendFromVisit3(ctx)
  check("a loaded donor breed claims its apiary for the donor species",
    ((ctx.state.siteJobs or {})[SITE.name or (SITE.x .. ":" .. SITE.z)] or {}).species == "Cultivated",
    trace2[#trace2])
  ctx.state.siteJobs = nil
  PLAN.perTrait = nil
end

-- FERTILITY-1 DONOR (user, 2026-11-30, Timmy's Rocky at 1P/1D: "it's not
-- like the bank has any value if it can't multiply"): the combine may spend
-- its pure drones down to the last; an emptied fert-1 bank is not re-bred
do
  -- Majestic (lifespan donor) at fertility 1: 1 pure princess + 1 pure drone
  resetPen()
  chest[1] = bee("princess", "Majestic", "Majestic", 1, { 1, 10 }, { 1, 10 })
  chest[2] = bee("drone", "Majestic", "Majestic", 1, { 1, 10 }, { 1, 10 })
  chest[6] = bee("princess", "Common", "Noble", 1, { 4, 40 }, { 4, 40 })      -- fertility GG, needs lifespan
  local world, ctx = newRun()
  descendFromVisit3(ctx)
  local job = ctx.state.currentJob or {}
  check("fert-1 donor: its LAST pure drone feeds the combine (the lifespan source)",
    job.drone and job.drone.species == "Majestic" and job.drone.pure,
    job.drone and tostring(job.drone.species) or tostring(job.need or job.type))
  check("...no donor breed or grow for the fert-1 donor",
    ctx.state.pbDonorSpecies == nil and ctx.state.pbGrowSpecies == nil,
    tostring(ctx.state.pbDonorSpecies) .. "/" .. tostring(ctx.state.pbGrowSpecies))
  -- ... its drone spent: the empty fert-1 bank does not start a donor breed
  chest[2] = nil
  world, ctx = newRun()
  world.computePerfectTraits(ctx)
  check("fert-1 donor with no pure drone left -> no donor breed", ctx.state.pbDonorSpecies == nil,
    tostring(ctx.state.pbDonorSpecies))
  -- a FERTILE donor at its reserve keeps it (6 Majestic drones <= minD 8)
  resetPen()
  chest[6] = bee("princess", "Common", "Noble", 1, { 4, 40 }, { 4, 40 })
  world, ctx = newRun()
  descendFromVisit3(ctx)
  job = ctx.state.currentJob or {}
  check("fertile donor at its reserve: its pure drones stay banked",
    not (job.drone and job.drone.species == "Majestic" and job.drone.pure),
    job.drone and tostring(job.drone.species) or tostring(job.need or job.type))
end

-- TIMING: config.timing wraps the world API + hardware, one [timing] block per round
do
  resetPen()
  config.timing = true
  local printed = {}
  local realPrint = print
  print = function(s) printed[#printed + 1] = tostring(s) end
  local tw, tctx = newRun()
  tw.visitAllApiaries(tctx)
  tw.syncBankChest(tctx)
  print = realPrint
  config.timing = nil
  local block = table.concat(printed, " | ")
  check("TIMING: a [timing] block after the round's bank sync, with api + hw lines",
    block:find("%[timing%] round:") and block:find("api: .*visitAllApiaries") and block:find("hw: .*legacy%.harvestSite"), block)
  check("TIMING: the robot still works through the timed proxies (scan read the chest)",
    tctx.state.storage ~= nil or tctx.state.cargo ~= nil)
end

-- FULL-CARGO HONEY DEADLOCK: depositToStorage refuels + analyzes unanalyzed cargo first
do
  local calls = {}
  local hctx = { state = { honeyCount = 0, cargo = {
      [2] = { individual = { isAnalyzed = false } }, [3] = { individual = { isAnalyzed = true } } } },
    world = { config = {}, stats = { slotQueries = 0 },
      legacy = { offloadSurplus = function() calls[#calls + 1] = "offload"; return 0 end } } }
  local oldR, oldA, oldRead = RW.refuelFromHoneyBarrel, RW.analyzePending, RW.readCargo
  RW.refuelFromHoneyBarrel = function(c) calls[#calls + 1] = "refuel"; c.state.honeyCount = 64; return "honey_restocked:64" end
  RW.analyzePending = function() calls[#calls + 1] = "analyze"; return "analyzed 1 of 1" end
  local ok = pcall(RW.depositToStorage, hctx)
  check("honey deadlock: refuel, analyze, then offload", table.concat(calls, ",") == "refuel,analyze,offload",
    table.concat(calls, ",") .. " ok=" .. tostring(ok))
  calls = {}
  hctx.state.honeyCount = 10
  pcall(RW.depositToStorage, hctx)
  check("honey deadlock: honey on hand -> no refuel trip", table.concat(calls, ",") == "analyze,offload", table.concat(calls, ","))
  calls = {}
  hctx.state.cargo = { [3] = { individual = { isAnalyzed = true } } }
  hctx.state.honeyCount = 0
  pcall(RW.depositToStorage, hctx)
  check("honey deadlock: all analyzed -> straight to offload", table.concat(calls, ",") == "offload", table.concat(calls, ","))
  -- a bee sitting in the honey slot is moved out before the refuel
  calls = {}
  local inv = { [1] = { name = "Forestry:beeDroneGE", label = "Diligent Drone", size = 1 }, [2] = { name = "x", size = 1 } }
  hctx.world.config.honeySlot = 1
  hctx.world.ic = { getStackInInternalSlot = function(s) return inv[s] end }
  local sel = 1
  hctx.world.robotLib = { inventorySize = function() return 4 end, select = function(s) sel = s end,
    transferTo = function(to) inv[to] = inv[sel]; inv[sel] = nil; calls[#calls + 1] = "move" .. to; return true end }
  hctx.state.cargo = { [2] = { individual = { isAnalyzed = false } } }
  hctx.state.honeyCount = 0
  pcall(RW.depositToStorage, hctx)
  check("honey slot: a bee in it is moved out first, then refuel", calls[1] == "move3" and calls[2] == "refuel" and inv[1] == nil,
    table.concat(calls, ","))
  RW.refuelFromHoneyBarrel, RW.analyzePending, RW.readCargo = oldR, oldA, oldRead
end

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)

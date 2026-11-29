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
local SITE = { name = "site1", x = 2, z = 2, mode = "traitmax" }
local chest, cargo, apiary = {}, {}, {}
local navAt = { x = 0, z = 0 }
local selected = 1
local swaps = {}

local function here()
  if navAt.x == CHEST.x and navAt.z == CHEST.z then return chest, 125 end
  if navAt.x == SITE.x and navAt.z == SITE.z then return apiary, 12 end
  return {}, 0
end
local function copy(t) if not t then return nil end local c = {} for k, v in pairs(t) do c[k] = v end return c end

local ic = {
  getStackInInternalSlot = function(s) return copy(cargo[s]) end,
  getStackInSlot = function(_, s) local inv = here(); return copy(inv[s]) end,
  getInventorySize = function() local _, n = here(); return n end,
  dropIntoSlot = function(_, s)
    local inv = here()
    if inv[s] or not cargo[selected] then return false end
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
  transferTo = function(to, n)
    local st = cargo[selected]
    local part = copy(st); part.size = n
    cargo[to] = part
    st.size = st.size - n
    if st.size == 0 then cargo[selected] = nil end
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
  -- dbank: each donor exactly one pure princess (= reserve)
  chest[1] = bee("princess", "Majestic", "Majestic", 1, { 2, 10 }, { 2, 10 })       -- lifespan good
  chest[2] = bee("drone", "Majestic", "Majestic", 6, { 2, 10 }, { 2, 10 })
  chest[3] = bee("princess", "Cultivated", "Cultivated", 1, GOOD, { 4, 40 })      -- fertility good
  chest[4] = bee("drone", "Cultivated", "Cultivated", 9, { 4, 40 }, { 4, 40 })
  chest[5] = bee("drone", "Common", "Common", 65, BAD, BAD)
  chest[6] = bee("princess", "Common", "Noble", 1, BAD, BAD)                      -- hybrid: spendable
end

local legacy = setmetatable({
  storagePositions = function() return { CHEST } end,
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

local config = { honeySlot = 1, genebank = { minPrincesses = 1, minDrones = 8 }, workingSlots = {}, sites = { SITE } }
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
  #swaps == 2 and swaps[1] == "Q:Majestic Princess" and swaps[2] == "D:Majestic Drone", table.concat(swaps, ","))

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
  #swaps == 2 and swaps[1] == "Q:Common Princess" and apiary[2] and apiary[2].size == 1, table.concat(swaps, ","))
check("both donors' pure princesses still in the chest", chest[1] ~= nil and chest[3] ~= nil)

-- -------------------------------------------- 3. perfect bee banked
resetPen()
chest[7] = bee("princess", "Common", "Noble", 1, GOOD, GOOD)
chest[8] = bee("drone", "Noble", "Common", 8, GOOD, GOOD)
world, ctx = newRun()
check("1 perfect princess + 8 perfect drones (any species) -> perfectBeeBanked", world.perfectBeeBanked(ctx) == true)
chest[8].size = 7
world, ctx = newRun()
check("only 7 perfect drones -> not yet", world.perfectBeeBanked(ctx) == false)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)

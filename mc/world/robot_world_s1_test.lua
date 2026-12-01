--[[
  robot_world_s1_test.lua — the traitmax climb (T7 / Climb / S1) on
  robot_world, driven by the REAL core engine and the REAL legacy planning
  code (graph, templates, buildSchedulerState, census merging). Only the
  hardware (inventory, nav, beekeeper) is faked.

  PARITY CHECK against the live robot: after a pen reset (Forest + Meadows,
  5 pure princesses + 64 pure drones each, all in storage) legacy's first
  logged job was "mutating Forest x Meadows toward Common". The rewrite must
  pick the same job from the same census.

  Run from the repo root: lua mc/world/robot_world_s1_test.lua
--]]

package.path = "./?.lua;./legacy/?.lua;" .. package.path

-- legacy requires these lazily; only the census/apiary-guard paths would
-- touch them, and those are overridden below
package.loaded["sides"] = { down = 0, bottom = 0, up = 1 }
package.loaded["component"] = setmetatable({}, { __index = function() return {} end })

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
require("core.nodes.init_scan")
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")
local RW = require("mc.world.robot_world")
local L = require("bee_keeper_manager")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ------------------------------------------------------------ world data
local config = { honeySlot = 1, genebank = {}, workingSlots = {} }
for s = 2, 16 do config.workingSlots[#config.workingSlots + 1] = s end
assert(L.loadMutationGraph(config, "legacy/bee_mutations.dat"), "graph")
assert(L.loadTemplates(config, "legacy/bee_templates.dat"), "templates")
local site = { name = "site1", x = 2, z = 2, mode = "traitmax" }
config.sites = { site }

-- storage: store 1 = the reset chest (slots as dumpstate saw them, 0-based+1)
local STORE = { x = 0, z = 3 }
local store = {}
local function bee(sp, role, n)
  return { name = "Forestry:bee" .. role .. "GE", size = n or 1, sp = sp, role = role }
end
for i = 1, 5 do store[i] = bee("Meadows", "Princess") end
for i = 6, 10 do store[i] = bee("Forest", "Princess") end
store[11] = bee("Forest", "Drone", 64)
store[12] = bee("Meadows", "Drone", 64)

local cargo = { [1] = { name = "Forestry:honeydew", size = 64 } }
local apiary = {}
local selected = 1
local swaps = {}

-- census exactly like legacy newCensus would bucket these pure bees
local function census(slots, loc)
  local summary, keys = {}, {}
  for slot, st in pairs(slots) do
    if st.sp then
      summary[st.sp] = summary[st.sp] or { purePrincesses = 0, pureDrones = 0 }
      local k
      if st.role == "Princess" then
        summary[st.sp].purePrincesses = summary[st.sp].purePrincesses + st.size; k = "P:" .. st.sp
      else
        summary[st.sp].pureDrones = summary[st.sp].pureDrones + st.size; k = "D:" .. st.sp
      end
      keys[k] = keys[k] or {}
      table.insert(keys[k], { pos = loc, slot = slot })
    end
  end
  for _, list in pairs(keys) do table.sort(list, function(a, b) return a.slot < b.slot end) end
  return summary, keys
end

local legacy = setmetatable({
  scanStorageCensus = function(cfg)
    local s, k = census(store, 1)
    cfg._bankCensus, cfg._bankConvertible, cfg._bankConvertibleDrones, cfg._bankSlotsByKey = s, {}, {}, k
    return s, {}, k, {}
  end,
  cargoCensus = function()
    local c = {}
    for slot, st in pairs(cargo) do if slot ~= 1 then c[slot] = st end end
    local s, k = census(c, "cargo")
    return s, {}, k, {}
  end,
  storagePositions = function() return { STORE } end,
  censusApplyStack = function() end,
  apiaryLoadGuard = function() return apiary[1] and "queen breeding" or nil end,
  harvestSite = function() return 0 end,
  analyzeWorkingSlots = function() return 0 end,
  restockHoney = function() return true end,
  offloadSurplus = function() return 0 end,
}, { __index = L })

local navAt = { x = 0, z = 0 }
local nav = {
  getPos = function() return { x = navAt.x, z = navAt.z } end,
  gotoXZ = function(x, z) navAt = { x = x, z = z }; return true end,
  needCharge = function() return false end,
}
local function here() return (navAt.x == STORE.x and navAt.z == STORE.z) and store
  or ((navAt.x == site.x and navAt.z == site.z) and apiary) or {} end
local CACHE = rawget(_G, "RW_S1_CACHE") == true
local ic = {
  getStackInInternalSlot = function(s) return cargo[s] end,
  getInventorySize = function() return (navAt.x == STORE.x and navAt.z == STORE.z) and 125 or 12 end,
  dropIntoSlot = function(_, s)
    local inv = here()
    if inv[s] or not cargo[selected] then return false end
    inv[s], cargo[selected] = cargo[selected], nil
    return true
  end,
  getStackInSlot = function(_, s) return here()[s] end,
  suckFromSlot = function(_, s, n)
    local inv = here(); local st = inv[s]
    if not st or cargo[selected] then return false end
    local take = math.min(n, st.size)
    cargo[selected] = { name = st.name, size = take, sp = st.sp, role = st.role }
    st.size = st.size - take
    if st.size == 0 then inv[s] = nil end
    return true
  end,
}
local robotLib = {
  inventorySize = function() return 16 end,
  select = function(s) selected = s end,
  transferTo = function(to, n)
    local st = cargo[selected]
    cargo[to] = { name = st.name, size = n, sp = st.sp, role = st.role }
    st.size = st.size - n
    if st.size == 0 then cargo[selected] = nil end
    return true
  end,
}
local beekeeper = {
  swapQueen = function() swaps[#swaps + 1] = "Q:" .. tostring(cargo[selected] and cargo[selected].sp)
    apiary[1], cargo[selected] = cargo[selected], apiary[1]; return true end,
  swapDrone = function() swaps[#swaps + 1] = "D:" .. tostring(cargo[selected] and cargo[selected].sp)
    apiary[2], cargo[selected] = cargo[selected], apiary[2]; return true end,
}

local world = RW.new({
  legacy = legacy, nav = nav, config = config, ic = ic, robotLib = robotLib,
  beekeeper = beekeeper, sides = { down = 0 },
  traitmax = require("bee_traitmax"), traitCfg = require("bee_trait_config"),
  storageCache = CACHE,
  classify = CACHE and function(st)
    if not st.sp then return nil end
    return { species = st.sp, role = st.role == "Princess" and "princess" or "drone", pure = true,
             alleles = { [st.sp] = true }, size = st.size }
  end or nil,
})
print(CACHE and "-- mode: STORAGE CACHE" or "-- mode: legacy storage calls")
local ctx = Context.new(world, { config = {} })

-- --------------------------------------------------------------- run
local trace = {}
Engine.onStep = function(r) trace[#trace + 1] = r.node .. ": " .. tostring(r.status) end

local name = "Start"
while name and name ~= "Cycle" do name = Engine.step(ctx, name).next end
ctx.state.currentSite = site
name = "Mode"
local guard = 0
while name and guard < 40 do
  local r = Engine.step(ctx, name)
  name = r.next
  guard = guard + 1
  if r.node == "Enq1" or r.node == "Chk1" then break end
end
Engine.onStep = nil
for _, t in ipairs(trace) do print("   " .. t) end

local job = ctx.state.currentJob or {}
check("T7 picked a traitmax donor target", ctx.state.currentClimbTarget ~= nil,
  tostring(ctx.state.currentClimbTarget))
check("PARITY: first job is a mutate, like the live robot's log", job.type == "mutate",
  "job=" .. tostring(job.type) .. " " .. tostring(job.princess) .. "x" .. tostring(job.drone))
local pair = { [tostring(job.princess)] = true, [tostring(job.drone)] = true }
check("PARITY: the pair is Forest x Meadows", pair.Forest and pair.Meadows,
  tostring(job.princess) .. " x " .. tostring(job.drone))
check("PARITY: toward Common (the log's 'toward Common')", job.result == "Common", tostring(job.result))
check("fetch pulled one princess and the whole drone stack", (function()
  local p, d = 0, 0
  for s, st in pairs(cargo) do
    if s ~= 1 and st.role == "Princess" then p = p + st.size end
    if s ~= 1 and st.role == "Drone" then d = d + st.size end
  end
  return p == 0 and d == 63 -- one princess + one drone were loaded, 63 drones left resident
end)(), "swaps=" .. table.concat(swaps, ","))
check("enqueue loaded exactly one drone, then the princess as queen",
  #swaps == 2 and swaps[1]:sub(1, 2) == "D:" and swaps[2]:sub(1, 2) == "Q:" and apiary[2] and apiary[2].size == 1,
  table.concat(swaps, ","))
check("directionality: queen is job.princess, drone is job.drone",
  apiary[1] and apiary[1].sp == job.princess and apiary[2] and apiary[2].sp == job.drone)
check("storage reserve respected: >=1 pure princess of each species left in the chest",
  (function()
    local left = {}
    for _, st in pairs(store) do if st.role == "Princess" then left[st.sp] = (left[st.sp] or 0) + 1 end end
    return (left.Forest or 0) >= 1 and (left.Meadows or 0) >= 1
  end)())

-- ------------------------------------------------ special-condition gate
-- a mutate step that needs a condition must defer WITHOUT moving any bee
local cargoBefore, swapsBefore = 0, #swaps
for _ in pairs(cargo) do cargoBefore = cargoBefore + 1 end
local deferred
config.confirmCondition = function(conds, sub) deferred = sub .. ":" .. table.concat(conds, ";"); return false end
ctx.state.currentJob = { type = "mutate", princess = "Forest", drone = "Meadows", result = "Common" }
ctx.state.currentJobSpec = require("core.nodes.s1_parent_spec").jobParentSpec(ctx.state.currentJob)
ctx.state.climbPlan = { steps = { { result = "Common", princess = "Forest", drone = "Meadows",
                                    conditions = { "Requires biome: Forest" } } } }
local fs = world.fetchJobParents(ctx)
local es = world.enqueueBreedingJob(ctx)
local cargoAfter = 0
for _ in pairs(cargo) do cargoAfter = cargoAfter + 1 end
check("condition gate: fetch defers", fs:match("^awaiting_special_condition") ~= nil, fs)
check("condition gate: enqueue defers", es:match("^awaiting_special_condition") ~= nil, es)
check("condition gate: no bee moved, no swap", cargoAfter == cargoBefore and #swaps == swapsBefore)
check("condition gate: legacy confirmCondition hook was consulted", deferred == "Common:Requires biome: Forest",
  tostring(deferred))
ctx.state.climbPlan.steps[1].conditions = nil
check("no conditions -> the gate lets the job through", RW._conditionGate(ctx) == nil)

-- --------------------------------------- pending grow queens (in-apiary)
ctx.state.pendingGrowQueens = { site2 = "Cultivated" }
local cachedBefore = config._bankCensus.Cultivated
local cen = RW.refreshCensus(ctx)
check("a grow queen in an apiary counts as a banked pure princess",
  cen.summary.Cultivated and cen.summary.Cultivated.purePrincesses == 1)
check("...without mutating legacy's cached storage census", config._bankCensus.Cultivated == cachedBefore)
local fakeHarvest = legacy.harvestSite
legacy.harvestSite = function() return 3 end
ctx.state.currentSite = { name = "site2", x = 4, z = 1 }
world.extractInputOutputBees(ctx)
legacy.harvestSite = fakeHarvest
check("harvesting that site clears the pending queen", ctx.state.pendingGrowQueens.site2 == nil)
cen = RW.refreshCensus(ctx)
check("...and the census stops counting it", (cen.summary.Cultivated or { purePrincesses = 0 }).purePrincesses == 0)

-- ------------------------------------------------ apiary claims
-- the parity load above put "mutate toward Common" into site1
check("claims: the loaded job claims its species for site1",
  ctx.state.siteJobs and ctx.state.siteJobs.site1 and ctx.state.siteJobs.site1.species == "Common",
  ctx.state.siteJobs and ctx.state.siteJobs.site1 and tostring(ctx.state.siteJobs.site1.species))
ctx.state.currentSite = { name = "site2", x = 4, z = 1 }
world.buildSchedulerState(ctx)
check("claims: another apiary sees Common as busy", ctx.state.s1.busy and ctx.state.s1.busy.Common == true)
ctx.state.currentSite = site
world.buildSchedulerState(ctx)
check("claims: site1 doesn't block itself", ctx.state.s1.busy and ctx.state.s1.busy.Common == nil)
legacy.harvestSite = function() return 2 end
world.extractInputOutputBees(ctx)
legacy.harvestSite = fakeHarvest
check("claims: harvesting site1 releases its claim", ctx.state.siteJobs.site1 == nil)
-- a job whose fetch failed this round is skipped by the next apiary too
ctx.state.failedThisRound = { Diligent = true }
world.buildSchedulerState(ctx)
check("claims: a species whose fetch failed this round is busy", ctx.state.s1.busy.Diligent == true)
ctx.state.failedThisRound = nil

-- ------------------------------------------------ lookahead (spare capacity)
-- user, 2026-11-30 (Sherlock: 3 of 5 apiaries idle on a Forest x Meadows
-- climb, Marshy unbred): "if spare capacity, then breed up" -- but the
-- priority climb's species stay its own.
if not CACHE then
  store[13] = bee("Marshy", "Princess")
  store[14] = bee("Marshy", "Drone", 2)
  config._bankCensus = nil -- rescan the chest
  local savedPlan, savedTarget = ctx.state.traitmaxPlan, ctx.state.currentClimbTarget
  ctx.state.traitmaxPlan = nil
  config.climbListData = { targets = { { species = "Derpious" } }, steps = {} } -- Marshy x Cultivated
  ctx.state.siteJobs = { site1 = { type = "mutate", species = "Common" } }
  ctx.state.currentSite = { name = "site2", x = 4, z = 1 }
  ctx.state.currentClimbTarget = "Common"
  world.buildSchedulerState(ctx)
  local r = Engine.step(ctx, "c4")
  local j = ctx.state.currentJob or {}
  check("lookahead: an idle apiary grows the next tree's base (Marshy)",
    j.type == "grow" and j.species == "Marshy" and j.lookahead == "Derpious",
    tostring(r.status))
  check("lookahead: c4 says so", tostring(r.status):find("LOOKAHEAD Derpious", 1, true) ~= nil, tostring(r.status))
  check("lookahead: the fetch/load read the lookahead tree's plan",
    ctx.state.s1 and ctx.state.s1.target == "Derpious", ctx.state.s1 and tostring(ctx.state.s1.target))
  -- priority bees take priority: a species of the current target's tree is
  -- never lookahead's, even with the apiary otherwise idle
  ctx.state.currentClimbTarget = "Derpious"
  ctx.state.siteJobs = { site1 = { type = "grow", species = "Marshy" } }
  world.buildSchedulerState(ctx)
  local job2 = world.lookaheadJob(ctx)
  check("lookahead: never the current target's own tree", job2 == nil,
    job2 and (tostring(job2.type) .. " " .. tostring(job2.species or job2.result)))
  -- Marshy's bank full: the next Derpious job would spend the priority tree's
  -- Forest x Meadows -> Common (or a Cultivated drone) -> lookahead stands down
  ctx.state.currentClimbTarget = "Cultivated"
  config.climbListData = { targets = { { species = "Derpious" } }, steps = {} }
  ctx.state.siteJobs = { site1 = { type = "mutate", species = "Common" } }
  store[14].size = 30
  config._bankCensus = nil
  world.buildSchedulerState(ctx)
  local job3 = world.lookaheadJob(ctx)
  check("lookahead: never spends a priority-tree parent", job3 == nil,
    job3 and (tostring(job3.type) .. " " .. tostring(job3.princess or job3.species) .. "x" .. tostring(job3.drone)))
  -- no list, no plan: nothing to look ahead to
  config.climbListData = nil
  ctx.state.currentClimbTarget = "Common"
  world.buildSchedulerState(ctx)
  check("lookahead: nothing listed -> no lookahead job", world.lookaheadJob(ctx) == nil)
  ctx.state.traitmaxPlan, ctx.state.currentClimbTarget = savedPlan, savedTarget
  ctx.state.siteJobs = nil
end

if CACHE then
  local st = RW._storage(ctx)
  check("cache mode: one full chest read at Scan, then only targeted reads",
    st and st.stats.rescans == 0 and st.stats.reads <= 125 + 10, st and tostring(st.stats.reads))
  check("cache mode: the map tracks the fetch (chest no longer shows the pulled princess)",
    st and (function()
      local n = 0
      for _, v in pairs(st.stores[1].slots) do if v and v.role == "Princess" then n = n + 1 end end
      local real = 0
      for _, v in pairs(store) do if v.role == "Princess" then real = real + 1 end end
      return n == real
    end)())
end
print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)

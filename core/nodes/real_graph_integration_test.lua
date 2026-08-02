--[[
  real_graph_integration_test.lua — INTEGRATION test: the REAL mutation
  graph (core/nodes/mutation_graph_core.lua) wired into
  sim/world/fake_world.lua's R8/T7/Reach/c0, driven through the full
  climb loop via Engine.step. Confirms fake_world's opt-in `mutationGraph`
  path (not the fixed-list fallback every other test uses) produces
  correct real AND-OR-fixpoint-backed decisions: shallowest-first rainbow
  targets, real donor-set traitmax planning, and a real topologically-
  ordered breeding plan feeding S1's scheduler.

  Run: lua core/nodes/real_graph_integration_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")
local MG = require("core.nodes.mutation_graph_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function freshGraph()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.init_scan", "core.nodes.visit", "core.nodes.mode",
                          "core.nodes.s1", "core.nodes.s2" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.init_scan")
  require("core.nodes.visit")
  require("core.nodes.mode")
  require("core.nodes.s1")
  require("core.nodes.s2")
end

local function runToRest(ctx, startName, maxSteps)
  local name = startName
  local lastResult
  for _ = 1, (maxSteps or 200) do
    lastResult = Engine.step(ctx, name)
    if not lastResult.next then break end
    name = lastResult.next
  end
  return lastResult
end

-- Same synthetic tree rainbow_core_test.lua uses:
--   Forest x Wintry -> Common
--   Common x Forest -> Cultivated
--   Common x Cultivated -> Noble
--   Forest x Meadows -> Sib
-- Leaves: Forest, Wintry, Meadows.
local function synthGraph()
  return MG.build({
    { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 15 },
    { allele1 = "Common", allele2 = "Forest", result = "Cultivated", chance = 12 },
    { allele1 = "Common", allele2 = "Cultivated", result = "Noble", chance = 10 },
    { allele1 = "Forest", allele2 = "Meadows", result = "Sib", chance = 15 },
  })
end

-- ---- Scenario: R8 (rainbow) picks the REAL shallowest-unbanked target
--      (Common, 1 step), not just alphabetically-lowest among a fixed list. ----

do
  freshGraph()
  local graph = synthGraph()
  local world = FakeWorld.newBackend({ mutationGraph = graph })
  -- Seed owned base leaves as pure stock (Forest/Wintry/Meadows).
  world._fake.pureCensus.Forest = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Wintry = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Meadows = { purePrincesses = 1, pureDrones = 1 }

  local ctx = Context.new(world, {
    currentSite = { mode = "rainbow" },
    bank = {},
    config = {},
  })

  local r = Engine.step(ctx, "Mode")
  check("R8 uses the real graph to pick the shallowest target (Common, tie-break)",
    ctx.state.target == "Common", "target=" .. tostring(ctx.state.target))
  check("Mode dispatched to R8", r.node == "R8")
end

-- ---- Scenario: R8 reports rainbow_complete once every REAL reachable
--      target is banked (not just the ones in a fixed list). ----

do
  freshGraph()
  local graph = synthGraph()
  local world = FakeWorld.newBackend({ mutationGraph = graph })
  world._fake.pureCensus.Forest = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Wintry = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Meadows = { purePrincesses = 1, pureDrones = 1 }

  local ctx = Context.new(world, {
    currentSite = { mode = "rainbow" },
    bank = {
      Common = { purePrincesses = 1, pureDrones = 8 },
      Cultivated = { purePrincesses = 1, pureDrones = 8 },
      Noble = { purePrincesses = 1, pureDrones = 8 },
      Sib = { purePrincesses = 1, pureDrones = 8 },
    },
    config = {},
  })

  local r = Engine.step(ctx, "Mode")
  check("R8 reports rainbow_complete when every real target is banked", r.status == "rainbow_complete")
end

-- ---- Scenario: Reach (getAllReachableSpecies) uses the real reachability
--      computation -- Sib is excluded if Meadows isn't owned. ----

do
  freshGraph()
  local graph = synthGraph()
  local world = FakeWorld.newBackend({ mutationGraph = graph })
  world._fake.pureCensus.Forest = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Wintry = { purePrincesses = 1, pureDrones = 1 }
  -- Meadows NOT owned -> Sib should be unreachable.

  local ctx = Context.new(world, {
    currentSite = { mode = "traitmax" },
    bank = { Perfect = { purePrincesses = 1, pureDrones = 8 } }, -- T11 sees this as banked -> Reach
    config = { perfectSpecies = "Perfect" },
  })

  local r = Engine.step(ctx, "Mode")
  check("Reach ran via the real graph", r.node == "Reach")
  check("real reachability includes Common/Cultivated/Noble", ctx.state.reachable.Common and
    ctx.state.reachable.Cultivated and ctx.state.reachable.Noble)
  check("real reachability EXCLUDES Sib (Meadows not owned)", ctx.state.reachable.Sib == nil)
end

-- ---- Scenario: T7 (traitmax) computes a real donor set and picks the
--      next unbanked donor to climb toward. ----

do
  freshGraph()
  local graph = synthGraph()
  local world = FakeWorld.newBackend({
    mutationGraph = graph,
    traitmaxTemplates = {
      Common = { size = "good" },
      Sib = { speed = "good" },
    },
    traitmaxTraitList = { "size", "speed" },
    traitmaxIsGood = function(_, v) return v == "good" end,
  })
  world._fake.pureCensus.Forest = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Wintry = { purePrincesses = 1, pureDrones = 1 }
  world._fake.pureCensus.Meadows = { purePrincesses = 1, pureDrones = 1 }

  local ctx = Context.new(world, {
    currentSite = { mode = "traitmax" },
    bank = {}, -- perfectSpecies (whatever T11 checks) not banked -> T7 runs
    config = { perfectSpecies = "MaxBee" },
  })

  local r = Engine.step(ctx, "Mode")
  check("T7 ran (traitmax not yet banked)", r.node == "T7")
  check("T7 computed a real donor plan covering size+speed",
    ctx.state.traitmaxPlan ~= nil and ctx.state.traitmaxPlan.donorSet.Common and ctx.state.traitmaxPlan.donorSet.Sib)
  check("T7 picked a real donor to climb toward next", ctx.state.climbSteps[1] == "Common" or ctx.state.climbSteps[1] == "Sib")
end

-- ---- Scenario: c0 (buildSchedulerState) computes a REAL topologically-
--      ordered breeding plan for the climb target, and S1's scheduler
--      correctly walks it (base-phase then Phase 2), all the way to a
--      real mutate job -- end-to-end through the whole climb loop. ----

do
  freshGraph()
  local graph = synthGraph()
  local world = FakeWorld.newBackend({ mutationGraph = graph })
  -- Stock Forest/Wintry to surplus so Phase 1 (base banks) is satisfied
  -- and c4 (Phase 2, mutate Common) is what actually gets exercised --
  -- same setup shape s1_integration_test.lua uses, but now backed by a
  -- REAL planBreedingTree instead of hand-seeded world.breedingSteps.
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
    [2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, size = 64, analyzed = true },
  }
  world._fake.workingSlotsByKey = {
    ["P:Forest"] = { { pos = "working", stack = world._fake.storageSlots[workingKey][1], slot = 1 } },
    ["D:Wintry"] = { { pos = "working", stack = world._fake.storageSlots[workingKey][2], slot = 2 } },
  }

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result = runToRest(ctx, "Mode", 200)

  check("rainbow picked Common (real shallowest target)", ctx.state.target == "Common")
  check("c0 computed a REAL breeding plan (topological steps for Common)",
    ctx.state.climbPlan ~= nil and #ctx.state.climbPlan.steps == 1)
  check("real plan's one step is Forest x Wintry -> Common",
    ctx.state.climbPlan.steps[1].princess == "Forest" and
    ctx.state.climbPlan.steps[1].drone == "Wintry" and
    ctx.state.climbPlan.steps[1].result == "Common")
  check("S1 walked the real plan to a mutate job for Common",
    ctx.state.currentJob ~= nil and ctx.state.currentJob.type == "mutate" and
    ctx.state.currentJob.result == "Common")
  check("job's parents match the real graph's recipe (Forest x Wintry)",
    ctx.state.currentJob.princess == "Forest" and ctx.state.currentJob.drone == "Wintry")
  check("real fetch trip succeeded (cache hit, parents found in the working store)",
    ctx.state.parentsReady == true)
end

print()
if failures == 0 then
  print("All real-graph integration tests passed.")
else
  print(failures .. " real-graph integration test(s) FAILED.")
  os.exit(1)
end

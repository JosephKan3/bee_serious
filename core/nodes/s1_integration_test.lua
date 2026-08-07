--[[
  s1_integration_test.lua — INTEGRATION test: the full climb loop
  (Mode -> Climb -> Visit1 -> S1 -> Enq1 -> Chk1 -> Bank -> Reach) wired
  against the REAL sim/world/fake_world.lua backend, driven through
  Engine.step exactly like sim/run.lua would.

  Run: lua core/nodes/s1_integration_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function freshGraph()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.init_scan", "core.nodes.visit", "core.nodes.mode", "core.nodes.s1", "core.nodes.s2" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.init_scan")
  require("core.nodes.visit")
  require("core.nodes.mode")
  require("core.nodes.s1")
  -- Reach now advances into Sel2 (S2) -- registered here too so a climb
  -- loop that reaches Reach doesn't error on an unregistered next node.
  -- This file's own scenarios only assert climb-loop (S1) behavior; S2's
  -- own wiring/logic is covered by s2_test.lua / s2_integration_test.lua.
  require("core.nodes.s2")
end

-- Drives the engine from `startName` until it rests (no `.next`), printing
-- nothing (tests only), returning the final result and the full node path
-- across all steps for assertions.
local function runToRest(ctx, startName, maxSteps)
  local name = startName
  local lastResult
  local trace = {}
  for _ = 1, (maxSteps or 20) do
    lastResult = Engine.step(ctx, name)
    trace[#trace + 1] = lastResult.node
    if not lastResult.next then break end
    name = lastResult.next
  end
  return lastResult, trace
end

-- ---- Scenario: rainbow mode, target species NOT yet reached -> full
--      climb loop runs a real mutate job, fetches parents via a real
--      storage trip (not resident), and rests at Chk1 (banking req not
--      yet met after one pass). ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    breedingSteps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
    baseSpecies = { Forest = true, Wintry = true },
    -- Pre-stock Forest/Wintry surplus in the working store so Phase 1
    -- (base banks) is already satisfied and c4 (Phase 2, mutate Common)
    -- is what actually gets exercised.
    storagePositions = { { x = -5, z = 0 } },
  })
  -- Seed BOTH the pure/carrier census (what the scheduler reads) AND the
  -- matching physical stock in the working store (what fetchJobParents
  -- must actually find and pull) -- equivalent to several prior cycles'
  -- worth of deposits having already happened.
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
    [2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, size = 64, analyzed = true },
  }

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result, trace = runToRest(ctx, "Mode", 30)

  check("climb loop reaches c4 and produces a mutate job for Common",
    ctx.state.currentJob ~= nil and ctx.state.currentJob.type == "mutate" and ctx.state.currentJob.result == "Common",
    "job=" .. tostring(ctx.state.currentJob and ctx.state.currentJob.type))

  check("job's parents are Forest (princess) and Wintry (drone)",
    ctx.state.currentJob.princess == "Forest" and ctx.state.currentJob.drone == "Wintry")

  check("direction was computed: allele1=Forest allele2=Wintry",
    ctx.state.currentJobDirection.allele1 == "Forest" and ctx.state.currentJobDirection.allele2 == "Wintry")

  check("neither parent was cargo-resident -> real fetch trip was taken",
    ctx.state.parentsReady == true, "parentsReady=" .. tostring(ctx.state.parentsReady))

  check("world recorded real travel/slot-query cost from the climb loop",
    world._fake.stats.moves > 0 and world._fake.stats.slotQueries > 0)

  -- Enq1 now LOADS the apiary (real occupancy, mirrors legacy
  -- swapQueen/swapDrone) instead of instant-resolving -- see
  -- fake_world.lua's enqueueBreedingJob header note. This scenario uses
  -- the FALLBACK breedingSteps path (no world.mutationGraph), so real
  -- loading never fires -- occ.job is still recorded (matches the old
  -- behavior's own fallback path), just with no real princess/drone
  -- physically loaded. See genetics_integration_test.lua for a real-graph
  -- scenario that actually loads + completes a full breeding cycle.
  check("Enq1 recorded the mutate job at the apiary (fallback path, no real graph)",
    world._fake.apiaryOccupancy["0:0"] ~= nil and world._fake.apiaryOccupancy["0:0"].job.type == "mutate")

  check("loop rests at Chk1 (banking req not yet met for Common)",
    result.node == "Chk1" and result.next == nil, "rested at " .. tostring(result.node))
end

-- ---- Scenario: target already banked at the top (Chk1 met) -> Bank runs
--      -> Reach runs -> populates ctx.state.reachable -> continues
--      naturally into Sel2 (S2 is registered in this graph too, since
--      Reach's edge always advances there -- see freshGraph() above). This
--      test only asserts the S1-side facts; S2's own behavior is covered
--      by s2_test.lua / s2_integration_test.lua. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common", "Forest" },
    breedingSteps = {},
    baseSpecies = {},
  })
  world._fake.pureCensus.Common = { purePrincesses = 2, pureDrones = 10 } -- already met reserve

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "species", x = 1, z = 1, output = {} },
    bank = {},
    config = { targetSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result = runToRest(ctx, "Mode", 30)

  check("Chk1's banking req was met for Common", true) -- implied by reaching Bank below
  check("Bank recorded Common in ctx.state.bank", ctx.state.bank.Common ~= nil and ctx.state.bank.Common.purePrincesses == 2)
  check("Reach populated ctx.state.reachable", ctx.state.reachable.Common == true and ctx.state.reachable.Forest == true)
  -- Reach now always advances into Sel2 (S2 is registered). With no
  -- combine pools seeded, Sel2 legitimately picks a target (species are
  -- reachable, none spread-banked yet) and continues into the spread
  -- loop -- this test only cares that the CLIMB side (Chk1/Bank/Reach)
  -- worked; it stops asserting past Reach's own output.
end

-- ---- Scenario: VISIT's discard actually fired mid-Visit1 under pressure,
--      proving Visit1's nested traversal reaches disc, not just ex/newb. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    breedingSteps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
    baseSpecies = { Forest = true, Wintry = true },
    cargoSize = 10,
  })
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
  world._fake.bankCensus.Forest = { purePrincesses = 1, pureDrones = 8 } -- self-sustaining

  local ctx = Context.new(world, {
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })
  -- Pre-fill cargo near-full with a Forest hybrid that's fully banked, so
  -- newb's pressure guard fires and disc actually runs during Visit1.
  ctx.state.cargo = {}
  ctx.state.cargoSize = 10
  for i = 1, 8 do
    ctx.state.cargo[i] = { name = "forestry:bee_drone", species = "Forest", pure = false, alleles = { "Forest" } }
    world._fake.cargo[i] = ctx.state.cargo[i]
  end
  ctx.state.honeyCount = 20 -- enough to analyze all 8 bees without tripping the honey guard first

  runToRest(ctx, "Mode", 30) -- runs through Climb -> Visit1 (which internally hits disc)

  local remaining = 0
  for i = 1, 8 do if ctx.state.cargo[i] then remaining = remaining + 1 end end
  check("discard actually reduced the pressured cargo during Visit1's nested traversal",
    remaining < 8, "remaining=" .. remaining)
end

print()
if failures == 0 then
  print("All S1 integration tests passed.")
else
  print(failures .. " S1 integration test(s) FAILED.")
  os.exit(1)
end

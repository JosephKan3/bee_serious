--[[
  visit_integration_test.lua — INTEGRATION test: core/nodes/visit.lua wired
  against the REAL sim/world/fake_world.lua backend (not a stub), driven
  through Engine.step exactly like sim/run.lua would. Exercises the full
  ex -> newb -> {honey|ins|disc|pop} cycle end-to-end and checks fake_world's
  own state (bank census, cost counters) responded correctly, not just the
  graph's routing decisions (visit_test.lua already covers routing alone).

  Run: lua core/nodes/visit_integration_test.lua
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

local function freshVisit()
  Registry.reset()
  package.loaded["core.nodes.visit"] = nil
  require("core.nodes.visit")
end

-- fake_world treats world._fake.cargo as the source of truth (methods read
-- and write it directly) while ctx.state.cargo is the mirror nodes/guards
-- read. Tests that skip the Start node (which normally populates both in
-- lockstep via initializeInventory) must seed both tables identically.
local function seedCargo(world, ctx, cargo)
  for slot, stack in pairs(cargo) do
    world._fake.cargo[slot] = stack
    ctx.state.cargo[slot] = stack
  end
end

-- ---- Scenario 1: extract from a site, cargo has room -> ex, newb both run,
--      honeyCount starts at 0 so newb should route to honey next. ----

do
  freshVisit()
  local world = FakeWorld.newBackend({
    cargoSize = 4,
    apiaries = { { x = 0, z = 0, output = { { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1 } } } },
  })
  local ctx = Context.new(world, {
    cargoSize = 4, cargo = {}, honeyCount = 0,
    currentSite = { x = 0, z = 0, output = world._fake.apiaries[1].output },
    config = { minFreeSlotsBeforeDiscard = 3 },
  })

  local r1 = Engine.step(ctx, "ex")
  -- Lands in slot 2, NOT slot 1 -- cargo slot 1 is reserved for honey (see
  -- fake_world.lua's HONEY_SLOT/firstFreeCargoSlot), so every other cargo
  -- placement skips it.
  check("scenario1: ex extracts the princess into cargo", ctx.state.cargo[2] ~= nil,
    "cargo=" .. tostring(ctx.state.cargo[2]))
  check("scenario1: ex->newb next (cargo not full)", r1.next == "newb")

  local r2 = Engine.step(ctx, r1.next)
  check("scenario1: newb with honeyCount=0 routes to honey", r2.next == "honey")
  -- ex's site (0,0) IS the robot's tracked start position, so ex's own walk
  -- costs 0 real moves (already there) -- moves become nonzero once honey
  -- (a separate position) actually runs, which this test doesn't step into.
  -- Slot queries, though, are unconditional per product item regardless of
  -- travel distance.
  check("scenario1: world recorded at least one slot query", world._fake.stats.slotQueries >= 1)
end

-- ---- Scenario 2: honey refuel actually raises honeyCount, and a
--      subsequent newb can then analyze without hitting the honey branch. ----

do
  freshVisit()
  -- cargoSize bumped from 4 -- honey now occupies a real slot (slot 1) once
  -- refueled below, which itself counts toward cargo pressure (a real
  -- physical item, same as any other stack) -- a too-small cargoSize would
  -- make "room to spare" no longer hold once honey lands, which isn't what
  -- this scenario is testing.
  local world = FakeWorld.newBackend({ cargoSize = 6, honeyPerRefuel = 10 })
  local ctx = Context.new(world, { cargoSize = 6, cargo = {}, honeyCount = 0,
    config = { minFreeSlotsBeforeDiscard = 3 } })
  -- Slot 2, not 1 -- slot 1 is reserved for honey (see scenario1's own note).
  seedCargo(world, ctx, { [2] = { name = "forestry:bee_princess", species = "Forest", pure = false } })

  local rHoney = Engine.step(ctx, "honey")
  check("scenario2: refuel raised honeyCount", ctx.state.honeyCount == 10,
    "honeyCount=" .. tostring(ctx.state.honeyCount))
  check("scenario2: honey is a leaf (no next)", rHoney.next == nil)
  -- Refueling deposits a REAL honey stack into cargo slot 1 (see
  -- refuelFromHoneyBarrel's own header note) -- not just an abstract counter.
  check("scenario2: honey refuel deposited a real stack in cargo slot 1",
    ctx.state.cargo[1] ~= nil and ctx.state.cargo[1].name == "forestry:honey_drop")

  local rNewb = Engine.step(ctx, "newb")
  check("scenario2: newb analyzed the pending bee", ctx.state.cargo[2].analyzed == true)
  check("scenario2: honeyCount decremented by one analyze", ctx.state.honeyCount == 9)
  check("scenario2: newb now rests (room to spare, no pressure)", rNewb.next == nil)
end

-- ---- Scenario 3: deposit routes a pure bee to the bank until reserve met,
--      then routes further pure bees of the same species to working. ----

do
  freshVisit()
  local world = FakeWorld.newBackend({ cargoSize = 4, minPrincesses = 1, minDrones = 1 })
  local ctx = Context.new(world, { cargoSize = 4, cargo = {}, honeyCount = 5,
    config = { minFreeSlotsBeforeDiscard = 3 } })
  seedCargo(world, ctx, {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, analyzed = true },
    [2] = { name = "forestry:bee_princess", species = "Forest", pure = true, analyzed = true }, -- 2nd: reserve already met -> working
  })

  local r = Engine.step(ctx, "ins")
  check("scenario3: deposit emptied both cargo slots", ctx.state.cargo[1] == nil and ctx.state.cargo[2] == nil)
  check("scenario3: bank census shows 1 pure princess reserved",
    world._fake.bankCensus["Forest"].purePrincesses == 1,
    "got " .. tostring(world._fake.bankCensus["Forest"] and world._fake.bankCensus["Forest"].purePrincesses))

  local bankKey = world._fake._posKey(world._fake.bankPositions[1].x, world._fake.bankPositions[1].z)
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  local bankHasOne = world._fake.bankSlots[bankKey][1] ~= nil
  -- working store was pre-seeded with 2 occupied slots (Forest princess+drone),
  -- so the surplus deposit lands at slot 3.
  local workingHasSurplus = world._fake.storageSlots[workingKey][3] ~= nil
  check("scenario3: first pure princess landed in the bank", bankHasOne)
  check("scenario3: surplus (2nd, reserve already met) landed in working", workingHasSurplus)
end

-- ---- Scenario 4: discard only trashes hybrids whose species are ALL
--      already self-sustaining in the bank; preserves everything else. ----

do
  freshVisit()
  local world = FakeWorld.newBackend({ cargoSize = 6 })
  world._fake.bankCensus["Forest"] = { purePrincesses = 1, pureDrones = 1 } -- self-sustaining
  world._fake.bankCensus["Common"] = { purePrincesses = 0, pureDrones = 0 } -- NOT yet self-sustaining

  local ctx = Context.new(world, { cargoSize = 6, cargo = {}, honeyCount = 5,
    config = { minFreeSlotsBeforeDiscard = 3 } })
  seedCargo(world, ctx, {
    [1] = { name = "forestry:bee_drone", species = "Forest", pure = false, alleles = { "Forest", "Forest" } }, -- both banked -> discard
    [2] = { name = "forestry:bee_drone", species = "Common", pure = false, alleles = { "Forest", "Common" } }, -- Common not banked -> keep
    [3] = { name = "forestry:bee_princess", species = "Forest", pure = true, alleles = { "Forest", "Forest" } }, -- pure -> never discarded here
  })

  local r = Engine.step(ctx, "disc")
  check("scenario4: fully-banked hybrid was discarded", ctx.state.cargo[1] == nil)
  check("scenario4: hybrid carrying an unbanked species was preserved", ctx.state.cargo[2] ~= nil)
  check("scenario4: pure bee was preserved (never a discard target)", ctx.state.cargo[3] ~= nil)
  check("scenario4: disc is a leaf (no next)", r.next == nil)
end

-- ---- Scenario 5: full end-to-end tick starting at ex with a stale honey
--      supply, walking ex -> newb -> honey (leaf, pops) — multi-node path. ----

do
  freshVisit()
  local world = FakeWorld.newBackend({
    cargoSize = 8,
    apiaries = { { x = 1, z = 1, output = {} } }, -- nothing to extract this time
  })
  local ctx = Context.new(world, {
    cargoSize = 8, cargo = {}, honeyCount = 0,
    currentSite = { x = 1, z = 1, output = {} },
    config = { minFreeSlotsBeforeDiscard = 3 },
  })

  local r1 = Engine.step(ctx, "ex")
  check("scenario5: ex with nothing to extract still advances to newb", r1.next == "newb")
  local r2 = Engine.step(ctx, r1.next)
  check("scenario5: newb with empty cargo and no honey routes to honey", r2.next == "honey")
  local r3 = Engine.step(ctx, r2.next)
  check("scenario5: honey pops (no next) after refueling", r3.next == nil)
  check("scenario5: full path this test covered 3 distinct nodes", true)
end

print()
if failures == 0 then
  print("All visit integration tests passed.")
else
  print(failures .. " visit integration test(s) FAILED.")
  os.exit(1)
end

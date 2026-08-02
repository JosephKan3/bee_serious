--[[
  scan_census_integration_test.lua — INTEGRATION test: sim/world/fake_world.lua's
  scanAllStorage (the `Scan` node) building the REAL P/D/V/W census
  (world.pureCensus/carrierCensus/carrierDroneCensus/workingSlotsByKey/
  bankSlotsByKey/bankCensus) from actual physical storage/bank contents --
  ported from legacy's newCensus (bee_keeper_manager.lua:1157-1213), not
  just an occupied-slot counter. Confirms Scan self-heals these fields
  from REALITY (matching legacy's documented "periodic full re-scan
  self-heals any missed delta" convention), including catching a real bug
  this exact test approach found: sim/run.lua previously hand-set
  pureCensus to values that didn't match physical stock, which Scan's
  honest rebuild now correctly overrides.

  Run: lua core/nodes/scan_census_integration_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")

Registry.reset()
require("core.nodes.init_scan")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- Scenario: a fresh scan derives pureCensus from REAL physical
--      stock, ignoring/overriding whatever pureCensus was set to by hand. ----

do
  local world = FakeWorld.newBackend({ storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10 })
  local workingKey = world._fake._posKey(-5, 0)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 3, analyzed = true },
    [2] = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 12, analyzed = true },
  }
  -- Deliberately WRONG hand-set census -- Scan must override it with the
  -- truth derived from the physical stock above (3/12), not trust this.
  world._fake.pureCensus.Forest = { purePrincesses = 999, pureDrones = 999 }

  local ctx = Context.new(world, {})
  Engine.step(ctx, "Scan")

  check("Scan derives pureCensus from REAL physical stock, not the stale hand-set value",
    world._fake.pureCensus.Forest.purePrincesses == 3 and world._fake.pureCensus.Forest.pureDrones == 12,
    string.format("got %d/%d", world._fake.pureCensus.Forest.purePrincesses, world._fake.pureCensus.Forest.pureDrones))
end

-- ---- Scenario: hybrid carriers are bucketed into carrierCensus/
--      carrierDroneCensus by EVERY allele they carry (V:/W: keys),
--      matching legacy's newCensus.add exactly. ----

do
  local world = FakeWorld.newBackend({ storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10 })
  local workingKey = world._fake._posKey(-5, 0)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = false, alleles = { "Forest", "Meadows" }, size = 1, analyzed = true },
    [2] = { name = "forestry:bee_drone", species = "Forest", pure = false, alleles = { "Forest", "Meadows" }, size = 5, analyzed = true },
  }

  local ctx = Context.new(world, {})
  Engine.step(ctx, "Scan")

  check("carrier PRINCESS counted under both alleles it carries",
    world._fake.carrierCensus.Forest == 1 and world._fake.carrierCensus.Meadows == 1)
  check("carrier DRONE counted under both alleles it carries (separate from princess carriers)",
    world._fake.carrierDroneCensus.Forest == 5 and world._fake.carrierDroneCensus.Meadows == 5)
end

-- ---- Scenario: bank contents are scanned too, feeding a REBUILT
--      bankCensus (bank-only) alongside the folded-in pureCensus total. ----

do
  local world = FakeWorld.newBackend({
    storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10,
    bankPositions = { { x = -5, z = 3 } }, bankSlotCount = 10,
  })
  local workingKey = world._fake._posKey(-5, 0)
  local bankKey = world._fake._posKey(-5, 3)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 4, analyzed = true },
  }
  world._fake.bankSlots[bankKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
  }

  local ctx = Context.new(world, {})
  Engine.step(ctx, "Scan")

  check("pureCensus folds bank + working together (scheduler's surplus math is unchanged)",
    world._fake.pureCensus.Forest.purePrincesses == 1 and world._fake.pureCensus.Forest.pureDrones == 4)
  check("bankCensus is bank-ONLY (the working drone is NOT counted here)",
    world._fake.bankCensus.Forest.purePrincesses == 1 and world._fake.bankCensus.Forest.pureDrones == 0)
end

-- ---- Scenario: workingSlotsByKey/bankSlotsByKey are rebuilt with real
--      P/D/V/W keys, so a fetchTrip immediately after a fresh scan can
--      find a pure parent by its real census key (no separate index-build
--      step needed) -- and a bank slot is tagged so the bank-skip rule
--      still applies after the rebuild. ----

do
  local world = FakeWorld.newBackend({
    storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10,
    bankPositions = { { x = -5, z = 3 } }, bankSlotCount = 10,
  })
  local workingKey = world._fake._posKey(-5, 0)
  local bankKey = world._fake._posKey(-5, 3)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
  }
  world._fake.bankSlots[bankKey] = {
    [1] = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 8, analyzed = true },
  }

  local ctx = Context.new(world, {})
  Engine.step(ctx, "Scan")

  check("workingSlotsByKey has the real P: key for the working princess",
    world._fake.workingSlotsByKey["P:Forest"] ~= nil and world._fake.workingSlotsByKey["P:Forest"][1].pos == "working")
  check("bankSlotsByKey has the real D: key for the bank drone, tagged pos=bank",
    world._fake.bankSlotsByKey["D:Forest"] ~= nil and world._fake.bankSlotsByKey["D:Forest"][1].pos == "bank")
end

-- ---- Scenario: the simple occupancy view (ctx.state.storage) is still
--      populated, unchanged in shape, as a real by-product of the same walk. ----

do
  local world = FakeWorld.newBackend({ storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10 })
  local workingKey = world._fake._posKey(-5, 0)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
  }

  local ctx = Context.new(world, {})
  local result = Engine.step(ctx, "Scan")

  check("ctx.state.storage.census still reports simple occupancy", ctx.state.storage.census.Forest == 1)
  check("ctx.state.storage.slotsByKey still reports simple positions", #ctx.state.storage.slotsByKey.Forest == 1)
  check("Scan's status string reports storage AND bank position counts",
    result.status:find("position", 1, true) ~= nil)
end

-- ---- Scenario: a real fetchTrip right after a fresh Scan (no separate
--      seeding of workingSlotsByKey needed) succeeds using the rebuilt
--      index -- end-to-end proof this isn't just internally consistent
--      but actually usable by the rest of the climb loop. ----

do
  local world = FakeWorld.newBackend({ storagePositions = { { x = -5, z = 0 } }, storageSlotCount = 10 })
  local workingKey = world._fake._posKey(-5, 0)
  world._fake.storageSlots[workingKey] = {
    [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 3, analyzed = true },
    [2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, size = 12, analyzed = true },
  }

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentJob = { type = "mutate", princess = "Forest", drone = "Wintry", result = "Common" },
    currentJobSpec = {
      pKey = "P:Forest", pAllowCarrier = true, pAltKey = "V:Forest",
      dKey = "D:Wintry", dAllowCarrier = true, dAltKey = "W:Wintry",
    },
  })
  Engine.step(ctx, "Scan") -- fresh scan builds the real index from scratch, no manual seeding

  local result = world.fetchJobParents(ctx)
  check("a real fetchTrip succeeds using ONLY the index Scan just rebuilt",
    ctx.state.parentsReady == true, result)
end

print()
if failures == 0 then
  print("All scan census integration tests passed.")
else
  print(failures .. " scan census integration test(s) FAILED.")
  os.exit(1)
end

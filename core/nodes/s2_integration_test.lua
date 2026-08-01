--[[
  s2_integration_test.lua — INTEGRATION test: the full spread loop
  (Reach -> Sel2 -> Visit2 -> S2 -> Enq2 -> Chk2 -> Cross2/leaf) wired
  against the REAL sim/world/fake_world.lua backend, driven through
  Engine.step exactly like sim/run.lua would.

  Run: lua core/nodes/s2_integration_test.lua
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
  require("core.nodes.s2")
end

local function runToRest(ctx, startName, maxSteps)
  local name = startName
  local lastResult
  for _ = 1, (maxSteps or 20) do
    lastResult = Engine.step(ctx, name)
    if not lastResult.next then break end
    name = lastResult.next
  end
  return lastResult
end

local function bee(isPrincess, spA, spB, sizeA, sizeB)
  return {
    _princess = isPrincess,
    species = { active = spA, inactive = spB },
    size = { active = sizeA, inactive = sizeB },
  }
end

-- ---- Scenario: spread target "Common" not yet perfected -> full loop
--      runs q1-q5, selects INTRODUCE (no carrier has the good allele yet),
--      rests at Chk2 (not banked after one imprint step). ----

do
  freshGraph()
  local xCarrierPrincess = bee(true, "Common", "Y", "bad", "bad")
  local xCarrierDroneNoAllele = bee(false, "Common", "Y", "bad", "bad")
  local donorDrone = bee(false, "Z", "W", "good", "good")

  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = { Common = { xCarrierPrincess, xCarrierDroneNoAllele, donorDrone } },
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } }, -- T11 sees this as already banked -> Reach
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result = runToRest(ctx, "Mode", 30)

  check("spread target selected is Common", ctx.state.currentSpreadTarget == "Common")
  check("workingTrait computed as 'size' (stage 0, first trait)", ctx.state.workingTrait == "size")
  check("princess selection preferred the X-carrier", ctx.state.imprintPrincess == xCarrierPrincess)
  check("q3 found no carrier with the good allele -> INTRODUCE", ctx.state.imprintDrone == donorDrone,
    "picked=" .. tostring(ctx.state.imprintDrone))
  check("Enq2 recorded the pairing at the apiary",
    world._fake.apiarySlots["0:0"] ~= nil)
  check("loop rests at Chk2 (target not yet fully perfected)",
    result.node == "Chk2" and result.next == nil, "rested at " .. tostring(result.node))
end

-- ---- Scenario: an X-carrier ALREADY has the working good allele ->
--      HOMOZYGIZE picks the carrier, not the foreign donor. ----

do
  freshGraph()
  local xCarrierPrincess = bee(true, "Common", "Y", "bad", "bad")
  local xCarrierDroneWithAllele = bee(false, "Common", "Y", "good", "bad")
  local donorDrone = bee(false, "Z", "W", "good", "good")

  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = { Common = { xCarrierPrincess, xCarrierDroneWithAllele, donorDrone } },
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  runToRest(ctx, "Mode", 30)

  check("q3 found a carrier with the allele -> HOMOZYGIZE", ctx.state.imprintDrone == xCarrierDroneWithAllele,
    "picked the " .. (ctx.state.imprintDrone == donorDrone and "donor (wrong)" or "carrier"))
end

-- ---- Scenario: the combine pool already contains a perfect bee -> q1
--      reports done, Chk2 sees targetSpeciesBanked, Cross2 runs and marks
--      the species spread-banked. ----

do
  freshGraph()
  local perfectBee = bee(true, "Common", "Common", "good", "good")

  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = { Common = { perfectBee } },
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result = runToRest(ctx, "Mode", 30)

  check("q1 reports the pool already done for Common", ctx.state.workingTrait == nil)
  check("Chk2 saw targetSpeciesBanked true -> Cross2 ran", world._fake.spreadBanked.Common == true)
  check("Cross2 is a leaf: loop rests there", result.node == "Cross2" and result.next == nil)
end

-- ---- Scenario: no reachable species remain unspread -> Sel2 rests
--      immediately (spread_complete), no q1-q5/Enq2/Chk2 ever run. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({ reachableSpecies = { "Common" } })
  world._fake.spreadBanked.Common = true -- already fully spread

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local result = runToRest(ctx, "Mode", 30)
  check("Sel2 rests immediately when everything reachable is already spread-banked",
    result.node == "Sel2" and result.next == nil)
end

print()
if failures == 0 then
  print("All S2 integration tests passed.")
else
  print(failures .. " S2 integration test(s) FAILED.")
  os.exit(1)
end

--[[
  genetics_integration_test.lua — INTEGRATION test: core/nodes/genetics_core.lua
  wired into sim/world/fake_world.lua's enqueueBreedingJob (Enq1), driven
  through the full climb loop via Engine.step against a REAL mutation
  graph. Confirms a `mutate` job with resident parents actually produces
  a real offspring stack in cargo (not just a recorded intent), with a
  genuine Mendelian/mutation-roll outcome -- not scripted.

  Run: lua core/nodes/genetics_integration_test.lua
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

local function countCargo(ctx)
  local n = 0
  for _, s in pairs(ctx.state.cargo or {}) do if s then n = n + 1 end end
  return n
end

-- ---- Scenario: a GUARANTEED (100%) mutation produces a real offspring
--      carrying the result species, deposited into cargo. ----

do
  freshGraph()
  local graph = MG.build({
    { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 100, specialConditions = {} },
  })
  local world = FakeWorld.newBackend({
    mutationGraph = graph,
    cargoSize = 20,
  })
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }

  local ctx = Context.new(world, {
    cargoSize = 20, cargo = {}, honeyCount = 20,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })
  -- Seed the exact parents already resident in cargo (fetchFree path) so
  -- the mutate job definitely has real parents to mate.
  ctx.state.cargo[1] = { name = "forestry:bee_princess", species = "Forest", pure = true, analyzed = true }
  ctx.state.cargo[2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, analyzed = true }
  world._fake.cargo[1] = ctx.state.cargo[1]
  world._fake.cargo[2] = ctx.state.cargo[2]

  local before = countCargo(ctx)
  local result = runToRest(ctx, "Mode", 200)
  local after = countCargo(ctx)

  check("climb loop reached a mutate job for Common", ctx.state.currentJob ~= nil
    and ctx.state.currentJob.type == "mutate" and ctx.state.currentJob.result == "Common")
  check("real breeding produced offspring (cargo count increased)", after > before,
    string.format("before=%d after=%d", before, after))

  local bredSlot = world._fake.apiarySlots["0:0"]
  check("apiarySlots recorded the bred offspring", bredSlot ~= nil and bredSlot.bredOffspring ~= nil)
  check("bred offspring carries the Common allele (100%% chance recipe)",
    bredSlot.bredOffspring.species == "Common" or
    (bredSlot.bredOffspring.alleles and (bredSlot.bredOffspring.alleles[1] == "Common" or bredSlot.bredOffspring.alleles[2] == "Common")),
    "species=" .. tostring(bredSlot.bredOffspring.species) .. " alleles=" ..
      tostring(bredSlot.bredOffspring.alleles and table.concat(bredSlot.bredOffspring.alleles, ",")))
end

-- ---- Scenario: a ZERO-chance mutation never produces the result
--      species -- offspring is a plain Mendelian hybrid of the parents. ----

do
  freshGraph()
  local graph = MG.build({
    { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 0, specialConditions = {} },
  })
  local world = FakeWorld.newBackend({ mutationGraph = graph, cargoSize = 20 })
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }

  local ctx = Context.new(world, {
    cargoSize = 20, cargo = {}, honeyCount = 20,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })
  ctx.state.cargo[1] = { name = "forestry:bee_princess", species = "Forest", pure = true, analyzed = true }
  ctx.state.cargo[2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, analyzed = true }
  world._fake.cargo[1] = ctx.state.cargo[1]
  world._fake.cargo[2] = ctx.state.cargo[2]

  runToRest(ctx, "Mode", 200)

  local bredSlot = world._fake.apiarySlots["0:0"]
  check("0%% recipe: offspring never carries Common", bredSlot ~= nil and bredSlot.bredOffspring ~= nil and
    bredSlot.bredOffspring.species ~= "Common" and
    not (bredSlot.bredOffspring.alleles and (bredSlot.bredOffspring.alleles[1] == "Common" or bredSlot.bredOffspring.alleles[2] == "Common")),
    "species=" .. tostring(bredSlot.bredOffspring and bredSlot.bredOffspring.species))
end

-- ---- Scenario: without a mutationGraph set, enqueueBreedingJob falls
--      back to recording intent only (backward compatible, no crash). ----

do
  freshGraph()
  local world = FakeWorld.newBackend({ cargoSize = 20 }) -- no mutationGraph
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
    cargoSize = 20, cargo = {}, honeyCount = 20,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3, sites = nil },
  })
  world._fake.breedingSteps = { { result = "Common", princess = "Forest", drone = "Wintry" } }
  world._fake.baseSpecies = { Forest = true, Wintry = true }
  world._fake.reachableSpecies = { "Common" }

  local result = runToRest(ctx, "Mode", 200)

  local slot = world._fake.apiarySlots["0:0"]
  check("no mutationGraph: enqueueBreedingJob falls back to recording intent only",
    slot ~= nil and slot.job ~= nil and slot.bredOffspring == nil)
end

-- ---- Scenario: S2's imprint pairing (Enq2) also breeds real offspring
--      via genetics_core.crossRaw -- Mendelian crossing, no mutation
--      graph needed (imprinting concentrates traits onto an already-
--      fixed target species; it never changes species). ----

local function bee(isPrincess, spA, spB, sizeA, sizeB)
  return { _princess = isPrincess, species = { active = spA, inactive = spB }, size = { active = sizeA, inactive = sizeB } }
end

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
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  local before = countCargo(ctx)
  runToRest(ctx, "Mode", 200)
  local after = countCargo(ctx)

  check("S2 selected the X-carrier princess and the donor drone (INTRODUCE)",
    ctx.state.imprintPrincess == xCarrierPrincess and ctx.state.imprintDrone == donorDrone)
  check("S2 real breeding produced offspring (cargo count increased)", after > before,
    string.format("before=%d after=%d", before, after))

  local slot = world._fake.apiarySlots["0:0"]
  check("apiarySlots recorded the bred offspring", slot ~= nil and slot.bredOffspring ~= nil)
  -- crossRaw picks ONE random allele from each parent's OWN two alleles
  -- (princess is Common/Y -> either could be picked; drone is Z/W ->
  -- either could be picked), so the offspring's alleles are always a
  -- 2-of-4 subset of {Common,Y,Z,W} -- not deterministically "Common",
  -- since Y is just as valid a Mendelian pick from the princess side.
  local validAlleles = { Common = true, Y = true, Z = true, W = true }
  local a1 = slot.bredOffspring.pure and slot.bredOffspring.species or (slot.bredOffspring.alleles and slot.bredOffspring.alleles[1])
  local a2 = slot.bredOffspring.pure and slot.bredOffspring.species or (slot.bredOffspring.alleles and slot.bredOffspring.alleles[2])
  check("bred offspring's alleles are a valid Mendelian pick from both parents' allele pools",
    validAlleles[a1] and validAlleles[a2], "got " .. tostring(a1) .. "," .. tostring(a2))
end

-- ---- Scenario: dominance resolution works correctly across S2's
--      plain-string species shape (not genetics_core's native table
--      shape) -- verifies the bridge conversion, not just that SOMETHING
--      got bred. Deterministic seed so the dominant allele is known. ----

do
  freshGraph()
  local Genetics = require("core.nodes.genetics_core")
  local dom = (Genetics.speciesDominanceRank("Wintry") > Genetics.speciesDominanceRank("Forest"))
    and "Wintry" or "Forest"

  local princess = bee(true, "Forest", "Forest", "bad", "bad") -- pure Forest
  local drone = bee(false, "Wintry", "Wintry", "good", "good") -- pure Wintry, has the good allele

  local world = FakeWorld.newBackend({
    reachableSpecies = { "Forest" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = { Forest = { princess, drone } },
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Forest = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Forest", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  runToRest(ctx, "Mode", 200)

  local slot = world._fake.apiarySlots["0:0"]
  check("bred offspring exists", slot ~= nil and slot.bredOffspring ~= nil)
  check("dominance resolution worked across the plain-string bridge: dominant allele is active",
    slot.bredOffspring.species == dom, "expected active=" .. dom .. " got=" .. tostring(slot.bredOffspring.species))
end

print()
if failures == 0 then
  print("All genetics integration tests passed.")
else
  print(failures .. " genetics integration test(s) FAILED.")
  os.exit(1)
end

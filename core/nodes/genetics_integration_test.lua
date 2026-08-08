--[[
  genetics_integration_test.lua — INTEGRATION test: core/nodes/genetics_core.lua
  wired into sim/world/fake_world.lua's enqueueBreedingJob (Enq1), driven
  through the full climb loop via Engine.step against a REAL mutation
  graph. Confirms a `mutate` job with resident parents actually produces
  a real offspring stack in cargo (not just a recorded intent), with a
  genuine Mendelian/mutation-roll outcome -- not scripted.

  S1's climb loop now uses REAL APIARY OCCUPANCY (Enq1 LOADS the apiary,
  ported concept from legacy swapQueen/swapDrone -- see fake_world.lua's
  enqueueBreedingJob header note) instead of instant-resolving a cross:
  breeding actually completes on a LATER visit's progress poll
  (extractInputOutputBees), after world.apiaryWorkNeeded visits. Every S1
  scenario below drives extra Mode->Cycle-equivalent passes (via
  driveApiaryToCompletion) to reach that point, matching how the real
  sim/legacy behaves -- not asserting on load, asserting on completion.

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

-- After a full climb-loop pass has LOADED an apiary (Enq1), this fires
-- the SAME site's extractInputOutputBees (ex) directly, repeatedly, until
-- world.apiaryWorkNeeded is reached -- mirrors what a real multi-cycle
-- sim/legacy run does naturally (the robot keeps revisiting the same
-- apiary every cycle). The visit that reaches workNeeded ALSO harvests
-- the just-completed offspring into cargo in the SAME call -- matches
-- legacy's own "if she's now gone, breeding just finished on THIS call"
-- immediate-harvest convention (bee_keeper_manager.lua:679-685) -- so by
-- the time this returns, the offspring is already in ctx.state.cargo,
-- not still sitting in occ.products.
local function driveApiaryToCompletion(ctx, world, siteKey)
  local occ = world._fake.apiaryOccupancy[siteKey]
  if not occ or not occ.princessStack then return occ end
  while occ.workTicks < occ.workNeeded do
    world.extractInputOutputBees(ctx)
    occ = world._fake.apiaryOccupancy[siteKey]
  end
  return occ
end

-- Finds the most-recently-added bee-shaped stack in cargo (the offspring
-- driveApiaryToCompletion's final visit just harvested) -- scans from the
-- HIGHEST slot down, since firstFreeSlot always fills the lowest empty
-- slot first, so a freshly-added stack tends to land at the highest
-- occupied slot among same-scenario seeded stock.
local function lastCargoStack(ctx, cargoSize)
  for slot = cargoSize, 1, -1 do
    if ctx.state.cargo[slot] then return ctx.state.cargo[slot] end
  end
  return nil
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

  runToRest(ctx, "Mode", 200) -- Enq1 LOADS the apiary (real occupancy)
  check("climb loop reached a mutate job for Common", ctx.state.currentJob ~= nil
    and ctx.state.currentJob.type == "mutate" and ctx.state.currentJob.result == "Common")
  check("Enq1 loaded the apiary with real parents", world._fake.apiaryOccupancy["0:0"] ~= nil
    and world._fake.apiaryOccupancy["0:0"].princessStack ~= nil)
  -- The parents were PHYSICALLY REMOVED from cargo when loaded -- a real
  -- princess/drone can't be both "in cargo" and "breeding in the apiary"
  -- at once (mirrors legacy's swapQueen/swapDrone consuming the selected
  -- cargo slot). Cargo is empty while breeding is in progress.
  check("parents were physically removed from cargo when loaded into the apiary",
    countCargo(ctx) == 0, "cargo count=" .. countCargo(ctx))

  local occ = driveApiaryToCompletion(ctx, world, "0:0") -- extra visits until breeding completes+harvests
  local bredOffspring = lastCargoStack(ctx, 20)

  check("breeding completed: apiary occupancy cleared (princess/drone consumed)",
    occ ~= nil and occ.princessStack == nil and occ.droneStack == nil)
  -- A completed mating produces 3 real offspring (1 replacement princess
  -- + 2 drones -- matches legacy's own getBeeProgress, bee_keeper_sim.lua
  -- :1226-1300's `{ makeOffspring(), makeOffspring(), makeOffspring() }`),
  -- not just one -- see completeApiaryBreeding's own header note on the
  -- bug this fixes (drones used to be consumed and never replaced).
  check("real breeding produced 3 real offspring (1 princess + 2 drones), harvested into cargo",
    countCargo(ctx) == 3 and bredOffspring ~= nil, "cargo count=" .. countCargo(ctx))
  check("bred offspring carries the Common allele (100%% chance recipe)",
    bredOffspring ~= nil and (bredOffspring.species == "Common" or
    (bredOffspring.alleles and (bredOffspring.alleles[1] == "Common" or bredOffspring.alleles[2] == "Common"))),
    "species=" .. tostring(bredOffspring and bredOffspring.species))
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

  runToRest(ctx, "Mode", 200) -- Enq1 LOADS the apiary
  driveApiaryToCompletion(ctx, world, "0:0") -- extra visits until breeding completes+harvests
  local bredOffspring = lastCargoStack(ctx, 20)

  check("0%% recipe: offspring never carries Common", bredOffspring ~= nil and
    bredOffspring.species ~= "Common" and
    not (bredOffspring.alleles and (bredOffspring.alleles[1] == "Common" or bredOffspring.alleles[2] == "Common")),
    "species=" .. tostring(bredOffspring and bredOffspring.species))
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

  local occ = world._fake.apiaryOccupancy["0:0"]
  check("no mutationGraph: enqueueBreedingJob falls back to recording intent only (no real load)",
    occ ~= nil and occ.job ~= nil and occ.princessStack == nil)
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

-- ---- Scenario: a REAL `grow` job (S1, non-mutate) breeds real
--      offspring via crossRaw -- pure x pure parents, so deterministically
--      pure output (no mutation roll, no Mendelian carrier variance --
--      both parents only ever have ONE possible allele to contribute). ----

do
  freshGraph()
  local graph = MG.build({
    { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 100, specialConditions = {} },
  })
  local world = FakeWorld.newBackend({ mutationGraph = graph, cargoSize = 20 })
  world._fake.pureCensus.Forest = { purePrincesses = 1, pureDrones = 3 } -- below drone surplus target -> grow
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }

  local ctx = Context.new(world, {
    cargoSize = 20, cargo = {}, honeyCount = 20,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })
  ctx.state.cargo[1] = { name = "forestry:bee_princess", species = "Forest", pure = true, analyzed = true }
  ctx.state.cargo[2] = { name = "forestry:bee_drone", species = "Forest", pure = true, analyzed = true }
  world._fake.cargo[1] = ctx.state.cargo[1]
  world._fake.cargo[2] = ctx.state.cargo[2]

  runToRest(ctx, "Mode", 200) -- Enq1 LOADS the apiary
  check("scheduler produced a real grow job (not mutate)",
    ctx.state.currentJob ~= nil and ctx.state.currentJob.type == "grow", tostring(ctx.state.currentJob and ctx.state.currentJob.type))

  driveApiaryToCompletion(ctx, world, "0:0") -- extra visits until breeding completes+harvests
  local bredOffspring = lastCargoStack(ctx, 20)

  -- 3 offspring per completed mating (1 princess + 2 drones) -- see the
  -- Common-mutation scenario above's own note on completeApiaryBreeding.
  check("grow job real breeding produced 3 offspring, harvested into cargo", countCargo(ctx) == 3)
  check("grow: pure Forest x pure Forest bred a real, deterministically pure Forest offspring",
    bredOffspring ~= nil and bredOffspring.pure == true and bredOffspring.species == "Forest",
    bredOffspring and (tostring(bredOffspring.pure) .. "/" .. tostring(bredOffspring.species)))
end

-- ---- Scenario: a REAL `fix` job (S1, non-mutate) breeds real offspring
--      from the ACTUAL resident carrier stacks -- proves the fix for a
--      real bug found while implementing this: reconstructing "pure X"
--      genotypes from just the job's allele name (instead of looking up
--      the real carrier stack) would silently discard carrier genetics
--      and make the outcome deterministically pure every time, when a
--      fix job's whole point is a genuine Mendelian roll between two
--      carriers. Verified here via a distribution check across many
--      trials -- not just "something got bred". ----

do
  local sawHybrid, sawPure = false, false
  for _ = 1, 40 do
    freshGraph()
    local graph = MG.build({
      { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 100, specialConditions = {} },
    })
    local world = FakeWorld.newBackend({ mutationGraph = graph, cargoSize = 20 })
    world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
    world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
    world._fake.carrierCensus.Common = 1
    world._fake.carrierDroneCensus.Common = 1

    local ctx = Context.new(world, {
      cargoSize = 20, cargo = {}, honeyCount = 20,
      currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
      bank = {},
      config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
    })
    -- Real CARRIER stacks (not pure) -- a princess carrying Common/Forest,
    -- a drone carrying Common/Wintry. Combining them is what a `fix` job
    -- is FOR: recovering a pure Common from two carriers of it.
    ctx.state.cargo[1] = { name = "forestry:bee_princess", species = "Forest", pure = false, alleles = { "Common", "Forest" }, analyzed = true }
    ctx.state.cargo[2] = { name = "forestry:bee_drone", species = "Wintry", pure = false, alleles = { "Common", "Wintry" }, analyzed = true }
    world._fake.cargo[1] = ctx.state.cargo[1]
    world._fake.cargo[2] = ctx.state.cargo[2]

    runToRest(ctx, "Mode", 200) -- Enq1 LOADS the apiary
    if ctx.state.currentJob and ctx.state.currentJob.type == "fix" then
      driveApiaryToCompletion(ctx, world, "0:0")
      local bredOffspring = lastCargoStack(ctx, 20)
      if bredOffspring then
        if bredOffspring.pure then sawPure = true else sawHybrid = true end
      end
    end
  end
  check("fix job breeding shows GENUINE Mendelian variance across trials (both hybrid and pure outcomes seen)",
    sawHybrid and sawPure, "sawHybrid=" .. tostring(sawHybrid) .. " sawPure=" .. tostring(sawPure))
end

do
  -- Single deterministic check that the bred offspring's alleles are
  -- always a valid pick from the two REAL carriers' actual allele pools
  -- (Common/Forest x Common/Wintry -> offspring alleles subset of
  -- {Common,Forest,Wintry}), never something outside that pool (which
  -- would indicate the carrier's real genotype was ignored).
  freshGraph()
  local graph = MG.build({
    { allele1 = "Forest", allele2 = "Wintry", result = "Common", chance = 100, specialConditions = {} },
  })
  local world = FakeWorld.newBackend({ mutationGraph = graph, cargoSize = 20 })
  world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
  world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
  world._fake.carrierCensus.Common = 1
  world._fake.carrierDroneCensus.Common = 1

  local ctx = Context.new(world, {
    cargoSize = 20, cargo = {}, honeyCount = 20,
    currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
    bank = {},
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })
  ctx.state.cargo[1] = { name = "forestry:bee_princess", species = "Forest", pure = false, alleles = { "Common", "Forest" }, analyzed = true }
  ctx.state.cargo[2] = { name = "forestry:bee_drone", species = "Wintry", pure = false, alleles = { "Common", "Wintry" }, analyzed = true }
  world._fake.cargo[1] = ctx.state.cargo[1]
  world._fake.cargo[2] = ctx.state.cargo[2]

  runToRest(ctx, "Mode", 200) -- Enq1 LOADS the apiary
  check("fix job ran", ctx.state.currentJob ~= nil and ctx.state.currentJob.type == "fix")

  driveApiaryToCompletion(ctx, world, "0:0")
  local bredOffspring = lastCargoStack(ctx, 20)

  check("fix job bred a real offspring, harvested into cargo", bredOffspring ~= nil)
  local valid = { Common = true, Forest = true, Wintry = true }
  local a1 = bredOffspring and (bredOffspring.pure and bredOffspring.species or bredOffspring.alleles[1])
  local a2 = bredOffspring and (bredOffspring.pure and bredOffspring.species or bredOffspring.alleles[2])
  check("offspring alleles are a valid pick from the REAL carriers' actual allele pools (not fabricated)",
    valid[a1] and valid[a2], "got " .. tostring(a1) .. "," .. tostring(a2))
end

print()
if failures == 0 then
  print("All genetics integration tests passed.")
else
  print(failures .. " genetics integration test(s) FAILED.")
  os.exit(1)
end

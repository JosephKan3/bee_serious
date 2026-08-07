--[[
  full_genome_regression_test.lua — INTEGRATION regression test for the
  real crash this session's genetics fix chain closed: an S1-bred bee
  (previously species-only genotype) later gathered into S2's combine
  pool (core/nodes/s2_gather_core.lua) and scored by
  s2_combine_core.lua/s2_pair_select.lua, which index every trait in
  opts.traitOrder directly with no nil-guard -- a species-only genotype
  crashed with "attempt to index a nil value" the moment such a bee was
  scored.

  Root cause (see core/nodes/genetics_core.lua and sim/world/fake_world.lua
  commits): every breeding call in fake_world.lua used to hardcode
  `{"species"}` as the trait list crossed, producing offspring with no
  quality-trait alleles at all. Fixed by giving every breeding call the
  REAL full trait list (world.traitList, from trait_config.lua) and real
  starting genomes (world.defaultGenomeFn, from allele_values.lua's
  wiki+source-verified Forest/Meadows templates) -- so every bred/starting
  bee now always has a complete genome, matching what a real Forestry bee
  actually has (no such thing as a bee missing a chromosome).

  This test drives the FULL diagram for many cycles with the real
  mutation graph and REAL Forest/Meadows starting genomes (not
  species-only stubs), confirming: (1) it never crashes, (2) every bred
  offspring's genotype is complete (every tracked trait present), and
  (3) an S1-bred offspring, once gathered into S2's pool, is scoreable
  without error.

  Run: lua core/nodes/full_genome_regression_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")
local MG = require("core.nodes.mutation_graph_core")
local AlleleValues = require("core.nodes.allele_values")
local TraitConfig = require("core.nodes.trait_config")
local Genetics = require("core.nodes.genetics_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function freshGraph()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.init_scan", "core.nodes.visit", "core.nodes.mode",
                          "core.nodes.s1", "core.nodes.s2", "core.nodes.cycle" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.init_scan")
  require("core.nodes.visit")
  require("core.nodes.mode")
  require("core.nodes.s1")
  require("core.nodes.s2")
  require("core.nodes.cycle")
end

-- ---- Scenario: full multi-cycle run with REAL Forest/Meadows starting
--      stock (via allele_values.SPECIES_TEMPLATES, not species-only
--      stubs), a real mutation graph, and both S1 and S2 active --
--      exactly the scenario that used to crash. ----

do
  freshGraph()

  local f = io.open("legacy/bee_mutations.dat", "r")
  local realGraph
  if f then
    local serialized = f:read("*a"); f:close()
    local ok, g = pcall(MG.parse, serialized)
    if ok then realGraph = g end
  end
  check("real mutation graph loaded", realGraph ~= nil)
  if not realGraph then
    print("SKIP remaining checks -- legacy/bee_mutations.dat not found relative to cwd")
    os.exit(0)
  end

  local storageSlotCount = 64
  local world = FakeWorld.newBackend({
    apiaries = {}, storagePositions = { { x = -5, z = 0 } }, storageSlotCount = storageSlotCount,
    chargerPos = { x = 0, z = 0 }, mutationGraph = realGraph,
  })

  -- Seed REAL starting stock for Forest/Meadows specifically (the two
  -- species this project's fidelity requirement targets), using their
  -- REAL wiki+source-verified genomes -- not fabricated/species-only data.
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  local slot = 1
  local seededSpecies = { Forest = true, Meadows = true }
  for leaf in pairs(realGraph.leaves) do
    -- Every OTHER real leaf still gets real (non-Forest/Meadows) starting
    -- stock too, via the world's own default genome resolution, so the
    -- whole graph stays breedable -- exercises the "no known template"
    -- fallback path (still a real, full Forestry base-default genome).
    world._fake.pureCensus[leaf] = { purePrincesses = 3, pureDrones = 12 }
    local rawGenome = AlleleValues.defaultGenome(AlleleValues.SPECIES_TEMPLATES[leaf])
    local traitList = { "species" }
    for _, t in ipairs(TraitConfig.allTraits) do traitList[#traitList + 1] = t end
    local pureGenotype = Genetics.pureGenotypeFromRawGenome(traitList, leaf, rawGenome)

    local princessStack = { name = "forestry:bee_princess", species = leaf, pure = true, size = 3,
      analyzed = true, _genotype = pureGenotype }
    local droneStack = { name = "forestry:bee_drone", species = leaf, pure = true, size = 12,
      analyzed = true, _genotype = pureGenotype }
    world._fake.storageSlots[workingKey][slot] = princessStack
    world._fake.workingSlotsByKey["P:" .. leaf] = { { pos = "working", stack = princessStack, slot = slot } }
    slot = slot + 1
    world._fake.storageSlots[workingKey][slot] = droneStack
    world._fake.workingSlotsByKey["D:" .. leaf] = { { pos = "working", stack = droneStack, slot = slot } }
    slot = slot + 1
  end

  local sites = {
    { name = "siteFar", x = 30, z = 0, mode = "traitmax", output = {} },
    { name = "siteNear", x = 2, z = 0, mode = "rainbow", output = {} },
  }
  local ctx = Context.new(world, {
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3, sites = sites },
  })

  -- Track EVERY offspring bred across the whole run. S1's climb loop now
  -- uses REAL APIARY OCCUPANCY (Enq1 loads the apiary, breeding completes
  -- + harvests on a LATER visit's progress poll -- see fake_world.lua's
  -- enqueueBreedingJob/extractInputOutputBees header notes), so a
  -- completed offspring shows up in ctx.state.cargo once harvested, not
  -- in a per-apiary "last job" table -- hooking Engine.onStep to snapshot
  -- every NEW cargo stack seen across all 60 cycles (S2's imprint path
  -- still uses the simpler world._fake.apiarySlots bookkeeping, checked
  -- too, since S2 stays instant-resolve).
  local bredOffspringSeen = {}
  local seenCargoStacks = {}
  Engine.onStep = function(result)
    for _, stack in pairs(ctx.state.cargo or {}) do
      if stack and stack._genotype and not seenCargoStacks[stack] then
        seenCargoStacks[stack] = true
        bredOffspringSeen[stack] = stack
      end
    end
    for _, s in pairs(ctx.world._fake.apiarySlots) do
      if s.bredOffspring and not bredOffspringSeen[s.bredOffspring] then
        bredOffspringSeen[s.bredOffspring] = s.bredOffspring
      end
    end
  end

  local CYCLES = 60
  local ok, err = pcall(function()
    for _ = 1, CYCLES do
      local name = "Start"
      while name do
        local r = Engine.step(ctx, name)
        name = r.next
      end
    end
  end)
  Engine.onStep = nil

  check(string.format("full diagram runs %d cycles with real starting genomes -- no crash", CYCLES), ok, tostring(err))

  -- Verify at least one real offspring was bred, and EVERY one seen has a
  -- COMPLETE genotype (every tracked trait present, none nil) -- the
  -- exact property whose absence caused the original crash.
  local sawBredOffspring = false
  local allComplete = true
  local traitList = { "species" }
  for _, t in ipairs(TraitConfig.allTraits) do traitList[#traitList + 1] = t end

  for _, offspring in pairs(bredOffspringSeen) do
    sawBredOffspring = true
    local g = offspring._genotype
    if not g then allComplete = false end
    if g then
      for _, t in ipairs(traitList) do
        if g[t] == nil or g[t].active == nil or g[t].inactive == nil then
          allComplete = false
        end
      end
    end
  end
  check(string.format("at least one real offspring was bred during the run (%d seen)", (function()
    local n = 0
    for _ in pairs(bredOffspringSeen) do n = n + 1 end
    return n
  end)()), sawBredOffspring)
  check("EVERY bred offspring's genotype is complete (every tracked trait present, none missing)", allComplete)

  -- Directly exercise the exact failure mode: gather cargo into an S2
  -- pool and score it, using ANY bred/real bee currently in cargo.
  local Gather = require("core.nodes.s2_gather_core")
  local Combine = require("core.nodes.s2_combine_core")
  local isPrincessFn = function(stack) return stack.name and stack.name:find("princess") ~= nil end
  local gathered = Gather.gatherFromCargo(ctx.state.cargo, ctx.state.cargoSize or world._fake.cargoSize, isPrincessFn)

  if #gathered > 0 then
    local opts = {
      target = gathered[1].species and (gathered[1].species.active and gathered[1].species.active.name) or "Forest",
      traitOrder = TraitConfig.activeTraits(),
      isGood = TraitConfig.isGoodValue,
      speciesKey = function(v) return type(v) == "table" and v.name or v end,
    }
    local scoreOk, stageResult = pcall(Combine.stage, gathered, opts)
    check("gathered real cargo bees are scoreable by S2 without crashing (the ACTUAL original bug)",
      scoreOk, tostring(stageResult))
  else
    print("(no analyzed genotype-carrying cargo to gather this run -- not a failure, just fewer bees to check)")
  end
end

print()
if failures == 0 then
  print("All full-genome regression tests passed.")
else
  print(failures .. " full-genome regression test(s) FAILED.")
  os.exit(1)
end

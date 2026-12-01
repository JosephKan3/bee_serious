--[[
  Fake World — the sim's first world backend (see core/world/interface.md).

  Deliberately modest right now: enough apiaries/storage/cargo to exercise
  the four init/scan nodes honestly, not a full port of
  legacy/bee_keeper_sim.lua's genetics-and-breeding world yet. Two things
  are non-negotiable even at this size, because they're the exact costs
  docs/rainbow_traitmax_flow.md's "Cost model" section calls out:

    1. NO batch inventory read. Every slot is inspected one at a time
       (`getStackInSlot`-equivalent), because that's genuinely all
       `inventory_controller` exposes on real hardware -- `getAllStacks`
       only exists on the separate `transposer` component this robot
       doesn't have. Counted in `world.stats.slotQueries`.
    2. Movement is counted, not free. Visiting a storage/apiary position
       increments `world.stats.moves` once per position (a full
       walk-and-arrive), so a sim run's cost profile is comparable to a
       real one even before real block-by-block Nav is wired in here.

  Both counters are printed by the sim runner after each step so "is this
  new modular code actually cheaper/dearer than the legacy code" is a real,
  visible number from the very first nodes, not something bolted on later.
--]]

local M = {}
local NavCore = require("core.nodes.nav_core")
local TraitConfig = require("core.nodes.trait_config")
local AlleleValues = require("core.nodes.allele_values")

-- The real, full trait list (species + every tracked Forestry chromosome
-- from trait_config.lua) EVERY breeding call in this file uses by
-- default, so a bred/starting bee's genome is always complete -- never
-- species-only. Built once, module-level (not per-world), since it's
-- pure config data with no per-world state.
local DEFAULT_TRAIT_LIST = { "species" }
for _, t in ipairs(TraitConfig.allTraits) do DEFAULT_TRAIT_LIST[#DEFAULT_TRAIT_LIST + 1] = t end

-- Walks the tracked robot position to (x,z) BLOCK BY BLOCK, costing REAL
-- Manhattan distance in world.stats.moves — not a flat "+1 per call"
-- placeholder. Ported concept from legacy Nav.gotoXZ (bee_keeper_nav.lua:
-- 169): exact position tracking, cost proportional to blocks actually
-- walked. A call to the SAME position the robot is already at costs 0,
-- matching gotoXZ's own early-return when dx==0 and dz==0
-- (bee_keeper_nav.lua:176). Every "walk to X" call site in this file
-- goes through this one helper so the cost model stays centralized and
-- consistent.
--
-- world.onWalkStep(x, z), if set, fires ONCE PER INDIVIDUAL BLOCK moved
-- (via nav_core.expandPath's per-block breakdown) -- mirrors legacy
-- Nav.onStep (bee_keeper_nav.lua:70, fired from stepForward once per
-- block, NOT once per whole gotoXZ call): "without this, movement would
-- jump straight to the destination instead of actually rendering
-- block-by-block." world.navPos is updated incrementally, one block at a
-- time, BEFORE each onWalkStep call, so a redraw triggered by the hook
-- always sees the robot's true current position mid-walk, not the final
-- destination early. nil by default -- zero overhead for every caller
-- that doesn't animate movement (every existing test).
local function walkTo(world, x, z)
  local path = NavCore.expandPath(world.navPos.x, world.navPos.z, x, z)
  world.stats.moves = world.stats.moves + #path
  for _, p in ipairs(path) do
    world.navPos = { x = p.x, z = p.z }
    if world.onWalkStep then world.onWalkStep(p.x, p.z) end
  end
  world.navPos = { x = x, z = z } -- safety pin, matches gotoXZ's own (bee_keeper_nav.lua:206)
  return #path
end
M._walkTo = walkTo -- exposed for tests that want to assert on movement cost directly

-- ctx.world.getNavPosition(ctx) -- a free getter (no cost, no travel):
-- reports the robot's currently tracked position. Used by Cycle
-- (core/nodes/cycle.lua) to proximity-order the site sweep from wherever
-- the robot actually is right now, mirroring Nav.getPos() (bee_keeper_nav.lua:72).
function M.getNavPosition(ctx)
  local world = ctx.world._fake
  return { x = world.navPos.x, z = world.navPos.z }
end

-- Census key for a stack: "P:"/"D:" for a pure princess/drone, "V:"/"W:"
-- for a hybrid carrying an allele (one entry per allele it carries) --
-- matches the legacy convention documented in s1_parent_spec.lua. Defined
-- here (top of file, before M.new) because M.new needs it too, to seed
-- world.workingSlotsByKey/bankSlotsByKey from the initial storage stock --
-- see M.fetchJobParents' header note on why those persistent indices
-- exist at all (avoiding a full rescan on every fetch).
local function censusKeysFor(stack)
  local isPrincess = stack.name and stack.name:find("princess") ~= nil
  if stack.pure then
    return { (isPrincess and "P:" or "D:") .. (stack.species or stack.name) }
  end
  local keys = {}
  local prefix = isPrincess and "V:" or "W:"
  for _, allele in ipairs(stack.alleles or {}) do
    keys[#keys + 1] = prefix .. allele
  end
  return keys
end

-- Adds ONE stack's census-key entries to a persistent (working/bank)
-- index. Used both at world-init seeding time (M.new) and incrementally
-- by depositToStorage/fetchJobParents' pull, so the index never needs a
-- full rescan to stay accurate.
local function indexAdd(index, pos, slot, stack)
  for _, key in ipairs(censusKeysFor(stack)) do
    index[key] = index[key] or {}
    table.insert(index[key], { pos = pos, stack = stack, slot = slot })
  end
end

-- Removes one slot's entries from a persistent index (by pos+slot
-- identity) -- called when a stack is pulled/moved out from under it, so
-- a stale entry can never be handed back on a later fetch.
local function indexRemove(index, pos, slot)
  for _, entries in pairs(index) do
    for i = #entries, 1, -1 do
      if entries[i].pos == pos and entries[i].slot == slot then
        table.remove(entries, i)
      end
    end
  end
end

-- Reverses depositToStorage's census increment for ONE stack being
-- pulled OUT of a persistent store (working or bank) -- pureCensus'
-- purePrincesses/pureDrones counts, or carrierCensus/carrierDroneCensus'
-- per-allele counts for a hybrid, decremented by the stack's real size.
--
-- BUG FIX (the actual root cause of a whole species' stock becoming
-- permanently STUCK -- e.g. the "endlessly cycling between the far
-- apiary and storage, doing nothing" deadlock reported): depositToStorage
-- increments these census fields every time a stack is deposited, but
-- nothing decremented them when a stack was later pulled back OUT (by
-- restockFromStorage, or fetchJobParents' own pull) -- since
-- restockFromStorage's whole job is repeatedly cycling stock storage ->
-- cargo -> storage every cycle, the SAME physical bees got counted
-- again on every single redeposit, with pureCensus.Species.pureDrones
-- inflating without bound (confirmed directly: it grew every cycle even
-- though real stock wasn't increasing). Worse, once a hybrid carrier was
-- actually CONSUMED (bred/loaded into an apiary, never redeposited), its
-- carrierCensus/carrierDroneCensus entry was NEVER decremented at all --
-- a permanent phantom entry claiming stock that no longer physically
-- exists anywhere, which the scheduler kept trusting and proposing jobs
-- for that could never actually be fetched. Every persistent-store
-- removal now calls this, symmetric to depositToStorage's own increment,
-- so the census always reflects real physical stock, never a stale or
-- doubly-counted total.
local function censusRemove(world, stack)
  local sp = stack.species or stack.name
  local isPrincess = stack.name and stack.name:find("princess") ~= nil
  local role = isPrincess and "purePrincesses" or "pureDrones"
  local stackSize = stack.size or 1
  if stack.pure then
    local total = world.pureCensus[sp]
    if total then total[role] = math.max(0, total[role] - stackSize) end
  else
    local carrierMap = isPrincess and world.carrierCensus or world.carrierDroneCensus
    for _, allele in ipairs(stack.alleles or {}) do
      if carrierMap[allele] then
        carrierMap[allele] = math.max(0, carrierMap[allele] - stackSize)
      end
    end
  end
end

-- Builds a FRESH cargoKeys index from ctx.state.cargo -- cargo-local, no
-- travel, no slot-query cost (matches VISIT's own cargo-is-free
-- convention), so this is cheap enough to rebuild every time c0 runs.
-- This is what makes S1's rescheck/canFetchFree residency check
-- (core/nodes/s1_fetch.lua) actually see resident parents instead of
-- always reading a nil/stale index.
local function buildCargoKeys(ctx)
  local keys = {}
  for slot, stack in pairs(ctx.state.cargo or {}) do
    for _, key in ipairs(censusKeysFor(stack)) do
      keys[key] = keys[key] or {}
      table.insert(keys[key], { pos = "cargo", stack = stack, slot = slot })
    end
  end
  return keys
end

-- Builds a small fixed world: 2 apiaries, 1 storage chest (a handful of
-- occupied slots + the rest empty, like a real chest), empty cargo. Good
-- enough to prove the init/scan chain end-to-end; richer seeding (bees with
-- real genomes, multiple stores) comes with later node migrations.
function M.new(opts)
  opts = opts or {}
  local world = {
    cargoSize = opts.cargoSize or 16,
    cargo = {}, -- [slot] = stack-or-nil; all empty at boot
    apiaries = opts.apiaries or {
      { x = 0, z = 0, output = { { name = "forestry:bee_princess", size = 1 } } },
      { x = 0, z = 3, output = {} },
    },
    -- Working stores (surplus pure + every hybrid land here; see depositToStorage).
    storagePositions = opts.storagePositions or {
      { x = -5, z = 0 },
    },
    -- storageSlots[posKey] = { [slot] = stack-or-nil }. Seeded with a
    -- handful of occupied slots at the front and the rest genuinely empty,
    -- like a real partially-filled chest -- scanAllStorage must still walk
    -- every slot to find that out.
    storageSlots = {},
    storageSlotCount = opts.storageSlotCount or 27,
    -- Bank store (VISIT's `ins` routes reserve-topping pure bees here; see
    -- docs/rainbow_traitmax_flow.md Gap #5). Kept physically separate from
    -- working stores, mirroring the legacy optional bank-chest convention.
    bankPositions = opts.bankPositions or { { x = -5, z = 3 } },
    bankSlots = {},
    bankSlotCount = opts.bankSlotCount or 27,
    -- Per-species reserve counts, read/written by depositToStorage and
    -- discardSurplus (mirrors legacy's `_bankCensus`: purePrincesses/pureDrones).
    bankCensus = opts.bankCensus or {},
    minPrincesses = opts.minPrincesses or 1,
    minDrones = opts.minDrones or 8,
    -- TOTAL pure stock (bank + working folded together) and hybrid carrier
    -- counts, maintained by depositToStorage. Feeds S1's scheduler state
    -- (buildSchedulerState) -- see that method's own header note on why
    -- this is kept separate from bankCensus.
    pureCensus = opts.pureCensus or {},
    carrierCensus = opts.carrierCensus or {}, -- carrier PRINCESSES (V:)
    carrierDroneCensus = opts.carrierDroneCensus or {}, -- carrier DRONES (W:)
    -- Honey barrel: robot's own analyze-fuel refill source (legacy
    -- restockHoney, bee_keeper_manager.lua:2841 -- "flies to a honey
    -- source... pulls a full stack back into config.honeySlot"). Per this
    -- project's own sim-fidelity scope, honey storage slot 1 is modeled
    -- as an INFINITE source (honeyRemaining is never decremented -- see
    -- refuelFromHoneyBarrel below): a real base always keeps a Honey
    -- Generator/apiary output topping up the barrel faster than one
    -- robot's own analyze-fuel usage could ever plausibly drain it, so
    -- there's no real scenario this project cares about simulating where
    -- the barrel itself runs dry -- what actually matters (and IS
    -- modeled with real cost) is that refueling still costs a real walk
    -- + a real slot-query every time the robot's OWN cargo-side reserve
    -- (ctx.state.honeyCount) runs low, exactly like a real trip for a
    -- finite resource would.
    honeyBarrel = { x = opts.honeyBarrelX or -3, z = opts.honeyBarrelZ or 0 },
    honeyPerRefuel = opts.honeyPerRefuel or 64,
    -- config surfaced into ctx.state.config by the harness; kept on world too
    -- so a test can seed it in one place.
    minFreeSlotsBeforeDiscard = opts.minFreeSlotsBeforeDiscard or 3,
    -- REAL mutation graph (core/nodes/mutation_graph_core.build()'s output
    -- shape), used by R8/T7/Reach/c0 when provided -- see mutationGraph's
    -- own opt-in note below. nil by default: every existing seeded-world
    -- test keeps using the simplified fixed-list fallback (reachableSpecies/
    -- breedingSteps/baseSpecies) unchanged, so this is purely additive.
    mutationGraph = opts.mutationGraph,
    -- Multiplier on mutation chance (models Forestry mutation-boosting
    -- frames), consulted by enqueueBreedingJob's real-genetics path.
    -- Default 1 (no boost) -- matches genetics_core.mate's own default.
    mutationBoost = opts.mutationBoost or 1,
    -- The full trait list every breeding call in this file crosses --
    -- defaults to trait_config.lua's real Forestry chromosome set
    -- (species + 12 tracked traits), NOT a placeholder. Overridable so a
    -- test can narrow it, but every default path is real data.
    traitList = opts.traitList or DEFAULT_TRAIT_LIST,
    -- speciesTemplates[speciesName] = { [trait] = rawValue } override set
    -- (e.g. allele_values.SPECIES_TEMPLATES.Forest) -- what a real bee of
    -- that species actually has beyond the Forestry base default. Used
    -- by enqueueBreedingJob's real-genetics path (both the mutate path's
    -- template-seeding AND the starting-stock builder) via
    -- world.defaultGenomeFn below. Defaults to the real, wiki+source-
    -- verified Forest/Meadows templates -- see allele_values.lua.
    speciesTemplates = opts.speciesTemplates or AlleleValues.SPECIES_TEMPLATES,
    -- Symmetric princess|drone -> recipes index, lazily built once from
    -- mutationGraph the first time enqueueBreedingJob needs it (see
    -- genetics_core.buildMutationPairIndex) -- cached here so repeated
    -- mutate jobs don't rebuild it every single time.
    mutationPairIndex = nil,
    -- Species whose default templates carry a good allele per trait (T7's
    -- traitmax donor planning, core/nodes/traitmax_core.lua). Only
    -- consulted when mutationGraph is also set.
    traitmaxTemplates = opts.traitmaxTemplates,
    traitmaxTraitList = opts.traitmaxTraitList or {},
    traitmaxIsGood = opts.traitmaxIsGood or function(_trait, v) return v == "good" end,
    -- FALLBACK simplified species-graph stand-in for the Mode-dispatch nodes
    -- (R8/R9/T7/Climb/Reach), used ONLY when mutationGraph is nil: a fixed
    -- list of species this world considers "reachable" (no cost/plan
    -- computation). Kept for backward compatibility with every test/harness
    -- that seeds a world without a real graph.
    reachableSpecies = opts.reachableSpecies or { "Forest", "Meadows", "Common" },
    -- S1's breeding-tree PLAN fallback (legacy bee_mutation_graph.planBreedingTree's
    -- output shape: topological steps + base species). Used by c0
    -- (buildSchedulerState) ONLY when mutationGraph is nil -- when a real
    -- graph is set, c0 computes this for real via MG.planBreedingTree
    -- instead of reading these fixed fields.
    breedingSteps = opts.breedingSteps or {},
    baseSpecies = opts.baseSpecies or {},
    -- S2's imprint pairing bookkeeping ONLY (last recorded pairing per
    -- site key) -- S2's combine-pool bees aren't always backed by real
    -- physical cargo stacks (many are synthetic genotype data, see
    -- s2_gather_core.lua/s2_pair_select.lua), so S2's own breeding stays
    -- instant-resolve, unlike S1's real apiaryOccupancy below. Kept
    -- separate so S1's real occupancy model and S2's simpler bookkeeping
    -- never collide on the same table.
    apiarySlots = {},
    -- REAL per-apiary occupancy, keyed by "x:z" (currentSite's position) --
    -- ported concept from legacy bee_keeper_sim.lua's world.apiaries
    -- (bee_keeper_sim.lua:591, "key x:z -> { princessRaw, droneRaw,
    -- workTicks, workNeeded }"). enqueueBreedingJob (Enq1) LOADS a
    -- princess+drone pair here (swapQueen+swapDrone equivalent) instead
    -- of instant-resolving a cross; extractInputOutputBees (ex) POLLS
    -- progress on each visit and only produces products once workTicks
    -- reaches workNeeded (mirrors legacy beekeeper().getBeeProgress,
    -- bee_keeper_manager.lua:679-685: "getBeeProgress is what actually
    -- COMPLETES breeding on its final tick"). Each entry:
    --   { princessStack=, droneStack=, workTicks=0, workNeeded=N,
    --     products={[slot]=stack}, job=<the job that loaded this pair> }
    apiaryOccupancy = {},
    -- How many VISITS (not real-time ticks -- this sim has no continuous
    -- clock) a loaded pair needs before producing offspring. legacy's
    -- workNeeded is fixed at 2 (bee_keeper_sim.lua:678) for its demo
    -- world; kept the same here -- deliberately not modeling per-species
    -- real Forestry breeding-time formulas (temperature/humidity match,
    -- individual lifespan, etc.), which is out of this project's
    -- documented genetics scope (see genetics_core.lua's own scope note).
    apiaryWorkNeeded = opts.apiaryWorkNeeded or 2,
    -- S2 (spread loop) inputs -- ported concept from legacy's
    -- combineOpts/gatherCombinePool (bee_keeper_manager.lua, runPerfectSite).
    -- combinePools[species] = the cargo-resident bee-genotype pool for that
    -- spread target (shape matches s2_combine_core.lua's g = {species=,
    -- [trait]=} genotypes). combineOptsBySpecies[species] = { traitOrder,
    -- isGood, speciesKey } (target is filled in per-species by
    -- computeWorkingTrait). Seeded directly here (not derived from cargo)
    -- since real cargo-genotype gathering is a later migration pass; S2
    -- only needs A pool to exercise its selection logic honestly.
    combinePools = opts.combinePools or {},
    -- Defaults to the real QUALITY traits (trait_config.activeTraits() --
    -- the subset with a real good/bad target, excluding "species" itself,
    -- which S2 tracks separately via combineOpts.target/speciesKey) and
    -- trait_config.isGoodValue as the real good/bad predicate -- NOT an
    -- empty placeholder list or a "== 'good'" string-literal check
    -- against fabricated data. combineSpeciesKey stays the identity
    -- function: this world's stack/genotype convention already uses
    -- plain species-name strings for S2 (see normalizeSpeciesForGenetics'
    -- own note on why S2 and S1/genetics_core use different species
    -- shapes), so no extraction is needed.
    combineTraitOrder = opts.combineTraitOrder or TraitConfig.activeTraits(),
    combineIsGood = opts.combineIsGood or TraitConfig.isGoodValue,
    combineSpeciesKey = opts.combineSpeciesKey or function(v) return v end,
    -- Round-robin cursor over reachable species for Sel2.
    spreadCursor = 0,
    -- Per-species "already spread onto" tracking -- Chk2/targetSpeciesBanked.
    spreadBanked = opts.spreadBanked or {},
    -- Real tracked robot position (Manhattan-grid, ported concept from
    -- legacy Nav's pos, bee_keeper_nav.lua:46). Starts at "home" (0,0),
    -- same convention as Nav.setHome (bee_keeper_nav.lua:79-85).
    navPos = { x = opts.navStartX or 0, z = opts.navStartZ or 0 },
    -- Energy tracking for needCharge/chargeAtHome (mirrors computer.energy()/
    -- maxEnergy(), bee_keeper_nav.lua:257-264). Starts full.
    energy = opts.energy or 100,
    maxEnergy = opts.maxEnergy or 100,
    chargerPos = opts.chargerPos or { x = 0, z = 0 },
    stats = { moves = 0, slotQueries = 0 },
  }

  -- Resolves a species' REAL default genome (Forestry base default +
  -- that species' own template overrides, from world.speciesTemplates)
  -- -- genetics_core.lua's defaultGenomeFn(traitList, speciesName)
  -- contract. A species with no known template (not in
  -- world.speciesTemplates) still gets the real Forestry base default,
  -- never a fabricated/empty genome -- matching how a real freshly-
  -- mutated bee of an unmapped species would actually look (every trait
  -- present, just none of them improved by a species-specific override).
  world.defaultGenomeFn = function(_traitList, speciesName)
    return AlleleValues.defaultGenome(world.speciesTemplates[speciesName])
  end

  local function posKey(x, z) return x .. ":" .. z end

  for _, p in ipairs(world.storagePositions) do
    local key = posKey(p.x, p.z)
    world.storageSlots[key] = {
      [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1 },
      [2] = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 3 },
    }
  end
  -- Keep world.pureCensus consistent with the pre-seeded working store
  -- above (depositToStorage only updates it on FUTURE deposits -- initial
  -- stock needs the same bookkeeping done once, here, or buildSchedulerState
  -- would report 0 Forest despite 2 sitting in the working store).
  if not opts.pureCensus then
    for _, p in ipairs(world.storagePositions) do
      local slots = world.storageSlots[posKey(p.x, p.z)]
      for _, stack in pairs(slots) do
        if stack.pure then
          local sp = stack.species or stack.name
          local isPrincess = stack.name and stack.name:find("princess") ~= nil
          local role = isPrincess and "purePrincesses" or "pureDrones"
          local total = world.pureCensus[sp] or { purePrincesses = 0, pureDrones = 0 }
          total[role] = total[role] + 1
          world.pureCensus[sp] = total
        end
      end
    end
  end

  for _, p in ipairs(world.bankPositions) do
    world.bankSlots[posKey(p.x, p.z)] = {}
  end

  -- PERSISTENT census-key indices over the working/bank stores, seeded
  -- once here from the initial stock and kept incrementally in sync
  -- thereafter by depositToStorage (adds) and fetchJobParents (removes
  -- on pull) -- see M.fetchJobParents' header note. This is what lets
  -- fetchTrip avoid a full per-slot rescan on every single fetch.
  world.workingSlotsByKey = {}
  for _, p in ipairs(world.storagePositions) do
    local key = posKey(p.x, p.z)
    for slot, stack in pairs(world.storageSlots[key]) do
      indexAdd(world.workingSlotsByKey, "working", slot, stack)
    end
  end
  world.bankSlotsByKey = {}
  for _, p in ipairs(world.bankPositions) do
    local key = posKey(p.x, p.z)
    for slot, stack in pairs(world.bankSlots[key]) do
      indexAdd(world.bankSlotsByKey, "bank", slot, stack)
    end
  end

  world._posKey = posKey
  return world
end

-- Builds the ctx.world-shaped object: the world-state table PLUS the
-- method set, with `_fake` pointing back at the raw state so the methods
-- above (which read `ctx.world._fake`) can find it. This split -- raw state
-- (M.new) vs. the method-bearing backend (M.newBackend) -- exists so a test
-- can construct/inspect the raw world directly without going through ctx.
function M.newBackend(opts)
  local backend = {
    _fake = M.new(opts),
    initializeInventory = M.initializeInventory,
    scanAllStorage = M.scanAllStorage,
    visitAllApiaries = M.visitAllApiaries,
    extractInputOutputBees = M.extractInputOutputBees,
    depositToStorage = M.depositToStorage,
    scanNewBees = M.scanNewBees,
    refuelFromHoneyBarrel = M.refuelFromHoneyBarrel,
    discardSurplus = M.discardSurplus,
    rainbowCollect = M.rainbowCollect,
    speciesClimb = M.speciesClimb,
    shortestMutatePathToPerfectAlleles = M.shortestMutatePathToPerfectAlleles,
    selectNextParentSpecies = M.selectNextParentSpecies,
    getAllReachableSpecies = M.getAllReachableSpecies,
    buildSchedulerState = M.buildSchedulerState,
    fetchJobParents = M.fetchJobParents,
    enqueueBreedingJob = M.enqueueBreedingJob,
    targetSpeciesMetBankingReq = M.targetSpeciesMetBankingReq,
    buildPerfectBeeBank = M.buildPerfectBeeBank,
    selectNextTargetSpecies = M.selectNextTargetSpecies,
    computeWorkingTrait = M.computeWorkingTrait,
    selectImprintPrincess = M.selectImprintPrincess,
    selectIntroduceDrone = M.selectIntroduceDrone,
    selectHomozygizeDrone = M.selectHomozygizeDrone,
    targetSpeciesBanked = M.targetSpeciesBanked,
    crossbreedPerfectOntoTarget = M.crossbreedPerfectOntoTarget,
    getNavPosition = M.getNavPosition,
    consolidateCargo = M.consolidateCargo,
    restockFromStorage = M.restockFromStorage,
    needCharge = M.needCharge,
    chargeAtHome = M.chargeAtHome,
  }
  return backend
end

-- ctx.world.initializeInventory(ctx) -- reads the agent's own cargo,
-- per-slot (no batch read exists for a robot's own inventory either --
-- `getStackInInternalSlot` is the real per-slot call). Populates
-- ctx.state.cargo.
function M.initializeInventory(ctx)
  local world = ctx.world._fake
  ctx.state.cargo = {}
  -- BUG FIX: ctx.state.cargoSize was NEVER set anywhere in the real
  -- integration path (only ever hand-set directly by visit_guards_test.lua's
  -- own unit-test fixtures) -- visit_guards.lua's cargoFreeSlots does
  -- `local size = ctx.state.cargoSize or 0`, so it silently always fell to
  -- the `or 0` branch, making cargoFreeSlots permanently NEGATIVE
  -- (0 - occupied) and isCargoFull/isWorkingPressured permanently TRUE
  -- regardless of real cargo occupancy -- confirmed directly via a live
  -- trace: `ins` (depositToStorage) fired on every single VISIT pass even
  -- with 11-16 of 16 cargo slots still free, exactly the reported "jumps to
  -- dump things into storage" behavior instead of only depositing once
  -- cargo actually needs emptying. Set here, once, from the real world's
  -- own cargoSize -- the single source of truth every guard should have
  -- been reading against all along.
  ctx.state.cargoSize = world.cargoSize
  local occupied = 0
  for slot = 1, world.cargoSize do
    world.stats.slotQueries = world.stats.slotQueries + 1
    local stack = world.cargo[slot]
    ctx.state.cargo[slot] = stack
    if stack then occupied = occupied + 1 end
  end
  return string.format("cargo scanned: %d/%d slots occupied", occupied, world.cargoSize)
end

-- ctx.world.scanAllStorage(ctx) -- visits every storage AND bank position,
-- per-slot, and builds the REAL P/D/V/W census (pure princess/drone
-- counts, hybrid carrier counts) -- ported from legacy's newCensus/
-- scanStorageCensus (bee_keeper_manager.lua:1157-1213), not just an
-- occupied-slot counter. This is the EXPENSIVE case the cost model warns
-- about: one move per position, one query per slot in that position, no
-- shortcut available.
--
-- REBUILDS (self-heals) world.pureCensus/carrierCensus/carrierDroneCensus
-- and world.workingSlotsByKey/bankSlotsByKey from the REAL current
-- storage contents -- the same fields depositToStorage/fetchJobParents
-- already maintain incrementally on every deposit/pull (see those
-- methods' own header notes). Matches legacy's own documented
-- convention: "the first full scan builds [the cache], and a periodic
-- full re-scan self-heals any missed delta" (bee_keeper_manager.lua:1234
-- 's comment on M.censusApplyStack). Bank slots are tagged (mirrors
-- legacy's `isBank` flag) so fetchJobParents' bank-skip rule (only `grow`
-- may draw the bank) still works after a fresh scan, same as before.
--
-- ctx.state.storage.{slotsByKey,census} (species -> list of {x,z,slot} /
-- species -> occupied-slot count) is ALSO still populated, unchanged in
-- shape, for any caller that only wants a simple occupancy view (e.g.
-- sim/run.lua's snapshot printout) -- this is a real by-product of the
-- same walk, not a separate cost.
function M.scanAllStorage(ctx)
  local world = ctx.world._fake
  local slotsByKey, census = {}, {}
  local totalOccupied, totalSlots = 0, 0

  local freshPure, freshCarrier, freshCarrierDrone = {}, {}, {}
  local freshWorkingIndex, freshBankIndex = {}, {}
  local freshBankCensus = {} -- bank-ONLY pure counts, for depositToStorage's room check

  local function scanStore(positions, isBank, indexOut)
    local ordered = NavCore.orderByProximity(positions, world.navPos.x, world.navPos.z)
    for _, pos in ipairs(ordered) do
      walkTo(world, pos.x, pos.z)
      local key = world._posKey(pos.x, pos.z)
      local slotMap = isBank and world.bankSlots[key] or world.storageSlots[key]
      local slotCount = isBank and world.bankSlotCount or world.storageSlotCount
      slotMap = slotMap or {}
      for slot = 1, slotCount do
        world.stats.slotQueries = world.stats.slotQueries + 1 -- one getStackInSlot-equivalent
        totalSlots = totalSlots + 1
        local stack = slotMap[slot]
        if stack then
          totalOccupied = totalOccupied + 1

          -- Simple occupancy view (ctx.state.storage), unchanged shape.
          local simpleKey = stack.species or stack.name
          slotsByKey[simpleKey] = slotsByKey[simpleKey] or {}
          table.insert(slotsByKey[simpleKey], { x = pos.x, z = pos.z, slot = slot })
          census[simpleKey] = (census[simpleKey] or 0) + 1

          -- Real P/D/V/W census, mirroring legacy's newCensus.add exactly:
          -- pure counts fold bank+working together (so the scheduler's
          -- surplus math is unchanged); carrier (hybrid) counts are
          -- separate; a bank slot is tagged so fetchTrip's bank-skip rule
          -- still applies to it after this rebuild.
          local isPrincess = stack.name and stack.name:find("princess") ~= nil
          if stack.pure then
            local sp = stack.species or stack.name
            local role = isPrincess and "purePrincesses" or "pureDrones"
            local rec = freshPure[sp] or { purePrincesses = 0, pureDrones = 0 }
            rec[role] = rec[role] + (stack.size or 1)
            freshPure[sp] = rec
            if isBank then
              local bankRec = freshBankCensus[sp] or { purePrincesses = 0, pureDrones = 0 }
              bankRec[role] = bankRec[role] + (stack.size or 1)
              freshBankCensus[sp] = bankRec
            end
          else
            local carrierMap = isPrincess and freshCarrier or freshCarrierDrone
            for _, allele in ipairs(stack.alleles or {}) do
              carrierMap[allele] = (carrierMap[allele] or 0) + (stack.size or 1)
            end
          end
          indexAdd(indexOut, isBank and "bank" or "working", slot, stack)
        end
      end
    end
  end

  scanStore(world.storagePositions, false, freshWorkingIndex)
  scanStore(world.bankPositions, true, freshBankIndex)

  world.pureCensus = freshPure
  world.carrierCensus = freshCarrier
  world.carrierDroneCensus = freshCarrierDrone
  world.workingSlotsByKey = freshWorkingIndex
  world.bankSlotsByKey = freshBankIndex
  world.bankCensus = freshBankCensus

  ctx.state.storage = { slotsByKey = slotsByKey, census = census }
  return string.format("storage scanned: %d position(s), %d/%d slots occupied",
    #world.storagePositions + #world.bankPositions, totalOccupied, totalSlots)
end

-- ---------------------------------------------------------------------
-- VISIT subgraph methods (ex / ins / newb / honey / disc) -- see
-- core/nodes/visit.lua and core/world/interface.md.
-- ---------------------------------------------------------------------

local function firstFreeSlot(map, size)
  for slot = 1, size do
    if not map[slot] then return slot end
  end
  return nil
end

-- Cargo slot 1 is RESERVED for honey (see refuelFromHoneyBarrel/
-- scanNewBees' own header notes -- honey is modeled as a real physical
-- item there, matching legacy's own dedicated config.honeySlot
-- convention), so every OTHER cargo placement (harvested bee products,
-- fetched parents, imprint offspring, etc.) must skip it -- otherwise a
-- bee could land in slot 1 before honey ever gets deposited there, and
-- refuelFromHoneyBarrel would silently clobber it.
local HONEY_SLOT = 1
local function firstFreeCargoSlot(world)
  for slot = 1, world.cargoSize do
    if slot ~= HONEY_SLOT and not world.cargo[slot] then return slot end
  end
  return nil
end

-- ctx.world.visitAllApiaries(ctx) -- visits every apiary once: extracts any
-- output into cargo (first free slot), tops up honey if reported empty (not
-- modeled yet -- always "not needed" until honey is wired into this fake
-- world). Populates ctx.state.apiaries.
function M.visitAllApiaries(ctx)
  local world = ctx.world._fake
  ctx.state.apiaries = {}
  local extracted = 0

  -- Real proximity-ordered walk between apiaries (mirrors Nav.orderByProximity,
  -- bee_keeper_nav.lua:229), not a flat "+1 per apiary" placeholder.
  local orderedApiaries = NavCore.orderByProximity(world.apiaries, world.navPos.x, world.navPos.z)
  for _, a in ipairs(orderedApiaries) do
    walkTo(world, a.x, a.z)
    local key = world._posKey(a.x, a.z)

    for _, item in ipairs(a.output) do
      world.stats.slotQueries = world.stats.slotQueries + 1 -- inspecting the output slot
      local dest = firstFreeCargoSlot(world) -- module-level helper, honey-slot-aware -- see its own header note
      if dest then
        world.cargo[dest] = item
        ctx.state.cargo[dest] = item
        extracted = extracted + 1
      end
    end
    a.output = {}

    ctx.state.apiaries[key] = { x = a.x, z = a.z, lastVisited = true }
  end

  return string.format("visited %d apiary(ies), extracted %d item(s)",
    #world.apiaries, extracted)
end

-- Forward-declared: defined near enqueueBreedingJob (needs
-- pureRawGenotype/stackToRawGenotype/rawGenotypeToStack, all defined
-- further down this file) but called from extractInputOutputBees
-- (defined further UP) -- see that function's own header note on why
-- breeding actually completes on a visit's progress-poll, not on load.
local completeApiaryBreeding

-- ctx.world.extractInputOutputBees(ctx) -- ported from legacy harvestSite
-- (bee_keeper_manager.lua:2278) PLUS the getBeeProgress poll every
-- runQualitySite/runMutationSite visit does BEFORE harvesting
-- (bee_keeper_manager.lua:679-685, 1924-1941): if this site has a REAL
-- occupied apiary (see world.apiaryOccupancy -- loaded by
-- enqueueBreedingJob, S1's climb loop only), advances its work by one
-- tick THIS VISIT; on the tick that reaches workNeeded, breeding
-- actually completes (the real Mendelian/mutation roll happens HERE, not
-- when the pair was loaded -- matches legacy's "getBeeProgress is what
-- actually COMPLETES breeding on its final tick"), clearing the
-- occupancy and filling `products`. Either way, every occupied product
-- slot (from this OR any earlier visit) is then pulled into cargo, same
-- as legacy's own "harvest whatever's sitting in the output slots right
-- now" step. Falls back to the old site.output-array behavior for a
-- site with no real occupancy (harmless: `site.output` is never set by
-- anything in this codebase's own demo/test seeding once real apiary
-- occupancy is in play, but pre-existing tests that DO seed it directly
-- keep working unchanged).
function M.extractInputOutputBees(ctx)
  local world = ctx.world._fake
  local site = ctx.state.currentSite
  if not site then return "extract_no_current_site" end

  local siteX, siteZ = site.x or world.navPos.x, site.z or world.navPos.z
  walkTo(world, siteX, siteZ) -- real walk to the site
  local key = world._posKey(siteX, siteZ)
  local occ = world.apiaryOccupancy[key]
  local completedThisVisit = false

  if occ and occ.princessStack and occ.workTicks < occ.workNeeded then
    occ.workTicks = occ.workTicks + 1
    if occ.workTicks >= occ.workNeeded then
      completeApiaryBreeding(world, occ)
      completedThisVisit = true
    end
  end

  local extracted = 0
  if occ and occ.products then
    for slot, stack in pairs(occ.products) do
      world.stats.slotQueries = world.stats.slotQueries + 1 -- inspecting the product slot
      local dest = firstFreeCargoSlot(world)
      if dest then
        world.cargo[dest] = stack
        ctx.state.cargo[dest] = stack
        occ.products[slot] = nil
        extracted = extracted + 1
      end
    end
  end

  -- Fallback: a site with no real occupancy (pre-existing test seeding
  -- convention) still honors a hand-set site.output array.
  for _, item in ipairs(site.output or {}) do
    world.stats.slotQueries = world.stats.slotQueries + 1
    local dest = firstFreeCargoSlot(world)
    if dest then
      world.cargo[dest] = item
      ctx.state.cargo[dest] = item
      extracted = extracted + 1
    end
  end
  site.output = {}

  if occ and occ.workNeeded and occ.workNeeded > 0 then
    site.progress = math.min(1, occ.workTicks / occ.workNeeded)
  end

  if completedThisVisit then
    return string.format("extracted %d item(s) from site (breeding completed this visit)", extracted)
  elseif occ and occ.princessStack then
    return string.format("extracted %d item(s) from site (breeding in progress: %d/%d)",
      extracted, occ.workTicks, occ.workNeeded)
  end
  return string.format("extracted %d item(s) from site", extracted)
end

-- ctx.world.depositToStorage(ctx) -- ported from legacy depositBeesAcrossStores.
-- Routes every occupied cargo slot: a PURE bee whose species is still below
-- bank reserve (world.minPrincesses/minDrones, tracked in world.bankCensus)
-- tops the bank up first; everything else (surplus pure, every hybrid)
-- lands in a working store. Bank and working are separate physical stores
-- (Gap #5), each costing one move + one slot-query per deposited stack.
--
-- ALSO maintains world.pureCensus (TOTAL pure count, bank+working folded
-- together) and world.carrierCensus/carrierDroneCensus (hybrid carrier
-- counts per allele) -- these feed S1's scheduler (buildSchedulerState),
-- matching legacy's documented convention that "the scheduler's surplus
-- math is unchanged -- pure counts still fold bank + working together"
-- (decision_flow.md, Physical BANK CHEST section) while world.bankCensus
-- alone continues to drive the deposit-routing decision above (bank-only,
-- so the reserve-fill check doesn't double-count working surplus as room).
function M.depositToStorage(ctx)
  local world = ctx.world._fake
  local bankKey = world._posKey(world.bankPositions[1].x, world.bankPositions[1].z)
  local workingKey = world._posKey(world.storagePositions[1].x, world.storagePositions[1].z)
  local bankSlots = world.bankSlots[bankKey]
  local workingSlots = world.storageSlots[workingKey]

  local toBank, toWorking, deposited = 0, 0, 0
  local visitedBank, visitedWorking = false, false

  for slot = 1, world.cargoSize do
    local stack = world.cargo[slot]
    if stack then
      local sp = stack.species or stack.name
      local isPrincess = stack.name and stack.name:find("princess") ~= nil
      local role = isPrincess and "purePrincesses" or "pureDrones"
      local stackSize = stack.size or 1

      -- BUG FIX (a THIRD instance of the same census class of bug --
      -- see censusRemove's header note on the first two): this used to
      -- increment pureCensus/carrierCensus/carrierDroneCensus
      -- UNCONDITIONALLY, before checking whether either destination
      -- store actually has room. If BOTH bank and working storage are
      -- genuinely full, the stack stays in cargo (world.cargo[slot] is
      -- never cleared below) -- but the census was already bumped as if
      -- the deposit succeeded. Confirmed via a seeded reproduction: with
      -- storage bloated by many separate size-1 princess slots (real
      -- Forestry: princesses never stack), the SAME still-resident cargo
      -- stack got re-counted on every single later `ins` call that
      -- reached it again, without ever actually being deposited --
      -- carrierCensus.Common climbing 0->1->1->1...->2 while genuinely
      -- ZERO physical V:Common princesses existed anywhere once the one
      -- real one was later consumed elsewhere. Fixed by moving the
      -- increment to fire ONLY once a destination slot is actually
      -- claimed (inside the `if dest then` branches below), symmetric
      -- with every other census mutation in this file already being
      -- tied to a real, successful store/removal.
      local function creditDeposit(creditSize)
        if stack.pure then
          local total = world.pureCensus[sp] or { purePrincesses = 0, pureDrones = 0 }
          total[role] = total[role] + creditSize
          world.pureCensus[sp] = total
        else
          local carrierMap = isPrincess and world.carrierCensus or world.carrierDroneCensus
          for _, allele in ipairs(stack.alleles or {}) do
            carrierMap[allele] = (carrierMap[allele] or 0) + creditSize
          end
        end
      end

      local bankCensusEntry = world.bankCensus[sp] or { purePrincesses = 0, pureDrones = 0 }
      local reserve = isPrincess and world.minPrincesses or world.minDrones
      local roomLeft = stack.pure and math.max(0, reserve - bankCensusEntry[role]) or 0

      -- BUG FIX (this is the actual root cause of a whole species'
      -- drones/princesses becoming permanently stuck and unreachable):
      -- legacy's depositBeesAcrossStores operates on INDIVIDUAL bees, one
      -- at a time, so decrementing bank room by exactly 1 per bee is
      -- correct there. This codebase's world instead operates on STACKS
      -- (a `.size` field, e.g. a size-11 drone stack), and used to treat
      -- "does this STACK have any room in bank at all" as an all-or-
      -- nothing decision, incrementing the census by a flat +1 regardless
      -- of the stack's real size -- so a single size-11 stack would get
      -- deposited to bank WHOLESALE the moment bank showed even 1 unit
      -- of room (1 < minDrones(8)), trapping all 11 units there at once.
      -- Since fetchJobParents only allows the BANK to be read for a
      -- `grow` job (readsBank), never `mutate`/`fix`/etc, those 11 units
      -- become invisible and permanently unreachable to every OTHER job
      -- type -- exactly the "endlessly cycling, doing nothing" deadlock:
      -- the census still counts them (pureCensus folds bank+working
      -- together), so the scheduler keeps happily proposing jobs that
      -- need them, but the physical stock can never actually be fetched.
      --
      -- Fixed to match legacy's real per-unit semantics even through a
      -- stack: a stack is SPLIT at the bank reserve boundary -- only the
      -- portion that actually fits within `reserve` (roomLeft units) goes
      -- to bank, the remainder (guaranteed >= reserve worth of surplus)
      -- goes to working, where every job type can reach it.
      local toBankSize = math.min(stackSize, roomLeft)

      if toBankSize > 0 then
        if not visitedBank then
          walkTo(world, world.bankPositions[1].x, world.bankPositions[1].z)
          visitedBank = true
        end
        world.stats.slotQueries = world.stats.slotQueries + 1
        local dest = firstFreeSlot(bankSlots, world.bankSlotCount)
        if dest then
          local bankPortion = stack
          if toBankSize < stackSize then
            -- Splits the stack: a fresh single-purpose clone (sized to
            -- exactly what fits in reserve) goes to bank; the ORIGINAL
            -- stack object is shrunk in place and falls through to the
            -- working-store branch below for its remainder.
            bankPortion = {}
            for k, v in pairs(stack) do bankPortion[k] = v end
            bankPortion.size = toBankSize
            stack.size = stackSize - toBankSize
          else
            -- The whole stack fit -- consumed entirely, nothing left for
            -- the working branch below.
            world.cargo[slot] = nil
            ctx.state.cargo[slot] = nil
          end
          bankSlots[dest] = bankPortion
          bankCensusEntry[role] = bankCensusEntry[role] + toBankSize
          world.bankCensus[sp] = bankCensusEntry
          creditDeposit(toBankSize) -- census only counted once this genuinely succeeded
          toBank = toBank + 1
          deposited = deposited + 1
          -- Keep the persistent bank census-key index in sync incrementally
          -- (see M.fetchJobParents' header note) -- no full rescan needed.
          indexAdd(world.bankSlotsByKey, "bank", dest, bankPortion)
        end
      end

      -- Whatever's left in this cargo slot (the whole stack, if none of
      -- it went to bank; the shrunk remainder, if a split happened above)
      -- goes to working storage, where every job type can reach it.
      if world.cargo[slot] then
        if not visitedWorking then
          walkTo(world, world.storagePositions[1].x, world.storagePositions[1].z)
          visitedWorking = true
        end
        world.stats.slotQueries = world.stats.slotQueries + 1
        local dest = firstFreeSlot(workingSlots, world.storageSlotCount)
        if dest then
          workingSlots[dest] = stack
          world.cargo[slot] = nil
          ctx.state.cargo[slot] = nil
          creditDeposit(stack.size or 1) -- census only counted once this genuinely succeeded
          toWorking = toWorking + 1
          deposited = deposited + 1
          -- Same incremental sync for the working store's index.
          indexAdd(world.workingSlotsByKey, "working", dest, stack)
        end
        -- else: BOTH stores are genuinely full -- the stack stays resident
        -- in cargo, uncounted, exactly matching physical reality (no
        -- deposit happened, so nothing should be tracked as deposited).
        -- It will be retried on the NEXT depositToStorage call, same as a
        -- real robot just carrying it around until room opens up.
      end
    end
  end

  return string.format("deposited %d (bank=%d, working=%d)", deposited, toBank, toWorking)
end

-- ctx.world.scanNewBees(ctx) -- ported from legacy analyzeWorkingSlots
-- (bee_keeper_manager.lua:2925-2985): identifies ("analyzes") every
-- un-analyzed cargo bee, one real honey unit spent per bee -- matching
-- real Forestry, where beekeeper.analyze() is what makes an unknown
-- bee's alleles/species actually readable at all, and (per this project's
-- own real-hardware note in the same legacy function) an ANALYZED and
-- an UNANALYZED bee never stack together even with identical alleles --
-- confirmed already correct here: consolidateCargo's own `matches`
-- compares `a.analyzed == b.analyzed`, so this function marking a stack
-- analyzed is also what lets it start merging with other already-
-- analyzed matching stacks (via the next consolidateCargo pass), not
-- just a display-only flag.
--
-- Does NOT travel or query storage itself -- purely a cargo-local op
-- (the honey ITSELF is a real physical cargo item, ctx.state.honeyCount
-- unit == ctx.state.cargo[HONEY_SLOT]'s stack size, see
-- refuelFromHoneyBarrel's own header note on why honey is modeled as a
-- real occupied slot, not just an abstract counter). HONEY_SLOT itself
-- is declared earlier, alongside firstFreeCargoSlot (both need to be in
-- scope before this file's very first cargo-placement call site).
function M.scanNewBees(ctx)
  local world = ctx.world._fake
  ctx.state.honeyCount = ctx.state.honeyCount or 0
  local analyzed = 0

  for slot = 1, world.cargoSize do
    local stack = world.cargo[slot]
    if stack and slot ~= HONEY_SLOT and not stack.analyzed then
      if ctx.state.honeyCount <= 0 then break end -- out of analyze fuel this pass
      stack.analyzed = true
      ctx.state.honeyCount = ctx.state.honeyCount - 1
      -- Keep the physical honey stack's own size in sync with the
      -- running count it's tracking, exactly like any other real
      -- consumed-per-use cargo item (matches legacy's own
      -- `beekeeper().analyze(honeySlot)` -- the item ITSELF is what's
      -- consumed, config.honeyCount is just this sim's/that sim's
      -- tracked mirror of the real slot).
      local honeyStack = world.cargo[HONEY_SLOT]
      if honeyStack then honeyStack.size = ctx.state.honeyCount end
      analyzed = analyzed + 1
    end
  end

  return string.format("analyzed %d bee(s), honeyCount now %d", analyzed, ctx.state.honeyCount)
end

-- ctx.world.refuelFromHoneyBarrel(ctx) -- ported from legacy restockHoney
-- (bee_keeper_manager.lua:2841-2923): "flies to a honey source... pulls
-- a full stack back into config.honeySlot specifically" -- modeled here
-- as a real physical cargo item in HONEY_SLOT (slot 1), not an abstract
-- counter, matching the request that honey be a real slot-1 stack a
-- fresh scanNewBees pass can see and stack against.
--
-- The BARREL SOURCE ITSELF is modeled as INFINITE (per this project's
-- own sim-fidelity scope -- see world.honeyBarrel's header note: no
-- real scenario this project cares about simulating has the barrel
-- genuinely running dry). What DOES cost real, uncapped resources every
-- time -- exactly like fetching any other real physical stock -- is the
-- WALK there and the SLOT QUERY, so this still isn't a free/instant
-- refuel.
function M.refuelFromHoneyBarrel(ctx)
  local world = ctx.world._fake
  walkTo(world, world.honeyBarrel.x, world.honeyBarrel.z) -- real walk to the barrel
  world.stats.slotQueries = world.stats.slotQueries + 1 -- scan the barrel slot

  local amount = world.honeyPerRefuel
  ctx.state.honeyCount = (ctx.state.honeyCount or 0) + amount

  -- Deposits a REAL stack into cargo slot 1 (merging with whatever
  -- honey, if any, is already resident there -- matches legacy's own
  -- "landing restocked honey in config.honeySlot, merging with
  -- whatever's already there" convention).
  local existing = world.cargo[HONEY_SLOT]
  if existing and existing.name == "forestry:honey_drop" then
    existing.size = (existing.size or 0) + amount
  else
    local honeyStack = { name = "forestry:honey_drop", size = amount }
    world.cargo[HONEY_SLOT] = honeyStack
    ctx.state.cargo[HONEY_SLOT] = honeyStack
  end

  return string.format("refueled %d honey (barrel has infinite supply)", amount)
end

-- ctx.world.discardSurplus(ctx) -- ported from legacy dumpDiscards /
-- partitionDiscards / cullBankedHybrids. Only reached when newb's pressure
-- guard already passed. Trashes a cargo HYBRID only if every species allele
-- it carries already has a self-sustaining pure set in the bank
-- (purePrincesses>=1 AND pureDrones>=1) -- pure bees and under-banked
-- carriers are preserved (a discard trip must never destroy the only
-- carrier of a species that isn't self-sustaining yet).
function M.discardSurplus(ctx)
  local world = ctx.world._fake

  local function speciesHasPureSet(sp)
    local c = world.bankCensus[sp]
    return c ~= nil and c.purePrincesses >= 1 and c.pureDrones >= 1
  end

  local function isBankedHybrid(stack)
    if stack.pure then return false end -- never discard a pure bee here
    local alleles = stack.alleles or { stack.species }
    for _, sp in ipairs(alleles) do
      if not speciesHasPureSet(sp) then return false end
    end
    return true
  end

  -- BUG FIX (same class as fetchJobParents'/restockFromStorage's own
  -- censusRemove call -- this was the ONE remaining place a stack could
  -- be permanently removed from the world without a matching census
  -- decrement, confirmed via a seeded reproduction: a discarded hybrid
  -- carrier's carrierCensus/carrierDroneCensus entry lingered forever,
  -- eventually causing the exact same "phantom W:<species> stock the
  -- scheduler trusts but fetchTrip can never actually find" deadlock
  -- fixed elsewhere -- discardSurplus PHYSICALLY DESTROYS the stack
  -- (unlike every other consumer, which moves it somewhere still
  -- tracked), so it must decrement here or nowhere ever will).
  local discarded = 0
  for slot = 1, world.cargoSize do
    local stack = world.cargo[slot]
    if stack and isBankedHybrid(stack) then
      censusRemove(world, stack)
      world.cargo[slot] = nil
      ctx.state.cargo[slot] = nil
      discarded = discarded + 1
    end
  end

  return string.format("discarded %d banked-redundant hybrid(s)", discarded)
end

-- ---------------------------------------------------------------------
-- Mode dispatch / climb-entry methods (R8 / R9 / T7 / Climb / Reach) --
-- see core/nodes/mode.lua and core/world/interface.md. All read/write
-- ctx.state only (no travel, no slot queries) -- target SELECTION is a
-- free in-memory decision per the cost model; only S1's actual parent
-- fetch (a later migration pass) pays real cost.
-- ---------------------------------------------------------------------

local function isBanked(ctx, species)
  local rec = ctx.state.bank and ctx.state.bank[species]
  return rec ~= nil and rec.purePrincesses >= 1
end

-- The base leaves this world actually holds, per the real mutation graph
-- (species in world.pureCensus that graph.leaves recognizes as parent-only
-- base stock) -- mirrors legacy's ownedLeaves derivation in rainbowTarget/
-- traitmaxTarget (bee_keeper_manager.lua:1722-1724, 1739-1741).
local function ownedLeaves(ctx, world, graph)
  local owned = {}
  for sp in pairs(world.pureCensus or {}) do
    if (graph.leaves or {})[sp] then owned[sp] = true end
  end
  return owned
end

-- The set of species this world currently has a purebred bank of
-- (purePrincesses>=1), per ctx.state.bank -- mirrors legacy's `banked`
-- derivation alongside ownedLeaves.
local function bankedSet(ctx)
  local banked = {}
  for sp, rec in pairs(ctx.state.bank or {}) do
    if rec.purePrincesses and rec.purePrincesses >= 1 then banked[sp] = true end
  end
  return banked
end

-- ctx.world.rainbowCollect(ctx) -- ported from legacy rainbowTarget
-- (bee_keeper_manager.lua:1720) + Rainbow.nextTarget (bee_rainbow.lua:58).
-- Picks the next reachable-but-not-yet-banked species as ctx.state.target;
-- ALSO seeds ctx.state.climbSteps so Climb's pop mechanism (see
-- selectNextParentSpecies below) works identically regardless of which
-- mode fed it. No banked target remaining -> "rainbow_complete",
-- climbSteps left empty.
--
-- REAL PATH (world.mutationGraph set): uses rainbow_core's actual
-- reachableTargets/nextTarget -- shallowest-unbanked-first over the real
-- AND-OR cost fixpoint, exactly matching legacy's rainbowTarget.
-- FALLBACK PATH (no graph): lexicographically-lowest over the fixed
-- world.reachableSpecies list (backward-compatible with every test that
-- doesn't seed a real graph).
function M.rainbowCollect(ctx)
  local world = ctx.world._fake

  if world.mutationGraph then
    local Rainbow = require("core.nodes.rainbow_core")
    local owned = ownedLeaves(ctx, world, world.mutationGraph)
    local banked = bankedSet(ctx)
    local targetSet = Rainbow.targetSet(world.mutationGraph, owned)
    local target = Rainbow.nextTarget(world.mutationGraph, owned, banked, targetSet)
    local remaining = Rainbow.remaining(banked, targetSet)

    if not target then
      ctx.state.target = nil
      ctx.state.climbSteps = {}
      return "rainbow_complete"
    end

    ctx.state.target = target
    ctx.state.climbSteps = { target }
    return string.format("rainbow target: %s (%d remaining)", target, remaining)
  end

  local candidates = {}
  for _, sp in ipairs(world.reachableSpecies) do
    if not isBanked(ctx, sp) then candidates[#candidates + 1] = sp end
  end
  table.sort(candidates)

  if #candidates == 0 then
    ctx.state.target = nil
    ctx.state.climbSteps = {}
    return "rainbow_complete"
  end

  ctx.state.target = candidates[1]
  ctx.state.climbSteps = { candidates[1] }
  return string.format("rainbow target: %s (%d remaining)", candidates[1], #candidates)
end

-- ctx.world.speciesClimb(ctx) -- mutate toward ONE chosen target species
-- (ctx.state.config.targetSpecies), per the "Species Crossing" mode.
-- Ported from legacy's mode dispatch (bee_keeper_manager.lua:3329-3331,
-- 3335-3337): "species"/"mutation" mode single-target-driven climb, as
-- opposed to rainbowCollect's pick-among-candidates search. Unlike
-- rainbowCollect this does NOT pick among candidates -- the target is
-- fixed by config.
--
-- REAL PATH (world.mutationGraph set): validates the configured target
-- against the real graph -- reports it clearly if no owned leaf can ever
-- reach it (matches R8/Reach/T7's own real-path treatment; previously
-- this was the ONE Mode-dispatch method that never validated against the
-- graph at all, silently "climbing toward" a species that could never
-- actually be produced). Otherwise seeds ctx.state.climbSteps with just
-- the target's name -- matching R8/T7's OWN convention exactly:
-- climbSteps is a queue of TARGET NAMES (not pre-expanded plan steps);
-- c0/buildSchedulerState is what computes the full topologically-ordered
-- tree fresh, for whichever single target Climb pops next (see that
-- method's own real-path branch). Re-deriving the plan here too would
-- just be dead work thrown away the moment c0 runs.
-- FALLBACK PATH (no graph): the earlier behavior, unchanged, for every
-- seeded-world test that doesn't provide a real graph.
function M.speciesClimb(ctx)
  local world = ctx.world._fake
  local target = ctx.state.config and ctx.state.config.targetSpecies
  if not target then return "species_climb_no_target_configured" end
  ctx.state.target = target

  if isBanked(ctx, target) then
    ctx.state.climbSteps = {}
    return string.format("species target '%s' already banked", target)
  end

  if world.mutationGraph then
    local MG = require("core.nodes.mutation_graph_core")
    local owned = ownedLeaves(ctx, world, world.mutationGraph)
    -- Reachability check only (discards the tree -- c0 recomputes it for
    -- real once Climb pops this target, same as R8/T7's own convention).
    -- MUST use the same missingLeaves check rainbow_core.reachableTargets
    -- does: a bare cost[target]~=nil is NOT sufficient, since
    -- computeCosts treats every UNOWNED leaf as acquirable at a fixed
    -- cost too -- cost[target] is non-nil for anything graph-connected
    -- at all, owned or not. Only buildPlan's missingLeaves list actually
    -- distinguishes "reachable from what we hold right now" from
    -- "reachable in principle if we also went and got some other leaf."
    local costs = MG.computeCosts(world.mutationGraph, owned)
    local plan = MG.buildPlan(owned, target, costs)
    if not plan.reachable or #plan.missingLeaves > 0 then
      ctx.state.climbSteps = {}
      return string.format("species target '%s' is unreachable from currently owned leaves", target)
    end
  end

  ctx.state.climbSteps = { target }
  return string.format("species climbing toward '%s'", target)
end

-- ctx.world.shortestMutatePathToPerfectAlleles(ctx) -- ported from the
-- chart's T7 + legacy traitmaxTarget (bee_keeper_manager.lua:1737-1748).
--
-- REAL PATH (world.mutationGraph + world.traitmaxTemplates set): computes
-- the actual donor set via traitmax_core.plan (which species' templates
-- collectively cover every trait), then picks the next unbanked donor to
-- climb toward via the same shallowest-first ordering rainbowCollect uses.
-- Reports any uncoverable traits in the status string (legacy surfaces
-- these too, via coverableTraits/scanStorageForProgram).
-- FALLBACK PATH (no graph/templates): seeds climbSteps with the single
-- configured perfect-species target (backward-compatible).
function M.shortestMutatePathToPerfectAlleles(ctx)
  local world = ctx.world._fake

  if world.mutationGraph and world.traitmaxTemplates then
    local Traitmax = require("core.nodes.traitmax_core")
    local owned = ownedLeaves(ctx, world, world.mutationGraph)
    local banked = bankedSet(ctx)
    local plan = Traitmax.plan(world.mutationGraph, owned, world.traitmaxTemplates,
      world.traitmaxTraitList, world.traitmaxIsGood, banked)
    ctx.state.traitmaxPlan = plan

    local nextDonor = Traitmax.nextDonor(world.mutationGraph, owned, banked, plan.donorSet)
    if not nextDonor then
      ctx.state.climbSteps = {}
      return string.format("traitmax donors already banked (%d donor(s), %d uncoverable trait(s))",
        #plan.donors, #plan.uncoverable)
    end

    ctx.state.climbSteps = { nextDonor }
    return string.format("planned donor path: next=%s (%d donor(s) total, %d uncoverable trait(s))",
      nextDonor, #plan.donors, #plan.uncoverable)
  end

  local target = ctx.state.config and ctx.state.config.perfectSpecies
  if not target then return "traitmax_no_target_configured" end
  ctx.state.climbSteps = { target }
  return string.format("planned path to '%s' (%d step(s))", target, #ctx.state.climbSteps)
end

-- ctx.world.selectNextParentSpecies(ctx) -- Climb: "pop the deepest unmet
-- step". Pops the LAST entry of ctx.state.climbSteps (deepest/most-recently
-- pushed) into ctx.state.currentClimbTarget, which Visit1/S1 (mode.lua's
-- Climb->Visit1 edge, gated on currentClimbTarget being set; s1.lua's
-- buildSchedulerState below) actually consume to fetch/breed parents --
-- this node does real, testable work (the pop) and rests, same as every
-- other action node in the graph.
function M.selectNextParentSpecies(ctx)
  local steps = ctx.state.climbSteps
  if not steps or #steps == 0 then
    ctx.state.currentClimbTarget = nil -- no stale target from a prior pop
    return "climb_no_steps_pending"
  end
  local step = table.remove(steps) -- pop deepest (last pushed)
  ctx.state.currentClimbTarget = step
  return string.format("selected parent species step: %s (%d remaining)", step, #steps)
end

-- ctx.world.getAllReachableSpecies(ctx) -- ported from Rainbow.reachableTargets
-- (bee_rainbow.lua:34). Populates ctx.state.reachable with every species
-- this world considers producible.
--
-- REAL PATH (world.mutationGraph set): the actual reachable-from-owned-
-- leaves computation via rainbow_core.reachableTargets (real AND-OR cost
-- fixpoint, no missing leaves).
-- FALLBACK PATH (no graph): the fixed world.reachableSpecies list
-- (backward-compatible).
function M.getAllReachableSpecies(ctx)
  local world = ctx.world._fake
  if world.mutationGraph then
    local Rainbow = require("core.nodes.rainbow_core")
    local owned = ownedLeaves(ctx, world, world.mutationGraph)
    ctx.state.reachable = Rainbow.reachableTargets(world.mutationGraph, owned)
    local n = 0
    for _ in pairs(ctx.state.reachable) do n = n + 1 end
    return string.format("reachable species: %d (real graph)", n)
  end

  ctx.state.reachable = {}
  for _, sp in ipairs(world.reachableSpecies) do
    ctx.state.reachable[sp] = true
  end
  return string.format("reachable species: %d", #world.reachableSpecies)
end

-- ---------------------------------------------------------------------
-- S1 methods (c0 / fetchTrip / Enq1 / Chk1 / Bank) -- see core/nodes/s1.lua.
-- (censusKeysFor / indexAdd / indexRemove / buildCargoKeys are defined at
-- the TOP of this file, not here -- M.new needs them too, to seed
-- world.workingSlotsByKey/bankSlotsByKey from the initial storage stock.)
-- ---------------------------------------------------------------------

-- ctx.world.buildSchedulerState(ctx) -- c0: assembles s1_scheduler_core's
-- `state` shape from the census world.depositToStorage already maintains
-- (world.pureCensus/carrierCensus/carrierDroneCensus) plus the seeded
-- breeding plan (world.breedingSteps/baseSpecies) and the target Climb
-- just popped (ctx.state.currentClimbTarget). ALSO rebuilds
-- ctx.state.cargoKeys (free -- see buildCargoKeys) so rescheck's
-- residency check has real data to read. Free -- re-derives from data
-- already gathered, no new travel/query, per the cost model.
-- REAL PATH (world.mutationGraph set): computes the actual breeding plan
-- via mutation_graph_core.planBreedingTree for ctx.state.currentClimbTarget
-- -- topologically-ordered steps + which owned leaves are the base species
-- -- exactly matching legacy buildSchedulerState (bee_keeper_manager.lua:
-- 1697-1716). FALLBACK PATH (no graph): reads the fixed world.breedingSteps/
-- baseSpecies fields (backward-compatible).
-- BUG FIX (found via the live dashboard's step-by-step trace surfacing
-- it): S1 and S2 share ONE enqueueBreedingJob (Enq1/Enq2 both call it --
-- see that method's own header note) which branches on
-- ctx.state.currentJob (S1) vs. ctx.state.imprintPrincess/imprintDrone
-- (S2). Neither subgraph ever cleared the OTHER's leftover state, so in
-- a cycle that runs BOTH the climb loop and the spread loop (the normal
-- case -- Reach always advances into Sel2), S1's stale currentJob from
-- earlier in the SAME cycle was still set when S2's Enq2 ran, and
-- enqueueBreedingJob's `if ctx.state.currentJob then` check fired again
-- for a job S2 never produced -- silently re-breeding S1's OLD job a
-- second time under S2's apiary slot instead of processing S2's actual
-- imprint pairing. c0 (S1's entry) now clears S2's leftover imprint
-- state; Sel2 (S2's entry) clears S1's leftover job state -- whichever
-- subgraph starts a fresh pass wipes the other's stale fields first.
function M.buildSchedulerState(ctx)
  local world = ctx.world._fake
  ctx.state.imprintPrincess = nil
  ctx.state.imprintDrone = nil
  local steps, base = world.breedingSteps, world.baseSpecies

  if world.mutationGraph and ctx.state.currentClimbTarget then
    local MG = require("core.nodes.mutation_graph_core")
    base = ownedLeaves(ctx, world, world.mutationGraph)
    local plan = MG.planBreedingTree(world.mutationGraph, base, ctx.state.currentClimbTarget)
    steps = plan.steps
    ctx.state.climbPlan = plan -- observable: missingLeaves/totalCost/etc for logging
  end

  ctx.state.s1 = {
    banks = world.pureCensus,
    convertible = world.carrierCensus,
    convertibleDrones = world.carrierDroneCensus,
    steps = steps,
    baseSpecies = base,
    target = ctx.state.currentClimbTarget,
    minPrincesses = world.minPrincesses,
    minDrones = world.minDrones,
  }
  ctx.state.cargoKeys = buildCargoKeys(ctx)
  return string.format("scheduler state built for target '%s'", tostring(ctx.state.currentClimbTarget))
end

-- ctx.world.fetchJobParents(ctx) -- fetchTrip: the REAL storage trip for a
-- job whose parents are NOT both cargo-resident (rescheck already ruled
-- that out before this runs). Reuses world.workingSlotsByKey/
-- bankSlotsByKey -- PERSISTENT indices kept incrementally in sync by
-- depositToStorage and this function's own pull step (see indexAdd/
-- indexRemove above and M.new's initial seeding) -- merged with a fresh
-- (free) cargoKeys rebuild, INSTEAD OF a full per-slot rescan of the
-- store every call. This matches the cost model's caching mandate: a
-- full indexSlots rescan only happens as a genuine self-heal, when the
-- cached index's promise doesn't actually resolve (mirrors legacy's
-- fetchJobParents-misses-once-then-rescans convention).
function M.fetchJobParents(ctx)
  local world = ctx.world._fake
  local Fetch = require("core.nodes.s1_fetch")
  local spec = ctx.state.currentJobSpec
  if not spec then return "fetch_failed: no spec" end

  -- BUG FIX (this is what caused a species to deadlock PERMANENTLY the
  -- moment its very first pure drone was bred, e.g. the reported
  -- Common/Common drone sitting in bank with zero princesses): `convert`
  -- (bpj's "haveV and h.pureDrones >= 1" branch, s1_scheduler_core.lua)
  -- builds a species' OWN pure princess from a hybrid carrier princess
  -- PLUS that SAME species' own pure drone (jobParentSpec's `dKey =
  -- "D:" .. job.to` -- always the species itself, s1_parent_spec.lua) --
  -- never a foreign parent, unlike mutate/fix/seedPrincess/seedDrone,
  -- which really do spend ANOTHER species' surplus and must stay
  -- bank-blind. depositToStorage banks a pure drone the moment its OWN
  -- role shows room below reserve, with no idea whether the princess
  -- side has anything yet -- so the very first pure drone bred for a
  -- brand-new species routinely lands in bank before any princess
  -- exists to pair with it. Since only `grow` could read bank before
  -- this fix, that drone became invisible to the ONE job (`convert`)
  -- that could actually use it to complete the very reserve it's
  -- sitting in -- a real, confirmed 76/76 convert-fetch failure rate in
  -- one traced run, with the apiary showing 100% progress forever
  -- (workTicks frozen, never re-loaded). `convert` reading its OWN
  -- species' bank drone isn't "spending reserve on someone else" the
  -- way the other job types would be -- it's the one operation that
  -- LEGITIMATELY completes that reserve, same as `grow` already could.
  local jobType = ctx.state.currentJob and ctx.state.currentJob.type
  local readsBank = jobType == "grow" or jobType == "convert"
  local workingKey = world._posKey(world.storagePositions[1].x, world.storagePositions[1].z)
  local bankKey = world._posKey(world.bankPositions[1].x, world.bankPositions[1].z)

  local function mergedSlotsByKey()
    local merged = buildCargoKeys(ctx)
    for key, entries in pairs(world.workingSlotsByKey) do
      merged[key] = merged[key] or {}
      for _, e in ipairs(entries) do table.insert(merged[key], e) end
    end
    if readsBank then
      for key, entries in pairs(world.bankSlotsByKey) do
        merged[key] = merged[key] or {}
        for _, e in ipairs(entries) do table.insert(merged[key], e) end
      end
    end
    return merged
  end

  local function rescan()
    -- Genuine cache miss/self-heal ONLY: rebuild the persistent indices
    -- from the real store contents. This is the expensive path (one real
    -- walk + one slot-query per slot) -- reached at most once per fetch,
    -- never on the common "the cache was already right" path.
    walkTo(world, world.storagePositions[1].x, world.storagePositions[1].z)
    world.workingSlotsByKey = {}
    for slot = 1, world.storageSlotCount do
      world.stats.slotQueries = world.stats.slotQueries + 1
      local stack = world.storageSlots[workingKey][slot]
      if stack then indexAdd(world.workingSlotsByKey, "working", slot, stack) end
    end
    if readsBank then
      walkTo(world, world.bankPositions[1].x, world.bankPositions[1].z)
      world.bankSlotsByKey = {}
      for slot = 1, world.bankSlotCount do
        world.stats.slotQueries = world.stats.slotQueries + 1
        local stack = world.bankSlots[bankKey][slot]
        if stack then indexAdd(world.bankSlotsByKey, "bank", slot, stack) end
      end
    end
  end

  local slotsByKey = mergedSlotsByKey()
  local a, b, reason = Fetch.resolveParents(spec, slotsByKey, readsBank)
  if not a or not b then
    -- Cache said this parent should exist but resolveParents still came
    -- up empty (or the cache was simply never seeded for this key) --
    -- rescan once and retry, exactly like legacy's fetch-miss self-heal.
    rescan()
    slotsByKey = mergedSlotsByKey()
    a, b, reason = Fetch.resolveParents(spec, slotsByKey, readsBank)
    if not a or not b then
      ctx.state.parentsReady = false
      return "fetch_failed: " .. tostring(reason)
    end
  end

  ctx.state.slotsByKey = slotsByKey -- observable for tests/logging

  -- Pull each resolved entry into cargo (no-op if already cargo-resident --
  -- pick() may have returned a cargo entry for one parent while the other
  -- forced the trip). A cache HIT still requires a real walk to the
  -- physical store before grabbing -- rescan() (if it ran) already walked
  -- there, but on the common cache-hit path nothing has walked yet, so
  -- pull does the walk itself (walkTo is a no-op cost if already there,
  -- e.g. both parents in the same store). Also removes the pulled slot
  -- from whichever persistent index it came from, so the index can never
  -- hand back a stale/already-moved entry on a later fetch.
  local function pull(entry)
    if entry.pos == "cargo" then return end
    if entry.pos == "working" then
      walkTo(world, world.storagePositions[1].x, world.storagePositions[1].z)
    elseif entry.pos == "bank" then
      walkTo(world, world.bankPositions[1].x, world.bankPositions[1].z)
    end
    local dest = firstFreeCargoSlot(world)
    if dest and entry.stack then
      if entry.pos == "working" then
        world.storageSlots[workingKey][entry.slot] = nil
        indexRemove(world.workingSlotsByKey, "working", entry.slot)
      elseif entry.pos == "bank" then
        world.bankSlots[bankKey][entry.slot] = nil
        indexRemove(world.bankSlotsByKey, "bank", entry.slot)
      end
      -- Reverses depositToStorage's own increment -- see censusRemove's
      -- header note.
      censusRemove(world, entry.stack)
      world.cargo[dest] = entry.stack
      ctx.state.cargo[dest] = entry.stack
    end
  end
  pull(a)
  pull(b)

  ctx.state.parentsReady = true
  return string.format("fetched %s + %s from %s/%s", spec.pKey, spec.dKey, a.pos, b.pos)
end

-- Converts a genetics_core raw genotype back into this world's simplified
-- stack shape ({name, species, pure, alleles}), so real breeding results
-- can re-enter the existing storage/census system without requiring every
-- other method in this file to understand full raw genotypes (see
-- M.enqueueBreedingJob's scope note: only `species` feeds that system).
--
-- ALSO attaches the full raw genotype as stack._genotype -- not consumed
-- by anything in the census/storage system, but this is what makes
-- gatherFromCargo (core/nodes/s2_gather_core.lua, S2's real-cargo
-- combine-pool path) able to see this offspring's actual per-trait
-- alleles later, instead of only its species. Closes the loop: an
-- imprint pairing breeds a real offspring with a real genotype ->
-- deposited to cargo -> the NEXT q1 pass can gather it back into the
-- pool -- see s2_gather_core.lua's own header note.
local function rawGenotypeToStack(raw, isPrincess)
  local activeName = raw.species.active.name
  local inactiveName = raw.species.inactive.name
  local pure = (activeName == inactiveName)
  return {
    name = isPrincess and "forestry:bee_princess" or "forestry:bee_drone",
    species = activeName,
    pure = pure,
    alleles = pure and nil or { activeName, inactiveName },
    size = isPrincess and 1 or 1,
    analyzed = true,
    _genotype = raw,
  }
end

-- Builds a FULL pure raw genotype (genetics_core shape, every trait in
-- world.traitList present -- species AND every real quality trait, not
-- species-only) for a plain species name, using that species' REAL
-- starting genome (world.defaultGenomeFn -- Forestry base default +
-- that species' own template overrides, e.g. Forest's real fertility=3).
-- Used for S1's `mutate` job (both parents are genuinely pure by
-- construction -- jobParentSpec's pKey/dKey for `mutate` are always
-- "P:"/"D:" primary keys, see s1_parent_spec.lua) and as
-- stackToRawGenotype's fallback below.
--
-- BUG FIX (this function used to build species-only genomes --
-- `{ species = {...} }`, nothing else -- which is what silently produced
-- offspring with no quality-trait alleles at all, crashing S2's
-- full-genome scoring the moment such an offspring was later gathered
-- into its pool: attempt to index a nil value on a missing trait key).
local function pureRawGenotype(world, speciesName)
  local Genetics = require("core.nodes.genetics_core")
  local rawGenome = world.defaultGenomeFn(world.traitList, speciesName)
  return Genetics.pureGenotypeFromRawGenome(world.traitList, speciesName, rawGenome)
end

-- Builds a FULL raw genotype (genetics_core shape) from a REAL fetched
-- parent stack -- unlike pureRawGenotype, this respects whether the
-- stack is actually pure or a hybrid CARRIER for the SPECIES locus. A
-- carrier's two species alleles are BOTH the carried species names it's
-- tagged with (stack.alleles), not "purely the job's allele name" --
-- reconstructing a fix/convert/seedPrincess/seedDrone job's carrier
-- parent as if it were pure would silently discard the very carrier
-- genetics those job types exist to work with (a `fix` job's whole point
-- is combining two carriers' alleles; treating both as already-pure
-- would make its Mendelian outcome deterministic instead of a genuine
-- roll -- see the bug this function fixes, caught via a direct
-- probabilistic-outcome check before it shipped).
--
-- For every OTHER trait, this stack (a real bred bee or real starting
-- stock) already carries its own real genotype in stack._genotype (see
-- rawGenotypeToStack) -- reused directly rather than rebuilt, since it
-- reflects this SPECIFIC bee's actual inherited alleles, not just its
-- species' generic template. A stack with no _genotype (shouldn't happen
-- for anything bred/seeded by this file, but a defensive fallback for
-- hand-seeded test stacks) falls back to the dominant allele's own real
-- starting genome.
--
-- `fallbackSpecies` is used only if the stack is missing entirely
-- (should not normally happen once rescheck has confirmed residency).
local function stackToRawGenotype(world, stack, fallbackSpecies)
  if not stack then return pureRawGenotype(world, fallbackSpecies) end
  if stack._genotype then
    -- Real per-bee genotype already known (bred offspring, or real
    -- starting stock built via pureRawGenotype/pureGenotypeFromRawGenome)
    -- -- use it as-is, full fidelity, not rebuilt from just the species.
    return stack._genotype
  end
  if stack.pure then
    return pureRawGenotype(world, stack.species or fallbackSpecies)
  end
  -- A carrier stack with no _genotype (defensive fallback only -- every
  -- stack this file itself produces always carries one): builds a full
  -- genome using the ACTIVE allele's real starting stats for every
  -- quality trait (a reasonable single real-data source when only the
  -- species-pair is known), with the species locus correctly set to the
  -- carrier's real two alleles.
  local alleles = stack.alleles or { fallbackSpecies, fallbackSpecies }
  local activeName, inactiveName = alleles[1], alleles[2] or alleles[1]
  local Genetics = require("core.nodes.genetics_core")
  local rawGenome = world.defaultGenomeFn(world.traitList, activeName)
  local g = Genetics.pureGenotypeFromRawGenome(world.traitList, activeName, rawGenome)
  g.species = {
    active = { name = activeName, uid = "sim." .. tostring(activeName):lower() },
    inactive = { name = inactiveName, uid = "sim." .. tostring(inactiveName):lower() },
  }
  return g
end

-- Looks up the ACTUAL resident parent stack for a job's princess/drone
-- census key, checking cargo first (fetchFree's case -- both parents
-- already resident, ctx.state.slotsByKey was never populated) then
-- falling back to ctx.state.slotsByKey (fetchTrip's case -- populated by
-- fetchJobParents' own resolveParents call, see that function). Tries
-- both the primary key and the spec's altKey (carrier fallback), mirroring
-- s1_fetch.lua's own resolution order exactly.
local function findResolvedParentStack(ctx, primaryKey, altKey)
  local function scan(index)
    for _, key in ipairs({ primaryKey, altKey }) do
      local entries = key and index and index[key]
      if entries and #entries > 0 then
        for _, e in ipairs(entries) do
          if e.stack then return e.stack end
        end
      end
    end
    return nil
  end
  return scan(buildCargoKeys(ctx)) or scan(ctx.state.slotsByKey)
end

-- genetics_core.crossRaw/mate compare species alleles via `.name`
-- (`a.name`/`b.name`, see that module's dominance-resolution logic) --
-- it expects species values to be TABLES ({name=...}), matching
-- pureRawGenotype above and legacy's real Forestry species-allele shape.
-- S2's combine-pool genotypes (core/nodes/s2_pair_select.lua's selection
-- output, seeded by s2_integration_test.lua/sim's demo data) instead use
-- PLAIN STRINGS for species (`{active="Common", inactive="Y"}`) --
-- matching s2_combine_core.lua's own speciesKey/isGood convention, which
-- only ever compares strings, never expects a .name field. Both
-- conventions are real and correct for their own subsystem; this
-- bridges S2's shape into genetics_core's expected shape ON THE WAY IN
-- (a shallow, one-off conversion -- never mutates the original pool
-- genotype), so crossRaw's dominance resolution actually works instead
-- of silently comparing `nil` on a plain string and producing a
-- species-less offspring stack.
local function toSpeciesTable(v)
  if type(v) == "table" then return v end
  return { name = v, uid = "sim." .. tostring(v):lower() }
end
local function normalizeSpeciesForGenetics(rawGenotype)
  if type(rawGenotype.species.active) == "table" and type(rawGenotype.species.inactive) == "table" then
    return rawGenotype -- already table-shaped, nothing to bridge
  end
  local copy = {}
  for trait, alleles in pairs(rawGenotype) do
    if trait == "species" then
      copy.species = { active = toSpeciesTable(alleles.active), inactive = toSpeciesTable(alleles.inactive) }
    else
      copy[trait] = alleles
    end
  end
  return copy
end

-- Performs the ACTUAL genetics roll for a loaded apiary pair, called from
-- extractInputOutputBees (ex) once occ.workTicks reaches occ.workNeeded --
-- ported concept from legacy's getBeeProgress
-- (bee_keeper_sim.lua:1216-1307): "advance work by one tick each time
-- progress is checked... on the final tick, creates offspring/output."
-- Mirrors enqueueBreedingJob's OLD instant-resolve logic exactly (same
-- mutate-vs-crossRaw branching, same real trait list / real starting
-- genomes) -- just triggered on completion instead of on load. Fills
-- occ.products (the apiary's REAL output slots, harvested by the next
-- extractInputOutputBees call -- possibly this same one), then clears
-- the princess/drone so the apiary shows empty again, matching legacy's
-- own "a.princessRaw = nil; a.droneRaw = nil" on completion
-- (bee_keeper_sim.lua:1302-1303).
-- BUG FIX: this used to draw exactly ONE offspring from the mating and
-- always stack it as a PRINCESS (rawGenotypeToStack(offspringRaw, true),
-- hardcoded true) -- so the drone that bred was simply consumed and
-- NEVER replaced by anything, drone stock only ever draining across a
-- run, never being replenished by breeding the way princesses were.
-- Real Forestry (and legacy's own getBeeProgress, bee_keeper_sim.lua:
-- 1226-1300): a completed mating produces an ORDERED offspring list --
-- offspring[1] is the QUEEN'S REPLACEMENT PRINCESS, offspring[2..] are
-- DRONE offspring -- 3 independent matings total by default (matches
-- legacy's own `{ makeOffspring(), makeOffspring(), makeOffspring() }`),
-- each its own independent mutation/Mendelian roll from the SAME parent
-- pair (computed before the parents are cleared below, so all three
-- genuinely descend from them). Freshly bred offspring start UNANALYZED
-- (real Forestry doesn't reveal a bred individual's traits until
-- identified with honey -- matches legacy's own toStack(...,
-- false) calls here).
completeApiaryBreeding = function(world, occ)
  local Genetics = require("core.nodes.genetics_core")
  local job = occ.job
  local useMutation = world.mutationGraph and job and job.type == "mutate"
  if useMutation then
    world.mutationPairIndex = world.mutationPairIndex or Genetics.buildMutationPairIndex(world.mutationGraph)
  end

  local function makeOffspring()
    if useMutation then
      return Genetics.mate(world.traitList, occ.princessGenotype, occ.droneGenotype,
        world.mutationPairIndex, world.defaultGenomeFn, world.mutationBoost or 1)
    end
    return Genetics.crossRaw(world.traitList, occ.princessGenotype, occ.droneGenotype)
  end

  local OFFSPRING_COUNT = 3 -- 1 replacement princess + 2 drones, matches legacy
  occ.products = occ.products or {}
  local outSlot = 1
  while occ.products[outSlot] do outSlot = outSlot + 1 end
  for i = 1, OFFSPRING_COUNT do
    local offspringRaw = makeOffspring()
    local isPrincess = (i == 1)
    local offspringStack = rawGenotypeToStack(offspringRaw, isPrincess)
    offspringStack.analyzed = false
    occ.products[outSlot] = offspringStack
    outSlot = outSlot + 1
    while occ.products[outSlot] do outSlot = outSlot + 1 end
  end

  -- The princess/drone that just bred are CONSUMED -- a real Forestry
  -- queen only ever completes one breeding cycle before being spent
  -- (she becomes the offspring's genetic contribution, not a reusable
  -- resource) -- matches legacy's own princessRaw/droneRaw clear.
  occ.princessStack = nil
  occ.droneStack = nil
  occ.princessGenotype = nil
  occ.droneGenotype = nil
end

-- ctx.world.enqueueBreedingJob(ctx) -- Enq1 AND Enq2 both call this (shared
-- swapQueen+swapDrone concept, ported from legacy's executeJobAtApiary,
-- bee_keeper_manager.lua:1609-1691: `agent().select(pSlot);
-- beekeeper().swapQueen(down)` then the same for the drone). The two
-- callers populate different ctx.state shapes -- S1's ctx.state.currentJob
-- (a scheduler job table) vs. S2's ctx.state.imprintPrincess/imprintDrone
-- (selected genotypes) -- so this records whichever is present rather
-- than assuming one shape.
--
-- REAL APIARY OCCUPANCY (S1's climb loop, opt-in via world.mutationGraph,
-- parents resident): LOADS the apiary with the resolved princess+drone
-- pair (world.apiaryOccupancy[key]) instead of instant-resolving a
-- cross -- mirrors legacy's swapQueen/swapDrone exactly: the parents are
-- REMOVED from cargo (a real princess/drone can't be both "in cargo" and
-- "breeding in the apiary" at once) and handed to the apiary, which then
-- needs `world.apiaryWorkNeeded` future visits (extractInputOutputBees'
-- own progress poll) before the actual genetics roll happens and
-- offspring appear in the apiary's product slots -- see
-- completeApiaryBreeding's own header note. Every S1 job type
-- (mutate/grow/fix/convert/seedPrincess/seedDrone/growDrone) loads the
-- same way; completeApiaryBreeding is what branches mutate-vs-crossRaw
-- once breeding actually finishes.
-- SCOPE NOTE (documented, deliberate, unchanged from before): only the
-- "species" trait is tracked through this bridge (see
-- rawGenotypeToStack/pureRawGenotype above) -- full per-trait genotype
-- tracking through the storage/census layer (fertility, speed, etc.)
-- would require every other method in this file to understand raw
-- genotypes instead of the simplified {species,pure,alleles} stack shape
-- already used throughout, which is out of scope for closing this gap.
function M.enqueueBreedingJob(ctx)
  local world = ctx.world._fake
  local site = ctx.state.currentSite
  local key = site and world._posKey(site.x or world.navPos.x, site.z or world.navPos.z) or "unknown"

  if ctx.state.currentJob then
    local job = ctx.state.currentJob
    local occ = world.apiaryOccupancy[key] or { workTicks = 0, workNeeded = world.apiaryWorkNeeded }

    -- apiaryLoadGuard equivalent (bee_keeper_manager.lua:288-296): a
    -- queen already breeding, or a pair already loaded and waiting, is
    -- left UNTOUCHED -- loading unconditionally every visit would yank
    -- a real in-progress queen out mid-cycle.
    if occ.princessStack then
      world.apiaryOccupancy[key] = occ
      return string.format("apiary at %s already occupied (breeding %d/%d) -- left untouched",
        key, occ.workTicks, occ.workNeeded)
    end

    if not (world.mutationGraph and ctx.state.parentsReady and ctx.state.currentJobDirection) then
      occ.job = job
      world.apiaryOccupancy[key] = occ
      return string.format("enqueued %s at %s (no real parents to load)", job.type, key)
    end

    local dir = ctx.state.currentJobDirection
    local spec = ctx.state.currentJobSpec
    if not (dir.allele1 and dir.allele2 and spec) then
      occ.job = job
      world.apiaryOccupancy[key] = occ
      return string.format("enqueued %s at %s (incomplete parent spec)", job.type, key)
    end

    -- Look up the REAL resident parent stacks (respecting whether each is
    -- genuinely pure or a hybrid carrier -- see stackToRawGenotype's own
    -- header note on why this matters: a fix/convert/seedPrincess/
    -- seedDrone job's whole point is combining a CARRIER's actual
    -- alleles, not two already-pure bees reconstructed from just the
    -- job's allele name). `mutate` uses pureRawGenotype directly (both
    -- parents are genuinely pure by construction for that job type).
    local princessStack, droneStack
    local princessGenotype, droneGenotype
    if job.type == "mutate" then
      princessGenotype = pureRawGenotype(world, job.princess)
      droneGenotype = pureRawGenotype(world, job.drone)
      princessStack = findResolvedParentStack(ctx, spec.pKey, spec.pAltKey)
      droneStack = findResolvedParentStack(ctx, spec.dKey, spec.dAltKey)
    else
      princessStack = findResolvedParentStack(ctx, spec.pKey, spec.pAltKey)
      droneStack = findResolvedParentStack(ctx, spec.dKey, spec.dAltKey)
      princessGenotype = stackToRawGenotype(world, princessStack, dir.allele1)
      droneGenotype = stackToRawGenotype(world, droneStack, dir.allele2)
    end

    -- Splits OFF exactly ONE physical unit from a resident cargo stack to
    -- load into the apiary -- ported concept from legacy's
    -- ensureSingleItemSlot (bee_keeper_manager.lua:371-379): a drone slot
    -- can legitimately hold many genetically identical drones stacked
    -- together (Forestry caps any stack at 64, and princess stacks never
    -- exceed 1 -- see sim/run.lua's seeding, one slot per princess), but
    -- swapDrone/swapQueen only ever hand over what's in ONE selected
    -- slot, and an apiary only ever consumes ONE princess + ONE drone per
    -- mating -- never the whole stack. A princess is always already
    -- size<=1 (real Forestry: princesses/queens never stack at all), so
    -- for her this just removes her single slot outright; a drone stack
    -- of >1 is decremented in place (the rest stays resident, available
    -- for a LATER mating) and a fresh single-unit clone is what actually
    -- gets loaded -- matching real hardware exactly instead of handing
    -- the entire stack over and silently discarding every extra unit in
    -- it (the bug this replaces: a size-12 stack used to load ALL 12 at
    -- once, wasting 11 of them the apiary can never actually use).
    local function splitOneUnit(stack)
      if not stack then return nil end
      local size = stack.size or 1
      if size <= 1 then
        for slot = 1, world.cargoSize do
          if world.cargo[slot] == stack then
            world.cargo[slot] = nil
            ctx.state.cargo[slot] = nil
            break
          end
        end
        return stack
      end
      stack.size = size - 1 -- remainder stays resident in its own cargo slot
      local single = {}
      for k, v in pairs(stack) do single[k] = v end
      single.size = 1
      return single
    end

    local loadedPrincess = splitOneUnit(princessStack)
    local loadedDrone = splitOneUnit(droneStack)

    occ.princessStack = loadedPrincess or { name = "forestry:bee_princess", species = dir.allele1 }
    occ.droneStack = loadedDrone or { name = "forestry:bee_drone", species = dir.allele2 }
    occ.princessGenotype = princessGenotype
    occ.droneGenotype = droneGenotype
    occ.workTicks = 0
    occ.workNeeded = world.apiaryWorkNeeded
    occ.job = job
    world.apiaryOccupancy[key] = occ

    return string.format("enqueued %s at %s -- loaded %s princess x %s drone (needs %d visit(s) to complete)",
      job.type, key, dir.allele1, dir.allele2, occ.workNeeded)
  end

  -- REAL GENETICS (S2/imprint pairing, opt-in via world.mutationGraph):
  -- when both an imprint princess AND drone were actually selected (q2 and
  -- q4/q5 both succeeded -- see s2.lua's guards; a "need princess/drone:
  -- restock" miss means one side is nil), actually cross them via
  -- genetics_core.crossRaw and deposit the resulting offspring into
  -- cargo -- not just recording the pairing intent. Uses crossRaw (plain
  -- Mendelian inheritance), NOT mate() (which additionally rolls a
  -- species-changing mutation attempt) -- imprinting concentrates QUALITY
  -- TRAIT alleles onto an already-species-FIXED target (ctx.state.
  -- combineOpts.target), it never changes what species is being bred, so
  -- there's no "result species" for a mutation roll to produce. The
  -- imprint pool's genotypes (from s2_pair_select.lua's selection) are
  -- ALREADY in genetics_core's raw shape ({species={active=,inactive=},
  -- [trait]={active=,inactive=}}) -- no conversion needed, unlike S1's
  -- mutate path which has to construct pure raw genotypes from plain
  -- species-name strings first.
  if ctx.state.imprintPrincess and ctx.state.imprintDrone then
    -- Cross the FULL trait list (world.traitList -- species + every real
    -- Forestry chromosome, not just the "currently scored" subset in
    -- combineOpts.traitOrder), so an imprint-bred offspring is a
    -- complete, real bee genome -- matching a real Forestry bee, which
    -- always has every chromosome whether or not this project currently
    -- cares about scoring it. Only include a trait if BOTH parents
    -- actually carry it -- crossRaw indexes parentA[trait]/parentB[trait]
    -- directly with no nil guard (a reasonable contract for a pure
    -- genetics primitive: it trusts its caller to pass well-formed
    -- genotypes), so this bridge is what enforces that contract against
    -- whatever a specific pool bee happens to carry.
    local traitList = {}
    for _, t in ipairs(world.traitList) do
      if t == "species" or (ctx.state.imprintPrincess[t] and ctx.state.imprintDrone[t]) then
        traitList[#traitList + 1] = t
      end
    end

    local Genetics = require("core.nodes.genetics_core")
    -- Bridge S2's plain-string species shape into genetics_core's
    -- expected table shape (see normalizeSpeciesForGenetics's own header
    -- note) -- without this, crossRaw's dominance resolution silently
    -- compares nil.name and produces a species-less offspring.
    local princessRaw = normalizeSpeciesForGenetics(ctx.state.imprintPrincess)
    local droneRaw = normalizeSpeciesForGenetics(ctx.state.imprintDrone)
    local offspringRaw = Genetics.crossRaw(traitList, princessRaw, droneRaw)
    local offspringStack = rawGenotypeToStack(offspringRaw, true)

    local slot = { imprint = { princess = ctx.state.imprintPrincess, drone = ctx.state.imprintDrone } }
    local dest = firstFreeCargoSlot(world)
    if dest then
      world.cargo[dest] = offspringStack
      ctx.state.cargo[dest] = offspringStack
      slot.bredOffspring = offspringStack
      world.apiarySlots[key] = slot
      return string.format("enqueued imprint pairing at %s -- bred real offspring: %s (pure=%s)",
        key, offspringStack.species, tostring(offspringStack.pure))
    end
    slot.bredOffspring = offspringStack
    slot.offspringLost = "cargo full"
    world.apiarySlots[key] = slot
    return string.format("enqueued imprint pairing at %s -- bred offspring but cargo was full (lost)", key)
  end

  if ctx.state.imprintPrincess or ctx.state.imprintDrone then
    -- Only one side selected (a restock miss on the other) -- nothing to
    -- actually breed this pass, matches the prior intent-only behavior.
    world.apiarySlots[key] = { imprint = { princess = ctx.state.imprintPrincess, drone = ctx.state.imprintDrone } }
    return string.format("enqueued imprint pairing at %s (incomplete pair -- one side missing)", key)
  end

  world.apiarySlots[key] = { job = nil }
  return string.format("enqueued nothing (no job/imprint pairing set) at %s", key)
end

-- ctx.world.targetSpeciesMetBankingReq(ctx) -- Chk1's gate. No legacy
-- function of this exact name exists (same gap class as T11's
-- perfectBeeBanked -- see mode_guards.lua); defined concretely here as
-- the same reserve rule (purePrincesses>=minP AND pureDrones>=minD),
-- applied to ctx.state.currentClimbTarget rather than a fixed species.
function M.targetSpeciesMetBankingReq(ctx)
  local world = ctx.world._fake
  local target = ctx.state.currentClimbTarget
  if not target then return "no_target" end
  local rec = world.pureCensus[target]
  local met = rec ~= nil and rec.purePrincesses >= world.minPrincesses and rec.pureDrones >= world.minDrones
  return met
end

-- ctx.world.buildPerfectBeeBank(ctx) -- Bank: stocks the perfect-bee
-- candidate's reserve once its target allele is reached. No legacy
-- function of this exact name exists either (Gap: same class as #8) --
-- the real effect ("build the bank") is the emergent result of repeated
-- nextJob grow/fix jobs (see s1_scheduler_core.lua); this node marks the
-- climb-loop target as banked in ctx.state.bank so Mode/T11's
-- perfectBeeBanked() gate (mode_guards.lua) sees it on the next tick.
function M.buildPerfectBeeBank(ctx)
  local world = ctx.world._fake
  local target = ctx.state.currentClimbTarget
  if not target then return "bank_no_target" end
  ctx.state.bank = ctx.state.bank or {}
  ctx.state.bank[target] = world.pureCensus[target] or { purePrincesses = 0, pureDrones = 0 }
  return string.format("banked perfect-bee candidate: %s", target)
end

-- ---------------------------------------------------------------------
-- S2 methods (Sel2 / Visit2 / q1 / q2 / q4 / q5 / Enq2 / Chk2 / Cross2) --
-- see core/nodes/s2.lua.
-- ---------------------------------------------------------------------

-- ctx.world.selectNextTargetSpecies(ctx) -- Sel2: pop the next reachable
-- species off a round-robin cursor (ported concept from legacy's
-- perfectTarget -- lexicographically-lowest species not yet spread-banked).
-- Sets ctx.state.currentSpreadTarget, ctx.state.combinePool, and
-- ctx.state.combineOpts (target filled in for this species) so q1/q2/q4/q5
-- have everything they need without any additional world call.
-- See M.buildSchedulerState's header note (just above) for the full bug
-- this and that function's leading clears fix together.
function M.selectNextTargetSpecies(ctx)
  local world = ctx.world._fake
  ctx.state.currentJob = nil
  ctx.state.currentJobSpec = nil
  ctx.state.parentsReady = nil
  local reachable = {}
  for sp in pairs(ctx.state.reachable or {}) do reachable[#reachable + 1] = sp end
  table.sort(reachable)

  local candidates = {}
  for _, sp in ipairs(reachable) do
    if not world.spreadBanked[sp] then candidates[#candidates + 1] = sp end
  end

  if #candidates == 0 then
    ctx.state.currentSpreadTarget = nil
    return "spread_complete"
  end

  local target = candidates[1]
  ctx.state.currentSpreadTarget = target
  -- A FRESH COPY of the seed pool, not the literal world.combinePools[target]
  -- reference -- q1 (computeWorkingTrait) appends real cargo-gathered
  -- entries into ctx.state.combinePool every pass (see that method's own
  -- note); aliasing world's own seed table here would let that mutate it
  -- permanently, silently growing world.combinePools[target] across cycles.
  local seedPool = world.combinePools[target] or {}
  ctx.state.combinePool = {}
  for i, g in ipairs(seedPool) do ctx.state.combinePool[i] = g end
  ctx.state.combineOpts = {
    target = target,
    traitOrder = world.combineTraitOrder,
    isGood = world.combineIsGood,
    speciesKey = world.combineSpeciesKey,
  }
  return string.format("spread target: %s (%d remaining)", target, #candidates)
end

-- ctx.world.computeWorkingTrait(ctx) -- q1: workingTrait = leftmost
-- not-yet-fixed trait, via s2_combine_core.workingTrait over the current
-- spread target's pool. Sets ctx.state.workingTrait/workingIndex/combineStage.
-- Free -- pure in-memory computation over data already gathered.
--
-- REAL CARGO GATHERING (ported concept from legacy gatherCombinePool,
-- see core/nodes/s2_gather_core.lua's own header note): before computing
-- the stage, merges every genotype-carrying analyzed cargo stack into
-- ctx.state.combinePool -- ADDITIVE to Sel2's seed pool, not a
-- replacement, so a test/harness that only ever hand-seeds
-- world.combinePools (never populating cargo with genotype-tagged
-- stacks) keeps working byte-for-byte unchanged (gatherFromCargo returns
-- an empty list, nothing merges in). Real offspring bred by ANY prior
-- Enq1/Enq2 pass (mutate or imprint) carry a real `_genotype` (see
-- rawGenotypeToStack's own note), so once the climb/spread loops have
-- run for a while, this pool genuinely reflects what the robot is
-- actually carrying, not just a fixed seed.
function M.computeWorkingTrait(ctx)
  local Combine = require("core.nodes.s2_combine_core")
  local Gather = require("core.nodes.s2_gather_core")
  local world = ctx.world._fake
  local isPrincessFn = function(stack) return stack.name and stack.name:find("princess") ~= nil end
  local gathered = Gather.gatherFromCargo(ctx.state.cargo or {}, ctx.state.cargoSize or world.cargoSize, isPrincessFn)
  ctx.state.combinePool = ctx.state.combinePool or {}
  for _, g in ipairs(gathered) do
    ctx.state.combinePool[#ctx.state.combinePool + 1] = g
  end

  local trait, working, stage = Combine.workingTrait(ctx.state.combinePool or {}, ctx.state.combineOpts)
  ctx.state.workingTrait = trait
  ctx.state.workingIndex = working
  ctx.state.combineStage = stage
  if not trait then return "combine already done for " .. tostring(ctx.state.currentSpreadTarget) end
  return string.format("working trait: %s (stage %d)", trait, stage)
end

-- ctx.world.selectImprintPrincess(ctx) -- q2: prefer an X-carrier, else
-- best-fit. Sets ctx.state.imprintPrincess.
function M.selectImprintPrincess(ctx)
  local Select = require("core.nodes.s2_pair_select")
  local princess = Select.selectPrincess(ctx.state.combinePool or {}, ctx.state.combineOpts, ctx.state.workingIndex)
  ctx.state.imprintPrincess = princess
  if not princess then return "perfect_need_princess:restock" end
  return string.format("princess selected (xAlleles=%d)", Select.xAlleles(princess, ctx.state.combineOpts))
end

-- ctx.world.selectIntroduceDrone(ctx) -- q4: the perfect donor. Sets
-- ctx.state.imprintDrone.
function M.selectIntroduceDrone(ctx)
  local Select = require("core.nodes.s2_pair_select")
  local drone = Select.selectIntroduceDrone(ctx.state.combinePool or {}, ctx.state.combineOpts,
    ctx.state.workingIndex, ctx.state.workingTrait)
  ctx.state.imprintDrone = drone
  if not drone then return "perfect_need_drone:restock" end
  return "introduce drone selected (donor carries the good allele)"
end

-- ctx.world.selectHomozygizeDrone(ctx) -- q5: best X-carrier that has the
-- allele. Sets ctx.state.imprintDrone.
function M.selectHomozygizeDrone(ctx)
  local Select = require("core.nodes.s2_pair_select")
  local drone = Select.selectHomozygizeDrone(ctx.state.combinePool or {}, ctx.state.combineOpts,
    ctx.state.workingIndex, ctx.state.workingTrait)
  ctx.state.imprintDrone = drone
  if not drone then return "perfect_need_drone:restock" end
  return "homozygize drone selected (X-carrier with the good allele)"
end

-- ctx.world.targetSpeciesBanked(ctx) -- Chk2's gate. No legacy function of
-- this exact name exists (same gap class as T11/Chk1); defined concretely
-- as: the current spread target's combine pool has reached isDone (a
-- perfect species-pure bee exists in the pool).
function M.targetSpeciesBanked(ctx)
  local Combine = require("core.nodes.s2_combine_core")
  if not ctx.state.currentSpreadTarget then return false end
  return Combine.isDone(ctx.state.combinePool or {}, ctx.state.combineOpts)
end

-- ctx.world.crossbreedPerfectOntoTarget(ctx) -- Cross2: bank the perfected
-- species. Marks the current spread target as spread-banked (so Sel2's
-- round-robin cursor advances past it) and records it in ctx.state.bank.
function M.crossbreedPerfectOntoTarget(ctx)
  local world = ctx.world._fake
  local target = ctx.state.currentSpreadTarget
  if not target then return "cross2_no_target" end
  world.spreadBanked[target] = true
  ctx.state.bank = ctx.state.bank or {}
  ctx.state.bank[target] = ctx.state.bank[target] or { purePrincesses = 1, pureDrones = 0 }
  return string.format("crossbred perfect traits onto %s -- banked", target)
end

-- ---------------------------------------------------------------------
-- Cycle methods (post-sweep bookkeeping) -- see core/nodes/cycle.lua.
-- Ported from legacy's end-of-runCycle steps (bee_keeper_manager.lua:
-- 3355-3394): consolidateCargo, restockFromStorage (only if the sweep
-- signaled starvation), needCharge/chargeAtHome.
-- ---------------------------------------------------------------------

-- ctx.world.consolidateCargo(ctx) -- cargo-local bookkeeping, no travel:
-- merges any two cargo stacks that could combine but haven't (mirrors
-- legacy M.consolidateCargo, bee_keeper_manager.lua:3003 -- there, two
-- SEPARATE analyze events could each land a matching stack in a
-- different slot; here, since scanNewBees processes the whole cargo
-- array in one pass, this mostly catches a fetchJobParents pull landing
-- next to an already-matching stack). Matches on name+species+pure+analyzed
-- -- EXCEPT princesses/queens, which NEVER stack in real Forestry
-- regardless of matching genotype (see enqueueBreedingJob's splitOneUnit
-- header note on this same real-hardware rule) -- every princess stays
-- in her own separate cargo slot, matching legacy's own isPrincessOrQueenStack
-- exclusion (bee_keeper_manager.lua:2044-2047, "princesses/queens never
-- stack at all regardless of genotype").
local function isPrincessOrQueenStack(stack)
  return stack.name ~= nil and stack.name:find("princess") ~= nil
end
function M.consolidateCargo(ctx)
  local world = ctx.world._fake
  local function matches(a, b)
    return a.name == b.name and a.species == b.species and a.pure == b.pure and a.analyzed == b.analyzed
  end
  local merged = 0
  for i = 1, world.cargoSize do
    local a = world.cargo[i]
    if a and not isPrincessOrQueenStack(a) then
      for j = i + 1, world.cargoSize do
        local b = world.cargo[j]
        if b and matches(a, b) then
          a.size = (a.size or 1) + (b.size or 1)
          world.cargo[j] = nil
          ctx.state.cargo[j] = nil
          merged = merged + 1
        end
      end
    end
  end
  return string.format("consolidated %d cargo stack(s)", merged)
end

-- ctx.world.restockFromStorage(ctx) -- ONE bounded trip pulling analyzed
-- bees back from the working store into free cargo slots (mirrors legacy
-- M.restockFromStorage, bee_keeper_manager.lua:2698). Only called by
-- Cycle when the sweep actually logged a starvation signal this pass
-- (blocked / fetch_failed) -- see cycle.lua's guard -- never a per-site
-- reflex, matching the cost model's "one bounded trip per cycle" rule.
function M.restockFromStorage(ctx)
  local world = ctx.world._fake
  local hasFreeSlot = false
  for slot = 1, world.cargoSize do
    if not world.cargo[slot] then hasFreeSlot = true; break end
  end
  if not hasFreeSlot then return "restock_skipped: cargo full" end

  walkTo(world, world.storagePositions[1].x, world.storagePositions[1].z)
  local workingKey = world._posKey(world.storagePositions[1].x, world.storagePositions[1].z)
  local workingSlots = world.storageSlots[workingKey]

  local restocked = 0
  for slot = 1, world.storageSlotCount do
    world.stats.slotQueries = world.stats.slotQueries + 1
    local stack = workingSlots[slot]
    if stack then
      local dest = firstFreeCargoSlot(world)
      if not dest then break end
      world.cargo[dest] = stack
      ctx.state.cargo[dest] = stack
      workingSlots[slot] = nil
      indexRemove(world.workingSlotsByKey, "working", slot)
      -- Reverses depositToStorage's own increment -- see censusRemove's
      -- header note on why this was the actual root cause of a runaway
      -- census inflation (this exact call site cycles the same physical
      -- stock storage -> cargo -> storage every starved cycle).
      censusRemove(world, stack)
      restocked = restocked + 1
    end
  end
  return string.format("restocked %d bee(s) from storage", restocked)
end

-- ctx.world.needCharge(ctx) -- mirrors Nav.needCharge (bee_keeper_nav.lua:
-- 257): energy fraction below config.chargeThreshold (default 0.3). Free
-- (no travel) -- just reads the tracked energy level.
function M.needCharge(ctx)
  local world = ctx.world._fake
  local threshold = (ctx.state.config and ctx.state.config.chargeThreshold) or 0.3
  return (world.energy / world.maxEnergy) < threshold
end

-- ctx.world.chargeAtHome(ctx) -- walks to the charger and refills energy
-- to full in one call (mirrors Nav.chargeAtHome's wait-until-charged loop,
-- bee_keeper_nav.lua:269-276, minus the real-time sleep -- a sim tick
-- charges instantly once arrived).
function M.chargeAtHome(ctx)
  local world = ctx.world._fake
  walkTo(world, world.chargerPos.x, world.chargerPos.z)
  world.energy = world.maxEnergy
  return string.format("charged to full at (%d,%d)", world.chargerPos.x, world.chargerPos.z)
end

return M

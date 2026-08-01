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
    -- Honey barrel: robot's own analyze-fuel refill source (legacy restockHoney).
    honeyBarrel = { x = opts.honeyBarrelX or -3, z = opts.honeyBarrelZ or 0 },
    honeyRemaining = opts.honeyRemaining or 640,
    honeyPerRefuel = opts.honeyPerRefuel or 64,
    -- config surfaced into ctx.state.config by the harness; kept on world too
    -- so a test can seed it in one place.
    minFreeSlotsBeforeDiscard = opts.minFreeSlotsBeforeDiscard or 3,
    -- Simplified species-graph stand-in for the Mode-dispatch nodes
    -- (R8/R9/T7/Climb/Reach). NOT a port of legacy's full mutation graph
    -- (bee_mutation_graph.lua) -- that's real breeding-path planning and
    -- belongs to the climb loop (S1), migrated in a later pass. Here it's
    -- just enough for Mode's target-selection nodes to do real, testable
    -- work: a fixed list of species this world considers "reachable" (no
    -- cost/plan computation yet).
    reachableSpecies = opts.reachableSpecies or { "Forest", "Meadows", "Common" },
    stats = { moves = 0, slotQueries = 0 },
  }

  local function posKey(x, z) return x .. ":" .. z end

  for _, p in ipairs(world.storagePositions) do
    local key = posKey(p.x, p.z)
    world.storageSlots[key] = {
      [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1 },
      [2] = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 3 },
    }
  end

  for _, p in ipairs(world.bankPositions) do
    world.bankSlots[posKey(p.x, p.z)] = {}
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
  local occupied = 0
  for slot = 1, world.cargoSize do
    world.stats.slotQueries = world.stats.slotQueries + 1
    local stack = world.cargo[slot]
    ctx.state.cargo[slot] = stack
    if stack then occupied = occupied + 1 end
  end
  return string.format("cargo scanned: %d/%d slots occupied", occupied, world.cargoSize)
end

-- ctx.world.scanAllStorage(ctx) -- visits every storage position, per-slot.
-- Populates ctx.state.storage.slotsByKey (species -> list of {x,z,slot})
-- and ctx.state.storage.census (species -> occupied-slot count). This is
-- the EXPENSIVE case the cost model warns about: one move per position,
-- one query per slot in that position, no shortcut available.
function M.scanAllStorage(ctx)
  local world = ctx.world._fake
  local slotsByKey, census = {}, {}
  local totalOccupied, totalSlots = 0, 0

  for _, pos in ipairs(world.storagePositions) do
    world.stats.moves = world.stats.moves + 1 -- one walk to this position
    local key = world._posKey(pos.x, pos.z)
    local slots = world.storageSlots[key] or {}
    for slot = 1, world.storageSlotCount do
      world.stats.slotQueries = world.stats.slotQueries + 1 -- one getStackInSlot-equivalent
      totalSlots = totalSlots + 1
      local stack = slots[slot]
      if stack then
        totalOccupied = totalOccupied + 1
        local species = stack.species or stack.name
        slotsByKey[species] = slotsByKey[species] or {}
        table.insert(slotsByKey[species], { x = pos.x, z = pos.z, slot = slot })
        census[species] = (census[species] or 0) + 1
      end
    end
  end

  ctx.state.storage = { slotsByKey = slotsByKey, census = census }
  return string.format("storage scanned: %d position(s), %d/%d slots occupied",
    #world.storagePositions, totalOccupied, totalSlots)
end

-- ctx.world.visitAllApiaries(ctx) -- visits every apiary once: extracts any
-- output into cargo (first free slot), tops up honey if reported empty (not
-- modeled yet -- always "not needed" until honey is wired into this fake
-- world). Populates ctx.state.apiaries.
function M.visitAllApiaries(ctx)
  local world = ctx.world._fake
  ctx.state.apiaries = {}
  local extracted = 0

  local function firstFreeCargoSlot()
    for slot = 1, world.cargoSize do
      if not world.cargo[slot] then return slot end
    end
    return nil
  end

  for _, a in ipairs(world.apiaries) do
    world.stats.moves = world.stats.moves + 1 -- one walk to this apiary
    local key = world._posKey(a.x, a.z)

    for _, item in ipairs(a.output) do
      world.stats.slotQueries = world.stats.slotQueries + 1 -- inspecting the output slot
      local dest = firstFreeCargoSlot()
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

-- ctx.world.extractInputOutputBees(ctx) -- ported from legacy harvestSite.
-- Pulls ctx.state.currentSite's product output into cargo (first free slot
-- each). One move to the site, one slot-query per product item found.
function M.extractInputOutputBees(ctx)
  local world = ctx.world._fake
  local site = ctx.state.currentSite
  if not site then return "extract_no_current_site" end

  world.stats.moves = world.stats.moves + 1 -- walk to the site
  local extracted = 0

  for _, item in ipairs(site.output or {}) do
    world.stats.slotQueries = world.stats.slotQueries + 1 -- inspecting the product slot
    local dest = firstFreeSlot(world.cargo, world.cargoSize)
    if dest then
      world.cargo[dest] = item
      ctx.state.cargo[dest] = item
      extracted = extracted + 1
    end
  end
  site.output = {}

  return string.format("extracted %d item(s) from site", extracted)
end

-- ctx.world.depositToStorage(ctx) -- ported from legacy depositBeesAcrossStores.
-- Routes every occupied cargo slot: a PURE bee whose species is still below
-- bank reserve (world.minPrincesses/minDrones, tracked in world.bankCensus)
-- tops the bank up first; everything else (surplus pure, every hybrid)
-- lands in a working store. Bank and working are separate physical stores
-- (Gap #5), each costing one move + one slot-query per deposited stack.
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
      local census = world.bankCensus[sp] or { purePrincesses = 0, pureDrones = 0 }
      local isPrincess = stack.name and stack.name:find("princess") ~= nil
      local role = isPrincess and "purePrincesses" or "pureDrones"
      local reserve = isPrincess and world.minPrincesses or world.minDrones
      local roomInBank = stack.pure and (census[role] < reserve)

      if roomInBank then
        if not visitedBank then world.stats.moves = world.stats.moves + 1; visitedBank = true end
        world.stats.slotQueries = world.stats.slotQueries + 1
        local dest = firstFreeSlot(bankSlots, world.bankSlotCount)
        if dest then
          bankSlots[dest] = stack
          census[role] = census[role] + 1
          world.bankCensus[sp] = census
          world.cargo[slot] = nil
          ctx.state.cargo[slot] = nil
          toBank = toBank + 1
          deposited = deposited + 1
        end
      else
        if not visitedWorking then world.stats.moves = world.stats.moves + 1; visitedWorking = true end
        world.stats.slotQueries = world.stats.slotQueries + 1
        local dest = firstFreeSlot(workingSlots, world.storageSlotCount)
        if dest then
          workingSlots[dest] = stack
          world.cargo[slot] = nil
          ctx.state.cargo[slot] = nil
          toWorking = toWorking + 1
          deposited = deposited + 1
        end
      end
    end
  end

  return string.format("deposited %d (bank=%d, working=%d)", deposited, toBank, toWorking)
end

-- ctx.world.scanNewBees(ctx) -- ported from legacy analyzeWorkingSlots.
-- "Analyzes" any un-analyzed cargo bee (marks it .analyzed = true), one
-- world.honeyRemaining^H^H^H ctx.state.honeyCount unit spent per bee. Does
-- NOT travel or query storage -- purely a cargo-local + honeyCount op.
function M.scanNewBees(ctx)
  local world = ctx.world._fake
  ctx.state.honeyCount = ctx.state.honeyCount or 0
  local analyzed = 0

  for slot = 1, world.cargoSize do
    local stack = world.cargo[slot]
    if stack and not stack.analyzed then
      if ctx.state.honeyCount <= 0 then break end -- out of analyze fuel this pass
      stack.analyzed = true
      ctx.state.honeyCount = ctx.state.honeyCount - 1
      analyzed = analyzed + 1
    end
  end

  return string.format("analyzed %d bee(s), honeyCount now %d", analyzed, ctx.state.honeyCount)
end

-- ctx.world.refuelFromHoneyBarrel(ctx) -- ported from legacy restockHoney.
-- Tops ctx.state.honeyCount up from the honey barrel (one move + one slot
-- scan, per the cost model -- no free remote refill).
function M.refuelFromHoneyBarrel(ctx)
  local world = ctx.world._fake
  world.stats.moves = world.stats.moves + 1 -- walk to the honey barrel
  world.stats.slotQueries = world.stats.slotQueries + 1 -- scan the barrel slot

  if world.honeyRemaining <= 0 then
    return "refuel_failed: barrel empty"
  end

  local amount = math.min(world.honeyPerRefuel, world.honeyRemaining)
  world.honeyRemaining = world.honeyRemaining - amount
  ctx.state.honeyCount = (ctx.state.honeyCount or 0) + amount

  return string.format("refueled %d honey (barrel has %d left)", amount, world.honeyRemaining)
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

  local discarded = 0
  for slot = 1, world.cargoSize do
    local stack = world.cargo[slot]
    if stack and isBankedHybrid(stack) then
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

-- ctx.world.rainbowCollect(ctx) -- ported from legacy rainbowTarget
-- (bee_keeper_manager.lua:1720) + Rainbow.nextTarget (bee_rainbow.lua:58).
-- Picks the next reachable-but-not-yet-banked species as ctx.state.target
-- (lexicographically lowest, matching the legacy tie-break). No banked
-- target remaining -> "rainbow_complete".
function M.rainbowCollect(ctx)
  local world = ctx.world._fake
  local candidates = {}
  for _, sp in ipairs(world.reachableSpecies) do
    if not isBanked(ctx, sp) then candidates[#candidates + 1] = sp end
  end
  table.sort(candidates)

  if #candidates == 0 then
    ctx.state.target = nil
    return "rainbow_complete"
  end

  ctx.state.target = candidates[1]
  return string.format("rainbow target: %s (%d remaining)", candidates[1], #candidates)
end

-- ctx.world.speciesClimb(ctx) -- mutate toward ONE chosen target species
-- (ctx.state.config.targetSpecies), per the "Species Crossing" mode. Unlike
-- rainbowCollect this does NOT pick among candidates -- the target is fixed
-- by config; this just reports whether it's already banked.
function M.speciesClimb(ctx)
  local target = ctx.state.config and ctx.state.config.targetSpecies
  if not target then return "species_climb_no_target_configured" end
  ctx.state.target = target
  if isBanked(ctx, target) then
    return string.format("species target '%s' already banked", target)
  end
  return string.format("species climbing toward '%s'", target)
end

-- ctx.world.shortestMutatePathToPerfectAlleles(ctx) -- ported from the
-- chart's T7. Full donor-set planning (legacy bee_mutation_graph.lua) is a
-- later migration pass; for now this seeds ctx.state.climbSteps with the
-- single configured perfect-species target so Climb has something real to
-- pop, matching the shape (a list of unmet steps) the real planner will
-- populate richer later.
function M.shortestMutatePathToPerfectAlleles(ctx)
  local target = ctx.state.config and ctx.state.config.perfectSpecies
  if not target then return "traitmax_no_target_configured" end
  ctx.state.climbSteps = { target }
  return string.format("planned path to '%s' (%d step(s))", target, #ctx.state.climbSteps)
end

-- ctx.world.selectNextParentSpecies(ctx) -- Climb: "pop the deepest unmet
-- step". Pops the LAST entry of ctx.state.climbSteps (deepest/most-recently
-- pushed) into ctx.state.currentClimbTarget. Visit1/S1 (which would consume
-- currentClimbTarget to fetch/breed parents) aren't migrated yet, so this
-- node is still a leaf per Gap #1 -- it does real, testable work (the pop)
-- and rests.
function M.selectNextParentSpecies(ctx)
  local steps = ctx.state.climbSteps
  if not steps or #steps == 0 then
    return "climb_no_steps_pending"
  end
  local step = table.remove(steps) -- pop deepest (last pushed)
  ctx.state.currentClimbTarget = step
  return string.format("selected parent species step: %s (%d remaining)", step, #steps)
end

-- ctx.world.getAllReachableSpecies(ctx) -- ported from Rainbow.reachableTargets
-- (bee_rainbow.lua:34). Populates ctx.state.reachable with every species
-- this (simplified) world graph considers producible.
function M.getAllReachableSpecies(ctx)
  local world = ctx.world._fake
  ctx.state.reachable = {}
  for _, sp in ipairs(world.reachableSpecies) do
    ctx.state.reachable[sp] = true
  end
  return string.format("reachable species: %d", #world.reachableSpecies)
end

return M

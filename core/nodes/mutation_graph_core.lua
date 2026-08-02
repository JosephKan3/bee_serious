--[[
  mutation_graph_core.lua — the real mutation-graph AND-OR fixpoint planner,
  ported from legacy/bee_mutation_graph.lua nearly verbatim (it was already
  a pure, no-hardware, fully-testable module — the port changes only the
  require path style, nothing else). This is what backs Mode dispatch's
  R8/R9/T7 (core/nodes/mode.lua) with a REAL reachability/cost computation
  instead of the earlier fixed-species-list placeholder — see
  docs/rainbow_traitmax_flow.md's Gap notes and core/world/interface.md's
  "Known gaps" section, which this module closes.

  DATA SHAPE (one entry per mutation, from getBeeBreedingData):
    { allele1="Forest", allele2="Meadows", chance=15.0, result="Common",
      specialConditions={ "Occurs within a plains biome.", ... } }
  allele1/allele2/result are plain species DISPLAY NAMES (strings).
  Princess/drone DIRECTION matters for triggering a mutation: CONFIRMED
  allele1 = princess, allele2 = drone (matches the design doc's
  directionality rule elsewhere in this codebase).

  PATH SELECTION: when multiple breeding paths reach a target, prefer the
  LEAST special-condition burden (dimension >> foundation > biome > climate
  > time > none), then fewest steps, then highest chance.

  A mutation needs BOTH parents, so this is a min-cost AND-OR graph
  (hypergraph) problem, not a simple shortest path — and mutation graphs
  contain cycles (e.g. A+B->C and C+D->A). Costs are computed by
  Bellman-Ford-style fixpoint RELAXATION (not naive memoized DFS, which is
  order-dependent and wrong on cyclic AND-OR graphs): cost of every
  species is relaxed against every recipe repeatedly until nothing
  improves. Every step adds STEP_COST (> 0), so the chosen-recipe
  pointers can't form a cycle, which makes tree reconstruction acyclic.
--]]

local M = {}

-- ============================================================
-- Special-condition classification + cost
-- ============================================================

M.CONDITION_COST = {
  dimension = 10000,   -- "Required Dimension Moon" -- whole setup must be in that dim
  foundation = 1000,   -- "Requires Block of Zinc as a foundation." -- place a block
  biome = 500,         -- "Occurs within a nether biome." / "Required Biome ..."
  climate = 300,       -- "Requires Icy temperature." / "... humidity." / "between ..."
  time = 100,          -- "During the night." / "During the New Moon" / date windows
  unknown = 300,       -- anything unrecognized -- treat as moderately hard
}

M.STEP_COST = 1            -- per breeding step (secondary to conditions)
M.LEAF_ACQUIRE_COST = 1    -- acquiring a base (unproducible) species the user lacks

-- Classify one condition string into a category key (see M.CONDITION_COST).
function M.classifyCondition(str)
  local s = tostring(str):lower()
  if s:find("dimension") then return "dimension" end
  if s:find("foundation") then return "foundation" end
  if s:find("biome") then return "biome" end
  if s:find("temperature") or s:find("humidity") then return "climate" end
  if s:find("during") or s:find("between") or s:find("night") or s:find("moon") then return "time" end
  return "unknown"
end

-- Total ordinal cost of a recipe's special conditions (0 if unconditional).
function M.conditionCost(conditions)
  if not conditions then return 0 end
  local total = 0
  for _, c in ipairs(conditions) do
    total = total + (M.CONDITION_COST[M.classifyCondition(c)] or M.CONDITION_COST.unknown)
  end
  return total
end

-- ============================================================
-- Graph parsing / normalization
-- ============================================================

-- Turns the raw getBeeBreedingData array into an indexed graph:
--   byResult[result] = { { princess, drone, chance, conditions, condCost }, ... }
--   allSpecies       = set of every species name (any role)
--   producible       = set of species that are some mutation's result
--   leaves           = set of species that appear ONLY as parents (base stock)
function M.build(rawMutations)
  local byResult, allSpecies, producible, asParent = {}, {}, {}, {}
  for _, m in ipairs(rawMutations) do
    local princess, drone, result = m.allele1, m.allele2, m.result
    if princess and drone and result then
      allSpecies[princess] = true
      allSpecies[drone] = true
      allSpecies[result] = true
      asParent[princess] = true
      asParent[drone] = true
      producible[result] = true
      byResult[result] = byResult[result] or {}
      table.insert(byResult[result], {
        princess = princess,
        drone = drone,
        chance = m.chance or 0,
        conditions = m.specialConditions or {},
        condCost = M.conditionCost(m.specialConditions),
      })
    end
  end
  local leaves = {}
  for name in pairs(asParent) do
    if not producible[name] then leaves[name] = true end
  end
  return { byResult = byResult, allSpecies = allSpecies, producible = producible, leaves = leaves }
end

-- Convenience: parse a serialization.serialize() string (valid Lua) into a
-- graph. Kept separate from M.build so the planner stays free of any string/IO
-- concern and tests can pass a plain table. `loader` defaults to Lua's load.
function M.parse(serialized, loader)
  loader = loader or load
  local chunk = loader("return " .. serialized)
  return M.build(chunk())
end

-- ============================================================
-- Tree planner
-- ============================================================

local CHANCE_TIEBREAK = 0.001

-- Relaxes cost[] for ALL species at once from the owned set. Returns
-- { cost = { [species]=number }, recipe = { [species]=chosenRecipe|nil } }.
-- cost[s] absent = unreachable. recipe[s] nil = owned or an acquirable leaf.
-- Missing (unproducible, unowned) species get a fixed LEAF_ACQUIRE_COST so a
-- tree that needs them is still planned; the reconstruction reports which ones
-- a given target actually uses.
function M.computeCosts(graph, owned)
  owned = owned or {}
  local cost, recipe = {}, {}

  for s in pairs(owned) do cost[s] = 0 end
  -- Every unproducible species in the graph is a parent-only leaf (never a
  -- result). Unowned ones are acquirable base stock at a fixed small cost.
  for s in pairs(graph.leaves) do
    if not owned[s] then cost[s] = M.LEAF_ACQUIRE_COST end
  end

  local changed = true
  while changed do
    changed = false
    for result, recipes in pairs(graph.byResult) do
      if not owned[result] then
        for _, r in ipairs(recipes) do
          local cp, cd = cost[r.princess], cost[r.drone]
          if cp and cd then
            local cand = M.STEP_COST + r.condCost + cp + cd - (r.chance or 0) * CHANCE_TIEBREAK
            if cost[result] == nil or cand < cost[result] then
              cost[result] = cand
              recipe[result] = r
              changed = true
            end
          end
        end
      end
    end
  end

  return { cost = cost, recipe = recipe }
end

-- Walks the chosen-recipe tree (costs.recipe, from computeCosts) rooted at
-- `target` in TOPOLOGICAL order: visit(species, recipe) fires for each species
-- that must be BRED (has a chosen recipe) only AFTER both its parents have been
-- walked. Shared intermediates are visited exactly once; cycle-safe. Traversal
-- stops at owned species (a boundary). onLeaf(species), if given, fires once
-- per acquirable base leaf the tree depends on (reachable, not owned, no chosen
-- recipe).
function M.traverseTree(recipe, owned, target, visit, onLeaf)
  owned = owned or {}
  local seen = {}
  local function walk(species)
    if owned[species] or seen[species] then return end
    seen[species] = true
    local r = recipe[species]
    if not r then
      if onLeaf then onLeaf(species) end
      return
    end
    walk(r.princess)
    walk(r.drone)
    visit(species, r)
  end
  walk(target)
end

-- Plans a breeding tree for one target from a precomputed cost table (from
-- M.computeCosts). Kept separate so a caller checking many targets against the
-- same owned set computes the fixpoint ONCE. Just accumulates M.traverseTree.
--
-- Returns:
--   { reachable=bool, alreadyOwned=bool,
--     steps = { { result, princess, drone, chance, conditions }, ... },
--             -- topologically ordered: every step's parents are owned, a
--             -- missing leaf, or produced by an EARLIER step.
--     missingLeaves = { name, ... },  -- base species THIS tree needs that
--             -- aren't owned -- what the user must go gather.
--     totalCost = number|nil }
function M.buildPlan(owned, target, costs)
  owned = owned or {}
  if owned[target] then
    return { reachable = true, alreadyOwned = true, steps = {}, missingLeaves = {}, totalCost = 0 }
  end
  if costs.cost[target] == nil then
    return { reachable = false, alreadyOwned = false, steps = {}, missingLeaves = {}, totalCost = nil }
  end

  local steps, missing = {}, {}
  M.traverseTree(costs.recipe, owned, target,
    function(species, r)
      table.insert(steps, {
        result = species, princess = r.princess, drone = r.drone,
        chance = r.chance, conditions = r.conditions,
      })
    end,
    function(leaf) missing[leaf] = true end)

  return {
    reachable = true, alreadyOwned = false, steps = steps,
    missingLeaves = M._setToSortedList(missing), totalCost = costs.cost[target],
  }
end

-- Convenience: full plan for one target (computes the cost fixpoint then
-- reconstructs). Planning is rare (one target request), so the per-call
-- fixpoint is fine; use computeCosts + buildPlan directly to reuse one
-- fixpoint across many targets.
function M.planBreedingTree(graph, owned, target)
  return M.buildPlan(owned, target, M.computeCosts(graph, owned))
end

-- Deterministic sorted list from a set (stable output for logs/tests).
function M._setToSortedList(set)
  local list = {}
  for k in pairs(set) do table.insert(list, k) end
  table.sort(list)
  return list
end

return M

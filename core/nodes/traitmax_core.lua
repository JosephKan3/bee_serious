--[[
  traitmax_core.lua — T7's real donor-set planning, ported from
  legacy/bee_traitmax_mutation.lua (donor selection, pure/no-deps) +
  legacy/bee_traitmax.lua (phase/nextDonor/remaining orchestration).

  SCOPE NOTE (documented, deliberate): legacy's bee_traitmax.lua also
  calls bee_templates.lua to reconcile Java-enum-keyed template data
  (from a one-time real-hardware dump, bee_templates.dat) into live
  display-name-keyed values via bee_allele_values.lua's raw-genome value
  tables. That reconciliation layer is real-hardware-data-LOADING
  machinery with no bearing on sim correctness -- the sim doesn't read
  bee_templates.dat and has no real Forestry allele-value system (see
  core/world/interface.md's "Known gaps" — no real bee genetics exists
  in core/sim yet). This module is ported to accept an ALREADY
  live-name-keyed template map directly (`templates = {[species] =
  {[trait]=value}}`), which is what a sim harness naturally provides and
  what a real MC integration would also eventually produce via its own
  scan step, not a static data file. `M.plan` below is therefore the
  donor-selection/set-cover core (selectDonors, tested against real
  bee_traitmax_mutation_test.lua parity) PLUS the phase/nextDonor/
  remaining orchestration (tested against bee_traitmax_test.lua parity,
  minus its bee_templates.lua-dependent "real data" case, which doesn't
  apply here).
--]]

local Rainbow = require("core.nodes.rainbow_core")

local M = {}

-- ============================================================
-- Donor selection (ported from bee_traitmax_mutation.lua)
-- ============================================================

-- Species whose template carries a GOOD allele for `trait`.
function M.donorsForTrait(templates, trait, isGood)
  local set = {}
  for sp, tmpl in pairs(templates or {}) do
    local v = tmpl[trait]
    if v ~= nil and isGood(trait, v) then set[sp] = true end
  end
  return set
end

local function sortedList(set)
  local l = {}
  for k in pairs(set) do l[#l + 1] = k end
  table.sort(l)
  return l
end

-- Choose donor species covering every coverable trait, greedily minimizing NEW
-- acquisitions (species already owned are "free"). owned is an optional set.
-- Returns:
--   { donors      = { species, ... },        -- the chosen donor set (sorted)
--     perTrait    = { [trait] = species },    -- which donor covers each trait
--     needed      = { species, ... },         -- donors not currently owned -> MUTATE for these
--     uncoverable = { trait, ... } }          -- no known species is good at these
function M.selectDonors(templates, traitList, isGood, owned)
  owned = owned or {}

  -- goodAt[species] = set of traits it supplies; coverable = traits any species covers.
  local goodAt, coverable = {}, {}
  for _, trait in ipairs(traitList) do
    local donors = M.donorsForTrait(templates, trait, isGood)
    if next(donors) then coverable[trait] = true end
    for sp in pairs(donors) do
      goodAt[sp] = goodAt[sp] or {}
      goodAt[sp][trait] = true
    end
  end

  -- Greedy set cover over the coverable traits, prioritizing FEWEST NEW
  -- ACQUISITIONS (a mutation is expensive; an already-owned species is free). An
  -- owned donor that covers any still-uncovered trait always beats a new one --
  -- the bonus exceeds the largest possible coverage count -- so new species are
  -- only chosen for traits no owned species can supply. Within a class, higher
  -- coverage wins; sorted iteration breaks remaining ties deterministically.
  local ownedBonus = #traitList + 1
  local uncovered = {}
  for t in pairs(coverable) do uncovered[t] = true end
  local chosen, perTrait = {}, {}
  while next(uncovered) do
    local best, bestScore
    for _, sp in ipairs(sortedList(goodAt)) do
      if not chosen[sp] then
        local score = 0
        for t in pairs(goodAt[sp]) do if uncovered[t] then score = score + 1 end end
        if score > 0 then
          local adj = score + (owned[sp] and ownedBonus or 0)
          if not best or adj > bestScore then best, bestScore = sp, adj end
        end
      end
    end
    if not best then break end
    chosen[best] = true
    for t in pairs(goodAt[best]) do
      if uncovered[t] then perTrait[t] = best; uncovered[t] = nil end
    end
  end

  local needed = {}
  for _, sp in ipairs(sortedList(chosen)) do
    if not owned[sp] then needed[#needed + 1] = sp end
  end
  local uncoverable = {}
  for _, trait in ipairs(traitList) do
    if not coverable[trait] then uncoverable[#uncoverable + 1] = trait end
  end
  return {
    donors = sortedList(chosen),
    perTrait = perTrait,
    needed = needed,
    uncoverable = uncoverable,
  }
end

-- ============================================================
-- Two-phase orchestration (ported from bee_traitmax.lua, minus the
-- bee_templates.lua Java-enum reconciliation layer -- see file header)
-- ============================================================

-- Decide the donor species to acquire so their templates collectively supply a
-- good allele for every coverable trait.
--   graph          : mutation_graph_core.build() result
--   ownedLeaves    : set { [species]=true } of base leaves held
--   templates      : { [liveSpeciesName] = { [trait]=rawValue } } -- ALREADY
--                    live-name-keyed (see file header scope note)
--   traitList      : traits to maximize
--   isGood         : isGood(trait, rawValue) -> bool
--   bankedSpecies  : optional set of species already banked (treated as owned)
-- Returns:
--   { donorSet    = { [species]=true },   -- Phase A acquire targets
--     donors      = { species, ... },     -- sorted
--     perTrait    = { [trait]=species },   -- which donor supplies each trait
--     needed      = { species, ... },     -- donors not owned/banked -> mutate for
--     uncoverable = { trait, ... } }        -- no reachable species is good at these
function M.plan(graph, ownedLeaves, templates, traitList, isGood, bankedSpecies)
  -- Owned for the greedy preference = base leaves + already-banked species.
  local owned = {}
  for sp in pairs(ownedLeaves or {}) do owned[sp] = true end
  for sp in pairs(bankedSpecies or {}) do owned[sp] = true end

  local sel = M.selectDonors(templates, traitList, isGood, owned)
  local donorSet = {}
  for _, sp in ipairs(sel.donors) do donorSet[sp] = true end

  return {
    donorSet = donorSet,
    donors = sel.donors,
    perTrait = sel.perTrait,
    needed = sel.needed,
    uncoverable = sel.uncoverable,
  }
end

-- Which phase the project is in, given which donor species are banked purebred.
-- "acquire" while any donor is still unbanked; "combine" once all are.
function M.phase(donorSet, banked)
  for sp in pairs(donorSet or {}) do
    if not (banked or {})[sp] then return "acquire" end
  end
  return "combine"
end

-- The next donor to bank in Phase A: shallowest-first over the donor set,
-- reusing rainbow's ordering (banked species + base leaves count as parents).
-- Returns nil when every donor is banked.
function M.nextDonor(graph, ownedLeaves, banked, donorSet)
  return Rainbow.nextTarget(graph, ownedLeaves, banked, donorSet)
end

-- How many donors are still unbanked (Phase A progress).
function M.remaining(donorSet, banked)
  return Rainbow.remaining(banked, donorSet)
end

return M

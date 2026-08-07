--[[
  genetics_core.lua — real Mendelian bee genetics, ported from
  legacy/bee_keeper_sim.lua's genetics section (crossRaw/mate/
  applyMutation/speciesDominanceRank/attemptMutation, lines ~126-343).
  This is what closes core/world/interface.md's last "Known gaps" entry:
  breeding jobs previously only RECORDED intent (enqueueBreedingJob);
  nothing ever produced an actual offspring stack with computed alleles.

  Operates on RAW genotypes: { [trait] = { active = rawValue, inactive =
  rawValue }, ... }, where `species` is a special trait whose value is a
  species-name TABLE ({name=...}), not a plain value — matching the real
  Forestry/OC data shape bee_trait_config.lua documents (species is
  nested, not a plain string).

  SCOPE NOTE (documented, deliberate, same pattern as traitmax_core.lua):
  this module doesn't hardcode bee_trait_config.lua's specific trait
  target/scoring values (GTNH-specific game balance) or
  bee_allele_values.lua's normalized-name-to-raw-value conversion tables
  (real-hardware-data-loading machinery). Every function here is
  parameterized by `traitList` (which traits to track) and accepts raw
  values directly — a caller (sim harness or future MC integration)
  supplies its own trait list and default/template genotypes, matching
  how a real scan would produce them.
--]]

local M = {}

-- Deterministic, ARBITRARY dominance rank for a species name (higher =
-- more dominant). Real per-species dominance isn't exposed by the OC
-- API, and the robot's logic must be correct for ANY dominance
-- assignment -- so this is just a stable pseudo-rank that reproduces the
-- real behavior "a hybrid expresses its DOMINANT species allele as
-- active", forcing genotype-based reasoning (active==inactive) rather
-- than reasoning by displayed species.
function M.speciesDominanceRank(name)
  local h = 0
  for i = 1, #name do h = (h * 31 + name:byte(i)) % 1000003 end
  return h
end

local function pickRawAllele(alleles)
  if math.random() < 0.5 then return alleles.active end
  return alleles.inactive
end

-- parentA/parentB: { [trait] = { active = rawValue, inactive = rawValue } }.
-- Each offspring allele is one random pick from each parent. For the
-- SPECIES locus the expressed (active) allele is then the DOMINANT of
-- the two (higher rank); on a tie, or equal species, order is left
-- as-is. Other traits keep the simple active=parentA/inactive=parentB
-- assignment.
function M.crossRaw(traitList, parentA, parentB)
  local child = {}
  for _, trait in ipairs(traitList) do
    local a = pickRawAllele(parentA[trait])
    local b = pickRawAllele(parentB[trait])
    if trait == "species" and a and b and a.name and b.name then
      if M.speciesDominanceRank(b.name) > M.speciesDominanceRank(a.name) then
        a, b = b, a
      end
    end
    child[trait] = { active = a, inactive = b }
  end
  -- Pristine/ignoble is a property of the PRINCESS LINE, inherited from
  -- the mother (parentA). A pristine queen's offspring princess stays
  -- pristine; an ignoble one's stays ignoble.
  child._natural = parentA._natural
  return child
end

-- Apply a successful MUTATION to `child`: set its species purebred to
-- resultName and, when a default-genome function is supplied, replace
-- every tracked trait with the result species' DEFAULT allele (its
-- overrides laid over the base default). Real Forestry: a mutation makes
-- the offspring a HYBRID, not a purebred Result -- ONE haploid set
-- becomes the result species' template (the active side -- how good
-- alleles ENTER the pool), the OTHER keeps the Mendelian allele
-- inherited from a parent. So the offspring is Result/parent (e.g.
-- Common/Forest); a PURE Result is only reached later by breeding two
-- Result-carriers together (the scheduler's `fix` job).
--
-- defaultGenomeFn(traitList, speciesName) -> { [trait] = rawValue }, or
-- nil to only change the species locus (caller supplies this — e.g.
-- `function(traitList, sp) return AlleleValues.defaultGenome(templates[sp]) end`
-- in a real integration; a sim harness can pass a simpler function).
-- MUST receive speciesName (not just traitList): a mutation's result
-- species is only known at the moment it fires, so a template-resolving
-- callback needs it to look up THAT species' specific overrides, not
-- some species the caller already knew about ahead of time.
function M.applyMutation(child, resultName, defaultGenomeFn, traitList)
  local sp = { name = resultName, uid = "sim." .. resultName:lower() }
  child.species = { active = sp, inactive = child.species and child.species.inactive }
  if defaultGenomeFn then
    local dg = defaultGenomeFn(traitList, resultName) or {}
    for _, trait in ipairs(traitList or {}) do
      if trait ~= "species" and dg[trait] ~= nil then
        local prev = child[trait]
        child[trait] = { active = dg[trait], inactive = prev and prev.inactive }
      end
    end
  end
  return child
end

-- Builds a purebred genotype from a species' default genome (via
-- defaultGenomeFn, same shape as applyMutation's -- receives speciesName
-- too, for the same reason). nil defaultGenomeFn -> every trait defaults
-- to 0/false (caller must supply real defaults for a meaningful result).
function M.makeTemplateRaw(traitList, speciesName, defaultGenomeFn)
  local dg = (defaultGenomeFn and defaultGenomeFn(traitList, speciesName)) or {}
  local g = {}
  for _, trait in ipairs(traitList) do
    if trait == "species" then
      local sp = { name = speciesName, uid = "sim." .. speciesName:lower() }
      g[trait] = { active = sp, inactive = sp }
    else
      local v = dg[trait]
      if v == nil then v = 0 end
      g[trait] = { active = v, inactive = v }
    end
  end
  return g
end

-- Builds a PURE genotype (active==inactive on every trait) from a plain
-- { [trait] = rawValue } genome -- e.g. allele_values.defaultGenome(...)'s
-- output for a real species' actual starting stats. This is what a
-- freshly-caught/freshly-analyzed wild bee's genome IS: every trait
-- already has a real value (there's no such thing as a bee with a
-- "missing" trait), just not necessarily a GOOD one. Species is handled
-- the same way M.makeTemplateRaw/M.pureRawGenotype build it — a
-- {name=,uid=} table, active==inactive.
--
-- traitList: which traits to include (must match what the rest of the
-- pipeline is tracking — see trait_config.lua).
-- speciesName: this bee's species (plain string).
-- rawGenome: { [trait] = rawValue }, one value per non-species trait
--   (e.g. allele_values.defaultGenome(allele_values.SPECIES_TEMPLATES.Forest)).
function M.pureGenotypeFromRawGenome(traitList, speciesName, rawGenome)
  local sp = { name = speciesName, uid = "sim." .. speciesName:lower() }
  local g = {}
  for _, trait in ipairs(traitList) do
    if trait == "species" then
      g.species = { active = sp, inactive = sp }
    else
      local v = rawGenome[trait]
      g[trait] = { active = v, inactive = v }
    end
  end
  return g
end

-- Attempt a mutation on the ORDERED species pair (first, second). Tries
-- every recipe registered for that pair, in order, rolling each one's
-- (boosted) chance; a conditioned recipe only fires when its conditions
-- are met. Returns the result species name on the first success, else
-- nil. pairIndex is SYMMETRIC (both orders inserted -- see
-- M.buildMutationPairIndex), so callers don't pre-sort the pair.
function M.attemptMutation(pairIndex, first, second, boost, conditionsMet)
  local recipes = pairIndex[first .. "|" .. second]
  if not recipes then return nil end
  for _, r in ipairs(recipes) do
    local chance = math.min(100, (r.chance or 0) * (boost or 1))
    if conditionsMet(r.conditions) and math.random(100) <= chance then
      return r.result
    end
  end
  return nil
end

-- Builds a SYMMETRIC pair index ("<speciesX>|<speciesY>" -> { {result,
-- chance, conditions}, ... }, both orders inserted) from a
-- mutation_graph_core.build() result -- species-pair order does NOT
-- matter in Forestry for whether a mutation CAN fire (a Forest princess
-- + Meadows drone mutates exactly like Meadows princess + Forest drone);
-- the genome-level (A,D)/(C,B) cross-position structure is what M.mate
-- itself models.
function M.buildMutationPairIndex(graph)
  local index = {}
  local function addPair(p, d, result, chance, conditions)
    for _, key in ipairs({ p .. "|" .. d, d .. "|" .. p }) do
      index[key] = index[key] or {}
      table.insert(index[key], { result = result, chance = chance or 0, conditions = conditions or {} })
    end
  end
  for result, recipes in pairs(graph.byResult) do
    for _, r in ipairs(recipes) do
      addPair(r.princess, r.drone, result, r.chance, r.conditions)
    end
  end
  return index
end

-- Produce ONE offspring genome from a princess x drone mating, faithful
-- to Forestry's real mechanic: let A=princess.active, B=princess.inactive,
-- C=drone.active, D=drone.inactive (species names). There are TWO parent
-- slots resolved for the offspring; each INDEPENDENTLY rolls a mutation:
-- 50% it attempts the cross (A,D), 50% (C,B). On success that whole
-- parent slot becomes the PURE TEMPLATE bee of the result species;
-- otherwise it stays the original princess/drone genome. Then every
-- trait (incl. species) inherits one random allele from each resolved
-- parent, written to the child's active/inactive in random order.
-- Species active is then set to the dominant of the two.
--
-- defaultGenomeFn: same shape as applyMutation's -- passed through to
-- makeTemplateRaw when a mutation resolves a slot.
function M.mate(traitList, princessRaw, droneRaw, pairIndex, defaultGenomeFn, boost, conditionsMet)
  conditionsMet = conditionsMet or function() return true end
  boost = boost or 1
  local A = princessRaw.species.active.name
  local B = princessRaw.species.inactive.name
  local C = droneRaw.species.active.name
  local D = droneRaw.species.inactive.name

  local function resolveSlot(defaultRaw)
    local first, second
    if math.random() < 0.5 then first, second = A, D else first, second = C, B end
    local result = M.attemptMutation(pairIndex, first, second, boost, conditionsMet)
    if result then return M.makeTemplateRaw(traitList, result, defaultGenomeFn) end
    return defaultRaw
  end

  local P1 = resolveSlot(princessRaw)
  local P2 = resolveSlot(droneRaw)

  local child = {}
  for _, trait in ipairs(traitList) do
    local a = pickRawAllele(P1[trait])
    local b = pickRawAllele(P2[trait])
    if math.random() < 0.5 then a, b = b, a end -- random primary/secondary order
    if trait == "species" and a and b and a.name and b.name
        and M.speciesDominanceRank(b.name) > M.speciesDominanceRank(a.name) then
      a, b = b, a -- express the dominant species as active
    end
    child[trait] = { active = a, inactive = b }
  end
  child._natural = princessRaw._natural
  return child
end

return M

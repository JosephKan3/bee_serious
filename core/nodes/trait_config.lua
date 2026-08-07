--[[
  trait_config.lua — the shared "reduction layer" every breeding subsystem
  reads from, ported from legacy/bee_trait_config.lua nearly verbatim
  (already a pure, no-hardware config module). This is the single source
  of truth for "what traits exist on a bee, and what raw value counts as
  good for each" — closes a real interface gap: before this module
  existed, core/nodes/genetics_core.lua and sim/world/fake_world.lua each
  had to invent their own answer (a hardcoded `{"species"}` trait list, a
  placeholder `size` trait), which is exactly the kind of drift that let
  a species-only genotype flow into S2's full-genome scoring code and
  crash it. Every subsystem — the sim world backend today, a future
  Minecraft-backed world tomorrow — reads the SAME trait list/targets from
  here, so "swap the backend" genuinely means swapping only the I/O layer.

  species is NOT listed in M.targets — it's handled dynamically by
  M.normalizeGenotype's targetSpecies argument, since "good" for species
  depends on which target a given breeding project is working toward, not
  one fixed value.

  Raw value domains match the real Forestry source
  (forestry/core/genetics/alleles/EnumAllele.java) — verified directly
  against the actual GTNH-matched Forestry-4.10.17 mod source and
  cross-checked against the FTB wiki's Forest Bee / Meadows Bee pages
  (both agree exactly): fertility raw value IS the drone count (Forest
  HIGH=3, Meadows NORMAL=2), lifespan/flowering/speed are the documented
  EnumAllele tier scales, tolerance uses the "BOTH_N"/"UP_N"/"DOWN_N"/
  "NONE" enum-constant naming (display strips the underscore). See
  allele_values.lua for the full name<->raw conversion tables these
  targets are expressed against.
--]]

local M = {}

-- Which field to pull off a species table (active.species / inactive.species)
-- to use as its plain identifier — matches this codebase's own convention
-- elsewhere (genetics_core.lua's species tables use `.name`).
M.SPECIES_KEY_FIELD = "name"

local function speciesKey(rawSpeciesValue)
  if type(rawSpeciesValue) == "table" then
    return rawSpeciesValue[M.SPECIES_KEY_FIELD]
  end
  return rawSpeciesValue -- already a plain value (e.g. in a synthetic/test genotype)
end
M.speciesKey = speciesKey

-- Each entry describes what makes a RAW allele value "good" for that trait.
-- kind:
--   "equals"  -- good if value == target (numbers, strings, booleans)
--   "atLeast" -- good if value >= target (higher is better)
--   "atMost"  -- good if value <= target (lower is better)
--   "any"     -- irrelevant: every value counts as good (trait ignored)
M.targets = {
  temperatureTolerance = { kind = "equals",  target = "BOTH_5" },
  humidityTolerance     = { kind = "equals",  target = "BOTH_5" },
  nocturnal              = { kind = "equals",  target = true },
  tolerantFlyer          = { kind = "equals",  target = true },
  caveDwelling           = { kind = "equals",  target = true },
  lifespan               = { kind = "atMost",  target = 10 },   -- "Shortest"
  flowering              = { kind = "atLeast", target = 35 },   -- "Fastest"
  flowerProvider         = { kind = "any" },                    -- irrelevant per project scope
  fertility              = { kind = "atLeast", target = 4 },    -- "Maximum" (4 drones)
  speed                  = { kind = "any" },                    -- not currently tracked as a target
  effect                 = { kind = "any" },
  territory              = { kind = "any" },
}

-- Stable order for traitList construction (Lua's `pairs` gives no
-- guaranteed order). Matches the real observed Forestry chromosome set
-- (EnumBeeChromosome.java) exactly, minus "diurnal" (not a real
-- chromosome — see this module's header note, confirmed directly against
-- Forestry's EnumBeeChromosome.java source, which has no DIURNAL entry).
M.allTraits = {
  "fertility", "speed", "lifespan", "flowering", "flowerProvider",
  "temperatureTolerance", "humidityTolerance", "nocturnal",
  "tolerantFlyer", "caveDwelling", "effect", "territory",
}

-- Per-trait scoring multipliers. Any trait not listed here defaults to
-- weight 1. fertility gets a deliberate boost: it isn't just one more
-- trait to optimize, it's the litter size for every future cross — a
-- princess stuck at low fertility produces fewer candidate offspring
-- every generation, slowing convergence on every OTHER trait too.
M.weights = {
  fertility = 3,
}

-- Given a trait's target spec and a raw allele value (as it appears in
-- a genome's active[trait] / inactive[trait]), return true if that value
-- counts as "good".
function M.isGoodValue(traitName, rawValue)
  local spec = M.targets[traitName]
  if not spec or spec.kind == "any" then
    return true
  elseif spec.kind == "equals" then
    return rawValue == spec.target
  elseif spec.kind == "atLeast" then
    return rawValue >= spec.target
  elseif spec.kind == "atMost" then
    return rawValue <= spec.target
  else
    error("Unknown target kind '" .. tostring(spec.kind) .. "' for trait '" .. traitName .. "'")
  end
end

-- The subset of M.allTraits that currently has a real target set (kind ~=
-- "any") — i.e. the traits that actually matter to this project's
-- breeding goals right now. Feed this (plus "species") into
-- genetics_core.lua's functions as traitList.
function M.activeTraits()
  local list = {}
  for _, trait in ipairs(M.allTraits) do
    local spec = M.targets[trait]
    if spec and spec.kind ~= "any" then
      table.insert(list, trait)
    end
  end
  return list
end

-- Converts one analyzed bee's genome from raw Forestry values into a
-- good/bad genotype, using this config's targets. traitList should be
-- M.activeTraits() (or a filtered subset) plus "species" if tracking it.
--
-- rawActive / rawInactive: the raw value tables (genetics_core.lua's
-- genotype shape: { [trait] = rawValue }).
-- targetSpecies: the plain identifier this project is currently breeding
-- toward. Only used for the "species" locus; pass nil if not tracking it.
--
-- Returns a genotype table: { [trait] = { active = "good"|"bad",
-- inactive = "good"|"bad" }, ... }
function M.normalizeGenotype(traitList, rawActive, rawInactive, targetSpecies)
  local genotype = {}
  for _, trait in ipairs(traitList) do
    if trait == "species" then
      genotype.species = {
        active = (speciesKey(rawActive.species) == targetSpecies) and "good" or "bad",
        inactive = (speciesKey(rawInactive.species) == targetSpecies) and "good" or "bad",
      }
    else
      genotype[trait] = {
        active = M.isGoodValue(trait, rawActive[trait]) and "good" or "bad",
        inactive = M.isGoodValue(trait, rawInactive[trait]) and "good" or "bad",
      }
    end
  end
  return genotype
end

return M

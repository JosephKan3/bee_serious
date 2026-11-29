--[[
  allele_values.lua — the enum-name <-> raw-genome-value bridge, ported
  from legacy/bee_allele_values.lua nearly verbatim (already a pure,
  no-hardware module). trait_config.lua's targets compare RAW values
  (speed floats like 1.2, fertility ints like 4, lifespan ints like 10,
  tolerance strings like "BOTH_5") — this module converts between those
  and human-readable enum names, for building real starting genomes
  (Forest/Meadows/etc's actual base stats) without hand-writing raw
  numbers everywhere.

  Every numeric scale below is the EXACT EnumAllele value from the real
  Forestry source (forestry/core/genetics/alleles/EnumAllele.java),
  verified directly against the GTNH-matched Forestry-4.10.17 mod source
  tree AND cross-checked against the FTB wiki's Forest Bee / Meadows Bee
  pages (both agree exactly — e.g. Forest's real fertility=HIGH=3
  matches the wiki's "3 Drones", flowering=SLOWER=10 for both species
  matches "Slower" pollination on both pages). See trait_config.lua's
  header note on why this project maintains its OWN copy of these values
  instead of reading them from a live Forestry API call: this codebase
  has no such API to call (a pure sim + a future OC/ComputerCraft
  integration reading them off `component`), so the values must be
  hardcoded once, here, and kept honest against the real source —
  exactly what this port does.
--]]

local M = {}

-- Exact EnumAllele numeric scales (Forestry EnumAllele.java).
M.speed = {
  slowest = 0.3, slower = 0.6, slow = 0.8, normal = 1.0, norm = 1.0,
  fast = 1.2, faster = 1.4, fastest = 1.7,
  -- GregTech (GTBees.class): speedBlinding = 2.0, speedAccelerated = 4.0
  blinding = 2.0, accelerated = 4.0,
}
M.fertility = { low = 1, normal = 2, norm = 2, high = 3, maximum = 4 }
M.flowering = {
  slowest = 5, slower = 10, slow = 15, average = 20, fast = 25,
  faster = 30, fastest = 35, maximum = 99,
}
M.lifespan = {
  shortest = 10, shorter = 20, short = 30, shortened = 35, normal = 40,
  norm = 40, elongated = 45, long = 50, longer = 60, longest = 70,
}
-- Territory (area) scale -- EnumAllele.Territory, IVect x/y/z.
M.territory = {
  average = { 9, 6, 9 }, large = { 11, 8, 11 },
  larger = { 13, 12, 13 }, largest = { 15, 13, 15 },
}
-- Flower provider -- EnumAllele.Flowers, string type IDs (FlowerManager.java).
M.flowerProvider = {
  vanilla = "flowersVanilla", nether = "flowersNether", cacti = "flowersCacti",
  mushrooms = "flowersMushrooms", ["end"] = "flowersEnd", jungle = "flowersJungle",
  snow = "flowersSnow", wheat = "flowersWheat", gourd = "flowersGourd",
}

local NUMERIC = {
  speed = M.speed, fertility = M.fertility,
  flowering = M.flowering, lifespan = M.lifespan,
}
local BOOL = { nocturnal = true, tolerantFlyer = true, caveDwelling = true }

-- "both5" -> "BOTH_5", "up1" -> "UP_1", "none" -> "NONE". trait_config.lua
-- compares tolerance with the underscore form (the real Forestry enum
-- CONSTANT name -- EnumAllele.java's toString() strips the underscore
-- for display only, e.g. "BOTH1"; the constant itself keeps it).
local function toleranceRaw(v)
  if v == "none" then return "NONE" end
  local word, num = v:match("^(%a+)(%d+)$")
  if word then return word:upper() .. "_" .. num end
  return v:upper()
end

-- ---- reverse: raw genome value -> readable name (for display) -------------
local function invert(map)
  local inv = {}
  for name, val in pairs(map) do
    if name ~= "norm" then inv[val] = name end
  end
  return inv
end
local NAME = {
  speed = invert(M.speed), fertility = invert(M.fertility),
  flowering = invert(M.flowering), lifespan = invert(M.lifespan),
}

-- Turn a RAW genome value back into a short readable name for a trait --
-- so a UI can show lifespan 20 as "shorter", speed 0.3 as "slowest",
-- "BOTH_5" as "both5", "flowersVanilla" as "vanilla", instead of raw
-- values. Unknown values pass through as tostring().
function M.toName(trait, raw)
  if raw == nil then return "?" end
  local numeric = NAME[trait]
  if numeric then return numeric[raw] or tostring(raw) end
  if BOOL[trait] then return (raw == true or raw == "true") and "yes" or "no" end
  if trait == "temperatureTolerance" or trait == "humidityTolerance" then
    if type(raw) == "string" then return (raw:gsub("_", "")):lower() end
    return tostring(raw)
  end
  if trait == "flowerProvider" and type(raw) == "string" then
    local s = raw:gsub("^flowers", "")
    if s == "" then return raw end
    return s:sub(1, 1):lower() .. s:sub(2)
  end
  return tostring(raw)
end

-- Convert one normalized name ("slowest", "both5", "true") to its raw
-- genome value for `trait`. Unknown traits (effect/territory/species)
-- pass through unchanged -- they are "any" in trait_config.lua, so the
-- raw form doesn't matter to isGoodValue.
function M.toRaw(trait, v)
  if v == nil then return nil end
  local numeric = NUMERIC[trait]
  if numeric then return numeric[v] end
  if BOOL[trait] then return (v == "true" or v == true) end
  if trait == "temperatureTolerance" or trait == "humidityTolerance" then
    return toleranceRaw(v)
  end
  if trait == "flowerProvider" then return M.flowerProvider[v] end
  return v
end

-- Convert a whole template's { [trait] = normValue } to { [trait] = rawValue }.
function M.templateToRaw(traits)
  local out = {}
  for t, v in pairs(traits or {}) do out[t] = M.toRaw(t, v) end
  return out
end

-- Forestry base bee default template (RAW values) -- the genome a
-- freshly mutated species has for any chromosome its own species
-- template does NOT override. Verified directly against
-- BeeBranchDefinition.java's getDefaultTemplate() in the real Forestry
-- source: SPEED=SLOWEST(0.3), LIFESPAN=SHORTER(20), FERTILITY=NORMAL(2),
-- FLOWERING=SLOWEST(5), FLOWER_PROVIDER=VANILLA, both tolerances=NONE,
-- all three booleans=false, TERRITORY=AVERAGE({9,6,9}), EFFECT=none.
M.BASE_DEFAULT = {
  speed = M.speed.slowest, fertility = M.fertility.normal,
  lifespan = M.lifespan.shorter, flowering = M.flowering.slowest,
  temperatureTolerance = "NONE", humidityTolerance = "NONE",
  nocturnal = false, tolerantFlyer = false, caveDwelling = false,
  flowerProvider = M.flowerProvider.vanilla,
  territory = M.territory.average,
  effect = "forestry:none",
}

-- The full default genome (raw values) of a species: its template
-- overrides laid over BASE_DEFAULT. templateRaw is one species' known
-- override set (raw-valued; may be nil for a species with no overrides
-- -> pure base default).
function M.defaultGenome(templateRaw)
  local g = {}
  for k, v in pairs(M.BASE_DEFAULT) do g[k] = v end
  for k, v in pairs(templateRaw or {}) do g[k] = v end
  return g
end

-- Real, wiki+source-verified starting templates for the two vanilla base
-- leaf species this project actually starts from (Forest, Meadows) --
-- see this module's header note on how these were verified. Each is
-- ONLY the override set (fed through M.defaultGenome, so every other
-- trait is the real Forestry base default) -- never a full hand-written
-- genome, matching how Forestry's own BeeDefinition.java expresses them.
--
-- Forest Bee (BeeDefinition.java): overrides FLOWERING=SLOWER(10),
-- FERTILITY=HIGH(3) -- matches the wiki's "3 Drones"/"Slower" exactly.
-- Meadows Bee (BeeDefinition.java): overrides FLOWERING=SLOWER(10) only
-- -- fertility stays at the base default NORMAL(2), matches the wiki's
-- "2 Drones" exactly.
M.SPECIES_TEMPLATES = {
  Forest = { flowering = M.flowering.slower, fertility = M.fertility.high },
  Meadows = { flowering = M.flowering.slower },
}

return M

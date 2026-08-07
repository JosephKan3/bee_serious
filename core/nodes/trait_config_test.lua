--[[
  trait_config_test.lua — unit tests for core/nodes/trait_config.lua,
  ported from legacy behavior (no dedicated legacy test file existed for
  bee_trait_config.lua, so these are fresh, covering every public function
  against the real Forestry target values documented in that module).

  Run: lua core/nodes/trait_config_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Cfg = require("core.nodes.trait_config")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- speciesKey ----

check("speciesKey extracts .name from a species table", Cfg.speciesKey({ name = "Forest" }) == "Forest")
check("speciesKey passes through a plain string unchanged", Cfg.speciesKey("Forest") == "Forest")
check("speciesKey handles nil", Cfg.speciesKey(nil) == nil)

-- ---- isGoodValue: equals ----

check("isGoodValue equals: exact match is good", Cfg.isGoodValue("nocturnal", true) == true)
check("isGoodValue equals: mismatch is bad", Cfg.isGoodValue("nocturnal", false) == false)
check("isGoodValue equals: tolerance BOTH_5 target", Cfg.isGoodValue("temperatureTolerance", "BOTH_5") == true)
check("isGoodValue equals: tolerance NONE is bad", Cfg.isGoodValue("temperatureTolerance", "NONE") == false)

-- ---- isGoodValue: atLeast ----

check("isGoodValue atLeast: fertility exactly at target (4) is good", Cfg.isGoodValue("fertility", 4) == true)
check("isGoodValue atLeast: fertility above target is good", Cfg.isGoodValue("fertility", 5) == true)
check("isGoodValue atLeast: fertility below target is bad", Cfg.isGoodValue("fertility", 3) == false)
check("isGoodValue atLeast: Forest's real fertility (3, HIGH) does NOT meet the atLeast-4 target",
  Cfg.isGoodValue("fertility", 3) == false)

-- ---- isGoodValue: atMost ----

check("isGoodValue atMost: lifespan exactly at target (10) is good", Cfg.isGoodValue("lifespan", 10) == true)
check("isGoodValue atMost: lifespan below target is good", Cfg.isGoodValue("lifespan", 5) == true)
check("isGoodValue atMost: lifespan above target is bad", Cfg.isGoodValue("lifespan", 20) == false)
check("isGoodValue atMost: Forest's real lifespan (20, SHORTER) does NOT meet the atMost-10 target",
  Cfg.isGoodValue("lifespan", 20) == false)

-- ---- isGoodValue: any ----

check("isGoodValue any: every value is good (speed, currently untracked)", Cfg.isGoodValue("speed", 0.3) == true)
check("isGoodValue any: every value is good (effect)", Cfg.isGoodValue("effect", "forestry:none") == true)
check("isGoodValue any: unknown trait defaults to good", Cfg.isGoodValue("totallyUnknownTrait", 42) == true)

-- ---- activeTraits ----

do
  local active = Cfg.activeTraits()
  local set = {}
  for _, t in ipairs(active) do set[t] = true end
  check("activeTraits includes fertility (has a real atLeast target)", set.fertility == true)
  check("activeTraits includes lifespan (has a real atMost target)", set.lifespan == true)
  check("activeTraits includes nocturnal/tolerantFlyer/caveDwelling (equals targets)",
    set.nocturnal and set.tolerantFlyer and set.caveDwelling)
  check("activeTraits includes temperature/humidity tolerance", set.temperatureTolerance and set.humidityTolerance)
  check("activeTraits includes flowering", set.flowering == true)
  check("activeTraits EXCLUDES speed (kind=any)", set.speed == nil)
  check("activeTraits EXCLUDES effect/territory/flowerProvider (kind=any)",
    set.effect == nil and set.territory == nil and set.flowerProvider == nil)
end

-- ---- allTraits matches the real Forestry chromosome set ----

do
  local set = {}
  for _, t in ipairs(Cfg.allTraits) do set[t] = true end
  check("allTraits has exactly 12 entries (real Forestry chromosome count minus species)",
    #Cfg.allTraits == 12, "#allTraits=" .. #Cfg.allTraits)
  check("allTraits does NOT include diurnal (not a real Forestry chromosome)", set.diurnal == nil)
  check("allTraits does NOT include species (handled separately)", set.species == nil)
end

-- ---- normalizeGenotype ----

do
  local traitList = { "species", "fertility", "lifespan" }
  local rawActive = { species = { name = "Forest" }, fertility = 4, lifespan = 5 }
  local rawInactive = { species = { name = "Meadows" }, fertility = 1, lifespan = 20 }
  local g = Cfg.normalizeGenotype(traitList, rawActive, rawInactive, "Forest")

  check("normalizeGenotype: species active matches target -> good", g.species.active == "good")
  check("normalizeGenotype: species inactive does not match target -> bad", g.species.inactive == "bad")
  check("normalizeGenotype: fertility active meets atLeast-4 -> good", g.fertility.active == "good")
  check("normalizeGenotype: fertility inactive below target -> bad", g.fertility.inactive == "bad")
  check("normalizeGenotype: lifespan active meets atMost-10 -> good", g.lifespan.active == "good")
  check("normalizeGenotype: lifespan inactive above target -> bad", g.lifespan.inactive == "bad")
end

check("normalizeGenotype: nil targetSpecies means species is always bad (no target to match)", (function()
  local g = Cfg.normalizeGenotype({ "species" }, { species = { name = "Forest" } }, { species = { name = "Forest" } }, nil)
  return g.species.active == "bad" and g.species.inactive == "bad"
end)())

print()
if failures == 0 then
  print("All trait_config tests passed.")
else
  print(failures .. " trait_config test(s) FAILED.")
  os.exit(1)
end

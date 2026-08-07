--[[
  allele_values_test.lua — unit tests for core/nodes/allele_values.lua.
  Verifies the enum<->raw conversion tables and, critically, the real
  Forest/Meadows starting genomes against the exact wiki+source-verified
  values documented in that module's header.

  Run: lua core/nodes/allele_values_test.lua
--]]

package.path = "./?.lua;" .. package.path

local AV = require("core.nodes.allele_values")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- toRaw: numeric scales ----

check("toRaw speed slowest = 0.3", AV.toRaw("speed", "slowest") == 0.3)
check("toRaw speed fastest = 1.7", AV.toRaw("speed", "fastest") == 1.7)
check("toRaw fertility high = 3", AV.toRaw("fertility", "high") == 3)
check("toRaw fertility maximum = 4", AV.toRaw("fertility", "maximum") == 4)
check("toRaw lifespan shorter = 20", AV.toRaw("lifespan", "shorter") == 20)
check("toRaw lifespan shortest = 10", AV.toRaw("lifespan", "shortest") == 10)
check("toRaw flowering slower = 10", AV.toRaw("flowering", "slower") == 10)
check("toRaw flowering maximum = 99", AV.toRaw("flowering", "maximum") == 99)
check("toRaw 'norm' alias same as 'normal' for fertility", AV.toRaw("fertility", "norm") == AV.toRaw("fertility", "normal"))

-- ---- toRaw: booleans ----

check("toRaw nocturnal true", AV.toRaw("nocturnal", true) == true)
check("toRaw nocturnal 'true' string", AV.toRaw("nocturnal", "true") == true)
check("toRaw caveDwelling false-ish (unknown string) is false", AV.toRaw("caveDwelling", "false") == false)

-- ---- toRaw: tolerance ----

check("toRaw tolerance none -> NONE", AV.toRaw("temperatureTolerance", "none") == "NONE")
check("toRaw tolerance both5 -> BOTH_5", AV.toRaw("humidityTolerance", "both5") == "BOTH_5")
check("toRaw tolerance up1 -> UP_1", AV.toRaw("temperatureTolerance", "up1") == "UP_1")
check("toRaw tolerance down2 -> DOWN_2", AV.toRaw("temperatureTolerance", "down2") == "DOWN_2")

-- ---- toRaw: flowerProvider ----

check("toRaw flowerProvider vanilla -> flowersVanilla", AV.toRaw("flowerProvider", "vanilla") == "flowersVanilla")
check("toRaw flowerProvider wheat -> flowersWheat", AV.toRaw("flowerProvider", "wheat") == "flowersWheat")

-- ---- toRaw: pass-through for untracked traits ----

check("toRaw unknown trait passes value through unchanged", AV.toRaw("effect", "forestry:none") == "forestry:none")

-- ---- toRaw/toName round-trip ----

check("toName inverts toRaw for speed", AV.toName("speed", AV.toRaw("speed", "fastest")) == "fastest")
check("toName inverts toRaw for lifespan", AV.toName("lifespan", AV.toRaw("lifespan", "shortest")) == "shortest")
check("toName tolerance BOTH_5 -> both5", AV.toName("temperatureTolerance", "BOTH_5") == "both5")
check("toName flowerProvider flowersWheat -> wheat", AV.toName("flowerProvider", "flowersWheat") == "wheat")
check("toName boolean true -> yes", AV.toName("nocturnal", true) == "yes")
check("toName boolean false -> no", AV.toName("caveDwelling", false) == "no")
check("toName nil -> '?'", AV.toName("speed", nil) == "?")

-- ---- templateToRaw ----

do
  local raw = AV.templateToRaw({ speed = "fast", fertility = "high" })
  check("templateToRaw converts every entry", raw.speed == 1.2 and raw.fertility == 3)
end

-- ---- BASE_DEFAULT matches the real Forestry base template exactly ----

check("BASE_DEFAULT speed = SLOWEST (0.3)", AV.BASE_DEFAULT.speed == 0.3)
check("BASE_DEFAULT fertility = NORMAL (2)", AV.BASE_DEFAULT.fertility == 2)
check("BASE_DEFAULT lifespan = SHORTER (20)", AV.BASE_DEFAULT.lifespan == 20)
check("BASE_DEFAULT flowering = SLOWEST (5)", AV.BASE_DEFAULT.flowering == 5)
check("BASE_DEFAULT flowerProvider = flowersVanilla", AV.BASE_DEFAULT.flowerProvider == "flowersVanilla")
check("BASE_DEFAULT both tolerances = NONE",
  AV.BASE_DEFAULT.temperatureTolerance == "NONE" and AV.BASE_DEFAULT.humidityTolerance == "NONE")
check("BASE_DEFAULT all three booleans false",
  AV.BASE_DEFAULT.nocturnal == false and AV.BASE_DEFAULT.tolerantFlyer == false and AV.BASE_DEFAULT.caveDwelling == false)
check("BASE_DEFAULT territory = AVERAGE {9,6,9}",
  AV.BASE_DEFAULT.territory[1] == 9 and AV.BASE_DEFAULT.territory[2] == 6 and AV.BASE_DEFAULT.territory[3] == 9)

-- ---- defaultGenome ----

do
  local g = AV.defaultGenome(nil)
  check("defaultGenome with no template = pure base default", g.speed == 0.3 and g.fertility == 2)
end

do
  local g = AV.defaultGenome({ fertility = 4 })
  check("defaultGenome applies a template override", g.fertility == 4)
  check("defaultGenome leaves non-overridden traits at base default", g.speed == 0.3 and g.lifespan == 20)
end

-- ---- Real Forest/Meadows starting templates -- wiki+source-verified ----

do
  local forest = AV.defaultGenome(AV.SPECIES_TEMPLATES.Forest)
  check("Forest fertility = HIGH (3) -- matches wiki '3 Drones' exactly", forest.fertility == 3)
  check("Forest flowering = SLOWER (10) -- matches wiki 'Slower' pollination", forest.flowering == 10)
  check("Forest lifespan = base default SHORTER (20) -- matches wiki 'Shorter' (no override)", forest.lifespan == 20)
  check("Forest speed = base default SLOWEST (0.3) -- matches wiki 'Slowest' (no override)", forest.speed == 0.3)
  check("Forest both tolerances = NONE -- matches wiki '0 / 0'",
    forest.temperatureTolerance == "NONE" and forest.humidityTolerance == "NONE")
  check("Forest all booleans false -- matches wiki 'No / No* / No' (nocturnal/flyer/cave)",
    forest.nocturnal == false and forest.tolerantFlyer == false and forest.caveDwelling == false)
  check("Forest territory = {9,6,9} -- matches wiki '9 x 6 x 9'",
    forest.territory[1] == 9 and forest.territory[2] == 6 and forest.territory[3] == 9)
  check("Forest flowerProvider = vanilla -- matches wiki 'Flowers'", forest.flowerProvider == "flowersVanilla")
end

do
  local meadows = AV.defaultGenome(AV.SPECIES_TEMPLATES.Meadows)
  check("Meadows fertility = base default NORMAL (2) -- matches wiki '2 Drones' exactly (no override)",
    meadows.fertility == 2)
  check("Meadows flowering = SLOWER (10) -- matches wiki 'Slower' pollination", meadows.flowering == 10)
  check("Meadows lifespan = base default SHORTER (20) -- matches wiki 'Shorter'", meadows.lifespan == 20)
  check("Meadows speed = base default SLOWEST (0.3) -- matches wiki 'Slowest'", meadows.speed == 0.3)
  check("Meadows both tolerances = NONE -- matches wiki 'None / None'",
    meadows.temperatureTolerance == "NONE" and meadows.humidityTolerance == "NONE")
end

check("Forest and Meadows differ ONLY in fertility (3 vs 2) -- every other trait identical",
  (function()
    local forest = AV.defaultGenome(AV.SPECIES_TEMPLATES.Forest)
    local meadows = AV.defaultGenome(AV.SPECIES_TEMPLATES.Meadows)
    return forest.fertility ~= meadows.fertility
      and forest.flowering == meadows.flowering
      and forest.speed == meadows.speed
      and forest.lifespan == meadows.lifespan
  end)())

print()
if failures == 0 then
  print("All allele_values tests passed.")
else
  print(failures .. " allele_values test(s) FAILED.")
  os.exit(1)
end

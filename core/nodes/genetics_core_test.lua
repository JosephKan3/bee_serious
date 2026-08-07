--[[
  genetics_core_test.lua — ported from legacy/bee_keeper_sim_genetics_test.lua
  (parity check against the shipped v0.7.5 genetics simulation), plus a
  new buildMutationPairIndex test since that helper is new (factored out
  of legacy's inline M.newWorld pair-index-building loop for reuse here).

  Run: lua core/nodes/genetics_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Sim = require("core.nodes.genetics_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function pureParent(name)
  local sp = { name = name, uid = "sim." .. name:lower() }
  return { species = { active = sp, inactive = sp } }
end

-- ============================================================
-- Dominance rank is deterministic
-- ============================================================

do
  check("speciesDominanceRank is deterministic",
    Sim.speciesDominanceRank("Forest") == Sim.speciesDominanceRank("Forest"))
  check("distinct species get (generally) distinct ranks",
    Sim.speciesDominanceRank("Forest") ~= Sim.speciesDominanceRank("Wintry"))
end

-- ============================================================
-- Purebred x purebred (same species) stays purebred
-- ============================================================

do
  math.randomseed(12345)
  local allPure = true
  for _ = 1, 50 do
    local c = Sim.crossRaw({ "species" }, pureParent("Forest"), pureParent("Forest"))
    if not (c.species.active.name == "Forest" and c.species.inactive.name == "Forest") then
      allPure = false
    end
  end
  check("pure Forest x pure Forest -> pure Forest, every time", allPure)
end

-- ============================================================
-- Hybrid expresses the DOMINANT species as active, recessive as inactive
-- ============================================================

do
  local dom = (Sim.speciesDominanceRank("Wintry") > Sim.speciesDominanceRank("Forest"))
    and "Wintry" or "Forest"
  local rec = (dom == "Wintry") and "Forest" or "Wintry"

  math.randomseed(999)
  local ok = true
  for _ = 1, 50 do
    -- Try both parent orderings -- dominance, not parent role, decides active.
    local c1 = Sim.crossRaw({ "species" }, pureParent("Forest"), pureParent("Wintry"))
    local c2 = Sim.crossRaw({ "species" }, pureParent("Wintry"), pureParent("Forest"))
    for _, c in ipairs({ c1, c2 }) do
      local names = { [c.species.active.name] = true, [c.species.inactive.name] = true }
      if not (names.Forest and names.Wintry) then ok = false end
      if c.species.active.name ~= dom or c.species.inactive.name ~= rec then ok = false end
    end
  end
  check("hybrid Forest/Wintry always expresses the dominant species as active", ok,
    "dominant expected = " .. dom)
end

-- ============================================================
-- pureGenotypeFromRawGenome: real starting bees (Forest/Meadows), no
-- fabricated data -- every value sourced from allele_values.lua's
-- wiki+source-verified real Forestry stats.
-- ============================================================

do
  local AlleleValues = require("core.nodes.allele_values")
  local TraitConfig = require("core.nodes.trait_config")
  local traitList = { "species" }
  for _, t in ipairs(TraitConfig.allTraits) do traitList[#traitList + 1] = t end

  local forestRaw = AlleleValues.defaultGenome(AlleleValues.SPECIES_TEMPLATES.Forest)
  local g = Sim.pureGenotypeFromRawGenome(traitList, "Forest", forestRaw)

  check("pureGenotypeFromRawGenome: species is pure Forest (active==inactive)",
    g.species.active.name == "Forest" and g.species.inactive.name == "Forest")
  check("pureGenotypeFromRawGenome: fertility is pure and matches Forest's REAL value (3, HIGH)",
    g.fertility.active == 3 and g.fertility.inactive == 3)
  check("pureGenotypeFromRawGenome: lifespan is pure and matches Forest's REAL base default (20, SHORTER)",
    g.lifespan.active == 20 and g.lifespan.inactive == 20)
  check("pureGenotypeFromRawGenome: EVERY tracked trait has a real value, none nil (no missing-trait crash risk)",
    (function()
      for _, t in ipairs(traitList) do
        if g[t] == nil or g[t].active == nil or g[t].inactive == nil then return false end
      end
      return true
    end)())
end

do
  -- This is EXACTLY the shape s2_combine_core.lua's stage()/traitGood()
  -- read -- confirms a real starting bee's genotype can be scored by S2
  -- without crashing (the actual bug this whole change was chasing).
  local AlleleValues = require("core.nodes.allele_values")
  local Combine = require("core.nodes.s2_combine_core")
  local traitList = { "species", "fertility", "lifespan" }
  local forestRaw = AlleleValues.defaultGenome(AlleleValues.SPECIES_TEMPLATES.Forest)
  local g = Sim.pureGenotypeFromRawGenome(traitList, "Forest", forestRaw)

  local opts = {
    target = "Forest", traitOrder = { "fertility", "lifespan" },
    isGood = function(_, v) return v == 3 end, -- toy: only fertility=3 counts as good here
    speciesKey = function(v) return v end,
  }
  local ok, stage = pcall(Combine.stage, { g }, opts)
  check("a real starting genotype (Forest) never crashes S2's scoring code", ok, tostring(stage))
end

-- ============================================================
-- makeTemplateRaw produces purebred species (both alleles equal)
-- ============================================================

do
  local traits = { "species", "fertility" }
  local g = Sim.makeTemplateRaw(traits, "Common", function() return { fertility = 4 } end)
  check("makeTemplateRaw seeds a purebred species (active==inactive)",
    g.species.active.name == "Common" and g.species.inactive.name == "Common")
  check("makeTemplateRaw applies the default-genome function's values",
    g.fertility.active == 4 and g.fertility.inactive == 4)
end

do
  local traits = { "species", "fertility" }
  local g = Sim.makeTemplateRaw(traits, "Common", nil)
  check("makeTemplateRaw with no default-genome fn falls back to 0", g.fertility.active == 0)
end

do
  -- defaultGenomeFn MUST receive the species name (not just traitList):
  -- a mutation's result species is only known when it fires, so a
  -- template-resolving callback needs it to look up THAT species'
  -- specific overrides -- e.g. a real per-species template map.
  local templates = { Forest = { fertility = 3 }, Meadows = { fertility = 2 } }
  local defaultGenomeFn = function(_traitList, speciesName) return templates[speciesName] end
  local forestG = Sim.makeTemplateRaw({ "species", "fertility" }, "Forest", defaultGenomeFn)
  local meadowsG = Sim.makeTemplateRaw({ "species", "fertility" }, "Meadows", defaultGenomeFn)
  check("makeTemplateRaw passes speciesName to defaultGenomeFn, resolving Forest's own template",
    forestG.fertility.active == 3)
  check("makeTemplateRaw passes speciesName to defaultGenomeFn, resolving Meadows' own DIFFERENT template",
    meadowsG.fertility.active == 2)
end

-- ============================================================
-- applyMutation: a mutation yields a HYBRID (real Forestry)
-- ============================================================

do
  local traitList = { "species", "fertility", "lifespan", "nocturnal" }
  local child = {
    species = { active = { name = "Forest" }, inactive = { name = "Meadows" } },
    fertility = { active = 2, inactive = 1 },
    lifespan = { active = 40, inactive = 60 },
    nocturnal = { active = false, inactive = false },
  }
  local defaultGenomeFn = function() return { fertility = 4, nocturnal = true, lifespan = 20 } end
  Sim.applyMutation(child, "Ended", defaultGenomeFn, traitList)

  check("applyMutation makes a HYBRID: Result active, inherited parent allele inactive",
    child.species.active.name == "Ended" and child.species.inactive.name == "Meadows",
    "got " .. tostring(child.species.active.name) .. "/" .. tostring(child.species.inactive.name))
  check("applyMutation puts the default genome's good fertility on the ACTIVE side, keeps inherited inactive",
    child.fertility.active == 4 and child.fertility.inactive == 1,
    "got " .. tostring(child.fertility.active) .. "/" .. tostring(child.fertility.inactive))
  check("applyMutation puts the default genome's good nocturnal active, keeps inherited inactive",
    child.nocturnal.active == true and child.nocturnal.inactive == false)
  check("non-override trait: active from default genome fn (lifespan 20), inactive inherited (60)",
    child.lifespan.active == 20 and child.lifespan.inactive == 60,
    "got " .. tostring(child.lifespan.active) .. "/" .. tostring(child.lifespan.inactive))
end

do
  -- Without a default-genome fn, applyMutation only changes the species
  -- locus (active side), leaving the child a hybrid with the inherited
  -- inactive allele intact.
  local child = { species = { active = { name = "A" }, inactive = { name = "B" } },
                  fertility = { active = 1, inactive = 1 } }
  Sim.applyMutation(child, "Common", nil, { "species", "fertility" })
  check("applyMutation without a default-genome fn: Result active, inherited species inactive, traits untouched",
    child.species.active.name == "Common" and child.species.inactive.name == "B"
      and child.fertility.active == 1)
end

do
  -- applyMutation also passes the RESULT species name to defaultGenomeFn
  -- (not the caller's own species, which it may not even know yet).
  local templates = { NewSpecies = { fertility = 4 } }
  local seenSpecies = nil
  local defaultGenomeFn = function(_traitList, speciesName)
    seenSpecies = speciesName
    return templates[speciesName]
  end
  local child = { species = { active = { name = "A" }, inactive = { name = "B" } },
                  fertility = { active = 1, inactive = 1 } }
  Sim.applyMutation(child, "NewSpecies", defaultGenomeFn, { "species", "fertility" })
  check("applyMutation passes the RESULT species name to defaultGenomeFn", seenSpecies == "NewSpecies")
  check("applyMutation applies the resolved template for that exact species", child.fertility.active == 4)
end

-- ============================================================
-- buildMutationPairIndex: symmetric index from a real mutation_graph_core graph
-- ============================================================

do
  local MG = require("core.nodes.mutation_graph_core")
  local graph = MG.build({
    { allele1 = "Forest", allele2 = "Meadows", chance = 25, result = "Common", specialConditions = {} },
  })
  local idx = Sim.buildMutationPairIndex(graph)
  check("buildMutationPairIndex indexes the princess-first order", idx["Forest|Meadows"] ~= nil)
  check("buildMutationPairIndex ALSO indexes the reverse order (symmetric)", idx["Meadows|Forest"] ~= nil)
  check("buildMutationPairIndex preserves chance/result", idx["Forest|Meadows"][1].result == "Common"
    and idx["Forest|Meadows"][1].chance == 25)
end

-- ============================================================
-- M.mate: the faithful Forestry mating
-- ============================================================

local function symIndex(a, b, result, chance)
  local idx = {}
  for _, key in ipairs({ a .. "|" .. b, b .. "|" .. a }) do
    idx[key] = { { result = result, chance = chance, conditions = {} } }
  end
  return idx
end

do
  -- Forest x Meadows -> Common at 100% (guaranteed), tried BOTH parent orders.
  local idx = symIndex("Forest", "Meadows", "Common", 100)
  math.randomseed(2024)
  local forestFirst, meadowsFirst = 0, 0
  for _ = 1, 200 do
    local c1 = Sim.mate({ "species" }, pureParent("Forest"), pureParent("Meadows"), idx, nil, 1)
    local c2 = Sim.mate({ "species" }, pureParent("Meadows"), pureParent("Forest"), idx, nil, 1)
    if c1.species.active.name == "Common" or c1.species.inactive.name == "Common" then forestFirst = forestFirst + 1 end
    if c2.species.active.name == "Common" or c2.species.inactive.name == "Common" then meadowsFirst = meadowsFirst + 1 end
  end
  check("mate: Forest princess x Meadows drone yields Common carriers", forestFirst > 0, "got " .. forestFirst)
  check("mate: Meadows princess x Forest drone ALSO yields Common (symmetric)", meadowsFirst > 0, "got " .. meadowsFirst)
end

do
  -- Pure x pure of the SAME species: no recipe for (X,X), so always pure X.
  local idx = symIndex("Forest", "Meadows", "Common", 100)
  math.randomseed(77)
  local allPure = true
  for _ = 1, 100 do
    local c = Sim.mate({ "species" }, pureParent("Common"), pureParent("Common"), idx, nil, 1)
    if not (c.species.active.name == "Common" and c.species.inactive.name == "Common") then allPure = false end
  end
  check("mate: pure Common x pure Common stays pure Common", allPure)
end

do
  -- Zero-chance recipe never fires -> offspring is a plain Mendelian
  -- hybrid, never the result species.
  local idx = symIndex("Forest", "Meadows", "Common", 0)
  math.randomseed(5)
  local sawCommon = false
  for _ = 1, 100 do
    local c = Sim.mate({ "species" }, pureParent("Forest"), pureParent("Meadows"), idx, nil, 1)
    if c.species.active.name == "Common" or c.species.inactive.name == "Common" then sawCommon = true end
  end
  check("mate: 0%-chance recipe never produces the result species", not sawCommon)
end

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
  os.exit(1)
end

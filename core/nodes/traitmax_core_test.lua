--[[
  traitmax_core_test.lua — ported 1:1 from legacy/bee_traitmax_mutation_test.lua
  (donor selection) and legacy/bee_traitmax_test.lua (phase/nextDonor/remaining),
  minus the latter's bee_templates.dat-file-loading "real data" case, which
  depends on the Java-enum reconciliation layer this module deliberately
  doesn't port (see traitmax_core.lua's header scope note) — the real
  mutation-graph parity is already covered by mutation_graph_core_test.lua's
  own real-data section.

  Run: lua core/nodes/traitmax_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local MG = require("core.nodes.mutation_graph_core")
local TM = require("core.nodes.traitmax_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end
local function has(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end
local function set(...) local s = {}; for _, v in ipairs({ ... }) do s[v] = true end; return s end

-- ============================================================
-- donorsForTrait / selectDonors (ported from bee_traitmax_mutation_test.lua)
-- ============================================================

-- Targets: fertility >= 4, speed >= 3, lifespan <= 2 (lower is better here).
local function isGoodDonor(trait, value)
  if trait == "fertility" then return value >= 4 end
  if trait == "speed" then return value >= 3 end
  if trait == "lifespan" then return value <= 2 end
  return true
end
local TRAITS = { "fertility", "speed", "lifespan" }

-- Templates: no single species is good at everything.
local templates = {
  Common     = { fertility = 4, speed = 1, lifespan = 5 },  -- fertility only
  Cultivated = { fertility = 2, speed = 3, lifespan = 5 },  -- speed only
  Wintry     = { fertility = 1, speed = 1, lifespan = 1 },  -- lifespan only
  Meadows    = { fertility = 4, speed = 3, lifespan = 5 },  -- fertility + speed
  Barren     = { fertility = 1, speed = 1, lifespan = 9 },  -- nothing good
}

do
  local d = TM.donorsForTrait(templates, "fertility", isGoodDonor)
  check("donorsForTrait fertility = species with fertility>=4", d.Common and d.Meadows and not d.Cultivated)
  local s = TM.donorsForTrait(templates, "speed", isGoodDonor)
  check("donorsForTrait speed = species with speed>=3", s.Cultivated and s.Meadows and not s.Common)
  local l = TM.donorsForTrait(templates, "lifespan", isGoodDonor)
  check("donorsForTrait lifespan = species with lifespan<=2 (only Wintry)", l.Wintry and not l.Common)
end

do
  local r = TM.selectDonors(templates, TRAITS, isGoodDonor, {})
  -- Meadows covers fertility+speed, Wintry covers lifespan -> 2 donors, all traits covered.
  check("selectDonors covers every trait", r.perTrait.fertility and r.perTrait.speed and r.perTrait.lifespan)
  check("selectDonors picks the MINIMAL set (Meadows + Wintry)",
    #r.donors == 2 and has(r.donors, "Meadows") and has(r.donors, "Wintry"),
    table.concat(r.donors, ","))
  check("selectDonors: Meadows covers fertility AND speed", r.perTrait.fertility == "Meadows" and r.perTrait.speed == "Meadows")
  check("selectDonors: Wintry covers lifespan", r.perTrait.lifespan == "Wintry")
  check("selectDonors: no uncoverable traits here", #r.uncoverable == 0)
end

do
  local r = TM.selectDonors(templates, TRAITS, isGoodDonor, { Wintry = true })
  check("needed excludes owned donors (Wintry owned -> only Meadows needed)",
    #r.needed == 1 and r.needed[1] == "Meadows", table.concat(r.needed, ","))
end

do
  -- Owning a species with unique coverage makes it preferred over acquiring a new
  -- one: own Common (fertility) + Cultivated (speed) -> those are free, so the
  -- greedy prefers them and only needs Wintry for lifespan.
  local r = TM.selectDonors(templates, TRAITS, isGoodDonor, { Common = true, Cultivated = true })
  check("prefers owned donors, only needs the uncovered one (Wintry)",
    #r.needed == 1 and r.needed[1] == "Wintry", table.concat(r.needed, ","))
end

do
  local traits = { "fertility", "speed", "lifespan", "flowering" } -- flowering absent from all templates
  local r = TM.selectDonors(templates, traits, isGoodDonor, {})
  check("uncoverable lists a trait no species supplies (flowering)",
    #r.uncoverable == 1 and r.uncoverable[1] == "flowering", table.concat(r.uncoverable, ","))
  check("uncoverable trait has no perTrait entry", r.perTrait.flowering == nil)
end

do
  local r1 = TM.selectDonors(templates, TRAITS, isGoodDonor, {})
  local r2 = TM.selectDonors(templates, TRAITS, isGoodDonor, {})
  check("selectDonors is deterministic",
    table.concat(r1.donors, ",") == table.concat(r2.donors, ","))
end

-- ============================================================
-- plan / phase / nextDonor / remaining (ported from bee_traitmax_test.lua)
-- ============================================================

-- Synthetic tree: Forest x Wintry -> Fast; Forest x Meadows -> Fertile;
--                 Fast x Fertile -> Deep.  Leaves: Forest, Wintry, Meadows.
local graph = MG.build({
  { allele1 = "Forest", allele2 = "Wintry", result = "Fast", chance = 15 },
  { allele1 = "Forest", allele2 = "Meadows", result = "Fertile", chance = 15 },
  { allele1 = "Fast", allele2 = "Fertile", result = "Deep", chance = 10 },
})
local LEAVES = set("Forest", "Wintry", "Meadows")

-- Templates: Fast is a speed donor, Fertile a fertility donor, Deep neither.
-- Already live-name-keyed (see traitmax_core.lua's scope note -- this module
-- doesn't reconcile Java-enum-keyed data itself).
local planTemplates = {
  Fast = { speed = 1.8 },
  Fertile = { fertility = 4.5 },
  Deep = {},
  Forest = {},
}
-- Simple isGood: speed>=1.7 (fastest), fertility>=4 (maximum).
local function isGoodPlan(trait, v)
  if trait == "speed" then return type(v) == "number" and v >= 1.7 end
  if trait == "fertility" then return type(v) == "number" and v >= 4 end
  return false
end
local traitList = { "speed", "fertility" }

do
  local p = TM.plan(graph, LEAVES, planTemplates, traitList, isGoodPlan)
  check("plan selects Fast (speed donor)", p.donorSet.Fast, table.concat(p.donors, ","))
  check("plan selects Fertile (fertility donor)", p.donorSet.Fertile)
  check("plan does NOT select Deep (covers nothing)", not p.donorSet.Deep)
  check("perTrait maps speed->Fast", p.perTrait.speed == "Fast")
  check("perTrait maps fertility->Fertile", p.perTrait.fertility == "Fertile")
  check("no uncoverable traits (both have reachable donors)", #p.uncoverable == 0)
end

do
  local p = TM.plan(graph, LEAVES, planTemplates, { "speed", "fertility", "lifespan" }, isGoodPlan)
  check("lifespan is uncoverable (no donor)", p.uncoverable[1] == "lifespan")
end

do
  local p = TM.plan(graph, LEAVES, planTemplates, traitList, isGoodPlan)
  check("phase = acquire when nothing banked", TM.phase(p.donorSet, {}) == "acquire")
  check("phase = acquire when only one donor banked",
    TM.phase(p.donorSet, set("Fast")) == "acquire")
  check("phase = combine when all donors banked",
    TM.phase(p.donorSet, set("Fast", "Fertile")) == "combine")
end

do
  local p = TM.plan(graph, LEAVES, planTemplates, traitList, isGoodPlan)
  local n = TM.nextDonor(graph, LEAVES, {}, p.donorSet)
  check("nextDonor returns a donor to bank first", n == "Fast" or n == "Fertile", tostring(n))
  check("remaining = 2 donors when none banked", TM.remaining(p.donorSet, {}) == 2)
  check("remaining = 0 when both banked", TM.remaining(p.donorSet, set("Fast", "Fertile")) == 0)
  check("nextDonor = nil when all banked",
    TM.nextDonor(graph, LEAVES, set("Fast", "Fertile"), p.donorSet) == nil)
end

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
  os.exit(1)
end

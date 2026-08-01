--[[
  s2_combine_core_test.lua — unit tests for core/nodes/s2_combine_core.lua.
  Uses a tiny synthetic genotype shape (no real Forestry genetics) so this
  stays a pure logic test, independent of legacy/bee_keeper_sim.lua.

  Run: lua core/nodes/s2_combine_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Combine = require("core.nodes.s2_combine_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- Two traits: "size" and "speed". Target species "X". isGood: value == "good".
local opts = {
  target = "X",
  traitOrder = { "size", "speed" },
  isGood = function(trait, val) return val == "good" end,
  speciesKey = function(v) return v end,
}

local function bee(spA, spB, sizeA, sizeB, speedA, speedB)
  return {
    species = { active = spA, inactive = spB },
    size = { active = sizeA, inactive = sizeB },
    speed = { active = speedA, inactive = speedB },
  }
end

-- ---- correctAlleles ----

do
  local g = bee("X", "X", "bad", "bad", "bad", "bad") -- X-pure, no traits fixed
  check("X-pure, no traits good: correctAlleles(n=0) == 2", Combine.correctAlleles(g, 0, opts) == 2)
  check("X-pure, no traits good: correctAlleles(n=1, size bad) == 2", Combine.correctAlleles(g, 1, opts) == 2)
end

do
  local g = bee("X", "X", "good", "good", "bad", "bad")
  check("X-pure + size homozygous-good: correctAlleles(n=1) == 4", Combine.correctAlleles(g, 1, opts) == 4)
end

do
  local g = bee("Y", "X", "good", "bad", "bad", "bad") -- carrier (1 X allele)
  check("carrier (1/2 species) + 1 good size allele: correctAlleles(n=1) == 2",
    Combine.correctAlleles(g, 1, opts) == 2)
end

-- ---- speciesHom / traitHom ----

check("speciesHom true for X/X", Combine.speciesHom(bee("X", "X", "bad", "bad", "bad", "bad"), opts) == true)
check("speciesHom false for X/Y", Combine.speciesHom(bee("X", "Y", "bad", "bad", "bad", "bad"), opts) == false)
check("traitHom true when both alleles good", Combine.traitHom(bee("X", "X", "good", "good", "bad", "bad"), "size", opts) == true)
check("traitHom false when only one allele good", Combine.traitHom(bee("X", "X", "good", "bad", "bad", "bad"), "size", opts) == false)

-- ---- meetsStage ----

do
  local perfect = bee("X", "X", "good", "good", "good", "good")
  check("meetsStage(n=2) true for a fully perfect bee", Combine.meetsStage(perfect, 2, opts) == true)
end

do
  local partial = bee("X", "X", "good", "good", "bad", "bad") -- size fixed, speed not
  check("meetsStage(n=1) true (only size required)", Combine.meetsStage(partial, 1, opts) == true)
  check("meetsStage(n=2) false (speed not fixed)", Combine.meetsStage(partial, 2, opts) == false)
end

-- ---- stage ----

do
  local xbad = bee("X", "X", "bad", "bad", "bad", "bad")
  check("stage of pure X, no traits fixed == 0", Combine.stage({ xbad }, opts) == 0)
end

do
  local sizeFixed = bee("X", "X", "good", "good", "bad", "bad")
  check("stage of pure X, size fixed == 1", Combine.stage({ sizeFixed }, opts) == 1)
end

do
  local perfect = bee("X", "X", "good", "good", "good", "good")
  check("stage of a fully perfect bee == #traitOrder (2)", Combine.stage({ perfect }, opts) == 2)
end

check("stage over an empty pool is 0", Combine.stage({}, opts) == 0)

check("stage takes the BEST bee in the pool, not the first", (function()
  local weak = bee("X", "X", "bad", "bad", "bad", "bad")
  local strong = bee("X", "X", "good", "good", "bad", "bad")
  return Combine.stage({ weak, strong }, opts) == 1
end)())

-- ---- isDone ----

check("isDone false for an unfinished pool",
  Combine.isDone({ bee("X", "X", "good", "good", "bad", "bad") }, opts) == false)
check("isDone true when a perfect bee is present",
  Combine.isDone({ bee("X", "X", "good", "good", "good", "good") }, opts) == true)

-- ---- workingTrait (q1's actual output) ----

do
  local xbad = bee("X", "X", "bad", "bad", "bad", "bad")
  local trait, working, stage = Combine.workingTrait({ xbad }, opts)
  check("workingTrait at stage 0 targets the FIRST trait (size)", trait == "size")
  check("workingTrait reports working index 1", working == 1)
  check("workingTrait reports stage 0", stage == 0)
end

do
  local sizeFixed = bee("X", "X", "good", "good", "bad", "bad")
  local trait, working = Combine.workingTrait({ sizeFixed }, opts)
  check("workingTrait after size fixed targets speed (leftmost unfixed)", trait == "speed")
  check("workingTrait reports working index 2", working == 2)
end

check("workingTrait returns nil when already done", (function()
  local perfect = bee("X", "X", "good", "good", "good", "good")
  local trait = Combine.workingTrait({ perfect }, opts)
  return trait == nil
end)())

print()
if failures == 0 then
  print("All s2_combine_core tests passed.")
else
  print(failures .. " s2_combine_core test(s) FAILED.")
  os.exit(1)
end

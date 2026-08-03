--[[
  s2_gather_core_test.lua — unit tests for core/nodes/s2_gather_core.lua.

  Run: lua core/nodes/s2_gather_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Gather = require("core.nodes.s2_gather_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function isPrincessFn(stack) return stack.name == "forestry:bee_princess" end

local function genotype(spA, spB, sizeA, sizeB)
  return {
    species = { active = spA, inactive = spB },
    size = { active = sizeA, inactive = sizeB },
  }
end

-- ---- basics ----

do
  local cargo = {
    [1] = { name = "forestry:bee_princess", analyzed = true, _genotype = genotype("Forest", "Forest", "bad", "bad") },
    [2] = { name = "forestry:bee_drone", analyzed = true, _genotype = genotype("Forest", "Meadows", "good", "bad") },
  }
  local pool = Gather.gatherFromCargo(cargo, 10, isPrincessFn)
  check("gathers every genotype-carrying analyzed cargo slot", #pool == 2, "#pool=" .. #pool)
  check("tags the princess slot _princess=true", pool[1]._princess == true)
  check("tags the drone slot _princess=false", pool[2]._princess == false)
  check("tags each entry with its cargo slot", pool[1]._slot == 1 and pool[2]._slot == 2)
  check("preserves the genotype's species alleles", pool[1].species.active == "Forest" and pool[1].species.inactive == "Forest")
  check("preserves the genotype's other traits", pool[2].size.active == "good" and pool[2].size.inactive == "bad")
end

-- ---- exclusions: no genotype, unanalyzed, or empty slot are all invisible ----

do
  local cargo = {
    [1] = { name = "forestry:bee_princess", analyzed = true }, -- no _genotype at all
    [2] = { name = "forestry:bee_drone", analyzed = false, _genotype = genotype("Forest", "Forest", "bad", "bad") },
    [3] = nil, -- empty slot
    [4] = { name = "forestry:honey_drop" }, -- non-bee item, no genotype
  }
  local pool = Gather.gatherFromCargo(cargo, 10, isPrincessFn)
  check("a stack with no _genotype is invisible to gathering", #pool == 0, "#pool=" .. #pool)
end

do
  -- analyzed == nil (never explicitly set false) still counts as analyzed
  -- -- matches every other world method's `stack.analyzed ~= false` convention.
  local cargo = {
    [1] = { name = "forestry:bee_princess", _genotype = genotype("Forest", "Forest", "bad", "bad") },
  }
  local pool = Gather.gatherFromCargo(cargo, 10, isPrincessFn)
  check("analyzed==nil (unset) is treated as analyzed, not excluded", #pool == 1)
end

-- ---- gathered genotype is a fresh copy, not aliasing the original ----

do
  local original = genotype("Forest", "Forest", "bad", "bad")
  local cargo = { [1] = { name = "forestry:bee_princess", analyzed = true, _genotype = original } }
  local pool = Gather.gatherFromCargo(cargo, 10, isPrincessFn)
  pool[1].species = "mutated in the pool copy"
  check("gathered pool entry does not alias/mutate the original stack's _genotype",
    original.species.active == "Forest")
end

-- ---- empty cargo / zero size ----

check("empty cargo returns an empty pool, not nil", (function()
  local pool = Gather.gatherFromCargo({}, 10, isPrincessFn)
  return pool ~= nil and #pool == 0
end)())

check("cargoSize 0 returns an empty pool without erroring", (function()
  local ok, pool = pcall(Gather.gatherFromCargo, {}, 0, isPrincessFn)
  return ok and #pool == 0
end)())

print()
if failures == 0 then
  print("All s2_gather_core tests passed.")
else
  print(failures .. " s2_gather_core test(s) FAILED.")
  os.exit(1)
end

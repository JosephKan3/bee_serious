--[[
  s2_pair_select_test.lua — unit tests for core/nodes/s2_pair_select.lua.

  Run: lua core/nodes/s2_pair_select_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Select = require("core.nodes.s2_pair_select")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local opts = {
  target = "X",
  traitOrder = { "size", "speed" },
  isGood = function(trait, val) return val == "good" end,
  speciesKey = function(v) return v end,
}

local function bee(isPrincess, spA, spB, sizeA, sizeB, speedA, speedB, tag)
  return {
    _princess = isPrincess,
    _tag = tag,
    species = { active = spA, inactive = spB },
    size = { active = sizeA, inactive = sizeB },
    speed = { active = speedA, inactive = speedB },
  }
end

-- Test-local reconstruction of legacy's UNIFIED droneScore formula
-- (goodW-dominant, xFit tiebreak) and the q3+q4/q5 dispatcher, used ONLY
-- by this test file's parity check below -- neither lives in
-- s2_pair_select.lua itself since production (core/nodes/s2.lua) calls
-- anyCarrierHasGoodAllele/selectIntroduceDrone/selectHomozygizeDrone
-- individually, never a unified/dispatcher form. See that module's
-- trailing note for why.
local BIG2 = 100 * 100
local function droneScore(g, opts, working, workingTrait)
  local w = Select.hasGoodWorkingAllele(g, opts, workingTrait) and BIG2 or 0
  return w + Select.xFit(g, opts, working)
end
local function selectDroneUnified(pool, opts, working, workingTrait)
  local best, bestScore
  for _, g in ipairs(pool) do
    if not g._princess then
      local s = droneScore(g, opts, working, workingTrait)
      if not best or s > bestScore then best, bestScore = g, s end
    end
  end
  return best
end
local function selectDrone(pool, opts, working, workingTrait)
  if Select.anyCarrierHasGoodAllele(pool, opts, workingTrait) then
    local d = Select.selectHomozygizeDrone(pool, opts, working, workingTrait)
    if d then return d, "homozygize" end
  end
  local d = Select.selectIntroduceDrone(pool, opts, working, workingTrait)
  if d then return d, "introduce" end
  return nil, nil
end

-- ---- xAlleles ----

check("xAlleles counts 2 for X/X", Select.xAlleles(bee(true, "X", "X", "bad", "bad", "bad", "bad"), opts) == 2)
check("xAlleles counts 1 for X/Y (carrier)", Select.xAlleles(bee(true, "X", "Y", "bad", "bad", "bad", "bad"), opts) == 1)
check("xAlleles counts 0 for Y/Z (foreign)", Select.xAlleles(bee(true, "Y", "Z", "bad", "bad", "bad", "bad"), opts) == 0)

-- ---- hasGoodWorkingAllele ----

check("hasGoodWorkingAllele true when active side is good",
  Select.hasGoodWorkingAllele(bee(false, "Y", "Y", "good", "bad", "bad", "bad"), opts, "size") == true)
check("hasGoodWorkingAllele true when inactive side is good",
  Select.hasGoodWorkingAllele(bee(false, "Y", "Y", "bad", "good", "bad", "bad"), opts, "size") == true)
check("hasGoodWorkingAllele false when neither side is good",
  Select.hasGoodWorkingAllele(bee(false, "Y", "Y", "bad", "bad", "bad", "bad"), opts, "size") == false)

-- ---- selectPrincess (q2): prefer an X-carrier, ranked by xFit ----

do
  local carrier = bee(true, "X", "Y", "good", "bad", "bad", "bad", "carrier")
  local pureNonCarrier = bee(true, "Y", "Z", "good", "good", "bad", "bad", "nonX") -- higher fit but 0 X alleles
  local drone = bee(false, "Y", "Z", "bad", "bad", "bad", "bad", "drone")
  local pool = { carrier, pureNonCarrier, drone }
  local picked = Select.selectPrincess(pool, opts, 1)
  check("selectPrincess prefers the X-carrier over a higher-fit non-carrier", picked._tag == "carrier")
end

do
  -- No X-carrier at all -> falls back to best-by-fitness overall.
  local weakNonCarrier = bee(true, "Y", "Z", "bad", "bad", "bad", "bad", "weak")
  local strongNonCarrier = bee(true, "Y", "Z", "good", "good", "bad", "bad", "strong")
  local pool = { weakNonCarrier, strongNonCarrier }
  local picked = Select.selectPrincess(pool, opts, 1)
  check("selectPrincess falls back to best-fitness when no carrier exists", picked._tag == "strong")
end

check("selectPrincess only considers _princess==true entries", (function()
  local onlyDrone = bee(false, "X", "X", "good", "good", "bad", "bad", "drone")
  return Select.selectPrincess({ onlyDrone }, opts, 1) == nil
end)())

-- ---- anyCarrierHasGoodAllele (q3) ----

check("q3 true: an X-carrier DRONE has the working good allele", (function()
  local carrierWithAllele = bee(false, "X", "Y", "good", "bad", "bad", "bad")
  return Select.anyCarrierHasGoodAllele({ carrierWithAllele }, opts, "size") == true
end)())

check("q3 false: no carrier has the working good allele yet", (function()
  local carrierNoAllele = bee(false, "X", "Y", "bad", "bad", "bad", "bad")
  local donor = bee(false, "Y", "Z", "good", "good", "bad", "bad") -- has allele but NOT a carrier
  return Select.anyCarrierHasGoodAllele({ carrierNoAllele, donor }, opts, "size") == false
end)())

check("q3 ignores princesses (drone-only check)", (function()
  local princessCarrierWithAllele = bee(true, "X", "Y", "good", "bad", "bad", "bad")
  return Select.anyCarrierHasGoodAllele({ princessCarrierWithAllele }, opts, "size") == false
end)())

-- ---- selectIntroduceDrone (q4) ----

do
  local donor = bee(false, "Y", "Z", "good", "good", "bad", "bad", "donor")
  local nonCarrierNoAllele = bee(false, "Y", "Z", "bad", "bad", "bad", "bad", "junk")
  local picked = Select.selectIntroduceDrone({ donor, nonCarrierNoAllele }, opts, 1, "size")
  check("q4 selects the donor carrying the good allele", picked._tag == "donor")
end

check("q4 returns nil when nothing carries the good allele", (function()
  local junk = bee(false, "Y", "Z", "bad", "bad", "bad", "bad")
  return Select.selectIntroduceDrone({ junk }, opts, 1, "size") == nil
end)())

-- ---- selectHomozygizeDrone (q5) ----

do
  local xCarrierWithAllele = bee(false, "X", "Y", "good", "bad", "bad", "bad", "xcarrier")
  local foreignWithAllele = bee(false, "Y", "Z", "good", "good", "bad", "bad", "foreign") -- has allele, not X
  local picked = Select.selectHomozygizeDrone({ xCarrierWithAllele, foreignWithAllele }, opts, 1, "size")
  check("q5 restricts to an X-CARRIER even if a foreign bee scores higher", picked._tag == "xcarrier")
end

check("q5 returns nil when no X-carrier has the allele yet", (function()
  local xCarrierNoAllele = bee(false, "X", "Y", "bad", "bad", "bad", "bad")
  return Select.selectHomozygizeDrone({ xCarrierNoAllele }, opts, 1, "size") == nil
end)())

-- ---- selectDrone dispatcher: q3 gate routes to q4 vs q5 ----

do
  local xCarrierWithAllele = bee(false, "X", "Y", "good", "bad", "bad", "bad", "xcarrier")
  local donor = bee(false, "Y", "Z", "good", "good", "bad", "bad", "donor")
  local pool = { xCarrierWithAllele, donor }
  local picked, branch = selectDrone(pool, opts, 1, "size")
  check("selectDrone takes HOMOZYGIZE when a carrier already has the allele", branch == "homozygize")
  check("selectDrone's homozygize pick is the X-carrier, not the donor", picked._tag == "xcarrier")
end

do
  local xCarrierNoAllele = bee(false, "X", "Y", "bad", "bad", "bad", "bad")
  local donor = bee(false, "Y", "Z", "good", "good", "bad", "bad", "donor")
  local pool = { xCarrierNoAllele, donor }
  local picked, branch = selectDrone(pool, opts, 1, "size")
  check("selectDrone takes INTRODUCE when no carrier has the allele yet", branch == "introduce")
  check("selectDrone's introduce pick is the donor", picked._tag == "donor")
end

check("selectDrone returns nil,nil when nothing qualifies", (function()
  local princessOnly = bee(true, "X", "X", "good", "good", "good", "good")
  local picked, branch = selectDrone({ princessOnly }, opts, 1, "size")
  return picked == nil and branch == nil
end)())

-- ---- q3/q4/q5 vs unified droneScore parity (common case) ----

do
  -- Common case: an on-pace X-carrier legitimately outranks the donor
  -- under xFit too (not just under the split's carrier-restriction) --
  -- here both formulas should agree.
  local xCarrierWithAllele = bee(false, "X", "Y", "good", "bad", "bad", "bad", "xcarrier")
  local weakerDonor = bee(false, "Y", "Z", "good", "bad", "bad", "bad", "donor") -- same fitness, 0 xAlleles
  local pool = { xCarrierWithAllele, weakerDonor }

  local splitPick = selectDrone(pool, opts, 1, "size")
  local unifiedPick = selectDroneUnified(pool, opts, 1, "size")
  check("q3/q4/q5 split agrees with unified droneScore in the common (on-pace carrier) case",
    splitPick._tag == unifiedPick._tag, splitPick._tag .. " vs " .. unifiedPick._tag)
end

print()
if failures == 0 then
  print("All s2_pair_select tests passed.")
else
  print(failures .. " s2_pair_select test(s) FAILED.")
  os.exit(1)
end

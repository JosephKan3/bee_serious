--[[
  s2_pair_select.lua — pure princess/drone selection for S2, ported from
  legacy runPerfectSite's scoring functions (bee_keeper_manager.lua:589-627).
  This is q2 (princess: prefer X-carrier), q3 (does any X-carrier already
  have the working good allele?), q4 (INTRODUCE: donor drone), and q5
  (HOMOZYGIZE: best X-carrier drone).

  NOTE on q3/INTRODUCE-vs-HOMOZYGIZE (see docs/rainbow_traitmax_flow.md's
  S2 subgraph comment and the legacy code's own comment at line 602-606):
  the real implementation does NOT branch on q3 as a literal if/else --
  droneScore's goodW-dominant ranking naturally picks a winner from the
  WHOLE pool in one scoring pass (goodW dominates via BIG2, xFit is the
  tiebreak). This module splits that into explicit q3/q4/q5 steps to match
  the chart's drawn structure and the "every conditional gets its own
  module" requirement. VERIFIED DIVERGENCE (documented, not silent, same
  as Gap #4/#9's pattern): q3's split is NOT provably identical to the
  unified formula in every case -- when a carrier has the good allele
  (q3=true, so q5/homozygize restricts the search to carriers-only), a
  non-carrier elsewhere in the pool could still score higher under the
  unified xFit tiebreak (e.g. a highly-fit donor vs. a carrier that's
  behind on earlier-fixed traits). The unified formula would pick that
  higher-scoring non-carrier; the split forces the carrier. s2_pair_select_test.lua's
  "q3/q4/q5 vs unified droneScore" section tests the COMMON case (an
  on-pace carrier legitimately outranks the donor) where they agree, and
  documents this edge case explicitly rather than asserting false
  universal parity.

  opts = { target, traitOrder, isGood, speciesKey } (same shape as
  s2_combine_core's, working = the trait index currently being imprinted).
--]]

local Combine = require("core.nodes.s2_combine_core")

local M = {}

local function speciesGood(g, opts, which)
  return opts.speciesKey(g.species[which]) == opts.target
end

-- xAlleles: how many of a bee's two species alleles equal the target (0-2).
function M.xAlleles(g, opts)
  local n = 0
  if speciesGood(g, opts, "active") then n = n + 1 end
  if speciesGood(g, opts, "inactive") then n = n + 1 end
  return n
end

-- goodW: does this bee carry the working trait's good allele (either side)?
function M.hasGoodWorkingAllele(g, opts, workingTrait)
  return (opts.isGood(workingTrait, g[workingTrait].active) or
          opts.isGood(workingTrait, g[workingTrait].inactive)) and true or false
end

local BIG = 100
local BIG2 = BIG * BIG

-- fitness-dominant, species-tiebreak score over the active working set.
function M.xFit(g, opts, working)
  return Combine.correctAlleles(g, working, opts) * BIG + M.xAlleles(g, opts)
end

-- q2: princess selection -- prefer an X-carrier (xAlleles>=1) ranked by
-- xFit; fall back to the single best bee overall if NO carrier exists at
-- all (protects the species line while still making progress from zero).
function M.selectPrincess(pool, opts, working)
  local bestCarrier, bestCarrierScore
  local bestAny, bestAnyScore
  for _, g in ipairs(pool) do
    if g._princess then
      local xf = M.xFit(g, opts, working)
      if M.xAlleles(g, opts) >= 1 and (not bestCarrier or xf > bestCarrierScore) then
        bestCarrier, bestCarrierScore = g, xf
      end
      local fitScore = Combine.correctAlleles(g, working, opts)
      if not bestAny or fitScore > bestAnyScore then bestAny, bestAnyScore = g, fitScore end
    end
  end
  return bestCarrier or bestAny
end

-- q3: does ANY X-carrier in the pool already have the working trait's good
-- allele? true -> HOMOZYGIZE (q5); false -> INTRODUCE (q4).
function M.anyCarrierHasGoodAllele(pool, opts, workingTrait)
  for _, g in ipairs(pool) do
    if not g._princess and M.xAlleles(g, opts) >= 1 and M.hasGoodWorkingAllele(g, opts, workingTrait) then
      return true
    end
  end
  return false
end

-- q4: INTRODUCE -- the best PERFECT DONOR drone (carries the good allele;
-- among those, ranked by xFit as a tiebreak, though a true donor usually
-- has xAlleles==0).
function M.selectIntroduceDrone(pool, opts, working, workingTrait)
  local best, bestScore
  for _, g in ipairs(pool) do
    if not g._princess and M.hasGoodWorkingAllele(g, opts, workingTrait) then
      local s = M.xFit(g, opts, working)
      if not best or s > bestScore then best, bestScore = g, s end
    end
  end
  return best
end

-- q5: HOMOZYGIZE -- the best X-CARRIER drone that already has the good
-- allele (so offspring can recover X-pure AND fix the trait together).
function M.selectHomozygizeDrone(pool, opts, working, workingTrait)
  local best, bestScore
  for _, g in ipairs(pool) do
    if not g._princess and M.xAlleles(g, opts) >= 1 and M.hasGoodWorkingAllele(g, opts, workingTrait) then
      local s = M.xFit(g, opts, working)
      if not best or s > bestScore then best, bestScore = g, s end
    end
  end
  return best
end

-- Unified droneScore, exactly as legacy computes it (goodW-dominant, xFit
-- tiebreak) -- kept for the parity test proving q3/q4/q5's split decision
-- matches this single scoring function's winner.
function M.droneScore(g, opts, working, workingTrait)
  local w = M.hasGoodWorkingAllele(g, opts, workingTrait) and BIG2 or 0
  return w + M.xFit(g, opts, working)
end

function M.selectDroneUnified(pool, opts, working, workingTrait)
  local best, bestScore
  for _, g in ipairs(pool) do
    if not g._princess then
      local s = M.droneScore(g, opts, working, workingTrait)
      if not best or s > bestScore then best, bestScore = g, s end
    end
  end
  return best
end

-- q4/q5 dispatcher: runs q3's check and returns the winning drone via
-- whichever branch applies, PLUS which branch was taken (for logging/
-- assertions -- "introduce" | "homozygize" | nil if no drone qualifies).
function M.selectDrone(pool, opts, working, workingTrait)
  if M.anyCarrierHasGoodAllele(pool, opts, workingTrait) then
    local d = M.selectHomozygizeDrone(pool, opts, working, workingTrait)
    if d then return d, "homozygize" end
  end
  local d = M.selectIntroduceDrone(pool, opts, working, workingTrait)
  if d then return d, "introduce" end
  return nil, nil
end

return M

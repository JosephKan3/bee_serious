--[[
  pb_core.lua -- pure logic for the PERFECT-BEE loop (PB subgraph in
  docs/rainbow_traitmax_flow.md): combine the banked donors' good alleles
  into ONE bee that is homozygous-good on every coverable trait. Legacy's
  equivalent is runQualitySite (traitmax "combine" phase).

  No I/O and no legacy requires: the world backend hands in plain bee
  records and the genetics functions (legacy bee_breeding / trait_config on
  hardware), so this is unit-testable alone.

  bee record (one per inventory stack):
    { role = "princess"|"drone", size = n, species = <active species>,
      pure = <species pure?>, genotype = <normalized over traitList>,
      where = "cargo"|"storage"|"apiary", slot = n, store = n|nil }

  RESERVE RULE (genebank reserve is inviolable): a pure princess of a
  species is spendable only while that species keeps more than minP pure
  princesses; a pure drone only while it keeps more than minD pure drones.
  Hybrids are always spendable. Without this the loop would breed the
  donors' only pure princesses away and T7 would flip back to climbing.
--]]

local M = {}

-- traits the perfect bee is judged on: the active quality traits minus the
-- ones no reachable donor can supply (Traitmax.plan's `uncoverable`)
function M.coverableTraits(activeTraits, uncoverable)
  local skip = {}
  for _, t in ipairs(uncoverable or {}) do skip[t] = true end
  local out = {}
  for _, t in ipairs(activeTraits or {}) do
    if not skip[t] then out[#out + 1] = t end
  end
  return out
end

-- per-species pure stock over ALL bees (cargo + storage + apiary)
function M.pureStock(bees)
  local s = {}
  for _, b in ipairs(bees) do
    if b.pure and b.species then
      local r = s[b.species] or { princesses = 0, drones = 0 }
      if b.role == "princess" then r.princesses = r.princesses + b.size
      else r.drones = r.drones + b.size end
      s[b.species] = r
    end
  end
  return s
end

-- bees the loop may breed with, given the reserve rule. Spending a drone
-- consumes ONE bee of its stack, so a pure drone is spendable while its
-- species has more than minD.
-- isPerfectFn (optional): the PERFECT BANK is a reserve too. Perfect
-- princesses are spendable only beyond minP of them, perfect drones only
-- beyond minD. Seen in-game: S2 seeded with both perfect princesses in its
-- first round, the perfect stock fell below "banked", and T11 flipped the
-- robot back into the perfect-bee loop.
--
-- opts (optional, the user's banking policy 2026-11-28):
--   perfectMinD      perfect drones kept as the perfect bank ("giga bank",
--                    default minD); only perfect drones beyond it are spent
--   allowPrincessOf  species X being PERFECTED by S2: X's own reserve pure
--                    princess may be bred (the perfected X replaces her as
--                    X's bank; X's reserve drones stay protected)
--   perfected        { [species] = true } already perfected: their bank is
--                    the perfect bee, so their NON-perfect pure princesses
--                    are free again
function M.spendable(bees, minP, minD, isPerfectFn, opts)
  minP, minD, opts = minP or 1, minD or 8, opts or {}
  local perfectMinD = opts.perfectMinD or minD
  local stock = M.pureStock(bees)
  local perfP, perfD = 0, 0
  if isPerfectFn then perfP, perfD = M.perfectCount(bees, isPerfectFn) end
  local princesses, drones = {}, {}
  for _, b in ipairs(bees) do
    local r = b.pure and stock[b.species]
    local perfect = isPerfectFn and isPerfectFn(b.genotype)
    if b.role == "princess" then
      local ok = not b.pure or (r and r.princesses > minP)
        or (b.species == opts.allowPrincessOf)
        or ((opts.perfected or {})[b.species] and not perfect)
      if ok and perfect then ok = perfP > minP end
      if ok then princesses[#princesses + 1] = b end
    elseif b.role == "drone" then
      local ok = not b.pure or (r and r.drones > minD)
      if ok and perfect then ok = perfD > perfectMinD end
      if ok then drones[#drones + 1] = b end
    end
  end
  return princesses, drones
end

-- one line per princess saying why she is or isn't spendable, for the log
-- when a loop finds none ("no spendable princess" alone hid the cause)
function M.explainPrincesses(bees, minP, minD, isPerfectFn)
  minP = minP or 1
  local stock = M.pureStock(bees)
  local perfP = 0
  if isPerfectFn then perfP = M.perfectCount(bees, isPerfectFn) end
  local out = {}
  for _, b in ipairs(bees) do
    if b.role == "princess" then
      local why
      local perfect = isPerfectFn and isPerfectFn(b.genotype)
      if b.pure and not (stock[b.species] and stock[b.species].princesses > minP) then
        why = "species reserve (" .. tostring(stock[b.species] and stock[b.species].princesses or 0) .. " pure)"
      elseif perfect and perfP <= minP then
        why = "perfect-bank reserve (" .. perfP .. " perfect)"
      else
        why = "spendable"
      end
      out[#out + 1] = string.format("%s%s %s s%s: %s", tostring(b.species), b.pure and "(pure)" or "(hybrid)",
        tostring(b.where), tostring(b.slot), why)
    end
  end
  return out
end

-- best princess by purity (fraction of traitList fixed GG); ties prefer a
-- bee already in cargo (no storage trip), then the lower slot number
function M.pickPrincess(princesses, purityFn)
  local rank = { cargo = 0, apiary = 0, storage = 1 }
  local best, bestScore
  for _, b in ipairs(princesses) do
    local sc = purityFn(b.genotype)
    if not best or sc > bestScore
        or (sc == bestScore and (rank[b.where] or 2) < (rank[best.where] or 2))
        or (sc == bestScore and b.where == best.where and (b.slot or 0) < (best.slot or 0)) then
      best, bestScore = b, sc
    end
  end
  return best, bestScore
end

-- how many perfect princesses / drones exist (any species, any place)
function M.perfectCount(bees, isPerfectFn)
  local p, d = 0, 0
  for _, b in ipairs(bees) do
    if isPerfectFn(b.genotype) then
      if b.role == "princess" then p = p + b.size else d = d + b.size end
    end
  end
  return p, d
end

-- T11/Chk3: perfect bee banked = at least minP perfect princesses and minD
-- perfect drones exist
function M.perfectBanked(bees, isPerfectFn, minP, minD)
  local p, d = M.perfectCount(bees, isPerfectFn)
  return p >= (minP or 1) and d >= (minD or 8), p, d
end

return M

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
-- BANK PRINCESS RULE (user + GTNH wiki "Bee Breeding Guide": the bank is
-- never spent or converted): a species' bank princess is NEVER bred away.
-- She is only REPLACED: once a pure TRAITMAXXED princess of that species
-- exists (isPerfectFn), that one is the bank and the species' non-perfect
-- pure princesses become free. (Replaces 2026-11-28's allowPrincessOf,
-- which bred the target's bank princess and lost several pure lines.)
--   bankFn(bee)      record-level "is this bee part of the perfect bank"
--                    (the one-genome LINE, see lineTarget); overrides
--                    isPerfectFn for the bank reserve when given
function M.spendable(bees, minP, minD, isPerfectFn, opts)
  minP, minD, opts = minP or 1, minD or 8, opts or {}
  local perfectMinD = opts.perfectMinD or minD
  local stock = M.pureStock(bees)
  local inBank = opts.bankFn or (isPerfectFn and function(b) return isPerfectFn(b.genotype) end)
  local perfP, perfD = 0, 0
  if inBank then
    for _, b in ipairs(bees) do
      if inBank(b) then
        if b.role == "princess" then perfP = perfP + b.size else perfD = perfD + b.size end
      end
    end
  end
  -- pure traitmaxxed princesses per species: they ARE the bank once present
  local upgraded = {}
  if isPerfectFn then
    for _, b in ipairs(bees) do
      if b.role == "princess" and b.pure and isPerfectFn(b.genotype) then
        upgraded[b.species] = (upgraded[b.species] or 0) + b.size
      end
    end
  end
  local princesses, drones = {}, {}
  for _, b in ipairs(bees) do
    local r = b.pure and stock[b.species]
    local perfect = inBank and inBank(b)
    if b.role == "princess" then
      local traitmaxxed = isPerfectFn and isPerfectFn(b.genotype)
      local ok
      if not b.pure then
        ok = true
      elseif traitmaxxed then
        -- she is (part of) the upgraded bank: spendable only beyond minP of them
        ok = (upgraded[b.species] or 0) > minP
      else
        -- a plain pure princess: free once the species has a traitmaxxed bank
        -- princess, otherwise only beyond the reserve
        ok = (upgraded[b.species] or 0) >= minP or (r and r.princesses > minP)
      end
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

-- --------------------------------------------------------------- LINE
-- The giga bank is ONE stack of identical drones (user, 2026-11-28).
-- Drones only stack with byte-identical NBT, so the perfect line must be
-- HOMOZYGOUS on every chromosome around one target genome T: then line x
-- line breeds identical offspring (and allele order can't differ when both
-- copies are the same). bee.gene = a FLAT array, 2 plain values per
-- chromosome in keys order: { a1, i1, a2, i2, ... } (one table per bee: the
-- robot ran out of memory with a table per chromosome). T is the same
-- shape with ONE value per chromosome: T[n] = target value of keys[n].

local function homKey(b, keys)
  local g = b.gene
  if not g then return nil end
  local parts = {}
  for n = 1, #keys do
    local a, i = g[2 * n - 1], g[2 * n]
    if a == nil or a ~= i then return nil end
    parts[n] = tostring(a)
  end
  return table.concat(parts, "|")
end

-- T = the genome of the LARGEST homozygous group of perfect drones; if
-- none is homozygous yet, the most common allele per chromosome among
-- perfect drones (weighted by stack size). nil if there's no perfect drone.
function M.lineTarget(bees, isPerfectFn, keys)
  local groups, best, bestN = {}, nil, 0
  local tally, any = {}, false
  for _, b in ipairs(bees) do
    if b.role == "drone" and b.gene and isPerfectFn(b.genotype) then
      any = true
      local hk = homKey(b, keys)
      if hk then
        groups[hk] = groups[hk] or { n = 0, bee = b }
        groups[hk].n = groups[hk].n + b.size
        if groups[hk].n > bestN then best, bestN = groups[hk].bee, groups[hk].n end
      end
      for n = 1, #keys do
        local a, i = b.gene[2 * n - 1], b.gene[2 * n]
        if a ~= nil then
          tally[n] = tally[n] or {}
          tally[n][a] = (tally[n][a] or 0) + b.size
          tally[n][i] = (tally[n][i] or 0) + b.size
        end
      end
    end
  end
  if not any then return nil end
  local T = {}
  if best then
    for n = 1, #keys do T[n] = best.gene[2 * n - 1] end
    return T
  end
  for n = 1, #keys do
    local top, topN = nil, -1
    local vals = {}
    for v in pairs(tally[n] or {}) do vals[#vals + 1] = v end
    table.sort(vals, function(x, y) return tostring(x) < tostring(y) end)
    for _, v in ipairs(vals) do
      if tally[n][v] > topN then top, topN = v, tally[n][v] end
    end
    T[n] = top
  end
  return T
end

-- alleles matching T (0..2 per chromosome)
function M.lineScore(b, T, keys)
  if not (T and b.gene) then return 0 end
  local s, g = 0, b.gene
  for n = 1, #keys do
    if g[2 * n - 1] == T[n] then s = s + 1 end
    if g[2 * n] == T[n] then s = s + 1 end
  end
  return s
end

function M.isLine(b, T, keys)
  return T ~= nil and b.gene ~= nil and M.lineScore(b, T, keys) == 2 * #keys
end

-- giga banked: >= minP line princesses and >= bankD line drones
function M.lineBanked(bees, T, keys, minP, bankD, extraPrincesses)
  local p, d = extraPrincesses or 0, 0
  for _, b in ipairs(bees) do
    if M.isLine(b, T, keys) then
      if b.role == "princess" then p = p + b.size else d = d + b.size end
    end
  end
  return p >= (minP or 1) and d >= (bankD or 64), p, d
end

-- ------------------------------------------------------- DRONE TRIAGE
-- (user, 2026-11-29: "drones that aren't part of a bank should be
-- discarded"). For a DRONE record: "bank" (pure: a species bank), "line"
-- (the perfect bee's one-genome bank), "working" (a hybrid the running
-- climb / spread still breeds from: carries a working species, or is
-- perfect on the coverable traits), or "junk" (discard). Princesses are
-- never triaged (nil): they are the scarce resource.
--   info = { isLine = fn(bee), isPerfect = fn(genotype), working = { [sp] = true },
--            keepWorking = bool }
function M.droneTriage(b, info)
  if b.role ~= "drone" then return nil end
  if info.isLine and info.isLine(b) then return "line" end
  if b.pure then
    -- info.pureJunk (set once the giga bank exists): surplus pure drones,
    -- keyed by their stack table; anything not listed is kept (fail safe)
    if info.pureJunk and b.stack and info.pureJunk[b.stack] then return "junk" end
    return "bank"
  end
  if info.keepWorking ~= false then
    if info.isPerfect and info.isPerfect(b.genotype) then return "working" end
    for a in pairs(b.alleles or { [b.species] = true }) do
      if (info.working or {})[a] then return "working" end
    end
  end
  return "junk"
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

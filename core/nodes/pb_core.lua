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
  -- opts.stackKeys: each species' BANK STACK (M.bankTarget: one identical
  -- homozygous genome) is spendable only beyond minD of it; the other pure
  -- drones follow the count rule below
  local bankT, bankN = {}, {}
  if opts.stackKeys then
    for _, b in ipairs(bees) do
      if b.role == "drone" and b.pure and bankT[b.species] == nil then
        bankT[b.species] = M.bankTarget(bees, b.species, opts.stackKeys, opts.stackRank, minD) or false
        bankN[b.species] = M.bankCount(bees, b.species, bankT[b.species] or nil, opts.stackKeys)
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
      -- opts.freeSpecies[sp]: a FERTILITY-1 donor (user, 2026-11-30: "it's
      -- not like the bank has any value if it can't multiply"): pure x pure
      -- returns one drone per drone spent, so its reserve can never grow;
      -- every pure drone of it is spendable, down to the last
      local ok = not b.pure or (r and r.drones > minD) or (opts.freeSpecies or {})[b.species]
      if ok and b.pure and bankT[b.species] and not (opts.freeSpecies or {})[b.species]
        and M.isLine(b, bankT[b.species], opts.stackKeys) then
        ok = (bankN[b.species] or 0) > minD
      end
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

-- X's PURE BANK STACK (user, 2026-12-01: the pure bank must be "a single
-- stack of 16 with identical traits, just like the traitmax logic works"):
-- the genome of a group of pure X drones homozygous on ONE genome (any
-- traits), else the most common allele per chromosome (M.lineTarget) -- the
-- genome the build converges on. nil without a pure X drone. Groups rank by
-- min(count, minD) (a FULL stack beats a smaller one, but past minD size
-- stops mattering), then rankFn(bee) (e.g. good alleles: in-game 65 junk
-- Common drones must not out-rank a good stack of 20), then the count.
function M.bankTarget(bees, X, keys, rankFn, minD)
  local sub, groups, order = {}, {}, {}
  for _, b in ipairs(bees) do
    if b.role == "drone" and b.pure and b.species == X and b.where ~= "apiary" then
      sub[#sub + 1] = b
      local hk = homKey(b, keys)
      if hk then
        if not groups[hk] then groups[hk] = { n = 0, bee = b }; order[#order + 1] = hk end
        groups[hk].n = groups[hk].n + (b.size or 1)
      end
    end
  end
  local best, bk
  for _, hk in ipairs(order) do
    local g = groups[hk]
    local key = { math.min(g.n, minD or math.huge), rankFn and rankFn(g.bee) or 0, g.n }
    local better = not best
    if best then
      for i = 1, 3 do
        if key[i] ~= bk[i] then better = key[i] > bk[i]; break end
      end
    end
    if better then best, bk = g.bee, key end
  end
  if best then
    local T = {}
    for n = 1, #keys do T[n] = best.gene[2 * n - 1] end
    return T
  end
  return M.lineTarget(sub, function() return true end, keys)
end

-- pure X drones of the bank stack genome T (they stack: ONE slot)
function M.bankCount(bees, X, T, keys)
  if not T then return 0 end
  local n = 0
  for _, b in ipairs(bees) do
    if b.role == "drone" and b.pure and b.species == X and b.where ~= "apiary" and M.isLine(b, T, keys) then
      n = n + (b.size or 1)
    end
  end
  return n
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
    for a in pairs(b.alleles or { [b.species] = true }) do
      if (info.working or {})[a] then return "working" end
    end
    -- every species it carries already has its clean line bank (user: "the
    -- gene bank is clean of a bunch of random single stacks"): a traitmax
    -- hybrid of done species is no longer raw material
    if info.done then
      local all = true
      for a in pairs(b.alleles or { [b.species] = true }) do if not info.done[a] then all = false end end
      if all then return "junk" end
    end
    if info.isPerfect and info.isPerfect(b.genotype) then return "working" end
    if info.isRare and info.isRare(b) then return "working" end
  end
  return "junk"
end

-- ------------------------------------------------- SPREAD BANK POLICY
-- (user, 2026-11-29) A species BANK is minP pure princess + minD (16) pure
-- drones, kept at all times so the species can be rebuilt. The spread only
-- works a species with a full pure bank; anything below is BUILT UP first.
-- A species is DONE with a TRAITMAX bank: minP traitmax pure princesses +
-- minD traitmax pure drones.

-- copies of species sp in a bee's species chromosome (0, 1 or 2)
function M.speciesCopies(b, sp)
  if b.pure then return b.species == sp and 2 or 0 end
  return (b.alleles or {})[sp] and 1 or 0
end

-- X's stock over records. pendingP = X's pure princesses queened in grow /
-- bank crosses (an apiary isn't in the records; they come back pure X).
-- isLineFn (optional): X's ONE-GENOME traitmax line (M.lineTarget over X's
-- pure bees); lineP / lineD count bees of it (drones that stack together).
-- Without it lineP / lineD = perfP / perfD.
-- keys (optional): bankD = the drones of X's BANK STACK (M.bankTarget /
-- M.bankCount: one identical genome); without keys bankD is nil and the
-- bank counts every pure drone (pureD).
function M.speciesBank(bees, X, isPerfectFn, pendingP, isLineFn, keys, rankFn, minD)
  local s = { pureP = pendingP or 0, freeP = 0, perfP = 0, pureD = 0, perfD = 0, carrierP = 0, carrierD = 0,
              lineP = 0, lineD = 0 }
  if keys then s.bankD = M.bankCount(bees, X, M.bankTarget(bees, X, keys, rankFn, minD), keys) end
  for _, b in ipairs(bees) do
    local n = b.size or 1
    if b.pure and b.species == X then
      local perfect = isPerfectFn ~= nil and isPerfectFn(b.genotype)
      local line = perfect and (isLineFn == nil or isLineFn(b))
      if b.role == "princess" then
        s.pureP = s.pureP + n
        if b.where ~= "apiary" then s.freeP = s.freeP + n end
        if perfect then s.perfP = s.perfP + n end
        if line then s.lineP = s.lineP + n end
      elseif b.role == "drone" then
        s.pureD = s.pureD + n
        if perfect then s.perfD = s.perfD + n end
        if line then s.lineD = s.lineD + n end
      end
    elseif not b.pure and (b.alleles or {})[X] then
      if b.role == "princess" then s.carrierP = s.carrierP + n else s.carrierD = s.carrierD + n end
    end
  end
  return s
end

-- what the spread does with X next (first match wins):
--   done     traitmax bank complete: minP princesses + minD drones of X's
--            one-genome traitmax line (the drones are ONE stack; user: "an
--            actual set of traitmaxxed bees")
--   seed     no pure princess at all (the old imprint / seed path)
--   wait     its pure princess is breeding in an apiary
--   rebank   a pure princess but NO pure drone: breed X again from its
--            mutation parents with a spare princess (M.rebankJob)
--   build    the bank stack (bankD: drones of ONE identical genome; pureD
--            without keys) below minD: bank princess x the pure X drone
--            closest to the bank genome
--   upgrade  full pure bank and the pure drones carry every good allele:
--            bank princess x best pure X drone, until the traitmax bank is full
--            (also: pure drones exactly minD and an allele missing -- grow
--            one surplus drone for the imprint to spend)
--   imprint  full pure bank + surplus, an allele missing: bring it in from
--            other species
-- goal (optional, mc/stage.lua: a STAGE TARGET's gigamax bank, e.g. Imperial
-- 4P/64D): X is done only at goal.P line princesses + goal.D line drones; below
-- that a finished 1/16 traitmax bank keeps UPGRADING (line x line crosses)
function M.spreadClass(s, minP, minD, covered, goal)
  minP, minD = minP or 1, minD or 16
  local gP, gD = (goal and goal.P) or minP, (goal and goal.D) or minD
  if (s.lineP or s.perfP) >= gP and (s.lineD or s.perfD) >= gD then return "done" end
  if s.pureP < minP then return "seed" end
  if s.freeP < 1 then return "wait" end
  if s.pureD < 1 then return "rebank" end
  if s.pureD < minD or (s.bankD or s.pureD) < minD then return "build" end
  if covered then return "upgrade" end
  -- imprint spends an X drone (the seed X-carrier): grow a SURPLUS first
  -- (in-game round 31: Imperial/Rocky/... at exactly 16 pure drones, all
  -- reserve, "blocked: no seed X-carrier drone" every round)
  if s.pureD <= minD then return "build" end
  return "imprint"
end
M.SPREAD_ORDER = { build = 1, rebank = 2, upgrade = 3, imprint = 4, seed = 5 }

-- the BANK CROSS for X: a free pure X princess (a line one, then a traitmax
-- one first) x the best pure X drone by score(b) (callers rank traitmax,
-- then X's line, then closeness to the line genome). isLineFn optional.
-- Pure x pure: every offspring is pure X, so the bank is never at risk.
-- A traitmax princess takes a traitmax drone whenever one exists (user:
-- a banked pure traitmax princess is bred only with pure traitmax).
function M.bankCross(bees, X, isPerfectFn, score, isLineFn)
  local princess, pPerfect, pRank, drone, best, perfDrone, perfBest
  for _, b in ipairs(bees) do
    if b.pure and b.species == X and b.where ~= "apiary" then
      local perfect = isPerfectFn ~= nil and isPerfectFn(b.genotype)
      if b.role == "princess" then
        local rank = (perfect and 1 or 0) + ((perfect and isLineFn and isLineFn(b)) and 1 or 0)
        -- a fertile princess first among equals (a fertility-1 queen returns
        -- one drone per cross: the bank can't grow)
        local fg = b.genotype and b.genotype.fertility
        if fg and fg.active == "good" then rank = rank + 0.5 end
        -- then the princess closest to the drones' target genome (score: the
        -- build's bank genome), so her young match the stack (< 0.5 total)
        rank = rank + math.min(0.0019 * (score(b) or 0), 0.45)
        if not princess or rank > pRank then princess, pPerfect, pRank = b, perfect, rank end
      elseif b.role == "drone" then
        local sc = score(b)
        if not best or sc > best then drone, best = b, sc end
        if perfect and (not perfBest or sc > perfBest) then perfDrone, perfBest = b, sc end
      end
    end
  end
  if pPerfect and perfDrone then drone = perfDrone end
  if princess and drone then return { princess = princess, drone = drone } end
  return nil
end

-- REBANK X (a pure princess, no pure drone; user, 2026-11-29): never breed
-- the lone bank princess out. Instead, with a SPARE princess:
--   1. carriers of X exist      -> cross them (offspring ~25% pure X; the
--                                  first pure X drone moves X to "build")
--   2. no carrier, a princess of parent A -> make her a proper A princess
--                                  (x pure A drone), then A x B drones until
--                                  the mutation gives X carriers
--   3. no A princess            -> spare princess x pure A drone
-- Parent drones may dip below the bank (the spread's build step refills
-- them: traitmax princess x traitmax drone) but never below keep (1).
-- opts = { A=, B= (oriented recipe: A = princess = allele1), spare = { princess
--          records that may be spent }, score = fn(drone) -> number, keep = n,
--          canSpend = fn(drone) -> bool (e.g. the giga line only beyond 64) }
-- Returns { princess=, drone=, kind= } or nil, why, refill: refill = the
-- parent species whose pure drones ran short (the caller REFILLS it with
-- its own bank cross, e.g. traitmax princess x traitmax drone).
function M.rebankJob(bees, X, opts)
  local A, B, keep = opts.A, opts.B, opts.keep or 1
  local score = opts.score or function() return 0 end
  local pureD = {}
  for _, b in ipairs(bees) do
    if b.role == "drone" and b.pure then pureD[b.species] = (pureD[b.species] or 0) + (b.size or 1) end
  end
  local function bestDrone(want)
    local best, bs
    for _, b in ipairs(bees) do
      if b.role == "drone" and b.where ~= "apiary" and want(b) then
        local sc = score(b)
        if not best or sc > bs then best, bs = b, sc end
      end
    end
    return best
  end
  local canSpend = opts.canSpend or function() return true end
  local function pureDroneOf(sp)
    if not sp or (pureD[sp] or 0) <= keep then return nil end
    return bestDrone(function(b) return b.pure and b.species == sp and canSpend(b) end)
  end
  local function princessWith(sp, minCopies)
    local best, bc
    for _, p in ipairs(opts.spare or {}) do
      local c = M.speciesCopies(p, sp)
      if c >= (minCopies or 1) and (not best or c > bc) then best, bc = p, c end
    end
    return best, bc
  end
  local function anySpare(avoid)
    -- a spare princess carrying none of X / A (keeps carriers for later)
    local fallback
    for _, p in ipairs(opts.spare or {}) do
      if M.speciesCopies(p, X) == 0 and M.speciesCopies(p, avoid or "") == 0 then return p end
      fallback = fallback or p
    end
    return fallback
  end
  local function job(p, d, kind)
    if p and d then return { princess = p, drone = d, kind = kind } end
    return nil
  end
  -- 1. X carriers
  local xP = princessWith(X, 1)
  -- X's own pure drones count too (beyond `keep`): a species with drones
  -- and no princess (in-game: Red) is fixed straight onto them
  local xD = bestDrone(function(b)
    if b.pure then return b.species == X and (pureD[X] or 0) > keep and canSpend(b) end
    return (b.alleles or {})[X]
  end)
  if xP and xD then return job(xP, xD, "rebank fix " .. X .. " carriers") end
  if xP then
    -- more X carriers on the drone side: her offspring drones carry X
    local d = pureDroneOf(B) or pureDroneOf(A)
    if d then return job(xP, d, "rebank X-carrier drones") end
    return nil, "an X-carrier princess but no spendable pure " .. tostring(B) .. "/" .. tostring(A) .. " drone", B
  end
  if xD then
    local p = anySpare(A)
    if p then return job(p, xD, "rebank X-carrier princess") end
    return nil, "no spare princess (for the X-carrier drone)"
  end
  if not (A and B) then return nil, "no mutation recipe for " .. tostring(X) end
  -- 2. a princess of parent A: purify, then mutate with B
  local aP, aC = princessWith(A, 1)
  if aP and aC < 2 then
    local d = pureDroneOf(A)
    if d then return job(aP, d, "rebank make a pure " .. A .. " princess") end
  end
  if aP then
    local d = pureDroneOf(B)
    if d then return job(aP, d, "rebank mutate " .. A .. " x " .. B .. " -> " .. X) end
    return nil, "no spendable pure " .. B .. " drone (keeps " .. keep .. ")", B
  end
  -- 3. seed an A princess from a spare one
  local p = anySpare(A)
  if not p then return nil, "no spare princess (spawn more Meadows princesses)" end
  local d = pureDroneOf(A)
  if not d then return nil, "no spendable pure " .. A .. " drone (keeps " .. keep .. ")", A end
  return job(p, d, "rebank seed a " .. A .. " princess")
end

-- BANK CHEST (user, 2026-11-29: "a specific chest that is reserved for
-- banked bees ... the bank should have princess and their drones next to
-- each other"; "a clean stack of 16"). The bank chest holds ONE ROW per
-- species (cols slots per row, default 5 = one Apiarist's Chest GUI row):
--   col 1      the bank princess (X's line one, then traitmax, then fertile)
--   cols 2..   X's drones: every LINE drone (one identical genome on every
--              chromosome, so they merge into ONE stack), then -- only while
--              the line is short of minD -- X's best other pure drones
-- Rows are STABLE: a species keeps the row its bees already sit in; new
-- species take the first free row. bees = records { role, species, pure,
-- size, where, store, slot, genotype }; opts = { bankStore = store index,
-- slots = chest size, cols = 5, minD = 16, lineFn(sp) -> isLine(b) | nil,
-- isPerfect(genotype), good(b) -> number, fertile(b) -> bool }.
-- Returns { rows = { { species, row, princess, drones = {...} } },
--           target = { [rec] = slot } }  (several line stacks may share a
-- target slot: they merge when dropped).
function M.bankPlan(bees, opts)
  local cols, size, minD = opts.cols or 5, opts.slots or 125, opts.minD or 16
  local nRows = math.floor(size / cols)
  local B = opts.bankStore
  local good = opts.good or function() return 0 end
  local by = {}
  for _, b in ipairs(bees) do
    if b.pure and b.where ~= "apiary" then
      by[b.species] = by[b.species] or { P = {}, D = {} }
      if b.role == "princess" then table.insert(by[b.species].P, b)
      elseif b.role == "drone" then table.insert(by[b.species].D, b) end
    end
  end
  local inBank = function(b) return b.where == "storage" and b.store == B end
  local function rowOf(b) return math.floor((b.slot - 1) / cols) end
  -- per species: the bank princess and drones (nil princess = no row)
  local plan, names = {}, {}
  for sp, g in pairs(by) do
    local isLine = opts.lineFn and opts.lineFn(sp) or function() return false end
    local best, bs
    for _, p in ipairs(g.P) do
      local s = (isLine(p) and 8 or 0) + ((opts.isPerfect and opts.isPerfect(p.genotype)) and 4 or 0)
        + ((opts.fertile and opts.fertile(p)) and 2 or 0) + (inBank(p) and 1 or 0)
      if not best or s > bs then best, bs = p, s end
    end
    if best then
      local line, nLine = {}, 0
      -- OTHER pure drones, GROUPED by identical genome (opts.sameKey = the
      -- stack signature): identical stacks share ONE column and merge
      -- there (user, 2026-11-30: identical Forest drones sat in split
      -- stacks the player could join by hand)
      local groups, byKey = {}, {}
      for _, d in ipairs(g.D) do
        if isLine(d) then line[#line + 1] = d; nLine = nLine + (d.size or 1)
        else
          local k = opts.sameKey and opts.sameKey(d) or tostring(d.store) .. ":" .. tostring(d.slot)
          local grp = byKey[k]
          if not grp then
            grp = { key = k, stacks = {}, size = 0, inBank = 0, perfect = false, good = good(d) }
            grp.perfect = opts.isPerfect and opts.isPerfect(d.genotype) or false
            byKey[k] = grp
            groups[#groups + 1] = grp
          end
          grp.stacks[#grp.stacks + 1] = d
          grp.size = grp.size + (d.size or 1)
          if inBank(d) then grp.inBank = grp.inBank + 1 end
        end
      end
      -- best group first; on equal quality the one ALREADY in the bank stays
      -- (no churn: a fresh offspring stack of the same worth doesn't swap in)
      table.sort(groups, function(a, b)
        if a.perfect ~= b.perfect then return a.perfect end
        if a.good ~= b.good then return a.good > b.good end
        if (a.inBank > 0) ~= (b.inBank > 0) then return a.inBank > 0 end
        if a.size ~= b.size then return a.size > b.size end
        return a.key < b.key
      end)
      -- inside a group: the stack already in the bank is the merge target
      for _, grp in ipairs(groups) do
        table.sort(grp.stacks, function(a, b)
          if inBank(a) ~= inBank(b) then return inBank(a) end
          if (a.size or 1) ~= (b.size or 1) then return (a.size or 1) > (b.size or 1) end
          return tostring(a.store) .. ":" .. a.slot < tostring(b.store) .. ":" .. b.slot
        end)
      end
      plan[sp] = { species = sp, princess = best, line = line, nLine = nLine, groups = groups }
      names[#names + 1] = sp
    end
  end
  table.sort(names)
  -- stable rows: the row whose COLUMN 1 already holds X's bank princess
  -- (a stray bee elsewhere in the chest -- e.g. when a mixed working chest
  -- becomes the bank -- doesn't claim a row)
  local taken, rows = {}, {}
  for _, sp in ipairs(names) do
    local e, r = plan[sp], nil
    if inBank(e.princess) and (e.princess.slot - 1) % cols == 0 then r = rowOf(e.princess) end
    if r ~= nil and not taken[r] then taken[r] = sp; e.row = r end
  end
  local nextFree = 0
  for _, sp in ipairs(names) do
    local e = plan[sp]
    if e.row == nil then
      while taken[nextFree] do nextFree = nextFree + 1 end
      if nextFree < nRows then taken[nextFree] = sp; e.row = nextFree end
    end
  end
  local target = {}
  for _, sp in ipairs(names) do
    local e = plan[sp]
    if e.row ~= nil then
      local base = e.row * cols
      target[e.princess] = base + 1
      local drones, col, room = {}, 2, 64
      for _, d in ipairs(e.line) do
        local n = d.size or 1
        if n > room and col < cols then col, room = col + 1, 64 end
        if col <= cols then
          target[d] = base + col; drones[#drones + 1] = d; room = room - n
        end
      end
      if e.nLine > 0 and room < 64 then col = col + 1 end
      local have = e.nLine
      for _, grp in ipairs(e.groups) do
        if have >= minD or col > cols then break end
        -- ALL of the group's stacks merge into its column (a new column per
        -- 64): identical drones are never left split, even past minD
        room = 64
        for _, d in ipairs(grp.stacks) do
          local n = d.size or 1
          if n > room then col, room = col + 1, 64 end
          if col > cols then break end
          target[d] = base + col; drones[#drones + 1] = d
          have, room = have + n, room - n
        end
        col = col + 1
      end
      rows[#rows + 1] = { species = sp, row = e.row, princess = e.princess, drones = drones }
    end
  end
  return { rows = rows, target = target }
end

-- BFS CLIMB (user, 2026-11-29: "the climb should just kind of BFS through
-- the available nodes until we have a better business logic based priority
-- system"). The frontier = every species NOT yet had that some recipe makes
-- from two had parents (one BFS layer out from what is banked). Ordered:
-- most progress first (carriers already bred keep the in-progress species
-- first, so the pick is stable round to round), then a recipe without
-- special conditions, then the best chance, then the name.
--   byResult[X] = { { princess=A, drone=B, chance=, conditions={...} }, ... }
--   have[sp]    = true when sp can parent (a pure princess + spendable drones)
--   opts.gate(conds, X) -> bool   special-condition check (nil: conditions block)
--   opts.progress[X]  -> number   X carriers already in stock
--   opts.skip[X]      -> true     species not to climb (already targets)
--   opts.allow[X]     -> { princess=, drone= }  a FIXED climb list (mc/plains_targets):
--                        only these species, each by its one listed recipe
--   opts.order[X]     -> number   list position, the tiebreak after progress
function M.bfsFrontier(byResult, have, opts)
  opts = opts or {}
  local out = {}
  for X, list in pairs(byResult or {}) do
    local fixed = opts.allow and opts.allow[X]
    if not have[X] and not (opts.skip or {})[X] and (not opts.allow or fixed) then
      local best, bs
      for _, m in ipairs(list) do
        if fixed and (m.princess ~= fixed.princess or m.drone ~= fixed.drone) then
          -- not the listed recipe (e.g. ExtraBees' Lapis for GT's Lapis)
        elseif have[m.princess] and have[m.drone] then
          local conds = m.conditions or {}
          local ok = #conds == 0 or (opts.gate ~= nil and opts.gate(conds, X))
          if ok then
            local sc = (#conds == 0 and 1000 or 0) + (m.chance or 0)
            if not best or sc > bs then best, bs = m, sc end
          end
        end
      end
      if best then
        out[#out + 1] = { species = X, recipe = best, score = bs, progress = (opts.progress or {})[X] or 0 }
      end
    end
  end
  local order = opts.order or {}
  table.sort(out, function(a, b)
    if a.progress ~= b.progress then return a.progress > b.progress end
    local oa, ob = order[a.species] or math.huge, order[b.species] or math.huge
    if oa ~= ob then return oa < ob end
    if a.score ~= b.score then return a.score > b.score end
    return a.species < b.species
  end)
  return out
end

-- a fixed climb list (mc/plains_targets.lua: { steps = { {result, princess,
-- drone, conditions}, ... } }) -> bfsFrontier's opts.allow / opts.order
function M.climbListOpts(list)
  if not (list and list.steps) then return nil, nil end
  local allow, order = {}, {}
  for i, st in ipairs(list.steps) do
    allow[st.result] = st
    order[st.result] = i
  end
  return allow, order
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

-- PRINCESS SCORE (user, 2026-11-30; tools/traitmax_sim.lua "user/het", tied
-- best over 10k runs per scenario): fertility GG +2 / no fertility-1 allele
-- +1 / a fertility-1 allele 0; species GG +2; any other trait GG +1; and +1
-- for every trait she holds only ONE good copy of (at risk of disappearing
-- from her line). g = normalized genotype over `traits` (good/bad);
-- fert1 = how many fertility-1 alleles she carries (0..2).
function M.princessScore(g, traits, fert1)
  local n = 0
  for _, t in ipairs(traits) do
    local x = g[t] or {}
    local a, b = x.active == "good", x.inactive == "good"
    if t == "fertility" then
      if a and b then n = n + 2 elseif (fert1 or 0) == 0 then n = n + 1 end
    elseif t == "species" then
      if a and b then n = n + 2 end
    elseif a and b then
      n = n + 1
    end
    if a ~= b then n = n + 1 end
  end
  return n
end

-- comparable key of one allele value (species / tolerance come as tables)
local function alleleKey(v)
  if type(v) == "table" then return tostring(v.uid or v.name or v.value or "?") end
  return tostring(v)
end

-- LINE TIEBREAK (tools/traitmax_sim.lua "+line": p99 76-100 -> ~25 rounds):
-- the fraction (0..1) of a drone's alleles on the NON-target chromosomes
-- (not species, not `traits`) that the princess also carries -- the young
-- converge on one genome there too, so the bank stacks. pInd / dInd = raw
-- individuals ({active=, inactive=}).
function M.neutralMatch(pInd, dInd, traits)
  if not (pInd and dInd and pInd.active and dInd.active) then return 0 end
  local skip = { species = true }
  for _, t in ipairs(traits or {}) do skip[t] = true end
  local n, hit = 0, 0
  for k, pv in pairs(pInd.active) do
    local dv = dInd.active[k]
    if not skip[k] and dv ~= nil and type(pv) ~= "function" then
      local p1, p2 = alleleKey(pv), alleleKey((pInd.inactive or {})[k] or pv)
      local d1, d2 = alleleKey(dv), alleleKey((dInd.inactive or {})[k] or dv)
      n = n + 2
      if d1 == p1 or d1 == p2 then hit = hit + 1 end
      if d2 == p1 or d2 == p2 then hit = hit + 1 end
    end
  end
  return n > 0 and hit / n or 0
end

-- fertility-1 alleles of a raw individual (0..2)
function M.fert1Alleles(ind)
  if not (ind and ind.active) then return 0 end
  return ((ind.active.fertility == 1) and 1 or 0) + (((ind.inactive or {}).fertility == 1) and 1 or 0)
end

return M

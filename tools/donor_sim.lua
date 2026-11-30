--[[
  donor_sim.lua -- Monte Carlo of the DONOR phase at the Machinist
  intersection (user, 2026-11-30: "a mutation with competing priorities:
  preserve the fastest worker allele, while also preserving the machinist
  species ... maybe two separate apiaries ... is it overprioritizing one
  over the other causing one to get lost").

    lua tools/donor_sim.lua <scenario> <trials> [cap] [seed]
    lua tools/donor_sim.lua list

  Genetics as tools/traitmax_sim.lua, cut to the two genes that matter here:
  * species (no dominance: the active one is random) and speed (Forestry:
    Slower 0.6 is DOMINANT, Fastest 1.7 recessive -- so a Machinist hybrid
    shows Slower and hides its Fastest copy).
  * A child takes one random allele per gene from each parent. A queen yields
    1 princess + 2 drones (fertility 2 everywhere here).
  * The mutation (Industrious x Imperial -> Machinist) gives a HYBRID: one
    chromosome set is the Machinist template (Machinist, Fastest), the other
    is the parent's (Industrious, Slower).
  * DONE = what the traitmax combine actually needs: a Machinist DONOR BANK
    that carries its allele: >= 1 princess + 16 drones that are pure
    Machinist AND homozygous Fastest.
  * Also reported: when the ROBOT'S CURRENT test first passes (1 pure
    Machinist princess + 16 pure Machinist drones, species only), how often
    that bank holds NO Fastest copy at all ("silent loss": the robot thinks
    the donor is banked, but the allele it was banked for is gone).
  * Failures at the cap: "lost Machinist" / "lost Fastest" (no bee carries
    it any more), "slow".
--]]

local SP, SPD = 1, 2
local M, IND, IMP = "Machinist", "Industrious", "Imperial"
local FAST, SLOWER = 1.7, 0.6
local DOM = { [SPD] = { [0.3] = true, [0.6] = true, [1.0] = false, [1.7] = false } }
local rnd = math.random

local function good(i, v) if i == SP then return v == M else return v == FAST end end
local function bee(sa, va, sb, vb) return { a = { sa, va }, b = { sb or sa, vb or va } } end
local function pure(sp, v) return bee(sp, v, sp, v) end

local function child(p, d)
  local a, b = {}, {}
  for i = 1, 2 do
    local x = (rnd() < 0.5) and p.a[i] or p.b[i]
    local y = (rnd() < 0.5) and d.a[i] or d.b[i]
    local dm = DOM[i]
    local dx, dy = dm and dm[x] or false, dm and dm[y] or false
    if dx and not dy then a[i], b[i] = x, y
    elseif dy and not dx then a[i], b[i] = y, x
    elseif rnd() < 0.5 then a[i], b[i] = x, y else a[i], b[i] = y, x end
  end
  return { a = a, b = b }
end
local function n(g, i) return (good(i, g.a[i]) and 1 or 0) + (good(i, g.b[i]) and 1 or 0) end
local function pureM(g) return n(g, SP) == 2 end
local function target(g) return n(g, SP) == 2 and n(g, SPD) == 2 end

-- ------------------------------------------------------------ strategies
-- each: princess score, drone score (vs the princess), optional per-apiary
-- override (the SPLIT strategies run a different rule in each apiary)
local function speciesP(g) return 10 * n(g, SP) end
local function speciesD(p, d) return n(d, SP) end
local function speedP(g) return 10 * n(g, SPD) end
local function speedD(p, d) return n(d, SPD) end
-- the X traitmax breed (pb_core.princessScore / selectBestDrone, the
-- "Rocky" logic): species GG +2, speed GG +1, +1 per gene with ONE copy (at
-- risk); drone = legacy scoreDrone, species weight 3
local function userP(g)
  local s, v = 0, n(g, SP)
  if v == 2 then s = s + 2 elseif v == 1 then s = s + 1 end
  v = n(g, SPD)
  if v == 2 then s = s + 1 elseif v == 1 then s = s + 1 end
  return s
end
local function scoreD(p, d, w)
  local sc = 0
  for i = 1, 2 do
    local ps, q, x = n(p, i), n(d, i), 0
    if ps == 0 then x = (q == 2 and 4) or (q == 1 and 3) or 0
    elseif ps == 1 then x = (q == 2 and 2) or (q == 1 and 1) or 0
    elseif q == 2 then x = 0.25 end
    sc = sc + x * (w[i] or 1)
  end
  return sc
end
local function combinedD(p, d) return scoreD(p, d, { [SP] = 3, [SPD] = 1 }) end
local function speedFirstD(p, d) return scoreD(p, d, { [SP] = 1, [SPD] = 3 }) end

local S = {
  { name = "current (species only)", rule = { speciesP, speciesD } },
  { name = "current + keep Fastest", rule = { speciesP, speciesD }, keepAllele = true },
  { name = "speed first", rule = { function(g) return speedP(g) + n(g, SP) end, speedFirstD } },
  { name = "combined (Rocky breed)", rule = { userP, combinedD } },
  { name = "combined + keep Fastest", rule = { userP, combinedD }, keepAllele = true },
  { name = "split: species | speed", rules = { { speciesP, speciesD }, { speedP, speedD } } },
  { name = "split: combined | speed", rules = { { userP, combinedD }, { speedP, speedD } } },
  { name = "split + keep Fastest", rules = { { userP, combinedD }, { speedP, speedD } }, keepAllele = true },
}

-- ------------------------------------------------------------ the run
local function count(list, f) local k = 0 for _, g in ipairs(list) do if f(g) then k = k + 1 end end return k end
local function any(lists, i)
  for _, l in ipairs(lists) do for _, g in ipairs(l) do if n(g, i) > 0 then return true end end end
  return false
end

local function run(scn, s, cap)
  local P, D = scn.make()
  local apiaries = scn.apiaries or 2
  local silent -- the robot's species-only test: first pass, and Fastest in that bank?
  for round = 1, cap do
    -- the robot's current "donor banked" test
    if silent == nil and count(P, pureM) >= 1 and count(D, pureM) >= 16 then
      local fast = false
      for _, g in ipairs(P) do if pureM(g) and n(g, SPD) > 0 then fast = true end end
      for _, g in ipairs(D) do if pureM(g) and n(g, SPD) > 0 then fast = true end end
      silent = not fast
    end
    if count(P, target) >= 1 and count(D, target) >= 16 then return true, round, silent end
    if not any({ P, D }, SP) then return false, "lost Machinist", silent end
    if not any({ P, D }, SPD) then return false, "lost Fastest", silent end
    local born = {}
    for k = 1, math.min(apiaries, #P) do
      local rule = s.rules and s.rules[k] or s.rule
      local ps, ds = rule[1], rule[2]
      local bi, bs
      for i, g in ipairs(P) do
        local v = ps(g) + rnd() * 0.01
        if not bs or v > bs then bi, bs = i, v end
      end
      local q = table.remove(P, bi)
      local di, dsc
      for i, d in ipairs(D) do
        local v = ds(q, d) + rnd() * 0.01
        if not dsc or v > dsc then di, dsc = i, v end
      end
      if di then
        local d = table.remove(D, di)
        born[#born + 1] = child(q, d)
        for _ = 1, 2 do D[#D + 1] = child(q, d) end
      else
        born[#born + 1] = q
      end
    end
    for _, g in ipairs(born) do P[#P + 1] = g end
    -- the chests: keep the best 60 drones (the robot's discard: pure /
    -- carriers first); keepAllele = never discard the last Fastest carriers
    if #D > 60 then
      for _, g in ipairs(D) do
        g.k = 2 * n(g, SP) + n(g, SPD) + rnd() * 0.01
        if s.keepAllele and n(g, SPD) > 0 then g.k = g.k + 10 end
      end
      table.sort(D, function(x, y) return x.k > y.k end)
      for i = #D, 61, -1 do D[i] = nil end
    end
    -- princesses: the robot keeps every princess (a few spare ones)
    if #P > 6 then
      for _, g in ipairs(P) do g.k = 2 * n(g, SP) + n(g, SPD) + rnd() * 0.01 end
      table.sort(P, function(x, y) return x.k > y.k end)
      for i = #P, 7, -1 do P[i] = nil end
    end
  end
  return false, "slow", silent
end

-- ------------------------------------------------------------ scenarios
local function rep(k, f) local o = {} for _ = 1, k do o[#o + 1] = f() end return o end
local function join(...) local o = {} for _, l in ipairs({ ... }) do for _, x in ipairs(l) do o[#o + 1] = x end end return o end
local function hybridM() return bee(M, FAST, IND, SLOWER) end
local SCN = {
  -- the mutation just fired: one hybrid Machinist princess + one hybrid
  -- drone; the pen's Industrious / Imperial stock (all Slower)
  fresh = { make = function()
    return join({ hybridM() }, rep(3, function() return pure(IND, SLOWER) end)),
           join({ hybridM() }, rep(16, function() return pure(IND, SLOWER) end),
                rep(16, function() return pure(IMP, SLOWER) end)) end },
  -- ... and the hybrid DRONE is the only other copy: the princess alone
  freshP = { make = function()
    return join({ hybridM() }, rep(3, function() return pure(IND, SLOWER) end)),
           join(rep(16, function() return pure(IND, SLOWER) end), rep(16, function() return pure(IMP, SLOWER) end)) end },
  -- Timmy today: the combine loop already spread Fastest into the
  -- Industrious stock (2 Fastest/Fastest + 2 Fastest/Slower drones)
  timmy = { make = function()
    return join({ hybridM() }, rep(3, function() return pure(IND, SLOWER) end)),
           join({ hybridM() }, rep(2, function() return pure(IND, FAST) end),
                rep(2, function() return bee(IND, SLOWER, IND, FAST) end),
                rep(12, function() return pure(IND, SLOWER) end), rep(16, function() return pure(IMP, SLOWER) end)) end },
}

-- ------------------------------------------------------------ main
local args = { ... }
if args[1] == "list" or not args[1] then
  print("scenarios:") for k in pairs(SCN) do print("  " .. k) end
  print("strategies:") for _, s in ipairs(S) do print("  " .. s.name) end
  return
end
local scn = assert(SCN[args[1]], "unknown scenario " .. tostring(args[1]))
local trials, cap = tonumber(args[2]) or 2000, tonumber(args[3]) or 200
math.randomseed(tonumber(args[4]) or 12345)
local function pctl(t, q) table.sort(t); return t[math.max(1, math.ceil(#t * q))] or 0 end
print(string.format("== %s: %d trials, cap %d rounds", args[1], trials, cap))
print(string.format("  %-26s %7s %6s %5s %8s  %s", "strategy", "ok%", "rounds", "p90", "silent%", "failures"))
for _, s in ipairs(S) do
  local R, ok, fails, sil, silN = {}, 0, {}, 0, 0
  for _ = 1, trials do
    local good, x, silent = run(scn, s, cap)
    if good then ok = ok + 1; R[#R + 1] = x else fails[x] = (fails[x] or 0) + 1 end
    if silent ~= nil then silN = silN + 1; if silent then sil = sil + 1 end end
  end
  local fl = {}
  for k, v in pairs(fails) do fl[#fl + 1] = k .. " x" .. v end
  table.sort(fl)
  print(string.format("  %-26s %6.2f%% %6d %5d %7.1f%%  %s", s.name, 100 * ok / trials, pctl(R, 0.5), pctl(R, 0.9),
    silN > 0 and 100 * sil / silN or 0, table.concat(fl, ", ")))
end

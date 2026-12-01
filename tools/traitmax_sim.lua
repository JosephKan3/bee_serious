--[[
  traitmax_sim.lua -- Monte Carlo of the SPREAD / TRAITMAX breed: putting the
  6-trait perfect line onto species X (user, 2026-11-30: "a better model for
  both rocky and full traitmax onto fully bad princess of another species
  ... prioritize reliability, but time is a factor too").

    lua tools/traitmax_sim.lua <scenario> <trials> [strategy-filter] [cap] [seed]
    lua tools/traitmax_sim.lua list

  Self-contained (fast) re-implementation of the robot's genetics + scoring:
  * Genes: 7 TARGETS (species + fertility, speed, lifespan, nocturnal,
    tolerantFlyer, caveDwelling) + 4 NEUTRALS (temperature / humidity
    tolerance, flowering, territory) that only matter for the CLEAN STACK.
  * A child takes one random allele per gene from each parent; the active one
    is the dominant if exactly one is dominant (Forestry: fertility 1 & 2,
    speed 0.3, lifespan 20 & 30 dominant), else random. Booleans, species
    and neutrals: no dominance (random order) -- an assumption.
  * A queen yields 1 princess + <active fertility> drones; a round lasts the
    longest queen lifespan among the apiaries (time = lifespan points x 1.5,
    GTNH HARD mode).
  * Optional MUTATION stress: per offspring, with probability `mut`, one
    parent slot is replaced by a third species' all-bad template (a Line x X
    recipe firing).
  * DONE = the robot's LINE bank: a princess + 16 drones with ONE identical
    genome on EVERY gene (targets good, neutrals homozygous: what stacks).
  * Failure reasons at the round cap: "lost <gene>" (no bee carries a good
    allele any more), "fert1 trap" (every princess carries fertility 1),
    "no stack" (16+ target-perfect drones, but no identical 16), "slow".
--]]

local unpack = table.unpack or unpack
local TARGETS = { "species", "fertility", "speed", "lifespan", "nocturnal", "tolerantFlyer", "caveDwelling" }
local NEUTRAL = { "temp", "humid", "flowering", "territory" }
local NT, NN = #TARGETS, #NEUTRAL
local NG = NT + NN
local FERT, SPEC = 2, 1 -- gene indices

local DOM = {
  [2] = { [1] = true, [2] = true, [3] = false, [4] = false },          -- fertility
  [3] = { [0.3] = true, [0.6] = true, [1.0] = false, [1.7] = false },  -- speed
  [4] = { [10] = false, [20] = true, [30] = true, [40] = true },        -- lifespan
}
local TARGET -- species name for the current run
local function good(i, v)
  if i == 1 then return v == TARGET
  elseif i == 2 then return v >= 4
  elseif i == 3 then return v >= 1.7
  elseif i == 4 then return v <= 10
  else return v == true end
end

-- templates: values per gene (targets then neutrals)
local function tmpl(sp, fert, speed, life, noc, tf, cave, n)
  return { sp, fert, speed, life, noc, tf, cave, n, n, n, n }
end
local T = {
  LINE = tmpl("Line", 4, 1.7, 10, true, true, true, "L"),     -- the 6-trait perfect line
  X = tmpl("X", 2, 0.3, 20, false, false, false, "X"),        -- a typical fully bad species
  X3 = tmpl("X", 3, 0.3, 20, false, false, false, "X"),       -- ... with high fertility
  M = tmpl("Meadows", 2, 0.3, 20, false, false, false, "M"),  -- a spare (foreign) princess
  R = tmpl("Rocky", 1, 0.3, 30, true, true, true, "R"),       -- Rocky: env traits, fertility 1
  Z = tmpl("Z", 2, 0.3, 20, false, false, false, "Z"),        -- a mutation result
}

local rnd = math.random
local function bee(t)
  local a, b = {}, {}
  for i = 1, NG do a[i], b[i] = t[i], t[i] end
  return { a = a, b = b }
end
local function child(p, d, mut)
  local pa, pb, da, db = p.a, p.b, d.a, d.b
  if mut > 0 and rnd() < mut then
    local z = T.Z
    if rnd() < 0.5 then pa, pb = z, z else da, db = z, z end
  end
  local a, b = {}, {}
  for i = 1, NG do
    local x = (rnd() < 0.5) and pa[i] or pb[i]
    local y = (rnd() < 0.5) and da[i] or db[i]
    -- (`x and a or b` is fine here: no allele value is false-y except the
    -- boolean false, handled by the explicit branches below)
    if i >= 5 and i <= 7 then
      if rnd() < 0.5 then x = pa[i] else x = pb[i] end
      if rnd() < 0.5 then y = da[i] else y = db[i] end
    end
    local dm = DOM[i]
    local dx, dy = dm and dm[x] or false, dm and dm[y] or false
    if dx and not dy then a[i], b[i] = x, y
    elseif dy and not dx then a[i], b[i] = y, x
    elseif rnd() < 0.5 then a[i], b[i] = x, y else a[i], b[i] = y, x end
  end
  return { a = a, b = b }
end

-- per-bee cache: state[i] = 2 GG / 1 Gb / 0 bb over the targets
local function st(g)
  local s = g.s
  if not s then
    s = {}
    for i = 1, NT do s[i] = (good(i, g.a[i]) and 1 or 0) + (good(i, g.b[i]) and 1 or 0) end
    g.s = s
  end
  return s
end
local function fert1(g) return (g.a[FERT] == 1 and 1 or 0) + (g.b[FERT] == 1 and 1 or 0) end
local function perfect(g)
  local s = st(g)
  for i = 1, NT do if s[i] < 2 then return false end end
  return true
end
local function homo(g)
  for i = 1, NG do if g.a[i] ~= g.b[i] then return false end end
  return true
end
local function key(g) -- the stacking identity of a homozygous bee
  local k = {}
  for i = NT + 1, NG do k[#k + 1] = tostring(g.a[i]) end
  return table.concat(k, ",")
end

-- ------------------------------------------------------------ the robot's drone score
-- legacy bee_breeding.scoreDrone, verbatim weights: princess bb: drone GG 4 /
-- Gb 3; princess Gb: GG 2 / Gb 1; princess GG: drone GG 0.5/#traits
local function droneScore(ps, d, w)
  local ds, sc = st(d), 0
  local pres = 0.5 / NT
  for i = 1, NT do
    local p, q, x = ps[i], ds[i], 0
    if p == 0 then x = (q == 2 and 4) or (q == 1 and 3) or 0
    elseif p == 1 then x = (q == 2 and 2) or (q == 1 and 1) or 0
    elseif q == 2 then x = pres end
    sc = sc + x * (w[i] or 1)
  end
  return sc
end

-- ------------------------------------------------------------ princess rules
local CARRIERS = {}   -- drones carrying a good allele, per target gene
local function countCarriers(drones)
  for i = 1, NT do CARRIERS[i] = 0 end
  for _, d in ipairs(drones) do
    local s = st(d)
    for i = 1, NT do if s[i] > 0 then CARRIERS[i] = CARRIERS[i] + 1 end end
  end
end

local PRINCESS = {}
-- the robot's PB loop: purity = # target genes GG
PRINCESS.robot = function(g, s)
  local n, ss = 0, st(g)
  for i = 1, NT do if ss[i] == 2 then n = n + 1 end end
  return n
end
-- the in-game X traitmax breed (269643d): an X-carrier beats any count
PRINCESS.speciesFirst = function(g, s)
  return PRINCESS.robot(g, s) + (st(g)[SPEC] > 0 and 100 or 0)
end
-- the USER's rule (2026-11-30): fertility GG +2 / no fertility-1 allele +1
-- / a fertility-1 allele 0; species GG +2; every other target GG +1; +1 per
-- good allele AT RISK of disappearing (s.risk "scarce": <= s.riskMax drones
-- carry it; "het": she has one copy)
PRINCESS.user = function(g, s)
  local ss, n = st(g), 0
  for i = 1, NT do
    local v = ss[i]
    if i == FERT then
      if v == 2 then n = n + 2 elseif fert1(g) == 0 then n = n + 1 end
    elseif i == SPEC then
      if v == 2 then n = n + 2 end
    elseif v == 2 then
      n = n + 1
    end
    if v == 1 then
      if s.risk == "het" then n = n + (s.riskW or 1)
      elseif s.risk == "scarce" and CARRIERS[i] <= (s.riskMax or 0) then n = n + (s.riskW or 1) end
    end
  end
  return n
end
-- ALLELES: every good allele counts (fixed 2, carried 1), fertility and
-- species double; a fertility-1 allele -2 (s.f1 to change)
PRINCESS.alleles = function(g, s)
  local ss, n = st(g), 0
  for i = 1, NT do
    local w = (i == FERT or i == SPEC) and 2 or 1
    n = n + w * ss[i]
  end
  return n - (s.f1 or 2) * fert1(g)
end

-- neutral convergence: matching alleles between two bees (0..2*NN)
local function neutralMatch(p, d)
  local n = 0
  for i = NT + 1, NG do
    if d.a[i] == p.a[i] or d.a[i] == p.b[i] then n = n + 1 end
    if d.b[i] == p.a[i] or d.b[i] == p.b[i] then n = n + 1 end
  end
  return n
end
local function neutralHomo(g)
  local n = 0
  for i = NT + 1, NG do if g.a[i] == g.b[i] then n = n + 1 end end
  return n
end

-- ------------------------------------------------------------ drone rules
local function pickDrone(p, drones, s)
  local ps = st(p)
  local w = { [SPEC] = s.speciesW or 3, [FERT] = s.fertW or 3 }
  local pool = drones
  -- RESCUE: pure target-species drones held back (g.rescue); used only when
  -- the princess has LOST the species and no other drone carries it
  if s.rescue then
    local normal, rescue, carrier = {}, {}, false
    for _, d in ipairs(drones) do
      if d.rescue then rescue[#rescue + 1] = d
      else normal[#normal + 1] = d; if st(d)[SPEC] > 0 then carrier = true end end
    end
    if ps[SPEC] == 0 and not carrier and #rescue > 0 then pool = rescue else pool = normal end
    if #pool == 0 then pool = drones end
  end
  if s.secure then
    -- SECURE: the princess holds ONE copy of a good allele that few drones
    -- carry: only drones that carry it too (keeps it in her offspring)
    for i = 1, NT do
      if ps[i] == 1 and CARRIERS[i] <= (s.secureMax or 3) then
        local f = {}
        for _, d in ipairs(pool) do if st(d)[i] > 0 then f[#f + 1] = d end end
        if #f > 0 then pool = f end
      end
    end
  end
  -- SEED (the robot's xTraitmax rule): a princess WITHOUT the species gets
  -- only species-carrying drones (else the cross can't move toward X)
  if s.seed and ps[SPEC] == 0 then
    local f = {}
    for _, d in ipairs(pool) do if st(d)[SPEC] > 0 then f[#f + 1] = d end end
    if #f > 0 then pool = f end
  end
  -- KEEP-LAST: never spend the last <= s.keepLast species carriers on a
  -- princess that already carries the species (they are the insurance)
  if s.keepLast and ps[SPEC] > 0 and CARRIERS[SPEC] <= s.keepLast then
    local f = {}
    for _, d in ipairs(pool) do if st(d)[SPEC] == 0 then f[#f + 1] = d end end
    if #f > 0 then pool = f end
  end
  -- FERTILE CARRIER: a fertility-1 queen carrying a scarce species gets the
  -- most fertile drone first (bigger litters spread her species copy)
  if s.fertCarrier and ps[SPEC] == 1 and p.a[FERT] == 1 then
    w[FERT] = s.fertCarrier
  end
  local best, bs
  for idx, d in ipairs(pool) do
    local sc = droneScore(ps, d, w) - (s.penalty or 0.5) * fert1(d)
    if s.line then sc = sc + (s.lineW or 0.05) * neutralMatch(p, d) end
    if not bs or sc > bs or (sc == bs and rnd() < 0.5) then best, bs = d, sc end
  end
  for i, d in ipairs(drones) do if d == best then table.remove(drones, i); break end end
  return best
end

-- drone pool cap (the robot's chests): keep the most useful
local lineLike
local function keepScore(g, s)
  if g.rescue then return 1e9 end
  local ss, n = st(g), 0
  for i = 1, NT do
    local v = ss[i]
    if s.rarePrune and v > 0 and CARRIERS[i] <= 8 then n = n + 10 * v else n = n + v end
  end
  if s.line then n = n + 0.01 * neutralHomo(g) end
  if s.wiki then n = n + 20 * (ss[SPEC] > 0 and 1 or 0) + 0.01 * lineLike(g) end
  return n - 0.5 * fert1(g)
end

-- ------------------------------------------------------------ the GTNH wiki method
-- (user, 2026-12-01: "Let's not re-invent the wheel"): a pure STARTER
-- princess (every non-species target GG, no X) x the X-carrier drone missing
-- the fewest stats (species is just another trait); a used princess that
-- carries X x pure starter drones (repairs her, spreads X into her litter)
-- until X is gone; a princess without X x starter drones (recycle) until she
-- is a starter again; het x het once a princess is perfect but for species.
local function missing(g) -- 10 per target with no good copy, 1 per single copy
  local ss, n = st(g), 0
  for i = 1, NT do n = n + (ss[i] == 0 and 10 or ss[i] == 1 and 1 or 0) end
  return n
end
lineLike = function(g) -- alleles equal to the starter's (all genes)
  local n = 0
  for i = 1, NG do
    if g.a[i] == T.LINE[i] then n = n + 1 end
    if g.b[i] == T.LINE[i] then n = n + 1 end
  end
  return n
end
local function restPerfect(g) -- every target but species GG
  local ss = st(g)
  for i = 1, NT do if i ~= SPEC and ss[i] < 2 then return false end end
  return true
end
local function takeBest(drones, ok, score)
  local best, bs, bi
  for idx, d in ipairs(drones) do
    if ok(d) then
      local sc = score(d) + idx * 1e-6 -- ties: the newest drone (the "latest offspring")
      if not bs or sc > bs then best, bs, bi = d, sc, idx end
    end
  end
  if bi then table.remove(drones, bi) end
  return best
end
local function wikiPairs(princesses, drones, apiaries, s)
  local function carrier(g) return st(g)[SPEC] > 0 end
  local function noX(d) return st(d)[SPEC] == 0 end
  local function toStarter(d) return lineLike(d) + 0.01 * (d.a[FERT] + d.b[FERT]) end
  local function fewest(d) return -missing(d) + 0.01 * lineLike(d) end
  local cls = {}
  for _, p in ipairs(princesses) do
    local c
    if carrier(p) and restPerfect(p) then c = st(p)[SPEC] == 2 and 1 or 2 -- finish / het x het
    elseif not carrier(p) and restPerfect(p) and (not s.lineStarter or lineLike(p) == 2 * NG) then
      c = 3                                                               -- starter
    elseif carrier(p) then c = 4                                          -- carrier x starter drones
    else c = 5 end                                                        -- recycle
    p.wc = c + rnd() * 0.01
  end
  table.sort(princesses, function(x, y) return x.wc < y.wc end)
  local pairs_, used = {}, {}
  for _, p in ipairs(princesses) do
    if #pairs_ >= apiaries then break end
    local c, d = math.floor(p.wc), nil
    if c == 1 then
      d = takeBest(drones, function(x) return st(x)[SPEC] == 2 and restPerfect(x) end,
        function(x) return neutralMatch(p, x) + 0.1 * neutralHomo(x) end)
        or takeBest(drones, function(x) return carrier(x) and restPerfect(x) end,
          function(x) return neutralMatch(p, x) end)
        or takeBest(drones, carrier, fewest)
    elseif c == 2 then
      d = takeBest(drones, function(x) return carrier(x) and restPerfect(x) end,
        function(x) return st(x)[SPEC] * 10 + neutralMatch(p, x) end)
        or takeBest(drones, carrier, fewest)
    elseif c == 3 then
      d = takeBest(drones, carrier, fewest)
    else
      d = takeBest(drones, noX, toStarter)
    end
    if d then pairs_[#pairs_ + 1] = { p, d }; used[p] = true end
  end
  for i = #princesses, 1, -1 do if used[princesses[i]] then table.remove(princesses, i) end end
  return pairs_
end

-- ------------------------------------------------------------ the run
local function done(princesses, drones)
  for _, p in ipairs(princesses) do
    if perfect(p) and homo(p) then
      local k, n = key(p), 0
      for _, d in ipairs(drones) do
        if perfect(d) and homo(d) and key(d) == k then n = n + 1; if n >= 16 then return true end end
      end
    end
  end
  return false
end

local function why(princesses, drones)
  local all = {}
  for _, g in ipairs(princesses) do all[#all + 1] = g end
  for _, g in ipairs(drones) do all[#all + 1] = g end
  for i = 1, NT do
    local any = false
    for _, g in ipairs(all) do if st(g)[i] > 0 then any = true; break end end
    if not any then return "lost " .. TARGETS[i] end
  end
  local trap = true
  for _, p in ipairs(princesses) do if fert1(p) == 0 then trap = false end end
  if trap then return "fert1 trap" end
  local nperf = 0
  for _, d in ipairs(drones) do if perfect(d) then nperf = nperf + 1 end end
  if nperf >= 16 then return "no stack" end
  return "slow"
end

local lostAt -- where the last species allele vanished (diagnostics)
local function run(scn, s, cap)
  lostAt = nil
  TARGET = scn.target
  local princesses, drones = scn.make()
  for _ = 1, (s.starters or 0) do princesses[#princesses + 1] = bee(T.LINE) end
  local apiaries = s.apiaries or scn.apiaries or 2
  local mut = s.mut or 0
  local rounds, time, crosses = 0, 0, 0
  local own = {}  -- apiary -> its offspring princess (keepOwn)
  while not done(princesses, drones) do
    rounds = rounds + 1
    if rounds > cap or (lostAt and s.stopOnLoss ~= false) then
      local w = why(princesses, drones)
      if lostAt and w:find("^lost species") then w = "lost species " .. (lostAt:gsub("@r%d+", "")) end
      if os.getenv("LOSSLOG") and lostAt then io.stderr:write(lostAt, string.char(10)) end
      return false, rounds, time, w
    end
    countCarriers(drones)
    local P = PRINCESS[s.pick or "robot"]
    for _, g in ipairs(princesses) do g.ps = P(g, s) + rnd() * 0.01 end
    table.sort(princesses, function(x, y) return x.ps > y.ps end)
    local longest, born = 0, {}
    if s.wiki then
      for _, pr in ipairs(wikiPairs(princesses, drones, apiaries, s)) do
        local q, d = pr[1], pr[2]
        crosses = crosses + 1
        born[#born + 1] = child(q, d, mut)
        for _ = 1, q.a[FERT] do drones[#drones + 1] = child(q, d, mut) end
        if q.a[4] > longest then longest = q.a[4] end
      end
    end
    for k = 1, s.wiki and 0 or math.min(apiaries, #princesses) do
      local q
      if s.keepOwn and own[k] then
        for i, g in ipairs(princesses) do if g == own[k] then q = table.remove(princesses, i); break end end
      end
      q = q or table.remove(princesses, 1)
      local d = #drones > 0 and pickDrone(q, drones, s) or nil
      if d then
        crosses = crosses + 1
        local litter = q.a[FERT]
        local np = child(q, d, mut)
        born[#born + 1] = np
        own[k] = np
        for _ = 1, litter do drones[#drones + 1] = child(q, d, mut) end
        local life = q.a[4]
        if life > longest then longest = life end
      else
        born[#born + 1] = q
      end
    end
    for _, g in ipairs(born) do princesses[#princesses + 1] = g end
    time = time + longest * 1.5
    local function spCarriers()
      local n = 0
      for _, g in ipairs(princesses) do if st(g)[SPEC] > 0 then n = n + 1 end end
      for _, g in ipairs(drones) do if st(g)[SPEC] > 0 then n = n + 1 end end
      return n
    end
    if not lostAt and spCarriers() == 0 then lostAt = "cross@r" .. rounds end
    local capD = s.capDrones or 120
    if #drones > capD then
      for _, g in ipairs(drones) do g.ks = keepScore(g, s) + rnd() * 0.001 end
      table.sort(drones, function(x, y) return x.ks > y.ks end)
      for i = #drones, capD + 1, -1 do drones[i] = nil end
      if not lostAt and spCarriers() == 0 then lostAt = "prune@r" .. rounds end
    end
  end
  return true, rounds, time, crosses
end

-- ------------------------------------------------------------ scenarios
local function rep(n, t) local o = {} for _ = 1, n do o[#o + 1] = bee(t) end return o end
local function join(...) local o = {} for _, l in ipairs({ ... }) do for _, x in ipairs(l) do o[#o + 1] = x end end return o end
local SCN = {
  -- the perfect line onto a fully bad SPARE X PRINCESS (+2 surplus X drones)
  spreadX = { target = "X", make = function() return rep(1, T.X), join(rep(20, T.LINE), rep(2, T.X)) end },
  -- ... with NO spare X drone: X only from the princess
  spreadX0 = { target = "X", make = function() return rep(1, T.X), rep(20, T.LINE) end },
  -- onto a FOREIGN fully bad princess (Meadows): X only from 2 X drones
  foreignX = { target = "X", make = function() return rep(2, T.M), join(rep(20, T.LINE), rep(2, T.X)) end },
  -- ... X from ONE drone only (the tight in-game case)
  foreignX1 = { target = "X", make = function() return rep(2, T.M), join(rep(20, T.LINE), rep(1, T.X)) end },
  -- WITH RESCUE DRONES (env RESCUE=n, default 2: pure target drones the
  -- rescue rule holds back; in-game: Rocky's bank drones, spendable to 1)
  rockyPR = { target = "Rocky", make = function()
    local d = rep(20, T.LINE)
    for _ = 1, tonumber(os.getenv("RESCUE") or 2) do local r = bee(T.R); r.rescue = true; d[#d + 1] = r end
    return join(rep(1, T.R), rep(4, T.M)), d end },
  rockyFR = { target = "Rocky", make = function()
    local d = rep(20, T.LINE)
    for _ = 1, tonumber(os.getenv("RESCUE") or 2) do local r = bee(T.R); r.rescue = true; d[#d + 1] = r end
    return rep(2, T.M), d end },
  spreadXR = { target = "X", make = function()
    local d = rep(20, T.LINE)
    for _ = 1, tonumber(os.getenv("RESCUE") or 2) do local r = bee(T.X); r.rescue = true; d[#d + 1] = r end
    return join(rep(1, T.X), rep(4, T.M)), d end },
  -- Rocky princess + 4 spare foreign princesses (the realistic pen)
  rockyPM = { target = "Rocky", make = function() return join(rep(1, T.R), rep(4, T.M)), rep(20, T.LINE) end },
  -- ... and the tight X case with spare foreign princesses
  spreadX0M = { target = "X", make = function() return join(rep(1, T.X), rep(4, T.M)), rep(20, T.LINE) end },
  -- Rocky: a spare Rocky PRINCESS (fertility 1), no spare Rocky drone
  rockyP = { target = "Rocky", make = function() return rep(1, T.R), rep(20, T.LINE) end },
  -- Rocky onto foreign princesses: ONE Rocky drone (Bobby's from-scratch stock)
  rockyF1 = { target = "Rocky", make = function() return rep(2, T.M), join(rep(20, T.LINE), rep(1, T.R)) end },
}

-- ------------------------------------------------------------ strategies
local S = {}
local function add(name, t) t.name = name; S[#S + 1] = t end
local PICK = {
  { "robot", { pick = "robot" } },
  { "speciesFirst", { pick = "speciesFirst" } },
  { "user/none", { pick = "user" } },
  { "user/scarce0", { pick = "user", risk = "scarce", riskMax = 0 } },
  { "user/het", { pick = "user", risk = "het" } },
  { "alleles", { pick = "alleles" } },
}
local DRONE = {
  { "", {} },
  { " +line", { line = true } },
  { " +line+seed", { line = true, seed = true } },
  { " +line+keep1", { line = true, keepLast = 1 } },
  { " +line+fertC", { line = true, fertCarrier = 10 } },
  { " +line+seed+keep1+fertC", { line = true, seed = true, keepLast = 1, fertCarrier = 10 } },
  { " +line+seed+keep2+fertC", { line = true, seed = true, keepLast = 2, fertCarrier = 10 } },
  { " +secure+line", { secure = true, line = true } },
}
DRONE[#DRONE + 1] = { " +line+rescue", { line = true, rescue = true } }
DRONE[#DRONE + 1] = { " +line+rescue+fertC", { line = true, rescue = true, fertCarrier = 10 } }
add("wiki", { wiki = true })
add("wiki/line", { wiki = true, lineStarter = true })
for _, dr in ipairs(DRONE) do
  for _, pk in ipairs(PICK) do
    local t = {}
    for k, x in pairs(pk[2]) do t[k] = x end
    for k, x in pairs(dr[2]) do t[k] = x end
    add(pk[1] .. dr[1], t)
  end
end

-- ------------------------------------------------------------ main
local args = { ... }
if args[1] == "list" or not args[1] then
  print("scenarios:")
  for k in pairs(SCN) do print("  " .. k) end
  print("strategies:")
  for _, s in ipairs(S) do print("  " .. s.name) end
  return
end
local scn = assert(SCN[args[1]], "unknown scenario " .. tostring(args[1]))
local trials = tonumber(args[2]) or 200
local filter = args[3]
local cap = tonumber(args[4]) or 300
math.randomseed(tonumber(args[5]) or 12345)
local extra = {}
for i = 6, #args do
  local k, v = args[i]:match("^(%w+)=(.+)$")
  if k then extra[k] = tonumber(v) or (v == "true" and true) or v end
end

local function pctl(t, q) table.sort(t); return t[math.max(1, math.ceil(#t * q))] or 0 end
print(string.format("== %s: %d trials, cap %d rounds%s", args[1], trials, cap,
  next(extra) and (" (" .. (args[6] or "") .. " ...)") or ""))
print(string.format("  %-28s %7s %6s %5s %5s %7s %6s  %s", "strategy", "ok%", "rounds", "p90", "p99", "time", "cross",
  "failures"))
for _, s0 in ipairs(S) do
  local want = not filter or filter == "all"
  if not want and filter:find("|", 1, true) then
    for n in filter:gmatch("[^|]+") do if n == s0.name then want = true end end
  elseif not want then
    want = s0.name:find(filter, 1, true) == 1
  end
  if want then
    local s = {}
    for k, v in pairs(s0) do s[k] = v end
    for k, v in pairs(extra) do s[k] = v end
    local R, TT, C, ok, fails = {}, {}, {}, 0, {}
    for _ = 1, trials do
      local good, rounds, time, x = run(scn, s, cap)
      if good then ok = ok + 1; R[#R + 1] = rounds; TT[#TT + 1] = time; C[#C + 1] = x
      else fails[x] = (fails[x] or 0) + 1 end
    end
    local fl = {}
    for k, v in pairs(fails) do fl[#fl + 1] = k .. " x" .. v end
    table.sort(fl)
    print(string.format("  %-28s %6.2f%% %6d %5d %5d %7d %6d  %s", s.name, 100 * ok / trials, pctl(R, 0.5),
      pctl(R, 0.9), pctl(R, 0.99), pctl(TT, 0.5), pctl(C, 0.5), table.concat(fl, ", ")))
    io.stdout:flush()
  end
end

--[[
  strategy_sim.lua -- Monte Carlo comparison of TRAITMAX STRATEGIES (user,
  2026-11-29: "staged vs combined", "weigh infertility extremely low").

    lua tools/strategy_sim.lua [trials]          (from the repo root)

  Genetics (Forestry, 1.7.10): each chromosome of a child takes one random
  allele from each parent; the EXPRESSED (active) one is the dominant allele
  if exactly one is dominant, else a random one of the two. Real dominance
  for fertility / speed / lifespan (table DOM below); booleans have none.
  A queen gives 1 princess + <active fertility> drones; a cycle lasts the
  queen's active lifespan (time units = lifespan points). Mutations are off
  (species doesn't matter for the perfect bee).

  Selection = the robot's own: drone = bee_breeding.selectBestDrone with the
  strategy's trait weights (+ an optional penalty); princess = the best
  spendable one. 2 apiaries. Goal = 1 princess + 16 drones homozygous good on
  every target trait (the 1/16 traitmax bank).
--]]
package.path = "./legacy/?.lua;./?.lua;" .. package.path
local BB = require("bee_breeding")
local Cfg = require("bee_trait_config")
Cfg.targets.speed = { kind = "atLeast", target = 1.7 }

local CORE = { "fertility", "speed", "lifespan" }
local ENV = { "nocturnal", "tolerantFlyer", "caveDwelling" }
local ALL = { "fertility", "speed", "lifespan", "nocturnal", "tolerantFlyer", "caveDwelling" }
local GENES = { "species", "fertility", "speed", "lifespan", "nocturnal", "tolerantFlyer", "caveDwelling" }

-- Forestry allele dominance (true = dominant)
local DOM = {
  fertility = { [1] = true, [2] = true, [3] = false, [4] = false },
  speed = { [0.3] = true, [0.6] = true, [0.8] = true, [1.0] = false, [1.2] = true, [1.4] = false, [1.7] = false },
  lifespan = { [10] = false, [20] = true, [30] = true, [35] = true, [40] = true, [45] = false, [50] = false,
               [60] = true, [70] = false },
}
local function dominant(t, v) return DOM[t] ~= nil and DOM[t][v] == true end

local function genome(vals) -- homozygous
  local a, i = {}, {}
  for _, t in ipairs(GENES) do a[t], i[t] = vals[t], vals[t] end
  return { active = a, inactive = i }
end
local BASE = { species = "Base", fertility = 2, speed = 0.3, lifespan = 40, nocturnal = false, tolerantFlyer = false, caveDwelling = false }
local function with(over)
  local v = {}
  for k, x in pairs(BASE) do v[k] = x end
  for k, x in pairs(over or {}) do v[k] = x end
  return genome(v)
end
local LINE = { species = "Line", fertility = 4, speed = 1.7, lifespan = 10 }  -- core traitmax
local LINE6 = { species = "Line", fertility = 4, speed = 1.7, lifespan = 10, nocturnal = true, tolerantFlyer = true,
                caveDwelling = true }                                       -- the 6-trait perfect line
local ROCKY = { species = "Rocky", fertility = 1, speed = 0.3, lifespan = 30, nocturnal = true, tolerantFlyer = true, caveDwelling = true }

local function child(p, d)
  local c = { active = {}, inactive = {} }
  for _, t in ipairs(GENES) do
    -- (no `x and a or b` here: an allele can be `false`)
    local a, b
    if math.random() < 0.5 then a = p.active[t] else a = p.inactive[t] end
    if math.random() < 0.5 then b = d.active[t] else b = d.inactive[t] end
    local da, db = dominant(t, a), dominant(t, b)
    local first, second
    if da and not db then first, second = a, b
    elseif db and not da then first, second = b, a
    elseif math.random() < 0.5 then first, second = a, b else first, second = b, a end
    c.active[t], c.inactive[t] = first, second
  end
  return c
end

local TARGET = nil -- species target for "species" in the trait list (rocky scenario)
local function geno(traits, g)
  local key = table.concat(traits, ",") .. tostring(TARGET)
  if g._k ~= key then g._ge, g._k = Cfg.normalizeGenotype(traits, g.active, g.inactive, TARGET), key end
  return g._ge
end
local function perfect(traits, g) return BB.isPurebred(traits, geno(traits, g)) end

-- copies of a fertility-1 allele (0..2)
local function infertile(g) return (g.active.fertility == 1 and 1 or 0) + (g.inactive.fertility == 1 and 1 or 0) end

-- drones carrying a good allele, per trait (recomputed each round: the
-- "at risk" bonus of the user's princess score)
local CARRIERS = {}
local function countCarriers(traits, drones)
  CARRIERS = {}
  for _, d in ipairs(drones) do
    local ge = geno(traits, d)
    for _, t in ipairs(traits) do
      if ge[t].active == "good" or ge[t].inactive == "good" then CARRIERS[t] = (CARRIERS[t] or 0) + 1 end
    end
  end
end

local function princessScore(traits, g, s)
  local n = 0
  local ge = geno(traits, g)
  for _, t in ipairs(traits) do
    local x = ge[t]
    if s.pick == "alleles" then
      local w = (t == "fertility") and (s.fertW or 3) or 1
      n = n + w * ((x.active == "good" and 1 or 0) + (x.inactive == "good" and 1 or 0))
    else -- the robot: purity = traits fixed GG
      if x.active == "good" and x.inactive == "good" then n = n + 1 end
    end
  end
  if s.pick == "user" then
    -- user, 2026-11-30: fertility GG +2 / no fertility-1 allele +1 / a
    -- fertility-1 allele 0; species GG +2; any other trait GG +1; and +1 per
    -- good allele AT RISK of disappearing (s.risk: "scarce" = at most
    -- s.riskMax spendable drones still carry it; "het" = she has one copy)
    n = 0
    for _, t in ipairs(traits) do
      local x = ge[t]
      local fixed = x.active == "good" and x.inactive == "good"
      local has = x.active == "good" or x.inactive == "good"
      if t == "fertility" then
        if fixed then n = n + 2 elseif infertile(g) == 0 then n = n + 1 end
      elseif t == "species" then
        if fixed then n = n + 2 end
      elseif fixed then
        n = n + 1
      end
      if s.risk == "het" and has and not fixed then n = n + 1
      elseif s.risk == "scarce" and has and (CARRIERS[t] or 0) <= (s.riskMax or 0) then n = n + 1 end
    end
  elseif s.speciesFirst then
    -- the in-game X traitmax breed (269643d): an X-carrier beats any count
    local x = ge.species
    if x and (x.active == "good" or x.inactive == "good") then n = n + 100 end
  end
  if s.pFert then n = n + 0.1 * (g.active.fertility or 0) end
  n = n + math.random() * 0.01 -- ties: random
  if s.pPenalty then n = n - s.pPenalty * infertile(g) end
  if s.activeFertMin and (g.active.fertility or 0) < s.activeFertMin then n = n - 1000 end
  return n
end

local function keepScore(traits, g) -- good alleles over the trait list (keeps carriers)
  local n, ge = 0, geno(traits, g)
  for _, t in ipairs(traits) do
    n = n + (ge[t].active == "good" and 1 or 0) + (ge[t].inactive == "good" and 1 or 0)
  end
  return n
end
local function pickDrone(traits, pg, drones, s)
  local pool = {}
  for i, d in ipairs(drones) do pool[#pool + 1] = { id = i, genotype = geno(traits, d) } end
  if #pool == 0 then return nil end
  local endgame = BB.isPhenotypicallyPerfect(traits, geno(traits, pg))
  if not s.penalty then
    local best = BB.selectBestDrone(traits, geno(traits, pg), pool, endgame,
      { fertility = s.fertW or 3, species = s.speciesW or 1 })
    return best and best.id
  end
  -- BB score minus the infertility penalty per fertility-1 allele
  local bi, bs
  for _, e in ipairs(pool) do
    local sc = BB.scoreDrone(traits, geno(traits, pg), e, endgame, { fertility = s.fertW or 3, species = s.speciesW or 1 })
      - s.penalty * infertile(drones[e.id])
    if not bs or sc > bs then bi, bs = e.id, sc end
  end
  return bi
end

local function done(traits, princesses, drones, need)
  local p = false
  for _, g in ipairs(princesses) do if perfect(traits, g) then p = true; break end end
  if not p then return false end
  local n = 0
  for _, g in ipairs(drones) do if perfect(traits, g) then n = n + 1 end end
  return n >= need
end

-- one run: phases = list of { traits=, addDrones=fn() -> list, addPrincesses=fn() -> list }
local function run(scn, s, maxRounds)
  TARGET = s.target
  local princesses, drones = scn.princesses(), scn.drones()
  local time, rounds, crosses, minFert, lowQ = 0, 0, 0, 99, 0
  local defaultTraits = s.target and { "species", table.unpack(ALL) } or ALL
  for pi, phase in ipairs(s.phases or { { traits = defaultTraits } }) do
    local traits = phase.traits
    if phase.add then
      local ap, ad = phase.add()
      for _, g in ipairs(ap or {}) do princesses[#princesses + 1] = g end
      for _, g in ipairs(ad or {}) do drones[#drones + 1] = g end
    end
    while not done(traits, princesses, drones, phase.need or 16) do
      rounds = rounds + 1
      if rounds > maxRounds then
        -- why: a target allele gone from every bee = LOST (unrecoverable
        -- without a donor bank); else still possible, just SLOW
        local all = {}
        for _, g in ipairs(princesses) do all[#all + 1] = g end
        for _, g in ipairs(drones) do all[#all + 1] = g end
        for _, t in ipairs(traits) do
          local any = false
          for _, g in ipairs(all) do
            local x = geno(traits, g)[t]
            if x.active == "good" or x.inactive == "good" then any = true; break end
          end
          if not any then return nil, rounds, time, "lost " .. t end
        end
        local fert1 = true
        for _, g in ipairs(princesses) do if (g.active.fertility or 1) > 1 then fert1 = false end end
        return nil, rounds, time, fert1 and "fert-1 princesses" or "slow"
      end
      -- the two best princesses go into the two apiaries
      countCarriers(traits, drones)
      for _, g in ipairs(princesses) do g._ps = princessScore(traits, g, s) end
      table.sort(princesses, function(a, b) return a._ps > b._ps end)
      local roundTime = 0
      local nextP = {}
      for k = 1, math.min(2, #princesses) do
        local q = table.remove(princesses, 1)
        local di = pickDrone(traits, q, drones, s)
        if di then
          local d = table.remove(drones, di)
          crosses = crosses + 1
          local litter = q.active.fertility or 1
          if litter < minFert then minFert = litter end
          if litter <= 1 then lowQ = lowQ + 1 end
          nextP[#nextP + 1] = child(q, d)
          for _ = 1, litter do drones[#drones + 1] = child(q, d) end
          roundTime = math.max(roundTime, q.active.lifespan or 40)
        else
          nextP[#nextP + 1] = q
        end
      end
      for _, g in ipairs(nextP) do princesses[#princesses + 1] = g end
      time = time + roundTime
      if os.getenv("SIMDEBUG") then
        local best = princesses[1]
        local env, perf = 0, 0
        for _, g in ipairs(drones) do
          if g.active.nocturnal or g.inactive.nocturnal then env = env + 1 end
          if perfect(traits, g) then perf = perf + 1 end
        end
        io.write(string.format("r%d P=%d D=%d envD=%d perfD=%d | bestP fert %s/%s noc %s/%s score %.1f" .. string.char(10), rounds,
          #princesses, #drones, env, perf, tostring(best.active.fertility), tostring(best.inactive.fertility),
          tostring(best.active.nocturnal), tostring(best.inactive.nocturnal), princessScore(traits, best, s)))
      end
      -- keep the drone pool bounded like the robot's surplus cap (best first)
      if #drones > 120 then
        for _, g in ipairs(drones) do
          g._ps = (s.prune == "alleles") and keepScore(traits, g) or princessScore(traits, g, s)
        end
        table.sort(drones, function(a, b) return a._ps > b._ps end)
        for i = #drones, 121, -1 do drones[i] = nil end
      end
    end
  end
  return true, rounds, time, crosses, lowQ
end

-- ------------------------------------------------------------ scenarios
local function rep(n, f) local t = {} for _ = 1, n do t[#t + 1] = f() end return t end
local SCN = {
  -- the pen today: a core-traitmax line + spare princesses, Rocky's SPARE
  -- princess is the only Rocky bee that may be spent (its 16 drones are its bank)
  pen = {
    princesses = function()
      local p = rep(2, function() return with(LINE) end)      -- spare core-traitmax princesses
      p[#p + 1] = with(ROCKY)                                    -- the spare Rocky princess
      return p
    end,
    drones = function() return rep(20, function() return with(LINE) end) end,
  },
  -- from scratch: one donor per trait (8 surplus drones each) + 4 base princesses
  scratch = {
    princesses = function() return rep(4, function() return with() end) end,
    drones = function()
      local d = {}
      for _ = 1, 8 do
        d[#d + 1] = with({ fertility = 4 }); d[#d + 1] = with({ speed = 1.7 })
        d[#d + 1] = with({ lifespan = 10 })
      end
      return d
    end,
  },
}
SCN.rocky = {
  -- spread onto Rocky: the 6-trait line exists; 2 spare princesses; Rocky's
  -- bank (princess + 16 drones) is reserve, but 4 surplus Rocky drones may be spent
  princesses = function() return rep(2, function() return with() end) end,
  drones = function()
    local d = rep(20, function() return with(LINE6) end)
    for _ = 1, 4 do d[#d + 1] = with(ROCKY) end
    return d
  end,
}
-- the TIGHT Rocky case (in-game reality / Bobby from scratch): only ONE
-- Rocky drone may be spent (no spare Rocky princess either)
SCN.rocky1 = {
  princesses = SCN.rocky.princesses,
  drones = function()
    local d = rep(20, function() return with(LINE6) end)
    d[#d + 1] = with(ROCKY)
    return d
  end,
}
local ROCKY_IN = function() return { with(ROCKY) }, {} end -- staged: Rocky's spare princess joins later

-- princess rules compared in EVERY scenario (user, 2026-11-30)
local PICKS = {
  { tag = "robot purity", s = {} },
  { tag = "robot purity + species first", s = { speciesFirst = true } },
  { tag = "USER, risk = no drone carries", s = { pick = "user", risk = "scarce", riskMax = 0 } },
  { tag = "USER, risk = <=2 drones carry", s = { pick = "user", risk = "scarce", riskMax = 2 } },
  { tag = "USER, risk = one copy (het)", s = { pick = "user", risk = "het" } },
  { tag = "USER, no risk bonus", s = { pick = "user" } },
}
-- the drone side stays the robot's (selectBestDrone, fertility x3, -0.5 per
-- fertility-1 allele, carriers kept in the prune)
local BASE_S = {
  pen = { fertW = 3, prune = "alleles", penalty = 0.5 },
  scratch = { fertW = 3, prune = "alleles", penalty = 0.5, phases = { { traits = ALL, add = ROCKY_IN } } },
  rocky = { fertW = 3, speciesW = 3, prune = "alleles", penalty = 0.5, target = "Rocky" },
  rocky1 = { fertW = 3, speciesW = 3, prune = "alleles", penalty = 0.5, target = "Rocky" },
}
local STRATS = {}
for key, base in pairs(BASE_S) do
  STRATS[key] = {}
  for _, pk in ipairs(PICKS) do
    local st = { name = pk.tag }
    for k, v in pairs(base) do st[k] = v end
    for k, v in pairs(pk.s) do st[k] = v end
    STRATS[key][#STRATS[key] + 1] = st
  end
end

local trials = tonumber(arg and arg[1]) or 200
CAP = tonumber(arg and arg[2]) or 400
if os.getenv("SIMDEBUG") then
  math.randomseed(1)
  print(run(SCN.pen, STRATS.pen[tonumber(os.getenv('SIMDEBUG'))] or STRATS.pen[1], 200))
  os.exit(0)
end
math.randomseed(12345)
local function median(t) table.sort(t); return t[math.ceil(#t / 2)] end
local function pct(t, q) table.sort(t); return t[math.max(1, math.ceil(#t * q))] end
for _, key in ipairs({ "pen", "scratch", "rocky", "rocky1" }) do
  print(string.format("\n== scenario '%s' (%d trials, cap 400 rounds, 2 apiaries)", key, trials))
  print(string.format("  %-44s %6s %8s %8s %8s %7s %8s", "strategy", "ok%", "rounds", "p90", "time", "crosses",
    "fert1Q"))
  for _, s in ipairs(STRATS[key]) do
    local R, T, C, ok, low, why = {}, {}, {}, 0, 0, {}
    for _ = 1, trials do
      local good, rounds, time, crosses, minFert = run(SCN[key], s, CAP)
      if good then
        ok = ok + 1; R[#R + 1] = rounds; T[#T + 1] = time; C[#C + 1] = crosses
        low = low + minFert
      else
        why[crosses] = (why[crosses] or 0) + 1 -- 4th return = the reason
      end
    end
    local wl = {}
    for k, v in pairs(why) do wl[#wl + 1] = k .. " x" .. v end
    table.sort(wl)
    local whyS = #wl > 0 and ("  fails: " .. table.concat(wl, ", ")) or ""
    if ok > 0 then
      print(string.format("  %-34s %5.1f%% %7d %6d %6d %7d %7d %6.1f%s", s.name, 100 * ok / trials, median(R),
        pct(R, 0.9), pct(R, 0.99), median(T), median(C), low / ok, whyS))
    else
      print(string.format("  %-34s %5.1f%%   (never finished)%s", s.name, 0, whyS))
    end
  end
end
print("\nrounds/time = medians; time = summed queen lifespans (Forestry lifespan points);"
  .. " fert1Q = mean crosses run by a fertility-1 queen (1 drone per cycle)")

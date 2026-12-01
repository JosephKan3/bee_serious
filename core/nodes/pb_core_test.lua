--[[
  pb_core_test.lua -- unit checks for core/nodes/pb_core.lua.
  Genotypes here are plain { [trait] = "GG"|"Gb"|"bb" } tables with a toy
  purity function; the real ones come from legacy bee_breeding on hardware.

  Run: lua core/nodes/pb_core_test.lua
--]]
package.path = "./?.lua;" .. package.path
local PB = require("core.nodes.pb_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local TRAITS = { "speed", "lifespan", "fertility" }
local function purity(g)
  local n = 0
  for _, t in ipairs(TRAITS) do if g[t] == "GG" then n = n + 1 end end
  return n / #TRAITS
end
local function perfect(g) return purity(g) == 1 end
local function bee(role, sp, pure, n, g, where, slot)
  return { role = role, species = sp, pure = pure, size = n or 1, genotype = g or {},
           where = where or "storage", slot = slot or 1 }
end
local GGG = { speed = "GG", lifespan = "GG", fertility = "GG" }

-- coverable traits
local cov = PB.coverableTraits({ "speed", "lifespan", "effect", "fertility" }, { "effect" })
check("coverableTraits drops the uncoverable ones", #cov == 3 and cov[3] == "fertility")

-- the real `dbank` shape: each donor has exactly ONE pure princess (reserve)
local bees = {
  bee("princess", "Majestic", true, 1, { speed = "GG" }, "storage", 109),
  bee("princess", "Cultivated", true, 1, {}, "storage", 3),
  bee("drone", "Majestic", true, 6, { speed = "GG", lifespan = "Gb" }, "storage", 110),
  bee("drone", "Common", true, 65, {}, "storage", 5),
  bee("princess", "Common", false, 1, { lifespan = "Gb" }, "cargo", 6),    -- hybrid (V)
  bee("drone", "Noble", false, 2, { fertility = "GG" }, "storage", 20),   -- hybrid (W)
}
local ps, ds = PB.spendable(bees, 1, 8)
local pNames, dNames = {}, {}
for _, b in ipairs(ps) do pNames[#pNames + 1] = b.species .. (b.pure and "P" or "V") end
for _, b in ipairs(ds) do dNames[#dNames + 1] = b.species .. (b.pure and "D" or "W") end
check("reserve: the donors' only pure princesses are NOT spendable",
  #ps == 1 and ps[1].species == "Common" and not ps[1].pure, table.concat(pNames, ","))
check("reserve: Majestic's 6 pure drones (< minD 8) are NOT spendable",
  (function() for _, b in ipairs(ds) do if b.species == "Majestic" then return false end end return true end)(),
  table.concat(dNames, ","))
check("surplus pure drones (Common 65) and hybrids ARE spendable",
  #ds == 2, table.concat(dNames, ","))

-- once a species has a surplus princess, it becomes spendable
bees[#bees + 1] = bee("princess", "Majestic", true, 1, { speed = "GG" }, "cargo", 9)
ps = PB.spendable(bees, 1, 8)
check("a 2nd pure Majestic princess makes one spendable", #ps == 3)

-- princess pick: purity first, then cargo before storage
local best = PB.pickPrincess({
  bee("princess", "A", false, 1, { speed = "GG" }, "storage", 1),
  bee("princess", "B", false, 1, { speed = "GG" }, "cargo", 7),
  bee("princess", "C", false, 1, { speed = "Gb" }, "cargo", 2),
}, purity)
check("pickPrincess: best purity, tie -> the one already in cargo", best and best.species == "B")

-- perfect count / banked
local stock = {
  bee("princess", "X", false, 1, GGG), bee("drone", "Y", false, 5, GGG), bee("drone", "Z", false, 3, GGG),
  bee("drone", "Z", false, 9, { speed = "GG" }),
}
local banked, p, d = PB.perfectBanked(stock, perfect, 1, 8)
check("perfect bee banked: 1 perfect princess + 8 perfect drones (any species)", banked and p == 1 and d == 8)
stock[3].size = 2
banked = PB.perfectBanked(stock, perfect, 1, 8)
check("7 perfect drones -> not banked yet", not banked)

-- the perfect bank is a reserve: 2 perfect princesses -> only 1 spendable;
-- 9 perfect drones in one stack -> spendable (9 > 8), 8 -> not
local bank = {
  bee("princess", "Common", false, 1, GGG, "storage", 18),
  bee("princess", "Common", false, 1, GGG, "cargo", 6),
  bee("drone", "Noble", false, 9, GGG, "storage", 30),
}
ps, ds = PB.spendable(bank, 1, 8, perfect)
-- per decision: with 2 perfect princesses either may be picked; once one is
-- queened (not in cargo/storage any more) the next decision sees only 1
check("perfect bank: 2 perfect princesses (> minP) -> one may be spent this decision", #ps == 2,
  tostring(#ps))
bank[2] = bee("princess", "Common", false, 1, { speed = "GG" }, "cargo", 6) -- not perfect
ps = PB.spendable(bank, 1, 8, perfect)
check("perfect bank: the ONLY perfect princess is never spendable",
  #ps == 1 and ps[1].slot == 6, tostring(#ps))
bank[3].size = 8
_, ds = PB.spendable(bank, 1, 8, perfect)
check("perfect bank: 8 perfect drones (= reserve) are not spendable", #ds == 0, tostring(#ds))

local why = PB.explainPrincesses({
  bee("princess", "Majestic", true, 1, {}), bee("princess", "X", false, 1, GGG),
  bee("princess", "Y", false, 1, {}),
}, 1, 8, perfect)
check("explainPrincesses names each lock reason",
  why[1]:find("species reserve") and why[2]:find("perfect%-bank reserve") and why[3]:find("spendable"),
  table.concat(why, " | "))

-- LINE: one identical, homozygous genome
local KEYS = { "species", "speed" }
local function lb(role, n, sa, si, pa, pi)
  return { role = role, size = n, genotype = GGG, gene = { sa, si, pa, pi } }
end
local Tl = PB.lineTarget({
  lb("drone", 10, "Noble", "Noble", "fast", "fast"),
  lb("drone", 30, "Noble", "Common", "fast", "slow"),
  lb("drone", 4, "Red", "Red", "slow", "slow"),
}, perfect, KEYS)
check("lineTarget: the LARGEST homozygous group wins (Noble/fast x10 over Red/slow x4)",
  Tl and Tl[1] == "Noble" and Tl[2] == "fast")
local Tp = PB.lineTarget({ lb("drone", 5, "Noble", "Common", "fast", "slow"),
  lb("drone", 9, "Common", "Common", "slow", "fast") }, perfect, KEYS)
check("lineTarget: no homozygous group yet -> most common allele per chromosome",
  Tp and Tp[1] == "Common", Tp and Tp[1] or "nil")
check("lineScore / isLine", PB.lineScore(lb("drone", 1, "Noble", "Common", "fast", "fast"), Tl, KEYS) == 3
  and PB.isLine(lb("drone", 1, "Noble", "Noble", "fast", "fast"), Tl, KEYS))
local ok, lp, ld = PB.lineBanked({ lb("princess", 1, "Noble", "Noble", "fast", "fast"),
  lb("drone", 64, "Noble", "Noble", "fast", "fast"), lb("drone", 20, "Noble", "Common", "fast", "fast") },
  Tl, KEYS, 1, 64)
check("lineBanked counts only identical line bees (64, not 84)", ok and lp == 1 and ld == 64)

-- spread bank policy (user, 2026-11-29): bank = 1 pure princess + 16 pure drones
local function st(t) return setmetatable(t, { __index = function() return 0 end }) end
check("spreadClass: 1 line princess + 16 line drones (one stack) -> done",
  PB.spreadClass(st({ pureP = 1, freeP = 1, perfP = 1, pureD = 16, perfD = 16, lineP = 1, lineD = 16 }), 1, 16) == "done")
check("spreadClass: 16 traitmax drones in mixed genomes (not one stack) -> not done",
  PB.spreadClass(st({ pureP = 1, freeP = 1, perfP = 1, pureD = 16, perfD = 16, lineP = 1, lineD = 5, bankD = 16 }), 1, 16, true) == "upgrade")
check("spreadClass: a traitmax princess alone is not done (fills via upgrade)",
  PB.spreadClass(st({ pureP = 1, freeP = 1, perfP = 1, pureD = 16, perfD = 2, bankD = 16 }), 1, 16, true) == "upgrade")
check("spreadClass: pure drones below 16 -> build first",
  PB.spreadClass(st({ pureP = 1, freeP = 1, pureD = 5 }), 1, 16, true) == "build")
check("spreadClass: a pure princess and no pure drone -> rebank",
  PB.spreadClass(st({ pureP = 1, freeP = 1 }), 1, 16) == "rebank")
check("spreadClass: the bank princess is breeding -> wait",
  PB.spreadClass(st({ pureP = 1, freeP = 0, pureD = 3 }), 1, 16) == "wait")
check("spreadClass: full pure bank, an allele missing -> imprint",
  PB.spreadClass(st({ pureP = 1, freeP = 1, pureD = 20, bankD = 16 }), 1, 16, false) == "imprint")
-- the pure bank is ONE identical stack (user, 2026-12-01)
check("spreadClass: 20 pure drones but the largest identical stack is 9 -> build",
  PB.spreadClass(st({ pureP = 1, freeP = 1, pureD = 20, bankD = 9 }), 1, 16, true) == "build")
check("spreadClass: no bank count (no keys) -> every pure drone counts",
  PB.spreadClass({ pureP = 1, freeP = 1, pureD = 20, perfP = 0, perfD = 0, lineP = 0, lineD = 0 }, 1, 16, true) == "upgrade")
do
  local function pd(n, sa, pa, pi, where)
    return { role = "drone", pure = true, species = sa, size = n, genotype = GGG, gene = { sa, sa, pa, pi },
             where = where or "storage" }
  end
  local bees = { pd(9, "X", "fast", "fast"), pd(6, "X", "slow", "slow"), pd(5, "X", "fast", "slow"),
                 pd(30, "Y", "fast", "fast"), pd(40, "X", "slow", "slow", "apiary") }
  local T = PB.bankTarget(bees, "X", KEYS)
  check("bankTarget: the largest identical homozygous group of pure X (fast x9)", T and T[2] == "fast",
    T and tostring(T[2]) or "nil")
  check("bankCount: only that one genome's drones (9, not 20)", PB.bankCount(bees, "X", T, KEYS) == 9)
  local s = PB.speciesBank(bees, "X", nil, 0, nil, KEYS)
  check("speciesBank(keys): bankD = the bank stack (pureD counts all)", s.bankD == 9 and s.pureD == 60, s.bankD .. "/" .. s.pureD)
  check("speciesBank without keys: no bankD", PB.speciesBank(bees, "X").bankD == nil)
  -- spendable(stackKeys): a stack drone only beyond minD of the stack
  bees[#bees] = nil
  bees[#bees + 1] = pd(10, "X", "fast", "fast") -- the stack: 19 fast
  local _, d = PB.spendable(bees, 1, 16, nil, { stackKeys = KEYS })
  local stackOk, offOk = false, false
  for _, b in ipairs(d) do
    if b.species == "X" and b.gene[3] == "fast" and b.gene[4] == "fast" then stackOk = true end
    if b.species == "X" and b.gene[3] ~= b.gene[4] then offOk = true end
  end
  check("spendable(stackKeys): 19-drone stack > 16 -> stack drones spendable", stackOk)
  check("spendable(stackKeys): off-stack drones follow the count rule (30 > 16)", offOk)
  bees[#bees] = nil -- stack back to 9
  _, d = PB.spendable(bees, 1, 16, nil, { stackKeys = KEYS })
  stackOk, offOk = false, false
  for _, b in ipairs(d) do
    if b.species == "X" and b.gene[3] == "fast" and b.gene[4] == "fast" then stackOk = true end
    if b.species == "X" and b.gene[3] ~= b.gene[4] then offOk = true end
  end
  check("spendable(stackKeys): a 9-drone stack is never spent (20 pure X in all)", not stackOk and offOk)
end
check("spreadClass: exactly 16 pure drones (all reserve), an allele missing -> build a surplus",
  PB.spreadClass(st({ pureP = 1, freeP = 1, pureD = 16 }), 1, 16, false) == "build")

local function rb(role, sp, other, n) return { role = role, species = sp, pure = (other == sp),
  alleles = { [sp] = true, [other] = true }, size = n or 1, genotype = {}, where = "storage", slot = 1 } end
local bank = rb("princess", "X", "X")
local pool = { bank, rb("drone", "A", "A", 2), rb("drone", "B", "B", 1) }
local j, why = PB.rebankJob(pool, "X", { A = "A", B = "B", spare = {} })
check("rebankJob: no spare princess -> nil (the bank princess is never offered)", j == nil and why:find("spare"), why)
local spare = rb("princess", "S", "T")
pool[#pool + 1] = spare
j = PB.rebankJob(pool, "X", { A = "A", B = "B", spare = { spare } })
check("rebankJob: spare x pure A drone (seed the A princess)", j and j.princess == spare and j.drone.species == "A")
local aP = rb("princess", "A", "A")
j, why = PB.rebankJob(pool, "X", { A = "A", B = "B", spare = { aP } })
check("rebankJob: B has only 1 pure drone -> keep it (nil)", j == nil and why:find("B"), why)
pool[3].size = 3
j = PB.rebankJob(pool, "X", { A = "A", B = "B", spare = { aP } })
check("rebankJob: pure A princess x pure B drone (mutate)", j and j.princess == aP and j.drone.species == "B")
j, why = PB.rebankJob(pool, "X", { spare = { aP } })
check("rebankJob: no recipe -> nil", j == nil and why:find("recipe"), why)

-- pure X drones and no X princess (in-game: Red): spare x a pure X drone
local redPool = { rb("drone", "Red", "Red", 9), rb("drone", "A", "A", 3) }
local sp2 = rb("princess", "S", "T")
redPool[#redPool + 1] = sp2
j = PB.rebankJob(redPool, "Red", { A = "A", B = "B", spare = { sp2 } })
check("rebankJob: pure X drones, no X princess -> spare x pure X drone",
  j and j.princess == sp2 and j.drone.species == "Red" and j.drone.pure, j and j.kind)
redPool[1].size = 1
j = PB.rebankJob(redPool, "Red", { A = "A", B = "B", spare = { sp2 } })
check("rebankJob: the LAST pure X drone is kept (falls back to seeding parent A)",
  j and j.drone.species == "A", j and j.kind)

-- cleanup: a traitmax hybrid of DONE species is junk, unless it carries a
-- species still being worked
local hy = { role = "drone", pure = false, species = "Rocky", alleles = { Rocky = true, Imperial = true },
             genotype = { perfect = true }, size = 1 }
local tinfo = { isPerfect = function(g) return g.perfect end, done = { Rocky = true, Imperial = true }, working = {} }
check("droneTriage: a perfect Rocky/Imperial hybrid with both banks done -> junk", PB.droneTriage(hy, tinfo) == "junk")
tinfo.done.Imperial = nil
check("droneTriage: ...kept while one of its species isn't done", PB.droneTriage(hy, tinfo) == "working")
tinfo.done.Imperial, tinfo.working.Rocky = true, true
check("droneTriage: ...kept when it carries a working species", PB.droneTriage(hy, tinfo) == "working")

-- BANK CHEST plan: one row per species, princess then drones; line drones
-- merge into one slot; rows stay where the species already is
local function sb(role, sp, n, line, store, slot, perfect)
  return { role = role, species = sp, pure = true, size = n, where = "storage", store = store, slot = slot,
           genotype = { perfect = perfect }, line = line }
end
local bk = {
  sb("princess", "Rocky", 1, true, 1, 40),
  sb("drone", "Rocky", 14, true, 1, 67), sb("drone", "Rocky", 2, true, 2, 30),   -- line: 16 in 2 stacks
  sb("drone", "Rocky", 1, false, 2, 25, true),                                  -- off-line single
  sb("princess", "Common", 1, true, 2, 11),                                     -- already in row 2
  sb("drone", "Common", 5, false, 1, 9, true), sb("drone", "Common", 3, false, 1, 10, false),
  sb("princess", "Blue", 1, false, 1, 5),                                       -- pure, no drones
}
local plan = PB.bankPlan(bk, { bankStore = 2, minD = 16, lineFn = function() return function(b) return b.line end end,
  isPerfect = function(g) return g.perfect end })
local rowBy = {}
for _, r in ipairs(plan.rows) do rowBy[r.species] = r end
check("bankPlan: a species keeps the row it already sits in (Common, row 2)", rowBy.Common and rowBy.Common.row == 2)
check("bankPlan: new species fill the first free rows alphabetically (Blue 0, Rocky 1)",
  rowBy.Blue.row == 0 and rowBy.Rocky.row == 1)
check("bankPlan: princess in column 1, both line stacks merge into column 2",
  plan.target[bk[1]] == 6 and plan.target[bk[2]] == 7 and plan.target[bk[3]] == 7)
check("bankPlan: a full line (16) leaves off-line pure drones out of the bank", plan.target[bk[4]] == nil)
check("bankPlan: no line yet -> best pure drones fill columns 2.. (perfect first)",
  plan.target[bk[6]] == 12 and plan.target[bk[7]] == 13, tostring(plan.target[bk[6]]) .. "," .. tostring(plan.target[bk[7]]))

-- IDENTICAL drones (user, 2026-11-30: at the start, identical Forest drones
-- ended up in split bank stacks the player could join by hand): stacks with
-- the same signature share ONE column, all of them, even past minD
local function fd(n, store, slot, sig, good)
  local b = sb("drone", "Forest", n, false, store, slot)
  b.sig, b.goodN = sig, good or 0
  return b
end
local fb = {
  sb("princess", "Forest", 1, false, 2, 1),
  fd(3, 2, 2, "A"), fd(4, 1, 7, "A"), fd(2, 1, 9, "A"), fd(5, 1, 11, "B"),
}
local fopts = { bankStore = 2, minD = 4, sameKey = function(b) return b.sig end,
  good = function(b) return b.goodN end }
plan = PB.bankPlan(fb, fopts)
check("bankPlan: identical drones all merge into the banked stack's column (A: 3+4+2 -> slot 2)",
  plan.target[fb[2]] == 2 and plan.target[fb[3]] == 2 and plan.target[fb[4]] == 2,
  tostring(plan.target[fb[3]]) .. "," .. tostring(plan.target[fb[4]]))
check("bankPlan: minD met by group A -> the different B stack stays out", plan.target[fb[5]] == nil)
-- equal worth: the group already banked keeps its place over a bigger fresh one
fb[5].size = 20
plan = PB.bankPlan(fb, fopts)
check("bankPlan: an equally good but bigger fresh stack does NOT displace the banked group",
  plan.target[fb[2]] == 2 and plan.target[fb[5]] == nil)
-- strictly better genome: it takes the first drone column
fb[5].goodN = 3
plan = PB.bankPlan(fb, fopts)
check("bankPlan: a strictly better drone group takes column 2", plan.target[fb[5]] == 2, tostring(plan.target[fb[5]]))
-- more than 64 identical drones roll over into the next column
local big = { sb("princess", "Forest", 1, false, 2, 1), fd(60, 2, 2, "A"), fd(10, 1, 3, "A") }
plan = PB.bankPlan(big, fopts)
check("bankPlan: an identical group past 64 rolls into the next column",
  plan.target[big[2]] == 2 and plan.target[big[3]] == 3, tostring(plan.target[big[3]]))

-- BFS climb frontier
local BY = {
  Blue = { { princess = "Forest", drone = "Diligent", chance = 10 } },
  Tolerant = { { princess = "Diligent", drone = "Rocky", chance = 12 } },
  Rural = { { princess = "Meadows", drone = "Diligent", chance = 12, conditions = { "plains" } } },
  Deep = { { princess = "Blue", drone = "Rocky", chance = 30 } },
  Forest = { { princess = "Meadows", drone = "Common", chance = 15 } },
}
local HAVE = { Forest = true, Diligent = true, Rocky = true, Meadows = true, Common = true }
local f = PB.bfsFrontier(BY, HAVE)
local names = {}
for _, e in ipairs(f) do names[#names + 1] = e.species end
check("bfsFrontier: one layer out, conditions blocked, had species skipped, best chance first",
  table.concat(names, ",") == "Tolerant,Blue", table.concat(names, ","))
f = PB.bfsFrontier(BY, HAVE, { progress = { Blue = 3 }, gate = function() return true end })
names = {}
for _, e in ipairs(f) do names[#names + 1] = e.species end
check("bfsFrontier: an in-progress species stays first; a passing gate admits Rural",
  table.concat(names, ",") == "Blue,Tolerant,Rural", table.concat(names, ","))
HAVE.Blue = true
f = PB.bfsFrontier(BY, HAVE, { skip = { Tolerant = true } })
check("bfsFrontier: the next layer opens once its parent is had (Deep); skip honoured",
  f[1] and f[1].species == "Deep" and #f == 1, f[1] and f[1].species)
HAVE.Blue = nil
-- FIXED climb list (mc/plains_targets): only listed species, by their listed
-- recipe, in list order (not best chance)
BY.Lapis = { { princess = "Rocky", drone = "Meadows", chance = 5 },
             { princess = "Diligent", drone = "Forest", chance = 10, conditions = { "Requires Lapis Lazuli Block as a foundation." } } }
local allow, order = PB.climbListOpts({ steps = {
  { result = "Blue", princess = "Forest", drone = "Diligent" },
  { result = "Lapis", princess = "Diligent", drone = "Forest" },
  { result = "Rural", princess = "Meadows", drone = "Diligent" },
} })
f = PB.bfsFrontier(BY, HAVE, { allow = allow, order = order, gate = function() return true end })
names = {}
for _, e in ipairs(f) do names[#names + 1] = e.species .. ":" .. e.recipe.princess end
check("bfsFrontier + climb list: listed species only (no Tolerant), list order, the listed recipe",
  table.concat(names, ",") == "Blue:Forest,Lapis:Diligent,Rural:Meadows", table.concat(names, ","))
f = PB.bfsFrontier(BY, HAVE, { allow = allow, order = order })
names = {}
for _, e in ipairs(f) do names[#names + 1] = e.species end
check("bfsFrontier + climb list: a gated listed recipe is not swapped for an unlisted one",
  table.concat(names, ",") == "Blue", table.concat(names, ","))
check("climbListOpts: no list -> nil", PB.climbListOpts(nil) == nil)

-- princessScore (the user's rule, 2026-11-30)
local GG, Gb, bb = { active = "good", inactive = "good" }, { active = "good", inactive = "bad" },
  { active = "bad", inactive = "bad" }
local TL = { "species", "fertility", "speed", "nocturnal" }
check("princessScore: all GG = species 2 + fertility 2 + 1 + 1",
  PB.princessScore({ species = GG, fertility = GG, speed = GG, nocturnal = GG }, TL, 0) == 6)
check("princessScore: fertility without a fertility-1 allele +1, with one 0 (+1 each for a single good copy)",
  PB.princessScore({ species = bb, fertility = bb, speed = bb, nocturnal = bb }, TL, 0) == 1
  and PB.princessScore({ species = bb, fertility = bb, speed = bb, nocturnal = bb }, TL, 1) == 0)
check("princessScore: one good copy = at risk +1 (species, a trait, fertility)",
  PB.princessScore({ species = Gb, fertility = Gb, speed = Gb, nocturnal = bb }, TL, 1) == 3)
-- neutralMatch (the line tiebreak)
local pI = { active = { species = { uid = "a" }, speed = 1, flowering = 5, territory = { uid = "t1" } },
  inactive = { species = { uid = "a" }, speed = 1, flowering = 5, territory = { uid = "t2" } } }
local same = { active = { speed = 9, flowering = 5, territory = { uid = "t1" } },
  inactive = { speed = 9, flowering = 5, territory = { uid = "t2" } } }
local other = { active = { speed = 1, flowering = 9, territory = { uid = "t9" } },
  inactive = { speed = 1, flowering = 9, territory = { uid = "t9" } } }
check("neutralMatch: same neutral alleles = 1, different = 0, target traits ignored",
  PB.neutralMatch(pI, same, { "speed" }) == 1 and PB.neutralMatch(pI, other, { "speed" }) == 0)
check("fert1Alleles counts fertility-1 copies",
  PB.fert1Alleles({ active = { fertility = 1 }, inactive = { fertility = 4 } }) == 1)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)

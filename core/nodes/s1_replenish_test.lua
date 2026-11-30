--[[
  s1_replenish_test.lua — regression for the "princess parent stuck at its
  reserve" deadlock, using the REAL census the live robot was blocked on
  (Debug Card dumpstate, 2026-11-28, after `mc/run cycle 8`):

    storage: Forest P=1 (= reserve) D=64, Meadows P=5
    cargo:   Meadows P=2 (pure), 1x Forest/Meadows hybrid princess (V:Forest,
             V:Meadows), Meadows D=60, plenty of W:Common / W:Forest /
             W:Meadows carrier drones, 1 pure Common drone
    plan:    Common = Forest x Meadows, then Cultivated (Common x Forest)

  Before the fix both legacy and the rewrite returned
  `blocked: no actionable job (replan)` forever from this state.

  Run: lua core/nodes/s1_replenish_test.lua
--]]

package.path = "./?.lua;" .. package.path

local S = require("core.nodes.s1_scheduler_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function realDeadlockState()
  return {
    banks = {
      Forest = { purePrincesses = 1, pureDrones = 64 + 4 },
      Meadows = { purePrincesses = 5 + 2, pureDrones = 60 },
      Common = { purePrincesses = 0, pureDrones = 1 },
    },
    convertible = { Forest = 1, Meadows = 1 },             -- the hybrid princess
    convertibleDrones = { Common = 2, Forest = 10, Meadows = 10, Cultivated = 3, Noble = 2 },
    steps = {
      { result = "Common", princess = "Forest", drone = "Meadows" },
      { result = "Cultivated", princess = "Common", drone = "Forest" },
    },
    baseSpecies = { Forest = true, Meadows = true },
    target = "Cultivated",
    minPrincesses = 1, minDrones = 8,
  }
end

-- 1. the deadlock reproduces without the fallback
local st = realDeadlockState()
check("base phase has nothing to do (Forest is AT, not below, its reserve)", S.basePhaseJob(st) == nil)
check("deepestUnmetStep finds no job (the live robot's 'blocked' state)", S.deepestUnmetStep(st) == nil)

-- 2. the fallback breaks it the right way
local rep = S.replenishJob(st)
check("replenishJob proposes convert toward Forest", rep and rep.type == "convert" and rep.to == "Forest",
  rep and (rep.type .. ":" .. tostring(rep.to)) or "nil")

-- invariant for every replenish job: it must never spend a reserve
local function spendsNoReserve(state, job)
  if not job then return true end
  if job.type == "convert" then
    -- carrier princess + one pure drone of `to`: needs a drone SURPLUS
    return S.droneSurplus(state, job.to)
  elseif job.type == "seedPrincess" then
    -- a pure princess of `princess` becomes the queen: needs a princess SURPLUS
    return S.princessSurplus(state, job.princess)
  end
  return false
end

-- 3. no V:Forest carrier -> no Forest convert; whatever it picks instead
--    must not touch a reserve
st = realDeadlockState()
st.convertible.Forest = 0
rep = S.replenishJob(st)
check("no V:Forest carrier -> never 'convert toward Forest'",
  not (rep and rep.type == "convert" and rep.to == "Forest"))
check("...and the fallback it picks spends no reserve", spendsNoReserve(st, rep),
  rep and (rep.type .. ":" .. tostring(rep.princess or rep.to)) or "nil")

-- 4. no SURPLUS pure drone -> no convert (the drone reserve is capital too)
st = realDeadlockState()
st.banks.Forest.pureDrones = 8
rep = S.replenishJob(st)
check("Forest drones at reserve -> never 'convert toward Forest'",
  not (rep and rep.type == "convert" and rep.to == "Forest"))
check("...and the fallback it picks spends no reserve", spendsNoReserve(st, rep))

-- 5. once Forest has a surplus princess, the climb proceeds normally again
st = realDeadlockState()
st.banks.Forest.purePrincesses = 2
local unmet = S.deepestUnmetStep(st)
check("with a surplus Forest princess the climb seeds Common carriers again",
  unmet and unmet.job.type == "seedPrincess" and unmet.job.princess == "Forest",
  unmet and unmet.job.type or "nil")
-- (c4 only consults replenishJob when deepestUnmetStep returns nil, so it
-- is never reached in this state -- asserted by the check just above)

-- 6. second real deadlock (in-game [s1-diag], climbing toward Majestic):
--    Common is a princess parent at P=1 with NO carrier princess, only W:Common
--    drones; Forest (Common's own princess parent) is at reserve; Meadows has
--    6 surplus princesses that the ladder never considers.
local maj = {
  banks = {
    Common = { purePrincesses = 1, pureDrones = 8 },
    Cultivated = { purePrincesses = 1, pureDrones = 9 },
    Forest = { purePrincesses = 1, pureDrones = 70 },
    Majestic = { purePrincesses = 0, pureDrones = 1 },
    Meadows = { purePrincesses = 7, pureDrones = 60 },
    Noble = { purePrincesses = 0, pureDrones = 0 },
  },
  convertible = {},
  convertibleDrones = { Common = 4, Cultivated = 3, Forest = 19, Meadows = 13, Noble = 1 },
  steps = {
    { result = "Common", princess = "Forest", drone = "Meadows" },
    { result = "Cultivated", princess = "Common", drone = "Forest" },
    { result = "Noble", princess = "Common", drone = "Cultivated" },
    { result = "Majestic", princess = "Noble", drone = "Cultivated" },
  },
  baseSpecies = { Forest = true, Meadows = true },
  target = "Majestic", minPrincesses = 1, minDrones = 8,
}
check("Majestic state: the ladder concedes (the live robot's block)", S.deepestUnmetStep(maj) == nil
  and S.basePhaseJob(maj) == nil)
rep = S.replenishJob(maj)
check("replenish seeds Common carriers with a SURPLUS Meadows princess",
  rep and rep.type == "seedPrincess" and rep.species == "Common" and rep.princess == "Meadows",
  rep and (rep.type .. ":" .. tostring(rep.species) .. "/" .. tostring(rep.princess)) or "nil")
maj.banks.Meadows.purePrincesses = 1
check("no species with surplus princesses -> nothing (reserve never spent)", S.replenishJob(maj) == nil)

-- 7. third real deadlock (in-game, 2026-11-29, climbing to Cultivated):
--    every pure princess is a bank princess (Common/Forest/Meadows P=1),
--    Cultivated has NO princess, 15 pure drones; one hybrid princess carries
--    Meadows. Rungs 1-2 find nothing -> seed a Cultivated carrier with her.
local cult = {
  banks = {
    Common = { purePrincesses = 1, pureDrones = 87 }, Cultivated = { purePrincesses = 0, pureDrones = 15 },
    Forest = { purePrincesses = 1, pureDrones = 83 }, Meadows = { purePrincesses = 1, pureDrones = 63 },
  },
  convertible = { Meadows = 1 },
  convertibleDrones = { Common = 88, Cultivated = 37, Forest = 35, Meadows = 55 },
  steps = {
    { result = "Common", princess = "Forest", drone = "Meadows" },
    { result = "Cultivated", princess = "Common", drone = "Forest" },
  },
  baseSpecies = { Forest = true, Meadows = true },
  target = "Cultivated", minPrincesses = 1, minDrones = 8,
}
check("Cultivated state: the ladder concedes (the live robot's block)",
  S.deepestUnmetStep(cult) == nil and S.basePhaseJob(cult) == nil)
rep = S.replenishJob(cult)
check("rung 3: seed a Cultivated carrier from the free hybrid Meadows princess x a PURE Cultivated drone",
  rep and rep.type == "seedCarrier" and rep.species == "Cultivated" and rep.carrier == "Meadows" and rep.pureDrone,
  rep and (rep.type .. ":" .. tostring(rep.species) .. "/" .. tostring(rep.carrier)) or "nil")
local spec = require("core.nodes.s1_parent_spec").jobParentSpec(rep)
check("...its parents: the V:Meadows hybrid princess and a D:Cultivated drone",
  spec and spec.pKey == "V:Meadows" and spec.dKey == "D:Cultivated")
cult.convertible = {}
check("no free hybrid princess either -> nothing (bank princesses are never used)", S.replenishJob(cult) == nil)

-- 2026-11-30, Bobby (pen 2) from scratch, blocked 20 rounds: Forest P=1 (its
-- bank princess) D=17, Meadows P=9 D=25, no hybrids at all
local bob = {
  banks = { Forest = { purePrincesses = 1, pureDrones = 17 }, Meadows = { purePrincesses = 9, pureDrones = 25 } },
  convertible = {}, convertibleDrones = {},
  steps = {
    { result = "Common", princess = "Forest", drone = "Meadows" },
    { result = "Cultivated", princess = "Common", drone = "Forest" },
  },
  baseSpecies = { Forest = true, Meadows = true },
  target = "Cultivated", minPrincesses = 1, minDrones = 16,
}
local g = S.basePhaseJob(bob)
check("Bobby: base phase first grows Forest 2 drones past its bank (seed + convert)",
  g and g.type == "grow" and g.species == "Forest", g and (g.type .. ":" .. tostring(g.species)) or "nil")
bob.banks.Forest.pureDrones = 19 -- bank 16 + 1 (Cultivated drone parent) + 2
check("Bobby: ... then has nothing to do", S.basePhaseJob(bob) == nil)
rep = S.replenishJob(bob)
check("Bobby: seed a Forest carrier: spare Meadows princess x a SURPLUS PURE Forest drone",
  rep and rep.type == "seedPrincess" and rep.species == "Forest" and rep.princess == "Meadows" and rep.pureDrone,
  rep and (rep.type .. ":" .. tostring(rep.species)) or "nil")
spec = require("core.nodes.s1_parent_spec").jobParentSpec(rep)
check("Bobby: ...its parents: a P:Meadows princess and a D:Forest drone",
  spec and spec.pKey == "P:Meadows" and spec.dKey == "D:Forest")
check("Bobby: the seed never spends the bank", spendsNoReserve(bob, rep))
bob.banks.Forest.pureDrones = 16
rep = S.replenishJob(bob)
check("Bobby: no surplus Forest drone and no hybrid -> no seed", not (rep and rep.type == "seedPrincess"))

-- a FERTILITY-1 drone parent (Noble stands in here; in-game Noble is
-- fertile): "grow" (pure x pure) would return 1 drone per drone spent
local nob = {
  banks = { Noble = { purePrincesses = 1, pureDrones = 1 }, Common = { purePrincesses = 3, pureDrones = 38 },
    Cultivated = { purePrincesses = 1, pureDrones = 22 } },
  convertible = {}, convertibleDrones = { Noble = 34 },
  steps = { { result = "Majestic", princess = "Noble", drone = "Cultivated" } },
  target = "Majestic", minPrincesses = 1, minDrones = 16, fert1 = { Noble = true },
}
local j = S.buildDroneJob(nob, "Noble", "Common", "Cultivated")
check("fertility-1 Noble: no grow; seed a Noble-carrier princess from the spare Common princess",
  j and j.type == "seedPrincess" and j.species == "Noble" and j.princess == "Common",
  j and (j.type .. ":" .. tostring(j.princess)) or "nil")
nob.convertible = { Noble = 2 }
j = S.buildDroneJob(nob, "Noble", "Common", "Cultivated")
check("...with a V:Noble carrier princess: FIX (fertile litters, ~25% pure)", j and j.type == "fix" and j.species == "Noble")
nob.fert1 = nil
nob.convertible = {}
j = S.buildDroneJob(nob, "Noble", "Common", "Cultivated")
check("a fertile Noble still grows pure x pure", j and j.type == "grow")

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)

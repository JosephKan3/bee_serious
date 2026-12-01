--[[
  s1_scheduler_core_test.lua — unit tests for core/nodes/s1_scheduler_core.lua.
  Ported 1:1 from legacy/bee_genebank_scheduler_test.lua's scenarios (same
  Noble tree, same synthetic states) as a PARITY check: the composed
  nextJob() helper below (test-local -- see the note in
  s1_scheduler_core.lua on why no composed function lives in the module
  itself) must make the identical decisions the shipped v0.7.5 scheduler
  does, plus additional tests for the individual phase functions
  (M.basePhaseJob, M.deepestUnmetStep, M.buildPrincessJob, M.buildDroneJob)
  now that they're independently callable.

  Run: lua core/nodes/s1_scheduler_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local S = require("core.nodes.s1_scheduler_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- Test-local composition of the production graph's c2->c3->c4 sequence
-- (S.reachedTarget -> S.basePhaseJob -> S.deepestUnmetStep), matching what
-- core/nodes/s1.lua's registered nodes do collectively. Lives here, not in
-- the module, because nothing in production calls the composed form --
-- see s1_scheduler_core.lua's note.
local function nextJob(state)
  if S.reachedTarget(state) then return { type = "done" } end
  local baseJob = S.basePhaseJob(state)
  if baseJob then return baseJob end
  local unmet = S.deepestUnmetStep(state)
  if not unmet then return { type = "blocked", need = "no actionable job (replan)" } end
  return unmet.job
end

-- Noble tree: Forest x Wintry -> Common; Common x Forest -> Cultivated;
--             Common x Cultivated -> Noble.
local STEPS = {
  { result = "Common", princess = "Forest", drone = "Wintry" },
  { result = "Cultivated", princess = "Common", drone = "Forest" },
  { result = "Noble", princess = "Common", drone = "Cultivated" },
}
local BASE = { Forest = true, Wintry = true }

local function stateD(banks, convertible, convertibleDrones)
  return {
    banks = banks, convertible = convertible or {}, convertibleDrones = convertibleDrones or {},
    steps = STEPS, baseSpecies = BASE, target = "Noble",
    minPrincesses = 1, minDrones = 8,
  }
end
local function state(banks, convertible) return stateD(banks, convertible, {}) end
local function b(pP, pD) return { purePrincesses = pP, pureDrones = pD } end

local function withReady(extra)
  local banks = { Forest = b(3, 12), Wintry = b(3, 12) }
  for k, v in pairs(extra or {}) do banks[k] = v end
  return banks
end

-- ============================================================
-- the parent's SURPLUS tier never converts away a child's carrier princess
-- (2026-11-30, Bobby: seedPrincess Industrious <-> convert Diligent, 30
-- rounds): the child's reserve tier (fix) runs first
do
  local st = {
    banks = { Common = b(3, 40), Cultivated = b(3, 40), Diligent = b(1, 32), Industrious = b(0, 0) },
    convertible = { Diligent = 1, Industrious = 1 },     -- ONE Diligent/Industrious princess
    convertibleDrones = { Industrious = 48 },
    steps = { { result = "Diligent", princess = "Common", drone = "Cultivated" },
              { result = "Industrious", princess = "Diligent", drone = "Cultivated" } },
    baseSpecies = { Common = true, Cultivated = true }, target = "Industrious",
    minPrincesses = 1, minDrones = 16,
  }
  local u = S.deepestUnmetStep(st)
  check("child's carrier princess: fix Industrious, not the parent's surplus convert to Diligent",
    u and u.job.type == "fix" and u.job.species == "Industrious",
    u and (u.job.type .. " " .. tostring(u.job.species or u.job.to)) or "nil")
  -- no Industrious carrier princess: the parent's surplus still gets built
  st.convertible = { Diligent = 1 }
  u = S.deepestUnmetStep(st)
  check("...with no child carrier, the parent's surplus tier still runs (convert Diligent)",
    u and u.job.type == "convert" and u.job.to == "Diligent",
    u and (u.job.type .. " " .. tostring(u.job.species or u.job.to)) or "nil")
end

-- ============================================================
-- Reached
do
  local j = nextJob(state({ Noble = b(1, 0) }))
  check("done when target has a pure princess", j.type == "done", j.type)
end

-- ============================================================
-- Phase 1 -- base banks
do
  local j = nextJob(state({ Forest = b(0, 5), Wintry = b(1, 8) }, { Forest = 2 }))
  check("base princess below reserve + carrier -> convert", j.type == "convert" and j.to == "Forest", j.type)

  local j2 = nextJob(state({ Forest = b(0, 5), Wintry = b(1, 8) }, { Forest = 0 }))
  check("base princess below reserve + NOT convertible -> blocked", j2.type == "blocked", j2.type)

  local j3 = nextJob(state({ Forest = b(0, 0), Wintry = b(1, 8) }, { Forest = 3 }))
  check("base princess below reserve but no pure drone -> blocked", j3.type == "blocked", j3.type)
end

do
  local j = nextJob(state({ Forest = b(1, 3), Wintry = b(1, 9) }))
  check("base drone bank below target -> grow it", j.type == "grow" and j.species == "Forest", j.type)

  local j2 = nextJob(state({ Forest = b(1, 8), Wintry = b(1, 9) }))
  check("base at drone reserve but below surplus target -> grow the surplus",
    j2.type == "grow" and j2.species == "Forest", j2.type)

  local j3 = nextJob(state({ Forest = b(1, 9), Wintry = b(1, 9) }, { Forest = 2 }))
  check("base carrier + drone surplus -> mutate (reuse the carrier), not convert-to-base",
    j3.type == "mutate" and j3.result == "Common", j3.type .. "/" .. tostring(j3.result))
end

-- ============================================================
-- Phase 2 -- the climb, bases stocked with surplus
do
  local j = nextJob(stateD(withReady({ Common = b(0, 0) }), {}, {}))
  check("Common not made, bases have surplus -> mutate Forest x Wintry -> Common",
    j.type == "mutate" and j.princess == "Forest" and j.drone == "Wintry" and j.result == "Common", j.type)
end

do
  local j = nextJob(stateD(withReady({ Common = b(0, 0) }), { Common = 1 }, { Common = 1 }))
  check("carriers of BOTH roles, no pure -> fix Common", j.type == "fix" and j.species == "Common", j.type)
end

do
  local j = nextJob(stateD(withReady({ Common = b(0, 0) }), { Common = 1 }, {}))
  check("only a carrier princess -> seedDrone (V x surplus parent drone)",
    j.type == "seedDrone" and j.species == "Common" and j.drone == "Wintry", j.type .. "/" .. tostring(j.drone))
end

do
  local j = nextJob(stateD(withReady({ Common = b(0, 0) }), {}, { Common = 1 }))
  check("only a carrier drone -> seedPrincess (surplus parent x W)",
    j.type == "seedPrincess" and j.species == "Common" and j.princess == "Forest", j.type .. "/" .. tostring(j.princess))
end

do
  local j = nextJob(stateD(withReady({ Common = b(1, 2) }), {}, { Common = 4 }))
  check("pure Common pair on hand, drones short -> GROW Common, not seedPrincess(Forest)",
    j.type == "grow" and j.species == "Common", j.type .. "/" .. tostring(j.species))
end

do
  local j = nextJob(stateD(withReady({ Common = b(2, 0) }), {}, { Common = 1 }))
  check("surplus princess + carrier drone, no pure drone -> growDrone",
    j.type == "growDrone" and j.species == "Common", j.type .. "/" .. tostring(j.species))
end

do
  local j = nextJob(stateD(withReady({ Common = b(1, 8), Cultivated = b(0, 0) }), {}, {}))
  check("Common at reserve -> BUILD Common (mutate->Common), never spend it toward Cultivated",
    j.type == "mutate" and j.result == "Common", j.type .. "/" .. tostring(j.result))
end

do
  local j = nextJob(stateD(withReady({ Common = b(2, 8), Cultivated = b(0, 0) }), {}, {}))
  check("Common surplus present -> mutate Common x Forest -> Cultivated",
    j.type == "mutate" and j.princess == "Common" and j.drone == "Forest" and j.result == "Cultivated", j.type)
end

do
  local j = nextJob(stateD(withReady({ Common = b(2, 8), Cultivated = b(1, 2) }), {}, {}))
  check("Cultivated drones short -> grow Cultivated, NOT mutate Noble yet",
    j.type == "grow" and j.species == "Cultivated", j.type)
end

do
  local j = nextJob(stateD(withReady({ Common = b(2, 8), Cultivated = b(1, 9), Noble = b(0, 0) }), {}, {}))
  check("all banks ready (with surplus) -> mutate Common x Cultivated -> Noble",
    j.type == "mutate" and j.princess == "Common" and j.drone == "Cultivated" and j.result == "Noble", j.type)
end

do
  local j = nextJob(stateD(withReady({ Common = b(2, 8), Cultivated = b(1, 9), Noble = b(1, 0) }), {}, {}))
  check("target with 1 pure princess (no drones) counts as done", j.type == "done", j.type)
end

-- ============================================================
-- REUSE-EVERYTHING-ELSE
do
  local banks = { Forest = b(1, 9), Wintry = b(1, 9), Common = b(0, 0) }
  local j = nextJob(stateD(banks, { Forest = 1 }, {}))
  check("princess only a carrier (drone surplus ready) -> mutate Common, reuse the carrier",
    j.type == "mutate" and j.result == "Common", j.type .. "/" .. tostring(j.result))
  check("carrier-mutate is not a convert-toward-base detour", j.type ~= "convert", j.type)
end

-- ============================================================
-- Invariant: never spend a species at/below its reserve
do
  local j = nextJob(stateD(withReady({ Common = b(1, 8), Cultivated = b(0, 0), Noble = b(0, 0) }), {}, {}))
  local spendsCommon = (j.type == "mutate" and j.princess == "Common")
    or (j.type == "seedPrincess" and j.princess == "Common")
  check("reserve invariant: never spend Common while it is at reserve", not spendsCommon,
    j.type .. "/" .. tostring(j.princess or j.species))

  local j2 = nextJob(stateD({ Forest = b(1, 8), Wintry = b(3, 12), Common = b(0, 0) }, {}, {}))
  local spendsForestReserve = (j2.type == "mutate" and j2.princess == "Forest")
  check("reserve invariant: Forest at drone-reserve is grown, not spent",
    j2.type == "grow" and j2.species == "Forest", j2.type .. "/" .. tostring(j2.species))
  check("reserve invariant: no mutate consuming Forest at reserve", not spendsForestReserve)
end

-- ============================================================
-- Determinism
do
  local st = stateD(withReady({ Common = b(1, 3) }), {}, {})
  local j1, j2 = nextJob(st), nextJob(st)
  check("nextJob is deterministic", j1.type == j2.type and j1.species == j2.species)
end

-- ============================================================
-- Individually-callable phase functions (the new module's split, not
-- present in legacy -- exercised directly here per the "each conditional
-- unit-testable" requirement).
do
  check("reachedTarget true when target has a pure princess",
    S.reachedTarget(state({ Noble = b(1, 0) })) == true)
  check("reachedTarget false otherwise",
    S.reachedTarget(state({ Noble = b(0, 5) })) == false)
end

do
  local st = state({ Forest = b(0, 5), Wintry = b(1, 8) }, { Forest = 2 })
  local job = S.basePhaseJob(st)
  check("basePhaseJob standalone matches nextJob's Phase 1 result",
    job.type == "convert" and job.to == "Forest")
end

do
  local st = stateD(withReady({}), {}, {})
  check("basePhaseJob returns nil when bases are fully satisfied", S.basePhaseJob(st) == nil)
end

do
  local st = stateD(withReady({ Common = b(2, 8), Cultivated = b(0, 0) }), {}, {})
  local unmet = S.deepestUnmetStep(st)
  check("deepestUnmetStep finds the Cultivated step", unmet.step.result == "Cultivated")
  check("deepestUnmetStep tier is princess_reserve (0 princesses < reserve 1)",
    unmet.tier == "princess_reserve", unmet.tier)
end

do
  local st = stateD(withReady({ Common = b(1, 2) }), {}, { Common = 4 })
  local job = S.buildDroneJob(st, "Common", "Forest", "Wintry")
  check("buildDroneJob standalone: pure pair on hand -> grow", job.type == "grow" and job.species == "Common")
end

do
  local st = stateD(withReady({ Common = b(0, 0) }), { Common = 1 }, { Common = 1 })
  local job = S.buildPrincessJob(st, "Common", "Forest", "Wintry")
  check("buildPrincessJob standalone: both carriers -> fix", job.type == "fix" and job.species == "Common")
end

do
  -- carriers of both roles AND a pure drone banked -> convert (50% pure) beats fix (25%)
  local st = stateD(withReady({ Majestic = b(0, 6) }), { Majestic = 1 }, { Majestic = 2 })
  local job = S.buildPrincessJob(st, "Majestic", "Noble", "Cultivated")
  check("buildPrincessJob: V+W carriers but pure drones on hand -> convert, not fix",
    job.type == "convert" and job.to == "Majestic", job.type)
end

do
  -- princess SURPLUS owed, a carrier princess on hand, but X's pure drones
  -- are exactly its reserve: grow a surplus drone, don't convert on reserve
  local st = stateD(withReady({ Common = b(1, 8) }), { Common = 1 }, {})
  local job = S.buildPrincessJob(st, "Common", "Forest", "Wintry")
  check("buildPrincessJob: drones at reserve -> grow first, not convert",
    job.type == "grow" and job.species == "Common", job.type)
  st = stateD(withReady({ Common = b(1, 9) }), { Common = 1 }, {})
  job = S.buildPrincessJob(st, "Common", "Forest", "Wintry")
  check("buildPrincessJob: a surplus drone -> convert", job.type == "convert" and job.to == "Common", job.type)
end

do
  -- Bobby's Majestic: bank princess, no pure drones, carrier drones only,
  -- no surplus princess of the parent -> seed carriers from a FREE hybrid
  -- princess (the richest carrier species, never X itself)
  local st = stateD(withReady({ Common = b(1, 9), Cultivated = b(1, 9), Noble = b(1, 0) }),
    { Common = 1, Cultivated = 3 }, { Noble = 5 })
  local job = S.buildDroneJob(st, "Noble", "Common", "Cultivated")
  check("buildDroneJob: W only, no surplus parent princess -> seedCarrier from a free hybrid princess",
    job and job.type == "seedCarrier" and job.species == "Noble" and job.carrier == "Cultivated",
    job and (job.type .. " " .. tostring(job.carrier)))
  st.convertible = {}
  check("buildDroneJob: no free hybrid princess -> nothing", S.buildDroneJob(st, "Noble", "Common", "Cultivated") == nil)
end

-- ============================================================
-- APIARY CLAIMS (2026-11-30, Bobby: all 5 apiaries picked "grow Diligent",
-- one took the only bank princess, the other four idled on missing parents)
do
  local function claimState(busy)
    local st = stateD(withReady({ Common = b(2, 12), Cultivated = b(1, 5) }), {}, { Cultivated = 1 })
    st.busy = busy
    return st
  end
  local j = nextJob(claimState(nil))
  check("claims: unclaimed -> restock Cultivated (grow)", j.type == "grow" and j.species == "Cultivated", j.type)
  local j2 = nextJob(claimState({ Cultivated = true }))
  check("claims: Cultivated held by another apiary -> push the Noble tree instead",
    j2.type == "mutate" and j2.result == "Noble", j2.type .. " " .. tostring(j2.result or j2.species))
  local j3 = nextJob(claimState({ Cultivated = true, Noble = true }))
  check("claims: every open species held -> no job (idle)", j3.type == "blocked", j3.type)
end

do
  -- a base bank another apiary is restocking is skipped (its princess is in that apiary)
  local st = state({ Forest = b(1, 5), Wintry = b(1, 5) })
  local j = S.basePhaseJob(st)
  check("claims: base restock picks Forest first", j and j.type == "grow" and j.species == "Forest")
  st.busy = { Forest = true }
  local j2 = S.basePhaseJob(st)
  check("claims: Forest being restocked elsewhere -> restock Wintry",
    j2 and j2.type == "grow" and j2.species == "Wintry", j2 and j2.species)
end

do
  check("jobSpecies: grow/convert/mutate/seed",
    S.jobSpecies({ type = "grow", species = "A" }) == "A"
    and S.jobSpecies({ type = "convert", to = "B" }) == "B"
    and S.jobSpecies({ type = "mutate", princess = "P", drone = "D", result = "C" }) == "C"
    and S.jobSpecies({ type = "seedPrincess", species = "E", princess = "F" }) == "E")
end

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
  os.exit(1)
end

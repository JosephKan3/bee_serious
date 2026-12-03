--[[
  s1_scheduler_core.lua — pure breeding-job planner, ported from
  legacy/bee_genebank_scheduler.lua's M.nextJob. This is the logic behind
  docs/rainbow_traitmax_flow.md's S1 subgraph (c0/c2/c3/c4/bpj/bdj).

  Kept as ONE pure-logic module (not exploded into one file per sub-rule)
  because the design doc's "Node → function map" explicitly says these
  ladders are "kept out of the chart to avoid clutter — each becomes an
  ordered if chain" (see docs/rainbow_traitmax_flow.md, "buildPrincessJob /
  buildDroneJob internal priority ladders"). What IS split out, matching
  the user's "separate unit-testable module per node/conditional"
  requirement, is each of nextJob's internal PHASES as its own named,
  independently callable/testable function — core/nodes/s1.lua's node
  files call these individually (one per mermaid node: c2/c3/c4 read their
  results, bpj/bdj call them directly) instead of one opaque nextJob().

  state shape (identical to the legacy scheduler's, see that file's header):
    banks             = { [species] = { purePrincesses=, pureDrones= } }
                          -- TOTAL pure stock (bank reserve + working
                          -- surplus folded together — matches legacy's
                          -- "surplus math... folds bank + working
                          -- together" convention, decision_flow.md §Phase
                          -- Physical BANK CHEST).
    convertible       = { [species] = <count of carrier PRINCESSES> }
    convertibleDrones = { [species] = <count of carrier DRONES> }
    steps             = { { result=, princess=, drone= }, ... } -- topological
    baseSpecies       = { [species] = true }
    target            = <species>
    minPrincesses, minDrones
--]]

local M = {}

function M.bankOf(banks, sp)
  return banks[sp] or { purePrincesses = 0, pureDrones = 0 }
end

-- APIARY CLAIMS (user, 2026-11-30): several apiaries run in parallel only
-- for a PARALLEL use case -- restocking a different bank, or pushing a
-- separate tree. state.busy[sp] = true while another apiary already holds
-- a job raising sp (set by the world from each site's loaded job); every
-- phase below skips a busy species, so the next apiary takes the next
-- species instead of fetching the same (one, banked) princess and idling.
-- A banked princess is only ever used to restock her own bank (grow);
-- free princesses and drones are what different trees share.
function M.jobSpecies(job)
  if not job then return nil end
  return job.species or job.to or job.result
end

function M.isBusy(state, sp)
  return sp ~= nil and (state.busy or {})[sp] == true
end

local function sortedKeys(set)
  local list = {}
  for k in pairs(set) do list[#list + 1] = k end
  table.sort(list)
  return list
end

-- Which role each species is spent in up-tree (princess parent of some
-- step / drone parent of some step). Exposed standalone so c0-equivalent
-- setup and tests can inspect it without re-deriving buildTarget.
function M.parentRoles(steps)
  local princessParent, droneParent = {}, {}
  for _, step in ipairs(steps or {}) do
    princessParent[step.princess] = true
    droneParent[step.drone] = true
  end
  return princessParent, droneParent
end

-- buildTarget(state, sp) — how full to stock a species. Target species only
-- needs to be REACHED (1 princess, 0 drones); every other species keeps
-- full reserve PLUS one surplus unit in each role it is spent in.
function M.buildTarget(state, sp)
  local minP = state.minPrincesses or 1
  local minD = state.minDrones or 8
  if sp == state.target then return 1, 0 end
  local princessParent, droneParent = M.parentRoles(state.steps)
  return minP + (princessParent[sp] and 1 or 0), minD + (droneParent[sp] and 1 or 0)
end

function M.princessSurplus(state, sp)
  local minP = state.minPrincesses or 1
  return M.bankOf(state.banks or {}, sp).purePrincesses > minP
end

function M.droneSurplus(state, sp)
  local minD = state.minDrones or 8
  return M.bankOf(state.banks or {}, sp).pureDrones > minD
end

function M.hasCarrierPrincess(state, sp) -- nV
  return ((state.convertible or {})[sp] or 0) >= 1
end

function M.hasCarrierDrone(state, sp) -- nW
  return ((state.convertibleDrones or {})[sp] or 0) >= 1
end

function M.canSupplyPrincess(state, sp)
  return M.princessSurplus(state, sp) or M.hasCarrierPrincess(state, sp)
end

function M.canSupplyDrone(state, sp)
  return M.droneSurplus(state, sp) or M.hasCarrierDrone(state, sp)
end

-- FOUNDATION FIRST (user 2026-12-02: "the current bees used as the
-- foundation [need] a reliable bank, otherwise it has no foundation to
-- climb from"): a mutation only runs once BOTH parent species hold their
-- bank, >= minPrincesses pure princesses and >= minDrones pure drones (1/16).
-- Until then the parents' own bank jobs (base phase grow / convert, the
-- step tiers) and the spare-capacity bank fill run instead. A fertility-1
-- parent (state.fert1, e.g. Rocky) can't grow its drones by grows, so one
-- pure drone is its bank here.
function M.foundationBanked(state, sp)
  local h = M.bankOf(state.banks or {}, sp)
  local minP, minD = state.minPrincesses or 1, state.minDrones or 8
  if (state.fert1 or {})[sp] then minD = 1 end
  return h.purePrincesses >= minP and h.pureDrones >= minD
end

-- A x B -> X, spending a PURE parent only when that species has a surplus
-- (user 2026-12-02, Kenny: "Why wasn't wintry banked first?"). canSupply*
-- also says yes for a CARRIER; the parent spec then looked for the pure key
-- first, so the White mutation loaded Wintry's ONLY pure princess (still in
-- cargo, not yet in the bank chest) while a Wintry carrier sat unused, and
-- the Wintry bank was gone. carrierOnly = the reserve is never spent.
function M.mutateJob(state, A, B, X)
  return { type = "mutate", princess = A, drone = B, result = X,
           princessCarrierOnly = not M.princessSurplus(state, A) or nil,
           droneCarrierOnly = not M.droneSurplus(state, B) or nil }
end

-- c2's predicate: target already has a pure princess.
function M.reachedTarget(state)
  return M.bankOf(state.banks or {}, state.target).purePrincesses >= 1
end

-- a FREE hybrid princess to seed X carriers with (user rule, 2026-11-30:
-- free princesses and drones are what different trees share; a banked
-- princess only restocks her own bank). The carrier species with the most
-- free carrier princesses, not X itself (ties by name).
local function spareCarrier(state, X)
  local best, bn = nil, 0
  for _, sp in ipairs(sortedKeys(state.convertible or {})) do
    local n = state.convertible[sp] or 0
    if sp ~= X and n > bn then best, bn = sp, n end
  end
  return best
end
M._spareCarrier = spareCarrier

-- X has carrier DRONES but no carrier princess, and no surplus pure
-- princess of its parent to seed one: cross a free hybrid princess with an
-- X drone (pure surplus first, else a carrier). Her daughter carries X
-- ~50% of the time; fix (V x W) then breeds pure X. (Bobby, 2026-11-30:
-- Majestic P1 D0 W24 waited on a surplus Noble princess while 2 of 5
-- apiaries idled.)
local function carrierSeedJob(state, X)
  local S = spareCarrier(state, X)
  if not S then return nil end
  return { type = "seedCarrier", species = X, carrier = S, pureDrone = M.droneSurplus(state, X) }
end

-- bpj: one job that raises X's pure PRINCESS count.
function M.buildPrincessJob(state, X, A, B)
  local h = M.bankOf(state.banks or {}, X)
  local haveV, haveW = M.hasCarrierPrincess(state, X), M.hasCarrierDrone(state, X)
  -- convert BEFORE fix (2026-11-28, deviates from legacy's order): a carrier
  -- princess x a PURE drone gives a pure princess ~50% of the time, x a
  -- carrier drone (fix) only ~25%. Legacy tried fix first whenever both
  -- carriers existed; on hardware that burned 20 fix loads toward Noble/
  -- Majestic while 6-17 pure drones of that species sat banked. fix stays the
  -- bootstrap for when no pure drone exists yet.
  -- the convert's pure drone must be SURPLUS once X has its reserve princess
  -- (2026-11-30, Bobby: "convert Diligent" at exactly 16 reserve drones
  -- looped on "no D:Diligent"): grow the surplus drone first
  if haveV and h.pureDrones >= 1 then
    if h.purePrincesses < (state.minPrincesses or 1) or M.droneSurplus(state, X) then
      return { type = "convert", to = X }
    end
    return { type = "grow", species = X }
  end
  if h.purePrincesses < 1 and haveV and haveW then return { type = "fix", species = X } end
  if haveW and not haveV and M.princessSurplus(state, A) then
    -- a PURE X drone (surplus) makes every daughter carry X; with X's drones
    -- exactly at reserve, grow X first (see replenishJob, Molly's White)
    if not M.droneSurplus(state, X) and h.purePrincesses >= 1 and h.pureDrones >= 1
        and not (state.fert1 or {})[X] then
      return { type = "grow", species = X, seedDrone = true }
    end
    return { type = "seedPrincess", species = X, princess = A, pureDrone = M.droneSurplus(state, X) or nil }
  end
  if haveV and not haveW and M.droneSurplus(state, B) then
    return { type = "seedDrone", species = X, drone = B }
  end
  if not haveV and not haveW and M.canSupplyPrincess(state, A) and M.canSupplyDrone(state, B)
      and M.foundationBanked(state, A) and M.foundationBanked(state, B) then
    return M.mutateJob(state, A, B, X)
  end
  -- (no free-hybrid rung here: a princess need is replenishJob rung 3's,
  -- which serves the species with NO princess first)
  return nil
end

-- bdj: one job that raises X's pure DRONE count.
-- richest surplus pure-princess species other than X (deterministic)
local function spareDonor(state, X)
  local donor, best = nil, 0
  local minP = state.minPrincesses or 1
  for _, sp in ipairs(sortedKeys(state.banks or {})) do
    local extra = M.bankOf(state.banks, sp).purePrincesses - minP
    if sp ~= X and extra > best then donor, best = sp, extra end
  end
  return donor
end
M._spareDonor = spareDonor

function M.buildDroneJob(state, X, A, B)
  local h = M.bankOf(state.banks or {}, X)
  local haveV, haveW = M.hasCarrierPrincess(state, X), M.hasCarrierDrone(state, X)
  -- FERTILITY-1 X (state.fert1, set by the world: every free pure X princess
  -- has active fertility 1, e.g. Rocky / Ancient): a pure x pure GROW spends
  -- one drone and returns one, forever. (Written 2026-11-30 while chasing
  -- Bobby's slow Noble grows -- Noble turned out fertile, its grows were
  -- just serial; the rule stands for real fertility-1 species.) Breed the drones from FERTILE
  -- carriers instead: fix (V x W, ~25% pure, fertile litters), and seed V
  -- carrier princesses from a spare princess x a W:X drone to feed it.
  if (state.fert1 or {})[X] then
    if haveV and haveW then return { type = "fix", species = X } end
    if haveW then
      local donor = spareDonor(state, X)
      if donor then return { type = "seedPrincess", species = X, princess = donor } end
    end
  end
  if h.purePrincesses >= 1 and h.pureDrones >= 1 then return { type = "grow", species = X } end
  if haveV and haveW then return { type = "fix", species = X } end
  if haveW and M.princessSurplus(state, X) then return { type = "growDrone", species = X } end
  if haveV and not haveW and M.droneSurplus(state, B) then
    return { type = "seedDrone", species = X, drone = B }
  end
  if haveW and not haveV and M.princessSurplus(state, A) then
    return { type = "seedPrincess", species = X, princess = A }
  end
  if not haveV and not haveW and M.canSupplyPrincess(state, A) and M.canSupplyDrone(state, B)
      and M.foundationBanked(state, A) and M.foundationBanked(state, B) then
    return M.mutateJob(state, A, B, X)
  end
  if haveW and not haveV then return carrierSeedJob(state, X) end
  return nil
end

-- c3: Phase 1 — base banks, deterministic (sorted) order. Returns the
-- FIRST base-species issue found: {type="convert",to=} / {type="blocked",
-- need=} / {type="grow",species=} — or nil if every used base is already
-- satisfied (proceed to c4 / Phase 2).
function M.basePhaseJob(state)
  local usedBase = {}
  for _, step in ipairs(state.steps or {}) do
    if (state.baseSpecies or {})[step.princess] then usedBase[step.princess] = true end
    if (state.baseSpecies or {})[step.drone] then usedBase[step.drone] = true end
  end
  -- a base another apiary is already restocking (APIARY CLAIMS above)
  for b in pairs(usedBase) do if M.isBusy(state, b) then usedBase[b] = nil end end

  for _, b in ipairs(sortedKeys(usedBase)) do
    local have = M.bankOf(state.banks or {}, b)
    local minP = state.minPrincesses or 1
    local bp, bd = M.buildTarget(state, b)
    -- a princess parent still short of its extra (step) princess mints it
    -- from a spare princess with TWO surplus pure drones (seedPrincess, then
    -- convert): grow them first, else the convert stalls at the bank
    if have.purePrincesses < bp and not M.hasCarrierPrincess(state, b) then bd = bd + 2 end
    if have.purePrincesses < minP then
      if M.hasCarrierPrincess(state, b) and have.pureDrones >= 1 then
        return { type = "convert", to = b }
      end
      return { type = "blocked", need = "pristine princess of '" .. b .. "'" }
    end
    if have.pureDrones < bd and have.pureDrones >= 1 then
      return { type = "grow", species = b }
    end
  end
  return nil
end

-- c4 (single step): which tier of ONE step is unmet, matching nextJob's
-- tier order exactly:
--   1. purePrincesses < hard reserve         -> "princess_reserve" (bpj)
--   2. X~=target AND pureDrones < sp+surplus -> "drones"           (bdj)
--   3. purePrincesses < princess-surplus-owed -> "princess_surplus" (bpj)
-- Returns a tier string, or nil if this step's bank already meets its
-- build target (X is fully stocked -> Phase 2 should try the NEXT step).
-- REPLENISH (new, 2026-11-28 -- a deliberate fix, NOT in legacy): the
-- climb deadlocks when a species needed as a PRINCESS parent sits at
-- exactly its reserve (purePrincesses == minPrincesses). seedPrincess/
-- mutate need a SURPLUS princess, and basePhaseJob only converts when a
-- species is strictly BELOW the reserve. Forestry gives one princess per
-- queen, so pure princesses can't just be "grown" in number; the only
-- way to mint one is convert: a carrier princess (V:b) x one pure drone
-- (D:b), ~50% pure. That spends a carrier and one SURPLUS drone, never
-- the reserve. Observed on the live robot: legacy and the rewrite both sat
-- at `blocked: no actionable job (replan)` holding Forest P=1 (reserve),
-- a V:Forest carrier princess and 64 pure Forest drones.
-- Only consulted as a fallback when deepestUnmetStep finds nothing, so
-- it never pre-empts a job the climb could already run.
--
-- Second rung (same day, seen in-game toward Majestic): the stuck parent
-- has NO carrier princess to convert, only carrier DRONES (W:b), and the
-- step's own princess species has no surplus either. But seeding a
-- carrier princess doesn't need that particular species: any SURPLUS pure
-- princess queen x a W:b drone yields a V:b carrier ~50% of the time, which
-- the convert rung (or fix) then turns pure. Uses the species with the
-- most surplus princesses (ties by name), so the reserve is never spent.
function M.replenishJob(state)
  local princessParent = M.parentRoles(state.steps)
  local stuck = sortedKeys(princessParent)
  for _, b in ipairs(stuck) do
    if not M.isBusy(state, b) and not M.princessSurplus(state, b) and M.hasCarrierPrincess(state, b)
        and M.droneSurplus(state, b) then
      return { type = "convert", to = b }
    end
  end
  -- richest surplus princess species, deterministic
  local donor, best = nil, 0
  local minP = state.minPrincesses or 1
  for _, sp in ipairs(sortedKeys(state.banks or {})) do
    local extra = M.bankOf(state.banks, sp).purePrincesses - minP
    if extra > best then donor, best = sp, extra end
  end
  if donor then
    for _, b in ipairs(stuck) do
      -- a SURPLUS PURE b drone works too (2026-11-30, Bobby from scratch:
      -- Forest P=1 at reserve, 17 pure Forest drones, no Forest hybrid ->
      -- blocked for 20 rounds) and is preferred: the daughter then ALWAYS
      -- carries b (a hybrid W:b drone passes b only half the time)
      if b ~= donor and not M.isBusy(state, b) and not M.princessSurplus(state, b) and not M.hasCarrierPrincess(state, b)
          and (M.droneSurplus(state, b) or M.hasCarrierDrone(state, b)) then
        -- GROW THE SURPLUS DRONE FIRST (2026-12-02, Molly: 5 rounds of
        -- Meadows x a White/Meadows carrier drone gave 4 plain Meadows
        -- princesses; White sat at exactly 16 pure drones, all reserve):
        -- b's own pure princess x a pure b drone returns her plus pure
        -- drones, and the next seed then takes a PURE drone (always carries b)
        local hb = M.bankOf(state.banks or {}, b)
        if not M.droneSurplus(state, b) and hb.purePrincesses >= 1 and hb.pureDrones >= 1
            and not (state.fert1 or {})[b] then
          return { type = "grow", species = b, seedDrone = true }
        end
        return { type = "seedPrincess", species = b, princess = donor, pureDrone = M.droneSurplus(state, b) }
      end
    end
  end
  -- Third rung (2026-11-29, in-game toward Cultivated): no species has a
  -- spare PURE princess (every one is a bank princess, never bred away), but
  -- a free HYBRID princess exists. Cross her with X's drones (pure X surplus
  -- first, else X-carrier drones): her offspring princess carries X, and the
  -- convert rung then makes it pure. Walks the steps in order (deepest needs
  -- first), then the stuck princess parents.
  local carriers = {}
  for sp, n in pairs(state.convertible or {}) do if n >= 1 then carriers[#carriers + 1] = sp end end
  table.sort(carriers)
  local candidates = {}
  for _, step in ipairs(state.steps or {}) do candidates[#candidates + 1] = step.result end
  for _, b in ipairs(stuck) do candidates[#candidates + 1] = b end
  for _, X in ipairs(candidates) do
    local h = M.bankOf(state.banks or {}, X)
    if not M.isBusy(state, X) and h.purePrincesses < minP and not M.hasCarrierPrincess(state, X)
        and (M.droneSurplus(state, X) or M.hasCarrierDrone(state, X)) then
      for _, S in ipairs(carriers) do
        if S ~= X then
          return { type = "seedCarrier", species = X, carrier = S, pureDrone = M.droneSurplus(state, X) }
        end
      end
    end
  end
  return nil
end

function M.unmetTier(state, step)
  local X = step.result
  local have = M.bankOf(state.banks or {}, X)
  local rp = (X == state.target) and 1 or (state.minPrincesses or 1)
  local sp, sd = M.buildTarget(state, X)

  if have.purePrincesses < rp then return "princess_reserve" end
  if X ~= state.target and have.pureDrones < sd then return "drones" end
  if have.purePrincesses < sp then return "princess_surplus" end
  return nil
end

-- c4 (whole phase): walks steps in topological order exactly like legacy's
-- Phase 2 loop — for EACH step, determine its tier, build the job for that
-- tier, and return the first NON-NIL job. Critically, if a step's tier is
-- unmet but buildPrincessJob/buildDroneJob can't yet act on it (a parent
-- still needs building), the loop moves on to the NEXT step rather than
-- blocking immediately — matching legacy's `if job then return job end`
-- inside the same for-loop (not "stop at the first unmet tier").
-- TWO PASSES (2026-11-30, Bobby stuck 30 rounds toward Machinist): a
-- parent's "princess_surplus" tier exists only to feed its child step, so
-- every step's reserve / drones tiers go first and the surplus tiers after.
-- In one pass the parent (earlier in the tree) won: seedPrincess Industrious
-- made a Diligent/Industrious princess, the next round Diligent's surplus
-- convert took her (she counts as a Diligent carrier) back to Diligent, and
-- Industrious' fix (that princess x one of 48 carrier drones) never ran.
-- Same loop Noble <-> Imperial.
function M.deepestUnmetStep(state)
  for pass = 1, 2 do
    for _, step in ipairs(state.steps or {}) do
      local tier = not M.isBusy(state, step.result) and M.unmetTier(state, step)
      if tier and (tier == "princess_surplus") == (pass == 2) then
        local X, A, B = step.result, step.princess, step.drone
        local job
        if tier == "princess_reserve" or tier == "princess_surplus" then
          job = M.buildPrincessJob(state, X, A, B)
        else
          job = M.buildDroneJob(state, X, A, B)
        end
        if job then return { step = step, tier = tier, job = job } end
      end
      -- this step's bank is satisfied for now (or nothing on hand can
      -- advance it yet) -> continue up the tree to the next step.
    end
  end
  return nil
end

-- NOTE: no composed `nextJob(state)` convenience function lives in this
-- module. The registered graph (core/nodes/s1.lua) calls reachedTarget/
-- basePhaseJob/deepestUnmetStep individually (one per mermaid node:
-- c2/c3/c4), so a composed function here would never be exercised by
-- production code -- it would only be dead weight. The equivalent
-- composition IS still exercised, as a legacy-parity check, by
-- s1_scheduler_core_test.lua's own local `nextJob` helper (test-local,
-- not part of this module's surface).

return M

--[[
  s1.lua — the S1 subgraph (chooseParentsMutate) + Visit1, from
  docs/rainbow_traitmax_flow.md:

    Climb --> Visit1["...visitApiary(onNewBees = ChooseParentsMutate)"]
    Visit1 --> S1
    subgraph S1["chooseParentsMutate() = nextJob + jobParentSpec + fetch"]
      c0 --> c2{"target pure princess exists?"}
      c2 -->|yes| cDone["job = done"]
      c2 -->|no| c3{"base below princess reserve?"}
      c3 -->|1: yes+carrier| cConv | -->|1: yes+no carrier| cBlock | -->|2| cGrow | -->|3: no| c4
      c4 -->|1/2/3| bpj / bdj
      bpj/bdj --> spec --> dir --> rescheck -->|yes| fetchFree |->|no| fetchTrip
    end
    S1 --> Enq1

  DEVIATION FROM THE SKETCH (documented, not silent — same pattern as
  Gap #4/#9): the sketch draws cConv/cBlock/cGrow (c3's base-phase outputs)
  as leaves that skip straight past spec/dir/rescheck. The real legacy
  code does NOT skip this — `fetchJobParents`/`jobParentSpec` handle
  convert/grow identically to mutate (bee_keeper_manager.lua:1466-1553);
  a convert/grow job that never went through spec/fetch could never
  resolve its parents. This build routes EVERY job-producing node
  (cDone/cConv/cBlock/cGrow/c4) through `spec` uniformly, matching the
  real fetch mechanism; `spec` itself is what actually diverges done/
  blocked (nil spec -> straight to Enq1) from an actionable job (dir ->
  rescheck -> fetch): jobParentSpec legitimately returns nil for "done"
  and "blocked" job types (see s1_parent_spec.lua), so those two skip
  dir/rescheck/fetch naturally through spec's own guard, matching the
  chart's intent (a done/blocked job has no parents to go fetch) without
  needing separate short-circuit edges out of cDone/cBlock.

  Node shapes:
    - c0/cDone/cConv/cBlock/cGrow/c4/spec/dir: ACTION nodes -- each does
      one real unit of (free, in-memory) work and stores its result on
      ctx.state, then unconditionally advances (single always-guard edge).
    - c2/c3Route/rescheck: pure DECISION nodes.
    - fetchFree/fetchTrip: ACTION nodes (fetchTrip is the one node in this
      whole subgraph that costs real travel/slot-queries, per the cost
      model). Both have a single always-guard edge to Enq1 -- a genuine
      forward transition (like the chart's kept `Bank --> Reach` edge),
      not a "not yet" pop.
    - Visit1: ACTION node whose `run` drives a full nested VISIT
      sub-traversal (ex -> ... -> a VISIT leaf) via Engine.step in a loop,
      then unconditionally advances to c0 -- exactly what "visitApiary()"
      means as one macro-step from S1's point of view.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local Visit = require("core.nodes.visit")
local Scheduler = require("core.nodes.s1_scheduler_core")
local ParentSpec = require("core.nodes.s1_parent_spec")
local Fetch = require("core.nodes.s1_fetch")

-- ---------------------------------------------------------------------
-- Visit1: drives the whole VISIT subgraph (core/nodes/visit.lua) as one
-- macro-step via the shared Visit.runToRest driver (see that module's own
-- header note -- this is the "onNewBees" slot the design doc describes,
-- concretely: whatever S1's OWN node chain does once this pops back to
-- it, not a callback threaded through visit.lua), then always proceeds
-- into S1's entry (c0).
-- ---------------------------------------------------------------------

Registry.define({
  name = "Visit1",
  run = function(ctx)
    local steps = Visit.runToRest(ctx, "ex")
    return string.format("visitApiary complete (%d internal step(s))", steps)
  end,
  children = { { to = "c0", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- c0: build the scheduler's state snapshot (free -- re-derives from
-- census data Scan/VISIT already gathered, no new travel/query).
-- ---------------------------------------------------------------------

Registry.define({
  name = "c0",
  run = function(ctx) return ctx.world.buildSchedulerState(ctx) end,
  children = { { to = "c2", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- c2: target pure princess exists?
-- ---------------------------------------------------------------------

Registry.define({
  name = "c2",
  children = {
    { to = "cDone", guard = function(ctx) return Scheduler.reachedTarget(ctx.state.s1) end },
    { to = "c3", guard = function(ctx) return not Scheduler.reachedTarget(ctx.state.s1) end },
  },
})

Registry.define({
  name = "cDone",
  run = function(ctx) ctx.state.currentJob = { type = "done" }; return "job = done" end,
  children = { { to = "spec", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- c3: base-phase job (Phase 1 of nextJob). Computes once, routes on the
-- result's type via c3Route.
-- ---------------------------------------------------------------------

Registry.define({
  name = "c3",
  run = function(ctx)
    local job = Scheduler.basePhaseJob(ctx.state.s1)
    ctx.state.s1BaseJob = job
    if not job then return "base phase satisfied -- proceed to climb" end
    return "base phase job: " .. job.type
  end,
  children = { { to = "c3Route", guard = G.always } },
})

Registry.define({
  name = "c3Route",
  children = {
    { to = "cConv", guard = function(ctx) return ctx.state.s1BaseJob ~= nil and ctx.state.s1BaseJob.type == "convert" end },
    { to = "cBlock", guard = function(ctx) return ctx.state.s1BaseJob ~= nil and ctx.state.s1BaseJob.type == "blocked" end },
    { to = "cGrow", guard = function(ctx) return ctx.state.s1BaseJob ~= nil and ctx.state.s1BaseJob.type == "grow" end },
    { to = "c4", guard = function(ctx) return ctx.state.s1BaseJob == nil end },
  },
})

Registry.define({
  name = "cConv",
  run = function(ctx) ctx.state.currentJob = ctx.state.s1BaseJob; return "job = convert (base)" end,
  children = { { to = "spec", guard = G.always } },
})

-- LOOKAHEAD (user, 2026-11-30: "if spare capacity, then breed up"): an
-- apiary with no job for the current climb target works on the NEXT targets'
-- trees (robot_world.lookaheadJob: lowest priority, never a species of the
-- current target's tree). nil = no lookahead job either (or no world hook).
local function lookahead(ctx, reason)
  if not ctx.world.lookaheadJob then return nil end
  local job, X, why = ctx.world.lookaheadJob(ctx)
  if not job then return nil end
  ctx.state.currentJob = job
  return string.format("job = %s (LOOKAHEAD %s, %s; spare capacity: %s)", job.type, tostring(X),
    tostring(why), reason)
end

Registry.define({
  name = "cBlock",
  run = function(ctx)
    local need = ctx.state.s1BaseJob.need
    local la = lookahead(ctx, "current target blocked on " .. tostring(need))
    if la then return la end
    ctx.state.currentJob = ctx.state.s1BaseJob
    return "job = blocked: " .. need
  end,
  children = { { to = "spec", guard = G.always } },
})

Registry.define({
  name = "cGrow",
  run = function(ctx) ctx.state.currentJob = ctx.state.s1BaseJob; return "job = grow (base)" end,
  children = { { to = "spec", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- c4: Phase 2 -- deepest unmet step, dispatches to buildPrincessJob /
-- buildDroneJob internally (both already unit-tested standalone in
-- s1_scheduler_core_test.lua; this node just surfaces the result).
-- ---------------------------------------------------------------------

Registry.define({
  name = "c4",
  run = function(ctx)
    local unmet = Scheduler.deepestUnmetStep(ctx.state.s1)
    if unmet then
      ctx.state.currentJob = unmet.job
      return string.format("job = %s (step %s, tier %s)", unmet.job.type, unmet.step.result, unmet.tier)
    end
    -- fallback before conceding: replenish a princess parent stuck at its
    -- reserve (see s1_scheduler_core.replenishJob)
    local rep = Scheduler.replenishJob(ctx.state.s1)
    if rep then
      ctx.state.currentJob = rep
      if rep.type == "convert" then
        return string.format("job = convert (replenish %s princesses: at reserve, carrier available)", rep.to)
      end
      if rep.type == "grow" then
        return string.format("job = grow (replenish %s: a surplus pure drone first, so the seed princess always carries it)",
          rep.species)
      end
      if rep.type == "seedCarrier" then
        return string.format("job = seedCarrier (%s carrier princess x %s %s drone: offspring princess carries %s)",
          rep.carrier, rep.pureDrone and "pure" or "carrier", rep.species, rep.species)
      end
      return string.format("job = seedPrincess (replenish %s carriers via surplus %s princess)",
        rep.species, rep.princess)
    end
    -- every open job is already running in another apiary (APIARY CLAIMS,
    -- s1_scheduler_core.isBusy): this apiary has no parallel use case
    local busy = {}
    for sp in pairs(ctx.state.s1.busy or {}) do busy[#busy + 1] = sp end
    table.sort(busy)
    local la = lookahead(ctx, #busy > 0 and ("taken this round: " .. table.concat(busy, ", "))
      or "no actionable job for the current target")
    if la then return la end
    if #busy > 0 then
      table.sort(busy)
      local need = "idle: no parallel job (taken this round: " .. table.concat(busy, ", ") .. ")"
      ctx.state.currentJob = { type = "blocked", need = need }
      return "job = blocked: " .. need
    end
    ctx.state.currentJob = { type = "blocked", need = "no actionable job (replan)" }
    return "job = blocked: no actionable job (replan)"
  end,
  children = { { to = "spec", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- spec / dir / rescheck / fetchFree / fetchTrip
-- ---------------------------------------------------------------------

Registry.define({
  name = "spec",
  run = function(ctx)
    local spec = ParentSpec.jobParentSpec(ctx.state.currentJob)
    ctx.state.currentJobSpec = spec
    if not spec then return "no parents to fetch (job=" .. ctx.state.currentJob.type .. ")" end
    return string.format("parent spec: p=%s d=%s", spec.pKey, spec.dKey)
  end,
  children = {
    { to = "Enq1", guard = function(ctx) return ctx.state.currentJobSpec == nil end },
    { to = "dir", guard = function(ctx) return ctx.state.currentJobSpec ~= nil end },
  },
})

Registry.define({
  name = "dir",
  run = function(ctx)
    local dir = ParentSpec.direction(ctx.state.currentJobSpec)
    ctx.state.currentJobDirection = dir
    return string.format("direction: allele1=%s allele2=%s", tostring(dir.allele1), tostring(dir.allele2))
  end,
  children = { { to = "rescheck", guard = G.always } },
})

Registry.define({
  name = "rescheck",
  children = {
    { to = "fetchFree", guard = Fetch.canFetchFree },
    { to = "fetchTrip", guard = function(ctx) return not Fetch.canFetchFree(ctx) end },
  },
})

Registry.define({
  name = "fetchFree",
  run = function(ctx)
    ctx.state.parentsReady = true
    return "using resident cargo directly -- zero storage travel"
  end,
  children = { { to = "Enq1", guard = G.always } },
})

Registry.define({
  name = "fetchTrip",
  run = function(ctx) return ctx.world.fetchJobParents(ctx) end,
  children = { { to = "Enq1", guard = G.always } },
})

-- ---------------------------------------------------------------------
-- Enq1 / Chk1 / Bank -- closes out the climb loop:
--   S1 --> Enq1["enqueueBreedingJob()"]
--   Enq1 --> Chk1{"targetSpeciesMetBankingReq()?"}
--   Chk1 -->|target allele reached| Bank["buildPerfectBeeBank()"]
--   Bank --> Reach
-- Chk1's "not yet" branch is a leaf (per Gap #1) -- next tick's Mode/T11
-- naturally redescends into Climb while state still calls for it.
-- ---------------------------------------------------------------------

Registry.define({
  name = "Enq1",
  run = function(ctx) return ctx.world.enqueueBreedingJob(ctx) end,
  children = { { to = "Chk1", guard = G.always } },
})

Registry.define({
  name = "Chk1",
  children = {
    { to = "Bank", guard = function(ctx) return ctx.world.targetSpeciesMetBankingReq(ctx) end },
    -- "not yet": no matching child -> Chk1 rests as a leaf (Gap #1 pop).
  },
})

Registry.define({
  name = "Bank",
  run = function(ctx) return ctx.world.buildPerfectBeeBank(ctx) end,
  children = { { to = "Reach", guard = G.always } },
})

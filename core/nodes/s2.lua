--[[
  s2.lua — the SPREAD LOOP: Sel2/Visit2/S2 subgraph + Enq2/Chk2/Cross2, from
  docs/rainbow_traitmax_flow.md:

    Reach --> Sel2["selectNextTargetSpecies() -- pop next reachable species"]
    Sel2 --> Visit2["...visitApiary(onNewBees = ChooseParentsImprint)"]
    Visit2 --> S2
    subgraph S2["chooseParentsImprint() = runPerfectSite selection"]
      q1["workingTrait = leftmost not-yet-fixed trait"]
      q1 --> q2["princess = prefer an X-carrier"]
      q1 --> q3{"any X-carrier already has the working good allele?"}
      q3 -->|no -> INTRODUCE| q4["drone = the PERFECT donor"]
      q3 -->|yes -> HOMOZYGIZE| q5["drone = best X-carrier that has it"]
    end
    S2 --> Enq2["enqueueBreedingJob()"]
    Enq2 --> Chk2{"targetSpeciesBanked()?"}
    Chk2 -->|yes| Cross2["crossbreedPerfectOntoTarget()"]

  Mirrors s1.lua's shape exactly (same pattern, half the size since S2's
  internal logic -- s2_combine_core.lua / s2_pair_select.lua -- is already
  fully unit-tested standalone):
    - Sel2/Visit2/q1/Enq2/Cross2: ACTION nodes.
    - q3: pure DECISION node (the chart's own drawn shape -- unlike S1's
      c2/c3/c4 which needed a `spec` node to unify job-type handling, S2
      has no job-type polymorphism, so q3 routes directly to q4/q5).
    - Chk2: pure DECISION node, leaf on "not yet" (Gap #1 pop, same as
      Chk1) -- next tick's Reach naturally redescends into Sel2 while
      state still calls for it.
    - Visit2: same nested-VISIT-traversal pattern as Visit1.
--]]

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local G = require("core.engine.guards")
local Select = require("core.nodes.s2_pair_select")

Registry.define({
  name = "Sel2",
  run = function(ctx) return ctx.world.selectNextTargetSpecies(ctx) end,
  children = {
    -- Same "only proceed if a target was actually selected" guard shape
    -- Climb uses -- an exhausted round-robin cursor means nothing to
    -- spread onto this tick, so Sel2 rests as a leaf (Gap #1).
    { to = "Visit2", guard = function(ctx) return ctx.state.currentSpreadTarget ~= nil end },
  },
})

Registry.define({
  name = "Visit2",
  run = function(ctx)
    local steps = 0
    local name = "ex"
    while name do
      local result = Engine.step(ctx, name)
      steps = steps + 1
      name = result.next
      if steps > 32 then
        error("Visit2: VISIT sub-traversal exceeded 32 steps -- check visit.lua for a cycle")
      end
    end
    return string.format("visitApiary complete (%d internal step(s))", steps)
  end,
  children = { { to = "q1", guard = G.always } },
})

-- q1: workingTrait = leftmost not-yet-fixed trait. Reads ctx.state.combinePool
-- (the cargo bee pool for the current spread target, gathered by Visit2's
-- onNewBees callback in a later pass -- for now populated directly by the
-- world backend, see fake_world.lua's gatherCombinePool-equivalent) and
-- ctx.state.combineOpts (target/traitOrder/isGood/speciesKey).
--
-- DEVIATION FROM THE SKETCH (documented, same pattern as S1's spec/dir
-- routing note): legacy's runPerfectSite checks `Combine.isDone(pool,
-- opts)` and returns "perfected" BEFORE ever selecting a pair
-- (bee_keeper_manager.lua:573-578) -- the sketch's q1-->q2 edge doesn't
-- draw this short-circuit. computeWorkingTrait already returns nil when
-- done (s2_combine_core.workingTrait's documented nil-when-done
-- contract), so q1 routes straight to Enq2 in that case instead of
-- crashing q2/q3 on a nil workingTrait/workingIndex.
Registry.define({
  name = "q1",
  run = function(ctx) return ctx.world.computeWorkingTrait(ctx) end,
  children = {
    { to = "Enq2", guard = function(ctx) return ctx.state.workingTrait == nil end },
    { to = "q2", guard = function(ctx) return ctx.state.workingTrait ~= nil end },
  },
})

-- q2: princess selection. Per the chart, q1 fans out to BOTH q2 and q3
-- (they run off the same workingTrait, independently) -- modeled here as
-- q2 always following q1 (single always-guard edge), with q3 reached via
-- q2's own single edge, matching the engine's one-child-per-decide model
-- while preserving "both q2 and q3's work happens every time q1 does."
Registry.define({
  name = "q2",
  run = function(ctx) return ctx.world.selectImprintPrincess(ctx) end,
  children = { { to = "q3", guard = G.always } },
})

Registry.define({
  name = "q3",
  children = {
    { to = "q5", guard = function(ctx)
        return Select.anyCarrierHasGoodAllele(ctx.state.combinePool or {}, ctx.state.combineOpts, ctx.state.workingTrait)
      end },
    { to = "q4", guard = function(ctx)
        return not Select.anyCarrierHasGoodAllele(ctx.state.combinePool or {}, ctx.state.combineOpts, ctx.state.workingTrait)
      end },
  },
})

Registry.define({
  name = "q4",
  run = function(ctx) return ctx.world.selectIntroduceDrone(ctx) end,
  children = { { to = "Enq2", guard = G.always } },
})

Registry.define({
  name = "q5",
  run = function(ctx) return ctx.world.selectHomozygizeDrone(ctx) end,
  children = { { to = "Enq2", guard = G.always } },
})

Registry.define({
  name = "Enq2",
  run = function(ctx) return ctx.world.enqueueBreedingJob(ctx) end,
  children = { { to = "Chk2", guard = G.always } },
})

Registry.define({
  name = "Chk2",
  children = {
    { to = "Cross2", guard = function(ctx) return ctx.world.targetSpeciesBanked(ctx) end },
    -- "not yet": no matching child -> Chk2 rests as a leaf (Gap #1 pop).
  },
})

Registry.define({
  name = "Cross2",
  run = function(ctx) return ctx.world.crossbreedPerfectOntoTarget(ctx) end,
  -- leaf: pops to caller (next tick's Reach/Sel2 re-enters), per Gap #1.
})

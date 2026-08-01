--[[
  visit_guards.lua — pure predicates for the VISIT subgraph
  (docs/rainbow_traitmax_flow.md's `ex`/`newb` decision edges).

  Each predicate is `function(ctx) -> boolean`, reads ONLY ctx.state (never
  ctx.world, never mutates), and is exported + unit-tested individually
  (see visit_guards_test.lua) so a guard can be reasoned about, moved, or
  reused without dragging its node's `run` logic along with it — that's the
  "separate unit-testable module" requirement for every conditional in the
  chart, applied to a cluster of small pure functions instead of one file
  per function (kept together because they all read the same VISIT-local
  state shape: ctx.state.cargo / ctx.state.currentSite / ctx.state.bank).

  Expected ctx.state shape this cluster depends on:
    ctx.state.cargo          -- { [slot] = stack-or-nil }, size cargoSize
    ctx.state.cargoSize      -- number (mirrors world.cargoSize; nodes don't
                                 reach into ctx.world from a guard)
    ctx.state.currentSite    -- { x, z, output = {...} }
    ctx.state.honeyCount     -- number: robot's OWN analyze-fuel reserve
    ctx.state.config         -- { minFreeSlotsBeforeDiscard = 3 (default) }

  NB on `needsHoney` / the mermaid's "no honey in apiary" edge label: the
  ported function (legacy `restockHoney`, bee_keeper_manager.lua:2841) tops
  up the ROBOT's own cargo honeySlot (analyze fuel), not the apiary's honey
  — analyzeWorkingSlots/scanNewBees is what consumes it, one unit per bee
  analyzed. The sketch's edge label is the user's original hand-drawn
  wording; the actual trigger this guard checks is `ctx.state.honeyCount`,
  which is what the ported function reads/refills.
--]]

local M = {}

-- Counts occupied / free cargo slots. Exposed (not just used internally) so
-- a node's `run` can reuse the exact same counting logic a guard used to
-- decide to run it — no drift between "why we discarded" and "what we saw".
function M.cargoOccupied(ctx)
  local n = 0
  for _, stack in pairs(ctx.state.cargo or {}) do
    if stack then n = n + 1 end
  end
  return n
end

function M.cargoFreeSlots(ctx)
  local size = ctx.state.cargoSize or 0
  return size - M.cargoOccupied(ctx)
end

-- ex --> |cargo full| ins
function M.isCargoFull(ctx)
  return M.cargoFreeSlots(ctx) <= 0
end

-- newb --> |no honey in apiary| honey
-- ("apiary" per the sketch's label; actually the robot's own analyze-fuel
-- reserve -- see the file header note above.)
function M.needsHoney(ctx)
  return (ctx.state.honeyCount or 0) <= 0
end

-- newb --> |"2: working storage under space pressure"| disc
-- Ported from legacy runQualitySite's gate (bee_keeper_manager.lua:813):
-- `freeSlots < (config.minFreeSlotsBeforeDiscard or 3)`.
function M.isWorkingPressured(ctx)
  local threshold = (ctx.state.config and ctx.state.config.minFreeSlotsBeforeDiscard) or 3
  return M.cargoFreeSlots(ctx) < threshold
end

return M

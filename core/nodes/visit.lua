--[[
  visit.lua — the VISIT subgraph: docs/rainbow_traitmax_flow.md's
  `visitApiary(onNewBees)` cluster, REUSED by every phase (init/climb/spread).

    ex["extractInputOutputBees()"] -->|cargo full| ins["depositToStorage()"]
    ex --> newb["scanNewBees()"]
    newb -->|no honey in apiary| honey["refuelFromHoneyBarrel()"]
    newb -->|"1: cargo full"| ins
    newb -->|"2: working storage under space pressure"| disc["discardSurplus()"]
    -- 3: ok, room to spare -> newb itself is the leaf, pops with no discard.

  All five nodes are ACTION nodes (each calls exactly one ctx.world method,
  see core/world/interface.md) wired with guards from visit_guards.lua.
  `ins`, `honey`, and `disc` are LEAVES (no children) per Gap #1 — they pop
  back to whichever caller descended into VISIT (init/Climb/Sel2's next
  tick), no explicit return edge needed.

  `onNewBees` (the mermaid subgraph's parameter — chooseParentsMutate for the
  climb loop, chooseParentsImprint for the spread loop, a no-op for Init) is
  NOT wired here as a literal callback. NOTE ON SCOPE (documented,
  deliberate): neither `chooseParentsMutate` nor `chooseParentsImprint` is
  an actual legacy function — those are design-doc NAMES for what S1/S2
  (core/nodes/s1.lua's/s2.lua's own registered node chains) already do
  once VISIT pops back to them. Per the chart, `newb`'s three branches are
  honey/insert/discard; what happens on the "ok, no pressure" pop is the
  CALLER's concern (the next node the popped stack resumes into, wired via
  each caller's own `children`), not newb's own children or a callback
  parameter threaded through this file. This file only registers VISIT's
  five internal nodes.

  M.runToRest(ctx, startName) is the ONE shared "drive VISIT to a rest"
  driver — the actual concrete duplication the design doc's Gap #2 calls
  out (three near-identical extract/scan/honey clusters in the original
  sketch) is this loop, which core/nodes/s1.lua's Visit1 and
  core/nodes/s2.lua's Visit2 both need. Exporting it here, once, instead
  of each caller hand-rolling its own copy of the same while-loop.
--]]

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local G = require("core.engine.guards")
local VG = require("core.nodes.visit_guards")

local M = {}

-- Drives the VISIT subgraph (ex -> ... -> a VISIT leaf) via Engine.step in
-- a loop, starting from `startName` (always "ex" in practice — every
-- caller enters VISIT the same way). Returns the number of internal steps
-- taken. Shared by Visit1 (core/nodes/s1.lua) and Visit2 (core/nodes/s2.lua)
-- so the loop body exists exactly once, not duplicated per caller.
function M.runToRest(ctx, startName)
  -- mc/run already visited this housing at the start of its descent (to see
  -- whether a queen is working there before planning anything): no second
  -- harvest + cargo read for the same stop
  local site = ctx.state.currentSite
  if site and ctx.state.visitedSite ~= nil
      and ctx.state.visitedSite == (site.name or (tostring(site.x) .. ":" .. tostring(site.z))) then
    return 0
  end
  local steps = 0
  local name = startName
  while name do
    local result = Engine.step(ctx, name)
    steps = steps + 1
    name = result.next
    if steps > 32 then -- guards a mis-wired VISIT cycle; VISIT has 5 nodes
      error("visit.runToRest: VISIT sub-traversal exceeded 32 steps -- check visit.lua for a cycle")
    end
  end
  return steps
end

Registry.define({
  name = "ex",
  run = function(ctx) return ctx.world.extractInputOutputBees(ctx) end,
  children = {
    { to = "ins", guard = VG.isCargoFull },
    { to = "newb", guard = G.always },
  },
})

Registry.define({
  name = "ins",
  run = function(ctx) return ctx.world.depositToStorage(ctx) end,
  -- leaf: pops to caller, per Gap #1.
})

Registry.define({
  name = "newb",
  run = function(ctx) return ctx.world.scanNewBees(ctx) end,
  children = {
    { to = "honey", guard = VG.needsHoney },
    { to = "ins", guard = VG.isCargoFull },
    { to = "disc", guard = VG.isWorkingPressured },
    -- 3: ok, room to spare -> no child guard passes -> newb rests as the leaf.
  },
})

Registry.define({
  name = "honey",
  run = function(ctx) return ctx.world.refuelFromHoneyBarrel(ctx) end,
  -- leaf: pops to caller, per Gap #1.
})

Registry.define({
  name = "disc",
  run = function(ctx) return ctx.world.discardSurplus(ctx) end,
  -- leaf: pops to caller, per Gap #1.
})

return M

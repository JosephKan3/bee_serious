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
  NOT wired here. Per the chart, `newb`'s three branches are honey/insert/
  discard; what happens on the "ok, no pressure" pop is the CALLER's
  concern (the next node the popped stack resumes into), not newb's own
  children. This file only registers VISIT's five internal nodes.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local VG = require("core.nodes.visit_guards")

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

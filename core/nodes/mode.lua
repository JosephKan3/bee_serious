--[[
  mode.lua — Mode dispatch + the climb-loop entry chain, from
  docs/rainbow_traitmax_flow.md:

    Mode{"mainCycle() -- dispatch on site.mode"}
    Mode -->|Rainbow| R8["rainbowCollect() ..."] --> Climb
    Mode -->|Species Crossing| R9["speciesClimb() ..."] --> Climb
    Mode -->|Rainbow TraitMaxxing| T11{"perfectBeeBanked()? ..."}
    T11 -->|No banked perfect bee| T7["shortestMutatePathToPerfectAlleles()"]
    T7 --> Climb["selectNextParentSpecies() -- pop the deepest unmet step"]
    T11 -->|Yes, perfect bee banked| Reach["getAllReachableSpecies()"]

  Node shapes:
    - Mode: pure DECISION (three mutually-exclusive mode guards; only one
      can pass since ctx.state.currentSite.mode holds a single value).
    - R8/R9/T7/Reach: ACTION nodes (real ctx.world calls), each with a
      single always-guard edge to what the chart draws next.
    - T11: pure DECISION (perfectBeeBanked() gate, see mode_guards.lua).
    - Climb: ACTION node (selectNextParentSpecies -- an in-memory decision
      the chart still draws as an action, since it "pops" a step off
      state), then unconditionally advances into Visit1/S1 (core/nodes/s1.lua)
      -- see Climb --> Visit1 in the chart.
    - Reach: ACTION node, still a LEAF (no children) -- Sel2/S2 (the spread
      loop) aren't migrated yet, so per Gap #1 this is a legitimate "not
      yet" resting point, not a bug.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local MG = require("core.nodes.mode_guards")

Registry.define({
  name = "Mode",
  children = {
    { to = "R8", guard = G.eq("state.currentSite.mode", "rainbow") },
    { to = "R9", guard = G.eq("state.currentSite.mode", "species") },
    { to = "T11", guard = G.eq("state.currentSite.mode", "traitmax") },
  },
})

Registry.define({
  name = "R8",
  run = function(ctx) return ctx.world.rainbowCollect(ctx) end,
  children = { { to = "Climb", guard = G.always } },
})

Registry.define({
  name = "R9",
  run = function(ctx) return ctx.world.speciesClimb(ctx) end,
  children = { { to = "Climb", guard = G.always } },
})

Registry.define({
  name = "T11",
  children = {
    { to = "T7", guard = G.negate(MG.perfectBeeBanked) },
    { to = "Reach", guard = MG.perfectBeeBanked },
  },
})

Registry.define({
  name = "T7",
  run = function(ctx) return ctx.world.shortestMutatePathToPerfectAlleles(ctx) end,
  children = { { to = "Climb", guard = G.always } },
})

Registry.define({
  name = "Climb",
  run = function(ctx) return ctx.world.selectNextParentSpecies(ctx) end,
  children = {
    -- Only proceed into Visit1/S1 if a step was actually popped
    -- (currentClimbTarget set this run). An empty climbSteps list means
    -- nothing to climb toward this tick -- Climb rests as a leaf (Gap #1).
    { to = "Visit1", guard = function(ctx) return ctx.state.currentClimbTarget ~= nil end },
  },
})

-- Reach: leaf for now -- Sel2/S2 (the spread loop) land in a later pass.
Registry.define({
  name = "Reach",
  run = function(ctx) return ctx.world.getAllReachableSpecies(ctx) end,
})

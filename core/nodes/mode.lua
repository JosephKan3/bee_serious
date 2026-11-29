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
    - Reach: ACTION node, then unconditionally advances into Sel2/S2
      (core/nodes/s2.lua) -- see Reach --> Sel2 in the chart.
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

-- modeLabel stamped on ctx.state.currentSite each dispatch -- ported
-- concept from legacy's own per-mode modeLabel convention
-- (bee_keeper_manager.lua:3320-3337, e.g. "traitmax/acquire" vs
-- "traitmax/combine" so the dashboard "never leaves you guessing why a
-- 'traitmax' site is running mutation steps"). Purely UI/diagnostic
-- metadata -- read by sim/ui_draw.lua's panel, never by any decision.
Registry.define({
  name = "R8",
  run = function(ctx)
    if ctx.state.currentSite then ctx.state.currentSite.modeLabel = "rainbow" end
    return ctx.world.rainbowCollect(ctx)
  end,
  children = { { to = "Climb", guard = G.always } },
})

Registry.define({
  name = "R9",
  run = function(ctx)
    if ctx.state.currentSite then ctx.state.currentSite.modeLabel = "species" end
    return ctx.world.speciesClimb(ctx)
  end,
  children = { { to = "Climb", guard = G.always } },
})

-- perfect bee banked: the species-keyed rule (config.perfectSpecies, the
-- sim) OR the backend's genome rule (world.perfectBeeBanked: enough bees
-- homozygous-good on every coverable trait, any species -- hardware)
local function perfectBanked(ctx)
  if MG.perfectBeeBanked(ctx) then return true end
  return ctx.world.perfectBeeBanked ~= nil and ctx.world.perfectBeeBanked(ctx) == true
end

Registry.define({
  name = "T11",
  children = {
    { to = "T7", guard = G.negate(perfectBanked) },
    { to = "Reach", guard = perfectBanked },
  },
})

Registry.define({
  name = "T7",
  run = function(ctx)
    -- "traitmax/acquire" (still climbing toward the donor set) vs
    -- "traitmax/combine" would need T11's OWN gate re-evaluated after
    -- T7 runs to distinguish -- T7 only ever runs on the "not yet
    -- banked" branch, so "acquire" is always correct here (matches
    -- legacy's own two-phase split, bee_keeper_manager.lua:3322-3327).
    if ctx.state.currentSite then ctx.state.currentSite.modeLabel = "traitmax/acquire" end
    return ctx.world.shortestMutatePathToPerfectAlleles(ctx)
  end,
  children = {
    -- every donor banked (set by the world's T7): combine them into the
    -- perfect bee (core/nodes/pb.lua). Backends that never set it climb.
    { to = "Visit3", guard = function(ctx) return ctx.state.donorsBanked == true end },
    { to = "Climb", guard = function(ctx) return ctx.state.donorsBanked ~= true end },
  },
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

Registry.define({
  name = "Reach",
  run = function(ctx)
    if ctx.state.currentSite then ctx.state.currentSite.modeLabel = "traitmax/combine" end
    return ctx.world.getAllReachableSpecies(ctx)
  end,
  children = { { to = "Sel2", guard = G.always } },
})

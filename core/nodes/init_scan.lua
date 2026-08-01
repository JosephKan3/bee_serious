--[[
  Init/scan nodes — the mermaid chart's very first chain:

    Start(["initializeInventory()"]) --> Scan["scanAllStorage() ..."]
    Scan --> Init["visitAllApiaries() -- extract + refuel every apiary once"]
    Init --> Mode{"mainCycle() -- dispatch on site.mode"}

  Each of Start/Scan/Init is an ACTION node: it calls exactly one
  ctx.world method (see core/world/interface.md), records the returned
  status, then unconditionally advances via a single always-guard edge --
  matching the chart, which draws these as a plain unbranched chain, not a
  decision.

  `Mode` itself is registered in core/nodes/mode.lua, NOT here — it grew
  real Rainbow/Species/Traitmax branches, so per this file's original
  design note it split out into its own file once that happened.

  File is named for the CHAIN it registers, not one single node -- these
  three are small and always run together, so one file matching the mermaid
  chart's own "Reusable apiary visit" style grouping (see docs) is more
  readable than three near-empty files.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")

Registry.define({
  name = "Start",
  run = function(ctx) return ctx.world.initializeInventory(ctx) end,
  children = {
    { to = "Scan", guard = G.always },
  },
})

Registry.define({
  name = "Scan",
  run = function(ctx) return ctx.world.scanAllStorage(ctx) end,
  children = {
    { to = "Init", guard = G.always },
  },
})

Registry.define({
  name = "Init",
  run = function(ctx) return ctx.world.visitAllApiaries(ctx) end,
  children = {
    { to = "Mode", guard = G.always },
  },
})

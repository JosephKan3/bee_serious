--[[
  Sim Runner (modular engine).
  --------------------------------------------
  Runs the new node-graph engine (core/engine/*) against the fake world
  (sim/world/fake_world.lua) instead of legacy/bee_keeper_sim.lua's
  monolithic manager. Wired so far: Start -> Scan -> Init -> Mode -> (mode
  dispatch: R8/R9/T11-T7) -> Climb (leaf) / Reach (leaf) -- see
  core/nodes/init_scan.lua, core/nodes/mode.lua, and
  docs/rainbow_traitmax_flow.md. Climb and Reach are still leaves (S1/S2
  aren't migrated yet), so the engine correctly stops there (a "not yet"
  decision leaf, per Gap #1) instead of erroring or guessing a branch.

  Usage:
    lua sim/run.lua

  Every call to Engine.step is printed as one line: the node-name PATH it
  descended through this step, the node it rested at, the status string
  `run` returned (or "(decision, no run)" for a leaf), and the world's
  running move/slot-query counters -- so the movement/inventory cost model
  from docs/rainbow_traitmax_flow.md is visible from the very first steps,
  not something you have to take on faith.
--]]

package.path = "./?.lua;" .. package.path

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")

-- Registers every node this slice knows about. Requiring each file is
-- enough -- they call Registry.define at load time.
require("core.nodes.init_scan")
require("core.nodes.mode")

local world = FakeWorld.newBackend()
local ctx = Context.new(world, {
  -- Mode dispatch needs a current site + mode to pick a branch; seeded here
  -- since Start/Scan/Init don't populate it yet (that's runCycle's
  -- per-site loop, not migrated -- see core/world/interface.md's
  -- currentSite note).
  currentSite = { mode = "rainbow" },
  bank = {},
  config = {},
})

print("=== Modular sim runner -- init/scan + mode dispatch chain ===")
print()

local startName = "Start"
local stepNum = 0

while startName do
  stepNum = stepNum + 1
  local result = Engine.step(ctx, startName)
  Context.record(ctx, result)

  local statusText = result.status or "(decision, no run -- resting leaf)"
  print(string.format(
    "[step %d] path=%s  node=%s  status=%q",
    stepNum, table.concat(result.path, " -> "), result.node, statusText))
  print(string.format(
    "          world stats: moves=%d  slotQueries=%d",
    world._fake.stats.moves, world._fake.stats.slotQueries))

  if not result.next then
    print()
    print(string.format("Resting at '%s' -- no child guard matched (nothing wired past it yet).",
      result.node))
    break
  end
  startName = result.next
end

print()
print("=== ctx.state snapshot ===")
print(string.format("cargo slots occupied: %d", (function()
  local n = 0
  for _, s in pairs(ctx.state.cargo or {}) do if s then n = n + 1 end end
  return n
end)()))
print(string.format("storage species tracked: %d", (function()
  local n = 0
  for _ in pairs((ctx.state.storage or {}).census or {}) do n = n + 1 end
  return n
end)()))
print(string.format("apiaries visited: %d", (function()
  local n = 0
  for _ in pairs(ctx.state.apiaries or {}) do n = n + 1 end
  return n
end)()))

--[[
  Sim Runner (modular engine).
  --------------------------------------------
  Runs the new node-graph engine (core/engine/*) against the fake world
  (sim/world/fake_world.lua) instead of legacy/bee_keeper_sim.lua's
  monolithic manager. Wired so far: the full climb loop --
  Start -> Scan -> Init -> Mode -> (dispatch: R8/R9/T11-T7) -> Climb ->
  Visit1 -> S1 (chooseParentsMutate) -> Enq1 -> Chk1 -> Bank -> Reach --
  see core/nodes/init_scan.lua, mode.lua, visit.lua, s1.lua, and
  docs/rainbow_traitmax_flow.md. The spread loop (S2/Sel2 onward) isn't
  migrated yet, so the engine correctly rests at Reach (a "not yet"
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
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")

-- Seeded so the climb loop has real work to do: Forest x Wintry -> Common
-- is the one breeding step, with Forest/Wintry already stocked to surplus
-- (both the census the scheduler reads AND the physical working-store
-- stock fetchJobParents must actually find and pull).
local world = FakeWorld.newBackend({
  reachableSpecies = { "Common" },
  breedingSteps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
  baseSpecies = { Forest = true, Wintry = true },
})
world._fake.pureCensus.Forest = { purePrincesses = 3, pureDrones = 12 }
world._fake.pureCensus.Wintry = { purePrincesses = 3, pureDrones = 12 }
local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
world._fake.storageSlots[workingKey] = {
  [1] = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1, analyzed = true },
  [2] = { name = "forestry:bee_drone", species = "Wintry", pure = true, size = 64, analyzed = true },
}

local ctx = Context.new(world, {
  -- Mode dispatch needs a current site + mode to pick a branch; seeded here
  -- since Start/Scan/Init don't populate it yet (that's runCycle's
  -- per-site loop, not migrated -- see core/world/interface.md's
  -- currentSite note).
  currentSite = { mode = "rainbow", x = 0, z = 0, output = {} },
  bank = {},
  config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
})

print("=== Modular sim runner -- full climb loop ===")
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

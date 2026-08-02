--[[
  Sim Runner (modular engine).
  --------------------------------------------
  Runs the new node-graph engine (core/engine/*) against the fake world
  (sim/world/fake_world.lua) instead of legacy/bee_keeper_sim.lua's
  monolithic manager. The FULL diagram from docs/rainbow_traitmax_flow.md
  is wired, entered at the true top: Start -> Scan -> Init -> Cycle
  (proximity-ordered multi-site sweep, mirrors legacy runCycle) -> per
  site: Mode -> (dispatch: R8/R9/T11-T7) -> Climb -> Visit1 -> S1
  (chooseParentsMutate) -> Enq1 -> Chk1 -> Bank -> Reach -> Sel2 -> Visit2
  -> S2 (chooseParentsImprint) -> Enq2 -> Chk2 -> Cross2 -- see
  core/nodes/{init_scan,cycle,mode,visit,s1,s2}.lua.

  This run demonstrates TWO apiary sites in TRAITMAX mode, seeded far
  apart so the proximity-ordered sweep and real Manhattan-distance
  movement costs are visible in the printed move/slot-query counters, not
  just asserted in a test. The perfect-bee species is already banked (T11
  true) for both sites, so each site's Mode descent skips straight
  through the climb loop into the spread loop, imprinting one trait
  before resting at Chk2 (not yet fully perfected after one pass -- the
  next real-world tick's Cycle/Mode/Reach/Sel2 would continue it).

  Usage:
    lua sim/run.lua

  Every call to Engine.step is printed as one line: the node-name PATH it
  descended through this step, the node it rested at, the status string
  `run` returned (or "(decision, no run)" for a leaf), and the world's
  running move/slot-query counters -- so the movement/inventory cost model
  from docs/rainbow_traitmax_flow.md is visible from the very first steps,
  not something you have to take on faith. Because Cycle drives its own
  per-site sub-traversal internally (like Visit1/Visit2 do for VISIT), the
  top-level trace shows ONE line for the whole multi-site sweep -- its own
  printed status summarizes how many sites/steps ran underneath.
--]]

package.path = "./?.lua;" .. package.path

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")

-- Registers every node in the full diagram. Requiring each file is
-- enough -- they call Registry.define at load time.
require("core.nodes.init_scan")
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")
require("core.nodes.s2")
require("core.nodes.cycle")

-- Two traitmax sites, seeded FAR apart (0,0) and (30,0), plus a storage
-- position off to the side -- makes the proximity-ordering and real
-- movement cost visible in the printed trace, not just asserted in tests.
local combinePool = {
  { _princess = true, species = { active = "Common", inactive = "Y" }, size = { active = "bad", inactive = "bad" } },
  { _princess = false, species = { active = "Common", inactive = "Y" }, size = { active = "bad", inactive = "bad" } },
  { _princess = false, species = { active = "Z", inactive = "W" }, size = { active = "good", inactive = "good" } },
}
local world = FakeWorld.newBackend({
  apiaries = {}, -- Init's own apiary walk isn't the focus of this demo
  storagePositions = { { x = -5, z = 0 } },
  reachableSpecies = { "Common" },
  combineTraitOrder = { "size" },
  combineIsGood = function(_, v) return v == "good" end,
  combineSpeciesKey = function(v) return v end,
  combinePools = { Common = combinePool },
})

local ctx = Context.new(world, {
  bank = { Common = { purePrincesses = 1, pureDrones = 8 } }, -- T11 sees this as already banked
  config = {
    perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
    -- Cycle proximity-orders these from wherever Init left the robot --
    -- listed here in a deliberately "bad" order (far first) to show the
    -- sweep isn't just visiting config-list order.
    sites = {
      { name = "siteFar", x = 30, z = 0, mode = "traitmax", output = {} },
      { name = "siteNear", x = 2, z = 0, mode = "traitmax", output = {} },
    },
  },
})

print("=== Modular sim runner -- full diagram, multi-site proximity sweep ===")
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

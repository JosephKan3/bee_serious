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

  This run demonstrates a RAINBOW-mode site backed by the REAL committed
  mutation graph (legacy/bee_mutations.dat -- the actual 538-mutation GTNH
  dataset, loaded via core/nodes/mutation_graph_core.lua), plus a second
  TRAITMAX-mode site seeded far apart so the proximity-ordered sweep and
  real Manhattan-distance movement costs are visible in the printed
  move/slot-query counters, not just asserted in a test. R8 picks the
  real shallowest-unbanked-first target over the real graph (not a fixed
  species list) -- see fake_world.lua's `mutationGraph` opt-in path.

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
local MG = require("core.nodes.mutation_graph_core")

-- Registers every node in the full diagram. Requiring each file is
-- enough -- they call Registry.define at load time.
require("core.nodes.init_scan")
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")
require("core.nodes.s2")
require("core.nodes.cycle")

-- Load the REAL committed mutation graph (538 mutations, 18 base leaves --
-- see mutation_graph_core_test.lua's own real-data validation). Falls
-- back to nil (fake_world's simplified fixed-list path) if the file isn't
-- found relative to cwd, so this demo still runs from any working directory.
local realGraph
do
  local f = io.open("legacy/bee_mutations.dat", "r")
  if f then
    local serialized = f:read("*a"); f:close()
    local ok, g = pcall(MG.parse, serialized)
    if ok then realGraph = g end
  end
end

-- Two sites: a RAINBOW site (real graph, real target selection) and a
-- TRAITMAX site (spread loop demo), seeded FAR apart so the proximity-
-- ordering and real movement cost are visible in the printed trace.
local combinePool = {
  { _princess = true, species = { active = "Common", inactive = "Y" }, size = { active = "bad", inactive = "bad" } },
  { _princess = false, species = { active = "Common", inactive = "Y" }, size = { active = "bad", inactive = "bad" } },
  { _princess = false, species = { active = "Z", inactive = "W" }, size = { active = "good", inactive = "good" } },
}
-- Real graph has 18 base leaves; each needs its own princess+drone slot in
-- the working store, so the storage chest needs enough room for all of
-- them plus headroom for mutation output -- well above the usual 27-slot
-- single-chest default.
local storageSlotCount = realGraph and 64 or 27

local world = FakeWorld.newBackend({
  apiaries = {}, -- Init's own apiary walk isn't the focus of this demo
  storagePositions = { { x = -5, z = 0 } },
  storageSlotCount = storageSlotCount,
  mutationGraph = realGraph, -- nil-safe: fake_world falls back to reachableSpecies if this is nil
  reachableSpecies = { "Common" }, -- fallback list, only consulted if realGraph didn't load
  combineTraitOrder = { "size" },
  combineIsGood = function(_, v) return v == "good" end,
  combineSpeciesKey = function(v) return v end,
  combinePools = { Common = combinePool },
})

-- Seed EVERY base leaf as owned pure stock, BOTH in the census (what the
-- scheduler/target-selector reads) AND as real physical stock in the
-- working store (what fetchJobParents actually pulls from) -- both are
-- required, or a job can be planned but never fetched. Also gives each
-- leaf a healthy drone reserve (12, above the scheduler's default
-- minDrones=8) so the very first job is a real `mutate`, not a `grow`
-- bootstrapping step (see s1_scheduler_core.lua's tier logic -- a species
-- below reserve is grown before ever being spent toward a mutation).
--
-- BUG FIXED (previously): this only ever set pureCensus for the FIRST
-- leaf found (a stray `break`), and even after fixing that to cover all
-- 18 leaves, pureCensus alone was never enough -- the census and the
-- physical storage slots fetchJobParents reads are two SEPARATE data
-- structures (see fake_world.lua's own header note on why), and only
-- the census was being seeded. A real mutate job could be PLANNED (the
-- scheduler saw enough census reserve) but never FETCHED (no physical
-- stack existed to pull), so parentsReady stayed false and breeding
-- silently never happened -- exactly what you saw.
if realGraph then
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  local slot = 1
  for leaf in pairs(realGraph.leaves) do
    world._fake.pureCensus[leaf] = { purePrincesses = 3, pureDrones = 12 }

    local princessStack = { name = "forestry:bee_princess", species = leaf, pure = true, size = 1, analyzed = true }
    local droneStack = { name = "forestry:bee_drone", species = leaf, pure = true, size = 64, analyzed = true }
    world._fake.storageSlots[workingKey][slot] = princessStack
    world._fake.workingSlotsByKey["P:" .. leaf] = { { pos = "working", stack = princessStack, slot = slot } }
    slot = slot + 1
    world._fake.storageSlots[workingKey][slot] = droneStack
    world._fake.workingSlotsByKey["D:" .. leaf] = { { pos = "working", stack = droneStack, slot = slot } }
    slot = slot + 1
  end
end

local ctx = Context.new(world, {
  bank = { Common = { purePrincesses = 1, pureDrones = 8 } }, -- T11 sees this as already banked (traitmax site)
  config = {
    perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
    -- Cycle proximity-orders these from wherever Init left the robot --
    -- listed here in a deliberately "bad" order (far first) to show the
    -- sweep isn't just visiting config-list order.
    sites = {
      { name = "siteFar", x = 30, z = 0, mode = "traitmax", output = {} },
      { name = "siteNear", x = 2, z = 0, mode = "rainbow", output = {} },
    },
  },
})

print("=== Modular sim runner -- full diagram, real mutation graph, multi-site sweep ===")
print(string.format("real graph loaded: %s", realGraph and
  string.format("yes (%d leaves)", (function() local n = 0; for _ in pairs(realGraph.leaves) do n = n + 1 end; return n end)())
  or "no (falling back to fixed reachableSpecies list)"))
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
print(string.format("bred offspring this run: %s", (function()
  -- enqueueBreedingJob (Enq1) actually breeds real offspring for `mutate`
  -- jobs via genetics_core.mate when a real mutationGraph is set and both
  -- parents were resident -- see core/nodes/genetics_core.lua and
  -- genetics_integration_test.lua for scenarios that reliably reach this
  -- (this particular demo run may or may not have reached a mutate job,
  -- depending on which real donor/rainbow path the fixpoint picked).
  for _, slot in pairs(world._fake.apiarySlots) do
    if slot.bredOffspring then
      return string.format("yes -- species=%s pure=%s", tostring(slot.bredOffspring.species),
        tostring(slot.bredOffspring.pure))
    end
  end
  return "none this run (see genetics_integration_test.lua for a scenario that reliably reaches one)"
end)()))

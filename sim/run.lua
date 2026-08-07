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

  Seeds a RAINBOW-mode site backed by the REAL committed mutation graph
  (legacy/bee_mutations.dat -- the actual 538-mutation GTNH dataset,
  loaded via core/nodes/mutation_graph_core.lua) plus a second
  TRAITMAX-mode site, seeded far apart so the proximity-ordered sweep and
  real Manhattan-distance movement costs are visible.

  Usage:
    lua sim/run.lua [ui] [cycles=N] [WxH]

  ui       show the live grid dashboard (sim/ui_draw.lua, this codebase's
           equivalent of legacy bee_keeper_ui.lua's live view) instead of
           the plain per-step trace. Redraws on every Engine.step,
           including nested steps inside Cycle/Visit1/Visit2's own
           internal loops (see core/engine/engine.lua's Engine.onStep).
  cycles=N how many full Start->...->Cycle sweeps to run (default 1
           without ui, 20 with ui -- a single sweep is over almost
           instantly, so ui mode defaults to enough cycles to actually
           watch something happen).
  WxH      dashboard grid size, e.g. "70x22" (only meaningful with "ui").
           Without this, the grid auto-fits your real terminal.

  Without "ui": every call to Engine.step is printed as one line -- the
  node-name PATH it descended through this step, the node it rested at,
  the status string `run` returned, and the world's running
  move/slot-query counters -- so the movement/inventory cost model from
  docs/rainbow_traitmax_flow.md is visible from the very first steps.

  Pacing: a 0.5s delay is inserted after every step, EXCEPT a step that
  itself walked the robot (world._fake.stats.moves increased during that
  step -- see fake_world.lua's walkTo). Movement steps run back-to-back
  at full speed; every other step (a decision, a scan/breed/deposit
  action, etc.) pauses so the trace/dashboard is watchable instead of
  scrolling past instantly.
--]]

package.path = "./?.lua;" .. package.path

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")
local MG = require("core.nodes.mutation_graph_core")
local Status = require("core.nodes.status_core")

-- Registers every node in the full diagram. Requiring each file is
-- enough -- they call Registry.define at load time.
require("core.nodes.init_scan")
require("core.nodes.visit")
require("core.nodes.mode")
require("core.nodes.s1")
require("core.nodes.s2")
require("core.nodes.cycle")

-- ============================================================
-- Pacing
-- ============================================================

-- Busy-wait sleep, accurate to real wall-clock time on Windows PUC-Lua
-- (os.clock() is wall time here, not CPU time -- verified: a 500ms
-- busy-wait measures ~500ms of real elapsed time via an external
-- timestamp, unlike os.execute()-spawned sleeps which pay ~200-300ms of
-- process-launch overhead per call and would throw off the pacing).
local function sleepSeconds(seconds)
  local t0 = os.clock()
  while os.clock() - t0 < seconds do end
end

local STEP_DELAY_SECONDS = 0.5

-- Delays after a step UNLESS that step itself walked the robot (a
-- movement step, per the request: "walking each step should be
-- excluded"). movesBefore/movesAfter bracket world._fake.stats.moves
-- around the Engine.step call in each onStep handler below.
local function pacedDelay(movesBefore, movesAfter)
  if movesAfter == movesBefore then
    sleepSeconds(STEP_DELAY_SECONDS)
  end
end

-- ============================================================
-- CLI args
-- ============================================================

local uiEnabled = false
local cycles = nil
local gridWidth, gridHeight = nil, nil

for _, a in ipairs({ ... }) do
  local w, h = a:match("^(%d+)x(%d+)$")
  local cyclesArg = a:match("^cycles=(%d+)$")
  if a == "ui" then
    uiEnabled = true
  elseif w then
    gridWidth, gridHeight = tonumber(w), tonumber(h)
  elseif cyclesArg then
    cycles = tonumber(cyclesArg)
  end
end
cycles = cycles or (uiEnabled and 20 or 1)

-- ============================================================
-- World + ctx setup (unchanged from the original single-cycle demo)
-- ============================================================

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
  chargerPos = { x = 0, z = 0 },
  mutationGraph = realGraph, -- nil-safe: fake_world falls back to reachableSpecies if this is nil
  reachableSpecies = { "Common" }, -- fallback list, only consulted if realGraph didn't load
  combineTraitOrder = { "size" },
  combineIsGood = function(_, v) return v == "good" end,
  combineSpeciesKey = function(v) return v end,
  combinePools = { Common = combinePool },
})

-- Seed EVERY base leaf as owned pure stock, as REAL PHYSICAL STOCK in the
-- working store (what fetchJobParents actually pulls from). world.pureCensus
-- is NOT hand-set separately anymore -- Scan (core/world/interface.md's
-- scanAllStorage) now rebuilds the real P/D/V/W census from this physical
-- stock itself (a genuine fix, not a demo-only shortcut: previously
-- pureCensus was seeded by hand to {3,12} while only 1 physical princess
-- stack existed, which the scheduler correctly refused to ever spend
-- toward a mutation once Scan started deriving census honestly from real
-- stock instead of trusting the hand-set numbers -- a real bug this
-- Scan fix surfaced). Princess stack size 3 (above minPrincesses=1) and
-- drone stack size 12 (above minDrones=8) give the scheduler real surplus
-- to spend, so the very first job is a real `mutate`, not a `grow`
-- bootstrapping step (see s1_scheduler_core.lua's tier logic).
if realGraph then
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  local slot = 1
  for leaf in pairs(realGraph.leaves) do
    local princessStack = { name = "forestry:bee_princess", species = leaf, pure = true, size = 3, analyzed = true }
    local droneStack = { name = "forestry:bee_drone", species = leaf, pure = true, size = 12, analyzed = true }
    world._fake.storageSlots[workingKey][slot] = princessStack
    world._fake.workingSlotsByKey["P:" .. leaf] = { { pos = "working", stack = princessStack, slot = slot } }
    slot = slot + 1
    world._fake.storageSlots[workingKey][slot] = droneStack
    world._fake.workingSlotsByKey["D:" .. leaf] = { { pos = "working", stack = droneStack, slot = slot } }
    slot = slot + 1
  end
end

local sites = {
  { name = "siteFar", x = 30, z = 0, mode = "traitmax", output = {} },
  { name = "siteNear", x = 2, z = 0, mode = "rainbow", output = {} },
}

local ctx = Context.new(world, {
  bank = { Common = { purePrincesses = 1, pureDrones = 8 } }, -- T11 sees this as already banked (traitmax site)
  config = {
    perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
    -- Cycle proximity-orders these from wherever Init left the robot --
    -- listed here in a deliberately "bad" order (far first) to show the
    -- sweep isn't just visiting config-list order.
    sites = sites,
  },
})

-- ============================================================
-- Inventory helpers (world._fake -> UI-shaped { slot, stack } lists)
-- ============================================================

local function listCargoInventory()
  local list = {}
  for slot = 1, world._fake.cargoSize do
    local stack = world._fake.cargo[slot]
    if stack then table.insert(list, { slot = slot, stack = stack }) end
  end
  return list
end

-- nil if the working store hasn't been scanned yet this run (matches
-- legacy's "storage contents are unknown until physically visited"
-- convention -- see ui_core.lua's summarizeStack/storageInventory==nil
-- handling), else the occupied-slot list.
local function listStorageInventory()
  if not ctx.state.storage then return nil end
  local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
  local slots = world._fake.storageSlots[workingKey]
  local list = {}
  for slot = 1, world._fake.storageSlotCount do
    local stack = slots[slot]
    if stack then table.insert(list, { slot = slot, stack = stack }) end
  end
  return list
end

-- ============================================================
-- Plain-trace mode (default) vs. live dashboard mode
-- ============================================================

if uiEnabled then
  local UIDraw = require("sim.ui_draw")
  local width, height = UIDraw.resolveTermSize(gridWidth, gridHeight)
  local extras = {
    chargerPos = world._fake.chargerPos,
    storagePos = world._fake.storagePositions[1],
    bankPos = world._fake.bankPositions[1],
  }

  UIDraw.beginScreen()

  local function draw()
    UIDraw.draw(sites, world._fake.navPos, extras, Status.get(),
      world._fake.energy / world._fake.maxEnergy, width, height,
      listCargoInventory(), listStorageInventory())
  end

  -- Fires on EVERY Engine.step, including nested steps inside Cycle's/
  -- Visit1's/Visit2's own internal loops (see core/engine/engine.lua's
  -- header note on Engine.onStep) -- so the dashboard animates at the
  -- same "one redraw per real unit of work" granularity legacy's
  -- Status.onChange achieved by being called deep inside every
  -- procedural function, without this codebase's node files needing to
  -- import/call status_core.lua themselves.
  --
  -- Pacing: lastKnownMoves is updated at the END of every onStep call
  -- (nested or top-level), so by the time onStep fires for a given step,
  -- it holds world._fake.stats.moves exactly as it was BEFORE that
  -- step's own run() executed -- correctly attributing each step's own
  -- movement delta even through Visit1/Visit2/Cycle's nested calls
  -- (each nested step fires its own onStep and updates this before its
  -- parent macro-step's onStep ever fires).
  local lastKnownMoves = world._fake.stats.moves
  Engine.onStep = function(result)
    Status.setStep(string.format("%s: %s", result.node, result.status or "(decision)"))
    draw()
    local movesAfter = world._fake.stats.moves
    pacedDelay(lastKnownMoves, movesAfter)
    lastKnownMoves = movesAfter
  end

  local ok, err = pcall(function()
    for _ = 1, cycles do
      local name = "Start"
      while name do
        local result = Engine.step(ctx, name)
        name = result.next
      end
    end
  end)

  Engine.onStep = nil
  UIDraw.endScreen()

  if not ok then
    print("Sim errored: " .. tostring(err))
    os.exit(1)
  end

  print(string.format("Done -- %d cycle(s). Drone ended at (%d,%d).",
    cycles, world._fake.navPos.x, world._fake.navPos.z))
  os.exit(0)
end

-- ---- Plain trace mode ----

print("=== Modular sim runner -- full diagram, real mutation graph, multi-site sweep ===")
print(string.format("real graph loaded: %s", realGraph and
  string.format("yes (%d leaves)", (function() local n = 0; for _ in pairs(realGraph.leaves) do n = n + 1 end; return n end)())
  or "no (falling back to fixed reachableSpecies list)"))
print()

local stepNum = 0
-- See the ui-mode Engine.onStep above for why a single monotonic cursor
-- correctly attributes each step's own movement delta even through
-- Visit1/Visit2/Cycle's nested Engine.step calls.
local lastKnownMoves = world._fake.stats.moves
Engine.onStep = function(result)
  stepNum = stepNum + 1
  local statusText = result.status or "(decision, no run -- resting leaf)"
  print(string.format(
    "[step %d] path=%s  node=%s  status=%q",
    stepNum, table.concat(result.path, " -> "), result.node, statusText))
  print(string.format(
    "          world stats: moves=%d  slotQueries=%d",
    world._fake.stats.moves, world._fake.stats.slotQueries))
  local movesAfter = world._fake.stats.moves
  pacedDelay(lastKnownMoves, movesAfter)
  lastKnownMoves = movesAfter
end

for cycleNum = 1, cycles do
  if cycles > 1 then print(string.format("--- cycle %d ---", cycleNum)) end
  local name = "Start"
  while name do
    local result = Engine.step(ctx, name)
    name = result.next
  end
end
Engine.onStep = nil

print()
print(string.format("Ran %d cycle(s), resting at Cycle -- no child guard matched (nothing wired past it yet).", cycles))

print()
print("=== ctx.state snapshot ===")
print(string.format("cargo slots occupied: %d", #listCargoInventory()))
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
  -- genetics_integration_test.lua for scenarios that reliably reach this.
  for _, slot in pairs(world._fake.apiarySlots) do
    if slot.bredOffspring then
      return string.format("yes -- species=%s pure=%s", tostring(slot.bredOffspring.species),
        tostring(slot.bredOffspring.pure))
    end
  end
  return "none this run (see genetics_integration_test.lua for a scenario that reliably reaches one)"
end)()))

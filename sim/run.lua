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

  Two RAINBOW-mode sites, backed by the REAL committed mutation graph
  (legacy/bee_mutations.dat -- the actual 538-mutation GTNH dataset,
  loaded via core/nodes/mutation_graph_core.lua), seeded far apart so the
  proximity-ordered sweep and real Manhattan-distance movement costs are
  visible.

  Starting stock: ONLY real Forest and Meadows bees, physically seeded in
  STORAGE (never cargo -- the robot starts with an empty hold and must
  fly out, harvest/analyze, and haul stock back itself, same as a real
  robot would). Their genomes are the REAL wiki+source-verified starting
  stats (core/nodes/allele_values.lua's SPECIES_TEMPLATES -- Forest
  fertility=HIGH(3)/flowering=SLOWER(10), Meadows fertility=NORMAL(2)/
  flowering=SLOWER(10), everything else the real Forestry base default),
  not fabricated placeholder data. From just these two species, the real
  graph makes 54 further species genuinely reachable (Common, Cultivated,
  Noble, and 51 more) -- the robot must actually breed its way there via
  real Mendelian mutation rolls (core/nodes/genetics_core.lua), not a
  hand-seeded shortcut.

  Usage:
    lua sim/run.lua [ui] [verbose] [step] [animate] [cycles=N] [WxH]

  ui       show the live grid dashboard (sim/ui_draw.lua, this codebase's
           equivalent of legacy bee_keeper_ui.lua's live view) instead of
           the plain per-step trace. Redraws on every Engine.step,
           including nested steps inside Cycle/Visit1/Visit2's own
           internal loops (see core/engine/engine.lua's Engine.onStep).
   verbose  after every step, dump EVERYTHING in the simulated world: the
           drone's own status (position/energy/cargo slot count), every
           occupied cargo slot, every occupied storage slot -- item,
           quantity, species, and (when analyzed) the FULL genotype
           trait-state breakdown (GG/Gb/bb per quality trait, colored
           green/red per allele -- see core/nodes/ui_core.lua's
           traitSegments/verboseStackSegments, ported from legacy
           bee_keeper_sim.lua's dumpWorld). Without "ui", prints as plain
           scrolling colored-ANSI text. WITH "ui", it's written using the
           SAME absolute-cursor-position technique as the dashboard
           itself, directly below its frame (never plain scrolling
           print() -- that would corrupt the dashboard's own fixed-
           position redraws, exactly the failure mode legacy's own
           bee_keeper_local_sim_run.lua explicitly built its ui-mode
           verbose sink to avoid -- see sim/run.lua's draw() for details).
  step     pause after EVERY step (including every individual block of a
           walk) and wait for Enter before continuing -- for actually
           debugging a specific stuck/looping decision instead of
           guessing from a paced auto-scroll. Overrides the normal 0.5s
           step pacing and the per-block walk pacing/delay entirely.
           Works with or without "ui". Ctrl+C to abort early.
  animate  opt back INTO the old default of a small per-block delay
           (0.04s) so a long walk visibly steps block-by-block in "ui"
           mode instead of jumping straight to its destination. OFF by
           default now -- movement completes instantly (still redraws
           once at the final position) unless this flag or "step" is
           given, so a long cross-map walk no longer stalls the dashboard
           for real wall-clock seconds just to animate something that
           isn't the actual decision being made. Has no effect without
           "ui" (there's nothing to animate in the plain trace).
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
  scrolling past instantly. "step" replaces this entire scheme with a
  manual Enter-to-continue prompt; "animate" only affects per-block walk
  redraws in "ui" mode (see its own note above) and otherwise leaves this
  pacing as-is.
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

-- Set once CLI args are parsed below (stepEnabled needs to exist before
-- this is defined, since it changes pacedDelay's own behavior). Declared
-- here so pacedDelay's closure can see the later assignment.
local stepEnabled = false

-- "step" mode: block on real user input (Enter) after EVERY step, no
-- auto-timing involved at all -- for actually debugging a specific
-- stuck/looping decision (e.g. "why is siteFar never getting real
-- parents") by walking through it one decision at a time instead of
-- guessing from a paced auto-scroll or waiting through many irrelevant
-- steps to reach the one that matters.
local function waitForStep()
  io.write("-- press Enter to step --")
  io.flush()
  io.read("*l")
end

-- Delays after a step UNLESS that step itself walked the robot (a
-- movement step, per the request: "walking each step should be
-- excluded"). movesBefore/movesAfter bracket world._fake.stats.moves
-- around the Engine.step call in each onStep handler below. In "step"
-- mode, this is bypassed entirely in favor of waitForStep() -- see each
-- Engine.onStep handler below for where that's actually called.
local function pacedDelay(movesBefore, movesAfter)
  if stepEnabled then return end
  if movesAfter == movesBefore then
    sleepSeconds(STEP_DELAY_SECONDS)
  end
end

-- ============================================================
-- CLI args
-- ============================================================

local uiEnabled = false
local verboseEnabled = false
local animateEnabled = false
local cycles = nil
local gridWidth, gridHeight = nil, nil

for _, a in ipairs({ ... }) do
  local w, h = a:match("^(%d+)x(%d+)$")
  local cyclesArg = a:match("^cycles=(%d+)$")
  if a == "ui" then
    uiEnabled = true
  elseif a == "verbose" then
    verboseEnabled = true
  elseif a == "step" then
    stepEnabled = true
  elseif a == "animate" then
    animateEnabled = true
  elseif w then
    gridWidth, gridHeight = tonumber(w), tonumber(h)
  elseif cyclesArg then
    cycles = tonumber(cyclesArg)
  end
end
cycles = cycles or (uiEnabled and 20 or 1)

-- ============================================================
-- World + ctx setup: rainbow climb from REAL Forest+Meadows storage stock
-- ============================================================

local AlleleValues = require("core.nodes.allele_values")
local TraitConfig = require("core.nodes.trait_config")
local Genetics = require("core.nodes.genetics_core")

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

-- Two RAINBOW sites, seeded FAR apart so the proximity-ordering and real
-- movement cost are visible in the printed trace.
local sites = {
  { name = "siteFar", x = 30, z = 0, mode = "rainbow", output = {} },
  { name = "siteNear", x = 2, z = 0, mode = "rainbow", output = {} },
}

-- Modest storage: just the two real base leaves' princess+drone slots,
-- plus real headroom for whatever the robot breeds and hauls back as it
-- climbs -- not artificially inflated for a fixed leaf count.
local world = FakeWorld.newBackend({
  apiaries = {}, -- Init's own apiary walk isn't the focus of this demo
  storagePositions = { { x = -5, z = 0 } },
  storageSlotCount = 40,
  cargoSize = 16,
  chargerPos = { x = 0, z = 0 },
  mutationGraph = realGraph, -- nil-safe: fake_world falls back to reachableSpecies if this is nil
  reachableSpecies = { "Common" }, -- fallback list, only consulted if realGraph didn't load
})

-- Seed ONLY Forest and Meadows as owned pure stock, as REAL PHYSICAL
-- STOCK in the working STORAGE (never cargo -- the robot starts with an
-- empty hold, per the project's fidelity requirement: it must fly out
-- and haul stock back itself, same as a real robot). Each bee's genome
-- is built from its REAL wiki+source-verified starting stats
-- (allele_values.SPECIES_TEMPLATES.Forest/Meadows), not fabricated
-- data -- see that module's header for how these were verified (FTB
-- wiki + the actual GTNH-matched Forestry-4.10.17 source, cross-checked,
-- both agree exactly).
--
-- world.pureCensus is NOT hand-set separately -- Scan
-- (core/world/interface.md's scanAllStorage) rebuilds the real P/D/V/W
-- census from this physical stock itself, honestly.
--
-- Starting stock PER SPECIES is N+10 TOTAL individuals, where N is the
-- number of apiaries (`#sites` -- the dashboard's own "Apiaries:" panel
-- lists exactly this array, same convention legacy uses: config.sites
-- IS the apiary set, see legacy bee_keeper_sim.lua:677's identical
-- `for _, s in ipairs(sites) do world.apiaries[...] end` seeding).
-- N+10 is comfortably above minPrincesses(1)/minDrones(8) for any
-- realistic apiary count, so the scheduler always has real surplus to
-- spend and the climb loop's very first job is a genuine `mutate`, not
-- a `grow` bootstrapping step (see s1_scheduler_core.lua's tier logic).
--
-- REAL FORESTRY STACKING RULES (per the item's actual behavior, not a
-- simplification): a princess/queen item NEVER stacks, regardless of
-- genotype -- every individual princess occupies her own separate slot.
-- A drone item stacks with other GENETICALLY IDENTICAL drones, capped
-- at 64 per slot (matches legacy bee_keeper_sim.lua's own MAX_STACK=64
-- convention). So N+10 princesses means N+10 SEPARATE slots (one bee
-- each), while N+10 drones is a single slot up to 64, spilling into
-- additional slots beyond that cap.
local traitList = { "species" }
for _, t in ipairs(TraitConfig.allTraits) do traitList[#traitList + 1] = t end

local STARTING_STOCK_PER_SPECIES = #sites + 10
local DRONE_MAX_STACK = 64

local workingKey = world._fake._posKey(world._fake.storagePositions[1].x, world._fake.storagePositions[1].z)
local slot = 1
for _, leaf in ipairs({ "Forest", "Meadows" }) do
  local rawGenome = AlleleValues.defaultGenome(AlleleValues.SPECIES_TEMPLATES[leaf])
  local pureGenotype = Genetics.pureGenotypeFromRawGenome(traitList, leaf, rawGenome)

  -- Princesses: N+10 separate single-item slots (never stack).
  world._fake.workingSlotsByKey["P:" .. leaf] = {}
  for _ = 1, STARTING_STOCK_PER_SPECIES do
    local princessStack = { name = "forestry:bee_princess", species = leaf, pure = true,
      size = 1, analyzed = true, _genotype = pureGenotype }
    world._fake.storageSlots[workingKey][slot] = princessStack
    table.insert(world._fake.workingSlotsByKey["P:" .. leaf],
      { pos = "working", stack = princessStack, slot = slot })
    slot = slot + 1
  end

  -- Drones: identical-genotype units stack together, capped at 64 per
  -- slot -- N+10 drones fits in one slot for any apiary count this
  -- demo realistically uses, but still spills into a second slot
  -- correctly if it ever doesn't.
  world._fake.workingSlotsByKey["D:" .. leaf] = {}
  local remaining = STARTING_STOCK_PER_SPECIES
  while remaining > 0 do
    local stackSize = math.min(remaining, DRONE_MAX_STACK)
    local droneStack = { name = "forestry:bee_drone", species = leaf, pure = true,
      size = stackSize, analyzed = true, _genotype = pureGenotype }
    world._fake.storageSlots[workingKey][slot] = droneStack
    table.insert(world._fake.workingSlotsByKey["D:" .. leaf],
      { pos = "working", stack = droneStack, slot = slot })
    slot = slot + 1
    remaining = remaining - stackSize
  end
end

local ctx = Context.new(world, {
  bank = {}, -- nothing banked yet -- the whole point is climbing to earn it
  config = {
    minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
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

-- Same convention, for the physically SEPARATE bank store (see
-- depositToStorage's own header note on why bank is a distinct physical
-- container from working storage, not just a subset of it). Gated on
-- ctx.state.storage (NOT ctx.state.bank -- that field tracks a totally
-- different thing, the per-species BANKED RECORD the `Bank` node writes,
-- not "has the bank chest been physically scanned"): Scan's own
-- scanAllStorage walks BOTH storagePositions and bankPositions in the
-- SAME pass and sets ctx.state.storage once for both (fake_world.lua's
-- scanAllStorage), so that's the correct "has this ever been visited"
-- signal for either container.
local function listBankInventory()
  if not ctx.state.storage then return nil end
  local bankKey = world._fake._posKey(world._fake.bankPositions[1].x, world._fake.bankPositions[1].z)
  local slots = world._fake.bankSlots[bankKey]
  local list = {}
  for slot = 1, world._fake.bankSlotCount do
    local stack = slots[slot]
    if stack then table.insert(list, { slot = slot, stack = stack }) end
  end
  return list
end

-- ============================================================
-- Verbose diagnostics dump (matches legacy bee_keeper_sim.lua's
-- dumpWorld -- see core/nodes/ui_core.lua's traitSegments/
-- verboseStackSegments, the ported pure formatting logic this wraps).
-- ============================================================

local UI = require("core.nodes.ui_core")

-- Renders one line's segments as 24-bit ANSI true color -- this file's
-- equivalent of legacy's ansiPrintSink (the PLAIN-TRACE-mode renderer --
-- ui mode uses sim/ui_draw.lua's M.setSegmentsAt instead, an absolute-
-- position writer, so verbose output never corrupts the dashboard's own
-- fixed-position redraws -- see buildWorldDump's header note).
local function printSegments(segments)
  local parts = {}
  for _, seg in ipairs(segments) do
    local r = math.floor(seg.color / 65536) % 256
    local g = math.floor(seg.color / 256) % 256
    local b = seg.color % 256
    table.insert(parts, string.format("\27[38;2;%d;%d;%dm%s", r, g, b, seg.text))
  end
  print(table.concat(parts) .. "\27[0m")
end

-- Builds every line of the verbose diagnostics dump (drone status +
-- every occupied cargo/storage slot with full genotype trait-state
-- breakdowns, PLUS every site's real apiary occupancy) as an array of
-- SEGMENT ARRAYS (not printed strings) -- this codebase's equivalent of
-- legacy bee_keeper_sim.lua's M.dumpWorld, including its "--- apiaries
-- ---" section (bee_keeper_sim.lua:1700-1734).
--
-- Returning structured lines instead of printing them directly is what
-- lets THIS SAME dump feed two different renderers: plain scrolling
-- print() in trace mode (see dumpWorld below), or ui mode's absolute-
-- position writer (sim/ui_draw.lua's M.setSegmentsAt, appended directly
-- below the dashboard's own frame) -- exactly legacy's own
-- "sink(segments)" pattern (bee_keeper_sim.lua:1631-1639's header note:
-- "so verbose output can be part of the live dashboard, not separate
-- scrolling text that would corrupt its fixed-position redraws").
local function buildWorldDump()
  local lines = {}
  local function textLine(s) table.insert(lines, { { text = s, color = UI.COLORS.text } }) end
  local function segLine(segments) table.insert(lines, segments) end

  textLine(string.format("--- drone/agent --- pos=(%d,%d) energy=%.0f%% cargo=%d/%d",
    world._fake.navPos.x, world._fake.navPos.z, (world._fake.energy / world._fake.maxEnergy) * 100,
    #listCargoInventory(), world._fake.cargoSize))
  textLine("")

  textLine("--- cargo ---")
  local cargo = listCargoInventory()
  if #cargo == 0 then textLine("  (empty)") end
  for _, entry in ipairs(cargo) do
    local segs = UI.verboseStackSegments(entry.stack, true, nil)
    local prefix = { { text = string.format("  slot %d: ", entry.slot), color = UI.COLORS.text } }
    for _, s in ipairs(segs) do table.insert(prefix, s) end
    segLine(prefix)
  end
  textLine("")

  textLine("--- storage ---")
  local storage = listStorageInventory()
  if not storage then
    textLine("  (not scanned yet)")
  elseif #storage == 0 then
    textLine("  (empty)")
  else
    for _, entry in ipairs(storage) do
      local segs = UI.verboseStackSegments(entry.stack, true, nil)
      local prefix = { { text = string.format("  slot %d: ", entry.slot), color = UI.COLORS.text } }
      for _, s in ipairs(segs) do table.insert(prefix, s) end
      segLine(prefix)
    end
  end
  textLine("")

  -- Bank: the physically SEPARATE reserve store (see depositToStorage's
  -- own header note) -- was previously missing from this dump entirely,
  -- even though it's a real, distinct container the robot deposits into.
  textLine("--- bank ---")
  local bank = listBankInventory()
  if not bank then
    textLine("  (not scanned yet)")
  elseif #bank == 0 then
    textLine("  (empty)")
  else
    for _, entry in ipairs(bank) do
      local segs = UI.verboseStackSegments(entry.stack, true, nil)
      local prefix = { { text = string.format("  slot %d: ", entry.slot), color = UI.COLORS.text } }
      for _, s in ipairs(segs) do table.insert(prefix, s) end
      segLine(prefix)
    end
  end
  textLine("")

  -- Apiaries: real occupancy (world._fake.apiaryOccupancy, keyed by
  -- "x:z" -- see that field's own header note in fake_world.lua) for
  -- every configured site, in site order (matches legacy's own
  -- site-name labeling convention, bee_keeper_sim.lua:1641-1645's
  -- header note on why site names beat raw "x:z" keys). A site with no
  -- occupancy entry yet (never visited, or visited but never loaded --
  -- e.g. a species/traitmax mode site) shows as empty, same as legacy's
  -- "a.princessRaw = nil" case.
  textLine("--- apiaries ---")
  for _, s in ipairs(sites) do
    local key = world._fake._posKey(s.x, s.z)
    local occ = world._fake.apiaryOccupancy[key]
    textLine(string.format("  %s @ (%s) -- work %d/%d:",
      s.name or key, key, occ and occ.workTicks or 0, occ and occ.workNeeded or world._fake.apiaryWorkNeeded))

    local princessSegs = (occ and occ.princessStack)
      and UI.verboseStackSegments(occ.princessStack, true, nil)
      or { { text = "empty", color = UI.COLORS.default } }
    local princessPrefix = { { text = "    slot 1 (princess): ", color = UI.COLORS.text } }
    for _, seg in ipairs(princessSegs) do table.insert(princessPrefix, seg) end
    segLine(princessPrefix)

    local droneSegs = (occ and occ.droneStack)
      and UI.verboseStackSegments(occ.droneStack, true, nil)
      or { { text = "empty", color = UI.COLORS.default } }
    local dronePrefix = { { text = "    slot 2 (drone): ", color = UI.COLORS.text } }
    for _, seg in ipairs(droneSegs) do table.insert(dronePrefix, seg) end
    segLine(dronePrefix)

    local productSlots = {}
    if occ and occ.products then
      for productSlot in pairs(occ.products) do table.insert(productSlots, productSlot) end
      table.sort(productSlots)
    end
    if #productSlots == 0 then
      textLine("    outputs: (empty)")
    else
      for _, productSlot in ipairs(productSlots) do
        local segs = UI.verboseStackSegments(occ.products[productSlot], false, nil)
        local prefix = { { text = string.format("    slot %d (output): ", productSlot), color = UI.COLORS.text } }
        for _, seg in ipairs(segs) do table.insert(prefix, seg) end
        segLine(prefix)
      end
    end
    textLine("")
  end

  return lines
end

-- Plain-trace-mode renderer: prints buildWorldDump()'s lines as normal
-- scrolling text (safe there -- trace mode never does any fixed-position
-- drawing, see the header note on why ui mode instead uses
-- sim/ui_draw.lua's M.setSegmentsAt).
local function dumpWorld()
  for _, line in ipairs(buildWorldDump()) do
    printSegments(line)
  end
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

  -- Auto-detecting the REAL terminal size from a plain console
  -- executable is NOT ATTEMPTED at all (see ui_draw.lua's
  -- detectTermSize for the full history of why: four different OS-
  -- querying strategies each failed a DIFFERENT way on a real machine,
  -- and every failure mode was an oversized/corrupted dashboard, never
  -- an undersized one -- so guessing was actively harmful, not just
  -- imprecise). This ALWAYS uses a small fixed default UNLESS the size
  -- is given explicitly -- printed here, BEFORE the screen clears, with
  -- the two ways to fix it for good: pass "WxH" every time, or export
  -- COLUMNS/LINES once (e.g. Git Bash: add
  -- `export COLUMNS LINES` to ~/.bashrc so your shell keeps them
  -- updated on resize -- this sim then always uses the real value with
  -- no flag needed).
  if not gridWidth and UIDraw.lastDetectionWasGuessed then
    print(string.format(
      "note: using a fixed %dx%d dashboard size (terminal auto-detection is intentionally " ..
      "disabled -- see sim/ui_draw.lua's detectTermSize). To match your real terminal: pass an " ..
      "explicit size, e.g. `lua sim/run.lua ui WxH` (your real columns x rows), or run " ..
      "`export COLUMNS LINES` once in your shell so it's detected automatically from now on.",
      width, height + 1))
    sleepSeconds(2)
  end

  UIDraw.beginScreen()

  -- Tracks how many verbose-dump lines the LAST redraw wrote below the
  -- dashboard frame, so a redraw that produces fewer lines (e.g. cargo
  -- just emptied out, or an apiary's output slots were just harvested)
  -- blanks the now-stale trailing lines instead of leaving old text
  -- sitting there forever (M.setSegmentsAt only overwrites the row width
  -- for lines it actually writes this call -- it has no way to know a
  -- PREVIOUS call left more rows than this one needs).
  local lastVerboseLineCount = 0

  local function draw()
    UIDraw.draw(sites, world._fake.navPos, extras, Status.get(),
      world._fake.energy / world._fake.maxEnergy, width, height,
      listCargoInventory(), listStorageInventory())

    -- Verbose diagnostics, if enabled, are written via the SAME absolute-
    -- position technique as the dashboard itself -- directly below its
    -- last row -- instead of plain scrolling print() text. Printing
    -- verbose as normal scrolling output while the dashboard keeps
    -- redrawing at fixed cursor positions corrupts BOTH: the scrolling
    -- text pushes the terminal's viewport down past where the dashboard
    -- is being redrawn, so the two interleave into garbled, overlapping
    -- output instead of either one being legible -- exactly the failure
    -- mode legacy's own bee_keeper_local_sim_run.lua explicitly built
    -- Nav.onStep/Status.onChange's draw() to avoid (see that file's
    -- header note: "Built into the SAME redraw as the dashboard above,
    -- right below its last row -- not separate scrolling print() text,
    -- which would corrupt the dashboard's fixed-position writes").
    --
    -- Clipped to VERBOSE_WIDTH, NOT the dashboard's own `width` -- the
    -- two are otherwise independent (verbose lines are their own rows
    -- below the box, never sharing a row with the map/panel), so there
    -- was never a real reason to force them to the same size. Keeping
    -- the dashboard box itself small/fixed (per the previous fix -- a
    -- too-large BOX actively wraps and corrupts itself) while still
    -- clipping verbose content to only 80 chars was needlessly cutting
    -- off full genotype dumps (e.g. "fert=bb,life=bb,...") that easily
    -- run past 100 characters, even on a real terminal with plenty of
    -- room to show them. VERBOSE_WIDTH is deliberately more generous
    -- (160) since it's just being clipped defensively against runaway
    -- content, not sized to actually match any real terminal -- a
    -- narrower real terminal will still wrap this in the normal way
    -- terminals handle long lines (unlike the fixed-position dashboard
    -- BOX, which corrupts itself on wrap since it's redrawn in place;
    -- these verbose lines are only ever written once per redraw, never
    -- overlapping their own wrapped continuation).
    if verboseEnabled then
      local lines = buildWorldDump()
      local startRow = height + 2 -- one blank row of separation below the frame
      local VERBOSE_WIDTH = 160
      for i, segments in ipairs(lines) do
        UIDraw.setSegmentsAt(startRow + i - 1, 1, segments, VERBOSE_WIDTH)
      end
      if #lines < lastVerboseLineCount then
        UIDraw.clearRows(startRow + #lines, lastVerboseLineCount - #lines, VERBOSE_WIDTH)
      end
      lastVerboseLineCount = #lines
      io.flush()
    end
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
  -- Fires from fake_world.walkTo ONCE PER INDIVIDUAL BLOCK moved (see
  -- that file's own header note on world.onWalkStep) -- redraws the
  -- dashboard at each intermediate position so the drone visibly steps
  -- block-by-block toward its destination, mirroring legacy Nav.onStep's
  -- per-block redraw.
  --
  -- OFF BY DEFAULT (BUG FIX): a per-block delay here used to ALWAYS run
  -- (0.04s x however many blocks a walk covers), so a long cross-map
  -- walk -- the exact scenario this demo's two far-apart sites (see this
  -- file's header, "seeded far apart so movement cost is visible") is
  -- DESIGNED to produce -- stalled real wall-clock seconds on every
  -- single walk, for an animation of movement itself rather than the
  -- actual decision being made. Movement now completes INSTANTLY by
  -- default (still redraws once, at the final position, via the
  -- Engine.onStep handler below -- nothing is lost, just not
  -- block-by-block animated). Pass "animate" to opt back into the old
  -- per-block animated behavior; "step" (see waitForStep's own note)
  -- takes priority over both and pauses on every single block instead.
  local BLOCK_STEP_DELAY_SECONDS = 0.04
  world._fake.onWalkStep = function()
    if stepEnabled then
      draw()
      waitForStep()
    elseif animateEnabled then
      draw()
      sleepSeconds(BLOCK_STEP_DELAY_SECONDS)
    end
    -- Neither flag given: no per-block redraw at all -- walkTo just
    -- updates world._fake.navPos in a tight loop with no I/O, so a long
    -- walk finishes as fast as the interpreter can run it.
  end

  local lastKnownMoves = world._fake.stats.moves
  Engine.onStep = function(result)
    Status.setStep(string.format("%s: %s", result.node, result.status or "(decision)"))
    draw() -- verbose (if enabled) is now part of this same redraw -- see draw()'s own header note
    if stepEnabled then
      waitForStep()
    else
      local movesAfter = world._fake.stats.moves
      pacedDelay(lastKnownMoves, movesAfter)
      lastKnownMoves = movesAfter
    end
  end

  -- Start->Scan->Init run ONCE (Scan is the expensive full-inventory
  -- rescan the design doc's cost model explicitly says to minimize --
  -- "Census is CACHED, not re-queried per decision... a full re-scan
  -- only happens periodically as a self-heal" -- NOT every cycle).
  -- Every actual cycle is just Cycle itself, re-entered directly --
  -- mirrors legacy's own M.runCycle being the per-cycle unit, with
  -- initializeInventory/scanStorageCensus only ever called once at
  -- startup (bee_keeper_manager_run.lua's own top-level structure).
  -- BUG FIXED: this loop used to restart from "Start" every cycle,
  -- which wiped world.pureCensus back to a bare storage rescan each
  -- time -- any species currently held IN AN APIARY breeding (not in
  -- storage) would vanish from the census, making rainbowCollect think
  -- it was either already complete or newly unreachable, and the
  -- apiary's queen would never get her progress polled again (Cycle
  -- never re-visits a site outside its own sweep). Real apiary
  -- occupancy exposed this -- it was silently harmless before, when
  -- breeding was instant-resolve (nothing was ever "mid-flight" for a
  -- rescan to lose track of).
  local ok, err = pcall(function()
    local name = "Start"
    while name do
      local result = Engine.step(ctx, name)
      name = result.next
    end
    for _ = 2, cycles do
      Engine.step(ctx, "Cycle")
    end
  end)

  Engine.onStep = nil
  world._fake.onWalkStep = nil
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
-- Tracks EVERY offspring bred across the whole run. S1's climb loop uses
-- REAL APIARY OCCUPANCY (Enq1 loads the apiary; breeding completes AND
-- harvests into cargo on a LATER visit's progress poll -- see
-- fake_world.lua's enqueueBreedingJob/extractInputOutputBees) rather than
-- instant-resolve, so a completed offspring shows up as a NEW cargo stack
-- with a real _genotype, not in a per-apiary "last job" snapshot (which
-- gets overwritten on the next Enq1 call anyway). S2's imprint path still
-- uses the simpler world._fake.apiarySlots bookkeeping (instant-resolve),
-- checked too.
local bredOffspringSeen = {}
local seenCargoStacks = {}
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
  if verboseEnabled then dumpWorld() end
  for _, stack in pairs(ctx.state.cargo or {}) do
    if stack and stack._genotype and not seenCargoStacks[stack] then
      seenCargoStacks[stack] = true
      bredOffspringSeen[stack] = stack
    end
  end
  for _, apiarySlot in pairs(world._fake.apiarySlots) do
    if apiarySlot.bredOffspring and not bredOffspringSeen[apiarySlot.bredOffspring] then
      bredOffspringSeen[apiarySlot.bredOffspring] = apiarySlot.bredOffspring
    end
  end
  if stepEnabled then
    waitForStep()
  else
    local movesAfter = world._fake.stats.moves
    pacedDelay(lastKnownMoves, movesAfter)
    lastKnownMoves = movesAfter
  end
end

-- See the ui-mode block above for why Start->Scan->Init only ever runs
-- ONCE, with every subsequent cycle re-entering directly at Cycle (the
-- real per-cycle unit -- matches legacy's own M.runCycle and the design
-- doc's "census is cached, not re-queried per decision" cost model).
do
  print("--- startup: Start -> Scan -> Init ---")
  local name = "Start"
  while name do
    local result = Engine.step(ctx, name)
    name = result.next
  end
end
for cycleNum = 2, cycles do
  print(string.format("--- cycle %d ---", cycleNum))
  Engine.step(ctx, "Cycle")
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
print(string.format("bank (species with a pure princess+drone pair banked): %d", (function()
  local n = 0
  for _ in pairs(ctx.state.bank or {}) do n = n + 1 end
  return n
end)()))

do
  -- enqueueBreedingJob (Enq1) actually breeds real offspring via
  -- genetics_core.mate/crossRaw when a real mutationGraph is set and
  -- both parents were resident -- see core/nodes/genetics_core.lua.
  -- Reports every DISTINCT species seen among all offspring bred this
  -- run (tracked live above), not just whatever the last apiary slot
  -- happened to still be holding.
  local n, speciesSeen = 0, {}
  for _, offspring in pairs(bredOffspringSeen) do
    n = n + 1
    speciesSeen[offspring.species or "?"] = true
  end
  local speciesList = {}
  for sp in pairs(speciesSeen) do speciesList[#speciesList + 1] = sp end
  table.sort(speciesList)
  print(string.format("real offspring bred this run: %d (species: %s)",
    n, #speciesList > 0 and table.concat(speciesList, ", ") or "none"))
end

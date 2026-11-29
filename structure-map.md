# Structure Map

Canonical architecture map for the bee-breeding robot refactor. Read at the
start of any session touching `core/`, `sim/`, or `legacy/`. Update this file
in the same change set as any change to module boundaries, node wiring, or
data flow. If it drifts from the code, that's a defect.

## Big picture

Two generations of the codebase currently coexist:

- **`legacy/`** — the original monolithic OpenComputers Lua program (v0.7.5,
  shipped, currently in use in-game). `beeManager.lua` is the entrypoint;
  `bee_keeper_manager.lua` (3163 lines) is the brain. Frozen except for
  reference/porting purposes — no new features land here.
- **`core/` + `sim/`** — the in-progress modular rewrite. Every node/decision
  in `docs/rainbow_traitmax_flow.md`'s mermaid chart becomes one small,
  independently unit-testable Lua module, wired together as **data** (a node
  registry), not nested `if/else`. This is what active development targets.

The rewrite's entire point is architectural: `legacy/bee_keeper_manager.lua`
mixes decision logic, world I/O, and control flow in one file, so changing one
rule risks silently breaking another. The new structure separates **what to
decide** (pure predicate modules), **what to do** (action modules that call a
swappable world backend), and **how nodes connect** (the registry + engine),
so a sim backend and a future Minecraft backend run the identical node graph.

## Directory layout

```
core/
  engine/
    registry.lua      -- node definitions as data; duplicate/shape validation
    engine.lua         -- pure traversal (decide) + one-step execution (step)
    guards.lua         -- reusable guard predicates for children[i].guard
    engine_test.lua    -- unit tests for registry+engine mechanics only
  state/
    context.lua        -- ctx = { world, state, log } factory + log recorder
  world/
    interface.md        -- world backend method contract (doc, not code)
  nodes/
    <chart-node-name>.lua        -- one file per mermaid node or tight cluster
    <chart-node-name>_test.lua   -- unit test co-located with its node file
    nav_core.lua                 -- pure Nav geometry (distance/ordering),
                                     ported from legacy bee_keeper_nav.lua's
                                     non-hardware pieces; backs fake_world's
                                     walkTo and cycle.lua's site ordering
    cycle.lua                    -- Init->Cycle->Mode: the real multi-site
                                     proximity-ordered sweep (mirrors legacy
                                     runCycle), entered from Start
    mutation_graph_core.lua      -- the real AND-OR fixpoint breeding-tree
                                     planner, ported from legacy
                                     bee_mutation_graph.lua; backs R8/Reach/
                                     T7/c0 when world.mutationGraph is set
    rainbow_core.lua             -- real reachability + shallowest-first
                                     target selection, from bee_rainbow.lua
    traitmax_core.lua            -- real donor-set set-cover planning, from
                                     bee_traitmax_mutation.lua/bee_traitmax.lua
    genetics_core.lua            -- real Mendelian crossing/mutation rolls,
                                     from bee_keeper_sim.lua's genetics
                                     section; wired into enqueueBreedingJob
    s2_gather_core.lua           -- gathers S2's combine pool from real
                                     cargo genotypes, from gatherCombinePool;
                                     wired into computeWorkingTrait (q1)
sim/
  world/
    fake_world.lua      -- first world backend: honest per-slot/per-position
                            costs, no batch inventory reads (matches real
                            inventory_controller hardware limits)
  run.lua                -- runs the full engine graph against fake_world.lua
mc/                      -- REAL-HARDWARE side of the rewrite (deployed to the robot)
  world/
    robot_world.lua      -- ctx.world backend for the in-game robot: wraps
                            legacy hardware fns (harvest/deposit/analyze/
                            honey/census/Nav); planning+breeding = stubs
    robot_world_test.lua -- off-hardware: real engine + fake legacy/nav/ic
    robot_world_s1_test.lua -- traitmax climb on real legacy planning;
                            parity with the live robot's first job
  run.lua                -- on-robot entry: `mc/run` probe or `mc/run cycle N`
                            (real breeding); [step] lines to mc_run.log
tools/world/             -- host-side + Debug-Card tooling for the test pen
  penreset.lua           -- Debug Card: reset pen from fresh copies (+ drawer)
  dumpstate.lua          -- Debug Card: JSON snapshot of every pen inventory
  pen_report.py          -- readable report of that snapshot
  compare_cargo.py       -- log's believed cargo vs real cargo, per slot
  deploy_mc.py           -- copy core/ + mc/ into the robot's home
  back.lua / findbot.lua -- robot: step back onto charger / find robots
  list_te.py, gen_reset.py -- region-file readers (stale on disk; superseded)
docs/
  rainbow_traitmax_flow.md  -- the mermaid chart + node->function map + gaps;
                                source of truth for what core/nodes/* must do
  decision_flow.md          -- describes the SHIPPED legacy behavior; used as
                                the ground-truth reference when porting logic
legacy/
  *.lua                -- frozen v0.7.5 implementation, read for porting only
```

## Node graph model (core/engine)

- A **node** is plain data: `{ name, run?, children? }`, registered once via
  `Registry.define`. `name` must match the mermaid chart's node id exactly —
  grepping the chart and grepping this codebase land in the same place.
- **Decision node** (`children` only): a pure predicate ladder. `guard(ctx)`
  functions are evaluated in priority order (first match wins); the engine
  auto-descends through a whole chain of these for free in one `decide()`
  call (no world I/O, no stopping).
- **Action node** (`run` present): does one unit of real work via
  `ctx.world.<method>(ctx)`, returns a status string. Always a stopping point
  for `decide()` — real work is never silently chained through. May also
  carry `children` to say what follows it (consulted only by `step`, after
  `run`, since a guard may need to see state `run` just mutated).
- **Leaf**: a decision node whose current `children` don't match, or one with
  an explicit empty `children = {}`. Per the design doc's goal-stack model, a
  leaf **pops** — the caller (the graph's next tick, i.e. the sim/MC
  orchestrator re-entering from a stable root) naturally redescends into
  whichever branch state still calls for. No explicit "return" edges/nodes
  exist anywhere in the graph — see `docs/rainbow_traitmax_flow.md` Gap #1.

Dependency direction: `nodes/*` depend on `engine/*` (Registry, guards) and
`state/context.lua`'s shape, and call `ctx.world.*` — never `component`,
`sides`, or any backend-specific table directly. `sim/world/fake_world.lua`
implements the `ctx.world` contract from `core/world/interface.md`; a future
Minecraft backend is a drop-in with the same method names, no node changes.

## Where business logic lives vs. infrastructure

- **Business logic** (breeding priority ladders, reserve/discard thresholds,
  species selection): pure functions in `core/nodes/*.lua`'s `run`/guard
  closures, ported from `legacy/bee_keeper_manager.lua` /
  `legacy/bee_genebank_scheduler.lua` / `legacy/bee_combine.lua` /
  `legacy/bee_rainbow.lua`. Each port is documented in
  `docs/rainbow_traitmax_flow.md`'s "Node → function map".
- **Infrastructure** (inventory queries, movement, per-slot cost accounting):
  isolated behind `ctx.world.*` in `core/world/interface.md`'s contract, so
  swapping sim for real hardware never touches a node file.
- **Wiring** (what runs after what, under which condition): lives ONLY in
  each node's `children` table in `core/nodes/*.lua` — never hardcoded into
  an action's `run` function.

## Active architectural decisions

- No batch inventory read exists on this robot's `inventory_controller`
  (only on the separate `transposer` component it doesn't have) — every
  world-backend inventory method must cost one call per slot. See
  `docs/rainbow_traitmax_flow.md`'s "Cost model" section; `fake_world.lua`
  enforces this honestly via `stats.slotQueries`/`stats.moves` counters.
- Movement costs real Manhattan distance, not a flat per-call counter.
  `core/nodes/nav_core.lua` (pure geometry: `manhattanDistance`,
  `orderByProximity`) backs `fake_world.lua`'s `walkTo` helper, which every
  "walk to X" call site routes through — a call to the position the robot
  is already at costs 0, matching real hardware's `gotoXZ` early-return.
- The full diagram is entered at `Start`, not `Mode` — `core/nodes/cycle.lua`
  (`Init → Cycle → Mode`) proximity-orders `ctx.state.config.sites` and runs
  each site's `Mode` descent to a full rest before the once-per-sweep
  bookkeeping (consolidate/restock/charge), mirroring legacy `runCycle`'s
  multi-site loop. `ctx.state.currentSite` is set by `Cycle` per iteration,
  not hand-seeded by the harness.
- Genebank reserve (`minPrincesses`/`minDrones`) is inviolable capital — only
  `grow` jobs read the bank; every other job spends surplus only.
- Breeding is directional: princess = allele1 (species A), drone = allele2
  (species B) — not symmetric.
- Never `git push`; commit locally only when explicitly asked.

## Known gaps in the current sim (see `core/world/interface.md`'s own
"Known gaps" section for full detail)

- ~~**No real mutation-graph/donor-set planner**~~ **CLOSED.** R8/Reach/T7/c0
  now compute real AND-OR-fixpoint target/donor/plan selection
  (`core/nodes/mutation_graph_core.lua`/`rainbow_core.lua`/`traitmax_core.lua`,
  wired into `fake_world.lua` behind an opt-in `world.mutationGraph` field
  — nil-safe fallback to the earlier fixed-list behavior for every
  pre-existing seeded-world test). `sim/run.lua` loads the real committed
  `legacy/bee_mutations.dat`.
- ~~**No real bee genetics**~~ **CLOSED for both breeding paths, and for
  ALL S1 job types.** `core/nodes/genetics_core.lua` (real Mendelian
  crossing/mutation rolls) is wired into `enqueueBreedingJob` (shared by
  Enq1/Enq2) for every job type either subgraph can produce: S1's `mutate`
  job (`genetics_core.mate`, opt-in via `world.mutationGraph`), S1's other
  job types — `grow`/`fix`/`convert`/`seedPrincess`/`seedDrone`/
  `growDrone` — via `genetics_core.crossRaw` against the ACTUAL resident
  parent stacks, and S2's imprint pairing (`genetics_core.crossRaw`, no
  graph needed) — real offspring, not just recorded intent, in every case.
  Found and fixed a real bug while extending to S1's non-`mutate` types:
  an early version reconstructed parents as already-pure from the job's
  allele name, silently discarding carrier genetics and making `fix`
  jobs deterministically pure instead of a genuine Mendelian roll —
  caught via a distribution check, fixed by looking up the real resident
  stack instead. Every bred offspring's genome is COMPLETE (every tracked
  trait, not just `species`) — see `core/world/interface.md`'s fuller
  note and `full_genome_regression_test.lua`'s direct verification.
- ~~**VISIT's `onNewBees` callback isn't a real parameter**~~ **CLOSED.**
  `Visit1`/`Visit2` both call one shared `Visit.runToRest` driver
  (`core/nodes/visit.lua`) — see that module's own header note (the
  "callback" framing itself didn't apply: `chooseParentsMutate`/
  `chooseParentsImprint` were design-doc names, never actual legacy
  functions, for what S1's/S2's own node chains already do on pop-back).
- ~~**Scan only counted occupied slots**~~ **CLOSED.** `scanAllStorage`
  now rebuilds the REAL P/D/V/W census (`world.pureCensus`/`carrierCensus`/
  `carrierDroneCensus`/`workingSlotsByKey`/`bankSlotsByKey`/`bankCensus`)
  from actual physical storage/bank contents, ported from legacy
  `newCensus` — previously Scan only tracked a simple occupied-slot
  counter nothing downstream actually read; the real census was
  maintained separately (only incrementally, by `depositToStorage`), so
  Scan's own work was disconnected from what the scheduler consumes.
  Fixing this surfaced a real pre-existing bug in `sim/run.lua`'s demo
  seeding (hand-set `pureCensus` values that didn't match physical
  stock — harmless only because nothing previously re-derived census
  from reality to catch the mismatch); fixed alongside this change.
- ~~**S2's `combinePool` was hand-seeded, not gathered from real cargo**~~
  **CLOSED.** `core/nodes/s2_gather_core.lua` (ported from legacy
  `gatherCombinePool`) is wired into `computeWorkingTrait` (q1) — merges
  every genotype-carrying analyzed cargo stack into the pool, ADDITIVE to
  the hand-seeded `world.combinePools`, not a replacement. Real bred
  offspring (from either S1's `mutate` or S2's own imprint path) now
  carry a `_genotype` tag with a COMPLETE genome, so the loop genuinely
  closes across cycles: an S1-bred offspring gathered into S2's pool
  later contributes real quality-trait signal too, not just species.

## Real-hardware backend (mc/)

- `mc/world/robot_world.lua` implements the same contract as
  `fake_world.lua` by **delegating to the legacy hardware functions**
  already deployed on the robot (they encode hard-won quirks: product
  slots 3..N, drawer side, per-slot costs). Exception: **storage**. All
  chest reads/writes go through `mc/world/storage_cache.lua`, one slot map
  read once at Scan and kept current from the robot's own moves (each
  confirmed by one read; a mismatch re-reads that chest). The census and
  fetch index derive from it. `mc/run ... nocache` falls back to legacy's
  storage calls.
- Coverage v1: Start/Scan/Init, the whole VISIT subgraph except
  `discardSurplus`, Cycle's bookkeeping, the **traitmax climb**
  (T7/Climb/S1 incl. real fetch + apiary load) and the **perfect-bee loop**
  (`core/nodes/pb.lua` + `pb_core.lua`: Visit3/p1/p0/pbGrow/p2/p3/Enq3/Chk3,
  entered from T7 once every donor is banked; legacy runQualitySite's
  selection with the genebank reserve rule). Planning reuses legacy's
  census + graph + templates + bee_breeding; job choice is core's.
  The **spread loop S2** too (Reach/Sel2/q1-q5/Chk2/Cross2: banked species,
  cargo + storage pools, reserve rule, X-carrier seeding).
  Rainbow/species/discard are still no-op stubs (`mc_todo:<name>`).
  `mc/run cycle N` breeds; `mc/run` alone is the read-only probe. Port
  the rest one method at a time, each checked in-game with
  `tools/world/dumpstate.lua` before and after.
- Known v1 simplifications: Enq1 takes the FIRST matching cargo
  princess/drone (legacy ranks by purity / `BB.selectBestDrone`).
- Nav is dead reckoning relative to the robot's facing at startup: the
  robot must start on the Charger facing the way it faced during the setup
  scan (west in the test pen). See `docs/mc_controls.md`.
- Divergences found in-game: `docs/mc_divergences.md`.

## Extension points

- New mermaid node → new file in `core/nodes/`, registered via
  `Registry.define`, wired into an existing node's `children` list. No other
  file needs to change.
- New world backend → new module implementing `core/world/interface.md`'s
  method contract; swap it into `Context.new(world, ...)` at the call site
  (`sim/run.lua` today; a future MC runner later). Node files unaffected.
</content>

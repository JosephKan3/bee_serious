# Changelog

## 2026-11-28

### First real-hardware run of the rewrite + in-game test tooling

- **`mc/world/robot_world.lua`**: the real-hardware `ctx.world` backend.
  It wraps the legacy hardware functions and refreshes cargo/honey state
  from a per-slot read after each call. Planning/breeding methods and
  `discardSurplus` are safe stubs. 13 off-hardware checks in
  `mc/world/robot_world_test.lua`.
- **`mc/run.lua`**: on-robot entry that drives Start→Scan→Init and VISIT per
  site through the real core engine. Ran end-to-end in the GTNH test pen:
  the storage census matched the chest exactly, and the robot returned home.
- **`tools/world/`**: Debug Card `penreset.lua` (pen reset incl. honeydew
  top-up) and `dumpstate.lua` (live JSON snapshot); host-side
  `pen_report.py`, `compare_cargo.py` (log vs real cargo), `deploy_mc.py`.
- **Docs**: `docs/mc_controls.md` (driving the client, reset + test
  procedure) and `docs/mc_divergences.md` (findings, e.g. the Charger
  counted as a bee store, honey restock owned by analysis, storage drained).

### The rewrite breeds on real hardware (traitmax climb)

- `robot_world` v1: T7 (legacy traitmax target logic), Climb, c0 (legacy
  `buildSchedulerState` over the merged storage+cargo census), and the
  hardware `fetchJobParents` / `enqueueBreedingJob`. `mc/run cycle N` runs N
  rounds of the full Mode descent per site. Parity test
  `mc/world/robot_world_s1_test.lua`: same first job as the live robot.
- **Scheduler deadlock fixed** (`s1_scheduler_core.replenishJob`, used
  by `c4` only when it would otherwise block): a princess parent stuck at
  exactly its reserve is replenished via `convert` (carrier princess + one
  surplus drone). Legacy and the rewrite were both stuck on this. Regression test
  from the real in-game state: `core/nodes/s1_replenish_test.lua`.
  In-game: unblocked, then bred the first pure Common bank and the first
  pure Cultivated.
- `mc/run` restores the startup facing after flying home (Nav didn't)
  and unloads cached modules at startup (OpenOS keeps them across runs).

## 2026-08-01

### Modular rewrite: the full `rainbow_traitmax_flow.md` diagram is now built, tested, and running in `sim/`

Every node and conditional in `docs/rainbow_traitmax_flow.md`'s mermaid chart
is now a separate, unit-testable Lua module under `core/nodes/`, wired
together as data via `core/engine/registry.lua` (see `structure-map.md`).
`sim/run.lua` runs the complete diagram end-to-end against the fake world
backend (`sim/world/fake_world.lua`), from `Start` through the full climb
loop and spread loop.

**Engine core** (`core/engine/*`, `core/state/context.lua`,
`core/world/interface.md`): the node-graph traversal engine itself --
`Registry.define`, `Engine.decide`/`Engine.step` (priority goal-stack model,
auto-descending free decision chains, stopping at action nodes), composable
`guards.lua` predicates, the `{world, state, log}` context shape, and the
swappable world-backend contract. 18 unit tests.

**Init/scan chain** (`core/nodes/init_scan.lua`): `Start` -> `Scan` -> `Init`
-> `Mode`, each an action node calling one `ctx.world` method.

**VISIT subgraph** (`core/nodes/visit.lua`, `visit_guards.lua`): the reusable
`visitApiary(onNewBees)` cluster (`ex`/`ins`/`newb`/`honey`/`disc`), ported
from legacy `harvestSite`/`depositBeesAcrossStores`/`analyzeWorkingSlots`/
`restockHoney`/`dumpDiscards`+`cullBankedHybrids`. Corrected the sketch's "no
honey in apiary" label: the ported function actually refills the robot's own
analyze-fuel (`ctx.state.honeyCount`), not apiary honey. 33 unit/wiring
checks + 21 integration checks against the real fake world.

**Mode dispatch + climb-loop entry** (`core/nodes/mode.lua`,
`mode_guards.lua`): `Mode` dispatch to rainbow/species/traitmax, `T11`'s
`perfectBeeBanked()` gate given a concrete definition (closes Gap #8 --
same reserve rule `GB.isSecure` uses elsewhere, applied to
`config.perfectSpecies`), `R8`/`R9`/`T7`/`Climb`/`Reach`. 29 checks.

**S1 (`chooseParentsMutate`) -- the climb loop**: the scheduler's tier-tree
planner (`s1_scheduler_core.lua`, ported from `bee_genebank_scheduler.lua`'s
`nextJob`, split into independently-testable phase functions -- 32 checks
including the legacy test suite ported 1:1 as a parity check), the
parent-spec/directionality module (`s1_parent_spec.lua`, ported from
`jobParentSpec` -- 20 checks), the residency/pressure/fetch module
(`s1_fetch.lua`, ported from `jobParentsResident` + `fetchJobParents`'s
`pick()`/bank-skip logic -- 19 checks), and the graph wiring itself
(`s1.lua`: `Visit1`/`c0`/`c2`/`c3`/`c3Route`/`cDone`/`cConv`/`cBlock`/`cGrow`/
`c4`/`spec`/`dir`/`rescheck`/`fetchFree`/`fetchTrip`/`Enq1`/`Chk1`/`Bank` --
32 wiring checks + 12 integration checks against the real fake world,
including one real storage-trip cost-accounting trace).

Documented deviation from the sketch: every job-producing node (not just
`c4`) now routes through `spec`/`dir`/`rescheck`/fetch uniformly, matching
the real `fetchJobParents` mechanism -- `jobParentSpec` legitimately returns
`nil` for done/blocked jobs, so those skip the fetch chain naturally rather
than needing separate short-circuit edges.

**S2 (`chooseParentsImprint`) -- the spread loop**: the serial-imprint
combine planner (`s2_combine_core.lua`, ported from `bee_combine.lua`'s
`stage`/`isDone`/`correctAlleles`, plus `workingTrait()` -- q1's actual
output, not present in legacy by that name -- 24 checks), the
princess/drone selection module (`s2_pair_select.lua`, ported from
`runPerfectSite`'s scoring functions, split into independently-testable
q2/q3/q4/q5 steps with a documented, verified divergence from legacy's
single unified `droneScore` formula in one edge case -- 22 checks), and the
graph wiring (`s2.lua`: `Sel2`/`Visit2`/`q1`-`q5`/`Enq2`/`Chk2`/`Cross2` --
15 wiring checks + 11 integration checks).

Documented deviation from the sketch: legacy's `runPerfectSite` checks
`Combine.isDone` *before* selecting a pair; `q1` now short-circuits straight
to `Enq2` when the pool is already done, matching that check instead of
crashing `q2`/`q3` on a nil `workingTrait`.

**Two more Gap-#8-class concrete definitions added** (functions the design
doc's gap list flagged as referenced but never defined in legacy):
`targetSpeciesMetBankingReq` (Chk1) and `targetSpeciesBanked` (Chk2), both
in `sim/world/fake_world.lua`.

**Totals**: 16 test files, 400+ assertions, all passing. `sim/run.lua`
demonstrates the complete diagram (traitmax mode, perfect species already
banked, running the full spread loop to a real "not yet fully perfected"
rest at `Chk2`) with live move/slot-query cost accounting throughout.

Also added: `structure-map.md` (canonical architecture map for `core/` +
`sim/` vs. the frozen `legacy/` implementation).

### Legacy scripts relocated to `legacy/`

All previously-root Lua scripts (`beeManager.lua`, `bee_keeper_manager.lua`,
etc. -- 67 files) moved into `legacy/` via `git mv` (history preserved).
Frozen as a reference/porting source; no new features land there. Root is
now clean except `docs/`, `legacy/`, and the new `core/`/`sim/`.
</content>

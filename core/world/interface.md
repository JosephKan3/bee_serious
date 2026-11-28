# World backend interface

A "world" is whatever a node's `run(ctx)` calls into to do real work (I/O,
movement, inventory reads). Node files never touch `component`/`sides`/a fake
table directly — they only call `ctx.world.<method>(ctx)`. That's the whole
point of this layer: **the same node graph runs against the sim world now and
a real-hardware world later** without any node file changing, exactly like
`legacy/bee_keeper_sim.lua` let the legacy manager run unmodified against a
fake `component` table.

Every method takes `ctx` (see `core/state/context.lua`) and returns a status
string. A method should read/write `ctx.state` for anything a later node
needs — never stash world-shaped data anywhere else.

## Methods implemented so far

| Method | Called by node | Mermaid label | Contract |
|---|---|---|---|
| `initializeInventory(ctx)` | `Start` | `initializeInventory()` | Reads the agent's own cargo (per-slot — no batch call exists on `inventory_controller`, see the cost-model note in `docs/rainbow_traitmax_flow.md`). Populates `ctx.state.cargo` as `{ [slot] = stack-or-nil }`. Returns a short status string. |
| `scanAllStorage(ctx)` | `Scan` | `scanAllStorage() — build tables: key→(x,z,slot), species/trait→key, census P/D/V/W` | Visits every storage AND bank position, per-slot (see cost model — this is the expensive N-slot-query-plus-walk case). Builds the REAL P/D/V/W census ported from legacy `newCensus`/`scanStorageCensus` (`bee_keeper_manager.lua:1157-1213`): rebuilds `world.pureCensus`/`carrierCensus`/`carrierDroneCensus` (pure princess/drone counts folding bank+working together, hybrid carrier counts by every allele carried) and `world.workingSlotsByKey`/`bankSlotsByKey`/`bankCensus` — the SAME fields `depositToStorage`/`fetchJobParents`/`buildSchedulerState` already maintain incrementally, self-healed here from the real current contents (matches legacy's documented "first full scan builds it, periodic full re-scan self-heals any missed delta" convention). Also still populates `ctx.state.storage.slotsByKey`/`census` (simple occupancy view, unchanged shape) as a real by-product of the same walk. Returns a short status string. |
| `visitAllApiaries(ctx)` | `Init` | `visitAllApiaries() — extract + refuel every apiary once` | Visits every apiary position once (real proximity-ordered walk, see `getNavPosition` below): extracts any output sitting in it into `ctx.state.cargo`, tops up honey if the apiary reports it's empty. Populates `ctx.state.apiaries` (position → last-seen contents). Returns a short status string. |
| `getNavPosition(ctx)` | `Cycle` | n/a | Free (no travel, no cost) — reports the robot's currently tracked `{x,z}` position, ported concept from legacy `Nav.getPos()` (`bee_keeper_nav.lua:72`). `Cycle` uses this to proximity-order `ctx.state.config.sites` from wherever the robot actually is. |
| `consolidateCargo(ctx)` | `Cycle` (post-sweep) | n/a | Ported from legacy `M.consolidateCargo` (`bee_keeper_manager.lua:3003`). Cargo-local bookkeeping, no travel: merges any two matching cargo stacks that could combine but haven't. Runs once per sweep, not per site. Returns a short status string. |
| `restockFromStorage(ctx)` | `Cycle` (post-sweep, conditional) | n/a | Ported from legacy `M.restockFromStorage` (`bee_keeper_manager.lua:2698`). ONE bounded trip pulling bees back from the working store into free cargo slots. Only called when the sweep actually logged a starvation signal (`blocked`/`fetch_failed`/`no_candidate`) — never a per-site reflex, matching the cost model's "one bounded trip per cycle" rule. Returns a short status string. |
| `needCharge(ctx)` | `Cycle` (post-sweep) | n/a | Ported from legacy `Nav.needCharge` (`bee_keeper_nav.lua:257`). Free (no travel) — reads tracked energy against `ctx.state.config.chargeThreshold` (default `0.2`). Returns a boolean. |
| `chargeAtHome(ctx)` | `Cycle` (post-sweep, conditional) | n/a | Ported from legacy `Nav.chargeAtHome` (`bee_keeper_nav.lua:269`). Real walk to `world.chargerPos`, then refills to full. Returns a short status string. |
| `currentSite` | n/a — `ctx.state.currentSite` is set by `Cycle`, not a `ctx.world` call | n/a | `Cycle` (`core/nodes/cycle.lua`) sets `ctx.state.currentSite` to each proximity-ordered site in turn before driving that site's `Mode` descent to a rest — this is the real multi-site sweep (mirrors legacy `runCycle`'s `Nav.orderByProximity(config.sites)` loop, `bee_keeper_manager.lua:3301`), not a single hand-seeded site. `Mode`'s guards then read `ctx.state.currentSite.mode` directly, same as before. |
| `extractInputOutputBees(ctx)` | `ex` (VISIT subgraph) | `extractInputOutputBees()` | Ported from legacy `harvestSite` (`bee_keeper_manager.lua:2278`). Pulls `ctx.state.currentSite`'s product slots into `ctx.state.cargo` (first free slot each). One REAL walk to the site (Manhattan distance from the robot's current tracked position — zero cost if already there), one slot-query per product slot found. Returns a short status string. |
| `depositToStorage(ctx)` | `ins` (VISIT subgraph) | `depositToStorage()` | Ported from legacy `depositBeesAcrossStores` (`bee_keeper_manager.lua:2211`). Routes every cargo bee: **pure** bee whose species is still below `minPrincesses`/`minDrones` in `ctx.state.bank` tops up the bank first; everything else (surplus pure, every hybrid) goes to `ctx.state.working`. Empties the deposited cargo slots. Returns a short status string. |
| `scanNewBees(ctx)` | `newb` (VISIT subgraph) | `scanNewBees()` | Ported from legacy `analyzeWorkingSlots` (`bee_keeper_manager.lua:2925`). "Analyzes" (assigns species/purity/allele data to) any un-analyzed cargo bee, consuming one unit of `ctx.state.honeyCount` per bee (the robot's own analyze-fuel, not the apiary's). Returns a short status string. |
| `refuelFromHoneyBarrel(ctx)` | `honey` (VISIT subgraph) | `refuelFromHoneyBarrel()` | Ported from legacy `restockHoney` (`bee_keeper_manager.lua:2841`). Refills `ctx.state.honeyCount` from the honey barrel (one real walk + one slot scan). Returns a short status string. |
| `discardSurplus(ctx)` | `disc` (VISIT subgraph) | `discardSurplus()` | Ported from legacy `dumpDiscards`/`partitionDiscards`/`cullBankedHybrids` (`bee_keeper_manager.lua:2555-2660`). Only called when `newb`'s pressure guard passes (`free < minFreeSlotsBeforeDiscard`). Trashes cargo hybrids every one of whose species alleles already has a self-sustaining pure set in `ctx.state.bank` (`purePrincesses>=1 and pureDrones>=1`); everything else is preserved. Returns a short status string. |
| `rainbowCollect` / `speciesClimb` / `shortestMutatePathToPerfectAlleles` / `selectNextParentSpecies` / `getAllReachableSpecies` | `R8` / `R9` / `T7` / `Climb` / `Reach` (Mode dispatch) | see `core/nodes/mode.lua` | **REAL PATH** when `world.mutationGraph` is set (a `mutation_graph_core.build()` result): R8/R9/Reach/T7 compute real target/donor-set selection via `rainbow_core.lua`/`traitmax_core.lua` over the actual AND-OR cost fixpoint (`mutation_graph_core.lua`, ported from legacy `bee_mutation_graph.lua`/`bee_rainbow.lua`/`bee_traitmax.lua` — closes the gap this table used to flag). `speciesClimb` (R9) validates its configured `targetSpecies` is actually reachable from currently owned leaves (via `mutation_graph_core.buildPlan`'s `missingLeaves` check) and reports clearly if not, instead of silently "climbing toward" an unreachable species — R9 only ever seeds `climbSteps` with the target's NAME, matching R8/T7's own convention exactly (`c0`/`buildSchedulerState` is what expands the full topologically-ordered tree, once, for whichever target `Climb` pops next — never pre-expand it earlier, that work is thrown away). **FALLBACK PATH** when `mutationGraph` is nil: the earlier simplified fixed species list (`world.reachableSpecies`) — kept for backward compatibility with every seeded-world test that doesn't provide a real graph. Populate `ctx.state.target`/`climbSteps`/`reachable`/`traitmaxPlan`. |
| `buildSchedulerState` / `fetchJobParents` / `enqueueBreedingJob` / `targetSpeciesMetBankingReq` / `buildPerfectBeeBank` | `c0` / `fetchTrip` / `Enq1` / `Chk1` / `Bank` (S1 subgraph) | see `core/nodes/s1.lua` | `buildSchedulerState` (c0) computes a REAL topologically-ordered breeding plan via `mutation_graph_core.planBreedingTree` when `world.mutationGraph` is set (populates `ctx.state.climbPlan`), else falls back to the fixed `world.breedingSteps`/`baseSpecies`. `fetchJobParents` is the real storage trip: reuses persistent census-key indices (`world.workingSlotsByKey`/`bankSlotsByKey`) kept incrementally in sync by `depositToStorage`, only rescanning (real walk + N slot-queries) on a genuine cache miss. Real Manhattan-distance walk cost, not a flat counter. `enqueueBreedingJob` (Enq1) actually BREEDS every S1 job type's offspring now, not just `mutate`: `mutate` rolls a real mutation attempt via `genetics_core.mate` against `world.mutationGraph`'s recipe pairs; `grow`/`fix`/`convert`/`seedPrincess`/`seedDrone`/`growDrone` cross the ACTUAL resident parent stacks (respecting whether each is pure or a hybrid carrier — see `genetics_core.lua`'s scope note) via `genetics_core.crossRaw` (plain Mendelian inheritance, no mutation roll — the species pairing is already fixed by the job). Both paths deposit a genuine offspring into cargo, not just recorded intent. Falls back to intent-only recording with no `mutationGraph`. |
| `selectNextTargetSpecies` / `computeWorkingTrait` / `selectImprintPrincess` / `selectIntroduceDrone` / `selectHomozygizeDrone` / `targetSpeciesBanked` / `crossbreedPerfectOntoTarget` | `Sel2` / `q1` / `q2` / `q4` / `q5` / `Chk2` / `Cross2` (S2 subgraph) | see `core/nodes/s2.lua` | Free in-memory selection over `ctx.state.combinePool` — the SELECTION logic is real (`s2_pair_select.lua`), `Enq2`'s breeding is real (`genetics_core.crossRaw`), and the pool itself is now gathered from REAL cargo genotypes too (`computeWorkingTrait`/q1 merges `s2_gather_core.gatherFromCargo`'s output in — ADDITIVE to `Sel2`'s hand-seeded `world.combinePools`, never a replacement, so every existing seeded-world test keeps working unchanged). Real offspring bred by `enqueueBreedingJob` carry a `_genotype` field (`rawGenotypeToStack`) with a COMPLETE genome (every tracked trait, not just `species`), so the loop genuinely closes: bred offspring → deposited to cargo → gathered back into the pool on a later `q1` pass, fully scoreable. |

## Known gaps (not yet ported — see the audit this file's own history references)

- ~~**No real mutation graph / donor-set planner.**~~ **CLOSED.** `R8`/`Reach`/`T7`/`c0`
  now compute real AND-OR-fixpoint-backed target/donor/plan selection when
  `world.mutationGraph` is set — see `core/nodes/mutation_graph_core.lua`
  (ported from legacy `bee_mutation_graph.lua`), `rainbow_core.lua` (from
  `bee_rainbow.lua`), and `traitmax_core.lua` (from `bee_traitmax_mutation.lua`
  + `bee_traitmax.lua`, minus the Java-enum template-file reconciliation
  layer — see that module's own header scope note). `sim/run.lua` loads the
  real committed `legacy/bee_mutations.dat` (538 mutations, 18 leaves) to
  demonstrate this. The fixed-list fallback (`world.reachableSpecies`/
  `breedingSteps`/`baseSpecies`) still exists for worlds that don't set
  `mutationGraph` — every pre-existing seeded-world test keeps working
  unchanged.
- ~~**No real bee genetics.**~~ **CLOSED for both breeding paths, and for
  ALL S1 job types.** `core/nodes/genetics_core.lua` ports legacy
  `bee_keeper_sim.lua:161-343`'s `crossRaw`/`mate`/`attemptMutation`/
  `applyMutation`. `enqueueBreedingJob` (shared by Enq1 AND Enq2) now
  actually breeds real offspring for every job type either subgraph can
  produce:
  - S1's `mutate` job via `genetics_core.mate` (a real Mendelian mutation
    roll against `world.mutationGraph`'s recipe pairs, opt-in — needs a
    graph).
  - S1's OTHER job types — `grow`/`fix`/`convert`/`seedPrincess`/
    `seedDrone`/`growDrone` — via `genetics_core.crossRaw` (plain
    Mendelian inheritance, no mutation roll — the species pairing is
    already fixed by the job itself, e.g. `grow` breeds Common x Common).
    These cross the ACTUAL resident parent stacks looked up via
    `findResolvedParentStack` (checks cargo first, then
    `ctx.state.slotsByKey`), respecting whether each parent is genuinely
    pure or a hybrid carrier (`stackToRawGenotype`) — NOT reconstructed
    as "pure X" from just the job's allele name.
  - S2's imprint pairing via `genetics_core.crossRaw` (plain Mendelian
    crossing, no graph needed — imprinting concentrates quality-trait
    alleles onto an already-species-fixed target, it never changes
    species).

  All three paths deposit the resulting offspring stack into cargo, not
  just recorded intent.

  **BUG FOUND AND FIXED while extending to S1's non-`mutate` job types**
  (caught via a direct probabilistic-distribution check before it
  shipped, not silently): an early version reconstructed both parents as
  already-pure species (`pureRawGenotype(dir.allele1)`), which silently
  discarded a carrier's real hybrid genetics — a `fix` job (whose entire
  point is combining two carriers' actual alleles) would then
  deterministically produce a pure offspring every single time, instead
  of the genuine ~25%-pure Mendelian roll real carrier-x-carrier breeding
  has. Fixed by looking up each job's REAL resident parent stack
  (`findResolvedParentStack`/`stackToRawGenotype`) instead of
  reconstructing from the job's allele name; verified with a 40-trial
  distribution check (`genetics_integration_test.lua`) confirming BOTH
  hybrid and pure outcomes now actually occur.

  S2's combine-pool genotypes use a PLAIN-STRING species convention
  (`{active="Common", inactive="Y"}`, matching `s2_combine_core.lua`'s own
  `speciesKey`/`isGood` contract) while `genetics_core`'s dominance
  resolution expects species-as-a-TABLE (`{name=...}`, matching real
  Forestry/S1's convention) — `fake_world.lua`'s
  `normalizeSpeciesForGenetics` bridges the two shapes on the way into
  `crossRaw`, without mutating the original pool genotype or requiring
  either subsystem to change its own native convention.

  ~~**Scope was narrowed to `species`-only.**~~ **CLOSED** (fixed in the
  same pass that fixed the S1-mutate-path gap below): `enqueueBreedingJob`
  builds the imprint cross's trait list from `world.traitList` (species +
  every real Forestry chromosome), including any trait present on BOTH
  parents — not a hardcoded `{"species"}`. `full_genome_regression_test.lua`
  asserts every bred offspring's genotype has every tracked trait present.
- ~~**VISIT's `onNewBees` callback isn't a real parameter.**~~ **CLOSED,
  with a scope correction.** The literal duplication (`Visit1`/`Visit2` each
  hand-rolling the same "drive VISIT to a leaf via `Engine.step` in a loop"
  code) is gone -- both now call one shared `Visit.runToRest(ctx, "ex")`
  (`core/nodes/visit.lua`). The "callback parameter" framing itself doesn't
  apply, though: `chooseParentsMutate`/`chooseParentsImprint` were never
  actual legacy functions to begin with -- they're design-doc NAMES for
  what S1's/S2's own registered node chains (`core/nodes/s1.lua`/`s2.lua`)
  already do once VISIT pops back to them via each caller's own `children`
  wiring, not something that needs threading through `visit.lua` as a
  literal function value.
- ~~**S2's `combinePool` is still hand-seeded, not gathered from real
  cargo bees.**~~ **CLOSED.** `core/nodes/s2_gather_core.lua` ports legacy
  `gatherCombinePool` (`bee_keeper_manager.lua:412-425`): `computeWorkingTrait`
  (q1) now merges every genotype-carrying analyzed cargo stack into
  `ctx.state.combinePool` before computing the working trait — ADDITIVE to
  `Sel2`'s hand-seeded `world.combinePools[target]`, not a replacement, so
  every pre-existing seeded-world test kept passing unchanged (verified:
  all 30 test files, zero edits needed to prior tests).

  A cargo stack is "gatherable" iff it carries a `_genotype` field (the
  full raw genotype `genetics_core`'s shape) AND is analyzed —
  `rawGenotypeToStack` (S1's `mutate` path AND S2's own imprint path,
  since both share one `enqueueBreedingJob`) now attaches this to every
  REAL bred offspring, so the loop genuinely closes: an imprint pairing
  breeds a real offspring with a real genotype → deposited to cargo → a
  LATER `q1` pass gathers it back into the pool — verified directly
  (`s2_gather_integration_test.lua`'s last scenario re-gathers a just-bred
  offspring and confirms it's found).

  ~~**Scope was narrowed to `species`-only for S1's `mutate` path.**~~
  **CLOSED.** `pureRawGenotype`/`stackToRawGenotype` (`fake_world.lua`)
  build FULL raw genomes via `world.traitList` + `world.defaultGenomeFn`
  (real per-species starting stats, `allele_values.lua`'s
  wiki+source-verified `SPECIES_TEMPLATES`), not species-only stubs — a
  real bred bee's `_genotype` carries every tracked trait, exactly like a
  real Forestry bee never has a missing chromosome. An S1-bred bee
  gathered into S2's pool later therefore DOES carry real quality-trait
  alleles for `s2_combine_core`/`s2_pair_select` to score, same as S2's
  own imprint-bred offspring. Verified directly by
  `full_genome_regression_test.lua`: runs a real multi-cycle sim, asserts
  every bred offspring's genotype has every tracked trait present (none
  `nil`), and gathers/scores a real bred-or-starting cargo bee through the
  actual S2 pipeline without crashing (the exact original failure mode).

## Backends

- `sim/world/fake_world.lua` — the first backend. Minimal, but genuinely
  per-slot/per-position like real hardware (no shortcuts the real robot
  doesn't have), so timing/step-count behavior observed here is honest, not
  just a placeholder that happens to return a string.
- `mc/world/robot_world.lua` — the real-hardware backend (v0, 2026-11-28).
  It wraps the proven legacy hardware functions (`harvestSite`,
  `offloadSurplus`, `analyzeWorkingSlots`, `restockHoney`, `scanStorageCensus`,
  `consolidateCargo`, `restockFromStorage`, `Nav.*`) and refreshes
  `ctx.state.cargo`/`cargoSize`/`honeyCount` from a per-slot inventory read
  after every call. **v1 adds the traitmax climb**: T7 (legacy
  traitmaxTarget logic), Climb, c0 (legacy `buildSchedulerState` over the
  merged storage+cargo census, so core's `s1_scheduler_core` picks the
  job), and the hardware `fetchJobParents` / `enqueueBreedingJob`
  (swapQueen + one drone via swapDrone, behind legacy's apiaryLoadGuard).
  Rainbow/species modes, S2 and `discardSurplus` are still **stubs**
  (`mc_todo:<name>`, never touch the world). Driven by `mc/run.lua`
  (`probe`, or `cycle N` = real breeding); off-hardware tests
  `mc/world/robot_world_test.lua` + `robot_world_s1_test.lua` (parity
  with the live robot's first job); verified in-game (see
  `docs/mc_divergences.md`). No node file changed for it.

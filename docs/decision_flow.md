# Robot Decision & Pathing Flow

> **⚠️ MAINTENANCE REQUIREMENT — read before changing breeding/pathing logic.**
>
> This document is the human-readable map of *what the robot does, when, and why*.
> It is a required, living artifact — **not** optional scratch notes.
>
> **Any change to pathing or breeding decisions MUST update this file in the same
> commit.** That specifically means edits to: the main cycle (`M.runCycle`), any
> site runner (`runQualitySite`, `runMutationSite`, `runPerfectSite`,
> `executeJobAtApiary`), the apiary-load guard (`M.apiaryLoadGuard` /
> `classifyApiaryLoad`), lone-drone reclaim, storage/census logistics
> (`offloadSurplus`, `fetchJobParents`, `scanStorageCensus`), the genebank
> scheduler, or the culling policy. If you change the behavior, change the diagram
> and prose here to match, then re-run the test suite.
>
> Kept for **both** of us: it lets a fresh session (or a human) reason about the
> robot without re-deriving control flow from ~3k lines of Lua, and it's the
> reference we check pathing/breeding complaints against.
>
> Last verified against code: **v0.7.5** (2026-07-28); mc/ envcheck (unbreedable mutations, `envBlocked` claims, load guard + stuck queens) 2026-12-01.

---

## 1. Vocabulary

| Term | Meaning |
|---|---|
| **Apiary slot 1** | Queen/princess slot. Holds an unmated **princess** (needs a drone) or a mated **queen** (already breeding, will be consumed). |
| **Apiary slot 2** | Drone slot. |
| **Apiary slots 3+** | Product/output: combs, offspring drones, and the replacement princess. |
| **Cargo** | The robot's own inventory = the live candidate-bee pool (`config.workingSlots`). |
| **Storage** | Off-robot chests (the genebank). Round-trips cost travel, so they're minimized. |
| **Pure / hybrid** | A pure bee is homozygous for its species; a hybrid/carrier has two different species alleles. |
| **Pristine vs ignoble** | `isNatural=true` princess is renewable (pristine); `isNatural=false` is bred/degrading (ignoble). |

---

## 2. Top-level cycle (`M.runCycle`)

One cycle = one full pass over every apiary. Ordering is nearest-neighbor from the
robot's current position (direct flight, minimize travel), **not** fixed list order.

```mermaid
flowchart TD
    A[Start cycle] --> B{Honey low?<br/>estimate ≤ threshold}
    B -- yes, verified by scan --> C[Fly to storage, restock honey]
    B -- no --> D
    C --> D{Program configured?}
    D -- yes --> E[evaluateProgram:<br/>advance phase if goal met,<br/>set every site's mode<br/>traitmax → rainbow → perfect]
    D -- no --> F[Sites keep their own configured mode]
    E --> G[Order sites by proximity]
    F --> G
    G --> H[For each site, in travel order]
    H --> I[harvestSite: pull product slots 3+ into cargo]
    I --> J[analyzeWorkingSlots: identify new bees<br/>consuming honey]
    J --> K[Dispatch by mode → see §3]
    K --> L[harvestSite again:<br/>catch output this visit's<br/>final breeding tick just made]
    L --> H
    H -- all sites done --> M[consolidateCargo:<br/>merge matching stacks]
    M --> N{Any site came up<br/>empty-handed?}
    N -- yes --> O[ONE bounded storage trip:<br/>pull usable bees back to cargo]
    N -- no --> P[End cycle]
    O --> P
```

**Why this shape:**
- Honey first, so a low stock never strands a visit mid-analysis.
- One pass per site (harvest → analyze → decide → harvest), *not* two sweeps — a
  two-sweep design left half-set-up apiaries behind while harvesting everything
  else first, which looked like the robot "abandoning" a site.
- Storage read-back is **once per cycle and bounded**, only if some site starved —
  storage is otherwise a place we push surplus to, not poll every cycle.

---

## 3. Per-apiary decision (all four site runners)

Every runner shares the same front-end before it ever loads a pair. This is the
part that governs "does a drone go in, and next to what?"

```mermaid
flowchart TD
    A[Arrive at apiary] --> B{canWork == true?}
    B -- yes --> C[getBeeProgress<br/>advances/completes breeding]
    C --> D{Slot 1 still occupied?}
    D -- yes --> E[Return 'working / attempting NN%'<br/>← leave it, no load]
    D -- no, just finished --> F[harvest + analyze offspring]
    B -- no --> G
    F --> G[reclaimLoneDrone:<br/>if slot 1 empty but slot 2 has a drone,<br/>pull that stray drone back to cargo]
    G --> H{apiaryLoadGuard:<br/>classify slots 1 & 2}
    H -- 'queen' --> I[Return 'queen breeding — left untouched'<br/>← never touch a mated queen,<br/>even if canWork read false]
    H -- 'paired' --> J[Return 'pair already loaded'<br/>← keep the committed cross,<br/>do NOT re-pick a drone]
    H -- 'empty' --> K[Seed best princess from cargo<br/>into slot 1]
    H -- 'unpaired' --> L
    K --> L[Evaluate cargo drones → pick pairing → load one drone into slot 2]
    L --> M[Discard/off-load only under cargo pressure → §4]
```

### The apiary-load guard (why it exists)

`classifyApiaryLoad(slot1, slot2)` reads the **raw item names** (a mated queen is a
distinct `beeQueenGE` item; an unmated princess is `beePrincessGE`) — *not* the
analyzed genome, because a freshly mated queen is often still unanalyzed:

| Slot 1 | Slot 2 | State | Action |
|---|---|---|---|
| empty | — | `empty` | seed a princess |
| princess | empty | `unpaired` | **load a drone** (the one load case) |
| princess | drone | `paired` | leave — cross already committed |
| queen (or unknown occupant) | any | `queen` | leave — breeding, hands off |

**The bug this closed (v0.6.14):** previously the *only* thing stopping a
swapQueen/swapDrone onto an occupied slot 1 was `canWork()==true AND slot 1
occupied`. Whenever `canWork()` read **false** while slot 1 still held a bee
(output full, wrong climate/time, or a transient false), all four runners fell
straight through and loaded a pair anyway. That:
1. dropped a stray drone next to a mated **queen** (can't fertilize her — the drone
   just gets stranded in slot 2, the "random drones in the breeding slot"), and
2. re-picked a *different* drone next to an already-paired **princess** every visit
   ("random re-breeding").

The guard makes occupancy an explicit, name-based check instead of a `canWork`
side-effect. Verified by `bee_keeper_apiary_load_test.lua`.

---

## 4. Breeding-decision logic per mode

`runCycle` dispatches on `site.mode`. A global **program** (if configured) drives
every site through phases `traitmax → rainbow → perfect`; otherwise each site uses
its own configured mode.

| Mode / label | Handler | Goal | How it picks the pair |
|---|---|---|---|
| **traitmax/acquire** (Phase A) | `runMutationSite` → genebank scheduler | Bank the donor species whose *templates* carry the good alleles | Scheduler jobs (below) climb the mutation tree |
| **traitmax/combine** (Phase B) | `runQualitySite` | Concentrate good alleles into one max bee (species-agnostic) | Princess = best on-hand; drone = carries the working trait's good allele (`goodW` dominates), preferring an X-carrier once one exists |
| **species** | `runQualitySite` | Purify toward pure target species + max traits at once | Species tracked as one more trait; picks toward homozygous-pure |
| **perfect** | `runPerfectSite` | A species-pure bee that *also* carries the maxed allele set | Serial imprint, one trait at a time: introduce the allele via an X-carrier × donor, then homozygize within the species |
| **mutation** | `runMutationSite` | Obtain a species you don't yet hold | Look up recipe, load best satisfiable parent pair, re-attempt (probabilistic); on success hand off to `species` mode |
| **rainbow** | `runMutationSite` → scheduler | Build every reachable species' pure bank | Same scheduler as acquire, cycling the target through all species |
| **mc/ backend: bank chest** (2026-11-29) | `robot_world.syncBankChest` (`pb_core.bankPlan`), end of each round | Keep `config.bankStore` (default storage 2) as the bank: one row per species, princess + one clean stack of identical line drones | Deposits go to working chests only; off-line pure drones of done species are purged; a species' **pure bank is ONE identical stack** (2026-12-01: `pb_core.bankTarget`, the best homozygous group of pure X drones — a full stack of minD beats a smaller one, then more good alleles; the build is "bank stack < minD" and converges on that genome; spends take off-stack drones first, a stack drone only beyond minD); the purge keeps that stack + the traitmax line, spares up to `pureDroneKeep` in all (default minD + 4 = 20 since 2026-12-01; was minD 11-30, 2 × minD before) only while the bank stack is below minD — once the stack holds minD the bank is that ONE stack and no spares stay (user 2026-12-01: "the bank should only have 1 stack of min 16") and, KEEP-ASIDE, the best carrier of each good allele (e.g. shortest lifespan) no kept drone has; the rest are purged, before a perfect bee exists as well (rare good-allele carriers kept); identical pure drones (same stack signature) share one column and merge, and a banked group stays put against an equally good fresh one (2026-11-30); a placement that bounced (look-alike with different hidden NBT, no free drone column) is left alone for `config.bankRetryRounds` (10) rounds instead of shuttling it every round (2026-12-01 timing: ~23 s a round on Bobby); a bank-chest stack whose planned slot refused it is likewise left alone even when it found another free column, and a drone already in its row whose target column holds a different stack stays put — column order within a row is cosmetic (2026-12-01 `[bank-moves]`: Bobby's Rocky singles rotated B7→B9→B8→B10 and Forest x19/x1 swapped every round, 16 moves a round) |
| **mc/ backend: product ejection** (2026-12-01) | `robot_world.trashCombs` (`_toProducts`, `_toTrash`), under cargo pressure (`depositToStorage`) and at the end of each round; setup scan `bee_keeper_setup.scanArea` (`parseRole`) | Every harvested non-bee item (combs, pollen clusters, royal jelly, honeydew, ...) is a PRODUCT; Apiarist's Chests take only bees, so products clog cargo (in-game: Timmy clogged by pollen + royal jelly, the old rule only trashed items named "comb") | Products go into the product dump(s) (`productPositions` in the sites file, or `config.productPositions`); what doesn't fit, or everything when no dump exists, goes to the trash at `trashPos` (`config.trashCombs`); never a bee, never the honey slot. BATCHED (2026-12-01 timing): the end-of-round ejection waits for `config.productEjectStacks` (3) product stacks unless cargo has < 4 free slots; under cargo pressure it always runs. The setup scan asks the role of every chest it finds (h = honey, p = products, s = bee storage, b = bee bank; Enter = the classifier's guess) and saves the bank chest and product dumps from those answers |
| **mc/ backend: fertility-1 donors spent** (2026-11-30) | `robot_world.selectQualityDrone` (p3, `PBC.spendable` `freeSpecies`), `computePerfectTraits` (pD) | A fertility-1 donor's bank can't multiply (pure x pure returns one drone per drone), so its reserve is worthless | The combine may spend its pure drones down to the last; pD never starts a donor breed for it. In-game: Timmy's Rocky at 1P/1D held the environment traits away from the combine for 40 rounds |
| **mc/ backend: surplus tiers last** (2026-11-30) | `s1_scheduler_core.deepestUnmetStep` (c4) | Climb steps: a parent's princess-surplus tier exists only to feed its child | Two passes: every step's princess-reserve / drones tiers first, then the surplus tiers. In one pass a parent's surplus convert took the child's carrier princess back (Bobby: seedPrincess Industrious <-> convert Diligent, Noble <-> Imperial, 30 rounds) and the child's fix never ran |
| **mc/ backend: donor alleles first** (2026-11-30) | PB loop `pD` → `pbDonor` (`robot_world.computePerfectTraits` / `donorBreedJob` → `_xTraitmaxJob`) | Before the combine spends a donor, its pure bank must carry what it donates (`plan.perTrait`): a pure princess + a pure drone GG on those traits | X traitmax breed over species + the donated traits; a donor's grow pairs GG parents first; apiaries spread over the failing donors (fewest claims first, at most `config.donorApiaries` = 2 per donor); the donor's pure drones join its drone pool above the rescue floor; its princess must carry the donor species (never another species' princess GG on a donated trait); evidence in `docs/donor_sim_results.md` |
| **mc/ backend: upgrade gain** (2026-12-01) | `robot_world._spreadJob` (class upgrade, after `PBC.bankCross`) | Bank princess x pure X drone, until X has a traitmax bank | The drone is the one bringing a good allele on the most traits the princess is not GG on (ties: the usual drone score); with no gain anywhere, the usual pick. In-game, Timmy's Industrious bred a 199-drone stack GG on all but lifespan into copies of the princess for 100+ rounds while the one Shortest-lifespan drone sat unused |
| **mc/ backend: converge line floor** (2026-12-01) | `robot_world.selectQualityDrone` (p3 CONVERGE) | A perfect princess crossed with the drone closest to the line genome | Converge may spend giga line drones below the 64-drone bank, but never once storage holds `genebank.lineFloorDrones` (default 16) line drones or fewer; then it takes a non-line perfect drone or falls through to `selectBestDrone` |
| **mc/ backend: traitmax breed** (2026-11-30) | `robot_world._spreadJob` → `_xTraitmaxJob`; PB loop `selectQualityPrincess` / `selectQualityDrone` | Imprint stage of every species, and every fertility-1 species: one combined breed over species + traits | Princess = the user's score (`pb_core.princessScore`), drone = `selectBestDrone` + line tiebreak (`pb_core.neutralMatch`), pure X drones held as a RESCUE reserve (`config.rescueFromBank`); evidence in `docs/traitmax_sim_results.md` |
| **mc/ backend: wiki traitmax** (2026-12-01, `config.traitmaxMethod = "wiki"`, pen 5 only) | `robot_world._xTraitmaxJob` → `_wikiTraitmaxJob` | Same stage as the traitmax breed, on a robot with the switch on | The GTNH wiki method: princess classes 1 finish (X GG, rest GG) > 2 het x het > 3 STARTER (a giga LINE princess: the line genome, no X) x the X-carrier drone missing the fewest (no copy 10, one copy 1) > 4 X carrier x a starter drone (giga line first) > 5 recycle x a starter drone; no X carrier anywhere -> RESCUE a starter with a pure X drone above the floor; classes 4/5 take a giga LINE drone; none spendable -> one apiary GROWS the line (line bank princess x line drone, reserve kept); several apiaries may share one wiki target (after the unclaimed targets; each with its own princess); sim `wiki` / `wiki/line` in `docs/traitmax_sim_results.md` |
| **mc/ backend: BFS climb** (2026-11-29) | `robot_world.selectNextTargetSpecies` → `bfsClimbTarget` (`pb_core.bfsFrontier`) | After the spread has nothing unblocked left, climb one BFS layer out to a new species | Bred via the spread's REBANK path; full detail in `docs/rainbow_traitmax_flow.md` |
| **mc/ backend: fixed climb list + foundations** (2026-11-30, Watson) | `bfsClimbTarget` with `config.climbList = "plains"` (`pb_core.climbListOpts`, `mc/plains_targets.lua`); `specialGate` / `ensureFoundation` with `world.foundation` (`foundation/dislocator.lua`) | Climb only the listed S/A Plains trees, each species by its one listed recipe; foundation recipes only at the dislocator's apiary | The needed block is swapped under that apiary right before the A x B load; generated by `tools/plains_targets.py`. The list drops the six elementals (their mutations need climate the site can't give) and treats Sinister / Fiendish / Demonic as imports, bred by hand in the Nether (the sim's starting chest holds them). Crystal clusters stay side-mounted: each one only moves between its home cell and the foundation (`dislocator_core.plan`). After every swap Watson checks the slot from the view cell; a mismatch (a crystal broken in transit) sets a stop flag that blocks foundation loads until the user runs `dislocate clear` |
| **mc/ backend: startup facing probe** (2026-12-01) | `mc/run` → `mc/world/orient.faceHome` before `Nav.setHome` | Never assume the startup facing: check the charger below, step off and back with geolyzer scans, turn to `config.homeFacing` | Refuses to start when not on the charger or when the probe is ambiguous. Before this, a robot re-placed on its charger facing the wrong way ran in a rotated frame (Watson, 2026-12-01: out of the pen, chests taken for apiaries). Every charge also RE-ANCHORS: home must have the charger below (position exact again), the facing is re-probed and Nav restarts there. A robot that finds no charger at home is LOST: beep, stop where it is, failsafe doesn't fly it (Watson had drifted and waited forever for a charge). `tools/world/scanrect.lua` probes the facing too |
| **mc/ backend: full-cargo honey deadlock** (2026-12-01) | `robot_world.depositToStorage` (the `ins` leaf, reached from `ex` when cargo is full) | In-game Fister + Sherlock: cargo 31-32/32 of UNANALYZED bees with honey 0. A full cargo routes `ex -> ins`, so `newb` (analyze) and its `honey` refuel child never ran, and unanalyzed bees can't be offloaded: "analyzed 0 of 28" every visit, stuck for good | Before offloading, if cargo holds an unanalyzed bee: a non-honey item in the honey slot (in-game Fister: a Diligent drone landed there once the honey ran out, and `restockHoney` refuses an occupied slot) is moved to a free cargo slot, or with a full cargo into a working store; honey slot empty -> `refuelFromHoneyBarrel` (fly to the honey chest), then honey on hand -> `analyzePending`, then offload as before |
| **mc/ backend: MVP UI trips + restarts** (2026-12-01, `mc/features/ui.lua`) | `startup` / `roundEnd` / `runEnd` feature hooks (`mc/features.lua`); autostart `mc/boot.lua` from `.shrc` | The user robot's own errands around the breeding: the lamp lever next to the charger, the honey chest, a clean stop on the charger | STARTUP (on the charger): find the lever once (cached spot, setup `lampLeverPos`, else the redstone lamp in the 8 cells around home, then the lamp's 4 cardinal sides; `/home/mc_lamp.dat`) and sync the lamp, then back home. ROUND END: user commands (`shutdown` -> `f.requestStop`); cargo honey below `config.honeyLowAt` (32) -> fly to the honey chest at most every `config.honeyCheckRounds` (3) rounds and count honey drops + honeydew, chest + cargo still low -> `honey_low` notice (removed when refilled); lamp visit when a notice is new, when about to charge or stopping, every `config.lampCheckRounds` (5) rounds while lit, or after an ack on the screen: lever off while lit = the user acknowledged (`notices.ack` on the keys lit), pending -> `useDown` on, nothing pending -> off. RUN END: lamp synced, `Nav.gotoHome`, charger below -> `/home/mc_clean`. A start without that flag raises `dirty_shutdown`; `mc/boot` first asks the user to put the robot on its charger (the orient probe still runs on every start, clean or not) |

### Genebank scheduler jobs (acquire / rainbow)

Job types: `mutate`, `grow`, `growDrone`, `convert`, `fix`, `seedDrone`,
`seedPrincess`, `done`, `blocked`. `executeJobAtApiary` picks parents **greedily and
fertility-aware** — the princess closest to the pure target, then the drone that best
complements her, species weighted high so consolidation never trades species purity
for a stat.

#### APIARY CLAIMS (mc/ backend, 2026-11-30)

Several apiaries breed in parallel only for a **parallel use case**: restocking a
different bank, or pushing a separate tree. Each apiary claims the species its loaded
climb job raises until its offspring is harvested; every other apiary's scheduler skips
that species (`s1_scheduler_core.isBusy`, fed `state.busy` by
`robot_world.buildSchedulerState` from `ctx.state.siteJobs`). One bank = one apiary,
since a banked princess is only ever used for her own bank's `grow`; free princesses and
drones are shared between trees. With nothing parallel left for the current target the
apiary tries a **LOOKAHEAD** job (2026-11-30, user: "if spare capacity, then breed up";
`robot_world.lookaheadJob`, from s1 `c4` / `cBlock`): the next donors' / climb-list
targets' trees, lowest priority, never a species of the current target's tree, and at
the foundation apiary only after every targeted job (a targeted foundation mutation
wins the next load; a lookahead queen is not evicted). Only with no lookahead job
either does it idle (`blocked: idle, no parallel job`). The spread (Sel2, incl. its BFS climb pick) and the
perfect-bee loop claim the same way (`robot_world._busyElsewhere`); the perfect line
counts as one tree (`"@perfect"`). A job whose parents can't be fetched marks its species taken for the rest of the
round (`ctx.state.failedThisRound`), so the other apiaries don't retry the same fetch. The spread does the same
(2026-11-30): a failed spread load marks its target, and a spread job's princess is reserved for the round as
soon as it is picked (`ctx.state.princessTakenThisRound`), so parallel apiaries take different princesses.
Species this pen **can't breed at all** (`ctx.state.envBlocked`, set by `mc/features/envcheck.lua`; see
"Unbreedable mutations" below) count as taken by every apiary for good, so no apiary retries them and the
lookahead moves on to the next tree.

**Free hybrid princesses seed drone carriers:** when a species X needs pure drones and
has carrier drones (W:X) but no carrier princess, and its parent has no surplus pure
princess, `buildDroneJob` crosses a FREE hybrid princess (the richest carrier species,
never X) with an X drone (`seedCarrier`); `fix` (V x W) then breeds pure X drones. The
bank princess is never used. (Bobby: Majestic sat at P1 D0 W24 waiting on a surplus Noble
princess.) Princess needs stay with `replenishJob` rung 3, which serves a species with no
princess first.

**Surplus drones in the bank chest:** the bank-chest sync stacks a species' surplus pure
drones in with its reserve. A climb job's pure `D:X` drone may therefore come out of the
bank chest, **one bee**, but only while X is above its drone reserve
(`s1_scheduler_core.droneSurplus`). The reserve itself is never fetched (only `grow`
reads the bank freely).

#### DRONE REQUESTS (mc/ backend MVP, 2026-12-01)

Every engine descent now starts at **`Req`** (`core/nodes/req.lua`), which runs in front of `Mode`:

```mermaid
flowchart TD
    Req{"pending request this apiary may take?<br/>(req_core.pick)"} -->|yes| VisitR["visitApiary()"] --> Busy{"queen / pair loaded?<br/>(apiaryBusy)"}
    Busy -->|yes| BusyR["request waits for a free apiary"]
    Busy -->|no| rGrow["job = grow X,<br/>traitmax princess x traitmax drone"]
    rGrow --> rFetch["fetchJobParents()"] --> EnqR["enqueueBreedingJob()"]
    Req -->|no| Mode
```

**Inputs and claims**
- `ctx.state.requestGrow` lists the species whose orders are still short. `mc/features/requests.lua` sets it at each round end.
- The **foundation (special mutation) apiary never takes a request**. User rule: mutations come first there, and every other apiary puts requests first.
- A busy apiary (queen or pair loaded) takes no request: its parents aren't fetched, and the order waits for a free apiary.
- One apiary works per species, using the same claims as above (`_busyElsewhere`). Different species run in parallel.

**The grow itself**
- With `traitmaxOnly`, `enqueueBreedingJob` loads only a traitmaxed princess with a traitmaxed drone.
- If either is missing, it answers `request_blocked: ...` and grows nothing.

**Round-end feature (`requests.lua`)**
- **Menu chest:** holds one traitmaxed drone token per finished bank, meaning a bank with a traitmax princess and drones above the reserve.
- **`fulfil_requests` command:** the robot sucks the drone tokens out of the request chest, queues one 64-drone order per token, and puts the tokens back in the menu chest.
- **Delivery:** an order is delivered to the output chest only when a full stack sits **above** `genebank.minDrones`. The reserve is never handed out. Delivery raises a `request_done` notice, or `output_full` if the chest is full.

#### THE RESERVE INVARIANT (the bank is capital — spend only surplus)

Each species keeps an **inviolable bank**: `minPrincesses` pure princesses (default 1)
+ `minDrones` pure drones (default 8). **Banked purebreds are never consumed to climb
the tree.** A species is stocked to its reserve **plus one surplus unit in each role
it is spent in** (a *princess parent* → `minP+1` princesses; a *drone parent* →
`minD+1` drones); only that **surplus** is ever spent in a cross. Build order per
species: **princess reserve → drones (reserve + surplus) → princess surplus** — drones
first because surplus drones are what a surplus princess is purified against.

Consequences:
- The **only** job allowed to use reserve bees is `grow` (pure × pure) — it conserves
  the princess (pure offspring replaces her) and nets drones. This is the sanctioned
  "breed the bank together" that mints surplus. **Stacking nudge (v0.7.4):** `grow`/
  `growDrone` prefer a drone whose genome is *identical* to the chosen princess, so
  offspring are one genome and the drone bank converges toward a single stackable slot
  (a ~2-slot bank) instead of sprawling across near-duplicates. Full 2-slot stacking is
  only reached once the bank is homozygous-identical (i.e. after traitmax).
- Cross-species spends (`seedPrincess`, `seedDrone`) take **only** a foreign parent's
  surplus; `growDrone` (pure princess × carrier drone) fires **only** from a surplus
  princess. A parent at its reserve is *built up first*, never drained.
- **Reuse everything else (v0.7.3):** a `mutate` parent may be a pure **surplus** OR a
  hybrid **carrier** of the needed species (`canSupplyPrincess` / `canSupplyDrone` in the
  scheduler; `pAllowCarrier` / `pAltKey` fetch+match fallback in the manager). Preferring
  the byproduct carrier over first purifying it is "cross the children instead of fetching
  a fresh princess" — a Forest-carrier princess still triggers Forest × Wintry → Common on
  its cross position. So the scheduler no longer proactively *converts a byproduct back
  into a spare pure base princess* (the "converting toward Forest" churn is gone); bases
  build only their **reserve + drone surplus**, and princess surplus, if any, comes from
  pristine restocks. Carriers are working-stock, so this never touches the bank.
- Topological order sequences it: a parent (earlier step / base Phase 1) reaches its
  surplus before the child (later step) spends it.
- Bases need **renewable surplus**: a base at reserve with no byproduct carrier to
  convert `blocked`s + beeps for a pristine restock rather than eating its reserve.

This replaced a real bug (`[sched-diag]` logs) where the scheduler spent a species at
a thin `recoveryDrones` floor — draining a pure Common princess to zero and sacrificing
pure **Forest** to rebuild it — instead of growing the Common pair it was holding.
`recoveryDrones` is retired. Reserve enforcement is a pure `bee_genebank.lua` concern
(`canSpendDrone` / `canSpendPrincess`, both surplus-only), and the never-deplete-reserve
invariant is covered by `bee_genebank_scheduler_test.lua`.

**Key genetics reality (GTNH/Forestry):** mutations yield **hybrids**, not pure
offspring. The first pure of a species is bootstrapped from two carriers (`fix`, ~25%
pure); `grow`/`convert` then build the bank, and only surplus climbs. Slower than the
old aggressive spend, but it never throws a purebred away.

#### Physical BANK CHEST (v0.7.2 — optional, on top of the count invariant)

When `config.bankStoragePositions` names one (or more) of the storage blocks as the
dedicated **bank chest**, the reserve is separated *physically*, not just by count:

- **Deposit routing** (`depositBeesAcrossStores`): a pure bee tops the bank up to the
  per-species reserve (`minP` princesses + `minD` drones) **first**; every **surplus
  pure and every hybrid** goes to the **working stores**. Hybrids never enter the bank.
- **Fetch restriction** (`fetchJobParents` → `pick`): the census tags each fetch-index
  slot with `bank=true`/nil. Every climbing job draws **only** from working (or resident
  cargo) slots — the bank is skipped. The **one** job allowed to read the bank is `grow`,
  which breeds the bank pair to mint surplus drones into the working stores and returns
  the pristine princess to the bank ("breed from the bank to get more drones").
- The scheduler's surplus math is **unchanged** — pure counts still fold bank + working
  together, so `total > reserve` still gates every spend. The chest just guarantees the
  reserve is never the copy that gets fetched. Leave `bankStoragePositions` nil to keep
  count-only protection. Setup (`bee_keeper_setup`) prompts which block is the bank.
  Tests: `bee_storage_bankchest_test.lua`.

### Special-condition gate (mutation)

Before a mutation step whose recipe needs a foundation block / biome / climate /
time the robot can't provide, it **beeps and waits** for the user to set it up, then
proceeds (`gateSpecialConditions`). The mc/ backend never waits: it defers the step
unless the user accepted the condition (`mc/accept`) or, at the foundation apiary,
the dislocator array has the block (`robot_world.specialGate`).

### Unbreedable mutations → output chest (mc/ backend MVP, 2026-12-01)

`mc/features/envcheck.lua` (logic: `envcheck_core.lua`), once at startup and at every
round end (feature hook `roundEnd`, after the bank sync):

```mermaid
flowchart TD
  W[wanted: climb list steps + parents + targets + imports,<br/>traitmax donors, every species in the census] --> R{any recipe of X<br/>feasible here?}
  R -- "yes, or X is a leaf (hive bee),<br/>or pure P+D in the pen and X can work here" --> OK[breed as usual]
  R -- no --> B[X BLOCKED: pick the recipe with fewest blocked parents,<br/>most parents in stock, best chance]
  B --> P[blocked parent? analyse it too: order lists parents first<br/>Sinister -> Fiendish -> Demonic]
  B --> E[ctx.state.envBlocked: every apiary treats X as taken]
  B --> N[notice mutation_manual: why, where to breed it, the pair]
  B --> D{surplus parent above the reserve,<br/>not a bank slot, not blocked,<br/>not delivered before?}
  D -- yes --> O{output chest has room?}
  O -- yes --> OUT[1 princess + up to 4 drones into the output chest]
  O -- no --> F[notice output_full; bees stay in storage]
  D -- no --> WAIT[notice says the robot delivers once it has a spare one]
```

A recipe is **feasible** when every special condition is met here (pen climate, biome
tags, a foundation block the dislocator array has, an accepted GT machine; moon / day /
"better success" text counts as met; the Nether / End, other dimensions and calendar
windows never are), its princess parent can **work** in the pen's climate, and the result
can work here (species climate from `bee_species.dat`, widened by the template's
tolerance). On Martin's Plains pen: Sinister, Fiendish, Demonic (Nether; Hellish/Arid),
Clay (Damp), Tin and Salt (Clay princess), Lapis (Demonic princess). A species stops being
blocked when it becomes growable here, and its notice is removed. `config.envcheck.allow`
overrides. User command `scan_input`: princesses and drones in the input chest are taken,
analysed, stored in the working chests (the bank sync moves pure ones into the bank) and
summarised in an `input_scanned` notice; queens and other items stay.

**Load guard** (user, 2026-12-01: Martin had put a Sinister queen in an apiary instead of
telling the user). A princess goes into an apiary only if her species can **work** in the
pen's climate (`envcheck_core.refuseLoad`, asked by `robot_world` right before the drone
goes in, on both load paths: climb jobs and quality / spread jobs). A refused load returns
`env_refused:<species>` and the species is taken for the rest of the round. A queen already
in an apiary that can't work here (the first round end looks at every apiary's queen slot)
gets a `mutation_manual` notice `queen:<site>` telling the user to take her out by hand
(the robot can't take queens out); later rounds look only at those apiaries and clear the
notice once she is gone. On Martin, before the guard, Sinister, Fiendish, Demonic and two
Marshy queens held all 5 apiaries and made nothing.

```mermaid
flowchart LR
  L[load a princess of species S] --> G{S can work in the pen's climate,<br/>or S is on config.envcheck.allow?}
  G -- yes --> IN[drone in, then the princess]
  G -- no --> X[env_refused:S, S taken this round]
  Q[round end: queen slot of each apiary] --> QW{queen can work here?}
  QW -- no --> QN[notice queen:site: take her out by hand]
  QW -- "yes / gone" --> QC[clear queen:site]
```

---

## 5. Logistics & anti-hoarding

- **Lone-drone reclaim** (`reclaimLoneDrone`): if slot 1 is empty but slot 2 holds a
  drone, pull it back to cargo before seeding a new princess — otherwise she'd mate
  the leftover drone (a wrong cross). Runs at the top of every site runner.
- **Cargo pressure off-load** (`offloadSurplus`): only when cargo is genuinely
  tight. Keeps the *current job's parent bees resident first* (protected keys), then
  by size, within the keep budget — so the scheduler isn't forced to re-fetch the
  same parents from storage next cycle.
- **Incremental storage census** (`censusApplyStack`): the bank census is a cache,
  updated in place on every deposit/fetch (±size, slot bookkeeping) so the robot
  does **not** re-sweep all chests each visit. Self-heals via a periodic full
  rescan (`censusRescanEvery`, default 12). Note the census tracks two things that
  can drift: **counts** (`convertible`/`convertibleDrones`, in *bees*) drive the
  scheduler's job choice, while the **slot index** (`slotsByKey`, in *slots*)
  resolves the actual fetch.
- **Fetch self-heal** (in `runGenebankSchedule`): if `fetchJobParents` misses (the
  scheduler's count promised a parent the slot index can't supply — a stale
  delta), the code does a full `scanStorageCensus` + index rebuild and retries the
  fetch **once**. This stops a drifted count from idling a free apiary for a whole
  cycle (the "only one pair fetched for two apiaries" symptom); if the parent
  genuinely doesn't exist, it then blocks honestly on ground-truth data.
- **Cull redundant hybrids** (`cullBankedHybrids`, throttled by `cullEveryVisits`):
  trash a hybrid **only** once **both** species it carries already have a
  self-sustaining pure set (a pure princess **and** a pure drone). Of those, trash
  hybrid drones and *ignoble* princesses; keep *pristine* princesses. Never touches
  a hybrid carrying any species that still lacks a pure set (it may be that
  species' only carrier).

---

## 6. Where to look in code

| Concern | Symbol / file |
|---|---|
| Main cycle | `M.runCycle` — `bee_keeper_manager.lua` |
| Program phases | `M.evaluateProgram`, `bee_program.lua` |
| Quality / species breeding | `M.runQualitySite` |
| Mutation / rainbow | `M.runMutationSite`, `bee_mutation_graph.lua` |
| Perfect (combine) | `M.runPerfectSite`, `bee_combine.lua` |
| Genebank scheduler | `runGenebankSchedule`, `executeJobAtApiary`, `bee_genebank_scheduler.lua` |
| Apiary-load guard | `M.classifyApiaryLoad`, `M.apiaryLoadGuard` |
| Lone-drone reclaim | `M.reclaimLoneDrone` |
| Storage census cache | `M.scanStorageCensus`, `M.censusApplyStack`, `M.offloadSurplus` |
| Culling | `M.cullBankedHybrids`, `M.speciesHasPureSet` |

# In-game divergences (real hardware vs. logs / code / sim)

Running log of every place where what the robot DOES in the GTNH test pen
differs from what its log, the code, or the sim says it should. Each entry:
what was seen, how (dumpstate snapshot, log line, screenshot), status.
Collect evidence with `tools/world/dumpstate.lua` (Debug Card) +
`pen_report.py` / `compare_cargo.py`. See `docs/mc_controls.md` → "Test
procedure".

## 2026-11-28 (first autonomous session)

### Legacy program (v0.7.x on the robot)

1. **Storage census counts the Charger as a bee store.** `bee_keeper_sites.dat`
   lists `storagePositions = {(0,0),(0,3)}` and (0,0) is the OC Charger
   (1-slot inventory). The log then reports `[storage full] All 2 storage
   block(s) are full ... [store 1] size=1 occupied=0`, and the robot stops
   to wait for a key press while the real chest (store 2) has 98 free slots.
   The second Apiarist's Chest at (1,3) is not in the list at all.
   *Status: root-caused, not fixed (legacy is frozen).*
   `legacy/bee_keeper_setup.lua` `classifyBlock` returns `"storage"` for
   ANY block with `invSize > 0` that didn't match apiary/trash/honey
   first. The OC Charger exposes a 1-slot inventory, so it becomes store 1.
   Fix for the rewrite's scanner: exclude known non-bee inventories
   (`OpenComputers:charger`, the robot's own blocks) by name, or require a
   minimum size (an Apiarist's Chest is 125). The missing (1,3) chest was
   probably placed after the scan; a `rescan` would pick it up.
2. **Honeydew restock: first attempt always fails.**
   `[restock-diag] matched slot 1 (Honeydew x64) but suckFromSlot(side=0,
   slot=1, count=64) into freeSlot=1 moved false`, then a later path
   succeeds (`honeyCount now 64`). Seen on every run. *Status: open, harmless.*
3. **Main storage gets fully drained.** After about 20 min of traitmax the
   main chest went from 12 stacks to 0 (all pure princesses and both 64-drone
   stacks pulled into cargo/apiaries). That conflicts with the "genebank
   reserve is inviolable" rule (min princesses/drones should stay banked).
   *Status: open, needs a step-mode reproduction.*
4. **The log's cargo view matches reality where it overlaps** (verified with
   `compare_cargo.py`: slots 13 and 15 matched exactly, and the honeydew slot is
   slot 1 as configured). Mismatches seen were timing only: the dump was taken
   after newer log lines. Use step mode for exact diffs.
5. **Breeding progresses:** within 20 min after a reset it bred Common,
   Cultivated/Common and Common/Noble hybrids from Forest × Meadows.

### Rewrite (core/ engine on hardware via mc/world/robot_world.lua)

6. **Honey restock lives inside analysis on hardware.** Legacy
   `analyzeWorkingSlots` restocks honey itself, so on the real robot the
   graph's `newb -> honey` (`refuelFromHoneyBarrel`) branch never fires:
   `newb` already returns with honey 64. In the sim, that branch is the only
   restock path. *Status: open.* Decide whether the node graph or the
   legacy function owns restocking, then make the other one stop.
7. **First probe run matched reality exactly:** storage census
   Forest/Meadows 5P + 64D each = the reset chest; both apiaries empty;
   192 slot queries; robot returned home.

8. **Nav does not restore facing on return home, and dead reckoning drifted
   by one block.** `Nav.gotoHome` restores position only; the robot ends up
   facing its last leg's direction, but the next run's `Nav.setHome`
   assumes the startup facing (west). So any restart without re-placing
   the robot corrupts dead reckoning, a plausible cause of past "robot
   wandered off" episodes. `mc/run` now turns back to the startup facing
   after `gotoHome`. Separately, after the probe run (`returned home: true`)
   the robot was really at (-219, 79, -11), one block WEST of the Charger
   (-218), so the tracked position drifted by 1 during the run.
   *Status: facing fixed in mc/run; the 1-block drift is open (measure:
   dumpstate gives the real robot position after each run).*
9. **The rewrite bred on hardware, matching legacy's decision.** `mc/run
   cycle 8`: T7 picked donor Cultivated; S1 chose `mutate Forest x Meadows
   (step Common)`; fetchTrip pulled 1 princess + the 64-drone stack;
   Enq1 loaded both apiaries; round 2 harvested 6 offspring. The same
   first job legacy logged from the same reset state (and the offline
   parity test `mc/world/robot_world_s1_test.lua` asserts it).
10. **Sim gaps found while porting:** `sim/run.lua` never loads traitmax
    templates, so the sim's T7 only ever takes the hard-coded
    `perfectSpecies` fallback; the real template-driven donor selection
    was never exercised in the sim. fake_world's
    `targetSpeciesMetBankingReq` returns the truthy string `"no_target"`
    when there's no target, so `Chk1 -> Bank` fires with nothing to bank.

11. **Scheduler deadlock: princess parent stuck at its reserve. FIXED in
    core.** Both legacy (its July 28 log ends in endless
    `[traitmax 1 left] blocked:no actionable job (replan)`) and the rewrite
    (rounds 5-8 of `cycle 8`) blocked from the same real state: Forest pure
    princesses = 1 = reserve, a `V:Forest` carrier princess in cargo, 68
    pure Forest drones. `seedPrincess`/`mutate` need a SURPLUS princess;
    `basePhaseJob` only converts when a species is strictly BELOW its
    reserve; Forestry mints exactly one princess per queen, so nothing could
    raise the count. Fix: `s1_scheduler_core.replenishJob`, a fallback that
    `c4` consults only when `deepestUnmetStep` finds nothing. It schedules
    `convert` toward a princess parent that is at its reserve, has a carrier
    princess and has surplus pure drones (spends a carrier + one surplus drone,
    never the reserve). Regression test from the real snapshot:
    `core/nodes/s1_replenish_test.lua`. **Verified in-game**: the next run
    loaded `convert (replenish Forest princesses)` at the previously blocked
    site. Legacy is unchanged (frozen).
12. **OpenOS caches modules across programs in one boot.** A second `mc/run`
    in the same boot failed (`node 'Start' is already registered`), and
    legacy's config table (with its cached `_bankCensus`) would also carry
    stale state into the next run. `mc/run` now unloads `core.*`/`mc.*`/
    `bee_*` modules at startup. Legacy's own runner has the same latent
    issue if started twice without a reboot.
13. **Restart without re-placing works now.** After the facing fix (#8),
    `mc/run cycle 6` started from where `cycle 8` ended, flew to both
    apiaries and loaded them, so dead reckoning held.

14. **Result after the fix (`cycle 6`, Debug Card snapshot 07:26):**
    first pure **Common** bank (1 princess + 7 drones), first pure
    **Cultivated** (1 drone, the traitmax donor target), Majestic seen
    as a hybrid. The robot ended exactly on the Charger cell again, so dead
    reckoning held across two consecutive runs. The chest kept its
    reserves (Forest P 1, Meadows P 5) instead of being drained like
    legacy's (#3), which suggests #3 is legacy-specific (it fetches/offloads
    differently), not shared scheduler logic.

15. **Census can't see apiary queens, so a banked donor flips back to
    unbanked.** Once Cultivated's only pure princess was a grow queen in site2,
    storage+cargo showed P=0; T7 bounced between Cultivated and Majestic every
    round, and the other site blocked on parents that were in the apiary
    (`cycle 12`, rounds 3-11). Legacy's census has the same blind spot.
    Fix (robot_world): remember pure GROW queens per site
    (`ctx.state.pendingGrowQueens`) and count each as a pure princess until
    that site's offspring is harvested (a grow cross always returns one).
    Verified: T7 stayed on Majestic every round after the fix. Side
    effect: the other site may plan a job needing that princess and get an
    honest `fetch_failed: no P:Cultivated` for a round.
16. **Second scheduler deadlock: princess parent with only carrier
    DRONES. FIXED.** Toward Majestic (plan Common=Forest×Meadows,
    Cultivated=Common×Forest, Noble=Common×Cultivated,
    Majestic=Noble×Cultivated), the new `[s1-diag]` line showed Common
    P=1 V=0 W=4, Forest P=1 (reserve), Meadows P=7: `seedPrincess` only
    ever uses the step's own princess species (Forest, no surplus), and
    nothing used the 6 surplus Meadows princesses. `replenishJob`'s second
    rung seeds carriers of the stuck parent with the richest surplus
    princess species. **Verified in-game**: both sites seeded Common carriers
    from Meadows, then the normal ladder resumed (`convert`/`grow` Common).
    Regression: `core/nodes/s1_replenish_test.lua` scenario 6.

17. **End state after fixes #15/#16 (`cycle 10`, snapshot 08:10): 20
    apiary loads, 0 blocks** in 10 rounds × 2 sites. Pure banks: Common
    2P/15D, Cultivated 1P/9D, a pure Majestic drone; reserves intact
    (Forest 1P/70D, Meadows 4P/60D); the main chest holds 35 stacks from
    offloads. The robot ended on the Charger after the third consecutive
    restart-run. Unexpected: hybrids include `gendustry.bee.red` and
    Diligent. Not in the plan; check whether they come from a mutation the
    graph doesn't model, or from the reset copies.
18. **Still open / next:** S2 (the combine/"spread" phase once donors are
    banked), rainbow/species modes, and `discardSurplus` are stubs; Enq1
    picks the first matching cargo bee (legacy ranks by purity /
    `BB.selectBestDrone`); legacy divergences #1 (Charger as store) and
    #3 (storage drained) are unfixed in legacy; the 1-block drift after the
    very first probe run was not reproduced since.

19. **`cycle 60` (overnight, unattended): 116/120 loads, 0 scheduler blocks,
    but no pure Majestic princess.** Job mix: 44 seedPrincess, 40 convert,
    20 fix, 10 grow, 2 mutate. The 4 non-loads were `fetch_failed: no
    P:Noble` (the grow-queen side effect of #15). End banks (storage only):
    Common 1P/36D, Cultivated 1P/9D, Noble 1P/17D, **Majestic 0P/6D**,
    Forest 1P/70D, Meadows 1P (its 6 surplus princesses spent by the #16
    seed rung, so the reserve held). The climb loops: every Noble/Majestic
    carrier costs a Common/Noble surplus princess, which then has to be
    re-converted.
20. **`fix` chosen over `convert` while pure drones were banked. FIXED in
    core.** `buildPrincessJob` (ported order from legacy) tried `fix`
    (V x W, ~25% pure princess) before `convert` (V x pure D, ~50%)
    whenever both carrier roles existed. That ran 20 fix loads toward
    Noble/Majestic with 6-17 pure drones of the species on hand. Now
    convert comes first; fix stays the no-pure-drone bootstrap.
    Regression check in `s1_scheduler_core_test.lua`.
21. **False "storage full" (legacy deposit).** 12 times in `cycle 60`:
    `[store 2] size=125 occupied=57 firstEmpty=58` yet 2-11 bees "had
    nowhere to go". The run never halted, since legacy's wait ends on ANY
    signal (inventory events), so the bees just stayed in cargo. Cause
    not found yet (the refused bees weren't logged). `mc/run` now installs
    a non-blocking `onStorageFull` that logs each refused cargo slot (label,
    size, or `<slot empty>` if the entry was stale). Also fixed the pen
    config: `bee_keeper_sites.dat` storagePositions was `{Charger (0,0),
    chest (0,3)}`, now `{(0,3), (1,3)}` (second Apiarist's Chest added,
    Charger removed, see #1). Backup: `bee_keeper_sites.dat.bak-charger`.
    **Still refused with 2 chests** (next `cycle 60`, round 1): `s21:Common
    Drone x1, s12:Common Drone x1` (hybrid drones; s12 then served as the
    W:Noble parent of the next load). So it's not capacity. Suspect the
    Apiarist's Chest refusing specific stacks via `dropIntoSlot`. Next:
    reproduce by hand on the robot (`select` + `dropIntoSlot` into an empty
    slot) with one of these drones.

22. **"Storage full" ROOT-CAUSED and FIXED: the robot ran stale legacy
    v0.7.4.** Traced on hardware (`tools/world/deposit_trace.lua` wraps
    every `select`/`getStackInSlot`/`dropIntoSlot` legacy's real
    `offloadSurplus` makes): each refused bee got exactly ONE insert try,
    a *merge* into an existing look-alike stack (e.g. Common drones in
    slot 69), answered `false "inventory full/invalid slot"`, and was then
    given up on with 16 empty slots unread-from. v0.7.4's deposit asks
    `findStackingSlot` for ONE target (a matching stack, else the first
    empty) and never falls back. The merge fails because legacy's
    `stacksMatch` compares genomes only, while Minecraft stacks only items
    with identical NBT (Health/GEN/etc. can differ). The repo's v0.7.5
    `depositSelectedInto` already tries every match then every empty slot.
    It was just never deployed (its comment blames refused later-page
    slots; the trace shows the merge-target case). Ruled out: the chest and
    the bee. `tools/world/deposit_probe.lua` dropped the same refused drone
    into the first empty slot without error, and chest (1,3) holds
    identical-shape Common/Noble hybrids. **Fix:** deployed v0.7.5's
    `bee_keeper_manager.lua`, `bee_keeper_manager_config.lua` and
    `version.lua` to the robot (v0.7.4 backup in `home/bak-0.7.4/`).
    **Verified:** the same bee (s14, Common drone x3) re-traced: merge into
    slot 69 refused -> fell back to empty slot 113 -> deposited, no storage
    full.
23. **Second `cycle 60` (convert-before-fix, #20): pure Majestic princess
    banked about 15 rounds in** (27 loads). The remaining rounds report
    `traitmax_donors_banked:combine (7 uncoverable)` ->
    `climb_no_steps_pending`: the climb is done and the next phase (S2
    combine) is still a stub, so the robot idles. Next port: S2.
24. **Debug Card `getTileNBT` returns nothing for the full main chest
    (0,3)** (block present, id 1021), and the old `dumpstate` ran the
    768 KB Debug Card computer out of memory. `dumpstate` now streams
    items per block (robot first, then frees memory between blocks), but
    chest (0,3)'s contents still don't come through. Open.

25. **Why look-alike stacks don't merge (follow-up to #22).** Diffing
    unmerged neighbours in chest (1,3): Common/Common x7 vs x1 differ only
    in the second LIFESPAN allele; Noble/Common x1 vs x2 have their SPEED
    alleles in swapped ORDER. Minecraft stacks only byte-identical NBT
    (allele order included, plus Health/GEN/IsAnalyzed), but OC shows only
    active/inactive (by dominance), so a swapped heterozygous pair is
    invisible to `stacksMatch`. That can't be fixed from OC's view, and it
    doesn't matter for breeding (same expressed genome). Handle it as a
    maybe: try, remember the refusal, fall back.
26. **Storage slot cache (new): `mc/world/storage_cache.lua`, on by
    default in `mc/run` (`nocache` reverts to legacy calls).** One in-memory
    map of every chest slot, read once at Scan, kept current from the
    robot's own deposits/withdrawals, each confirmed by ONE read of the
    slot touched. The census and fetch index are derived from the map (no
    I/O) and pushed into legacy's `_bankCensus` fields. A mismatch on a
    confirming read means someone else changed the chest: that chest is
    re-read and the move retried once. Refused merges are remembered per
    slot+genome until the slot changes. **Verified in-game**
    (`tools/world/cache_probe.lua`): scan = 250 reads (2 x 125); a forced
    offload of 4 drone stacks = **5 reads total** (legacy: ~125 per stack),
    1 refused look-alike merge handled; afterwards the cache's census was
    IDENTICAL to legacy's independent full re-read (pure P/D, V, W per
    species). Off-hardware: `storage_cache_test.lua` (18 checks incl.
    hand-edited chests) + `robot_world_s1_cache_test.lua` (the parity
    test with the cache on).

27. **Traitmax has THREE stages, not two (design gap, now its own
    subgraph).** Legacy traitmax = acquire donors (climb) -> "combine"
    (runQualitySite: breed the donors' good alleles into ONE bee, species
    ignored) -> the spread loop (S2, which needs that perfect bee as its
    donor drone). The node diagram had no home for the middle stage (the
    `Bank` node was drawn as a one-shot step and jumped straight to
    Reach). New PB subgraph (`core/nodes/pb.lua`, `pb_core.lua`, robot side in
    `robot_world`): T7 -> Visit3 once every donor is banked; "perfect" =
    homozygous good on every COVERABLE trait (active traits minus
    `plan.uncoverable`: 2 of 9 in this pen); T11 flips to the spread loop at
    1 perfect princess + 8 perfect drones (any species).
28. **The reserve rule blocks a naive combine, so grow donors first.** The
    climb leaves each donor at exactly 1 pure princess (reserve) and
    Majestic at 6 pure drones (< reserve 8), so legacy-style quality
    breeding would have bred the donors' only pure princesses away (T7
    would then flip back to climbing). PB spends only SPENDABLE bees
    (hybrids, or pures above minP/minD), and first GROWS any donor without
    a drone surplus (pure x pure of its own species: the queen comes back
    pure). Off-hardware: `pb_core_test.lua`, `robot_world_pb_test.lua` (real
    legacy genetics, the `dbank` shape).
29. **PB verified in-game from the saved `dbank` state** (`penstate load
    dbank`, then `mc/run cycle 10`): every round loaded both apiaries,
    alternating "grow Majestic" (pure pair) with quality crosses of hybrid
    princesses x the best-scoring spendable drone; princesses reached purity
    0.5 (one coverable trait fixed) and "endgame" (both expressed good)
    within 6 rounds; the donors' pure princesses stayed banked. **First
    perfect princess in round 8**; by round 10 the perfect stock was 1P/7D
    (T11 flips at 1P/8D), with perfect x perfect crosses breeding true.
    18/20 loads; the 2 misses were honest waits ("no spendable princess":
    every hybrid princess was already breeding). Storage cache for the
    whole run: 281 chest reads (250 of them the initial scan), 25 deposits,
    6 withdrawals, 4 refused look-alike merges, 0 mismatches.

30. **Three starting states saved and verified** (`penstate`): `fresh`,
    `dbank` (imperfect bank, ready for the perfect-bee loop), `perfect`
    (perfect bee banked: the run's p1 counted 2 perfect princesses + 12
    perfect drones). After loading each, one round went to the expected
    phase: climb (Forest x Meadows), PB (grow Majestic + quality cross,
    identical to the earlier run from `dbank`), and the spread loop.
31. **`mc/run` crashed on reaching the spread loop and stranded Billy.** It
    never required `core.nodes.s2`, so T11 -> Reach -> `Sel2` hit "node
    'Sel2' is not registered", and the failure path printed the error without
    flying home. Rescued with the new `tools/world/gohome.lua` (cached Nav
    still knew the position: (4,1) facing 2). Fixed: mc/run loads S2, and on
    any failure flies home and restores facing. Also fixed: on a run's first
    descent T11 had no traitmax plan yet (T7 computes it), so a run started
    at `perfect` would have done one extra PB round. robot_world's
    perfectBeeBanked now plans the donor set itself when needed.

32. **S2 (spread loop) ported, off-hardware only so far.** robot_world now
    implements Reach/Sel2/q1-q5/Chk2/Cross2 (no more `mc_todo` for S2).
    Decisions that differ from the sim's fake world, each made for the
    real pen:
    - Spread targets = species already BANKED (>= 1 pure princess). The
      sim used every graph-reachable species, which on hardware is the
      whole Forestry tree, and S2 can't imprint onto a species it doesn't
      own.
    - Pools = cargo + storage via the slot cache (legacy only ever looked at
      cargo), and only SPENDABLE bees are bred (same reserve rule as PB).
    - Seeding: the climb leaves each species ONE pure princess (reserve)
      and few hybrid carriers, so often no spendable X-carrier princess
      exists. Then the best spendable princess (normally the perfect one)
      is crossed with the most-X drone, pure X surplus first, so the
      offspring carry X plus every good allele. Legacy would fall back to
      a non-X princess with the trait donor, which never builds the X line.
    - q1's stage counts ALL bees, so a reserve X-pure bee still shows X's
      progress; done = Combine.isDone over all bees.
    Tests: 7 S2 scenarios in `mc/world/robot_world_pb_test.lua` (real legacy
    genetics, the `perfect` shape). **Not yet run in-game** (the user has
    the controls); next: `penstate load perfect`, deploy, `mc/run cycle N`.

33. **First in-game S2 run (from `perfect`): the perfect bank got spent and
    the robot flipped back to the perfect-bee loop. FIXED (off-hardware).**
    Round 1 went T11 -> Reach -> Sel2 (6 banked targets, Cultivated first,
    ~140 spendable bees of ~150) and seeded Cultivated carriers at both
    sites. But both seed queens were the 2 perfect princesses, so the
    perfect stock fell below "banked" and from round 2 T11 sent the robot
    back into PB. Fix: in S2 the perfect bank is a reserve like any other
    (pb_core.spendable's isPerfect: perfect princesses only beyond minP,
    perfect drones only beyond minD). The good alleles reach X through
    the perfect DRONES (INTRODUCE), which is what S2 was designed for. PB
    itself doesn't protect them: it needs perfect x perfect crosses.
    Tests: pb_core_test (3) + robot_world_pb_test (2). Deploy, reload
    `perfect`, rerun next.

34. **Second S2 problem: the perfect-bee loop kept hiding the perfect
    princess from T11. FIXED (off-hardware).** Same `cycle 8`, rounds 2-7:
    PB's p1 counted 1 perfect princess + 14..33 perfect drones (above
    1/8), yet every T11 said "not banked". T11 runs BEFORE the site's
    harvest, and PB re-queened the one perfect princess every round
    (perfect x perfect), so at T11 time she was always in an apiary. Fix:
    once the perfect bank is met, PB treats it as a reserve too (its last
    perfect princess stays in storage/cargo; drones beyond 8 may still be
    used). In round 8, when she finally was visible, S2 found NO spendable
    princess at both sites (PB had already hit the same in rounds 6-7):
    Forestry never adds princesses (1 per queen), and the reserve rules
    lock some. Not diagnosed yet: PB and S2 now log `[pb-diag]` /
    `[s2-diag]` with every princess and why she is locked (species
    reserve, perfect-bank reserve, or spendable).

35. **First fully remote run (agentd, no GUI) verified fixes #33/#34; the
    "no spendable princess" mystery was a stale pool. FIXED.** `penstate
    load perfect` + `mc/run cycle 8` queued from the host: all 16 descents
    stayed in the spread loop (no flip back to PB), 12 imprint loads, and
    Cultivated reached stage 1/2 (a Cultivated-pure bee with fertility
    fixed). The 4 blocked descents each logged `[s2-diag]` with a
    SPENDABLE hybrid princess in cargo, the offspring just harvested at that
    site. Sel2 builds the pools before Visit2 harvests, so q2 chose from
    a pool that didn't have her yet. q1 now rebuilds the pools after the
    harvest. The princess economy itself is tight but working: 6 species
    reserves + the perfect reserve are locked, and 1-2 hybrid princesses
    circulate between the two apiaries (Forestry returns one princess per
    queen, never more).

36. **Cultivated PERFECTED in-game; then the princess supply ran dry (design
    question, open).** Remote `mc/run cycle 12`, continuing from #35: 24
    descents, all in the spread loop; 13 imprint loads; Cultivated went
    stage 1/2 -> "combine already done" (a Cultivated-pure bee homozygous
    good on both coverable traits). Sel2 moved on to Diligent, newly banked
    during the run. Then 10 descents blocked with `[s2-diag]` listing ONLY
    locked princesses: one pure princess each of Diligent, Noble,
    Cultivated, Meadows, Forest, Majestic, Common (all "species reserve
    (1 pure)"). Mechanism: Forestry returns exactly one princess per queen,
    so the princess total never grows. Every time a circulating hybrid
    princess comes back PURE of a species that had none (here: Diligent),
    she becomes that species' reserve and is locked for good. The
    circulating pool shrinks to zero, and the newest target (Diligent)
    can't be worked because its only princess is its reserve. Needs a
    policy decision on the reserve rule (asked the user).

37. **Banking policy from the user, implemented** (answers #36):
    1. climb: one pure princess per species banked (unchanged);
    2. the traitmax bee is GIGA banked: its princess + ~1 stack of perfect
       drones (`genebank.perfectBankDrones`, default 64; was 8);
    3. the spread loop perfects the species the CLIMB banked, i.e. base
       species + every species on the mutation paths to the donors (a
       stray Diligent waits); while perfecting X, X's own reserve
       princess may be bred (the perfected X replaces her as the bank),
       and X's reserve drones stay;
    4. a perfected species frees its non-perfect pure princesses; after
       the spread, free princesses climb further (rainbow, still a stub).
    Plus: perfect princesses queened in an apiary are counted for T11
    (`pendingPerfectQueens`, cleared on that site's harvest), so a queened
    perfect princess no longer hides the bank. Tests:
    `robot_world_pb_test.lua` (policy, climb-species filter with the real
    mutation graph, pending perfect queens).

38. **Policy run (`cycle 16`, remote) + first bank report.** Under the new
    policy the robot went back to giga-banking the perfect bee: perfect
    drones 18 -> 56 (target 64). Only ONE princess was free (a perfect
    "Red", Gendustry's species); all others are species reserves, so site1
    idled 17 of 32 descents ([pb-diag] lists each lock) while site2 cycled
    her through perfect x perfect crosses. Half throughput, no deadlock.
    The bank report (`bankreport`, via agentd) then showed: Common TRAITMAX
    PURE (1 perfect pure princess + 15 perfect pure drones), Cultivated /
    Diligent / Red perfected, Forest / Majestic / Meadows / Noble pure.
    **Stackability gap:** the 55 perfect drones are spread over many
    small stacks with different genomes (Red/Diligent, Red/Red,
    Diligent/Diligent, Common/Common...); the largest identical run is
    12. "Perfect" only covers the 2 coverable traits, so species and
    uncoverable alleles still vary. A one-stack giga bank needs the perfect
    line to converge on ONE genome, which PB doesn't select for yet.

39. **The giga bank is ONE identical stack (user decision on #38).** New
    LINE logic (pb_core lineTarget/lineScore/isLine/lineBanked): the
    target genome is the largest group of perfect drones homozygous on
    EVERY chromosome (species included), or else the most common allele
    per chromosome. Banked = 1 line princess + 64 line drones (a queened
    line princess counts). PB converges: a perfect princess is crossed with
    the perfect drone closest to the line, and among equally pure
    princesses it picks the one closest to the line. The bank reserve
    (PB once banked, and S2) protects the LINE only; other perfect drones
    may be spent. Homozygous everywhere means allele order can't differ,
    so the stacks really merge. First in-game report: the line target is
    Diligent (6 identical drones so far), 0 line princesses yet.

40. **End-of-round cargo shuffle (user saw the robot "rearranging" its
    inventory over an apiary). FIXED.** That was legacy `consolidateCargo`,
    run after the last site's load. The log said `merged:30` almost every
    round: its genes-only `stacksMatch` treats look-alike stacks with
    different hidden NBT as equal, and OC's `transferTo` into a slot holding a
    different item SWAPS the two stacks and still returns true. So it
    swapped the same pairs every round and counted each as a merge, with
    a nested loop of up to ~500 slot reads. robot_world now does its own
    consolidate: one cargo read, merges only identical visible genomes, and
    checks each transfer (a real merge empties the source or fills the
    target). On a swap it swaps back and marks that genome unmergeable for
    the run. Same root cause as #22/#25 (look-alike NBT).

41. **Robot RAM (2 MB) ran out mid-run; GIGA BANK reached; S2 target list
    bug. FIXED.** The bank report, and then whole runs, died with "not
    enough memory" (the failsafe flew Billy home each time). Fixes:
    stream the report; genes as one flat array per bee; derived data
    memoized per stack (weak keys); the record list reused until cargo or
    storage changes; and every cached stack trimmed to the fields the code
    reads (OC's genome tables carry a dozen fields per species). Now about
    830 KB free after the scan and ~470 KB steady per round. Same run:
    **line 1P / 65D, GIGA BANKED** (one identical Diligent line stack).
    But S2 reported `spread_complete (2 species perfected)` with 0 pure
    species left: breeding a target's reserve princess (policy #37.3) can
    return hybrid offspring, and Reach only listed species that still had a
    pure princess, so those species dropped out unnoticed. Reach now
    keeps EVERY climbed species as a target until it is perfected (re-seeded
    from its reserve drones / carriers), and logs species with no bee
    left.

42. **Bank princess rule corrected (user + GTNH wiki).** #37.3 let S2 breed
    the target's own bank princess. That is what lost the pure lines in
    #41. The wiki's Bee Breeding Guide (summarized in
    docs/gtnh_bee_genetics.md) says the bank is never spent or converted,
    and working princesses come from converted breeders. Now no species'
    bank princess is ever bred away. She is only REPLACED by a pure
    traitmaxxed princess of that species, after which the old pure
    princess is free (pb_core.spendable). Same run before the change:
    Forest perfected via S2, then out of memory around round 7 (free RAM fell to
    184 KB); S2's pools still need slimming.

43. **S2 memory fixed; Majestic perfected; bank rule holds** (remote
    `cycle 12`, all 12 rounds, Billy home normally). S2 now builds combine
    genomes only for the current target (Sel2 reads "perfected" from the
    cached records). Free RAM per round 134-431 KB, no crash. 19 imprint
    loads, 4 descents blocked on princess supply ([s2-diag] lists only
    bank princesses, so the bank rule of #42 holds). Majestic went stage
    1/2 -> perfected and S2 moved on to Meadows. The bank report failed
    once at the memory low, so it now skips itself (logged) below 250 KB
    free.

44. **The "perfect" bee is NOT traitmaxxed (user caught it).** "Perfect" only
    ever meant good on the COVERABLE active targets: fertility (>= 4) and
    lifespan (shortest). Production SPEED is not a target at all
    (`bee_trait_config` speed = "any"; the comment calling flowering 35
    "blinding production" is wrong: flowering is the pollination rate).
    The Diligent line runs at normal speed (1.0). Offline planner checks
    with speed >= 1.7 (fastest):
    - Forest + Meadows start: speed uncoverable (no reachable fast donor);
    - all 18 graph base species: still uncoverable.
    Causes, found in the data: `bee_templates.canonical` strips only
    AM_/BOT_/AE_/EB_/MB_/GT_/GENDUSTRY_, not TC_/TE_; and TC_AIR (Thaumcraft
    "Aer", speed fastest) collides with AM_AIR (Ars Magica "Air", speed
    fast 1.2): both fold to "AIR", so the planner sees "Air: 1.2" and never
    Aer's fastest. FTB and HORSE (the other fastest-speed templates) aren't
    in the mutation graph. Best reachable: Windy, speed faster (1.4).
    Needs a decision: the speed target, and fixing the template/graph name
    mapping (an explicit alias table) so donors aren't silently missed.

45. **Blinding exists: GregTech bees (missing from our templates).** The
    template data (legacy/bee_templates.dat) was parsed from the Forestry,
    Binnie and MagicBees source repos only, with none of GregTech's 184 bees.
    The in-game OC API gives only the tree (getBeeBreedingData /
    listAllSpecies / getBeeParents), not templates. From the GTNH
    gregtech jar (javap, `tools/gt_bee_speeds.py`): GT speed alleles
    speedBlinding = 2.0 (Magic Bees' magicbees.speedBlinding),
    speedAccelerated = 4.0 (unused by any bee), speedUnproductive = 0.0.
    Blinding bees: Enderium, Stardust, Trinium (Magic Bees' Blinding
    Lightning/Amped aren't registered in this pack). GT Fastest bees:
    Apatite, Fertilizer, Cryolite, Pyrotheum, Walrus, Machinist. Climb from
    the pen (legacy planBreedingTree), vs 4 steps to Majestic today:
    Machinist 9 steps (1 condition: a running GT machine below; no new
    hives), Neighsayer 8 (plains/mountain biomes), Apatite 11, Aer 12,
    Fertilizer 12, Stardust 13 (End dimension, Ender hive), Pyrotheum 13,
    Cryolite 16, Walrus 16, Enderium 35 (17 conditional steps, 5 hives),
    Trinium 47.

46. **Production speed is now a traitmax target, via Machinist
    (configurable).** `config.traitmax` (prioritizeProduction / speedTier /
    speedDonor), applied by `mc/traitmax_settings.lua`: GT speed templates
    merged (`bee_templates_gt.dat`, 81 new keys), speed target >= 1.7, and
    speed only from the preferred donor, so the planner banks Machinist
    (9 steps; on its own it picked Apatite). Machinist's mutation needs a
    running GT machine under the apiary: mc/run requires a typed `yes`
    once (saved in /home/mc_accepted.txt), then treats that condition as met.
    Tests: `mc/traitmax_settings_test.lua` (real graph + planner: Machinist
    pinned, condition accepted / deferred, planner's own pick, blinding
    uncoverable from the pen but covered with all hives, production off).
    In-game `bankreport` with the new settings: coverable traits are now
    fertility, SPEED, lifespan, and 0 perfect bees (the Diligent "giga
    bank" was never fast), so the next run climbs toward Machinist.

47. **Machinist-target run: a pure Machinist princess was already banked;
    then a third planner deadlock. FIXED (off-hardware).** After `mc/accept`
    (the user's typed `yes` never reached mc/run under agentd; mc/accept
    records it), `cycle 12` climbed toward the last unbanked donor,
    Cultivated (its pure princess had been lost to the old S2 rule, #41).
    4 loads (seeding Common carriers from the spare Machinist and Meadows
    princesses), then 20 descents `blocked: no actionable job`. `[s1-diag]`:
    Common / Forest / Meadows P=1 each (bank princesses), Cultivated P=0 with
    15 pure drones and 37 carrier drones, and ONE free hybrid princess
    carrying Meadows. Rungs 1-2 of replenishJob only seed from a spare
    PURE princess. New rung 3: cross any free hybrid princess with X's
    drones (pure surplus first) -> job `seedCarrier` (spec V:<carrier> x
    D:X / W:X); her offspring princess carries X, then convert makes it
    pure. Regression: s1_replenish_test scenario 7 (this exact state).

48. **Rung 3 fires; the real blocker is STORAGE FULL (discard never ported).**
    Next `cycle 12`: every descent chose `seedCarrier (Majestic carrier
    princess x pure Cultivated drone)`, but all 24 fetches failed with
    `cargo_full`: both Apiarist's Chests are full (250 slots), so the offload
    kept all 12 stacks it tried (`[storage full] ... had no room in any
    store`), and cargo (31/31: 7 comb stacks + bees) has no slot for the
    parents. Combs can't go into Apiarist's Chests at all. `discardSurplus`
    is still a stub (the robot never trashes anything), and hybrids have
    accumulated over every run since 11-28. Needs a discard policy (user
    decision). Also: free RAM dipped to 19 KB once (the bank report skipped
    itself).

49. **Comb trashing (config `trashCombs`, on for testing).** robot_world
    `trashCombs`: under cargo pressure (before the offload) and at the end
    of every round, every comb stack in cargo goes into the trash block at
    trashPos. Combs are identified by name/label, never anything with a bee
    genome; it refuses (and logs) if the block isn't an inventory, so items
    are never dropped into the world. The pen's trash at (-221, 78, -15) is
    an Extra Utilities Trash Can (Debug Card: TileEntityTrashCan). Bee
    discarding is still not ported; storage itself is still full.

50. **Discarding ported: drones that aren't part of a bank (user policy).**
    pb_core.droneTriage: pure drones = species bank, the perfect line =
    line bank, and (config `keepWorkingDrones`, default on) hybrids carrying
    a species the climb / spread works on (climb species, donors, the
    spread target) or perfect on the coverable traits = working; every
    other drone = junk. Princesses are never triaged. robot_world
    `discardSurplus` (the VISIT `disc` node, no longer a stub) trashes junk
    drones from cargo; `purgeStorage` pulls up to `purgeStacksPerRound` (24)
    junk stacks per round out of the chests (storage cache) and trashes
    them. Toggle: `discardJunkDrones`. Tests: robot_world_pb_test (cargo,
    chest purge, banks / line / working / princesses kept,
    keepWorkingDrones=false).

51. **First discard run purged NOTHING; the jam was full storage -> full
    cargo -> offspring stuck in the apiaries. Working set tightened.**
    The working set kept carriers of every climb species (to the 3 donors
    that is nearly every species in the pen), so 0 stacks were purged, the
    offload kept 13 stacks every round, and harvests returned 0. Debug Card
    dump: site1's output held the offspring the climb needs (a V:Cultivated
    princess Cultivated/Common plus a Common/Cultivated drone), with a lone
    drone in each apiary's drone slot. Now a hybrid is "working" only while
    it carries a climb species / donor that is NOT banked yet (no pure
    princess or < minD pure drones; today just Cultivated) or the spread
    target. Hybrids of banked species are junk.

52. **Princess-first loading mated queens with the LEFTOVER drone.** Forestry
    mates a princess with whatever is in the drone slot the moment she lands
    in the queen slot, so swapQueen-then-swapDrone bred her with the previous
    load's leftover drone; the drone we meant ended up as the "lone drone"
    every apiary kept. The new `[offspring]` log exposed it: "x Diligent"
    bred Machinist/Cultivated, and a pure x pure Cultivated grow gave
    Noble/Diligent hybrids (which also cost the first pure Cultivated
    princess). Both mc load paths now swap the DRONE first. (Legacy's
    executeJobAtApiary has the same order; legacy no longer loads on the mc
    path.)
53. **Record memo fixes.** The bee-record memo was keyed by
    `tostring(ctx.state.cargo)`, an address Lua reuses after GC; it is now a
    cargo generation that moves only when slot contents (genome signature +
    size) change, and the per-stack derived cache compares the trait list by
    value (a new pbTraits table per call recomputed every genotype and ran
    Billy out of RAM in round 1). Grow pairing (user rule): a banked pure
    traitmax princess only takes pure traitmax drones; a plain pure princess
    is preferred.

54. **Princesses "lost" to the apiary's overflow buffer; unanalyzed bees
    invisible.** An apiary has 7 output slots; offspring + combs beyond that
    wait in an internal buffer and drop into the output on a later tick. One
    harvest pass left the princess behind ("princess none"), and she was
    picked up unanalyzed on some later pass, where the planner (records skip
    unanalyzed bees) never saw her: S2 blocked on "no spendable princess"
    with two hybrid princesses in cargo. Now: harvest until a pass is empty
    (`harvestFully`), and analyze any unanalyzed cargo bee before each visit
    and before the round-end discard (`analyzePending`).

55. **Spread finished as far as the policy allows (overnight 11-29).** S2
    now (a) skips targets with no drones, (b) prefers a target that can be
    UPGRADED: the plain pure bank princess x the best pure drone of her own
    species (user rule: a pure can always be bred with a pure / pure
    traitmax; both parents pure, so she always comes back pure), started once
    the pure drones cover every good allele, and (c) counts a species done
    only with a pure TRAITMAX princess. Supporting fixes: quality fetch
    offloads on a full cargo; surplus pure drones beyond the bank are
    discarded once the giga bank exists (`pureDroneKeep`, default minD since 2026-11-30 -- was 2 x minD,
    perfect first, keyed by stack); a harvest makes room first; the S2 pool
    dedupes identical drones and the per-visit state is cleared after each
    descent (memory). Result: 7 species traitmax pure, 3 with a traitmax
    princess; Industrious and Enderium (bank princess, no drones) need a
    policy decision.

56. **1/16 bank policy (user decision, 11-29).** A bank is 1 pure princess
    + 16 pure drones (`minDrones = 16`, was 8), kept at all times so a
    species can be rebuilt. Spreading only touches species with a full pure
    bank; "done" is a 1/16 TRAITMAX bank, not a traitmax princess (Forest,
    Noble, Unweary and most of the earlier "TRAITMAX PURE" species had only
    a few traitmax drones and went back to work). Sel2 now classes every
    target (`pb_core.spreadClass`) and works build > rebank > upgrade >
    imprint > seed; a blocked one goes last. REBANK (a pure princess, no
    pure drone: Industrious, spawned in) never breeds the lone bank
    princess out: a spare princess x pure Diligent drone -> purify -> pure
    Diligent x pure Unweary drone until the 8% mutation, then fix the
    carriers. In-game the first rebank step took a drone from the 64-drone
    giga line: line drones are now spendable only above `perfectBankDrones`,
    and a parent with no spendable drone is REFILLED with its own bank cross
    (Diligent: line princess x line drone, so the stack stays identical).
    Enderium has no mutation recipe in the data and isn't a climb species,
    so it is not a spread target. `tools/world/spawnbee.lua` copies pure
    princesses into the pen chests for testing (user allowed spawning
    Meadows princesses).
    Verified in-game (8 cycles from `spread` + 3 spawned Meadows
    princesses): seed -> purify Diligent (line refilled 64 -> 66 between
    spends) -> Industrious mutation -> carrier fix -> first pure
    Industrious drone -> BUILD (bank princess x it). Memory ~490-500 KiB
    free per round.

57. **The pure bank is ONE identical stack (user, 12-01).** With the keep
    at minD (11-30) Timmy spent 18 of 43 jobs rebuilding banks: any spent
    drone dropped a species to 15, and 16 drones of mixed genomes are 16
    slots, not a bank. Now a bank is 1 pure princess + minD drones of ONE
    homozygous genome (`pb_core.bankTarget` / `bankCount`, `speciesBank`
    `bankD`), "just like the traitmax logic". The build converges on that
    genome (`droneScore` BT; `bankCross` princess tiebreak); spends never
    take a stack drone below minD of the stack (`spendable` `stackKeys`; the
    X traitmax breed spends off-stack drones first). The purge keeps the
    stack + the traitmax line, spares up to `pureDroneKeep` (now 20 = minD
    + 4) that fit, and KEEP-ASIDE the best carrier of each good allele the
    kept drones lack (user: "keep aside important alleles like shortest
    lifespan"). The s1 climb's "banked" check still counts pure drones.

## 2026-11-30 (world restart)

### TODO (required before mc/run ships): survive a world restart

**Seen:** the user restarted the world at about 07:38. Both robots froze.
Billy's and Bobby's `mc_run.log` and `agent_out.log` stopped at
07:38:24–26, mid-round, with no error or traceback. The Debug Card PC's
agentd still answered right away. The **legacy program never stopped on a
world restart** (user, 2026-11-30), so this is a regression, and an
important feature to restore.

**Not root-caused yet.** Candidates: a file handle held open across the
reload (`mc/run.lua`'s `logFile` tee), the run going through agentd's
file-polling loop rather than straight from the shell, or a component call
in flight at save time.

**Work needed** (none of it done):
1. **Find out why it hangs.** Reproduce on Bobby: start `mc/run`, then
   save-and-quit at a known step. Compare with legacy
   `bee_keeper_manager_run` started the same way, both from the shell and
   through agentd.
2. **Resume on boot.** Add an autorun (e.g. `/home/.shrc` or
   `/autorun.lua`) that starts agentd and the run.
3. **Self-home at start.** *Facing: DONE 2026-12-01.* `mc/world/orient.lua`
   probes the world facing at startup: it checks for the charger below, takes
   geolyzer scans (world axes) before and after one step off the charger and
   back, then turns to `config.homeFacing`. No charger, or an ambiguous probe,
   means mc/run refuses to start. This came from Watson: re-placed on his
   charger facing the wrong way, he flew out of his pen and emptied chests
   he took for apiaries. Still open: a robot that stopped mid-trip, OFF the
   charger, has to walk home first (fold in `tools/world/gohome.lua`).
4. **Supervisor.** Restart the run if it errors, or if its log stops
   growing (like the scratchpad `watch.sh` STALL check).
5. **Ship it.** Add `mc/` and `core/` to `legacy/installer.lua`, which
   still ships only `bee_keeper_manager_run`.

Restarting is already safe: mc/run keeps no breeding state between runs.
Every start rebuilds the census from the chests and apiaries.

**What happened on 2026-11-30:** after the user power-cycled both robots,
the first `mc/run` treated each robot's mid-trip spot as home. Both
scanned `storage_scanned:0_species`, and Billy reported
`trash_not_an_inventory`. Manual recovery (Debug Card + agentd):
1. Stop the runs with `mc_stop` and find the robots (`findbot`, or
   `botbox x0 x1 y0 y1 z0 z1`).
2. `robid x y z` shows the name and drive. Pen 1 also holds an empty
   spare "Billy the Bee" at (-214,78,-11).
3. `moverobot x y z 0 0 0` (dry run) prints `oc:yaw` (2=N 3=S 4=W 5=E).
4. On the robot, `walk <dx> <dz> <N|E|S|W>` walks it to the home cell
   and turns it west.
5. Then `mc/run cycle 200`.

Each robot's `/home/whoami.txt` names it.

*Status: open (TODO, deferred by the user 2026-11-30).*

### Environment / tooling

- OC robot NBT stores cargo under `oc:items` with **internal** slot numbers:
  tool + 3 container slots come first, so main-inventory slot = internal − 3.
- A second robot named "Billy the Bee" (no cargo) sits at (-208, 79, -2),
  outside the pen. It's not the working robot; don't confuse the two.
- The world's region files on disk are stale (last written 2026-07-28), so
  only the Debug Card gives live state.

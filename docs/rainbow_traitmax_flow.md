# Rainbow Trait-Max — Decision Flow (refactor target)

> Status: **design doc for the big refactor.** This is the user's mermaid sketch,
> filled out against the _current_ implementation (`bee_genebank_scheduler.nextJob`,
> `jobParentSpec`, `runPerfectSite`). Every named node here is meant to become one
> function. See "Node → function map" and "Gaps" below. The live, already-shipped
> flow lives in [decision_flow.md](decision_flow.md); this file supersedes it once the
> refactor lands. Last synced to code: v0.7.5.

## Reading model — a priority stack, not a free graph

The chart is executed as a **goal stack with numbered priorities**:

- Each node is a function. A **decision** node returns which child to descend into;
  an **action** node does one unit of work and returns a status.
- Numbered edges are **priority order**: child `1` is attempted before `2`, before
  `3`. The **first child whose guard passes wins** — the rest are not evaluated.
- A **childless (leaf) node is popped**, and control returns to its parent, which then
  tries its next-lower-priority child (or is itself popped). This is exactly how
  `nextJob` already behaves: base-species tier before intermediate tier, and within a
  step `princess-reserve(1) → drones(2) → princess-surplus(3)` (mc/ c4: tiers 1-2 of
  every step first, then the surplus tiers, so a parent never converts away its child's carrier); the first unmet tier
  emits the job, otherwise the step is "popped" and the next step up the tree is tried.
- The whole traversal is a **pure function** `decide(state) → action`. That's the
  validation hook you want: **sim and Minecraft both call the same `decide`** on the
  same census snapshot, get the same node path, and can assert the returned action is
  in the legal set for that state (`validateAction(state, action)` re-checks the guard
  that produced it). A run can log the node-name trace so a sim/MC divergence is a
  one-line diff.

## Cost model — movement and inventory ops are NOT free

The refactor must design around real costs, not treat every node as a free
in-memory decision. Verified against the OpenComputers docs and this repo's code:

- **No batch inventory read exists for this robot.** `getAllStacks(side)` — one call
  returning every stack in an inventory — is a real OC callback, but it's only
  exposed on the **`transposer`** component (a separate block). This robot uses the
  **`inventory_controller` upgrade** (`invCtrl()`, `bee_keeper_manager.lua:105`),
  whose docs (ocdoc.cil.li) list only per-slot calls: `getStackInSlot(side, slot)`,
  `getStackInInternalSlot(slot)`, `getSlotStackSize`, `getSlotMaxStackSize`. **There
  is no faster substitute** — scanning a chest is genuinely N calls, one per
  occupied-or-not slot (`bee_keeper_manager.lua:2149` `forEachStorageStack`, called
  by `M.scanStorageCensus`). "Batch fetch instead of per-slot" is not an available
  lever on this hardware; the lever that *is* available is **calling it less often**
  (caching, incrementalism, skip-if-unneeded — see below).
- **Movement costs real world-ticks** (`Nav.gotoXZ` walks block-by-block,
  `bee_keeper_nav.lua:169`), and **every inventory call against an external chest
  also requires the robot to already be standing at that chest** (no remote query).
  So "visit a storage/trash location" bundles both costs together: N slot-queries
  AND the walk to get there.
- **The current code already fights this on several fronts** — the refactor must
  preserve (and the diagram must show) these, not flatten them into "decide, then
  always travel":
  - **Census is CACHED, not re-queried per decision.** `scanStorageCensus` builds it
    once; every deposit/fetch updates it incrementally in-memory
    (`M.censusApplyStack`, no travel, no re-scan). A full re-scan only happens
    periodically as a self-heal (`config.censusRescanEvery`, default 12 cycles) or
    when a fetch against the cache actually fails. `chooseParentsMutate`'s `c0`
    census read is this cache, not a fresh chest walk.
  - **A storage trip is skipped entirely when possible.** Before fetching parents,
    the code checks `jobParentsResident` — if both parents are already sitting in
    cargo and cargo isn't pressured, breeding proceeds with **zero storage
    travel**. This resident-skip is a real decision the diagram must show, not an
    implementation detail hidden inside "fetch."
  - **Discard/cull never gets a dedicated trip.** `cullBankedHybrids` only runs
    piggybacked on a storage visit that's *already happening* for another reason
    (a real fetch, or genuine cargo pressure) — see `bee_keeper_manager.lua:1885`
    and the drone-discard gate at L791-813. This confirms (independently of the
    earlier fix) that discard must be pressure/trip-gated, never its own visit.
  - **Apiaries are visited in ONE proximity-ordered sweep per cycle**
    (`Nav.orderByProximity`, `bee_keeper_manager.lua:3301`), harvest+analyze+decide
    together per site, not "repeatedly hop to whichever apiary is chosen next."
    The `Climb`/`Sel2` "select next" nodes below pick *which job to run at the site
    already being visited this sweep*, not a fresh teleport decision each time.
  - **Restock-from-storage is ONE bounded trip per cycle**, triggered only if the
    sweep logged a real starvation signal (`blocked`, `no_candidate_drones...`,
    `waiting_on_parent_species`) — not a per-site reflex.
- **Implication for the refactor:** every new/moved function that touches inventory
  must ask "does this need to travel, or can the cached census answer it?" before
  adding a node that implies a chest visit. `visitApiary`'s node costs, from
  cheapest to most expensive: cached-census read (free) < cargo-only ops (free, no
  travel) < a storage/trash trip already underway for another reason (marginal —
  discard/cull ride along) < a **dedicated** storage trip (full N-slot query + walk,
  the expensive case to minimize).

## The chart (filled)

```mermaid
flowchart TB
  %% ---------------- INITIALIZE ----------------
  Start(["initializeInventory()"]) --> Scan["scanAllStorage() — build tables: key→(x,z,slot), species/trait→key, census P/D/V/W"]
  Scan --> Init["visitAllApiaries() — extract + refuel every apiary once"]
  Init --> Mode{"mainCycle() — dispatch on site.mode"}

  %% Reusable apiary visit (the diagram had this cluster duplicated 3×)
  %% NB: leaves just POP back to the caller — no explicit "return" node/edge needed.
  subgraph VISIT["visitApiary(onNewBees) — REUSED by every phase"]
    direction TB
    ex["extractInputOutputBees()"] -->|cargo full| ins["depositToStorage() — pure→bank, surplus/hybrids→working; updateTables()"]
    ex --> newb["scanNewBees()"]
    newb -->|no honey in apiary| honey["refuelFromHoneyBarrel()"]
    newb -->|"1: cargo full"| ins
    newb -->|"2: working storage under space pressure (free < minFreeSlotsBeforeDiscard)"| disc["discardSurplus() — cull banked-species hybrids + over-reserve stock, bank-gated (leaf → pops to caller)"]
    %% 3: ok, room to spare -> newb itself is the leaf, pops with no discard.
    %% Mirrors the existing dumpDiscards/cullBankedHybrids convention
    %% (bee_keeper_manager.lua:791-813, L1885): discarding costs genetic
    %% material for free when there's room, so it must be pressure-gated,
    %% not run unconditionally on every "ok" visit.
  end

  %% ---------------- MODE: RAINBOW ----------------
  Mode -->|Rainbow| R8["rainbowCollect() — bank ONE pure princess of every reachable species (no trait work). target = Rainbow.nextTarget; done when all reachable banked"]
  R8 --> Climb

  %% ---------------- MODE: SPECIES CROSSING ----------------
  Mode -->|Species Crossing| R9["speciesClimb() — mutate toward ONE chosen target species and bank it"]
  R9 --> Climb

  %% ---------------- MODE: RAINBOW TRAITMAXXING ----------------
  %% BANKING POLICY (user, 2026-11-28):
  %%  1. climb: one pure princess of every species is banked (the reserve)
  %%  2. traitmax: the perfect bee is "giga banked": ONE STACK of identical
  %%     drones (genebank.perfectBankDrones, default 64) + its princess. Drones
  %%     stack only with identical NBT, so the perfect line is driven HOMOZYGOUS
  %%     on every chromosome around one target genome (the largest homozygous
  %%     perfect group, else the most common allele per chromosome): once a
  %%     princess is perfect, PB crosses her with the drone closest to it.
  %%  3. spread: perfect the species the CLIMB banked (base + the mutation
  %%     paths to the donors). The bank (pure princess + pure drones) is NEVER
  %%     bred away (GTNH wiki Bee Breeding Guide, docs/gtnh_bee_genetics.md);
  %%     X is worked from carriers / seeded princesses
  %%  4. a pure TRAITMAXXED princess of X REPLACES X's bank princess; the old
  %%     pure princess is then free. Once every climbed species is perfected,
  %%     free princesses climb further: the BFS CLIMB (below, at Sel2)
  Mode -->|Rainbow TraitMaxxing| T11{"perfectBeeBanked()? (>= minP perfect princesses incl. queened ones + perfectBankDrones perfect drones, any species)"}
  T11 -->|No banked perfect bee| T7["shortestMutatePathToPerfectAlleles() — plan donor set + breeding steps"]
  T7 -->|donor still unbanked| Climb["selectNextParentSpecies() — pop the deepest unmet step"]
  T7 -->|every donor banked| Visit3

  %% ----- PERFECT-BEE LOOP (combine the donors' good alleles into ONE bee) -----
  %% Legacy runQualitySite (traitmax "combine" phase). Species is ignored: only
  %% the coverable quality traits (activeTraits minus plan.uncoverable) count.
  %% A perfect x perfect cross breeds true, so once one perfect princess + drone
  %% exist, the same pair selection keeps growing perfect drones until T11 flips.
  Visit3["current site in this cycle's sweep → visitApiary()"] --> PB
  subgraph PB["buildPerfectBee() = runQualitySite selection (species ignored, coverable traits → GG)"]
    direction TB
    p1["traitList = coverable traits; census of every bee in cargo + storage (storage cache, no I/O)"]
    p1 --> pD{"a donor whose pure bank lacks its DONATED alleles (no pure princess + pure drone GG on every trait it donates)?"}
    pD -->|yes| pbDonor["job = DONOR BREED: X traitmax breed over species + the donor's donated traits (spare princess CARRYING the donor species only, rescue with a pure donor drone)"]
    pbDonor -->|"no spendable princess / drone"| p2
    pD -->|no| p0{"a donor with a pure pair but NO drone surplus (pure drones <= minD)?"}
    p0 -->|yes| pbGrow["job = grow donor (pure × pure of its own species, GG-on-donated parents first: the princess comes back pure)"]
    pbGrow --> pbFetch["fetch the grow pair (bank pair allowed for grow)"]
    p0 -->|no| p2["princess = apiary's own if still unmated, else best SPENDABLE princess by #traits fixed GG"]
    p2 --> p3["drone = BB.selectBestDrone(princess, SPENDABLE drones in cargo + storage) — endgame scoring once phenotypically perfect"]
  end
  %% SPENDABLE = the genebank reserve rule: a pure princess only while her species
  %% keeps > minP pure princesses, a pure drone only while > minD. Hybrids always.
  %% The climb leaves each donor at exactly 1 pure princess, so the queens here are
  %% hybrids; the donors' alleles come in through their (surplus or hybrid) drones.
  %% 2026-11-30 DONOR ALLELES FIRST (user: "that should apply to anything that's
  %% being added to the traitmax ... any bee donating"; tools/donor_sim.lua,
  %% docs/donor_sim_results.md). T7 banks a donor by SPECIES (1 pure princess),
  %% but a mutation hybrid bred back to pure keeps the species and can drop a
  %% recessive donated allele (Machinist's Fastest under Industrious' dominant
  %% Slower): ~36% of species-banked Machinist donors held no Fastest. pD runs
  %% first: every donor (plan.perTrait: speed, Rocky's environment traits, any
  %% trait config adds) needs a pure princess AND a pure drone homozygous good on
  %% the traits it donates; until then pbDonor breeds it with the Rocky logic
  %% over species + those traits (sim: ~90-95% in ~17 rounds, no silent loss).
  %% Two apiaries (species | allele) add nothing. A donor's grow then pairs GG
  %% parents first (GG x GG only breeds GG). PARALLEL: each apiary takes the
  %% failing donor with the fewest OTHER apiaries on it (the donor breed claims
  %% its apiary for the donor species), at most config.donorApiaries (2) per
  %% donor; with every failing donor at the cap the apiary runs p0 / p2. The
  %% donor's own pure drones (species GG, donated allele missing) compete in the
  %% donor breed's drone pool above the rescue floor, as in the sim's winning
  %% rule (without them a one-copy princess got a junk drone and lost the species).
  %% Its princess must CARRY the donor species (else a non-donor princess GG on a
  %% donated trait tied a one-copy carrier: in-game Cultivated's breed took a
  %% Machinist/Industrious princess).
  %% FERTILITY-1 donors (Rocky; user: "the bank has no value if it can't multiply"):
  %% purge: a species whose bank stack holds minD keeps that ONE stack + keep-aside allele carriers, no spare pure drones (2026-12-01)
  %% spread UPGRADE (bank princess x pure X drone): the drone carrying the most good alleles the princess is not GG on comes first (2026-12-01)
  %% p3 CONVERGE (perfect princess x line drone) keeps at least genebank.lineFloorDrones (16) line drones in storage (2026-12-01)
  %% p3 may spend their pure drones down to the last (PBC.spendable freeSpecies), and pD
  %% skips them (never re-bred: pure x pure only replaces the drone it spends).
  PB --> Enq3["enqueueBreedingJob() — load princess + ONE drone"]
  Enq3 --> Chk3{"perfectBeeBanked()?"}
  %% Chk3 "not yet" is a leaf (same pop logic): next tick redescends T11 -> T7 -> Visit3.
  %% "yes" also needs no edge: next tick's T11 routes to Reach (spread loop).

  %% ----- CLIMB LOOP (mutation / genebank) -----
  %% NB: "visitNextApiary" does NOT mean teleport-to-a-new-apiary-per-decision.
  %% Apiaries are visited in ONE proximity-ordered sweep per cycle
  %% (Nav.orderByProximity, runCycle L3301); this picks which job to run at
  %% whichever site the sweep is already standing at.
  Climb --> Visit1["current site in this cycle's sweep → visitApiary(onNewBees = ChooseParentsMutate)"]
  Visit1 --> S1

  subgraph S1["chooseParentsMutate() = nextJob + jobParentSpec + fetch"]
    direction TB
    c0["census P/D/V/W per species (cargo+working; BANK excluded from spendable)<br/>+ busy = species other apiaries' loaded jobs are raising (APIARY CLAIMS)"]
    c0 --> c2{"target pure princess exists?"}
    c2 -->|yes| cDone["job = done"]
    c2 -->|no| c3{"base below princess reserve?"}
    c3 -->|"1: yes + carrier"| cConv["job = convert (V:base × pure drone → pure base princess)"]
    c3 -->|"1: yes + no carrier"| cBlock["job = blocked (need pristine base)<br/>-- unless LOOKAHEAD has a job (cLook)"]
    c3 -->|"2: base drones < target"| cGrow["job = grow base (pure×pure → drone surplus)"]
    c3 -->|"3: no"| c4{"deepest step X = A♀ × B♂ (X not busy): which tier unmet?"}
    c4 -->|"none open: every unmet species busy"| cLook{"LOOKAHEAD (spare capacity): next donor / climb-list target's tree<br/>(base grow, then deepest step) with NO species of the current target's tree?"}
    cLook -->|"yes"| cLookJob["job = that job (lowest tier; at the foundation apiary it is<br/>tried after every targeted job, so a targeted foundation mutation wins the next load)"]
    cLook -->|"no"| cIdle["job = blocked: idle, no parallel job (apiary stays empty)"]
    c4 -->|"1: princess<reserve"| bpj["buildPrincessJob(X,A,B)"]
    c4 -->|"2: drones<reserve+surplus"| bdj["buildDroneJob(X,A,B)<br/>last rung: free hybrid princess x X drone (seedCarrier)"]
    c4 -->|"3: princess<surplus owed (SECOND pass: only after every step's tiers 1-2 found no job)"| bpj
  %% 2026-11-30 (Bobby, 30 rounds stuck toward Machinist): in one pass the parent's
  %% surplus convert (Diligent) took the child's carrier princess (Diligent/Industrious)
  %% back to the parent before the child's fix could run. Surplus tiers go last now.
    bpj --> spec["jobParentSpec(job) → {princess spec, drone spec}"]
    bdj --> spec
    spec --> dir["DIRECTION: princess = allele1 (A), drone = allele2 (B). mutate may fall back to a CARRIER (V:A / W:B)"]
    dir --> rescheck{"both parents already resident in cargo AND cargo not pressured?"}
    rescheck -->|"1: yes"| fetchFree["use resident cargo directly — ZERO storage travel"]
    rescheck -->|"2: no"| fetchTrip["fetch from working store (bank ONLY if grow) — real trip: N-slot query + walk"]
  end

  %% NB: "not yet" (Chk1) and "still needs another allele" (Bank) are leaves that pop —
  %% no edge back to Climb needed; mainCycle is re-invoked next tick and Mode/T11
  %% naturally redescends into Climb while state still calls for it.
  S1 --> Enq1["enqueueBreedingJob() — swapQueen+swapDrone at apiary"]
  Enq1 --> Chk1{"targetSpeciesMetBankingReq()?"}
  Chk1 -->|target allele reached| Bank["buildPerfectBeeBank() — donor reached: its pure stock IS the bank (no move); leaf"]
  %% (was Bank --> Reach: combining the donors is now the PB loop above, entered
  %% from T7 once every donor is banked; Reach comes only after T11 says the
  %% perfect bee itself is banked)

  T11 -->|Yes, perfect bee banked| Reach["getAllReachableSpecies()"]

  %% ----- SPREAD LOOP (combine / imprint perfect traits onto every species) -----
  Reach --> Sel2["selectNextTargetSpecies() — pop next reachable species"]
  %% TODO (2026-11-30, user): not every target earns a full traitmax. A species
  %% with a low-grade product (docs/bee_tierlist.md Product column) gets either
  %% NO traitmax, or an EXPEDITED one: only the breeding traits (species,
  %% fertility, lifespan). See "TODO: product-gated traitmax" below.
  %% 2026-11-29 BFS CLIMB (user: "just kind of BFS through the available nodes
  %% until we have a better business logic based priority system"). Reach's
  %% targets = the climbed species + every other species with a pure bee
  %% (not a pure-princess-only species without a recipe: a spawned one). When
  %% Sel2 has nothing unblocked left (all done, breeding or blocked) it climbs
  %% ONE BFS layer out (pb_core.bfsFrontier): a species not yet had that a
  %% recipe makes from two had parents (pure princess + >= 2 pure drones);
  %% order = most carriers already bred (stable pick), no special conditions,
  %% best chance, name. Conditions go through gateSpecialConditions. The new
  %% species is bred like a REBANK (rb) and joins the targets once it has a
  %% pure bee, so it gets its own 1/16 traitmax bank. A species with pure
  %% drones and no princess (Red) is fixed straight onto its surplus drones.
  %% 2026-11-30 HARVEST-ONLY PICK: when every remaining target is breeding
  %% (wait) and the BFS climb has nothing (all deferred by special conditions),
  %% Sel2 still picks the waiting target, so Visit2 harvests its queen's young
  %% (Billy waited 16 rounds on Resilient with no visit at all).
  %% 2026-11-29 BANK CHEST (user: "a specific chest that is reserved for banked
  %% bees ... princess and their drones next to each other"; "a clean stack of
  %% 16"). config.bankStore = N (default 2) makes the Nth storage chest the bank.
  %% End of every round, after the purge, syncBankChest (pb_core.bankPlan) lays
  %% it out ONE ROW PER SPECIES: bank princess in column 1 (line > traitmax >
  %% fertile), X's LINE drones (one identical genome on every chromosome)
  %% merged into ONE stack beside her, plus X's best pure drones only while the
  %% line is short of 16. 2026-11-30: those other pure drones are GROUPED by
  %% identical stack signature (item + genome): a group shares ONE column and
  %% ALL its stacks merge there (64 per column), so identical drones are never
  %% left split. Groups rank perfect > good alleles > ALREADY BANKED > size, so
  %% a fresh offspring stack of the same worth never swaps a banked one out
  %% (Timmy's sort used its 16 moves every round and never finished). Rows stay put (column-1 princess); everything else in
  %% the chest is evicted to the working chests, max bankSyncMovesPerRound moves
  %% a round. Deposits never target the bank. CLEANUP: once X's line bank is
  %% done, its off-line pure drones and traitmax hybrids carrying only done
  %% species are junk (purged), unless they carry a species still being worked.
  %% 2026-11-30 SURPLUS PURE DRONES, BEFORE THE GIGA BANK TOO (Bobby: 100 pure
  %% Common + 52 Noble filled both chests with no perfect bee yet, 24 drones
  %% that don't stack jammed cargo, every fetch failed: a livelock). Each
  %% species keeps its BANK STACK + traitmax line, then its best other pure
  %% drones up to config.pureDroneKeep in all (default minD + 4 = 20 since
  %% 2026-12-01; minD on 11-30 made every spent drone re-trigger a build;
  %% 2 x minD before, when Timmy's working chest filled with ~100 single pure
  %% drones and every spread fetch failed on cargo_full; never below minD, so
  %% the reserve is untouched; line > perfect > most good alleles > biggest
  %% stack; past minD a spare stack must FIT under the keep); the rest are
  %% junk for discardSurplus / purge, except KEEP-ASIDE: the best carrier of
  %% each good allele (e.g. shortest lifespan) no kept drone has.
  %% Before the giga bank a pure drone carrying a RARE good allele is kept.
  %% 2026-12-01 THE PURE BANK IS ONE STACK (user: "a single stack of 16 with
  %% identical traits, just like the traitmax logic works"): X's bank = its
  %% BANK STACK (pb_core.bankTarget: homozygous groups of pure X drones ranked
  %% min(count, minD) > good alleles > count; else the majority genome).
  %% spreadClass builds while that stack < minD; the build drone is the one
  %% closest to the stack genome (the princess too, as a tiebreak), so the
  %% young stack with it. PBC.spendable(stackKeys) spends a stack drone only
  %% beyond minD of the stack; the X traitmax breed spends off-stack pure X
  %% drones first.
  %% 2026-11-30 FIXED CLIMB LIST (Watson; user: "targetting the A-S tier plains
  %% bees instead of a BFS"). config.climbList = "plains" loads
  %% mc/plains_targets.lua (tools/plains_targets.py): every species to breed for
  %% the S/A Plains targets, each with ONE recipe. The climb then takes only
  %% listed species, by the listed recipe (GT Lapis = Demonic x Imperial, never
  %% ExtraBees' Imperial x Resilient), in list order after progress; the rebank
  %% recipe for X is the listed one too.
  %% LIST SCOPE (tools/plains_targets.py, docs/bee_environment.md): Overworld-
  %% locked Plains site, late game (IV+ blocks, space) out. The six elementals
  %% (Air, Fire, Water, Earth, Order, Chaos) are dropped: their mutations need
  %% Hot / Hellish / Icy / Warm housing the site can't give. IMPORTS: Sinister,
  %% Fiendish, Demonic only mutate in a nether biome, so users breed them by hand
  %% in the Nether and bring them in (the sim's starting chest already holds
  %% them, plus apiary chests of Meadows princesses); the list treats them as had.
  %% FOUNDATIONS (world.foundation, when foundation/dislocate_config.lua is on
  %% the robot): a "Requires <block> as a foundation." recipe passes the gate
  %% ONLY at the foundation apiary (on the dislocator's cell) and only for a
  %% block in the array; its other conditions still go to the mc/accept list.
  %% At LOAD (enqueueQuality / s1 enqueue) of that apiary, a cross that is the
  %% listed recipe for the target swaps the block in first (Nav home ->
  %% dislocator.ensure -> home). The queen mutates when she dies, so the block
  %% only changes at a load. A failed swap blocks the load.
  Sel2 -->|"nothing unblocked left"| clist{"config.climbList?"}
  clist -->|no| bfs["BFS CLIMB: next frontier species X -> REBANK path (spare princess -> parent A -> A x B -> fix carriers)"]
  clist -->|"yes (plains)"| lst["LIST CLIMB: next LISTED species whose listed parents are had; foundation recipe only at the dislocator apiary"]
  bfs --> rb
  lst --> rb
  rb -.->|"A x B load at the foundation apiary"| fswap["dislocator.ensure(block)"]
  %% 2026-11-30 CRYSTAL CLUSTERS (user: they break when teleported unless set up
  %% right; docs/user_setup_guide.md). A cluster drops unless the block it hangs
  %% on is solid: never bottom-mounted (GT cable under the foundation cell), never
  %% on the dislocator. Each one hangs on a static support in its HOME cell and on
  %% the block beside the foundation cell. dislocator_core.plan: a crystal only
  %% ever sits in its home cell or the foundation; leaving the foundation it goes
  %% home first, coming in it is taken from its home cell. Watson's pen: both
  %% hang on their EAST side (TileCrystal orientation 4): home cells x = -184
  %% with stone at x = -183, and stone at (-184,77,5) beside the foundation
  %% (its west side is a GT cable). tools/world/foundations.lua mounts them.
  subgraph FND["ensureFoundation() = foundation/dislocator.lua ops.ensure"]
    direction TB
    fbroke{"stop flag set? (a past foundation check failed)"}
    fbroke -->|"1: yes"| fstop["load blocked: STOPPED until the user fixes the slot and runs dislocate clear"]
    fbroke -->|"2: already the foundation"| fok["load A x B"]
    fbroke -->|"3: no"| fcur["current foundation unknown (no state file)? look at it from the view cell"]
    fcur --> fplan["plan the swaps: current crystal -> its home cell first; wanted crystal from its home cell, else any array cell holding the block"]
    fplan --> fdo["each swap: fly to the cell, lever on+off, compare the cell before/after (no change = error)"]
    fdo --> fview{"viewFoundation(): from the view cell beside the foundation, is the slot the block swapped in? (leaves the view column by retracing its way in)"}
    fview -->|yes| fok
    fview -->|"no (a crystal broke in transit, slot empty)"| fset["write the stop flag; error: load blocked"]
  end
  fswap --> FND
  Sel2 --> Visit2["current site in this cycle's sweep → visitApiary(onNewBees = ChooseParentsImprint)"]
  Visit2 --> S2

  subgraph S2["chooseParentsImprint() = runPerfectSite selection (species FIXED, alleles → perfect)"]
    direction TB
    q1["workingTrait = leftmost not-yet-fixed trait (Combine.stage)"]
    q1 --> q2["princess = prefer an X-carrier (protect species line), else best-fit"]
    q1 --> q3{"any X-carrier already has the working good allele?"}
    q3 -->|"no → INTRODUCE"| q4["drone = the PERFECT donor (carries good allele)"]
    q3 -->|"yes → HOMOZYGIZE"| q5["drone = best X-carrier that has it (offspring recover X-pure + fix trait)"]
  end

  %% NB: same pop logic as the climb loop — "not yet" (Chk2) and the post-Cross2 state
  %% are leaves; the next tick's Mode/T11/Reach naturally redescends into Sel2, which
  %% holds its own round-robin cursor over reachable species.
  %% HARDWARE (mc/world/robot_world.lua, 2026-11-28): Reach = every species already
  %% BANKED (>= 1 pure princess; unowned species need the climb first). Pools are
  %% cargo + storage (storage cache). q2-q5 pick only SPENDABLE bees (genebank
  %% reserve rule, same as PB). If no spendable X-carrier princess exists, q2 takes
  %% the best spendable princess and q4/q5 SEED: cross her with the most-X drone
  %% (pure X surplus first), so the offspring carry X plus the good alleles.
  %% q1's stage counts ALL bees (a reserve X-pure bee still shows X's progress).
  %% 2026-11-29: Sel2 skips drone-less targets and prefers an UPGRADABLE one; a
  %% species is done only with a pure TRAITMAX princess. q1 first checks UPGRADE:
  %% the plain pure bank princess x the best pure X drone (perfect first), once
  %% the pure X drones cover every good allele -- pure x pure, so she returns pure
  %% (user rule: a pure can always be bred with a pure / pure traitmax drone).
  %% 2026-11-29 (user bank policy): a BANK is 1 pure princess + 16 pure
  %% drones (minDrones 16). Sel2 classes every target (pb_core.spreadClass)
  %% and works BUILD > REBANK > UPGRADE > IMPRINT > SEED; blocked ones last.
  %% DONE = a 1/16 TRAITMAX bank (traitmax princess + 16 traitmax drones).
  %% Spreading (upgrade / imprint) only touches species with a full pure bank.
  %% 2026-11-29 (in-game round 31): imprint SPENDS an X drone, so a species at
  %% exactly 16 pure drones with an allele missing is BUILD (grow 1 surplus),
  %% not imprint. A fertility-1 species (every free pure princess fert 1, e.g.
  %% Rocky: a grow nets 0 drones) takes the X TRAITMAX BREED instead: species is
  %% one more trait; best spendable princess (X-carrier first, then most traits
  %% fixed) x selectBestDrone (species x3; a princess without X only gets X
  %% drones = seed). X's pure drones may be spent down to 1 (the last only to
  %% seed). Once a FERTILE pure X princess exists the normal bank cross uses her. Drone picks get a -0.5 tiebreak per fertility-1 allele
  %% (drone only: tools/strategy_sim.lua); until the giga bank, hybrid drones
  %% carrying a RARE good allele (< 4 drone stacks have it) are kept, not junk.
  %% 2026-11-30 (user: "implement all 3", tools/traitmax_sim.lua, 10k runs per
  %% scenario, docs/traitmax_sim_results.md): the X TRAITMAX BREED is now the
  %% IMPRINT stage of EVERY species (not only fertility-1; the old one-trait-at-
  %% a-time q2-q5 path is no longer reached for imprint). (1) PRINCESS = the
  %% user's score (pb_core.princessScore): fertility GG +2 / no fertility-1
  %% allele +1 / a fertility-1 allele 0, species GG +2, other traits GG +1, +1
  %% per trait with ONE good copy (at risk); the species-first +100 is gone.
  %% (2) DRONE = selectBestDrone + LINE TIEBREAK (config.lineTiebreak 0.4 x the
  %% share of non-target alleles matching the princess: p99 ~90 -> ~25 rounds).
  %% (3) RESCUE: pure X drones are never in the normal pool; a princess with no
  %% X and no X-carrying drone left gets one (seed), down to the bank minus
  %% config.rescueFromBank (2) -- the bank cross then regrows it; fertility-1 X
  %% down to 1. Sim: Rocky 89% -> 99.94%, X -> 100%. The PB loop's princess /
  %% drone picks use (1) and (2) too.
  q1 -->|"fertility-1 X (build/upgrade/imprint), or ANY X at imprint"| xt["X TRAITMAX BREED: spare princess by the user's score x best drone over species+traits (+line tiebreak); no X carrier left -> RESCUE with a pure X drone"]
  xt --> Enq2
  %% 2026-12-01 config.traitmaxMethod = "wiki" (pen 5 test): xt is the GTNH wiki method
  %% instead (robot_world._wikiTraitmaxJob): finish > het x het > STARTER princess x the
  %% X-carrier drone missing the fewest > X-carrier princess x starter drone > recycle x
  %% starter drone; each starter used once, then repaired by classes 4 / 5. A starter is a
  %% giga LINE princess (the line genome). Sel2 lets several apiaries share a wiki target.
  %% Repairs (4 / 5) take LINE drones; none spendable -> grow the line (line x line).
  q1 -->|"build: bank STACK (one identical genome) < 16, pure drones < 16, or = 16 with an allele missing"| up["BANK CROSS: bank princess x best pure X drone (traitmax first, then closest to the bank stack genome; pure x pure)"]
  q1 -->|"upgrade: full pure bank, alleles covered"| up
  q1 -->|"rebank: pure princess, 0 pure drones"| rb["REBANK with a SPARE princess: X carriers -> fix; else make an A princess (spare x pure A drone, purify) -> A x pure B drone until mutation. Parent drones may dip (>= 1 kept); BUILD refills them"]
  up --> Enq2
  rb --> Enq2
  S2 --> Enq2["enqueueBreedingJob()"]
  Enq2 --> Chk2{"targetSpeciesBanked() — sufficient perfected target bees?"}
  Chk2 -->|yes| Cross2["crossbreedPerfectOntoTarget() → bank perfected species"]
```

## What was filled / renamed (vs the sketch)

| sketch node                                  | filled as                                                                              | source                                                                                                                              |
| -------------------------------------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `s1` "Claude fill this out"                  | `chooseParentsMutate()` — the whole `nextJob` tier tree + `jobParentSpec` + fetch      | [bee_genebank_scheduler.lua](../bee_genebank_scheduler.lua) L60-204, [bee_keeper_manager.lua](../bee_keeper_manager.lua) L1466-1554 |
| `s2` "Claude fill this out"                  | `chooseParentsImprint()` — species-fixed, work leftmost trait, INTRODUCE vs HOMOZYGIZE | `runPerfectSite` L580-640                                                                                                           |
| `n8` Rainbow (Untitled)                      | `rainbowCollect()` — bank one pure of every reachable species                          | `rainbowTarget` L1720                                                                                                               |
| `n9` Species Crossing (Untitled)             | `speciesClimb()` — climb to one chosen species                                         | mode `"species"/"mutation"`                                                                                                         |
| the 3 duplicated extract/scan/honey clusters | ONE reusable `visitApiary(onNewBees)`                                                  | dedup                                                                                                                               |

**`buildPrincessJob` / `buildDroneJob` internal priority ladders** (kept out of the
chart to avoid clutter — each becomes an ordered `if` chain, first match wins):

- `buildPrincessJob(X,A,B)`: `1 convert` (V + a pure drone, ~50% pure) → `2 fix` (own V+W,
  ~25%, only when no pure drone exists; order swapped from legacy 2026-11-28) →
  `3 seedPrincess` (W but no V, from A surplus) → `4 seedDrone` (V but no W, from B
  surplus) → `5 mutate` (no carriers, A♀×B♂ from surplus **or** carrier).
- `buildDroneJob(X,A,B)`: `1 grow` (pure pair) → `2 fix` → `3 growDrone` (W + a
  **surplus** princess) → `4 seedDrone` → `5 seedPrincess` → `6 mutate`.

## Gaps from the actual implementation — keep or change

1. **Dead-end action nodes (KEEP — they're leaves that pop).** Correction: in the
   stack model a childless action node is _supposed_ to have no outgoing edge — it
   finishes its unit of work and **pops back to its caller automatically**. So "Insert
   to Storage", "Get Honey", etc. are legitimate leaves, not bugs; no return edges to
   draw. This also removed: the explicit `return to caller` node inside `visitApiary`,
   and the `Chk1 -->|not yet| Climb`, `Chk2 -->|not yet| Sel2`, and `Cross2 --> Sel2`
   loop-back edges in the climb/spread loops — a "not yet" or a completed action is
   just a pop; the _next tick's_ `mainCycle` dispatch (`Mode`/`T11`/`Reach`) naturally
   redescends into whichever loop the current state still calls for, so drawing an
   explicit edge back to `Climb`/`Sel2` is redundant with the stack model, not a
   correction to it. Only requirement: every leaf has a defined caller on the stack
   (guaranteed, since a node is only entered by being descended into).

2. **Duplicated apiary-visit cluster ×3 (CHANGE — collapse to one function).** The
   sketch draws extract/scan/honey/insert three times (init, mutate loop, spread loop).
   That's the "large repetitive group" you flagged: make it `visitApiary(onNewBees)`
   taking the parent-chooser as a callback. Init passes a no-op; the mutate loop passes
   `chooseParentsMutate`; the spread loop passes `chooseParentsImprint`.

3. **`convert / grow / fix / seedDrone / seedPrincess / growDrone` are invisible in the
   sketch (KEEP, but surface).** They're all hidden inside "Choose Parent Bees". They
   are _not_ optional — they're how a bank is built without ever spending the reserve
   (the inviolable-bank rule, [genebank-reserve-inviolable]). The filled `S1` subgraph
   surfaces them as the `buildPrincessJob`/`buildDroneJob` ladders.

4. **DISCARDING is missing entirely (CHANGE — now placed as `visitApiary`'s leaf,
   PRESSURE-GATED).** "It should also be discarding" surplus/junk hybrids but doesn't.
   Now the terminal branch of `visitApiary`'s `newb` node: `discardSurplus()` — cull
   banked-species hybrids and over-reserve stock to trash, then pop. **Corrected
   trigger** (was wrongly "every non-full visit" in an earlier pass): discard only
   fires when working storage is genuinely under space pressure
   (`free < minFreeSlotsBeforeDiscard`), mirroring the *existing* gated convention
   already shipped elsewhere — `bee_keeper_manager.lua:791-813` (drone discard) and
   its `cullBankedHybrids` call at L1885, both piggybacked on a storage trip only
   when pressured. Discarding on every ordinary "room to spare" visit would destroy
   genetic material for free, which the standing code comment explicitly calls out
   as wasteful. Functions already exist (`dumpDiscards`, `partitionDiscards`,
   `cullBankedHybrids`) but aren't wired into the `visitApiary` loop. **This is the
   main behavioral gap the refactor must close.**

5. **Bank-chest routing is implicit (KEEP, note it).** "Insert to Storage" already
   routes pure→bank-chest-to-reserve, surplus+hybrids→working stores, and the climb's
   fetch skips bank slots (only `grow` reads them). Keep this inside `depositToStorage`;
   don't let a generic "insert" node hide it.

6. **Directionality now MATTERS (already reverted — KEEP).** `mutate` fixes
   princess = allele1 (species A), drone = allele2 (species B); the lookup is oriented,
   not symmetric ([gtnh-breeding-mechanics]). The chart's `dir` node pins this.

7. **Parallelism: APIARY CLAIMS (2026-11-30, user rule).** Apiaries run in parallel
   only for a parallel use case: restocking a *different* bank, or pushing a
   *separate* tree. Each site records the species its loaded climb job raises
   (`ctx.state.siteJobs`, released when that site's offspring is harvested); c0 hands
   the scheduler `state.busy` = the other sites' species, and `basePhaseJob` /
   `deepestUnmetStep` / `replenishJob` skip a busy species. A banked princess is only
   ever used to restock her own bank (`grow`), so one bank = one apiary; free
   princesses and drones are what different trees share. With nothing parallel left
   the apiary idles (`blocked: idle, no parallel job`) instead of fetching parents
   another apiary is already using. (Seen on Bobby: 5 apiaries all picked "grow
   Diligent", 4 idled on `job_parents_missing_in_cargo` -- 53 of 80 visits wasted.)
   The spread (Sel2) and the perfect-bee loop (PB) claim too: a spread job claims its
   species, a PB job the perfect line (`"@perfect"`, one tree). Sel2 skips a species
   another apiary holds (also for the BFS climb pick: the next frontier species
   instead); with every open target elsewhere it still visits to harvest, but q1 loads
   nothing (`ctx.state.spreadIdle`). PB idles while another apiary runs the line.
   **Spread reservation (2026-11-30, user: "the spread fully uses parallelism across
   all apiaries").** A spread load claims its target only once it LOADS, so a failed
   load (fetch, cargo, swap) left the target open and its princess in place: on
   Timmy all 5 apiaries picked the same Machinist princess (storage1 s39) and three
   a round chose Forest, while 6 other spendable princesses sat unused. Now a
   spread job's princess is reserved for the round as soon as it is picked
   (`ctx.state.princessTakenThisRound`, filtered out of `_spreadJob` /
   `combinePools`' records by `untaken`), and a target whose load failed joins
   `ctx.state.failedThisRound`, which `_busyElsewhere` counts as taken. Each apiary
   then works a different princess and target; both reset at each round start.
   **LOOKAHEAD (2026-11-30, user, Sherlock idling 3 of 5 apiaries with Marshy unbred:
   "if spare capacity, then breed up").** Before an S1 apiary idles (c4 found nothing,
   or c3 is blocked on the current target), `robot_world.lookaheadJob` tries the NEXT
   targets' trees -- the traitmax plan's other donors, then `config.climbListData`'s
   targets, in order -- through the same `basePhaseJob` / `deepestUnmetStep`. It is
   the lowest tier: the priority bees take priority, so any job naming a species of
   the current target's tree (a step's parent or result; the claims too) is refused,
   and a mutation whose special condition this apiary can't meet is skipped. At the
   foundation apiary it runs after every targeted job there, so a targeted foundation
   mutation wins the next load (a loaded lookahead queen is NOT evicted mid-life).
   The job carries `lookahead = <target>` and c4 logs `LOOKAHEAD <target>`;
   `ctx.state.s1` / `climbPlan` switch to that tree for the fetch and the load.

   *Earlier note (superseded):* **Parallelism punted.** Both `enqueueBreedingJob` nodes say "figure
   out parallelism later". Current reality is **serial, one pair at a time** per apiary
   (`swapQueen`/`swapDrone` imprint). Fine to keep single-apiary semantics in the first
   refactor pass; the callback shape leaves room to fan out later.

8. **`perfectBeeBanked()` gate needs a definition (CHANGE — make concrete).** T11 asks
   "sufficient pure drone + princess" of the perfect bee. Define "sufficient" = the same
   reserve rule (`minPrincesses`/`minDrones`) so the two phases share one predicate.

9. **Movement/query cost was invisible in the first pass (CHANGE — now made explicit).**
   The earlier fill implicitly treated `visitNextApiary` and `fetch` as free — every
   climb-loop iteration read like "teleport, decide, teleport" and `fetch` looked like
   one uniform step. Neither matches the real system (see "Cost model" above):
   `visitNextApiary` is really "the site this cycle's proximity-ordered sweep is
   already standing at" (`Nav.orderByProximity`, one sweep per cycle, not a
   per-decision hop), and `fetch` is now split into a `rescheck` guard —
   resident-in-cargo-and-unpressured skips storage entirely (free), otherwise a real
   trip (N-slot query + walk) is paid. Also confirms Gap #4's fix independently:
   `cullBankedHybrids` in the real code only ever piggybacks on a trip already
   happening, never its own dedicated visit. **No batch inventory read is available**
   on this robot to cheapen a real trip further — `getAllStacks` exists only on the
   `transposer` component, not `inventory_controller` (checked against ocdoc.cil.li);
   the only lever is calling storage less often (caching/incrementalism/skip-if-
   resident), which the diagram must keep showing as explicit decision nodes, not
   flatten away.

## Node → function map (the translation)

Target shape: **thin driver, named predicates + actions.** Sketch:

```lua
-- main brain reads like the diagram
local function mainCycle(state)
  if perfectBeeBanked(state) then return spreadPerfectOntoReachable(state) end
  return climbToPerfectBee(state)   -- rainbow / species / traitmax share this
end

-- decisions are predicates returning a typed action (never side effects)
function chooseParentsMutate(state)   -- == nextJob + jobParentSpec
  if targetReached(state)        then return act("done") end
  local base = baseBelowReserve(state)
  if base then return buildBaseBankJob(state, base) end
  for _, step in deepestFirst(state.steps) do
    local job = firstUnmetTier(state, step)   -- princess<reserve / drones / princess-surplus
    if job then return withParents(job) end   -- attaches jobParentSpec + fetch plan
  end
  return act("blocked")
end
```

Guidelines for the pass:

- **Every decision node → a boolean/selector predicate** with no I/O:
  `targetReached`, `baseBelowReserve`, `firstUnmetTier`, `perfectBeeBanked`,
  `anyCarrierHasGoodAllele`, `targetSpeciesBanked`.
- **Every action node → one function returning a status string** (already the house
  style — see `runPerfectSite`'s return strings): `depositToStorage`, `refuelHoney`,
  `enqueueBreedingJob`, `discardSurplus`, `buildPerfectBeeBank`.
- **Repetitive groups → one parent function that calls sub-functions:** `visitApiary`
  wraps `extract → deposit → scanNew → refuel → discard`; `buildBaseBankJob` wraps the
  convert/grow ladder.
- **Every function that could touch storage must expose a resident/cached-only path.**
  Mirror `chooseParentsMutate`'s `rescheck` guard: check the cached census /
  resident cargo first, and only fall through to an actual storage-touching helper
  (a real N-slot query + walk) when the cheap path can't satisfy the job. Do not
  write a "fetch" helper that always travels — the cost model above is the reason
  Gap #9 exists.
- **Guards as first-match ladders** mirror the numbered priorities 1-to-N exactly, so
  the code and the chart stay isomorphic — that's what lets both sim and MC assert
  "we traversed to a valid action."

## Suggestions (my adds)

- **`decide(state) → {node, action}` returns the node name it settled on.** Free
  validation + a sim/MC trace diff, and the driver just `execute(action)`.
- **`validateAction(state, action)`** re-runs only the guard that would have produced
  `action` — cheap invariant check both engines can run after every decision.
- **Fold `rainbow` / `species` / `traitmax`-Phase-A into one `climb` engine** — they
  already share `runGenebankSchedule`/`nextJob`; only the _target selector_ differs
  (`rainbowTarget` vs chosen species vs `traitmaxTarget`). One engine, three target
  providers.
- **Make `visitApiary`'s honey/deposit checks explicit and unconditionally EVALUATED**
  (not unconditionally *fired* — discard stays pressure-gated per Gap #4/#9) so a
  cargo-full mid-climb can never strand a bee (the v0.7.5 fix lives here).

## TODO: product-gated traitmax

*Status: open (user, 2026-11-30). Not implemented, and the chart above does not branch on it yet.*

Today every target in the spread loop gets the same full traitmax (its own 1/16 bank). That
is wasted time on bees whose product nobody wants. Pick the traitmax depth per species from
its **Product** grade in [bee_tierlist.md](bee_tierlist.md):

- **Full traitmax:** good products, and bees with a good parent grade (rule to be decided).
- **Expedited traitmax:** only the traits that make breeding work.
  - **Species:** pure, so the bank breeds true.
  - **Fertility:** so the bank can multiply.
  - **Lifespan:** so a cycle is quick.

  The production traits (speed, flowering, territory, effect, tolerances and so on) are
  skipped.
- **Skip:** a bee with a low product grade that is only a stepping stone. Bank it pure and
  don't traitmax it at all.

Open questions:

- [ ] Grade cutoffs. Which Product grade means skip, which means expedited? Should the
      Parent grade raise a bee into the expedited tier?
- [ ] Where the grade comes from at run time. Export a `species → depth` table from
      `tools/bee_tierlist.py` (like `mc/plains_targets.lua`) or set it per run in config.
- [ ] What "done" means for each depth. Done is the 1/16 traitmax today. An expedited bank
      would be done at 1/16 pure and homozygous on species, fertility and lifespan only.
- [ ] Does a bank traitmaxxed later still work as a parent? Parents pass all their traits on,
      so a skipped bee's poor alleles could reach its children. Check whether the combine
      overwrites them anyway.
- [ ] Update `docs/decision_flow.md` and the chart above when this is implemented.


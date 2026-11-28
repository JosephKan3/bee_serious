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

### Environment / tooling

- OC robot NBT stores cargo under `oc:items` with **internal** slot numbers:
  tool + 3 container slots come first, so main-inventory slot = internal − 3.
- A second robot named "Billy the Bee" (no cargo) sits at (-208, 79, -2),
  outside the pen. It's not the working robot; don't confuse the two.
- The world's region files on disk are stale (last written 2026-07-28), so
  only the Debug Card gives live state.

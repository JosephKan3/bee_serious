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
| `scanAllStorage(ctx)` | `Scan` | `scanAllStorage() — build tables: key→(x,z,slot), species/trait→key, census P/D/V/W` | Visits every storage position, per-slot (see cost model — this is the expensive N-slot-query-plus-walk case). Populates `ctx.state.storage.slotsByKey` (key → list of `{x,z,slot}`) and `ctx.state.storage.census` (species → counts). This pass only tracks occupied-slot counts and positions — the full P/D/V/W allele bucketing from the legacy `newCensus` is migrated later; the table shape is already correct so that migration only fills in richer values, not new keys. Returns a short status string. |
| `visitAllApiaries(ctx)` | `Init` | `visitAllApiaries() — extract + refuel every apiary once` | Visits every apiary position once: extracts any output sitting in it into `ctx.state.cargo`, tops up honey if the apiary reports it's empty. Populates `ctx.state.apiaries` (position → last-seen contents). Returns a short status string. |
| `currentSite(ctx)` | `Mode` (guard input, not a `run`) | n/a | Not a `run` call — `Mode`'s guards read `ctx.state.currentSite.mode` directly, set once by the world/harness before the engine starts (mirrors `runCycle`'s per-site loop picking one site to dispatch this pass). |
| `extractInputOutputBees(ctx)` | `ex` (VISIT subgraph) | `extractInputOutputBees()` | Ported from legacy `harvestSite` (`bee_keeper_manager.lua:2278`). Pulls `ctx.state.currentSite`'s product slots into `ctx.state.cargo` (first free slot each). One move to the site, one slot-query per product slot found. Returns a short status string. |
| `depositToStorage(ctx)` | `ins` (VISIT subgraph) | `depositToStorage()` | Ported from legacy `depositBeesAcrossStores` (`bee_keeper_manager.lua:2211`). Routes every cargo bee: **pure** bee whose species is still below `minPrincesses`/`minDrones` in `ctx.state.bank` tops up the bank first; everything else (surplus pure, every hybrid) goes to `ctx.state.working`. Empties the deposited cargo slots. Returns a short status string. |
| `scanNewBees(ctx)` | `newb` (VISIT subgraph) | `scanNewBees()` | Ported from legacy `analyzeWorkingSlots` (`bee_keeper_manager.lua:2925`). "Analyzes" (assigns species/purity/allele data to) any un-analyzed cargo bee, consuming one unit of `ctx.state.honeyCount` per bee (the robot's own analyze-fuel, not the apiary's). Returns a short status string. |
| `refuelFromHoneyBarrel(ctx)` | `honey` (VISIT subgraph) | `refuelFromHoneyBarrel()` | Ported from legacy `restockHoney` (`bee_keeper_manager.lua:2841`). Refills `ctx.state.honeyCount` from the honey barrel (one move + one slot scan). Returns a short status string. |
| `discardSurplus(ctx)` | `disc` (VISIT subgraph) | `discardSurplus()` | Ported from legacy `dumpDiscards`/`partitionDiscards`/`cullBankedHybrids` (`bee_keeper_manager.lua:2555-2660`). Only called when `newb`'s pressure guard passes (`free < minFreeSlotsBeforeDiscard`). Trashes cargo hybrids every one of whose species alleles already has a self-sustaining pure set in `ctx.state.bank` (`purePrincesses>=1 and pureDrones>=1`); everything else is preserved. Returns a short status string. |

## Backends

- `sim/world/fake_world.lua` — the first backend. Minimal, but genuinely
  per-slot/per-position like real hardware (no shortcuts the real robot
  doesn't have), so timing/step-count behavior observed here is honest, not
  just a placeholder that happens to return a string.
- A Minecraft/real-hardware backend is a later drop-in: same method names,
  same `ctx.state` shapes, backed by `component`/`sides` instead of Lua
  tables. No node file changes when that lands.

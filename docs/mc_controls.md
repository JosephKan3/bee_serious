# Minecraft controls & interactions (for Claude via computer use)

How Claude drives the GTNH 2.8.4 client to test the bee robot in-game.
Update this file whenever a new reliable interaction is discovered.

## Access

- Minecraft is the PrismLauncher Java process: request computer-use access to
  **`javaw.exe`** (shows as "Javaw"). The launchers ("Prism Launcher",
  "Minecraft Launcher") are separate grants and are not needed while the game
  is running.
- Window title: `GT: New Horizons 2.8.4`, on the primary monitor (CB342CK).
- Screenshot coordinate frame is reported per screenshot (was `1568x656`);
  always click in that frame, not the scaled image's pixels.

## Focus quirks (important)

- After any turn, Claude's own window has keyboard focus. **Click inside the
  Minecraft window first**, then send keys.
- Sending a key straight after a click inside one `computer_batch` failed once
  with "focus anomaly". Reliable pattern: one `left_click` call, then a separate
  `key`/`type` call. Once focus is in the game, batches of key holds + screenshots work.
- Clicking the game world while no GUI is open = left-click in game (breaks /
  hits blocks). Only click the world to refocus when a GUI is open, or when the
  crosshair is on something harmless.

## Verified controls

| Action | How | Status |
|---|---|---|
| Close a GUI / open pause menu | `key Escape` | works |
| Walk forward/back/left/right | `hold_key w/s/a/d` with a `duration` (0.3s is about 1 block) | works (`s` verified) |
| Look around | `mouse_move` relative to the screen centre; small turn per move | works, low sensitivity: use large offsets or repeat moves |
| Type into robot terminal | Open robot GUI, click on its screen, then `type` + `key Return` | works |
| Read robot terminal | `zoom` on the terminal region of the screenshot | works |

## Focus & aiming (learned the hard way)

- If Windows leaves the desktop in front, clicks are refused. Fix: (needs the
  click-only "File Explorer" grant) left-click Minecraft's **title bar** at
  (800,6). Keys then work.
- **Mouse-look via `mouse_move` is unreliable**: it registered twice and was
  ignored the rest of the time, even after clicking into the game. Don't aim with the mouse.
- **Aim with `/tp` instead.** 1.7.10's `/tp` takes position only (yaw/pitch
  arguments are silently ignored) but **keeps your current facing**. With pitch
  set to 90 (straight down) once, `/tp <x> <y> <z>` onto a block's top makes the
  crosshair target that block -> right-click opens it.
- Chat: `slash` key opens chat in command mode. Short text types as keystrokes.
  Long text goes via the clipboard; Ctrl+V paste works in MC chat (but not in OC terminals).
  Wait ~0.8s after typing before Return.
- `f3` (lowercase) toggles the debug screen: XYZ, block, facing (yaw / pitch).
  Read it with `zoom` on region (0,110)-(420,200).
- Before any right-click into the world, select an empty hotbar slot (slot 9)
  so nothing gets placed. The bottom-right info box names the block under the crosshair.

## Getting pitch 90 (straight down)

One `computer_batch`: left_click title bar (800,6) -> right_click (784,328)
with empty hotbar slot 9 selected -> `mouse_move` to (784,650) twice. F3 then
reads `(yaw / 90.0)`. Don't move the mouse afterwards: `/tp` keeps facing.

## Pen map (world coords, verified by tp + info box, pitch 90)

The pen is a pit under a Warded Glass roof: from y>=80 the crosshair only hits
glass. **Teleport to y 78.5** to target the blocks. Note `-219.5` floors to
block `-220`. Facing west: screen up = -X (west), screen right = -Z (north).

| Block (X, Z) | tp to | What | Robot rel (x,z) |
|---|---|---|---|
| -218, -11 | -217.5 78.5 -10.5 | OC Charger (robot home) | (0,0) |
| -220, -11 | -219.5 78.5 -10.5 | Oak Drawer, Honeydew (honey store) | (0,2) |
| -221, -11 | -220.5 78.5 -10.5 | Apiarist's Chest (storage) | (0,3) |
| -221, -12 | -220.5 78.5 -11.5 | Apiarist's Chest | (1,3) |
| -220, -13 | -219.5 78.5 -12.5 | Apiary site1 ("Error: No queen") | (2,2) |
| -219, -15 | -218.5 78.5 -14.5 | Apiary site2 (robot was hovering on it) | (4,1) |
| -221, -15 | | Trash Can (Extra Utilities TileEntityTrashCan, confirmed by Debug Card) | (4,3) |
| -219, -11 | | OC Cable | |
| -219, -13 | | GregTech cable | |

Walls: X = -222 and Z = -16 (Ceramic Block). Conversion:
**world X = -218 - rel.z, world Z = -11 - rel.x**.

Observations: `bee_keeper_sites.dat` lists storage at (0,0), which is the
**Charger**, and does not list the second chest at (1,3). Worth checking:
the scan may have classified the charger as bee storage.

The robot often hovers over a block (it hovered over chest (0,3) for 10+ s).
Right-clicking then opens the **robot** instead; wait or pick another block.

## Apiarist's Chest GUI

- Left panel: world breeding stats (Species 17/472, Queens/Princesses/Drones counts).
- Right: 5x5 slot grid, "Page 1/5" with left/right arrows: 125 slots total.
- Two tabs on the right edge (purple lightbulb, chest/pencil); not explored yet.
- Chest (-221,-12): page 1 empty.

## Clicking GUI buttons (SOLVED)

A bare `left_click` on a GUI button often does nothing: Minecraft hasn't seen
the cursor arrive. **Hover first, then click:**
`mouse_move` near the target -> `mouse_move` onto it -> wait 0.4-0.5s ->
`left_click`. The button highlights (or a tooltip shows) once the hover
registers, which confirms it. This paged the apiarist chest 1->5 reliably.
Hover tooltips (NEI items, tabs) are a good cursor-position check.

Apiarist's Chest buttons (with GUI open, 1568x656 frame):
next page (902,203), previous page (~790,203), Access tab (931,210)
(don't click: changes who can use the chest), lower tab (931,246) unexplored.
Chest (-221,-12): all 5 pages empty.

## Don't block the robot

The robot flies at about y78 inside the pen. **Standing in the pen at y78.5
blocks it** (`nav_failed:stuck_moving_forward` in the log). Teleport in, open
the block, and teleport straight back out to (-213.1 80.2 -10.2). Better still,
do pen inspection while the robot is powered off.

## Known positions

- Standing spot outside the pen: (-213.1, 80.2, -10.2), facing west (yaw 89.5).
- Robot was reported at block (-218, 79, -11) (chat warning).
- Robot-relative layout (`bee_keeper_sites.dat`, origin = robot home):
  storage (0,0) and (0,3), honey drawer (0,2), apiary site1 (2,2),
  apiary site2 (4,1), trash (4,3), charger (0,0). Area 5x4.
- An OC **Charger** sits in the pen (opened it by accident: one slot + inventory).

## To verify / fill in (expected vanilla defaults)

| Action | Expected key |
|---|---|
| Jump / fly up (creative) | `space` (double-tap to toggle flight) |
| Sneak / fly down | `shift` |
| Open inventory | `e` |
| Chat / command | `t` or `/` |
| Use / open block (robot, apiary, chest) | right-click with crosshair on the block |
| Hotbar select | `1`-`9` |
| NEI item search | the search box at bottom centre of the inventory screen |

## Robot workflow

1. Aim the crosshair at the robot "Billy the Bee" (inside the red-bordered pen)
   and right-click to open its GUI. Confirm the aim first: the info box in the
   bottom-right shows "Billy the Bee / Component name: robot" when it's on target.
   If the game isn't focused, the first right-click only focuses it; right-click again.
   The crosshair is the screen centre (784,328 in the 1568x656 frame).
   - The GUI shows: terminal (top), power button (green = on) with energy bar,
     robot inventory grid, and NEI on the right.
   - A blank terminal while powered on can mean the program is running in `ui`
     mode; check `bee_keeper.log` on disk for a fresh `===== run started =====`.
2. **Power button** = the small green square at the left of the energy bar,
   (627,369) in the 1568x656 frame. Hover tooltip says "Turn on"/"Turn off".
   Pressing it while on turns the robot OFF (kills any running program; energy
   bar disappears). Press again to boot: OpenOS banner + `/home #` after ~5s.
   Off-then-on is the clean way to stop/restart the program.
   - Clicks in an unfocused window are swallowed as a focus click. Always
     re-check the tooltip/screen after each press instead of assuming it toggled.
3. Click on the black terminal area to focus it, then type.
   - **The terminal redraws about 1s late.** Wait ~1-1.5s before zooming to
     verify typed text, or you'll think a keystroke was lost.
   - Short text (`ls`, ` ui`) is sent as real keystrokes and works.
   - Longer text is sent via the clipboard (tool reports "Typed (via clipboard)").
     OC ignores Ctrl+V, so nothing appears. **Middle-click the terminal to
     paste the clipboard** (OC's paste). Then verify the line and press Return.
4. Start the breeding program: `bee_keeper_manager_run ui`.
   It asks "Found existing site config ... Press Enter to keep it, or type
   'rescan'" -> press Return to keep. The dashboard then shows an ASCII area
   map (`@` = robot, `T` = apiary, `X` = trash...), apiary sites + modes,
   Cargo, Storage, and the latest log line at the bottom.
5. Press Escape to close the GUI; the program keeps running and Billy flies
   around the pen (visible from the default standing spot just outside the
   red border). Other commands: `updater`, `ls`, `reboot`. Ctrl+C in OpenOS
   interrupts a running program (`key ctrl+c`, untested).
6. Read results either by zooming on the terminal, or directly from disk via
   `bee_keeper.log` (see the `oc-files` skill), which is faster and complete.

## Apiary GUI

Left: queen/princess slot (top hex) + drone slot (bottom hex) with a progress
bar. Middle: 3 square frame slots. Right: 7 hex output slots.
Tabs: left red = error ("No queen"); right blue = climate ("T: Normal / H: Normal"),
lightbulb = hints, bottom = Access (don't click).

## Robot GUI

Terminal (live dashboard: STEP, map with `C` charger / `@` robot / `T` apiary /
`X` trash, apiary list, cargo list, `Pos` + `Charge`), power button + energy
bar, player inventory (left), robot inventory 4-wide with scrollbar (right),
bottom-right tool/container/upgrade slots. Hovering a bee shows species/role;
"Hold shift for details" shows the genome.

## Pitch gotcha

Clicking the title bar while the game has the mouse **moves the camera**
(the cursor jump reads as a look). Only click the title bar when focus is lost,
then re-run the pitch-90 recipe (right-click centre + mouse_move down to y 650).
Y 80.26 works for targeting blocks without blocking the robot.

## World data on disk (exact block contents, no GUI needed)

`tools/world/list_te.py` reads `region/r.-1.-1.mca` with the standard library
only: it lists tile entities in a box, and `--dump X Y Z` prints one block's full NBT.
- GTNH uses `Blocks16`/`Data16` (2 bytes per block, **big-endian**); the
  numeric-ID -> name map is `level.dat` -> `FML.ItemData` (`\x01` = block).
- **Caveat:** the pen's chunk on disk was last written 2026-07-28, so it does
  NOT show live state. `/save-all` doesn't exist in singleplayer. Disk data is
  only trustworthy for blocks nobody touches (the fresh copies).

Bee tile entities (all y 78):

| Pos | Block | Role |
|---|---|---|
| -221 -11 / -221 -12 | Apiarist's Chest | pen storage |
| -220 -13 / -219 -15 | Apiary | site1 / site2 |
| -221 -15 | Trash Can | trash |
| -216 -8 | Apiarist's Chest | FRESH copy: 5 Meadows + 5 Forest princesses, 64 Forest + 64 Meadows drones |
| -216 -9 | Apiarist's Chest | FRESH copy (empty) |
| -215 -10 / -214 -12 | Apiary | FRESH copies (empty) |
| -217 -4 | Apiarist's Chest | reset chest: 63 Common drones |

Fresh copy -> pen = offset (-5, 0, -3).

## Breeding-sim reset procedure (WORKS, ran 2026-11-28)

Command blocks are disabled in this pack: they won't place, and command-block
minecart edits don't save. Chat is capped at 100 chars. So the reset runs on
an **OpenComputers computer with a Debug Card**: the Tier 3 screen at about
(-223, 79, -2), filesystem `54bf8083-.../home/manhat`.

   **Reliable way to open it at pitch 90:** `tp -225.5 80.3 -1.5` (eye
   between the screen top at y81 and the glass roof at y82), then right-click
   (twice if the first only takes focus). From y>=81 you hit the roof glass;
   right-clicking the keyboard does nothing.
1. Run `penreset` (dry run: prints
   what it would change), then `penreset go`. Don't name it `reset`: OpenOS has
   a built-in `reset` command.
   It (a) `setBlocks` air over y79 in the pen (X -221..-218, Z -15..-10),
   which deletes the robot, (b) for each pen chest/apiary empties it with `removeItem`
   and then `setTileNBT`s the **live** NBT of its fresh copy (x/y/z rewritten),
   placing a fresh block first if the target is missing, and (c) tops up the
   oak honeydew drawer (-220, 78, -11) with `insertItem`.
2. **Place the robot without sneaking (WORKS, flight kept, 2026-11-28):**
   `tp -218.5 80.26 -10.5` (info box must say **Cable**, the OC cable at
   -219 78 -11), select slot 1 ("Billy the Bee"), plain right-click. The robot
   lands at (-219, 79, -11), facing west like the player. Open it, power it on, run
   `back` (= `back.lua` in the robot's home; OpenOS `lua` has no `-e`). It
   prints `true` and the robot is now on the Charger cell. Source copy:
   `tools/world/back.lua`. The user's Space-then-Shift trick can't be done
   with the tool (a click may only hold modifier keys).
   Old way (loses flight, avoid): sneak-place onto the Charger itself:
   `tp -217.5 80.26 -10.5` (crosshair on the Charger), then **Shift + Space +
   right-click** to place it on top of the Charger (a plain right-click opens
   the Charger GUI).
3. Power the robot on and start `bee_keeper_manager_run ui`.

Source copy of the script: `tools/world/penreset.lua` (keep it in sync).
`tools/world/gen_reset.py` (disk-based `/setblock` generator) is superseded
because the region file on disk is stale.

## Starting states (skip the slow climb)

`tools/world/penstate.lua` on the Debug Card computer (`/home/manhat`):

- `penstate list` shows the saved states (name -> vault layer).
- `penstate save <name>` copies both chests and both apiaries into a hidden
  vault layer under the pen (y = 60 - index, same x/z as each block).
- `penstate savefresh <name>` saves the fresh reset copies (penreset's
  sources) instead of the pen.
- `penstate load <name>` copies them back, empties Billy's cargo (main slots
  2-32; the honey slot and his tool/upgrades are kept) and tops up the
  drawer. Billy must be idle on the Charger facing west (where every
  `mc/run` ends); he is not deleted or re-placed.
- Add `dry` to print what would happen.
- Saved starters (each verified with `mc/run cycle 1` right after a load):

  | name | vault y | what | first descent goes to |
  |---|---|---|---|
  | `fresh` | 58 | the reset: 5+5 Forest/Meadows princesses, 64+64 drones | the climb: mutate Forest x Meadows toward Common |
  | `dbank` | 59 | imperfect bank: every traitmax donor banked (Majestic, Cultivated) | the perfect-bee loop: grow Majestic, quality crosses |
  | `perfect` | 57 | perfect bee banked (>= 1 perfect princess + 8 perfect drones; site2 has a perfect queen breeding) | the spread loop: T11 -> Reach -> Sel2 (S2 stubs for now) |
  | `giga` | 56 | Machinist-speed traitmax: the giga bank (one identical stack of 64 Diligent line drones, fertility 4 / speed 1.7 / lifespan 10, plus its princess); Common, Cultivated, Forest perfected; one bank princess per species, apiaries empty. Saved 2026-11-29; two hybrid princesses (Forest/Cultivated, Imperial/Forest) were in Billy's cargo and are NOT in the state | the spread loop (S2) and its princess shortage |
  | `spread` | 55 | the spread done as far as policy allows: 7 species TRAITMAX PURE (Common, Cultivated, Diligent, Imperial, Machinist, Majestic, Meadows), 3 with a traitmax princess (Forest, Noble, Unweary), giga bank intact; Industrious / Enderium have no drones. Saved 2026-11-29 after offloading Billy | the post-spread climb (not built) and the drone-less species decision |

- Before `save`, run `cache_probe all` on the robot: it offloads EVERY cargo
  bee (princesses too) into the chests, since a state doesn't hold cargo.

The Debug Card computer case now has 2x Memory (Tier 3.5) = 2 MB (was
2x Tier 2 = 768 KB, which ran out of memory reading a full Apiarist's
Chest; the old sticks are in the player's inventory).

Typing into OC terminals: text over ~15 characters goes through the
clipboard, which OC ignores (and clipboard writes need a separate grant).
Type long commands in chunks of <= 14 characters, and wait ~1 s before
checking, because the terminal display lags behind the keystrokes.

## Commands without the GUI (agentd)

An OC hard drive is a folder on the host disk, so `tools/world/agentd.lua`
watches a command file there. Start it once per machine from its terminal:
`agentd` on Billy (in `/home`) and on the Debug Card computer (in
`/home/manhat`). Then, from the host:

    python -I tools/world/agent.py debug "penstate load perfect"
    python -I tools/world/agent.py robot "mc/run cycle 8"
    python -I tools/world/agent.py robot --tail

agent.py queues the command, waits for agentd's done marker and prints the
output; `--no-wait` just queues. agentd logs every command and its output to
`agent_out.log`; `agentd stop` (as a command) or Ctrl+C ends it. While agentd
runs, the terminal is busy: stop it to type commands by hand.

## Traitmax settings (production speed)

`config.traitmax` in `bee_keeper_manager_config.lua` (applied by
`mc/traitmax_settings.lua`):

- `prioritizeProduction = true`: production speed is a traitmax target.
- `speedTier = "fastest"` (>= 1.7) or `"blinding"` (>= 2.0, GregTech only:
  Enderium / Stardust / Trinium, which need hive species the pen doesn't have).
- `speedDonor = "Machinist"`: only this species may supply speed (nil/false
  lets the planner choose; it picks Apatite on its own).

GregTech bees are missing from `bee_templates.dat`; `bee_templates_gt.dat`
(regenerate: `python -I tools/gt_bee_speeds.py --emit legacy/bee_templates_gt.dat`)
adds their speeds. Deploy it and `bee_allele_values.lua` (blinding = 2.0).

**One-time acceptance:** with Machinist as the donor, `mc/run cycle` stops at
startup and asks you to type `yes` in Billy's terminal, confirming a
RUNNING GregTech machine sits under EVERY apiary (Machinist's mutation
needs one). It's saved in `/home/mc_accepted.txt` (delete it to be asked again).
Accepted conditions count as met; every other special condition is still
deferred and logged.

## Discarding (config)

- `trashCombs = true`: comb stacks go into the Trash Can (Apiarist's Chests
  only take bees).
- `discardJunkDrones = true`: drones that aren't part of a bank go into the
  trash: from cargo each round, and up to `purgeStacksPerRound` (24) stacks
  per round out of the chests.
- `keepWorkingDrones = true`: also keep hybrids carrying a species the climb
  or spread is working on, plus perfect drones (the loops breed from
  them). `false`: only pure drones and the perfect line survive.
- Never discarded: princesses, pure drones, the perfect line.

## Bank report

`/home/bank_report.txt` on Billy (host: the robot's home folder) is
rewritten every `mc/run cycle` round and at the end of a run; each round
also logs a one-line `[bank] ...` summary in `mc_run.log`. For a report
without breeding, run `bankreport` on Billy (or `python -I
tools/world/agent.py robot bankreport`). Contents:

- the giga bank: princesses / drones of the one homozygous LINE genome
  (identical, so they stack) vs the target (1 + 64), then GIGA BANKED or
  building; the line genome itself, chromosome by chromosome; and the
  plain perfect counts (good on the coverable traits, any genome);
- per species: status (`TRAITMAX PURE` = a species-pure perfect princess
  AND drone; `perfected` = some species-pure perfect bee; `pure` = the
  climb's bank; `carriers only`), pure P/D, traitmax-pure P/D, carriers;
- every stack in cargo and storage, perfect ones flagged.

Apiary queens aren't listed (they're inside apiaries).

## A run crashed and Billy isn't home

`mc/run` now flies home on failure by itself. If some other program left
Billy stranded, run `gohome` on him BEFORE anything else (no reboot, no
`mc/run`): it reuses the still-loaded navigation module (dead reckoning
survives between programs in one boot) to fly home and restore facing.

## Test procedure (real hardware, autonomous)

1. **Reset** (above): `penreset go` on the Debug Card computer, then place
   Billy with the cable method and run `back`.
2. **Deploy** rewrite code if changed: `python -I tools/world/deploy_mc.py --go`
   (copies core/ + mc/ into the robot's home; legacy files untouched).
3. **Run** on the robot terminal, either:
   - legacy: `bee_keeper_manager_run ui` (add `step` to pause before each
     step: needed for exact state diffs), Enter to keep the site config; or
   - rewrite probe: `mc/run` (Start→Scan→Init + VISIT per site, no
     breeding). Logs to `mc_run.log`, summary in `mc_state.txt`.
   Then teleport OUT of the pen (`tp -213.1 80.6 -10.2`) so you don't block it.
4. **Snapshot** real state: run `dumpstate` on the Debug Card computer
   (`tp -225.5 80.3 -1.5`, right-click the screen). It writes
   `pen_state.json` (robot cargo with real slot numbers, both chests,
   both apiaries, drawer, fresh copies, reset chest).
5. **Compare**: `python -I tools/world/pen_report.py` (readable dump) and
   `python -I tools/world/compare_cargo.py` (log's believed cargo vs real,
   slot by slot). Record divergences in `docs/mc_divergences.md`.

Focus gotcha: only right-click the title bar when a key action fails with a
focus error. If the game already has focus, the follow-up Escape opens the
pause menu (with "Save and Quit to Title" under the cursor!). Right-clicks
never press menu buttons, but check with a screenshot before continuing.

## Movement rules

- **Sneaking: hold Shift + Space together**, otherwise you lose creative
  flight when you touch the ground. Tool limits: a click may only hold
  modifier keys (`"shift+space"` is refused), and a `right_click` with
  `text: "shift"` is often too short for the game's 50 ms key poll, so it
  opens the Charger GUI instead. Escape and retry (took 3 tries on 2026-11-28).
  After a Shift-only sneak you land (`g: true` in F3). Quick double-taps of
  Space don't register, and while wedged on the robot you can't move, so
  `/tp` out to (-213.1 80.2 -10.2) and re-enable flight from there.
- **Re-enabling flight:** `/fly` is disabled (ServerUtilities has it, but it
  answers "Unknown command") and vanilla 1.7.10 has no fly command. The
  double-tap needs Space down on one tick, up on at least one tick, and down
  again within 7 ticks (350 ms). **Claude can't produce that timing**
  (tested 2026-11-28 with the user hands-off): `key space repeat:2` puts both
  presses in one tick (never seen), and separate `hold_key`s (0.03-0.25 s,
  0-0.15 s gaps) are too far apart because of the tool's per-action delay.
  The rise test (hold Space 0.5 s, check Y 2 s later) always showed Y back at
  ground. **So never lose flight: ask the user to re-enable it if it happens.**
  The only way it was lost was the Shift-only sneak-place.
- **Focusing safely:** right-click the **title bar** (800,6). It opens the Windows
  window menu (Escape closes it), never touches the game world, and gives
  keyboard focus. Use it when holding a placeable item, so a stray right-click
  can't place a robot.
- A 0.5 s `hold_key space` = one jump (useful to check that keys reach the game).
- After any GUI closes, the game takes the mouse back by itself: `mouse_move`
  down to (784,650) a few times sets pitch 90 **without any click**.

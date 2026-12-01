# MVP plan: who owns what

Written 2026-12-01 when the work was split across three sessions. Each
session owns its own files. The **shared contract** files belong to the
coordinator session. A feature session that needs a change to one asks the
coordinator; it does not edit the file itself. Every session commits on its
own branch, and the coordinator merges a branch once its tests pass. Nobody
pushes.

## Robots

| Pen | Robot | Drive | Charger | Role |
|---|---|---|---|---|
| 6 | Martin | `a01da1a3-c5f7-4d12-bb21-06c34aeff808` | (-159,79,7) | test robot for envcheck |
| 7 | Fister | `27c98b6f-c5ed-40e4-a756-a5ef925fe6de` | (-147,79,7) | test robot for requests (coordinator) |
| 8 | Elly | `525b3edf-84c5-4488-a8fe-4d7586541527` | (-135,79,7) | test robot for the UI. **No agentd**: it is the "real user" robot |

All three pens are Sherlock's pen cloned 12 / 24 / 36 blocks east, in the
Plains biome. Martin and Fister run agentd as usual, and
`python -I tools/world/agent.py martin "..."` works for them. Elly has no
agentd: drive files can be read and written on disk, but she can only be
started from her own screen.

## Shared contract (coordinator-owned)

- `mc/features.lua` holds the hook registry. `mc/run.lua` calls `startup`,
  `roundEnd(round)` and `runEnd` on every feature.
  - A feature that throws an error is logged and switched off for the rest of
    the run. It never stops the breeding.
  - `config.features = { name = false }` disables a feature.
- `mc/notices.lua` holds the things the user has to act on, keyed and
  persisted in `/home/notices.dat`. The kinds are listed in `M.KINDS`.
- `mc/user_cmds.lua` is the queue of commands from the UI, kept in
  `/home/user_cmds.txt`:
  - `scan_input` goes to envcheck.
  - `fulfil_requests` goes to requests.
  - `shutdown` goes to ui.
- `mc/out.lua` provides `say` (shown to the user) and `dbg` (diagnostics). The
  log file gets both. The screen shows `dbg` lines only when `config.debug`
  is true.
- In `legacy/bee_keeper_setup.lua`, each inventory's role prompt now also
  accepts these keys:
  - `o` = output
  - `i` = input
  - `m` = menu
  - `r` = request
  - `h` = honey. Any chest can take this role, not just a drawer or barrel.

  A lever under the scan path becomes the lamp lever. The saved fields
  `outputPos`, `inputPos`, `menuPos`, `requestPos` and `lampLeverPos` (each
  `{x,z}`) are copied into `config` by mc/run.
- In `mc/run.lua`, Watson's charge re-anchor is now gated by
  `config.reanchorOnCharge` (only his config sets it). That lets every robot
  run HEAD's run.lua.

## Feature sessions

### UI session (`mc/features/ui.lua`, Elly)

- An on-screen UI for the user:
  - status of the banks
  - pending notices, with what to do for each
  - queued requests
  - buttons or keys that queue `scan_input`, `fulfil_requests` and
    `shutdown`
- **Debug mode.** Diagnostics are shown only when `config.debug` is set; they
  always go to the log file. Convert mc/run's prints to `say` / `dbg` with
  the smallest diff that does it.
- **Restarts.**
  - **Clean:** the user picks "shut down" in the UI. The robot finishes the
    round, flies to the charger, faces home, saves its state, writes a clean
    flag and stops. On the next boot it trusts the saved position.
  - **Dirty:** no clean flag at boot. The screen tells the user to put the
    robot on its charger and confirm. Then the existing orient probe
    (`mc/world/orient.lua`) runs. Also add the `dirty_shutdown` notice.
  - At minimum, a robot must always end up on its charger.
- **Lamp + lever** (user design: no beeping).
  - While a notice is unacknowledged, the robot turns the lever on (it hovers
    above the lever, flips it with `robot.useDown`, and reads its state from
    the geolyzer's metadata).
  - The user flips the lever back off. That acknowledges every notice that
    was pending (`notices.ackAll`).
  - The robot checks the lever while it charges.
- **Honey chest.** The honey role may be any chest. Accept honey drops as
  well as honeydew. Raise `honey_low` when supplies run low.
- **Autostart** on boot. Elly has no agentd, so this is how she is used.

### Envcheck session (`mc/features/envcheck.lua`, Martin)

- Find the mutations this pen can't breed: climate, biome, required block,
  date, and so on. Known cases include Sinister, Fiendish, Demonic and Clay.
- Follow chains as deep as they go: if a parent is itself unbreedable here,
  list it too.
- Put the parent pair for each mutation into the **output** chest, and raise
  a `mutation_manual` notice that tells the user exactly what to do. Raise
  `output_full` if the pair doesn't fit.
- Stop retrying those targets, and carry on breeding everything else.
- **Input chest.** On `scan_input`, take in finished mutations and fresh
  princesses and drones from the input chest into storage and the bank.
  Raise `input_scanned` with what was found.

### Requests (`mc/features/requests.lua`, Fister, coordinator)

- **Menu.** For each species with a finished (traitmax) bank and surplus
  above its reserve, one traitmaxed drone token sits in the menu chest. A
  missing token is replaced from surplus.
- **Ordering.** The user moves tokens into the request chest and queues
  `fulfil_requests`. The robot reads the request chest, puts the tokens back
  in the menu, and breeds **one stack (64) of traitmaxed drones** per
  request into the output chest. It delivers **drones only**; users make
  princesses themselves.
- **Priority.** The special mutation (foundation) apiary keeps mutations
  first. Every other apiary does requests first. Different species run in
  parallel across apiaries. `request_done` is raised when a stack is
  delivered.

## Rules every session keeps

- Commit on your own branch only. Never push. Don't commit `.kilo/`,
  `.playwright-mcp/` or `.claude/settings.local.json`.
- Update `docs/decision_flow.md` in the same commit as any breeding or
  pathing change.
- The bank reserve is inviolable. Only surplus is ever spent.
- Never left-click in the game world. Deletions only go through the Debug
  Card.
- Don't take the game controls unless the user hands them over.
- Test on your own robot only. Don't touch the other seven robots or their
  drives.
- Before re-arming a Monitor, kill leftover watch loops (expired Monitors
  leave bash loops running on this machine).

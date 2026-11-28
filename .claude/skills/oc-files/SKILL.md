---
name: oc-files
description: Locate, read and edit the live OpenComputers robot filesystem for the bee breeding robot (deployed code, config, bee_keeper.log, sites data) on disk. Use whenever checking what the in-game robot is running, reading its log, or deploying/editing code on it directly.
---

# Finding the OC robot files

OpenComputers mirrors each computer's/robot's disk to the host. For this project:

```
C:\Users\Joseph Kan\AppData\Roaming\PrismLauncher\instances\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\saves\minecraft_slice\opencomputers\<uuid>\home
```

- **Bee robot ("Billy the Bee"):** uuid `b92dcee9-d7db-4d6f-9529-6a449bef81cc`.
  Holds the deployed legacy program (`bee_keeper_manager*.lua`, `bee_*.lua`,
  `*.dat`), `bee_keeper_manager_config.lua`, `bee_keeper_sites.dat`,
  `version.lua` (deployed version, may lag `legacy/version.lua`) and `bee_keeper.log`.
- `54bf8083-...` (`home/manhat/`) is the **Debug Card computer** (screen at
  about -226, 78..80, -1..-2). It holds `penreset.lua`, `dumpstate.lua` (writes
  `pen_state.json`), `findbot.lua`; source copies live in repo `tools/world/`.
  Read `pen_state.json` with `python -I tools/world/pen_report.py`.
- The rewrite is deployed into the robot home's `core/` and `mc/` subfolders
  by `python -I tools/world/deploy_mc.py --go`. The `mc/run` probe writes
  `mc_run.log` + `mc_state.txt` there.
- Other uuids (reactor scripts etc.) are unrelated projects.

## If the uuid or world changes

Find the robot by its files rather than guessing:

```powershell
Get-ChildItem "$env:APPDATA\PrismLauncher\instances\*\.minecraft\saves\*\opencomputers\*\home\bee_keeper_manager_run.lua" | Sort-Object LastWriteTime -Descending | Select-Object FullName, LastWriteTime
```

The newest hit is the live robot. Update this skill and `docs/robot_env.md` if it moved.

## Rules

- Read `bee_keeper.log` (tail it) to see what the robot did; it gets every `print()`.
- Files written on disk while the world is loaded are visible to the robot, but a
  running program won't reload them: restart the program (or `reboot` on the robot).
- Never overwrite `bee_keeper_manager_config.lua` or `bee_keeper_sites.dat` without
  asking; they are the user's in-world data. Back up anything before replacing it.

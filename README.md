# Bee robot

An OpenComputers robot that breeds Forestry bees for you in GT New Horizons. It flies over your apiaries, reads every bee, breeds each species up to perfect stats, and keeps a bank of pure bees. It can also make stacks of top-quality drones on request.

## What you need

A **Robot** (not a Drone) with:

- **Beekeeper Upgrade**
- **Inventory Controller Upgrade**
- **Geolyzer**
- **Internet Card**, for installing and updating
- **Inventory Upgrades**: more cargo space means fewer trips

You also need:

- A **charger** where the robot parks. Everything is measured from it.
- **Apiaries**, plus **Apiarist's Chests** for bee storage and the bee bank.
- A **honey chest** stocked with honey drops or honeydew. Reading a bee costs honey.
- A **trash can** for junk drones, and a product chest for combs and pollen.
- Optional chests: an **output** chest (bees for you), an **input** chest (bees you hand in), and **menu** and **request** chests (drone orders).
- Optional alert: a **redstone lamp** next to the charger with a **lever** on one of its sides. When the robot needs you, it switches the lever on and the lamp lights up.

Put the apiaries and chests one block below the level the robot flies at. Leave the air above them clear.

## Install

On the robot's screen, paste these two lines, pressing Enter after each:

```
wget -f https://raw.githubusercontent.com/JosephKan3/bee_serious/main/install.lua /home/install.lua
install
```

This downloads everything into `/home`.

To install from a branch other than `main`, give its name, for example `install mc-hardware-backend`. The robot remembers it for updates.

## First start

1. Put the robot **on its charger**.
2. Type `mc/boot` and press Enter. From now on it also starts by itself when the robot boots.
3. The first time, it scans your bee area:
   - Enter the size of the area in blocks along X and Z, counted from the charger.
   - It flies the border so you can check it, then asks you to confirm.
   - It sweeps the area. For every chest it finds, it asks what the chest is for:

     | Key | Chest |
     |---|---|
     | `h` | honey |
     | `p` | products |
     | `s` | bee storage |
     | `b` | bee bank |
     | `o` | output |
     | `i` | input |
     | `m` | menu |
     | `r` | request |

     Press Enter to accept the suggested role.
4. It asks you to confirm one special condition once. Type `yes`.
5. It starts breeding.

To redo the scan later, type `mc/setup` and then `rescan`.

## While it runs

The screen shows the bank, anything that needs you, and these keys:

| Key | What it does |
|---|---|
| **S** | scan the input chest (put finished mutations or fresh princesses and drones there first) |
| **F** | fulfil requests (see below) |
| **A** | acknowledge every notice (same as flipping the lamp lever off) |
| **Q** | shut down after this round: it flies to the charger and stops |

When the lamp lights up, read the robot's screen, do what it says, then flip the lever **off**.

### Ordering drones

Once a species is fully bred, the robot puts one of its drones in the **menu** chest.

1. Move the drones you want from the menu chest into the **request** chest.
2. Press **F**.

The robot puts the drones back in the menu chest and breeds a stack of 64 of each into the **output** chest. Drones only: make princesses yourself.

### If it stopped unexpectedly

This covers a crash, a server restart, or the robot running out of power. Put it back **on its charger** and press Enter on its screen. It works out which way it is facing and carries on.

## Updating

1. Press **Q** and wait until the screen says it shut down cleanly.
2. Press **Q** again to get to the shell.
3. Type `mc/update`, then `y`.

`mc/update check` only tells you whether a new version exists. The start screen also shows a line when an update is available.

Updates never touch your config (`bee_keeper_manager_config.lua`), your area scan, your bank or your notices.

## Settings

Edit `/home/bee_keeper_manager_config.lua` with `edit bee_keeper_manager_config.lua`. Every setting has a comment explaining it.

The defaults work for most bee areas. Set `debug = true` to see the robot's detailed log on screen. It always goes to `/home/mc_run.log` either way.

## For developers

- Run the tests from the repo root, for example `lua mc/install_test.lua` and `lua mc/features/requests_test.lua`.
- After adding or removing a file under `mc/` or `core/`, run `python -I tools/gen_install_manifest.py` to regenerate `install_files.lua`. `--check` fails if it is stale.
- Bump `mc/version.lua` when a change should reach installed robots.
- The robot's decision flow is documented in `docs/decision_flow.md`.

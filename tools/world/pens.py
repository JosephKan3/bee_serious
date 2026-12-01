"""The test pens: one robot each, plus the Debug Card computer.

Pen 2 (2026-11-29) is pen 1 shifted DZ = -10 blocks (tools/world/pen2clone.lua),
so its chests / apiaries / charger sit at pen 1's coordinates with Z - 10.
Machine names are what tools/world/agent.py takes ("robot" = Billy, kept as
the old alias).
"""
import os

SAVES = (r"C:\Users\Joseph Kan\AppData\Roaming\PrismLauncher\instances"
         r"\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\saves\minecraft_slice\opencomputers")


def _home(uuid, sub="home"):
    return os.path.join(SAVES, uuid, *sub.split("/"))


# machine name -> agentd home (where agent_cmd.txt / agent_out.log live)
MACHINES = {
    "billy": _home("b92dcee9-d7db-4d6f-9529-6a449bef81cc"),
    "debug": _home("54bf8083-5f90-43ed-9c43-dc2260ca6bf1", "home/manhat"),
}
MACHINES["robot"] = MACHINES["billy"]

# pen name -> robot machine name + world coordinates of its storage chests
PENS = {
    "pen1": {"robot": "billy", "chests": [(-221, 78, -11), (-221, 78, -12)]},
    "pen2": {"robot": "bob", "chests": [(-225, 78, -21), (-225, 78, -22)]},
    "pen3": {"robot": "timmy", "chests": [(-225, 78, -31), (-225, 78, -32)]},
    "pen4": {"robot": "jimmy", "chests": [(-225, 78, -41), (-225, 78, -42)]},
    "pen5": {"robot": "lenny", "chests": [(-225, 78, -51), (-225, 78, -52)]},
}

# Bob(by) (pen 2): his hard drive's filesystem uuid (he started as a copy of Billy
# sharing Billy's drive; rebind.lua on the Debug Card gave him his own)
BOB_UUID = "0915b085-bb90-4f3f-8b7a-a81c5534b9d6"  # Bobby the Bee (robot cf61d779), own drive since 2026-11-29
if BOB_UUID:
    MACHINES["bob"] = _home(BOB_UUID)


# Timmy the Bee (pen 3 = pen 2's layout shifted Z - 10, tools/world/pen3clone.lua,
# 2026-11-30): the former spare "Billy the Bee", moved to pen 3's charger cell
# (-218,79,-31) and rebound to his own drive
TIMMY_UUID = "10e15a42-b8f6-4f72-b286-66f7c62cb7ac"
MACHINES["timmy"] = _home(TIMMY_UUID)


# Watson (robot c597a1d6, the foundation pen east of pen 1, 2026-11-30): his
# hard drive; foundation/ holds his transvector-dislocator code
WATSON_UUID = "d25ce92a-8230-429f-82b5-3d8c78ae65ec"
MACHINES["watson"] = _home(WATSON_UUID)

# Sherlock (2026-11-30, user: "make another watson based pen with everything"):
# Watson's pen cloned 12 blocks east (tools/world/penclone.lua, x -180..-169,
# z -1..9; apiaries inside the Plains biome patch), robot placed by hand on the
# charger cell (-171,79,7); /home/foundation_offset.txt = {12,0,0}. His HDD
# item was a creative copy of Billy's (same address b92dcee9 = one shared folder),
# so tools/world/rehdd.lua repointed it (robot address 26cbf3b0)
SHERLOCK_UUID = "ddd1f248-20b7-45d8-aaa5-59942aa71a6f"
MACHINES["sherlock"] = _home(SHERLOCK_UUID)

# Mycroft / Hudson / Lestrade (2026-12-01, user: "make 3 more sherlock pens"):
# Sherlock's pen (x -180..-169, y 76..81, z -1..9) cloned 12 / 24 / 36 blocks
# east with penclone. Chargers at (-159|-147|-135, 79, 7), facing west;
# foundation_offset = {24|36|48,0,0} (relative to Watson). Drives = copies of
# Sherlock's with logs / state cleared; the robots are "Billy the Bee" item
# copies repointed with rehdd.lua
MYCROFT_UUID = "a01da1a3-c5f7-4d12-bb21-06c34aeff808"
HUDSON_UUID = "27c98b6f-c5ed-40e4-a756-a5ef925fe6de"
LESTRADE_UUID = "525b3edf-84c5-4488-a8fe-4d7586541527"
MACHINES["mycroft"] = _home(MYCROFT_UUID)
MACHINES["hudson"] = _home(HUDSON_UUID)
MACHINES["lestrade"] = _home(LESTRADE_UUID)

# Jimmy the Bee (2026-12-01, user: "Add Jimmy the Bee based on Timmy"): pen 4 =
# Timmy's pen 3 cloned Z - 10 (penclone -226 -217 76 79 -36 -29 0 -10, OC cable
# at Y 75 under X -222 from Z -40 to pen 3's at Z -30: zline.lua). The user
# placed a "Billy the Bee" item copy on the charger cell (-218,79,-41): its HDD
# shared Billy's b92dcee9 folder, so rehdd.lua repointed it to a copy of
# Timmy's drive (logs / state cleared)
JIMMY_UUID = "0f6ef6b0-ef67-4a50-beef-d75db60a2e49"
MACHINES["jimmy"] = _home(JIMMY_UUID)

# Lenny the Bee (2026-12-01; drive first named "Wiki the Bee", user: "implement the wiki method ... Take a clone of
# Timmy's pen ... and start testing it out on that pen"). The user placed a
# "Billy the Bee" copy named Lenny on the charger; rehdd repointed it here. Pen 5 = pen 3 cloned
# Z - 20 (penclone + chestcopy: Timmy's bees), OC cable at Y 75 under X -222
# (zline -50..-40); drive = a copy of Timmy's with config.traitmaxMethod = "wiki"
WIKI_UUID = "5ee1b0c5-0e05-4a50-beef-d75db60a2e55"
MACHINES["lenny"] = _home(WIKI_UUID)
MACHINES["wiki"] = MACHINES["lenny"]  # old alias


def robot_home(pen_or_machine):
    """Home folder for a pen name ('pen2') or machine name ('bob')."""
    name = PENS.get(pen_or_machine, {}).get("robot", pen_or_machine)
    if name not in MACHINES:
        raise SystemExit(f"unknown robot/pen {pen_or_machine!r} (known: {sorted(MACHINES)})")
    return MACHINES[name]

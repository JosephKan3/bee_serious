"""plains_targets.py: the fixed climb list for a Plains breeding site -> mc/plains_targets.lua

usage: python -I tools/plains_targets.py            (writes mc/plains_targets.lua)
       python -I tools/plains_targets.py --print    (just prints the summary)

Replaces the robot's BFS climb (user, 2026-11-30: "targetting the A-S tier plains bees
instead of a BFS"). Built from tools/bee_graph.py (species keyed by mod, so GT Lapis is
Demonic x Imperial on a Lapis block, not ExtraBees' Imperial x Resilient).

A recipe is usable at the site when every condition is:
  * a foundation block of tier <= EV (bee_environment.block_tier), placed by Watson's dislocator
  * a biome the Plains biome satisfies ("Occurs within a plains biome.")
  * a climate the Plains housing has: Normal temperature, Normal humidity. A plain Apiary
    takes the biome's climate, so "Requires Hot temperature" / "Requires Arid humidity" can
    never be met there. That is what drops the six elementals (Air, Fire, Water, Earth,
    Order, Chaos -> also Nether Shard) and Frugal/Austere (-> Certus, Diamond, Ruby, Chrome,
    Platinum, Uranium, Thorium, Refined).
  * a time / moon-phase window (only better odds, never required)
Sinister, Fiendish and Demonic are bred by hand in the Nether and brought in (IMPORTS).

Each species gets the cheapest usable recipe (1 per step + 1000 per foundation + 300 per
time condition), so foundation steps are avoided when another route exists.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bee_graph as G  # noqa: E402

REPO = G.REPO
SITE = {"plains"}                       # BiomeDictionary types of the Plains biome
IMPORTS = ["Sinister", "Fiendish", "Demonic"]
# the pen's starting stock (Meadows princesses + the imports): on equal cost a
# recipe whose base parents are in stock wins (Common = Forest x Meadows, not
# Forest x Wintry -- an Icy bee nobody has)
STOCK = {"Meadows"} | set(IMPORTS)
OFF_STOCK = 0.01
TEMPS = ["Icy", "Cold", "Normal", "Warm", "Hot", "Hellish"]
HUMS = ["Arid", "Normal", "Damp"]
COST = {"foundation": 1000, "biome": 0, "climate": 0, "time": 100, "unknown": 300, "dimension": 0}
MAX_FOUNDATION_TIER = 4                 # EV


def tiers():
    import csv
    return {(r["Bee"], r["Mod"]): r["Tier"]
            for r in csv.DictReader(open(os.path.join(REPO, "docs", "bee_tierlist.csv"), encoding="utf-8-sig"))}


def foundation(c):
    m = re.match(r"Requires (.*) as a foundation\.$", c)
    return m.group(1) if m else None


def block_tier(label):
    # imported lazily: bee_environment prints its report at import time
    import contextlib
    import io

    class Sink(io.StringIO):
        def reconfigure(self, **_):
            pass
    old = sys.argv
    sys.argv = ["bee_environment.py", str(MAX_FOUNDATION_TIER)]
    try:
        with contextlib.redirect_stdout(Sink()), contextlib.redirect_stderr(Sink()):
            import bee_environment as E
    finally:
        sys.argv = old
    return E.block_tier(label)


def usable(c):
    """can the Plains site (Normal/Normal housing) meet this condition?"""
    f = foundation(c)
    if f:
        return block_tier(f) <= MAX_FOUNDATION_TIER
    m = re.match(r"Occurs within a (\w+) biome", c)
    if m:
        return m.group(1).lower() in SITE
    m = re.match(r"Occurs within biomes like: \[(.*)\]", c)
    if m:
        return {x.strip().lower() for x in m.group(1).split(",")} <= SITE
    if c.startswith("Required Biome") or c.startswith("Required Dimension"):
        return False
    m = re.match(r"Requires temperature between (\w+) and (\w+)", c)
    if m:
        return TEMPS.index(m.group(1)) <= TEMPS.index("Normal") <= TEMPS.index(m.group(2))
    m = re.match(r"Requires (\w+) temperature", c)
    if m:
        return m.group(1) == "Normal"
    m = re.match(r"Requires humidity between (\w+) and (\w+)", c)
    if m:
        return HUMS.index(m.group(1)) <= HUMS.index("Normal") <= HUMS.index(m.group(2))
    m = re.match(r"Requires (\w+) humidity", c)
    if m:
        return m.group(1) == "Normal"
    return True                          # time windows, moon phases


def plan():
    imports = [s for s in G.species if s[0] in IMPORTS]
    cost = {s: (0 if s[0] in STOCK else OFF_STOCK) for s in G.leaves}
    for s in imports:
        cost[s] = 0
    recipe = {}
    allowed = {r: [x for x in rs if all(usable(c) for c in x[3])] for r, rs in G.muts.items()}
    changed = True
    while changed:
        changed = False
        for res, rs in allowed.items():
            if res in imports:
                continue
            for a, b, ch, cs in rs:
                if a in cost and b in cost:
                    c = 1 + sum(COST[G.ccls(x)] for x in cs) + cost[a] + cost[b] - ch * 1e-4
                    if res not in cost or c < cost[res] - 1e-9:
                        cost[res], recipe[res] = c, (a, b, ch, cs)
                        changed = True
    return cost, recipe, imports


def tree(t, recipe, out, seen):
    if t in seen or t not in recipe:
        return
    seen.add(t)
    tree(recipe[t][0], recipe, out, seen)
    tree(recipe[t][1], recipe, out, seen)
    out.append(t)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    tier = tiers()
    cost, recipe, imports = plan()
    targets = sorted([s for s in G.species if tier.get(s) in ("S", "A") and s in cost and s not in imports],
                     key=lambda s: ("SA".index(tier[s]), cost[s], s[0]))
    steps, seen = [], set()
    for t in targets:
        tree(t, recipe, steps, seen)
    # one display name must mean one species here (the robot keys by name)
    names = {}
    for s in steps + targets:
        assert names.setdefault(s[0], s) == s, "two mods' %s in one plan" % s[0]
    blocks = sorted({foundation(c) for s in steps for c in recipe[s][3] if foundation(c)})

    if "--print" in sys.argv:
        print("%d targets: %s" % (len(targets), ", ".join("%s(%s)" % (s[0], tier[s]) for s in targets)))
        print("%d steps; foundations: %s" % (len(steps), ", ".join(blocks)))
        return 0
    L = ["-- plains_targets.lua: GENERATED by tools/plains_targets.py -- do not edit by hand.",
         "-- The fixed climb list for a Plains site (replaces the BFS climb when",
         "-- config.climbList = \"plains\"). targets: the S/A bees, S first. steps: every",
         "-- species to breed, parents before children, each with its ONE recipe",
         "-- (princess = allele1, drone = allele2, as the in-game mutation list has them).",
         "-- imports: bred by hand elsewhere and brought in.",
         "return {",
         "  imports = { %s }," % ", ".join(lua_str(s) for s in IMPORTS),
         "  targets = {"]
    for s in targets:
        L.append("    { species = %s, tier = %s, mod = %s }," % (lua_str(s[0]), lua_str(tier[s]), lua_str(s[1])))
    L.append("  },")
    L.append("  steps = {")
    for s in steps:
        a, b, ch, cs = recipe[s]
        L.append("    { result = %s, princess = %s, drone = %s, chance = %s, mod = %s," %
                 (lua_str(s[0]), lua_str(a[0]), lua_str(b[0]), repr(ch), lua_str(s[1])))
        L.append("      conditions = { %s } }," % ", ".join(lua_str(c) for c in cs))
    L.append("  },")
    L.append("  foundations = { %s }," % ", ".join(lua_str(b) for b in blocks))
    L.append("}")
    path = os.path.join(REPO, "mc", "plains_targets.lua")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(L) + "\n")
    print("wrote %s: %d targets, %d steps, %d foundation blocks" % (path, len(targets), len(steps), len(blocks)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

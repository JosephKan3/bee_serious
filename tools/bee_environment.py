"""bee_environment.py: the best 1- and 2-biome breeding site for reaching the S/A-tier bees.

  python -I tools/bee_environment.py [max_tier] > docs/bee_environment.md     (max_tier default 4 = EV)

Model:
  - A mutation needs all of its special conditions met.
  - Foundation blocks: allowed when their rough GT tier (BLOCK_TIER, hand-graded) <= max_tier; any number of
    them, since they are swapped under the housing per mutation.
  - Biome conditions: met by the site's biome(s) (BIOMES: Forge BiomeDictionary types + special names).
  - Dimensions: only the End (as a site "biome"); every other dimension (space) counts as late game.
  - Climate (temperature/humidity) and time/moon conditions: assumed met with climate modules / by waiting.
  - A pair of biomes must be in one dimension, and the site sits on their border.
Reachability uses every recipe, not just the cheapest; the blocks list uses the cheapest tree within the site.
"""
import collections
import csv
import itertools
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bee_graph import REPO, ccls, lbl, leaves, muts, species  # noqa: E402

MAX_TIER = int(sys.argv[1]) if len(sys.argv) > 1 else 4
TN = {1: "LV", 2: "MV", 3: "HV", 4: "EV", 5: "IV+"}

# rough GTNH tier at which you can make / reach the block (1 LV ... 5 IV+ or space)
BLOCK_TIER = {}
for t, names in {
    1: ["Clay", "Copper Block", "Tin Block", "Block of Iron", "Block of Coal", "Block of Redstone",
        "Lapis Lazuli Block", "Block of Gold", "Block of Diamond", "Block of Emerald", "Lead Block",
        "Block of Silver", "Block of Nickel", "Block of Zinc", "Block of Salt", "Water", "Lava", "Oak Leaves",
        "Rubber Wood", "Bricks", "Congealed Green Slime", "Block of Apatite", "Block of Amber", "Block of Ruby",
        "Block of Sapphire", "Block of Red Garnet", "Block of Yellow Garnet", "Certus Quartz Block",
        "Block of Firestone", "Block of Tricalcium Phosphate", "Block of Arsenic", "Block of Cobalt",
        "Block of Ardite", "Block of Manyullyn", "Block of Red Alloy", "Spooky Log", "Livingwood", "Prismarine",
        "Short Mead", "Industrial TNT", "Cupronickel Coil Block", "Ender Chest"],
    2: ["Block of Aluminum", "Block of Steel", "Electrical Steel Block", "Conductive Iron Block",
        "Energetic Alloy Block", "Redstone Alloy Block", "Pulsating Iron Block", "Dark Steel Block",
        "Fluix Block", "Sky Stone", "Block of Infused Gold", "Block of Thaumium", "Air Crystal Cluster",
        "Fire Crystal Cluster", "Water Crystal Cluster", "Earth Crystal Cluster", "Order Crystal Cluster",
        "Entropy Crystal Cluster", "Mixed Crystal Cluster", "Thauminite Block", "Laboratory Floor",
        "Basic Essence Altar", "Aura Node", "Salis Mundus Block", "Block of Endereye", "Block of Cryolite",
        "Block of Manganese", "Block of Shadow Metal", "Block of Electrotine", "IC2 Coolant", "IC2 Hot Coolant",
        "Block of Astral Silver", "End Powder Ore"],
    3: ["Block of Titanium", "Block of Stainless Steel", "Vibrant Alloy Block", "Block of Enderium",
        "Unstable Ingot Block", "Lithium Frame Box", "Block of Hellish Metal", "Advanced Solar Panel II",
        "Block of Arcanite", "Epic Elemental Composer", "Fiery Essence Altar", "Block of Neodymium", "Endium Block"],
    4: ["Block of Chrome", "Block of Tungsten", "Block of Platinum", "Block of Thorium", "Block of Uranium 238",
        "Block of Nether Star"],
    5: ["Block of Iridium", "Block of Osmium", "Block of Plutonium 239", "Block of Europium", "Block of Lutetium",
        "Block of Indium", "Block of Americium", "Block of Naquadah", "Block of Naquadria", "Block of Neutronium",
        "Cosmic Neutronium Block", "Infinity Block", "Infinity Chest", "Block of Trinium", "Block of Quantium",
        "Block of Desh", "Block of Ledox", "Decorative Oriharukon Block", "Block of Mytryl",
        "Block of Black Plutonium", "Block of Mithril", "Block of Meteoric Iron", "Superconducting Coil Block",
        "Awakened Draconium Coil Block", "SpaceTime Frame Box (TileEntity)", "Block of Bedrockium",
        "Block of Dragonblood", "Mysterious Crystal Block", "Ender Goo", "Stardust Ore"],
}.items():
    for n in names:
        BLOCK_TIER[n] = t


def block_tier(b):
    if b in BLOCK_TIER:
        return BLOCK_TIER[b]
    if re.search(r"Surface|Subsurface|Moon Rock|Phobos|Enceladus|Callisto|Pluto", b):
        return 5            # space
    return 3                # unknown: assume HV


# site options: biome -> what it satisfies (BiomeDictionary types, "name:<biome>", "dim:<dimension>")
BIOMES = {
    "Plains": ("Overworld", {"plains"}),
    "Savanna": ("Overworld", {"plains", "hot", "savanna", "sparse"}),
    "Forest": ("Overworld", {"forest"}),
    "Taiga": ("Overworld", {"forest", "cold", "coniferous"}),
    "Jungle": ("Overworld", {"jungle", "hot", "wet", "dense"}),
    "Desert": ("Overworld", {"hot", "dry", "sandy"}),
    "Extreme Hills": ("Overworld", {"mountain", "hills"}),
    "Ocean": ("Overworld", {"ocean"}),
    "River": ("Overworld", {"river"}),
    "Swamp": ("Overworld", {"wet", "swamp"}),
    "Magical Forest": ("Overworld", {"magical", "forest", "name:Magical Forest"}),
    "Tainted Land": ("Overworld", {"magical", "wasteland", "name:Tainted Land"}),
    "Nether (Hell)": ("Nether", {"nether", "hot", "dry"}),
    "Boneyard": ("Nether", {"nether", "hot", "dry", "name:Boneyard Biome"}),
    "Undergarden": ("Nether", {"nether", "hot", "dry", "name:Undergarden"}),
    "The End": ("End", {"end", "name:END Biome", "dim:End"}),
}


def needs(cond):
    """the site tokens a biome/dimension condition needs (all of them), or None if not a site condition"""
    m = re.match(r"Occurs within a (\w+) biome", cond)
    if m:
        return {m.group(1).lower()}
    m = re.match(r"Occurs within biomes like: \[(.*)\]", cond)
    if m:
        return {x.strip().lower() for x in m.group(1).split(",")}
    m = re.match(r"Required Biome (.*)$", cond)
    if m:
        return {"name:" + m.group(1).strip()}
    m = re.match(r"Required Dimension (.*)$", cond)
    if m:
        return {"dim:" + m.group(1).strip()}
    return None


def foundation(cond):
    m = re.match(r"Requires (.*) as a foundation\.", cond)
    return m.group(1) if m else None


def ok(cond, site):
    f = foundation(cond)
    if f:
        return block_tier(f) <= MAX_TIER
    n = needs(cond)
    if n is not None:
        return n <= site
    return True             # climate / time


def reach(site):
    """cheapest cost + recipe for every species reachable at this site"""
    COST = {"foundation": 1000, "biome": 0, "dimension": 0, "climate": 300, "time": 100, "unknown": 300}
    cost, recipe = {s: 0 for s in leaves}, {}
    allowed = {res: [(a, b, ch, cs) for a, b, ch, cs in rs if all(ok(c, site) for c in cs)]
               for res, rs in muts.items()}
    changed = True
    while changed:
        changed = False
        for res, rs in allowed.items():
            for a, b, ch, cs in rs:
                if a in cost and b in cost:
                    c = 1 + sum(COST[ccls(x)] for x in cs) + cost[a] + cost[b] - ch * 1e-4
                    if res not in cost or c < cost[res] - 1e-9:
                        cost[res], recipe[res] = c, (a, b, ch, cs)
                        changed = True
    return cost, recipe


def tree_steps(t, recipe):
    out, seen = [], set()

    def go(x):
        if x in seen or x not in recipe:
            return
        seen.add(x)
        go(recipe[x][0])
        go(recipe[x][1])
        out.append(x)
    go(t)
    return out


tiers = {(r["Bee"], r["Mod"]): r["Tier"]
         for r in csv.DictReader(open(os.path.join(REPO, "docs", "bee_tierlist.csv"), encoding="utf-8-sig"))}
targets = sorted([s for s in species if tiers.get(s) in ("S", "A")], key=lambda s: ("SA".index(tiers[s]), s[0]))
everything = set().union(*(v[1] for v in BIOMES.values()))
c_all, _ = reach(everything)
in_scope = [t for t in targets if t in c_all]          # reachable somewhere without late-game blocks/space
late = [t for t in targets if t not in c_all]

SITE_DIM = "Overworld"   # the breeding site is locked to this dimension
results = []   # (kind, combo, got, cost, recipe); kind: single / pair (one dimension) / split (two sites)
for k in (1, 2):
    for combo in itertools.combinations([b for b in BIOMES if BIOMES[b][0] == SITE_DIM], k):
        kind = "single" if k == 1 else "pair" if len({BIOMES[b][0] for b in combo}) == 1 else "split"
        site = set().union(*(BIOMES[b][1] for b in combo))
        cost, recipe = reach(site)
        got = [t for t in in_scope if t in cost]
        results.append((kind, combo, got, cost, recipe))


def score(r):
    k, combo, got, cost, recipe = r
    s_count = sum(tiers[t] == "S" for t in got)
    blocks = {foundation(c) for t in got for x in tree_steps(t, recipe) for c in recipe[x][3] if foundation(c)}
    return (len(got), s_count, -len(blocks))


L = []
A = L.append
A("# Best breeding site for the S/A-tier bees")
A("")
A("Generated by `tools/bee_environment.py` from [bee_requirements.md](bee_requirements.md)'s data. The question:")
A("which one biome, or which pair of bordering biomes, lets you breed the most S- and A-tier bees, leaving out")
A("late game.")
A("")
A("**Assumptions:**")
A("")
A("- **Late game is out:** foundation blocks above **{}** ({} and up), and every dimension except the End,"
  .format(TN[MAX_TIER], TN.get(MAX_TIER + 1, "IV+")))
A("  so all the space bees. Block tiers are my rough grades, in `BLOCK_TIER` in the script; re-run with")
A("  `python -I tools/bee_environment.py 5` to allow everything.")
A("- **Foundation blocks** cost nothing extra: they get swapped under the housing per mutation.")
A("- **Climate and time conditions** (\"Icy\", \"night\", moon phase) are assumed solvable with climate")
A("  modules or by waiting. Only biome and dimension conditions depend on the site.")
A("- **The site is locked to the Overworld.** A pair of biomes must border each other there, so the housings")
A("  can sit on the border. Conditions that need the Nether or the End can't be met.")
A("- **Biome types** come from Forge's biome dictionary. The Thaumcraft Magical Forest counting as \"forest\",")
A("  and The End counting as \"END Biome\", are from memory.")
A("- **Recipes:** every recipe counts for reachability, not only the cheapest.")
A("")
A("**In scope:** {} of the {} S/A bees can be reached at all under these limits (every biome at once).".format(
    len(in_scope), len(targets)))
A("")
A("Out of scope (late game): " + ", ".join(lbl(t) for t in late) + ".")
A("")
A("SUMMARY_PLACEHOLDER")
A("")
TITLE = {"single": "Best single biome", "pair": "Best pair of bordering biomes (one dimension)",
         "split": "Best two separate sites (one biome in each of two dimensions)"}
best_of = {}
for kind in ("single", "pair"):
    rs = sorted([r for r in results if r[0] == kind], key=score, reverse=True)
    best_of[kind] = rs[0]
for kind in ("single", "pair"):
    rs = sorted([r for r in results if r[0] == kind], key=score, reverse=True)
    best = rs[0]
    A("## {} ({} of {} in-scope S/A bees)".format(TITLE[kind], len(best[2]), len(in_scope)))
    A("")
    A("**{}**".format(" + ".join(best[1])))
    A("")
    if kind == "pair" and len(best[2]) <= len(best_of["single"][2]):
        A("No pair beats the best single biome here: the second biome only matters for bees that also need")
        A("the Nether line, which the Overworld can't give.")
        A("")
    if kind != "single":
        _, combo_, _, _, rec_ = best
        per = collections.defaultdict(set)
        for t in best[2]:
            for x in tree_steps(t, rec_):
                for c in rec_[x][3]:
                    n = needs(c)
                    if n is not None:
                        for b in combo_:
                            if n <= BIOMES[b][1]:
                                per[b].add(lbl(x))
                                break
        A("Mutation steps that must happen in a specific one of the two biomes; everything else works in either:")
        A("")
        for b in combo_:
            A("- {}: {}".format(b, ", ".join(sorted(per[b])) or "none"))
        A("")
    A("| Rank | Site | S/A bees reached | of which S | Foundation blocks used |")
    A("|---|---|---|---|---|")
    for i, r in enumerate(rs[:10], 1):
        n, s, nb = score(r)
        A("| {} | {} | {} | {} | {} |".format(i, " + ".join(r[1]), n, s, -nb))
    A("")
    _, combo, got, cost, recipe = best
    missing = [t for t in in_scope if t not in got]
    A("Reached ({}): {}.".format(len(got), ", ".join("{} ({})".format(lbl(t), tiers[t]) for t in got)))
    A("")
    if missing:
        A("Not reached at this site ({}):".format(len(missing)))
        A("")
        site = set().union(*(BIOMES[b][1] for b in combo))
        for t in missing:
            # the site conditions on the target's best everywhere-tree that this site lacks
            _, rec_all = reach(everything)
            lack = sorted({c for x in tree_steps(t, rec_all) for c in rec_all[x][3]
                           if needs(c) is not None and not needs(c) <= site})
            A("- {} ({}): needs {}".format(lbl(t), tiers[t], "; ".join(lack) or "?"))
        A("")
    blocks = collections.defaultdict(set)
    for t in got:
        for x in tree_steps(t, recipe):
            for c in recipe[x][3]:
                if foundation(c):
                    blocks[foundation(c)].add(lbl(x))
    A("Foundation blocks the cheapest trees at this site use ({}), by tier:".format(len(blocks)))
    A("")
    A("| Block | Tier | For |")
    A("|---|---|---|")
    for b in sorted(blocks, key=lambda b: (block_tier(b), b)):
        A("| {} | {} | {} |".format(b, TN[block_tier(b)], ", ".join(sorted(blocks[b]))))
    A("")
    other = collections.defaultdict(set)
    for t in got:
        for x in tree_steps(t, recipe):
            for c in recipe[x][3]:
                if not foundation(c) and needs(c) is None:
                    other[c].add(lbl(x))
    if other:
        A("Climate and time conditions in those trees (assumed solvable):")
        A("")
        for c in sorted(other):
            A("- {}: {}".format(c, ", ".join(sorted(other[c]))))
        A("")


def reach_with(site, extra):
    have, ch = set(leaves) | set(extra), True
    while ch:
        ch = False
        for r, rs in muts.items():
            if r not in have and any(a in have and b in have and all(ok(c, site) for c in cs) for a, b, ch_, cs in rs):
                have.add(r)
                ch = True
    return have


# bees bred elsewhere (by hand, e.g. in the Nether) and brought to the site: greedy
site0 = set().union(*(BIOMES[b][1] for b in best_of["single"][1]))
chosen, gains = [], []
while len(chosen) < 4:
    cur = reach_with(site0, chosen)
    n0 = sum(t in cur for t in in_scope)
    cand = [(sum(t in reach_with(site0, chosen + [c]) for t in in_scope), c) for c in species
            if c not in cur]
    if not cand:
        break
    n, c = max(cand, key=lambda x: (x[0], [-ord(ch) for ch in x[1][0]]))
    if n - n0 < 2:
        break
    chosen.append(c)
    gains.append(n)
imp = ["## Bringing bees in from outside", "",
       "The Overworld lock blocks the nether-biome mutations, and most of the GT trees go through them. The",
       "fix is to breed a few bees elsewhere (by hand, in the Nether) and bring them to the {} site."
       .format(" + ".join(best_of["single"][1])),
       "Best bees to bring in, in order (greedy):", "",
       "| Bring in | S/A bees reached |", "|---|---|",
       "| (nothing) | {} |".format(len(best_of["single"][2]))]
for i, c in enumerate(chosen):
    imp.append("| + {} | {} |".format(lbl(c), gains[i]))
if chosen:
    last = reach_with(site0, chosen)
    imp += ["", "Still out of reach with those: " + ", ".join(
        "{} ({})".format(lbl(t), tiers[t]) for t in in_scope if t not in last) + "."]
    ow = [b for b in BIOMES if BIOMES[b][0] == SITE_DIM]
    rows_ = []
    for k in (1, 2):
        for combo in itertools.combinations(ow, k):
            h = reach_with(set().union(*(BIOMES[b][1] for b in combo)), chosen)
            rows_.append((sum(t in h for t in in_scope), -k, combo, [t for t in in_scope if t not in h]))
    rows_.sort(key=lambda r: (-r[0], -r[1], r[2]))
    imp += ["", "With those bees brought in, the second biome starts to matter. Best sites:", "",
            "| Site | S/A bees reached | Still missing |", "|---|---|---|"]
    for n, _, combo, miss in rows_[:8]:
        imp.append("| {} | {} | {} |".format(" + ".join(combo), n, ", ".join(lbl(t) for t in miss)))
summ = ["## Summary", "", "| Setup | Site | S/A bees reached (of {}) |".format(len(in_scope)), "|---|---|---|"]
for kind in ("single", "pair"):
    b = best_of[kind]
    summ.append("| {} | {} | {} |".format(TITLE[kind].replace("Best ", "").capitalize(), " + ".join(b[1]), len(b[2])))
L[L.index("SUMMARY_PLACEHOLDER")] = "\n".join(summ + [""] + imp)
sys.stdout.reconfigure(encoding="utf-8")
print("\n".join(L))
print("in_scope={} late={}".format(len(in_scope), len(late)), file=sys.stderr)

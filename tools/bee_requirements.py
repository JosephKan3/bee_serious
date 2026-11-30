"""bee_requirements.py <srcdir>: every bee's flower, climate and mutation conditions, plus the
combined requirements of the breeding trees to every S- and A-tier bee. Output: docs/bee_requirements.md.

  bash tools/fetch_bee_sources.sh "$TMP/beesrc"    # + the flower sources, see FLOWER_SRC below
  python -I tools/bee_requirements.py "$TMP/beesrc" > docs/bee_requirements.md

Sources:
  - mutations and their special conditions: legacy/bee_mutations.dat (the in-game strings)
  - climate: legacy/bee_species.dat (in-game), the 18 hive species from the mod sources (BASE_CLIMATE)
  - flower: the mod sources (species template, else its branch, else the mod default "Flowers")
  - tiers: docs/bee_tierlist.csv
"""
import collections
import csv
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1]


def rd(*p):
    return open(os.path.join(SRC, *p), encoding="utf-8", errors="replace").read()


def strip_comments(s):
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    return re.sub(r"//[^\n]*", "", s)


def canon(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def blocks(src, header):
    hs = list(re.finditer(header, src, flags=re.M))
    for i, h in enumerate(hs):
        yield h, src[h.start():hs[i + 1].start() if i + 1 < len(hs) else len(src)]


# ------------------------------------------------------------------ flowers
# key -> what the bee needs next to its housing
FLOWER = {
    "VANILLA": "Flowers (any vanilla flower)",
    "SNOW": "Snow flowers (vanilla flowers)",
    "NETHER": "Nether Wart",
    "CACTI": "Cactus",
    "MUSHROOMS": "Mushrooms",
    "END": "Dragon Egg",
    "JUNGLE": "Jungle (vines or tall grass)",
    "WHEAT": "Wheat",
    "GOURD": "Gourd (pumpkin or melon stem)",
    "eb.WATER": "Lily Pad",
    "eb.SUGAR": "Sugar Cane",
    "eb.ROCK": "Rocks (any stone block)",
    "eb.BOOK": "Bookshelf",
    "eb.REDSTONE": "Redstone Torch",
    "eb.DEAD": "Dead Bush",
    "eb.WOOD": "Wood (any log)",
    "eb.LEAVES": "Leaves",
    "eb.SAPLING": "Sapling",
    "eb.FRUIT": "Fruit (a fruit-bearing leaf)",
    "eb.MYSTICAL": "Mystical Flower (Botania)",
    "eb.BEDROCK": "Bedrock",
    "gt.FLAMING": "Fire",
    "mb.Bookshelf": "Bookshelf",
    "mb.Thaumcraft": "Thaumcraft plant (Shimmerleaf/Cinderpearl/Vishroom)",
    "mb.AuraNode": "Aura Node (Thaumcraft)",
    "mb.Botania": "Botania flower",
    "mb.ArsMagica": "Ars Magica flower",
    "cp.SEA": "Water (sea)",
}


def fkey(expr):
    """the flower allele expression -> FLOWER key"""
    e = re.sub(r"\s+", "", expr)
    m = re.search(r'getFlowers\((\w+),"(\w+)"\)', e)
    if m:
        mod, n = m.groups()
        return {"EXTRABEES": "eb." + n.upper(), "GREGTECH": "gt." + n.upper()}.get(mod, n.upper())
    m = re.search(r"ExtraBeesFlowers\.(\w+)", e)
    if m:
        return "eb." + m.group(1)
    m = re.search(r"GTFlowers\.(\w+)", e)
    if m:
        return "gt." + m.group(1)
    m = re.search(r'getBaseAllele\("flowers(\w+)"', e)
    if m:
        return m.group(1).upper()
    m = re.search(r"Allele\.flower(\w+)", e)
    if m:
        return "mb." + m.group(1)
    m = re.search(r"Flowers\.(\w+)", e)
    if m:
        return m.group(1)
    return "?" + e


def last_flower(body):
    hits = re.findall(r"FLOWER_PROVIDER(?:\.ordinal\(\)\]\s*=|,)\s*([^;]+?)\)?;", body)
    return fkey(hits[-1]) if hits else None


def branch_flowers(src):
    out = {}
    for h, body in blocks(src, r"^\s{4}([A-Z][A-Z0-9_]*)\("):
        f = last_flower(body.split("getDefaultTemplate")[0])
        if f:
            out[h.group(1)] = f
    return out


flower = {}   # uid_key -> FLOWER key
fl = os.path.join("fl")
GTBR = branch_flowers(strip_comments(rd(fl, "GTBranchDefinition.java")))
for h, body in blocks(strip_comments(rd("gt", "GTBeeDefinition.java")),
                      r'^\s{4}([A-Za-z0-9_]+)\(GTBranchDefinition\.(\w+),\s*"([^"]+)"'):
    t = body.split("template ->")[1].split("dis ->")[0] if "template ->" in body else ""
    flower["gregtech.bee.species" + canon(h.group(1))] = last_flower(t) or GTBR.get(h.group(2), "VANILLA")
PPBR = branch_flowers(strip_comments(rd(fl, "GTPP_BranchDefinition.java")))
for h, body in blocks(strip_comments(rd("gt", "GTPP_BeeDefinition.java")),
                      r'^\s{4}([A-Z0-9_]+)\(GTPP_BranchDefinition\.(\w+),\s*"([^"]+)"'):
    flower["gtpp.bee.species" + canon(h.group(3))] = last_flower(body) or PPBR.get(h.group(2), "VANILLA")
FOBR = branch_flowers(strip_comments(rd(fl, "fo_branch.java")))
EBBR = branch_flowers(strip_comments(rd(fl, "eb_branch.java")))
BR = {"BeeBranchDefinition": FOBR, "ExtraBeeBranchDefinition": EBBR}
for h, body in blocks(strip_comments(rd("fo", "BeeDefinition.java")), r"^\s{4}([A-Z0-9_]+)\((\w+)\.(\w+)"):
    flower["forestry.species" + canon(h.group(1))] = last_flower(body) or BR.get(h.group(2), {}).get(h.group(3), "VANILLA")
for h, body in blocks(strip_comments(rd("eb", "ExtraBeeDefinition.java")), r"^\s{4}([A-Z0-9_]+)\((\w+)\.(\w+)"):
    flower["extrabees.species." + canon(h.group(1))] = (last_flower(body)
                                                       or BR.get(h.group(2), {}).get(h.group(3), "VANILLA"))
# MagicBees: species -> getTemplateX(); templates chain through other getTemplateY()
mbg = strip_comments(rd(fl, "mb_genome.java"))
tmpl = {}
for h, body in blocks(mbg, r"^\s{4}(?:public|private) static IAllele\[\] (\w+)\(\)"):
    base = re.search(r"IAllele\[\] genome = (\w+)\(\)", body)
    tmpl[h.group(1)] = (base.group(1) if base else None, last_flower(body))


def mb_flower(t):
    seen = 0
    while t and seen < 20:
        base, f = tmpl.get(t, (None, None))
        if f:
            return f
        t, seen = base, seen + 1
    return "VANILLA"


mbs = rd("mb", "BeeSpecies.java")
MB_UID = dict(re.findall(r'^\s{4}([A-Z0-9_]+)\(\s*"(\w+)"', mbs, flags=re.M))
for const, t in re.findall(r"(\w+)\.registerGenomeTemplate\(BeeGenomeManager\.(\w+)\(\)\)", mbs):
    flower["magicbees.species" + canon(MB_UID.get(const, const))] = mb_flower(t)
flower["computronics.speciesscummy"] = "cp.SEA"
_gd = strip_comments(rd("gd", "assets", "gendustry", "config", "bees_color.cfg")
                     + rd("gd", "assets", "gendustry", "config", "bees_patreon.cfg"))
for m in re.finditer(r"cfg (\w+) \{(?:(?!cfg \w+ \{\s*Dominant).)*?Base = \"([\w.]+)\"", _gd, flags=re.S):
    base = m.group(2)
    flower["gendustry.bee." + canon(m.group(1))] = ("forestry.species" + canon(base.split("species")[1]), )

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bee_graph import (CCOST, ccls, climate, cost, lbl, leaves, mods_of, muts, recipe, species,  # noqa: E402
                       steps, tree_species, uid_key)


def flower_of(sp):
    f = flower.get(uid_key(sp["uid"]))
    if isinstance(f, tuple):          # gendustry: copies a Forestry species' traits
        f = flower.get(f[0])
    return FLOWER.get(f, f or "?")


tiers = {}
for r in csv.DictReader(open(os.path.join(REPO, "docs", "bee_tierlist.csv"), encoding="utf-8-sig")):
    tiers[(r["Bee"], r["Mod"])] = r["Tier"]
def short(c):
    c = re.sub(r"^Requires (.*) as a foundation\.$", r"foundation: \1", c)
    c = re.sub(r"^Required Dimension (.*)$", r"dimension: \1", c)
    c = re.sub(r"^Required Biome (.*)$", r"biome: \1", c)
    c = re.sub(r"^Occurs within (?:a |biomes like: )(.*?)(?: biome)?\.?$", r"biome: \1", c)
    c = re.sub(r"^Requires (.*) temperature\.$", r"temperature: \1", c)
    c = re.sub(r"^Requires temperature between (.*)\.$", r"temperature: \1", c)
    c = re.sub(r"^Requires (.*) humidity\.$", r"humidity: \1", c)
    c = re.sub(r"^During the night\.$", "time: night", c)
    return c


TORD = {"S": 0, "A": 1, "B": 2, "C": 3, "D": 4, "F": 5}
L = []
A = L.append
A("# Bee requirements")
A("")
A("Generated by `tools/bee_requirements.py`. Three parts:")
A("")
A("1. [Requirements to reach every S- and A-tier bee](#1-requirements-to-reach-every-s--and-a-tier-bee):")
A("   everything the breeding trees need, combined (foundation blocks, dimensions, biomes, climates, flowers).")
A("2. [Breeding steps per S/A target](#2-breeding-steps-per-sa-target).")
A("3. [Every bee](#3-every-bee): its climate, its flower, and every mutation that makes it, with its conditions.")
A("")
A("**Sources:**")
A("")
A("- Mutations and their special conditions come from the in-game mutation list (`legacy/bee_mutations.dat`).")
A("- Climate comes from the in-game species list (`legacy/bee_species.dat`).")
A("- Flowers come from the mod sources (species template, else its branch, else the default \"Flowers\").")
A("- Tiers come from [bee_tierlist.md](bee_tierlist.md).")
A("")
A("**Trees:** each tree is the planner's cheapest one. A step costs 1, and a special condition costs much more")
A("(dimension > foundation > biome > climate > time), so the tree avoids conditions where it can. Other")
A("recipes exist; part 3 lists them all.")
A("")
A("**Shared names:** eleven names exist in two mods (Ruby, Lapis, Diamond, Emerald, Fluix, Certus, Amber,")
A("Sapphire, Unstable, Lime, Essentia). Those bees are tagged with their mod, and each mutation is assigned to")
A("the mod the source defines it in.")
A("")
A("**Climate:** mutation conditions (\"temperature: Icy\") are about the housing the mutation happens in. Each")
A("bee's own climate is what its housing must match to work, without tolerance genes or climate")
A("modules.")
A("")

targets = sorted([s for s in species if tiers.get(s) in ("S", "A")], key=lambda s: (TORD[tiers[s]], s[0]))
unreach = [t for t in targets if t not in cost]
allsp = set()
for t in targets:
    if t in cost:
        allsp |= tree_species(t)
need = collections.defaultdict(lambda: collections.defaultdict(set))  # class -> cond -> {targets}
step_of = collections.defaultdict(set)                                 # cond -> {result labels}
for t in targets:
    if t not in cost:
        continue
    for x in steps(t):
        for c in recipe[x][3]:
            k = ccls(c)
            need[k][short(c)].add(lbl(t))
            step_of[short(c)].add(lbl(x))

A("## 1. Requirements to reach every S- and A-tier bee")
A("")
A("{} targets ({} S, {} A). Their trees use {} species in all, {} of them hive species.".format(
    len(targets), sum(tiers[t] == "S" for t in targets), sum(tiers[t] == "A" for t in targets), len(allsp),
    len(allsp & leaves)))
if unreach:
    A("")
    A("Not reachable from the mutation list: " + ", ".join(lbl(t) for t in unreach) + ".")
A("")
A("### Special mutation conditions")
A("")
A("Each condition, the mutation step(s) in the trees that need it, and the targets whose tree goes through it.")
A("")
CNAME = {"foundation": "Foundation blocks (placed under the housing)", "dimension": "Dimensions",
         "biome": "Biomes", "climate": "Housing climate", "time": "Time of day", "unknown": "Other"}
for k in ("foundation", "dimension", "biome", "climate", "time", "unknown"):
    if not need[k]:
        continue
    A("#### " + CNAME[k] + " ({})".format(len(need[k])))
    A("")
    A("| Condition | Mutation step(s) | Targets that need it |")
    A("|---|---|---|")
    for c in sorted(need[k], key=lambda c: (-len(need[k][c]), c)):
        ts = sorted(need[k][c])
        A("| {} | {} | {} |".format(c.split(": ", 1)[-1], ", ".join(sorted(step_of[c])),
                                    ", ".join(ts) if len(ts) <= 12 else ", ".join(ts[:12]) + " +{} more".format(len(ts) - 12)))
    A("")

A("### Flowers")
A("")
A("Every species in the trees needs its flower near the housing to work (as the princess).")
A("")
A("| Flower | Species in the trees |")
A("|---|---|")
byf = collections.defaultdict(list)
for s in allsp:
    if s in species:
        byf[flower_of(species[s])].append(lbl(s))
for f in sorted(byf, key=lambda f: (-len(byf[f]), f)):
    A("| {} | {} |".format(f, ", ".join(sorted(byf[f]))))
A("")
A("### Climates")
A("")
A("Each species' own climate (temperature / humidity): its housing must match, or it needs tolerance genes.")
A("")
A("| Climate | Species in the trees |")
A("|---|---|")
byc = collections.defaultdict(list)
for s in allsp:
    byc[climate(s)].append(lbl(s))
for c in sorted(byc, key=lambda c: (-len(byc[c]), c)):
    A("| {} | {} |".format(c, ", ".join(sorted(byc[c]))))
A("")

A("## 2. Breeding steps per S/A target")
A("")
A("Cheapest tree, parents first. Conditions are in brackets; each step's chance is per attempt.")
A("")
for t in targets:
    if t not in cost:
        continue
    st = steps(t)
    conds = sorted({short(c) for x in st for c in recipe[x][3]})
    A("### {} ({}, {} tier)".format(t[0], t[1], tiers[t]))
    A("")
    A("Flower: {}. Climate: {}. {} steps. Needs: {}.".format(
        flower_of(species[t]), climate(t), len(st), "; ".join(conds) if conds else "no special conditions"))
    A("")
    for i, x in enumerate(st, 1):
        a, b, ch, cs = recipe[x]
        A("{}. {} + {} → **{}** ({:g}%){}".format(i, lbl(a), lbl(b), lbl(x), ch,
                                                  " [" + "; ".join(short(c) for c in cs) + "]" if cs else ""))
    A("")

A("## 3. Every bee")
A("")
A("| Bee | Mod | Tier | Climate | Flower | Mutations (parent + parent, chance, conditions) |")
A("|---|---|---|---|---|---|")
for s in sorted(species, key=lambda s: (s[0].lower(), s[1])):
    ms = muts.get(s, [])
    txt = "<br>".join("{} + {} {:g}%{}".format(lbl(a), lbl(b), ch, " [" + "; ".join(short(c) for c in cs) + "]"
                                               if cs else "") for a, b, ch, cs in ms)
    if not ms:
        txt = "hive species (no mutation)" if s in leaves else "—"
    A("| {} | {} | {} | {} | {} | {} |".format(s[0], s[1], tiers.get(s, "?"), climate(s),
                                              flower_of(species[s]), txt))
A("")
sys.stdout.reconfigure(encoding="utf-8")
print("\n".join(L))
print("species={} targets={} unreachable={} tree species={} unknown flowers={}".format(
    len(species), len(targets), len(unreach), len(allsp),
    sorted({flower_of(v) for v in species.values() if flower_of(v) not in FLOWER.values()})), file=sys.stderr)

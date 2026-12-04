"""bee_graph.py: the bee species and mutation graph, with same-named bees from two mods kept apart.

Species are (name, mod). Mutations come from the in-game list (legacy/bee_mutations.dat), which names
species only; SHARED says which mod each mutation of a shared name belongs to (read from the sources).
cost/recipe is the breeding planner's cheapest tree (1 per step + special-condition costs).
"""
import collections
import os
import re

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def canon(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


# ------------------------------------------------------------- species list
BASE_UIDS = {
    "Forest": "forestry.speciesForest", "Meadows": "forestry.speciesMeadows",
    "Modest": "forestry.speciesModest", "Tropical": "forestry.speciesTropical",
    "Wintry": "forestry.speciesWintry", "Marshy": "forestry.speciesMarshy",
    "Steadfast": "forestry.speciesSteadfast", "Valiant": "forestry.speciesValiant",
    "Monastic": "forestry.speciesMonastic", "Ender": "forestry.speciesEnded",
    "Rocky": "extrabees.species.rock", "Embittered": "extrabees.species.basalt",
    "Attuned": "magicbees.speciesAttuned", "Sorcerous": "magicbees.speciesSorcerous",
    "Unusual": "magicbees.speciesUnusual", "Infernal": "magicbees.speciesInfernal",
    "Oblivion": "magicbees.speciesOblivion", "Botanic": "magicbees.speciesBotBotanic",
}
BASE_CLIMATE = {  # read from the mod sources (setTemperature/setHumidity, MagicBees constructors)
    "Forest": ("Normal", "Normal"), "Meadows": ("Normal", "Normal"), "Modest": ("Hot", "Arid"),
    "Tropical": ("Warm", "Damp"), "Wintry": ("Icy", "Normal"), "Marshy": ("Normal", "Damp"),
    "Steadfast": ("Normal", "Normal"), "Valiant": ("Normal", "Normal"), "Monastic": ("Normal", "Normal"),
    "Ender": ("Cold", "Normal"), "Rocky": ("Normal", "Normal"), "Embittered": ("Hellish", "Arid"),
    "Attuned": ("Normal", "Normal"), "Sorcerous": ("Hot", "Arid"), "Unusual": ("Normal", "Normal"),
    "Infernal": ("Hellish", "Arid"), "Oblivion": ("Cold", "Normal"), "Botanic": ("Normal", "Normal"),
}
MODPFX = [("gregtech.", "GT"), ("gtpp.", "GT++"), ("forestry.", "Forestry"), ("extrabees.", "ExtraBees"),
          ("magicbees.", "MagicBees"), ("gendustry.", "Gendustry"), ("computronics.", "Computronics")]


def uid_key(uid):
    head, _, tail = uid.rpartition(".")
    if uid.startswith("extrabees.species."):
        return "extrabees.species." + canon(tail)
    m = re.match(r"(gregtech\.bee\.species|gtpp\.bee\.species|forestry\.species|magicbees\.species|"
                 r"computronics\.species)(.*)", uid)
    if m:
        return m.group(1) + canon(m.group(2))
    if uid.startswith("gendustry.bee."):
        return "gendustry.bee." + canon(tail)
    return uid


species = {}  # (name, mod) -> dict
for h, t, n, u in re.findall(r'\{humidity="(\w+)",temperature="(\w+)",name="([^"]+)",uid="([^"]+)"\}',
                             open(os.path.join(REPO, "legacy", "bee_species.dat"), encoding="utf-8").read()):
    mod = next(m for p, m in MODPFX if u.startswith(p))
    species[(n, mod)] = dict(uid=u, temp=t, hum=h)
for n, u in BASE_UIDS.items():
    mod = next(m for p, m in MODPFX if u.startswith(p))
    t, h = BASE_CLIMATE[n]
    species.setdefault((n, mod), dict(uid=u, temp=t, hum=h))


mods_of = collections.defaultdict(list)
for n, m in species:
    mods_of[n].append(m)

# ------------------------------------------------------------- mutations
# The in-game list names species only. 11 names exist in two mods; which mutation makes which was
# read from the sources (GT's versions are the ones with a block foundation).
SHARED = {
    ("Ruby", frozenset({"Redstone", "Diamond"})): "GT", ("Ruby", frozenset({"Modest", "Lapis"})): "ExtraBees",
    ("Lapis", frozenset({"Demonic", "Imperial"})): "GT", ("Lapis", frozenset({"Imperial", "Resilient"})): "ExtraBees",
    ("Diamond", frozenset({"Certus", "Coal"})): "GT", ("Diamond", frozenset({"Cultivated", "Lapis"})): "ExtraBees",
    ("Emerald", frozenset({"Olivine", "Diamond"})): "GT", ("Emerald", frozenset({"Forest", "Lapis"})): "ExtraBees",
    ("Fluix", frozenset({"Redstone", "Lapis"})): "GT", ("Fluix", frozenset({"Certus", "Skystone"})): "MagicBees",
    ("Certus", frozenset({"Hermitic", "Lapis"})): "GT", ("Certus", frozenset({"Silicon", "Skystone"})): "MagicBees",
    ("Amber", frozenset({"Thaumium Dust", "Sticky Resin"})): "GT", ("Amber", frozenset({"Maroon", "Saffron"})): "ExtraBees",
    ("Sapphire", frozenset({"Certus", "Lapis"})): "GT", ("Sapphire", frozenset({"Water", "Lapis"})): "ExtraBees",
    ("Unstable", frozenset({"Diamond", "Iron"})): "GT", ("Unstable", frozenset({"Prehistoric", "Resilient"})): "ExtraBees",
    ("Lime", frozenset({"White", "Green"})): "Gendustry", ("Lime", frozenset({"Natural", "Bleached"})): "ExtraBees",
    ("Essentia", frozenset({"Shadow Metal", "Wither"})): "GT", ("Essentia", frozenset({"Ordered", "Chaotic"})): "MagicBees",
}


def node(name, mod_hint=None):
    ms = mods_of.get(name, [])
    if len(ms) <= 1:
        return (name, ms[0] if ms else "?")
    if mod_hint in ms:
        return (name, mod_hint)
    return (name, "GT" if "GT" in ms else ms[0])


CCOST = {"dimension": 10000, "foundation": 1000, "biome": 500, "climate": 300, "time": 100, "unknown": 300}


def ccls(c):
    s = c.lower()
    if "dimension" in s:
        return "dimension"
    if "foundation" in s:
        return "foundation"
    if "biome" in s:
        return "biome"
    if "temperature" in s or "humidity" in s:
        return "climate"
    if any(w in s for w in ("during", "between", "night", "moon")):
        return "time"
    return "unknown"


muts = collections.defaultdict(list)   # result node -> [(p1 node, p2 node, chance, [conds])]
raw = open(os.path.join(REPO, "legacy", "bee_mutations.dat"), encoding="utf-8").read()
for cond, res, a2, a1, ch in re.findall(
        r'\{specialConditions=\{([^}]*)\},result="([^"]+)",allele2="([^"]+)",allele1="([^"]+)",chance=([\d.]+)\}', raw):
    conds = re.findall(r'"([^"]*)"', cond)
    rmod = SHARED.get((res, frozenset({a1, a2})))
    rn = node(res, rmod)
    muts[rn].append((node(a1, rn[1]), node(a2, rn[1]), float(ch), conds))

# cheapest tree (same costs as the breeding planner: 1 per step + condition costs)
parents = {p for rs in muts.values() for a, b, _, _ in rs for p in (a, b)}
leaves = {s for s in species if s not in muts}
cost, recipe = {s: 0 for s in leaves}, {}
changed = True
while changed:
    changed = False
    for res, rs in muts.items():
        for a, b, ch, conds in rs:
            if a in cost and b in cost:
                c = 1 + sum(CCOST[ccls(x)] for x in conds) + cost[a] + cost[b] - ch * 1e-4
                if res not in cost or c < cost[res] - 1e-9:
                    cost[res], recipe[res] = c, (a, b, ch, conds)
                    changed = True


def steps(target):
    """the mutation steps of target's cheapest tree, parents before children"""
    out, seen = [], set()

    def go(x):
        if x in seen or x not in recipe:
            return
        seen.add(x)
        a, b, _, _ = recipe[x]
        go(a)
        go(b)
        out.append(x)
    go(target)
    return out


def tree_species(target):
    s, st = set(), [target]
    while st:
        x = st.pop()
        if x in s:
            continue
        s.add(x)
        if x in recipe:
            st.extend(recipe[x][:2])
    return s


def lbl(sp):
    n, m = sp
    return "{} ({})".format(n, m) if len(mods_of.get(n, [])) > 1 else n


def climate(sp):
    d = species.get(sp)
    return "{} / {}".format(d["temp"], d["hum"]) if d else "?"


def short(c):
    """a mutation condition from bee_mutations.dat in the docs' short form ("temperature: Icy")"""
    c = re.sub(r"^Requires (.*) as a foundation\.$", r"foundation: \1", c)
    c = re.sub(r"^Required Dimension (.*)$", r"dimension: \1", c)
    c = re.sub(r"^Required Biome (.*)$", r"biome: \1", c)
    c = re.sub(r"^Occurs within (?:a |biomes like: )(.*?)(?: biome)?\.?$", r"biome: \1", c)
    c = re.sub(r"^Requires (.*) temperature\.$", r"temperature: \1", c)
    c = re.sub(r"^Requires temperature between (.*)\.$", r"temperature: \1", c)
    c = re.sub(r"^Requires (.*) humidity\.$", r"humidity: \1", c)
    c = re.sub(r"^During the night\.$", "time: night", c)
    return c

"""bee_tree.py: the whole GTNH breeding tree (every bee's cheapest recipe) as a doc and a page.

    python -I -X utf8 tools/bee_tree.py

Writes docs/bee_breeding_tree.md (every bee by layer: princess x drone, chance, alveary, conditions),
docs/bee_traits.md (every bee's base traits: its default genome) and docs/bee_tree.html (the interactive map:
pick a bee, see its full ancestry, breeding order and traits; filter the map by trait).
Base traits are tools/bee_traits.json (tools/bee_traits.py reads them out of the mod jars).
Recipes are bee_graph's cheapest tree (the planner's costs); alveary builds are tools/alveary.py,
Plains pen. Tiers come from docs/bee_tierlist.md, so regenerate that first.
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from alveary import HUMS, TEMPS, build  # noqa: E402
from bee_graph import REPO, lbl, muts, recipe, short, species, steps  # noqa: E402


def band_range(cond, order):
    v = cond.split(": ", 1)[1]
    lo, _, hi = v.partition(" and ")
    i, j = order.index(lo), order.index(hi or lo)
    return order[min(i, j):max(i, j) + 1]


def nearest(want, have, order):
    return min(want, key=lambda b: (abs(order.index(b) - order.index(have)), order.index(b)))


# ------------------------------------------------------------ tiers from the tier list
tier = {}
cur = None
for line in open(os.path.join(REPO, "docs", "bee_tierlist.md"), encoding="utf-8"):
    m = re.match(r"## (\w) tier", line)
    if m:
        cur = m.group(1)
        continue
    c = [x.strip() for x in line.split("|")]
    if cur and len(c) > 6 and c[1] != "Bee" and not c[1].startswith("-"):
        name = c[1].replace("📜", "").strip()
        tier[(name, c[2])] = dict(tier=cur, product=c[3], why=c[5])

# ------------------------------------------------------------ base traits (tools/bee_traits.json)
def _tol_key(v):
    if v == "None":
        return (0, 0, 0)
    kind, n = v.rsplit(" ", 1)
    up, down = (int(n) if kind in ("Up", "Both") else 0), (int(n) if kind in ("Down", "Both") else 0)
    return (max(up, down), up + down, -up)


# (json key, label, value order: a list = ordered low to high, "tol" = tolerance, "bool", None = alphabetical)
TRAITS = [
    ("SPEED", "Speed", ["Slowest", "Slower", "Slow", "Normal", "Fast", "Faster", "Fastest", "Blinding"]),
    ("LIFESPAN", "Lifespan", ["Shortest", "Shorter", "Short", "Shortened", "Normal", "Elongated", "Long", "Longer",
                              "Longest", "Super Life"]),
    ("FERTILITY", "Fertility", ["Low", "Normal", "High", "Maximum"]),
    ("FLOWERING", "Flowering", ["Slowest", "Slower", "Slow", "Average", "Fast", "Faster", "Fastest", "Maximum"]),
    ("TERRITORY", "Territory", ["Average", "Large", "Larger", "Largest"]),
    ("TEMPERATURE_TOLERANCE", "Temp tolerance", "tol"),
    ("HUMIDITY_TOLERANCE", "Humidity tolerance", "tol"),
    ("NOCTURNAL", "Nocturnal", "bool"),
    ("TOLERANT_FLYER", "Rain (tolerant flyer)", "bool"),
    ("CAVE_DWELLING", "Cave dwelling", "bool"),
    ("FLOWER_PROVIDER", "Flowers", None),
    ("EFFECT", "Effect", None),
]
FERT_N = {"Low": 1, "Normal": 2, "High": 3, "Maximum": 4}


def trait_value(k, v):
    if isinstance(v, bool):
        return "Yes" if v else "No"
    v = {"Norm": "Normal"}.get(v, v) if k == "SPEED" else v
    return re.sub(r"^Flower ", "", v) if k == "FLOWER_PROVIDER" else v


rawtraits = json.load(open(os.path.join(REPO, "tools", "bee_traits.json"), encoding="utf-8"))
traits = {sp: {k: trait_value(k, rawtraits[d["uid"]][k]) for k, _, _ in TRAITS}
          for sp, d in species.items() if d.get("uid") in rawtraits}
VALS = []  # per trait, its values in display order
for k, _, how in TRAITS:
    seen = {t[k] for t in traits.values()}
    if isinstance(how, list):
        extra = sorted(seen - set(how))
        assert not extra, (k, extra)
        VALS.append([v for v in how if v in seen])
    elif how == "tol":
        VALS.append(sorted(seen, key=_tol_key))
    elif how == "bool":
        VALS.append(["Yes", "No"])
    else:
        VALS.append(sorted(seen, key=lambda v: (v != "None", v.lower())))
missing = [sp for sp in species if sp not in traits]
if missing:
    print("no traits for", missing, file=sys.stderr)

# ------------------------------------------------------------ layers (longest path from the bases)
layer = {}


def depth(sp):
    if sp not in layer:
        layer[sp] = 0 if sp not in recipe else 1 + max(depth(recipe[sp][0]), depth(recipe[sp][1]))
    return layer[sp]


for sp in species:
    depth(sp)


def key(sp):
    return "{}|{}".format(*sp)


def mutation(sp):
    """(princess, drone, chance, alveary T/H, build, tolerance note, other conditions) or None"""
    if sp not in recipe:
        return None
    a, b, ch, conds = recipe[sp]
    conds = [short(c) for c in conds]
    pt, ph = species[a]["temp"], species[a]["hum"]
    t, h, rest = pt, ph, []
    for c in conds:
        if c.startswith("temperature: "):
            t = nearest(band_range(c, TEMPS), pt, TEMPS)
        elif c.startswith("humidity: "):
            h = nearest(band_range(c, HUMS), ph, HUMS)
        else:
            rest.append(c)
    dt, dh = TEMPS.index(t) - TEMPS.index(pt), HUMS.index(h) - HUMS.index(ph)
    tol = []
    if dt:
        tol.append("temp {} {}".format("up" if dt > 0 else "down", abs(dt)))
    if dh:
        tol.append("humidity {} {}".format("up" if dh > 0 else "down", abs(dh)))
    return a, b, ch, t, h, build(t, h), ", ".join(tol), rest


# ------------------------------------------------------------ data for the page
order = sorted(species, key=lambda s: (layer[s], s[0].lower(), s[1]))
idx = {sp: i for i, sp in enumerate(order)}
nodes = []
for sp in order:
    d = species[sp]
    t = tier.get(sp, {})
    m = mutation(sp)
    rec = None
    if m:
        a, b, ch, mt, mh, bld, tol, rest = m
        rec = dict(p=key(a), d=key(b), ch=ch, t=mt, h=mh, build=bld, tol=tol, cond=rest)
    nodes.append(dict(
        id=key(sp), name=sp[0], mod=sp[1], label=lbl(sp), layer=layer[sp],
        tier=t.get("tier", "?"), product=t.get("product", "?"), why=t.get("why", ""),
        temp=d["temp"], hum=d["hum"], work=build(d["temp"], d["hum"]),
        alt=max(0, len(muts.get(sp, [])) - 1), rec=rec,
    ))


def compact(n):
    """one array per bee for the page (keeps the embedded data small); the page unpacks it"""
    r = n["rec"]
    return [n["name"], n["mod"], n["label"] if n["label"] != n["name"] else 0, n["layer"], n["tier"],
            n["product"], n["why"], n["temp"], n["hum"], n["work"], n["alt"],
            [idx[tuple(r["p"].split("|"))], idx[tuple(r["d"].split("|"))], r["ch"], r["t"], r["h"], r["build"],
             r["tol"], r["cond"]] if r else 0,
            [VALS[i].index(traits[(n["name"], n["mod"])][k]) for i, (k, _, _) in enumerate(TRAITS)]
            if (n["name"], n["mod"]) in traits else 0,
            # every recipe's parents, flat [p, d, p, d, ...] (the page marks a bee reachable when any pair is owned)
            [idx[x] for m in muts.get((n["name"], n["mod"]), []) for x in m[:2] if m[0] in idx and m[1] in idx]]


# ------------------------------------------------------------ the doc
L = ["# GTNH bee breeding tree", "",
     "Every bee (441) with its cheapest recipe, by layer. Generated by `tools/bee_tree.py` from the same graph as",
     "the tier list (`tools/bee_graph.py`: the planner's cheapest tree, special conditions cost more than steps).",
     "Layer 0 is the 18 base species; a bee's layer is one more than its deepest parent. The interactive map",
     "is `docs/bee_tree.html` (pick a bee to see its full ancestry and the order to breed it).", "",
     "**♀** is the princess (allele 1), the other parent the drone. **Alveary** is the climate the mutation runs in",
     "and the cheapest Plains build for it (`tools/alveary.py`); *tolerance* is what the princess needs to work",
     "there. **+N** = N other recipes exist (see `docs/bee_requirements.md`).", ""]
maxl = max(layer.values())
for lv in range(maxl + 1):
    row = [n for n in nodes if n["layer"] == lv]
    L += ["## Layer {} ({} bees)".format(lv, len(row)), ""]
    if lv == 0:
        L += ["| Bee | Mod | Tier | Climate | Works in (alveary) |", "|---|---|---|---|---|"]
        for n in row:
            L.append("| {} | {} | {} | {}/{} | {} |".format(n["name"], n["mod"], n["tier"], n["temp"], n["hum"],
                                                          n["work"]))
    else:
        L += ["| Bee | Mod | Tier | Recipe | Alveary | Also needs |", "|---|---|---|---|---|---|"]
        for n in row:
            r = n["rec"]
            name = lambda i: lbl(tuple(i.split("|")))  # noqa: E731
            alv = "{}/{}: {}".format(r["t"], r["h"], r["build"]) + ("; tolerance " + r["tol"] if r["tol"] else "")
            L.append("| {} | {} | {} | {} ♀ × {} {:g}%{} | {} | {} |".format(
                n["name"], n["mod"], n["tier"], name(r["p"]), name(r["d"]), r["ch"],
                " (+{})".format(n["alt"]) if n["alt"] else "", alv, ", ".join(r["cond"])))
    L.append("")
open(os.path.join(REPO, "docs", "bee_breeding_tree.md"), "w", encoding="utf-8", newline="\n").write("\n".join(L))

# ------------------------------------------------------------ the traits doc
T = ["# GTNH bee base traits", "",
     "Every bee's default genome (what a pure bee of the species has, before any breeding), read out of the mod jars",
     "by `tools/bee_traits.py` (`tools/bee_traits.json`); this table is generated by `tools/bee_tree.py`. The",
     "interactive map (`docs/bee_tree.html`) filters by any of these. Fertility is drones per princess cycle",
     "(Low 1, Normal 2, High 3, Maximum 4). Tolerance is how far from its own climate the bee still works.", "",
     "| Bee | Mod | " + " | ".join(lb for _, lb, _ in TRAITS) + " |", "|---" * (len(TRAITS) + 2) + "|"]
for sp in sorted(traits, key=lambda s: (s[0].lower(), s[1])):
    t = traits[sp]
    cells = []
    for k, _, how in TRAITS:
        v = t[k]
        if how == "bool":
            v = "✓" if v == "Yes" else ""
        elif k == "FERTILITY":
            v = "{} ({})".format(v, FERT_N[v])
        elif v == "None":
            v = "–"
        cells.append(v)
    T.append("| {} | {} | {} |".format(lbl(sp), sp[1], " | ".join(cells)))
T.append("")
open(os.path.join(REPO, "docs", "bee_traits.md"), "w", encoding="utf-8", newline="\n").write("\n".join(T))

# ------------------------------------------------------------ the page
tpl = open(os.path.join(REPO, "tools", "bee_tree_page.html"), encoding="utf-8").read()
data = json.dumps([compact(n) for n in nodes], ensure_ascii=False, separators=(",", ":"))
open(os.path.join(REPO, "docs", "bee_tree.html"), "w", encoding="utf-8", newline="\n").write(
    tpl.replace("/*DATA*/[]", data).replace("/*TRAITS*/[]", json.dumps(
        [[k, lb, VALS[i], "ord" if isinstance(how, list) else how or "set"] for i, (k, lb, how) in enumerate(TRAITS)],
        ensure_ascii=False, separators=(",", ":"))))
print("bees={} layers={} data={}KB".format(len(nodes), maxl + 1, len(data) // 1024), file=sys.stderr)

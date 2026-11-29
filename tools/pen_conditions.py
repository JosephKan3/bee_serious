"""How far can the robot climb the mutation tree on its own, per pen setup?

usage: python -X utf8 -I tools/pen_conditions.py [--apiaries N]

Reads legacy/bee_mutations.dat (538 mutations + special conditions),
legacy/bee_species.dat (climate per species) and legacy/bee_templates.dat
(tolerances), starts from the species in the test pen, and computes the
closure of reachable species for each candidate setup:

  - a mutation counts only if every special condition is met by the setup:
    climate (temperature / humidity), biome type, foundation block (one per
    apiary), a running GT machine (Machinist); moon / day / night conditions
    count as met (they recur on their own); calendar dates and other
    dimensions count as NOT met (need the user / another place)
  - the princess parent and the result must be able to WORK in the pen's
    climate (their climate, widened by their template tolerance if known):
    a queen that can't work never breeds, a result that can't work can't be
    banked

Then it ranks single foundation blocks and extra base (hive) species by how
many more species they unlock. Approximate by design (see the notes printed
at the end); docs/pen_conditions.md is the write-up.
"""
import itertools, re, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPS = ["Icy", "Cold", "Normal", "Warm", "Hot", "Hellish"]
HUMS = ["Arid", "Normal", "Damp"]

# species in the test pen today (2026-11-29): the bank + the Rocky donor
PEN = {"Forest", "Meadows", "Common", "Cultivated", "Diligent", "Unweary", "Industrious", "Noble",
       "Majestic", "Imperial", "Machinist", "Enderium", "Rocky"}

# hive species are missing from bee_species.dat: Forestry / ExtraBees defaults
HIVE_CLIMATE = {
    "Forest": ("Normal", "Normal"), "Meadows": ("Normal", "Normal"), "Common": ("Normal", "Normal"),
    "Cultivated": ("Normal", "Normal"), "Modest": ("Warm", "Arid"), "Tropical": ("Warm", "Damp"),
    "Wintry": ("Icy", "Normal"), "Marshy": ("Normal", "Damp"), "Rocky": ("Normal", "Normal"),
    "Ended": ("Cold", "Normal"), "Steadfast": ("Normal", "Normal"), "Valiant": ("Normal", "Normal"),
    "Water": ("Normal", "Damp"), "Embittered": ("Hellish", "Arid"), "Unusual": ("Normal", "Normal"),
    "Mystical": ("Normal", "Normal"), "Sorcerous": ("Normal", "Normal"), "Attuned": ("Normal", "Normal"),
}

# candidate pen biomes: (temperature, humidity, biome tags)
BIOMES = {
    "Forest (today)": ("Normal", "Normal", {"forest"}),
    "Plains": ("Normal", "Normal", {"plains"}),
    "Magical Forest (Thaumcraft)": ("Normal", "Normal", {"magical", "forest", "magical forest"}),
    "River": ("Normal", "Normal", {"river", "wet"}),
    "Ocean": ("Normal", "Normal", {"ocean", "wet"}),
    "Swamp": ("Normal", "Damp", {"swamp", "wet"}),
    "Extreme Hills": ("Cold", "Normal", {"mountain"}),
    "Taiga": ("Cold", "Normal", {"forest", "cold"}),
    "Ice Plains": ("Icy", "Normal", {"snowy", "cold", "plains"}),
    "Jungle": ("Warm", "Damp", {"jungle", "hot", "wet", "forest"}),
    "Savanna": ("Warm", "Arid", {"savanna", "hot", "plains"}),
    "Desert": ("Hot", "Arid", {"hot", "sandy"}),
    "Nether (Hell)": ("Hellish", "Arid", {"nether", "hot"}),
    "The End": ("Cold", "Arid", {"end", "end biome"}),
}


def load():
    s = open(os.path.join(ROOT, "legacy", "bee_mutations.dat"), encoding="utf-8").read()
    muts = []
    for conds, res, d, p, ch in re.findall(
            r'\{specialConditions=\{(.*?)\},result="(.*?)",allele2="(.*?)",allele1="(.*?)",chance=([\d.]+)\}', s):
        muts.append({"p": p, "d": d, "r": res, "chance": float(ch), "conds": re.findall(r'"(.*?)"', conds)})
    sp = open(os.path.join(ROOT, "legacy", "bee_species.dat"), encoding="utf-8").read()
    climate = dict(HIVE_CLIMATE)
    for e in re.findall(r'\{([^{}]*)\}', sp):
        n = re.search(r'name="(.*?)"', e)
        t = re.search(r'temperature="(\w+)"', e)
        h = re.search(r'humidity="(\w+)"', e)
        if n and t and h:
            climate.setdefault(n.group(1), (t.group(1), h.group(1)))
    tpl = open(os.path.join(ROOT, "legacy", "bee_templates.dat"), encoding="utf-8").read()
    tol = {}
    for key, traits in re.findall(r'\["(.*?)"\]=\{kind="\w+",source="\w+",traits=\{(.*?)\}\}', tpl):
        tt = re.search(r'temperatureTolerance="(\w+?)(\d)"', traits)
        ht = re.search(r'humidityTolerance="(\w+?)(\d)"', traits)
        tol[key] = (tt.groups() if tt else None, ht.groups() if ht else None)
    return muts, climate, tol


def widen(base, scale, t):
    i = scale.index(base) if base in scale else scale.index("Normal")
    lo = hi = i
    if t:
        kind, n = t[0].lower(), int(t[1])
        if kind in ("both", "up"): hi = min(len(scale) - 1, i + n)
        if kind in ("both", "down"): lo = max(0, i - n)
    return lo, hi


def canWork(sp, temp, hum, climate, tol):
    c = climate.get(sp, ("Normal", "Normal"))
    tt, ht = tol.get(sp.upper().replace(" ", "_"), (None, None))
    lo, hi = widen(c[0], TEMPS, tt)
    hlo, hhi = widen(c[1], HUMS, ht)
    return lo <= TEMPS.index(temp) <= hi and hlo <= HUMS.index(hum) <= hhi


def condOK(c, setup):
    temp, hum, tags, found, gt = setup
    cl = c.lower()
    if c.startswith("Requires") and "foundation" in c:
        return c[len("Requires "):-len(" as a foundation.")] in found
    m = re.match(r"Requires (\w+) temperature", c)
    if m: return temp == m.group(1)
    m = re.match(r"Requires temperature between (\w+) and (\w+)", c)
    if m: return TEMPS.index(m.group(1)) <= TEMPS.index(temp) <= TEMPS.index(m.group(2))
    m = re.match(r"Requires (\w+) humidity", c)
    if m: return hum == m.group(1)
    m = re.match(r"Occurs within a (.+) biome", c)
    if m: return m.group(1).lower() in tags
    m = re.match(r"Occurs within biomes like: \[(.*)\]", c)
    if m: return all(x.strip().lower() in tags for x in m.group(1).split(","))
    m = re.match(r"Required Biome (.+)", c)
    if m: return m.group(1).lower() in tags
    if "GT Machine" in c: return gt
    if "Dimension" in c: return False
    if c.startswith("Occurs between") and re.search(r"(January|February|March|April|May|June|July|August|"
                                                    r"September|October|November|December)", c):
        return False  # a calendar window: only part of the year
    return True  # moon / day / night / flavor text


def closure(muts, setup, start, climate, tol, climates=None):
    """climates: optional list of extra (temp, hum) apiary climates (Alveary
    climate parts / Industrial Apiary upgrades): a mutation may run in ANY of
    them (or the biome's own); the princess parent and the result must work
    in that apiary's climate. The result is assumed bankable once it exists
    (kept in a matching apiary)."""
    temp, hum, tags, found, gt = setup
    options = [(temp, hum)] + list(climates or [])
    have = set(start)
    changed = True
    while changed:
        changed = False
        for m in muts:
            if m["r"] in have or m["p"] not in have or m["d"] not in have: continue
            for t, h in options:
                st = (t, h, tags, found, gt)
                if all(condOK(c, st) for c in m["conds"]) and canWork(m["p"], t, h, climate, tol)                         and canWork(m["r"], t, h, climate, tol):
                    have.add(m["r"]); changed = True
                    break
    return have


def main():
    apiaries = int(sys.argv[sys.argv.index("--apiaries") + 1]) if "--apiaries" in sys.argv else 4
    muts, climate, tol = load()
    founds = sorted({c[len("Requires "):-len(" as a foundation.")] for m in muts for c in m["conds"]
                     if c.startswith("Requires") and "foundation" in c})
    leaves = sorted({x for m in muts for x in (m["p"], m["d"])} - {m["r"] for m in muts})
    print(f"{len(muts)} mutations, {len(founds)} foundation blocks, {len(leaves)} base species; pen starts with {len(PEN)}")
    print(f"\n== reach per biome (GT machine under one apiary, no other foundation)")
    rows = []
    for name, (t, h, tags) in BIOMES.items():
        r = closure(muts, (t, h, tags, set(), True), PEN, climate, tol)
        rows.append((len(r), name, t, h, r))
    rows.sort(key=lambda x: -x[0])
    for n, name, t, h, _ in rows:
        print(f"  {n:4d} species  {name:30s} {t}/{h}")
    best = rows[0]
    bt, bh, btags = BIOMES[best[1]]
    print(f"\n== foundations in '{best[1]}' (each alone, + species unlocked)")
    base = closure(muts, (bt, bh, btags, set(), True), PEN, climate, tol)
    gains = []
    for f in founds:
        r = closure(muts, (bt, bh, btags, {f}, True), PEN, climate, tol)
        if len(r) > len(base): gains.append((len(r) - len(base), f, sorted(r - base)))
    gains.sort(key=lambda x: -x[0])
    for g, f, new in gains[:25]:
        print(f"  +{g:3d}  {f:40s} {', '.join(new[:8])}{' ...' if len(new) > 8 else ''}")
    # greedy pick of (apiaries - 1) foundations (one apiary keeps the GT machine)
    chosen = set()
    for _ in range(max(0, apiaries - 1)):
        cur = closure(muts, (bt, bh, btags, chosen, True), PEN, climate, tol)
        bestf, bestn = None, len(cur)
        for f in founds:
            if f in chosen: continue
            n = len(closure(muts, (bt, bh, btags, chosen | {f}, True), PEN, climate, tol))
            if n > bestn: bestf, bestn = f, n
        if not bestf: break
        chosen.add(bestf)
        print(f"  greedy pick {len(chosen)}: {bestf} -> {bestn} species")
    final = closure(muts, (bt, bh, btags, chosen, True), PEN, climate, tol)
    print(f"\n== extra BASE species (one-time hive bees) in '{best[1]}' with those foundations")
    lg = []
    for l in leaves:
        if l in PEN: continue
        r = closure(muts, (bt, bh, btags, chosen, True), PEN | {l}, climate, tol)
        if len(r) > len(final): lg.append((len(r) - len(final), l))
    lg.sort(key=lambda x: -x[0])
    print("  " + ", ".join(f"{l} +{g}" for g, l in lg[:20]))
    # per-apiary CLIMATE CONTROL: greedy pick of extra apiary climates
    print(f"\n== per-apiary climate control in '{best[1]}' (+ those foundations)")
    allc = [(t, h) for t in TEMPS for h in HUMS if (t, h) != (bt, bh)]
    up = closure(muts, (bt, bh, btags, chosen, True), PEN, climate, tol, allc)
    print(f"  upper bound, every climate available: {len(up)} species")
    picked = []
    for _ in range(4):
        cur = len(closure(muts, (bt, bh, btags, chosen, True), PEN, climate, tol, picked))
        bc, bn = None, cur
        for c in allc:
            if c in picked: continue
            n = len(closure(muts, (bt, bh, btags, chosen, True), PEN, climate, tol, picked + [c]))
            if n > bn: bc, bn = c, n
        if not bc: break
        picked.append(bc)
        print(f"  climate apiary {len(picked)}: {bc[0]}/{bc[1]} -> {bn} species")
    lg2 = []
    for l in leaves:
        if l in PEN: continue
        r = closure(muts, (bt, bh, btags, chosen, True), PEN | {l}, climate, tol, picked)
        lg2.append((len(r), l))
    lg2.sort(key=lambda x: -x[0])
    print("  + one extra base species: " + ", ".join(f"{l} {n}" for n, l in lg2[:10]))
    allLeaves = closure(muts, (bt, bh, btags, chosen, True), PEN | set(leaves), climate, tol, picked)
    print(f"  + ALL base species: {len(allLeaves)}; + all climates too: "
          f"{len(closure(muts, (bt, bh, btags, chosen, True), PEN | set(leaves), climate, tol, allc))}")
    final = closure(muts, (bt, bh, btags, chosen, True), PEN | set(leaves), climate, tol, allc)
    # what stays out of reach and why (first blocking condition)
    why = {}
    for m in muts:
        if m["r"] in final: continue
        bad = [c for c in m["conds"] if not condOK(c, (bt, bh, btags, chosen, True))]
        key = "parents not reachable" if not bad and (m["p"] not in final or m["d"] not in final) else (
            "climate: a parent / the result can't work here" if not bad else bad[0])
        why.setdefault(key, set()).add(m["r"])
    print("\n== still out of reach, by first blocker (species counts)")
    for k, v in sorted(why.items(), key=lambda x: -len(x[1]))[:20]:
        print(f"  {len(v):4d}  {k}")


if __name__ == "__main__":
    main()

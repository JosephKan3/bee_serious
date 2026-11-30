"""bee_tierlist.py: ranked GTNH bee tier list with two separate grades.

    python -I tools/bee_tierlist.py > docs/bee_tierlist.md

- Product grade (0-5): hand-graded value of what the bee makes, from
  docs/bee_yields.md (centrifuge + other machines) and GTNH progression.
  PRODUCT below is the judgment table; anything not listed gets 0 when it
  yields nothing, else 1.
- Parent grade (0-5): computed. Every bee with product >= 3 is planned from
  the 18 base species with the same min-cost AND-OR planner as
  core/nodes/mutation_graph_core.lua (special conditions cost more than
  steps). Each bee in that tree (not the target itself) scores
  {3: 1, 4: 3, 5: 8} for the target's product grade; the totals are bucketed
  into 0-5. TRAIT donors get a floor for the genes they're bred for.
- Overall = max(product, parent), +1 when both are >= 3 (capped at 5).
"""
import collections
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ------------------------------------------------------------ judgment table
# (name, mod or None for every mod): grade, note
P = {}


def g(grade, note, *names, mod=None):
    for n in names:
        P[(n, mod)] = (grade, note)


# 5: progression-defining or endgame materials you want in bulk
g(5, "4.5 oil berries + 75% oil drop per cycle: the classic GTNH oil/power bee", "Oil", mod="GT")
g(5, "triples indium output (LuV/IV); several Indium lines", "Indium")
g(5, "naquadria ore line without the naquadria chain's ore", "Naquadria")
g(5, "neutronium nuggets + molten neutronium; Advanced Mutatron", "Neutronium")
g(5, "infinity catalyst dust", "Infinity Catalyst")
g(5, "Plasma Forge: comb -> molten infinity", "Infinity")
g(5, "Plasma Forge: comb + copper -> molten cosmic neutronium", "Cosmic Neutronium")
g(5, "americium without fusion", "Americium")
g(5, "europium (LuV+ plasma chem)", "Europium")
g(5, "lutetium for ZPM", "Lutetium")
g(5, "75% purified crushed trinium + quantium", "Trinium")
g(5, "platinum nuggets + molten platinum; platline QFT skip", "Platinum")
g(5, "iridium nuggets/molten + osmium; platline QFT skip", "Iridium")
g(5, "osmium nuggets/molten + iridium; platline QFT skip", "Osmium")
g(5, "xenon gas (void miners, boosts)", "Xenon")
g(5, "salis mundus on tap", "Salis Mundus")
g(5, "Ichor: nether shards", "Nether Shard")
g(5, "Ichor: ender shards", "Ender Shard")
# 4: strong mid/late resource bees
g(4, "naquadah ore (and the Mutatron recipe)", "Naquadah")
g(4, "lapotron dust + lapis + energium", "Lapotron")
g(4, "75% purified crushed thorium per cycle", "Thorium")
g(4, "uranium ore (+ climate modules with Iridium)", "Uranium")
g(4, "plutonium ore", "Plutonium")
g(4, "titanium ore", "Titanium")
g(4, "tungsten ore (pure tungsten, not tungstate)", "Tungsten")
g(4, "chrome ore + magnesium", "Chrome")
g(4, "sunnarium dust + glowstone", "Sunnarium")
g(4, "pyrotheum (Volcanus) + energium", "Pyrotheum")
g(4, "thaumium dust in bulk", "Thaumium Dust")
g(4, "thaumium dust + every shard propolis", "Thaumic Shards")
g(4, "30% infused air shard", "Air", mod="GT")
g(4, "30% infused fire shard", "Fire", mod="GT")
g(4, "30% infused water shard", "Water", mod="GT")
g(4, "30% infused earth shard", "Earth", mod="GT")
g(4, "30% infused order shard", "Order", mod="GT")
g(4, "30% infused entropy shard", "Chaos", mod="GT")
g(4, "nether star dust + wither skull chips", "Wither")
g(4, "draconium + awakened draconium ore", "Drake")
g(4, "liquid essentia via Apimancer's Drainer", "Essentia", mod="MagicBees")
g(4, "the best oil-propolis bee in an alveary; some diesel", "Refined")
g(4, "2.1x salt + rock salt + saltpeter + borax", "Salt", mod="GT")
# 3: useful resource or progression item
g(3, "molten dragonblood (Hypogen) via DEFC", "Dragonblood")
g(3, "kevlar nuggets; UIV QFT kevlar", "Kevlar")
g(3, "rare earth dusts", "Rare Earth", "Neodymium")
g(3, "space-ore purified crushed", "Mithril", "Mytryl", "Quantium", "Oriharukon", "Desh", "Ledox",
  "Callisto Ice", "Black Plutonium", "Meteoric Iron")
g(3, "mysterious crystal dust", "Mysterious Crystal")
g(3, "unknown water (bio)", "Unknown Liquid")
g(3, "infused gold", "Infused Gold")
g(3, "shadow metal dusts", "Shadow Metal")
g(3, "quicksilver nuggets", "Quicksilver")
g(3, "enderium dusts", "Enderium")
g(3, "netherite (ZPM EBF line)", "Netherite")
g(3, "Twilight boss drops without the boss", "Hydra", "Lich", "Naga", "Snow Queen", "Ur Ghast")
g(3, "helium gas", "Helium")
g(3, "70% sulfur + pyrite/firestone ore", "Sulfur")
g(3, "zinc ore + gallium", "Zinc")
g(3, "silver (electrum at HV)", "Silver", mod="GT")
g(3, "aluminium ore", "Aluminium")
g(3, "lithium ore + salts", "Lithium")
g(3, "vibrant alloy dust", "Vibrant Alloy")
g(3, "redstone ore + rare earth", "Redstone", mod="GT")
g(3, "electrotine (redstone) ore", "Electrotine")
g(3, "diamond ore", "Diamond", mod="GT")
g(3, "emerald ore", "Emerald", mod="GT")
g(3, "ruby ore (early chrome)", "Ruby", mod="GT")
g(3, "energium + redstone", "Energy")
g(3, "70% tricalcium phosphate + phosphorus", "Phosphorus")
g(3, "50% mica dust", "Mica")
g(3, "sticky resin without treetaps (early rubber)", "Sticky Resin")
g(3, "royal jelly: alvearies", "Imperial")
g(3, "pollen clusters + fast pollination", "Industrious")
g(3, "cryotheum + blizz", "Cryotheum")
g(3, "dragon dust (dragon egg)", "Draconic")
g(3, "fluix dust/crystal", "Fluix")
g(3, "GT++ salts + saltpeter", "Force")
g(3, "industrial TNT (implosion compressor)", "Explosive")
g(3, "node power", "Empowering")
# 2: nice to have
g(2, "ore-line metal", "Copper", "Tin", "Iron", "Lead", "Gold", "Nickel", "Arsenic", "Manganese",
  "Cryolite", "Stainless Steel", "Steel", mod="GT")
g(2, "gem ore", "Sapphire", "Olivine", "Certus", "Firestone", "Red Garnet", "Yellow Garnet", "Lapis", "Apatite",
  "Amber", mod="GT")
g(2, "EnderIO/alloy dusts", "Energetic Alloy", "Pulsating Iron", "Dark Steel", "Conductive Iron",
  "Electrical Steel", "Red Alloy", "Redstone Alloy")
g(2, "noble gases", "Hydrogen", "Oxygen", "Nitrogen", "Argon", "Fluorine", "Neon", "Krypton")
g(2, "coolant drop", "Coolant")
g(2, "glowstone dust", "Glowstone", "Glowering")
g(2, "fertilizer", "Fertilizer")
g(2, "coal / lignite", "Coal")
g(2, "rubber bars", "Elastic")
g(2, "slime balls + strange food", "Slimeball")
g(2, "glowstone + phosphor", "Demonic")
g(2, "45% gunpowder", "Austere")
g(2, "silk wisps (silky propolis)", "Exotic", "Tropical", "Edenic", "Leporine")
g(2, "ghast tears", "Ghastly")
g(2, "blaze rods", "Smouldering")
g(2, "wither skull chips", "Withering")
g(2, "soul combs (soul wax frames)", "Spirit", "Soul")
g(2, "enchanted drops (aromatic lumps)", "Arcane")
g(2, "aspect propolis", "Aer", "Aqua", "Ignis", "Solum", "Ordered", "Chaotic")
g(2, "prismarine shards (LuV)", "Prismatic")
g(2, "lapis caelestis", "Caelestis")
g(2, "dragon dust + nether star bits", "Dragon Essence")
g(2, "rune fragments", "Rune")
g(2, "unstable ingots", "Unstable", mod="GT")
g(2, "silicon dust", "Silicon")
g(2, "skystone", "Skystone")
g(2, "planet stone dusts (space ores)", "Moon", "Mars", "Venus", "Mercury", "Jupiter", "Saturn", "Uranus",
  "Neptune", "Pluto", "Io", "Europa", "Ganymed", "Callisto", "Titan", "Enceladus", "Miranda", "Oberon",
  "Triton", "Proteus", "Ceres", "Haume", "MakeMake", "Deimos", "Phobos", "Centauri", "aCentauri",
  "Barnarda", "BarnardaC", "BarnardaE", "BarnardaF", "TCeti", "TCetiE", "Vega", "VegaB", "Seaweed")
g(2, "end dust / endergoo", "End Dust", "Endium", "Stardust", "Ectoplasma", "Arcane Shard", "Silverfish",
  "Enderman Head", "Fire Essence")
g(2, "lapis lazuli", "Lapis", mod="ExtraBees")
g(2, "obsidian dust", "Abyssal")
g(2, "dye drops", "Black", "Blue", "Brown", "Cyan", "Gray", "Green", "Light Blue", "Light Gray", "Lime",
  "Magenta", "Orange", "Pink", "Purple", "Red", "White", "Yellow", mod="Gendustry")

# trait donors: genes worth breeding into everything (parent floor)
TRAIT = {
    "Machinist": (4, "speed donor (fastest-production template)"),
    "Majestic": (3, "fertility 4"),
    "Cultivated": (3, "shortest lifespan (fast crossing princesses)"),
    "Blooming": (3, "fastest pollination"),
    "Fertilizer": (2, "fastest production, faster pollination"),
    "Enderium": (3, "blinding speed"),
    "Spidery": (2, "large territory"),
    "Ash": (2, "large territory"),
    "Imperial": (2, "regeneration effect, royal jelly"),
}

# ------------------------------------------------------------- the graph
STEP, LEAF = 1, 1
CCOST = {"dimension": 10000, "foundation": 1000, "biome": 500, "climate": 300, "time": 100, "unknown": 300}


def ccls(s):
    s = s.lower()
    for k, w in (("dimension", "dimension"), ("foundation", "foundation"), ("biome", "biome")):
        if w in s:
            return k
    if "temperature" in s or "humidity" in s:
        return "climate"
    if any(w in s for w in ("during", "between", "night", "moon")):
        return "time"
    return "unknown"


raw = open(os.path.join(REPO, "legacy", "bee_mutations.dat"), encoding="utf-8").read()
by_result = collections.defaultdict(list)
asparent, produced = set(), set()
for cond, res, a2, a1, ch in re.findall(
        r'\{specialConditions=\{([^}]*)\},result="([^"]+)",allele2="([^"]+)",allele1="([^"]+)",chance=([\d.]+)\}', raw):
    conds = re.findall(r'"([^"]*)"', cond)
    by_result[res].append((a1, a2, float(ch), sum(CCOST[ccls(c)] for c in conds)))
    asparent |= {a1, a2}
    produced.add(res)
leaves = asparent - produced
cost, recipe = {s: 0 for s in leaves}, {}
changed = True
while changed:
    changed = False
    for res, rs in by_result.items():
        if res in leaves:
            continue
        for a1, a2, ch, cc in rs:
            if a1 in cost and a2 in cost:
                c = STEP + cc + cost[a1] + cost[a2] - ch * 1e-4
                if res not in cost or c < cost[res] - 1e-9:
                    cost[res], recipe[res] = c, (a1, a2)
                    changed = True


def tree(target):
    """every species in target's cheapest breeding tree (parents, leaves), not target"""
    seen, st = set(), [target]
    while st:
        x = st.pop()
        if x in seen:
            continue
        seen.add(x)
        st.extend(recipe.get(x, ()))
    seen.discard(target)
    return seen


# --------------------------------------------------------- the species list
rows = []
for line in open(os.path.join(REPO, "docs", "bee_yields.md"), encoding="utf-8"):
    c = [x.strip() for x in line.split("|")]
    if len(c) >= 7 and c[1] not in ("Bee", "---", "Comb") and not c[1].startswith("-") and c[2] and c[2] != "Recipes":
        rows.append((c[1], c[2], c[3], c[4]))
quest_txt = ""
qdir = ("/c/Users/Joseph Kan/AppData/Roaming/PrismLauncher/instances/GT_New_Horizons_2.8.4_Java_17-25/"
        ".minecraft/config/betterquesting/DefaultQuests/Quests/BeeBreeding-AAAAAAAAAAAAAAAAAAAAEw==")
qdir = qdir.replace("/c/", "C:/")
quest_uids = set()
if os.path.isdir(qdir):
    for f in os.listdir(qdir):
        quest_uids |= set(re.findall(r'"UID0:8": "([^"]+)"', open(os.path.join(qdir, f), encoding="utf-8",
                                                                     errors="replace").read()))
uid_of = {}
for n, u in re.findall(r'name="([^"]+)",uid="([^"]+)"',
                       open(os.path.join(REPO, "legacy", "bee_species.dat"), encoding="utf-8").read()):
    uid_of.setdefault(n, []).append(u)
MODPFX = {"GT": "gregtech.", "GT++": "gtpp.", "Forestry": "forestry.", "ExtraBees": "extrabees.",
          "MagicBees": "magicbees.", "Gendustry": "gendustry.", "Computronics": "computronics."}


def in_quest(name, mod):
    us = [u for u in uid_of.get(name, []) if u.startswith(MODPFX.get(mod, "?"))]
    if not us and mod == "Forestry":
        us = ["forestry.species" + name]
    return any(u in quest_uids for u in us)


def product(name, mod, yields, other):
    for key in ((name, mod), (name, None)):
        if key in P:
            return P[key]
    nothing = yields == "nothing" and not other
    return (0, "") if nothing else (1, "")


prod = {(n, m): product(n, m, y, o) for n, m, y, o in rows}
# parenthood: per species NAME (the mutation graph merges same-named bees)
pscore = collections.Counter()
why = collections.defaultdict(list)
W = {3: 1, 4: 3, 5: 8}
targets = {}
for (n, m), (gr, _) in prod.items():
    if gr >= 3:
        targets[n] = max(targets.get(n, 0), gr)
for t, gr in targets.items():
    if t not in cost:
        continue
    for s in tree(t):
        pscore[s] += W[gr]
        if gr >= 4:
            why[s].append(t)


def bucket(v):
    return 0 if v == 0 else 1 if v < 10 else 2 if v < 30 else 3 if v < 80 else 4 if v < 150 else 5


# the mutation list only has names: when two mods share one, the parent credit goes to one of them
MODPREF = ["GT", "GT++", "Forestry", "MagicBees", "ExtraBees", "Gendustry", "Computronics"]
owner = {}
for n, m, _, _ in rows:
    if n not in owner or MODPREF.index(m) < MODPREF.index(owner[n]):
        owner[n] = m
out = []
for n, m, y, o in rows:
    pg, pnote = prod[(n, m)]
    par = bucket(pscore.get(n, 0)) if owner[n] == m else 0
    tnote = ""
    snote = "" if owner[n] == m or not pscore.get(n) else "shares its name with {} {}, which gets the parent credit".format(owner[n], n)
    if n in leaves and par > 2:
        # in nearly every tree, but free from hives: never a bottleneck
        par, tnote = 2, "base species (hive), in most trees but never the bottleneck"
    if n in TRAIT:
        tg, tn = TRAIT[n]
        par = max(par, tg)
        tnote = "; ".join(x for x in (tnote, tn) if x)
    # Product leads: a parent-only bee tops out at A; S needs A+ in both
    overall = max(pg, par - 1) + (1 if pg >= 4 and par >= 4 else 0)
    out.append(dict(name=n, mod=m, prod=pg, par=par, overall=min(5, overall), pnote=pnote, tnote=tnote, snote=snote,
                    leads=[] if owner[n] != m else sorted(set(why.get(n, [])), key=lambda t: (-targets[t], t)), raw=pscore.get(n, 0),
                    quest=in_quest(n, m), yields=y, other=o))

TIER = {5: "S", 4: "A", 3: "B", 2: "C", 1: "D", 0: "F"}
L = []
A = L.append
A("# GTNH bee tier list")
A("")
A("Every bee species (" + str(len(out)) + "), ranked. Each bee gets two separate grades, S-F:")
A("")
A("- **Product**: how valuable its own output is (from [bee_yields.md](bee_yields.md): centrifuge plus the")
A("  other-machine routes), judged against GTNH progression. Hand-graded; the table is in")
A("  `tools/bee_tierlist.py` (`g(...)` lines) so it's easy to argue with and re-run.")
A("- **Parent**: how much it matters for breeding *other* valuable bees. Computed: every bee with a")
A("  Product grade of B or better is planned from the 18 base species with the repo's breeding planner")
A("  (cheapest tree; special conditions cost more than extra steps), and each bee in that tree earns")
A("  points (1 / 3 / 8 for a B / A / S target). Trait donors (Machinist speed, Majestic fertility, ...) get")
A("  a floor for their genes. The mutation list only has names, so when two mods have a bee of the same")
A("  name the parent credit goes to one (GT first, then GT++, Forestry, MagicBees, ExtraBees).")
A("")
A("**Overall** = Product, or Parent one tier lower if that is higher (a bee you only breed *through* tops")
A("out at A); one tier up when both are A or better. Base hive species are capped at C Parent: they sit in")
A("most trees but you get them free. Parent thresholds on the raw points: S 150+, A 80+, B 30+, C 10+.")
A("Within a tier, bees are")
A("sorted by Overall, then Product, then Parent score. 📜 = has a quest in the GTNH Bee Breeding questline")
A("(the quest guide only covers ~160 of these). \"Leads to\" lists the A/S-product bees whose standard")
A("tree goes through it.")
A("")
A("Caveats: Product is my judgment of GTNH value, not a measured number. Parent follows the planner's")
A("cheapest tree; the quest guide sometimes recommends a different recipe. Speciality outputs need")
A("the bee's climate.")
A("")
for tv in (5, 4, 3, 2, 1, 0):
    grp = [b for b in out if b["overall"] == tv]
    grp.sort(key=lambda b: (-b["prod"], -b["par"], -b["raw"], b["name"]))
    A("## {} tier ({} bees)".format(TIER[tv], len(grp)))
    A("")
    A("| Bee | Mod | Product | Parent | Why |")
    A("|---|---|---|---|---|")
    for b in grp:
        bits = []
        if b["pnote"]:
            bits.append(b["pnote"])
        elif b["prod"] == 1:
            bits.append("minor output: " + re.sub(r"\s+", " ", b["yields"])[:70])
        elif b["prod"] == 0:
            bits.append("no useful output")
        if b["tnote"]:
            bits.append("trait: " + b["tnote"])
        if b["snote"]:
            bits.append(b["snote"])
        if b["leads"]:
            lead = ", ".join(b["leads"][:6]) + (" +{} more".format(len(b["leads"]) - 6) if len(b["leads"]) > 6 else "")
            bits.append("leads to " + lead)
        A("| {}{} | {} | {} | {} | {} |".format(b["name"], " 📜" if b["quest"] else "", b["mod"], TIER[b["prod"]],
                                              TIER[b["par"]], "; ".join(bits)))
    A("")
sys.stdout.reconfigure(encoding="utf-8")
print("\n".join(L))
print("bees={} targets={}".format(len(out), len(targets)), file=sys.stderr)

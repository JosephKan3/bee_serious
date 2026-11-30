"""bee_yields.py: every bee's products, with combs replaced by their centrifuge
output (beeswax, waxes, honey drops and honeydew dropped).

    python -I tools/bee_yields.py <srcdir> > docs/bee_yields.md

<srcdir> holds the mod sources at the GTNH 2.8.4 jar versions (fetch them
with tools/fetch_bee_sources.sh): gt/ (GT5-Unofficial 5.09.51.482: GT and
GT++ bees + combs), fo/ (ForestryMC 4.10.17), eb/ (Binnie 2.5.24), mb/
(MagicBees 2.9.4-GTNH) and gd/ (gendustry 1.9.4-GTNH jar configs).
Computronics' one bee (Scummy, 1.9.3-GTNH IntegrationForestry.java) is
written in below. Display names come from legacy/bee_species.dat (the live
listAllSpecies dump), matched by uid, plus the 18 base species it omits.

Centrifuge = what NEI shows: the Forestry centrifuge recipe of a comb (GT
copies those into its centrifuge, GTForestryCompat), or for GT combs the
GT centrifuge recipe from ItemComb.initCombsRecipes. A comb with neither has
no centrifuge output (GT++ and some GT combs are chemical-only).
"""
import os
import re
import sys

SRC = sys.argv[1]
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def rd(*p):
    with open(os.path.join(SRC, *p), encoding="utf-8") as f:
        return f.read()


# ---------------------------------------------------------------- java bits
def strip_comments(s):
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    return re.sub(r"//[^\n]*", "", s)


def split_args(s, i):
    """s[i] is just after '(' : return ([args], index after ')')."""
    depth, cur, args, q = 0, [], [], None
    while i < len(s):
        c = s[i]
        if q:
            cur.append(c)
            if c == q and s[i - 1] != "\\":
                q = None
        elif c in "\"'":
            q = c
            cur.append(c)
        elif c in "([{":
            depth += 1
            cur.append(c)
        elif c in ")]}":
            if depth == 0:
                args.append("".join(cur).strip())
                return [a for a in args if a != ""], i + 1
            depth -= 1
            cur.append(c)
        elif c == "," and depth == 0:
            args.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
        i += 1
    raise ValueError("unbalanced")


def calls(s, name):
    for m in re.finditer(r"(?<![\w.])" + re.escape(name) + r"\s*\(", s):
        pre = s[max(0, m.start() - 12):m.start()]
        if "void " in pre:
            continue
        args, end = split_args(s, m.end())
        yield m.start(), args, end


def array_items(expr):
    """'new X[] { a, b }' -> [a, b]"""
    if "{" not in expr:
        return []
    inner = expr[expr.index("{") + 1:expr.rfind("}")]
    out, _ = split_args(inner + ")", 0)
    return out


def num(expr):
    expr = expr.strip().rstrip("fFL")
    try:
        return eval(expr, {"__builtins__": {}})
    except Exception:
        return None


def enum_names(src, header_re=r"^\s{4}([A-Z][A-Z0-9_]*)\s*\("):
    return re.findall(header_re, src, flags=re.M)


def keep_branches(src, active):
    """Drop the false branch of `if (<cond>) {...} else {...}` blocks, where
    active(cond) says whether the condition holds in GTNH."""
    out, i = [], 0
    pat = re.compile(r"\bif\s*\(")
    while True:
        m = pat.search(src, i)
        if not m:
            out.append(src[i:])
            break
        args, j = split_args(src, m.end())
        cond = args[0] if args else ""
        k = j
        while src[k].isspace():
            k += 1
        if src[k] != "{":  # single statement if: keep or drop that statement
            end = src.index(";", k) + 1
            out.append(src[i:m.start()])
            if active(cond):
                out.append(src[k:end])
            i = end
            continue
        depth, e = 0, k
        while True:
            if src[e] == "{":
                depth += 1
            elif src[e] == "}":
                depth -= 1
                if depth == 0:
                    break
            e += 1
        then_body = src[k + 1:e]
        rest = e + 1
        mm = re.match(r"\s*else\s*\{", src[rest:])
        else_body = ""
        if mm:
            s2 = rest + mm.end() - 1
            depth, e2 = 0, s2
            while True:
                if src[e2] == "{":
                    depth += 1
                elif src[e2] == "}":
                    depth -= 1
                    if depth == 0:
                        break
                e2 += 1
            else_body = src[s2 + 1:e2]
            rest = e2 + 1
        out.append(src[i:m.start()])
        out.append(keep_branches(then_body if active(cond) else else_body, active))
        i = rest
    return "".join(out)


# ------------------------------------------------------------ item naming
def camel(s):
    s = s.replace("_", " ")
    s = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", s)
    return " ".join(w[:1].upper() + w[1:] for w in s.split())


def title(s):
    return " ".join(w[:1].upper() + w[1:].lower() for w in s.replace("_", " ").split())


OMIT = "OMIT"
VANILLA_META = {("dye", 0): "Ink Sac", ("dye", 3): "Cocoa Beans", ("dye", 4): "Lapis Lazuli",
                ("dye", 9): "Pink Dye", ("dye", 15): "Bone Meal",
                ("skull", 0): "Skeleton Skull", ("skull", 2): "Zombie Head",
                ("skull", 3): "Player Head", ("skull", 4): "Creeper Head",
                ("red_flower", 7): "Pink Tulip"}
PREFIX = {"dust": "{} Dust", "dustTiny": "Tiny Pile of {} Dust", "dustSmall": "Small Pile of {} Dust",
          "gem": "{}", "gemFlawless": "Flawless {}", "gemExquisite": "Exquisite {}",
          "nugget": "{} Nugget", "ingot": "{} Ingot", "crushedPurified": "Purified Crushed {} Ore",
          "crushed": "Crushed {} Ore", "dustImpure": "Impure {} Dust", "dustPure": "Purified {} Dust"}
GETTERS = {"getDust": "{} Dust", "getNuggets": "{} Nugget", "getIngots": "{} Ingot",
           "getGems": "{}", "getDustTiny": "Tiny Pile of {} Dust", "getDustSmall": "Small Pile of {} Dust"}


def is_honeyish(e):
    low = e.lower()
    if 'honeydrop.' in low and "gendustry" in low:
        return False  # gendustry colour drops are dyes
    return any(k in low for k in ("beeswax", "honeydrop", "honeydew", "refractorywax", "fr_wax",
                                  "fr_refractorywax", "waxtype.", '"wax"', "droptype.honey)",
                                  "honeydrop.honey", "enumhoneydrop.honey"))


def name_item(e, env=None):
    """-> (name, count) or (OMIT, 0) or ('COMB', key)"""
    e = re.sub(r"\s+", " ", e.strip())
    if env and e in env:
        return env[e]
    if e.startswith("ENV:"):
        return (e[4:], 1)
    if e == "petal":
        return ("Mystical Petal (each of the 16 colours)", 1)
    if re.search(r"items\.propolis\.getItemStack\(\)", e):
        return ("Propolis", 1)
    ck = comb_key(e)
    if ck:
        return ("COMB", ck)
    if is_honeyish(e):
        return (OMIT, 0)
    m = re.search(r"(\w+)\.(\w+)\.(get\w+)\((\d+)", e)
    if m and m.group(3) in GETTERS:
        return (GETTERS[m.group(3)].format(camel(m.group(2))), int(m.group(4)))
    m = re.search(r"OrePrefixes\.(\w+),\s*(?:\w+\.)*(\w+),\s*(\d+)", e)
    if m:
        return (PREFIX.get(m.group(1), m.group(1) + " {}").format(camel(m.group(2))), int(m.group(3)))
    m = re.search(r"WerkstoffMaterialPool\.(\w+)\.get\(OrePrefixes\.(\w+),\s*(\d+)", e)
    if m:
        return (PREFIX.get(m.group(2), "{}").format(camel(m.group(1))), int(m.group(3)))
    m = re.search(r"\.(drop|propolis|pollen)\.getStackForType\((?:\w+)\.(\w+)(?:,\s*(\d+))?", e)
    if m:
        kind = {"drop": "Drop", "propolis": "Propolis", "pollen": "Pollen"}[m.group(1)]
        return ("{} {}".format(title(m.group(2)), kind), int(m.group(3) or 1))
    m = re.search(r"ItemList\.(\w+)\.get\((\d+)", e)
    if m:
        n = re.sub(r"^(IC2|FR|Crop_Drop|Food_Sliced|Food|GT)_", "", m.group(1))
        n = {"Resin": "Sticky Resin", "Plantball": "Plant Ball", "Energium_Dust": "Energium Dust"}.get(n, n)
        pre = "Sliced " if m.group(1).startswith("Food_Sliced") else ""
        return (pre + camel(n), int(m.group(2)))
    m = re.search(r'getModItem\((\w+)\.ID,\s*"([^"]+)",\s*(\d+)L?(?:,\s*(\d+))?', e)
    if m:
        mod, it, n, meta = m.group(1), m.group(2), int(m.group(3)), m.group(4)
        it = re.sub(r"^item\.", "", it)
        if mod == "MagicBees" and it == "miscResources":
            return (title(MB_RESOURCES[int(meta)]), n)
        nice = camel(it)
        if mod == "Forestry" and it in ("peat", "mulch"):
            return (nice, n)
        return (nice if mod == "NewHorizonsCoreMod" else "{} ({} {}{})".format(nice, mod, it, "@" + meta if meta and meta != "0" else ""), n)
    m = re.search(r'getIC2Item\("(\w+)",\s*(\d+)', e)
    if m:
        return (camel(m.group(1)), int(m.group(2)))
    m = re.search(r"new ItemStack\((Items|Blocks)\.(\w+)(?:,\s*(\d+)L?(?:,\s*(\d+))?)?\)", e)
    if m:
        it, n, meta = m.group(2), int(m.group(3) or 1), int(m.group(4) or 0)
        return (VANILLA_META.get((it, meta), title(it)), n)
    m = re.search(r'getOre(?:s|Dictionary)\("(\w+)"\)', e)
    if m:
        k = m.group(1)
        mm = re.match(r"([a-z]+)([A-Z]\w*)", k)
        if mm:
            return (PREFIX.get(mm.group(1), mm.group(1) + " {}").format(camel(mm.group(2))), 1)
        return (k, 1)
    m = re.search(r'Mods\.(\w+)\.stack\("(\w+)"\)', e)
    if m:
        return ({"itemHarz": "Sticky Resin"}.get(m.group(2), camel(m.group(2))), 1)
    m = re.search(r"Enum(Propolis|HoneyDrop|PollenCluster)\.(\w+)", e)
    if m:
        kind = {"Propolis": "Propolis", "HoneyDrop": "Drop", "PollenCluster": "Pollen Cluster"}[m.group(1)]
        base = "" if m.group(2) == "NORMAL" else title(m.group(2)) + " "
        return (base + kind, 1)
    m = re.search(r"(?:Config\.)?(drops|pollen|propolis|miscResources)\.getStackForType\((\w+)\.(\w+)(?:,\s*(\d+))?", e)
    if m:
        kind = {"drops": " Drop", "pollen": " Pollen", "propolis": " Propolis", "miscResources": ""}[m.group(1)]
        return (title(m.group(3)) + kind, int(m.group(4) or 1))
    m = re.search(r"PluginCore\.items\.craftingMaterial\.get(\w+)\((\d*)", e)
    if m:
        return (camel(m.group(1)), int(m.group(2) or 1))
    m = re.search(r"PluginCore\.items\.(\w+)\.getItemStack\((\d*)", e)
    if m:
        return (camel(m.group(1)), int(m.group(2) or 1))
    m = re.search(r"PluginCore\.items\.get(\w+)\(", e)
    if m:
        return (camel(m.group(1)), 1)
    m = re.search(r"PluginApiculture\.items\.(\w+)\.getItemStack\(", e)
    if m:
        return (camel(m.group(1)), 1)
    m = re.search(r"ExtraBeeItems\.(\w+)", e)
    if m:
        return (camel(m.group(1)), 1)
    m = re.search(r"(?:Helper|Config)\.(\w+)", e)
    if m:
        return (camel(m.group(1)), 1)
    m = re.match(r"[SI]:(\w+):\"?([\w.]+)\"?(?:@(\d+))?", e)
    if m:
        it = m.group(2)
        mm = re.match(r"HoneyDrop\.(\w+)", it)
        if mm:
            return ("{} Honey Drop (dye)".format(title(mm.group(1))), 1)
        return (camel(it), 1)
    return ("?" + e, 1)


# combs -> canonical key ("MOD", "NAME")
def comb_key(e):
    pats = [
        (r"GTBees\.combs\.getStackForType\(CombType\.(\w+)", "GT"),
        (r"getStoneComb\(\)", ("GT", "STONE")),
        (r"getSlagComb\(\)", ("GT", "SLAG")),
        (r"GTPP_?Bees\.combs\.getStackForType\((?:GTPPCombType|CustomCombs)\.(\w+)", "GTPP"),
        (r"items\.beeComb\.get\(EnumHoneyComb\.(\w+)", "FO"),
        (r"ForestryHelper\.Comb\.(\w+)\.ordinal", "FO"),
        (r"ForestryHelper\.itemHoneycomb", ("FO", "HONEY")),
        (r"^EnumHoneyComb\.(\w+)\.get\(", "EB"),
        (r"Config\.combs\.getStackForType\(CombType\.(\w+)", "MB"),
    ]
    for p, mod in pats:
        m = re.search(p, e)
        if m:
            return mod if isinstance(mod, tuple) else (mod, m.group(1))
    m = re.search(r"VanillaComb\.(\w+)\.get\(", e)
    if m:  # ExtraBees' alias of Forestry's beeCombs, by ordinal (QUARTZ = MELLOW)
        return ("FO", FO_COMBS[EB_VANILLA.index(m.group(1))])
    m = re.search(r'getModItem\((\w+)\.ID,\s*"(beeCombs|honeyComb|comb)",\s*\d+L?,\s*(\d+)', e)
    if m:
        order = {"Forestry": ("FO", FO_COMBS), "ExtraBees": ("EB", EB_COMBS), "MagicBees": ("MB", MB_COMBS)}[m.group(1)]
        return (order[0], order[1][int(m.group(3))])
    m = re.match(r'[SI]:(\w+):"?([\w.]+)"?(?:@(\d+))?', e)
    if m:
        if m.group(1) == "gendustry" and m.group(2).startswith("HoneyComb."):
            return ("GD", m.group(2).split(".", 1)[1])
        if m.group(1) == "Forestry" and m.group(2) == "beeCombs":
            return ("FO", FO_COMBS[int(m.group(3) or 0)])
        if m.group(1) == "gregtech" and m.group(2) == "gt.comb":
            return ("GT", GT_COMB_BY_ID[int(m.group(3) or 0)])
    return None


# ------------------------------------------------------------- enums
FO_COMBS = enum_names(rd("fo", "EnumHoneyComb.java"))
EB_COMBS = enum_names(rd("eb", "EnumHoneyComb.java"))
MB_COMBS = enum_names(rd("mb", "CombType.java"))
_ihc = rd("eb", "ItemHoneyComb.java")
EB_VANILLA = re.findall(r"\b([A-Z]+)\b", _ihc[_ihc.index("enum VanillaComb"):])
EB_VANILLA = EB_VANILLA[:EB_VANILLA.index("QUARTZ") + 1]
MB_RESOURCES = enum_names(rd("mb", "ResourceType.java"))
_gtct = rd("gt", "CombType.java")
GT_COMB_BY_ID = {int(i): n for n, i in re.findall(r"^\s{4}([A-Z0-9_]+)\((-?\d+),", _gtct, flags=re.M)}
GT_COMB_NAME = {n: title(p) + " Comb" for n, p in re.findall(r'^\s{4}([A-Z0-9_]+)\(-?\d+,\s*"(\w+)"', _gtct, flags=re.M)}


def comb_label(k):
    mod, n = k
    if mod == "GT":
        return GT_COMB_NAME.get(n, title(n) + " Comb")
    if mod == "GD":
        return title(n) + " Comb"
    return title(n) + " Comb"


# --------------------------------------------------------- centrifuge
RECIPES = {}   # comb key -> [(name, chance, count)]
UNRESOLVED = set()


def add_recipe(key, outs):
    RECIPES[key] = outs


def resolve_out(expr, chance, env=None):
    nm = name_item(expr, env)
    if nm[0] == OMIT:
        return None
    if nm[0] == "COMB":
        return ("COMB:" + "/".join(nm[1]), chance, 1)
    if nm[0].startswith("?"):
        UNRESOLVED.add(nm[0])
    return (nm[0], chance, nm[1])


# Forestry
fo = re.sub(r"\s+\.", ".", strip_comments(rd("fo", "PluginApiculture.java")))  # "centrifugeManager\n .addRecipe"
for _, a, _ in calls(fo, "RecipeManagers.centrifugeManager.addRecipe"):
    ck = comb_key(re.sub(r"\s+", " ", a[1]))
    if not ck or ck[0] != "FO":
        continue
    outs = []
    m = re.search(r"of\(", a[2])
    if m:
        kv, _ = split_args(a[2], m.end())
        for k, v in zip(kv[0::2], kv[1::2]):
            r = resolve_out(k, num(v))
            if r:
                outs.append(r)
    add_recipe(ck, outs)

# ExtraBees
eb = strip_comments(rd("eb", "ItemHoneyComb.java"))
eb = keep_branches(eb, lambda c: True)
eb_env = {"beeswax": (OMIT, 0), "honeyDrop": (OMIT, 0)}
for m in re.finditer(r"EnumHoneyComb\.(\w+)\.(tryAddProduct|addProduct|copyProducts)\(", eb):
    args, _ = split_args(eb, m.end())
    k = ("EB", m.group(1))
    lst = RECIPES.setdefault(k, [])
    if m.group(2) == "copyProducts":
        src = re.search(r"EnumHoneyComb\.(\w+)", args[0]).group(1)
        lst.extend(RECIPES.get(("EB", src), []))
        continue
    r = resolve_out(args[0], num(args[1]), eb_env)
    if r:
        lst.append(r)

# ExtraBees' 16 colour combs (RED..LIGHTGRAY): RED's products (honey + wax)
# plus 100% of the matching colour drop (EnumHoneyDrop, same order), a dye
_ri = EB_COMBS.index("RED")
for _c in EB_COMBS[_ri:_ri + 16]:
    RECIPES[("EB", _c)] = [r for r in RECIPES.get(("EB", "RED"), []) if "Drop (dye)" not in r[0]] \
        + [(title(_c) + " Drop (dye)", 1.0, 1)]

# MagicBees: sequential output.put(...) then addRecipe(.., CombType.X ..)
MB_ACTIVE = lambda c: not re.search(r"EquivalentExchange|ArsMagica|ThermalMods|RedstoneArsenal", c)
mb = keep_branches(strip_comments(rd("mb", "CraftingManager.java")), MB_ACTIVE)
mbc = mb[mb.index("void setupCentrifugeRecipes"):]
mbc = mbc[:mbc.index("\n    private static void", 10)] if "\n    private static void" in mbc[10:] else mbc
cur, prop = [], "Pulsating Propolis"
for m in re.finditer(r"output\.put\(|propolis\.setItemDamage\(|centrifugeManager\.addRecipe\(", mbc):
    args, _ = split_args(mbc, m.end())
    if m.group(0).startswith("propolis"):
        prop = "Propolis" if "NORMAL" in args[0] else "Pulsating Propolis"
    elif m.group(0).startswith("output"):
        env = {"propolis": (prop, 1)}
        r = resolve_out(args[0], num(args[1]), env)
        if r:
            cur.append(r)
    else:
        ck = comb_key(re.sub(r"\s+", " ", args[1]))
        if ck and ck[0] == "MB":
            add_recipe(ck, cur)
        cur = []

# GT combs
gt = strip_comments(rd("gt", "ItemComb.java"))
gti = gt[gt.index("void initCombsRecipes"):gt.index("void addAutoclaveProcess")]
for _, a, _ in calls(gti, "addCentrifugeToItemStack"):
    k = ("GT", re.search(r"CombType\.(\w+)", a[0]).group(1))
    items, ch = array_items(a[1]), [num(x) for x in array_items(a[2])]
    outs = []
    for it, c in zip(items, ch):
        if it.strip() == "NI" or not c:
            continue
        r = resolve_out(it, c / 10000)
        if r:
            outs.append(r)
    add_recipe(k, outs)
for _, a, _ in calls(gti, "addCentrifugeToMaterial"):
    k = ("GT", re.search(r"CombType\.(\w+)", a[0]).group(1))
    mats = [re.sub(r"^Materials\.", "", x.strip()) for x in array_items(a[1])]
    ch = [num(x) for x in array_items(a[2])]
    sizes = [num(x) for x in array_items(a[3])] if "{" in a[3] else []
    outs = []
    for i, mat in enumerate(mats):
        c = ch[i] if i < len(ch) else 0
        if not c:
            continue
        sz = max(1, sizes[i] if i < len(sizes) and sizes[i] else 1)
        cnt = sz // 9 if sz % 9 == 0 else sz // 4 if sz % 4 == 0 else sz
        outs.append((camel(mat) + " Dust", c / 10000, cnt))
    add_recipe(k, outs)  # the wax (last output) is dropped
# GT combs with no centrifuge recipe: listed so they read "no recipe"
GT_NO_CENTRIFUGE = set(GT_COMB_NAME) - {k[1] for k in RECIPES if k[0] == "GT"}

# gendustry colour combs + the patreon bee
gdc = rd("gd", "assets", "gendustry", "config", "bees_color.cfg")
for m in re.finditer(r'centrifuge:\s*S:gendustry:"HoneyComb\.(\w+)"[^{]*\{([^}]*)\}', gdc):
    outs = []
    for c, it in re.findall(r"([\d.]+)%\s+(\S+)", m.group(2)):
        r = resolve_out(it, float(c) / 100)
        if r:
            outs.append(r)
    add_recipe(("GD", m.group(1)), outs)


# --------------------------------------------------------------- products
SPECIES = {}   # uid-ish canonical -> {"src":, "products": [(expr, chance, special)]}


def canon(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def collect(body, active=lambda c: True):
    body = keep_branches(body, active)
    out = []
    for m in re.finditer(r"\.add(Product|Specialty)\(", body):
        a, _ = split_args(body, m.end())
        if len(a) >= 2:
            out.append((re.sub(r"\s+", " ", a[0]), num(a[1]), m.group(1) == "Specialty"))
    return out


def enum_bodies(src, header):
    hs = list(re.finditer(header, src, flags=re.M))
    for i, h in enumerate(hs):
        end = hs[i + 1].start() if i + 1 < len(hs) else len(src)
        yield h, src[h.start():end]


gtb = strip_comments(rd("gt", "GTBeeDefinition.java"))
for h, body in enum_bodies(gtb, r'^\s{4}([A-Za-z0-9_]+)\(GTBranchDefinition\.\w+,\s*"([^"]+)"'):
    body = body.split("template ->")[0]
    SPECIES["gregtech.bee.species" + canon(h.group(1))] = ("GT", collect(body))
gpp = strip_comments(rd("gt", "GTPP_BeeDefinition.java"))
for h, body in enum_bodies(gpp, r'^\s{4}([A-Z0-9_]+)\(GTPP_BranchDefinition\.\w+,\s*"([^"]+)"'):
    body = body.split("setAlleles")[0]
    SPECIES["gtpp.bee.species" + canon(h.group(2))] = ("GT++", collect(body))
fob = strip_comments(rd("fo", "BeeDefinition.java"))
for h, body in enum_bodies(fob, r"^\s{4}([A-Z0-9_]+)\(\w*BranchDefinition\."):
    body = body.split("setAlleles")[0]
    SPECIES["forestry.species" + canon(h.group(1))] = ("Forestry", collect(body))
ebb = strip_comments(rd("eb", "ExtraBeeDefinition.java"))
for h, body in enum_bodies(ebb, r"^\s{4}([A-Z0-9_]+)\(\w*BranchDefinition\."):
    body = body.split("setAlleles")[0]
    SPECIES["extrabees.species." + canon(h.group(1))] = ("ExtraBees", collect(body))
# MagicBees: NAME.addProduct(...)... statements across BeeProductHelper
MB_UID = dict(re.findall(r'^\s{4}([A-Z0-9_]+)\(\s*"(\w+)"', rd("mb", "BeeSpecies.java"), flags=re.M))
mbp = keep_branches(strip_comments(rd("mb", "BeeProductHelper.java")), MB_ACTIVE)
for m in re.finditer(r"(?<![\w.])([A-Z][A-Z0-9_]+)((?:\s*\.add(?:Product|Specialty)\((?:[^;])*?)+);", mbp):
    key = "magicbees.species" + canon(MB_UID.get(m.group(1), m.group(1)))
    prev = SPECIES.get(key, ("MagicBees", []))[1]
    SPECIES[key] = ("MagicBees", prev + collect(m.group(2)))
_gd = strip_comments(rd("gd", "assets", "gendustry", "config", "bees_color.cfg")
                     + rd("gd", "assets", "gendustry", "config", "bees_patreon.cfg"))
for m in re.finditer(r"cfg (\w+) \{(?:(?!cfg \w+ \{).)*?Products = DropsList\(([^)]*)\)\s*Specialty = DropsList\(([^)]*)\)",
                     _gd, flags=re.S):
    prods = [(it, float(c) / 100, False) for c, it in re.findall(r"([\d.]+)%\s+(\S+)", strip_comments(m.group(2)))]
    prods += [(it, float(c) / 100, True) for c, it in re.findall(r"([\d.]+)%\s+(\S+)", strip_comments(m.group(3)))]
    SPECIES["gendustry.bee." + canon(m.group(1))] = ("Gendustry", prods)
SPECIES.setdefault("magicbees.speciestcessentia", ("MagicBees", []))  # no products in BeeProductHelper
SPECIES["computronics.speciesscummy"] = ("Computronics", [("ENV:Scummy specialty (Computronics forestry part #0)", 0.2, True)])

# ------------------------------------------------------------- live list
live = []
with open(os.path.join(REPO, "legacy", "bee_species.dat"), encoding="utf-8") as f:
    for name, uid in re.findall(r'name="([^"]+)",uid="([^"]+)"', f.read()):
        live.append((name, uid))
# the 18 base (hive) species are missing from the listAllSpecies dump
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
_have = {n for n, _ in live}
live += [(n, u) for n, u in BASE_UIDS.items() if n not in _have]


def uid_key(uid):
    head, _, tail = uid.rpartition(".")
    if uid.startswith("extrabees.species."):
        return "extrabees.species." + canon(tail)
    m = re.match(r"(gregtech\.bee\.species|gtpp\.bee\.species|forestry\.species|magicbees\.species|computronics\.species)(.*)", uid)
    if m:
        return m.group(1) + canon(m.group(2))
    if uid.startswith("gendustry.bee."):
        return "gendustry.bee." + canon(tail)
    return uid


def yields(prods):
    """-> rows [(item, pct, special)], notes"""
    agg, notes = {}, []
    for expr, ch, sp in prods:
        if ch is None:
            continue
        nm = name_item(expr)
        if nm[0] == OMIT:
            continue
        if nm[0] == "COMB":
            k = nm[1]
            lab = comb_label(k)
            if k not in RECIPES:
                notes.append("{:g}% {} (no centrifuge recipe)".format(round(ch * 100, 3), lab))
                continue
            got = False
            for it, c, cnt in RECIPES[k]:
                if it.startswith("COMB:"):
                    continue
                agg.setdefault((it, sp), 0)
                agg[(it, sp)] += ch * c * cnt
                got = True
            if not got:
                notes.append("{:g}% {} -> nothing".format(round(ch * 100, 3), lab))
            continue
        if nm[0].startswith("?"):
            UNRESOLVED.add(nm[0])
        agg.setdefault((nm[0], sp), 0)
        agg[(nm[0], sp)] += ch * nm[1]
    rows = sorted(((it, v * 100, sp) for (it, sp), v in agg.items()), key=lambda r: (r[2], -r[1]))
    return rows, notes


def pct(v):
    """expected items per 100 cycles as a %, or a count when >= 1 item/cycle"""
    if v >= 100:
        return "{:g}x".format(round(v / 100, 2))
    if v >= 10:
        return "{:g}%".format(round(v, 1))
    if v >= 1:
        return "{:g}%".format(round(v, 2))
    return "{:.2g}%".format(v)


lines = []
P = lines.append
P("# Bee product yields (combs centrifuged)")
P("")
P("Every bee species (" + str(len(live)) + ": the live listAllSpecies dump in legacy/bee_species.dat plus the 18 base species it leaves out) with its products as NEI")
P("would show them after the combs go through a centrifuge. Generated by `tools/bee_yields.py` from the mod")
P("sources at the GTNH 2.8.4 jar versions (GT5-Unofficial 5.09.51.482, ForestryMC 4.10.17, Binnie 2.5.24,")
P("MagicBees 2.9.4-GTNH, gendustry 1.9.4-GTNH, Computronics 1.9.3-GTNH).")
P("")
P("**How to read it.** Each % is the expected items per bee production cycle: the bee's product chance x the")
P("centrifuge output chance x the stack size (a comb at 30% whose recipe gives 2 dust at 50% = 30%);")
P("`4.5x` means 4.5 items per cycle on average.")
P("Beeswax, refractory/magic/soul/amnesic wax, honey drops and honeydew are left out. Combs whose centrifuge")
P("gives only those are listed as `-> nothing`. Speciality (★) products only drop while the bee is in its")
P("ideal climate/conditions. Products are before any production modifiers (frames, apiary upgrades, Speed).")
P("")
P("**GT combs without a centrifuge recipe** (chemical reactor / autoclave / fluid extractor only) show as")
P("`no centrifuge recipe`; GT++ combs are chemical-plant only.")
P("")
P("**Not checked:** recipe changes other GTNH mods or scripts make at runtime (NewHorizonsCoreMod etc.).")
P("Spot-check any surprising row in NEI. Several names (Diamond, Emerald, Ruby, Certus, Essentia, ...)")
P("are two different species from two mods: the Mod column tells them apart.")
P("")
P("| Bee | Mod | Yields | Combs with nothing useful |")
P("|---|---|---|---|")
missing = []
for name, uid in sorted(live, key=lambda x: x[0].lower()):
    k = uid_key(uid)
    if k not in SPECIES:
        missing.append((name, uid))
        continue
    mod, prods = SPECIES[k]
    rows, notes = yields(prods)
    ys = ", ".join(("★ " if sp else "") + pct(v) + " " + it for it, v, sp in rows) or "nothing"
    P("| {} | {} | {} | {} |".format(name, mod, ys, "; ".join(notes)))
P("")
if missing:
    P("## Not found in the sources (" + str(len(missing)) + ")")
    P("")
    for n, u in missing:
        P("- {} (`{}`)".format(n, u))
    P("")
if UNRESOLVED:
    P("## Item names the generator could not translate")
    P("")
    for u in sorted(UNRESOLVED):
        P("- `{}`".format(u[1:]))
sys.stdout.reconfigure(encoding="utf-8")
print("\n".join(lines))
print("species={} missing={} unresolved={}".format(len(live), len(missing), len(UNRESOLVED)), file=sys.stderr)

"""bee_traits.py: every bee species' default (template) traits, read from the installed mod jars.

    python -I -X utf8 tools/bee_traits.py            # writes tools/bee_traits.json

The templates are what a pure bee of a species carries before any breeding: speed, lifespan, fertility,
flowering, territory, tolerances, nocturnal / rain / cave, flower type and effect. Read straight from
the bytecode (javap) of the GTNH 2.8.4 jars, so they match the game exactly:

  - each mod builds a template as: the mod's default template -> the branch's alleles -> the
    species' alleles, every step a series of AlleleHelper.set(template, CHROMOSOME, value) calls
    (MagicBees writes genome[CHROMOSOME.ordinal()] = Allele.getBaseAllele("key") instead);
  - this script finds those calls in javap -c output and replays them in that order.

Needs a JDK (javap) and the instance's mods folder (MODS below). The result is committed, so the
other tools (bee_tree.py) don't need the jars.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import zipfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODS = ("C:/Users/Joseph Kan/AppData/Roaming/PrismLauncher/instances/GT_New_Horizons_2.8.4_Java_17-25/"
        ".minecraft/mods")
JARS = dict(gt="gregtech-5.09.51.482.jar", forestry="Forestry-4.10.17.jar", binnie="binnie-mods-2.5.24.jar",
            magic="magicbees-2.9.4-GTNH.jar", gendustry="gendustry-1.9.4-GTNH.jar",
            computronics="Computronics-1.9.3-GTNH.jar")
CHROMS = ["SPECIES", "SPEED", "LIFESPAN", "FERTILITY", "TEMPERATURE_TOLERANCE", "NOCTURNAL", "HUMIDITY_TOLERANCE",
          "TOLERANT_FLYER", "CAVE_DWELLING", "FLOWER_PROVIDER", "FLOWERING", "TERRITORY", "EFFECT"]

TMP = tempfile.mkdtemp(prefix="beetraits")
_jar_cache = {}


def javap(jar, cls, verbose=False):
    """javap -c -p (and -v) text of one class from one jar"""
    key = (jar, cls, verbose)
    if key not in _jar_cache:
        out = os.path.join(TMP, jar)
        path = cls.replace(".", "/") + ".class"
        zipfile.ZipFile(os.path.join(MODS, JARS[jar])).extract(path, out)
        args = ["javap", "-c", "-p"] + (["-v"] if verbose else []) + [os.path.join(out, path)]
        _jar_cache[key] = subprocess.run(args, capture_output=True, text=True, check=True).stdout
    return _jar_cache[key]


def classes(jar, prefix):
    return [n[:-6] for n in zipfile.ZipFile(os.path.join(MODS, JARS[jar])).namelist()
            if n.startswith(prefix) and n.endswith(".class")]


def methods(text):
    """method header line -> its instruction lines"""
    out, cur = {}, None
    for line in text.splitlines():
        if re.match(r"^  \S.*\);$", line) or re.match(r"^  static \{\};$", line):
            cur = line.strip()
            out[cur] = []
        elif cur and re.match(r"^\s+\d+: ", line):
            out[cur].append(line.strip())
    return out


def method(text, name):
    """the instructions of the first method whose name (before '(') is name"""
    for head, ins in methods(text).items():
        m = re.search(r"([\w$<>]+)\(", head)
        if m and m.group(1) == name:
            return ins
    raise KeyError(name)


def token(ins):
    """one instruction -> a value token, or None"""
    m = re.search(r"// Field (\S+?):", ins)
    if ins.split()[1] == "getstatic" and m:
        return ("field", m.group(1))
    m = re.match(r"\d+: (iconst_(\d)|bipush\s+(-?\d+)|sipush\s+(-?\d+))", ins)
    if m:
        return ("int", int(m.group(2) or m.group(3) or m.group(4)))
    m = re.search(r"// String (.*)$", ins)
    if m:
        return ("str", m.group(1))
    m = re.search(r"// (?:float|double) (\S+)", ins)
    if m:
        return ("num", float(m.group(1).rstrip("fd")))
    m = re.search(r"// (?:Interface)?Method (\S+?):", ins)
    if m:
        return ("call", m.group(1))
    return None


def sets(ins):
    """[(chromosome, value)] in order, from AlleleHelper.set(...) calls and genome[CHROM.ordinal()] = x"""
    out, toks = [], []
    for i in ins:
        t = token(i)
        is_set = (" invoke" in i and re.search(r"Method \S*(AlleleHelper|IAlleleHelper)\S*\.set:", i)) or \
            i.split()[1] == "aastore"
        if not is_set:
            if t:
                toks.append(t)
            continue
        ci = max((k for k, x in enumerate(toks) if x[0] == "field" and "EnumBeeChromosome." in x[1]), default=None)
        if ci is not None:
            chrom = toks[ci][1].rsplit(".", 1)[1]
            val = [x for x in toks[ci + 1:] if not (x[0] == "call" and x[1].endswith(".ordinal"))]
            out.append((chrom, val))
        toks = []
    return out


# ------------------------------------------------------------- value names
FLOWERS = {"VANILLA": "Flowers", "NETHER": "Nether", "CACTI": "Cacti", "MUSHROOMS": "Mushroom", "END": "End",
           "JUNGLE": "Jungle", "SNOW": "Snow", "WHEAT": "Wheat", "GOURD": "Gourd", "LILIES": "Lilies"}


def value(chrom, val):
    """a token list -> a readable allele value"""
    if not val:
        return None
    t = val[-1] if val[-1][0] != "call" or len(val) == 1 else val[-1]
    for x in val:
        if x[0] == "field" and "EnumAllele$" in x[1]:
            cat, v = x[1].split("EnumAllele$", 1)[1].split(".")
            if cat == "Flowers":
                return FLOWERS.get(v, v.title())
            return v.replace("_", " ").title()
    if chrom in ("NOCTURNAL", "TOLERANT_FLYER", "CAVE_DWELLING") and val[0][0] == "int":
        return bool(val[0][1])
    strs = [x[1] for x in val if x[0] == "str"]
    if strs:
        return strs[-1]
    fields = [x[1] for x in val if x[0] == "field"]
    if fields:
        return fields[-1].rsplit(".", 1)[-1]
    calls = [x[1] for x in val if x[0] == "call"]
    return calls[-1].rsplit(".", 1)[-1] if calls else repr(t)


def norm(chrom, v):
    """one spelling for every mod: 'speedSlowest' / 'forestry.speedSlowest' / 'SLOWEST' -> 'Slowest'"""
    if isinstance(v, bool) or v is None:
        return v
    v = re.sub(r"^\w+\.", "", str(v))                     # forestry.speedFast, extrabees.flower.rock
    if v in ("boolTrue", "boolFalse"):
        return v == "boolTrue"
    v = re.sub(r"^(speed|lifespan|fertility|flowering|territory|tolerance|flowers|effect|bool)(?=[A-Z0-9])", "", v)
    v = v.replace("_", " ")
    v = re.sub(r"(?<=[a-z])(?=[A-Z0-9])", " ", v)            # Both1 -> Both 1, NodeConversion -> Node Conversion
    v = re.sub(r"(?<=[A-Za-z])(?=\d)", " ", v)
    v = " ".join(w if w.isupper() and len(w) <= 3 and w not in ("UP", "ALL") else w.capitalize() for w in v.split())
    if chrom == "FLOWER_PROVIDER":
        v = FLOWERS.get(v.upper(), v)
    if chrom == "TERRITORY" and v == "Default":
        v = "Average"
    return v


def apply(tpl, pairs):
    for chrom, val in pairs:
        if chrom != "SPECIES":
            v = norm(chrom, value(chrom, val))
            if v is not None:
                tpl[chrom] = v
    return tpl


def bootstraps(vtext):
    """InvokeDynamic bootstrap index -> the lambda method name it points at"""
    out, cur = {}, None
    sec = vtext.split("BootstrapMethods:", 1)[-1]
    for line in sec.splitlines():
        m = re.match(r"^\s+(\d+): #\d+ REF_invoke", line)
        if m:
            cur = int(m.group(1))
            continue
        m = re.search(r"REF_invoke\w+ \S+\.(lambda\$[\w$]+):", line)
        if m and cur is not None and cur not in out:
            out[cur] = m.group(1)
    return out


def enum_constants(clinit, owner):
    """walk an enum's <clinit>: [(CONSTANT, [tokens], [invokedynamic indexes], new-class)] per constant"""
    out, toks, dyn, newcls = [], [], [], None
    for i in clinit:
        m = re.search(r"// class (\S+)$", i)
        if i.split()[1] == "new" and m:
            if newcls is None and (m.group(1) == owner or m.group(1).startswith(owner + "$")):
                toks, dyn, newcls = [], [], m.group(1)
            continue
        m = re.search(r"invokedynamic #\d+,\s+0\s+// InvokeDynamic #(\d+):", i)
        if m:
            dyn.append(int(m.group(1)))
            continue
        m = re.search(r"putstatic .*// Field (\w+):L" + re.escape(owner) + ";", i)
        if m and newcls:
            out.append((m.group(1), toks, dyn, newcls))
            newcls = None
            continue
        t = token(i)
        if t and newcls:
            toks.append(t)
    return out


def gt_like(jar, beecls, branchcls, uidfmt):
    """GT and GT++: enum(branch, name, ..., Consumer species, Consumer<IAllele[]> template, Consumer mutations)"""
    btext, bv = javap(jar, branchcls), javap(jar, branchcls, True)
    default = apply({}, sets(method(btext, "getDefaultTemplate")))
    bboot = bootstraps(bv)
    branch = {}
    for name, toks, dyn, _ in enum_constants(methods(btext)["static {};"], branchcls.replace(".", "/")):
        tpl = dict(default)
        if dyn:
            apply(tpl, sets(method(btext, bboot[dyn[0]])))
        branch[name] = tpl
    text, v = javap(jar, beecls), javap(jar, beecls, True)
    boot = bootstraps(v)
    out = {}
    for const, toks, dyn, newcls in enum_constants(methods(text)["static {};"], beecls.replace(".", "/")):
        br = next(x[1].rsplit(".", 1)[1] for x in toks if x[0] == "field" and branchcls.split(".")[-1] in x[1])
        strs = [x[1] for x in toks if x[0] == "str"]
        tpl = dict(branch[br])
        if len(dyn) >= 2:
            apply(tpl, sets(method(text, boot[dyn[1]])))
        out[const] = tpl
        if len(strs) > 1:
            out[strs[1]] = tpl
    return out


def try_sets(jar, cls, name):
    try:
        return sets(method(javap(jar, cls), name))
    except (KeyError, subprocess.CalledProcessError):
        return []


BRANCHES = {}   # "owner/path.BRANCH" -> template, filled as each mod's branches are read


def subclass_enum(jar, beecls, branchcls, branch_method, bee_method, default_cls, default_method):
    """Forestry / ExtraBees: enum constants are anonymous subclasses overriding the template methods"""
    default = apply({}, sets(method(javap(jar, default_cls), default_method)))
    bown = branchcls.replace(".", "/")
    branch = {}
    for name, toks, dyn, newcls in enum_constants(methods(javap(jar, branchcls))["static {};"], bown):
        tpl = apply(dict(default), try_sets(jar, branchcls, branch_method))  # a shared override, if any
        if newcls != bown:
            apply(tpl, try_sets(jar, newcls.replace("/", "."), branch_method))
        branch[name] = tpl
        BRANCHES[bown + "." + name] = tpl
    own = beecls.replace(".", "/")
    out = {}
    for const, toks, dyn, newcls in enum_constants(methods(javap(jar, beecls))["static {};"], own):
        br = next((x[1] for x in toks if x[0] == "field" and x[1] in BRANCHES), None)
        tpl = dict(BRANCHES.get(br, default))
        if newcls != own:
            apply(tpl, try_sets(jar, newcls.replace("/", "."), bee_method))
        out[const] = tpl
    return out


def forestry():
    return subclass_enum("forestry", "forestry.apiculture.genetics.BeeDefinition",
                      "forestry.apiculture.genetics.BeeBranchDefinition", "setBranchProperties", "setAlleles",
                      "forestry.apiculture.genetics.BeeBranchDefinition", "getDefaultTemplate")


def extrabees():
    return subclass_enum("binnie", "binnie.extrabees.genetics.ExtraBeeDefinition",
                         "binnie.extrabees.genetics.ExtraBeeBranchDefinition", "setBranchProperties", "setAlleles",
                         "binnie.extrabees.genetics.ExtraBeeBranchDefinition", "getDefaultTemplate")


def magicbees():
    """MagicBees: BeeSpecies.setupBeeSpecies pairs each species with a BeeGenomeManager.getTemplateX(); each
    getTemplateX starts from another template (usually getTemplateModBase) and overwrites genome slots"""
    gm = methods(javap("magic", "magicbees.bees.BeeGenomeManager"))
    by = {re.search(r"(\w+)\(", h).group(1): ins for h, ins in gm.items()}
    memo = {}

    def resolve(name):
        if name not in memo:
            ins = by[name]
            tpl = {}
            for i in ins:
                m = re.search(r"Method (?:magicbees/bees/BeeGenomeManager\.)?(getTempla[ct]e\w*):", i)
                if m and " invokestatic" in " " + i.split(None, 1)[1] and m.group(1) != name:
                    tpl = dict(resolve(m.group(1)))
                    break
            apply(tpl, sets(ins))
            if any("addRainResist" in i for i in ins):
                tpl["TOLERANT_FLYER"] = True
            memo[name] = tpl
        return memo[name]

    sp = methods(javap("magic", "magicbees.bees.BeeSpecies"))
    names = {c: ([x[1] for x in toks if x[0] == "str"] + [c, c])[1]
             for c, toks, _, _ in enum_constants(sp["static {};"], "magicbees/bees/BeeSpecies")}
    out, cur = {}, None
    for i in sp["public static void setupBeeSpecies();"]:
        m = re.search(r"getstatic .*// Field (\w+):Lmagicbees/bees/BeeSpecies;", i)
        if m:
            cur = m.group(1)
        m = re.search(r"BeeGenomeManager\.(getTempla[ct]e\w+):", i)  # sic: MagicBees spells one getTemplaceTCVoid
        if m and cur:
            out[names.get(cur, cur)] = out[cur] = resolve(m.group(1))
            cur = None
    return out


def gendustry(forestry_by_uid):
    """Gendustry's bees are config: cfg <name> { ... cfg Traits { Base = "<species uid>"  Trait = "<allele uid>" } }"""
    z = zipfile.ZipFile(os.path.join(MODS, JARS["gendustry"]))
    out = {}
    for f in ("assets/gendustry/config/bees_color.cfg", "assets/gendustry/config/bees_patreon.cfg"):
        text = re.sub(r"//.*", "", z.read(f).decode("utf-8"))
        for name, body in re.findall(r"cfg (\w+) \{((?:[^{}]|\{[^{}]*\})*)\}", text):
            tr = re.search(r"cfg Traits \{([^}]*)\}", body)
            if not tr:
                continue
            kv = dict(re.findall(r"(\w+)\s*=\s*\"([^\"]+)\"", tr.group(1)))
            tpl = dict(forestry_by_uid.get(kv.pop("Base", ""), {}))
            for k, v in kv.items():
                chrom = k.upper()
                tpl[chrom] = norm(chrom, v)
            out[name] = tpl
    return out


def computronics(fo):
    """Computronics' one bee (Scummy): Exotic's template with IntegrationForestry.getScummyTemplate's sets"""
    tpl = dict(fo["EXOTIC"])
    t = javap("computronics", "pl.asie.computronics.integration.forestry.IntegrationForestry")
    apply(tpl, sets(method(t, "getScummyTemplate")))
    return {"Scummy": tpl}


TRAITS = ["SPEED", "LIFESPAN", "FERTILITY", "FLOWERING", "TERRITORY", "TEMPERATURE_TOLERANCE",
          "HUMIDITY_TOLERANCE", "NOCTURNAL", "TOLERANT_FLYER", "CAVE_DWELLING", "FLOWER_PROVIDER", "EFFECT"]


def build():
    """species uid (as in legacy/bee_species.dat) -> template, for every species found"""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from bee_graph import canon, species
    fo, eb = forestry(), extrabees()
    mods = {
        "forestry.": fo, "extrabees.": eb, "magicbees.": magicbees(),
        "gregtech.": gt_like("gt", "gregtech.loaders.misc.GTBeeDefinition", "gregtech.loaders.misc.GTBranchDefinition",
                             "{}"),
        "gtpp.": gt_like("gt", "gtPlusPlus.xmod.forestry.bees.registry.GTPP_BeeDefinition",
                         "gtPlusPlus.xmod.forestry.bees.registry.GTPP_BranchDefinition", "{}"),
    }
    mods["computronics."] = computronics(fo)
    mods["gendustry."] = gendustry({"forestry.species" + k.title(): v for k, v in fo.items()})
    out, miss = {}, []
    for (name, mod), d in sorted(species.items()):
        uid = d["uid"]
        src = next((v for p, v in mods.items() if uid.startswith(p)), {})
        tail = re.sub(r"^(?:bee\.)?(?:species\.?)?", "", uid.split(".", 1)[1])
        want = {canon(tail), canon(name), canon(tail).replace("bot", "", 1)}
        hit = next((v for k, v in src.items() if canon(k) in want), None)
        if hit:
            out[uid] = {t: hit.get(t) for t in TRAITS}
        else:
            miss.append(uid)
    return out, miss


if __name__ == "__main__" and "--magic" in sys.argv:
    mb = magicbees()
    print(len(mb))
    for k in ["Mystical", "Attuned", "Infernal", "Oblivion", "Botanic", "Fluix"]:
        print(k, mb.get(k))

if __name__ == "__main__" and "--eb" in sys.argv:
    f = forestry()
    e = extrabees()
    print(len(f), len(e))
    for k in ["ARID", "ROCK", "BASALT", "UNSTABLE", "CLAY", "WATER", "RUBY"]:
        print(k, e.get(k))

if __name__ == "__main__" and "--gt" in sys.argv:
    gt = gt_like("gt", "gregtech.loaders.misc.GTBeeDefinition", "gregtech.loaders.misc.GTBranchDefinition",
                 "gregtech.bee.species{}")
    print(len(gt))
    for k in list(gt)[:5] + ["gregtech.bee.speciesPlatinum"]:
        print(k, gt.get(k))


if __name__ == "__main__" and len(sys.argv) == 1:
    data, miss = build()
    with open(os.path.join(REPO, "tools", "bee_traits.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(data, fh, indent=0, sort_keys=True, ensure_ascii=False)
    print("templates={} missing={}: {}".format(len(data), len(miss), miss), file=sys.stderr)

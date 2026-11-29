"""GregTech bee production speeds, read from the GTNH gregtech jar.

The species templates in legacy/bee_templates.dat come from the Forestry,
Binnie and MagicBees source repos only: none of GregTech's 184 bees. Their
alleles are compiled into gregtech/loaders/misc/GTBeeDefinition.class; GT also
adds its own speed alleles (GTBees.class): speedBlinding = 2.0 (Magic Bees'
magicbees.speedBlinding when present), speedAccelerated / superSpeed = 4.0,
speedUnproductive = 0.0. Forestry's own top is Fastest (1.7).

usage: python -I tools/gt_bee_speeds.py [path/to/gregtech.jar]
needs javap (a JDK). Prints every GT bee faster than Normal.
Method: the 184 allele lambdas (IAllele[] parameter) appear in the class in
the same order as the 184 enum constants; zipped together (Enderium ->
Blinding, as known in-game, confirms the alignment).
"""
import os, re, subprocess, sys, tempfile, zipfile

JAR = sys.argv[1] if len(sys.argv) > 1 else os.path.expandvars(
    r"%APPDATA%\PrismLauncher\instances\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\mods\gregtech-5.09.51.482.jar")
JAVAP = r"C:\Program Files\Java\jdk-17\bin\javap.exe"

with tempfile.TemporaryDirectory() as d:
    with zipfile.ZipFile(JAR) as z:
        z.extract("gregtech/loaders/misc/GTBeeDefinition.class", d)
    txt = subprocess.run([JAVAP, "-c", "-p", os.path.join(d, "gregtech/loaders/misc/GTBeeDefinition.class")],
                         capture_output=True, text=True, errors="replace").stdout
blocks = re.split(r"\n  (?=(?:private|public|static|protected)[^\n]*\);\n)", txt)
allele = {}
for b in blocks:
    m = re.match(r"(?:private |public )?static void lambda\$static\$(\d+)\(forestry\.api\.genetics\.IAllele\[\]\);", b.strip())
    if not m:
        continue
    n = int(m.group(1))
    speed = None
    for line in b.splitlines():
        if "GTBees.speedBlinding" in line: speed = "BLINDING (2.0)"
        if "GTBees.superSpeed" in line: speed = "ACCELERATED (4.0)"
        mm = re.search(r"EnumAllele\$Speed\.(\w+)", line)
        if mm and "Speed:" in line or (mm and "getstatic" in line and "Speed." in line):
            speed = mm.group(1)
    allele[n] = speed

# enum constant order from the class header field list: "public static final gregtech.loaders.misc.GTBeeDefinition NAME;"
names = re.findall(r"public static final gregtech\.loaders\.misc\.GTBeeDefinition (\w+);", txt)
idx = sorted(allele)
print("enum constants:", len(names), " allele lambdas:", len(idx))
pairs = list(zip(names, idx))
fast = [(n, allele[i]) for n, i in pairs if allele[i] and allele[i] not in ("SLOWEST", "SLOWER", "SLOW", "NORMAL")]
for n, s in fast:
    print(f"{n:24s} {s}")

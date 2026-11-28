"""Pretty-print the pen snapshot written by dumpstate.lua (Debug Card).

usage: python -I pen_report.py [pen_state.json] [--save <save_dir>]
Defaults point at the live GTNH save. Read-only.
"""
import gzip, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from list_te import read_nbt  # noqa: E402

SAVE = (r"C:\Users\Joseph Kan\AppData\Roaming\PrismLauncher\instances"
        r"\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\saves\minecraft_slice")
STATE = os.path.join(SAVE, "opencomputers", "54bf8083-5f90-43ed-9c43-dc2260ca6bf1",
                     "home", "manhat", "pen_state.json")


def item_names(save):
    lvl = read_nbt(gzip.open(os.path.join(save, "level.dat")).read())
    out = {}
    for e in lvl[1]["FML"][1][1]["ItemData"][1][2]:
        d = e[1]
        k, v = d["K"][1], d["V"][1]
        if k.startswith("\x02"):
            out[v] = k[1:]
    return out


def species(uid):
    return (uid or "?").split("species")[-1] if uid else "?"


def describe(it, names):
    iid = it.get("id", it.get("Item"))
    name = names.get(iid, str(iid))
    short = name.split(":")[-1]
    cnt = it.get("Count")
    slot = it.get("Slot", "")
    tag = it.get("tag") or {}
    g = (tag.get("Genome") or {}).get("Chromosomes") or []
    if g:
        c0 = next((c for c in g if c.get("Slot", 0) == 0), g[0])
        a, b = species(c0.get("UID0")), species(c0.get("UID1"))
        purity = "PURE" if a == b else "hyb"
        role = {"beeDroneGE": "D", "beePrincessGE": "P", "beeQueenGE": "Q"}.get(short, short)
        an = "" if tag.get("IsAnalyzed") else " (unanalyzed)"
        return f"slot {slot:>3}: {role} {a}/{b} {purity} x{cnt}{an}"
    return f"slot {slot:>3}: {short} x{cnt}"


def main():
    args = sys.argv[1:]
    path = args[0] if args and not args[0].startswith("--") else STATE
    save = args[args.index("--save") + 1] if "--save" in args else SAVE
    names = item_names(save)
    data = json.load(open(path, encoding="utf-8"))
    for blk in data.get("blocks", []) + data.get("robots", []):
        items = blk.get("items") or []
        print(f"== {blk['name']} ({blk['x']},{blk['y']},{blk['z']}) {blk.get('te', '-')} items={len(items)}")
        for e in items:
            print("   " + e["path"].ljust(28)[:28] + " " + describe(e["item"], names))


if __name__ == "__main__":
    main()

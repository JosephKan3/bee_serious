"""Diff what the robot's log BELIEVES is in cargo against what is REALLY
there (the Debug Card snapshot from dumpstate.lua).

usage: python -I compare_cargo.py [--log bee_keeper.log] [--state pen_state.json]

Reads the LAST `[sched-diag] ... | cargo: ...` line of the current run (the
legacy scheduler's view of cargo) and compares every slot it lists against
the robot's real inventory. Prints MATCH / MISMATCH / MISSING per slot.

Caveats (by design of the legacy diag line, not this tool):
  - the diag line only lists cargo bees relevant to that site's job, so
    real slots it doesn't mention are reported as "unlisted", not errors;
  - the snapshot is taken later than the log line, so a slot that changed
    in between shows as a mismatch -- take the dump right after a log line.
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from pen_report import SAVE, STATE, item_names, species  # noqa: E402

LOG = os.path.join(SAVE, "opencomputers", "b92dcee9-d7db-4d6f-9529-6a449bef81cc",
                   "home", "bee_keeper.log")
CARGO_RE = re.compile(r"s(\d+):(\w+)\[(\w+)/(\w+)\](PURE|hyb)([PDQ]) x(\d+)")


def last_cargo_line(path):
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    start = max((i for i, l in enumerate(lines) if l.startswith("===== run started")), default=0)
    for l in reversed(lines[start:]):
        if "[sched-diag]" in l and "cargo:" in l:
            return l
    return None


def real_cargo(state_path, names):
    data = json.load(open(state_path, encoding="utf-8"))
    # Billy = the robot that actually holds items (a second, empty robot exists nearby)
    robots = sorted(data.get("robots", []), key=lambda r: -len(r.get("items") or []))
    if not robots:
        return None, {}
    bot = robots[0]
    out = {}
    for e in bot.get("items") or []:
        if "robotSlot" not in e:
            continue
        it = e["item"]
        tag = it.get("tag") or {}
        chrom = (tag.get("Genome") or {}).get("Chromosomes") or []
        c0 = next((c for c in chrom if c.get("Slot", 0) == 0), chrom[0] if chrom else {})
        short = names.get(it.get("id"), str(it.get("id"))).split(":")[-1]
        role = {"beeDroneGE": "D", "beePrincessGE": "P", "beeQueenGE": "Q"}.get(short)
        out[e["robotSlot"]] = {
            "role": role, "name": short, "count": it.get("Count"),
            "a": species(c0.get("UID0")) if chrom else None,
            "b": species(c0.get("UID1")) if chrom else None,
        }
    return bot, out


def main():
    args = sys.argv[1:]
    log = args[args.index("--log") + 1] if "--log" in args else LOG
    state = args[args.index("--state") + 1] if "--state" in args else STATE
    line = last_cargo_line(log)
    if not line:
        print("no [sched-diag] cargo line in the current run yet")
        return 1
    print("log line:", line[:160] + ("..." if len(line) > 160 else ""))
    bot, real = real_cargo(state, item_names(SAVE))
    if bot is None:
        print("no robot in snapshot")
        return 1
    print(f"robot at ({bot['x']},{bot['y']},{bot['z']}), {len(real)} real cargo slots\n")
    believed = {}
    for m in CARGO_RE.finditer(line.split("cargo:", 1)[1]):
        slot, _, a, b, pur, role, cnt = m.groups()
        believed[int(slot)] = {"a": a, "b": b, "role": role, "count": int(cnt), "pure": pur == "PURE"}
    bad = 0
    for slot in sorted(believed):
        bel, got = believed[slot], real.get(slot)
        want = f"{bel['role']} {bel['a']}/{bel['b']} x{bel['count']}"
        if not got:
            print(f"  s{slot:<3} MISSING   log={want}  real=empty"); bad += 1; continue
        have = f"{got['role']} {got['a']}/{got['b']} x{got['count']}"
        ok = (got["role"] == bel["role"] and got["a"] == bel["a"] and got["b"] == bel["b"]
              and got["count"] == bel["count"])
        bad += 0 if ok else 1
        print(f"  s{slot:<3} {'MATCH   ' if ok else 'MISMATCH'}  log={want}  real={have}")
    unlisted = [s for s in sorted(real) if s not in believed]
    if unlisted:
        print("\n  unlisted real slots (not part of this job's diag line):")
        for s in unlisted:
            g = real[s]
            desc = f"{g['role']} {g['a']}/{g['b']}" if g["role"] else g["name"]
            print(f"    s{s:<3} {desc} x{g['count']}")
    print(f"\n{bad} divergence(s) among {len(believed)} logged slots")
    return 0


if __name__ == "__main__":
    sys.exit(main())

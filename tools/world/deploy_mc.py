"""Deploy the rewrite (core/ + mc/) onto the in-game robot's disk.

usage: python -I deploy_mc.py          (dry run: lists what would be copied)
       python -I deploy_mc.py --go     (copy)

Copies every non-test .lua under core/ and mc/ into the robot's home,
keeping the same relative paths, so `require("core.engine.engine")` resolves
on OpenOS exactly like it does in the repo. Only ever writes inside
<home>/core and <home>/mc -- the legacy program's files in <home> are never
touched (mc/world/robot_world.lua calls into them). The robot must be
rebooted / the program restarted to pick up new code.
"""
import os, shutil, sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ROBOT_HOME = (r"C:\Users\Joseph Kan\AppData\Roaming\PrismLauncher\instances"
              r"\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\saves\minecraft_slice"
              r"\opencomputers\b92dcee9-d7db-4d6f-9529-6a449bef81cc\home")
TREES = ["core", "mc"]


def files():
    for tree in TREES:
        for root, _, names in os.walk(os.path.join(REPO, tree)):
            for n in sorted(names):
                if n.endswith(".lua") and not n.endswith("_test.lua"):
                    src = os.path.join(root, n)
                    yield src, os.path.relpath(src, REPO)


def main():
    go = "--go" in sys.argv
    home = ROBOT_HOME
    if not os.path.isdir(home):
        print("robot home not found:", home)
        return 1
    total = 0
    for src, rel in files():
        dst = os.path.join(home, rel)
        assert os.path.commonpath([dst, home]) == home and rel.split(os.sep)[0] in TREES
        same = os.path.exists(dst) and open(dst, "rb").read() == open(src, "rb").read()
        print(("  same  " if same else ("  copy  " if go else "  would ")) + rel)
        if go and not same:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(src, dst)
        total += os.path.getsize(src)
    print(f"{'deployed' if go else 'dry run'}: {total/1024:.0f} KiB to {home}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

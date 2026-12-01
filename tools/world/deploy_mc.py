"""Deploy the rewrite (core/ + mc/) onto the in-game robot's disk.

usage: python -I deploy_mc.py          (dry run: lists what would be copied)
       python -I deploy_mc.py --go     (copy to Billy, pen 1)
       python -I deploy_mc.py --go --pen pen2   (or --pen bob: pen 2's robot)
       python -I deploy_mc.py --go --pen watson (also foundation/: the dislocator)

Copies every non-test .lua under core/ and mc/ into the robot's home,
keeping the same relative paths, so `require("core.engine.engine")` resolves
on OpenOS exactly like it does in the repo. Only ever writes inside
<home>/core and <home>/mc -- the legacy program's files in <home> are never
touched (mc/world/robot_world.lua calls into them). The robot must be
rebooted / the program restarted to pick up new code.
"""
import os, shutil, sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pens import robot_home
TREES = ["core", "mc"]
# foundation/ (the transvector dislocator) goes ONLY to robots that have one:
# its config switches mc/run's foundation routing on
FOUNDATION_ROBOTS = {"watson", "sherlock", "mycroft", "hudson", "lestrade"}


def files(trees=TREES):
    for tree in trees:
        for root, _, names in os.walk(os.path.join(REPO, tree)):
            for n in sorted(names):
                if n.endswith(".lua") and not n.endswith("_test.lua"):
                    src = os.path.join(root, n)
                    yield src, os.path.relpath(src, REPO)


def main():
    go = "--go" in sys.argv
    pen = sys.argv[sys.argv.index("--pen") + 1] if "--pen" in sys.argv else "pen1"
    home = robot_home(pen)
    trees = TREES + (["foundation"] if pen in FOUNDATION_ROBOTS else [])
    if not os.path.isdir(home):
        print("robot home not found:", home)
        return 1
    total = 0
    for src, rel in files(trees):
        dst = os.path.join(home, rel)
        assert os.path.commonpath([dst, home]) == home and rel.split(os.sep)[0] in trees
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

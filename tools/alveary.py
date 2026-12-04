"""alveary.py: the cheapest Forestry alveary build for a climate, in a Plains pen.

Numbers from Forestry 4.10.17 (the installed jar): AlvearyController.applyChange multiplies each
component's per-tick change by 20 and clamps the result to the component's bounds; the change is
rebuilt from zero every tick, so components simply add up.

  part                     temperature            humidity
  heater                   +0.3  (bounds 0..3.5)  -
  fan                      -0.2  (bounds -1..2.5) -
  hygroregulator, water    -0.1  (bounds 0..2)    +0.2 (bounds 0..1)
  hygroregulator, lava     +0.1  (bounds 0..2)    -0.2 (bounds 0..1)

Bands (EnumTemperature / EnumHumidity): Icy <= 0 < Cold <= 0.35 < Normal <= 0.85 < Warm <= 1.0 < Hot;
Arid < 0.3 <= Normal <= 0.85 < Damp. Hellish can't be reached by heat: it needs an ExtraBees Alveary
Stimulator with a Nether circuit (HELLISH modifier) and a total temperature change >= 0.
Crushed ice (the third hygroregulator fluid) is left out: water does the job.
"""
import itertools
from fractions import Fraction as F

BASE_T, BASE_H = F(8, 10), F(4, 10)   # Plains (Normal / Normal)
TEMPS = ["Icy", "Cold", "Normal", "Warm", "Hot", "Hellish"]
HUMS = ["Arid", "Normal", "Damp"]

# kind -> (temp change, temp bounds, humidity change, humidity bounds)
PART = {
    "heater": (F(3, 10), (F(0), F(7, 2)), None, None),
    "fan": (F(-2, 10), (F(-1), F(5, 2)), None, None),
    "water": (F(-1, 10), (F(0), F(2)), F(2, 10), (F(0), F(1))),
    "lava": (F(1, 10), (F(0), F(2)), F(-2, 10), (F(0), F(1))),
}


def _apply(base, cur, extra, lo, hi):
    bounded = max(lo, min(base + cur + extra, hi)) - base
    return max(cur, bounded) if extra > 0 else min(cur, bounded)


def _run(order, counts):
    t = h = F(0)
    for kind in order:
        dt, tb, dh, hb = PART[kind]
        for _ in range(counts[kind]):
            if dh is not None:
                h = _apply(BASE_H, h, dh, *hb)
            t = _apply(BASE_T, t, dt, *tb)
    return t, h


def temp_band(v):
    return "Hot" if v > 1 else "Warm" if v > F(85, 100) else "Normal" if v > F(35, 100) else \
        "Cold" if v > 0 else "Icy"


def hum_band(v):
    return "Damp" if v > F(85, 100) else "Normal" if v >= F(3, 10) else "Arid"


def climate_of(counts, nether=False):
    """the climate this build gives, or None when it depends on the order the parts tick in"""
    seen = set()
    for order in itertools.permutations(PART):
        t, h = _run(order, counts)
        tb = "Hellish" if nether and t >= 0 else temp_band(BASE_T + t)
        seen.add((tb, hum_band(BASE_H + h)))
    return seen.pop() if len(seen) == 1 else None


def _builds():
    out = []
    for nh, nf, nw, nl in itertools.product(range(7), range(7), range(5), range(3)):
        if nw and nl:
            continue
        counts = dict(heater=nh, fan=nf, water=nw, lava=nl)
        for nether in (False, True):
            c = climate_of(counts, nether)
            if c:
                out.append((nh + nf + nw + nl + nether, nw + nl, -nh, counts, nether, c))
    out.sort(key=lambda b: b[:3])
    best = {}
    for *_, counts, nether, c in out:
        best.setdefault(c, (counts, nether))
    return best


BEST = _builds()


def describe(counts, nether):
    bits = []
    for kind, word in (("heater", "heater"), ("fan", "fan"), ("water", "water hygro"), ("lava", "lava hygro")):
        n = counts[kind]
        if n:
            bits.append("{} {}{}".format(n, word, "s" if n > 1 and kind in ("heater", "fan") else ""))
    if nether:
        bits.append("Nether stimulator")
    return " + ".join(bits) or "nothing"


def build(temp, hum):
    """cheapest build text for (temperature, humidity) in a Plains pen"""
    b = BEST.get((temp, hum))
    return describe(*b) if b else "can't (no build)"


if __name__ == "__main__":
    for t in TEMPS:
        for h in HUMS:
            print("{:8} {:7} {}".format(t, h, build(t, h)))

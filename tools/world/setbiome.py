"""setbiome.py: set the biome of block columns in a 1.7.10 region file (stdlib only).

usage: python -I tools/world/setbiome.py <region.mca> x0 x1 z0 z1 <biomeId> [--go]

The WORLD MUST BE CLOSED (save & quit to title): a loaded chunk keeps its
biome array in memory and the game writes it back over this edit.
Without --go it only reports what each column holds now. With --go it keeps a
copy <region.mca>.bak-setbiome next to the file, then patches each chunk's
256-byte "Biomes" array in place (only the biome bytes change) and rewrites the
chunk into its own sectors (the chunk is recompressed; if it no longer fits its
sectors the tool stops without writing that chunk).

Biome ids here (vanilla + RWG config/RWG.cfg): 1 = Plains (vanilla),
226 = RWG Cold Plains, 227 = RWG Cold Forest, 231 = RWG Plains.
"""
import os
import shutil
import struct
import sys
import zlib

TAG = b"\x07\x00\x06Biomes\x00\x00\x01\x00"   # TAG_Byte_Array "Biomes", length 256


def chunk_loc(data, cx, cz):
    i = 4 * ((cx & 31) + (cz & 31) * 32)
    off = struct.unpack(">I", b"\0" + data[i:i + 3])[0]
    return off, data[i + 3]


def main(argv):
    if len(argv) < 6:
        print(__doc__)
        return 2
    path = argv[0]
    x0, x1, z0, z1, bid = (int(v) for v in argv[1:6])
    go = "--go" in argv
    data = bytearray(open(path, "rb").read())
    rx, rz = (int(p) for p in os.path.basename(path).split(".")[1:3])
    changed, seen = 0, {}
    chunks = {}
    for x in range(min(x0, x1), max(x0, x1) + 1):
        for z in range(min(z0, z1), max(z0, z1) + 1):
            assert x >> 9 == rx and z >> 9 == rz, "column %d,%d is not in this region" % (x, z)
            chunks.setdefault((x >> 4, z >> 4), []).append((x, z))
    patched = {}
    for (cx, cz), cols in sorted(chunks.items()):
        off, nsec = chunk_loc(data, cx, cz)
        if off == 0:
            print("chunk %d,%d not generated: skipped" % (cx, cz))
            continue
        ln = struct.unpack(">I", bytes(data[off * 4096:off * 4096 + 4]))[0]
        comp = data[off * 4096 + 4]
        assert comp == 2, "chunk %d,%d: compression %d, expected zlib" % (cx, cz, comp)
        raw = bytearray(zlib.decompress(bytes(data[off * 4096 + 5:off * 4096 + 4 + ln])))
        at = raw.find(TAG)
        assert at >= 0 and raw.find(TAG, at + 1) < 0, "chunk %d,%d: Biomes array not found once" % (cx, cz)
        base = at + len(TAG)
        for x, z in cols:
            i = base + (z & 15) * 16 + (x & 15)
            seen[raw[i]] = seen.get(raw[i], 0) + 1
            if raw[i] != bid:
                raw[i] = bid
                changed += 1
        patched[(cx, cz)] = (off, nsec, raw)
    print("columns now: " + ", ".join("biome %d x%d" % kv for kv in sorted(seen.items())))
    print("%d column(s) to change to biome %d in %d chunk(s)" % (changed, bid, len(patched)))
    if not go:
        print("dry run (add --go with the world CLOSED)")
        return 0
    shutil.copyfile(path, path + ".bak-setbiome")
    for (cx, cz), (off, nsec, raw) in patched.items():
        comp = zlib.compress(bytes(raw))
        need = len(comp) + 5
        if need > nsec * 4096:
            print("chunk %d,%d: %d bytes no longer fit %d sector(s): NOT written" % (cx, cz, need, nsec))
            continue
        blob = struct.pack(">I", len(comp) + 1) + b"\x02" + comp
        data[off * 4096:off * 4096 + nsec * 4096] = blob + b"\0" * (nsec * 4096 - len(blob))
    open(path, "wb").write(bytes(data))
    print("written (backup: %s.bak-setbiome)" % path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

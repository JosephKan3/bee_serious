"""Generate 1.7.10 /setblock commands that copy tile entities (with NBT) from
source positions onto target positions, reading the world save directly.
usage: python gen_reset.py <save_dir> <out_dir>
"""
import gzip, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from list_te import chunks, read_nbt

# fresh copy -> pen target (offset -5, 0, -3)
PAIRS = [
    ((-216, 78, -8),  (-221, 78, -11)),  # apiarist chest (storage 0,3)
    ((-216, 78, -9),  (-221, 78, -12)),  # apiarist chest
    ((-215, 78, -10), (-220, 78, -13)),  # apiary site1
    ((-214, 78, -12), (-219, 78, -15)),  # apiary site2
]

ORDER = os.environ.get('ORDER', 'be')  # GTNH Blocks16/Data16 are big-endian

def block_id_map(save):
    lvl = read_nbt(gzip.open(os.path.join(save, 'level.dat')).read())
    fml = lvl[1]['FML'][1][1]
    out = {}
    for e in fml['ItemData'][1][2]:
        d = e[1]; k = d['K'][1]; v = d['V'][1]
        if k.startswith('\x01'):  # \x01 = block, \x02 = item
            out[v] = k[1:]
    return out

def block_at(ch_level, x, y, z):
    for sec in ch_level['Sections'][1][2]:
        s = sec[1]
        if s['Y'][1] != y >> 4: continue
        i = ((y & 15) * 16 + (z & 15)) * 16 + (x & 15)
        if 'Blocks16' in s:  # NotEnoughIDs/EndlessIDs: 2 bytes per block
            b = s['Blocks16'][1][1]; m = s['Data16'][1][1]
            bo = 'little' if ORDER == 'le' else 'big'
            bid = int.from_bytes(bytes(v & 0xFF for v in b[2*i:2*i+2]), bo)
            meta = int.from_bytes(bytes(v & 0xFF for v in m[2*i:2*i+2]), bo)
            return bid, meta
        bid = s['Blocks'][1][1][i] & 0xFF
        if 'Add' in s:
            a = s['Add'][1][1][i >> 1] & 0xFF
            bid |= ((a >> 4) if i & 1 else (a & 15)) << 8
        dv = s['Data'][1][1][i >> 1] & 0xFF
        meta = (dv >> 4) if i & 1 else (dv & 15)
        return bid, meta
    return 0, 0

def snbt(tag):
    """1.7.10 JsonToNBT-compatible text: typed suffixes, quoted strings."""
    t, v = tag
    if t == 1: return f'{v}b'
    if t == 2: return f'{v}s'
    if t == 3: return f'{v}'
    if t == 4: return f'{v}L'
    if t == 5: return f'{v}f'
    if t == 6: return f'{v}d'
    if t == 7: return '[' + ','.join(f'{b}b' for b in v[1]) + ']'
    if t == 8:
        return '"' + v.replace('\\', '\\\\').replace('"', '\\"') + '"'
    if t == 9:
        et, items = v[1], v[2]
        return '[' + ','.join(f'{i}:' + snbt((et, it)) for i, it in enumerate(items)) + ']'
    if t == 10:
        return '{' + ','.join(f'{k}:{snbt(p)}' for k, p in v[1].items()) + '}'
    if t == 11: return '[' + ','.join(str(i) for i in v[1]) + ']'
    raise ValueError(t)

def main():
    save, out = sys.argv[1], sys.argv[2]
    ids = block_id_map(save)
    region = os.path.join(save, 'region', 'r.-1.-1.mca')
    want = {p[0] for p in PAIRS}
    found = {}
    for ch in chunks(region):
        lvl = ch[1]['Level'][1][1]
        tes = lvl.get('TileEntities')
        if not tes: continue
        for te in tes[1][2]:
            d = te[1]
            pos = (d['x'][1], d['y'][1], d['z'][1])
            if pos in want:
                bid, meta = block_at(lvl, *pos)
                found[pos] = (ids.get(bid, f'#{bid}'), meta, te)
    os.makedirs(out, exist_ok=True)
    for i, (src, dst) in enumerate(PAIRS, 1):
        name, meta, te = found[src]
        d = dict(te[1])
        d['x'] = (3, dst[0]); d['y'] = (3, dst[1]); d['z'] = (3, dst[2])
        nbt = snbt((10, ('compound', d)))
        cmd = f'/setblock {dst[0]} {dst[1]} {dst[2]} {name} {meta} replace {nbt}'
        path = os.path.join(out, f'cmd{i}_{dst[0]}_{dst[2]}.txt')
        open(path, 'w', encoding='utf-8').write(cmd)
        print(f'{src} -> {dst}: {name}:{meta} id={d["id"][1]} len={len(cmd)} -> {os.path.basename(path)}')

if __name__ == '__main__':
    main()

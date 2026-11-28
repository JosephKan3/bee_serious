"""List tile entities in a box from a 1.7.10 .mca region file (stdlib only).
usage: python list_te.py <region.mca> x0 x1 z0 z1 [--dump X Y Z]
"""
import struct, sys, zlib, gzip, io, json

def read_nbt(buf):
    f = io.BytesIO(buf)
    def rd(n): return f.read(n)
    def payload(t):
        if t == 1: return struct.unpack('>b', rd(1))[0]
        if t == 2: return struct.unpack('>h', rd(2))[0]
        if t == 3: return struct.unpack('>i', rd(4))[0]
        if t == 4: return struct.unpack('>q', rd(8))[0]
        if t == 5: return struct.unpack('>f', rd(4))[0]
        if t == 6: return struct.unpack('>d', rd(8))[0]
        if t == 7:
            n = struct.unpack('>i', rd(4))[0]; return ('bytes', list(struct.unpack('>%db' % n, rd(n))))
        if t == 8:
            n = struct.unpack('>H', rd(2))[0]; return rd(n).decode('utf-8', 'replace')
        if t == 9:
            et = rd(1)[0]; n = struct.unpack('>i', rd(4))[0]
            return ('list', et, [payload(et) for _ in range(n)])
        if t == 10:
            d = {}
            while True:
                tt = rd(1)[0]
                if tt == 0: return ('compound', d)
                nl = struct.unpack('>H', rd(2))[0]; name = rd(nl).decode('utf-8', 'replace')
                d[name] = (tt, payload(tt))
        if t == 11:
            n = struct.unpack('>i', rd(4))[0]; return ('ints', list(struct.unpack('>%di' % n, rd(4 * n))))
        raise ValueError('bad tag %d' % t)
    t = rd(1)[0]; nl = struct.unpack('>H', rd(2))[0]; rd(nl)
    return payload(t)

def chunks(path):
    data = open(path, 'rb').read()
    for i in range(1024):
        off = int.from_bytes(data[i*4:i*4+3], 'big'); cnt = data[i*4+3]
        if off == 0: continue
        start = off * 4096
        ln = struct.unpack('>I', data[start:start+4])[0]; comp = data[start+4]
        raw = data[start+5:start+4+ln]
        raw = zlib.decompress(raw) if comp == 2 else gzip.decompress(raw)
        yield read_nbt(raw)

def plain(v):
    """Convert parsed NBT to plain python for printing."""
    if isinstance(v, tuple):
        k = v[0]
        if k == 'compound': return {n: plain(p) for n, (t, p) in v[1].items()}
        if k == 'list': return [plain(x) for x in v[2]]
        return v[1]
    return v

def main():
    path = sys.argv[1]; x0, x1, z0, z1 = map(int, sys.argv[2:6])
    dump = None
    if '--dump' in sys.argv:
        i = sys.argv.index('--dump'); dump = tuple(map(int, sys.argv[i+1:i+4]))
    for ch in chunks(path):
        level = ch[1]['Level'][1][1]
        tes = level.get('TileEntities')
        if not tes: continue
        for te in tes[1][2]:
            d = te[1]
            x, y, z = d['x'][1], d['y'][1], d['z'][1]
            if not (x0 <= x <= x1 and z0 <= z <= z1): continue
            if dump:
                if (x, y, z) == dump: print(json.dumps(plain(te), indent=1)); return
                continue
            items = d.get('Items')
            n = len(items[1][2]) if items else '-'
            print(f"{x:5} {y:4} {z:5}  {d['id'][1]:40} items={n}")

if __name__ == '__main__':
    main()

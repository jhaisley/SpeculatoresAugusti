# /// script
# requires-python = ">=3.11"
# ///
"""Read-only recon over FalloutNV.esm: references by base EditorID pattern or own EditorID pattern,
with world position and exterior cell grid; and script-source search.
Usage: uv run build/recon/esm_refs.py refs <regex-on-base-or-ref-edid> [x y radius]
       uv run build/recon/esm_refs.py src <regex>"""
import re, struct, sys, zlib
ESM = r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data\FalloutNV.esm"
d = open(ESM, "rb").read()

def body(o):
    size, fl = struct.unpack_from("<II", d, o + 4)
    b = d[o + 24:o + 24 + size]
    if not fl & 0x40000: return b
    try: return zlib.decompress(b[4:])
    except zlib.error: return b""  # a few vanilla records fail the zlib checksum; none matter here

def subs(b):
    q = 0
    while q + 6 <= len(b):
        s, l = b[q:q + 4], struct.unpack_from("<H", b, q + 4)[0]
        yield s, b[q + 6:q + 6 + l]; q += 6 + l

edids, refs, srcs = {}, [], []
cellstack = []
def walk(o, e, cell=None):
    while o < e:
        sig = d[o:o + 4]
        if sig == b"GRUP":
            size, label, gtype = struct.unpack_from("<IIi", d, o + 4)
            c = cell
            if gtype in (6, 8, 9, 10): c = label  # cell children: label = cell formid
            walk(o + 24, o + size, c); o += size; continue
        size, fl, fid = struct.unpack_from("<III", d, o + 4)
        b = body(o)
        rec = {}
        for s, v in subs(b):
            rec.setdefault(s, v)
            if s == b"SCTX" or (sig == b"INFO" and s == b"SCTX"):
                srcs.append((sig.decode(), fid, rec.get(b"EDID", b"")[:-1].decode("latin1"), v.decode("latin1")))
        ed = rec.get(b"EDID", b"")[:-1].decode("latin1")
        edids[fid] = (sig.decode(), ed)
        if sig in (b"REFR", b"ACHR", b"ACRE") and b"DATA" in rec and b"NAME" in rec:
            x, y, z, rx, ry, rz = struct.unpack_from("<6f", rec[b"DATA"])
            refs.append((fid, ed, struct.unpack_from("<I", rec[b"NAME"])[0], x, y, z, rz, cell))
        o += 24 + size
walk(24 + struct.unpack_from("<I", d, 4)[0], len(d))

mode = sys.argv[1]
if mode == "refs":
    pat = re.compile(sys.argv[2], re.I)
    near = tuple(map(float, sys.argv[3:6])) if len(sys.argv) >= 6 else None
    for fid, ed, base, x, y, z, rz, cell in refs:
        bsig, bed = edids.get(base, ("?", "?"))
        if not (pat.search(bed) or pat.search(ed)): continue
        if near and ((x - near[0]) ** 2 + (y - near[1]) ** 2) ** 0.5 > near[2]: continue
        csig, ced = edids.get(cell, ("?", "?"))
        print(f"{fid:08X} {ed:32s} base {bsig}:{bed:28s} pos {x:9.1f} {y:9.1f} {z:8.1f} rz {rz:5.2f} cell {cell or 0:08X} {ced} grid {int(x//4096)},{int(y//4096)}")
elif mode == "src":
    pat = re.compile(sys.argv[2], re.I)
    for sig, fid, ed, t in srcs:
        for ln in t.splitlines():
            if pat.search(ln): print(f"{sig} {fid:08X} {ed}: {ln.strip()}")

def land_height(cell_fid, x, y):
    """Ground height at world (x, y) from the LAND record under cell_fid (VHGT, 33x33, 128-unit spacing)."""
    hits = []
    def find(o, e, cell=None):
        while o < e:
            sig = d[o:o + 4]
            if sig == b"GRUP":
                size, label, gtype = struct.unpack_from("<IIi", d, o + 4)
                find(o + 24, o + size, label if gtype in (6, 8, 9, 10) else cell); o += size; continue
            size = struct.unpack_from("<I", d, o + 4)[0]
            if sig == b"LAND" and cell == cell_fid: hits.append(o)
            o += 24 + size
    find(24 + struct.unpack_from("<I", d, 4)[0], len(d))
    vh = dict(subs(body(hits[0])))[b"VHGT"]
    off = struct.unpack_from("<f", vh, 0)[0]
    deltas = struct.unpack_from("<1089b", vh, 4)
    h = [[0.0] * 33 for _ in range(33)]
    row_start = off
    for r in range(33):
        row_start += deltas[r * 33]
        v = row_start
        h[r][0] = v
        for c in range(1, 33):
            v += deltas[r * 33 + c]; h[r][c] = v
    cx, cy = x - (x // 4096) * 4096, y - (y // 4096) * 4096
    c, r = int(round(cx / 128)), int(round(cy / 128))
    return h[r][c] * 8

if mode == "height":
    cell = int(sys.argv[2], 16)
    for pt in sys.argv[3:]:
        x, y = map(float, pt.split(","))
        print(pt, round(land_height(cell, x, y), 1))

if mode == "full":
    want = {int(a, 16) for a in sys.argv[2:] if re.fullmatch(r"[0-9A-Fa-f]{8}", a)}
    for sig, fid, ed, t in srcs:
        if fid in want or ed in sys.argv[2:]:
            print(f"==== {sig} {fid:08X} {ed}\n{t}")

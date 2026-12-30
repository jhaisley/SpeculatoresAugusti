# /// script
# requires-python = ">=3.11"
# ///
"""NCR road patrols (SPXNCRPatrolScript): the posts they walk to and the roadside spots they start from.

Reads FalloutNV.esm (read-only) for the road pieces in the WastelandNV worldspace (wasteland road
meshes and the rubble chunks that line the painted highways), keeps one every 4000 units or more that
lies between 2500 and 22000 units from an NCR post, and leaves out the Legion side of the river and the
Vegas ruins. Writes data/ncr_patrols.tsv, which SPXBuild.pas reads:
  post <name> <x> <y> <z>     an NCR post (map marker position): a marker and a travel package each
  spawn <x> <y> <z>           a roadside spawn marker
Run: uv run build/gen_patrols.py   (the output is committed; re-run only to change the posts or rules)
"""
import math
import re
import struct
import zlib
from pathlib import Path

ESM = r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data\FalloutNV.esm"
OUT = Path(__file__).resolve().parent.parent / "data" / "ncr_patrols.tsv"

# NCR-held places on the roads, at their map markers (Hoover Dam: the visitor-side start marker)
POSTS = {
    "MojaveOutpost": (-83001, -101871, 11021), "Primm": (-56752, -52992, 5824),
    "RangerCharlie": (4817, -50100, 7059), "TradingPost188": (29675, 31777, 6000),
    "BoulderCity": (51202, 22127, 8037), "HooverDam": (65408, 20392, 4441),
    "CampGolf": (31040, 62864, 3472), "CampMcCarran": (-19736, 75896, 4440),
    "Sharecroppers": (-9320, 85176, 4864), "ForlornHope": (59452, -11007, 7225),
    "RangerAlpha": (46272, 41072, 4512),
}
SPACING, NEAR, FAR = 4000, 2500, 22000

d = open(ESM, "rb").read()


def body(o):
    size, fl = struct.unpack_from("<II", d, o + 4)
    b = d[o + 24:o + 24 + size]
    if not fl & 0x40000:
        return b
    try:
        return zlib.decompress(b[4:])
    except zlib.error:
        return b""


def subs(b):
    q = 0
    while q + 6 <= len(b):
        s, n = b[q:q + 4], struct.unpack_from("<H", b, q + 4)[0]
        yield s, b[q + 6:q + 6 + n]
        q += 6 + n


edid, refs = {}, []


def walk(o, e, ws=None):
    while o < e:
        if d[o:o + 4] == b"GRUP":
            size, label, gtype = struct.unpack_from("<IIi", d, o + 4)
            walk(o + 24, o + size, label if gtype == 1 else ws)
            o += size
            continue
        size, fl, fid = struct.unpack_from("<III", d, o + 4)
        sig = d[o:o + 4]
        if sig in (b"STAT", b"SCOL", b"WRLD") or (sig == b"REFR" and ws):
            r = {}
            for s, v in subs(body(o)):
                r.setdefault(s, v)
            if b"EDID" in r:
                edid[fid] = r[b"EDID"][:-1].decode("latin1")
            if sig == b"REFR" and b"NAME" in r and b"DATA" in r:
                refs.append((ws, struct.unpack_from("<I", r[b"NAME"])[0], *struct.unpack_from("<3f", r[b"DATA"])))
        o += 24 + size


def main():
    walk(24 + struct.unpack_from("<I", d, 4)[0], len(d))
    road = re.compile(r"^(WastelandRoad|SCOLRoad|RoadChunk)", re.I)
    pts = sorted((x, y, z) for ws, base, x, y, z in refs
                 if edid.get(ws) == "WastelandNV" and road.search(edid.get(base, "")))
    keep = []
    for x, y, z in pts:
        if x > 68000 or (x > 40000 and y < -60000) or y > 86000:   # Fortification Hill, Cottonwood, Vegas ruins
            continue
        near = min(math.hypot(x - px, y - py) for px, py, _ in POSTS.values())
        if not NEAR <= near <= FAR or any(math.hypot(x - kx, y - ky) < SPACING for kx, ky, _ in keep):
            continue
        keep.append((x, y, z))
    with open(OUT, "w", newline="\n") as f:
        for name, (x, y, z) in POSTS.items():
            f.write(f"post\t{name}\t{x}\t{y}\t{z}\n")
        for x, y, z in keep:
            f.write(f"spawn\t{x:.0f}\t{y:.0f}\t{z + 16:.0f}\n")
    print(f"{len(POSTS)} posts, {len(keep)} spawn spots -> {OUT}")


if __name__ == "__main__":
    main()

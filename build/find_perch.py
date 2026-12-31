"""Find or check sniper perches for Vesper: navmesh points on high ground with a clear line of sight
to a station, read straight from FalloutNV.esm (no game needed).

For a station position it gathers, from the WastelandNV cells around it: the terrain (LAND heights),
the navmesh vertices (NAVM NVVX, so an actor can stand there) and every placed object with bounds
(REFR to STAT, SCOL, TREE, ...; OBND scaled). A sight line runs from a perch's eye (120 up) to the
station's (100 up); it's blocked where the terrain rises above it or it passes through an object's
bounds (as an upright box of the object's largest half-width, unrotated). Only objects 300 to 1000
units out from the perch count: nearer is the perch's own rock, and farther ones are mostly the
station's trucks and flags, while the unrotated boxes overstate big cliff meshes. Calibrated on the
first perches' screenshots (2026-12-31): Bravo 1 and 2 and Echo 1 clear, Echo 2 (a rock face) and
Delta 1 (a rock at the cliff edge) blocked.

Only FalloutNV.esm is read: objects other plugins add or move aren't seen, so check new perches in
game (the SPXVesperSuite test takes a screenshot from each).

Usage:
  uv run --no-project python -I build/find_perch.py check X Y Z     (station) PX PY PZ [PX PY PZ ...]
  uv run --no-project python -I build/find_perch.py find X Y Z [--min 2500] [--max 4000]
                                                    [--rise 200] [--away PX PY] [--top 10]
"""
import argparse
import math
import struct
import zlib
from pathlib import Path

ESM = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data\FalloutNV.esm")
WORLD = 0x000DA726          # WastelandNV
CELL = 4096.0
EYE, TARGET, IGNORE_END = 120.0, 100.0, 300.0
NEAR = 1000.0   # objects count only this close to the perch: far ones are mostly the station's own
                # trucks and flags, and the unrotated boxes overstate big cliff meshes
BOUNDED = {b"STAT", b"SCOL", b"TREE", b"MSTT", b"FURN", b"CONT", b"DOOR", b"ACTI"}


def subrecords(b):
    q = 0
    while q + 6 <= len(b):
        s, n = b[q:q + 4], struct.unpack_from("<H", b, q + 4)[0]
        yield s, b[q + 6:q + 6 + n]
        q += 6 + n


def body(d, o, size, flags):
    b = d[o + 24:o + 24 + size]
    return zlib.decompress(b[4:]) if flags & 0x40000 else b


class World:
    def __init__(self, cx, cy, reach):
        self.land = {}      # (gx, gy) -> 33x33 heights
        self.verts = []     # navmesh vertices
        self.refs = []      # (base fid, x, y, z, scale)
        self.bounds = {}    # base fid -> (x1, y1, z1, x2, y2, z2)
        self.edid = {}
        self.water = {}     # (gx, gy) -> water height (cells with XCLW)
        self.markers = []   # map markers: (name, x, y, z)
        d = ESM.read_bytes()
        gx0, gy0 = math.floor(cx / CELL), math.floor(cy / CELL)
        want = lambda g: g is not None and abs(g[0] - gx0) <= reach and abs(g[1] - gy0) <= reach
        self._walk(d, 24 + struct.unpack_from("<I", d, 4)[0], len(d), None, False, want)

    def _walk(self, d, o, e, grid, in_world, want):
        cur_grid = grid
        while o < e:
            sig = d[o:o + 4]
            size = struct.unpack_from("<I", d, o + 4)[0]
            if sig == b"GRUP":
                label, gtype = struct.unpack_from("<Ii", d, o + 8)
                if gtype == 0:     # top group: only the world and the bounded base types
                    if label == struct.unpack("<I", b"WRLD")[0] or d[o + 8:o + 12] in BOUNDED:
                        self._walk(d, o + 24, o + size, None, False, want)
                elif gtype == 1:
                    if label == WORLD:
                        self._walk(d, o + 24, o + size, None, True, want)
                elif gtype in (4, 5):
                    self._walk(d, o + 24, o + size, None, in_world, want)
                elif gtype == 6:   # a cell's children: the CELL record just before set cur_grid
                    if in_world and (want(cur_grid) or cur_grid is None):
                        self._walk(d, o + 24, o + size, cur_grid, in_world, want)
                else:              # persistent/temporary children
                    self._walk(d, o + 24, o + size, grid, in_world, want)
                o += size
                continue
            flags, fid = struct.unpack_from("<II", d, o + 8)
            if sig == b"CELL" and in_world:
                cur_grid = water = None
                for s, v in subrecords(body(d, o, size, flags)):
                    if s == b"XCLC":
                        cur_grid = struct.unpack_from("<ii", v)
                    elif s == b"XCLW":
                        water = struct.unpack_from("<f", v)[0]
                if cur_grid is not None and water is not None and water < 1e30:   # FLT_MAX: no water
                    self.water[tuple(cur_grid)] = water
            elif sig in BOUNDED:
                for s, v in subrecords(body(d, o, size, flags)):
                    if s == b"OBND":
                        self.bounds[fid] = struct.unpack_from("<6h", v)
                    elif s == b"EDID":
                        self.edid[fid] = v.rstrip(b"\0").decode("latin1")
            elif in_world and sig == b"LAND" and grid is not None:
                for s, v in subrecords(body(d, o, size, flags)):
                    if s == b"VHGT":
                        off = struct.unpack_from("<f", v, 0)[0]
                        g = struct.unpack_from("<1089b", v, 4)
                        rows, row = [], off
                        for y in range(33):
                            row += g[y * 33]
                            h, line = row, [row * 8]
                            for x in range(1, 33):
                                h += g[y * 33 + x]
                                line.append(h * 8)
                            rows.append(line)
                        self.land[tuple(grid)] = rows
            elif in_world and sig == b"NAVM" and grid is not None:
                for s, v in subrecords(body(d, o, size, flags)):
                    if s == b"NVVX":
                        for i in range(len(v) // 12):
                            self.verts.append(struct.unpack_from("<3f", v, i * 12))
            elif in_world and sig == b"REFR":
                base = pos = name = None
                scale = 1.0
                marker = False
                for s, v in subrecords(body(d, o, size, flags)):
                    if s == b"NAME":
                        base = struct.unpack_from("<I", v)[0]
                    elif s == b"DATA":
                        pos = struct.unpack_from("<3f", v)
                    elif s == b"XSCL":
                        scale = struct.unpack_from("<f", v)[0]
                    elif s == b"XMRK":
                        marker = True
                    elif s == b"FULL" and marker:
                        name = v.rstrip(b"\0").decode("latin1")
                if base is not None and pos is not None:
                    self.refs.append((base, *pos, scale))
                    if name:
                        self.markers.append((name, *pos))
            o += 24 + size

    def ground(self, x, y):
        gx, gy = math.floor(x / CELL), math.floor(y / CELL)
        h = self.land.get((gx, gy))
        if h is None:
            return None
        fx, fy = (x - gx * CELL) / 128.0, (y - gy * CELL) / 128.0
        ix, iy = min(int(fx), 31), min(int(fy), 31)
        tx, ty = fx - ix, fy - iy
        a = h[iy][ix] * (1 - tx) + h[iy][ix + 1] * tx
        b = h[iy + 1][ix] * (1 - tx) + h[iy + 1][ix + 1] * tx
        return a * (1 - ty) + b * ty

    def blockers(self, p, s):
        """What blocks the sight line from perch p to station s: a list of reasons."""
        (px, py, pz), (sx, sy, sz) = p, s
        a = (px, py, pz + EYE)
        b = (sx, sy, sz + TARGET)
        dx, dy, dz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        length = math.hypot(dx, dy)
        out = []
        steps = max(2, int(length / 32))
        worst = None
        for i in range(1, steps):
            t = i / steps
            x, y, z = a[0] + dx * t, a[1] + dy * t, a[2] + dz * t
            gz = self.ground(x, y)
            if gz is not None and gz > z and (worst is None or gz - z > worst[0]):
                worst = (gz - z, t * length)
        if worst:
            out.append(f"terrain {worst[0]:.0f} above the line at {worst[1]:.0f} units out")
        for base, ox, oy, oz, sc in self.refs:
            bd = self.bounds.get(base)
            if not bd:
                continue
            r = max(abs(bd[0]), abs(bd[1]), abs(bd[3]), abs(bd[4])) * sc
            if r < 48:
                continue
            # nearest point of the line to the object, in plan
            t = ((ox - a[0]) * dx + (oy - a[1]) * dy) / (length * length)
            if not 0 < t < 1:
                continue
            along = t * length
            if along < IGNORE_END or along > NEAR:
                continue
            cx, cy = a[0] + dx * t, a[1] + dy * t
            if math.hypot(ox - cx, oy - cy) > r:
                continue
            lz = a[2] + dz * t
            if oz + bd[2] * sc <= lz <= oz + bd[5] * sc:
                out.append(f"{self.edid.get(base, hex(base))} at {along:.0f} units out")
        return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["check", "find"])
    ap.add_argument("coords", nargs="+", type=float)
    ap.add_argument("--min", type=float, default=2500)
    ap.add_argument("--max", type=float, default=4000)
    ap.add_argument("--rise", type=float, default=200)
    ap.add_argument("--away", nargs=2, type=float, help="another perch to keep at least 1500 from")
    ap.add_argument("--top", type=int, default=10)
    a = ap.parse_args()
    s = tuple(a.coords[:3])
    w = World(s[0], s[1], 2)
    print(f"{len(w.land)} cells of terrain, {len(w.verts)} navmesh vertices, {len(w.refs)} objects")
    if a.mode == "check":
        for i in range(3, len(a.coords), 3):
            p = tuple(a.coords[i:i + 3])
            bl = w.blockers(p, s)
            print(f"{p}: {'clear' if not bl else 'BLOCKED: ' + '; '.join(bl[:4])}")
        return
    picks = []
    seen = set()
    for v in w.verts:
        key = (round(v[0] / 64), round(v[1] / 64))
        if key in seen:
            continue
        seen.add(key)
        dist = math.hypot(v[0] - s[0], v[1] - s[1])
        if not a.min <= dist <= a.max or v[2] < s[2] + a.rise:
            continue
        if a.away and math.hypot(v[0] - a.away[0], v[1] - a.away[1]) < 1500:
            continue
        if w.blockers(v, s):
            continue
        # prefer height, then a spot whose surroundings are near its own height (a ledge to lie on)
        picks.append((v[2] - s[2], dist, v))
    picks.sort(reverse=True)
    for rise, dist, v in picks[:a.top]:
        heading = math.atan2(s[0] - v[0], s[1] - v[1]) % (2 * math.pi)
        print(f"{v[0]:.0f} {v[1]:.0f} {v[2]:.0f}  rise {rise:.0f}, {dist:.0f} out, facing {heading:.2f} rad")


if __name__ == "__main__":
    main()

"""Build Vesper's perch pool: the best high ground in every usable WastelandNV cell, for her sniper
duels (SPXVesperScript, SPXFnVesperPickSpot). Reads FalloutNV.esm only, no game needed.

For each cell with terrain and navmesh: navmesh vertices (so she can stand there), deduplicated on a
64-unit grid, minus water, steep ground and anything inside an exclusion circle (build/vesper_exclude.tsv,
resolved from WastelandNV map markers). Each is scored on
- prominence: height above the mean terrain within about 1,500 units;
- overlook: the share of 48 sight lines (16 bearings, rings at 2,000, 3,000 and 4,000 units) that the
  terrain doesn't block, from her eye (120 up) to a standing target (100 up);
and a candidate is dropped if a large object stands right beside it above her eye (a rock face).
The best six per cell (600 apart) with overlook >= 0.35 are kept.

Writes (tab-separated, read in game with JIP's ReadArrayFromFile):
  build/out/config/SpeculatoresAugusti/vesper_perches.txt   x  y  z  score
  build/out/config/SpeculatoresAugusti/vesper_exclude.txt   x  y  radius
build.sh finish copies them into the mod's config folder.

Usage: uv run --no-project --with numpy python -I build/vesper_pool.py [--check]
"""
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from find_perch import CELL, EYE, TARGET, World  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
EXCLUDE = ROOT / "build" / "vesper_exclude.tsv"
OUT = ROOT / "build" / "out" / "config" / "SpeculatoresAugusti"
STEP = 128.0                      # terrain sample spacing
BEARINGS = 16
RINGS = (2000.0, 3000.0, 4000.0)
MIN_OVERLOOK = 0.35
PER_CELL = 6
PROM_RADIUS = 12                  # samples (about 1,500 units) for the local mean
MAX_SLOPE = 0.9                   # rise over run across 128 units
ROCK_R, ROCK_NEAR = 150.0, 300.0  # an object this big this near, rising above her eye, walls her in


def heightfield(w):
    gxs = [g[0] for g in w.land]
    gys = [g[1] for g in w.land]
    gx0, gy0 = min(gxs), min(gys)
    nx, ny = (max(gxs) - gx0 + 1) * 32 + 1, (max(gys) - gy0 + 1) * 32 + 1
    H = np.full((ny, nx), np.nan, dtype=np.float32)
    for (gx, gy), rows in w.land.items():
        ox, oy = (gx - gx0) * 32, (gy - gy0) * 32
        H[oy:oy + 33, ox:ox + 33] = np.asarray(rows, dtype=np.float32)
    return H, gx0 * CELL, gy0 * CELL


def sampler(H, x0, y0):
    ny, nx = H.shape

    def at(x, y):
        fx = (np.asarray(x) - x0) / STEP
        fy = (np.asarray(y) - y0) / STEP
        ix = np.clip(np.floor(fx).astype(int), 0, nx - 2)
        iy = np.clip(np.floor(fy).astype(int), 0, ny - 2)
        tx, ty = np.clip(fx - ix, 0, 1), np.clip(fy - iy, 0, 1)
        a = H[iy, ix] * (1 - tx) + H[iy, ix + 1] * tx
        b = H[iy + 1, ix] * (1 - tx) + H[iy + 1, ix + 1] * tx
        v = a * (1 - ty) + b * ty
        outside = (fx < 0) | (fy < 0) | (fx > nx - 1) | (fy > ny - 1)
        return np.where(outside, np.nan, v)
    return at


def local_mean(H):
    """Mean of the terrain in a square of PROM_RADIUS samples around each point (NaN-aware)."""
    v = np.nan_to_num(H)
    m = (~np.isnan(H)).astype(np.float64)
    r = PROM_RADIUS

    def box(a):
        c = np.cumsum(np.cumsum(np.pad(a, ((1, 0), (1, 0))), 0), 1)
        ny, nx = a.shape
        y0 = np.clip(np.arange(ny) - r, 0, ny)
        y1 = np.clip(np.arange(ny) + r + 1, 0, ny)
        x0 = np.clip(np.arange(nx) - r, 0, nx)
        x1 = np.clip(np.arange(nx) + r + 1, 0, nx)
        return c[np.ix_(y1, x1)] - c[np.ix_(y0, x1)] - c[np.ix_(y1, x0)] + c[np.ix_(y0, x0)]
    with np.errstate(invalid="ignore", divide="ignore"):
        return (box(v) / box(m)).astype(np.float32)


def resolve_exclusions(w):
    rows = [l.split("\t") for l in EXCLUDE.read_text(encoding="utf-8").splitlines()
            if l.strip() and not l.startswith("#")][1:]
    circles = []
    for name, radius, _why in rows:
        hits = [m for m in w.markers if m[0] == name]
        if not hits:
            raise SystemExit(f"exclusion: no WastelandNV map marker named {name!r}")
        for _, x, y, _z in hits:
            circles.append((x, y, float(radius), name))
    return circles


def overlook(at, x, y, z):
    eye = z + EYE
    ang = np.arange(BEARINGS) * (2 * math.pi / BEARINGS)
    seen = total = 0
    for ring in RINGS:
        tx, ty = x + ring * np.sin(ang), y + ring * np.cos(ang)
        tz = at(tx, ty) + TARGET
        n = int(ring / STEP)
        t = (np.arange(1, n) / n)[None, :]
        sx = x + (tx - x)[:, None] * t
        sy = y + (ty - y)[:, None] * t
        line = eye + (tz - eye)[:, None] * t
        ground = at(sx, sy)
        ok = ~np.isnan(tz) & ~np.any(ground > line, axis=1)
        seen += int(ok.sum())
        total += BEARINGS
    return seen / total


def main():
    check = "--check" in sys.argv
    print("reading FalloutNV.esm ...")
    w = World(0, 0, 999)
    print(f"{len(w.land)} terrain cells, {len(w.verts)} navmesh vertices, {len(w.refs)} objects, "
          f"{len(w.markers)} map markers")
    circles = resolve_exclusions(w)
    H, x0, y0 = heightfield(w)
    at = sampler(H, x0, y0)
    mean = local_mean(H)

    # big objects by cell, for the rock-face test
    rocks = {}
    for base, ox, oy, oz, sc in w.refs:
        bd = w.bounds.get(base)
        if not bd:
            continue
        r = max(abs(bd[0]), abs(bd[1]), abs(bd[3]), abs(bd[4])) * sc
        if r >= ROCK_R:
            rocks.setdefault((math.floor(ox / CELL), math.floor(oy / CELL)), []).append((ox, oy, oz + bd[5] * sc, r))

    def walled(x, y, z):
        gx, gy = math.floor(x / CELL), math.floor(y / CELL)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for ox, oy, top, r in rocks.get((gx + dx, gy + dy), ()):
                    if top > z + EYE and math.hypot(ox - x, oy - y) < r + ROCK_NEAR and math.hypot(ox - x, oy - y) > 64:
                        return True
        return False

    # candidates by cell
    by_cell = {}
    seen = set()
    for x, y, z in w.verts:
        key = (round(x / 64), round(y / 64))
        if key in seen:
            continue
        seen.add(key)
        g = (math.floor(x / CELL), math.floor(y / CELL))
        if g not in w.land:
            continue
        if z < w.water.get(g, -1e9) + 50:
            continue
        if any(math.hypot(x - cx, y - cy) < cr for cx, cy, cr, _ in circles):
            continue
        h = at(np.array([x, x + 128, x - 128, x, x]), np.array([y, y, y, y + 128, y - 128]))
        if np.isnan(h).any() or max(abs(h[1] - h[2]), abs(h[3] - h[4])) / 256 > MAX_SLOPE:
            continue
        fx, fy = int(round((x - x0) / STEP)), int(round((y - y0) / STEP))
        prom = z - float(mean[fy, fx])
        if math.isnan(prom) or prom < 100:
            continue
        by_cell.setdefault(g, []).append((prom, x, y, z))

    pool = []
    for n, (g, cands) in enumerate(sorted(by_cell.items())):
        cands.sort(reverse=True)
        kept = []
        for prom, x, y, z in cands[:30]:
            if walled(x, y, z):
                continue
            ov = overlook(at, x, y, z)
            if ov < MIN_OVERLOOK:
                continue
            kept.append((ov * 100 + min(prom, 600) / 6, x, y, z))
        kept.sort(reverse=True)
        # up to PER_CELL per cell, at least 600 apart (the near band, 3,000-4,500 out, needs density)
        picked = []
        for k in kept:
            if all(math.hypot(k[1] - p[1], k[2] - p[2]) >= 600 for p in picked):
                picked.append(k)
            if len(picked) == PER_CELL:
                break
        pool += picked
        if n % 200 == 0:
            print(f"  {n}/{len(by_cell)} cells, {len(pool)} spots")

    for score, x, y, z in pool:
        assert not any(math.hypot(x - cx, y - cy) < cr for cx, cy, cr, _ in circles)
    print(f"pool: {len(pool)} spots in {len(by_cell)} cells with candidates; "
          f"{len(circles)} exclusion circles")
    if check:
        return
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "vesper_perches.txt").write_text(
        "".join(f"{x:.0f}\t{y:.0f}\t{z:.0f}\t{s:.1f}\n" for s, x, y, z in pool), encoding="ascii")
    (OUT / "vesper_exclude.txt").write_text(
        "".join(f"{x:.0f}\t{y:.0f}\t{r:.0f}\n" for x, y, r, _ in circles), encoding="ascii")
    print("wrote", OUT / "vesper_perches.txt", "and", OUT / "vesper_exclude.txt")


if __name__ == "__main__":
    main()

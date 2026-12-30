# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10", "numpy>=1.26", "scipy>=1.11", "scikit-image>=0.22"]
# ///
"""Finish a top-down map from build/render_cell.py into a plate: the map, framed, with a key beside it.

For a --plain map, Blender supplies two passes next to the map: top.png (relief shading: everything
white, lit from the north-west) and top_ids.png (each kind of object as a flat code colour). This
script does the cartography in 2D, so every line has a constant width and every colour is exact:
  - each feature in the Mojave palette below, multiplied by the relief shading
  - buried or broken asphalt (the asphalt landscape textures) as a dusty fill with a dashed edge
  - dirt paths (the dirt-path landscape texture) as smooth dashed centrelines
  - contours traced from the terrain's height grid, index lines heavier and labelled
  - building outlines and a soft drop shadow, road edge strokes, fences and walls as thin lines
  - landmark labels (named buildings, map markers) and pointers to named places off the map
  - a key: area shown, north arrow, scale bar, contours, legend
For a textured top view it adds only the frame and key. Reads top.json (render_cell.py) and the scene
(build/out/cell/scene.json); writes top_key.png.

Usage: uv run build/map_plate.py textures/_preview/render/goodsprings_topo/top.png
A game unit is 1/64 yard, about 1.43 cm, so 70 units is about a metre.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from skimage import measure, morphology

FONTS = Path(r"C:\Windows\Fonts")
M_PER_UNIT = 0.9144 / 64


def hexc(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


# Mojave cartographic palette
SAND = hexc("#F3EFE4")          # terrain
PAPER = hexc("#FAF8F3")         # sidebar
CONTOUR_MINOR = hexc("#D8CEBC")
CONTOUR_INDEX = hexc("#B5A68E")
BUILDING = hexc("#C87D55")
BUILDING_STROKE = hexc("#5E3824")
SHADOW = hexc("#3B281E")
ASPHALT = hexc("#4A4D50")
ASPHALT_EDGE = hexc("#2B2D2F")
BROKEN_ROAD = hexc("#B8B3A8")
BROKEN_EDGE = hexc("#6E7072")
TRAIL = hexc("#A68966")
ROCK = hexc("#8C7A6B")
PLANT = hexc("#6B7D56")
FENCE = hexc("#5E3824")
CLUTTER = hexc("#A39B8E")
INK = hexc("#3B281E")
LABEL_NUM = hexc("#8E7F69")

FILL = {"terrain": SAND, "building": BUILDING, "road": ASPHALT, "rock": ROCK, "plant": PLANT,
        "fence": FENCE, "clutter": CLUTTER}

# named buildings, by their base record
LANDMARKS = {
    "NVProspectorSaloon": "Prospector Saloon",
    "NVGeneralStore": "General Store",
    "SCOLgsDocHouse02": "Doc Mitchell's House",
    "SCOLgsSchool": "Schoolhouse",
    "SCOLgsGasStation": "Gas Station",
    "SPXTent": "Speculator's Tent",
    "SPXCache1": "Dead drop 1", "SPXCache2": "Dead drop 2", "SPXCache3": "Dead drop 3",
    "SPXCache4": "Dead drop 4", "SPXCacheRecon": "Recon cache",
}


def font(size, weight="regular"):
    names = {"regular": ["segoeui.ttf"], "semibold": ["seguisb.ttf", "segoeuib.ttf"], "bold": ["segoeuib.ttf"],
             "italic": ["segoeuii.ttf", "segoeui.ttf"]}[weight] + ["arial.ttf"]
    for n in names:
        try:
            return ImageFont.truetype(str(FONTS / n), max(6, int(size)))
        except OSError:
            pass
    return ImageFont.load_default()


def dashed(draw, pts, on, off, fill, width):
    """Draw a polyline as dashes of `on` pixels separated by `off`, following its length."""
    phase, drawing = 0.0, True
    seg = [pts[0]]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        d = math.hypot(x1 - x0, y1 - y0)
        pos = 0.0
        while pos < d:
            left = (on if drawing else off) - phase
            step = min(left, d - pos)
            pos += step
            phase += step
            p = (x0 + (x1 - x0) * pos / d, y0 + (y1 - y0) * pos / d)
            if drawing:
                seg.append(p)
            if phase >= (on if drawing else off) - 1e-6:
                if drawing and len(seg) > 1:
                    draw.line(seg, fill=fill, width=width, joint="curve")
                drawing, phase, seg = not drawing, 0.0, [p]
    if drawing and len(seg) > 1:
        draw.line(seg, fill=fill, width=width, joint="curve")


def smooth_line(pts, k=5):
    if len(pts) < 2 * k + 1:
        return pts
    a = np.array(pts, float)
    ker = np.ones(k) / k
    xs = np.convolve(np.pad(a[:, 0], k // 2, mode="edge"), ker, mode="valid")
    ys = np.convolve(np.pad(a[:, 1], k // 2, mode="edge"), ker, mode="valid")
    return list(zip(xs, ys))


def trace_skeleton(sk, min_len):
    """Ordered pixel chains (x, y) from a 1-pixel skeleton, split at junctions."""
    ys, xs = np.nonzero(sk)
    pts = set(zip(ys.tolist(), xs.tolist()))
    nb = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]

    def neigh(p):
        return [(p[0] + dy, p[1] + dx) for dy, dx in nb if (p[0] + dy, p[1] + dx) in pts]

    deg = {p: len(neigh(p)) for p in pts}
    seen, chains = set(), []
    starts = [p for p in pts if deg[p] != 2] + list(pts)
    for s in starts:
        if s in seen:
            continue
        chain, cur = [s], s
        seen.add(s)
        while True:
            nxt = [q for q in neigh(cur) if q not in seen]
            if not nxt:
                break
            nxt.sort(key=lambda q: abs(q[0] - cur[0]) + abs(q[1] - cur[1]))   # prefer straight steps
            cur = nxt[0]
            seen.add(cur)
            chain.append(cur)
            if deg[cur] > 2:
                break
        if len(chain) >= min_len:
            chains.append([(x, y) for y, x in chain])
    return chains


def text_with_halo(draw, xy, text, f, fill, halo, anchor="mm", width=3):
    draw.text(xy, text, font=f, fill=fill, anchor=anchor, stroke_width=width, stroke_fill=halo)


class Plate:
    def __init__(self, png):
        self.png = png
        self.info = json.loads(png.with_suffix(".json").read_text(encoding="utf-8"))
        self.base = Image.open(png).convert("RGB")
        self.W, self.H = self.base.size
        self.s = self.W / 2000
        i = self.info
        self.upp = i["span"] / self.W
        cx, cy = i["center"]
        self.x0, self.y1 = cx - i["span"] / 2, cy + i["span"] / 2

    def to_px(self, x, y):
        return (x - self.x0) / self.upp, (self.y1 - y) / self.upp

    # ---------------------------------------------------------------- terrain fields per pixel
    def terrain_field(self, scene, key):
        """Bilinear (heights: cubic) samples of a 33x33-per-cell terrain field at every pixel."""
        cells = scene["terrain"]
        gx0 = min(c["grid"][0] for c in cells)
        gy0 = min(c["grid"][1] for c in cells)
        nx = (max(c["grid"][0] for c in cells) - gx0 + 1) * 32 + 1
        ny = (max(c["grid"][1] for c in cells) - gy0 + 1) * 32 + 1
        grid = np.zeros((ny, nx), np.float32)
        for c in cells:
            ox, oy = (c["grid"][0] - gx0) * 32, (c["grid"][1] - gy0) * 32
            if key == "height":
                v = np.array(c["heights"], np.float32)
            else:
                v = np.array([[sum(w.get(k, 0.0) for k in key) for w in row] for row in c["weights"]], np.float32)
            grid[oy:oy + 33, ox:ox + 33] = v
        px = np.arange(self.W) + 0.5
        py = np.arange(self.H) + 0.5
        wx = self.x0 + px * self.upp
        wy = self.y1 - py * self.upp
        gi = (wx - gx0 * 4096) / 128
        gj = (wy - gy0 * 4096) / 128
        J, I = np.meshgrid(gj, gi, indexing="ij")
        return ndimage.map_coordinates(grid, [J, I], order=3 if key == "height" else 1, mode="nearest")

    # ---------------------------------------------------------------- the map
    def cartography(self):
        s, W, H = self.s, self.W, self.H
        scene = json.loads(Path(self.info["scene"]).read_text(encoding="utf-8"))
        ids_img = np.asarray(Image.open(self.png.with_name("top_ids.png")).convert("RGB")).astype(np.int32)
        cats = list(self.info["ids"])
        best = np.full((H, W), 1 << 30, np.int32)
        cat = np.zeros((H, W), np.int8)
        for k, c in enumerate(cats):   # nearest code colour per pixel
            dk = ((ids_img - np.array(self.info["ids"][c], np.int32)) ** 2).sum(-1)
            better = dk < best
            best[better], cat[better] = dk[better], k
        m = {c: cat == i for i, c in enumerate(cats)}
        terrain = m["terrain"]

        # relief: the shading pass, relative to the typical lit ground
        shade = np.asarray(self.base).astype(np.float32).mean(-1)
        ref = np.median(shade[terrain]) if terrain.any() else shade.mean()
        f = np.clip(shade / max(ref, 1), 0.55, 1.25) ** 0.85
        f[m["road"]] = 0.85 + 0.15 * f[m["road"]]          # keep asphalt flat and dark
        f[m["fence"]] = 1.0
        rgb = np.zeros((H, W, 3), np.float32)
        for c, mask in m.items():
            rgb[mask] = FILL[c]
        rgb *= f[..., None]

        # buried / broken asphalt and dirt paths, from the landscape texture layers (ground only)
        lt = scene["land_textures"]
        asphalt = [k for k, v in lt.items() if "asphalt" in v.get("edid", "").lower()]
        paths = [k for k, v in lt.items() if "dirtpath" in v.get("edid", "").lower()]
        aw = self.terrain_field(scene, asphalt) if asphalt else np.zeros((H, W), np.float32)
        aw = ndimage.gaussian_filter(aw, 2 * s)
        buried = (aw > 0.45) & terrain
        rgb[buried] = np.array(BROKEN_ROAD, np.float32) * f[buried][:, None]

        img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))
        over = Image.new("RGBA", (W, H), (0, 0, 0, 0))     # ground-level linework, masked to the ground
        d = ImageDraw.Draw(over)

        # contours from the height grid: minor every interval, index every 4th, constant width
        hz = self.terrain_field(scene, "height")
        iv = self.info["contour"]
        lo, hi = math.ceil(hz.min() / iv) * iv, math.floor(hz.max() / iv) * iv
        labels = []
        for level in np.arange(lo, hi + iv / 2, iv):
            index = round(level / iv) % 4 == 0
            for c in measure.find_contours(hz, level):
                pts = [(x, y) for y, x in c[:: max(1, int(2 * s))]]
                if len(pts) < 3:
                    continue
                if index:
                    d.line(pts, fill=(*CONTOUR_INDEX, 255), width=max(2, int(2.4 * s)), joint="curve")
                    if len(pts) * 2 * s > 500 * s:
                        labels.append((pts, level))
                else:
                    d.line(pts, fill=(*CONTOUR_MINOR, 166), width=max(1, int(1.3 * s)), joint="curve")

        # broken road edge: dashed gray, around the buried asphalt
        for c in measure.find_contours(aw.astype(np.float32), 0.45):
            pts = smooth_line([(x, y) for y, x in c[:: max(1, int(s))]], 3)
            if len(pts) > 8:
                dashed(d, pts, 9 * s, 6 * s, (*BROKEN_EDGE, 255), max(1, int(1.6 * s)))

        # dirt paths: a smooth dashed centreline
        if paths:
            pw = ndimage.gaussian_filter(self.terrain_field(scene, paths), 3 * s)
            sk = morphology.skeletonize(pw > 0.45)
            for ch in trace_skeleton(sk, int(25 * s)):
                pts = smooth_line(ch[:: max(1, int(2 * s))], 7)
                dashed(d, pts, 16 * s, 9 * s, (*TRAIL, 255), max(2, int(3.4 * s)))

        # index labels: along the line, upright, with the line knocked out under the number
        lab = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        nf = font(17 * s, "semibold")
        placed = []
        for pts, level in labels:
            n = len(pts)
            for frac in (0.5,) if n * 2 * s < 1400 * s else (0.3, 0.7):
                k = int(n * frac)
                (xa, ya), (xb, yb) = pts[max(0, k - 3)], pts[min(n - 1, k + 3)]
                x, y = pts[k]
                if not (0 <= int(y) < H and 0 <= int(x) < W) or not terrain[int(y), int(x)]:
                    continue
                if any(math.hypot(x - px, y - py) < 220 * s for px, py in placed):
                    continue
                ang = math.degrees(math.atan2(-(yb - ya), xb - xa))
                if ang > 90:
                    ang -= 180
                if ang < -90:
                    ang += 180
                t = f"{level:,.0f}"
                tw, th = int(nf.getlength(t)) + int(10 * s), int(26 * s)
                tile = Image.new("RGBA", (tw, th), (*SAND, 0))
                td = ImageDraw.Draw(tile)
                td.rectangle([0, 0, tw, th], fill=(*SAND, 235))
                td.text((tw / 2, th / 2), t, font=nf, fill=(*LABEL_NUM, 255), anchor="mm")
                tile = tile.rotate(ang, expand=True, resample=Image.BICUBIC)
                lab.alpha_composite(tile, (int(x - tile.width / 2), int(y - tile.height / 2)))
                placed.append((x, y))
        over.alpha_composite(lab)

        a = np.asarray(over).astype(np.float32)
        a[..., 3] *= ndimage.binary_erosion(terrain | buried, iterations=1)
        img = Image.alpha_composite(img.convert("RGBA"), Image.fromarray(a.astype(np.uint8)))

        # object linework
        arr = np.asarray(img).astype(np.float32)
        def paint(mask, color, alpha=1.0):
            arr[mask, :3] = arr[mask, :3] * (1 - alpha) + np.array(color, np.float32) * alpha
        bld = m["building"]
        off = max(2, int(4 * s))
        sh = np.zeros_like(bld)
        sh[off:, off:] = bld[:-off, :-off]
        paint(ndimage.binary_dilation(sh, iterations=max(1, int(s))) & ~bld & ~m["road"], SHADOW, 0.2)
        edge = bld & ~ndimage.binary_erosion(bld, iterations=max(1, int(1.5 * s)))
        paint(edge, BUILDING_STROKE)
        road = m["road"]
        paint(road & ~ndimage.binary_erosion(road, iterations=max(1, int(1.2 * s))), ASPHALT_EDGE)
        rock = m["rock"]
        paint(rock & ~ndimage.binary_erosion(rock, iterations=1), (110, 95, 82), 0.6)
        fence = ndimage.binary_dilation(m["fence"], iterations=max(1, int(0.6 * s)))
        paint(fence & ~bld, FENCE)
        img = Image.fromarray(arr.astype(np.uint8))

        # labels: named buildings, map markers in view, pointers to named places outside
        self.place_labels(img, scene, bld)
        return img

    def place_labels(self, img, scene, bld):
        s, W, H = self.s, self.W, self.H
        d = ImageDraw.Draw(img)
        f = font(21 * s, "semibold")
        boxes = []

        def free(box):
            return all(box[2] < b[0] or box[0] > b[2] or box[3] < b[1] or box[1] > b[3] for b in boxes)

        done = set()
        # reserve the space of the big place-name lettering first, so building labels keep clear of it
        town_f = font(46 * s, "semibold")
        for mk in scene.get("markers", []):
            if mk["name"].lower() == str(self.info.get("title", "")).lower():
                x, y = self.to_px(*mk["pos"])
                tw = town_f.getlength(" ".join(mk["name"].upper()))
                boxes.append((x - tw / 2 - 10 * s, y - 34 * s, x + tw / 2 + 10 * s, y + 34 * s))
        for o in scene["objects"]:
            name = LANDMARKS.get(o["base"])
            if not name or name in done:
                continue
            x, y = self.to_px(*o["pos"][:2])
            if not (0 <= x < W and 0 <= y < H):
                continue
            for dy in (-38 * s, 38 * s, -70 * s, 70 * s, -100 * s, 100 * s):
                tw = f.getlength(name)
                box = (x - tw / 2, y + dy - 14 * s, x + tw / 2, y + dy + 14 * s)
                if free(box) and box[0] > 4 and box[2] < W - 4:
                    text_with_halo(d, (x, y + dy), name, f, INK, SAND, width=max(2, int(3 * s)))
                    boxes.append(box)
                    done.add(name)
                    break
        town = font(46 * s, "semibold")
        side = font(20 * s, "italic")
        cx, cy = W / 2, H / 2
        outside = []
        for mk in scene.get("markers", []):
            x, y = self.to_px(*mk["pos"])
            name = mk["name"]
            if 0 <= x < W and 0 <= y < H:
                if name.lower() == str(self.info.get("title", "")).lower():
                    # the place the map is named for: wide-spaced capitals across it
                    spaced = " ".join(name.upper())
                    tw = town.getlength(spaced)
                    box = (x - tw / 2, y - 30 * s, x + tw / 2, y + 30 * s)
                    text_with_halo(d, (x, y), spaced, town, (*INK, ), SAND, width=max(3, int(4 * s)))
                else:
                    # any other named place: a marker dot and an ordinary label beside it
                    r = 6 * s
                    d.ellipse([x - r, y - r, x + r, y + r], fill=INK, outline=SAND, width=max(1, int(2 * s)))
                    tw = f.getlength(name)
                    lx = x + r + 8 * s + tw / 2
                    if lx + tw / 2 > W - 8 * s:
                        lx = x - r - 8 * s - tw / 2
                    box = (lx - tw / 2, y - 14 * s, lx + tw / 2, y + 14 * s)
                    text_with_halo(d, (lx, y), name, f, INK, SAND, width=max(2, int(3 * s)))
                boxes.append(box)
            elif math.hypot(x - cx, y - cy) * self.upp <= 2.5 * self.info["span"]:
                outside.append((mk, x, y))
        # off the map: pointers at the edge, at most six, places sharing the map's name first
        # (Goodsprings Cemetery, Source, Cave), then the nearest; any that would overlap are dropped
        words = {w.lower() for w in str(self.info.get("title", "")).split() if len(w) > 3}
        outside.sort(key=lambda e: (not any(w in e[0]["name"].lower() for w in words),
                                    math.hypot(e[1] - cx, e[2] - cy)))
        shown = 0
        for mk, x, y in outside:
            if shown >= 6:
                break
            name = mk["name"]
            dx, dy = x - cx, y - cy
            dist_units = math.hypot(dx, dy) * self.upp
            t = min((W / 2 - 60 * s) / abs(dx) if dx else 1e9, (H / 2 - 40 * s) / abs(dy) if dy else 1e9)
            ex, ey = cx + dx * t, cy + dy * t
            ang = math.atan2(dy, dx)
            label = f"{name}  ({dist_units * M_PER_UNIT:,.0f} m)"
            tw = side.getlength(label)
            lx = min(max(ex - math.cos(ang) * 30 * s, tw / 2 + 8 * s), W - tw / 2 - 8 * s)
            ly = min(max(ey - math.sin(ang) * 30 * s, 16 * s), H - 16 * s)
            box = (lx - tw / 2 - 30 * s, ly - 16 * s, lx + tw / 2 + 30 * s, ly + 16 * s)
            if not free(box):
                continue
            tip = (ex + math.cos(ang) * 26 * s, ey + math.sin(ang) * 26 * s)
            left = (ex + math.cos(ang + 2.6) * 14 * s, ey + math.sin(ang + 2.6) * 14 * s)
            right = (ex + math.cos(ang - 2.6) * 14 * s, ey + math.sin(ang - 2.6) * 14 * s)
            d.polygon([tip, left, right], fill=INK)
            text_with_halo(d, (lx, ly), label, side, INK, SAND, width=max(2, int(3 * s)))
            boxes.append(box)
            shown += 1

    # ---------------------------------------------------------------- the key
    def key(self, mapimg):
        s, W, H = self.s, self.W, self.H
        i = self.info
        panel = int(600 * s)
        out = Image.new("RGB", (W + panel, H), PAPER)
        out.paste(mapimg.convert("RGB"), (0, 0))
        d = ImageDraw.Draw(out)
        hair = max(1, int(1.5 * s))
        d.rectangle([0, 0, W - 1, H - 1], outline=INK, width=hair)                 # map frame
        x0, xr = W + int(44 * s), W + panel - int(36 * s)
        y = int(46 * s)

        def text(t, size, weight="regular", gap=0.45, color=INK):
            nonlocal y
            d.text((x0, y), t, font=font(size * s, weight), fill=color)
            y += int(size * s * (1 + gap))

        def rule():
            nonlocal y
            y += int(8 * s)
            d.line([(x0, y), (xr, y)], fill=(*CONTOUR_INDEX,), width=max(1, int(s)))
            y += int(26 * s)

        span = i["span"]
        cx, cy = i["center"]
        # the title at 48, smaller if it would run past the panel
        tsize = 48
        while tsize > 24 and font(tsize * s, "bold").getlength(i["title"]) > xr - x0:
            tsize -= 2
        text(i["title"], tsize, "bold", gap=0.2)
        text(i["worldspace"], 25, gap=0.3)
        rule()
        text("AREA SHOWN", 22, "bold", gap=0.55)
        (gx0, gx1), (gy0, gy1) = i["cells"]
        for t in (f"Map cells X {gx0} to {gx1}, Y {gy0} to {gy1}", f"Centre  {cx:,.0f}, {cy:,.0f}",
                  f"North-west corner  {cx - span / 2:,.0f}, {cy + span / 2:,.0f}",
                  f"South-east corner  {cx + span / 2:,.0f}, {cy - span / 2:,.0f}",
                  f"{span:,.0f} x {span:,.0f} game units (about {span * M_PER_UNIT:,.0f} x {span * M_PER_UNIT:,.0f} m)"):
            text(t, 24, gap=0.4)
        rule()

        # north arrow and scale side by side
        top = y
        ax, ah, aw = x0 + int(36 * s), int(110 * s), int(40 * s)
        at = top + int(40 * s)
        d.text((ax, at - int(10 * s)), "N", font=font(36 * s, "bold"), fill=INK, anchor="mb")
        d.polygon([(ax, at), (ax + aw // 2, at + ah), (ax, at + int(ah * 0.78))], fill=INK)
        d.polygon([(ax, at), (ax - aw // 2, at + ah), (ax, at + int(ah * 0.78))], outline=INK, fill=PAPER,
                  width=max(1, int(2 * s)))
        sx = x0 + int(130 * s)
        d.text((sx, top), "SCALE", font=font(22 * s, "bold"), fill=INK)
        L = max(m_ * 10 ** e for e in range(1, 7) for m_ in (1, 2, 5) if m_ * 10 ** e <= (xr - sx - 20 * s) * self.upp)
        bar = L / self.upp
        by, bh = top + int(52 * s), int(16 * s)
        for k in range(4):
            bx = sx + bar * k / 4
            d.rectangle([bx, by, bx + bar / 4, by + bh], fill=INK if k % 2 == 0 else PAPER, outline=INK,
                        width=max(1, int(1.5 * s)))
        sf = font(20 * s)
        d.text((sx, by + bh + 8 * s), "0", font=sf, fill=INK, anchor="mt")
        d.text((sx + bar, by + bh + 8 * s), f"{L:,.0f}", font=sf, fill=INK, anchor="mt")
        d.text((sx, by + bh + 40 * s), f"game units (about {L * M_PER_UNIT:,.0f} m)", font=sf, fill=INK)
        y = at + ah + int(14 * s)
        rule()

        if i.get("plain"):
            text("CONTOURS", 22, "bold", gap=0.55)
            sw = int(70 * s)
            for color, w, t in ((CONTOUR_MINOR, 2.2, f"every {i['contour']:,.0f} units (about {i['contour'] * M_PER_UNIT:.1f} m)"),
                                (CONTOUR_INDEX, 3.6, f"index line every {i['contour'] * 4:,.0f}, labelled")):
                d.line([(x0, y + 13 * s), (x0 + sw, y + 13 * s)], fill=color, width=max(1, int(w * s)))
                d.text((x0 + sw + 16 * s, y), t, font=font(23 * s), fill=INK)
                y += int(36 * s)
            if i.get("ground"):
                g0, g1 = i["ground"]
                text(f"Ground from {g0:,.0f} to {g1:,.0f} units high", 23, gap=0.3)
            rule()

            text("LEGEND", 22, "bold", gap=0.6)
            sw, sh = int(70 * s), int(30 * s)
            for kind, label in (("building", "Building"), ("road", "Paved road"), ("broken", "Broken or buried road"),
                                ("trail", "Dirt path or trail"), ("fence", "Fence or wall"), ("rock", "Rock outcrop or cliff"),
                                ("plant", "Vegetation")):
                bx, by = x0, y
                if kind == "building":
                    d.rectangle([bx + 3 * s, by + 3 * s, bx + sw + 3 * s, by + sh + 3 * s], fill=(222, 214, 204))
                    d.rectangle([bx, by, bx + sw, by + sh], fill=BUILDING, outline=BUILDING_STROKE, width=max(1, int(1.5 * s)))
                elif kind == "road":
                    d.rectangle([bx, by + 6 * s, bx + sw, by + sh - 6 * s], fill=ASPHALT, outline=ASPHALT_EDGE, width=max(1, int(1.2 * s)))
                elif kind == "broken":
                    d.rectangle([bx, by + 4 * s, bx + sw, by + sh - 4 * s], fill=BROKEN_ROAD)
                    pts = [(bx, by + 4 * s), (bx + sw, by + 4 * s), (bx + sw, by + sh - 4 * s), (bx, by + sh - 4 * s), (bx, by + 4 * s)]
                    dashed(d, pts, 9 * s, 6 * s, BROKEN_EDGE, max(1, int(1.6 * s)))
                elif kind == "trail":
                    dashed(d, [(bx, by + sh / 2), (bx + sw, by + sh / 2)], 16 * s, 9 * s, TRAIL, max(2, int(3.4 * s)))
                elif kind == "fence":
                    d.line([(bx, by + sh / 2), (bx + sw, by + sh / 2)], fill=FENCE, width=max(1, int(2 * s)))
                elif kind == "rock":
                    d.ellipse([bx + 4 * s, by, bx + sw - 4 * s, by + sh], fill=ROCK, outline=(110, 95, 82))
                elif kind == "plant":
                    for k in range(3):
                        r = 9 * s
                        cxp = bx + 14 * s + k * 21 * s
                        d.ellipse([cxp - r, by + sh / 2 - r, cxp + r, by + sh / 2 + r], fill=PLANT)
                d.text((x0 + sw + 18 * s, y + sh / 2), label, font=font(24 * s), fill=INK, anchor="lm")
                y += int(46 * s)
        dest = self.png.with_name(self.png.stem + "_key.png")
        out.save(dest)
        print("wrote", dest)


def main():
    p = Plate(Path(sys.argv[1]))
    if p.info.get("plain") and p.png.with_name("top_ids.png").exists():
        m = p.cartography()
    else:
        m = p.base
    p.key(m)


if __name__ == "__main__":
    main()

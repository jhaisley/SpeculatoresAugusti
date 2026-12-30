# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10", "numpy>=1.26"]
# ///
"""Paint Sheriff Slim's badge: a six-point brass star in worn red enamel, a laureled ring with a bull's
head (Caesar's bull, if you know where to look), and SHERIFF / MOJAVE / PRIMM. Writes the diffuse and
a normal map (raised brass catches the light, enamel sits low) for meshes/spx/clutter/sheriffbadge.nif.

The badge mesh (build/gen_badge.py) maps its face straight onto this square: centre (0.5, 0.5), the
star's tips at radius 0.46, top of the badge toward v = 0.

Run: uv run textures/gen_badge.py   (writes textures/out/textures/spx/clutter/sheriffbadge.dds and
sheriffbadge_n.dds, and textures/_preview/sheriffbadge.png)
"""
import math
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
from recolor import shape_mask  # noqa: E402  (the bull's-head stamp the cuirass uses)

OUT = ROOT / "out/textures/spx/clutter"
TEXCONV = Path(r"C:\Users\jhaisley\Downloads\xEdit 4.1.5o\Edit Scripts\Texconvx64.exe")
FONTS = Path(r"C:\Windows\Fonts")
N = 1024
C = N / 2
TIP, INNER = 0.46 * N, 0.25 * N          # star outer and inner radius (px); must match gen_badge.py
rng = np.random.default_rng(1881)

BRASS = np.array([178, 140, 78], np.float32) / 255
BRASS_DARK = np.array([96, 72, 38], np.float32) / 255
ENAMEL = np.array([128, 34, 28], np.float32) / 255
ENAMEL_DARK = np.array([70, 20, 18], np.float32) / 255


def star_poly(cx, cy, ro, ri, rot=-90):
    pts = []
    for k in range(12):
        r = ro if k % 2 == 0 else ri
        a = math.radians(rot + k * 30)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def mask(draw_fn, blur=0.0):
    img = Image.new("L", (N * 2, N * 2), 0)
    draw_fn(ImageDraw.Draw(img), 2)
    img = img.resize((N, N), Image.LANCZOS)
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(img).astype(np.float32) / 255


def noise(cell, amp=1.0):
    g = rng.random((N // cell + 2, N // cell + 2)).astype(np.float32)
    img = Image.fromarray((g * 255).astype(np.uint8)).resize(((N // cell + 2) * cell,) * 2, Image.BICUBIC)
    return np.asarray(img)[:N, :N].astype(np.float32) / 255 * amp


def text_mask(text, font, cx, cy, height, s=2):
    f = ImageFont.truetype(str(FONTS / font), int(height * s * 1.25))
    img = Image.new("L", (N * s, N * s), 0)
    ImageDraw.Draw(img).text((cx * s, cy * s), text, font=f, fill=255, anchor="mm")
    return np.asarray(img.resize((N, N), Image.LANCZOS)).astype(np.float32) / 255


def blend(rgb, m, col):
    return rgb * (1 - m[..., None]) + np.asarray(col, np.float32) * m[..., None]


def main():
    star = mask(lambda d, s: d.polygon([(x * s, y * s) for x, y in star_poly(C, C, TIP, INNER)], fill=255))
    star_in = mask(lambda d, s: d.polygon([(x * s, y * s) for x, y in star_poly(C, C, TIP - 22, INNER - 16)], fill=255))
    ring_o = mask(lambda d, s: d.ellipse([(C - 205) * s, (C - 205) * s, (C + 205) * s, (C + 205) * s], fill=255))
    ring_i = mask(lambda d, s: d.ellipse([(C - 158) * s, (C - 158) * s, (C + 158) * s, (C + 158) * s], fill=255))
    ring = np.clip(ring_o - ring_i, 0, 1)
    rim = np.clip(star - star_in, 0, 1)

    # laurel: leaves round the ring, two branches meeting at the bottom
    def laurel(d, s):
        for side in (-1, 1):
            for k in range(11):
                a = math.radians(100 + side * (12 + k * 14))
                r = 182
                x, y = C + r * math.cos(a), C + r * math.sin(a)
                ang = a + side * math.radians(70)
                for off in (-1, 1):
                    lx = x + math.cos(ang + off * 0.5) * 13
                    ly = y + math.sin(ang + off * 0.5) * 13
                    d.ellipse([(lx - 11) * s, (ly - 5) * s, (lx + 11) * s, (ly + 5) * s], fill=255)
    leaves = mask(laurel)

    # the bull, the banners and their lettering
    bull = np.zeros((N, N), np.float32)
    bm = shape_mask("bull", 250, 230)
    bull[C.__int__() - 135:C.__int__() + 95, C.__int__() - 125:C.__int__() + 125] = bm
    def banner(y0, y1, inset):
        return mask(lambda d, s: d.rounded_rectangle([(C - inset) * s, y0 * s, (C + inset) * s, y1 * s], radius=10 * s, fill=255))
    top_b = banner(248, 330, 300)
    bot_b = banner(694, 776, 240)
    mid_b = banner(578, 632, 120)
    sheriff = text_mask("SHERIFF", "georgiab.ttf", C, 290, 58)
    primm = text_mask("PRIMM", "georgiab.ttf", C, 736, 58)
    mojave = text_mask("MOJAVE", "georgiab.ttf", C, 606, 34)
    stars = mask(lambda d, s: [d.polygon([(x * s, y * s) for x, y in star_poly(C + math.cos(math.radians(-90 + k * 60)) * 350,
                                                                                C + math.sin(math.radians(-90 + k * 60)) * 350, 22, 9)],
                                         fill=255) for k in range(6)])

    # colour: brass body, enamel in the fields, brass raised work, wear on the high spots only
    grime = noise(40, 0.25) + noise(8, 0.12)
    rgb = np.ones((N, N, 3), np.float32) * BRASS * (0.85 + grime[..., None] * 0.6)
    field = np.clip(star_in - ring_o, 0, 1)
    enamel_wear = np.clip((noise(16) * 0.55 + noise(4) * 0.45 - 0.30) * 6, 0, 1)   # 1 = enamel intact
    rgb = blend(rgb, field * enamel_wear, ENAMEL * (0.85 + noise(8)[..., None] * 0.3))
    disc = ring_i * enamel_wear
    rgb = blend(rgb, disc, ENAMEL_DARK * (0.9 + noise(8)[..., None] * 0.25))
    work = np.clip(rim + ring + leaves + bull + stars, 0, 1)
    rgb = blend(rgb, work * 0.9, BRASS * 1.15)
    rgb = blend(rgb, leaves * 0.55, BRASS_DARK * 1.3)
    # banners over the star rim: brass border, red enamel field, raised brass letters with a dark edge
    letters = np.clip(sheriff + primm, 0, 1)
    def edge_of(m, w):
        return np.clip(np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(w))).astype(np.float32) / 255 - m, 0, 1)
    for b in (top_b, bot_b):
        rgb = blend(rgb, b, BRASS * 1.1)
        inner = np.asarray(Image.fromarray((b * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(9))).astype(np.float32) / 255
        rgb = blend(rgb, inner * np.clip(enamel_wear + 0.4, 0, 1), ENAMEL * 0.95)
    rgb = blend(rgb, edge_of(letters, 3) * 0.8, ENAMEL_DARK * 0.6)
    rgb = blend(rgb, letters, BRASS * 1.25)
    rgb = blend(rgb, mid_b, BRASS * 1.05)
    rgb = blend(rgb, mojave, ENAMEL_DARK)
    raised = np.clip(work + letters + mid_b, 0, 1)
    # grime in the recesses, scratches on the face
    rgb *= (1 - 0.25 * np.clip(noise(5) - 0.6, 0, 1)[..., None])
    sc = Image.new("L", (N, N), 0)
    sd = ImageDraw.Draw(sc)
    for _ in range(60):
        x, y = rng.uniform(150, 870, 2)
        a, l = rng.uniform(0, math.pi), rng.uniform(10, 50)
        sd.line([(x, y), (x + math.cos(a) * l, y + math.sin(a) * l)], fill=120, width=1)
    rgb = blend(rgb, np.asarray(sc).astype(np.float32) / 255 * star, np.array([220, 190, 130]) / 255)
    rgb = np.clip(rgb, 0, 1)

    # height -> normal map (tangent space, +Y up in image = green up), specular in alpha (brass shines)
    h = 0.25 * star + 0.35 * raised + 0.2 * mid_b + 0.15 * (top_b + bot_b) - 0.15 * mojave
    h = np.asarray(Image.fromarray((np.clip(h, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5))).astype(np.float32) / 255
    gy, gx = np.gradient(h)
    k = 6.0
    nrm = np.dstack([-gx * k, gy * k, np.ones_like(h)])
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    spec = np.clip(0.25 + 0.55 * raised * (1 - 0.6 * (field + disc)), 0, 1)

    OUT.mkdir(parents=True, exist_ok=True)
    (ROOT / "_preview").mkdir(exist_ok=True)
    dif = Image.fromarray((rgb * 255).astype(np.uint8))
    nimg = Image.fromarray(np.dstack([((nrm + 1) / 2 * 255).astype(np.uint8), (spec * 255).astype(np.uint8)]), "RGBA")
    dif.save(ROOT / "_preview" / "sheriffbadge.png")
    with tempfile.TemporaryDirectory() as td:
        for img, name, fmt in ((dif, "sheriffbadge", "BC1_UNORM"), (nimg, "sheriffbadge_n", "BC3_UNORM")):
            p = Path(td) / f"{name}.png"
            img.save(p)
            subprocess.run([str(TEXCONV), "-nologo", "-y", "-f", fmt, "-m", "0", "-o", str(OUT), str(p)], check=True, capture_output=True)
            made = OUT / f"{name}.DDS"
            if made.exists():
                made.rename(OUT / "tmp.dds")
                (OUT / "tmp.dds").rename(OUT / f"{name}.dds")
    print("wrote", OUT / "sheriffbadge.dds", OUT / "sheriffbadge_n.dds")


if __name__ == "__main__":
    main()

# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10", "numpy>=1.26"]
# ///
"""Paint the Frumentarii dead-drop footlocker: a galvanized NCR ordnance locker ("NCR ORD 214") that
only a Speculator reads twice. Scratched into the front: LEG X, a charging bull, FRUM, and tally Xs;
the hasp is riveted with two gold aurei.

The vanilla footlocker mesh (Clutter\\Footlocker\\Footlocker01.NIF) keeps its UVs: this is its
256x128 atlas (architecture\\paradisefalls\\footlocker01.dds) repainted at 1024x512. The vanilla
normal map still fits. UV islands used here (pixels at 1024x512, measured from the mesh):
  lid front/back edge   (0,0)-(764,52)     reads left to right from outside
  body front/back panel (0,60)-(764,283)   reads left to right from outside (front and back share it)
  lid top / body bottom (0,287)-(655,505)  rotated 180 degrees as seen from the front
  body ends             (772,287)-(1022,506); lid ends (773,231)-(1023,282)
  hasp catch (body)     centre (801,142) r 28 ; lid centre latch centre (918,196) r 28,
                        both turned 90 degrees (texture right = up on the model)
Everything right of x 764 and above y 230 is small hardware (hinges, latch plates) and stays vanilla.

Run: uv run textures/gen_ncrlocker.py   (writes textures/out/textures/spx/clutter/ncrlocker.dds and
textures/_preview/ncrlocker*.png)
"""
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "_src/textures/architecture/paradisefalls/footlocker01.dds"
OUT = ROOT / "out/textures/spx/clutter/ncrlocker.dds"
PREVIEW = ROOT / "_preview"
TEXCONV = Path(r"C:\Users\jhaisley\Downloads\xEdit 4.1.5o\Edit Scripts\Texconvx64.exe")
FONTS = Path(r"C:\Windows\Fonts")
W, H = 1024, 512
rng = np.random.default_rng(214)

PANEL = (0, 60, 764, 283)
LIDEDGE = (0, 0, 764, 52)
LIDTOP = (0, 287, 655, 505)
ENDS = (772, 287, 1022, 506)
LIDENDS = (773, 231, 1023, 282)
HASP = (801, 142)
LATCH = (918, 196)
# latch plates on the body (772..822) and the lid (829..880), then the strip of their small edge faces
PLATES = [(770, 178, 824, 228), (827, 178, 884, 228), (764, 16, 964, 34)]


def blocky(cell, amp):
    """Random gray blocks of one size, upscaled nearest: the spangle of hot-dip galvanizing."""
    g = rng.random((H // cell + 1, W // cell + 1)).astype(np.float32)
    img = Image.fromarray((g * 255).astype(np.uint8)).resize(((W // cell + 1) * cell, (H // cell + 1) * cell), Image.NEAREST)
    return (np.asarray(img)[:H, :W].astype(np.float32) / 255 - 0.5) * amp


def smooth(cell, amp=1.0):
    g = rng.random((H // cell + 2, W // cell + 2)).astype(np.float32)
    img = Image.fromarray((g * 255).astype(np.uint8)).resize(((W // cell + 2) * cell, (H // cell + 2) * cell), Image.BICUBIC)
    return np.asarray(img)[:H, :W].astype(np.float32) / 255 * amp


def rect_mask(r, feather=3):
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).rectangle(r, fill=255)
    return np.asarray(m.filter(ImageFilter.GaussianBlur(feather))).astype(np.float32) / 255


def edge_grime(r, width):
    """0 inside a face, rising to 1 at its border: dirt and wear collect on the edges."""
    x0, y0, x1, y1 = r
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.minimum.reduce([xs - x0, x1 - xs, ys - y0, y1 - ys])
    return np.clip(1 - d / width, 0, 1) * ((xs >= x0) & (xs <= x1) & (ys >= y0) & (ys <= y1))


def blend(rgb, mask, color):
    m = mask[..., None]
    return rgb * (1 - m) + np.asarray(color, np.float32) * m


def text_img(text, font, size, stroke=0):
    f = ImageFont.truetype(str(FONTS / font), size)
    img = Image.new("L", (size * (len(text) + 2), size * 2), 0)
    ImageDraw.Draw(img).text((size // 2, size // 3), text, font=f, fill=255, stroke_width=stroke, stroke_fill=255)
    return img.crop(img.getbbox())


def stencil_text(text, font, height):
    """Stencil lettering: each glyph rendered alone, letters with closed counters bridged."""
    glyphs = []
    for ch in text:
        if ch == " ":
            glyphs.append(Image.new("L", (int(height * 0.45), height), 0))
            continue
        g = text_img(ch, font, 300)
        g = g.resize((max(1, int(g.width * height / g.height)), height), Image.LANCZOS)
        if ch in "ORDABP0468924Q":
            d = ImageDraw.Draw(g)
            bw = max(2, int(g.width * 0.09))
            cx = g.width // 2 if ch not in "RBPD" else int(g.width * 0.42)
            d.rectangle([cx - bw // 2, 0, cx + bw // 2, int(height * 0.22)], fill=0)
            if ch not in "RP4":
                d.rectangle([cx - bw // 2, int(height * 0.78), cx + bw // 2, height], fill=0)
        glyphs.append(g)
    gap = int(height * 0.12)
    out = Image.new("L", (sum(g.width for g in glyphs) + gap * (len(glyphs) - 1), height), 0)
    x = 0
    for g in glyphs:
        out.paste(g, (x, 0))
        x += g.width + gap
    return out


def place(mask_img, box, angle=0):
    """Paste a 0..255 L image into a full-size float mask, fitted into box (x0, y0, x1, y1)."""
    if angle:
        mask_img = mask_img.rotate(angle, expand=True, resample=Image.BICUBIC)
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    s = min(bw / mask_img.width, bh / mask_img.height)
    im = mask_img.resize((max(1, int(mask_img.width * s)), max(1, int(mask_img.height * s))), Image.LANCZOS)
    full = Image.new("L", (W, H), 0)
    full.paste(im, (x0 + (bw - im.width) // 2, y0 + (bh - im.height) // 2))
    return np.asarray(full).astype(np.float32) / 255


def scratch_lines(lines, width=1):
    img = Image.new("L", (W * 2, H * 2), 0)
    d = ImageDraw.Draw(img)
    for pts in lines:
        d.line([(x * 2, y * 2) for x, y in pts], fill=255, width=width * 2)
    return np.asarray(img.resize((W, H), Image.LANCZOS)).astype(np.float32) / 255


def engrave(rgb, mask, strength=1.0):
    """A scratch through the galvanizing: bright bare steel with a dark lip just below it."""
    lip = np.roll(np.roll(mask, 1, 0), 1, 1)
    rgb = blend(rgb, np.clip(lip - mask, 0, 1) * 0.55 * strength, (0.12, 0.12, 0.12))
    return blend(rgb, mask * 0.85 * strength, (0.86, 0.87, 0.86))


def bull_outline(w, h):
    """A charging bull in a few scratched strokes, facing left (Legio X Equestris): head down, horns
    forward, a heavy shoulder hump, forelegs reaching, hind legs driving, tail whipped up."""
    body = [  # unit box, x right, y down: nose, brow, hump, back, rump, driving hind leg, belly,
              # reaching foreleg, throat, jaw
        (0.06, 0.70), (0.08, 0.55), (0.16, 0.46), (0.30, 0.24), (0.40, 0.18), (0.58, 0.26), (0.78, 0.28),
        (0.86, 0.34), (0.86, 0.50), (0.97, 0.80), (0.92, 0.84), (0.78, 0.60), (0.60, 0.62), (0.44, 0.62),
        (0.38, 0.64), (0.22, 0.80), (0.17, 0.77), (0.27, 0.58), (0.18, 0.67), (0.10, 0.74), (0.06, 0.70)]
    strokes = [
        body,
        [(0.15, 0.47), (0.08, 0.40), (0.04, 0.29)],                    # near horn, curving forward and up
        [(0.19, 0.44), (0.15, 0.34)],                                  # far horn
        [(0.86, 0.34), (0.92, 0.22), (0.97, 0.12)],                    # tail whipped up
        [(0.95, 0.08), (0.99, 0.15)],                                  # its tuft
        [(0.80, 0.60), (0.73, 0.82)],                                  # far hind leg
    ]
    s = 4
    img = Image.new("L", (int(w * 1.1) * s, h * s), 0)
    d = ImageDraw.Draw(img)
    ox = 0.05 * w * s
    for p in strokes:
        d.line([(ox + x * w * s, y * h * s) for x, y in p], fill=255, width=int(1.7 * s), joint="curve")
    d.ellipse([ox + 0.115 * w * s, 0.55 * h * s, ox + 0.140 * w * s, 0.58 * h * s], fill=255)   # eye
    return img.resize((int(w * 1.1), h), Image.LANCZOS)


def gouge(rgb, mask, strength=1.0):
    """A hand-cut scratch, knife point dragged through the zinc: a broken, doubled cut of dull bare
    steel with a dark burr on both sides, not a clean bright line."""
    streak = rng.random((H, W * 4 // 6)).astype(np.float32)
    streak = np.asarray(Image.fromarray((streak * 255).astype(np.uint8)).resize((W, H), Image.BILINEAR)).astype(np.float32) / 255
    cut = mask * np.clip((streak - 0.18) * 3, 0, 1)                         # skips where the point jumped
    cut = np.maximum(cut, np.roll(np.roll(mask, 1, 1), -1, 0) * 0.45 * np.clip((0.7 - streak) * 3, 0, 1))  # second pass
    grow = np.asarray(Image.fromarray((np.clip(cut, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))).astype(np.float32) / 255
    rgb = blend(rgb, np.clip(grow - cut, 0, 1) * 0.6 * strength, (0.10, 0.10, 0.10))
    return blend(rgb, cut * 0.8 * strength, (0.70, 0.71, 0.70))


def coin(r):
    """A gold aureus, 2r across, laureate head facing right; RGBA."""
    s = 4
    R = r * s
    img = Image.new("RGBA", (2 * R, 2 * R), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([0, 0, 2 * R - 1, 2 * R - 1], fill=(120, 86, 30, 255))
    d.ellipse([R * 0.12, R * 0.12, R * 1.88, R * 1.88], fill=(196, 150, 62, 255))
    for i in range(36):  # beaded border
        a = i / 36 * 2 * np.pi
        cx, cy = R + np.cos(a) * R * 0.80, R + np.sin(a) * R * 0.80
        d.ellipse([cx - R * 0.045, cy - R * 0.045, cx + R * 0.045, cy + R * 0.045], fill=(232, 196, 110, 255))
    head = [(0.62, 0.36), (0.66, 0.46), (0.71, 0.52), (0.66, 0.55), (0.66, 0.62), (0.60, 0.66), (0.58, 0.76),
            (0.44, 0.80), (0.38, 0.70), (0.34, 0.56), (0.36, 0.40), (0.46, 0.30), (0.56, 0.30)]
    d.polygon([(x * 2 * R, y * 2 * R) for x, y in head], fill=(150, 108, 40, 255))
    d.polygon([(x * 2 * R - R * 0.04, y * 2 * R - R * 0.04) for x, y in head], fill=(224, 182, 92, 255))
    for i in range(5):  # laurel leaves along the back of the head
        cx, cy = (0.42 - i * 0.012) * 2 * R, (0.34 + i * 0.08) * 2 * R
        d.ellipse([cx - R * 0.07, cy - R * 0.04, cx + R * 0.07, cy + R * 0.04], fill=(150, 108, 40, 255))
    # neck truncation and a worn highlight
    d.rectangle([0.44 * 2 * R, 0.78 * 2 * R, 0.60 * 2 * R, 0.82 * 2 * R], fill=(150, 108, 40, 255))
    return img.resize((2 * r, 2 * r), Image.LANCZOS)


def main():
    src = Image.open(SRC).convert("RGB").resize((W, H), Image.LANCZOS)
    base = np.asarray(src).astype(np.float32) / 255
    L = base.mean(-1)
    detail = L - np.asarray(Image.fromarray((L * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(12))).astype(np.float32) / 255

    # galvanized steel: blocky spangle at three scales over a cool mid gray, vanilla grime kept as detail
    spangle = blocky(6, 0.07) + blocky(12, 0.10) + blocky(24, 0.08)
    soft = np.asarray(Image.fromarray(((spangle + 0.5) * 255).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))).astype(np.float32) / 255 - 0.5
    gray = 0.52 + soft + smooth(16, 0.10) - 0.05 + detail * 0.6 - smooth(48, 0.10)
    metal = np.clip(gray, 0.08, 0.95)[..., None] * np.array([0.97, 1.0, 1.0], np.float32)

    hardware = np.zeros((H, W), np.float32)
    hardware[:230, 764:] = 1
    # the latch plates (body and lid, both sides of the hasp) and their thin edge faces are galvanized
    # sheet like the box, not vanilla hardware
    for x0, y0, x1, y1 in PLATES:
        hardware[y0:y1, x0:x1] = 0
    hardware = np.asarray(Image.fromarray((hardware * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2))).astype(np.float32) / 255
    rgb = metal * (1 - hardware[..., None]) + base * hardware[..., None]

    # rust: blotches that favour face edges, and grime toward every edge
    rust_n = smooth(24) * 0.6 + smooth(6) * 0.4
    for r in (PANEL, LIDEDGE, LIDTOP, ENDS, LIDENDS):
        e = edge_grime(r, 26)
        rgb = blend(rgb, e * 0.30, (0.16, 0.15, 0.13))
        rust = np.clip((rust_n + e * 0.40 - 0.86) * 4, 0, 1) * rect_mask(r, 1)
        rgb = blend(rgb, rust * 0.55, (0.36, 0.20, 0.11))
    rust = np.clip((smooth(10) - 0.88) * 6, 0, 1) * (1 - hardware)
    rgb = blend(rgb, rust * 0.45, (0.33, 0.17, 0.09))
    # latch plates: a darker pressed rim, so they read as separate plates riveted on
    for r in PLATES[:2]:
        rgb = blend(rgb, edge_grime(r, 6) * 0.55, (0.20, 0.20, 0.19))

    # old red primer showing along the lid seam (top of the body panel, bottom of the lid edge)
    for y0, y1 in ((60, 64), (48, 52)):
        band = np.zeros((H, W), np.float32)
        band[y0:y1, 0:764] = 1
        band *= np.clip((smooth(5) * 0.6 + smooth(20) * 0.4 - 0.45) * 3, 0, 1)
        rgb = blend(rgb, band * 0.7, (0.42, 0.10, 0.08))

    # lid top: NCR ORD 214, cream stencil paint, worn through in places (rotated 180: read from the front)
    stencil = stencil_text("NCR ORD 214", "bahnschrift.ttf", 120)
    x0, y0, x1, y1 = LIDTOP
    m = place(stencil, (x0 + 70, y0 + 70, x1 - 70, y1 - 70), angle=180)
    wear = np.clip((smooth(5) * 0.5 + smooth(14) * 0.5 - 0.30) * 2.4, 0, 1)
    rgb = blend(rgb, m * wear * 0.88, (0.86, 0.82, 0.66))

    # front panel (and back, which shares it): the marks a Speculator looks for
    px0, py0, px1, py1 = PANEL
    words = np.maximum(place(text_img("LEG X", "segoepr.ttf", 200), (250, 90, 350, 120)),
                       place(text_img("FRUM", "segoepr.ttf", 200), (674, 242, 744, 268)))
    rgb = gouge(rgb, words)
    marks = np.zeros((H, W), np.float32)
    marks = np.maximum(marks, place(bull_outline(330, 210), (205, 124, 345, 210)))
    # tally Xs low on the left, a few stray scratches
    lines = [[(34, 246), (50, 262)], [(50, 246), (34, 262)], [(60, 252), (72, 264)], [(72, 252), (60, 264)],
             [(428, 150), (452, 147)], [(430, 158), (448, 156)], [(520, 120), (566, 102)], [(140, 210), (176, 236)],
             [(600, 180), (640, 176)]]
    marks = np.maximum(marks, scratch_lines(lines))
    rgb = engrave(rgb, marks * 0.9)
    # a chalk X on one end, for the courier
    chalk = scratch_lines([[(872, 380), (918, 430)], [(918, 380), (872, 430)]], width=3)
    chalk *= np.clip((smooth(3) - 0.2) * 2, 0, 1)
    rgb = blend(rgb, chalk * 0.7, (0.88, 0.88, 0.84))

    # random light scratches everywhere on the big faces
    sl = []
    for _ in range(70):
        x, y = rng.uniform(0, 760), rng.uniform(0, 505)
        a, n = rng.uniform(0, np.pi), rng.uniform(6, 30)
        sl.append([(x, y), (x + np.cos(a) * n, y + np.sin(a) * n)])
    rgb = engrave(rgb, scratch_lines(sl) * 0.35 * (1 - hardware), 0.8)

    out = Image.fromarray((np.clip(rgb, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").convert("RGBA")
    # the aurei, turned so they stand upright on the model (texture right = up)
    for (cx, cy), r in ((HASP, 27), (LATCH, 27)):
        c = coin(r).transpose(Image.ROTATE_270)
        out.alpha_composite(c, (cx - r, cy - r))

    PREVIEW.mkdir(exist_ok=True)
    out.save(PREVIEW / "ncrlocker.png")
    # a front view for the eye: lid edge over panel, and the lid top turned to read from the front
    lid = out.crop(LIDTOP).rotate(180)
    front = out.crop((0, 0, 764, 283))
    view = Image.new("RGBA", (764, lid.height + front.height + 10), (40, 40, 40, 255))
    view.paste(lid, ((764 - lid.width) // 2, 0))
    view.paste(front, (0, lid.height + 10))
    view.save(PREVIEW / "ncrlocker_view.png")

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        png = Path(td) / "ncrlocker.png"
        out.convert("RGB").convert("RGBA").save(png)
        subprocess.run([str(TEXCONV), "-nologo", "-y", "-f", "BC1_UNORM", "-m", "0", "-o", str(OUT.parent), str(png)],
                       check=True, capture_output=True)
        made = OUT.parent / "ncrlocker.DDS"   # texconv keeps the png stem but writes an upper-case extension
        if made.exists() and made.name != OUT.name:
            made.rename(OUT.parent / "tmp.dds"); (OUT.parent / "tmp.dds").rename(OUT)
    print("wrote", OUT, OUT.stat().st_size)


if __name__ == "__main__":
    main()

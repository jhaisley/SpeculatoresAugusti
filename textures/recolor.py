# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10", "numpy>=1.26"]
# ///
"""Recolor vanilla diffuse textures for Speculatores Augusti.

- Reads jobs from textures/recolor.json.
- DDS -> PNG via texconv, recolor RGB with numpy, alpha copied byte-for-byte,
  PNG -> DDS via texconv in the SAME format as the source, with full mipmaps.
- Writes before/after previews to textures/_preview/ and verifies alpha is unchanged.

Run: uv run textures/recolor.py
"""
import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "_src"
OUT = ROOT / "out"
PREVIEW = ROOT / "_preview"
TEXCONV = Path(r"C:\Users\jhaisley\Downloads\xEdit 4.1.5o\Edit Scripts\Texconvx64.exe")

FOURCC_TO_TEXCONV = {b"DXT1": "BC1_UNORM", b"DXT3": "BC2_UNORM", b"DXT5": "BC3_UNORM", b"ATI2": "BC5_UNORM"}


def dds_format(path: Path) -> str:
    head = path.read_bytes()[:148]
    if head[:4] != b"DDS ":
        raise ValueError(f"not a DDS: {path}")
    pf_flags = struct.unpack_from("<I", head, 80)[0]
    fourcc = head[84:88]
    if pf_flags & 0x4:  # DDPF_FOURCC
        if fourcc == b"DX10":
            dxgi = struct.unpack_from("<I", head, 128)[0]
            return {98: "BC7_UNORM", 71: "BC1_UNORM", 77: "BC3_UNORM"}.get(dxgi, "BC3_UNORM")
        return FOURCC_TO_TEXCONV[fourcc]
    bits = struct.unpack_from("<I", head, 88)[0]
    return "B8G8R8A8_UNORM" if bits == 32 else "B8G8R8X8_UNORM"


def dds_mips(path: Path) -> int:
    head = path.read_bytes()[:32]
    return max(1, struct.unpack_from("<I", head, 28)[0])


def splice_alpha_blocks(src: Path, dest: Path, fmt: str) -> bool:
    """For BC2/BC3, copy the 8-byte alpha half of every 16-byte block from src into dest.
    Requires identical dimensions, mip count and header size. Returns True if spliced."""
    if not (fmt.startswith("BC2") or fmt.startswith("BC3")):
        return False
    s, d = bytearray(src.read_bytes()), bytearray(dest.read_bytes())
    hs = 128 + (20 if s[84:88] == b"DX10" else 0)
    hd = 128 + (20 if d[84:88] == b"DX10" else 0)
    if s[12:20] != d[12:20] or dds_mips(src) != dds_mips(dest) or len(s) - hs != len(d) - hd:
        return False
    for off in range(0, len(s) - hs, 16):
        d[hd + off : hd + off + 8] = s[hs + off : hs + off + 8]
    dest.write_bytes(bytes(d))
    return True


def run_texconv(args):
    subprocess.run([str(TEXCONV), "-nologo", "-y", *args], check=True, capture_output=True)


def to_png(dds: Path, workdir: Path) -> Path:
    run_texconv(["-ft", "png", "-m", "1", "-o", str(workdir), str(dds)])
    return workdir / (dds.stem + ".png")


# ---------- recipes: take float RGB in [0,1] (H,W,3), return float RGB ----------
def lum(rgb):
    return (0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2])[..., None]


def hsv_mask_red(rgb, sat_min=0.25):
    mx, mn = rgb.max(-1), rgb.min(-1)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    reddish = (r >= g) & (r >= b) & ((r - np.maximum(g, b)) > 0.06)
    return (reddish & (sat > sat_min)).astype(np.float32)[..., None]


def matte_black(rgb):
    L = lum(rgb)
    out = (0.07 + 0.28 * L) * np.array([0.93, 0.96, 1.0])
    return np.clip(out, 0, 1)


def dark_iron(rgb):
    L = lum(rgb)
    return np.clip((0.09 + 0.38 * L) * np.array([0.95, 0.95, 0.97]), 0, 1)


def black_burlap(rgb):
    """Metal goes matte black; wood (warm, mid-sat) goes dark burlap brown."""
    L = lum(rgb)
    mx, mn = rgb.max(-1), rgb.min(-1)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)[..., None]
    warm = ((rgb[..., 0] > rgb[..., 2] + 0.05) & (sat[..., 0] > 0.2)).astype(np.float32)[..., None]
    metal = matte_black(rgb)
    burlap = (0.12 + 0.45 * L) * np.array([0.62, 0.52, 0.38])
    return np.clip(warm * burlap + (1 - warm) * metal, 0, 1)


def black_crimson(rgb):
    red = hsv_mask_red(rgb)
    L = lum(rgb)
    steel = (0.08 + 0.33 * L) * np.array([0.90, 0.93, 1.0])
    crimson = (0.10 + 0.55 * L) * np.array([0.55, 0.06, 0.08])
    return np.clip(red * crimson + (1 - red) * steel, 0, 1)


def sunbleached_canvas(rgb):
    red = hsv_mask_red(rgb, 0.18)
    L = lum(rgb)
    khaki = (0.35 + 0.65 * L) * np.array([0.86, 0.80, 0.64])
    faded = rgb * 0.5 + (0.30 + 0.60 * L) * np.array([0.82, 0.77, 0.63]) * 0.5
    return np.clip(red * khaki + (1 - red) * faded, 0, 1)


def charcoal(rgb):
    L = lum(rgb)
    return np.clip((0.10 + 0.50 * L) * np.array([0.78, 0.82, 0.88]), 0, 1)


def duster_gray(rgb):
    L = lum(rgb)
    gray = (0.08 + 0.72 * L) * np.array([0.80, 0.77, 0.72])
    return np.clip(rgb * 0.3 + gray * 0.7, 0, 1)


def duster_black(rgb):
    """Recon duster: the Speculator's duster taken down to dark grey and black."""
    L = lum(rgb)
    dark = (0.015 + 0.22 * L) * np.array([0.80, 0.82, 0.86])
    return np.clip(rgb * 0.04 + dark * 0.96, 0, 1)


def cowl_smoked(rgb):
    L = lum(rgb)
    dusty = (0.10 + 0.60 * L) * np.array([0.74, 0.68, 0.56])
    return np.clip(rgb * 0.25 + dusty * 0.75, 0, 1)


def soot_iron(rgb):
    """Mourning Steel: soot-darkened iron; the brassy/olive trim becomes tarnished bronze."""
    L = lum(rgb)
    mx, mn = rgb.max(-1), rgb.min(-1)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)[..., None]
    warm = ((rgb[..., 0] > rgb[..., 2] + 0.04) & (sat[..., 0] > 0.15)).astype(np.float32)[..., None]
    iron = (0.06 + 0.34 * L) * np.array([0.92, 0.90, 0.90])
    bronze = (0.10 + 0.55 * L) * np.array([0.62, 0.42, 0.20])
    return np.clip(warm * bronze + (1 - warm) * iron, 0, 1)


RECIPES = {f.__name__: f for f in (matte_black, dark_iron, black_burlap, black_crimson, sunbleached_canvas, charcoal, duster_gray, duster_black, cowl_smoked, soot_iron)}

# region paints keep the source's luminance detail: (base + gain * L) * tint
PAINTS = {
    "crimson": (0.06, 0.55, (0.52, 0.05, 0.07)),
    "amber_red": (0.10, 0.70, (0.80, 0.30, 0.10)),
    "amber_red_heavy": (0.05, 0.45, (0.62, 0.14, 0.05)),
    "bronze": (0.10, 0.60, (0.62, 0.42, 0.20)),
    "faded_crimson": (0.10, 0.50, (0.48, 0.12, 0.11)),
    "stencil_crimson": (0.28, 0.50, (0.55, 0.07, 0.08)),
}

# stamp shapes: polygons in a unit box (x right, y down), drawn left-right symmetric
_BULL_HALF = [
    # brow, then the left horn (inner edge out to the tip, outer edge back), ear, cheek, muzzle
    [(0.50, 0.30), (0.40, 0.30), (0.33, 0.27), (0.23, 0.23), (0.15, 0.17), (0.10, 0.09),
     (0.07, 0.02), (0.03, 0.10), (0.04, 0.21), (0.11, 0.31), (0.22, 0.38), (0.33, 0.40),
     (0.20, 0.45), (0.28, 0.50), (0.37, 0.48), (0.38, 0.62), (0.41, 0.80), (0.44, 0.90),
     (0.50, 0.92)],
]

def text_mask(text, font, w, h, mirror=False):
    """Antialiased 0..1 mask of text in a Windows font, stretched to fill w x h pixels. mirror flips it
    left-right, for UV islands that are mirrored on the model (the duster's back)."""
    from PIL import ImageDraw, ImageFont
    f = ImageFont.truetype(str(Path(r"C:\Windows\Fonts") / font), 400)
    img = Image.new("L", (400 * (len(text) + 1), 600), 0)
    ImageDraw.Draw(img).text((50, 50), text, font=f, fill=255)
    img = img.crop(img.getbbox())
    if mirror:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    return np.asarray(img.resize((w, h), Image.LANCZOS)).astype(np.float32) / 255.0


def shape_mask(name, w, h):
    """Antialiased 0..1 mask of a stamp shape, w x h pixels."""
    if name != "bull":
        raise ValueError(f"unknown shape {name}")
    s = 8
    img = Image.new("L", (w * s, h * s), 0)
    from PIL import ImageDraw
    d = ImageDraw.Draw(img)
    for half in _BULL_HALF:
        poly = half + [(1 - x, y) for x, y in reversed(half)]
        d.polygon([(x * w * s, y * h * s) for x, y in poly], fill=255)
    # eyes: small holes read as a mask, not a blob
    for ex in (0.43, 0.57):
        d.ellipse([((ex - 0.025) * w * s, 0.50 * h * s), ((ex + 0.025) * w * s, 0.55 * h * s)], fill=0)
    return np.asarray(img.resize((w, h), Image.LANCZOS)).astype(np.float32) / 255.0


def erase_warm(src_rgb, rgb, x0, y0, x1, y1):
    """Paint out warm, saturated marks (stencilled numbers) inside a rect with the surrounding ground."""
    r, g, b = src_rgb[..., 0], src_rgb[..., 1], src_rgb[..., 2]
    warm = ((r > b + 0.12) & (r > 0.22)).astype(np.uint8) * 255
    box = np.zeros_like(warm)
    box[y0:y1, x0:x1] = 1
    warm = warm * box
    grown = np.asarray(Image.fromarray(warm).filter(ImageFilter.MaxFilter(7)).filter(ImageFilter.GaussianBlur(1.5))).astype(np.float32) / 255.0
    # fill each masked pixel with a local average of the unmasked pixels around it
    keep = 1.0 - grown
    def blur(a, r=9, passes=3):  # repeated box blur, close to a Gaussian
        for _ in range(passes):
            for ax in (0, 1):
                pad = np.pad(a, [(r + 1, r) if i == ax else (0, 0) for i in range(2)], mode="edge")
                c = np.cumsum(pad, axis=ax)
                a = (np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)
        return a
    den = np.maximum(blur(keep), 1e-4)
    fill = np.dstack([blur(rgb[..., c] * keep) / den for c in range(3)])
    return rgb * (1 - grown[..., None]) + fill * grown[..., None]


def apply_regions(src_rgb, rgb, regions, seed):
    """Paint rectangular regions (fractions of the texture) on top of the recipe result.
    Each region: {"rect": [x0, y0, x1, y1], "paint": name, "dark_only": optional max source luminance,
    "weathered": optional 0..1 amount of mottling, "opacity": optional 0..1, "shape": optional stamp
    name (paint only inside that shape, fitted to the rect), "text" (+ "font", "mirror"): paint only
    inside that text, stretched to the rect, "shade_from_result": shade the paint from the
    result so far rather than the source, "erase_warm": true to paint out warm
    stencilled marks in the rect first}. Rect edges are feathered by 2 px."""
    h, w = rgb.shape[:2]
    L = lum(src_rgb)
    rng = np.random.default_rng(seed)
    for reg in regions:
        x0, y0, x1, y1 = reg["rect"]
        px0, py0, px1, py1 = int(x0 * w), int(y0 * h), int(x1 * w), int(y1 * h)
        if reg.get("erase_warm"):
            rgb = erase_warm(src_rgb, rgb, px0, py0, px1, py1)
            if "paint" not in reg:
                continue
        mask = np.zeros((h, w), np.float32)
        if reg.get("text"):
            mask[py0:py1, px0:px1] = text_mask(reg["text"], reg.get("font", "impact.ttf"), px1 - px0, py1 - py0, reg.get("mirror", False))
        elif reg.get("shape"):
            mask[py0:py1, px0:px1] = shape_mask(reg["shape"], px1 - px0, py1 - py0)
        else:
            mask[py0:py1, px0:px1] = 1.0
            img = Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2))
            mask = np.asarray(img).astype(np.float32) / 255.0
        mask *= reg.get("opacity", 1.0)
        if "dark_only" in reg:
            mask *= (L[..., 0] <= reg["dark_only"]).astype(np.float32)
        if reg.get("weathered"):
            noise = np.asarray(Image.fromarray((rng.random((h // 8, w // 8)) * 255).astype(np.uint8)).resize((w, h), Image.BILINEAR)).astype(np.float32) / 255.0
            mask *= 1.0 - reg["weathered"] * noise
        base, gain, tint = PAINTS[reg["paint"]]
        # shade from the result so far (e.g. after erase_warm) instead of the source when asked
        shade = lum(rgb) if reg.get("shade_from_result") else L
        paint = (base + gain * shade) * np.array(tint)
        rgb = rgb * (1 - mask[..., None]) + paint * mask[..., None]
    return np.clip(rgb, 0, 1)


def main():
    jobs = json.loads((ROOT / "recolor.json").read_text())["jobs"]
    PREVIEW.mkdir(exist_ok=True)
    report = []
    only = set(sys.argv[1:])  # optional job keys to run
    for job in jobs:
        if only and job["key"] not in only:
            continue
        src = SRC / job["source"]
        if not src.exists():
            print(f"MISSING source {src}", file=sys.stderr)
            continue
        fmt = dds_format(src)
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            png = to_png(src, td)
            img = Image.open(png).convert("RGBA")
            arr = np.asarray(img).astype(np.float32) / 255.0
            rgb, alpha = arr[..., :3], np.asarray(img)[..., 3]
            new_rgb = RECIPES[job["recipe"]](rgb)
            if job.get("regions"):
                new_rgb = apply_regions(rgb, new_rgb, job["regions"], seed=len(job["key"]))
            out_arr = np.dstack([(new_rgb * 255 + 0.5).clip(0, 255).astype(np.uint8), alpha])
            out_png = td / (Path(job["output"]).stem + ".png")
            Image.fromarray(out_arr, "RGBA").save(out_png)
            dest = OUT / job["output"]
            dest.parent.mkdir(parents=True, exist_ok=True)
            # texconv writes <stem>.dds into -o dir
            run_texconv(["-f", fmt, "-m", str(dds_mips(src)), "-o", str(dest.parent), str(out_png)])
            spliced = splice_alpha_blocks(src, dest, fmt)
            # alpha check (BC1 has 1-bit alpha; compare at 1-bit for BC1, exact for PNG stage)
            back = Image.open(to_png(dest, td / "chk" if (td / "chk").mkdir() is None else td)).convert("RGBA")
            a_back = np.asarray(back)[..., 3]
            if spliced:
                alpha_ok = True  # alpha blocks are the source's exact bytes
            elif fmt.startswith("BC1"):
                alpha_ok = np.array_equal(a_back > 127, alpha > 127)
            else:
                alpha_ok = int(np.abs(a_back.astype(int) - alpha.astype(int)).max()) <= 16  # BC3 alpha block quantization
            # preview
            w = 512
            before = img.resize((w, int(img.height * w / img.width)))
            after = Image.fromarray(out_arr, "RGBA").resize(before.size)
            prev = Image.new("RGBA", (w * 2, before.height))
            prev.paste(before, (0, 0))
            prev.paste(after, (w, 0))
            prev.save(PREVIEW / f"{job['key']}.png")
        report.append((job["key"], fmt, "alpha-ok" if alpha_ok else "ALPHA-CHANGED", job["output"]))
    for r in report:
        print("\t".join(r))


if __name__ == "__main__":
    main()

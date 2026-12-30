# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10", "numpy>=1.26"]
# ///
"""Take Ulysses' "21" out of the duster's specular map.

The recolor paints over the "21" on the duster's back, but the (YUP) normal map's alpha channel, the
specular map, still has the numerals as bright glossy shapes, so a ghost "21" catches the light. The
normal map's RGB (folds, the centre seam) has no trace of them and is kept as is. This writes a copy
with the specular inside the patch capped at the surrounding cloth's level, feathered at the edges.
Both dusters' texture sets use it.

Run: uv run textures/flatten_normal.py
"""
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from recolor import OUT, SRC, dds_format, dds_mips, run_texconv, to_png  # noqa: E402

SOURCE = SRC / "textures/nvdlc04/armor/ulysses/ujacketjacket21_n.dds"
OUTPUT = OUT / "textures/spx/armor/duster/dusterjacket_n.dds"
RECT = (0.351, 0.293, 0.467, 0.395)   # the "21" (same rectangle the recolor erases, recolor.json)
FEATHER = 0.012                       # soft edge, as a fraction of the texture size


def main():
    fmt = dds_format(SOURCE)
    with tempfile.TemporaryDirectory() as td:
        td = Path(td)
        img = Image.open(to_png(SOURCE, td)).convert("RGBA")
        a = np.asarray(img).astype(np.float32)
        h, w = a.shape[:2]
        x0, y0, x1, y1 = RECT
        ys, xs = np.mgrid[0:h, 0:w]
        u, v = (xs + 0.5) / w, (ys + 0.5) / h
        # 1 inside the rectangle, falling to 0 over FEATHER outside it
        dx = np.maximum(np.maximum(x0 - u, u - x1), 0)
        dy = np.maximum(np.maximum(y0 - v, v - y1), 0)
        m = np.clip(1 - np.hypot(dx, dy) / FEATHER, 0, 1)[..., None]
        # specular to match: the median alpha in a ring just outside the patch
        ring = (m[..., 0] == 0) & (np.hypot(dx, dy) < FEATHER * 4)
        spec = float(np.median(a[..., 3][ring]))
        out = a.copy()
        capped = np.minimum(a[..., 3], spec)
        out[..., 3] = a[..., 3] * (1 - m[..., 0]) + capped * m[..., 0]
        png = td / (OUTPUT.stem + ".png")
        Image.fromarray(out.round().clip(0, 255).astype(np.uint8), "RGBA").save(png)
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        run_texconv(["-f", fmt, "-m", str(dds_mips(SOURCE)), "-o", str(OUTPUT.parent), str(png)])
        prev = Path(__file__).resolve().parent / "_preview" / "duster_jacket_normal.png"
        both = Image.new("RGBA", (1024, 512))
        both.paste(img.resize((512, 512)), (0, 0))
        both.paste(Image.fromarray(out.round().clip(0, 255).astype(np.uint8), "RGBA").resize((512, 512)), (512, 0))
        both.getchannel("A").save(prev)  # the specular before and after
    print(f"{fmt}\tspecular {spec:.0f}\t{OUTPUT.relative_to(OUT)}")


if __name__ == "__main__":
    main()

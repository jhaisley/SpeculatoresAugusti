# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=10"]
# ///
"""Write the Pip-Boy inventory icon for the Signet Ring of Augustus: a 256x256 uncompressed BGRA DDS,
white line art on alpha like the vanilla apparel icons (the Pip-Boy tints it). The ring is seen in
three-quarter view: a band, and on top an oval bezel engraved with an eagle-and-laurel seal.

Usage: uv run build/gen_ringicon.py <out-folder>   (writes signet_ring.dds)
"""
from pathlib import Path
import struct
import sys

from PIL import Image, ImageDraw

N = 256
S = 4                  # supersampling
A = 202                # vanilla icons peak at alpha 202
DY = 7                 # bezel sits on the top of the band


def draw():
    img = Image.new("L", (N * S, N * S), 0)
    d = ImageDraw.Draw(img)

    def ell(cx, cy, rx, ry, fill):
        d.ellipse([(cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S], fill=fill)

    # band: an outer ellipse with the finger hole cut out, the back rim a little thinner
    ell(128, 152, 44, 30, 255)
    ell(128, 149, 35, 22, 0)
    # inner shading line on the front of the band
    d.arc([(128 - 40) * S, (152 - 26) * S, (128 + 40) * S, (152 + 26) * S], 20, 160, fill=0, width=2 * S)
    # bezel: a raised oval on top of the band, outlined, with the seal cut into it
    ell(128, 116 + DY, 30, 21, 255)
    ell(128, 116 + DY, 25, 16.5, 0)
    ell(128, 116 + DY, 22, 14, 255)
    # seal: an eagle (spread wings) over a short laurel line, cut out of the bezel face
    eagle = [(x, y + DY) for x, y in [(128, 104), (131, 109), (142, 105), (138, 112), (133, 114), (134, 121),
                                      (128, 126), (122, 121), (123, 114), (118, 112), (114, 105), (125, 109)]]
    d.polygon([(x * S, y * S) for x, y in eagle], fill=0)
    for side in (-1, 1):
        for i in range(3):
            x = 128 + side * (8 + i * 4)
            ell(x, 125 + DY - i * 2, 2.2, 1.3, 0)
    return img.resize((N, N), Image.LANCZOS)


def main():
    mask = draw()
    px = bytearray()
    for v in mask.tobytes():
        px += bytes((255, 255, 255, v * A // 255))
    DDSD = 0x1 | 0x2 | 0x4 | 0x8 | 0x1000
    header = struct.pack(
        "<4sIIIIIII44sIIIIIIIIIIIII",
        b"DDS ", 124, DDSD, N, N, N * 4, 0, 0, bytes(44),
        32, 0x41, 0, 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,  # DDPF_RGB | ALPHAPIXELS, BGRA
        0x1000, 0, 0, 0, 0,
    )
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "signet_ring.dds").write_bytes(header + bytes(px))


if __name__ == "__main__":
    main()

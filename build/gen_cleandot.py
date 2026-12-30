# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Write the HUD clean-kill dots: 32x32 anti-aliased discs as uncompressed BGRA DDS, one green and
one red (pre-coloured: the HUD tints images with its own colour, so a white dot can't be recoloured).

Usage: uv run build/gen_cleandot.py <out-folder>   (writes cleandot_green.dds and cleandot_red.dds)
"""
from pathlib import Path
import struct
import sys

N = 32
COLOURS = {"green": (80, 255, 80), "red": (255, 60, 60)}


def disc(rgb):
    r, g, b = rgb
    px = bytearray()
    for y in range(N):
        for x in range(N):
            # coverage of the pixel by a disc of radius 15 centred in the texture (4x4 supersampling)
            cov = 0
            for sy in range(4):
                for sx in range(4):
                    dx = x + (sx + 0.5) / 4 - N / 2
                    dy = y + (sy + 0.5) / 4 - N / 2
                    cov += dx * dx + dy * dy <= 15 * 15
            px += bytes((b, g, r, round(cov * 255 / 16)))
    return bytes(px)


DDSD_CAPS, DDSD_HEIGHT, DDSD_WIDTH, DDSD_PITCH, DDSD_PIXELFORMAT = 0x1, 0x2, 0x4, 0x8, 0x1000
header = struct.pack(
    "<4sIIIIIII44sIIIIIIIIIIIII",
    b"DDS ", 124, DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PITCH | DDSD_PIXELFORMAT,
    N, N, N * 4, 0, 0, bytes(44),
    32, 0x41, 0, 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,  # DDPF_RGB | ALPHAPIXELS, BGRA
    0x1000, 0, 0, 0, 0,
)
out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
for name, rgb in COLOURS.items():
    (out / f"cleandot_{name}.dds").write_bytes(header + disc(rgb))

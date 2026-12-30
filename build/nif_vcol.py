# /// script
# requires-python = ">=3.11"
# ///
"""Neutralize vertex colors in a Fallout NV NIF (20.2.0.7) without changing its structure.

Usage: uv run build/nif_vcol.py IN.nif OUT.nif [--target 0.8] [--report]
Each NiTriShapeData/NiTriStripsData vertex color becomes gray at its own luminance, so the mesh
keeps its baked shading but no longer tints the texture. With --target, the grays are scaled so
their average is that brightness (the tent's baked colors are dark, about 0.29 as gray) (the Legion soldier's tent bakes in a dark
red, which turned the sun-bleached recolor red). Byte sizes stay the same, so no offsets move.
"""
import struct
import sys


def geometry_blocks(d):
    o = d.index(b"\n") + 1
    o += 5
    _uv, nb, _uv2 = struct.unpack_from("<III", d, o); o += 12
    for _ in range(3):
        o += 1 + d[o]
    nt, = struct.unpack_from("<H", d, o); o += 2
    types = []
    for _ in range(nt):
        l, = struct.unpack_from("<I", d, o); o += 4
        types.append(d[o:o + l].decode()); o += l
    tidx = struct.unpack_from(f"<{nb}H", d, o); o += 2 * nb
    sizes = struct.unpack_from(f"<{nb}I", d, o); o += 4 * nb
    ns, _ = struct.unpack_from("<II", d, o); o += 8
    for _ in range(ns):
        l, = struct.unpack_from("<I", d, o); o += 4 + l
    ng, = struct.unpack_from("<I", d, o); o += 4 + 4 * ng
    for i in range(nb):
        if types[tidx[i] & 0x7FFF] in ("NiTriShapeData", "NiTriStripsData"):
            yield o
        o += sizes[i]


def color_span(d, o):
    """(offset, count) of a geometry block's RGBA float vertex colors, or None."""
    q = o + 4                      # group id
    n, = struct.unpack_from("<H", d, q); q += 4   # num vertices, keep + compress flags
    if d[q]:
        q += 1 + 12 * n
    else:
        q += 1
    vflags, = struct.unpack_from("<H", d, q); q += 2
    if d[q]:
        q += 1 + 12 * n
        if vflags & 0x1000:
            q += 24 * n            # tangents + bitangents
    else:
        q += 1
    q += 16                        # center, radius
    if not d[q]:
        return None
    return q + 1, n


def main():
    src, dst = sys.argv[1], sys.argv[2]
    target = float(sys.argv[sys.argv.index("--target") + 1]) if "--target" in sys.argv else 0.0
    d = bytearray(open(src, "rb").read())
    for o in geometry_blocks(bytes(d)):
        span = color_span(d, o)
        if not span:
            print("block at", o, "has no vertex colors")
            continue
        q, n = span
        cols = [struct.unpack_from("<4f", d, q + 16 * k) for k in range(n)]
        avg = [round(sum(c[j] for c in cols) / n, 3) for j in range(3)]
        lums = [0.2126 * r + 0.7152 * g + 0.0722 * b for r, g, b, _a in cols]
        scale = target / (sum(lums) / n) if target else 1.0
        for k, (lum, c) in enumerate(zip(lums, cols)):
            v = min(1.0, lum * scale)
            struct.pack_into("<4f", d, q + 16 * k, v, v, v, c[3])
        print(f"block at {o}: {n} vertex colors, average {avg} -> gray x{scale:.2f}")
    if "--report" not in sys.argv:
        open(dst, "wb").write(d)


if __name__ == "__main__":
    main()

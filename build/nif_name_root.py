"""Give a NIF's root node a name, when it has none (name index -1).

JIP's AttachModel reuses the attached model's root-node name, and crashes on a root with no name
(DoAttachModel dereferences the null string). The Niftools exporter leaves the root unnamed when the
scene's only object becomes its child, so build/gen_badge.py runs this after the export.

Points the root's name at an existing string-table entry (the first one by default, which for our
exports is the mesh's own name), so the file's size and layout don't change.

Usage: uv run --no-project python -I build/nif_name_root.py FILE.nif
"""
import struct
import sys
from pathlib import Path


def name_root(path, string_index=0):
    d = bytearray(Path(path).read_bytes())
    i = d.index(b"\n") + 1
    i += 9                                     # version, endian, user version
    nblocks, = struct.unpack_from("<I", d, i)
    i += 8                                     # block count, user version 2
    for _ in range(3):                         # author, process script, export script
        i += 1 + d[i]
    ntypes, = struct.unpack_from("<H", d, i)
    i += 2
    for _ in range(ntypes):
        n, = struct.unpack_from("<I", d, i)
        i += 4 + n
    i += 2 * nblocks + 4 * nblocks             # block type indices, block sizes
    nstr, _ = struct.unpack_from("<II", d, i)
    i += 8
    for _ in range(nstr):
        n, = struct.unpack_from("<I", d, i)
        i += 4 + n
    ngroups, = struct.unpack_from("<I", d, i)
    i += 4 + 4 * ngroups
    # block 0 (the root NiNode) starts with its name, an index into the string table
    cur, = struct.unpack_from("<i", d, i)
    if cur >= 0:
        return False
    if not 0 <= string_index < nstr:
        raise SystemExit(f"{path}: no string {string_index} to name the root with")
    struct.pack_into("<i", d, i, string_index)
    Path(path).write_bytes(bytes(d))
    return True


if __name__ == "__main__":
    for p in sys.argv[1:]:
        print(p, "root named" if name_root(p) else "root already named")

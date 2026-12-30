# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Report compile state of every SCPT owned by SpeculatoresAugusti.esp (FormID high byte = plugin index).

Usage: uv run build/check_scripts.py [path-to-esp]
SCDA = compiled bytecode length (0 means not compiled), SCTX = source length, vars = SLSD count.
"""
import struct
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else r"C:\Modlists\VNV\mods\Speculatores Augusti\SpeculatoresAugusti.esp"


def main():
    d = open(PATH, "rb").read()
    # masters count from TES4 header
    hsize = struct.unpack_from("<I", d, 4)[0]
    p, nmast = 24, 0
    while p < 24 + hsize:
        sig, ln = d[p:p + 4], struct.unpack_from("<H", d, p + 4)[0]
        nmast += sig == b"MAST"
        p += 6 + ln
    own = nmast  # own records use the plugin's own index (= number of masters)

    own_ids = set()

    def ids(off, end):
        while off < end:
            if d[off:off + 4] == b"GRUP":
                size = struct.unpack_from("<I", d, off + 4)[0]
                ids(off + 24, off + size)
                off += size
                continue
            size, _f, fid = struct.unpack_from("<III", d, off + 4)
            if fid >> 24 == own:
                own_ids.add(fid)
            off += 24 + size

    ids(24 + hsize, len(d))
    bad_total = 0

    def walk(off, end):
        nonlocal bad_total
        while off < end:
            sig = d[off:off + 4]
            if sig == b"GRUP":
                size = struct.unpack_from("<I", d, off + 4)[0]
                walk(off + 24, off + size)
                off += size
                continue
            size, _flags, fid = struct.unpack_from("<III", d, off + 4)
            if sig == b"SCPT" and (fid >> 24) == own:
                q, e, subs, edid, nvars, bad = off + 24, off + 24 + size, {}, "", 0, []
                while q < e:
                    s, ln = d[q:q + 4], struct.unpack_from("<H", d, q + 4)[0]
                    if s == b"EDID":
                        edid = d[q + 6:q + 6 + ln - 1].decode()
                    if s == b"SCRO":
                        v = struct.unpack_from("<I", d, q + 6)[0]
                        # broken: above our index, our index with no record, or a master ref whose low bits match one of our records
                        if v >> 24 > own or (v >> 24 == own and v not in own_ids) or (v >> 24 < own and (own << 24 | v & 0xFFFFFF) in own_ids):
                            bad.append(f"{v:08X}")
                    if s == b"SLSD":
                        nvars += 1
                    subs[s] = ln
                    q += 6 + ln
                print(f"{fid:08X} {edid:24s} SCDA={subs.get(b'SCDA', 0):5d} SCTX={subs.get(b'SCTX', 0):5d} vars={nvars} badrefs={bad}")
                bad_total += len(bad)
            off += 24 + size

    walk(24 + hsize, len(d))
    print("BROKEN SCRO refs:", bad_total)


if __name__ == "__main__":
    main()

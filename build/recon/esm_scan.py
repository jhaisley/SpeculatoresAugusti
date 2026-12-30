# /// script
# requires-python = ">=3.11"
# ///
"""List records of given signatures from FalloutNV.esm with their subrecords (read-only recon).
Usage: uv run build/recon/esm_scan.py SIG [SIG...] [--grep TEXT]"""
import struct, sys, zlib
ESM = r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data\FalloutNV.esm"
args = sys.argv[1:]
grep = None
if "--grep" in args:
    i = args.index("--grep"); grep = args[i + 1].lower(); args = args[:i] + args[i + 2:]
sigs = {a.encode() for a in args}
d = open(ESM, "rb").read()

def subs(b):
    q, out = 0, []
    while q + 6 <= len(b):
        s, l = b[q:q + 4], struct.unpack_from("<H", b, q + 4)[0]
        out.append((s.decode("latin1"), b[q + 6:q + 6 + l])); q += 6 + l
    return out

def walk(o, e):
    while o < e:
        sig = d[o:o + 4]
        if sig == b"GRUP":
            size = struct.unpack_from("<I", d, o + 4)[0]; walk(o + 24, o + size); o += size; continue
        size, fl, fid = struct.unpack_from("<III", d, o + 4)
        if sig in sigs:
            b = d[o + 24:o + 24 + size]
            if fl & 0x40000: b = zlib.decompress(b[4:])
            ss = subs(b)
            edid = next((v[:-1].decode("latin1") for s, v in ss if s == "EDID"), "")
            full = next((v[:-1].decode("latin1") for s, v in ss if s == "FULL"), "")
            info = " ".join(f"{s}:{v.hex() if len(v) <= 8 else len(v)}" for s, v in ss if s not in ("EDID", "FULL"))
            line = f"{sig.decode()} {fid:08X} {edid} | {full} | {info}"
            if grep is None or grep in line.lower(): print(line)
        o += 24 + size
walk(24 + struct.unpack_from("<I", d, 4)[0], len(d))

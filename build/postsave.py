# /// script
# requires-python = ">=3.11"
# ///
"""Post-save fixups for a plugin written by xEdit 4.1.5t, in place. Usage: uv run build/postsave.py <plugin.esp>

- WRLD: drop OFST (and its XXXX size prefix). 4.1.5t copies the master worldspace's cell offset table
  (~177 KB) into our WastelandNV override; 4.1.5o and the GECK don't, and it describes the master's layout.
- SCPT: drop the trailing NUL 4.1.5t appends to SCTX (script source); the GECK and 4.1.5o store none.
Record and GRUP sizes are fixed up; every other byte is unchanged.
"""
import struct
import sys
import zlib
from pathlib import Path


def fix_sctx(body: bytes) -> bytes:
    out, q = bytearray(), 0
    while q + 6 <= len(body):
        sig = body[q:q + 4]
        ln = struct.unpack_from("<H", body, q + 4)[0]
        val = body[q + 6:q + 6 + ln]
        if sig == b"SCTX" and val.endswith(bytes(1)):
            val = val.rstrip(bytes(1))
        out += sig + struct.pack("<H", len(val)) + val
        q += 6 + ln
    return bytes(out)


def strip_subs(body: bytes) -> bytes:
    out, q, big = bytearray(), 0, None
    while q + 6 <= len(body):
        sig = body[q:q + 4]
        ln = struct.unpack_from("<H", body, q + 4)[0]
        if sig == b"XXXX":
            big = struct.unpack_from("<I", body, q + 6)[0]
            xxxx = body[q:q + 6 + ln]
            q += 6 + ln
            continue
        size = big if big is not None else ln
        chunk = body[q:q + 6 + size]
        if sig != b"OFST":
            if big is not None:
                out += xxxx
            out += chunk
        big = None
        q += 6 + size
    return bytes(out)


def rewrite(d: bytes) -> tuple[bytes, int]:
    removed = 0

    def walk(o: int, e: int) -> bytes:
        nonlocal removed
        out = bytearray()
        while o < e:
            if d[o:o + 4] == b"GRUP":
                size = struct.unpack_from("<I", d, o + 4)[0]
                inner = walk(o + 24, o + size)
                hdr = bytearray(d[o:o + 24])
                struct.pack_into("<I", hdr, 4, 24 + len(inner))
                out += hdr + inner
                o += size
                continue
            size, flags = struct.unpack_from("<II", d, o + 4)
            hdr, body = bytearray(d[o:o + 24]), d[o + 24:o + 24 + size]
            sig = d[o:o + 4]
            if sig in (b"WRLD", b"SCPT"):
                compressed = bool(flags & 0x40000)
                raw = zlib.decompress(body[4:]) if compressed else body
                new = strip_subs(raw) if sig == b"WRLD" else fix_sctx(raw)
                if new != raw:
                    removed += len(raw) - len(new)
                    body = struct.pack("<I", len(new)) + zlib.compress(new) if compressed else new
                    struct.pack_into("<I", hdr, 4, len(body))
            out += hdr + body
            o += 24 + size
        return bytes(out)

    first = 24 + struct.unpack_from("<I", d, 4)[0]
    return d[:first] + walk(first, len(d)), removed


def main():
    path = Path(sys.argv[1])
    data, removed = rewrite(path.read_bytes())
    if removed:
        path.write_bytes(data)
    print(f"postsave: removed {removed} bytes (WRLD offsets, SCTX terminators) from {path.name}")


if __name__ == "__main__":
    main()

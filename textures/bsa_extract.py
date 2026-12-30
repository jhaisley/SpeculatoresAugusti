# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Extract specific files from FNV BSA (version 104) archives.

Usage: uv run -I textures/bsa_extract.py OUT_DIR PATTERN [PATTERN ...]
PATTERN is a case-insensitive substring of the archive path (backslash form).
Searches every *.bsa in the game's Data folder.
"""
import struct
import sys
import zlib
from pathlib import Path

DATA = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data")
FLAG_DIR_NAMES = 0x1
FLAG_FILE_NAMES = 0x2
FLAG_COMPRESSED = 0x4
FLAG_EMBED_NAMES = 0x100


def read_bsa(path: Path):
    with path.open("rb") as f:
        magic, version, folder_off, flags, nfolders, nfiles, folder_names_len, file_names_len, ftypes = struct.unpack(
            "<4sIIIIIIIH", f.read(34)
        )
        f.read(2)
        if magic != b"BSA\x00" or version != 104:
            return []
        folders = [struct.unpack("<QII", f.read(16)) for _ in range(nfolders)]
        entries = []
        for _hash, count, _off in folders:
            name = ""
            if flags & FLAG_DIR_NAMES:
                ln = f.read(1)[0]
                name = f.read(ln)[:-1].decode("cp1252")
            for _ in range(count):
                _fh, size, offset = struct.unpack("<QII", f.read(16))
                entries.append([name, size, offset])
        names = f.read(file_names_len).split(b"\x00")
        for e, n in zip(entries, names):
            e.append(n.decode("cp1252"))
        return [(f"{d}\\{n}", size, off, flags) for d, size, off, n in entries]


def extract(path: Path, entry, out: Path):
    full, size, off, flags = entry
    compressed = bool(flags & FLAG_COMPRESSED) ^ bool(size & 0x40000000)
    size &= 0x3FFFFFFF
    with path.open("rb") as f:
        f.seek(off)
        data = f.read(size)
    if flags & FLAG_EMBED_NAMES:
        ln = data[0]
        data = data[1 + ln :]
    if compressed:
        data = zlib.decompress(data[4:])
    dest = out / full.replace("\\", "/")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)
    return dest


def main():
    out = Path(sys.argv[1])
    pats = [p.lower() for p in sys.argv[2:]]
    for bsa in sorted(DATA.glob("*.bsa")):
        for entry in read_bsa(bsa):
            low = entry[0].lower()
            if any(p in low for p in pats):
                print(f"{bsa.name}\t{extract(bsa, entry, out)}")


if __name__ == "__main__":
    main()

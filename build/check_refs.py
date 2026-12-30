# /// script
# requires-python = ">=3.11"
# ///
"""Check that the SCRI, EITM and other links the build sets on SPX records actually landed in the plugin.

Usage: uv run build/check_refs.py [path-to-esp]   (default: the installed plugin)
Prints every SPX record that can carry a script or object effect, then FAILs on any expected link
that is missing. Exit code 1 on failure.
"""
import struct, zlib, sys
path = sys.argv[1] if len(sys.argv) > 1 else r"C:\Modlists\VNV\mods\Speculatores Augusti\SpeculatoresAugusti.esp"
d = open(path, "rb").read()
def walk(b, off, end):
    while off < end:
        t = b[off:off+4]; sz = struct.unpack_from("<I", b, off+4)[0]
        if t == b"GRUP":
            yield from walk(b, off+24, off+sz); off += sz
        else:
            flags, fid = struct.unpack_from("<II", b, off+8)
            data = b[off+24:off+24+sz]
            if flags & 0x40000: data = zlib.decompress(data[4:])
            yield t.decode(), fid, data; off += 24+sz
def subs(data):
    o = 0; out = []
    while o < len(data):
        t = data[o:o+4]; n = struct.unpack_from("<H", data, o+4)[0]
        out.append((t.decode(), data[o+6:o+6+n])); o += 6+n
    return out
hsz = struct.unpack_from("<I", d, 4)[0]
recs = []; names = {}
for t, fid, data in walk(d, 24+hsz, len(d)):
    s = subs(data); sd = dict(s)
    ed = sd.get("EDID", b"").rstrip(b"\0").decode("latin1")
    names[fid] = ed
    recs.append((t, fid, ed, s, sd))
def nm(raw):
    f = struct.unpack("<I", raw[:4])[0]
    return names.get(f, hex(f))
# links SPXBuild.pas sets (record EditorID -> {subrecord: target EditorID})
EXPECTED = {
    "SPXArmorDuster": {"SCRI": "SPXDusterScript", "EITM": "SPXEnchDuster"},
    "SPXArmorCowl": {"EITM": "SPXEnchCowl"},
    "SPXArmorGoggles": {"EITM": "SPXEnchGoggles"},
    "SPXArmorDusterRecon": {"EITM": "SPXEnchDusterRecon", "SCRI": "SPXDusterScript"},
    "SPXArmorGogglesRecon": {"EITM": "SPXEnchGogglesRecon"},
    "SPXArmorCuirass": {"EITM": "SPXEnchCuirass"},
    "SPXSignetRing": {"EITM": "SPXEnchRing"},
    "SPXMain": {"SCRI": "SPXMainScript"},
    "SPXDusterQuest": {"SCRI": "SPXDusterQuestScript"},
    "SPXStart": {"SCRI": "SPXStartScript"},
    "SPXDrops": {"SCRI": "SPXDropsScript"},
    "SPXContractsData": {"SCRI": "SPXContractsDataScript"},
    "SPXContracts": {"SCRI": "SPXContractsScript"},
    "SPXBoSData": {"SCRI": "SPXBoSDataScript"},
    "SPXBoSTurn": {"SCRI": "SPXBoSTurnScript"},
    "SPXVesperQuest": {"SCRI": "SPXVesperScript"},
    "SPXReact": {"SCRI": "SPXReactScript"},
    "SPXPrimmJustice": {"SCRI": "SPXPrimmJusticeScript"},
    "SPXVesperJournalItem": {"SCRI": "SPXVesperJournalScript"},
    # the Silentium takes only subsonic .308
    "SPXWeapSilentium": {"NAM0": "SPXAmmoList308"},
    "SPXAmmoList308": {"LNAM": "SPXAmmo308Subsonic"},
}
fails = 0
by_edid = {ed: sd for t, fid, ed, s, sd in recs if ed}
for ed, want in EXPECTED.items():
    sd = by_edid.get(ed)
    for sub, target in want.items():
        got = nm(sd[sub]) if sd and sub in sd else "-"
        ok = got == target
        fails += not ok
        print(("ok  " if ok else "FAIL"), ed, sub, got, "" if ok else f"(want {target})")
sys.exit(1 if fails else 0)

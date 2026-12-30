# /// script
# requires-python = ">=3.11"
# ///
"""Write voice/manifest.tsv for voice/gen_silence.py from the installed plugin and the dialogue.

For every INFO in build/out/dialogue.tsv: its FormID (build/out/records.tsv), the speaker's voice
type(s), and the file name FNV looks for:
    <quest>_<topic>_<formid>_<response>.ogg   (lowercase)
If quest + topic EditorIDs are longer than 25 characters together, the quest is cut to 10 and the
topic to 15 (checked against every file name in Fallout - Voices1.bsa).
The FormID is written twice, with the 00 prefix and with the plugin's own index, because which
one the engine uses for a plugin's INFO isn't documented; silent files are tiny.
Speakers matched by faction (any Hidden Valley paladin) get every generic adult voice type.
Usage: uv run build/gen_voice.py   (after `bash build/build.sh finish`)
"""
import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ESM = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data\FalloutNV.esm")
PLUGIN = Path(r"C:\Modlists\VNV\mods\Speculatores Augusti\SpeculatoresAugusti.esp")
COPIES = {"SPXHardinImpostor": "EdgarHardin", "SPXHonorGuard": "HVBrotherhoodOfSteelPaladinTemplate",
          "SPXBoSBuilder": "HVBrotherhoodOfSteelPaladinTemplate", "SPXVesper": "NCRRangerVeteranCF",
          "SPXPrimmTrader": "NVMerchantMaleA"}


def esm_voice_types():
    d = ESM.read_bytes()
    npc_vt, vtyp = {}, {}

    def walk(o, e):
        while o < e:
            if d[o:o + 4] == b"GRUP":
                size = struct.unpack_from("<I", d, o + 4)[0]
                walk(o + 24, o + size)
                o += size
                continue
            size, fl, fid = struct.unpack_from("<III", d, o + 4)
            sig = d[o:o + 4]
            if sig in (b"NPC_", b"CREA", b"VTYP"):
                b = d[o + 24:o + 24 + size]
                if fl & 0x40000:
                    try:
                        b = zlib.decompress(b[4:])
                    except zlib.error:
                        b = b""
                q, edid, vt = 0, "", None
                while q + 6 <= len(b):
                    s, ln = b[q:q + 4], struct.unpack_from("<H", b, q + 4)[0]
                    if s == b"EDID":
                        edid = b[q + 6:q + 5 + ln].decode("latin1")
                    if s == b"VTCK":
                        vt = struct.unpack_from("<I", b, q + 6)[0]
                    q += 6 + ln
                if sig == b"VTYP":
                    vtyp[fid] = edid
                elif vt is not None:
                    npc_vt[edid] = vt
            o += 24 + size

    walk(24 + struct.unpack_from("<I", d, 4)[0], len(d))
    return {k: vtyp.get(v, "") for k, v in npc_vt.items()}, sorted(vtyp.values())


def own_index():
    d = PLUGIN.read_bytes()
    hsize = struct.unpack_from("<I", d, 4)[0]
    p, n = 24, 0
    while p < 24 + hsize:
        sig, ln = d[p:p + 4], struct.unpack_from("<H", d, p + 4)[0]
        n += sig == b"MAST"
        p += 6 + ln
    return n


def file_name_parts(quest, topic):
    if len(quest) + len(topic) > 25:
        quest, topic = quest[:10], topic[:15]
    return quest.lower(), topic.lower()


def main():
    npc_vt, all_vt = esm_voice_types()
    generic = [v for v in all_vt if re.match(r"(Male|Female)Adult\d", v)]
    ids = {}
    for line in (ROOT / "build" / "out" / "records.tsv").read_text(encoding="utf-8").splitlines():
        parts = line.split("\t")
        if len(parts) >= 3 and parts[2] == "INFO":
            ids[parts[0]] = parts[1][2:].upper()      # drop the load-order byte
    idx = f"{own_index():02X}"
    rows = []
    for line in (ROOT / "build" / "out" / "dialogue.tsv").read_text(encoding="utf-8-sig").splitlines():
        if not line.strip():
            continue
        f = line.split("\t")
        info_id, quest, topic, text, conds = f[0], f[1], f[2], f[7], f[9]
        m = re.match(r"GetIsID\|(?:NPC_|CREA):(\w+)", conds)
        if m:
            speaker = COPIES.get(m.group(1), m.group(1))
            vtypes = [npc_vt.get(speaker)]
            if not vtypes[0]:
                raise SystemExit(f"no voice type for {speaker} ({info_id})")
        else:
            vtypes = generic
        low = ids.get(info_id)
        if not low:
            raise SystemExit(f"INFO {info_id} not in records.tsv")
        q, t = file_name_parts(quest, topic)
        # one file per response (gen_dialogue.py splits long lines; responses are separated by \x1f)
        for n, part in enumerate(text.split("\x1f"), 1):
            for vt in vtypes:
                for prefix in ("00", idx):
                    rows.append("\t".join((q, t, prefix + low, str(n), vt.lower(), part)))
    out = ROOT / "voice" / "manifest.tsv"
    out.write_text("# quest\ttopic\tformid\tresponse\tvoicetype\ttext\n" + "\n".join(rows) + "\n", encoding="utf-8")
    print(f"{len(rows)} voice rows ({len(ids)} INFOs, own index {idx}) -> {out}")


if __name__ == "__main__":
    main()

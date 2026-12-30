# /// script
# requires-python = ">=3.11"
# ///
"""Prepare a cell render: gather every mesh and texture the area needs, as the game would load them,
and turn its terrain into data Blender can use. Reads the xEdit dump (build/recon/SPXCellDump.pas:
build/out/cell/refs.tsv and land.tsv) and writes build/out/cell/scene.json plus a staged Data tree
in build/out/cell/data/ (meshes/ and textures/), read by build/render_cell.py inside Blender.

Lookup order for a file, like MO2: loose files in the Speculatore profile's enabled mods (highest
priority first), loose files in the game's Data folder, then archives (mod archives by priority,
then the game's own). Missing textures get a mid-gray placeholder so the Niftools importer, which
fails on a missing texture, can still load the mesh.

Terrain: each LAND gives a 33x33 height grid (VHGT), vertex colours (VCLR), and per quadrant a base
texture (BTXT) plus stacked layers (ATXT) with 17x17 opacity maps (VTXT). Layers are blended in
order into one weight per landscape texture per vertex, which render_cell.py mixes in a shader.

Usage: uv run build/cellkit.py
"""
import json
import re
import shutil
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "out" / "cell"
STAGE = OUT / "data"
GAMEDATA = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data")
MODS = Path(r"C:\Modlists\VNV\mods")
MODLIST = Path(r"C:\Modlists\VNV\profiles\Speculatore\modlist.txt")
OURS = MODS / "Speculatores Augusti"
SPT_STANDIN = r"clutter\CreosoteBush\CreosoteBushLg.NIF"   # for SpeedTree (.spt) shrubs

sys.path.insert(0, str(ROOT / "textures"))
from bsa_extract import read_bsa, FLAG_COMPRESSED, FLAG_EMBED_NAMES  # noqa: E402


def norm(p):
    return p.replace("/", "\\").lstrip("\\").lower()


class Resolver:
    def __init__(self):
        mods = [l[1:].strip() for l in MODLIST.read_text(encoding="utf-8").splitlines() if l.startswith("+")]
        self.loose_roots = [MODS / m for m in mods] + [GAMEDATA]
        # archives: mods by priority, then the game's (later game archives win, so reverse them)
        bsas = [b for m in mods for b in sorted((MODS / m).glob("*.bsa"))]
        bsas += sorted(GAMEDATA.glob("*.bsa"), reverse=True)
        self.index = {}
        for b in bsas:
            for entry in read_bsa(b):
                self.index.setdefault(norm(entry[0]), (b, entry))

    def get(self, rel, dest_root):
        """Copy the winning file for a Data-relative path into dest_root; returns where, or None."""
        rel = norm(rel)
        dest = dest_root / rel.replace("\\", "/")
        if dest.exists():
            return dest
        for r in self.loose_roots:
            f = r / rel
            if f.is_file():
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(f, dest)
                return dest
        hit = self.index.get(rel)
        if not hit:
            return None
        bsa, (full, size, off, flags) = hit
        compressed = bool(flags & FLAG_COMPRESSED) ^ bool(size & 0x40000000)
        size &= 0x3FFFFFFF
        with bsa.open("rb") as f:
            f.seek(off)
            data = f.read(size)
        if flags & FLAG_EMBED_NAMES:
            data = data[1 + data[0]:]
        if compressed:
            data = zlib.decompress(data[4:])
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        return dest


def placeholder_dds(path):
    head = struct.pack("<4sIIIIIII44sIIIIIIIIIIIII", b"DDS ", 124, 0x100F, 4, 4, 16, 0, 0, bytes(44),
                       32, 0x41, 0, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000, 0x1000, 0, 0, 0, 0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(head + bytes((128, 128, 128, 255)) * 16)


# ---------------------------------------------------------------- plugin records (LAND, LTEX, TXST)
def subrecords(b):
    q, out = 0, []
    while q + 6 <= len(b):
        s, n = b[q:q + 4].decode("latin1"), struct.unpack_from("<H", b, q + 4)[0]
        out.append((s, b[q + 6:q + 6 + n]))
        q += 6 + n
    return out


def records(path, sigs, fids=None):
    """{formid: subrecords} for the given signatures (optionally only these FormIDs)."""
    d = path.read_bytes()
    found = {}

    def walk(o, e):
        while o < e:
            sig = d[o:o + 4]
            if sig == b"GRUP":
                size = struct.unpack_from("<I", d, o + 4)[0]
                walk(o + 24, o + size)
                o += size
                continue
            size, fl, fid = struct.unpack_from("<III", d, o + 4)
            if sig in sigs and (fids is None or fid in fids):
                b = d[o + 24:o + 24 + size]
                if fl & 0x40000:
                    b = zlib.decompress(b[4:])
                found[fid] = subrecords(b)
            o += 24 + size

    walk(24 + struct.unpack_from("<I", d, 4)[0], len(d))
    return found


def parse_land(subs):
    heights = colors = None
    quads = {q: {"base": None, "layers": []} for q in range(4)}
    cur = None
    for s, v in subs:
        if s == "VHGT":
            off = struct.unpack_from("<f", v, 0)[0]
            g = struct.unpack_from("<1089b", v, 4)
            heights, row = [], off
            for y in range(33):
                row += g[y * 33]
                h, line = row, [row * 8]
                for x in range(1, 33):
                    h += g[y * 33 + x]
                    line.append(h * 8)
                heights.append(line)
        elif s == "VCLR":
            colors = [[list(v[(y * 33 + x) * 3:(y * 33 + x) * 3 + 3]) for x in range(33)] for y in range(33)]
        elif s == "BTXT":
            fid, quad = struct.unpack_from("<IB", v, 0)
            quads[quad]["base"] = fid
        elif s == "ATXT":
            fid, quad, _, layer = struct.unpack_from("<IBBH", v, 0)
            cur = {"ltex": fid, "layer": layer, "alpha": [[0.0] * 17 for _ in range(17)]}
            quads[quad]["layers"].append(cur)
        elif s == "VTXT" and cur is not None:
            for i in range(len(v) // 8):
                pos, _, op = struct.unpack_from("<HHf", v, i * 8)
                cur["alpha"][pos // 17][pos % 17] = op
    for q in quads.values():
        q["layers"].sort(key=lambda l: l["layer"])
    return heights, colors, quads


def land_weights(quads, default):
    """Per vertex (33x33) weights for each landscape texture: base, then each layer lerped on top.
    Quadrants: 0 south-west, 1 south-east, 2 north-west, 3 north-east; each covers 17x17 vertices
    and they share the middle row and column."""
    w = [[{} for _ in range(33)] for _ in range(33)]
    for q, info in quads.items():
        ox, oy = (16 if q in (1, 3) else 0), (16 if q in (2, 3) else 0)
        base = info["base"] or default
        for y in range(17):
            for x in range(17):
                cell = {base: 1.0}
                for l in info["layers"]:
                    a = l["alpha"][y][x]
                    if a <= 0:
                        continue
                    cell = {k: v * (1 - a) for k, v in cell.items()}
                    cell[l["ltex"]] = cell.get(l["ltex"], 0.0) + a
                tgt = w[oy + y][ox + x]
                if tgt:   # shared edge: average the two quadrants' answers
                    keys = set(tgt) | set(cell)
                    tgt.update({k: (tgt.get(k, 0.0) + cell.get(k, 0.0)) / 2 for k in keys})
                else:
                    tgt.update(cell)
    return w


def main():
    refs = [l.split("\t") for l in (OUT / "refs.tsv").read_text(encoding="utf-8").splitlines()[1:] if l.strip()]
    lands = [l.split("\t") for l in (OUT / "land.tsv").read_text(encoding="utf-8").splitlines()[1:] if l.strip()]
    if STAGE.exists():
        shutil.rmtree(STAGE)
    res = Resolver()
    print(f"archives indexed: {len(res.index)} files")

    # ---- objects: meshes, and the textures each mesh names (plus alternate textures)
    objects, models, missing = [], {}, []
    for fid, edid, bsig, bedid, model, x, y, z, rx, ry, rz, scale, alt, plugin in refs:
        if model.lower().endswith(".spt"):
            # SpeedTree shrubs aren't NIFs: a creosote bush stands in, a little larger
            model, scale = SPT_STANDIN, str(float(scale) * 1.3)
        elif not model.lower().endswith(".nif"):
            missing.append(f"{bedid}: {model} (not a NIF)")
            continue
        if Path(norm(model).replace("\\", "/")).name.startswith("marker"):
            continue   # editor markers (XMarkerHeading and the like) are never drawn in game
        if norm(model).startswith("effects\\"):
            continue   # particle effects (dust, glows) import as empty emitter boxes
        rel = "meshes\\" + norm(model)
        if rel not in models:
            got = res.get(rel, STAGE)
            models[rel] = got
            if got is None:
                missing.append(f"{bedid}: {rel}")
            else:
                for t in {m.decode("latin1") for m in re.findall(rb"[\w\\/. -]+?\.dds", got.read_bytes(), re.I)}:
                    t = norm(t)
                    t = t if t.startswith("textures\\") else "textures\\" + t
                    if not res.get(t, STAGE):
                        placeholder_dds(STAGE / t.replace("\\", "/"))
        if models[rel] is None:
            continue
        alts = []
        for a in filter(None, alt.split(";")):
            shape, idx, tex = a.split("|")
            t = "textures\\" + norm(tex)
            if res.get(t, STAGE):
                alts.append({"shape": shape, "index": int(idx), "diffuse": t})
        objects.append({"formid": fid, "edid": edid, "base": bedid, "mesh": rel,
                        "pos": [float(x), float(y), float(z)], "rot_deg": [float(rx), float(ry), float(rz)],
                        "scale": float(scale), "alt": alts, "plugin": plugin})

    # ---- terrain
    esm = GAMEDATA / "FalloutNV.esm"
    land_fids = {int(l[0], 16) for l in lands}
    land_recs = records(esm, {b"LAND"}, land_fids)
    ltex = records(esm, {b"LTEX"})
    txst = records(esm, {b"TXST"})

    def ltex_diffuse(fid):
        subs = ltex.get(fid)
        if not subs:
            return None
        t = next((v for s, v in subs if s == "TNAM"), None)
        if not t:
            return None
        tx = txst.get(struct.unpack("<I", t)[0], [])
        p = next((v[:-1].decode("latin1") for s, v in tx if s == "TX00"), None)
        return "textures\\" + norm(p) if p else None

    default_ltex = next(iter(ltex))
    terrain, used = [], set()
    for fid, gx, gy, plugin in lands:
        if plugin != "FalloutNV.esm":
            print(f"WARNING: LAND {fid} wins in {plugin}; reading FalloutNV.esm's version")
        subs = land_recs.get(int(fid, 16))
        if not subs:
            continue
        heights, colors, quads = parse_land(subs)
        weights = land_weights(quads, default_ltex)
        for row in weights:
            for c in row:
                used.update(c)
        terrain.append({"grid": [int(gx), int(gy)], "heights": heights, "colors": colors,
                        "weights": [[{f"{k:08X}": round(v, 4) for k, v in c.items() if v > 0.001} for c in row] for row in weights]})
    textures = {}
    for fid in used:
        p = ltex_diffuse(fid)
        if p and res.get(p, STAGE):
            n = p[:-4] + "_n.dds"
            textures[f"{fid:08X}"] = {"diffuse": p, "normal": n if res.get(n, STAGE) else None}
        else:
            missing.append(f"LTEX {fid:08X}: {p}")

    # landscape texture names, so the map can tell asphalt and dirt paths from plain ground
    for fid, info in textures.items():
        info["edid"] = next((v[:-1].decode("latin1") for s, v in ltex.get(int(fid, 16), []) if s == "EDID"), "")
    markers = []
    if (OUT / "markers.tsv").exists():
        for l in (OUT / "markers.tsv").read_text(encoding="utf-8").splitlines()[1:]:
            n, mx, my = l.split("	")
            markers.append({"name": n, "pos": [float(mx), float(my)]})
    scene = {"objects": objects, "terrain": terrain, "land_textures": textures, "markers": markers, "stage": str(STAGE)}
    (OUT / "scene.json").write_text(json.dumps(scene), encoding="utf-8")
    print(f"{len(objects)} objects ({len(models)} meshes), {len(terrain)} terrain cells, {len(textures)} land textures")
    for m in missing:
        print("  skipped/missing:", m)


if __name__ == "__main__":
    main()

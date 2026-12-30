"""Render an exterior area of Fallout NV in Blender 5.3 (with the Blender Niftools add-on enabled):
the terrain with its blended landscape textures and vertex colours, and every placed object.

Pipeline (build/render_cell.sh runs all three):
  1. xEdit, build/recon/SPXCellDump.pas: the objects and LAND records around a point, as the load
     order resolves them -> build/out/cell/refs.tsv, land.tsv
  2. uv run build/cellkit.py: stages every mesh and texture and decodes the terrain -> scene.json
  3. blender.exe -b -P build/render_cell.py -- [options]   (this file)

Options:
  --target X,Y,Z    the point the cameras look at (default: the dump's centre, on the ground)
  --views LIST      comma-separated: three_quarter, overview, ground, top (default the first three);
                    top is a straight-down orthographic map, north up, --span N units across
                    (default: the extent of the objects)
  --dist N          camera distance in game units for three_quarter (default 1400)
  --heading DEG     compass bearing the three-quarter camera looks FROM (0 north, 90 east; default 135)
  --samples N, --size WxH, --out DIR (default textures/_preview/render/cell)
  --draft           a quick look, not for keeping: half size, 8 samples, denoised
  --plain           a topographic map instead of a picture: no textures, ground tinted by height
                    with contour lines, objects in plain clay, lit from the north-west (use with top)
  --contour N       contour interval in game units for --plain (default 256; every 4th is heavier)
  --shadows         with --plain, let the sun cast shadows (off by default; slopes are still shaded)
  --title TEXT      the map's name in its key (the top view gets a key beside it: build/map_plate.py)

Game rotations are clockwise and applied X, then Y, then Z, so each object gets Blender Euler
(-rx, -ry, -rz) in XYZ order. A grid cell is 4096 units with a 33x33 height grid (128 apart).
"""
import json
import math
import shutil
import subprocess
import sys
from pathlib import Path

import bpy
from mathutils import Vector

REPO = Path(__file__).resolve().parent.parent
SCENE = REPO / "build" / "out" / "cell" / "scene.json"
TILES_PER_CELL = 6.0   # landscape textures repeat this many times across a cell


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    draft = "--draft" in argv
    plain = "--plain" in argv
    shadows = "--shadows" in argv
    argv = [x for x in argv if x not in ("--draft", "--plain", "--shadows")]
    a = {"target": None, "views": "three_quarter,overview,ground", "dist": 1400.0, "heading": 135.0,
         "samples": 64, "size": "1600x1000", "out": str(REPO / "textures" / "_preview" / "render" / "cell"),
         "draft": draft, "plain": plain, "shadows": shadows, "span": None, "contour": 256.0, "title": None}
    for k, v in zip(argv[::2], argv[1::2]):
        k = k.lstrip("-")
        if k == "target":
            a[k] = Vector([float(t) for t in v.split(",")])
        elif k in ("dist", "heading", "span", "contour"):
            a[k] = float(v)
        elif k == "samples":
            a[k] = int(v)
        elif k == "out":
            a[k] = str(Path(v).resolve())
        else:
            a[k] = v
    return a


def principled(name, diffuse_img, normal_img, alpha_test=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.85
    if diffuse_img:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = diffuse_img
        nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
        if alpha_test:
            # alpha-tested foliage: hard cut at half, as the game does
            gt = nt.nodes.new("ShaderNodeMath")
            gt.operation = "GREATER_THAN"
            gt.inputs[1].default_value = 0.5
            nt.links.new(t.outputs["Alpha"], gt.inputs[0])
            nt.links.new(gt.outputs[0], b.inputs["Alpha"])
    if normal_img:
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = normal_img
        n.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.inputs["Strength"].default_value = 0.6
        nt.links.new(n.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    return m


def load_image(stage, rel):
    if not rel:
        return None
    p = Path(stage) / rel.replace("\\", "/")
    return bpy.data.images.load(str(p), check_existing=True) if p.exists() else None


# ---------------------------------------------------------------- terrain
def build_terrain(scene):
    stage = scene["stage"]
    mats = {}
    texids = sorted(scene["land_textures"])
    mat = bpy.data.materials.new("landscape")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.95
    uv = nt.nodes.new("ShaderNodeAttribute")
    uv.attribute_name = "tile_uv"
    acc = None
    for tid in texids:
        info = scene["land_textures"][tid]
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = load_image(stage, info["diffuse"])
        nt.links.new(uv.outputs["Vector"], t.inputs["Vector"])
        w = nt.nodes.new("ShaderNodeAttribute")
        w.attribute_name = "w_" + tid
        mul = nt.nodes.new("ShaderNodeMix")
        mul.data_type = "RGBA"
        mul.blend_type = "MULTIPLY"
        mul.inputs["Factor"].default_value = 1.0
        nt.links.new(t.outputs["Color"], mul.inputs[6])
        nt.links.new(w.outputs["Fac"], mul.inputs[7])
        if acc is None:
            acc = mul.outputs[2]
        else:
            add = nt.nodes.new("ShaderNodeMix")
            add.data_type = "RGBA"
            add.blend_type = "ADD"
            add.inputs["Factor"].default_value = 1.0
            nt.links.new(acc, add.inputs[6])
            nt.links.new(mul.outputs[2], add.inputs[7])
            acc = add.outputs[2]
    vc = nt.nodes.new("ShaderNodeAttribute")
    vc.attribute_name = "vcol"
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.inputs["Factor"].default_value = 1.0
    nt.links.new(acc, tint.inputs[6])
    nt.links.new(vc.outputs["Color"], tint.inputs[7])
    nt.links.new(tint.outputs[2], bsdf.inputs["Base Color"])

    for cell in scene["terrain"]:
        gx, gy = cell["grid"]
        verts, faces = [], []
        for j in range(33):
            for i in range(33):
                verts.append((gx * 4096 + i * 128, gy * 4096 + j * 128, cell["heights"][j][i]))
        for j in range(32):
            for i in range(32):
                a = j * 33 + i
                faces.append((a, a + 1, a + 34, a + 33))
        me = bpy.data.meshes.new(f"land_{gx}_{gy}")
        me.from_pydata(verts, [], faces)
        me.shade_smooth() if hasattr(me, "shade_smooth") else None
        col = me.color_attributes.new("vcol", "FLOAT_COLOR", "POINT")
        tuv = me.attributes.new("tile_uv", "FLOAT_VECTOR", "POINT")
        ws = {tid: me.attributes.new("w_" + tid, "FLOAT", "POINT") for tid in texids}
        for j in range(33):
            for i in range(33):
                k = j * 33 + i
                c = cell["colors"][j][i] if cell["colors"] else [255, 255, 255]
                col.data[k].color = (c[0] / 255, c[1] / 255, c[2] / 255, 1)
                tuv.data[k].vector = (i / 32 * TILES_PER_CELL, j / 32 * TILES_PER_CELL, 0)
                for tid, v in cell["weights"][j][i].items():
                    if tid in ws:
                        ws[tid].data[k].value = v
        ob = bpy.data.objects.new(me.name, me)
        bpy.context.scene.collection.objects.link(ob)
        me.materials.append(mat)
        for p in me.polygons:
            p.use_smooth = True
    print(f"terrain: {len(scene['terrain'])} cells, {len(texids)} textures")


# ---------------------------------------------------------------- objects
def prototype(stage, mesh, alts, protos, lib):
    key = (mesh, tuple(sorted((a["shape"], a["diffuse"]) for a in alts)))
    if key in protos:
        return protos[key]
    coll = bpy.data.collections.new(Path(mesh).stem)
    coll["mesh"] = mesh   # for --plain: what kind of object this is
    lib.children.link(coll)
    before = set(bpy.data.objects)
    lc = bpy.context.view_layer.layer_collection.children[lib.name].children[coll.name]
    bpy.context.view_layer.active_layer_collection = lc
    try:
        bpy.ops.import_scene.nif(filepath=str(Path(stage) / mesh.replace("\\", "/")), scale_correction=1.0,
                                 use_custom_normals=True, animation=False)
    except Exception as e:
        print("  import failed:", mesh, e)
        protos[key] = None
        return None
    alt = {a["shape"].lower(): a["diffuse"] for a in alts}
    # foliage and fences are alpha-tested: the mesh carries an NiAlphaProperty (the importer doesn't wire it)
    alpha_mesh = b"NiAlphaProperty" in (Path(stage) / mesh.replace("\\", "/")).read_bytes()
    for o in set(bpy.data.objects) - before:
        if o.name not in coll.objects:
            for c in o.users_collection:
                c.objects.unlink(o)
            coll.objects.link(o)
        if o.type != "MESH":
            continue
        if o.name.lower().startswith("collision") or not o.data.uv_layers:
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        for slot in o.material_slots:
            m = slot.material
            if not m or not m.use_nodes:
                continue
            imgs = {n.label: n.image for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image}
            bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            alpha = alpha_mesh or bool(bsdf and bsdf.inputs["Alpha"].is_linked)
            dif = imgs.get("Diffuse Map")
            base = o.name.split(".")[0].lower()
            if base in alt:
                dif = load_image(stage, alt[base]) or dif
            slot.material = principled(m.name + "_r", dif, imgs.get("Normal Map"), alpha)
    protos[key] = coll
    return coll


def place_objects(scene):
    lib = bpy.data.collections.new("prototypes")
    bpy.context.scene.collection.children.link(lib)
    protos = {}
    for ob in scene["objects"]:
        coll = prototype(scene["stage"], ob["mesh"], ob["alt"], protos, lib)
        if coll is None:
            continue
        inst = bpy.data.objects.new(ob["edid"] or ob["base"], None)
        inst.instance_type = "COLLECTION"
        inst.instance_collection = coll
        inst.location = ob["pos"]
        inst.rotation_mode = "XYZ"
        inst.rotation_euler = [-math.radians(r) for r in ob["rot_deg"]]
        inst.scale = (ob["scale"],) * 3
        bpy.context.scene.collection.objects.link(inst)
    bpy.context.view_layer.layer_collection.children[lib.name].exclude = True
    print(f"objects: {len(scene['objects'])} placed from {len(protos)} meshes")


# ---------------------------------------------------------------- light, camera
def ground_z(scene, x, y):
    for cell in scene["terrain"]:
        gx, gy = cell["grid"]
        i, j = (x - gx * 4096) / 128, (y - gy * 4096) / 128
        if 0 <= i <= 32 and 0 <= j <= 32:
            return cell["heights"][min(32, round(j))][min(32, round(i))]
    return 0.0


def setup_world():
    w = bpy.data.worlds.new("mojave")
    bpy.context.scene.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.55, 0.68, 0.85, 1)
    bg.inputs["Strength"].default_value = 0.7
    bpy.ops.object.light_add(type="SUN")
    sun = bpy.context.object
    sun.data.energy = 4.5
    sun.data.angle = math.radians(1.5)
    sun.data.color = (1.0, 0.95, 0.85)
    sun.rotation_euler = (math.radians(50), 0, math.radians(200))   # afternoon sun from the south-west


# --plain: a map, not a picture. Blender supplies two passes and build/map_plate.py does the rest
# (palette colours, outlines, contours, trails, labels, legend): a relief-shading pass (everything
# white, lit from the north-west) and a category pass (each kind of object a flat code colour).
PLAIN_IDS = {"terrain": (0, 0, 0), "building": (1, 0, 0), "road": (0, 0, 1), "rock": (0, 1, 0),
             "plant": (1, 1, 0), "fence": (1, 0, 1), "clutter": (0, 1, 1)}


def plain_category(mesh):
    """What a mesh is on the map, by its folder and name."""
    m = mesh.lower()
    if any(k in m for k in ("plants\\", "trees\\", "creosote", "shrub", "bush", "grass", "joshua", "yucca",
                            "cactus", "agave", "tumbleweed")):
        return "plant"
    if "road" in m:
        return "road"
    if any(k in m for k in ("rock", "cliff", "boulder")):
        return "rock"
    if any(k in m for k in ("fence", "wall", "utilitypole", "gate")):
        return "fence"
    if (m.startswith("meshes\\scol\\") or m.startswith("meshes\\architecture\\")) and "streetdressing" not in m:
        return "building"
    return "clutter"


def flat_material(name, rgb, emit, cut_from=None):
    """White diffuse (shading pass) or flat emission (category pass); cut_from keeps a plant's alpha."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(n)
    outn = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    if emit:
        sh = nt.nodes.new("ShaderNodeEmission")
        sh.inputs["Color"].default_value = (*rgb, 1)
        sh.inputs["Strength"].default_value = 1.0
    else:
        sh = nt.nodes.new("ShaderNodeBsdfDiffuse")
        sh.inputs["Color"].default_value = (*rgb, 1)
    if cut_from is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = cut_from
        gt = nt.nodes.new("ShaderNodeMath")
        gt.operation = "GREATER_THAN"
        gt.inputs[1].default_value = 0.5
        nt.links.new(tex.outputs["Alpha"], gt.inputs[0])
        tr = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(gt.outputs[0], mix.inputs[0])
        nt.links.new(tr.outputs[0], mix.inputs[1])
        nt.links.new(sh.outputs[0], mix.inputs[2])
        sh = mix
    nt.links.new(sh.outputs[0], outn.inputs["Surface"])
    return m


def plain_slots():
    """(object, slot index, category, alpha image or None) for the terrain and every object mesh."""
    out = []
    for o in bpy.data.objects:
        if o.name.startswith("land_"):
            out.append((o, 0, "terrain", None))
    for coll in bpy.data.collections:
        if "mesh" not in coll:
            continue
        cat = plain_category(coll["mesh"])
        for o in coll.objects:
            if o.type != "MESH":
                continue
            for i, slot in enumerate(o.material_slots):
                cut = None
                src = slot.material
                if cat == "plant" and src and src.use_nodes:
                    b = next((n for n in src.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
                    if b and b.inputs["Alpha"].is_linked:
                        cut = next((n.image for n in src.node_tree.nodes if n.type == "TEX_IMAGE" and n.image), None)
                out.append((o, i, cat, cut))
    return out


def plain_pass(slots, which):
    """Assign the shading ("shade") or category ("ids") materials."""
    made = {}
    for o, i, cat, cut in slots:
        key = (cat, cut.name if cut else None)
        if key not in made:
            if which == "shade":
                made[key] = flat_material(f"shade_{cat}", (0.8, 0.8, 0.8), False, cut)
            else:
                made[key] = flat_material(f"id_{cat}", PLAIN_IDS[cat], True, cut)
        if o.material_slots:
            o.material_slots[i].material = made[key]
        else:
            o.data.materials.append(made[key])


def make_plain(scene, a):
    heights = [h for c in scene["terrain"] for row in c["heights"] for h in row]
    a["ground"] = (min(heights), max(heights))
    A_SLOTS[0] = plain_slots()
    plain_pass(A_SLOTS[0], "shade")
    # cartographic lighting: sun from the north-west, soft, white sky fill
    for o in bpy.data.objects:
        if o.type == "LIGHT" and o.data.type == "SUN":
            o.rotation_euler = (math.radians(45), 0, math.radians(-135))
            o.data.angle = math.radians(8)
            o.data.color = (1, 1, 1)
            o.data.energy = 2.4
            # the sun still shades every surface by its direction (relief, roof facets) but casts no
            # shadows, which would hide things; --shadows brings them back
            o.data.use_shadow = a["shadows"]
    bg = bpy.context.scene.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (1, 1, 1, 1)
    bg.inputs["Strength"].default_value = 0.35
    bpy.context.scene.view_settings.view_transform = "Standard"   # linear response: shading is measurable


def render_ids(png):
    """The category pass: flat code colours, one sample, no pixel filter (no blended edge colours)."""
    sc = bpy.context.scene
    keep = (sc.cycles.samples, sc.cycles.filter_width, sc.cycles.use_denoising)
    sc.cycles.samples, sc.cycles.filter_width, sc.cycles.use_denoising = 1, 0.01, False
    bg = sc.world.node_tree.nodes["Background"]
    strength = bg.inputs["Strength"].default_value
    bg.inputs["Strength"].default_value = 0.0
    plain_pass(A_SLOTS[0], "ids")
    sc.render.filepath = str(png)
    bpy.ops.render.render(write_still=True)
    sc.cycles.samples, sc.cycles.filter_width, sc.cycles.use_denoising = keep
    bg.inputs["Strength"].default_value = strength


A_SLOTS = [None]


def render(scene, a):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = a["samples"]
    sc.render.resolution_x, sc.render.resolution_y = (int(v) for v in a["size"].split("x"))
    if a["draft"]:   # a quick look, not for keeping: half size, few samples, denoised, short light paths
        sc.cycles.samples = 8
        sc.cycles.use_denoising = True
        sc.cycles.max_bounces = 3
        sc.render.resolution_percentage = 50
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "CUDA"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        sc.cycles.device = "GPU"
    except Exception as e:
        print("rendering on the CPU:", e)
    t = a["target"]
    if t is None:
        xs = [o["pos"][0] for o in scene["objects"]]
        ys = [o["pos"][1] for o in scene["objects"]]
        cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
        t = Vector((cx, cy, ground_z(scene, cx, cy)))
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 35
    cam_data.clip_start, cam_data.clip_end = 5, 60000
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    h = math.radians(a["heading"])
    d = a["dist"]
    views = {
        "three_quarter": (t + Vector((math.sin(h) * d, math.cos(h) * d, d * 0.55)), t),
        "overview": (t + Vector((math.sin(h) * d * 0.6, math.cos(h) * d * 0.6, d * 2.6)), t),
        "ground": (t + Vector((math.sin(h) * d * 0.45, math.cos(h) * d * 0.45, 0)), t + Vector((0, 0, 60))),
    }
    out = Path(a["out"])
    out.mkdir(parents=True, exist_ok=True)
    for name in a["views"].split(","):
        if name == "top":
            # straight down, orthographic, north up: a map of the area, --span units across
            span = a["span"] or max(max(o["pos"][0] for o in scene["objects"]) - min(o["pos"][0] for o in scene["objects"]),
                                    max(o["pos"][1] for o in scene["objects"]) - min(o["pos"][1] for o in scene["objects"]))
            cam_data.type = "ORTHO"
            cam_data.ortho_scale = span
            cam.location = (t.x, t.y, t.z + 20000)
            cam.rotation_euler = (0, 0, 0)
        else:
            cam_data.type = "PERSP"
            pos, look = views[name]
            if name == "ground":   # eye height above the terrain under the camera
                pos.z = ground_z(scene, pos.x, pos.y) + 120
            cam.location = pos
            cam.rotation_euler = (look - pos).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = str(out / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print("wrote", sc.render.filepath)
        if name == "top":
            if a["plain"]:
                render_ids(out / "top_ids.png")
            add_key(out / "top.png", scene, a, t, span)


def add_key(png, scene, a, t, span):
    """Describe the map for build/map_plate.py, which finishes it: in --plain the cartographic layers
    (palette, outlines, contours, trails, labels, legend), and for any top view the key panel (area,
    worldspace, grid cells, corners, size, north arrow, scale bar)."""
    info = {"title": a["title"] or f"Mojave around {t.x:.0f}, {t.y:.0f}", "center": [t.x, t.y], "span": span,
            "width_px": bpy.context.scene.render.resolution_x * bpy.context.scene.render.resolution_percentage // 100,
            "worldspace": "WastelandNV (the Mojave Wasteland)",
            "cells": [[min(c["grid"][0] for c in scene["terrain"]), max(c["grid"][0] for c in scene["terrain"])],
                      [min(c["grid"][1] for c in scene["terrain"]), max(c["grid"][1] for c in scene["terrain"])]],
            "plain": a["plain"], "contour": a["contour"], "ground": a.get("ground"),
            "scene": str(png.with_name(png.stem + "_scene.json")), "ids": {k: [round(c * 255) for c in v] for k, v in PLAIN_IDS.items()}}
    # the scene goes with the map, so the plate can be rebuilt later (build/out/cell is overwritten)
    shutil.copyfile(SCENE, png.with_name(png.stem + "_scene.json"))
    side = png.with_suffix(".json")
    side.write_text(json.dumps(info, indent=1), encoding="utf-8")
    uv = shutil.which("uv")
    if not uv:
        print("uv not on PATH: run uv run build/map_plate.py", png)
        return
    r = subprocess.run([uv, "run", str(REPO / "build" / "map_plate.py"), str(png)], capture_output=True, text=True)
    print(r.stdout.strip() or r.stderr.strip())


def main():
    a = parse_args()
    if not hasattr(bpy.ops.import_scene, "nif"):
        sys.exit("the Blender Niftools add-on is not enabled")
    scene = json.loads(SCENE.read_text(encoding="utf-8"))
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    build_terrain(scene)
    place_objects(scene)
    setup_world()
    if a["plain"]:
        make_plain(scene, a)
    render(scene, a)


main()

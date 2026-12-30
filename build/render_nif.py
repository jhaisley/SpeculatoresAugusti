"""Render any Fallout NV mesh (.nif) in Blender, to look at a model or a retexture without the game.

Runs inside Blender 5.3 with the Blender Niftools add-on (v1.1.0) enabled:

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P build/render_nif.py -- MESH.nif [options]

Options:
  --map OLD=NEW    swap a texture, like an alternate texture (TXST) does in game. Game-relative paths
                   under textures\\, matched case-insensitively on the diffuse; its _n normal map is
                   swapped too if NEW has one. Repeatable.
  --root DIR       a folder holding a textures\\ tree to look textures up in, searched in order before
                   the defaults: textures/out (ours), textures/_src (extracted vanilla, see
                   textures/bsa_extract.py), the game's Data folder. Repeatable.
  --front AXIS     which side of the model is its front: -x, +x, -y (default) or +y.
  --views LIST     comma-separated: three_quarter, front, close, top (default three_quarter,close,top).
  --out DIR        where the PNGs go (default textures/_preview/render/<mesh name>).
  --samples N      Cycles samples (default 96).
  --size WxH       image size (default 1280x800).
  --metal F        metallic 0..1 for every material (default 0.3).
  --draft          a quick look, not for keeping: half size, 8 samples, denoised.

Collision shapes and shapes without UVs are not rendered. Cameras frame the model's bounding box,
so any size of mesh works. Example (the dead-drop locker, whose front is -x):

  blender.exe -b -P build/render_nif.py -- textures/_src/meshes/clutter/footlocker/footlocker01.nif
      --map architecture/paradisefalls/footlocker01.dds=spx/clutter/ncrlocker.dds --front -x --metal 0.55
"""
import math
import os
import re
import shutil
import struct
import sys
import tempfile
from pathlib import Path

import bpy
from mathutils import Vector

REPO = Path(__file__).resolve().parent.parent
GAMEDATA = Path(r"C:\Program Files (x86)\Steam\steamapps\common\Fallout New Vegas\Data")


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    draft = "--draft" in argv
    argv = [x for x in argv if x != "--draft"]
    if not argv or argv[0].startswith("--"):
        sys.exit("usage: blender -b -P build/render_nif.py -- MESH.nif [options]")
    a = {"nif": Path(argv[0]).resolve(), "map": {}, "roots": [], "front": "-y",
         "views": "three_quarter,close,top", "out": None, "samples": 96, "size": "1280x800", "metal": 0.3,
         "draft": draft}
    i = 1
    while i < len(argv):
        k, v = argv[i], argv[i + 1]
        if k == "--map":
            old, new = v.split("=", 1)
            a["map"][norm(old)] = norm(new)
        elif k == "--root":
            a["roots"].append(Path(v).resolve())
        elif k in ("--front", "--views", "--out", "--size"):
            a[k[2:]] = v
        elif k == "--samples":
            a["samples"] = int(v)
        elif k == "--metal":
            a["metal"] = float(v)
        else:
            sys.exit(f"unknown option {k}")
        i += 2
    a["roots"] += [REPO / "textures" / "out", REPO / "textures" / "_src", GAMEDATA]
    a["out"] = Path(a["out"]).resolve() if a["out"] else REPO / "textures" / "_preview" / "render" / a["nif"].stem.lower()
    return a


def norm(p):
    """Game-relative texture path, lower case, forward slashes, without a leading textures/."""
    p = p.replace("\\", "/").lower()
    i = p.rfind("textures/")
    return p[i + len("textures/"):] if i >= 0 else p.lstrip("/")


def find_texture(rel, roots):
    for r in roots:
        f = r / "textures" / rel
        if f.exists():
            return f
    return None


def placeholder_dds(path):
    """A 4x4 uncompressed BGRA DDS, mid gray."""
    head = struct.pack("<4sIIIIIII44sIIIIIIIIIIIII", b"DDS ", 124, 0x100F, 4, 4, 16, 0, 0, bytes(44),
                       32, 0x41, 0, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000, 0x1000, 0, 0, 0, 0)
    path.write_bytes(head + bytes((128, 128, 128, 255)) * 16)


def stage_nif(nif, stage, roots):
    """Copy the mesh into stage/meshes/ and every texture it names into stage/textures/: the Niftools
    importer looks for textures beside the mesh and fails outright on one it can't find."""
    dst = stage / "meshes" / nif.name
    dst.parent.mkdir(parents=True)
    shutil.copyfile(nif, dst)
    names = {m.decode("latin1") for m in re.findall(rb"[\w\\/. -]+?\.dds", nif.read_bytes(), re.I)}
    for name in names:
        rel = norm(name)
        out = stage / "textures" / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        src = find_texture(rel, roots)
        if src:
            shutil.copyfile(src, out)
        else:
            placeholder_dds(out)
    return dst


def normal_of(rel):
    stem, ext = os.path.splitext(rel)
    return (stem[:-2] if stem.endswith("_d") else stem) + "_n" + ext


def material(name, diffuse, normal, metal):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = 0.5
    if diffuse:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(diffuse), check_existing=True)
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (0.8, 0.0, 0.8, 1)   # missing texture: magenta, as in game
    if normal:
        img = nt.nodes.new("ShaderNodeTexImage")
        img.image = bpy.data.images.load(str(normal), check_existing=True)
        img.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.inputs["Strength"].default_value = 0.6
        nt.links.new(img.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def retexture(objs, args):
    """Rebuild each shape's material from its NIF texture set (after --map), looked up in the roots."""
    made = {}
    for o in objs:
        for slot in o.material_slots:
            m = slot.material
            if not m or not m.use_nodes:
                continue
            maps = {n.label: n.image.filepath for n in m.node_tree.nodes
                    if n.type == "TEX_IMAGE" and getattr(n, "image", None)}
            src = norm(maps.get("Diffuse Map", "")) if maps.get("Diffuse Map") else ""
            dif = args["map"].get(src, src)
            nrm = norm(maps["Normal Map"]) if maps.get("Normal Map") else normal_of(src)
            if dif != src and find_texture(normal_of(dif), args["roots"]):
                nrm = normal_of(dif)
            key = (dif, nrm)
            if key not in made:
                df, nf = find_texture(dif, args["roots"]) if dif else None, find_texture(nrm, args["roots"]) if nrm else None
                print(f"  {o.name}: {dif or '(none)'} -> {df or 'NOT FOUND'}; normal {nf or 'none'}")
                made[key] = material(Path(dif).stem or "untextured", df, nf, args["metal"])
            slot.material = made[key]


def floor_and_lights(lo, hi):
    size = max(hi - lo)
    c = (lo + hi) / 2
    bpy.ops.mesh.primitive_plane_add(size=size * 8, location=(c.x, c.y, lo.z))
    fl = bpy.context.object
    fm = bpy.data.materials.new("floor")
    fm.use_nodes = True
    fn = fm.node_tree
    fb = fn.nodes["Principled BSDF"]
    wave = fn.nodes.new("ShaderNodeTexWave")
    wave.inputs["Scale"].default_value = 1.3 / size
    wave.inputs["Distortion"].default_value = 6
    wave.bands_direction = "Y"
    ramp = fn.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.10, 0.07, 0.045, 1)
    ramp.color_ramp.elements[1].color = (0.28, 0.20, 0.13, 1)
    tc = fn.nodes.new("ShaderNodeTexCoord")
    fn.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    fn.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    fn.links.new(ramp.outputs["Color"], fb.inputs["Base Color"])
    fb.inputs["Roughness"].default_value = 0.8
    fl.data.materials.append(fm)
    # key light high and front-left, fill low and behind-right; energy scales with distance squared
    for off, e, s in (((-1.2, 1.0, 1.8), 9e5, 1.2), ((0.9, -1.2, 0.9), 1.5e5, 1.5)):
        loc = c + Vector(off) * size * 1.0
        bpy.ops.object.light_add(type="AREA", location=loc)
        L = bpy.context.object
        L.data.energy = e * (size / 66) ** 2
        L.data.size = s * size
        L.rotation_euler = (c - loc).to_track_quat("-Z", "Y").to_euler()
    w = bpy.data.worlds.new("w")
    bpy.context.scene.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.045, 0.04, 1)


# view direction (from the model toward the camera) in model terms: f = front, r = viewer's right, u = up
VIEWS = {
    "three_quarter": ((1.0, -0.45, 0.62), 1.15),
    "front": ((1.0, 0.0, 0.12), 0.9),
    "close": ((1.0, -0.35, 0.35), 0.48),
    "top": ((0.4, 0.0, 1.0), 1.05),
}
FRONTS = {"-x": Vector((-1, 0, 0)), "+x": Vector((1, 0, 0)), "-y": Vector((0, -1, 0)), "+y": Vector((0, 1, 0))}


def render(lo, hi, args):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = args["samples"]
    sc.render.resolution_x, sc.render.resolution_y = (int(x) for x in args["size"].split("x"))
    if args["draft"]:   # a quick look, not for keeping: half size, few samples, denoised, short light paths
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
    bpy.ops.object.camera_add()
    cam = bpy.context.object
    sc.camera = cam
    cam.data.lens = 50
    c = (lo + hi) / 2
    radius = (hi - lo).length / 2
    f = FRONTS[args["front"]]
    u = Vector((0, 0, 1))
    r = f.cross(u) * -1   # viewer facing the front: their right
    args["out"].mkdir(parents=True, exist_ok=True)
    for name in args["views"].split(","):
        (df, dr, du), zoom = VIEWS[name]
        d = (f * df + r * dr + u * du).normalized()
        dist = radius / math.tan(cam.data.angle / 2) * zoom * 1.15
        look = c if name != "close" else c + r * radius * 0.15
        cam.location = look + d * dist
        # game units are large (a tent is hundreds across): clip range from the model, not Blender's 100
        cam.data.clip_start, cam.data.clip_end = dist * 0.01, dist * 20
        cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = str(args["out"] / f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print("wrote", sc.render.filepath)


def main():
    args = parse_args()
    if not hasattr(bpy.ops.import_scene, "nif"):
        sys.exit("the Blender Niftools add-on is not enabled")
    # start empty but keep the user's add-ons (read_factory_settings would switch Niftools off)
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    with tempfile.TemporaryDirectory() as stage:
        nif = stage_nif(args["nif"], Path(stage), args["roots"])
        # only the texture paths are kept from the import: retexture() looks each one up again in the
        # roots, so the staged copies can go with the folder
        bpy.ops.import_scene.nif(filepath=str(nif), scale_correction=1.0, use_custom_normals=True, animation=False)
    shown = []
    for o in bpy.data.objects:
        if o.type != "MESH":
            continue
        if o.name.lower().startswith("collision") or not o.data.uv_layers:
            o.hide_render = True
        else:
            shown.append(o)
    if not shown:
        sys.exit("no renderable shapes in " + str(args["nif"]))
    print("shapes:", ", ".join(f"{o.name} ({len(o.data.vertices)} verts)" for o in shown))
    retexture(shown, args)
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in shown for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    floor_and_lights(lo, hi)
    render(lo, hi, args)


main()

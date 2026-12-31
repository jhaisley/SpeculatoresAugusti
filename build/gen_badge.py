"""Make Sheriff Slim's badge: a NIF that JIP's AttachModel hangs on Primm Slim's "Bip01 Spine" node
once the Iron Tin reboot has happened (SPXReactScript), sitting flat on the left of his chest plate.

Runs inside Blender 5.3 with the Niftools add-on:
  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P build/gen_badge.py
Writes meshes/src/spx/clutter/sheriffbadge.nif (copied into the mod by build.sh) and a check render,
textures/_preview/sheriffbadge_slim.png. Texture: textures/gen_badge.py.

How it's placed: Slim's mesh (Protectron skeleton + PrimmSlim.nif, as the load order resolves them)
is imported, a ray is cast at the left of his chest to find the surface point and its tilt, the badge
is built facing out along that normal, and its vertices are written in Bip01 Spine's own frame (read
from the skeleton with pyffi), so the attached copy lands on the chest however the torso moves.
"""
import math
import re
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "build"))
from cellkit import Resolver, placeholder_dds  # noqa: E402

STAGE = REPO / "build" / "out" / "badge_stage"
OUT = REPO / "meshes" / "src" / "spx" / "clutter" / "sheriffbadge.nif"
TEXTURE = r"textures\spx\clutter\sheriffbadge.dds"
NODE = "Bip01 Spine"
CHEST = (-9.0, 86.0)       # x (his left is -x; he faces +y) and height of the badge's centre
RADIUS = 4.5               # star tip radius in game units: about 13 cm across
INNER = 0.25 / 0.46        # inner star radius, as in textures/gen_badge.py
THICK = 0.22


def stage():
    res = Resolver()
    for rel in (r"meshes\creatures\protectron\skeleton.nif", r"meshes\creatures\protectron\primmslim.nif"):
        got = res.get(rel, STAGE)
        for t in {m.decode("latin1") for m in re.findall(rb"[\w\\/. -]+?\.dds", got.read_bytes(), re.I)}:
            t = t.replace("/", "\\").lower()
            i = t.find("textures\\")
            t = t[i:] if i >= 0 else "textures\\" + t
            if not res.get(t, STAGE):
                placeholder_dds(STAGE / t.replace("\\", "/"))
    # our badge texture, so the check render shows it
    for name in ("sheriffbadge.dds", "sheriffbadge_n.dds"):
        src = REPO / "textures" / "out" / "textures" / "spx" / "clutter" / name
        dst = STAGE / "textures" / "spx" / "clutter" / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(src.read_bytes())


def node_world(path, name):
    """World transform of a node in a NIF, by pyffi (the convention the game and Niftools use)."""
    from pyffi.formats.nif import NifFormat
    data = NifFormat.Data()
    with open(path, "rb") as f:
        data.read(f)

    def mat(b):
        r = b.rotation
        m = Matrix(((r.m_11, r.m_21, r.m_31, b.translation.x), (r.m_12, r.m_22, r.m_32, b.translation.y),
                    (r.m_13, r.m_23, r.m_33, b.translation.z), (0, 0, 0, 1)))
        return m @ Matrix.Diagonal((b.scale, b.scale, b.scale, 1))

    def walk(b, parent):
        w = parent @ mat(b)
        if b.name.decode() == name:
            return w
        for c in getattr(b, "children", []) or []:
            if c is not None and isinstance(c, NifFormat.NiAVObject):
                hit = walk(c, w)
                if hit is not None:
                    return hit
        return None

    for root in data.roots:
        w = walk(root, Matrix.Identity(4))
        if w is not None:
            return w
    raise SystemExit(f"node {name} not in {path}")


def set_normal_map(path):
    """Niftools only fills the diffuse slot here; put the normal map in BSShaderTextureSet slot 1.
    Uses nifgen (the library Niftools writes with): pyffi can't read its triangle data."""
    import nifgen.formats.nif as NifFormat
    with open(path, "rb") as f:
        data = NifFormat.NifFile.from_stream(f)
    sets = [b for b in data.blocks if type(b).__name__ == "BSShaderTextureSet"]
    if not sets:
        raise SystemExit("no BSShaderTextureSet in the export")
    for b in sets:
        b.textures[1] = TEXTURE.replace(".dds", "_n.dds")
    with open(path, "wb") as f:
        data.write(f)


def star_mesh():
    """The badge in its own frame: face toward +Z, top toward +Y, tip radius 1, UVs onto the texture."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    ring = []
    for k in range(12):
        r = 1.0 if k % 2 == 0 else INNER
        a = math.radians(90 + k * 30)
        ring.append((r * math.cos(a), r * math.sin(a)))
    front = [bm.verts.new((x, y, THICK / RADIUS)) for x, y in ring]
    back = [bm.verts.new((x, y, 0.0)) for x, y in ring]
    cf = bm.verts.new((0, 0, THICK / RADIUS + 0.02))     # a slight dome to the face
    cb = bm.verts.new((0, 0, 0))
    for i in range(12):
        j = (i + 1) % 12
        bm.faces.new((cf, front[i], front[j]))
        bm.faces.new((cb, back[j], back[i]))
        bm.faces.new((front[j], front[i], back[i], back[j]))
    # ball tips
    for k in range(6):
        a = math.radians(90 + k * 60)
        res = bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=0.075)
        for v in res["verts"]:
            v.co += Vector((math.cos(a) * 1.02, math.sin(a) * 1.02, THICK / RADIUS / 2))
    for f in bm.faces:
        for loop in f.loops:
            x, y = loop.vert.co.x, loop.vert.co.y
            loop[uv].uv = (0.5 + 0.46 * x, 0.5 + 0.46 * y)
    me = bpy.data.meshes.new("SPXSheriffBadge")
    bm.to_mesh(me)
    bm.free()
    return me


def main():
    STAGE.mkdir(parents=True, exist_ok=True)
    stage()
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.import_scene.nif(filepath=str(STAGE / "meshes/creatures/protectron/primmslim.nif"), scale_correction=1.0,
                             animation=False)
    body = bpy.data.objects["ProtectronUpperbody_L01"]
    bpy.context.view_layer.update()
    # the chest point and its tilt: a ray from in front of him, straight back
    inv = body.matrix_world.inverted()
    origin = Vector((CHEST[0], 80.0, CHEST[1]))
    ok, loc, nrm, _ = body.ray_cast(inv @ origin, (inv.to_3x3() @ Vector((0, -1, 0))).normalized())
    if not ok:
        raise SystemExit("no chest surface found")
    loc = body.matrix_world @ loc
    nrm = (body.matrix_world.to_3x3() @ nrm).normalized()
    if nrm.y < 0:
        nrm = -nrm
    up = (Vector((0, 0, 1)) - nrm * nrm.z).normalized()
    right = up.cross(nrm)
    place = Matrix.Identity(4)
    for i in range(3):
        place[i][0], place[i][1], place[i][2] = right[i] * RADIUS, up[i] * RADIUS, nrm[i] * RADIUS
    place.translation = loc + nrm * 0.05
    print(f"chest at {tuple(round(v, 2) for v in loc)}, normal {tuple(round(v, 3) for v in nrm)}")

    # the badge, its vertices in Bip01 Spine's frame
    spine = node_world(STAGE / "meshes/creatures/protectron/skeleton.nif", NODE)
    me = star_mesh()
    me.transform(spine.inverted() @ place)
    badge = bpy.data.objects.new("SPXSheriffBadge", me)
    bpy.context.scene.collection.objects.link(badge)
    mat = bpy.data.materials.new("SPXSheriffBadge")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(STAGE / TEXTURE.replace("\\", "/")))
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    ntex = nt.nodes.new("ShaderNodeTexImage")
    ntex.image = bpy.data.images.load(str(STAGE / TEXTURE.replace("\\", "/").replace(".dds", "_n.dds")))
    ntex.image.colorspace_settings.name = "Non-Color"
    # linked straight to Normal: that is where the exporter looks for the normal-map slot
    nt.links.new(ntex.outputs["Color"], bsdf.inputs["Normal"])
    me.materials.append(mat)
    bpy.context.scene.niftools_scene.game = "FALLOUT_NV"
    mat.nif_shader.bs_shadertype = "BSShaderPPLightingProperty"

    # export just the badge: Slim is set aside (the exporter takes the whole scene)
    slim = [o for o in bpy.data.objects if o != badge]
    keep = bpy.data.collections.new("slim")
    for o in slim:
        for c in o.users_collection:
            c.objects.unlink(o)
        keep.objects.link(o)
    bpy.context.scene.niftools_scene.game = "FALLOUT_NV"
    OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.nif(filepath=str(OUT), scale_correction=1.0, animation="GEOM_NIF")
    set_normal_map(OUT)
    # JIP's AttachModel crashes on an unnamed root node, which is how the exporter leaves it
    from nif_name_root import name_root
    name_root(OUT)
    print("wrote", OUT, OUT.stat().st_size)
    for o in slim:
        bpy.context.scene.collection.objects.link(o)

    # check: the exported badge re-imported (staged beside its textures, as the importer wants),
    # placed on the spine as the game will, rendered with Slim
    bpy.data.objects.remove(badge, do_unlink=True)
    check = STAGE / "meshes" / "spx" / "clutter" / "sheriffbadge.nif"
    check.parent.mkdir(parents=True, exist_ok=True)
    check.write_bytes(OUT.read_bytes())
    before = set(bpy.data.objects)
    bpy.ops.import_scene.nif(filepath=str(check), scale_correction=1.0, animation=False)
    for o in set(bpy.data.objects) - before:
        if o.parent is None:
            o.matrix_world = spine @ o.matrix_world
    render(loc, nrm)


def render(loc, nrm):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.render.resolution_x, sc.render.resolution_y = 900, 1100
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(200)))
    bpy.context.object.data.energy = 3
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    look = Vector((loc.x * 0.4, 0, 82))
    cam.location = look + Vector((-40, 140, 25))
    cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = str(REPO / "textures" / "_preview" / "sheriffbadge_slim.png")
    bpy.ops.render.render(write_still=True)
    print("wrote", sc.render.filepath)


main()

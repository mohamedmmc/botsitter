"""Bip en 3D (style figurine vinyle), construit entièrement par script.

Lancer :
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/bip_model.py -- blender/renders

Produit des rendus PNG (fond transparent + ombre douce) et blender/bip.blend.
Unités : 1 case de la grille pixel = 0.1 m. Corps 1.0 × 0.7 × 0.7, pattes 0.2.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else os.path.join(os.path.dirname(__file__), "renders")
os.makedirs(OUT, exist_ok=True)
BLEND_PATH = os.path.join(os.path.dirname(os.path.abspath(OUT)), "bip.blend")


def lin(h):
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92)
    return (*out, 1.0)


# ---------------------------------------------------------------- scene reset
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
scene = bpy.context.scene


# ---------------------------------------------------------------- materials
def material(name, color, rough=0.4, coat=0.0, sss=0.0, emission=None):
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    bsdf = m.node_tree.nodes.get("Principled BSDF")

    def put(key, val):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = val

    put("Base Color", color)
    put("Roughness", rough)
    put("Coat Weight", coat)
    put("Coat Roughness", 0.1)
    put("Subsurface Weight", sss)
    put("Subsurface Scale", 0.03)
    if emission:
        put("Emission Color", emission)
        put("Emission Strength", 5.0)
    return m


ORANGE = material("Vinyle orange", lin("#D97757"), rough=0.36, coat=0.35, sss=0.02)
BLACK = material("Yeux", lin("#18120F"), rough=0.12, coat=0.6)
SHINE = material("Reflet", (1, 1, 1, 1), rough=0.2, emission=(1, 1, 1, 1))
BLUSH = material("Joues", lin("#F29A9A"), rough=0.6)

# ---------------------------------------------------------------- helpers
root = bpy.data.objects.new("Bip", None)
scene.collection.objects.link(root)


def finish(o, mat, loc=None):
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.materials.append(mat)
    if loc is not None:
        o.location = loc
    o.parent = root
    return o


def rounded_box(name, size, loc, bevel, mat, segments=8):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 0))
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = o.modifiers.new("Bevel", "BEVEL")
    mod.width = bevel
    mod.segments = segments
    mod.limit_method = "NONE"
    try:
        mod.harden_normals = True
    except Exception:
        pass
    bpy.ops.object.modifier_apply(modifier=mod.name)
    return finish(o, mat, loc)


def sphere(name, radius, loc, mat, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=(0, 0, 0), segments=32, ring_count=16)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    return finish(o, mat, loc)


def arch(name, loc):
    """Œil content '∩' : moitié de tore debout."""
    bpy.ops.mesh.primitive_torus_add(major_radius=0.055, minor_radius=0.018, major_segments=40, minor_segments=12)
    o = bpy.context.active_object
    o.name = name
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < -0.002], context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    o.rotation_euler = (math.radians(90), 0, 0)
    return finish(o, BLACK, loc)


# ---------------------------------------------------------------- Bip
FRONT = -0.35   # front face (y)

body = rounded_box("Corps", (1.0, 0.7, 0.7), (0, 0, 0.55), 0.11, ORANGE)

arms = {}
for side in (-1, 1):
    a = rounded_box("Bras " + ("D" if side > 0 else "G"), (0.30, 0.30, 0.20), (0, 0, 0), 0.07, ORANGE, 6)
    a.data.transform(Matrix.Translation((side * 0.07, 0, 0)))   # pivot near the body edge
    a.location = (side * 0.50, 0, 0.50)
    arms[side] = a

legs = []
for x, y in [(-0.35, 0.12), (-0.15, -0.12), (0.15, -0.12), (0.35, 0.12)]:
    legs.append(rounded_box("Patte", (0.12, 0.12, 0.26), (x, y, 0.13), 0.045, ORANGE, 5))

eyes, shines, happy, blush = [], [], [], []
for x in (-0.25, 0.25):
    eyes.append(rounded_box("Œil", (0.10, 0.06, 0.20), (x, FRONT - 0.005, 0.70), 0.045, BLACK, 6))
    shines.append(sphere("Reflet", 0.018, (x - 0.02, FRONT - 0.036, 0.755), SHINE))
    happy.append(arch("Œil content", (x, FRONT - 0.02, 0.67)))
    blush.append(sphere("Joue", 0.07, (x * 1.5, FRONT - 0.002, 0.54), BLUSH, scale=(1, 0.2, 0.5)))

ground = None
bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, 0))
ground = bpy.context.active_object
ground.name = "Sol (ombre)"
ground.is_shadow_catcher = True


def pose(kind="idle"):
    """idle | wave | walk"""
    for o in happy + blush:
        o.hide_render = kind != "wave"
    for o in eyes + shines:
        o.hide_render = kind == "wave"
    arms[1].rotation_euler = (0, math.radians(-55) if kind == "wave" else 0, 0)
    arms[1].location.z = 0.58 if kind == "wave" else 0.50
    arms[-1].rotation_euler = (0, math.radians(15) if kind == "wave" else 0, 0)
    root.location = (0, 0, 0.12 if kind == "wave" else 0)
    root.rotation_euler = (0, math.radians(-4) if kind == "wave" else 0, 0)
    for i, leg in enumerate(legs):
        lift = 0.05 if (kind == "walk" and i in (1, 3)) else 0
        leg.location.z = 0.13 + lift


# ---------------------------------------------------------------- camera & light
target = bpy.data.objects.new("Cible", None)
target.location = (0, 0, 0.48)
scene.collection.objects.link(target)

cam_data = bpy.data.cameras.new("Caméra")
cam_data.lens = 85
cam = bpy.data.objects.new("Caméra", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
track = cam.constraints.new("TRACK_TO")
track.target = target
track.track_axis = "TRACK_NEGATIVE_Z"
track.up_axis = "UP_Y"


def place_cam(az, el, dist=4.4):
    az, el = math.radians(az), math.radians(el)
    cam.location = (dist * math.cos(el) * math.sin(az), -dist * math.cos(el) * math.cos(az), 0.48 + dist * math.sin(el))


def area(name, loc, energy, size, color=(1, 1, 1), shadow=True):
    ld = bpy.data.lights.new(name, "AREA")
    ld.energy = energy
    ld.size = size
    ld.color = color
    for owner, attr in ((ld, "use_shadow"), (getattr(ld, "cycles", None), "cast_shadow")):
        if owner is not None and hasattr(owner, attr):
            setattr(owner, attr, shadow)
    o = bpy.data.objects.new(name, ld)
    o.location = loc
    scene.collection.objects.link(o)
    c = o.constraints.new("TRACK_TO")
    c.target = target
    c.track_axis = "TRACK_NEGATIVE_Z"
    c.up_axis = "UP_Y"


area("Lumière principale", (-2.5, -3.0, 5.0), 650, 4.0, (1.0, 0.97, 0.93))
area("Remplissage", (3.5, -2.5, 1.8), 180, 3.0, (0.88, 0.93, 1.0), shadow=False)
area("Contour", (0.5, 4.0, 3.0), 650, 2.0, shadow=False)

world = bpy.data.worlds.new("Monde")
scene.world = world
try:
    world.use_nodes = True
except Exception:
    pass
bg = world.node_tree.nodes.get("Background")
bg.inputs[0].default_value = (0.86, 0.88, 0.92, 1)
bg.inputs[1].default_value = 0.25

# ---------------------------------------------------------------- render settings
scene.render.engine = "CYCLES"
scene.cycles.samples = 160
scene.cycles.use_denoising = True
scene.render.film_transparent = True
scene.render.resolution_x = 900
scene.render.resolution_y = 900
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"   # keeps the brand orange faithful
scene.view_settings.exposure = -0.7

try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    try:
        prefs.refresh_devices()
    except Exception:
        prefs.get_devices()
    for d in prefs.devices:
        d.use = True
    scene.cycles.device = "GPU"
except Exception as e:
    print("GPU indisponible, rendu CPU :", e)


def render(name):
    scene.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("rendu", scene.render.filepath)


shots = [
    ("1_trois_quarts", "idle", 28, 12),
    ("2_face", "idle", 0, 8),
    ("3_profil", "walk", 90, 8),
    ("4_coucou", "wave", 22, 12),
]
only = os.environ.get("BIP_SHOTS")
for name, kind, az, el in shots:
    if only and name not in only.split(","):
        continue
    pose(kind)
    place_cam(az, el)
    render(name)

pose("idle")
place_cam(28, 12)
bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
print("enregistré", BLEND_PATH)

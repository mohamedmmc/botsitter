"""Bip 3D animé : une petite histoire Claude en 19 secondes, rendue avec EEVEE.

Lancer :
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/bip_anim.py -- blender/anim/frames

Variables d'environnement :
  BIP_FRAMES="1,100,200"  ne rend que ces images (test) ; sinon toute l'animation.
  BIP_SCALE=50            pourcentage de résolution (test rapide).

Séquences : il se présente, marche, code sur son laptop (Claude travaille),
s'alarme avec un « ! » (Claude a besoin de toi), danse (Claude a fini), fait coucou.
"""
import math
import os
import random
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else os.path.join(HERE, "anim", "frames")
os.makedirs(OUT, exist_ok=True)

# Build the model with the same script as the still renders (no stills rendered).
os.environ["BIP_SHOTS"] = "aucun"
g = {"__file__": os.path.join(HERE, "bip_model.py"), "__name__": "bip_model"}
exec(open(g["__file__"]).read(), g)

scene = g["scene"]
root, body, arms, legs = g["root"], g["body"], g["arms"], g["legs"]
eyes, shines, happy, blush = g["eyes"], g["shines"], g["happy"], g["blush"]
cam, target, ground = g["cam"], g["target"], g["ground"]
material, lin, rounded_box = g["material"], g["lin"], g["rounded_box"]

FPS = 30
DURATION = 19.0
N = int(DURATION * FPS)
random.seed(7)


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def lerp(a, b, w):
    return a + (b - a) * w


# ---------------------------------------------------------------- set dressing
ground.is_shadow_catcher = False
ground.scale = (14, 14, 1)
GROUND = material("Sol", lin("#EAE3D7"), rough=0.85)
nt = GROUND.node_tree
noise = nt.nodes.new("ShaderNodeTexNoise")
noise.inputs["Scale"].default_value = 2.5
ramp = nt.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].color = lin("#D9CFBF")
ramp.color_ramp.elements[1].color = lin("#E6DED1")
nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
nt.links.new(ramp.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
ground.data.materials.clear()
ground.data.materials.append(GROUND)

for o in scene.objects:          # the stills' key light is replaced by a soft sun
    if o.type == "LIGHT" and o.name.startswith("Lumière principale"):
        o.data.energy = 0
    elif o.type == "LIGHT" and o.name.startswith("Contour"):
        o.data.energy = 220
    elif o.type == "LIGHT" and o.name.startswith("Remplissage"):
        o.data.energy = 110
sun_data = bpy.data.lights.new("Soleil", "SUN")
sun_data.energy = 2.4
sun_data.angle = math.radians(14)
sun_data.color = (1.0, 0.97, 0.93)
sun = bpy.data.objects.new("Soleil", sun_data)
sun.rotation_euler = (math.radians(42), 0, math.radians(-38))
scene.collection.objects.link(sun)

for o in happy + blush:          # the model script hides them for stills; here scale drives them
    o.hide_render = False
for o in eyes + shines:
    o.hide_render = False

# Laptop (in front of Bip, back of the lid towards the camera, like the pixel sprite).
laptop = bpy.data.objects.new("Laptop", None)
scene.collection.objects.link(laptop)
METAL = material("Alu", lin("#B9BDC7"), rough=0.32, coat=0.2)
SCREEN = material("Écran", lin("#1E2230"), rough=0.2, emission=lin("#6FA8FF"))
SCREEN.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 1.2
base = rounded_box("Laptop base", (0.62, 0.40, 0.035), (0, 0, 0.018), 0.014, METAL, 4)
lid = rounded_box("Laptop écran", (0.62, 0.03, 0.40), (0, 0, 0), 0.014, METAL, 4)
lid.data.transform(__import__("mathutils").Matrix.Translation((0, 0, 0.20)))
lid.location = (0, -0.20, 0.025)
lid.rotation_euler = (math.radians(-12), 0, 0)
glass = rounded_box("Laptop vitre", (0.57, 0.004, 0.35), (0, 0, 0), 0.004, SCREEN, 2)
glass.data.transform(__import__("mathutils").Matrix.Translation((0, 0.017, 0.20)))
glass.location = lid.location
glass.rotation_euler = lid.rotation_euler
sticker = g["sphere"]("Autocollant", 0.055, (0, 0, 0), ORANGE_STICKER := material("Autocollant", lin("#D97757"), rough=0.5), scale=(1, 0.15, 1))
sticker.data.transform(__import__("mathutils").Matrix.Translation((0, -0.017, 0.22)))
sticker.location = lid.location
sticker.rotation_euler = lid.rotation_euler
for o in (base, lid, glass, sticker):
    o.parent = laptop

# "!" above the head when Claude needs you.
ALERT = material("Alerte", lin("#E5484D"), rough=0.3, coat=0.4, emission=lin("#E5484D"))
ALERT.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 0.6


def text_obj(name, body_text, size, mat, extrude=0.02):
    cu = bpy.data.curves.new(name, "FONT")
    cu.body = body_text
    cu.size = size
    cu.extrude = extrude
    cu.bevel_depth = extrude * 0.35
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    o = bpy.data.objects.new(name, cu)
    o.data.materials.append(mat)
    scene.collection.objects.link(o)
    c = o.constraints.new("TRACK_TO")     # always face the camera
    c.target = cam
    c.track_axis = "TRACK_Z"
    c.up_axis = "UP_Y"
    return o


bang = text_obj("Alerte !", "!", 0.42, ALERT, 0.035)

# Code glyphs floating up from the laptop while Claude works.
CODE = material("Code", lin("#5BBF72"), rough=0.4, emission=lin("#5BBF72"))
CODE.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 0.8
GLYPHS = ["{ }", "</>", ";", "=>", "( )", "#", "*", "[ ]", "&&", "</>", "{ }", ";", "=>", "( )", "#"]
glyphs = []
for i, s in enumerate(GLYPHS):
    o = text_obj("Code " + str(i), s, 0.13, CODE, 0.014)
    glyphs.append({"obj": o, "spawn": 6.95 + i * 0.19, "dx": (1 if i % 2 else -1) * random.uniform(0.9, 1.2),
                   "life": random.uniform(0.95, 1.25), "spin": random.uniform(-0.4, 0.4)})


# ---------------------------------------------------------------- poses
def base_pose():
    return dict(bx=0.0, bz=0.0, rz=0.0, ry=0.0, sxy=1.0, sz=1.0,
                armR=0.0, armL=0.0, armY=0.0, legs=[0.0, 0.0, 0.0, 0.0],
                eyeSX=1.0, eyeSZ=1.0, eyeDZ=0.0, happy=0.0, laptop=0.0,
                bang=0.0, bangZ=1.32)


def breathe(p, t):
    k = math.sin(t * 2 * math.pi / 1.7)
    p["sz"] *= 1 + 0.012 * k
    p["sxy"] *= 1 - 0.006 * k


def jump(t, t0, dur=0.45, height=0.2):
    """Height and squash for a hop starting at t0 (anticipation, air, landing)."""
    u = (t - t0) / dur
    if u < -0.25 or u > 1.35:
        return 0.0, 0.0
    if u < 0:                       # crouch before take-off
        return 0.0, -0.10 * math.sin(math.pi * (u + 0.25) / 0.25 * 0.5)
    if u <= 1:
        return height * 4 * u * (1 - u), 0.06 * math.sin(math.pi * u)
    return 0.0, -0.10 * math.sin(math.pi * (u - 1) / 0.35)   # landing squash


def apply_jump(p, h, s):
    p["bz"] += h
    p["sz"] *= 1 + s
    p["sxy"] *= 1 - s * 0.6


START_X, END_X = -0.65, 0.65


def seg_intro(t):
    p = base_pose()
    p["bx"] = START_X
    p["rz"] = math.radians(8 * math.sin(t * 1.3))
    breathe(p, t)
    p["armR"] = -6 * math.sin(t * 2.1)
    p["armL"] = 6 * math.sin(t * 2.1 + 1)
    return p


def seg_walk(t):
    p = base_pose()
    lt = t - 3.0
    turn_in, walk_end = 0.35, 3.0
    face = math.radians(70)
    if lt < turn_in:
        p["rz"] = face * smooth(lt / turn_in)
        p["bx"] = START_X
    elif lt < walk_end:
        u = (lt - turn_in) / (walk_end - turn_in)
        # ease in/out over the walk
        e = u * u * (3 - 2 * u)
        p["bx"] = lerp(START_X, END_X, e)
        ph = (lt - turn_in) / 0.34 * 2 * math.pi
        a, b = max(0.0, math.sin(ph)), max(0.0, -math.sin(ph))
        p["legs"] = [a * 0.075, b * 0.075, a * 0.075, b * 0.075]
        p["bz"] = 0.022 * abs(math.sin(ph))
        p["armR"] = 14 * math.sin(ph)
        p["armL"] = 14 * math.sin(ph)
        p["rz"] = face + math.radians(3 * math.sin(ph))
        p["ry"] = math.radians(2.5 * math.sin(ph))
    else:
        p["bx"] = END_X
        p["rz"] = face * (1 - smooth((lt - walk_end) / 0.4))
    breathe(p, t)
    return p


def seg_work(t):
    p = base_pose()
    lt = t - 6.6
    p["bx"] = END_X
    p["laptop"] = 1.0 if lt < 3.0 else max(0.0, 1 - (lt - 3.0) / 0.3)
    p["bz"] = -0.06                     # crouched: the legs sink into the floor
    k = int(t / 0.11) % 2
    p["armR"] = -14 if k == 0 else 2
    p["armL"] = 2 if k == 0 else 14
    p["armY"] = -0.05
    p["eyeDZ"] = -0.025                 # looking at the screen
    p["ry"] = math.radians(1.5 * math.sin(t * 9))
    breathe(p, t)
    return p


def seg_alert(t):
    p = base_pose()
    lt = t - 10.0
    p["bx"] = END_X
    p["eyeSX"], p["eyeSZ"] = 1.18, 1.32
    w = t * 2 * math.pi / 0.3
    p["armR"] = -(72 + 22 * math.sin(w))
    p["armL"] = 72 + 22 * math.sin(w + math.pi)
    for t0 in (10.35, 11.25, 12.15):
        h, s = jump(t, t0, 0.42, 0.17)
        apply_jump(p, h, s)
    p["bang"] = 1.0 if lt < 3.05 else 0.0
    p["bangZ"] = 1.24 + 0.04 * math.sin(t * 7)
    p["rz"] = math.radians(6 * math.sin(t * 5))
    return p


def seg_done(t):
    p = base_pose()
    lt = t - 13.2
    p["bx"] = END_X
    p["happy"] = 1.0
    k = int(lt / 0.42)
    u = (lt % 0.42) / 0.42
    p["bz"] = 0.11 * math.sin(math.pi * u)
    up = k % 2 == 0
    p["armR"] = -80 if up else 6
    p["armL"] = -6 if up else 80
    p["ry"] = math.radians(8 if up else -8) * math.sin(math.pi * u)
    p["rz"] = math.radians(14 * math.sin(lt * math.pi / 0.84))
    p["legs"] = [0.05 * u if up else 0, 0, 0.05 * u if up else 0, 0] if u < 0.5 else [0, 0, 0, 0]
    sq = math.cos(math.pi * u * 2)
    p["sz"] *= 1 + 0.04 * sq
    p["sxy"] *= 1 - 0.025 * sq
    return p


def seg_wave(t):
    p = base_pose()
    lt = t - 16.2
    p["bx"] = END_X
    p["happy"] = 1.0
    p["armR"] = -(58 + 16 * math.sin(t * 2 * math.pi / 0.36))
    p["armL"] = 12
    p["ry"] = math.radians(-4)
    h, s = jump(t, 16.35, 0.45, 0.14)
    apply_jump(p, h, s)
    breathe(p, t)
    return p


SEGMENTS = [(0.0, seg_intro), (3.0, seg_walk), (6.6, seg_work), (10.0, seg_alert),
            (13.2, seg_done), (16.2, seg_wave)]
BLEND = 0.22


def blend(a, b, w):
    out = {}
    for k in a:
        if isinstance(a[k], list):
            out[k] = [lerp(x, y, w) for x, y in zip(a[k], b[k])]
        else:
            out[k] = lerp(a[k], b[k], w)
    return out


def pose_at(t):
    i = max(j for j, (s, _) in enumerate(SEGMENTS) if t >= s)
    p = SEGMENTS[i][1](t)
    if i > 0 and t < SEGMENTS[i][0] + BLEND:
        q = SEGMENTS[i - 1][1](t)
        p = blend(q, p, smooth((t - SEGMENTS[i][0]) / BLEND))
    return p


def blink_at(t):
    for tb in (1.3, 2.7, 5.4, 15.0, 18.4):
        d = abs(t - tb)
        if d < 0.07:
            return 0.12
    return 1.0


# ---------------------------------------------------------------- camera path
CAM_KEYS = [  # time, azimuth, elevation, distance, target height
    (0.0, 32, 13, 5.4, 0.50), (3.0, 16, 12, 5.9, 0.50), (6.6, 4, 15, 5.2, 0.48), (9.8, -14, 16, 5.0, 0.48),
    (10.6, -8, 11, 5.5, 0.68), (13.0, -5, 11, 5.5, 0.68), (13.6, -4, 12, 5.5, 0.55),
    (16.2, 12, 12, 5.5, 0.55), (19.0, 22, 12, 5.9, 0.52),
]


def cam_at(t):
    ks = CAM_KEYS
    for i in range(len(ks) - 1):
        if ks[i][0] <= t <= ks[i + 1][0]:
            break
    t0, t1 = ks[i][0], ks[i + 1][0]
    u = (t - t0) / (t1 - t0)
    res = []
    for c in (1, 2, 3, 4):
        def slope(k):
            a, b = ks[max(k - 1, 0)], ks[min(k + 1, len(ks) - 1)]
            return (b[c] - a[c]) / (b[0] - a[0]) if b[0] != a[0] else 0.0
        v0, v1 = ks[i][c], ks[i + 1][c]
        m0, m1 = slope(i) * (t1 - t0), slope(i + 1) * (t1 - t0)
        h00, h10 = 2 * u ** 3 - 3 * u ** 2 + 1, u ** 3 - 2 * u ** 2 + u
        h01, h11 = -2 * u ** 3 + 3 * u ** 2, u ** 3 - u ** 2
        res.append(h00 * v0 + h10 * m0 + h01 * v1 + h11 * m1)
    return res


cam.data.lens = 60
cam.data.dof.use_dof = True
cam.data.dof.focus_object = target
cam.data.dof.aperture_fstop = 4.0

# ---------------------------------------------------------------- bake every frame
poses = [pose_at(f / FPS) for f in range(N)]
# Camera target follows Bip's x smoothly (gaussian, offline so no lag).
xs = [p["bx"] for p in poses]
sig = 0.9 * FPS
tx = []
for f in range(N):
    acc = wsum = 0.0
    for j in range(max(0, f - int(3 * sig)), min(N, f + int(3 * sig) + 1)):
        w = math.exp(-((j - f) ** 2) / (2 * sig * sig))
        acc += w * xs[j]
        wsum += w
    tx.append(acc / wsum)

EYE_Z, SHINE_DX, SHINE_DZ = 0.70, -0.02, 0.055
for f in range(N):
    t = f / FPS
    p = poses[f]
    fr = f + 1

    root.location = (p["bx"], 0, p["bz"])
    root.rotation_euler = (0, p["ry"], p["rz"])
    root.scale = (p["sxy"], p["sxy"], p["sz"])
    for o in (root,):
        o.keyframe_insert("location", frame=fr)
        o.keyframe_insert("rotation_euler", frame=fr)
        o.keyframe_insert("scale", frame=fr)

    for side, ang in ((1, p["armR"]), (-1, p["armL"])):
        a = arms[side]
        raise_amt = max(0.0, -ang if side > 0 else ang)
        a.rotation_euler = (0, math.radians(ang), 0)
        a.location = (side * 0.50, p["armY"], 0.50 + 0.08 * min(raise_amt, 80) / 55)
        a.keyframe_insert("rotation_euler", frame=fr)
        a.keyframe_insert("location", frame=fr)

    for leg, lift in zip(legs, p["legs"]):
        leg.location.z = 0.13 + lift
        leg.keyframe_insert("location", frame=fr)

    blink = blink_at(t)
    hp = p["happy"]
    open_k = 1.0 - hp
    for i, (eye, sh) in enumerate(zip(eyes, shines)):
        sx, sz = p["eyeSX"], p["eyeSZ"] * blink
        eye.scale = (sx * (1 if open_k > 0.5 else 0), 1, sz * (1 if open_k > 0.5 else 0))
        eye.location.z = EYE_Z + p["eyeDZ"]
        ex = eye.location.x
        sh.location.x = ex + SHINE_DX * sx
        sh.location.z = EYE_Z + p["eyeDZ"] + SHINE_DZ * sz
        s = 1.0 if (blink > 0.5 and open_k > 0.5) else 0.0
        sh.scale = (s, s, s)
        for o in (eye, sh):
            o.keyframe_insert("scale", frame=fr)
            o.keyframe_insert("location", frame=fr)
    for o in happy:
        s = 1.0 if hp > 0.5 else 0.0
        o.scale = (s, s, s)
        o.keyframe_insert("scale", frame=fr)
    for o in blush:
        s = 1.0 if hp > 0.5 else 0.0
        o.scale = (s, 0.2 * s, 0.5 * s)
        o.keyframe_insert("scale", frame=fr)

    # Laptop pops in with a little overshoot.
    lt = t - 6.6
    lap = p["laptop"]
    if 0 <= lt < 0.3:
        u = lt / 0.3
        lap = min(1.0, u) * (1 + 0.15 * math.sin(math.pi * u))
    laptop.location = (p["bx"], -0.58, 0)
    s = max(lap, 0.0)
    laptop.scale = (s, s, s)
    laptop.keyframe_insert("location", frame=fr)
    laptop.keyframe_insert("scale", frame=fr)

    # "!" pops with overshoot.
    bt = t - 10.05
    bs = p["bang"]
    if 0 <= bt < 0.35:
        u = bt / 0.35
        bs = u * (1 + 0.35 * math.sin(math.pi * u))
    bang.location = (p["bx"] + 0.02, -0.05, p["bangZ"] + p["bz"])
    bang.scale = (bs, bs, bs)
    bang.keyframe_insert("location", frame=fr)
    bang.keyframe_insert("scale", frame=fr)

    for gl in glyphs:
        o, age = gl["obj"], t - gl["spawn"]
        if 0 <= age < gl["life"] and t < 9.75:
            u = age / gl["life"]
            o.location = (p["bx"] + gl["dx"] * (0.30 + 0.45 * u), -0.95, 0.45 + 0.6 * u)
            s = min(1.0, age / 0.12) * (1 - smooth((u - 0.65) / 0.35))
        else:
            o.location = (p["bx"], -0.72, 0.3)
            s = 0.0
        o.scale = (s, s, s)
        o.keyframe_insert("location", frame=fr)
        o.keyframe_insert("scale", frame=fr)

    az, el, dist, tz = cam_at(t)
    target.location = (tx[f], 0, tz)
    a, e = math.radians(az), math.radians(el)
    cam.location = (tx[f] + dist * math.cos(e) * math.sin(a), -dist * math.cos(e) * math.cos(a), tz + dist * math.sin(e))
    target.keyframe_insert("location", frame=fr)
    cam.keyframe_insert("location", frame=fr)

# ---------------------------------------------------------------- render settings
scene.frame_start, scene.frame_end = 1, N
scene.render.fps = FPS
for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        scene.render.engine = engine
        break
    except TypeError:
        continue
ee = scene.eevee
for attr, val in (("taa_render_samples", 48), ("use_raytracing", True), ("use_shadows", True),
                  ("shadow_ray_count", 2), ("shadow_step_count", 8), ("use_gtao", True)):
    if hasattr(ee, attr):
        setattr(ee, attr, val)
for o in scene.objects:
    if o.type == "LIGHT" and hasattr(o.data, "use_shadow_jitter"):
        o.data.use_shadow_jitter = o.data.use_shadow
scene.render.film_transparent = False
scene.world.node_tree.nodes["Background"].inputs[0].default_value = lin("#EAE3D7")
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.5
scene.render.resolution_x, scene.render.resolution_y = 1920, 1080
scene.render.resolution_percentage = int(os.environ.get("BIP_SCALE", "100"))
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"
scene.view_settings.view_transform = "Standard"
scene.view_settings.exposure = -0.55

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "bip_anim.blend"))

only = os.environ.get("BIP_FRAMES")
if only:
    for fr in [int(x) for x in only.split(",")]:
        scene.frame_set(fr)
        scene.render.filepath = os.path.join(OUT, f"test_{fr:04d}.png")
        bpy.ops.render.render(write_still=True)
        print("rendu", scene.render.filepath)
else:
    scene.render.filepath = os.path.join(OUT, "")
    bpy.ops.render.render(animation=True)
print("fini")

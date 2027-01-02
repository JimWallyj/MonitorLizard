# Monitor Lizard v2: rigging script for the veiled chameleon (written for Blender 5.3)
#
# Turns the plain CGTrader model into one the app can move:
#   1. Cleans up the model: thins the tail tip, draws the splayed toes in.
#   2. Builds the skeleton. Same bone names as the monitor lizard, plus Jaw, Eye.L and Eye.R.
#   3. Attaches the skin to the bones (Blender's automatic weights, then corrections so the
#      helmet stays rigid with the head).
#   4. Cuts the mouth open along the lip line and lines it, so the jaw can drop.
#   5. Adds separate eyeballs that can turn on their own.
#   6. Saves Chameleon_rigged.usdz, Chameleon_rigged.glb and Chameleon_rig.blend.
#
# Run without opening Blender's window:
#   blender --background --python rig_chameleon.py -- <model.glb> <output folder>

import bpy, bmesh, math, os, sys
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
HERE = os.path.expanduser("~/Desktop/MonitorLizard/ArtSource/ChameleonRig")
SOURCE = argv[0] if argv else os.path.join(HERE, "Chameleon_model_2048.glb")
OUT = argv[1] if len(argv) > 1 else HERE
TEXTURE_SIZE = 1024

def log(s): print("RIG:", s)
def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a))); return t * t * (3 - 2 * t)
def B(p):                         # model (x left, y up, z forward) -> Blender
    return Vector((p[0], -p[2], p[1]))
def M(co):                        # Blender -> model
    return co.x, co.z, -co.y

# ------------------------------------------------------------- measurements (model units)
SPINE = [(0, -.055, .020), (0, -.035, .075), (0, -.015, .130), (0, -.005, .180),
         (0, .000, .235), (0, .005, .262), (0, .012, .285)]
HEAD_TIP = (0, .012, .385)
TAIL_LINE = [(.020, -.055), (-.010, -.072), (-.035, -.083), (-.060, -.096), (-.085, -.106), (-.110, -.1155),
             (-.135, -.1235), (-.160, -.129), (-.185, -.1345), (-.210, -.1375), (-.235, -.1405), (-.260, -.142),
             (-.285, -.142), (-.310, -.142), (-.335, -.141), (-.360, -.1375), (-.385, -.1345)]   # (z, y)
LEGS = {                          # root, knee/elbow, ankle/wrist, toes
    "back":  {1: [(.030, -.078, .022), (.100, -.086, .088), (.097, -.150, .083), (.112, -.168, .093)],
              -1: [(-.030, -.078, .022), (-.100, -.086, .088), (-.097, -.150, .081), (-.112, -.168, .093)]},
    "front": {1: [(.044, -.020, .250), (.082, -.084, .232), (.072, -.150, .257), (.084, -.168, .276)],
              -1: [(-.044, -.020, .250), (-.080, -.084, .225), (-.072, -.150, .246), (-.088, -.168, .264)]},
}
EYE = (.0236, .0355, .335); EYE_RADIUS = .0206
LOOK = Vector((.86, .02, .51)).normalized()          # where the pupil points at rest (left eye)
MOUTH_CORNER = .300
LIPS = [(.300, .0000), (.303, .0020), (.310, .0060), (.320, .0095), (.330, .0115), (.340, .0125), (.360, .0135), (.400, .0135)]

def line(table, z):
    t = sorted(table)
    if z <= t[0][0]: return t[0][1]
    for (a, ya), (b, yb) in zip(t, t[1:]):
        if z <= b: return ya + (yb - ya) * (z - a) / (b - a)
    return t[-1][1]

# ------------------------------------------------------------- import
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SOURCE)
body = max((o for o in bpy.context.scene.objects if o.type == 'MESH'), key=lambda o: len(o.data.vertices))
mw = body.matrix_world.copy(); body.parent = None; body.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o is not body: bpy.data.objects.remove(o, do_unlink=True)
body.name = body.data.name = "Chameleon"
bpy.context.view_layer.objects.active = body; body.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
size = body.dimensions
log("size %.3f x %.3f x %.3f" % tuple(size))
if abs(size.y - .770) > .01 or abs(size.z - .350) > .01: raise RuntimeError("Unexpected model size or direction")
if body.data.attributes.get("custom_normal"): bpy.ops.mesh.customdata_custom_splitnormals_clear()

bm = bmesh.new(); bm.from_mesh(body.data)
before = len(bm.verts)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
log("vertices %d -> %d after joining texture seams; open edges %d" %
    (before, len(bm.verts), sum(1 for e in bm.edges if not e.is_manifold)))

# ------------------------------------------------------------- 1. tail tip and toes
for v in bm.verts:
    x, y, z = M(v.co)
    if z < -.20:                                     # thin toward the tip
        k = 1 - .68 * smooth(-.20, -.385, z) if z > -.385 else .32
        cy = line(TAIL_LINE, z)
        v.co = B((x * k, cy + (y - cy) * k, z))
    elif y < -.146 and abs(x) > .02:                 # draw the toes in, most at their ends
        leg = LEGS["back" if z < .17 else "front"][1 if x > 0 else -1]
        ax, _, az = leg[2]
        dx, dz = x - ax, z - az; r = math.hypot(dx, dz)
        if r > .018:
            k = (.018 + (r - .018) * (1 - .42 * smooth(-.146, -.154, y))) / r
            v.co = B((ax + dx * k, y, az + dz * k))
# The modelled eyes shrink a little, to sit inside the new ones.
for v in bm.verts:
    x, y, z = M(v.co)
    for s in (1, -1):
        c = Vector((s * EYE[0], EYE[1], EYE[2])); d = Vector((x, y, z)) - c
        if d.length < .0222 and x * s > EYE[0] - .004:
            n = c + d * (.90 if d.length < .0206 else .96); v.co = B(n)
bm.to_mesh(body.data); bm.free(); body.data.update()

# ------------------------------------------------------------- 2. skeleton
ad = bpy.data.armatures.new("ChameleonRig"); arm = bpy.data.objects.new("ChameleonRig", ad)
bpy.context.scene.collection.objects.link(arm)
bpy.ops.object.select_all(action='DESELECT'); arm.select_set(True); bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='EDIT')
def bone(name, a, b, parent=None, deform=True):
    e = ad.edit_bones.new(name); e.head = B(a); e.tail = B(b); e.use_deform = deform
    if parent:
        e.parent = ad.edit_bones[parent]; e.use_connect = (e.head - e.parent.tail).length < 1e-6
names = ["Pelvis", "Spine1", "Spine2", "Spine3", "Neck1", "Neck2"]
for i, n in enumerate(names): bone(n, SPINE[i], SPINE[i + 1], names[i - 1] if i else None)
bone("Head", SPINE[6], HEAD_TIP, "Neck2")
TAILS = 18
tail = [(0, line(TAIL_LINE, z), z) for z in (.020 - .405 * (i / TAILS) ** .92 for i in range(TAILS + 1))]
for i in range(TAILS): bone("Tail%02d" % (i + 1), tail[i], tail[i + 1], "Tail%02d" % i if i else "Pelvis")
for s, S in ((1, "L"), (-1, "R")):
    for part, labels, parent in (("back", ("Thigh", "Shin", "Foot"), "Pelvis"),
                                 ("front", ("UpperArm", "Forearm", "Hand"), "Spine3")):
        p = LEGS[part][s]
        for k in range(3):
            bone("%s.%s" % (labels[k], S), p[k], p[k + 1], parent if k == 0 else "%s.%s" % (labels[k - 1], S))
bone("Jaw", (0, -.002, MOUTH_CORNER - .004), (0, .002, .380), "Head", deform=False)
for s, S in ((1, "L"), (-1, "R")):
    c = Vector((s * EYE[0], EYE[1], EYE[2])); d = Vector((s * LOOK.x, LOOK.y, LOOK.z))
    bone("Eye." + S, c, c + d * .03, "Head", deform=False)
bpy.ops.object.mode_set(mode='OBJECT')

# ------------------------------------------------------------- 3. skin
bpy.ops.object.select_all(action='DESELECT'); body.select_set(True); arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.parent_set(type='ARMATURE_AUTO')
for b in ad.bones:
    b.use_deform = True
    if b.name not in body.vertex_groups: body.vertex_groups.new(name=b.name)
G = {g.name: g.index for g in body.vertex_groups}
none = sum(1 for v in body.data.vertices if not any(g.weight > 1e-4 for g in v.groups))
log("bones %d; vertices without a bone after automatic weights: %d" % (len(ad.bones), none))
if none > 50: raise RuntimeError("Automatic weights failed")

bm = bmesh.new(); bm.from_mesh(body.data)
D = bm.verts.layers.deform.verify()
part = bm.verts.layers.int.new("part")               # 1 upper mouth, 2 lower mouth
segs = [(G[b.name], b.head_local.copy(), b.tail_local.copy()) for b in ad.bones if b.name not in ("Jaw", "Eye.L", "Eye.R")]
def nearest(p):
    def dist(s):
        ab = s[2] - s[1]; t = max(0, min(1, (p - s[1]).dot(ab) / ab.length_squared)); return (s[1] + ab * t - p).length
    return min(segs, key=dist)[0]
def is_helmet(y, z):
    if y > .078 and z > .215: return True
    return y > .050 and z > .2585
def smooth_weights(verts, rounds):
    for _ in range(rounds):
        new = {}
        for v in verts:
            acc = {}
            near = [e.other_vert(v) for e in v.link_edges]
            for o, k in [(v, .5)] + [(o, .5 / len(near)) for o in near]:
                for g, w in o[D].items(): acc[g] = acc.get(g, 0) + w * k
            new[v] = acc
        for v, acc in new.items():
            v[D].clear()
            for g, w in acc.items(): v[D][g] = w
for v in bm.verts:
    if not any(w > 1e-4 for w in v[D].values()): v[D][nearest(v.co)] = 1.0
    x, y, z = M(v.co)
    # The skull is rigid. (Not the front toes, which reach as far forward, down at y < -.12.)
    k = 1.0 if is_helmet(y, z) else smooth(.276, .300, z) if y > -.10 else 0.0
    if k > 0:
        for g in list(v[D].keys()): v[D][g] *= 1 - k
        v[D][G["Head"]] = v[D].get(G["Head"], 0) + k
smooth_weights([v for v in bm.verts if M(v.co)[2] > .235 and not is_helmet(*M(v.co)[1:])
                and M(v.co)[1] > -.09 and abs(M(v.co)[0]) < .06 and M(v.co)[2] < .30], 4)

# ------------------------------------------------------------- 4. mouth
# Straighten the lip line onto a flat plane, cut there, then put the shape back.
for v in bm.verts:
    x, y, z = M(v.co); v.co = B((x, y - line(LIPS, z), z))
faces = [f for f in bm.faces if all(M(v.co)[2] > MOUTH_CORNER - .012 and abs(M(v.co)[1]) < .03 for v in f.verts)]
geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
cut = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, 0), plane_no=(0, 0, 1), dist=1e-6)["geom_cut"]
edges = [e for e in cut if isinstance(e, bmesh.types.BMEdge) and all(M(v.co)[2] > MOUTH_CORNER for v in e.verts)]
def chain(es):
    link = {}
    for e in es:
        for v in e.verts: link.setdefault(v, []).append(e)
    ends = [v for v, l in link.items() if len(l) == 1]
    if len(ends) != 2 or any(len(l) > 2 for l in link.values()): raise RuntimeError("The mouth cut isn't one clean line: %d ends" % len(ends))
    out, e, v = [ends[0]], None, ends[0]
    while True:
        nxt = [q for q in link[v] if q is not e]
        if not nxt: return out
        e = nxt[0]; v = e.other_vert(v); out.append(v)
path = chain(edges)
log("mouth cut: %d points, corners at x %.3f and %.3f" % (len(path), M(path[0].co)[0], M(path[-1].co)[0]))
bmesh.ops.split_edges(bm, edges=edges)
bm.verts.ensure_lookup_table()
rim = [e for e in bm.edges if e.is_boundary and all(abs(M(v.co)[1]) < 1e-5 for v in e.verts)]
upper = [e for e in rim if sum(M(v.co)[1] for v in e.link_faces[0].verts) > 0]
lower = [e for e in rim if e not in set(upper)]
body.data.materials.append(None)
uv = bm.loops.layers.uv.active
lips = {}
for kind, es, up in ((1, upper, False), (2, lower, True)):
    vs = chain(es); lips[kind] = vs
    for v in vs[1:-1]: v[part] = kind
    f = bm.faces.new(vs); f.normal_update(); f.material_index = 1; f.smooth = False
    if (f.normal.z > 0) != up: f.normal_flip()
    for l in f.loops: l[uv].uv = (.5, .06)           # the pink strip of the small texture
    bmesh.ops.triangulate(bm, faces=[f])
for v in bm.verts:
    x, y, z = M(v.co)
    if z > MOUTH_CORNER and (v[part] == 2 or (v[part] == 0 and -.10 < y < 0)):
        k = smooth(MOUTH_CORNER, MOUTH_CORNER + .022, z)
        for g in list(v[D].keys()): v[D][g] *= 1 - k
        v[D][G["Jaw"]] = k
for v in bm.verts:
    x, y, z = M(v.co); v.co = B((x, y + line(LIPS, z), z))

# ------------------------------------------------------------- 5. eyes
# Each eyeball is a sphere whose pole is the pupil; the texture runs from the pole outward.
RINGS, AROUND = 14, 24
for s, S in ((1, "L"), (-1, "R")):
    c = B((s * EYE[0], EYE[1], EYE[2])); d = B((s * LOOK.x, LOOK.y, LOOK.z)).normalized()
    a = d.cross(Vector((0, 0, 1))).normalized(); b = d.cross(a)
    def vert(i, j):
        t = math.pi * i / RINGS; p = 2 * math.pi * j / AROUND
        v = bm.verts.new(c + EYE_RADIUS * (d * math.cos(t) + (a * math.cos(p) + b * math.sin(p)) * math.sin(t)))
        v[D][G["Eye." + S]] = 1.0; return v
    top, bottom = vert(0, 0), vert(RINGS, 0)
    grid = [[vert(i, j) for j in range(AROUND)] for i in range(1, RINGS)]
    def face(vs, uvs):
        f = bm.faces.new(vs); f.smooth = True; f.material_index = 1; f.normal_update()
        if f.normal.dot(f.calc_center_median() - c) < 0: f.normal_flip()
        table = dict(zip(vs, uvs))
        for l in f.loops: l[uv].uv = table[l.vert]
    def U(i, j): return (j / AROUND, 1 - .85 * i / RINGS)
    for j in range(AROUND):
        k = (j + 1) % AROUND
        face([top, grid[0][j], grid[0][k]], [U(0, j + .5), U(1, j), U(1, j + 1)])
        face([bottom, grid[-1][k], grid[-1][j]], [U(RINGS, j + .5), U(RINGS - 1, j + 1), U(RINGS - 1, j)])
        for i in range(RINGS - 2):
            face([grid[i][j], grid[i + 1][j], grid[i + 1][k], grid[i][k]], [U(i + 1, j), U(i + 2, j), U(i + 2, j + 1), U(i + 1, j + 1)])

# The feet must belong to the legs alone.
for v in bm.verts:
    x, y, z = M(v.co)
    if y < -.14 and abs(x) > .03 and z > -.05:
        for g in list(v[D].keys()):
            if g in (G["Head"], G["Jaw"], G["Neck1"], G["Neck2"]): raise RuntimeError("A toe is attached to the head")

# At most 4 bones per point, adding up to 1.
for v in bm.verts:
    top4 = sorted(((w, g) for g, w in v[D].items() if w > 1e-3), reverse=True)[:4]
    total = sum(w for w, _ in top4); v[D].clear()
    for w, g in top4: v[D][g] = w / total
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
for f in bm.faces:
    if f.material_index == 0: f.smooth = True
bm.to_mesh(body.data); bm.free(); body.data.update()
log("triangles %d" % len(body.data.polygons))

# ------------------------------------------------------------- textures and materials
for img in bpy.data.images:
    if img.size[0] > TEXTURE_SIZE: img.scale(TEXTURE_SIZE, TEXTURE_SIZE); img.pack()
W, H = 256, 256
px = [0.0] * (W * H * 4)
for j in range(H):
    v = (j + .5) / H
    for i in range(W):
        u = (i + .5) / W
        if v < .13: c = (.42, .13, .14)                              # inside of the mouth
        else:
            deg = min((1 - v) / .85, 1) * 180                        # degrees from the pupil
            if deg < 13: c = (.008, .006, .005)
            elif deg < 18: c = (.78, .56, .20)
            else:
                ring = .5 + .5 * math.cos((deg - 18) / 8.5 * 2 * math.pi)
                spoke = .5 + .5 * math.cos(u * 2 * math.pi * 22 + int((deg - 18) / 8.5) * math.pi)
                k = .55 + .45 * ring * (.55 + .45 * spoke)
                wide = .5 + .5 * math.cos(u * 2 * math.pi * 8)       # a few greenish wedges
                base = (.60, .20, .06) if wide < .78 else (.34, .36, .14)
                c = tuple(q * k for q in base)
        o = (j * W + i) * 4; px[o:o + 4] = (*c, 1.0)
img = bpy.data.images.new("Chameleon_eye_mouth", W, H); img.pixels = px; img.pack()
mat = bpy.data.materials.new("ChameleonEyeMouth"); mat.use_nodes = True
nodes = mat.node_tree.nodes; bsdf = next(n for n in nodes if n.type == 'BSDF_PRINCIPLED')
t = nodes.new('ShaderNodeTexImage'); t.image = img
mat.node_tree.links.new(t.outputs['Color'], bsdf.inputs['Base Color'])
bsdf.inputs['Roughness'].default_value = .35; bsdf.inputs['Metallic'].default_value = 0
body.data.materials[1] = mat

# ------------------------------------------------------------- 6. save
os.makedirs(OUT, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT'); body.select_set(True); arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "Chameleon_rig.blend"), compress=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "Chameleon_rigged.glb"), export_format='GLB', use_selection=True, export_animations=False)
bpy.ops.wm.usd_export(filepath=os.path.join(OUT, "Chameleon_rigged.usdz"), selected_objects_only=True,
                      export_animation=False, export_armatures=True, export_materials=True, generate_preview_surface=True)
log("DONE")

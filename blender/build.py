"""blender -b --factory-startup -P blender/build.py -- drone|boss|blaster
照 art/raw/ref_*.png 建模；輸出 App/Assets3D/<名稱>.usdz 與 blender/<名稱>.png。正面在 RealityKit 是 -Z。"""
import bpy, bmesh, math, sys, os
from mathutils import Vector as V, Matrix
sys.path.insert(0, os.path.expanduser('~/.claude/skills/aaa-prop-from-scratch/scripts'))
from hs_lib import *
what = sys.argv[-1]; root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
bpy.ops.wm.read_factory_settings(use_empty=True); C = bpy.context.scene.collection
c, s = lambda d: math.cos(math.radians(d)), lambda d: math.sin(math.radians(d))

def mat(n, col, rough=.45, metal=0., glow=0., alpha=1.):
    m = bpy.data.materials.new(n); m.use_nodes = True
    b = next(x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED'); k = (*[(v / 255) ** 2.2 for v in col], 1)
    b.inputs['Base Color'].default_value = k; b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metal; b.inputs['Alpha'].default_value = alpha
    if glow: b.inputs['Emission Color'].default_value = k; b.inputs['Emission Strength'].default_value = glow
    return m
CREAM, DARK, BLACK = mat('cream', (226, 224, 216), .42), mat('dark', (74, 78, 86), .5), mat('black', (30, 32, 37), .6)
ORANGE, CYAN = mat('orange', (238, 120, 42), .4), mat('cyan', (70, 225, 255), .3, glow=2.5)
EYE = mat('eye', (255, 70, 200) if what == 'drone' else (255, 150, 40), .15, glow=2.5)
GLASS = mat('glass', (90, 30, 80) if what == 'drone' else (110, 210, 225), .06, alpha=.35); SMOKE = mat('smoke', (52, 14, 44) if what == 'drone' else (60, 24, 6), .1)
I = Matrix()

def ob(bm, m, bevel=None, ang=35): return to_object(bm, 'part', C, m, ang, bevel)
def lathe(prof, M, m, seg=48, bevel=None):
    b = new_bm(); revolve(b, prof, seg, M, step=9); return ob(b, m, bevel)
def ring(Rr, r, M, m, seg=48, arc=TAU): b = new_bm(); torus(b, Rr, r, M, seg, 8, arc); return ob(b, m)
def block(size, M, m, bevel=.002): b = new_bm(); box(b, size, M); return ob(b, m, bevel)
def slab(poly, d, M, m, bevel=.002): b = new_bm(); prism(b, poly, d, M); return ob(b, m, bevel)
def rod(pts, r, m, seg=10): b = new_bm(); tube(b, pts, r, seg); return ob(b, m)

def plate(M, rad, cuts, m, thick=.006, bevel=.0014):
    """橢球殼的一片：cuts=[(法向, 距離)] 保留 n·p < d（單位球座標），再加厚、倒角 → 真的分片接縫"""
    b = new_bm(); bmesh.ops.create_uvsphere(b, u_segments=48, v_segments=32, radius=1, matrix=Matrix.Rotation(math.pi / 2, 4, 'X'))
    for n, d in cuts:
        n = V(n); d = d / n.length; n.normalize()
        bmesh.ops.bisect_plane(b, geom=b.verts[:] + b.edges[:] + b.faces[:], dist=1e-5, plane_co=n * d, plane_no=n, clear_outer=True)
    if not b.faces: b.free(); return
    bmesh.ops.transform(b, matrix=M @ Matrix.Diagonal((*rad, 1)), verts=b.verts)
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=.0006)
    me = bpy.data.meshes.new('plate'); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(me); b.free(); me.materials.append(m)
    o = bpy.data.objects.new('plate', me); C.objects.link(o)
    for p in me.polygons: p.use_smooth = True
    so = o.modifiers.new('s', 'SOLIDIFY'); so.thickness = thick; so.offset = 0
    bv = o.modifiers.new('b', 'BEVEL'); bv.width = bevel; bv.segments = 2; bv.limit_method = 'ANGLE'; bv.angle_limit = math.radians(50); bv.harden_normals = True
    return o

FRONT = R('X', 90)          # 車床的 +Z → -Y（正面）
def eye(M, r):
    lathe([(0, -.3 * r), (r * 1.55, -.3 * r), (r * 1.6, .1 * r), (r * 1.45, .28 * r), (r * 1.2, .3 * r), (r * 1.12, .05 * r), (0, -.05 * r)], M, BLACK)
    ring(r * 1.3, r * .075, M @ T(z=.3 * r), EYE)
    lathe([(r * 1.05, 0), (r * .95, .35 * r), (r * .66, .68 * r), (r * .33, .85 * r), (0, .9 * r)], M, SMOKE)
    lathe([(r * .5, .0), (r * .5, .82 * r), (r * .3, .95 * r), (0, 1.0 * r)], M, EYE, 32)

def rotor(M, r, h, shell=BLACK):
    """環形旋翼：軸向 +Z"""
    lathe([(r, -h), (r * 1.08, -h * .7), (r * 1.08, h * .7), (r, h), (r * .86, h), (r * .82, h * .6), (r * .82, -h * .6), (r * .86, -h), (r, -h)], M, shell, 40)
    ring(r * 1.085, h * .2, M, CYAN, 40)
    lathe([(0, -h * .7), (r * .2, -h * .7), (r * .24, 0), (r * .2, h * .8), (r * .1, h * 1.1), (0, h * 1.1)], M, DARK, 20)
    for i in range(4): block((r * .68, r * .13, h * .5), M @ R('Z', 45 + 90 * i) @ T(x=r * .5) @ R('X', 24), DARK, .0008)

def drone():
    r = .1; S = (r, r, r); up = lambda q: ((1, 0, 0), q)
    lathe([(r * .93 * s(a), -r * .93 * c(a)) for a in range(0, 181, 6)], I, BLACK)
    for sx in (-1, 1):
        for sz in (-1, 1):
            q = [((sx * -1, 0, 0), -.02), ((0, 0, sz * -1), -.03)]
            plate(I, S, [((0, -1, 0), c(33)), ((0, 1, 0), -c(62)), ((0, 0, sz * -1), -.03), ((-sx, 0, sz * .3), -.02)], CREAM)          # 前花瓣
            plate(I, S, [((0, -1, 0), -c(118)), ((sx, 0, 0), c(59)), *q], CREAM)                                                     # 後殼
        plate(I, S, [((-sx, 0, 0), -c(33))], CREAM); plate(I, S, [((sx, 0, 0), c(35)), ((-sx, 0, 0), -c(57)), ((0, -1, 0), c(65))], DARK, .008)  # 側盤
        block((.004, .016, .03), T(sx * .0985, .0, 0), ORANGE)
        ring(r * s(63.5) * 1.015, .0016, T(y=-r * c(63.5) * 1.015) @ FRONT @ R('Z', (0 if sx > 0 else 180) - 25), CYAN, 24, math.radians(50))
    for sz in (-1, 1):
        plate(I, S, [((0, -1, 0), c(35)), ((0, 1, 0), -c(60)), ((0, 0, -sz), -.05), ((1, 0, -sz * .3), -.02), ((-1, 0, -sz * .3), -.02)], DARK, .004)
        plate(I, S, [((0, -1, 0), c(65)), ((0, 1, 0), -c(115)), ((0, 0, -sz), -.05), ((1, 0, 0), c(60)), ((-1, 0, 0), c(60))], DARK, .008)
        block((.022, .012, .004), T(0, -r * c(50), sz * r * s(50)) @ R('X', -sz * 40 if sz > 0 else 40), ORANGE)
        for sx in (-1, 1): rod([(sx * .03, -r * c(a) * 1.02, sz * math.sqrt(max(0, (r * s(a) * 1.03) ** 2 - .03 ** 2))) for a in (40, 46, 52, 58)], .0017, CYAN, 6)
    eye(T(y=-r * .86) @ FRONT, .031)
    for sx in (-1, 1):
        for sz in (-1, 1):
            d = V((sx, 0, sz)).normalized()
            for y, k in ((-.045, 1), (.05, .92)):
                a = d * .076 + V((0, y, 0)); e = d * .16 * k + V((0, y * 1.35, 0)); q = (e - a).normalized().to_track_quat('Z', 'Y').to_matrix().to_4x4()
                lathe([(0, 0), (.02, 0), (.021, .008), (.016, .015), (.009, .018), (0, .018)], Matrix.Translation(a) @ q, BLACK, 24)
                block((.011, .014, (e - a).length), Matrix.Translation((a + e) / 2) @ q, DARK)
                rotor(Matrix.Translation(e) @ FRONT, .032 * k, .0055)

def boss():
    def ell(M, rad, cuts, m, t=.008): return plate(M, rad, cuts, m, t, .002)
    def core(M, rad, m=BLACK, k=.93): lathe([(s(a) * k, -c(a) * k) for a in range(0, 181, 9)], M @ Matrix.Diagonal((*rad, 1)), m, 36)
    CH = T(z=.06); cr = (.13, .095, .115); core(CH, cr)
    for sx in (-1, 1):                                                                                 # 胸甲
        ell(CH, cr, [((-sx, 0, 0), -.03), ((0, 1, 0), -.03), ((0, 0, -1), .35), ((0, 0, 1), .55)], CREAM)
        ell(CH, cr, [((-sx, 0, 0), -.03), ((0, -1, 0), -.03), ((0, 0, -1), .5), ((0, 0, 1), .8)], CREAM)
        ell(CH, cr, [((-sx, 0, 0), -.32), ((0, 1, 0), -.03), ((0, 0, 1), -.4)], DARK)
        rod([(sx * .035, -.0945, .035), (sx * .06, -.0885, .05), (sx * .095, -.069, .055)], .0028, CYAN, 6)
        lathe([(0, 0), (.022, 0), (.024, .008), (.018, .014), (.012, .01), (0, .01)], T(sx * .072, -.075, .0) @ R('Z', sx * 28) @ FRONT, ORANGE, 28)
        block((.03, .012, .008), T(sx * .05, -.078, .118) @ R('X', 35) @ R('Y', sx * 18), ORANGE)
    for i in range(4): block((.085 - i * .008, .07, .017), T(0, -.03 + i * .004, -.032 - i * .02), DARK, .004)   # 腹節
    for sx in (-1, 1): rod([(sx * .046, -.062, -.03), (sx * .04, -.055, -.095)], .0026, CYAN, 6)
    slab([(-.075, .025), (.075, .025), (.055, -.02), (.024, -.062), (-.024, -.062), (-.055, -.02)], .085, T(0, -.012, -.125), CREAM, .007)
    block((.034, .012, .016), T(0, -.055, -.112), ORANGE); block((.026, .012, .03), T(0, -.055, -.16), DARK, .004)
    for sx in (-1, 1):
        core(T(sx * .075, 0, -.135) @ R('Y', -sx * 25), (.04, .05, .06)); ell(T(sx * .078, 0, -.137) @ R('Y', -sx * 25), (.044, .054, .062), [((0, 0, -1), .75), ((-sx, 0, 0), .35)], CREAM)
        lathe([(0, 0), (.026, 0), (.03, -.02), (.02, -.03), (0, -.03)], T(sx * .1, 0, -.185), DARK, 28); lathe([(0, 0), (.016, 0), (0, -.004)], T(sx * .1, 0, -.214), CYAN, 24)
    H = T(0, -.035, .175); hr = (.062, .062, .058); core(H, hr)                                        # 頭
    ell(H, hr, [((0, -1, 0), .72), ((0, 0, -1), -.12), ((1, 0, 0), .42), ((-1, 0, 0), .42)], DARK, .01)
    for sx in (-1, 1): ell(H, hr, [((0, -1, 0), .74), ((-sx, 0, 0), -.45)], CREAM); block((.008, .026, .022), T(sx * .061, -.045, .178), ORANGE)
    ell(H, hr, [((0, -1, 0), .74), ((0, 0, 1), -.2), ((1, 0, 0), .42), ((-1, 0, 0), .42)], CREAM)
    eye(T(0, -.083, .175) @ FRONT, .026); ring(.075, .013, T(0, -.02, .128) @ Matrix.Diagonal((1.1, 1, 1, 1)), DARK)
    for sx in (-1, 1):                                                                                 # 肩、臂、旋翼
        P = T(sx * .165, 0, .13) @ R('Y', sx * 22); core(P @ T(z=-.02), (.05, .055, .05), DARK)
        for i in range(3):
            q = (.074 + i * .004, .082 + i * .003, .07); Q = P @ T(sx * i * .019, 0, -i * .024)
            ell(Q, q, [((0, 0, -1), -.12), ((-sx, 0, 0), .55), ((0, -1, 0), .82), ((0, 1, 0), .82)], CREAM, .009)
        for y in (-1, 1): rod([(P @ V((sx * .078 * c(a) * .98, y * .066, .076 * s(a)))) for a in range(5, 126, 12)], .0075, DARK)
        block((.034, .05, .007), P @ T(sx * .055, 0, .052) @ R('Y', sx * 42), ORANGE)
        rod([(sx * .17, 0, .1), (sx * .185, -.005, -.0)], .021, BLACK, 16)
        lathe([(.024, 0), (.032, .006), (.034, .05), (.028, .06), (0, .06)], T(sx * .182, -.003, .015), CREAM, 28)
        lathe([(0, -.032), (.022, -.032), (.025, -.026), (.025, .026), (.022, .032), (0, .032)], T(sx * .187, -.005, -.005) @ R('Y', 90), ORANGE, 28)
        F = T(sx * .19, -.03, -.055) @ R('X', -28); lathe([(0, -.05), (.03, -.05), (.036, -.04), (.041, .0), (.034, .036), (.024, .042), (0, .042)], F, CREAM, 32)
        lathe([(.0385, -.044), (.042, -.038), (.043, -.02), (.041, -.018)], F, ORANGE, 32); block((.012, .02, .04), F @ T(sx * .037, 0, .005), DARK); block((.004, .006, .018), F @ T(sx * .044, 0, .008), CYAN, .001)
        rod([F @ V((0, 0, -.045)), (sx * .185, -.062, -.13)], .01, DARK); rotor(T(sx * .185, -.062, -.14), .054, .014, CREAM); block((.03, .008, .012), T(sx * .185, -.122, -.14), ORANGE)
        rod([(sx * .09, .06, .0), (sx * .16, .11, -.01), (sx * .205, .115, -.012)], .011, DARK); rotor(T(sx * .25, .115, -.015), .05, .013, CREAM)
    block((.13, .055, .11), T(0, .098, .075), CREAM, .012); [block((.03, .012, .05), T(sx * .035, .127, .08), BLACK, .003) for sx in (-1, 1)]; block((.018, .012, .05), T(0, .127, .08), ORANGE, .003)

def blaster():
    P = lambda pts: [((x - 350) / 2200, (330 - y) / 2200) for x, y in pts]
    X = lambda x, y, z=0: T((x - 350) / 2200, z, (330 - y) / 2200); AX = R('Y', -90)                   # 車床 +Z → -X（槍口）
    slab(P([(150, 232), (590, 232), (628, 262), (628, 350), (590, 372), (350, 440), (180, 440), (135, 400), (135, 262)]), .036, I, DARK, .003)
    for sy in (-1, 1):
        o = T(y=sy * .021)
        slab(P([(192, 226), (235, 226), (262, 250), (470, 250), (490, 256), (585, 256), (606, 278), (606, 344), (590, 362), (520, 362), (505, 350), (452, 350), (440, 338), (440, 300), (385, 292), (205, 292), (180, 262)]), .012, o, CREAM, .0025)
        slab(P([(205, 336), (358, 336), (376, 346), (442, 346), (426, 382), (404, 432), (375, 426), (345, 384), (252, 384), (214, 440), (165, 438), (140, 418), (140, 372), (190, 372)]), .012, o, CREAM, .0025)
        slab(P([(355, 294), (450, 294), (452, 322), (436, 344), (376, 344), (355, 330)]), .012, T(y=sy * .0245), DARK, .002)
        for x, y, w, h in ((312, 320, 112, 13), (293, 391, 64, 9), (395, 320, 9, 32), (460, 251, 48, 7), (479, 372, 7, 22), (497, 372, 7, 22)): block((w / 2200, .004, h / 2200), X(x, y, sy * (.031 if x == 395 else .0275 if x == 460 else .0195)), CYAN, .0012)
        for x0, y0, n in ((215, 283, 5), (225, 353, 3), (490, 294, 6)):
            for i in range(n): block((.0025, .002, .011), X(x0 + i * 13, y0, sy * .0272) @ R('Y', 25), BLACK, .0005)
        for x, y in ((218, 243), (207, 412), (592, 340)): b = new_bm(); hex_bolt(b, X(x, y, sy * .027) @ R('X', -90 * sy), .0024, .0015); ob(b, DARK)
        slab(P([(530, 436), (560, 430), (572, 450), (572, 482), (612, 530), (610, 560), (590, 585), (568, 576), (578, 548), (548, 500), (548, 470), (528, 456)]), .005, T(y=sy * .0165), ORANGE, .0018)
    slab(P([(440, 360), (598, 360), (582, 400), (584, 440), (622, 560), (604, 592), (560, 622), (512, 620), (504, 600), (516, 560), (482, 500), (490, 476), (430, 484), (392, 478), (362, 436), (404, 436), (420, 460), (482, 458), (492, 400), (440, 392)]), .03, I, DARK, .005)
    slab(P([(448, 400), (486, 400), (480, 426), (490, 458), (450, 458), (458, 430)]), .012, I, ORANGE, .002); slab(P([(200, 440), (252, 392), (345, 392), (372, 430), (350, 446)]), .032, I, DARK, .004)
    lathe([(0, 0), (.024, 0), (.0285, .004), (.0285, .02), (.025, .0245), (.0205, .0245), (.0195, .012), (0, .012)], X(152, 318) @ AX, ORANGE, 48); lathe([(.0195, .012), (.016, .02), (.009, .0245), (0, .0255)], X(152, 318) @ AX, CYAN, 40)
    for i in range(12): block((.012, .004, .002), X(128, 318) @ R('X', i * 30) @ T(z=.0287), ORANGE, .0006)
    lathe([(0, 0), (.011, 0), (.012, .003), (.012, .012), (.008, .013), (.007, .008), (0, .008)], X(146, 404) @ AX, BLACK, 28)
    lathe([(0, 0), (.0135, 0), (.0135, .19), (0, .19)], X(552, 202) @ AX, GLASS, 32); lathe([(0, .004), (.005, .004), (.005, .186), (0, .186)], X(552, 202) @ AX, CYAN, 20)
    for x, w in ((206, 56), (490, 66)):
        lathe([(.0145, -w / 4400), (.0185, -w / 4400 + .002), (.0185, w / 4400 - .002), (.0145, w / 4400), (.0145, -w / 4400)], X(x, 202) @ AX, DARK, 36)
        block((w / 2200 * .8, .022, .03), X(x, 236), DARK, .003); [block((.013, .004, .012), X(x, 160, y), DARK, .001) for y in (-.007, .007)]
    for i in range(7): ring(.0095, .0008, X(290 + i * 24, 202) @ AX, CYAN, 24)
    block((.016, .03, .034), X(622, 300), DARK, .004); block((.004, .02, .016), X(641, 300), BLACK, .002); block((.02, .042, .012), X(538, 370), ORANGE, .003)

{'drone': drone, 'boss': boss, 'blaster': blaster}[what]()
turn = R('Z', -90 if what == 'blaster' else 180); dg = bpy.context.evaluated_depsgraph_get(); groups = {}
for o in [o for o in C.objects if o.type == 'MESH']:
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg); me.transform(turn @ o.matrix_world); groups.setdefault(o.data.materials[0].name, []).append(me)
for o in list(C.objects): bpy.data.objects.remove(o)
tris = 0
for k, ms in groups.items():                          # 每種材質併成一個物件，手機繪製次數少
    os_ = [bpy.data.objects.new(k, m) for m in ms]; [C.objects.link(o) for o in os_]
    bpy.ops.object.select_all(action='DESELECT'); [o.select_set(True) for o in os_]; bpy.context.view_layer.objects.active = os_[0]
    if len(os_) > 1: bpy.ops.object.join()
    j = bpy.context.view_layer.objects.active; j.name = k; j.data.calc_loop_triangles(); tris += len(j.data.loop_triangles)
pts = [v.co for o in C.objects for v in o.data.vertices]; lo = [min(p[i] for p in pts) for i in range(3)]; hi = [max(p[i] for p in pts) for i in range(3)]
print('BUILT', what, 'tris', tris, 'size', [round(h - l, 3) for h, l in zip(hi, lo)], 'parts', len(C.objects))
bpy.ops.wm.usd_export(filepath=f'{root}/App/Assets3D/{what}.usdz', export_materials=True, generate_preview_surface=True, convert_orientation=True, export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y', export_lights=False, export_cameras=False, export_uvmaps=False)
# 檢查圖
sc = bpy.context.scene; w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[0].default_value = (.62, .64, .68, 1)
def area(p, e, z): l = bpy.data.lights.new('l', 'AREA'); l.energy = e; l.size = z; o = bpy.data.objects.new('l', l); o.location = p; o.rotation_euler = (-V(p)).to_track_quat('-Z', 'Y').to_euler(); C.objects.link(o)
area((1.2, 1.5, 1.6), 22, 1); area((-1.6, .6, .5), 9, 1.4)
cd = bpy.data.cameras.new('c'); cam = bpy.data.objects.new('c', cd); C.objects.link(cam); sc.camera = cam; cd.lens = 70; mid = V([(a + b) / 2 for a, b in zip(lo, hi)]); size = max(h - l for h, l in zip(hi, lo))
try: sc.render.engine = 'BLENDER_EEVEE'
except TypeError: sc.render.engine = 'BLENDER_EEVEE_NEXT'
sc.render.resolution_x = 700; sc.render.resolution_y = 600; sc.view_settings.view_transform = 'Standard'
dirs = {'a': (0, 1, .05), 'b': (.8, 1, .35), 'c': (1, .02, .02) if what != 'blaster' else (.35, -1, .45)}
if what == 'blaster': dirs['a'] = (-1, .001, .0)
for k, d in dirs.items():
    cam.location = mid + V(d).normalized() * size * 2.7; cam.rotation_euler = (mid - cam.location).to_track_quat('-Z', 'Y').to_euler(); sc.render.filepath = f'{root}/blender/{what}_{k}.png'; bpy.ops.render.render(write_still=True)

"""lion_v2 step 2: the animation clips.

  blender --background --python build/02_anim.py -- <master.blend> [review dir] [clip,clip,...]

Every clip is a small function of time that returns pose parameters (trunk, spine, neck, head and a
world target for each paw). The legs are solved by IK onto those targets and the result is baked to
plain bone keys at 30 fps, one Action and one NLA track per clip, so the export needs no constraints.
The tail, jaw, face, eyes and ears are left alone: the game drives those.

Lion axes in the file: +X forward, +Y left, +Z up. 1 unit is 4.8 cm in the game (U2M).
Angles in the parameters are degrees: pitch + = nose up, yaw + = to the left, roll + = left side up.
"""
import bpy, sys, os, math, json
from mathutils import Vector, Matrix, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *

argv = sys.argv[sys.argv.index("--") + 1:]
BLEND = argv[0]
REVIEW = argv[1] if len(argv) > 1 and argv[1] != "-" else None
ONLY = argv[2].split(",") if len(argv) > 2 else None
FPS = 30
U2M = 3.3 / 75.54056 * 1.1   # the game scales the longest side to 3.3 m, then the whole rig by 1.1

bpy.ops.wm.open_mainfile(filepath=os.path.abspath(BLEND))
scene = bpy.context.scene
scene.render.fps = FPS
arm = bpy.data.objects[ARM]
bones = arm.data.bones
ORDER = [b.name for b in bones]
PARENT = {b.name: (b.parent.name if b.parent else None) for b in bones}
R = {b.name: b.matrix_local.copy() for b in bones}
R3 = {n: R[n].to_3x3() for n in ORDER}
REL = {n: (R[PARENT[n]].inverted() @ R[n] if PARENT[n] else R[n].copy()) for n in ORDER}
I4 = Matrix.Identity(4)

P_ = "Bip01-"
TRUNK, PELVIS, SPINE, CHEST, NECK, NECK1, HEAD = "Bip01", P_ + "Pelvis", P_ + "Spine", P_ + "Spine1", P_ + "Neck", P_ + "Neck1", P_ + "Head"
FRONT = {"LF": [P_ + "L-UpperArm", P_ + "L-Forearm", P_ + "L-Hand", P_ + "L-Finger0"], "RF": [P_ + "R-UpperArm", P_ + "R-Forearm", P_ + "R-Hand", P_ + "R-Finger0"]}
HIND = {"LH": [P_ + "L-Thigh", P_ + "L-Calf", P_ + "L-HorseLink", P_ + "L-Foot"], "RH": [P_ + "R-Thigh", P_ + "R-Calf", P_ + "R-HorseLink", P_ + "R-Foot"]}
LEGS = ("LF", "RF", "LH", "RH")
# neutral stance: where the ball of each paw stands (the bind pose is caught mid-stride, so not from it)
NEUT = {"LF": Vector((14.6, 2.5, 1.46)), "RF": Vector((14.6, -2.5, 1.46)), "LH": Vector((-9.6, 3.9, 2.09)), "RH": Vector((-9.6, -3.9, 2.09))}
OFF_F, OFF_H = math.radians(-8), math.radians(-25)   # rest angle of the metacarpus / metatarsus against the leg line
KEYED = [TRUNK, PELVIS, SPINE, CHEST, NECK, NECK1, HEAD] + [b for l in list(FRONT.values()) + list(HIND.values()) for b in l]
LOC_KEYED = [TRUNK, FRONT["LF"][0], FRONT["RF"][0]]

def rot(pitch=0.0, yaw=0.0, roll=0.0):
    """degrees -> rotation in lion space"""
    return (Matrix.Rotation(math.radians(yaw), 3, 'Z') @ Matrix.Rotation(math.radians(-pitch), 3, 'Y') @ Matrix.Rotation(math.radians(roll), 3, 'X'))

def delta(n, D):
    """bone basis that turns bone n by D, D given in lion space"""
    return (R3[n].inverted() @ D @ R3[n]).to_4x4()

def ry(a): return Matrix.Rotation(a, 3, 'Y')

class Solver:
    def __init__(self): self.max_err = 0.0; self.max_slide = 0.0

    def aim(self, n, W0, child, direction):
        a_local = REL[child].translation.normalized()
        W0r = W0.to_3x3()
        cur = W0r @ a_local
        q = cur.rotation_difference(Vector(direction).normalized())
        return (W0r.inverted() @ (q.to_matrix() @ W0r)).to_4x4()

    def two_bone(self, S, T, l1, l2, pole):
        d = T - S; D = d.length
        D = max(abs(l1 - l2) + 1e-3, min(l1 + l2 - 1e-3, D))
        u = d.normalized()
        a = math.acos(max(-1, min(1, (l1 * l1 + D * D - l2 * l2) / (2 * l1 * D))))
        p = pole - u * pole.dot(u)
        p = p.normalized() if p.length > 1e-6 else Vector((0, 0, 1))
        return S + l1 * (math.cos(a) * u + math.sin(a) * p)

    def meta_dir(self, top, ball, off, k, flex):
        leg = top - ball
        a = off + k * math.atan2(leg.x, leg.z) + flex
        return Vector((math.sin(a), leg.y / max(1e-6, leg.length), math.cos(a))).normalized()

    def solve(self, P):
        g = lambda k: P.get(k, 0.0)
        basis = {}
        T = Matrix.Translation(R3[TRUNK].inverted() @ Vector((g("dx"), g("dy"), g("dz"))))
        basis[TRUNK] = T @ delta(TRUNK, rot(g("pitch"), g("yaw"), g("roll")))
        pel = rot(g("pel"), g("pel_y"), g("pel_r"))
        basis[PELVIS] = delta(PELVIS, pel)
        basis[SPINE] = delta(SPINE, pel.inverted() @ rot(g("sp_p"), g("sp_y"), g("sp_r")))
        basis[CHEST] = delta(CHEST, rot(g("ch_p"), g("ch_y"), g("ch_r")))
        basis[NECK] = delta(NECK, rot(g("nk_p") * 0.55, g("nk_y") * 0.5, g("nk_r") * 0.5))
        basis[NECK1] = delta(NECK1, rot(g("nk_p") * 0.45, g("nk_y") * 0.5, g("nk_r") * 0.5))
        basis[HEAD] = delta(HEAD, rot(g("hd_p"), g("hd_y"), g("hd_r")))
        W = {}
        for n in ORDER:
            p = PARENT[n]
            W[n] = ((W[p] @ REL[n]) if p else R[n].copy()) @ basis.get(n, I4)
        for leg in LEGS:
            front = leg in FRONT
            ua, fa, hand, fin = (FRONT if front else HIND)[leg]
            B = NEUT[leg] + Vector((g(leg + "_x"), g(leg + "_y"), g(leg + "_z")))
            l1, l2, l3 = REL[fa].translation.length, REL[hand].translation.length, REL[fin].translation.length
            W0 = W[PARENT[ua]] @ REL[ua]
            S0 = W0.translation.copy()
            S = S0 + Vector((g(leg + "_sx"), 0, g(leg + "_sz"))) if front else S0
            m = self.meta_dir(S, B, OFF_F if front else OFF_H, 0.7 if front else 0.5, math.radians(g(leg + "_flex")))
            Wr = B + l3 * m
            over = (Wr - S).length - (l1 + l2) * 0.995
            if over > 0:
                if front:   # the shoulder blade slides on the ribs to give the reach
                    sl = min(over, 4.0); S = S + (Wr - S).normalized() * sl; over -= sl
                    self.max_slide = max(self.max_slide, sl)
                if over > 0:
                    pull = (S - Wr).normalized() * over; Wr = Wr + pull; B = B + pull
                    self.max_err = max(self.max_err, over)
            side = 1 if leg[0] == "L" else -1
            pole = Vector((-1, 0.05 * side, 0.1)) if front else Vector((1, 0.12 * side, 0.1))
            E = self.two_bone(S, Wr, l1, l2, pole)
            loc = Matrix.Translation(W0.to_3x3().inverted() @ (S - S0))
            W0 = W0 @ loc
            b = self.aim(ua, W0, fa, E - S); basis[ua] = loc @ b; W[ua] = W0 @ b
            W0 = W[ua] @ REL[fa]; b = self.aim(fa, W0, hand, Wr - E); basis[fa] = b; W[fa] = W0 @ b
            W0 = W[fa] @ REL[hand]; b = self.aim(hand, W0, fin, B - Wr); basis[hand] = b; W[hand] = W0 @ b
            W0 = W[hand] @ REL[fin]
            want = ry(math.radians(g(leg + "_paw"))) @ rot(0, g(leg + "_pyaw"), 0) @ R3[fin]
            b = (W0.to_3x3().inverted() @ want).to_4x4(); basis[fin] = b; W[fin] = W0 @ b
        return basis

# ---------------------------------------------------------------------------------- helpers for clips
def smooth(x): x = max(0.0, min(1.0, x)); return x * x * (3 - 2 * x)
def frac(x): return x - math.floor(x)
def S(p, ph=0.0, n=1): return math.sin(2 * math.pi * (n * p - ph))
def Cc(p, ph=0.0, n=1): return math.cos(2 * math.pi * (n * p - ph))

def mirror(P):
    out = {}
    for k, v in P.items():
        leg = k[:2] if k[:2] in LEGS else None
        if leg:
            k2 = ("R" if leg[0] == "L" else "L") + k[1:]
            out[k2] = -v if k.endswith(("_y", "_pyaw")) else v
        else:
            out[k] = -v if k.endswith(("_y", "_r")) or k in ("dy", "yaw", "roll") else v
    return out

def keys(*ks):
    """keys((t, {params}), ...) -> f(t): each parameter eases between the keys that name it"""
    names = sorted({k for _, d in ks for k in d})
    tracks = {n: [(t, d[n]) for t, d in ks if n in d] for n in names}
    def f(t):
        out = {}
        for n, tr in tracks.items():
            if t <= tr[0][0]: out[n] = tr[0][1]; continue
            if t >= tr[-1][0]: out[n] = tr[-1][1]; continue
            for (t0, v0), (t1, v1) in zip(tr, tr[1:]):
                if t <= t1: out[n] = v0 + (v1 - v0) * smooth((t - t0) / (t1 - t0)); break
        return out
    return f

def add(*ds):
    out = {}
    for d in ds:
        for k, v in d.items(): out[k] = out.get(k, 0.0) + v
    return out

def gait(p, offs, duty, A, lift, flex, neutral=None, heel=1.0):
    """paw targets for a stride: phase p in 0..1, offs per leg, stance fraction duty, half stance travel A"""
    out = {}
    for leg in LEGS:
        front = leg in FRONT
        a = A[0 if front else 1]; h = lift[0 if front else 1]; fx = flex[0 if front else 1]
        nx = (neutral or {}).get(leg, 0.0)
        q = frac(p - offs[leg])
        if q < duty:
            u = q / duty
            x = a * (1 - 2 * u)
            ho = smooth((u - 0.78) / 0.22) * heel        # the heel comes off before the paw leaves
            z = ho * 1.1; pw = ho * 32; fl = ho * 12 + (1 - smooth(u / 0.15)) * -4
        else:
            s = (q - duty) / (1 - duty)
            v = -2 * a / duty * (1 - duty)                 # ground speed, in swing-phase units
            h00, h10, h01, h11 = 2 * s**3 - 3 * s**2 + 1, s**3 - 2 * s**2 + s, -2 * s**3 + 3 * s**2, s**3 - s**2
            x = h00 * -a + h10 * v + h01 * a + h11 * v
            bump = math.sin(math.pi * s ** 0.85)
            z = 1.1 * heel * (1 - smooth(s / 0.25)) + h * bump
            fl = 12 * heel * (1 - smooth(s / 0.3)) + fx * math.sin(math.pi * s ** 0.7) - 4 * smooth((s - 0.85) / 0.15)
            pw = 32 * heel * (1 - smooth(s / 0.5)) + (38 if front else 26) * math.sin(math.pi * min(1.0, s / 0.75)) * (1 if s < 0.75 else 0) - 14 * math.sin(math.pi * smooth((s - 0.7) / 0.3))
        out[leg + "_x"] = nx + x; out[leg + "_z"] = z; out[leg + "_flex"] = fl; out[leg + "_paw"] = pw
    return out

# ---------------------------------------------------------------------------------- the clips
CLIPS = {}
def clip(name, length, loop, stride=0.0):
    def deco(fn): CLIPS[name] = {"fn": fn, "len": length, "loop": loop, "stride": stride}; return fn
    return deco

@clip("idle", 4.0, True)
def idle(t):
    p = t / 4.0
    return {"dz": -0.6 + 0.07 * S(p, 0, 2), "dy": 0.22 * S(p), "roll": 0.5 * S(p, 0.1), "ch_p": 0.7 * S(p, 0.05, 2),
            "nk_p": -1.0 + 0.8 * S(p, 0.2, 2), "hd_p": 0.5 * S(p, 0.3, 2), "sp_y": 0.5 * S(p, 0.3)}

WALK_OFF = {"LH": 0.0, "LF": 0.25, "RH": 0.5, "RF": 0.75}
WALK_STRIDE = 33.0
@clip("walk", 32 / 30, True, WALK_STRIDE)
def walk(t):
    p = t / (32 / 30); duty = 0.62; a = WALK_STRIDE * duty / 2
    P = gait(p, WALK_OFF, duty, (a, a), (3.0, 2.3), (48, 30))
    P.update({"dz": -1.5 + 0.28 * Cc(p, 0.06, 2), "dy": 0.45 * S(p, 0.42), "yaw": 1.6 * S(p, 0.30), "roll": 1.3 * S(p, 0.45),
              "sp_y": 2.2 * S(p, 0.05), "ch_y": -3.0 * S(p, 0.05), "pel_r": 2.0 * S(p, 0.25), "ch_r": -1.4 * S(p, 0.0),
              "pitch": 0.5 * Cc(p, 0.1, 2), "nk_p": -3.0 + 1.6 * Cc(p, 0.18, 2), "hd_p": 1.5 - 1.0 * Cc(p, 0.2, 2), "nk_y": 1.2 * S(p, 0.05)})
    for leg in ("LF", "RF"):   # the shoulder blade rides up while that leg carries the weight
        q = frac(p - WALK_OFF[leg]); P[leg + "_sz"] = 0.9 * math.sin(math.pi * min(1.0, q / duty)) if q < duty else -0.3
    return P

STALK_STRIDE = 27.0
@clip("stalk", 44 / 30, True, STALK_STRIDE)
def stalk(t):
    p = t / (44 / 30); duty = 0.70; a = STALK_STRIDE * duty / 2
    P = gait(p, WALK_OFF, duty, (a, a), (2.0, 1.7), (62, 34), heel=0.7)
    P.update({"dz": -5.2 + 0.12 * Cc(p, 0.06, 2), "dy": 0.6 * S(p, 0.42), "pitch": -2.5, "yaw": 1.2 * S(p, 0.30), "roll": 1.0 * S(p, 0.45),
              "sp_y": 2.6 * S(p, 0.05), "ch_y": -3.4 * S(p, 0.05), "pel_r": 2.4 * S(p, 0.25),
              "nk_p": -17.0 + 0.8 * Cc(p, 0.18, 2), "hd_p": 17.0, "nk_y": 0.8 * S(p, 0.05)})
    for leg in ("LF", "RF"):   # shoulder blades pumping above the back: the big-cat prowl
        q = frac(p - WALK_OFF[leg]); P[leg + "_sz"] = (0.8 + 2.4 * math.sin(math.pi * min(1.0, q / duty))) if q < duty else 0.2
    return P

GALLOP_OFF = {"LH": 0.0, "RH": 0.09, "RF": 0.48, "LF": 0.58}
GALLOP_STRIDE = 76.0
@clip("gallop", 20 / 30, True, GALLOP_STRIDE)
def gallop(t):
    p = t / (20 / 30); duty = 0.25; a = GALLOP_STRIDE * duty / 2
    P = gait(p, GALLOP_OFF, duty, (a, a), (5.5, 5.0), (72, 44), neutral={"LF": 2.5, "RF": 2.5, "LH": 4.0, "RH": 4.0}, heel=1.2)
    f = Cc(p, 0.90)   # +1 gathered (back arched, hind legs coming under), -1 stretched out
    P.update({"dz": -1.6 + 1.5 * Cc(p, 0.38, 2), "pitch": 4.5 * S(p, 0.02), "ch_p": -9.0 * f - 2, "pel": 9.0 * f, "sp_p": -3.0 * f,
              "nk_p": 4.0 * f - 4.5 * S(p, 0.02) - 6, "hd_p": 5.0 + 3.0 * f, "roll": 1.2 * S(p, 0.3), "dy": 0.3 * S(p, 0.2)})
    return P

@clip("crouch", 1.2, True)
def crouch(t):
    p = t / 1.2
    P = {"dz": -7.2 + 0.1 * S(p, 0, 2), "pitch": -6.5, "dx": -1.0, "pel_r": 3.2 * S(p, 0, 4), "pel_y": 2.2 * S(p, 0.1, 4), "dy": 0.35 * S(p, 0.05, 4),
         "nk_p": -9.0, "hd_p": 15.0, "ch_p": 1.0 * S(p, 0, 2)}
    for leg in ("LF", "RF"): P[leg + "_x"] = 2.5; P[leg + "_sz"] = 2.6
    P["LF_x"] = 4.5   # one paw ahead: ready to go
    for leg in ("LH", "RH"): P[leg + "_x"] = 2.0
    return P

@clip("roar", 2.8, False)
def roar(t):
    f = keys((0, {"dx": 0, "dz": -0.6, "pitch": 0, "nk_p": -1, "hd_p": 0, "ch_p": 0, "LF_x": 0, "LF_z": 0, "LF_flex": 0, "LF_paw": 0}),
             (0.28, {"dx": -1.6, "dz": -2.0, "pitch": -1.5, "nk_p": -14, "hd_p": -6, "ch_p": -3, "LF_x": 0, "LF_z": 0}),
             (0.40, {"LF_x": 2.0, "LF_z": 2.4, "LF_flex": 30, "LF_paw": 20}),
             (0.58, {"dx": 2.4, "dz": -0.9, "pitch": 4.0, "nk_p": 9, "hd_p": 5, "ch_p": 4, "LF_x": 4.5, "LF_z": 0, "LF_flex": 0, "LF_paw": 0}),
             (1.9, {"dx": 2.9, "dz": -0.6, "pitch": 5.0, "nk_p": 13, "hd_p": 8, "ch_p": 5}),
             (2.35, {"dx": 1.0, "dz": -0.8, "pitch": 1.0, "nk_p": 4, "hd_p": 2, "ch_p": 0, "LF_x": 4.5, "LF_z": 0, "LF_flex": 0, "LF_paw": 0}),
             (2.55, {"LF_x": 2.2, "LF_z": 2.0, "LF_flex": 25, "LF_paw": 15}),
             (2.8, {"dx": 0, "dz": -0.6, "pitch": 0, "nk_p": -1, "hd_p": 0, "LF_x": 0, "LF_z": 0, "LF_flex": 0, "LF_paw": 0}))
    P = f(t)
    k = smooth((t - 0.5) / 0.15) * (1 - smooth((t - 1.95) / 0.3))   # the whole body shakes with it
    return add(P, {"roll": 0.5 * k * math.sin(t * 71), "hd_r": 1.6 * k * math.sin(t * 63), "hd_y": 1.2 * k * math.sin(t * 47), "ch_p": 0.6 * k * math.sin(t * 55)})

def _swipe(t):
    f = keys((0, {"dx": 0, "dy": 0, "dz": -0.6, "pitch": 0, "ch_y": 0, "ch_r": 0, "nk_y": 0, "nk_p": -1, "hd_r": 0, "hd_p": 0,
                  "RF_x": 0, "RF_y": 0, "RF_z": 0, "RF_flex": 0, "RF_paw": 0, "RF_pyaw": 0, "RF_sz": 0}),
             (0.20, {"dx": -1.8, "dy": 1.4, "dz": -1.6, "pitch": 3, "ch_y": -9, "ch_r": -4, "nk_y": 6, "nk_p": -6, "hd_r": -6,
                     "RF_x": -2.0, "RF_y": -3.5, "RF_z": 9.0, "RF_flex": 55, "RF_paw": 25, "RF_sz": 1.5}),
             (0.31, {"dx": 2.6, "dy": 0.8, "dz": -1.2, "pitch": 5, "ch_y": 12, "ch_r": 6, "nk_y": -10, "nk_p": -4, "hd_r": 10, "hd_p": 4,
                     "RF_x": 12.5, "RF_y": 1.0, "RF_z": 12.0, "RF_flex": -10, "RF_paw": -50, "RF_pyaw": 25, "RF_sz": 2.0}),
             (0.42, {"dx": 3.0, "dy": 0.5, "pitch": 2, "ch_y": 20, "ch_r": 8, "nk_y": -14, "hd_r": 12,
                     "RF_x": 9.0, "RF_y": 6.5, "RF_z": 4.5, "RF_flex": 20, "RF_paw": 10, "RF_pyaw": 40}),
             (0.66, {"dx": 1.0, "dy": 0.2, "dz": -1.0, "pitch": 0, "ch_y": 6, "ch_r": 2, "nk_y": -4, "hd_r": 3, "hd_p": 0,
                     "RF_x": 3.0, "RF_y": 1.5, "RF_z": 3.0, "RF_flex": 35, "RF_paw": 20, "RF_pyaw": 10, "RF_sz": 0.5}),
             (0.9, {"dx": 0, "dy": 0, "dz": -0.6, "pitch": 0, "ch_y": 0, "ch_r": 0, "nk_y": 0, "nk_p": -1, "hd_r": 0,
                    "RF_x": 0, "RF_y": 0, "RF_z": 0, "RF_flex": 0, "RF_paw": 0, "RF_pyaw": 0, "RF_sz": 0}))
    return f(t)
@clip("swipe_r", 0.9, False)
def swipe_r(t): return _swipe(t)
@clip("swipe_l", 0.9, False)
def swipe_l(t): return mirror(_swipe(t))

@clip("lunge", 1.0, False)
def lunge(t):
    z = {"dx": 0, "dz": -0.6, "pitch": 0, "nk_p": -1, "hd_p": 0, "ch_p": 0, "pel": 0}
    for leg in ("LF", "RF"): z.update({leg + "_x": 0, leg + "_y": 0, leg + "_z": 0, leg + "_flex": 0, leg + "_paw": 0})
    def paws(x, y, zz, flex, paw, lag=0.0):
        d = {}
        for leg, sg in (("LF", 1), ("RF", -1)): d.update({leg + "_x": x + (lag if sg > 0 else 0), leg + "_y": sg * y, leg + "_z": zz + (lag * 0.6 if sg < 0 else 0), leg + "_flex": flex, leg + "_paw": paw})
        return d
    f = keys((0, z),
             (0.16, add({"dx": -3.2, "dz": -4.2, "pitch": -3, "nk_p": -8, "hd_p": 8, "ch_p": -2, "pel": 4}, paws(0, 0, 0, 0, 0))),
             (0.34, add({"dx": 5.0, "dz": 1.5, "pitch": 24, "nk_p": -16, "hd_p": -4, "ch_p": 5, "pel": -4}, paws(9.5, 2.2, 15.5, 30, -35, 1.5))),
             (0.47, add({"dx": 7.0, "dz": 0.5, "pitch": 15, "nk_p": -8, "hd_p": 2, "ch_p": 2, "pel": 0}, paws(13.0, 1.5, 9.5, -5, -55, 1.0))),
             (0.62, add({"dx": 5.5, "dz": -1.5, "pitch": 4, "nk_p": -4, "hd_p": 4}, paws(9.0, 0.5, 0, 0, 0))),
             (0.82, add({"dx": 2.0, "dz": -1.2, "pitch": 0, "nk_p": -2, "hd_p": 1}, paws(4.0, 0, 0, 0, 0))),
             (1.0, z))
    P = f(t)
    for leg in ("LF", "RF"):   # the walk back from the forward plant is a short hop of the paws
        h = math.sin(math.pi * smooth((t - 0.62) / 0.38)) * 1.6
        P[leg + "_z"] = P.get(leg + "_z", 0) + (h if t > 0.62 else 0)
    return P

def _claw(t):
    """the killing blow of a big cat: it comes up off its forelegs, one paw cocked high by its ear, and brings
    it down and forward with its whole weight, claws out, ripping down what it hits and dragging it back"""
    z = {"dx": 0, "dy": 0, "dz": -0.6, "pitch": 0, "pel": 0, "ch_p": 0, "ch_y": 0, "ch_r": 0, "nk_y": 0, "nk_p": -1, "hd_r": 0, "hd_p": 0,
         "RF_x": 0, "RF_y": 0, "RF_z": 0, "RF_flex": 0, "RF_paw": 0, "RF_pyaw": 0, "RF_sz": 0, "RF_sx": 0,
         "LF_x": 0, "LF_y": 0, "LF_z": 0, "LF_flex": 0, "LF_paw": 0}
    f = keys((0, z),
             (0.13, {"dx": -2.5, "dz": -3.6, "pitch": -2, "pel": 4, "nk_p": -5, "hd_p": 6}),
             (0.13, {"RF_x": 0, "RF_z": 0, "LF_x": 0, "LF_z": 0, "RF_flex": 0, "LF_flex": 0, "RF_paw": 0, "LF_paw": 0, "RF_y": 0}),
             (0.31, {"dx": -1.0, "dy": 0.8, "dz": -2.6, "pitch": 24, "pel": -4, "ch_p": 4, "ch_y": -10, "ch_r": -6, "nk_y": 8, "nk_p": -22, "hd_r": -5, "hd_p": 0,
                     "RF_x": 2.0, "RF_y": -5.5, "RF_z": 31.0, "RF_flex": 40, "RF_paw": -30, "RF_sz": 2.0,
                     "LF_x": 4.0, "LF_y": 1.0, "LF_z": 16.0, "LF_flex": 35, "LF_paw": -25}),
             (0.41, {"dx": 3.5, "dy": 0.4, "dz": -2.0, "pitch": 17, "pel": -2, "ch_p": 2, "ch_y": 12, "ch_r": 6, "nk_y": -10, "nk_p": -16, "hd_r": 8, "hd_p": 2,
                     "RF_x": 23.0, "RF_y": 2.5, "RF_z": 26.0, "RF_flex": -20, "RF_paw": -80, "RF_pyaw": 20, "RF_sz": 2.0, "RF_sx": 2.0,
                     "LF_x": 8.0, "LF_y": 0.0, "LF_z": 10.0, "LF_flex": 10, "LF_paw": -30}),
             (0.53, {"dx": 4.5, "dy": 0.2, "dz": -3.0, "pitch": 5, "pel": 0, "ch_p": -4, "ch_y": 16, "ch_r": 4, "nk_y": -8, "nk_p": -4, "hd_r": 5, "hd_p": 6,
                     "RF_x": 20.0, "RF_y": 3.5, "RF_z": 8.0, "RF_flex": 10, "RF_paw": 15, "RF_pyaw": 30, "RF_sz": 0.5, "RF_sx": 1.0,
                     "LF_x": 6.0, "LF_z": 0.0, "LF_flex": 0, "LF_paw": 0}),
             (0.68, {"dx": 2.5, "dy": 0, "dz": -2.5, "pitch": 1, "ch_p": -1, "ch_y": 8, "ch_r": 1, "nk_y": -3, "nk_p": -3, "hd_r": 1, "hd_p": 3,
                     "RF_x": 9.0, "RF_y": 2.0, "RF_z": 0.6, "RF_flex": 22, "RF_paw": 30, "RF_pyaw": 12, "RF_sz": 0, "RF_sx": 0,
                     "LF_x": 4.5}),
             (0.80, {"LF_x": 3.0, "LF_z": 1.5, "LF_flex": 14}),
             (0.92, {"dx": 0.6, "dz": -1.0, "pitch": 0, "ch_y": 2, "LF_x": 0.5, "LF_z": 0, "LF_flex": 0,
                     "RF_x": 2.5, "RF_y": 0.5, "RF_z": 2.2, "RF_flex": 22, "RF_paw": 12, "RF_pyaw": 0}),
             (1.1, z))
    return f(t)
@clip("claw_r", 1.1, False)
def claw_r(t): return _claw(t)
@clip("claw_l", 1.1, False)
def claw_l(t): return mirror(_claw(t))

@clip("rake", 0.7, True)
def rake(t):
    """up on its hind legs against something (bars, a door, the ladder), raking down it with both forepaws in turn"""
    p = t / 0.7
    P = {"dx": 1.5, "dz": -3.6 + 0.5 * S(p, 0, 2), "pitch": 52 + 2.5 * S(p, 0.1, 2), "pel": -8, "ch_p": 6, "nk_p": -34, "hd_p": -4,
         "hd_y": 7 * S(p, 0.1), "hd_r": 5 * S(p, 0.2), "roll": 3.0 * S(p, 0.05), "ch_y": 7.0 * S(p, 0.3), "LH_x": -1.5, "RH_x": -3.0}
    for leg, sg, off in (("LF", 1, 0.0), ("RF", -1, 0.5)):
        q = frac(p - off)
        if q < 0.55:    # claws in, dragged down
            u = (q / 0.55) ** 0.8
            x, z, pw, fl = 2.6, 47.0 - 18.0 * u, -95 + 45 * smooth(u * 2.5), 8 + 24 * u
        else:           # peeled off, thrown back up
            u = smooth((q - 0.55) / 0.45); b = math.sin(math.pi * u)
            x, z, pw, fl = 2.6 - 4.5 * b, 29.0 + 18.0 * u, -50 - 45 * u, 32 - 24 * u
        P[leg + "_x"] = x; P[leg + "_y"] = sg * 1.4; P[leg + "_z"] = z; P[leg + "_paw"] = pw; P[leg + "_flex"] = fl
        P[leg + "_sz"] = 1.5 * (1 - abs(2 * q - 0.55))
    return P

MAUL = {"dx": 3.0, "dz": -2.6, "pitch": 28, "nk_p": -32, "hd_p": -8, "ch_p": 4, "pel": -6,
        "LF_x": 11.0, "LF_y": 4.2, "LF_z": 17.5, "LF_flex": 15, "LF_paw": -55, "LF_pyaw": -20,
        "RF_x": 11.0, "RF_y": -4.2, "RF_z": 17.5, "RF_flex": 15, "RF_paw": -55, "RF_pyaw": 20,
        "LH_x": -2.0, "RH_x": -3.5}
@clip("pounce", 0.6, False)
def pounce(t):
    z = {k: 0.0 for k in MAUL}; z.update({"dz": -0.6, "nk_p": -1})
    f = keys((0, z),
             (0.15, add(z, {"dz": -4.6, "dx": -2.2, "pitch": -4, "nk_p": -6, "hd_p": 9, "pel": 5})),
             (0.40, {**MAUL, "pitch": 35, "dz": -0.4, "dx": 5.5, "LF_x": 13.5, "RF_x": 13.5, "LF_z": 21, "RF_z": 21, "LF_y": 6.5, "RF_y": -6.5,
                     "LF_paw": -75, "RF_paw": -75, "LF_flex": -10, "RF_flex": -10, "nk_p": -30}),
             (0.6, MAUL))
    return f(t)

def _rip(q, lift=6.0, tear=8.0):
    """one foreleg tearing at the prey, q in 0..1: the paw comes up open, hooks in, rips down and back, goes back for more.
    -> (x, z, paw, flex) offsets"""
    if q < 0.28: u = smooth(q / 0.28); return 3.0 * u, lift * u, -22 * u, -8 * u
    if q < 0.52: u = smooth((q - 0.28) / 0.24); return 3.0 - 8.5 * u, lift - (lift + tear) * u, -22 + 60 * u, -8 + 34 * u
    u = smooth((q - 0.52) / 0.48); return -5.5 * (1 - u), -tear * (1 - u), 38 * (1 - u), 26 * (1 - u)

@clip("maul", 1.0, True)
def maul(t):
    p = t / 1.0
    P = add(MAUL, {"dx": 1.1 * S(p), "pitch": 2.0 * S(p, 0.1), "roll": 3.5 * S(p, 0.2, 1),
                   "nk_p": 7.0 * S(p, 0.0, 2), "hd_p": -5.0 * S(p, 0.05, 2), "hd_y": 13.0 * S(p, 0, 3), "hd_r": 9.0 * S(p, 0.12, 3), "nk_y": 5.0 * S(p, 0.05, 3),
                   "ch_y": 6.0 * S(p, 0.1)})
    for leg, off in (("LF", 0.0), ("RF", 0.5)):   # the forelegs rip at it in turn
        x, z, pw, fl = _rip(frac(p - off))
        P = add(P, {leg + "_x": x, leg + "_z": z, leg + "_paw": pw, leg + "_flex": fl})
    return P

@clip("feed", 2.4, True)
def feed(t):
    p = t / 2.4
    tear = max(0.0, S(p, 0.0, 2)) ** 2      # two pulls per loop
    P = {"dz": -5.8 - 0.5 * tear, "pitch": -9.5 + 1.5 * tear, "dx": 1.0 - 1.8 * tear, "pel": 3,
         "nk_p": -34 + 13 * tear, "hd_p": -22 + 6 * tear, "hd_y": 11 * tear * S(p, 0, 8), "hd_r": 7 * tear * S(p, 0.1, 8), "nk_y": 4 * S(p, 0.1),
         "ch_p": 1.0 * S(p, 0, 4)}
    for leg, sg in (("LF", 1), ("RF", -1)): P[leg + "_x"] = 5.5 + sg * 1.0; P[leg + "_y"] = sg * 1.0; P[leg + "_sz"] = 2.0
    return P

@clip("rear", 0.6, True)
def rear(t):
    p = t / 0.6
    P = {"dx": 1.5, "dz": -3.6 + 0.4 * S(p, 0, 2), "pitch": 54 + 2.0 * S(p, 0.1, 2), "pel": -8, "ch_p": 6, "nk_p": -34, "hd_p": -4, "hd_y": 4 * S(p),
         "roll": 2.0 * S(p), "LH_x": -1.5, "RH_x": -3.0}
    for leg, sg in (("LF", 1), ("RF", -1)):
        P[leg + "_x"] = 2.5 + 1.2 * S(p, 0.25 * sg); P[leg + "_y"] = sg * 1.6
        P[leg + "_z"] = 40.0 + 3.2 * S(p, 0.0 if sg > 0 else 0.5); P[leg + "_paw"] = -95 + 25 * S(p, 0.1 if sg > 0 else 0.6); P[leg + "_flex"] = 10
    return P

# ---------------------------------------------------------------------------------- bake
solver = Solver()
if arm.animation_data is None: arm.animation_data_create()
ad = arm.animation_data
for tr in list(ad.nla_tracks): ad.nla_tracks.remove(tr)
names = [n for n in CLIPS if (ONLY is None or n in ONLY)]
for a in list(bpy.data.actions):
    if ONLY is None or a.name in names: bpy.data.actions.remove(a)
for pb in arm.pose.bones: pb.rotation_mode = 'QUATERNION'
meta = {}
for name in names:
    c = CLIPS[name]
    solver.max_err = solver.max_slide = 0.0
    act = bpy.data.actions.new(name); act.use_fake_user = True
    ad.action = act
    n = round(c["len"] * FPS)
    last = {}
    for pb in arm.pose.bones: pb.matrix_basis.identity()
    for f in range(n + 1):
        t = f / FPS
        if c["loop"] and f == n: t = 0.0
        basis = solver.solve(c["fn"](t))
        for bn in KEYED:
            pb = arm.pose.bones[bn]; m = basis[bn]
            q = m.to_quaternion()
            if bn in last and last[bn].dot(q) < 0: q.negate()
            last[bn] = q.copy()
            pb.rotation_quaternion = q; pb.keyframe_insert("rotation_quaternion", frame=f)
            if bn in LOC_KEYED: pb.location = m.translation; pb.keyframe_insert("location", frame=f)
    for layer in act.layers:
        for strip in layer.strips:
            for cb in strip.channelbags:
                for fc in cb.fcurves:
                    for kp in fc.keyframe_points: kp.interpolation = 'LINEAR'
    act.frame_range = (0, n) if hasattr(act, "frame_range") else None
    meta[name] = {"length": round(c["len"], 4), "loop": c["loop"], "stride_m": round(c["stride"] * U2M, 4)}
    print("CLIP %-8s frames %3d  max foot pull %.2f u  max shoulder slide %.2f u" % (name, n, solver.max_err, solver.max_slide))
ad.action = None
for pb in arm.pose.bones: pb.matrix_basis.identity()
# one NLA track per clip: the glTF exporter writes each as an animation with the track's name
for a in sorted(bpy.data.actions, key=lambda a: a.name):
    if a.name not in CLIPS: continue
    tr = ad.nla_tracks.new(); tr.name = a.name
    st = tr.strips.new(a.name, 0, a)
    if hasattr(st, "action_slot") and st.action_slot is None and len(a.slots): st.action_slot = a.slots[0]
    tr.mute = True
json.dump({"u2m": U2M, "clips": {n: {"length": round(CLIPS[n]["len"], 4), "loop": CLIPS[n]["loop"], "stride_m": round(CLIPS[n]["stride"] * U2M, 4)} for n in CLIPS}},
          open(os.path.join(os.path.dirname(os.path.abspath(BLEND)), "clips.json"), "w"), indent=1)
bpy.ops.wm.save_mainfile()

# ---------------------------------------------------------------------------------- review sheets
if REVIEW:
    import numpy as np
    os.makedirs(REVIEW, exist_ok=True)
    setup_review(scene, (520, 400))
    mesh = bpy.data.objects[MESH]
    for name in names:
        a = bpy.data.actions[name]; ad.action = a
        if hasattr(ad, "action_slot") and ad.action_slot is None and len(a.slots): ad.action_slot = a.slots[0]
        n = round(CLIPS[name]["len"] * FPS)
        cols = 8
        tiles = []
        tall = name in ("rear", "rake", "pounce", "maul", "lunge", "claw_l", "claw_r")
        for view, d in (("side", (0.08, 1, 0.05)), ("front", (1, 0.45, 0.12))):
            for i in range(cols):
                fr = round(i * n / cols) if CLIPS[name]["loop"] else round(i * n / (cols - 1))
                scene.frame_set(fr)
                path = "%s/_t.png" % REVIEW
                shot(scene, path, (-2, 0, 26 if tall else 15), d, 105 if tall else 82)
                img = bpy.data.images.load(path); w, h = img.size
                px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4); bpy.data.images.remove(img)
                tiles.append(px)
        rows = [np.concatenate(tiles[r * cols:(r + 1) * cols], axis=1) for r in range(2)]
        sheet = np.concatenate(rows[::-1], axis=0)
        out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0], alpha=True)
        out.pixels = sheet.ravel(); out.filepath_raw = "%s/02_%s.png" % (REVIEW, name); out.file_format = 'PNG'; out.save()
        bpy.data.images.remove(out)
    ad.action = None
    if os.path.exists(REVIEW + "/_t.png"): os.remove(REVIEW + "/_t.png")

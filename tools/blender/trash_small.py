"""Small and medium trash, tiers 1-3. Authored in CENTIMETRES (see item()), exported in metres.

Every builder draws an object the natural way up; `lay` then tips it over, and finish() stains it, crushes it,
drops it on the ground and centres it. A full build rewrites game/data/trash_small.json.
"""
import json
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *

OUT, DATA = "game/assets/models/trash", "game/data/trash_small.json"
BUDGET = {1: 260, 2: 520, 3: 1000}
REG, INFO = {}, {}
F = (-90, 0, 0)          # turns a +Z facing patch to the front (+Y)
MIX = dict(o="organics", p="polymers", m="metals", g="glass", c="circuits")

# Sun-bleached, true colours
RED, DKRED, ORANGE, YELLOW = rgb("#a8342b"), rgb("#6e2620"), rgb("#c4682c"), rgb("#c9a13a")
GREEN, DKGREEN, TEAL, BLUE = rgb("#55794a"), rgb("#2c4431"), rgb("#4b8683"), rgb("#39608e")
SKY, NAVY, PURPLE, PINK = rgb("#8fb0c0"), rgb("#27344c"), rgb("#63496f"), rgb("#bd7f86")
WHITE, CREAM, GREY, CHAR = rgb("#d6d3c8"), rgb("#cdbf9d"), rgb("#8b8c89"), rgb("#3b3b3d")
BLACK, VOID, TIN, BRASS = rgb("#1e1e20"), (.025, .025, .028), rgb("#b4b6b6"), rgb("#a98a4a")
KRAFT, BONE, WOOD, RUST = rgb("#a98660"), rgb("#cbbf9f"), rgb("#94724c"), (.85, .72, .62)
BROWN, TAN, MOLD, SLIME = rgb("#5a3d29"), rgb("#b08d5f"), rgb("#6f8a70"), rgb("#7f9a34")


# ---- helpers -------------------------------------------------------------
def item(tier, name, sound, mix, cities=(), up=1.0, volatile=False):
    """Register a builder. up enlarges very small litter a little so it still reads from the game camera."""
    def deco(fn):
        n = fn.__name__

        def build():
            m = Model(n)
            m.push(scale=.01 * up)
            o = fn(m) or {}
            m.pop()
            return finish(m, **o)
        REG[n] = build
        INFO[n] = dict(id=n, name=name, tier=tier, sound=sound,
                       mix={MIX[x[0]]: float(x[1:]) for x in mix.split()}, cities=list(cities), **({"volatile": True} if volatile else {}))
        assert abs(sum(INFO[n]["mix"].values()) - 1) < 1e-6, n
        return fn
    return deco


def finish(m, lay=(0, 0, 0), crush=0, crush_scale=.12, stain=.5, stain_col=(.20, .15, .10), angle=50):
    """lay: degrees. crush in cm. stain: strength of the blotchy vertex-colour filth."""
    p = m.cur
    if crush:
        m.crush(crush * .01, crush_scale * 100, floor=False)
    vs = p.bm.verts
    ext = max(max(v.co[i] for v in vs) - min(v.co[i] for v in vs) for i in range(3))
    o = Vector([m.rng.uniform(-50, 50) for _ in range(3)])
    for v in vs:
        q = v.co / ext
        t = noise.noise(q * 3.2 + o) + .5 * noise.noise(q * 8 + o)
        t = max(0, min(1, t * 1.5 + .25)) * stain
        k = 1 + .22 * noise.noise(q * 5 - o)
        for l in v.link_loops:
            if 1 - l[p.uv].uv.y >= .5:
                continue
            c = l[p.col]
            l[p.col] = (*[max(0, min(1, (c[i] * (1 - t) + c[i] * stain_col[i] * 2.2 * t) * k)) for i in range(3)], 1)
    e = Euler([R(a) for a in lay]).to_matrix()
    for v in vs:
        v.co = e @ v.co
    lo = [min(v.co[i] for v in vs) for i in range(3)]
    hi = [max(v.co[i] for v in vs) for i in range(3)]
    d = Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]))
    for v in vs:
        v.co -= d
    m.dims = [round(hi[0] - lo[0], 3), round(hi[2] - lo[2], 3), round(hi[1] - lo[1], 3)]
    m.export_opts = dict(ao_dist=.3 * max(m.dims), rays=16, angle=angle)
    return m


def dye(m, vs, pred, color, mat=None, gloss=0, emit=0):
    """Recolour faces of vs whose (centre, normal) in the current frame satisfy pred: labels, bands, prints."""
    p, inv = m.cur, m.xf.inverted()
    for f in {f for v in vs for f in v.link_faces}:
        f.normal_update()
        if pred(inv @ f.calc_center_median(), (inv.to_3x3() @ f.normal).normalized()):
            for l in f.loops:
                l[p.col] = (*color, 1)
                x = (LAYERS.index(mat) + .5) / 16 if mat else l[p.uv].uv.x
                l[p.uv].uv = (x, 1 - _code(gloss, emit, 0))


def _code(g, e, w):
    import kit
    return kit._code(g, e, w)


def mold(m, vs, fn):
    """Move vertices with fn(Vector) -> Vector in the current frame."""
    inv = m.xf.inverted()
    for v in vs:
        v.co = m.xf @ Vector(fn(inv @ v.co))


def ang(c):
    return math.degrees(math.atan2(c.y, c.x))


def skin(m, rings, mat, color, closed=False, loc=(0, 0, 0), rot=(0, 0, 0), **k):
    """Join equal-length point rings into one closed surface."""
    bm = bmesh.new()
    rr = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rr[0])
    for a, b in list(zip(rr, rr[1:])) + ([(rr[-1], rr[0])] if closed else []):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new([a[i], a[j], b[j], b[i]])
    if not closed:
        bm.faces.new(rr[0][::-1])
        bm.faces.new(rr[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return m._add(bm, loc, rot, mat, color, **k)


def oval(hx, hy, n=10, p=1.0, cx=0, cy=0):
    """Super-ellipse outline. p < 1 is boxier."""
    out = []
    for i in range(n):
        a = TAU * (i + .5) / n
        c, s = math.cos(a), math.sin(a)
        out.append((cx + hx * math.copysign(abs(c) ** p, c), cy + hy * math.copysign(abs(s) ** p, s)))
    return out


def loft(m, secs, mat, color, seg=8, axis="z", p=1.0, **k):
    """secs: [(along, c1, c2, h1, h2), ...] ovals stacked along an axis."""
    at = {"z": lambda u, a, b: (a, b, u), "y": lambda u, a, b: (a, u, b), "x": lambda u, a, b: (u, a, b)}[axis]
    return skin(m, [[at(s[0], a, b) for a, b in oval(s[3], s[4], seg, p, s[1], s[2])] for s in secs], mat, color, **k)


def stack(m, poly, lv, mat, color, **k):
    """lv: [(z, scale), ...] copies of an outline."""
    return skin(m, [[(x * s, y * s, z) for x, y in poly] for z, s in lv], mat, color, **k)


def tray(m, poly, h, t, mat, color, flare=1.0, floor=None, **k):
    """Open container from an outline (top scale = flare, wall t, floor thickness)."""
    r = max(max(abs(x), abs(y)) for x, y in poly)
    i0, i1 = 1 - t / r, flare - t / r
    fl = floor or t
    return stack(m, poly, [(0, 1), (h, flare), (h, i1), (fl, i0 + (i1 - i0) * fl / h)], mat, color, **k)


def rect(w, d):
    return [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)]


def wire(m, pts, r=.3, mat="steel", color=TIN, seg=3, closed=False, **k):
    return m.tube(pts, r, mat, color, seg, False, closed, **k)


def quad(m, w, h, loc, rot=(0, 0, 0), mat="paint", color=WHITE, **k):
    return m.poly([(-w / 2, -h / 2, 0), (w / 2, -h / 2, 0), (w / 2, h / 2, 0), (-w / 2, h / 2, 0)], [[0, 1, 2, 3]],
                  mat, color, loc, rot, **k)


def disc(m, r, loc, rot=(0, 0, 0), mat="paint", color=WHITE, seg=8, jag=0.0, **k):
    """Flat round patch facing +Z; jag makes a splat."""
    rr = r if hasattr(r, "__len__") else (r, r)
    pts = []
    for i in range(seg):
        q = 1 + m.rng.uniform(-jag, jag)
        pts.append((rr[0] * q * math.cos(TAU * i / seg), rr[1] * q * math.sin(TAU * i / seg), 0))
    return m.poly(pts, [list(range(seg))], mat, color, loc, rot, **k)


def stud(m, size, loc, rot=(0, 0, 0), mat="plastic", color=GREY, taper=1.0, **k):
    """Box standing on z = 0 without its hidden bottom: keys, buttons, packets."""
    x, y, z = size[0] / 2, size[1] / 2, size[2]
    t = taper
    V = [(-x, -y, 0), (x, -y, 0), (x, y, 0), (-x, y, 0), (-x * t, -y * t, z), (x * t, -y * t, z), (x * t, y * t, z), (-x * t, y * t, z)]
    return m.poly(V, [[4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]], mat, color, loc, rot, **k)


def egg(m, r, loc=(0, 0, 0), rot=(0, 0, 0), mat="paint", color=WHITE, seg=8, rings=4, **k):
    """Low-poly ball: 2 * seg * (rings - 1) triangles."""
    s = r if hasattr(r, "__len__") else (r, r, r)
    with m.push(loc, rot, s):
        return m.lathe([(math.sin(math.pi * i / rings), -math.cos(math.pi * i / rings)) for i in range(rings + 1)],
                       mat=mat, color=color, seg=seg, **k)


def ribbon(m, pts, w, side, mat, color, back=None, ridge=0.0, **k):
    """Two-sided strip through pts. w scalar or list; ridge lifts the centre line (along +Z)."""
    side = Vector(side).normalized()
    n = len(pts)
    ws = w if hasattr(w, "__len__") else [w] * n
    V, Q = [], []
    for p, x in zip(pts, ws):
        p = Vector(p)
        V += [p - side * x / 2, p + Vector((0, 0, ridge)), p + side * x / 2] if ridge else [p - side * x / 2, p + side * x / 2]
    c = 3 if ridge else 2
    for i in range(n - 1):
        for j in range(c - 1):
            a = i * c + j
            Q.append([a, a + 1, a + c + 1, a + c])
    vs = m.poly(V, Q, mat, color, smooth=True, **k)
    return vs + m.poly(V, [q[::-1] for q in Q], mat, back or color, smooth=True, **k)


def panel(m, a, b, c, d, mat, color, nx=3, ny=3, back=None, **k):
    """Two-sided subdivided quad so crush can bend it. Corners in order."""
    a, b, c, d = (Vector(q) for q in (a, b, c, d))
    V = [a.lerp(b, i / nx).lerp(d.lerp(c, i / nx), j / ny) for j in range(ny + 1) for i in range(nx + 1)]
    Q = [[j * (nx + 1) + i, j * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i] for j in range(ny) for i in range(nx)]
    vs = m.poly(V, Q, mat, color, smooth=True, **k)
    return vs + m.poly(V, [q[::-1] for q in Q], mat, back or color, smooth=True, **k)


def cracks(m, n, r, loc, rot=(0, 0, 0), color=(.75, .78, .8), w=.25, box=None, webs=0):
    """Radiating fractures on a pane that faces local +Z. box = (x0, x1, y0, y1) from the impact point clips them."""
    V, Q = [], []

    def cl(x, y):
        return (max(box[0], min(box[1], x)), max(box[2], min(box[3], y)), 0) if box else (x, y, 0)
    spokes = []
    for i in range(n):
        a = TAU * (i + m.rng.uniform(-.3, .3)) / n
        L = r * m.rng.uniform(.6, 1.1)
        b = a + m.rng.uniform(-.25, .25)
        nx, ny = -math.sin(a) * w, math.cos(a) * w
        mid = (math.cos(a) * L * .5, math.sin(a) * L * .5)
        k = len(V)
        V += [cl(-nx, -ny), cl(mid[0] - nx * .7, mid[1] - ny * .7), cl(mid[0] + nx * .7, mid[1] + ny * .7), cl(nx, ny),
              cl(mid[0] * .9 + math.cos(b) * L * .55, mid[1] * .9 + math.sin(b) * L * .55)]
        Q += [[k, k + 1, k + 2, k + 3], [k + 1, k + 4, k + 2]]
        spokes.append((a, L))
    for j in range(webs):
        f = .22 + .25 * j
        for i in range(n):
            (a, L), (b, M) = spokes[i], spokes[(i + 1) % n]
            if m.rng.random() < .25:
                continue
            k = len(V)
            V += [cl(math.cos(a) * r * f, math.sin(a) * r * f), cl(math.cos(a) * (r * f + w), math.sin(a) * (r * f + w)),
                  cl(math.cos(b) * (r * f + w), math.sin(b) * (r * f + w)), cl(math.cos(b) * r * f, math.sin(b) * r * f)]
            Q.append([k, k + 1, k + 2, k + 3])
    m.poly(V, Q, "plastic", color, loc, rot, gloss=.4)


def shard(m, r, loc, rot, mat, color, h=.4, **k):
    pts = [(r * m.rng.uniform(.5, 1) * math.cos(a), r * m.rng.uniform(.5, 1) * math.sin(a)) for a in (.3, 2.2, 4.4)]
    m.prism(pts, h, loc, rot, mat, color, smooth=False, **k)


def wheel(m, r, w, loc, rot=(0, 0, 0), color=(.9, .9, .9), hub=GREY, seg=10):
    """Small caster / pram wheel, axle along local X."""
    with m.push(loc, rot):
        v = m.cyl(r, w, axis="x", mat="rubber", color=color, seg=seg)
        dye(m, v, lambda c, n: abs(n.x) > .9, (.6, .6, .6))
        for s in (-1, 1):
            disc(m, r * .62, (s * (w / 2 + .15), 0, 0), (0, s * 90, 0), "plastic", hub, 6)


# ==== TIER 1 ==============================================================
@item(1, "Soda can", "metal", "m1", up=1.4)
def soda_can(m):
    v = m.lathe([(2.2, .5), (2.5, 0), (3.3, 1.1), (3.3, 4.6), (2.7, 6), (3.3, 7.4), (3.3, 10.8), (2.7, 12), (2.45, 11.6)], mat="paint", color=RED, seg=11)
    dye(m, v, lambda c, n: c.z < 1 or c.z > 11, TIN, "steel", .3)
    dye(m, v, lambda c, n: 1 < c.z < 11 and 25 < (ang(c) + c.z * 14) % 180 < 75, WHITE)
    disc(m, (.7, 1.0), (.9, 0, 11.7), color=VOID, seg=6)
    m.box((1.6, .9, .15), (-.7, 0, 11.9), (0, -14, 0), "steel", TIN, smooth=False)

    def f(c):      # stamped on: folded at the waist, one side driven in
        k = max(0, 1 - abs(c.z - 6) / 4)
        c.x = c.x * (1 - .25 * k) + (2.3 * k if c.x < 0 else 0)
        if c.z > 6:
            c.x -= (c.z - 6) * .2
            c.z -= c.x * .2
        return c
    mold(m, v, f)
    return dict(lay=(82, 12, 50), crush=.35, crush_scale=.45, stain=.4)


@item(1, "Jagged tin can", "metal", "m.9 o.1", up=1.4)
def tin_can(m):
    v = m.lathe([(3.7, 0), (3.7, 1.8), (3.5, 2.2), (3.7, 7.8), (3.7, 10), (3.45, 10), (3.4, 1.5), (0, 1.5)], mat="steel", color=TIN, seg=12)
    dye(m, v, lambda c, n: 2 < c.z < 8 and n.x * c.x + n.y * c.y > .1 and not -115 < ang(c) < -50, rgb("#4f7a4a"), "plastic")
    dye(m, v, lambda c, n: 2 < c.z < 8 and n.x * c.x + n.y * c.y > .1 and 60 < ang(c) < 125, YELLOW, "plastic")
    dye(m, v, lambda c, n: n.x * c.x + n.y * c.y < -.1 or 0 < c.z < 2 and n.z > .9, RUST, "rust")
    star = [((3.7 if i % 2 else 3.0) * math.cos(TAU * i / 16), (3.7 if i % 2 else 3.0) * math.sin(TAU * i / 16)) for i in range(16)]
    m.prism(star, .15, (0, 4.9, 13.0), (68, 0, 0), "steel", TIN, smooth=False)
    return dict(lay=(74, 0, 118), crush=.3, crush_scale=.3, stain=.6, stain_col=(.32, .15, .07))


@item(1, "Beer bottle", "glass", "g1", up=1.25)
def beer_bottle(m):
    A = rgb("#5c3417")
    v = m.lathe([(2.9, 0), (3.1, .6), (3.1, 3.4), (3.1, 9.4), (3.1, 12), (2.5, 14.6), (1.35, 17.6), (1.2, 21.6), (1.55, 21.8), (1.5, 22.8), (.95, 22.8), (.9, 21.8)],
                mat="plastic", color=A, seg=10, gloss=.85)
    dye(m, v, lambda c, n: 3.5 < c.z < 9.3 and not -100 < ang(c) < -40, CREAM, "plastic")
    dye(m, v, lambda c, n: 3.5 < c.z < 9.3 and 35 < ang(c) < 150, rgb("#8c3a26"), "plastic")
    dye(m, v, lambda c, n: 18 < c.z < 21.5, BRASS, "plastic")
    return dict(lay=(-88, 0, 55), stain=.3)


@item(1, "Broken bottle", "glass", "g1", up=1.35)
def broken_bottle(m):
    C = rgb("#3f7348")
    jag = [3, -1, 5.5, .5, 2, -2.5, 4, 0, 1.5, -3]
    v = m.lathe([(3.5, 0), (3.7, .8), (3.7, 8), (3.2, 8), (3.2, 1.6), (0, 2.2)], mat="plastic", color=C, seg=10, gloss=.8)
    for r in (2, 3):
        for i in range(10):
            v[r * 10 + i].co += Vector((0, 0, jag[i] * .0135))
    dye(m, v, lambda c, n: 1 < c.z < 9 and math.hypot(c.x, c.y) > 3.4 and 20 < ang(c) < 170, CREAM, "plastic")
    with m.push((8.6, 1, 1.5), (0, 84, 28)):
        w = m.lathe([(3.3, -4), (2.6, -1), (1.45, 2), (1.35, 6.6), (1.7, 6.8), (1.65, 8)], mat="plastic", color=C, seg=10, gloss=.8)
        for i in range(10):
            w[i].co += (m.xf.to_3x3() @ Vector((0, 0, -jag[-i] * .7)))
    for p, a in (((-5.6, 3, .4), 20), ((4.5, 6, .3), 140), ((-3, -6, .3), 260)):
        shard(m, 2.6, p, (12, 8, a), "plastic", C, gloss=.8)
    return dict(stain=.25, angle=35)


@item(1, "Wine bottle", "glass", "g1", up=1.06)
def wine_bottle(m):
    v = m.lathe([(3.5, 0), (3.8, .8), (3.8, 5), (3.8, 13), (3.8, 18.5), (3.0, 21), (1.5, 23), (1.35, 29), (1.7, 29.2), (1.6, 30.6)], mat="plastic", color=rgb("#22382a"),
                seg=11, gloss=.85)
    dye(m, v, lambda c, n: 5.2 < c.z < 12.8 and -130 < ang(c) < 60, CREAM, "plastic")
    dye(m, v, lambda c, n: c.z > 23.5, DKRED, "steel", .2)
    m.cyl(1.15, 2.4, (0, 0, 31.2), mat="wood", color=TAN, seg=7)
    return dict(lay=(-90, 0, 78), stain=.3)


@item(1, "Plastic water bottle", "plastic", "p1", up=1.2)
def water_bottle(m):
    C = rgb("#a9c2ca")
    v = m.lathe([(2.6, 0), (3.3, 1), (2.9, 3), (3.3, 5), (2.9, 7), (3.3, 9), (3.2, 13.5), (2.9, 16), (1.4, 19), (1.3, 20.2)], mat="plastic", color=C, seg=10, gloss=.55)
    dye(m, v, lambda c, n: 9 < c.z < 13.5, BLUE, "plastic", .15)
    dye(m, v, lambda c, n: 9 < c.z < 13.5 and 40 < ang(c) < 110, WHITE, "plastic", .15)
    m.cyl(1.6, 1.8, (0, 0, 21), mat="plastic", color=BLUE, seg=8)

    def f(c):
        k = max(0, 1 - abs(c.z - 7) / 6)
        c.y = c.y * (1 - .55 * k)
        a = c.z * .045
        c.x, c.y = c.x * math.cos(a) - c.y * math.sin(a) + 2.2 * k, c.x * math.sin(a) + c.y * math.cos(a)
        return c
    mold(m, v, f)
    return dict(lay=(-86, 0, 40), crush=.55, crush_scale=.35, stain=.3, angle=30)


@item(1, "Detergent jug", "plastic", "p1")
def detergent_jug(m):
    C = rgb("#c96a24")
    v = loft(m, [(0, 0, 0, 9, 5.2), (1.5, 0, 0, 10, 6), (14, 0, 0, 10, 6), (19, 2.5, 0, 7, 5), (23, 4.2, 0, 4, 3.6), (25, 4.2, 0, 3, 3)], "plastic", C, 10, p=.6)
    dye(m, v, lambda c, n: 2 < c.z < 14 and abs(n.y) > .8, rgb("#2f5583"), "plastic")
    for s in (-1, 1):
        disc(m, (5.2, 4.2), (.5, s * 6.12, 8), (s * -90, 0, 0), "plastic", YELLOW, 9)
        disc(m, (3.0, 2.2), (.5, s * 6.22, 8.2), (s * -90, 0, 0), "plastic", WHITE, 7, .15)
    m.tube([(1, 0, 22.4), (-5, 0, 23), (-9.4, 0, 20), (-10, 0, 14), (-8, 0, 10)], 1.5, "plastic", C, 6, False)
    m.cyl(3.7, 4.6, (4.2, 0, 27), mat="plastic", color=NAVY, seg=10, r2=3.3)
    return dict(lay=(-13, 9, 0), crush=.6, crush_scale=.12)


@item(1, "Milk jug", "plastic", "p1")
def milk_jug(m):
    C = rgb("#cfd2cb")
    v = loft(m, [(0, 0, 0, 6.6, 6.6), (1, 0, 0, 7.5, 7.5), (12, 0, 0, 7.5, 7.5), (15.5, 0, 0, 7, 7), (20, 1.5, 0, 3.4, 3.4), (23, 1.8, 0, 2, 2)], "plastic", C, 12, p=.55, gloss=.2)
    dye(m, v, lambda c, n: 1.5 < c.z < 12 and n.y > .7, SKY, "plastic")
    m.tube([(1, 0, 21), (-4, 0, 21.4), (-7.6, 0, 18.5), (-7.8, 0, 12)], 1.35, "plastic", C, 6, False)
    m.cyl(2.5, 1.8, (1.8, 0, 23.8), mat="plastic", color=RED, seg=9)

    def f(c):
        k = max(0, 1 - (Vector((c.x - 2, c.y - 8, c.z - 8))).length / 8)
        return c + Vector((0, -5 * k, 0))
    mold(m, v, f)
    return dict(lay=(14, 78, 20), crush=.8, crush_scale=.14, angle=40)


@item(1, "Takeaway coffee cup", "soft", "p.3 o.7", up=1.5)
def coffee_cup(m):
    v = m.lathe([(2.8, 0), (3.1, 3), (3.65, 8), (3.9, 11)], mat="plastic", color=WHITE, seg=12)
    dye(m, v, lambda c, n: 3 < c.z < 8, rgb("#7d5535"), "plastic")
    with m.push((.5, 0, 11.0), (0, 11, 0)):
        m.lathe([(4.25, -.6), (4.3, .3), (3.9, .6), (3.7, 1.6), (3.3, 1.5), (3.1, 1.0)], mat="plastic", color=rgb("#e2dfd6"), seg=12)
        disc(m, (.45, .7), (2.3, 0, 1.12), color=VOID, seg=5)
    disc(m, (2.2, 1.3), (3.3, 0, 5.4), (0, 83, 0), "plastic", CREAM, 8)

    def f(c):
        k = max(0, 1 - abs(c.z - 6) / 5) * (1 if c.y > 0 else 0)
        c.y -= k * 1.7
        return c
    mold(m, v, f)
    return dict(lay=(4, 83, -65), crush=.3, crush_scale=.3, stain_col=(.35, .20, .09))


@item(1, "Foam food box", "plastic", "p.7 o.3")
def foam_clamshell(m):
    C = rgb("#dad7cb")
    o = oval(11, 9.5, 12, .5)
    tray(m, o, 4.2, .8, "plastic", C, 1.12)
    with m.push((0, -10.4, 4.2), (108, 0, 0)):
        with m.push((0, 8.9, 3.6), (0, 180, 0)):
            tray(m, o, 3.8, .8, "plastic", C, .9)
    disc(m, (9, 7), (0, 0, 1.4), mat="plastic", color=rgb("#7c3a1c"), seg=9, jag=.2)
    m.rock((4, 3, 1.8), (3, 1, 2), "plastic", rgb("#a07a3a"), 8)
    m.rock((3, 3.4, 1.6), (-4, -2, 2), "plastic", rgb("#6c7f3a"), 7)
    return dict(crush=.7, crush_scale=.14, stain_col=(.36, .17, .06), stain=.65, angle=35)


@item(1, "Pizza box", "soft", "o1")
def pizza_box(m):
    w = 24
    tray(m, rect(w, w), 3.2, .5, "cardboard", KRAFT, 1.0, smooth=False)
    with m.push((0, -w / 2, 3.2), (106, 0, 0)):
        with m.push((0, w / 2, 3), (0, 180, 0)):
            tray(m, rect(w, w), 3, .5, "plastic", KRAFT, 1.0, smooth=False)
        disc(m, 9, (0, w / 2, 3.08), mat="plastic", color=RED, seg=12)                    # print on the outside
        disc(m, 6, (0, w / 2, 3.16), mat="plastic", color=CREAM, seg=9)
        disc(m, (8, 7), (1, w / 2 - 1, 2.42), (180, 0, 0), "cardboard", rgb("#5e3d22"), 9, .2)    # grease
    disc(m, (10, 9), (-1, -1, .62), mat="cardboard", color=rgb("#6e4a2c"), seg=9, jag=.2)
    with m.push((1, 1.5, 1.6), (-9, 5, 158)):
        m.prism([(-6.4, 7), (0, -10), (6.4, 7)], .9, (0, 0, .5), mat="plastic", color=rgb("#d09a3c"), smooth=False)
        m.tube([(-7, 7.4, 1.0), (0, 8.6, 1.3), (7, 7.4, 1.0)], 1.35, "plastic", rgb("#94602e"), 6, False)
        for x, y in ((-2.4, 4), (2.6, 2.6), (-.2, -3)):
            m.cyl(1.7, .5, (x, y, 1.1), mat="plastic", color=rgb("#97281a"), seg=7)
    return dict(crush=.7, crush_scale=.06, angle=30, stain=.4)


@item(1, "Noodle box", "soft", "o.8 m.05 p.15", ("hong_kong", "san_francisco", "los_angeles", "portland"), up=1.35)
def takeout_box(m):
    b, t = [(-4, -3.2), (4, -3.2), (4, 3.2), (-4, 3.2)], 1.36
    tray(m, b, 9.5, .3, "plastic", WHITE, t, smooth=False)
    for s in (-1, 1):
        # red print: a tower on each broad side
        with m.push((0, s * 3.85, 4.9), (s * -83, 0, 0)):
            for i, (w, y) in enumerate(((5.0, -2), (4.0, -.3), (3.0, 1.4))):
                m.poly([(-w / 2, -s * y, 0), (w / 2, -s * y, 0), (w * .3, -s * (y + 1.1), 0), (-w * .3, -s * (y + 1.1), 0)][::-s], [[0, 1, 2, 3]], "plastic", RED)
        ribbon(m, [(0, s * 4.3, 9.5), (0, s * 6.4, 11), (0, s * 8.0, 10.2)], [10.8, 9, 7], (1, 0, 0), "plastic", WHITE)
        ribbon(m, [(s * 5.4, 0, 9.5), (s * 7, 0, 12), (s * 6.6, 0, 14)], [8.4, 7, 5], (0, 1, 0), "plastic", WHITE)
    wire(m, [(-5.6, 0, 9), (-4.6, 0, 15), (0, 1, 18), (4.8, 0, 14.6), (5.6, 0, 9)], .18)
    g = m.rng
    disc(m, (4.4, 3.6), (0, 0, 8.2), mat="plastic", color=rgb("#9a6b34"), seg=7)
    for i in range(5):
        x, y = g.uniform(-3, 3), g.uniform(-2, 2)
        wire(m, [(x, y, 8), (x + g.uniform(-2, 2), y + 1, 10.4), (x + g.uniform(-3, 3), y + 4, 9.6), (x + g.uniform(-3, 3), y + 7, 5 + i)], .3, "plastic", rgb("#cfa352"))
    return dict(lay=(-15, 8, -12), crush=.4, crush_scale=.2, angle=30)


@item(1, "Half-eaten burger", "soft", "o1", up=1.5)
def half_burger(m):
    BUN = rgb("#a86a2f")
    P = [((9.5 if i % 2 else 6.6) * math.cos(TAU * i / 12), (9.5 if i % 2 else 6.6) * math.sin(TAU * i / 12), 2.6 * m.rng.random() * (i % 2)) for i in range(12)]
    w = [[0, 1 + i, 1 + (i + 1) % 12] for i in range(12)]
    m.poly([(0, 0, .6)] + P, w, "plastic", rgb("#c9bd9a"), two_sided=True)
    vs = m.lathe([(4.2, 1), (5.2, 1.6), (5.0, 2.8)], mat="plastic", color=TAN, seg=10)
    vs += m.lathe([(5.4, 2.8), (5.7, 3.5), (5.2, 4.3)], mat="plastic", color=rgb("#4a2818"), seg=10)
    l = m.lathe([(4, 4.3), (6.6, 4.4), (4, 4.9)], mat="plastic", color=rgb("#6c8b3a"), seg=10)
    for i in range(10):
        l[10 + i].co.z += (.018 if i % 2 else -.006)
    vs += l
    vs += m.lathe([(5.3, 4.9), (5.4, 6), (4.0, 7.8), (0, 8.6)], mat="plastic", color=BUN, seg=10)

    def bite(c):               # two mouthfuls gone, down to the middle
        a = (ang(c) - 42 + 540) % 360 - 180
        k = 1 if abs(a) > 62 else .30 + .16 * abs(math.sin(R(a * 2.9)))
        return Vector((c.x * k, c.y * k, c.z))
    mold(m, vs, bite)
    dye(m, vs, lambda c, n: abs(ang(c) - 42) < 76 and (c.z < 2.7 or 5 < c.z < 7.6), rgb("#e0cda4"))
    m.poly([(-4.4, -4.6, 4.5), (5.2, -4.4, 4.4), (2.2, .6, 4.95), (-4.6, 5, 4.4)], [[0, 1, 2, 3]], "plastic", YELLOW)
    return dict(stain=.45, lay=(-6, 0, 20))


@item(1, "Banana peel", "soft", "o1", up=1.13)
def banana_peel(m):
    Y, IN = rgb("#c9a02c"), rgb("#c9b98c")
    for i, (a, L) in enumerate(((10, 15), (95, 13), (190, 16), (275, 12.5))):
        with m.push((0, 0, 0), (0, 0, a)):
            z = [6.4, 6.0, 3.6, 1.0, .4, 1.1 + (i % 2) * 1.4]
            x = [.3, 2.4, 4.6, L * .5, L * .8, L]
            ribbon(m, [(x[j], math.sin(j * .9 + i) * 1.0, z[j]) for j in range(6)], [1.8, 3.2, 4.3, 4.2, 3.0, .4], (0, 1, 0), "plastic", IN, Y, ridge=.75)
    m.tube([(0, 0, 5.9), (.3, 0, 8), (1.3, .2, 10.4)], [1.25, .75, .8], "plastic", rgb("#8a7a2c"), 5, False)
    return dict(stain=.8, stain_col=(.12, .075, .04), angle=60)


@item(1, "Apple core", "soft", "o1", up=1.7)
def apple_core(m):
    v = m.lathe([(0, .5), (1.6, 0), (3.1, 1.1), (3.0, 2.2), (1.5, 3.4), (1.15, 4.8), (1.6, 6.2), (3.3, 7.3), (3.3, 8.6), (1.8, 9.5), (0, 8.7)], mat="plastic", color=rgb("#c4a566"), seg=10)
    dye(m, v, lambda c, n: c.z < 1.7 or c.z > 7.4, RED, "plastic", .25)
    for a in (20, 140, 250):
        egg(m, (.35, .25, .6), (1.35 * math.cos(R(a)), 1.35 * math.sin(R(a)), 4.7), mat="plastic", color=rgb("#2e1a10"), seg=4, rings=2)
    m.tube([(0, 0, 8.6), (.2, 0, 10), (.9, 0, 11.4)], .22, "wood", BROWN, 4, False)
    m.poly([(.5, 0, 10.4), (2.2, -1, 10.9), (4, 0, 10.4), (2.2, 1, 10.9)], [[0, 1, 2, 3]], "plastic", GREEN, two_sided=True)
    return dict(lay=(70, 10, 30), crush=.4, crush_scale=.4, stain=.7, stain_col=(.32, .17, .07))


@item(1, "Fish skeleton", "soft", "o1", ("portland", "san_francisco", "miami", "hong_kong", "washington_dc"))
def fish_bones(m):
    SC = rgb("#7f8d8f")
    v = loft(m, [(16.5, 0, 1.6, .7, .5), (14.5, .2, 1.8, 2.4, 1.5), (11, 0, 1.9, 4, 1.9), (7.5, 0, 1.8, 4.3, 1.6), (6.4, 0, 1.8, 2.6, .8)], "plastic", SC, 8, "x", gloss=.3)
    dye(m, v, lambda c, n: c.x < 6.6, DKRED, "organic")
    disc(m, 1.15, (12.6, 1.5, 3.5), (-22, 8, 0), color=WHITE, seg=7)
    disc(m, .55, (12.6, 1.55, 3.62), (-22, 8, 0), color=VOID, seg=5)
    wire(m, [(16.2, -1.4, 2), (13.6, -2, 3.0), (12.4, -2.1, 2.9)], .18, "paint", VOID)
    m.tube([(7, 0, 1.9), (0, .5, 2.2), (-7, .1, 1.7), (-14, -.8, 1.2)], [.75, .65, .5, .35], "plaster", BONE, 5, False)
    for i in range(8):
        x, L = 5 - i * 2.2, 5.4 - i * .5
        for s in (-1, 1):
            if (i, s) in ((5, 1), (2, -1)):
                continue
            wire(m, [(x, .2, 2.1), (x - 2.0, s * L, 1.6)], [.4, .12], "plaster", BONE)
    m.prism([(-13.4, -.8), (-19, -6), (-17.2, -1), (-19.6, 4.2)], .4, (0, 0, 1.1), (0, 0, 0), "plastic", SC, smooth=False)
    return dict(lay=(0, 0, 25), stain=.45, angle=60)


@item(1, "Chewed drumstick", "soft", "o1", up=1.4)
def drumstick(m):
    MEAT = rgb("#8a4a1f")
    v = loft(m, [(-7.5, 0, 3.4, 1.4, 1.4), (-6, 0, 3.4, 3.4, 3.1), (-2.5, .2, 3.5, 4.1, 3.5), (1, 0, 3.0, 3.1, 2.7), (4.2, 0, 2.7, 1.6, 1.5), (5, 0, 2.6, .9, .9)], "plastic", MEAT, 9, "x")

    def bite(c):
        d = c - Vector((-2, 3.4, 7.6))
        return c if d.length > 4 else Vector((-2, 3.4, 7.6)) + d.normalized() * 4
    mold(m, v, bite)
    dye(m, v, lambda c, n: (c - Vector((-2, 3.4, 7.6))).length < 4.2, rgb("#b48562"), "plastic")
    m.tube([(4, 0, 2.6), (9, 0, 2.2)], .75, "plaster", BONE, 6, False)
    for s in (-1, 1):
        egg(m, (1.1, .95, 1.0), (9.6, s * .75, 2.1), mat="plaster", color=BONE, seg=5, rings=3)
    with m.push((1, 7.5, 1), (0, 0, -24)):            # picked clean
        m.tube([(-5, 0, 0), (0, .3, .3), (5, 0, 0)], .65, "plaster", BONE, 5, False)
        for x in (-5.4, 5.4):
            for s in (-1, 1):
                egg(m, (1.0, .9, .9), (x, s * .75, 0), mat="plaster", color=BONE, seg=4, rings=3)
    return dict(crush=.3, crush_scale=.4, lay=(0, 0, 10), stain=.4)


@item(1, "Mouldy bread", "soft", "o1", up=1.5)
def moldy_bread(m):
    o = [(-4.6, 0), (4.6, 0), (4.8, 5), (5.7, 6.6), (5.2, 8.8), (3, 9.9), (-3, 9.9), (-5.2, 8.8), (-5.7, 6.6), (-4.8, 5)]
    for loc, rot in (((0, 0, 0), (0, 0, 0)), ((2.5, 2.2, 1.7), (-9, 13, 34))):
        with m.push(loc, rot):
            v = m.prism([(x, y - 5) for x, y in o], 1.7, (0, 0, .9), mat="plastic", color=rgb("#8c5a2b"))
            s = m.poly([(x * .9, (y - 5) * .9, 1.8) for x, y in o], [list(range(10))], "plastic", rgb("#c9b083"))
            for x, y, r in ((-2.5, 2, 2.1), (2, -2, 1.8), (2.7, 3, 1.1)):
                disc(m, r, (x, y, 1.86), mat="fabric", color=rgb("#4c7a55"), seg=9, jag=.22)
                disc(m, r * .6, (x + .1, y, 1.98), mat="fabric", color=rgb("#a9b8a4"), seg=7, jag=.25)
    m.rock((1.5, 1.2, .9), (-6.6, -4, .7), "plastic", rgb("#c9b083"), 7)
    return dict(stain=.45, stain_col=(.2, .22, .14), lay=(0, 0, 10))


@item(1, "Rotten cabbage", "soft", "o1")
def rotten_cabbage(m):
    G = rgb("#8a9a54")
    egg(m, (7.2, 6.9, 6.6), (0, 0, 7.4), mat="plastic", color=rgb("#b5bd86"), seg=9, rings=5)
    for i, (a, t) in enumerate(((0, 28), (68, 10), (140, 34), (212, 4), (285, 24))):
        with m.push((0, 0, .5), (0, 0, a)):
            P = []
            for j, (x, z, w) in enumerate(((2, 0, 5), (7.6, 1.2, 11), (11 + t * .05, 4.6 - t * .06, 14.5), (12.6 + t * .1, 9.6 - t * .22, 8))):
                P += [(x - 1.8, -w / 2, z + 1.2), (x, 0, z), (x - 1.8, w / 2, z + 1.2)]
            Q = [[j * 3 + k, j * 3 + k + 1, j * 3 + k + 4, j * 3 + k + 3] for j in range(3) for k in range(2)]
            m.poly(P, [q[::-1] for q in Q], "plastic", G if i % 2 else rgb("#6f7d3c"), smooth=True)
            m.poly(P, Q, "plastic", rgb("#a8ad72"), smooth=True)
            wire(m, [(7.2, 0, 1.2), (11.2, 0, 4.2)], [.6, .25], "plastic", rgb("#c3c29a"))
    m.cyl(2, 2, (0, 0, .6), mat="plaster", color=BONE, seg=6)
    return dict(crush=1.4, crush_scale=.14, stain=.75, stain_col=(.17, .11, .05), lay=(-14, 8, 0), angle=60)


@item(1, "Egg carton", "soft", "o1")
def egg_carton(m):
    C = rgb("#8f9490")
    nx, ny = 10, 4
    V, Q = [], []
    for j in range(ny + 1):
        for i in range(nx + 1):
            cup, post = i % 2 and j % 2, not i % 2 and not j % 2
            V.append((-14 + i * 2.8, -5.6 + j * 2.8, .6 if cup else 5.4 if post and 0 < i < nx and 0 < j < ny else 4.4))
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i
            Q.append([a, a + 1, a + nx + 2, a + nx + 1])
    v = m.poly(V, Q, "plastic", C)
    for a, w in enumerate(v):
        if V[a][2] < 1:
            for l in w.link_loops:
                l[m.cur.col] = (.16, .15, .14, 1)
    stack(m, rect(28, 11.2), [(4.4, 1), (0.4, .9)], "plastic", C, smooth=False)
    with m.push((0, -5.8, 4.5), (112, 0, 0)):
        with m.push((0, 5.2, 3.6), (0, 180, 0)):
            tray(m, rect(28.6, 12), 3.8, .5, "plastic", C, .86, smooth=False)
    for x, y in ((-8.4, 2.8), (-2.8, -2.8), (8.4, -2.8)):
        egg(m, (1.95, 1.95, 2.7), (x, y, 4.0), mat="plastic", color=rgb("#d3b795"), seg=6, rings=4)
    disc(m, (3.6, 2.4), (4.6, 5.0, 4.75), (-12, 0, 0), "plastic", rgb("#c98f22"), 8, .25, gloss=.4)
    return dict(crush=.6, crush_scale=.09, stain=.5, angle=30)


@item(1, "Six-pack rings", "plastic", "p1", up=1.3)
def six_pack_rings(m):
    C = rgb("#c4cfd0")
    for ix in range(3):
        for iy in range(2):
            x, y = (ix - 1) * 6.6, (iy - .5) * 6.6
            for up in (0, 1):
                V = [(x + r * math.cos(TAU * i / 9), y + r * math.sin(TAU * i / 9), .15 * up) for r in (2.45, 3.7) for i in range(9)]
                Q = [[i, 9 + i, 9 + (i + 1) % 9, (i + 1) % 9] for i in range(9)]
                m.poly(V, Q if up else [q[::-1] for q in Q], "plastic", C, smooth=True, gloss=.3)

    def f(c):
        c.z += .10 * max(0, c.x - 1) ** 1.6 + .7 * math.sin(c.y * .4 + c.x * .2) + .9
        return c
    mold(m, list(m.cur.bm.verts), f)
    return dict(crush=.5, crush_scale=.12, stain=.3, angle=70, lay=(-8, 0, -32))


def _bag(m, prof, seg, mat, color, wrinkle, **k):
    """Gathered bag: prof [(radius, z, wrinkle share)], alternating folds that grow towards the knot."""
    g = m.rng
    ph = [g.uniform(-.5, 1) for _ in range(seg)]
    rings = []
    for r, z, w in prof:
        rings.append([(r * (1 + (1 if i % 2 else -1) * wrinkle * w + ph[i] * wrinkle * w * .5) * math.cos(TAU * i / seg),
                       r * (1 + (1 if i % 2 else -1) * wrinkle * w + ph[i] * wrinkle * w * .5) * math.sin(TAU * i / seg), z) for i in range(seg)])
    return skin(m, rings, mat, color, **k)


@item(1, "Plastic bag", "soft", "p1")
def plastic_bag(m):
    C = rgb("#d3d5d0")
    v = _bag(m, [(7, 0, .2), (9.6, 1.6, .3), (8.8, 5, .5), (7.4, 8.4, .9), (5.4, 11.5, 1.2), (4.4, 8.6, 1)], 12, "plastic", C, .16, gloss=.15)
    dye(m, v, lambda c, n: 5 < c.z < 8.4, rgb("#b23f36"), "plastic", .1)
    dye(m, v, lambda c, n: c.z > 8.5 and n.z > .8 and math.hypot(c.x, c.y) < 1, (.1, .1, .1))
    for s in (-1, 1):
        ribbon(m, [(-5.2, s * 3.8, 10.6), (-4.6, s * 5.6, 16), (-1, s * (7 + s), 19 + s), (2.2, s * (6.2 + s), 17.5), (4.6, s * 3.6, 10.6)], [4.4, 2.6, 2.0, 2.2, 4.2],
               (1, .1 * s, .15), "plastic", C, ridge=.4)
    return dict(crush=1.9, crush_scale=.13, lay=(-10, 10, -10), stain=.3, angle=44)


@item(1, "Plastic cutlery", "plastic", "p.9 o.1")
def plastic_cutlery(m):
    C = rgb("#dcdad2")
    v = m.lathe([(7, 0), (10.6, 1.8), (10.3, 2.0), (7, .5), (0, .5)], mat="plastic", color=WHITE, seg=11, cap=False)
    disc(m, (5, 3.6), (1, -2, .62), mat="plastic", color=rgb("#7c3a1c"), seg=8, jag=.25)
    fork = [(-.6, -9), (.6, -9), (.5, 2), (1.5, 4), (1.6, 8.6), (1.0, 8.6), (.75, 5), (.3, 5), (.25, 8.6), (-.25, 8.6), (-.3, 5), (-.75, 5), (-1.0, 8.6), (-1.6, 8.6), (-1.5, 4), (-.5, 2)]
    knife = [(-.6, -9), (.6, -9), (.6, 0), (1.1, 1), (1.0, 8), (0, 9.4), (-.6, 9)]
    m.prism(fork, .5, (-3, 1, 2.6), (6, 4, 38), "plastic", C, smooth=False)
    m.prism(knife, .5, (3, 1, 2.3), (-6, 5, -20), "plastic", C, smooth=False)
    with m.push((1, -1, 3.2), (5, -5, 82)):
        m.prism([(-.6, -10), (.6, -10), (.5, 2), (-.5, 2)], .5, mat="plastic", color=RED, smooth=False)
        m.lathe([(0, -.6), (1.6, -.1), (1.9, .5), (1.4, .3), (0, 0)], (0, 4.6, 0), mat="plastic", color=RED, seg=7)
    return dict(lay=(-12, 0, 0), crush=.35, crush_scale=.16, stain=.3, angle=35)


@item(1, "Old newspaper", "soft", "o1")
def newspaper(m):
    P, INK = rgb("#c9c2ae"), rgb("#837d72")
    nx, ny, w, h = 7, 9, 19, 25

    # uneven grid: text columns between gutters, text lines between gaps, a headline on top
    xs = [w * q - w / 2 for q in (0, .06, .34, .39, .64, .69, .94, 1)]
    ys = [h * q - h / 2 for q in (0, .07, .20, .24, .37, .41, .60, .68, .86, 1)]

    def grid(z):
        return [(x, y, z) for y in ys for x in xs]
    ix = lambda i, j: j * (nx + 1) + i
    v = m.poly(grid(2.2), [[ix(i, j), ix(i + 1, j), ix(i + 1, j + 1), ix(i, j + 1)] for j in range(ny) for i in range(nx)], "plastic", P)

    def cell(c):
        return sum(c.x > x for x in xs) - 1, sum(c.y > y for y in ys) - 1
    dye(m, v, lambda c, n: cell(c)[1] == 7 and 0 < cell(c)[0] < 6, BLACK)                         # headline
    dye(m, v, lambda c, n: cell(c)[0] in (1, 3, 5) and cell(c)[1] in (1, 3, 5), INK)               # text
    dye(m, v, lambda c, n: cell(c)[0] in (3, 4, 5) and cell(c)[1] in (3, 4, 5), rgb("#45443f"))    # photo
    rim = [ix(i, 0) for i in range(nx)] + [ix(nx, j) for j in range(ny)] + [ix(i, ny) for i in range(nx, 0, -1)] + [ix(0, j) for j in range(ny, 0, -1)]
    k, G = len(rim), grid(0)
    v += m.poly([(*G[a][:2], z) for z in (0, 2.2) for a in rim], [[i, (i + 1) % k, k + (i + 1) % k, k + i] for i in range(k)], "plastic", rgb("#a39b87"), smooth=True)
    v += panel(m, (-9.5, -12.5, .4), (11, -13.5, .2), (12, 12.8, .5), (-8.5, 14, .1), "plastic", P, 2, 3)

    def f(c):
        c.z += .008 * c.x ** 2 + max(0, c.y - 5) ** 2 * .04 + (max(0, c.x - 3) ** 2 * .05 if c.y < 0 else 0)
        return c
    mold(m, v, f)
    return dict(crush=.9, crush_scale=.1, stain=.45, stain_col=(.33, .24, .13), lay=(3, 0, 138), angle=45)


FOOT = [(-3.0, -13), (0, -14), (3.0, -13), (3.6, -9), (3.2, -2), (4.6, 5), (4.6, 10), (2.6, 13.6), (-.6, 14), (-3.6, 11.4), (-4.3, 6), (-3.4, -2), (-3.7, -9)]


@item(1, "Worn boot", "rubber", "p.4 o.6")
def old_shoe(m):
    L = rgb("#6b4427")
    m.prism(FOOT, 1.8, (0, 0, .9), mat="rubber", color=(1, .9, .8))
    loft(m, [(-13, 0, 6, 1.6, 4), (-9, 0, 6.8, 3.9, 5.4), (-1, .1, 6, 3.8, 4.6), (5, .2, 4.4, 4.5, 3.4), (10.5, .1, 3.6, 4.2, 2.5), (13.6, -.2, 2.8, 2.2, 1.3)],
         "plastic", L, 8, "y")
    skin(m, [[(x, y - 6.6, z + y * .08) for x, y in oval(a, b, 8)] for a, b, z in ((3.7, 5.2, 9), (3.6, 5.0, 13), (4.2, 5.6, 17), (3.6, 4.9, 17), (2.6, 3.8, 9.8))], "plastic", rgb("#4f3220"))
    disc(m, (2.7, 3.9), (0, -6.6, 10.6), color=VOID, seg=8)
    ribbon(m, [(0, -1.4, 9.8), (.3, -.6, 14), (.9, 2.4, 18)], [4, 4.6, 4], (1, 0, 0), "plastic", L)
    for i in range(2):
        wire(m, [(-2.6, .4 + i * 1.9, 9.6 - i * 1.1), (2.6, 1.0 + i * 1.9, 9.8 - i * 1.1)], .35, "fabric", CREAM)
    wire(m, [(2.4, 0, 10), (5.4, 3, 3), (8, 6, .3)], .28, "fabric", CREAM)
    return dict(crush=.7, crush_scale=.12, lay=(0, 0, -62), stain=.5, angle=60)


@item(1, "Flip-flop", "rubber", "p1", ("miami", "los_angeles", "san_francisco", "hong_kong"))
def flip_flop(m):
    v = m.prism(FOOT, 1.0, (0, 0, .5), mat="plastic", color=WHITE)
    v += m.prism(FOOT, .9, (0, 0, 1.45), mat="plastic", color=TEAL)
    v += disc(m, (2.5, 3.0), (0, -8.5, 1.95), mat="plastic", color=rgb("#2f5553"), seg=8)
    v += disc(m, (3.3, 3.2), (.2, 6.5, 1.95), mat="plastic", color=rgb("#2f5553"), seg=8)
    mold(m, v, lambda c: c + Vector((0, 0, .022 * max(0, c.y - 2) ** 2 + .012 * max(0, -c.y - 4) ** 2)))
    for s in (-1, 1):
        x0 = s * 3.9
        if s > 0:
            pts = [(-.8, 8.4, 3), (.4, 6, 5), (2.6, 2.4, 5), (3.6, -1.2, 2.2)]
        else:       # this side has pulled out
            pts = [(-.8, 8.4, 3), (-2.2, 6.4, 5.4), (-4.8, 4, 7.4), (-7.6, 1.4, 7.0)]
        m.tube(pts, [.55, .6, .7, .6], "rubber", (.95, .95, .95), 5, False)
    m.cyl(.5, 2, (-.8, 8.4, 2.6), mat="rubber", color=(.9, .9, .9), seg=5)
    disc(m, .5, (-3.4, -1.2, 1.97), color=VOID, seg=5)
    return dict(lay=(-14, -8, -20), stain=.55)


@item(1, "Face mask", "soft", "p.7 o.3", up=1.15)
def face_mask(m):
    C = rgb("#7ea6b8")
    ys = [(-5.2, 0), (-3, .9), (-2.4, .3), (-.6, 1.3), (0, .7), (1.8, 1.4), (2.4, .8), (4.6, .4), (5.2, 0)]
    V = [(-9 + 18 * i / 4, y, z) for y, z in ys for i in range(5)]
    Q = [[j * 5 + i, j * 5 + i + 1, j * 5 + i + 6, j * 5 + i + 5] for j in range(8) for i in range(4)]
    v = m.poly(V, Q, "plastic", rgb("#8fb8ca"))
    dye(m, v, lambda c, n: abs(c.y) > 4.6, WHITE, "plastic")
    v += m.poly(V, [q[::-1] for q in Q], "plastic", WHITE, loc=(0, 0, -.12))
    mold(m, v, lambda c: c + Vector((0, 0, 4.4 * math.cos(c.x / 9 * 1.45) * (1 - (c.y / 9) ** 2))))
    for s in (-1, 1):
        wire(m, [(s * 8.8, 4.8, .9), (s * 12.5, 5.5 + s, 1.6), (s * (15 + s), 1 * s, .5), (s * 12.5, -4.6, .3), (s * 8.8, -4.8, .9)], .26, "fabric", WHITE)
    return dict(crush=.8, crush_scale=.13, stain=.55, lay=(-14, 6, 20), angle=30)


@item(1, "Dead light bulb", "glass", "g.7 m.3", up=1.7)
def light_bulb(m):
    v = m.lathe([(.5, 0), (1.0, .5), (1.4, 1.0), (1.25, 1.35), (1.45, 1.7), (1.25, 2.05), (1.45, 2.4), (1.35, 3.0), (1.6, 3.6), (2.9, 6.4), (3.2, 8.2), (2.6, 10.3), (1.2, 11.4), (0, 11.6)],
                mat="plastic", color=rgb("#c9c6b4"), seg=10, gloss=.75)
    dye(m, v, lambda c, n: c.z < 3.1, BRASS, "steel", .3)
    dye(m, v, lambda c, n: c.z < .9, BLACK, "plastic")
    dye(m, v, lambda c, n: c.z > 11, rgb("#3e3a34"), "plastic", .7)
    return dict(lay=(-76, 0, 38), stain=.35)


@item(1, "Spray can", "metal", "m.85 p.15", up=1.15)
def spray_can(m):
    v = m.lathe([(2.9, .3), (3.25, 0), (3.25, .7), (3.1, .9), (3.1, 6), (3.1, 14), (3.1, 16.4), (3.25, 16.8), (2.9, 17.4), (1.4, 18.6), (1.1, 19)], mat="paint", color=PURPLE, seg=10)
    dye(m, v, lambda c, n: c.z > 16.4 or c.z < .9, TIN, "steel", .3)
    dye(m, v, lambda c, n: 6 < c.z < 14 and not 40 < ang(c) < 130, rgb("#d4d0c4"), "paint")
    m.cyl(.8, 1.5, (0, 0, 19.7), mat="plastic", color=WHITE, seg=6)
    for a, L in ((-70, 5), (-100, 9), (-130, 3.5)):
        c, s = math.cos(R(a)), math.sin(R(a))
        m.poly([(c * 3.2 - s * w, s * 3.2 + c * w, z) for w, z in ((-.7, 16.4), (.7, 16.4), (.3, 16 - L), (-.3, 16 - L))][::-1], [[0, 1, 2, 3]], "plastic", rgb("#c2459a"))
    return dict(lay=(-87, 0, 62), crush=.45, crush_scale=.22, stain=.4)


@item(1, "Smashed phone", "glass", "c.6 g.25 m.15", up=1.35)
def broken_phone(m):
    m.box((8, 16.5, .9), (0, 0, .5), mat="steel", color=rgb("#6c6e72"), bevel=.35)
    quad(m, 7.2, 15.6, (0, 0, 1.0), mat="plastic", color=(.03, .035, .045), gloss=.9)
    cracks(m, 9, 9.5, (1.2, -2.6, 1.06), w=.10, box=(-4.6, 2.3, -5.1, 10.3), webs=3)
    disc(m, .9, (1.2, -2.6, 1.1), mat="plastic", color=(.55, .58, .6), seg=6, jag=.3)
    m.poly([(-3.6, 7.8, 1.12), (-3.6, 3.4, 1.12), (-.4, 7.8, 1.12)], [[0, 1, 2]], "plastic", rgb("#2f5a3c"))      # board
    stud(m, (1.6, 1.2, .35), (-2.4, 6.6, 1.1), color=TIN, mat="steel")
    shard(m, 2.6, (-6.4, 7.6, .4), (6, 4, 40), "plastic", (.05, .055, .065), .3, gloss=.9)
    shard(m, 1.8, (-5.4, 2.4, .3), (4, 9, 200), "plastic", (.05, .055, .065), .3, gloss=.9)
    return dict(lay=(-44, 6, -42), stain=.12, angle=30)


@item(1, "Tangled cable", "plastic", "p.4 m.4 c.2", up=.95)
def cable_tangle(m):
    """A coiled extension lead that has sprung open."""
    O, g = rgb("#c9602a"), m.rng
    pts = [(15, 9, .6), (12.4, 6, .7)]
    for i in range(31):
        a, k = i / 31 * TAU * 2.7 + .5, i / 31
        q = 9.6 + 1.7 * math.sin(i * 2.1) - k * 1.6
        pts.append((q * math.cos(a) + 1.4 * math.sin(k * 9), q * .86 * math.sin(a), .9 + (i % 10) * .12 + 3.0 * k + 1.1 * math.sin(i * 1.3)))
    pts += [(-6, -13, .8), (-9, -17, .6)]
    m.tube(pts, .72, "plastic", O, 3, False)
    m.box((3.6, 5, 2.2), (17, 11, 1.1), (0, 0, -52), "plastic", CHAR, smooth=False)
    with m.push((-10.4, -19, 1), (0, 0, 238)):
        m.box((3.6, 2.8, 2), mat="plastic", color=CHAR, smooth=False)
        for s in (-1, 1):
            m.box((2.2, .2, .7), (2.7, s * .75, 0), mat="steel", color=BRASS, smooth=False)
    return dict(stain=.3, angle=130, lay=(-10, 0, 0))


@item(1, "Game controller", "plastic", "c.5 p.5", up=1.3)
def game_controller(m):
    o = [(-3, 3.2), (-6, 3.4), (-8, 1.4), (-9.2, -3), (-9, -6), (-7, -6.4), (-4.4, -2.6), (4.4, -2.6), (7, -6.4), (9, -6), (9.2, -3), (8, 1.4), (6, 3.4), (3, 3.2)]
    stack(m, o, [(0, .86), (1.2, 1), (2.6, .98), (3.4, .84)], "plastic", rgb("#55585e"))
    for x, y, ok in ((-3, -1.1, 1), (3, -1.1, 0)):
        m.cyl(1.35, .5, (x, y, 3.5), mat="plastic", color=BLACK, seg=8)
        if ok:
            m.cyl(1.05, 1.6, (x, y, 4.3), (12, 14, 0), "rubber", (1, 1, 1), 7, r2=1.2)
    for i, c in enumerate((RED, GREEN, BLUE, YELLOW)):
        a = i * math.pi / 2
        if i != 2:
            stud(m, (1.1, 1.1, .7), (6 + 1.35 * math.cos(a), .9 + 1.35 * math.sin(a), 3.2), (0, 0, 45), color=c, taper=.8)
        else:
            disc(m, .6, (6 + 1.35 * math.cos(a), .9 + 1.35 * math.sin(a), 3.5), color=VOID, seg=5)
    quad(m, 2.9, .9, (-6, .9, 3.75), color=BLACK)
    quad(m, .9, 2.9, (-6, .9, 3.8), color=BLACK)
    wire(m, [(0, 3, 1.4), (1, 6, .5), (5, 7.6, .4), (8, 6, 1.6), (11, 7, .4)], .35, "rubber", (1, 1, 1))
    return dict(lay=(-28, -4, -20), stain=.3, angle=45)


@item(1, "Rubber duck", "rubber", "p1", up=1.5)
def rubber_duck(m):
    Y = rgb("#d3a72b")
    v = loft(m, [(-7.6, 0, 6.6, .5, .5), (-5.6, 0, 4.9, 2.8, 2.0), (-2.4, 0, 3.5, 4.6, 3.4), (1.6, 0, 3.4, 4.8, 3.4), (4.4, 0, 3.5, 3.4, 2.7), (5.8, 0, 3.6, 1.4, 1.2)], "plastic", Y, 9, "y", gloss=.15)
    egg(m, (3.3, 3.3, 3.2), (0, 2.8, 8.9), mat="plastic", color=Y, seg=9, rings=5, gloss=.15)
    m.poly([(-1.5, 5.4, 8.6), (1.5, 5.4, 8.6), (0, 5.6, 9.5), (-1.3, 8.2, 8.5), (1.3, 8.2, 8.5), (0, 5.4, 7.7)], [[0, 3, 4, 1][::-1][::-1], [2, 1, 4], [2, 4, 3], [2, 3, 0], [5, 4, 3][::-1], [5, 1, 4][::-1], [5, 3, 0][::-1]],
           "plastic", rgb("#b8501f"), two_sided=True)
    for s in (-1, 1):
        disc(m, .75, (s * 1.75, 5.5, 9.8), (-72, 0, s * -30), "plastic", BLACK, 6, gloss=.7)
        egg(m, (.9, 2.6, 1.5), (s * 4.5, -.6, 4.2), (14, 0, s * 8), "plastic", rgb("#bb8f1f"), 5, 3)
    return dict(lay=(0, 14, 0), crush=.35, crush_scale=.3, stain=.6, stain_col=(.13, .11, .08), angle=70)


@item(1, "Lost teddy bear", "soft", "p.6 o.4")
def teddy_bear(m):
    C, D = rgb("#8f6540"), rgb("#b9966a")
    egg(m, (6.2, 5.2, 7), (0, 0, 7), mat="fabric", color=C, seg=8, rings=4)
    with m.push((.6, .4, 16.8), (6, 14, 0)):
        egg(m, (5.4, 4.9, 4.9), mat="fabric", color=C, seg=8, rings=4)
        egg(m, (2.4, 2.2, 1.9), (0, 4.2, -1), mat="fabric", color=D, seg=5, rings=3)
        disc(m, (.9, .6), (0, 6.25, -.4), (-70, 0, 0), "plastic", BLACK, 5)
        disc(m, .85, (-2.0, 4.5, 1.5), (-68, 0, 12), "plastic", BLACK, 6, gloss=.8)
        wire(m, [(2, 4.6, 1.4), (2.2, 5.6, .6), (2.5, 5.2, -.8)], .14, "fabric", BLACK)
        for s in (-1, 1):
            egg(m, (2.1, 1.2, 2.1), (s * 4.3, 0, 4.2), mat="fabric", color=C, seg=5, rings=3)
    for s in (-1, 1):
        egg(m, (2.4, 5, 2.5), (s * 4.3, 5.2, 2.5), (0, 0, -s * 16), "fabric", C, 6, 3)
        disc(m, 1.6, (s * 5.7, 10.2, 2.6), (-90, 0, -s * 16), "fabric", D, 3)
    egg(m, (2.1, 2.1, 5), (-6.6, 1.2, 8.4), (0, 38, 0), "fabric", C, 6, 3)
    m.rock((2, 1.8, 2), (5.4, .6, 11), "fabric", rgb("#e2dfd6"), 6)      # torn off arm: stuffing
    return dict(lay=(12, -10, -10), stain=.6, angle=75, crush=.4, crush_scale=.2)


@item(1, "Paint tin", "metal", "m.8 p.2", up=1.05)
def paint_tin(m):
    P = rgb("#3f7f86")
    v = m.lathe([(8, 0), (8, 5), (8, 13), (8, 17.4), (8.35, 17.6), (8.3, 18.4), (6.7, 18.2), (6.7, 15.2), (0, 15.2)], mat="steel", color=TIN, seg=12)
    dye(m, v, lambda c, n: 5 < c.z < 13 and math.hypot(c.x, c.y) > 7, WHITE, "plastic")
    dye(m, v, lambda c, n: 5 < c.z < 13 and math.hypot(c.x, c.y) > 7 and 30 < ang(c) < 120, P, "plastic")
    dye(m, v, lambda c, n: c.z > 14 and math.hypot(c.x, c.y) < 7.7, P, "plastic", .4)
    for a, L, w in ((62, 13, 1.7), (92, 7, 1.3), (118, 16.8, 1.9), (150, 5, 1.2)):
        with m.push((0, 0, 0), (0, 0, a)):
            m.poly([(8.5, -w, 18.2), (8.5, w, 18.2), (8.35, w * .55, 18 - L), (8.35, -w * .55, 18 - L)][::1], [[0, 1, 2, 3][::-1]], "plastic", P, gloss=.4)
    m.tube([(0, 8.3, 14), (-6, 8.6, 10), (-10, 2, 7), (-10.4, -3, 8), (-6, -8.4, 11), (0, -8.3, 14)][:6], .3, "steel", TIN, 3, False)
    return dict(lay=(-20, 13, 15), crush=.5, crush_scale=.13, stain=.35, stain_col=(.32, .16, .08))


@item(1, "Broken plate", "stone", "g.6 o.4", up=1.2)
def broken_plate(m):
    prof = [(0, .2), (6, 0), (11.6, 2.2), (11.4, 2.6), (6, .7), (0, .8)]
    for arc, a, loc, rot in ((215, 40, (0, 0, 0), 0), (72, 0, (3.4, -3.2, .5), -40), (34, 0, (1.4, 4.4, .3), 352)):
        with m.push(loc, (0, 0, rot)):
            seg = max(2, round(arc / 27))
            v = m.lathe(prof, (0, 0, 0), (0, 0, a), "plastic", WHITE, seg, cap=False, arc=arc, gloss=.35)
            dye(m, v, lambda c, n: math.hypot(c.x, c.y) > 7 and n.z > 0, rgb("#3d5f86"), "plastic", .35)
            for e in (a, a + arc):      # broken edges
                with m.push((0, 0, 0), (0, 0, e)):
                    m.poly([(r, 0, z) for r, z in prof], [list(range(6))], "plaster", rgb("#b8b0a0"), two_sided=True)
    disc(m, 3.4, (-1, 1, .84), mat="plastic", color=rgb("#7a4424"), seg=7, jag=.25)
    return dict(lay=(-10, 6, 0), stain=.4)


@item(1, "Sardine tin", "metal", "m.8 o.2", ("portland", "san_francisco", "miami", "hong_kong"), up=1.5)
def sardine_tin(m):
    o = oval(7, 4.8, 12, .6)
    v = tray(m, o, 2.8, .25, "steel", TIN, 1.0)
    dye(m, v, lambda c, n: abs(n.z) < .3 and max(abs(c.x) / 7, abs(c.y) / 4.8) > .78 and c.z < 2, rgb("#a8562a"), "paint")
    disc(m, (6.3, 4.2), (0, 0, 1.1), mat="plastic", color=rgb("#6e5420"), seg=10, gloss=.7)
    # peeled lid rolled back
    c = [(5.0 + 1.5 * math.cos(a), 0, 4.2 + 1.5 * math.sin(a)) for a in (-1.4, -.2, 1, 2.2, 3.5, 4.8)]
    ribbon(m, [(6.7, 0, 2.8)] + c, 8.6, (0, 1, 0), "steel", TIN, YELLOW)
    for i, y in enumerate((-1.8, 1.5)):
        with m.push((-.8, y, 1.6), (0, 0, i * 8 - 4)):
            loft(m, [(-5, 0, 0, .3, .3), (-3, 0, 0, 1.4, .9), (1, 0, 0, 1.5, 1.0), (4, 0, 0, .5, .4)], "plastic", rgb("#77868a"), 6, "x", gloss=.5)
            m.prism([(3.8, 0), (6, -1.5), (5.4, 0), (6, 1.5)], .2, mat="plastic", color=rgb("#5c686b"), smooth=False)
    return dict(lay=(-8, 6, 0), crush=.3, crush_scale=.25, stain=.4, stain_col=(.33, .17, .08))


@item(1, "Unspooled cassette", "plastic", "p.8 c.2", up=1.9)
def cassette(m):
    C = rgb("#4a4a4e")
    m.box((10, 6.4, 1.1), (0, 0, .8), mat="plastic", color=C, bevel=.15, smooth=False)
    quad(m, 8.8, 4.0, (0, .7, 1.37), mat="plastic", color=rgb("#c9b98f"))
    quad(m, 8.8, .8, (0, 2.0, 1.4), mat="plastic", color=ORANGE)
    quad(m, 5.6, 1.7, (0, .2, 1.41), mat="plastic", color=VOID, gloss=.5)
    for s in (-1, 1):
        disc(m, .95, (s * 2.05, .2, 1.44), mat="plastic", color=WHITE, seg=8)
        disc(m, .5, (s * 2.05, .2, 1.47), color=VOID, seg=6)
    g = m.rng
    pts = [(-2, -3.1, .8), (-3, -5, 1.6), (0, -7, .6), (3, -5.6, 2.2), (1, -4.4, 1), (-2, -7.6, 2), (-6, -6, .4), (-7.4, -2, 1.8), (-8.4, 1, .4), (-7, -4.6, 2.6), (-3, -9, .3), (2, -8.6, 1.4), (5.4, -6, .3), (8, -7, .8)]
    ribbon(m, pts, .75, (.35, .5, .8), "plastic", rgb("#3a2418"), gloss=.6)
    return dict(lay=(-26, 5, -40), stain=.2, angle=60)


@item(1, "Toilet roll", "soft", "o1", up=1.4)
def toilet_roll(m):
    P = rgb("#d9d5ca")
    v = m.lathe([(5.4, 0), (5.7, .5), (5.6, 9.4), (5.2, 10), (2.2, 10), (2.0, 0)], mat="plastic", color=P, seg=14, cap=False)
    m.poly([(r * math.cos(TAU * i / 14), r * math.sin(TAU * i / 14), 0) for r in (2.0, 5.4) for i in range(14)],
           [[i, (i + 1) % 14, 14 + (i + 1) % 14, 14 + i] for i in range(14)], "plastic", P)
    dye(m, v, lambda c, n: math.hypot(c.x, c.y) < 2.4 and 0 < c.z < 9.9, KRAFT, "cardboard")
    ribbon(m, [(5.65, 0, 5), (5.8, 4, 5), (5.4, 9, 5), (6.2, 13, 5), (5.0, 17, 5.4)], [9.6, 9.6, 9.4, 9, 8], (0, 0, 1), "plastic", P)
    return dict(lay=(0, 90, 25), crush=.55, crush_scale=.16, stain=.6, stain_col=(.3, .24, .17), angle=40)


# ==== TIER 2 ==============================================================
@item(2, "Car tyre", "rubber", "p.8 m.2", up=.98)
def car_tyre(m):
    n = 21
    prof = [(20, -7), (25, -9.8), (30.5, -9.6), (33.4, -7.2), (33.8, -2.6), (31.4, -1.6), (31.4, 1.6), (33.8, 2.6), (33.4, 7.2), (30.5, 9.6), (25, 9.8), (20, 7)]
    rings = [[(r * math.cos(TAU * i / n), r * math.sin(TAU * i / n), z) for i in range(n)] for r, z in prof]
    v = skin(m, rings, "rubber", (1.0, 1.0, 1.0), closed=True)
    dye(m, v, lambda c, n: math.hypot(c.x, c.y) < 28 and abs(c.z) < 6.5, (.45, .45, .45))
    dye(m, v, lambda c, n: abs(c.z) < 2.4 and math.hypot(c.x, c.y) > 29, (.25, .25, .25))      # tread groove
    return dict(lay=(-38, 8, -25), crush=2.2, crush_scale=.03, stain=.15, angle=34)


@item(2, "Bin bag", "soft", "p.4 o.6")
def trash_bag_black(m):
    C = rgb("#232326")
    _bag(m, [(16, 0, .1), (25, 3, .2), (28, 11, .3), (26, 21, .45), (19, 30, .8), (9.5, 36, 1.4), (3.4, 38.5, 1), (3.6, 40.5, 1), (9, 47, 2.2), (6, 49, 2)], 16, "plastic", C, .10, gloss=.55)
    m.torus(3.6, 1.1, (0, 0, 39.5), mat="plastic", color=C, seg=8, tseg=4)
    # split seam with rubbish pushing out
    disc(m, (6, 8), (11, 21, 14), (-68, 0, -26), "organic", rgb("#8a7a5c"), 9, .25)
    m.box((7, 5, 9), (12, 22, 15), (30, 40, 10), "cardboard", KRAFT, smooth=False)
    m.cyl(3, 9, (8, 23.5, 9), (60, 30, 0), "paint", RED, 7)
    return dict(crush=5.5, crush_scale=.045, lay=(0, 9, 10), stain=.2, angle=38)


@item(2, "Tied kitchen bag", "soft", "p.4 o.6")
def trash_bag_white(m):
    C = rgb("#c9cac4")
    v = _bag(m, [(13, 0, .1), (19, 3, .2), (20, 12, .3), (17, 23, .5), (12, 32, .9), (5, 38, 1.4), (2.4, 40, 1)], 14, "plastic", C, .11, gloss=.35)
    for s in (-1, 1):       # rabbit-ear knot
        ribbon(m, [(0, 0, 39), (s * 5, 2, 45), (s * 11, 3, 47), (s * 13, 4, 42)], [3, 7, 8, 3], (0, 1, .2), "plastic", C, ridge=1.6, gloss=.35)
        wire(m, [(s * 1, 2, 39), (s * 7, 6, 36), (s * 10, 12, 27), (s * 8, 14, 22)], .7, "plastic", RED)
    m.torus(3, 1.1, (0, 0, 39.4), mat="plastic", color=RED, seg=8, tseg=4)
    disc(m, (8, 5), (0, 19.6, 6), (-84, 0, 0), "dirt", rgb("#6b4a26"), 9, .3, gloss=.3)
    return dict(crush=4.5, crush_scale=.055, lay=(-14, 5, 20), stain=.45, stain_col=(.28, .2, .1), angle=38)


@item(2, "Cardboard box", "soft", "o1")
def cardboard_box(m):
    x, y, h = 25, 19, 30
    A, B = KRAFT, rgb("#8d6d4c")
    c = [(-x, -y), (x, -y), (x, y), (-x, y)]
    for i in range(4):
        a, b = c[i], c[(i + 1) % 4]
        panel(m, (*a, 0), (*b, 0), (*b, h), (*a, h), "cardboard", A, 4, 3, B)
    panel(m, (-x, -y, .1), (x, -y, .1), (x, y, .1), (-x, y, .1), "cardboard", B, 2, 2)
    panel(m, (-x, y, h), (x, y, h), (x - 1, y + 17, h - 5), (-x + 1, y + 16, h - 9), "cardboard", A, 3, 2, B)
    panel(m, (-x, -y, h), (x, -y, h), (x - 1, -y - 6, h + 16), (-x + 1, -y - 9, h + 14), "cardboard", A, 3, 2, B)
    panel(m, (x, -y, h), (x, y, h), (x + 14, y - 1, h - 12), (x + 15, -y + 1, h - 9), "cardboard", A, 2, 2, B)
    panel(m, (-x, -y, h), (-x, y, h), (-x + 9, y - 1, h + 13), (-x + 8, -y + 1, h + 15), "cardboard", A, 2, 2, B)
    for s in (1,):
        quad(m, 7, 26, (0, s * (y + .3), h / 2), F, "plastic", rgb("#b59a66"), gloss=.3)
        quad(m, 13, 8, (-13, s * (y + .35), 20), F, "cardboard", WHITE)
    m.rock((10, 7, 7), (-8, -4, 7), "fabric", rgb("#8d908a"), 8)
    return dict(crush=4, crush_scale=.035, stain=.55, lay=(0, 0, 12), angle=24)


@item(2, "Milk crate", "plastic", "p1")
def milk_crate(m):
    C, w, h = rgb("#2f5f8c"), 17, 28
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        m.box((3, 3, h), (sx * w, sy * w, h / 2), mat="plastic", color=C, smooth=False)
    for i in range(4):
        with m.push((0, 0, 0), (0, 0, i * 90)):
            for z, t in ((1.5, 3), (10, 1.6), (18, 1.6), (h - 1.2, 3)):
                if (i, z) == (0, 18):
                    m.box((14, 1.4, t), (-9.5, w, z + .8), (0, 8, 0), "plastic", C, smooth=False)
                    continue
                m.box((w * 2, 1.6, t), (0, w, z), mat="plastic", color=C, smooth=False)
            for x in (-6, 6):
                if i == 0 and x > 0:
                    m.box((1.6, 1.4, 13), (x + 1, w, 8), (0, 9, 0), "plastic", C, smooth=False)
                    continue
                m.box((1.6, 1.4, h - 3), (x, w, h / 2), mat="plastic", color=C, smooth=False)
    for i in (-1, 0, 1):
        m.box((w * 2, 1.6, 1.2), (0, i * 9, 1), mat="plastic", color=C, smooth=False)
        m.box((1.6, w * 2, 1.2), (i * 9, 0, 1), mat="plastic", color=C, smooth=False)
    return dict(lay=(-24, 16, 14), crush=1.6, crush_scale=.03, stain=.35)


@item(2, "Cracked bucket", "plastic", "p.9 m.1")
def plastic_bucket(m):
    C = rgb("#b8912f")
    v = m.lathe([(11, 0), (12.6, 12), (14.2, 24), (15.4, 24.4), (15.4, 27), (14.2, 27.2), (11.4, 6), (10.6, 1.4), (0, 1.4)], mat="plastic", color=C, seg=16)
    disc(m, 11.5, (0, 0, 5.4), mat="plaster", color=rgb("#a5a49c"), seg=12)       # set cement
    dye(m, v, lambda c, n: c.z < 24 and math.hypot(c.x, c.y) < 14 and (n.z > .5 or n.x * c.x + n.y * c.y < 0) and c.z < 20, rgb("#8a6c24"), "plastic")
    for r, dz in ((3, -9), (4, -9), (5, -9), (2, -8)):          # missing bite of the rim
        for i in (3, 4):
            v[r * 16 + i].co.z += dz * .01
    m.tube([(0, 15.4, 24.6), (-9, 16, 17), (-15.6, 12, 11), (-18.6, 0, 9), (-15.6, -12, 11), (-9, -16, 17), (0, -15.4, 24.6)], .45, "steel", TIN, 4, False)
    m.tube([(-18.0, 5, 9.2), (-18.8, 0, 9), (-18.0, -5, 9.2)], 1.2, "plastic", WHITE, 6, False)
    m.poly([(12.8, -3, 12), (13.3, -2.2, 17), (13.0, 1, 11), (13.6, 1.4, 19), (13.35, -.4, 15)], [[0, 4, 1], [0, 2, 4], [2, 3, 4]], "plastic", VOID, two_sided=True)
    return dict(lay=(0, 66, -40), crush=1.3, crush_scale=.05, stain=.45, angle=45)


@item(2, "Fuel can", "metal", "m.9 p.1", volatile=True)
def jerry_can(m):
    C = rgb("#5a6341")
    m.box((34, 15, 42), (0, 0, 21), mat="paint", color=C, bevel=2.6, cuts=1, dent=1.6, dent_scale=.09)
    for s in (-1, 1):
        for a in (-1, 1):
            m.box((3.2, 1.8, 36), (0, s * 7.4, 20), (0, a * 36, 0), "paint", [c * .86 for c in C], smooth=False)
        m.box((27, 1.2, 1.8), (0, s * 7.7, 35.5), mat="paint", color=[c * .8 for c in C], smooth=False)
    for y in (-4.6, 0, 4.6):
        m.tube([(-8.6, y, 41), (-7, y, 47), (6, y, 47), (8, y, 41)], .95, "paint", C, 5, False)
    m.cyl(3.1, 6, (13.5, 0, 43.5), (0, 24, 0), "steel", TIN, 9)
    m.box((5, 6.6, 1.8), (15.6, 0, 47), (0, 24, 0), "rust", RUST, smooth=False)
    return dict(lay=(-74, 8, 30), stain=.4, stain_col=(.35, .16, .07), angle=40)


@item(2, "Burnt toaster", "metal", "m.75 c.15 p.1", up=1.15)
def toaster(m):
    v = loft(m, [(-14, 0, 9.5, 7, 7.5), (-13, 0, 9.5, 8.4, 8.6), (0, 0, 9.5, 8.4, 8.6), (13, 0, 9.5, 8.4, 8.6), (14, 0, 9.5, 7, 7.5)], "steel", rgb("#dcdedc"), 14, "x", p=.62, gloss=.55)
    dye(m, v, lambda c, n: abs(c.x) > 13, BLACK, "plastic")
    m.box((27, 15.6, 2), (0, 0, 1.2), mat="plastic", color=BLACK, smooth=False)
    for y in (-3.3, 3.3):
        quad(m, 22, 3.2, (0, y, 18.2), mat="paint", color=VOID)
    T = [(-5, 0), (5, 0), (5.2, 6), (4.4, 8.4), (-4.4, 8.4), (-5.2, 6)]
    m.prism(T, 1.7, (-1, 3.3, 15.5), (90, 0, 0), "plastic", rgb("#3a2415"), smooth=False)
    m.prism(T, 1.7, (1, -3.3, 13.4), (90, 6, 0), "plastic", rgb("#a06a34"), smooth=False)
    m.box((2.2, 4, 1.8), (15, 0, 13), mat="plastic", color=BLACK, smooth=False)
    quad(m, 1.0, 9, (14.15, 0, 9.4), (90, 0, 90), "paint", VOID)
    m.cyl(1.8, 1.4, (14.6, 4.6, 5), axis="x", mat="plastic", color=CREAM, seg=8)
    m.tube([(-14, 0, 3), (-20, 3, 1), (-23, 10, .8), (-17, 14, .8), (-9, 13, .8), (-3, 17, .8)], .55, "rubber", (.95, .95, .95), 4, False)
    m.box((3.4, 2.4, 2.4), (-1.4, 18, 1), (0, 0, 40), "plastic", BLACK, smooth=False)
    return dict(lay=(-7, 9, 14), crush=1.0, crush_scale=.07, stain=.45, stain_col=(.25, .14, .06), angle=40)


@item(2, "Dead keyboard", "plastic", "p.5 c.5")
def keyboard(m):
    C, K = rgb("#b3aa92"), rgb("#cfc8b2")
    m.box((46, 17, 2.2), (0, 0, 1.2), mat="plastic", color=C, taper=(.98, .93), smooth=False)
    quad(m, 43.4, 13.4, (0, -.4, 2.36), mat="plastic", color=rgb("#4a463e"))
    g = m.rng
    for r in range(4):
        x = -21 + r * .5
        for i in range(12):
            w = 3.4 if i in (0, 11) and r % 2 else 2.5
            if i == 11 and r % 2 == 0:
                w = 4.0
            x += w / 2 + .35
            if x + w / 2 > 22:
                break
            if g.random() > .17:
                stud(m, (w, 2.5, 1.5), (x, 4.6 - r * 3.0, 2.3), (g.uniform(-4, 4), g.uniform(-4, 4), g.uniform(-3, 3)) if g.random() > .1 else (24, 10, 20), color=K if 0 < i < 11 else rgb("#948c78"), taper=.8)
            x += w / 2
    stud(m, (17, 2.3, 1.4), (-1, -6.6, 2.3), (0, 3, 0), color=K, taper=.94)
    m.tube([(4, 8, 1.4), (6, 12, .6), (-2, 14, .6), (-9, 11, 1.2), (-16, 14, .6)], .45, "rubber", (1, 1, 1), 3, False)
    return dict(lay=(-22, 5, -24), stain=.5, angle=30, stain_col=(.26, .2, .12), crush=.6, crush_scale=.03)


@item(2, "Desk lamp", "metal", "m.8 g.1 p.1")
def desk_lamp(m):
    C = rgb("#a33f2c")
    m.cyl(9, 2.4, (0, 0, 1.2), mat="paint", color=C, seg=14, r2=8.2)
    a, b, c = (0, 0, 2), (-13, 0, 23), (9, 3, 36)
    for y in (-1.3, 1.3):
        wire(m, [(a[0], y, a[2]), (b[0], y, b[2])], .6, "steel", TIN, 4)
        wire(m, [(b[0], y, b[2]), (c[0], y + c[1], c[2])], .6, "steel", TIN, 4)
    for p in (a, b, c):
        m.cyl(1.7, 4.6, (p[0], p[1], p[2] + (1 if p is a else 0)), axis="y", mat="paint", color=CHAR, seg=8)
    pts = []                                                  # sprung spring
    for i in range(15):
        t = i / 14
        q = 1.3 * (1 + t * .8)
        pts.append((-11 + 9 * t + q * math.cos(i * 2.1), 2.6 + q * math.sin(i * 2.1), 24 + 6 * t))
    wire(m, pts, .26, "steel", TIN)
    with m.push((13, 3.4, 33), (0, 142, 0)):
        v = m.lathe([(2.4, -5), (3.4, -1), (4, 1), (9.5, 11), (9.1, 11), (3.4, 1.6), (0, 1.2)], mat="paint", color=C, seg=14)
        dye(m, v, lambda q, n: math.hypot(q.x, q.y) < 9.2 and n.z > .1, rgb("#c9c4b4"), "paint")
        mold(m, v, lambda q: Vector((q.x * (.8 if q.z > 5 and q.x > 0 else 1), q.y, q.z)))
        m.lathe([(1.4, 1.4), (2.4, 5), (2.2, 7), (0, 8.4)], mat="plastic", color=WHITE, seg=7, gloss=.8)
    m.tube([(-8, 0, 1.4), (-14, 3, .5), (-15, 9, .5), (-8, 12, .5), (-2, 10, .5)], .4, "rubber", (1, 1, 1), 3, False)
    return dict(lay=(-9, 0, 25), stain=.35)


@item(2, "Leaking car battery", "plastic", "m.6 p.3 c.1", up=1.2)
def car_battery(m):
    m.box((25, 17, 15), (0, 0, 7.5), mat="plastic", color=rgb("#2c2d30"), bevel=.5)
    m.box((26, 18, 4.6), (0, 0, 17), mat="plastic", color=rgb("#46484c"), bevel=.6)
    for i in range(6):
        if i != 3:
            m.cyl(1.35, .9, (-10 + i * 4, -3, 19.6), mat="plastic", color=YELLOW, seg=7)
        else:
            disc(m, 1.3, (-10 + i * 4, -3, 19.42), color=VOID, seg=7)
    for s, c in ((-1, RED), (1, BLACK)):
        m.cyl(1.9, 1.4, (s * 9.4, 5, 19.7), mat="plastic", color=c, seg=8)
        m.cyl(1.2, 3, (s * 9.4, 5, 21), mat="steel", color=TIN, seg=8, r2=1.0)
        disc(m, (3, 2.4), (s * 9.2, 5.2, 19.44), mat="plaster", color=rgb("#7fb09a"), seg=8, jag=.3)
    m.tube([(-9.4, 5, 21.6), (-13, 8, 22), (-16, 10, 15), (-15.6, 12, 6)], .9, "plastic", RED, 5, False)
    with m.push((-15.6, 12, 4), (15, 0, 0)):
        m.box((2.4, 2.2, 5), mat="steel", color=BRASS, smooth=False)
    m.tube([(-9, 0, 19), (-7, 0, 23.4), (7, 0, 23.4), (9, 0, 19)], .6, "rubber", (1, 1, 1), 4, False)
    quad(m, 17, 8, (1, 8.62, 8), F, "plastic", rgb("#c2b03a"))
    quad(m, 15, 2.4, (1, 8.7, 9.8), F, "plastic", RED)
    quad(m, 9, 1.4, (-2, 8.7, 6), F, "plastic", BLACK)
    for x, L, w in ((8, 13, 1.7), (11, 8, 1.1)):          # acid crust
        m.poly([(x - w, 9.15, 19), (x + w, 9.15, 19), (x + w * .5, 8.75, 19 - L), (x - w * .5, 8.75, 19 - L)][::1], [[0, 1, 2, 3]], "plaster", rgb("#8dbb9c"), two_sided=True)
    return dict(lay=(-5, 8, 18), crush=.7, crush_scale=.06, stain=.3, angle=40)


@item(2, "Burst suitcase", "soft", "o.4 p.4 m.2")
def suitcase(m):
    L, D = rgb("#7a4a2c"), rgb("#432a1b")
    m.box((60, 40, 9), (0, 0, 4.5), mat="plastic", color=L, bevel=1.8, cuts=1)
    with m.push((0, -20, 9), (40, 0, 0)):
        m.box((60, 40, 8), (0, 20, 5), mat="plastic", color=L, bevel=1.8, cuts=1)
        for x in (-18, 18):
            stud(m, (3.6, 38, .6), (x, 20, 9), mat="plastic", color=D)
        for x in (-27.5, 27.5):
            for y in (2.6, 37.5):
                stud(m, (7, 7, .5), (x, y, 8.9), mat="paint", color=D)
        quad(m, 12, 9, (3, 24, 9.12), (0, 0, 14), "plastic", rgb("#4a7f86"))
        disc(m, 4.2, (-7, 12, 9.12), mat="plastic", color=YELLOW, seg=8)
        for x in (-18, 18):
            m.box((5, 1.2, 4), (x, 40.4, 3), mat="steel", color=BRASS, smooth=False)
    m.box((52, 32, 5), (0, 0, 9.5), mat="fabric", color=rgb("#8c8470"), cuts=1, dent=2.6, dent_scale=.09)
    m.tube([(-8, 20, 5), (-7, 24.6, 5), (7, 24.6, 4), (8, 20, 4.6)], 1.1, "rubber", (1, .8, .6), 5, False)
    for x, w, c, z in ((-16, 17, rgb("#a8434a"), 6), (3, 15, rgb("#cfc9b4"), 3), (18, 13, rgb("#3f6690"), 7)):
        ribbon(m, [(x, 8, 12), (x + 1, 19, 13), (x + 2, 24, 9), (x + 1, 27, z), (x + 3, 34, .6)], [w, w, w * 1.05, w * .9, w * .8], (1, .1, 0), "fabric", c, ridge=2)
    return dict(crush=1.6, crush_scale=.05, stain=.45, lay=(0, 0, -18), angle=40)


@item(2, "Traffic cone", "rubber", "p1")
def traffic_cone(m):
    O = rgb("#c9531f")
    b = m.prism(oval(20, 20, 12, .45), 3, (0, 0, 1.5), mat="rubber", color=(1, 1, 1))
    v = m.lathe([(15, 3), (14, 5), (11.4, 17), (9.2, 27), (7.6, 34), (5.6, 43), (3.6, 52), (3.0, 52), (2.6, 48)], mat="plastic", color=O, seg=16)
    dye(m, v, lambda c, n: 17 < c.z < 27 or 34 < c.z < 43, rgb("#d2d0c6"), "plastic")
    dye(m, v, lambda c, n: c.z < 52 and c.z > 46 and math.hypot(c.x, c.y) < 3 or c.z == 48, VOID)

    def f(c):       # run over: flattened on one side, tip folded
        k = math.exp(-((c.z - 24) / 12) ** 2)
        if c.y > 0:
            c.y *= 1 - .75 * k
        if c.z > 30:
            t = (c.z - 30) * .032
            c = Vector((c.x + math.sin(t) * (c.z - 30) * .8, c.y, 30 + (c.z - 30) * math.cos(t)))
        return c
    mold(m, v, f)
    for x, y in ((14.5, 14.5), (-14.5, 14.5)):
        disc(m, 2, (x, y, 3.05), color=GREY, seg=6)
    return dict(lay=(0, 0, 25), crush=1.4, crush_scale=.05, stain=.45, angle=40)


@item(2, "Wrecked microwave", "metal", "m.6 c.25 g.15", up=.93)
def microwave(m):
    W = rgb("#bdb9ac")
    x, y, z = 25, 18, 28
    m.box((50, 36, 1.2), (0, 0, z), mat="paint", color=W, cuts=1, smooth=False)
    m.box((50, 36, 1.2), (0, 0, .6), mat="paint", color=W, smooth=False)
    m.box((50, 1.2, 28), (0, -y, 14), mat="paint", color=W, smooth=False)
    m.box((1.2, 36, 28), (-x, 0, 14), mat="paint", color=W, smooth=False)
    m.box((1.2, 36, 28), (x, 0, 14), mat="paint", color=W, smooth=False)
    m.box((14, 34, 27), (-17.8, 0, 14), mat="plastic", color=rgb("#4c4d50"), smooth=False)      # control column (left when facing)
    quad(m, 11, 4, (-17.8, 17.1, 23), F, "plastic", (.03, .05, .04), gloss=.7)
    for r in range(4):
        for c in range(3):
            if (r, c) != (2, 1):
                quad(m, 2.8, 2.2, (-21.4 + c * 3.6, 17.1, 17.6 - r * 3.2), F, "plastic", WHITE)
    m.box((36, 1.0, 26), (7, -16.4, 14), mat="paint", color=rgb("#8d8a80"), smooth=False)
    disc(m, 13, (7, 0, 2.4), mat="plastic", color=rgb("#8fa8a4"), seg=12, gloss=.7)
    disc(m, (8, 5), (5, 2, 2.6), mat="organic", color=rgb("#7c4a20"), seg=8, jag=.3)
    with m.push((24.6, 18, 14), (0, 9, -118)):       # door, hanging off its hinge
        for a, b, w, h in ((-34.5, 0, 3.6, 26), (-2, 0, 4, 26), (-18, 11, 36, 4), (-18, -11, 36, 4)):
            m.box((w, 2.4, h), (a, 0, b), mat="paint", color=W, smooth=False)
        with m.push((-18, 1.0, 0), F):
            m.poly([(-14.6, -9, 0), (14.6, -9, 0), (14.6, 9, 0), (4, 9, 0), (1, 2, 0), (-5, 4, 0), (-8, 9, 0), (-14.6, 9, 0)], [[0, 1, 2, 3, 4], [0, 4, 5], [0, 5, 6, 7]], "plastic", (.05, .055, .06),
                   two_sided=True, gloss=.8)
        m.box((1.8, 2, 18), (-33, 2.6, 0), mat="steel", color=TIN, smooth=False)
    return dict(lay=(-3, 5, 14), crush=1.7, crush_scale=.035, stain=.45, stain_col=(.32, .17, .08), angle=30)


@item(2, "Boombox", "plastic", "p.5 c.5")
def boombox(m):
    G = rgb("#6c6e70")
    m.box((62, 14, 26), (0, 0, 14), mat="plastic", color=G, bevel=1.4)
    quad(m, 58, 22, (0, 7.05, 14), F, "plastic", rgb("#2c2d30"))
    for s in (-1, 1):
        with m.push((s * 19.4, 7.1, 13), F):
            m.lathe([(9.6, 0), (9.4, 1.0), (8.2, .9)], mat="steel", color=TIN, seg=14, cap=False)
            if s < 0:
                m.lathe([(8.2, .8), (3.4, -.0 + .2), (2.6, .7), (0, 1.3)][::-1][::-1], mat="rubber", color=(.9, .9, .9), seg=12)
            else:       # speaker torn out
                disc(m, 8.3, (0, 0, .15), color=VOID, seg=10)
                wire(m, [(0, 0, 0), (2, 4, 5), (1, 9, 9), (3, 13, 6)], .4, "plastic", RED)
                wire(m, [(1, 0, 0), (-1, 5, 6), (-3, 10, 8), (-2, 14, 4)], .4, "plastic", BLUE)
    quad(m, 15, 8.4, (0, 7.2, 10), F, "plastic", rgb("#8b8d8e"))
    quad(m, 11, 4.6, (0, 7.3, 10.4), F, "plastic", VOID, gloss=.6)
    quad(m, 34, 3.2, (0, 7.2, 24), F, "plastic", CREAM)
    quad(m, .6, 3.2, (6, 7.3, 24), F, "plastic", RED)
    for i in range(5):
        stud(m, (2.2, 1.6, 1.4), (-5.6 + i * 2.8, 7.1, 16.6), F, color=TIN if i != 1 else RED)
    for x in (-24.5, 24.5):
        m.cyl(1.8, 1.8, (x, 7.8, 24.2), axis="y", mat="plastic", color=TIN, seg=8)
    m.tube([(-27, 0, 26), (-26, 0, 34), (26, 0, 34), (27, 0, 26)], 1.4, "plastic", CHAR, 6, False)
    wire(m, [(24, -5, 27), (32, -5, 40), (30, -7, 52)], .4, "steel", TIN, 4)
    return dict(lay=(16, 5, 12), stain=.35, angle=40, crush=.7, crush_scale=.04)


@item(2, "Broken crate", "wood", "o.95 m.05")
def wooden_crate(m):
    s, g = 25, m.rng
    W = [WOOD, rgb("#a98a60"), rgb("#7c6044"), rgb("#8d7c64")]
    for x in (-1, 1):
        for y in (-1, 1):
            m.box((5, 5, 48), (x * (s - 2.5), y * (s - 2.5), 24), mat="wood", color=W[2], smooth=False)
    for i in range(4):
        with m.push((0, 0, 0), (0, 0, i * 90)):
            for j, z in enumerate((5.5, 17.8, 30.2, 42.5)):
                if (i, j) == (0, 2):       # snapped
                    m.box((20, 1.8, 10.5), (-15, s + .8, z - 1), (0, 9, 0), "wood", W[1], smooth=False)
                    continue
                if (i, j) in ((3, 1), (1, 3)):
                    continue
                m.box((50, 1.8, 10.8), (0, s + .8, z), (0, g.uniform(-2.5, 2.5), 0), "wood", W[(i + j) % 4], smooth=False)
            if i % 2 == 0:
                m.box((60, 1.6, 7), (0, s + 2.4, 24), (0, 40, 0), "wood", W[2], smooth=False)
    m.box((50, 50, 1.6), (0, 0, 1.4), mat="wood", color=W[0], smooth=False)
    for y in (-17, -2):
        m.box((52, 13, 1.8), (g.uniform(-2, 2), y, 48.8), (0, 0, g.uniform(-3, 3)), "wood", W[1], smooth=False)
    m.box((46, 12, 1.8), (6, 20, 50.5), (6, -7, 24), "wood", W[3], smooth=False)
    v = m.rock((15, 15, 9), (0, 4, 10), "fabric", rgb("#a58f5c"), 9)
    return dict(lay=(-5, 4, 14), crush=1.2, crush_scale=.03, stain=.4)


@item(2, "Gas cylinder", "metal", "m1", volatile=True)
def gas_cylinder(m):
    C = rgb("#5e8394")
    m.lathe([(10, 0), (13, .2), (13, 5), (12, 5)], mat="rust", color=RUST, seg=12, cap=False)
    v = m.lathe([(8, 3.4), (14, 6.5), (15.4, 11), (15.4, 22), (15.9, 23), (15.4, 24), (15.4, 38), (13.6, 43), (7, 46.6), (3, 47.4)], mat="paint", color=C, seg=16, dent=1.2, dent_scale=.08)
    dye(m, v, lambda c, n: 24 < c.z < 38 and 40 < ang(c) < 140, ORANGE, "paint")
    for i in range(3):      # guard collar with gaps
        with m.push((0, 0, 0), (0, 0, i * 120 + 20)):
            ribbon(m, [(10 * math.cos(R(a)), 10 * math.sin(R(a)), 48.5) for a in (0, 30, 60, 88)], 10, (0, 0, 1), "paint", C)
    m.cyl(2.2, 5, (0, 0, 49), mat="steel", color=BRASS, seg=8)
    m.cyl(3.4, 1.6, (0, 0, 53), mat="plastic", color=RED, seg=8)
    m.cyl(1.4, 5, (0, 4, 49.4), axis="y", mat="steel", color=BRASS, seg=6)
    return dict(lay=(-83, 0, 38), stain=.45, stain_col=(.35, .15, .06), angle=45)


@item(2, "Fire extinguisher", "metal", "m.8 p.2")
def fire_extinguisher(m):
    v = m.lathe([(7.4, 0), (8, 1.4), (8, 14), (8, 30), (8, 38), (6.4, 43), (2.6, 45.6), (2.4, 47)], mat="paint", color=RED, seg=14)
    dye(m, v, lambda c, n: 14 < c.z < 30 and not 45 < ang(c) < 190, rgb("#cfc8b4"), "plastic")
    dye(m, v, lambda c, n: c.z < 1.4, BLACK, "rubber")
    for x, c in ((-3.4, BLACK), (0, BLACK), (3.4, BLACK)):
        quad(m, 5, 2.2, (-8.12, x, 25), (0, -90, 0), "plastic", c)
    quad(m, 1.6, 9, (-8.12, 0, 18.4), (0, -90, 0), "plastic", DKRED)
    m.cyl(2.7, 5, (0, 0, 49), mat="steel", color=TIN, seg=8)
    m.box((14, 2.2, 1.4), (-5, 0, 52), (0, 10, 0), "paint", CHAR, smooth=False)
    m.box((15, 2.2, 1.4), (-5, 0, 56.4), (0, 24, 0), "paint", CHAR, smooth=False)
    m.cyl(1.7, 1.2, (0, 3, 49), axis="y", mat="steel", color=WHITE, seg=8)
    m.torus(1.6, .3, (1.5, -3, 53), (90, 0, 0), mat="steel", color=YELLOW, seg=7, tseg=3)
    m.tube([(2.6, 0, 49), (8, 0, 48.6), (12, .4, 45), (13, 1, 38), (12.4, 2, 28), (10.4, 5, 19)], 1.1, "rubber", (1, 1, 1), 5, False)
    m.lathe([(2.2, 0), (1.2, 9)], (9.0, 7.4, 11), (16, 9, 0), "plastic", BLACK, 7)
    mold(m, v, lambda c: c + Vector((-3.2 * math.exp(-((c.z - 24) / 7) ** 2) if c.x > 3 else 0, 0, 0)))
    return dict(lay=(-86, 0, 72), stain=.35, angle=45)


@item(2, "Snapped laptop", "metal", "c.65 g.15 m.2", up=1.15)
def laptop(m):
    C = rgb("#8f9296")
    m.box((36, 25, 1.8), (0, 0, 1), mat="steel", color=C, bevel=.5)
    quad(m, 32, 12.4, (0, -4.6, 1.94), mat="plastic", color=rgb("#232427"))
    g = m.rng
    for r in range(4):
        for i in range(11):
            if g.random() > .16:
                quad(m, 2.35, 2.35, (-14.4 + i * 2.88, -9 + r * 2.9, 2.0 + g.random() * .3), (g.uniform(-9, 9), 0, 0), "plastic", rgb("#4a4b50"))
    quad(m, 10, 6.6, (0, 7, 1.95), mat="steel", color=rgb("#747679"))
    with m.push((1.4, -12.6, 2.2), (112, 0, 4)):
        with m.push((0, 12.6, 0)):
            m.box((36, 25, 1.0), mat="steel", color=C, bevel=.4)
            quad(m, 33.4, 21.6, (0, .4, -.56), (180, 0, 0), "plastic", (.03, .035, .05), gloss=.85)
            cracks(m, 10, 19, (-5, -2, -.62), (180, 0, 0), w=.2, box=(-11.6, 21.6, -9, 12), webs=2)
            m.poly([(16.7, 11.2, -.7), (16.7, 2, -.7), (8, 11.2, -.7)], [[0, 1, 2]], "plastic", rgb("#5d8f7c"))
    wire(m, [(-17, -11, 1.4), (-22, -9, 3), (-24, -3, .6), (-22, 2, .5)], .3, "plastic", RED)
    wire(m, [(-17, -11, 1.4), (-20, -12, 4), (-25, -9, 2), (-26, -4, .5)], .3, "plastic", YELLOW)
    return dict(lay=(-4, 6, -10), stain=.25, angle=35)


@item(2, "Cracked hard hat", "plastic", "p1", up=1.15)
def hard_hat(m):
    Y = rgb("#cfa02a")
    with m.push(scale=(1, 1.2, 1)):
        v = m.lathe([(13.4, 0), (13.4, 1.0), (12, 1.4), (11.6, 6), (9.4, 11), (5, 14.2), (0, 15)], mat="plastic", color=Y, seg=16, cap=False, gloss=.12)
        i = m.lathe([(12.9, 0), (11.2, 1.4), (10.8, 6), (8.6, 10.4), (0, 14)], mat="plastic", color=CHAR, seg=12, cap=False)
        for f in {f for q in i for f in q.link_faces}:
            f.normal_flip()
    mold(m, v, lambda c: Vector((c.x * .82, c.y + (3.6 * (1 - (c.x / 13.4) ** 2) if c.y > 10 and c.z < 1.3 else 0), c.z)))
    mold(m, i, lambda c: Vector((c.x * .82, c.y, c.z)))
    for x in (-4, 0, 4):
        m.tube([(x, -12.6, 6.2), (x, -9, 12 - abs(x) * .2), (x, 0, 15.2 - abs(x) * .22), (x, 9, 12 - abs(x) * .2), (x, 12.6, 6.2)], .75, "plastic", Y, 4, False)
    m.poly([(9.2, 3, 7), (8.6, 5, 9), (6.6, 4.6, 11.8), (7.2, 7, 10.2), (5, 10, 9.6), (7.8, 6.6, 9.1)], [[0, 5, 1], [1, 5, 3], [1, 3, 2], [3, 5, 4]], "plastic", VOID, two_sided=True)
    quad(m, 6, 3.4, (0, 14.5, 5.2), (-78, 0, 0), "cardboard", WHITE)
    m.tube([(-9, 2, 1), (-11, 5, -3), (-6, 9, -5), (3, 8, -4)], .5, "fabric", (.3, .3, .3), 4, False)
    return dict(lay=(26, 10, 200), stain=.4, angle=60, crush=.4, crush_scale=.08)


@item(2, "Broken umbrella", "soft", "p.6 m.4", up=.94)
def broken_umbrella(m):
    C, D = rgb("#9a2f35"), rgb("#6a2329")
    n, r = 8, 40
    tip = lambda i, q: (r * q * math.cos(TAU * i / n), r * q * math.sin(TAU * i / n), 60 - 17 * q ** 2.0)
    for i in range(n):
        if i == 2:
            continue
        j = i + 1
        a, b, c, d = tip(i, .55), tip(j, .55), tip(j, 1), tip(i, 1)
        mid = Vector(c).lerp(Vector(d), .5) * .93 + Vector((0, 0, 2))
        if i == 3:
            c = mid = Vector((a[0] * .9, a[1] * .9, a[2] - 22))      # flap hanging loose
        Q = [[0, 1, 2], [1, 3, 5], [1, 5, 2], [2, 5, 4]]
        P = [(0, 0, 60.5), a, b, d, c, mid]
        m.poly(P, Q, "plastic", C if i % 2 else rgb("#b04a48"))
        m.poly([Vector(p) - Vector((0, 0, .3)) for p in P], [q[::-1] for q in Q], "plastic", D)
    for i in range(n):
        e = tip(i, 1.02)
        k = tip(i, .55)
        if i in (2, 3):
            e = (k[0] * 1.1, k[1] * 1.3, k[2] + (16 if i == 2 else -20))
        wire(m, [(0, 0, 59.5), (k[0], k[1], k[2] - .8), e], .4)
        wire(m, [(0, 0, 40), (k[0] * .9, k[1] * .9, k[2] - 1)], .3)
    m.tube([(0, 0, 66), (0, 0, 30), (2, 0, 2), (3, 0, -4)], .7, "steel", TIN, 5, False)
    m.cyl(1.7, 3, (0, 0, 40), mat="plastic", color=BLACK, seg=6)
    m.tube([(2, 0, -2), (3.4, 0, -9), (5, 0, -14), (9, 0, -16), (12.6, 0, -13), (12.4, 0, -9)], 1.7, "wood", BROWN, 6, False)
    return dict(lay=(108, 0, 160), stain=.35, crush=1.4, crush_scale=.04, angle=30)


# ==== TIER 3 ==============================================================
@item(3, "Smashed television", "glass", "c.35 g.35 p.2 m.1")
def crt_tv(m):
    W, S = rgb("#6d4c33"), rgb("#3c3a38")
    m.box((74, 30, 56), (0, 12, 30), mat="wood", color=W, bevel=1.5, cuts=1)
    m.prism([(-34, -24), (34, -24), (34, 24), (-34, 24)], 24, (0, -14, 31), (90, 0, 0), "plastic", S, scale_top=.62, smooth=False)
    quad(m, 70, 52, (0, 27.1, 30), F, "plastic", rgb("#8a8478"))
    # picture tube: bulging glass round a jagged hole
    cx, cz = -8, 31
    n = 16
    out = oval(25, 20.5, n, .55)
    g = m.rng
    hole = [(x * q, y * q) for (x, y), q in zip(oval(25, 20.5, n, .8), [.62, .3, .74, .42, .66, .25, .5, .34, .7, .45, .8, .36, .55, .3, .68, .4])]
    m.poly([(cx + x * 1.08, 27.3, cz + y * 1.08) for x, y in out], [list(range(n))[::-1]], "plastic", BLACK)
    m.poly([(cx + x, 27.6, cz + y) for x, y in out], [list(range(n))[::-1]], "paint", VOID)
    V = [(cx + x, 27.9, cz + y) for x, y in out] + [(cx + x, 30.4, cz + y) for x, y in hole]
    Q = [[i, n + i, n + (i + 1) % n, (i + 1) % n] for i in range(n)]
    m.poly(V, Q, "plastic", rgb("#4a5a58"), gloss=.85, smooth=False, two_sided=True)
    for x, z in ((cx - 4, cz - 6), (cx + 7, cz + 3)):
        m.box((9, 1.4, 6), (x, 27.8, z), (0, 20, 0), "plastic", rgb("#3c6b48"), smooth=False)
    wire(m, [(cx - 4, 28, cz - 6), (cx - 2, 36, cz - 9), (cx + 3, 38, cz - 20), (cx + 1, 36, cz - 29)], .5, "plastic", RED)
    wire(m, [(cx + 6, 28, cz), (cx + 8, 35, cz - 6), (cx + 7, 37, cz - 22)], .5, "plastic", YELLOW)
    # controls
    quad(m, 13, 46, (27, 27.3, 30), F, "plastic", S)
    for z in (46, 36):
        m.cyl(4, 3, (27, 28.8, z), axis="y", mat="steel", color=TIN, seg=10, r2=3.4)
        m.box((1.2, 1.6, 6.4), (27, 31, z), (0, 35, 0), "plastic", BLACK, smooth=False)
    for i in range(6):
        quad(m, 9.6, 1.1, (27, 27.4, 26 - i * 2.8), F, "paint", VOID)
    for x in (-28, 28):
        for y in (2, 22):
            m.cyl(1.8, 4, (x, y, 1), mat="wood", color=W, seg=6)
    m.cyl(6, 3, (0, 8, 59), mat="plastic", color=BLACK, seg=10, r2=4)
    wire(m, [(1, 8, 60), (22, 6, 88)], .5, "steel", TIN, 4)
    wire(m, [(-1, 8, 60), (-12, 10, 76), (-27, 13, 78)], .5, "steel", TIN, 4)
    for i in range(5):
        shard(m, 5, (g.uniform(-28, 12), g.uniform(34, 42), 1), (g.uniform(-12, 12), g.uniform(-12, 12), g.uniform(0, 360)), "plastic", rgb("#4a5a58"), .7, gloss=.8)
    return dict(stain=.35, angle=35, crush=1.2, crush_scale=.02)


@item(3, "Cracked flat TV", "glass", "c.5 g.3 p.2")
def flat_tv(m):
    m.box((118, 4, 69), (0, 0, 44), mat="plastic", color=rgb("#2a2b2e"), bevel=1, cuts=1)
    m.box((70, 6, 34), (0, -4, 38), mat="plastic", color=rgb("#232427"), bevel=2)
    quad(m, 113, 63, (0, 2.5, 44.5), F, "plastic", (.03, .034, .045), gloss=.88)
    cracks(m, 15, 58, (14, 2.9, 49), F, w=.7, box=(-70, 42, -35.5, 26.5), webs=3)
    disc(m, 5, (14, 3.0, 49), F, color=VOID, seg=9, jag=.3)
    # dead panel stripes and a lifted glass corner
    for x, w, c in ((-38, 1.1, rgb("#3f8f8a")), (-34, .7, rgb("#a03f78")), (-47, 2.2, rgb("#8a8f92"))):
        quad(m, w, 63, (x, 2.8, 44.5), F, "plastic", c)
    m.poly([(-56.5, 2.5, 76), (-56.5, 2.5, 54), (-38, 2.5, 76)], [[0, 1, 2]], "steel", rgb("#9a9c9c"), two_sided=True)
    m.poly([(-57, 3, 53), (-37, 3, 76.5), (-50, 12, 72)], [[0, 1, 2]], "plastic", (.05, .055, .07), two_sided=True, gloss=.85)
    m.box((10, 4, 14), (0, -1, 6), mat="plastic", color=BLACK, bevel=.5)
    m.box((52, 26, 2), (0, 0, 1), mat="plastic", color=rgb("#2c2d30"), bevel=.8, seg=1)
    quad(m, 8, 1.6, (0, 2.2, 11.4), F, "plastic", TIN)
    m.tube([(20, -7, 26), (26, -14, 12), (38, -16, 1), (54, -8, 1), (60, 4, 1)], .8, "rubber", (1, 1, 1), 5)
    return dict(lay=(13, 7, 8), stain=.18, angle=35, crush=.8, crush_scale=.012)


@item(3, "Office chair", "metal", "p.5 m.4 o.1")
def office_chair(m):
    B = rgb("#4c6076")
    for i in range(5):
        a = TAU * i / 5
        c, s = math.cos(a), math.sin(a)
        m.beam((c * 3, s * 3, 12), (c * 31, s * 31, 8), 5, 3.6, "plastic", CHAR, smooth=False)
        if i != 3:
            wheel(m, 3.6, 4.6, (c * 31, s * 31, 3.6), (0, 0, i * 50), seg=8, hub=CHAR)
    m.cyl(2.6, 30, (0, 0, 25), mat="steel", color=TIN, seg=9)
    m.cyl(4, 14, (0, 0, 18), mat="plastic", color=BLACK, seg=9)
    m.box((24, 24, 3), (0, 0, 41), mat="steel", color=CHAR, smooth=False)
    v = loft(m, [(42, 0, 0, 22, 21), (45, 0, 0, 25, 24), (49, 0, 0, 24, 23), (51, 0, 0, 18, 17)], "plastic", B, 14, p=.6)
    m.rock((7, 6, 3), (9, 9, 50), "fabric", rgb("#b9a468"), 8)          # foam showing
    m.box((7, 2, 36), (0, -23, 57), (-8, 0, 0), "steel", CHAR, smooth=False)
    with m.push((0, -25, 82), (84, 10, 0)):
        loft(m, [(-4, 0, 0, 18, 22), (-1.5, 0, 0, 22, 27), (2, 0, 0, 22, 27), (4, 0, 0, 17, 21)], "plastic", B, 14, p=.65)
        m.poly([(-9, 14, -4.6), (-4, 2, -4.7), (2, -10, -4.6), (6, -8, -4.7), (1, 4, -4.6), (-5, 16, -4.7)], [[0, 1, 4, 5], [1, 2, 3, 4]], "fabric", rgb("#b9a468"), two_sided=True)
    for s in (-1, 1):
        if s > 0:
            m.tube([(24, 6, 45), (29, 6, 47), (29, 4, 64), (28, -14, 64)], 1.6, "plastic", CHAR, 5, False)
            m.box((6, 25, 3.4), (28.6, -4, 66), mat="plastic", color=BLACK, bevel=1)
        else:
            m.tube([(-24, 6, 45), (-30, 7, 47), (-35, 9, 58)], 1.6, "plastic", CHAR, 5, False)
    return dict(lay=(-11, 12, -22), stain=.45, angle=45, crush=.8, crush_scale=.02)


@item(3, "Shopping trolley", "metal", "m.9 p.1")
def shopping_cart(m):
    T = rgb("#c3c6c6")
    C = [(-26, -42, 50), (26, -42, 50), (20, 42, 58), (-20, 42, 58)]          # basket floor corners
    K = [(-29, -45, 98), (29, -45, 98), (23, 50, 92), (-23, 50, 92)]            # rim corners
    P = lambda a, b, t: tuple(Vector(a).lerp(Vector(b), t))
    for a, b, nv, nh in ((1, 2, 8, 4), (3, 0, 8, 4), (2, 3, 4, 4), (0, 1, 4, 4)):
        for i in range(1, nv):
            wire(m, [P(C[a], C[b], i / nv), P(K[a], K[b], i / nv)], .62, "steel", T)
        for j in range(nh):
            t = j / nh
            wire(m, [P(C[a], K[a], t), P(C[b], K[b], t)], .7, "steel", T)
    for i in range(1, 7):
        wire(m, [P(C[1], C[2], i / 7), P(C[0], C[3], i / 7)], .62, "steel", T)
    for i in range(1, 4):
        wire(m, [P(C[0], C[1], i / 4), P(C[3], C[2], i / 4)], .62, "steel", T)
    m.tube(K, 1.5, "steel", T, 4, False, True)
    for s in (-1, 1):
        m.tube([(s * 28, -56, 100), (s * 27, -44, 82), (s * 24, -40, 48), (s * 24, -46, 16), (s * 22, 0, 15), (s * 17, 46, 15)], 1.4, "steel", GREY, 5, False)
        m.tube([(s * 23, -10, 15), (s * 20, 30, 54)], 1.2, "steel", GREY, 4, False)
        for y, x in ((-46, 24), (46, 17)):
            if (s, y) == (1, 46):
                continue
            m.box((1, 5, 9), (s * x + 3, y, 11), mat="steel", color=GREY, smooth=False)
            wheel(m, 6, 3, (s * x, y + 1, 6), (0, 0, 14 * s), seg=10)
    m.tube([(-30, -57, 100), (30, -57, 100)], 2.0, "plastic", rgb("#b2442f"), 7, False)
    # child seat flap
    m.poly([(-20, -36, 78), (20, -36, 78), (20, -44, 92), (-20, -44, 92)], [[0, 1, 2, 3]], "plastic", rgb("#b2442f"), two_sided=True)

    def f(c):      # rammed corner
        d = (c - Vector((-28, 45, 88))).length
        return c + Vector((13, -16, -9)) * max(0, 1 - d / 40)
    mold(m, list(m.cur.bm.verts), f)
    return dict(lay=(0, 97, 38), stain=.6, stain_col=(.36, .16, .07), crush=1.5, crush_scale=.02, angle=130)


@item(3, "Bent bicycle", "metal", "m.85 p.15", up=.92)
def bicycle(m):
    C = rgb("#3a9a9c")

    def wh(loc, rot, taco):
        with m.push(loc, rot):
            n = 14
            ring = lambda r: [(taco * math.sin(2 * TAU * i / n), r * math.cos(TAU * i / n), r * math.sin(TAU * i / n)) for i in range(n)]
            m.tube(ring(32), 1.9, "rubber", (1, 1, 1), 4, False, True)
            wire(m, ring(29.4), 1.0, "steel", TIN, 3, True)
            for i in range(8):
                if i == 4 and taco:
                    continue
                a = TAU * i / 8
                wire(m, [(2 if i % 2 else -2, 0, 0), (0, 29 * math.cos(a), 29 * math.sin(a))], .28, "steel", TIN)
            m.cyl(1.8, 8, axis="x", mat="steel", color=TIN, seg=4)
    wh((0, -50, 34), (0, 0, 0), 0)
    A, B, D, S, H = (0, -50, 34), (0, -8, 30), (0, 38, 74), (0, -20, 78), (0, 42, 64)
    for a, b, r in ((S, D, 1.6), (B, H, 1.9), (B, S, 1.6), (D, H, 2.1)):
        m.tube([a, b], r, "paint", C, 6, False)
    for s in (-1, 1):
        m.tube([(s * 1.5, -20, 72), (s * 4.5, -50, 34)], .9, "paint", C, 4, False)
        m.tube([(s * 2, -8, 30), (s * 4.5, -50, 34)], .9, "paint", C, 4, False)
    # fork, bars and the ruined front wheel, twisted round
    with m.push((0, 40, 69), (-6, 0, 38)):
        for s in (-1, 1):
            m.tube([(s * 3.4, 1, -6), (s * 4.5, 6, -24), (s * 4.5, 14, -36)], 1.1, "paint", C, 4, False)
        m.box((8, 3, 3), (0, 1, -6), mat="paint", color=C, smooth=False)
        wh((0, 14, -36), (0, 0, 0), 7)
        m.tube([(0, 0, 0), (0, 2, 18)], 1.4, "steel", TIN, 5, False)
        m.tube([(-28, -9, 20), (-20, 4, 19), (0, 5, 18), (20, 4, 19), (28, -9, 20)], 1.2, "steel", TIN, 5, False)
        for s in (-1, 1):
            m.tube([(s * 25, -4, 19.7), (s * 30, -13, 20.2)], 1.9, "rubber", (1, 1, 1), 5, False)
    m.tube([S, (0, -23, 88)], 1.2, "steel", TIN, 5, False)
    with m.push((0, -23, 90), (6, 14, 0)):
        loft(m, [(-14, 0, 0, 7, 2), (-9, 0, .4, 8, 2.4), (0, 0, 0, 4, 2), (12, 0, -.6, 1.8, 1.4)], "rubber", (1, .9, .8), 6, "y")
    m.cyl(8.5, .8, (4, -8, 30), axis="x", mat="rust", color=RUST, seg=12)
    m.beam((5, -8, 30), (6, -2, 14), 2, 1.4, "steel", TIN)
    m.beam((-5, -8, 30), (-6, -14, 46), 2, 1.4, "steel", TIN)
    m.box((9, 7, 2), (11, -2, 14), (0, 20, 0), "plastic", BLACK, smooth=False)
    m.box((9, 7, 2), (-11, -14, 46), (0, 20, 0), "plastic", BLACK, smooth=False)
    wire(m, [(4, -8, 38), (4.5, -30, 38), (4, -50, 38), (4, -52, 31), (4, -16, 12), (4, -6, 22)], .55, "rust", RUST)
    return dict(lay=(4, 52, -112), stain=.4, stain_col=(.36, .16, .07), angle=60, crush=1.2, crush_scale=.02)


def _drum(m, mat, color, dent):
    v = m.lathe([(26, 1), (28.4, 0), (29, 1.4), (28.2, 3), (28.2, 27), (29.4, 28.6), (28.2, 30.2), (28.2, 44), (28.2, 57), (29.4, 58.6), (28.2, 60.2), (28.2, 84), (29, 86.4), (28.4, 88), (26.6, 87.6), (26.4, 85.4)],
                mat=mat, color=color, seg=20)
    for a, r in ((60, 4), (235, 2.6)):
        m.cyl(r, 1.6, (18 * math.cos(R(a)), 18 * math.sin(R(a)), 86), mat="steel", color=GREY, seg=8)

    def f(c):
        for q, rad, amt in dent:
            d = (c - Vector(q)).length
            if d < rad:
                k = (1 - d / rad)
                c = c + Vector((-c.x, -c.y, 0)).normalized() * amt * k
        return c
    mold(m, v, f)
    return v


@item(3, "Dented oil drum", "metal", "m.95 o.05", volatile=True)
def oil_barrel(m):
    C = rgb("#2e4a72")
    v = _drum(m, "paint", C, [((26, 14, 44), 34, 17), ((-8, 28, 80), 24, 11), ((-28, -4, 20), 20, 8)])
    dye(m, v, lambda c, n: 30.2 < c.z < 57, rgb("#c2bda9"), "paint")
    dye(m, v, lambda c, n: c.z < 28 and (ang(c) + 400) % 90 < 50, RUST, "rust")
    dye(m, v, lambda c, n: c.z > 84, RUST, "rust")
    # oil weeping from the bung
    with m.push((0, 0, 88.3)):
        m.poly([(6, 14, 0), (12, 13, 0), (16, 27, 0), (9, 27.6, 0)][::1], [[0, 1, 2, 3]], "plastic", (.03, .028, .025), gloss=.9)
    return dict(lay=(-90, 0, 48), crush=1.6, crush_scale=.03, stain=.6, stain_col=(.36, .15, .06), angle=40)


@item(3, "Toxic waste drum", "metal", "m.7 o.2 c.1", up=.98, volatile=True)
def toxic_drum(m):
    Y = rgb("#c49a22")
    v = _drum(m, "paint", Y, [((22, 18, 30), 26, 10), ((-26, 12, 66), 24, 9)])
    dye(m, v, lambda c, n: 28 < c.z < 30.3 or 57 < c.z < 60.3, BLACK, "paint")
    G = rgb("#8fc02a")
    # hazard diamond with a trefoil
    with m.push((8.0, 28.0, 43.6), (-90, 0, -16)):
        m.poly([(-14, 0, -4.0), (0, -14, .3), (14, 0, -4.0), (0, 14, .3)], [[0, 1, 3], [1, 2, 3]], "paint", rgb("#eeeadb"))
        disc(m, 2, (0, 0, .7), color=BLACK, seg=6)
        for a in (30, 150, 270):
            pts = [(2.9 * math.cos(R(a - 28)), 2.9 * math.sin(R(a - 28))), (8.4 * math.cos(R(a - 30)), 8.4 * math.sin(R(a - 30))), (9.2 * math.cos(R(a)), 9.2 * math.sin(R(a))),
                   (8.4 * math.cos(R(a + 30)), 8.4 * math.sin(R(a + 30))), (2.9 * math.cos(R(a + 28)), 2.9 * math.sin(R(a + 28)))]
            m.poly([(x, y, .9 - x * x * .02) for x, y in pts], [[0, 1, 2, 3, 4]], "paint", BLACK)
    # lid burst, slime over the side
    disc(m, 25.6, (0, 0, 86.6), mat="plastic", color=G, seg=16, emit=.03)
    with m.push((-15, -20, 89.5), (13, -9, 0)):
        m.lathe([(27, 0), (28.4, .6), (27, 1.8), (22, 1.4), (0, 1.4)], mat="paint", color=Y, seg=16)
    for a, L, w in ((22, 34, 4.4), (42, 15, 3.6), (112, 74, 6.4), (134, 36, 4.4), (96, 20, 3.5)):
        with m.push((0, 0, 0), (0, 0, a)):
            z = 88.6
            P = [(25.5, -w * 1.5, z), (25.5, w * 1.5, z), (29.9, w * 1.2, z - 2), (29.9, -w * 1.2, z - 2), (30.0, w * .6, z - L * .5), (30.0, -w * .6, z - L * .5), (29.8, w * .95, z - L * .88), (29.8, -w * .95, z - L * .88), (29.8, 0, z - L)]
            m.poly(P, [[0, 3, 2, 1], [3, 5, 4, 2], [5, 7, 6, 4], [7, 8, 6]], "plastic", G, smooth=True, emit=.03)
    disc(m, (20, 13), (-13, 33, .6), mat="plastic", color=G, seg=12, jag=.22, emit=.03)
    return dict(lay=(-7, 5, 6), crush=1.2, crush_scale=.03, stain=.5, stain_col=(.36, .16, .06), angle=40)


@item(3, "Broken pallets", "wood", "o.95 m.05")
def pallet_stack(m):
    g = m.rng
    W = [rgb("#a18660"), rgb("#8a7556"), rgb("#79695a"), rgb("#94724c")]
    for k in range(3):
        with m.push((g.uniform(-5, 5), g.uniform(-4, 4), k * 14.6), (0 if k < 2 else 5, 0 if k < 2 else -4, (0, -7, 16)[k])):
            for x in (-50, 0, 50):
                m.box((9, 96, 8.6), (x, 0, 6), mat="wood", color=W[2], smooth=False)
            for i in range(6):
                y = -42 + i * 16.8
                if (k, i) in ((2, 2), (1, 5)):
                    continue
                if (k, i) in ((2, 4), (0, 5)):
                    m.box((58, 11, 1.8), (-24, y, 11.6), (0, 0, 3), "wood", W[3], smooth=False)
                    continue
                m.box((110, 12, 1.8), (g.uniform(-1.5, 1.5), y, 11.4), (0, 0, g.uniform(-1.5, 1.5)), "wood", W[(i + k) % 4], smooth=False)
            for y in (-42, 0, 42):
                m.box((110, 11, 1.7), (0, y, .9), mat="wood", color=W[1], smooth=False)
    m.box((70, 11, 1.8), (32, 40, 46), (12, -24, 40), "wood", W[0], smooth=False)
    m.box((60, 11, 1.8), (20, 62, 13), (48, 6, 12), "wood", W[3], smooth=False)
    return dict(lay=(0, 0, 12), crush=1.6, crush_scale=.018, stain=.45)


@item(3, "Cracked toilet", "stone", "g.75 p.2 m.05", up=1.05)
def toilet(m):
    W = rgb("#d3d1c6")
    v = loft(m, [(0, 0, -2, 12, 21), (3, 0, -2, 11.5, 20), (15, 0, 0, 10, 16), (24, 0, 3, 14, 20), (33, 0, 5, 18.4, 25), (37.5, 0, 5, 19, 26), (37.5, 0, 6, 13.4, 19), (30, 0, 6, 11, 15), (20, 0, 3, 5, 6)], "plastic", W, 16, gloss=.45)
    dye(m, v, lambda c, n: c.z < 32 and n.z > .3 and math.hypot(c.x, c.y - 5) < 14, rgb("#6e5a34"), "organic")
    disc(m, (9.4, 12), (0, 5, 26), mat="plastic", color=rgb("#4d4420"), seg=12, gloss=.8)
    S = rgb("#c9c3ae")
    o, i = oval(19.6, 25.6, 18, 1, 0, 6), oval(12.8, 18.2, 18, 1, 0, 6.4)
    skin(m, [[(x, y, z) for x, y in r] for r, z in ((o, 38), (o, 39.8), (i, 39.8), (i, 38))], "plastic", S, closed=True)
    m.box((27, 20, 9), (0, -22, 34.5), mat="plastic", color=W, bevel=1.5, gloss=.4)
    with m.push((2, -15, 40), (97, 0, 6)):
        m.prism(oval(19, 24, 16, 1, 0, 24), 1.6, mat="plastic", color=S)
    # cistern with a broken corner
    tk = [(-21, 0), (21, 0), (22, 26), (12, 30), (6, 25), (-3, 33), (-22, 33)]
    m.prism(tk, 1.6, (0, -19.5, 40), (90, 0, 0), "plastic", W, smooth=False, gloss=.4)
    m.prism([(-21, 0), (21, 0), (22, 33), (-22, 33)], 1.6, (0, -34, 40), (90, 0, 0), "plastic", W, smooth=False, gloss=.4)
    for s in (-1, 1):
        m.box((1.6, 14, 33 if s < 0 else 27), (s * 21, -26.8, 56.5 if s < 0 else 53.5), (0, s * 1.6, 0), "plastic", W, smooth=False, gloss=.4)
    m.box((42, 15, 2), (0, -27, 40.6), mat="plastic", color=W, smooth=False)
    m.box((40, 13, 1), (0, -27, 52), mat="plastic", color=(.10, .11, .08), smooth=False, gloss=.8)
    m.cyl(3, 22, (4, -27, 58), mat="plastic", color=BLACK, seg=8)
    m.box((24, 17, 2.6), (-11, -27, 74.6), (0, 3, 4), "plastic", W, smooth=False, gloss=.4)
    m.box((7, 2, 1.8), (-16, -18, 68), (0, 14, 0), "steel", TIN, smooth=False)
    m.box((22, 17, 2.6), (28, 14, 2), (0, 12, 40), "plastic", W, smooth=False, gloss=.4)
    wire(m, [(11, 21, 33), (8, 22, 26), (11.4, 18, 22), (8, 16, 14), (10, 13, 7)], .35, "paint", VOID)
    m.tube([(-14, -34, 44), (-18, -40, 34), (-16, -44, 16), (-22, -46, 6)], 1.1, "steel", TIN, 6)
    return dict(lay=(-4, 8, 8), stain=.5, stain_col=(.34, .25, .11), angle=50)


@item(3, "Gutted computer", "metal", "c.65 m.25 p.1", up=1.35)
def pc_tower(m):
    B = rgb("#b5ab92")
    # chassis without its left panel
    m.box((1, 46, 44), (-10, 0, 22), mat="steel", color=GREY, smooth=False)
    m.box((21, 46, 1), (0, 0, 43.6), mat="paint", color=B, cuts=1, smooth=False)
    m.box((21, 46, 1), (0, 0, .5), mat="paint", color=B, smooth=False)
    m.box((21, 1, 44), (0, -22.8, 22), mat="steel", color=GREY, smooth=False)
    m.box((22, 3, 45), (0, 24, 22), mat="plastic", color=B, bevel=.8)
    for z, c in ((38, rgb("#8c836e")), (31.5, None)):
        if c:
            m.box((16, 1, 5), (0, 25.7, z), mat="plastic", color=c, smooth=False)
        else:
            quad(m, 16, 5.4, (0, 25.6, z), F, "paint", VOID)
    m.box((16, 14, 2), (0, 32, 30), (6, 0, 0), "plastic", CHAR, smooth=False)         # tray stuck out
    disc(m, 5.6, (0, 33.6, 32.2), (6, 0, 0), "steel", (.8, .82, .85), 12, gloss=.6)
    m.cyl(1.5, .8, (5, 25.8, 22), axis="y", mat="plastic", color=GREEN, seg=8)
    m.cyl(1.0, .8, (5, 25.8, 18), axis="y", mat="plastic", color=RED, seg=6)
    for i in range(5):
        quad(m, 13, .9, (0, 25.6, 12 - i * 2), F, "paint", VOID)
    # guts, open to +X
    PCB = rgb("#2f6a45")
    m.box((.6, 27, 30), (-8.6, -6, 24), mat="plastic", color=PCB, smooth=False)
    m.box((14, 15, 9), (0, -14, 37.6), mat="steel", color=TIN, smooth=False)               # supply
    disc(m, 3.6, (7.1, -14, 37.6), (0, 90, 0), color=VOID, seg=8)
    m.cyl(5, 4, (-6, -2, 27), axis="x", mat="plastic", color=BLACK, seg=10)
    for a in range(3):
        m.box((.6, 8.6, 1.5), (-3.7, -2, 27), (a * 60, 0, 0), "steel", TIN, smooth=False)
    for i, L in enumerate((22, 16)):
        m.box((11, L, 1), (-3, -11 + (22 - L) * -.0, 15 - i * 6), (0, 4 * i, 0), "plastic", PCB if i else rgb("#3b4f7d"), smooth=False)
        m.box((4, 7, 2), (-1, -9, 16 - i * 6), mat="steel", color=GREY, smooth=False)
    for y in (6, 9):
        m.box((3.5, 1, 12), (-6.6, y, 29), mat="plastic", color=rgb("#2a5f7c"), smooth=False)
    for i in range(3):
        m.box((14, 13, 4), (0, 15.6, 10 + i * 8), mat="steel", color=rgb("#9b9d9c") if i != 1 else CHAR, smooth=False)
    for i, c in enumerate((RED, YELLOW, BLACK, BLUE, RED)):
        y = -12 + i * 2.2
        wire(m, [(3, y, 33), (8 + i, y + 2, 28 - i), (12 + i * 1.6, y + 5, 16 + i * 2), (9 + i, y + 9, 9 - i)], .5, "plastic", c)
    ribbon(m, [(-6, 4, 14), (6, 7, 14), (13, 8, 9), (16, 6, 3), (15, 10, .8)], 5, (0, 1, 0), "plastic", rgb("#a5a7a4"))
    # loose side panel leaning against it
    m.box((42, 44, 1), (40, -16, 1.4), (3, 2, 30), "paint", B, cuts=1, dent=1.5, dent_scale=.06)
    return dict(lay=(-4, 4, 12), crush=1.0, crush_scale=.03, stain=.35, angle=35)


@item(3, "Blown guitar amp", "plastic", "c.35 o.4 m.15 p.1")
def guitar_amp(m):
    m.box((72, 30, 62), (0, 0, 34), mat="plastic", color=rgb("#303033"), bevel=1.6, cuts=1)
    quad(m, 66, 40, (0, 15.1, 26), F, "plastic", rgb("#9a8a64"))
    quad(m, 66, 11, (0, 15.1, 56), F, "steel", rgb("#a39a7e"), gloss=.2)
    for i in range(7):
        if i == 4:
            disc(m, 1.0, (-27 + i * 7, 15.3, 56), F, color=VOID, seg=6)
            continue
        m.cyl(2.2, 2.6, (-27 + i * 7, 16.4, 56), axis="y", mat="plastic", color=BLACK, seg=9, r2=1.7)
    m.cyl(1.5, 1.2, (26, 15.8, 56), axis="y", mat="plastic", color=RED, seg=8)
    for x, z, w, h in ((0, 46.8, 68, 1.6), (0, 5.4, 68, 1.6), (-33.6, 26, 1.6, 42), (33.6, 26, 1.6, 42)):
        m.box((w, 1.4, h), (x, 15.6, z), mat="steel", color=TIN, smooth=False)
    # torn grille, speaker cone behind it
    with m.push((9, 15.2, 25), F):
        disc(m, (20, 16.6), (0, 0, .1), color=VOID, seg=13, jag=.10)
        m.lathe([(14.6, .3), (14, 1.3), (12.8, 1.0), (4.6, .4), (3.6, 1.2), (0, 2.6)], mat="rubber", color=(1.0, .95, .9), seg=14)
        m.lathe([(16.2, .2), (15.6, 1.6), (14.4, .8)], mat="steel", color=GREY, seg=14, cap=False)
        m.poly([(-6, -2, 1.6), (-1, -7, 1.6), (4, -9.5, 1.8), (1, -4, 1.8), (-3, .5, 1.6)], [[0, 1, 2, 3, 4]], "paint", VOID)
    ribbon(m, [(-9, 15.6, 38), (-13, 20, 32), (-10, 23, 22), (-14, 24, 12)], [15, 13, 10, 4], (1, 0, .3), "plastic", rgb("#9a8a64"), rgb("#5e5340"))
    for sx in (-1, 1):
        for sz in (4.5, 63.5):
            m.box((8, 31.4, 5), (sx * 32.8, 0, sz), mat="steel", color=GREY, bevel=.6)
    m.tube([(-12, 0, 65), (-11, 0, 70), (11, 0, 70), (12, 0, 65)], 1.6, "rubber", (1, 1, 1), 5, False)
    m.tube([(30, -15, 10), (40, -18, 2), (48, -6, 1), (44, 8, 1), (50, 18, 1)], .9, "rubber", (1, 1, 1), 5, False)
    m.cyl(1.2, 7, (50.6, 20.4, 1.4), (-90, 0, -14), "steel", TIN, 6)
    return dict(lay=(9, -4, 10), stain=.35, angle=40, crush=1.4, crush_scale=.02)


@item(3, "Abandoned pram", "soft", "p.5 m.4 o.1")
def baby_stroller(m):
    C, D = rgb("#5b7fa0"), rgb("#34475a")
    for s in (-1, 1):
        x = s * 23
        m.tube([(x, -46, 100), (x, -36, 92), (x, 36, 14)], 1.4, "steel", TIN, 5, False)
        m.tube([(x, -34, 12), (x, 14, 58), (x, 20, 60)], 1.4, "steel", TIN, 5, False)
        m.tube([(x, 4, 62), (x, 26, 60)], 2, "rubber", (1, 1, 1), 5, False)
        for y, z, r in ((36, 10, 10), (-34, 11, 11)):
            if (s, y) == (1, 36):
                continue
            wheel(m, r, 3.4, (x + s * 3, y, z), (0, 0, 10 if y > 0 else 0), seg=12, hub=TIN)
            m.torus(r * .7, .7, (x + s * 5, y, z), (0, 90, 0), mat="plastic", color=CHAR, seg=8, tseg=3)
    for a, b in (((-23, -46, 100), (23, -46, 100)),):
        m.tube([a, b], 2.0, "rubber", (1, 1, 1), 7, False)
    m.tube([(-23, -34, 12), (23, -34, 12)], 1.2, "steel", TIN, 5, False)
    m.tube([(-23, 36, 13), (18, 36, 13)], 1.2, "steel", TIN, 5, False)
    # sling seat
    P = [(0, -30, 82), (0, -20, 58), (0, -10, 40), (0, 10, 38), (0, 22, 40), (0, 30, 22), (0, 34, 18)]
    ribbon(m, P, [40, 42, 42, 42, 42, 36, 36], (1, 0, 0), "plastic", C, D, ridge=-3)
    for s in (-1, 1):
        panel(m, (s * 21, -20, 58), (s * 21, 18, 40), (s * 22, 18, 58), (s * 22, -14, 72), "plastic", D, 2, 1)
    # ribbed hood
    n, bows = 6, []
    for k, t in enumerate((-20, 20, 60, 96)):
        bow = []
        for i in range(n + 1):
            a = math.pi * i / n
            q = 33
            bow.append((24 * math.cos(a), -22 + q * math.sin(a) * math.sin(R(t)) * 1.0, 74 + q * math.sin(a) * math.cos(R(t))))
        bows.append(bow)
    V = [p for b in bows for p in b]
    Q = [[k * (n + 1) + i, k * (n + 1) + i + 1, (k + 1) * (n + 1) + i + 1, (k + 1) * (n + 1) + i] for k in range(3) for i in range(n) if (k, i) not in ((2, 1), (2, 2))]
    v = m.poly(V, Q, "plastic", C)
    v += m.poly(V, [q[::-1] for q in Q], "plastic", D)
    for k in (0, 1, 2, 3):
        wire(m, bows[k], .9, "steel", GREY)
    ribbon(m, [(9, -12, 40), (10, 2, 44), (12, 14, 42), (14, 26, 34), (17, 33, 24)], [18, 20, 20, 18, 12], (1, .2, 0), "fabric", rgb("#b08e92"), ridge=2)
    return dict(lay=(-16, 9, -62), stain=.5, crush=1.6, crush_scale=.025, angle=40)


@item(3, "Rolled carpet", "soft", "o.6 p.4")
def rolled_carpet(m):
    C, D, B = rgb("#9a3230"), rgb("#cdb070"), rgb("#a08c68")
    L, n = 72, 40
    # outer skin as a spiral extruded along X
    pts = []
    for i in range(n + 1):
        a = i / n * TAU * 2.9
        r = 5 + i / n * 10.5
        pts.append((r * math.cos(a), r * math.sin(a)))
    outer = pts[-int(n / 2.9) - 2:]
    xs = [-1, -.82, -.7, -.25, .25, .7, .82, 1]
    V = [(L * x, y, z) for x in xs for y, z in outer]
    k = len(outer)
    Q = [[a * k + i, a * k + i + 1, (a + 1) * k + i + 1, (a + 1) * k + i] for a in range(7) for i in range(k - 1)]
    v = m.poly(V, Q, "fabric", C, smooth=True)
    v2 = m.poly(V, [q[::-1] for q in Q], "plastic", B, smooth=True)
    dye(m, v, lambda c, q: 70 / 100 < abs(c.x) / L < .82, D)
    dye(m, v, lambda c, q: abs(c.x) / L < .7 and (int((c.x + 90) / 24) + int((ang(Vector((c.y, c.z, 0))) + 360) / 45)) % 2 == 0, rgb("#35405e"))
    for s in (-1, 1):       # coil ends
        V, Q = [], []
        for i, (y, z) in enumerate(pts):
            q = 1 - 1.15 / max(4, math.hypot(y, z))
            dx = s * (L + .2)
            V += [(dx, y, z), (dx, y * q * .93, z * q * .93)]
            if i:
                Q.append([2 * i - 2, 2 * i - 1, 2 * i + 1, 2 * i][::s])
        m.poly(V, Q, "fabric", B)
        disc(m, 14.6, (s * (L - 4), 0, 0), (0, s * 90, 0), color=(.06, .05, .045), seg=14)
    e = outer[-1]
    # loose flap along the floor
    ribbon(m, [(0, e[0], e[1]), (0, e[0] + 4, e[1] - 9), (0, e[0] + 10, -14.4), (0, e[0] + 22, -15.6)], [L * 2, L * 2, L * 1.98, L * 1.9], (1, 0, 0), "plastic", B, C, ridge=.6)
    for x in (-34, 30):
        wire(m, [(x, y * 1.04, z * 1.04) for y, z in outer], .8, "fabric", BONE)
    mold(m, list(m.cur.bm.verts), lambda c: c + Vector((0, 5 * math.sin(c.x / L * 1.6), -8 * (c.x / L) ** 2 if c.x > 0 else 0)))
    return dict(lay=(0, 0, 14), crush=2.6, crush_scale=.028, stain=.55, angle=60)


@item(3, "Stained mattress", "soft", "o.4 p.3 m.3", up=.96)
def mattress(m):
    C = rgb("#d2cbb6")
    nx, ny = 12, 8
    W, D, h = 80, 46, 9
    V = []
    for s in (1, -1):
        for j in range(ny + 1):
            for i in range(nx + 1):
                x, y = -W + 2 * W * i / nx, -D + 2 * D * j / ny
                edge = i in (0, nx) or j in (0, ny)
                z = h * .72 if edge else h + (1.7 if (i + j) % 2 else -2.0)
                V.append((x, y, s * z))
    q = (nx + 1) * (ny + 1)
    idx = lambda i, j: j * (nx + 1) + i
    hole = {(8, 5), (8, 4), (9, 5)}
    top = [[idx(i, j), idx(i + 1, j), idx(i + 1, j + 1), idx(i, j + 1)] for j in range(ny) for i in range(nx) if (i, j) not in hole]
    bot = [[q + a for a in (idx(i, j + 1), idx(i + 1, j + 1), idx(i + 1, j), idx(i, j))] for j in range(ny) for i in range(nx)]
    rim = [idx(i, 0) for i in range(nx)] + [idx(nx, j) for j in range(ny)] + [idx(i, ny) for i in range(nx, 0, -1)] + [idx(0, j) for j in range(ny, 0, -1)]
    side = [[q + rim[a], q + rim[(a + 1) % len(rim)], rim[(a + 1) % len(rim)], rim[a]] for a in range(len(rim))]
    v = m.poly(V, top + bot, "fabric", C, smooth=True)
    v += m.poly(V, side, "plastic", rgb("#6f7f92"), smooth=True)
    dye(m, v, lambda c, n: abs(n.z) > .5 and int((c.y + D) / (2 * D / ny)) % 3 == 1, rgb("#93a0ab"))
    for x, y, r in ((-30, 10, 17), (-6, -20, 11), (-52, -22, 9)):
        P = []
        for i in range(11):
            a, k = TAU * i / 11, m.rng.uniform(.75, 1.15)
            P.append((x + r * k * math.cos(a), y + r * k * math.sin(a), h + 2.0))
        v += m.poly(P, [list(range(11))], "fabric", rgb("#7a5c34"))
    v += disc(m, (17, 14), (36, 14, 1), mat="fabric", color=rgb("#5a4a34"), seg=8)
    for x, y, t in ((33, 9, 0), (42, 17, 14), (30, 19, -16)):
        P = [(x + 3.4 * math.cos(i * 1.35) + t * .02 * i, y + 3.4 * math.sin(i * 1.35), 2 + i * 1.15) for i in range(17)]
        v += wire(m, P, .5, "rust", RUST)
    v += m.rock((6, 5, 4), (47, 6, 10), "fabric", rgb("#c2ac6a"), 7)
    for y in (-D * .98, D * .98):
        v += wire(m, [(-W + W * i / 4, y, h * .76) for i in range(9)], .9, "fabric", rgb("#4f5c6c"))

    def f(c):       # sags over whatever lies under it, one end curled up
        c = c + Vector((0, 0, 11 * math.exp(-((c.x + 15) / 40) ** 2)))
        t = max(0, c.x - 46)
        return Vector((c.x - t * t * .006, c.y, c.z + t * t * .012))
    mold(m, v, f)
    return dict(lay=(-22, 0, -8), crush=2, crush_scale=.02, stain=.6, stain_col=(.33, .23, .12), angle=60)


@item(3, "Broken guitar", "wood", "o.8 m.2", up=1.02)
def guitar(m):
    T, S = rgb("#b27a3c"), rgb("#5b2f1b")
    o = [(0, -24), (12, -23), (18.5, -16), (19, -8), (14.6, 0), (12, 5), (13.6, 11), (13, 18), (7, 22.6), (0, 23.4)]
    o = o + [(-x, y) for x, y in o[-2:0:-1]]
    v = stack(m, o, [(0, .97), (.6, 1), (9.2, 1), (9.8, .98)], "plastic", S, gloss=.25)
    dye(m, v, lambda c, n: n.z > .9, T, "wood")
    disc(m, 6.0, (0, 6, 9.9), mat="plastic", color=rgb("#2c1a10"), seg=14)
    disc(m, 4.9, (0, 6, 10), color=VOID, seg=12)
    m.poly([(5, 3, 9.95), (12.5, 1, 9.95), (15, -9, 9.95), (8, -8, 9.95)][::-1], [[0, 1, 2, 3]], "plastic", BLACK)
    m.box((14, 3, 1.4), (0, -11, 10.4), mat="wood", color=BROWN, smooth=False)
    # kicked-in top
    m.poly([(-13, -12, 10.05), (-6, -9, 10.05), (-4, -15, 10.05), (-7, -20, 10.05), (-12, -19, 10.05), (-15, -16, 10.05)], [[5, 4, 3, 2, 1, 0]], "paint", VOID)
    for x, y, a in ((-12, -11, 20), (-6, -18, 130), (-13.6, -17, 260)):
        m.box((7, 2.6, .5), (x, y, 11), (14, -20, a), "wood", T, smooth=False)
    # neck snapped and folded over, held by the strings
    m.box((5.4, 15, 3), (0, 28, 9.4), mat="wood", color=BROWN, smooth=False)
    m.box((5.2, 15, .8), (0, 28, 11.2), mat="wood", color=rgb("#38241a"), smooth=False)
    N = Vector((0, 36, 10))
    with m.push((1.5, 37, 9), (34, 4, -14)):
        m.box((5, 27, 2.6), (0, 14, 0), mat="wood", color=BROWN, smooth=False)
        m.box((4.8, 27, .8), (0, 14, 1.7), mat="wood", color=rgb("#38241a"), smooth=False)
        for i in range(5):
            quad(m, 4.8, .5, (0, 3 + i * 5, 2.15), mat="steel", color=BRASS)
        for s in (-1, 1, .2):
            m.box((1.3, 5, .9), (s * 1.6, -1, .3), (20, s * 10, s * 14), "wood", T, smooth=False)
        m.prism([(-2.6, 27), (2.6, 27), (4.2, 31), (3.6, 43), (-3.6, 43), (-4.2, 31)], 1.8, (0, 0, -.2), (-8, 0, 0), "wood", S, smooth=False)
        for y in (32, 36, 40):
            for s in (-1, 1):
                stud(m, (2.2, 1.6, 1.4), (s * 4, y, -4.6), (0, s * 90, 0), "steel", TIN)
    for i in range(6):
        x = -2 + i * .8
        if i < 3:
            wire(m, [(x, -11, 11.3), (x, 34, 12), (x + 2.6, 44, 17), (x + 8, 62, 29)], .14, "steel", (.9, .9, .88))
        else:
            wire(m, [(x, -11, 11.3), (x + 3, 2, 17), (x + 9 + i, 10, 23), (x + 15 + i, 6 + i * 2, 15)], .14, "steel", (.9, .9, .88))
    return dict(lay=(9, -7, 215), stain=.4, angle=35)


@item(3, "Torn-off car door", "metal", "m.75 g.15 p.1", up=1.08)
def car_door(m):
    C = rgb("#56705c")
    body = [(-52, 4), (-48, 0), (44, 0), (52, 8), (54, 34), (54, 56), (-54, 56), (-55, 30)]
    m.prism(body, 6, (0, 0, 0), (90, 0, 0), "paint", C, bevel=1.6, cuts=1, dent=1.0, dent_scale=.05)
    # window frame
    fr = [(-54, 56), (-50, 60), (-26, 92), (-14, 96), (44, 96), (52, 92), (54, 56)]
    m.tube([(x, 0, z) for x, z in fr], 2.3, "paint", C, 5, False)
    m.tube([(x * .955, .6, 58 + (z - 58) * .94) for x, z in fr[1:-1]], 1.2, "rubber", (1, 1, 1), 4, False)
    m.box((106, 5, 2.4), (0, .8, 57), mat="rubber", color=(1, 1, 1), smooth=False)
    # remains of the glass
    G = (.16, .22, .21)
    m.poly([(-47, 0, 58), (40, 0, 58), (48, 0, 58), (48, 0, 78), (41, 0, 66), (30, 0, 71), (24, 0, 61), (10, 0, 69), (2, 0, 60), (-12, 0, 64), (-20, 0, 60), (-30, 0, 74), (-37, 0, 73)],
           [[11, 12, 0], [0, 10, 11], [0, 1, 6, 8, 10], [8, 9, 10], [6, 7, 8], [1, 5, 6], [1, 4, 5], [1, 2, 3, 4]], "plastic", G, two_sided=True, gloss=.85)
    m.poly([(20, 0, 95), (48, 0, 92), (48, 0, 84), (39, 0, 88), (32, 0, 80)], [[0, 1, 2, 3], [0, 3, 4]], "plastic", G, two_sided=True, gloss=.85)
    # swage line, trim, handle, mirror
    m.box((106, 1.6, 2.4), (0, 3.4, 40), mat="paint", color=[c * .8 for c in C], smooth=False)
    m.box((104, 1.8, 4.4), (0, 3.6, 18), (0, 1.6, 0), "rubber", (1, 1, 1), smooth=False)
    quad(m, 17, 5, (-38, 3.4, 48), F, "paint", VOID)
    m.box((15, 2.4, 2.6), (-38, 4.6, 48.6), (0, -6, 0), "steel", TIN, bevel=.6)
    m.cyl(1.5, 1, (-26, 3.5, 48.4), axis="y", mat="steel", color=TIN, seg=8)
    m.box((7, 7, 5), (44, 5, 62), mat="plastic", color=BLACK, smooth=False)
    with m.push((45, 14, 64), (0, 16, 24)):
        m.box((19, 8, 13), mat="paint", color=C, bevel=2)
        quad(m, 15, 9.4, (0, -4.1, 0), (90, 0, 0), "steel", (.7, .74, .76), gloss=.8)
    disc(m, (17, 9), (6, 3.5, 9), F, "rust", RUST, 11, .3)
    disc(m, (8, 6), (-46, 3.5, 9), F, "rust", RUST, 8, .3)
    for z in (14, 42):
        m.box((8, 5, 7), (57, -1, z), mat="rust", color=RUST, smooth=False)
    m.tube([(55, -1, 28), (62, 0, 27), (66, 5, 18), (64, 8, 6)], 1.2, "rubber", (1, 1, 1), 5)

    def f(c):
        k = max(0, 1 - (c - Vector((14, 3, 34))).length / 34)
        return c + Vector((0, -11 * k, 0))
    mold(m, list(m.cur.bm.verts), f)
    return dict(lay=(26, 0, 12), stain=.45, stain_col=(.36, .17, .07), angle=35, crush=1.6, crush_scale=.02)


@item(3, "Wrecked e-scooter", "metal", "m.5 c.3 p.2", ("los_angeles", "san_francisco", "washington_dc", "miami", "portland"))
def kick_scooter(m):
    C, D = rgb("#5f9a4e"), rgb("#34363a")
    m.box((17, 62, 6), (0, -6, 15), mat="paint", color=D, bevel=1.6)
    quad(m, 13, 50, (0, -8, 18.1), mat="rubber", color=(1, 1, 1))
    quad(m, 17.4, 8, (0, -34, 18.2), mat="plastic", color=C)
    for s in (-1, 1):
        quad(m, 44, 2.4, (s * 8.6, -6, 15.4), (90, 0, s * 90), "plastic", C)
        m.box((1.4, 18, 4), (s * 5.4, -43, 13), (-6, 0, 0), "steel", TIN, smooth=False)
    for y, r in ((-50, 11), (49, 11)):
        with m.push((0, y, 11), (0, 0, 0 if y < 0 else 24)):
            v = m.lathe([(7.6, -3), (10, -3), (11.2, -1.4), (11.2, 1.4), (10, 3), (7.6, 3)], rot=(0, 90, 0), mat="rubber", color=(1, 1, 1), seg=16, cap=False)
            m.cyl(7.6, 4.4, axis="x", mat="steel", color=GREY, seg=10)
            for s in (-1, 1):
                m.box((1.2, 3.4, 18), (s * 4.4, 0, 6), mat="paint", color=D, smooth=False)
    ribbon(m, [(0, -63, 14), (0, -59, 21), (0, -51, 24.6), (0, -40, 22)], 7, (1, 0, 0), "plastic", BLACK, ridge=1)
    m.tube([(0, 22, 15), (0, 33, 19), (0, 42, 27)], [4, 3.4, 3.2], "paint", C, 7, False)
    # stem, folded back, and bars
    m.tube([(0, 47, 19), (0, 42, 30), (0, 37, 62), (3, 27, 100)], [3.2, 3.0, 2.6, 2.4], "paint", C, 8, False)
    m.box((7, 5, 6), (0, 41, 33), (12, 0, 0), "steel", GREY, bevel=.8)
    m.tube([(-22, 22, 106), (-9, 26, 101), (3, 27, 100), (15, 26, 101), (26, 20, 99)], 1.4, "steel", D, 6, False)
    for a, b in (((-15, 24.4, 103.4), (-25, 21, 107)), ((19, 24, 100.4), (29, 18.4, 98.6))):
        m.tube([a, b], 2.2, "rubber", (1, 1, 1), 6, False)
    m.box((8, 6, 3), (3, 25.6, 103), (24, 0, 0), "plastic", BLACK, bevel=.6)
    quad(m, 5.6, 3.6, (3, 25.0, 104.7), (24, 0, 0), "plastic", (.06, .10, .10), gloss=.8)
    m.cyl(2.8, 4, (2.4, 31.4, 94), axis="y", mat="plastic", color=(.75, .75, .7), seg=8, gloss=.6)
    for s in (-1, 1):
        m.tube([(s * 14, 26, 100), (s * 13, 34, 86), (s * 5, 41, 66), (s * 2, 44, 40)], .5, "rubber", (1, 1, 1), 3, False)
    # belly battery hanging out
    m.box((10, 24, 3.6), (4, -6, 7), (0, 14, 14), "plastic", rgb("#39608e"), smooth=False)
    wire(m, [(0, 8, 12), (8, 14, 7), (12, 10, 3), (8, 4, 6)], .5, "plastic", RED)
    wire(m, [(0, 9, 12), (10, 16, 9), (15, 12, 3), (9, 3, 6)], .5, "plastic", YELLOW)
    return dict(lay=(4, 48, -115), stain=.35, angle=45, crush=.8, crush_scale=.02)


@item(3, "Bent parking meter", "metal", "m.8 c.15 g.05", ("los_angeles", "san_francisco", "washington_dc", "miami", "portland"), up=1.05)
def parking_meter(m):
    C = rgb("#75797c")
    m.rock((15, 13, 9), (0, 0, 5), "concrete", rgb("#a09c92"), 14)
    P = [(0, 0, 4), (0, 0, 36), (3, 0, 62), (12, 0, 84), (22, 0, 98)]
    m.tube(P, 3, "steel", GREY, 9, True)
    with m.push((23, 0, 100), (0, 34, 0)):
        m.cyl(5, 5, (0, 0, 0), mat="paint", color=C, seg=10, r2=6)
        o = [(-9, 2), (9, 2), (11, 8), (11, 24), (8.6, 31), (4.6, 34.6), (-4.6, 34.6), (-8.6, 31), (-11, 24), (-11, 8)]
        m.prism(o, 13, (0, 0, 0), (90, 0, 0), "paint", C, bevel=1.4)
        for s in (-1, 1):
            r = F if s > 0 else (90, 0, 0)
            disc(m, (8.2, 6.6), (0, s * 6.65, 25), r, "steel", TIN, 14)
            disc(m, (6.8, 5.2), (0, s * 6.75, 25), r, "plastic", (.12, .14, .13), 12, gloss=.8)
        quad(m, 11, 2.6, (0, 6.9, 23.4), F, "plastic", CREAM)
        m.poly([(-4, 7.0, 28.4), (3.6, 7.0, 28.8), (4.4, 7.0, 25.4)], [[0, 1, 2]], "plastic", RED, two_sided=True)
        cracks(m, 7, 8, (2, 6.95, 24.6), F, w=.22, box=(-7, 4, -3.4, 4.4))
        quad(m, 14, 8.4, (0, 6.6, 12), F, "paint", rgb("#a83a2c"))
        quad(m, 5, .9, (-2.4, 6.75, 13), F, "paint", VOID)
        m.cyl(2.4, 2.6, (4, 7.6, 12), axis="y", mat="steel", color=BRASS, seg=9)
        m.box((1.2, 1.4, 6.4), (4, 9, 12), (0, 40, 0), "steel", BRASS, smooth=False)
        # coin door hanging open
        with m.push((-9, -6.6, 11), (0, 0, 60)):
            m.box((12, 1, 10), (6, 0, 0), mat="paint", color=C, smooth=False)
        quad(m, 12, 9.4, (0, -6.6, 11), (90, 0, 0), "paint", VOID)
    return dict(lay=(52, 0, -95), stain=.45, stain_col=(.34, .17, .08), angle=45, crush=.8, crush_scale=.02)


@item(3, "Flattened stop sign", "metal", "m1", up=.98)
def street_sign(m):
    P = [(0, -1.5, 0), (0, -1.5, 40), (4, 0, 66), (11, 6, 100)]
    m.rock((11, 10, 7), (0, 0, 3), "concrete", rgb("#a09c92"), 12)
    for s in (-1, 1):
        m.tube([(p[0] + s * 1.6, p[1] - 3 + (1.2 if s > 0 else 0), p[2]) for p in P], 1.2, "steel", GREY, 4, False)
    m.tube([(p[0], p[1] - 4.4, p[2]) for p in P], 1.5, "steel", GREY, 4, False)
    with m.push((11, 6, 100), (10, 13, 0)):
        def octa(r, y, c, mat="paint", flip=1, **k):
            n = 8
            V = [(0, y, 0)] + [(q * r * math.cos(TAU * (i + .5) / n), y, q * r * math.sin(TAU * (i + .5) / n)) for q in (.52, 1) for i in range(n)]
            Q = [[0, 1 + (i + 1) % n, 1 + i] for i in range(n)] + [[1 + i, 1 + (i + 1) % n, 9 + (i + 1) % n, 9 + i] for i in range(n)]
            return m.poly(V, [q[::flip] for q in Q], mat, c, **k)
        v = octa(39, 0, rgb("#cfcabc"))
        v += octa(36.4, .5, RED)
        v += octa(39, -.9, rgb("#8c8f90"), "steel", -1)
        # block lettering: strokes (x0, z0, x1, z1) in a 10 x 18 cell
        t = 3
        gl = dict(S=[(0, 15, 10, 18), (0, 9, 3, 15), (0, 7.5, 10, 10.5), (7, 3, 10, 9), (0, 0, 10, 3)], T=[(0, 15, 10, 18), (3.5, 0, 6.5, 15)],
                  O=[(0, 0, 3, 18), (7, 0, 10, 18), (3, 15, 7, 18), (3, 0, 7, 3)], P=[(0, 0, 3, 18), (3, 15, 10, 18), (7, 7.5, 10, 15), (3, 7.5, 7, 10.5)])
        for k, ch in enumerate("STOP"):
            for x0, z0, x1, z1 in gl[ch]:
                X = lambda x: -(-27 + k * 14.4 + x * 1.08)
                Z = lambda z: (z - 9) * 1.25
                v += m.poly([(X(x0), 2.0, Z(z0)), (X(x1), 2.0, Z(z0)), (X(x1), 2.0, Z(z1)), (X(x0), 2.0, Z(z1))], [[0, 1, 2, 3]], "paint", rgb("#d8d3c4"))

        def f(c):      # folded over a bumper
            a = max(0, (c.x * .8 + c.z * .6) - 21)
            b = max(0, -c.x * .5 - c.z * .85 - 27)
            return c + Vector((-a * .10, a * .5 + b * .45, -a * .08))
        mold(m, v, f)
        for x, z, r in ((-13, -21, 1.9), (17, 18, 1.7), (-20, 14, 1.8)):       # bullet holes
            q = f(Vector((x, 2.2, z)))
            disc(m, r, q, F, color=VOID, seg=7, jag=.2)
        for z in (12, -12):
            m.cyl(1.6, 1.6, (0, 1, z * 1.6), axis="y", mat="steel", color=TIN, seg=6)
    return dict(lay=(14, -6, -12), stain=.4, stain_col=(.34, .17, .08), angle=30)


@item(3, "Newspaper box", "metal", "m.75 o.15 g.1", ("los_angeles", "san_francisco", "washington_dc", "miami", "portland"), up=1.0)
def newspaper_box(m):
    C = rgb("#2f5f94")
    W = rgb("#cbc5b2")
    x, y0, y1 = 24, -20, 20
    m.box((46, 38, 3), (0, 0, 1.5), mat="rust", color=RUST, smooth=False)
    m.box((9, 9, 30), (0, 0, 17), mat="paint", color=CHAR, smooth=False)
    prof = [(-20, 32), (20, 32), (20, 82), (12, 96), (-20, 100)]
    m.prism(prof, 48, (0, 0, 0), (90, 0, 90), "paint", C, bevel=1.4, cuts=1, dent=1.2, dent_scale=.05)
    # window with the last edition behind it
    m.box((40, 1.4, 34), (0, 20.5, 61), mat="paint", color=[c * .78 for c in C], smooth=False)
    quad(m, 34, 28, (0, 21.35, 61), F, "paint", VOID)
    quad(m, 25, 24, (-1, 21.45, 60), (-90, 5, 0), "plastic", rgb("#cbc2a8"))
    quad(m, 22, 4, (-1.6, 21.55, 68.5), (-90, 5, 0), "plastic", BLACK)
    quad(m, 10, 9, (4.6, 21.55, 59.6), (-90, 5, 0), "plastic", rgb("#55544f"))
    for i in range(4):
        quad(m, 9, 1.4, (-7.4, 21.55, 63 - i * 3), (-90, 5, 0), "plastic", rgb("#77736a"))
    m.poly([(-17, 21.8, 47), (-17, 21.8, 75), (-6, 21.8, 75), (-11, 21.8, 66), (-8, 21.8, 58), (-14, 21.8, 53)], [[0, 5, 4, 3, 2, 1][::-1]], "plastic", (.20, .24, .24), gloss=.9)
    m.box((18, 3.4, 2), (0, 22.6, 80.5), mat="steel", color=TIN, bevel=.5)
    quad(m, 40, 7, (0, 20.3, 38), F, "paint", W)
    for i in range(6):
        quad(m, 3.4, 4, (-14 + i * 5.6, 20.45, 38), F, "paint", DKRED)
    # coin mechanism on top
    m.box((15, 13, 15), (-12, 4, 104), (4, 0, 0), "steel", GREY, bevel=1)
    quad(m, 5, 1, (-14, 10.8, 107), F, "paint", VOID)
    m.cyl(1.6, 2, (-8, 11, 106), axis="y", mat="steel", color=BRASS, seg=8)
    quad(m, 6, 4, (-12, 10.9, 100), F, "paint", VOID)
    for s in (-1, 1):
        quad(m, 30, 9, (s * 24.4, 0, 70), (90, 0, s * 90), "paint", W)
        disc(m, (11, 8), (s * 24.45, -4, 44), (90, 0, s * 90), "rust", RUST, 9, .3)
    # papers spilling at its foot
    for i in range(3):
        with m.push((-8 + i * 13, 30 + i * 3, 1 + i * .8), (4, 3, i * 37)):
            v = stud(m, (22, 17, 1.4), (0, 0, 0), mat="plastic", color=rgb("#c3bba6"))
            quad(m, 18, 2.6, (0, 5.4, 1.5), mat="plastic", color=BLACK)
            quad(m, 8, 7, (-4.6, -1, 1.5), mat="plastic", color=rgb("#6d6961"))
    return dict(lay=(-3, 9, 14), stain=.4, stain_col=(.34, .17, .08), angle=35, crush=1.0, crush_scale=.02)


@item(3, "Looted snack rack", "metal", "m.7 o.15 p.15", up=1.0)
def snack_rack(m):
    T = rgb("#8f9292")
    X, Y = 30, 17
    for sx in (-1, 1):
        m.tube([(sx * X, -Y, 0), (sx * X, -Y, 132)], 1.2, "paint", T, 5, False)
        m.tube([(sx * X, -Y, 1.6), (sx * X, Y + 6, 1.6)], 1.4, "paint", T, 5, False)
    v = m.box((64, 2, 18), (0, -Y, 125), mat="paint", color=RED, cuts=1)
    quad(m, 52, 9, (0, -Y + 1.2, 125), F, "paint", YELLOW)
    for i in range(5):
        quad(m, 6, 5.6, (-19 + i * 9.4, -Y + 1.4, 125), (-90, m.rng.uniform(-3, 3), 0), "paint", DKRED)
    for i in range(1, 6):
        wire(m, [(-X + i * 10, -Y, 4), (-X + i * 10, -Y, 116)], .45, "steel", T)
    g = m.rng
    pal = [rgb("#c0592a"), rgb("#c9a13a"), rgb("#3f7a58"), rgb("#39608e"), rgb("#8b3f6a"), rgb("#a8342b")]
    for k, z in enumerate((16, 44, 72, 98)):
        with m.push((0, -Y, z), (0, 0, 0) if k != 2 else (-12, 13, 0)):
            d = 34 if k < 3 else 26
            for i in range(7):
                wire(m, [(-X + i * 10, 0, 0), (-X + i * 10, d, -5)], .4, "steel", T)
            wire(m, [(-X, d, -5), (X, d, -5)], .8, "steel", T)
            wire(m, [(-X, d, 1), (X, d, 1)], .6, "steel", T)
            for s in (-1, 1):
                wire(m, [(s * X, 0, 6), (s * X, d, 1), (s * X, d, -5), (s * X, 0, 0)], .6, "steel", T)
            quad(m, 58, 5, (0, d + .8, -2), F, "plastic", WHITE if k % 2 else YELLOW)
            for i in range(5):
                if g.random() < (.36 if k != 2 else .4):
                    with m.push((-23 + i * 11.5, d - 11, 3), (-12 + g.uniform(-8, 8), g.uniform(-14, 14), g.uniform(-12, 12))):
                        c = g.choice(pal)
                        loft(m, [(-6.5, 0, 0, 5, .4), (-3, 0, 0, 4.6, 2.6), (5, 0, 0, 4.6, 2.4), (9, 0, 0, 5, .4)], "plastic", c, 6, gloss=.4)
    for x, y, a in ((-15, 25, 20), (30, 22, 140)):
        with m.push((x, y, 2.4), (90, 0, a)):
            loft(m, [(-7, 0, 0, 5, .4), (-3, 0, 0, 4.6, 2.2), (4, 0, 0, 4.6, 2.2), (8, 0, 0, 5, .4)], "plastic", g.choice(pal), 6, gloss=.4)

    def f(c):
        t = c.z / 130
        return c + Vector((9 * t * t, 0, 0))
    mold(m, list(m.cur.bm.verts), f)
    return dict(lay=(-4, 3, 10), stain=.4, stain_col=(.34, .17, .08), angle=60, crush=1.4, crush_scale=.02)


# ---- build ---------------------------------------------------------------
def write_json(done):
    old = []
    if len(done) < len(REG) and os.path.exists(DATA):
        with open(DATA) as f:
            old = [e for e in json.load(f) if e["id"] in REG and e["id"] not in done]
    rows = {e["id"]: e for e in old + list(done.values())}
    rows = [rows[n] for n in REG if n in rows]
    rows.sort(key=lambda e: e["tier"])
    os.makedirs(os.path.dirname(DATA), exist_ok=True)
    with open(DATA, "w") as f:
        f.write("[\n" + ",\n".join("  " + json.dumps(e) for e in rows) + "\n]\n")


if __name__ == "__main__":
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    done, over = {}, []
    for n, fn in REG.items():
        if want and not any(n == w or (w.endswith("*") and n.startswith(w[:-1])) or w == f"t{INFO[n]['tier']}" for w in want):
            continue
        m = fn()
        t = INFO[n]["tier"]
        print(f"ITEM t{t} {n} {m.tris()} {m.dims}")
        if m.tris() > BUDGET[t]:
            over.append(f"{n}: {m.tris()} > {BUDGET[t]}")
        m.export(f"{OUT}/{n}.glb", **m.export_opts)
        done[n] = {**INFO[n], "dims": m.dims}
    write_json(done)
    print("OVER BUDGET", over)

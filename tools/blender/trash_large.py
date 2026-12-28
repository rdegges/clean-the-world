"""Large trash (tiers 4-6) and the trash that belongs to one city only.

Builds game/assets/models/trash/<id>.glb and game/data/trash_large.json.
"""
import json
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
from robots import piston
import ruins as rn

OUT, DATA = "game/assets/models/trash", "game/data/trash_large.json"
BUDGET = {1: 350, 2: 700, 3: 1100, 4: 1700, 5: 3800, 6: 6500}
BLACK, SOOT, GUN = (.05, .05, .055), (.10, .095, .09), rgb("#77797c")
CHROME, RUST, ASH = (.78, .78, .78), (.85, .75, .68), (.55, .53, .50)
GLASS = (.10, .13, .14)


# ---- helpers -------------------------------------------------------------
def lerp(a, b, t):
    return a + (b - a) * t


def curve(pts, x):
    """Piecewise-linear lookup in [(x, value), ...]."""
    if x <= pts[0][0]:
        return pts[0][1]
    for (a, va), (b, vb) in zip(pts, pts[1:]):
        if x <= b:
            return lerp(va, vb, (x - a) / (b - a))
    return pts[-1][1]


def shell(m, P, mat, inner=None, thick=.03, smooth=True):
    """Panelled skin over the point grid P[i][j]; outside is where dP/dj x dP/di points.

    mat(i, j) -> (layer, colour[, gloss]) or None for a hole. inner(i, j) -> the same for the back
    of a cell, or None to leave it out. Holes and open borders get a rim `thick` deep.
    """
    ni, nj = len(P), len(P[0])
    P = [[Vector(p) for p in c] for c in P]
    Q = [[None] * nj for _ in P]
    for i in range(ni):
        for j in range(nj):
            du = P[min(i + 1, ni - 1)][j] - P[max(i - 1, 0)][j]
            dv = P[i][min(j + 1, nj - 1)] - P[i][max(j - 1, 0)]
            n = dv.cross(du)
            Q[i][j] = P[i][j] - (n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))) * thick
    cells = {(i, j): mat(i, j) for i in range(ni - 1) for j in range(nj - 1)}
    out = {}

    def put(key, pts):
        V, F, seen = out.setdefault(key, ([], [], {}))
        f = []
        for p in pts:
            k = (round(p.x, 5), round(p.y, 5), round(p.z, 5))
            if k not in seen:
                seen[k] = len(V)
                V.append(p)
            if seen[k] not in f:
                f.append(seen[k])
        if len(f) > 2:
            F.append(f)
    for (i, j), k in cells.items():
        if not k:
            continue
        put(k, [P[i][j], P[i][j + 1], P[i + 1][j + 1], P[i + 1][j]])
        kin = inner(i, j) if inner else None
        if kin:
            put(kin, [Q[i + 1][j], Q[i + 1][j + 1], Q[i][j + 1], Q[i][j]])
        for (a, b), nb in ((((i, j), (i, j + 1)), (i - 1, j)), (((i, j + 1), (i + 1, j + 1)), (i, j + 1)),
                           (((i + 1, j + 1), (i + 1, j)), (i + 1, j)), (((i + 1, j), (i, j)), (i, j - 1))):
            if not cells.get(nb):
                pa, pb, qa, qb = P[a[0]][a[1]], P[b[0]][b[1]], Q[a[0]][a[1]], Q[b[0]][b[1]]
                put(k, [pb, pa, qa, qb])
    for k, (V, F, _) in out.items():
        m.poly(V, F, k[0], k[1], smooth=smooth, gloss=k[2] if len(k) > 2 else 0)


def sweep(m, path, prof, mat="paint", color=(.5, .5, .5), closed=False, smooth=True, **k):
    """Sweep profile [(out, z), ...] (counter-clockwise seen along the path) on a path [(x, y, z)] that runs with
    'out' on its right-hand side."""
    path = [Vector(p) for p in path]
    n, q = len(path), len(prof)
    V, F = [], []
    for i, p in enumerate(path):
        a = path[i - 1] if i or closed else p
        b = path[(i + 1) % n] if i < n - 1 or closed else p
        d = (b - a).normalized()
        o = Vector((d.y, -d.x, 0)).normalized()
        c = 1.0
        if (0 < i < n - 1) or closed:
            e = (b - p).normalized()
            c = 1 / max(.5, d.dot(e))
        V += [p + o * u * c + Vector((0, 0, z)) for u, z in prof]
    for i in range(n if closed else n - 1):
        w = (i + 1) % n
        for j in range(q):
            t = (j + 1) % q
            F.append([i * q + j, i * q + t, w * q + t, w * q + j])
    if not closed:
        F += [list(range(q))[::-1], [(n - 1) * q + j for j in range(q)]]
    vol = 0
    for f in F:
        for s in range(1, len(f) - 1):
            vol += V[f[0]].dot(V[f[s]].cross(V[f[s + 1]]))
    if vol < 0:
        F = [f[::-1] for f in F]
    m.poly(V, F, mat, color, smooth=smooth, **k)


def bash(m, c, r, d):
    """Impact: move everything within radius r of c by up to d, fading out."""
    c, d = Vector(c), Vector(d)
    rr = Vector(r if hasattr(r, "__len__") else (r, r, r))

    def f(v):
        q = Vector(((v.x - c.x) / rr.x, (v.y - c.y) / rr.y, (v.z - c.z) / rr.z)).length
        if q >= 1:
            return v
        w = 1 - q * q
        return v + d * w * w
    m.warp(f)


def pose(m, rot=(0, 0, 0), sink=0.0):
    """Tip the whole model, drop it on the ground, let it settle `sink` metres (flattened, not buried)."""
    q = Euler([R(a) for a in rot]).to_matrix()
    m.warp(lambda v: q @ v)
    z = min(v.co.z for v in m.cur.bm.verts) + sink
    m.warp(lambda v: Vector((v.x, v.y, max(v.z - z, 0))))


def tint(m, fn):
    """Repaint loops: fn(position, normal, colour) -> colour."""
    bm = m.cur.bm
    bm.normal_update()
    for f in bm.faces:
        for l in f.loops:
            c = fn(l.vert.co, f.normal, Vector(l[m.cur.col][:3]))
            l[m.cur.col] = (max(0, c[0]), max(0, c[1]), max(0, c[2]), 1)


def soot(m, c, r, k=.8, sc=2.5):
    """Scorch around a point."""
    c = Vector(c)
    tint(m, lambda p, n, col: col * (1 - k * max(0, min(1, (1.25 - (p - c).length / r + .45 * noise.noise(p * sc))))))


def shard_pane(m, a, b, c, d, n=7, keep=.5, color=GLASS, t=.35):
    """What is left of a pane in the opening a-b-c-d: ragged teeth around the frame."""
    cs = [Vector(p) for p in (a, b, c, d)]
    mid = sum(cs, Vector()) / 4
    V, F = [], []
    for e in range(4):
        p, q = cs[e], cs[(e + 1) % 4]
        for i in range(n):
            if m.rng.random() > keep:
                continue
            u, v = p.lerp(q, i / n), p.lerp(q, (i + 1) / n)
            w = u.lerp(v, m.rng.random()).lerp(mid, m.rng.uniform(.12, t))
            V += [u, v, w]
            F.append([len(V) - 3, len(V) - 2, len(V) - 1])
    if F:
        m.poly(V, F, "plastic", color, gloss=.8, two_sided=True)


def bag(m, r, loc, color=(.6, .6, .62), seg=9):
    """Slumped, knotted bin bag."""
    g = m.rng
    a, b, c = g.uniform(0, 6), g.uniform(.10, .20), g.uniform(-.25, .25)
    prof = [(.45, -.72), (.92, -.52), (1.0, -.08), (.74, .38), (.30, .62), (.09, .72), (.20, .90)]
    P = []
    for i in range(seg + 1):
        t = -TAU * (i % seg) / seg
        w = 1 + b * math.sin(2 * t + a) + b * .7 * math.sin(3 * t + a * 2)
        P.append([Vector((r * q * w * math.cos(t) + c * r * max(0, z), r * q * w * math.sin(t), r * z * (1 + .1 * math.sin(4 * t + a)))) for q, z in prof])
    with m.push(loc, (g.uniform(-14, 14), g.uniform(-14, 14), g.uniform(0, 360))):
        shell(m, P, lambda i, j: ("plastic", tuple(color), .3), None, 0)


JUNK = [("rust", (.9, .8, .7)), ("steel", (.7, .7, .7)), ("plastic", rgb("#5b7480")), ("cardboard", (.95, .88, .8)),
        ("paint", rgb("#7d4438")), ("wood", (.8, .72, .62)), ("plastic", rgb("#a89a72")), ("fabric", rgb("#6b7a66"))]


def junk(m, n, lo, hi, s=(.08, .25)):
    """n loose bits scattered in the box lo..hi."""
    g = m.rng
    for _ in range(n):
        mt, c = g.choice(JUNK)
        m.box((g.uniform(*s), g.uniform(*s), g.uniform(*s) * .5), [g.uniform(a, b) for a, b in zip(lo, hi)],
              [g.uniform(-40, 40), g.uniform(-40, 40), g.uniform(0, 360)], mt, c, smooth=False, vary=.2)


# ---- vehicles ------------------------------------------------------------
def wheel(m, loc, r=.32, w=.20, side=1, state="ok", steer=0, rim="steel", rimc=(.75, .75, .75), seg=14):
    """Wheel with its axis along X; side = +1 when the hub faces +X. States: ok, flat, rim, hub."""
    with m.push(loc, (0, 0, steer)):
        x = m.xf.copy()
        m.xf = m.xf @ Euler((0, R(90 * side), 0)).to_matrix().to_4x4()
        n0 = len(m.cur.bm.verts)
        rr = r * .64
        if state == "hub":
            m.cyl(r * .5, w * .4, (0, 0, -w * .2), mat="rust", color=RUST, seg=10)
            m.cyl(r * .16, w * .5, (0, 0, 0), mat="steel", color=GUN, seg=6)
        else:
            if state != "rim":
                m.lathe([(rr, -w * .42), (r * .9, -w * .5), (r, -w * .34), (r, w * .34), (r * .9, w * .5), (rr, w * .42)],
                        mat="rubber", color=(.95, .95, .95), seg=seg, cap=False)
            m.lathe([(rr * 1.02, -w * .4), (rr * 1.02, w * .4), (rr * .88, w * .36), (rr * .72, w * .12), (rr * .34, w * .2), (0, w * .24)],
                    mat=rim, color=rimc, seg=max(8, seg - 4), cap=False)
            m.cyl(rr, .01, (0, 0, -w * .3), mat="rust", color=(.3, .28, .26), seg=max(8, seg - 4))
        m.xf = x
        if state == "flat":
            m.cur.bm.verts.ensure_lookup_table()
            cz = (m.xf @ Vector((0, 0, 0))).z
            cx = (m.xf @ Vector((0, 0, 0))).x
            for v in m.cur.bm.verts[n0:]:
                lo = cz - r * .80
                if v.co.z < lo + .03:
                    v.co.z = max(v.co.z, lo)
                    v.co.x = cx + (v.co.x - cx) * 1.25


class Car:
    """Car-like body from a side profile.

    Lower body: one skin from the left sill over the bonnet/boot to the right sill, with real wheel arches.
    Greenhouse: an arch of pillars, rails and roof with open windows. Both share the beltline.
    """
    BASE = dict(L=4.7, sill=.24, wr=.32, ww=.20, wy=(-1.40, 1.42), arch=.38, crown=.03, thick=.035, inset=.93,
                top=[(-2.35, .84), (-2.22, .95), (-1.5, .97), (0, .94), (.95, .92), (2.05, .78), (2.35, .68)],
                hw=[(-2.35, .74), (-2.2, .84), (-1.7, .89), (0, .905), (1.5, .89), (2.15, .84), (2.35, .72)],
                green=[(-1.58, -.88, "P"), (-1.15, -.74, "W"), (-.32, -.30, "P"), (-.20, -.18, "W"), (.82, .12, "P"), (.96, .22, "")],
                roof=[(-.9, 1.38), (-.2, 1.43), (.22, 1.38)], rw=.60,
                seams=[-1.12, -.26, .86], hood=.98, deck=-1.6, opens=(), color=(.6, .6, .6), panels={}, skip=(),
                cabin=True, lite=False, inner=("fabric", (.16, .15, .14)), seats=2, bench=True, extra=[])

    def __init__(self, m, **k):
        self.m = m
        s = self.s = {**self.BASE, **k}
        self.__dict__.update(s)
        h = self.L / 2
        ys = {round(-h, 3), round(h, 3), round(-h + .14, 3), round(h - .15, 3), round(h - .32, 3), self.hood, self.deck}
        for w in self.wy:
            ys |= {round(w + self.arch * math.cos(R(a)), 3) for a in ((0, 40, 90, 140, 180) if self.lite else (0, 25, 55, 90, 125, 155, 180))}
        # the lower skin shares every solid greenhouse post, so dents never open a gap along the beltline
        posts = {g[0] for a, g in zip(self.green, self.green[1:]) if a[2] in "PX"} | {g[0] for g in self.green if g[2] in ("P", "X")}
        posts |= {round(lerp(a[0], b[0], t), 3) for a, b in zip(self.green, self.green[1:]) if a[2] == "X" for t in (1 / 3, 2 / 3)}
        keep = set(self.seams) | (set() if self.lite else posts) | {self.green[0][0], self.green[-1][0]} | set(self.extra) | {y for o in self.opens for y in o}
        ys = sorted(ys | keep)
        self.ys = [y for i, y in enumerate(ys) if y in keep or not any(abs(y - z) < .045 for z in (keep | set(ys[:i])) if z != y)]
        self.build()

    def width(self, y):
        return curve(self.hw, y)

    def side(self, y):
        """Left half-section at y: [(x, z)] from the sill to the centreline."""
        h, zt = self.width(y), curve(self.top, y)
        zb, k0 = self.sill, .94
        for w in self.wy:
            d = abs(y - w)
            if d < self.arch - .002:
                zb, k0 = self.wr + math.sqrt(self.arch ** 2 - d * d), 1.0
        zc = max(zt - .13, zb + .03)
        return [(h * k0, zb), (h * .99, lerp(zb, zc, .28)), (h, lerp(zb, zc, .70)), (h * .985, zc), (h * self.inset, zt),
                (h * .5, zt + self.crown), (0, zt + self.crown * 1.25)]

    def section(self, y):
        a = self.side(y)
        return [Vector((-x, y, z)) for x, z in a] + [Vector((x, y, z)) for x, z in a[-2::-1]]

    def panel(self, y, j):
        if j in (4, 5, 6, 7):
            return "hood" if y > self.hood else "deck" if y < self.deck else "top"
        s = "L" if j < 4 else "R"
        if j in (0, 11):
            return "rocker" + s
        for n, a in enumerate(self.seams[::-1]):
            if y > a:
                return ("fender" if n == 0 else f"door{n}") + s
        return "quarter" + s

    def pick(self, name):
        return self.panels.get(name) or self.panels.get(name[:-1]) or ("paint", tuple(self.color))

    def build(self):
        m, ys = self.m, self.ys
        P = [self.section(y) for y in ys]
        g0, g1 = self.green[0][0], self.green[-1][0]

        def cell(i, j):
            y = (ys[i] + ys[i + 1]) / 2
            if 4 <= j <= 7 and (g0 < y < g1 or any(a < y < b for a, b in self.opens)):
                return None
            n = self.panel(y, j)
            return None if n in self.skip else self.pick(n)

        def back(i, j):
            y = (ys[i] + ys[i + 1]) / 2
            if (g0 - .1 < y < g1 + .1 and self.cabin) or any(a < y < b for a, b in self.opens) or (y > self.hood and "hood" in self.skip):
                return self.inner
        shell(m, P, cell, back, self.thick)
        for e, n in ((0, "tail"), (-1, "nose")):
            p, V, F = P[e], P[e], []
            for j in range(6):
                f = [j, j + 1, 11 - j, 12 - j] if j < 5 else [5, 6, 7]
                F.append(f if e else f[::-1])
            k = self.pick(n)
            if n not in self.skip:
                m.poly(V, F, k[0], k[1], smooth=True)
        # greenhouse, with an extra roof rib in each window bay so that roofs can cave in
        gc = []
        for a, b in zip(self.green, self.green[1:]):
            gc.append(a)
            for t in {"W": (.5,), "X": (1 / 3, 2 / 3)}.get(a[2], ()):
                gc.append((lerp(a[0], b[0], t), lerp(a[1], b[1], t), a[2]))
        gc.append(self.green[-1])
        G = []
        for yb, yr, _ in gc:
            z, w = curve(self.roof, yr), self.width(yb) * self.inset
            rw = self.rw if not hasattr(self.rw, "__len__") else curve(self.rw, yr)
            h = [(w, yb, curve(self.top, yb) - .005), (rw, yr, z - .075), (rw * .86, yr, z - .005), (0, yr, z + .02)]
            G.append([Vector((-x, y, zz)) for x, y, zz in h] + [Vector((x, y, zz)) for x, y, zz in h[-2::-1]])
        self.G = G

        def gcell(i, j):
            if j in (0, 5):
                if gc[i][2] == "W":
                    return None
                return self.pick("pillar" + ("L" if j == 0 else "R"))
            return None if "roof" in self.skip else self.pick("roof" if j in (2, 3) else "rail")
        shell(m, G, gcell, None if self.lite else lambda i, j: self.inner, .045)
        for y in [] if self.lite else self.seams + [self.hood, self.deck]:
            self.seam(y, range(1, 4) if y in self.seams else range(4, 8))
        self.guts()

    def seam(self, y, js, w=.007, off=.006):
        if any(self.panel(y + d, j) in self.skip for j in js for d in (-.05, .05)):
            return
        p = self.section(y)
        for s in ((1, 0) if 3 in js else (1,)):
            for j in js:
                a, b = p[j], p[j + 1]
                n = Vector((-(b.z - a.z), 0, b.x - a.x)).normalized() * off
                q = [a + n, b + n]
                if not s:
                    q = [Vector((-v.x, v.y, v.z)) for v in q][::-1]
                d = Vector((0, w, 0))
                self.m.poly([q[0] - d, q[1] - d, q[1] + d, q[0] + d], [[0, 1, 2, 3]], "rubber", (.3, .3, .3))

    def guts(self):
        """Dark blocks that close the engine bay, boot and floor, plus seats and a dashboard."""
        m, h = self.m, self.L / 2
        w = self.width(0)
        g0, g1 = self.green[0][0], self.green[-1][0]
        zf = curve(self.top, g1 + .3)
        fl = self.sill + .05
        hi = .30 if "hood" in self.skip else zf - fl - .16
        if h - g1 > .2:
            m.box((w * 1.35, h - g1 - .1, hi), (0, (h + g1) / 2 - .02, fl + hi / 2), mat="rust", color=(.18, .17, .16), smooth=False)
        if g0 > -h + .4 and not any(a < g0 for a, b in self.opens):
            zr = curve(self.top, g0) - fl - .12
            m.box((w * 1.35, h + g0 - .1, zr), (0, (-h + g0) / 2 + .02, fl + zr / 2), mat="rust", color=(.18, .17, .16), smooth=False)
        m.box((w * 1.84, g1 - g0 + .1, .05), (0, (g0 + g1) / 2, fl), mat="fabric", color=(.14, .13, .12), smooth=False)
        if not self.cabin:
            return
        zb = curve(self.top, g1)
        m.box((w * 1.72, .30, .20), (0, g1 - .10, zb - .09), (12, 0, 0), "plastic", (.20, .19, .18), bevel=.04)
        m.torus(.17, .016, (-w * .42, g1 - .36, zb + .02), (62, 0, 0), color=(.7, .7, .7), seg=12, tseg=4)
        for k in range(self.seats):
            s = -1 if k % 2 == 0 else 1
            self.seat((s * w * .42, lerp(g1, g0, .36 if g1 - g0 < 3 else .22), fl), w * .55)
        if self.bench:
            self.seat((0, lerp(g1, g0, .74), fl), w * 1.45, False)

    def seat(self, loc, w, head=True, color=(.34, .30, .26)):
        m = self.m
        with m.push(loc):
            m.box((w, .46, .17), (0, .05, .17), (4, 0, 0), "fabric", color, bevel=.04)
            m.box((w, .13, .56), (0, -.24, .48), (14, 0, 0), "fabric", color, bevel=.04)
            if head:
                m.box((w * .5, .08, .15), (0, -.34, .84), (14, 0, 0), "fabric", color, smooth=False)

    # ---- fittings ----
    def bumper(self, front=True, z=.44, hgt=.17, out=.07, mat="steel", color=CHROME, reach=.42, drop=0):
        s, h = (1 if front else -1), self.L / 2
        ys = [h - reach, h - .16, h]
        pts = [(-self.width(s * y) * (1 if i else 1.0), s * y, z) for i, y in enumerate(ys)]
        pts += [(-x, y, zz - drop) for x, y, zz in pts[::-1]]
        if not front:
            pts = pts[::-1]
        a = hgt / 2
        # travelling left -> right along the front, 'out' (right-hand side of travel) must be +y, so reverse
        sweep(self.m, pts[::-1], [(-.03, -a), (out * .8, -a), (out, -a * .5), (out, a * .5), (out * .8, a), (-.03, a)], mat, color)

    def lamps(self, front=True, z=.62, x=.62, w=.26, hgt=.15, mat="steel", color=CHROME, lens=None, dead=(), y=None):
        s = 1 if front else -1
        y = s * (self.L / 2 if y is None else y)
        lens = lens or ((.75, .74, .68) if front else rgb("#7a1512"))
        for k in (-1, 1):
            p = (k * x * self.width(y), y, z)
            self.m.box((w + .05, .07, hgt + .05), p, (0, 0, -k * s * 12), mat, color, bevel=.015)
            if k in dead:
                self.m.box((w, .03, hgt), (p[0], y + s * .032, z), (0, 0, -k * s * 12), "concrete", (.05, .05, .05), smooth=False)
            else:
                self.m.box((w, .05, hgt), (p[0], y + s * .03, z), (0, 0, -k * s * 12), "plastic", lens, bevel=.02, gloss=.75)

    def grille(self, z=.60, w=.7, hgt=.16, bars=4, mat="steel", color=CHROME):
        m, y = self.m, self.L / 2
        m.box((w, .04, hgt), (0, y, z), mat="plastic", color=(.04, .04, .04), smooth=False)
        for i in range(bars):
            m.box((w, .02, .014), (0, y + .025, z + hgt * ((i + .5) / bars - .5)), mat=mat, color=color, smooth=False)

    def wheels(self, states="ok ok ok ok", steer=0, z=None, **k):
        """Order: rear left, rear right, front left, front right."""
        for i, st in enumerate(states.split()):
            s, y = (-1 if i % 2 == 0 else 1), self.wy[i // 2]
            wheel(self.m, (s * (self.width(y) - self.ww * .55), y, self.wr if z is None else z), self.wr, self.ww, s, st,
                  steer if i > 1 else 0, **k)

    def windscreen(self, front=True, keep=.55, whole=False, n=7):
        g = self.G[-1 if front else 0]
        a, b, c, d = g[0].copy(), g[1].copy(), g[5].copy(), g[6].copy()
        for v in (a, d):
            v.x *= .93
        for v in (b, c):
            v.x *= .97
        if whole:
            mid = (a + b + c + d) / 4 + Vector((0, -.05 if front else .05, -.05))
            V, F = [a, b, c, d, mid], [[0, 1, 4], [1, 2, 4], [2, 3, 4], [3, 0, 4]]
            self.m.poly(V, F if front else [f[::-1] for f in F], "plastic", (.20, .23, .23), gloss=.7)
        else:
            shard_pane(self.m, a, b, c, d, n, keep)

    def door(self, y0, y1, side, at, rot, color, window=True):
        """A detached door slab, hinged at its front edge (local origin)."""
        m, w = self.m, y1 - y0
        zt = curve(self.top, (y0 + y1) / 2)
        z0 = self.sill + .10
        s = side
        with m.push(at, rot):
            P = [[Vector((s * x, -w + t * w, z)) for x, z in ((-.03, z0), (.03, lerp(z0, zt, .3)), (.035, lerp(z0, zt, .7)), (-.02, zt))]
                 for t in (0, .5, 1)]
            P = [c[::1] for c in (P if s < 0 else P[::-1])]
            shell(m, P, lambda i, j: color, lambda i, j: ("plastic", (.22, .2, .19)), .07)
            if window:
                zr = curve(self.roof, 0) - .06
                m.tube([(-s * .02, -w + .03, zt), (-s * .22, -w + .05, zr), (-s * .20, -w * .45, zr), (-s * .02, -.05, zt)],
                       .018, color[0], color[1], 4, False)

    def underbody(self):
        m, h, w = self.m, self.L / 2, self.width(0)
        z = self.sill
        m.box((w * 1.3, self.L - .5, .06), (0, 0, z + .02), mat="rust", color=(.55, .48, .42), smooth=False)
        m.box((w * 1.86, self.wy[1] - self.wy[0] - self.arch * 2 - .04, .05), (0, sum(self.wy) / 2, z + .02), mat="rust", color=(.62, .54, .47), smooth=False)
        for s in (-1, 1):
            m.box((.09, self.L - .7, .07), (s * w * .52, 0, z - .03), mat="rust", color=(.45, .4, .36), smooth=False)
        m.box((.26, 2.2, .10), (.0, .1, z), mat="rust", color=(.35, .32, .3), smooth=False)
        m.tube([(.12, h - 1.0, z - .02), (.14, .6, z - .06), (.16, -.6, z - .06), (.36, -1.0, z - .05)], .032, "rust", (.95, .8, .7), 6)
        m.cyl(.10, .55, (.42, -1.75, z - .03), axis="x", mat="rust", color=(.9, .75, .65), seg=10)
        m.box((.60, .5, .2), (-.2, -.95, z - .0), mat="steel", color=(.4, .4, .4), bevel=.04)
        m.box((.46, .55, .22), (0, self.wy[1], z - .02), mat="steel", color=(.45, .44, .42), bevel=.05)
        for y in self.wy:
            m.cyl(.035, w * 1.5, (0, y, self.wr), axis="x", mat="rust", color=(.6, .5, .45), seg=8)
            for s in (-1, 1):
                m.beam((s * .2, y + .2, z), (s * w * .72, y, self.wr - .03), .05, mat="rust", color=(.5, .42, .38), smooth=False)


def engine(m, loc, s=1.0, yaw=0):
    """V-ish lump: block, heads, air filter, belts, hoses."""
    with m.push(loc, (0, 0, yaw), s):
        m.box((.34, .52, .30), (0, 0, .15), mat="rust", color=(.75, .66, .6), bevel=.03)
        for k in (-1, 1):
            m.box((.15, .48, .13), (k * .17, 0, .33), (0, k * 28, 0), "steel", (.55, .54, .52), bevel=.02)
        m.cyl(.15, .09, (0, .02, .44), mat="paint", color=rgb("#74502c"), seg=12, bevel=.015)
        m.cyl(.085, .05, (0, .30, .14), axis="y", mat="steel", color=GUN, seg=10)
        m.cyl(.06, .05, (.15, .30, .30), axis="y", mat="steel", color=GUN, seg=8)
        m.tube([(-.1, .22, .38), (-.2, .4, .3), (-.1, .5, .12)], .025, "rubber", (.9, .9, .9), 5)


def sedan_burnt():
    m = Model("sedan_burnt")
    burnt, white = ("rust", (.80, .66, .58)), ("paint", (.50, .47, .44))
    c = Car(m, color=rgb("#56707c"), skip=("hood", "door1R"), panels={
        "roof": burnt, "rail": burnt, "pillar": burnt, "top": burnt, "door1L": ("rust", (.62, .55, .50)), "fenderL": white, "fenderR": burnt,
        "deck": white, "nose": burnt, "tail": white}, inner=("rust", (.20, .17, .15)))
    c.bumper(True, mat="rust", color=(.6, .55, .5), drop=.10)
    c.bumper(False, mat="steel", color=(.6, .58, .55))
    c.lamps(True, dead=(-1, 1), mat="rust", color=(.6, .5, .45))
    c.lamps(False, z=.72, w=.30, dead=(1,), mat="rust", color=(.5, .45, .4))
    c.grille(mat="rust", color=(.6, .5, .4))
    c.windscreen(True, .3)
    c.windscreen(False, .4)
    c.wheels("flat rim hub flat", steer=14, z=.27, rim="rust", rimc=(.7, .6, .55))
    engine(m, (0, 1.55, .50), 1.0)
    m.box((.60, .06, .36), (0, 2.08, .60), mat="rust", color=(.45, .4, .36), smooth=False)
    # bonnet thrown up against the screen
    with m.push((.05, 1.02, .97), (62, 4, 0)):
        m.sheet(1.42, 1.05, (0, .5, 0), mat="rust", color=(.80, .68, .6), n=4, wave=.05, thick=.03, wave_scale=1.6)
    bash(m, (.15, -.15, 1.45), (.95, .9, .5), (0, 0, -.26))
    bash(m, (-.9, 1.9, .7), (.7, .9, .7), (.24, -.16, .02))
    bash(m, (.95, -1.2, .7), (.4, .8, .5), (-.16, 0, 0))
    m.crush(.035, 2.2)
    soot(m, (0, .9, .9), 1.5, .62)
    pose(m, (-1.2, 2.5, 0), .03)
    c.m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


def hatchback_flipped():
    m = Model("hatchback_flipped")
    c = Car(m, L=3.9, wy=(-1.22, 1.24), wr=.29, arch=.35, sill=.22, color=rgb("#8f2f27"),
            top=[(-1.95, .80), (-1.85, .92), (0, .92), (.95, .90), (1.75, .76), (1.95, .64)],
            hw=[(-1.95, .74), (-1.8, .81), (-1.2, .84), (0, .85), (1.3, .84), (1.75, .79), (1.95, .68)],
            green=[(-1.88, -1.45, "P"), (-1.55, -1.28, "W"), (-.42, -.42, "P"), (-.30, -.30, "W"), (.82, .18, "P"), (.96, .28, "")],
            roof=[(-1.45, 1.38), (-.4, 1.46), (.28, 1.41)], rw=.58, seams=[-.36, .86], deck=-1.9,
            panels={"door1R": ("paint", rgb("#77858c")), "hood": ("rust", (.85, .72, .62)), "tail": ("paint", rgb("#7c2a23"))},
            inner=("fabric", (.13, .12, .12)))
    c.underbody()
    c.bumper(True, z=.42, mat="plastic", color=(.22, .22, .22))
    c.lamps(True, z=.60, dead=(1,), w=.22, mat="plastic", color=(.2, .2, .2))
    c.lamps(False, z=.74, x=.78, w=.14, hgt=.24, mat="plastic", color=(.2, .2, .2))
    c.grille(z=.58, w=.6, hgt=.08, bars=2, mat="plastic", color=(.2, .2, .2))
    c.windscreen(True, .5)
    c.windscreen(False, .5)
    c.wheels("ok hub ok ok", steer=-16)
    # crushed onto its roof: pillars fold, one corner lower
    m.warp(lambda v: Vector((v.x + .10 * max(0, v.z - .9), v.y - .16 * max(0, v.z - .9), v.z - max(0, v.z - .92) * (.04 + .10 * v.y / 2))))
    bash(m, (-.9, .1, .6), (.4, .8, .5), (.15, 0, 0))
    m.crush(.03, 2.4)
    pose(m, (180 - 5, 5, 0), .02)
    m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


def taxi_wreck():
    m = Model("taxi_wreck")
    Y = rgb("#d39a1e")
    c = Car(m, color=Y, top=[(-2.35, .86), (-2.25, .96), (-1.5, .98), (0, .95), (.95, .93), (2.15, .83), (2.35, .74)], sill=.25,
            panels={"door2R": ("paint", (.42, .42, .42)), "deck": ("rust", (.9, .75, .62))}, skip=("door1L",))
    c.bumper(True, mat="rubber", color=(1.2, 1.2, 1.2), z=.46)
    c.bumper(False, mat="rubber", color=(1.2, 1.2, 1.2), drop=.18)
    c.lamps(True, z=.65, dead=(-1,), w=.28)
    c.lamps(False, z=.74, w=.34)
    c.grille(z=.64, w=.72, hgt=.18)
    c.windscreen(True, whole=True)
    c.windscreen(False, .5)
    c.wheels("flat flat ok rim", steer=-22, z=.29, rimc=(.6, .6, .6))
    # chequer band
    for s in (-1, 1):
        for i in range(14):
            y = -.98 + i * .13
            if s < 0 and y > -.28:
                continue
            p = c.side(y)
            m.box((.03, .13, .065), (s * p[3][0], y, p[3][1] - .035 - (i % 2) * .065), (0, 0, 0), "paint", (.07, .07, .07), smooth=False)
    # roof light, knocked skew
    with m.push((.10, -.12, 1.47), (6, 8, 24)):
        m.box((.62, .20, .19), (0, 0, .09), mat="plastic", color=(.86, .80, .62), bevel=.03, taper=(.9, .7))
        m.box((.42, .012, .08), (0, .10, .08), mat="paint", color=(.06, .06, .06), smooth=False)
        m.box((.42, .012, .08), (0, -.10, .08), mat="paint", color=(.06, .06, .06), smooth=False)
    c.door(-.26, .86, -1, (-1.02, .84, .02), (0, 0, -48), ("paint", Y))
    bash(m, (.7, 2.3, .6), (.9, 1.1, .8), (-.12, -.42, .05))
    bash(m, (-.2, -.7, 1.45), (.8, .6, .5), (0, 0, -.14))
    bash(m, (.95, -.6, .6), (.4, .7, .5), (-.14, 0, 0))
    m.crush(.028, 2.2)
    pose(m, (1.0, -1.6, 0), .03)
    m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


def pickup_wreck():
    m = Model("pickup_wreck")
    B, B2 = rgb("#4a7a78"), rgb("#b9b09a")
    c = Car(m, L=5.2, wy=(-1.55, 1.65), wr=.38, ww=.24, arch=.45, sill=.38, color=B,
            top=[(-2.6, 1.10), (0, 1.12), (1.15, 1.12), (2.4, 1.05), (2.6, .98)], crown=.025,
            hw=[(-2.6, .88), (-2.45, .92), (0, .95), (1.7, .94), (2.42, .91), (2.6, .83)],
            green=[(-.62, -.52, "P"), (-.42, -.38, "W"), (.92, .42, "P"), (1.08, .54, "")],
            roof=[(-.52, 1.74), (.1, 1.78), (.54, 1.74)], rw=.70, seams=[-.36, 1.0], hood=1.16, deck=-2.55,
            opens=((-2.5, -.74),), extra=[-1.2], bench=False, inner=("rust", (.55, .47, .42)),
            panels={"doorL": ("paint", B2), "door1L": ("paint", B2), "hood": ("rust", (.85, .7, .6)), "roof": ("paint", rgb("#7f9a92"))})
    m.box((1.62, 1.8, .06), (0, -1.6, .66), mat="rust", color=(.7, .6, .52), smooth=False)
    m.box((1.66, .07, .52), (0, -.72, .88), mat="paint", color=B, smooth=False)
    for s in (-1, 1):
        m.box((.26, .74, .28), (s * .72, -1.55, .80), mat="rust", color=(.6, .52, .46), bevel=.05)
    c.bumper(True, z=.55, hgt=.2)
    c.bumper(False, z=.52, hgt=.16, drop=.2, mat="rust", color=RUST)
    c.lamps(True, z=.84, x=.74, w=.24, hgt=.2, dead=(1,))
    c.lamps(False, z=.90, x=.90, w=.10, hgt=.26, mat="paint", color=B)
    c.grille(z=.84, w=.95, hgt=.24, bars=5)
    c.windscreen(True, .5)
    c.windscreen(False, .7)
    c.wheels("flat ok hub flat", steer=10, z=.34, rim="paint", rimc=(.75, .72, .65))
    # load: rotten planks, bags, a tyre
    for i in range(4):
        m.box((.22, 2.0, .045), (-.45 + i * .27, -1.75 - .1 * i, .98 + .05 * i), (m.rng.uniform(-9, 14), m.rng.uniform(-8, 8), m.rng.uniform(-14, 14)), "wood", (.85, .78, .68), vary=.2, smooth=False)
    bag(m, .32, (-.45, -1.2, 1.10), (.16, .17, .16))
    bag(m, .28, (.42, -2.1, 1.02), (.60, .60, .55))
    m.torus(.24, .10, (.38, -1.15, 1.20), (28, 12, 0), color=(1, 1, 1), seg=12, tseg=6)
    bash(m, (-.8, 2.5, .8), (1.0, 1.0, .8), (.16, -.34, -.04))
    bash(m, (.2, .1, 1.8), (.8, .6, .5), (0, 0, -.16))
    bash(m, (1, -1.6, .9), (.4, .8, .5), (-.12, 0, -.05))
    m.crush(.03, 2.0)
    pose(m, (-1.5, -2.5, 0), .03)
    m.export_opts = dict(ao_dist=1.1, rays=16)
    return m


def van_wreck():
    m = Model("van_wreck")
    W = rgb("#a9a79c")
    c = Car(m, L=5.0, wy=(-1.55, 1.60), wr=.34, ww=.22, arch=.41, sill=.30, color=W,
            top=[(-2.5, 1.12), (1.3, 1.12), (1.75, 1.08), (2.3, .98), (2.5, .84)], inset=.96, crown=.04,
            hw=[(-2.5, .92), (-2.4, .96), (0, .98), (1.6, .96), (2.3, .90), (2.5, .78)],
            green=[(-2.46, -2.40, "P"), (-2.34, -2.28, "X"), (-1.0, -1.0, "X"), (.30, .24, "P"), (.42, .36, "W"), (1.50, .94, "P"), (1.70, 1.08, "")],
            roof=[(-2.4, 2.08), (-.8, 2.16), (1.08, 2.02)], rw=.80, seams=[-1.0, .36, 1.42], hood=1.76, deck=-2.48,
            skip=("door2R",), seats=2, bench=False, inner=("rust", (.34, .29, .26)),
            panels={"door1L": ("paint", rgb("#6d7f8a")), "fenderR": ("rust", (.8, .68, .6)), "hood": ("paint", rgb("#8f8c80"))})
    # painted waistband, faded
    for s in (-1, 1):
        for y, l in ((-1.68, 1.3), (-.32, 1.2) if s < 0 else (-1.68, 1.3)):
            m.box((.03, l, .08), (s * .985, y, .92), mat="paint", color=rgb("#a8452e"), cuts=2, smooth=False)
    c.bumper(True, z=.50, mat="rubber", color=(1.2, 1.2, 1.2))
    c.lamps(True, z=.74, x=.74, w=.26, hgt=.18, dead=(1,), mat="plastic", color=(.2, .2, .2))
    c.grille(z=.74, w=.8, hgt=.14, bars=3, mat="plastic", color=(.3, .3, .3))
    c.windscreen(True, whole=True)
    c.wheels("flat hub flat ok", steer=8, z=.31)
    # back: one door hanging, one gone, rubbish inside
    m.box((1.5, .05, 1.5), (0, -2.38, 1.2), mat="rust", color=(.10, .09, .09), smooth=False)
    for k, x in enumerate((-.46, .40)):
        with m.push((x, -2.52, 1.24), (4, 0, 0) if k == 0 else (22, 8, 0)):
            m.box((.78, .06, 1.42), mat="paint", color=W if k == 0 else rgb("#8b8a80"), bevel=.02, cuts=1)
            m.box((.52, .07, .42), (0, -.005, .38), mat="plastic", color=(.05, .06, .06), smooth=False)
            m.box((.12, .08, .18), (.34, 0, -.3), mat="plastic", color=rgb("#7a1512"), gloss=.6, smooth=False)
    # scene through the missing sliding door
    for i in range(4):
        m.box((.46, .42, .36), (.52 - (i % 2) * .5, -.75 + (i // 2) * .5, .56), (0, 0, m.rng.uniform(-20, 20)), "cardboard", (.95, .88, .8), vary=.15, smooth=False)
    bag(m, .26, (.62, -.2, .92), (.14, .15, .15))
    # sliding door on the ground, leaning
    with m.push((1.36, -.42, .52), (0, -58, 6)):
        m.box((1.0, 1.2, .06), mat="paint", color=rgb("#8f8c80"), bevel=.02, cuts=2, dent=.05)
    bash(m, (.2, -1.0, 2.2), (.9, 1.1, .7), (0, 0, -.30))
    bash(m, (.8, 2.4, .7), (.8, .8, .9), (-.14, -.26, 0))
    bash(m, (-1, -.4, 1.2), (.4, 1.1, .8), (.16, 0, 0))
    m.crush(.035, 1.8)
    pose(m, (1.2, 2.0, 0), .03)
    m.export_opts = dict(ao_dist=1.1, rays=16)
    return m


def crushed_cars():
    """Three cars pancaked by the scrapyard press and stacked crooked."""
    m = Model("crushed_cars")
    cols = [rgb("#56707c"), rgb("#8f3428"), rgb("#b9a24a")]
    zz = 0
    for k, (dx, dy, yaw, h, rot) in enumerate(((0, 0, 0, .74, 0), (.14, -.18, 7, .66, 180), (-.16, .16, -9, .62, 0))):
        nv = len(m.cur.bm.verts)
        c = Car(m, L=4.3, wy=(-1.30, 1.30), wr=.30, arch=.36, color=cols[k], cabin=False, lite=True, sill=.22,
                top=[(-2.15, .84), (-2.05, .93), (0, .94), (.95, .92), (1.95, .78), (2.15, .66)],
                hw=[(-2.15, .76), (-2.0, .84), (0, .89), (1.5, .87), (1.95, .82), (2.15, .70)],
                skip=("hood",) if k == 1 else (), inner=("rust", (.30, .26, .23)),
                panels={"roof": ("rust", (.85, .70, .6)) if k != 2 else ("paint", [(.72, .70, .64)][0]), "fenderR": ("rust", (.8, .68, .6)),
                        "deck": ("paint", tuple(x * .8 for x in cols[(k + 1) % 3])), "door1L": ("paint", cols[(k + 1) % 3])})
        c.bumper(True, hgt=.14)
        c.lamps(True, z=.60, dead=(1,) if k else (-1,), w=.24)
        for s in (-1, 1):
            m.box((.28, .05, .12), (s * .5, -2.16, .74), mat="plastic", color=rgb("#7a1512") if s != 1 - k else (.05, .05, .05), smooth=False)
        if k == 0:
            wheel(m, (.80, 1.30, .30), .30, .20, 1, "ok", 12, seg=12)
        elif k == 1:
            wheel(m, (.80, -1.30, .36), .30, .20, 1, "rim", 14, rim="rust", rimc=RUST, seg=12)
            m.box((.42, .55, .26), (0, 1.4, .56), (0, 6, 12), "rust", (.7, .6, .52), bevel=.03)
        off = Vector([m.rng.uniform(-50, 50) for _ in range(3)])
        q = Euler((R(m.rng.uniform(-2, 2)), R(m.rng.uniform(-3, 3)), R(yaw + rot))).to_matrix()
        m.cur.bm.verts.ensure_lookup_table()
        for v in m.cur.bm.verts[nv:]:
            p = v.co.copy()
            z = p.z
            # body squashed a little, greenhouse folded nearly flat, sides bulge out
            z = z * .60 if z < .92 else .55 + (z - .92) * .26 - .10 * math.exp(-((p.y + .2) / .8) ** 2) * (abs(p.x) < .6)
            p = Vector((p.x * (1.06 + .05 * math.sin(p.y * 3 + k)), p.y, z * h / .70))
            p += noise.noise_vector(Vector((p.x * 1.6, p.y * 1.9, p.z * 2.5)) + off) * Vector((.10, .10, .11)).length * .62
            v.co = q @ p + Vector((dx, dy, zz))
        zz += h * .92
    for i in range(4):   # hanging wires
        x = 1.0 + .1 * i
        m.tube([(x - .2, 1.2 + i * .15, .95), (x, 1.3 + i * .2, .6), (x + .02, 1.35 + i * .2, .2)], .012, "rubber", (.9, .9, .9), 3, False)
    m.box((.95, .06, .10), (.45, -2.10, 1.32), (10, 14, -8), "steel", CHROME, bevel=.02)
    pose(m, (0, 0, 0), .10)
    m.export_opts = dict(ao_dist=.8, rays=16)
    return m


def boat_wreck():
    m = Model("boat_wreck")
    L = 5.0
    hw = [(-2.5, .92), (-1, 1.02), (.6, .96), (1.6, .66), (2.2, .32), (2.5, .04)]
    keel = [(-2.5, .10), (.8, .06), (1.8, .26), (2.5, .78)]
    top = [(-2.5, .92), (.5, .98), (2.5, 1.22)]
    ys = [-2.5, -1.9, -1.3, -.8, -.3, .2, .7, 1.2, 1.6, 2.0, 2.3, 2.5]
    W, B, S = rgb("#c3c0b2"), rgb("#7e3a2e"), rgb("#33566b")

    def sec(y):
        w, k, t = curve(hw, y), curve(keel, y), curve(top, y)
        h = [(0, k), (w * .5, k + (t - k) * .14), (w * .86, k + (t - k) * .36), (w * .95, k + (t - k) * .62), (w, k + (t - k) * .74), (w * 1.03, t)]
        return [Vector((x, y, z)) for x, z in h[::-1]] + [Vector((-x, y, z)) for x, z in h[1:]]
    P = [sec(y) for y in ys]
    hole = {(5, 6), (6, 6), (6, 7), (5, 7), (4, 6)}

    def cell(i, j):
        if (i, j) in hole:
            return None
        k = j if j < 5 else 9 - j
        return ("paint", S) if k == 1 else ("paint", W) if k in (0, 2) else ("paint", B)
    shell(m, P, cell, lambda i, j: ("wood", (.55, .50, .44)), .05)
    # splintered planking around the hole
    g = m.rng
    for i in range(9):
        y, z = g.uniform(-.2, 1.1), g.uniform(.28, .75)
        m.box((.02, g.uniform(.2, .45), .07), (-curve(hw, y) * .90, y, z), (g.uniform(-30, 30), g.uniform(-25, 25), g.uniform(-22, 22)), "wood", (.95, .85, .7), vary=.2, smooth=False)
    p = P[0]
    m.poly([v for v in p], [[0, 1, 9, 10], [1, 2, 8, 9], [2, 3, 7, 8], [3, 4, 6, 7], [4, 5, 6]], "paint", W, two_sided=True)
    for s in (-1, 1):   # gunwale
        m.tube([(s * curve(hw, y) * 1.03, y, curve(top, y) + .02) for y in ys[::2] + [2.5]], .035, "wood", (.75, .6, .45), 5, False)
    # foredeck, ribs, benches, floor
    fd = [y for y in ys if y >= 1.2]
    shell(m, [[Vector((x * curve(hw, y), y, curve(top, y) + .02 + .05 * (1 - abs(x)))) for x in (-1, 0, 1)] for y in fd], lambda i, j: ("paint", W), None, .03)
    for y in (-1.6, -.5, .75):
        w = curve(hw, y)
        m.box((w * 1.86, .28, .05), (0, y, .62), (0, 0, 0 if y != .75 else 9), "wood", (.85, .74, .6), smooth=False)
    m.box((1.2, 3.2, .04), (0, -.8, .26), mat="wood", color=(.6, .53, .45), smooth=False)
    # windscreen frame, wheel, outboard with cowl knocked off
    with m.push((0, 1.20, 1.04), (-24, 0, 0)):
        m.tube([(-.72, -.25, 0), (-.62, 0, .40), (.62, 0, .40), (.72, -.25, 0)], .022, "steel", CHROME, 5, False)
        shard_pane(m, (-.70, -.02, .02), (-.60, 0, .38), (.60, 0, .38), (.70, -.02, .02), 6, .7)
    m.torus(.17, .018, (.4, .95, .95), (60, 0, 0), color=(.8, .8, .8), seg=12, tseg=4)
    with m.push((.05, -2.62, .95), (-16, 0, 10)):
        m.box((.34, .50, .36), (0, -.05, .26), mat="paint", color=(.16, .17, .19), bevel=.07, seg=2, taper=(.8, .8))
        m.box((.36, .52, .05), (0, -.05, .10), mat="paint", color=rgb("#a8452e"), bevel=.01)
        m.box((.13, .26, .72), (0, -.06, -.28), mat="steel", color=(.5, .5, .5), bevel=.03)
        m.cyl(.07, .34, (0, -.10, -.66), axis="y", mat="steel", color=(.5, .5, .5), seg=8)
        for a in range(3):
            m.box((.06, .02, .17), (.10 * math.sin(R(a * 120)), -.29, -.66 + .10 * math.cos(R(a * 120))), (0, a * 120, 25), "steel", (.7, .65, .5), smooth=False)
    # weed, net and junk aboard
    m.sheet(1.3, 1.0, (-.1, -1.05, .72), (6, 12, 20), "fabric", rgb("#4c6350"), n=4, wave=.16, thick=.02)
    junk(m, 8, (-.6, -2.1, .34), (.6, .4, .5), (.12, .34))
    m.tube([(.9, 1.6, 1.1), (1.15, 1.3, .7), (1.05, .8, .3), (1.3, .3, .05), (1.0, -.4, .02)], .022, "fabric", (.8, .72, .55), 5)
    m.crush(.025, 1.8)
    pose(m, (3, 17, 0), .04)
    m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


# ---- tier 6 --------------------------------------------------------------
def city_bus():
    m = Model("city_bus")
    C, U = rgb("#b9b5a6"), rgb("#2f6d70")
    gr = [(-4.94, -4.90, "P"), (-4.70, -4.66, "W")]
    y = -4.70
    for i in range(6):
        y += 1.30
        gr += [(y, y, "P"), (y + .11, y + .11, "W")]
        y += .11
    gr[-1] = (y, y, "W")
    gr += [(4.72, 4.62, "P"), (4.95, 4.84, "")]
    dr = [-4.9, -2.0, -.8, 3.72, 4.74]
    c = Car(m, L=10.0, wy=(-2.75, 2.95), wr=.48, ww=.28, arch=.58, sill=.36, color=U, inset=.995, crown=0,
            top=[(-5, 1.34), (5, 1.34)], hw=[(-5, 1.16), (-4.8, 1.25), (4.6, 1.25), (4.85, 1.20), (5, 1.08)], green=gr,
            roof=[(-5, 2.90), (5, 2.90)], rw=1.18, seams=dr, hood=4.96, deck=-4.96, cabin=False,
            skip=("door1R",), extra=[-3.8, 0, 1, 2], inner=("plastic", (.20, .21, .20)),
            panels={"roof": ("paint", C), "rail": ("paint", C), "pillar": ("paint", C), "door3": ("rust", (.85, .72, .62)),
                    "rocker": ("rust", (.6, .5, .45)), "door2L": ("paint", rgb("#3b7f7e")), "quarterR": ("rust", (.8, .65, .55))})
    # stripe
    for s in (-1, 1):
        m.box((.02, 6.2, .16), (s * 1.255, -.55, 1.10), mat="paint", color=rgb("#c58a2a"), cuts=3, smooth=False)
    # tail wall, front mask, destination box
    m.box((2.3, .08, .62), (0, -4.93, 1.62), mat="paint", color=C, cuts=2)
    m.box((2.3, .08, .34), (0, -4.90, 2.68), mat="paint", color=C, cuts=1)
    m.box((1.5, .04, .62), (0, -4.99, .98), mat="rust", color=(.12, .11, .10), smooth=False)
    for i in range(4):
        m.box((1.4, .03, .03), (0, -5.02, .76 + i * .14), (30, 0, 0), "steel", (.5, .5, .5), smooth=False)
    m.box((2.16, .10, .36), (0, 4.88, 2.66), mat="paint", color=(.10, .10, .11), bevel=.02)
    for i in range(16):   # dead flip-dot destination
        m.box((.05, .02, .05 + .10 * (i * 7 % 3 == 0)), (-.62 + i * .082, 4.94, 2.66 + .04 * ((i * 5) % 3 - 1)), mat="plastic", color=rgb("#c9852a"), smooth=False)
    m.box((.06, .06, 1.2), (0, 4.94, 1.94), (4, 0, 0), "rubber", (.9, .9, .9), smooth=False)
    a, b = Vector((-1.05, 4.99, 1.38)), Vector((1.05, 4.90, 2.46))
    shard_pane(m, a, (a.x, b.y, b.z), (-.04, b.y, b.z), (-.04, a.y, a.z), 6, .8, t=.6)
    V = [Vector((.05, 4.97, 1.38)), Vector((1.05, 4.95, 1.38)), Vector((1.05, 4.88, 2.46)), Vector((.05, 4.90, 2.46)), Vector((.5, 4.84, 1.85))]
    m.poly(V, [[1, 0, 4], [2, 1, 4], [3, 2, 4], [0, 3, 4]], "plastic", (.24, .27, .27), gloss=.6)
    c.bumper(True, z=.50, hgt=.26, mat="rubber", color=(1.1, 1.1, 1.1), out=.10, reach=.5)
    c.bumper(False, z=.50, hgt=.22, mat="rubber", color=(1.1, 1.1, 1.1), out=.08, drop=.14)
    for k in (-1, 1):
        for i in range(2):
            m.cyl(.10, .06, (k * (.66 + i * .23), 5.02, .90), axis="y", mat="steel", color=CHROME, seg=10)
            if not (k > 0 and i == 0):
                m.cyl(.08, .07, (k * (.66 + i * .23), 5.03, .90), axis="y", mat="plastic", color=(.75, .74, .68), seg=10, gloss=.7)
        m.box((.18, .05, .30), (k * .98, -5.02, .95), mat="plastic", color=rgb("#7a1512"), gloss=.6, bevel=.02)
        m.tube([(k * 1.12, 4.8, 2.5), (k * 1.42, 5.05, 2.45), (k * 1.44, 5.08, 2.2)], .018, "steel", GUN, 4, False)
        m.box((.18, .06, .34), (k * 1.44, 5.08, 2.05), (0, k * 10, 0), "plastic", (.12, .12, .12), bevel=.02)
    c.wheels("flat flat flat ok", steer=10, z=.44, rimc=(.7, .68, .62))
    # interior: aisle floor, seats, poles, a driver's bulkhead
    m.box((2.3, 9.7, .05), (0, 0, .92), mat="rubber", color=(1.2, 1.2, 1.2), smooth=False)
    for i in range(6):
        for s in (-1, 1):
            if (i, s) in ((3, 1), (1, -1), (5, 1)):
                continue
            y = -3.9 + i * 1.25
            m.box((.86, .42, .10), (s * .70, y, 1.28), (6, 0, 0), "plastic", rgb("#a65a2c"), bevel=.03)
            m.box((.86, .08, .60), (s * .70, y - .24, 1.58), (12, 0, 0), "plastic", rgb("#a65a2c"), bevel=.03)
    for y in (-3, -.5, 2):
        m.cyl(.02, 1.9, (.3, y, 1.8), (3, 5, 0), "steel", rgb("#c9a227"), 5, cap=False)
    m.box((.06, .5, 1.1), (.98, 4.62, 1.0), (0, 0, 60), "paint", U, smooth=False)       # folded front door leaf
    m.box((.05, .34, .7), (1.05, 4.62, 1.75), (0, 0, 60), "plastic", (.1, .12, .12), gloss=.5, smooth=False)
    # roof hatch and hvac pod, then the collapse
    m.box((1.5, 1.7, .22), (0, -3.4, 2.98), mat="paint", color=(.55, .54, .50), bevel=.05)
    m.box((.7, .7, .10), (.1, 2.9, 2.96), (14, 0, 8), "paint", (.6, .6, .56), bevel=.02)
    bash(m, (.3, .5, 3.0), (1.7, 2.6, 2.4), (.10, 0, -1.05))
    bash(m, (1.2, 1.0, 1.4), (.7, 1.8, 1.2), (-.26, 0, 0))
    bash(m, (-1.1, 5.0, 1.0), (1.1, 1.3, 1.1), (.24, -.40, -.05))
    m.crush(.05, 1.1)
    soot(m, (.3, -4.6, 2.2), 1.8, .55, 1.2)
    pose(m, (-.8, 2.2, 0), .05)
    m.export_opts = dict(ao_dist=1.8, rays=16)
    return m


def shipping_container():
    m = Model("shipping_container")
    C, D = rgb("#8a3d28"), rgb("#6e3426")
    X, L, H, z0 = 1.20, 3.03, 2.55, .14
    n = 20
    ys = []
    for i in range(n):
        for k, o in ((0, 0), (.36, 0), (.5, 1), (.86, 1)):
            ys.append((-L + (i + k) * 2 * L / n, o * .05))
    ys.append((L, 0))
    zs = [z0, 1.05, 1.9, H]
    off = Vector((3, 7, 1))

    def skin(i, j):
        p = Vector((0, i * .11, j * 1.2))
        return ("rust", (.92, .78, .68)) if noise.noise(p * .9 + off) + (.22 if j == 0 else 0) > .24 else ("paint", C)
    dark = lambda i, j: ("rust", (.32, .28, .26))
    shell(m, [[Vector((-X + o, y, z)) for z in zs] for y, o in ys], skin, dark, .02, smooth=False)
    shell(m, [[Vector((X - o, y, z)) for z in zs[::-1]] for y, o in ys], lambda i, j: skin(i + 60, 2 - j), dark, .02, smooth=False)
    ry = ys[::2] + [ys[-1]]
    shell(m, [[Vector((x, y, H + .02 - (o > 0) * .03)) for x in (-X, -.4, .4, X)] for y, o in ry], lambda i, j: skin(i * 2 + 130, j), dark, .02, smooth=False)
    xs = [(-X + (i + k) * 2 * X / 8, o * .05) for i in range(8) for k, o in ((0, 0), (.36, 0), (.5, 1), (.86, 1))] + [(X, 0)]
    shell(m, [[Vector((x, -L + o, z)) for z in (H, 1.2, z0)] for x, o in xs], lambda i, j: skin(i + 200, j), dark, .02, smooth=False)
    m.box((2 * X, 2 * L, .06), (0, 0, z0 + .03), mat="wood", color=(.6, .53, .45), smooth=False)
    F = ("paint", D)
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.box((.16, .16, H), (sx * (X - .02), sy * (L - .02), H / 2 + .07), mat=F[0], color=F[1], smooth=False)
            for z in (.09, H + .05):
                m.box((.20, .22, .18), (sx * (X - .01), sy * (L - .01), z), mat="steel", color=(.5, .48, .46), bevel=.02)
        for z in (.12, H + .02):
            m.box((.10, 2 * L, .14), (sx * X, 0, z), mat=F[0], color=F[1], cuts=2, smooth=False)
    for sy in (-1, 1):
        for z in (.12, H + .02):
            m.box((2 * X, .12, .16), (0, sy * L, z), mat=F[0], color=F[1], smooth=False)
    # doors at the front: one wide open, one ajar and buckled
    for s, a in ((-1, -118), (1, 52)):
        with m.push((s * (X - .06), L + .07, 0), (0, 0, a * -s if s > 0 else -a)):
            w = X - .08
            cx = -s * w / 2
            m.box((w, .05, H - .28), (cx, 0, H / 2 + .08), mat="paint", color=C if s < 0 else (.60, .50, .42), cuts=3, dent=.05, dent_scale=1.2)
            for z in (.28, .95, 1.62, 2.38):
                m.box((w - .05, .08, .10), (cx, .02, z), mat="paint", color=D, smooth=False)
            for o in (.32, .72):
                m.cyl(.022, H - .15, (-s * w * o, .10, H / 2 + .08), mat="steel", color=(.75, .75, .75), seg=6)
                m.box((.34, .03, .05), (-s * w * o + .12, .13, 1.12), (0, 8, 0), "steel", (.7, .7, .7), smooth=False)
                for z in (.4, 1.4, 2.3):
                    m.box((.10, .05, .08), (-s * w * o, .09, z), mat="rust", color=RUST, smooth=False)
    # stencilled marks (plain bars and an invented number)
    m.text("4471 02", .30, .012, (X + .012, 1.5, 2.12), (0, 0, -90), color=(.78, .75, .68))
    m.text("CLASS 3", .22, .012, (-X - .012, -1.6, 2.15), (0, 0, 90), color=(.78, .75, .68))
    # what spilled out
    g = m.rng
    for i in range(7):
        s = g.uniform(.45, .7)
        m.box((s, s * .9, s * .8), (g.uniform(-.75, .75), L - .5 - (i // 3) * .75, z0 + .32 + (i % 3) * .42), (g.uniform(-12, 12), g.uniform(-14, 14), g.uniform(0, 90)), "cardboard", (.95, .88, .80), cuts=1, dent=.05, vary=.2)
    for i in range(3):
        bag(m, g.uniform(.25, .36), (g.uniform(-.6, .7), L + g.uniform(.15, .75), .24), g.choice([(.15, .16, .16), (.62, .62, .58), rgb("#3d5a66")]))
    junk(m, 10, (-.8, L + .1, .04), (.8, L + .9, .08), (.12, .4))
    bash(m, (-1.3, .4, 1.7), (.9, 1.5, 1.2), (.34, 0, 0))
    bash(m, (.4, -1.6, 2.7), (1.1, 1.3, .8), (0, 0, -.32))
    bash(m, (1.3, -2.4, 1.2), (.7, 1.0, 1.4), (-.22, 0, 0))
    pose(m, (.6, -1.6, 0), .05)
    m.export_opts = dict(ao_dist=1.5, rays=16)
    return m


def cab(m, loc, w, d, z0, belt, top, slope, col, roofc=None, skip=(), inner=("plastic", (.17, .17, .16)), rear=True, rot=(0, 0, 0)):
    """Truck or digger cab standing on z0, rear wall at local y=0, windscreen end at y=d. skip: 'L', 'R' lower door panels."""
    h = w / 2
    roofc = roofc or col
    with m.push(loc, rot):
        cols = [(0, 0), (.10, .10), (d * .5, d * .46), (d - .14, d - slope - .12), (d, d - slope)]
        P = []
        for yb, yr in cols:
            s = [(h, yb, z0), (h, yb, belt), (h * .95, yr, top - .10), (h * .82, yr, top), (0, yr, top + .03)]
            P.append([Vector((-x, y, z)) for x, y, z in s] + [Vector((x, y, z)) for x, y, z in s[-2::-1]])

        def cell(i, j):
            if j in (1, 6):
                return col if i in (0, 3) else None
            if j in (0, 7):
                return None if ("L" if j == 0 else "R") in skip and i in (1, 2) else col
            return roofc
        shell(m, P, cell, lambda i, j: inner, .05)
        f = P[-1]
        shell(m, [[Vector((x, d + o, z)) for z in (belt, lerp(z0, belt, .45), z0)][::-1] for x, o in ((-h, 0), (-h * .8, .05), (0, .07), (h * .8, .05), (h, 0))],
              lambda i, j: col, lambda i, j: inner, .04)
        if rear:
            r = P[0]
            m.poly([r[0], r[1], r[7], r[8]], [[3, 2, 1, 0]], col[0], col[1], two_sided=True)
            m.box((w * .9, .04, .16), (0, .02, top - .12), mat=col[0], color=col[1], smooth=False)
        return f


def garbage_truck():
    m = Model("garbage_truck")
    G, W = rgb("#4b6b45"), rgb("#b6b3a4")
    # chassis
    for s in (-1, 1):
        m.box((.12, 7.6, .22), (s * .45, -.2, .80), mat="rust", color=(.6, .5, .45), smooth=False)
    f = cab(m, (0, 2.35, 0), 2.35, 1.65, .72, 1.75, 2.75, .22, ("paint", W), ("paint", W), skip=("R",))
    f = [v + Vector((0, 2.35, 0)) for v in f]
    shard_pane(m, f[1], f[2], f[6], f[7], 8, .75, t=.5)
    m.box((2.2, .06, .30), (0, 4.10, 1.02), mat="plastic", color=(.08, .08, .08), bevel=.02)
    for i in range(4):
        m.box((1.3, .03, .03), (0, 4.14, 1.22 + i * .09), mat="steel", color=(.3, .3, .3), smooth=False)
    m.box((2.4, .22, .30), (0, 4.10, .66), (0, 4, 0), "steel", (.62, .60, .56), bevel=.05, cuts=1)
    for s in (-1, 1):
        m.box((.30, .06, .18), (s * .84, 4.13, 1.02), mat="plastic", color=(.75, .74, .68) if s < 0 else (.04, .04, .04), bevel=.02, gloss=.6 if s < 0 else 0)
        m.tube([(s * 1.16, 3.85, 2.55), (s * 1.42, 4.05, 2.5), (s * 1.42, 4.08, 2.1)], .02, "steel", GUN, 4, False)
        m.box((.20, .06, .42), (s * 1.42, 4.08, 1.98), (0, s * 14, 0), "plastic", (.12, .12, .12), bevel=.02)
        m.box((.55, .95, .06), (s * .95, 3.05, 1.06), (0, 0, 0), "rust", (.6, .5, .45), smooth=False)
        m.box((.62, .55, .14), (s * .52, 2.75, 1.28), mat="fabric", color=(.32, .28, .25), bevel=.04)
        m.box((.62, .13, .62), (s * .52, 2.50, 1.62), (10, 0, 0), "fabric", (.32, .28, .25), bevel=.04)
    m.torus(.24, .02, (-.52, 3.55, 1.72), (50, 0, 0), color=(.9, .9, .9), seg=12, tseg=4)
    m.box((2.1, .4, .25), (0, 3.78, 1.62), mat="plastic", color=(.2, .19, .18), bevel=.05)
    for s in (-1, 1):
        m.cyl(.07, .12, (s * .6, 3.2, 2.84), mat="plastic", color=rgb("#c96a18"), seg=8, gloss=.5)
    # vertical exhaust
    m.cyl(.08, 2.1, (1.0, 2.2, 1.95), mat="rust", color=(.9, .75, .65), seg=8)
    # compactor body: bulged octagonal tube with ribs, one side plate rusted through
    ys = [-2.45, -1.9, -1.3, -.7, -.1, .5, 1.1, 1.7, 2.12]

    def sec(y, o=0):
        z1 = 3.02 + o
        s = [(1.02, .98), (1.22 + o, 1.25), (1.25 + o, 2.0), (1.20 + o, 2.70), (.92, z1), (0, z1 + .06)]
        return [Vector((-x, y, z)) for x, z in s] + [Vector((x, y, z)) for x, z in s[-2::-1]]
    off = Vector((5, 1, 9))

    def skin(i, j):
        if (i, j) in ((3, 1), (3, 2), (4, 1)):
            return None
        return ("rust", (.9, .75, .65)) if j in (0, 9) or (i, j) in ((2, 1), (5, 1), (5, 2)) else ("paint", G if i not in (6,) else rgb("#5a7350"))
    shell(m, [sec(y) for y in ys], skin, lambda i, j: ("rust", (.35, .30, .27)), .05)
    m.poly(sec(2.12), [[0, 1, 9, 10], [1, 2, 8, 9], [2, 3, 7, 8], [3, 4, 6, 7], [4, 5, 6]], "paint", G, two_sided=True)
    for y in (-2.40, -1.3, -.1, 1.1, 2.08):
        s = sec(y, .045)
        for a, b in zip(s[:5] , s[1:5]):
            m.beam(a, b, .09, .07, "paint", [c * .8 for c in G], smooth=False)
            m.beam((-a.x, a.y, a.z), (-b.x, b.y, b.z), .07, .09, "paint", [c * .8 for c in G], smooth=False)
    m.box((2.0, 4.6, .10), (0, -.2, 1.0), mat="rust", color=(.4, .34, .3), smooth=False)
    for i in range(3):
        bag(m, .36, (-.85 + (i % 2) * .2, -.9 + i * .55, 1.45), (.16, .17, .17))
    # tail hopper: slanted side cheeks, blade, trash pouring out
    for s in (-1, 1):
        m.prism([(-2.45, .95), (-2.45, 2.95), (-3.05, 2.85), (-3.75, 1.75), (-3.80, .80), (-3.3, .62)], .08, (s * 1.18, 0, 0), (90, 0, 90),
                color=G if s < 0 else rgb("#77805a"), bevel=.015)
        piston(m, (s * 1.28, -2.5, 2.7), (s * 1.28, -3.4, 1.75))
        m.box((.05, .16, .4), (s * 1.0, -3.86, 1.1), mat="plastic", color=rgb("#7a1512"), gloss=.5, smooth=False)
        m.beam((s * 1.12, -3.75, .55), (s * .7, -4.05, .50), .07, mat="rust", color=RUST)
    m.box((2.3, .08, 1.3), (0, -3.1, 2.45), (-28, 0, 0), "paint", G, cuts=2, dent=.05)
    m.box((2.3, 1.3, .08), (0, -3.15, .78), (6, 0, 0), "rust", (.7, .6, .5), smooth=False)
    m.box((2.3, .10, .34), (0, -3.80, .85), mat="steel", color=(.6, .58, .5), bevel=.02)
    for i in range(8):
        m.box((.16, .012, .345), (-1.0 + i * .285, -3.856, .85), (0, 0, 0), "paint", rgb("#c9a227") if i % 2 else (.09, .09, .09), smooth=False)
    m.box((2.25, .08, .7), (0, -2.75, 1.5), (30, 0, 0), "steel", (.55, .54, .52), cuts=1, dent=.04)
    g = m.rng
    for i in range(9):
        bag(m, g.uniform(.24, .38), (g.uniform(-.9, .9), -3.55 + g.uniform(-.2, .5), 1.05 + g.uniform(0, .35)), g.choice([(.15, .16, .16), (.6, .6, .56), rgb("#3d5a66"), (.2, .2, .2)]))
    junk(m, 14, (-1, -3.7, 1.1), (1, -3.1, 1.5), (.14, .42))
    for i in range(3):
        bag(m, .30, (-.7 + i * .65, -4.15 + (i % 2) * .15, .22), g.choice([(.15, .16, .16), (.6, .6, .56)]))
    # wheels
    for x, y, st in ((-1, 3.18, "flat"), (1, 3.18, "ok"), (-1, -1.15, "ok"), (1, -1.15, "hub"), (-1, -2.25, "flat"), (1, -2.25, "flat")):
        wheel(m, (x * 1.0, y, .47), .50, .32, x, st, rimc=(.72, .66, .55), seg=14)
        m.box((.5, .9 if y < 0 else 1.1, .04), (x * 1.0, y, 1.04), mat="rubber", color=(.9, .9, .9), smooth=False)
    m.cyl(.05, 1.9, (0, 3.18, .47), axis="x", mat="rust", color=RUST, seg=6)
    for y in (-1.15, -2.25):
        m.cyl(.08, 1.9, (0, y, .47), axis="x", mat="rust", color=RUST, seg=6)
    bash(m, (-1.2, 4.2, 1.6), (1.2, 1.2, 1.6), (.22, -.34, -.10))
    bash(m, (.3, -.8, 3.1), (1.2, 1.4, .9), (0, 0, -.28))
    m.crush(.045, 1.3)
    pose(m, (.8, -3.0, 0), .05)
    m.export_opts = dict(ao_dist=1.5, rays=16)
    return m


def track_loop(m, x, w, y0, y1, r, z=0, n=30, pad=.07, only=None, mat="steel", color=(.42, .40, .38)):
    """Crawler track: separate shoes around a stadium loop. only(t) filters shoes by loop position 0..1."""
    s = y1 - y0
    per = 2 * s + TAU * r

    def at(d):
        d %= per
        if d < s:
            return Vector((x, y0 + d, z + pad / 2)), 0
        d -= s
        if d < math.pi * r:
            a = d / r
            return Vector((x, y1 + math.sin(a) * r, z + r + pad / 2 - math.cos(a) * r)), math.degrees(a)
        d -= math.pi * r
        if d < s:
            return Vector((x, y1 - d, z + 2 * r + pad / 2 - .05 * math.sin(math.pi * d / s))), 180
        a = (d - s) / r
        return Vector((x, y0 - math.sin(a) * r, z + r + pad / 2 + math.cos(a) * r)), 180 + math.degrees(a)
    for i in range(n):
        if only and not only(i / n):
            continue
        p, a = at(i / n * per)
        m.box((w, per / n * .86, pad), p, (a, 0, 0), mat, color, smooth=False, vary=.1)


def army_tank():
    m = Model("army_tank")
    O, O2 = rgb("#5f6548"), rgb("#6e6a50")
    # hull
    prof = [(-3.1, .55), (-3.2, 1.25), (-2.9, 1.42), (2.1, 1.42), (3.35, 1.02), (2.75, .48)]
    m.prism(prof, 2.0, (0, 0, 0), (90, 0, 90), color=O, bevel=.04)
    for s in (-1, 1):   # sponsons and mud guards
        m.prism([(-3.1, 1.08), (-3.15, 1.40), (2.1, 1.42), (3.2, 1.14), (3.35, .92), (3.2, 1.06), (2.0, 1.12)], .72, (s * 1.33, 0, 0), (90, 0, 90), color=O, cuts=0)
        for i, y in enumerate((-2.6, -1.75, -.9, -.05, .8, 1.65)):
            if (s, i) in ((-1, 2), (-1, 3), (1, 5)):
                continue
            m.box((.04, .82, .52), (s * 1.71, y, 1.02), (0, s * m.rng.uniform(-3, 9), m.rng.uniform(-2, 2)), "paint", O2 if i % 2 else O, cuts=1, dent=.03, vary=.12)
        for i in range(6):
            wheel(m, (s * 1.36, -2.15 + i * .82, .42), .35, .40, s, "ok" if (s, i) != (1, 3) else "hub", rim="paint", rimc=O2, seg=12)
        for y, z in ((-2.98, .66), (2.86, .64)):
            m.cyl(.28, .46, (s * 1.36, y, z), axis="x", mat="steel", color=(.5, .48, .45), seg=10)
    track_loop(m, 1.36, .54, -2.55, 2.45, .46, n=34)
    # left track thrown: only the ground run is left, the rest lies in front
    track_loop(m, -1.36, .54, -2.55, 2.45, .46, n=34, only=lambda t: t < .40 or .84 < t)
    for i in range(9):
        a = i * .16
        m.box((.54, .30, .07), (-1.40 - .10 * i * a * .35, 2.75 + i * .33, .05 + .03 * (i % 2)), (m.rng.uniform(-9, 9), 0, a * 16), "steel", (.42, .40, .38), smooth=False)
    # engine deck, burnt
    m.box((1.7, 1.5, .06), (0, -2.2, 1.44), mat="rust", color=(.45, .38, .34), smooth=False)
    for i in range(7):
        m.box((1.5, .05, .06), (0, -2.8 + i * .19, 1.48), (35, 0, 0), "rust", (.6, .5, .45), smooth=False)
    # glacis: driver's hatch, tools, tow shackles, lamps
    m.cyl(.30, .06, (-.45, 1.75, 1.45), mat="paint", color=O2, seg=12, bevel=.015)
    m.beam((.3, 2.3, 1.38), (1.3, 1.5, 1.49), .05, mat="wood", color=(.8, .65, .5))
    for s in (-1, 1):
        m.torus(.09, .03, (s * .7, 3.22, .80), (0, 90, 0), mat="steel", color=GUN, seg=8, tseg=4)
        m.box((.18, .16, .16), (s * 1.0, 2.75, 1.32), mat="paint", color=O2, bevel=.03)
        m.cyl(.06, .03, (s * 1.0, 2.84, 1.33), axis="y", mat="plastic", color=(.6, .6, .55) if s < 0 else (.04, .04, .04), seg=8)
    # turret, knocked askew
    with m.push((.05, -.25, 1.44), (2.5, -3, 21)):
        m.cyl(.98, .10, (0, 0, .03), mat="steel", color=(.40, .38, .36), seg=18)
        lo = [(-.55, -1.35), (.55, -1.35), (1.20, -.75), (1.28, .25), (.85, 1.0), (.45, 1.28), (-.45, 1.28), (-.85, 1.0), (-1.28, .25), (-1.20, -.75)]
        m.hull([(x, y, .10) for x, y in lo] + [(x * 1.03, y * 1.03, .30) for x, y in lo] + [(x * .70, y * .72 - .1, .78) for x, y in lo], mat="paint", color=O, bevel=.035)
        m.box((1.5, .5, .42), (0, -1.55, .42), mat="paint", color=O2, bevel=.03, cuts=1, dent=.04)   # bustle rack
        for i in range(3):
            m.box((.38, .42, .26), (-.5 + i * .5, -1.56, .74), (0, 0, m.rng.uniform(-15, 15)), "fabric", (.42, .42, .32), bevel=.05, dent=.03)
        m.box((.66, .40, .46), (0, 1.32, .42), mat="paint", color=O2, bevel=.07, seg=2)
        with m.push((0, 1.48, .42), (-9, 0, 0)):   # drooping barrel
            m.lathe([(.13, 0), (.13, .3), (.095, .4), (.09, 1.3), (.125, 1.34), (.125, 1.75), (.088, 1.79), (.078, 3.0), (.11, 3.03), (.11, 3.25), (.055, 3.25), (.05, 2.9)],
                    rot=(-90, 0, 0), mat="paint", color=O, seg=10, cap=False)
            m.cyl(.052, .02, (0, 3.1, 0), axis="y", mat="concrete", color=(.02, .02, .02), seg=8)
        m.cyl(.34, .16, (.42, -.35, .84), mat="paint", color=O2, seg=14, bevel=.03)
        m.cyl(.25, .02, (.42, -.35, .925), mat="concrete", color=(.02, .02, .02), seg=12)
        m.cyl(.29, .05, (.42, -.72, 1.08), (72, 0, 0), "paint", O2, 12, bevel=.012)       # open hatch
        m.cyl(.26, .05, (-.42, -.30, .82), mat="paint", color=O2, seg=12, bevel=.012)
        m.tube([(-.75, -.9, .7), (-.80, -1.0, 1.4), (-1.0, -1.25, 1.95)], .012, "steel", GUN, 4)
        for s in (-1, 1):
            for i in range(3):
                m.cyl(.05, .22, (s * (1.02 - i * .1), .72 + i * .1, .50), (-60, 0, -s * 35), "steel", (.4, .4, .38), 7)
    bash(m, (1.3, .4, 2.1), (.6, .7, .6), (-.16, 0, -.08))
    m.crush(.022, 1.6)
    soot(m, (.1, -2.0, 1.7), 1.7, .75, 1.6)
    soot(m, (1.2, .5, 1.9), .7, .8, 2.5)
    pose(m, (1.4, -2.0, 0), .06)
    m.export_opts = dict(ao_dist=1.4, rays=16)
    return m


def excavator():
    m = Model("excavator")
    Y, D = rgb("#c4891f"), rgb("#3c3a37")
    for s in (-1, 1):
        track_loop(m, s * 1.12, .55, -1.45, 1.45, .40, n=26)
        m.box((.30, 2.9, .34), (s * 1.12, 0, .46), mat="paint", color=D, bevel=.04)
        for i in range(5):
            m.cyl(.15, .40, (s * 1.12, -1.1 + i * .55, .24), axis="x", mat="steel", color=(.5, .46, .42), seg=8)
        for y in (-1.45, 1.45):
            m.cyl(.32, .42, (s * 1.12, y, .46), axis="x", mat="rust", color=(.8, .7, .6), seg=12)
    m.box((1.8, 1.4, .34), (0, 0, .62), mat="rust", color=(.55, .47, .42), bevel=.05)
    m.cyl(.62, .26, (0, 0, .90), mat="steel", color=(.45, .43, .41), seg=16)
    with m.push((0, 0, 0), (0, 0, 17)):
        # house
        m.box((2.4, 3.1, .22), (0, -.45, 1.12), mat="rust", color=(.7, .58, .48), bevel=.03)
        m.box((.95, 1.9, .95), (.70, -.55, 1.68), mat="paint", color=Y, bevel=.06, cuts=1, dent=.05)
        m.box((1.35, .06, .85), (-.45, -1.60, 1.66), mat="paint", color=Y, cuts=1, dent=.04)
        engine(m, (-.42, -1.15, 1.22), 1.35, 90)
        with m.push((-.45, -1.62, 2.10), (-62, 0, 0)):   # engine cover thrown up
            m.box((1.38, .05, .95), (0, 0, .46), mat="paint", color=rgb("#a5761f"), cuts=2, dent=.06)
        # counterweight: rounded slab
        m.prism([(-1.2, -1.70), (-1.02, -2.12), (-.6, -2.30), (.6, -2.30), (1.02, -2.12), (1.2, -1.70)], .85, (0, 0, 1.58), mat="paint", color=D, bevel=.05)
        for i in range(6):
            m.box((.12, .02, .5), (-.55 + i * .22, -2.305, 1.62), (0, 28, 0), "paint", rgb("#c9a227") if i % 2 else (.09, .09, .09), smooth=False)
        m.cyl(.07, .55, (.75, -1.05, 2.35), mat="rust", color=RUST, seg=8)
        for i in range(6):
            m.box((.03, .9, .035), (1.185, -.6, 1.45 + i * .10), (0, 30, 0), "steel", (.25, .25, .25), smooth=False)
        f = cab(m, (-.72, -.42, 0), 1.0, 1.45, 1.22, 1.85, 2.92, .18, ("paint", Y), ("paint", rgb("#b9b3a0")), skip=("L",), rear=True)
        f = [v + Vector((-.72, -.42, 0)) for v in f]
        shard_pane(m, f[1], f[2], f[6], f[7], 7, .6, t=.5)
        m.box((.50, .46, .14), (-.72, .12, 1.52), mat="fabric", color=(.25, .22, .2), bevel=.04)
        m.box((.50, .12, .66), (-.72, -.14, 1.86), (10, 0, 0), "fabric", (.25, .22, .2), bevel=.04)
        for s in (-1, 1):
            m.tube([(-.72 + s * .30, .50, 1.4), (-.72 + s * .30, .52, 1.75)], .02, "steel", GUN, 5, False)
        # boom, stick, bucket: collapsed onto the ground
        bx = .16
        m.prism([(.55, 1.15), (1.0, 1.05), (2.55, 2.55), (4.05, 2.32), (4.10, 2.60), (2.55, 3.10), (1.9, 2.90)], .34, (bx, 0, 0), (90, 0, 90), color=Y, bevel=.03)
        m.prism([(3.75, 2.85), (4.05, 2.95), (4.32, 2.5), (4.70, .78), (4.50, .72), (3.98, 2.2)], .27, (bx, 0, 0), (90, 0, 90), color=rgb("#b07c22"), bevel=.025)
        for x in (-.26, .26):
            piston(m, (bx + x, .75, 1.10), (bx + x, 2.35, 2.72), .07)
        piston(m, (bx, 2.3, 3.12), (bx, 3.80, 3.02), .065)
        piston(m, (bx, 4.42, 2.55), (bx, 4.80, 1.15), .05)
        m.tube([(bx + .19, 1.3, 2.0), (bx + .24, 2.4, 3.18), (bx + .22, 3.4, 3.12), (bx + .3, 4.0, 2.2), (bx + .2, 4.3, 1.8)], .025, "rubber", (.9, .9, .9), 5)
        bk = [(4.42, .95), (4.85, .98), (5.10, .66), (5.02, .22), (4.62, .05), (4.10, .10)]
        P = [[Vector((bx + s * .46, y, z)) for s in (1, .33, -.33, -1)] for y, z in bk]
        shell(m, P, lambda i, j: ("steel", (.55, .52, .48)), lambda i, j: ("rust", (.6, .5, .42)), .05)
        for s in (-1, 1):
            m.prism(bk, .05, (bx + s * .46, 0, 0), (90, 0, 90), mat="steel", color=(.55, .52, .48))
        for i in range(5):
            m.box((.09, .26, .06), (bx - .38 + i * .19, 4.00, .10), (8, 0, 0), "steel", (.7, .68, .64), taper=(.8, .8), smooth=False)
    bash(m, (-1.1, .6, 2.9), (.9, 1.0, .9), (.16, -.12, -.18))
    m.crush(.025, 1.5)
    pose(m, (0, 3.2, 0), .05)
    m.export_opts = dict(ao_dist=1.4, rays=16)
    return m


def helicopter_wreck():
    m = Model("helicopter_wreck")
    C, S = rgb("#a9a69a"), rgb("#8a2f25")
    #      y     half w  z low  z high
    st = [(2.75, .10, .95, 1.10), (2.55, .42, .72, 1.42), (2.1, .72, .56, 1.86), (1.5, .84, .48, 2.18), (1.35, .85, .48, 2.22), (.55, .87, .48, 2.28),
          (.40, .87, .48, 2.28), (-.55, .85, .50, 2.28), (-.70, .84, .52, 2.26), (-1.3, .66, .72, 2.18), (-1.9, .42, 1.10, 2.05), (-2.5, .26, 1.42, 1.95)][::-1]
    N = 16

    def ring(y, w, a, b):
        out = []
        for j in range(N + 1):
            t = -math.pi / 2 - TAU * j / N
            c, s = math.cos(t), math.sin(t)
            p = .72
            out.append(Vector((w * math.copysign(abs(c) ** p, c), y, (a + b) / 2 + (b - a) / 2 * math.copysign(abs(s) ** p, s))))
        return out
    P = [ring(*s) for s in st]
    ni = len(st) - 1

    def cell(i, j):
        k = j if j < N / 2 else N - 1 - j          # 0 belly .. 7 crown
        y = (st[i][0] + st[i + 1][0]) / 2
        if y > 1.5 and 3 <= k <= 6 and y < 2.6:    # nose glazing
            return None
        if .55 < y < 1.35 and k in (3, 4, 5) or .55 < y < 1.35 and k == 2 and j > 8:
            return None
        if -.55 < y < .40 and (k in (4, 5) or (j < 8 and k in (2, 3))):
            return None
        return ("paint", S) if k in (2, 3) and y < 2 else ("paint", (.30, .30, .30)) if k == 0 else ("paint", C)
    shell(m, P, cell, lambda i, j: ("plastic", (.20, .20, .19)) if i > 2 else None, .045)
    # window teeth and the nose post
    m.tube([(0, 2.62, 1.35), (0, 2.1, 1.88), (0, 1.5, 2.2)], .03, "paint", C, 5, False)
    for s in (-1, 1):
        shard_pane(m, (s * .62, 2.05, 1.0), (s * .60, 1.6, 2.0), (s * .05, 1.7, 2.1), (s * .05, 2.45, 1.3), 5, .5)
    # cabin
    m.box((1.4, 2.9, .06), (0, .7, .72), mat="steel", color=(.4, .4, .4), smooth=False)
    m.box((1.1, .35, .5), (0, 1.95, 1.0), (12, 0, 0), "plastic", (.14, .14, .14), bevel=.06)
    for x, y in ((-.38, 1.05), (.38, 1.05), (-.38, -.2), (.38, -.2)):
        m.box((.46, .44, .12), (x, y, 1.0), mat="fabric", color=(.30, .29, .24), bevel=.03)
        m.box((.46, .10, .62), (x, y - .25, 1.32), (10, 0, 0), "fabric", (.30, .29, .24), bevel=.03)
    # engine deck, exhaust, mast, rotor
    m.box((.92, 1.7, .36), (0, -.35, 2.38), mat="paint", color=C, bevel=.10, seg=2, taper=(.8, .85))
    m.box((.60, .02, .22), (0, .50, 2.36), mat="plastic", color=(.04, .04, .04), smooth=False)
    m.cyl(.13, .7, (.30, -1.25, 2.36), (18, 0, 0), "rust", (.8, .68, .6), 10, axis="y")
    m.cyl(.07, .55, (0, -.10, 2.75), (5, 7, 0), "steel", (.6, .6, .6), 8)
    m.cyl(.20, .12, (.03, -.12, 3.02), (5, 7, 0), "steel", (.45, .44, .42), 10, bevel=.02)
    bl = ("plastic", (.17, .17, .18))
    for a, ln, sag in ((28, 4.0, .55), (118, 2.1, .1), (208, 3.8, 1.3), (298, 1.0, -.15)):
        d = Vector((math.cos(R(a)), math.sin(R(a)), 0))
        t = Vector((-d.y, d.x, 0)) * .13
        cs = []
        for i in range(6):
            u = i / 5
            q = Vector((.03, -.12, 3.05)) + d * (.15 + ln * u) - Vector((0, 0, sag * u * u + (.25 * max(0, u - .55) if ln > 3.9 else 0)))
            cs.append([q - t + Vector((0, 0, .02)), q + Vector((0, 0, .035)), q + t, q - Vector((0, 0, .02)), q - t + Vector((0, 0, .02))])
        cs = [[p[0], p[1], p[2], p[3], p[4]][::-1] for p in cs]
        V = [v for c in cs for v in c[:4]]
        F = [[i * 4 + j, i * 4 + (j + 1) % 4, i * 4 + 4 + (j + 1) % 4, i * 4 + 4 + j] for i in range(5) for j in range(4)]
        m.poly(V, F + [[3, 2, 1, 0], [20, 21, 22, 23]], *bl, two_sided=False)
        m.box((.30, .14, .08), Vector((.03, -.12, 3.03)) + d * .24, (0, 0, a), "steel", (.5, .5, .48), smooth=False)
    # tail boom: snapped, tail half lying at an angle
    m.lathe([(.25, 0), (.21, .9), (.20, 1.0)], (0, -2.45, 1.68), (90, 0, 0), "paint", C, 12, cap=False)
    for i in range(6):
        a = R(i * 60)
        m.poly([(math.cos(a) * .2, -3.44, 1.68 + math.sin(a) * .2), (math.cos(a + .8) * .2, -3.44, 1.68 + math.sin(a + .8) * .2), (math.cos(a + .4) * .24, -3.44 - m.rng.uniform(.1, .35), 1.68 + math.sin(a + .4) * .24)],
               [[0, 1, 2]], "paint", C, two_sided=True)
    with m.push((.38, -3.45, .60), (13, 0, 24)):
        m.lathe([(.20, 0), (.185, .5), (.17, 1.2), (.12, 2.3)], (0, 0, 0), (90, 0, 0), "paint", C, 12, dent=.02)
        m.lathe([(.205, .55), (.20, .95)], (0, 0, 0), (90, 0, 0), "paint", S, 12, cap=False)
        m.prism([(-2.0, .05), (-2.35, .05), (-2.85, 1.05), (-2.55, 1.08)], .07, (0, 0, 0), (90, 0, 90), color=S, bevel=.015)
        m.prism([(-2.05, -.05), (-2.35, -.05), (-2.55, -.45), (-2.35, -.45)], .06, (0, 0, 0), (90, 0, 90), color=S)
        m.box((1.1, .30, .04), (0, -1.55, .02), (0, 8, 0), "paint", C, bevel=.01)
        for a in (20, 110):
            m.box((.03, .12, 1.1 if a > 90 else .7), (.14, -2.45, .30), (a, 0, 0), *bl, smooth=False)
        m.cyl(.06, .18, (.08, -2.45, .30), axis="x", mat="steel", color=GUN, seg=8)
    # skids: one splayed, one snapped off
    m.tube([(.95, -1.0, .06), (.98, 1.4, .05), (.98, 1.85, .22)], .045, "steel", (.55, .55, .53), 6)
    m.tube([(-1.40, -.7, .06), (-1.30, 1.2, .05), (-1.22, 1.75, .30)], .045, "steel", (.55, .55, .53), 6)
    for y in (-.5, 1.0):
        m.tube([(.95, y, .08), (.70, y, .45), (0, y, .56), (-.7, y, .45), (-1.33, y, .08)], .035, "steel", (.5, .5, .48), 5)
    # a door thrown on the ground
    m.box((.95, 1.0, .05), (1.75, .7, .16), (4, 14, 25), "paint", C, bevel=.02, cuts=1, dent=.05)
    m.box((.55, .45, .056), (1.75, .85, .165), (4, 14, 25), "plastic", (.05, .06, .06), smooth=False)
    # no pose(): keep skids flat, roll only the fuselage and what hangs on it
    q = Euler((R(-3), R(9), 0)).to_matrix()

    def roll(v):
        if v.z < .4 and abs(v.x) > .9 or v.y < -3.45 or v.x > 1.2 and v.z < .5:
            return v
        return q @ v
    m.warp(roll)
    bash(m, (.3, 2.7, .9), (.9, .9, .9), (-.14, -.34, .10))
    m.crush(.03, 1.8)
    soot(m, (.1, -.9, 2.3), 1.2, .7, 2)
    pose(m)
    m.export_opts = dict(ao_dist=1.2, rays=16)
    return m


# ---- tier 4 --------------------------------------------------------------
def casing(m, w, d, h, t=.05, mat="paint", color=(.8, .8, .8), inner=None, dent=.02, cuts=2, z=0, skip=""):
    """Open-fronted cabinet standing on z: L, R, T, B(ottom), K (back)."""
    for k, s, p in (("L", (t, d, h), (-w / 2 + t / 2, 0, h / 2)), ("R", (t, d, h), (w / 2 - t / 2, 0, h / 2)), ("T", (w, d, t), (0, 0, h - t / 2)),
                    ("B", (w, d, t), (0, 0, t / 2)), ("K", (w, t, h), (0, -d / 2 + t / 2, h / 2))):
        if k in skip:
            continue
        m.box(s, (p[0], p[1], p[2] + z), mat=mat, color=color, cuts=cuts, dent=dent)
    if inner:
        q = t + .004
        X, Y, Z0, Z1 = w / 2 - q, -d / 2 + q, z + q, z + h - q
        m.poly([(-X, d / 2, Z0), (X, d / 2, Z0), (X, Y, Z0), (-X, Y, Z0), (-X, d / 2, Z1), (X, d / 2, Z1), (X, Y, Z1), (-X, Y, Z1)],
               [[0, 1, 2, 3], [7, 6, 5, 4], [3, 2, 6, 7], [0, 3, 7, 4], [2, 1, 5, 6]], inner[0], inner[1])


def paper(m, n, lo, hi, s=.21, tilt=12, col=(.86, .84, .76)):
    g = m.rng
    for _ in range(n):
        c = g.uniform(.01, .05)
        a, b = s * .37, s * .5
        k = g.uniform(.85, 1.05)
        m.poly([(-a, -b, 0), (a, -b, c * .3), (a, 0, c), (-a, 0, c * .4), (a, b, 0), (-a, b, c)], [[0, 1, 2, 3], [3, 2, 4, 5]], "cardboard" if g.random() < .15 else "plaster",
               [x * k for x in col], [g.uniform(p, q) for p, q in zip(lo, hi)], (g.uniform(-tilt, tilt), g.uniform(-tilt, tilt), g.uniform(0, 360)), two_sided=True)


def fridge():
    m = Model("fridge")
    C = rgb("#c9c6b4")
    w, d, h = .78, .70, 1.80
    casing(m, w, d, h, .055, color=C, inner=("plastic", (.62, .62, .56)), dent=.03)
    m.box((w - .1, d - .1, .06), (0, 0, 1.28), mat="plastic", color=(.6, .6, .55), smooth=False)
    for z, t in ((.55, 7), (.90, -3)):
        for i in range(7):
            m.box((.012, d - .16, .012), (-.30 + i * .10, 0, z + (i - 3) * .1 * math.sin(R(t))), mat="steel", color=(.7, .7, .7), smooth=False)
        for y in (.24, -.24):
            m.box((.66, .014, .014), (0, y, z), (0, -t, 0), "steel", (.7, .7, .7), smooth=False)
    m.box((.60, .42, .22), (0, .02, .20), mat="plastic", color=(.42, .52, .50), gloss=.3, bevel=.02)
    # what is left of the food
    m.ball((.13, .11, .09), (-.12, .05, .98), mat="organic", color=(.8, .9, .6), sub=1, dent=.03, dent_scale=8)
    m.ball((.10, .13, .07), (.15, .08, .62), mat="organic", color=(.9, .7, .5), sub=1, dent=.03, dent_scale=8)
    m.cyl(.045, .20, (.14, .12, 1.0), mat="plastic", color=rgb("#5d7a4d"), seg=8, gloss=.5)
    m.cyl(.05, .11, (-.20, .14, .60), mat="rust", color=(.9, .8, .7), seg=8)
    m.tube([(-.2, .2, .92), (-.22, .33, .88), (-.21, .36, .5), (-.22, .37, .2)], .02, "organic", (.7, .8, .5), 5)
    # main door hangs open from the right hinge, freezer flap ajar
    with m.push((w / 2, d / 2 + .02, .05), (3, -3, -112)):
        m.box((w, .08, 1.22), (-w / 2, .05, .61), mat="paint", color=C, bevel=.02, cuts=2, dent=.03)
        m.box((w - .10, .03, 1.12), (-w / 2, -.005, .61), mat="plastic", color=(.55, .55, .50), smooth=False)
        for z in (.15, .55, .90):
            m.box((w - .14, .11, .10), (-w / 2, -.05, z), mat="plastic", color=(.48, .53, .52), smooth=False)
        m.box((.035, .05, .50), (-w + .07, .115, .85), mat="steel", color=CHROME, bevel=.012)
        for z in (.68, .22):
            m.cyl(.035, .16, (-w * .35, -.05, z), mat="plastic", color=rgb("#7a4a2a"), seg=6)
    with m.push((w / 2, d / 2 + .02, 1.30), (0, 5, -20)):
        m.box((w, .08, .46), (-w / 2, .05, .24), mat="paint", color=C, bevel=.02, cuts=2, dent=.025)
        m.box((.035, .05, .24), (-w + .07, .115, .2), mat="steel", color=CHROME, bevel=.012)
    for i in range(6):
        m.box((w - .14, .015, .018), (0, -d / 2 - .02, .3 + i * .2), mat="steel", color=(.18, .18, .18), smooth=False)
    m.box((.55, .22, .2), (0, -d / 2 - .05, .14), mat="rust", color=(.6, .5, .45), bevel=.04)
    soot(m, (-.4, .3, .1), .5, .4)
    pose(m, (-4, 3.5, 0), .03)
    return m


def washing_machine():
    m = Model("washing_machine")
    C = rgb("#c4c3ba")
    w, d, h = .74, .72, 1.02
    casing(m, w, d, h, .03, color=C, dent=.035)
    # front with a real round hole
    n, R0 = 16, .235
    V, F = [], []
    for i in range(n):
        a = TAU * i / n
        c, s = math.cos(a), math.sin(a)
        k = .37 / max(abs(c), abs(s))
        V += [(c * R0, d / 2, .47 + s * R0), (c * k, d / 2, .47 + max(-.43, min(.37, s * k)))]
    F = [[2 * i, 2 * ((i + 1) % n), 2 * ((i + 1) % n) + 1, 2 * i + 1] for i in range(n)]
    m.poly(V, F, "paint", C)
    m.lathe([(R0, .02), (.262, .035), (.285, .0)], (0, d / 2, .47), (-90, 0, 0), "steel", CHROME, 16, cap=False)
    m.lathe([(.0, -.38), (.225, -.38), (.235, .0)][::-1], (0, d / 2, .47), (-90, 0, 0), "steel", (.45, .45, .45), 16, cap=False)
    m.torus(.225, .022, (0, d / 2, .47), (90, 0, 0), color=(1, 1, 1), seg=16, tseg=5)
    # control panel, half ripped off
    with m.push((-.36, d / 2 + .01, .93), (6, -7, 0)):
        m.box((.72, .035, .15), (.36, 0, 0), mat="plastic", color=(.60, .62, .62), bevel=.01)
        m.cyl(.045, .05, (.55, .03, 0), axis="y", mat="plastic", color=(.18, .18, .19), seg=10)
        for i in range(4):
            m.box((.035, .02, .025), (.30 + i * .05, .02, -.02), mat="plastic", color=(.2, .25, .3), smooth=False)
        m.box((.20, .16, .11), (.12, .08, 0), mat="plastic", color=(.72, .74, .74), smooth=False)
    for i, c in enumerate((rgb("#aa3333"), rgb("#3366cc"), rgb("#aaaa33"))):
        m.tube([(.1 + i * .05, d / 2 - .02, .90), (.16 + i * .05, d / 2 + .05, .80), (.12 + i * .06, d / 2 + .06, .70 - i * .03)], .006, "rubber", [x * 3 for x in c], 3)
    # porthole door swung open, cracked bowl
    with m.push((-.30, d / 2 + .03, .47), (0, 0, 108), 1):
        m.torus(.235, .035, (-.26, 0, 0), (90, 0, 0), mat="plastic", color=(.70, .70, .68), seg=16, tseg=6)
        m.lathe([(.215, 0), (.17, .07), (.0, .10)], (-.26, 0, 0), (90, 0, 0), "plastic", (.12, .15, .16), 12, cap=False, gloss=.8)
        m.lathe([(.0, .0), (.215, 0)], (-.26, 0, 0), (-90, 0, 0), "plastic", (.12, .15, .16), 12, cap=False, gloss=.8)
    # laundry spilling out
    for k, (c, p, r) in enumerate(((rgb("#6f3f45"), (.02, .42, .40), (58, 0, 10)), (rgb("#5b6d80"), (.10, .62, .08), (4, 5, 30)), (rgb("#a79c82"), (-.12, .72, .05), (-3, 4, -20)))):
        m.sheet(.42, .50, p, r, "fabric", c, n=4, wave=.12, thick=.02, wave_scale=5)
    m.cyl(.03, .6, (.2, -.40, .5), (0, 12, 0), "rubber", (.6, .6, .6), 6)
    m.crush(.012, 4)
    pose(m, (-3, -4, 0), .02)
    return m


def gas_stove():
    m = Model("gas_stove")
    C, E = rgb("#c2beb0"), rgb("#6f8f86")
    w, d, h = .84, .72, .98
    casing(m, w, d, h, .04, color=E, inner=("rust", (.22, .20, .19)), dent=.025)
    m.box((w + .02, d + .03, .035), (0, .01, h), mat="paint", color=C, bevel=.01, cuts=1, dent=.015)
    m.box((w, .05, .24), (0, -d / 2 + .02, h + .14), (-6, 0, 3), "paint", C, bevel=.015, cuts=1, dent=.02)
    m.cyl(.055, .02, (.05, -d / 2 + .055, h + .16), axis="y", mat="plastic", color=(.75, .74, .68), seg=12)
    for i, (x, y) in enumerate(((-.21, .17), (.21, .17), (-.21, -.16), (.21, -.16))):
        m.cyl(.11, .012, (x, y, h + .022), mat="steel", color=(.25, .24, .23), seg=10)
        m.cyl(.055, .03, (x, y, h + .035), mat="rust", color=(.45, .4, .36), seg=8)
        if i != 1:
            for a in (0, 90):
                m.box((.30, .018, .02), (x, y, h + .065), (0, 0, a + (i == 2) * 18), "steel", (.13, .13, .13), smooth=False)
            for a in range(4):
                m.box((.018, .018, .05), (x + .14 * math.cos(R(a * 90 + (i == 2) * 18)), y + .14 * math.sin(R(a * 90 + (i == 2) * 18)), h + .045), mat="steel", color=(.13, .13, .13), smooth=False)
    # burnt pan with something in it
    m.lathe([(.12, 0), (.14, .10), (.128, .10), (.12, .05)], (-.22, -.15, h + .075), (0, 6, 0), "steel", (.22, .21, .2), 11, cap=False)
    m.cyl(.115, .02, (-.22, -.15, h + .125), (0, 6, 0), "organic", (.5, .45, .35), 10)
    m.box((.20, .03, .018), (-.02, -.12, h + .17), (0, 4, 14), "plastic", (.1, .1, .1))
    # knobs
    m.box((w, .05, .13), (0, d / 2 + .02, h - .10), (8, 0, 0), "paint", C, smooth=False)
    for i in range(5):
        if i != 3:
            m.cyl(.028, .035, (-.30 + i * .15, d / 2 + .06, h - .10), axis="y", mat="plastic", color=(.10, .10, .10), seg=7)
        else:
            m.cyl(.006, .04, (-.30 + i * .15, d / 2 + .06, h - .10), axis="y", seg=5)
    # oven door fallen open, crooked, broken window
    with m.push((0, d / 2 + .01, .27), (-83, 3, 0)):
        m.box((w - .04, .045, .52), (0, 0, .26), mat="paint", color=E, bevel=.012, cuts=1, dent=.02)
        m.box((.46, .05, .24), (0, .002, .28), mat="plastic", color=(.05, .05, .05), smooth=False)
        m.box((w - .14, .035, .035), (0, .06, .47), mat="steel", color=CHROME, bevel=.01)
    m.box((w - .02, .04, .20), (0, d / 2 + .015, .12), mat="paint", color=C, bevel=.012, cuts=1, dent=.015)
    for z, a in ((.45, 0), (.64, 6)):
        for i in range(6):
            m.box((.012, d - .10, .012), (-.32 + i * .128, .02 + (z > .5) * .12, z), (a, 0, 0), "steel", (.55, .5, .45), smooth=False)
        for y in (-.2, .32):
            m.box((w - .1, .012, .012), (0, y + (z > .5) * .12, z), mat="steel", color=(.55, .5, .45), smooth=False)
    m.tube([(.3, -d / 2, .3), (.42, -d / 2 - .1, .2), (.5, -d / 2 - .02, .04)], .02, "steel", rgb("#b59a4a"), 5, False)
    soot(m, (-.1, .35, .75), .45, .8, 4)
    pose(m, (2, -3, 0), .02)
    return m


def stuffing(m, pts, r=.09):
    for p in pts:
        m.ball((r * m.rng.uniform(.8, 1.5), r * m.rng.uniform(.7, 1.2), r * .8), p, (0, 0, m.rng.uniform(0, 360)), "fabric", (.90, .85, .66), 1, dent=.05, dent_scale=9)


def spring(m, loc, r=.05, h=.2, n=3, rot=(0, 0, 0)):
    with m.push(loc, rot):
        m.tube([(r * math.cos(i * TAU / 6), r * math.sin(i * TAU / 6), h * i / (n * 6)) for i in range(n * 6 + 1)], .006, "steel", (.6, .55, .5), 3, False)


def sofa():
    m = Model("sofa")
    C, D = rgb("#6b5a3e"), rgb("#4e4230")
    k = dict(mat="fabric", dent_scale=2.6)
    m.box((2.10, .88, .30), (0, 0, .25), color=D, bevel=.03, cuts=2, dent=.03, **k)
    m.box((1.75, .24, .62), (0, -.36, .62), (-9, 0, 0), color=C, bevel=.08, cuts=2, dent=.06, **k)
    for s in (-1, 1):
        m.box((.24, .90, .36), (s * .96, .02, .46), color=C, bevel=.04, cuts=1, dent=.03, **k)
        m.cyl(.15, .92, (s * .98, .02, .66), axis="y", mat="fabric", color=C, seg=10, bevel=.03, rings=1, dent=.03)
        m.cyl(.10, .02, (s * .98, .485, .66), axis="y", mat="fabric", color=D, seg=10)
    # cushions: one slumped, one torn open, one thrown on the floor
    m.box((.60, .64, .17), (-.55, .10, .49), (3, -4, 3), color=C, bevel=.06, seg=2, cuts=0, dent=.02, **k)
    m.box((.58, .64, .15), (.03, .12, .46), (6, 5, -5), color=[c * 1.1 for c in C], bevel=.06, seg=2, cuts=0, dent=.03, **k)
    m.box((.60, .62, .17), (.72, .80, .22), (-52, 8, 16), color=C, bevel=.06, seg=2, cuts=0, dent=.02, **k)
    m.box((.55, .60, .03), (.60, .08, .40), mat="wood", color=(.35, .3, .25), smooth=False)
    m.box((.55, .16, .42), (-.55, -.20, .74), (-16, 6, 4), color=C, bevel=.06, dent=.03, **k)
    m.box((.55, .16, .42), (.05, -.20, .72), (-20, -9, -5), color=C, bevel=.06, dent=.03, **k)
    # burst: foam, springs, torn flaps
    m.box((.40, .02, .30), (.62, -.225, .68), (-9, 8, 0), "concrete", (.05, .05, .05), smooth=False)
    stuffing(m, [(.50, -.18, .62), (.68, -.17, .74), (.76, -.18, .58), (.62, -.10, .46), (.13, .30, .56), (.03, .36, .52), (.55, .95, .07)], .075)
    for x, y in ((.52, .05), (.70, .12)):
        spring(m, (x, y, .40), .045, .17, 3, (m.rng.uniform(-25, 25), m.rng.uniform(-25, 25), 0))
    m.sheet(.30, .26, (.62, -.12, .92), (60, 10, 5), "fabric", C, n=2, wave=.06, thick=.015)
    for x, y in ((-.95, .38), (-.95, -.38), (.95, -.38)):
        m.box((.07, .07, .11), (x, y, .055), mat="wood", color=(.4, .28, .2), taper=(1.3, 1.3), smooth=False)
    m.sheet(.8, .7, (-.70, .18, .62), (12, -8, 12), "fabric", rgb("#7b3f36"), n=3, wave=.09, thick=.02, wave_scale=4)
    soot(m, (.95, .4, .4), .6, .5)
    pose(m, (2, 3.0, 0), .03)
    return m


def armchair():
    m = Model("armchair")
    C, D = rgb("#7a3b2c"), rgb("#552a21")
    k = dict(mat="fabric", dent_scale=3)
    m.box((.92, .82, .26), (0, 0, .28), color=D, bevel=.03, cuts=1, dent=.02, **k)
    m.box((.66, .20, .92), (0, -.36, .80), (-12, 0, 0), color=C, bevel=.08, seg=2, cuts=0, dent=.02, **k)
    for s in (-1, 1):
        m.box((.18, .82, .32), (s * .42, .02, .50), color=C, bevel=.04, cuts=1, dent=.02, **k)
        m.cyl(.115, .84, (s * .44, .02, .68), axis="y", mat="fabric", color=C, seg=10, bevel=.02, rings=1, dent=.02)
        m.lathe([(.0, .02), (.05, .012), (.10, 0)][::-1], (s * .44, .445, .68), (-90, 0, 0), "fabric", D, 10, cap=False)
        m.prism([(-.44, .62), (-.12, .66), (-.16, .98), (-.34, 1.28), (-.56, 1.24)], .13, (s * .36, 0, 0), (90, 0, 90 + s * 9), "fabric", C, bevel=.035)
    m.box((.60, .64, .18), (.02, .10, .50), (5, 7, 4), color=[c * 1.12 for c in C], bevel=.06, seg=2, dent=.03, **k)
    for i in range(3):   # buttons
        for j in range(2):
            m.ball(.02, (-.18 + i * .18, -.225 - j * .055, .82 + j * .22), mat="fabric", color=D, sub=0)
    m.prism([(-.10, 0), (.04, .16), (.12, .02), (.05, -.16)], .02, (.13, -.262, .86), (78, 0, 0), "concrete", (.05, .05, .05))
    stuffing(m, [(.10, -.21, .82), (.20, -.24, .92), (.12, -.20, .74), (.20, .42, .54), (.10, .45, .48), (.44, .30, .80)], .06)
    spring(m, (.14, -.20, .84), .04, .20, 4, (-70, 0, 20))
    spring(m, (.18, .36, .52), .04, .18, 3, (-35, 10, 0))
    for x, y in ((-.38, .34), (-.38, -.34), (.38, -.34)):
        m.cyl(.03, .16, (x, y, .08), mat="wood", color=(.4, .28, .2), seg=6, r2=.045)
    m.sheet(.34, .3, (-.44, .20, .82), (0, -22, 0), "fabric", D, n=3, wave=.05, thick=.012)
    soot(m, (-.4, -.3, 1.2), .5, .45)
    pose(m, (-3, 8, 0), .02)
    return m


def dumpster():
    m = Model("dumpster")
    G, G2 = rgb("#3f6350"), rgb("#34503f")
    pr = [(-.62, .22), (.48, .22), (.72, 1.02), (-.62, 1.32)]
    for s in (-1, 1):
        m.prism(pr, .04, (s * .98, 0, 0), (90, 0, 90), color=G, cuts=1, dent=.03)
        for y in (-.30, .35):
            m.beam((s * 1.02, y, .26), (s * 1.02, y + .06, 1.05), .06, .05, "paint", G2, smooth=False)
        m.box((.10, .95, .13), (s * 1.06, -.02, .74), mat="paint", color=G2, bevel=.015)
        m.box((.09, .90, .06), (s * 1.066, -.02, .74), mat="concrete", color=(.04, .04, .04), smooth=False)
        for y in (-.48, .38):
            m.cyl(.09, .06, (s * .82, y, .09), axis="x", mat="rubber", color=(.9, .9, .9), seg=10)
            m.box((.10, .10, .08), (s * .82, y, .19), mat="rust", color=RUST, smooth=False)
    m.box((1.96, .04, 1.10), (0, -.62, .77), mat="paint", color=G, cuts=2, dent=.05)
    m.box((1.96, .04, .84), (0, .60, .62), (-16.7, 0, 0), "paint", G, cuts=3, dent=.09, dent_scale=1.6)
    m.box((1.96, 1.1, .04), (0, -.07, .24), mat="rust", color=(.5, .42, .38), smooth=False)
    for x in (-.65, 0, .65):
        m.box((.07, .05, .82), (x, .635, .62), (-16.7, 0, 0), "paint", G2, smooth=False)
    m.box((2.06, .08, .08), (0, .74, 1.03), mat="paint", color=G2, bevel=.012, cuts=1)
    m.box((2.06, .08, .08), (0, -.64, 1.33), mat="paint", color=G2, bevel=.012)
    m.box((.50, .012, .30), (-.33, .655, .60), (-16.7, 0, 4), "plastic", (.70, .66, .5), smooth=False)
    # lids: one flung back, one propped on the heap
    with m.push((-.50, -.70, 1.36), (212, 0, 3)):
        m.box((.94, 1.34, .035), (0, .67, 0), mat="plastic", color=(.17, .18, .18), cuts=2, dent=.05)
    with m.push((.49, -.66, 1.40), (13, 7, -3)):
        m.box((.94, 1.36, .035), (0, .68, 0), mat="plastic", color=(.17, .18, .18), cuts=2, dent=.06)
        for x in (-.25, .25):
            m.box((.05, 1.2, .03), (x, .68, .025), mat="plastic", color=(.15, .16, .16), smooth=False)
    g = m.rng
    for x, y, z, r, c in ((-.70, .10, 1.10, .30, (.14, .15, .15)), (-.25, .28, 1.14, .30, (.62, .62, .58)), (-.36, -.22, 1.28, .30, (.15, .16, .16)), (.35, .30, 1.04, .28, rgb("#3d5a66")),
                          (-1.30, .55, .22, .28, (.14, .15, .15))):
        bag(m, r, (x, y, z), c)
    m.box((.46, .36, .30), (-.02, .02, 1.36), (18, -14, 30), "cardboard", (.95, .88, .8), cuts=1, dent=.05)
    m.box((.60, .02, .40), (-.62, .42, 1.22), (-38, 10, 20), "cardboard", (.9, .82, .74), smooth=False)
    m.beam((.1, -.2, 1.0), (.42, .92, 1.52), .07, .03, "wood", (.85, .78, .68))
    m.torus(.16, .05, (-.55, -.15, 1.55), (30, 20, 0), mat="rubber", color=(1, 1, 1), seg=10, tseg=5)
    junk(m, 5, (-.8, .0, 1.15), (.4, .5, 1.3), (.1, .24))
    pose(m, (0, -2.5, 0), .02)
    return m


def rings(m, loops, mat, color, thick=None, **k):
    """Loft through closed loops (each a list of points, counter-clockwise from above, bottom to top)."""
    n = len(loops[0])
    V = [v for lp in loops for v in lp]
    F = [[a * n + i, a * n + (i + 1) % n, (a + 1) * n + (i + 1) % n, (a + 1) * n + i] for a in range(len(loops) - 1) for i in range(n)]
    m.poly(V, F, mat, color, smooth=True, **k)


def bathtub():
    m = Model("bathtub")
    C = rgb("#cfcabb")

    def loop(w, l, z, tail=0, n=18):
        return [(w * math.cos(TAU * i / n), l * math.sin(TAU * i / n) * (1 + tail * (math.sin(TAU * i / n) < 0)), z + .10 * max(0, -math.sin(TAU * i / n)) ** 2 * (z > .5)) for i in range(n)]
    rings(m, [loop(.24, .55, .16), loop(.33, .68, .24), loop(.37, .76, .45), loop(.38, .80, .64), loop(.44, .87, .66), loop(.44, .87, .70), loop(.385, .81, .70), loop(.35, .76, .62), loop(.31, .68, .36), loop(.2, .5, .24)],
          "paint", C)
    m.poly([Vector(p) for p in loop(.24, .55, .16)], [list(range(18))[::-1]], "rust", (.6, .5, .45))
    # black water, scum and a bag in it
    m.poly([Vector(p) for p in loop(.325, .71, .43)], [list(range(18))], "organic", (.38, .36, .26), gloss=.45)
    for i in range(5):
        a = m.rng.uniform(0, 6)
        m.ball((.09, .07, .035), (.17 * math.cos(a), .4 * math.sin(a), .435), mat="organic", color=(.7, .75, .5), sub=1, dent=.03, dent_scale=8)
    bag(m, .20, (.08, -.38, .50), (.15, .16, .16))
    m.beam((-.30, .25, .45), (.42, .5, .95), .10, .02, "wood", (.8, .7, .6))
    # stains down the enamel
    for s, y in ((1, .2), (1, -.3), (-1, 0), (-1, .5)):
        m.poly([(s * .388, y - .05, .60), (s * .388, y + .06, .60), (s * .352, y + .02, .26)], [[0, 1, 2] if s > 0 else [2, 1, 0]], "rust", (.95, .8, .7))
    # claw feet: three left
    for x, y in ((-.24, .46), (.24, .46), (-.24, -.46)):
        s = -1 if x < 0 else 1
        m.tube([(x, y, .26), (x + s * .07, y * 1.05, .16), (x + s * .05, y * 1.05, .07), (x + s * .09, y * 1.08, .03)], [.05, .045, .03, .045], "rust", (.95, .85, .7), 6)
    # taps on a bent riser
    for x in (-.07, .07):
        m.tube([(x, .92, .02), (x, .93, .55), (x, .86, .80)], .014, "steel", rgb("#b59a5a"), 6)
        m.cyl(.03, .03, (x, .87, .86), mat="steel", color=rgb("#c0a868"), seg=8)
    m.tube([(-.07, .86, .80), (.07, .86, .80)], .018, "steel", rgb("#b59a5a"), 6)
    m.tube([(0, .86, .80), (0, .76, .84), (0, .72, .77)], .018, "steel", rgb("#b59a5a"), 6)
    m.tube([(.07, .86, .82), (.25, .92, .9), (.42, .80, .72), (.56, .70, .2), (.62, .5, .02)], .010, "steel", (.7, .7, .7), 5)
    bash(m, (.44, -.5, .7), (.3, .4, .3), (-.09, 0, -.07))
    m.crush(.012, 3)
    pose(m, (-6, 7, 0), .015)
    return m


def vending_machine():
    m = Model("vending_machine")
    C, B = rgb("#9b2f28"), rgb("#24454f")
    w, d, h = .98, .82, 1.88
    casing(m, w, d, h, .05, color=C, inner=("plastic", (.17, .17, .18)), dent=.035)
    m.box((.27, .10, h - .06), (.35, d / 2, h / 2), mat="paint", color=C, cuts=2, dent=.02)
    m.box((.70, .06, .10), (-.13, d / 2, h - .06), mat="paint", color=C, smooth=False)
    m.box((.04, .08, h - .1), (-.47, d / 2, h / 2), mat="steel", color=(.6, .6, .6), smooth=False)
    m.box((.70, .07, .34), (-.13, d / 2 + .005, .20), mat="paint", color=B, cuts=1, dent=.03)
    m.box((.54, .05, .15), (-.13, d / 2 + .035, .22), mat="plastic", color=(.03, .03, .03), smooth=False)
    m.box((.54, .02, .12), (-.13, d / 2 + .08, .27), (-48, 0, 0), "steel", (.45, .45, .45), smooth=False)
    # display window: teeth of glass, shelves of leftovers
    x0, x1, z0, z1 = -.45, .20, .40, h - .12
    y = d / 2 + .01
    shard_pane(m, (x0, y, z0), (x0, y, z1), (x1, y, z1), (x1, y, z0), 7, .75, (.24, .29, .30), .45)
    g = m.rng
    pal = [rgb("#b8862b"), rgb("#4e7f4a"), rgb("#3c6a93"), rgb("#a8392c"), rgb("#b9b3a0")]
    for r in range(5):
        z = .46 + r * .27
        t = 0 if r != 2 else 9
        m.box((.66, .50, .018), (-.13, .06, z), (0, t, 0), "steel", (.55, .55, .55), smooth=False)
        m.box((.66, .012, .045), (-.13, .315, z + .012), (0, t, 0), "plastic", (.65, .62, .5), smooth=False)
        for i in range(5):
            if g.random() < (.72 if r != 2 else .3):
                c = g.choice(pal)
                if r < 2:
                    m.cyl(.035, .13, (-.38 + i * .125, .24, z + .075), (g.uniform(-8, 8), g.uniform(-10, 10), 0), "plastic", c, 7, gloss=.4)
                else:
                    m.box((.085, .035, .14), (-.38 + i * .125, .24, z + .08), (g.uniform(-14, 6), g.uniform(-14, 14), g.uniform(-14, 14)), "plastic", c, smooth=False, gloss=.3)
    # keypad, coin slot, sign panel
    m.box((.17, .03, .13), (.36, d / 2 + .055, 1.28), mat="plastic", color=(.10, .10, .11), bevel=.008)
    m.box((.13, .012, .04), (.36, d / 2 + .072, 1.31), mat="plastic", color=(.3, .8, .4), emit=.10)
    for i in range(6):
        m.box((.026, .014, .02), (.318 + (i % 3) * .042, d / 2 + .072, 1.262 - (i // 3) * .032), mat="plastic", color=(.6, .6, .58), smooth=False)
    m.box((.10, .03, .16), (.36, d / 2 + .055, 1.06), mat="steel", color=(.65, .65, .65), bevel=.008)
    m.box((.012, .02, .05), (.36, d / 2 + .065, 1.09), mat="plastic", color=(.02, .02, .02), smooth=False)
    m.box((.10, .04, .09), (.36, d / 2 + .055, .82), mat="steel", color=(.3, .3, .3), bevel=.01)
    m.box((.92, .05, .20), (-.0, d / 2 + .02, h + .08), (6, 4, 0), "plastic", (.70, .67, .55), bevel=.015)
    for i, c in enumerate((B, C, rgb("#b8862b"))):
        m.cyl(.055, .02, (-.25 + i * .25, d / 2 + .05, h + .08), (6, 0, 0), axis="y", mat="plastic", color=c, seg=10)
    # crowbar dent, drink cans on the floor
    bash(m, (.5, .3, .95), (.35, .4, .5), (-.07, -.03, 0))
    pose(m, (-3, -3.5, 0), .02)
    for i in range(5):
        m.cyl(.034, .12, (g.uniform(-.5, .4), .55 + g.uniform(0, .35), .035), (90, 0, g.uniform(0, 180)), "plastic", g.choice(pal), 7, gloss=.4)
    return m


def motorcycle():
    m = Model("motorcycle")
    C = rgb("#2f4f73")
    F = ("steel", (.32, .32, .33))
    for y, r, st in ((-.72, .31, 0), (.78, .32, 16)):
        with m.push((0, y, r), (0, 0, st)):
            m.torus(r - .055, .055, (0, 0, 0), (0, 90, 0), color=(1, 1, 1), seg=14, tseg=5)
            m.torus(r - .11, .018, (0, 0, 0), (0, 90, 0), mat="rust", color=(.9, .85, .8), seg=12, tseg=3)
            m.cyl(.05, .14, (0, 0, 0), axis="x", mat="steel", color=(.55, .55, .55), seg=8)
            for i in range(5 if y < 0 else 4):
                m.box((.010, .010, r * 1.55), (0, 0, 0), (i * (36 if y < 0 else 37), 0, 0), "steel", (.7, .68, .62), smooth=False)
    m.cyl(.11, .02, (.08, -.72, .31), axis="x", mat="rust", color=RUST, seg=8)
    # forks, bars, lamp
    for s in (-1, 1):
        m.tube([(s * .10, .80, .32), (s * .10, .52, .98)], .024, "steel", CHROME, 6, False)
        m.tube([(s * .06, -.72, .31), (s * .10, -.30, .36), (s * .10, -.1, .42)], .024, *F, 5, False)
        m.tube([(s * .10, -.10, .42), (s * .12, -.02, .30), (s * .11, .35, .30), (s * .05, .55, .84)], .02, *F, 5, False)
        m.tube([(s * .10, -.62, .72), (s * .06, -.10, .72), (s * .03, .50, .92)], .02, *F, 5, False)
        m.tube([(s * .13, -.66, .34), (s * .14, -.52, .72)], .03, "steel", (.6, .58, .55), 6, False)
    m.tube([(-.40, .34, 1.10), (-.30, .46, 1.12), (-.08, .50, 1.04), (.08, .50, 1.04), (.28, .44, 1.10), (.36, .26, 1.04)], .016, "steel", CHROME, 5, False)
    for x, y, z in ((-.42, .30, 1.095), (.37, .24, 1.03)):
        m.cyl(.024, .13, (x, y, z), (90, 0, -20 if x < 0 else 20), "rubber", (.9, .9, .9), 5)
    m.lathe([(.04, -.10), (.10, 0), (.11, .03), (.09, .035), (.0, .0)], (0, .60, .92), (-90, 0, 0), "steel", CHROME, 9, cap=False)
    # tank, seat (split), engine with fins, exhaust, mudguards
    with m.push((0, .20, .82), (-8, 0, 0)):
        m.lathe([(0, -.33), (.09, -.31), (.145, -.18), (.17, .04), (.15, .20), (.08, .30), (0, .33)], (0, 0, 0), (-90, 0, 0), "paint", C, 9, cap=False, dent=.05, dent_scale=4)
        m.cyl(.045, .02, (0, .08, .15), mat="steel", color=CHROME, seg=8)
    m.box((.25, .62, .10), (0, -.36, .78), (4, 0, 0), "rubber", (.95, .9, .85), bevel=.035, cuts=0, dent=.02)
    m.box((.10, .20, .04), (.02, -.30, .825), (4, 0, 24), "fabric", (.9, .84, .62), bevel=.012, dent=.02)
    m.box((.30, .40, .26), (0, .10, .38), mat="steel", color=(.45, .44, .42), bevel=.05)
    for i in range(5):
        m.box((.22, .22, .014), (0, .20 + i * .012, .53 + i * .035), (-14, 0, 0), "steel", (.55, .54, .52), smooth=False)
    m.cyl(.11, .34, (0, -.02, .36), axis="x", mat="steel", color=(.55, .54, .52), seg=10, bevel=.02)
    m.tube([(.08, .34, .62), (.14, .44, .45), (.17, .30, .22), (.18, -.2, .22), (.20, -.45, .27)], .026, "rust", (.95, .85, .78), 5)
    m.cyl(.05, .50, (.21, -.72, .33), (8, 0, 0), "steel", (.70, .66, .6), 7, axis="y", r2=.042)
    for cy, r, a0, a1 in ((-.72, .36, 15, 150), (.78, .37, 60, 130)):
        P = [[Vector((x, cy + r * math.cos(R(a0 + (a1 - a0) * t / 5)), .31 + r * math.sin(R(a0 + (a1 - a0) * t / 5)))) for x in (.075, -.075)] for t in range(0, 6)]
        shell(m, P, lambda i, j: ("paint", C), lambda i, j: ("rust", (.5, .45, .4)), .01)
    m.box((.10, .05, .08), (0, -1.06, .58), mat="plastic", color=rgb("#7a1512"), gloss=.6)
    m.crush(.012, 4)
    pose(m, (0, 68, 0), .05)
    return m


def water_heater():
    m = Model("water_heater")
    C = rgb("#b9b4a2")
    m.lathe([(.0, .12), (.27, .12), (.29, .15), (.29, .5), (.292, .9), (.29, 1.3), (.29, 1.62), (.26, 1.68), (0, 1.70)], mat="paint", color=C, seg=20, cap=False, dent=.035, dent_scale=2.6)
    # jacket torn open: yellow foam and the rusty tank behind
    P = [[Vector((.298 * math.sin(R(a)), .298 * math.cos(R(a)), z + .05 * math.sin(a))) for z in (.62, .80, 1.05, 1.28)] for a in (-40, -20, 0, 20, 38)]
    P = [c for c in P[::-1]]
    shell(m, P[::-1], lambda i, j: ("fabric", rgb("#b59a4a")), None, .0)
    m.poly([(.305 * math.sin(R(a)), .305 * math.cos(R(a)), z) for a, z in ((-24, .74), (-12, .68), (6, .72), (22, .80), (25, 1.02), (10, 1.16), (-10, 1.12), (-22, .98))], [list(range(8))[::-1]], "rust", (.9, .72, .6))
    for a, b, z in ((-44, 1, 1.0), (42, -1, .9)):
        with m.push((.30 * math.sin(R(a)), .30 * math.cos(R(a)), z), (0, 0, -a)):
            m.sheet(.20, .55, (b * -.09, .06, 0), (90, 0, b * 38), "paint", C, n=3, wave=.04, thick=.012)
    stuffing(m, [(.05, .33, .60), (-.12, .31, .66), (.12, .36, .52)], .06)
    # thermostat, burner door, drain cock, relief pipe, fittings
    m.box((.17, .07, .22), (-.10, .28, .40), (0, 0, 14), "plastic", (.18, .18, .19), bevel=.012)
    m.cyl(.045, .04, (-.11, .325, .42), (0, 0, 14), "plastic", rgb("#a33a28"), 10, axis="y")
    m.box((.22, .04, .13), (.02, .285, .215), (14, 0, -4), "rust", (.8, .68, .6), bevel=.01)
    m.tube([(.12, .26, .32), (.15, .36, .32), (.15, .38, .27)], .016, "steel", rgb("#b59a5a"), 6)
    for x, c in ((-.13, rgb("#8d5434")), (.13, rgb("#8d5434"))):
        m.tube([(x, 0, 1.68), (x, 0, 1.86), (x * 2.2, .05, 1.98), (x * (3.4 if x > 0 else 2.6), .12, 1.94 if x > 0 else 2.14)], .02, "steel", [k * 1.5 for k in c], 5)
        m.cyl(.034, .05, (x, 0, 1.73), mat="steel", color=rgb("#b59a5a"), seg=6)
    m.cyl(.10, .22, (0, -.02, 1.78), (6, 4, 0), "steel", (.6, .6, .6), 12, cap=False)
    m.cyl(.13, .02, (0, -.02, 1.90), (6, 4, 0), "rust", RUST, 12)
    m.tube([(.29, 0, 1.45), (.36, 0, 1.44), (.38, 0, 1.3), (.37, .02, .4)], .014, "steel", rgb("#a56a44"), 6)
    for a in (30, 150, 270):
        m.box((.06, .05, .16), (.22 * math.cos(R(a)), .22 * math.sin(R(a)), .08), (0, 0, a), "rust", RUST, smooth=False)
    m.box((.20, .008, .16), (.0, -.293, 1.2), mat="cardboard", color=(1.0, .95, .85), smooth=False)
    for z in (.55, 1.45):
        m.torus(.288, .012, (0, 0, z), mat="steel", color=(.55, .52, .48), seg=20, tseg=3)
    bash(m, (-.3, .1, 1.45), (.3, .4, .4), (.10, 0, -.02))
    pose(m, (4, -7, 0), .02)
    return m


def engine_block():
    m = Model("engine_block")
    S = ("paint", rgb("#b3702a"))
    # shop stand
    for s in (-1, 1):
        m.box((.08, 1.25, .08), (s * .36, 0, .10), mat=S[0], color=S[1], bevel=.01)
        for y in (-.56, .56):
            m.cyl(.055, .05, (s * .36, y, .045), axis="x", mat="steel", color=(.4, .4, .4), seg=6)
        m.beam((s * .34, -.42, .12), (s * .10, -.52, .92), .07, mat=S[0], color=S[1])
    m.box((.80, .08, .08), (0, -.42, .12), mat=S[0], color=S[1], bevel=.01)
    m.box((.80, .08, .08), (0, .52, .12), mat=S[0], color=S[1], bevel=.01)
    m.box((.30, .10, .30), (0, -.52, .80), mat=S[0], color=S[1], bevel=.02)
    with m.push((0, .02, .50), (5, 9, 0)):
        m.prism([(-.17, 0), (.17, 0), (.20, .16), (.24, .22), (.24, .30), (-.24, .30), (-.24, .22), (-.20, .16)], .78, (0, 0, .02), (90, 0, 0), "rust", (.80, .68, .6), bevel=.018)
        m.prism([(-.15, 0), (.15, 0), (.12, -.16), (-.12, -.16)], .64, (0, -.02, .02), (90, 0, 0), "steel", (.42, .41, .40), bevel=.02)
        for s in (-1, 1):
            with m.push((s * .20, 0, .38), (0, s * 42, 0)):
                m.box((.21, .74, .20), (0, 0, 0), mat="steel", color=(.55, .52, .48), bevel=.02)
                if s < 0:
                    m.box((.17, .70, .09), (0, 0, .13), mat="paint", color=rgb("#8a2f25"), bevel=.03)
                    for y in (-.2, 0, .2):
                        m.cyl(.012, .03, (0, y, .185), seg=5, color=CHROME)
                else:
                    for i in range(6):   # exposed valve springs
                        m.cyl(.022, .06, (-.03 + .06 * (i % 2), -.27 + (i // 2) * .25 + (i % 2) * .04, .13), mat="steel", color=(.75, .7, .6), seg=5)
                    m.box((.05, .62, .02), (0, 0, .165), mat="rust", color=RUST, smooth=False)
            for i in range(4):   # headers
                y = -.27 + i * .18
                m.tube([(s * .33, y, .36), (s * .43, y - .02, .30), (s * .42, y - .08 - i * .03, .12)], .024, "rust", (.95, .82, .72), 5, False)
            m.tube([(s * .42, .24, .11), (s * .42, -.52, .08)], .038, "rust", (.95, .82, .72), 7, False)
        # intake, carburettor, open throat
        m.box((.20, .52, .10), (0, 0, .43), mat="steel", color=(.62, .62, .60), bevel=.02)
        m.box((.15, .19, .12), (0, .02, .54), mat="steel", color=(.55, .50, .38), bevel=.02)
        for y in (-.03, .07):
            m.cyl(.032, .012, (0, y, .605), mat="concrete", color=(.02, .02, .02), seg=8)
        # front: pulleys, belt, fan
        for x, z, r in ((0, .02, .10), (0, .28, .075), (.21, .40, .055), (-.22, .24, .06)):
            m.cyl(r, .05, (x, .45, z + .02), axis="y", mat="steel", color=(.62, .60, .57), seg=9)
        m.tube([(-.11, .455, .02), (-.29, .455, .22), (-.24, .455, .31), (0, .455, .39), (.21, .455, .48), (.27, .455, .40), (.11, .455, .0), (0, .455, -.09)], .011, "rubber", (.9, .9, .9), 3, False, True)
        for a in range(5):
            if a != 2:
                m.box((.085, .012, .22), (.15 * math.sin(R(a * 72)), .52, .30 + .15 * math.cos(R(a * 72))), (0, a * 72, 28), "steel", (.55, .55, .55), smooth=False)
        m.cyl(.04, .06, (0, .51, .30), axis="y", color=GUN, seg=8)
        m.cyl(.15, .05, (0, -.42, .12), axis="y", mat="steel", color=(.45, .43, .4), seg=14)
    for i in range(3):
        m.tube([(.05 * i, .1, .98), (.2 + .1 * i, .25, 1.02 - .1 * i), (.42 + .05 * i, .2 - .2 * i, .7), (.40, .1 - .2 * i, .4)], .009, "rubber", (.9, .9, .9), 3, False)
    m.cyl(.30, .006, (.05, .05, .004), mat="concrete", color=(.05, .045, .04), seg=14)
    m.torus(.12, .035, (.30, .75, .035), mat="steel", color=(.5, .46, .42), seg=10, tseg=4)
    return m


def satellite_dish():
    m = Model("satellite_dish")
    W = rgb("#b4b3aa")
    n, r = 16, 1.05
    f = lambda q: .34 * q * q
    P = [[Vector((q * r * math.cos(TAU * i / n), q * r * math.sin(TAU * i / n), f(q) * r)) for q in (.06, .38, .70, .97, 1.02)] for i in range(n + 1)]
    lost = {(3, 2), (3, 3), (3, 1), (4, 2), (4, 3), (10, 3)}
    with m.push((0, 0, .98), (-52, 6, 12)):
        shell(m, P, lambda i, j: None if (i, j) in lost else ("rust", (.9, .75, .65)) if (i, j) in ((9, 2), (9, 1), (2, 2), (5, 1)) else ("paint", W),
              lambda i, j: ("paint", (.52, .52, .50)), .018)
        for i in range(0, 16, 2):
            a = TAU * i / n
            c, s = math.cos(a), math.sin(a)
            m.beam((c * .12, s * .12, -.05), (c * r * .7, s * r * .7, f(.7) * r - .05), .03, .05, "rust", (.7, .6, .5), smooth=False)
        m.cyl(.15, .14, (0, 0, -.08), mat="steel", color=(.5, .5, .48), seg=10, bevel=.02)
        # feed on three struts, one snapped
        for a, k in ((90, 1), (210, 1), (330, .55)):
            p = Vector((math.cos(R(a)) * r * .95, math.sin(R(a)) * r * .95, .32))
            m.tube([p, p.lerp(Vector((0, 0, .98)), k)], .016, "steel", (.7, .7, .7), 5, False)
        m.cyl(.075, .20, (0, .02, 1.0), (8, 0, 0), "plastic", (.72, .70, .62), 10, bevel=.02)
        m.cyl(.095, .03, (0, 0, .88), (8, 0, 0), "steel", (.6, .6, .6), 10)
        m.tube([(0, .06, 1.08), (.12, .3, .95), (.05, .7, .55), (0, .98, .36)], .010, "rubber", (.9, .9, .9), 4)
    # yoke and buckled mast on its ripped-out base
    m.box((.26, .30, .30), (0, -.22, .86), (-20, 0, 12), "rust", (.75, .63, .55), bevel=.03)
    m.tube([(0, -.24, .80), (.02, -.30, .5), (.0, -.22, .08)], .065, "rust", (.85, .72, .62), 9)
    m.box((.62, .62, .06), (0, -.22, .06), (3, -4, 20), "steel", (.45, .44, .42), bevel=.01)
    m.rock((.36, .34, .13), (.02, -.24, .06), color=(.62, .60, .56))
    for a in range(4):
        m.cyl(.016, .10, (.24 * math.cos(R(a * 90 + 65)), -.22 + .24 * math.sin(R(a * 90 + 65)), .12), mat="rust", color=RUST, seg=5)
    bash(m, (-.7, .35, 1.5), (.7, .7, .7), (.12, -.20, -.10))
    m.crush(.015, 2.5)
    pose(m, (0, 0, 0))
    return m


def arcade_cabinet():
    m = Model("arcade_cabinet")
    C, A = rgb("#26262c"), rgb("#7d3a86")
    pr = [(-.42, 0), (.30, 0), (.30, .78), (.46, .90), (.44, .98), (.10, 1.12), (-.02, 1.55), (.22, 1.62), (.22, 1.86), (-.42, 1.86)]
    for s in (-1, 1):
        m.prism(pr, .035, (s * .345, 0, 0), (90, 0, 90), "paint", (.17, .17, .21))
        # side art: faded sunburst stripes
        for i, c in enumerate((A, rgb("#b8742a"), rgb("#2f7f86"))):
            y = -.36 + i * .11
            q = [(y, .15), (y + .09, .15), (y + .36, .74), (y + .27, .74)]
            q = [(a, b) for a, b in q]
            v = [(s * .365, a, b) for a, b in q] + [(s * .365, a - .5 * (b - .74) * .5, b) for a, b in ((y + .36, 1.02), (y + .27, 1.02))]
            m.poly(v, [[0, 1, 2, 3], [3, 2, 4, 5]] if s > 0 else [[3, 2, 1, 0], [5, 4, 2, 3]], "paint", c)
    k = dict(mat="paint", smooth=False)
    m.box((.66, .03, .76), (0, .28, .39), color=C, cuts=1, dent=.015, **k)
    m.box((.66, .03, 1.84), (0, -.40, .93), mat="wood", color=(.5, .44, .38), smooth=False)
    m.box((.66, .62, .03), (0, -.10, 1.845), color=C, **k)
    m.box((.66, .24, .03), (0, .10, 1.60), color=C, **k)
    with m.push((0, .28, .955), (-20, 0, 0)):
        m.box((.66, .38, .04), color=(.16, .16, .18), mat="plastic", bevel=.008)
        m.box((.60, .30, .006), (0, 0, .024), mat="paint", color=rgb("#4b3a6a"), smooth=False)
        for x, t in ((-.20, 12), (.12, -22)):
            m.cyl(.035, .012, (x, 0, .03), mat="plastic", color=(.1, .1, .1), seg=8)
            m.tube([(x, 0, .03), (x + .10 * math.sin(R(t)), 0, .03 + .11 * math.cos(R(t)))], .009, "steel", CHROME, 5, False)
            if x < 0:
                m.ball(.026, (x + .10 * math.sin(R(t)), 0, .15), mat="plastic", color=rgb("#b3302a"), sub=1, gloss=.4)
        for i in range(6):
            m.cyl(.017, .02, (-.08 + (i % 3) * .05 + (i > 2) * .30, -.03 + (i % 3) * .02, .035), mat="plastic", color=[rgb("#c9a227"), rgb("#b3302a"), rgb("#3c7ab0")][i % 3], seg=7)
    # tube: dark, smashed, with the neck visible behind
    with m.push((0, .03, 1.33), (16, 0, 0)):
        for s in (-1, 1):
            m.box((.07, .06, .46), (s * .295, 0, 0), color=(.06, .06, .06), **k)
            m.box((.66, .06, .05), (0, 0, s * .215), color=(.06, .06, .06), **k)
        m.lathe([(.05, -.34), (.06, -.24), (.27, -.06), (.30, -.02)], (0, -.02, 0), (-90, 0, 0), "plastic", (.11, .12, .12), 10, cap=False)
        m.lathe([(.27, -.05), (.05, -.28), (0, -.28)], (0, -.02, 0), (-90, 0, 0), "plaster", (.30, .32, .31), 10, cap=False)
        shard_pane(m, (-.27, .0, -.20), (-.27, .0, .20), (.27, .0, .20), (.27, .0, -.20), 7, .9, (.17, .22, .21), .55)
    # marquee with an invented pixel creature
    m.box((.64, .03, .21), (0, .215, 1.74), (0, 2, 0), "plastic", (.62, .30, .55), bevel=.006)
    px = ["0100010", "0011100", "0110110", "1111111", "1011101", "0010100"]
    for r, row in enumerate(px):
        run = [i for i, v in enumerate(row) if v == "1"]
        while run:
            a = run.pop(0)
            b = a
            while run and run[0] == b + 1:
                b = run.pop(0)
            m.box(((b - a + 1) * .026, .012, .026), ((3 - (a + b) / 2) * .026, .234, 1.805 - r * .026), mat="plastic", color=(.95, .85, .45), smooth=False)
    for x in (-.21, .21):
        m.box((.09, .012, .03), (x, .234, 1.74), (0, x * 60, 0), "plastic", (.45, .85, .85), smooth=False)
    # coin door ripped open
    m.box((.30, .02, .34), (0, .30, .40), mat="concrete", color=(.03, .03, .03), smooth=False)
    with m.push((-.15, .31, .40), (0, 0, 62)):
        m.box((.30, .02, .34), (.15, 0, 0), mat="steel", color=(.45, .44, .43), bevel=.006)
        for x in (.09, .21):
            m.box((.035, .02, .055), (x, .015, .05), mat="plastic", color=(.7, .25, .12), smooth=False)
    m.tube([(.05, .28, .42), (.1, .42, .3), (.02, .5, .05), (-.12, .55, .02)], .008, "rubber", (.9, .9, .9), 4)
    m.tube([(-.04, .28, .45), (-.0, .40, .3), (.08, .46, .12)], .008, "plastic", rgb("#aa3333"), 4)
    bash(m, (-.35, .2, 1.8), (.3, .4, .4), (.06, -.06, -.05))
    pose(m, (4, -6, 0), .02)
    return m


def phone_booth():
    m = Model("phone_booth")
    F, B = ("steel", (.60, .60, .58)), rgb("#2c4f6e")
    w, h = .92, 2.15
    k = w / 2
    m.box((w + .06, w + .06, .08), (0, 0, .04), mat="concrete", color=(.55, .54, .5), smooth=False)
    for x in (-1, 1):
        for y in (-1, 1):
            m.box((.06, .06, h), (x * k, y * k, h / 2), mat=F[0], color=F[1], bevel=.008, cuts=0)
    # header with lettering
    m.box((w + .10, w + .10, .26), (0, 0, h + .02), mat="paint", color=B, bevel=.02, cuts=1, dent=.02)
    m.box((w + .02, w + .02, .06), (0, 0, h + .18), mat="paint", color=[c * .8 for c in B], bevel=.02)
    m.box((.74, .02, .17), (0, k + .055, h + .02), mat="plastic", color=(.78, .76, .68), smooth=False)
    # a simple handset pictogram instead of words
    m.tube([(-.22, k + .07, h - .02), (-.18, k + .07, h + .05), (.18, k + .07, h + .05), (.22, k + .07, h - .02)], .022, "paint", B, 5, False)
    for x in (-.21, .21):
        m.box((.10, .02, .055), (x, k + .07, h - .02), mat="paint", color=B, smooth=False)
    # sides: rails, kick panels, broken panes
    for a, whole in ((90, False), (-90, True), (180, False)):
        with m.push((0, 0, 0), (0, 0, a)):
            m.box((w - .06, .03, .30), (0, k, .24), mat="paint", color=B, cuts=1, dent=.02)
            for z in (.40, 1.10, 1.98):
                m.box((w - .05, .04, .045), (0, k, z), mat=F[0], color=F[1], smooth=False)
            for z0, z1, full in ((.42, 1.08, whole), (1.12, 1.96, False)):
                q = [(-k + .03, k, z0), (-k + .03, k, z1), (k - .03, k, z1), (k - .03, k, z0)]
                if full:
                    m.poly(q, [[0, 1, 2, 3]], "plastic", (.22, .27, .28), gloss=.6, two_sided=True)
                else:
                    shard_pane(m, *q, 6, .7, (.24, .30, .31), .4)
    # folding door torn off its track
    with m.push((-k + .05, k + .04, .06), (3, 0, -42)):
        for x in (.02, .42):
            m.box((.035, .03, 1.95), (x, 0, 1.0), mat=F[0], color=F[1], smooth=False)
        for z in (.05, .75, 1.95):
            m.box((.42, .03, .04), (.22, 0, z), mat=F[0], color=F[1], smooth=False)
        m.box((.38, .02, .66), (.22, 0, .40), mat="paint", color=B, cuts=1, dent=.03)
    # the phone
    m.box((.80, .03, .95), (0, -k + .05, 1.35), mat="steel", color=(.38, .38, .38), smooth=False)
    m.box((.30, .16, .52), (0, -k + .14, 1.38), mat="paint", color=(.16, .16, .17), bevel=.02)
    m.box((.22, .02, .13), (0, -k + .225, 1.55), mat="steel", color=(.65, .65, .65), smooth=False)
    for i in range(9):
        m.box((.030, .015, .024), (-.05 + (i % 3) * .05, -k + .225, 1.44 - (i // 3) * .04), mat="steel", color=CHROME, smooth=False)
    m.box((.10, .05, .06), (.05, -k + .22, 1.20), mat="steel", color=(.5, .5, .5), smooth=False)
    m.box((.05, .05, .20), (-.12, -k + .235, 1.52), mat="steel", color=(.5, .5, .5), smooth=False)
    m.tube([(-.10, -k + .22, 1.18), (-.13, -k + .32, .98), (-.06, -k + .36, .72), (-.02, -k + .37, .66)], .010, "steel", (.7, .7, .7), 5)
    with m.push((-.02, -k + .37, .56), (12, 20, 0)):
        m.tube([(0, 0, -.10), (0, -.025, 0), (0, 0, .10)], .018, "plastic", (.10, .10, .10), 6)
        for z in (-.10, .10):
            m.cyl(.032, .04, (0, .02, z), axis="y", mat="plastic", color=(.10, .10, .10), seg=8)
    m.box((.50, .24, .03), (0, -k + .20, .98), (0, 9, 0), "steel", (.5, .5, .5), smooth=False)
    m.box((.26, .20, .05), (.10, .10, .11), (0, 0, 24), "cardboard", rgb("#c9a94a"), smooth=False)
    paper(m, 4, (-.3, -.2, .10), (.3, .3, .12))
    # leaning, racked out of square
    m.warp(lambda v: Vector((v.x + .10 * v.z * v.z / 4.4, v.y - .03 * v.z, v.z)))
    bash(m, (.6, .4, 2.2), (.6, .6, .5), (-.10, -.05, -.06))
    pose(m, (1, 3, 0), .02)
    return m


def filing_cabinet():
    m = Model("filing_cabinet")
    C = rgb("#7d8074")
    w, d, h = .52, .68, 1.42
    casing(m, w, d, h, .025, color=C, inner=("rust", (.15, .14, .13)), dent=.03)
    g = m.rng
    for i, (o, rx) in enumerate(((.0, 0), (.44, -7), (.10, 3), (.24, -3))):
        z = .06 + i * .335
        with m.push((0, d / 2 - .02 + o, z), (rx, 0, g.uniform(-2, 2))):
            m.box((w - .05, .03, .31), (0, .01, .16), mat="paint", color=C if i != 2 else rgb("#6a6250"), bevel=.006, cuts=1, dent=.018)
            m.box((.14, .035, .025), (0, .04, .20), mat="steel", color=CHROME, bevel=.006)
            m.box((.11, .012, .05), (0, .03, .26), mat="cardboard", color=(1, .95, .85), smooth=False)
            if o > .15:
                for s in (-1, 1):
                    m.box((.012, o + .1, .20), (s * (w / 2 - .035), -o / 2 - .04, .12), mat="steel", color=(.5, .5, .48), smooth=False)
                m.box((w - .07, o + .1, .012), (0, -o / 2 - .04, .02), mat="steel", color=(.4, .4, .38), smooth=False)
                for q in range(int(o * 20)):
                    m.box((w - .11, .010, .23), (g.uniform(-.01, .01), -.04 - q * .05, .15 + g.uniform(-.02, .05)), (g.uniform(-16, 10), g.uniform(-5, 5), 0), "cardboard",
                          g.choice([(1, .92, .75), (.9, .8, .62), rgb("#9fae9a")]), smooth=False)
    paper(m, 16, (-.55, .45, .01), (.55, 1.05, .05), tilt=8)
    paper(m, 5, (-.2, .55, .60), (.2, .75, .68), tilt=35)
    for i in range(3):
        m.box((.32, .24, .02), (g.uniform(-.4, .4), .85 + g.uniform(-.2, .2), .02 + i * .012), (g.uniform(-4, 4), g.uniform(-4, 4), g.uniform(0, 180)), "cardboard", (.95, .85, .65), smooth=False)
    m.box((.40, .30, .24), (.0, -.02, h + .12), (0, 3, 14), "cardboard", (.95, .88, .8), cuts=1, dent=.03)
    bash(m, (-.26, .1, .9), (.3, .5, .5), (.05, 0, 0))
    pose(m, (3.5, -3, 0), .012)
    return m


# ---- city trash ----------------------------------------------------------
# Portland
def camping_tent():
    m = Model("camping_tent")
    O, T = rgb("#b5662a"), rgb("#3f6f6c")
    n = 7
    P = []
    for i in range(n):
        u = i / (n - 1)
        y = lerp(-1.15, 1.05, u)
        rz = 1.18 - .62 * math.exp(-((u - .28) / .22) ** 2) - .04 * math.sin(u * 9)      # ridge collapses at the rear
        rx = .16 * math.exp(-((u - .28) / .25) ** 2)
        w = .92 + .05 * math.sin(i * 2.4)
        sec = [(-w, .03), (-w * .72 + rx * .3, rz * .26), (-w * .42 + rx, rz * .55), (rx, rz), (w * .45 + rx, rz * .50), (w * .74, rz * .22), (w, .03)]
        P.append([Vector((x, y + (.05 if j in (2, 4) else 0) * math.sin(i * 3), z)) for j, (x, z) in enumerate(sec)])
    shell(m, P, lambda i, j: None if (i, j) == (2, 1) else ("fabric", T if j in (0, 5) else O), lambda i, j: ("fabric", (.30, .22, .15)), .012)
    # torn hole edge, rear wall, groundsheet, door flaps
    r = P[0]
    m.poly(r, [[0, 1, 5, 6], [1, 2, 4, 5], [2, 3, 4]], "fabric", O, two_sided=True)
    m.box((1.86, 2.3, .02), (0, -.05, .02), mat="plastic", color=(.22, .26, .27), smooth=False)
    f = P[-1]
    ap = f[3]
    m.poly([ap, f[2], f[1], f[0], Vector((-.62, 1.35, .05)), Vector((-.45, 1.22, .45))], [[0, 1, 5], [1, 2, 5], [2, 3, 4, 5]], "fabric", [c * .85 for c in O], two_sided=True)
    m.poly([ap, f[4], f[5], f[6], Vector((.66, 1.12, .04)), Vector((.30, 1.10, .55))], [[0, 5, 1], [1, 5, 2], [2, 5, 4, 3]], "fabric", T, two_sided=True)
    # poles: front A standing, rear snapped through the cloth
    for s in (-1, 1):
        m.tube([(s * .95, 1.06, .0), (s * .02, 1.07, 1.22), (-s * .06, 1.07, 1.34)], .014, "steel", (.75, .75, .75), 5, False)
    m.tube([(-.75, -.55, .05), (-.25, -.5, .55), (.02, -.45, .95)], .013, "steel", (.75, .75, .75), 5, False)
    m.tube([(.10, -.50, .60), (.52, -.62, .80), (.95, -.75, .72)], .013, "steel", (.75, .75, .75), 5, False)
    for a, b in ((ap, (.15, 1.75, .02)), (P[0][3], (.1, -1.65, .02)), (f[1], (-1.35, 1.35, .02))):
        m.tube([a, Vector(a).lerp(Vector(b), .5) - Vector((0, 0, .10)), b], .006, "fabric", rgb("#c9b23a"), 3)
        m.box((.02, .02, .14), b, (20, 0, 0), "steel", GUN, smooth=False)
    # sleeping bag dragged through the mud, mug, puddled wet leaves
    m.tube([(.10, .35, .12), (.14, .9, .10), (.26, 1.35, .09), (.20, 1.72, .07)], [.17, .20, .18, .12], "fabric", rgb("#7c3437"), 8)
    m.cyl(.045, .09, (-.35, 1.55, .045), mat="steel", color=(.6, .62, .62), seg=8)
    m.sheet(.7, .5, (-.35, -.45, .72), (24, 18, 20), "organic", (.7, .65, .45), n=3, wave=.05, thick=.01)
    m.crush(.03, 3)
    pose(m)
    return m


def spoke_wheel(m, loc, rot, r=.33, taco=0, seg=16):
    n0 = len(m.cur.bm.verts)
    with m.push(loc, rot):
        inv = m.xf.inverted()
        f = m.xf.copy()
        m.torus(r, .020, (0, 0, 0), (0, 90, 0), color=(1, 1, 1), seg=seg, tseg=4)
        m.torus(r - .028, .012, (0, 0, 0), (0, 90, 0), mat="steel", color=(.75, .75, .75), seg=seg, tseg=3)
        m.cyl(.025, .09, (0, 0, 0), axis="x", mat="steel", color=GUN, seg=6)
        for i in range(5):
            m.box((.006, .006, r * 1.9), (0, 0, 0), (i * 36, 0, 0), "steel", (.7, .7, .7), smooth=False)
        if taco:
            m.cur.bm.verts.ensure_lookup_table()
            for v in m.cur.bm.verts[n0:]:
                p = inv @ v.co
                p.x += taco * (p.y * p.y - p.z * p.z) / r
                v.co = f @ p


def bike_share():
    m = Model("bike_share")
    G, O = rgb("#4a6b5a"), rgb("#c0632a")
    # kiosk pillar, leaning, screen smashed
    m.box((1.9, .55, .07), (0, -.25, .035), mat="steel", color=(.42, .42, .42), bevel=.015, cuts=1, dent=.015)
    with m.push((-.66, -.28, .05), (4, 7, 0)):
        m.box((.36, .20, 1.72), (0, 0, .86), mat="paint", color=G, bevel=.03, cuts=1, dent=.02)
        m.box((.27, .02, .34), (0, .105, 1.32), mat="plastic", color=(.05, .07, .07), gloss=.5, smooth=False)
        shard_pane(m, (-.13, .12, 1.16), (-.13, .12, 1.48), (.13, .12, 1.48), (.13, .12, 1.16), 5, .8, (.30, .36, .36), .6)
        m.box((.24, .03, .10), (0, .11, 1.02), mat="steel", color=(.6, .6, .6), smooth=False)
        m.box((.52, .05, .30), (0, 0, 1.88), (0, 5, 0), "paint", O, bevel=.015)
        m.torus(.055, .012, (-.09, .03, 1.86), (90, 0, 0), mat="paint", color=(.85, .84, .78), seg=10, tseg=4)
        m.torus(.055, .012, (.09, .03, 1.86), (90, 0, 0), mat="paint", color=(.85, .84, .78), seg=10, tseg=4)
        m.beam((-.09, .035, 1.87), (.09, .035, 1.90), .014, color=(.85, .84, .78), smooth=False)
    for x in (-.12, .34, .80):   # docks
        with m.push((x, -.25, .06), (0, 0, 0) if x != .34 else (-6, 14, 0)):
            m.box((.12, .24, .62), (0, 0, .31), mat="paint", color=G, bevel=.025, taper=(.8, .6))
            m.box((.05, .02, .10), (0, .10, .48), (12, 0, 0), "plastic", (.05, .05, .05), smooth=False)
            m.cyl(.018, .02, (0, .09, .57), (12, 0, 0), "plastic", (.8, .15, .1), 6, axis="y", gloss=.4)
    # a fixed-gear bike still locked in: front wheel folded, no back tyre pressure, no saddle
    with m.push((.80, .52, .0), (0, 16, 0)):
        spoke_wheel(m, (0, -.42, .33), (0, 0, 14), .33, .55)
        spoke_wheel(m, (0, .60, .33), (0, 0, 0), .33, .06)
        F = ("paint", O)
        bb, hd, st, rr = (0, .16, .30), (0, -.24, .76), (0, .30, .80), (0, .60, .33)
        for a, b, r in ((bb, hd, .019), (st, hd, .017), (bb, st, .017), (bb, rr, .012), (st, rr, .011), (hd, (0, -.42, .33), .014)):
            m.tube([a, b], r, *F, 5, False)
        m.tube([hd, (0, -.26, .90), (0, -.30, .92)], .014, "steel", CHROME, 5, False)
        m.tube([(-.24, -.18, .92), (-.22, -.34, .94), (0, -.30, .92), (.22, -.34, .94), (.24, -.18, .92)], .013, "steel", CHROME, 5, False)
        m.tube([st, (0, .33, .94)], .013, "steel", CHROME, 5, False)
        m.cyl(.085, .012, (.03, .16, .30), axis="x", mat="steel", color=(.55, .52, .5), seg=10)
        m.beam((.04, .16, .30), (.05, .10, .14), .016, mat="steel", color=GUN, smooth=False)
        m.box((.08, .05, .015), (.09, .10, .14), mat="plastic", color=(.1, .1, .1), smooth=False)
        m.tube([(-.02, -.24, .74), (-.10, -.36, .62), (-.05, -.30, .40), (.03, -.40, .32)], .012, "rubber", (.9, .9, .9), 4)
    pose(m)
    return m


def beer_keg():
    m = Model("beer_keg")
    S = ("steel", (.72, .71, .68))
    m.lathe([(.17, .0), (.195, .0), (.195, .075), (.205, .12), (.212, .19), (.205, .21), (.212, .23), (.212, .38), (.204, .40), (.205, .48), (.175, .52)],
            mat=S[0], color=S[1], seg=13, cap=False, dent=.012, dent_scale=5)
    m.lathe([(.175, .52), (.12, .545), (.0, .55)], mat=S[0], color=S[1], seg=13, cap=False)
    m.lathe([(.178, .515), (.197, .53), (.197, .60), (.185, .60), (.180, .54)], mat=S[0], color=S[1], seg=13, cap=False)
    for a in (0, 180):
        with m.push((0, 0, 0), (0, 0, a)):
            m.box((.12, .03, .035), (0, .192, .57), mat="concrete", color=(.03, .03, .03), smooth=False)
    m.poly([(0, 0, .16)] + [(.19 * math.cos(TAU * i / 10), .19 * math.sin(TAU * i / 10), .004) for i in range(10)], [[0, (i + 1) % 10 + 1, i + 1] for i in range(10)], "steel", (.4, .4, .4))
    # stripe, hop leaf badge, brass coupler with a split hose
    m.lathe([(.2145, .255), (.2145, .345)], mat="paint", color=rgb("#a3622a"), seg=14, cap=False)
    m.prism([(0, -.045), (.035, -.01), (.025, .03), (0, .05), (-.025, .03), (-.035, -.01)], .008, (0, .216, .30), (90, 0, 0), "paint", rgb("#54703a"))
    m.cyl(.035, .05, (0, 0, .57), mat="steel", color=rgb("#c0a058"), seg=8)
    m.cyl(.022, .10, (0, 0, .64), (0, 9, 0), "steel", rgb("#c0a058"), 7)
    m.tube([(.0, 0, .68), (.10, .05, .74), (.24, .12, .55), (.27, .16, .2), (.33, .26, .02)], .013, "plastic", (.55, .50, .38), 4)
    m.beam((0, 0, .66), (-.13, -.04, .70), .018, mat="plastic", color=(.1, .1, .1))
    bash(m, (.2, -.1, .32), (.16, .18, .16), (-.06, .03, 0))
    pose(m, (4, 7, 20), .01)
    return m


def record_crate():
    m = Model("record_crate")
    g = m.rng
    W = ("wood", (.80, .66, .5))
    for s in (-1, 1):
        for z in (.07, .20, .33):
            m.box((.016, .46, .095), (s * .20, 0, z), (0, 0, g.uniform(-1, 1)), *W, vary=.15, smooth=False)
        for z in (.12, .30):
            if (s, z) != (1, .30):
                m.box((.40, .016, .12), (0, s * .23, z), (0, 2 * s, 0), *W, vary=.15, smooth=False)
    m.box((.40, .46, .015), (0, 0, .015), mat="wood", color=(.6, .5, .4), smooth=False)
    pal = [rgb("#a8452e"), rgb("#3c6a80"), rgb("#c09a3a"), rgb("#7a4a72"), rgb("#4f6f4a"), rgb("#b9b3a0"), rgb("#2c2c34")]
    for i in range(7):   # sleeves, some with the disc sliding out
        y = -.19 + i * .055
        t = g.uniform(-3, 14)
        m.box((.315, .008, .315), (g.uniform(-.02, .02), y, .20 + g.uniform(0, .04)), (t, g.uniform(-3, 3), 0), "cardboard", [min(1, c * 1.35) for c in g.choice(pal)], smooth=False)
        if i in (3, 7):
            m.cyl(.15, .005, (.03, y + .01, .30), (t, 0, 0), "plastic", (.05, .05, .055), 14, axis="y", gloss=.6)
            m.cyl(.05, .008, (.03, y + .01, .30), (t, 0, 0), "paint", rgb("#b8742a"), 6, axis="y")
    # portable player thrown across the crate, tone arm hanging
    with m.push((.06, .02, .46), (9, -11, 28)):
        m.box((.44, .36, .10), mat="plastic", color=rgb("#6f3a34"), smooth=False)
        m.box((.42, .34, .01), (0, 0, .052), mat="plastic", color=(.62, .60, .53), smooth=False)
        m.cyl(.148, .012, (-.05, 0, .078), (3, 2, 0), "plastic", (.05, .05, .055), 14, gloss=.6)
        m.cyl(.05, .007, (-.05, 0, .081), (3, 2, 0), "paint", rgb("#b9a24a"), 10)
        m.cyl(.025, .04, (.16, .11, .07), mat="steel", color=CHROME, seg=8)
        m.tube([(.16, .11, .09), (.17, -.02, .095), (.12, -.10, .09)], .006, "steel", CHROME, 4, False)
        for i in range(2):
            m.cyl(.014, .02, (.17, -.10 - i * .04, .065), mat="plastic", color=(.1, .1, .1), seg=6)
    for x, y, a in ((.36, .20, 6), (-.33, .24, -5)):   # loose discs, one snapped
        m.cyl(.15, .005, (x, y, .02), (a, a, 0), "plastic", (.05, .05, .055), 10, gloss=.6)
        m.cyl(.05, .009, (x, y, .02), (a, a, 0), "paint", rgb("#a8452e"), 8)
    m.box((.31, .31, .008), (.34, -.10, .012), (0, 0, 25), "cardboard", (1.0, .75, .4), smooth=False)
    pose(m)
    return m


# Los Angeles
def surfboard():
    m = Model("surfboard")

    def board(y0, y1, n):
        """A length of a 2.1 m board: planform and rocker."""
        w = lambda y: .27 * max(0, 1 - abs((y - .03) / 1.07) ** 2.6) ** .75
        k = lambda y: .10 * max(0, y / 1.05) ** 2.2 + .03 * max(0, -y / 1.05) ** 2
        P = []
        for i in range(n):
            y = lerp(y0, y1, i / (n - 1))
            r = max(w(y), .012)
            jag = m.rng.uniform(-.05, .05) if y in (y0, y1) and abs(y) < .9 else 0
            sec = [(0, -.026), (-r * .7, -.022), (-r, .0), (-r * .7, .026), (-r * .12, .030), (r * .12, .030), (r * .7, .026), (r, 0), (r * .7, -.022), (0, -.026)]
            P.append([Vector((x, y + (jag if q % 2 else -jag), z + k(y))) for q, (x, z) in enumerate(sec)])

        def cell(i, j):
            y = lerp(y0, y1, (i + .5) / (n - 1))
            if j == 4:
                return "wood", (.75, .6, .45)
            if j in (2, 3, 5, 6) and .15 < abs(y - .1) < .42:
                return "paint", rgb("#b5452c") if abs(y - .1) < .28 else rgb("#2f7f86")
            return "paint", rgb("#d3cbb0")
        shell(m, P, cell, None, .0)
        for e in (0, -1):
            f = [list(range(9))]
            m.poly(P[e][:9], f if e else [f[0][::-1]], "plaster", (.95, .92, .8))
    with m.push((-.20, -.20, .06), (-70, 9, 14)):       # tail half, stuck upright in the heap, fins out
        board(-1.05, .05, 7)
        for x, s in ((0, .16), (-.13, .11), (.13, .11)):
            if x != .13:
                m.prism([(-.06, 0), (.07, 0), (-.04, -s), (-.09, -s)], .012, (x, -.86 if x == 0 else -.70, .0), (90, 0, 90), "plastic", (.12, .13, .14))
    with m.push((.06, .22, .13), (6, -38, -58)):            # nose half lies in front
        board(.02, 1.06, 7)
    for i in range(5):   # foam crumbs, glass strands
        m.rock(.05, (m.rng.uniform(-.4, .6), m.rng.uniform(-.2, .5), .03), "plaster", (.95, .92, .8), 7)
    pose(m, (0, 0, 0), .02)
    return m


def movie_light():
    m = Model("movie_light")
    B = rgb("#4a5560")
    # tripod stand
    top = Vector((.0, 0, 1.18))
    m.cyl(.028, .95, (0, 0, .80), mat="steel", color=(.62, .62, .62), seg=8)
    m.cyl(.045, .08, (0, 0, .62), mat="steel", color=GUN, seg=8)
    m.cyl(.045, .07, (0, 0, .95), mat="steel", color=GUN, seg=8)
    for a, k in ((20, 1), (140, 1), (262, .8)):
        d = Vector((math.cos(R(a)), math.sin(R(a)), 0))
        m.beam((0, 0, .62), d * .62 * k + Vector((0, 0, .03)), .03, .02, "steel", (.6, .6, .6))
        m.beam((0, 0, .32), d * .34 * k + Vector((0, 0, .30)), .022, .014, "steel", (.55, .55, .55), smooth=False)
        m.box((.06, .06, .03), d * .62 * k + Vector((0, 0, .02)), (0, 0, a), "rubber", (1, 1, 1), smooth=False)
    # yoke and fresnel head, nose down
    m.tube([(-.30, 0, 1.50), (-.31, 0, 1.24), (-.2, 0, 1.20), (.2, 0, 1.20), (.31, 0, 1.24), (.30, 0, 1.50)], .018, "steel", (.5, .5, .5), 5, False)
    with m.push((0, 0, 1.50), (-20, 0, 0)):
        m.lathe([(.0, -.26), (.17, -.25), (.235, -.17), (.24, .13), (.27, .14), (.27, .20)], (0, 0, 0), (-90, 0, 0), "paint", B, 16, cap=False, dent=.012)
        m.lathe([(.27, .20), (.235, .205), (.225, .15), (0, .13)], (0, 0, 0), (-90, 0, 0), "steel", (.42, .42, .42), 16, cap=False)
        for i, r in enumerate((.20, .14, .08)):   # stepped lens rings
            m.torus(r, .016, (0, .165 + i * .006, 0), (90, 0, 0), mat="plastic", color=(.50, .54, .54), seg=14, tseg=4, gloss=.6)
        m.prism([(0, 0), (.10, .13), (.02, .20), (-.04, .11)], .012, (.05, .185, -.02), (90, 0, 0), "concrete", (.03, .03, .03))
        for i in range(5):
            m.torus(.243, .010, (0, -.14 + i * .05, 0), (90, 0, 0), mat="paint", color=[c * .7 for c in B], seg=14, tseg=3)
        for a, t, q in ((0, 38, 0), (180, 15, 0), (90, 62, 5), (270, 30, 0)):   # barn doors
            with m.push((0, .21, 0), (0, a, 0)):
                with m.push((0, 0, .26), (-t, q, 0)):
                    m.prism([(-.20, 0), (.20, 0), (.28, .26), (-.28, .26)], .010, (0, 0, 0), (90, 0, 0), "paint", (.14, .14, .15), cuts=1, dent=.02)
        for s in (-1, 1):
            m.cyl(.05, .05, (s * .275, 0, 0), axis="x", mat="plastic", color=(.12, .12, .12), seg=8)
    m.tube([(0, -.24, 1.44), (.05, -.38, 1.1), (.05, -.2, .5), (.2, -.35, .05), (.5, -.2, .02), (.6, .15, .02)], .012, "rubber", (.9, .9, .9), 5)
    pose(m, (6, -9, 0), .01)
    return m


def palm_heap():
    m = Model("palm_heap")
    g = m.rng
    G = [rgb("#8a7a3e"), rgb("#6f7a3a"), rgb("#9a7b48"), rgb("#7d6a3a")]
    for k in range(5):   # fronds: arched rib with folded blades
        a = R(200 + k * 58 + g.uniform(-12, 12))
        L = g.uniform(.95, 1.25)
        o = Vector((g.uniform(-.12, .12), g.uniform(-.12, .12), .06 + k * .055))
        d = Vector((math.cos(a), math.sin(a), 0))
        s = Vector((-d.y, d.x, 0))
        at = lambda u: o + d * (L * u - .25) + Vector((0, 0, .30 * math.sin(math.pi * min(1, u * .95)) - .05 * u)) + s * .10 * u * u
        m.tube([at(u) for u in (0, .33, .66, 1)], [.035, .02, .013, .005], "wood", (.80, .68, .45), 4, False)
        V, F = [], []
        for i in range(12):
            u = .22 + i * .065
            ln = .46 * math.sin(math.pi * (u * .82 + .12)) * g.uniform(.75, 1.1)
            for q in (-1, 1):
                if g.random() < .08:
                    continue
                p = at(u)
                w = d * .034
                mid = p + s * q * ln * .5 + d * ln * .22 - Vector((0, 0, ln * .06))
                tip = p + s * q * ln + d * ln * .55 - Vector((0, 0, ln * g.uniform(.35, .7)))
                tip.z, mid.z = max(.01, tip.z), max(.015, mid.z)
                n0 = len(V)
                V += [p - w * .5, p + w * .5, mid + w, mid - w, tip]
                F += [[n0, n0 + 1, n0 + 2, n0 + 3], [n0 + 3, n0 + 2, n0 + 4]]
        m.poly(V, F, "wood", [min(1, c * 1.25) for c in G[k % 4]], two_sided=True)
    for i in range(2):   # husks
        m.ball((.10, .16, .08), (g.uniform(-.5, .5), g.uniform(-.5, .5), .08), (0, 0, g.uniform(0, 180)), "wood", (.55, .42, .3), 1, dent=.02, dent_scale=8)
    # parking boot, wrenched off somebody's wheel
    Y = rgb("#c9951f")
    with m.push((.22, .52, .06), (-30, 8, 14), 1.35):
        m.cyl(.20, .035, (0, 0, .20), axis="y", mat="paint", color=Y, seg=12)
        m.cyl(.06, .05, (0, .01, .20), axis="y", mat="steel", color=(.5, .5, .5), seg=8)
        m.box((.13, .32, .10), (-.20, -.13, .05), (0, 24, 0), "paint", Y, bevel=.012)
        m.box((.13, .32, .10), (.20, -.13, .05), (0, -24, 0), "paint", Y, bevel=.012)
        m.beam((0, .02, .38), (.02, .02, .58), .055, .035, "paint", Y)
        m.box((.10, .05, .07), (.02, .03, .60), mat="steel", color=(.55, .55, .52), bevel=.01)
        for x in (-.09, .09):
            m.box((.03, .012, .22), (x, .022, .20), (0, 35, 0), "paint", (.10, .10, .10), smooth=False)
    pose(m)
    return m


def coaster_car():
    m = Model("coaster_car")
    C, Y = rgb("#8c2f3a"), rgb("#c99a34")
    #      y    floor  side top  half w
    st = [(-1.10, .42, 1.05, .46), (-1.02, .32, 1.14, .52), (-.45, .28, 1.02, .55), (-.30, .28, .82, .55), (.12, .28, .84, .55), (.30, .28, .98, .55), (.50, .28, .98, .54), (.85, .32, .86, .46), (1.10, .40, .70, .32), (1.24, .48, .60, .12)]
    P = []
    for y, z0, z1, w in st:
        s = [(w * .55, z0), (w * .92, z0 + (z1 - z0) * .18), (w, z0 + (z1 - z0) * .55), (w * .94, z1)]
        P.append([Vector((-x, y, z)) for x, z in s] + [Vector((x, y, z)) for x, z in s[::-1]])

    def cell(i, j):
        if j == 3:
            return ("paint", C) if i >= 6 or i == 0 else None
        if (i, j) in ((3, 5),):
            return None
        return ("paint", Y) if j in (1, 5) else ("paint", C) if j != 0 and j != 6 else ("rust", (.7, .58, .5))
    shell(m, P, cell, lambda i, j: ("plastic", (.20, .18, .17)), .035)
    p = P[0]
    m.poly(p, [[0, 1, 6, 7], [1, 2, 5, 6], [2, 3, 4, 5]], "paint", C, two_sided=True)
    # flame/star trim and a grinning chrome nose
    for s in (-1, 1):
        for i in range(3):
            y = -.70 + i * .50
            m.prism([(-.20, -.05), (.18, -.01), (-.10, .10), (-.02, .02)], .02, (s * .548, y, .70), (90, 0, 90), "paint", (.80, .76, .62))
        m.cyl(.07, .04, (s * .20, 1.02, .78), (-50, 0, 0), "steel", CHROME, 10)
        m.cyl(.052, .05, (s * .20, 1.02, .785), (-50, 0, 0), "plastic", (.75, .72, .6) if s < 0 else (.04, .04, .04), 10, gloss=.6 if s < 0 else 0)
    m.box((.80, .06, .08), (0, 1.16, .44), mat="steel", color=(.6, .6, .58), bevel=.015)
    m.box((.94, 1.5, .03), (0, -.25, .33), mat="wood", color=(.5, .44, .38), smooth=False)
    # two benches, one lap bar up, one bent down; foam showing
    for y, a in ((-.72, 0), (.02, 0)):
        m.box((.94, .36, .14), (0, y, .50), (5, 0, 0), "fabric", rgb("#3a3330"), bevel=.035)
        m.box((.94, .11, .44), (0, y - .22, .78), (13, 0, 0), "fabric", rgb("#3a3330"), bevel=.035)
    stuffing(m, [(.22, .06, .60), (.30, -.02, .58), (-.25, -.86, .86)], .05)
    m.tube([(-.50, .28, .62), (-.48, .10, .92), (.48, .10, .92), (.50, .28, .62)], .022, "steel", CHROME, 5, False)
    m.tube([(-.50, -.42, .62), (-.44, -.36, 1.18), (.30, -.30, 1.32), (.50, -.42, .62)], .022, "steel", CHROME, 5, False)
    # running gear, one bogie gone, sitting on torn-off track
    for y in (-.75, .75):
        for s in (-1, 1):
            if (y, s) == (.75, 1):
                continue
            m.box((.06, .34, .16), (s * .42, y, .27), mat="rust", color=RUST, smooth=False)
            for o in (-.10, .10):
                m.cyl(.07, .05, (s * .46, y + o, .20), axis="x", mat="steel", color=(.5, .5, .5), seg=8)
    for s in (-1, 1):
        m.tube([(s * .46, -1.35, .10), (s * .46, 0, .10), (s * .46 + .06, .8, .12), (s * .46 + .22, 1.35, .24)], .035, "steel", rgb("#7d8a90"), 6)
    for y in (-1.1, -.55, 0, .55, 1.05):
        m.beam((-.46 + max(0, y) * .12, y, .05), (.46 + max(0, y) * .12, y, .05 + max(0, y - .5) * .15), .07, .06, "rust", RUST, smooth=False)
    bash(m, (.4, 1.1, .7), (.5, .6, .5), (-.10, -.16, .0))
    m.crush(.018, 2.6)
    pose(m, (0, -3, 0), .02)
    return m


# San Francisco
def scooter_pile():
    m = Model("scooter_pile")
    pal = [rgb("#4f8a4a"), rgb("#c0572a"), rgb("#2f7f86"), rgb("#b9b3a0")]

    def scooter(loc, rot, c, bent=0):
        with m.push(loc, rot):
            m.box((.17, .60, .055), (0, 0, .11), mat="paint", color=(.16, .16, .17), bevel=.01)
            m.box((.12, .46, .008), (0, 0, .139), mat="rubber", color=(1.2, 1.2, 1.2), smooth=False)
            for y in (-.40, .42):
                m.lathe([(.055, -.022), (.10, -.02), (.10, .02), (.055, .022)], (0, y, .10), (0, 90, 0), "rubber", (1, 1, 1), 10, cap=False)
                m.cyl(.06, .025, (0, y, .10), axis="x", mat="steel", color=(.6, .6, .6), seg=8)
            m.box((.085, .20, .02), (0, -.36, .22), (-16, 0, 0), "paint", c, smooth=False)
            m.beam((0, .26, .12), (0, .40, .24), .06, .05, "paint", c, smooth=False)
            a, b = Vector((0, .42, .18)), Vector((bent, .28, 1.05))
            m.tube([a, b], .032, "paint", c, 7, False)
            m.box((.07, .05, .16), a.lerp(b, .35) + Vector((0, .02, 0)), (9, 0, 0), "paint", c, bevel=.01)
            m.tube([b + Vector((-.22, -.03, .03)), b, b + Vector((.22, -.03, .03))], .013, "rubber", (.9, .9, .9), 5, False)
            m.box((.07, .05, .05), b + Vector((0, .03, .03)), mat="plastic", color=(.1, .1, .1), smooth=False)
    # fell like dominoes, the last one is flat on the ground
    scooter((.62, .02, .02), (0, 82, 6), pal[0])
    scooter((.36, -.06, .04), (0, 64, -7), pal[1], .05)
    scooter((.06, .05, .03), (-3, 47, 9), pal[2])
    scooter((-.30, -.04, .02), (3, 27, -14), pal[3], -.05)
    pose(m, (0, 0, 0), .02)
    return m


def server_rack():
    m = Model("server_rack")
    B = (.17, .175, .19)
    w, d, h = .64, .86, 2.05
    k = dict(mat="paint", color=B, smooth=False)
    for x in (-1, 1):
        for y in (-1, 1):
            m.box((.05, .05, h), (x * (w / 2 - .025), y * (d / 2 - .025), h / 2), **k)
            m.box((.022, .02, h - .1), (x * (w / 2 - .06), y * (d / 2 - .06), h / 2), mat="steel", color=(.55, .55, .55), smooth=False)
        for z in (.03, h - .03):
            m.box((.05, d, .06), (x * (w / 2 - .025), 0, z), **k)
    for y in (-1, 1):
        for z in (.03, h - .03):
            m.box((w, .05, .06), (0, y * (d / 2 - .025), z), **k)
    m.box((w, d, .03), (0, 0, h), mat="paint", color=B, cuts=1, dent=.02)
    m.box((.02, d - .08, h - .1), (-w / 2 + .012, 0, h / 2), mat="paint", color=B, cuts=2, dent=.03)
    g = m.rng
    # units: some seated, some dragged out, some missing with dangling cables
    z = .12
    for i, (u, o, t) in enumerate(((3, 0, 0), (2, .22, -4), (1, 0, 0), (1, .02, 0), (0, 0, 0), (2, .34, -9), (1, 0, 0), (0, 0, 0), (0, 0, 0), (1, .05, 3), (1, 0, 0), (2, .12, -3), (1, 0, 0), (1, .0, 0))):
        hh = max(1, u) * .085
        if u:
            c = g.choice([(.30, .31, .33), (.42, .42, .41), (.22, .23, .25)])
            with m.push((0, d / 2 - .05 + o, z + hh / 2), (t, 0, 0)):
                m.box((w - .13, .70, hh - .012), (0, -.35, 0), mat="steel", color=c, smooth=False)
                m.box((w - .10, .02, hh - .010), (0, .005, 0), mat="plastic", color=[x * .55 for x in c], smooth=False)
                n = 3 if u > 1 else 2
                for q in range(n):
                    m.box((.075, .014, hh * .62), (-.19 + q * .09, .018, 0), mat="steel", color=(.5, .5, .5), smooth=False)
                m.box((.013, .012, .013), (.21, .018, hh * .2), mat="plastic", color=(.2, 1, .4) if i in (0, 5) else (1, .35, .1) if i == 11 else (.05, .06, .05), smooth=False, emit=.35 if i in (0, 5, 11) else 0)
        z += hh + .012
    for i, c in enumerate((rgb("#3a6fa8"), rgb("#c9a227"), rgb("#aa3333"), rgb("#3a6fa8"), (.12, .12, .12), rgb("#4f8a4a"))):
        x = -.2 + i * .07
        zt = 1.0 + .16 * (i % 3)
        m.tube([(x, .1, zt), (x + .03, d / 2 + .02, zt - .06), (x + g.uniform(-.1, .1), d / 2 + .12, .55), (x + g.uniform(-.1, .2), d / 2 + .25, .02), (x + g.uniform(-.1, .3), d / 2 + .45, .015)], .009, "plastic", c, 3, i % 2 == 0)
    # mesh door hanging from one hinge
    with m.push((w / 2, d / 2 + .02, .06), (3, 8, -118)):
        for x in (.02, .58):
            m.box((.035, .025, h - .12), (-x, 0, h / 2), **k)
        for q in (.02, .5, .98):
            m.box((.60, .025, .04), (-.30, 0, .06 + (h - .15) * q), **k)
        for i in range(5):
            m.box((.006, .006, h - .2), (-.10 - i * .08, 0, h / 2), mat="steel", color=(.35, .35, .36), smooth=False)
    m.box((.42, .60, .07), (-.10, .95, .05), (4, 3, 32), "steel", (.42, .42, .41), bevel=.006)
    pose(m, (4, -4, 0), .015)
    return m


def crab_pots():
    m = Model("crab_pots")
    g = m.rng

    def pot(loc, rot, r=.42, h=.26):
        with m.push(loc, rot):
            for z in (0, h):
                m.torus(r, .020, (0, 0, z), mat="rust", color=(.9, .75, .65), seg=11, tseg=3)
            for i in range(5):
                a = TAU * i / 5
                m.box((.02, .02, h), (r * math.cos(a), r * math.sin(a), h / 2), mat="rust", color=(.8, .68, .6), smooth=False)
            for i in range(4):   # netting: chords over both faces
                for z in ((0, h)[i % 2],):
                    m.box((r * 1.96, .014, .010), (0, 0, z), (0, 0, i * 47), "fabric", rgb("#5b7480"), smooth=False)
            for z in (h * .5,):
                m.torus(r * .985, .009, (0, 0, z), mat="fabric", color=rgb("#5b7480"), seg=9, tseg=3)
            m.cyl(.10, .02, (0, 0, h * .5), mat="plastic", color=rgb("#b5662a"), seg=6)
    pot((0, 0, .02), (0, 0, 0))
    pot((.07, -.05, .33), (3, -5, 25))
    pot((-.02, .06, .64), (-9, 9, 10))
    pot((.62, .30, .34), (66, 0, -60))
    for p, c, rt in (((-.52, .34, .11), rgb("#c0572a"), 80), ((-.42, -.36, .10), (.82, .80, .72), 95), ((.12, .10, 1.02), rgb("#c0572a"), 30)):
        with m.push(p, (rt, 0, g.uniform(0, 180))):
            m.lathe([(.0, -.15), (.07, -.11), (.085, 0), (.07, .11), (0, .15)], mat="plastic", color=c, seg=7, cap=False)
            m.lathe([(.090, -.03), (.090, .03)], mat="paint", color=rgb("#2f5f7a"), seg=7, cap=False)
    m.tube([(-.52, .34, .15), (-.62, .10, .04), (-.40, .02, .5), (-.1, .1, .95), (.2, -.3, .7), (.45, -.45, .05), (.25, -.62, .02), (-.1, -.55, .02)], .014, "fabric", rgb("#a8924a"), 3)
    # one crab that never got out
    m.ball((.09, .06, .035), (.14, .52, .04), (0, 0, 20), "organic", (1.0, .55, .35), 1)
    for s in (-1, 1):
        for i in range(3):
            m.beam((.14 + s * .06, .50 + i * .02, .04), (.14 + s * .19, .46 + i * .06, .01), .012, mat="organic", color=(1.0, .55, .35), smooth=False)
    pose(m)
    return m


def cable_car():
    m = Model("cable_car")
    C, K, W = rgb("#7a2c2a"), rgb("#c2b48a"), ("wood", (.82, .62, .44))
    # sheared-off open end of a cable car: running board, outward bench, grab poles, roof corner, bell
    m.box((1.9, 1.7, .10), (0, 0, .42), mat="wood", color=(.62, .52, .42), smooth=False)
    m.box((1.96, .10, .18), (0, .84, .42), mat="paint", color=C, bevel=.015, cuts=1, dent=.02)
    for s in (-1, 1):
        m.box((.08, 1.6, .18), (s * .96, 0, .42), mat="paint", color=C, cuts=1, dent=.015)
        m.box((.26, 1.5, .04), (s * 1.10, -.05, .24), (0, s * 4, 0), *W, smooth=False)
        for y in (-.5, .5):
            m.box((.05, .05, .20), (s * 1.04, y, .32), mat="rust", color=RUST, smooth=False)
        # slatted bench back to back
        for i in range(3):
            m.box((.13, 1.45, .03), (s * (.36 + i * .145), -.05, .84), (0, -s * 3, 0), *W, vary=.12, smooth=False)
        for i in range(3):
            if (s, i) != (1, 1):
                m.box((.025, 1.45, .12), (s * (.26 - i * .03), -.05, .98 + i * .15), (0, s * -9, 0 if (s, i) != (-1, 2) else 4), *W, vary=.12, smooth=False)
        for y in (-.70, .60):
            m.box((.46, .05, .38), (s * .50, y, .65), mat="paint", color=C, smooth=False)
            m.box((.05, .05, .85), (s * .20, y, 1.02), (0, -s * 9, 0), "paint", C, smooth=False)
        # poles
        m.tube([(s * .92, .78, .46), (s * .92, .78, 2.25)], .022, "steel", rgb("#c0a058"), 6, False)
    m.tube([(.92, -.72, .46), (.96, -.66, 1.3), (1.10, -.50, 1.75)], .022, "steel", rgb("#c0a058"), 6)
    m.tube([(-.92, -.72, .46), (-.92, -.72, 2.25)], .022, "steel", rgb("#c0a058"), 6, False)
    # dash panel with a painted number plate and a headlamp
    m.box((1.0, .05, .62), (0, .84, .80), mat="paint", color=C, bevel=.012, cuts=2, dent=.025)
    m.box((.74, .06, .40), (0, .845, .80), mat="paint", color=K, smooth=False)
    m.text("17", .30, .02, (0, .885, .79), color=C)
    # roof corner: ribs, boards torn away on one side
    P = [[Vector((x, y, 2.30 + .16 * math.cos(x * 1.35) + (.0 if y > -.6 else -.10))) for x in (-1.08, -.6, 0, .6, 1.08)] for y in (-.95, -.4, .3, 1.02)]
    shell(m, P, lambda i, j: None if (i, j) in ((0, 3), (0, 2), (1, 3)) else ("paint", K), lambda i, j: ("wood", (.55, .46, .36)), .05)
    m.box((2.2, .06, .12), (0, 1.02, 2.33), mat="paint", color=C, smooth=False)
    m.tube([(.6, -.4, 2.42), (.75, -.8, 2.30), (.95, -1.05, 2.05)], .018, *W, 4, False)
    # brass bell with its clapper rope
    m.lathe([(.0, .20), (.03, .19), (.06, .15), (.085, .06), (.13, 0), (.12, 0), (.07, .05), (0, .08)], (.0, .62, 2.60), (0, 12, 0), "steel", rgb("#e0b858"), 12, cap=False)
    m.tube([(0, .62, 2.50), (0, .62, 2.80)], .012, "steel", GUN, 5, False)
    m.tube([(0, .62, 2.55), (.05, .70, 2.2), (.02, .72, 1.75)], .010, "fabric", (.8, .7, .5), 4)
    # grip levers
    for x in (-.06, .07):
        m.tube([(x, .55, .45), (x, .55 + x, 1.0), (x, .50 + x * 3, 1.45)], .018, "steel", (.62, .60, .56), 5, False)
    for s in (-1, 1):
        m.cyl(.21, .08, (s * .52, -.2, .21), axis="x", mat="rust", color=(.8, .68, .6), seg=12)
        m.torus(.215, .02, (s * .48, -.2, .21), (0, 90, 0), mat="steel", color=(.6, .6, .6), seg=12, tseg=4)
    # splintered rear edge
    for i in range(7):
        m.box((.12, m.rng.uniform(.12, .4), .06), (-.8 + i * .27, -.92, .42), (m.rng.uniform(-14, 14), 0, m.rng.uniform(-12, 12)), *W, vary=.2, smooth=False)
    m.crush(.015, 2)
    pose(m, (-6, 5, 0), .02)
    return m


# Miami
def beach_lounger():
    m = Model("beach_lounger")
    F = ("steel", (.80, .80, .78))
    pal = [rgb("#c9c3ac"), rgb("#2f8f94")]
    z = .34
    fold = Vector((0, -.20, z))
    a = R(48)
    back = lambda u: fold + Vector((0, -math.cos(a) * u, math.sin(a) * u))
    for s in (-1, 1):
        m.tube([(s * .30, .95, z - (.10 if s > 0 else 0)), (s * .30, -.20, z)], .016, *F, 6, False)
        m.tube([fold + Vector((s * .30, 0, 0)), back(.72) + Vector((s * .30, 0, 0))], .016, *F, 6, False)
        m.tube([(s * .30, .72, z - (.06 if s > 0 else 0)), (s * (.32 if s < 0 else .46), .86, .02)], .014, *F, 5, False)
        m.tube([(s * .30, -.30, z), (s * .32, -.52, .02)], .014, *F, 5, False)
        m.tube([back(.45) + Vector((s * .30, 0, 0)), (s * .30, -.62, .05)], .010, *F, 4, False)
    m.tube([(-.30, .95, z), (.30, .95, z - .10)], .016, *F, 6, False)
    m.tube([back(.72) + Vector((-.30, 0, 0)), back(.72) + Vector((.30, 0, 0))], .016, *F, 6, False)
    # vinyl straps: sagging, some snapped and trailing
    for i in range(13):
        y = .88 - i * .083
        if i in (4, 9):
            m.tube([(-.30, y, z), (-.22, y + .03, .12), (-.02, y + .10, .015), (.12, y + .02, .012)], .010, "plastic", pal[i % 2], 3)
            continue
        sag = m.rng.uniform(.015, .06)
        q = [Vector((x, y, z - .012 - sag * (1 - (x / .3) ** 2) - (.10 * (x + .3) / .6 * max(0, (y + .2) / 1.15)))) for x in (-.31, -.1, .1, .31)]
        V = [v + Vector((0, o, 0)) for v in q for o in (-.032, .032)]
        m.poly(V, [[2 * j + 1, 2 * j, 2 * j + 2, 2 * j + 3] for j in range(3)], "plastic", pal[i % 2], two_sided=True)
    for i in range(8):
        if i == 3:
            continue
        c = back(.06 + i * .085)
        up = Vector((0, -math.cos(a), math.sin(a))) * .034
        sag = m.rng.uniform(.01, .05)
        q = [c + Vector((x, -sag * (1 - (x / .3) ** 2) * math.sin(a), -sag * (1 - (x / .3) ** 2) * math.cos(a))) for x in (-.31, -.1, .1, .31)]
        V = [v + o for v in q for o in (-up, up)]
        m.poly(V, [[2 * j, 2 * j + 2, 2 * j + 3, 2 * j + 1] for j in range(3)], "plastic", pal[i % 2], two_sided=True)
    # sodden towel, sun-cream bottle, sand drift
    m.sheet(.44, .85, (-.06, .50, .33), (3, 6, 8), "fabric", rgb("#b0583f"), n=4, wave=.05, thick=.018)
    m.cyl(.03, .14, (.42, .25, .03), (90, 0, 35), "plastic", rgb("#c98a2a"), 7)
    m.ball((.40, .44, .045), (.02, .20, .0), mat="sand", color=(1, .95, .85), sub=2, dent=.04, dent_scale=3)
    pose(m)
    return m


def flamingo_float():
    m = Model("flamingo_float")
    P, D = rgb("#d0647c"), rgb("#b84c68")
    # ring: half flat
    m.torus(.40, .13, (0, 0, .12), mat="plastic", color=P, seg=18, tseg=6, squash=.85, gloss=.3)
    m.warp(lambda v: Vector((v.x * (1 + .06 * math.sin(v.y * 9)), v.y, v.z * (.34 + .66 * max(0, min(1, .5 + v.y * 1.1)))) ) + Vector((0, 0, .012 * math.sin(v.x * 22) * (v.y < .1))))
    # neck flops sideways and the head rests on the ground
    m.tube([(0, .34, .12), (.0, .44, .34), (.06, .50, .56), (.20, .56, .60), (.34, .60, .42), (.42, .62, .22), (.45, .63, .12)], [.12, .095, .075, .065, .06, .065, .07], "plastic", P, 7, gloss=.3)
    with m.push((.49, .66, .10), (0, 62, 18)):
        m.ball((.10, .085, .08), (0, 0, 0), mat="plastic", color=P, sub=1, gloss=.3)
        m.tube([(.07, 0, 0), (.15, 0, -.01), (.20, 0, -.05)], [.05, .042, .028], "plastic", (.85, .82, .72), 6)
        m.tube([(.195, 0, -.045), (.215, 0, -.075), (.21, 0, -.11)], [.029, .024, .008], "plastic", (.07, .07, .07), 6)
        for s in (-1, 1):
            m.ball(.017, (.045, s * .075, .02), mat="plastic", color=(.04, .04, .04), sub=0, gloss=.6)
    # wings and tail, wrinkled
    for s in (-1, 1):
        m.prism([(-.24, 0), (.12, -.05), (.20, .05), (.02, .16), (-.16, .20), (-.30, .12)], .035, (s * .47, -.02, .13), (78, 0, 90 + s * 6), "plastic", D, bevel=.012, dent=.01)
    m.prism([(-.10, 0), (.10, 0), (.15, .20), (0, .26), (-.15, .20)], .03, (0, -.50, .06), (60, 0, 180), "plastic", D, bevel=.01)
    m.cyl(.018, .035, (.36, -.22, .10), (0, 30, 0), "plastic", (.85, .85, .8), 6)
    m.box((.12, .05, .004), (-.30, .28, .23), (0, -18, 40), "plastic", (.6, .6, .58), smooth=False)     # failed patch
    pose(m)
    return m


def jet_ski():
    m = Model("jet_ski")
    W, T, K = rgb("#c9c5b4"), rgb("#2f8088"), (.13, .13, .14)
    st = [(-1.35, .36, .16, .40), (-.9, .46, .08, .44), (-.3, .50, .05, .48), (.3, .49, .05, .52), (.8, .40, .10, .58), (1.15, .24, .24, .62), (1.38, .05, .48, .64)]
    P = []
    for y, w, z0, z1 in st:
        s = [(0, z0), (w * .7, z0 + (z1 - z0) * .34), (w, z0 + (z1 - z0) * .70), (w * 1.04, z1), (w * .72, z1 + .05)]
        P.append([Vector((x, y, z)) for x, z in s[::-1]] + [Vector((-x, y, z)) for x, z in s[1:]])
    hole = ((3, 5), (2, 5))
    shell(m, P, lambda i, j: None if (i, j) in hole else ("paint", W) if j in (0, 7) else ("rubber", (1, 1, 1)) if j in (1, 6) else ("paint", T) if j in (2, 5) else ("paint", W),
          lambda i, j: ("fabric", (.25, .24, .2)), .025)
    p = P[0]
    m.poly(p, [[0, 1, 7, 8], [1, 2, 6, 7], [2, 3, 5, 6], [3, 4, 5]], "paint", W, two_sided=True)
    m.box((.86, 1.5, .03), (0, -.55, .40), mat="rubber", color=(1, 1, 1), smooth=False)
    # cowl, nose, console
    cw = [(-.05, .30, .48, .86), (.25, .32, .50, .92), (.60, .30, .54, .84), (1.0, .20, .60, .74), (1.30, .05, .63, .67)]
    P = [[Vector((x * w, y, z)) for x, z in ((-1.1, a), (-.92, lerp(a, b, .6)), (-.45, b), (.45, b), (.92, lerp(a, b, .6)), (1.1, a))] for y, w, a, b in cw]
    shell(m, P, lambda i, j: None if (i, j) == (1, 4) else ("paint", T) if j in (0, 4) else ("paint", W) if j == 2 else ("paint", rgb("#c0572a")), lambda i, j: ("rubber", (.8, .8, .8)), .02)
    m.poly(P[0], [list(range(6))], "plastic", K)
    # saddle, split
    prof = [(-1.05, .42), (-1.10, .72), (-.70, .80), (-.35, .74), (-.02, .80), (.02, .44)]
    m.prism(prof, .32, (0, 0, 0), (90, 0, 90), "rubber", (.95, .9, .85), bevel=.045)
    m.box((.12, .24, .03), (.03, -.50, .775), (4, 0, 20), "fabric", (.9, .84, .62), bevel=.01, dent=.015)
    # bars, mirror stubs, broken screen
    m.beam((0, .16, .86), (0, .02, 1.02), .07, .06, "plastic", K)
    m.tube([(-.36, -.10, 1.02), (-.14, .02, 1.04), (.14, .02, 1.04), (.34, -.12, .96)], .017, "steel", (.4, .4, .4), 6, False)
    for x, y, zz in ((-.38, -.12, 1.015), (.36, -.14, .952)):
        m.cyl(.024, .12, (x, y, zz), (90, 0, -30 if x < 0 else 30), "rubber", (.9, .9, .9), 7)
    shard_pane(m, (-.22, .34, .90), (-.16, .24, 1.08), (.16, .24, 1.08), (.22, .34, .90), 5, .8, (.25, .30, .31), .6)
    m.cyl(.09, .18, (0, -1.40, .24), axis="y", mat="steel", color=(.35, .35, .35), seg=10)
    m.cyl(.07, .01, (0, -1.50, .24), axis="y", mat="concrete", color=(.02, .02, .02), seg=10)
    for i in range(3):
        m.tube([(-.38, .4, .30), (-.55 - .05 * i, .45 + i * .1, .25), (-.60, .5 + i * .15, .02)], .010, "rubber", (.9, .9, .9), 4)
    m.sheet(.7, .6, (.0, -.95, .46), (8, 4, 0), "organic", (.75, .8, .5), n=3, wave=.06, thick=.015)
    bash(m, (.4, 1.0, .55), (.5, .5, .4), (-.10, -.14, .03))
    m.crush(.014, 3)
    pose(m, (3, -17, 0), .03)
    return m


def neon_motel():
    m = Model("neon_motel")
    B, C = rgb("#2f6f78"), rgb("#c9b48a")
    dead = lambda c: dict(mat="plastic", color=c, gloss=.35)
    with m.push((0, 0, .06), (-13, 6, 0)):
        # sign box: deco slab with a stepped crown, half its skin gone
        m.box((1.78, .22, .72), (0, 0, .52), mat="paint", color=B, bevel=.02, cuts=2, dent=.025)
        m.box((1.86, .26, .06), (0, 0, .14), mat="paint", color=C, bevel=.01, cuts=1, dent=.01)
        m.box((1.86, .26, .06), (0, 0, .90), mat="paint", color=C, bevel=.01, cuts=1, dent=.015)
        m.prism([(-.10, .93), (.76, .93), (.76, 1.50), (.62, 1.72), (.36, 1.80), (.10, 1.72), (-.10, 1.50)], .20, (0, 0, 0), (90, 0, 0), "paint", rgb("#b0566a"), bevel=.018)
        # MOTEL in bent glass tube; two letters are gone, one still flickers
        r, y = .017, .150
        def seg(pts, x, col, lit=False):
            q = [(-(x + a * .24), y, .30 + b * .44) for a, b in pts]
            if lit:
                m.tube(q, r, "plastic", (1, .30, .42), 5, False, emit=.55)
            else:
                m.tube(q, r, seg=5, smooth_path=False, **dead(col))
        pk = (.86, .58, .62)
        x0 = -.80
        seg([(0, 0), (0, 1), (.5, .45), (1, 1), (1, 0)], x0, pk)
        m.torus(.13, r, (-(x0 + .34 + .13), y, .52), (90, 0, 0), seg=14, tseg=5, squash=1, mat="plastic", color=(1, .30, .42), emit=.55)
        seg([(0, 1), (1, 1)], x0 + .68, pk)
        seg([(.5, 1), (.5, .35)], x0 + .68, pk)                         # snapped T
        seg([(1, 1), (0, 1), (0, 0), (1, 0)], x0 + 1.02, pk)
        seg([(0, .5), (.8, .5)], x0 + 1.02, pk)
        seg([(0, 1), (0, 0), (.4, 0)], x0 + 1.36, pk)
        # palm tree tube art on the crown
        gr, br = (.55, .78, .62), (.85, .70, .48)
        m.tube([(.40, .125, 1.0), (.36, .125, 1.2), (.30, .125, 1.42)], .016, seg=5, **dead(br))
        for dx, dz in ((-.24, -.06), (-.20, .12), (.0, .20), (.22, .10), (.25, -.08)):
            m.tube([(.30, .125, 1.42), (.30 + dx * .6, .125, 1.46 + dz * .8), (.30 + dx, .125, 1.40 + dz * .55)], .014, seg=4, **dead(gr))
        # empty bulb sockets along the edge, a few survivors
        for i in range(12):
            m.cyl(.022, .03, (-.82 + i * .149, .135, .90), axis="y", mat="steel", color=(.3, .3, .3), seg=6)
            if i % 4 == 1:
                m.ball(.026, (-.82 + i * .149, .165, .90), mat="plastic", color=(.85, .76, .55), sub=1, gloss=.5)
        # torn side showing the frame and transformer
        m.box((.34, .235, .40), (.70, -.0, .50), mat="concrete", color=(.04, .04, .04), smooth=False)
        m.box((.16, .10, .14), (.70, .10, .42), mat="steel", color=(.45, .43, .40), smooth=False)
        for x in (-.55, .45):   # stumps of the pylons
            m.box((.10, .10, .95), (x, -.17, .10), mat="rust", color=RUST, smooth=False)
        for i in range(3):
            m.tube([(.62 + i * .06, .12, .42), (.66 + i * .08, .26, .25), (.70 + i * .1, .36, -.02 + .02 * i)], .008, "rubber", (.9, .9, .9), 3)
    m.sheet(.42, .34, (.95, .48, .05), (5, 12, 25), "paint", B, n=3, wave=.05, thick=.01)
    for i in range(4):
        m.tube([(-.6 + i * .3, .42 + (i % 2) * .12, .02), (-.5 + i * .3, .50, .025)], .014, seg=5, **dead(pk))
    pose(m, (0, 0, 0), .02)
    return m


# Washington DC
def ballot_box():
    m = Model("ballot_box")
    B = rgb("#2f4a78")
    g = m.rng
    w, d, h = .46, .38, .50
    with m.push((-.14, 0, 0), (0, 0, 8)):
        for s in (-1, 1):
            m.box((.014, d, h), (s * w / 2, 0, h / 2), mat="paint", color=B, cuts=1, dent=.015)
            m.box((w, .014, h), (0, s * d / 2, h / 2), mat="paint", color=B, cuts=1, dent=.02)
        m.box((w, d, .015), (0, 0, .01), mat="paint", color=B, smooth=False)
        m.box((w - .03, d - .03, .02), (0, 0, h * .84), mat="plaster", color=(.80, .78, .70), smooth=False)
        # lid forced open, slot in it, broken padlock
        with m.push((0, -d / 2, h), (58, 0, 4)):
            m.box((w + .03, d + .03, .03), (0, d / 2, 0), mat="paint", color=[c * 1.15 for c in B], bevel=.006, cuts=0)
            m.box((.24, .035, .034), (0, d / 2, .0), mat="concrete", color=(.02, .02, .02), smooth=False)
        m.box((.28, .006, .20), (0, d / 2 + .012, .27), mat="paint", color=(.80, .78, .70), smooth=False)
        # tick box emblem
        for a, b, c, e in ((-.05, 0, .012, .10), (.05, 0, .012, .10), (0, -.05, .112, .012), (0, .05, .112, .012)):
            m.box((c, .006, e), (a, d / 2 + .018, .27 + b), mat="paint", color=B, smooth=False)
        m.beam((.030, d / 2 + .02, .27), (.005, d / 2 + .02, .238), .006, .018, "paint", rgb("#a8332a"), smooth=False)
        m.beam((.005, d / 2 + .02, .238), (-.05, d / 2 + .02, .315), .006, .018, "paint", rgb("#a8332a"), smooth=False)
        m.box((.05, .025, .045), (.05, d / 2 + .02, .43), (0, 24, 0), "steel", rgb("#b59a5a"), smooth=False)
        paper(m, 9, (-.13, -.08, h * .88), (.13, .10, h * 1.0), .17, 24)
    # archive box burst beside it
    with m.push((.30, -.02, 0), (0, 0, -14)):
        C = ("cardboard", (1.0, .92, .84))
        for s in (-1, 1):
            m.box((.012, .36, .26), (s * .15, 0, .13), (0, s * 5, 0), *C, smooth=False)
        m.box((.30, .012, .26), (0, -.18, .13), (0, 0, 0), *C, smooth=False)
        m.box((.30, .012, .26), (0, .21, .05), (-64, 0, 0), *C, smooth=False)
        for i in range(7):
            m.box((.25, .010, .22), (0, -.14 + i * .045, .13), (g.uniform(-8, 22), g.uniform(-4, 4), 0), "cardboard", g.choice([(1.1, 1.0, .75), rgb("#a9b59a"), (1, .85, .65)]), smooth=False)
    paper(m, 20, (-.5, .16, .008), (.5, .62, .05), .17, 9)
    pose(m)
    return m


def podium():
    m = Model("podium")
    B, W, G = rgb("#2b3f63"), ("wood", (.55, .36, .24)), ("steel", rgb("#c0a058"))
    # body: flared lectern
    st = [(.0, .34, .28), (.10, .34, .28), (.12, .28, .22), (.95, .33, .25), (1.02, .40, .31)]
    P = [[Vector((x * a, y * b, z)) for x, y in ((-1, -1), (-1, 1), (1, 1), (1, -1), (-1, -1))] for z, a, b in st]
    shell(m, P, lambda i, j: (None if (i, j) == (2, 3) else W if i != 2 else ("paint", B)), lambda i, j: ("wood", (.35, .28, .22)), .02, smooth=False)
    with m.push((0, 0, 1.05), (17, 0, 0)):
        m.box((.84, .64, .035), mat="wood", color=(.60, .38, .25), bevel=.008)
        m.box((.80, .02, .03), (0, -.29, .03), mat="wood", color=(.5, .32, .2), smooth=False)
    m.box((.80, .012, .035), (0, .315, 1.0), mat=G[0], color=G[1], smooth=False)
    # round seal with a star, chipped
    with m.push((0, .262, .60), (-3, 0, 0)):
        m.cyl(.20, .025, axis="y", mat=G[0], color=G[1], seg=16)
        m.cyl(.165, .012, (0, .012, 0), axis="y", mat="paint", color=rgb("#34507c"), seg=16)
        star = [(.13 * math.sin(R(i * 36)) * (1 if i % 2 == 0 else .42), .13 * math.cos(R(i * 36)) * (1 if i % 2 == 0 else .42)) for i in range(10)]
        m.prism(star, .012, (0, .022, 0), (90, 0, 0), "paint", (.84, .82, .74))
    for x in (-.24, .24):
        m.box((.022, .012, .78), (x * 1.05, .254, .54), (-2, 0, 0), *G, smooth=False)
    # five microphones, bent all ways
    for x, tx, tz, c in ((-.18, -.30, 1.50, rgb("#a8332a")), (-.06, -.04, 1.56, (.12, .12, .12)), (.05, .16, 1.46, rgb("#2f6f78")), (.17, .38, 1.22, rgb("#c9a227")), (.26, .30, 1.44, (.12, .12, .12))):
        a, b = Vector((x, -.16, 1.04)), Vector((tx, -.30, tz))
        q = a.lerp(b, .55) + Vector((0, .05, .08))
        m.tube([a, q, b], .008, "steel", (.35, .35, .35), 4)
        with m.push(b, (58, (tx - x) * 60, 0)):
            m.cyl(.022, .06, (0, 0, .0), mat="plastic", color=c, seg=7)
            m.ball((.032, .032, .042), (0, 0, .055), mat="rubber", color=(1.1, 1.1, 1.1), sub=1)
    paper(m, 4, (-.15, -.05, 1.09), (.15, .1, 1.12), .2, 10)
    paper(m, 5, (-.6, .3, .01), (.6, .6, .02), .2, 6)
    m.tube([(.33, -.1, .5), (.45, .0, .25), (.50, .2, .02), (.7, .35, .015)], .01, "rubber", (.9, .9, .9), 4)
    bash(m, (-.3, .25, .85), (.2, .2, .25), (.05, -.05, 0))
    pose(m, (-7, 9, 0), .015)
    return m


def eagle_ornament():
    m = Model("eagle_ornament")
    G, S = ("steel", rgb("#d8ac50")), ("concrete", (.82, .80, .74))
    # broken capital it stood on
    with m.push((-.10, -.25, 0), (0, 0, 12)):
        m.box((.72, .60, .16), (0, 0, .08), (0, 0, 0), *S, bevel=.02, cuts=1, dent=.02)
        m.box((.56, .46, .12), (0, 0, .21), (0, 0, 0), *S, bevel=.025)
        m.rock((.14, .11, .09), (.48, .22, .07), color=S[1])
        m.rock((.09, .10, .07), (.52, -.12, .05), color=S[1])
    # gilded eagle, keeled over against the plinth
    with m.push((.02, .0, .40), (-26, 30, 14)):
        m.lathe([(0, -.24), (.09, -.20), (.155, -.06), (.17, .10), (.14, .26), (.09, .36)], (0, 0, .10), (-6, 0, 0), *G, 11, cap=False, dent=.015, dent_scale=6)
        m.lathe([(.13, 0), (.105, .10), (.085, .18), (.05, .24), (0, .26)], (0, .05, .32), (-16, 0, 0), *G, 10, cap=False)
        m.ball((.066, .105, .066), (0, .145, .545), (8, 0, 0), G[0], (.92, .88, .76), 1)
        m.tube([(0, .20, .55), (0, .30, .55), (0, .355, .515), (0, .35, .45)], [.046, .042, .030, .004], "paint", rgb("#d0a030"), 6)
        m.box((.15, .10, .018), (0, .17, .598), (12, 0, 0), G[0], (.80, .75, .6), smooth=False)
        for s in (-1, 1):
            m.ball(.012, (s * .055, .20, .56), mat="concrete", color=(.03, .03, .03), sub=0)
            m.tube([(s * .08, .02, -.10), (s * .10, .08, -.26), (s * .10, .16, -.30)], [.055, .03, .02], *G, 5)
        # wings: rows of blade feathers; the left one is broken short
        for s, n, k in ((1, 9, 1.0), (-1, 9, .52)):
            with m.push((s * .13, -.04, .26), (0, 0, s * -14)):
                m.tube([(0, 0, 0), (s * .26, -.02, .18), (s * .52 * k, -.05, .22 * k + .10)], [.055, .045, .02], *G, 6)
                for i in range(n):
                    u = i / (n - 1)
                    if k < 1 and u > .55:
                        continue
                    L = lerp(.34, .56, u) * (1 if k == 1 else m.rng.uniform(.6, 1))
                    r = Vector((s * (.03 + .48 * u), -.02 - .02 * u, .04 + .22 * u))
                    m.prism([(-.036, 0), (.036, 0), (.030, -L * .85), (0, -L), (-.030, -L * .85)], .014, r, (90, 0, s * (6 - 3 * u)) if u < .01 else (90 - 4, -s * lerp(4, 46, u), 0), *G)
                for i in range(5):
                    if k < 1 and i > 2:
                        continue
                    u = i / 4
                    m.prism([(-.045, 0), (.045, 0), (.035, -.17), (0, -.21), (-.035, -.17)], .02, (s * (.05 + .40 * u), .015, .08 + .20 * u), (86, -s * lerp(4, 40, u), 0), G[0], [c * .85 for c in G[1]])
        for i in range(5):   # tail fan
            m.prism([(-.035, 0), (.035, 0), (.045, -.26), (0, -.30), (-.045, -.26)], .014, (0, -.10, -.10), (104, 0, 0) if i == 2 else (104, (i - 2) * 13, 0), *G)
    # the snapped wing tip on the ground
    with m.push((-.50, .40, .03), (4, -5, 40)):
        for i in range(4):
            m.prism([(-.036, 0), (.036, 0), (.030, -.36), (0, -.42), (-.030, -.36)], .014, (i * .055, 0, .01 * i), (0, 0, 12 * i), *G)
    pose(m, (0, 0, 0), .0)
    return m


def security_scanner():
    m = Model("security_scanner")
    C, K = rgb("#a9aca6"), (.16, .17, .18)
    # walk-through metal detector, one post kicked in, status lamps dying
    for s in (-1, 1):
        m.box((.10, .56, 2.05), (s * .46, 0, 1.03), mat="plastic", color=C, bevel=.02, cuts=2, dent=.012)
        m.box((.105, .06, 1.7), (s * .46, .20, 1.05), mat="plastic", color=K, smooth=False)
        m.box((.22, .68, .05), (s * .46, 0, .025), mat="rubber", color=(1.1, 1.1, 1.1), bevel=.01)
        for i in range(7):
            on = (s, i) in ((1, 2), (1, 3))
            m.box((.02, .015, .10), (s * .46, .285, .42 + i * .22), mat="plastic", color=(1, .16, .08) if on else (.32, .10, .08), smooth=False, emit=.5 if on else 0)
    m.box((1.06, .58, .26), (0, 0, 2.14), mat="plastic", color=C, bevel=.03, cuts=1, dent=.012)
    m.box((.60, .02, .14), (0, .29, 2.14), mat="plastic", color=(.05, .06, .06), gloss=.4, smooth=False)
    m.box((.20, .012, .025), (-.12, .302, 2.16), mat="plastic", color=(1, .3, .1), emit=.35, smooth=False)
    for i in range(4):
        m.box((.03, .015, .03), (.14 + i * .045, .30, 2.12), mat="plastic", color=(.5, .5, .48), smooth=False)
    m.box((.86, .60, .02), (0, 0, .02), mat="rubber", color=(1.2, 1.2, 1.2), smooth=False)
    # innards ripped out of the left post
    m.box((.02, .30, .5), (-.405, -.02, 1.0), mat="concrete", color=(.03, .03, .03), smooth=False)
    m.box((.02, .20, .22), (-.392, -.02, 1.05), mat="plastic", color=rgb("#3f6a45"), smooth=False)
    for i, c in enumerate((rgb("#aa3333"), rgb("#c9a227"), rgb("#3366aa"), (.12, .12, .12))):
        m.tube([(-.39, -.08 + i * .05, .9), (-.25, -.10 + i * .08, .7), (-.28 + i * .05, .02 + i * .06, .35), (-.2 + i * .06, .1 + i * .05, .04)], .008, "plastic", c, 3)
    # side table with a tray, wand, abandoned shoes; hazard tape
    with m.push((.98, .12, 0), (0, 7, 8)):
        m.box((.62, .50, .03), (0, 0, .72), mat="steel", color=(.55, .55, .54), bevel=.005)
        for x, y in ((-.27, -.2), (.27, -.2), (-.27, .2)):
            m.box((.03, .03, .72), (x, y, .36), mat="steel", color=(.45, .45, .45), smooth=False)
        m.box((.42, .32, .015), (0, .0, .745), mat="plastic", color=(.42, .46, .50), smooth=False)
        for s in (-1, 1):
            m.box((.42, .012, .08), (0, s * .16, .78), (s * -12, 0, 0), "plastic", (.42, .46, .50), smooth=False)
            m.box((.012, .32, .08), (s * .21, 0, .78), (0, s * 12, 0), "plastic", (.42, .46, .50), smooth=False)
        m.box((.06, .26, .03), (.05, .0, .77), (0, 0, 40), "plastic", (.12, .12, .12), bevel=.008)
    for x, a in ((.10, 20), (.26, -30)):
        m.box((.09, .26, .07), (x, .46, .04), (0, 0, a), "rubber", (1, 1, 1), bevel=.025, taper=(.8, .6))
    m.tube([(-.52, .30, 1.35), (-.2, .36, .95), (.15, .34, .85), (.52, .30, 1.2)], .012, "plastic", rgb("#c9a227"), 4)
    bash(m, (-.6, .1, .9), (.35, .5, .7), (.12, -.03, 0))
    m.warp(lambda v: Vector((v.x - .05 * v.z * (v.x < .62), v.y, v.z)))
    pose(m, (3, 2, 0), .015)
    return m


def striped_barrier():
    m = Model("striped_barrier")
    O, W = rgb("#c4561f"), (.82, .80, .74)
    with m.push((0, 0, 0), (0, 0, 0)):
        for x in (-.62, .62):
            for s in (-1, 1):
                m.beam((x, s * .30, .0), (x + (.05 if x > 0 else 0), s * .03, 1.05), .06, .04, "wood", (.8, .7, .55), smooth=False)
            m.box((.05, .5, .05), (x, 0, .22), mat="wood", color=(.7, .6, .48), smooth=False)
        for z, y, r in ((.92, .06, 0), (.56, .14, 9)):
            with m.push((0, y, z), (-14, r, 0)):
                m.box((1.7, .03, .22), mat="wood", color=(.75, .68, .55), smooth=False)
                for i in range(8):
                    x = -.85 + i * .2125
                    a = .10 if i < 7 else .0
                    q = [(x, -.105), (x + .1125, -.105), (x + .1125 + a, .105), (x + a, .105)]
                    m.prism(q, .008, (0, .018, 0), (90, 0, 0), "paint", O)
                    q = [(x + .1125, -.105), (x + .2125, -.105), (min(.85, x + .2125 + a), .105), (x + .1125 + a, .105)]
                    m.prism(q, .007, (0, .018, 0), (90, 0, 0), "paint", W)
    m.cyl(.03, .10, (.55, .04, 1.08), mat="plastic", color=(.15, .15, .15), seg=8)
    m.cyl(.09, .05, (.55, .06, 1.20), axis="y", mat="plastic", color=rgb("#d0701f"), seg=12, bevel=.012, gloss=.5)
    m.box((.16, .10, .08), (.55, .04, 1.10), mat="plastic", color=rgb("#c9a227"), bevel=.01)
    m.ball((.24, .13, .09), (-.62, .28, .10), (0, 0, 8), "fabric", (.70, .64, .48), 2, dent=.03, dent_scale=5)
    m.tube([(-.8, .06, .95), (-.95, .2, .6), (-.9, .35, .1), (-.5, .5, .02), (-.1, .48, .02)], .014, "plastic", rgb("#c9a227"), 3)
    pose(m, (3, 5, 0), .015)
    return m


# Hong Kong
def fish_boxes():
    m = Model("fish_boxes")
    W = ("plaster", (1.0, .99, .95))
    g = m.rng

    def crate(loc, rot, fill=None, broken=False):
        with m.push(loc, rot):
            w, d, h, t = .52, .36, .20, .03
            m.box((w, d, t), (0, 0, t / 2), (0, 0, 0), *W, smooth=False)
            for s in (-1, 1):
                m.box((w, t, h), (0, s * (d - t) / 2, h / 2), (0, 0, 0), *W, smooth=False)
                if broken and s > 0:
                    m.prism([(-d / 2 + t, 0), (d / 2 - t, 0), (d / 2 - t, h * .4), (.03, h * .25), (-.04, h * .7), (-d / 2 + t, h)], t, (s * (w - t) / 2, 0, 0), (90, 0, 90), *W)
                else:
                    m.box((t, d - 2 * t, h), (s * (w - t) / 2, 0, h / 2), (0, 0, 0), *W, smooth=False)
                m.box((.12, .008, .035), (s * .1, d / 2, h * .72), mat="concrete", color=(.25, .25, .25), smooth=False)
            m.box((w * .7, .006, .035), (0, d / 2 + .002, h * .30), mat="paint", color=rgb("#2f5f8a"), smooth=False)
            if fill:
                m.box((w - 2 * t, d - 2 * t, .02), (0, 0, h * .55), mat=fill[0], color=fill[1], cuts=1, dent=.02, dent_scale=12)

    def fish(loc, rot, s=1.0, c=(.62, .66, .68)):
        with m.push(loc, rot, s):
            m.lathe([(0, -.13), (.018, -.10), (.034, -.03), (.036, .03), (.024, .09), (0, .125)], (0, 0, 0), (-90, 0, 0), "steel", c, 6, cap=False)
            m.prism([(0, 0), (.05, .06), (.0, .035), (-.05, .06)], .006, (0, -.12, 0), (0, 0, 180), "steel", c)
            m.ball(.007, (.028, .085, .01), mat="plastic", color=(.03, .03, .03), sub=0)
    crate((0, 0, 0), (0, 0, 4))
    crate((.02, .02, .205), (0, 1, -7), ("plaster", (.72, .80, .84)))
    crate((.50, .10, .12), (0, 52, 24), None, True)
    crate((-.42, .22, 0), (0, 0, 38), ("organic", (.6, .55, .45)))
    for i in range(3):
        fish((-.10 + i * .11, .02 + (i % 2) * .03, .34), (g.uniform(-10, 10), 0, g.uniform(60, 120)), 1.25)
    fish((.22, .42, .03), (0, 80, 30), 1.2)
    fish((-.42, .24, .15), (0, 60, 130), 1.2)
    with m.push((-.02, .0, .44), (7, -16, 20)):
        m.box((.53, .37, .035), (.06, -.06, .02), (0, 0, 0), *W, bevel=.008, cuts=0)
    for i in range(4):
        m.rock(g.uniform(.02, .045), (g.uniform(-.2, .75), g.uniform(.28, .55), .02), "plaster", (1, .99, .95), 6)
    pose(m)
    return m


def steamer_stack():
    m = Model("steamer_stack")
    B = ("wood", (1.0, .80, .52))

    def tray(loc, rot, buns=0, r=.13, lid=False):
        with m.push(loc, rot):
            m.lathe([(r, 0), (r, .06), (r - .014, .06), (r - .014, .008), (0, .008)], (0, 0, 0), mat=B[0], color=B[1], seg=11, cap=False)
            m.lathe([(r + .004, .022), (r + .004, .038)], mat="wood", color=(.6, .45, .3), seg=11, cap=False)
            if lid:
                m.lathe([(r + .003, .055), (r + .003, .075), (r * .6, .10), (0, .108)], mat=B[0], color=[c * .92 for c in B[1]], seg=14, cap=False)
                m.tube([(-.02, 0, .10), (0, 0, .125), (.02, 0, .10)], .005, "wood", (.6, .45, .3), 3, False)
            for i in range(buns):
                a = i * 2.2
                m.ball((.034, .034, .024), (.06 * math.cos(a), .06 * math.sin(a), .03), mat="plaster", color=(.95, .92, .82) if i else (.6, .66, .45), sub=1)
    tray((0, 0, 0), (0, 0, 0))
    tray((.008, .005, .062), (0, 0, 20))
    tray((-.012, .0, .126), (3, -5, 0), 3)
    tray((.24, .10, .055), (58, 0, -50), 0)
    with m.push((-.17, .15, .02), (-58, 8, 20)):
        m.lathe([(.133, .0), (.133, .02), (.08, .045), (0, .053)], mat=B[0], color=B[1], seg=11, cap=False)
        m.lathe([(0, .045), (.127, .0)], mat="wood", color=(.7, .55, .38), seg=11, cap=False)
    for x, y in ((.05, .22), (.11, .25)):
        m.ball((.034, .034, .022), (x, y, .02), mat="plaster", color=(.92, .9, .8), sub=1)
    for a in (12, 30):
        m.beam((-.02, .20 + a * .002, .008), (.18, .20 - a * .004, .012), .006, mat="wood", color=rgb("#8c3a2c"), smooth=False)
    pose(m)
    return m


def hk_neon():
    m = Model("hk_neon")
    R_, G_, Y_ = (.90, .52, .46), (.52, .80, .66), (.88, .78, .50)
    with m.push((0, 0, .05), (-9, 13, 4)):
        # vertical blade sign, torn from its wall brackets
        m.box((.62, .15, 1.90), (0, 0, .98), mat="paint", color=rgb("#6e2626"), bevel=.012, cuts=2, dent=.025)
        for s in (-1, 1):
            m.box((.035, .19, 1.94), (s * .32, 0, .98), mat="steel", color=(.5, .48, .42), cuts=1, dent=.012)
        for z in (.02, 1.95):
            m.box((.66, .19, .035), (0, 0, z), mat="steel", color=(.5, .48, .42), smooth=False)

        def glyph(strokes, zc, col, lit=(), s=.40):
            for i, st in enumerate(strokes):
                q = [(-(a - .5) * s, .105, zc + (b - .5) * s) for a, b in st]
                if i in lit:
                    m.tube(q, .013, "plastic", (1, .28, .16), 5, False, emit=.55)
                else:
                    m.tube(q, .013, "plastic", col, 5, False, gloss=.35)
        # invented characters: plausible strokes, no meaning
        glyph([[(.05, .88), (.95, .88)], [(.5, 1.05), (.5, .62)], [(.18, .62), (.82, .62)], [(.18, .42), (.82, .42), (.82, .0), (.18, .0), (.18, .42)]], 1.60, R_, (3,))
        glyph([[(.0, .58), (1, .58)], [(.5, 1.05), (.5, .0)], [(.18, .98), (.36, .70)], [(.82, .98), (.64, .70)], [(.44, .50), (.04, .10)], [(.56, .50), (.96, .10)]], 1.02, Y_, ())
        glyph([[(.12, 1.0), (.88, 1.0), (.88, .0), (.12, .0)], [(.12, .72), (.12, .0)], [(.12, .5), (.88, .5)]], .44, R_, ())
        # border tube, broken off part way
        m.tube([(-.27, .10, .10), (-.27, .10, 1.86), (.27, .10, 1.86), (.27, .10, .95)], .011, "plastic", G_, 4, False, gloss=.35)
        for z in (.55, 1.55):   # brackets
            m.tube([(-.32, -.02, z), (-.62, -.05, z + .05), (-.74, -.02, z + .02)], .022, "rust", RUST, 5, False)
            m.box((.05, .16, .16), (-.75, -.02, z + .02), (0, 10, 0), "rust", RUST, smooth=False)
        m.box((.14, .10, .20), (.10, -.12, .5), mat="steel", color=(.42, .42, .40), smooth=False)
    for i in range(3):
        m.tube([(-.30 - i * .03, .02, 1.05 + i * .2), (-.55, .15, .6), (-.62 + i * .06, .3, .02), (-.35 + i * .1, .45, .015)], .009, "rubber", (.9, .9, .9), 3)
    for i in range(4):
        m.tube([(.1 + i * .14, .42 - i * .06, .015), (.2 + i * .14, .50 - i * .05, .018)], .012, "plastic", (R_, G_, Y_)[i % 3], 4, gloss=.35)
    m.rock((.13, .11, .08), (-.60, .10, .06))
    pose(m, (0, 0, 0), .015)
    return m


def ac_unit():
    m = Model("ac_unit")
    C = rgb("#bdb9a8")
    w, d, h = .78, .52, .54
    m.box((w, d, h), (0, 0, h / 2), mat="paint", color=C, bevel=.015, cuts=2, dent=.02)
    # condenser fan with a bent guard
    m.cyl(.20, .02, (.12, d / 2 + .005, h / 2), axis="y", mat="concrete", color=(.03, .03, .03), seg=16)
    for a in range(4):
        if a != 1:
            m.box((.08, .008, .16), (.12 + .09 * math.sin(R(a * 90 + 20)), d / 2 + .02, h / 2 + .09 * math.cos(R(a * 90 + 20))), (0, a * 90 + 20, 24), "plastic", (.30, .30, .30), smooth=False)
    m.cyl(.035, .03, (.12, d / 2 + .025, h / 2), axis="y", mat="steel", color=GUN, seg=8)
    for i, r in enumerate((.07, .135, .205)):
        m.torus(r, .006, (.12, d / 2 + .045 + .01 * i, h / 2), (90 + 4 * i, 0, 0), mat="steel", color=(.62, .60, .56), seg=14, tseg=3)
    for a in range(3):
        m.box((.42, .006, .006), (.12, d / 2 + .055, h / 2), (0, a * 60, 0), "steel", (.62, .60, .56), smooth=False)
    # louvre side, fins, drip stains, pipes, bent wall frame
    for i in range(7):
        m.box((.20, .018, .012), (-.26, d / 2 + .006, .12 + i * .05), (28, 0, 0 if i != 4 else 8), "plastic", (.52, .51, .46), smooth=False)
    m.box((.014, .40, .40), (-w / 2 - .004, 0, h / 2), mat="steel", color=(.35, .34, .32), smooth=False)
    for i in range(6):
        m.box((.012, .008, .40), (-w / 2 - .012, -.18 + i * .072, h / 2), (m.rng.uniform(-6, 6), 0, 0), "steel", (.6, .6, .58), smooth=False)
    for x in (.02, .18, .30):
        m.poly([(x - .025, d / 2 + .0125, .10), (x + .03, d / 2 + .0125, .10), (x + .004, d / 2 + .0125, .005)], [[1, 0, 2]], "rust", (.9, .75, .65))
    for s in (-1, 1):
        m.beam((s * .28, -.36, -.02), (s * .28, .34, -.02), .035, mat="rust", color=RUST, smooth=False)
        m.beam((s * .28, -.34, -.02), (s * .28, .26, -.24 + (.10 if s > 0 else 0)), .03, mat="rust", color=RUST, smooth=False)
        m.beam((s * .28, -.35, -.03), (s * .28, -.35, -.30), .035, mat="rust", color=RUST, smooth=False)
    for i in range(2):
        m.tube([(.30, -.24, .15 + i * .08), (.46, -.26, .16 + i * .08), (.56, -.10, -.02), (.62, .12 + i * .1, -.24)], .018, "steel" if i else "rubber", rgb("#b5744a") if i else (1, 1, 1), 5)
    bash(m, (-.3, .2, .54), (.35, .35, .3), (.02, 0, -.09))
    pose(m, (0, 12, 0), .04)
    return m


def bamboo_bundle():
    m = Model("bamboo_bundle")
    g = m.rng
    pal = [rgb("#b59a5a"), rgb("#a3873f"), rgb("#9a8a5a"), rgb("#8c7a44")]
    k = 0
    for row, n in enumerate((5, 4, 3)):
        for i in range(n):
            y = (i - (n - 1) / 2) * .095
            L = g.uniform(1.05, 1.22)
            a = Vector((-L, y + g.uniform(-.05, .05), .05 + row * .082))
            b = Vector((L, y + g.uniform(-.10, .10), .05 + row * .082 + g.uniform(0, .03)))
            c = pal[k % 4]
            pts, rs = [], []
            for q in range(2):
                p = a.lerp(b, q)
                pts.append(p)
                rs.append(.043)
            m.tube(pts, rs, "wood", [min(1, x * 1.3) for x in c], 6, False)
            for q in range(1, 4):
                p = a.lerp(b, q / 4 + g.uniform(-.03, .03))
                m.cyl(.048, .018, p, axis="x", mat="wood", color=[x * .8 for x in c], seg=6, cap=False)
            m.cyl(.030, .012, b + Vector((.002, 0, 0)), axis="x", mat="concrete", color=(.05, .04, .03), seg=6)
            k += 1
    # poles that slid off, one split; black nylon ties; green safety netting
    m.tube([(-.95, .55, .045), (1.0, .40, .05)], .043, "wood", (.95, .82, .5), 6, False)
    m.tube([(-.7, -.42, .22), (1.25, -.60, .045)], .043, "wood", (.85, .74, .42), 6, False)
    for i in range(4):
        m.beam((1.15, -.59, .05), (1.45 + g.uniform(0, .1), -.62 + (i - 1.5) * .05, .05 + g.uniform(-.02, .10)), .014, .03, "wood", (1, .88, .6), smooth=False)
    for x in (-.62, .58):
        m.tube([(x, -.25, .02), (x, -.22, .16), (x, -.10, .28), (x, .10, .28), (x, .22, .16), (x, .25, .02)], .015, "plastic", (.07, .07, .07), 4)
        m.tube([(x, .1, .29), (x + .08, .16, .34), (x + .15, .28, .2)], .010, "plastic", (.07, .07, .07), 3)
    m.sheet(1.0, .9, (-.35, .16, .27), (-20, 4, 8), "fabric", rgb("#3f7a58"), n=4, wave=.09, thick=.012, wave_scale=3)
    for v in m.cur.bm.verts:
        v.co.z = max(0, v.co.z)
    pose(m, (0, 0, 22))
    return m


def red_taxi():
    m = Model("red_taxi")
    C, S = rgb("#a82a22"), rgb("#b9b8b0")
    c = Car(m, L=4.6, wy=(-1.38, 1.36), wr=.31, arch=.37, color=C, crown=.02,
            top=[(-2.3, .88), (-2.22, .97), (-1.4, .99), (.9, .97), (2.15, .90), (2.3, .82)],
            hw=[(-2.3, .80), (-2.15, .85), (0, .86), (1.5, .85), (2.15, .83), (2.3, .76)],
            green=[(-1.52, -1.10, "P"), (-1.18, -.94, "W"), (-.32, -.32, "P"), (-.20, -.20, "W"), (.72, .20, "P"), (.88, .32, "")],
            roof=[(-1.1, 1.46), (-.3, 1.51), (.32, 1.47)], rw=.64, seams=[-1.12, -.26, .80], hood=.90, deck=-1.54,
            panels={"roof": ("paint", S), "rail": ("paint", S), "pillar": ("paint", S), "hood": ("paint", rgb("#8c3a30")), "door2L": ("rust", (.85, .7, .6))},
            skip=("deck",), opens=((-2.2, -1.56),))
    c.bumper(True, mat="plastic", color=(.22, .22, .22), z=.45, drop=.08)
    c.bumper(False, mat="plastic", color=(.22, .22, .22), z=.45)
    c.lamps(True, z=.70, w=.28, hgt=.17, dead=(-1,))
    c.lamps(False, z=.76, w=.30, hgt=.17)
    c.grille(z=.70, w=.66, hgt=.16, bars=5)
    c.windscreen(True, whole=True)
    c.windscreen(False, .5)
    c.wheels("ok flat flat hub", steer=12, z=.29)
    # boot lid tied half open over luggage, roof lamp, licence disc
    with m.push((0, -1.52, 1.0), (152, 0, 0)):
        m.box((1.46, .68, .04), (0, .36, 0), mat="paint", color=C, bevel=.012, cuts=2, dent=.03)
    m.box((1.4, .62, .05), (0, -1.88, .46), mat="fabric", color=(.12, .12, .12), smooth=False)
    m.box((.62, .42, .26), (-.28, -1.84, .84), (8, 0, 14), "fabric", rgb("#4a5a72"), bevel=.04)
    m.box((.46, .36, .30), (.38, -1.86, .84), (0, -8, -9), "cardboard", (.95, .88, .8), cuts=1, dent=.03)
    with m.push((-.06, -.25, 1.53), (0, -7, -14)):
        m.box((.46, .17, .15), (0, 0, .07), mat="plastic", color=(.86, .84, .74), bevel=.025, taper=(.85, .7))
        for s in (-1, 1):
            m.box((.30, .012, .055), (0, s * .080, .065), mat="paint", color=C, smooth=False)
    m.cyl(.09, .02, (-.875, .25, .74), axis="x", mat="paint", color=(.80, .78, .70), seg=12)
    bash(m, (-.7, 2.3, .7), (.8, .9, .7), (.10, -.34, .03))
    bash(m, (.4, -.6, 1.5), (.7, .7, .5), (0, 0, -.16))
    bash(m, (.95, .3, .7), (.4, .7, .5), (-.15, 0, 0))
    m.crush(.028, 2.2)
    pose(m, (-1, 1.8, 0), .03)
    m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


def minibus():
    m = Model("minibus")
    C, T = rgb("#c4bb98"), rgb("#a23127")
    gr = [(-2.62, -2.56, "P"), (-2.50, -2.44, "W"), (-1.62, -1.62, "P"), (-1.52, -1.52, "W"), (-.52, -.52, "P"), (-.42, -.42, "W"), (.60, .56, "P"), (.70, .66, "W"), (1.86, 1.52, "P"), (2.02, 1.66, "")]
    c = Car(m, L=5.4, wy=(-1.55, 1.62), wr=.36, ww=.22, arch=.43, sill=.32, color=C, inset=.98, crown=.03,
            top=[(-2.7, 1.22), (1.9, 1.20), (2.4, 1.10), (2.7, .92)],
            hw=[(-2.7, .90), (-2.58, .98), (0, 1.0), (1.8, .99), (2.45, .92), (2.7, .80)],
            green=gr, roof=[(-2.6, 2.30), (-.5, 2.38), (1.66, 2.28)], rw=.90, seams=[-.47, .65, 1.70], hood=2.08, deck=-2.62,
            cabin=False, skip=("door2L",), inner=("plastic", (.20, .20, .19)),
            panels={"roof": ("paint", T), "rail": ("paint", T), "pillar": ("paint", C), "hood": ("rust", (.85, .72, .62)), "fenderL": ("paint", (.58, .57, .52))})
    for s in (-1, 1):   # waist stripe
        for y0, y1 in ((-2.5, -.6), (.75, 1.6)) if s < 0 else ((-2.5, -.6), (-.4, .55)):
            m.box((.016, y1 - y0, .09), (s * 1.0, (y0 + y1) / 2, .95), mat="paint", color=T, cuts=1, smooth=False)
    m.box((1.72, .07, .55), (0, -2.63, 1.42), mat="paint", color=C, cuts=1)
    m.box((1.72, .07, .30), (0, -2.58, 2.12), mat="paint", color=T, cuts=1)
    c.bumper(True, z=.50, hgt=.2, mat="plastic", color=(.25, .25, .25))
    c.bumper(False, z=.50, hgt=.18, mat="plastic", color=(.25, .25, .25), drop=.2)
    c.lamps(True, z=.80, x=.72, w=.24, hgt=.2, dead=(1,), mat="plastic", color=(.25, .25, .25))
    c.lamps(False, z=.95, x=.86, w=.14, hgt=.3, mat="plastic", color=(.25, .25, .25))
    c.grille(z=.80, w=.72, hgt=.14, bars=3)
    c.windscreen(True, .7, n=8)
    c.wheels("flat ok flat ok", steer=-12, z=.33, rimc=(.7, .68, .6))
    # route board, sixteen little seats reduced to eight
    with m.push((0, 1.62, 2.44), (-8, 5, 0)):
        m.box((1.05, .10, .26), (0, 0, 0), mat="plastic", color=(.82, .80, .70), bevel=.015)
        for x, w in ((-.32, .16), (-.05, .24), (.28, .20)):
            m.box((w, .02, .14), (x, .05, 0), mat="paint", color=T, smooth=False)
    m.box((1.85, 4.6, .05), (0, -.35, .52), mat="rubber", color=(1.1, 1.1, 1.1), smooth=False)
    for i in range(4):
        for x in (-.60, .12, .66):
            if (i, x) in ((1, .12), (2, -.60), (3, .12)):
                continue
            y = -2.0 + i * .82
            m.box((.46, .40, .10), (x, y, .90), (3, 0, 0), "fabric", rgb("#5a6f5e"), bevel=.03)
            m.box((.46, .09, .56), (x, y - .22, 1.20), (10, 0, 0), "fabric", rgb("#5a6f5e"), smooth=False)
    m.box((1.75, .32, .22), (0, 1.78, 1.10), mat="plastic", color=(.20, .19, .18), smooth=False)
    m.torus(.19, .016, (.42, 1.52, 1.22), (45, 0, 0), color=(.8, .8, .8), seg=12, tseg=4)
    # sliding door dropped beside the opening
    with m.push((-1.30, .05, .50), (0, 62, -6)):
        m.box((1.0, 1.10, .05), mat="paint", color=C, bevel=.015, cuts=2, dent=.04)
    bash(m, (.3, -.8, 2.4), (.9, 1.2, .9), (0, 0, -.42))
    bash(m, (.8, 2.6, .9), (.8, .9, .9), (-.10, -.34, 0))
    m.crush(.035, 1.7)
    pose(m, (1.0, -2.2, 0), .04)
    m.export_opts = dict(ao_dist=1.2, rays=16)
    return m


# ---- broken city ---------------------------------------------------------
def fallen_tree(i):
    """Dead tree with its root plate torn out (0), or snapped off above the stump and split (1)."""
    def make():
        m = Model("fallen_tree" + ("" if i == 0 else "_2"))
        if i == 0:
            rn.dead_tree(m, 7.4, .34, .22, branches=7, reach=2.2)
        else:
            C = (.44, .40, .36)
            rn.dead_tree(m, 6.2, .40, .10, branches=7, roots=False, color=C, reach=1.7)
            rn.splinters(m, (0, -3.05, .46), (.1, -1, .12), .40, 11, 1.0)
            rn.limb(m, [(.75, -2.6, .16), (1.15, -.9, .20), (1.05, .7, .13)], .17, .08, 7, C)   # a limb split off along the trunk
            rn.splinters(m, (.75, -2.6, .16), (-.1, -1, .05), .16, 6, .5)
            for k in range(5):
                m.box((.5, .10, .05), (m.rng.uniform(-1.1, 1), -3 + k * .5, .03), (0, m.rng.uniform(-5, 5), m.rng.uniform(0, 180)), "wood", rn.HEART, vary=.2, smooth=False)
        m.export_opts = dict(ao_dist=.9, rays=16)
        return m
    return make


def tree_stump():
    """Stump heaved out of the ground, roots in the air on one side."""
    m = Model("tree_stump")
    C = (.40, .35, .30)
    with m.push((0, 0, .30), (24, 9, 0)):
        m.lathe([(.56, -.12), (.46, .10), (.37, .36), (.34, .72)], mat="dirt", color=C, seg=12, dent=.05, dent_scale=2.4)
        m.cyl(.315, .03, (0, 0, .73), mat="wood", color=rn.HEART, seg=12)
        rn.splinters(m, (0, 0, .72), (0, 0, 1), .30, 13, .26)
        rn.root_plate(m, (0, 0, -.02), .82, (0, 0, -1), n=11, color=C)
    pose(m, (0, 0, 0), .10)
    m.export_opts = dict(ao_dist=.5, rays=18)
    return m


def concrete_slab(i):
    """Floor slab torn out of a building, mesh and all."""
    def make():
        m = Model("concrete_slab" + ("" if i == 0 else "_2"))
        g = m.rng
        if i == 0:
            with m.push((0, 0, .60), (15, -9, 0)):
                rn.slab(m, 2.9, 2.2, .28, .42, .32, bars=12, bar=.75, bend=.05)
            for p in ((.6, -.75, .16), (-.7, .55, .26), (.7, .6, .3)):
                rn.chunk(m, .62, p)
        else:   # two plates, still joined by their bars
            with m.push((-.62, 0, .52), (4, -23, 5)):
                rn.slab(m, 1.8, 2.1, .26, .42, .3, bars=8, bar=.6)
            with m.push((.82, .1, .46), (-6, 19, -4)):
                rn.slab(m, 1.6, 1.9, .26, .42, .3, ("wood", (.55, .46, .38)), bars=7, bar=.6)
            for k in range(5):
                m.tube([(-.35, -.7 + k * .33, .62), (.05, -.68 + k * .34, .84), (.45, -.66 + k * .34, .60)], .015, "rust", rn.IRON, 4)
            rn.chunk(m, .5, (.1, -.3, .16))
            rn.chunk(m, .42, (.0, .6, .14))
        rn.heap(m, lambda x, y: (.44 if i == 0 else .40) * (1 - (x / 1.35) ** 2 - (y / 1.05) ** 2) + rn.nz((x, y, 0), 1.6, i) * .16, -1.4, 1.4, -1.1, 1.1, .4)
        for _ in range(12):
            s = g.uniform(.10, .26)
            rn.chunk(m, s, (g.uniform(-1.3, 1.3), g.uniform(-1.1, 1.1), s * .3))
        pose(m, (0, 0, 0), .05)
        m.export_opts = dict(ao_dist=.7, rays=18, weighted=False)
        return m
    return make


def rubble_pile(i):
    """Knocked-down masonry: 0 mostly brick, 1 mostly concrete with a boiler door and pipe."""
    def make():
        m = Model("rubble_pile" + ("" if i == 0 else "_2"))
        g = m.rng
        rx, ry, hh = ((1.35, 1.15, .62), (1.55, 1.25, .75))[i]
        H = lambda x, y: hh * (1 - (x / rx) ** 2 - (y / ry) ** 2) + rn.nz((x, y, 0), 1.6, i * 5) * .22
        rn.heap(m, H, -rx, rx, -ry, ry, .34, [(("dirt", (.68, .43, .34)), 5 if i == 0 else 1), (("dirt", (.5, .45, .4)), 3), (("concrete", rn.CONC_D), 1 if i == 0 else 5)])

        def at(k=.42):
            for _ in range(20):
                x, y = g.gauss(0, k) * rx, g.gauss(0, k) * ry
                if (x / rx) ** 2 + (y / ry) ** 2 < .95:
                    return x, y, max(.04, H(x, y) + .03)
            return 0, 0, hh
        for k in range(20 if i == 0 else 34):
            s = g.uniform(.16, .5) * (1.35 if k < 4 else 1)
            b = g.random() < (.65 if i == 0 else .15)
            x, y, z = at()
            rn.chunk(m, s, (x, y, z + s * .08), None, "brick" if b else "concrete", (.92, .76, .69) if b else rn.CONC)
        rn.brick_bits(m, 46 if i == 0 else 12, at, (.22, .105, .075), (.95, .78, .70))
        if i == 0:   # a corner of wall that held together
            with m.push((-.35, .1, .66), (24, -16, 30)):
                m.box((.8, .26, .62), (0, 0, 0), mat="brick", color=(.95, .80, .73), cuts=1, dent=.05, smooth=False)
        else:
            m.cyl(.09, 1.5, (.4, -.25, .72), (8, -26, 35), "rust", RUST, 9, axis="x", cap=False)
            m.cyl(.075, 1.49, (.4, -.25, .72), (8, -26, 35), "rust", (.06, .05, .05), 9, axis="x")
            for _ in range(8):
                rn.rebar(m, at(), (g.uniform(-1, 1), g.uniform(-1, 1), 1.2), g.uniform(.4, .8), .014, .3)
        for _ in range(3):
            x, y, z = at(.3)
            a = g.uniform(0, 6)
            m.beam((x, y, z), (x + math.cos(a) * .8, y + math.sin(a) * .8, z + g.uniform(.05, .5)), .07, .12, mat="wood", color=(.45, .37, .29), smooth=False)
        pose(m, (0, 0, 0), 0)
        m.export_opts = dict(ao_dist=.5, rays=18, weighted=False)
        return m
    return make


def rebar_tangle():
    """Reinforcing cage crumpled into a ball around a few lumps of concrete."""
    m = Model("rebar_tangle")
    g = m.rng
    I = (.62, .46, .37)
    for k in range(11):
        a = TAU * k / 11 + g.uniform(-.2, .2)
        c, s = math.cos(a), math.sin(a)
        r = g.uniform(.55, .85)
        m.tube([(c * r, s * r * .8, .02), (c * r * .7, s * r * .75, .30 + g.uniform(0, .3)), (-s * .3, c * .3, g.uniform(.45, .8)), (-c * r * .8 + g.uniform(-.3, .3), -s * r * .8, g.uniform(.1, .7))],
               .013, "rust", I, 3)
    for k in range(4):
        m.torus(.42 - k * .03, .011, (g.uniform(-.12, .12), g.uniform(-.1, .1), .30 + k * .11), (g.uniform(-35, 35), g.uniform(-35, 35), 0), "rust", I, 9, 3)
    for p, s in (((-.25, .1, .22), .46), ((.36, -.18, .16), .36), ((.1, .32, .48), .26), ((.0, -.35, .1), .24)):
        rn.chunk(m, s, p)
    pose(m, (0, 0, 0), 0)
    m.export_opts = dict(ao_dist=.35, rays=16, weighted=False)
    return m


def collapsed_wall():
    """A piece of facade that came down in one go, window and all, on its own rubble."""
    m = Model("collapsed_wall")
    g = m.rng
    B = (.92, .78, .72)

    def F(p):
        e = min(2.15 - abs(p[0]), 1.55 - abs(p[1]), 3.0 - abs(p[0]) - abs(p[1]))
        return e + rn.nz(p, .9, 3) * .75 + rn.nz(p, 2.3, 8) * .4 - .12
    cols, rows = [(-2.2, -.55), (-.55, .55), (.55, 2.2)], [(-1.65, -.75), (-.75, .75), (.75, 1.65)]
    quads = [q for i, a in enumerate(cols) for j, b in enumerate(rows) if (i, j) != (1, 1) for q in rn.grid(*a, *b, .5)]
    bend = lambda p: Vector((p.x, p.y, p.z + .16 * math.cos(p.x * 1.1) + rn.nz((p.x, p.y, 0), .8, 6) * .12))
    with m.push((0, .1, .95), (17, 7, 0)):
        rn.ragged(m, quads, lambda u, v: (u, v, 0), (0, 0, 1), .30, F, ("brick", B), ("plaster", (.58, .54, .48)), ("brick", (1, .86, .8)), disp=bend)
        m.box((1.3, .22, .12), (0, -.82, .22), mat="plaster", color=rgb("#8f8878"), bevel=.02, smooth=False)
        for s in (-1, 1):   # sash frame
            m.box((.06, 1.5, .08), (s * .50, 0, .02), color=(.17, .18, .17), smooth=False)
        m.box((.05, 1.5, .06), (.03, 0, .02), (0, 0, 5), color=(.17, .18, .17), smooth=False)
        m.box((1.0, .05, .06), (0, .05, .02), (0, 0, -4), color=(.17, .18, .17), smooth=False)
        shard_pane(m, (-.47, -.73, .03), (.47, -.73, .03), (.47, .73, .03), (-.47, .73, .03), 5, .7)
    H = lambda x, y: .48 + .26 * y - .12 * x - (x / 2.3) ** 2 * .45 - (y / 1.75) ** 2 * .5 + rn.nz((x, y, 0), 1.4, 2) * .16
    rn.heap(m, H, -2.3, 2.3, -1.8, 1.8, .46)
    for _ in range(24):
        a, q = g.uniform(0, TAU), g.uniform(.72, 1)
        s = g.uniform(.14, .44)
        x, y = math.cos(a) * 2.2 * q, math.sin(a) * 1.7 * q
        b = g.random() < .6
        rn.chunk(m, s, (x, y, max(0, H(x, y)) + s * .22), None, "brick" if b else "concrete", B if b else rn.CONC)
    rn.brick_bits(m, 26, lambda: (g.gauss(0, 1.1), g.gauss(-1.1, .4), .07), (.22, .105, .075), B)
    pose(m, (0, 0, 0), 0)
    m.export_opts = dict(ao_dist=.9, rays=18, weighted=False)
    return m


def steel_girder():
    """Bent I-beams still bolted to a splice plate."""
    m = Model("steel_girder")
    A, B = (.62, .47, .38), rgb("#6b5a4c")
    rn.ibeam(m, [(-.25, -2.7, .22), (-.18, -1.4, .24), (.05, -.2, .52), (.0, .9, .42), (-.35, 2.4, .20)], .40, .24, .035, "rust", A)
    rn.ibeam(m, [(.95, -2.0, .13), (.62, -.7, .30), (.36, .5, .74), (.62, 1.9, 1.12)], .26, .17, .03, "rust", B)
    rn.ibeam(m, [(-1.15, -.6, .11), (-.5, .1, .16), (.4, .55, .13), (1.35, .8, .10)], .20, .14, .025, "rust", A)
    m.box((.05, .62, .46), (.17, .35, .55), (0, 6, 4), "steel", (.52, .47, .42), smooth=False)
    for y in (.12, .35, .58):
        for z in (.42, .66):
            m.cyl(.028, .10, (.20, y, z), axis="x", mat="rust", color=(.5, .38, .3), seg=6)
    m.sheet(.9, .7, (-.75, 1.4, .10), (8, -9, 20), "rust", (.6, .5, .42), n=4, wave=.10, thick=.015)
    pose(m, (0, 0, 0), 0)
    m.export_opts = dict(ao_dist=.6, rays=18, weighted=False)
    return m


def broken_column():
    """Two drums of a concrete column, cage showing where it sheared."""
    m = Model("broken_column")
    g = m.rng
    C = rn.CONC
    with m.push((0, -.55, .40), (90, 0, 9)):
        m.lathe([(.05, -1.0), (.37, -.95), (.40, -.80), (.40, .55), (.36, .72), (.20, .84), (.0, .80)], mat="concrete", color=C, seg=14, dent=.045, dent_scale=2.6, smooth=False)
        for k in range(9):
            a = TAU * k / 9
            for s, z in ((-1, -.95), (1, .72)):
                rn.rebar(m, (math.cos(a) * .29, math.sin(a) * .29, z), (math.cos(a) * .25, math.sin(a) * .25, s), g.uniform(.3, .6), .016, .05)
        m.torus(.30, .012, (0, 0, .98), (7, 4, 0), "rust", rn.IRON, 10, 3)
    with m.push((.12, 1.12, .37), (83, 8, -22)):
        m.lathe([(.0, -.48), (.24, -.50), (.36, -.38), (.40, -.2), (.40, .32), (.62, .42), (.62, .60), (.0, .60)], mat="concrete", color=C, seg=14, dent=.04, dent_scale=2.6, smooth=False)
    for _ in range(14):
        s = g.uniform(.10, .34)
        rn.chunk(m, s, (g.gauss(.05, .45), g.gauss(.35, .5), s * .3))
    pose(m, (0, 0, 0), .04)
    m.export_opts = dict(ao_dist=.5, rays=18, weighted=False)
    return m


def fallen_sign():
    """Overhead road sign, down with its gantry arm."""
    m = Model("fallen_sign")
    G, W = rgb("#2f5d49"), (.76, .75, .68)
    with m.push((0, .1, .52), (58, 5, 0)):
        m.box((2.6, .05, 1.5), mat="paint", color=G, cuts=3, dent=.05, dent_scale=1.3, smooth=False)
        for s in (-1, 1):
            m.box((2.48, .012, .045), (0, .045, s * .68), mat="paint", color=W, cuts=2, smooth=False)
            m.box((.045, .012, 1.36), (s * 1.22, .045, 0), mat="paint", color=W, cuts=1, smooth=False)
        m.text("CITY CENTRE", .27, .03, (.0, .05, .36), color=W)
        m.text("EXIT 9", .30, .03, (.45, .05, -.12), color=W)
        m.prism([(0, -.32), (.22, -.02), (.08, -.02), (.08, .30), (-.08, .30), (-.08, -.02), (-.22, -.02)], .03, (-.75, .05, -.18), (90, 0, 0), color=W)
        for z in (-.45, .45):
            m.box((2.7, .07, .09), (0, -.07, z), mat="steel", color=(.55, .55, .53), smooth=False)
        for x in (-.8, .8):
            m.box((.09, .08, 1.7), (x, -.14, 0), mat="steel", color=(.55, .55, .53), smooth=False)
    m.tube([(-1.75, -.75, .12), (-.4, -.62, .15), (.8, -.6, .30), (1.75, -.85, .13)], .10, "steel", (.58, .58, .55), 9)
    m.cyl(.19, .05, (-1.76, -.75, .19), axis="x", mat="rust", color=RUST, seg=10)
    bash(m, (1.2, .4, .3), (.8, .8, .9), (-.12, 0, .22))
    pose(m, (0, 0, 0), .03)
    m.export_opts = dict(ao_dist=.6, rays=16)
    return m


def crushed_container():
    """Shipping container with its back broken by something heavy."""
    m = Model("crushed_container")
    g = m.rng
    C = rgb("#33586a")
    X, L, H = 1.2, 3.0, 2.45
    n = 32
    ys = [-L + 2 * L * i / n for i in range(n + 1)]
    rib = lambda i: .055 if i % 4 in (1, 2) else 0
    zs = [.12, .7, 1.3, 1.9, H]

    def skin(i, j):
        return ("rust", (.88, .70, .58)) if noise.noise(Vector((i * .13, j * .9, 4))) + (.25 if j == 0 else 0) > .27 else ("paint", C)
    dark = lambda i, j: ("rust", (.26, .23, .21))
    torn = lambda i, j: None if 13 < i < 19 and j > 1 else skin(i, j)
    shell(m, [[Vector((-X + rib(i), y, z)) for z in zs] for i, y in enumerate(ys)], torn, dark, .025, smooth=False)
    shell(m, [[Vector((X - rib(i), y, z)) for z in zs[::-1]] for i, y in enumerate(ys)], lambda i, j: skin(i + 50, 3 - j), dark, .025, smooth=False)
    xs = [-X, -.72, -.24, .24, .72, X]
    shell(m, [[Vector((x, ys[i], H + rib(i) * .4)) for x in xs] for i in range(0, n + 1, 2)], lambda i, j: None if i in (7, 8) and j in (1, 2) else skin(i * 2, j + 7), dark, .025, smooth=False)
    ex = [-X + 2 * X * i / 12 for i in range(13)]
    shell(m, [[Vector((x, -L + rib(i), z)) for z in zs[::-1]] for i, x in enumerate(ex)], lambda i, j: skin(i + 90, 3 - j), dark, .025, smooth=False)
    m.box((2 * X, 2 * L, .08), (0, 0, .12), mat="wood", color=(.5, .43, .36), cuts=4, smooth=False)
    for sx in (-1, 1):
        for z in (.12, H):
            m.box((.12, 2 * L, .15), (sx * X, 0, z), mat="paint", color=[c * .8 for c in C], cuts=6, smooth=False)
        for sy in (-1, 1):
            m.box((.17, .17, H), (sx * (X - .02), sy * L, H / 2 + .06), mat="paint", color=[c * .8 for c in C], cuts=2, smooth=False)
    for sy in (-1, 1):
        for z in (.12, H):
            m.box((2 * X, .13, .16), (0, sy * L, z), mat="paint", color=[c * .8 for c in C], cuts=2, smooth=False)
    m.box((1.12, .06, 2.1), (.58, L + .06, 1.27), mat="paint", color=C, cuts=2, dent=.07, dent_scale=1.2)
    for o in (.35, .8):
        m.cyl(.024, 2.1, (o, L + .13, 1.27), mat="steel", color=(.7, .7, .7), seg=6, rings=3)
    # the hit: roof and sides fold in the middle, the ends rear up a little
    def fold(v):
        k = math.exp(-((v.y - .15) / .95) ** 2)
        t = max(0, v.z - .2) / H
        x = v.x * (1 + .20 * k * math.sin(math.pi * min(1, t * 1.1)))
        return Vector((x + .16 * k * t, v.y, v.z * (1 - .56 * k) + abs(v.y) * .035))
    m.warp(fold)
    m.crush(.075, 1.15)
    with m.push((-1.0, L + .75, .10), (4, -5, 28)):   # the other door, thrown clear
        m.box((1.12, 2.1, .06), mat="paint", color=C, cuts=3, dent=.05, dent_scale=1.2)
    for p, s in (((.05, .15, 1.28), 1.15), ((.4, -.25, 1.32), .6), ((-1.55, .4, .22), .6), ((1.6, -.3, .15), .45)):
        rn.chunk(m, (s, s * .85, s * .62), p, (g.uniform(-12, 12), g.uniform(-12, 12), g.uniform(0, 90)))
    for k in range(4):
        s = g.uniform(.4, .6)
        m.box((s, s, s * .8), (g.uniform(-.8, -.2), L - .5 + k * .32, .45 - k * .05), (g.uniform(-14, 14), g.uniform(-9, 9), g.uniform(0, 90)), "cardboard", (.85, .76, .66), cuts=1, dent=.06, smooth=False)
    pose(m, (0, 0, 0), .05)
    m.export_opts = dict(ao_dist=1.4, rays=16)
    return m


# ---- catalogue -----------------------------------------------------------
METAL = dict(metals=.85, polymers=.10, glass=.05)
CAR = dict(metals=.62, polymers=.18, glass=.08, circuits=.12)
# id: (builder, display name, tier, sound, mix, cities)
ITEMS = {
    "sedan_burnt": (sedan_burnt, "Burnt-out sedan", 5, "metal", CAR, []),
    "hatchback_flipped": (hatchback_flipped, "Flipped hatchback", 5, "metal", CAR, []),
    "taxi_wreck": (taxi_wreck, "Wrecked taxi", 5, "metal", CAR, []),
    "pickup_wreck": (pickup_wreck, "Rusted pickup", 5, "metal", CAR, []),
    "van_wreck": (van_wreck, "Gutted van", 5, "metal", CAR, []),
    "boat_wreck": (boat_wreck, "Holed motorboat", 5, "wood", dict(organics=.40, polymers=.25, metals=.28, glass=.04, circuits=.03), []),
    "crushed_cars": (crushed_cars, "Crushed car stack", 5, "metal", dict(metals=.78, polymers=.12, glass=.04, circuits=.06), []),
    "city_bus": (city_bus, "Collapsed city bus", 6, "metal", dict(metals=.60, polymers=.20, glass=.12, circuits=.08), []),
    "shipping_container": (shipping_container, "Rusted shipping container", 6, "metal", dict(metals=.80, organics=.14, polymers=.06), []),
    "garbage_truck": (garbage_truck, "Dead garbage truck", 6, "metal", dict(metals=.62, polymers=.16, organics=.12, glass=.04, circuits=.06), []),
    "army_tank": (army_tank, "Knocked-out tank", 6, "metal", dict(metals=.86, polymers=.04, circuits=.10), []),
    "excavator": (excavator, "Seized excavator", 6, "metal", dict(metals=.80, polymers=.08, glass=.04, circuits=.08), []),
    "helicopter_wreck": (helicopter_wreck, "Helicopter wreck", 6, "metal", dict(metals=.60, polymers=.16, glass=.08, circuits=.16), []),
    "fridge": (fridge, "Rotting fridge", 4, "metal", dict(metals=.60, polymers=.26, organics=.08, circuits=.06), []),
    "washing_machine": (washing_machine, "Washing machine", 4, "metal", dict(metals=.66, polymers=.18, glass=.06, circuits=.10), []),
    "gas_stove": (gas_stove, "Gas stove", 4, "metal", dict(metals=.86, polymers=.04, glass=.10), []),
    "sofa": (sofa, "Burst sofa", 4, "soft", dict(organics=.62, polymers=.26, metals=.12), []),
    "armchair": (armchair, "Torn armchair", 4, "soft", dict(organics=.70, polymers=.20, metals=.10), []),
    "dumpster": (dumpster, "Overflowing dumpster", 4, "metal", dict(metals=.60, polymers=.22, organics=.18), []),
    "bathtub": (bathtub, "Clawfoot bathtub", 4, "metal", dict(metals=.88, organics=.12), []),
    "vending_machine": (vending_machine, "Smashed vending machine", 4, "metal", dict(metals=.52, polymers=.20, glass=.12, circuits=.16), []),
    "motorcycle": (motorcycle, "Motorcycle wreck", 4, "metal", dict(metals=.78, polymers=.16, circuits=.06), []),
    "water_heater": (water_heater, "Burst water heater", 4, "metal", dict(metals=.82, polymers=.12, circuits=.06), []),
    "engine_block": (engine_block, "Engine on a stand", 4, "metal", dict(metals=.94, polymers=.06), []),
    "satellite_dish": (satellite_dish, "Satellite dish", 4, "metal", dict(metals=.78, polymers=.06, circuits=.16), []),
    "arcade_cabinet": (arcade_cabinet, "Arcade cabinet", 4, "wood", dict(organics=.42, polymers=.18, glass=.12, circuits=.28), []),
    "phone_booth": (phone_booth, "Phone booth", 4, "glass", dict(metals=.52, glass=.24, polymers=.10, circuits=.14), []),
    "filing_cabinet": (filing_cabinet, "Filing cabinet", 4, "metal", dict(metals=.70, organics=.30), []),
    # --- city trash ---
    "camping_tent": (camping_tent, "Soaked tent", 4, "soft", dict(polymers=.72, organics=.18, metals=.10), ["portland"]),
    "bike_share": (bike_share, "Bike-share dock", 4, "metal", dict(metals=.70, polymers=.14, circuits=.12, glass=.04), ["portland"]),
    "beer_keg": (beer_keg, "Craft beer keg", 2, "metal", dict(metals=.92, polymers=.08), ["portland"]),
    "record_crate": (record_crate, "Vinyl crate", 2, "wood", dict(organics=.48, polymers=.42, circuits=.10), ["portland"]),
    "surfboard": (surfboard, "Snapped surfboard", 3, "plastic", dict(polymers=.72, glass=.18, organics=.10), ["los_angeles"]),
    "movie_light": (movie_light, "Film set light", 4, "metal", dict(metals=.66, glass=.18, circuits=.16), ["los_angeles"]),
    "palm_heap": (palm_heap, "Palm fronds and parking boot", 3, "wood", dict(organics=.70, metals=.30), ["los_angeles"]),
    "coaster_car": (coaster_car, "Roller-coaster car", 4, "metal", dict(metals=.68, polymers=.24, organics=.08), ["los_angeles"]),
    "scooter_pile": (scooter_pile, "Scooter pile", 4, "metal", dict(metals=.56, polymers=.20, circuits=.24), ["san_francisco"]),
    "server_rack": (server_rack, "Server rack", 4, "metal", dict(metals=.46, polymers=.12, circuits=.42), ["san_francisco"]),
    "crab_pots": (crab_pots, "Crab pots", 4, "metal", dict(metals=.52, polymers=.36, organics=.12), ["san_francisco"]),
    "cable_car": (cable_car, "Broken cable car", 4, "wood", dict(organics=.50, metals=.50), ["san_francisco"]),
    "beach_lounger": (beach_lounger, "Beach lounger", 3, "plastic", dict(polymers=.58, metals=.34, organics=.08), ["miami"]),
    "flamingo_float": (flamingo_float, "Deflated flamingo", 3, "rubber", dict(polymers=1.0), ["miami"]),
    "jet_ski": (jet_ski, "Beached jet ski", 4, "plastic", dict(polymers=.56, metals=.30, circuits=.08, glass=.06), ["miami"]),
    "neon_motel": (neon_motel, "Fallen motel sign", 4, "glass", dict(metals=.52, glass=.30, circuits=.18), ["miami"]),
    "ballot_box": (ballot_box, "Ballot box", 2, "metal", dict(metals=.40, organics=.60), ["washington_dc"]),
    "podium": (podium, "Press podium", 3, "wood", dict(organics=.66, metals=.18, circuits=.16), ["washington_dc"]),
    "eagle_ornament": (eagle_ornament, "Toppled eagle", 4, "metal", dict(metals=1.0), ["washington_dc"]),
    "security_scanner": (security_scanner, "Security scanner", 4, "plastic", dict(polymers=.40, metals=.26, circuits=.34), ["washington_dc"]),
    "striped_barrier": (striped_barrier, "Striped barrier", 3, "wood", dict(organics=.74, polymers=.18, circuits=.08), ["washington_dc"]),
    "fish_boxes": (fish_boxes, "Fish boxes", 3, "plastic", dict(polymers=.66, organics=.34), ["hong_kong"]),
    "steamer_stack": (steamer_stack, "Dim sum steamers", 2, "wood", dict(organics=1.0), ["hong_kong"]),
    "ac_unit": (ac_unit, "Air conditioner", 3, "metal", dict(metals=.64, polymers=.16, circuits=.20), ["hong_kong"]),
    "bamboo_bundle": (bamboo_bundle, "Bamboo scaffolding", 4, "wood", dict(organics=.86, polymers=.14), ["hong_kong"]),
    "hk_neon": (hk_neon, "Neon sign fragment", 4, "glass", dict(metals=.50, glass=.32, circuits=.18), ["hong_kong"]),
    "red_taxi": (red_taxi, "Red city taxi", 5, "metal", CAR, ["hong_kong"]),
    "minibus": (minibus, "Light minibus", 5, "metal", CAR, ["hong_kong"]),
    "fallen_tree": (fallen_tree(0), "Fallen tree", 6, "wood", dict(organics=1.0), []),
    "fallen_tree_2": (fallen_tree(1), "Snapped tree", 5, "wood", dict(organics=1.0), []),
    "tree_stump": (tree_stump, "Torn-out stump", 4, "wood", dict(organics=1.0), []),
    "concrete_slab": (concrete_slab(0), "Concrete slab", 4, "stone", dict(metals=.62, glass=.38), []),
    "concrete_slab_2": (concrete_slab(1), "Cracked floor slab", 4, "stone", dict(metals=.62, glass=.28, organics=.10), []),
    "rubble_pile": (rubble_pile(0), "Brick rubble", 4, "stone", dict(glass=.50, metals=.24, organics=.26), []),
    "rubble_pile_2": (rubble_pile(1), "Concrete rubble", 4, "stone", dict(glass=.42, metals=.48, organics=.10), []),
    "rebar_tangle": (rebar_tangle, "Rebar tangle", 3, "metal", dict(metals=.90, glass=.10), []),
    "collapsed_wall": (collapsed_wall, "Collapsed wall", 5, "stone", dict(glass=.52, metals=.28, organics=.20), []),
    "steel_girder": (steel_girder, "Bent steel girder", 5, "metal", dict(metals=1.0), []),
    "broken_column": (broken_column, "Broken column", 4, "stone", dict(metals=.60, glass=.40), []),
    "fallen_sign": (fallen_sign, "Fallen road sign", 4, "metal", dict(metals=.82, polymers=.18), []),
    "crushed_container": (crushed_container, "Crushed container", 6, "metal", dict(metals=.82, organics=.12, polymers=.06), []),
}


def build(want):
    cat = {}
    if os.path.exists(DATA):
        cat = {e["id"]: e for e in json.load(open(DATA))}
    over = []
    for n, (fn, name, tier, sound, mix, cities) in ITEMS.items():
        if want and not any(n == w or (w.endswith("*") and n.startswith(w[:-1])) for w in want):
            continue
        m = fn()
        co = [v.co for v in m.cur.bm.verts]
        lo, hi = [min(c[i] for c in co) for i in range(3)], [max(c[i] for c in co) for i in range(3)]
        o = Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]))
        m.warp(lambda v: v - o)
        t = m.tris()
        if t > BUDGET[tier]:
            over.append(f"{n} {t}/{BUDGET[tier]}")
        m.export(f"{OUT}/{n}.glb", **{"rays": 16, "ao_dist": max(b - a for a, b in zip(lo, hi)) * .25, **getattr(m, "export_opts", {})})
        assert abs(sum(mix.values()) - 1) < 1e-6, n
        cat[n] = dict(id=n, name=name, tier=tier, sound=sound, mix=mix, cities=cities,
                      dims=[round(hi[0] - lo[0], 3), round(hi[2] - lo[2], 3), round(hi[1] - lo[1], 3)])
    os.makedirs(os.path.dirname(DATA), exist_ok=True)
    with open(DATA, "w") as f:
        f.write("[\n" + ",\n".join("  " + json.dumps(cat[n]) for n in ITEMS if n in cat) + "\n]\n")
    print("OVER BUDGET: " + ", ".join(over) if over else "all within budget")


if __name__ == "__main__":
    build(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])

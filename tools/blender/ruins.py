"""Destruction kit and generic ruin dressing, shared by every city.

The first half is a toolbox on top of kit.py: anything broken is a sheet or solid cut by a scalar field F(p),
which is positive where material survives. ruined_block() builds a whole wrecked building that way.
The second half builds game/assets/models/ruins/*.glb. These props may reach a little below z = 0 so that
they never hover on uneven ground.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *

CONC, CONC_D, RAW = (.70, .68, .64), (.50, .49, .46), (.80, .76, .70)
ASPH, IRON, CHAR = (.62, .62, .63), (.52, .40, .33), (.07, .065, .06)
DEADWOOD, HEART = (.40, .35, .30), (.80, .66, .48)


# ---- toolbox -------------------------------------------------------------
def nz(p, s, o=0.0):
    return noise.noise(Vector((p[0] * s + o, p[1] * s - o * 1.7, p[2] * s + o * .6)))


def smooth01(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def lerp3(a, b, t):
    return Vector(a).lerp(Vector(b), t)


def grid(x0, x1, y0, y1, step):
    nx, ny = max(1, round((x1 - x0) / step)), max(1, round((y1 - y0) / step))
    X = [x0 + (x1 - x0) * i / nx for i in range(nx + 1)]
    Y = [y0 + (y1 - y0) * i / ny for i in range(ny + 1)]
    return [(a, c, b, d) for a, b in zip(X, X[1:]) for c, d in zip(Y, Y[1:])]


def ragged(m, quads, at, nrm, thick, F, out, back, rim, inner=None, disp=None, border=lambda u, v: True, anchor=None):
    """Broken sheet. quads: [(u0, v0, u1, v1)] in sheet space; at(u, v) -> point on the outer face; nrm: its normal.

    out / back / rim: (layer, colour). inner(u, v) remaps coordinates on the back face (mitred corners).
    border(u, v) -> False leaves the rim out there. Islands go: only pieces with an anchor(u, v) point stay
    (default: only the biggest piece). Returns the broken edges: [(midpoint, outward direction)].
    """
    nrm = Vector(nrm).normalized()
    inner, disp = inner or (lambda u, v: (u, v)), disp or (lambda p: p)
    fc, faces, edges, cut = {}, [], {}, set()
    key = lambda q: (round(q[0], 4), round(q[1], 4))

    def f(u, v):
        k = (round(u, 4), round(v, 4))
        if k not in fc:
            fc[k] = F(at(u, v))
        return fc[k]
    for u0, v0, u1, v1 in quads:
        c = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
        fs = [f(*q) for q in c]
        if max(fs) <= 0:
            continue
        pl = []
        for i in range(4):
            j = (i + 1) % 4
            if fs[i] > 0:
                pl.append(c[i])
            if (fs[i] > 0) != (fs[j] > 0):
                a, b, fa, fb = (c[i], c[j], fs[i], fs[j]) if c[i] < c[j] else (c[j], c[i], fs[j], fs[i])
                t = max(.02, min(.98, fa / (fa - fb)))
                q = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
                pl.append(q)
                cut.add((round(q[0], 4), round(q[1], 4)))
        pl = [q for i, q in enumerate(pl) if key(q) != key(pl[i - 1])]
        if len({key(q) for q in pl}) == len(pl) >= 3:
            faces.append(pl)
    if not faces:
        return []
    root = {}

    def find(k):
        while root.setdefault(k, k) != k:
            root[k] = k = root[root[k]]
        return k
    for p in faces:
        for q in p[1:]:
            root[find(key(q))] = find(key(p[0]))
    size, held = {}, set()
    for p in faces:
        r = find(key(p[0]))
        size[r] = size.get(r, 0) + 1
        if anchor and any(anchor(*q) for q in p):
            held.add(r)
    held = held if anchor else {max(size, key=size.get)}
    faces = [p for p in faces if find(key(p[0])) in held]
    if not faces:
        return []
    a, b, c = (Vector(at(*q)) for q in faces[0][:3])
    if (b - a).cross(c - a).dot(nrm) < 0:
        faces = [p[::-1] for p in faces]
    P, Q = {}, {}
    for p in faces:
        for i, q in enumerate(p):
            k = key(q)
            if k not in P:
                P[k] = disp(Vector(at(*q)))
                Q[k] = disp(Vector(at(*inner(*q))) - nrm * thick)
            e = (k, key(p[(i + 1) % len(p)]))
            edges[e] = 1

    def emit(tab, polys, look):
        ix, V, FF = {}, [], []
        for p in polys:
            g = []
            for k in p:
                if k not in ix:
                    ix[k] = len(V)
                    V.append(tab[k])
                g.append(ix[k])
            FF.append(g)
        m.poly(V, FF, look[0], look[1])
    ks = [[key(q) for q in p] for p in faces]
    emit(P, ks, out)
    if back:
        emit(Q, [k[::-1] for k in ks], back)
    V, FF, res = [], [], []
    for a, b in edges:
        if (b, a) in edges or a == b:
            continue
        broken = a in cut and b in cut
        if not broken and not border((a[0] + b[0]) / 2, (a[1] + b[1]) / 2):
            continue
        i = len(V)
        V += [P[b], P[a], Q[a], Q[b]]
        FF.append([i, i + 1, i + 2, i + 3])
        if broken:
            d = (P[b] - P[a]).cross(nrm)
            if d.length > 1e-6:
                res.append(((P[a] + P[b] + Q[a] + Q[b]) / 4, d.normalized()))
    if FF:
        m.poly(V, FF, rim[0], rim[1])
    return res


def rebar(m, p, d, L=.9, r=.016, droop=.35, seg=3):
    """Bent reinforcing bar that sticks out of broken concrete."""
    g, d = m.rng, Vector(d).normalized()
    s = Vector((g.uniform(-1, 1), g.uniform(-1, 1), g.uniform(-.6, .4))) * .3 * L
    a = Vector(p) - d * .1
    m.tube([a, a + d * L * .55 + s * .3, a + d * L + s - Vector((0, 0, droop * L))], r, "rust", IRON, seg, False)


def chunk(m, s, loc, rot=None, mat="concrete", color=CONC, j=.22, **k):
    """Blocky lump: a box with every corner knocked about. 12 triangles or so."""
    g = m.rng
    s = s if hasattr(s, "__len__") else (s, s * g.uniform(.6, 1), s * g.uniform(.4, .8))
    pts = [(x * s[0] / 2 * (1 - g.uniform(0, j * 2)), y * s[1] / 2 * (1 - g.uniform(0, j * 2)), z * s[2] / 2 * (1 - g.uniform(0, j * 2)))
           for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    return m.hull(pts, loc, rot or (g.uniform(-35, 35), g.uniform(-35, 35), g.uniform(0, 360)), mat, color, vary=k.pop("vary", .15), smooth=False, **k)


def brick_bits(m, n, at, s=(.2, .1, .08), color=(.95, .82, .76)):
    """n loose bricks; at() -> position."""
    g = m.rng
    for _ in range(n):
        m.box(s, at(), (g.uniform(-40, 40), g.uniform(-40, 40), g.uniform(0, 360)), "brick", color, vary=.2, smooth=False)


def slab(m, w, d, t=.22, step=.55, rough=.35, top=("concrete", CONC), side=("concrete", RAW), bars=6, bar=.7, bend=.0, crack=None, keep=None):
    """Irregular broken plate lying in the local XY plane, top at z = 0. crack: (angle, offset, width) splits it."""
    g = m.rng
    o = g.uniform(-90, 90)

    def F(p):
        e = min(w / 2 - abs(p[0]), d / 2 - abs(p[1]))
        c = (w + d) * .36 - abs(p[0]) - abs(p[1]) + min(w, d) * .22
        f = min(e, c * .7) + (nz(p, 1.1, o) + nz(p, 2.7, o)) * rough * 1.3 - rough * .45
        if crack:
            a = R(crack[0])
            f = min(f, abs(p[0] * math.cos(a) + p[1] * math.sin(a) - crack[1] + nz(p, 1.3, o + 7) * .5) - crack[2])
        return min(f, keep(p)) if keep else f
    dz = lambda p: Vector((p.x, p.y, p.z + nz((p.x, p.y, 0), .9, o + 3) * .07 - bend * (p.x / w * 2) ** 2))
    ed = ragged(m, grid(-w / 2, w / 2, -d / 2, d / 2, step), lambda u, v: (u, v, 0), (0, 0, 1), t, F, top, ("concrete", CONC_D), side, disp=dz)
    g.shuffle(ed)
    for p, q in ed[:bars]:
        rebar(m, p, q, bar * g.uniform(.6, 1.3))
    return ed


def heap(m, H, x0, x1, y0, y1, step=.8, looks=None, jitter=.28, skip=None):
    """Rubble surface over H(x, y) (height; <= 0 is bare ground), one random material per facet."""
    g = m.rng
    looks = looks or [(("dirt", (.66, .43, .35)), 4), (("concrete", CONC_D), 4), (("dirt", (.55, .50, .45)), 4)]
    nx, ny = max(1, round((x1 - x0) / step)), max(1, round((y1 - y0) / step))
    P = {}
    for i in range(nx + 1):
        for j in range(ny + 1):
            x, y = x0 + (x1 - x0) * i / nx, y0 + (y1 - y0) * j / ny
            h = H(x, y)
            q = jitter * step
            P[i, j] = Vector((x + g.uniform(-q, q), y + g.uniform(-q, q), h + g.uniform(-.3, .45) * q * 1.5 if h > .12 else -.12))
    bins = {}
    names = [k for k, n in looks for _ in range(n)]
    for i in range(nx):
        for j in range(ny):
            c = [P[i, j], P[i + 1, j], P[i + 1, j + 1], P[i, j + 1]]
            if max(p.z for p in c) <= 0 or (skip and skip(sum(c, Vector()) / 4)):
                continue
            for t in (([0, 1, 2], [0, 2, 3]) if g.random() < .5 else ([0, 1, 3], [1, 2, 3])):
                V, F = bins.setdefault(g.choice(names), ([], []))
                F.append([len(V), len(V) + 1, len(V) + 2])
                V += [c[a] for a in t]
    for (mt, c), (V, F) in bins.items():
        m.poly(V, F, mt, c)


def ibeam(m, pts, h=.3, w=.18, t=.03, mat="rust", color=(.62, .48, .40), up=(0, 0, 1), **k):
    """I-section girder along a (bent) path."""
    pts = [Vector(p) for p in pts]
    a, b, s = w / 2, h / 2, t / 2
    prof = [(-a, -b), (a, -b), (a, -b + t), (s, -b + t), (s, b - t), (a, b - t), (a, b), (-a, b), (-a, b - t), (-s, b - t), (-s, -b + t), (-a, -b + t)]
    V, F, n = [], [], len(prof)
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        x = d.cross(Vector(up)).normalized()
        z = x.cross(d)
        V += [p + x * q + z * r for q, r in prof]
    for i in range(len(pts) - 1):
        for j in range(n):
            q = (j + 1) % n
            F.append([i * n + j, i * n + q, (i + 1) * n + q, (i + 1) * n + j][::-1])
    e = (len(pts) - 1) * n
    for o, fl in ((0, False), (e, True)):   # caps: two flanges and the web
        for f in ([0, 1, 2, 3, 10, 11], [10, 3, 4, 9], [9, 4, 5, 6, 7, 8]):
            f = [o + i for i in f]
            F.append(f if fl else f[::-1])
    # orient by the first side quad
    c = sum(V[:n], Vector()) / n
    f = F[0]
    if (V[f[1]] - V[f[0]]).cross(V[f[2]] - V[f[0]]).dot((V[f[0]] + V[f[1]]) / 2 - c) < 0:
        F = [q[::-1] for q in F]
    m.poly(V, F, mat, color, **k)


def scorch(m, c, r, k=.85, sc=.9):
    """Burn mark: darken everything within about r of c."""
    c = Vector(c)
    rr = Vector(r if hasattr(r, "__len__") else (r, r, r))
    p = m.cur
    for v in p.bm.verts:
        q = v.co - c
        q = Vector((q.x / rr.x, q.y / rr.y, q.z / rr.z)).length
        if q > 1.6:
            continue
        s = 1 - k * max(0, min(1, (1.3 - q + .7 * noise.noise(v.co * sc)) * 1.5))
        if s < 1:
            for l in v.link_loops:
                x = l[p.col]
                l[p.col] = (x[0] * s, x[1] * s, x[2] * s, x[3])


def splinters(m, p, d, r, n=7, L=.5, color=HEART):
    """Ragged broken end of a trunk or timber."""
    g, d = m.rng, Vector(d).normalized()
    q = d.to_track_quat("Z", "Y")
    for i in range(n):
        a = TAU * i / n + g.uniform(-.3, .3)
        o = q @ Vector((math.cos(a), math.sin(a), 0)) * r * g.uniform(.25, .8)
        s = r * g.uniform(.22, .42)
        e = Vector(p) + o * 1.15 + d * L * g.uniform(.35, 1)
        b = Vector(p) + o - d * .06
        x, y = q @ Vector((s, 0, 0)), q @ Vector((0, s, 0))
        V = [b + x, b - x * .5 + y * .87, b - x * .5 - y * .87, e]
        m.poly(V, [[0, 1, 3], [1, 2, 3], [2, 0, 3]], "wood", color, vary=.18)


def limb(m, pts, r0, r1, seg=6, color=DEADWOOD, snap=True, mat="dirt"):
    n = len(pts)
    m.tube(pts, [r0 + (r1 - r0) * i / (n - 1) for i in range(n)], mat, color, seg, n > 2)
    if snap:
        splinters(m, pts[-1], Vector(pts[-1]) - Vector(pts[-2]), r1, 4 if r1 < .08 else 7, r1 * 3.2)


def root_plate(m, c, r, axis, soil=True, n=9, color=DEADWOOD):
    """Torn-out roots around c; axis points from the trunk into the roots."""
    g, d = m.rng, Vector(axis).normalized()
    q = d.to_track_quat("Z", "Y")
    if soil:
        m.ball((r * .62, r * .62, r * .26), Vector(c) + d * .06, [math.degrees(a) for a in q.to_euler()], "dirt", (.36, .28, .22), 2, dent=r * .22, dent_scale=2.2 / r, smooth=False)
    for i in range(n):
        a = TAU * i / n + g.uniform(-.25, .25)
        o = q @ Vector((math.cos(a), math.sin(a), 0))
        L = r * g.uniform(.7, 1.15)
        k = g.uniform(-.1, .35)
        pts = [Vector(c) - d * r * .22 + o * r * .12, Vector(c) + o * L * .55 + d * r * .10, Vector(c) + o * L + d * r * k + Vector((0, 0, g.uniform(-.2, .1) * r))]
        m.tube(pts, [r * .15, r * .085, r * .022], "dirt", color, 5)
        if i % 2:
            e = q @ Vector((math.cos(a + .6), math.sin(a + .6), 0))
            m.tube([pts[1], Vector(c) + e * L * .9 + d * r * g.uniform(0, .35)], [r * .06, r * .012], "dirt", color, 4)


def dead_tree(m, L=7.5, r=.36, lift=.25, seed=0, branches=8, roots=True, color=DEADWOOD, reach=2.0):
    """Fallen dead tree along +Y, root end at -Y, resting on its branches and root plate."""
    g = m.rng
    y0 = -L / 2
    path = [(0, y0, r + lift + .45 if roots else r), (.12, y0 + L * .28, r + lift * .8), (-.10, y0 + L * .58, r * .8 + lift * .5), (.16, y0 + L * .9, r * .45 + .06)]
    limb(m, path, r, r * .42, 10, color)
    if roots:
        root_plate(m, path[0], r * 3.6, (0, -1, .04), color=color)
    for i in range(branches):
        t = .34 + .58 * i / max(1, branches - 1)
        k = t * 3
        a = lerp3(path[int(min(k, 2))], path[int(min(k, 2)) + 1], k - int(min(k, 2)))
        s = 1 if i % 2 else -1
        up = [.15, .9, .4, 1.3][i % 4] * g.uniform(.8, 1.2)
        Lb = reach * g.uniform(.65, 1.1) * (1.15 - t * .5)
        br = r * (.44 - .22 * t)
        d = Vector((s * 1.0, g.uniform(.3, .9), up)).normalized()
        e1, e2 = a + d * Lb * .5, a + d * Lb + Vector((0, .15, -.12 * Lb))
        e2.z, e1.z = max(e2.z, br * .5), max(e1.z, br * .8)
        limb(m, [a, e1, e2], br, br * .45, 6, color, snap=True)
        for j in range(2):
            b = lerp3(a, e1, .8) if j else lerp3(e1, e2, .6)
            dd = (d + Vector((g.uniform(-.8, .8), g.uniform(-.2, .9), g.uniform(-.5, .8)))).normalized()
            e = b + dd * Lb * g.uniform(.35, .6)
            e.z = max(e.z, .03)
            limb(m, [b, lerp3(b, e, .5) + Vector((0, 0, .06)), e], br * .42, br * .1, 4, color, snap=False)


# ---- wrecked buildings ---------------------------------------------------
def ruined_block(m, w, d, h, nx, nd, ny, base, top, win, F, Fs=None, look=("brick", (.9, .8, .75)), inside=("plaster", (.58, .55, .50)), rim=None,
                 floor=("wood", (.55, .46, .38)), thick=.38, step=.85, slab_step=1.5, slab_t=.28, front=None, z0=0, columns=(2, 1), bars=.5, joists=.35,
                 boarded=.1, shards=.35, frames=True, slabs=None, partition=True, coarse=.9, col_look=("concrete", CONC), roof=True, sag=.5, loose=False):
    """The same block as Model.building() with everything outside the field F gone, hollow, with real floors inside.

    F(p) > 0: walls survive. Fs: the same for floors (default: F plus a ledge). front: bays (x0, z0, x1, z1) of
    the +Y shopfront. z0: walls below this height are left out (a cheap facade goes there).
    loose: floors may stand on columns alone. Returns the broken floor edges [(point, outward direction)].
    """
    g = m.rng
    ch = (h - base - top) / ny
    rim = rim or (look[0], tuple(min(1, c * 1.1) for c in look[1]))
    Fs = Fs or (lambda p: F(p) + .7 + nz(p, .55, 31) * 1.2)
    sides = [((-w / 2, d / 2), 0, w, nx), ((w / 2, -d / 2), 180, w, nx), ((w / 2, d / 2), -90, d, nd), ((-w / 2, -d / 2), 90, d, nd)]
    for si, ((ox, oy), yaw, L, n) in enumerate(sides):
        X = Vector((math.cos(R(yaw)), math.sin(R(yaw)), 0))
        N = Vector((-X.y, X.x, 0))
        O = Vector((ox, oy, 0))
        at = lambda u, v: O + X * u + Vector((0, 0, v))
        quads, opens = [], []
        cw, ww, wh = L / n, L / n * win[0], ch * win[1]
        cells = []
        for ix in range(n):
            for iy in range(ny):
                z = base + iy * ch
                if z < z0 - .01:
                    continue
                a = z + (ch - wh) * .55
                cells.append((ix * cw, z, (ix + 1) * cw, z + ch, (ix * cw + (cw - ww) / 2, a, ix * cw + (cw + ww) / 2, a + wh)))
            if top:
                cells.append((ix * cw, h - top, (ix + 1) * cw, h, None))
            if base and z0 <= 0:
                cells.append((ix * cw, 0, (ix + 1) * cw, base, front[ix] if front and si == 0 else None))
        for x0, a0, x1, a1, o in cells:
            lo = min(F(at(x0 + (x1 - x0) * i / 3, a0 + (a1 - a0) * j / 3)) for i in range(4) for j in range(4))
            fine = lo < coarse
            xs = [x0, o[0], o[2], x1] if o else [x0, x1]
            zs = [a0, o[1], o[3], a1] if o else [a0, a1]
            if o and not fine:
                quads += [(x0, a0, x1, o[1]), (x0, o[3], x1, a1), (x0, o[1], o[0], o[3]), (o[2], o[1], x1, o[3])]
            elif not fine:
                quads.append((x0, a0, x1, a1))
            else:
                for i in range(len(xs) - 1):
                    for j in range(len(zs) - 1):
                        if o and i == 1 and j == 1:
                            continue
                        if xs[i + 1] - xs[i] > 1e-3 and zs[j + 1] - zs[j] > 1e-3:
                            quads += grid(xs[i], xs[i + 1], zs[j], zs[j + 1], step)
            if o:
                opens.append((o, min(F(at(u, v)) for u in (o[0], o[2]) for v in (o[1], o[3], (o[1] + o[3]) / 2)), a0 < base - .01))
        ragged(m, quads, at, N, thick, F, look, inside, rim, inner=lambda u, v: (max(thick, min(L - thick, u)), v),
               border=lambda u, v: .01 < u < L - .01 and v > z0 + .01, anchor=lambda u, v: v < z0 + .02 or F(at(u, v)) > coarse * 1.5)
        for (x0, a0, x1, a1), f, shop in opens:
            if f < .25 or shop:
                continue
            c = at((x0 + x1) / 2, (a0 + a1) / 2)
            hw, hh = (x1 - x0) / 2, (a1 - a0) / 2
            with m.push(c, (0, 0, yaw)):
                if frames:
                    m.box((hw * 2 + .12, .14, .07), (0, .04, -hh - .02), mat=look[0], color=[q * .85 for q in look[1]], smooth=False)
                t = g.random()
                if t < boarded:
                    for i in range(3):
                        m.box((hw * 2 + .2, .05, .22), (0, .03, hh * g.uniform(-.8, .8)), (0, g.uniform(-22, 22), 0), "wood", (.62, .54, .45), vary=.2, smooth=False)
                elif frames and t < .75:
                    m.box((.05, .05, hh * 2), (0, -.17, 0), (0, g.uniform(-3, 3), 0), "steel", (.16, .16, .16), smooth=False)
                    if t < .5:
                        m.box((hw * 2, .05, .05), (0, -.17, 0), (0, g.uniform(-9, 9), 0), "steel", (.16, .16, .16), smooth=False)
                if g.random() < shards:   # teeth of glass
                    V, FF = [], []
                    for i in range(5):
                        s, q = g.choice((-1, 1)), g.uniform(-.8, .5) * hh
                        V += [(s * hw, -.19, q), (s * hw, -.19, q + hh * .5), (s * hw * g.uniform(.2, .7), -.19, q + g.uniform(0, .4) * hh)]
                        FF.append([len(V) - 3, len(V) - 2, len(V) - 1])
                    m.poly(V, FF, "plastic", (.10, .13, .14), gloss=.8, two_sided=True)
    # floors
    broken = []
    lv = slabs or [base + i * ch for i in range(ny)]
    q = thick * .55
    lv = [z for z in lv if z >= z0 - .01] + ([h - .02] if roof else [])
    for k, z in enumerate(lv):
        is_roof = roof and k == len(lv) - 1

        def dz(p):
            f = Fs(Vector((p.x, p.y, z)))
            near = max(0, 1 - f / 2.6)
            return p - Vector((0, 0, sag * near * near))
        ed = ragged(m, grid(-w / 2 + q, w / 2 - q, -d / 2 + q, d / 2 - q, slab_step), lambda u, v: (u, v, z), (0, 0, 1), slab_t, Fs,
                    ("asphalt", (.5, .5, .5)) if is_roof else floor, ("plaster", (.50, .47, .43)), ("concrete", RAW), disp=dz,
                    anchor=None if loose else lambda u, v: (abs(u) > w / 2 - q - .01 or abs(v) > d / 2 - q - .01) and F(Vector((u, v, z - .4))) > 0)
        broken += ed
        for p, o in ed:
            t = g.random()
            if t < bars:
                rebar(m, p, o, g.uniform(.6, 1.5), .022, g.uniform(.1, .6))
            elif t < bars + joists:   # joist left hanging from the broken edge
                L = g.uniform(1.0, 2.6)
                e = p + o * L * g.uniform(.3, .8) - Vector((0, 0, L * g.uniform(.3, .9)))
                m.beam(p - o * .5 - Vector((0, 0, .12)), e, .11, .2, mat="wood", color=(.42, .34, .27), smooth=False, vary=.2)
    # columns and one spine wall
    zs = ([0] if z0 <= 0 else []) + lv
    cs = .34 if w < 20 else .7
    for i in range(columns[0]):
        for j in range(columns[1]):
            x, y = (i + 1) / (columns[0] + 1) * w - w / 2, (j + 1) / (columns[1] + 1) * d - d / 2
            for a, b in zip(zs, zs[1:]):
                if Fs(Vector((x, y, b))) > .3 and (a == 0 or Fs(Vector((x, y, a))) > .3):
                    m.box((cs, cs, b - a), (x, y, (a + b) / 2 - .05), mat=col_look[0], color=col_look[1], smooth=False)
    if partition:
        y = -d * .08
        L = w - thick * 2
        qs = []
        for a, b in zip(zs, zs[1:]):
            for u0, _, u1, _ in grid(-L / 2, L / 2, 0, 1, 1.6):
                k = round((u0 + L / 2) / 1.6)
                door = k % 4 == 1
                for v0, v1 in ((a + .04, a + 2.3), (a + 2.3, b - slab_t)):
                    if not (door and v0 < a + 1):
                        qs.append((u0, v0, u1, v1))
        ragged(m, qs, lambda u, v: (u, y, v), (0, 1, 0), .14, lambda p: min(F(p), Fs(p)) - .5 + nz(p, .5, 77) * 1.6, inside, inside, rim,
               anchor=lambda u, v: any(abs(v - a - .04) < .01 for a in zs))
    return broken


def runs(m, a, b, F, size, step=1.0, min_f=.15, **k):
    """Bar from a to b (cornice, gutter) that is only there where F holds; broken into straight runs."""
    a, b = Vector(a), Vector(b)
    n = max(1, round((b - a).length / step))
    ok = [F(a.lerp(b, (i + .5) / n)) > min_f for i in range(n)] + [False]
    s = None
    for i, o in enumerate(ok):
        if o and s is None:
            s = i
        elif not o and s is not None:
            p, q = a.lerp(b, s / n), a.lerp(b, i / n)
            v = q - p
            sz = (v.length + size[0], size[1], size[2]) if abs(v.x) > abs(v.y) else (size[0] + size[1] - size[0], v.length + size[0], size[2])
            m.box(sz, (p + q) / 2, smooth=False, **k)
            s = None


def rubble_skirt(m, w, d, piles, skirt=(2.4, 1.0, 1.1), base_h=.55, brick=(.80, .68, .62), step=.85, chunks=40, bricks=30, plates=5, timbers=6, big=1.1):
    """Debris in and around a building. piles: [(x, y, rx, ry, height)]. skirt: reach beyond front, back, sides."""
    g = m.rng
    X0, X1, Y0, Y1 = -w / 2 - skirt[2], w / 2 + skirt[2], -d / 2 - skirt[1], d / 2 + skirt[0]

    def H(x, y):
        z = 0
        for px, py, rx, ry, hh in piles:
            q = ((x - px) / rx) ** 2 + ((y - py) / ry) ** 2
            z = max(z, hh * (1 - q) if q < 1 else 0)
        out = max(abs(x) - w / 2, abs(y) - d / 2)
        lap = base_h * max(0, 1 - max(0, out) / 1.6) * (1 + 1.6 * nz((x, y, 0), .35, 5)) if out > -1.5 else 0
        z = max(z, lap) * (1 + nz((x, y, 0), .55, 3) * .7) + nz((x, y, 0), 1.3, 9) * .9 * min(1, z)
        edge = min(x - X0, X1 - x, y - Y0, Y1 - y)
        return z * smooth01(edge / 2.1 + .12) if edge > .01 else 0
    heap(m, H, X0, X1, Y0, Y1, step, [(("dirt", tuple(c * k for c, k in zip(brick, (.78, .60, .54)))), 4), (("concrete", CONC_D), 4), (("dirt", (.52, .47, .42)), 4)])

    def spot(near=.75):
        for _ in range(30):
            if piles and g.random() < near:
                px, py, rx, ry, hh = g.choice(piles)
                x, y = px + g.gauss(0, .45) * rx, py + g.gauss(0, .45) * ry
            else:
                x, y = g.uniform(X0, X1), g.uniform(d / 2 - .5, Y1)
            if X0 + .5 < x < X1 - .5 and Y0 + .5 < y < Y1 - .5 and H(x, y) > .12:
                return x, y, H(x, y)
        return 0, 0, 0
    for i in range(chunks):
        x, y, z = spot()
        s = g.uniform(.25, big) * (1 if i % 5 else 1.6)
        b = i % 3 == 0
        chunk(m, s, (x, y, z + s * .1), None, "brick" if b else "concrete", brick if b else CONC)
    for _ in range(plates):
        x, y, z = spot(.95)
        with m.push((x, y, z + .45), (g.uniform(-38, 38), g.uniform(-38, 38), g.uniform(0, 360))):
            slab(m, g.uniform(1.8, 3.2), g.uniform(1.4, 2.2), .24, .8, .3, bars=4, bar=.9)
    for _ in range(timbers):
        x, y, z = spot(.9)
        a = g.uniform(0, TAU)
        L = g.uniform(1.2, 2.2)
        t = Vector((math.cos(a), math.sin(a), g.uniform(.15, .9))) * L
        m.beam(Vector((x, y, z)) - t * .35, Vector((x, y, z)) + t * .75, .13, .24, mat="wood", color=(.42, .34, .27), smooth=False, vary=.2)
    brick_bits(m, bricks, lambda: (lambda q: (q[0], q[1], q[2] + .05))(spot(.5)), (.26, .13, .1), brick)
    return H


# ---- dressing ------------------------------------------------------------
def road_slab(i):
    """Heaved road: plates of asphalt on concrete, thrown up against each other over a bank of dirt."""
    def make():
        m = Model(f"road_slab_{i}")
        g = m.rng
        A = ("asphalt", ASPH)
        S = [[(3.2, 2.4, (-.2, -.75, .42), (17, 5, 8)), (2.6, 1.9, (.3, 1.15, .36), (-21, -7, -6))],
             [(2.5, 2.3, (-.95, 0, .38), (4, -24, 12)), (2.2, 2.4, (1.05, .2, .34), (-5, 19, -9)), (1.3, 1.1, (.1, -1.2, .20), (12, 8, 40))],
             [(2.7, 2.2, (0, 0, .55), (31, -6, 20))]][i]
        r = [2.0, 2.0, 1.45][i]
        cx, cy = [(0, .15), (0, 0), (0, .35)][i]   # the bank sits under the raised edges
        heap(m, lambda x, y: .36 * (1 - ((x - cx) ** 2 * [.35, 1.1, .6][i] + (y - cy) ** 2 * [1.3, .5, 1.6][i]) / (r * .75) ** 2) + nz((x, y, 0), 1.5, i) * .12, -2.2, 2.2, -2.2, 2.2, .44,
             [(("dirt", (.45, .40, .36)), 5), (("asphalt", (.5, .5, .5)), 3), (("concrete", CONC_D), 2)])
        for w, d, p, q in S:
            with m.push(p, q):
                slab(m, w, d, .13, .5, .3, A, ("asphalt", (.45, .45, .45)), 0)
                with m.push((.05, .04, -.13)):
                    slab(m, w * .96, d * .96, .2, .55, .32, ("concrete", CONC_D), ("concrete", RAW), 6, .55)
        if i == 0:   # what is left of a lane line
            with m.push(S[0][2], S[0][3]):
                m.box((1.3, .13, .02), (-.1, .1, .028), (0, 0, 4), "paint", (.72, .60, .24), smooth=False)
        for _ in range(20):
            a, q = g.uniform(0, TAU), g.uniform(.7, 1.15) * r
            s = g.uniform(.12, .42)
            chunk(m, s, (math.cos(a) * q, math.sin(a) * q, s * .16), None, *g.choice([A, ("concrete", CONC)]))
        m.export_opts = dict(ao_dist=.9, rays=16, weighted=False)
        return m
    return make


def road_crater():
    """Sinkhole: heaved plates around a black pit. The pit is a shallow dark bowl, since the ground cannot be cut."""
    m = Model("road_crater")
    g = m.rng
    n = 26
    V, F = [], []
    prof = [(0, .05), (1.1, .05), (1.75, .05), (2.0, .34), (2.35, .52), (2.9, .30), (3.7, -.10)]
    for r, z in prof:
        for k in range(n):
            a = TAU * k / n
            w = 1 + .13 * nz((math.cos(a), math.sin(a), 0), 1.5, 4) * 2
            j = 0 if z <= .04 else g.uniform(-.07, .07)
            V.append((math.cos(a) * r * w, math.sin(a) * r * w, z + (j if z > .06 else 0)))
    # black water: a `wake` surface stays near-black in an unhealed place and takes no dust
    looks = {2: ("dirt", (.06, .05, .045)), 3: ("dirt", (.26, .22, .18)), 4: ("dirt", (.42, .37, .32)), 5: ("asphalt", (.5, .5, .5))}
    for i in range(len(prof) - 1):
        ff = []
        for k in range(n):
            q = (k + 1) % n
            f = [i * n + k, (i + 1) * n + k, (i + 1) * n + q, i * n + q]
            ff.append(f if i else f[1:3] + [0])
        m.poly(V, ff, *looks.get(i, ("dirt", (0, 0, 0))), wake=0 if i in looks else .1)
    for k in range(11):
        a = 360 * k / 11 + g.uniform(-8, 8)
        q = 2.95 + g.uniform(-.1, .2)
        w = g.uniform(1.2, 1.9)
        with m.push((math.cos(R(a)) * q, math.sin(R(a)) * q, .40), (0, g.uniform(12, 27), a)):
            slab(m, 1.55, w, .14, .5, .22, ("asphalt", ASPH), ("asphalt", (.42, .42, .42)), 0)
            with m.push((-.04, 0, -.14)):
                slab(m, 1.45, w * .94, .2, .6, .24, ("concrete", CONC_D), ("concrete", RAW), 2, .5)
    m.cyl(.24, 1.7, (-1.15, .75, .42), (0, 14, -34), "rust", (.55, .44, .36), 12, axis="x", cap=False)
    m.cyl(.20, 1.68, (-1.15, .75, .42), (0, 14, -34), "rust", (.03, .03, .03), 12, axis="x")
    for _ in range(16):
        a, q = g.uniform(0, TAU), g.uniform(1.5, 3.9)
        s = g.uniform(.14, .42)
        chunk(m, s, (math.cos(a) * q, math.sin(a) * q, .22 if q < 2.6 else .05), None, *g.choice([("asphalt", ASPH), ("concrete", CONC)]))
    m.export_opts = dict(ao_dist=1.1, rays=16, weighted=False)
    return m


def kerb_broken(i):
    def make():
        m = Model(f"kerb_broken_{i}")
        g = m.rng
        x = -1.75
        for k in range(5 if i else 4):
            L = g.uniform(.55, .95)
            y, t, u = g.uniform(-.18, .22), g.uniform(-14, 14), g.uniform(-9, 9)
            m.box((L, .32, .30), (x + L / 2, y, .13 + abs(u) * .008), (g.uniform(-16, 16), u, t), "concrete", CONC, .035, cuts=1, dent=.05, dent_scale=2.5, vary=.12, smooth=False)
            x += L + g.uniform(.05, .22)
        for _ in range(12):
            s = g.uniform(.08, .28)
            chunk(m, s, (g.uniform(-1.8, 1.8), g.gauss(0, .38), s * .2))
        m.export_opts = dict(ao_dist=.5, weighted=False)
        return m
    return make


def wall_segment(i):
    """Precast wall that lost most of itself: bare mesh, leaning."""
    def make():
        m = Model(f"wall_segment_{i}")
        g = m.rng
        w, h = (4.4, 3.0) if i == 0 else (3.4, 2.5)
        prof = (lambda x: 2.7 - 1.7 * smooth01((x + .2) / 1.9)) if i == 0 else (lambda x: 1.35 + .95 * math.cos(x * 2.3 + .7))
        hole = Vector((-.9, 0, 1.45)) if i == 0 else Vector((9, 0, 0))
        F = lambda p: min(prof(p[0]) - p[2], (Vector((p[0], 0, p[2])) - hole).length - .42) + (nz(p, 1.0, i) + nz(p, 2.8, i + 9)) * .45
        with m.push((0, 0, 0), (-5 if i == 0 else 7, 0, 0)):
            ed = ragged(m, grid(-w / 2, w / 2, -.15, h, .34), lambda u, v: (u, .13, v), (0, 1, 0), .26, F, ("concrete", CONC), ("concrete", CONC), ("concrete", RAW))
            for p, d in ed:
                if g.random() < .5:
                    rebar(m, p, d, g.uniform(.3, .95), .014, .2)
            for k in range(3):   # panel joints
                m.box((.05, .30, .7), (-w * .32 + k * w * .32, 0, .3), mat="concrete", color=CONC_D, smooth=False)
        m.box((w * .96, .75, .22), (0, 0, .06), (0, 0, 1), "concrete", CONC_D, .04, cuts=1, dent=.04, smooth=False)
        H = lambda x, y: .45 * (1 - (x - (1.3 if i == 0 else 0)) ** 2 / 2.4 - (y - .3) ** 2 / .8)
        heap(m, H, -2.2, 2.6, -1.1, 1.4, .42, [(("concrete", CONC_D), 4), (("dirt", (.5, .46, .42)), 2)])
        for _ in range(16):
            s = g.uniform(.14, .55)
            chunk(m, s, (g.gauss(1.0 if i == 0 else 0, .9), g.gauss(.35, .55), s * .22))
        m.export_opts = dict(ao_dist=1.0, rays=16, weighted=False)
        return m
    return make


def _deck(m, L, W, F, at_z=0, bars=.75, line=True):
    """Bridge deck: slab, two edge girders with walls, broken by F. Local X along the road, top at z = 0."""
    g = m.rng
    ed = ragged(m, grid(-L / 2, L / 2, -W / 2, W / 2, .8), lambda u, v: (u, v, 0), (0, 0, 1), .38, F, ("asphalt", ASPH), ("concrete", CONC_D), ("concrete", RAW))
    for p, d in ed:
        for _ in range(2):
            if g.random() < bars:
                rebar(m, p + Vector((g.uniform(-.2, .2), g.uniform(-.2, .2), 0)), d, g.uniform(.6, 1.7), .024, g.uniform(.05, .7))
    for y in (-W * .32, 0, W * .32):   # girders under the slab
        G = lambda p: F((p[0], y, 0)) + .5 + nz(p, 1.5, y) * .5
        for s in (-1, 1):
            ragged(m, grid(-L / 2, L / 2, -1.15, -.3, .8), lambda u, v, s=s: (u, y + s * .24, v), (0, s, 0), .24, G, ("concrete", CONC), None, ("concrete", RAW))
        ragged(m, grid(-L / 2, L / 2, y - .24, y + .24, .8), lambda u, v: (u, v, -1.15), (0, 0, -1), .1, G, ("concrete", CONC_D), None, ("concrete", RAW), border=lambda u, v: False)
    for s in (-1, 1):   # parapets
        y = s * (W / 2 - .02)
        P = lambda p: min(F((p[0], y * .97, 0)) + nz(p, .9, 3 * s) * 1.3, .95 + nz(p, 1.2, s) * .5 - p[2] + .05)
        ragged(m, grid(-L / 2, L / 2, -.45, .95, .7), lambda u, v: (u, y, v), (0, s, 0), .24, P, ("concrete", CONC), ("concrete", CONC), ("concrete", RAW))
    if line:
        for k in range(int(L // 3)):
            x = -L / 2 + 1.2 + k * 3
            if min(F((x - .8, 0, 0)), F((x + .8, 0, 0))) > .1:
                m.box((1.5, .14, .02), (x, 0, .008), mat="paint", color=(.72, .60, .24), smooth=False)


def overpass_standing():
    """Pier with a hammerhead and the deck still on it, snapped at +X. Road runs along X, deck top at 6.6 m."""
    m = Model("overpass_standing")
    g = m.rng
    W = 7.0
    m.cyl(.85, 4.7, (0, 0, 2.15), mat="concrete", color=CONC, seg=14, rings=5, dent=.05, dent_scale=1.2)
    m.prism([(-3.1, 5.35), (-3.1, 4.95), (-1.0, 4.2), (1.0, 4.2), (3.1, 4.95), (3.1, 5.35)], 1.5, (0, 0, 0), (90, 0, 90), "concrete", CONC, .06)
    # spalled face with the cage showing
    for k in range(6):
        a = R(-40 + k * 15)
        m.cyl(.022, 1.9, (math.cos(a) * .88, math.sin(a) * .88, 1.7), (g.uniform(-3, 3), g.uniform(-3, 3), 0), "rust", IRON, 5)
    for k in range(4):
        m.torus(.885, .014, (0, 0, 1.0 + k * .42), mat="rust", color=IRON, seg=8, tseg=3, arc=90, rot=(0, 0, -45))
    with m.push((1.2, 0, 6.6), (0, 1.5, 0)):
        L = 11.5
        F = lambda p: min(L / 2 - .9 - p[0], p[0] + L / 2 - .25) + (nz(p, .55, 2) * 1.8 + nz(p, 1.6, 8) * .9)
        _deck(m, L, W, F)
        # deck plate still hanging from its bars
    with m.push((6.6, 1.5, 4.9), (8, 74, 6)):
        slab(m, 2.0, 1.7, .3, .55, .3, ("asphalt", ASPH), ("concrete", RAW), 4, .9)
    for y in (.9, 1.5, 2.1):
        m.tube([(5.6, y, 6.35), (6.35, y, 6.25), (6.72, y, 5.75)], .024, "rust", IRON, 4)
    m.tube([(5.7, -2.9, 6.1), (6.5, -3.0, 5.0), (6.3, -2.9, 3.4), (6.6, -3.0, 2.4)], .05, "rubber", (.35, .35, .35), 5)
    H = lambda x, y: .75 * (1 - (x - .3) ** 2 / 4.2 - y * y / 5) + nz((x, y, 0), 1, 3) * .3
    heap(m, H, -2.4, 2.8, -2.8, 2.8, .6, [(("concrete", CONC_D), 5), (("dirt", (.5, .46, .42)), 3)])
    for _ in range(22):
        a, q = g.uniform(0, TAU), g.uniform(.9, 2.6)
        s = g.uniform(.2, .8)
        chunk(m, s, (math.cos(a) * q, math.sin(a) * q * 1.1, max(0, H(math.cos(a) * q, math.sin(a) * q)) + s * .12))
    m.export_opts = dict(ao_dist=3, rays=16, weighted=False)
    return m


def overpass_fallen():
    """The next span: one end on the road (-X), the other still on a snapped pier (+X)."""
    m = Model("overpass_fallen")
    g = m.rng
    a = -24.5
    with m.push((0, 0, 2.1), (0, a, 0)):
        L = 9.5
        F = lambda p: min(L / 2 - .5 - p[0], p[0] + L / 2 - .5) + (nz(p, .55, 21) * 1.5 + nz(p, 1.6, 4) * .8)
        F2 = lambda p: min(F(p), abs(p[0] + .9 + nz(p, .7, 40) * 1.4) - .16 + (.5 if abs(p[1]) > 2.6 else 0))
        _deck(m, L, 7.0, F2)
    m.cyl(.85, 2.9, (3.1, 0, 1.0), mat="concrete", color=CONC, seg=14, rings=3, dent=.06)
    for k in range(14):
        t = TAU * k / 14
        rebar(m, (3.1 + math.cos(t) * .7, math.sin(t) * .7, 2.4), (math.cos(t) * .3, math.sin(t) * .3, 1), g.uniform(.5, 1.1), .024, .1)
    H = lambda x, y: max(1.5 * (1 - (x + 3.9) ** 2 / 4.5 - y * y / 15), 1.1 * (1 - (x - 3.1) ** 2 / 4 - y * y / 7)) + nz((x, y, 0), .9, 6) * .4
    heap(m, H, -6.3, 5.4, -4.2, 4.2, .75, [(("concrete", CONC_D), 6), (("dirt", (.5, .46, .42)), 3), (("asphalt", (.5, .5, .5)), 2)])
    for _ in range(34):
        x, y = g.gauss(-4.0, 1.0) if g.random() < .7 else g.gauss(3.1, 1), g.gauss(0, 1.9)
        s = g.uniform(.25, 1.0)
        chunk(m, s, (x, y, max(0, H(x, y)) + s * .1))
    m.export_opts = dict(ao_dist=3, rays=16, weighted=False)
    return m


def lamp_toppled():
    """Highway lamp on its side, buckled in the middle, torn off its base."""
    m = Model("lamp_toppled")
    C = rgb("#59605d")
    p = [(0, -3.4, .32), (.05, -1.6, .20), (.22, .1, .46), (.62, 1.7, .22), (1.0, 3.2, .12)]
    m.tube(p, [.105, .10, .09, .08, .065], "paint", C, 8)
    with m.push((0, -3.4, .32), (84, 0, 4)):
        m.box((.44, .44, .05), (0, 0, .02), mat="rust", color=IRON, bevel=.01)
        m.cyl(.16, .5, (0, 0, -.26), color=C, seg=10)
    m.tube([p[-1], (1.05, 3.6, .2), (.8, 4.05, .30), (.3, 4.25, .22)], .045, "paint", C, 6)
    with m.push((.05, 4.3, .2), (12, 8, 96)):
        m.box((.34, .72, .13), (0, 0, 0), color=C, bevel=.03, taper=(.7, .8))
        m.box((.24, .5, .03), (0, 0, -.075), mat="plastic", color=(.12, .13, .13), gloss=.6)
    m.box((.75, .75, .5), (-.1, -4.2, .10), (7, -9, 12), "concrete", CONC, .05, cuts=1, dent=.06, smooth=False)
    for k in range(4):
        rebar(m, (-.1 + (k % 2) * .3 - .15, -4.15 + (k // 2) * .3 - .15, .33), (.1, .2, 1), .3, .016, .1)
    for i in range(3):
        m.tube([(0, -3.65, .3), (-.1 + i * .1, -3.9, .14 + i * .05), (-.3 + i * .25, -4.0, .36)], .013, "rubber", (.5, .16, .12) if i else (.3, .3, .3), 4)
    for _ in range(8):
        a = m.rng.uniform(0, TAU)
        chunk(m, m.rng.uniform(.12, .3), (math.cos(a) * .8, -4.1 + math.sin(a) * .8, .04))
    m.export_opts = dict(ao_dist=.7, rays=16)
    return m


def _signal(m, dead=(0, 1, 2)):
    """Three-lamp traffic light, hanging from its top at the origin, facing +Y."""
    m.box((.36, .30, 1.05), (0, 0, -.60), color=rgb("#3a3a30"), bevel=.03)
    m.box((.62, .03, 1.30), (0, -.10, -.60), mat="paint", color=(.10, .10, .10), bevel=.01)
    for i, c in enumerate(((.30, .05, .04), (.32, .20, .04), (.05, .22, .12))):
        z = -.27 - i * .33
        m.cyl(.115, .04, (0, .16, z), axis="y", mat="plastic", color=c, seg=12, gloss=.6)
        m.lathe([(.14, 0), (.14, .2)], (0, .15, z), (-90, 0, 180), "paint", (.12, .12, .11), 10, cap=False, arc=200)
        m.lathe([(.135, .2), (.135, 0)], (0, .15, z), (-90, 0, 180), "paint", (.06, .06, .06), 10, cap=False, arc=200)


def traffic_light():
    """Mast arm bent down over the road, its signals dangling from their cables. Pole at the origin, arm along +X."""
    m = Model("traffic_light")
    C = rgb("#5c625e")
    m.cyl(.30, .16, (0, 0, .06), mat="concrete", color=CONC, seg=10)
    m.box((.46, .46, .05), (0, 0, .15), mat="rust", color=IRON)
    m.tube([(0, 0, .1), (.03, 0, 2.4), (.14, .02, 4.6), (.20, .02, 5.7)], [.13, .12, .10, .095], "paint", C, 10)
    arm = [(.16, 0, 5.2), (1.5, .05, 5.45), (3.0, .16, 5.15), (4.1, .36, 4.35), (4.8, .52, 3.75)]
    m.tube(arm, [.085, .08, .07, .06, .05], "paint", C, 8)
    m.box((.34, .28, .55), (.05, -.2, 1.4), color=rgb("#6b6e64"), bevel=.02)
    m.tube([(1.7, .06, 5.40), (1.73, .06, 5.0), (1.70, .06, 4.62)], .014, "rubber", (.3, .3, .3), 4)
    with m.push((1.70, .06, 4.66), (4, 17, 12)):
        _signal(m)
    m.tube([(3.6, .26, 4.72), (3.66, .28, 4.1), (3.58, .3, 3.5), (3.62, .3, 3.1)], .014, "rubber", (.3, .3, .3), 4)
    m.tube([(3.6, .26, 4.72), (3.75, .28, 4.2), (3.70, .3, 3.6), (3.66, .3, 3.1)], .010, "rubber", (.45, .15, .12), 4)
    with m.push((3.62, .3, 3.14), (-14, -24, -28)):
        _signal(m)
    m.tube([(4.8, .52, 3.75), (4.95, .55, 3.3), (4.85, .6, 2.7)], .012, "rubber", (.3, .3, .3), 4)
    m.export_opts = dict(ao_dist=.8, rays=16)
    return m


def utility_pole():
    """Wooden pole leaning, crossarm askew, wires trailing to the ground."""
    m = Model("utility_pole")
    g = m.rng
    W = (.44, .36, .29)
    tip = Vector((1.55, .35, 8.4))
    P = lambda t: Vector((0, 0, -.2)).lerp(tip, t)
    m.tube([P(0), P(.5) + Vector((.06, 0, 0)), P(1)], [.19, .165, .13], "wood", W, 9)
    q = (tip - P(0)).normalized()
    for t, L, tl in ((.93, 2.5, 13), (.80, 1.9, -6)):
        c = P(t)
        with m.push(c, (0, 10 + tl, 90)):
            m.box((L, .11, .13), (0, .17, 0), mat="wood", color=W, smooth=False)
            for x in (-.46, -.22, .22, .46):
                m.lathe([(.02, 0), (.055, .05), (.03, .10), (.05, .14), (.0, .18)], (x * L, .17, .06), mat="plastic", color=(.30, .36, .33), seg=6)
    c = P(.70)
    m.cyl(.27, .95, c + Vector((.12, .42, 0)), (0, 10, 0), "steel", (.55, .56, .54), 12, bevel=.04)
    m.cyl(.05, .16, c + Vector((.24, .42, .54)), (0, 10, 0), "plastic", (.35, .28, .22), 6)
    m.box((.1, .5, .1), c + Vector((0, .2, .2)), mat="rust", color=IRON)
    top = P(.95)
    for i, (ex, ey, mid) in enumerate(((-3.6, 2.7, 1.2), (3.4, 2.9, .4), (4.3, -1.9, 1.6), (-1.6, -3.7, .9))):
        a = top + Vector((.05, (-1.05, -.5, .5, 1.05)[i], .1))
        e = Vector((ex, ey, .03))
        m.tube([a, a.lerp(e, .3) - Vector((0, 0, 1.8 + mid)), a.lerp(e, .72) + Vector((0, 0, -1.5 + .3 * mid)), e, e + Vector((g.uniform(-.8, .8), g.uniform(-.8, .8), 0))],
               .016, "rubber", (.32, .32, .32), 4)
    root = lambda x, y: .42 * (1 - (x * x + y * y) / 1.1)
    heap(m, root, -1.2, 1.2, -1.2, 1.2, .4, [(("dirt", (.42, .36, .30)), 3), (("concrete", CONC_D), 2)])
    for k in range(5):
        chunk(m, g.uniform(.2, .42), (math.cos(k * 1.3) * .7, math.sin(k * 1.3) * .7, .2))
    m.export_opts = dict(ao_dist=.9, rays=14)
    return m


def bus_shelter():
    """Burnt-out bus shelter: roof caved in, glass gone, bench charred. Open side +Y."""
    m = Model("bus_shelter")
    g = m.rng
    C = rgb("#3c4442")
    m.box((4.3, 1.9, .16), (0, 0, .03), mat="concrete", color=CONC, cuts=1, dent=.03, smooth=False)
    for x, y, a, h in ((-1.95, -.7, 0, 2.5), (1.95, -.7, 7, 2.35), (-1.95, .6, -4, 2.45), (1.95, .6, 16, 1.95), (0, -.7, 2, 2.45)):
        m.box((.10, .10, h), (x + math.sin(R(a)) * h / 2, y, h / 2 + .08), (0, a, 0), color=C, smooth=False)
    F = lambda p: 1.0 + nz(p, .8, 5) * 2.6 - max(0, abs(p[0] - .4) - 1.2) * .2
    def dz(p):
        k = smooth01((p.x + .2) / 2.2)
        return Vector((p.x + .1 * k, p.y, p.z - .55 * k + nz(p, 1.2, 8) * .16))
    ragged(m, grid(-2.2, 2.35, -.95, 1.05, .42), lambda u, v: (u, v, 2.62), (0, 0, 1), .05, F, ("rust", (.60, .48, .42)), ("rust", (.35, .30, .27)), ("rust", (.5, .4, .35)), disp=dz)
    for y in (-.75, .85):
        ibeam(m, [(-2.15, y, 2.48), (-.3, y, 2.44), (1.0, y, 2.18), (2.3, y, 1.92)], .12, .08, .02, "paint", C)
    for x0, x1 in ((-1.9, -.05), (.05, 1.9)):   # back panes, only teeth remain
        m.box((x1 - x0, .05, .08), ((x0 + x1) / 2, -.7, .42), color=C, smooth=False)
        V, FF = [], []
        for i in range(9):
            a = x0 + (x1 - x0) * i / 9
            b = a + (x1 - x0) / 9
            V += [(a, -.7, .45), (b, -.7, .45), (g.uniform(a, b), -.7, .45 + g.uniform(.1, .75))]
            FF.append([len(V) - 3, len(V) - 2, len(V) - 1])
        m.poly(V, FF, "plastic", (.12, .15, .16), gloss=.8, two_sided=True)
    for i in range(3):
        m.box((2.3 - i * .5, .12, .05), (-.55 - i * .22, -.42 + i * .15, .55 - (i == 2) * .05), (0, i * 2.5, i), "wood", (.30, .24, .19), smooth=False)
    for x in (-1.5, .25):
        m.box((.06, .42, .48), (x, -.3, .32), color=C, smooth=False)
    with m.push((-2.02, -.05, 1.35), (0, 3, 0)):   # poster case
        m.box((.12, 1.2, 1.7), (0, 0, 0), color=C, bevel=.02)
        m.box((.02, 1.0, 1.45), (-.065, 0, 0), mat="cardboard", color=(.45, .40, .34), smooth=False)
        m.box((.02, 1.0, 1.45), (.065, 0, 0), mat="cardboard", color=(.45, .40, .34), smooth=False)
    m.sheet(1.3, .9, (1.35, .55, .42), (24, -20, 30), "rust", (.5, .4, .34), n=4, wave=.12, thick=.02)
    for _ in range(14):
        a = (g.uniform(-2.1, 2.1), g.uniform(-.9, 1.1), .13)
        m.box((g.uniform(.1, .3), g.uniform(.08, .2), .02), a, (0, 0, g.uniform(0, 360)), "plastic", (.14, .17, .18), gloss=.7, smooth=False)
    scorch(m, (.9, -.2, .9), (1.9, 1.6, 2.0), .85)
    m.export_opts = dict(ao_dist=1.0, rays=16)
    return m


def sandbags():
    """Curved sandbag wall with a gap blown in it. 5 m."""
    m = Model("sandbags")
    g = m.rng
    T = rgb("#8d7f62")
    n = 9
    for lay in range(4):
        for i in range(n):
            t = (i + .5 * (lay % 2)) / n
            x = -2.4 + t * 4.9
            if (lay == 3 and (i > 4 or i == 1)) or (lay == 2 and i > 6) or (lay == 1 and i == 8 and g.random() < .7):
                continue
            y = .38 * (x / 2.4) ** 2 + g.uniform(-.04, .04)
            m.ball((.31, .20, .125), (x, y, .11 + lay * .19), (g.uniform(-6, 6), g.uniform(-7, 7), math.degrees(math.atan(.32 * x / 2.4)) + g.uniform(-7, 7)), "fabric", T, 1, dent=.035, dent_scale=4, vary=.16)
    for _ in range(7):   # fallen and burst
        a = (g.uniform(.6, 2.5), g.uniform(.6, 1.1) * g.choice((-1, 1.2)), .10)
        m.ball((.31, .21, .10), a, (g.uniform(-9, 9), 0, g.uniform(0, 360)), "fabric", T, 1, dent=.05, dent_scale=4, vary=.16)
    heap(m, lambda x, y: .17 * (1 - (x - 1.6) ** 2 / 1.2 - (y - .9) ** 2 / .5), .4, 2.9, .1, 1.8, .3, [(("sand", (.62, .55, .44)), 1)])
    m.beam((-2.7, -.5, .06), (-.4, .1, 1.05), .12, .05, mat="wood", color=(.45, .38, .30), smooth=False)
    m.export_opts = dict(ao_dist=.5, rays=16)
    return m


def barricade():
    """Street barricade: pallets, doors, sheet iron, tyres and wire, thrown together. 5 m wide."""
    m = Model("barricade")
    g = m.rng
    for x, a, t in ((-1.7, 8, -17), (-.2, -6, -11), (1.5, 5, -23)):   # pallets on edge
        with m.push((x, .1, .62), (t, g.uniform(-6, 6), a)):
            for k in range(5):
                m.box((1.3, .025, .14), (0, .06, -.52 + k * .26), (0, g.uniform(-3, 3), 0), "wood", (.55, .46, .36), vary=.25, smooth=False)
            for k in (-.58, 0, .58):
                m.box((.09, .10, 1.2), (k, 0, 0), mat="wood", color=(.48, .40, .32), smooth=False)
    with m.push((.7, -.3, 1.0), (14, 21, 6)):
        m.box((.85, .05, 2.0), mat="paint", color=rgb("#5f6b5c"), cuts=1, dent=.03, smooth=False)
        m.box((.6, .07, .7), (0, 0, .45), mat="paint", color=rgb("#515c4f"), smooth=False)
    m.sheet(1.9, 1.2, (-1.1, -.35, .72), (76, 8, -6), "rust", (.72, .56, .46), n=6, wave=.05, thick=.015, wave_scale=5)
    m.sheet(1.5, 1.0, (2.0, -.2, .55), (70, -14, 9), "rust", (.62, .5, .42), n=5, wave=.06, thick=.015, wave_scale=5)
    for x, y, z, q in ((-2.3, .6, .11, (3, 0, 0)), (-2.25, .55, .32, (-5, 6, 0)), (.55, .75, .11, (0, 3, 0)), (2.3, .5, .33, (74, 0, 25)), (1.2, .8, .3, (66, 0, -20))):
        m.torus(.23, .10, (x, y, z), q, "rubber", (.8, .8, .8), 12, 6)
    for a, b in (((-2.6, .55, .04), (-1.0, -.3, 1.75)), ((2.7, .6, .04), (.9, -.2, 1.6)), ((-.6, .9, .03), (.1, -.1, 1.7))):
        m.beam(a, b, .11, .06, mat="wood", color=(.45, .38, .30), smooth=False, vary=.15)
    pts = []
    for i in range(37):   # coil of razor wire along the top
        t = i / 36
        a = t * TAU * 6
        pts.append((-2.4 + t * 4.8, -.05 + math.cos(a) * .24, 1.42 + .2 * math.sin(t * 7) - .15 + math.sin(a) * .24))
    m.tube(pts, .011, "steel", (.6, .6, .6), 3, False)
    m.export_opts = dict(ao_dist=.8, rays=16)
    return m


def _panel(m, w, h, lines, bg, fg, bars=()):
    m.box((w, .035, h), mat="paint", color=bg, cuts=2, dent=.03, dent_scale=1.5, smooth=False)
    m.box((w - .06, .012, .035), (0, .036, h / 2 - .06), mat="paint", color=fg, smooth=False)
    m.box((w - .06, .012, .035), (0, .036, -h / 2 + .06), mat="paint", color=fg, smooth=False)
    for t, s, z in lines:
        m.text(t, s, .014, (0, .04, z), color=fg)
    for r in ((-.9, .3), (.88, -.36), (.8, .4)):
        m.cyl(.035, .012, (r[0] * w / 2, .045, r[1] * h), axis="y", mat="rust", color=IRON, seg=6)


def sign_evacuate():
    """Evacuation route board on two posts, one of them folded."""
    m = Model("sign_evacuate")
    bg, fg = rgb("#2f5a6b"), (.74, .73, .66)
    m.tube([(-.75, 0, -.1), (-.77, 0, 1.4), (-.70, .0, 2.55)], .045, "steel", (.55, .55, .53), 6)
    m.tube([(.75, 0, -.1), (.78, .05, .75), (.98, .12, 1.3), (.80, .05, 2.2)], .045, "steel", (.55, .55, .53), 6)
    with m.push((0, .07, 1.95), (-4, 8, 2)):
        _panel(m, 2.1, 1.15, (("EVACUATION", .25, .28), ("ROUTE", .25, .0)), bg, fg)
        m.prism([(.5, -.06), (.5, .06), (-.15, .06), (-.15, .17), (-.5, 0), (-.15, -.17), (-.15, -.06)], .014, (0, .04, -.30), (90, 0, 0), color=fg)
    for k in range(6):
        chunk(m, m.rng.uniform(.14, .32), (math.cos(k) * .3 + (.75 if k % 2 else -.75), math.sin(k * 2.1) * .3, .05))
    m.export_opts = dict(ao_dist=.6, rays=14)
    return m


def sign_quarantine():
    """Big board leaning against a concrete barrier."""
    m = Model("sign_quarantine")
    with m.push((0, -.42, .02), (0, 0, 3)):
        m.prism([(-.30, 0), (.30, 0), (.30, .18), (.12, .42), (.09, .84), (-.09, .84), (-.12, .42), (-.30, .18)], 2.6, (0, 0, 0), (90, 0, 90), "concrete", CONC, .02, cuts=1, dent=.03, smooth=False)
    with m.push((.05, .12, .74), (19, -7, 0)):
        _panel(m, 1.9, 1.35, (("QUARANTINE", .235, .36), ("ZONE", .30, .06), ("NO ENTRY", .20, -.28)), rgb("#a87e22"), (.09, .085, .08))
    m.box((.9, .06, .10), (.4, .62, .05), (0, 6, 25), "wood", (.5, .42, .34), smooth=False)
    m.export_opts = dict(ao_dist=.7, rays=16)
    return m


def quarantine_barrier():
    """Checkpoint fence: two mesh panels on concrete feet, one pushed over, warning boards and tape. 5 m."""
    m = Model("quarantine_barrier")
    g = m.rng
    ST = (.58, .58, .56)
    for x, rot in ((-1.35, (3, 0, 4)), (1.45, (-27, 6, -9))):
        with m.push((x, 0, .12), rot):
            for a, b in (((-1.2, 0, 0), (-1.2, 0, 2.0)), ((1.2, 0, 0), (1.2, 0, 2.0)), ((-1.2, 0, 2.0), (1.2, 0, 2.0)), ((-1.2, 0, .12), (1.2, 0, .12))):
                m.beam(a, b, .05, color=ST, smooth=False)
            for k in range(1, 16):
                X = -1.2 + k * .15
                if rot[0] < 0 and 9 < k < 13:
                    continue
                m.beam((X, 0, .12), (X + g.uniform(-.03, .03), 0, 2.0), .012, color=ST, smooth=False)
            for k in range(1, 7):
                m.beam((-1.2, 0, .12 + k * .27), (1.2, 0, .12 + k * .27), .012, color=ST, smooth=False)
    for x in (-2.55, -.05, 2.6):
        m.box((.62, .24, .20), (x, 0, .08), (0, 0, 88), "concrete", CONC, .03, smooth=False)
    with m.push((-1.35, .07, 1.35), (3, -5, 4)):
        _panel(m, 1.35, .75, (("KEEP OUT", .23, .10), ("CONTAMINATED", .13, -.17)), rgb("#8f2f24"), (.78, .75, .68))
    # striped board and torn tape
    with m.push((1.3, .75, .45), (-6, 4, -8)):
        for k in range(8):
            m.box((.27, .035, .24), (-.95 + k * .27, 0, 0), mat="paint", color=(.70, .22, .16) if k % 2 else (.74, .72, .66), smooth=False)
        for s in (-1, 1):
            m.beam((s * .8, -.02, .1), (s * .8, .30, -.47), .06, mat="wood", color=(.5, .42, .34), smooth=False)
            m.beam((s * .8, -.02, .1), (s * .8, -.34, -.47), .06, mat="wood", color=(.5, .42, .34), smooth=False)
    pts = [(-2.6, .06, 1.75), (-2.9, .3, 1.0), (-2.7, .6, .35), (-2.95, .95, .05), (-2.4, 1.3, .04)]
    for a, b in zip(pts, pts[1:]):
        m.beam(a, b, .09, .008, mat="plastic", color=(.78, .62, .14), smooth=False)
    m.export_opts = dict(ao_dist=.7, rays=14, weighted=False)
    return m


def debris_field(i):
    """Flat scatter of rubble and road crumbs, 4 to 5 m across. Cheap, meant to be repeated a lot."""
    def make():
        m = Model(f"debris_{i}")
        g = m.rng
        r = 2.1 + i * .25
        heap(m, lambda x, y: (.16 if i < 2 else .5) * (1 - (x * x + y * y * 1.5) / r / r * 1.3) + nz((x, y, 0), 1.1, i * 7) * .22, -r, r, -r, r, .5)
        for k in range(58):
            a, q = g.uniform(0, TAU), abs(g.gauss(0, .55)) * r
            s = g.uniform(.12, .45) * (1.6 if k < 4 else 1)
            chunk(m, s, (math.cos(a) * q, math.sin(a) * q * .85, s * .15 + max(0, (.08 if i < 2 else .4) * (1 - q / r))), None, *g.choice([("concrete", CONC), ("brick", (.9, .76, .7)), ("asphalt", ASPH)]))
        brick_bits(m, 16, lambda: (g.gauss(0, .5) * r, g.gauss(0, .5) * r, .08), (.24, .115, .09))
        with m.push((.2, -.1, .42), (g.uniform(-24, 24), g.uniform(-20, 20), g.uniform(0, 360))):
            slab(m, 1.7, 1.2, .2, .5, .25, bars=5)
        m.beam((-.9, .5, .15), (.7, 1.1, .7), .1, .16, mat="wood", color=(.42, .34, .27), smooth=False)
        m.export_opts = dict(ao_dist=.6, rays=14, weighted=False)
        return m
    return make


REG = {"road_crater": road_crater, "overpass_standing": overpass_standing, "overpass_fallen": overpass_fallen, "lamp_toppled": lamp_toppled,
       "traffic_light": traffic_light, "utility_pole": utility_pole, "bus_shelter": bus_shelter, "sandbags": sandbags, "barricade": barricade,
       "sign_evacuate": sign_evacuate, "sign_quarantine": sign_quarantine, "quarantine_barrier": quarantine_barrier}
REG.update({f"road_slab_{i}": road_slab(i) for i in range(3)})
REG.update({f"kerb_broken_{i}": kerb_broken(i) for i in range(2)})
REG.update({f"wall_segment_{i}": wall_segment(i) for i in range(2)})
REG.update({f"debris_{i}": debris_field(i) for i in range(3)})
if __name__ == "__main__":
    os.makedirs("game/assets/models/ruins", exist_ok=True)
    main(REG, "game/assets/models/ruins")

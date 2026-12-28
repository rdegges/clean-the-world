"""Portland: Tom McCall Waterfront. Steel Bridge, Old Town brick, the stag sign, Mount Hood."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *

BRICKS = [(.95, .82, .76), (.82, .72, .68), (1, .9, .78)]
STEELG = rgb("#5a5f5c")


def tower(m, x):
    """One lift tower of the Steel Bridge."""
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.beam((x + sx * 2.2, sy * 5.6, 0), (x + sx * 1.7, sy * 5.2, 42), .9, color=STEELG, mat="paint", bevel=.04)
    n = 7
    for i in range(n):
        z0, z1 = 10 + i * 4.6, 10 + (i + 1) * 4.6
        for sy in (-1, 1):
            m.beam((x - 2.0, sy * 5.4, z0), (x + 2.0, sy * 5.4, z1), .3, color=STEELG, mat="paint")
            m.beam((x + 2.0, sy * 5.4, z0), (x - 2.0, sy * 5.4, z1), .3, color=STEELG, mat="paint")
            m.beam((x - 2.0, sy * 5.4, z1), (x + 2.0, sy * 5.4, z1), .35, color=STEELG, mat="rust")
        for sx in (-1, 1):
            if z0 > 17:
                m.beam((x + sx * 1.9, -5.3, z0), (x + sx * 1.9, 5.3, z1), .25, color=STEELG, mat="paint")
            m.beam((x + sx * 1.9, -5.3, z1), (x + sx * 1.9, 5.3, z1), .3, color=STEELG, mat="rust")
    m.box((6.4, 13, 1.6), (x, 0, 43), color=STEELG, bevel=.1)
    m.box((4.5, 9, 2.4), (x, 0, 45), mat="rust", color=(.7, .6, .5), bevel=.1)
    for sy in (-1, 1):
        m.cyl(1.9, .6, (x, sy * 4.2, 46.6), axis="y", mat="steel", color=(.5, .5, .5), seg=20)
    m.box((3.2, 3.4, 9), (x, 0, 34), mat="concrete", color=(.7, .68, .64), bevel=.15)   # counterweight
    m.box((9, 14, 9), (x, 0, -4.4), mat="concrete", color=(.75, .72, .68), bevel=.3, taper=(.85, .9))


def steel_bridge():
    """150 m long, along X, road deck at z = 9."""
    m = Model("steel_bridge")
    for a, b, peak in ((-86, -25, 9), (-23, 23, 10), (25, 86, 9)):
        n = 8
        L = b - a
        zt = lambda t: 9 + peak * (.62 + .38 * math.sin(math.pi * t))
        for sy in (-1, 1):
            y = sy * 5.2
            for i in range(n):
                t0, t1 = i / n, (i + 1) / n
                p0, p1 = (a + L * t0, y, 9), (a + L * t1, y, 9)
                q0, q1 = (a + L * t0, y, zt(t0)), (a + L * t1, y, zt(t1))
                m.beam(p0, p1, .7, mat="rust", color=(.75, .68, .6))
                m.beam(q0, q1, .7, color=STEELG, bevel=.03)
                m.beam(p0, q0, .42, color=STEELG)
                m.beam(p0 if i % 2 else p1, q1 if i % 2 else q0, .36, color=STEELG)
                m.beam((a + L * t0, y, 2.5), (a + L * t1, y, 2.5), .5, mat="rust", color=(.7, .62, .55))
                m.beam((a + L * t0, y, 2.5), p0, .3, mat="rust", color=(.7, .62, .55))
            m.beam((b, y, 9), (b, y, zt(1)), .42, color=STEELG)
        for i in range(n + 1):
            t = i / n
            m.beam((a + L * t, -5.2, zt(t)), (a + L * t, 5.2, zt(t)), .32, color=STEELG)
            m.beam((a + L * t, -5.2, 8.7), (a + L * t, 5.2, 8.7), .5, mat="rust", color=(.7, .62, .55))
        m.box((L, 10, .5), ((a + b) / 2, 0, 9), mat="asphalt", cuts=0)
        m.box((L, 7, .4), ((a + b) / 2, 0, 2.6), mat="wood", color=(.6, .55, .5))
        for sy in (-1, 1):
            for r in (.6, 1.1):
                m.beam((a, sy * 4.7, 9.2 + r), (b, sy * 4.7, 9.2 + r), .08, mat="rust", color=(.7, .6, .5))
    tower(m, -24)
    tower(m, 24)
    for x in (-60, 60, -86, 86):
        m.box((4, 12, 13), (x, 0, 2), mat="concrete", color=(.72, .7, .66), bevel=.2, taper=(.8, .9))
    m.export_opts = dict(ao_dist=3, rays=12, weighted=False, ground=False)
    return m


def old_town(i):
    def make():
        m = Model(f"old_town_{i}")
        g = m.rng
        w, d, floors = [(16, 14, 4), (13, 14, 3), (19, 15, 5), (12, 13, 4)][i]
        nx = [5, 4, 6, 4][i]
        h = 4.6 + floors * 3.9
        col = BRICKS[i % 3]
        mat = ["brick", "brick", "brick", "plaster"][i]
        if mat == "plaster":
            col = rgb("#8d8672")
        m.building(w, d, h, nx, 4, floors, mat=mat, color=col, base=4.6, top=.7, win=(.5, .62), depth=.32, broken=.4, lit=.28, boarded=.14)
        trim = rgb("#a39a86") if i % 2 else rgb("#6e6a60")
        # street level: cast-iron shopfront on +Y
        for k in range(nx + 1):
            x = -w / 2 + k * w / nx
            m.box((.5, .5, 4.1), (x, d / 2 + .1, 2.05), mat="plaster", color=trim, bevel=.05)
            m.box((.7, .6, .35), (x, d / 2 + .12, 4.0), mat="plaster", color=trim, bevel=.05)
            m.box((.66, .62, .4), (x, d / 2 + .12, .2), mat="concrete", color=trim)
        m.box((w + .5, .75, .6), (0, d / 2 + .14, 4.35), mat="plaster", color=trim, bevel=.06)
        for k in range(nx):
            x = -w / 2 + (k + .5) * w / nx
            cw = w / nx - .6
            t = g.random()
            m.box((cw, .12, 4.0), (x, d / 2 - .02, 2.0), mat="concrete", color=(.05, .05, .055))
            if t < .35:
                for b in range(5):
                    m.box((cw, .05, .5), (x, d / 2 + .09, .5 + b * .72), (0, g.uniform(-3, 3), 0), "wood", (.7, .62, .52), vary=.25)
            elif t < .75:
                m.box((cw, .05, 2.6), (x, d / 2 + .06, 1.9), mat="plastic", color=(.06, .08, .085), gloss=.85)
                m.box((.08, .1, 3.8), (x, d / 2 + .09, 2.0), mat="paint", color=(.12, .14, .13))
                m.box((cw, .1, .12), (x, d / 2 + .09, 2.8), mat="paint", color=(.12, .14, .13))
                m.box((cw, .05, .5), (x, d / 2 + .07, 3.4), mat="plastic", color=(1, .74, .42), wake=.6)
            else:
                m.box((cw * .42, .1, 2.5), (x, d / 2 + .08, 1.25), mat="wood", color=(.35, .28, .22))
        if i in (0, 2):   # torn awning and fire escape
            m.sheet(w * .42, 1.8, (-w * .2, d / 2 + 1.0, 3.7), (-20, 0, 0), "fabric", rgb("#5e2f2a"), n=8, wave=.12, thick=.03)
        for f in range(1, floors):
            z = 4.6 + f * 3.9 * .98
            if i != 1:
                m.box((w * .3, 1.1, .08), (w * .22, d / 2 + .55, z), mat="rust", color=(.6, .5, .45))
                for r in range(8):
                    m.box((.035, .035, 1.0), (w * .22 - w * .15 + r * w * .3 / 7, d / 2 + 1.08, z + .5), mat="rust", color=(.6, .5, .45))
                m.box((w * .3, .04, .04), (w * .22, d / 2 + 1.08, z + 1.0), mat="rust", color=(.6, .5, .45))
                if f < floors - 1:
                    m.beam((w * .12, d / 2 + .6, z), (w * .32, d / 2 + .6, z + 3.8), .08, .5, mat="rust", color=(.6, .5, .45))
        m.box((w, .5, .5), (0, d / 2 + .1, h - .3), mat="plaster", color=trim, bevel=.08)
        for k in range(nx * 2):
            m.box((.22, .5, .4), (-w / 2 + (k + .5) * w / nx / 2, d / 2 + .15, h - .7), mat="plaster", color=trim)
        # collapsed roof corner
        if i in (1, 2):
            for _ in range(16):
                m.rock(g.uniform(.3, .9), (g.uniform(.2, .5) * w, g.uniform(.25, .5) * d, h + g.uniform(-.1, .5)), "brick", col)
        m.export_opts = dict(ao_dist=2.5, rays=14, weighted=False)
        return m
    return make


def stag_sign():
    """Rooftop sign on a lattice: city outline, leaping stag, lettering that lights up again."""
    m = Model("stag_sign")
    F = rgb("#4a4a48")
    for x in range(-7, 8, 2):
        m.beam((x, -1.6, 0), (x, 0, 5.4), .12, mat="rust", color=(.6, .5, .45))
        m.beam((x, 0, 0), (x, 0, 10.4), .16, mat="rust", color=(.6, .5, .45))
    for z in (.2, 2.6, 5.0, 7.6, 10.2):
        m.beam((-7.4, 0, z), (7.4, 0, z), .14, mat="rust", color=(.6, .5, .45))
    W = (1, .96, .86)
    out = [(-7.2, .6), (7.2, .6), (7.2, 5.4), (6.0, 6.6), (6.3, 9.0), (4.6, 9.8), (-2.0, 9.6), (-4.4, 10.6), (-7.0, 9.7), (-7.2, .6)]
    m.tube([(x, .22, z) for x, z in out], .09, "plastic", (.45, .9, .55), 6, False, wake=1)
    for k, (t, s, z) in enumerate((("PORTLAND", 1.75, 4.1), ("OREGON", 1.5, 2.3), ("OLD TOWN", .8, 1.15))):
        m.text(t, s, .18, (0, .25, z), color=W if k < 2 else (1, .75, .3), mat="plastic", wake=1)
    stag = [(-2.6, 6.3), (-1.9, 6.9), (-1.7, 7.5), (-.6, 7.75), (.7, 7.6), (1.5, 8.1), (1.75, 8.6), (2.3, 8.75), (2.9, 8.4), (2.4, 8.2), (2.1, 7.6),
            (1.6, 7.1), (2.6, 6.8), (3.3, 6.2), (2.5, 6.55), (1.2, 6.75), (-.6, 6.9), (-1.3, 6.8), (-2.2, 6.2), (-3.2, 5.9)]
    m.prism([(-x, z) for x, z in stag], .14, (0, .26, 0), (90, 0, 0), "plastic", (.9, .97, 1), wake=.9)
    for s in ((1.9, 8.7, 1.4, 9.5), (1.4, 9.5, .9, 9.7), (1.6, 9.1, 1.1, 9.1), (2.1, 8.8, 2.2, 9.6), (2.2, 9.6, 2.7, 9.9), (2.15, 9.2, 2.6, 9.35)):
        m.beam((-s[0], .26, s[1]), (-s[2], .26, s[3]), .1, mat="plastic", color=(.9, .97, 1), wake=.9)
    m.export_opts = dict(ao=False, weighted=False)
    return m


def ship_memorial():
    """The mast of the old battleship that stands on the waterfront."""
    m = Model("mast")
    m.cyl(3.4, .9, (0, 0, .45), mat="concrete", color=(.8, .78, .74), seg=8, bevel=.1)
    m.cyl(2.4, .7, (0, 0, 1.2), mat="concrete", color=(.8, .78, .74), seg=8, bevel=.1)
    m.cyl(.55, 17, (0, 0, 9.8), color=rgb("#8c8a80"), seg=14, r2=.38, rings=4)
    m.cyl(1.5, 1.3, (0, 0, 15.2), color=rgb("#8c8a80"), seg=14, bevel=.08, r2=1.7)
    m.cyl(1.9, .15, (0, 0, 16), mat="rust", color=(.7, .6, .5), seg=14)
    m.cyl(.2, 8, (0, 0, 21), color=rgb("#8c8a80"), seg=8, r2=.1)
    m.beam((-3.6, 0, 20.5), (3.4, 0, 20.9), .16, mat="rust", color=(.7, .6, .5))
    for a in range(0, 360, 60):
        m.beam((math.cos(R(a)) * 2.6, math.sin(R(a)) * 2.6, 1.4), (math.cos(R(a)) * .4, math.sin(R(a)) * .4, 14), .05, mat="steel", color=(.4, .4, .4))
    m.export_opts = dict(ao_dist=2, rays=14)
    return m


def promenade_lamp():
    m = Model("lamp")
    C = rgb("#2f3a35")
    m.cyl(.2, .5, (0, 0, .25), color=C, seg=10, bevel=.04)
    m.cyl(.07, 3.2, (0, 0, 2.0), color=C, seg=8)
    m.cyl(.13, .12, (0, 0, 3.55), color=C, seg=10)
    for s in (-1, 1):
        m.tube([(0, 0, 3.4), (s * .3, 0, 3.55), (s * .42, 0, 3.75)], .03, "paint", C, 6)
        m.ball(.17, (s * .42, 0, 3.92), mat="plastic", color=(1, .8, .5), sub=2, wake=.9)
    m.export_opts = dict(ao_dist=.5)
    return m


def bench():
    m = Model("bench")
    for i in range(4):
        m.box((1.8, .1, .045), (0, -.18 + i * .13, .46), mat="wood", color=(.62, .5, .38), vary=.1)
    for i in range(3):
        m.box((1.8, .045, .1), (0, -.27 - i * .03, .60 + i * .13), (-12, 0, 0), "wood", (.62, .5, .38), vary=.1)
    for s in (-1, 1):
        m.box((.06, .5, .06), (s * .75, 0, .42), color=rgb("#22282a"))
        m.box((.06, .06, .42), (s * .75, .2, .21), color=rgb("#22282a"))
        m.box((.06, .06, .92), (s * .75, -.26, .46), (-8, 0, 0), color=rgb("#22282a"))
    m.export_opts = dict(ao_dist=.4)
    return m


def railing():
    """4 m of river railing on its concrete kerb."""
    m = Model("railing")
    C = rgb("#39443f")
    m.box((4, .5, .35), (0, 0, .175), mat="concrete", color=(.8, .78, .74), bevel=.04)
    for i in range(3):
        m.box((.09, .09, 1.05), (-1.9 + i * 1.9, 0, .85), color=C, bevel=.01)
    for z in (.62, .9, 1.16, 1.36):
        m.cyl(.028, 4, (0, 0, z), axis="x", color=C, seg=6)
    m.export_opts = dict(ao_dist=.5)
    return m


def light_rail():
    """Derailed MAX-style tram, windows out."""
    m = Model("tram")
    W, B = rgb("#b9b4a6"), rgb("#28566b")
    for s in (0, 1):
        with m.push((0, -7 + s * 14.6, 0), (0, 0, 0 if s == 0 else 9)):
            m.prism([(-1.3, .5), (1.3, .5), (1.35, 1.6), (1.28, 3.1), (1.0, 3.5), (-1.0, 3.5), (-1.28, 3.1), (-1.35, 1.6)], 13, (0, 0, 0), (90, 0, 0), color=W, bevel=.06, cuts=1, dent=.05, dent_scale=.8)
            for x in (-1, 1):
                m.box((.04, 12.6, .5), (x * 1.345, 0, 1.15), color=B)
                for k in range(7):
                    m.box((.05, 1.45, 1.15), (x * 1.325, -5.2 + k * 1.72, 2.35), (0, x * 3.5, 0), "concrete" if m.rng.random() < .6 else "plastic", (.03, .035, .04), gloss=.7)
            for y in (-6.52, 6.52):
                m.box((2.1, .06, 1.3), (0, y, 2.4), mat="concrete", color=(.03, .035, .04))
            for y in (-4, 4):
                m.box((1.7, 2.0, .5), (0, y, .35), mat="rust", color=(.5, .45, .4))
                for x in (-1, 1):
                    for d in (-.7, .7):
                        m.cyl(.36, .14, (x * .72, y + d, .36), axis="x", mat="steel", color=(.4, .38, .36), seg=14)
            m.box((1.4, 2.4, .35), (0, -1.5, 3.65), mat="steel", color=(.6, .6, .6), bevel=.05)
    m.cyl(1.05, .9, (0, .3, 1.95), axis="y", mat="rubber", color=(.9, .9, .9), seg=12)
    m.export_opts = dict(ao_dist=1.2, rays=16)
    return m


def fountain():
    """Salmon Street style ring fountain, dry until the city heals."""
    m = Model("fountain")
    m.lathe([(7.0, 0), (7.0, .45), (6.5, .45), (6.45, .12), (0, .1)], mat="concrete", color=(.8, .78, .72), seg=36)
    m.lathe([(3.2, .1), (3.2, .42), (2.9, .42), (2.9, .12)], mat="plaster", color=(.7, .68, .62), seg=30, cap=False)
    for a in range(0, 360, 20):
        m.cyl(.06, .35, (math.cos(R(a)) * 3.05, math.sin(R(a)) * 3.05, .5), mat="steel", color=(.6, .5, .3), seg=6)
    m.export_opts = dict(ao_dist=1)
    return m


def skyline(i):
    """Distant downtown towers with crumbling crowns. Low detail."""
    def make():
        m = Model(f"tower_{i}")
        g = m.rng
        w, h, c = [(24, 78, "#7d5b4e"), (20, 62, "#6c7276"), (28, 52, "#8a8577"), (18, 92, "#5d6a72")][i]
        fl = int(h / 4)
        m.building(w, w * .9, h, 8, 7, fl, mat="plaster" if i != 1 else "concrete", color=rgb(c), win=(.6, .5), depth=.35, frames=False, sill=False,
                   broken=.5, boarded=0, lit=.3, cornice=.6, roof_junk=False)
        m.box((w * .6, w * .5, 6), (0, 0, h + 3), mat="concrete", color=rgb(c), bevel=.2)
        for _ in range(14):
            m.rock(g.uniform(1, 3.4), (g.uniform(-.5, .5) * w, g.uniform(-.45, .45) * w, h + g.uniform(-1, 1.5)), "concrete", rgb(c))
        m.beam((w * .2, 0, h + 5), (w * .2 + 2.5, 1, h + 19), .4, mat="rust", color=(.6, .5, .4))
        m.export_opts = dict(ao_dist=4, rays=8, weighted=False)
        return m
    return make


def hood():
    """Mount Hood, far to the east."""
    m = Model("mount_hood")
    n, rr = 56, 16
    V, F = [], []
    for r in range(rr + 1):
        t = r / rr
        for a in range(n):
            th = TAU * a / n
            q = t ** .9 * 420
            p = Vector((math.cos(th) * 2.2, math.sin(th) * 2.2, 7.7))
            ridge = noise.noise(p + Vector((t * 2, 0, 0))) * .5 + noise.noise(p * 2.7 + Vector((0, t * 3, 0))) * .28
            z = 300 * (1 - t) ** 1.55 * (1 + ridge * .55 * min(1, t * 3)) + noise.noise(Vector((q * .02 * math.cos(th), q * .02 * math.sin(th), 1))) * 20 * t
            V.append((math.cos(th) * q, math.sin(th) * q, max(z, 0) - 6))
    for r in range(rr):
        for a in range(n):
            b = (a + 1) % n
            F.append([r * n + a, (r + 1) * n + a, (r + 1) * n + b, r * n + b] if r else [a, (r + 1) * n + a, (r + 1) * n + b])
    snow = [f for f in F if sum(V[i][2] for i in f) / len(f) > 105 + 40 * noise.noise(Vector(V[f[0]]) * .03)]
    s = set(map(tuple, snow))
    m.poly(V, snow, "plaster", (.93, .95, 1), smooth=True)
    m.poly(V, [f for f in F if tuple(f) not in s], "dirt", (.42, .45, .5), smooth=True)
    m.export_opts = dict(ao=False, weighted=False, angle=60)
    return m


REG = {"steel_bridge": steel_bridge, "stag_sign": stag_sign, "mast": ship_memorial, "lamp": promenade_lamp, "bench": bench, "railing": railing,
       "tram": light_rail, "fountain": fountain, "mount_hood": hood}
REG.update({f"old_town_{i}": old_town(i) for i in range(4)})
REG.update({f"tower_{i}": skyline(i) for i in range(4)})
if __name__ == "__main__":
    os.makedirs("game/assets/models/cities/portland", exist_ok=True)
    main(REG, "game/assets/models/cities/portland")

"""Portland: Tom McCall Waterfront. Steel Bridge, Old Town brick, the stag sign, Mount Hood."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
import ruins as rn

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
        w, d, floors = [(16, 14, 4), (13, 14, 3), (19, 15, 5), (12, 13, 4)][i]
        nx = [5, 4, 6, 4][i]
        h = 4.6 + floors * 3.9
        col = BRICKS[i % 3]
        mat = ["brick", "brick", "brick", "plaster"][i]
        if mat == "plaster":
            col = rgb("#8d8672")
        m.building(w, d, h, nx, 4, floors, mat=mat, color=col, base=4.6, top=.7, win=(.5, .62), depth=.32, broken=0, lit=.36, boarded=0, rooms=True)
        trim = rgb("#a39a86") if i % 2 else rgb("#6e6a60")
        # street level: cast-iron shopfront on +Y
        for k in range(nx + 1):
            x = -w / 2 + k * w / nx
            m.box((.5, .5, 4.1), (x, d / 2 + .1, 2.05), mat="plaster", color=trim, bevel=.05)
            m.box((.7, .6, .35), (x, d / 2 + .12, 4.0), mat="plaster", color=trim, bevel=.05)
            m.box((.66, .62, .4), (x, d / 2 + .12, .2), mat="concrete", color=trim)
        m.box((w + .5, .75, .6), (0, d / 2 + .14, 4.35), mat="plaster", color=trim, bevel=.06)
        # Glazed display bays with recessed doors, frame mouldings and lit transoms.
        lacquer = rgb(["#194941", "#76382d", "#203e56", "#534434"][i])
        brass, cream = rgb("#cd9952"), rgb("#f6e2b5")
        y = d / 2
        palette = [rgb(c) for c in ("#d58846", "#a94039", "#428485", "#d9bc79", "#344658")]
        for k in range(nx):
            x = -w / 2 + (k + .5) * w / nx
            cw = w / nx - .46
            door = k == nx // 2
            m.box((cw, .12, 3.8), (x, y + .08, 1.95), color=lacquer)
            m.box((cw - .19, .08, 2.04), (x, y + .14, 1.76), mat="plastic", color=rgb("#152a32"), gloss=.48)
            m.box((cw - .15, .09, .52), (x, y + .14, 3.13), mat="plastic", color=cream, wake=.48)
            for z in ((2.82, 3.45) if door else (.18, .65, 2.82, 3.45)):
                m.box((cw, .23, .09), (x, y + .21, z), color=lacquer, bevel=.015)
            for s in (-1, 1):
                m.box((.068, .1, 2.71), (x + s * cw * .22, y + .24, 2.06), color=lacquer)
                if door:
                    continue
                m.box((cw * .4, .07, .31), (x + s * cw * .24, y + .16, .41), color=lacquer, bevel=.025)
            if door:
                m.box((1.18, .27, 2.78), (x, y + .18, 1.39), mat="wood", color=(.55, .31, .19), bevel=.035)
                m.box((.91, .04, 1.66), (x, y + .33, 1.74), mat="plastic", color=rgb("#344450"), gloss=.8)
                m.cyl(.026, .48, (x - .47, y + .39, 1.15), color=brass, seg=8)
                for z in (.94, 1.36):
                    m.cyl(.024, .10, (x - .47, y + .35, z), axis="y", color=brass, seg=8)
                for z in (.24, .69, 2.63):
                    m.box((1.02, .07, .051), (x, y + .32, z), color=brass)
                m.box((.61, .04, .24), (x, y + .37, 1.80), color=lacquer)
                m.text("OPEN", .143, .012, (x, y + .396, 1.80), mat="plastic", color=cream, wake=.76)
                m.box((1.45, .65, .09), (x, y + .36, .045), mat="concrete", color=trim)
            else:
                # Shadow boxes behind the brass rails. Keep the contents inside the column line.
                for side in (-1, 1):
                    sx = x + side * cw * .28
                    m.cyl(.012, .43, (sx, y + .31, 2.57), color=brass, seg=6)
                    m.cyl(.16, .14, (sx, y + .31, 2.33), r2=.05, color=brass, seg=10)
                    m.cyl(.115, .044, (sx, y + .31, 2.25), mat="plastic", color=cream, wake=.95, seg=10)
                for shelf in range(2 if i == 0 else 1):
                    z = .85 + shelf * .54
                    m.box((cw - .13, .28, .07), (x, y + .33, z), mat="wood", color=(.61, .42, .25))
                    if i == 0:
                        # Mix narrow spines, front-facing jackets and horizontal stacks.
                        count = 7
                        slot = (cw - .27) / count
                        for j in range(count):
                            sx = x + (j - 3) * slot
                            seed = k * 47 + shelf * 17 + j * 11
                            mode = seed % 7
                            if mode == 0:
                                for row in range(4):
                                    m.box((slot*.87, .18, .054), (sx+.018*math.sin(row*4), y+.36, z+.064+.057*row),
                                          color=palette[(seed+row)%5])
                                continue
                            copies = 1 if mode < 3 else 4 + seed % 3
                            for b in range(copies):
                                width = slot / copies
                                bx = sx + width * (b - (copies-1)/2)
                                ht = .245 + .14 * abs(math.sin(seed + b * 7))
                                face = y+.43+.018*math.sin(seed+b)
                                paint = palette[(seed+b*3+b*b)%5]
                                m.box((width*.95, .15, ht), (bx, face-.075, z+ht/2+.035), color=paint)
                                m.box((width*.76, .009, .014), (bx, face+.003, z+ht-.02), color=cream)
                                if copies == 1:
                                    m.box((width*.66, .009, ht*.42), (bx, face+.003, z+ht*.50), color=palette[(seed+2)%5])
                                    m.box((width*.36, .009, .011), (bx, face+.003, z+.075), color=cream)
                        continue
                    for j in range(4):
                        sx = x + ((j + .5) / 4 - .5) * (cw - .26)
                        paint = palette[(j * (1 + k % 4) + k + shelf) % len(palette)]
                        if i == 1:
                            m.ball((.21, .12, .13), (sx, y + .35, z + .14), color=rgb("#de914e"), sub=2)
                        else:
                            m.cyl(.14, .27, (sx, y + .33, z + .17), r2=.17, color=paint, seg=8)
                            m.ball((.19, .13, .24), (sx, y + .34, z + .44), color=rgb("#659747"), sub=1)
                for j in range(5):
                    m.box((.04, .055, .55), (x + cw * (j - 2) / 6, y + .20, 3.13), color=brass)
                m.box((cw, .32, .08), (x, y + .28, .70), color=trim)
        m.box((w - .15, .32, .81), (0, y + .44, 4.16), color=lacquer, bevel=.04)
        for z in (3.82, 4.50):
            m.box((w - .2, .055, .035), (0, y + .61, z), color=brass)
        m.text(["RIVER   BOOKS", "ROSE   BAKERY", "UNION   SUPPLY", "ALDER   HOTEL"][i], .65, .065,
               (0, y + .635, 4.15), mat="plastic", color=cream, wake=.66)
        for s in (-1, 1):
            m.cyl(.07, h - .6, (s * (w / 2 - .12), y + .43, h / 2), mat="steel", color=lacquer, seg=8)
            for f in range(floors):
                m.cyl(.099, .16, (s * (w / 2 - .12), y + .43, 5 + f * 3.9), color=brass, seg=8)
        if i in (0, 1, 3):
            for j in range(21):
                c = cream if j % 2 else lacquer
                x = (j - 10) * w / 22
                m.box((w / 22, 1.52, .045), (x, y + .92, 3.40), (-19, 0, 0), "fabric", c)
                m.box((w / 22, .05, .26), (x, y + 1.63, 3.03), mat="fabric", color=c)
            for x in (-w * .45, 0, w * .45):
                m.beam((x, y + .17, 2.64), (x, y + 1.60, 3.14), .055, color=lacquer)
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
        m.export_opts = dict(ao_dist=2.5, rays=14, weighted=False, ao_floor=.4)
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


def string_lights():
    """Bulbs on a sagging wire, 10.4 m along X. Hangs across a street, hooked into the walls."""
    m = Model("string_lights")
    n, L = 17, 10.4
    at = [(-L / 2 + L * k / (n - 1), 0, -.95 * (1 - (2 * k / (n - 1) - 1) ** 2)) for k in range(n)]
    m.tube(at, .014, "rubber", (.12, .12, .12), 5)
    for k, p in enumerate(at[1:-1]):
        m.cyl(.03, .07, (p[0], 0, p[2] - .05), mat="rubber", color=(.1, .1, .1), seg=6)
        m.ball(.062, (p[0], 0, p[2] - .13), mat="plastic", color=[(1, .78, .45), (1, .70, .36), (1, .84, .58)][k % 3], sub=1, wake=.98)
    m.export_opts = dict(ao_dist=.2, ground=False)
    return m


def planter():
    m = Model("planter")
    for x, y, a in ((0, .33, 0), (0, -.33, 0), (.93, 0, 90), (-.93, 0, 90)):
        for k in range(3):
            m.box((1.9 if a == 0 else .62, .045, .155), (x, y, .13 + k * .165), (0, 0, a), "wood", (.66, .50, .36), vary=.16, bevel=.008)
    for x in (-.93, .93):
        for y in (-.33, .33):
            m.box((.09, .09, .58), (x, y, .29), mat="wood", color=(.42, .32, .24), bevel=.01)
    m.box((1.82, .62, .04), (0, 0, .46), mat="concrete", color=(.16, .11, .08))
    m.export_opts = dict(ao_dist=.5, ao_floor=.4)
    return m


def cafe_set():
    """Table, parasol and three stools."""
    m = Model("cafe_set")
    m.cyl(.42, .045, (0, 0, .74), mat="wood", color=(.72, .56, .40), seg=20, bevel=.01)
    m.cyl(.035, 2.45, (0, 0, 1.22), mat="paint", color=(.88, .86, .80), seg=8)
    m.cyl(.30, .06, (0, 0, .03), mat="steel", color=(.3, .3, .3), seg=16)
    for k in range(8):   # panels, two colours
        a0, a1 = TAU * k / 8, TAU * (k + 1) / 8
        p = [(0, 0, 2.52), (math.cos(a0) * 1.25, math.sin(a0) * 1.25, 2.12), (math.cos(a1) * 1.25, math.sin(a1) * 1.25, 2.12)]
        q = [(x, y, z - .03) for x, y, z in p]
        m.poly(p + q, [(0, 1, 2), (3, 5, 4), (1, 4, 5, 2), (0, 3, 4, 1), (0, 2, 5, 3)], "fabric", rgb("#c4573a") if k % 2 else rgb("#efe6d0"))
    for k in range(3):
        a = TAU * k / 3 + .4
        x, y = math.cos(a) * .85, math.sin(a) * .85
        m.cyl(.17, .05, (x, y, .47), mat="wood", color=(.66, .50, .36), seg=14, bevel=.01)
        for j in range(3):
            b = TAU * j / 3 + a
            m.beam((x + math.cos(b) * .10, y + math.sin(b) * .10, .46), (x + math.cos(b) * .17, y + math.sin(b) * .17, 0), .025, color=(.2, .2, .2))
    m.export_opts = dict(ao_dist=.5)
    return m


CARTS = [("#2f8f86", "#f0e3c4", "TACOS"), ("#d2683c", "#f4e8cf", "COFFEE"), ("#d9a938", "#6b2f2a", "RAMEN")]


def food_cart(i):
    """Portland food cart, serving hatch on +Y."""
    def make():
        m = Model(f"food_cart_{i}")
        A, B, name = CARTS[i]
        A, B = rgb(A), rgb(B)
        W, D, H = 3.7, 1.9, 2.15
        z = .48
        m.box((W, D, H * .42), (0, 0, z + H * .21), mat="plastic", color=A, bevel=.06)
        m.box((W, D * .30, H * .58), (0, -D * .35, z + H * .71), mat="plastic", color=B, bevel=.03)
        for s in (-1, 1):
            m.box((.42, D, H * .58), (s * (W / 2 - .21), 0, z + H * .71), mat="plastic", color=B, bevel=.03)
        m.box((W, D, .30), (0, 0, z + H - .10), mat="plastic", color=B, bevel=.04)
        m.box((W + .14, D + .14, .09), (0, 0, z + H + .09), mat="plastic", color=A, bevel=.03)
        m.box((W - .8, .03, H * .48), (0, -D * .16, z + H * .66), mat="plastic", color=(1, .74, .42), wake=.45)   # warm kitchen
        for k in range(4):   # shelf goods
            m.cyl(.07, .2, (-1.0 + k * .32, -.1, z + H * .42 + .36), mat="paint", color=[(.8, .3, .2), (.9, .8, .5), (.3, .5, .4), (.85, .6, .3)][k], seg=10)
        m.box((1.35, .22, .03), (-.55, -.1, z + H * .42 + .25), mat="wood", color=(.6, .45, .3))
        m.box((W - .5, .42, .05), (0, D / 2 + .16, z + H * .42 + .02), mat="wood", color=(.72, .55, .38), bevel=.01)
        for k in range(9):   # striped awning
            x = -(W - .5) / 2 + (k + .5) * (W - .5) / 9
            m.box(((W - .5) / 9, 1.0, .03), (x, D / 2 + .46, z + H - .30), (-20, 0, 0), "fabric", A if k % 2 else (.93, .90, .82))
            m.box(((W - .5) / 9, .02, .16), (x, D / 2 + .93, z + H - .55), (0, 0, 0), "fabric", A if k % 2 else (.93, .90, .82))
        m.box((1.9, .07, .46), (0, D / 2 - .1, z + H + .38), mat="wood", color=(.26, .19, .14), bevel=.015)
        m.text(name, .34, .03, (0, D / 2 - .05, z + H + .38), mat="plastic", color=(1, .80, .5), wake=.9)
        m.box((.5, .03, .62), (W / 2 - .21, D / 2 + .02, z + H * .72), mat="paint", color=(.06, .07, .07))
        for k in range(5):
            m.box((.34 - (k % 2) * .08, .01, .03), (W / 2 - .21, D / 2 + .04, z + H * .82 - k * .09), mat="paint", color=(.85, .85, .8))
        for x in (-.75, .75):
            m.torus(.24, .085, (x, D / 2 - .16, .33), (0, 90, 90), seg=18, tseg=8, color=(.8, .8, .8))
            m.torus(.24, .085, (x, -D / 2 + .16, .33), (0, 90, 90), seg=18, tseg=8, color=(.8, .8, .8))
            m.cyl(.15, .1, (x, D / 2 - .14, .33), axis="y", mat="steel", color=(.8, .8, .8), seg=12)
        m.box((W * .92, D * .8, .1), (0, 0, z - .03), mat="steel", color=(.3, .3, .3))
        m.beam((W / 2, 0, z), (W / 2 + .75, 0, .4), .08, color=(.3, .3, .3))
        m.cyl(.10, .55, (-1.2, -.4, z + H + .4), mat="steel", color=(.75, .75, .75), seg=12)
        m.cyl(.17, .06, (-1.2, -.4, z + H + .72), mat="steel", color=(.75, .75, .75), seg=12)
        for k in range(8):
            m.ball(.05, (-W / 2 + .25 + k * (W - .5) / 7, D / 2 + .97, z + H - .66), mat="plastic", color=(1, .78, .45), sub=1, wake=.98)
        m.export_opts = dict(ao_dist=.9, ao_floor=.3)
        return m
    return make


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
    n, rr = 224, 72
    verts, snow, cliffs, scree = [], [], [], []
    for r in range(rr + 1):
        t = (r / rr) ** 1.36
        for a in range(n):
            th = TAU * a / n
            ray = Vector((math.cos(th), math.sin(th), 0))
            pos = ray * (420 * t)
            # The summit spine runs across the silhouette. Radial gullies
            # broaden downhill while small rock outcrops interrupt the snow.
            pos.y += 33 * (1 - t) ** 3
            u = ray * 3 + Vector((t * 2, 0, 4))
            folds = .65 * noise.noise(u) + .31 * noise.noise(u * 3) + .14 * noise.noise(u * 7)
            spine = 19 * min(1, t * 18) * abs(ray.y) ** 3 * (1 - t) ** 6
            rock = sum(k * noise.noise(pos * freq) for k, freq in [(14, .047), (6, .105), (3, .24)])
            pos.z = 285 * (1 - t) ** 1.72 + spine + rock + 106 * folds * min(1, 6*t) * (1-t)
            verts.append(pos)
    for r in range(rr):
        for a in range(n):
            i, j = r * n + a, r * n + (a + 1) % n
            face = [i, i+n, j+n, j] if r else [i, i+n, j+n]
            v = verts[i]
            normal = (verts[i+n] - v).cross(verts[j+n] - v).normalized()
            line = 141 + 38 * noise.noise(v * .028) + 16 * noise.noise(v * .13)
            if v.z > line and normal.z > .62 - (v.z - line) * .0018:
                snow.append(face)
            elif v.z > 80:
                cliffs.append(face)
            else:
                scree.append(face)
    for faces, mat, tint in [(snow, "plaster", (1, 1, 1)), (cliffs, "dirt", (.32, .34, .39)),
                             (scree, "dirt", (.22, .30, .29))]:
        m.poly(verts, faces, mat, tint, smooth=True)
    m.export_opts = dict(ao=False, weighted=False, angle=60)
    return m


def commuter():
    """Steel commuter at a staple rack, with a leather saddle and rear carrier."""
    m = Model("commuter")
    black, chrome, red, leather = map(rgb, ["#252729", "#bcc2c0", "#d64a25", "#864426"])
    for x in (-.56, .56):
        m.torus(.324, .024, (x, 0, .348), (90, 0, 0), color=black, seg=48)
        m.torus(.299, .012, (x, 0, .348), (90, 0, 0), "steel", chrome, seg=48)
        m.cyl(.032, .13, (x, 0, .348), axis="y", color=chrome)
        for j in range(24):
            a = j * TAU / 24
            m.beam((x, .04 * (-1)**j, .348), (x+.3*math.cos(a), 0, .348+.3*math.sin(a)), .004, color=chrome)
    crank, seat, head = (-.11, 0, .31), (-.25, 0, .85), (.375, 0, .82)
    for a,b in [(crank,seat), (seat,head), (crank,(.41,0,.70)), ((.41,0,.70),head)]:
        m.tube([a,b], .022, "paint", red, seg=10)
    for s in (-1,1):
        rear = (-.56,.06*s,.348)
        for end in (crank, seat):
            m.tube([rear,end], .012, "paint", red)
        m.tube([head,(.46,.055*s,.51),(.56,.055*s,.348)], .017, "paint", red)
        m.tube([rear,(-.62,.08*s,.76),(-.3,.08*s,.76)], .009, "steel", black)
        m.beam((-.11,.09*s,.31),(-.11+.14*s,.09*s,.31),.023,color=chrome)
        m.box((.075,.11,.028),(-.11+.14*s,.14*s,.31),color=black)
        m.tube([(.38,0,1.04),(.4,.18*s,1.07),(.30,.32*s,1.08)], .014, "steel", chrome)
        m.tube([(.36,.24*s,1.08),(.27,.35*s,1.08)], .021, "rubber", leather)
        m.tube([(.32,.26*s,1.06),(.54,.10*s,.89),(.45,0,.60)], .005, color=black)
    for x in (-.72,-.62,-.52,-.42):
        m.beam((x,-.085,.76),(x,.085,.76),.018,color=black)
    m.tube([head,(.335,0,1.04),(.38,0,1.04)], .018, "steel", chrome)
    m.tube([seat,(-.285,0,.987)], .016, "steel", chrome)
    m.ball((.14,.085,.041),(-.26,0,.988),mat="rubber",color=leather)
    m.torus(.097,.013,(-.11,.065,.31),(90,0,0),"steel",chrome)
    for z in (.21,.41):
        m.beam((-.56,.067,.348+(z-.31)*.38),(-.11,.067,z),.011,color=black)
    m.cyl(.043,.066,(.435,0,.91),axis="x",color=black)
    m.cyl(.035,.008,(.47,0,.91),axis="x",color=chrome,gloss=.9)
    m.box((.028,.096,.05),(-.735,0,.75),color=rgb("#c92117"))
    m.tube([(-.4,-.17,0),(-.4,-.17,.69),(-.39,-.17,.8),(-.28,-.17,.82),
            (.28,-.17,.82),(.39,-.17,.8),(.4,-.17,.69),(.4,-.17,0)], .032, "steel", black, seg=10)
    for x in (-.4,.4):
        m.cyl(.08,.025,(x,-.17,.013),color=black)
    return m


# ---- ruined twins: same origin, footprint and window grid as the intact model, so the game can blend the two --------
def old_town_ruin(i):
    def make():
        m = Model(f"old_town_{i}_ruin")
        g = m.rng
        w, d, floors = [(16, 14, 4), (13, 14, 3), (19, 15, 5), (12, 13, 4)][i]
        nx = [5, 4, 6, 4][i]
        h = 4.6 + floors * 3.9
        col = BRICKS[i % 3] if i < 3 else rgb("#8d8672")
        mat = "brick" if i < 3 else "plaster"
        trim = rgb("#a39a86") if i % 2 else rgb("#6e6a60")
        S = rn.smooth01
        rough = lambda p: rn.nz(p, .28, i * 9) * 2.6 + rn.nz(p, .75, i * 9 + 4) * 1.7
        ball = lambda p, c, r: Vector(((p[0] - c[0]) / r[0], (p[1] - c[1]) / r[1], (p[2] - c[2]) / r[2])).length * min(r) - min(r)
        Fs = None
        if i == 0:      # the front left corner is gone from the first floor up, a shell went in on the right. The roof under the stag sign stands.
            def F(p):
                x, y, z = p
                cut = h + 2.5 - 14.5 * S((2.4 - x) / 5.5) * S((y - .2) / 3.5)
                return min(cut - z + rough(p) * .9, ball(p, (6.4, 7, 9.0), (2.7, 3.4, 2.6)) + rough(p) * .4, ball(p, (8, -4.5, 16), (2.5, 2.4, 3.0)) + rough(p) * .3)
            piles = [(-5, 6.2, 5.0, 4.6, 2.7), (5.8, 7.2, 3.4, 2.6, 1.6)]
        elif i == 1:    # cut down along the diagonal: the back right corner is all that is left
            def F(p):
                x, y, z = p
                s = x * .62 - y * .78
                return max(1.5, 7.8 + s * 2.05) - z + rough(p) * 1.15
            piles = [(-2.6, 3.6, 6.0, 6.4, 3.0), (3.6, 7.0, 3.6, 2.8, 1.7)]
        elif i == 2:    # split open down the middle, floors hanging on both sides
            def F(p):
                x, y, z = p
                v = 3.2 + max(0, abs(x - 1.0) - 1.6) * 5.2 + max(0, -y - .5) * 1.7
                v = min(v, h + 2.2 - (7 * S((x - 5.5) / 3)))
                return v * .55 + min(v, 40) * .45 - z + rough(p) * 1.1
            piles = [(1.0, 3.6, 5.8, 7.2, 2.9), (8.6, 6.6, 2.8, 2.6, 1.3)]
        else:           # burnt out: four walls, the floors fell through
            def F(p):
                x, y, z = p
                cut = h - 1.0 - 6.5 * S((y + 1) / 6) * S((x + 5) / 6) + 3.0 * S((-x - 2) / 3)
                return min(cut - z + rough(p) * 1.35, ball(p, (6, 1.5, 9), (2.2, 2.3, 3.2)) + rough(p) * .4)

            def Fs(p):
                x, y, z = p
                return min(F(p) + .3, Vector((x * .9 - .6, y - .8, 0)).length - 3.7 - z * .03 + rough(p) * .9)
            piles = [(.6, .8, 5.0, 5.4, 2.4), (3.0, 6.6, 3.2, 2.7, 1.5)]
        cw = w / nx
        bays = [(k * cw + .3, 0, (k + 1) * cw - .3, 4.0) for k in range(nx)]
        rn.ruined_block(m, w, d, h, nx, 4, floors, 4.6, .7, (.5, .62), F, Fs, (mat, col), front=bays, columns=(3, 1) if w > 15 else (2, 1),
                             floor=("wood", (.50, .42, .34)) if i != 2 else ("concrete", rn.CONC), partition=i != 3, bars=.55 if i == 2 else .35, joists=.2 if i == 2 else .5, slab_step=1.5 if w < 18 else 1.9, step=.85 if w < 18 else 1.05,
                             boarded=.12 if i != 3 else 0, frames=True, sag=.9)
        # shopfront: the iron columns of the intact model, some snapped
        for k in range(nx + 1):
            x = -w / 2 + k * cw
            f = F(Vector((x, d / 2, 4.2)))
            H = 4.1 if f > .2 else max(.7, min(3.4, 3.4 + f * .5) * g.uniform(.6, 1))
            m.box((.5, .5, H), (x, d / 2 + .1, H / 2), mat="plaster", color=trim, bevel=.05 if f > .2 else 0, taper=(1, 1) if f > .2 else (.8, .55), smooth=False)
            m.box((.66, .62, .4), (x, d / 2 + .12, .2), mat="concrete", color=trim, smooth=False)
            if f > .2:
                m.box((.7, .6, .35), (x, d / 2 + .12, 4.0), mat="plaster", color=trim, bevel=.05)
        rn.runs(m, (-w / 2 - .25, d / 2 + .14, 4.35), (w / 2 + .25, d / 2 + .14, 4.35), F, (0, .75, .6), 1.0, mat="plaster", color=trim)
        for k in range(nx):   # torn shutters, planks and blown frames in the shop bays
            x = -w / 2 + (k + .5) * cw
            if F(Vector((x, d / 2, 4.0))) < .3:
                continue
            t = g.random()
            if t < .4:
                m.sheet(cw - .7, g.uniform(1.2, 2.6), (x, d / 2 - .1, 4.0 - .9), (90 + g.uniform(-14, 6), g.uniform(-9, 9), 0), "rust", (.62, .52, .45), n=5, wave=.12, thick=.02)
            elif t < .75:
                for b in range(3):
                    m.box((cw - .3, .05, .4), (x, d / 2 + .09, .5 + b * 1.15), (0, g.uniform(-16, 16), 0), "wood", (.60, .52, .43), vary=.25, smooth=False)
            m.box((.08, .1, 3.8), (x + g.uniform(-.4, .4), d / 2 - .08, 1.9), (0, g.uniform(-6, 6), 0), mat="paint", color=(.12, .14, .13), smooth=False)
        # parapet and cornice where the walls still reach the top
        dk = [c * .8 for c in col]
        for a, b, sz in (((-w / 2, d / 2), (w / 2, d / 2), 0), ((-w / 2, -d / 2), (w / 2, -d / 2), 0), ((w / 2, -d / 2), (w / 2, d / 2), 1), ((-w / 2, -d / 2), (-w / 2, d / 2), 1)):
            rn.runs(m, (*a, h + .35 * .3), (*b, h + .35 * .3), F, (.35, .35, .56), .9, mat=mat, color=dk)
        rn.runs(m, (-w / 2, d / 2 + .1, h - .3), (w / 2, d / 2 + .1, h - .3), F, (0, .5, .5), 1.0, mat="plaster", color=trim)
        for k in range(nx * 2):
            x = -w / 2 + (k + .5) * cw / 2
            if F(Vector((x, d / 2, h - .5))) > .2:
                m.box((.22, .5, .4), (x, d / 2 + .15, h - .7), mat="plaster", color=trim, smooth=False)
        # fire escape: torn from the wall, each landing at its own angle
        Q = dict(mat="rust", color=(.6, .5, .45), smooth=False)
        if i != 1:
            for f in range(1, floors):
                z = 4.6 + f * 3.9 * .98
                on = F(Vector((w * .22, d / 2, z + .4))) > .1
                if F(Vector((w * .22 + w * .13, d / 2, z + 2.2))) < .5:
                    continue
                tl = (0, 5, 0) if on and f == 1 else (g.uniform(-16, 4), g.uniform(14, 34), g.uniform(-3, 7))
                L = w * .3
                with m.push((w * .22 + L / 2, d / 2 + .12, z), tl):   # hinged on the end that still holds
                    m.box((L, 1.1, .08), (-L / 2, .45, 0), **Q)
                    for r in range(8):
                        if g.random() < .8:
                            m.box((.035, .035, 1.0), (-r * L / 7, .97, .5), (g.uniform(-9, 9), g.uniform(-9, 9), 0), **Q)
                    m.box((L, .04, .04), (-L / 2, .97, 1.0), **Q)
                    if f < floors - 1:
                        m.beam((-L * .2, .5, .05), (-L * .7, .6, 2.2), .06, .34, **Q)
        if i in (2, 3) and F(Vector((-w * .3, -d * .25, h))) > 1:
            with m.push((-w * .3, -d * .25, h - .3), (-9, 13, 0)):
                m.water_tank((0, 0, 0), .9)
        rn.rubble_skirt(m, w, d, piles, brick=tuple(c * .92 for c in col) if i < 3 else (.62, .58, .50), chunks=[95, 190, 90, 100][i], timbers=8, step=[.9, .7, .85, .85][i], bricks=[16, 50, 0, 24][i])
        # girders stabbed into the heap
        for px, py, rx, ry, hh in piles[:1]:
            for k in range(3):
                a = g.uniform(0, TAU)
                L = g.uniform(3, 5)
                b = Vector((px + math.cos(a) * 1.6, py - 1.5 + math.sin(a) * 1.6, hh * .5))
                e = b + Vector((math.cos(a + 2.4) * .7, math.sin(a + 2.4) * .4, .75)) * L
                rn.ibeam(m, [b, b.lerp(e, .55) + Vector((.15, .1, 0)), e], .30, .2, .04)
        burns = [[((5.8, 7, 11.5), (3.4, 5, 4.2)), ((-3, 2, 17), (4, 6, 4))], [((5.5, 2, 9), (3, 5, 4.5))], [((-6.5, 7, 13), (3, 6, 5.5)), ((7, 7, 9), (2.6, 5, 4))],
                 [((0, 6.5, 13), (6.5, 3, 6)), ((-6, 0, 12), (3, 5, 6.5)), ((5, -6, 9), (4, 3, 7)), ((0, 0, 6), (5, 5, 6))]][i]
        for c, r in burns:
            rn.scorch(m, c, r, .88, .35)
        m.export_opts = dict(ao_dist=2.5, rays=14, weighted=False)
        return m
    return make


def skyline_ruin(i):
    """Broken twin of a skyline tower. Closed cheap facades below, a real hollow frame above."""
    def make():
        m = Model(f"tower_{i}_ruin")
        g = m.rng
        w, h, c = [(24, 78, "#7d5b4e"), (20, 62, "#6c7276"), (28, 52, "#8a8577"), (18, 92, "#5d6a72")][i]
        d, fl, mat, S = w * .9, int(h / 4), "plaster" if i != 1 else "concrete", rn.smooth01
        ch = h / fl
        rough = lambda p: rn.nz(p, .12, i * 11) * 6 + rn.nz(p, .33, i * 11 + 5) * 3.5
        Fs, keep = None, 8
        if i == 0:      # sliced off along a slope
            F = lambda p: h + 1 - 40 * S((p[0] * .8 - p[1] * .55 + 9) / 22) - p[2] + rough(p) * 1.1
            keep = 9
        elif i == 1:    # shot through, the top leaning over the hole
            F = lambda p: min(h + 1 - 11 * S((p[1] + p[0] * .4 + 3) / 9) - p[2] + rough(p),
                              math.sqrt(((p[0] - .8) / 12.2) ** 2 + ((p[1] + .5) / 11.0) ** 2 + ((p[2] - 39) / 9.5) ** 2) * 10 - 10 + rough(p) * .4)
            keep = 7
        elif i == 2:    # skin blown off, bare floors and columns
            Fs = lambda p: h + 1 - 21 * S((p[0] + 3) / 11) * S((p[1] + 8) / 9) - p[2] + rough(p) * .8
            F = lambda p: min(Fs(p) - 1, 24 + 15 * S((-p[0] - 9) / 3) * S((p[1] - 4) / 4) - p[2] + rough(p) * 1.1)
            keep = 5
        else:           # split crown: two prongs of different height
            F = lambda p: h + 1 - 41 * math.exp(-((p[1] - 1.2 + p[0] * .25) / 3.4) ** 2) - 19 * S((p[1] - 2) / 4) - p[2] + rough(p) * 1.05
            keep = 13
        z0 = keep * ch
        kw = dict(mat=mat, color=rgb(c), win=(.6, .5), depth=.35, frames=False, sill=False, broken=0, boarded=0, lit=1, lit_color=(0, 0, 0))   # black panes: a wake surface takes no dust
        m.wall(w, z0, 8, keep, (-w / 2, d / 2, 0), **kw)
        m.wall(w, z0, 8, keep, (w / 2, -d / 2, 0), (0, 0, 180), **kw)
        m.wall(d, z0, 7, keep, (w / 2, d / 2, 0), (0, 0, -90), **kw)
        m.wall(d, z0, 7, keep, (-w / 2, -d / 2, 0), (0, 0, 90), **kw)
        ed = rn.ruined_block(m, w, d, h, 8, 7, fl, 0, 0, (.6, .5), F, Fs, (mat, rgb(c)), inside=("concrete", (.42, .41, .39)), rim=("concrete", rn.RAW), floor=("concrete", rn.CONC_D),
                             thick=.55, step=2.6, slab_step=[3.4, 3.4, 3.4, 4.2][i], slab_t=.5, z0=z0, columns=(3, 2), bars=0, joists=0, boarded=0, shards=0, frames=False, partition=False, coarse=.8, sag=1.6, loose=True)
        core = lambda p: (Fs or F)(p) + 3 + rough(p) * .5   # lift shaft
        for sx, sy, L, yaw in ((0, d * .13, w * .3, 0), (0, -d * .13, w * .3, 180), (w * .15, 0, d * .26, -90), (-w * .15, 0, d * .26, 90)):
            X = Vector((math.cos(R(yaw)), math.sin(R(yaw)), 0))
            rn.ragged(m, rn.grid(-L / 2, L / 2, z0, h + 3, 3.4), lambda u, v: Vector((sx, sy, v)) + X * u, (-X.y, X.x, 0), .4, core, ("concrete", rn.CONC_D), ("concrete", (.3, .3, .29)), ("concrete", rn.RAW))
        # bent steel and hanging plates along the break
        ed = [e for e in ed if abs(e[0].x) > w * .3 or abs(e[0].y) > d * .3]
        g.shuffle(ed)
        for k, (b, o) in enumerate(ed[:[16, 18, 20, 14][i]]):
            L = g.uniform(3, 7)
            if k % 3:
                s, t = Vector((-o.y, o.x, 0)) * g.uniform(-.5, .5), g.uniform(-.75, .3)
                rn.ibeam(m, [b - o * 1.5, b + (o + s * .2) * L * .3, b + (o * .6 + s * .5 + Vector((0, 0, t * .35))) * L, b + (o * .78 + s + Vector((0, 0, t))) * L], .6, .4, .09)
            else:   # a piece of floor hanging down on its steel
                with m.push(b + Vector((0, 0, -1.5)) + o * .3, (g.uniform(62, 84), 0, math.degrees(math.atan2(o.y, o.x)) + 90)):
                    rn.slab(m, g.uniform(3, 5), g.uniform(3, 4.5), .4, 1.6, .6, bars=0)
        if i == 0:
            m.beam((-w * .2, 0, h - 2), (-w * .2 - 5, 2, h + 11), .4, mat="rust", color=(.6, .5, .4))
        for k in range(3):
            a = g.uniform(0, TAU)
            rn.scorch(m, (math.cos(a) * w / 2, math.sin(a) * d / 2, g.uniform(.45, .8) * h), (w * .3, w * .3, h * .13), .85, .12)
        # lean: everything above the wound tips over, the base stays where the intact tower has it
        lean = [(0, 0, 0), (.0035, .0012, 34), (0, 0, 0), (-.0009, -.0016, 8)][i]
        if lean[2]:
            m.warp(lambda v: Vector((v.x + lean[0] * max(0, v.z - lean[2]) ** 2, v.y + lean[1] * max(0, v.z - lean[2]) ** 2, v.z)))
        m.export_opts = dict(ao_dist=4, rays=8, weighted=False)
        return m
    return make


def flower_stall():
    """A restored florist's handcart, with wire spokes and cut flowers in enamel pails."""
    m = Model("flower_stall")
    teal, oak, rim = rgb("#20756a"), rgb("#ae7043"), rgb("#503d32")
    for s in (-1, 1):
        x = .82 * s
        m.torus(.40, .038, (x, 0, .44), (0, 90, 0), color=rim)
        m.cyl(.075, .17, (x, 0, .44), axis="x", color=teal)
        for j in range(8):
            a = j * TAU / 16
            y, z = .39 * math.cos(a), .39 * math.sin(a)
            m.beam((x, y, .44 + z), (x, -y, .44 - z), .018, color=rim)
        m.box((.065, .065, 1.88), (s * .71, -.25, 1.39), mat="wood", color=oak)
        m.box((.065, .065, .62), (s * .67, -.38, .31), mat="wood", color=oak)
    m.box((1.51, .94, .40), (0, 0, .72), color=teal, bevel=.04)
    m.box((1.65, 1.05, .07), (0, 0, .94), mat="wood", color=oak, bevel=.015)
    m.text("ROSE CITY", .205, .025, (0, .49, .72), color=rgb("#ffdfa0"), wake=.2)
    for j in range(11):
        c = teal if j % 2 == 0 else rgb("#ffe6b6")
        for s in (-1, 1):
            m.box((.18, .90, .045), ((j - 5) * .18, s * .42, 2.22), (-s * 20, 0, 0), "fabric", c)
            m.box((.18, .03, .13), ((j - 5) * .18, s * .84, 2.00), mat="fabric", color=c)
    for j in range(6):
        x, y = (j % 3 - 1) * .50, -.18 if j < 3 else .25
        m.cyl(.12, .31, (x, y, 1.12), r2=.165, color=rgb("#91abac"), seg=12)
        for k in range(12):
            a = k * 2.4
            p = (x + .21 * math.cos(a), y + .19 * math.sin(a), m.rng.uniform(1.36, 1.61) + (.14 if j < 3 else 0))
            m.beam((x, y, 1.13), p, .009, color=rgb("#478032"))
            # Cupped petals fold around a golden centre. Lean each stem out from the pail.
            with m.push(p, (m.rng.uniform(-45, -12), m.rng.uniform(-28, 28), a * 57)):
                petals = rgb(["#ed6986", "#fbc456", "#fff3ce"][j % 3])
                m.ball(.026, (0, 0, .022), sub=1, color=rgb("#c56919"), wake=.23)
                for petal in range(6):
                    h = .033 + .024 * (petal % 2)
                    m.poly([(0, 0, 0), (.052, -.03, .012), (.074, -.023, h), (.081, 0, h + .01),
                            (.074, .023, h), (.052, .03, .012), (.05, 0, .008)],
                           [(0, 1, 6), (1, 2, 3, 6), (6, 3, 4, 5), (0, 6, 5)], rot=(0, 0, petal * 60),
                           two_sided=True, color=petals, wake=.13, smooth=True)
            m.poly([(0, 0, 0), (.06, -.031, .064), (.14, 0, .11), (.06, .031, .064), (.06, 0, .045)],
                   [(0, 1, 2, 4), (0, 4, 2, 3)], loc=(p[0] * .65 + x * .35, p[1] * .65 + y * .35, p[2] * .65 + 1.13 * .35),
                   rot=(0, 0, a * 57), color=rgb("#4e913a"), two_sided=True, wake=.045)
    return m


REG = {"commuter": commuter, "flower_stall": flower_stall, "steel_bridge": steel_bridge, "stag_sign": stag_sign, "mast": ship_memorial, "lamp": promenade_lamp, "bench": bench, "railing": railing,
       "tram": light_rail, "fountain": fountain, "mount_hood": hood}
REG.update({"string_lights": string_lights, "planter": planter, "cafe_set": cafe_set})
REG.update({f"food_cart_{i}": food_cart(i) for i in range(3)})
REG.update({f"old_town_{i}": old_town(i) for i in range(4)})
REG.update({f"tower_{i}": skyline(i) for i in range(4)})
REG.update({f"old_town_{i}_ruin": old_town_ruin(i) for i in range(4)})
REG.update({f"tower_{i}_ruin": skyline_ruin(i) for i in range(4)})
if __name__ == "__main__":
    os.makedirs("game/assets/models/cities/portland", exist_ok=True)
    main(REG, "game/assets/models/cities/portland")

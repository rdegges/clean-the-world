"""The salvage truck. Bed, wheels, load and the parts of its upgrades are separate, and truck.gd moves and shows them."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *
from robots import YELLOW, AMBER, DARK, GUN, OCHRE, bolts, hazard, piston
from trash_large import cab, lerp
from fits import fit

W = 2.3                          # m wide, without the wheels
WHEELS = {"FL": (-.98, 2.05), "FR": (.98, 2.05), "BL": (-.98, -1.55), "BR": (.98, -1.55)}
R0 = .50                         # of a wheel
HINGE = (0, -2.65, 1.12)         # the bed tips around it


def wheel(m, name, x, y):
    m.part(name, (x, y, R0))
    s = 1 if x > 0 else -1
    m.lathe([(.30, -.17), (.46, -.17), (R0, -.10), (R0, .10), (.46, .17), (.30, .17)], (x, y, R0), (0, 90, 0), "rubber", (.62, .60, .58), 20, dent=.008)
    for i in range(16):
        a = TAU * i / 16
        m.box((.32, .07, .05), (x, y + math.cos(a) * (R0 + .005), R0 + math.sin(a) * (R0 + .005)), (math.degrees(a) - 90, 0, 0), "rubber", (.5, .48, .46), smooth=False)
    m.cyl(.30, .30, (x, y, R0), axis="x", mat="rust", color=(.85, .72, .6), seg=14)
    m.cyl(.13, .40, (x, y, R0), axis="x", mat="steel", color=(.62, .6, .56), seg=10)
    bolts(m, [(x + s * .16, y + math.cos(TAU * i / 6) * .21, R0 + math.sin(TAU * i / 6) * .21) for i in range(6)], .025, "x")


def side(m, z0, z1, y0, y1, col, mat="paint"):
    """The four walls of a box without a lid, leaning out a little."""
    h = z1 - z0
    for s in (-1, 1):
        m.box((.06, y1 - y0, h), (s * 1.14, (y0 + y1) / 2, (z0 + z1) / 2), (0, s * 3, 0), mat, col, bevel=.012, cuts=3, dent=.022, dent_scale=1.6)
        n = 6
        for i in range(n):
            m.box((.07, .09, h * .98), (s * 1.19, lerp(y0 + .08, y1 - .08, i / (n - 1)), (z0 + z1) / 2), (0, s * 3, 0), mat, [c * .82 for c in col], bevel=.01)
    m.box((2.3, .06, h), (0, y1, (z0 + z1) / 2), mat=mat, color=col, bevel=.012, cuts=3, dent=.018)


def truck():
    m = Model("truck")
    body, cream, rusty = OCHRE, rgb("#c3b795"), ("rust", (.72, .6, .52))
    # frame, axles, tank, battery box
    for s in (-1, 1):
        m.box((.14, 6.0, .22), (s * .45, -.05, .78), mat="rust", color=(.55, .47, .42), smooth=False)
        m.box((.06, 1.15, .05), (s * 1.12, 2.05, 1.12), mat="paint", color=body, bevel=.02)
        for a in (-1, 1):
            m.box((.30, .05, .42), (s * 1.0, 2.05 + a * .62, .94), (a * 16, 0, 0), "paint", body, bevel=.015)
        m.box((.34, 1.15, .05), (s * .98, 2.05, 1.13), mat="paint", color=body, bevel=.02, cuts=2, dent=.012)
        m.box((.34, 1.25, .04), (s * .98, -1.55, 1.07), mat="rust", color=(.6, .5, .44), bevel=.01)
        m.sheet(.36, .38, (s * .98, -2.28, .62), (90, 0, 0), "rubber", (.4, .4, .4), 3, .02)
    for y in (2.05, -1.55):
        m.cyl(.085, 1.7, (0, y, R0), axis="x", mat="rust", color=(.55, .47, .42), seg=10)
        m.ball(.19, (0, y, R0), mat="rust", color=(.5, .43, .38), sub=2)
    m.cyl(.27, 1.0, (.93, .30, .74), axis="y", mat="steel", color=(.62, .6, .56), seg=16, bevel=.03)
    for y in (0, .6):
        m.torus(.275, .018, (.93, y, .74), (90, 0, 0), mat="rust", color=(.7, .6, .5), seg=16, tseg=4)
    m.box((.46, .85, .44), (-.93, .30, .76), mat="paint", color=DARK, bevel=.03)
    hazard(m, .8, .12, (-1.165, .30, .86), (0, 0, 90), 5, .02)
    # cab: two colors of doors, because it is put together from finds
    f = cab(m, (0, 1.10, 0), 2.2, 1.75, .92, 1.78, 2.72, .30, ("paint", body), ("paint", cream))
    G = ("plastic", (.10, .13, .14))
    m.box((1.86, .03, .74), (0, 2.68, 2.24), (17, 0, 0), *G, gloss=.95, smooth=False)
    for s in (-1, 1):
        m.box((.03, .60, .60), (s * 1.055, 2.16, 2.20), (0, -s * 5, 0), *G, gloss=.95, smooth=False)
        m.box((.03, .56, .60), (s * 1.055, 1.46, 2.20), (0, -s * 5, 0), *G, gloss=.95, smooth=False)
        m.box((.05, .16, .035), (s * 1.115, 1.70, 1.62), mat="steel", color=(.7, .7, .7), bevel=.01)
        m.tube([(s * 1.08, 2.62, 2.30), (s * 1.40, 2.78, 2.28), (s * 1.40, 2.78, 1.95)], .02, "steel", GUN, 6, False)
        m.box((.20, .06, .40), (s * 1.40, 2.78, 2.02), mat="plastic", color=(.12, .12, .12), bevel=.02)
        m.box((.50, .30, .05), (s * 1.02, 1.52, .62), mat="steel", color=(.55, .53, .5), smooth=False)
    m.box((1.5, .02, .62), (0, 1.075, 2.18), mat="plastic", color=(.10, .13, .14), gloss=.9, smooth=False)
    # short nose with a grille, lamps and a bumper
    m.box((1.72, .85, .82), (0, 3.18, 1.30), mat="paint", color=body, bevel=.10, seg=2, cuts=2, dent=.02)
    m.box((1.40, .82, .05), (0, 3.18, 1.73), mat="paint", color=cream, bevel=.02)
    m.box((1.10, .05, .52), (0, 3.61, 1.34), mat="plastic", color=(.05, .05, .05), bevel=.01)
    for i in range(5):
        m.box((1.06, .05, .035), (0, 3.64, 1.14 + i * .10), mat="steel", color=(.62, .6, .56), smooth=False)
    m.box((2.36, .20, .30), (0, 3.72, .80), mat="steel", color=(.55, .53, .5), bevel=.05, cuts=2, dent=.02)
    hazard(m, 1.0, .20, (0, 3.83, .80), (0, 0, 0), 6, .02)
    for s in (-1, 1):
        m.cyl(.15, .10, (s * .71, 3.62, 1.30), axis="y", mat="steel", color=(.7, .7, .7), seg=16, bevel=.02)
        m.cyl(.125, .04, (s * .71, 3.68, 1.30), axis="y", mat="plastic", color=(1.0, .88, .62), seg=16, emit=.75)
        m.cyl(.07, .05, (s * .98, 3.80, .94), axis="y", mat="plastic", color=AMBER, seg=10, emit=.5)
        m.box((.26, .04, .10), (s * .85, -3.0, .84), mat="plastic", color=(1, .12, .08), bevel=.01, emit=.6)
    m.box((2.1, .10, .20), (0, -2.94, .82), mat="rust", color=(.6, .5, .44), bevel=.02)
    # exhaust stack, roof lamps, charging coil for robots on the left side
    m.cyl(.07, 1.9, (.86, .98, 2.0), mat="rust", color=(.9, .75, .65), seg=10)
    m.cyl(.10, 1.0, (.86, .98, 1.9), mat="steel", color=(.55, .53, .5), seg=12)
    m.box((1.3, .10, .10), (0, 2.30, 2.84), mat="paint", color=DARK, bevel=.02)
    for i in range(4):
        m.cyl(.075, .06, (-.51 + i * .34, 2.37, 2.85), axis="y", mat="plastic", color=(1.0, .88, .62), seg=10, emit=.55)
    for i in range(3):
        m.torus(.13, .022, (-1.18, .02 + i * .28, .74), (0, 90, 0), mat="plastic", color=(.3, .85, .9), seg=14, tseg=5, emit=.6)
    piston(m, (0, -.55, .92), (0, .40, 1.10), .07)
    for i in WHEELS:
        wheel(m, "Wheel" + i, *WHEELS[i])
    # bed
    m.part("Bed", HINGE)
    m.box((2.28, 3.70, .10), (0, -.90, 1.16), mat="steel", color=(.46, .43, .40), bevel=.015, cuts=3, dent=.012)
    for i in range(5):
        m.box((2.2, .12, .10), (0, -2.45 + i * .78, 1.07), mat="rust", color=(.55, .47, .42), smooth=False)
    side(m, 1.20, 1.98, -2.72, .93, rgb("#5f6f63"))
    m.box((2.3, .75, .05), (0, 1.02, 2.02), (-10, 0, 0), "paint", rgb("#5f6f63"), bevel=.015)      # guard above the cab
    m.part("Gate", (0, -2.74, 1.96))
    m.box((2.26, .06, .76), (0, -2.75, 1.58), mat="paint", color=rgb("#7c5a3a"), bevel=.012, cuts=3, dent=.02)
    hazard(m, 1.8, .18, (0, -2.79, 1.50), (0, 0, 180), 8, .02)
    m.part("Sides", HINGE)
    side(m, 1.98, 2.50, -2.72, .90, cream)
    m.box((2.26, .06, .50), (0, -2.75, 2.24), mat="paint", color=cream, bevel=.012, cuts=2, dent=.02)
    # load: a mound of scrap, raised by the game as it fills up
    m.part("Load", (0, -.90, 1.20))
    g = m.rng
    m.hull([(x * 1.08, -.9 + y * 1.78, 1.20 + z) for x, y, z in [(-1, -1, 0), (1, -1, 0), (-1, 1, 0), (1, 1, 0), (-1, -1, .42), (1, -1, .45), (-1, 1, .44), (1, 1, .40), (-.5, -.4, .72), (.4, .35, .78), (0, 0, .82)]],
           mat="rust", color=(.42, .36, .32), smooth=False)
    pal = [("rust", (.85, .72, .62)), ("steel", (.7, .68, .64)), ("plastic", rgb("#4f88a5")), ("plastic", rgb("#b9b4a6")), ("paint", rgb("#8c3b2c")), ("wood", (.75, .62, .46)), ("plastic", rgb("#2f6b46"))]
    for i in range(80):
        x, y = g.uniform(-.98, .98), g.uniform(-1, 1)
        z = 1.20 + lerp(.44, .80, max(0, 1 - max(abs(x), abs(y)))) + g.uniform(-.03, .06)
        mat, col = pal[g.randrange(len(pal))]
        r = (g.uniform(-40, 40), g.uniform(-40, 40), g.uniform(0, 180))
        at = (x * .98, -.9 + y * 1.68, z)
        if i % 4 == 0:
            m.cyl(g.uniform(.04, .10), g.uniform(.25, .6), at, (r[0] + 70, r[1], r[2]), mat=mat, color=col, seg=8)
        else:
            m.box((g.uniform(.14, .42), g.uniform(.12, .34), g.uniform(.03, .14)), at, r, mat, col, cuts=1, dent=.03, vary=.15)
    # plows
    for t, (w, h, col) in enumerate([(2.7, .72, rgb("#8d8a82")), (3.1, 1.05, rgb("#c9a227"))], 1):
        m.part(f"Plow{t}", (0, 3.8, .5))
        n = 7
        for i in range(n):
            a0, a1 = R(-28 + 70 * i / n), R(-28 + 70 * (i + 1) / n)
            p = [(4.95 - math.cos(a) * .85, .12 + h * (math.sin(a) + .47) / 1.14) for a in (a0, a1)]
            m.beam((0, p[0][0], p[0][1]), (0, p[1][0], p[1][1]), .06, .06, "steel", (.3, .3, .3))
            q = [Vector((s * w / 2, y - abs(s) * 0, z)) for (y, z) in p for s in (-1, 1)]
            m.poly(q, [[0, 1, 3, 2]], "paint", col, two_sided=True)
        m.box((w, .10, .10), (0, 4.20, .10), mat="steel", color=(.75, .74, .7), bevel=.02)
        for s in (-1, 1):
            m.beam((s * .5, 3.75, .72), (s * .7, 4.15, .55), .10, .12, "paint", DARK)
            m.box((.06, .45, h), (s * w / 2, 4.32, .12 + h / 2), mat="steel", color=(.5, .48, .45), bevel=.02)
        if t == 2:
            for i in range(7):
                m.lathe([(.07, 0), (.05, .12), (0, .30)], (-1.35 + i * .45, 4.30, .12), (-90, 0, 0), color=(.78, .79, .82), seg=8, gloss=.35)
    m.export_opts = dict(ao_dist=.6, ao_floor=.3)
    return m


def equipment(m):
    fit(m, "f_chassis", 1, "Body")
    for s in (-1, 1):
        m.box((.18, 5.8, .18), (s*1.08, .35, .94), color=GUN, bevel=.03)
    modules = [
        ('f_mag', 1, 0, 0),
        ('f_side', 1, 0, 1),
        ('f_coil', 1, 0, 2),
        ('f_crusher', 1, 0, 3),
        ('f_pulse', 1, 0, 4),
        ('f_vortex', 1, 0, 5),
        ('f_dock', 1, 1, 0),
        ('f_docks', 5, 1, 1),
        ('f_deploy', 1, 1, 2),
        ('f_scavenge', 1, 1, 3),
        ('f_break', 1, 1, 4),
        ('f_fly', 1, 1, 5),
        ('f_hive', 1, 1, 6),
        ('f_ram', 1, 2, 0),
        ('f_jaw', 1, 2, 1),
        ('f_gun', 1, 2, 2),
        ('f_bomb', 1, 2, 3),
        ('f_cluster', 1, 2, 4),
        ('f_sonic', 1, 2, 5),
        ('f_siege', 1, 2, 6),
        ('f_spring', 1, 3, 0),
        ('f_compact', 1, 3, 1),
        ('f_trailer', 1, 3, 2),
        ('f_sort', 1, 3, 3),
        ('f_press', 1, 3, 4),
        ('f_factory', 1, 3, 5),
        ('f_gps', 1, 4, 0),
        ('f_summon', 1, 4, 1),
        ('f_auto', 1, 4, 2),
        ('f_second', 1, 4, 3),
        ('f_loader', 1, 4, 4),
        ('f_route', 1, 4, 5),
        ('f_fleet', 1, 4, 6),
        ('f_implosion', 1, 5, 0),
        ('f_mdrone', 1, 5, 1),
        ('f_botbomb', 1, 5, 2),
        ('f_vacuum', 1, 5, 3),
        ('f_convoy', 1, 5, 4),
        ('f_artillery', 1, 5, 5),
    ]
    for key, ranks, group, step in modules:
        for rank in range(ranks):
            fit(m, key, rank + 1, "Body")
            if group == 0:
                for s in (-1, 1):
                    y = 3.55 - step * .49
                    m.cyl(.235, .19, (s*1.23, y, 1.25), axis="x", color=GUN, seg=12)
                    m.cyl(.17, .22, (s*1.23, y, 1.25), axis="x", color=(.1,.85,1), seg=12, emit=.8)
            elif group == 1 and step < 2:
                i = step + rank
                x, y = (-1 if i%2 == 0 else 1)*1.37, -.3 - (i//2)*.94
                m.box((.54,.82,.12), (x,y,1.62), color=GUN, bevel=.03)
                m.box((.50,.62,.05), (x,y,1.70), color=AMBER, emit=.6)
            elif group == 2 and step < 2:
                for s in (-1,1):
                    m.box((.85,.25,.22), (s*.56,3.76,.84+step*.26), color=YELLOW, bevel=.04)
            elif group == 2:
                y = 1.64+(step-2)*.47
                m.cyl(.31,.52,(0,y,3.08),axis="y",color=GUN,seg=16)
                m.cyl(.34,.10,(0,y+.20,3.08),axis="y",color=AMBER,seg=16)
                if step == 2:
                    m.box((.95,.74,.32),(0,y,2.87),color=DARK,bevel=.08)
            elif group in (1,4):
                x = -1 if group == 1 else 1
                y = 1.15 + (step-2 if group == 1 else step)*.22
                m.cyl(.082,.42,(x*.74,y,2.94),color=GUN,seg=8)
                m.cyl(.085,.10,(x*.74,y,3.18),color=(.3,1,.55),seg=8,emit=.8)
            else:
                x = -1 if group == 3 else 1
                y = -.16-step*.47
                m.box((.18,.36,.32),(x*1.22,y,2.42),color=YELLOW if group==3 else GUN,bevel=.035)
                m.box((.21,.24,.08),(x*1.22,y,2.46),color=(.1,.85,1),emit=.7)


def fit_truck():
    """One new part for each rank of a Fleet upgrade, see fits.py."""
    m = Model("fit_truck")
    m.part("Bed", HINGE)
    woods = [rgb("#8a6a44"), rgb("#4f88a5"), rgb("#c3b795"), rgb("#8c3b2c")]
    for i in range(8):           # boards that make the bed wider at its top, one pair after the other
        y = .60 - i * .45
        fit(m, "f_bed", i + 1, "Bed")
        for s in (-1, 1):
            m.box((.05, .41, .34), (s * 1.32, y, 2.10), (0, s * 14, 0), "wood" if i % 4 == 0 else "paint", woods[i % 4], bevel=.012, cuts=1, dent=.012)
            m.beam((s * 1.20, y, 1.62), (s * 1.31, y, 2.06), .06, .05, "steel", GUN)
            bolts(m, [(s * 1.36, y + d, 2.18) for d in (-.13, .13)], .022, "x")
    for i in range(6):           # polished pipes along the nose
        fit(m, "f_motor", i + 1, "Body")
        for s in (-1, 1):
            y = 2.86 + i * .13
            m.tube([(s * .84, y, 1.56), (s * 1.02, y - .02, 1.50), (s * 1.06, y - .12, 1.24), (s * 1.06, 2.70 - i * .02, 1.16 - i * .012)], .042, "steel", (.95, .82, .60), 8, True)
            m.cyl(.055, .04, (s * .87, y, 1.56), axis="x", color=(.93, .93, .95), seg=10, gloss=.4)
    for i in range(5):           # shovels between the wheels
        fit(m, "f_scoop", i + 1, "Body")
        for s in (-1, 1):
            y = .74 - i * .34
            m.box((.05, .30, .42), (s * 1.30, y, .44), (0, -s * 32, s * 14), "paint", YELLOW if i % 2 == 0 else DARK, bevel=.01, cuts=1, dent=.01)
            m.beam((s * .70, y, .82), (s * 1.24, y, .52), .05, .05, "steel", GUN)
            m.box((.06, .30, .04), (s * 1.42, y, .24), (0, -s * 32, s * 14), color=(.8, .8, .82))
    equipment(m)
    fit(m, "f_plow", 1, "Body")
    for s in (-1, 1):
        piston(m, (s * .62, 3.45, 1.02), (s * .66, 4.02, .66), .055)
    fit(m, "f_plow", 2, "Body")
    for s in (-1, 1):
        m.cyl(.09, .05, (s * .82, 2.30, 2.80), color=DARK, seg=12)
        m.lathe([(.075, 0), (.07, .11), (.03, .15)], (s * .82, 2.30, 2.82), mat="plastic", color=AMBER, seg=12, emit=.8)
    m.export_opts = dict(ground=False, ao_dist=.12, rays=12, ao_floor=.45)
    return m


def truck_bay():
    """A slab with stripes, low enough to walk over, and a sign at its front end."""
    m = Model("truck_bay")
    m.box((4.2, 9.4, .10), (0, 0, .02), mat="concrete", color=(.62, .60, .57), bevel=.03, cuts=3, dent=.008)
    for s in (-1, 1):
        for i in range(12):
            m.box((.16, .46, .012), (s * 1.86, -4.2 + i * .76, .074), (0, 0, 0), "paint", YELLOW if i % 2 else (.10, .10, .10), smooth=False)
        m.box((.30, 1.2, .22), (s * 1.55, 3.9, .16), mat="rust", color=(.7, .6, .5), bevel=.04)      # stops for the wheels
        m.cyl(.07, 1.1, (s * 2.25, -4.4, .55), mat="paint", color=YELLOW, seg=12, bevel=.02)
        m.cyl(.074, .16, (s * 2.25, -4.4, .85), mat="paint", color=(.08, .08, .08), seg=12)
    for i in range(3):
        m.prism([(-.7, -.32), (0, .32), (.7, -.32), (.7, -.02), (0, .62), (-.7, -.02)], .012, (0, -2.4 + i * 1.5, .074), color=YELLOW, smooth=False)
    m.tube([(2.45, 4.4, 0), (2.45, 4.4, 2.9)], .06, "rust", (.7, .6, .5), 8, False)
    m.box((1.3, .06, .62), (2.45, 4.34, 2.55), mat="paint", color=rgb("#2d4a46"), bevel=.02, cuts=1, dent=.015)
    m.text("TRUCK", .34, .02, (2.45, 4.30, 2.54), (0, 0, 180), color=(.92, .88, .76))
    m.export_opts = dict(ground=False, ao_dist=.3, ao_floor=.4)
    return m


if __name__ == "__main__":
    main({"truck": truck, "truck_bay": truck_bay, "fit_truck": fit_truck}, "game/assets/models/robots")

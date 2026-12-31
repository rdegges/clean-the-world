"""HOD-7 (the player) and the helper bots."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *

OCHRE, DARK, GUN = rgb("#b5762a"), rgb("#3a3a3c"), rgb("#77797c")
AMBER = (1.0, .56, .16)


def bolts(m, pts, r=.016, axis="y", col=GUN):
    for p in pts:
        m.cyl(r, .022, p, axis=axis, seg=6, color=col, smooth=False)


def piston(m, a, b, r=.035):
    a, b = Vector(a), Vector(b)
    c = a.lerp(b, .55)
    m.tube([a, c], r, "paint", DARK, 10, False)
    m.tube([c, b], r * .55, "steel", (.95, .95, .95), 8, False, gloss=.6)
    for p in (a, b):
        m.ball(r * 1.15, p, mat="steel", color=GUN, sub=1)


# ---- HOD-7 -----------------------------------------------------------------------------------
# The robot is three modules, each with tiers 0..4: body (hips, torso, head, legs), arms and hopper.
# Any mix must fit. The body file carries sockets (SockArmL/R, SockHopper); robot_parts.gd hangs the
# other modules there and scales them by socket height / own pivot height. So module tier n is drawn
# for body tier n, with the same pivot height.
TUNGSTEN, YELLOW, RED = (.78, .79, .82), rgb("#c9a227"), rgb("#7c2f22")
COPPER, HOT = (.86, .47, .26), (1.0, .44, .10)
SHOULDER = [1.50, 1.63, 1.80, 1.99, 2.18]
MOUNT = [(.37, 1.14), (.42, 1.23), (.47, 1.36), (.53, 1.49), (.59, 1.62)]   # hopper socket: distance behind, height


def socket(m, name, at, parent=None):
    cur = m.cur
    m.part(name, m.xf @ Vector(at), parent)
    m.cur = cur


def hazard(m, w, h, loc, rot=(0, 0, 0), n=5, t=.03):
    """Black band with yellow slashes, facing +Y."""
    with m.push(loc, rot):
        m.box((w, t, h), color=(.12, .12, .12), bevel=.006)
        c, k = w / n, h * .30
        for i in range(n):
            x = c * (i + .5) - w / 2
            m.prism([(x - c * .24 - k, -h * .47), (x + c * .20 - k, -h * .47), (x + c * .20 + k, h * .47), (x - c * .24 + k, h * .47)], .012, (0, t / 2, 0), (90, 0, 0), color=YELLOW, smooth=False)


def spike(m, r, h, loc, rot, col=TUNGSTEN, seg=8):
    m.cyl(r * 1.35, h * .16, loc, rot, color=DARK, seg=seg, smooth=False)
    m.lathe([(r, 0), (r * .82, h * .35), (0, h)], loc, rot, color=col, seg=seg, gloss=.35)


def nozzle(m, r, h, loc, rot, emit=.7):
    """Rocket bell. It opens towards local -Z."""
    with m.push(loc, rot):
        m.lathe([(r * .55, h * .5), (r * .5, h * .2), (r * .72, -h * .1), (r, -h * .5), (r * .9, -h * .5), (r * .6, -h * .1), (r * .4, h * .1)][::-1],
                color=(.42, .41, .42), seg=16, cap=False)
        m.cyl(r * .62, h * .45, (0, 0, h * .55), color=DARK, bevel=.015, seg=14)
        m.cyl(r * .62, .02, (0, 0, -h * .05), mat="plastic", color=AMBER, seg=14, emit=emit)


def stack(m, r, pts, flare=1.3):
    """Exhaust pipe with a flared, sooty tip."""
    m.tube(pts, r, "rust", (.9, .8, .7), 10)
    d = (Vector(pts[-1]) - Vector(pts[-2])).normalized()
    e = [math.degrees(x) for x in d.to_track_quat("Z", "Y").to_euler()]
    m.cyl(r * flare, r * 1.8, Vector(pts[-1]) + d * r * .5, e, mat="rust", color=(.5, .45, .4), seg=12, r2=r * flare * 1.1)
    m.cyl(r * flare * .85, r * .1, Vector(pts[-1]) + d * r * 1.42, e, color=(.02, .02, .02), seg=12)


def body_0(m):
    # --- hips -------------------------------------------------------------
    m.part("Hips", (0, 0, .86))
    m.box((.50, .40, .20), (0, 0, .86), color=DARK, bevel=.04, seg=2)
    m.cyl(.17, .60, (0, 0, .82), axis="x", color=GUN, bevel=.03, seg=18)
    m.box((.24, .12, .20), (0, .20, .80), color=OCHRE, bevel=.03, taper=(1.2, 1))
    m.box((.30, .10, .16), (0, -.21, .84), mat="rust", color=DARK, bevel=.02)
    # --- torso ------------------------------------------------------------
    m.part("Torso", (0, 0, .96), "Hips")
    m.cyl(.20, .16, (0, 0, .99), mat="rubber", color=(.8, .8, .8), seg=18)
    for i in range(3):
        m.torus(.205, .022, (0, 0, .945 + i * .045), color=(.9, .9, .9), seg=18, tseg=6)
    m.prism([(-.30, 1.02), (.30, 1.02), (.47, 1.26), (.50, 1.52), (.38, 1.70), (-.38, 1.70), (-.50, 1.52), (-.47, 1.26)],
            .56, (0, .0, 0), (90, 0, 0), color=OCHRE, bevel=.045, seg=2)
    # chest plating, vents and the reactor window
    m.prism([(-.24, 1.10), (.24, 1.10), (.36, 1.30), (.33, 1.52), (-.33, 1.52), (-.36, 1.30)], .08, (0, .295, 0), (90, 0, 0),
            color=[c * .86 for c in OCHRE], bevel=.02)
    m.box((.30, .05, .17), (.10, .34, 1.40), color=DARK, bevel=.015)
    for i in range(5):
        m.box((.26, .03, .014), (.10, .365, 1.335 + i * .032), (30, 0, 0), mat="steel", color=GUN, smooth=False)
    m.cyl(.075, .05, (-.19, .335, 1.40), axis="y", color=GUN, bevel=.012, seg=16)
    m.cyl(.052, .03, (-.19, .355, 1.40), axis="y", mat="plastic", color=AMBER, seg=16, emit=.45)
    for a in range(3):
        m.box((.115, .012, .010), (-.19, .375, 1.40), (0, a * 60, 0), mat="steel", color=DARK, smooth=False)
    m.box((.40, .035, .05), (0, .34, 1.20), mat="paint", color=(.12, .12, .12), bevel=.008)
    for i in range(6):
        m.box((.034, .008, .058), (-.165 + i * .066, .362, 1.20), (0, 32, 0), color=rgb("#c9a227"), smooth=False)
    bolts(m, [(x, .34, z) for x, z in ((-.21, 1.13), (.21, 1.13), (-.31, 1.30), (.31, 1.30), (-.29, 1.49), (.29, 1.49))])
    m.text("HOD-7", .085, .012, (.12, .343, 1.265), color=(.10, .09, .08))
    for s in (-1, 1):   # shoulder yokes, ribs, exhausts
        m.cyl(.19, .20, (s * .53, 0, 1.50), axis="x", color=DARK, bevel=.03, seg=20)
        m.box((.05, .40, .30), (s * .475, 0, 1.24), (0, s * 12, 0), mat="rust", color=(.8, .7, .6), bevel=.015)
        for i in range(3):
            m.box((.03, .34, .025), (s * .505, 0, 1.17 + i * .06), (0, s * 12, 0), mat="steel", color=GUN)
        m.tube([(s * .30, -.22, 1.62), (s * .36, -.34, 1.70), (s * .37, -.36, 1.86), (s * .37, -.37, 2.0)], .042, "rust", (.9, .8, .7), 10)
        m.cyl(.055, .07, (s * .37, -.37, 2.02), mat="rust", color=(.5, .45, .4), seg=10, r2=.06)
        m.tube([(s * .16, .22, 1.66), (s * .20, .34, 1.62), (s * .30, .34, 1.56)], .018, "rubber", (.9, .9, .9))
    # collar + roll bar the head tucks behind
    m.cyl(.20, .10, (0, .08, 1.73), color=DARK, bevel=.02, seg=18)
    m.tube([(-.34, -.05, 1.68), (-.32, -.08, 1.90), (-.18, -.09, 2.00), (.18, -.09, 2.00), (.32, -.08, 1.90), (.34, -.05, 1.68)],
           .026, "paint", rgb("#c9a227"), 8)
    # backpack frame
    m.box((.62, .10, .60), (0, -.32, 1.36), color=DARK, bevel=.025)
    for s in (-1, 1):
        m.box((.06, .30, .06), (s * .27, -.48, 1.10), mat="steel", color=GUN, bevel=.01)
    m.cyl(.085, .44, (0, -.40, 1.03), axis="x", mat="paint", color=rgb("#7c2f22"), bevel=.03, seg=14)
    # --- head -------------------------------------------------------------
    m.part("Head", (0, .10, 1.78), "Torso")
    m.cyl(.095, .10, (0, .10, 1.79), mat="rubber", color=(.9, .9, .9), seg=14)
    m.prism([(-.23, 1.83), (.23, 1.83), (.25, 1.93), (.18, 2.04), (-.18, 2.04), (-.25, 1.93)], .36, (0, .13, 0), (90, 0, 0),
            color=OCHRE, bevel=.03, seg=2)
    m.box((.42, .06, .13), (0, .315, 1.925), color=(.11, .11, .115), bevel=.02)
    m.box((.46, .16, .03), (0, .34, 2.012), (-9, 0, 0), color=DARK, bevel=.01)          # brow
    m.cyl(.078, .09, (-.075, .35, 1.925), axis="y", color=GUN, bevel=.012, seg=20)       # main eye
    m.torus(.062, .010, (-.075, .398, 1.925), (90, 0, 0), mat="steel", color=DARK, seg=20, tseg=6)
    m.cyl(.030, .05, (.105, .345, 1.945), axis="y", color=GUN, bevel=.006, seg=12)
    m.cyl(.020, .012, (.105, .374, 1.945), axis="y", mat="plastic", color=(.9, .2, .1), seg=10, emit=.5)
    for i in range(3):
        m.box((.05, .012, .008), (.105, .348, 1.872 + i * .015), color=GUN, smooth=False)
    for s in (-1, 1):
        m.cyl(.07, .05, (s * .255, .10, 1.93), axis="x", color=DARK, bevel=.012, seg=14)
    m.tube([(.255, .04, 1.96), (.27, .01, 2.12), (.26, -.05, 2.36)], .008, "steel", GUN, 5)
    m.ball(.016, (.26, -.05, 2.36), mat="plastic", color=(1, .15, .08), sub=1, emit=.8)
    m.part("Eye", (-.075, .40, 1.925), "Head")
    m.ball((.056, .022, .056), (-.075, .398, 1.925), mat="plastic", color=AMBER, sub=2, emit=.9)
    # --- legs -------------------------------------------------------------
    for s, S in ((-1, "L"), (1, "R")):
        x = s * .27
        m.part("Thigh" + S, (x, 0, .82), "Hips")
        m.cyl(.135, .17, (x, 0, .82), axis="x", color=DARK, bevel=.025, seg=18)
        m.box((.19, .24, .30), (x, .01, .66), color=OCHRE, bevel=.04, seg=2, taper=(1.05, 1.1))
        piston(m, (x, -.15, .78), (x, -.13, .50), .032)
        m.part("Shin" + S, (x, 0, .48), "Thigh" + S)
        m.cyl(.10, .21, (x, 0, .48), axis="x", mat="steel", color=GUN, bevel=.02, seg=16)
        m.box((.20, .23, .32), (x, 0, .31), color=DARK, bevel=.03, taper=(.8, .8))
        m.box((.17, .05, .26), (x, .12, .33), (-6, 0, 0), color=OCHRE, bevel=.015)
        for sy in (-1, 1):
            m.tube([(x + s * .11, sy * .06, .44), (x + s * .12, sy * .07, .18)], .018, "steel", (.9, .9, .9), 8, False)
        m.part("Foot" + S, (x, 0, .14), "Shin" + S)
        m.cyl(.07, .24, (x, 0, .14), axis="x", mat="steel", color=GUN, seg=14)
        m.box((.30, .46, .12), (x, .05, .075), color=DARK, bevel=.035, seg=2, taper=(.82, .8))
        m.box((.31, .13, .10), (x, .245, .065), mat="steel", color=GUN, bevel=.025)
        for i in range(5):
            m.box((.29, .035, .025), (x, -.13 + i * .09, .012), mat="rubber", color=(.7, .7, .7))

    socket(m, "SockArmL", (-.66, 0, 1.50), "Torso")
    socket(m, "SockArmR", (.66, 0, 1.50), "Torso")
    socket(m, "SockHopper", (0, -.37, 1.14), "Torso")
    socket(m, "SockBelt", (0, .26, .80), "Hips")


#       hip   knee  ankle leg x bulk  waist top   neck  head  shoulder x, half width, half depth, waist half width
BODY = [None,
        (.93, .52, .16, .30, 1.18, 1.04, 1.84, 1.92, 1.05, .72, .56, .32, .33),
        (1.02, .57, .18, .34, 1.45, 1.15, 2.03, 2.09, 1.12, .79, .63, .37, .38),
        (1.12, .62, .21, .39, 1.72, 1.27, 2.24, 2.28, 1.20, .87, .70, .43, .43),
        (1.22, .68, .24, .44, 2.00, 1.39, 2.46, 2.47, 1.30, .96, .78, .49, .48)]


def body_n(m, t):
    hip, knee, ankle, lx, g, waist, top, neck, hs, sx, hw, d, cw = BODY[t]
    sh, k = SHOULDER[t], SHOULDER[t] / 1.5
    Z = lambda u: waist + (top - waist) * u
    # --- hips -------------------------------------------------------------
    m.part("Hips", (0, 0, hip))
    m.box((lx * 1.75, .40 * k, .22 * k), (0, 0, hip), color=DARK, bevel=.045, seg=2)
    m.cyl(.17 * k, lx * 2.1, (0, 0, hip - .04), axis="x", color=GUN, bevel=.03, seg=18)
    m.box((.28 * k, .13 * k, .26 * k), (0, .21 * k, hip - .07 * k), color=OCHRE, bevel=.03, taper=(1.3, 1))
    m.box((.34 * k, .12 * k, .20 * k), (0, -.21 * k, hip - .03), mat="rust", color=DARK, bevel=.02)
    bolts(m, [(x * k, .28 * k, hip - .02) for x in (-.09, .09)], .018 * k)
    if t >= 2:   # skirt armour over the hip joints
        for s in (-1, 1):
            x = lx + .095 * g + .07
            with m.push((s * x, 0, hip + .06), (0, -s * 14, 0)):
                m.prism([(-.17 * k, .06), (.17 * k, .06), (.20 * k, -.10 * k), (.12 * k, -.27 * k), (-.12 * k, -.27 * k), (-.20 * k, -.10 * k)], .05,
                        rot=(90, 0, 90), color=OCHRE, bevel=.014)
                m.box((.06, .30 * k, .045), (0, 0, .06), color=DARK, bevel=.012)
            m.box((x - lx * .6, .16 * k, .10), (s * (x + lx * .6) / 2, 0, hip + .07), color=DARK, bevel=.02)
    socket(m, "SockBelt", (0, .27 * k, hip - .06), "Hips")
    # --- torso ------------------------------------------------------------
    m.part("Torso", (0, 0, waist), "Hips")
    m.cyl(.21 * k, waist - hip + .12, (0, 0, (waist + hip) / 2 + .06), mat="rubber", color=(.8, .8, .8), seg=20)
    for i in range(4):
        m.torus(.215 * k, .024 * k, (0, 0, waist - .06 + i * .045 * k), color=(.9, .9, .9), seg=20, tseg=6)
    m.prism([(-cw, Z(.08)), (cw, Z(.08)), (hw * .95, Z(.42)), (hw, Z(.76)), (hw * .74, Z(1)), (-hw * .74, Z(1)), (-hw, Z(.76)), (-hw * .95, Z(.42))],
            d * 2, (0, 0, 0), (90, 0, 0), color=OCHRE, bevel=.05, seg=2)
    rr = [0, .075, .115, .155, .20][t]          # reactor window
    rx, rz = (-hw * .40, Z(.60)) if t == 1 else (0, Z(.62))
    if t == 1:
        m.prism([(-hw * .55, Z(.17)), (hw * .55, Z(.17)), (hw * .82, Z(.44)), (hw * .80, Z(.80)), (hw * .5, Z(.90)), (-hw * .5, Z(.90)), (-hw * .80, Z(.80)), (-hw * .82, Z(.44))],
                .10, (0, d + .02, 0), (90, 0, 0), color=[c * .86 for c in OCHRE], bevel=.024)
        m.box((.32, .06, .20), (hw * .24, d + .075, Z(.60)), color=DARK, bevel=.015)
        for i in range(5):
            m.box((.28, .03, .016), (hw * .24, d + .105, Z(.60) - .072 + i * .036), (30, 0, 0), mat="steel", color=GUN, smooth=False)
        m.prism([(-.24, 0), (.24, 0), (.30, .09), (-.30, .09)], .05, (0, d + .085, Z(.20)), (90, 0, 0), mat="steel", color=GUN, bevel=.012)
        bolts(m, [(x * hw, d + .075, Z(u)) for x, u in ((-.68, .5), (.68, .5), (-.68, .76), (.68, .76))], .02)
    else:
        # layered belly slats, then two slabs of chest armour around the reactor
        for i in range(3):
            w = cw * (1.72 + i * .16)
            m.box((w, .09, (top - waist) * .115), (0, d - .015 + i * .022, Z(.14 + i * .115)), (-6, 0, 0), color=DARK if i % 2 else [c * .8 for c in OCHRE], bevel=.02)
            if t == 4 and i < 2:
                m.box((w * .84, .03, .018), (0, d + .035 + i * .022, Z(.198 + i * .115)), mat="plastic", color=AMBER, emit=.55)
        for s in (-1, 1):
            with m.push(scale=(s, 1, 1)):
                r1 = rr + .035
                m.prism([(r1 * .55, Z(.40)), (hw * .62, Z(.34)), (hw * .90, Z(.52)), (hw * .92, Z(.76)), (hw * .66, Z(.95)), (r1 * .55, Z(.93)),
                         (r1 * .95, Z(.80)), (r1 * 1.15, Z(.62)), (r1 * .95, Z(.48))], .15, (0, d + .045, 0), (90, 0, 0), color=OCHRE, bevel=.028, seg=2)
                m.box((hw * .34, .05, .05 * k), (hw * .60, d + .125, Z(.82)), (0, 24, 0), color=DARK, bevel=.012)
                for i in range(3 if t < 4 else 4):   # cooling gills
                    m.box((hw * .30, .035, .020 * k), (hw * .66, d + .125, Z(.48) + i * .045 * k), (28, -10, 0), mat="steel", color=GUN, smooth=False)
                bolts(m, [(hw * x, d + .125, Z(u)) for x, u in ((.80, .72), (.52, .42), (.40, .90))], .022 * k)
        hazard(m, cw * 1.25, .055 * k, (0, d + .085, Z(.375)), n=8)
    m.cyl(rr * 1.42, .16, (rx, d + .04, rz), axis="y", color=GUN, bevel=.02, seg=24)
    m.torus(rr * 1.12, rr * .17, (rx, d + .125, rz), (90, 0, 0), mat="steel", color=DARK, seg=24, tseg=6)
    m.cyl(rr, .03, (rx, d + .115, rz), axis="y", mat="plastic", color=AMBER, seg=24, emit=[0, .5, .62, .78, 1][t])
    for a in range(3 if t < 4 else 4):
        m.box((rr * 2.2, .016, .014 * k), (rx, d + .138, rz), (0, a * (60 if t < 4 else 45), 0), mat="steel", color=DARK, smooth=False)
    if t >= 3:
        for a in range(8):
            m.box((.05 * k, .05, .035 * k), (rx + math.cos(R(a * 45 + 22)) * rr * 1.36, d + .125, rz + math.sin(R(a * 45 + 22)) * rr * 1.36), (0, -(a * 45 + 22), 0), mat="steel", color=TUNGSTEN, bevel=.008)
    m.text("HOD-7", (.085 if t < 3 else .070) * k, .012, (hw * .24 if t == 1 else hw * .63, d + (.075 if t == 1 else .124), Z(.40) if t == 1 else Z(.70)), color=(.10, .09, .08))
    for s in (-1, 1):
        with m.push(scale=(s, 1, 1)):
            # shoulder yoke
            yr = .19 * k
            m.cyl(yr, .24 * k, (sx - .11 * k, 0, sh), axis="x", color=DARK, bevel=.03, seg=22)
            m.cyl(yr * .72, .30 * k, (sx - .11 * k, 0, sh), axis="x", mat="steel", color=GUN, bevel=.015, seg=18)
            m.box((.30 * k, d * 1.25, .20 * k), (hw * .82, 0, sh - .02), color=DARK, bevel=.03)
            # ribs
            m.box((.06, d * 1.4, .30 * k), (hw * .955, 0, Z(.40)), (0, 12, 0), mat="rust", color=(.8, .7, .6), bevel=.015)
            for i in range(3 + (t > 2)):
                m.box((.045, d * 1.2, .028 * k), (hw * .99, 0, Z(.31) + i * .062 * k), (0, 12, 0), mat="steel", color=GUN)
            # battery packs low on the flanks
            n = 1 if t < 3 else 2
            for i in range(n):
                bx, by, bz = hw * .80, -d * .58 + i * d * .62, Z(.20)
                m.box((.17 * k, .20 * k if n == 1 else .17 * k, .30 * k), (bx, by, bz), (0, 10, 0), color=DARK, bevel=.022, seg=2)
                m.box((.185 * k, .21 * k if n == 1 else .18 * k, .05 * k), (bx + .015, by, bz + .10 * k), (0, 10, 0), color=RED, bevel=.012)
                m.box((.02, .07 * k, .12 * k), (bx + .083 * k, by, bz - .03 * k), (0, 10, 0), mat="plastic", color=AMBER, emit=.5)
            # exhausts
            for i in range([0, 1, 2, 2, 2][t]):
                ex, er = hw * (.68 - i * .24), (.048 + .005 * t) * (1 - i * .14)
                h = (.42 - i * .10) * k
                stack(m, er, [(ex - .05, -d * .7, top - .10), (ex, -d - .01, top), (ex + .02, -d - .03, top + h * .55), (ex + .05 * t / 2, -d - .06, top + h)])
            m.tube([(hw * .30, d * .75, top - .03), (hw * .40, d + .09, top - .10), (hw * .56, d + .10, Z(.86))], .02 * k, "rubber", (.9, .9, .9))
            if t >= 2:   # sloped armour from the neck to the shoulder
                m.prism([(.20 * k, top - .06), (.23 * k, top + .07 * k), (hw * .84, sh + .25 * k), (sx - .06, sh + .20 * k), (sx - .06, sh + .12 * k), (hw * .72, sh + .10 * k)],
                        d * 1.45, (0, -.01, 0), (90, 0, 0), color=OCHRE, bevel=.026, seg=2)
                hazard(m, .30 * k, .05 * k, (hw * .66, d * .74, sh + .185 * k), (0, 24, 0), 4)
            if t == 4:   # shoulder turbines
                with m.push((hw * .66, -d * .80, top + .20), (14, 0, 0)):
                    m.cyl(.155, .46, axis="y", color=OCHRE, bevel=.04, seg=22)
                    m.torus(.145, .028, (0, .23, 0), (90, 0, 0), mat="steel", color=GUN, seg=22, tseg=6)
                    m.cyl(.125, .02, (0, .225, 0), axis="y", color=(.03, .03, .03), seg=18)
                    for a in range(4):
                        m.box((.24, .02, .025), (0, .238, 0), (0, a * 45, 0), mat="steel", color=GUN, smooth=False)
                    m.torus(.158, .018, (0, -.05, 0), (90, 0, 0), color=RED, seg=22, tseg=6)
                    nozzle(m, .15, .24, (0, -.32, 0), (-90, 0, 0), .9)
                m.box((.14, .22, .24), (hw * .66, -d * .70, top + .02), color=DARK, bevel=.03)
            if t >= 3:   # lift jets under the hopper
                nozzle(m, .11 * k, .22 * k, (.26 * k, -d - .10, waist + .05), (-24, 0, 0), .8)
                m.box((.12 * k, .20, .12 * k), (.26 * k, -d - .02, waist + .17), color=DARK, bevel=.02)
    # neck, collar and roll bar
    ny = .10 + .02 * t
    m.cyl(.20 * hs, .12, (0, ny - .02, top + .02), color=DARK, bevel=.02, seg=20)
    if t >= 2:
        r, h = .29 * hs, [.12, .17, .20][t - 2]
        m.lathe([(r, 0), (r + .05, 0), (r + .10, h), (r + .055, h), (r, 0)], (0, ny - .04, top - .02), (0, 0, 165), color=DARK, seg=20, cap=False, arc=210)
    q = [0, 1.05, 1.15, 1.3, 1.42][t]
    m.tube([(x * q, y - (q - 1) * .45, top - .02 + z * q) for x, y, z in ((-.34, -.05, 0), (-.32, -.08, .20), (-.18, -.09, .30), (.18, -.09, .30), (.32, -.08, .20), (.34, -.05, 0))],
           .026 * q, "paint", YELLOW, 8)
    # mount for the hopper
    my, mz = MOUNT[t]
    m.box((.62 * k, .12, .62 * k), (0, -d - .035, mz + .22 * k), color=DARK, bevel=.025)
    for s in (-1, 1):
        m.box((.07 * k, .34 * k, .06 * k), (s * .30 * k, -my - .11 * k, mz - .055 * k), mat="steel", color=GUN, bevel=.01)
    if t < 3:
        m.cyl(.09 * k, .46 * k, (0, -d - .11, mz - .12 * k), axis="x", color=RED, bevel=.03, seg=14)
    socket(m, "SockArmL", (-sx, 0, sh), "Torso")
    socket(m, "SockArmR", (sx, 0, sh), "Torso")
    socket(m, "SockHopper", (0, -my, mz), "Torso")
    # --- head -------------------------------------------------------------
    m.part("Head", (0, ny, neck), "Torso")
    es = [0, 1.06, 1.16, 1.26, 1.36][t]        # the eye outgrows the head
    with m.push((0, ny, neck), scale=hs):
        with m.push((0, -.10, -1.78)):
            m.cyl(.11, .12, (0, .10, 1.78), mat="rubber", color=(.9, .9, .9), seg=14)
            m.prism([(-.23, 1.83), (.23, 1.83), (.26, 1.93), (.18, 2.04 + .01 * t), (-.18, 2.04 + .01 * t), (-.26, 1.93)], .37, (0, .13, 0), (90, 0, 0), color=OCHRE, bevel=.03, seg=2)
            m.box((.43, .06, .14), (0, .32, 1.925), color=(.11, .11, .115), bevel=.02)
            m.box((.48, .18, .035), (0, .345, 2.018 + .004 * t), (-9, 0, 0), color=DARK, bevel=.01)
            m.cyl(.078 * es, .10, (-.075, .355, 1.925), axis="y", color=GUN, bevel=.012, seg=22)
            m.torus(.063 * es, .011, (-.075, .408, 1.925), (90, 0, 0), mat="steel", color=DARK, seg=22, tseg=6)
            m.cyl(.030, .05, (.125, .35, 1.945), axis="y", color=GUN, bevel=.006, seg=12)
            m.cyl(.020, .012, (.125, .379, 1.945), axis="y", mat="plastic", color=(.9, .2, .1), seg=10, emit=.5)
            for i in range(3):
                m.box((.06, .012, .008), (.125, .353, 1.872 + i * .015), color=GUN, smooth=False)
            for s in (-1, 1):
                m.cyl(.085, .06, (s * .265, .10, 1.93), axis="x", color=DARK, bevel=.014, seg=16)
                m.cyl(.045, .08, (s * .27, .10, 1.93), axis="x", mat="steel", color=GUN, seg=12)
                if t >= 2:   # cheek guards
                    m.prism([(.02, 1.80), (.30, 1.82), (.33, 1.90), (.22, 1.985), (.04, 1.985)], .035, (s * .262, 0, 0), (90, 0, 90), color=[c * .86 for c in OCHRE], bevel=.01)
                if t >= 3:   # work lamps
                    m.box((.07, .08, .06), (s * .19, .33, 2.075), color=DARK, bevel=.012)
                    m.box((.055, .012, .042), (s * .19, .372, 2.075), mat="plastic", color=(1, .82, .5), emit=.75)
                if t == 4:   # swept horns
                    m.tube([(s * .24, .08, 2.00), (s * .33, .06, 2.07), (s * .37, .0, 2.17), (s * .36, -.05, 2.27)], [.045, .038, .026, .008], "steel", TUNGSTEN, 8)
            if t >= 3:   # jaw
                m.prism([(-.17, 1.79), (.17, 1.79), (.20, 1.865), (-.20, 1.865)], .10, (0, .335, 0), (90, 0, 0), mat="steel", color=GUN, bevel=.014)
                for i in range(5):
                    m.box((.022, .02, .05), (-.12 + i * .06, .388, 1.828), color=DARK, smooth=False)
            if t == 4:
                m.prism([(-.16, 2.06), (.20, 2.06), (.10, 2.15), (-.18, 2.13)], .055, (0, .10, 0), (90, 0, 90), color=RED, bevel=.012)
            m.tube([(.265, .04, 1.96), (.28, .01, 2.12), (.27, -.05, 2.34)], .008, "steel", GUN, 5)
            m.ball(.016, (.27, -.05, 2.34), mat="plastic", color=(1, .15, .08), sub=1, emit=.8)
            m.part("Eye", m.xf @ Vector((-.075, .41, 1.925)), "Head")
            m.ball((.057 * es, .024, .057 * es), (-.075, .408, 1.925), mat="plastic", color=AMBER, sub=2, emit=.9)
    # --- legs -------------------------------------------------------------
    for s, S in ((-1, "L"), (1, "R")):
        hz = hip - .04
        m.part("Thigh" + S, (s * lx, 0, hz), "Hips")
        with m.push((s * lx, 0, 0), scale=(s, 1, 1)):
            tl = hz - knee
            m.cyl(.13 * g ** .8, .185 * g, (0, 0, hz), axis="x", color=DARK, bevel=.025, seg=20)
            m.box((.19 * g, .23 * g, tl * .86), (0, .01, hz - tl * .47), color=OCHRE if t < 3 else DARK, bevel=.04, seg=2, taper=(1.05, 1.1))
            if t >= 2:   # front plate
                m.prism([(-.09 * g, .30 * tl), (.09 * g, .30 * tl), (.105 * g, -.02), (.05 * g, -.36 * tl), (-.05 * g, -.36 * tl), (-.105 * g, -.02)], .06,
                        (0, .125 * g + .02, hz - tl * .47), (90, 0, 0), color=OCHRE if t >= 3 else [c * .86 for c in OCHRE], bevel=.016)
                m.box((.05, .17 * g, tl * .55), (.10 * g, 0, hz - tl * .55), color=OCHRE, bevel=.014)
            for x in ((0,) if t < 3 else (-.055 * g, .055 * g)):
                piston(m, (x, -.13 * g, hz - .05), (x, -.12 * g, knee + .02), .034 * g ** .7)
            m.part("Shin" + S, (s * lx, 0, knee), "Thigh" + S)
            sl = knee - ankle
            m.cyl(.095 * g, .20 * g, (0, 0, knee), axis="x", mat="steel", color=GUN, bevel=.02, seg=18)
            m.box((.215 * g, .245 * g, sl * .92), (0, 0, knee - sl * .52), color=DARK, bevel=.03, seg=2, taper=(.80, .80))
            m.prism([(-.075 * g, sl * .34), (.075 * g, sl * .34), (.115 * g, -sl * .30), (.09 * g, -sl * .44), (-.09 * g, -sl * .44), (-.115 * g, -sl * .30)], .06,
                    (0, .115 * g + .02, knee - sl * .52), (86, 0, 0), color=OCHRE, bevel=.016)
            m.prism([(-.085 * g, .05 * g), (.085 * g, .05 * g), (.095 * g, -.03 * g), (0, -.095 * g), (-.095 * g, -.03 * g)], .055 * g, (0, .10 * g, knee), (90, 0, 0),
                    color=[c * .86 for c in OCHRE], bevel=.014)       # knee cap
            for y in (-1, 1):
                m.tube([(.118 * g, y * .06 * g, knee - .03), (.128 * g, y * .07 * g, ankle + .04)], .018 * g, "steel", (.9, .9, .9), 8, False)
            if t >= 2:
                m.box((.045, .16 * g, sl * .62), (.125 * g, 0, knee - sl * .60), (0, -5, 0), color=OCHRE, bevel=.014)
            if t >= 3:   # calf thruster
                nozzle(m, .062 * g, .14 * g, (0, -.155 * g, knee - sl * .60), (-22, 0, 0), .7)
                m.box((.10 * g, .07 * g, .10 * g), (0, -.12 * g, knee - sl * .32), color=RED, bevel=.02)
            if t == 4:
                spike(m, .045, .20, (0, .125 * g + .03, knee + .01), (-72, 0, 0))
            m.part("Foot" + S, (s * lx, 0, ankle), "Shin" + S)
            fl = g ** .75
            m.cyl(.07 * g, .235 * g, (0, 0, ankle), axis="x", mat="steel", color=GUN, seg=16)
            m.box((.29 * g, .46 * fl, ankle * .80), (0, .04 * fl, ankle * .46), color=DARK, bevel=.035, seg=2, taper=(.80, .78))
            m.box((.16 * g, .20 * fl, ankle * .34), (0, .11 * fl, ankle * .92), (-16, 0, 0), color=OCHRE, bevel=.02)
            n = 1 if t == 1 else 2 if t == 2 else 3
            for i in range(n):   # toes
                w = .30 * g / n
                x = (i - (n - 1) / 2) * w
                m.box((w * .90, .17 * fl, ankle * .62), (x, .275 * fl + (.03 if n == 3 and i == 1 else 0), ankle * .36), mat="steel", color=GUN, bevel=.025)
                if t >= 3:
                    m.prism([(0, 0), (.13 * fl, 0), (.02, ankle * .52)], w * .55, (x, .35 * fl + (.03 if i == 1 else 0), .01), (90, 0, 90), mat="steel", color=TUNGSTEN, bevel=.006)
            if t >= 3:
                m.box((.12 * g, .14 * fl, ankle * .55), (0, -.24 * fl, ankle * .30), mat="steel", color=GUN, bevel=.02)
            for i in range(5):
                m.box((.28 * g, .035 * fl, .026), (0, (-.13 + i * .09) * fl, .012), mat="rubber", color=(.7, .7, .7))


def arms_0(m):
    for s, S in ((-1, "L"), (1, "R")):
        x = s * .70
        m.part("UpperArm" + S, (s * .66, 0, 1.50))
        m.ball(.165, (x, 0, 1.50), color=DARK, sub=3)
        m.lathe([(.02, .10), (.13, .115), (.20, .08), (.225, .0), (.22, -.10), (.205, -.12), (.19, -.10)], (x + s * .02, 0, 1.55),
                (0, s * 22, 0), color=OCHRE, seg=20, cap=False)
        m.box((.15, .17, .42), (x, 0, 1.24), color=GUN, mat="steel", bevel=.025)
        m.box((.09, .05, .34), (x, .10, 1.24), color=DARK, bevel=.012)
        piston(m, (x, -.12, 1.42), (x, -.11, 1.06))
        m.tube([(x - s * .06, .06, 1.42), (x - s * .12, .09, 1.24), (x - s * .07, .08, 1.02)], .015, "rubber", (.9, .9, .9))
        if s > 0:
            m.box((.012, .12, .12), (x + .08, 0, 1.28), color=rgb("#c8c2b0"))
        m.part("Forearm" + S, (x, 0, 1.00), "UpperArm" + S)
        m.cyl(.105, .22, (x, 0, 1.00), axis="x", color=DARK, bevel=.02, seg=18)
        m.cyl(.05, .24, (x, 0, 1.00), axis="x", mat="steel", color=(.9, .9, .9), seg=12)
        m.prism([(-.10, -.13), (.10, -.13), (.13, -.04), (.13, .09), (.08, .15), (-.08, .15), (-.13, .09), (-.13, -.04)], .38, (x, 0, .77),
                color=OCHRE, bevel=.025, seg=2, scale_top=.84)
        m.box((.06, .035, .26), (x, .155, .77), color=(.12, .12, .12), bevel=.01)
        for i in range(4):
            m.box((.062, .008, .030), (x, .175, .67 + i * .066), (0, 32, 0), color=rgb("#c9a227"), smooth=False)
        for i in range(2):
            m.torus(.142, .016, (x, 0, .68 + i * .16), mat="steel", color=GUN, seg=16, tseg=6)
        piston(m, (x + s * .15, -.03, .94), (x + s * .13, .0, .62), .028)
        m.part("Hand" + S, (x, 0, .56), "Forearm" + S)
        m.cyl(.075, .10, (x, 0, .555), mat="rubber", color=(1, 1, 1), seg=14)
        m.box((.27, .25, .21), (x, 0, .42), color=DARK, bevel=.045, seg=2)
        m.box((.29, .10, .09), (x, .11, .475), mat="steel", color=GUN, bevel=.02)
        for i in range(4):
            fx = x - .099 + i * .066
            m.box((.058, .10, .12), (fx, .135, .385), mat="steel", color=(.62, .62, .64), bevel=.016)
            m.box((.058, .15, .06), (fx, .07, .305), mat="steel", color=(.5, .5, .52), bevel=.014)
            m.cyl(.018, .02, (fx, .19, .44), axis="y", color=(.8, .8, .8), seg=8)
        m.box((.06, .15, .07), (x - s * .155, .06, .40), (0, 0, s * 14), mat="steel", color=GUN, bevel=.016)

        socket(m, "SockFist" + S, (x, 0, .275), "Hand" + S)


#       out  upper fore  elbow bulk  hand: width depth height
ARMS = [None,
        (.08, .54, .48, .125, .10, .33, .30, .27),
        (.13, .59, .53, .155, .125, .41, .36, .32),
        (.18, .65, .60, .19, .155, .50, .43, .38),
        (.24, .70, .66, .23, .19, .61, .51, .45)]


def arms_n(m, t):
    """Every limb is drawn hanging down, for the right side (x = outwards), and mirrored for the left."""
    o, U, F, er, b, W, Dp, H = ARMS[t]
    sh, k = SHOULDER[t], W / .33
    for s, S in ((-1, "L"), (1, "R")):
        P = lambda z: (s * (.66 + o), 0, sh + z)
        # --- upper arm: the axle reaches back into the shoulder yoke of any body ----------------
        m.part("UpperArm" + S, (s * .66, 0, sh))
        with m.push((s * .66, 0, sh), scale=(s, 1, 1)):
            ball = [0, .19, .22, .26, .305][t]
            m.cyl(ball * .62, o + .22, ((o - .22) / 2, 0, 0), axis="x", mat="steel", color=GUN, bevel=.015, seg=18)
            m.ball(ball, (o, 0, 0), color=DARK, sub=3)
            m.box((b * 1.75, b * 2.1, U * .80), (o, 0, -U * .54), color=GUN, mat="steel", bevel=.03, cuts=3)
            m.box((b * 1.3, .06, U * .62), (o, b * 1.05, -U * .54), color=DARK, bevel=.014)
            m.box((.05, b * 1.4, U * .46), (o + b * .92, 0, -U * .60), color=OCHRE, bevel=.014)
            for y in ((-1,) if t < 3 else (-1, 1)):
                for x in ((0,) if t < 2 else (-.45, .45)):
                    piston(m, (o + x * b * 1.3, y * (b * 1.25), -ball * .5), (o + x * b * 1.3, y * b * 1.15, -U * .90), .034 * k ** .55)
            for i in range(1 + t // 2):
                m.tube([(o - b * .8, b * .6 - i * .06, -.10), (o - b * 1.35, b * .7 - i * .07, -U * .5), (o - b * .8, b * .6 - i * .06, -U * .95)], .017 * k ** .5, "rubber", (.9, .9, .9))
            # shoulder armour: overlapping shells that sweep over the ball. Its own part: first person leaves it out.
            m.part("Pad" + S, (s * .66, 0, sh), "UpperArm" + S)
            n = [0, 1, 2, 2, 3][t]
            q = ball / .19
            for i in range(n):
                f = 1 - i * .10
                dz, dx = -i * .135 * q, i * .035 * q
                shell = [(-.10, .19), (.05, .255), (.20, .20), (.285, .06), (.30, -.13), (.255, -.13), (.235, .04), (.165, .145), (.045, .195), (-.10, .145)]
                m.prism([(o + dx + x * q * f, dz + z * q * f) for x, z in shell], (.40 - i * .03) * q, rot=(90, 0, 0), color=OCHRE if i % 2 == 0 else [c * .82 for c in OCHRE], bevel=.016, seg=1)
                for y in (-1, 1):   # rolled edge
                    m.tube([(o + dx + x * q * f, y * (.20 - i * .015) * q, dz + z * q * f) for x, z in shell[:5]], .016 * q, "paint", DARK, 6)
            if t == 1:
                for y in (-.08, .08):
                    m.cyl(.022, .03, (o + .24, y, .13), (0, 52, 0), mat="steel", color=TUNGSTEN, seg=6, smooth=False)
            if t == 2:
                with m.push((o + .285 * q, 0, .02 * q), (0, 0, -90)):
                    hazard(m, .34 * q, .07 * q, (0, .018, 0), (-8, 0, 0), 6, .02)
            if t == 3:
                for y in (-.13, 0, .13):
                    spike(m, .042, .17, (o + .165 * q, y * q, .225 * q), (0, 32, 0))
            if t == 4:
                for y in (-.15, 0, .15):
                    spike(m, .055, .27 if y == 0 else .21, (o + .15 * q, y * q, .225 * q), (y * -90, 24, 0))
                for y in (-.09, .09):
                    spike(m, .045, .16, (o + .285 * q, y * q, .02 * q), (0, 82, 0))
                m.box((.03, .24 * q, .025), (o + .305 * q, 0, -.085 * q), mat="plastic", color=HOT, emit=0.15)
        # --- forearm --------------------------------------------------------------------------
        m.part("Forearm" + S, P(-U), "UpperArm" + S)
        with m.push(P(-U), scale=(s, 1, 1)):
            m.cyl(er, b * 2.5, axis="x", color=DARK, bevel=.022, seg=20)
            m.cyl(er * .5, b * 2.75, axis="x", mat="steel", color=(.9, .9, .9), seg=14)
            m.cyl(b * .85, F * .9, (0, 0, -F * .52), color=DARK, seg=16)
            [None, fore_1, fore_2, fore_3, fore_4][t](m, F, b, er)
        # --- fist: the bottom is the striking face, +Y is the back of the hand -------------------
        m.part("Hand" + S, P(-U - F), "Forearm" + S)
        with m.push(P(-U - F), scale=(s, 1, 1)):
            m.cyl(W * .29, .14 * k ** .5, (0, 0, .0), mat="rubber", color=(1, 1, 1), seg=16)
            m.torus(W * .29, .02 * k, (0, 0, -.02), mat="steel", color=GUN, seg=18, tseg=6)
            m.box((W, Dp * .86, H * .72), (0, -Dp * .05, -H * .48), color=DARK, bevel=.045, seg=2)
            fist(m, t, W, Dp, H)
            socket(m, "SockFist" + S, (0, 0, -H), "Hand" + S)


def fore_1(m, F, b, er):
    m.prism([(-.12, -.15), (.12, -.15), (.155, -.05), (.155, .10), (.10, .17), (-.10, .17), (-.155, .10), (-.155, -.05)], F * .74, (0, 0, -F * .56),
            color=OCHRE, bevel=.026, seg=2, scale_top=.80)
    m.box((.05, .20, F * .56), (.165, 0, -F * .60), (0, -4, 0), color=[c * .82 for c in OCHRE], bevel=.014)
    for z in (.40, .80):
        m.cyl(.02, .02, (.192, .06, -F * z), axis="x", color=TUNGSTEN, seg=6, smooth=False)
        m.cyl(.02, .02, (.192, -.06, -F * z), axis="x", color=TUNGSTEN, seg=6, smooth=False)
    hazard(m, .20, .07, (0, .175, -F * .72), n=4)
    for i in range(2):
        m.torus(.168, .018, (0, 0, -F * (.42 + i * .36)), mat="steel", color=GUN, seg=18, tseg=6)
    for x in (-.07, .07):
        piston(m, (x, -.17, -.02), (x, -.165, -F * .86), .030)


def fore_2(m, F, b, er):
    # hydraulic ram: a fat cylinder on the outside, with its rod running to the wrist
    m.prism([(-.14, -.17), (.13, -.17), (.17, -.08), (.17, .12), (.11, .20), (-.13, .20), (-.18, .12), (-.18, -.08)], F * .72, (0, 0, -F * .57),
            color=OCHRE, bevel=.03, seg=2, scale_top=.82)
    m.cyl(.085, F * .84, (.20, -.02, -F * .34), mat="steel", color=GUN, bevel=.02, seg=18)
    m.cyl(.045, F * .36, (.20, -.02, -F * .86), mat="steel", color=(.95, .95, .95), seg=12, gloss=.6)
    m.box((.14, .12, .07), (.17, -.02, -F * .96), color=DARK, bevel=.02)
    for z in (.02, -.42, -.70):
        m.torus(.088, .016, (.20, -.02, z * F), color=RED if z > 0 else DARK, seg=18, tseg=6)
    m.tube([(.20, .06, .02), (.12, .17, -.02), (.02, .20, -.12), (0, .20, -F * .34)], .022, "rubber", (.9, .9, .9))
    m.box((.22, .06, F * .30), (-.02, .20, -F * .48), color=DARK, bevel=.016)
    hazard(m, .24, .085, (-.01, .215, -F * .78), n=4)
    for i in range(3):
        m.box((.18, .02, .018), (-.02, .235, -F * (.40 + i * .08)), (25, 0, 0), mat="steel", color=GUN, smooth=False)
    for x in (-.10, .06):
        piston(m, (x, -.20, -.02), (x, -.195, -F * .88), .036)
    m.prism([(0, -.09), (.12, -.05), (.12, .05), (0, .09)], .16, (0, -er * .6, .02), (90, 0, -90), color=OCHRE, bevel=.02)      # elbow guard


def fore_3(m, F, b, er):
    # pile driver: a drum between four guide rods, armoured outside, venting heat
    m.lathe([(.16, -F * .20), (.215, -F * .26), (.215, -F * .84), (.17, -F * .92)][::-1], color=GUN, mat="steel", seg=22)
    for a in range(4):
        x, y = math.cos(R(45 + a * 90)) * .235, math.sin(R(45 + a * 90)) * .235
        m.cyl(.032, F * .80, (x, y, -F * .54), mat="steel", color=(.95, .95, .95), seg=10, gloss=.6)
        for z in (.18, .90):
            m.cyl(.052, .06, (x, y, -F * z), color=DARK, bevel=.01, seg=10)
    for z in (.18, .90):
        m.prism([(-.24, -.17), (-.17, -.24), (.17, -.24), (.24, -.17), (.24, .17), (.17, .24), (-.17, .24), (-.24, .17)], .05, (0, 0, -F * z), color=DARK, bevel=.014)
    m.prism([(-.15, .24), (.15, .24), (.20, -.10), (.14, -.24), (-.14, -.24), (-.20, -.10)], .07, (0, .245, -F * .52), (90, 0, 0), color=OCHRE, bevel=.022, seg=2)
    m.prism([(-.15, .25), (.15, .25), (.20, -.10), (.14, -.27), (-.14, -.27), (-.20, -.10)], .07, (.25, 0, -F * .52), (90, 0, 90), color=OCHRE, bevel=.022, seg=2)
    for i in range(3):   # heat slots
        m.box((.20, .02, .022), (0, .283, -F * (.40 + i * .09)), mat="plastic", color=HOT, emit=0.13)
        m.box((.02, .18, .022), (.288, 0, -F * (.40 + i * .09)), mat="plastic", color=HOT, emit=0.13)
    hazard(m, .24, .075, (0, .285, -F * .74), n=5, t=.02)
    spike(m, .07, .24, (0, -er * .8, .05), (62, 0, 0))         # elbow
    m.box((.20, .12, .18), (0, -er * .75, 0), color=OCHRE, bevel=.03)
    for x in (-.09, .09):
        piston(m, (x, -.25, -.04), (x, -.25, -F * .88), .040)


def fore_4(m, F, b, er):
    # demolition gauntlet: flares towards the fist, exhaust stacks, glowing collar
    m.lathe([(.19, -F * .16), (.235, -F * .22), (.29, -F * .66), (.315, -F * .74), (.315, -F * .90), (.25, -F * .97)][::-1], color=DARK, seg=24)
    m.torus(.300, .028, (0, 0, -F * .80), mat="plastic", color=HOT, seg=26, tseg=6, emit=0.38)
    for z in (.72, .88):
        m.torus(.318, .026, (0, 0, -F * z), mat="steel", color=TUNGSTEN, seg=26, tseg=6)
    for a in range(4):   # armour petals: front, outside, back, inside
        with m.push((0, 0, 0), (0, 0, -a * 90)):
            if a in (0, 1):
                m.prism([(-.16, .22), (.16, .22), (.235, -.10), (.19, -.24), (-.19, -.24), (-.235, -.10)], .085, (0, .285, -F * .44), (97, 0, 0), color=OCHRE, bevel=.026, seg=2)
                for i in range(3):
                    m.box((.21, .025, .026), (0, .318 + i * .010, -F * (.34 + i * .085)), mat="plastic", color=HOT, emit=0.14)
                m.prism([(-.11, .07), (.11, .07), (.14, -.05), (-.14, -.05)], .05, (0, .335, -F * .62), (97, 0, 0), color=[c * .8 for c in OCHRE], bevel=.014)
            elif a == 3:
                m.box((.30, .05, F * .42), (0, .265, -F * .46), (7, 0, 0), color=[c * .8 for c in OCHRE], bevel=.02)
    for x in (-.15, 0, .15):
        piston(m, (x * .8, -.24, .0), (x * 1.1, -.335, -F * .74), .046)
    for x in (.02, .15):
        stack(m, .042, [(x, -.18, -F * .20), (x + .02, -.30, -F * .10), (x + .04, -.36, .06), (x + .06, -.42, .24 - x * .5)])
    spike(m, .085, .26, (-.09, -er * .85, .06), (60, 0, 0))
    m.box((.30, .14, .24), (0, -er * .78, 0), color=OCHRE, bevel=.04, seg=2)
    for z in (.36, .56):
        spike(m, .040, .13, (.335 + z * .03, 0, -F * z), (0, 84, 0))


def fist(m, t, W, Dp, H):
    n = 4 if t < 3 else 3
    fw = W / n
    y = Dp * .5 - .02
    for i in range(n):   # fingers: back of the hand, then folded under
        x = (i - (n - 1) / 2) * fw
        m.box((fw * .90, Dp * .40, H * .50), (x, y - Dp * .16, -H * .62), mat="steel", color=(.62, .62, .64), bevel=.022, seg=2)
        m.box((fw * .90, Dp * .66, H * .26), (x, y - Dp * .34, -H * .86), mat="steel", color=(.5, .5, .52), bevel=.018)
        m.cyl(fw * .24, .02, (x, y + Dp * .04, -H * .50), axis="y", color=(.8, .8, .8), seg=8)
    m.box((W * .20, Dp * .60, H * .30), (-W * .56, Dp * .16, -H * .58), (0, 0, 12), mat="steel", color=GUN, bevel=.02)            # thumb
    m.box((W * 1.04, Dp * .46, H * .30), (0, Dp * .20, -H * .26), color=OCHRE, bevel=.028, seg=2)                                    # back plate
    if t == 1:
        m.box((W * 1.03, .05, H * .24), (0, y + .035, -H * .66), mat="steel", color=TUNGSTEN, bevel=.014)
        bolts(m, [(x * W, y + .065, -H * .66) for x in (-.38, .38)], .018)
    if t == 2:
        m.box((W * 1.06, .06, H * .34), (0, y + .04, -H * .66), color=RED, bevel=.016)
        m.box((W * 1.06, Dp * .55, .05), (0, y - Dp * .22, -H * .99), color=RED, bevel=.014)
        for i in range(4):
            x = (i - 1.5) * fw
            m.cyl(.040, .06, (x, y + .09, -H * .66), axis="y", mat="steel", color=TUNGSTEN, r2=.026, seg=10)
            m.cyl(.040, .05, (x, y - Dp * .22, -H * 1.09), (180, 0, 0), mat="steel", color=TUNGSTEN, r2=.026, seg=10)
    if t == 3:
        m.box((W * 1.08, .08, H * .42), (0, y + .045, -H * .66), color=DARK, bevel=.02)
        m.box((W * 1.08, Dp * .74, .06), (0, y - Dp * .30, -H * 1.0), color=DARK, bevel=.02)
        for i in range(3):
            x = (i - 1) * fw
            spike(m, .052, .15, (x, y + .08, -H * .66), (-90, 0, 0))
            spike(m, .052, .13, (x, y - Dp * .22, -H * 1.04), (180, 0, 0))
            m.box((fw * .5, .02, .02), (x, y + .088, -H * .50), mat="plastic", color=HOT, emit=0.14)
    if t == 4:   # heated tungsten striking blocks
        for i in range(3):
            x = (i - 1) * fw * 1.03
            m.box((fw * .92, .13, H * .46), (x, y + .055, -H * .66), mat="steel", color=TUNGSTEN, bevel=.03, seg=2)
            m.box((fw * .56, .02, H * .20), (x, y + .122, -H * .68), mat="plastic", color=HOT, emit=0.19)
            m.box((fw * .92, Dp * .72, .11), (x, y - Dp * .28, -H * 1.02), mat="steel", color=TUNGSTEN, bevel=.03, seg=2)
            m.box((fw * .56, Dp * .42, .02), (x, y - Dp * .28, -H * 1.02 - .055), mat="plastic", color=HOT, emit=0.19)
        for x in (-1, 1):
            m.box((.05, Dp * .80, H * .5), (x * (W * .535 + .01), -Dp * .02, -H * .62), color=OCHRE, bevel=.016)
        hazard(m, W * .8, .07, (0, Dp * .43 + .01, -H * .22), n=6, t=.02)


def hopper_0(m):
    m.part("Hopper", (0, -.37, 1.14))
    X, Y, Z0, Z1, t = .39, .23, 1.14, 1.66, .025
    m.box((X * 2, Y * 2, .04), (0, -.60, Z0), mat="steel", color=GUN)
    for s in (-1, 1):
        m.box((t, Y * 2, Z1 - Z0), (s * X, -.60, (Z0 + Z1) / 2), (0, s * 5, 0), color=OCHRE, bevel=.008)
        m.box((X * 2, t, Z1 - Z0), (0, -.60 + s * Y, (Z0 + Z1) / 2), (-s * 5, 0, 0), color=OCHRE, bevel=.008)
        for i in range(3):
            m.box((.03, .02, Z1 - Z0), (-.24 + i * .24, -.60 - Y - .02, (Z0 + Z1) / 2), (5, 0, 0), mat="rust", color=(.7, .6, .5))
        m.box((X * 2 + .1, .05, .05), (0, -.60 + s * (Y + .025), Z1), color=DARK, bevel=.012)
        m.box((.05, Y * 2 + .1, .05), (s * (X + .025), -.60, Z1), color=DARK, bevel=.012)
    m.box((.10, .02, .05), (-.28, -.872, 1.60), mat="plastic", color=(1, .12, .06), emit=.7)
    m.box((.10, .02, .05), (.28, -.872, 1.60), mat="plastic", color=(1, .12, .06), emit=.7)
    # scrap load, raised by the game as the hopper fills
    m.part("Load", (0, -.60, 1.16), "Hopper")
    pal = [("rust", (.9, .8, .7)), ("steel", (.7, .7, .7)), ("plastic", rgb("#5b7480")), ("cardboard", (.8, .75, .7)), ("paint", rgb("#6d3a30"))]
    for i in range(38):
        mt, c = m.rng.choice(pal)
        m.box([m.rng.uniform(.07, .18) for _ in range(3)], (m.rng.uniform(-.27, .27), -.60 + m.rng.uniform(-.13, .13), 1.20 + .40 * (i / 38)),
              [m.rng.uniform(0, 360) for _ in range(3)], mt, c, .012, dent=.012, dent_scale=8)

    socket(m, "SockRear", (0, -.875, 1.36), "Hopper")
    socket(m, "SockMast", (-.41, -.80, 1.68), "Hopper")
    socket(m, "SockRim", (.41, -.80, 1.68), "Hopper")


SCRAP = [("rust", (.9, .8, .7)), ("steel", (.7, .7, .7)), ("plastic", rgb("#5b7480")), ("cardboard", (.8, .75, .7)), ("paint", rgb("#6d3a30"))]


def bin_(m, X, Y, H, color=OCHRE):
    """Open scrap bin. Front bottom edge at the local origin, centre at y = -Y, half sizes X and Y."""
    t = .03
    m.box((X * 2, Y * 2, .05), (0, -Y, 0), mat="steel", color=GUN, bevel=.01)
    for s in (-1, 1):
        m.box((t, Y * 2, H), (s * X, -Y, H / 2), (0, s * 5, 0), color=color, bevel=.008, cuts=4)
        m.box((X * 2, t, H), (0, -Y + s * Y, H / 2), (-s * 5, 0, 0), color=color, bevel=.008, cuts=4)
        for i in range(2):
            m.box((.02, .04, H), (s * (X + .022), -Y * (.55 + i * .9), H / 2), (0, s * 5, 0), mat="rust", color=(.7, .6, .5))
        w = .05 + H * .02
        m.box((X * 2 + .16, w, w), (0, -Y + s * (Y + .04), H), color=DARK, bevel=.014)
        m.box((w, Y * 2 + .16, w), (s * (X + .04), -Y, H), color=DARK, bevel=.014)
    n = 3 if X < .5 else 4
    for i in range(n):
        m.box((.035, .025, H), (X * 1.5 * (i / (n - 1) - .5), -2 * Y - .022, H / 2), (5, 0, 0), mat="rust", color=(.7, .6, .5))


def load_(m, X, Y, H, n, x0=0.0):
    for i in range(n):
        mt, c = m.rng.choice(SCRAP)
        q = 1 + X
        m.box([m.rng.uniform(.07, .18) * q for _ in range(3)], (x0 + m.rng.uniform(-.75, .75) * X, -Y + m.rng.uniform(-.65, .65) * Y, .05 + H * .85 * (i / n)),
              [m.rng.uniform(0, 360) for _ in range(3)], mt, c, .012, dent=.012, dent_scale=8)


def tail_lights(m, X, y, z, w=.12):
    for s in (-1, 1):
        m.box((w * 1.25, .03, .085), (s * X, y + .008, z), color=DARK, bevel=.01)
        m.box((w, .02, .055), (s * X, y - .012, z), mat="plastic", color=(1, .12, .06), emit=.7)


def coil(m, r, n, loc, rot=(0, 0, 0), emit=.6):
    """Electromagnet: copper windings on a core along local X, with a glowing pole."""
    with m.push(loc, rot):
        L = n * r * .34
        m.cyl(r * .62, L + r * .5, axis="x", color=DARK, bevel=.012, seg=16)
        for i in range(n):
            m.torus(r * .80, r * .20, (-L / 2 + (i + .5) * L / n, 0, 0), (0, 90, 0), mat="steel", color=COPPER, seg=20, tseg=6)
        for s in (-1, 1):
            m.cyl(r * 1.08, r * .16, (s * (L / 2 + r * .08), 0, 0), axis="x", color=GUN, bevel=.01, seg=20)
        m.cyl(r * .45, .012, (L / 2 + r * .27, 0, 0), axis="x", mat="plastic", color=(.45, .85, 1), seg=14, emit=emit)


def crane(m, y0, z0, reach, rise, q, claws=1):
    """Loader crane: a mast at the front of the bin and a boom over it. The boom is its own part, so it can sway."""
    m.cyl(.085 * q, rise * .7, (0, y0, z0 + rise * .35 - .05), color=GUN, mat="steel", bevel=.015, seg=16)
    m.cyl(.12 * q, .07, (0, y0, z0 + .02), color=DARK, bevel=.015, seg=18)
    m.part("Crane", m.xf @ Vector((0, y0, z0 + rise * .62)), "Hopper")
    a, b, c = Vector((0, y0, z0 + rise * .70)), Vector((0, y0 - reach * .30, z0 + rise)), Vector((0, y0 - reach, z0 + rise * .84))
    m.cyl(.105 * q, .14 * q, (0, y0, z0 + rise * .66), color=OCHRE, bevel=.02, seg=18)
    m.beam(a, b, .13 * q, .16 * q, "paint", OCHRE, bevel=.02)
    m.beam(b, c, .10 * q, .12 * q, "paint", OCHRE, bevel=.02)
    m.cyl(.075 * q, .20 * q, b, axis="x", color=DARK, bevel=.012, seg=14)
    for s in (-1, 1):
        piston(m, a + Vector((s * .09 * q, -.02, .02)), b.lerp(c, .45) + Vector((s * .07 * q, 0, -.02)), .026 * q)
    m.box((.14 * q, .06, .10 * q), b.lerp(c, .72), color=(.12, .12, .12), bevel=.01)
    for i in range(claws):
        p = c.lerp(b, i * .62)
        m.cyl(.045 * q, .16 * q, p - Vector((0, 0, .08 * q)), color=GUN, mat="steel", seg=12)
        h = p - Vector((0, 0, .20 * q))
        m.cyl(.085 * q, .08 * q, h, color=DARK, bevel=.015, seg=14)
        for j in range(4):
            with m.push(h, (0, 0, j * 90 + 45)):
                m.tube([(.05 * q, 0, -.02), (.16 * q, 0, -.06 * q), (.17 * q, 0, -.17 * q), (.05 * q, 0, -.25 * q)], [.026 * q, .026 * q, .022 * q, .010 * q], "steel", TUNGSTEN, 6)


def hopper_n(m, t):
    my, mz = MOUNT[t]
    X, Y, H = [None, (.46, .27, .60), (.47, .31, .70), (.56, .35, .80), (.33, .39, .90)][t]
    m.part("Hopper", (0, -my, mz))
    m.push((0, -my, mz))
    back = -2 * Y - .035
    if t < 4:
        bin_(m, X, Y, H)
        tail_lights(m, X * .74, back - .045, H * .88)
        hazard(m, X * 1.5, .075, (0, back - .018, H * .12), (0, 0, 180), 9)
    if t == 1:   # raised cage and jerrycans
        for x in (-1, 1):
            for y in (0, 1):
                m.cyl(.018, .22, (x * (X + .04), -.0 - y * 2 * Y, H + .10), color=YELLOW, seg=8)
        m.tube([(X + .04, .02, H + .21), (X + .04, -2 * Y, H + .21), (-X - .04, -2 * Y, H + .21), (-X - .04, .02, H + .21)], .020, "paint", YELLOW, 8, False)
        m.box((.13, .24, .30), (X + .10, -Y, .22), (0, 5, 0), color=RED, bevel=.03, seg=2)
        m.box((.06, .28, .03), (X + .13, -Y, .27), (0, 5, 0), color=DARK)
    if t == 2:
        for s in (-1, 1):
            with m.push(scale=(s, 1, 1)):
                coil(m, .17, 3, (X + .13, -Y, H * .42))
                m.tube([(X + .10, -Y + .14, H * .42), (X + .12, -.08, H * .7), (X * .7, .05, H * .5)], .022, "rubber", (.9, .9, .9))
        for x in (-1, 1):   # sloped top boards make the bin a funnel
            m.box((.03, Y * 2 + .10, .20), (x * (X + .10), -Y, H + .09), (0, x * 28, 0), color=[c * .84 for c in OCHRE], bevel=.008)
        m.box((X * 2 + .28, .03, .20), (0, back - .03, H + .09), (28, 0, 0), color=[c * .84 for c in OCHRE], bevel=.008)
    if t == 3:
        for s in (-1, 1):
            with m.push(scale=(s, 1, 1)):
                coil(m, .15, 2, (X + .10, -Y * .60, H * .30))
                coil(m, .15, 2, (X + .10, -Y * 1.50, H * .30))
                m.box((.05, Y * 1.9, .22), (X + .10, -Y, H * .76), (0, 5, 0), color=OCHRE, bevel=.014)
                m.box((.06, .06, H * 1.02), (X + .04, back + .01, H * .5), (5, 5, 0), color=DARK, bevel=.012)
        m.box((X * 2 + .16, .10, .16), (0, .0, H + .06), color=DARK, bevel=.02)
        crane(m, .0, H + .10, 2 * Y + .06, .62, 1.0)
    if t == 4:   # two splayed bins on a spine that carries the coils and the crane
        for s in (-1, 1):
            with m.push((s * .44, 0, 0), (0, s * 7, 0)):
                bin_(m, X, Y, H)
                tail_lights(m, 0, back - .045, H * .88, .20)
                with m.push((0, back - .02, H * .12), (0, 0, 180)):
                    hazard(m, X * 1.6, .08, (0, 0, 0), n=6)
                m.box((X * 1.5, .05, H * .34), (0, back - .02, H * .52), (5, 0, 0), color=[c * .84 for c in OCHRE], bevel=.016)
            m.box((.05, Y * 1.7, .26), (s * (.44 + X + .13), -Y, H * .70), (0, s * 7, 0), color=OCHRE, bevel=.014)
        m.box((.20, Y * 2 + .06, H * .92), (0, -Y, H * .44), color=DARK, bevel=.03)
        for i in range(3):
            with m.push((0, back - .05, H * (.26 + i * .235)), (0, 0, -90)):
                coil(m, .115, 2, (0, 0, 0), emit=.85)
        m.box((1.30, .12, .12), (0, .0, H * .30), color=GUN, mat="steel", bevel=.02)
        m.box((1.20, .12, .12), (0, .0, H * .80), color=GUN, mat="steel", bevel=.02)
        crane(m, -.02, H + .02, 2 * Y + .02, .80, 1.25, 2)
        m.part("Hopper")
    m.part("Load", (0, -my - Y, mz + .02), "Hopper")
    if t < 4:
        load_(m, X, Y, H, 30 + t * 8)
    else:
        for s in (-1, 1):
            load_(m, X * .9, Y, H, 26, s * .47)
    m.part("Hopper")
    ex = X if t < 4 else .44 + X + .08
    socket(m, "SockRear", (0, back - (.02 if t < 4 else .12), H * .46), "Hopper")
    socket(m, "SockMast", (-ex - .02, -2 * Y + .06, H + .02), "Hopper")
    socket(m, "SockRim", (ex + .02, -2 * Y + .06, H + .02), "Hopper")
    m.pop()


def elbow_rams(m, t):
    """A sliding piston between two pivot pins. Both meshes point down in bind pose."""
    sh = SHOULDER[t] if t else 1.50
    o, u, f = ARMS[t][:3] if t else (.04, .50, .44)
    size = f / .44
    reach = [.18, .24, .32, .34, .43][t]
    for s, suffix in ((-1, "L"), (1, "R")):
        x = s * (.66 + o + reach)
        for upper in (True, False):
            z = sh - u + (.43 if upper else -.42) * f
            parent = ("UpperArm" if upper else "Forearm") + suffix
            m.part(parent)
            m.cyl(.048 * size, reach + .04, (x - s * reach / 2, 0, z), axis="x", color=GUN, seg=10)
            m.cyl(.029 * size, .025, (x + s * .04, 0, z), axis="x", color=YELLOW, seg=6)
            m.part(("Barrel" if upper else "Rod") + suffix, (x, 0, z), parent)
            with m.push((x, 0, z), scale=size):
                m.ball(.052, sub=2, color=DARK)
                if upper:
                    m.cyl(.042, .194, (0, 0, -.10), color=OCHRE, mat="paint", seg=14, bevel=.006)
                    for h in (.043, .157, .19):
                        m.cyl(.048, .016, (0, 0, -h), color=GUN, seg=12)
                    m.cyl(.044, .009, (0, 0, -.17), mat="plastic", color=HOT, emit=.26, seg=12)
                else:
                    m.cyl(.024, .205, (0, 0, -.105), color=(.88, .92, .98), gloss=.74, seg=12)


def module(kind, t):
    def make():
        m = Model(f"hod_{kind}_{t}")
        if t == 0:
            {"body": body_0, "arms": arms_0, "hopper": hopper_0}[kind](m)
        else:
            {"body": body_n, "arms": arms_n, "hopper": hopper_n}[kind](m, t)
        if kind == "arms":
            elbow_rams(m, t)
        m.export_opts = dict(ground=False, ao_dist=.35, rays=28, ao_floor=.36 if t else 0)
        return m
    return make


# ---- small touches: origin at the socket they hang on -------------------------------------------
def x_antenna(t):
    """Swarm: a control mast on the left rear corner of the hopper."""
    def make():
        m = Model(f"x_antenna_{t}")
        T = rgb("#48b3a5")
        m.box((.10, .10, .07), (0, 0, .0), color=DARK, bevel=.015)
        m.cyl(.018, .42 + .22 * t, (0, 0, .21 + .11 * t), color=GUN, mat="steel", seg=8)
        for i in range(1 + t):
            z = .26 + i * .13
            m.box((.30 - i * .06, .016, .016), (0, 0, z), color=GUN, mat="steel")
            for x in (-1, 1):
                m.cyl(.007, .14, (x * (.145 - i * .03), 0, z + .04), color=GUN, mat="steel", seg=5)
        m.ball(.026, (0, 0, .44 + .22 * t), mat="plastic", color=(.3, 1, .85), sub=1, emit=.8)
        if t == 2:
            m.lathe([(0, 0), (.09, .02), (.15, .07), (.14, .07), (.085, .03), (0, .012)], (0, .0, .60), (-60, 0, 25), color=T, seg=16, cap=False)
            m.cyl(.008, .12, (.0, .06, .64), (-60, 0, 25), color=GUN, seg=5)
            # drone dock: a lit ring held out behind the corner
            m.beam((0, 0, .06), (0, -.18, .10), .04, color=DARK)
            m.torus(.13, .022, (0, -.30, .11), color=DARK, seg=20, tseg=6)
            for a in range(6):
                m.ball(.017, (math.cos(R(a * 60)) * .13, -.30 + math.sin(R(a * 60)) * .13, .135), mat="plastic", color=(.3, 1, .85), sub=1, emit=.8)
        m.export_opts = dict(ground=False, ao_dist=.15)
        return m
    return make


def x_garden(t):
    """Biosphere: a window box on the back of the hopper, first moss, then flowers, then a sapling."""
    def make():
        m = Model(f"x_garden_{t}")
        L, W = (.30, .52, .27), rgb("#8a6a48")
        m.box((.46, .15, .13), (0, -.085, 0), mat="wood", color=W, bevel=.012)
        for x in (-1, 1):
            m.box((.03, .165, .15), (x * .17, -.085, 0), mat="steel", color=GUN)
        m.box((.43, .12, .03), (0, -.085, .06), mat="dirt", color=(.5, .4, .3))
        g = m.rng
        for i in range(10 + 5 * t):
            m.ball((g.uniform(.03, .055), g.uniform(.03, .05), g.uniform(.018, .04)), (g.uniform(-.21, .21), -.085 + g.uniform(-.055, .055), .075),
                   mat="grass", color=(L[0] * g.uniform(.8, 1.3), L[1] * g.uniform(.8, 1.2), L[2]), sub=1, dent=.01, dent_scale=20)
        for i in range(2 + t * 2):   # trailing moss
            x = g.uniform(-.21, .21)
            h = g.uniform(.08, .12 + .05 * t)
            m.tube([(x, -.15, .07), (x + .01, -.18, .03), (x + g.uniform(-.03, .03), -.175, -h)], [.020, .024, .006], "grass", (L[0] * g.uniform(.8, 1.2), L[1], L[2]), 5)
        if t >= 2:
            for i in range(9):
                x, y, h = -.20 + i * .05, -.085 + g.uniform(-.045, .045), g.uniform(.09, .17)
                c = [(.95, .80, .25), (.95, .95, .92), (.85, .35, .45), (.60, .45, .85)][i % 4]
                m.cyl(.005, h, (x, y, .07 + h / 2), mat="grass", color=L, seg=4)
                for a in range(5):
                    m.ball((.028, .017, .012), (x + math.cos(a * TAU / 5) * .026, y + math.sin(a * TAU / 5) * .026, .075 + h), (0, 0, a * 72), mat="plastic", color=c, sub=1)
                m.ball(.016, (x, y, .080 + h), mat="plastic", color=(.9, .65, .15), sub=1)
        if t >= 3:
            m.tube([(.10, -.085, .06), (.115, -.09, .20), (.09, -.08, .36), (.11, -.085, .50)], [.018, .015, .011, .006], "wood", (.50, .36, .25), 6)
            for i in range(16):
                a, z = i * 2.4, .30 + i * .022
                r = .15 * (1 - abs(i - 6) / 13)
                p = Vector((.10 + math.cos(a) * r, -.085 + math.sin(a) * r, z))
                m.ball((.062, .055, .042), p, (g.uniform(-30, 30), g.uniform(-30, 30), 0), mat="grass", color=(.36 * g.uniform(.8, 1.2), .60 * g.uniform(.85, 1.15), .24), sub=1, dent=.012, dent_scale=16)
        m.export_opts = dict(ground=False, ao_dist=.12)
        return m
    return make


def x_sledge():
    """Doctrine: Sledge. A forged hammer block strapped over the striking face (fist 0.27 m wide)."""
    m = Model("x_sledge")
    m.box((.35, .30, .10), (0, .02, -.045), mat="steel", color=(.40, .40, .43), bevel=.022, seg=2)
    m.box((.29, .24, .03), (0, .02, -.105), mat="steel", color=TUNGSTEN, bevel=.012)
    for s in (-1, 1):
        m.box((.025, .09, .20), (s * .165, .02, .07), color=RED, bevel=.008)
        m.cyl(.016, .02, (s * .18, .02, .10), axis="x", color=TUNGSTEN, seg=6, smooth=False)
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def x_flurry():
    """Doctrine: Flurry. Small booster jets beside the fist, and red wraps."""
    m = Model("x_flurry")
    for s in (-1, 1):
        m.cyl(.034, .17, (s * .175, -.01, .15), color=OCHRE, bevel=.010, seg=12)
        m.cyl(.026, .05, (s * .175, -.01, .255), color=GUN, r2=.036, seg=12)
        m.cyl(.026, .008, (s * .175, -.01, .278), mat="plastic", color=(.45, .8, 1), seg=12, emit=.8)
        m.lathe([(.034, 0), (.022, .035), (0, .055)], (s * .175, -.01, .065), (180, 0, 0), color=RED, seg=12)
    m.box((.285, .265, .035), (0, 0, .235), color=RED, bevel=.012)
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def x_jug():
    """Doctrine: Juggernaut. A bull bar in front of the hips."""
    m = Model("x_jug")
    for z, w in ((.05, .30), (-.10, .26)):
        m.tube([(-w, -.06, z), (-w * .82, .08, z), (0, .12, z), (w * .82, .08, z), (w, -.06, z)], .030, "paint", YELLOW, 8)
    for x in (-.15, .15):
        m.box((.05, .05, .27), (x, .10, -.025), color=DARK, bevel=.012)
        m.beam((x * .6, -.08, 0), (x, .10, 0), .05, color=DARK)
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def x_cour():
    """Doctrine: Courier. Swept fins and a pennant on the head (origin at the neck pivot)."""
    m = Model("x_cour")
    for s in (-1, 1):
        m.prism([(.06, .10), (-.05, .20), (-.24, .30), (-.17, .12), (-.08, .07)], .018, (s * .30, .02, 0), (90, 0, 90), color=rgb("#5f93c4"), bevel=.005)
    m.cyl(.007, .34, (-.20, -.08, .42), color=GUN, mat="steel", seg=5)
    m.prism([(0, 0), (-.24, .05), (0, .10)], .008, (-.20, -.085, .47), (90, 0, 90), mat="fabric", color=rgb("#5f93c4"))
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def x_smelt():
    """Doctrine: Smelter. A glowing crucible on the hopper rim."""
    m = Model("x_smelt")
    m.box((.12, .14, .06), color=DARK, bevel=.014)
    m.lathe([(.055, .03), (.10, .08), (.115, .24), (.095, .24), (.08, .20), (0, .19)], color=(.35, .33, .33), mat="rust", seg=16, cap=False)
    m.cyl(.085, .01, (0, 0, .205), mat="plastic", color=HOT, seg=16, emit=0.45)
    m.torus(.113, .013, (0, 0, .15), color=RED, seg=16, tseg=5)
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def x_over():
    """Doctrine: Overdrive. A tesla coil on the hopper rim."""
    m = Model("x_over")
    m.cyl(.075, .06, color=DARK, bevel=.012, seg=14)
    m.cyl(.035, .26, (0, 0, .15), mat="plastic", color=(.16, .16, .17), seg=12)
    for i in range(6):
        m.torus(.044, .010, (0, 0, .06 + i * .032), mat="steel", color=COPPER, seg=14, tseg=5)
    m.torus(.070, .026, (0, 0, .29), mat="steel", color=TUNGSTEN, seg=18, tseg=8)
    m.ball(.038, (0, 0, .31), mat="plastic", color=(.5, .85, 1), sub=2, emit=.9)
    m.export_opts = dict(ground=False, ao_dist=.12)
    return m


def bot_picker():
    """Knee-high scavenger that gathers loose scrap: six wheels, a scoop and a little bin."""
    m = Model("picker")
    G = rgb("#5f7d6a")
    m.box((.44, .62, .20), (0, 0, .30), color=G, bevel=.04, seg=2)
    m.box((.40, .34, .24), (0, -.10, .50), mat="steel", color=GUN, bevel=.02, taper=(1.15, 1.15))
    m.box((.36, .30, .02), (0, -.10, .60), mat="rust", color=(.5, .5, .5))
    m.box((.24, .16, .13), (0, .24, .46), color=DARK, bevel=.03)
    m.cyl(.045, .05, (0, .33, .47), axis="y", mat="plastic", color=AMBER, seg=14, emit=.8)
    for s in (-1, 1):
        m.tube([(s * .15, .10, .52), (s * .16, .06, .72)], .006, "steel", GUN, 5, False)
        for y in (-.24, 0, .24):
            m.torus(.09, .045, (s * .27, y, .135), (0, 90, 0), color=(.9, .9, .9), seg=14, tseg=6)
            m.cyl(.06, .07, (s * .27, y, .135), axis="x", mat="steel", color=GUN, seg=10)
    m.part("Arm", (0, .30, .26), "Body")
    for s in (-1, 1):
        m.beam((s * .17, .26, .26), (s * .19, .48, .12), .035, color=DARK)
    m.prism([(-.02, 0), (.16, 0), (.18, .03), (.02, .05), (0, .16), (-.03, .16)], .46, (0, .46, .04), (90, 0, 90), mat="steel", color=GUN)
    m.export_opts = dict(ao_dist=.3)
    return m


def bot_breaker():
    """Squat tracked demolition bot with a jackhammer snout."""
    m = Model("breaker")
    C = rgb("#8e3b2c")
    for s in (-1, 1):
        prof = [(-.55, .22), (-.42, .04), (.42, .04), (.58, .24), (.46, .42), (-.44, .42)]
        m.prism(prof, .22, (s * .42, 0, 0), (90, 0, 90), mat="rubber", color=(.9, .9, .9), bevel=.03)
        for y in (-.36, -.12, .12, .36):
            m.cyl(.10, .24, (s * .43, y, .16), axis="x", mat="steel", color=GUN, seg=12, bevel=.01)
        m.box((.26, .90, .04), (s * .42, 0, .45), color=C, bevel=.015)
    m.box((.62, .86, .40), (0, -.03, .48), color=C, bevel=.06, seg=2)
    m.box((.50, .36, .26), (0, -.22, .78), color=DARK, bevel=.05, seg=2)
    m.box((.40, .03, .07), (0, -.035, .80), color=(.05, .05, .05))
    m.cyl(.03, .03, (-.09, -.02, .80), axis="y", mat="plastic", color=(1, .3, .1), seg=12, emit=.9)
    m.cyl(.03, .03, (.09, -.02, .80), axis="y", mat="plastic", color=(1, .3, .1), seg=12, emit=.9)
    m.tube([(.2, -.42, .7), (.2, -.48, .95), (.2, -.5, 1.05)], .035, "rust", (.8, .7, .6), 8)
    m.part("Arm", (0, .30, .62), "Body")
    m.cyl(.13, .34, (0, .32, .62), axis="x", color=DARK, bevel=.02, seg=16)
    m.box((.20, .50, .20), (0, .58, .60), color=C, bevel=.035)
    for s in (-1, 1):
        piston(m, (s * .14, .30, .66), (s * .10, .82, .58), .03)
    m.cyl(.075, .20, (0, .90, .58), axis="y", mat="steel", color=GUN, seg=14)
    m.lathe([(.0, .30), (.025, .22), (.055, .0), (.055, -.04)], (0, 1.02, .58), (-90, 0, 0), color=(.85, .85, .85), seg=10)
    m.export_opts = dict(ao_dist=.35)
    return m


def bot_hauler():
    """Flying cargo drone: takes scrap from the player's hopper to the Reclaimer."""
    m = Model("hauler")
    B = rgb("#4f6577")
    m.box((.60, .80, .22), (0, 0, .0), color=B, bevel=.07, seg=2)
    m.box((.34, .30, .12), (0, .32, .09), color=DARK, bevel=.03)
    m.cyl(.055, .05, (0, .42, -.01), axis="y", mat="plastic", color=(.35, .8, 1), seg=16, emit=.8)
    m.box((.46, .56, .26), (0, -.05, -.23), mat="steel", color=GUN, bevel=.03, taper=(1.12, 1.12))
    for sx in (-1, 1):
        for sy in (-1, 1):
            c = (sx * .62, sy * .46, .06)
            m.beam((sx * .25, sy * .25, .02), c, .06, .05, color=DARK)
            m.torus(.25, .022, c, mat="paint", color=B, seg=22, tseg=6, squash=2.4)
            m.cyl(.05, .12, c, color=GUN, seg=10)
    for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1))):
        c = Vector((sx * .62, sy * .46, .09))
        m.part(f"Rotor{i}", c, "Body")
        m.box((.44, .045, .008), c, (8, 0, 0), mat="plastic", color=(.12, .12, .12))
        m.box((.045, .44, .008), c, (0, 8, 0), mat="plastic", color=(.12, .12, .12))
    m.export_opts = dict(ground=False, ao_dist=.3)
    return m


def bot_sower():
    """Gentle long-legged gardener that carries a glass seed drum."""
    m = Model("sower")
    W = rgb("#a7ac93")
    m.cyl(.24, .16, (0, 0, .78), color=W, bevel=.04, seg=20)
    m.lathe([(.21, .86), (.235, .95), (.235, 1.16), (.19, 1.28), (.06, 1.34)], mat="plastic", color=rgb("#58703f"), seg=20, gloss=.8)
    m.cyl(.09, .06, (0, 0, 1.36), color=DARK, bevel=.015, seg=14)
    m.box((.20, .14, .12), (0, .24, .80), color=DARK, bevel=.03)
    m.cyl(.04, .04, (0, .32, .80), axis="y", mat="plastic", color=(.5, 1, .45), seg=14, emit=.8)
    m.tube([(0, -.05, 1.38), (0, .10, 1.52), (0, .34, 1.46), (0, .44, 1.26)], .02, "rubber", (.9, .9, .9))
    m.lathe([(.05, 0), (.02, .09)], (0, .44, 1.17), color=GUN, seg=10)
    for i in range(4):
        a = R(45 + i * 90)
        d = Vector((math.cos(a), math.sin(a), 0))
        p = d * .20 + Vector((0, 0, .76))
        m.part(f"Leg{i}", p, "Body")
        k = d * .50 + Vector((0, 0, .92))
        f = d * .62
        m.beam(p, k, .05, color=W)
        m.ball(.045, k, color=DARK, sub=1)
        m.beam(k, f + Vector((0, 0, .04)), .04, mat="steel", color=GUN)
        m.cyl(.07, .04, f + Vector((0, 0, .02)), color=DARK, seg=10)
    m.export_opts = dict(ao_dist=.3)
    return m


# ---- upgraded bots: tiers 1..3 grow, and gain limbs, tools, armour and lamps ---------------------
def lamp(m, r, loc, col=AMBER, emit=.8):
    m.cyl(r * 1.35, r * .9, loc, axis="y", color=DARK, bevel=r * .2, seg=16)
    m.cyl(r, r * .3, Vector(loc) + Vector((0, r * .5, 0)), axis="y", mat="plastic", color=col, seg=16, emit=emit)


def claw_arm(m, name, base, elbow, tip, q, col):
    """Two-segment grabber with a three-finger claw, as a part that pivots at its base."""
    m.part(name, base, "Body")
    a, b, c = Vector(base), Vector(elbow), Vector(tip)
    m.ball(.06 * q, a, color=DARK, sub=2)
    m.beam(a, b, .06 * q, .07 * q, "paint", col, bevel=.012)
    m.ball(.05 * q, b, color=DARK, sub=2)
    m.beam(b, c, .045 * q, .05 * q, "steel", GUN, bevel=.008)
    piston(m, a.lerp(b, .3) + Vector((0, 0, .05 * q)), b.lerp(c, .4) + Vector((0, 0, .04 * q)), .014 * q)
    d = (c - b).normalized()
    e = [math.degrees(x) for x in d.to_track_quat("Z", "Y").to_euler()]
    m.cyl(.045 * q, .05 * q, c, e, color=DARK, seg=12)
    for j in range(3):
        with m.push(c, e):
            with m.push((0, 0, 0), (0, 0, j * 120)):
                m.tube([(.03 * q, 0, 0), (.095 * q, 0, .06 * q), (.02 * q, 0, .15 * q)], [.016 * q, .016 * q, .006 * q], "steel", TUNGSTEN, 5)


def picker_n(t):
    m = Model(f"picker_{t}")
    G, Gd = rgb("#5f7d6a"), rgb("#48604f")
    q = [1, 1.18, 1.40, 1.70][t]
    wr = [0, .125, .145, .215][t]                      # wheel radius
    L, W = .64 * q, .46 * q
    zc = wr + .15 * q
    m.box((W, L, .19 * q), (0, 0, zc), color=G, bevel=.04, seg=2)
    m.box((W * .8, L * 1.02, .07 * q), (0, 0, zc - .11 * q), color=DARK, bevel=.02)
    # bin
    bh, bz = [0, .30, .36, .46][t] * q * .9, zc + .09 * q
    with m.push((0, -.10 * q, bz)):
        X, Y = W * .50, .20 * q
        for s in (-1, 1):
            m.box((.022, Y * 2, bh), (s * X, 0, bh / 2), (0, s * 7, 0), mat="steel" if t < 3 else "paint", color=GUN if t < 3 else G, bevel=.006)
            m.box((X * 2, .022, bh), (0, s * Y, bh / 2), (-s * 7, 0, 0), mat="steel" if t < 3 else "paint", color=GUN if t < 3 else G, bevel=.006)
            m.box((X * 2 + .09, .035, .035), (0, s * (Y + .02 + bh * .06), bh), color=YELLOW if t > 1 else DARK, bevel=.008)
            m.box((.035, Y * 2 + .09, .035), (s * (X + .02 + bh * .06), 0, bh), color=YELLOW if t > 1 else DARK, bevel=.008)
            for y in (-.5, .5):
                m.box((.03, .035, bh), (s * (X + .015), y * Y * 1.2, bh / 2), (0, s * 7, 0), color=DARK)
        for i in range(12 + 5 * t):
            mt, c = m.rng.choice(SCRAP)
            m.box([m.rng.uniform(.06, .13) * q for _ in range(3)], (m.rng.uniform(-.7, .7) * X, m.rng.uniform(-.7, .7) * Y, bh * (.35 + .45 * i / (12 + 5 * t))),
                  [m.rng.uniform(0, 360) for _ in range(3)], mt, c, .008)
        with m.push((0, -Y - .06, bh * .30), (0, 0, 180)):
            hazard(m, X * 1.5, .06, (0, 0, 0), n=6)
    # wheels
    ys = {1: (-.38, 0, .38), 2: (-.42, -.14, .14, .42), 3: (-.36, .06, .44)}[t]
    for s in (-1, 1):
        for y in ys:
            c = (s * (W / 2 + wr * .42), y * L, wr)
            m.torus(wr * .68, wr * .33, c, (0, 90, 0), color=(.9, .9, .9), seg=18, tseg=8, squash=1.25)
            m.cyl(wr * .45, wr * .62, c, axis="x", mat="steel", color=GUN if t < 3 else YELLOW, seg=12, bevel=.01)
            if t == 3:
                for a in range(10):
                    m.box((wr * .80, wr * .16, wr * .12), (c[0], c[1] + math.cos(R(a * 36)) * wr * .98, c[2] + math.sin(R(a * 36)) * wr * .98), (a * 36 + 90, 0, 0), mat="rubber", color=(.8, .8, .8))
        if t >= 2:   # fenders
            fx = s * (W / 2 + wr * .42)
            m.box((wr * .95, L * 1.08, .035), (fx, 0, wr * 2.12), color=G, bevel=.012)
            for y in (-1, 1):
                m.box((wr * .95, .035, wr * .7), (fx, y * L * .60, wr * 1.80), (y * -38, 0, 0), color=Gd, bevel=.012)
    # head
    hy, hz = L * .40, zc + .19 * q
    m.box((.27 * q, .18 * q, .16 * q), (0, hy, hz), color=DARK if t < 2 else G, bevel=.03, seg=2)
    m.box((.29 * q, .10 * q, .025 * q), (0, hy + .06 * q, hz + .085 * q), (-10, 0, 0), color=DARK, bevel=.006)
    lamp(m, .052 * q, (0, hy + .09 * q, hz))
    for s in (-1, 1):
        m.tube([(s * .10 * q, hy - .06 * q, hz + .06 * q), (s * .14 * q, hy - .10 * q, hz + .32 * q)], .007, "steel", GUN, 5, False)
        m.ball(.014, (s * .14 * q, hy - .10 * q, hz + .32 * q), mat="plastic", color=(1, .3, .1), sub=1, emit=.7)
        if t >= 2:
            m.box((.06, .05, .05), (s * .19 * q, hy + .09 * q, hz + .02), color=DARK, bevel=.01)
            m.box((.045, .01, .035), (s * .19 * q, hy + .09 * q + .027, hz + .02), mat="plastic", color=(1, .85, .55), emit=.75)
    if t == 3:   # beacon bar and exhausts over the cab
        m.box((.42 * q, .05, .05), (0, hy - .05, hz + .17 * q), color=DARK, bevel=.012)
        for i in range(4):
            m.box((.075 * q, .012, .034), ((i - 1.5) * .10 * q, hy - .022, hz + .17 * q), mat="plastic", color=(1, .85, .55), emit=.7)
        for s in (-1, 1):
            m.box((.03, .04, .12 * q), (s * .12 * q, hy - .05, hz + .11 * q), color=DARK)
            stack(m, .035, [(s * W * .56, L * .20, zc + .05), (s * W * .60, L * .20, zc + .30 * q), (s * W * .62, L * .16, zc + .62 * q)])
    # scoop
    m.part("Arm", (0, L * .48, zc - .04 * q), "Body")
    sw = [0, .56, .66, 1.04][t] * q * .92
    for s in (-1, 1):
        m.beam((s * W * .38, L * .42, zc - .04 * q), (s * sw * .40, L * .5 + .26 * q, .13 * q), .045 * q, color=DARK)
    m.prism([(-.02, 0), (.17, 0), (.19, .03), (.02, .055), (0, .19), (-.035, .19)], sw, (0, L * .5 + .24 * q, .035), (90, 0, 90), mat="steel", color=GUN)
    for s in (-1, 1):
        m.prism([(-.03, 0), (.17, 0), (0, .19), (-.035, .19)], .02, (s * sw / 2, L * .5 + .24 * q, .035), (90, 0, 90), color=YELLOW)
    if t >= 2:
        for i in range(5 + 2 * (t - 2)):
            n = 5 + 2 * (t - 2)
            m.box((.035 * q, .14, .026), ((i / (n - 1) - .5) * sw * .9, L * .5 + .24 * q + .165, .054), mat="steel", color=TUNGSTEN)
        for s, S in ((-1, "L"), (1, "R")):
            claw_arm(m, "Claw" + S, (s * W * .52, L * .30, zc + .10 * q), (s * W * (.86 + .1 * (t - 2)), L * .52, zc + (.34 + .1 * (t - 2)) * q), (s * W * .62, L * .52 + .26 * q, zc + .10 * q), q * (1 + .2 * (t - 2)), G)
    m.export_opts = dict(ao_floor=.36, ao_dist=.3)
    return m


def jackhammer(m, name, x, z, q, C, big=False):
    m.part(name, (x, .30 * q, z), "Body")
    with m.push((x, 0, z)):
        m.cyl(.13 * q, .32 * q, (0, .32 * q, 0), axis="x", color=DARK, bevel=.02, seg=18)
        m.box((.21 * q, .50 * q, .21 * q), (0, .58 * q, -.01), color=C, bevel=.035, seg=2)
        m.box((.13 * q, .36 * q, .05), (0, .58 * q, .115 * q), color=DARK, bevel=.012)
        for s in (-1, 1):
            piston(m, (s * .145 * q, .30 * q, .04), (s * .11 * q, .84 * q, -.02), .030 * q)
        m.cyl(.085 * q, .20 * q, (0, .92 * q, -.02), axis="y", mat="steel", color=GUN, seg=16, bevel=.012)
        for i in range(2):
            m.torus(.088 * q, .014 * q, (0, (.87 + i * .09) * q, -.02), (90, 0, 0), color=RED, seg=16, tseg=5)
        m.lathe([(0, .34 * q), (.03 * q, .25 * q), (.064 * q, .02 * q), (.064 * q, -.04 * q)][::-1], (0, 1.03 * q, -.02), (-90, 0, 0), color=TUNGSTEN, seg=12, gloss=.3)
        if big:
            m.torus(.070 * q, .016 * q, (0, 1.10 * q, -.02), (90, 0, 0), mat="plastic", color=HOT, seg=16, tseg=6, emit=0.20)


def breaker_n(t):
    m = Model(f"breaker_{t}")
    C, Cd = rgb("#8e3b2c"), rgb("#6e2e23")
    q = [1, 1.16, 1.34, 1.55][t]
    tx = [0, .46, .50, .56][t] * q
    tl = [0, 1.05, 1.15, 1.35][t]
    for s in (-1, 1):
        segs = [(0, tl, 1.0)] if t < 3 else [(-.36, .66, 1.0), (.40, .66, 1.0)]      # tier 3 stands on four track pods
        for yc, l, h in segs:
            prof = [(-.55 * l, .22), (-.42 * l, .02), (.42 * l, .02), (.58 * l, .24), (.46 * l, .44), (-.44 * l, .44)]
            m.prism([((y + yc) * q, z * q * h) for y, z in prof], .25 * q, (s * tx, 0, 0), (90, 0, 90), mat="rubber", color=(.9, .9, .9), bevel=.03)
            n = 4 if t < 3 else 3
            for i in range(n):
                m.cyl(.105 * q, .27 * q, (s * tx, (yc + (i / (n - 1) - .5) * .74 * l) * q, .17 * q), axis="x", mat="steel", color=GUN, seg=14, bevel=.01)
            for i in range(9 if t < 3 else 6):   # treads
                k = 9 if t < 3 else 6
                m.box((.28 * q, .035 * q, .03), (s * tx, (yc + (i / (k - 1) - .5) * .80 * l) * q, .445 * q), mat="steel", color=(.35, .35, .36), smooth=False)
            m.box((.30 * q, .92 * l * q, .045), (s * tx, yc * q, .50 * q), color=C, bevel=.015)
            if t >= 2:   # side skirts
                m.box((.04, .74 * l * q, .20 * q), (s * (tx + .16 * q), yc * q, .38 * q), (0, s * -8, 0), color=Cd, bevel=.014)
                for i in range(3):
                    m.cyl(.02, .02, (s * (tx + .185 * q), (yc + (i - 1) * .24 * l) * q, .40 * q), axis="x", color=TUNGSTEN, seg=6, smooth=False)
    hw = .33 * q
    m.box((hw * 2, .92 * q, .42 * q), (0, -.03 * q, .52 * q), color=C, bevel=.06, seg=2)
    m.box((hw * 1.5, .08, .20 * q), (0, .44 * q, .56 * q), (-14, 0, 0), color=Cd, bevel=.02)
    # cab with a slit of eyes
    cz = .84 * q
    m.box((.54 * q, .40 * q, .28 * q), (0, -.22 * q, cz), color=DARK if t < 2 else C, bevel=.05, seg=2, taper=(.88, .84))
    m.box((.44 * q, .05, .09 * q), (0, -.022 * q, cz + .01), color=(.05, .05, .05), bevel=.01)
    for x in ((-.10, .10) if t < 3 else (-.14, 0, .14)):
        m.cyl(.036 * q, .04, (x * q, .008, cz + .01), axis="y", mat="plastic", color=(1, .3, .1), seg=14, emit=.8)
    m.box((.56 * q, .14, .04), (0, .0, cz + .085 * q), (-10, 0, 0), color=Cd, bevel=.01)
    for s in ((1,) if t == 1 else (-1, 1)):
        stack(m, .04 * q, [(s * .21 * q, -.40 * q, .68 * q), (s * .22 * q, -.47 * q, .92 * q), (s * .24 * q, -.51 * q, (1.08 + .10 * t) * q)])
    if t >= 2:   # engine block and roll cage
        m.box((.50 * q, .22 * q, .26 * q), (0, -.50 * q, .62 * q), mat="steel", color=GUN, bevel=.03)
        for i in range(4):
            m.box((.44 * q, .02, .022), (0, -.615 * q, (.54 + i * .05) * q), color=DARK, smooth=False)
        for s in (-1, 1):
            m.tube([(s * .30 * q, .16 * q, .70 * q), (s * .30 * q, .06 * q, 1.02 * q), (s * .29 * q, -.36 * q, 1.03 * q), (s * .29 * q, -.44 * q, .72 * q)], .024 * q, "paint", YELLOW, 8)
        m.tube([(-.30 * q, .06 * q, 1.02 * q), (.30 * q, .06 * q, 1.02 * q)], .024 * q, "paint", YELLOW, 8, False)
        for x in (-.16, .16):
            m.box((.09 * q, .05, .07 * q), (x * q, .08 * q, 1.02 * q), color=DARK, bevel=.01)
            m.box((.07 * q, .012, .05 * q), (x * q, .08 * q + .03, 1.02 * q), mat="plastic", color=(1, .85, .55), emit=.75)
    # dozer blade
    bw = (tx * 2 + .30 * q) * (1.0 if t < 3 else 1.05)
    m.prism([(0, 0), (.10, .0), (.05, .12), (.05, .24), (.11, .36), (.05, .38), (-.01, .24), (-.01, .10)], bw, (0, (.60 + .14 * (t == 3)) * q + .02 * t, .04), (90, 0, 90), mat="steel", color=GUN, bevel=.008)
    hazard(m, bw * .9, .07, (0, (.60 + .14 * (t == 3)) * q + .02 * t + .055, .23), n=9)
    for s in (-1, 1):
        m.beam((s * hw * .8, .36 * q, .40 * q), (s * hw * .9, (.60 + .14 * (t == 3)) * q, .20), .07, color=DARK)
        if t == 3:
            for y in (0, .12):
                spike(m, .035, .14, (s * bw * .5, (.72 + y * .4) * q, .14 + y * 1.4), (0, s * 90, 0))
    if t == 1:
        jackhammer(m, "Arm", 0, .74, 1.22, C)
    if t == 2:
        jackhammer(m, "Arm", -.25 * q, .66 * q, 1.18, C)
        jackhammer(m, "ArmB", .25 * q, .66 * q, 1.18, C)
    if t == 3:   # two hammers around one heated ram
        for x in (-1, 1):
            m.box((.14 * q, .30 * q, .30 * q), (x * .42 * q, .22 * q, .74 * q), color=Cd, bevel=.03)
        jackhammer(m, "Arm", -.42 * q, .78 * q, 1.35, C)
        jackhammer(m, "ArmB", .42 * q, .78 * q, 1.35, C)
        m.part("ArmC", (0, .26 * q, .62 * q), "Body")
        m.cyl(.15 * q, .40 * q, (0, .26 * q, .62 * q), axis="x", color=DARK, bevel=.02, seg=18)
        m.box((.30 * q, .60 * q, .27 * q), (0, .56 * q, .60 * q), color=C, bevel=.045, seg=2)
        hazard(m, .24 * q, .06 * q, (0, .56 * q, .74 * q), (90, 0, 0), 5)
        m.cyl(.13 * q, .16 * q, (0, .92 * q, .60 * q), axis="y", mat="steel", color=GUN, bevel=.02, seg=20)
        m.torus(.125 * q, .022 * q, (0, 1.01 * q, .60 * q), (90, 0, 0), mat="plastic", color=HOT, seg=20, tseg=6, emit=0.23)
        m.lathe([(.12 * q, 0), (.13 * q, .10 * q), (.06 * q, .30 * q), (0, .36 * q)], (0, 1.00 * q, .60 * q), (-90, 0, 0), color=TUNGSTEN, seg=8, gloss=.3)
    m.export_opts = dict(ao_floor=.36, ao_dist=.35)
    return m


def hauler_n(t):
    m = Model(f"hauler_{t}")
    B, Bd, CY = rgb("#4f6577"), rgb("#3b4c5a"), (.35, .8, 1)
    q = [1, 1.18, 1.38, 1.62][t]
    m.box((.60 * q, (.82 + .10 * t) * q, .23 * q), (0, 0, 0), color=B, bevel=.07, seg=2)
    m.box((.30 * q, (.60 + .10 * t) * q, .06), (0, -.02, .125 * q), color=Bd, bevel=.02)
    m.box((.36 * q, .32 * q, .14 * q), (0, .34 * q, .09 * q), color=DARK, bevel=.03, seg=2)
    ny = (.41 + .05 * t) * q
    lamp(m, (.055 + .01 * t) * q, (0, ny, -.01), CY)
    for s in (-1, 1):
        m.box((.05, .012, .035), (s * .19 * q, ny + .005, .03), mat="plastic", color=(1, .85, .55), emit=.6)
    # cargo
    if t == 1:
        m.box((.52 * q, .62 * q, .32 * q), (0, -.05 * q, -.27 * q), mat="steel", color=GUN, bevel=.03, taper=(1.12, 1.12))
        for s in (-1, 1):
            m.box((.05, .66 * q, .30 * q), (s * .27 * q, -.05 * q, -.26 * q), (0, s * 4, 0), color=B, bevel=.01)
    else:
        n = 2 if t == 2 else 3
        cl = (.44 if t == 2 else .40) * q
        for i in range(n):
            y = (i - (n - 1) / 2) * (cl + .03) - .03
            m.box((.60 * q, cl, .42 * q), (0, y, -.35 * q), color=[YELLOW, B, OCHRE][i], bevel=.025)
            for j in range(5):
                for s in (-1, 1):
                    m.box((.02, .025, .36 * q), (s * .305 * q, y + (j - 2) * cl * .2, -.35 * q), color=DARK, smooth=False)
        m.box((.50 * q, (.95 + .2 * (t - 2)) * q, .06), (0, -.03, -.125 * q), mat="steel", color=GUN, bevel=.012)
        for s in (-1, 1):   # side tanks
            m.cyl(.085 * q, .62 * q, (s * .37 * q, -.05, -.02), axis="y", color=RED, bevel=.035, seg=16)
            for y in (-.16, .16):
                m.torus(.088 * q, .010, (s * .37 * q, y * q - .05, -.02), (90, 0, 0), mat="steel", color=GUN, seg=16, tseg=5)
    zb = {1: -.46, 2: -.60, 3: -.60}[t] * q
    for s in (-1, 1):   # skids
        m.tube([(s * .36 * q, -.44 * q, zb), (s * .36 * q, .36 * q, zb), (s * .36 * q, .48 * q, zb + .08)], .020 * q, "steel", GUN, 7)
        for y in (-.28, .24):
            m.tube([(s * .24 * q, y * q, -.06), (s * .35 * q, y * q, -.22 * q), (s * .36 * q, y * q, zb)], .016 * q, "paint", DARK, 6)
    if t >= 2:   # grabbers hang at the nose
        for s, S in ((-1, "L"), (1, "R")):
            claw_arm(m, "Claw" + S, (s * .20 * q, .46 * q, -.10 * q), (s * .30 * q, .66 * q, -.24 * q), (s * .16 * q, .74 * q, -.46 * q), 1.25 * q * .9, B)
        m.part("Body")
    if t == 3:   # tail fins and a jet
        for s in (-1, 1):
            nozzle(m, .10 * q, .22 * q, (s * .17 * q, -.62 * q, .02), (-90, 0, 0), .9)
            m.prism([(-.10, 0), (-.42, .34), (-.56, .34), (-.42, 0)], .025, (s * .25 * q, -.20 * q, .08 * q), (90, 0, 90), color=OCHRE, bevel=.006)
    # rotors
    r = [0, .30, .29, .30][t] * q
    pos = {1: [(sx * .70, sy * .50, .06) for sx in (-1, 1) for sy in (-1, 1)],
           2: [(sx * x, y, .10) for sx in (-1, 1) for x, y in ((.66, -.68), (.86, 0), (.66, .68))],
           3: [(sx * x, y, z) for sx in (-1, 1) for x, y, z in ((.62, -.78, .20), (.92, -.30, .06), (.92, .34, .06), (.62, .82, .20))]}[t]
    for x, y, z in pos:
        c = Vector((x, y, z)) * q
        m.beam((math.copysign(.24, x) * q, y * .55 * q, .04), c, .075 * q, .055 * q, color=DARK, bevel=.01)
        m.lathe([(r + .012, -.055 * q), (r + .040, -.03 * q), (r + .034, .045 * q), (r + .010, .055 * q), (r + .004, 0), (r + .012, -.055 * q)], c, mat="paint", color=B if t < 3 else OCHRE, seg=26, cap=False)
        m.cyl(.055 * q, .13 * q, c, color=GUN, seg=12, bevel=.01)
        for a in (0, 90):
            m.box((r * 2, .02, .02), c - Vector((0, 0, .045 * q)), (0, 0, a + 45), mat="steel", color=GUN)
        o = Vector((x, y, 0)).normalized()
        m.ball(.018 * q, c + o * (r + .045), mat="plastic", color=(1, .15, .08) if x < 0 else (.2, 1, .4), sub=1, emit=.8)
    for i, p in enumerate(pos):
        c = Vector(p) * q + Vector((0, 0, .025))
        m.part(f"Rotor{i}", c, "Body")
        for a in ((0, 90) if t < 3 else (0, 60, 120)):
            m.box((r * 1.88, .055 * q, .008), c, (8, 0, a), mat="plastic", color=(.12, .12, .12))
        m.cyl(.04 * q, .05, c, color=YELLOW, seg=10)
    m.export_opts = dict(ao_floor=.36, ground=False, ao_dist=.3)
    return m


def foliage(m, c, r, n, col=(.36, .58, .24), mat="grass"):
    g = m.rng
    for i in range(n):
        a, z = i * 2.4, (i + .5) / n * 2 - 1
        k = math.sqrt(max(0, 1 - z * z))
        p = Vector(c) + Vector((math.cos(a) * k, math.sin(a) * k, z * .8)) * r * .62
        f = g.uniform(.78, 1.22)
        m.ball((r * .46, r * .42, r * .34), p, (g.uniform(-40, 40), g.uniform(-40, 40), 0), mat=mat, color=tuple(x * f for x in col), sub=1, dent=r * .10, dent_scale=4 / r)


def sower_n(t):
    m = Model(f"sower_{t}")
    W, Wd, GR = rgb("#a7ac93"), rgb("#7d8468"), (.5, 1, .45)
    q = [1, 1.18, 1.38, 1.62][t]
    zb = [0, .84, .92, 1.10][t]
    m.cyl(.26 * q, .18 * q, (0, 0, zb), color=W, bevel=.045, seg=24)
    m.cyl(.20 * q, .10 * q, (0, 0, zb - .12 * q), color=DARK, bevel=.03, seg=20)
    m.torus(.262 * q, .016 * q, (0, 0, zb), color=Wd, seg=24, tseg=6)
    m.box((.24 * q, .16 * q, .15 * q), (0, .27 * q, zb + .01), color=DARK if t < 2 else W, bevel=.035, seg=2)
    lamp(m, (.044 + .006 * t) * q, (0, .355 * q, zb + .01), GR)
    top = zb + .09 * q
    if t == 1:   # one big seed drum with two smaller ones
        m.lathe([(.22, 0), (.25, .09), (.25, .32), (.20, .46), (.06, .53)], (0, 0, top), mat="plastic", color=rgb("#58703f"), seg=22, gloss=.8, )
        for z in (.10, .31):
            m.torus(.255, .014, (0, 0, top + z), color=Wd, seg=22, tseg=6)
        m.cyl(.09, .07, (0, 0, top + .55), color=DARK, bevel=.015, seg=14)
        for s in (-1, 1):
            m.lathe([(.07, 0), (.10, .04), (.10, .26), (.07, .31), (.02, .33)], (s * .36, -.04, zb - .08), mat="plastic", color=rgb("#8a9a3f"), seg=16, gloss=.7)
            m.beam((s * .20, -.04, zb), (s * .30, -.04, zb), .05, color=DARK)
        m.tube([(0, -.05, top + .57), (0, .12, top + .72), (0, .42, top + .64), (0, .54, top + .36)], .024, "rubber", (.9, .9, .9))
        m.lathe([(.075, 0), (.025, .12)], (0, .54, top + .24), color=GUN, seg=12)
    else:        # an open greenhouse: soil tray, plants, cage ribs
        r, h = (.30 * q, .46 * q) if t == 2 else (.36 * q, .62 * q)
        m.lathe([(r * .75, 0), (r * 1.06, .04 * q), (r * 1.10, .15 * q), (r * .98, .15 * q), (r * .95, .10 * q), (0, .10 * q)], (0, 0, top), color=W, seg=26, cap=False)
        m.cyl(r * .97, .02, (0, 0, top + .115 * q), mat="dirt", color=(.5, .4, .3), seg=22)
        for i in range(8):
            a = R(i * 45)
            pts = [(math.cos(a) * r * k, math.sin(a) * r * k, top + .13 * q + h * z) for k, z in ((1.04, 0), (1.06, .35), (.84, .74), (.45, .95), (.0, 1.02))]
            m.tube(pts, .011 * q, "steel", (.9, .92, .9), 6)
        m.torus(r * 1.06, .012 * q, (0, 0, top + .13 * q + h * .38), mat="steel", color=(.9, .92, .9), seg=26, tseg=6)
        m.cyl(.07 * q, .05 * q, (0, 0, top + .13 * q + h * 1.03), color=Wd, bevel=.012, seg=14)
        g = m.rng
        for i in range(12):
            a, d = i * 2.4, r * (.35 + .5 * (i % 3) / 2)
            foliage(m, (math.cos(a) * d, math.sin(a) * d, top + .15 * q), .075 * q, 3, (.34, .56, .22))
        fc = [(.95, .80, .25), (.95, .95, .92), (.85, .35, .45), (.60, .45, .85)]
        for i in range(10):
            a, d = i * 2.4 + 1, r * g.uniform(.5, .85)
            p = Vector((math.cos(a) * d, math.sin(a) * d, top + (.24 + .05 * (i % 3)) * q))
            m.cyl(.006, .14 * q, p - Vector((0, 0, .07 * q)), mat="grass", color=(.3, .5, .25), seg=4)
            m.ball((.034 * q, .034 * q, .018 * q), p, mat="plastic", color=fc[i % 4], sub=1)
        if t == 2:
            foliage(m, (0, 0, top + .30 * q), .14 * q, 12)
        else:   # a small tree grows out of the cage top
            m.tube([(0, 0, top + .1 * q), (.02, .01, top + .34 * q), (-.02, 0, top + .55 * q)], [.035 * q, .026 * q, .016 * q], "wood", (.5, .36, .25), 7)
            foliage(m, (0, 0, top + .50 * q), .27 * q, 34, (.93, .60, .70), "plaster")
        # sprayer boom
        bw = (.42 if t == 2 else .60) * q
        m.tube([(0, .24 * q, zb + .10 * q), (0, .44 * q, zb + .22 * q), (0, .60 * q, zb + .12 * q)], .022 * q, "rubber", (.9, .9, .9))
        m.cyl(.018 * q, bw * 2, (0, .60 * q, zb + .10 * q), axis="x", mat="steel", color=GUN, seg=10)
        for i in range(3 if t == 2 else 5):
            n = 2 if t == 2 else 4
            m.lathe([(.055 * q, 0), (.018 * q, .09 * q)], ((i / n - .5) * bw * 1.8, .60 * q, zb), color=Wd, seg=12)
    if t == 3:   # solar petals
        for i in range(6):
            with m.push((0, 0, zb + .03), (0, 0, 30 + i * 60)):
                if i == 1:
                    continue
                with m.push((.36 * q, 0, .02), (0, -24, 0)):
                    m.prism([(0, -.10 * q), (.12 * q, -.16 * q), (.34 * q, -.12 * q), (.40 * q, 0), (.34 * q, .12 * q), (.12 * q, .16 * q), (0, .10 * q)], .022, color=W, bevel=.006)
                    m.prism([(.03 * q, -.08 * q), (.13 * q, -.13 * q), (.32 * q, -.095 * q), (.365 * q, 0), (.32 * q, .095 * q), (.13 * q, .13 * q), (.03 * q, .08 * q)], .010, (0, 0, .014), mat="plastic", color=(.10, .16, .30), gloss=.9)
                    for y in (-.05, .05):
                        m.box((.32 * q, .008, .006), (.19 * q, y * q, .021), mat="steel", color=(.8, .8, .8))
    nl = 4 if t == 1 else 6
    for i in range(nl):
        a = R((45 if nl == 4 else 0) + i * 360 / nl)
        d = Vector((math.cos(a), math.sin(a), 0))
        p = d * .21 * q + Vector((0, 0, zb - .05 * q))
        m.part(f"Leg{i}", p, "Body")
        k = d * (.50 + .03 * t) * q + Vector((0, 0, zb + (.12 if t < 3 else .02) * q))
        f = d * (.62 + .05 * t) * q
        m.ball(.055 * q, p, color=DARK, sub=2)
        m.beam(p, k, .06 * q, .07 * q, color=W, bevel=.012)
        m.ball(.055 * q, k, color=DARK, sub=2)
        m.beam(k, f + Vector((0, 0, .04)), .045 * q, mat="steel", color=GUN, bevel=.008)
        m.beam(k.lerp(f, .12) + d * .03 * q, k.lerp(f, .55) + d * .03 * q, .06 * q, .03 * q, color=Wd, bevel=.008)
        m.cyl(.08 * q, .045, f + Vector((0, 0, .022)), color=DARK, seg=12, bevel=.01)
    m.export_opts = dict(ao_floor=.36, ao_dist=.3)
    return m


def reclaimer():
    """Home base: an old recycling press. Hopper mouth at the front (+Y), Tesla coil, furnace at the side.

    Moving parts, driven by game/scripts/world/reclaimer.gd: DrumA and DrumB (crushing drums in the mouth), Ram (press on
    the roof, moves down .38), Wheel (flywheel). Bales leave the body at the right, slide down the chute and into the furnace.
    """
    m = Model("reclaimer")
    C, H = rgb("#6d6a5c"), rgb("#c9a227")
    m.box((5.4, 4.2, .25), (0, 0, .125), mat="concrete", bevel=.04)
    m.box((3.0, 2.6, 2.7), (-.6, -.5, 1.6), color=C, bevel=.08, seg=2)
    m.box((3.2, 2.8, .16), (-.6, -.5, 3.0), color=DARK, bevel=.03)
    for s in (-1, 1):
        for y in (-1.6, .6):
            m.box((.22, .22, 3.6), (-.6 + s * 1.45, y, 1.95), mat="rust", color=(.8, .7, .6), bevel=.02)
        m.box((.18, 2.6, .2), (-.6 + s * 1.45, -.5, 3.7), mat="rust", color=(.8, .7, .6))
    m.box((3.1, .2, .2), (-.6, -.5, 3.75), mat="steel", color=GUN)
    # bale door in the side wall, and the furnace the bales burn in
    m.box((.06, .95, .95), (.92, .9 - .28, 1.28), color=(.03, .03, .03))
    m.box((.10, 1.15, .12), (.93, .62, 1.80), color=H, bevel=.02)
    m.box((.62, 1.25, 1.75), (2.42, .9, 1.0), mat="rust", color=(.75, .66, .6), bevel=.05, seg=2)
    m.box((.70, 1.33, .14), (2.42, .9, 1.92), color=DARK, bevel=.03)
    m.box((.05, .86, .78), (2.10, .9, .86), color=(.03, .02, .02))
    m.box((.03, .74, .66), (2.085, .9, .84), mat="plastic", color=(1, .30, .06), emit=.32)
    for i in range(5):
        m.box((.05, .05, .74), (2.065, .9 - .32 + i * .16, .86), mat="steel", color=GUN)
    m.cyl(.15, 1.5, (2.5, .72, 2.7), mat="rust", color=(.8, .7, .6), seg=12)
    m.cyl(.20, .12, (2.5, .72, 3.45), mat="rust", color=(.5, .45, .4), seg=12)
    m.tube([(2.45, .4, 1.6), (2.45, -.2, 1.9), (1.7, -.6, 2.3), (.9, -.6, 2.3)], .08, "steel", (.8, .5, .3), 8)
    # intake hopper
    m.prism([(-1.0, 0), (1.0, 0), (1.35, 1.42), (-1.35, 1.42)], .08, (-.6, .8, .92), (18, 0, 0), mat="steel", color=GUN)
    for s in (-1, 1):
        m.poly([(-.6 + s * 1.0, .8, .9), (-.6 + s * 1.32, 2.15, 1.35), (-.6 + s * 1.32, 2.15, 1.75), (-.6 + s * 1.0, .8, 1.9)],
               [[0, 1, 2, 3]], "paint", H, two_sided=True)
        for i in range(4):
            m.box((.03, .12, .5), (-.6 + s * 1.33, 1.05 + i * .28, 1.45), (28, 0, 0), color=(.08, .08, .08))
    m.box((2.0, .10, .95), (-.6, .80, 1.5), color=(.03, .03, .03))
    m.box((2.2, .16, .14), (-.6, .86, 2.05), color=H, bevel=.02)
    # Steam vent and pipes
    m.tube([(.95, -.9, .6), (1.5, -.9, .6), (1.6, -.9, 1.4), (1.6, -.9, 2.6), (.9, -.9, 2.8)], .11, "steel", GUN, 10)
    m.tube([(.95, -.2, .5), (1.35, -.2, .5), (1.4, -.2, 1.8), (.95, -.2, 2.0)], .07, "rust", (.9, .8, .7), 8)
    # bale chute at the side
    m.box((1.15, 1.0, .08), (1.42, .9, .66), (0, 14, 0), mat="steel", color=GUN)
    for s in (-1, 1):
        m.box((1.15, .05, .16), (1.42, .9 + s * .50, .74), (0, 14, 0), color=H)
    for x, y, z in ((1.95, -.45, .55), (2.05, -1.15, .55), (2.0, -.75, 1.12)):
        for i in range(14):
            mt, c = m.rng.choice([("rust", (.9, .8, .7)), ("steel", (.7, .7, .7)), ("plastic", rgb("#5b7480")), ("cardboard", (.8, .75, .7)), ("paint", rgb("#6d3a30"))])
            m.box((m.rng.uniform(.25, .5), m.rng.uniform(.25, .5), m.rng.uniform(.12, .3)),
                  (x + m.rng.uniform(-.12, .12), y + m.rng.uniform(-.12, .12), z - .25 + i * .036), (m.rng.uniform(-9, 9), m.rng.uniform(-9, 9), m.rng.uniform(-9, 9)), mt, c, .02, dent=.03, dent_scale=5)
        for s in (-1, 1):
            m.box((.6, .03, .58), (x, y + s * .16, z), mat="rust", color=(.5, .4, .3))
    # console and sign
    m.box((.7, .4, 1.1), (-2.3, 1.7, .8), color=DARK, bevel=.04)
    m.box((.6, .05, .42), (-2.3, 1.84, 1.42), (-28, 0, 0), color=(.05, .05, .05), bevel=.02)
    m.box((.52, .02, .34), (-2.3, 1.875, 1.43), (-28, 0, 0), mat="plastic", color=(1, .6, .2), emit=.45)
    m.box((2.4, .1, .5), (-.6, .85, 2.55), color=(.09, .09, .09), bevel=.02)
    m.text("RECLAIMER", .34, .04, (-.6, .92, 2.55), mat="plastic", color=(1, .62, .22), emit=.5)
    for s in (-1, 1):
        m.cyl(.10, .16, (-.6 + s * 1.45, .75, 3.9), mat="plastic", color=(1, .5, .1), seg=12, emit=.7)
        m.box((.3, .3, .25), (-.6 + s * 1.6, 1.0, 2.9), (30, 0, 0), color=DARK, bevel=.02)
        m.box((.24, .02, .18), (-.6 + s * 1.6, 1.13, 2.82), (30, 0, 0), mat="plastic", color=(1, .85, .6), emit=.9)
    # crushing drums, turning towards each other
    for name, y, z, k in (("DrumA", 1.02, 1.20, 0), ("DrumB", 1.46, 1.34, 1)):
        m.part(name, (-.6, y, z))
        m.cyl(.17, 1.94, (-.6, y, z), axis="x", mat="steel", color=GUN, seg=14)
        for i in range(9):
            for q in range(5):
                a = math.radians(q * 72 + i * 31 + k * 36)
                m.box((.13, .10, .16), (-.6 - .86 + i * .215, y + math.sin(a) * .20, z + math.cos(a) * .20), (-math.degrees(a), 0, 0),
                      mat="steel", color=(.62, .60, .58), bevel=.02)
    m.part("Wheel", (-2.25, -.5, 1.7))
    m.cyl(.75, .16, (-2.25, -.5, 1.7), axis="x", mat="rust", color=(.9, .8, .7), bevel=.03, seg=28)
    m.torus(.78, .07, (-2.25, -.5, 1.7), (0, 90, 0), mat="steel", color=GUN, seg=28)
    for a in range(5):
        m.box((.1, .12, 1.4), (-2.3, -.5, 1.7), (a * 36, 0, 0), mat="steel", color=GUN)
    m.part("Ram", (-.6, -.5, 3.45))
    m.box((2.1, 1.7, .22), (-.6, -.5, 3.45), mat="steel", color=GUN, bevel=.03)
    m.box((2.2, .06, .10), (-.6, .36, 3.45), color=H, bevel=.01)
    for s in (-1, 1):
        m.cyl(.13, 1.5, (-.6 + s * .62, -.5, 4.25), mat="steel", color=(.75, .75, .75), seg=14, gloss=.3)
        m.cyl(.19, .14, (-.6 + s * .62, -.5, 3.62), color=DARK, seg=14, bevel=.02)
    # The fixed crosshead rests on two insulators, clear of the moving ram.
    m.part("Coil", (0, 0, 0))
    x, y = -.6, -.55
    for s in (-1, 1):
        post = x + s * 1.36
        m.cyl(.12, 1.32, (post, y, 4.38), color=GUN)
        for i in range(5):
            m.cyl(.20, .105, (post, y, 3.94 + i * .195), mat="paint", color=DARK, bevel=.02)
        tip = x + s * 1.98
        m.tube([(x + s * 1.43, y, 5.15), (tip, y, 5.44), (tip, y, 5.89)], .085, "steel", COPPER, 10, False)
        m.ball(.16, (tip, y, 5.91), mat="steel", color=TUNGSTEN, sub=2)
    m.box((3.36, 1.62, .24), (x, y, 5.04), color=DARK, bevel=.07)
    m.box((3.24, 1.53, .07), (x, y, 5.16), color=H, bevel=.02)
    for r, h, z in ((.88, .27, 5.33), (.62, .15, 5.53), (.62, .15, 6.94), (.90, .18, 7.2), (.13, .36, 7.42)):
        m.cyl(r, h, (x, y, z), color=GUN, seg=24, bevel=.02)
    for z, r, t in ((5.49, .77, .085), (6.98, .73, .085), (7.23, 1.0, .19)):
        m.torus(r, t, (x, y, z), mat="steel", color=TUNGSTEN, seg=36, tseg=12)
    for i in range(12):
        m.torus(.508, .044, (x, y, 5.62 + i * .11), mat="steel", color=COPPER, seg=28)
    # One luminous insert behind the winding and the nine lamps on the crosshead.
    m.part("Charge", (0, 0, 0))
    m.cyl(.49, 1.32, (x, y, 6.24), seg=28)
    for i in range(9):
        m.box((.22, .04, .07), (x + (i - 4) * .32, .275, 5.03))
    # Both arcs share a mesh. The shader moves the bends and leaves the contacts fixed.
    m.part("Arcs", (0, 0, 0))
    for s in (-1, 1):
        pts = []
        for i in range(17):
            u = i / 16
            reach = 1.06 + .92 * u + .82 * math.sin(math.pi * u)
            pts.append((x + s * reach, y, 7.23 - 1.32 * u))
        m.tube(pts, .031, smooth_path=False)
    m.export_opts = dict(ao_dist=1.0)
    return m


def charge_post():
    """Marks the edge of the charging ring: an insulator on a stake. Its lamp faces +Y."""
    m = Model("charge_post")
    m.cyl(.16, .10, (0, 0, .05), mat="concrete", color=(.8, .8, .78), seg=10, bevel=.015)
    m.cyl(.045, .95, (0, 0, .52), mat="rust", color=(.9, .8, .7), seg=8)
    for i in range(3):
        m.cyl(.085, .045, (0, 0, .62 + i * .085), color=DARK, seg=14, bevel=.012)
    m.cyl(.06, .14, (0, 0, .97), mat="plastic", color=(.30, .90, 1.0), seg=12, emit=.7)
    m.cyl(.075, .04, (0, 0, 1.06), color=GUN, mat="steel", seg=12, bevel=.01)
    m.box((.15, .03, .12), (0, .055, .36), color=OCHRE, bevel=.01)
    m.tube([(.04, 0, .5), (.12, 0, .3), (.16, .02, .02)], .014, "rubber", (.7, .7, .7), 6)
    m.export_opts = dict(ao_dist=.2, ao_floor=.3)
    return m


def dropoff():
    """Drop-off machine at the head of the conveyor: HOD-7 stands at the front (+Y) and heaves scrap over the low lip, and it
    falls through the throat onto the belt, which leaves at the back through a curtain. Origin below the middle of the throat.

    Moving parts, driven by game/scripts/world/dropoff.gd: RollerA and RollerB (in the throat), Pusher (shoves forward .32).
    """
    m = Model("dropoff")
    P, H = rgb("#2f6d72"), rgb("#c9a227")
    m.box((3.3, 2.2, .2), (0, -.15, .1), mat="concrete", bevel=.04)
    # body: two cabinets with the belt between them, closed at the front
    for s in (-1, 1):
        m.box((.62, 1.45, 1.05), (s * .92, -.05, .72), color=P, bevel=.05, seg=2)
        m.box((.05, 1.0, .10), (s * 1.24, -.05, .95), color=H, bevel=.01)
        for i in range(4):
            m.box((.03, .60, .03), (s * 1.24, -.05, .45 + i * .09), color=DARK)
    m.box((1.4, .12, 1.0), (0, .62, .70), color=P, bevel=.03)
    m.box((1.0, .04, .30), (0, .69, .62), color=(.05, .05, .05))
    for i in range(6):      # warning stripes under the lip
        m.box((.20, .03, .16), (-1.0 + i * .40, .70, 1.10), (0, 28, 0), color=H if i % 2 else (.05, .05, .05))
    # hopper: four walls from the rim down to the throat
    RF, RB, T = (1.24, .82, 1.32), (1.24, -.62, 2.15), (.46, .32, 1.16)
    f = [(-RF[0], RF[1], RF[2]), (RF[0], RF[1], RF[2])]
    b = [(-RB[0], RB[1], RB[2]), (RB[0], RB[1], RB[2])]
    t = [(-T[0], T[1], T[2]), (T[0], T[1], T[2]), (T[0], -.36, T[2]), (-T[0], -.36, T[2])]
    m.poly([f[0], f[1], t[1], t[0]], [[0, 1, 2, 3]], "steel", (.62, .62, .62), two_sided=True)
    m.poly([b[1], b[0], t[3], t[2]], [[0, 1, 2, 3]], "steel", GUN, two_sided=True)
    m.poly([f[1], b[1], t[2], t[1]], [[0, 1, 2, 3]], "steel", GUN, two_sided=True)
    m.poly([b[0], f[0], t[0], t[3]], [[0, 1, 2, 3]], "steel", GUN, two_sided=True)
    m.beam(f[0], f[1], .12, .12, color=H, bevel=.02)
    for s in (0, 1):
        m.beam(f[s], b[s], .10, .10, color=H, bevel=.02)
        m.beam(f[s], (f[s][0] * .95, .60, 1.2), .08, color=P)
    for s in (-1, 1):      # ribs outside
        for y in (-.35, .10, .50):
            z = 1.32 + (.82 - y) / 1.44 * .83
            m.beam((s * 1.22, y, z - .04), (s * 1.02, y, 1.22), .05, mat="rust", color=(.8, .7, .6))
    # back wall, sign and lamps
    for s in (-1, 1):
        m.box((.17, .17, 3.35), (s * 1.30, -.72, 1.75), mat="rust", color=(.8, .7, .6), bevel=.02)
        m.cyl(.10, .16, (s * 1.30, -.72, 3.52), mat="plastic", color=(1, .5, .1), seg=12, emit=.7)
        m.box((.30, .26, .24), (s * 1.02, -.55, 3.46), (30, 0, 0), color=DARK, bevel=.02)
        m.box((.24, .02, .18), (s * 1.02, -.42, 3.40), (30, 0, 0), mat="plastic", color=(1, .85, .6), emit=.6)
    m.box((2.5, .08, .62), (0, -.70, 2.42), color=P, bevel=.02)
    for i in (-1, 0, 1):      # chevrons that point down into the hopper
        for s in (-1, 1):
            m.beam((i * .72 + s * .24, -.645, 2.58), (i * .72, -.645, 2.30), .05, .05, mat="plastic", color=(.35, .9, 1), emit=.5)
    m.box((2.66, .12, .50), (0, -.70, 3.0), color=(.09, .09, .09), bevel=.02)
    m.text("DROP-OFF", .36, .04, (0, -.62, 3.0), mat="plastic", color=(.45, .92, 1), emit=.5)
    m.box((2.76, .16, .08), (0, -.70, 3.29), mat="rust", color=(.8, .7, .6))
    # the way out: a hood over the belt with a rubber curtain
    m.box((1.44, .80, .08), (0, -1.10, 2.0), color=P, bevel=.02)
    for s in (-1, 1):
        m.box((.08, .80, .86), (s * .70, -1.10, 1.60), color=P, bevel=.02)
    m.box((1.46, .08, .14), (0, -1.48, 1.98), color=H, bevel=.02)
    for i in range(7):
        m.box((.16, .015, .36), (-.54 + i * .18, -1.47 + (i % 2) * .02, 1.75), (4 * (-1) ** i, 0, 0), mat="rubber", color=(.10, .10, .10))
    # the helpers' tray, on the left as seen from the back of the plate
    m.box((.70, .80, .06), (-1.55, -.05, 1.52), (0, 32, 0), mat="steel", color=(.62, .62, .62))
    for s in (-1, 1):
        m.box((.70, .05, .16), (-1.55, -.05 + s * .40, 1.58), (0, 32, 0), color=H)
    m.beam((-1.78, -.05, .2), (-1.78, -.05, 1.62), .08, mat="rust", color=(.8, .7, .6))
    # motor and pipes on the other side
    m.cyl(.20, .50, (1.45, -.45, .52), (90, 0, 0), color=H, seg=14, bevel=.02)
    m.tube([(1.45, -.2, .52), (1.5, .15, .52), (1.45, .35, .8), (1.25, .35, 1.0)], .05, "steel", GUN, 8)
    for n, y, a in (("RollerA", .24, 0), ("RollerB", -.26, 30)):
        m.part(n, (0, y, 1.20))
        m.cyl(.11, .92, (0, y, 1.20), (0, 90, 0), mat="steel", color=(.55, .55, .55), seg=12)
        for i in range(5):
            for k in range(4):
                q = math.radians(a + k * 90 + i * 25)
                m.box((.07, .07, .07), (-.36 + i * .18, y + math.cos(q) * .12, 1.20 + math.sin(q) * .12), (math.degrees(q), 0, 0), mat="steel", color=(.7, .7, .7))
    m.part("Pusher", (0, -.50, 1.86))
    m.box((1.9, .08, .46), (0, -.48, 1.92), mat="steel", color=(.66, .66, .66), bevel=.02)
    for i in range(6):
        m.box((.18, .02, .14), (-.80 + i * .32, -.435, 1.92), (0, 28, 0), color=H if i % 2 else (.05, .05, .05))
    for s in (-1, 1):
        m.cyl(.05, .5, (s * .6, -.74, 1.92), (90, 0, 0), mat="steel", color=(.8, .8, .8), seg=10)
    m.export_opts = dict(ao_dist=.7, ao_floor=.35)
    return m


def tread_plate(name, W, D):
    """Tread plate with hazard edges. 2 W wide, 2 D deep."""
    m = Model(name)
    m.box((W * 2, D * 2, .07), (0, 0, .035), mat="steel", color=(.40, .40, .41), bevel=.015, cuts=5, dent=.012, dent_scale=1.2)
    for i in range(int((W * 2 - .7) / .27) + 1):
        for j in range(int((D * 2 - .7) / .27) + 1):
            m.box((.15, .028, .012), (.35 - W + i * .27, .35 - D + j * .27, .074), (0, 0, 45 if (i + j) % 2 else -45), mat="steel", color=(.55, .55, .55))
    for s in (-1, 1):
        for i in range(12):
            m.box((W * 2 / 12, .15, .014), (-W + (i + .5) * W * 2 / 12, s * (D - .09), .074), color=(.86, .60, .10) if i % 2 else (.05, .05, .05))
        for i in range(8):
            m.box((.15, (D * 2 - .34) / 8, .014), (s * (W - .09), -D + .17 + (i + .5) * (D * 2 - .34) / 8, .074), color=(.86, .60, .10) if i % 2 else (.05, .05, .05))
        for t in (-1, 1):
            m.cyl(.035, .03, (s * (W - .30), t * (D - .30), .08), mat="steel", color=(.7, .7, .7), seg=8)
    m.export_opts = dict(ao_dist=.1, ao_floor=.45)
    return m


def unload_plate():
    """In front of the Drop-off machine: stand here to unload."""
    return tread_plate("unload_plate", 1.7, 1.3)


def hearth_plate():
    """Beside the mouth of the Reclaimer: stand here to burn a block."""
    return tread_plate("hearth_plate", .85, .75)


def bale(kind):
    """A pressed block of one material with two steel straps. .62 wide (x), .55 deep, .5 high."""
    PAL = dict(metals=[("rust", (.9, .8, .7)), ("steel", (.75, .75, .75)), ("paint", rgb("#6d3a30")), ("steel", (.5, .5, .52))],
               polymers=[("plastic", rgb("#4f88a5")), ("plastic", rgb("#b9b4a6")), ("plastic", rgb("#9a4b3c")), ("plastic", rgb("#4d6b58"))],
               glass=[("plastic", (.45, .68, .58)), ("plastic", (.62, .74, .72)), ("plastic", (.32, .48, .36))],
               circuits=[("plastic", rgb("#2f6b46")), ("plastic", (.10, .10, .10)), ("steel", (1, .82, .35))],
               organics=[("cardboard", (.8, .7, .55)), ("wood", (.7, .55, .4)), ("organic", (.55, .5, .3))])

    def make():
        m = Model("bale_" + kind)
        g = m.rng
        m.box((.50, .44, .40), (0, 0, .25), mat=PAL[kind][0][0], color=PAL[kind][0][1], cuts=2, dent=.03, dent_scale=5)
        for i in range(34):
            mt, c = g.choice(PAL[kind])
            f = i % 6
            u, v = g.uniform(-.2, .2), g.uniform(-.16, .16)
            at = [(u, .23, .25 + v), (u, -.23, .25 + v), (.27, u, .25 + v), (-.27, u, .25 + v), (u, v, .46), (u, v, .06)][f]
            rot = [(90, 0, 0), (90, 0, 0), (0, 90, 0), (0, 90, 0), (0, 0, 0), (0, 0, 0)][f]
            m.box((g.uniform(.14, .28), g.uniform(.12, .24), .07), at, [r + g.uniform(-9, 9) for r in rot], mt, c, .01, cuts=1, dent=.03, dent_scale=7,
                  gloss=.8 if kind == "glass" else 0)
        for s in (-1, 1):
            m.box((.035, .58, .55), (s * .15, 0, .255), mat="rust", color=(.45, .38, .32))
        m.export_opts = dict(ao_dist=.25)
        return m
    return make


def bundle(n):
    """Scrap left on the ground, tied up with wire: bent sheet, pipe and boards around a core that still glows. About .75 across."""
    def make():
        m = Model("bundle_%d" % n)
        g = m.rng
        m.ball(.21, (0, 0, .25), mat="plastic", color=(1, .42, .08), emit=.9)
        PAL = [("rust", (.9, .8, .7)), ("steel", (.75, .75, .75)), ("steel", (.5, .5, .52)), ("paint", rgb("#6d3a30")), ("paint", rgb("#48606a")), ("plastic", rgb("#b9b4a6")), ("wood", (.7, .55, .4))]
        for i in range(30):
            a, e = i * 2.399 + g.uniform(-.2, .2), math.asin(1 - 2 * (i + .5) / 30)
            if e < -.75:
                continue
            r = g.uniform(.24, .31)
            at = (math.cos(a) * math.cos(e) * r * 1.12, math.sin(a) * math.cos(e) * r * 1.12, .27 + math.sin(e) * r * .86)
            mt, c = g.choice(PAL)
            rot = (g.uniform(-25, 25), 90 - math.degrees(e) + g.uniform(-22, 22), math.degrees(a))
            m.box((g.uniform(.11, .25), g.uniform(.10, .22), g.uniform(.015, .04)), at, rot, mt, c, .006, cuts=1, dent=.03, dent_scale=7)
        for i in range(7):
            a = g.uniform(0, 6.28)
            mt, c = g.choice(PAL[:3])
            m.cyl(g.uniform(.014, .03), g.uniform(.45, .8), (math.cos(a) * .12, math.sin(a) * .12, .30 + g.uniform(-.08, .12)), (g.uniform(35, 100), 0, math.degrees(a)), mat=mt, color=c, seg=7)
        for i, tilt in enumerate((8, 97)):
            m.torus(.335, .012, (0, 0, .28), (90 + g.uniform(-9, 9), g.uniform(-8, 8), tilt), mat="steel", color=(.62, .60, .56), seg=22)
        m.export_opts = dict(ao_dist=.2, ao_floor=.35)
        return m
    return make


def time_capsule():
    """What people buried for whoever comes next: an enamel canister with brass bands, .8 high. The lid turns on a hinge at the back."""
    m = Model("time_capsule")
    ENAMEL, BRASS, DARK = rgb("#7f9a92"), (.95, .72, .34), (.30, .29, .27)
    m.lathe([(.0, .0), (.17, .0), (.205, .03), (.205, .56), (.19, .56), (.19, .50), (.0, .50)], mat="paint", color=ENAMEL, seg=28, gloss=.5)
    m.cyl(.186, .02, (0, 0, .50), mat="plastic", color=(.62, .92, 1), seg=24, emit=.7)
    for z in (.07, .52):
        m.torus(.207, .016, (0, 0, z), mat="steel", color=BRASS, seg=28, tseg=8, gloss=.6)
    for i in range(3):      # feet, so that it stands on rubble
        a = math.radians(90 + i * 120)
        m.box((.05, .05, .10), (math.cos(a) * .19, math.sin(a) * .19, .02), (0, 0, 90 + i * 120), "steel", DARK, .01)
    m.box((.17, .012, .11), (0, .207, .31), mat="steel", color=BRASS, bevel=.004, gloss=.6)      # the name plate
    for z in (.335, .31, .285):
        m.box((.11, .006, .008), (0, .2145, z), mat="steel", color=DARK)
    m.box((.10, .05, .06), (0, -.215, .56), mat="steel", color=DARK, bevel=.01)
    m.part("Lid", (0, -.215, .575))
    m.lathe([(.0, .575), (.205, .575), (.205, .63), (.17, .70), (.09, .74), (.0, .75)], mat="paint", color=ENAMEL, seg=28, gloss=.5)
    m.torus(.207, .016, (0, 0, .60), mat="steel", color=BRASS, seg=28, tseg=8, gloss=.6)
    m.torus(.055, .013, (0, 0, .77), (90, 0, 0), mat="steel", color=BRASS, seg=16, tseg=6, gloss=.6)
    m.box((.05, .03, .11), (0, .22, .575), mat="steel", color=BRASS, bevel=.008, gloss=.6)
    m.export_opts = dict(ao_dist=.15, ao_floor=.4)
    return m


def scrap(kind):
    """Hand-sized loose scrap, one per material."""
    def make():
        m = Model("scrap_" + kind)
        g = m.rng
        if kind == "metals":
            m.box((.17, .12, .02), (0, 0, 0), (12, 20, 0), "steel", (.85, .8, .75), cuts=2, dent=.02, dent_scale=9)
            m.box((.03, .16, .03), (.03, .01, .03), (30, 0, 50), "rust", (1, .9, .8))
            m.cyl(.022, .05, (-.05, .03, .02), (40, 0, 0), "steel", (.9, .9, .9), 6)
        elif kind == "polymers":
            m.box((.13, .10, .03), (0, 0, 0), (0, 15, 10), "plastic", rgb("#4f88a5"), cuts=2, dent=.025, dent_scale=8)
            m.box((.07, .09, .02), (.05, .03, .03), (40, 0, 60), "plastic", rgb("#b9b4a6"), cuts=1, dent=.02, dent_scale=8)
        elif kind == "glass":
            for i in range(3):
                a = g.uniform(0, 6)
                m.prism([(0, 0), (.10, .02), (.05, .11)], .012, (g.uniform(-.04, .04), g.uniform(-.04, .04), i * .02), (g.uniform(-40, 40), g.uniform(-40, 40), a * 57),
                        "plastic", (.45, .68, .58), gloss=.9)
        elif kind == "circuits":
            m.box((.15, .11, .012), (0, 0, 0), (8, 0, 0), "plastic", rgb("#2f6b46"))
            for i in range(5):
                m.box((.03, .03, .02), (-.05 + i * .025, -.03 + (i * 37 % 60) / 1000, .014), (8, 0, 0), "plastic", (.07, .07, .07))
            m.box((.12, .012, .014), (0, .05, .008), (8, 0, 0), "steel", (1, .82, .35), gloss=.5)
        else:
            m.ball((.09, .07, .05), sub=2, mat="organic", color=(.75, .65, .4), dent=.03, dent_scale=9)
            m.box((.12, .02, .03), (.02, .03, .03), (0, 20, 40), "wood", (.8, .7, .6))
        m.export_opts = dict(ground=False, ao_dist=.08)
        return m
    return make


REG = dict({f"bale_{k}": bale(k) for k in ("organics", "polymers", "metals", "glass", "circuits")}, **{f"bundle_{n}": bundle(n) for n in range(3)}, **{f"scrap_{k}": scrap(k) for k in ("organics", "polymers", "metals", "glass", "circuits")}, **{f"hod_{k}_{t}": module(k, t) for k in ("body", "arms", "hopper") for t in range(5)},
           **{f"x_antenna_{t}": x_antenna(t) for t in (1, 2)}, **{f"x_garden_{t}": x_garden(t) for t in (1, 2, 3)},
           x_sledge=x_sledge, x_flurry=x_flurry, x_jug=x_jug, x_cour=x_cour, x_smelt=x_smelt, x_over=x_over,
           picker_0=bot_picker, breaker_0=bot_breaker, hauler_0=bot_hauler, sower_0=bot_sower,
           **{f"{k}_{t}": (lambda f=f, t=t: f(t)) for k, f in (("picker", picker_n), ("breaker", breaker_n), ("hauler", hauler_n), ("sower", sower_n)) for t in (1, 2, 3)}, reclaimer=reclaimer, charge_post=charge_post, unload_plate=unload_plate, hearth_plate=hearth_plate, dropoff=dropoff, time_capsule=time_capsule)
if __name__ == "__main__":
    main(REG, "game/assets/models/robots")

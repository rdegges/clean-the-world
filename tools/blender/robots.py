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


def hod():
    m = Model("hod")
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
    # --- hopper -----------------------------------------------------------
    m.part("Hopper", (0, -.58, 1.14), "Torso")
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
    # --- arms -------------------------------------------------------------
    for s, S in ((-1, "L"), (1, "R")):
        x = s * .70
        m.part("UpperArm" + S, (s * .66, 0, 1.50), "Torso")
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
    m.export_opts = dict(ground=False, ao_dist=.35, rays=28)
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


def reclaimer():
    """Home base: an old recycling press. Hopper mouth at the front (+Y), chimney, charging cradle."""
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
    # intake hopper
    m.prism([(-1.0, 0), (1.0, 0), (1.35, 1.42), (-1.35, 1.42)], .08, (-.6, .8, .92), (18, 0, 0), mat="steel", color=GUN)
    for s in (-1, 1):
        m.poly([(-.6 + s * 1.0, .8, .9), (-.6 + s * 1.32, 2.15, 1.35), (-.6 + s * 1.32, 2.15, 1.75), (-.6 + s * 1.0, .8, 1.9)],
               [[0, 1, 2, 3]], "paint", H, two_sided=True)
        for i in range(4):
            m.box((.03, .12, .5), (-.6 + s * 1.33, 1.05 + i * .28, 1.45), (28, 0, 0), color=(.08, .08, .08))
    m.box((2.0, .12, .75), (-.6, .82, 1.6), color=(.03, .03, .03))
    m.box((2.2, .16, .14), (-.6, .86, 2.05), color=H, bevel=.02)
    # flywheel, pipes, stack
    m.cyl(.75, .16, (-2.25, -.5, 1.7), axis="x", mat="rust", color=(.9, .8, .7), bevel=.03, seg=28)
    m.torus(.78, .07, (-2.25, -.5, 1.7), (0, 90, 0), mat="steel", color=GUN, seg=28)
    for a in range(5):
        m.box((.1, .12, 1.4), (-2.3, -.5, 1.7), (a * 36, 0, 0), mat="steel", color=GUN)
    m.cyl(.28, 3.4, (.3, -1.3, 4.5), mat="rust", color=(.9, .8, .7), seg=16, rings=3, dent=.02)
    m.cyl(.36, .2, (.3, -1.3, 6.2), mat="rust", color=(.5, .45, .4), seg=16)
    m.tube([(.95, -.9, .6), (1.5, -.9, .6), (1.6, -.9, 1.4), (1.6, -.9, 2.6), (.9, -.9, 2.8)], .11, "steel", GUN, 10)
    m.tube([(.95, -.2, .5), (1.35, -.2, .5), (1.4, -.2, 1.8), (.95, -.2, 2.0)], .07, "rust", (.9, .8, .7), 8)
    # bale chute at the side
    m.box((1.3, 1.1, .1), (1.7, .9, .65), (0, 14, 0), mat="steel", color=GUN)
    for s in (-1, 1):
        m.box((1.3, .06, .35), (1.7, .9 + s * .55, .8), (0, 14, 0), color=H)
    for x, y, z in ((2.35, .9, .55), (2.0, -.1, .55), (2.1, -.05, 1.12)):
        for i in range(14):
            mt, c = m.rng.choice([("rust", (.9, .8, .7)), ("steel", (.7, .7, .7)), ("plastic", rgb("#5b7480")), ("cardboard", (.8, .75, .7)), ("paint", rgb("#6d3a30"))])
            m.box((m.rng.uniform(.25, .5), m.rng.uniform(.25, .5), m.rng.uniform(.12, .3)),
                  (x + m.rng.uniform(-.12, .12), y + m.rng.uniform(-.12, .12), z - .25 + i * .036), (m.rng.uniform(-9, 9), m.rng.uniform(-9, 9), m.rng.uniform(-9, 9)), mt, c, .02, dent=.03, dent_scale=5)
        for s in (-1, 1):
            m.box((.6, .03, .58), (x, y + s * .16, z), mat="rust", color=(.5, .4, .3))
    # console and sign
    m.box((.7, .4, 1.1), (1.35, 1.7, .8), color=DARK, bevel=.04)
    m.box((.6, .05, .42), (1.35, 1.84, 1.42), (-28, 0, 0), color=(.05, .05, .05), bevel=.02)
    m.box((.52, .02, .34), (1.35, 1.875, 1.43), (-28, 0, 0), mat="plastic", color=(1, .6, .2), emit=.45)
    m.box((2.4, .1, .5), (-.6, .85, 2.55), color=(.09, .09, .09), bevel=.02)
    m.text("RECLAIMER", .34, .04, (-.6, .92, 2.55), mat="plastic", color=(1, .62, .22), emit=.5)
    for s in (-1, 1):
        m.cyl(.10, .16, (-.6 + s * 1.45, .75, 3.9), mat="plastic", color=(1, .5, .1), seg=12, emit=.7)
        m.box((.3, .3, .25), (-.6 + s * 1.6, 1.0, 2.9), (30, 0, 0), color=DARK, bevel=.02)
        m.box((.24, .02, .18), (-.6 + s * 1.6, 1.13, 2.82), (30, 0, 0), mat="plastic", color=(1, .85, .6), emit=.9)
    m.export_opts = dict(ao_dist=1.0)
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


REG = dict({f"scrap_{k}": scrap(k) for k in ("organics", "polymers", "metals", "glass", "circuits")}, hod=hod, picker=bot_picker, breaker=bot_breaker, hauler=bot_hauler, sower=bot_sower, reclaimer=reclaimer)
if __name__ == "__main__":
    main(REG, "game/assets/models/robots")

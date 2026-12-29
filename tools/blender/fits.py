"""Fittings: the parts that single upgrade ranks bolt onto HOD-7 and the bots.

One file per robot module and tier (fit_body_2.glb belongs on hod_body_2.glb), because every tier has other proportions.
A fitting is a part named <upgrade>__<rank>[L|R]; its parent has the name and the pivot of the robot part that carries it.
player/fittings.gd shows every fitting whose rank has been bought. So: one new part per rank, and never an empty rank.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from robots import *

CYAN, VIOLET, TEAL, BLUE = (.35, .85, 1), (.60, .50, 1), (.3, 1, .85), rgb("#5f93c4")
MOSS, IRON, CHROME, GOLD = (.30, .52, .27), (.30, .30, .33), (.93, .93, .95), (1.0, .76, .28)
MATERIAL = {"l_metal": rgb("#b57d52"), "l_poly": rgb("#5f8fa3"), "l_org": rgb("#8a7a4a"), "l_glass": rgb("#8fc0ac"), "l_circ": rgb("#e0b23c")}
BODY_0 = (.86, .48, .14, .27, 1.0, .96, 1.70, 1.78, 1.0, .66, .50, .28, .30)
ARMS_0 = (.04, .50, .44, .105, .085, .27, .25, .21)
SIDES = ((-1, "L"), (1, "R"))


def anchor(m, name, at):
    m.part(name, at)


def fit(m, up, n, on, side=""):
    """The next shapes belong to rank n (1 = first) of an upgrade and hang on part `on`."""
    m.part(f"{up}__{n}{side}", m.parts[on].pivot, on)


def glow(m, r, h, loc, col, axis="y", emit=.7, seg=8):
    m.cyl(r, h, loc, axis=axis, mat="plastic", color=col, seg=seg, emit=emit)


def ring(m, r, t, loc, col, rot=(0, 0, 0), mat="steel", seg=14, **k):
    m.torus(r, t, loc, rot, mat=mat, color=col, seg=seg, tseg=5, **k)


def cone(m, r, h, loc, rot, col=TUNGSTEN, **k):
    m.lathe([(r, 0), (r * .8, h * .3), (0, h)], loc, rot, color=col, seg=6, gloss=.3, **k)


def jet(m, r, h, loc, rot, col=CYAN):
    """Small thruster that opens towards local -Z."""
    with m.push(loc, rot):
        m.cyl(r * .72, h * .6, (0, 0, h * .3), color=DARK, seg=10)
        m.cyl(r, h * .5, (0, 0, -h * .2), color=GUN, r2=r * .7, seg=10)
        m.cyl(r * .8, h * .04, (0, 0, -h * .46), mat="plastic", color=col, seg=10, emit=.8)


def tuft(m, at, r, n, col=MOSS, mat="grass", flat=.5):
    g = m.rng
    for i in range(n):
        a, f = i * 2.4, g.uniform(.8, 1.25)
        d = r * .55 * (i > 0)
        m.ball((r * .62, r * .55, r * .62 * flat), Vector(at) + Vector((math.cos(a) * d, math.sin(a) * d, g.uniform(-.1, .3) * r * flat)),
               (g.uniform(-25, 25), g.uniform(-25, 25), 0), mat=mat, color=tuple(c * f for c in col), sub=1)


def bird(m, at, s, col, yaw=0):
    with m.push(at, (0, 0, yaw), s):
        m.ball((.55, .85, .60), (0, 0, .55), (24, 0, 0), color=col, sub=2)
        m.ball(.42, (0, .62, 1.12), color=col, sub=2)
        m.ball((.40, .55, .40), (0, .22, .42), color=(.92, .88, .80), sub=1)
        m.lathe([(.14, 0), (0, .42)], (0, .98, 1.10), (-90, 0, 0), color=YELLOW, seg=5)
        m.prism([(-.22, 0), (.22, 0), (.30, 1.0), (-.30, 1.0)], .10, (0, -.70, .55), (-22, 0, 180), color=[c * .7 for c in col])
        for x in (-1, 1):
            m.ball(.08, (x * .30, .86, 1.22), color=(.03, .03, .03), sub=1)
            m.ball((.12, .62, .34), (x * .54, -.05, .62), (16, 0, 0), color=[c * .75 for c in col], sub=1)
            m.cyl(.05, .35, (x * .2, .1, .0), color=YELLOW, seg=4)


# ---- HOD-7: hips, torso, head and legs ----------------------------------------------------------------------------
def body(t):
    m = Model(f"fit_body_{t}")
    hip, knee, ankle, lx, g, waist, top, neck, hs, sx, hw, d, cw = BODY[t] or BODY_0
    sh, k = SHOULDER[t], SHOULDER[t] / 1.5
    q = [1, 1.05, 1.15, 1.3, 1.42][t]                                  # roll bar
    bar = Vector((0, -.09 - (q - 1) * .45, top - .02 + .30 * q))
    ny = .10 + .02 * t
    Z = lambda u: waist + (top - waist) * u

    def deck(x):
        """Height of the shoulders at x."""
        a = abs(x)
        if t < 2:
            return top if a < hw * .74 else top - (a - hw * .74) / (hw * .26) * (top - Z(.76))
        x0, z0, x1, z1 = .23 * k, top + .07 * k, hw * .84, sh + .25 * k
        return z0 + (z1 - z0) * max(0, min(1.15, (a - x0) / (x1 - x0)))
    anchor(m, "Hips", (0, 0, hip))
    anchor(m, "Torso", (0, 0, waist))
    anchor(m, "Head", (0, ny, neck))
    for s, S in SIDES:
        anchor(m, "Thigh" + S, (s * lx, 0, hip - .04))
        anchor(m, "Shin" + S, (s * lx, 0, knee))

    # --- power: cells round the waist, fusion canisters on the flanks ---
    for i, a in enumerate((65, 115, 30, 150, 0, 180, -35, 215, -70, 250)):
        fit(m, "c_batt", i + 1, "Torso")
        p = Vector((math.cos(R(a)) * .40 * k, math.sin(R(a)) * .325 * k, waist - .02 * k))
        m.cyl(.050 * k, .15 * k, p, color=DARK, seg=10, bevel=.01)
        m.cyl(.053 * k, .035 * k, p + Vector((0, 0, .035 * k)), color=RED, seg=10)
        glow(m, .036 * k, .012, p - Vector((0, 0, .078 * k)), AMBER, "z", .8)
        glow(m, .052 * k, .016 * k, p - Vector((0, 0, .025 * k)), AMBER, "z", .6, 10)
    for i in range(6):
        s, j = (-1, 1)[i % 2], i // 2
        fit(m, "c_batt2", i + 1, "Torso")
        p = Vector((s * (hw * (.80 + .10 * j) + .05), d * .66, Z(.12 + .15 * j)))
        m.box((.13 * k, .17 * k, .085 * k), p, color=DARK, bevel=.014)
        m.cyl(.034 * k, .19 * k, p + Vector((s * .05 * k, 0, 0)), axis="y", mat="plastic", color=CYAN, seg=10, emit=.7)
        for y in (-1, 1):
            m.cyl(.042 * k, .02, p + Vector((s * .05 * k, y * .09 * k, 0)), axis="y", color=GUN, seg=10)
    # --- legs ---
    tl, sl = hip - .04 - knee, knee - ankle
    for s, S in SIDES:
        x = s * lx
        out = lambda a: x + s * a * g
        for i in range(6):
            fit(m, "c_legs", i + 1, ("ShinX", "ThighX", "ShinX", "ShinX", "ThighX", "ShinX")[i].replace("X", S), S)
            if i == 0:
                m.cyl(.072 * g, .05, (out(.125), 0, knee), axis="x", color=YELLOW, seg=14, bevel=.01)
                m.cyl(.036 * g, .07, (out(.13), 0, knee), axis="x", mat="steel", color=GUN, seg=8)
            elif i == 1:
                m.cyl(.060 * g, .05, (out(.125), 0, knee + tl * .42), axis="x", color=YELLOW, seg=14, bevel=.01)
                m.cyl(.030 * g, .07, (out(.13), 0, knee + tl * .42), axis="x", mat="steel", color=GUN, seg=8)
            elif i == 2:
                m.cyl(.060 * g, .05, (out(.135), 0, ankle + .02), axis="x", color=YELLOW, seg=14, bevel=.01)
                m.cyl(.030 * g, .07, (out(.14), 0, ankle + .02), axis="x", mat="steel", color=GUN, seg=8)
            elif i == 3:
                m.tube([(out(.155), 0, knee - .02), (out(.165), 0, ankle + .03)], .020 * g, "steel", CHROME, 7, False)
            elif i == 4:
                m.tube([(out(.150), .05 * g, knee + tl * .85), (out(.150), .02, knee + tl * .42)], .024 * g, "paint", BLUE, 7, False)
            else:
                m.prism([(0, 0), (.09 * g, -sl * .12), (.06 * g, -sl * .62), (0, -sl * .75)], .03, (x, .15 * g + .02, knee - .06), (90, 0, 90), color=BLUE, bevel=.006)
        for i in range(6):   # copper coils that catch the swing of each joint
            on_shin = i < 3
            fit(m, "c_eff", i + 1, ("Shin" if on_shin else "Thigh") + S, S)
            z = knee - sl * (.36 + .15 * i) if on_shin else knee + tl * (.74 - .16 * (i - 3))
            ring(m, .172 * g, .015 * g, (x, 0, z), COPPER)
            glow(m, .015 * g, .02, (x, .185 * g, z), (.45, 1, .45))
        for i in range(3):
            fit(m, "c_sprint", i + 1, "Shin" + S, S)
            bx = x + (i - 1) * .062 * g
            m.tube([(bx, -.12 * g, knee - .02), (bx, -.27 * g, knee - sl * .35), (bx, -.27 * g, knee - sl * .75), (bx, -.17 * g, .03)], .017 * g, "steel", CHROME, 5)
            m.box((.045 * g, .05 * g, .035), (bx, -.18 * g, .02), mat="rubber", color=(.7, .7, .7))
        for i in range(3):
            fit(m, "c_jump", i + 1, "Shin" + S, S)
            ring(m, (.175 - .008 * i) * g, .020 * g, (x, .0, ankle + .015 + i * .048 * g), YELLOW, (6, 0, 0), "paint")
    # --- hips ---
    fit(m, "c_dash", 1, "Hips")
    for s in (-1, 1):
        m.box((.11 * k, .16 * k, .10 * k), (s * .21 * k, -.24 * k, hip + .01), color=BLUE, bevel=.016)
        jet(m, .085 * k, .18 * k, (s * .21 * k, -.36 * k, hip - .02), (-66, 0, 0))
    fit(m, "c_black", 1, "Hips")
    m.box((.19 * k, .13 * k, .15 * k), (0, -.33 * k, hip + .01), color=(.92, .30, .06), bevel=.016)
    for z in (-1, 1):
        m.box((.195 * k, .135 * k, .014 * k), (0, -.33 * k, hip + .01 + z * .042 * k), color=(.92, .90, .84))
    glow(m, .014 * k, .02, (0, -.40 * k, hip + .01), (.2, 1, .4))
    # --- back and shoulders ---
    fit(m, "c_recall", 1, "Torso")
    m.cyl(.060 * k, .05 * k, bar + Vector((0, 0, .03)), color=DARK, seg=12, bevel=.008)
    m.lathe([(.046 * k, 0), (.046 * k, .06 * k), (.03 * k, .10 * k), (0, .115 * k)], bar + Vector((0, 0, .05)), mat="plastic", color=(1, .22, .10), seg=12, emit=.8)
    for a in (45, 135):
        m.tube([bar + Vector((math.cos(R(a + e)) * .058 * k, math.sin(R(a + e)) * .058 * k, .04)) for e in (0,)] +
               [bar + Vector((0, 0, .06 + .125 * k))] + [bar + Vector((math.cos(R(a + 180)) * .058 * k, math.sin(R(a + 180)) * .058 * k, .04))], .006 * k, "steel", GUN, 4)
    for i, a in enumerate((0, 1, -1, 2, -2)):     # a fan of panels behind the head
        fit(m, "c_solar", i + 1, "Torso")
        with m.push((0, bar.y - .06, top + .16 * q), (12, a * 33, 0)):
            m.beam((0, 0, 0), (0, 0, .24 * k), .022, color=GUN)
            m.box((.20 * k, .020, .27 * k), (0, 0, .37 * k), color=(.80, .80, .78), taper=(1.25, 1), bevel=.004)
            m.box((.175 * k, .012, .24 * k), (0, .008, .37 * k), mat="plastic", color=(.07, .14, .34), taper=(1.25, 1), gloss=.9)
            for z in (-.06, 0, .06):
                m.box((.195 * k, .004, .006), (0, .016, (.37 + z) * k), mat="steel", color=(.8, .8, .8))
            m.box((.006, .004, .24 * k), (0, .016, .37 * k), mat="steel", color=(.8, .8, .8))
    # magnet cannon on the right shoulder
    mx = hw * .60
    c = Vector((mx, d * .10, deck(mx) + .15 * k))
    fit(m, "l_pull", 1, "Torso")
    m.box((.08 * k, .13 * k, .16 * k), c - Vector((0, 0, .08 * k)), color=DARK, bevel=.012)
    m.cyl(.055 * k, .42 * k, c, axis="y", color=DARK, seg=14, bevel=.01)
    for s in (-1, 1):
        m.box((.040 * k, .17 * k, .058 * k), c + Vector((s * .070 * k, .27 * k, 0)), color=(.72, .10, .07), bevel=.008)
        m.box((.042 * k, .05 * k, .060 * k), c + Vector((s * .070 * k, .375 * k, 0)), mat="steel", color=(.92, .92, .92), bevel=.006)
    m.box((.18 * k, .05 * k, .058 * k), c + Vector((0, .175 * k, 0)), color=(.72, .10, .07), bevel=.012)
    for i in range(6):
        fit(m, "l_pullr", i + 1, "Torso")
        y = (.12 - .06 * i) * k
        ring(m, .072 * k, .020 * k, c + Vector((0, y, 0)), COPPER if i % 2 == 0 else CHROME, (90, 0, 0))
        glow(m, .012 * k, .014, c + Vector((0, y, .092 * k)), CYAN, "z")
    for i in range(5):     # lucky cells down the left edge of the chest
        fit(m, "l_lucky", i + 1, "Torso")
        p = Vector((-hw * (.80 if t < 2 else .97) , d + (.03 if t < 2 else .02), Z(.42 + .105 * i)))
        m.box((.075 * k, .05, .062 * k), p, color=DARK, bevel=.01)
        m.ball((.030 * k, .030 * k, .034 * k), p + Vector((0, .035, 0)), mat="plastic", color=rgb("#73d1e0"), sub=1, emit=.8, smooth=False)
    # --- living things ---
    for i, (u, v) in enumerate(((-.62, .25), (.48, -.35), (-.38, -.45), (.85, .20), (-.90, -.15))):
        fit(m, "b_soil", i + 1, "Torso")
        tuft(m, (u * hw, v * d, deck(u * hw) + .015), .115 * k, 5)
    for i, u in enumerate((-.80, .80, -.50, .50, -.98, .98, -.24, .24)):
        fit(m, "b_canopy", i + 1, "Torso")
        p = Vector((u * hw, -d * .72, deck(u * hw)))
        h = (.17 + .05 * (i % 3)) * k
        m.tube([p, p + Vector((.02, 0, h * .6)), p + Vector((0, .01, h))], [.014 * k, .011 * k, .007 * k], "wood", (.5, .36, .25), 5, False)
        tuft(m, p + Vector((0, 0, h)), .125 * k, 7, (.36, .60, .24), "grass", .85)
    birds = (rgb("#c8452f"), rgb("#3f7fc0"), rgb("#e0b23c"), rgb("#ece6da"), rgb("#4f9a56"))
    for i in range(5):
        fit(m, "b_species", i + 1, "Torso")
        at = bar + Vector(((-.11, .11, -.19, .19)[i] * q, (0, 0, .01, .01)[i], (.02, .02, -.0, -.0)[i])) if i < 4 else Vector((-hw * .74, d * .25, deck(-hw * .74) + .01))
        bird(m, at, .062 * k, birds[i], (12, -20, 35, -30, 25)[i])
    for i in range(5):     # keepsakes on a line under the chest
        fit(m, "b_mem", i + 1, "Torso")
        x = (i - 2) * cw * .42
        y = d * .98 + .05
        m.tube([(x, y, Z(.10)), (x, y, Z(.10) - .05 * k)], .004, "steel", CHROME, 4, False)
        with m.push((x, y, Z(.10) - .10 * k), (0, (i * 37) % 17 - 8, 0)):
            m.box((.078 * k, .010, .098 * k), mat="cardboard", color=(.96, .93, .85))
            m.box((.060 * k, .006, .058 * k), (0, .005, .012 * k), mat="plastic", color=(BLUE, (.85, .35, .45), (.45, .65, .30), (.95, .70, .30), (.55, .45, .75))[i], emit=.14)
    # --- head, drawn in the frame of the first head ---
    m.push((0, ny, neck), scale=hs)
    m.push((0, -.10, -1.78))
    for i in range(6):     # weak point sensors on the right of the visor
        fit(m, "d_crit", i + 1, "Head")
        if i == 0:
            m.box((.115, .13, .165), (.325, .20, 1.93), color=DARK, bevel=.014)
        p = (.325 + (-.026, .026)[i % 2], .27, 1.978 - .048 * (i // 2))
        m.cyl(.021, .03, p, axis="y", color=GUN, seg=8)
        glow(m, .015, .012, (p[0], .29, p[2]), (1, .16, .08), emit=.8)
    for i in range(4):     # survey masts on the left
        fit(m, "l_scan", i + 1, "Head")
        if i == 0:
            m.box((.06, .09, .09), (-.31, .08, 1.95), color=DARK, bevel=.012)
            m.lathe([(0, 0), (.055, .012), (.095, .05), (.088, .05), (.05, .02), (0, .01)], (-.35, .13, 1.98), (-70, 0, 30), color=(.86, .84, .78), seg=14, cap=False)
            glow(m, .012, .03, (-.365, .175, 1.995), CYAN)
        else:
            h = .16 + .09 * i
            p = Vector((-.31, .11 - i * .045, 1.98))
            m.cyl(.007, h, p + Vector((0, 0, h / 2)), color=GUN, seg=5)
            ring(m, .035, .007, p + Vector((0, 0, h * .8)), CYAN, mat="plastic", emit=.6, seg=10)
            m.ball(.013, p + Vector((0, 0, h)), mat="plastic", color=CYAN, sub=1, emit=.8)
    fit(m, "b_rewild", 1, "Head")
    for s in (-1, 1):      # antlers in leaf
        a = [(s * .13, .08, 2.03), (s * .22, .04, 2.16), (s * .34, .02, 2.24), (s * .38, .02, 2.40)]
        m.tube(a, [.022, .018, .014, .007], "wood", (.62, .48, .34), 6)
        m.tube([a[1], (s * .19, .08, 2.31)], [.013, .006], "wood", (.62, .48, .34), 5, False)
        m.tube([a[2], (s * .46, .06, 2.29)], [.012, .005], "wood", (.62, .48, .34), 5, False)
        for p in (a[3], (s * .19, .08, 2.31), (s * .46, .06, 2.29), a[1]):
            tuft(m, p, .045, 4, (.40, .66, .26), "grass", .8)
    fit(m, "b_storm", 1, "Head")
    for i in range(13):    # a crown of blossom
        a = i * TAU / 13
        tuft(m, (math.cos(a) * .22, .13 + math.sin(a) * .19, 2.055 + .02 * (i % 2)), .052, 3, (.96, .62, .74) if i % 3 else (.98, .90, .92), "plaster", .8)
    m.pop()
    m.pop()
    return m


# ---- HOD-7: arms --------------------------------------------------------------------------------------------------
def arms(t):
    m = Model(f"fit_arms_{t}")
    o, U, F, er, b, W, Dp, H = ARMS[t] or ARMS_0
    sh, k = SHOULDER[t], W / .33 if t else .85
    fr = [.155, .180, .215, .290, .335][t]                             # reach of the forearm armour
    ball = [.185, .19, .22, .26, .305][t]
    face = Dp * .5 + [.0, .045, .050, .070, .110][t]                  # striking face, front
    for s, S in SIDES:
        at = Vector((s * .66, 0, sh))
        elbow, wrist = at + Vector((s * o, 0, -U)), at + Vector((s * o, 0, -U - F))
        anchor(m, "UpperArm" + S, at)
        if t:
            anchor(m, "Pad" + S, at)
        anchor(m, "Forearm" + S, elbow)
        anchor(m, "Hand" + S, wrist)
        F_, H_ = "Forearm" + S, "Hand" + S
        # --- upper arm ---
        with m.push(at, scale=(s, 1, 1)):
            for i in range(10):    # dead weight for the slam
                fit(m, "d_slamp", i + 1, "UpperArm" + S, S)
                m.box((b * (1.75 - .03 * i), .055 * k, U * .046), (o, b * 1.05 + .055, -U * (.27 + .060 * i)), color=RED if i % 5 == 4 else IRON, bevel=.006)
            e = ball / .19
            edge = ((-.02, .235), (.13, .235), (.25, .14), (.30, -.02))
            for i in range(8):     # wrecking teeth along the shoulder
                fit(m, "d_big", i + 1, ("Pad" if t else "UpperArm") + S, S)
                x, z = edge[i % 4]
                y = (1 if i < 4 else -1) * .205 * e * (1 if t else .8)
                cone(m, .034 * e, .12 * e, (o + x * e * .96, y, z * e * .96), (0, math.degrees(math.atan2(x, z)), 0), CHROME)
        # --- forearm ---
        with m.push(elbow, scale=(s, 1, 1)):
            pol = lambda a, r: (math.sin(R(a)) * r, math.cos(R(a)) * r)      # 0 = front, 90 = outside
            for i, a in enumerate((38, -38, 142, -142, 64, -64, 116, -116)):
                fit(m, "d_rate", i + 1, F_, S)
                x, y = pol(a, fr + .022 * k)
                m.tube([(x, y, -F * .24), (x, y, -F * .42)], .021 * k, "paint", YELLOW if i % 2 else RED, 7, False)
                m.tube([(x, y, -F * .42), (x, y, -F * .60)], .011 * k, "steel", CHROME, 6, False)
                m.box((.045 * k, .045 * k, .025), (x, y, -F * .61), (0, 0, -a), color=DARK)
            for i, col in enumerate(((.45, .95, .35), (.75, .95, .30), (1, .80, .20), (1, .52, .12), (1, .22, .10))):
                fit(m, "d_combo", i + 1, F_, S)
                m.box((fr * .74, .03, F * .050), (0, fr + .012, -F * (.58 - .070 * i)), color=DARK, bevel=.005)
                m.box((fr * .62, .012, F * .030), (0, fr + .030, -F * (.58 - .070 * i)), mat="plastic", color=col, emit=.6)
            for i in range(4):
                fit(m, "d_quake", i + 1, F_, S)
                n = 14
                for j in range(n):
                    a = 360 / n * (j + .5 * (i % 2))
                    x, y = pol(a, fr * 1.05 + .012)
                    m.box((fr * .52, .014 * k, .034 * k) if j % 2 else (fr * .52, .034 * k, .014 * k), (x, y, -F * (.655 + .065 * i)), (0, 0, -a), mat="steel", color=(.62, .60, .58))
            fit(m, "d_wave", 1, F_, S)
            ring(m, fr * 1.04, .034 * k, (0, 0, -F * .13), DARK, seg=20)
            ring(m, fr * 1.04 + .024 * k, .020 * k, (0, 0, -F * .13), VIOLET, mat="plastic", seg=20, emit=.6)
            for i in range(10):
                fit(m, "d_wavep", i + 1, F_, S)
                a = 18 + 36 * (i * 3 % 10)
                x, y = pol(a, fr * 1.04 + .058 * k)
                m.box((.034 * k, .050 * k, .085 * k), (x, y, -F * .13), (0, 0, -a), color=DARK, bevel=.006)
                x, y = pol(a, fr * 1.04 + .086 * k)
                m.box((.018 * k, .012, .062 * k), (x, y, -F * .13), (0, 0, -a), mat="plastic", color=VIOLET, emit=.8)
            for i in range(5):
                fit(m, "d_waver", i + 1, F_, S)
                x, y = pol(20 + 72 * i, fr * 1.04 + .065 * k)
                m.tube([(x, y, -F * .15), (x * 1.04, y * 1.04, -F * .70)], .009 * k, "steel", CHROME, 5, False)
                m.ball(.020 * k, (x * 1.04, y * 1.04, -F * .71), mat="plastic", color=VIOLET, sub=1, emit=.8)
            fit(m, "d_slam", 1, F_, S)
            ring(m, fr * .98, .040 * k, (0, 0, -F * .95), DARK, mat="rubber", seg=18)
            for a in (0, 90, 180, 270):
                x, y = pol(a, fr * .98 + .030 * k)
                m.box((.11 * k, .04 * k, .085 * k), (x, y, -F * .95), (0, 0, -a), color=YELLOW, bevel=.010)
            for i in range(5):
                fit(m, "d_slamr", i + 1, F_, S)
                for a in (45 + 72 * i, 45 + 72 * i + 24):
                    x, y = pol(a, fr * .98 + .055 * k)
                    m.box((.022 * k, .095 * k, .12 * k), (x, y, -F * .95), (0, 0, -a), mat="steel", color=TUNGSTEN, bevel=.005)
            for i in range(4):     # each step pushes the fist out: see REACH in player/fittings.gd
                fit(m, "d_reach", i + 1, F_, S)
                z = -F * (1.0 + .055 * i)
                m.cyl(W * .245, F * .057, (0, 0, z - F * .0275), mat="steel", color=CHROME, seg=14, gloss=.5)
                ring(m, W * .27, .012 * k, (0, 0, z - F * .010), YELLOW, mat="paint")
        # --- fist ---
        with m.push(wrist, scale=(s, 1, 1)):
            for i in range(10):    # armour plates stack up on the back of the hand
                fit(m, "d_pow", i + 1, H_, S)
                m.box((W * (.94 - .035 * i), .015 * k, H * (.30 - .010 * i)), (0, Dp * .43 + .012 + .017 * k * i, -H * .27), color=(OCHRE, DARK, IRON)[i % 3], bevel=.004)
            for i in range(14):
                fit(m, "d_pow2", i + 1, H_, S)
                j = i // 2
                x = ((j + 1) // 2) * (1 if j % 2 else -1) * W * .148
                m.cyl(.021 * k, .050 * k, (x, face + .012 * k, -H * (.57 if i % 2 else .79)), axis="y", mat="steel", color=TUNGSTEN, r2=.012 * k, seg=6, gloss=.3, smooth=False)
            for i in range(6):
                fit(m, "d_splash", i + 1, H_, S)
                x = (1, -1)[i % 2] * (W * (.57 if i % 2 == 0 else .67) + (.018 + .036 * (i // 2)) * k)
                m.box((.032 * k, Dp * (.62 - .08 * (i // 2)), H * (.58 - .10 * (i // 2))), (x, Dp * .12, -H * .66), mat="steel", color=(TUNGSTEN, GUN, YELLOW)[i // 2], bevel=.008)
            for i in range(6):
                fit(m, "d_critm", i + 1, H_, S)
                x = (.5, -.5, 1.5, -1.5, 2.5, -2.5)[i] * W * .165
                cone(m, .019 * k, .17 * k, (x, Dp * .40, -H * .06), (-68, 0, 0), IRON)
                m.ball(.016 * k, (x, Dp * .40 + .155 * k, -H * .06 + .062 * k), mat="plastic", color=(1, .20, .08), sub=1, emit=.25)
            for i in range(4):
                fit(m, "d_small", i + 1, H_, S)
                x = (i - 1.5) * W * .27
                m.tube([(x, face - .03, -H * .96), (x, face + .07 * k, -H * 1.00), (x, face + .11 * k, -H * 1.20)], [.015 * k, .013 * k, .005 * k], "steel", (.55, .75, .45), 5, False)
            for i in range(5):
                fit(m, "l_grab", i + 1, H_, S)
                x = (0, 1, -1, 2, -2)[i] * W * .22
                m.tube([(x, -Dp * .40, -H * .30), (x, -Dp * .80, -H * .62), (x, -Dp * .74, -H * 1.0), (x, -Dp * .46, -H * 1.22)], [.024 * k, .024 * k, .018 * k, .006 * k], "paint", YELLOW, 6)
            for i in range(8):
                fit(m, "l_hand", i + 1, H_, S)
                a = 45 * (i * 3 % 8)
                x, y = math.sin(R(a)) * W * .37, math.cos(R(a)) * W * .37
                m.box((.060 * k, .045 * k, .055 * k), (x, y, .005), (0, 0, -a), color=BLUE, bevel=.006)
                m.cyl(.014 * k, .010, (x * 1.09, y * 1.09, .005), (90, 0, -a), mat="plastic", color=GOLD, seg=6, emit=.5)
    return m


# ---- HOD-7: hopper ------------------------------------------------------------------------------------------------
def hopper(t):
    m = Model(f"fit_hopper_{t}")
    my, mz = MOUNT[t]
    X, Y, H = [(.39, .23, .52), (.46, .27, .60), (.47, .31, .70), (.56, .35, .80), (.33, .39, .90)][t]
    ox = X if t < 4 else .44 + X
    lean = .0875 if t < 4 else .21
    k = SHOULDER[t] / 1.5
    side = lambda z: ox + lean * z
    rear = lambda z: -2 * Y - .035 - .0875 * z
    anchor(m, "Hopper", (0, -my, mz))
    on = "Hopper"
    m.push((0, -my, mz))
    # taller, wider sideboards
    p = .036 * k
    x0, z0 = side(H) + (.17 if t == 2 else .06), H + (.17 if t == 2 else .03)
    for i in range(8):
        fit(m, "c_carry", i + 1, on)
        col = YELLOW if i % 4 == 3 else ([c * .84 for c in OCHRE] if i % 2 else OCHRE)
        a, dx, dz = 32, math.sin(R(32)) * p * (i + .5), math.cos(R(32)) * p * (i + .5)
        for s in (-1, 1):
            m.box((.024, 2 * Y + .06 + 2 * dx, p * .96), (s * (x0 + dx), -Y, z0 + dz), (0, s * a, 0), color=col, bevel=.004)
        m.box((2 * (x0 + dx), .024, p * .96), (0, rear(H) - (.13 if t == 2 else .03) - dx, z0 + dz), (a, 0, 0), color=col, bevel=.004)
    for i in range(12):    # rams under the floor
        fit(m, "c_carry2", i + 1, on)
        j = i % 6
        x = ((j + 1) // 2) * (1 if j % 2 else -1) * ox * .30 + ox * .15
        z = -.065 * k - .085 * k * (i // 6)
        m.cyl(.036 * k, Y * 1.5, (x, -Y * 1.15, z), axis="y", color=DARK, seg=9, bevel=.006)
        m.cyl(.018 * k, .12 * k, (x, -Y * 1.9 - .05 * k, z), axis="y", mat="steel", color=CHROME, seg=7, gloss=.6)
        m.cyl(.040 * k, .025, (x, -Y * 1.86, z), axis="y", color=RED, seg=9)
    for i in range(8):     # magnet coils up both rear corners
        fit(m, "l_mag", i + 1, on)
        s, z = (-1, 1)[i % 2], H * (.18 + .165 * (i // 2))
        c = (s * ox * .84, rear(z) - .045, z)
        ring(m, .050 * k, .018 * k, c, COPPER, (90, 0, 0))
        m.cyl(.034 * k, .05, c, axis="y", color=DARK, seg=10)
        glow(m, .022 * k, .012, (c[0], c[1] - .030, c[2]), CYAN, emit=.7)
    for i in range(16):    # brass on the rim
        fit(m, "l_val", i + 1, on)
        s, j = (-1, 1)[i % 2], i // 2
        w = .05 + H * .02
        m.box((.022, 2 * Y / 8 * .66, w * .80), (s * (side(H) + (.045 if t < 4 else .075) + w * .5), -2 * Y * (j + .5) / 8, H - (0 if t < 4 else .02)), mat="steel", color=GOLD, gloss=.55, bevel=.005)
    low = .02 if t in (2, 3) else .09
    for i in range(10):    # accumulator bottles low on the sides
        fit(m, "l_press", i + 1, on)
        s, j = (-1, 1)[i % 2], i // 2
        c = Vector((s * (side(low) + .05), -2 * Y * (j + .5) / 5, low))
        m.cyl(.032 * k, .13 * k, c, color=RED, seg=9, bevel=.010)
        m.cyl(.014 * k, .05 * k, c + Vector((0, 0, .08 * k)), color=GOLD, seg=6)
    fit(m, "l_tip", 1, on)
    for s in (-1, 1):
        m.tube([(s * ox * .92, .05, -.03), (s * (side(H) - .02), .07, H * .96), (s * ox * .80, .07, H + .17)], .024 * k, "paint", YELLOW, 8, False)
        m.cyl(.055 * k, .05, (s * ox * .92, .06, .0), axis="x", color=DARK, seg=12)
        piston(m, (s * ox * .72, .07, -.02), (s * ox * .80, .07, H * .62), .024 * k)
    m.tube([(-ox * .80, .07, H + .17), (ox * .80, .07, H + .17)], .024 * k, "paint", YELLOW, 8, False)
    # five sorting gauges on each side, one per material
    gx, gz, gp = [.030, .030, .050, .165, .200][t], [.42, .42, .68, .56, .40][t] * H, [.052, .050, .030, .043, .046][t] * H
    for c, up in enumerate(("l_metal", "l_poly", "l_org", "l_glass", "l_circ")):
        w = 2 * Y / 5
        for i in range(8 if up == "l_circ" else 6):
            fit(m, up, i + 1, on)
            for s in (-1, 1):
                z = gz + gp * i
                y = -2 * Y * (c + .5) / 5
                if i == 0:
                    m.box((.020, w * .90, gp * 8.4), (s * (side(z + gp * 3.5) + gx), y, z + gp * 3.6), (0, s * (5 if t < 4 else 12), 0), color=DARK)
                m.box((.024, w * .70, gp * .74), (s * (side(z) + gx + .014), y, z), (0, s * (5 if t < 4 else 12), 0), mat="plastic", color=MATERIAL[up], emit=.10)
    fit(m, "l_relay", 1, on)
    c = Vector((0, rear(H * .14) - .05, H * .14))
    m.cyl(.105 * k, .05, c, axis="y", color=DARK, seg=6, bevel=.010)
    ring(m, .070 * k, .014 * k, c - Vector((0, .028, 0)), CYAN, (90, 0, 0), "plastic", emit=.8)
    m.prism([(-.035 * k, .02 * k), (.035 * k, .02 * k), (0, -.035 * k)], .012, c - Vector((0, .030, 0)), (90, 0, 0), mat="plastic", color=CYAN, emit=.8)
    # --- living things ---
    g = m.rng
    for i in range(14):
        fit(m, "b_photo", i + 1, on)
        x = ((i + 1) // 2) * (1 if i % 2 else -1) / 7 * ox * .95
        c = Vector((x, rear(H) + .02, H + .03))
        h = g.uniform(.34, .46) * k      # clears a full set of sideboards
        m.tube([c, c + Vector((g.uniform(-.03, .03), -.02, h))], .007 * k, "grass", (.30, .50, .22), 4, False)
        for j in range(4):
            a = j * 100 + g.uniform(0, 40)
            m.ball((.060 * k, .030 * k, .010 * k), c + Vector((math.cos(R(a)) * .045 * k, math.sin(R(a)) * .045 * k, h * (.62 + .13 * j))), (0, -28, a), mat="grass", color=(.40, .68, .26), sub=1)
    for i in range(8):
        fit(m, "b_pollen", i + 1, on)
        s, j = (-1, 1)[i % 2], i // 2
        c = Vector((s * (side(H) + .02), -2 * Y * (j + .5) / 4, H + .02))
        col = [(.98, .82, .25), (.96, .95, .92), (.90, .38, .48), (.64, .48, .90)][(i * 3 + j) % 4]
        m.cyl(.007 * k, .34 * k, c + Vector((0, 0, .17 * k)), mat="grass", color=MOSS, seg=4)
        for a in range(6):
            m.ball((.034 * k, .020 * k, .012 * k), c + Vector((math.cos(a * TAU / 6) * .034 * k, math.sin(a * TAU / 6) * .034 * k, .345 * k)), (0, 0, a * 60), mat="plastic", color=col, sub=1)
        m.ball(.020 * k, c + Vector((0, 0, .350 * k)), mat="plastic", color=(.95, .65, .12), sub=1)
    for i in range(4):
        fit(m, "b_root", i + 1, on)
        x = (-.58, .58, -.34 if t < 4 else -.70, .34 if t < 4 else .70)[i] * ox
        pts = [Vector((x + math.sin(j * 1.7 + i) * .03, rear(H * (1 - .20 * j)) - .045, H * (1 - .20 * j))) for j in range(5)]
        m.tube(pts, [.016 * k, .014 * k, .012 * k, .009 * k, .004 * k], "wood", (.46, .38, .24), 5)
        for j, q in enumerate(pts[:-1]):
            m.ball((.045 * k, .012 * k, .034 * k), q + Vector(((-1) ** j * .035 * k, -.015, -.03)), (0, (-1) ** j * 35, 0), mat="grass", color=(.36, .60, .26), sub=1)
    rx = 0 if t < 4 else .47
    for i in range(5):
        fit(m, "b_rain", i + 1, on)
        z = H * (.62 + .058 * i)
        w = ox * (.86 if t < 4 else .46)
        m.cyl(.019 * k, w, (rx, rear(z) - .055, z), axis="x", mat="plastic", color=(.20, .50, .95), seg=8, emit=.10)
        for s in (-1, 1):
            m.cyl(.024 * k, .03, (rx + s * w / 2, rear(z) - .055, z), axis="x", color=GUN, seg=8)
    m.pop()
    return m


# ---- bots ---------------------------------------------------------------------------------------------------------
def pod(m, i, at, d, r):
    """Engine pod that blows along d."""
    e = [math.degrees(x) for x in Vector(d).to_track_quat("-Z", "Y").to_euler()]
    with m.push(at, e):
        m.cyl(r, r * 2.4, (0, 0, .0), color=RED if i % 4 == 3 else DARK, seg=10, bevel=r * .15)
        m.cyl(r * 1.12, r * .3, (0, 0, r * .4), mat="steel", color=GUN, seg=10)
        m.cyl(r * .95, r * .8, (0, 0, -r * 1.4), mat="steel", color=GUN, r2=r * .7, seg=10)
        m.cyl(r * .72, .008, (0, 0, -r * 1.80), mat="plastic", color=CYAN, seg=8, emit=.8)


def brain(m, at, r):
    for i in range(8):
        fit(m, "s_brain", i + 1, "Body")
        if i == 0:
            m.lathe([(r * 1.05, 0), (r * 1.05, r * .3), (r * .7, r * .9), (0, r * 1.15)], at, color=(.16, .30, .30), mat="plastic", seg=14, gloss=.8)
        a = R(90 + 45 * (i * 3 % 8))
        p = Vector(at) + Vector((math.cos(a) * r * 1.15, math.sin(a) * r * 1.15, r * .22))
        m.cyl(r * .11, r * .75, p + Vector((0, 0, r * .2)), color=GUN, seg=5)
        m.ball(r * .25, p + Vector((0, 0, r * .75)), mat="plastic", color=TEAL, sub=1, emit=.8)


def night(m, at, step, face, s):
    """Row of warm lamps on both flanks. at = middle of the right row."""
    for i in range(5):
        fit(m, "s_away", i + 1, "Body")
        for x in (-1, 1):
            p = Vector((x * at[0], at[1] + (0, 1, -1, 2, -2)[i] * step, at[2]))
            m.box((.04 * s, step * .72, .070 * s), p, color=DARK, bevel=.006)
            m.box((.012, step * .52, .046 * s), p + Vector((x * .022 * s, 0, 0)), mat="plastic", color=(1, .86, .50), emit=.8)


def doctrine(m, left, right, s):
    fit(m, "s_hive", 1, "Body")
    a = Vector(left)
    m.cyl(.010 * s, .50 * s, a + Vector((0, 0, .25 * s)), color=GUN, seg=6)
    for x, z in ((0, .56), (.088, .407), (-.088, .407)):
        with m.push(a + Vector((x * s, 0, z * s)), (90, 0, 0)):
            hexa = [(math.cos(R(30 + 60 * j)) * .092 * s, math.sin(R(30 + 60 * j)) * .092 * s) for j in range(6)]
            m.prism(hexa, .026 * s, color=DARK)
            m.prism([(p[0] * .74, p[1] * .74) for p in hexa], .034 * s, mat="plastic", color=(1, .62, .10), emit=.22)
    fit(m, "s_over", 1, "Body")
    a = Vector(right)
    m.cyl(.010 * s, .46 * s, a + Vector((0, 0, .23 * s)), color=GUN, seg=6)
    for i, r in enumerate((.15, .10, .05)):
        ring(m, r * s, .011 * s, a + Vector((0, 0, (.44 + .055 * i) * s)), TEAL, mat="plastic", seg=16, emit=.45)
    m.ball(.030 * s, a + Vector((0, 0, .62 * s)), mat="plastic", color=TEAL, sub=2, emit=.8)


def fit_picker(t):
    m = Model(f"fit_picker_{t}")
    q = [1, 1.18, 1.40, 1.70][t]
    G = rgb("#5f7d6a")
    wr = [.135, .125, .145, .215][t]
    L, W = .64 * q, .46 * q
    zc = wr + .15 * q
    bh = [.24, .30, .36, .46][t] * q * .9
    top = zc + .09 * q + bh if t else .62
    X, Y = (W * .5 + .12 * bh, .20 * q + .12 * bh) if t else (.23, .20)
    p = .026 * q
    for i in range(12):
        fit(m, "s_bin", i + 1, "Body")
        col = YELLOW if i % 4 == 3 else (G if i % 2 else [c * 1.25 for c in G])
        dx, dz = math.sin(R(26)) * p * (i + .5) + .02, math.cos(R(26)) * p * (i + .5) + .015
        for s in (-1, 1):
            m.box((.022, 2 * (Y + dx), p * .95), (s * (X + dx), -.10 * q, top + dz), (0, s * 26, 0), color=col)
            m.box((2 * (X + dx), .022, p * .95), (0, -.10 * q + s * (Y + dx), top + dz), (-s * 26, 0, 0), color=col)
    for i in range(8):
        fit(m, "s_speed", i + 1, "Body")
        j = i % 4
        pod(m, i, (((j + 1) // 2 * (1 if j % 2 else -1) + .5) * W * .235, -L * .5 - .05 * q, zc + (.045 - .100 * (i // 4)) * q), (0, -1, 0), .042 * q)
    hy, hz = L * .40, zc + .19 * q
    brain(m, (0, hy - .01, hz + (.075 if t < 3 else .19) * q), .062 * q)
    night(m, (W * .5 + .012, .0, zc + .055 * q), L * .15, 0, q)
    doctrine(m, (-X * .8, -.10 * q - Y - .03, zc + .1 * q), (X * .8, -.10 * q - Y - .03, zc + .1 * q), q * 1.15)
    m.export_opts = dict(ground=False)
    return m


def fit_breaker(t):
    m = Model(f"fit_breaker_{t}")
    q = [1, 1.16, 1.34, 1.55][t]
    tx = [.42, .46, .50, .56][t] * q
    bw = (tx * 2 + .30 * q) * (1.0 if t < 3 else 1.05)
    y, z = ((.60 + .14 * (t == 3)) * q + .02 * t + .06, .40) if t else (.60, .40)
    for i in range(16):    # teeth along the blade, the last ones white hot
        fit(m, "s_power", i + 1, "Body")
        if i == 0 and t == 0:
            m.box((bw, .07, .10), (0, .57, .38), mat="steel", color=GUN, bevel=.012)
            for s in (-1, 1):
                m.beam((s * .24, .38, .44), (s * .24, .56, .38), .06, color=DARK)
        j = i % 8
        x = ((j + 1) // 2 * (1 if j % 2 else -1) + .5) / 8 * bw * .96
        hi = i // 8
        cone(m, .040 * q, (.17 if hi else .13) * q, (x + (bw * .06 if hi else 0), y + (.0 if hi else .02), z + (.0 if hi else -.10)), (-52 if hi else -84, 0, 0), CHROME if hi else TUNGSTEN)
        if i >= 12:
            ring(m, .034 * q, .010 * q, (x + bw * .06, y + .035 * q, z + .025 * q), HOT, (-52, 0, 0), "plastic", 8, emit=.4)
    ry = -(.50 if t < 2 else .65) * q
    for i in range(8):
        fit(m, "s_speed", i + 1, "Body")
        j = i % 4
        pod(m, i, (((j + 1) // 2 * (1 if j % 2 else -1) + .5) * .15 * q, ry, (.60 - .135 * (i // 4)) * q), (0, -1, 0), .056 * q)
    brain(m, (0, -.24 * q, (.90 if t == 0 else .97 if t == 1 else 1.04) * q), .085 * q)
    night(m, (tx + .10 * q, .0, .53 * q), .155 * q, 0, q)
    doctrine(m, (-.36 * q, -.36 * q, .68 * q), (.36 * q, -.36 * q, .68 * q), q * 1.35)
    m.export_opts = dict(ground=False)
    return m


def fit_hauler(t):
    m = Model(f"fit_hauler_{t}")
    q = [1, 1.18, 1.38, 1.62][t]
    cols = (YELLOW, rgb("#4f6577"), OCHRE, rgb("#5f7d6a"))
    for i in range(12):    # crates strapped to the deck
        fit(m, "s_bin", i + 1, "Body")
        c, r, l = i % 3, (i // 3) % 2, i // 6
        p = Vector(((0, 1, -1)[c] * .165 * q, (-.02 - .19 * r) * q, (.205 + .125 * l) * q))
        m.box((.150 * q, .170 * q, .115 * q), p, (0, 0, (i * 53) % 9 - 4), color=cols[(i * 3 + l) % 4], bevel=.008)
        m.box((.156 * q, .028 * q, .120 * q), p, (0, 0, (i * 53) % 9 - 4), color=DARK)
    ry = -(.43 + .05 * t) * q
    for i in range(8):
        fit(m, "s_speed", i + 1, "Body")
        j = i % 4
        pod(m, i, (((j + 1) // 2 * (1 if j % 2 else -1) + .5) * .135 * q, ry, (.055 - .110 * (i // 4)) * q), (0, -1, 0), .046 * q)
    brain(m, (0, .34 * q, .155 * q), .080 * q)
    night(m, (.305 * q, .02, .02), .120 * q, 0, q)
    doctrine(m, (-.27 * q, -.36 * q, .10 * q), (.27 * q, -.36 * q, .10 * q), q * 1.1)
    m.export_opts = dict(ground=False)
    return m


def fit_sower(t):
    m = Model(f"fit_sower_{t}")
    q = [1, 1.18, 1.38, 1.62][t]
    zb = [.78, .84, .92, 1.10][t]
    for i in range(8):
        fit(m, "s_speed", i + 1, "Body")
        a = R(22.5 + 45 * (i * 3 % 8))
        pod(m, i, (math.cos(a) * .185 * q, math.sin(a) * .185 * q, zb - .165 * q), (math.cos(a) * .35, math.sin(a) * .35, -1), .046 * q)
    brain(m, (0, .285 * q, zb + .080 * q), .058 * q)
    for i in range(5):     # lamps round the back of the drum
        fit(m, "s_away", i + 1, "Body")
        a = (0, 32, -32, 64, -64)[i] + 180
        with m.push((0, 0, zb), (0, 0, a)):
            m.box((.115 * q, .04, .085 * q), (0, .275 * q, 0), color=DARK, bevel=.006)
            m.box((.085 * q, .012, .055 * q), (0, .275 * q + .022, 0), mat="plastic", color=(1, .86, .50), emit=.8)
    doctrine(m, (-.33 * q, -.12 * q, zb), (.33 * q, -.12 * q, zb), q * 1.5)
    m.export_opts = dict(ground=False)
    return m


def build(fn, t):
    def make():
        m = fn(t)
        m.export_opts = dict(ground=False, ao_dist=.12, rays=12, ao_floor=.45)
        return m
    return make


REG = dict({f"fit_{f.__name__}_{t}": build(f, t) for f in (body, arms, hopper) for t in range(5)},
           **{f"{f.__name__}_{t}": build(f, t) for f in (fit_picker, fit_breaker, fit_hauler, fit_sower) for t in range(4)})
if __name__ == "__main__":
    main(REG, "game/assets/models/robots")

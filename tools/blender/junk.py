"""Junk crust: jumbled, low-poly slabs of scrap that cover the big trash heaps. Decoration only; the game sinks them with the heap."""
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from kit import *

PAINT = [rgb(c) for c in ("#7a3b2c", "#35566b", "#8a7a3a", "#4c5a44", "#b5b0a2", "#8c8a84", "#5e3030", "#2f3a44", "#9a6a34", "#6d7f86")]
GREY = [(.55, .55, .56), (.42, .42, .44), (.7, .7, .69), (.8, .72, .62)]


def cluster(k, big=False):
    def make():
        m = Model(f"junk_{k}", seed=k + 11)
        g = m.rng
        rot = lambda t=90: (g.uniform(-t, t), g.uniform(-t, t), g.uniform(0, 360))
        # A packed bed first, then things that stick out of it.
        for i in range(74 if not big else 46):
            u = i / 74
            a, d = g.uniform(0, TAU), 1.35 * math.sqrt(g.random())
            p = Vector((math.cos(a) * d, math.sin(a) * d, -.30 + g.random() * .50 * (1.15 - d / 1.5)))
            r = g.random()
            c = g.choice(PAINT)
            if r < .20:      # appliance or cabinet
                w, h, t = g.uniform(.35, .75), g.uniform(.5, .95), g.uniform(.3, .6)
                m.push(p, rot(55))
                m.box((w, t, h), color=c, mat=g.choice(["paint", "paint", "rust"]), smooth=False)
                m.box((w * .84, .02, h * .8), (0, t / 2, 0), color=(.09, .09, .09) if g.random() < .5 else [x * .7 for x in c], smooth=False)
                m.pop()
            elif r < .42:    # bent panel
                m.box((g.uniform(.5, 1.2), g.uniform(.4, .9), .03), p + Vector((0, 0, .1)), rot(60), g.choice(["paint", "rust", "steel"]), g.choice(PAINT + GREY), cuts=1, dent=.10, dent_scale=1.8, smooth=False)
            elif r < .56:    # beam or pipe
                L = g.uniform(.9, 2.2)
                if g.random() < .5:
                    m.cyl(g.uniform(.03, .07), L, p, rot(80), g.choice(["steel", "rust"]), g.choice(GREY), 6)
                else:
                    m.box((g.uniform(.06, .12), g.uniform(.06, .12), L), p, rot(80), g.choice(["wood", "rust", "steel"]), g.choice(GREY), smooth=False)
            elif r < .66:    # drum
                m.cyl(.27, .8, p, rot(80), g.choice(["paint", "rust"]), c, 10, rings=1, dent=.02)
            elif r < .75:    # tyre
                m.torus(g.uniform(.26, .36), .10, p + Vector((0, 0, .1)), rot(70), seg=12, tseg=5)
            elif r < .90:    # crate, box, monitor
                s = g.uniform(.22, .5)
                m.box((s, s * g.uniform(.6, 1.2), s * g.uniform(.5, 1.0)), p + Vector((0, 0, .08)), rot(70), g.choice(["cardboard", "plastic", "wood", "paint"]), g.choice(PAINT + GREY), smooth=False)
            else:            # bag
                m.ball((g.uniform(.2, .35), g.uniform(.2, .3), g.uniform(.15, .25)), p + Vector((0, 0, .06)), rot(30), "plastic", g.choice([(.06, .06, .07), (.10, .10, .11), (.55, .55, .52)]), 1, dent=.05, dent_scale=4)
        if big:              # one or two large wrecks break the silhouette
            c = g.choice(PAINT)
            m.push((g.uniform(-.3, .3), g.uniform(-.3, .3), .15), (g.uniform(-40, 40), g.uniform(-25, 25), g.uniform(0, 360)))
            if k % 2:
                m.prism([(-1.5, .15), (1.5, .15), (1.5, .55), (.8, .62), (.45, 1.0), (-.6, 1.0), (-1.0, .62), (-1.5, .55)], 1.3, (0, 0, -.4), (90, 0, 0), color=c, bevel=.03, smooth=False)
                m.prism([(-.92, .64), (.72, .64), (.42, .94), (-.56, .94)], 1.33, (0, 0, -.4), (90, 0, 0), color=(.05, .05, .055), smooth=False)
                for sx in (-.95, .95):
                    m.cyl(.26, 1.36, (sx, 0, -.18), axis="y", mat="rubber", color=(.6, .6, .6), seg=12)
            else:
                m.box((2.2, 1.0, 1.0), color=c, cuts=2, dent=.08, dent_scale=1.2, smooth=False)
                for i in range(7):
                    m.box((.05, 1.04, .94), (-.95 + i * .32, 0, 0), color=[x * .8 for x in c], smooth=False)
            m.pop()
        m.export_opts = dict(ground=False, ao_dist=.7, rays=16)
        return m
    return make


REG = {f"junk_{k}": cluster(k, k >= 6) for k in range(9)}
if __name__ == "__main__":
    main(REG, "game/assets/models/junk")

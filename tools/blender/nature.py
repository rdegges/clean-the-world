"""All flora and fauna.   tools/run blender -b --python-exit-code 1 --python tools/blender/nature.py -- [names | atlas | flora | fauna]

Flora is written as two files per plant:
  <kind>_<n>.glb         wood (normal kit model, surf material)
  <kind>_<n>_leaves.glb  foliage cards for shaders/leaves.gdshader, written by hand so every vertex can carry
      UV = place in the leaf atlas, UV2 + CUSTOM0.x = pivot the card grows from, CUSTOM0.y = heal at which it
      starts to grow (< 0: always there, dry while the place is dead; < -1.5: never turns green),
      CUSTOM0.z = sway weight, CUSTOM0.w = random, COLOR = tint, COLOR.a = crown occlusion
  leaf_atlas.glb carries the painted atlas: colour + coverage, and normal.xy / per-leaf random / translucency.
Cards are stored in random order, so the first n of them are a valid thinned-out LOD.

Fauna are kit models whose part names tell shaders/fauna.gdshader how to move them (see scripts/world/fauna.gd).
"""
import json
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(__file__))
from kit import *
import numpy as np

FLORA, FAUNA = "game/assets/models/flora", "game/assets/models/fauna"
V = Vector
UP = V((0, 0, 1))


# ======================================================================= leaf atlas
S, T = 2048, 512


class Atlas:
    """Tiny software painter. Pixel space with y up inside a tile."""

    def __init__(self):
        self.rgb = np.zeros((S, S, 3), np.float32)
        self.a = np.zeros((S, S), np.float32)
        self.d = np.zeros((S, S, 4), np.float32)
        self.d[..., :] = (.5, .5, 0, .6)
        self.rng = random.Random(5)
        self.org, self.size = (0, 0), T

    def tile(self, x, y, size=T):
        self.org, self.size = (x, y), size

    def _win(self, x0, y0, x1, y1):
        ox, oy = self.org
        x0, y0 = max(0, int(x0)), max(0, int(y0))
        x1, y1 = min(self.size, int(x1) + 1), min(self.size, int(y1) + 1)
        if x1 <= x0 or y1 <= y0:
            return None
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        # rows are stored top-down
        r0, r1 = oy + self.size - y1, oy + self.size - y0
        return xx + .5, yy + .5, (slice(r0, r1), slice(ox + x0, ox + x1))

    def put(self, sl, cov, col, nx=0., ny=0., rand=0., trans=.6, shade=.0):
        """cov/col/nx/ny given y-up; flipped here."""
        c = np.clip(cov, 0, 1)[::-1]
        col = np.broadcast_to(np.asarray(col, np.float32), (*c.shape, 3))[::-1]
        k = c[..., None]
        if shade:
            self.rgb[sl] *= 1 - shade * np.clip(cov + .5, 0, 1)[::-1][..., None]
        self.rgb[sl] = self.rgb[sl] * (1 - k) + np.clip(col, 0, 1) * k
        self.a[sl] = np.maximum(self.a[sl], c)
        f = lambda v: np.broadcast_to(np.asarray(v, np.float32), c.shape)[::-1]
        new = np.stack([f(nx) * .5 + .5, f(ny) * .5 + .5, f(rand), f(trans)], -1)
        m = (c > .3)[..., None]
        self.d[sl] = np.where(m, new, self.d[sl])

    def leaf(self, x, y, ang, L, W, col, shape="ovate", serr=0., veins=8, vary=.12, rib=.22, trans=.6, curve=0.,
             shade=.22, rand=None, tip=None, fold=.45):
        """Leaf from its base (x, y); ang in degrees from up, clockwise."""
        a = R(ang)
        ux, uy = math.sin(a), math.cos(a)
        g = self.rng
        pad = W * .6 + abs(curve) * L + 3
        w = self._win(min(x, x + ux * L) - pad, min(y, y + uy * L) - pad, max(x, x + ux * L) + pad, max(y, y + uy * L) + pad)
        if not w:
            return
        xx, yy, sl = w
        dx, dy = xx - x, yy - y
        t = (dx * ux + dy * uy) / L
        s = dx * uy - dy * ux - curve * L * t * t
        tc = np.clip(t, 1e-4, 1 - 1e-4)
        if shape == "ovate":
            p = np.sin(np.pi * tc ** .72) ** .85
        elif shape == "ellipse":
            p = np.sin(np.pi * tc) ** .6
            p = np.where(tc > .9, p * (1 - (tc - .9) * 3), p)
        elif shape == "lance":
            p = (1 - tc) ** .7 * np.minimum(1, tc * 9) ** .5
        elif shape == "petal":
            p = np.sin(np.pi * np.minimum(tc ** 1.7, .985)) ** .7
        else:       # needle / strip
            p = np.minimum(1, (1 - tc) * 5) * np.minimum(1, tc * 14 + .3)
        if serr:
            p = p * (1 - serr * np.abs((tc * L / 9 + np.abs(s) / 14) % 1 - .5) * 2)
        half = W * .5 * p
        cov = np.minimum(half - np.abs(s), np.minimum(t, 1 - t) * L) + .5
        q = np.abs(s) / np.maximum(half, .5)
        k = 1 + g.uniform(-vary, vary)
        c = np.array(col, np.float32) * k
        lum = np.ones_like(t) * (.9 + .16 * tc)
        nxl = np.sign(s) * fold * np.clip(q * 1.6, 0, 1)
        if veins:
            v = ((tc * veins - q * veins * .22) % 1)
            lum = lum * (1 - .16 * np.exp(-((v - .5) / .13) ** 2)) * (1 + .05 * (v - .5))
            lum = lum + rib * np.exp(-(s / max(W * .035, .7)) ** 2)
        lum = lum * np.where(s > 0, .93, 1.05) * (1 - .13 * q ** 3)
        cc = c[None, None] * lum[..., None]
        if tip is not None:
            e = np.clip((t - .55) / .45, 0, 1)[..., None] ** 1.3
            cc = cc * (1 - e) + np.array(tip, np.float32) * k * e
        nx, ny = nxl * uy, -nxl * ux
        self.put(sl, cov, cc, nx, ny, g.random() if rand is None else rand, trans, shade)

    def stroke(self, pts, w0, w1, col, trans=.1, rand=0.):
        for i in range(len(pts) - 1):
            f0, f1 = i / (len(pts) - 1), (i + 1) / (len(pts) - 1)
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            a, b = w0 + (w1 - w0) * f0, w0 + (w1 - w0) * f1
            W = self._win(min(x0, x1) - a - 2, min(y0, y1) - a - 2, max(x0, x1) + a + 2, max(y0, y1) + a + 2)
            if not W:
                continue
            xx, yy, sl = W
            dx, dy = x1 - x0, y1 - y0
            ll = max(dx * dx + dy * dy, 1e-3)
            t = np.clip(((xx - x0) * dx + (yy - y0) * dy) / ll, 0, 1)
            px, py = xx - x0 - dx * t, yy - y0 - dy * t
            r = np.sqrt(px * px + py * py)
            hw = (a + (b - a) * t) * .5
            lum = 1.1 - .5 * np.clip(r / np.maximum(hw, .5), 0, 1)
            self.put(sl, hw - r + .5, np.array(col, np.float32) * lum[..., None], px / np.maximum(hw, 1) * .7, py / np.maximum(hw, 1) * .7, rand, trans)

    def flower(self, x, y, r, n, col, eye, wid=.9, eye_r=.2, tip=None, vary=.05, squash=1., rot=None, rand=None, veins=0):
        g = self.rng
        rot = g.uniform(0, 360) if rot is None else rot
        rand = g.random() if rand is None else rand
        for i in range(n):
            a = rot + i * 360 / n + g.uniform(-6, 6)
            L = r * g.uniform(.9, 1.06) * (1 - (1 - squash) * abs(math.cos(R(a))))
            self.leaf(x, y, a, L, TAU * r / n * wid, col, "petal", veins=veins, rib=.05, vary=vary, trans=.9, shade=.14, rand=rand, tip=tip, fold=.2)
        W = self._win(x - r, y - r, x + r, y + r)
        if W and eye_r:
            xx, yy, sl = W
            d = np.hypot(xx - x, yy - y)
            self.put(sl, r * eye_r - d + .5, np.array(eye, np.float32) * (1.15 - .5 * d / (r * eye_r + 1))[..., None], rand=rand, trans=.2)

    def finish(self):
        # bleed colour into empty texels so mip levels keep the right hue
        for ty in range(0, S, 256):
            for tx in range(0, S, 256):
                sl = (slice(ty, ty + 256), slice(tx, tx + 256))
                a = self.a[sl][..., None]
                avg = (self.rgb[sl] * a).sum((0, 1)) / max(a.sum(), 1)
                self.rgb[sl] = np.where(a > .02, self.rgb[sl], avg)


def tile_uv(x, y, size=T, sub=(0, 0, 1, 1)):
    """(u0, v_bottom, u1, v_top)"""
    m = 3
    x0, x1 = x + size * sub[0] + m, x + size * sub[2] - m
    y0, y1 = y + size * (1 - sub[1]) - m, y + size * (1 - sub[3]) + m
    return x0 / S, y0 / S, x1 / S, y1 / S


UVT = dict(
    elm=tile_uv(0, 0), shrub=tile_uv(512, 0), fir=tile_uv(1024, 0), blossom=tile_uv(1536, 0),
    fan=tile_uv(0, 512), pinnate=tile_uv(512, 512), cypress=tile_uv(1024, 512), banyan=tile_uv(1536, 512),
    fern=tile_uv(0, 1024), ivy=tile_uv(512, 1024),
    pad=tile_uv(1024, 1024, 256), pad2=tile_uv(1280, 1024, 256), lily=tile_uv(1024, 1280, 256), daisy=tile_uv(1280, 1280, 256),
    poppy=tile_uv(1536, 1024, 256), poppy_side=tile_uv(1792, 1024, 256), aster=tile_uv(1536, 1280, 256), butter=tile_uv(1792, 1280, 256),
    bigleaf=tile_uv(0, 1536, 256), cattail=tile_uv(256, 1536, 256), lupine=tile_uv(0, 1792, 256), turf=tile_uv(256, 1792, 256),
    blade=tile_uv(512, 1536, 512, (0, 0, .25, 1)), dryblade=tile_uv(512, 1536, 512, (.25, 0, .5, 1)),
    stem=tile_uv(512, 1536, 512, (.5, 0, .625, 1)), drypinnate=tile_uv(512, 1536, 512, (.65, 0, 1, 1)),
    hydrangea=tile_uv(1024, 1536), twig=tile_uv(1536, 1536))


def paint_atlas():
    A = Atlas()
    g = A.rng
    green = lambda h, d=.035: [max(0, c + g.uniform(-d, d)) for c in rgb(h)]
    brown = rgb("#5a4632")

    def twig(tile, col, n, L, W, shape, serr, reach=430, spread=62, jitter=14, veins=8, side=3, trans=.6, rib=.2):
        A.tile(*tile)
        limbs = [((256, 0), 0, reach)]
        for i in range(side):
            s = 1 if i % 2 else -1
            y = 40 + i * 330 / side
            limbs.append(((256 + g.uniform(-8, 8), y), s * g.uniform(38, 66), reach * g.uniform(.46, .60) * (1.1 - .45 * i / side)))
        lv = []
        for (x, y), a, l in limbs:
            pts, c = [(x, y)], a
            for k in range(6):
                c += g.uniform(-9, 9)
                pts.append((pts[-1][0] + math.sin(R(c)) * l / 6, pts[-1][1] + math.cos(R(c)) * l / 6))
            A.stroke(pts, 7 if l == reach else 5, 2, brown)
            m = max(3, int(n * l / reach))
            for k in range(m):
                f = (k + .6) / m
                q = f * 6
                i = min(5, int(q))
                px = pts[i][0] + (pts[i + 1][0] - pts[i][0]) * (q - i)
                py = pts[i][1] + (pts[i + 1][1] - pts[i][1]) * (q - i)
                lv.append((px, py, a + (1 if k % 2 else -1) * spread * (1 - f * .45) + g.uniform(-jitter, jitter)))
            lv.append((*pts[-1], c))
        g.shuffle(lv)
        for px, py, a in lv:
            s = g.uniform(.75, 1.1)
            # keep inside the tile
            ex, ey = px + math.sin(R(a)) * L * s, py + math.cos(R(a)) * L * s
            if not (6 < ex < 506 and 4 < ey < 508):
                s *= .62
            A.leaf(px, py, a, L * s, W * s, green(col), shape, serr, veins, curve=g.uniform(-.08, .08), trans=trans, rib=rib)

    twig((0, 0), "#5a7435", 13, 66, 37, "ovate", .13, side=7, veins=7)
    twig((512, 0), "#526c39", 20, 56, 28, "ellipse", 0, side=8, veins=0)
    twig((1536, 512), "#456331", 11, 92, 42, "ellipse", 0, side=6, veins=9, trans=.4, rib=.24)

    # --- fir spray: flat, forked, bristling with needles
    A.tile(1024, 0)

    def needles(x, y, a, l, dens=6.0, nl=17):
        n = int(l / dens)
        A.stroke([(x, y), (x + math.sin(R(a)) * l, y + math.cos(R(a)) * l)], 5, 2.5, brown)
        for i in range(n):
            f = i / n
            px, py = x + math.sin(R(a)) * l * f, y + math.cos(R(a)) * l * f
            for s in (-1, 1):
                A.leaf(px, py, a + s * g.uniform(38, 66) * (1 - f * .4), nl * g.uniform(.8, 1.15) * (1 - f * .3), 5.0,
                       green("#4a6a3a" if f < .8 else "#6b8c48", .03), "needle", veins=0, shade=.12, rand=.2 + f * .4, fold=.2)
    lat = []
    for i in range(8):
        f = i / 8
        for s in (-1, 1):
            lat.append((256, 18 + f * 415, s * g.uniform(40, 66) * (1 - f * .3), (225 * (1 - f) ** .75 + 34) * g.uniform(.55, 1.08)))
    for x, y, a, l in lat:
        for k in (.5,):
            if l > 120:
                for s in (g.choice((-1, 1)),):
                    needles(x + math.sin(R(a)) * l * k, y + math.cos(R(a)) * l * k, a + s * 38, l * .30)
        needles(x, y, a, l)
    needles(256, 0, 0, 480)

    # --- cherry blossom cluster
    A.tile(1536, 0)
    for a, l in ((0, 330), (-42, 250), (40, 270), (-75, 160), (72, 170)):
        A.stroke([(256, 0), (256 + math.sin(R(a)) * l, 60 + math.cos(R(a)) * l)], 7, 2, rgb("#4a3630"))
    for i in range(12):
        A.leaf(256 + g.uniform(-150, 150), g.uniform(120, 340), g.uniform(-80, 80), 58, 22, green("#7c7a3c"), "ovate", .1)
    spots = [(g.uniform(50, 462), g.uniform(110, 468)) for _ in range(17)]
    for i in range(135):
        cx, cy = spots[i % 17]
        x, y = min(484, max(28, cx + g.gauss(0, 27))), min(484, cy + g.gauss(0, 27))
        k = g.uniform(0, 1)
        col = [p * (1 - k) + q * k for p, q in zip(rgb("#f2c9d4"), rgb("#e39fb6"))]
        A.flower(x, y, g.uniform(17, 25), 5, col, rgb("#a34a63"), .82, .17, tip=rgb("#fbe9ec"), squash=g.uniform(.6, 1))

    # --- Washingtonia fan
    A.tile(0, 512)
    A.stroke([(256, 0), (256, 120)], 15, 11, rgb("#7d8048"))
    n = 34
    for i in range(n):
        a = -118 + 236 * i / (n - 1)
        L = (335 - abs(a) * .55) * g.uniform(.93, 1.04)
        A.leaf(256, 150, a, L, 45, green("#66803f", .02), "lance", veins=0, shade=.10, rand=.1, curve=g.uniform(-.05, .05) + a * .0004,
               tip=rgb("#8f8a55"), fold=.8, trans=.5)
    # --- coconut frond, one half: rachis on the left edge, tip up
    A.tile(512, 512)
    for i in range(46):
        f = i / 45
        L = 430 * (math.sin(math.pi * min(1, f * .86 + .13)) ** .55) * g.uniform(.92, 1.05)
        A.leaf(4, 6 + f * 455, 66 - f * 42 + g.uniform(-4, 4), L, 14, green("#5f7d35", .025), "lance", veins=0, shade=.18, rand=.1,
               curve=.10, tip=rgb("#8d9150"), fold=.6, trans=.6)
    A.stroke([(3, 0), (3, 508)], 13, 5, rgb("#8f8f50"))

    # --- cypress: dense scale-leaf tufts
    A.tile(1024, 512)
    for i in range(26):
        a0 = g.uniform(-62, 62)
        r0 = g.uniform(20, 350)
        x, y = 256 + math.sin(R(a0)) * r0 * .78, 20 + math.cos(R(a0)) * r0
        for j in range(6):
            a = a0 * .8 + g.uniform(-34, 34)
            l = g.uniform(60, 125)
            bx, by = x + g.uniform(-16, 16), y + g.uniform(-16, 16)
            for k in range(7):
                f = k / 7
                for s in (-1, 1):
                    A.leaf(bx + math.sin(R(a)) * l * f, by + math.cos(R(a)) * l * f, a + s * 30, 26 * (1 - f * .4), 7,
                           green("#476236" if f < .6 else "#5f7b42", .03), "needle", veins=0, shade=.13, rand=r0 / 420, fold=.2)

    # --- fern frond
    A.tile(0, 1024)
    A.stroke([(256, 0), (256, 500)], 7, 2, rgb("#7a7a3e"))
    for i in range(25):
        f = i / 25
        L = 200 * (1 - f) ** .75 * min(1, .55 + f * 3) + 8
        for s in (-1, 1):
            a = s * (80 - f * 34)
            y0 = 34 + f * 452
            m = max(3, int(L / 13))
            for k in range(m):
                q = k / m
                px, py = 256 + math.sin(R(a)) * L * q, y0 + math.cos(R(a)) * L * q
                for z in (-1, 1):
                    A.leaf(px, py, a + z * 62, 21 * (1 - q * .72) * (.6 + .4 * L / 238), 10.5, green("#5b8436", .03), "ellipse", veins=0, shade=.1, rand=f * .6, fold=.3)
            A.stroke([(256, y0), (256 + math.sin(R(a)) * L, y0 + math.cos(R(a)) * L)], 2.6, 1.2, rgb("#86944a"))

    # --- ivy
    A.tile(512, 1024)
    for i in range(6):
        a = i * 60 + 20
        A.stroke([(256, 256), (256 + 210 * math.cos(R(a)), 256 + 210 * math.sin(R(a)))], 5, 2, brown)
    for i in range(92):
        a, rr = g.uniform(0, 360), 212 * math.sqrt(g.random())
        x, y = 256 + math.cos(R(a)) * rr, 256 + math.sin(R(a)) * rr
        c, rot, z, rd = green("#3f6430", .035), g.uniform(-60, 60) + 180, g.uniform(.75, 1.2), rr / 260
        for da, l in ((-72, 24), (72, 24), (-38, 33), (38, 33), (0, 44)):
            A.leaf(x, y, rot + da, l * z, 25 * z, c, "ovate", veins=0, rib=.0, vary=.05, shade=.13, rand=rd, fold=.25)
        for da, l in ((-38, 29), (38, 29), (0, 40)):
            A.stroke([(x, y), (x + math.sin(R(rot + da)) * l * z, y + math.cos(R(rot + da)) * l * z)], 2.2, 1, rgb("#93a873"), .5, rd)

    # --- lily pads
    for ox, base in ((1024, "#56763a"), (1280, "#6f7a3c")):
        A.tile(ox, 1024, 256)
        xx, yy, sl = A._win(0, 0, 256, 256)
        dx, dy = xx - 128, yy - 128
        r, th = np.hypot(dx, dy), np.arctan2(dx, -dy)
        cov = 120 + 3 * np.sin(th * 5) - r
        cov = np.minimum(cov, (np.abs(th) - .16) * r * .8)
        vein = np.exp(-(((th * 9 / math.pi) % 1 - .5) / .07) ** 2) * np.clip(r / 60, 0, 1)
        lum = .86 + .2 * r / 120 + .16 * vein
        col = np.array(rgb(base)) * lum[..., None]
        rim = np.clip((r - 108) / 10, 0, 1)[..., None]
        A.put(sl, cov, col * (1 - rim) + np.array(rgb("#7c5a3a")) * rim, dx / 120 * .25 * rim[..., 0], dy / 120 * .25 * rim[..., 0], 0, .4)
    A.tile(1024, 1280, 256)
    for r, n, c in ((120, 9, "#e6b9c6"), (98, 8, "#efd0d8"), (72, 7, "#f6e4e6")):
        for i in range(n):
            A.leaf(128, 128, i * 360 / n + r, r, r * .62, rgb(c), "ovate", veins=5, rib=.04, trans=.9, shade=.2, rand=0, tip=rgb("#fbf0f0"))
    A.flower(128, 128, 34, 12, rgb("#d9a02c"), rgb("#e8b93c"), .8, .4, rand=0)
    # --- meadow flowers, from above
    A.tile(1280, 1280, 256)
    A.flower(128, 128, 118, 19, rgb("#e9e7dd"), rgb("#d9a520"), 1.15, .27, rand=0)
    A.tile(1536, 1280, 256)
    A.flower(128, 128, 118, 26, rgb("#8e74b8"), rgb("#d0a232"), 1.2, .24, tip=rgb("#a892cc"), rand=0)
    A.tile(1792, 1280, 256)
    A.flower(128, 128, 112, 5, rgb("#dcb31f"), rgb("#a97f16"), 1.0, .2, tip=rgb("#ecd04a"), rand=0)
    A.tile(1536, 1024, 256)       # poppy from above
    A.flower(128, 128, 120, 4, rgb("#d9681c"), rgb("#8f3a10"), 1.05, .13, tip=rgb("#ef9a34"), rand=0)
    A.tile(1792, 1024, 256)       # poppy from the side
    for a, w in ((-34, 120), (34, 120), (-12, 135), (14, 135)):
        A.leaf(128, 14, a, 215, w, rgb("#e07a22"), "petal", veins=0, rib=.03, trans=.95, shade=.12, rand=0, tip=rgb("#f2a03c"))
    # --- big single leaf, cattail, lupine, bud
    A.tile(0, 1536, 256)
    A.leaf(128, 4, 0, 246, 170, rgb("#577a38"), "ovate", .12, veins=9, rib=.3, rand=0, fold=.35)
    A.tile(256, 1536, 256)
    A.stroke([(128, 0), (128, 250)], 9, 5, rgb("#8a8a52"))
    A.stroke([(128, 66), (128, 188)], 40, 38, rgb("#5e3d23"))
    A.tile(0, 1792, 256)
    for i in range(16):
        f = i / 16
        for k in range(5):
            A.leaf(128 + (k - 2) * 17 * (1 - f * .8), 10 + f * 215, (k - 2) * 34, 36 * (1.1 - f * .6), 25 * (1.1 - f * .5),
                   rgb("#6d62a8"), "petal", veins=0, trans=.8, rand=0, tip=rgb("#b7a7d6"))
    A.tile(256, 1792, 256)      # turf: fills in between the real blades; grey, tinted by grass.gdshader
    for i in range(130):
        f = (i + .5) / 130
        a = g.gauss(0, 13)
        L = g.uniform(90, 240) * (1 - .5 * f)
        x = g.uniform(10, 246)
        if abs(x + math.sin(R(a)) * L - 128) > 122:
            a = -a * .3
        k = .45 + .5 * f
        A.leaf(x, g.uniform(-14, 34), a, L, g.uniform(6, 10), (k, k, k), "ovate", veins=0, vary=.18, shade=.1, rand=0, curve=g.uniform(-.22, .22), tip=(k * 1.4,) * 3)
    # --- blades: green, dry, stem, dead palm leaflets
    A.tile(512, 1536)
    xx, yy, sl = A._win(0, 0, 511, 511)
    for x0, x1, c0, c1 in ((0, 128, "#4d6b2c", "#8a9a4a"), (128, 256, "#8a7448", "#b09a66"), (256, 320, "#5f7436", "#7f8c48")):
        w = x1 - x0
        s = (xx - x0 - w / 2) / (w / 2)
        t = (yy / 512)[..., None]
        c = np.array(rgb(c0)) * (1 - t) + np.array(rgb(c1)) * t
        lum = 1 + .10 * np.sin(s * 19) + .16 * np.exp(-(s / .08) ** 2)
        inside = (np.abs(s) <= 1)
        A.put(sl, inside * 1., c * lum[..., None], np.where(inside, s * .5, 0), 0, 0, .6)
    for i in range(30):
        f = i / 29
        A.leaf(336, 6 + f * 420, 58 - f * 40 + g.uniform(-14, 14), 165 * (1 - f * .4) * g.uniform(.6, 1.05), 13, green("#8b7350", .04), "lance", veins=0,
               shade=.15, rand=0, curve=g.uniform(-.1, .28), tip=rgb("#a58d66"))
    A.stroke([(336, 0), (336, 505)], 12, 5, rgb("#7d6a48"))
    # --- hydrangea mophead
    A.tile(1024, 1536)
    pts = []
    for i in range(300):
        a, rr = i * 137.508, 208 * math.sqrt((i + .5) / 300)
        pts.append((256 + math.cos(R(a)) * rr, 256 + math.sin(R(a)) * rr, rr))
    g.shuffle(pts)
    for x, y, rr in pts:
        k = g.random()
        col = [(p * (1 - k) + q * k) * (1.05 - .3 * (rr / 208) ** 2) for p, q in zip(rgb("#7f95c8"), rgb("#a493c9"))]
        A.flower(x, y, g.uniform(25, 31), 4, col, rgb("#d8d6bd"), 1.0, .13, vary=.08, rand=0, veins=3)
    # --- bare twigs for dead crowns
    A.tile(1536, 1536)

    def bare(x, y, a, l, w):
        pts, c = [(x, y)], a
        for k in range(5):
            c += g.uniform(-14, 14)
            pts.append((pts[-1][0] + math.sin(R(c)) * l / 5, pts[-1][1] + math.cos(R(c)) * l / 5))
            if l > 95 and k < 4:
                s = 1 if k % 2 else -1
                bare(*pts[-1], c + s * g.uniform(28, 50), l * g.uniform(.40, .52) * (1 - k * .08), w * .68)
        A.stroke(pts, max(w, 5.5), max(w * .5, 4.0), rgb("#7b7168"))
    bare(256, 0, 0, 480, 10)
    A.finish()
    return A


def png(arr):
    h, w, c = arr.shape
    raw = b"".join(b"\0" + arr[y].tobytes() for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, {3: 2, 4: 6}[c], 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 6)) + ch(b"IEND", b"")


def write_glb(path, attrs, idx, images=(), material=None, name="mesh"):
    """attrs: {"POSITION": float32 array (n, k), ...}"""
    blob, views, accs, prim = b"", [], [], {}

    def add(data, **acc):
        nonlocal blob
        blob += b"\0" * (-len(blob) % 4)
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(data)))
        blob += data
        if acc:
            accs.append(dict(bufferView=len(views) - 1, **acc))
            return len(accs) - 1
        return len(views) - 1
    for k, a in attrs.items():
        a = np.ascontiguousarray(a, np.float32)
        acc = dict(componentType=5126, count=len(a), type=f"VEC{a.shape[1]}")
        if k == "POSITION":
            acc.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        prim[k] = add(a.tobytes(), **acc)
    ii = np.ascontiguousarray(idx, np.uint32)
    p = dict(attributes=prim, indices=add(ii.tobytes(), componentType=5125, count=len(ii), type="SCALAR"))
    js = dict(asset=dict(version="2.0", generator="clean-the-world nature.py"), scene=0, scenes=[dict(nodes=[0])],
              nodes=[dict(mesh=0, name=name)], meshes=[dict(name=name, primitives=[p])])
    if images:
        js["images"] = [dict(name=n, mimeType="image/png", bufferView=add(d)) for n, d in images]
        js["textures"] = [dict(source=i) for i in range(len(images))]
        js["materials"] = [material]
        p["material"] = 0
    blob += b"\0" * (-len(blob) % 4)
    js.update(bufferViews=views, accessors=accs, buffers=[dict(byteLength=len(blob))])
    j = json.dumps(js).encode()
    j += b" " * (-len(j) % 4)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(blob)) + struct.pack("<I4s", len(j), b"JSON") + j
                + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def build_atlas():
    A = paint_atlas()
    to8 = lambda a: (np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)
    col = png(to8(np.concatenate([A.rgb, A.a[..., None]], -1)))
    dat = png(to8(A.d))
    q = np.array([[-1, 0, -1], [1, 0, -1], [1, 0, 1], [-1, 0, 1]], np.float32)
    write_glb(f"{FLORA}/leaf_atlas.glb", dict(POSITION=q, TEXCOORD_0=q[:, [0, 2]] * .5 + .5), [0, 2, 1, 0, 3, 2],
              [("color", col), ("data", dat)],
              dict(name="atlas", alphaMode="MASK", pbrMetallicRoughness=dict(baseColorTexture=dict(index=0)), emissiveTexture=dict(index=1)))
    print("ATLAS", len(col) // 1024, "kB +", len(dat) // 1024, "kB")


# ======================================================================= foliage cards
class Leaves:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.cards = []

    def card(self, piv, along, face, L, W, tile, tint=(1, 1, 1), ao=1., start=.3, sway=1., normal=None, segs=1, droop=0.,
             center=False, vee=0., taper=1., half=0, vary=.1, rand=None):
        """Quad strip from piv along `along`, its flat side towards `face`. normal bends the shading normal.
        droop curls it down along its length; vee folds it; half = +1/-1 draws only that side of the axis."""
        g = self.rng
        a = V(along).normalized()
        s = a.cross(V(face))
        s = s.normalized() if s.length > 1e-3 else a.orthogonal().normalized()
        n = s.cross(a)
        u0, v0, u1, v1 = UVT[tile]
        if not half and g.random() < .5:
            u0, u1 = u1, u0
        k = 1 + g.uniform(-vary, vary)
        tint = [min(1, c * k) for c in tint]
        rnd = g.random() if rand is None else rand
        vs, p, d = [], V(piv), a.copy()
        if center:
            p = p - a * L / 2
        cols = [(0, u0), (1, u1)] if not half else [(0, u0), (1, u1)]
        for i in range(segs + 1):
            t = i / segs
            for q, u in cols:
                off = (q - .5) * W if not half else q * W * half
                off *= 1 + (taper - 1) * t
                w = p + s * off - n * abs(off) * vee
                nn = n if normal is None else (n * .22 + V(normal) * .78)
                vs.append((w, nn.normalized() if nn.length > .01 else UP, (u, v0 + (v1 - v0) * t), ao))
            if i < segs:
                p = p + d * L / segs
                d = (d + V((0, 0, -droop / segs))).normalized()
                n = s.cross(d)
        self.cards.append((V(piv), vs, tint, start, sway, rnd))

    def export(self, path, name):
        g = self.rng
        g.shuffle(self.cards)
        P, N, C, U, U2, C0, C1, I = [], [], [], [], [], [], [], []
        for piv, vs, tint, start, sway, rnd in self.cards:
            b = len(P)
            for w, n, uv, ao in vs:
                P.append((w.x, w.z, -w.y)); N.append((n.x, n.z, -n.y)); C.append((*tint, ao)); U.append(uv)
                U2.append((piv.x, piv.z)); C0.append((-piv.y, start)); C1.append((sway, rnd))
            for i in range(len(vs) // 2 - 1):
                k = b + i * 2
                I += [k, k + 2, k + 1, k + 1, k + 2, k + 3]
        write_glb(path, dict(POSITION=np.array(P), NORMAL=np.array(N), COLOR_0=np.array(C), TEXCOORD_0=np.array(U), TEXCOORD_1=np.array(U2),
                             TEXCOORD_2=np.array(C0), TEXCOORD_3=np.array(C1)), I, name=name)
        return len(I) // 3


class Plant:
    def __init__(self, name, seed):
        self.name = f"{name}_{seed}"
        self.m = Model(self.name, seed)
        self.g = random.Random(f"{name}{seed}x")
        self.l = Leaves(f"{name}{seed}l")
        self.tips = []      # (pos, dir, level)

    def limb(self, pts, r0, r1, seg=5, bark="fabric", col=(.4, .36, .32), flute=.0, power=1., cap=True):
        """Bark-coloured tube, no extra smoothing segments."""
        n = len(pts)
        pts = [V(p) for p in pts]
        rs = [r0 + (r1 - r0) * (i / (n - 1)) ** power for i in range(n)]
        g = self.g
        verts, faces, up = [], [], V((1, 0, 0))
        ph = g.uniform(0, 9)
        for i, p in enumerate(pts):
            d = (pts[min(n - 1, i + 1)] - pts[max(0, i - 1)]).normalized()
            s = d.cross(up)
            s = s.normalized() if s.length > .1 else d.cross(V((0, 1, 0))).normalized()
            u = s.cross(d)
            up = u
            for j in range(seg):
                a = TAU * j / seg
                rr = rs[i] * (1 + flute * (1 if j % 2 else -1) * (1 - i / n)) * (1 + .06 * math.sin(i * 2.3 + j * 1.7 + ph))
                verts.append(p + (s * math.cos(a) + u * math.sin(a)) * rr)
        for i in range(n - 1):
            for j in range(seg):
                k = (j + 1) % seg
                faces.append([i * seg + j, i * seg + k, (i + 1) * seg + k, (i + 1) * seg + j])
        if cap and seg > 3:
            faces.append([(n - 1) * seg + j for j in range(seg)])
        # streaky bark: every face strip gets its own tone
        for tone in range(3):
            f = [q for i, q in enumerate(faces) if i % 3 == tone]
            if f:
                self.m.poly(verts, f, bark, [c * (.86 + .14 * tone) for c in col], smooth=True)

    def path(self, p, d, L, n, wob=.1, lift=0., pull=None):
        g, pts, p, d = self.g, [V(p)], V(p), V(d).normalized()
        for _ in range(n):
            d = d + V((g.uniform(-wob, wob), g.uniform(-wob, wob), g.uniform(-wob, wob) + lift))
            if pull is not None:
                d += V(pull)
            d.normalize()
            p = p + d * L / n
            pts.append(p)
        return pts, d

    def side(self, d, ang, az):
        d = V(d).normalized()
        o = d.orthogonal().normalized()
        o.rotate(Matrix.Rotation(az, 3, d))
        return (d * math.cos(R(ang)) + o * math.sin(R(ang))).normalized()

    def done(self):
        m = self.m
        n = len(self.l.cards)
        bpy_t = 0
        if m.tris():
            m.crush(.0)
            bmesh.ops.remove_doubles(m.parts["Body"].bm, verts=m.parts["Body"].bm.verts[:], dist=1e-4)
            bpy_t = m.tris()
            m.export(f"{FLORA}/{self.name}.glb", rays=12, angle=80, ao_dist=1.2)
        t = self.l.export(f"{FLORA}/{self.name}_leaves.glb", self.name) if n else 0
        print(f"PLANT {self.name}: wood {bpy_t} + leaves {t} = {bpy_t + t} tris")


def at(pts, f):
    q = f * (len(pts) - 1)
    i = min(len(pts) - 2, int(q))
    return pts[i].lerp(pts[i + 1], q - i), (pts[i + 1] - pts[i]).normalized()


def crown_shade(c, ext):
    """-> f(p): (soft normal, occlusion)"""
    c = V(c)

    def f(p):
        q = V(((p.x - c.x) / ext[0], (p.y - c.y) / ext[1], (p.z - c.z) / ext[2]))
        n = V((q.x, q.y, q.z + .25))
        ao = max(.0, min(1, (q.length - .25) / .75))
        ao *= .72 + .28 * max(0, min(1, q.z * .5 + .6))
        return n.normalized() if n.length > .01 else UP, .28 + .72 * ao
    return f


def broad(P, tips, shade, tile, size, count, start=(.28, .72), tint=(1, 1, 1), spread=.55, flat=.6, tw=.16, tiles=None):
    """Foliage on branch ends."""
    g, L = P.g, P.l
    for i in range(count):
        p, d = tips[i % len(tips)]
        p = p + V((g.uniform(-1, 1), g.uniform(-1, 1), g.uniform(-.8, .8))) * spread * 1.2 * (0 if i < len(tips) else 1)
        n, ao = shade(p)
        dr = (d * .7 + n * .6 + V((g.gauss(0, .5), g.gauss(0, .5), g.gauss(0, .4)))).normalized()
        face = (n * flat + UP * .35 + V((g.gauss(0, .55), g.gauss(0, .55), g.gauss(0, .55))))
        s = size * g.uniform(.65, 1.2)
        L.card(p, dr, face, s, s, tiles[i % len(tiles)] if tiles else tile, tint, ao, g.uniform(*start), 1., n, vary=.10)
    for p, d in tips:
        if g.random() < tw * 4:
            L.card(p - d * size * .3, d + V((g.gauss(0, .2), g.gauss(0, .2), g.gauss(0, .2))), (g.gauss(0, 1), g.gauss(0, 1), g.gauss(0, 1)),
                   size * 1.7, size * 1.1, "twig", (.8, .78, .76), .8, -2, .6, vary=.2)


# ----------------------------------------------------------------------- trees
def buttress_roots(P, bark, radius):
    """Sweep fluted roots out of the trunk and fork into the soil."""
    g = P.g
    for j in range(8):
        a = j * TAU / 8 + g.uniform(-.19, .19)
        radial = V((math.cos(a), math.sin(a), 0)) * radius
        tangent = UP.cross(radial) * g.uniform(-.85, .85)
        points = [radial * .44 + UP * radius * 1.7, radial * .95 + UP * radius * .65,
                  radial * 1.68 + tangent * .43 + UP * .035, radial * 2.7 + tangent,
                  radial * g.uniform(3.3, 4.7) + tangent * 1.35 - UP * .12]
        P.limb(points, radius * .56, .018, 7, "dirt", bark, .15, .79)
        P.limb([points[2], radial * 2.25 - tangent * .45, radial * 3.3 - tangent - UP * .12],
               radius * .21, .01, 5, "dirt", bark)


def elm(seed):
    P = Plant("elm", seed)
    g = P.g
    bark = (.42, .37, .32)
    H = 3.4 + g.uniform(-.3, .5)
    tr, d = P.path((0, 0, -.1), (0, 0, 1), H, 4, .04)
    tr = [V((0, 0, -.1)), V((0, 0, .25))] + tr[1:]
    P.limb(tr, .52, .36, 10, "dirt", bark, .07, .45, False)
    tips = []
    n1 = 5
    for i in range(n1):
        az = i * TAU / n1 + g.uniform(-.35, .35)
        d1 = V((math.cos(az) * .62, math.sin(az) * .62, 1))
        cut = i == 2 or (seed == 2 and i == 4)
        L1 = (3.0 if cut else 8.2 * g.uniform(.85, 1.1))
        a, e = P.path(tr[-1] - UP * .25 * (i % 3), d1, L1, 2 if cut else 5, .10, -.045)
        P.limb(a, .25, .15 if cut else .07, 6, "dirt", bark, 0, .8)
        if cut:
            tips.append((a[-1], e))
        for j in range(2 if cut else 5):
            f = .30 + .68 * j / 4
            p, dd = at(a, f)
            d2 = P.side(dd, g.uniform(35, 58), j * 2.4 + i)
            d2.z = max(d2.z, -.05)
            b, e2 = P.path(p, d2, L1 * g.uniform(.38, .55) * (1.1 - f * .4), 3, .16, .02)
            broken = g.random() < .14
            P.limb(b[:3] if broken else b, .085 * (1.2 - f * .5), .045 if broken else .022, 4, "dirt", bark)
            if broken:
                continue
            for k in range(3):
                p3, d3 = at(b, .4 + .29 * k)
                c, e3 = P.path(p3, P.side(d3, 42, k * 2.3 + j), 1.5 * g.uniform(.7, 1.2), 2, .2, -.05)
                P.limb(c, .024, .008, 3, "dirt", bark, cap=False)
                tips += [(c[1], e3), (c[2], e3)]
            tips.append((b[-1], e2))
        tips.append((a[-1], e))
    sh = crown_shade((0, 0, 8.2), (6.2, 6.2, 4.8))
    broad(P, tips, sh, "elm", 1.12, 1440, spread=.85, tint=(1, 1, 1))
    buttress_roots(P, bark, .52)
    return P


def cherry(seed):
    P = Plant("cherry", seed)
    g = P.g
    bark = (.36, .27, .25)
    # Old, low-forking orchard trees. Offset the leaders along a crooked
    # trunk so the canopy doesn't radiate from a single point.
    tr, d = P.path((0, 0, -.1), (g.uniform(-.24, .24), .12, 1), 2.65, 8, .16, .06)
    P.limb(tr, .26, .098, 11, "dirt", bark, .095, .8, False)
    tips = []
    for i in range(6):
        az = i * 2.39996 + g.uniform(-.28, .28)
        start = tr[i+3]
        rise = .52 + .18 * i + g.uniform(-.17, .17)
        a, e = P.path(start, (math.cos(az), math.sin(az), rise), g.uniform(2.7, 4.1), 7, .26, -.045)
        for j in range(2, len(a)):
            a[j].z = max(a[j].z, 1.96 + .09*j)
        P.limb(a, .14 - i*.009, .032, 7, "dirt", bark, .065, .89)
        for j in range(4):
            p, dd = at(a, .3 + .68 * j / 3)
            b, e2 = P.path(p, P.side(dd, g.uniform(35, 60), j * 2.5 + i), 1.9 * g.uniform(.6, 1.1), 3, .2, .02)
            P.limb(b, .042, .014, 4, "dirt", bark)
            for k in range(3):
                p3, d3 = at(b, .35 + .3 * k)
                c, e3 = P.path(p3, P.side(d3, 45, k * 2.1 + j), .8 * g.uniform(.6, 1.2), 2, .22, .0)
                P.limb(c, .013, .005, 3, "dirt", bark, cap=False)
                tips += [(c[1], e3), (c[2], e3)]
            tips.append((b[-1], e2))
    sh = crown_shade((0, 0, 3.4), (3.7, 3.7, 2.2))
    # An airy outer layer of individual sprays softens the outline of the crown.
    broad(P, tips, sh, "blossom", .52, 1310, (.31, .71), spread=.32, tw=.2)
    for p, direction in tips:
        normal, ao = sh(p)
        for j in range(3):
            # Late green shoots among the blossom clusters.
            if j == 0 and g.random() < .58:
                P.l.card(p, direction, normal + UP * .2, .48, .24, "elm", (.77, .91, .57),
                         ao, .72, 1.1, normal, segs=2, droop=.25, taper=.6)
            twig = (direction + V((g.uniform(-.6, .6), g.uniform(-.6, .6), -.35 * j))).normalized()
            P.l.card(p + direction * .22, twig, normal + UP * .28, g.uniform(.34, .57), .34,
                     "blossom", (1, .96, .98), ao, g.uniform(.52, .78), 1.35, normal,
                     segs=2, droop=.62, taper=.69)
    buttress_roots(P, bark, .24)
    return P


def douglas_fir(seed):
    P = Plant("douglas_fir", seed)
    g = P.g
    H = 21.0 if seed == 1 else 16.5
    bark = (.36, .28, .22)
    tr = [V((0, 0, -.1)), V((0, 0, .5))] + [V((g.uniform(-.06, .06), g.uniform(-.06, .06), H * f)) for f in (.12, .25, .4, .55, .7, .85, 1)]
    P.limb(tr, .46 if seed == 1 else .36, .03, 9, "dirt", bark, .06, .85, False)
    n = 88 if seed == 1 else 76
    for i in range(n):
        f = i / n
        z = H * (.13 + .85 * f ** .92)
        L = (H * .20) * (1 - f) ** .72 * (.55 + .45 * min(1, f * 5)) * g.uniform(.78, 1.12) + .35
        az = i * 2.39996 + g.uniform(-.2, .2)
        tilt = -.12 + f * .75
        r = .062 * (1 - f * .75)
        dead = f < .14
        broke = g.random() < .10
        a, e = P.path((0, 0, z), (math.cos(az), math.sin(az), tilt), L * (.45 if broke else 1), 3, .07, -.05 + .06 * f)
        P.limb(a, r, r * .55 if broke else .010, 3, "dirt", bark, cap=False)
        out = V((math.cos(az), math.sin(az), 0))
        m = 0 if broke and dead else max(4, int(L * 6.6 * (.35 if dead else 1)))
        for k in range(m):
            t = (.18 + .82 * (k + .5) / m) * (1 if not broke else .9)
            p, dd = at(a, min(1, t))
            s = 1 if k % 2 else -1
            sd = out.cross(UP) * s
            hang = g.uniform(.5, 1.1) if k % 3 else g.uniform(-.05, .3)
            dr = dd * .8 + sd * (.95 * (1.1 - t)) - UP * hang * (1 - f * .6)
            sz = (.62 + .55 * L / 4) * (1.15 - t * .35) * g.uniform(.85, 1.2)
            nrm = (out * (.35 + .5 * t) + UP * .75).normalized()
            P.l.card(p, dr, UP * .6 + out * .7 + sd * g.uniform(-.7, .7), sz * 1.3, sz * 1.1, "fir", (.92, 1, .95), .30 + .70 * t ** 1.2,
                     g.uniform(.26, .74), .5, nrm, 1, vary=.16)
            if k % 5 == 0:
                P.l.card(p, dd + sd * .5 - UP * .3, UP + sd * g.uniform(-1, 1), sz * 1.1, sz * .8, "twig", (.75, .72, .7), .7, -2, .4)
    for i in range(6):
        P.l.card((0, 0, H * .955 + i * .1), (math.cos(i * 2.4) * .4, math.sin(i * 2.4) * .4, 1), (math.cos(i * 2.4), math.sin(i * 2.4), .2), .9, .5, "fir", start=.5, sway=.6)
    return P


def palm_fan(seed):
    """Washingtonia robusta: very tall and thin, small round head over a skirt of dead leaves."""
    P = Plant("palm_fan", seed)
    g = P.g
    H = 17.5 if seed == 1 else 13.5
    lean = g.uniform(-.5, .5)
    tr = [V((lean * (f ** 2) * 1.6, lean * .6 * f * f, H * f)) for f in (-.005, .02, .06, .18, .32, .46, .6, .74, .87, 1)]
    P.limb(tr[:3], .42, .25, 12, "dirt", (.50, .46, .41), .04, .7, False)
    P.limb(tr[2:], .25, .17, 9, "dirt", (.52, .48, .43), .02, 1)
    for i in range(16):      # leaf scars
        z = .8 + i * (H - 1.2) / 16
        p, _ = at(tr[1:], min(1, max(0, (z / H - .02) / .98)))
        # ring positions follow the curve approximately
        f = z / H
        P.m.cyl(.262 - .08 * f, .06, (lean * f * f * 1.6, lean * .6 * f * f, z), mat="dirt", color=(.38, .34, .30), seg=9, cap=False)
    top = tr[-1]
    P.m.ball((.26, .26, .5), top + UP * .05, mat="dirt", color=(.42, .36, .28), sub=1)

    def leaf(el, az, start, tile_tint, stem=1.0, size=1.25, sway=1.0, droop=.5):
        d = V((math.cos(az) * math.cos(el), math.sin(az) * math.cos(el), math.sin(el)))
        b = top + UP * .1 + d * .15
        out = V((math.cos(az), math.sin(az), 0))
        up = UP * math.cos(el) - out * math.sin(el)
        nrm = (d * .5 + UP * .7).normalized()
        ao = .35 + .65 * max(0, min(1, el / 1.2 + .55))
        # one strip: petiole is part of the card (narrow stem tile first)
        P.l.card(b, d, up, stem, .075, "stem" if start > -1 else "dryblade", tile_tint, ao, start, sway * .5, nrm)
        q = b + d * (stem - .28)
        P.l.cards[-1] = P.l.cards[-1][:5] + (.5,)
        rnd = .5
        for s in (-1, 1):       # folded fan: two halves would split the art, so bend along the length instead
            pass
        P.l.card(q, d - UP * droop * .3, up + V((g.gauss(0, .25), g.gauss(0, .25), 0)), size, size * 1.15, "fan", tile_tint, ao, start, sway, nrm, 3, droop, rand=rnd)
        c = P.l.cards[-1]       # both grow out of the crown
        P.l.cards[-1] = (b, *c[1:])
    for i in range(46):
        f = i / 46
        el = R(82 - 112 * f ** 1.1 + g.uniform(-6, 6))
        leaf(el, i * 2.39996, .30 + .42 * g.random(), (1, 1.02, .95), g.uniform(.85, 1.2), g.uniform(1.05, 1.35))
    for i in range(60):      # skirt
        f = i / 60
        az = i * 2.39996
        out = V((math.cos(az), math.sin(az), 0))
        z = -.15 - f * 2.4
        b = top + UP * z + out * .16
        P.l.card(b, out * g.uniform(.25, .6) - UP, out + UP * .2, g.uniform(1.1, 1.5), g.uniform(.8, 1.15), "fan", (1.0, .80, .58), .45 + .4 * (1 - f), -2, .35,
                 (out + UP * .2).normalized(), 2, .25, vary=.25)
    return P


def palm_coconut(seed):
    P = Plant("palm_coconut", seed)
    g = P.g
    H = 9.0 if seed == 1 else 7.0
    ln = 2.6 if seed == 1 else 1.4
    tr = [V((ln * (1 - (1 - f) ** 1.8), .2 * math.sin(f * 3), H * f ** 1.12)) for f in [max(0, i / 11) for i in range(12)]]
    tr[0].z = -.15
    P.limb([tr[0], tr[0].lerp(tr[1], .5), tr[1]], .34, .20, 11, "dirt", (.47, .43, .38), .03, .6, False)
    P.limb(tr[1:], .20, .13, 10, "dirt", (.52, .48, .42), .0)
    for i in range(20):
        p, d = at(tr, (i + 2) / 23)
        q = d.to_track_quat("Z", "Y").to_euler()
        P.m.cyl(.212 - .0035 * i, .035, p, [math.degrees(x) for x in q], "dirt", (.36, .32, .28), 10, cap=False)
    top = tr[-1]
    P.m.ball((.2, .2, .34), top + UP * .1, mat="dirt", color=(.40, .34, .24), sub=1)

    def frond(el, az, start, L, W, tile, tint, droop, ao, sway=1.):
        d = V((math.cos(az) * math.cos(el), math.sin(az) * math.cos(el), math.sin(el)))
        out = V((math.cos(az), math.sin(az), 0))
        up = UP * math.cos(el) - out * math.sin(el)
        r = g.random()
        nrm = (UP * .8 + d * .4).normalized()
        roll = g.uniform(-.25, .25)
        up = up + out.cross(UP) * roll
        for s in (-1, 1):
            P.l.card(top + d * .1, d, up, L, W, tile, tint, ao, start, sway, nrm, 7, droop, vee=.42, half=s, rand=r, taper=.75, vary=.0)
    for i in range(26):
        f = i / 26
        frond(R(80 - 92 * f + g.uniform(-5, 5)), i * 2.39996, .28 + .42 * g.random(), g.uniform(3.6, 4.5) * (.72 + .28 * min(1, f * 3)), g.uniform(.95, 1.2),
              "pinnate", [c * g.uniform(.9, 1.08) for c in (1, 1, .92)], 1.0 + f * .7, 1 - .4 * f)
    for i in range(9):      # dead fronds hang against the trunk
        frond(R(-48 + g.uniform(-14, 10)), i * 2.39996 + .5, -2, g.uniform(2.2, 3.2), .55, "drypinnate", (.95, .88, .8), .9, .6, .5)
    for i in range(7):
        a = i * .9
        P.m.ball((.13, .13, .16), top + V((math.cos(a) * .27, math.sin(a) * .27, -.12 - .05 * (i % 2))), mat="fabric", color=(.42, .40, .20) if i % 3 else (.45, .33, .18), sub=1)
    return P


def cypress(seed):
    """Monterey cypress, pushed over by a lifetime of ocean wind (towards +X)."""
    P = Plant("cypress", seed)
    g = P.g
    bark = (.46, .41, .37)
    wind = V((.10, 0, 0))
    tr, d = P.path((0, 0, -.1), (.10, .05, 1), 3.4, 5, .12, pull=wind)
    P.limb(tr, .48, .30, 9, "dirt", bark, .10, .6, False)
    pads = []
    for i in range(8):
        az = i * TAU / 8 + g.uniform(-.3, .3)
        lee = math.cos(az)
        L = (4.8 + 2.4 * lee) * g.uniform(.8, 1.1)
        st, _ = at(tr, .55 + .45 * ((i * 3) % 8) / 7)
        a, e = P.path(st, (math.cos(az) * .7 + .25, math.sin(az) * .75, .85), L, 6, .20, -.03, wind)
        broke = lee < -.8
        P.limb(a[:4] if broke else a, .17, .09 if broke else .03, 6, "dirt", bark, 0, .8)
        if broke:
            continue
        for j in range(4):
            p, dd = at(a, .42 + .19 * j)
            b, e2 = P.path(p, P.side(dd, g.uniform(35, 60), j * 2.4 + i) + V((.25, 0, .1)), 1.7 * g.uniform(.7, 1.2), 3, .24, .02, wind)
            P.limb(b, .05, .014, 4, "dirt", bark)
            pads.append((b[-1], g.uniform(.8, 1.25)))
            c, e3 = P.path(b[1], P.side(dd, 60, j * 1.7) + V((.3, 0, 0)), 1.1, 2, .3, 0, wind)
            P.limb(c, .022, .008, 3, "dirt", bark, cap=False)
            pads.append((c[-1], g.uniform(.6, .9)))
        pads.append((a[-1], 1.2))
    n = 1480
    for i in range(n):       # foliage in flat, stepped clouds
        c, s = pads[i % len(pads)]
        a, r = g.uniform(0, TAU), math.sqrt(g.random())
        z = g.uniform(-.25, 1)
        o = V((math.cos(a) * r * 1.35, math.sin(a) * r * 1.2, .42 * (1 - r * r) * z + .05)) * s
        p = c + o
        nrm = V((o.x * .8, o.y * .8, .55 + o.z)).normalized()
        dr = V((o.x * .7 + .45 + g.gauss(0, .35), o.y * .7 + g.gauss(0, .35), .42 + g.gauss(0, .2)))
        ao = (.30 + .70 * max(0, min(1, .5 + z * .5))) * (.75 + .25 * r)
        P.l.card(p - dr.normalized() * .25, dr, nrm + V((g.gauss(0, .5), g.gauss(0, .5), g.gauss(0, .3))), .74 * g.uniform(.75, 1.2), .74, "cypress", (.95, 1, .92), ao,
                 g.uniform(.27, .74), .6, nrm, vary=.18)
    for c, s in pads:
        for k in range(2):
            P.l.card(c - V((.3, 0, .1)), (g.uniform(.1, 1), g.gauss(0, .6), g.uniform(0, .6)), (g.gauss(0, 1), g.gauss(0, 1), g.gauss(0, 1)), 1.2, 1.0, "twig", (.95, .93, .9), .8, -2, .4)
    return P


def banyan(seed):
    P = Plant("banyan", seed)
    g = P.g
    bark = (.50, .47, .43)
    fork = V((0, 0, 2.7))
    # a trunk made of fused stems
    for i in range(9):
        a = i * TAU / 9 + g.uniform(-.2, .2)
        r = g.uniform(.45, .75)
        P.limb([(math.cos(a) * r * 1.8, math.sin(a) * r * 1.8, -.15), (math.cos(a) * r, math.sin(a) * r, .6),
                (math.cos(a + .3) * r * .62, math.sin(a + .3) * r * .62, 1.7), fork + V((math.cos(a + .5) * .3, math.sin(a + .5) * .3, .2))],
               g.uniform(.24, .34), .22, 6, "fabric", bark, 0, 1, False)
    tips = []
    for i in range(7):
        az = i * TAU / 7 + g.uniform(-.25, .25)
        up = .75 if i % 2 else .38
        a, e = P.path(fork + V((math.cos(az) * .2, math.sin(az) * .2, 0)), (math.cos(az), math.sin(az), up), 7.4 * g.uniform(.85, 1.1), 6, .13, .015)
        if i == 4:
            a = a[:5]
        P.limb(a, .30, .07, 6, "fabric", bark, 0, .8)
        for k, f in enumerate((.42, .66, .86)):       # aerial roots
            p, _ = at(a, f)
            if k == i % 3 and p.z < 6.5:
                q = V((p.x + g.uniform(-.3, .3), p.y + g.uniform(-.3, .3), -.1))
                P.limb([p, p.lerp(q, .4) + V((.08, .05, 0)), p.lerp(q, .8), q], .055, .11, 5, "fabric", bark, cap=False)
            for _ in range(1):
                o = p + V((g.uniform(-.25, .25), g.uniform(-.25, .25), 0))
                P.limb([o, o + V((g.uniform(-.1, .1), g.uniform(-.1, .1), -g.uniform(.8, min(2.6, max(.9, p.z - .8)))))], .017, .006, 3, "fabric", (.46, .36, .28), cap=False)
        for j in range(4):
            p, dd = at(a, .34 + .21 * j)
            b, e2 = P.path(p, P.side(dd, g.uniform(40, 62), j * 2.5 + i), 2.8 * g.uniform(.7, 1.15), 3, .18, .03)
            P.limb(b, .095, .025, 4, "fabric", bark)
            for k in range(2):
                c, e3 = P.path(at(b, .45 + .4 * k)[0], P.side(e2, 48, k * 2.9 + j), 1.4, 2, .2, .04)
                P.limb(c, .026, .01, 3, "fabric", bark, cap=False)
                tips += [(c[1], e3), (c[2], e3)]
            tips.append((b[-1], e2))
        tips.append((a[-1], e))
    sh = crown_shade((0, 0, 5.6), (8.6, 8.6, 3.8))
    broad(P, tips, sh, "banyan", 1.25, 1110, spread=1.0, tint=(.95, 1, .95), flat=.5)
    return P


# ----------------------------------------------------------------------- plants (origin on the ground)
def shrub(seed):
    P = Plant("shrub", seed)
    g = P.g
    tips = []
    for i in range(6):
        az = i * 1.05
        a, e = P.path((math.cos(az) * .06, math.sin(az) * .06, -.03), (math.cos(az) * .7, math.sin(az) * .7, 1), .85 * g.uniform(.75, 1.15), 3, .25)
        P.limb(a, .018, .006, 3, "dirt", (.38, .32, .27), cap=False)
        for f in (.4, .65, .85, 1):
            tips.append((at(a, f)[0], P.side(e, 40, g.uniform(0, 6))))
    broad(P, tips, crown_shade((0, 0, .5), (.72, .72, .55)), "shrub", .40, 165, (.26, .62), spread=.19, tw=.13)
    return P


def fern(seed):
    P = Plant("fern", seed)
    g = P.g
    for i in range(17):
        az, f = i * 2.39996, i / 17
        el = R(72 - 42 * f)
        d = V((math.cos(az) * math.cos(el), math.sin(az) * math.cos(el), math.sin(el)))
        out = V((math.cos(az), math.sin(az), 0))
        dry = i % 5 == 4
        P.l.card(d * .03, d, UP - out * .3, .85 * g.uniform(.75, 1.1), .30, "fern", (1, .72, .45) if dry else (1, 1, 1), .75 + .25 * f, -2 if dry else g.uniform(.26, .5), .8,
                 (UP * .8 + d * .3).normalized(), 5, 1.5, vary=.14)
    return P


def reeds(seed):
    P = Plant("reeds", seed)
    g = P.g
    for i in range(46):
        a, r = g.uniform(0, TAU), .38 * math.sqrt(g.random())
        b = V((math.cos(a) * r, math.sin(a) * r, -.05))
        dry = i % 3 == 0
        h = g.uniform(1.0, 1.9) * (.62 if dry else 1)
        d = V((math.cos(a) * .16 + g.gauss(0, .08), math.sin(a) * .16 + g.gauss(0, .08), 1))
        P.l.card(b, d, (g.gauss(0, 1), g.gauss(0, 1), 0), h, .035, "dryblade" if dry else "blade", (1, 1, 1), .8, -2 if dry else g.uniform(.26, .55), 1.3,
                 (d + V((g.gauss(0, .4), g.gauss(0, .4), 0))).normalized(), 4, g.uniform(.15, .75) if not dry else 1.3, taper=.12, vary=.2)
    for i in range(6):
        a, r = g.uniform(0, TAU), .25 * math.sqrt(g.random())
        d = V((math.cos(a) * .07, math.sin(a) * .07, 1))
        b = V((math.cos(a) * r, math.sin(a) * r, 0))
        h = g.uniform(1.3, 1.75)
        P.l.card(b, d, (1, .3, 0), h, .014, "stem", (1, 1, 1), .8, .5, 1.1, None, 2, 0)
        for f in ((1, .3, 0), (-.3, 1, 0)):
            P.l.card(b + d.normalized() * (h - .05), d, f, .34, .22, "cattail", (1, 1, 1), .9, .6, 1.1, None, 1, 0)
            P.l.cards[-1] = (b, *P.l.cards[-1][1:])
    return P


def _bloom(P, b, h, d, tile, size, start, side=None, leafy=True):
    """Stem and flower head that grow together from the ground."""
    g = P.g
    r = g.random()
    for f in ((1, .3, 0), (-.3, 1, 0)):
        P.l.card(b, d, f, h, .009, "stem", (.9, 1, .8), .7, start, 1.2, UP, 1, 0, rand=r)
    top = b + V(d).normalized() * h
    if side:
        for f in ((1, .2, 0), (-.2, 1, 0)):
            P.l.card(top - UP * size * .15, d, f, size, size * .8, side, (1, 1, 1), 1, start, 1.2, UP, rand=r)
            P.l.cards[-1] = (b, *P.l.cards[-1][1:])
    if tile:
        n = (UP + V((g.gauss(0, .35), g.gauss(0, .35), 0))).normalized()
        P.l.card(top, n.orthogonal(), n, size, size, tile, (1, 1, 1), 1, start, 1.2, n, center=True, rand=r)
        P.l.cards[-1] = (b, *P.l.cards[-1][1:])


def _tuft(P, n, rad, h, start=(.26, .5)):
    g = P.g
    for i in range(n):
        a, r = g.uniform(0, TAU), rad * math.sqrt(g.random())
        d = V((math.cos(a) * .4 + g.gauss(0, .15), math.sin(a) * .4 + g.gauss(0, .15), 1))
        P.l.card((math.cos(a) * r, math.sin(a) * r, -.02), d, (g.gauss(0, 1), g.gauss(0, 1), .1), h * g.uniform(.6, 1.2), .014, "blade", (1, 1, 1), .75, g.uniform(*start), 1.1,
                 (UP + d * .2).normalized(), 2, .7, taper=.15, vary=.2)


def flowers_wild(seed):
    P = Plant("flowers_wild", seed)
    g = P.g
    _tuft(P, 34, .42, .34)
    for i in range(24):
        a, r = g.uniform(0, TAU), .45 * math.sqrt(g.random())
        b = V((math.cos(a) * r, math.sin(a) * r, -.01))
        d = V((math.cos(a) * .12, math.sin(a) * .12, 1))
        k = i % 6
        st = g.uniform(.55, .78)
        if k in (0, 3):
            _bloom(P, b, g.uniform(.28, .46), d, "daisy", .062, st)
        elif k == 1:
            _bloom(P, b, g.uniform(.25, .42), d, "aster", .055, st)
        elif k in (2, 5):
            _bloom(P, b, g.uniform(.2, .36), d, "butter", .042, st)
        else:
            _bloom(P, b, g.uniform(.24, .36), d, None, .22, st, "lupine")
    return P


def flowers_poppy(seed):
    P = Plant("flowers_poppy", seed)
    g = P.g
    _tuft(P, 30, .40, .22)
    for i in range(22):
        a, r = g.uniform(0, TAU), .42 * math.sqrt(g.random())
        b = V((math.cos(a) * r, math.sin(a) * r, -.01))
        d = V((math.cos(a) * .15, math.sin(a) * .15, 1))
        _bloom(P, b, g.uniform(.2, .36), d, "poppy" if i % 3 else None, .078, g.uniform(.55, .78), "poppy_side" if i % 3 == 0 else None)
    return P


def ivy_patch(seed):
    P = Plant("ivy_patch", seed)
    g = P.g
    for i in range(60):
        a, r = g.uniform(0, TAU), .95 * math.sqrt((i + .5) / 60)
        p = V((math.cos(a) * r, math.sin(a) * r, .05 + .16 * (1 - r) + g.uniform(0, .05)))
        n = V((math.cos(a) * .35 + g.gauss(0, .22), math.sin(a) * .35 + g.gauss(0, .22), 1)).normalized()
        P.l.card(p, n.orthogonal(), n, .56 * g.uniform(.8, 1.2), .56, "ivy", (1, 1, 1), .55 + .45 * g.random(), .26 + .4 * r * g.uniform(.7, 1.1), .25, n, center=True, vary=.2)
    for i in range(7):       # dry runners, all that is left when the place is dead
        a = i * .9
        pts, _ = P.path((0, 0, .02), (math.cos(a), math.sin(a), .05), g.uniform(.6, .95), 4, .35, -.06)
        for q in pts:
            q.z = max(q.z, .012)
        P.limb(pts, .009, .004, 3, "dirt", (.36, .30, .25), cap=False)
    return P


def lily_pads(seed):
    """Origin on the water surface."""
    P = Plant("lily_pads", seed)
    g = P.g
    pts = []
    for _ in range(400):
        a, r = g.uniform(0, TAU), 1.05 * math.sqrt(g.random())
        p, s = V((math.cos(a) * r, math.sin(a) * r, 0)), g.uniform(.17, .30)
        if all((p - q).length > (s + t) * .9 for q, t in pts):
            pts.append((p, s))
    for i, (p, s) in enumerate(pts):
        a = g.uniform(0, TAU)
        n = V((g.gauss(0, .02), g.gauss(0, .02), 1))
        P.l.card(p + UP * (.012 + .004 * (i % 3)), (math.cos(a), math.sin(a), 0), n, s * 2, s * 2, "pad" if i % 4 else "pad2", (1, 1, 1), 1, g.uniform(.3, .6), .12, UP, center=True, vary=.12)
        if i % 5 == 1:
            q = p + V((s * .9, s * .5, .05))
            P.l.card(q, (1, 0, 0), UP, .24, .24, "lily", (1, 1, 1), 1, g.uniform(.6, .8), .15, UP, center=True)
            for b in range(3):
                z = b * 1.05
                P.l.card(q - UP * .02, UP, (math.cos(z), math.sin(z), 0), .11, .20, "poppy_side", (1, .75, .95), 1, g.uniform(.6, .8), .15, UP)
    return P


def hydrangea(seed):
    P = Plant("hydrangea", seed)
    g = P.g
    sh = crown_shade((0, 0, .45), (.75, .75, .6))
    for i in range(5):
        a = i * 1.26
        st, _ = P.path((0, 0, -.03), (math.cos(a) * .6, math.sin(a) * .6, 1), .75, 2, .2)
        P.limb(st, .012, .007, 3, "dirt", (.42, .35, .28), cap=False)
    pts = [V((math.cos(i * 2.39996) * math.sqrt((i + .5) / 118) * .72, math.sin(i * 2.39996) * math.sqrt((i + .5) / 118) * .72, 0)) for i in range(118)]
    for p in pts:
        r = p.length / .72
        p.z = .12 + .74 * math.sqrt(max(0, 1 - r * r)) * g.uniform(.72, 1)
        n, ao = sh(p)
        d = V((n.x + g.gauss(0, .35), n.y + g.gauss(0, .35), .05))
        P.l.card(p, d, UP + n * .4, .25 * g.uniform(.8, 1.2), .19, "bigleaf", (1, 1, 1), ao, g.uniform(.27, .6), .5, (n + UP * .4).normalized(), 1, .5, vary=.16)
    for i in range(13):
        a, r = i * 2.39996, math.sqrt((i + .5) / 13)
        c = V((math.cos(a) * r * .62, math.sin(a) * r * .62, .20 + .74 * math.sqrt(max(0, 1 - r * r * .8))))
        n, _ = sh(c)
        t = g.uniform(.6, .8)
        s = g.uniform(.20, .27)
        P.l.card(c + n * .07, n.orthogonal(), n, s, s, "hydrangea", (1, 1, 1), 1, t, .5, n, center=True, rand=.5)
        for q in range(2):     # rim cards give the ball its side view
            o = n.orthogonal()
            o.rotate(Matrix.Rotation(q * math.pi / 2, 3, n))
            P.l.card(c + n * .02, n, o, s * .85, s, "hydrangea", (.88, .88, .92), .85, t, .5, n, center=True, rand=.5)
    return P


def meadow(seed):
    """Single small flowers that scatter_grass sprinkles between the blades."""
    P = Plant("meadow", seed)
    g = P.g
    t, s = [("daisy", .06), ("butter", .045), ("aster", .055), ("poppy", .075)][seed - 1]
    for i in range(5):
        a, r = g.uniform(0, TAU), .3 * math.sqrt(g.random())
        _bloom(P, V((math.cos(a) * r, math.sin(a) * r, -.01)), g.uniform(.22, .4), V((math.cos(a) * .15, math.sin(a) * .15, 1)), t, s * g.uniform(.85, 1.2), g.uniform(.66, .85))
    return P


TREES = dict(elm=elm, cherry=cherry, douglas_fir=douglas_fir, palm_fan=palm_fan, palm_coconut=palm_coconut, cypress=cypress, banyan=banyan)
PLANTS = dict(shrub=shrub, fern=fern, reeds=reeds, flowers_wild=flowers_wild, flowers_poppy=flowers_poppy, ivy_patch=ivy_patch, lily_pads=lily_pads, hydrangea=hydrangea)

# ======================================================================= fauna
# Part names drive the vertex shader: Head, Tail, Leg* + Shin*, Wing* (spread, for flight), Fold (closed wings).
class Beast(Model):
    def __init__(self, name, col):
        super().__init__(name)
        self.fn = col if callable(col) else (lambda p: col)

    def _paint(self, vs, fn):
        lay = self.cur.col
        for v in vs:
            c = fn(v.co)
            for l in v.link_loops:
                l[lay] = (*[max(0, min(1, x)) for x in c], 1)

    def loft(self, st, x=0., seg=8, fn=None, gloss=.12, mat="fabric", cap=True):
        """st: [(y, z, width, height)]: elliptical sections along a path in the YZ plane."""
        V_, F, n = [], [], len(st)
        for i, s in enumerate(st):
            y, z, w, h = s[:4]
            xx = s[4] if len(s) > 4 else x
            a, b = st[max(0, i - 1)], st[min(n - 1, i + 1)]
            t = V((0, b[0] - a[0], b[1] - a[1]))
            t = t.normalized() if t.length > 1e-6 else V((0, 1, 0))
            up = V((1, 0, 0)).cross(t)
            for j in range(seg):
                k = TAU * (j + .5) / seg
                V_.append(V((xx + math.cos(k) * w / 2, y, z)) + up * math.sin(k) * h / 2)
        for i in range(n - 1):
            for j in range(seg):
                k = (j + 1) % seg
                F.append([i * seg + j, i * seg + k, (i + 1) * seg + k, (i + 1) * seg + j][::-1])
        if cap:
            F.append([j for j in range(seg)])
            F.append([(n - 1) * seg + j for j in range(seg)][::-1])
        vs = self.poly(V_, F, mat, (.5, .5, .5), smooth=True, gloss=gloss)
        self._paint(vs, fn or self.fn)
        return vs

    def flat(self, pts, faces, fn=None, gloss=.05):
        """Thin sheet; the shader draws both sides."""
        vs = self.poly(pts, faces, "fabric", (.5, .5, .5), smooth=True, gloss=gloss)
        self._paint(vs, fn or self.fn)

    def eyes(self, x, y, z, r, col=(.03, .025, .02), ring=None):
        for s in (-1, 1):
            if ring:
                self.ball((r * .5, r * 1.35, r * 1.35), (s * (x - r * .25), y, z), color=ring, sub=1, gloss=.5)
            self.ball((r * .7, r, r), (s * x, y, z), color=col, sub=1, gloss=.95)

    def done(self):
        n = self.tris()
        self.export(f"{FAUNA}/{self.name}.glb", rays=14, angle=70, ground=False)
        print(f"ANIMAL {self.name}: {n} tris")


mix = lambda a, b, t: [x + (y - x) * max(0, min(1, t)) for x, y in zip(a, b)]


def bird(name, L, W, legs, head, bill, span, chord, tail, col, wing=None, fold=None, leg_col=(.2, .18, .16), eye=(.03, .02, .02), eye_r=None,
         fingers=0, sweep=.12, neck_piv=(.34, .16), eye_at=None, beard=None, H=1.05, web=False, leg_r=.022, ring=None, tail_col=None, bill_col=None):
    """All proportions in body lengths L (chest to rump), then scaled to metres.
    head = [(y, z, w, h)] from the shoulders to the bill root; bill = [(y, z, w, h)] continuing it."""
    m = Beast(name, col)
    z0 = legs + W * H * .42
    S = lambda st: [(y * L, z0 + z * L, w * L, h * L) for y, z, w, h in st]
    w = W / L
    m.loft(S([(-.60, .02, w * .16, w * .10), (-.50, .01, w * .42, w * .34), (-.34, -.01, w * .74, w * .72), (-.10, -.02, w * .97, w * .98 * H), (.14, 0, w, w * 1.02 * H),
              (.33, .05, w * .80, w * .86 * H), (.45, .11, w * .48, w * .56)]), seg=10)
    piv = (0, neck_piv[0] * L, z0 + neck_piv[1] * L)
    m.part("Head", piv)
    m.loft(S(head), seg=8)
    bc = bill_col or (lambda p: (.09, .085, .08))
    m.loft(S(bill), seg=6, fn=bc if callable(bc) else (lambda p: bc), gloss=.5)
    k = head[-3]
    e = eye_at or (k[0] + .02, k[1] + k[3] * .12, k[2] * .46)
    m.eyes(e[2] * L, e[0] * L, z0 + e[1] * L, (eye_r or .022) * L, eye, ring)
    if beard:
        beard(m, L, z0)
    # tail fan
    m.part("Tail", (0, -.52 * L, z0 + .02 * L))
    tl, tw, fork = tail
    pts, F = [], []
    n = 6
    for i in range(n + 1):
        q = i / n * 2 - 1
        pts += [(q * .06 * L, -.46 * L, z0 + .035 * L - abs(q) * .01 * L), (q * tw * .75 * L, (-.52 - tl * .6) * L, z0 + (.02 - .03 * abs(q)) * L),
                (q * tw * L, (-.52 - tl * (1 + fork * (abs(q) - .5) * 2) * (1 - .10 * q * q)) * L, z0 + (.01 - .05 * abs(q)) * L)]
    for i in range(n):
        for j in range(2):
            F.append([i * 3 + j, i * 3 + j + 1, i * 3 + j + 4, i * 3 + j + 3])
    m.flat(pts, F, tail_col)
    # legs
    for s, T in ((-1, "L"), (1, "R")):
        x = s * w * .24 * L
        m.part("Leg" + T, (x, -.04 * L, legs + W * .06))
        r = leg_r * L
        lc = lambda p: leg_col
        m.loft([(-.02 * L, legs + W * .10, r * 5, r * 6), (-.05 * L, legs * .84, r * 2.4, r * 2.6)], x, 6)
        m.loft([(-.05 * L, legs * .88, r * 1.6, r * 1.6), (-.09 * L, legs * .48, r * 1.7, r * 1.7), (-.03 * L, r * .8, r * 1.3, r * 1.3)], x, 5, lc)
        for a in ((-28, 0, 28, 180)):
            f = (.16 if a != 180 else .09) * L * (1.0 if not web else 1.1)
            dx, dy = math.sin(R(a)) * f, math.cos(R(a)) * f
            m.flat([(x - r * .8, -.03 * L, r), (x + r * .8, -.03 * L, r), (x + dx, -.03 * L + dy, r * .3), (x + dx * .5, -.03 * L + dy * .5, r * 1.6)],
                   [[0, 1, 3], [1, 2, 3], [2, 0, 3]], lc)
        if web:
            p = [(x + math.sin(R(a)) * .17 * L, (-.03 + math.cos(R(a)) * .17) * L, r * .6) for a in (-28, 0, 28)]
            m.flat([(x, -.03 * L, r), *p], [[0, 2, 1], [0, 3, 2]], lc)
    # spread wings: arm, hand, separate finger feathers
    wf = wing or (lambda t, c: col(V((.3, 0, z0 + .1))) if callable(col) else col)
    half = span / 2
    for s, T in ((-1, "L"), (1, "R")):
        x0 = w * .36 * L
        m.part("Wing" + T, (s * x0, .18 * L, z0 + .20 * W))
        pts, F, cols = [], [], []
        N = 7
        for i in range(N + 1):
            t = i / N
            x = x0 + (half - x0) * t * (1 if not fingers else .80)
            lead = (.27 + .10 * math.sin(min(1, t / .42) * math.pi / 2) - max(0, t - .42) * sweep * 4.5) * L
            c = chord * (1 - .10 * t if t < .5 else (.95 - .62 * ((t - .5) / .5) ** (2.4 if fingers else 1.5) * (.55 if fingers else 1.45)))
            c = max(c, chord * .06)
            for j, (cy, cz) in enumerate(((0, 0), (.28, .075), (.66, .045), (1, 0))):
                pts.append((s * x, lead - c * cy, z0 + .20 * W + cz * chord * (1 - .5 * t)))
                cols.append(wf(t, cy))
        for i in range(N):
            for j in range(3):
                q = [i * 4 + j, i * 4 + j + 1, i * 4 + j + 5, i * 4 + j + 4]
                F.append(q if s < 0 else q[::-1])
        tipx, tl_ = x, lead
        for f in range(fingers):
            a = R(4 + f * 15)
            fl = half * .24 * (1 - .09 * abs(f - 1.5))
            b = V((s * tipx * .985, tl_ - c * (f + .35) / fingers, z0 + .20 * W + .02 * chord))
            d = V((s * math.cos(a), -math.sin(a), .10))
            o = V((s * math.sin(a), math.cos(a), 0)) * chord * .075
            i = len(pts)
            pts += [b + o * .8, b - o * .8, b + d * fl * .6 + o, b + d * fl * .6 - o, b + d * fl]
            cols += [wf(1, .5)] * 5
            F += [[i, i + 1, i + 3, i + 2], [i + 2, i + 3, i + 4]]
        vs = m.poly(pts, F, "fabric", (.5, .5, .5), smooth=True, gloss=.05)
        lay = m.cur.col
        for v, c in zip(vs, cols):
            for l in v.link_loops:
                l[lay] = (*c, 1)
    # closed wings hug the flanks
    m.part("Fold", (0, 0, z0))
    for s in (-1, 1):
        st = [(.30, .08, .05), (.16, .07, .22), (-.10, .055, .30), (-.36, .04, .21), (-.60, .025, .10), (-.74, .012, .02)]
        pts, F = [], []
        for y, zc, h in st:
            u = max(0, 1 - ((y - .08) / .66) ** 2)
            xo = (w * .50 * math.sqrt(u) + .016) * L
            pts += [(s * xo * .60, y * L, z0 + (zc + h * w * .95 + .03) * L), (s * (xo + .012 * L), y * L, z0 + (zc + h * w * .25) * L), (s * xo * .93, y * L, z0 + (zc - h * w * .95) * L)]
        cols = []
        for i, (y, zc, h) in enumerate(st):
            t = i / (len(st) - 1)
            cols += [wf(t * .95, .15 + .3 * t), wf(t * .95, .45), wf(t * .95, .85)]
        for i in range(len(st) - 1):
            for j in range(2):
                q = [i * 3 + j, i * 3 + j + 1, i * 3 + j + 4, i * 3 + j + 3]
                F.append(q if s > 0 else q[::-1])
        vs = m.poly(pts, F, "fabric", (.5, .5, .5), smooth=True, gloss=.08)
        lay = m.cur.col
        for v, c in zip(vs, cols):
            for l in v.link_loops:
                l[lay] = (*c, 1)
    return m


def crow():
    c = lambda p: (.085, .085, .10)
    return bird("crow", .30, .145, .10, [(.28, .10, .34, .36), (.42, .20, .30, .32), (.53, .27, .26, .27), (.61, .29, .23, .23), (.68, .28, .14, .15)],
                [(.66, .28, .10, .11), (.78, .268, .07, .085), (.88, .24, .012, .02)], .92, .19, (.46, .15, .0), c, lambda t, k: mix((.095, .095, .115), (.06, .06, .07), k), fingers=5, leg_col=(.07, .07, .07))


def gull():
    W = (.90, .90, .88)
    c = lambda p: mix(W, (.62, .64, .67), (p.z - .20) * 16) if p.y < .13 else W
    wf = lambda t, k: (.10, .10, .11) if t > .80 else mix((.60, .62, .66), (.86, .86, .86), (k - .75) * 5)
    return bird("gull", .38, .155, .11, [(.28, .10, .32, .34), (.42, .19, .27, .29), (.53, .26, .25, .25), (.60, .27, .22, .21), (.67, .26, .12, .13)],
                [(.65, .26, .09, .09), (.78, .25, .055, .085), (.86, .222, .012, .02)], 1.32, .17, (.30, .16, 0), c, wf, leg_col=(.80, .56, .50), bill_col=lambda p: (.85, .62, .14) if p.y < .29 else (.72, .24, .10),
                eye=(.12, .11, .05), sweep=.16, web=True, tail_col=lambda p: W)


def pigeon():
    def c(p):
        if p.y > .085:
            return mix((.20, .30, .27), (.33, .26, .36), math.sin(p.z * 120) * .5 + .5) if p.z < .20 else (.36, .39, .44)
        return mix((.52, .55, .60), (.42, .45, .50), p.z * 6)

    def wf(t, k):
        return (.17, .17, .19) if (.52 < k < .70 or k > .95) and t < .75 else mix((.60, .62, .66), (.36, .37, .41), (t - .6) * 3)
    return bird("pigeon", .21, .125, .055, [(.24, .10, .46, .50), (.36, .24, .34, .36), (.44, .36, .24, .25), (.51, .40, .21, .20), (.58, .39, .11, .12)],
                [(.56, .39, .07, .07), (.64, .38, .05, .05), (.70, .36, .01, .015)], .66, .135, (.42, .16, 0), c, wf, leg_col=(.62, .28, .26), eye=(.75, .30, .08), sweep=.15, tail_col=lambda p: (.16, .17, .19) if p.y < -.185 else (.46, .49, .54))


def songbird():
    """American robin proportions; the breast is white-ish so the instance colour can make other species."""
    def c(p):
        if p.y > .055 and p.z > .078:
            return (.17, .16, .16)
        return mix((.58, .29, .16), (.36, .34, .31), (p.z - .057) * 60) if p.y > -.025 else mix((.80, .77, .72), (.36, .34, .31), (p.z - .052) * 60)
    return bird("songbird", .115, .062, .032, [(.24, .12, .40, .42), (.36, .24, .36, .38), (.46, .34, .33, .33), (.54, .36, .28, .27), (.62, .35, .14, .15)],
                [(.60, .35, .10, .09), (.70, .345, .05, .05), (.78, .33, .01, .01)], .36, .078, (.50, .14, 0), c, lambda t, k: mix((.36, .34, .31), (.22, .21, .20), k), leg_col=(.45, .33, .24),
                bill_col=(.78, .58, .20), eye_r=.028, leg_r=.016, sweep=.1)


def duck():
    """Mallard drake. Swims with its legs under water."""
    def c(p):
        if p.y > .165 and p.z > .245:
            return (.09, .24, .15)
        if p.y > .150 and p.z > .225:
            return (.86, .86, .83)
        if p.y > .085:
            return (.30, .17, .11)
        return (.09, .09, .09) if p.y < -.165 else mix((.72, .71, .68), (.55, .53, .49), (p.z - .12) * 9)

    def wf(t, k):
        return (.16, .22, .48) if .28 < t < .55 and .55 < k < .9 else mix((.47, .42, .36), (.40, .38, .36), t)
    return bird("duck", .36, .20, .055, [(.30, .10, .36, .34), (.40, .24, .25, .27), (.46, .38, .20, .22), (.52, .46, .22, .22), (.60, .47, .20, .19), (.67, .45, .12, .12)],
                [(.65, .45, .10, .08), (.76, .43, .10, .045), (.86, .415, .105, .03), (.90, .412, .05, .015)], .90, .135, (.24, .13, 0), c, wf, leg_col=(.85, .42, .12), bill_col=(.70, .64, .20), web=True,
                tail_col=lambda p: (.84, .83, .80), eye_r=.018, sweep=.16)


def pelican():
    G = (.42, .39, .36)

    def c(p):
        if p.z > .56:
            return (.88, .84, .68)
        return (.90, .88, .82) if p.y > .235 and p.z > .30 else mix((.27, .24, .22), G, (p.z - .2) * 5)

    def pouch(m, L, z0):
        m.loft([(y * L, z0 + z * L, w * L, h * L) for y, z, w, h in ((.60, .56, .09, .06), (.72, .485, .085, .10), (.92, .42, .07, .09), (1.12, .37, .03, .03))], seg=6, fn=lambda p: (.45, .36, .27), gloss=.3)
    return bird("pelican", .62, .27, .15, [(.30, .10, .26, .30), (.42, .20, .15, .20), (.44, .38, .115, .135), (.40, .52, .11, .12), (.44, .62, .125, .13), (.53, .635, .14, .13), (.61, .60, .10, .10)],
                [(.59, .60, .075, .065), (.85, .50, .055, .035), (1.14, .385, .045, .025), (1.18, .35, .02, .02)], 2.15, .30, (.18, .13, 0), c, lambda t, k: mix(G, (.17, .155, .15), max(t - .45, k - .55) * 3), leg_col=(.20, .20, .20),
                bill_col=(.66, .60, .48), beard=pouch, web=True, fingers=5, sweep=.12, eye=(.75, .70, .55), eye_r=.014)


def parrot():
    """Red-masked parakeet, San Francisco's adopted wild flock."""
    G = (.22, .47, .13)

    def c(p):
        return (.74, .12, .09) if p.y > .076 and p.z > .115 else mix((.40, .56, .16), G, (p.z - .06) * 16)
    return bird("parrot", .165, .088, .036, [(.26, .12, .40, .44), (.38, .26, .36, .38), (.47, .36, .33, .35), (.55, .38, .29, .31), (.62, .36, .18, .22)],
                [(.60, .38, .15, .17), (.70, .355, .12, .15), (.73, .27, .03, .06)], .54, .105, (.95, .10, -.35), c, lambda t, k: mix(G, (.12, .30, .10), max(t - .3, k - .4)) if not (t < .35 and k < .2) else (.72, .14, .08),
                leg_col=(.38, .33, .29), bill_col=(.80, .74, .60), eye=(.05, .04, .03), ring=(.88, .86, .80), sweep=.17)


def flamingo():
    P, D = (.90, .47, .42), (.86, .36, .31)
    c = lambda p: mix(D, P, (p.z - .55) * 3)
    return bird("flamingo", .42, .22, .66, [(.32, .06, .30, .32), (.46, .15, .15, .18), (.56, .34, .095, .105), (.52, .60, .08, .085), (.42, .82, .078, .082), (.42, 1.02, .078, .085), (.50, 1.14, .09, .10), (.60, 1.14, .13, .13), (.68, 1.08, .09, .10)],
                [(.66, 1.09, .075, .085), (.75, 1.02, .065, .08), (.79, .90, .04, .06), (.78, .83, .012, .02)], 1.45, .21, (.14, .12, 0), c,
                lambda t, k: (.07, .06, .06) if k > .72 or t > .85 else (.84, .30, .24), leg_col=(.86, .45, .42), bill_col=lambda p: (.08, .07, .07) if p.z < 1.13 else (.90, .78, .72), web=True,
                eye=(.80, .70, .30), eye_r=.014, leg_r=.017, neck_piv=(.36, .10), fingers=4)


def heron():
    G = (.47, .52, .58)

    def c(p):
        if p.z > .98:
            return (.10, .11, .14) if p.z > 1.045 and p.y < .26 else (.88, .88, .87)
        return mix((.78, .76, .74), (.62, .58, .58), (p.z - .8) * 4) if p.y > .16 else G

    def plume(m, L, z0):
        m.loft([(.42 * L, z0 + 1.02 * L, .03 * L, .03 * L), (.26 * L, z0 + .97 * L, .015 * L, .02 * L), (.12 * L, z0 + .90 * L, .004 * L, .004 * L)], seg=4, fn=lambda p: (.08, .08, .10))
    return bird("heron", .46, .20, .50, [(.32, .08, .28, .32), (.44, .16, .17, .22), (.55, .32, .10, .13), (.50, .52, .08, .095), (.38, .70, .075, .085), (.36, .88, .08, .09), (.44, .99, .10, .105), (.54, 1.01, .115, .11), (.62, 1.0, .075, .075)],
                [(.60, 1.0, .06, .06), (.80, .975, .035, .036), (.98, .95, .006, .008)], 1.80, .30, (.20, .13, 0), c, lambda t, k: mix(G, (.15, .16, .19), max(k - .55, t - .55) * 3), leg_col=(.33, .30, .24),
                bill_col=(.74, .58, .22), eye=(.85, .70, .16), eye_r=.015, leg_r=.016, beard=plume, neck_piv=(.36, .10), fingers=5)


def eagle():
    B = (.20, .145, .10)
    c = lambda p: (.90, .89, .85) if p.y > .185 else mix((.17, .12, .085), B, (p.z - .2) * 6)
    return bird("eagle", .52, .25, .13, [(.28, .09, .36, .38), (.40, .18, .29, .32), (.50, .26, .25, .27), (.58, .28, .22, .22), (.65, .27, .13, .15)],
                [(.63, .275, .10, .12), (.73, .27, .07, .11), (.78, .22, .035, .06), (.78, .175, .008, .015)], 2.10, .36, (.36, .24, 0), c, lambda t, k: mix(B, (.115, .085, .065), k), leg_col=(.80, .62, .18), bill_col=(.86, .66, .18),
                fingers=6, sweep=.06, tail_col=lambda p: (.90, .89, .85), eye=(.80, .70, .30), eye_r=.016, leg_r=.03)


def kite():
    B = (.32, .235, .165)
    c = lambda p: mix((.38, .28, .19), B, (p.z - .13) * 8) if p.y < .15 else (.44, .37, .30)
    return bird("kite", .36, .155, .08, [(.28, .09, .34, .36), (.40, .17, .28, .30), (.50, .24, .25, .26), (.57, .26, .21, .21), (.64, .25, .12, .14)],
                [(.62, .255, .09, .10), (.70, .245, .06, .085), (.74, .20, .02, .04)], 1.48, .24, (.56, .20, .24), c,
                lambda t, k: (.55, .47, .38) if .58 < t < .75 and k > .4 else mix(B, (.14, .105, .08), max(k - .4, t - .5) * 1.8), leg_col=(.72, .60, .22), bill_col=(.13, .12, .12), fingers=6, sweep=.11, eye=(.25, .15, .08))


def quad(name, body, head, hpiv, legs, col, tail, ears, eye, nose=None, seg=10, extra=None):
    """legs = dict(f=(x, [(y, z, w, h)...upper], [...shin]), b=...)"""
    m = Beast(name, col)
    m.loft(body, seg=seg)
    m.part("Head", (0, *hpiv))
    m.loft(head, seg=8)
    if nose:
        y, z, r = nose
        m.ball((r, r * .7, r * .7), (0, y, z), color=(.05, .045, .045), sub=1, gloss=.6)
    m.eyes(*eye)
    for s in (-1, 1):
        x, y, z, L, w, out, back = ears
        b = V((s * x, y, z))
        d = V((s * out, -back, 1)).normalized()
        o = V((0, 1, 0)).cross(d) * w * .5
        f = V((0, 1, 0)) * w * .22
        pts = [b - o * .6, b + o * .6, b + d * L * .5 - o, b + d * L * .5 + o, b + d * L, b + d * L * .45 - f, b - f]
        inner = lambda p: mix(m.fn(p), (.62, .47, .42), .45)
        m.flat(pts, [[0, 1, 3, 2], [2, 3, 4]], inner)
        m.flat(pts, [[6, 0, 2, 5], [1, 6, 5, 3], [2, 4, 5], [4, 3, 5]])
    if tail:
        m.part("Tail", (0, tail[0][0], tail[0][1]))
        m.loft(tail, seg=7)
    for E, (x, up, lo) in legs.items():
        for s, T in ((-1, "L"), (1, "R")):
            n = E.upper() + T
            m.part("Leg" + n, (s * x * .9, up[0][0], up[0][1]))
            m.loft([(*p, s * (x - (.35 * p[2] if i == 0 else 0))) for i, p in enumerate(up)], seg=6)
            m.part("Shin" + n, (s * x, lo[0][0], lo[0][1]), "Leg" + n)
            m.loft([(*p, s * x) for p in lo], seg=6)
    if extra:
        extra(m)
    return m


def deer():
    """Columbian black-tailed doe."""
    T, D, Lt = (.47, .35, .245), (.36, .265, .19), (.80, .74, .66)

    def c(p):
        if p.z < .06:
            return (.09, .08, .07)
        if p.y > .62 and p.z > .9:       # head: dark brow, pale muzzle ring
            if p.y > .88:
                return (.16, .13, .11) if p.y > .925 else (.66, .60, .54)
            return mix(T, D, (p.z - 1.16) * 8)
        if .5 < p.z < .66 and abs(p.x) < .09 and -.4 < p.y < .3:
            return Lt
        if p.y < -.47 and .62 < p.z < .92:
            return Lt
        if p.z < .5:
            return mix(T, D, .35 - p.z)
        return mix(T, D, (p.z - .82) * 5)
    return quad("deer",
                [(-.54, .80, .10, .16), (-.48, .80, .23, .32), (-.34, .79, .29, .37), (-.12, .77, .30, .38), (.10, .76, .30, .40), (.28, .78, .27, .40), (.40, .83, .19, .32), (.47, .87, .10, .18)],
                [(.30, .85, .18, .32), (.42, .94, .145, .24), (.53, 1.05, .115, .175), (.60, 1.14, .108, .15), (.65, 1.20, .128, .155), (.73, 1.20, .128, .145), (.81, 1.165, .088, .105), (.90, 1.125, .062, .074), (.945, 1.11, .04, .045)],
                (.36, .86), dict(f=(.085, [(.27, .74, .10, .17), (.25, .60, .075, .10), (.26, .42, .045, .055)], [(.26, .44, .044, .052), (.255, .25, .030, .034), (.25, .09, .032, .038), (.27, .0, .044, .062)]),
                                 b=(.09, [(-.36, .78, .13, .30), (-.33, .62, .11, .20), (-.42, .47, .05, .075), (-.47, .42, .042, .058)], [(-.465, .44, .044, .06), (-.44, .25, .031, .037), (-.42, .09, .033, .038), (-.40, .0, .045, .062)])),
                c, [(-.53, .88, .06, .05), (-.58, .80, .07, .045), (-.60, .72, .035, .02)], (.045, .67, 1.255, .17, .085, .95, .25), (.060, .745, 1.215, .016), (.948, 1.117, .021))


def fox():
    O, Wt, K = (.52, .285, .15), (.86, .82, .76), (.10, .085, .08)

    def c(p):
        if p.y < -.70:
            return Wt
        if p.y > .27 and p.z > .30:
            return Wt if p.z < .392 - (p.y - .40) * .28 and p.y > .30 else O
        if p.z < .19:
            return mix(K, O, (p.z - .14) * 14)
        return mix(Wt, O, (p.z - .245) * 14) if p.y > .1 else mix((.42, .25, .15), O, (p.z - .24) * 7)
    return quad("fox",
                [(-.33, .335, .07, .08), (-.28, .33, .13, .15), (-.16, .32, .145, .165), (.0, .315, .14, .17), (.14, .32, .145, .185), (.22, .335, .12, .165), (.28, .355, .07, .10)],
                [(.20, .35, .115, .15), (.27, .39, .10, .12), (.32, .42, .125, .115), (.37, .425, .13, .115), (.42, .41, .085, .075), (.48, .392, .042, .042), (.525, .385, .022, .024)],
                (.22, .35), dict(f=(.052, [(.16, .32, .06, .10), (.155, .24, .042, .055), (.16, .16, .030, .034)], [(.16, .17, .029, .033), (.155, .06, .024, .026), (.165, .015, .032, .045), (.18, .0, .030, .040)]),
                                 b=(.055, [(-.22, .32, .075, .15), (-.20, .23, .06, .09), (-.27, .15, .030, .036)], [(-.268, .16, .030, .036), (-.255, .06, .024, .026), (-.24, .015, .032, .045), (-.225, .0, .030, .040)])),
                c, [(-.31, .345, .05, .05), (-.40, .30, .085, .085), (-.54, .235, .12, .12), (-.68, .20, .10, .10), (-.78, .19, .025, .025)], (.043, .345, .465, .085, .058, .28, .05), (.047, .415, .428, .0085, (.05, .03, .01)), (.527, .387, .011))


def rabbit():
    B, Lt = (.40, .33, .255), (.76, .72, .66)
    c = lambda p: Lt if (p.z < .055 and abs(p.x) < .035) or p.y < -.165 else mix((.47, .38, .29), B, (p.z - .08) * 9)
    m = quad("rabbit",
             [(-.165, .075, .05, .07), (-.13, .085, .115, .13), (-.06, .095, .135, .165), (.02, .092, .115, .145), (.08, .095, .085, .11), (.12, .11, .045, .06)],
             [(.075, .11, .075, .09), (.115, .145, .07, .078), (.15, .165, .074, .078), (.185, .162, .06, .064), (.212, .152, .036, .040)],
             (.09, .115), dict(f=(.030, [(.07, .08, .035, .055), (.075, .05, .024, .03)], [(.075, .052, .023, .028), (.085, .015, .018, .02), (.105, .0, .022, .02)]),
                               b=(.045, [(-.085, .09, .06, .12), (-.045, .05, .045, .07), (-.11, .025, .03, .035)], [(-.12, .02, .028, .026), (-.06, .012, .030, .024), (-.01, .006, .026, .014)])),
             c, None, (.020, .150, .195, .125, .036, .22, .45), (.034, .172, .176, .0085), (.213, .158, .007))
    m.part("Tail", (0, -.165, .10))
    m.ball((.026, .026, .028), (0, -.178, .105), mat="fabric", color=(.88, .86, .82), sub=1)
    return m


def squirrel():
    G, Lt = (.43, .39, .35), (.84, .81, .76)
    c = lambda p: Lt if p.z < .058 and abs(p.x) < .024 and p.y > -.08 else mix((.47, .38, .29), G, (p.z - .06) * 20)
    m = quad("squirrel",
             [(-.10, .055, .03, .04), (-.075, .06, .062, .072), (-.03, .068, .068, .082), (.02, .070, .056, .068), (.055, .075, .040, .05)],
             [(.045, .078, .042, .048), (.075, .095, .044, .046), (.10, .10, .042, .044), (.125, .094, .026, .028), (.142, .088, .014, .016)],
             (.05, .08), dict(f=(.020, [(.035, .06, .020, .03), (.045, .035, .014, .018)], [(.045, .036, .013, .017), (.05, .01, .011, .012), (.062, .0, .014, .012)]),
                              b=(.027, [(-.06, .06, .034, .062), (-.035, .035, .024, .034), (-.072, .018, .014, .018)], [(-.076, .015, .014, .014), (-.045, .008, .016, .012), (-.022, .004, .014, .008)])),
             c, [(-.095, .06, .022, .022), (-.135, .085, .045, .04), (-.155, .14, .062, .05), (-.145, .195, .066, .052), (-.165, .235, .050, .042), (-.20, .245, .012, .012)], (.014, .088, .118, .022, .018, .25, .2),
             (.0205, .108, .106, .0055), (.143, .090, .004), seg=8)
    return m


def rat():
    G = (.235, .205, .18)
    c = lambda p: (.55, .42, .38) if p.y < -.105 or p.z < .010 else mix((.33, .30, .27), G, (p.z - .025) * 30)
    return quad("rat",
                [(-.105, .032, .022, .024), (-.08, .036, .055, .052), (-.035, .040, .066, .066), (.015, .038, .056, .056), (.05, .038, .040, .042)],
                [(.04, .038, .038, .042), (.07, .042, .040, .040), (.095, .040, .030, .030), (.118, .034, .015, .016), (.128, .031, .008, .008)],
                (.045, .04), dict(f=(.018, [(.035, .032, .014, .022), (.04, .018, .010, .012)], [(.04, .019, .009, .011), (.045, .004, .010, .009), (.056, .0, .010, .006)]),
                                  b=(.022, [(-.06, .036, .024, .042), (-.045, .018, .016, .022)], [(-.055, .016, .011, .013), (-.05, .005, .011, .010), (-.028, .0, .012, .006)])),
                c, [(-.10, .032, .014, .014), (-.16, .018, .009, .009), (-.22, .008, .006, .006), (-.30, .006, .003, .003)], (.013, .075, .055, .016, .018, .7, .2), (.0135, .092, .047, .0035), (.129, .032, .0035), seg=8)


def sea_lion():
    """California sea lion, hauled out with its chest up."""
    B = (.235, .175, .135)
    c = lambda p: mix((.30, .225, .17), B, p.z * 2)
    m = Beast("sea_lion", c)
    m.loft([(-.98, .07, .10, .06), (-.85, .11, .22, .17), (-.60, .19, .42, .34), (-.28, .27, .60, .50), (.02, .34, .66, .60), (.26, .46, .56, .58), (.42, .62, .42, .46)], seg=12, gloss=.55)
    m.part("Head", (0, .36, .62))
    m.loft([(.30, .54, .46, .50), (.43, .74, .34, .38), (.50, .92, .27, .30), (.55, 1.04, .245, .25), (.63, 1.10, .225, .22), (.72, 1.09, .15, .15), (.80, 1.07, .115, .11), (.835, 1.065, .06, .06)], seg=9, gloss=.55)
    m.ball((.032, .024, .024), (0, .838, 1.085), color=(.04, .035, .035), sub=1, gloss=.7)
    m.eyes(.098, .665, 1.135, .019)
    for s in (-1, 1):
        m.flat([(s * .112, .575, 1.10), (s * .13, .535, 1.075), (s * .118, .56, 1.065)], [[0, 1, 2]])
        for k in range(3):
            m.flat([(s * .055, .80, 1.075 - k * .012), (s * .055, .795, 1.071 - k * .012), (s * .20, .80, 1.05 - k * .03)], [[0, 1, 2]], lambda p: (.72, .68, .6))
    dk = lambda p: (.12, .095, .08)
    for s, T in ((-1, "L"), (1, "R")):
        m.part("LegF" + T, (s * .24, .22, .40))
        m.loft([(.22, .42, .12, .26, s * .22), (.20, .22, .10, .24, s * .33), (.12, .06, .07, .26, s * .42), (-.04, .025, .05, .26, s * .56), (-.20, .012, .03, .12, s * .66)], seg=7, fn=dk, gloss=.5)
        m.part("LegB" + T, (s * .06, -.90, .08))
        m.loft([(-.88, .08, .11, .06, s * .06), (-1.02, .05, .17, .045, s * .13), (-1.18, .03, .21, .03, s * .20), (-1.26, .03, .10, .02, s * .23)], seg=6, fn=dk, gloss=.5)
    return m


def dolphin():
    """Bottlenose. Light grey so the instance colour can turn it into Hong Kong's pink dolphin."""
    m = Beast("dolphin", lambda p: mix((.66, .67, .68), (.27, .30, .345), (p.z + .10 + (.10 if p.y < -.3 else 0)) * 5.5))
    m.loft([(-1.12, .01, .045, .09), (-.95, .0, .08, .17), (-.70, -.005, .17, .27), (-.38, .0, .32, .40), (-.02, .0, .42, .49), (.32, .0, .42, .47), (.60, .0, .35, .38), (.80, .01, .27, .29), (.89, .01, .20, .21), (.95, .0, .12, .12), (.97, -.005, .03, .03)], seg=12, gloss=.8)
    m.loft([(.84, -.03, .15, .10), (.98, -.04, .085, .065), (1.09, -.042, .06, .045), (1.13, -.04, .03, .025)], seg=7, gloss=.8)
    m.eyes(.135, .80, .005, .014)
    dk = lambda p: (.23, .26, .30)
    m.loft([(.06, .20, .06, .30), (-.08, .32, .035, .20), (-.18, .41, .018, .10), (-.27, .46, .006, .02)], seg=6, fn=dk, gloss=.8)
    m.part("Tail", (0, -1.05, .01))
    for s in (-1, 1):
        m.flat([(0, -.98, .025), (0, -1.02, -.015), (s * .17, -1.12, .005), (s * .33, -1.30, 0), (s * .16, -1.23, 0), (0, -1.20, 0)], [[0, 2, 5], [2, 3, 4], [2, 4, 5]], dk, .8)
    for s, T in ((-1, "L"), (1, "R")):
        m.part("LegF" + T, (s * .17, .46, -.13))
        m.flat([(s * .16, .56, -.12), (s * .17, .40, -.14), (s * .30, .40, -.25), (s * .29, .30, -.26), (s * .40, .20, -.36)], [[0, 1, 3, 2], [2, 3, 4]], dk, .8)
    return m


def manatee():
    G = (.36, .35, .33)
    m = Beast("manatee", lambda p: mix((.42, .40, .37), mix(G, (.33, .37, .27), noise.noise(p * 4) + .3), p.z * 3 + .3))
    m.loft([(-1.05, .0, .34, .10), (-.90, .0, .36, .22), (-.60, .0, .66, .56), (-.20, .0, .90, .80), (.25, .0, .92, .82), (.62, .01, .72, .66), (.86, .03, .50, .48)], seg=12, gloss=.45)
    m.part("Head", (0, .82, .02))
    m.loft([(.78, .03, .54, .52), (.96, .03, .40, .40), (1.10, .01, .34, .33), (1.22, -.05, .32, .29), (1.30, -.09, .24, .20)], seg=10, gloss=.45)
    m.eyes(.185, 1.02, .08, .015)
    m.part("Tail", (0, -1.0, 0))
    pts = [(math.sin(R(a)) * .36, -1.36 - math.cos(R(a)) * .32, 0) for a in range(-150, 151, 30)]
    m.flat([(0, -1.36, .05), *pts, (.15, -.98, 0), (-.15, -.98, 0)], [[0, i + 1, i + 2] for i in range(len(pts) - 1)] + [[0, 11, 12], [0, 12, 13], [0, 13, 1]], gloss=.4)
    for s, T in ((-1, "L"), (1, "R")):
        m.part("LegF" + T, (s * .32, .55, -.18))
        m.loft([(.55, -.18, .10, .18, s * .30), (.48, -.32, .07, .20, s * .40), (.38, -.44, .05, .17, s * .46), (.32, -.50, .03, .06, s * .48)], seg=6, gloss=.4)
    return m


def fish():
    """Leaping salmon."""
    m = Beast("fish", lambda p: mix((.82, .82, .80), (.15, .20, .20), (p.z + .035) * 12) if p.y < .22 else mix((.74, .70, .62), (.17, .21, .19), (p.z + .03) * 14))
    m.loft([(-.30, .0, .018, .05), (-.24, .0, .032, .065), (-.12, .0, .068, .125), (.02, .0, .085, .155), (.16, .0, .080, .145), (.26, .0, .062, .105), (.33, -.005, .035, .055), (.36, -.008, .012, .02)], seg=9, gloss=.85)
    m.eyes(.028, .295, .012, .0085, ring=(.8, .72, .4))
    dk = lambda p: (.22, .25, .25)
    m.flat([(0, .06, .07), (0, -.05, .06), (0, -.06, .115), (0, .02, .125)], [[0, 1, 2, 3]], dk, .5)
    m.flat([(0, -.16, -.04), (0, -.08, -.055), (0, -.17, -.095)], [[0, 1, 2]], dk, .5)
    m.flat([(0, -.19, .035), (0, -.215, .03), (0, -.225, .055)], [[0, 1, 2]], dk, .5)
    for s in (-1, 1):
        m.flat([(s * .035, .20, -.045), (s * .036, .165, -.05), (s * .075, .09, -.085)], [[0, 1, 2]], dk, .5)
    m.part("Tail", (0, -.27, 0))
    m.flat([(0, -.28, .025), (0, -.28, -.025), (0, -.41, -.095), (0, -.365, 0), (0, -.41, .095)], [[0, 1, 3], [1, 2, 3], [0, 3, 4]], dk, .5)
    return m


def butterfly():
    """Pale wings with dark margins; the instance colour makes the species. Drawn 1.3x life size so it reads."""
    m = Beast("butterfly", (.10, .085, .07))
    m.loft([(-.020, .0, .003, .003), (-.006, .0, .005, .005), (.008, .001, .006, .006), (.017, .001, .004, .004)], seg=5)
    for s, T in ((-1, "L"), (1, "R")):
        m.flat([(s * .001, .018, .002), (s * .003, .018, .002), (s * .010, .032, .008)], [[0, 1, 2]])
        m.part("Wing" + T, (s * .002, 0, .002))
        o = [(.002, .010), (.022, .034), (.044, .040), (.046, .026), (.036, .006), (.030, -.004), (.034, -.016), (.024, -.032), (.010, -.026), (.002, -.010)]
        pts = [(s * .020, .008, .002)] + [(s * x, y, .002) for x, y in o] + [(s * (.020 + (x - .020) * .74), .008 + (y - .008) * .74, .002) for x, y in o]
        F = []
        n = len(o)
        for i in range(n):
            j = (i + 1) % n
            F += [[0, 1 + n + i, 1 + n + j], [1 + n + i, 1 + i, 1 + j, 1 + n + j]]
        lum = lambda p: (.95, .95, .95) if math.hypot(abs(p.x) - .020, p.y - .008) < .024 else (.16, .13, .12)
        m.flat(pts, F, lum)
    return m


def fly():
    m = Beast("fly", (.08, .09, .09))
    m.loft([(-.006, 0, .003, .003), (-.002, 0, .005, .005), (.003, .0005, .004, .004), (.006, 0, .004, .004)], seg=5, gloss=.7)
    for s, T in ((-1, "L"), (1, "R")):
        m.part("Wing" + T, (s * .001, .001, .002))
        m.flat([(s * .001, .002, .002), (s * .009, .001, .002), (s * .010, -.005, .002), (s * .003, -.004, .002)], [[0, 1, 2, 3]], lambda p: (.45, .45, .45))
    return m


ANIMALS = dict(crow=crow, gull=gull, pigeon=pigeon, songbird=songbird, duck=duck, pelican=pelican, parrot=parrot, flamingo=flamingo, heron=heron, eagle=eagle, kite=kite,
               deer=deer, fox=fox, rabbit=rabbit, squirrel=squirrel, rat=rat, sea_lion=sea_lion, dolphin=dolphin, manatee=manatee, fish=fish, butterfly=butterfly, fly=fly)


if __name__ == "__main__":
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ok = lambda n, group: not want or n in want or group in want
    if ok("atlas", "flora"):
        build_atlas()
    for reg in (TREES, PLANTS):
        for n, fn in reg.items():
            if ok(n, "flora"):
                for sd in (1, 2):
                    fn(sd).done()
    if ok("meadow", "flora"):
        for sd in (1, 2, 3, 4):
            meadow(sd).done()
    for n, fn in ANIMALS.items():
        if ok(n, "fauna"):
            fn().done()

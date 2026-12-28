"""Generates every tileable PBR surface in the game from noise. No source images.

Output: two 4x4 atlases (one 1024px tile per layer), imported by Godot as Texture2DArrays.
  surf_albedo.png  RGB = albedo (sRGB), A = roughness
  surf_detail.png  R,G = tangent normal XY, B = metallic, A = tint mask
The tint mask says how much of the surface takes the object's own colour. Chipped paint
keeps its rust because rust has a tint mask of 0.
"""
import sys
from multiprocessing import Pool
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter
from scipy.spatial import cKDTree

N = 1024
LAYERS = ["paint", "rust", "steel", "plastic", "rubber", "concrete", "asphalt", "brick",
          "wood", "cardboard", "fabric", "organic", "dirt", "grass", "sand", "plaster"]
yy, xx = np.mgrid[0:N, 0:N] / N


def noise(rng, beta=2.0, lo=2, hi=512, aniso=(1, 1)):
    """Periodic 1/f^beta noise, normalised to mean 0.5, std 0.18."""
    fy = np.fft.fftfreq(N)[:, None] * N * aniso[1]
    fx = np.fft.rfftfreq(N)[None, :] * N * aniso[0]
    f = np.hypot(fx, fy)
    amp = np.where((f >= lo) & (f <= hi), np.maximum(f, 1e-6) ** (-beta / 2), 0)
    spec = np.fft.rfft2(rng.standard_normal((N, N))) * amp
    n = np.fft.irfft2(spec, s=(N, N))
    return np.clip(0.5 + 0.18 * (n - n.mean()) / (n.std() + 1e-9), 0, 1)


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def voronoi(rng, n, warp=0.0):
    p = rng.random((n, 2))
    tiled = np.concatenate([p + [i, j] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    q = np.stack([xx, yy], -1)
    if warp:
        q = q + warp * (np.stack([noise(rng, 2.2, 2, 64), noise(rng, 2.2, 2, 64)], -1) - 0.5)
    d, i = cKDTree(tiled).query(q.reshape(-1, 2), k=2)
    d = d.reshape(N, N, 2) * np.sqrt(n)
    return d[..., 0], d[..., 1] - d[..., 0], (i[:, 0] % n).reshape(N, N)


def blur(a, s):
    return gaussian_filter(a, s, mode="wrap")


def normal(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    l = np.sqrt(gx * gx + gy * gy + 1)
    return -gx / l, gy / l


def col(*c):
    return np.array(c, float)[None, None, :]


def mix(a, b, t):
    if np.ndim(t) == 2:
        t = t[..., None]
    return a * (1 - t) + b * t


def scratches(rng, count, length=(40, 260), curved=0.0):
    im = np.zeros((N, N))
    for _ in range(count):
        L = rng.integers(*length)
        a = rng.random() * np.pi * 2
        x, y = rng.random(2) * N
        t = np.arange(0, L, 0.5)
        aa = a + curved * np.sin(t / L * 3) * rng.standard_normal()
        px = (x + np.cumsum(np.cos(aa) * 0.5)).astype(int) % N
        py = (y + np.cumsum(np.sin(aa) * 0.5)).astype(int) % N
        im[py, px] = np.maximum(im[py, px], rng.random() * np.sin(np.pi * t / L) ** 0.5)
    return im


def rust_color(rng):
    a, b, c = noise(rng, 1.8, 3), noise(rng, 1.2, 12), noise(rng, 2.4, 2)
    r = mix(col(.20, .095, .05), col(.44, .21, .095), ss(.3, .75, a))
    r = mix(r, col(.58, .31, .14), ss(.6, .85, b) * .6)
    r = mix(r, col(.10, .06, .045), ss(.55, .8, c) * .7)
    return r, a * .5 + b * .5


def make(idx):
    name = LAYERS[idx]
    rng = np.random.default_rng(1000 + idx)
    big, mid, fine = noise(rng, 2.4, 2, 128), noise(rng, 1.6, 6), noise(rng, .7, 60)
    met = np.zeros((N, N))
    tint = np.ones((N, N))
    ns = 6.0
    if name == "paint":
        rc, rh = rust_color(rng)
        m = big * .5 + mid * .5 + (fine - .5) * .18
        chip = ss(.60, .625, m)
        edge = ss(.555, .60, m) * (1 - chip)
        base = col(.78, .78, .78) * (0.82 + .3 * (mid - .5) + .10 * (fine - .5))[..., None]
        streak = noise(rng, 2.0, 2, 512, (1, .07)).T
        a = mix(base, base * col(.66, .52, .42), ss(.55, .85, streak) * .55)
        s = scratches(rng, 220)
        a = mix(a, col(.55, .55, .55), s * .5)
        a = mix(a, col(.33, .19, .12), edge * .55)
        a = mix(a, rc, chip)
        r = np.where(chip > .5, .92, .50 + .3 * (mid - .3) + .12 * streak)
        h = (1 - chip) * .55 + rh * chip * .5 + fine * .06 - s * .15
        met = chip * .25
        tint = 1 - np.clip(chip + edge * .3, 0, 1)
        ns = 7
    elif name == "rust":
        a, h = rust_color(rng)
        fl, e, _ = voronoi(rng, 260, .12)
        h = h + ss(0, .12, e) * .22 + fine * .22
        a = a * (.75 + .35 * ss(0, .15, e) + .25 * (fine - .5))[..., None]
        r = .86 + .12 * fine
        met[:] = .30
        tint[:] = .30
        ns = 7
    elif name == "steel":
        br = noise(rng, .9, 20, 512, (.04, 1))
        s = scratches(rng, 420, (30, 340), .4)
        spang = noise(rng, 2.0, 4, 80)
        a = col(.56, .565, .57) * (.8 + .25 * (br - .5) + .3 * (spang - .5))[..., None]
        a = mix(a, col(.30, .22, .17), ss(.64, .82, big) * .75)
        a = mix(a, col(.75, .75, .75), s * .35)
        r = .42 + .25 * (spang - .5) + .3 * ss(.6, .8, big) + .1 * (br - .5)
        met = .9 - .6 * ss(.62, .8, big)
        h = br * .08 + s * -.25 + spang * .1
        tint[:] = .8
        ns = 4
    elif name == "plastic":
        s = scratches(rng, 380, (20, 200), .5)
        a = col(.80, .80, .80) * (.90 + .16 * (big - .5) + .05 * (fine - .5))[..., None]
        grime = ss(.52, .85, mid * .6 + big * .4)
        a = mix(a, a * col(.50, .42, .33), grime * .75)
        a = mix(a, col(.86, .86, .84), s * .25)
        r = .42 + .32 * grime + s * .25 + .06 * fine
        h = big * .3 - s * .15 + fine * .05
        ns = 4
    elif name == "rubber":
        a = col(.095, .092, .09) * (.8 + .5 * mid)[..., None]
        a = mix(a, col(.27, .235, .19), ss(.5, .85, big * .6 + fine * .4) * .6)
        r = .84 + .12 * fine
        h = fine * .3 + mid * .3
        tint[:] = .5
        ns = 5
    elif name == "concrete":
        d, e, _ = voronoi(rng, 14, .10)
        crack = (1 - ss(.0, .022, e)) * ss(.42, .55, noise(rng, 2.2, 2, 32))
        pits = ss(.70, .82, noise(rng, .9, 24, 200))
        a = col(.46, .45, .43) * (.72 + .42 * (big - .5) + .34 * (mid - .5) + .2 * (fine - .5) + .2)[..., None]
        st = noise(rng, 2, 2, 256, (1, .10)).T
        a = mix(a, a * col(.55, .50, .43), ss(.5, .8, st) * .6)
        a = mix(a, col(.12, .11, .10), np.clip(crack + pits * .5, 0, 1) * .8)
        r = .88 + .1 * (fine - .5)
        h = .6 + mid * .3 + fine * .16 - crack * .55 - pits * .35
        tint[:] = .85
        ns = 7
    elif name == "asphalt":
        g, ge, gi = voronoi(rng, 9000)
        gv = rng.random(9000)[gi]
        d, e, _ = voronoi(rng, 9, .16)
        crack = (1 - ss(0, .03, e)) * ss(.35, .5, noise(rng, 2.2, 2, 32))
        a = col(.155, .15, .145) * (.55 + .75 * gv * (1 - g * .5) + .5 * (big - .5))[..., None]
        a = mix(a, col(.24, .215, .18), ss(.55, .85, mid * .5 + big * .5) * .55)
        a = mix(a, col(.05, .045, .04), crack * .9)
        r = .90 - .22 * ss(.62, .8, big)
        h = (1 - g) * .45 * gv + mid * .25 - crack * .8
        tint[:] = .5
        ns = 6
    elif name == "brick":
        rows, cols_ = 16, 8
        v = yy * rows
        row = np.floor(v).astype(int)
        u = xx * cols_ + (row % 2) * .5
        cidx = np.floor(u).astype(int) % cols_
        fu, fv = u % 1, v % 1
        w = (mid - .5) * .06
        ed = np.minimum(np.minimum(fu, 1 - fu) * 2.0, np.minimum(fv, 1 - fv)) + w
        br = ss(.05, .11, ed)
        rv = rng.random((rows, cols_, 2))[row % rows, cidx]
        a = mix(col(.36, .19, .14), col(.24, .135, .11), rv[..., 0]) * (.75 + .6 * (mid - .2) * .8)[..., None]
        a = mix(a, a * .45, ((rv[..., 1] > .86) * .8))
        a = mix(col(.36, .335, .30) * (.7 + .5 * fine)[..., None], a, br)
        a = mix(a, col(.13, .115, .10), ss(.56, .85, big) * .6)
        r = .9 + .08 * (fine - .5)
        h = br * (.55 + rv[..., 1] * .15) + mid * .2 + fine * .1
        tint = br * .8
        ns = 7
    elif name == "wood":
        g = noise(rng, 1.7, 3, 512, (.05, 1)).T
        plank = np.floor(yy * 6).astype(int)
        gap = np.minimum(yy * 6 % 1, 1 - yy * 6 % 1)
        pv = rng.random(6)[plank]
        ring = .5 + .5 * np.sin((g * 9 + big * 3 + pv * 9) * 6.28)
        a = mix(col(.40, .31, .225), col(.235, .175, .13), ring * .6 + .3 * (fine - .5)) * (.72 + .45 * pv)[..., None]
        a = mix(a, col(.38, .37, .345) * (.7 + .5 * g)[..., None], ss(.35, .7, big) * .6)
        gp = 1 - ss(.0, .035, gap)
        a = mix(a, col(.05, .04, .03), gp * .9)
        r = .86 + .1 * fine
        h = ring * .22 + g * .3 - gp * .8
        tint[:] = .8
        ns = 6
    elif name == "cardboard":
        cor = .5 + .5 * np.sin(xx * 2 * np.pi * 96)
        fib = noise(rng, .8, 30, 512, (1, .3))
        a = col(.56, .43, .30) * (.8 + .3 * (big - .3) + .12 * (fib - .5) + .035 * cor)[..., None]
        st = ss(.55, .62, big * .6 + mid * .4)
        a = mix(a, a * col(.52, .47, .42), st * .8)
        r = .94 - .12 * st
        cre = scratches(rng, 60, (100, 500), .3)
        h = cor * .12 + fib * .1 + big * .8 - blur(cre, 1.2) * .8
        tint[:] = .9
        ns = 5
    elif name == "fabric":
        wv = (np.sin(xx * 2 * np.pi * 170) * np.sin(yy * 2 * np.pi * 170))
        fold = noise(rng, 3.0, 2, 40)
        a = col(.66, .655, .64) * (.62 + .1 * wv + .75 * (fold - .3) * .9)[..., None]
        st = ss(.5, .75, mid * .4 + big * .6)
        a = mix(a, a * col(.45, .37, .28), st * .8)
        r = .96 - .06 * st
        h = wv * .05 + fold * 2.6 + mid * .3
        ns = 7
    elif name == "organic":
        d, e, i = voronoi(rng, 420, .14)
        pal = np.array([[.20, .15, .07], [.27, .21, .08], [.13, .10, .06], [.23, .20, .13], [.17, .165, .08], [.25, .15, .09]])
        a = pal[rng.integers(0, 6, 420)[i]] * (.55 + .9 * ss(0, .5, e) * .5 + .5 * mid)[..., None]
        mold = ss(.66, .8, noise(rng, 1.4, 5, 200))
        a = mix(a, col(.40, .43, .38), mold * .55)
        r = .40 + .5 * mid + mold * .3
        h = ss(0, .6, e) * .6 + mid * .5 + mold * .1
        tint[:] = .6
        ns = 8
    elif name == "dirt":
        d, e, i = voronoi(rng, 900, .05)
        peb = (rng.random(900)[i] > .72) * ss(.12, .3, e)
        a = mix(col(.175, .13, .09), col(.30, .235, .165), ss(.25, .8, big * .5 + mid * .5)) * (.72 + .55 * fine)[..., None]
        a = mix(a, col(.33, .31, .28) * (.6 + .6 * rng.random(900)[i])[..., None], peb * .7)
        r = .94 - .35 * ss(.62, .8, 1 - big)
        h = mid * .5 + fine * .3 + peb * .4 + big * .5
        tint[:] = .6
        ns = 8
    elif name == "grass":
        bl = noise(rng, .8, 24, 512, (1, .25))
        bl2 = noise(rng, .8, 24, 512, (.25, 1))
        m = ss(.45, .55, mid)
        b = bl * m + bl2 * (1 - m)
        a = mix(col(.095, .14, .035), col(.25, .33, .09), ss(.3, .75, b))
        a = mix(a, col(.33, .30, .13), ss(.62, .85, big) * .45)
        r = .85 + .1 * fine
        h = b * 1.2 + mid * .4
        tint[:] = .5
        ns = 7
    elif name == "sand":
        rip = .5 + .5 * np.sin((yy * 22 + (big - .5) * 5 + (mid - .5) * .6) * 2 * np.pi)
        a = col(.56, .475, .355) * (.72 + .22 * (big - .5) + .30 * (fine - .4) + .12 * rip)[..., None]
        a = mix(a, col(.20, .165, .125), ss(.62, .82, mid) * .45)
        r = .93 + .06 * (fine - .5)
        h = rip * .5 * ss(.3, .7, big) + fine * .22 + mid * .5
        tint[:] = .7
        ns = 6
    else:  # plaster / stone facing
        d, e, _ = voronoi(rng, 18, .14)
        crack = (1 - ss(0, .014, e)) * ss(.45, .56, noise(rng, 2.2, 2, 32))
        fall = ss(.69, .705, big * .65 + mid * .35)
        a = col(.76, .74, .70) * (.74 + .3 * (mid - .5) + .1 * (fine - .5) + .1)[..., None]
        st = noise(rng, 2, 2, 256, (1, .06)).T
        a = mix(a, a * col(.50, .45, .38), ss(.48, .8, st) * .75)
        a = mix(a, col(.33, .30, .27) * (.7 + .5 * fine)[..., None], fall)
        a = mix(a, col(.12, .11, .10), crack * .8)
        r = .84 + .1 * mid
        h = .6 + mid * .14 + fine * .05 - crack * .4 - fall * .4
        tint = 1 - fall * .9
        ns = 7
    nx, ny = normal(h, ns)
    ao = np.clip(1 + (h - blur(h, 9)) * .9, .45, 1.12)
    a = np.clip(a * ao[..., None], 0, 1)
    A = np.dstack([a, np.clip(r, .05, 1)])
    B = np.dstack([nx * .5 + .5, ny * .5 + .5, np.clip(met, 0, 1), np.clip(tint, 0, 1)])
    return idx, (A * 255 + .5).astype(np.uint8), (B * 255 + .5).astype(np.uint8)


if __name__ == "__main__":
    out = sys.argv[1]
    A = np.zeros((4 * N, 4 * N, 4), np.uint8)
    B = A.copy()
    with Pool(8) as p:
        for i, a, b in p.imap_unordered(make, range(16)):
            y, x = (i // 4) * N, (i % 4) * N
            A[y:y + N, x:x + N], B[y:y + N, x:x + N] = a, b
    Image.fromarray(A).save(f"{out}/surf_albedo.png")
    Image.fromarray(B).save(f"{out}/surf_detail.png")
    if len(sys.argv) > 2:
        Image.fromarray(A[..., :3]).resize((1600, 1600), Image.LANCZOS).save(sys.argv[2])

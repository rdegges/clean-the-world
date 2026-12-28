"""Seamless stereo ambience beds. usage: amb.py [name ...]"""
import sys
from multiprocessing import Pool
import numpy as np
import scipy.signal as ss
from dsp import (SR, OUT, rng_for, add_wrap, pan, circ_noise, circ_lfo, circ_eq, circ_reverb, make_ir, encode, lufs, limit, db)
from instruments import ensemble

A = {}


def amb(sec, level):
    def d(f):
        A[f.__name__] = (f, sec, level)
        return f
    return d


def bed(n, r, bands, rate=.2, lo=.4, hi=1.0, shared=.6):
    """Stereo noise whose two sides breathe mostly together."""
    x = circ_noise(n, bands, r, 2)
    c = circ_lfo(n, rate, r, lo, hi)
    return x * np.stack([shared * c + (1 - shared) * circ_lfo(n, rate, r, lo, hi) for _ in range(2)])


def whistle(n, r, f0, f1, width, rate=.12):
    """Wind through a gap: narrow noise around a wandering, periodic centre frequency."""
    f = circ_lfo(n, rate, r, f0, f1)
    p = np.cumsum(f) / SR
    p += (np.round(p[-1]) - p[-1]) * np.arange(1, n + 1) / n
    a, b = circ_noise(n, [("lp", width, 2)], r), circ_noise(n, [("lp", width, 2)], r)
    return (a * np.cos(2 * np.pi * p) - b * np.sin(2 * np.pi * p)) * circ_lfo(n, rate * 1.6, r, 0, 1) ** 2


def bubble(f, tau, rise, r):
    """A gas bubble: Minnaert tone that rises as it nears the surface."""
    n = int(tau * 7 * SR)
    t = np.arange(n) / SR
    y = np.sin(2 * np.pi * np.cumsum(f * (1 + rise * t / tau)) / SR) * np.exp(-t / tau)
    y *= np.minimum(1, t / (tau * .35))
    return y * np.minimum(1, (n - np.arange(n)) / 200)


def space(x, wet, low, mid, high, seed=3):
    return x + wet * circ_reverb(x, make_ir("amb", low=low, mid=mid, high=high, pre=.02, build=.03, seed=seed))


@amb(36, -26)
def wind_wasteland(n, r):
    y = bed(n, r, [("hp", 45, 1), ("lp", 260, 1)], .15, .3) * 1.0
    y += bed(n, r, [("hp", 250, 1), ("lp", 900, 1), ("pk", 480, 5, .4)], .3, .05) * .55
    y += bed(n, r, [("hp", 1500, 1), ("lp", 5000, 1)], .4, .02) * .10
    for i, (a, b) in enumerate(((310, 520), (560, 830), (190, 290))):
        y += pan(whistle(n, r, a, b, 14 + 8 * i), [-.6, .5, .1][i])[:, :n] * .30
    m = np.zeros((2, n))      # loose sheet metal, far off
    for t0, f in ((5, 50), (17, 45), (27, 52)):
        ensemble(m, [(t0, t0 + 3.5, f, .5), (t0 + 3.5, t0 + 5, f - 1.4, .3)], "cables", r, glide=.5)
    return space(y + m * .35, .35, 3.5, 2.8, 1)


@amb(32, -30)
def wind_soft(n, r):
    y = bed(n, r, [("hp", 70, 1), ("lp", 420, 1)], .15, .35)
    return y + bed(n, r, [("hp", 600, 1), ("lp", 2600, 1)], .25, .1) * .22


@amb(30, -27)
def water_sludge(n, r):
    y = bed(n, r, [("hp", 50, 1), ("lp", 300, 1)], .5, .4) * .22
    for _ in range(210):
        f = 75 * 2 ** r.uniform(0, 2.4)
        add_wrap(y, pan(bubble(f, r.uniform(.025, .09) * (180 / f) ** .4, r.uniform(.1, .5), r) * r.uniform(.15, 1) ** 1.6, r.uniform(-.8, .8)), r.integers(n))
    for _ in range(9):       # slow, fat glops: strings of bubbles
        t0, p = r.integers(n), r.uniform(-.6, .6)
        for k in range(r.integers(3, 7)):
            add_wrap(y, pan(bubble(r.uniform(70, 150) * (1 + .12 * k), r.uniform(.06, .13), .6, r) * .9, p), t0 + int(k * SR * r.uniform(.07, .13)))
    y += bed(n, r, [("hp", 500, 1), ("lp", 1500, 1)], 3, 0) * .035
    return circ_eq(space(y, .15, .9, .7, .3), [("lp", 1800, 1)])


@amb(32, -29)
def water_clean(n, r):
    y = bed(n, r, [("hp", 180, 1), ("lp", 900, 1)], .5, .15) * .35
    y += bed(n, r, [("hp", 900, 1), ("lp", 3800, 1)], .8, .05) * .12
    for _ in range(620):
        f = 420 * 2 ** r.uniform(0, 2.3)
        add_wrap(y, pan(bubble(f, r.uniform(.006, .022), r.uniform(0, .25), r) * r.uniform(.1, 1) ** 2 * .55, r.uniform(-.9, .9)), r.integers(n))
    for k in range(13):      # laps against the bank
        m = int(1.3 * SR)
        t = np.arange(m) / SR
        w = ss.sosfilt(ss.butter(2, [250 / 24000, 1500 / 24000], "band", output="sos"), r.standard_normal(m)) * np.sin(np.pi * np.minimum(1, t / 1.3) ** .55) ** 2
        add_wrap(y, pan(w * r.uniform(.5, 1.1), r.uniform(-.6, .6)), int((k + r.uniform(-.25, .25)) * n / 13))
    return space(y, .15, 1.2, 1.0, .6)


@amb(38, -25)
def surf(n, r):
    y = bed(n, r, [("hp", 35, 1), ("lp", 210, 1)], .15, .5) * .4
    y += bed(n, r, [("hp", 300, 1), ("lp", 1800, 1)], .1, .6) * .12
    t0s = np.array([0, 8.6, 15.8, 24.7, 31.6]) + 1
    for t0 in t0s:
        L = int(11 * SR)
        t = np.arange(L) / SR
        g, p = r.uniform(.7, 1.15), r.uniform(-.35, .35)
        # swell builds dark, breaks bright, then hisses back down the sand
        e1 = np.exp(-.5 * ((t - 3.2) / 1.1) ** 2)
        e2 = np.where(t < 3.4, np.exp(-.5 * ((t - 3.4) / .45) ** 2), np.exp(-(t - 3.4) / 1.3))
        e3 = np.where(t < 5, np.exp(-.5 * ((t - 5) / 1.0) ** 2), np.exp(-(t - 5) / 1.9)) * np.clip((11 - t) / 2, 0, 1)
        for ch in range(2):
            nz = r.standard_normal(L)
            f = lambda lo, hi: (lambda z: z / z.std())(ss.sosfilt(ss.butter(1, [lo / 24000, hi / 24000], "band", output="sos"), nz))
            w = f(60, 350) * e1 * .9 + f(250, 2200) * e2 * .75 + f(1800, 6500) * e3 * .17
            w *= np.minimum(1, t / .4) * np.minimum(1, (11 - t) / 1.0)
            add_wrap(y[ch], g * w * (1 + (p if ch else -p)), int(t0 * SR))
    return y


def fm(pts, dur, r, h2=.12):
    """Whistled syllable through frequency points."""
    n = int(dur * SR)
    t = np.linspace(0, 1, n)
    from scipy.interpolate import PchipInterpolator
    f = PchipInterpolator(np.linspace(0, 1, len(pts)), pts)(t)
    p = 2 * np.pi * np.cumsum(f) / SR
    return (np.sin(p) + h2 * np.sin(2 * p)) * np.sin(np.pi * t ** .7) ** 1.2


@amb(38, -31)
def birds(n, r):
    y = np.zeros((2, n))

    def robin(q, b):
        t = 0
        for _ in range(q.integers(3, 6)):
            k = q.uniform(2100, 3100)
            for _ in range(q.integers(2, 4)):
                yield t, fm(k * np.array([1, q.uniform(1.1, 1.35), q.uniform(.8, 1.0)]), q.uniform(.09, .17), q)
                t += q.uniform(.13, .2)
            t += q.uniform(.22, .5)

    def tit(q, b):
        t = 0
        for _ in range(q.integers(2, 5)):
            yield t, fm([b * 1.22, b * 1.2, b * 1.18], .11, q) * .8
            yield t + .15, fm([b, b * .99, b * .97], .16, q) * .8
            t += .42

    def warbler(q, b):
        t = 0
        for k in range(q.integers(7, 13)):
            yield t, fm([b * 1.25, b * .86, b * (1.0 + .02 * k)], .055, q) * (.3 + .06 * k)
            t += .075 - .002 * k

    def dove(q, b):
        for t, a, d in ((0, 1, .28), (.36, 1.12, .55), (1.05, 1, .4), (1.6, 1, .4)):
            yield t, fm([b * a * .96, b * a, b * a * .95], d, q, .05) * 1.0
    cast = [(robin, 0, -.55, 1.0, 5), (robin, 0, .75, .45, 4), (tit, 3300, .35, .6, 5), (warbler, 3500, -.2, .5, 5), (dove, 480, -.75, .4, 3), (tit, 3900, .85, .25, 3)]
    for sp, b, p, g, times in cast:
        slot = n / times
        off = r.uniform(0, n)
        for k in range(times):
            t0 = off + (k + r.uniform(0, .55)) * slot
            for t, x in sp(r, b):
                add_wrap(y, pan(x * g * r.uniform(.75, 1), p), t0 + t * SR)
    y = space(y, .55, 1.6, 1.5, .8)
    return y + bed(n, r, [("hp", 200, 1), ("lp", 1500, 1)], .2, .4) * .012


@amb(36, -30)
def gulls(n, r):
    y = np.zeros((2, n))
    for p, g, times in ((-.6, 1, 3), (.5, .6, 3), (.1, .3, 3)):
        off = r.uniform(0, n)
        base = r.uniform(780, 960)
        for k in range(times):
            t0 = off + (k + r.uniform(0, .5)) * n / times
            calls = r.integers(2, 6)
            for c in range(calls):
                d = r.uniform(.32, .5) * (1 - .06 * c)
                m = int(d * SR)
                t = np.linspace(0, 1, m)
                f = base * np.interp(t, [0, .18, .55, 1], [.8, 1.32, 1.18, .82]) * (1 - .015 * c)
                ph = 2 * np.pi * np.cumsum(f * (1 + .012 * np.sin(2 * np.pi * 31 * t * d))) / SR
                x = sum(a * np.sin(q * ph + q) for q, a in ((1, .7), (2, 1), (3, .6), (4, .25), (5, .1)))
                x = x * np.sin(np.pi * t ** .6) ** .9 * r.uniform(.8, 1)
                add_wrap(y, pan(x * g, p + .1 * c / calls), t0)
                t0 += (d + r.uniform(.06, .16)) * SR
    y = circ_eq(y, [("pk", 1900, 4, .5), ("lp", 4200, 1)])
    y = space(y * .7, .7, 2.2, 1.8, .7)
    return y + bed(n, r, [("hp", 120, 1), ("lp", 900, 1)], .15, .4) * .02


@amb(30, -34)
def crickets(n, r):
    y = np.zeros((2, n))
    for f, p, g, per, pulses in ((4150, -.5, 1, .62, 3), (4420, .55, .7, .71, 3), (3900, .1, .45, .55, 4), (4650, -.85, .3, .8, 3), (4280, .9, .25, .66, 4)):
        count = round(n / SR / per)
        vol = circ_lfo(n, .15, r, .15, 1)
        for k in range(count):
            t0 = (k + r.uniform(-.04, .04)) * n / count
            for q in range(pulses):
                m = int(.019 * SR)
                t = np.arange(m) / SR
                x = np.sin(2 * np.pi * f * (1 - .01 * t / .019) * t) * np.sin(np.pi * t / .019) ** 1.5 * (.7 + .15 * q)
                i = int(t0 + q * .031 * SR)
                add_wrap(y, pan(x * g * vol[i % n], p), i)
    y = space(y, .4, 1, .9, .6)
    return y + bed(n, r, [("hp", 100, 1), ("lp", 700, 1)], .15, .5) * .02


@amb(36, -30)
def city_hum(n, r):
    t = np.arange(n) / n
    y = np.zeros((2, n))
    for f, a in ((60, 1), (120, .7), (180, .35), (240, .22), (360, .12), (50.5, .5), (101, .3)):
        c = round(f * n / SR)
        for ch in range(2):
            y[ch] += a * np.sin(2 * np.pi * c * t + r.uniform(0, 6.28)) * circ_lfo(n, .2, r, .5, 1) * .3
    y += bed(n, r, [("hp", 60, 1), ("lp", 350, 1)], .12, .5) * .28
    b = np.sign(np.sin(2 * np.pi * round(120 * n / SR) * t)) * np.clip((circ_lfo(n, 7, r) - .62) * 8, 0, 1) * circ_lfo(n, .2, r) ** 2
    y += pan(circ_eq(b, [("hp", 700, 1), ("lp", 3000, 1)]), .45)[:, :n] * .10
    m = np.zeros((2, n))      # structure settling
    for t0, f, d in ((3, 33, 4), (13, 38, 3), (21, 31, 5), (30, 40, 3)):
        ensemble(m, [(t0, t0 + d * .6, f, .6), (t0 + d * .6, t0 + d, f - 2.3, .4)], "cables", r, glide=.6, att=.8)
    y += space(m * .6, 1.2, 5, 4, 1)
    return y


@amb(32, -30)
def rain_soft(n, r):
    y = bed(n, r, [("hp", 500, 1), ("lp", 5500, 1), ("pk", 2400, 3, .7)], .3, .7) * .22
    y += bed(n, r, [("hp", 90, 1), ("lp", 450, 1)], .2, .6) * .10
    for _ in range(2600):
        f = 900 * 2 ** r.uniform(0, 2.2)
        add_wrap(y, pan(bubble(f, r.uniform(.0015, .006), 0, r) * r.uniform(.05, 1) ** 2.5 * .9, r.uniform(-1, 1)), r.integers(n))
    for _ in range(40):      # gutter drips
        add_wrap(y, pan(bubble(r.uniform(500, 1100), .02, .3, r) * r.uniform(.2, .6), r.uniform(-.7, .7)), r.integers(n))
    return space(y, .15, 1.2, 1, .6)


@amb(32, -31)
def leaves(n, r):
    gust = circ_lfo(n, .28, r, .08, 1) ** 1.5
    y = np.zeros((2, n))
    for ch in range(2):
        for lo, hi, g in ((900, 2600, .5), (2200, 6000, .5)):
            flut = circ_lfo(n, 14, r, .2, 1) * .6 + circ_lfo(n, 4, r, .3, 1) * .4
            y[ch] += circ_noise(n, [("hp", lo, 1), ("lp", hi, 1)], r) * flut * gust * g
    for _ in range(500):
        i = r.integers(n)
        m = int(r.uniform(.004, .02) * SR)
        x = np.diff(r.standard_normal(m + 1)) * np.hanning(m)
        x = np.convolve(x, np.ones(5) / 5, "same")
        add_wrap(y, pan(x * gust[i] * r.uniform(.1, .7), r.uniform(-.9, .9)), i)
    return circ_eq(y + bed(n, r, [("hp", 90, 1), ("lp", 500, 1)], .25, .3) * .15, [("lp", 7000, 1)])


def build(name):
    f, sec, level = A[name]
    n = sec * SR
    y = f(n, rng_for("amb", name))[:, :n]
    y = circ_eq(y, [("hp", 30, 2)])
    for _ in range(2):
        y = limit(y * db(level - lufs(y)), -4)
    encode(f"{OUT}/amb/{name}.ogg", y, 4, loop=True)
    return f"{name} {sec}s {lufs(y):.1f} LUFS"


if __name__ == "__main__":
    with Pool(7) as p:
        for x in p.imap_unordered(build, sys.argv[1:] or list(A)):
            print(x, flush=True)

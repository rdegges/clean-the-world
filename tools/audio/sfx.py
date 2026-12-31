"""All sound effects. usage: sfx.py [name-prefix ...]"""
import sys
import numpy as np
import scipy.signal as ss
from dsp import (SR, OUT, rng_for, add_wrap, circ_noise, circ_lfo, circ_eq, circ_reverb, make_ir, encode, db, soft)

S = {}          # name -> (function(rng, variant) -> mono array, variants, loop?)


def sfx(name, n=1, loop=False, numbered=True, peak=-3.0):
    def d(f):
        S[name] = (f, n, loop, numbered, peak)
        return f
    return d


# ---------------------------------------------------------------- bricks
def tt(d):
    return np.arange(int(d * SR)) / SR


def mix(d, *parts):
    """parts: (time, gain, signal)"""
    y = np.zeros(int(d * SR))
    for t, g, x in parts:
        i = int(t * SR)
        k = min(len(x), len(y) - i)
        if k > 0:
            y[i:i + k] += g * x[:k]
    return y


def bp(x, lo, hi, order=2):
    return ss.sosfilt(ss.butter(order, [lo / (SR / 2), min(hi, 22000) / (SR / 2)], "band", output="sos"), x)


def lp(x, f, order=2):
    return ss.sosfilt(ss.butter(order, f / (SR / 2), output="sos"), x)


def hp(x, f, order=2):
    return ss.sosfilt(ss.butter(order, f / (SR / 2), "high", output="sos"), x)


def norm(x):
    return x / (np.abs(x).max() + 1e-12)


def thump(f0, f1, tau, d=.5, sweep=.03, drive=2.0):
    """Body blow: a falling sine, driven for weight on small speakers."""
    t = tt(d)
    y = np.sin(2 * np.pi * np.cumsum(f1 + (f0 - f1) * np.exp(-t / sweep)) / SR + .5)
    y = np.tanh(drive * y * np.exp(-t / tau)) / np.tanh(drive)
    y[:30] *= np.linspace(0, 1, 30)
    return y * np.minimum(1, (d - t) / .03)


def click(rng, lo, hi, tau, d=None):
    t = tt(d or tau * 9)
    y = bp(rng.standard_normal(len(t)), lo, hi) * np.exp(-t / tau)
    y[:12] *= np.linspace(0, 1, 12)
    return norm(y)


def modal(rng, freqs, amps, t60, d, bend=0.0):
    """Struck modes; `bend` makes thin sheet drop in pitch as it settles."""
    t = tt(d)
    y = np.zeros(len(t))
    w = np.cumsum(1 + bend * np.exp(-t / .06)) / SR
    for f, a, r in zip(freqs, amps, t60):
        if f < 18000:
            y += a * np.exp(-6.91 * t / r) * np.sin(2 * np.pi * f * w + rng.uniform(0, 6.28))
    y[:24] *= np.linspace(0, 1, 24)
    return norm(y)


def plate(rng, base, top, n, r0, d, tilt=.9, damp=.8, bend=.0):
    """Random dense plate modes between base and top; higher modes are quieter and shorter."""
    f = np.sort(base * (top / base) ** rng.random(n))
    f[0] = base
    a = (base / f) ** tilt * rng.uniform(.3, 1, n)
    return modal(rng, f, a, r0 * (base / f) ** damp * rng.uniform(.6, 1.3, n), d, bend)


def scatter(rng, d, n, make, decay=.35, start=0.0, fall=1.4):
    """Debris: n grains at random times thinning out over the tail."""
    y = np.zeros(int(d * SR))
    for u in np.sort(rng.exponential(decay, n)):
        i = int((start + u) * SR)
        g = make(rng) * rng.uniform(.2, 1) * np.exp(-u * fall)
        k = min(len(g), len(y) - i)
        if k > 0:
            y[i:i + k] += g[:k]
    return y


def g_metal(r):
    return plate(r, r.uniform(500, 1900), 8000, 7, r.uniform(.08, .3), .3, .5, .5)


def g_glass(r):
    return plate(r, r.uniform(2300, 5200), 13000, 5, r.uniform(.05, .22), .24, .5, .4)


def g_wood(r):
    return plate(r, r.uniform(350, 1100), 4200, 5, r.uniform(.03, .08), .1, .7, .5) + .4 * click(r, 900, 6000, .002, .1)


def g_stone(r):
    return plate(r, r.uniform(500, 1700), 6000, 5, r.uniform(.015, .045), .08, .4, .4) + .5 * click(r, 500, 5000, .004, .08)


def g_plastic(r):
    return plate(r, r.uniform(400, 1300), 4500, 5, r.uniform(.02, .06), .1, .6, .5) + .3 * click(r, 1500, 7000, .001, .1)


def g_paper(r):
    return click(r, 500, 4500, r.uniform(.003, .012), .1)


def crunch(rng, d, lo, hi, rate, tau):
    """Tearing/crushing: noise gated by a random crackle envelope."""
    t = tt(d)
    e = np.zeros(len(t))
    for i in np.flatnonzero(rng.random(len(t)) < rate / SR):
        k = min(len(t) - i, 700)
        e[i:i + k] += rng.uniform(.2, 1) * np.exp(-np.arange(k) / rng.uniform(40, 200))
    return norm(bp(rng.standard_normal(len(t)), lo, hi) * e * np.exp(-t / tau))


def servo(rng, f, d, gain=1.0):
    """Electric motor: gear-mesh harmonics on a frequency curve f(t)."""
    t = tt(d)
    f = np.interp(t, np.linspace(0, d, len(f)), f) * (1 + .006 * lp(rng.standard_normal(len(t)), 30) * 20)
    ph = 2 * np.pi * np.cumsum(f) / SR
    y = sum(a * np.sin(k * ph + k) for k, a in ((1, 1), (2, .55), (3, .4), (5, .2), (8, .12), (13, .06)))
    y *= 1 + .25 * np.sin(ph / 6)
    return gain * norm(y + .25 * bp(rng.standard_normal(len(t)), 900, 3500))


def hiss(rng, d, lo, hi, a, r):
    t = tt(d)
    return norm(bp(rng.standard_normal(len(t)), lo, hi) * np.minimum(1, t / a) * np.exp(-np.maximum(t - a, 0) / r))


def room(x, wet=.12, t60=.5, d=None):
    """Short mono room, keeps the dry onset tight."""
    ir = make_ir(f"room{t60}", low=t60 * 1.2, mid=t60, high=t60 * .5, pre=.006, build=.004, seed=5)[0]
    y = np.concatenate([x, np.zeros(int(SR * min(t60, .5)))])
    y = y + wet * ss.fftconvolve(y, ir)[:len(y)] * 1.5
    return y[:int(d * SR)] if d else y


def tone(f, d, tau, h=((1, 1), (2, .25), (3, .1)), att=.004):
    t = tt(d)
    y = sum(a * np.sin(2 * np.pi * f * k * t) * np.exp(-t / tau * (1 + .5 * (k - 1))) for k, a in h)
    return y * np.minimum(1, t / att) * np.minimum(1, (d - t) / .02)


def note(m):
    return 440 * 2 ** ((m - 69) / 12)


# ---------------------------------------------------------------- impacts
@sfx("hit_metal", 4)
def _(r, i):
    b = [118, 146, 98, 171][i]
    return room(soft(mix(1.0, (0, .9, thump(130, 52, .09)), (0, .75, plate(r, b, 5200, 34, .9, 1, .62, .62, .03)),
                         (0, .4, click(r, 700, 6000, .004)), (.012, .16, scatter(r, .8, 7, g_metal, .12))), 1.8), .14)


@sfx("hit_plastic", 4)
def _(r, i):
    b = [210, 260, 178, 305][i]
    return room(soft(mix(.6, (0, .75, thump(150, 62, .06)), (0, .8, plate(r, b, 2600, 16, .13, .5, .6, .5, .08)),
                         (0, .35, click(r, 900, 5500, .003)), (.01, .35, crunch(r, .3, 900, 5000, 130, .07))), 1.7), .10, .35)


@sfx("hit_glass", 4)
def _(r, i):
    return room(soft(mix(.8, (0, .8, thump(140, 60, .06)), (0, .55, plate(r, [1450, 1720, 1240, 2050][i], 9500, 18, .35, .7, .5, .5)),
                         (0, .4, click(r, 1200, 9000, .003)), (.01, .3, scatter(r, .7, 14, g_glass, .1))), 1.5), .12, .4)


@sfx("hit_soft", 4)
def _(r, i):
    return room(soft(mix(.55, (0, 1, thump([120, 105, 135, 95][i], 48, .08)), (0, .6, norm(lp(r.standard_normal(12000), 420) * np.exp(-tt(.25) / .045))),
                         (.004, .4, crunch(r, .4, 350, 3200, 260, .09)), (0, .2, hiss(r, .2, 400, 2200, .004, .03))), 1.6), .07, .3)


@sfx("hit_rubber", 3)
def _(r, i):
    b = [92, 78, 108][i]
    t = tt(.6)
    boing = np.sin(2 * np.pi * np.cumsum(b * (1 + .5 * np.exp(-t / .03) + .05 * np.sin(2 * np.pi * 17 * t))) / SR) * np.exp(-t / .1)
    return room(soft(mix(.6, (0, 1, boing), (0, .5, thump(170, 60, .05)), (0, .35, plate(r, b * 2.7, 900, 7, .16, .4, .8, .6, .1)),
                         (0, .35, click(r, 250, 1800, .008))), 2.0), .08, .35)


@sfx("hit_wood", 3)
def _(r, i):
    return room(soft(mix(.6, (0, .85, thump(150, 58, .07)), (0, .8, plate(r, [165, 205, 142][i], 2800, 15, .2, .5, .55, .7)),
                         (0, .4, click(r, 600, 4500, .004)), (.012, .3, scatter(r, .4, 6, g_wood, .06))), 1.7), .11, .4)


@sfx("hit_stone", 3)
def _(r, i):
    return room(soft(mix(.8, (0, 1, thump([125, 110, 140][i], 44, .1)), (0, .5, plate(r, 420 + 90 * i, 5200, 14, .07, .3, .4, .3)),
                         (0, .55, click(r, 250, 4200, .011)), (.015, .4, scatter(r, .7, 16, g_stone, .13))), 1.8), .12, .4)


# ---------------------------------------------------------------- destruction
def smash(r, d, low, body, grain, n, decay, cr, cr_gain=.5, drive=1.8):
    return room(soft(mix(d, (0, 1, thump(150, low, .16, .9)), (0, .7, body), (0, .5, click(r, 300, 6000, .012)),
                         (.01, cr_gain, crunch(r, d * .8, *cr)), (.03, .55, scatter(r, d - .05, n, grain, decay)),
                         (.09, .4, thump(95, low, .1))), drive), .16, .6)


@sfx("break_metal", 3)
def _(r, i):
    return smash(r, 1.5, 42, plate(r, 84 + 17 * i, 4800, 44, 1.5, 1.4, .55, .6, .06), g_metal, 26, .3, (400, 4500, 170, .22))


@sfx("break_plastic", 3)
def _(r, i):
    return smash(r, 1.0, 54, plate(r, 165 + 30 * i, 2600, 20, .16, .5, .5, .5, .1), g_plastic, 34, .17, (700, 5500, 300, .16), .8)


@sfx("break_glass", 3)
def _(r, i):
    return smash(r, 1.5, 55, plate(r, 1300 + 210 * i, 9000, 26, .4, .8, .4, .5), g_glass, 95, .24, (1800, 9000, 300, .12), .55, 1.5)


@sfx("break_soft", 3)
def _(r, i):
    return smash(r, .9, 45, norm(lp(r.standard_normal(SR // 2), 380) * np.exp(-tt(.5) / .08)), g_paper, 60, .17, (300, 3000, 420, .18), .8)


@sfx("break_rubber", 2)
def _(r, i):
    t = tt(.7)
    f = (84 + 14 * i) * (1 + .6 * np.exp(-t / .05) + .09 * np.sin(2 * np.pi * 13 * t))
    b = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / .16)
    return smash(r, 1.0, 48, norm(b + .5 * hiss(r, .7, 500, 2600, .006, .12)), lambda q: plate(q, q.uniform(130, 380), 900, 4, .1, .14), 14, .16, (250, 1700, 90, .2), .5)


@sfx("break_wood", 2)
def _(r, i):
    return smash(r, 1.1, 50, plate(r, 128 + 34 * i, 3000, 20, .26, .6, .45, .6), g_wood, 42, .19, (600, 5000, 110, .16), .75)


@sfx("break_stone", 2)
def _(r, i):
    return smash(r, 1.5, 38, norm(lp(r.standard_normal(SR), 700) * np.exp(-tt(1) / .12)), g_stone, 85, .3, (200, 3500, 230, .25), .7)


@sfx("break_huge", 2)
def _(r, i):
    d = 3.2
    groan = servo(r, [70 + 8 * i, 58, 47, 39], 1.4) * np.sin(np.pi * tt(1.4) / 1.4) ** .7
    y = mix(d, (0, 1.0, thump(120, 31, .42, 1.5, .06, 3)), (0, .7, plate(r, 47 + 6 * i, 3600, 70, 3.0, 3, .5, .55, .05)),
            (0, .55, click(r, 200, 5000, .03)), (.02, .5, crunch(r, 2.2, 250, 4200, 150, .55)), (.1, .22, groan),
            (.34, .7, thump(95, 34, .25, .9)), (.36, .45, plate(r, 88, 4000, 40, 1.4, 1.6, .5, .6, .05)),
            (.62, .5, thump(80, 36, .2, .8)), (.05, .55, scatter(r, 3, 60, g_metal, .6, 0, .8)), (.1, .35, scatter(r, 3, 45, g_glass, .45)),
            (.15, .35, scatter(r, 3, 40, g_stone, .7, 0, .7)))
    return room(soft(y, 1.9), .2, .9)


# ---------------------------------------------------------------- robot body
@sfx("swing", 3)
def _(r, i):
    d = .46 + .04 * i
    t = tt(d)
    pk = .2
    e = np.where(t < pk, np.clip(t / pk, 0, 1) ** 1.3, np.exp(-(t - pk) / .06))
    e[:200] = np.maximum(e[:200], .1 * np.linspace(0, 1, 200))
    n = r.standard_normal(len(t))
    w = bp(n, 160, 520) * (1 - e) + bp(n, 260, 1300) * e
    s = servo(r, [95 + 9 * i, 210, 150, 80], d) * np.sin(np.pi * t / d)
    return norm(w) * e + .22 * s + .35 * mix(d, (0, .5, click(r, 300, 2500, .006)), (0, .8, hiss(r, .3, 1200, 5200, .01, .05)))


@sfx("slam", 2)
def _(r, i):
    d = 2.0
    y = mix(d, (0, 1.2, thump(140 - 12 * i, 30, .4, 1.4, .05, 3)), (0, .7, norm(lp(r.standard_normal(SR), 500) * np.exp(-tt(1) / .14))),
            (0, .5, click(r, 200, 4500, .016)), (0, .45, plate(r, 66 + 9 * i, 3200, 34, 1.3, 1.5, .55, .6, .05)),
            (.03, .55, scatter(r, 1.9, 70, g_stone, .35)), (.05, .25, scatter(r, 1.9, 22, g_metal, .3)), (.02, .35, crunch(r, 1.2, 150, 2500, 200, .3)))
    return room(soft(y, 2.0), .2, .9)


@sfx("slam_full", 1, False, False, -6.0)
def _(r, i):
    # one clear ping on A5: the charge is full
    return room(mix(1.1, (0, .8, chime(r, 81, 1.0, .22, .8)), (0, .15, click(r, 1500, 7000, .002))), .12, .5)


@sfx("fuse", 2, peak=-9.0)
def _(r, i):
    # gas escapes through a crack that opens
    d = .85
    t = tt(d)
    y = bp(r.standard_normal(len(t)), 2200 + 500 * i, 9000) * (.35 + .65 * t / d) + .3 * tone(1250 + 170 * i, d, 5) * (t / d) ** 2
    return y * np.minimum(1, t / .003) * np.minimum(1, (d - t) / .06) + .5 * mix(d, (0, 1, crunch(r, .7, 1500, 7000, 90, .6)))


@sfx("explosion", 3)
def _(r, i):
    d = 2.6
    t = tt(d)
    roar = lp(r.standard_normal(len(t)), 260 + 40 * i) * 2.2 + bp(r.standard_normal(len(t)), 260, 1800) * np.exp(-t / .16)
    y = mix(d, (0, 1.3, thump(125 - 10 * i, 28, .45, 1.6, .06, 3)), (0, .9, norm(roar * np.exp(-t / .38) * np.minimum(1, t / .003))),
            (0, .7, click(r, 250, 6000, .025)), (.05, .4, crunch(r, 1.6, 200, 3000, 170, .4)), (.12, .3, scatter(r, 2.2, 34, g_metal, .4)))
    return room(soft(y, 2.4), .22, 1.0)


@sfx("shockwave")
def _(r, i):
    t = tt(1.8)
    n = r.standard_normal(len(t))
    fc = np.exp(-t / .35)
    sweep = bp(n, 60, 260) * .9 + bp(n, 260, 1100) * fc + bp(n, 1100, 4200) * fc ** 3 * .5
    y = norm(sweep * np.exp(-t / .4) * np.minimum(1, t / .004))
    return room(soft(mix(1.9, (0, 1, thump(105, 27, .5, 1.6, .12, 2.6)), (0, .7, y)), 1.6), .2, .9)


@sfx("town_bell")
def town_bell(rng, variant):
    # A single iron clapper strike. The high partials fade before the shell.
    t = tt(3.6)
    modes = [(162, .44, 1.9), (327, .6, 2.1), (392, .31, 2.6),
             (683, .26, 3.8), (941, .18, 5.2), (1519, .12, 7)]
    shell = sum(g * np.sin(2 * np.pi * f * t) * np.exp(-k * t) for f, g, k in modes)
    return shell * (1 - np.exp(-550 * t)) + .09 * rng.normal(size=len(t)) * np.exp(-130 * t)


@sfx("pickup", 5)
def _(r, i):
    # one scrap of tin per scale step: D major pentatonic
    f = note(74 + [0, 2, 4, 7, 9][i])
    q = rng_for("pickup-shared")
    y = modal(q, f * np.array([1, 2.01, 2.76, 4.1, 5.4]), [1, .3, .4, .16, .12], [.2, .13, .11, .06, .04], .3)
    return room(mix(.3, (0, .8, y), (0, .35, click(q, 1200, 6500, .0025)), (0, .4, thump(260, 150, .02, .1)), (.034, .3, y[:9000])), .08, .25)


@sfx("streak", 1, False, False)
def _(r, i):
    # a small anvil on D4, below the pickups; the game plays it up the scale
    return room(mix(.6, (0, .8, chime(r, 62, .55, .11, .7)), (0, .35, thump(190, 95, .03, .12)), (0, .2, click(r, 900, 5000, .002))), .1, .3)


@sfx("step_robot", 6)
def _(r, i):
    y = mix(.62, (0, 1, thump(r.uniform(95, 118), 41, .09)), (0, .4, plate(r, r.uniform(120, 165), 3000, 20, .28, .5, .75, .6)),
            (0, .32, click(r, 250, 3000, .009)), (.018, .5, crunch(r, .4, 300, 3800, 170, .08)), (.02, .32, scatter(r, .55, 11, g_stone, .09)),
            (.07, .13, servo(r, [130, 95, 80], .2) * np.sin(np.pi * tt(.2) / .2)))
    return room(soft(y, 1.6), .09, .35)


@sfx("step_grass", 4)
def _(r, i):
    y = mix(.55, (0, 1, thump(r.uniform(82, 98), 40, .08)), (0, .45, norm(lp(r.standard_normal(9600), 300) * np.exp(-tt(.2) / .04))),
            (.0, .30, crunch(r, .42, 900, 4800, 380, .10)), (.05, .16, hiss(r, .35, 1400, 5200, .05, .07)))
    return room(soft(y, 1.4), .04, .25)


@sfx("land", 2)
def _(r, i):
    y = mix(1.1, (0, 1.1, thump(125 - 9 * i, 35, .2, .9, .04, 2.6)), (0, .5, plate(r, 92 + 12 * i, 3600, 30, .7, .9, .6, .6, .04)),
            (0, .4, click(r, 250, 4000, .012)), (.02, .45, scatter(r, 1, 26, g_stone, .16)), (.05, .3, hiss(r, .5, 900, 4200, .03, .1)),
            (.05, .16, servo(r, [170, 95, 70], .35) * np.sin(np.pi * tt(.35) / .35)))
    return room(soft(y, 1.8), .14, .5)


@sfx("jump_servo", 2)
def _(r, i):
    d = .55
    s = servo(r, [85 + 9 * i, 190, 330, 260], d) * np.minimum(1, tt(d) / .01) * np.exp(-tt(d) / .22)
    return room(soft(mix(.7, (0, .55, s), (0, .7, thump(110, 55, .07)), (0, .6, hiss(r, .5, 900, 5000, .02, .1)), (0, .35, click(r, 300, 3000, .006))), 1.4), .09, .35)


@sfx("thruster", 2)
def _(r, i):
    # fuel lights with a thump, two jets roar for as long as the dash, then the nozzles gasp and tick as they cool
    d = 1.1
    t = tt(d)
    burn = np.minimum(1, t / .006) * np.where(t < .24, 1, np.exp(-(t - .24) / .07))
    roar = 1.3 * norm(lp(r.standard_normal(len(t)), 300 + 40 * i)) + norm(bp(r.standard_normal(len(t)), 300, 2400)) + .45 * norm(bp(r.standard_normal(len(t)), 2400, 9000))
    roar *= 1 + .35 * np.sin(2 * np.pi * (47 + 5 * i) * t) + .2 * np.sin(2 * np.pi * (61 + 4 * i) * t)      # two jets that do not quite agree
    y = mix(d, (0, .9, norm(roar * burn)), (0, 1, thump(150 - 12 * i, 38, .13, .5, .04, 2.6)), (0, .4, click(r, 400, 7000, .008)),
            (.22, .22, hiss(r, .6, 1800, 8000, .03, .12)), (.40, .10, scatter(r, .6, 6, g_metal, .15)))
    return room(soft(y, 2.0), .14, .5)


@sfx("thruster_cough", 2, peak=-9.0)
def _(r, i):
    # two sputters that do not light
    y = mix(.55, (0, .7, thump(120 + 14 * i, 60, .03, .14)), (0, .6, hiss(r, .16, 500, 4200, .004, .025)), (.085 + .02 * i, .45, hiss(r, .3, 400, 3000, .006, .05)),
            (.09 + .02 * i, .35, thump(100, 52, .025, .12)), (.02, .25, click(r, 900, 6000, .003)))
    return room(soft(y, 1.5), .08, .3)


def loop_tone(n, f, r, wob=.004):
    """Periodic motor tone: phase completes whole cycles over the loop."""
    cyc = max(1, round(f * n / SR))
    m = circ_lfo(n, 3, r, -1, 1)
    m = np.cumsum(m - m.mean())
    return 2 * np.pi * (cyc * np.arange(n) / n + wob * f / SR * m)


@sfx("servo_loop", 1, True, False, -9.0)
def _(r, i):
    n = 2 * SR
    p = loop_tone(n, 88, r)
    y = sum(a * np.sin(k * p + k * k) for k, a in ((1, 1), (2, .6), (3, .35), (5, .2), (8, .08)))
    return y * (1 + .15 * np.sin(p / 8)) + .22 * circ_noise(n, [("hp", 500, 1), ("lp", 2600, 1)], r)   # 176 cycles / 8


@sfx("magnet_loop", 1, True, False, -6.0)
def _(r, i):
    n = 2 * SR
    p = loop_tone(n, 60, r, .002)
    q = 2 * np.pi * np.arange(n) / n
    y = np.tanh(2.2 * np.sin(p) + .8 * np.sin(2 * p + 1)) + .35 * np.sin(4 * p) + .2 * np.sin(7 * p + 1)
    y = y * (1 + .28 * np.sin(6 * q)) + .22 * circ_noise(n, [("hp", 700, 1), ("lp", 2600, 1)], r) * (1 + .7 * np.sin(12 * q))
    return circ_eq(y, [("lp", 1800, 1)])


def diesel(n, f, r):
    """An old six-cylinder: uneven strokes, a rattling case and air through the intake."""
    p = loop_tone(n, f, r, .006)
    y = sum(g * np.sin(k * p + a) for k, g, a in ((1, .5, 0), (1.5, .3, 1), (2, .8, .4), (3, 1.0, 2), (4, .35, 1.2), (6, .4, .3), (9, .2, 2)))
    beat = .5 + .5 * np.sin(3 * p)
    y = np.tanh(1.6 * y) + .20 * circ_noise(n, [("hp", 900, 1), ("lp", 3800, 1)], r) * beat ** 3 + .14 * circ_noise(n, [("hp", 150, 1), ("lp", 600, 1)], r)
    return circ_eq(y, [("hp", 45, 1), ("lp", 2400, 1)])


@sfx("truck_engine", 1, True, False, -6.0)
def _(r, i):
    return diesel(3 * SR, 34, r)


@sfx("truck_start", 1, False, False)
def _(r, i):
    d = 2.2
    t = tt(d)
    crank = bp(r.standard_normal(len(t)), 300, 2400) * (.5 + .5 * np.sin(2 * np.pi * 9 * t)) ** 4 * (t < .75)
    run = diesel(len(t), 34, r) * np.clip((t - .65) / .25, 0, 1) * np.clip((d - t) / .8, 0, 1)
    return mix(d, (0, .5, norm(crank)), (0, .9, norm(run)), (.68, .8, thump(120, 45, .16)))


@sfx("truck_horn", 1, False, False)
def _(r, i):
    d = .9
    t = tt(d)
    y = sum(np.tanh(2.5 * np.sin(2 * np.pi * f * t + a)) for f, a in ((233, 0), (294, 1), (349, 2)))
    return lp(y, 2600) * np.minimum(1, t / .03) * np.clip((d - t) / .15, 0, 1)


@sfx("truck_tip", 1, False, False)
def _(r, i):
    d = 1.9
    t = tt(d)
    f = 150 + 70 * np.clip(t / 1.4, 0, 1)
    pump = np.tanh(2 * np.sin(2 * np.pi * np.cumsum(f) / SR)) * .5 + .4 * bp(r.standard_normal(len(t)), 700, 3000)
    pump *= np.minimum(1, t / .1) * np.clip((1.5 - t) / .15, 0, 1)
    return mix(d, (0, .55, norm(pump)), (0, .8, plate(r, 140, 2600, 16, .3, .8)), (1.45, .9, plate(r, 110, 2200, 18, .35, .45)))


@sfx("deposit", 2)
def _(r, i):
    d = 1.7
    y = np.zeros(int(d * SR))
    t0 = 0.0
    while t0 < 1.15:
        g = (g_metal, g_metal, g_plastic, g_glass, g_stone)[r.integers(5)](r) * r.uniform(.3, 1) * np.sin(np.pi * min(1, .25 + t0 / 1.5)) ** .5
        k = int(t0 * SR)
        y[k:k + len(g)] += g[:len(y) - k]
        t0 += r.exponential(.017)
    hopper = plate(r, 96 + 12 * i, 1500, 22, .8, 1.6, .6, .5)
    y = norm(ss.fftconvolve(y, hopper[:SR // 2])[:len(y)]) * .5 + norm(y) * .55
    y = mix(d, (0, .8, y), (0, .7, thump(110, 50, .1)), (.42, .5, thump(100, 48, .09)), (.9, .4, thump(92, 46, .09)), (0, .3, click(r, 300, 3000, .01)))
    y *= np.minimum(1, (d - tt(d)) / .4)
    return room(soft(y, 1.6), .14, .5)


@sfx("haul_grab", 3)
def _(r, i):
    # claws dig in, metal drags over metal, the arm takes the weight
    d = 1.0
    t = tt(.5)
    drag = bp(r.standard_normal(len(t)), 420, 2600) * np.sin(np.pi * t / .5) ** 1.5 * (.6 + .4 * np.sin(2 * np.pi * (23 + 3 * i) * t))
    y = mix(d, (0, .7, scatter(r, .8, 22, g_metal, .2)), (.03, .45, norm(drag)), (.04, .5, crunch(r, .5, 260, 3000, 150, .16)),
            (.20, .9, thump(105 - 8 * i, 46, .11)), (.20, .5, plate(r, 118 + 14 * i, 3000, 22, .5, .7, .6, .6, .03)),
            (.24, .28, servo(r, [70, 120, 105, 90], .55) * np.sin(np.pi * tt(.55) / .55)))
    return room(soft(y, 1.7), .10, .4)


@sfx("haul_drop", 3)
def _(r, i):
    # a heavy bundle hits the drums; they stall, bite and drag it under
    d = 1.9
    growl = tt(1.2)
    motor = np.tanh(2.5 * np.sin(2 * np.pi * np.cumsum(44 + 16 * (growl / 1.2) ** 2) / SR)) * np.sin(np.pi * growl / 1.2) ** .7
    y = mix(d, (0, 1.25, thump(120 - 9 * i, 30, .30, 1.1, .05, 3)), (0, .75, plate(r, 64 + 8 * i, 3400, 36, 1.2, 1.5, .55, .6, .05)),
            (0, .45, click(r, 200, 4500, .014)), (.02, .55, scatter(r, 1.4, 34, g_metal, .3)),
            (.12, .95, crunch(r, 1.3, 180, 3200, 190, .42)), (.14, .38, motor), (.34, .7, thump(90, 38, .14)), (.62, .5, thump(84, 38, .12)),
            (.5, .35, scatter(r, 1.2, 16, g_metal, .3)))
    return room(soft(y, 1.9), .16, .7)


@sfx("bundle", 3)
def _(r, i):
    # loose pieces clatter together, wire cinches tight, and it settles
    zip_ = np.concatenate([click(r, 900, 5200, .003)[:int(.028 * SR)] for _ in range(6)])
    y = mix(1.1, (0, .6, scatter(r, .45, 16, g_metal, .3)), (.26, .35, norm(zip_)), (.42, .8, thump(130 - 9 * i, 55, .09)),
            (.42, .4, plate(r, 170 + 18 * i, 3200, 18, .35, .6, .6, .5, .02)))
    return room(soft(y, 1.5), .10, .4)


@sfx("press_loop", 1, True, False)
def _(r, i):
    n = 4 * SR
    y = np.zeros(n)
    q = 2 * np.pi * np.arange(n) / n
    p = loop_tone(n, 49, r, .003)
    motor = np.tanh(1.8 * np.sin(p) + .7 * np.sin(2 * p) + .4 * np.sin(3 * p + 1))
    y += circ_eq(motor, [("lp", 700, 1)]) * (.16 + .07 * np.sin(q - 1))
    y += .035 * circ_noise(n, [("hp", 300, 1), ("lp", 1800, 1)], r)
    # ram comes down, crushes, releases steam, resets
    s = servo(r, [70, 105, 150, 120], 1.2) * np.sin(np.pi * tt(1.2) / 1.2) ** .8
    for t0, g, x in ((.05, .22, s), (1.25, 1, thump(105, 33, .32, 1.2, .05, 3)), (1.25, .5, plate(r, 71, 3000, 36, 1.4, 1.5, .55, .6, .04)),
                     (1.25, .4, click(r, 200, 4000, .015)), (1.3, .5, crunch(r, .9, 250, 3600, 170, .35)), (1.5, .3, scatter(r, 1, 18, g_metal, .3)),
                     (2.35, .32, hiss(r, 1.1, 1100, 6000, .02, .22)), (2.4, .4, thump(80, 45, .1)), (2.55, .16, s[::-1] * .9),
                     (3.6, .5, thump(100, 48, .1)), (3.6, .25, plate(r, 190, 3000, 16, .4, .5, .6, .6))):
        add_wrap(y, g * x, int(t0 * SR))
    ir = make_ir("press", low=1.0, mid=.8, high=.4, pre=.008, build=.006, seed=6)
    w = circ_reverb(np.stack([y, y]), ir)[0]
    return soft(y + .22 * w, 1.6)


@sfx("bale_done")
def _(r, i):
    y = mix(1.6, (0, 1.1, thump(120, 36, .25, .9, .04, 2.6)), (0, .6, plate(r, 82, 3200, 32, .9, 1.2, .6, .6, .04)), (0, .4, click(r, 250, 3500, .012)),
            (.05, .35, hiss(r, .8, 900, 5000, .02, .16)), (.14, .28, scatter(r, 1.2, 14, g_metal, .15)),
            (.2, .22, tone(note(50), 1.2, .4)), (.2, .18, tone(note(57), 1.2, .4)), (.33, .2, tone(note(62), 1.2, .45)))
    return room(soft(y, 1.6), .16, .6)


# ---------------------------------------------------------------- feedback: machine parts tuned to D
def chime(r, m, d, tau=.35, warm=.5):
    """Struck iron bar with a warm tone inside."""
    f = note(m)
    k = modal(r, f * np.array([1, 2.0, 2.76, 5.4]), [1, .35, .22, .07], np.array([1.6, 1, .5, .2]) * tau * 3, d)
    return norm(k + warm * tone(f, d, tau * 1.3)) * np.minimum(1, (d - tt(d)) / .05)


@sfx("watts")
def _(r, i):
    return room(mix(.75, (0, .5, thump(170, 90, .04)), (0, .15, click(r, 900, 5000, .003)), (0, .5, chime(r, 69, .6, .12)), (.07, .6, chime(r, 74, .6, .17)),
                    (0, .1, servo(r, [220, 440], .16) * np.exp(-tt(.16) / .06))), .12, .4)


@sfx("upgrade", 2)
def _(r, i):
    c = ([50, 57, 62, 66], [52, 59, 64, 69])[i]
    y = mix(1.9, (0, 1, thump(115, 38, .22, .9, .04, 2.4)), (0, .4, plate(r, 110, 3600, 26, .7, 1, .6, .6)), (0, .3, click(r, 400, 5000, .006)),
            (.09, .4, thump(150, 75, .05)), (.09, .25, plate(r, 240, 4000, 14, .3, .5, .6, .6)), (.05, .2, hiss(r, .7, 1000, 5000, .02, .12)),
            *[(.12 + .05 * k, .36, chime(r, m, 1.6, .38)) for k, m in enumerate(c)])
    return room(soft(y, 1.3), .2, .8)


def swell(r, ms, d, peak, rel=None):
    """Warm bowed-metal chord that blooms at `peak` seconds."""
    t = tt(d)
    y = np.zeros(len(t))
    for m in ms:
        f = note(m)
        for det in (-.0022, .0004, .0026):
            v = 1 + .0025 * np.sin(2 * np.pi * r.uniform(4.6, 5.6) * t + r.uniform(0, 6)) * np.clip(t - .3, 0, 1)
            p = 2 * np.pi * np.cumsum(f * (1 + det) * v) / SR + r.uniform(0, 6)
            y += sum(np.sin(k * p) / k ** 1.5 * np.exp(-(k * f / 2600) ** 2) for k in range(1, 9)) * (60 / m) ** .5
    e = np.where(t < peak, (.03 + .97 * np.clip(t / peak, 0, 1) ** 1.7) * np.minimum(1, t / .02), np.exp(-(t - peak) / (rel or (d - peak) / 3)))
    return norm(y * e) * np.minimum(1, (d - t) / .3)


@sfx("upgrade_major")
def _(r, i):
    d = 3.4
    y = mix(d, (0, 1, thump(120, 32, .35, 1.2, .05, 2.8)), (0, .45, plate(r, 73, 3600, 40, 1.4, 1.6, .55, .6, .04)), (0, .35, click(r, 300, 5000, .01)),
            (.05, .2, servo(r, [80, 160, 320], .5) * np.sin(np.pi * tt(.5) / .5)), (.52, .9, thump(130, 36, .3, 1.1)), (.52, .35, plate(r, 146, 4200, 24, .9, 1.2, .55, .6)),
            (0, .45, swell(r, [38, 50, 57, 62, 66, 69], d, .55, .8)), *[(.54 + .07 * k, .3, chime(r, m, 2.4, .5)) for k, m in enumerate((62, 66, 69, 74, 78))])
    return room(soft(y, 1.3), .24, 1.2)


@sfx("denied")
def _(r, i):
    t = tt(.17)
    b = np.tanh(2 * np.sin(2 * np.pi * 98 * t) + np.sin(2 * np.pi * 103.8 * t)) * np.minimum(1, t / .003) * np.minimum(1, (.17 - t) / .03)
    b = lp(b, 1200)
    return room(mix(.5, (0, .7, b), (.2, .6, b * .85), (0, .6, thump(140, 60, .05)), (.2, .5, thump(120, 55, .05)), (0, .15, click(r, 500, 3000, .004))), .08, .3)


@sfx("ui_move", 1, False, False, -9.0)
def _(r, i):
    return mix(.09, (0, .6, plate(r, 620, 3200, 6, .05, .08, .7, .5)), (0, .5, thump(240, 130, .012, .06)))


@sfx("ui_select", 1, False, False, -6.0)
def _(r, i):
    return room(mix(.3, (0, .8, thump(170, 75, .035, .2)), (0, .4, plate(r, 440, 3400, 9, .1, .2, .6, .5)), (0, .2, click(r, 900, 4500, .002)), (.03, .3, chime(r, 69, .22, .06))), .07, .25)


@sfx("ui_open", 1, False, False, -6.0)
def _(r, i):
    s = servo(r, [110, 170, 230], .28) * np.sin(np.pi * tt(.28) / .28)
    return room(mix(.5, (0, .6, thump(140, 65, .04)), (0, .22, click(r, 500, 3500, .004)), (0, .3, s), (0, .3, hiss(r, .3, 700, 3500, .05, .06)), (.25, .5, thump(170, 80, .03)),
                    (.25, .2, plate(r, 380, 3000, 8, .12, .2))), .08, .3)


@sfx("ui_close", 1, False, False, -6.0)
def _(r, i):
    s = servo(r, [220, 150, 95], .22) * np.sin(np.pi * tt(.22) / .22)
    return room(mix(.45, (0, .3, s), (0, .3, click(r, 500, 3000, .004)), (0, .25, hiss(r, .2, 600, 3000, .02, .05)), (.19, .9, thump(130, 52, .05)), (.19, .25, plate(r, 290, 2600, 9, .13, .2))), .08, .3)


@sfx("scan")
def _(r, i):
    t = tt(2.2)
    p = np.sin(2 * np.pi * np.cumsum(587.3 * (1 + .025 * np.exp(-t / .05))) / SR) * np.exp(-t / .28) + .3 * np.sin(2 * np.pi * 293.7 * t) * np.exp(-t / .4)
    p *= np.minimum(1, t / .004)
    y = mix(2.2, (0, .7, p), (0, .7, thump(95, 45, .12)), (.42, .16, p), (.84, .06, p), (0, .12, hiss(r, .9, 500, 2200, .1, .25)))
    return room(y, .5, 1.8, 2.4) * np.minimum(1, (2.4 - tt(2.4)) / .3)


@sfx("battery_low")
def _(r, i):
    a, b = tone(note(62), .3, .16, ((1, 1), (2, .4), (3, .3), (4, .1))), tone(note(57), .5, .2, ((1, 1), (2, .4), (3, .3), (4, .1)))
    return room(mix(.95, (0, .7, a), (.24, .7, b), (0, .5, thump(130, 60, .05)), (.24, .4, thump(110, 55, .05)), (0, .12, servo(r, [130, 90, 60], .8) * np.exp(-tt(.8) / .3))), .14, .5)


@sfx("low_pulse", 1, False, False, -6.0)
def _(r, i):
    # A heartbeat of the motor: two soft blows and the mains hum that swells with them. The game raises its pitch.
    d = .5
    t = tt(d)
    swell = np.minimum(1, t / .05) * np.exp(-t / .14) * np.minimum(1, (d - t) / .05)
    hum = sum(a * np.sin(2 * np.pi * 73.4 * k * t + k) for k, a in ((1, 1), (2, .7), (3, .45), (4, .3), (6, .15)))
    return room(soft(mix(.6, (0, .8, thump(92, 46, .07)), (.13, .5, thump(80, 42, .06)), (0, .35, hum * swell)), 1.3), .08, .3)


@sfx("hopper_full")
def _(r, i):
    # the load drops into place, then a short two-note horn (D and A) from the exhausts
    d = .5
    t = tt(d)
    v = np.zeros(len(t))
    for m, g in ((50, 1), (57, .8)):
        p = 2 * np.pi * np.cumsum(note(m) * (1 - .05 * np.exp(-t / .03))) / SR
        v += g * sum(np.sin(k * p + k) / k * np.exp(-(k * note(m) / 1500) ** 2) for k in range(1, 12))
    v = norm(np.tanh(1.4 * norm(v))) * np.minimum(1, t / .025) * np.minimum(1, (d - t) / .12)
    y = mix(1.1, (0, .9, thump(140, 48, .09)), (0, .6, plate(r, 190, 4200, 22, .35, .5, .6, .6)), (0, .35, click(r, 500, 5000, .006)),
            (.09, .3, plate(r, 260, 4000, 12, .2, .3, .6, .6)), (.16, .65, v), (.16, .12, hiss(r, .6, 700, 3500, .03, .14)))
    return room(soft(y, 1.3), .16, .6)


@sfx("shutdown")
def _(r, i):
    d = 3.4
    t = tt(d)
    f = 30 + 190 * np.exp(-t / .75)
    e = np.minimum(1, t / .005) * np.exp(-t / 1.0)
    m = servo(r, np.interp(np.linspace(0, d, 60), t, f), d) * e
    # three falling, unresolved tones from a dying voice box
    v = mix(d, *[(k * .55, 1 - .22 * k, tone(note(n) * (1 - .01 * k), 1.6, .5, ((1, 1), (2, .3), (3, .2)))) for k, n in enumerate((69, 65, 62))])
    y = mix(d, (0, .5, m), (0, .4, v), (0, .5, thump(110, 50, .1)), (1.75, 1, thump(90, 31, .35, 1.2, .05, 2.4)), (1.75, .4, plate(r, 78, 2500, 26, .9, 1.4, .7, .6)),
            (1.8, .35, scatter(r, 1.5, 16, g_metal, .25)), (1.85, .22, hiss(r, 1.4, 700, 3500, .03, .35)))
    return room(soft(y, 1.3), .25, 1.2)


@sfx("reboot")
def _(r, i):
    d = 2.6
    t = tt(d)
    f = 35 + 170 * (1 - np.exp(-np.maximum(t - .2, 0) / .5))
    m = servo(r, np.interp(np.linspace(0, d, 60), t, f), d) * np.minimum(1, t / .4) * np.exp(-np.maximum(t - 1.1, 0) / .4)
    y = mix(d, (0, 1, thump(120, 40, .14)), (0, .3, click(r, 300, 3000, .008)), (0, .4, m), (.35, .5, thump(130, 55, .07)), (.65, .5, thump(140, 60, .07)),
            *[(.95 + .16 * k, .42, chime(r, n, 1.3, .3, .8)) for k, n in enumerate((62, 65, 69, 74))], (1.43, .4, thump(120, 48, .12)))
    return room(soft(y, 1.3), .2, .9)


@sfx("district_restored")
def _(r, i):
    d = 4.4
    y = mix(d, (0, .55, swell(r, [38, 50, 57, 62], d, 1.5, 1.0)), (0, .6, swell(r, [54, 61, 64, 66, 69, 74], d, 1.6, .95)), (0, .45, thump(100, 36, .3, 1.2)),
            (1.5, .55, thump(100, 33, .4, 1.4)), *[(.35 + .21 * k, .22 + .02 * k, chime(r, m, 2.4, .5)) for k, m in enumerate((62, 66, 69, 73, 76, 78, 81))])
    return room(soft(y, 1.2), .4, 2.2, d)* np.minimum(1, (d - tt(d)) / .6)


@sfx("city_restored")
def _(r, i):
    d = 7.6
    n = len(tt(d))
    y = mix(d, (0, .6, thump(105, 33, .4, 1.4)), (0, .5, swell(r, [35, 47, 54, 59, 62, 66], 2.6, 1.5, .4)), (1.55, .5, swell(r, [31, 43, 55, 59, 62, 66, 69], 2.8, 1.5, .45)),
            (3.05, .72, swell(r, [38, 50, 57, 62, 66, 69, 74, 78], 4.5, .6, 1.3)), (1.55, .5, thump(105, 33, .35, 1.4)), (3.1, .95, thump(110, 30, .5, 1.8, .06, 2.6)),
            *[(b, .24, chime(r, m, 2.6, .55)) for b, m in ((.4, 66), (.8, 71), (1.2, 74), (1.6, 74), (2.0, 78), (2.4, 81), (2.75, 76), (3.1, 78), (3.4, 81), (3.7, 86), (4.3, 81), (5.0, 86))])
    return room(soft(y, 1.2), .45, 2.8, d) * np.minimum(1, (d - np.arange(n) / SR) / 1.2)


@sfx("memory_found", 1, False, False, -6.0)
def _(r, i):
    d = 3.6
    y = mix(d, *[(b, g, chime(r, m, 2.6, .55, .9)) for b, m, g in ((0, 74, .5), (.3, 78, .42), (.72, 76, .38), (1.25, 69, .42), (1.95, 81, .28))],
            (0, .35, swell(r, [50, 57, 62, 66], d, 1.4, .8)), (0, .06, hiss(r, 2, 800, 3000, .3, .6)))
    return room(y, .45, 2.4, d) * np.minimum(1, (d - tt(d)) / .8)


@sfx("bot_chirp", 4, peak=-7.0)
def _(r, i):
    pts = [(520, 700, 0, 880), (700, 560, 0, 620), (480, 480, 0, 760), (820, 660, 0, 980)][i]
    segs, t0 = [], 0.0
    for k, (a, b) in enumerate((pts[:2], (pts[3] * .85, pts[3]))):
        d = [.09, .14][k]
        t = tt(d)
        p = 2 * np.pi * np.cumsum(np.linspace(a, b, len(t))) / SR
        y = (np.sin(p + .9 * np.sin(2 * p)) + .2 * np.sin(3 * p)) * np.minimum(1, t / .003) * np.minimum(1, (d - t) / .025)
        segs.append((t0, .6, y))
        t0 += d + .035
    return room(mix(.36, *segs, (0, .4, thump(230, 120, .03, .15)), (0, .12, click(r, 900, 4000, .003))), .12, .3)


@sfx("birdsong", 3, peak=-9.0)
def _(r, i):
    """Short whistled phrases, like a robin's. Perch.SONG in the game is their length."""
    parts, t0 = [], 0.0
    while t0 < 1.75:
        k = r.uniform(2300, 3100)
        for _ in range(r.integers(2, 4)):
            d = r.uniform(.09, .15)
            u = np.linspace(0, 1, int(d * SR))
            f = np.interp(u, [0, .45, 1], k * np.array([1, r.uniform(1.12, 1.35), r.uniform(.82, 1)]))
            p = 2 * np.pi * np.cumsum(f) / SR
            parts.append((t0, r.uniform(.6, 1), (np.sin(p) + .1 * np.sin(2 * p)) * np.sin(np.pi * u ** .7) ** 1.2))
            t0 += d + r.uniform(.03, .06)
        t0 += r.uniform(.16, .3)
    return room(mix(2.2, *parts), .15, .7)


@sfx("bot_hit", 2)
def _(r, i):
    return room(soft(mix(.5, (0, .8, thump(170, 80, .05)), (0, .6, plate(r, 260 + 60 * i, 4600, 18, .3, .45, .6, .6)), (0, .3, click(r, 900, 6000, .003)),
                         (.01, .25, scatter(r, .4, 5, g_metal, .07))), 1.5), .1, .35)


@sfx("bot_build")
def _(r, i):
    d = 2.4
    hits = [(0, 1.0, 190), (.24, .7, 240), (.42, .8, 215), (.95, 1.0, 160)]
    parts = []
    for t0, g, f in hits:
        parts += [(t0, .7 * g, thump(140, 55, .07)), (t0, .45 * g, plate(r, f, 4200, 18, .4, .6, .6, .6)), (t0, .25 * g, click(r, 600, 5000, .004))]
    y = mix(d, *parts, (.55, .3, servo(r, [180, 420, 380], .35) * np.sin(np.pi * tt(.35) / .35)), (1.0, .25, hiss(r, .6, 1000, 5000, .02, .12)),
            *[(1.15 + .1 * k, .38, chime(r, m, 1.1, .22)) for k, m in enumerate((62, 69, 74))])
    return room(soft(y, 1.4), .15, .6)


@sfx("charge_on", 1, False, False, -4.0)
def _(r, i):
    # a contactor slams shut, then the coil swells up to a warm fifth
    d = 1.7
    t = tt(1.5)
    env = np.minimum(1, t / .30) * np.exp(-np.maximum(0, t - .45) / .40)
    f = 73.4 * (1 + .5 * np.minimum(1, t / .30))
    p = 2 * np.pi * np.cumsum(f) / SR
    hum = (np.tanh(1.6 * np.sin(p)) + .45 * np.sin(2 * p) + .25 * np.sin(3 * p)) * env
    y = mix(d, (0, .9, thump(130, 52, .09)), (0, .5, plate(r, 210, 3600, 16, .3, .5, .6, .6)), (0, .35, click(r, 500, 5000, .004)),
            (.05, .55, norm(hum)), (.24, .30, chime(r, 62, 1.3, .32)), (.36, .30, chime(r, 69, 1.2, .32)), (.08, .10, hiss(r, .5, 2500, 8000, .02, .10)))
    return room(soft(y, 1.4), .16, .7)


@sfx("charge_off", 1, False, False, -6.0)
def _(r, i):
    d = 1.0
    t = tt(.8)
    p = 2 * np.pi * np.cumsum(110 * np.exp(-t / .55)) / SR
    y = mix(d, (0, .8, thump(110, 48, .08)), (0, .4, plate(r, 180, 2800, 14, .25, .4, .6, .6)), (0, .25, click(r, 400, 3500, .004)),
            (.02, .5, np.tanh(1.5 * np.sin(p)) * np.exp(-t / .22)))
    return room(soft(y, 1.3), .10, .4)


@sfx("charge_full", 1, False, False, -6.0)
def _(r, i):
    y = mix(1.6, (0, .5, chime(r, 69, 1.4, .3)), (.10, .5, chime(r, 74, 1.4, .36)), (0, .4, thump(150, 75, .05)))
    return room(soft(y, 1.3), .16, .7)


@sfx("rack_full", 1, False, False, -6.0)
def _(r, i):
    # two soft bars, a third apart. The full battery climbs a fourth
    y = mix(1.7, (0, .45, chime(r, 74, 1.4, .3, .9)), (.22, .5, chime(r, 78, 1.4, .38, .9)))
    return room(y, .16, .7)


@sfx("view_toggle", 1, False, False, -6.0)
def _(r, i):
    s = servo(r, [140, 260, 190], .2) * np.sin(np.pi * tt(.2) / .2)
    return room(mix(.4, (0, .5, thump(160, 80, .03)), (0, .3, click(r, 700, 3500, .003)), (0, .3, s), (.18, .6, thump(190, 85, .03)), (.18, .25, plate(r, 520, 3200, 8, .08, .15))), .07, .25)


# Loudness of everything above 220 Hz against the body blow below it (dB). Keeps the weight, but lets each
# material speak, also on small speakers.
VOICE = {"hit_glass": 1, "break_glass": 2, "hit_metal": 0, "break_metal": 0, "slam": -5, "shockwave": -4, "explosion": -4, "fuse": 3, "break_huge": -3, "land": -4, "thruster": -1, "thruster_cough": 0,
         "step_robot": -3, "step_grass": -4, "hit_rubber": -4, "break_rubber": -3, "hit_soft": -2, "bale_done": -3, "press_loop": -3, "haul_drop": -4, "haul_grab": -1}


def balance(y, name, loop):
    if loop:
        lo = circ_eq(y, [("hp", 38, 2), ("lp", 220, 2)])
        hi = circ_eq(y, [("hp", 38, 2)]) - lo
    else:
        z = np.concatenate([np.zeros(4800), y, np.zeros(4800)])
        z = hp(z, 38)
        lo = lp(lp(z, 220), 220)[4800:4800 + len(y)]        # Linkwitz-Riley split
        hi = hp(hp(z, 220), 220)[4800:4800 + len(y)]
    now = 20 * np.log10(hi.std() / (lo.std() + 1e-9))
    g = np.clip(VOICE.get(name, -2) - now, 0, 13)
    y = lo + hi * db(g)
    return np.tanh(y / np.abs(y).max() * 1.5)      # catch the first spike, raise the body


def files():
    out = []
    for name, (_, n, loop, numbered, peak) in S.items():
        # a single one-shot keeps its bare name; families are numbered from _0
        out += [(f"{name}_{i}" if n > 1 else name, name, i, loop, peak) for i in range(n)]
    return out


if __name__ == "__main__":
    want = tuple(sys.argv[1:])
    for fn, name, i, loop, peak in files():
        if want and not fn.startswith(want):
            continue
        y = np.asarray(S[name][0](rng_for("sfx", name, i), i), float)
        y = balance(y, name, loop)
        if loop:
            y = y - y.mean()
        else:
            a = np.flatnonzero(np.abs(y) > .02 * np.abs(y).max())
            y = y[max(0, a[0] - 48):]                                   # tight start
            y[:16] *= np.linspace(0, 1, 16)
            e = np.flatnonzero(np.abs(y) > .0012 * np.abs(y).max())
            y = y[:min(len(y), e[-1] + 960)]
            k = min(960, len(y) // 4)
            y[-k:] *= np.linspace(1, 0, k)
        encode(f"{OUT}/sfx/{fn}.ogg", y / np.abs(y).max() * db(peak), 5, loop)
    print(len(files()), "sfx")

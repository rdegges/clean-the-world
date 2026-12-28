"""Instruments built from physical-ish models. Struck/plucked ones return stereo notes;
sustained ones go through `ensemble`, which plays whole legato phrases with many players."""
import functools
import numpy as np
import scipy.signal as ss
from scipy.ndimage import gaussian_filter1d
from dsp import SR, mtof, rng_for, add_wrap, pan, db

F = np.float32


# ---------------------------------------------------------------- struck / plucked
def _partials(freqs, amps, taus, n, rng, tau2=None, mix2=0.0, rise=0.004):
    """Sum of decaying sines, optional slow second stage."""
    t = np.arange(n, dtype=F) / F(SR)
    y = np.zeros(n, F)
    for i, (f, a, tau) in enumerate(zip(freqs, amps, taus)):
        if f > 17000 or a < 1e-5:
            continue
        m = min(n, int(SR * (tau2[i] if tau2 is not None else tau) * 8) + 200)
        tt = t[:m]
        e = np.exp(-tt / F(tau))
        if tau2 is not None:
            e = e * F(1 - mix2) + F(mix2) * np.exp(-tt / F(tau2[i]))
        ph = np.arange(m) * (f / SR)
        y[:m] += F(a) * e * np.sin((2 * np.pi * (ph - np.floor(ph)) + rng.uniform(0, 6.28)).astype(F))
    r = max(2, int(rise * SR))
    y[:r] *= (0.5 - 0.5 * np.cos(np.linspace(0, np.pi, r))).astype(F)
    return y


@functools.lru_cache(maxsize=400)
def _felt(m, layer, variant):
    rng = rng_for("felt", m, layer, variant)
    v = (layer + .5) / 8
    f0 = float(mtof(m))
    B = 1.1e-4 * 2 ** ((m - 48) / 14)
    k = np.arange(1, min(42, int(8500 / f0)) + 1)
    f = k * f0 * np.sqrt(1 + B * k ** 2)
    fc = 420 + 1500 * v ** 1.3 + f0 * 0.9
    a = np.abs(np.sin(np.pi * k * 0.117)) ** 0.7 / k ** 0.55 * np.exp(-(f / fc) ** 1.15)
    a *= rng.uniform(.75, 1.25, len(k))
    base = 3.4 * 2 ** (-(m - 45) / 17)
    tau = base / (1 + (f / 1300) ** 1.2)
    n = int(SR * min(11, base * 5 + 1.5))
    out = np.zeros((2, n), F)
    for s, (det, pl) in enumerate(((-.45, .8), (.35, .35), (.05, .6))):
        d = 2 ** ((det + rng.normal(0, .12)) / 1200)
        y = _partials(f * d, a * rng.uniform(.8, 1.2, len(k)), tau * .42, n, rng, tau * 1.7, .3,
                      rise=.0065 - .003 * v)
        out[0] += y * F(np.sqrt(pl))
        out[1] += y * F(np.sqrt(1 - pl))
    out /= np.abs(out).max() * 1.1
    # hammer: felt thump, key-bed knock, a breath of mechanism noise
    h = int(.16 * SR)
    th = np.arange(h) / SR
    nz = ss.lfilter(*ss.butter(2, [120 / (SR / 2), (500 + 900 * v) / (SR / 2)], "band"), rng.standard_normal(h))
    knock = sum(np.sin(2 * np.pi * fq * th + rng.uniform(0, 6)) * np.exp(-th / tq) * g
                for fq, tq, g in ((83, .03, .5), (142, .022, .4), (231, .014, .3), (415, .009, .12)))
    thump = (nz * np.exp(-th / .011) * .5 + knock * .5) * (.05 + .10 * v)
    thump[:48] *= np.linspace(0, 1, 48)
    out[:, :h] += thump.astype(F)
    return out * F(.14 + .86 * v ** 1.4)


def damp(x, dur, rel):
    """Apply a damper after `dur` seconds."""
    n = min(x.shape[-1], int((dur + rel * 7) * SR))
    y = x[..., :n].copy()
    d = int(dur * SR)
    if d < n:
        y[..., d:] *= np.exp(-np.arange(n - d) / (rel * SR)).astype(F)
    k = min(n, 1500)
    y[..., -k:] *= np.linspace(1, 0, k, dtype=F)
    return y


def felt_piano(m, v, dur, rng):
    x = _felt(int(m), int(np.clip(v * 8, 0, 7.9)), int(rng.integers(2)))
    y = damp(x, dur, .16)
    p = np.clip((m - 60) / 50, -.5, .5)
    y[0] *= F(1 - max(0, p) * .5)
    y[1] *= F(1 + min(0, p) * .5)
    return y * F(.9 + .2 * v)


@functools.lru_cache(maxsize=400)
def _tine(m, layer):
    """Electric piano: a tine through an asymmetric magnetic pickup."""
    rng = rng_for("tine", m, layer)
    v = (layer + .5) / 8
    f0 = float(mtof(m))
    tau = 2.6 * 2 ** (-(m - 50) / 20)
    n = int(SR * min(9, tau * 5 + 1))
    t = np.arange(n) / SR
    x = np.exp(-t / tau) * np.sin(2 * np.pi * f0 * t)
    x += .05 * v * np.exp(-t / (tau * .5)) * np.sin(2 * np.pi * f0 * 2.003 * t + 1)
    x += (.05 + .22 * v) * np.exp(-t / .07) * np.sin(2 * np.pi * f0 * 6.27 * t) * (f0 < 1200)
    off = .32
    g = .45 + .75 * v
    y = 1 / (1 + (g * x + off) ** 2 * 2.2)
    y -= gaussian_filter1d(y[::16], 200, mode="nearest").repeat(16)[:n]
    y = np.gradient(y) / (2 * np.pi * f0 / SR)
    y = ss.lfilter(*ss.butter(1, (1300 + 2600 * v) / (SR / 2)), y)
    h = int(.05 * SR)
    y[:h] += .025 * ss.lfilter(*ss.butter(2, 900 / (SR / 2)), rng.standard_normal(h)) * np.exp(-np.arange(h) / 400)
    y[:120] *= np.linspace(0, 1, 120)
    y /= np.abs(y).max()
    return (y * (.2 + .8 * v ** 1.2)).astype(F)


def tape_ep(m, v, dur, rng):
    y = damp(_tine(int(m), int(np.clip(v * 8, 0, 7.9))), dur, .11)
    n = len(y)
    trem = .13 * np.sin(2 * np.pi * 3.1 * np.arange(n) / SR + rng.uniform(0, 6))
    return np.stack([y * (1 + trem), y * (1 - trem)]).astype(F) * F(.8)


@functools.lru_cache(maxsize=600)
def _pluck(m, layer, variant, kind):
    rng = rng_for("pluck", m, layer, variant, kind)
    v = (layer + .5) / 8
    f0 = float(mtof(m))
    t60, damping, cut, pos = {"zither": (6.0, .32, 2600, .13), "harp": (4.2, .6, 1300, .3)}[kind]
    P = SR / f0
    D = int(P - 1.5)
    fr = P - 1 - D
    T = t60 * 2 ** (-(m - 57) / 22)
    g = 10 ** (-3 * P / SR / T)
    loop = g * np.convolve([damping / 2, 1 - damping, damping / 2], [1 - fr, fr])
    a = np.zeros(D + 4)
    a[0] = 1
    a[D:D + 4] -= loop
    n = int(SR * min(7, T * 1.1 + .5))
    e = np.zeros(n)
    L = int(P)
    ex = rng.standard_normal(L)
    ex = ss.lfilter(*ss.butter(2, min(.9, (cut * (.5 + 1.6 * v) + f0) / (SR / 2))), np.concatenate([ex, ex]))[L:]
    ex -= ex.mean()
    ex = ex - .8 * np.roll(ex, max(1, int(L * pos)))
    e[:L] = ex
    y = ss.lfilter([1], a, e)
    # wooden body
    for fb, q, gb in ((190, 6, .5), (410, 7, .4), (780, 8, .25)):
        b, aa = ss.iirpeak(fb / (SR / 2), q)
        y = y + gb * ss.lfilter(b, aa, y)
    y = ss.lfilter(*ss.butter(1, 60 / (SR / 2), "high"), y)
    y[:60] *= np.linspace(0, 1, 60)
    y[-3000:] *= np.linspace(1, 0, 3000)
    y /= np.abs(y).max()
    return (y * (.2 + .8 * v ** 1.2)).astype(F)


def zither(m, v, dur, rng, bend=None):
    y = _pluck(int(m), int(np.clip(v * 8, 0, 7.9)), int(rng.integers(3)), "zither")
    y = damp(y, max(dur, 1.0), .35)
    n = len(y)
    t = np.arange(n) / SR
    c = np.zeros(n)
    if bend == "press":      # left hand presses in to the note from below
        c = -190 * np.exp(-np.maximum(t - .05, 0) / .05)
    elif bend == "vib":
        c = 26 * np.clip((t - .25) * 3, 0, 1) * np.exp(-t / 1.6) * np.sin(2 * np.pi * 5.1 * t)
    if bend:
        y = np.interp(np.cumsum(2 ** (c / 1200)) - 1, np.arange(n), y, right=0).astype(F)
    return pan(y, np.clip((m - 66) / 40, -.45, .45) + .1)


def harp(m, v, dur, rng):
    y = damp(_pluck(int(m), int(np.clip(v * 8, 0, 7.9)), int(rng.integers(3)), "harp"), max(dur, 1.5), .5)
    return pan(y, np.clip((m - 64) / 40, -.5, .5))


@functools.lru_cache(maxsize=200)
def _bell(m, layer):
    rng = rng_for("bell", m, layer)
    v = (layer + .5) / 8
    f = float(mtof(m)) * np.array([1, 1.004, 2.756, 5.404, 8.93])
    a = np.array([1, .5, .22 * v + .05, .10 * v, .03 * v])
    y = _partials(f, a, np.array([1.3, 1.1, .35, .12, .05]) * 2 ** (-(m - 84) / 24), int(4.5 * SR), rng, rise=.002)
    y[-2000:] *= np.linspace(1, 0, 2000, dtype=F)
    return y / np.abs(y).max() * F(.3 + .7 * v)


def bell(m, v, dur, rng):
    """Soft celesta / music-box tine."""
    return pan(_bell(int(m), int(np.clip(v * 8, 0, 7.9))), rng.uniform(-.5, .5))


@functools.lru_cache(maxsize=60)
def _drum(f0, layer, variant, rattle, tau):
    rng = rng_for("drum", f0, layer, variant, rattle)
    v = (layer + .5) / 8
    n = int(2.4 * SR)
    t = np.arange(n) / SR
    bend = 1 + .35 * v * np.exp(-t / .035)
    ph = 2 * np.pi * np.cumsum(bend) / SR
    y = np.zeros(n)
    for r, a, q in ((1, 1, 1), (1.594, .55, .55), (2.136, .35, .4), (2.296, .2, .35), (2.653, .16, .28), (3.6, .1, .15)):
        y += a * np.exp(-t / (tau * q)) * np.sin(ph * f0 * r * rng.uniform(.99, 1.01) + rng.uniform(0, .6))
    nz = ss.lfilter(*ss.butter(2, (350 + 900 * v) / (SR / 2)), rng.standard_normal(n)) * np.exp(-t / .018)
    y += nz * .9
    if rattle:
        w = ss.lfilter(*ss.butter(2, [900 / (SR / 2), 3800 / (SR / 2)], "band"), rng.standard_normal(n))
        y += rattle * w * np.exp(-t / .11) * (1 - np.exp(-t / .004))
    y[:80] *= np.linspace(0, 1, 80)
    y[-2000:] *= np.linspace(1, 0, 2000)
    return (y / np.abs(y).max() * (.15 + .85 * v ** 1.3)).astype(F)


def drum(v, rng, f0=52.0, rattle=0.0, tau=.5):
    return _drum(f0, int(np.clip(v * 8, 0, 7.9)), int(rng.integers(4)), rattle, tau)


# ---------------------------------------------------------------- sustained: phrase engine
TS, LV = 2048, 10


@functools.lru_cache(maxsize=300)
def _tables(spec, h, f0q):
    """LV wavetables from dark to bright. h harmonics, reference pitch f0q (Hz)."""
    k = np.arange(1, h + 1)
    f = k * f0q
    slope, lo, hi, order, shape = {
        "strings": (1.0, 480, 5200, 2.0, .45 + .55 * np.abs(np.sin(np.pi * k * .137))),
        "glottal": (1.35, 900, 4200, 1.6, np.ones(h)),
        "brass": (.65, 170, 2600, 2.6, np.ones(h)),
        "reed": (.8, 700, 3600, 2.2, np.where(k % 2, 1, .55) * (1 + .4 * np.cos(k * 1.3))),
        "saw": (1.0, 180, 4600, 3.4, np.ones(h)),
        "cable": (.9, 350, 5200, 2.0, .15 + np.abs(np.sin(k * k * 1.7))),
    }[spec]
    rng = rng_for("tab", spec, h)
    ph = rng.uniform(-.9, .9, h) if spec != "glottal" else rng.uniform(0, 6.28, h)
    x = np.arange(TS + 1) / TS
    S = np.sin(2 * np.pi * np.outer(k, x) + ph[:, None])
    out = np.zeros((LV, TS + 1))
    for i, fc in enumerate(np.geomspace(max(lo, f0q * .8), max(hi, f0q * 3), LV)):
        res = 1 + (.9 * np.exp(-.5 * (np.log2(f / fc) / .35) ** 2) if spec == "saw" else 0)
        a = shape / k ** slope * res / (1 + (f / fc) ** order)
        w = a @ S
        out[i] = w / np.sqrt(np.mean(w[:-1] ** 2))
    return out.astype(F)


PRESETS = {
    # players, detune cents, vibrato cents/Hz, glide s, attack, release, note dip, swell, bright base/amount, noise, spread
    "violins": dict(spec="strings", n=7, det=7, vib=13, rate=5.5, glide=.035, att=.28, rel=.28, dip=.25, swell=.22, b0=.18, b1=.5, noise=.05, spread=.7),
    "violas": dict(spec="strings", n=5, det=6, vib=10, rate=5.2, glide=.04, att=.45, rel=.4, dip=.18, swell=.25, b0=.14, b1=.42, noise=.05, spread=.6),
    "cellos": dict(spec="strings", n=4, det=5, vib=11, rate=5.0, glide=.045, att=.3, rel=.35, dip=.2, swell=.25, b0=.14, b1=.5, noise=.05, spread=.4),
    "cello": dict(spec="strings", n=1, det=2, vib=15, rate=5.2, glide=.05, att=.2, rel=.25, dip=.28, swell=.3, b0=.16, b1=.55, noise=.07, spread=0),
    "erhu": dict(spec="strings", n=1, det=2, vib=24, rate=5.8, glide=.075, att=.13, rel=.18, dip=.15, swell=.3, b0=.3, b1=.4, noise=.06, spread=0),
    "basses": dict(spec="strings", n=3, det=4, vib=4, rate=4.6, glide=.05, att=.4, rel=.4, dip=.2, swell=.15, b0=.12, b1=.35, noise=.04, spread=.25),
    "choir": dict(spec="glottal", n=9, det=13, vib=22, rate=5.1, glide=.07, att=.55, rel=.5, dip=.15, swell=.3, b0=.3, b1=.4, noise=.22, spread=.85),
    "horns": dict(spec="brass", n=3, det=4, vib=3, rate=4.8, glide=.03, att=.16, rel=.22, dip=.3, swell=.3, b0=.1, b1=.6, noise=.03, spread=.35),
    "foghorn": dict(spec="brass", n=3, det=6, vib=0, rate=4, glide=.09, att=.7, rel=.7, dip=.2, swell=.35, b0=.05, b1=.5, noise=.09, spread=.3),
    "organ": dict(spec="reed", n=3, det=9, vib=2, rate=3.7, glide=.004, att=.09, rel=.1, dip=.5, swell=.05, b0=.32, b1=.3, noise=.09, spread=.5),
    "synth": dict(spec="saw", n=4, det=9, vib=3, rate=.7, glide=.02, att=.5, rel=.6, dip=.1, swell=.3, b0=.12, b1=.45, noise=.0, spread=.9),
    "cables": dict(spec="cable", n=3, det=5, vib=5, rate=.9, glide=.1, att=1.3, rel=1.1, dip=.3, swell=.5, b0=.2, b1=.5, noise=.14, spread=.8),
}


def ensemble(buf, notes, preset, rng, vib=1.0, bright=0.0, **over):
    """Play one legato line in stereo circular buf. notes: [(t0, t1, midi, vel)] in seconds, sorted."""
    p = dict(PRESETS[preset], **over)
    phrases, cur = [], []
    for nt in notes:
        if cur and nt[0] - cur[-1][1] > .06:
            phrases.append(cur)
            cur = []
        cur.append(nt)
    if cur:
        phrases.append(cur)
    HOP = 64
    CR = SR / HOP
    for ph in phrases:
        t0, t1 = ph[0][0], ph[-1][1]
        nc = int((t1 - t0 + p["rel"] * 7) * CR) + 4
        n = (nc - 1) * HOP
        tc = np.arange(nc) / CR
        on = np.array([x[0] - t0 for x in ph])
        ln = np.array([x[1] - x[0] for x in ph])
        pit = np.array([x[2] for x in ph], float)
        vel = np.array([x[3] for x in ph], float)
        fref = float(mtof(pit.mean()))
        tab = _tables(p["spec"], int(min(110, max(3, 13000 / float(mtof(pit.max()))))), round(fref, -1) or 10.0)
        si = np.arange(n) / HOP
        ci = np.arange(nc)
        mix = np.zeros((2, n), F)
        ampsum = np.zeros(nc)
        for k in range(p["n"]):
            o = on + rng.normal(0, .014, len(on)) * (p["n"] > 1)
            o[0] = max(0, o[0] - on[0]) if p["n"] > 1 else 0
            o = np.maximum.accumulate(o)
            idx = np.clip(np.searchsorted(o, tc, "right") - 1, 0, len(on) - 1)
            since = np.maximum(tc - o[idx], 0)
            x = np.clip(since / ln[idx], 0, 1)
            pc = gaussian_filter1d(pit[idx], max(.3, p["glide"] * CR * rng.uniform(.8, 1.2)), mode="nearest")
            lv = gaussian_filter1d(vel[idx], .07 * CR, mode="nearest")
            drift = gaussian_filter1d(rng.standard_normal(nc + 1000), CR * .35)[500:500 + nc] * np.sqrt(CR * .35 * 3.5)
            r = p["rate"] * rng.uniform(.93, 1.07) * (1 + .05 * drift)
            vd = p["vib"] * vib * rng.uniform(.7, 1.2) * np.clip((since - .18) / .5, 0, 1)
            cents = p["det"] * rng.normal(0, .6) * (k > 0 or p["n"] == 1) + 2.5 * drift + \
                vd * np.sin(2 * np.pi * np.cumsum(r) / CR + rng.uniform(0, 6.28))
            f = mtof(pc + cents / 100)
            a = lv * (1 - p["dip"] * np.exp(-since / .07)) * (1 - p["swell"] * (1 - np.sin(np.pi * x ** .8)) * .8)
            att = np.clip(tc / p["att"] / rng.uniform(.8, 1.2), 0, 1)
            a = a * (att * att * (3 - 2 * att))
            late = tc - (t1 - t0) + rng.uniform(0, .04)
            a = a * np.where(late > 0, np.exp(-np.maximum(late, 0) / p["rel"]), 1) * (1 + .07 * drift)
            a = gaussian_filter1d(np.maximum(a, 0), 3)
            a[-40:] *= np.linspace(1, 0, 40)
            ampsum += a / p["n"]
            br = np.clip(p["b0"] + bright + p["b1"] * a, 0, .98) * (LV - 1)
            phs = rng.random() + np.cumsum(np.interp(si, ci, f)) / SR
            pos = ((phs - np.floor(phs)) * TS).astype(F)
            i = np.minimum(pos.astype(np.int32), TS - 1)
            fr = pos - i
            b = np.interp(si, ci, br).astype(F)
            j = np.minimum(b.astype(np.int32), LV - 2)
            fb = b - j
            flat = tab.ravel()
            q = j * (TS + 1) + i
            w = (flat[q] * (1 - fr) + flat[q + 1] * fr) * (1 - fb) + \
                (flat[q + TS + 1] * (1 - fr) + flat[q + TS + 2] * fr) * fb
            w *= np.interp(si, ci, a).astype(F)
            pp = 0 if p["n"] == 1 else p["spread"] * (2 * k / (p["n"] - 1) - 1)
            th = (pp + 1) * np.pi / 4
            mix[0] += w * F(np.cos(th))
            mix[1] += w * F(np.sin(th))
        mix /= F(p["n"] ** .6)
        if p["noise"]:
            nz = rng.standard_normal((2, n)).astype(F)
            lo, hi = (700, 5000) if p["spec"] == "glottal" else (max(400, fref * 1.5), 5200)
            nz = ss.lfilter(*ss.butter(2, [lo / (SR / 2), hi / (SR / 2)], "band"), nz, axis=-1)
            nz *= np.interp(si, ci, ampsum * (1 + .5 * np.exp(-tc / .15)))
            mix += (nz * p["noise"] * 1.6).astype(F)
        add_wrap(buf, mix, t0 * SR)


# body / vowel colours, applied per stem as zero-phase EQ
BODY = {
    "violins": [("hp", 170, 2), ("pk", 290, 3, .18), ("pk", 480, 3, .2), ("pk", 1100, 2.5, .3), ("pk", 1600, -3, .3), ("pk", 2700, 2, .35), ("lp", 6500, 1.5)],
    "cello": [("hp", 55, 2), ("pk", 110, 2, .25), ("pk", 220, 3.5, .2), ("pk", 420, 2.5, .25), ("pk", 750, -3, .3), ("pk", 1500, 2, .4), ("lp", 5000, 1.5)],
    "ah": [("hp", 130, 2), ("pk", 640, 9, .28), ("pk", 1080, 7, .2), ("pk", 2550, 6, .2), ("pk", 1700, -7, .25), ("lp", 5200, 2)],
    "oo": [("hp", 130, 2), ("pk", 330, 8, .3), ("pk", 760, 5, .25), ("pk", 1500, -9, .5), ("pk", 2500, 3, .2), ("lp", 3600, 2)],
    "brass": [("hp", 45, 2), ("pk", 420, 2.5, .5), ("lp", 4200, 1.5)],
    "organ": [("hp", 90, 1), ("pk", 380, 3, .25), ("pk", 900, 2.5, .3), ("pk", 1900, -3, .4), ("lp", 4200, 1.5)],
}

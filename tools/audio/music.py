"""Arranges and renders every music track.  usage: music.py [name ...]  e.g. music.py portland_0 title"""
import sys
import time
from multiprocessing import Pool
import numpy as np
import scipy.fft as sf
from dsp import (SR, OUT, rng_for, add_wrap, pan, circ_reverb, circ_noise, circ_lfo, circ_eq, eq_curve, wow,
                 make_ir, lufs, glue, limit, soft, encode, db)
import instruments as I
import theory as th
from scores import CITIES, parsed

TARGET = [-18.0, -17.3, -16.7, -16.0]
HALLS = {
    "portland": dict(low=4.6, mid=3.6, high=1.0, seed=11), "los_angeles": dict(low=4.0, mid=3.4, high=1.3, seed=12),
    "san_francisco": dict(low=6.5, mid=5.2, high=1.1, pre=.035, build=.06, seed=13),
    "miami": dict(low=3.2, mid=2.9, high=1.2, seed=14), "washington_dc": dict(low=6.0, mid=4.8, high=1.4, pre=.03, build=.05, seed=15),
    "hong_kong": dict(low=3.6, mid=3.2, high=1.4, seed=16), "title": dict(low=6.0, mid=4.6, high=1.2, pre=.03, seed=17),
    "finale": dict(low=5.0, mid=4.0, high=1.5, pre=.028, seed=18),
}


class Arr:
    """One track: a beat grid, named stems (each mixed to a target loudness), and players."""

    def __init__(self, name, mood, tail=0.0):
        self.s = parsed(name)
        self.name, self.mood = name, mood
        self.beats, self.bars = self.s["beats"], self.s["bars"]
        self.total = self.beats * self.bars
        self.n = sf.next_fast_len(int(round((self.total * 60 / self.s["bpm"] + tail) * SR)), real=True)
        self.dur = self.n / SR - tail
        self.spb = self.dur / self.total
        self.stems, self.cfg = {}, {}
        self.arc = np.ones(self.bars)
        self.mel, self.dark, self.light = self.s["theme"], self.s["dark"], self.s["light"]
        self.ph = self.s["phrase"]
        self.nv = {}

    def T(self, beat):
        """Shared rubato: phrases lean forward then breathe. Same for all moods, so they stay in sync."""
        w = 2 * np.pi * beat / self.ph
        return (beat - .07 * np.sin(w) - .035 * np.sin(2 * w)) * self.spb

    def stem(self, name, level, send=.4, body=None, wow_=0.0, trim=()):
        self.stems[name] = np.zeros((2, self.n), np.float32)
        self.cfg[name] = (level, send, list(I.BODY.get(body, [])) + list(trim), wow_)
        self.nv[name] = rng_for(self.name, self.mood, name)

    def dyn(self, beat):
        x = beat / self.beats
        return np.interp(x, np.arange(self.bars) + .5, self.arc, period=self.bars)

    def bars_of(self, ev, a, b):
        """Events in bars a..b (1-based, inclusive)."""
        return [e for e in ev if (a - 1) * self.beats <= e[0] < b * self.beats]

    # -- players
    def strike(self, stem, inst, ev, vel=.5, ring=1.0, late=0.0, jit=.011, oct=0, accent=.010, **kw):
        r = self.nv[stem]
        if not ev:
            return
        mean = np.mean([e[2] for e in ev])
        for e in ev:
            b, d, m = e[:3]
            v = vel * (.22 + .8 * self.dyn(b)) * (1 + accent * (m - mean)) * (1 + r.normal(0, .07)) * (e[3] if len(e) > 3 else 1)
            t = self.T(b) + late + r.normal(0, jit)
            y = inst(m + oct, float(np.clip(v, .04, .97)), self.T(b + d) - self.T(b) + ring * self.spb, r, **kw)
            add_wrap(self.stems[stem], y if y.ndim == 2 else np.stack([y, y]), round(t * SR))

    def sing(self, stem, preset, ev, vel=.5, lead=.07, oct=0, at=0.0, accent=.012, breathe=True, **kw):
        """Legato line; `at` pans the whole line."""
        if not ev:
            return
        r = self.nv[stem]
        mean = np.mean([e[2] for e in ev])
        notes = []
        for i, (b, d, m) in enumerate(ev):
            t0, t1 = self.T(b) - lead, self.T(b + d) - lead
            nxt = ev[i + 1][0] if i + 1 < len(ev) else b + d + 9
            if breathe and abs((b + d) % self.ph) < 1e-6 and nxt - b - d < 1e-6:
                t1 -= .16
            v = vel * (.18 + .84 * self.dyn(b + d / 2)) * (1 + accent * (m - mean)) * (1 + r.normal(0, .04))
            notes.append((t0, t1, m + oct, v))
        if at:
            tmp = np.zeros_like(self.stems[stem])
            I.ensemble(tmp, notes, preset, r, **kw)
            a = (at + 1) * np.pi / 4
            self.stems[stem][0] += tmp[0] * np.cos(a) * 1.414
            self.stems[stem][1] += tmp[1] * np.sin(a) * 1.414
        else:
            I.ensemble(self.stems[stem], notes, preset, r, **kw)

    def pad(self, stem, preset, ch, n, lo, hi, vel=.4, bars=None, **kw):
        lines = th.voice_lines(ch, th.voice(ch, n, lo, hi))
        for i, ln in enumerate(lines):
            if bars:
                ln = self.bars_of(ln, *bars)
            self.sing(stem, preset, ln, vel=vel * (1.08 if i == len(lines) - 1 else 1), at=.5 * (2 * i / max(1, n - 1) - 1),
                      breathe=False, lead=.15, accent=0, **kw)

    def arp(self, stem, inst, ch, n, lo, hi, pattern, step, vel=.35, bars=None, bass=None, ring=1.5, skip=0.0, **kw):
        """Broken chords. pattern holds voice indices; 'b' = bass note; None = rest."""
        vo = th.voice(ch, n, lo, hi)
        r = self.nv[stem]
        ev = []
        for c, v in zip(ch, vo):
            for k in range(int(round(c[1] / step))):
                bt = c[0] + k * step
                p = pattern[int(round((bt % self.ph) / step)) % len(pattern)]
                if k == 0 and bass:
                    p = "b"
                if p is None or (k and r.random() < skip):
                    continue
                m = th.bass_line([c], bass or 36)[0][2] if p == "b" else int(v[p % n]) + 12 * (p // n)
                acc = 1.15 if k == 0 else (.95 if (bt % 1) == 0 else .8)
                ev.append((bt, step, m, acc))
        if bars:
            ev = self.bars_of(ev, *bars)
        self.strike(stem, inst, ev, vel, ring=ring, accent=.004, **kw)

    def block(self, stem, inst, ch, n, lo, hi, vel=.35, bars=None, at=0.0, roll=.018, ring=.5, bass=None):
        vo = th.voice(ch, n, lo, hi)
        for c, v in zip(ch, vo):
            notes = ([th.bass_line([c], bass)[0][2]] if bass else []) + list(v)
            for i, m in enumerate(notes):
                ev = [(c[0] + at + i * roll / self.spb, c[1] - at, int(m))]
                if not bars or self.bars_of([c], *bars):
                    self.strike(stem, inst, ev, vel, ring=ring, jit=.006)

    def noise(self, stem, bands, lfo_rate=.15, lo=.3):
        r = self.nv[stem]
        x = circ_noise(self.n, bands, r, 2)
        self.stems[stem] += (x * circ_lfo(self.n, lfo_rate, r, lo, 1.0)).astype(np.float32) * .1

    # -- mix
    def render(self, target, tilt=()):
        n = self.n
        f = sf.rfftfreq(n, 1 / SR)
        dry = np.zeros((2, len(f)), np.complex128)
        wet = np.zeros_like(dry)
        rep = []
        for name, x in self.stems.items():
            level, send, bands, w = self.cfg[name]
            if not np.any(x):
                continue
            if w:
                x = wow(x, w, self.nv[name])
            X = sf.rfft(x.astype(np.float64), axis=-1) * eq_curve(f, bands)
            l = lufs(sf.irfft(X, n, axis=-1))
            g = 10 ** ((level - l) / 20)
            rep.append(f"{name}:{l:.0f}>{level}")
            dry += X * g
            wet += X * g * send
        rev = circ_reverb(sf.irfft(wet, n, axis=-1), make_ir(self.name, **HALLS[self.name]))
        R = sf.rfft(rev, axis=-1) * eq_curve(f, [("hp", 110, 1), ("pk", 300, -2, .6)])
        y = sf.irfft((dry + R) * eq_curve(f, [("hp", 30, 2), ("pk", 260, -1.5, .6), ("lp", 15000, 3)] + list(tilt)), n, axis=-1)
        y *= db(-19 - lufs(y))
        y = soft(y, 1.15)
        y = glue(y, -17, 1.5)
        for _ in range(3):
            y = limit(y * db(target - lufs(y)), -2.0)
        y -= y.mean(axis=1, keepdims=True)
        self.report = " ".join(rep)
        return y


DARK_TILT = {0: [("hs", 2600, -5)], 1: [("hs", 3000, -3)], 2: [("hs", 4000, -.5)], 3: [("hs", 3500, 2.0)]}


def arc(a, *pts):
    """Set intensity breakpoints: (bar, level) ..."""
    b, l = zip(*pts)
    a.arc = np.interp(np.arange(a.bars), np.array(b) - 1, l)


def ember_harmony(a, from_bar):
    """Grief for most of the form, then the light harmony breaks through at the end."""
    cut = (from_bar - 1) * a.beats
    return [c for c in a.dark if c[0] < cut] + [c for c in a.light if c[0] >= cut]


# ------------------------------------------------------------------------------- cities
def portland(a):
    """Rain-soaked felt piano and low cello."""
    m = a.mood
    a.stem("rain", [-40, -41, -43, -45][m], .1)
    a.noise("rain", [("hp", 900, 1), ("lp", 5000, 1), ("pk", 2200, 4, .6)], .3, .5)
    a.stem("drip", [-34, -34, -36, -38][m], 1.2)
    r = a.nv["drip"]
    ch = a.dark if m < 2 else a.light
    a.strike("drip", I.bell, [(b, 1, int(r.choice(th.at(ch, b)[2])) + 72) for b in np.sort(r.uniform(0, a.total, [14, 18, 22, 26][m]))], .25)
    a.stem("cello", [-21, -21, -21.5, -21][m], .5, "cello")
    a.stem("piano", [-20, -19, -18.5, -19.5][m], .45, wow_=[14, 9, 5, 3][m], trim=[("pk", 350, -2, .5)])
    if m == 0:
        arc(a, (1, .7), (6, .4), (10, .9), (13, .4), (17, .7), (24, .5))
        a.stem("sub", -26, .1)
        a.sing("sub", "horns", [(b, 14, 26) for b in range(0, a.total, 16)], .4, bright=-.1, att=2.5, rel=1.5, vib=0)
        a.stem("metal", -29, .9, trim=[("hp", 200, 1), ("lp", 2500, 1)])
        a.sing("metal", "cables", [(6, 9, 62), (26, 8, 57), (46, 9, 64), (70, 10, 57), (88, 6, 62)], .4)
        a.strike("piano", I.felt_piano, a.s["frag"], .42, ring=5)
        a.strike("piano", I.felt_piano, [(b, 4, x, .8) for b, x in ((0, 38), (16, 33), (32, 38), (44, 33), (52, 31), (64, 38), (92, 33))], .4, ring=5)
        bl = th.bass_line(a.dark, 38)
        a.sing("cello", "cello", a.bars_of(bl, 3, 7) + a.bars_of(bl, 11, 15) + a.bars_of(bl, 18, 23), .45, vib=.4, bright=-.08)
    if m == 1:
        arc(a, (1, .6), (6, .85), (9, .55), (12, .8), (16, .6), (21, 1), (24, .6))
        h = ember_harmony(a, 20)
        a.strike("piano", I.felt_piano, a.s["ember"], .5, ring=1.5)
        a.arp("piano", I.felt_piano, h, 3, 48, 62, ["b", None, 0, None, 1, None, 2, None], .5, .3, bass=36, ring=3)
        a.sing("cello", "cello", th.bass_line(h, 38), .45, vib=.7)
        a.stem("strings", -26, .7, "violins")
        a.pad("strings", "violas", h, 3, 53, 69, .35, bars=(9, 24), bright=-.05)
    if m >= 2:
        arc(a, (1, .55), (7, .75), (9, .65), (14, .9), (16, .7), (22, 1.05), (24, .65))
        cp = th.counterpoint(a.light, a.mel, 4, 45, 62, a.total)
        a.sing("cello", "cello" if m == 2 else "cellos", cp, .55)
        a.stem("strings", -25 if m == 2 else -22.5, .7, "violins")
        a.pad("strings", "violas", a.light, 4, 53, 72, .4)
        a.stem("bass", -25, .2, "cello")
        a.sing("bass", "basses", th.bass_line(a.light, 34), .5)
        pat = [0, 1, 2, 1, 3, 2, 1, 2] if m == 2 else [0, 2, 1, 3, 2, 4, 3, 1]
        a.arp("piano", I.felt_piano, a.light, 4, 50, 67, pat, .5, .3, bass=36, ring=1.2, skip=.08 if m == 2 else 0)
        a.strike("piano", I.felt_piano, a.mel, .62 if m == 2 else .6, ring=.6)
    if m == 3:
        a.strike("piano", I.felt_piano, a.bars_of(a.mel, 17, 24), .5, ring=.6, oct=12)
        a.stem("violins", -19.5, .55, "violins")
        a.sing("violins", "violins", a.mel, .55)
        a.sing("violins", "violins", a.bars_of(a.mel, 17, 24), .4, oct=12)
        a.stem("choir", -26, .9, "ah")
        a.pad("choir", "choir", a.light, 3, 60, 77, .4, bars=(9, 24))
        a.stem("timp", -29, .6)
        a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(th.np.round(I.mtof(q), 1)), tau=.7), [(c[0], 1, c[3] % 12 + 36) for c in a.light if c[0] % 8 == 0], .5)


def los_angeles(a):
    """A drowned pier carousel: faded detuned reed organ over surf-like pads."""
    m = a.mood
    a.stem("surf", [-33, -34, -35, -37][m], .3)
    r = a.nv["surf"]
    x = circ_noise(a.n, [("hp", 180, 1), ("lp", 2300, 1), ("pk", 600, 4, .7)], r, 2)
    ph = np.arange(a.n) / a.n * 8
    sw = np.clip(np.sin(np.pi * (ph % 1) ** .6), 0, 1) ** 2.2 * (.6 + .4 * np.cos(2 * np.pi * ph / 8 * 3))
    a.stems["surf"] += (x * sw * .1).astype(np.float32)
    a.stem("organ", [-20, -19.5, -20, -20][m], .4, "organ", wow_=[26, 17, 10, 5][m])
    lv = [.05, 0, 0, .05][m]
    if m == 0:
        arc(a, (1, .8), (7, .4), (11, .85), (16, .3), (22, .8), (32, .45))
        a.sing("organ", "organ", a.s["frag"], .5, lead=.03, oct=-12, bright=-.1, det=17)
        a.stem("sub", -25, .1)
        a.sing("sub", "horns", [(c[0], c[1], c[2]) for c in th.bass_line(a.dark, 28)], .4, bright=-.1, att=1.8, rel=1.4, vib=0)
        a.stem("metal", -28, .9, trim=[("hp", 200, 1), ("lp", 2200, 1)])
        a.sing("metal", "cables", [(8, 8, 59), (28, 10, 64), (50, 8, 62), (70, 10, 59), (86, 6, 57)], .4)
        a.stem("pad", -26, .9, "oo")
        a.pad("pad", "choir", a.dark, 2, 48, 62, .35, bars=(9, 15), bright=-.1)
        a.pad("pad", "choir", a.dark, 2, 48, 62, .35, bars=(24, 30), bright=-.1)
        a.stem("box", -31, 1.0, wow_=22)
        a.strike("box", I.bell, [(b + 6, d, q) for b, d, q in a.s["frag"][:4] + a.s["frag"][-6:]], .3, oct=12)
    else:
        arc(a, (1, .55), (6, .75), (9, .65), (14, .85), (17, .65), (24, 1.05), (29, .85), (32, .55))
        h = ember_harmony(a, 23) if m == 1 else a.light
        tune = a.s["ember"] if m == 1 else a.mel
        a.sing("organ", "organ", tune, .5, lead=.02, bright=lv, det=[0, 13, 9, 6][m], breathe=True)
        a.stem("pad", [-0, -24, -24, -25][m], .8, "oo" if m < 3 else "ah")
        a.pad("pad", "choir", h, 3, 52, 69, .4)
        a.stem("low", [0, -24, -24, -23][m], .3, "cello")
        a.sing("low", "cellos", th.bass_line(h, 38), .45, vib=.6)
        a.stem("box", [0, -30, -27, -25][m], .8, wow_=[0, 14, 7, 3][m])
        if m == 1:
            a.strike("box", I.bell, a.bars_of(tune, 1, 4) + a.bars_of(tune, 17, 20), .3, oct=12)
            a.stem("piano", -26, .5, wow_=9)
            a.arp("piano", I.felt_piano, h, 3, 50, 64, ["b", 1, 2], 1, .3, bass=38, ring=1.5)
        if m >= 2:
            a.stem("piano", -22.5, .4, wow_=4)
            a.arp("piano", I.felt_piano, a.light, 4, 52, 69, [0, 1, 2, 3, 2, 1] if m == 2 else [0, 2, 1, 3, 2, 3], .5, .33, bass=36, ring=.9)
            a.strike("box", I.bell, a.mel, .35, oct=12)
            a.stem("cello", -22 if m == 2 else -21, .5, "cello")
            a.sing("cello", "cello", th.counterpoint(a.light, a.mel, 3, 48, 64, a.total), .5)
    if m == 3:
        a.stem("violins", -19.5, .55, "violins")
        a.sing("violins", "violins", a.mel, .55)
        a.pad("violins", "violas", a.light, 3, 59, 74, .22)
        a.stem("horns", -26, .7, "brass")
        a.sing("horns", "horns", a.bars_of(th.counterpoint(a.light, a.mel, 3, 53, 67, a.total), 17, 32), .4)
        a.stem("timp", -30, .6)
        a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(np.round(I.mtof(q), 1)), tau=.6), [(c[0], 1, c[3] % 12 + 36) for c in a.light if c[0] % 6 == 0], .45)


def san_francisco(a):
    """Foghorn brass and bowed bridge cables in a very long hall."""
    m = a.mood
    a.stem("fog", [-37, -39, -42, -45][m], .3)
    a.noise("fog", [("hp", 120, 1), ("lp", 900, 1)], .12, .2)
    a.stem("cables", [-22, -23, -25, -27][m], .8, trim=[("hp", 150, 1), ("lp", 3200, 1)])
    a.stem("horn", [-20, -21, -23, -21.5][m], .8, "brass")
    calls = [(0, 3), (3, 3.5), (32, 3), (35, 3.5), (64, 3), (67, 3.5)]
    lows = [(40, 35), (40, 37), (40, 37)]     # E2 -> B1 / C#2, always a chord tone
    ev = [(b, d, lows[i // 2][i % 2]) for i, (b, d) in enumerate(calls)]
    if m == 0:
        arc(a, (1, .9), (6, .35), (9, .8), (14, .3), (17, .9), (24, .4))
        a.sing("horn", "foghorn", [(b, d, q if q != 40 else 37) if i % 2 == 0 else (b, d, 32 if b < 8 else q) for i, (b, d, q) in enumerate(ev)], .7, breathe=False)
        a.pad("cables", "cables", a.dark, 2, 56, 71, .4)
        a.stem("sub", -25, .1)
        a.sing("sub", "horns", th.bass_line(a.dark, 25), .4, bright=-.1, att=2, rel=1.5, vib=0)
        a.stem("cello", -22, .7, "cello")
        a.sing("cello", "cello", a.s["frag"], .5, oct=-12, vib=.5, bright=-.06, att=.5)
    if m == 1:
        arc(a, (1, .6), (6, .85), (9, .55), (13, .8), (17, .65), (21, 1), (24, .6))
        h = ember_harmony(a, 19)
        a.sing("horn", "foghorn", [(b, d, 37 if i % 2 == 0 and b < 60 else 32 if i == 1 else q) for i, (b, d, q) in enumerate(ev)], .5, breathe=False)
        a.pad("cables", "cables", h, 2, 63, 76, .35)
        a.stem("cello", -19.5, .6, "cello")
        a.sing("cello", "cello", a.s["ember"], .55, oct=-12)
        a.stem("strings", -24, .8, "violins")
        a.pad("strings", "violas", h, 3, 52, 66, .35)
        a.stem("bass", -25, .3, "cello")
        a.sing("bass", "basses", th.bass_line(h, 32), .4)
        a.stem("piano", -26, .8, wow_=8)
        a.arp("piano", I.felt_piano, h, 3, 61, 78, [None, None, 2, None, 1, None, 0, None], .5, .28, ring=3)
    if m >= 2:
        arc(a, (1, .55), (6, .75), (9, .65), (13, .95), (16, .75), (21, 1.1), (24, .6))
        a.sing("horn", "foghorn", ev, .4, breathe=False)
        a.pad("cables", "cables", a.light, 2, 64, 78, .35)
        a.stem("mel", -19.5, .55, "cello" if m == 2 else "violins")
        a.sing("mel", "cellos" if m == 2 else "violins", a.mel, .55)
        a.stem("strings", -23, .8, "violins")
        a.pad("strings", "violas", a.light, 4, 52, 71, .4)
        a.stem("bass", -24, .3, "cello")
        a.sing("bass", "basses", th.bass_line(a.light, 32), .5)
        a.stem("piano", -23.5 if m == 2 else -23, .6, wow_=4)
        a.arp("piano", I.felt_piano, a.light, 4, 59, 78, [0, 2, 1, 3, 2, 1, 3, 2] if m == 2 else [0, 1, 2, 3, 4, 3, 2, 1], .5, .33, bass=40, ring=1.6, skip=.1 if m == 2 else 0)
        a.stem("cello2", -23.5, .5, "cello")
        a.sing("cello2", "cello", th.counterpoint(a.light, a.mel, 4, 44, 61, a.total), .5)
    if m == 3:
        a.sing("mel", "violins", a.bars_of(a.mel, 1, 8) + a.bars_of(a.mel, 17, 24), .45, oct=12)
        a.sing("horn", "horns", a.bars_of(a.mel, 9, 24), .42, oct=-12)
        a.stem("choir", -25, .9, "ah")
        a.pad("choir", "choir", a.light, 3, 61, 76, .4, bars=(9, 24))
        a.stem("timp", -29, .7)
        a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(np.round(I.mtof(q), 1)), tau=.8), [(c[0], 1, c[3] % 12 + 36) for c in a.light if c[0] % 8 == 0], .5)


def miami(a):
    """Decayed tape electric piano over a slow pulse."""
    m = a.mood
    a.stem("hiss", [-46, -48, -50, -52][m], 0)
    a.noise("hiss", [("hp", 700, 1), ("lp", 7000, 1)], .5, .7)
    a.stem("ep", [-19.5, -19.5, -20, -20.5][m], .35, wow_=[30, 18, 9, 5][m], trim=[("hp", 60, 1), ("lp", [1700, 2800, 5000, 7000][m], 1)])
    a.stem("sub", [-23, -23.5, -23, -22.5][m], .05)
    h = a.dark if m == 0 else ember_harmony(a, 25) if m == 1 else a.light
    bl = th.bass_line(h, 29)
    # slow pulse: a heart under the tape, getting steadier with hope
    pulse = []
    for bar in range(a.bars):
        q = th.at(bl, bar * 4)[2]
        for bt, v in ([(0, 1), (2.5, .5)], [(0, 1), (1.5, .45), (2, .7)], [(0, 1), (1, .55), (2, .8), (3, .55)], [(0, 1), (1, .65), (2, .9), (3, .65), (3.5, .4)])[m]:
            if m == 0 and bar % 4 == 3:
                continue
            pulse.append((bar * 4 + bt, .8, q, v))

    def thud(q, v, d, r):
        n = int(.75 * SR)
        t = np.arange(n) / SR
        f = float(I.mtof(q))
        y = np.sin(2 * np.pi * np.cumsum(f * (1 + .8 * np.exp(-t / .012))) / SR)
        y = np.tanh(1.6 * y) * np.exp(-t / .24) * v
        y[:150] *= np.linspace(0, 1, 150)
        y[-900:] *= np.linspace(1, 0, 900)
        return y
    a.strike("sub", thud, pulse, .6, jit=.004, accent=0)
    if m == 0:
        arc(a, (1, .8), (8, .5), (13, .75), (17, .85), (24, .45), (28, .6), (32, .5))
        a.strike("ep", I.tape_ep, a.s["frag"], .45, ring=3)
        a.block("ep", I.tape_ep, [c for c in a.dark if c[0] % 16 == 0], 3, 48, 65, .28, ring=3, roll=.05)
        a.stem("drone", -26, .8, trim=[("hp", 70, 1), ("lp", 900, 1)])
        a.pad("drone", "synth", a.dark, 2, 44, 60, .35, bright=-.08)
        a.stem("metal", -31, 1.0, trim=[("hp", 250, 1), ("lp", 2200, 1)])
        a.sing("metal", "cables", [(12, 10, 72), (44, 9, 65), (78, 10, 72), (110, 8, 70)], .4)
        return
    arc(a, (1, .55), (7, .7), (9, .65), (15, .85), (17, .7), (22, 1.05), (26, .95), (32, .55))
    tune = a.s["ember"] if m == 1 else a.mel
    a.strike("ep", I.tape_ep, tune, .55, ring=.8)
    a.stem("pad", [0, -24, -24, -24][m], .7, trim=[("hp", 120, 1), ("lp", [0, 1600, 2800, 4200][m], 1)])
    a.pad("pad", "synth", h, 4, 49, 68, .4)
    two = [c for c in h]
    if m == 1:
        a.block("ep", I.tape_ep, two, 3, 51, 67, .27, at=.5, ring=.8)
    else:
        a.block("ep", I.tape_ep, two, 4, 51, 68, .28, ring=.2)
        a.block("ep", I.tape_ep, [(b + 2.5, d - 2.5, p, s, nm) for b, d, p, s, nm in h], 4, 51, 68, .2, ring=.2)
        a.stem("keys", -26, .7, wow_=6)
        a.arp("keys", I.felt_piano, h, 4, 63, 82, [None, 0, 2, 1, None, 3, 2, 1], .5, .3, ring=1.0, skip=.1)
        a.stem("cello", -23, .5, "cello")
        a.sing("cello", "cello", th.counterpoint(h, a.mel, 4, 46, 62, a.total), .5)
        a.stem("shake", -38, .25, trim=[("hp", 2500, 1), ("lp", 8000, 1)])

        def brush(q, v, d, r):
            n = int(.16 * SR)
            t = np.arange(n) / SR
            return pan(r.standard_normal(n) * (t / .02) * np.exp(-t / .024) * v * .3, .25)
        a.strike("shake", brush, [(b * .5, .5, 60, 1 if b % 4 == 2 else .55) for b in range(a.total * 2)], .4, jit=.007)
    if m == 3:
        a.stem("violins", -20.5, .6, "violins")
        a.sing("violins", "violins", a.mel, .5)
        a.pad("violins", "violas", h, 3, 60, 75, .2)
        a.stem("choir", -25.5, .8, "ah")
        a.pad("choir", "choir", h, 3, 60, 77, .4, bars=(9, 32))


def washington_dc(a):
    """A hymn for strings, with a distant military drum as heartbeat."""
    m = a.mood
    a.stem("heart", [-25, -27, -28, -27][m], [1.0, .9, .7, .6][m], trim=[("lp", [900, 1500, 2500, 3500][m], 1)])
    beat = []
    for bar in range(a.bars):
        if m == 0 and bar % 4 == 3:
            continue
        beat += [(bar * 4, 1, 40, 1.0), (bar * 4 + .42, 1, 40, .6)]
        if m:
            beat += [(bar * 4 + 2, 1, 40, .6), (bar * 4 + 2.42, 1, 40, .35)]
        if m == 3 and bar % 4 == 3:
            beat += [(bar * 4 + 3 + k / 4, .2, 40, .35 + .12 * k) for k in range(4)]
    a.strike("heart", lambda q, v, d, r: I.drum(v, r, 58.27, .16 if m else .08, .42), beat, .6, jit=.008, accent=0)
    h = a.dark if m == 0 else ember_harmony(a, 21) if m == 1 else a.light
    if m == 0:
        arc(a, (1, .8), (5, .35), (10, .85), (14, .3), (18, .9), (24, .4))
        a.stem("horn", -20.5, 1.0, "brass", trim=[("lp", 1300, 1)])
        a.sing("horn", "horns", a.s["frag"], .42, oct=-12, bright=-.05, n=1)
        a.stem("low", -21, .7, "cello")
        a.sing("low", "cellos", th.bass_line(a.dark, 38), .4, vib=.2, bright=-.08, att=.8)
        a.stem("strings", -25, .9, "violins")
        a.pad("strings", "violas", a.dark, 2, 50, 63, .3, vib=.1, bright=-.08, bars=(5, 16))
        a.stem("sub", -26, .1)
        a.sing("sub", "horns", [(b, 14, 31) for b in range(0, 96, 16)], .4, bright=-.1, att=2.5, rel=1.5, vib=0)
        return
    arc(a, (1, .55), (6, .75), (8, .6), (11, .85), (16, .7), (22, 1.1), (24, .7))
    tune = a.s["ember"] if m == 1 else a.mel
    a.stem("strings", [0, -20.5, -20.5, -21.5][m], .7, "violins")
    a.stem("low", [0, -23, -23, -22][m], .5, "cello")
    a.sing("low", "cellos", th.bass_line(h, 41), .5, vib=.6)
    a.pad("strings", "violas", h, 3, 50, 66, .42, vib=.6 if m == 1 else 1)
    a.stem("mel", [0, -20, -19, -18.5][m], .6, "violins")
    a.sing("mel", "violins" if m > 1 else "violas", tune, .55, bright=-.04 if m == 1 else 0)
    if m == 1:
        a.stem("piano", -26, .7, wow_=7)
        a.block("piano", I.felt_piano, h, 3, 53, 68, .28, ring=2, bass=36)
    if m >= 2:
        a.stem("tenor", -23, .5, "cello")
        a.sing("tenor", "cello", th.counterpoint(h, a.mel, 4, 48, 63, a.total), .5)
        a.stem("bass", -25, .3, "cello")
        a.sing("bass", "basses", th.bass_line(h, 34), .5)
        a.stem("choir", -26 if m == 2 else -23, .9, "oo" if m == 2 else "ah")
        a.pad("choir", "choir", h, 4, 55, 74, .4, bars=(9, 24) if m == 2 else None)
        a.stem("piano", -25 if m == 2 else -24, .6, wow_=3)
        a.arp("piano", I.felt_piano, h, 4, 55, 74, [0, 1, 2, 3], .5 if m == 3 else 1, .3, bass=36, ring=1.5)
    if m == 3:
        a.sing("mel", "violins", a.bars_of(a.mel, 17, 24), .45, oct=12)
        a.stem("horn", -22.5, .8, "brass")
        a.sing("horn", "horns", a.bars_of(a.mel, 9, 24), .45, oct=-12)
        a.stem("timp", -28, .6)
        a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(np.round(I.mtof(q), 1)), tau=.8), [(c[0], 1, c[3] % 12 + 36) for c in h if c[0] % 8 == 0], .5)


def hong_kong(a):
    """Plucked zither strings against failing neon synths."""
    m = a.mood
    a.stem("zither", [-20, -19.5, -19, -19.5][m], .5, trim=[("lp", [3000, 4500, 7000, 9000][m], 1)])
    a.stem("neon", [-23, -24, -24, -23.5][m], .5, wow_=[14, 8, 4, 3][m], trim=[("hp", 90, 1), ("lp", [1200, 1900, 3200, 4600][m], 1)])
    h = a.dark if m == 0 else ember_harmony(a, 25) if m == 1 else a.light
    tune = [a.s.get("frag"), a.s["ember"], a.mel, a.mel][m]
    if m == 0:
        arc(a, (1, .75), (7, .3), (11, .85), (15, .3), (18, .85), (23, .25), (27, .7), (32, .4))
    else:
        arc(a, (1, .55), (7, .75), (9, .7), (14, .95), (16, .75), (21, 1), (26, 1.05), (32, .55))
    r = a.nv["zither"]

    def pluck(q, v, d, rr):
        b = "press" if d > 1.4 and rr.random() < .45 else "vib" if d > 1.4 else None
        return I.zither(q, v, d, rr, b)
    a.strike("zither", pluck, tune, .6, ring=2 if m else 5)
    grace = [(b - .12, .1, q - 2 if (q - 2) % 12 in (2, 4, 6, 9, 11) else q - 3, .5) for b, d, q in tune if d >= 1.5 and r.random() < .5]
    a.strike("zither", I.zither, grace, .5, ring=.4)
    a.stem("sub", [-25, -25, -24, -23.5][m], .05)
    a.sing("sub", "horns", th.bass_line(h, 28 if m == 0 else 31), .45, bright=-.08, att=1.2 if m == 0 else .15, rel=.6, vib=0)
    a.pad("neon", "synth", h, 3 if m < 2 else 4, 50, 67, .4, bright=[-.05, 0, .04, .08][m])
    if m == 0:
        # a failing tube: the synth gutters
        g = circ_lfo(a.n, 5, r, 0, 1)
        a.stems["neon"] *= (.55 + .45 * np.clip((g - .33) * 9, 0, 1)).astype(np.float32)
        a.stem("bow", -24, .9, "cello")
        a.sing("bow", "cello", a.bars_of(th.bass_line(a.dark, 42), 5, 14) + a.bars_of(th.bass_line(a.dark, 42), 21, 30), .4, vib=.4, bright=-.05)
        a.stem("metal", -30, 1.0, trim=[("hp", 250, 1), ("lp", 2400, 1)])
        a.sing("metal", "cables", [(10, 9, 66), (42, 9, 69), (74, 10, 66), (106, 8, 64)], .4)
        return
    a.stem("bow", [0, -23, -21, -20][m], .6, "violins")
    if m == 1:
        a.sing("bow", "cello", th.bass_line(h, 42), .4, vib=.8)
        a.arp("zither", I.zither, h, 3, 47, 64, ["b", None, 1, None, 2, None, None, None], .5, .3, bass=38, ring=3)
    else:
        a.sing("bow", "erhu", a.bars_of(a.mel, 9, 16) + a.bars_of(a.mel, 25, 32) if m == 2 else a.mel, .5)
        a.arp("zither", I.zither, h, 4, 50, 69, [0, 1, 2, 3, 2, 1, 3, 2] if m == 2 else [0, 2, 1, 3, 2, 4, 3, 5], .5, .34, bass=38, ring=1.2, skip=.08)
        a.stem("cello", -23.5, .5, "cello")
        a.sing("cello", "cello", th.counterpoint(h, a.mel, 4, 45, 62, a.total), .5)
        # neon arpeggio: short filtered synth notes
        a.stem("seq", -29 if m == 2 else -27, .6, trim=[("hp", 200, 1), ("lp", 2600 if m == 2 else 4200, 1)])
        vo = th.voice(h, 4, 57, 76)
        for i in range(2):
            ev = []
            for c, v in zip(h, vo):
                for k in range(int(c[1] * 4)):
                    if k % 2 == i:
                        ev.append((c[0] + k / 4, .16, int(v[(0, 2, 1, 3, 2, 0, 3, 1)[k % 8]])))
            a.sing("seq", "synth", ev, .4, lead=0, att=.012, rel=.09, swell=0, dip=0, n=2, spread=.6, breathe=False, at=-.4 + .8 * i)
    if m == 3:
        a.stem("strings", -22.5, .7, "violins")
        a.pad("strings", "violas", h, 3, 57, 74, .4)
        a.sing("strings", "violins", a.bars_of(a.mel, 17, 32), .45)
        a.stem("choir", -26, .9, "ah")
        a.pad("choir", "choir", h, 3, 61, 78, .4, bars=(17, 32))
        a.stem("drum", -28, .6)
        a.strike("drum", lambda q, v, d, r: I.drum(v, r, 61.7, tau=.5), [(b * 4 + o, 1, 40, w) for b in range(32) for o, w in ((0, 1), (2.5, .5))], .5)


def title(a):
    """Ruin, a slow climb, a major third breaking through, and the ruin again."""
    arc(a, (1, .45), (8, .5), (12, .75), (16, .85), (20, 1.0), (21, 1.1), (22, .75), (24, .4))
    h = a.dark
    a.stem("wind", -40, .2)
    a.noise("wind", [("hp", 150, 1), ("lp", 800, 1)], .12, .2)
    a.stem("piano", -18.5, .5, wow_=7, trim=[("pk", 350, -2, .5)])
    a.strike("piano", I.felt_piano, a.mel, .58, ring=1.5)
    a.arp("piano", I.felt_piano, h, 3, 48, 63, ["b", None, None, None, 1, None, 2, None], .5, .3, bars=(1, 8), bass=36, ring=4)
    a.arp("piano", I.felt_piano, h, 4, 50, 67, [0, 1, 2, 3, 2, 1, 3, 1], .5, .32, bars=(9, 22), bass=36, ring=1.5, skip=.06)
    a.arp("piano", I.felt_piano, h, 3, 48, 63, ["b", None, None, None, 1, None, 2, None], .5, .3, bars=(23, 24), bass=36, ring=4)
    a.stem("sub", -25, .1)
    a.sing("sub", "horns", th.bass_line(h, 28), .45, bright=-.08, att=1.4, rel=1.2, vib=0)
    a.stem("cello", -20.5, .55, "cello")
    a.sing("cello", "cello", a.bars_of(th.bass_line(h, 38), 1, 8), .5, vib=.6)
    a.sing("cello", "cellos", a.bars_of(th.counterpoint(h, a.mel, 4, 46, 62, a.total), 9, 22), .5)
    a.stem("metal", -30, 1.0, trim=[("hp", 200, 1), ("lp", 2500, 1)])
    a.sing("metal", "cables", [(4, 8, 67), (22, 8, 60), (90, 6, 67)], .4)
    a.stem("strings", -22, .7, "violins")
    a.pad("strings", "violas", h, 4, 53, 72, .4, bars=(5, 24))
    a.stem("violins", -20.5, .6, "violins")
    a.sing("violins", "violins", a.bars_of(a.mel, 9, 22), .5)
    a.sing("violins", "violins", a.bars_of(a.mel, 17, 21), .4, oct=12)
    a.stem("choir", -24, .9, "ah")
    a.pad("choir", "choir", h, 4, 58, 77, .4, bars=(13, 22))
    a.stem("horns", -24.5, .8, "brass")
    a.sing("horns", "horns", a.bars_of(a.mel, 13, 21), .42, oct=-12)
    a.stem("harp", -28, .7)
    a.arp("harp", I.harp, h, 4, 60, 79, [0, 1, 2, 3, 4, 5, 6, 7], .25, .4, bars=(21, 22), ring=2)
    a.stem("timp", -29, .8)
    a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(np.round(I.mtof(q), 1)), tau=.8), [((b - 1) * 4, 1, h[0][3] % 12 + 36) for b in (1, 5)] + [((b - 1) * 4, 1, th.at(h, (b - 1) * 4)[3] % 12 + 36) for b in (9, 13, 15, 17, 19, 21)], .55)


def finale(a):
    """Minor ruin, C major growing, a lift to E flat, and one small piano left at the end."""
    arc(a, (1, .45), (4, .5), (5, .55), (12, .75), (13, .7), (18, .95), (20, .95), (21, 1.1), (26, 1.15), (27, .5), (30, .35))
    h = a.dark
    a.stem("piano", -19.5, .45, wow_=3, trim=[("pk", 350, -2, .5)])
    a.strike("piano", I.felt_piano, a.mel, .6, ring=1.2)
    a.strike("piano", I.felt_piano, a.bars_of(a.mel, 21, 26), .5, ring=.8, oct=12)
    a.arp("piano", I.felt_piano, h, 3, 48, 63, ["b", None, 0, None, 1, None, 2, None], .5, .32, bars=(1, 4), bass=36, ring=3)
    a.arp("piano", I.felt_piano, h, 4, 50, 67, [0, 1, 2, 3, 2, 1, 3, 1], .5, .32, bars=(5, 12), bass=36, ring=1.2)
    a.arp("piano", I.felt_piano, h, 4, 50, 67, [0, 2, 1, 3, 2, 4, 3, 5], .5, .34, bars=(13, 26), bass=36, ring=1)
    a.arp("piano", I.felt_piano, h, 3, 51, 66, ["b", None, 0, None, 1, None, 2, None], .5, .3, bars=(27, 30), bass=36, ring=5)
    cp = th.counterpoint(h, a.mel, 4, 46, 63, a.total)
    a.stem("cello", -21, .5, "cello")
    a.sing("cello", "cello", a.bars_of(cp, 3, 12) + a.bars_of(cp, 27, 28), .5)
    a.sing("cello", "cellos", a.bars_of(cp, 13, 26), .55)
    a.stem("strings", -21.5, .7, "violins")
    a.pad("strings", "violas", h, 4, 53, 72, .4, bars=(7, 29))
    a.stem("violins", -18.5, .55, "violins")
    a.sing("violins", "violins", a.bars_of(a.mel, 9, 26), .55)
    a.sing("violins", "violins", a.bars_of(a.mel, 17, 26), .42, oct=12)
    a.stem("bass", -23, .3, "cello")
    a.sing("bass", "basses", a.bars_of(th.bass_line(h, 33), 5, 29), .5)
    a.stem("choir", -22.5, .9, "ah")
    a.pad("choir", "choir", h, 4, 58, 77, .4, bars=(13, 27))
    a.stem("horns", -21.5, .75, "brass")
    a.sing("horns", "horns", a.bars_of(a.mel, 17, 26), .5, oct=-12)
    a.pad("horns", "horns", h, 3, 48, 63, .3, bars=(21, 26))
    a.stem("harp", -26, .6)
    a.arp("harp", I.harp, h, 4, 60, 79, [0, 1, 2, 3, 4, 5, 4, 2], .25, .4, bars=(19, 26), ring=1.5)
    a.stem("bell", -29, .9)
    a.strike("bell", I.bell, a.bars_of(a.mel, 21, 30), .35, oct=12)
    a.stem("timp", -25, .7)
    ev = [((b - 1) * 4, 1, th.at(h, (b - 1) * 4)[3] % 12 + 36) for b in (13, 15, 17, 19, 21, 22, 23, 24, 25, 26)]
    ev += [(78 + k / 4, .2, 46 - 12, .3 + .09 * k) for k in range(8)]
    a.strike("timp", lambda q, v, d, r: I.drum(v, r, float(np.round(I.mtof(q), 1)), tau=.8), ev, .6)


def build(job):
    name, mood = job
    t = time.time()
    fn = globals()[name]
    if name in CITIES:
        a = Arr(name, mood)
        fn(a)
        y = a.render(TARGET[mood], DARK_TILT[mood])
        out = f"{name}_{mood}"
    else:
        a = Arr(name, 9, tail=8.0 if name == "finale" else 0.0)
        fn(a)
        y = a.render(-17.0 if name == "title" else -16.0, [("hs", 3500, 1.0)] if name == "finale" else [])
        if name == "finale":
            k = 5 * SR
            y[:, -k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
            y[:, :480] *= np.linspace(0, 1, 480)
        out = name
    encode(f"{OUT}/music/{out}.ogg", y, 4.0, loop=name != "finale")
    return f"{out:18s} {y.shape[1]} smp {y.shape[1] / SR:6.2f}s {60 / a.spb:6.2f}bpm {time.time() - t:4.0f}s  {a.report}"


if __name__ == "__main__":
    jobs = [(c, m) for c in CITIES for m in range(4)] + [("title", 9), ("finale", 9)]
    want = sys.argv[1:]
    if want:
        jobs = [j for j in jobs if j[0] in want or f"{j[0]}_{j[1]}" in want]
    with Pool(min(7, len(jobs)), maxtasksperchild=1) as p:
        for r in p.imap_unordered(build, jobs):
            print(r, flush=True)

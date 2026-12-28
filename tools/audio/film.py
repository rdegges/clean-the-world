"""The chamber score: felt piano, muted strings, harp, low drum and one hall. A `Piece` is one track that is
heard on its own, so it has its own tempo map, form and dynamics. Everything is circular: tails wrap round the loop."""
import functools
import numpy as np
import scipy.fft as sf
import scipy.signal as ss
from scipy.ndimage import gaussian_filter1d
from dsp import SR, rng_for, mtof, db, add_wrap, pan, circ_reverb, eq_curve, make_ir, lufs, limit
import instruments as I
import theory as th

F = np.float32
SCORE_ONLY = False      # True: pieces log their notes and make no sound (used by the lint and by check.py)
LEAD_IN = .6      # seconds of room before the first downbeat, so a first start can fade in without softening it
HALL = dict(low=2.6, mid=3.0, high=1.6, pre=.026, build=.035, seed=21)


# ---------------------------------------------------------------- piano
_rf = np.geomspace(20, 20000, 700)
_board = gaussian_filter1d(rng_for("soundboard").standard_normal(700), 3.0)
_board *= 2.6 / _board.std()     # one fixed soundboard colour (dB) shared by every key


@functools.lru_cache(maxsize=170)
def _key(m, layer, variant):
    """One felt-hammer note at 14 dynamic layers. Timbre belongs to the key, not to the layer."""
    fix, rng = rng_for("key", m), rng_for("key", m, variant)
    v = (layer + .5) / 14
    f0 = float(mtof(m))
    k = np.arange(1, min(48, int(9000 / f0)) + 1)
    f = k * f0 * np.sqrt(1 + 1.0e-4 * 2 ** ((m - 48) / 13) * k ** 2)
    cut = 430 + 2500 * v ** 1.15 + f0 * (.8 + .5 * v)
    a = np.abs(np.sin(np.pi * k * .119)) ** .3 / k ** (1.0 - .4 * v) * np.exp(-(f / cut) ** 1.1)
    a *= 10 ** (np.interp(f, _rf, _board) / 20) * fix.uniform(.8, 1.2, len(k))
    a *= 1 / np.sqrt(1 + (75 / f) ** 4)          # a soundboard cannot radiate the deepest partials
    a *= k ** (-.5 * max(0, 50 - m) / 12)        # soft bass hammers: keep the fifth partial out of minor chords
    base = 3.6 * 2 ** (-(m - 45) / 18)
    tau = base / (1 + (f / 1250) ** 1.15) * fix.uniform(.75, 1.3, len(k))
    n = int(SR * min(9, base * 4.5 + 1.2))
    t = np.arange(n, dtype=F) / F(SR)
    out = np.zeros((2, n), F)
    width = np.clip((np.log2(f) - 7.6) / 3, 0, 1)      # spaced pair: lows in phase, highs loosely related
    start = fix.uniform(-np.pi, np.pi, len(k))         # dispersion scatters the phases; aligned ones buzz
    strings = 1 if m < 40 else 2 if m < 50 else 3
    for s in range(strings):
        det = [(0,), (-.4, .4), (-.5, .05, .45)][strings - 1][s] + rng.normal(0, .08)
        for i in range(len(k)):
            if a[i] < 2e-5:
                continue
            q = min(n, int(SR * tau[i] * 11) + 400)
            e = .72 * np.exp(-t[:q] / F(tau[i] * .4)) + .28 * np.exp(-t[:q] / F(tau[i] * 1.7))
            ph = 2 * np.pi * ((np.arange(q) * (f[i] * 2 ** (det / 1200) / SR)) % 1.0)
            p0, dp = start[i] + rng.uniform(-.5, .5), fix.uniform(-1.05, 1.05) * width[i]
            g = fix.uniform(-.25, .25) * width[i]
            amp = F(a[i] / strings) * e
            out[0, :q] += amp * F(1 - g) * np.sin((ph + p0 + dp).astype(F))
            out[1, :q] += amp * F(1 + g) * np.sin((ph + p0 - dp).astype(F))
    r = int((.010 - .005 * v) * SR)
    out[:, :r] *= (.5 - .5 * np.cos(np.linspace(0, np.pi, r))).astype(F)
    out /= np.abs(out).max() * 1.1
    h = int(.2 * SR)
    th_ = np.arange(h) / SR
    nz = ss.lfilter(*ss.butter(2, [90 / (SR / 2), (420 + 700 * v) / (SR / 2)], "band"), rng.standard_normal(h))
    thump = nz * np.exp(-th_ / .014) * (1 - np.exp(-th_ / .002))
    thump += .35 * np.sin(2 * np.pi * 96 * th_) * np.exp(-th_ / .03)
    out[:, :h] += (thump * (.035 + .06 * v)).astype(F)
    # treble is quieter than the tenor for the same touch
    return out * F((.20 + .80 * v ** 1.25) * 2 ** (-max(0, m - 74) / 20))


def piano(m, v, dur, rng):
    x = _key(int(m), int(np.clip(v * 14, 0, 13.9)), int(rng.integers(2)))
    rel = .09 * 2 ** (-(m - 60) / 24) + .03
    y = I.damp(x, max(dur, .12), rel)
    p = np.clip((m - 62) / 60, -.3, .3)
    return y * np.array([[1 - max(0, p)], [1 + min(0, p)]], F) * F(1 + .25 * ((v * 14) % 1 - .5) / 7)


@functools.lru_cache(maxsize=1)
def _sympathy():
    """Impulse response of the undamped strings under the pedal."""
    rng = rng_for("sympathy")
    n = int(3.2 * SR)
    t = np.arange(n) / SR
    y = np.zeros((2, n))
    for m in range(50, 90):      # no low strings: a bass that rings through a chord change is mud
        f = float(mtof(m))
        for c in range(2):
            y[c] += np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / (.75 * 2 ** (-(m - 60) / 30))) * rng.uniform(.5, 1) * min(1, (m - 46) / 14)
    y *= 1 - np.exp(-t / .03)
    y[:, -4000:] *= np.linspace(1, 0, 4000)
    return y / np.abs(sf.rfft(y, axis=1)).max()      # a held note at most doubles itself


# ---------------------------------------------------------------- strings
TS, LV, HOP = 2048, 12, 64


@functools.lru_cache(maxsize=80)
def _tables(h, f0):
    """Bowed-string source from sul tasto to full bow; the body is added later, per player."""
    k = np.arange(1, h + 1)
    x = np.arange(TS + 1) / TS
    S = np.sin(2 * np.pi * np.outer(k, x) + rng_for("bow", h).uniform(-.5, .5, h)[:, None])
    out = []
    for fc in np.geomspace(max(380, f0 * 1.1), max(6000, f0 * 6), LV):
        w = (1 / k / (1 + (k * f0 / fc) ** 2.2)) @ S
        out.append(w / np.sqrt(np.mean(w[:-1] ** 2)))
    return np.array(out, F)


@functools.lru_cache(maxsize=60)
def _body(kind, k):
    """Wooden box of player k. Vibrato moves the partials over these narrow peaks, which makes the tone live."""
    lo, hi, air = {"violin": (270, 6500, 280), "viola": (210, 5200, 225), "cello": (95, 3800, 100), "bass": (60, 2400, 62)}[kind]
    rng, own = rng_for("body", kind), rng_for("body", kind, k)
    n = 3072
    t = np.arange(n) / SR
    f = np.sort(np.exp(rng.uniform(np.log(lo), np.log(hi), 46))) * own.normal(1, .025, 46)
    h = np.zeros(n)
    for fi in np.concatenate([[air, air * 1.62], f]):
        q = own.uniform(11, 24)
        h += np.sin(2 * np.pi * fi * t) * np.exp(-np.pi * fi / q * t) * (fi / 1000) ** .85 * own.uniform(.35, 1) * own.choice([-1, 1])
    h /= np.sqrt(np.mean(np.abs(sf.rfft(h, 8192)[int(lo / 6):int(hi / 6)]) ** 2))      # average gain 1 over the range of the box
    h[0] += .8
    h[-300:] *= np.linspace(1, 0, 300)
    return h


SECTIONS = {
    # n players, detune and vibrato in cents, vibrato Hz, glide s, attack s, release s, bow-change dip, stage position and width
    "violins": dict(kind="violin", n=10, det=5, vib=13, rate=5.6, glide=.013, att=.35, rel=.22, dip=.22, at=-.30, wide=.42),
    "violas": dict(kind="viola", n=7, det=5, vib=10, rate=5.2, glide=.017, att=.55, rel=.32, dip=.16, at=.10, wide=.40),
    "cellos": dict(kind="cello", n=5, det=4, vib=11, rate=5.0, glide=.02, att=.38, rel=.28, dip=.2, at=.26, wide=.22),
    "basses": dict(kind="bass", n=4, det=3, vib=3, rate=4.4, glide=.024, att=.5, rel=.4, dip=.15, at=0, wide=.05),
    "air": dict(kind="violin", n=6, det=4, vib=3, rate=4.6, glide=.05, att=1.6, rel=1.0, dip=.1, at=0, wide=.7),
}


def _drift(n, sec, rng):
    """Unit-variance smooth random walk with the given correlation time at control rate."""
    s = max(1.0, sec * SR / HOP)
    p = int(4 * s) + 1
    x = gaussian_filter1d(rng.standard_normal(n + 2 * p), s)[p:p + n]
    return x * np.sqrt(2 * np.sqrt(np.pi) * s)


def bowed(buf, notes, section, rng, dyn, bright=0.0, noise=1.0, vib=1.0, **over):
    """notes: [(t0, t1, midi, weight)] in seconds; `dyn(t)` is a continuous hairpin, so long notes grow and fade."""
    p = dict(SECTIONS[section], **over)
    groups = []
    for x in notes:
        if groups and x[0] - groups[-1][-1][1] < .05:
            groups[-1].append(x)
        else:
            groups.append([x])
    CR = SR / HOP
    for g in groups:
        t0, t1 = g[0][0], g[-1][1]
        nc = int((t1 - t0 + p["rel"] * 8) * CR) + 4
        n = (nc - 1) * HOP
        tc = np.arange(nc) / CR
        on = np.array([x[0] - t0 for x in g])
        ln = np.array([x[1] - x[0] for x in g])
        pit = np.array([x[2] for x in g], float)
        wt = np.array([x[3] for x in g], float)
        leap = 1 + .22 * np.clip(np.abs(np.diff(pit, prepend=pit[0])) - 2, 0, 8)      # the bow lightens over a shift
        D = np.maximum(dyn(t0 + tc), 0)
        fr0 = float(mtof(np.median(pit)))
        tab = _tables(int(np.clip(12000 / float(mtof(pit.max())), 4, 120)), round(fr0, -1) or 40.0).ravel()
        si, ci = np.arange(n) / HOP, np.arange(nc)
        for k in range(p["n"]):
            o = np.maximum.accumulate(np.maximum(0, on + rng.normal(0, .022, len(on)) + (rng.uniform(0, .05) if k else 0)))
            idx = np.clip(np.searchsorted(o, tc, "right") - 1, 0, len(on) - 1)
            since = np.maximum(tc - o[idx], 0)
            x = np.clip(since / ln[idx], 0, 1)
            tune = rng.normal(0, p["det"] * .7, len(on)) + rng.normal(0, p["det"] * .5)
            pc = gaussian_filter1d((pit + tune / 100)[idx], p["glide"] * CR * rng.uniform(.7, 1.4), mode="nearest")
            rate = p["rate"] * rng.uniform(.9, 1.1) * (1 + .07 * _drift(nc, .5, rng))
            wake = rng.uniform(.15, .55, len(on))[idx]
            depth = p["vib"] * vib * rng.uniform(.6, 1.25) * np.clip((since - wake) / rng.uniform(.4, .9), 0, 1) ** 1.5
            depth = gaussian_filter1d(depth, 12) * (.65 + .5 * np.clip(D, 0, 1)) * (1 + .22 * _drift(nc, .8, rng))
            cents = depth * np.sin(2 * np.pi * np.cumsum(rate) / CR + rng.uniform(0, 6.28))
            cents += 2.2 * _drift(nc, .6, rng) + 1.3 * _drift(nc, .012, rng)
            f = mtof(pc + cents / 100)
            a = wt[idx] * (1 - .16 * np.abs(2 * x - .9) ** 2)
            a *= 1 - p["dip"] * (rng.uniform(.5, 1.3, len(on)) * leap)[idx] * np.exp(-since / .06) * (since < .6) * (idx > 0)
            a = gaussian_filter1d(a, 9, mode="nearest") * D
            s = np.clip(tc / (p["att"] * rng.uniform(.75, 1.3)), 0, 1)
            a *= s * s * (3 - 2 * s)
            late = tc - (t1 - t0) + rng.uniform(0, .07)
            a *= np.where(late > 0, np.exp(-np.maximum(late, 0) / p["rel"]), 1) * (1 + .07 * _drift(nc, .3, rng) + .025 * _drift(nc, .02, rng))
            a = gaussian_filter1d(np.maximum(a, 0), 3)
            a[-60:] *= np.linspace(1, 0, 60)
            br = np.clip(.15 + bright + .62 * a, 0, .97) * (LV - 1)
            pos = np.cumsum(np.interp(si, ci, f)) / SR + rng.random()
            pos = ((pos - np.floor(pos)) * TS).astype(F)
            i = np.minimum(pos.astype(np.int32), TS - 1)
            u = pos - i
            b = np.interp(si, ci, br).astype(F)
            j = np.minimum(b.astype(np.int32), LV - 2)
            w2 = b - j
            q = j * (TS + 1) + i
            y = (tab[q] * (1 - u) + tab[q + 1] * u) * (1 - w2) + (tab[q + TS + 1] * (1 - u) + tab[q + TS + 2] * u) * w2
            # rosin: noise that the string gates once per period
            nz = ss.lfilter([1, -.9], [1, -.55], rng.standard_normal(n)).astype(F)
            y = y + nz * F(.035 * noise) * (F(.4) + F(1.2) * (pos / TS) ** 2)
            y = y * np.interp(si, ci, a).astype(F)
            y = ss.oaconvolve(y, _body(p["kind"], k).astype(F))
            z = p["at"] + p["wide"] * ((2 * k + 1) / p["n"] - 1)
            add_wrap(buf, pan(y, float(np.clip(z, -.9, .9))).astype(F) / F(np.sqrt(p["n"])), (t0 + rng.uniform(0, .006)) * SR)


# ---------------------------------------------------------------- a track
TONE = {   # seating EQ per kind of stem
    "piano": [("hp", 38, 1), ("pk", 300, -2.0, .6), ("pk", 2800, 2.5, .9), ("lp", 12000, 1)],
    "violins": [("hp", 190, 2), ("pk", 1150, -1.5, .5), ("pk", 3000, -1.5, .5), ("lp", 8500, 1)],
    "violas": [("hp", 130, 2), ("pk", 330, -2, .5), ("pk", 1300, -1, .5), ("lp", 6500, 1)],
    "cellos": [("hp", 62, 2), ("pk", 250, -1.5, .5), ("pk", 800, -1, .5), ("lp", 6000, 1)],
    "basses": [("hp", 36, 2), ("pk", 200, -2.5, .5), ("lp", 1300, 1)],
    "air": [("hp", 500, 2), ("lp", 4200, 1)],
    "harp": [("hp", 95, 1), ("pk", 420, -1.5, .5), ("lp", 7000, 1)],
    "drum": [("hp", 40, 2), ("lp", 1800, 1)],
}


class Piece:
    """bars of 4/4. tempo: [(bar, bpm)]; joins: bars (1-based) where a phrase starts, each prepared by a breath."""

    def __init__(self, name, bars, tempo, harmony, joins, seed=0):
        self.name, self.bars = name, bars
        self.ch = th.chords(harmony, 4)
        assert len(harmony.split("|")) == bars, (name, len(harmony.split("|")))
        self.joins = sorted(joins)
        r = rng_for("tempo", name, seed)
        g = np.arange(bars * 32 + 1) / 8.0          # beats, 32 steps per bar
        bpm = np.interp(g / 4 + 1, *zip(*tempo))
        ends = np.array(self.joins + [bars + 1]) * 4.0 - 4
        starts = np.concatenate([[0], ends[:-1]])
        i = np.clip(np.searchsorted(ends, g, "right"), 0, len(ends) - 1)
        x = (g - starts[i]) / (ends[i] - starts[i])
        left = ends[i] - g
        bpm = bpm * (.985 + .04 * np.sin(np.pi * np.clip(x, 0, 1))) * (1 - .13 * np.exp(-left / 1.1))
        w = gaussian_filter1d(r.standard_normal(len(g)), 10, mode="wrap")
        bpm *= 1 + .012 * w / w.std()
        self._g = g
        self._t = np.concatenate([[0], np.cumsum(60 / (.5 * (bpm[1:] + bpm[:-1])) / 8)])
        self.n = sf.next_fast_len(int(self._t[-1] * SR), real=True)
        self._t *= self.n / SR / self._t[-1]
        change = [c[0] for a, c in zip([self.ch[-1]] + self.ch, self.ch) if a[4] != c[4]]
        self._ped = np.array([float(self.T(b)) + .07 for b in change])
        self.stems, self.cfg, self.rng, self.events = {}, {}, {}, []

    def T(self, beat):
        beat = np.asarray(beat, float)
        k = np.floor(beat / (self.bars * 4))
        return np.interp(beat - k * self.bars * 4, self._g, self._t) + k * self.n / SR

    def cues(self):
        return [round(float(self.T((b - 1) * 4)) + LEAD_IN, 2) for b in self.joins]

    def stem(self, name, tone, level, send):
        self.stems[name] = np.zeros((2, 1 if SCORE_ONLY else self.n), F)
        self.cfg[name] = (tone, level, send)
        self.rng[name] = rng_for(self.name, name)

    def dyn(self, pts):
        """[(bar, level)] -> function of seconds."""
        b, l = zip(*pts)
        t = self.T((np.array(b, float) - 1) * 4)
        return lambda s: np.interp(s, t, l)

    def part(self, text, first):
        """Notation that starts at bar `first`."""
        return [(b + (first - 1) * 4, d, m) for b, d, m in th.line(text, 4)]

    def log(self, stem, ev):
        self.events += [(stem, b, d, m) for b, d, m in ev]

    # -- struck
    def _pedal(self, t):
        """The next moment the pedal lifts: just after the harmony changes."""
        c = self._ped
        i = np.searchsorted(c, t + .12, "right")
        return c[i] if i < len(c) else self.n / SR + 1.5

    def play(self, stem, ev, dyn, inst=piano, lead=0.0, hold=0.0, spread=.009, contour=.014):
        """A pianist's line. ev: (beat, dur, midi[, accent]). Long notes speak, pickups lean in, the touch wanders."""
        r, d = self.rng[stem], self.dyn(dyn)
        mean = np.mean([e[2] for e in ev])
        wander = tempo = 0.0
        for e in sorted(ev):
            b, dur, m = e[:3]
            wander = .75 * wander + r.normal(0, .045)
            tempo = .6 * tempo + r.normal(0, spread * .8)
            t = float(self.T(b))
            v = float(d(t)) * (1 + contour * (m - mean)) * (1 + wander) * (e[3] if len(e) > 3 else .86 + .055 * min(dur, 3))
            end = float(self.T(b + dur))
            ring = max(end, self._pedal(t)) + hold - t
            if not SCORE_ONLY:
                add_wrap(self.stems[stem], inst(m, float(np.clip(v, .03, .98)), ring, r), round((t + lead + tempo) * SR))
        self.log(stem, [e[:3] for e in ev])

    def figure(self, stem, bars, voicing, patterns, dyn, bass=36, inst=piano, **kw):
        """Broken chords. voicing (parts, lo, hi); a pattern is 'step:tok tok ...' where a digit is a voice (5+ = octave up),
        b = bass, B = bass an octave up, - = let it ring. Patterns rotate bar by bar."""
        a, z = bars
        ch = [c for c in self.ch if (a - 1) * 4 <= c[0] < z * 4]
        vo = th.voice(ch, *voicing)
        bl = th.bass_line(ch, bass)
        ev = []
        for bar in range(a, z + 1):
            st, toks = patterns[(bar - a) % len(patterns)].split(":")
            st = float(st)
            for i, tok in enumerate(toks.split()):
                b = (bar - 1) * 4 + i * st
                if tok == "-":
                    continue
                k = max(j for j, c in enumerate(ch) if c[0] <= b + 1e-6)
                if tok in "bB":
                    m = th.at(bl, b)[2] + 12 * (tok == "B")
                else:
                    q = int(tok)
                    m = int(vo[k][q % voicing[0]]) + 12 * (q // voicing[0])
                acc = 1.12 if i == 0 else .92 if (i * st) % 2 == 0 else .84 if (i * st) % 1 == 0 else .74
                ev.append((b, st, m, acc))
        self.play(stem, ev, dyn, inst, contour=.004, **kw)

    def low(self, stem, notes, dyn, inst=piano):
        """Single struck basses or chords: [(bar, beat, 'D2 A2', dur)]"""
        ev = []
        for bar, beat, names, dur in notes:
            for i, x in enumerate(names.split()):
                ev.append(((bar - 1) * 4 + beat + .05 * i, dur, th.midi(x), 1.0 if i == 0 else .82))
        self.play(stem, ev, dyn, inst, hold=.4)

    # -- bowed
    def bow(self, stem, section, ev, dyn, lead=.09, breaths=(), **kw):
        nts = []
        for e in ev:
            b, d, m = e[:3]
            t0, t1 = float(self.T(b)) - lead, float(self.T(b + d)) - lead
            if (b + d) / 4 + 1 in breaths:
                t1 -= .3
            nts.append((t0, t1, m, 1.0))
        if not SCORE_ONLY:
            bowed(self.stems[stem], nts, section, self.rng[stem], self.dyn(dyn), **kw)
        self.log(stem, [e[:3] for e in ev])

    def pad(self, stem, section, bars, voicing, dyn, breaths=(), **kw):
        a, z = bars
        ch = [c for c in self.ch if (a - 1) * 4 <= c[0] < z * 4]
        vo = th.voice(ch, *voicing)
        for ln in th.voice_lines(ch, vo):
            self.bow(stem, section, ln, dyn, lead=.16, breaths=breaths, **kw)

    def roots(self, stem, bars, dyn, lo=36, section="basses", **kw):
        a, z = bars
        self.bow(stem, section, th.bass_line([c for c in self.ch if (a - 1) * 4 <= c[0] < z * 4], lo), dyn, lead=.12, **kw)

    # -- mix
    def master(self, target, tilt=(), ride=.35):
        n = self.n
        f = sf.rfftfreq(n, 1 / SR)
        dry = np.zeros((2, len(f)), complex)
        wet = np.zeros_like(dry)
        rep = []
        for name, x in self.stems.items():
            tone, level, send = self.cfg[name]
            X = sf.rfft(x.astype(float), axis=-1)
            if tone == "piano":
                h = _sympathy()
                X = X + .16 * X * sf.rfft(np.pad(h, ((0, 0), (0, n - h.shape[1]))), axis=-1)
            X = X * eq_curve(f, TONE[tone])
            g = 10 ** ((level - lufs(sf.irfft(X, n, axis=-1))) / 20)
            rep.append(f"{name}:{20 * np.log10(g):+.0f}")
            dry += X * g
            wet += X * g * send
        R = sf.rfft(circ_reverb(sf.irfft(wet, n, axis=-1), make_ir("chamber", **HALL)), axis=-1)
        R *= eq_curve(f, [("hp", 150, 1.5), ("pk", 320, -2.5, .7), ("lp", 9000, 1)])
        Y = (dry + R) * eq_curve(f, [("hp", 32, 2), ("hs", 2400, 3.0), ("lp", 15000, 3)] + list(tilt))
        M, S = (Y[0] + Y[1]) / 2, (Y[0] - Y[1]) / 2
        S *= eq_curve(f, [("hp", 160, 2)])         # one bass in the middle
        y = sf.irfft(np.stack([M + S, M - S]), n, axis=-1)
        y *= db(target - lufs(y))
        # a hand on the fader: over several seconds, quiet passages come up a little and loud ones go down
        e = np.sqrt(gaussian_filter1d((y ** 2).mean(0)[::480], 180, mode="wrap"))
        lv = np.clip(20 * np.log10(e + 1e-9), target - 16, None)
        y *= db(np.interp(np.arange(n), np.arange(len(lv)) * 480, -ride * (lv - lv.mean()), period=n))
        for _ in range(3):
            y = limit(y * db(target - lufs(y)), -1.6, look=.012)
        self.report = " ".join(rep)
        return np.roll(y, int(LEAD_IN * SR), axis=1)


def room(x, target, wet=.5):
    """Put a one-shot in the same hall."""
    n = x.shape[-1]
    ir = make_ir("chamber", **HALL)
    y = np.concatenate([x, np.zeros((2, ir.shape[1]))], axis=1)
    R = sf.rfft(circ_reverb(y, ir), axis=-1) * eq_curve(sf.rfftfreq(y.shape[1], 1 / SR), [("hp", 150, 1.5), ("pk", 320, -2.5, .7), ("lp", 6000, 1)])
    y = (y * 1.0 + wet * sf.irfft(R, y.shape[1], axis=-1))[:, :n]
    y = sf.irfft(sf.rfft(y, axis=-1) * eq_curve(sf.rfftfreq(n, 1 / SR), [("hp", 50, 2), ("lp", 4500, 1)]), n, axis=-1)
    y[:, -SR:] *= np.cos(np.linspace(0, np.pi / 2, SR)) ** 2
    return limit(y * db(target - lufs(y)), -1.6)

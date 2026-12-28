"""Measures every expected file and fails loudly. usage: check.py [--pitch]
--pitch also compares the rendered harmony with the written score."""
import json
import os
import re
import subprocess
import sys
from multiprocessing import Pool
import numpy as np
import scipy.fft as sf
import scipy.signal as ss
from dsp import SR, OUT, decode, seam
from scores import CITIES, parsed
import film
import portland
import sfx
import amb

LU = {0: -18.0, 1: -17.3, 2: -16.7, 3: -16.0}
LU_FILM = {"title": -17.2, "portland_0": -18.2, "portland_1": -17.7, "portland_2": -17.2, "portland_3": -16.9}


try:
    with open(f"{OUT}/music/cues.json") as _f:
        CUES = json.load(_f)
except FileNotFoundError:
    CUES = {}


def expected():
    e = [(f"music/{c}_{m}.ogg", "music", True, m) for c in CITIES for m in range(4)]
    e += [("music/title.ogg", "music", True, None), ("music/finale.ogg", "music", False, None),
          ("music/portland_bridge.ogg", "bridge", False, None)]
    e += [(f"sfx/{f}.ogg", "sfx", loop, peak) for f, _, _, loop, peak in sfx.files()]
    return e + [(f"amb/{a}.ogg", "amb", True, None) for a in amb.A]


def ebur(path):
    t = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true", "-f", "null", "-"],
                       capture_output=True, text=True).stderr
    t = t[t.rindex("Summary:"):]
    g = lambda k: float(re.search(k + r":\s+(-?[\d.]+|-inf|nan)", t)[1])
    return g("I"), g("LRA"), g("Peak")


def one(e):
    rel, kind, loop, arg = e
    p = f"{OUT}/{rel}"
    if not os.path.exists(p):
        return dict(rel=rel, err=["MISSING"], n=0, row="")
    x, sr = decode(p)
    err = []

    def need(ok, msg):
        if not ok:
            err.append(msg)
    n = x.shape[1]
    I, lra, tp = ebur(p)
    pk = 20 * np.log10(np.abs(x).max() + 1e-12)
    P = (np.abs(sf.rfft(x, axis=1)) ** 2).sum(0)
    f = sf.rfftfreq(n, 1 / sr)
    cen = float((P * f).sum() / P.sum())
    hi = float(P[f > 8000].sum() / P.sum())
    sub = float(P[f < 45].sum() / P.sum())
    dc = float(np.abs(x.mean(1)).max())
    s = seam(x) if loop else 0
    need(np.isfinite(x).all(), "NaN")
    need(sr == SR, f"rate {sr}")
    need(dc < 2e-3, f"DC {dc:.4f}")
    need(tp < -.9, f"true peak {tp}")
    need((np.abs(x) > .999).sum() == 0, "clipped")
    need(s < 1.6, f"seam {s:.2f}")
    if kind == "music":
        need(x.shape[0] == 2, "not stereo")
        tgt = LU_FILM.get(rel[6:-4], LU.get(arg, -16.5))
        need(abs(I - tgt) < 1.0, f"loudness {I}")
        need(90 <= n / sr <= 185, "length")
        if rel[6:-4] in LU_FILM:
            low = ss.sosfiltfilt(ss.butter(4, 120, fs=sr, output="sos"), x)
            need(np.corrcoef(low)[0, 1] > .8, "wide bass")
            need(pk - 10 * np.log10((x ** 2).mean()) > 14, "squashed")
            c = CUES.get(rel[6:-4], [])
            need(len(c) > 6 and max(np.diff(c + [n / sr + c[0]])) < 20, "cues.json missing or too sparse")
        need(hi < .02, f"harsh highs {hi:.3f}")
        need(sub < .35, f"sub heavy {sub:.2f}")
        w = np.sqrt((x[:, :n // SR * SR] ** 2).mean(0).reshape(-1, SR).mean(1))
        need(20 * np.log10(w.min() + 1e-9) > -62 or not loop, "goes silent")
    elif kind == "bridge":
        need(x.shape[0] == 2 and 6 < n / sr < 9 and abs(I + 23) < 1.5, f"bridge {I}")
        need(np.abs(x[:, -480:]).max() < .003, "cut tail")
    elif kind == "sfx":
        need(x.shape[0] == 1 or loop, "not mono")
        need(abs(pk - arg) < 2.0, f"peak {pk:.1f}")
        if not loop:
            on = np.flatnonzero(np.abs(x).max(0) > .02 * np.abs(x).max())[0] / sr * 1000
            need(on < 5, f"late start {on:.1f} ms")
            need(np.abs(x[:, -48:]).max() < .02, "cut tail")
    else:
        need(x.shape[0] == 2 and 25 <= n / sr <= 40, "shape")
        need(-38 < I < -22, f"loudness {I}")
    row = f"{rel:36s}{n:9d}{n / sr:8.2f}s{I:7.1f}{lra:6.1f}{pk:7.1f}{tp:7.1f}{cen:8.0f}{sub * 100:6.1f}{s:7.2f}{os.path.getsize(p) / 1024:8.0f}k"
    return dict(rel=rel, err=err, n=n, cen=cen, row=row)


def chroma(x, a, b):
    """Harmonic pitch-class energy between samples a and b (wrapping)."""
    n = x.shape[1]
    y = x[:, np.arange(a, b) % n].mean(0)
    y = y * np.hanning(len(y))
    P = np.abs(sf.rfft(y, 4 * SR if len(y) < 4 * SR else None))
    f = sf.rfftfreq(max(len(y), 4 * SR) if len(y) < 4 * SR else len(y), 1 / SR)
    c = np.zeros(12)
    for m in range(40, 84):
        f0 = 440 * 2 ** ((m - 69) / 12)
        k = (f > f0 * 2 ** (-.4 / 12)) & (f < f0 * 2 ** (.4 / 12))
        c[m % 12] += P[k].max() if k.any() else 0
    return c


def film_pitch(name):
    film.SCORE_ONLY = True
    p = portland.PIECES[name]()[0]
    x, _ = decode(f"{OUT}/music/{name}.ogg")
    ok = 0
    for b in range(p.bars):
        a, z = (int((float(p.T(q * 4)) + film.LEAD_IN) * SR) for q in (b, b + 1))
        written = {m % 12 for _, t, d, m in p.events if t < b * 4 + 4 and t + d > b * 4} | {q for c in p.ch if b * 4 <= c[0] < b * 4 + 4 for q in c[2]}
        ok += len(set(np.argsort(chroma(x, a, z))[::-1][:3]) & written) >= min(3, len(written))
    return f"{name}: bars whose 3 loudest notes are written {ok}/{p.bars}, clashes in the score {len(portland.lint(p))}"


def pitch(job):
    """Share of chords whose loudest classes are the written ones, and of long melody notes that are audible."""
    name, m = job
    if name in portland.PIECES or f"{name}_{m}" in portland.PIECES:
        return film_pitch(name if m is None else f"{name}_{m}")
    s = parsed(name)
    x, _ = decode(f"{OUT}/music/{name}{'' if m is None else f'_{m}'}.ogg")
    total = s["beats"] * s["bars"]
    n = x.shape[1] - (8 * SR if name == "finale" else 0)
    T = lambda b: (b - .07 * np.sin(2 * np.pi * b / s["phrase"]) - .035 * np.sin(4 * np.pi * b / s["phrase"])) / total * n
    ch = s["light"] if m in (2, 3) else s["dark"]
    mel = {0: s.get("frag"), 1: s.get("ember")}.get(m, s["theme"])
    ok = 0
    for b, d, pcs, _, _ in ch:
        c = chroma(x, int(T(b + .25)), int(T(b + d)))
        ok += len(set(np.argsort(c)[::-1][:len(set(pcs))]) & set(pcs)) >= min(2, len(set(pcs)))
    hits = tot = 0
    for b, d, p in mel:
        if d < 1:
            continue
        y = x[:, np.arange(int(T(b)), int(T(b + d))) % x.shape[1]].mean(0)
        P = np.abs(sf.rfft(y * np.hanning(len(y)), 4 * SR if len(y) < 4 * SR else len(y)))
        f = np.arange(len(P)) * SR / max(len(y), 4 * SR)
        lev = [max(P[(f > 440 * 2 ** ((q + o - 69 - .4) / 12)) & (f < 440 * 2 ** ((q + o - 69 + .4) / 12))].max() for o in (-12, 0, 12)) for q in range(p - 6, p + 6)]
        hits += sorted(lev, reverse=True).index(lev[6]) < 5
        tot += 1
    return f"{name}{'' if m is None else f'_{m}'}: chords {ok}/{len(ch)}, melody {hits}/{tot}"


if __name__ == "__main__":
    ex = expected()
    with Pool(7) as p:
        res = p.map(one, ex)
        print(f"{'file':36s}{'samples':>9s}{'len':>9s}{'LUFS':>7s}{'LRA':>6s}{'peak':>7s}{'TP':>7s}{'centr':>8s}{'sub%':>6s}{'seam':>7s}{'size':>9s}")
        by = {r["rel"]: r for r in res}
        for c in CITIES:
            rs = [by[f"music/{c}_{m}.ogg"] for m in range(4)]
            if c != "portland" and len({r["n"] for r in rs}) != 1:
                rs[0]["err"].append("mood lengths differ")
            if all("cen" in r for r in rs) and not rs[0]["cen"] < rs[3]["cen"]:
                rs[0]["err"].append("ruin is not darker than bloom")
        for r in res:
            print(r["row"] or r["rel"], "  !! " + "; ".join(r["err"]) if r["err"] else "")
        have = {os.path.relpath(os.path.join(d, f), OUT) for d, _, fs in os.walk(OUT) for f in fs if f.endswith(".ogg")}
        extra = have - {e[0] for e in ex}
        size = sum(os.path.getsize(f"{OUT}/{f}") for f in have) / 1e6
        bad = sum(bool(r["err"]) for r in res) + len(extra) + (size > 52)
        if extra:
            print("unexpected files:", sorted(extra))
        print(f"{len(ex)} expected, {len(have)} present, {size:.1f} MB, {bad} problem(s)")
        if "--pitch" in sys.argv:
            for r in p.imap(pitch, [(c, m) for c in CITIES for m in range(4)] + [("title", None), ("finale", None)]):
                print(r)
    sys.exit(bad > 0)

"""Score notation, chords, voice leading and a small species-counterpoint solver."""
import itertools
import re
import numpy as np

PC = dict(C=0, D=2, E=4, F=5, G=7, A=9, B=11)
QUAL = {
    "": (0, 4, 7), "m": (0, 3, 7), "5": (0, 7), "maj7": (0, 4, 7, 11), "m7": (0, 3, 7, 10), "7": (0, 4, 7, 10),
    "add9": (0, 4, 7, 2), "madd9": (0, 3, 7, 2), "maj9": (0, 4, 7, 11, 2), "m9": (0, 3, 7, 10, 2),
    "sus4": (0, 5, 7), "sus2": (0, 2, 7), "7sus4": (0, 5, 7, 10), "6": (0, 4, 7, 9),
}


def pc(s):
    return (PC[s[0]] + s.count("#") - s[1:].count("b")) % 12


def midi(s):
    m = re.fullmatch(r"([A-G][#b]?)(-?\d)", s)
    return (int(m[2]) + 1) * 12 + PC[m[1][0]] + m[1].count("#") - m[1][1:].count("b")


def chord(s):
    """-> (pitch classes, bass pc)"""
    m = re.fullmatch(r"([A-G][#b]?)([^/]*)(?:/([A-G][#b]?))?", s)
    r = pc(m[1])
    return tuple((r + i) % 12 for i in QUAL[m[2]]), pc(m[3]) if m[3] else r


def chords(s, beats):
    """'Dm | Bb F/A | ...' -> [(beat, dur, pcs, bass, name)]"""
    out = []
    for b, bar in enumerate(x.split() for x in s.strip().split("|")):
        for i, c in enumerate(bar):
            d = beats / len(bar)
            out.append((b * beats + i * d, d, *chord(c), c))
    return out


def line(s, beats, bars=None):
    """'A4:1 r:3 | ...' -> [(beat, dur, midi)]; '.' is an empty bar, '%n' repeats bar n."""
    raw = [b.strip() for b in s.strip().split("|")]
    if bars:
        assert len(raw) == bars, f"{len(raw)} bars, wanted {bars}"
    out = []
    for b, bar in enumerate(raw):
        if bar.startswith("%"):
            bar = raw[int(bar[1:]) - 1]
        if bar == ".":
            continue
        t = 0.0
        for tok in bar.split():
            n, d = tok.split(":")
            if n != "r":
                out.append((b * beats + t, float(d), midi(n)))
            t += float(d)
        assert abs(t - beats) < 1e-6, f"bar {b + 1} has {t} beats: {bar}"
    return out


def at(ch, beat):
    for c in ch:
        if c[0] <= beat + 1e-6 < c[0] + c[1]:
            return c
    return ch[-1]


def lint(mel, ch, label):
    """Long or accented melody notes must not sit a semitone above a chord tone."""
    bad = []
    for b, d, m in mel:
        c = at(ch, b)
        if d >= 1 and any((m - p) % 12 == 1 for p in c[2]) and m % 12 not in c[2]:
            bad.append(f"{label}: beat {b} midi {m} over {c[4]}")
    return bad


def voice(ch, n, lo, hi):
    """Smoothest n-part voicing of a cyclic chord sequence by dynamic programming."""
    cands = []
    for _, _, pcs, bass, _ in ch:
        notes = [m for m in range(lo, hi + 1) if m % 12 in pcs]
        full = set(pcs)
        colour = {pcs[1]}   # the third (or suspension) is essential; missing sevenths and ninths cost
        extra = set(pcs[3:])
        cs = []
        bare = sum(1 for m in notes) < n + 1      # open fifths may need a doubled unison
        for c in (itertools.combinations_with_replacement if bare else itertools.combinations)(notes, n):
            g = np.diff(c)
            if (g > 12).any() or (not bare and (g < 2).any()) or not colour <= {m % 12 for m in c}:
                continue
            missing = len(full - {m % 12 for m in c}) if len(full) <= n else 0
            cost = 2.0 * missing + 2.0 * len(extra - {m % 12 for m in c}) + sum(1.5 for a, x in zip(c, g) if x < 5 and a < 52) + sum(.8 for x in g if x < 3) + .02 * abs(np.mean(c) - (lo + hi) / 2) ** 2
            cs.append((np.array(c), cost))
        if not cs:
            raise ValueError(f"no voicing for {pcs} in {lo}-{hi}")
        cs.sort(key=lambda x: x[1])
        cands.append(cs[:160])
    arr = [np.stack([c for c, _ in cs]) for cs in cands]
    own = [np.array([x for _, x in cs]) for cs in cands]

    def trans(A, B):
        d = B[None] - A[:, None]
        cost = np.abs(d).sum(-1) + .6 * np.abs(d).max(-1)
        for i in range(n):
            for j in range(i):
                ia, ib = (A[:, i] - A[:, j]) % 12, (B[:, i] - B[:, j]) % 12
                par = (ia[:, None] == ib[None]) & np.isin(ib[None], (0, 7)) & (d[:, :, i] != 0) & (np.sign(d[:, :, i]) == np.sign(d[:, :, j]))
                cost = cost + 3.0 * par
        return cost
    T = [trans(arr[i], arr[(i + 1) % len(arr)]) for i in range(len(arr))]
    best = None
    for s in range(min(12, len(arr[0]))):
        cost = np.full(len(arr[0]), 1e9)
        cost[s] = own[0][s]
        back = []
        for i in range(len(arr) - 1):
            M = cost[:, None] + T[i]
            back.append(M.argmin(0))
            cost = M.min(0) + own[i + 1]
        cost = cost + T[-1][:, s]
        e = int(cost.argmin())
        if best is None or cost[e] < best[0]:
            path = [e]
            for bk in back[::-1]:
                path.append(int(bk[path[-1]]))
            best = (cost[e], path[::-1])
    return [arr[i][k] for i, k in enumerate(best[1])]


def voice_lines(ch, voicing):
    """Split voicings in to lines, tying common tones. -> per voice [(beat, dur, midi)]"""
    out = []
    for v in range(len(voicing[0])):
        ln = []
        for c, vc in zip(ch, voicing):
            if ln and ln[-1][2] == vc[v] and ln[-1][1] < 8 and abs(ln[-1][0] + ln[-1][1] - c[0]) < 1e-6:
                ln[-1] = (ln[-1][0], ln[-1][1] + c[1], ln[-1][2])
            else:
                ln.append((c[0], c[1], int(vc[v])))
        out.append(ln)
    return out


def bass_line(ch, lo=36):
    out = []
    prev = lo + 5
    for b, d, _, bs, _ in ch:
        m = min((x for x in range(lo - 2, lo + 13) if x % 12 == bs), key=lambda x: abs(x - prev) + .15 * abs(x - lo - 4))
        prev = m
        if out and out[-1][2] == m and out[-1][1] < 8 and abs(out[-1][0] + out[-1][1] - b) < 1e-6:
            out[-1] = (out[-1][0], out[-1][1] + d, m)
        else:
            out.append((b, d, m))
    return out


def counterpoint(ch, mel, beats, lo, hi, total):
    """A second voice against `mel`: consonant, mostly stepwise, contrary, moving when the melody rests."""
    slots = []
    for bar in range(int(total // beats)):
        b0 = bar * beats
        half = 2.0 if beats == 4 else 2.0
        onsets = [m[0] - b0 for m in mel if b0 <= m[0] < b0 + beats]
        busy_late = sum(o >= half for o in onsets) >= 2
        cuts = [0.0] if busy_late and len([c for c in ch if b0 <= c[0] < b0 + beats]) == 1 else [0.0, half]
        for i, c in enumerate(cuts):
            slots.append((b0 + c, (cuts[i + 1] if i + 1 < len(cuts) else beats) - c))

    def sounding(b):
        r = [m[2] for m in mel if m[0] <= b + .01 < m[0] + m[1]]
        return r[0] if r else None
    cand = [[m for m in range(lo, hi + 1) if m % 12 in at(ch, s[0])[2]] for s in slots]
    ms = [sounding(s[0]) for s in slots]
    mid = (lo + hi) / 2
    cost = np.array([.03 * abs(m - mid) for m in cand[0]])
    back = []
    for i in range(1, len(slots)):
        M = np.zeros((len(cand[i - 1]), len(cand[i])))
        for a, x in enumerate(cand[i - 1]):
            for b, y in enumerate(cand[i]):
                d = abs(y - x)
                c = {0: 2.6, 1: 0, 2: 0, 3: .5, 4: .7, 5: 1.2, 7: 1.8}.get(d, 2.5 + .3 * d)
                c += .012 * (y - mid) ** 2
                if ms[i] is not None:
                    iv = (ms[i] - y) % 12
                    c += {1: 6, 11: 2, 2: 1, 10: .4, 6: 1, 0: 1.1}.get(iv, 0)
                    if ms[i] - y < 3:
                        c += 5
                    if ms[i - 1] is not None:
                        dm = ms[i] - ms[i - 1]
                        if dm * (y - x) > 0:
                            c += .5
                            if iv in (0, 7) and (ms[i - 1] - x) % 12 == iv:
                                c += 5
                M[a, b] = c
        T = cost[:, None] + M
        back.append(T.argmin(0))
        cost = T.min(0)
    k = int(cost.argmin())
    path = [k]
    for bk in back[::-1]:
        path.append(int(bk[path[-1]]))
    path = path[::-1]
    pcs_all = sorted({p for c in ch for p in c[2]})
    out = []
    for i, (s, k) in enumerate(zip(slots, path)):
        m = cand[i][k]
        nxt = cand[i + 1][path[i + 1]] if i + 1 < len(slots) else None
        b, d = s
        # fill a third with a diatonic passing note
        if nxt is not None and abs(nxt - m) in (3, 4) and d >= 2:
            step = [p for p in range(min(m, nxt) + 1, max(m, nxt)) if p % 12 in pcs_all]
            if step:
                pas = min(step, key=lambda p: abs(p - (m + nxt) / 2) + (abs(p - m) == 1) * .2)
                q = .5 if d < 3 else 1.0
                out += [(b, d - q, m), (b + d - q, q, pas)]
                continue
        if out and out[-1][2] == m and out[-1][1] <= 3:
            out[-1] = (out[-1][0], out[-1][1] + d, m)
        else:
            out.append((b, d, m))
    return out

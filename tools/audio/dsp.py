"""Core DSP: everything a loop touches is circular, so loops are seamless by construction."""
import os
os.environ.setdefault("OMP_NUM_THREADS", "1")
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
import subprocess
import zlib
import numpy as np
import scipy.fft as sf
import scipy.signal as ss
from scipy.ndimage import gaussian_filter1d, maximum_filter1d

SR = 48000
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.environ.get("CTW_AUDIO_OUT") or os.path.join(ROOT, "game", "assets", "audio")


def rng_for(*key):
    """Deterministic generator from any printable key."""
    return np.random.default_rng(zlib.crc32(repr(key).encode()))


def db(x):
    return 10.0 ** (np.asarray(x) / 20.0)


def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, dtype=float) - 69.0) / 12.0)


# ---------------------------------------------------------------- spectra / EQ
def eq_curve(f, bands):
    """Linear gain over frequencies f from a list of simple analogue-like bands."""
    g = np.zeros_like(f, dtype=np.float64)
    fs = np.maximum(f, 1.0)
    for b in bands or []:
        kind, f0, a = b[0], b[1], b[2]
        if kind == "hp":      # a = order
            g -= 10 * np.log10(1 + (f0 / fs) ** (2 * a))
        elif kind == "lp":
            g -= 10 * np.log10(1 + (fs / f0) ** (2 * a))
        elif kind == "pk":    # a = dB, b[3] = width in octaves
            g += a * np.exp(-0.5 * (np.log2(fs / f0) / b[3]) ** 2)
        elif kind == "hs":
            g += a / (1 + (f0 / fs) ** 2)
        elif kind == "ls":
            g += a / (1 + (fs / f0) ** 2)
    return 10 ** (g / 20)


def circ_eq(x, bands):
    n = x.shape[-1]
    X = sf.rfft(x, axis=-1)
    return sf.irfft(X * eq_curve(sf.rfftfreq(n, 1 / SR), bands), n, axis=-1)


def circ_noise(n, bands, rng, ch=1):
    """Periodic coloured noise, unit RMS."""
    f = sf.rfftfreq(n, 1 / SR)
    g = eq_curve(f, bands)
    out = []
    for _ in range(ch):
        X = (rng.standard_normal(len(f)) + 1j * rng.standard_normal(len(f))) * g
        X[0] = 0
        y = sf.irfft(X, n)
        out.append(y / np.sqrt(np.mean(y ** 2)))
    return out[0] if ch == 1 else np.stack(out)


def circ_lfo(n, rate, rng, lo=0.0, hi=1.0):
    """Periodic smooth random modulator; `rate` is the highest frequency in Hz."""
    k = max(2, int(rate * n / SR))
    m = max(64, k * 16)
    X = np.zeros(m // 2 + 1, complex)
    X[1:k + 1] = rng.standard_normal(k) + 1j * rng.standard_normal(k)
    y = sf.irfft(X, m)
    y = (y - y.min()) / (np.ptp(y) + 1e-12)
    y = np.append(y, y[0])
    # cubic periodic upsample
    from scipy.interpolate import CubicSpline
    cs = CubicSpline(np.arange(m + 1), y, bc_type="periodic")
    return lo + (hi - lo) * np.clip(cs(np.arange(n) * m / n), 0, 1)


def add_wrap(buf, x, start):
    """Mix x (n,) or (2,n) in stereo/mono buf at sample `start`, wrapping round the end."""
    n = buf.shape[-1]
    start = int(start) % n
    i = 0
    L = x.shape[-1]
    while i < L:
        k = min(L - i, n - start)
        buf[..., start:start + k] += x[..., i:i + k]
        i += k
        start = 0


def pan(x, p):
    """Equal-power pan of mono with a tiny inter-aural delay. p in -1..1"""
    a = (p + 1) * np.pi / 4
    d = int(abs(p) * 22)
    l, r = np.cos(a) * x, np.sin(a) * x
    if d:
        z = np.zeros(d, x.dtype)
        if p > 0:
            l, r = np.concatenate([z, l]), np.concatenate([r, z])
        else:
            l, r = np.concatenate([l, z]), np.concatenate([z, r])
    return np.stack([l, r])


def circ_read(x, delay):
    """Read circular x at (i - delay[i]) with 4-point Hermite interpolation."""
    n = x.shape[-1]
    pos = np.arange(n) - delay
    i = np.floor(pos).astype(np.int64)
    f = (pos - i).astype(np.float32)
    a, b, c, d = (x[..., (i + k) % n] for k in (-1, 0, 1, 2))
    c1 = 0.5 * (c - a)
    c2 = a - 2.5 * b + 2 * c - 0.5 * d
    c3 = 0.5 * (d - a) + 1.5 * (b - c)
    return ((c3 * f + c2) * f + c1) * f + b


def wow(x, cents, rng):
    """Tape wow + flutter, periodic over the buffer."""
    n = x.shape[-1]
    t = np.arange(n) / n
    T = n / SR
    d = np.zeros(n)
    for hz, share in ((0.31, .45), (0.53, .6), (0.87, .35), (6.3, .06)):
        k = max(1, round(hz * T * rng.uniform(.9, 1.1)))
        w = 2 * np.pi * k
        amp = (2 ** (cents * share / 1200) - 1) / (w / T) * SR
        d += amp * np.sin(w * t + rng.uniform(0, 6.28))
    return circ_read(x, d - d.min())


# ---------------------------------------------------------------- reverb
_ir = {}


def make_ir(name, low=5.0, mid=3.6, high=1.1, pre=0.022, build=0.03, seed=1, length=None):
    """Synthetic hall: independent octave bands of noise, each with its own decay time."""
    key = (name, low, mid, high, pre, build, seed)
    if key in _ir:
        return _ir[key]
    rng = rng_for("ir", key)
    L = int(SR * (length or max(low, mid) * 1.15))
    t = np.arange(L) / SR
    f = sf.rfftfreq(L, 1 / SR)
    lf = np.log2(np.maximum(f, 1))
    cs = np.arange(5.5, 14.1, 0.5)
    pts_f = np.log2([60, 700, 9000])
    out = np.zeros((2, L))
    common = rng.standard_normal(L)
    noise = [rng.standard_normal(L) for _ in range(2)]
    for c in cs:
        w = np.exp(-0.5 * ((lf - c) / 0.3) ** 2)
        rt = np.interp(c, pts_f, [low, mid, high])
        env = np.exp(-6.91 * t / rt)
        lvl = 1.0 if c < 11 else 2 ** (-(c - 11) * 0.7)
        mono = np.clip((8.2 - c) / 1.5, 0, 0.9)
        for ch in range(2):
            src = np.sqrt(1 - mono ** 2) * noise[ch] + mono * common
            out[ch] += lvl * env * sf.irfft(sf.rfft(src) * w, L)
    out *= 1 - np.exp(-t / build)
    out[:, -2400:] *= np.linspace(1, 0, 2400)
    er = np.zeros((2, L))
    for i in range(14):
        for ch in range(2):
            er[ch, int(SR * (0.004 + 0.075 * rng.random()))] += rng.choice([-1, 1]) * 0.75 ** i
    er = ss.lfilter(*ss.butter(1, 3500 / (SR / 2)), er)
    out /= np.sqrt((out ** 2).sum(axis=1, keepdims=True))
    er /= np.sqrt((er ** 2).sum(axis=1, keepdims=True))
    out = out + 0.35 * er
    p = int(pre * SR)
    out = np.concatenate([np.zeros((2, p)), out], axis=1)
    _ir[key] = out
    return out


def circ_reverb(x, ir):
    """Circular convolution of stereo x with stereo ir."""
    n = x.shape[-1]
    h = np.zeros((2, n))
    k = 0
    while k < ir.shape[-1]:
        seg = ir[:, k:k + n]
        h[:, :seg.shape[-1]] += seg
        k += n
    X = sf.rfft(x, axis=-1)
    X = np.stack([0.75 * X[0] + 0.25 * X[1], 0.25 * X[0] + 0.75 * X[1]])
    return sf.irfft(X * sf.rfft(h, axis=-1), n, axis=-1)


# ---------------------------------------------------------------- loudness / dynamics
_kb = [([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585]),
       ([1, -2, 1], [1, -1.99004745483398, 0.99007225036621])]


def lufs(x):
    x = np.atleast_2d(x)
    if x.shape[0] == 1:
        x = np.concatenate([x, np.zeros_like(x)])   # ffmpeg counts mono once
    y = x
    for b, a in _kb:
        y = ss.lfilter(b, a, y, axis=-1)
    p = np.cumsum(np.concatenate([[0], (y ** 2).sum(0)]))
    w, h = int(.4 * SR), int(.1 * SR)
    if y.shape[-1] < w:
        return -0.691 + 10 * np.log10(p[-1] / y.shape[-1] + 1e-12)
    s = np.arange(0, y.shape[-1] - w + 1, h)
    z = (p[s + w] - p[s]) / w
    l = -0.691 + 10 * np.log10(z + 1e-12)
    g = z[l > -70]
    if not len(g):
        return -99.0
    r = -0.691 + 10 * np.log10(g.mean()) - 10
    g = z[(l > -70) & (l > r)]
    return -0.691 + 10 * np.log10(g.mean())


def glue(x, thresh_db, ratio, rng_ms=180):
    """Slow circular bus compressor."""
    p = np.sqrt(gaussian_filter1d((x ** 2).mean(0)[::32], rng_ms * SR / 32000, mode="wrap"))
    l = 20 * np.log10(p + 1e-9)
    over = np.maximum(l - thresh_db, 0)
    g = 10 ** (-over * (1 - 1 / ratio) / 20)
    n = x.shape[-1]
    return x * np.interp(np.arange(n), np.arange(len(g)) * 32, g, period=n)


def limit(x, ceil_db=-1.6, look=0.004):
    """Circular look-ahead limiter measured on a 4x oversampled peak envelope."""
    c = db(ceil_db)
    n = x.shape[-1]
    pk = np.zeros(n)
    X = np.concatenate([x[:, -64:], x, x[:, :64]], axis=1)
    up = np.abs(ss.resample_poly(X, 4, 1, axis=-1)).max(0)[256:256 + 4 * n]
    pk = up.reshape(n, 4).max(1)
    g = np.minimum(1, c / np.maximum(pk, 1e-9))
    w = int(look * SR) * 2 + 1
    g = -maximum_filter1d(-g, w, mode="wrap")
    g = gaussian_filter1d(g, w / 6, mode="wrap", truncate=3)
    return x * g


def soft(x, drive=1.0):
    """Gentle asymmetric saturation; unity gain for small signals."""
    y = np.tanh(drive * x + 0.06 * drive) - np.tanh(0.06 * drive)
    return y / drive


# ---------------------------------------------------------------- output
def seam(x):
    """Jump and slope change across the loop point against the local 99.9th percentile (1 = as usual)."""
    w = 2400
    y = np.concatenate([x[:, -w:], x[:, :w]], axis=1)
    d1, d2 = np.abs(np.diff(y, axis=1)), np.abs(np.diff(y, 2, axis=1))
    a = d1[:, w - 2:w + 1].max() / (np.percentile(d1, 99.9) + 1e-5)
    b = d2[:, w - 3:w + 1].max() / (np.percentile(d2, 99.9) + 1e-5)
    return max(a, b)


def encode(path, x, q=5.0, loop=False, tries=5):
    """Write Ogg Vorbis. Loops are exact before encoding, but the codec quantises the two file ends
    independently. So measure the join, bend the last/first 10 ms by the (tiny) error, vary the quality
    setting slightly, and keep the cleanest result."""
    x = np.atleast_2d(np.asarray(x, dtype=np.float64))
    assert np.isfinite(x).all(), path
    os.makedirs(os.path.dirname(path), exist_ok=True)

    def run(z, q):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(x.shape[0]),
                        "-i", "-", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
                        "-c:a", "libvorbis", "-q:a", f"{q:.2f}", path], input=z.T.astype("<f4").tobytes(), check=True)
        return decode(path)[0] if loop else None
    if not loop:
        run(x, q)
        return 0
    L = 480
    ramp = 0.5 - 0.5 * np.cos(np.pi * np.arange(1, L + 1) / L)
    best = None
    for k in range(tries):
        if k >= 5 and best[0] < 1.2:
            break
        qk, z = q - .05 * k, x.copy()
        for _ in range(4):
            y = run(z, qk)
            s = seam(y)
            if best is None or s < best[0]:
                best = (s, z.copy(), qk)
            if s < .9:
                return s
            err = (y[:, 0] - y[:, -1]) - (x[:, 0] - x[:, -1])
            z[:, -L:] += .5 * err[:, None] * ramp
            z[:, :L] -= .5 * err[:, None] * ramp[::-1]
    run(best[1], best[2])
    return best[0]


def decode(path):
    import json
    j = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-of", "json", path],
                                  capture_output=True, check=True).stdout)["streams"][0]
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, j["channels"]).T, int(j["sample_rate"])

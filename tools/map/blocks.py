#!/usr/bin/env python3
"""The form of the blocks that tools/map/bake.py writes, the trash patches, and the benchmark route.

City coordinates are metres east (x) and south (z) of the fixed point. City.bin holds one compressed block after
another, and city.json names them. A block is a dictionary in the binary form of Godot, so the game needs no parser."""
import json, os, struct, sys, zlib
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHUNK, NX, NZ = 128, 116, 100                       # the city is NX x NZ chunks around the fixed point
X0, Z0 = -NX // 2, -NZ // 2
NEAR, MARGIN = 480, 140                             # near ring until it unloads, and the length of a chunk diagonal
HEAVY, DENSE, MEDIUM, LIGHT = range(4)
PER_M2 = [.85, .50, .25, .05]
PATCH, FIELDS = 32, 4                               # a patch is 32 m wide and has 4 x 4 fields that sink
LAYOUT = 1                                          # raise it when trash gets other places, so that old saves do not clear the wrong pieces
LOOKS, PER_LOOK = 4, 40                             # neighborhoods, and patches for each

# ---- the route, also read by the game ------------------------------------------------------------------------
W = [1408, 1536]
ROUTE = [
    {"name": "walk", "seconds": 60, "speed": 4.3, "path": [[704, 1536], [704, 1920]]},
    {"name": "heap", "seconds": 30, "speed": 0, "path": [[640, 1728]], "do": "burst", "rate": 40, "reach": 30},
    {"name": "drive", "seconds": 120, "speed": 25, "path": [W, [-192, 1536], [-192, 1856], [1408, 1856]], "round": True},
    {"name": "turn", "seconds": 20, "speed": 25, "path": [[0, 1536], [250, 1536]]},
    {"name": "push", "seconds": 30, "speed": 8, "path": [[-192, 1792], [128, 1792]], "do": "push"},
    {"name": "resonator", "seconds": 30, "speed": 12, "path": [[256, 1728], [640, 1728]], "do": "burst", "rate": 600, "reach": 20},
    {"name": "long", "seconds": 480, "speed": 25, "path": [[-192, 1536], [-192, -1024], [-2496, -1024], [-2496, -3584], [-4992, -3584], [-4992, -5120]]},
    {"name": "jumps", "seconds": 30, "speed": 0, "path": [[704, 1600], [-4992, -4992], [5632, 2816], [4096, -3072]], "do": "jump"},
    {"name": "view", "seconds": 20, "speed": 0, "path": [[5632, 2816]], "do": "view"},
    {"name": "loops", "seconds": 600, "speed": 25, "path": [W, [-192, 1536], [-192, 1856], [1408, 1856]], "round": True},
]


# ---- the binary form of Godot values ---------------------------------------------------------------------------
def pad(b):
    return b + b"\0" * (-len(b) % 4)


def var(v):
    if isinstance(v, (bool, np.bool_)):
        return struct.pack("<II", 1, int(v))
    if isinstance(v, (int, np.integer)):
        return struct.pack("<Iq", 2 | 1 << 16, int(v))
    if isinstance(v, (float, np.floating)):
        return struct.pack("<Id", 3 | 1 << 16, float(v))
    if isinstance(v, str):
        b = v.encode()
        return struct.pack("<II", 4, len(b)) + pad(b)
    if isinstance(v, (bytes, bytearray)):
        return struct.pack("<II", 29, len(v)) + pad(bytes(v))
    if isinstance(v, np.ndarray):
        kind = {"u1": 29, "i4": 30, "f4": 32}[v.dtype.str[1:]]
        return struct.pack("<II", kind, v.size) + pad(v.tobytes())
    if isinstance(v, dict):
        return struct.pack("<II", 27, len(v)) + b"".join(var(k) + var(x) for k, x in v.items())
    if isinstance(v, (list, tuple)):
        return struct.pack("<II", 28, len(v)) + b"".join(var(x) for x in v)
    raise TypeError(type(v))


# ---- shapes ------------------------------------------------------------------------------------------------------
class Shape:
    """Quads with a normal, a color with the light share in alpha, and the texture code of kit.py."""

    def __init__(self):
        self.p, self.n, self.c, self.u = [], [], [], []

    def quads(self, p, n, c, u):
        p = np.asarray(p, "f4").reshape(-1, 4, 3)
        k = len(p)
        self.p.append(p)
        self.n.append(np.broadcast_to(np.asarray(n, "f4").reshape(-1, 1, 3), (k, 4, 3)))
        self.c.append(np.broadcast_to(np.asarray(c, "u1").reshape(-1, 1, 4), (k, 4, 4)))
        self.u.append(np.broadcast_to(np.asarray(u, "f4").reshape(-1, 1 if np.ndim(u) < 3 else 4, 2), (k, 4, 2)))

    def add(self, other, at, tint=None):
        for p, n, c, u in zip(other.p, other.n, other.c, other.u):
            self.p.append(p + np.asarray(at, "f4"))
            self.n.append(n)
            self.c.append(c if tint is None else np.concatenate([(c[..., :3] * tint).clip(0, 255).astype("u1"), c[..., 3:]], -1))
            self.u.append(u)

    def surface(self):
        p, n, c, u = (np.concatenate(a).reshape(-1, a[0].shape[-1]) for a in (self.p, self.n, self.c, self.u))
        quads = np.arange(0, len(p), 4)[:, None]
        return surface(p, n, c, u, (quads + [0, 1, 2, 0, 2, 3]).ravel())


def surface(p, n, c, u, index):
    """What RenderingServer.mesh_create_from_surfaces takes: places, then normals, then color and texture code."""
    n = n / np.abs(n).sum(1, keepdims=True)
    o = np.where(n[:, 2:] >= 0, n[:, :2], (1 - np.abs(n[:, 1::-1])) * np.where(n[:, :2] >= 0, 1, -1))
    attribute = np.zeros(len(p), [("c", "u1", 4), ("u", "<f4", 2)])
    attribute["c"], attribute["u"] = c, u
    low = p.min(0)
    return {"vertices": len(p), "v": p.astype("<f4").tobytes() + np.round((o * .5 + .5) * 65535).astype("<u2").tobytes(), "a": attribute.tobytes(),
        "indices": len(index), "i": np.asarray(index).astype("<u2" if len(p) <= 65536 else "<u4").tobytes(),
        "box": np.concatenate([low, p.max(0) - low]).astype("<f4")}


def code(layer, gloss=0.):
    return [(layer + .5) / 16, gloss * .49]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def seed(*n):
    return np.random.default_rng([20 + v if v >= 0 else 1_000_000 - v for v in n])


# ---- patches -------------------------------------------------------------------------------------------------------
def trash_types():
    out = []
    for f in ("small", "large"):
        for t in json.load(open(f"{ROOT}/game/data/trash_{f}.json")):
            if not {"slab", "wreck"} & t.keys():
                out.append({"id": t["id"], "tier": t["tier"], "dims": t["dims"]})
    return out


def basis(yaw, tilt, turn, size):
    cy, sy, ct, st = np.cos(yaw), np.sin(yaw), np.cos(tilt), np.sin(tilt)
    ca, sa = np.cos(turn), np.sin(turn)
    z = np.zeros_like(yaw)
    o = np.ones_like(yaw)
    m = lambda *v: np.stack(v, -1).reshape(-1, 3, 3)
    return m(cy, z, sy, z, o, z, -sy, z, cy) @ m(ca, -sa, z, sa, ca, z, z, z, o) @ m(ct, z, st, z, o, z, -st, z, ct) * size[:, None, None]


TIER_SHARE, TIER_TYPES = [.40, .32, .17, .09, .017, .003], [7, 6, 4, 4, 2, 1]


def patch(look, k, types):
    """Slots sorted by kind and quarter of the patch, so that one buffer serves many copies, and a carpet of 16 fields."""
    r = seed(4, look, k)
    kind = [HEAVY] * 14 + [DENSE] * 14 + [MEDIUM] * 8 + [LIGHT] * 4
    kind = kind[k]
    total = int(PER_M2[kind] * PATCH * PATCH)
    top = {HEAVY: 2.2, DENSE: 1.5, MEDIUM: .7, LIGHT: .1}[kind]
    hills = [(*r.uniform(6, 26, 2), r.uniform(3, 7), r.uniform(.4, 1)) for _ in range(5)]

    def pile(x, z):
        y = sum(h * np.exp(-((x - a) ** 2 + (z - b) ** 2) / 2 / s ** 2) for a, b, s, h in hills)
        edge = np.minimum(np.minimum(x, PATCH - x), np.minimum(z, PATCH - z))
        return (.12 + .88 * smooth(0, 7, edge) * np.minimum(y, 1.2)) * top

    of_look = seed(5, look)
    chosen = []
    for tier in range(1, 7):
        pool = [t for t, d in enumerate(types) if d["tier"] == tier]
        own = of_look.permutation(pool)[:max(TIER_TYPES[tier - 1], len(pool) // 2)]
        chosen.append(r.permutation(own)[:TIER_TYPES[tier - 1]])
    tier = r.choice(6, total, p=TIER_SHARE)
    t = np.array([chosen[q][r.integers(len(chosen[q]))] for q in tier])
    x, z = r.uniform(.3, PATCH - .3, (2, total))
    y = np.where(tier < 3, pile(x, z) - r.uniform(0, .1, total), pile(x, z) * r.uniform(.2, .6, total))
    b = basis(r.uniform(0, 6.283, total), np.where(tier < 4, r.normal(0, .35, total), 0), np.where(tier < 4, r.normal(0, .35, total), r.normal(0, .06, total)), r.uniform(.85, 1.15, total))
    quarter = (x >= 16).astype(int) + 2 * (z >= 16)
    order = np.lexsort((quarter, t, tier >= 4))                 # large wrecks last: the chunk draws them, out to the near ring
    t, x, y, z, b, quarter, tier = (v[order] for v in (t, x, y, z, b, quarter, tier))
    buffer = np.zeros((total, 16), "<f4")
    buffer[:, [0, 1, 2, 4, 5, 6, 8, 9, 10]] = b.reshape(-1, 9)
    buffer[:, 3], buffer[:, 7], buffer[:, 11] = x - 16, y, z - 16
    buffer[:, 12], buffer[:, 14] = r.uniform(-.2, .25, total), r.uniform(0, 3, total)
    small = int((tier < 4).sum())
    runs, at = [], 0
    while at < small:
        end = at
        while end < small and t[end] == t[at] and quarter[end] == quarter[at]:
            end += 1
        runs += [int(t[at]), int(quarter[at]), at, end - at]
        at = end
    bins = (np.floor(z / 4) * 8 + np.floor(x / 4)).astype(int)
    by_bin = np.argsort(bins, kind="stable")
    own = (z // 8 * 4 + x // 8).astype(int).clip(0, 15)
    # The carpet: 24 x 24 squares, each corner with the number of its field.
    s = Shape()
    g = np.arange(24) * PATCH / 24
    e = PATCH / 24
    gx, gz = (v.ravel() for v in np.meshgrid(g, g))
    corners = [np.stack([gx + a * e - 16, np.maximum(pile(gx + a * e, gz + c * e) - .12, .02), gz + c * e - 16], -1) for a, c in ((0, 0), (1, 0), (1, 1), (0, 1))]
    q = np.stack(corners, 1)
    n = np.cross(q[:, 2] - q[:, 0], q[:, 1] - q[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    field = (gz // (PATCH / FIELDS)) * FIELDS + gx // (PATCH / FIELDS)
    warm = np.array([[150, 120, 95], [120, 125, 135], [135, 130, 100], [110, 105, 110]][look])
    s.quads(q, n, (*warm, 255), np.stack([field, 0 * field + look], 1)[:, None].repeat(4, 1))
    return {"class": kind, "n": total, "small": small, "types": t.astype("<i4"), "buffer": buffer.ravel(), "runs": np.array(runs, "<i4"),
        "order": by_bin.astype("<i4"), "starts": np.searchsorted(bins[by_bin], np.arange(65)).astype("<i4"), "carpet": s.surface(), "pile": np.maximum(pile(*np.meshgrid(np.arange(33.), np.arange(33.))) - .12, .02).astype("<f4").ravel(),
        "per": np.bincount(own, minlength=16).astype("u1").tobytes(), "_field": own, "_xz": np.stack([x - 16, z - 16], 1)}


def wanted(parts):
    """The chunks that the route needs in its near ring."""
    out = set()
    for part in ROUTE:
        if parts and part["name"] not in parts:
            continue
        way = [np.array(p, float) for p in part["path"]]
        spots = way if part.get("do") == "jump" or len(way) == 1 else []
        if len(way) > 1 and part.get("do") != "jump":
            for a, b in zip(way, way[1:] + (way[:1] if part.get("round") else [])):
                spots += [a + (b - a) * t for t in np.linspace(0, 1, int(np.hypot(*(b - a)) // 48) + 2)]
        for x, z in spots:
            r = NEAR + MARGIN
            for i in range(int((x - r) // CHUNK), int((x + r) // CHUNK) + 1):
                for j in range(int((z - r) // CHUNK), int((z + r) // CHUNK) + 1):
                    gap = np.hypot(max(i * CHUNK - x, 0, x - (i + 1) * CHUNK), max(j * CHUNK - z, 0, z - (j + 1) * CHUNK))
                    if gap < NEAR + 40 and X0 <= i < X0 + NX and Z0 <= j < Z0 + NZ:
                        out.add((i, j))
    return sorted(out)


def write(out, jobs, work, limit, city=None, districts=()):
    """Runs the jobs, writes their blocks and the index, and stops if a chunk is too heavy. `city` is one more block, for the whole city."""
    from multiprocessing import get_context
    index = {"near": {}, "live": {}, "mid": {}, "far": {}, "patches": []}
    most = {"items": 0, "triangles": 0, "near_bytes": 0, "live_bytes": 0}
    counts = []
    with open(f"{out}/city.bin", "wb") as f, get_context("fork").Pool() as pool:
        def put(data, raw):
            f.write(data)
            return [f.tell() - len(data), len(data), raw]
        for p in PATCHES:
            raw = var({k: v for k, v in p.items() if k[0] != "_"})
            index["patches"].append(put(zlib.compress(raw, 6), len(raw)))
        for (kind, i, j), blocks, items, tris in pool.imap(work, jobs, 4):
            for name, data, raw in blocks:
                index[name][f"{i},{j}"] = put(data, raw)
                if name in ("near", "live"):
                    most[name + "_bytes"] = max(most[name + "_bytes"], len(data))
            if kind == "chunk":
                if isinstance(items, tuple):
                    items, tiers = items
                    for zone, heart, q, form, n in tiers:
                        site = districts[zone]["hearts"][heart]
                        site.setdefault("patches", []).append([i, j, q, form, n.tolist()])
                        districts[zone]["tiers"] = [int(a + b) for a, b in zip(districts[zone]["tiers"], n)]
                counts.append(items)
                most["items"], most["triangles"] = max(most["items"], items), max(most["triangles"], tris)
        if city:
            raw = var(city)
            index["city"] = put(zlib.compress(raw, 6), len(raw))
        size = f.tell()
    json.dump({"layout": LAYOUT, "types": TYPES, "route": ROUTE, "index": index, "districts": list(districts)}, open(f"{out}/city.json", "w"))
    print(f"BAKE chunks={len(counts)} mid={len(index['mid'])} far={len(index['far'])} patches={len(PATCHES)} items_mean={np.mean(counts):.0f} "
        + " ".join(f"{k}_max={v}" for k, v in most.items()) + f" size={size / 1e6:.0f}MB")
    over = [k for k in limit if most[k] > limit[k]]
    if over:
        sys.exit("One chunk is over the limit: " + ", ".join(f"{k} {most[k]} > {limit[k]}" for k in over))

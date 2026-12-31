#!/usr/bin/env python3
"""Bakes the gray city: simple shapes at the size and the counts that docs/design/continuous-portland.md plans.
It has no real geography. game/scripts/dev/gray_city.gd streams it, tools/gray-city runs both.

  bake_gray.py <out folder> [part,part]     with parts, only the chunks around those parts of the route

City coordinates are metres east (x) and south (z) of the fixed point. City.bin holds one compressed block after
another, and city.json names them. A block is a dictionary in the binary form of Godot, so the game needs no parser."""
import json, os, struct, sys, zlib
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHUNK, NX, NZ = 128, 116, 100                       # the city is NX x NZ chunks around the fixed point
X0, Z0 = -NX // 2, -NZ // 2
NEAR, MARGIN = 480, 140                             # near ring until it unloads, and the length of a chunk diagonal
HEAVY, DENSE, MEDIUM, LIGHT = range(4)
PER_M2 = [.85, .50, .25, .05]
PATCH, FIELDS = 32, 4                               # a patch is 32 m wide and has 4 x 4 fields that sink
LOOKS, PER_LOOK = 4, 40                             # neighborhoods, and patches for each
LIMIT = {"items": 14000, "triangles": 90000, "near_bytes": 1_200_000, "live_bytes": 120_000}
TOWN = (-448, 832, 1664, 2496)                      # downtown and the waterfront: heavy trash, tall houses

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


SIDES = [((1, 0), (0, 1)), ((0, 1), (-1, 0)), ((-1, 0), (0, -1)), ((0, -1), (1, 0))]     # outward, along
_houses = {}


def code(layer, gloss=0.):
    return [(layer + .5) / 16, gloss * .49]


def house(w, d, floors):
    """A house of the near ring: walls, a set-back pane and a frame for each window, a roof with an edge."""
    if (w, d, floors) in _houses:
        return _houses[w, d, floors]
    s, h = Shape(), floors * 3.2 + .6
    for (ox, oz), (ax, az) in SIDES:
        half, far = (d, w) if ox else (w, d)
        half, far = half / 2, far / 2
        at = lambda a, y, out: np.stack([ox * (far + out) + ax * a, np.broadcast_to(y, np.shape(a)), oz * (far + out) + az * a], -1)
        rect = lambda a0, a1, y0, y1, out: np.stack([at(a1, y0, out), at(a1, y1, out), at(a0, y1, out), at(a0, y0, out)], -2)
        one = lambda *v: [np.array([float(x)]) for x in v]
        s.quads(rect(*one(-half, half, -1, h), 0.), (ox, 0, oz), (200, 190, 180, 235), code(7 if floors > 2 else 10))
        s.quads(rect(*one(-half - .2, half + .2, h - .4, h), .2), (ox, 0, oz), (170, 165, 160, 250), code(5))
        n = max(1, int(half * 2 / 2.6))
        a, f = (x.ravel().astype(float) for x in np.meshgrid((np.arange(n) + .5) * half * 2 / n - half, np.arange(floors)))
        y = f * 3.2 + 1.0
        s.quads(rect(a - .55, a + .55, y, y + 1.5, .02), (ox, 0, oz), (70, 80, 90, 180), code(2, .9))
        for a0, a1, y0, y1 in ((-.7, -.55, -.1, 1.6), (.55, .7, -.1, 1.6), (-.55, .55, 1.5, 1.65), (-.65, .65, -.2, 0)):
            s.quads(rect(a + a0, a + a1, y + y0, y + y1, .1), (ox, 0, oz), (225, 220, 210, 255), code(0))
    w2, d2 = w / 2 + .2, d / 2 + .2
    s.quads([[[-w2, h, -d2], [w2, h, -d2], [w2, h, d2], [-w2, h, d2]]], (0, 1, 0), (110, 105, 100, 230), code(6))
    _houses[w, d, floors] = s
    return s


def block_shape(s, x, y, z, w, d, h, color, mark):
    """A house for the mid ring and the far city. The shader draws the windows from the place on the wall in metres."""
    for (ox, oz), (ax, az) in SIDES:
        half, far = (d / 2, w / 2) if ox else (w / 2, d / 2)
        q = [[x + ox * far + ax * a, y + b, z + oz * far + az * a] for a, b in ((half, -4), (half, h), (-half, h), (-half, -4))]
        s.quads([q], (ox, 0, oz), (*color, mark), np.array([[[1, 0], [1, h + 4], [1 + half * 2, h + 4], [1 + half * 2, 0]]], "f4"))
    w, d = w / 2, d / 2
    s.quads([[[x - w, y + h, z - d], [x + w, y + h, z - d], [x + w, y + h, z + d], [x - w, y + h, z + d]]], (0, 1, 0), (90, 86, 82, mark), (0, 0))


# ---- the city ----------------------------------------------------------------------------------------------------
def height(x, z):
    """A river, the West Hills, and Mount Tabor. Streets cross the river on dams, in place of bridges."""
    x, z = np.asarray(x, float), np.asarray(z, float)
    rough = np.sin(x * .004 + 1) * np.cos(z * .0031) * 6 + np.sin(x * .013) * np.sin(z * .011 + 2) * 1.2
    hills = 260 * smooth(-1700, -4200, x) * (.75 + .25 * np.sin(z * .0011)) * smooth(-3300, -1500, z)
    tabor = 150 * np.exp(-((x - 5632) ** 2 + (z - 2816) ** 2) / 2 / 520 ** 2)
    river = smooth(860, 885, x) * smooth(1135, 1110, x) * smooth(10, 16, np.abs((z + 160) % 320 - 160))
    flat = smooth(900, 1600, np.hypot(x - 600, z - 1700))
    return rough * flat + hills + tabor - 9 * river


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def seed(*n):
    return np.random.default_rng([20 + v if v >= 0 else 1_000_000 - v for v in n])


def trash_class(x, z):
    if TOWN[0] <= x < TOWN[2] and TOWN[1] <= z < TOWN[3]:
        return HEAVY
    if x < -2400 and z > -2600:
        return LIGHT
    r = seed(1, int(x // 256), int(z // 256)).random()
    return HEAVY if r < .12 else DENSE if r < .72 else MEDIUM if r < .96 else LIGHT


def houses(i, j):
    """[x, z, width, depth, floors, tint] from the corner of the chunk. Blocks of 48 m with streets of 16 m between them."""
    out, r = [], seed(2, i, j)
    ax, az = i * CHUNK, j * CHUNK
    town = TOWN[0] <= ax < TOWN[2] and TOWN[1] <= az < TOWN[3]
    light = trash_class(ax, az) == LIGHT
    for bx in (32, 96):
        for bz in (32, 96):
            if 830 < ax + bx < 1165 or (light and r.random() < .8):
                continue                                        # the river, and forest
            if town:
                for side in (-1, 1):
                    out.append([bx + side * 12.5, bz, 20, int(r.choice([30, 36, 42])), int(r.integers(3, 14)), r.uniform(.6, 1.1)])
            else:
                for k in range(6):
                    if r.random() < .93:
                        out.append([bx - 12 + 24 * (k % 2), bz - 15.5 + 15.5 * (k // 2), int(r.choice([10, 12, 14])), int(r.choice([8, 10])), int(r.integers(1, 4)),
                            r.uniform(.6, 1.1)])
    return out


def trees(i, j, homes):
    r = seed(3, i, j)
    ax, az = i * CHUNK, j * CHUNK
    n = 90 if trash_class(ax, az) == LIGHT else 22
    out = []
    for x, z in r.uniform(1, 127, (n, 2)):
        if n == 22:                                             # along the streets
            x = round(x / 64) * 64 + (6.5 if x % 64 < 32 else -6.5)
        if 0 < x < 128 and not 840 < ax + x < 1155 and all(abs(x - h[0]) > h[2] / 2 + 1 or abs(z - h[1]) > h[3] / 2 + 1 for h in homes):
            out.append([x, z, r.uniform(0, 6.28), r.uniform(.8, 1.3), int(r.integers(0, 2))])
    return out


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
        "order": by_bin.astype("<i4"), "starts": np.searchsorted(bins[by_bin], np.arange(65)).astype("<i4"), "carpet": s.surface(), "_xz": np.stack([x - 16, z - 16], 1)}


# ---- one chunk -----------------------------------------------------------------------------------------------------
def chunk(i, j, patches, types):
    ax, az = i * CHUNK, j * CHUNK
    homes, plants = houses(i, j), trees(i, j, houses(i, j))
    g = np.arange(CHUNK + 1.)
    gx, gz = np.meshgrid(g, g)
    ground = height(ax + gx, az + gz).astype("<f4")
    street = np.minimum(np.abs((gx[:128, :128] + .5 + 32) % 64 - 32), np.abs((gz[:128, :128] + .5 + 32) % 64 - 32))
    layer = np.where(street < 5.5, 6, np.where(street < 8, 5, 9)).astype("u1")
    shape, solids, tris = Shape(), [], 0
    for x, z, w, d, floors, tint in homes:
        y = float(height(ax + x, az + z))
        shape.add(house(w, d, floors), (x, y, z), tint)
        solids += [x, y + floors * 1.6, z, w, floors * 3.2 + 3, d]
    r = seed(6, i, j)
    cls = trash_class(ax, az)
    look = 0 if (ax + 7424) % 3072 < 1536 else 1
    look += 2 if (az + 6400) % 2048 < 1024 else 0
    own = [k for k in range(PER_LOOK) if patches[look * PER_LOOK + k]["class"] == cls]
    names, places, gone, wrecks, items = [], [], [], {}, 0
    for q in range(16):
        cx, cz = q % 4 * 32 + 16, q // 4 * 32 + 16
        name, turn = look * PER_LOOK + int(r.choice(own)), int(r.integers(0, 4))
        p = patches[name]
        c, s = round(np.cos(turn * np.pi / 2)), round(np.sin(turn * np.pi / 2))
        x, z = c * p["_xz"][:, 0] + s * p["_xz"][:, 1] + cx, -s * p["_xz"][:, 0] + c * p["_xz"][:, 1] + cz
        off = np.zeros(p["n"], bool)
        for hx, hz, w, d, *_ in homes:
            off |= (np.abs(x - hx) < w / 2 + .4) & (np.abs(z - hz) < d / 2 + .4)
        for tx, tz, *_ in plants:
            off |= np.hypot(x - tx, z - tz) < .8
        off |= (ax + x > 850) & (ax + x < 1145)                       # the river
        k = 12
        y = [float(height(ax + cx + a, az + cz + b)) for a, b in ((-k, 0), (k, 0), (0, -k), (0, k))]
        slope = [sum(y) / 4, (y[1] - y[0]) / 2 / k, (y[3] - y[2]) / 2 / k]
        names.append(name * 4 + turn)
        places += slope
        gone.append(np.packbits(off, bitorder="little").tobytes())
        items += int((~off).sum())
        for slot in range(p["small"], p["n"]):
            if off[slot]:
                continue
            b = p["buffer"].reshape(-1, 16)[slot].copy()
            m = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ b[[0, 1, 2, 4, 5, 6, 8, 9, 10]].reshape(3, 3)
            b[[0, 1, 2, 4, 5, 6, 8, 9, 10]] = m.ravel()
            b[3], b[11] = x[slot], z[slot]
            b[7] += slope[0] + slope[1] * (x[slot] - cx) + slope[2] * (z[slot] - cz)
            wrecks.setdefault(int(p["types"][slot]), []).append((q * 1024 + slot, b))
    near = {"ground": ground.astype("<f2").tobytes(), "layer": layer.tobytes(), "low": float(ground.min()), "high": float(ground.max()),
        "patches": np.array(names, "<i4"), "places": np.array(places, "<f4"), "gone": gone,
        "wrecks": [[t, np.array([v[0] for v in e], "<i4"), np.concatenate([v[1] for v in e]).astype("<f4")] for t, e in wrecks.items()], "trees": []}
    if homes:
        near["houses"] = shape.surface()
        tris = near["houses"]["indices"] // 3
    for kind in (0, 1):
        rows = [[np.cos(a) * s, 0, np.sin(a) * s, x, 0, s, 0, float(height(ax + x, az + z)) - .1, -np.sin(a) * s, 0, np.cos(a) * s, z] for x, z, a, s, v in plants if v == kind]
        near["trees"].append(np.array(rows, "<f4").ravel())
    live = {"ground": ground.ravel(), "solids": np.array(solids, "<f4")}
    return near, live, items, tris


def ground_quads(s, x0, z0, size, step, mark, color=(105, 98, 88), origin=(0, 0)):
    g = np.arange(0, size, step, float)
    gx, gz = (v.ravel() for v in np.meshgrid(g + x0, g + z0))
    q = np.stack([np.stack([gx + a, height(gx + a, gz + b), gz + b], -1) for a, b in ((0, 0), (step, 0), (step, step), (0, step))], 1)
    n = np.cross(q[:, 2] - q[:, 0], q[:, 1] - q[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    q[..., 0] -= origin[0]
    q[..., 2] -= origin[1]
    q[..., 1] -= .25 if step < 16 else 1.5
    s.quads(q, n, (*color, mark), (0, 0))


def tile(ti, tj, chunks, step, trees_too):
    """A tile of the mid ring (2 chunks wide) or of the far city (4). The alpha of the color holds the quarter, which the shader can hide."""
    s = Shape()
    half = chunks // 2
    ox, oz = ti * chunks * CHUNK, tj * chunks * CHUNK
    for a in range(chunks):
        for b in range(chunks):
            i, j = ti * chunks + a, tj * chunks + b
            if not (X0 <= i < X0 + NX and Z0 <= j < Z0 + NZ):
                continue
            mark = (a // half + b // half * 2) * 64 + 32
            x, z = a * CHUNK, b * CHUNK
            ground_quads(s, ox + x, oz + z, CHUNK, step, mark, [(112, 98, 80), (108, 98, 84), (100, 98, 80), (70, 84, 52)][trash_class(i * CHUNK, j * CHUNK)], (ox, oz))
            homes = houses(i, j)
            for hx, hz, w, d, floors, tint in homes:
                block_shape(s, x + hx, float(height(ox + x + hx, oz + z + hz)), z + hz, w, d, floors * 3.2 + .6, [int(v * tint) for v in (170, 155, 140)], mark)
            if trees_too:
                for tx, tz, turn, size, _ in trees(i, j, homes):
                    y, w, h = float(height(ox + x + tx, oz + z + tz)), 2.6 * size, 8 * size
                    for c, d in ((w, 0), (0, w)):
                        q = np.array([[-c, 2, -d], [-c, h, -d], [c, h, d], [c, 2, d]]) + (x + tx, y, z + tz)
                        s.quads([q, q[::-1]], (0, 1, 0), (62, 78, 44, mark), (0, 0))
    return s.surface()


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


def work(job):
    kind, i, j = job
    if kind == "chunk":
        near, live, items, tris = chunk(i, j, PATCHES, TYPES)
        a, b = var(near), var(live)
        return job, [("near", zlib.compress(a, 6), len(a)), ("live", zlib.compress(b, 6), len(b))], items, tris
    s = tile(i, j, 2, 8, True) if kind == "mid" else tile(i, j, 4, 32, False)
    a = var(s)
    return job, [(kind, zlib.compress(a, 6), len(a))], 0, s["indices"] // 3


def write(out, jobs, work, limit):
    """Runs the jobs, writes their blocks and the index, and stops if a chunk is too heavy."""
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
                counts.append(items)
                most["items"], most["triangles"] = max(most["items"], items), max(most["triangles"], tris)
        size = f.tell()
    json.dump({"types": TYPES, "route": ROUTE, "index": index}, open(f"{out}/city.json", "w"))
    print(f"GRAY chunks={len(counts)} mid={len(index['mid'])} far={len(index['far'])} patches={len(PATCHES)} items_mean={np.mean(counts):.0f} "
        + " ".join(f"{k}_max={v}" for k, v in most.items()) + f" size={size / 1e6:.0f}MB")
    over = [k for k in limit if most[k] > limit[k]]
    if over:
        sys.exit("One chunk is over the limit: " + ", ".join(f"{k} {most[k]} > {limit[k]}" for k in over))



def main():
    global PATCHES, TYPES
    out = sys.argv[1]
    parts = [p for p in (sys.argv[2] if len(sys.argv) > 2 else "").split(",") if p]
    os.makedirs(out, exist_ok=True)
    TYPES = trash_types()
    PATCHES = [patch(look, k, TYPES) for look in range(LOOKS) for k in range(PER_LOOK)]
    chunks = wanted(parts)
    jobs = [("chunk", i, j) for i, j in chunks]
    if parts:
        jobs += sorted({("mid", (i + a) // 2, (j + b) // 2) for i, j in chunks for a in range(-10, 11, 2) for b in range(-10, 11, 2)
            if X0 <= i + a < X0 + NX and Z0 <= j + b < Z0 + NZ})
    else:
        jobs += [("mid", i, j) for i in range(X0 // 2, (X0 + NX) // 2) for j in range(Z0 // 2, (Z0 + NZ) // 2)]
    jobs += [("far", i, j) for i in range(X0 // 4, (X0 + NX + 3) // 4) for j in range(Z0 // 4, (Z0 + NZ + 3) // 4)]
    write(out, jobs, work, LIMIT)

if __name__ == "__main__":
    main()

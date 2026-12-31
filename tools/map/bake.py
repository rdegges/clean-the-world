#!/usr/bin/env python3
"""Bakes Portland from the map data in map/portland: ground, river, streets, bridges, houses and trash patches, for each chunk.

  tools/run python3 tools/map/bake.py <out folder> [all | part,part]      full chunks everywhere, or only near the benchmark route or some of its parts

The blocks have the form of tools/bake_gray.py, and game/scripts/dev/gray_city.gd streams them. Shapes are plain: this is the street
plan and the right amount of everything, not art."""
import heapq, json, os, sys, zlib
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]
import portland as pdx
import bake_gray as gray
from bake_gray import CHUNK, NX, NZ, X0, Z0, HEAVY, DENSE, MEDIUM, LIGHT, Shape, code, seed, smooth, var

W, H = NX * CHUNK, NZ * CHUNK
BRICK, CONCRETE, ASPHALT, WOOD, DIRT, GRASS, SAND, PLASTER = 7, 5, 6, 8, 12, 13, 14, 15
CARS = {"motorway": 15, "trunk": 14, "primary": 14, "secondary": 12, "tertiary": 11, "residential": 9, "unclassified": 9, "living_street": 7, "busway": 8, "service": 4.5,
    "motorway_link": 7, "trunk_link": 7, "primary_link": 7, "secondary_link": 7, "tertiary_link": 7}
WALK = {"footway": 2.2, "path": 1.6, "cycleway": 3, "pedestrian": 6, "steps": 2.5, "track": 3}
MAIN = {"motorway", "trunk", "primary", "secondary", "tertiary"}
CLEAR = 5.2                        # metres that a bridge leaves under it for each layer
LIMIT = {"items": 14000, "triangles": 120000, "near_bytes": 2_500_000, "live_bytes": 200_000}
at_px = lambda p: [(float(a), float(b)) for a, b in np.asarray(p) + (W / 2, H / 2)]


def width(t):
    w = CARS.get(t["highway"], WALK.get(t["highway"], 3))
    try:
        lanes = float(t.get("lanes", 0))
    except ValueError:
        lanes = 0
    return max(w * .6, lanes * 3.5 + 1.5) if lanes and t["highway"] in CARS else w


def number(text):
    try:
        return float(str(text).split(";")[0].replace("m", "").strip())
    except ValueError:
        return 0.


# ---- the whole city as pictures with one pixel for each metre ----------------------------------------------------------
def paint():
    kind, water, built = (Image.new("L", (W, H), v) for v in (DIRT, 0, 0))
    wood = Image.new("L", (W // 4, H // 4), 0)
    dk, dw, db, dt = (ImageDraw.Draw(i) for i in (kind, water, built, wood))
    land = [x for x in pdx.load("land") if x[2]]
    use = lambda t: (GRASS if t.get("leisure") in ("park", "garden", "nature_reserve", "pitch", "golf_course", "playground", "dog_park") or t.get("landuse") in ("grass", "forest", "recreation_ground", "cemetery", "allotments")
        or t.get("natural") in ("wood", "scrub", "wetland", "grassland") else CONCRETE if t.get("landuse") in ("industrial", "commercial", "retail") else SAND if t.get("natural") == "sand" or t.get("landuse") == "railway" else None)
    closed = lambda r: len(r) > 3 and np.array_equal(r[0], r[-1])
    size = lambda rings: max(np.ptp(r[:, 0]) * np.ptp(r[:, 1]) for _, r in rings)
    for _, t, rings in sorted(land, key=lambda x: -size(x[2])):
        k = use(t)
        if k is not None:
            for side, r in rings:
                if closed(r) and side == "o":
                    dk.polygon(at_px(r), fill=k)
        if t.get("natural") == "wood" or t.get("landuse") == "forest":
            for side, r in rings:
                if closed(r):
                    dt.polygon([(a / 4, b / 4) for a, b in at_px(r)], fill=int(side == "o"))
    for _, t, rings in sorted(land, key=lambda x: -size(x[2])):
        if t.get("natural") == "water":
            for side, r in rings:
                if closed(r):
                    dw.polygon(at_px(r), fill=int(side == "o"))
    ground = lambda t: not t.get("bridge") and t.get("tunnel") in (None, "no")
    for _, t, rings in land:
        if t.get("railway") in ("rail", "light_rail", "tram") and ground(t):
            dk.line(at_px(rings[0][1]), fill=SAND, width=4, joint="curve")
    streets = [(t, r[0][1], width(t)) for _, t, r in pdx.load("streets") if ground(t) and t["highway"] in CARS | WALK]
    for t, p, w in streets:
        if t["highway"] in CARS and t["highway"] not in ("service", "motorway", "motorway_link"):
            dk.line(at_px(p), fill=CONCRETE, width=round(w + 6), joint="curve")
    for t, p, w in streets:
        if t["highway"] in WALK:
            dk.line(at_px(p), fill=CONCRETE, width=max(1, round(w)), joint="curve")
    main = Image.new("L", (W // 32, H // 32), 0)
    dm = ImageDraw.Draw(main)
    for t, p, w in streets:
        if t["highway"] in CARS:
            dk.line(at_px(p), fill=ASPHALT, width=round(w), joint="curve")
            if t["highway"] in MAIN:
                dm.line([(a / 32, b / 32) for a, b in at_px(p)], fill=2 if t["highway"] in ("motorway", "trunk") else 1)
    for _, t, rings in land:
        if t.get("railway") == "rail":
            dm.line([(a / 32, b / 32) for a, b in at_px(rings[0][1])], fill=2)
    for _, t, rings in pdx.load("buildings"):
        for side, r in rings:
            if len(r) > 3 and t["building"] != "roof":
                db.polygon(at_px(r), fill=int(side == "o"))
    return [np.asarray(i) for i in (kind, water, built, wood, main)]


def fine_height(x0, z0, w, h, step=1.):
    """Smooth heights from the values each 8 m."""
    gx, gz = np.meshgrid(x0 + np.arange(w) * step, z0 + np.arange(h) * step)
    return ndimage.map_coordinates(SMOOTH, [(gz + pdx.HALF_Z) / pdx.STEP, (gx + pdx.HALF_X) / pdx.STEP], order=3, prefilter=False, mode="nearest")


def crop(a, x0, z0, w, h, step=1, fill=0):
    """A piece of a picture. City coordinates, also over the edge."""
    i, j = int((x0 + W // 2) // step), int((z0 + H // 2) // step)
    out = np.full((h, w), fill, a.dtype)
    a0, b0, a1, b1 = max(0, -j), max(0, -i), min(h, a.shape[0] - j), min(w, a.shape[1] - i)
    if a1 > a0 and b1 > b0:
        out[a0:a1, b0:b1] = a[j + a0:j + a1, i + b0:i + b1]
    return out


def bed(x0, z0, w, h):
    """Ground with the beds of rivers and ponds, the water mask, and the level of the water."""
    m = 12
    y = fine_height(x0 - m, z0 - m, w + 2 * m, h + 2 * m)
    wet = crop(WATER, x0 - m, z0 - m, w + 2 * m, h + 2 * m) > 0
    level = -100.
    if wet.any():
        level = float(np.median(y[wet]))
        deep = ndimage.distance_transform_edt(wet)
        y = np.where(wet, np.minimum(y, level + .6) - np.minimum(deep * .45, 4), y)
        y = np.where(~wet & (y < level + .5) & (ndimage.distance_transform_edt(~wet) < m), level + .5, y)
    return y[m:-m, m:-m], wet[m:-m, m:-m], level


# ---- bridges -------------------------------------------------------------------------------------------------------------
def bridges():
    """Decks: [(points, heights, width)]. The ends stand on the ground, and between them a deck keeps clear of what is below."""
    on_ground, ways = set(), []
    key = lambda p: (round(p[0] * 10), round(p[1] * 10))
    rails = [(t, r[0][1], 5.) for _, t, r in pdx.load("land") if r and t.get("railway") in ("rail", "light_rail") and "bridge" in t]
    for t, p, w in [(t, r[0][1], width(t)) for _, t, r in pdx.load("streets") if t["highway"] in CARS] + rails:
        if t.get("bridge") and t.get("bridge") != "no":
            ways.append((t, p, w + 1.5))
        elif t.get("tunnel") in (None, "no"):
            on_ground.update(map(key, p))
    index, place, edges, layers = {}, [], [], []
    lines = []
    for t, p, w in ways:
        layer = max(1, int(number(t.get("layer", 1)) or 1))
        line = []
        for a, b in zip(p, p[1:]):
            n = max(1, int(np.hypot(*(b - a)) // 12))
            line += [a + (b - a) * k / n for k in range(n)]
        line.append(p[-1])
        ids = []
        for q in line:
            k = key(q)
            if k not in index:
                index[k] = len(place)
                place.append(q)
                layers.append(layer)
            layers[index[k]] = max(layers[index[k]], layer)
            ids.append(index[k])
        edges += list(zip(ids, ids[1:]))
        lines.append((ids, w))
    place, layers, edges = np.array(place), np.array(layers), np.array(edges)
    n = len(place)
    degree = np.bincount(edges.ravel(), minlength=n)
    fixed = np.array([k in on_ground for k in index]) | (degree == 1)
    ground = ndimage.map_coordinates(SMOOTH, [(place[:, 1] + pdx.HALF_Z) / pdx.STEP, (place[:, 0] + pdx.HALF_X) / pdx.STEP], order=3, prefilter=False, mode="nearest")
    px = np.clip((place + (W / 2, H / 2)).astype(int), 0, (W - 1, H - 1))
    wet = WATER[px[:, 1], px[:, 0]] > 0
    long = np.hypot(*(place[edges[:, 0]] - place[edges[:, 1]]).T).clip(.1)
    near = [[] for _ in range(n)]
    for (a, b), d in zip(edges, long):
        near[a].append((b, d))
        near[b].append((a, d))
    far = np.where(fixed, 0, 1e9)
    foot = ground.copy()
    heap = [(0., int(i)) for i in np.flatnonzero(fixed)]
    while heap:
        d, i = heapq.heappop(heap)
        if d > far[i]:
            continue
        for j, e in near[i]:
            if d + e < far[j]:
                far[j], foot[j] = d + e, foot[i]
                heapq.heappush(heap, (d + e, j))
    least = np.minimum(np.where(wet, ground + 14, ground + CLEAR * layers), foot + far * .07)
    y = np.maximum(ground, least)
    a, b, w = edges[:, 0], edges[:, 1], 1 / long
    total = np.bincount(a, w, n) + np.bincount(b, w, n)
    for _ in range(6000):
        mean = (np.bincount(a, w * y[b], n) + np.bincount(b, w * y[a], n)) / total
        y = np.where(fixed, ground, np.maximum(mean, least))
    return [(place[ids], y[ids], w) for ids, w in lines]


def deck_shape(p, y, w, x0, z0, small):
    """Road, sides, railing and pillars. The small form is for the mid ring and the far city."""
    s = Shape()
    d = np.gradient(p, axis=0)
    d /= np.hypot(*d.T)[:, None].clip(1e-6)
    side = np.stack([-d[:, 1], d[:, 0]], 1) * w / 2
    at = lambda q, h: np.stack([q[:, 0] - x0, h, q[:, 1] - z0], 1)
    l, r = p - side, p + side
    strip = lambda a, b: np.stack([a[:-1], a[1:], b[1:], b[:-1]], 1)
    parts = [(strip(at(l, y + .12), at(r, y + .12)), (0, 1, 0), (105, 105, 108, 255), ASPHALT)]
    parts.append((strip(at(r, y - 1.1), at(l, y - 1.1)), (0, -1, 0), (120, 120, 118, 160), CONCRETE))
    top = .95 if not small else .12
    n = np.concatenate([side, side[-1:]])[:-1] / (w / 2)
    n3 = np.stack([n[:, 0], np.zeros(len(n)), n[:, 1]], 1)[:-1]
    parts.append((strip(at(r, y + top), at(r, y - 1.1)), n3, (165, 160, 150, 235), CONCRETE))
    parts.append((strip(at(l, y - 1.1), at(l, y + top)), -n3, (165, 160, 150, 235), CONCRETE))
    if not small:
        parts.append((strip(at(r - n * .3, y), at(r - n * .3, y + top)), -n3, (165, 160, 150, 235), CONCRETE))
        parts.append((strip(at(l + n * .3, y + top), at(l + n * .3, y)), n3, (165, 160, 150, 235), CONCRETE))
        parts.append((strip(at(r - n * .3, y + top), at(r, y + top)), (0, 1, 0), (165, 160, 150, 255), CONCRETE))
        parts.append((strip(at(l, y + top), at(l + n * .3, y + top)), (0, 1, 0), (165, 160, 150, 255), CONCRETE))
    for q, normal, color, layer in parts:
        # A quad turns the right way if its winding fits its normal.
        nn = np.broadcast_to(np.asarray(normal, float), (len(q), 3))
        turn = (np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]) * nn).sum(1) > 0
        q = np.where(turn[:, None, None], q[:, ::-1], q)
        s.quads(q, nn, color, code(layer) if not small else (0, 0))
    run = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    for k in np.flatnonzero(np.diff(run // 30) > 0):
        g = float(pdx.height(*p[k]))
        if y[k] - g > 3:
            for x, z, nx, nz in ((1, 0, 0, 1), (-1, 0, 0, 1), (0, 1, 1, 0), (0, -1, 1, 0)):
                e = .9
                c = np.array([p[k][0] - x0, 0, p[k][1] - z0])
                q = np.array([[x * e + nx * e * a, h, z * e + nz * e * a] for a, h in ((-1, g - 5), (-1, y[k] - 1), (1, y[k] - 1), (1, g - 5))]) + c
                if np.cross(q[1] - q[0], q[2] - q[0]) @ (x, 0, z) > 0:
                    q = q[::-1]
                s.quads([q], (x, 0, z), (150, 146, 138, 220), code(CONCRETE) if not small else (0, 0))
    return s


# ---- houses ----------------------------------------------------------------------------------------------------------------
def triangles(p):
    """Cuts a polygon (without its closing point, seen from above with x east and z south) into triangles by its ears."""
    left, out = list(range(len(p))), []
    cross = lambda a, b, c: (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    while len(left) > 3:
        for k in range(len(left)):
            i, j, l = left[k - 1], left[k], left[(k + 1) % len(left)]
            a, b, c = p[i], p[j], p[l]
            if cross(a, b, c) <= 1e-9:
                continue
            if any(cross(a, b, p[m]) >= 0 and cross(b, c, p[m]) >= 0 and cross(c, a, p[m]) >= 0 for m in left if m not in (i, j, l)):
                continue
            out.append((i, j, l))
            left.pop(k)
            break
        else:
            break
    if len(left) >= 3:
        out += [(left[0], left[k], left[k + 1]) for k in range(1, len(left) - 1)]
    return out


SMALL = {"garage", "garages", "shed", "carport", "hut", "kiosk", "toilets"}
HOME = {"detached", "house", "semidetached_house", "bungalow", "residential", "terrace"}
WORK = {"industrial", "warehouse", "storage_tank", "hangar", "storage", "parking", "service"}
PAINT = [(214, 205, 188), (176, 190, 196), (190, 180, 150), (160, 172, 150), (200, 170, 150), (225, 222, 214), (150, 150, 158), (186, 150, 130)]


def building(i, t, ring):
    """What the shapes need: [corners, floors, height, wall, tint, gable]. Corners go clockwise when you look at the map."""
    p = ring[:-1] if np.array_equal(ring[0], ring[-1]) else ring
    if len(p) < 3:
        return None
    area = np.sum(p[:, 0] * np.roll(p[:, 1], -1) - np.roll(p[:, 0], -1) * p[:, 1]) / 2
    if abs(area) < 6:
        return None
    if area < 0:
        p, area = p[::-1], -area
    kind = t["building"]
    floors = number(t.get("building:levels", 0))
    h = number(t.get("height", 0))
    if not h:
        h = floors * 3.2 + .6 if floors else 2.7 if kind in SMALL else 6. if kind in HOME else 8. if kind in WORK else 4.2 if area < 150 else 7.
    r = seed(7, int(i[1:]) % 1_000_000_007)
    gable = kind in HOME and len(p) == 4 and area < 400 or kind in HOME and area < 260 and len(p) <= 8
    if gable:
        h = max(2.8, h - 2.2)
    h = min(h, 170.)
    wall = WOOD if kind in HOME | SMALL else CONCRETE if kind in WORK or h > 45 else [BRICK, BRICK, PLASTER, CONCRETE][r.integers(4)]
    color = np.array(PAINT[r.integers(len(PAINT))]) if wall in (WOOD, PLASTER) else np.array([190, 178, 168]) * r.uniform(.75, 1.1)
    return p, max(1, round((h - .4) / 3.2)) if kind not in SMALL | {"storage_tank"} else 0, h, wall, color.clip(0, 255), gable and len(p) == 4


def add_house(s, b, x0, z0, mark):
    """mark is None for the near ring, or the alpha of the quarter for the merged forms."""
    p, floors, h, wall, color, gable = b
    g = pdx.height(p[:, 0], p[:, 1])
    low, base = float(g.min()) - 1.5, float(g.max())
    top = base + h
    q = p - (x0, z0)
    e = np.roll(q, -1, 0) - q
    long = np.hypot(*e.T).clip(.01)
    n = np.stack([e[:, 1], -e[:, 0]], 1) / long[:, None]
    n3 = np.stack([n[:, 0], 0 * long, n[:, 1]], 1)
    end = q + e
    at = lambda a, y: np.stack([a[:, 0], np.broadcast_to(y, len(a)), a[:, 1]], 1)
    walls = np.stack([at(end, low), at(end, top), at(q, top), at(q, low)], 1)
    near = mark is None
    if near:
        s.quads(walls, n3, (*color, 235), code(wall))
    else:
        u = np.stack([np.stack([1 + long, 0 * long], 1), np.stack([1 + long, 0 * long + top - low], 1), np.stack([1 + 0 * long, 0 * long + top - low], 1), np.stack([1 + 0 * long, 0 * long], 1)], 1)
        s.quads(walls, n3, (*color, mark), u if floors else (0, 0))
    roof = (*(color * .3 + (55, 52, 50)), 240 if near else mark)
    skin = code(ASPHALT) if near else (0, 0)
    if gable:
        k = 0 if long[0] >= long[1] else 1
        a, b_, c, d = (q[(k + m) % 4] for m in range(4))
        over = .4
        along = (b_ - a) / max(np.hypot(*(b_ - a)), .01) * over
        m0, m1 = (a + d) / 2 - along, (b_ + c) / 2 + along
        rise = min(3.5, float(np.hypot(*(d - a))) * .33)
        v = lambda w, y: [w[0], y, w[1]]
        for lo0, lo1 in ((a - along, b_ + along), (c + along, d - along)):
            hi0, hi1 = (m0, m1) if np.hypot(*(lo0 - m0)) < np.hypot(*(lo0 - m1)) else (m1, m0)
            f = np.array([v(lo0, top - .1), v(hi0, top + rise), v(hi1, top + rise), v(lo1, top - .1)])
            nn = np.cross(f[2] - f[0], f[1] - f[0])
            if nn[1] < 0:
                f, nn = f[::-1], -nn
            s.quads([f], nn / np.linalg.norm(nn), roof, skin)
            s.quads([f[::-1] - (0, .12, 0)], -nn / np.linalg.norm(nn), roof, skin)
        for (u0, u1), m, out in (((d, a), (a + d) / 2, -along), ((b_, c), (b_ + c) / 2, along)):
            f = np.array([v(u0, top), v(m, top + rise), v(m, top + rise), v(u1, top)])
            nn = np.array([out[0], 0, out[1]]) / over
            if np.cross(f[1] - f[0], f[3] - f[0]) @ nn > 0:
                f = f[::-1]
            s.quads([f], nn, (*color, 235 if near else mark), code(wall) if near else (0, 0))
    else:
        for i, j, l in triangles(q):
            f = np.array([[q[m][0], top, q[m][1]] for m in (i, j, l, l)])
            s.quads([f], (0, 1, 0), roof, skin)
    if not near or not floors:
        return
    step = 3.0
    for k in np.flatnonzero(long > 2.4):
        count = int(long[k] / step)
        if not count:
            continue
        shown = min(floors, max(1, int((h - .3) / 3.2)))
        a, f = (v.ravel().astype(float) for v in np.meshgrid((np.arange(count) + .5) * long[k] / count, np.arange(shown)))
        y = base + f * 3.2 + .9
        d, o = e[k] / long[k], n[k]
        pt = lambda a, y, out: np.stack([q[k][0] + d[0] * a + o[0] * out, y, q[k][1] + d[1] * a + o[1] * out], -1)
        rect = lambda a0, a1, y0, y1, out: np.stack([pt(a1, y0, out), pt(a1, y1, out), pt(a0, y1, out), pt(a0, y0, out)], 1)
        s.quads(rect(a - .55, a + .55, y, y + 1.45, .02), n3[k], (70, 80, 90, 180), code(2, .9))
        low4 = f < 5
        a, y = a[low4], y[low4]
        for a0, a1, y0, y1 in ((-.7, -.55, -.1, 1.55), (.55, .7, -.1, 1.55), (-.55, .55, 1.45, 1.6), (-.65, .65, -.2, 0)):
            s.quads(rect(a + a0, a + a1, y + y0, y + y1, .08), n3[k], (225, 220, 210, 255), code(0))


# ---- blocks ------------------------------------------------------------------------------------------------------------------
CENTER = (450, 1750)


def trash_class(x, z):
    """For a cell of 32 m, from its corner. See the densities in docs/design/continuous-portland.md."""
    cx, cz = x + 16, z + 16
    if crop(TREES, x, z, 8, 8, 4).mean() > .5:
        return LIGHT
    main = crop(BUSY, x, z, 1, 1, 32)[0, 0]
    r = seed(8, int(x // 32), int(z // 32)).random()
    if np.hypot(cx - CENTER[0], cz - CENTER[1]) < 1500 or main == 2:
        return HEAVY
    k = crop(KIND, x, z, 32, 32)
    if (k == GRASS).mean() > .5:
        return MEDIUM if x > -1500 else LIGHT
    if (k == CONCRETE).mean() > .5:
        return HEAVY if r < .35 else DENSE
    if x < -2000 and z > -1500:
        return MEDIUM if r < .6 else LIGHT
    return DENSE if main == 1 or r < .55 else MEDIUM


def look_of(x, z):
    if np.hypot(x - CENTER[0], z - CENTER[1]) < 1700:
        return 0
    if (crop(KIND, x // 512 * 512, z // 512 * 512, 512, 512) == CONCRETE).mean() > .45:
        return 1
    return 2 if x > 0 or z < -2500 else 3


def trees(i, j, off):
    r = seed(3, i, j)
    x0, z0 = i * CHUNK, j * CHUNK
    kind, wood = crop(KIND, x0, z0, CHUNK, CHUNK), crop(TREES, x0, z0, 32, 32, 4)
    deck = crop(SHADE, x0, z0, 64, 64, 2)
    out = []
    for x, z in r.uniform(1, 127, (150, 2)):
        a, b = int(x), int(z)
        if deck[b // 2, a // 2]:
            continue
        chance = .75 if wood[b // 4, a // 4] else .10 if kind[b, a] == GRASS else .17 if kind[b, a] == DIRT else 0
        if r.random() < chance and not off[max(0, b - 2):b + 3, max(0, a - 2):a + 3].any():
            out.append([x, z, r.uniform(0, 6.28), r.uniform(.8, 1.35), int(r.random() < (.75 if x0 < -1000 else .3))])
    return out


def chunk(i, j):
    x0, z0 = i * CHUNK, j * CHUNK
    ground, wet, level = bed(x0, z0, CHUNK + 1, CHUNK + 1)
    ground = ground.astype("<f4")
    kind = crop(KIND, x0, z0, CHUNK, CHUNK).copy()
    kind[wet[:128, :128]] = SAND
    off = (crop(BUILT, x0, z0, CHUNK, CHUNK) > 0) | wet[:128, :128]
    shape, walls = Shape(), Shape()
    for n in HOUSES.get((i, j), []):
        add_house(shape, n, x0, z0, None)
        add_house(walls, n, x0, z0, 0)
    for n in DECKS.get((i, j), []):
        shape.add(deck_shape(*n, x0, z0, False), (0, 0, 0))
        walls.add(deck_shape(*n, x0, z0, True), (0, 0, 0))
    plants = trees(i, j, off)
    hy = lambda x, z: float(ground[min(128, int(z + .5)), min(128, int(x + .5))])
    names, places, gone, wrecks, items = [], [], [], {}, 0
    for q in range(16):
        a, b = q % 4 * 32, q // 4 * 32
        cx, cz = a + 16, b + 16
        r = seed(6, i * 4 + q % 4, j * 4 + q // 4)
        cls, look = trash_class(x0 + a, z0 + b), look_of(x0 + cx, z0 + cz)
        own = [k for k in range(gray.PER_LOOK) if gray.PATCHES[look * gray.PER_LOOK + k]["class"] == cls]
        name, turn = look * gray.PER_LOOK + int(r.choice(own)), int(r.integers(0, 4))
        p = gray.PATCHES[name]
        c, s = [(1, 0), (0, 1), (-1, 0), (0, -1)][turn]
        x, z = c * p["_xz"][:, 0] + s * p["_xz"][:, 1] + cx, -s * p["_xz"][:, 0] + c * p["_xz"][:, 1] + cz
        hide = off[z.astype(int).clip(0, 127), x.astype(int).clip(0, 127)].copy()
        for tx, tz, *_ in plants:
            hide |= np.hypot(x - tx, z - tz) < .8
        g = ground[b:b + 33, a:a + 33]
        u = np.arange(33) - 16.
        sx, sz = float((g * u).sum() / (u * u).sum() / 33), float((g.T * u).sum() / (u * u).sum() / 33)
        slope = [float(g.mean()), sx, sz]
        names.append(name * 4 + turn)
        places += slope
        gone.append(np.packbits(hide, bitorder="little").tobytes())
        items += int((~hide).sum())
        for slot in range(p["small"], p["n"]):
            if hide[slot]:
                continue
            w = p["buffer"].reshape(-1, 16)[slot].copy()
            m = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ w[[0, 1, 2, 4, 5, 6, 8, 9, 10]].reshape(3, 3)
            w[[0, 1, 2, 4, 5, 6, 8, 9, 10]] = m.ravel()
            w[3], w[11] = x[slot], z[slot]
            w[7] += hy(x[slot], z[slot])
            wrecks.setdefault(int(p["types"][slot]), []).append((q * 1024 + slot, w))
    near = {"ground": ground.astype("<f2").tobytes(), "layer": kind.tobytes(), "low": float(ground.min()), "high": float(ground.max()),
        "patches": np.array(names, "<i4"), "places": np.array(places, "<f4"), "gone": gone,
        "wrecks": [[t, np.array([v[0] for v in e], "<i4"), np.concatenate([v[1] for v in e]).astype("<f4")] for t, e in wrecks.items()], "trees": []}
    tris = 0
    if shape.p:
        near["houses"] = shape.surface()
        tris = near["houses"]["indices"] // 3
    if wet.any():
        zz, xx = np.nonzero(wet)
        near["water"] = np.array([level, xx.min() - 1, zz.min() - 1, xx.max() + 1, zz.max() + 1], "<f4").clip(-1000, 1000)
    for k in (0, 1):
        rows = [[np.cos(a) * s, 0, np.sin(a) * s, x, 0, s, 0, hy(x, z) - .1, -np.sin(a) * s, 0, np.cos(a) * s, z] for x, z, a, s, v in plants if v == k]
        near["trees"].append(np.array(rows, "<f4").ravel())
    faces = np.concatenate([q.reshape(-1, 4, 3)[:, [0, 1, 2, 0, 2, 3]].reshape(-1, 3) for q in walls.p]) if walls.p else np.zeros((0, 3))
    live = {"ground": ground.ravel(), "solids": np.zeros(0, "<f4"), "faces": faces.astype("<f4").ravel()}
    return near, live, items, tris


COLOR = np.zeros((16, 3))
for _k, _c in {CONCRETE: (118, 114, 108), ASPHALT: (74, 74, 78), DIRT: (108, 94, 74), GRASS: (74, 86, 52), SAND: (112, 104, 92)}.items():
    COLOR[_k] = _c


def tile(ti, tj, chunks, step, close):
    s = Shape()
    half = chunks // 2
    ox, oz = ti * chunks * CHUNK, tj * chunks * CHUNK
    for a in range(chunks):
        for b in range(chunks):
            i, j = ti * chunks + a, tj * chunks + b
            if not (X0 <= i < X0 + NX and Z0 <= j < Z0 + NZ):
                continue
            mark = (a // half + b // half * 2) * 64 + 32
            x0, z0 = i * CHUNK, j * CHUNK
            n = CHUNK // step
            y = fine_height(x0, z0, n + 1, n + 1, step)
            wet = crop(WATER, x0, z0, CHUNK, CHUNK)[step // 2::step, step // 2::step] > 0
            color = COLOR[crop(KIND, x0, z0, CHUNK, CHUNK)[step // 2::step, step // 2::step]]
            wood = crop(TREES, x0, z0, 32, 32, 4)[step // 8::step // 4, step // 8::step // 4]
            color = np.where(wood[..., None] > 0, (48, 60, 36), color)
            color = np.where(wet[..., None], (58, 74, 78), color).reshape(-1, 3)
            g = np.arange(n + 1) * step
            gx, gz = np.meshgrid(g + x0 - ox, g + z0 - oz)
            sink = np.where(wet, 0, .3 if step < 16 else 1.5)
            v = np.stack([gx, y, gz], -1)
            q = np.stack([v[:-1, :-1], v[:-1, 1:], v[1:, 1:], v[1:, :-1]], 2).reshape(-1, 4, 3)
            q[:, :, 1] -= sink.reshape(-1, 1)
            nn = np.cross(q[:, 2] - q[:, 0], q[:, 1] - q[:, 0])
            nn /= np.linalg.norm(nn, axis=1, keepdims=True)
            s.quads(q, nn, np.concatenate([color, np.full((len(q), 1), mark)], 1), (0, 0))
            for h in HOUSES.get((i, j), []):
                if close or h[2] > 9 or np.prod(np.ptp(h[0], axis=0)) > 500:
                    add_house(s, h, ox, oz, mark)
            for d in DECKS.get((i, j), []):
                e = deck_shape(*d, ox, oz, True)
                for p_, n_, c_, u_ in zip(e.p, e.n, e.c, e.u):
                    s.quads(p_, n_[:, 0], np.concatenate([c_[:, 0, :3], np.full((len(c_), 1), mark)], 1), (0, 0))
            if close:
                off = crop(BUILT, x0, z0, CHUNK, CHUNK) > 0
                for tx, tz, _, size, _ in trees(i, j, off | (crop(WATER, x0, z0, CHUNK, CHUNK) > 0)):
                    yy, w, h = float(pdx.height(x0 + tx, z0 + tz)), 2.6 * size, 8 * size
                    for c, d in ((w, 0), (0, w)):
                        q = np.array([[-c, 2, -d], [-c, h, -d], [c, h, d], [c, 2, d]]) + (x0 + tx - ox, yy, z0 + tz - oz)
                        s.quads([q, q[::-1]], (0, 1, 0), (62, 78, 44, mark), (0, 0))
    return s.surface()


# ---- the route ----------------------------------------------------------------------------------------------------------------
def graph():
    near, place = {}, {}
    for _, t, r in pdx.load("streets"):
        if t["highway"] not in CARS or t["highway"] in ("service", "busway") or t.get("tunnel") not in (None, "no"):
            continue
        p = r[0][1]
        k = [(round(a * 10), round(b * 10)) for a, b in p]
        for a, b, u, v in zip(k, k[1:], p, p[1:]):
            d = float(np.hypot(*(v - u))) * (1 if t["highway"] in MAIN else 1.3)
            near.setdefault(a, []).append((b, d))
            near.setdefault(b, []).append((a, d))
            place[a], place[b] = u, v
    return near, place


def drive(net, stops):
    near, place = net
    keys = list(place)
    xy = np.array([place[k] for k in keys])
    node = [keys[int(np.argmin(np.hypot(*(xy - s).T)))] for s in stops]
    out = []
    for a, b in zip(node, node[1:]):
        best, back, heap = {a: 0.}, {}, [(0., a)]
        while heap:
            d, k = heapq.heappop(heap)
            if k == b:
                break
            if d > best[k]:
                continue
            for n, e in near[k]:
                if d + e < best.get(n, 1e18):
                    best[n], back[n] = d + e, k
                    heapq.heappush(heap, (d + e, n))
        way = [b]
        while way[-1] != a:
            way.append(back[way[-1]])
        out += [[round(float(v), 1) for v in place[k]] for k in way[::-1]][bool(out):]
    return out


def make_route():
    net = graph()
    loop = drive(net, [(1500, 1495), (200, 1560), (-150, 2300), (450, 2500), (1300, 2480), (1500, 1495)])
    down = drive(net, [(560, 1600), (300, 2300)])
    return [
        {"name": "walk", "seconds": 60, "speed": 4.3, "path": down},
        {"name": "heap", "seconds": 30, "speed": 0, "path": [down[len(down) // 2]], "do": "burst", "rate": 40, "reach": 30},
        {"name": "drive", "seconds": 180, "speed": 25, "path": loop[:-1], "round": True},
        {"name": "turn", "seconds": 20, "speed": 25, "path": drive(net, [(0, 1700), (250, 1900)])},
        {"name": "push", "seconds": 30, "speed": 8, "path": drive(net, [(1450, 1700), (1450, 2100)]), "do": "push"},
        {"name": "resonator", "seconds": 30, "speed": 12, "path": drive(net, [(100, 1800), (400, 2200)]), "do": "burst", "rate": 600, "reach": 20},
        {"name": "long", "seconds": 480, "speed": 25, "path": drive(net, [(200, 1560), (600, -200), (-6200, -5700)])},
        {"name": "jumps", "seconds": 30, "speed": 0, "path": [loop[0], drive(net, [(-6100, -5800), (-6000, -5700)])[0], drive(net, [(6200, 2700), (6300, 2800)])[0], drive(net, [(-3000, 2500), (-2900, 2600)])[0]], "do": "jump"},
        {"name": "view", "seconds": 20, "speed": 0, "path": [[6350, 2900]], "do": "view"},
        {"name": "loops", "seconds": 600, "speed": 25, "path": loop[:-1], "round": True},
    ]


def work(job):
    what, i, j = job
    if what == "chunk":
        near, live, items, tris = chunk(i, j)
        a, b = var(near), var(live)
        return job, [("near", zlib.compress(a, 6), len(a)), ("live", zlib.compress(b, 6), len(b))], items, tris
    s = tile(i, j, 2, 8, True) if what == "mid" else tile(i, j, 4, 32, False)
    a = var(s)
    return job, [(what, zlib.compress(a, 6), len(a))], 0, s["indices"] // 3


def main():
    global SMOOTH, KIND, WATER, BUILT, TREES, BUSY, HOUSES, DECKS, SHADE
    from multiprocessing import get_context
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    SMOOTH = ndimage.spline_filter(pdx._heights(), order=3)
    KIND, WATER, BUILT, TREES, BUSY = paint()
    HOUSES, DECKS = {}, {}
    for i, t, rings in pdx.load("buildings"):
        for side, r in rings:
            b = building(i, t, r) if side == "o" and t["building"] != "roof" else None
            if b:
                m = b[0].mean(0)
                HOUSES.setdefault((int(m[0] // CHUNK), int(m[1] // CHUNK)), []).append(b)
    shade = Image.new("L", (W // 2, H // 2), 0)      # below a deck, where no tree fits
    for p, y, w in bridges():       # in pieces that stay near their chunk
        ImageDraw.Draw(shade).line([(a / 2, b / 2) for a, b in at_px(p)], fill=1, width=round(w / 2 + 4), joint="curve")
        for a in range(0, len(p) - 1, 5):
            q = slice(a, min(a + 6, len(p)))
            m = p[q].mean(0)
            DECKS.setdefault((int(m[0] // CHUNK), int(m[1] // CHUNK)), []).append((p[q], y[q], w))
    SHADE = np.asarray(shade)
    types = gray.TYPES = gray.trash_types()
    gray.PATCHES = [gray.patch(look, k, types) for look in range(gray.LOOKS) for k in range(gray.PER_LOOK)]
    gray.ROUTE = make_route()
    chunks = [(i, j) for i in range(X0, X0 + NX) for j in range(Z0, Z0 + NZ)] if "all" in sys.argv else gray.wanted([p for p in " ".join(sys.argv[2:]).split(",") if p])
    jobs = [("chunk", *c) for c in chunks]
    jobs += [("mid", i, j) for i in range(X0 // 2, (X0 + NX) // 2) for j in range(Z0 // 2, (Z0 + NZ) // 2)]
    jobs += [("far", i, j) for i in range(X0 // 4, (X0 + NX + 3) // 4) for j in range(Z0 // 4, (Z0 + NZ + 3) // 4)]
    gray.write(out, jobs, work, LIMIT)


if __name__ == "__main__":
    main()

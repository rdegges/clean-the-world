#!/usr/bin/env python3
"""Bakes Portland from the map data in map/portland: ground, river, streets, bridges, houses and trash patches, for each chunk.

  tools/run python3 tools/map/bake.py <out folder> [all | part,part]      full chunks everywhere, or only near the benchmark route or some of its parts

The blocks have the form of tools/map/blocks.py, and game/scripts/world/metro/city_stream.gd streams them. Shapes are plain: this is the street
plan and the right amount of everything, not art."""
import heapq, json, os, sys, zlib
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, sparse
from scipy.sparse import csgraph
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import portland as pdx
import blocks
from blocks import CHUNK, NX, NZ, X0, Z0, HEAVY, DENSE, MEDIUM, LIGHT, Shape, code, seed, smooth, var

W, H = NX * CHUNK, NZ * CHUNK
BRICK, CONCRETE, ASPHALT, WOOD, DIRT, GRASS, SAND, PLASTER = 7, 5, 6, 8, 12, 13, 14, 15
CARS = {"motorway": 15, "trunk": 14, "primary": 14, "secondary": 12, "tertiary": 11, "residential": 9, "unclassified": 9, "living_street": 7, "busway": 8, "service": 4.5,
    "motorway_link": 7, "trunk_link": 7, "primary_link": 7, "secondary_link": 7, "tertiary_link": 7}
WALK = {"footway": 2.2, "path": 1.6, "cycleway": 3, "pedestrian": 6, "steps": 2.5, "track": 3}
MAIN = {"motorway", "trunk", "primary", "secondary", "tertiary"}
CLEAR = 5.2                        # metres that a bridge leaves under it for each layer
LIMIT = {"items": 14000, "triangles": 120000, "near_bytes": 2_500_000, "live_bytes": 200_000}
RIVER = 2.0                        # height of the Willamette and the Columbia Slough. Ponds have their own, and are shallow
DRIVE = ((777., 1646.6), (752., 1643.))   # from the truck bay to the lane of the nearest street, without any trash
BASE, YARD = (788.5, 1655.), 24.   # middle and radius of the flat ground for the base, in Waterfront Park
LANE = 8.                          # metres of a main street where a truck gets through: no large things, and little of the rest
THIN = .10                         # share of the small trash that stays there
NOTHING = 255                      # no district: water
HEARTS = [4, 4, 5, 5, 6]           # places in a district of each stage that bring it back
GOAL = [3000, 5000, 8000, 10000, 12000]      # and the pieces of trash in all of them together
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
    lane = Image.new("L", (W, H), 0)
    dl = ImageDraw.Draw(lane)
    for t, p, w in streets:
        if t["highway"] in MAIN:
            dl.line(at_px(p), fill=1, width=round(LANE), joint="curve")
    dl.line(at_px(np.array(DRIVE)), fill=2, width=14)
    kind, water, built, wood, main, lane = (np.asarray(i) for i in (kind, water, built, wood, main, lane))
    # A river is wide and low. Everything else that is wet is a pond with a level of its own.
    small = water[::4, ::4] > 0
    label, n = ndimage.label(small, np.ones((3, 3)))
    y = ndimage.zoom(pdx._heights()[:-1, :-1], 2, order=1)[:small.shape[0], :small.shape[1]]
    size, low = np.bincount(label.ravel(), minlength=n + 1) * 16, ndimage.median(y, label, np.arange(n + 1))
    level = np.where((size > 60000) & (low < 6), RIVER, low).astype("f4")
    level = np.where(small, level[label], np.nan)
    near = ndimage.distance_transform_edt(~small, return_distances=False, return_indices=True)
    return kind, water, built, wood, main, lane, level[near[0], near[1]]


def district_map():
    """For each patch of 32 m its district, and the number of its heart from 1, or 0. Then what the game needs to know of each district."""
    text = json.load(open(os.path.join(blocks.ROOT, "game", "data", "portland_districts.json")))
    w, h = W // 32, H // 32
    img = Image.new("L", (w, h), NOTHING)
    d = ImageDraw.Draw(img)
    areas = {}
    for _, t, rings in pdx.load("places"):
        rings = [r for side, r in rings if side == "o" and len(r) > 4]
        if rings:
            areas.setdefault(t.get("name"), []).extend(rings)
    for n, one in enumerate(text):
        for hood in one["hoods"]:
            for r in areas[hood]:
                d.polygon([(a / 32, b / 32) for a, b in at_px(r)], fill=n)
    zone = np.array(img)
    wet = WATER.reshape(h, 32, w, 32).mean((1, 3))
    built = BUILT.reshape(h, 32, w, 32).mean((1, 3))
    x, z = np.meshgrid((np.arange(w) + .5) * 32 - W / 2, (np.arange(h) + .5) * 32 - H / 2)
    river = (LEVEL[::8, ::8] == RIVER) & (wet > .5)
    bank = ndimage.distance_transform_edt(~river) * 32
    zone[(bank < 110) & (x < 960) & (z > 1470) & (z < 2660) & (wet < .5) & (x > 350)] = 0      # the park on the west bank
    near = ndimage.distance_transform_edt(zone == NOTHING, return_distances=False, return_indices=True)
    zone = zone[near[0], near[1]]
    zone[wet > .6] = NOTHING
    # A heart lies where main streets meet, or in a park, and never in a wood or among houses only.
    grass = (KIND.reshape(h, 32, w, 32) == GRASS).mean((1, 3))
    wood = TREES.reshape(h, 8, w, 8).mean((1, 3))
    busy = ndimage.uniform_filter((BUSY == 1).astype(float), 3)
    worth = busy + .5 * (grass > .5) - 2 * built - 3 * wet - 1.5 * wood + seed(9).random((h, w)) * .2
    free = 870 * (1 - np.clip(built + wet, 0, 1))
    heart = np.zeros((h, w), "u1")
    inside = np.hypot(x - BASE[0], z - BASE[1])
    out = []
    for n, one in enumerate(text):
        stage = one["stage"] - 1
        mine = (zone == n) & (free > 350) & (inside > YARD + 30)
        deep = ndimage.distance_transform_edt(np.pad(zone == n, 1))[1:-1, 1:-1]
        j, i = np.nonzero(mine & (deep > (1 if n == 0 else 2)))
        score = worth[j, i]
        at = np.stack([x[j, i], z[j, i]], 1)
        first = np.array([BASE[0], BASE[1]]) if n == 0 else at.mean(0)
        area = np.ptp(at, 0).max()
        picks = []
        gap = np.full(len(at), 1e9)
        for k in range(HEARTS[stage]):
            far = np.hypot(*(at - first).T) if k == 0 else gap
            v = score - far / 300 if k == 0 else score + 1.4 * np.minimum(gap, area * .45) / (area * .45) - 9 * (gap < (110 if stage == 0 else 200))
            picks.append(int(np.argmax(v)))
            gap = np.minimum(gap, np.hypot(*(at - at[picks[-1]]).T))
        hearts = []
        for k, c in enumerate(picks):
            order = np.lexsort((np.arange(len(at)), np.round(np.hypot(*(at - at[c]).T) + 6 * built[j, i])))
            left, cells = GOAL[stage] / HEARTS[stage], []
            for q in order:
                if left <= 60:
                    break
                if heart[j[q], i[q]] == 0:
                    heart[j[q], i[q]] = k + 1
                    cells.append(q)
                    left -= free[j[q], i[q]]
            m = at[cells].mean(0)
            hearts.append({"pos": [float(m[0]), float(m[1])], "radius": float(np.hypot(*(at[cells] - m).T).max() + 23)})
        m = np.mean([q["pos"] for q in hearts], 0)
        out.append({"id": one["id"], "stage": one["stage"], "pos": [float(v) for v in m], "radius": float(max(np.hypot(*(np.array(q["pos"]) - m)) + q["radius"] for q in hearts)),
            "area": int((zone == n).sum()) * 1024, "hearts": hearts, "tiers": [0] * 6})
    return zone, heart, out


def way_map():
    """For each 32 m of the city whether a robot gets through: 0 = no, 1 = street or bridge, 2 = anything else. For long ways."""
    w, h = W // 32, H // 32
    part = lambda a, n: a.reshape(h, 32 // n, w, 32 // n).mean((1, 3))
    wet, deck = part(WATER > 0, 1) > .4, part(SHADE > 0, 2) > .12
    over = wet & deck                          # a bridge above water. You get on it only where it begins
    beside = ndimage.binary_dilation(over, np.ones((3, 3))) & ~deck
    return np.where(wet & ~deck | beside, 0, np.where(deck | (part(KIND == ASPHALT, 1) > .12), 1, np.where(part(BUILT > 0, 1) > .8, 0, 2))).astype("u1")


def road_net():
    """The main streets and bridges as places and links, for trucks: all that can be reached from the base."""
    index, place, links = {}, [], set()

    def node(q):
        k = (round(q[0] * 2), round(q[1] * 2))
        if k not in index:
            index[k] = len(place)
            place.append(q)
        return index[k]
    lines = [np.asarray(r[0][1], float) for _, t, r in pdx.load("streets") if t["highway"] in MAIN | {m + "_link" for m in MAIN} and t.get("tunnel") in (None, "no")]
    for p in lines:
        for a, b in zip(p, p[1:]):
            n = max(1, int(np.hypot(*(b - a)) // 14))
            ids = [node(a + (b - a) * k / n) for k in range(n)] + [node(b)]
            links.update((min(i, j), max(i, j)) for i, j in zip(ids, ids[1:]) if i != j)
    at = np.array(place)
    door = node(np.array(DRIVE[0]))
    links.add((int(np.hypot(*(at - DRIVE[1]).T).argmin()), door))
    at, links = np.array(place), np.array(sorted(links))
    inside = (np.abs(at[:, 0]) < W / 2 - 20) & (np.abs(at[:, 1]) < H / 2 - 20)
    links = links[inside[links].all(1)]
    _, part = csgraph.connected_components(sparse.coo_matrix((np.ones(len(links)), links.T), (len(at), len(at))), False)
    keep = part == part[door]
    new = np.cumsum(keep) - 1
    links = new[links[keep[links].all(1)]]
    print(f"ROADS places={keep.sum()} of {len(at)} links={len(links)}")
    return at[keep].astype("<f4").tobytes(), links.astype("<i4").tobytes()


def drawn_map():
    """What the map in the game shows for each 8 m: 0 = open ground, 1 = street, 2 = main street, 3 = bridge, 4 = house."""
    h, w = H // 8, W // 8
    part = lambda a: a.reshape(h, 8, w, 8).mean((1, 3))
    main = Image.new("L", (w, h), 0)
    dm = ImageDraw.Draw(main)
    for _, t, r in pdx.load("streets"):
        if t["highway"] in MAIN and t.get("tunnel") in (None, "no"):
            dm.line([(a / 8, b / 8) for a, b in at_px(r[0][1])], fill=1, width=2 if t["highway"] in ("motorway", "trunk", "primary") else 1)
    deck = SHADE.reshape(h, 4, w, 4).mean((1, 3)) > .6
    out = np.where(part(KIND == ASPHALT) > .3, 1, 0)
    out = np.where(part(BUILT > 0) > .4, 4, out)
    out = np.where(np.asarray(main) > 0, 2, out)
    return np.where(deck, 3, out).astype("u1")


def street_signs():
    """One post per named junction. Shared OSM nodes exclude roads crossing at different heights."""
    nodes = {}
    short = dict(zip("Northwest Northeast Southwest Southeast North South East West Street Avenue Boulevard Drive Road Lane Place Court Terrace Parkway Highway".split(),
                     "NW NE SW SE N S E W St Ave Blvd Dr Rd Ln Pl Ct Ter Pkwy Hwy".split()))
    for _, t, rings in pdx.load("streets"):
        if t["highway"] not in {"residential", "unclassified", "living_street", "primary", "secondary", "tertiary"} or not t.get("name"):
            continue
        if t.get("bridge", "no") != "no" or t.get("tunnel", "no") != "no":
            continue
        name = " ".join(short.get(word, word) for word in t["name"].split())
        p = rings[0][1]
        for a, b in zip(p, p[1:]):
            for point, other in ((a, b), (b, a)):
                nodes.setdefault(tuple(point), {}).setdefault(name, (other - point, width(t)))
    posts = {}
    for point, roads in nodes.items():
        if len(roads) < 2:
            continue
        # Solve for the crossing of two curb lines, then try each corner.
        (one, (a, w)), (two, (b, h)) = sorted(roads.items(), key=lambda item: -item[1][1])[:2]
        directions = np.array([a, b])
        directions /= np.linalg.norm(directions, axis=1)[:, None]
        normals = directions[:, ::-1] * [-1, 1]
        if abs(np.linalg.det(normals)) < .6:
            continue
        for side in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            x, z = point + np.linalg.solve(normals, (np.array([w, h]) / 2 + 1.5) * side)
            u, v = int(x + W/2), int(z + H/2)
            if not (2 <= u < W-2 and 2 <= v < H-2) or np.hypot(x-BASE[0], z-BASE[1]) < YARD:
                continue
            area = np.s_[v-2:v+3, u-2:u+3]
            if BUILT[area].any() or WATER[area].any() or KIND[v, u] == ASPHALT:
                continue
            angles = np.arctan2(-directions[:, 1], directions[:, 0])
            posts.setdefault((int(x // CHUNK), int(z // CHUNK)), []).append([x, z, one, angles[0], two, angles[1]])
            break
    # Spread the ten damage patterns across neighboring corners, including across chunk seams.
    rng = seed(82)
    counts = np.zeros(10, int)
    for (i, j), group in sorted(posts.items()):
        neighbors = [p for a in range(i-1, i+2) for b in range(j-1, j+2) for p in posts.get((a, b), [])]
        for post in group:
            x, z = post[:2]
            score = rng.random(10)
            for other in neighbors:
                if len(other) == 7:
                    distance2 = (x-other[0])**2 + (z-other[1])**2
                    score[other[6]] += max(0, 128**2 - distance2)
            style = int(score.argmin())
            post.append(style)
            counts[style] += 1
    print(f"SIGNS posts={counts.sum()} patterns={counts.tolist()}")
    return posts


def dashes():
    """The yellow line in the middle of the main streets, as corners of its pieces, for each chunk."""
    out = {}
    for _, t, r in pdx.load("streets"):
        if t["highway"] in MAIN and not t["highway"].startswith("motorway") and not t.get("bridge") and t.get("oneway") != "yes":
            p = r[0][1]
            at = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
            for s in np.arange(4., at[-1] - 5, 7.):
                a, b = (np.array([np.interp(v, at, p[:, k]) for k in (0, 1)]) for v in (s, s + 2.6))
                d = (b - a) / max(np.hypot(*(b - a)), .1) * .085
                o = np.array((-d[1], d[0]))
                out.setdefault((int(a[0] // CHUNK), int(a[1] // CHUNK)), []).append(np.array([a - o, b - o, b + o, a + o]))
    return out


def fine_height(x0, z0, w, h, step=1.):
    """Smooth heights from the values each 8 m."""
    gx, gz = np.meshgrid(x0 + np.arange(w) * step, z0 + np.arange(h) * step)
    y = ndimage.map_coordinates(SMOOTH, [(gz + pdx.HALF_Z) / pdx.STEP, (gx + pdx.HALF_X) / pdx.STEP], order=3, prefilter=False, mode="nearest")
    flat = smooth(YARD + 12, YARD, np.hypot(gx - BASE[0], gz - BASE[1]))
    return y + (FLOOR - y) * flat


def crop(a, x0, z0, w, h, step=1, fill=0):
    """A piece of a picture. City coordinates, also over the edge."""
    i, j = int((x0 + W // 2) // step), int((z0 + H // 2) // step)
    out = np.full((h, w), fill, a.dtype)
    a0, b0, a1, b1 = max(0, -j), max(0, -i), min(h, a.shape[0] - j), min(w, a.shape[1] - i)
    if a1 > a0 and b1 > b0:
        out[a0:a1, b0:b1] = a[j + a0:j + a1, i + b0:i + b1]
    return out


def bed(x0, z0, w, h):
    """Ground with the beds of rivers and ponds, and the level of the water at each metre, or -100."""
    m = 12
    y = fine_height(x0 - m, z0 - m, w + 2 * m, h + 2 * m)
    wet = crop(WATER, x0 - m, z0 - m, w + 2 * m, h + 2 * m) > 0
    level = np.full(y.shape, -100.)
    if wet.any():
        gx, gz = (np.arange(w + 2 * m) + x0 - m + W // 2) // 4, (np.arange(h + 2 * m) + z0 - m + H // 2) // 4
        top = LEVEL[gz.clip(0, H // 4 - 1)[:, None], gx.clip(0, W // 4 - 1)]
        river = wet & (top == RIVER)
        deep, shore = ndimage.distance_transform_edt(wet), ndimage.distance_transform_edt(~wet)
        y = np.where(river, RIVER + .5 - np.minimum(deep * .45, 4), np.where(wet, top + .1 - np.minimum(deep * .2, .5), y))
        y = np.where(~wet & (shore < m), np.maximum(y, top + .6), y)
        level = np.where(wet, top, level)
    y = np.where(wet, y, np.maximum(y, RIVER + .6))      # so that only a river is lower than its level
    return np.round(y[m:-m, m:-m] * 128) / 128, wet[m:-m, m:-m], level[m:-m, m:-m]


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


def rails_of(p, y, w, side):
    """Which parts of a railing are needed: not those that cross the road of another bridge, where two of them join."""
    a, b, h, half = SPANS
    near = np.hypot(*((a + b) / 2 - p.mean(0)).T) < np.hypot(*np.ptp(p, axis=0)) / 2 + 40
    a, b, h, half = a[near], b[near], h[near], half[near]
    out = np.ones(len(p) - 1, bool)
    for k in range(len(p) - 1):
        for f in (.15, .5, .85):
            m, up = (p[k] + side[k]) * (1 - f) + (p[k + 1] + side[k + 1]) * f, y[k] * (1 - f) + y[k + 1] * f
            t = (((m - a) * (b - a)).sum(1) / ((b - a) ** 2).sum(1).clip(1e-6)).clip(0, 1)
            gap = np.hypot(*(a + (b - a) * t[:, None] - m).T)
            if ((gap < half - .6) & (np.abs(h[:, 0] + (h[:, 1] - h[:, 0]) * t - up) < 2.5)).any():
                out[k] = False
    return out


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
    rr, rl = rails_of(p, y, w, side), rails_of(p, y, w, -side)
    ends = lambda keep: np.where(keep, top, .12)[:, None] * np.array([1, 1, 0, 0])      # without a railing the side ends at the road
    edge = lambda q, keep, up: q + np.stack([np.zeros((len(q), 4)), ends(keep) if up else ends(keep)[:, ::-1], np.zeros((len(q), 4))], 2)
    parts.append((edge(strip(at(r, y), at(r, y - 1.1)), rr, True), n3, (165, 160, 150, 235), CONCRETE))
    parts.append((edge(strip(at(l, y - 1.1), at(l, y)), rl, False), -n3, (165, 160, 150, 235), CONCRETE))
    if not small:
        for keep, q, up in ((rr, strip(at(r - n * .3, y), at(r - n * .3, y + top)), -n3), (rl, strip(at(l + n * .3, y + top), at(l + n * .3, y)), n3),
                            (rr, strip(at(r - n * .3, y + top), at(r, y + top)), n3 * 0 + (0, 1, 0)), (rl, strip(at(l, y + top), at(l + n * .3, y + top)), n3 * 0 + (0, 1, 0))):
            parts.append((q[keep], up[keep], (165, 160, 150, 235), CONCRETE))
    for q, normal, color, layer in parts:
        # A quad turns the right way if its winding fits its normal.
        nn = np.broadcast_to(np.asarray(normal, float), (len(q), 3))
        turn = (np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]) * nn).sum(1) > 0
        q = np.where(turn[:, None, None], q[:, ::-1], q)
        s.quads(q, nn, color, code(layer) if not small else (0, 0))
    run = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    for k in np.flatnonzero(np.diff(run // 30) > 0):
        g = float(pdx.height(*p[k]))
        if y[k] - g > 3 and not (crop(KIND, p[k][0] - 3, p[k][1] - 3, 7, 7) == ASPHALT).any():      # no pillar stands in a street
            for x, z, nx, nz in ((1, 0, 0, 1), (-1, 0, 0, 1), (0, 1, 1, 0), (0, -1, 1, 0)):
                e = .9
                c = np.array([p[k][0] - x0, 0, p[k][1] - z0])
                q = np.array([[x * e + nx * e * a, h, z * e + nz * e * a] for a, h in ((-1, g - 5), (-1, y[k] - 1), (1, y[k] - 1), (1, g - 5))]) + c
                if np.cross(q[1] - q[0], q[2] - q[0]) @ (x, 0, z) > 0:
                    q = q[::-1]
                s.quads([q], (x, 0, z), (150, 146, 138, 220), code(CONCRETE) if not small else (0, 0))
    return s


def deck_heights(i, j):
    """The lowest and the highest road above each metre of a chunk, or None. A robot can walk on them."""
    x0, z0 = i * CHUNK, j * CHUNK
    low, high = np.full((129, 129), 9999., "f4"), np.full((129, 129), -9999., "f4")
    for a in range(i - 1, i + 2):
        for b in range(j - 1, j + 2):
            for p, y, w in DECKS.get((a, b), []):
                if (p.max(0) + w < (x0, z0)).any() or (p.min(0) - w > (x0 + 128, z0 + 128)).any():
                    continue
                for k in range(len(p) - 1):
                    d = p[k + 1] - p[k]
                    n = np.hypot(*d)
                    if n < .01:
                        continue
                    u = d / n
                    lo, hi = np.minimum(p[k], p[k + 1]) - w / 2 - 1 - (x0, z0), np.maximum(p[k], p[k + 1]) + w / 2 + 1 - (x0, z0)
                    a0, b0, a1, b1 = (int(v) for v in np.r_[lo, hi].clip(0, 129))
                    if a1 <= a0 or b1 <= b0:
                        continue
                    gx, gz = np.meshgrid(np.arange(a0, a1 + (a1 < 129)) + x0 - p[k][0], np.arange(b0, b1 + (b1 < 129)) + z0 - p[k][1])
                    t = (gx * u[0] + gz * u[1]) / n
                    on = (t > -.5 / n) & (t < 1 + .5 / n) & (np.abs(gx * u[1] - gz * u[0]) < w / 2 + .3)
                    h = y[k] + (y[k + 1] - y[k]) * t.clip(0, 1) + .12
                    s = np.s_[b0:b0 + gx.shape[0], a0:a0 + gx.shape[1]]
                    low[s] = np.where(on, np.minimum(low[s], h), low[s])
                    high[s] = np.where(on, np.maximum(high[s], h), high[s])
    if not (high > -9999).any():
        return None
    return np.where(high > -9999, np.round(low * 128) / 128, -1000), np.where(high > -9999, np.round(high * 128) / 128, -1000)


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
    # What the front looks like: a home, a shop below and flats or offices above, a tower with bands of glass, a hall with gates, or nothing.
    look = "bare" if kind in SMALL | {"storage_tank"} or area < 30 else "home" if kind in HOME else "tower" if h > 45 else "hall" if kind in WORK else "shop"
    if i == "w156415912":  # Tanner Place, across Johnson from Jamison Square
        look, wall, color = "tanner", BRICK, np.array([185, 126, 101])
    elif i == "w24635906":
        look, wall, color = "arena", CONCRETE, np.array([232, 225, 205])
    elif i == "w25667700":
        look, h = "spires", 14.
    elif i == "w156423744":
        look, wall, color = "station", BRICK, np.array([194, 127, 105])
    rows = max(1, round((h - .4) / 3.2))
    if look in ("tower", "tanner") and floors and 2.6 <= h / floors <= 5:
        rows = round(floors)
    return p, rows if look != "bare" else 0, h, wall, color.clip(0, 255), gable and len(p) == 4, look, int(i[1:]) % 1_000_000_007


def add_house(s, b, x0, z0, mark):
    """mark is None for the near ring, or the alpha of the quarter for the merged forms."""
    p, floors, h, wall, color, gable, look, name = b
    g = pdx.height(p[:, 0], p[:, 1])
    low, base = float(g.min()) - 1.5, float(g.max())
    top = base + h
    q = p - (x0, z0)
    if look in ("arena", "station", "spires"):
        landmark(s, look, q, base, top, (x0, z0), mark)
        if look == "arena":
            top -= 9.64
            h -= 9.64
            floors = 3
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
    front(s, q, e, long, n, n3, base, top, h, floors, wall, color, gable, look, seed(8, name))


GLASS, DARK, TRIM = (70, 80, 90, 180), (52, 50, 48, 235), (225, 220, 210, 255)
SIGNS = [(196, 70, 52), (52, 108, 122), (212, 158, 62), (70, 104, 70), (150, 74, 96), (74, 84, 130)]
METAL, CLOTH = 2, 10


def front(s, q, e, long, n, n3, base, top, h, floors, wall, color, gable, look, r):
    """The windows, doors, shops and edges of the walls, and what stands on the roof."""
    lit = [code(3)[0], .75 + .24 * .29]          # lights up when the place is healed, see kit.py
    trim = (*(color * .55 + 100).clip(0, 255), 250) if look == "shop" else TRIM
    first = 4.3 if look == "shop" and h > 6.5 and floors > 1 else 0.       # height of the shops
    street = int(np.argmax(long))
    for k in np.flatnonzero(long > 2.4):
        d, o = e[k] / long[k], n[k]
        pt = lambda a, y, out: np.stack(np.broadcast_arrays(q[k][0] + d[0] * a + o[0] * out, y, q[k][1] + d[1] * a + o[1] * out), -1)
        rect = lambda a0, a1, y0, y1, out: np.stack([pt(a1, y0, out), pt(a1, y1, out), pt(a0, y1, out), pt(a0, y0, out)], -2)

        def box(a0, a1, y0, y1, out, tint, skin, under=False):
            """Something that sticks out of the wall: its front, its top, its ends, and what one sees from below."""
            a0, a1, y0, y1 = (np.asarray(v, float) for v in (a0, a1, y0, y1))
            s.quads(rect(a0, a1, y0, y1, out), n3[k], tint, skin)
            s.quads(np.stack([pt(a1, y1, out), pt(a1, y1, 0.), pt(a0, y1, 0.), pt(a0, y1, out)], -2), (0, 1, 0), tint, skin)
            if under:
                s.quads(np.stack([pt(a0, y0, out), pt(a0, y0, 0.), pt(a1, y0, 0.), pt(a1, y0, out)], -2), (0, -1, 0), tint, skin)
            side = np.array([d[0], 0, d[1]])
            s.quads(np.stack([pt(a1, y0, 0.), pt(a1, y1, 0.), pt(a1, y1, out), pt(a1, y0, out)], -2), side, tint, skin)
            s.quads(np.stack([pt(a0, y0, out), pt(a0, y1, out), pt(a0, y1, 0.), pt(a0, y0, 0.)], -2), -side, tint, skin)

        def panes(a, y, w, t, frame=True):
            some = r.random(len(a)) < .3
            for on, tint, skin in ((~some, GLASS, code(2, .9)), (some, (255, 214, 150, 200), lit)):
                if on.any():
                    s.quads(rect(a[on] - w / 2, a[on] + w / 2, y[on], y[on] + t, .02), n3[k], tint, skin)
            if frame and len(a):
                w /= 2
                for a0, a1, y0, y1 in ((-w - .15, -w, -.1, t + .1), (w, w + .15, -.1, t + .1), (-w, w, t, t + .15), (-w - .1, w + .1, -.2, 0)):
                    s.quads(rect(a + a0, a + a1, y + y0, y + y1, .08), n3[k], trim, code(0))

        wide = long[k]
        if look == "tanner":
            # Keep the recessed Johnson entrance and the open courtyard free of shop awnings.
            bays = max(1, int(wide / 4.2))
            centers = (np.arange(bays) + .5) * wide / bays
            pitch = (h - 4.) / (floors - 1)
            a, y = (v.ravel() for v in np.meshgrid(centers, base + 4. + pitch * np.arange(floors - 1)))
            panes(a, y + .45, 1.9, 2.)
            panes(centers, 0 * centers + base + .4, wide / bays * .77, 2.8)
            box(0., wide, base + 3.45, base + 3.85, .22, TRIM, code(CONCRETE), True)
            if o[1] < -.9 and 6 < wide < 7.5:
                box(0., wide, base + 3.15, base + 3.35, 1.7, DARK, code(METAL), True)
                s.quads(rect(.2, 1.45, base - .25, base + 2.65, .1), n3[k], DARK, code(METAL))
            if wide > 10:
                # Stacked balconies with open rails on the long walls.
                a, y = (v.reshape(-1, bays)[:, 1::2].ravel() for v in (a, y))
                box(a - 1.4, a + 1.4, y - .2, y, 1.15, TRIM, code(CONCRETE), True)
                for lift in (.45, 1.):
                    s.quads(rect(a - 1.4, a + 1.4, y + lift, y + lift + .07, 1.15), n3[k], DARK, code(METAL))
                for offset in (-1.4, 0., 1.33):
                    s.quads(rect(a + offset, a + offset + .07, y, y + 1., 1.15), n3[k], DARK, code(METAL))
        elif look == "tower":
            y = base + 5 + np.arange(floors - 1) * ((h - 5) / (floors - 1))
            s.quads(rect(0 * y + .8, 0 * y + wide - .8, y, y + 2.1, .03), n3[k], (62, 84, 96, 200), code(2, .95))
            box(0 * y[::4] + .4, 0 * y[::4] + wide - .4, y[::4] - .5, y[::4] - .1, .25, trim, code(5), True)
            posts = np.arange(.8, wide, max(3.2, wide / 12))
            s.quads(rect(posts, posts + .3, 0 * posts + base + 4.4, 0 * posts + top - .6, .12), n3[k], (*(color * .8), 240), code(5))
        elif look == "hall":
            high = np.arange(3., wide - 2, 5.)
            if h > 4:
                panes(high, 0 * high + top - 1.9, 2.6, 1.1, False)
            gates = np.arange(5., wide - 4, 11.) if wide > 12 else np.zeros(0)
            if len(gates):
                y = 0 * gates + base
                s.quads(rect(gates - 1.8, gates + 1.8, y - .4, y + min(3.4, h - .5), .03), n3[k], (150, 152, 150, 235), code(METAL, .3))
                box(gates - 2, gates + 2, y + min(3.4, h - .5), y + min(3.4, h - .5) + .25, .5, DARK, code(METAL), True)
        else:
            count = int(wide / 3.)
            shown = min(floors, max(1, int((h - .3 - max(0, first - 3.2)) / 3.2)))
            low = 1 if first else 0
            if count and shown > low:
                a, f = (v.ravel().astype(float) for v in np.meshgrid((np.arange(count) + .5) * wide / count, np.arange(low, shown)))
                door = (look == "home") & (k == street) & (f == 0) & (np.abs(a - (count // 2 + .5) * wide / count) < .1)
                y = base + f * 3.2 + .9 + max(0, first - 3.2)
                keep = ~door & (y + 1.7 < top)
                panes(a[keep & (f < 6)], y[keep & (f < 6)], 1.1, 1.5)
                panes(a[keep & (f >= 6)], y[keep & (f >= 6)], 1.1, 1.5, False)
                for x in a[door]:
                    s.quads(rect(x - .5, x + .5, base - .2, base + 2.1, .04), n3[k], (*SIGNS[r.integers(6)], 235), code(0, .3))
                    box(x - 1.3, x + 1.3, base + 2.4, base + 2.6, 1.3, DARK, code(6), True)
                    box(x - 1.2, x + 1.2, base - 1.2, base + .05, 1.4, (150, 146, 140, 235), code(5))
                    for post in (-1.2, 1.1):
                        s.quads(rect(x + post, x + post + .12, base, base + 2.4, 1.25), n3[k], TRIM, code(0))
            if first and wide > 5:
                bays = max(1, int(wide / 4.6))
                a = (np.arange(bays) + .5) * wide / bays
                w = wide / bays * .8
                y = 0 * a + base
                panes(a, y + .55, w, 2.5)
                s.quads(rect(a - w / 2, a + w / 2, y - .5, y + .5, .05), n3[k], (*(color * .45), 235), code(8))
                gate = r.random(bays) < .4
                s.quads(rect(a[gate] - .55, a[gate] + .55, y[gate] - .2, y[gate] + 2.4, .1), n3[k], DARK, code(8, .3))
                for x in a[r.random(bays) < .5]:              # an awning
                    tint = (*SIGNS[r.integers(6)], 240)
                    f = np.array([pt(x + w / 2, base + 2.7, 1.3), pt(x + w / 2, base + 3.35, .02), pt(x - w / 2, base + 3.35, .02), pt(x - w / 2, base + 2.7, 1.3)])
                    up = np.array([o[0] * .45, .89, o[1] * .45])
                    s.quads([f], up, tint, code(CLOTH))
                    s.quads([f[::-1] - (0, .03, 0)], -up, tint, code(CLOTH))
                box(0., wide, base + 3.5, base + 3.95, .22, trim, code(5), True)
        if not gable and h > 4 and look != "hall":
            box(-.2, wide + .2, top - .45, top + .1, .3, trim, code(5), True)
        if not gable and h > 4:                                  # the edge of the roof stands up
            s.quads(rect(0., wide, top, top + .7, 0.), n3[k], (*color, 235), code(wall))
            s.quads(rect(0., wide, top, top + .7, -.3)[..., ::-1, :], -n3[k], (*(color * .7), 220), code(wall))
            s.quads([[pt(wide, top + .7, 0.), pt(wide, top + .7, -.3), pt(0., top + .7, -.3), pt(0., top + .7, 0.)]], (0, 1, 0), trim, code(5))
        elif gable and look == "home" and k == street:         # a chimney
            c = q.mean(0) + d * long[k] * .28
            stand(s, c, base + h - .5, (.5, 3.6, .5), d, (150, 92, 76, 235), code(7))
    if look in ("station", "arena", "spires") or gable or h < 4 or np.prod(np.ptp(q, axis=0)) < 150:
        return
    d = e[street] / long[street]
    for _ in range(min(9, int(1 + np.prod(np.ptp(q, axis=0)) / 260))):          # what a flat roof carries: fans, hatches, a tank
        c = q.min(0) + np.ptp(q, axis=0) * r.uniform(.12, .88, 2)
        if inside(c, q, 2.2):
            size = [(1.6, 1.3, 1.2), (1.1, .8, 1.1), (2.4, 2.3, 2.2), (.35, 1.8, .35)][r.integers(4)]
            stand(s, c, top, size, d, (*(np.array((168, 168, 164)) * r.uniform(.7, 1.05)), 225), code(0))


# Locations in metres from OpenStreetMap contributors (ODbL). The small meshes also
# supply collision and the distant skyline, with the quarter id in the alpha channel.
def landmark(s, look, q, base, top, origin, mark):
    near = mark is None
    stone, glass, copper = (221, 207, 179), (90, 161, 178), (147, 74, 52)
    alpha = 235 if near else mark
    skin = code(CONCRETE) if near else (0, 0)

    def face(points, outward, tint, material=skin):
        p = np.array(points)
        n = np.cross(p[2] - p[0], p[1] - p[0])
        if n @ outward < 0:
            n, p = -n, p[::-1]
        if len(p) == 3:
            p = p[[0, 1, 2, 2]]
        s.quads([p], n / np.linalg.norm(n), (*tint, alpha), material)

    if look == "arena":
        # OSM way 24635906. Sweep the perimeter up into a shallow curved cap.
        center = (q.min(0) + q.max(0)) / 2
        for angle in np.linspace(0, np.pi / 2, 9 if near else 5):
            ring = center + (q - center) * np.cos(angle)
            row = np.column_stack((ring[:, 0], np.full(len(q), top - 9.64 + 9.64 * np.sin(angle)), ring[:, 1]))
            if angle:
                for k in range(len(q)):
                    face([prev[k-1], prev[k], row[k], row[k-1]], [0, 1, 0], (231, 231, 224))
            prev = row
    elif look == "spires":
        # Glass wedges taper to the southwest corners of ways 450247879 and 450247878.
        for x, z in ((1285.5, 805.9), (1344.1, 864.8)):
            c = np.array([x, z]) - origin
            tip = np.array([c[0], base + 76.52, c[1]])
            for k, (a, b) in enumerate([((0, 0), (32, 0)), ((32, 0), (0, -32)), ((0, -32), (0, 0))]):
                lo, hi = [np.array([c[0]+u, top, c[1]+v]) for u, v in (a, b)]
                outward = ((0, 0, 1), (1, 0, -1), (-1, 0, 0))[k]
                face([lo, hi, tip], outward, glass, code(METAL, .45) if near else skin)
                if near:
                    for f in np.linspace(.04, .94, 16):
                        face([p + (tip-p)*t + np.array(outward)*.03 for p, t in
                              ((lo,f), (hi,f), (hi,f+.005), (lo,f+.005))], outward, stone)
    elif look == "station":
        # Clock tower, way 421660583. Four clock faces beneath a pyramidal roof.
        c = np.array([263.3, 845.2]) - origin
        d = np.array([.77, -.638])
        for y, w, h, tint in ((top, 3.65, base+40-top, stone), (base+31, 4, .65, copper), (base+40, 4.3, .8, copper)):
            stand(s, c, y, (w, h, w), d, (*tint, alpha), skin)
        for _ in range(4):
            o = np.array([-d[1], d[0]])
            normal = [o[0], 0, o[1]]
            def point(x, y, depth):
                a, b = c + d*x + o*depth
                return np.array([a, base+y, b])
            face([point(-4.3,40.8,4.3), point(4.3,40.8,4.3), point(0,45,0)], normal, copper)
            if near:
                for radius, depth, tint in ((2.85,3.69,(51,48,44)), (2.55,3.72,(255,239,189))):
                    ring = [point(radius*np.cos(a), 36+radius*np.sin(a), depth) for a in np.arange(24)*np.pi/12]
                    for k in range(24):
                        face([point(0,36,depth), ring[k-1], ring[k]], normal, tint)
                for x, y in ((-1.65,1), (1.2,1.8)):
                    face([point(a,b,3.76) for a,b in ((-.16,36),(.16,35.8),(x+.1,36+y),(x-.1,36+y))], normal, (38,38,36))
            d = o


# Jamison Square, OSM node 1704927312. Shallow stepped stone shelves and water.
FOUNTAIN = np.array([-139.9, 824.6])


def fountain(s, origin, y, mark):
    c = FOUNTAIN - origin
    for k in range(9):
        x = (k-4)*2.4
        for j in range(3):
            h = .3 + .36*j
            stand(s, c + (x, .032*x*x - j*1.25), y-1, (1.19, 1+h, .63), (1,0),
                  (106,102,96,235 if mark is None else mark), code(CONCRETE) if mark is None else (0,0))
            if mark is None and k%2:
                stand(s, c + (x, .032*x*x - j*1.25 + .12), y, (.85, h+.04, .67), (1,0),
                      (93,168,184,205), code(METAL,.95))


def stand(s, c, y, size, d, tint, skin):
    """A box on a roof: half its width, its height and half its depth."""
    a, b = np.array(d) * size[0], np.array((-d[1], d[0])) * size[2]
    foot = [c - a - b, c + a - b, c + a + b, c - a + b]
    for m in range(4):
        u, v = foot[m], foot[(m + 1) % 4]
        out = (u + v) / 2 - c
        s.quads([[(v[0], y, v[1]), (v[0], y + size[1], v[1]), (u[0], y + size[1], u[1]), (u[0], y, u[1])]], np.array((out[0], 0, out[1])) / np.hypot(*out), tint, skin)
    s.quads([[(p[0], y + size[1], p[1]) for p in foot]], (0, 1, 0), tint, skin)


def inside(c, q, room):
    """Is this place on the roof, and this far from its edge?"""
    b = np.roll(q, -1, 0)
    side = (q[:, 1] > c[1]) != (b[:, 1] > c[1])
    with np.errstate(divide="ignore", invalid="ignore"):
        hits = side & (c[0] < (b[:, 0] - q[:, 0]) * (c[1] - q[:, 1]) / (b[:, 1] - q[:, 1]) + q[:, 0])
    d = b - q
    t = (((c - q) * d).sum(1) / (d * d).sum(1).clip(1e-6)).clip(0, 1)
    return hits.sum() % 2 == 1 and np.hypot(*(q + d * t[:, None] - c).T).min() > room


# ---- blocks ------------------------------------------------------------------------------------------------------------------
CENTER = (450, 1750)
TIERS = None                       # of the kinds of trash


def trash_class(x, z):
    """For a cell of 32 m, from its corner. See the densities in docs/design/continuous-portland.md."""
    cx, cz = x + 16, z + 16
    if crop(HEART, x, z, 1, 1, 32)[0, 0]:
        return HEAVY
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
    gx, gz = np.meshgrid(np.arange(CHUNK) + x0 + .5, np.arange(CHUNK) + z0 + .5)
    yard = np.hypot(gx - BASE[0], gz - BASE[1])
    kind[yard < YARD - 6] = CONCRETE
    off = (crop(BUILT, x0, z0, CHUNK, CHUNK) > 0) | wet[:128, :128] | (yard < YARD - 2)
    lane, drive = crop(LANES, x0, z0, CHUNK, CHUNK) > 0, crop(LANES, x0, z0, CHUNK, CHUNK) == 2
    # A pile sinks by fields of 8 m, so a whole field belongs to a lane or not.
    trail = np.repeat(np.repeat(lane.reshape(16, 8, 16, 8).mean((1, 3)) > .22, 8, 0), 8, 1)
    shape, walls = Shape(), Shape()
    if tuple(FOUNTAIN // CHUNK) == (i, j):
        x, z = FOUNTAIN - (x0, z0)
        y = float(ground[round(z), round(x)])
        fountain(shape, (x0, z0), y, None)
        fountain(walls, (x0, z0), y, 0)
        # Clear whole 8 m fields so the interpolated trash surface cannot bury the steps.
        off |= (gx >= -160) & (gx < -128) & (gz >= 816) & (gz < 832)
    for n in HOUSES.get((i, j), []):
        add_house(shape, n, x0, z0, None)
        add_house(walls, n, x0, z0, 0)
    for n in DECKS.get((i, j), []):
        shape.add(deck_shape(*n, x0, z0, False), (0, 0, 0))
        walls.add(deck_shape(*n, x0, z0, True), (0, 0, 0))
    plants = trees(i, j, off)
    for p in DASHES.get((i, j), []):
        p = p - (x0, z0)
        u, v = p.astype(int).clip(0, 127).T
        if (kind[v, u] == ASPHALT).all():
            a, b = p.clip(0, 127.99).astype(int).T
            fx, fz = (p.clip(0, 127.99) - np.stack([a, b], 1)).T
            y = (ground[b, a] * (1 - fx) + ground[b, a + 1] * fx) * (1 - fz) + (ground[b + 1, a] * (1 - fx) + ground[b + 1, a + 1] * fx) * fz
            shape.quads([np.stack([p[:, 0], y + .035, p[:, 1]], 1)], (0, 1, 0), (198, 160, 64, 235), code(0))
    hy = lambda x, z: float(ground[min(128, int(z + .5)), min(128, int(x + .5))])
    names, gone, wrecks, items = [], [], {}, 0
    left, zones, hearts, tiers = [], [], [], []
    for q in range(16):
        a, b = q % 4 * 32, q // 4 * 32
        cx, cz = a + 16, b + 16
        r = seed(6, i * 4 + q % 4, j * 4 + q // 4)
        cls, look = trash_class(x0 + a, z0 + b), look_of(x0 + cx, z0 + cz)
        own = [k for k in range(blocks.PER_LOOK) if blocks.PATCHES[look * blocks.PER_LOOK + k]["class"] == cls]
        name, turn = look * blocks.PER_LOOK + int(r.choice(own)), int(r.integers(0, 4))
        p = blocks.PATCHES[name]
        c, s = [(1, 0), (0, 1), (-1, 0), (0, -1)][turn]
        x, z = c * p["_xz"][:, 0] + s * p["_xz"][:, 1] + cx, -s * p["_xz"][:, 0] + c * p["_xz"][:, 1] + cz
        at = z.astype(int).clip(0, 127), x.astype(int).clip(0, 127)
        hide = off[at] | drive[at] | trail[at] & ((TIERS[p["types"]] >= 3) | (r.random(len(x)) > THIN))
        for tx, tz, *_ in plants:
            hide |= np.hypot(x - tx, z - tz) < .8
        g = ground[b:b + 33, a:a + 33]
        u = np.arange(33) - 16.
        sx, sz = float((g * u).sum() / (u * u).sum() / 33), float((g.T * u).sum() / (u * u).sum() / 33)
        up = np.array([-sx, 1, -sz]) / np.sqrt(1 + sx * sx + sz * sz)
        v = np.array([[0, up[0], 0], [-up[0], 0, -up[2]], [0, up[2], 0]])
        lean = np.eye(3) + v + v @ v / (1 + up[1])          # large pieces lie as steep as the ground
        names.append(name * 4 + turn)
        gone.append(np.packbits(hide, bitorder="little").tobytes())
        items += int((~hide).sum())
        left.append(np.bincount(p["_field"][~hide], minlength=16))
        zones.append(int(crop(ZONE, x0 + a, z0 + b, 1, 1, 32, NOTHING)[0, 0]))
        hearts.append(int(crop(HEART, x0 + a, z0 + b, 1, 1, 32)[0, 0]))
        if hearts[-1]:
            tiers.append((zones[-1], hearts[-1] - 1, q, name, np.bincount(TIERS[p["types"]][~hide], minlength=7)[1:]))
        for slot in range(p["small"], p["n"]):
            if hide[slot]:
                continue
            w = p["buffer"].reshape(-1, 16)[slot].copy()
            m = lean @ np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ w[[0, 1, 2, 4, 5, 6, 8, 9, 10]].reshape(3, 3)
            w[[0, 1, 2, 4, 5, 6, 8, 9, 10]] = m.ravel()
            w[3], w[11] = x[slot], z[slot]
            w[7] += hy(x[slot], z[slot])
            wrecks.setdefault(int(p["types"][slot]), []).append((q * 1024 + slot, w))
    near = {"ground": ground.tobytes(), "left": np.concatenate(left).astype("u1").tobytes(), "zone": np.array(zones, "u1").tobytes(), "heart": np.array(hearts, "u1").tobytes(), "layer": kind.tobytes(), "built": np.packbits(crop(BUILT, x0, z0, CHUNK, CHUNK) > 0, bitorder="little").tobytes(), "low": float(ground.min()), "high": float(ground.max()),
        "patches": np.array(names, "<i4"), "gone": gone,
        "wrecks": [[t, np.array([v[0] for v in e], "<i4"), np.concatenate([v[1] for v in e]).astype("<f4")] for t, e in wrecks.items()], "trees": []}
    if (i, j) in SIGNS_BY_CHUNK:
        near["signs"] = SIGNS_BY_CHUNK[i, j]
    tris = 0
    if shape.p:
        near["houses"] = shape.surface()
        tris = near["houses"]["indices"] // 3
    pools = []
    for v in np.unique(level[wet]):
        zz, xx = np.nonzero(level == v)
        pools += [v, xx.min() - 1, zz.min() - 1, xx.max() + 1, zz.max() + 1]
    if pools:
        near["water"] = np.array(pools, "<f4")
    deck = deck_heights(i, j)
    if deck:
        near["deck"], near["deck_top"] = (d.astype("<f4").tobytes() for d in deck)
    for k in (0, 1):
        rows = [[np.cos(a) * s, 0, np.sin(a) * s, x, 0, s, 0, hy(x, z) - .1, -np.sin(a) * s, 0, np.cos(a) * s, z] for x, z, a, s, v in plants if v == k]
        near["trees"].append(np.array(rows, "<f4").ravel())
    faces = np.concatenate([q.reshape(-1, 4, 3)[:, [0, 1, 2, 0, 2, 3]].reshape(-1, 3) for q in walls.p]) if walls.p else np.zeros((0, 3))
    live = {"faces": faces.astype("<f4").ravel()}
    return near, live, items, tris, tiers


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
            river = np.pad(wet, ((0, 1), (0, 1)), mode="edge") & (np.pad(crop(LEVEL, x0, z0, 32, 32, 4)[step // 8::step // 4, step // 8::step // 4], ((0, 1), (0, 1)), mode="edge") == RIVER)
            y = np.where(river, RIVER, y)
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
        near, live, items, tris, tiers = chunk(i, j)
        a, b = var(near), var(live)
        return job, [("near", zlib.compress(a, 6), len(a)), ("live", zlib.compress(b, 6), len(b))], (items, tiers), tris
    s = tile(i, j, 2, 8, True) if what == "mid" else tile(i, j, 4, 32, False)
    a = var(s)
    return job, [(what, zlib.compress(a, 6), len(a))], 0, s["indices"] // 3


def main():
    global SIGNS_BY_CHUNK, DASHES, SPANS, SMOOTH, FLOOR, KIND, WATER, BUILT, TREES, BUSY, LANES, LEVEL, ZONE, HEART, HOUSES, DECKS, SHADE, TIERS
    from multiprocessing import get_context
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    SMOOTH = ndimage.spline_filter(pdx._heights(), order=3)
    FLOOR = float(pdx.height(*BASE))
    KIND, WATER, BUILT, TREES, BUSY, LANES, LEVEL = paint()
    ZONE, HEART, districts = district_map()
    HOUSES, DECKS = {}, {}
    for i, t, rings in pdx.load("buildings"):
        for side, r in rings:
            b = building(i, t, r) if side == "o" and t["building"] != "roof" else None
            if b:
                m = b[0].mean(0)
                HOUSES.setdefault((int(m[0] // CHUNK), int(m[1] // CHUNK)), []).append(b)
    shade = Image.new("L", (W // 2, H // 2), 0)      # below a deck, where no tree fits
    SIGNS_BY_CHUNK = street_signs()
    DASHES = dashes()
    decks = bridges()
    SPANS = [np.concatenate(v) for v in zip(*[(p[:-1], p[1:], np.stack([y[:-1], y[1:]], 1), np.full(len(p) - 1, w / 2)) for p, y, w in decks])]
    lanes = Image.fromarray(LANES)
    for p, y, w in decks:      # no pile sticks out of a road
        low = np.array([a - float(pdx.height(*q)) < 4.2 for q, a in zip(p, y)])
        for k in np.flatnonzero(low[:-1] | low[1:]):
            ImageDraw.Draw(lanes).line(at_px(p[k:k + 2]), fill=2, width=round(w + 5))
    LANES = np.asarray(lanes)
    for p, y, w in decks:           # in pieces that stay near their chunk
        ImageDraw.Draw(shade).line([(a / 2, b / 2) for a, b in at_px(p)], fill=1, width=round(w / 2 + 4), joint="curve")
        for a in range(0, len(p) - 1, 5):
            q = slice(a, min(a + 6, len(p)))
            m = p[q].mean(0)
            DECKS.setdefault((int(m[0] // CHUNK), int(m[1] // CHUNK)), []).append((p[q], y[q], w))
    SHADE = np.asarray(shade)
    types = blocks.TYPES = blocks.trash_types()
    TIERS = np.array([t["tier"] for t in types])
    blocks.PATCHES = [blocks.patch(look, k, types) for look in range(blocks.LOOKS) for k in range(blocks.PER_LOOK)]
    blocks.ROUTE = make_route()
    chunks = [(i, j) for i in range(X0, X0 + NX) for j in range(Z0, Z0 + NZ)] if "all" in sys.argv else blocks.wanted([p for p in " ".join(sys.argv[2:]).split(",") if p])
    jobs = [("chunk", *c) for c in chunks]
    jobs += [("mid", i, j) for i in range(X0 // 2, (X0 + NX) // 2) for j in range(Z0 // 2, (Z0 + NZ) // 2)]
    jobs += [("far", i, j) for i in range(X0 // 4, (X0 + NX + 3) // 4) for j in range(Z0 // 4, (Z0 + NZ + 3) // 4)]
    step = 16                       # one value for the middle of each 16 m, for what is not loaded, and for the map
    coarse = fine_height(-W / 2 + 8, -H / 2 + 8, W // step, H // step, step)
    wet = (WATER[8::step, 8::step] > 0) & (LEVEL[2::4, 2::4] == RIVER)
    roads = road_net()
    blocks.write(out, jobs, work, LIMIT, {"height": np.where(wet, RIVER - 2, np.maximum(coarse, RIVER + .6)).astype("<f4").tobytes(), "kind": KIND[8::step, 8::step].tobytes(),
        "zone": ZONE.tobytes(), "way": way_map().tobytes(), "drawn": drawn_map().tobytes(), "heart": HEART.tobytes(), "roads": roads[0], "links": roads[1]}, districts)


if __name__ == "__main__":
    main()

"""The map data of Portland in city coordinates: metres east (x) and south (z) of the fixed point."""
import functools, gzip, json, math, os
import numpy as np
from PIL import Image

FOLDER = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "map", "portland")
LAT, LON = 45.5365, -122.68          # never changes: saves name places by their distance from it
HALF_X, HALF_Z = 7424, 6400
STEP = 8                             # metres between two values of the height map
# Length of a degree at the fixed point, on the WGS 84 ellipsoid.
_f = math.radians(LAT)
PER_LAT = 111132.92 - 559.82 * math.cos(2 * _f) + 1.175 * math.cos(4 * _f)
PER_LON = 111412.84 * math.cos(_f) - 93.5 * math.cos(3 * _f) + .118 * math.cos(5 * _f)


def metres(lat, lon):
    return (lon - LON) * PER_LON, (LAT - lat) * PER_LAT


def degrees(x, z):
    """Latitude, then longitude."""
    return LAT - z / PER_LAT, LON + x / PER_LON


def _points(flat):
    return np.cumsum(np.array(flat, float).reshape(-1, 2), 0) / 10


@functools.cache
def load(name):
    """streets, land, places or buildings: a list of (id, tags, rings). A ring is ("o" outer or "i" inner, points). A line has one ring."""
    with gzip.open(f"{FOLDER}/{name}.json.gz") as f:
        items = json.load(f)["items"]
    return [(i["id"], i["t"], [("o", _points(i["p"]))] if "p" in i else [(k, _points(p)) for k, p in i["r"]]) for i in items]


@functools.cache
def _heights():
    return np.array(Image.open(f"{FOLDER}/height.png")).astype(float) / 100 - 50


def height(x, z):
    """Height of the ground above the sea, between the values of the map."""
    h = _heights()
    u = np.clip((np.asarray(x, float) + HALF_X) / STEP, 0, h.shape[1] - 1.001)
    v = np.clip((np.asarray(z, float) + HALF_Z) / STEP, 0, h.shape[0] - 1.001)
    i, j = u.astype(int), v.astype(int)
    u, v = u - i, v - j
    return (h[j, i] * (1 - u) + h[j, i + 1] * u) * (1 - v) + (h[j + 1, i] * (1 - u) + h[j + 1, i + 1] * u) * v

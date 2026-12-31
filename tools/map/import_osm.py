#!/usr/bin/env python3
"""Downloads the map of Portland and packs what the game needs into map/portland/. Run it only to update the data:

  tools/run python3 tools/map/import_osm.py [folder with the downloads of an earlier run]

Streets, water, parks, rails and building outlines come from OpenStreetMap, heights of the ground from the USGS.
Names of shops and other buildings are left out on purpose."""
import gzip, json, os, sys, time, urllib.parse, urllib.request
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
import portland as pdx

RAW = sys.argv[1] if len(sys.argv) > 1 else "build/raw"
AGENT = {"User-Agent": "osm-extract-script"}
BOX = ",".join(f"{v:.4f}" for v in (*pdx.degrees(-pdx.HALF_X, pdx.HALF_Z), *pdx.degrees(pdx.HALF_X, -pdx.HALF_Z)))     # south, west, north, east
NO_STREET = {"proposed", "construction", "corridor", "platform", "elevator", "raceway", "razed", "abandoned"}
QUERY = {
    "streets": f"way[highway]({BOX});",
    "land": "(" + "".join(f"way[{k}]({BOX});" for k in ("natural", "landuse", "leisure", "waterway", "railway", "man_made=bridge"))
        + "".join(f"relation[{k}]({BOX});" for k in ("natural=water", "leisure=park", "landuse")) + ");",
    "places": f"(node[place]({BOX});relation[boundary=administrative][admin_level~\"9|10\"]({BOX}););",
    "buildings": f"(way[building]({BOX});relation[building]({BOX}););",
}
KEEP = {
    "streets": ["highway", "name", "lanes", "width", "oneway", "layer", "bridge", "tunnel", "surface"],
    "land": ["natural", "landuse", "leisure", "waterway", "railway", "man_made", "water", "intermittent", "layer", "bridge", "tunnel", "width"],
    "places": ["place", "boundary", "name"],
    "buildings": ["building", "height", "building:levels", "min_height", "roof:shape", "layer"],
}


def download(name):
    path = f"{RAW}/{name}.json"
    if not os.path.exists(path):
        os.makedirs(RAW, exist_ok=True)
        q = urllib.parse.urlencode({"data": f"[out:json][timeout:300][maxsize:1073741824];{QUERY[name]}out geom qt;"}).encode()
        data = urllib.request.urlopen(urllib.request.Request("https://overpass-api.de/api/interpreter", q, AGENT), timeout=400).read()
        open(path, "wb").write(data)
        time.sleep(10)
    return json.load(open(path))


def line(points):
    """Decimeters from the fixed point: the first corner, then the steps to the next ones."""
    p = np.round(np.array([pdx.metres(g["lat"], g["lon"]) for g in points if g]) * 10).astype(int)
    p = p[np.r_[True, (np.diff(p, axis=0) != 0).any(1)]]
    return np.diff(p, axis=0, prepend=[[0, 0]]).ravel().tolist()


def rings(members):
    """Joins the ways of a relation to rings: [outer or inner, line]."""
    out = []
    for role in ("outer", "inner"):
        left = [m["geometry"] for m in members if m["type"] == "way" and (m["role"] or "outer") == role and m.get("geometry")]
        while left:
            ring = left.pop(0)
            grown = True
            while grown and ring[0] != ring[-1]:
                grown = False
                for i, w in enumerate(left):
                    if ring[-1] in (w[0], w[-1]):
                        ring = ring + (w if w[0] == ring[-1] else w[::-1])[1:]
                        left.pop(i)
                        grown = True
                        break
            out.append([role[0], line(ring)])
    return out


def pack(name):
    raw = download(name)
    out = []
    for e in sorted(raw["elements"], key=lambda e: (e["type"], e["id"])):
        t = {k: v for k, v in e.get("tags", {}).items() if k in KEEP[name]}
        if name == "streets" and t["highway"] in NO_STREET or not t or name == "land" and "building" in e.get("tags", {}):
            continue
        r = {"id": e["type"][0] + str(e["id"]), "t": t}
        if e["type"] == "node":
            r["p"] = line([e])
        elif e["type"] == "way":
            r["p"] = line(e["geometry"])
        else:
            r["r"] = rings(e["members"])
        out.append(r)
    text = json.dumps({"from": "OpenStreetMap contributors, ODbL 1.0", "date": raw["osm3s"]["timestamp_osm_base"], "items": out}, separators=(",", ":"), ensure_ascii=False)
    with open(f"{pdx.FOLDER}/{name}.json.gz", "wb") as f:
        f.write(gzip.compress(text.encode(), 9, mtime=0))
    print(name, len(out), os.path.getsize(f.name) // 1000, "KB")


def heights():
    """One value for each 8 m, corners included, as 16 bits in steps of 1 cm from -50 m."""
    path = f"{RAW}/height.tif"
    w, h = int(pdx.HALF_X * 2 / pdx.STEP) + 1, int(pdx.HALF_Z * 2 / pdx.STEP) + 1
    if not os.path.exists(path):
        half = pdx.STEP / 2       # the server puts a value in the middle of its pixel
        south, west = pdx.degrees(-pdx.HALF_X - half, pdx.HALF_Z + half)
        north, east = pdx.degrees(pdx.HALF_X + half, -pdx.HALF_Z - half)
        q = urllib.parse.urlencode({"bbox": f"{west},{south},{east},{north}", "bboxSR": 4326, "imageSR": 4326, "size": f"{w},{h}", "format": "tiff", "pixelType": "F32",
            "noData": -9999, "noDataInterpretation": "esriNoDataMatchAny", "interpolation": "RSP_BilinearInterpolation",
            "adjustAspectRatio": "false",       # otherwise the server makes the box taller, and the hills do not fit the streets
            "f": "image"})
        url = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage?" + q
        open(path, "wb").write(urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=300).read())
    a = np.array(Image.open(path))
    assert a.shape == (h, w) and a.min() > -50, (a.shape, a.min())
    Image.fromarray(np.round((a + 50) * 100).astype("<u2")).save(f"{pdx.FOLDER}/height.png", optimize=True)
    print("height", a.shape, f"{a.min():.1f} to {a.max():.1f} m", os.path.getsize(f"{pdx.FOLDER}/height.png") // 1000, "KB")


if __name__ == "__main__":
    os.makedirs(pdx.FOLDER, exist_ok=True)
    for n in QUERY:
        pack(n)
    heights()

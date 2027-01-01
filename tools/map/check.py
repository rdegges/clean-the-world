#!/usr/bin/env python3
"""Checks the map data: counts, places that everybody knows, and shapes. With a file name, it also draws the map.

  tools/run python3 tools/map/check.py [map.jpg]"""
import sys, os
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import portland as pdx
import bake

LEAST = {"streets": 45000, "land": 8000, "places": 100, "buildings": 140000}
bad = []


def check(what, ok, seen=""):
    print("ok  " if ok else "FAIL", what, seen)
    if not ok:
        bad.append(what)


def middle(layer, **tags):
    p = [r for _, t, rings in pdx.load(layer) if all(t.get(k) == v for k, v in tags.items()) for _, r in rings]
    return np.concatenate(p).mean(0) if p else np.array([np.nan, np.nan])


for name, least in LEAST.items():
    check(f"{name} are there", len(pdx.load(name)) >= least, len(pdx.load(name)))
x, z = pdx.metres(*pdx.degrees(1234.5, -987.6))
check("places convert there and back", abs(x - 1234.5) < .001 and abs(z + 987.6) < .001)
x, z = middle("streets", name="Burnside Bridge")
check("the Burnside Bridge is 1 km east and 1.5 km south of the fixed point", 500 < x < 1300 and 1300 < z < 1700, f"{x:.0f}, {z:.0f}")
x, z = middle("streets", name="Saint Johns Bridge")
if np.isnan(x):
    x, z = middle("streets", name="St. Johns Bridge")
check("the St. Johns Bridge is in the northwest", -7000 < x < -5500 and -6400 < z < -4500, f"{x:.0f}, {z:.0f}")
g = np.stack(np.meshgrid(np.arange(5800, 7424, 20), np.arange(1800, 4200, 20)), -1).reshape(-1, 2)
top = pdx.height(g[:, 0], g[:, 1]).max()
check("Mount Tabor is a hill of about 195 m", 180 < top < 210, f"{top:.0f} m")
river = [r for _, t, rings in pdx.load("land") if t.get("natural") == "water" for k, r in rings if k == "o"]
check("the river has a surface", max(np.ptp(r[:, 1]) for r in river) > 5000, f"{max(np.ptp(r[:, 1]) for r in river):.0f} m long")
from PIL import Image, ImageDraw
wet = Image.new("1", (pdx.HALF_X // 4 + 1, pdx.HALF_Z // 4 + 1))      # a dot for each 8 m: the middle of the Willamette between downtown and Swan Island
for _, t, rings in pdx.load("land"):
    if t.get("natural") == "water" and t.get("water") == "river" or t.get("natural") == "water" and max(np.ptp(r[:, 1]) for _, r in rings) > 5000:
        for kind, r in rings:
            if len(r) > 2:
                ImageDraw.Draw(wet).polygon([tuple(p) for p in (r + (pdx.HALF_X, pdx.HALF_Z)) / 8], fill=kind == "o")
wet = np.array(wet)
inner = wet.copy()
for _ in range(5):                                                      # 40 m from the shore
    inner[1:-1, 1:-1] = inner[1:-1, 1:-1] & inner[:-2, 1:-1] & inner[2:, 1:-1] & inner[1:-1, :-2] & inner[1:-1, 2:]
j, i = np.nonzero(inner)
level = pdx.height(i * 8 - pdx.HALF_X, j * 8 - pdx.HALF_Z)
flat = np.mean(np.abs(level - np.median(level)) < 1.5)
check("the river is flat, so heights and streets fit each other", len(level) > 20000 and flat > .97, f"{flat:.1%} of {len(level)} points at {np.median(level):.1f} m")
closed = np.mean([np.array_equal(r[0], r[-1]) for _, _, rings in pdx.load("buildings") for _, r in rings])
check("outlines of buildings are closed", closed > .999, f"{closed:.2%}")
tall = [i for i, t, _ in pdx.load("buildings") if t.get("building:levels", "0").isdigit() and int(t.get("building:levels", 0)) > 45]
check("no building has more floors than the tallest one in the city", not tall, tall)
names = {t["name"] for _, t, _ in pdx.load("buildings") if "name" in t}
check("no names of shops or buildings", not names)

# Check what players see as well as the tags. A taller shop floor used to hide the sixth row.
silhouettes = {"w24635906": 21.32, "w25667700": 76.52, "w156423744": 45.}
landmarks = {"w156415912", "w1227505777"} | silhouettes.keys()
check("all landmark outlines are present", landmarks.issubset(i for i, _, _ in pdx.load("buildings")))
for i, t, rings in pdx.load("buildings"):
    if i == "w156415912":
        house = bake.building(i, t, rings[0][1])
        p = house[0]
        check("Tanner Place has two wings around an open courtyard south of Johnson",
              bake.inside((-164, 920), p, 5) and bake.inside((-122, 920), p, 5)
              and not bake.inside((-143, 920), p, 0) and bake.inside((-143, 891), p, 3))
        shape = bake.Shape()
        bake.add_house(shape, house, 0, 0, None)
        faces = np.concatenate(shape.p)
        # Both lit and unlit panes span 2 m upstairs and 2.8 m at street level.
        heights = np.ptp(faces[:, :, 1], axis=1)
        glass = faces[np.isclose(heights, 2.) | np.isclose(heights, 2.8)]
        rows = np.unique(glass[:, :, 1].min(1).round(2))
        check("Tanner Place has six visible floors", len(rows) == 6, len(rows))
    elif i == "w1227505777":
        tower = bake.building(i, t, rings[0][1])
        check("US Bancorp Tower uses its mapped floors and height", tower[1:3] == (42, 163.))
    elif i in silhouettes:
        house = bake.building(i, t, rings[0][1])
        base = pdx.height(*house[0].T).max()
        for mark in (None, 96):
            mesh = bake.Shape()
            bake.add_house(mesh, house, 0, 0, mark)
            points = np.concatenate(mesh.p)
            height = points[:, :, 1].max() - base
            check(f"{i} skyline height (mark {mark})", np.isfinite(np.concatenate(mesh.n)).all()
                  and abs(height - silhouettes[i]) < .01, f"{height:.2f} m")

for mark in (None, 0):
    mesh = bake.Shape()
    bake.fountain(mesh, (0, 0), 0, mark)
    low, _, north, width, height, depth = mesh.surface()["box"]
    check(f"Jamison fountain fits the clearing (mark {mark})",
          -152 < low < low + width < -128 and 819 < north < north + depth < 830)

if len(sys.argv) > 1:
    k = 8                                                  # metres for each pixel, drawn at double size
    w, h = pdx.HALF_X * 2 // k * 2, pdx.HALF_Z * 2 // k * 2
    gx, gz = np.meshgrid(np.linspace(-pdx.HALF_X, pdx.HALF_X, w), np.linspace(-pdx.HALF_Z, pdx.HALF_Z, h))
    y = pdx.height(gx, gz)
    light = np.clip(1 + (np.gradient(y, axis=1) + np.gradient(y, axis=0)) * .25, .72, 1.12)
    img = Image.fromarray((np.array([233, 228, 216]) * light[..., None]).clip(0, 255).astype("u1"))
    d = ImageDraw.Draw(img)
    at = lambda r: [tuple(p) for p in (r + (pdx.HALF_X, pdx.HALF_Z)) / k * 2]
    green, water = (190, 208, 165), (150, 185, 205)
    for want, color in ((lambda t: t.get("natural") == "wood" or t.get("leisure") in ("park", "nature_reserve", "garden") or t.get("landuse") in ("grass", "forest"), green),
            (lambda t: t.get("natural") == "water", water)):
        for _, t, rings in pdx.load("land"):
            if want(t):
                for kind, r in rings:
                    if len(r) > 2 and np.array_equal(r[0], r[-1]):
                        d.polygon(at(r), fill=color if kind == "o" else (233, 228, 216))
    for _, t, rings in pdx.load("buildings"):
        for kind, r in rings:
            if kind == "o" and len(r) > 2:
                d.polygon(at(r), fill=(176, 160, 146))
    for _, t, rings in pdx.load("land"):
        if t.get("railway") in ("rail", "light_rail"):
            d.line(at(rings[0][1]), fill=(130, 120, 130), width=1)
    wide = {"motorway": 6, "trunk": 5, "primary": 4, "secondary": 3, "tertiary": 2, "residential": 1, "unclassified": 1}
    for kind, size in sorted(wide.items(), key=lambda v: v[1]):
        for _, t, rings in pdx.load("streets"):
            if t["highway"] in (kind, kind + "_link"):
                d.line(at(rings[0][1]), fill=(222, 150, 80) if size > 4 else (245, 205, 110) if size > 2 else (255, 255, 255), width=size)
    img.resize((w // 2, h // 2), Image.LANCZOS).save(sys.argv[1], quality=88)

if bad:
    sys.exit(f"{len(bad)} checks failed")
print("MAP DATA PASSED")

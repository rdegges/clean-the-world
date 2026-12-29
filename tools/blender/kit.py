"""Modelling kit. Every model in the game is built from code with these primitives.

Run through:  tools/run blender -b --python-exit-code 1 --python tools/blender/<file>.py -- [names]

Conventions
  * Metres. Z up, FRONT = +Y (becomes -Z in Godot). Origin on the ground unless noted.
  * One material for everything. Per face we store:
      colour RGB = sRGB tint, colour A = baked ambient occlusion
      UV.x = surface layer (paint, rust, ...), UV.y = gloss / emission code (see _code)
  * There are no UV unwraps: the shader maps surfaces triplanar, in object space.
"""
import math
import random
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

LAYERS = ["paint", "rust", "steel", "plastic", "rubber", "concrete", "asphalt", "brick",
          "wood", "cardboard", "fabric", "organic", "dirt", "grass", "sand", "plaster"]
TAU = math.tau
R = math.radians


def rgb(h):
    """'#aabbcc' -> (r, g, b)"""
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def _code(gloss, emit, wake):
    """UV.y: 0..0.49 gloss, 0.5..0.74 always emissive, 0.75..0.99 emissive once the area is healed."""
    if emit > 0:
        return 0.5 + min(emit, 1) * 0.24
    if wake > 0:
        return 0.75 + min(wake, 1) * 0.24
    return min(gloss, 1) * 0.49


class Part:
    def __init__(self, name, pivot=(0, 0, 0), parent=None):
        self.name, self.pivot, self.parent = name, Vector(pivot), parent
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Color")
        self.uv = self.bm.loops.layers.uv.new("UVMap")


class Model:
    def __init__(self, name, seed=1):
        self.name = name
        self.rng = random.Random(f"{name}{seed}")
        self.parts = {}
        self.cur = self.part("Body")
        self.xf = Matrix.Identity(4)
        self.stack = []

    # ---- structure -------------------------------------------------------
    def part(self, name, pivot=(0, 0, 0), parent=None):
        """Switch to a separately movable part. Geometry stays in MODEL space; pivot is its origin."""
        if name not in self.parts:
            self.parts[name] = Part(name, pivot, parent)
        self.cur = self.parts[name]
        return self.cur

    def push(self, loc=(0, 0, 0), rot=(0, 0, 0), scale=1.0):
        """Nest a local frame: everything until pop() is placed relative to it. rot in degrees."""
        self.stack.append(self.xf.copy())
        s = scale if hasattr(scale, "__len__") else (scale,) * 3
        self.xf = self.xf @ Matrix.LocRotScale(Vector(loc), Euler([R(a) for a in rot]), Vector(s))
        return self

    def pop(self):
        self.xf = self.stack.pop()

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.pop()

    # ---- core ------------------------------------------------------------
    def _add(self, bm, loc, rot, mat, color, gloss=0, emit=0, wake=0, vary=0.0, smooth=True):
        m = self.xf @ Matrix.LocRotScale(Vector(loc), Euler([R(a) for a in rot]), None)
        flip = m.determinant() < 0
        p = self.cur
        layer = (LAYERS.index(mat) + .5) / 16
        code = 1 - _code(gloss, emit, wake)
        if vary:
            k = 1 + self.rng.uniform(-vary, vary)
            color = tuple(max(0, min(1, c * k)) for c in color)
        vs = {v: p.bm.verts.new(m @ v.co) for v in bm.verts}
        out = []
        for f in bm.faces:
            vv = [vs[v] for v in f.verts]
            if flip:
                vv.reverse()
            try:
                nf = p.bm.faces.new(vv)
            except ValueError:
                continue
            nf.smooth = smooth
            for l in nf.loops:
                l[p.col] = (*color, 1)
                l[p.uv].uv = (layer, code)
            out.append(nf)
        bm.free()
        return list(vs.values())

    def box(self, size, loc=(0, 0, 0), rot=(0, 0, 0), mat="paint", color=(.7, .7, .7), bevel=.0,
            seg=1, taper=(1, 1), cuts=0, dent=0.0, dent_scale=2.0, **k):
        """Box centred at loc. taper scales the top (x, y). cuts subdivides (needed for dent)."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            t = taper if v.co.z > 0 else (1, 1)
            v.co = Vector((v.co.x * size[0] * t[0], v.co.y * size[1] * t[1], v.co.z * size[2]))
        if bevel:
            b = min(bevel, min(size) * .45)
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=b, segments=seg, profile=.6, affect="EDGES", clamp_overlap=True)
        if cuts:
            bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if e.calc_length() > max(size) * .2],
                                      cuts=cuts, use_grid_fill=True)
        if dent:
            self._dent(bm, dent, dent_scale)
        return self._add(bm, loc, rot, mat, color, **k)

    def cyl(self, r, h, loc=(0, 0, 0), rot=(0, 0, 0), mat="steel", color=(.7, .7, .7), seg=16, r2=None,
            bevel=.0, axis="z", cap=True, dent=0.0, dent_scale=3.0, rings=0, **k):
        """Cylinder / cone centred at loc along axis. r2 = top radius."""
        r2 = r if r2 is None else r2
        prof = [(r + (r2 - r) * i / (rings + 1), -h / 2 + h * i / (rings + 1)) for i in range(rings + 2)]
        if bevel:
            b = min(bevel, h * .45)
            prof[0:1] = [(max(r - b, .0), -h / 2), (r, -h / 2 + b)]
            prof[-1:] = [(r2, h / 2 - b), (max(r2 - b, .0), h / 2)]
        rr = {"z": (0, 0, 0), "x": (0, 90, 0), "y": (-90, 0, 0)}[axis]
        bm = self._lathe_bm(prof, seg, cap)
        if dent:
            self._dent(bm, dent, dent_scale)
        bm.transform(Euler([R(a) for a in rr]).to_matrix().to_4x4())
        return self._add(bm, loc, rot, mat, color, **k)

    def _lathe_bm(self, prof, seg, cap=True, arc=360):
        bm = bmesh.new()
        n = seg if arc == 360 else seg + 1
        rings = []
        for r, z in prof:
            if r < 1e-5:
                rings.append([bm.verts.new((0, 0, z))] * n)
            else:
                rings.append([bm.verts.new((r * math.cos(R(arc) * i / seg), r * math.sin(R(arc) * i / seg), z)) for i in range(n)])
        for a, b in zip(rings, rings[1:]):
            for i in range(seg):
                j = (i + 1) % n
                q = [a[i], a[j], b[j], b[i]]
                u = []
                for v in q:
                    if v not in u:
                        u.append(v)
                if len(u) >= 3:
                    bm.faces.new(u)
        if cap and arc == 360:
            if prof[0][0] > 1e-5:
                bm.faces.new(rings[0][::-1])
            if prof[-1][0] > 1e-5:
                bm.faces.new(rings[-1])
        return bm

    def lathe(self, profile, loc=(0, 0, 0), rot=(0, 0, 0), mat="steel", color=(.7, .7, .7), seg=20, cap=True,
              arc=360, dent=0.0, dent_scale=3.0, **k):
        """Revolve [(radius, z), ...] (bottom to top) around Z."""
        bm = self._lathe_bm(profile, seg, cap, arc)
        if dent:
            self._dent(bm, dent, dent_scale)
        return self._add(bm, loc, rot, mat, color, **k)

    def torus(self, r, t, loc=(0, 0, 0), rot=(0, 0, 0), mat="rubber", color=(.7, .7, .7), seg=24, tseg=8,
              squash=1.0, arc=360, **k):
        """Ring in the XY plane; r = major radius, t = tube radius, squash = tube height factor."""
        prof = [(r + t * math.cos(TAU * i / tseg), t * squash * math.sin(TAU * i / tseg)) for i in range(tseg + 1)]
        bm = self._lathe_bm(prof, seg, False, arc)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
        return self._add(bm, loc, rot, mat, color, **k)

    def ball(self, r, loc=(0, 0, 0), rot=(0, 0, 0), mat="paint", color=(.7, .7, .7), sub=2, dent=0.0,
             dent_scale=2.0, **k):
        """Ico ball. r may be a scalar or (x, y, z). dent makes it an organic blob / rock."""
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1)
        s = r if hasattr(r, "__len__") else (r, r, r)
        for v in bm.verts:
            v.co = Vector((v.co.x * s[0], v.co.y * s[1], v.co.z * s[2]))
        if dent:
            self._dent(bm, dent, dent_scale)
        return self._add(bm, loc, rot, mat, color, **k)

    def tube(self, pts, r=.02, mat="rubber", color=(.3, .3, .3), seg=6, smooth_path=True, closed=False, **k):
        """Pipe / cable / hose through points. r may be a list, one per input point."""
        pts = [Vector(p) for p in pts]
        rs = list(r) if hasattr(r, "__len__") else [r] * len(pts)
        if smooth_path and len(pts) > 2:
            np_, nr = [], []
            n = len(pts)
            for i in range(n - 1 + (1 if closed else 0)):
                p0, p1, p2, p3 = (pts[(i + d) % n] if closed else pts[max(0, min(n - 1, i + d))] for d in (-1, 0, 1, 2))
                for s in range(4):
                    t = s / 4
                    np_.append(.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
                    nr.append(rs[i % n] * (1 - t) + rs[(i + 1) % n] * t)
            if not closed:
                np_.append(pts[-1]); nr.append(rs[-1])
            pts, rs = np_, nr
        bm = bmesh.new()
        rings = []
        up = Vector((0, 0, 1))
        for i, p in enumerate(pts):
            a = pts[i - 1] if i or closed else p
            b = pts[(i + 1) % len(pts)] if i < len(pts) - 1 or closed else p
            d = (b - a).normalized() if (b - a).length > 1e-9 else Vector((0, 0, 1))
            s = d.cross(up)
            if s.length < .05:
                s = d.cross(Vector((1, 0, 0)))
            s.normalize()
            u = s.cross(d)
            up = u
            rings.append([bm.verts.new(p + (s * math.cos(TAU * j / seg) + u * math.sin(TAU * j / seg)) * rs[i]) for j in range(seg)])
        pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
        for a, b in pairs:
            for j in range(seg):
                bm.faces.new([a[(j + 1) % seg], a[j], b[j], b[(j + 1) % seg]])
        if not closed:
            bm.faces.new(rings[0])
            bm.faces.new(rings[-1][::-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        return self._add(bm, (0, 0, 0), (0, 0, 0), mat, color, **k)

    def beam(self, a, b, w=.1, h=None, mat="steel", color=(.6, .6, .6), **k):
        """Rectangular bar from point a to point b."""
        a, b = Vector(a), Vector(b)
        d = b - a
        q = d.to_track_quat("Z", "Y").to_euler()
        return self.box((w, h or w, d.length), (a + b) / 2, [math.degrees(x) for x in q], mat, color, **k)

    def prism(self, poly, h, loc=(0, 0, 0), rot=(0, 0, 0), mat="paint", color=(.7, .7, .7), bevel=.0, scale_top=1.0,
              cuts=0, dent=0.0, dent_scale=2.0, seg=1, **k):
        """Extrude a 2D polygon [(x, y), ...] by h along +Z (centred). Rotate (90, 0, 0) for profiles in XZ."""
        bm = bmesh.new()
        lo = [bm.verts.new((x, y, -h / 2)) for x, y in poly]
        hi = [bm.verts.new((x * scale_top, y * scale_top, h / 2)) for x, y in poly]
        n = len(poly)
        bm.faces.new(lo[::-1])
        bm.faces.new(hi)
        for i in range(n):
            bm.faces.new([lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=seg, profile=.6, affect="EDGES", clamp_overlap=True)
        if cuts:
            bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
            bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
        if dent:
            self._dent(bm, dent, dent_scale)
        return self._add(bm, loc, rot, mat, color, **k)

    def sheet(self, w, d, loc=(0, 0, 0), rot=(0, 0, 0), mat="cardboard", color=(.7, .7, .7), n=6, wave=.05,
              thick=.006, wave_scale=3.0, **k):
        """Thin crumpled sheet: paper, tarp, torn metal."""
        bm = bmesh.new()
        bmesh.ops.create_grid(bm, x_segments=n, y_segments=n, size=.5)
        o = Vector([self.rng.uniform(-50, 50) for _ in range(3)])
        for v in bm.verts:
            v.co = Vector((v.co.x * w, v.co.y * d, 0))
            v.co.z += noise.noise(v.co * wave_scale + o) * wave * 2
        r = bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thick)
        return self._add(bm, loc, rot, mat, color, **k)

    def hull(self, pts, loc=(0, 0, 0), rot=(0, 0, 0), mat="concrete", color=(.7, .7, .7), bevel=0, **k):
        bm = bmesh.new()
        for p in pts:
            bm.verts.new(p)
        res = bmesh.ops.convex_hull(bm, input=bm.verts[:])
        bmesh.ops.delete(bm, geom=[g for g in res["geom_interior"] if isinstance(g, bmesh.types.BMVert)], context="VERTS")
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES", clamp_overlap=True)
        return self._add(bm, loc, rot, mat, color, **k)

    def rock(self, r, loc=(0, 0, 0), mat="concrete", color=(.6, .6, .6), n=14, **k):
        """Angular rubble chunk."""
        s = r if hasattr(r, "__len__") else (r, r, r)
        g = self.rng
        pts = []
        for _ in range(n):
            v = Vector((g.gauss(0, 1), g.gauss(0, 1), g.gauss(0, 1))).normalized() * g.uniform(.8, 1)
            pts.append((v.x * s[0], v.y * s[1], v.z * s[2]))
        return self.hull(pts, loc, (0, 0, 0), mat, color, **k)

    def poly(self, verts, faces, mat="paint", color=(.7, .7, .7), loc=(0, 0, 0), rot=(0, 0, 0), smooth=False,
             two_sided=False, **k):
        """Raw mesh escape hatch. Faces must be wound counter-clockwise seen from outside."""
        if two_sided:
            self.poly(verts, [f[::-1] for f in faces], mat, color, loc, rot, smooth, **k)
        bm = bmesh.new()
        vs = [bm.verts.new(v) for v in verts]
        for f in faces:
            bm.faces.new([vs[i] for i in f])
        return self._add(bm, loc, rot, mat, color, smooth=smooth, **k)

    def _dent(self, bm, amt, sc):
        o = Vector([self.rng.uniform(-50, 50) for _ in range(3)])
        for v in bm.verts:
            v.co += noise.noise_vector(v.co * sc + o) * amt

    def warp(self, fn, part=None):
        """Apply fn(Vector) -> Vector to all vertices so far of a part (default: current)."""
        for v in (self.parts[part] if part else self.cur).bm.verts:
            v.co = fn(v.co)

    def crush(self, amt, sc=2.0, part=None, floor=True):
        """Noise-dent everything built so far. Fine geometry needs `cuts` to bend nicely."""
        o = Vector([self.rng.uniform(-50, 50) for _ in range(3)])
        for v in (self.parts[part] if part else self.cur).bm.verts:
            v.co += noise.noise_vector(v.co * sc + o) * amt
            if floor:
                v.co.z = max(v.co.z, 0)

    # ---- architecture ----------------------------------------------------
    def wall(self, w, h, nx, ny, loc=(0, 0, 0), rot=(0, 0, 0), mat="plaster", color=(.6, .58, .54),
             win=(.6, .62), depth=.22, frame=(.16, .16, .16), glass=(.05, .065, .07), broken=.35, boarded=.12,
             lit=.25, sill=True, base=0.0, top=.0, lit_color=(1, .74, .42), frames=True, skip=None, rooms=False):
        """Facade in the local XZ plane, facing +Y, bottom-left at loc, with nx * ny REAL recessed windows.

        win = window size as a fraction of its cell. base/top = blank bands (m) below/above.
        broken / boarded / lit = share of windows that are smashed, boarded up, or that light up
        again once the area has healed. skip(ix, iy) -> True leaves that cell blank.
        """
        g = self.rng
        self.push(loc, rot)
        cw, ch = w / nx, (h - base - top) / ny
        ww, wh = cw * win[0], ch * win[1]
        V, F = [], []

        def quad(a, b, c, d):
            i = len(V)
            V.extend([a, b, c, d])
            F.append([i, i + 1, i + 2, i + 3])

        def flat(x0, z0, x1, z1, y=0):
            if x1 - x0 > 1e-4 and z1 - z0 > 1e-4:
                quad((x1, y, z0), (x0, y, z0), (x0, y, z1), (x1, y, z1))
        flat(0, 0, w, base)
        flat(0, h - top, w, h)
        gl = {"glass": [], "void": [], "lit": [], "board": []}
        for iy in range(ny):
            z = base + iy * ch
            z0, z1 = z + (ch - wh) * .55, z + (ch - wh) * .55 + wh
            flat(0, z, w, z0)
            flat(0, z1, w, z + ch)
            for ix in range(nx):
                x = ix * cw
                x0, x1 = x + (cw - ww) / 2, x + (cw + ww) / 2
                if skip and skip(ix, iy):
                    flat(x, z0, x + cw, z1)
                    continue
                flat(x, z0, x0, z1)
                flat(x1, z0, x + cw, z1)
                d = -depth
                quad((x0, 0, z0), (x1, 0, z0), (x1, d, z0), (x0, d, z0))
                quad((x1, 0, z1), (x0, 0, z1), (x0, d, z1), (x1, d, z1))
                quad((x0, 0, z1), (x0, 0, z0), (x0, d, z0), (x0, d, z1))
                quad((x1, 0, z0), (x1, 0, z1), (x1, d, z1), (x1, d, z0))
                t = g.random()
                kind = "void" if t < broken else "board" if t < broken + boarded else "lit" if t < broken + boarded + lit else "glass"
                gl[kind].append((x0, z0, x1, z1))
                if sill:
                    self.box((ww + .12, .14, .07), ((x0 + x1) / 2, .04, z0 - .02), mat=mat, color=[c * .85 for c in color], smooth=False)
                if frames and kind != "board":
                    self.box((.05, .05, wh), ((x0 + x1) / 2, d + .05, (z0 + z1) / 2), mat="steel", color=frame, smooth=False)
                    self.box((ww, .05, .05), ((x0 + x1) / 2, d + .05, z0 + wh * .5), mat="steel", color=frame, smooth=False)
        self.poly(V, F, mat, color)
        for kind, lst in gl.items():
            if not lst:
                continue
            V, F = [], []
            for x0, z0, x1, z1 in lst:
                quad((x1, -depth, z0), (x0, -depth, z0), (x0, -depth, z1), (x1, -depth, z1))
            if rooms and kind in ("glass", "lit"):
                # Recessed rooms behind the mullions. Keep the shell inside
                # the wall cell so neighbouring corner windows don't intersect.
                for x0, z0, x1, z1 in lst:
                    x, z = (x0 + x1) / 2, (z0 + z1) / 2
                    glow = .29 if kind == "lit" else 0
                    shade = lit_color if glow else (.13, .18, .22)
                    reach = min(.95, (cw - ww) / 2 + .16)
                    back = -depth - reach
                    self.box((ww+.1, .06, wh+.1), (x, back, z), mat="plastic", color=shade, wake=glow)
                    for side in (-1, 1):
                        self.box((.04, reach, wh), (x+side*(ww/2+.02), back+reach/2, z),
                                 mat="plastic", color=shade, wake=glow*.47)
                        self.box((ww+.1, reach, .04), (x, back+reach/2, z+side*(wh/2+.02)),
                                 mat="plastic", color=shade, wake=glow*(.7 if side > 0 else .16))
                    roll = .5 + .5 * math.sin(73*x + 27*z)
                    if roll > .22:
                        drop = wh * (.12 + .5 * roll**3)
                        self.box((ww, .04, drop), (x, -depth-.09, z1-drop/2),
                                 mat="fabric", color=(.52, .43, .32), wake=glow*.55)
                        self.box((ww, .055, .035), (x, -depth-.09, z1-drop), color=frame)
                    if glow:
                        self.cyl(.012, .55, (x, back+.32, z1-.275), color=frame, seg=5)
                        self.cyl(.20, .19, (x, back+.32, z1-.61), r2=.075, color=lit_color, wake=1, seg=10)
            elif kind == "glass":
                self.poly(V, F, "plastic", glass, gloss=.85)
            elif kind == "void":
                self.poly(V, F, "concrete", (.02, .02, .022))
            elif kind == "lit":
                self.poly(V, F, "plastic", lit_color, wake=.6)
            else:
                self.poly(V, F, "wood", (.62, .55, .46))
                for x0, z0, x1, z1 in lst:
                    self.box((x1 - x0 + .16, .05, .2), ((x0 + x1) / 2, .02, z0 + (z1 - z0) * g.uniform(.25, .75)),
                             (0, g.uniform(-14, 14), 0), "wood", (.7, .62, .5), vary=.2, smooth=False)
        self.pop()

    def building(self, w, d, h, nx, nd, ny, loc=(0, 0, 0), rot=0, mat="plaster", color=(.6, .58, .54),
                 cornice=.35, roof_junk=True, ruin=0.0, **k):
        """Rectangular block, centred on loc, four real facades, parapet, optional collapsed top corner."""
        self.push(loc, (0, 0, rot))
        self.wall(w, h, nx, ny, (-w / 2, d / 2, 0), mat=mat, color=color, **k)
        self.wall(w, h, nx, ny, (w / 2, -d / 2, 0), (0, 0, 180), mat=mat, color=color, **k)
        self.wall(d, h, nd, ny, (w / 2, d / 2, 0), (0, 0, -90), mat=mat, color=color, **k)
        self.wall(d, h, nd, ny, (-w / 2, -d / 2, 0), (0, 0, 90), mat=mat, color=color, **k)
        dk = [c * .8 for c in color]
        self.box((w, d, .2), (0, 0, h - .1), mat="asphalt", color=(.5, .5, .5))
        if cornice:
            for sx, sy, px, py in ((w + cornice, cornice, 0, d / 2), (w + cornice, cornice, 0, -d / 2),
                                   (cornice, d + cornice, w / 2, 0), (cornice, d + cornice, -w / 2, 0)):
                self.box((sx, sy, cornice * 1.6), (px, py, h + cornice * .3), mat=mat, color=dk, bevel=.04)
        if roof_junk:
            g = self.rng
            for _ in range(max(1, int(w * d / 60))):
                x, y = g.uniform(-.35, .35) * w, g.uniform(-.35, .35) * d
                t = g.random()
                if t < .5:
                    self.ac_unit((x, y, h), g.uniform(0, 360))
                elif t < .8:
                    self.cyl(.12, 1.6, (x, y, h + .8), color=(.5, .45, .4), seg=8)
                else:
                    self.water_tank((x, y, h))
        self.pop()

    def ac_unit(self, loc, yaw=0):
        with self.push(loc, (0, 0, yaw)):
            self.box((1.5, 1.0, .9), (0, 0, .55), mat="paint", color=(.55, .55, .52), bevel=.03)
            self.cyl(.36, .08, (0, 0, 1.02), color=(.25, .25, .25), seg=12)

    def water_tank(self, loc, s=1.0):
        with self.push(loc, scale=s):
            for x, y in ((-.7, -.7), (.7, -.7), (.7, .7), (-.7, .7)):
                self.box((.12, .12, 1.6), (x, y, .8), mat="rust", color=(.6, .5, .4))
            self.cyl(1.15, 2.0, (0, 0, 2.6), mat="wood", color=(.6, .5, .4), seg=14)
            self.cyl(1.3, .8, (0, 0, 4.0), mat="rust", color=(.5, .4, .35), seg=14, r2=.05)

    def truss(self, a, b, w=1.0, h=1.0, bays=8, t=.12, mat="steel", color=(.5, .5, .5), **k):
        """Lattice girder from a to b."""
        a, b = Vector(a), Vector(b)
        d = (b - a)
        q = d.to_track_quat("Y", "Z")
        s, u = q @ Vector((1, 0, 0)), q @ Vector((0, 0, 1))
        c = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        p = lambda i, f: a + d * f + s * (c[i][0] * w / 2) + u * (c[i][1] * h / 2)
        for i in range(4):
            self.beam(p(i, 0), p(i, 1), t, mat=mat, color=color, smooth=False, **k)
        for n in range(bays):
            f0, f1 = n / bays, (n + 1) / bays
            for i in range(4):
                j = (i + 1) % 4
                x, y = (i, j) if n % 2 else (j, i)
                self.beam(p(x, f0), p(y, f1), t * .6, mat=mat, color=color, smooth=False, **k)
            self.beam(p(0, f1), p(1, f1), t * .6, mat=mat, color=color, smooth=False, **k)
            self.beam(p(2, f1), p(3, f1), t * .6, mat=mat, color=color, smooth=False, **k)

    def text(self, s, size=1.0, depth=.08, loc=(0, 0, 0), rot=(0, 0, 0), mat="paint", color=(.8, .8, .8),
             align="CENTER", **k):
        """Extruded lettering, standing in the XZ plane and readable when looking along -Y at its front (+Y)."""
        cu = bpy.data.curves.new("t", "FONT")
        cu.body, cu.size, cu.extrude, cu.align_x, cu.align_y = s, size, depth / 2, align, "CENTER"
        cu.resolution_u = 3
        ob = bpy.data.objects.new("t", cu)
        bpy.context.scene.collection.objects.link(ob)
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        bm = bmesh.new()
        bm.from_mesh(me)
        bpy.data.objects.remove(ob)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)
        bm.transform(Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "X"))
        return self._add(bm, loc, rot, mat, color, smooth=False, **k)

    # ---- output ----------------------------------------------------------
    def tris(self):
        return sum(sum(len(f.verts) - 2 for f in p.bm.faces) for p in self.parts.values())

    def _bake_ao(self, p, tree, rays, dist, ground, floor=0.0):
        g = random.Random(7)
        dirs = []
        for i in range(rays):
            z = (i + .5) / rays
            a = i * 2.399963
            s = math.sqrt(1 - z * z)
            dirs.append(Vector((s * math.cos(a), s * math.sin(a), z)))
        for v in p.bm.verts:
            groups = {}
            for l in v.link_loops:
                n = l.face.normal
                groups.setdefault((round(n.x, 1), round(n.y, 1), round(n.z, 1)), []).append(l)
            for ls in groups.values():
                n = ls[0].face.normal
                if n.length < .5:
                    continue
                c = ls[0].face.calc_center_median()
                org = v.co.lerp(c, .06) + n * .004 * max(1, dist)
                q = Vector((0, 0, 1)).rotation_difference(n)
                hit = 0
                for d in dirs:
                    w = q @ d
                    r = tree.ray_cast(org, w, dist)
                    if r[0] is not None:
                        hit += 1 - r[3] / dist * .7
                    elif ground and w.z < -.05 and org.z / -w.z < dist:
                        hit += .8 * (1 - org.z / -w.z / dist)
                ao = max(floor, 1 - hit / rays * 1.15)
                for l in ls:
                    x = l[p.col]
                    l[p.col] = (x[0], x[1], x[2], ao)

    def export(self, path, ao=True, ao_dist=None, rays=20, ground=True, angle=38, weighted=True, ao_floor=0.0):
        """ao_floor keeps large faces with tucked-in corners from going black."""
        bpy.ops.wm.read_factory_settings(use_empty=True)
        allb = [v.co for p in self.parts.values() for v in p.bm.verts]
        ext = max((max(c[i] for c in allb) - min(c[i] for c in allb)) for i in range(3))
        ao_dist = ao_dist or min(max(ext * .3, .05), 4.0)
        mat = bpy.data.materials.new("surf")
        obs = {}
        for p in self.parts.values():
            if not p.bm.faces:
                bmesh.ops.create_vert(p.bm, co=p.pivot)
            p.bm.normal_update()
        if ao:
            for p in self.parts.values():
                if p.bm.faces:
                    self._bake_ao(p, BVHTree.FromBMesh(p.bm), rays, ao_dist, ground, ao_floor)
        for n, p in self.parts.items():
            piv = p.pivot
            for v in p.bm.verts:
                v.co -= piv
            me = bpy.data.meshes.new(n)
            p.bm.to_mesh(me)
            me.materials.append(mat)
            me.set_sharp_from_angle(angle=R(angle))
            ob = bpy.data.objects.new(n, me)
            me.color_attributes.active_color_index = 0
            me.color_attributes.render_color_index = 0
            bpy.context.scene.collection.objects.link(ob)
            if weighted and p.bm.faces:
                ob.modifiers.new("wn", "WEIGHTED_NORMAL").keep_sharp = True
            obs[n] = ob
        for n, p in self.parts.items():
            par = p.parent
            obs[n].location = p.pivot - (self.parts[par].pivot if par else Vector())
            if par:
                obs[n].parent = obs[par]
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                                  export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                                  export_animations=False, export_materials="PLACEHOLDER")
        print(f"MODEL {self.name}: {self.tris()} tris, {len(self.parts)} parts, extent {ext:.2f} m")


def main(registry, outdir):
    """registry: {name: builder() -> Model}. Command line names after -- limit what is built."""
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for n, fn in registry.items():
        if want and not any(n == w or (w.endswith("*") and n.startswith(w[:-1])) for w in want):
            continue
        m = fn()
        opts = getattr(m, "export_opts", {})
        m.export(f"{outdir}/{n}.glb", **opts)

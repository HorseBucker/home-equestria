"""Canterlot's blockout meshes (blockout.py meshes): out/blockout.json for build_blockout.gd.

Reads canterlot_plan.json, out/pieces.json and the terrain build_mountain.py made (out/terrain_h.npy). Every mesh
is in world metres, its triangles wound counter-clockwise about their normals (build_blockout.gd turns them for
Godot), grouped by material so the whole of it is a handful of draw calls:

  grass     the castle's and the Lower crescent's tops off the mountain (the city's ground)
  stone     pony-made masonry that casts shadows and is walked on: the pieces' paving, rims and undersides (the
            bowls), the walls' bodies, the retaining walls under the city's edge, gates, towers, bridges' decks
  trim      small masonry, no shadows: merlons, balustrades, parapets, stair flights and the amphitheater's steps
  roof      the towers' spires
  water     rivers, pools and the lake (their own collision layer, as world_water.gd's)
  falls     every waterfall and overflow, as a sheet (no collision, no shadow)
  ramps     collision only, invisible: smooth slopes under the stair flights and the amphitheater's seats
"""
import json
import math
import os

import numpy as np
import shapely
from scipy import ndimage
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import nearest_points, polygonize, unary_union

import blockout as B

HERE, OUT, CITY = B.HERE, B.OUT, B.CITY
GROUPS = {"grass": dict(collide=True, shadow=True), "stone": dict(collide=True, shadow=True),
          "trim": dict(collide=True, shadow=False), "steps": dict(collide=False, shadow=False),
          "roof": dict(collide=True, shadow=True), "water": dict(collide=False, shadow=False),
          "falls": dict(collide=False, shadow=False), "ramps": dict(collide=True, shadow=False, hidden=True)}
SKIRT = 45.0                      # m: the retaining wall under the city's edge, below its ground
BALUSTRADE = 1.1                  # m: a railing's height (the planner's 6 m default is a wall's)


class Mesh:
    def __init__(self):
        self.v, self.n, self.uv, self.i = [], [], [], []

    def tri(self, a, b, c, want, uv=None, normals=None):
        """A triangle; `want` the side its face should look to (a vector), or None to keep the winding."""
        a, b, c = np.asarray(a, float), np.asarray(b, float), np.asarray(c, float)
        nrm = np.cross(b - a, c - a); ln = np.linalg.norm(nrm)
        if ln < 1e-9: return
        if want is not None and np.dot(nrm, want) < 0:
            b, c = c, b; nrm = -nrm
            if uv is not None: uv = [uv[0], uv[2], uv[1]]
            if normals is not None: normals = [normals[0], normals[2], normals[1]]
        k = len(self.v)
        self.v += [a, b, c]
        self.n += list(normals) if normals is not None else [nrm / ln] * 3
        self.uv += list(uv) if uv is not None else [(0.0, 0.0)] * 3
        self.i += [k, k + 1, k + 2]

    def quad(self, a, b, c, d, want, uv=None):
        self.tri(a, b, c, want, None if uv is None else [uv[0], uv[1], uv[2]])
        self.tri(a, c, d, want, None if uv is None else [uv[0], uv[2], uv[3]])

    def count(self):
        return len(self.i) // 3


M = {k: Mesh() for k in GROUPS}


# ============================================================ the terrain, sampled ============================================================
H = np.load(os.path.join(OUT, "terrain_h.npy")).astype(np.float64)
LV = np.load(os.path.join(OUT, "terrain_level.npy")).astype(np.float64)
TM = json.load(open(os.path.join(OUT, "terrain_h.json")))
TX0, TZ0 = TM["origin"]; TS = TM["step"]


def terrain(x, z):
    x, z = np.atleast_1d(np.asarray(x, float)), np.atleast_1d(np.asarray(z, float))
    return ndimage.map_coordinates(H, [(z - TZ0) / TS, (x - TX0) / TS], order=1, mode="nearest")


def level(x, z):
    x, z = np.atleast_1d(np.asarray(x, float)), np.atleast_1d(np.asarray(z, float))
    return ndimage.map_coordinates(LV, [(z - TZ0) / TS, (x - TX0) / TS], order=0, mode="nearest")


plan = B.load_plan()
PC = json.load(open(os.path.join(OUT, "pieces.json")))
F = B.poly(plan["greens"][0]["points"])
CELLS = []                                    # (polygon, height, piece kind) of every piece's cell
for pc in PC["pieces"]:
    for c in pc["cells"]:
        CELLS.append((Polygon(c["polygon"], c.get("holes", [])).buffer(0), c["height"], pc["kind"]))
TREE = shapely.STRtree([c[0] for c in CELLS])


def ground(x, z):
    """What stands at a point: a piece's top if one is there (the highest), else the terrain."""
    g = float(terrain(x, z)[0]); best = None
    for k in TREE.query(Point(x, z)):
        if CELLS[k][0].covers(Point(x, z)): best = CELLS[k][1] if best is None else max(best, CELLS[k][1])
    return best if best is not None else g


# ============================================================ the pieces ============================================================
def tiles_of(face):
    """A face cut on the GRID: the tiles share their edges exactly, so a mesh over them has no cracks."""
    minx, minz, maxx, maxz = face.bounds
    out = []
    for gx in np.arange(math.floor(minx / B.GRID) * B.GRID, maxx, B.GRID):
        for gz in np.arange(math.floor(minz / B.GRID) * B.GRID, maxz, B.GRID):
            t = face.intersection(box(gx, gz, gx + B.GRID, gz + B.GRID))
            out += [p for p in B.parts(t, 1e-4)]
    return out


def piece_mesh(pc):
    kind = pc["kind"]
    lip, keel, deepest = PC["support"][kind]
    cells = [(Polygon(c["polygon"], c.get("holes", [])).buffer(0), float(c["height"])) for c in pc["cells"]]
    U = unary_union([c for c, _ in cells])
    # one noded set of faces (neighbouring cells share their vertices), each densified the same way
    lines = unary_union([c.boundary for c, _ in cells])
    faces = []
    for f in polygonize(lines):
        rp = f.representative_point()
        hs = [h for c, h in cells if c.covers(rp)]
        if not hs: continue
        faces.append((f.segmentize(B.SEG), min(hs)))
    key = lambda p: (round(p[0], 3), round(p[1], 3))
    tris = []                                                  # (2D vertex keys, height)
    for f, h in faces:
        for t in tiles_of(f):
            for tr in B.parts(shapely.constrained_delaunay_triangles(t), 1e-5):
                cs = list(tr.exterior.coords)[:3]
                tris.append(([key(p) for p in cs], h))
    verts = sorted({k for t, _ in tris for k in t})
    vid = {k: i for i, k in enumerate(verts)}
    XY = np.array(verts)
    h_low = np.full(len(verts), np.inf)
    for t, h in tris:
        for k in t: h_low[vid[k]] = min(h_low[vid[k]], h)
    under = B.underside(pc, XY, PC["pieces"])
    under = np.minimum(under, h_low - min(lip, 1.0))
    # (no hugging the rock: build_mountain.py carves the rock to this same underside, and a rim sampled on the 2 m
    #  terrain beside it was pulled up at some vertices and not others: a row of teeth)
    top_group = "grass" if B.TOP_MAT.get(kind) == "grass" else ("steps" if kind == "amph" else "stone")
    # tops and the underside
    vn = np.zeros((len(verts), 3))
    under_tris = []
    for t, h in tris:
        a, b, c = [np.array([vid[k] for k in t])][0]
        P3 = [np.array([XY[j, 0], h, XY[j, 1]]) for j in (a, b, c)]
        M[top_group].tri(*P3, want=(0, 1, 0))
        Q3 = [np.array([XY[j, 0], under[j], XY[j, 1]]) for j in (a, b, c)]
        nn = np.cross(Q3[1] - Q3[0], Q3[2] - Q3[0])
        if nn[1] > 0: nn = -nn; b, c = c, b
        for j in (a, b, c): vn[j] += nn
        under_tris.append((a, b, c))
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-9)
    for a, b, c in under_tris:
        M["stone"].tri(*[np.array([XY[j, 0], under[j], XY[j, 1]]) for j in (a, b, c)], want=(0, -1, 0),
                       normals=[vn[a], vn[b], vn[c]])
    # the edges: once-used (the piece's rim: a face down to the underside), or between two heights (a step)
    edges = {}
    for t, h in tris:
        cen = np.mean([vid[k] for k in t])
        for p, q in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            e = (min(vid[p], vid[q]), max(vid[p], vid[q]))
            edges.setdefault(e, []).append((h, np.mean(XY[[vid[k] for k in t]], 0)))
    for (p, q), uses in edges.items():
        A, Bv = XY[p], XY[q]
        if len(uses) == 1:
            h, cen = uses[0]
            mid = (A + Bv) / 2; out = mid - cen; out = np.array([out[0], 0, out[1]])
            M["stone"].quad([A[0], h, A[1]], [Bv[0], h, Bv[1]], [Bv[0], under[q], Bv[1]], [A[0], under[p], A[1]], want=out)
        elif len(uses) == 2 and abs(uses[0][0] - uses[1][0]) > 0.01:
            (h1, c1), (h2, c2) = sorted(uses, key=lambda u: u[0])
            mid = (A + Bv) / 2; toward_low = c1 - mid
            M["trim" if kind == "amph" else "stone"].quad([A[0], h1, A[1]], [Bv[0], h1, Bv[1]], [Bv[0], h2, Bv[1]], [A[0], h2, A[1]],
                                                       want=np.array([toward_low[0], 0, toward_low[1]]))
    if kind == "amph":                                       # the seats walked as a smooth slope
        amph_ramp(pc, U)
    if kind in ("basin", "amph", "castle"):                  # its pier: on down from its bowl into the rock
        pier(U, XY, under)
    return len(tris)


def pier(U, XY, under):
    """A tapered masonry pier from a bowl's lowest point down into the rock below it (the painting's bowls stand on
    their supports; none floats)."""
    k = int(np.argmin(under)); c = XY[k]
    inr = max(4.0, float(U.centroid.distance(U.boundary)) if U.contains(U.centroid) else 6.0)
    r_top = max(3.0, 0.22 * inr); r_bot = r_top * 1.6
    y_top = float(under[k]) + 2.0
    ring = [c + np.array([math.cos(2 * math.pi * i / 16), math.sin(2 * math.pi * i / 16)]) for i in range(16)]
    y_rock = min(float(terrain(*(c + (p - c) * r_bot))[0]) for p in ring) - 4.0
    if y_top - y_rock < 2.0: return
    for i in range(16):
        p, q = ring[i] - c, ring[(i + 1) % 16] - c
        a_t, b_t = c + p * r_top, c + q * r_top; a_b, b_b = c + p * r_bot, c + q * r_bot
        out = (p + q) / 2
        M["stone"].quad([a_b[0], y_rock, a_b[1]], [b_b[0], y_rock, b_b[1]], [b_t[0], y_top, b_t[1]], [a_t[0], y_top, a_t[1]],
                        want=np.array([out[0], 0.1, out[1]]))


def amph_ramp(pc, U):
    hs = [c["height"] for c in pc["cells"]]
    lo, hi = min(hs), max(hs)
    # heights from the cells' own rings: a vertex takes the mean of the cells it touches
    cells = [(Polygon(c["polygon"], c.get("holes", [])).buffer(0), c["height"]) for c in pc["cells"]]
    for t in tiles_of(U.segmentize(B.SEG)):
        for tr in B.parts(shapely.constrained_delaunay_triangles(t), 1e-5):
            P3 = []
            for x, z in list(tr.exterior.coords)[:3]:
                near = [h for c, h in cells if c.distance(Point(x, z)) < 0.05]
                P3.append([x, (np.mean(near) if near else lo) - 0.15, z])
            M["ramps"].tri(*P3, want=(0, 1, 0))


# ============================================================ walls, the retaining wall, gates, towers, bridges ============================================================
def densify(pts, step):
    out = [np.asarray(pts[0], float)]
    for a, b in zip(pts, pts[1:]):
        a, b = np.asarray(a, float), np.asarray(b, float)
        n = max(1, int(math.ceil(np.linalg.norm(b - a) / step)))
        out += [a + (b - a) * (k / n) for k in range(1, n + 1)]
    return np.array(out)


def offsets(P, half):
    """Left and right of a polyline, mitred at its joints."""
    d = np.zeros_like(P)
    d[1:-1] = P[2:] - P[:-2]; d[0] = P[1] - P[0]; d[-1] = P[-1] - P[-2]
    d /= np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
    nrm = np.stack([-d[:, 1], d[:, 0]], 1)
    return P + nrm * half, P - nrm * half, nrm


def extrude(group, P, half, base, top, closed=False):
    """A wall along polyline P (x, z), `half` its half thickness, base/top heights per point."""
    L, R, nrm = offsets(P, half)
    n = len(P)
    for k in range(n - 1):
        out_l = np.array([nrm[k, 0], 0, nrm[k, 1]])
        M[group].quad([L[k, 0], base[k], L[k, 1]], [L[k + 1, 0], base[k + 1], L[k + 1, 1]], [L[k + 1, 0], top[k + 1], L[k + 1, 1]], [L[k, 0], top[k], L[k, 1]], want=out_l)
        M[group].quad([R[k, 0], base[k], R[k, 1]], [R[k + 1, 0], base[k + 1], R[k + 1, 1]], [R[k + 1, 0], top[k + 1], R[k + 1, 1]], [R[k, 0], top[k], R[k, 1]], want=-out_l)
        M[group].quad([L[k, 0], top[k], L[k, 1]], [L[k + 1, 0], top[k + 1], L[k + 1, 1]], [R[k + 1, 0], top[k + 1], R[k + 1, 1]], [R[k, 0], top[k], R[k, 1]], want=(0, 1, 0))
    for k, s in ((0, -1), (n - 1, 1)):                        # end caps
        d = P[k] - P[k - s] if 0 <= k - s < n else np.array([1.0, 0])
        d = d / max(np.linalg.norm(d), 1e-9)
        M[group].quad([L[k, 0], base[k], L[k, 1]], [R[k, 0], base[k], R[k, 1]], [R[k, 0], top[k], R[k, 1]], [L[k, 0], top[k], L[k, 1]], want=np.array([d[0], 0, d[1]]))


def box_mesh(group, c, along, half_l, half_w, y0, y1):
    """An upright box centred on c (x, z), its long axis `along`."""
    a = np.asarray(along, float); a /= np.linalg.norm(a); n = np.array([-a[1], a[0]])
    corners = [c + a * sl * half_l + n * sw * half_w for sl, sw in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in range(4):
        p, q = corners[k], corners[(k + 1) % 4]
        mid = (p + q) / 2 - c
        M[group].quad([p[0], y0, p[1]], [q[0], y0, q[1]], [q[0], y1, q[1]], [p[0], y1, p[1]], want=np.array([mid[0], 0, mid[1]]))
    M[group].quad(*[[p[0], y1, p[1]] for p in corners], want=(0, 1, 0))
    M[group].quad(*[[p[0], y0, p[1]] for p in corners], want=(0, -1, 0))


def stand_level(x, z):
    """The level of what a wall stands in at a point: a piece's top there, else the city district's level (or NaN)."""
    best = None
    for k in TREE.query(Point(x, z)):
        if CELLS[k][0].covers(Point(x, z)) and CELLS[k][2] not in ("trough",): best = CELLS[k][1] if best is None else max(best, CELLS[k][1])
    if best is not None: return best
    for g, lv in GROUND_DISTRICTS:
        if g.covers(Point(x, z)): return lv
    return np.nan


def walls():
    n_mer = 0
    for i, w in enumerate(plan["walls"]):
        style = w.get("style", "plain")
        P = densify([q[:2] for q in w["points"]], 2.0)
        rail = style == "balustrade"
        thick = min(float(w.get("thickness", 2.5)), 0.5) if rail and float(w.get("thickness", 2.5)) < 1.0 else float(w.get("thickness", 2.5))
        tall = BALUSTRADE if rail else float(w.get("height", 6.0))
        L, R, _ = offsets(P, thick / 2 + 1.5)
        # a wall runs level: its top the level of the city it stands in (a district's, or a piece's top) plus its
        # height, never dipping where the ground beside it does (a channel, a gap); its foot just in that ground, or
        # on the lower side's where it holds up a change of level of a few metres (the crescents' retaining walls)
        lv_l = np.array([stand_level(*p) for p in L]); lv_r = np.array([stand_level(*p) for p in R])
        hi_p = np.fmax(lv_l, lv_r)
        hi_f = np.where(np.isfinite(hi_p), hi_p, np.nanmedian(hi_p) if np.isfinite(hi_p).any() else CITY)
        hi = ndimage.median_filter(hi_f, size=15, mode="nearest")          # (level along its run; it follows a change of
                                                                            #  level where it stands on one, never a dip)
        lo_p = np.fmin(lv_l, lv_r)
        step_ = np.where(np.isfinite(lo_p) & (hi - lo_p > 0.5) & (hi - lo_p < 8.0), lo_p, hi)
        base = ndimage.minimum_filter1d(step_, 5, mode="nearest") - 0.8
        # a wall on the city's edge where the ground outside falls away (beside the East River, say) carries on down
        # as a retaining wall to that ground: never a raw cliff of earth under it
        if not rail:
            L5, R5, _ = offsets(P, thick / 2 + 5.0)
            g5 = np.minimum([terrain(*p)[0] for p in L5], [terrain(*p)[0] for p in R5])
            drop_ = np.clip(hi - g5, 0, 80)
            base = np.minimum(base, np.where(drop_ > 3.0, hi - drop_ - 1.0, base))
            base = ndimage.minimum_filter1d(base, 7, mode="nearest")
            # and always down into whatever is beside it (never floating over a lower dock or ground)
            g_low = np.minimum(np.minimum([ground(*p) for p in L], [ground(*p) for p in R]), [terrain(*p)[0] for p in P])
            base = np.minimum(base, ndimage.minimum_filter1d(g_low, 5, mode="nearest") - 0.8)
        top = hi + tall
        group = "trim" if rail and thick < 1.0 else "stone"
        extrude(group, P, thick / 2, base, top)
        if rail and thick >= 1.0:                             # (a retaining wall with a railing on it: the planner's
            pass                                              # thick balustrades between the crescents)
        if style == "crenellated":                            # merlons every 3 m
            Pm = densify([q[:2] for q in w["points"]], 3.0)
            for k in range(len(Pm) - 1):
                c = (Pm[k] + Pm[k + 1]) / 2; d = Pm[k + 1] - Pm[k]
                if np.linalg.norm(d) < 1.0: continue
                y = float(np.interp(k, np.arange(len(P)) * (len(Pm) - 1) / max(1, len(P) - 1), top))
                box_mesh("trim", c, d, 0.75, thick / 2, y - 0.05, y + 1.2); n_mer += 1
    return n_mer


def retaining():
    """The city's edge where it meets the air (or a basin far below): a masonry face from its ground down SKIRT m (to
    below the basins hung on it): the painting's tall white walls."""
    lapped = unary_union([c for c, h, k in CELLS if k in ("castle", "edge", "harbor", "trough")]).buffer(0.4)
    city = unary_union([B.poly(d["points"]) for d in plan["districts"] if d["name"] != "Sky Harbor" and d.get("level") is not None])
    on = city.intersection(F)
    rings = []
    for g in B.parts(on, 50):
        rings.append(np.array(g.exterior.coords))
    total = 0.0
    deep = [(c, h) for c, h, k in CELLS if k in ("basin", "amph", "balcony")]
    for ring in rings:
        P = densify(ring, 2.0)
        keep = np.array([F.boundary.distance(Point(*p)) < 1.5 and not lapped.contains(Point(*p)) for p in P])
        # runs of kept points
        k = 0
        while k < len(P):
            if not keep[k]: k += 1; continue
            j = k
            while j + 1 < len(P) and keep[j + 1]: j += 1
            if j - k >= 1:
                seg = P[k:j + 1]
                tops = np.array([level(*p)[0] for p in seg])
                bot = tops - SKIRT
                for m_, p in enumerate(seg):
                    for c, h in deep:
                        if c.distance(Point(*p)) < 4.0: bot[m_] = min(bot[m_], h - 30.0)
                # its foot runs smooth along it (deepest within 12 m either side, then eased): never a comb
                bot = ndimage.minimum_filter1d(bot, 13, mode="nearest")
                bot = ndimage.uniform_filter1d(bot, 9, mode="nearest")
                # the face just outside the city's edge, 0.6 m thick
                cen = seg.mean(0)
                L, R, nrm = offsets(seg, 0.3)
                # which side is out: away from the city
                probe = seg[len(seg) // 2] + nrm[len(seg) // 2] * 2.0
                sgn = 1.0 if not on.contains(Point(*probe)) else -1.0
                face = seg + nrm * sgn * 0.3
                extrude("stone", face, 0.3, bot, tops - 0.05)
                total += float(np.sum(np.linalg.norm(np.diff(seg, axis=0), axis=1)))
            k = j + 1
    return total


def quays():
    """Stone quays either side of the city's channels: from the bed to a coping just over the bank."""
    total = 0.0
    city = unary_union([g for g, lv in GROUND_DISTRICTS])
    troughs = unary_union([c for c, h, k in CELLS if k == "trough"]).buffer(1.0)
    bridges_ = unary_union([LineString([b["a"], b["b"]]).buffer(float(b.get("width", 8)) / 2 + 0.5) for b in plan["bridges"]])
    for r in plan["rivers"]:
        if not r.get("name") or r.get("canal") or r["name"] in ("Twin Falls Run", "Great Falls Run"): continue
        if r["name"].startswith("Garden Brook"): continue                     # (a natural brook through the South city)
        P_, y, w = river_heights(r)
        for side in (-1, 1):
            L_, R_, nrm = offsets(P_, 0.5)
            edge = P_ + nrm * side * (w[:, None] / 2 + 0.3)
            ok = np.array([city.buffer(3.0).contains(Point(*p)) and not troughs.contains(Point(*p)) and not bridges_.contains(Point(*p)) for p in edge])
            k = 0
            while k < len(edge):
                if not ok[k]: k += 1; continue
                j = k
                while j + 1 < len(edge) and ok[j + 1]: j += 1
                if j - k >= 2:
                    seg = edge[k:j + 1]
                    bank = np.array([city_level(*p) for p in seg])
                    extrude("trim", seg, 0.3, y[k:j + 1] - B.BED + B.WATER - 0.5, bank + 0.35)
                    total += float(np.sum(np.linalg.norm(np.diff(seg, axis=0), axis=1)))
                k = j + 1
    return total


def road_parapet():
    """A low stone parapet along the entrance road's downhill edge (where the ground falls away beside it)."""
    path = os.path.join(OUT, "road.json")
    if not os.path.exists(path): return 0.0
    rd = json.load(open(path))
    P_ = densify(rd["points"], 6.0)
    s_ = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.array(rd["points"]), axis=0), axis=1))])
    sd = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P_, axis=0), axis=1))])
    hts = np.interp(sd * s_[-1] / max(sd[-1], 1e-9), s_, rd["heights"])
    half = np.interp(sd * s_[-1] / max(sd[-1], 1e-9), s_, rd["halfs"]) if "halfs" in rd else rd["half"][0] + (rd["half"][1] - rd["half"][0]) * np.clip((sd - 60) / 160, 0, 1)
    L_, R_, nrm = offsets(P_, 1.0)
    total = 0.0
    for side in (-1, 1):
        edge = P_ + nrm * side * (half[:, None] + 0.3)
        beyond = P_ + nrm * side * (half[:, None] + 6.0)
        falls = (np.array([terrain(*b)[0] for b in beyond]) < hts - 2.5) & (sd > 180.0)  # (clear of the forecourt)
        k = 0
        while k < len(edge):
            if not falls[k]: k += 1; continue
            j = k
            while j + 1 < len(edge) and falls[j + 1]: j += 1
            if j - k >= 3:
                extrude("trim", edge[k:j + 1], 0.3, hts[k:j + 1] - 1.0, hts[k:j + 1] + 0.9)
                total += float(sd[j] - sd[k])
            k = j + 1
    return total


def gates():
    lines = [LineString([q[:2] for q in w["points"]]) for w in plan["walls"]]
    for g in plan["gates"]:
        c = np.array([g["x"], g["z"]])
        near = min(lines, key=lambda l: l.distance(Point(*c)))
        if near.distance(Point(*c)) < 6.0:
            q = near.project(Point(*c))
            a = np.array(near.interpolate(min(near.length, q + 1)).coords[0]) - np.array(near.interpolate(max(0, q - 1)).coords[0])
        else:
            a = np.array([math.cos(g["yaw"]), -math.sin(g["yaw"])])
        a /= np.linalg.norm(a); n = np.array([-a[1], a[0]])
        w = float(g.get("width", 8.0))
        y0 = min(ground(*(c + n * 3)), ground(*(c - n * 3)), ground(*c)) - 0.6
        y_top = max(ground(*(c + n * 3)), ground(*(c - n * 3)), ground(*c))
        for st in PC["stairs"]:                                   # (a gate on a flight of stairs straddles it)
            sa, sb = np.array(st["a"], float), np.array(st["b"], float)
            ln = LineString([sa, sb])
            if ln.distance(Point(*c)) > 9.0: continue
            t_ = ln.project(Point(*c)) / ln.length
            c = sa + (sb - sa) * t_
            sd_ = (sb - sa) / np.linalg.norm(sb - sa); a = np.array([-sd_[1], sd_[0]]); n = sd_
            w = max(w, st["width"] + 2.0)
            y0 = min(st["z0"], st["z1"]) - 0.6
            y_top = max(st["z0"], st["z1"])
            break
        clear = 7.5 if g.get("style") == "portcullis" else 6.5
        for s in (-1, 1):
            box_mesh("stone", c + a * s * (w / 2 + 1.4), a, 1.4, 2.0, y0, y_top + clear + 3.5)
        box_mesh("stone", c, a, w / 2 + 0.1, 1.6, y_top + clear, y_top + clear + 2.2)


def towers():
    for t in plan["towers"]:
        c = np.array([t["x"], t["z"]]); r = float(t.get("radius", 5)); h = float(t.get("height", 18))
        y0 = ground(*c) - 1.0; y1 = y0 + 1.0 + h
        k = 16
        ring = [c + r * np.array([math.cos(2 * math.pi * i / k), math.sin(2 * math.pi * i / k)]) for i in range(k)]
        for i in range(k):
            p, q = ring[i], ring[(i + 1) % k]; out = (p + q) / 2 - c
            M["stone"].quad([p[0], y0, p[1]], [q[0], y0, q[1]], [q[0], y1, q[1]], [p[0], y1, p[1]], want=np.array([out[0], 0, out[1]]))
            # the spire
            M["roof"].tri([p[0] * 1.0, y1, p[1]], [q[0], y1, q[1]], [c[0], y1 + 1.8 * r, c[1]], want=np.array([out[0], 0.5, out[1]]))
        for i in range(1, k - 1):
            M["stone"].tri([ring[0][0], y1, ring[0][1]], [ring[i][0], y1, ring[i][1]], [ring[i + 1][0], y1, ring[i + 1][1]], want=(0, -1, 0))


def bridges():
    for b in plan["bridges"]:
        a, c = np.array(b["a"], float), np.array(b["b"], float)
        d = c - a; L = np.linalg.norm(d)
        if L < 0.5: continue
        d /= L
        a2, c2 = a - d * 1.5, c + d * 1.5                      # (onto both banks)
        y = max(ground(*a2), ground(*c2)) + 0.12
        w = float(b.get("width", 8))
        P = np.array([a2, c2])
        extrude("stone", P, w / 2, np.array([y - 1.4, y - 1.4]), np.array([y, y]))
        n = np.array([-d[1], d[0]])
        for s in (-1, 1):
            extrude("trim", P + n * s * (w / 2 - 0.2), 0.2, np.array([y, y]), np.array([y + 0.9, y + 0.9]))


# ============================================================ stairs ============================================================
def stairs():
    for st in PC["stairs"]:
        A, Bv = np.array(st["a"], float), np.array(st["b"], float)
        L = np.linalg.norm(Bv - A); d = (Bv - A) / L; n = np.array([-d[1], d[0]])
        z0, z1, w, nst = st["z0"], st["z1"], st["width"], st["steps"]
        tread = L / nst; rise = (z1 - z0) / nst
        hw = w / 2
        for k in range(nst):
            s0, s1 = k * tread, (k + 1) * tread
            y = z0 + rise * (k + 1) if rise > 0 else z0 + rise * k
            y_base = (min(z0, z1) - 0.6) if not st["cut"] else y - 1.2
            c = A + d * (s0 + s1) / 2
            box_mesh("steps", c, d, tread / 2 + 0.01, hw, y_base, y)
        # its sides: low parapets on a flight built up from the lower ground; a stairwell's walls up to the street
        for s in (-1, 1):
            P = np.array([A + n * s * (hw + 0.3), Bv + n * s * (hw + 0.3)])
            if st["cut"]:
                extrude("stone", P, 0.3, np.array([z0 - 1.5, z1 - 1.5]), np.array([max(z0, z1) + 1.0] * 2))
            else:
                extrude("trim", P, 0.25, np.array([min(z0, z1) - 0.6] * 2), np.array([z0 + 1.0, z1 + 1.0]))
        # walked as a smooth slope
        y_at = lambda s: z0 + (z1 - z0) * s / L
        M["ramps"].quad([*(A + n * hw)][:1] + [z0] + [(A + n * hw)[1]], [(Bv + n * hw)[0], z1, (Bv + n * hw)[1]],
                        [(Bv - n * hw)[0], z1, (Bv - n * hw)[1]], [(A - n * hw)[0], z0, (A - n * hw)[1]], want=(0, 1, 0))


# ============================================================ water ============================================================
GROUND_DISTRICTS = [(B.poly(d["points"]), CITY + d["level"]) for d in plan["districts"]
                    if d["name"] != "Sky Harbor" and d.get("level") is not None
                    and B.poly(d["points"]).difference(F).area < 0.9 * B.poly(d["points"]).area]


def city_level(x, z):
    p = Point(x, z)
    return min(GROUND_DISTRICTS, key=lambda g: g[0].distance(p))[1]


def river_heights(r):
    """The water along a river, downstream: 2 m below its banks in the city (and in its stone troughs), on its bed on
    the mountain; never climbing."""
    pts = r["points"]
    P = densify([q[:2] for q in pts], 2.0)
    wsrc = np.array([q[2] if len(q) > 2 else r["width"] for q in pts], float)
    s_src = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.array([q[:2] for q in pts], float), axis=0), axis=1))])
    s_d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    widths = np.interp(s_d * s_src[-1] / max(s_d[-1], 1e-9), s_src, wsrc)
    city_zone = CITY_WATER
    y = np.empty(len(P))
    edge_d = shapely.distance(shapely.points(P), city_zone.boundary)
    inside_z = shapely.contains_xy(city_zone, P[:, 0], P[:, 1])
    over_stone = [any(CELLS[j][0].distance(Point(*p)) < 2.5 and CELLS[j][2] in ("basin", "amph", "balcony")
                      for j in TREE.query(Point(*p).buffer(2.5))) for p in P]
    # how far each point is along the river into the city (from wherever it came in), for the ease onto its level
    run_in = np.zeros(len(P)); seg_ = np.concatenate([[0], np.linalg.norm(np.diff(P, axis=0), axis=1)])
    up_first = True
    fwd = np.zeros(len(P)); bwd = np.zeros(len(P))
    for k in range(1, len(P)): fwd[k] = fwd[k - 1] + seg_[k] if inside_z[k] and inside_z[k - 1] else 0.0
    for k in range(len(P) - 2, -1, -1): bwd[k] = bwd[k + 1] + seg_[k + 1] if inside_z[k] and inside_z[k + 1] else 0.0
    fwd[0] = 1e3 if inside_z[0] else 0.0; bwd[-1] = 1e3 if inside_z[-1] else 0.0
    for k in range(1, len(P)):
        if inside_z[k] and inside_z[k - 1] and fwd[k - 1] >= 1e3: fwd[k] = 1e3
    for k in range(len(P) - 2, -1, -1):
        if inside_z[k] and inside_z[k + 1] and bwd[k + 1] >= 1e3: bwd[k] = 1e3
    run_in = np.minimum(fwd, bwd)
    for k, p in enumerate(P):
        if TROUGHS.covers(Point(*p)): y[k] = CITY - B.WATER                 # (in its stone trough)
        elif over_stone[k] and k > 0: y[k] = y[k - 1]                       # (over a basin, at its lip: carried on)
        else:
            # 3 m over its channel's bed in the city, just over its bed on the mountain, eased between over 15 m
            t = min(1.0, run_in[k] / 15.0) if inside_z[k] else 0.0
            y[k] = terrain(*p)[0] + 0.9 + (B.BED - B.WATER - 0.9) * t * t * (3 - 2 * t)
    if y[0] < y[-1]:                                          # (drawn upstream: run it the way the water goes)
        P, y, widths = P[::-1], y[::-1], widths[::-1]
    y = np.minimum.accumulate(y)
    return P, y, widths


def ribbon(P, y, widths, group="water"):
    L, R, nrm = offsets(P, 0.5)
    Lw = P + nrm * widths[:, None] / 2; Rw = P - nrm * widths[:, None] / 2
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    for k in range(len(P) - 1):
        a = [Lw[k, 0], y[k], Lw[k, 1]]; b = [Lw[k + 1, 0], y[k + 1], Lw[k + 1, 1]]
        c = [Rw[k + 1, 0], y[k + 1], Rw[k + 1, 1]]; d = [Rw[k, 0], y[k], Rw[k, 1]]
        if group == "falls":
            t0, t1 = k / max(1, len(P) - 1), (k + 1) / max(1, len(P) - 1)
            M[group].quad(a, b, c, d, want=(0, 1, 0), uv=[(0, t0), (0, t1), (1, t1), (1, t0)])
        else:
            M[group].quad(a, b, c, d, want=(0, 1, 0), uv=[(0, s[k]), (0, s[k + 1]), (1, s[k + 1]), (1, s[k])])


def flat_water(poly_, y):
    for t in tiles_of(poly_.segmentize(B.SEG)):
        for tr in B.parts(shapely.constrained_delaunay_triangles(t), 1e-5):
            M["water"].tri(*[[x, y, z] for x, z in list(tr.exterior.coords)[:3]], want=(0, 1, 0),
                           uv=[(x, z) for x, z in list(tr.exterior.coords)[:3]])


def sheet(top_pt, yaw_dir, width, y_top, y_bot, fade, reach):
    """A fall: a sheet from (top_pt, y_top) arcing out along yaw_dir and down to y_bot. UV.y runs 0 at its lip to 1 at
    its foot; `fade` says it thins out into the air (an overflow) rather than landing."""
    d = np.asarray(yaw_dir, float); d /= np.linalg.norm(d); n = np.array([-d[1], d[0]])
    N = 10; drop = y_top - y_bot
    rows = []
    for j in range(N + 1):
        t = j / N
        out = reach * math.sqrt(t)                              # (a jet's arc: out with the square root of its fall)
        c = np.asarray(top_pt, float) + d * out
        w = width * (1 + (0.35 if fade else 0.15) * t)
        rows.append((c + n * w / 2, c - n * w / 2, y_top - drop * t, t))
    for j in range(N):
        (l0, r0, y0, t0), (l1, r1, y1, t1) = rows[j], rows[j + 1]
        uvx = 1.0 if fade else 0.0
        M["falls"].quad([l0[0], y0, l0[1]], [l1[0], y1, l1[1]], [r1[0], y1, r1[1]], [r0[0], y0, r0[1]],
                        want=np.array([d[0], 0.3, d[1]]), uv=[(0, t0 + uvx * 2), (0, t1 + uvx * 2), (1, t1 + uvx * 2), (1, t0 + uvx * 2)])


def water():
    global CITY_WATER
    city = unary_union([B.poly(d["points"]) for d in plan["districts"] if d["name"] != "Sky Harbor"])
    troughs = unary_union([c for c, h, k in CELLS if k == "trough"])
    lakes = {l["name"]: B.poly(l["points"]) for l in plan["lakes"]}
    CITY_WATER = unary_union([city.intersection(F).buffer(9.0), troughs.buffer(2.0), lakes["Falls Lake"].buffer(3.0)])
    global TROUGHS
    TROUGHS = unary_union([c for c, h, k in CELLS if k == "trough" and h < CITY - 1])
    pools = [lp for name, lp in lakes.items() if name != "Falls Lake"]
    surfaces = []                                             # (polygon, water height): where a fall lands
    # the pools: the lake on the mountain, the basins' in their stone bowls
    for name, lp in lakes.items():
        host = next((pc for pc in PC["pieces"] if pc["kind"] == "basin" and
                     any(Polygon(c["polygon"], c.get("holes", [])).buffer(0).intersection(lp).area > 0.3 * lp.area for c in pc["cells"])), None)
        if host:
            y = max(c["height"] for c in host["cells"]) - B.POOL_WATER
        else:
            y = CITY - B.WATER
        flat_water(lp, y); surfaces.append((lp, y))
    rivers = {}
    for r in plan["rivers"]:
        P, y, w = river_heights(r)
        rivers[r.get("name") or "stream%d" % len(rivers)] = (P, y, w)
    # each river cut at the falls along it (above them it runs on, below it starts from the fall's foot)
    falls_pts = [f for f in plan["falls"] if not f.get("overflow")]
    cascades = set()
    for name, (P, y, w) in rivers.items():
        cuts, runs = [], []
        for f in falls_pts:
            dd = np.hypot(P[:, 0] - f["x"], P[:, 1] - f["z"]); k = int(np.argmin(dd))
            if dd[k] > max(3.0, w[k]): continue
            foot = P[min(len(P) - 1, k + 1)] + np.array([math.sin(f["yaw"]), math.cos(f["yaw"])]) * 3.0
            over_lip = any(lp.buffer(4.0).contains(Point(*foot)) for lp in pools) or f["name"] in ("Twin Falls", "Great Falls")
            if not over_lip and 1 < k < len(P) - 1:
                # a cascade: from its foot back up the river until the water stands the fall's drop above it
                kf = min(len(P) - 1, k + 2); j = k
                while j > 0 and y[j] - y[kf] < 0.9 * float(f.get("drop", 20)) and np.linalg.norm(P[j] - P[k]) < 140: j -= 1
                if y[j] - y[kf] < 0.5 * float(f.get("drop", 20)): continue   # (its drop is elsewhere on the river:
                runs.append((j, kf)); cascades.add(f["name"])                  #  white water wherever it steps)
                print("   %-14s a cascade of %.0f m over %.0f m of river" % (f["name"], y[j] - y[kf], np.linalg.norm(P[j] - P[kf])))
            elif 1 < k < len(P) - 2:
                cuts.append(k)
        steps = np.diff(y)
        if False:
            print("   %-24s water steps down %.1f m at once (at %s)" % (name, -steps.min(), np.round(P[int(np.argmin(steps))], 0)))
        for k in np.nonzero(np.diff(y) < -1.5)[0]:
            if not any(ra <= k <= rb for ra, rb in runs): runs.append((max(0, int(k) - 1), min(len(P) - 1, int(k) + 2)))
        marks = sorted(set([0, len(P) - 1] + cuts + [a for a, b in runs] + [b for a, b in runs]))
        for a, b in zip(marks, marks[1:]):
            if b - a < 1: continue
            wet = "falls" if any(ra <= a and b <= rb for ra, rb in runs) else "water"
            ribbon(P[a:b + 1], y[a:b + 1], w[a:b + 1], wet)
        surfaces.append((LineString(P).buffer(float(np.median(w)) / 2), None))
    n_falls = 0
    pools_all = [lp for name, lp in lakes.items() if name != "Falls Lake"]
    for f in plan["falls"]:
        top_pt = np.array([f["x"], f["z"]]); d = np.array([math.sin(f["yaw"]), math.cos(f["yaw"])])
        if f.get("overflow"):
            pool = next(((lp, yy) for lp, yy in surfaces if yy is not None and lp.distance(Point(*top_pt)) < 12), None)
            y_top = pool[1] if pool else ground(*top_pt)
            # out over the bowl's rim (its stone round the pool) and on down into the air below the city
            sheet(top_pt - d * 1.0, d, 3.0, y_top + 0.05, y_top - float(f.get("drop", 120)), True, 6.0)
        elif f["name"] in cascades or (f["name"] not in ("Twin Falls", "Great Falls") and not any(lp.buffer(4.0).contains(Point(*(top_pt + d * 3.0))) for lp in pools_all)):
            continue                                          # (a cascade: drawn on its river)
        else:
            near = min(rivers.values(), key=lambda r: np.min(np.hypot(r[0][:, 0] - f["x"], r[0][:, 1] - f["z"])))
            k = int(np.argmin(np.hypot(near[0][:, 0] - f["x"], near[0][:, 1] - f["z"])))
            y_top = near[1][max(0, k - 1)]
            width = float(near[2][k])
            foot = top_pt + d * 3.0
            y_bot = None
            if f["name"] in ("Twin Falls", "Great Falls"):
                # over the crag's face: from here down its river to the face's foot (where its fall eases under 1:3)
                Pn, yn = near[0], near[1]
                # (where its river comes off the crag: the steepest 20 m of it near the fall)
                drops = [(yn[i] - yn[min(len(yn) - 1, i + 10)], i) for i in range(len(yn))
                         if np.linalg.norm(Pn[i] - Pn[k]) < 220]
                if drops: k = max(drops)[1]
                top_pt = Pn[k]; dd_ = Pn[min(len(Pn) - 1, k + 1)] - Pn[k]; d = dd_ / max(np.linalg.norm(dd_), 1e-9)
                j = k + 1
                while j < len(Pn) - 2 and (yn[j] - yn[j + 2]) > 0.33 * np.linalg.norm(Pn[j + 2] - Pn[j]): j += 1
                y_top = yn[max(0, k - 1)]; y_bot = yn[j]
                print("   %-14s down its face %.0f m" % (f["name"], y_top - y_bot))
                if y_top - y_bot >= 1.0:
                    sheet(top_pt, d, width + 2.0, y_top + 0.3, y_bot, False, min(6.0, 0.05 * (y_top - y_bot)))
                    n_falls += 1
                continue
            for lp, yy in surfaces:
                if yy is not None and lp.buffer(4.0).contains(Point(*foot)): y_bot = yy if y_bot is None else min(y_bot, yy)
            if y_bot is None:
                y_bot = near[1][min(len(near[1]) - 1, k + 3)] if k + 3 < len(near[1]) else terrain(*foot)[0]
            print("   %-14s top %.1f foot %.1f (%.0f m)" % (f["name"], y_top, y_bot, y_top - y_bot))
            if y_top - y_bot < 1.0: continue
            sheet(top_pt, d, width, y_top + 0.05, y_bot, False, min(4.0, 0.12 * (y_top - y_bot)))
        n_falls += 1
    return n_falls


# ============================================================ write ============================================================
def main():
    n_tri = {}
    for pc in PC["pieces"]:
        n_tri[pc["kind"]] = n_tri.get(pc["kind"], 0) + piece_mesh(pc)
    print("pieces (top triangles):", n_tri)
    print("falls: %d sheets" % water())
    print("walls: %d merlons" % walls())
    print("quay walls along the city's channels: %.0f m" % quays())
    print("the road's parapet: %.0f m" % road_parapet())
    gates(); towers(); bridges(); stairs()
    doc = {"note": "Canterlot's blockout (tools/town_planner/canterlot/blockout_meshes.py): world metres, triangles "
                   "counter-clockwise about their normals; build_blockout.gd makes world/canterlot/platform.scn",
           "groups": {}}
    total = 0
    for name, m in M.items():
        if not m.i: continue
        v = np.round(np.array(m.v), 3); nrm = np.round(np.array(m.n), 4); uv = np.round(np.array(m.uv), 3)
        doc["groups"][name] = dict(GROUPS[name], vertices=v.ravel().tolist(), normals=nrm.ravel().tolist(),
                                   uvs=uv.ravel().tolist(), indices=m.i)
        total += m.count()
        print("  %-6s %7d triangles%s" % (name, m.count(), "" if GROUPS[name]["collide"] else "  (no collision)"))
    print("  total  %7d triangles in %d groups" % (total, len(doc["groups"])))
    json.dump(doc, open(os.path.join(OUT, "blockout.json"), "w"))
    print("wrote out/blockout.json (%.1f MB)" % (os.path.getsize(os.path.join(OUT, "blockout.json")) / 1e6))

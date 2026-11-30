"""Canterlot's 3D blockout from the plan (canterlot_plan.json, prepare_build.py writes it from the planner's V10).

    python tools/town_planner/canterlot/blockout.py pieces      -> out/pieces.json   (before build_mountain.py)
    python tools/town_planner/canterlot/blockout.py meshes      -> out/blockout.json (after it; build_blockout.gd
                                                                   makes world/canterlot/platform.scn from it)

The terrain (build_mountain.py) is the mountain and every part of the city that stands on it (inside the footprint).
Everything else is pony-made stone, built here from the plan's own polygons (never from a raster, so curved edges are
as smooth as they are drawn):

  pieces    whatever lies off the footprint, each a flat top at its level on a masonry bowl: the castle's outer half,
            the Lower crescent's edge, the harbor's hubs and causeways (at the level of what they hang from), the
            stone basins with their pools, the amphitheater (seating steps down to its stage), the viewing balcony,
            and any stretch of river over air (a stone trough). A piece that is partly on the mountain reaches LAP m
            back over it, and the terrain under every piece stays below it (build_mountain.py), so nothing z-fights
  stairs    where two levels meet: they sit on the lower ground and rise to the upper edge (connector to the docks,
            dock to dock, the Inner to the Lower crescent at gate G4); the balcony's is a stairwell down from the street
  walls     the plan's walls on their district edges (crenellated, plain; balustrades as railings); where the city
            ends at the footprint's edge they carry on down as a tall retaining wall (the painting's white walls the
            basins hang on). Gates, towers, bridges
  water     the rivers as ribbons (city channels 2 m below their banks; mountain streams on their beds), the pools,
            and every fall as a sheet: the falls into the basins and the lake, and the basins' overflows pouring on
            down below the city
"""
import json
import math
import os
import sys

import numpy as np
import shapely
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import nearest_points, polygonize, unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
CITY = 850.0                       # m: the centre plaza (build_mountain.py)
LAP = 6.0                          # m: how far a piece reaches back over the mountain where it is partly on it
BANK = 1.6                         # m: a stone trough's bank either side of its water
BED, WATER = 5.0, 2.0              # m: a city channel's bed and its water below the bank
POOL_FLOOR, POOL_WATER = 3.0, 0.8  # m: a basin's pool floor and its water below the basin's rim
GRID = 4.0                         # m: the tile grid under a piece (its underside's shape is sampled on it)
SEG = 1.5                          # m: the longest edge along any outline (curves stay curves)
STAIR_RISE, STAIR_SLOPE = 0.3, 0.58  # m per step; rise per metre (about 30 degrees, walkable as a ramp)
# a piece's support: (rim drop below its top, underside's fall in from the rim in degrees, deepest below its top)
SUPPORT = {"castle": (16.0, 55.0, 150.0), "edge": (12.0, 50.0, 60.0), "harbor": (4.0, 40.0, 18.0),
           "basin": (8.0, 52.0, 80.0), "amph": (6.0, 50.0, 45.0), "balcony": (1.6, 35.0, 5.0),
           "trough": (2.0, 40.0, 10.0), "band": (10.0, 50.0, 45.0)}
TOP_MAT = {"castle": "grass", "edge": "grass", "band": "grass"}   # every other top is paving (masonry)
BAND = 20.0                        # m: the city's front edge built as a masonry bowl, this far in from its edge
DEEP_KINDS = ("basin", "amph", "balcony")

P2 = lambda p: [round(float(p[0]), 3), round(float(p[1]), 3)]


def largest(g):
    return max(g.geoms, key=lambda x: x.area) if hasattr(g, "geoms") else g


def parts(g, min_area=0.0):
    out = list(g.geoms) if hasattr(g, "geoms") else [g]
    return [p for p in out if p.geom_type == "Polygon" and p.area > min_area]


def load_plan():
    return json.load(open(os.path.join(HERE, "canterlot_plan.json"), encoding="utf-8"))


def poly(pts):
    return Polygon([q[:2] for q in pts]).buffer(0)


# ============================================================ pieces ============================================================
def make_pieces():
    plan = load_plan()
    F = poly(plan["greens"][0]["points"])
    world = box(-2000, -6000, 4000, 1000)
    off = world.difference(F)                                  # the air (and lower ground) round the mountain
    D = plan["districts"]
    lakes = {l["name"]: poly(l["points"]) for l in plan["lakes"]}
    docks = plan["docks"]
    pieces, stairs = [], []

    def on_level(pt):
        """The city's level at a point on the mountain: a dock's, else the district's it is in (or nearest)."""
        x, z = pt
        for dk in docks:
            if math.hypot(x - dk["x"], z - dk["z"]) <= dk["radius"] + 0.5: return dk["level"]
        best, bd = 0.0, 1e9
        for d in D:
            if d["name"] == "Sky Harbor" or d.get("level") is None: continue
            g = poly(d["points"])
            if g.difference(F).area > 0.95 * g.area: continue     # (pieces off the mountain are not ground to attach to)
            dd = g.distance(Point(x, z))
            if dd < bd: best, bd = d["level"], dd
        return float(best)

    def add(name, kind, cells, note=""):
        cells = [(c, h) for c, h in cells if c.area > 0.5]
        if not cells: return
        pieces.append({"name": name, "kind": kind, "note": note,
                       "cells": [{"height": h, "polygon": [P2(p) for p in list(c.exterior.coords)[:-1]],
                                  "holes": [[P2(p) for p in list(r.coords)[:-1]] for r in c.interiors]} for c, h in cells]})

    # ---- the districts off the mountain ----
    for d in D:
        if d["name"] == "Sky Harbor" or d.get("level") is None: continue
        g = poly(d["points"]); lv = CITY + d["level"]
        outside = g.difference(F)
        if outside.area < 20: continue
        whole = outside.area > 0.95 * g.area
        name = d["name"]
        if name == "Castle": kind = "castle"
        elif name.startswith("viewing"): kind = "balcony"
        elif name == "Cliff terrace" and not any(lk.intersection(g).area > 0.3 * lk.area for lk in lakes.values()): kind = "amph"
        elif name == "Cliff terrace": kind = "basin"
        else: kind = "edge"
        if whole or name == "Castle":                         # (the castle's grounds one stone floor: no seam across them)
            shape = g
        else:                                                 # only real overhangs (not the wall's own outer half),
            core = [c for c in parts(outside.buffer(-3.0).buffer(3.0), 40.0)]     # each reaching LAP m back (a strip
                                                                                 # under 6 m across is the wall's own)
            if not core: continue
            shape = g.intersection(unary_union(core).buffer(LAP))
        shape = shape.buffer(-0.75).buffer(0.75)              # (slivers off)
        for part in parts(shape, 40.0 if kind == "edge" else 5.0):
            if kind == "basin":
                pool = next((lk for lk in lakes.values() if lk.intersection(part).area > 0.5 * lk.area), None)
                cells = [(part.difference(pool), lv), (pool.intersection(part), lv - POOL_FLOOR)] if pool else [(part, lv)]
                add(name, kind, cells, "basin %+d" % d["level"])
            elif kind == "amph":
                add(name, kind, amphitheater(part, lv, plan), "amphitheater down to %+d" % d["level"])
            else:
                add(name, kind, [(part, lv)], "%s %+d" % (name, d["level"]))

    # ---- the harbor off the mountain: at the level of what it hangs from (sloped where that differs) ----
    for d in D:
        if d["name"] != "Sky Harbor": continue
        g = poly(d["points"])
        if g.difference(F).area < 20: continue
        shape = g.intersection(off.buffer(LAP)).buffer(-0.5).buffer(0.5)
        for part in parts(shape, 20.0):
            roots = part.intersection(F)
            anchors = []
            for rp in parts(roots.buffer(0.01), 1.0):
                c = rp.representative_point()
                anchors.append((rp, on_level((c.x, c.y))))
            if not anchors:                                     # (hangs off another piece: the nearest city ground)
                c = part.representative_point(); anchors = [(Point(c.x, c.y).buffer(1), on_level((c.x, c.y)))]
            levels = sorted({a[1] for a in anchors})
            note = "harbor at %s" % "/".join("%+g" % l for l in levels)
            add("Sky Harbor", "harbor", [(part, CITY + levels[0])], note)
            pieces[-1]["anchors"] = [{"polygon": [P2(p) for p in list(largest(a[0]).exterior.coords)[:-1]], "height": CITY + a[1]} for a in anchors]

    # ---- the city's front: where its edge is the mountain's edge, a band of it is a masonry bowl ----
    # (the city sits on its bowl, as in the painting, never on the mountain's raw edge; the rock starts below it)
    taken = unary_union([poly(c["polygon"]) for p in pieces for c in p["cells"]]).buffer(1.0)
    grounds = []                                              # (region on the mountain, level)
    for d in D:
        if d["name"] == "Sky Harbor" or d.get("level") is None: continue
        g = poly(d["points"])
        if g.difference(F).area > 0.9 * g.area: continue
        grounds.append((g.intersection(F), CITY + d["level"], d["name"]))
    for dk in docks:
        grounds.append((Point(dk["x"], dk["z"]).buffer(dk["radius"], quad_segs=32).intersection(F), CITY + dk["level"], "dock %+d" % dk["level"]))
    for g, lv, name in grounds:
        front = g.boundary.intersection(F.boundary.buffer(3.0)).difference(taken)
        lines = [l for l in (front.geoms if hasattr(front, "geoms") else [front]) if l.geom_type == "LineString" and l.length > 12]
        if not lines: continue
        band = g.intersection(unary_union(lines).buffer(BAND, cap_style=2)).difference(taken)
        for part in parts(band.buffer(-0.5).buffer(0.5), 60.0):
            add(name, "band", [(part, lv)], "%s's front on its bowl" % name)

    # ---- rivers over air: stone troughs (their water 2 m down, banks either side) ----
    city_pieces = unary_union([poly(c["polygon"]) for p in pieces for c in p["cells"]])
    lake_all = unary_union(list(lakes.values()))
    for r in plan["rivers"]:
        if not r.get("name") or r.get("canal"): continue          # (the mountain's streams are on the mountain)
        water = river_poly(r)
        out = water.difference(F).difference(lake_all)
        if out.area < 10: continue
        for part in parts(out.buffer(-0.3).buffer(0.3), 10.0):
            core = water.intersection(part.buffer(LAP)).intersection(off.buffer(LAP))
            bank = core.buffer(BANK).difference(water).difference(city_pieces).intersection(off.buffer(LAP))
            lv = CITY
            add(r["name"], "trough", [(core, lv - BED)] + [(b, lv) for b in parts(bank, 0.5)], "%s over air" % r["name"])

    # ---- stairs ----
    G = {i: g for i, g in enumerate(plan["gates"])}
    dk = sorted(docks, key=lambda d: d["level"])
    # the connector (0) up through gate G5 to the lowest dock
    g5 = np.array([G[5]["x"], G[5]["z"]]); c8 = np.array([dk[0]["x"], dk[0]["z"]])
    u = (c8 - g5) / np.linalg.norm(c8 - g5)
    top = c8 - u * dk[0]["radius"]
    stairs.append(stair(top - u * dk[0]["level"] / STAIR_SLOPE, top, CITY, CITY + dk[0]["level"], 5.0, "connector to the lower dock (gate G5)"))
    for a, b in zip(dk, dk[1:]):                              # dock to dock
        ca, cb = np.array([a["x"], a["z"]]), np.array([b["x"], b["z"]])
        u = (cb - ca) / np.linalg.norm(cb - ca)
        top = cb - u * b["radius"]
        rise = b["level"] - a["level"]
        stairs.append(stair(top - u * rise / STAIR_SLOPE, top, CITY + a["level"], CITY + b["level"], 6.0, "dock %+d to %+d" % (a["level"], b["level"])))
    # the Inner crescent (0) down through gate G4 to the Lower crescent (-4): the stair on the lower side
    lower = poly(next(d for d in D if d["name"] == "Lower crescent")["points"])
    g4 = np.array([G[4]["x"], G[4]["z"]])
    wl = LineString([q[:2] for q in plan["walls"][13]["points"]])
    q = np.array(nearest_points(wl, Point(*g4))[0].coords[0])
    t = np.array(wl.interpolate(wl.project(Point(*q)) + 1).coords[0]) - q; t /= np.linalg.norm(t)
    n = np.array([-t[1], t[0]])
    if not lower.contains(Point(*(q + 5 * n))): n = -n
    lv_lower = next(d for d in D if d["name"] == "Lower crescent")["level"]
    edge = q + n * 1.3                                        # (the retaining wall's lower face)
    stairs.append(stair(edge + n * (-lv_lower) / STAIR_SLOPE, edge, CITY + lv_lower, CITY, 4.0, "Inner to Lower crescent (gate G4)"))
    # the viewing balcony: a stairwell from the street down to it, cut into the South city behind the wall's gap
    bal = next(p for p in pieces if p["kind"] == "balcony")
    bpoly = poly(bal["cells"][0]["polygon"]); bl = bal["cells"][0]["height"]
    W4e, W5s = np.array(plan["walls"][4]["points"][-1][:2]), np.array(plan["walls"][5]["points"][0][:2])
    gm = (W4e + W5s) / 2; gd = (W4e - W5s) / np.linalg.norm(W4e - W5s); gn = np.array([-gd[1], gd[0]])
    south = poly(next(d for d in D if d["name"] == "South city")["points"])
    if not south.contains(Point(*(gm + 8 * gn))): gn = -gn
    base = gm - gn * 0.8                                      # (just onto the balcony)
    drop = CITY - bl
    stairs.append(stair(base + gn * drop / STAIR_SLOPE, base, CITY, bl, 3.0, "stairwell down to the viewing balcony", cut=True))

    # every piece's free rim: its outline but where it meets the city's ground on the mountain at its own level (a lap)
    ground_union = {}
    for g, lv, name in grounds:
        ground_union.setdefault(lv, []).append(g)
    for pc in pieces:
        U = unary_union([Polygon(c["polygon"], c.get("holes", [])).buffer(0) for c in pc["cells"]])
        lv = max(c["height"] for c in pc["cells"])
        same = unary_union(ground_union.get(lv, [])).difference(U.buffer(-0.01)) if lv in ground_union else None
        rim = U.boundary
        if same is not None and not same.is_empty:
            rim = rim.difference(same.buffer(0.6))
        if pc["kind"] == "trough": rim = rim.difference(F.buffer(-0.5))       # (its ends run on as channels)
        ls = [l for l in (rim.geoms if hasattr(rim, "geoms") else [rim]) if l.geom_type == "LineString" and l.length > 1.0]
        pc["free"] = [[P2(p) for p in l.coords] for l in ls]
    out = {"note": "Canterlot's pieces and stairs (blockout.py pieces); build_mountain.py keeps the terrain under them",
           "pieces": pieces, "stairs": stairs, "support": SUPPORT}
    os.makedirs(OUT, exist_ok=True)
    json.dump(out, open(os.path.join(OUT, "pieces.json"), "w"), indent=1)
    for p in pieces:
        a = sum(poly(c["polygon"]).area for c in p["cells"])
        print("  %-8s %-40s %7.0f m2  %s" % (p["kind"], p["name"][:40], a, p["note"]))
    for s in stairs:
        print("  stair   %-40s %.1f m long, %+.1f m, %d steps%s" % (s["note"][:40], s["length"], s["z1"] - s["z0"], s["steps"], " (cut)" if s["cut"] else ""))


_DEEP = None


def piece_lip(pc, all_pieces=None, support=None):
    """How far a piece's rim wall drops below its top. A band of the city's front that a basin (or the amphitheater, or
    the balcony) hangs on drops, all along it, to below the deepest of them: one uniform tall wall (the painting's
    white walls), never a wall that deepens only where a basin is (that left a row of teeth between them)."""
    global _DEEP
    lip = (support or SUPPORT)[pc["kind"]][0]
    if pc["kind"] != "band" or all_pieces is None: return lip
    if _DEEP is None:
        _DEEP = [(unary_union([Polygon(c["polygon"], c.get("holes", [])).buffer(0) for c in p["cells"]]),
                  min(c["height"] for c in p["cells"]) - SUPPORT[p["kind"]][2]) for p in all_pieces if p["kind"] in DEEP_KINDS]
    U = unary_union([Polygon(c["polygon"], c.get("holes", [])).buffer(0) for c in pc["cells"]])
    top = max(c["height"] for c in pc["cells"])
    for g, bottom in _DEEP:
        if g.distance(U) < 12.0: lip = max(lip, top - bottom + 6.0)
    return lip


def underside(pc, xy, all_pieces=None, support=None):
    """A piece's underside at points (n, 2) inside it: from its rim (lip below its top) falling in at its keel to its
    deepest, measured in from its FREE rim (where it hangs over air; never from where it meets the city's ground).
    A band of the city's front runs its wall down past any basin hung on it (so the basin hangs on a tall wall)."""
    global _DEEP
    sup = (support or SUPPORT)[pc["kind"]]
    lip, keel, deepest = sup
    xy = np.asarray(xy, float)
    cells = [(Polygon(c["polygon"], c.get("holes", [])).buffer(0), c["height"]) for c in pc["cells"]]
    h = np.full(len(xy), np.inf)
    for c, ch in cells:
        inside_ = shapely.contains_xy(c.buffer(0.05), xy[:, 0], xy[:, 1])
        h = np.where(inside_, np.minimum(h, ch), h)
    h = np.where(np.isfinite(h), h, max(ch for _, ch in cells))
    free = [LineString(l) for l in pc.get("free", []) if len(l) > 1]
    rim = unary_union(free) if free else unary_union([c.boundary for c, _ in cells])
    d = shapely.distance(shapely.points(xy), rim)
    lip_p = np.full(len(xy), piece_lip(pc, all_pieces, support))
    return h - lip_p - np.minimum(np.tan(np.radians(keel)) * d, max(deepest - lip, 0.0))


def stair(low, high, z_low, z_high, width, note, cut=False):
    """A straight flight from `low` (at z_low) to `high` (at z_high), `width` m wide."""
    length = float(np.linalg.norm(np.asarray(high) - np.asarray(low)))
    steps = max(1, int(math.ceil(abs(z_high - z_low) / STAIR_RISE)))
    return {"a": P2(low), "b": P2(high), "z0": float(z_low), "z1": float(z_high), "width": width, "length": length,
            "steps": steps, "cut": cut, "note": note}


def river_poly(r):
    pts = r["points"]
    segs = []
    for a, b in zip(pts, pts[1:]):
        w = ((a[2] if len(a) > 2 else r["width"]) + (b[2] if len(b) > 2 else r["width"])) / 2
        segs.append(LineString([a[:2], b[:2]]).buffer(w / 2, quad_segs=6))
    return unary_union(segs)


def amphitheater(part, lv_bottom, plan):
    """Seating steps from the city's level at the wall down to the stage at its outer edge (lv_bottom)."""
    city = unary_union([poly(d["points"]) for d in plan["districts"] if d["name"] == "South city"])
    # the stage: the point of the amphitheater farthest from the city; the seats are rings round it
    ext = np.array(part.exterior.coords)
    far = ext[np.argmax([city.distance(Point(*p)) for p in ext])]
    S = Point(*far)
    R = max(S.distance(Point(*p)) for p in ext)
    drop = CITY - lv_bottom
    n = int(math.ceil(drop / 0.4))
    r0 = 0.32 * R
    cells = [(part.intersection(S.buffer(r0, quad_segs=32)), lv_bottom)]
    for k in range(n):
        ra = r0 + (R - r0) * k / n; rb = r0 + (R - r0) * (k + 1) / n + (5 if k == n - 1 else 0)
        ring = S.buffer(rb, quad_segs=32).difference(S.buffer(ra, quad_segs=32)).intersection(part)
        for c in parts(ring, 0.2): cells.append((c, lv_bottom + drop * (k + 1) / n))
    return cells


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "pieces"
    if mode == "pieces":
        make_pieces()
    else:
        import blockout_meshes
        blockout_meshes.main()

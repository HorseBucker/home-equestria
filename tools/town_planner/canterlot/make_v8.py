"""V8 of the Canterlot plan, from the hand-edited V7 (walls, gates, the mountain pushed back to the basins).

    python tools/town_planner/canterlot/make_v8.py [in=canterlot_planV7.json] [out=canterlot_planV8.json]

  * the Lake Canal and the castle moat's two branches put back on the Centre's ring and the castle's touching point
    (V7 had them dragged ~1 m off it, which opened cracks along the canal)
  * the castle's crenellated wall on a true circle just inside the castle's edge (its outer face on the moat's bank)
  * the South city, Inner crescent, Lower crescent and the harbor connector rebuilt to their walls: each district is
    the ground its walls, rivers and neighbours close round; an outer wall stands on the district's edge, a wall
    between two districts on their shared edge
  * the viewing area: a round balcony on the South city's wall overhanging the Spillway Pool (as in the painting)
  * the South Basin: a stone bowl flush against the South city's south wall, moved back and left so the East River
    falls into its north-east tip off the end of the land; Garden Brook falls over the wall into it
  * the basins are pony-made stone bowls hung on the walls (support: "masonry"), not mountain: the mountain's
    footprint ends at their rims, and each basin has an overflow spilling on down below the city
"""
import json
import math
import os
import sys

import numpy as np
from shapely import affinity
from shapely.geometry import LineString, MultiPolygon, Point, Polygon
from shapely.ops import nearest_points, substring, unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV7.json")
DST = os.path.join(HERE, sys.argv[2] if len(sys.argv) > 2 else "canterlot_planV8.json")
plan = json.load(open(SRC, encoding="utf-8"))

CASTLE_C, CASTLE_R = np.array([668.9, -2181.4]), 55.0
CENTRE_C, CENTRE_R = np.array([823.0, -2270.4]), 115.5
TOUCH = (719.73, -2210.76)          # where the castle's moat meets the ring river (the moat's two branches start here)
THROUGH = ("Garden Brook",)          # brooks that run through a district (not its edge)
VIEW_R, VIEW_IN = 6.0, 19.0         # the viewing balcony's radius, and its centre's distance from the pool's centre
SB_FROM_X, SB_TO_X = 815.0, 918.0   # the South Basin along the south wall: east of the amphitheater, to the NE tip
SB_AREA, SB_N = 5000.0, 2.4         # its area (as V7's) and how square its bowl is (2 = an ellipse)
RIM = 4.0                           # a basin's stone rim round its pool
SUPPORT = "masonry"                 # the white stone of the walls, docks and platforms

P2 = lambda p: [round(float(p[0]), 2), round(float(p[1]), 2)]
D = lambda name, **kw: [d for d in plan["districts"] if d["name"] == name and all(d.get(k) == v for k, v in kw.items())]
R = {r["name"]: r for r in plan["rivers"] if r.get("name")}
poly = lambda pts: Polygon([p[:2] for p in pts]).buffer(0)
log = []

# ---------------- the canal and the moat's branches back on the ring ----------------
# (V7 moved each whole river by a constant offset: undo it, so they start exactly at the touching point)
def shift_to(r, end, target):
    p = r["points"][end]; dx, dz = target[0] - p[0], target[1] - p[1]
    for q in r["points"]: q[0] = round(q[0] + dx, 2); q[1] = round(q[1] + dz, 2)
    return math.hypot(dx, dz)
log.append("Lake Canal moved back %.2f m" % shift_to(R["Lake Canal"], -1, TOUCH))
log.append("Royal Spillway moved back %.2f m" % shift_to(R["Royal Spillway"], 0, TOUCH))
log.append("West Channel moved back %.2f m" % shift_to(R["West Channel"], 0, TOUCH))


def keep_clear(r, centre_of, min_r_of, idx, passes=6, margin=0.0):
    """Push r's points (only those in idx) out until each one's near bank clears min_r_of(point), smoothing between."""
    pts = r["points"]; moved = 0.0
    for _ in range(passes):
        for i in idx:
            p = np.array(pts[i][:2], float); w = (pts[i][2] if len(pts[i]) > 2 else r["width"]) / 2
            c, rr = centre_of(p), min_r_of(p) + w + margin
            d = p - c; n = np.linalg.norm(d)
            if n < rr:
                q = c + d / n * rr; moved = max(moved, rr - n); pts[i][0], pts[i][1] = P2(q)
        for i in idx[1:-1]:                     # (eased into the course either side)
            for k in (0, 1): pts[i][k] = round((pts[i - 1][k] + 2 * pts[i][k] + pts[i + 1][k]) / 4, 2)
    return moved


for name in ("Royal Spillway", "West Channel"):
    rv = R[name]
    idx = [i for i, q in enumerate(rv["points"]) if 0 < i < len(rv["points"]) - 3 and np.hypot(q[0] - CASTLE_C[0], q[1] - CASTLE_C[1]) < CASTLE_R + 14]
    m_ = keep_clear(rv, lambda p: CASTLE_C, lambda p: CASTLE_R, idx)
    for i in idx:                               # (the last pass smoothed: enforce once more, unsmoothed)
        p = np.array(rv["points"][i][:2]); w = (rv["points"][i][2] if len(rv["points"][i]) > 2 else rv["width"]) / 2
        n = np.hypot(*(p - CASTLE_C))
        if n < CASTLE_R + w: rv["points"][i][0], rv["points"][i][1] = P2(CASTLE_C + (p - CASTLE_C) / n * (CASTLE_R + w))
        # (its inner bank on the castle's edge round the castle, as before: only the turns move out)
    log.append("%s's turn eased clear of the castle's edge (up to %.1f m)" % (name, m_))
_w3 = LineString([p[:2] for p in plan["walls"][3]["points"]])
er = R["East River"]; moved_e = 0.0
for i, q in enumerate(er["points"]):
    p = Point(q[:2])
    if not (900 < q[0] < 1000): continue
    w = (q[2] if len(q) > 2 else er["width"]) / 2
    need = plan["walls"][3].get("thickness", 2.5) / 2 + w + 0.3
    taper = min(1.0, (q[0] - 900) / 8, (1000 - q[0]) / 15)       # (eased back to its own course at both ends)
    dd = _w3.distance(p)
    if dd < need:
        n_ = np.array(p.coords[0]) - np.array(nearest_points(_w3, p)[0].coords[0]); n_ /= max(1e-9, np.linalg.norm(n_))
        sh = (need - dd) * taper; q[0], q[1] = P2(np.array(q[:2]) + n_ * sh); moved_e = max(moved_e, sh)
log.append("East River moved off the south wall's face (up to %.1f m)" % moved_e)

# ---------------- the castle's wall: a true circle, outer face on the castle's edge ----------------
walls = plan["walls"]
wr = CASTLE_R - walls[0].get("thickness", 2.5) / 2
ang = lambda p: math.degrees(math.atan2(p[1] - CASTLE_C[1], p[0] - CASTLE_C[0]))
a0s, a0e = ang(walls[0]["points"][0]), ang(walls[0]["points"][-1])        # east half: south seam -> gate
a1s, a1e = ang(walls[1]["points"][0]), ang(walls[1]["points"][-1])        # west half: south seam -> gate
seam = (a0s + a1s) / 2                                                    # (a 3 m slit at the south closed)
def arc(a, b):
    n = max(2, int(abs(b - a) / 3) + 1)
    return [P2(CASTLE_C + wr * np.array([math.cos(math.radians(t)), math.sin(math.radians(t))])) for t in np.linspace(a, b, n)]
walls[0]["points"] = arc(seam, a0e)
walls[1]["points"] = arc(seam, a1e + 360 if a1e < seam else a1e)
g1 = plan["gates"][1]; ga = math.radians(ang((g1["x"], g1["z"])))
g1["x"], g1["z"] = P2(CASTLE_C + wr * np.array([math.cos(ga), math.sin(ga)]))

# ---------------- what is never district ground ----------------
def river_water(r, shrink=0.25):
    pts = r["points"]; parts = []
    for a, b in zip(pts, pts[1:]):
        w = ((a[2] if len(a) > 2 else r["width"]) + (b[2] if len(b) > 2 else r["width"])) / 2
        parts.append(LineString([a[:2], b[:2]]).buffer(max(0.5, w / 2 - shrink)))
    return unary_union(parts)
line = lambda r: LineString([q[:2] for q in r["points"]])

castle = poly(D("Castle")[0]["points"]); centre = poly(D("Centre")[0]["points"])
terr = {d.get("level"): d for d in D("Cliff terrace")}         # -30 West, -35 Royal (Spillway), -10 amphitheater, -60 South
view = D("viewing area, connected to south district")[0]
pool = next(l for l in plan["lakes"] if l["name"] == "Spillway Pool")
pp = np.array(pool["points"], float)[:, :2]; PC = pp.mean(0)
PR = float(np.hypot(*(pp - PC).T).mean())

# the viewing balcony: centred VIEW_IN m out from the pool's centre toward the gap in the wall it opens from
W4, W5 = walls[4], walls[5]
gap = (np.array(W4["points"][-1][:2]) + np.array(W5["points"][0][:2])) / 2
u = (gap - PC) / np.linalg.norm(gap - PC)
VC = PC + VIEW_IN * u
view_poly = Point(VC).buffer(VIEW_R, 64)
log.append("viewing balcony at (%.1f, %.1f) r %.0f: %.1f m of it over the pool (r %.1f), %.1f m past the wall's gap"
           % (*VC, VIEW_R, PR - (VIEW_IN - VIEW_R), PR, VIEW_IN + VIEW_R - np.linalg.norm(gap - PC)))

water = unary_union([river_water(r) for r in plan["rivers"] if not (r.get("name") or "").startswith(THROUGH)] +
                    [poly(l["points"]) for l in plan["lakes"]])
fixed = unary_union([centre, castle, view_poly, poly(D("North bank")[0]["points"]),
                     poly(terr[-30]["points"]), poly(terr[-10]["points"])])
blocked = unary_union([water, fixed])

# ---------------- the walls, and the short links that close them (gates, and onto rivers and basins) ----------------
WL = [LineString([p[:2] for p in w["points"]]) for w in walls]
end = lambda i, k: walls[i]["points"][k][:2]
def onto(p, geom):                      # from p to (just inside) the nearest point of geom
    q = nearest_points(Point(p), geom)[1]
    v = np.array(q.coords[0]) - p; n = np.linalg.norm(v)
    return LineString([p, tuple(np.array(q.coords[0]) + (v / n if n > 1e-6 else 0) * 1.0)])
links = [onto(end(2, 0), line(R["East River"])),       # South city: the East River, its walls round to the moat
         LineString([end(2, -1), end(3, 0)]),             #   gate G0
         LineString([end(3, -1), end(20, -1)]), LineString([end(20, 0), end(4, 0)]),   # the amphitheater
         LineString([end(4, -1), end(5, 0)]),             #   the viewing balcony's opening
         onto(end(5, -1), line(R["Royal Spillway"])),
         onto(end(13, 0), line(R["West Channel"])),       # Inner / Lower crescent / connector
         LineString([end(13, -1), end(10, 0)]), LineString([end(10, 0), end(14, 0)]),
         LineString([end(14, -1), end(15, 0)]),           #   gate G3
         onto(end(15, -1), line(R["North River"])),
         onto(end(6, 0), poly(terr[-30]["points"]).exterior),
         LineString([end(6, -1), end(7, 0)]), LineString([end(7, -1), end(8, 0)]),   # the harbor's piers' openings
         LineString([end(8, -1), end(9, 0)]), LineString([end(9, -1), end(10, -1)]),
         LineString([end(10, -1), end(11, 0)]), LineString([end(11, -1), end(12, 0)]),  # gate G5
         onto(end(12, -1), line(R["North River"]))]
OUTER = [2, 3, 4, 5, 6, 7, 8, 9, 11, 12]          # a district's edge (the wall stands on it, its outer face the edge)
INNER = [10, 13, 14, 15]                          # between two districts (on their shared edge)
outer_band = unary_union([WL[i].buffer(walls[i].get("thickness", 2.5) / 2, cap_style=2) for i in OUTER] +
                         [links[k].buffer(1.25, cap_style=2) for k in (1, 2, 3, 4, 11, 12, 13, 14, 15, 16, 17)])
barrier = unary_union([WL[i] for i in OUTER + INNER + [20]] + links).buffer(0.01)   # (20: the amphitheater's rail)

# ---------------- the four walled districts ----------------
TARGETS = ["South city", "Inner crescent", "Lower crescent", "Inner Crescent sky harbor connector"]
old = {n: poly(D(n)[0]["points"]) for n in TARGETS}
seed = {n: old[n].representative_point() for n in TARGETS}
env = unary_union([g.buffer(30) for g in old.values()])
pieces = env.difference(blocked).difference(barrier)
pieces = list(pieces.geoms) if isinstance(pieces, MultiPolygon) else [pieces]
region = {}
for n in TARGETS:
    hit = [g for g in pieces if g.contains(seed[n])]
    assert len(hit) == 1, n
    region[n] = hit[0]
for a in TARGETS:
    for b in TARGETS:
        assert a >= b or not region[a].equals(region[b]), "walls leak between %s and %s" % (a, b)
for n in TARGETS:
    g = region[n]
    # the outer walls' thickness on its edge; across an inner wall, the 2 cm seam the barrier left closed
    g = unary_union([g, outer_band.intersection(g.buffer(2.0)), g.buffer(0.011)]).difference(blocked)
    for m in TARGETS:
        if m != n and m in region and TARGETS.index(m) < TARGETS.index(n): g = g.difference(region[m])
    g = max(g.geoms, key=lambda x: x.area) if isinstance(g, MultiPolygon) else g
    g = Polygon(g.exterior, [h for h in g.interiors if Polygon(h).area > 30])   # (slivers closed)
    if len(g.interiors): log.append("  %s keeps %d holes" % (n, len(g.interiors)))
    region[n] = g.simplify(0.05)
    log.append("%-38s %6.0f m2 -> %6.0f m2" % (n, old[n].area, region[n].area))
    D(n)[0]["points"] = [P2(p) for p in list(region[n].exterior.coords)[:-1]]
inside = unary_union(list(region.values()))

# ---------------- the Spillway Pool's basin flush on the wall; the balcony ----------------
t35 = poly(terr[-35]["points"]).difference(inside)
t35 = max(t35.geoms, key=lambda x: x.area) if isinstance(t35, MultiPolygon) else t35
terr[-35]["points"] = [P2(p) for p in list(t35.simplify(0.05).exterior.coords)[:-1]]
view["points"] = [P2(p) for p in list(view_poly.simplify(0.05).exterior.coords)[:-1]]
view["note"] = ("a round balcony off the South city's wall, a couple of stairs down from the street, overhanging the "
                "Spillway Pool 25 m below it (as in the painting)")
view["support"] = SUPPORT

# ---------------- the South Basin: a stone bowl on the south wall ----------------
W3 = WL[3]
def at_x(x):                            # the point of the south wall at this x
    c = np.array(W3.coords); i = np.argsort(c[:, 0]); return np.array([x, np.interp(x, c[i, 0], c[i, 1])])
A, B = at_x(SB_FROM_X), at_x(SB_TO_X)
mid, along = (A + B) / 2, (B - A) / np.linalg.norm(B - A)
out_n = np.array([-along[1], along[0]])
if inside.contains(Point(mid + 20 * out_n)): out_n = -out_n           # away from the city (the wall bows out)
ha = np.linalg.norm(B - A) / 2
def bowl(a, b):
    t = np.linspace(0, 2 * math.pi, 241)[:-1]
    c, s = np.cos(t), np.sin(t)
    x = a * np.sign(c) * np.abs(c) ** (2 / SB_N); y = b * np.sign(s) * np.abs(s) ** (2 / SB_N)
    return Polygon([mid + xi * along + yi * out_n for xi, yi in zip(x, y)])
wall_and_city = unary_union([inside, poly(terr[-10]["points"])])
lo, hi = 20.0, 120.0
for _ in range(40):                     # its depth out from the wall for the area wanted
    bb = (lo + hi) / 2
    if bowl(ha, bb).difference(wall_and_city).area < SB_AREA: lo = bb
    else: hi = bb
sb = bowl(ha, bb).difference(wall_and_city)
sb = max(sb.geoms, key=lambda x: x.area) if isinstance(sb, MultiPolygon) else sb
sb = sb.buffer(-2.0, join_style=1).buffer(2.0, join_style=1)            # (its corners at the wall rounded)
sp = bowl(ha - RIM, bb - RIM).difference(wall_and_city.buffer(1.0))     # the pool: to 1 m from the wall's face,
sp = max(sp.geoms, key=lambda x: x.area) if isinstance(sp, MultiPolygon) else sp   # so the falls land in water
sp = sp.buffer(-2.0, join_style=1).buffer(2.0, join_style=1)
t60 = terr[-60]
log.append("South Basin: %.0f m along the wall x %.0f m out; terrace %.0f m2, pool %.0f m2 (were %.0f, %.0f); moved %.0f m"
           % (2 * ha, bb, sb.area, sp.area, poly(t60["points"]).area,
              poly(next(l for l in plan["lakes"] if l["name"] == "South Basin")["points"]).area,
              np.linalg.norm(np.array(sb.centroid.coords[0]) - np.array(poly(t60["points"]).centroid.coords[0]))))
t60["points"] = [P2(p) for p in list(sb.simplify(0.05).exterior.coords)[:-1]]
t60["note"] = ("the South Basin, the lowest part of the city: a stone bowl hung on the South city's south wall, 60 m "
               "below it. The East River falls into its north-east tip off the end of the land; Garden Brook falls "
               "over the wall into it")
next(l for l in plan["lakes"] if l["name"] == "South Basin")["points"] = [P2(p) for p in list(sp.simplify(0.05).exterior.coords)[:-1]]

def cut_at(r, geom, entering):
    """r's course up to where it enters geom (entering) or leaves it (not entering); returns the end and direction."""
    pts = r["points"]; L = line(r)
    xs = L.intersection(geom.boundary)
    cand = [xs] if xs.geom_type == "Point" else list(getattr(xs, "geoms", []))
    cand = [c for c in cand if c.geom_type == "Point"]
    s = min(L.project(c) for c in cand) if entering else max(L.project(c) for c in cand)
    kept = substring(L, 0, s)
    cs = list(kept.coords)
    w_end = pts[-1][2] if len(pts[-1]) > 2 else r["width"]
    widths = [q[2] if len(q) > 2 else r["width"] for q in pts]
    r["points"] = [P2(c) + [widths[min(i, len(widths) - 1)]] for i, c in enumerate(cs[:-1])] + [P2(cs[-1]) + [w_end]]
    d = np.array(cs[-1]) - np.array(cs[max(0, len(cs) - 4)])
    return cs[-1], math.atan2(d[0], d[1])

falls = {f["name"]: f for f in plan["falls"]}
(ex, ez), yaw = cut_at(R["East River"], sb, True)
falls["East Falls"].update(x=round(ex, 2), z=round(ez, 2), yaw=round(yaw, 4), drop=60.0)
sp = sp.union(Point(ex, ez).buffer(6.0).intersection(sb.buffer(-1.0)).difference(wall_and_city.buffer(1.0)))
sp = max(sp.geoms, key=lambda x: x.area) if isinstance(sp, MultiPolygon) else sp
sp = sp.buffer(1.5, join_style=1).buffer(-1.5, join_style=1).intersection(sb.buffer(-1.0))
next(l for l in plan["lakes"] if l["name"] == "South Basin")["points"] = [P2(p) for p in list(sp.simplify(0.05).exterior.coords)[:-1]]
log.append("East Falls %.1f m from the pool" % Point(ex, ez).distance(sp))
south_face = inside.union(sb)       # Garden Brook: over the wall's outer face, into the basin
gb = R["Garden Brook"]; L = line(gb)
xs = L.intersection(inside.boundary)
cand = [c for c in ([xs] if xs.geom_type == "Point" else list(getattr(xs, "geoms", []))) if c.geom_type == "Point"]
s = max(L.project(c) for c in cand)
cs = list(substring(L, 0, s).coords)
gb["points"] = [P2(c) + [gb["width"]] for c in cs]
d = np.array(cs[-1]) - np.array(cs[-4])
falls["Garden Falls"].update(x=round(cs[-1][0], 2), z=round(cs[-1][1], 2), yaw=round(math.atan2(d[0], d[1]), 4), drop=60.0)

# ---------------- the stone bowls: masonry, and each one's overflow on down below the city ----------------
for lv, what in ((-30, "the West Pool's basin"), (-35, "the Spillway Pool's basin")):
    terr[lv]["note"] = (what + ": a round stone bowl hung below the castle's moat, almost filled by its pool; the moat "
                        "falls in over its lip and its overflow spills on down below the castle")
terr[-10]["note"] = "the viewing terrace (amphitheater), set into the South city's south wall"
for lv in (-30, -35, -60, -10): terr[lv]["support"] = SUPPORT
D("Castle")[0]["support"] = SUPPORT
for d in D("Sky Harbor"): d["support"] = SUPPORT
plan["falls"] = [f for f in plan["falls"] if not f.get("overflow")]
def overflow(name, shape, centre, toward_deg_list, drop):
    for k, t in enumerate(toward_deg_list):
        v = np.array([math.cos(math.radians(t)), math.sin(math.radians(t))])
        q = nearest_points(shape.exterior, Point(np.array(centre) + 200 * v))[0].coords[0]
        plan["falls"].append({"name": "%s overflow%s" % (name, "" if len(toward_deg_list) == 1 else " %d" % (k + 1)),
                              "x": round(q[0], 2), "z": round(q[1], 2), "yaw": round(math.atan2(v[0], v[1]), 4),
                              "drop": drop, "overflow": True})
away = lambda c: math.degrees(math.atan2(c[1] - CENTRE_C[1], c[0] - CENTRE_C[0]))     # out from the city, to the air
wp = np.array(next(l for l in plan["lakes"] if l["name"] == "West Pool")["points"], float)[:, :2].mean(0)
overflow("West Pool", poly(terr[-30]["points"]), wp, [away(wp)], 120.0)
overflow("Spillway Pool", t35, PC, [away(PC) - 35, away(PC) + 35], 120.0)     # two chutes, as in the painting
sbc = np.array(sb.centroid.coords[0])
overflow("South Basin", sb, sbc, [away(sbc)], 120.0)

# ---------------- the mountain ends at the bowls' rims ----------------
gr = plan["greens"][0]; foot = poly(gr["points"])
from shapely.geometry import box
amph = poly(terr[-10]["points"])
w4 = np.array([p[:2] for p in plan["walls"][4]["points"]], float)
w4_top = [tuple(p) for p in w4 if p[1] < -2078] + [(float(np.interp(-2078, w4[::-1, 1], w4[::-1, 0])), -2078.0)]
beside = unary_union([t35, view_poly, Polygon(w4_top + [tuple(t35.centroid.coords[0])]).buffer(0)]).convex_hull.difference(inside)
between = amph.union(sb).convex_hull.difference(inside).union(beside)   # (and the rock between the Spillway bowl and W4)          # (the amphitheater is stone too: no rock tooth
                                                                  # left between it and the South Basin's bowl)
bowls = unary_union([poly(terr[-30]["points"]), t35, sb, between]).buffer(1.0)
for nm, g in (("West Pool", poly(terr[-30]["points"])), ("Spillway Pool", t35), ("South Basin", sb)):
    log.append("  %s's bowl: %.0f m2 of it was over the mountain" % (nm, g.intersection(foot).area))
cut = foot.difference(bowls)
cut = max(cut.geoms, key=lambda x: x.area) if isinstance(cut, MultiPolygon) else cut
win = bowls.buffer(8)
smooth = cut.buffer(-4.0, join_style=1).buffer(4.0, join_style=1)        # (the cusps where a rim meets the edge, and
                                                                         # teeth of rock left between two bowls)
cut = cut.difference(win).union(smooth.intersection(win)).buffer(0)
cut = max(cut.geoms, key=lambda x: x.area) if isinstance(cut, MultiPolygon) else cut
gr["points"] = [P2(p) for p in list(cut.simplify(0.05).exterior.coords)[:-1]]

# ---------------- notes ----------------
for n in plan["notes"]:
    if n["text"].startswith("a couple of stairs leading down to this viewing area"):
        n["x"], n["z"] = P2(VC + 9 * u)
if not any(n["text"].startswith("The basins and the castle sit on") for n in plan["notes"]):
    plan["notes"].append({"x": round(float(CASTLE_C[0] - 20), 2), "z": round(float(CASTLE_C[1] + 70), 2),
                          "text": "The basins and the castle sit on white pony-made stone bowls (the walls', docks' and "
                                  "platforms' masonry), not mountain rock; their overflows pour on down below the castle"})
plan["frame"] = dict(plan.get("frame") or {}, note=((plan.get("frame") or {}).get("note", "") + " V8").strip())

# ======================= write =======================
out = json.dumps(plan, indent="\t")
open(DST, "w", encoding="utf-8").write(out)
js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
head = text[:text.index("window.CANTERLOT = ")]
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
blue = json.loads(out); blue["reference"] = dict(blue.get("reference") or {}, opacity=0.5)
data["blueprint"] = blue
open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")
print("\n".join(log))
print("wrote %s and data/canterlot.js" % os.path.basename(DST))

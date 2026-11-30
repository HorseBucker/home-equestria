"""V10 of the Canterlot plan, from the hand-edited V9 (V8 + notes and the viewing balcony's balustrade, W21).

    python tools/town_planner/canterlot/make_v10.py [in=canterlot_planV9.json] [out=canterlot_planV10.json]

  * the mountain no longer juts out between the Spillway Pool and the amphitheater: from the amphitheater to the
    castle it ends on the outer face of the South city's walls (W4, W5)
  * the viewing balcony: the hand-drawn balustrade (W21) is its outline, scaled to the painting (about 0.3 of the pool's
    width long), smoothed; the South city meets it at the wall's gap
  * the harbor's northern hub is round (radius HUB_R, like the other hubs), its arms run in to it; its balustrade
    (W19) follows the new outline
  * the Lake Canal leaves the Falls Lake thin and widens out as it reaches the Centre's ring (between the Centre
    and the South city); the North bank and the South city come out to its new banks
  * the three working notes removed
"""
import json
import math
import os
import sys

import numpy as np
from shapely.geometry import LineString, MultiPolygon, Point, Polygon
from shapely.ops import nearest_points, substring, unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV9.json")
DST = os.path.join(HERE, sys.argv[2] if len(sys.argv) > 2 else "canterlot_planV10.json")
plan = json.load(open(SRC, encoding="utf-8"))

CASTLE_C, CASTLE_R = np.array([668.9, -2181.4]), 55.0
CENTRE_C, CENTRE_R = np.array([823.0, -2270.4]), 115.5
VIEW_LONG, VIEW_WIDE = 12.5, 8.0       # m: the balcony, out from the wall and across (the painting: ~0.3 and ~0.2 of
                                       # the 42 m pool)
HUB_R = 13.0                           # m: the northern hub's radius (the harbor's other round hubs are ~24 m across)
HUB_ARM = 4.0                          # m: its arms. width
WALK_W = 4.5                           # m: its walkway to the big dock (as it was)
CANAL_THIN, CANAL_WIDE = 7.0, 10.0     # m: the Lake Canal from the lake, and round the Centre
THIN_TO, WIDE_AT = 80.0, 140.0         # m along it: thin this far, wide (on the ring) here
P2 = lambda p: [round(float(p[0]), 2), round(float(p[1]), 2)]
poly = lambda pts: Polygon([p[:2] for p in pts]).buffer(0)
largest = lambda g: max(g.geoms, key=lambda x: x.area) if isinstance(g, MultiPolygon) else g
outline = lambda g: [P2(p) for p in list(g.simplify(0.05).exterior.coords)[:-1]]
D = lambda name, **kw: [d for d in plan["districts"] if d["name"] == name and all(d.get(k) == v for k, v in kw.items())]
R = {r["name"]: r for r in plan["rivers"] if r.get("name")}
walls = plan["walls"]
log = []


def river_water(r):
    pts = r["points"]
    return unary_union([LineString([a[:2], b[:2]]).buffer(((a[2] if len(a) > 2 else r["width"]) +
                                                           (b[2] if len(b) > 2 else r["width"])) / 4)
                        for a, b in zip(pts, pts[1:])])


sc_d, nb_d = D("South city")[0], D("North bank")[0]
sc, nb = poly(sc_d["points"]), poly(nb_d["points"])

# ---------------- the Lake Canal: thin from the lake, wide on the ring ----------------
canal = R["Lake Canal"]
old_water = river_water(canal)
P = np.array([q[:2] for q in canal["points"]], float)
s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P, axis=0).T))])
for q, si in zip(canal["points"], s):
    if si >= WIDE_AT: break
    t = min(1.0, max(0.0, (si - THIN_TO) / (WIDE_AT - THIN_TO)))
    q[2] = round(CANAL_THIN + (CANAL_WIDE - CANAL_THIN) * t * t * (3 - 2 * t), 2)
new_water = river_water(canal)
freed = old_water.difference(new_water).difference(unary_union([poly(l["points"]) for l in plan["lakes"]]))
gained = {"South city": 0.0, "North bank": 0.0}
for piece in (freed.geoms if hasattr(freed, "geoms") else [freed]):
    if piece.area < 0.01: continue
    for name, g in (("South city", sc), ("North bank", nb)):
        if piece.distance(g) < 0.6:
            gained[name] += piece.area
            if name == "South city": sc = sc.union(piece.buffer(0.02))
            else: nb = nb.union(piece.buffer(0.02))
            break
sc, nb = largest(sc.buffer(0)), largest(nb.buffer(0))
log.append("Lake Canal %.0f m from the lake, widening to %.0f m on the ring; banks gained: South city %.0f m2, North "
           "bank %.0f m2" % (CANAL_THIN, CANAL_WIDE, gained["South city"], gained["North bank"]))

# ---------------- the viewing balcony: W21, to scale ----------------
W21 = np.array([p[:2] for p in walls[21]["points"]], float)
a_, b_ = W21[0], W21[-1]                                   # its two ends, on the South city's side
mid = (a_ + b_) / 2
tip = W21[np.argmax(np.hypot(*(W21 - mid).T))]
ax_ = (tip - mid) / np.linalg.norm(tip - mid); cr_ = np.array([-ax_[1], ax_[0]])
L0 = np.linalg.norm(tip - mid)
W0 = max(abs((W21 - mid) @ cr_)) * 2
k_l, k_w = VIEW_LONG / L0, VIEW_WIDE / W0
scaled = np.array([mid + ((p - mid) @ ax_) * k_l * ax_ + ((p - mid) @ cr_) * k_w * cr_ for p in W21])
ring = np.vstack([scaled, scaled[:1]])                     # closed (across its ends: the opening to the city)
for _ in range(3):                                         # smoothed (Chaikin), its two ends kept
    nxt = np.roll(ring[:-1], -1, 0); body = ring[:-1]
    sm = np.stack([0.75 * body + 0.25 * nxt, 0.25 * body + 0.75 * nxt], 1).reshape(-1, 2)
    ring = np.vstack([sm, sm[:1]])
base = Polygon([scaled[0] + 1.0 * ax_, scaled[-1] + 1.0 * ax_, scaled[-1] - 1.5 * ax_, scaled[0] - 1.5 * ax_])
balcony = Polygon(ring).union(base).buffer(0.8, join_style=1).buffer(-0.8, join_style=1)   # (its base square on the
                                                                                           # city, 1.5 m into it)
# its railing round the outside (not across the opening): the outline from one end round the tip to the other
rail_line = LineString([tuple(p) for p in ring])
ea, eb = rail_line.project(Point(scaled[0])), rail_line.project(Point(scaled[-1]))
lo_, hi_ = sorted((ea, eb))
seg = substring(rail_line, lo_, hi_)
if seg.length < rail_line.length / 2: seg = LineString(list(substring(rail_line, hi_, rail_line.length).coords) +
                                                       list(substring(rail_line, 0, lo_).coords)[1:])
inner = balcony.buffer(-walls[21].get("thickness", 0.6) / 2)
walls[21]["points"] = [P2(nearest_points(inner.exterior, Point(c))[0].coords[0]) for c in
                       seg.segmentize(1.0).coords]
view_d = D("viewing area, connected to south district")[0]
old_view = poly(view_d["points"])
# the South city: back over the old round balcony's notch (on the city's side of the wall's gap), round the new one
W4s, W5s = np.array(walls[4]["points"][-1][:2]), np.array(walls[5]["points"][0][:2])
gap_dir = (W4s - W5s) / np.linalg.norm(W4s - W5s); gap_n = np.array([-gap_dir[1], gap_dir[0]])
if sc.contains(Point(*(W5s + W4s) / 2 + 6 * gap_n)) is False and sc.contains(Point(*(W5s + W4s) / 2 - 6 * gap_n)): gap_n = -gap_n
half = Polygon([W5s - gap_dir * 2, W4s + gap_dir * 2, W4s + gap_dir * 2 + 30 * gap_n, W5s - gap_dir * 2 + 30 * gap_n])
sc = largest(sc.union(old_view.union(balcony.buffer(2.0)).intersection(half)).difference(balcony).buffer(0))
t_d = D("Cliff terrace", level=-35)[0]                      # (the Spillway basin's rim: back to the city's edge)
t_d["points"] = outline(largest(poly(t_d["points"]).difference(sc).buffer(0)))
view_d["points"] = outline(balcony)
log.append("balcony: %.1f m out x %.1f m across (W21 scaled x%.2f / x%.2f); %.0f m2, %.0f m2 of it over the pool; "
           "%.1f m of edge shared with the South city"
           % (VIEW_LONG, VIEW_WIDE, k_l, k_w, balcony.area,
              balcony.intersection(poly(next(l for l in plan["lakes"] if l["name"] == "Spillway Pool")["points"])).area,
              balcony.buffer(0.05).intersection(sc.boundary).length))

sc_d["points"] = outline(sc); nb_d["points"] = outline(nb)

# ---------------- the mountain ends on the South city's walls, from the amphitheater to the castle ----------------
gr = plan["greens"][0]; foot = poly(gr["points"])
wall_line = LineString([p[:2] for p in walls[4]["points"]] + [p[:2] for p in walls[5]["points"]])
sides = [wall_line.buffer(d, single_sided=True) for d in (70, -70)]
outside = max(sides, key=lambda g: g.difference(sc.buffer(3)).area)      # the side away from the city
castle_keep = Point(*CASTLE_C).buffer(CASTLE_R + 9)                       # (the castle keeps the rock drawn under it)
cut = outside.difference(sc.buffer(0.01)).difference(castle_keep).union(balcony)
before = foot.area
foot = largest(foot.difference(cut).buffer(0))
gr["points"] = outline(foot)
log.append("mountain: %.0f m2 of rock outside W4/W5 removed" % (before - foot.area))

# ---------------- the northern hub, round ----------------
h_d = max(D("Sky Harbor"), key=lambda d: poly(d["points"]).area)
H = poly(h_d["points"])
NOTE_AT = (729.27, -2555.09)                                  # the working note on it
core = largest(H.buffer(-4.0).buffer(4.0).intersection(Point(NOTE_AT).buffer(40)))   # the hub without its arms
core = largest(core.difference(Point(830, -2544).buffer(45)))                         # (not the big dock)
hc = np.array(core.centroid.coords[0])
# the hub's whole neighbourhood is redrawn: the round hub, its end platforms (pods) as they were, and each walkway
# one straight, even path (from a pod to the hub's centre, the main one on to the big dock, and the pod that hung off
# the main walkway square onto it)
DOCK_C, DOCK_R = np.array([830.0, -2544.0]), 40.5
_op = H.buffer(-2.6).buffer(2.6)
dock_shape = next(g for g in (_op.geoms if hasattr(_op, "geoms") else [_op]) if g.contains(Point(*DOCK_C)))
dock_shape = dock_shape.intersection(Point(*DOCK_C).buffer(DOCK_R + 6))       # (the big dock as drawn, its own edge)
region = Point(*hc).buffer(60).difference(dock_shape.buffer(0.5))
opened = H.buffer(-2.6).buffer(2.6).intersection(region)
pods = [g for g in (opened.geoms if hasattr(opened, "geoms") else [opened]) if 20 < g.area < 400]
to_dock = (DOCK_C - hc) / np.linalg.norm(DOCK_C - hc)
main = LineString([hc, DOCK_C - (DOCK_R - 3.0) * to_dock])
new_parts = [H.difference(region), Point(*hc).buffer(HUB_R, 64), main.buffer(WALK_W / 2, cap_style=2)]
for pod in pods:
    pc = np.array(pod.centroid.coords[0])
    radial = LineString([pc, hc])
    if radial.buffer(3.0).difference(H.buffer(3.0)).area < 40:            # (it came off the hub)
        new_parts += [pod, radial.buffer(HUB_ARM / 2, cap_style=2)]
    else:                                                               # (off the main walkway)
        q = np.array(main.interpolate(main.project(Point(*pc))).coords[0])
        new_parts += [pod, LineString([pc, q]).buffer(HUB_ARM / 2, cap_style=2)]
log.append("northern hub: %d end platforms, walkways straight (%.1f m; the main one %.1f m)" % (len(pods), HUB_ARM, WALK_W))
H2 = largest(unary_union(new_parts).buffer(1.0, join_style=1).buffer(-1.0, join_style=1))
log.append("northern hub: was %.0f x %.0f m, now a circle r %.0f at (%.1f, %.1f); harbor %.0f -> %.0f m2"
           % (core.bounds[2] - core.bounds[0], core.bounds[3] - core.bounds[1], HUB_R, *hc, H.area, H2.area))
h_d["points"] = outline(H2)
# its balustrade (W19): the new outline 0.3 m in, open where it was open (at gate G5)
w19 = walls[19]; old = w19["points"]
ring19 = LineString(H2.buffer(-w19.get("thickness", 0.6) / 2).exterior.coords)
pa, pb = ring19.project(Point(old[0][:2])), ring19.project(Point(old[-1][:2]))
gap_mid = Point(*(np.array(old[0][:2]) + old[-1][:2]) / 2)
lo_, hi_ = sorted((pa, pb))
inner_seg = substring(ring19, lo_, hi_)
outer_seg = LineString(list(substring(ring19, hi_, ring19.length).coords) + list(substring(ring19, 0, lo_).coords)[1:])
keep = outer_seg if inner_seg.distance(gap_mid) > outer_seg.distance(gap_mid) or inner_seg.length < outer_seg.length else inner_seg
keep = keep if keep.length > ring19.length / 2 else (outer_seg if keep is inner_seg else inner_seg)
if np.hypot(*(np.array(keep.coords[0]) - old[0][:2])) > np.hypot(*(np.array(keep.coords[-1]) - old[0][:2])):
    keep = LineString(list(keep.coords)[::-1])
w19["points"] = [P2(c) for c in keep.simplify(0.05).coords]

# ---------------- notes ----------------
plan["notes"] = [n for n in plan["notes"] if not (
    n["text"].startswith("remove this jutting terrain") or n["text"].startswith("River should be thinner") or
    n["text"].startswith("This part of the harbor looks weird"))]
fr = plan.get("frame") or {}
fr["note"] = fr.get("note", "").replace(" V8", "") + " V10"
plan["frame"] = fr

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

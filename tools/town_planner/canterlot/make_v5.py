"""Canterlot V5: the V4 hand plan at half size, seated into the mountain.

    python tools/town_planner/canterlot/make_v5.py [in=canterlot_planV4.json]

Writes canterlot_planV5.json and canterlot_plan.json (the plan build_mountain.py reads) beside this script, and the
planner's starting plan, references and view in data/canterlot.js.

  half size   every length of the city is halved about the centre plaza (ANCHOR). The marks round it (the mountain
              footprint, the rebuilt area, the Mountain tier, the roads) are halved with it near the city, so they
              meet it exactly where V4 drew them, and are left as drawn from FAR m out: the mountain keeps its V4
              extent. In between the change is smooth (a radial ease, no folds).
  widths      rivers and falls are halved too (no narrower than 5 m and 4 m); roads, bridges, gates and towers keep
              their widths (they are built for ponies, not drawn to the city's scale)
  levels      each district's level, m above the centre plaza, is in its "level" (build_mountain.py reads it):
              the South city on the Centre's level; the steps of V4 halved with the footprint
  footprint   the green (V4's lawn/garden mark) becomes the built footprint: the mountain under the city. Inside it
              everything stands on rock; what lies outside it projects over the drop. The castle is cut out of it (it
              hangs completely); the three docks, the cliff terraces and the harbor connector are added (they sit on
              ledges of the mountain)
"""
import json
import math
import os
import sys

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV4.json")
K = 0.5                                  # the city's scale
NEAR, FAR = 720.0, 1500.0                # m from the plaza: halved inside NEAR (the whole city), untouched beyond FAR
LEVEL = {"Centre": 0, "Inner crescent": 0, "South city": 0, "Inner Crescent sky harbor connector": 0,
         "Lower crescent": -4, "Castle": 0, "viewing area, connected to south district": -10, "North bank": 0}
# the castle on the Centre's level, the moat between them (build_mountain.py cuts it); the basins sunk deep below
# the city (2026-11-29: wanted far lower than V5's first -15..-25 m)
TERRACE_LEVEL = [(380, 480, -30, "the West Pool's basin"), (575, 700, -35, "the Royal Spillway's basin"),
                 (705, 815, -10, "the viewing terrace"), (825, 1060, -60, "the South Basin, the lowest part of the city")]
NORTH_RISE = 20                          # m the North bank climbs toward its far tip
DOCK_LEVELS = [8, 16, 24]                # middle dock, upper dock, viewing platform (south to north)

plan = json.load(open(SRC, encoding="utf-8"))
centre = next(d for d in plan["districts"] if d["name"] == "Centre")
ANCHOR = np.array([p[:2] for p in centre["points"]], float).mean(0)


def ease(r):
    """New distance from the plaza for a point r m out: K*r inside NEAR, r beyond FAR, a cubic Hermite between."""
    if r <= NEAR: return K * r
    if r >= FAR: return r
    t = (r - NEAR) / (FAR - NEAR); L = FAR - NEAR
    h00, h10, h01, h11 = 2 * t ** 3 - 3 * t ** 2 + 1, t ** 3 - 2 * t ** 2 + t, -2 * t ** 3 + 3 * t ** 2, t ** 3 - t ** 2
    return h00 * K * NEAR + h10 * K * L + h01 * FAR + h11 * 1.0 * L


def warp(x, z):
    dx, dz = x - ANCHOR[0], z - ANCHOR[1]
    r = math.hypot(dx, dz)
    if r < 1e-9: return float(ANCHOR[0]), float(ANCHOR[1])
    s = ease(r) / r
    return round(float(ANCHOR[0] + dx * s), 2), round(float(ANCHOR[1] + dz * s), 2)


def warp_points(points):
    return [list(warp(p[0], p[1])) + list(p[2:]) for p in points]


# the warp must not fold: check the ease is increasing
rs = np.linspace(0, FAR + 100, 4000); fs = np.array([ease(r) for r in rs])
assert np.all(np.diff(fs) > 0)

old_districts = [dict(d) for d in plan["districts"]]
for key in ("districts", "lakes", "roads", "edges", "greens", "tiers", "grounds", "woods", "fields", "walls", "hedges", "railways", "flats", "sites"):
    for item in plan.get(key, []):
        if key == "railways": continue
        item["points"] = warp_points(item["points"])
for r in plan["rivers"]:
    r["points"] = [list(warp(p[0], p[1])) + ([max(5.0, round(p[2] * K, 2))] if len(p) > 2 else []) for p in r["points"]]
    r["width"] = max(5.0, round(float(r["width"]) * K, 2))
for b in plan["bridges"]:
    b["a"] = list(warp(*b["a"])); b["b"] = list(warp(*b["b"]))
for key in ("notes", "towers", "gates", "anchors", "landmarks", "houses"):
    for it in plan.get(key, []):
        if "x" in it: it["x"], it["z"] = warp(it["x"], it["z"])
for f in plan["falls"]:
    f["x"], f["z"] = warp(f["x"], f["z"])
    f["width"] = max(4.0, round(float(f["width"]) * K, 1)); f["drop"] = round(float(f["drop"]) * K, 1)
ref = plan.get("reference")
if ref:
    ref["x"], ref["z"] = (round(float(ANCHOR[0] + (ref["x"] - ANCHOR[0]) * K), 1), round(float(ANCHOR[1] + (ref["z"] - ANCHOR[1]) * K), 1))
    ref["width"] = round(ref["width"] * K, 1)

# ---- levels ----
for d, old in zip(plan["districts"], old_districts):
    name = d["name"]
    if name == "Cliff terrace":
        cx = np.mean([p[0] for p in old["points"]])
        lv, what = next((l, w) for a, b, l, w in TERRACE_LEVEL if a <= cx <= b)
        d["level"] = lv; d["note"] = what + ": a ledge of the mountain below the cliff edge"
    elif name in LEVEL:
        d["level"] = LEVEL[name]
    if name == "South city":
        d["note"] = "the lower city across the river from the centre, on the centre's level; its outer cliff edge projects over the drop"
    if name == "North bank":
        d["level"] = 0; d["rise"] = NORTH_RISE
        d["note"] = "the slope between the North River, the falls and the centre, climbing %d m toward the mountain" % NORTH_RISE
    if name == "Castle":
        d["note"] = "the castle's promontory: it hangs off the mountain completely, held only where it meets the city"
    if name == "Lower crescent":
        d["note"] = "a step down from the inner crescent; its outer cliff edge projects over the drop"

# ---- the footprint: the mountain under the city ----
G = 1.0                                                    # raster, m
pts_all = np.array([p[:2] for k in ("districts", "greens") for it in plan[k] for p in it["points"]])
X0, Z0 = math.floor(pts_all[:, 0].min()) - 100, math.floor(pts_all[:, 1].min()) - 100
X1, Z1 = math.ceil(pts_all[:, 0].max()) + 100, math.ceil(pts_all[:, 1].max()) + 100
nx, nz = int((X1 - X0) / G) + 1, int((Z1 - Z0) / G) + 1
px = lambda pts: np.array([[(p[0] - X0) / G, (p[1] - Z0) / G] for p in pts], np.int32)


def mask(polys):
    m = np.zeros((nz, nx), np.uint8)
    for p in polys: cv2.fillPoly(m, [px(p)], 1)
    return m


disc = lambda r: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(r / G) + 1, 2 * int(r / G) + 1))
footprint = mask([g["points"] for g in plan["greens"]])
harbor = mask([d["points"] for d in plan["districts"] if d["name"] == "Sky Harbor"])
dt = cv2.distanceTransform(harbor, cv2.DIST_L2, 5) * G
gx = X0 + np.arange(nx) * G
work = np.where((gx > warp(720, -2700)[0])[None, :], dt, 0)          # the hubs over the drop all lie west of the docks
docks = []
for _ in range(3):
    v, u = np.unravel_index(np.argmax(work), work.shape)
    docks.append((X0 + u * G, Z0 + v * G, float(dt[v, u])))
    yy, xx = np.ogrid[:nz, :nx]
    work[(xx - u) ** 2 + (yy - v) ** 2 < ((dt[v, u] + 20) / G) ** 2] = 0
docks.sort(key=lambda d: d[1], reverse=True)
ledges = np.zeros((nz, nx), np.uint8)
for x, z, r in docks: cv2.circle(ledges, (int((x - X0) / G), int((z - Z0) / G)), int(r / G), 1, -1)
embedded = [d["points"] for d in plan["districts"] if d["name"] in ("Cliff terrace", "Inner Crescent sky harbor connector",
                                                                       "viewing area, connected to south district")]
ledges |= mask(embedded)
castle = mask([d["points"] for d in plan["districts"] if d["name"] == "Castle"])
F = footprint | ledges
F = cv2.morphologyEx(F, cv2.MORPH_CLOSE, disc(14))                   # no slivers between a ledge and the mountain
F[cv2.dilate(castle, disc(1)) > 0] = 0
n, lab, stats, _ = cv2.connectedComponentsWithStats(F, 4)
F = (lab == 1 + np.argmax(stats[1:, cv2.CC_STAT_AREA])).astype(np.uint8)
cs, _ = cv2.findContours(F, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
c = max(cs, key=cv2.contourArea)
c = cv2.approxPolyDP(c, 1.2 / G, True)[:, 0, :]
plan["greens"] = [{"points": [[round(X0 + u * G, 2), round(Z0 + v * G, 2)] for u, v in c],
                   "note": "the mountain footprint (V4's mark, halved round the city): the mountain under the city. Outside it the city projects over the drop"}]

# ---- frame, docks ----
xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
plan["frame"] = {"origin": [round(float(ANCHOR[0]), 2), round(float(ANCHOR[1]), 2)], "scale": round(1.15 * K, 3),
                 "bounds": [round(min(xs) - 90), round(max(xs) + 90), round(min(zs) - 90), round(max(zs) + 90)],
                 "note": "origin: the centre plaza. V5: V4 at half size, seated into the mountain (make_v5.py)."}
plan["docks"] = [{"x": round(x, 1), "z": round(z, 1), "radius": round(r, 1), "level": lv} for (x, z, r), lv in zip(docks, DOCK_LEVELS)]

out = json.dumps(plan, indent="\t")
for name in ("canterlot_planV5.json", "canterlot_plan.json"):
    open(os.path.join(HERE, name), "w", encoding="utf-8").write(out)

# ---- the planner's starting plan, references and view ----
js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
head = text[:text.index("window.CANTERLOT = ")]
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
if not data.get("v5"):
    for r in data["references"].values():
        r["x"] = round(float(ANCHOR[0] + (r["x"] - ANCHOR[0]) * K), 1); r["z"] = round(float(ANCHOR[1] + (r["z"] - ANCHOR[1]) * K), 1)
        r["width"] = round(r["width"] * K, 1)
    data["v5"] = True
blue = json.loads(out); blue["reference"] = dict(blue.get("reference") or {}, opacity=0.5)
data["blueprint"] = blue
data["view"] = {"x": 1100.0, "z": -2450.0, "scale": 0.45}
open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")

# ---- stats ----
area = lambda pts: 0.5 * abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1])))
city = [d for d in plan["districts"]]
cm = mask([d["points"] for d in city])
ys_, xs_ = np.nonzero(cm)
proj = cm & (F == 0)
print("anchor (plaza)", np.round(ANCHOR, 1))
print("city: %.0f x %.0f m (E-W x N-S), %.3f km2; %.0f%% projects over the drop (castle %.3f km2)" % (
    (xs_.max() - xs_.min()) * G, (ys_.max() - ys_.min()) * G, cm.sum() * G * G / 1e6, 100 * proj.sum() / cm.sum(),
    (castle.sum()) * G * G / 1e6))
print("footprint: %.2f km2, %d points" % (F.sum() * G * G / 1e6, len(c)))
print("docks", [(round(x), round(z), round(r)) for x, z, r in docks])
print("wrote canterlot_planV5.json, canterlot_plan.json, data/canterlot.js")

"""Canterlot shape plan, refined: takes a plan edited in the planner and cleans up its shapes.

    python tools/town_planner/canterlot/refine_canterlot_plan.py [in.json] [out.json]

In defaults to canterlot_planV2.json, out to canterlot_plan.json (and the tab's starting plan, data/canterlot.js).
Everything drawn by hand is kept (outlines, the castle, channels, bridges, gates); on top of it:

  Sky Harbor     one connected dock: a quay along the lower crescent, causeways out to mooring hubs, and boarding
                 fingers jutting from each hub with a pad at the end where an airship ties up
  Corners        the masses' sharp tips and pinch points rounded off; neighbours keep sharing their edges
  Rivers         the ones over natural ground meander and change width (never at a bridge, a gate or a fall);
                 the land runs out under each river to its far bank; every river ends in a basin
"""
import json
import math
import os
import random
import sys

import cv2
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "canterlot_planV2.json")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "canterlot_plan.json")

ROUND_LAND = 12      # m: radius the city's outer corners and notches are rounded to
ROUND_INNER = 8      # m: radius the corners between neighbouring masses are rounded to
BANK = 1             # m of bank past each river's far side, where the river runs along the city's edge
ROUND_TIP = 35       # m: the North Bank's far tip, between the two rivers, is rounded this much
# how far each river over natural ground wanders either side of its course (m)
MEANDER = {"North River": 10, "Twin Falls Run": 6, "Great Falls Run": 5, "East River": 9, "Garden Brook": 3,
           "Garden Brook (west arm)": 2}

plan = json.load(open(SRC, encoding="utf-8"))
districts, rivers, lakes = plan["districts"], plan["rivers"], plan["lakes"]


def smoothstep(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def spline(points, closed=False, step=6.0):
    """Catmull-Rom through the points (extra values, a river's width, ride along)."""
    pts = [tuple(p) for p in points]
    n, out = len(pts), []
    for i in range(n if closed else n - 1):
        p0 = pts[(i - 1) % n] if closed else pts[max(i - 1, 0)]
        p1, p2 = pts[i % n], pts[(i + 1) % n]
        p3 = pts[(i + 2) % n] if closed else pts[min(i + 2, n - 1)]
        k = max(2, int(math.hypot(p2[0] - p1[0], p2[1] - p1[1]) / step))
        for j in range(k):
            t = j / k
            out.append(tuple(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
                             for a, b, c, d in zip(p0, p1, p2, p3)))
    if not closed: out.append(pts[-1])
    return out


def blob(points):
    return [[round(x, 2), round(z, 2)] for x, z in spline(points, closed=True, step=5)]


# ======================= the hand-drawn pieces, named and joined =======================
brook = next(r for r in rivers if r.get("name") == "Garden Brook")
near_brook = lambda r: all(min(math.hypot(p[0] - q[0], p[1] - q[1]) for q in brook["points"]) < 40 for p in r["points"])
arm = [r for r in rivers if not r.get("name") and r is not brook and near_brook(r)]
if arm:
    # the three short canals beside the brook are one side arm round an island: join them, widths and all
    arm.sort(key=lambda r: r["points"][0][1])
    pts = []
    for r in arm: pts += [[p[0], p[1], p[2] if len(p) > 2 else r["width"]] for p in r["points"]]
    snap = lambda p: min(brook["points"], key=lambda q: math.hypot(p[0] - q[0], p[1] - q[1]))
    a, b = snap(pts[0]), snap(pts[-1])
    pts = [[a[0], a[1], pts[0][2]]] + pts[1:-1] + [[b[0], b[1], pts[-1][2]]]
    rivers = [r for r in rivers if r not in arm]
    rivers.append({"name": "Garden Brook (west arm)", "width": max(p[2] for p in pts), "canal": False, "level": 0,
                   "points": [list(p) for p in spline(pts, step=5)]})
for r in rivers:
    if not r.get("name") and r["width"] >= 10: r["name"] = "West Channel"
    r["points"] = [[p[0], p[1], p[2] if len(p) > 2 else r["width"]] for p in r["points"]]

# ======================= every river ends in a basin =======================
falls = plan["falls"]
for f in falls:
    if not f.get("name") and abs(f["x"] - 400) < 30: f["name"] = "West Falls"
west = next((f for f in falls if f.get("name") == "West Falls"), None)
if west:
    d = (math.sin(west["yaw"]), math.cos(west["yaw"]))
    c = (west["x"] + d[0] * 34, west["z"] + d[1] * 34)
    ring = lambda r0, k: [(c[0] + r0 * (1 + 0.07 * math.sin(3 * t + k)) * math.cos(t) * 1.15, c[1] + r0 * (1 + 0.07 * math.sin(3 * t + k)) * math.sin(t))
                          for t in np.linspace(0, 2 * math.pi, 14, endpoint=False)]
    districts.append({"name": "Cliff terrace", "color": "#c9d9e4", "note": "a terrace off the castle's north side: the West Channel's basin",
                      "points": blob(ring(36, 0.5))})
    lakes.append({"name": "West Pool", "level": 0, "points": blob(ring(19, 1.3))})
# the brooks and the East River fall into one basin on the south-east terrace
for i, dd in enumerate(districts):
    if dd["name"] == "Cliff terrace" and min(p[0] for p in dd["points"]) > 800:
        districts[i] = {"name": "Cliff terrace", "color": "#c9d9e4", "note": "a terrace below the cliff: the basin the brooks and the East River fall into",
                        "points": blob([(795, -1490), (850, -1494), (910, -1496), (968, -1496), (992, -1462), (980, -1420),
                                        (936, -1394), (870, -1390), (815, -1403), (787, -1440)])}
for l in lakes:
    if l.get("name") == "Brook Pool":
        l["name"] = "South Basin"
        l["points"] = blob([(818, -1472), (860, -1464), (905, -1470), (948, -1474), (966, -1452), (952, -1426),
                            (905, -1418), (860, -1424), (822, -1436), (806, -1456)])
for f in falls:
    if f.get("name") == "East Falls": f["drop"] = 12      # now into the basin, not over the whole cliff

# ======================= rivers over natural ground meander =======================
keep_still = [(f["x"], f["z"]) for f in falls] + [((b["a"][0] + b["b"][0]) / 2, (b["a"][1] + b["b"][1]) / 2) for b in plan["bridges"]] \
    + [(g["x"], g["z"]) for g in plan.get("gates", [])]


def resample(pts, step):
    out, s = [pts[0]], [0.0]
    total = 0.0
    for a, b in zip(pts, pts[1:]):
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        k = max(1, int(round(seg / step)))
        for j in range(1, k + 1):
            t = j / k
            out.append([a[i] + (b[i] - a[i]) * t for i in range(3)]); s.append(total + seg * t)
        total += seg
    return out, s


def meander(river, amp, seed):
    pts, s = resample(river["points"], 4.0)
    L = s[-1]
    rng = random.Random(seed)
    l1, l2, l3 = rng.uniform(110, 150), rng.uniform(42, 58), rng.uniform(70, 100)
    f1, f2, f3 = (rng.uniform(0, 2 * math.pi) for _ in range(3))
    out = []
    for i, p in enumerate(pts):
        q, o = pts[min(i + 1, len(pts) - 1)], pts[max(i - 1, 0)]
        tx, tz = q[0] - o[0], q[1] - o[1]; d = math.hypot(tx, tz) or 1
        nx, nz = -tz / d, tx / d
        e = smoothstep(min(s[i], L - s[i]) / 50)
        for k in keep_still: e *= smoothstep((math.hypot(p[0] - k[0], p[1] - k[1]) - 10) / 30)
        n = amp * e * (0.7 * math.sin(2 * math.pi * s[i] / l1 + f1) + 0.3 * math.sin(2 * math.pi * s[i] / l2 + f2))
        w = p[2] * (1 + 0.2 * e * math.sin(2 * math.pi * s[i] / l3 + f3))
        out.append([p[0] + nx * n, p[1] + nz * n, w])
    # a light smoothing, then every ~8 m
    sm = [out[0]] + [[(out[i - 1][j] + 2 * out[i][j] + out[i + 1][j]) / 4 for j in range(3)] for i in range(1, len(out) - 1)] + [out[-1]]
    return sm[::2] + ([sm[-1]] if (len(sm) - 1) % 2 else [])


for i, r in enumerate(rivers):
    if r["name"] in MEANDER:
        r["points"] = meander(r, MEANDER[r["name"]], 7 + i)
    r["points"] = [[round(p[0], 2), round(p[1], 2), round(p[2], 1)] for p in r["points"]]
    r["width"] = round(max(p[2] for p in r["points"]), 1)

# ======================= round the masses' corners =======================
B = plan["frame"]["bounds"]
gx0, gz0 = B[0] - 200, B[2] - 200
W, H = int(B[1] - B[0] + 400), int(B[3] - B[2] + 400)          # 1 m per pixel
px = lambda pts: np.array([[p[0] - gx0, p[1] - gz0] for p in pts], np.float32)


def disc(r):
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))


def draw_river(mask, r, extra, value=1):
    pts = r["points"]
    for a, b in zip(pts, pts[1:]):
        cv2.line(mask, (int(a[0] - gx0), int(a[1] - gz0)), (int(b[0] - gx0), int(b[1] - gz0)), value, max(1, int((a[2] + b[2]) / 2 + extra)))
    for p in pts: cv2.circle(mask, (int(p[0] - gx0), int(p[1] - gz0)), int(p[2] / 2 + extra / 2), value, -1)


harbor_old = [d for d in districts if d["name"] == "Sky Harbor"]
masses = [d for d in districts if d["name"] != "Sky Harbor"]
labels = np.zeros((H, W), np.int32)
for k, d in enumerate(masses, 1):                         # later masses lie on top, as they are drawn
    cv2.fillPoly(labels, [np.round(px(d["points"])).astype(np.int32)], k)
land = (labels > 0).astype(np.uint8)
# the land runs out under the rivers and lakes that edge it, to a bank on their far side
near = cv2.dilate(land, disc(25))
water = np.zeros_like(land)
for r in rivers: draw_river(water, r, 2 * BANK)
for l in lakes: cv2.fillPoly(water, [np.round(px(l["points"])).astype(np.int32)], 1)
land |= water & near
# round the outline: tips and spurs off (opening), notches and pinches filled (closing)
land = cv2.morphologyEx(cv2.morphologyEx(land, cv2.MORPH_OPEN, disc(ROUND_LAND)), cv2.MORPH_CLOSE, disc(ROUND_LAND + 14))
centre = next(k for k, d in enumerate(masses, 1) if d["name"] == "Centre")


def fill_nearest(lab, land):
    missing = (lab == 0) & (land > 0)
    if missing.any():
        idx = ndimage.distance_transform_edt(lab == 0, return_distances=False, return_indices=True)
        lab = np.where(missing, lab[idx[0], idx[1]], lab)
    return np.where(land > 0, lab, 0)


labels = fill_nearest(np.where(land > 0, labels, 0), land)
# corners between neighbours: each pixel goes to the mass most of its surroundings belong to (the centre keeps its circle)
kernel = disc(ROUND_INNER).astype(np.float32)
votes = np.stack([cv2.filter2D((labels == k).astype(np.float32), -1, kernel) if k != centre else np.full(labels.shape, -1, np.float32)
                  for k in range(1, len(masses) + 1)])
choice = votes.argmax(0) + 1
labels = np.where(labels == centre, centre, np.where(land > 0, choice, 0))
# each mass keeps its biggest piece; stray bits go to whoever is nearest
for k in range(1, len(masses) + 1):
    comp, n = ndimage.label(labels == k)
    if n > 1:
        sizes = ndimage.sum(np.ones_like(comp), comp, range(1, n + 1))
        labels[(comp > 0) & (comp != 1 + int(np.argmax(sizes)))] = 0
labels = fill_nearest(labels, land)
# the North Bank's far tip: rounded hard, but only out where it runs to a point between the rivers
cpts = next(d for d in masses if d["name"] == "Centre")["points"]
C = (sum(p[0] for p in cpts) / len(cpts), sum(p[1] for p in cpts) / len(cpts))
north = next(k for k, d in enumerate(masses, 1) if d["name"] == "North bank")
nb = (labels == north).astype(np.uint8)
far = np.hypot(np.arange(W)[None, :] + gx0 - C[0], np.arange(H)[:, None] + gz0 - C[1]) > 330
labels[(nb > 0) & (cv2.morphologyEx(nb, cv2.MORPH_OPEN, disc(ROUND_TIP)) == 0) & far] = 0


def outline(mask, eps=0.8, window=7):
    contours, _ = cv2.findContours(mask.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    if not contours: return None
    c = max(contours, key=cv2.contourArea)[:, 0, :].astype(np.float32)
    n = len(c); h = window // 2
    c = np.array([c[[(i + j) % n for j in range(-h, h + 1)]].mean(0) for i in range(n)], np.float32)
    c = cv2.approxPolyDP(c.reshape(-1, 1, 2), eps, True)[:, 0, :]
    return c


for k, d in enumerate(masses, 1):
    if k == centre: continue
    c = outline(cv2.dilate((labels == k).astype(np.uint8), disc(1)))
    if c is not None: d["points"] = [[round(float(u) + gx0 + 0.5, 2), round(float(v) + gz0 + 0.5, 2)] for u, v in c]

# ======================= the Sky Harbor =======================
lower = next(k for k, d in enumerate(masses, 1) if d["name"] == "Lower crescent")
lower_mask = labels == lower


def Pc(r, a):
    t = math.radians(a)
    return (C[0] + r * math.cos(t), C[1] + r * math.sin(t))


def R(a):
    """How far the lower crescent reaches from the centre at angle a."""
    best = None
    for r in range(200, 600):
        x, z = Pc(r, a); u, v = int(x - gx0), int(z - gz0)
        if 0 <= v < H and 0 <= u < W and lower_mask[v, u]: best = r
    return best or 420


HR = 0.5                                           # the harbor is drawn at 0.5 m per pixel
hx0, hz0 = C[0] - 800, C[1] - 800
hmask = np.zeros((3200, 3200), np.uint8)
hp = lambda p: (int(round((p[0] - hx0) / HR * 8)), int(round((p[1] - hz0) / HR * 8)))


def capsule(a, b, w):
    cv2.line(hmask, hp(a), hp(b), 1, max(1, int(w / HR)), cv2.LINE_8, shift=3)
    for p in (a, b): cv2.circle(hmask, hp(p), int(w / 2 / HR * 8), 1, -1, cv2.LINE_8, shift=3)


def pad(c, r):
    cv2.circle(hmask, hp(c), int(r / HR * 8), 1, -1, cv2.LINE_8, shift=3)


def path(points, w):
    for a, b in zip(points, points[1:]): capsule(a, b, w)


def fingers(hub, r, offsets, length):
    """Boarding piers jutting out from a hub, away from the city, each ending in a round pad an airship ties up to."""
    out = math.degrees(math.atan2(hub[1] - C[1], hub[0] - C[0]))
    for off in offsets:
        t = math.radians(out + off); d = (math.cos(t), math.sin(t))
        a = (hub[0] + d[0] * (r - 4), hub[1] + d[1] * (r - 4)); b = (hub[0] + d[0] * (r + length), hub[1] + d[1] * (r + length))
        capsule(a, b, 9); pad(b, 10)


# the quay: a broad walk along the lower crescent's outer edge, where the causeways start
quay = [Pc(R(a) + 8, a) for a in range(232, 255, 3)]
path(quay, 28)
# the main causeway out to the Grand Terminal, with the Middle Hub on the way
A, mid, Bh = Pc(R(244) + 95, 244), Pc(R(247) + 160, 247), Pc(R(250) + 220, 250)
path([Pc(R(245) - 4, 245), A, mid, Bh], 20)
pad(A, 34); pad(Bh, 54)
fingers(A, 34, (-80, 80), 32)
fingers(Bh, 54, (-62, -22, 18, 58), 36)
# the West Hub, off the Middle Hub
Cw = Pc(R(226) + 125, 226)
path([A, Pc(R(234) + 120, 234), Cw], 14); pad(Cw, 28); fingers(Cw, 28, (-55, -5, 45), 30)
# the South Hub, on past the West Hub toward the castle
D = Pc(R(207) + 82, 207)
path([Cw, Pc(R(216) + 112, 216), D], 14); pad(D, 26); fingers(D, 26, (-45, 0, 45), 28)
# the North Hub, off the causeway between the Middle Hub and the terminal
E = Pc(R(252) + 140, 262)
path([mid, Pc(R(252) + 150, 256), E], 14); pad(E, 24); fingers(E, 24, (-35, 35), 28)
hmask = cv2.morphologyEx(hmask, cv2.MORPH_CLOSE, disc(int(5 / HR)))      # fillets where the walks meet
contours, _ = cv2.findContours(hmask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
harbor = []
for c in sorted(contours, key=cv2.contourArea, reverse=True):
    if cv2.contourArea(c) < 400: continue
    c = cv2.approxPolyDP(c, 0.8, True)[:, 0, :]
    harbor.append({"name": "Sky Harbor", "color": "#bfe0f0",
                   "note": "one dock: a quay along the lower crescent, causeways to five mooring hubs (the Grand Terminal at the far end), boarding fingers out to the airships",
                   "points": [[round(hx0 + (float(u) + 0.5) * HR, 2), round(hz0 + (float(v) + 0.5) * HR, 2)] for u, v in c]})

# ======================= write it =======================
plan["districts"] = harbor + masses                  # the harbor under the crescent, so the quay meets it cleanly
plan["rivers"] = rivers
xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
plan["frame"]["bounds"] = [round(min(xs) - 90), round(max(xs) + 90), round(min(zs) - 90), round(max(zs) + 90)]
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(plan, f, indent="\t")

js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
data["blueprint"] = plan
b = plan["frame"]["bounds"]
data["references"]["shape"].update(x=(b[0] + b[1]) / 2, z=(b[2] + b[3]) / 2, width=b[1] - b[0])
with open(js, "w", encoding="utf-8") as f:
    f.write("// Written by tools/town_planner/canterlot/make_canterlot_plan.py and refine_canterlot_plan.py: the Canterlot tab's starting plan.\n")
    f.write("window.CANTERLOT = " + json.dumps(data) + ";\n")
print("wrote", os.path.relpath(OUT, HERE), "| bounds", plan["frame"]["bounds"],
      "| masses", len(masses), "| harbor pieces", len(harbor), "| rivers", [r["name"] for r in rivers])

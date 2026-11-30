"""Checks the terrain build_mountain.py made (out/terrain_h.npy) before anything goes in the game.

    python tools/town_planner/canterlot/check_terrain.py

  spikes     samples standing more than SPIKE m off the median of their 3x3 neighbours (shards, needles)
  teeth      a 2 m ripple across a steep bank: the sign of the slope's second difference flipping sample to sample
             (the sawtooth the old raster edges made)
  level      the districts' ground (well inside them, off their channels) against their levels
  stone      the rock under every stone piece stays below its top (blockout.py builds them)
Writes out/check_shade.png: the city and its cliffs hill-shaded at 2 m, the pieces outlined (teeth show as combs).
"""
import json
import os

import cv2
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
SPIKE = 6.0
H = np.load(os.path.join(OUT, "terrain_h.npy")).astype(np.float64)
LV = np.load(os.path.join(OUT, "terrain_level.npy")).astype(np.float64)
meta = json.load(open(os.path.join(OUT, "terrain_h.json")))
X0, Z0 = meta["origin"]; S = meta["step"]; nz, nx = H.shape
plan = json.load(open(os.path.join(HERE, "canterlot_plan.json"), encoding="utf-8"))
pieces = json.load(open(os.path.join(OUT, "pieces.json")))
P = lambda pts: np.array([[(p[0] - X0) / S, (p[1] - Z0) / S] for p in pts], np.int32)
C = np.array([822.07, -2268.85])
gx = X0 + np.arange(nx) * S; gz = Z0 + np.arange(nz) * S
GX, GZ = np.meshgrid(gx, gz)
near = np.hypot(GX - C[0], GZ - C[1]) < 700
fails = 0

med = ndimage.median_filter(H, 3)
covered = np.zeros((nz, nx), np.uint8)
for pc in pieces["pieces"]:
    for c in pc["cells"]: cv2.fillPoly(covered, [P(c["polygon"])], 1)
for w in plan["walls"]:
    cv2.polylines(covered, [P(w["points"])], False, 1, 3)
covered = cv2.dilate(covered, np.ones((3, 3), np.uint8)) > 0
sp = (np.abs(H - med) > SPIKE) & near & ~covered
print("spikes (> %.0f m off their neighbours, within 700 m of the plaza): %d" % (SPIKE, sp.sum()))
lab_s, n_s = ndimage.label(cv2.dilate(sp.astype(np.uint8), np.ones((5, 5), np.uint8)))
for i in range(1, n_s + 1):
    m = (lab_s == i) & sp; v, u = np.argwhere(m).mean(0).astype(int)
    print("   %d at (%.0f, %.0f), worst %.1f m" % (m.sum(), gx[u], gz[v], np.abs(H - med)[m].max()))
fails += sp.sum() > 0

gzz, gxx = np.gradient(H, S)
slope = np.degrees(np.arctan(np.hypot(gxx, gzz)))
# teeth: along a bank's contour (across the slope) the height should change smoothly; a sawtooth edge is a ripple
# along it. Second difference along the contour's tangent, 2 m either side
g = np.hypot(gxx, gzz) + 1e-9
tx, tz = -gzz / g, gxx / g
vv, uu = np.mgrid[0:nz, 0:nx].astype(np.float64)
samp = lambda du, dv: ndimage.map_coordinates(H, [vv + dv, uu + du], order=1, mode="nearest")
d2t = samp(tx, tz) + samp(-tx, -tz) - 2 * H                 # (one grid step, 2 m, along the contour)
teeth = (np.abs(d2t) > 1.2) & near & (slope > 25) & (slope < 70) & ~covered
comb = ndimage.binary_opening(teeth, np.ones((2, 2)))
lab, n = ndimage.label(teeth)
sizes = ndimage.sum(teeth, lab, range(1, n + 1)) if n else []
big = [i + 1 for i, sz in enumerate(sizes) if sz >= 6]
print("teeth (ripples along a bank's contour, 25-70 degrees): %d samples, %d runs of 6+" % (teeth.sum(), len(big)))
for i in sorted(big, key=lambda i: -sizes[i - 1])[:10]:
    v, u = np.argwhere(lab == i).mean(0).astype(int)
    print("   run of %d at (%.0f, %.0f), slope %.0f" % (sizes[i - 1], gx[u], gz[v], slope[v, u]))

# the districts dead level: well inside each (6 m in), off the channels and pools, away from stairs and pieces
city_in = np.zeros((nz, nx), np.uint8)
F = np.zeros((nz, nx), np.uint8); cv2.fillPoly(F, [P(plan["greens"][0]["points"])], 1)
for d in plan["districts"]:
    if d["name"] == "Sky Harbor" or d.get("level") is None: continue
    m = np.zeros((nz, nx), np.uint8); cv2.fillPoly(m, [P(d["points"])], 1)
    city_in |= cv2.erode(m & F, np.ones((13, 13), np.uint8))      # (12 m in: a change of level's bank is ~10 m)
wet = np.zeros((nz, nx), np.uint8)
for r in plan["rivers"]:
    for a, b in zip(r["points"], r["points"][1:]):
        cv2.line(wet, tuple(P([a])[0]), tuple(P([b])[0]), 1, int((max(a[2] if len(a) > 2 else r["width"], 4) + 16) / S))
for l in plan["lakes"]: cv2.fillPoly(wet, [P(l["points"])], 1)
stone = np.zeros((nz, nx), np.uint8)
for pc in pieces["pieces"]:
    for c in pc["cells"]: cv2.fillPoly(stone, [P(c["polygon"])], 1)
for st in pieces["stairs"]:
    cv2.line(stone, tuple(P([st["a"]])[0]), tuple(P([st["b"]])[0]), 1, int(st["width"] / S) + 6)
rise = np.zeros((nz, nx), bool)
for d in plan["districts"]:
    if d.get("rise"):
        m = np.zeros((nz, nx), np.uint8); cv2.fillPoly(m, [P(d["points"])], 1); rise |= m > 0
dock = np.zeros((nz, nx), bool)
for dk in plan["docks"]: dock |= np.hypot(GX - dk["x"], GZ - dk["z"]) < dk["radius"] + 20
flat = (city_in > 0) & (wet == 0) & (cv2.dilate(stone, np.ones((5, 5), np.uint8)) == 0) & ~rise & ~dock
dev = np.abs(H - (850.0 + 0) - (LV - 850.0))[flat]
print("level: %.0f m2 of district ground checked; off its level by %.2f m at most (median %.3f)" % (flat.sum() * S * S, dev.max(), np.median(dev)))
v_, u_ = np.argwhere(flat)[np.argmax(dev)]
print("   worst at (%.0f, %.0f)" % (gx[u_], gz[v_]))
fails += dev.max() > 0.3

# the rock under the stone pieces (each cell well inside: 1.5 m in)
worst = []
for pc in pieces["pieces"]:
    for c in pc["cells"]:
        m = np.zeros((nz, nx), np.uint8); cv2.fillPoly(m, [P(c["polygon"])], 1)
        for hole in c.get("holes", []): cv2.fillPoly(m, [P(hole)], 0)
        m = cv2.erode(m, np.ones((5, 5), np.uint8)) > 0          # (2 m in: the rim band is under the piece's own faces)
        if m.any(): worst.append((float((H[m] - c["height"]).max()), pc["name"], c["height"]))
worst.sort(reverse=True)
print("stone: the rock comes to %.2f m of a piece's top at most (%s at %.0f m); want <= -1.0" % (worst[0][0], worst[0][1], worst[0][2]))
fails += worst[0][0] > -1.0

# a hill-shaded close-up of the city and its cliffs
x0, x1, z0, z1 = 520, 1180, -2700, -1900
u0, u1, v0, v1 = int((x0 - X0) / S), int((x1 - X0) / S), int((z0 - Z0) / S), int((z1 - Z0) / S)
sub = H[v0:v1, u0:u1]
gz_, gx_ = np.gradient(sub, S)
light = np.clip(0.5 + (-gx_ * 0.55 - gz_ * 0.75) / np.sqrt(1 + gx_ ** 2 + gz_ ** 2) * 0.7, 0, 1)
img = cv2.cvtColor((light * 255).astype(np.uint8), cv2.COLOR_GRAY2BGR)
img = cv2.resize(img, None, fx=2, fy=2, interpolation=cv2.INTER_NEAREST)
Q = lambda pts: np.array([[((p[0] - x0) / S) * 2, ((p[1] - z0) / S) * 2] for p in pts], np.int32)
for pc in pieces["pieces"]:
    for c in pc["cells"]: cv2.polylines(img, [Q(c["polygon"])], True, (40, 40, 220), 1, cv2.LINE_AA)
for d in plan["districts"]:
    cv2.polylines(img, [Q(d["points"])], True, (60, 180, 60), 1, cv2.LINE_AA)
cv2.polylines(img, [Q(plan["greens"][0]["points"])], True, (200, 120, 0), 1, cv2.LINE_AA)
for i in big:
    v, u = np.argwhere(lab == i).mean(0)
    cv2.circle(img, (int((u - u0) * 2), int((v - v0) * 2)), 8, (0, 0, 255), 2)
for v, u in np.argwhere(sp):
    cv2.circle(img, (int((u - u0) * 2), int((v - v0) * 2)), 5, (0, 255, 255), 2)
cv2.imwrite(os.path.join(OUT, "check_shade.png"), img)
print("FAIL" if fails else "OK", "- out/check_shade.png")

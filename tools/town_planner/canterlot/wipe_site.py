"""Canterlot, stage 2: clear the site. Wipes the old Canterlot mountain and plateau down to open ground that melds into
the land around it, ready for the new mountain.

    python tools/town_planner/canterlot/wipe_site.py <ground dir> [--write]

<ground dir> holds terrain.json + terrain.f32 from export_terrain.gd at 1 m over EXPORT (below), taken from the game
as it is BEFORE the wipe (with the old index.json, see --restore in the README). Without --write it only draws
site_map.png; with it, it also writes the sculpt overlays (world/terrain/sculpt/<region>/canterlot_wipe_20261128),
points index.json at them, and leaves out/wipe_half.* for apply_wipe_half.gd (the "Very Low" terrain copy).

How the ground is cleared:
  wipe area   the box below, which holds the old mountain and the new site, kept clear of the two railways
              (to Cloudsdale and to the Heartland) and the Neighagra river (they stay exactly as they are)
  new ground  a membrane stretched over the wipe area from the heights all round its edge (a harmonic fill): no
              bumps of its own, it only joins the land around it
  the seam    over the outer FEATHER metres the old ground fades into the new one (smoothstep), so no edge shows
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from scipy import ndimage, sparse
from scipy.sparse.linalg import spsolve

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
GROUND = sys.argv[1]
WRITE = "--write" in sys.argv
TAG = "canterlot_wipe_20261128"
REGION = 1024

EXPORT = (-1200, 2350, -3600, -900)          # x0 x1 z0 z1 of the 1 m export
BOXES = [(-520, 2050, -3300, -1420),         # the wipe area before it is kept clear of the things below and rounded:
         (-760, 200, -2250, -1290)]           # the old mountain and the new site, and the "Heartland arena" pit at its foot
ROUND = 150                                  # m: the wipe area's corners are rounded this much
FEATHER = 250                                # m: the old ground fades into the new over this band
KEEP = {                                     # what the wipe stays clear of: (clear distance, its own fade) in m
    "railway": (60, 120),                    # Neighagra-Cloudsdale
    "heartland railway": (40, 100),          # Ponyville-Heartland
    "river": (120, 150),
}
# The new site: the shape plan moved by SHIFT (see the README, "Stage 2: the site").
SHIFT = (60.0, -280.0)

meta = json.load(open(os.path.join(GROUND, "terrain.json")))
assert [int(v) for v in meta["bounds"]] == list(EXPORT) and meta["step"] == 1
NX, NZ = meta["columns"], meta["rows"]
X0, Z0 = EXPORT[0], EXPORT[2]
orig = np.fromfile(os.path.join(GROUND, "terrain.f32"), "<f4").reshape(NZ, NX).astype(np.float64)
bad = ~np.isfinite(orig)
if bad.any():                                # a few samples without ground: take the nearest one's height
    idx = ndimage.distance_transform_edt(bad, return_distances=False, return_indices=True)
    orig = orig[idx[0], idx[1]]

# ---- work at 4 m ----
S = 4
nx, nz = NX // S + 1, NZ // S + 1
o4 = cv2.resize(orig.astype(np.float32), (nx, nz), interpolation=cv2.INTER_AREA).astype(np.float64)
P4 = lambda x, z: (int(round((x - X0) / S)), int(round((z - Z0) / S)))
gx = X0 + np.arange(nx) * S
gz = Z0 + np.arange(nz) * S

protect = {k: np.zeros((nz, nx), np.uint8) for k in KEEP}
layout = json.load(open(os.path.join(ROOT, "world/world_layout.json")))
gaea = json.load(open(os.path.join(ROOT, "world/terrain/gaea/manifest.json")))
arena = next(n["bounds"] for n in gaea["native"] if n["name"] == "heartland_arena")
segments = {s["id"]: s for s in json.load(open(os.path.join(ROOT, "world/railway/network_built.json")))["segments"]}
rail = segments["seg34"]
cv2.polylines(protect["railway"], [np.array([P4(p[0], p[2]) for p in rail["points"]], np.int32)], False, 1, 3)
rail2 = segments["seg2"]
cv2.polylines(protect["heartland railway"], [np.array([P4(p[0], p[2]) for p in rail2["points"]], np.int32)], False, 1, 3)
river = next(r for r in json.load(open(os.path.join(ROOT, "world/water/rivers.json")))["rivers"] if r["id"] == "river_neighagra")
cv2.polylines(protect["river"], [np.array([P4(p[0], p[2]) for p in river["points"]], np.int32)], False, 1, max(1, int(river["width"] / S)))

dist = {k: ndimage.distance_transform_edt(m == 0) * S for k, m in protect.items()}
area = np.zeros((nz, nx), np.uint8)
for B in BOXES: cv2.rectangle(area, P4(B[0], B[2]), P4(B[1], B[3]), 1, -1)
for k, (clear, fade) in KEEP.items():
    area[dist[k] < clear + fade] = 0
disc = lambda r: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(r / S) + 1, 2 * int(r / S) + 1))
area = cv2.morphologyEx(cv2.morphologyEx(area, cv2.MORPH_OPEN, disc(ROUND)), cv2.MORPH_CLOSE, disc(ROUND))
for k, (clear, fade) in KEEP.items():
    area[dist[k] < clear + fade] = 0


def smoothstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


outside = ndimage.distance_transform_edt(area == 0) * S
w = smoothstep(1 - outside / FEATHER)
for k, (clear, fade) in KEEP.items():
    w *= smoothstep((dist[k] - clear) / fade)
w[w < 1e-3] = 0

# ---- the membrane: Laplace's equation over the wipe area and its fade band, the old ground all round ----
C = 8                                        # solved at 8 m, which is plenty for a surface with no detail of its own
cx, cz = (nx + 1) // 2, (nz + 1) // 2
oc = cv2.resize(o4.astype(np.float32), (cx, cz), interpolation=cv2.INTER_AREA).astype(np.float64)
dom = cv2.resize((w > 0).astype(np.uint8), (cx, cz), interpolation=cv2.INTER_NEAREST) > 0
dom[[0, -1], :] = False; dom[:, [0, -1]] = False
ids = -np.ones(dom.shape, np.int64); ids[dom] = np.arange(dom.sum())
rows, cols, vals = [], [], []
b = np.zeros(dom.sum())
zz, xx = np.nonzero(dom)
for dz, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
    nzs, nxs = zz + dz, xx + dx
    inside = dom[nzs, nxs]
    k = ids[zz, xx]
    rows += list(k[inside]); cols += list(ids[nzs[inside], nxs[inside]]); vals += [-1.0] * int(inside.sum())
    np.add.at(b, k[~inside], oc[nzs[~inside], nxs[~inside]])
rows += list(range(len(b))); cols += list(range(len(b))); vals += [4.0] * len(b)
A = sparse.csr_matrix((vals, (rows, cols)), shape=(len(b), len(b)))
membrane = oc.copy()
membrane[dom] = spsolve(A, b)
T4 = cv2.resize(membrane.astype(np.float32), (nx, nz), interpolation=cv2.INTER_LINEAR).astype(np.float64)

# ---- the new ground at 1 m: the old ground, faded into the membrane ----
W1 = cv2.resize(w.astype(np.float32), (NX, NZ), interpolation=cv2.INTER_LINEAR).astype(np.float64)
T1 = cv2.resize(T4.astype(np.float32), (NX, NZ), interpolation=cv2.INTER_LINEAR).astype(np.float64)
W1[W1 < 1e-3] = 0
final = orig + W1 * (T1 - orig)
touched = W1 > 0
print("wipe: %.2f km2 cleared, %.2f km2 touched; new ground %.0f..%.0f m (old %.0f..%.0f m there)" % (
    (W1 >= 0.999).sum() / 1e6, touched.sum() / 1e6, final[touched].min(), final[touched].max(), orig[touched].min(), orig[touched].max()))

# ---- the review map ----
plan = json.load(open(os.path.join(HERE, "canterlot_plan.json")))


def draw_map(h, path, title):
    s = 4
    img_h = cv2.resize(h.astype(np.float32), (NX // s, NZ // s), interpolation=cv2.INTER_AREA)
    lo, hi = -60.0, 760.0
    g = np.gradient(img_h, s)
    shade = np.clip(0.55 + (-g[1] - g[0]) * 0.5, 0, 1)
    col = cv2.applyColorMap((np.clip((img_h - lo) / (hi - lo), 0, 1) * 255).astype(np.uint8), cv2.COLORMAP_TURBO).astype(np.float32)
    img = (col * (0.45 + 0.55 * shade[..., None])).astype(np.uint8)
    for lev in range(-50, 800, 50):
        cs, _ = cv2.findContours(((img_h > lev) * 255).astype(np.uint8), cv2.RETR_LIST, cv2.CHAIN_APPROX_NONE)
        cv2.drawContours(img, cs, -1, (40, 40, 40), 1)
    Pm = lambda x, z: (int((x - X0) / s), int((z - Z0) / s))
    cs, _ = cv2.findContours(cv2.resize((W1 > 0).astype(np.uint8), (NX // s, NZ // s), interpolation=cv2.INTER_NEAREST), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    cv2.drawContours(img, cs, -1, (255, 255, 255), 1, cv2.LINE_AA)
    cs, _ = cv2.findContours(cv2.resize((W1 >= 0.999).astype(np.uint8), (NX // s, NZ // s), interpolation=cv2.INTER_NEAREST), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    cv2.drawContours(img, cs, -1, (255, 255, 255), 2, cv2.LINE_AA)
    for d in plan["districts"]:
        pts = np.array([Pm(p[0] + SHIFT[0], p[1] + SHIFT[1]) for p in d["points"]], np.int32)
        cv2.polylines(img, [pts], True, (255, 0, 255), 2, cv2.LINE_AA)
    cv2.rectangle(img, Pm(arena[0], arena[1]), Pm(arena[2], arena[3]), (0, 255, 255), 1)
    cv2.putText(img, "old pit", Pm(arena[0] + 10, arena[1] + 40), 0, 0.5, (0, 255, 255), 1, cv2.LINE_AA)
    cv2.polylines(img, [np.array([Pm(p[0], p[2]) for p in rail2["points"]], np.int32)], False, (0, 0, 0), 2, cv2.LINE_AA)
    cv2.polylines(img, [np.array([Pm(p[0], p[2]) for p in rail["points"]], np.int32)], False, (0, 0, 0), 2, cv2.LINE_AA)
    cv2.putText(img, "railway to Cloudsdale", Pm(1500, -3330), 0, 0.5, (0, 0, 0), 1, cv2.LINE_AA)
    cv2.polylines(img, [np.array([Pm(p[0], p[2]) for p in river["points"]], np.int32)], False, (255, 160, 40), 3, cv2.LINE_AA)
    for x in range(-1000, 2351, 500):
        cv2.putText(img, "x %d" % x, Pm(x + 8, Z0 + 60), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
        cv2.line(img, Pm(x, Z0), Pm(x, Z0 + 40), (255, 255, 255), 1)
    for z in range(-3500, -899, 500):
        cv2.putText(img, "z %d" % z, Pm(X0 + 50, z - 8), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
        cv2.line(img, Pm(X0, z), Pm(X0 + 40, z), (255, 255, 255), 1)
    cv2.putText(img, title, (12, img.shape[0] - 14), 0, 0.7, (255, 255, 255), 2, cv2.LINE_AA)
    cv2.imwrite(path, img)


OUT = os.path.join(HERE, "out")
os.makedirs(OUT, exist_ok=True)
np.save(os.path.join(OUT, "wipe_weight.npy"), w.astype(np.float32))     # 4 m, from (X0, Z0): build_mountain.py fades out with it
draw_map(orig, os.path.join(OUT, "site_before.png"), "Before: the old mountain (white: what the wipe touches; thick: fully cleared)")
draw_map(final, os.path.join(OUT, "site_after.png"), "After the wipe (magenta: the shape plan at the new site)")
if not WRITE:
    sys.exit(0)

# ---- sculpt overlays: one per region; the region's earlier overlay is kept everywhere the wipe does not reach ----
SCULPT = os.path.join(ROOT, "world/terrain/sculpt")
index_path = os.path.join(SCULPT, "index.json")
index = json.load(open(index_path))
undo_path = os.path.join(HERE, "wipe_undo.json")
undo = json.load(open(undo_path)) if os.path.exists(undo_path) else {}
for lz in range(math.floor(Z0 / REGION), math.floor((Z0 + NZ - 1) / REGION) + 1):
    for lx in range(math.floor(X0 / REGION), math.floor((X0 + NX - 1) / REGION) + 1):
        key = f"{lx}_{lz}"
        rx0, rz0 = lx * REGION, lz * REGION
        ax0, ax1 = max(X0, rx0), min(X0 + NX, rx0 + REGION)
        az0, az1 = max(Z0, rz0), min(Z0 + NZ, rz0 + REGION)
        if ax0 >= ax1 or az0 >= az1:
            continue
        sub = touched[az0 - Z0:az1 - Z0, ax0 - X0:ax1 - X0]
        if not sub.any():
            continue
        old = undo.get(key, index["tiles"].get(key)) if key in undo else index["tiles"].get(key)
        if old and old.endswith(TAG):
            raise SystemExit(f"{key} already holds the wipe: restore index.json first (README, Stage 2)")
        heights = np.zeros((REGION, REGION), "<f4")
        coverage = np.zeros((REGION, REGION), np.uint8)
        if old:
            folder = os.path.join(SCULPT, old)
            heights = np.fromfile(os.path.join(folder, "height.f32"), "<f4").reshape(REGION, REGION).copy()
            coverage = np.where(cv2.imread(os.path.join(folder, "coverage.png"), cv2.IMREAD_GRAYSCALE) > 0, 255, 0).astype(np.uint8)
        hs = heights[az0 - rz0:az1 - rz0, ax0 - rx0:ax1 - rx0]
        cs = coverage[az0 - rz0:az1 - rz0, ax0 - rx0:ax1 - rx0]
        hs[sub] = final[az0 - Z0:az1 - Z0, ax0 - X0:ax1 - X0][sub]
        cs[sub] = 255
        folder = os.path.join(SCULPT, key, TAG)
        os.makedirs(folder, exist_ok=True)
        heights.tofile(os.path.join(folder, "height.f32"))
        cv2.imwrite(os.path.join(folder, "coverage.png"), coverage)
        json.dump({"bounds": [0, 0, REGION, REGION],
                   "repair": "Canterlot remake (tools/town_planner/canterlot/wipe_site.py): the old mountain cleared; "
                             "the earlier overlay (%s) elsewhere in the region" % (old or "none")},
                  open(os.path.join(folder, "meta.json"), "w"), indent="\t")
        undo[key] = old
        index["tiles"][key] = f"{key}/{TAG}"
        print("  overlay", key, "over", old or "nothing", ":", int(sub.sum()), "m2")
json.dump(index, open(index_path, "w"), indent=2)
json.dump(undo, open(undo_path, "w"), indent="\t")

# ---- the "Very Low" copy: the new ground at every 2 m sample it touches ----
half = np.where(touched, final, np.nan)[::2, ::2].astype("<f4")
half.tofile(os.path.join(OUT, "wipe_half.f32"))
json.dump({"origin": [X0, Z0], "step": 2, "columns": half.shape[1], "rows": half.shape[0]}, open(os.path.join(OUT, "wipe_half.json"), "w"))
print("wrote", len(undo), "overlays; index.json updated; undo in", os.path.relpath(undo_path, ROOT))

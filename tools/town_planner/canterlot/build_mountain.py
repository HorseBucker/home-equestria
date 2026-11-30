"""Canterlot, stage 3 (V5): the mountain, with the city built into it.

    python tools/town_planner/canterlot/build_mountain.py <ground dir> [--write]

<ground dir> holds a 1 m export of the ground with no mountain on it (export_terrain.gd -- --bounds 0 2450 -3800 -1200 1,
after the wipe). Reads canterlot_plan.json (make_v5.py writes it). Without --write it draws out/mountain_map.png and
out/mountain_from_ponyville.png and writes out/platform.json; with --write it also writes the sculpt overlays
(<region>/canterlot_mountain_20261128), the paint (surface/<region>/canterlot_mountain_20261128) and out/mountain_half.*.

The plan's marks drive it:
  footprint  the green (lawn/garden) mark: the mountain under the city. Every district inside it stands on the
             mountain at its level ("level", m above the centre plaza); the docks sit on ledges of it
  projects   whatever part of the city lies outside the footprint hangs over the drop on a rock slab (platform.json:
             build_platform.gd makes it a scene): the castle, the outer cliff edges of the South city and the Lower
             crescent, the harbor's outer hubs. Each slab's underside tapers back into the cliff below its root
  rebuilt    the red dashed mark: inside it the ground round the city climbs gently into the mountain
  tier       the Mountain tier: the much steeper cliff behind the city (the waterfalls come down it)
  faces      round the city the footprint's edge is the top of the cliff: the face drops sheer below it, fluted, with a
             talus flare at its foot; under the harbor it is a steeper slope reaching out to meet the docks.
             Farther off the footprint's edge is the mountain's foot
  summits    PEAKS on a massif filling the footprint; the spire behind the upper dock
  path       the main entrance path (the plan's street) is a ledge cut into the south flank, falling gently from the
             city's gate
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
GROUND = sys.argv[1]
WRITE = "--write" in sys.argv
TAG = "canterlot_mountain_20261128"
REGION = 1024
EXPORT = (0, 2450, -3800, -1200)
S = 2                                        # working grid, m

CITY = 850.0                                 # m: the centre plaza
RIM_NEAR = 250.0                             # m: the footprint's edge this near the city is a cliff top; farther, the foot
FACE_COT = 0.13                              # the cliff below the city: run per metre of drop (about 83 degrees)
DOCK_COT = 0.75                              # under the harbor: a slope reaching out to the docks (about 68 degrees)
FLARE = 300.0                                # m: the talus flare at the cliff's foot
BUTTRESS = 38.0                              # m: buttresses stepping out of the cliff below the city
RED_RISE = 40.0                              # m the ground climbs, gently, across the rebuilt area
TIER_TOP = 320.0                             # m above the plaza: the Mountain tier's cliff top (its mark's "top")
TIER_CLIFF = 90.0                            # m: how far back that cliff climbs
APRON = 120.0                                # m of gentle rise before it (not at the two falls, which drop sheer)
DOME = (750.0, 650.0)                        # m: the massif's height over the plain and how far in it reaches it
SPURS = 130.0                                # m: ridges and valleys running down the massif's flanks
PEAKS = [   # x, z, summit (m), base radius (m), flute depth (m), lean (dx, dz), steepness
    (1430, -2560, 2150, 480, 60, (-60, 30), 1.5),   # the summit: behind the city to the east-north-east, leaning over it
    (1320, -2890, 1650, 380, 55, (-40, 40), 1.6),   # the spire behind the docks, a step down and back
    (1660, -2330, 1550, 380, 70, (0, 0), 1.7),      # the summit's south ridge, framing the city on the right
    (1640, -2850, 1500, 380, 70, (0, 0), 1.7),      # its north-east ridge
    (1470, -2090, 1120, 330, 50, (0, 0), 1.6),      # the south shoulder, above the entrance path
    (1860, -2080, 980, 360, 40, (0, 0), 1.5),
    (1960, -2850, 1180, 360, 50, (0, 0), 1.6),
    (1180, -3260, 1250, 280, 60, (0, 0), 1.8),      # the north lobe, beyond the railway's pass
    (1470, -3390, 1300, 300, 60, (0, 0), 1.8),
]
SLAB = {   # kind: lip at the free rim (m), greatest thickness (m); the underside falls at KEEL_SLOPE between them
    "castle": (22.0, 150.0), "edge": (18.0, 50.0), "harbor": (10.0, 22.0)}
ROOT_LAP = 6.0                               # m: how far a slab's mesh reaches back over the city's ground
KEEL_SLOPE = 50.0                            # degrees: an underside's fall from its rim toward its root
BEVEL = 10.0
RIM_STEP, GRID_STEP = 4.0, 6.0               # m: the slab mesh's rim spacing and inner grid
RING_IN = 7.0                                # m: a second ring of vertices inside the rim
PATH_GRADE = 0.10                            # the entrance path's fall
PONYVILLE = (136.0, -176.0)
KEEP = {"railway": (60, 260), "river": (150, 250)}       # clear distance, fade (m)

meta = json.load(open(os.path.join(GROUND, "terrain.json")))
assert [int(v) for v in meta["bounds"]] == list(EXPORT) and meta["step"] == 1
NX, NZ = meta["columns"], meta["rows"]
X0, Z0 = EXPORT[0], EXPORT[2]
plain1 = np.fromfile(os.path.join(GROUND, "terrain.f32"), "<f4").reshape(NZ, NX).astype(np.float64)
bad = ~np.isfinite(plain1)
if bad.any():
    idx = ndimage.distance_transform_edt(bad, return_distances=False, return_indices=True)
    plain1 = plain1[idx[0], idx[1]]
nx, nz = (NX - 1) // S + 1, (NZ - 1) // S + 1
plain = plain1[::S, ::S]
gx = X0 + np.arange(nx) * S
gz = Z0 + np.arange(nz) * S
GX, GZ = np.meshgrid(gx, gz)
P = lambda x, z: (int(round((x - X0) / S)), int(round((z - Z0) / S)))
poly = lambda pts: np.array([P(p[0], p[1]) for p in pts], np.int32)


def smoothstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def disc(r):
    k = max(1, int(round(r / S)))
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * k + 1, 2 * k + 1))


def fbm(wavelength, octaves=4, gain=0.5, seed=0):
    """Smooth noise about -1..1 on the working grid, from wavelength (m) down by octaves."""
    r = np.random.default_rng(seed)
    out = np.zeros((nz, nx)); amp = 1.0; total = 0.0; wl = wavelength
    for _ in range(octaves):
        cells = (max(2, int(nz * S / wl) + 3), max(2, int(nx * S / wl) + 3))
        grid = r.uniform(-1, 1, cells).astype(np.float32)
        big = cv2.resize(grid, (int(cells[1] * wl / S), int(cells[0] * wl / S)), interpolation=cv2.INTER_CUBIC)
        out += amp * big[:nz, :nx]; total += amp; amp *= gain; wl /= 2
    return out / total


def noise1d(n, wavelength, seed):
    """Ridged 1-D noise (0..1, sharp crests) along n metres: buttresses along a cliff."""
    r = np.random.default_rng(seed); out = np.zeros(n); total = 0
    for wl, amp in ((wavelength, 1.0), (wavelength / 2, 0.5), (wavelength / 4, 0.25)):
        k = int(n / wl) + 4
        out += amp * (1 - np.abs(np.interp(np.arange(n), np.arange(k) * wl, r.uniform(-1, 1, k)))); total += amp
    return out / total


def smax(a, b, k):
    h = np.clip(0.5 + 0.5 * (a - b) / k, 0, 1)
    return b + (a - b) * h + k * h * (1 - h)


def blur(a, sigma):
    return cv2.GaussianBlur(a.astype(np.float32), (0, 0), sigma).astype(np.float64)


def fill(mask_polys):
    m = np.zeros((nz, nx), np.uint8)
    for p in mask_polys: cv2.fillPoly(m, [poly(p)], 1)
    return m


rng = np.random.default_rng(1129)

# ======================= the plan =======================
plan = json.load(open(os.path.join(HERE, "canterlot_plan.json"), encoding="utf-8"))
centre = next(d for d in plan["districts"] if d["name"] == "Centre")
C = np.array([p[:2] for p in centre["points"]]).mean(0)
F = fill([g["points"] for g in plan["greens"]]) > 0                       # the footprint
tier = fill([t["points"] for t in plan["tiers"]]) > 0
red = fill([e["points"] for e in plan["edges"]]) > 0
levels = np.full((nz, nx), np.nan)
city = np.zeros((nz, nx), bool)
kind = np.zeros((nz, nx), np.uint8)                                        # 1 castle, 2 harbor, 0 the rest
for d in plan["districts"]:
    m = fill([d["points"]]) > 0
    if d["name"] == "Sky Harbor":
        city |= m; kind[m] = 2; continue
    lv = np.full((nz, nx), CITY + d.get("level", 0))
    if d.get("rise"):
        lv = lv + d["rise"] * smoothstep((np.hypot(GX - C[0], GZ - C[1]) - 120) / 140)
    levels = np.where(m, lv, levels); city |= m
    if d["name"] == "Castle": kind[m] = 1
for l in plan["lakes"]:
    m = fill([l["points"]]) > 0; city |= m
docks = plan["docks"]
dock_mask = np.zeros((nz, nx), bool)
for dk in docks:
    m = np.hypot(GX - dk["x"], GZ - dk["z"]) < dk["radius"]
    levels = np.where(m, CITY + dk["level"], levels); dock_mask |= m; city |= m
# the gaps between districts (the channels run in them) are city too, of the nearest district's kind
k_idx = ndimage.distance_transform_edt(~city, return_distances=False, return_indices=True)
city = cv2.morphologyEx(city.astype(np.uint8), cv2.MORPH_CLOSE, disc(8)) > 0
kind = kind[k_idx[0], k_idx[1]] * city
# every point gets the level of the nearest district (the harbor's hubs and walkways the nearest dock's or district's)
near_lv = ndimage.distance_transform_edt(np.isnan(levels), return_distances=True, return_indices=True)
L_ext = levels[near_lv[1][0], near_lv[1][1]]

# NO HARD STEPS (2026-11-29, the sawtooth): a height that jumps between two neighbouring samples along a mask drawn on
# the 2 m grid renders as a row of teeth, the mask's staircase. So every level, edge and blend below works from
# smoothed (signed) distances, never from a 0/1 mask: a change of level is a bank a few metres wide whose line is
# smooth, and nothing switches on at a mask's edge.
d_city = ndimage.distance_transform_edt(~city) * S
sd_city = blur(d_city - ndimage.distance_transform_edt(city) * S, 1.5)        # m to the city's edge, + outside
d_city = np.maximum(0, sd_city)
cw = 1 - smoothstep((sd_city + 1) / 4)                                     # 1 on the city's ground, 0 3 m outside it
nc = smoothstep((d_city - 4) / 30)                                         # 0 on and next to the city, 1 well off it
L_sm = blur(L_ext, 3.0 / S)                                                 # a change of level: a bank about 10 m wide
L_use = L_sm + (blur(L_ext, 40.0 / S) - L_sm) * smoothstep((d_city - 10) / 60)
F_out = ndimage.distance_transform_edt(~F) * S
sdF = blur(F_out - ndimage.distance_transform_edt(F) * S, 1.5)              # m to the footprint's edge, + outside

# the channels: the rivers through the city cut into its ground; round the castle (on the Centre's level) they are
# its moat. Distances from the drawn lines themselves, so the banks are smooth
MOAT_DEPTH, CHANNEL_DEPTH, POOL_DEPTH = 10.0, 5.0, 3.0
cast_m = (kind == 1)
d_cast = ndimage.distance_transform_edt(~cast_m) * S
ys, xs = np.nonzero(city)
wz0, wz1, wx0, wx1 = max(0, ys.min() - 20), min(nz, ys.max() + 21), max(0, xs.min() - 20), min(nx, xs.max() + 21)
sub_x, sub_z = GX[wz0:wz1, wx0:wx1], GZ[wz0:wz1, wx0:wx1]
carve = np.zeros((nz, nx))
for r in plan["rivers"]:
    sub = np.zeros_like(sub_x)
    for a, b in zip(r["points"], r["points"][1:]):
        half_w = ((a[2] + b[2]) / 2 if len(a) > 2 and len(b) > 2 else float(r["width"])) / 2
        vx, vz = b[0] - a[0], b[1] - a[1]
        t = np.clip(((sub_x - a[0]) * vx + (sub_z - a[1]) * vz) / (vx * vx + vz * vz + 1e-9), 0, 1)
        dd = np.hypot(sub_x - a[0] - t * vx, sub_z - a[1] - t * vz)
        sub = np.maximum(sub, 1 - smoothstep((dd - half_w + 1.0) / 3.0))     # a flat bed, steep banks
    depth = CHANNEL_DEPTH + (MOAT_DEPTH - CHANNEL_DEPTH) * (1 - smoothstep((d_cast[wz0:wz1, wx0:wx1] - 10) / 20))
    carve[wz0:wz1, wx0:wx1] = np.maximum(carve[wz0:wz1, wx0:wx1], sub * depth)
lake_m = fill([l["points"] for l in plan["lakes"]]).astype(np.float64)
carve = np.maximum(carve, POOL_DEPTH * smoothstep((blur(lake_m, 2.0 / S) - 0.3) / 0.5))
carve = carve * cw
Surf = L_use - carve                                                        # the city's ground

# ======================= the footprint's edge: cliff top near the city, foot farther off =======================
edge_px = F & ~ndimage.binary_erosion(F)
rim_px = edge_px & (d_city < RIM_NEAR)
foot_px = edge_px & ~rim_px
d_foot = ndimage.distance_transform_edt(~foot_px) * S                     # inside: how far from the mountain's foot

# ======================= the massif =======================
def polar_flutes(th, r, R, seed, scale=1.0):
    """Ridged noise in (arc length round the peak, distance out): long along the fall line, narrow across it."""
    r_ = np.random.default_rng(seed)
    L = 2 * math.pi * R
    out = np.zeros_like(r); total = 0
    for wl_u, wl_v, amp in ((80 * scale, 600 * scale, 1.0), (40 * scale, 300 * scale, 0.55), (20 * scale, 150 * scale, 0.3)):
        cu = max(6, int(L / wl_u)); cv = int((r.max() + 10) / wl_v) + 4
        lat = r_.uniform(-1, 1, (cv, cu)).astype(np.float32)
        lat = np.concatenate([lat[:, -3:], lat, lat[:, :3]], 1)
        du, dv = 2.0, 8.0
        tab = cv2.resize(lat, (int((cu + 6) * (L / cu) / du), int(cv * wl_v / dv)), interpolation=cv2.INTER_CUBIC)
        u = ((th + math.pi) / (2 * math.pi) * L + 3 * L / cu) / du
        v = r / dv
        val = ndimage.map_coordinates(tab, [v.ravel(), u.ravel()], order=1, mode="nearest").reshape(r.shape)
        out += amp * (1 - np.abs(val)); total += amp
    return out / total


# the body: rising from the foot, everywhere inside the footprint
dome_w = DOME[1] * (1 + 0.25 * fbm(500, 2, seed=5))
dome = plain + DOME[0] * smoothstep(d_foot / dome_w) ** 0.8 + 60 * fbm(220, 3, seed=6)
# spurs and valleys down the flanks, radiating from the massif's heart (no smooth cone)
th_c = np.arctan2(GZ - (-2650), GX - 1400) + 1.0 * fbm(300, 3, seed=7); r_c = np.hypot(GX - 1400, GZ - (-2650)) * (1 + 0.4 * fbm(350, 2, seed=9))
spurs = polar_flutes(th_c, r_c, 1000, seed=8, scale=3.0)
dome = dome - SPURS * (1 - spurs) * smoothstep(d_foot / 120) * (1 - smoothstep((d_foot - 300) / 200))   # the lower flanks
peaks = np.full((nz, nx), -1e4)
warp_x, warp_z = fbm(500, 3, seed=11) * 70, fbm(500, 3, seed=12) * 70
for k, (px_, pz_, top, R, flute, lean, steep) in enumerate(PEAKS):
    dx, dz = GX + warp_x - px_, GZ + warp_z - pz_
    up = np.clip(1 - np.hypot(dx, dz) / R, 0, 1)
    dx, dz = dx - lean[0] * up, dz - lean[1] * up
    r = np.hypot(dx, dz); th = np.arctan2(dz, dx) + 0.35 * fbm(400, 2, seed=90 + k)
    ph = rng.uniform(0, 2 * math.pi, 3)
    rr = R * (1 + 0.2 * np.sin(2 * th + ph[0]) + 0.12 * np.sin(5 * th + ph[1]) + 0.06 * np.sin(9 * th + ph[2]))
    t = r / rr
    base = float(np.median(plain[np.hypot(GX - px_, GZ - pz_) < R]))
    h = base + (top - base) * np.clip(1 - t ** steep, 0, 1) ** 0.8
    ridge = polar_flutes(th, r, R, seed=100 + k)
    band = smoothstep((t - 0.35) / 0.35) * (1 - smoothstep((t - 1.05) / 0.25))
    h -= 1.5 * flute * (1 - ridge) * band
    peaks = smax(peaks, h, 40)
massif = smax(dome, peaks, 80)

# the Mountain tier: from its edge by the city a cliff climbs TIER_TOP over TIER_CLIFF m, then on into the massif
tier_edge = tier & ~ndimage.binary_erosion(tier)
inner = tier_edge & (d_city < 90)
d_tier = ndimage.distance_transform_edt(~inner) * S + 25 * fbm(90, 2, seed=14)    # no ruled parallels
cliff_w = TIER_CLIFF * (1 + 0.3 * fbm(120, 2, seed=15))
d_falls = np.min([np.hypot(GX - f["x"], GZ - f["z"]) for f in plan["falls"] if f["name"] in ("Twin Falls", "Great Falls")], axis=0)
apron = APRON * smoothstep((d_falls - 40) / 80)                                   # the falls drop sheer from the edge
apron_h = 40 * smoothstep(d_tier / np.maximum(apron, 1)) * (apron > 1)
dc = np.maximum(0, d_tier - apron)
tier_h = CITY + 10 + apron_h + (TIER_TOP - 50) * smoothstep(dc / cliff_w) ** 0.6 + 0.5 * np.maximum(0, dc - cliff_w)
tier_w = np.where(tier, 1.0, 1 - smoothstep(ndimage.distance_transform_edt(~tier) * S / 220))
tier_w = tier_w * (1 - smoothstep((d_tier - 180) / 160))      # past its cliff the summits take over: no table
tier_h = np.where(tier_w > 0.02, plain + (tier_h - plain) * tier_w, -1e4)

# the city's bench: each district at its level; round it the ground climbs gently into the mountain inside the
# rebuilt area, and outside it falls away (a spur, never a flat chunk)
red_w = blur(red.astype(np.float64), 45 / S)      # no seam along the mark
climb = RED_RISE * smoothstep(d_city / 120) + 0.35 * np.maximum(0, d_city - 120)
fall = -math.tan(math.radians(52)) * np.maximum(0, d_city - 30) * (1 + 0.25 * fbm(150, 2, seed=23))
bench = L_use + red_w * climb + (1 - red_w) * fall

# the massif only rises from the city's edge: gently first inside the rebuilt area, then steeply; elsewhere sheer
cap = L_use + red_w * (RED_RISE * smoothstep(d_city / 150) + 1.5 * np.maximum(0, d_city - 150)) + \
      (1 - red_w) * (0.6 * np.minimum(d_city, 110) + 4.0 * np.maximum(0, d_city - 110))
cap = cap + 3.0 * np.maximum(0, d_city - 300)
T = smax(smax(-smax(-massif, -cap, 60), tier_h, 50), bench, 30)
T = T + (Surf - T) * cw                                                    # the districts dead level, eased at the edge
# its fall to the foot (sheer near the city, broader far off): only the foot pulls it down, never the cliff tops
W = (120 + 330 * smoothstep((d_city - 120) / 400)) * (1 + 0.3 * fbm(260, 2, seed=31))
t_f = np.clip(d_foot / W, 0, 1)
inside = plain + (T - plain) * (0.55 * smoothstep(t_f) ** 1.3 + 0.45 * smoothstep(t_f * 1.8) ** 0.8)
inside = inside + (T - inside) * cw

# flutes and strata on the steep ground
pre = blur(inside, 3)
gz_, gx_ = np.gradient(pre, S)
steep = smoothstep((np.degrees(np.arctan(np.hypot(gx_, gz_))) - 35) / 20)
th_m = np.arctan2(GZ - (-2700), GX - 1350); r_m = np.hypot(GX - 1350, GZ - (-2700))
flutes = polar_flutes(th_m + 0.25 * fbm(300, 2, seed=41), r_m, 900, seed=42)
inside = inside - 26 * (1 - flutes) * steep * nc                          # (was * ~city: a 26 m step at its edge)
q = inside / 34.0
strata = inside * 0.93 + 0.07 * 34.0 * (np.floor(q) + smoothstep((q - np.floor(q) - 0.7) / 0.3))
inside = inside + (strata - inside) * nc

# ======================= the faces below the city: outside the footprint, from its edge down =======================
rim_d, rim_i = ndimage.distance_transform_edt(~rim_px, return_distances=True, return_indices=True)
# the distance out from the cliff top is the footprint's smoothed signed distance (a raw distance to the edge's pixels
# is a staircase, and on an 83 degree face every half pixel of it is a 4 m tooth)
rim_d = np.maximum(0, sdF) * (rim_d > 0) + 0.0
edge_d, edge_i = ndimage.distance_transform_edt(~edge_px, return_distances=True, return_indices=True)
from_rim = blur(rim_px[edge_i[0], edge_i[1]].astype(np.float64), 3)        # the nearest edge is a cliff top (eased)
# the cliff's top meets the ground inside exactly (the old noise here was a step of up to 14 m along the rim)
top_at = blur(inside[rim_i[0], rim_i[1]], 5) - 8 * (0.5 + 0.5 * fbm(35, 2, seed=55)) * smoothstep((rim_d - 8) / 30)
drop = np.maximum(1.0, top_at - plain)
# buttresses: the cliff steps out along its length (ridged noise round the plaza), the same all the way down
ang = np.arctan2(gz[rim_i[0]] - C[1], gx[rim_i[1]] - C[0])
arc = ((ang + math.pi) * 420).astype(int)
butt = blur(noise1d(int(2 * math.pi * 420) + 10, 90, seed=51)[np.clip(arc, 0, None)] ** 2, 8)
# under the harbor the mountain's slope reaches out to the docks
d_dock = np.min([np.hypot(GX - dk["x"], GZ - dk["z"]) - dk["radius"] for dk in docks], axis=0)
cot = FACE_COT + (DOCK_COT - FACE_COT) * (1 - smoothstep((d_dock - 20) / 60))
# below the castle the cliff is plumb, with only a small flare: it hangs over air
d_castle = ndimage.distance_transform_edt(kind != 1) * S
cot = np.where(d_castle < 400, cot - (cot - 0.04) * (1 - smoothstep((d_castle - 20) / 80)), cot)
flare_here = FLARE * (0.35 + 0.65 * smoothstep((d_castle - 20) / 80))
run = np.maximum(0, rim_d - BUTTRESS * butt)
# stepped rock ledges below the rim: at each step depth the face steps out (a shelf), waving along the cliff
n_arc = int(2 * math.pi * 420) + 10
ai = np.clip(arc, 0, n_arc - 1)
steps = []
for k, (dep, width) in enumerate(((120, 34), (270, 40), (440, 34))):
    on = smoothstep((noise1d(n_arc, 130, seed=60 + k) - 0.62) / 0.2)            # where along the cliff a ledge runs
    jit = (noise1d(n_arc, 200, seed=70 + k) - 0.5) * 80                         # staggered +-40 m
    steps.append((blur(dep + jit[ai], 6), blur(width * on[ai], 6)))
not_castle = smoothstep((d_castle - 30) / 60)                                    # none under the castle: clear air


def ledge_run(depth):
    out = 0
    for dep, width in steps:
        out = out + width * not_castle * smoothstep((depth - dep) / 30)          # a sloping top, a steep face
    return out
# depth below the top for this run: run = depth*cot + FLARE*((depth/drop - 0.6)/0.4)^2 (solved by bisection)
lo, hi = np.zeros_like(run), drop.copy()
for _ in range(26):
    mid = (lo + hi) / 2
    f = mid * cot + flare_here * np.clip((mid / drop - 0.55) / 0.45, 0, 1) ** 2 + ledge_run(mid)
    lo = np.where(f < run, mid, lo); hi = np.where(f < run, hi, mid)
face = top_at - lo + 6 * fbm(40, 2, seed=52) * smoothstep(rim_d / 20)
face = np.maximum(plain, face) * (1 - smoothstep((rim_d - 520) / 80)) + plain * smoothstep((rim_d - 520) / 80)
# the foot elsewhere: a low talus skirt so the mountain melds into the plain
skirt = 35 * (1 - smoothstep(edge_d * S / 160)) ** 2 * (1 + 0.5 * fbm(120, 2, seed=53))
outside = plain + skirt + (face - plain - skirt) * from_rim
wF = smoothstep((sdF + 1.5) / 3)                                         # 0 inside the footprint, 1 outside: a smooth line
H = inside + (outside - inside) * wF
# across the footprint's edge itself: eased over a few metres, so its staircase never shows (the city's flats keep)
band = (1 - smoothstep(np.abs(sdF) / 6)) * (1 - cw)
H = H + (blur(H, 1.5) - H) * band
H = np.maximum(H, plain)

# ======================= the entrance path: a ledge falling gently round the south flank =======================
road = next(r for r in plan["roads"] if r["type"] == "street")
pts = np.array([p[:2] for p in road["points"]], float)
seg = np.hypot(*np.diff(pts, axis=0).T); cum = np.concatenate([[0], np.cumsum(seg)])
dense = np.stack([np.interp(np.arange(0, cum[-1], 1.0), cum, pts[:, 0]), np.interp(np.arange(0, cum[-1], 1.0), cum, pts[:, 1])], 1)
start_level = CITY
line = np.zeros((nz, nx), np.uint8)
s_map = np.zeros((nz, nx))
for k in range(len(dense) - 1):
    cv2.line(line, P(*dense[k]), P(*dense[k + 1]), 1, 1)
pd, pi_ = ndimage.distance_transform_edt(line == 0, return_distances=True, return_indices=True)
pd = blur(pd * S, 1.5)
tree = np.array(dense)
lu, lv_ = np.nonzero(line.T)                                                # u (x), v (z) of the line's pixels
s_line = np.zeros((nz, nx))
for u, v in zip(lu, lv_):
    s_line[v, u] = np.argmin(np.hypot(tree[:, 0] - gx[u], tree[:, 1] - gz[v]))
path_h = start_level - PATH_GRADE * s_line[pi_[0], pi_[1]]
half = 6.0
cut = path_h + math.tan(math.radians(62)) * np.maximum(0, pd - half)     # the cut into the slope above it
fillr = path_h - math.tan(math.radians(55)) * np.maximum(0, pd - half)   # the rock under its outer edge
w_cut = (1 - smoothstep((pd - 150) / 50)) * nc                            # eased out, not cut off at 200 m
w_fill = (1 - smoothstep((pd - 35) / 10)) * nc
H = H + (np.minimum(H, cut) - H) * w_cut
H = H + (np.maximum(H, fillr) - H) * w_fill

# ======================= gullies where the mountain's rivers run =======================
gul = np.zeros((nz, nx), np.float32)
for r in plan["rivers"]:
    for a, b in zip(r["points"], r["points"][1:]):
        w = (a[2] + b[2]) / 2 if len(a) > 2 and len(b) > 2 else float(r["width"])
        cv2.line(gul, P(a[0], a[1]), P(b[0], b[1]), 1.0, max(1, int((w + 16) / S)))
gul = blur(gul, 4) * (1 - smoothstep(sdF / 6)) * smoothstep((d_city - 10) / 30)
H = H - 12 * gul

# ======================= the slabs: what projects over the drop =======================
# A slab is the city's ground beyond the footprint. Its mesh (build_platform.gd) reaches ROOT_LAP m back over the
# city's own ground, so there is no seam where they meet. The terrain is never cut up to fit under a slab (that is what
# made the shards: rock pulled down to the slab's underside on one pixel and left at the city's level on the next).
# Under a slab it only stays a little below the slab's top; the slab's underside comes down at its keel from the free
# rim and, near the root, dives into the cliff, so the rock under an overhang is the slab growing out of the cliff face.
slab = ((city & (sdF >= 0) & (carve < 0.3))).astype(np.uint8)
slab = cv2.morphologyEx(slab, cv2.MORPH_OPEN, disc(3))
slab = cv2.morphologyEx(slab, cv2.MORPH_CLOSE, disc(4))
n_lab, lab = cv2.connectedComponents(slab, connectivity=4)
for i in range(1, n_lab):
    if (lab == i).sum() * S * S < 120: slab[lab == i] = 0
# the lap only over ground of the slab's own level (never out over a sunken basin beside it)
s_idx = ndimage.distance_transform_edt(slab == 0, return_distances=False, return_indices=True)
lap = (cv2.dilate(slab, disc(ROOT_LAP)) > 0) & (sdF < 0) & city & (carve < 0.3) & (np.abs(L_ext - L_ext[s_idx[0], s_idx[1]]) < 0.5)
mesh_m = ((slab > 0) | lap).astype(np.uint8)
# a slab's top keeps its district's level where the ground beside it is lower: the bank down into a basin is the
# slab's rock rim, not its grass top drooping down the bank (drapes)
top_level = np.where((mesh_m > 0) & (kind != 2), np.maximum(Surf, L_ext), Surf)   # (the harbor's walkways ramp
# between its docks' levels: there the smooth level stays)
d_attach = np.maximum(0, sdF)                                             # out from the footprint's edge
free = ~(city | (sdF < 0))                                                # the open air round a slab
d_free = blur(ndimage.distance_transform_edt(~free) * S, 1.5)             # in from a slab's free rim
d_edge = ndimage.distance_transform_edt(mesh_m) * S
# per piece: the castle deep (it holds the castle up), the city's edges middling, the harbor's hubs thin
part = np.where(mesh_m > 0, np.where(kind == 1, 1, np.where(kind == 2, 2, 0)), 0)
lip = blur(np.choose(part, [SLAB["edge"][0], SLAB["castle"][0], SLAB["harbor"][0]]).astype(np.float64), 5)
body_t = blur(np.choose(part, [SLAB["edge"][1], SLAB["castle"][1], SLAB["harbor"][1]]).astype(np.float64), 8)
keel = lip + math.tan(math.radians(KEEL_SLOPE)) * np.maximum(0, d_free - 2)
thick = np.minimum(keel, body_t)
lumps = (0.5 + 0.5 * fbm(60, 3, seed=81)) * 0.25 * np.minimum(thick, body_t) * smoothstep((d_free - 4) / 20)
under = top_level - thick - lumps
# under the castle: a hanging keel, deepest near its root
castle = (part == 1) & (slab > 0)
if castle.any():
    cy, cx = np.argwhere(castle & (d_attach < 60)).mean(0)
    under -= 70 * np.exp(-((GX - gx[int(cx)]) ** 2 + (GZ - gz[int(cy)]) ** 2) / (2 * 55 ** 2)) * smoothstep((d_free - 10) / 40) * (part == 1)
# the rock under a slab keeps 1.5 m below its top (0 at the mesh's rim, so no step where the mesh ends)
cover = blur(cv2.erode(mesh_m, disc(2)).astype(np.float64), 1.5)
H = np.where(cover > 0.001, np.minimum(H, top_level - 1.5 * smoothstep(cover / 0.5)), H)
# where the rock comes up under a slab its underside lies just inside it (hidden): the overhang grows out of the cliff
# face, and nowhere hangs below it as a blade (a set depth that dives "into the rock" shows wherever the rock falls away)
under = np.maximum(under, blur(H, 1.0) - 3.0)
air = (under - H)[castle & (d_attach > 50)]
print("slabs: %.3f km2 (castle %.3f), %.0f..%.0f m thick at the rim and middle; air under the castle beyond 50 m from its root: median %.0f m, least %.0f m" % (
    slab.sum() * S * S / 1e6, castle.sum() * S * S / 1e6, thick[slab > 0].min(), np.median(thick[slab > 0]),
    np.median(air) if air.size else 0, air.min() if air.size else 0))

# ======================= keep clear of the railway and the river; fade at the export's edge =======================
protect = {k: np.zeros((nz, nx), np.uint8) for k in KEEP}
rail = next(s for s in json.load(open(os.path.join(ROOT, "world/railway/network_built.json")))["segments"] if s["id"] == "seg34")
cv2.polylines(protect["railway"], [np.array([P(p[0], p[2]) for p in rail["points"]], np.int32)], False, 1, 3)
river = next(r for r in json.load(open(os.path.join(ROOT, "world/water/rivers.json")))["rivers"] if r["id"] == "river_neighagra")
cv2.polylines(protect["river"], [np.array([P(p[0], p[2]) for p in river["points"]], np.int32)], False, 1, max(1, int(river["width"] / S)))
env = np.ones((nz, nx))
for k, (clear, fade) in KEEP.items():
    env *= smoothstep((ndimage.distance_transform_edt(protect[k] == 0) * S - clear) / fade)
border = np.minimum.reduce([GX - EXPORT[0], EXPORT[1] - GX, GZ - EXPORT[2], EXPORT[3] - GZ])
env *= smoothstep((border - 20) / 80)
if np.any(city & (env < 0.999)):
    print("WARNING: the city reaches into a faded zone")
E = (H - plain) * env
E = blur(E, 0.8)
# the districts stay dead level (a weight, eased at their edges: never a mask, see NO HARD STEPS)
w_flat = cw * (1 - smoothstep(sdF / 3)) * smoothstep((env - 0.99) / 0.01) * (1 - smoothstep(cover / 0.3))
E = E + ((Surf - plain) - E) * w_flat
E[np.abs(E) < 0.01] = 0
H = plain + E

# ======================= paint =======================
# Painted at 1 m in the write, from the 1 m heights and smoothly upsampled fields: classed on the 2 m grid and blown up,
# every boundary between two paints (city green against cliff rock) was a 2 m staircase, as teeth in colour.
GRASS, GRASS_LIGHT, CLIFF, CLIFF_DARK, ROCK_FACE, MOUNTAIN, MOUNTAIN_DARK, FOREST, BRIGHT, RIVER_BED = 0, 2, 6, 7, 12, 14, 15, 11, 17, 18
n1 = 0.5 + 0.5 * fbm(40, 3, seed=61)
n2 = 0.5 + 0.5 * fbm(120, 3, seed=62)


def paint(H, plain, E, cw, sdF, carve, n1, n2, step):
    gzz, gxx = np.gradient(H, step)
    slope = np.degrees(np.arctan(np.hypot(gxx, gzz)))
    off_city = cw < 0.5
    base = np.full(H.shape, GRASS, np.uint8); over = np.full(H.shape, GRASS_LIGHT, np.uint8); blend = n1 * 0.5
    wood = (slope < 30) & off_city & (E > 3)
    base[wood] = GRASS; over[wood] = FOREST; blend[wood] = 0.35 + 0.4 * n2[wood]
    stony = (slope >= 30) & (slope < 42)
    base[stony] = FOREST; over[stony] = MOUNTAIN_DARK; blend[stony] = smoothstep((slope[stony] - 30) / 12) * 0.7
    rocky = (slope >= 42) & (slope < 58)
    base[rocky] = MOUNTAIN; over[rocky] = MOUNTAIN_DARK; blend[rocky] = 0.3 + 0.5 * n1[rocky]   # the show's cool grey-violet
    sheer = slope >= 58
    base[sheer] = CLIFF; over[sheer] = CLIFF_DARK; blend[sheer] = 0.25 + 0.5 * n2[sheer]
    ledge = (slope < 30) & off_city & (H > plain + 300)
    base[ledge] = GRASS; over[ledge] = MOUNTAIN; blend[ledge] = 0.25 + 0.5 * n1[ledge]
    top = (cw > 0.5) & (sdF < 0) & (slope < 35)                           # the city's ground; its banks stay rock
    base[top] = BRIGHT; over[top] = GRASS_LIGHT; blend[top] = 0.3 * n1[top]
    bed = (cw > 0.5) & (carve > 1.0) & (slope < 35)
    base[bed] = RIVER_BED; over[bed] = CLIFF_DARK; blend[bed] = 0.15 * n1[bed]
    return base, over, blend


paint_here = (np.abs(E) > 0.5) | (ndimage.distance_transform_edt(~F) * S < 60)

# ======================= the slabs as a mesh (build_platform.gd makes it a scene) =======================
from scipy.spatial import Delaunay


def slab_mesh():
    contours, _ = cv2.findContours(mesh_m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    rims = []
    for c in contours:
        if cv2.contourArea(c) * S * S < 100: continue
        c = c[:, 0, :].astype(np.float64)
        n = len(c); w = 4                                   # +-8 m: a rim with no pixel corners
        c = np.array([c[[(i + j) % n for j in range(-w, w + 1)]].mean(0) for i in range(n)])
        seglen = np.hypot(*np.diff(np.vstack([c, c[:1]]), axis=0).T); cum = np.concatenate([[0], np.cumsum(seglen)])
        k = max(8, int(cum[-1] * S / RIM_STEP))
        ts = np.linspace(0, cum[-1], k, endpoint=False)
        loop = np.stack([np.interp(ts, cum, np.append(c[:, 0], c[0, 0])), np.interp(ts, cum, np.append(c[:, 1], c[0, 1]))], 1)
        rims.append(loop)
    g = int(GRID_STEP / S)
    # a second ring RING_IN m inside the rim, so the underside's edge is a smooth band (straight from the rim to the
    # inner grid it zigzagged: teeth along the rim seen from below)
    gv_, gu_ = np.gradient(blur(d_edge, 1.5))
    ring = []
    for loop in rims:
        nrm = np.stack([ndimage.map_coordinates(gu_, [loop[:, 1], loop[:, 0]], order=1), ndimage.map_coordinates(gv_, [loop[:, 1], loop[:, 0]], order=1)], 1)
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
        q = loop + nrm * RING_IN / S
        dq = ndimage.map_coordinates(d_edge, [q[:, 1], q[:, 0]], order=1)
        ring.append(q[dq > RING_IN * 0.6])
    inner = np.argwhere((d_edge > RING_IN + GRID_STEP * 0.7)[::g, ::g]) * g
    pts = np.vstack([np.vstack(rims), np.vstack(ring), inner[:, ::-1].astype(np.float64)])
    tri = Delaunay(pts).simplices
    def inside_(p):
        u = np.clip(np.round(p[:, 0]).astype(int), 0, nx - 1); v = np.clip(np.round(p[:, 1]).astype(int), 0, nz - 1)
        return mesh_m[v, u] > 0
    keep = inside_(pts[tri].mean(1))
    for a, b in ((0, 1), (1, 2), (2, 0)):
        keep &= inside_((pts[tri[:, a]] + pts[tri[:, b]]) / 2) | (np.hypot(*(pts[tri[:, a]] - pts[tri[:, b]]).T) < 2)
    tri = tri[keep]
    sample = lambda grid, p: ndimage.map_coordinates(grid, [p[:, 1], p[:, 0]], order=1, mode="nearest")
    wxz = np.stack([X0 + pts[:, 0] * S, Z0 + pts[:, 1] * S], 1)
    nrim = sum(len(r) for r in rims)
    top_y = sample(top_level, pts)                                       # the city's ground, as the terrain has it
    lip_r = sample(lip, pts[:nrim])
    bot_y = sample(under, pts); bot_y[:nrim] = top_y[:nrim] - lip_r
    verts_top = np.column_stack([wxz[:, 0], top_y, wxz[:, 1]])
    verts_bot = np.column_stack([wxz[:, 0], bot_y, wxz[:, 1]])
    gv, gu = np.gradient(d_edge)
    inward = np.stack([sample(gu, pts[:nrim]), sample(gv, pts[:nrim])], 1)
    inward /= np.maximum(np.linalg.norm(inward, axis=1, keepdims=True), 1e-6)
    bev = np.minimum(BEVEL, 0.6 * lip_r)
    verts_bot[:nrim, 0] += inward[:, 0] * bev; verts_bot[:nrim, 2] += inward[:, 1] * bev
    side_v, side_t = [], []
    base_i = 0
    for loop in rims:
        m = len(loop)
        for i in range(m):
            j = (i + 1) % m
            a, b = base_i + i, base_i + j
            side_v += [verts_top[a], verts_top[b], verts_bot[b], verts_bot[a]]
            q = len(side_v) - 4
            side_t += [[q, q + 1, q + 2], [q, q + 2, q + 3]]
        base_i += m
    return verts_top, verts_bot, tri, np.array(side_v), np.array(side_t)


def oriented(verts, tris, want):
    """Flips triangles so their normals face `want` (+1 up, -1 down, 0 outward from the slab), and gives vertex normals."""
    a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    n = np.cross(b - a, c - a)
    if want == 0:
        mid = (a + b + c) / 3
        u = (mid[:, 0] - X0) / S; v = (mid[:, 2] - Z0) / S
        h = n[:, [0, 2]] / np.maximum(np.linalg.norm(n[:, [0, 2]], axis=1, keepdims=True), 1e-9)
        pu = np.clip(np.round(u + h[:, 0] * 3).astype(int), 0, nx - 1); pv = np.clip(np.round(v + h[:, 1] * 3).astype(int), 0, nz - 1)
        flip = mesh_m[pv, pu] > 0
    else:
        flip = n[:, 1] * want < 0
    tris = tris.copy(); tris[flip] = tris[flip][:, [0, 2, 1]]
    a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    n = np.cross(b - a, c - a)
    vn = np.zeros_like(verts)
    for k in range(3): np.add.at(vn, tris[:, k], n)
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-9)
    return tris, vn


vt, vb, tri, sv, st = slab_mesh()
t_top, n_top = oriented(vt, tri, +1)
t_bot, n_bot = oriented(vb, tri, -1)
t_side, n_side = oriented(sv, st, 0)
rock_v = np.vstack([vb, sv]); rock_n = np.vstack([n_bot, n_side]); rock_t = np.vstack([t_bot, t_side + len(vb)])
mesh = {"note": "Canterlot's projecting slabs (tools/town_planner/canterlot/build_mountain.py): world metres; build_platform.gd makes world/canterlot/platform.scn",
        "top": {"vertices": np.round(vt, 2).ravel().tolist(), "normals": np.round(n_top, 4).ravel().tolist(), "indices": t_top.ravel().tolist()},
        "rock": {"vertices": np.round(rock_v, 2).ravel().tolist(), "normals": np.round(rock_n, 4).ravel().tolist(), "indices": rock_t.ravel().tolist()}}
OUT = os.path.join(HERE, "out")
os.makedirs(OUT, exist_ok=True)
json.dump(mesh, open(os.path.join(OUT, "platform.json"), "w"))
print("slab mesh: %d top vertices, %d triangles in all" % (len(vt), len(t_top) + len(rock_t)))

# ======================= maps =======================
def relief(h, scale=2):
    hh = cv2.resize(h.astype(np.float32), (nx // scale, nz // scale), interpolation=cv2.INTER_AREA)
    g = np.gradient(hh, S * scale)
    light = np.clip(0.55 + (-g[1] * 0.6 - g[0] * 0.8) * 0.45, 0, 1)
    col = cv2.applyColorMap((np.clip((hh + 50) / 2200, 0, 1) * 255).astype(np.uint8), cv2.COLORMAP_TURBO).astype(np.float32)
    img = (col * (0.35 + 0.65 * light[..., None])).astype(np.uint8)
    for lev in range(0, 2300, 100):
        cs, _ = cv2.findContours(((hh > lev) * 255).astype(np.uint8), cv2.RETR_LIST, cv2.CHAIN_APPROX_NONE)
        cv2.drawContours(img, cs, -1, (30, 30, 30), 1)
    return img, scale


shown = np.where(slab > 0, top_level, H)
img, sc = relief(shown)
Pm = lambda x, z: (int((x - X0) / (S * sc)), int((z - Z0) / (S * sc)))
for d in plan["districts"]:
    cv2.polylines(img, [np.array([Pm(p[0], p[1]) for p in d["points"]], np.int32)], True, (255, 255, 255), 1, cv2.LINE_AA)
for g in plan["greens"]:
    cv2.polylines(img, [np.array([Pm(p[0], p[1]) for p in g["points"]], np.int32)], True, (40, 40, 40), 1, cv2.LINE_AA)
cs, _ = cv2.findContours(cv2.resize(slab, (img.shape[1], img.shape[0]), interpolation=cv2.INTER_NEAREST), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
cv2.drawContours(img, cs, -1, (60, 0, 200), 2)
for (x, z, top, *_) in PEAKS:
    cv2.putText(img, "%d" % top, Pm(x - 20, z), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
cv2.polylines(img, [np.array([Pm(p[0], p[2]) for p in rail["points"]], np.int32)], False, (0, 0, 0), 2, cv2.LINE_AA)
cv2.putText(img, "Canterlot V5: plaza %d m, summit %d m; white: districts, red: projecting slabs, grey: footprint; contours 100 m" % (CITY, H.max()),
            (8, img.shape[0] - 10), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
cv2.imwrite(os.path.join(OUT, "mountain_map.png"), img)
np.save(os.path.join(OUT, "mountain_h.npy"), shown.astype(np.float32))
print("mountain: plaza %d m, summit %.0f m; heights %.0f..%.0f; footprint %.2f km2" % (CITY, H.max(), H.min(), H.max(), F.sum() * S * S / 1e6))
if os.environ.get("CANTERLOT_DEBUG"):
    np.savez_compressed(os.path.join(OUT, "debug.npz"), H=H, T=T, inside=inside, outside=outside, F=F, slab=slab, under=under,
                        city=city, bench=bench, massif=massif, tier_h=tier_h, L_ext=L_ext, plain=plain)
if not WRITE:
    sys.exit(0)

# ======================= write: heights at 1 m (bilinear from the 2 m grid), paint at 1 m =======================
E1 = cv2.resize(E.astype(np.float32), (nx * S, nz * S), interpolation=cv2.INTER_LINEAR)[:NZ, :NX].astype(np.float64)
ch1 = np.abs(E1) > 0.01
H1 = plain1 + E1
up = lambda a, interp=cv2.INTER_NEAREST: cv2.resize(a, (nx * S, nz * S), interpolation=interp)[:NZ, :NX]
# dead level at 1 m too: the same eased weight, both upsampled smoothly (a nearest-neighbour level here was the
# 2 m staircase again, as teeth along every change of level)
w1 = up(w_flat.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
lev1 = up(Surf.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
H1 = H1 + (lev1 - H1) * w1
ch1 |= w1 > 0.001
lin = lambda a: up(a.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
base1, over1, blend1 = paint(H1, plain1, H1 - plain1, lin(cw), lin(sdF), lin(carve), lin(n1), lin(n2), 1.0)
paint1 = up(paint_here.astype(np.uint8)) > 0
control = ((base1.astype(np.uint32) & 31) << 27) | ((over1.astype(np.uint32) & 31) << 22) | ((np.round(np.clip(blend1, 0, 1) * 255).astype(np.uint32) & 255) << 14)

SCULPT = os.path.join(ROOT, "world/terrain/sculpt")
index_path = os.path.join(SCULPT, "index.json"); index = json.load(open(index_path))
SURF = os.path.join(ROOT, "world/biomes/authored")
bundle_path = os.path.join(SURF, "bundle.json"); bundle = json.load(open(bundle_path))
side_path = os.path.join(SURF, "surface_index.json"); side = json.load(open(side_path))
undo_path = os.path.join(HERE, "mountain_undo.json")
undo = json.load(open(undo_path)) if os.path.exists(undo_path) else {"sculpt": {}, "surface": {}}
# start again from the overlays as they were before the mountain (a rerun rewrites every region it needs)
for key, old in undo["sculpt"].items():
    if old: index["tiles"][key] = old
    else: index["tiles"].pop(key, None)
for key, old in undo["surface"].items():
    for tiles in (bundle["surface"]["tiles"], side["tiles"]):
        if old: tiles[key] = old
        else: tiles.pop(key, None)
for lz in range(math.floor(Z0 / REGION), math.floor((Z0 + NZ - 1) / REGION) + 1):
    for lx in range(math.floor(X0 / REGION), math.floor((X0 + NX - 1) / REGION) + 1):
        key = f"{lx}_{lz}"
        rx0, rz0 = lx * REGION, lz * REGION
        ax0, ax1 = max(X0, rx0), min(X0 + NX, rx0 + REGION)
        az0, az1 = max(Z0, rz0), min(Z0 + NZ, rz0 + REGION)
        if ax0 >= ax1 or az0 >= az1:
            continue
        sl_w = (slice(az0 - Z0, az1 - Z0), slice(ax0 - X0, ax1 - X0))
        sl_r = (slice(az0 - rz0, az1 - rz0), slice(ax0 - rx0, ax1 - rx0))
        sub = ch1[sl_w]
        if sub.any():
            old = undo["sculpt"].get(key, index["tiles"].get(key))
            heights = np.zeros((REGION, REGION), "<f4"); coverage = np.zeros((REGION, REGION), np.uint8)
            if old:
                f = os.path.join(SCULPT, old)
                heights = np.fromfile(os.path.join(f, "height.f32"), "<f4").reshape(REGION, REGION).copy()
                coverage = np.where(cv2.imread(os.path.join(f, "coverage.png"), cv2.IMREAD_GRAYSCALE) > 0, 255, 0).astype(np.uint8)
            hs, cs_ = heights[sl_r], coverage[sl_r]
            hs[sub] = H1[sl_w][sub]; cs_[sub] = 255
            folder = os.path.join(SCULPT, key, TAG); os.makedirs(folder, exist_ok=True)
            heights.tofile(os.path.join(folder, "height.f32"))
            cv2.imwrite(os.path.join(folder, "coverage.png"), coverage)
            json.dump({"bounds": [0, 0, REGION, REGION], "repair": "Canterlot remake (tools/town_planner/canterlot/build_mountain.py): "
                       "the mountain; the earlier overlay (%s) elsewhere in the region" % (old or "none")}, open(os.path.join(folder, "meta.json"), "w"), indent="\t")
            undo["sculpt"][key] = old; index["tiles"][key] = f"{key}/{TAG}"
            print("  heights", key, "over", old, ":", int(sub.sum()), "m2")
        sub = paint1[sl_w]
        if sub.any():
            old = undo["surface"].get(key, bundle["surface"]["tiles"].get(key))
            ctl = np.zeros((REGION, REGION), "<u4"); cov = np.zeros((REGION, REGION), np.uint8)
            if old:
                f = os.path.join(SURF, old)
                ctl = np.fromfile(os.path.join(f, "control.f32"), "<u4").reshape(REGION, REGION).copy()
                cov = np.where(cv2.imread(os.path.join(f, "coverage.png"), cv2.IMREAD_GRAYSCALE) > 0, 255, 0).astype(np.uint8)
            cl, cv_ = ctl[sl_r], cov[sl_r]
            cl[sub] = control[sl_w][sub]; cv_[sub] = 255
            rel = f"surface/{key}/{TAG}"; folder = os.path.join(SURF, rel); os.makedirs(folder, exist_ok=True)
            ctl.tofile(os.path.join(folder, "control.f32"))
            cv2.imwrite(os.path.join(folder, "coverage.png"), cov)
            for name, shift, mask in (("base", 27, 31), ("overlay", 22, 31), ("blend", 14, 255)):
                cv2.imwrite(os.path.join(folder, name + ".png"), ((ctl >> shift) & mask).astype(np.uint8))
            json.dump({"bounds": [0, 0, REGION, REGION]}, open(os.path.join(folder, "meta.json"), "w"), indent=2)
            undo["surface"][key] = old; bundle["surface"]["tiles"][key] = rel; side["tiles"][key] = rel
            print("  paint", key, "over", old, ":", int(sub.sum()), "m2")
json.dump(index, open(index_path, "w"), indent=2)
json.dump(bundle, open(bundle_path, "w", encoding="utf-8"), indent=2)
json.dump(side, open(side_path, "w"), indent=2)
json.dump(undo, open(undo_path, "w"), indent="\t")
half = np.where(ch1, H1, np.nan)[::2, ::2].astype("<f4")
half.tofile(os.path.join(OUT, "mountain_half.f32"))
json.dump({"origin": [X0, Z0], "step": 2, "columns": half.shape[1], "rows": half.shape[0]}, open(os.path.join(OUT, "mountain_half.json"), "w"))
print("written; undo in", os.path.relpath(undo_path, ROOT))

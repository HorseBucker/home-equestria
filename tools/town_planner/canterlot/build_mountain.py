"""Canterlot, stage 4 (V10 blockout): the mountain, with the city built into it.

    python tools/town_planner/canterlot/build_mountain.py <ground dir> [--write]

<ground dir> holds a 1 m export of the ground with no mountain on it (export_terrain.gd -- --bounds 0 2450 -3800 -1200 1,
after the wipe). Reads canterlot_plan.json (prepare_build.py writes it from the planner's plan, the mountain drawn in) and
out/pieces.json (blockout.py pieces: what is built of stone off the mountain, and the stairs). Without --write it
draws out/mountain_map.png and saves the heights for blockout.py (out/terrain_h.npy); with --write it also writes the
sculpt overlays (<region>/canterlot_mountain_20261128), the paint (surface/<region>/canterlot_mountain_20261128) and
out/mountain_half.*.

The plan's marks drive it:
  footprint  the green (lawn/garden) mark: the mountain under the city. Every district inside it stands on the
             mountain at its level ("level", m above the centre plaza); the docks sit on ledges of it
  projects   whatever part of the city lies outside the footprint is pony-made stone (blockout.py): the castle's outer
             half, the Lower crescent's edge, the harbor's hubs, the basins, the amphitheater and the balcony. The
             terrain only keeps below them (and below the stairs), eased, so nothing z-fights and nothing pokes through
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
EXPORT = (-400, 2700, -4200, -800)
S = 2                                        # working grid, m

CITY = 850.0                                 # m: the centre plaza
RIM_NEAR = 360.0                             # m: the footprint's edge this near the city is its front; farther, the foot
FRONT_DROP = 30.0                            # m below the city's edge the rock starts (above it: the city's masonry bowl)
FLANK_TOP, FLANK_FOOT = 58.0, 28.0           # degrees: the flanks below the city, at their top and at their foot
RED_RISE = 55.0                              # m the ground climbs, gently, across the rebuilt area behind the city
TIER_TOP = 280.0                             # m above the plaza: the cliff the two falls come down
TIER_CLIFF = 130.0                           # m: how far back that cliff climbs
APRON = 170.0                                # m of gentle rise before it (not at the two falls, which drop sheer)
DOME = (700.0, 650.0)                        # m: the massif's body over the plain and how far in it reaches it
SPURS = 70.0                                 # m: rounded ridges and valleys down its flanks
VALLEY, VALLEY_W = 16.0, 30.0                # m: a mountain stream's valley, deep and half wide
FORECOURT = (110.0, 80.0)                    # m: the open, flat ground outside the city's gate (across, out)
ROAD_GRADE = 0.08                            # the entrance road's fall
ROAD_W = (18.0, 8.0)                         # m: the road wide where it leaves the forecourt, narrowing as it goes down
# the summits (planner coordinates before prepare_build.py's `place`): broad and melted into one massif
sys.path.insert(0, HERE)
from prepare_build import place as _place, GROW
# the summits, in the game's coordinates: kept well clear of the railway to Cloudsdale that wraps round the mountain's
# north and east (a summit 400 m from it was cut off by its clear zone into a 900 m sheer wall, critic round 1)
# the mountain, as the painting's: a tall crag north-east of the city behind the Falls Lake (the two falls come down its
# west face), a lesser peak beside it, all on a broad base easing out to the plain
PEAKS2 = [  # x, z, top (m), radius (m), profile power (higher: a sharper top), fluting
    (1330.0, -2590.0, 2000.0, 430.0, 2.2, 0.20),
    (1590.0, -2350.0, 1450.0, 380.0, 2.0, 0.10)]
BASE = (1080.0, -2360.0, 1500.0)              # the base: centre (x, z) and how far out it reaches (m)
BASE_TOP = 560.0                              # m over the plain at its centre
EROSION_DROPS = 260000
ROAD_LEN = 1200.0                            # m: only the road's beginning, for now
SUMMITS = [(x, z, top, R, R) for (x, z, top, R, _, _) in PEAKS2]
SHOULDER = 760.0                             # m: how far out the shoulder under the city's front falls to the plain
MASSIF_C = (1330.0, -2200.0)                              # the massif's heart
PONYVILLE = (136.0, -176.0)
KEEP = {"railway": (60, 300), "river": (150, 250)}       # clear distance, fade (m)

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
        v_ = np.interp(np.arange(n), np.arange(k) * wl, r.uniform(-1, 1, k))
        out += amp * (1 - np.sqrt(v_ * v_ + 0.03)); total += amp          # (crests rounded, as the flutes')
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
    m = (fill([d["points"]]) > 0) & F                                       # (off the mountain: stone pieces)
    if not m.any(): continue
    if d["name"] == "Sky Harbor":
        city |= m; kind[m] = 2; continue
    lv = np.full((nz, nx), CITY + d.get("level", 0))
    if d.get("rise"):
        lv = lv + d["rise"] * smoothstep((np.hypot(GX - C[0], GZ - C[1]) - 174) / 203)
    levels = np.where(m, lv, levels); city |= m
    if d["name"] == "Castle": kind[m] = 1
for l in plan["lakes"]:
    m = (fill([l["points"]]) > 0) & F; city |= m
    if m.any(): levels = np.where(m, CITY + l.get("level", 0), levels)    # (a lake is flat: never on a rise's slope)
# the city's rivers where they run beside it on the mountain (the East River along the South city's wall, the
# lower Twin Falls Run along the North bank): their corridors are the city's ground, at the level beside them, so
# their channels are cut as the city's are (their water stands in them, never under the ground)
district_m = city.copy()
d_district = ndimage.distance_transform_edt(~district_m) * S
corr = np.zeros((nz, nx), np.uint8)
for r in plan["rivers"]:
    if not r.get("name") or r.get("canal"): continue
    for a, b in zip(r["points"], r["points"][1:]):
        w = (a[2] + b[2]) / 2 if len(a) > 2 and len(b) > 2 else float(r["width"])
        cv2.line(corr, P(a[0], a[1]), P(b[0], b[1]), 1, max(1, int((w + 8) / S)))
city |= (corr > 0) & F & (d_district < 25)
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
# ... except where a wall stands on the change (the Lower crescent's retaining walls W10, W13): there the bank is
# about 2 m wide, inside the wall's 2.5 m (blockout.py builds it), so no slope shows either side of it
wall_on_step = np.zeros((nz, nx), np.uint8)
for wi in (10, 13):
    cv2.polylines(wall_on_step, [poly(plan["walls"][wi]["points"])], False, 1, 1)
w_wall = blur(cv2.dilate(wall_on_step, disc(6)).astype(np.float64), 2.0)
L_sm = L_sm + (blur(L_ext, 0.6) - L_sm) * w_wall
L_use = L_sm + (blur(L_ext, 40.0 / S) - L_sm) * smoothstep((d_city - 10) / 60)
F_out = ndimage.distance_transform_edt(~F) * S
sdF = blur(F_out - ndimage.distance_transform_edt(F) * S, 1.5)              # m to the footprint's edge, + outside

# the channels: the rivers through the city cut into its ground; round the castle (on the Centre's level) they are
# its moat. Distances from the drawn lines themselves, so the banks are smooth
MOAT_DEPTH, CHANNEL_DEPTH, POOL_DEPTH = 5.0, 5.0, 4.0     # (the moat as deep as the channels: their stone troughs
                                                         # off the mountain carry on at the same depth, blockout.py)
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
lake_m = (fill([l["points"] for l in plan["lakes"]]) * F).astype(np.float64)   # (the basins' pools are stone)
carve = np.maximum(carve, POOL_DEPTH * smoothstep((blur(lake_m, 2.0 / S) - 0.3) / 0.5))
carve = carve * cw
Surf = L_use - carve                                                        # the city's ground

# ======================= the mountain (2026-11-30, as the reference painting): a tall crag over the city =======================
# The painting's Canterlot clings to the side of one tall rock crag: the crag rises far above the city behind it (here
# north-east, behind the Falls Lake: the two falls come down its west face), steep and fluted, on a broad base that eases
# out into foothills. The city's front stands on its masonry bowls on that base (the rock FRONT_DROP m below them,
# falling away on a concave shoulder). A hydraulic erosion pass then carves the gullies and spurs a real mountain has.
edge_px = F & ~ndimage.binary_erosion(F)
rim_px = edge_px & (d_city < RIM_NEAR)


def rounded(v):
    return 1 - np.sqrt(v * v + 0.06)                                       # a ridge's crest, rounded (never a fin)


def ridged2d(wl, seed, warp=0.0):
    """Ridged 2-D noise, 0..1, with rounded crests; domain-warped so the ridges wander."""
    vv = np.arange(nz, dtype=np.float64)[:, None] + fbm(wl * 2.0, 2, seed=seed + 2) * warp / S
    uu = np.arange(nx, dtype=np.float64)[None, :] + fbm(wl * 2.0, 2, seed=seed + 1) * warp / S
    vv = np.clip(vv, 0, nz - 1); uu = np.clip(uu, 0, nx - 1)
    out = 0; total = 0
    for k, (w, a) in enumerate(((wl, 1.0), (wl / 2.1, 0.5), (wl / 4.3, 0.25))):
        sh = ndimage.map_coordinates(fbm(w, 1, seed=seed + 10 + k), [vv, uu], order=1, mode="nearest")
        out = out + a * rounded(sh * 1.6); total += a
    return out / total


def angular(th, n, seed):
    """Smooth periodic noise round a circle (n lumps), -1..1."""
    r_ = np.random.default_rng(seed); out = 0; tot = 0
    for k in range(1, n + 1):
        a = 1.0 / k ** 0.9; out = out + a * np.sin(k * th + r_.uniform(0, 2 * math.pi)); tot += a
    return out / tot


def peak(cx, cz, top, R, power, flutes, seed):
    """A steep rock peak: concave flanks (steepest near the top), its outline lobed and fluted (vertical ribs)."""
    wx_ = fbm(400, 2, seed=seed + 1) * 60; wz_ = fbm(400, 2, seed=seed + 2) * 60
    dx, dz = GX + wx_ - cx, GZ + wz_ - cz
    r = np.hypot(dx, dz); th = np.arctan2(dz, dx)
    lobes = 1 + 0.22 * angular(th, 5, seed)                                 # buttresses and bays
    ribs = 1 + flutes * (np.sqrt(angular(th, 40, seed + 9) ** 2 + 0.04) - 0.5)   # fluting down its faces (rounded)
    Rr = R * lobes * ribs
    t = np.clip(r / Rr, 0, 1)
    base = base_h                                                           # (rising out of the base: no rim at its foot)
    # a tower of rock: its sides near vertical, its top broad and slanting up to the summit at its back (away from the
    # city), rough; its foot flaring into the base (the base's smax)
    tilt = 0.78 + 0.22 * (0.5 + 0.5 * np.cos(th - back_dir)) + 0.05 * fbm(120, 2, seed=seed + 3)
    h = base + (top - base) * tilt * np.clip(1 - t ** power, 0, 1) ** 1.1
    return np.where(r < Rr, h, -1e4)


# the broad base: everything round the crag and the city rises to it, easing out to the plain (concave)
bx, bz, bR = BASE
r_b = np.hypot(GX - bx, GZ - bz) * (1 + 0.18 * fbm(700, 2, seed=5)) * (1 + 0.12 * angular(np.arctan2(GZ - bz, GX - bx), 4, 6))
t_b = np.clip(r_b / bR, 0, 1)
base_h = plain + BASE_TOP * (1 - t_b) ** 1.5
massif = base_h
back_dir = math.atan2(PEAKS2[0][1] - C[1], PEAKS2[0][0] - C[0])           # (from the city toward the crag's back)
for k, (cx, cz, top, R, pw, fl) in enumerate(PEAKS2):
    massif = smax(massif, peak(cx, cz, top, R, pw, fl, seed=40 + k * 7), 70)
massif = np.maximum(massif, plain)
# never south of z -1100 (Ponyville's regions): the foot eases out before it
SOUTH_LIMIT = -1100.0
massif = plain + (massif - plain) * smoothstep((SOUTH_LIMIT - GZ) / 200.0)
mtn_area = smoothstep((massif - plain - 0.5) / 4.0)
# spurs and gullies down the base (erosion deepens them)
on_base = smoothstep((massif - plain - 40) / 120) * (1 - smoothstep((massif - plain - 900) / 200))
massif = massif + SPURS * (ridged2d(240, 70, warp=160) - 0.55) * on_base
d_falls = np.min([np.hypot(GX - f["x"], GZ - f["z"]) for f in plan["falls"] if f["name"] in ("Twin Falls", "Great Falls")], axis=0)

# the shoulder the city's front stands on: the rock FRONT_DROP m below the city's edge, falling away concave (steep at
# its top, easing out), its reach wandering
dist_front = np.maximum(0, sd_city)
near_lv = blur(L_ext, 8)
reach = SHOULDER * (1 + 0.35 * (ridged2d(200, 90, warp=120) - 0.5))
ts = np.clip(dist_front / reach, 0, 1)
shoulder = (near_lv - FRONT_DROP - plain) * (1 - ts) ** 2.0 + plain
shoulder = np.where(sdF > -5, shoulder, -1e4)
shoulder_w = smoothstep((SHOULDER + 120 - d_city) / 150)
nat = smax(massif, np.where(shoulder_w > 0.01, plain + (shoulder - plain) * shoulder_w, -1e4), 40)

# the city's bench: the ground behind it climbs into the crag (gently across the rebuilt area), the districts dead level
red_w = blur(red.astype(np.float64), 60 / S)
cap = L_use + red_w * (RED_RISE * smoothstep(d_city / 200) + 1.1 * np.maximum(0, d_city - 200)) + \
      (1 - red_w) * (0.7 * np.minimum(d_city, 120) + 1.5 * np.maximum(0, d_city - 120))
crag_w = smoothstep((massif - CITY - 60) / 120)                             # (the crag itself rises free of the cap)
# (where the crag rises behind the city it climbs from the bench at about 72 degrees: never a sliced vertical face)
cap = cap + crag_w * np.maximum(0.0, L_use + 3.0 * np.maximum(0.0, d_city - 15.0) - cap)
H = -smax(-nat, -cap, 50)
front_w = (1 - cw) * smoothstep((sdF + 3) / 6) * (1 - smoothstep((d_city - 60) / 40))
H = H + (np.minimum(H, near_lv - FRONT_DROP) - H) * front_w * smoothstep(dist_front / 2.0)
H = H + (Surf - H) * cw
H = np.maximum(H, plain)
H = plain + (H - plain) * np.maximum(smoothstep((SOUTH_LIMIT - GZ) / 200.0), cw)


# ---- hydraulic erosion (droplets, vectorised), at 4 m over the mountain; never on the city or round it ----
def erode(Hs, n_drops, seed):
    r_ = np.random.default_rng(seed)
    ny_, nx_ = Hs.shape
    cand = np.argwhere(Hs > np.percentile(Hs, 40))
    INERTIA, CAP, MINSL, ERO, DEP, EVAP, GRAV, STEPS, MAXE = 0.3, 1.6, 0.02, 0.12, 0.08, 0.02, 6.0, 100, 0.5
    done = 0
    while done < n_drops:
        N = min(60000, n_drops - done); done += N
        pick = cand[r_.integers(0, len(cand), N)]
        pz = pick[:, 0] + r_.uniform(0, 1, N); px = pick[:, 1] + r_.uniform(0, 1, N)
        dx = np.zeros(N); dz = np.zeros(N); spd = np.ones(N); wat = np.ones(N); sed = np.zeros(N)
        alive = (px > 1) & (px < nx_ - 2) & (pz > 1) & (pz < ny_ - 2)
        for _ in range(STEPS):
            ix = np.clip(px.astype(int), 0, nx_ - 2); iz = np.clip(pz.astype(int), 0, ny_ - 2)
            fx = px - ix; fz = pz - iz
            h00 = Hs[iz, ix]; h10 = Hs[iz, ix + 1]; h01 = Hs[iz + 1, ix]; h11 = Hs[iz + 1, ix + 1]
            gx_ = (h10 - h00) * (1 - fz) + (h11 - h01) * fz; gz_ = (h01 - h00) * (1 - fx) + (h11 - h10) * fx
            h = h00 * (1 - fx) * (1 - fz) + h10 * fx * (1 - fz) + h01 * (1 - fx) * fz + h11 * fx * fz
            dx = dx * INERTIA - gx_ * (1 - INERTIA); dz = dz * INERTIA - gz_ * (1 - INERTIA)
            L = np.hypot(dx, dz)
            z0_ = L < 1e-9
            ang_ = r_.uniform(0, 2 * math.pi, N)
            dx = np.where(z0_, np.cos(ang_), dx / np.maximum(L, 1e-9)); dz = np.where(z0_, np.sin(ang_), dz / np.maximum(L, 1e-9))
            npx = px + dx; npz = pz + dz
            alive &= (npx > 1) & (npx < nx_ - 2) & (npz > 1) & (npz < ny_ - 2)
            jx = np.clip(npx.astype(int), 0, nx_ - 2); jz = np.clip(npz.astype(int), 0, ny_ - 2)
            gx2 = npx - jx; gz2 = npz - jz
            nh = (Hs[jz, jx] * (1 - gx2) * (1 - gz2) + Hs[jz, jx + 1] * gx2 * (1 - gz2) +
                  Hs[jz + 1, jx] * (1 - gx2) * gz2 + Hs[jz + 1, jx + 1] * gx2 * gz2)
            dh = nh - h
            capc = np.maximum(-dh, MINSL) * spd * wat * CAP
            dep = alive & ((sed > capc) | (dh > 0))
            ero = alive & ~dep
            a_dep = np.where(dh > 0, np.minimum(dh, sed), (sed - capc) * DEP)
            a_ero = np.minimum(np.minimum((capc - sed) * ERO, -dh), MAXE)
            change = np.where(dep, a_dep, 0.0) - np.where(ero, a_ero, 0.0)
            sed = sed - change
            for (oz, ox, w) in ((0, 0, (1 - fx) * (1 - fz)), (0, 1, fx * (1 - fz)), (1, 0, (1 - fx) * fz), (1, 1, fx * fz)):
                np.add.at(Hs, (iz + oz, ix + ox), change * w * alive)
            spd = np.minimum(np.sqrt(np.maximum(0.0, spd * spd - dh * GRAV)), 10.0)
            wat = wat * (1 - EVAP)
            px = np.where(alive, npx, px); pz = np.where(alive, npz, pz)
            if not alive.any(): break
    return Hs


E_STEP = 4
ys_, xs_ = np.nonzero((H - plain) > 20)
v0e, v1e = max(0, ys_.min() - 10), min(nz, ys_.max() + 10); u0e, u1e = max(0, xs_.min() - 10), min(nx, xs_.max() + 10)
sub0 = H[v0e:v1e, u0e:u1e]
small = cv2.resize(sub0.astype(np.float32), ((u1e - u0e) // (E_STEP // S), (v1e - v0e) // (E_STEP // S)), interpolation=cv2.INTER_AREA).astype(np.float64)
eroded = erode(small.copy() / E_STEP, EROSION_DROPS, seed=1130) * E_STEP     # (heights in cells: slopes as the model wants)
delta = cv2.GaussianBlur((eroded - small).astype(np.float32), (0, 0), 2.2)
delta = cv2.resize(delta, (u1e - u0e, v1e - v0e), interpolation=cv2.INTER_CUBIC).astype(np.float64)
keep_e = (1 - cw[v0e:v1e, u0e:u1e]) * smoothstep((d_city[v0e:v1e, u0e:u1e] - 25) / 50)
H[v0e:v1e, u0e:u1e] += np.clip(delta, -40, 5) * keep_e
print("erosion: %d droplets; cut up to %.0f m, laid down up to %.0f m" % (EROSION_DROPS, -delta.min(), delta.max()))
H = np.maximum(H, plain)
inside = H.copy(); outside = H; T = H

# ---- the mountain's streams in their beds (a shallow valley well away from the lake and the city) ----
for r in plan["rivers"]:
    nature = (not r.get("name")) or r.get("canal") or r["name"] in ("Twin Falls Run", "Great Falls Run", "North River")
    if not nature: continue
    line_ = np.zeros((nz, nx), np.uint8)
    for a, b in zip(r["points"], r["points"][1:]):
        cv2.line(line_, P(a[0], a[1]), P(b[0], b[1]), 1, 1)
    dd = blur(ndimage.distance_transform_edt(line_ == 0) * S, 1.5)
    hw = float(np.median([q[2] if len(q) > 2 else r["width"] for q in r["points"]])) / 2
    off = (1 - cw) * smoothstep((d_city - 15) / 40)
    far = smoothstep((d_city - 80) / 120)                                    # (no ditch beside the lake)
    H = H - VALLEY * (1 - smoothstep(dd / VALLEY_W)) ** 1.6 * off * far
    H = H - 1.0 * (1 - smoothstep((dd - hw + 1.0) / 3.0)) * off

# ---- the entrance road: a broad, flat forecourt at the city's gate, then the start of the road wrapping round the
#      mountain (only its first ROAD_LEN m for now): it narrows as it goes, lying along the mountainside at its grade ----
g0 = next(g for g in plan["gates"] if g.get("style") == "portcullis" and math.hypot(g["x"] - C[0], g["z"] - C[1]) > 200)
gate = np.array([g0["x"], g0["z"]])
sample = lambda p: float(ndimage.map_coordinates(H, [[(p[1] - Z0) / S], [(p[0] - X0) / S]], order=1)[0])
in_city = lambda p: cw[int(np.clip(round((p[1] - Z0) / S), 0, nz - 1)), int(np.clip(round((p[0] - X0) / S), 0, nx - 1))] > 0.2
out_dir = gate - C; out_dir /= np.linalg.norm(out_dir)
road = [gate + out_dir * 6, gate + out_dir * (FORECOURT[1] * 0.5), gate + out_dir * FORECOURT[1]]
heights = [CITY, CITY, CITY]
# round the crag (the mountain's heart), the way away from the city
Sx, Sz = PEAKS2[0][0], PEAKS2[0][1]
pt = lambda th_, r_: np.array([Sx + r_ * math.cos(th_), Sz + r_ * math.sin(th_)])
th = math.atan2(road[-1][1] - Sz, road[-1][0] - Sx); r = float(np.hypot(road[-1][0] - Sx, road[-1][1] - Sz))
to_city = math.atan2(C[1] - Sz, C[0] - Sx)
direction = -1.0 if ((th - to_city + math.pi) % (2 * math.pi) - math.pi) > 0 else 1.0   # (turning away from the city)
direction = -direction if False else direction
h = CITY


def solve_r(th_, h_, r_prev):
    best = None
    for rr in np.arange(max(60.0, r_prev - 5), r_prev + 5.01, 0.5):
        q = pt(th_, rr)
        if in_city(q): continue
        dh = sample(q) - h_
        if best is None or abs(dh) < abs(best[1]): best = (rr, dh)
    return best[0] if best else r_prev


s_run = 0.0
while s_run < ROAD_LEN:
    h_next = h - ROAD_GRADE * 4.0
    th_next = th + direction * 4.0 / max(r, 30.0)
    r = solve_r(th_next, h_next, r); th = th_next; h = h_next
    q = pt(th, r)
    road.append(q); heights.append(h); s_run += 4.0
road = np.array(road); heights = np.array(heights)
heights = np.minimum.accumulate(heights)
print("road: its first %.1f km, from the gate at %.0f m down to %.0f m" % (s_run / 1000, heights[0], heights[-1]))


def road_half(sk):
    """Half its width at sk m along: the forecourt's, funnelling to the road's, then narrowing on down."""
    f = FORECOURT[1]
    a = FORECOURT[0] / 2 + (ROAD_W[0] / 2 - FORECOURT[0] / 2) * smoothstep((sk - f) / 90)
    return a + (ROAD_W[1] / 2 - ROAD_W[0] / 2) * smoothstep((sk - f - 90) / 400)

# its bench, segment by segment (where two legs of the zig-zag pass near each other neither may win outright, or a
# step forms between them): the cut above is the lowest of every segment's cut (40 degrees, eased at its top), the fill
# below the highest of their small fills, the road itself flat across its width. Computed from exact distances, at 2 m
# here and again at 1 m in the write, so its edges are smooth lines, never the grid's steps
dense_s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(road, axis=0), axis=1))])
fd = np.array([-out_dir[1], out_dir[0]])
corners = [gate + fd * FORECOURT[0] / 2, gate - fd * FORECOURT[0] / 2, gate - fd * FORECOURT[0] / 2 + out_dir * FORECOURT[1], gate + fd * FORECOURT[0] / 2 + out_dir * FORECOURT[1]]
CUT_T, FILL_T = math.tan(math.radians(40)), math.tan(math.radians(34))


def road_apply(Hg, gxg, gzg, cwg):
    cut_all = np.full(Hg.shape, np.inf); fill_all = np.full(Hg.shape, -np.inf)
    on_road = np.zeros(Hg.shape); road_top = np.full(Hg.shape, np.inf)
    st = gxg[0, 1] - gxg[0, 0]; ox, oz = gxg[0, 0], gzg[0, 0]
    for k in range(len(road) - 1):
        a_, b_ = road[k], road[k + 1]
        u0 = int(max(0, (min(a_[0], b_[0]) - 45 - ox) / st)); u1 = int(min(Hg.shape[1] - 1, (max(a_[0], b_[0]) + 45 - ox) / st))
        v0 = int(max(0, (min(a_[1], b_[1]) - 45 - oz) / st)); v1 = int(min(Hg.shape[0] - 1, (max(a_[1], b_[1]) + 45 - oz) / st))
        if u1 < u0 or v1 < v0: continue
        sl = (slice(v0, v1 + 1), slice(u0, u1 + 1))
        sx, sz = gxg[sl], gzg[sl]
        vx, vz = b_[0] - a_[0], b_[1] - a_[1]; L2 = vx * vx + vz * vz + 1e-9
        t = np.clip(((sx - a_[0]) * vx + (sz - a_[1]) * vz) / L2, 0, 1)
        d = np.hypot(sx - a_[0] - t * vx, sz - a_[1] - t * vz)
        hk = heights[k] + (heights[k + 1] - heights[k]) * t
        sk = dense_s[k] + (dense_s[k + 1] - dense_s[k]) * t
        hw = road_half(sk)
        e = np.maximum(0, d - hw)
        cut_all[sl] = np.minimum(cut_all[sl], hk + CUT_T * e - 3.0 * (1 - smoothstep(e / 6.0)) * smoothstep(e / 1.5) * 0)
        fill_all[sl] = np.maximum(fill_all[sl], np.where(e < 40, hk - FILL_T * e, -np.inf))
        on_k = 1 - smoothstep((d - hw) / 1.5)
        road_top[sl] = np.where(on_k > on_road[sl], hk, road_top[sl])
        on_road[sl] = np.maximum(on_road[sl], on_k)
    off = 1 - cwg
    Hn = np.where(np.isfinite(fill_all), np.maximum(Hg, fill_all * off + Hg * cwg), Hg)
    Hn = np.where(np.isfinite(cut_all), np.minimum(Hn, np.where(cwg > 0.5, Hn, cut_all)), Hn)
    Hn = Hn + (np.where(np.isfinite(road_top), road_top, Hn) - Hn) * on_road * off
    # the forecourt: flat and open, its edges eased over 6 m into the ground round it (no raw cut beside the gate)
    fu = (gxg - gate[0]) * fd[0] + (gzg - gate[1]) * fd[1]; fo = (gxg - gate[0]) * out_dir[0] + (gzg - gate[1]) * out_dir[1]
    ex = np.maximum(np.abs(fu) - FORECOURT[0] / 2, 0) + np.maximum(np.maximum(-fo, fo - FORECOURT[1]), 0)
    fore_w = 1 - smoothstep(ex / 1.0)
    rim_w = (1 - smoothstep((ex - 1.0) / 10.0)) * (1 - fore_w)
    Hn = Hn + (CITY - Hn) * fore_w * off
    Hn = Hn + (np.minimum(Hn, CITY + ex * CUT_T) - Hn) * rim_w * off          # (uphill: the mountain rises from it)
    fill_w = 1 - smoothstep((ex - 140.0) / 40.0)                             # (its fill slopes all the way down)
    Hn = Hn + (np.maximum(Hn, CITY - ex * FILL_T) - Hn) * fill_w * off * (1 - fore_w)   # (downhill: on a fill)
    return Hn, np.maximum(on_road, fore_w) * off


H, road_paint = road_apply(H, GX.astype(np.float64), GZ.astype(np.float64), cw)
json.dump({"points": np.round(road, 2).tolist(), "heights": np.round(heights, 2).tolist(),
           "halfs": np.round([road_half(v) for v in dense_s], 2).tolist(),
           "half": [ROAD_W[0] / 2, ROAD_W[1] / 2], "forecourt": [np.round(c, 2).tolist() for c in corners]},
          open(os.path.join(HERE, "out", "road.json"), "w"))
slab_placeholder = None

# ======================= the stone pieces and the stairs (blockout.py): the terrain keeps below them =======================
# A piece is the city's ground off the footprint, built of stone with its own underside (blockout.py). Where a piece is
# partly on the mountain it reaches back over the city's ground there; under it the rock keeps 1.5 m below its top.
# Where a basin hangs on the city's wall far below the city, the rock under it keeps below its pool. The weight is a
# smooth one (NO HARD STEPS), all inside the piece's own outline (its rim faces hide the edge of it).
OUT = os.path.join(HERE, "out")
PIECES = json.load(open(os.path.join(OUT, "pieces.json")))
# Their outlines are exact (the plan's polygons): the terrain's drop at a piece's edge must follow that line, not a
# 2 m raster's staircase. So the pieces are drawn at FINE m, their signed distance taken there, and sampled at the
# terrain's 2 m (here) and 1 m (in the write) as a smooth field
FINE = 0.5
_all = np.vstack([np.array(c["polygon"]) for pc in PIECES["pieces"] for c in pc["cells"]])
fx0, fz0 = _all.min(0) - 40; fx1, fz1 = _all.max(0) + 40
fnx, fnz = int((fx1 - fx0) / FINE) + 1, int((fz1 - fz0) / FINE) + 1
fpoly = lambda pts: np.array([[(p[0] - fx0) / FINE, (p[1] - fz0) / FINE] for p in pts], np.float64)
f_top = np.full((fnz, fnx), np.inf, np.float32); f_m = np.zeros((fnz, fnx), np.uint8)
for pc in PIECES["pieces"]:
    for c in pc["cells"]:
        m = np.zeros((fnz, fnx), np.uint8)
        cv2.fillPoly(m, [np.round(fpoly(c["polygon"]) * 8).astype(np.int32)], 1, shift=3)
        for hole in c.get("holes", []): cv2.fillPoly(m, [np.round(fpoly(hole) * 8).astype(np.int32)], 0, shift=3)
        f_top = np.where(m > 0, np.minimum(f_top, c["height"]), f_top); f_m |= m
f_sd = (cv2.distanceTransform(1 - f_m, cv2.DIST_L2, 5) - cv2.distanceTransform(f_m, cv2.DIST_L2, 5)) * FINE   # + outside
f_sd = cv2.GaussianBlur(f_sd, (0, 0), 1.0)
fi = ndimage.distance_transform_edt(~np.isfinite(f_top), return_distances=False, return_indices=True)
f_top = ndimage.minimum_filter(f_top[fi[0], fi[1]], size=5)    # (along a step inside a piece, the lower side's)


def piece_fields(xs, zs):
    """Signed distance to the nearest piece (m, + outside) and its top, at world points (grids)."""
    u = (xs - fx0) / FINE; v = (zs - fz0) / FINE
    inb = (u >= 0) & (u <= fnx - 1) & (v >= 0) & (v <= fnz - 1)
    sd = np.full(xs.shape, 1e3); top = np.full(xs.shape, 1e4)
    sd[inb] = ndimage.map_coordinates(f_sd, [v[inb], u[inb]], order=1)
    top[inb] = ndimage.map_coordinates(f_top, [v[inb], u[inb]], order=0)
    return sd, top


def piece_lower(Hg, xs, zs):
    """The terrain kept below the pieces. Where the ground beside a piece is far above it (a basin on the city's
    wall) the rock drops within 1.75 m outside its outline, inside the wall's thickness; where it is at the piece's
    own level (where the castle reaches back over the mountain) it eases down under the piece, 0.3..0.9 m in, so
    no groove shows outside it."""
    sd, top = piece_fields(xs, zs)
    deep = smoothstep((Hg - top - 3) / 2)
    w = (1 - smoothstep((sd - 0.75) / 1.0)) * deep + (1 - smoothstep((sd + 0.9) / 0.6)) * (1 - deep)
    return Hg + (np.minimum(Hg, top - 1.5) - Hg) * w, w


ptop_ext = piece_fields(GX.astype(np.float64), GZ.astype(np.float64))[1]
pmask = (piece_fields(GX.astype(np.float64), GZ.astype(np.float64))[0] < 0).astype(np.uint8)
w_piece = 1 - smoothstep((piece_fields(GX.astype(np.float64), GZ.astype(np.float64))[0] - 0.75) / 1.0)
# the stairs: the rock under a flight keeps 0.5 m below its slope (a stairwell's walls hide the cut's sides)
w_stair = np.zeros((nz, nx)); stair_h = np.full((nz, nx), 1e4)
for st in PIECES["stairs"]:
    ax_, az_ = st["a"]; bx_, bz_ = st["b"]
    vx, vz = bx_ - ax_, bz_ - az_; L2 = vx * vx + vz * vz
    t = ((GX - ax_) * vx + (GZ - az_) * vz) / L2
    across = np.abs((GX - ax_) * vz - (GZ - az_) * vx) / math.sqrt(L2)
    inside_ = (1 - smoothstep((across - st["width"] / 2 + 0.2) / 0.6)) * (1 - smoothstep((np.abs(t - 0.5) * math.sqrt(L2) - math.sqrt(L2) / 2 + 0.2) / 0.6))
    ramp = st["z0"] + (st["z1"] - st["z0"]) * np.clip(t, 0, 1)
    stair_h = np.where(inside_ > w_stair, ramp - 0.5, stair_h); w_stair = np.maximum(w_stair, inside_)
w_lower = np.maximum(w_piece, w_stair)
# the rock carved away under every piece's bowl, to just below its underside (blockout.underside, the same the meshes
# are built with), so the bowls show; never where a piece meets the city's ground at its own level (its lap). Off the
# mountain round a piece's free rim the rock falls away in a natural 55 degree hollow, so each bowl hangs clear
import blockout as BO
from shapely.geometry import LineString as _LS, Polygon as _Poly
from shapely.ops import unary_union as _uu
import shapely as _sh
carve_t = np.full((nz, nx), np.inf); carve_w = np.zeros((nz, nx))
for pc in PIECES["pieces"]:
    U = _uu([_Poly(c["polygon"], c.get("holes", [])).buffer(0) for c in pc["cells"]])
    free = [_LS(l) for l in pc.get("free", []) if len(l) > 1]
    if not free: continue
    lap = U.boundary.difference(_uu(free).buffer(0.3))
    x0_, z0_, x1_, z1_ = U.bounds
    u0, v0 = P(x0_ - 50, z0_ - 50); u1, v1 = P(x1_ + 50, z1_ + 50)
    u0, v0 = max(u0, 0), max(v0, 0); u1, v1 = min(u1, nx - 1), min(v1, nz - 1)
    sx, sz = GX[v0:v1 + 1, u0:u1 + 1].ravel().astype(np.float64), GZ[v0:v1 + 1, u0:u1 + 1].ravel().astype(np.float64)
    ins = _sh.contains_xy(U, sx, sz)
    tgt = np.full(sx.shape, np.inf); wgt = np.zeros(sx.shape)
    if ins.any():
        xy = np.stack([sx[ins], sz[ins]], 1)
        gap_ = 32.0 if pc["kind"] in ("basin", "amph") else 2.0               # (under a hanging basin the rock drops
        tgt[ins] = BO.underside(pc, xy, PIECES["pieces"]) - gap_                #  away: its pier carries it, as painted)
        wl = np.ones(ins.sum()) if lap.is_empty else smoothstep((_sh.distance(_sh.points(xy), lap) - 1.0) / 3.0)
        wgt[ins] = wl
    top_ = max(c["height"] for c in pc["cells"]); lip_ = BO.piece_lip(pc, PIECES["pieces"])
    out_ = ~ins
    sdF_here = sdF[v0:v1 + 1, u0:u1 + 1].ravel()
    if out_.any():
        xy = np.stack([sx[out_], sz[out_]], 1)
        dd = _sh.distance(_sh.points(xy), _uu(free))
        halo_top = (float(tgt[ins].min()) if (ins.any() and pc["kind"] in ("basin", "amph")) else top_ - lip_ - 4.0)
        halo = halo_top + dd * math.tan(math.radians(40))
        tgt[out_] = halo
        wgt[out_] = smoothstep((sdF_here[out_] - 1.0) / 3.0) * (1 - smoothstep((dd - 70.0) / 20.0))
    T_ = tgt.reshape(v1 - v0 + 1, u1 - u0 + 1); W_ = wgt.reshape(v1 - v0 + 1, u1 - u0 + 1)
    cs_ = carve_t[v0:v1 + 1, u0:u1 + 1]; cw_ = carve_w[v0:v1 + 1, u0:u1 + 1]
    better = T_ < cs_
    carve_t[v0:v1 + 1, u0:u1 + 1] = np.where(better & (W_ > 0.01), T_, cs_)
    carve_w[v0:v1 + 1, u0:u1 + 1] = np.where(better & (W_ > 0.01), W_, cw_)
carve_t = np.where(np.isfinite(carve_t), carve_t, 1e4)
# (the hollows round neighbouring bowls merged into one smooth fall of rock: no knife-edge ribs between them)
_ins = np.zeros((nz, nx), bool)
for pc in PIECES["pieces"]:
    for c in pc["cells"]: _m = np.zeros((nz, nx), np.uint8); cv2.fillPoly(_m, [poly(c["polygon"])], 1); _ins |= _m > 0
_t = np.minimum(carve_t, 2000.0)
_sm = -ndimage.grey_dilation(-_t, size=(9, 9))                              # (the lowest within 8 m)
_sm = blur(_sm, 4.0)
carve_t = np.where(_ins | (carve_w < 0.01), carve_t, np.minimum(carve_t, _sm))
print("bowls: the rock carved under %d pieces" % sum(1 for pc in PIECES["pieces"] if pc.get("free")))
slab = (pmask > 0).astype(np.uint8)                                         # (for the map)
print("pieces: %.3f km2 of stone off the mountain; %d stairs" % (pmask.sum() * S * S / 1e6, len(PIECES["stairs"])))

# ======================= keep clear of the railway and the river; fade at the export's edge =======================
protect = {k: np.zeros((nz, nx), np.uint8) for k in KEEP}
rail = next(s for s in json.load(open(os.path.join(ROOT, "world/railway/network_built.json")))["segments"] if s["id"] == "seg34")
cv2.polylines(protect["railway"], [np.array([P(p[0], p[2]) for p in rail["points"]], np.int32)], False, 1, 3)
river = next(r for r in json.load(open(os.path.join(ROOT, "world/water/rivers.json")))["rivers"] if r["id"] == "river_neighagra")
cv2.polylines(protect["river"], [np.array([P(p[0], p[2]) for p in river["points"]], np.int32)], False, 1, max(1, int(river["width"] / S)))
env = np.ones((nz, nx))
for k, (clear, fade) in KEEP.items():
    dk = ndimage.distance_transform_edt(protect[k] == 0) * S
    if k == "railway": dk = dk + 110 * fbm(260, 3, seed=97)                     # (its cutting's edge wanders: no slab)
    env *= smoothstep((dk - clear) / fade)
border = np.minimum.reduce([GX - EXPORT[0], EXPORT[1] - GX, GZ - EXPORT[2], EXPORT[3] - GZ])
env *= smoothstep((border - 20) / 80)
if np.any(city & (env < 0.999)):
    print("WARNING: the city reaches into a faded zone")
E = (H - plain) * env
E = blur(E, 0.8)
# NO NEEDLES: any sample still standing more than 4 m off the median of its neighbours (where a gully crosses a sheer
# cliff at the falls, say) is pulled back to it; never on the city's level ground or under the stone
for _ in range(2):
    Hm = plain + E
    med_ = ndimage.median_filter(Hm, 3)
    bad_ = (np.abs(Hm - med_) > 4.0) & (w_lower < 0.01) & ~district_m & (road_paint < 0.05) & (np.abs(E) > 0.5)
    E = np.where(bad_, med_ - plain, E)
    print("  despiked %d samples" % bad_.sum())
# the districts stay dead level (a weight, eased at their edges: never a mask, see NO HARD STEPS)
w_flat = cw * (1 - smoothstep(sdF / 3)) * smoothstep((env - 0.99) / 0.01) * (1 - w_lower)
E = E + ((Surf - plain) - E) * w_flat
# last of all, the terrain keeps below the stone pieces and the stairs (after every ease, so none of them spreads the
# city's edge back over a basin far below it)
H = plain + E
H = piece_lower(H, GX.astype(np.float64), GZ.astype(np.float64))[0]
H = H + (np.minimum(H, carve_t) - H) * carve_w
H = H + (np.minimum(H, stair_h) - H) * w_stair
E = H - plain
E[np.abs(E) < 0.01] = 0
H = plain + E

# ======================= paint =======================
# Painted at 1 m in the write, from the 1 m heights and smoothly upsampled fields: classed on the 2 m grid and blown up,
# every boundary between two paints (city green against cliff rock) was a 2 m staircase, as teeth in colour.
GRASS, GRASS_LIGHT, CLIFF, CLIFF_DARK, ROCK_FACE, MOUNTAIN, MOUNTAIN_DARK, FOREST, BRIGHT, RIVER_BED = 0, 2, 6, 7, 12, 14, 15, 11, 17, 18
DIRT_TRAIL, GRAVEL = 1, 5
n1 = 0.5 + 0.5 * fbm(40, 3, seed=61)
n2 = 0.5 + 0.5 * fbm(120, 3, seed=62)


def paint(H, plain, E, cw, sdF, carve, n1, n2, step, road=None):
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
    if road is not None:
        rd = road > 0.5
        base[rd] = GRAVEL; over[rd] = DIRT_TRAIL; blend[rd] = 0.25 + 0.3 * n2[rd]
    return base, over, blend


paint_here = (np.abs(E) > 0.5) | (ndimage.distance_transform_edt(~F) * S < 60) | (road_paint > 0.05)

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


shown = H
img, sc = relief(shown)
Pm = lambda x, z: (int((x - X0) / (S * sc)), int((z - Z0) / (S * sc)))
for d in plan["districts"]:
    cv2.polylines(img, [np.array([Pm(p[0], p[1]) for p in d["points"]], np.int32)], True, (255, 255, 255), 1, cv2.LINE_AA)
for g in plan["greens"]:
    cv2.polylines(img, [np.array([Pm(p[0], p[1]) for p in g["points"]], np.int32)], True, (40, 40, 40), 1, cv2.LINE_AA)
cs, _ = cv2.findContours(cv2.resize(slab, (img.shape[1], img.shape[0]), interpolation=cv2.INTER_NEAREST), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
cv2.drawContours(img, cs, -1, (60, 0, 200), 2)
for (x, z, top, *_) in SUMMITS:
    cv2.putText(img, "%d" % top, Pm(x - 20, z), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
cv2.polylines(img, [np.array([Pm(p[0], p[2]) for p in rail["points"]], np.int32)], False, (0, 0, 0), 2, cv2.LINE_AA)
cv2.putText(img, "Canterlot V10 (x1.45): plaza %d m, summit %d m; white: districts, red: stone pieces, grey: footprint; contours 100 m" % (CITY, H.max()),
            (8, img.shape[0] - 10), 0, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
cv2.imwrite(os.path.join(OUT, "mountain_map.png"), img)
np.save(os.path.join(OUT, "mountain_h.npy"), shown.astype(np.float32))
# for blockout.py: the terrain's heights (2 m grid) and the city's levels, to seat the walls and the water on
np.save(os.path.join(OUT, "terrain_h.npy"), H.astype(np.float32))
np.save(os.path.join(OUT, "terrain_level.npy"), L_ext.astype(np.float32))
json.dump({"origin": [X0, Z0], "step": S, "columns": nx, "rows": nz}, open(os.path.join(OUT, "terrain_h.json"), "w"))
print("mountain: plaza %d m, summit %.0f m; heights %.0f..%.0f; footprint %.2f km2" % (CITY, H.max(), H.min(), H.max(), F.sum() * S * S / 1e6))
if os.environ.get("CANTERLOT_DEBUG"):
    np.savez_compressed(os.path.join(OUT, "debug.npz"), H=H, T=T, inside=inside, outside=outside, F=F, slab=slab,
                        city=city, massif=massif, L_ext=L_ext, plain=plain)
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
GX1, GZ1 = np.meshgrid(X0 + np.arange(NX, dtype=np.float64), Z0 + np.arange(NZ, dtype=np.float64))
H1, road_paint1 = road_apply(H1, GX1, GZ1, up(cw.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64))
H1, w_p1 = piece_lower(H1, GX1, GZ1)
ct1 = up(np.minimum(carve_t, 1e4).astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
cw1 = up(carve_w.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
H1 = H1 + (np.minimum(H1, ct1) - H1) * cw1
ch1 |= cw1 > 0.001
st1 = up(stair_h.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
ws1 = up(w_stair.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
H1 = H1 + (np.minimum(H1, st1) - H1) * ws1
ch1 |= (w_p1 > 0.001) | (ws1 > 0.001)
lin = lambda a: up(a.astype(np.float32), cv2.INTER_LINEAR).astype(np.float64)
base1, over1, blend1 = paint(H1, plain1, H1 - plain1, lin(cw), lin(sdF), lin(carve), lin(n1), lin(n2), 1.0, road_paint1)
paint1 = (up(paint_here.astype(np.uint8)) > 0) | (road_paint1 > 0.05)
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

"""Shape the ground for a plan: a flat village, gently rolling countryside, and beds for its water.

usage: python tools/town_planner/elevation.py <plan.json> [<out.json>] [--preview <png>]

The ground inside the plan's edge is made anew (the game's old hills and old river trenches inside it
are gone); over the last 60 m inside the edge it blends into the game's real ground outside.
- The village (the town ground, and 10 m round it) is flat at `base`.
- The countryside rolls: the official map draws higher ground in darker greens (the ridge the railway
  tunnels into, the hills north of Sparkling Lake); those shades set broad, low hills, with a little
  gentle unevenness on top. Nothing is steep.
- Valleys: the ground comes down to `base` along every river and lake, over 30 m.
- Fluttershy's cottage sits on a low mound (`mounds`).
- Buildings outside the village stand on level pads.
- Rivers and lakes are cut in last: one water level for all of them (`water_level`, 0.7 m below the
  village), so every channel and lake can be filled; beds 1.2-1.8 m deep in rivers, up to 3 m in lakes.

Settings live in plan["terrain"] and can be changed there and the script run again. The result is
stored in the plan as a 2 m height grid (for the planner); the build runs this same script at 1 m.
"""
import base64, json, math, sys
import cv2, numpy as np
from scipy import ndimage

args = [a for a in sys.argv[1:] if not a.startswith("--")]
SRC = args[0]
OUT = args[1] if len(args) > 1 else SRC
PREVIEW = sys.argv[sys.argv.index("--preview") + 1] if "--preview" in sys.argv else None
HERE = __file__.replace("\\", "/").rsplit("/", 1)[0]
plan = json.load(open(SRC, encoding="utf-8"))
T = plan.setdefault("terrain", {})
T.setdefault("base", -12.0)
T.setdefault("water_offset", 0.7)
T.setdefault("hill_step", 3.2)          # metres per shade of the map's greens
T.setdefault("roll", 1.6)               # metres of gentle unevenness in the countryside
T.setdefault("blend", 60.0)             # metres over which it meets the game's ground at the edge
T.setdefault("valley", 30.0)            # metres over which the ground comes down to the water
cottage = next((l for l in plan.get("landmarks", []) if l["id"] == "snazzys_fluttershy_cottage_01"), None)
if "mounds" not in T:
    T["mounds"] = [{"x": cottage["x"], "z": cottage["z"], "top": 14.0, "radius": 45.0, "height": 2.5, "name": "Fluttershy's cottage"}] if cottage else []
BASE = float(T["base"]); WATER = BASE - float(T["water_offset"])
T["water_level"] = round(WATER, 2)

# ---- the grid: 1 m over the edge's box ----
edge = plan["edges"][0]["points"]
x0 = math.floor(min(p[0] for p in edge)); x1 = math.ceil(max(p[0] for p in edge))
z0 = math.floor(min(p[1] for p in edge)); z1 = math.ceil(max(p[1] for p in edge))
STEP = 1.0
NX, NZ = int((x1 - x0) / STEP) + 1, int((z1 - z0) / STEP) + 1
xs = x0 + np.arange(NX) * STEP; zs = z0 + np.arange(NZ) * STEP
X, Z = np.meshgrid(xs, zs)


def to_px(points):
    return np.array([[(p[0] - x0) / STEP, (p[1] - z0) / STEP] for p in points], np.float32)


def fill(polys):
    m = np.zeros((NZ, NX), np.uint8)
    for poly in polys:
        cv2.fillPoly(m, [np.round(to_px(poly) * 8).astype(np.int32)], 1, shift=3)
    return m.astype(bool)


def smoothstep(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---- the game's ground (for the edge) ----
gj = json.load(open(HERE + "/data/ground.json"))
real = np.fromfile(HERE + "/data/heights.f32", np.float32).reshape(gj["rows"], gj["columns"])
gx = (X - gj["bounds"][0]) / gj["step"]; gz = (Z - gj["bounds"][2]) / gj["step"]
real_here = ndimage.map_coordinates(real, [gz, gx], order=1, mode="nearest")

# ---- the map's shades of green: higher ground is darker ----
REF = plan["reference"]
img = cv2.imread(HERE + "/data/reference.jpg")
H, W = img.shape[:2]
MPP = REF["width"] / W
rgb = img[:, :, ::-1].astype(np.float32)
SHADES = [((168, 204, 108), 0.0), ((156, 204, 108), 0.0), ((144, 192, 72), 1.0), ((108, 168, 60), 2.0),
          ((108, 156, 60), 2.0), ((96, 132, 60), 3.0), ((96, 96, 144), 4.0)]
dist = np.stack([np.abs(rgb - np.array(c, np.float32)).sum(2) for c, _ in SHADES])
best = dist.argmin(0); known = dist.min(0) < 40
# the town's own colours count as the valley floor
for c in ((136, 180, 147), (231, 203, 155), (222, 217, 122)):
    near = np.abs(rgb - np.array(c, np.float32)).sum(2) < 40
    best[near] = 0; known |= near
level = np.array([v for _, v in SHADES], np.float32)[best]
small = 4
lv = cv2.resize(level * known, (W // small, H // small), interpolation=cv2.INTER_AREA)
kn = cv2.resize(known.astype(np.float32), (W // small, H // small), interpolation=cv2.INTER_AREA)
sig = 12.0 / MPP / small                 # fill the gaps (trees, words) from round about
lv = cv2.GaussianBlur(lv, (0, 0), sig); kn = cv2.GaussianBlur(kn, (0, 0), sig)
level_map = lv / np.maximum(kn, 1e-4)
level_map = cv2.GaussianBlur(level_map, (0, 0), 40.0 / MPP / small)     # broad hills, no steps
mx = ((X - REF["x"]) / MPP + W / 2) / small; mz = ((Z - REF["z"]) / MPP + H / 2) / small
hills = ndimage.map_coordinates(level_map, [mz, mx], order=1, mode="nearest") * float(T["hill_step"])

# gentle unevenness, the same every run
rng = np.random.default_rng(int(T.get("seed", 7)))
roll = np.zeros((NZ, NX), np.float32)
for size, share in ((90.0, 0.7), (40.0, 0.3)):
    noise = ndimage.gaussian_filter(rng.standard_normal((NZ, NX)).astype(np.float32), size / STEP / 2.5)
    roll += share * noise / (noise.std() or 1)
roll *= float(T["roll"])

# ---- the plan's pieces ----
town = fill([g["points"] for g in plan.get("grounds", [])])
lakes = fill([l["points"] for l in plan.get("lakes", [])])
river_mask = np.zeros((NZ, NX), np.uint8)
river_depth = np.zeros((NZ, NX), np.float32)
for r in plan.get("rivers", []):
    w = float(r["width"])
    one = np.zeros((NZ, NX), np.uint8)
    cv2.polylines(one, [np.round(to_px(r["points"]) * 8).astype(np.int32)], False, 1, max(1, int(round(w / STEP))), shift=3)
    river_mask |= one
    # depth across the channel: deepest in the middle
    d_in = ndimage.distance_transform_edt(one) * STEP
    deep = 1.2 + min(0.6, max(0.0, (w - 3) * 0.1))
    river_depth = np.maximum(river_depth, deep * np.clip(d_in / max(0.5, w / 2), 0, 1) ** 0.7 * one)
water = river_mask.astype(bool) | lakes
from_water = ndimage.distance_transform_edt(~water) * STEP
from_town = ndimage.distance_transform_edt(~town) * STEP

# ---- shape it ----
country = smoothstep(10.0, 90.0, from_town)                  # hills grow away from the village
ground = BASE + (hills + roll * smoothstep(20.0, 120.0, from_town)) * country
ground = BASE + (ground - BASE) * smoothstep(0.0, float(T["valley"]), from_water)
for m in T["mounds"]:
    r = np.hypot(X - m["x"], Z - m["z"])
    ground += m["height"] * (1 - smoothstep(m.get("top", 12.0), m["radius"], r))
ground[from_town <= 10] = BASE
# level pads for buildings in the countryside
names = {}
town_js = open(HERE + "/data/town.js", encoding="utf-8").read()
TOWN = json.loads(town_js[town_js.index("{"):town_js.rindex("}") + 1])
scen = {s["id"]: s for s in TOWN["scenery"]}
pads = []
for l in plan.get("landmarks", []):
    s = scen.get(l["id"])
    if not s or l["id"] == "cloudominium_01" or not s.get("footprint"):
        continue
    reach = max(math.dist(p, (s["x"], s["z"])) for p in s["footprint"])
    pads.append((l["x"], l["z"], reach))
for h in plan.get("houses", []):
    d = TOWN["designs"][h["design"]]
    sc = h.get("scale") or d["scale"]
    pads.append((h["x"], h["z"], max(math.hypot(p[0] * sc, p[1] * sc) for p in d["footprint"])))
for x, z, reach in pads:
    r = np.hypot(X - x, Z - z)
    if from_town[min(NZ - 1, max(0, int((z - z0) / STEP))), min(NX - 1, max(0, int((x - x0) / STEP)))] <= 10:
        continue
    core = r <= reach + 2
    if not core.any():
        continue
    level_at = float(np.median(ground[core]))
    t = 1 - smoothstep(reach + 2, reach + 16, r)
    ground = ground * (1 - t) + level_at * t
# nothing steeper than `max_slope`: hilltops are shaved (only ever lowered) until no slope is steeper
T.setdefault("max_slope", 10.0)
rise = math.tan(math.radians(float(T["max_slope"]))) * STEP
ground = ground.astype(np.float32)
for _ in range(400):
    before = ground.copy()
    for dz, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        n = np.roll(np.roll(ground, dz, 0), dx, 1)
        lim = n + rise * math.hypot(dz, dx)
        if dz == 1: lim[0, :] = np.inf
        if dz == -1: lim[-1, :] = np.inf
        if dx == 1: lim[:, 0] = np.inf
        if dx == -1: lim[:, -1] = np.inf
        ground = np.minimum(ground, lim)
    if np.abs(before - ground).max() < 0.01:
        break
# the banks never drop below the water plus half a metre, then the water is cut in
ground = np.maximum(ground, WATER + 0.5)
lake_deep = np.minimum(3.0, 0.9 + ndimage.distance_transform_edt(lakes) * STEP * 0.12) * lakes
bed = WATER - np.maximum(river_depth, lake_deep)
ground = np.where(water, np.minimum(ground, bed), ground)
# meet the game's ground at the edge
inner = np.minimum.reduce([X - x0, x1 - X, Z - z0, z1 - Z])
t = smoothstep(0.0, float(T["blend"]), inner)
ground = real_here * (1 - t) + ground * t
# where the game's ground outside is lower than the water, the banks are held up to the edge so the
# rivers stay in their channels all the way out
hold = (from_water <= float(T["valley"])) & ~water
ground = np.where(hold, np.maximum(ground, WATER + 0.5 * (1 - smoothstep(4.0, float(T["valley"]), from_water)) + 0.0), ground)
ground = np.where(water, np.minimum(np.maximum(ground, bed), WATER - 0.3), ground)

# ---- checks ----
gy, gx2 = np.gradient(ground, STEP)
slope = np.degrees(np.arctan(np.hypot(gx2, gy)))
dry = ~ndimage.binary_dilation(water, iterations=4) & (inner > float(T["blend"]))
print(f"ground {ground.min():.1f} .. {ground.max():.1f} m; village {BASE} m; water level {WATER} m")
print(f"slope on dry land inside the blend: median {np.median(slope[dry]):.1f} deg, 99% under {np.percentile(slope[dry], 99):.1f}, steepest {slope[dry].max():.1f}")
sy, sx = np.unravel_index(np.argmax(np.where(dry, slope, 0)), slope.shape)
print(f"countryside heights inside the blend: {ground[dry].min() - BASE:.1f} .. {ground[dry].max() - BASE:.1f} m above the village")
print(f"steepest dry spot at x {xs[sx]:.0f}, z {zs[sy]:.0f}")
print(f"water cells {int(water.sum())} m2; all beds below the water: {bool((ground[water] < WATER - 0.2).all())}")
banks = ndimage.binary_dilation(water, iterations=2) & ~water
print(f"banks above the water: lowest {ground[banks].min() - WATER:.2f} m")
if cottage:
    i, j = int((cottage["z"] - z0) / STEP), int((cottage["x"] - x0) / STEP)
    print(f"Fluttershy's cottage stands {ground[i, j] - BASE:.1f} m above the village")

# ---- store a 2 m copy in the plan ----
k = int(round(2.0 / STEP))
g2 = ground[::k, ::k]
low, high = float(g2.min()), float(g2.max())
q = np.round((g2 - low) / ((high - low) or 1) * 65535).astype("<u2")
T.update({"origin": [float(x0), float(z0)], "step": 2.0, "columns": int(g2.shape[1]), "rows": int(g2.shape[0]),
          "low": round(low, 3), "high": round(high, 3), "heights": base64.b64encode(q.tobytes()).decode()})
plan["edges"][0]["height"] = BASE
json.dump(plan, open(OUT, "w", encoding="utf-8"), separators=(",", ":"))

if PREVIEW:
    shade = cv2.normalize(ground, None, 0, 1, cv2.NORM_MINMAX)
    light = np.clip(0.6 + (-gx2 - gy) * 0.35, 0, 1.4)
    col = np.dstack([0.35 + 0.4 * shade, 0.55 + 0.35 * shade, 0.3 + 0.2 * shade]) * light[..., None]
    col[water] = (0.25, 0.45, 0.8)
    col[town & ~water] *= (0.85, 1.0, 0.95)
    lines = (np.floor((ground - BASE) / 1.0) != np.floor((np.roll(ground, 1, 0) - BASE) / 1.0)) & ~water
    col[lines] *= 0.75
    cv2.imwrite(PREVIEW, cv2.resize((np.clip(col, 0, 1)[..., ::-1] * 255).astype(np.uint8), None, fx=0.75, fy=0.75, interpolation=cv2.INTER_AREA))

"""Build step 6 (planning half): trees, vegetation, garden dressing, street furniture, the farm.

usage: python tools/town_planner/build/plan_props.py <project> <plan.json>
(after apply_ground.py and plan_scenery.py; apply_props.gd then rebuilds the town's tree and outdoor
prop scenes from build/out/props.json)

- Vegetation (world/biomes/authored, new tiles for the four regions under the plan; bundle.json and
  index.json point at them): the plan's woods as forest (scattered to dense: thicker the thicker the
  woods), the Everfree as the game's Everfree, the rest of the country as meadow; no vegetation on the town
  ground, roads, railway, water, fields, farmyards, the orchard, or within 4 m of a building.
- Town trees (town_trees.scn): on the plan's lawns and round the edge of the town, clear of streets.
- Street furniture (outdoor_props.scn): lamps along the edges of the streets front doors face, benches
  round the fountain and the plaza, by lawns and lakes; picnic tables by Marigold Lake; flowerbeds by
  real homes' doors; daisies on lawns.
- Gardens (world/props/ponyville_kit/placements.json, the kit's own rows): beside about a third of the
  houses, cypress shrubs at front corners, flower clumps and grass tufts along the sides, a rose bed and a
  mailbox at real homes; nothing in front of a door, in a street, in the water or in another building.
- Sweet Apple Acres (world/props/ponyville/farm_layout.json): fences round the farmyard, open where a
  road comes in; the orchard rows inside the plan's orchard.
"""
import hashlib, json, math, os, re, sys
import cv2, numpy as np
from scipy import ndimage

ROOT, PLAN = sys.argv[1], sys.argv[2]
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
TAG = "ponyville_overhaul_20261114"
plan = json.load(open(PLAN, encoding="utf-8"))
tj = open(os.path.join(HERE, "..", "data", "town.js"), encoding="utf-8").read()
TOWN = json.loads(tj[tj.index("{"):tj.rindex("}") + 1])
DESIGNS = TOWN["designs"]
scen = {e["id"]: e for e in json.load(open(os.path.join(ROOT, "world/props/ponyville/rnl_scenery.json"), encoding="utf-8"))["entries"]}
MODEL = {"a": (-.472, .472, -.5, .504), "b": (-.354, .354, -.438, .438), "c": (-.5, .5, -.417, .417), "d": (-.691, .691, -.703, .964),
         "e": (-.5, .5, -.286, .478), "f": (-.5, .5, -.335, .45), "g": (-.431, .431, -.5, .541), "h": (-.481, .481, -.5, .5)}
grid = json.load(open(os.path.join(OUT, "grid.json")))
NX, NZ = grid["columns"], grid["rows"]; X0, Z0 = int(grid["origin"][0]), int(grid["origin"][1])
ground = np.fromfile(os.path.join(OUT, "ground.f32"), "<f4").reshape(NZ, NX)
water = np.fromfile(os.path.join(OUT, "water.u8"), np.uint8).reshape(NZ, NX).astype(bool)


def g(x, z):
    return float(ground[min(NZ - 1, max(0, round(z) - Z0)), min(NX - 1, max(0, round(x) - X0))])


def turn(pts, y):
    c, s = math.cos(y), math.sin(y)
    return [[p[0] * c + p[1] * s, -p[0] * s + p[1] * c] for p in pts]


def px(points, res):
    return np.round((np.array(points, np.float64) - [X0, Z0]) / res * 8).astype(np.int32)


# ---- 1 m masks of the plan ----
def fill(polys):
    m = np.zeros((NZ, NX), np.uint8)
    for p in polys:
        if len(p) >= 3:
            cv2.fillPoly(m, [px(p, 1.0)], 1, shift=3)
    return m.astype(bool)


def lines(items, width_of):
    m = np.zeros((NZ, NX), np.uint8)
    for it in items:
        cv2.polylines(m, [px(it["points"], 1.0)], False, 1, max(1, int(round(width_of(it)))), shift=3)
    return m.astype(bool)


def house_rect(h, model=True):
    d = DESIGNS[h["design"]]; k = h.get("scale") or d["scale"]
    if model and h["design"] in MODEL:
        x0, x1, z0, z1 = MODEL[h["design"]]
        pts = [[x0 * k, z0 * k], [x1 * k, z0 * k], [x1 * k, z1 * k], [x0 * k, z1 * k]]
    else:
        pts = [[p[0] * k, p[1] * k] for p in d["footprint"]]
    return [[h["x"] + p[0], h["z"] + p[1]] for p in turn(pts, h["yaw"])]


def landmark_shape(i, entry):
    fp = entry.get("footprint") or []
    return fp if len(fp) >= 3 else None


town = fill([gr["points"] for gr in plan["grounds"]])
lawns = fill([gr["points"] for gr in plan.get("greens", [])])
buildings = fill([house_rect(h) for h in plan["houses"]] + [s for s in (landmark_shape(i, e) for i, e in scen.items()) if s])
roads = lines([r for r in plan["roads"] if r.get("type") == "dirt"], lambda r: r["width"] + 2) | lines([r for r in plan.get("railways", []) if not r.get("outside")], lambda r: 7.0)
fields = {}
for f in plan.get("fields", []):
    fields.setdefault(f["crop"], []).append(f["points"])
crops = fill(fields.get("carrots", []) + fields.get("vegetable rows", []) + fields.get("wheat", []) + fields.get("farmyard", []))
orchard = fill(fields.get("apple orchard", []))
meadow = fill(fields.get("flower meadow", []))
walls = fill([house_rect(h, model=False) for h in plan["houses"]] + [s for s in (landmark_shape(i, e) for i, e in scen.items()) if s])
near_building = ndimage.binary_dilation(buildings, iterations=4)
near_water = ndimage.binary_dilation(water, iterations=3)

# ---- 1. vegetation: the biome tiles ----
CELL, SIZE, REG = 4, 256, 1024
level = np.zeros((NZ, NX), np.int8)        # 0 meadow, 1..4 woods scattered..dense, 5 Everfree
for k, name in enumerate(("scattered", "sparse", "medium", "dense", "forest"), 1):
    level[fill([w["points"] for w in plan.get("woods", []) if w["density"] == name])] = k
bare = town | roads | water | near_water | crops | orchard | near_building
FOREST, EVERFREE, MEADOW = 2, 3, 1
bundle_path = os.path.join(ROOT, "world/biomes/authored/bundle.json")
bundle = json.load(open(bundle_path, encoding="utf-8"))
index_path = os.path.join(ROOT, "world/biomes/authored/index.json")
index = json.load(open(index_path, encoding="utf-8")) if os.path.exists(index_path) else None
written = []
for lz in range(math.floor(Z0 / REG), math.floor((Z0 + NZ - 1) / REG) + 1):
    for lx in range(math.floor(X0 / REG), math.floor((X0 + NX - 1) / REG) + 1):
        key = f"{lx}_{lz}"
        old = bundle["biomes"]["tiles"].get(key)
        if old and TAG in old:
            raise SystemExit(f"biome tile {key} already holds {old}: restore bundle.json from git first")
        folder_old = os.path.join(ROOT, "world/biomes/authored", old) if old else None
        def read(name, channels):
            if folder_old and os.path.exists(os.path.join(folder_old, name)):
                im = cv2.imread(os.path.join(folder_old, name), cv2.IMREAD_UNCHANGED)
                return im if im is not None else None
            return None
        w = [read(f"weights{i}.png", 4) for i in range(4)]
        w = [x if x is not None else np.zeros((SIZE, SIZE, 4), np.uint8) for x in w]
        dens = read("density.png", 1); dens = dens if dens is not None else np.full((SIZE, SIZE), 255, np.uint8)
        boost = read("density_boost.png", 1); boost = boost if boost is not None else np.zeros((SIZE, SIZE), np.uint8)
        veg = read("vegetation.png", 1); veg = veg if veg is not None else np.zeros((SIZE, SIZE), np.uint8)
        cov = read("coverage.png", 1); cov = cov if cov is not None else np.zeros((SIZE, SIZE), np.uint8)
        touched = 0
        for cz in range(SIZE):
            wz = lz * REG + cz * CELL
            if wz < Z0 or wz + CELL > Z0 + NZ: continue
            for cx in range(SIZE):
                wx = lx * REG + cx * CELL
                if wx < X0 or wx + CELL > X0 + NX: continue
                r0, c0 = wz - Z0, wx - X0
                blk_bare = bare[r0:r0 + CELL, c0:c0 + CELL].mean()
                lv = int(np.bincount(level[r0:r0 + CELL, c0:c0 + CELL].ravel() + 0, minlength=6).argmax())
                weights = [0] * 13
                if lv == 5:
                    weights[EVERFREE] = 255; vb = EVERFREE; d = 8.0
                elif lv >= 1:
                    share = (0.35, 0.65, 1.0, 1.0)[lv - 1]
                    weights[FOREST] = int(round(255 * share)); weights[MEADOW] = 255 - weights[FOREST]
                    vb = FOREST; d = (1.0, 2.0, 3.5, 5.5)[lv - 1]
                else:
                    weights[MEADOW] = 255; vb = -1
                    d = 1.6 if meadow[r0:r0 + CELL, c0:c0 + CELL].mean() > 0.5 else 1.0
                d *= (1.0 - blk_bare) if blk_bare < 0.5 else 0.0
                # cv2 images are BGRA: weights i*4+j sit in channel order R,G,B,A -> index 2,1,0,3
                for i in range(4):
                    for j, ch in enumerate((2, 1, 0, 3)):
                        k = i * 4 + j
                        w[i][cz, cx, ch] = weights[k] if k < 13 else 0
                dens[cz, cx] = int(round(min(d, 1.0) * 255))
                boost[cz, cx] = int(round(max(0.0, d - 1.0) / 7.0 * 255))
                veg[cz, cx] = vb + 1 if vb >= 0 else 0
                cov[cz, cx] = 255
                touched += 1
        rel = f"{key}/{TAG}"
        folder = os.path.join(ROOT, "world/biomes/authored", rel)
        os.makedirs(folder, exist_ok=True)
        for i in range(4):
            cv2.imwrite(os.path.join(folder, f"weights{i}.png"), w[i])
        for name, im in (("density.png", dens), ("density_boost.png", boost), ("vegetation.png", veg), ("coverage.png", cov)):
            cv2.imwrite(os.path.join(folder, name), im)
        json.dump({"bounds": [0, 0, SIZE, SIZE], "note": "Ponyville overhaul vegetation (tools/town_planner/build/plan_props.py)"},
                  open(os.path.join(folder, "meta.json"), "w"), indent=2)
        bundle["biomes"]["tiles"][key] = rel
        if index is not None and "tiles" in index:
            index["tiles"][key] = rel
        written.append((key, touched))
json.dump(bundle, open(bundle_path, "w", encoding="utf-8"), indent=2)
if index is not None:
    json.dump(index, open(index_path, "w", encoding="utf-8"), indent=2)

# ---- spacing helper: a set of spots, nothing closer than `gap` ----
taken = []


def free(x, z, gap, mask_ok=None):
    r, c = round(z) - Z0, round(x) - X0
    if not (0 <= r < NZ and 0 <= c < NX):
        return False
    if mask_ok is not None and not mask_ok[r, c]:
        return False
    return all(math.dist((x, z), (tx, tz)) >= max(gap, tg) for tx, tz, tg in taken)


def take(x, z, gap):
    taken.append((x, z, gap))


rng = np.random.default_rng(1114)
# clearance from buildings, in metres (1 m grid)
from_building = ndimage.distance_transform_edt(~buildings)
from_road = ndimage.distance_transform_edt(~roads)
from_water = ndimage.distance_transform_edt(~water)
from_town_edge = ndimage.distance_transform_edt(town)
# how wide the open ground is round here: twice the farthest any spot within 5 m is from a building or water
street_room = ndimage.maximum_filter(ndimage.distance_transform_edt(~(buildings | water)), size=11) * 2

# ---- 2. town trees ----
trees = []
lawn_spots = np.argwhere(lawns & (from_building > 4) & (from_water > 4) & (ndimage.distance_transform_edt(lawns) > 2.5))
rng.shuffle(lawn_spots)
for r, c in lawn_spots:
    x, z = c + X0 + 0.5, r + Z0 + 0.5
    if free(x, z, 9.0):
        take(x, z, 9.0); trees.append((x, z))
edge_spots = np.argwhere(town & (from_town_edge < 7) & (from_building > 6) & (from_road > 3) & (from_water > 5) & ~lawns)
rng.shuffle(edge_spots)
for r, c in edge_spots[:4000]:
    x, z = c + X0 + 0.5, r + Z0 + 0.5
    if free(x, z, 16.0):
        take(x, z, 16.0); trees.append((x, z))
props = {"trees": [{"x": round(x, 2), "z": round(z, 2), "y": round(g(x, z), 3), "yaw": round(float(rng.uniform(0, 6.283)), 3)} for x, z in trees],
         "outdoor": []}


def put(kind, x, z, yaw, gap=1.5):
    props["outdoor"].append({"kind": kind, "x": round(x, 2), "z": round(z, 2), "y": round(g(x, z), 3), "yaw": round(yaw, 4)})
    take(x, z, gap)


# ---- 3. street furniture ----
fountain = next(l for l in plan["landmarks"] if l["id"] == "fountain_01")
fr = max(math.dist(p, (scen["fountain_01"]["position"][0], scen["fountain_01"]["position"][2])) for p in scen["fountain_01"]["footprint"])
for k in range(4):
    a = k * math.pi / 2 + 0.4
    x, z = fountain["x"] + math.cos(a) * (fr + 3.2), fountain["z"] + math.sin(a) * (fr + 3.2)
    if from_building[round(z) - Z0, round(x) - X0] > 1.5:
        put("bench", x, z, math.atan2(fountain["x"] - x, fountain["z"] - z), 2.0)
hall = next(h for h in plan["houses"] if h["design"] == "town_hall")
for k in range(6):
    a = rng.uniform(0, 6.283); dist = rng.uniform(14, 22)
    x, z = hall["x"] + math.cos(a) * dist, hall["z"] + math.sin(a) * dist
    r, c = round(z) - Z0, round(x) - X0
    if 0 <= r < NZ and 0 <= c < NX and town[r, c] and from_building[r, c] > 3 and free(x, z, 6.0):
        put("bench", x, z, math.atan2(hall["x"] - x, hall["z"] - z), 6.0)
# lamps: along street edges that front doors face
door_spots = []
for h in plan["houses"]:
    if len(h["design"]) != 1:
        continue
    d = DESIGNS[h["design"]]; k = h.get("scale") or d["scale"]
    front = max(d["door"][1], MODEL[h["design"]][3]) * k + 2.5
    dx, dz = turn([[d["door"][0] * k, front]], h["yaw"])[0]
    door_spots.append((h["x"] + dx, h["z"] + dz))
door_grid = np.zeros((NZ, NX), bool)
for x, z in door_spots:
    r, c = round(z) - Z0, round(x) - X0
    if 0 <= r < NZ and 0 <= c < NX:
        door_grid[r, c] = True
near_doors = ndimage.distance_transform_edt(~door_grid)
lamp_ok = town & (from_building > 1.8) & (from_building < 3.0) & (street_room >= 7) & (near_doors > 2.5) & (near_doors < 12) & (from_water > 3)
lamp_spots = np.argwhere(lamp_ok)
rng.shuffle(lamp_spots)
lamps = 0
for r, c in lamp_spots:
    x, z = c + X0 + 0.5, r + Z0 + 0.5
    if lamps >= 48:
        break
    if free(x, z, 1.5) and all(math.dist((x, z), (p["x"], p["z"])) > 26 for p in props["outdoor"] if p["kind"] == "streetlamp"):
        put("streetlamp", x, z, float(rng.uniform(0, 6.283)), 1.5); lamps += 1
# benches on lawn edges, facing in
for gr in plan.get("greens", []):
    pts = np.array(gr["points"]); cx, cz = pts.mean(0)
    for p in pts[::max(1, len(pts) // 2)][:2]:
        x, z = p[0] + (cx - p[0]) * 0.15, p[1] + (cz - p[1]) * 0.15
        r, c = round(z) - Z0, round(x) - X0
        if 0 <= r < NZ and 0 <= c < NX and from_building[r, c] > 2.5 and from_water[r, c] > 3 and free(x, z, 3.0):
            put("bench", x, z, math.atan2(cx - x, cz - z), 3.0)
# lakeside benches and picnic tables
for lake, kinds in ((1, ["table", "table", "bench", "bench"]), (2, ["bench", "bench"])):
    if lake >= len(plan["lakes"]):
        continue
    pts = np.array(plan["lakes"][lake]["points"]); cx, cz = pts.mean(0)
    placed = 0
    for p in pts[rng.permutation(len(pts))]:
        if placed >= len(kinds):
            break
        out = np.array(p) - [cx, cz]; out /= (np.linalg.norm(out) or 1)
        x, z = p[0] + out[0] * 6, p[1] + out[1] * 6
        r, c = round(z) - Z0, round(x) - X0
        if 0 <= r < NZ and 0 <= c < NX and not water[r, c] and from_water[r, c] > 3 and from_building[r, c] > 4 and from_road[r, c] > 2 and free(x, z, 5.0):
            put(kinds[placed], x, z, math.atan2(cx - x, cz - z), 5.0); placed += 1
# flowerbeds by real homes' doors, daisies on lawns
for h in plan["houses"]:
    if len(h["design"]) != 1 or h.get("filler", True):
        continue
    d = DESIGNS[h["design"]]; k = h.get("scale") or d["scale"]
    for side in (1, -1):
        lx = d["door"][0] * k + side * 1.8
        lz = max(p[1] for p in d["footprint"]) * k + 0.6
        dx, dz = turn([[lx, lz]], h["yaw"])[0]
        x, z = h["x"] + dx, h["z"] + dz
        r, c = round(z) - Z0, round(x) - X0
        if 0 <= r < NZ and 0 <= c < NX and not water[r, c] and free(x, z, 1.2):
            put("flowerbed", x, z, h["yaw"], 1.2); break
daisy_spots = np.argwhere(lawns & (from_building > 2) & (from_water > 3))
rng.shuffle(daisy_spots)
for r, c in daisy_spots[:3000]:
    x, z = c + X0 + 0.5, r + Z0 + 0.5
    if sum(1 for p in props["outdoor"] if p["kind"] == "daisy") >= 60:
        break
    if free(x, z, 5.0):
        put("daisy", x, z, float(rng.uniform(0, 6.283)), 5.0)
json.dump(props, open(os.path.join(OUT, "props.json"), "w"), indent=1)

# ---- 4. gardens: the kit's rows ----
kit_path = os.path.join(ROOT, "world/props/ponyville_kit/placements.json")
kit_raw = open(kit_path, encoding="utf-8").read()
kit = json.loads(kit_raw)
edge_pts = plan["edges"][0]["points"]
BX0, BX1 = min(p[0] for p in edge_pts), max(p[0] for p in edge_pts)
BZ0, BZ1 = min(p[1] for p in edge_pts), max(p[1] for p in edge_pts)
kept = [e for e in kit["entries"] if not (BX0 <= e["x"] <= BX1 and BZ0 <= e["z"] <= BZ1)]
rows = []
RADIUS = {"cypress": 0.5, "rose_bed": 0.6, "daisy_clump": 0.35, "lupin_clump": 0.35, "sunflower_clump": 0.35, "grass_tuft_a": 0.3, "grass_tuft_b": 0.3, "mailbox": 0.3}
BLOCKING = {"cypress": True, "rose_bed": False, "mailbox": True}
garden_houses = 0


def kit_row(kind, x, z, yaw, group):
    r, c = round(z) - Z0, round(x) - X0
    if not (0 <= r < NZ and 0 <= c < NX) or water[r, c] or roads[r, c] or walls[r, c]:
        return False
    if near_doors[r, c] < 1.6:
        return False
    if kind in ("cypress", "rose_bed", "mailbox") and street_room[r, c] < 6.5:
        return False
    rows.append({"blocking": BLOCKING.get(kind, False), "group": group, "id": f"{kind}_ov{len(rows):04d}", "kind": kind,
                 "origin": "base", "radius": RADIUS.get(kind, 0.35), "x": round(x, 3), "y": round(g(x, z), 3), "yaw": round(yaw, 4), "z": round(z, 3)})
    return True


for n, h in enumerate(plan["houses"]):
    if len(h["design"]) != 1:
        continue
    keyh = int(hashlib.md5(f"garden {h['x']:.1f},{h['z']:.1f}".encode()).hexdigest()[:8], 16)
    real = not h.get("filler", True)
    if keyh % 3 and not real:
        continue
    d = DESIGNS[h["design"]]; k = h.get("scale") or d["scale"]
    xs = [p[0] * k for p in d["footprint"]]; zs = [p[1] * k for p in d["footprint"]]
    x0, x1, z0, z1 = min(xs), max(xs), min(zs), max(zs)
    group = f"house:overhaul_{n:03d}"
    hr = np.random.default_rng(keyh)
    local = []
    # cypress at the front corners
    for sx in (x0 - 0.7, x1 + 0.7):
        if hr.random() < 0.7:
            local.append(("cypress", sx, z1 - 0.4))
    # flower clumps and tufts along the sides and back
    for _ in range(int(hr.integers(3, 7))):
        side = int(hr.integers(0, 3))
        if side == 0:
            local.append((str(hr.choice(["daisy_clump", "lupin_clump", "sunflower_clump"])), x0 - 0.6, float(hr.uniform(z0, z1 - 1))))
        elif side == 1:
            local.append((str(hr.choice(["daisy_clump", "lupin_clump", "sunflower_clump"])), x1 + 0.6, float(hr.uniform(z0, z1 - 1))))
        else:
            local.append((str(hr.choice(["grass_tuft_a", "grass_tuft_b"])), float(hr.uniform(x0, x1)), z0 - 0.6))
    if real:
        local.append(("rose_bed", x0 + 0.9, z1 + 0.9))
        local.append(("mailbox", x1 + 0.4, z1 + 2.2))
    placed = 0
    for kind, lx, lz in local:
        dx, dz = turn([[lx, lz]], h["yaw"])[0]
        placed += kit_row(kind, h["x"] + dx, h["z"] + dz, h["yaw"] + float(hr.uniform(-0.3, 0.3)), group)
    garden_houses += 1 if placed else 0
kit["entries"] = kept + rows
kit["overhaul"] = "Ponyville overhaul (tools/town_planner/build/plan_props.py): the old town's rows inside the plan's edge replaced by gardens beside the new houses."
open(kit_path, "w", encoding="utf-8", newline="").write(json.dumps(kit, indent="\t").replace("\n", "\r\n" if "\r\n" in kit_raw else "\n") + ("\r\n" if kit_raw.endswith("\r\n") else "\n" if kit_raw.endswith("\n") else ""))

# ---- 5. Sweet Apple Acres ----
farm_path = os.path.join(ROOT, "world/props/ponyville/farm_layout.json")
farm_raw = open(farm_path, encoding="utf-8").read()
farm = json.loads(farm_raw)
yard = fields.get("farmyard", [None])[0]
orch = fields.get("apple orchard", [None])[0]
runs = []
if yard:
    ring = yard + [yard[0]]
    # fence posts every 2.4 m round the yard, 2 m out; open where a road comes in
    pts = []
    for i in range(len(ring) - 1):
        a, b = np.array(ring[i]), np.array(ring[i + 1]); L = np.linalg.norm(b - a)
        for t in np.arange(0, L, 2.4):
            pts.append(a + (b - a) * t / (L or 1))
    cx, cz = np.mean(yard, axis=0)
    run = []
    for p in pts:
        out = p - [cx, cz]; out /= (np.linalg.norm(out) or 1)
        q = p + out * 2.0
        r, c = int(round(q[1])) - Z0, int(round(q[0])) - X0
        open_here = not (0 <= r < NZ and 0 <= c < NX) or from_road[r, c] < 3.5 or water[r, c] or buildings[r, c]
        if open_here:
            if len(run) >= 2:
                runs.append(run)
            run = []
        else:
            run.append([round(float(q[0]), 1), round(float(q[1]), 1)])
    if len(run) >= 2:
        runs.append(run)
    farm["fences"] = [{"points": r} for r in runs]
if orch:
    # the orchard's rows within 30 m of the farmyard (the plan's orchard ring is wider than the farm needs)
    near_yard = fill([orch]) & ndimage.binary_dilation(fill([yard]), iterations=30) & ~ndimage.binary_dilation(fill([yard]), iterations=4) & ~roads & ~water
    contours, _ = cv2.findContours(near_yard.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    big = max(contours, key=cv2.contourArea)
    orch = [[float(p[0][0] + X0), float(p[0][1] + Z0)] for p in cv2.approxPolyDP(big, 2.0, True)]
    o = np.array(orch)
    farm["orchard"]["x"] = [round(float(o[:, 0].min()), 1), round(float(o[:, 0].max()), 1)]
    farm["orchard"]["z"] = [round(float(o[:, 1].min()), 1), round(float(o[:, 1].max()), 1)]
    farm["orchard"]["inside"] = [[round(float(p[0]), 1), round(float(p[1]), 1)] for p in orch]
farm["_why"] = ("Sweet Apple Acres dressing, moved for the Ponyville overhaul (tools/town_planner/build/plan_props.py): fences round the "
                "planned farmyard, open where roads come in; the orchard rows inside the planned orchard (`inside`). World XZ metres; heights "
                "come from the ground at runtime.")
open(farm_path, "w", encoding="utf-8", newline="").write(json.dumps(farm, indent="\t").replace("\n", "\r\n" if "\r\n" in farm_raw else "\n") + ("\r\n" if farm_raw.endswith("\r\n") else "\n" if farm_raw.endswith("\n") else ""))

from collections import Counter
print("vegetation tiles:", ", ".join(f"{k} ({n} cells)" for k, n in written))
print(f"town trees: {len(props['trees'])}; street furniture: {dict(Counter(p['kind'] for p in props['outdoor']))}")
print(f"gardens: {len(rows)} kit rows beside {garden_houses} houses ({dict(Counter(r['kind'] for r in rows))}); old kit rows kept outside: {len(kept)}")
print(f"Sweet Apple Acres: {len(runs)} fence runs, orchard {farm['orchard']['x']} x {farm['orchard']['z']}")

"""The plan changes of the third play test (2026-11-16), made to HorseBucker's V9 (his edit of V8): writes V10.

usage: python tools/town_planner/playtest_fixes2.py <planV9.json> <planV10.json> [<planV8.json>]
(then build_all.py on the result)

- Town Hall: flat on the square again, no plinth (its cobble foundation and the stone ramp before its steps stay
  under the ground; hall_interior.gd puts the spot a pony goes in from on the ground).
- Golden Oak Library: further back from the street, about (-17, -268), its door looking at the bend where Library
  Street meets Station Road, a short dirt path from the door to it; the balloon moves out of its way.
- The fountain's four lamps: spread along the edges of the Town Square instead of standing round the fountain.
- The bush by Lake Street: onto grass, off every street; the plant pot in the middle of the square is left out.
- The town's well: at (74, -228) (plan key "wells"; plan_props.py keeps trees and gardens off it).
- The bush clump on the slope behind Fluttershy's cottage is left out (plan_scenery.py DROP): no level ground for it.
- The three footbridges' ends are grown to 3 m past their banks again where his edit moved them; the paths he
  redrew to them are kept as drawn.
- Fourth round (same day): the library's path is narrow and runs from its ramp's foot straight to the street; the
  station gets a dirt path from its steps to West Row, its bench square to its wall; neither gets a strip of town
  ground to its door (`no_door_path`).
- The bunting lines are not in V9 (deleted in the planner); nothing asked for the bunting to go, so they are
  carried over from V8 when that plan is given.
"""
import json, math, sys
import plan_geometry as G

SRC, OUT = sys.argv[1], sys.argv[2]
plan = json.load(open(SRC, encoding="utf-8"))
L = {l["id"]: l for l in plan["landmarks"]}


def put(i, x, z, yaw):
    if i in L:
        L[i].update(x=round(x, 2), z=round(z, 2), yaw=round(yaw, 4))
    else:
        L[i] = {"id": i, "x": round(x, 2), "z": round(z, 2), "yaw": round(yaw, 4)}
        plan["landmarks"].append(L[i])


def local(l, x, z):
    p = G.turn([[x, z]], l["yaw"])[0]
    return l["x"] + p[0], l["z"] + p[1]


def road(name):
    return next((r for r in plan["roads"] if r.get("name") == name), None)


STREETS = [r for r in plan["roads"] if r.get("type", "town") == "town" and len(r["points"]) > 1]
DIRT = [r for r in plan["roads"] if r.get("type") == "dirt" and len(r["points"]) > 1]
hall = next(h for h in plan["houses"] if h["design"] == "town_hall")


def door_lines():
    """The way in to every house: from its door 6 m straight out."""
    out = []
    for h in plan["houses"]:
        if len(h["design"]) != 1:
            continue
        d = G.TOWN["designs"][h["design"]]; k = G.house_scale(h)
        a, b = G.turn([[d["door"][0] * k, d["door"][1] * k], [d["door"][0] * k, d["door"][1] * k + 7.0]], h["yaw"])
        out.append(([h["x"] + a[0], h["z"] + a[1]], [h["x"] + b[0], h["z"] + b[1]]))
    return out


WAYS = door_lines()


def street_edge(p):
    """Metres outside the sage of the nearest street (negative: in it); a square counts as street."""
    d = min(G.line_dist(p, r["points"]) - r["width"] / 2 - 0.5 for r in STREETS)
    for g in plan["grounds"]:
        ring = g["points"] + g["points"][:1]
        d = min(d, -G.line_dist(p, ring) if G.inside(g["points"], p) else G.line_dist(p, ring))
    return d


def clear_of_things(p, own=(), walls=2.0, piece=None):
    """Off buildings, landmarks, doors' ways, dirt roads and water (`piece`: the landmark that is to stand there)."""
    box = [[p[0] - 0.4, p[1] - 0.4], [p[0] + 0.4, p[1] - 0.4], [p[0] + 0.4, p[1] + 0.4], [p[0] - 0.4, p[1] + 0.4]]
    if piece:
        box = G.shape({"id": piece, "x": p[0], "z": p[1], "yaw": L[piece]["yaw"]})
    for o in plan["houses"] + plan["landmarks"]:
        if o.get("id") in own or math.dist((o["x"], o["z"]), p) > 45:
            continue
        if G.gap(box, G.shape(o)) < walls:
            return False
    if any(G.seg_point(p, a, b)[0] < 2.6 for a, b in WAYS):
        return False
    if any(G.line_dist(p, r["points"]) - r["width"] / 2 < 1.5 for r in DIRT):
        return False
    return G.wet(plan, box, 2.5) == 0.0


def onto_grass(i, reach=30.0):
    """The nearest spot to where a piece stands that is on grass: 1.2 to 3 m off the streets and squares."""
    x0, z0 = L[i]["x"], L[i]["z"]
    best = None
    for r in [k * 0.75 for k in range(1, int(reach / 0.75))]:
        for k in range(max(8, int(r * 4))):
            a = k / max(8, int(r * 4)) * 2 * math.pi
            p = (x0 + math.sin(a) * r, z0 + math.cos(a) * r)
            if 1.2 <= min(street_edge(q) for q in G.probes(G.shape({"id": i, "x": p[0], "z": p[1], "yaw": L[i]["yaw"]}))) <= 3.5 and clear_of_things(p, own=(i,), walls=1.2, piece=i):
                best = p; break
        if best:
            break
    if best:
        put(i, best[0], best[1], L[i]["yaw"])
    return best


# ---- Town Hall: no plinth ----
plan["terrain"]["plinths"] = []

# ---- Golden Oak ----
LIB = (-15.5, -267.0)
bend = road("Library Street")["points"][-1]                          # where Library Street meets Station Road
put("goldenoaklibrary_01", LIB[0], LIB[1], math.atan2(bend[0] - LIB[0], bend[1] - LIB[1]))
lib = L["goldenoaklibrary_01"]
# its path (fourth round): from the foot of the stone ramp before its door straight out to the street, no wider
# than the ramp. The ramp's foot is the spot the game calls GOLDEN_OAK (plan_code_spots.py: (-24.5, -259.2) by the
# old tree), 2.5 m right of where the first path began.
_s = G.SCEN["goldenoaklibrary_01"]
_d = G.turn([[-24.5 - _s["x"], -259.2 - _s["z"]]], lib["yaw"] - _s["yaw"])[0]
door = (lib["x"] + _d[0], lib["z"] + _d[1])
out = (math.sin(lib["yaw"]), math.cos(lib["yaw"]))
street = road("Library Street")["points"] + road("Station Road")["points"]
join = None
for k in range(1, 60):                                                    # straight out of the door until the street
    q = (door[0] + out[0] * k * 0.5, door[1] + out[1] * k * 0.5)
    if min(G.line_dist(q, r["points"]) - r["width"] / 2 for r in STREETS) < -0.8:
        join = q; break
plan["roads"] = [r for r in plan["roads"] if r.get("name") != "Library Path"]
plan["roads"].append({"name": "Library Path", "type": "dirt", "width": 1.6, "narrow": True,
                      "points": [[round(door[0] + out[0] * 0.3, 2), round(door[1] + out[1] * 0.3, 2)], [round(join[0], 2), round(join[1], 2)]]})
# (no strip of town ground from the street to its door: apply_paint.py lays one to a landmark's door otherwise)
plan["no_door_path"] = ["goldenoaklibrary_01", "trainstation_01"]

# ---- the station (fourth round): a dirt path from its steps to West Row, its bench square to its wall ----
# The model's steps are at the north end of its town side (probe_low.gd: its own x 8..11, z 4..6.5).
station = L["trainstation_01"]
steps = local(station, 9.5, 6.9)
west_row = road("West Row")["points"]
_, wr = min((G.seg_point(steps, west_row[i], west_row[i + 1]) for i in range(len(west_row) - 1)), key=lambda t_: t_[0])
plan["roads"] = [r for r in plan["roads"] if r.get("name") != "Station Steps Path"]
plan["roads"].append({"name": "Station Steps Path", "type": "dirt", "width": 2.0, "narrow": True,
                      "points": [[round(steps[0], 2), round(steps[1], 2)], [round(wr[0], 2), round(wr[1], 2)]]})
# the bench against the middle of the wall beside the steps, its seat to the town (the seat faces the model's +x);
# a lamp at each end of that wall
put("lyrasbench_01", *local(station, -0.1, 7.1), station["yaw"] - math.pi / 2)
put("lamppost_01", *local(station, 6.4, 6.9), 0.0)
put("lamppost_02", *local(station, -6.6, 6.9), 0.0)
print("station steps at", [round(v, 1) for v in steps], "path to West Row at", [round(v, 1) for v in wr])

DIRT = [r for r in plan["roads"] if r.get("type") == "dirt" and len(r["points"]) > 1]
put("airballoon_01", -29.0, -249.5, L["airballoon_01"]["yaw"])       # on the lawn the tree left, west of the new path
put("picnictable_04", 2.0, -262.0, 0.9)

# ---- the fountain's lamps: along the Town Square's edges ----
square = next(g for g in plan["grounds"] if G.inside(g["points"], (L["fountain_01"]["x"], L["fountain_01"]["z"])))["points"]
ring = square + square[:1]
cand = []
hall_shape = G.shape(hall)
xs = [p[0] for p in square]; zs = [p[1] for p in square]
for xi in range(int(min(xs)), int(max(xs)) + 1, 2):
    for zi in range(int(min(zs)), int(max(zs)) + 1, 2):
        p = (float(xi), float(zi))
        if not G.inside(square, p) or G.line_dist(p, ring) < 3.0:
            continue
        if min(G.line_dist(p, r["points"]) - r["width"] / 2 for r in STREETS) < 2.0:   # not in the line of a street that comes in
            continue
        box = [[p[0] - 0.3, p[1] - 0.3], [p[0] + 0.3, p[1] - 0.3], [p[0] + 0.3, p[1] + 0.3], [p[0] - 0.3, p[1] + 0.3]]
        if G.gap(box, hall_shape) < 9.0 or math.dist(p, (L["fountain_01"]["x"], L["fountain_01"]["z"])) < 9.0:
            continue
        if not clear_of_things(p, own=("lamppost_05", "lamppost_06", "lamppost_07", "lamppost_08"), walls=2.5):
            continue
        if any(math.dist(p, (n_["x"], n_["z"])) < 4.0 for n_ in plan["notes"] if n_.get("text") == "banner"):
            continue
        cand.append(p)
# four that stand as far from one another as may be (and from the fountain, which is lit by its own lanterns)
import itertools
ranked = sorted(cand, key=lambda q: -math.dist(q, (L["fountain_01"]["x"], L["fountain_01"]["z"])))
best_set = max(itertools.combinations(cand[::2], 4), key=lambda s: min(math.dist(a_, b_) for a_, b_ in itertools.combinations(s, 2)))
for i, p in zip(("lamppost_05", "lamppost_06", "lamppost_07", "lamppost_08"), best_set):
    put(i, p[0], p[1], 0.0)
print("lamp candidates", len(cand), "least gap between the four", round(min(math.dist(a_, b_) for a_, b_ in itertools.combinations(best_set, 2)), 1))

# ---- the bush by Lake Street: onto grass (the plant pot that stood in the square between the fountain and the
# hall is left out, plan_scenery.py DROP: the only grass near is where the spa's other pot stands) ----
put("bush3_01", 119.03, -216.43, 0.0)                                        # where the build had carried it
print("bush3_01 to", onto_grass("bush3_01"))

# ---- the well ----
plan["wells"] = [[74.0, -228.0]]

# (the bush behind Fluttershy's cottage, bush1_small_01, is a 12 x 9 m clump in one piece: there is no ground level
# enough for it within 60 m of the cottage, so plan_scenery.py leaves it out: DROP)

# ---- bunting: carried over from V8 ----
if len(sys.argv) > 3 and not any(r.get("name") == "bunting" for r in plan["railways"]):
    old = json.load(open(sys.argv[3], encoding="utf-8"))
    plan["railways"] += [r for r in old["railways"] if r.get("name") == "bunting"]
    print("bunting lines carried over from", sys.argv[3], ":", sum(1 for r in plan["railways"] if r.get("name") == "bunting"))

# ---- bridges: each end at least 3 m past its bank ----
REACH = 3.0


def bank(p):
    d = min(G.line_dist(p, r["points"]) - r["width"] / 2 for r in plan["rivers"] if min(abs(q[0] - p[0]) + abs(q[1] - p[1]) for q in r["points"]) < 80)
    for lake in plan["lakes"]:
        ring_ = lake["points"] + lake["points"][:1]
        d = min(d, -G.line_dist(p, ring_) if G.inside(lake["points"], p) else G.line_dist(p, ring_))
    return d


for b in plan["bridges"]:
    was = math.dist(b["a"], b["b"])
    for end, other in (("a", "b"), ("b", "a")):
        e, o = b[end], b[other]
        length = math.dist(e, o); ux, uz = (e[0] - o[0]) / length, (e[1] - o[1]) / length
        grow = 0.0
        while bank([e[0] + ux * grow, e[1] + uz * grow]) < REACH and grow < 5.0:
            grow += 0.25
        if grow:
            b[end] = [round(e[0] + ux * grow, 2), round(e[1] + uz * grow, 2)]
    if b.get("meadow") or abs(math.dist(b["a"], b["b"]) - was) > 0.01:
        print(f"bridge at ({(b['a'][0] + b['b'][0]) / 2:.0f}, {(b['a'][1] + b['b'][1]) / 2:.0f}): {was:.1f} -> {math.dist(b['a'], b['b']):.1f} m, banks {bank(b['a']):.1f} and {bank(b['b']):.1f} m")
        for end in ("a", "b"):
            near = min(((G.line_dist(b[end], r["points"]), r.get("name")) for r in plan["roads"] if len(r["points"]) > 1), default=(99, ""))
            print(f"   end {end}: {near[0]:.2f} m from the middle of {near[1]}")

# ---- report ----
for i in ("goldenoaklibrary_01", "airballoon_01", "alicornstatue_01", "picnictable_04", "lamppost_05", "lamppost_06", "lamppost_07", "lamppost_08",
          "bush3_01", "lyrasbench_01", "lamppost_01", "lamppost_02"):
    s = G.shape(L[i])
    near = min(((G.gap(s, G.shape(o)), o.get("id") or o.get("name") or f"house at ({o['x']:.0f}, {o['z']:.0f})") for o in plan["houses"] + plan["landmarks"]
                if o is not L[i] and math.dist((o["x"], o["z"]), (L[i]["x"], L[i]["z"])) < 50), default=(99, ""))
    roads = min(((min(G.line_dist(q, r["points"]) for q in G.probes(s)) - r["width"] / 2, r.get("name")) for r in plan["roads"] if len(r["points"]) > 1
                 and r.get("name") not in ("Library Path", "Station Steps Path")), default=(99, ""))
    print(f"{i}: ({L[i]['x']}, {L[i]['z']}) yaw {L[i]['yaw']}; nearest building {near[0]:.1f} m ({near[1]}); nearest road edge {roads[0]:.1f} m ({roads[1]}); "
          f"street/square edge {street_edge((L[i]['x'], L[i]['z'])):.1f}; water {G.wet(plan, s):.1f}")
print("Library Path:", plan["roads"][-1]["points"] if plan["roads"][-1]["name"] == "Library Path" else road("Library Path")["points"])
plan["version"] = 10
plan["built_from"] = "ponyville_planV9.json + playtest_fixes2.py"
json.dump(plan, open(OUT, "w", encoding="utf-8"), separators=(",", ":"))
print("wrote", OUT)

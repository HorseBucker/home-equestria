"""The plan changes of the second play test (2026-11-15), made to HorseBucker's V7: writes V8.

usage: python tools/town_planner/playtest_fixes.py <planV7.json> <planV8.json>
(then elevation.py on the result, as for any plan whose buildings or water moved)

- Golden Oak Library: off the street onto the lawn north of it, turned 13 degrees so its door looks more to
  the south, a short dirt path from its door to the street; the statue beside the path, one picnic table to the
  lawn in front of the Hayburger (off its door's path), the balloon and the other table kept north of the tree.
- Schoolhouse: further back from Apple Road, a dirt path from the road to its steps (the old stub of a school
  path goes); its sign at the path's mouth, the tetherball and picnic tables in its yard (plan landmarks now, so
  the planner shows them).
- Hospital: its sign in front, to the right of its door as one walks up; its benches and lamps in front too (they
  had all gone round the back with the old layout).
- Fluttershy's henhouse: beside the cottage on the mound's level top side, off the Everfree hill (a plan landmark
  now, so it gets a level pad).
- The Town Hall stands on a low plinth again (0.9 m, as its steps are made for); the ground rises gently to
  Fluttershy's door.
- The spring by Fluttershy's cottage is not Froggy Bottom Bog (that is in the Everfree): it is Songbird Spring, a
  spring pool like the others (shallow, rocks at its head).
- Three footbridges and a meadow path join the southern meadows (which the streams cut off) to Apple Road and the
  Everfree Road.
- Bridges: every end reaches at least 3 m past its bank, so the deck's foot stands on dry level ground.
- The three lines drawn with the railway tool round the Town Hall are bunting, not track: named "bunting", which
  every build tool leaves out of the railway. The path drawn to the boutique's door is named.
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
    """A point in a landmark's own space (x to its right, z out of its front for a +z model), on the map."""
    p = G.turn([[x, z]], l["yaw"])[0]
    return l["x"] + p[0], l["z"] + p[1]


def road(name):
    return next((r for r in plan["roads"] if r.get("name") == name), None)


def old_turn(i, anchor):
    """How a piece was turned against its landmark in the old town."""
    return G.SCEN[i]["yaw"] - G.SCEN[anchor]["yaw"]


# ---- Golden Oak ----
put("goldenoaklibrary_01", -21.0, -254.5, 1.38)
lib = L["goldenoaklibrary_01"]
door = local(lib, 0.6, 10.2)
street = road("Station Road")["points"]
_, join = min((G.seg_point(door, street[i], street[i + 1]) for i in range(len(street) - 1)), key=lambda t: t[0])
mid = [(door[0] + join[0]) / 2 + 0.8, (door[1] + join[1]) / 2 - 0.6]
plan["roads"] = [r for r in plan["roads"] if r.get("name") != "Library Path"]
plan["roads"].append({"name": "Library Path", "type": "dirt", "width": 2.5,
                      "points": [[round(v, 2) for v in p] for p in G.smooth([list(door), mid, list(join)], 1)]})
put("alicornstatue_01", -22.5, -239.2, 2.6)                               # on the lawn between the tree and the street
put("airballoon_01", -9.5, -272.2, L["airballoon_01"]["yaw"])
put("picnictable_04", -0.5, -264.5, 0.9)
burger = L["burger_joint_01"]
put("picnictable_03", -17.2, -180.4, 0.15)

# ---- schoolhouse ----
apple = road("Apple Road")["points"]
put("schoolhouse_01", 30.5, -50.0, math.pi / 2)
school = L["schoolhouse_01"]
steps = local(school, 0.0, 12.9)
_, join = min((G.seg_point((steps[0] + 6, steps[1]), apple[i], apple[i + 1]) for i in range(len(apple) - 1)), key=lambda t: t[0])
plan["roads"] = [r for r in plan["roads"] if r.get("name") != "School Path"]
plan["roads"].append({"name": "School Path", "type": "dirt", "width": 2.5,
                      "points": [[round(join[0], 2), round(join[1], 2)], [round((join[0] + steps[0]) / 2, 2), round(steps[1] + 0.5, 2)], [round(steps[0], 2), round(steps[1], 2)]]})
put("school_sign_01", join[0] - 4.8, join[1] + 3.8, 0.0)                  # at the path's mouth, its board along the road
put("teatherpoll_01", *local(school, -15.5, 6.5), 0.4)                    # the yard north of the schoolhouse
put("teatherball_01", *local(school, -15.0, 11.5), 0.08)
put("picnictable_01", *local(school, 12.5, 4.0), 0.2)                     # and south of it
put("picnictable_02", *local(school, 13.5, 10.5), 1.3)

# ---- hospital: its dressing in front ----
hosp = L["general_hospital_01"]
put("general_hospital_sign_01", *local(hosp, 11.2, 7.9), hosp["yaw"] + old_turn("general_hospital_sign_01", "general_hospital_01"))
put("lyrasbench_02", *local(hosp, 6.2, 9.0), hosp["yaw"] - math.pi / 2)   # the bench's seat faces its +x: out from the wall
put("lyrasbench_03", *local(hosp, -6.2, 9.0), hosp["yaw"] - math.pi / 2)
put("lamppost_03", *local(hosp, 15.4, 7.4), 0.0)
put("lamppost_04", *local(hosp, -15.2, 8.0), 0.0)

# ---- Pinkie's party cannon: behind Sugarcube Corner ----
sugar = next(h for h in plan["houses"] if h["design"] == "sugarcube")
back = min(p[1] for p in G.TOWN["designs"]["sugarcube"]["footprint"]) * G.house_scale(sugar)
p = G.turn([[2.5, back - 3.4]], sugar["yaw"])[0]
put("partycannon_large_02", sugar["x"] + p[0], sugar["z"] + p[1], sugar["yaw"] + math.pi / 2)

# ---- Fluttershy's henhouse ----
cottage = L["snazzys_fluttershy_cottage_01"]
put("henhouse_02", 428.0, 11.5, cottage["yaw"] + old_turn("henhouse_02", "snazzys_fluttershy_cottage_01"))

# a gentle grassy rise to the cottage's door, whose sill stands a step above the ground (elevation.py: door_slopes)
# (the spot before the door, where a pony stands to go in, is 0.7 m over the cottage's pad: in the old town the
# ground rose 0.54 m to it and hid the model's white ramp)
plan["terrain"]["door_slopes"] = [{"name": "Fluttershy's cottage door", "x": 409.9, "z": -5.5, "out": [0.29, -0.957], "rise": 0.62, "reach": 6.0}]
# the Town Hall on its plinth, its steps coming down to the square in front
hall = next(h for h in plan["houses"] if h["design"] == "town_hall")
plan["terrain"]["plinths"] = [{"name": "Town Hall", "x": hall["x"], "z": hall["z"], "front": hall["yaw"], "radius": 7.9, "height": 0.89}]

# the cottage stands lower (0.9 m over the village, not 1.7): its pad stood 2.4 m over the stream 4 m away, a bank too steep to walk and a bridge
# foot far above the other; and its trees stood on a scarp where the pad met the Everfree's hill
plan["terrain"]["pad_levels"] = {"snazzys_fluttershy_cottage_01": -11.1, "henhouse_02": -11.0}

# ---- Songbird Spring ----
for lake in plan["lakes"]:
    if lake.get("name") == "Froggy Bottom Bog":
        lake["name"] = "Songbird Spring"; lake.pop("bog", None); lake["spring"] = True
        cx = sum(q[0] for q in lake["points"]) / len(lake["points"]); cz = sum(q[1] for q in lake["points"]) / len(lake["points"])
        # its rise stands on the side away from the stream that leaves it
        near = min((q for r in plan["rivers"] for q in r["points"] if math.dist(q, (cx, cz)) > 14), key=lambda q: math.dist(q, (cx, cz)))
        d = math.dist(near, (cx, cz))
        ux, uz = (cx - near[0]) / d, (cz - near[1]) / d
        plan["terrain"]["mounds"] = [m for m in plan["terrain"]["mounds"] if m.get("name") != "Songbird Spring rise"]
        plan["terrain"]["mounds"].append({"x": round(cx + ux * 20, 1), "z": round(cz + uz * 20, 1), "top": 5, "radius": 20, "height": 1.6, "name": "Songbird Spring rise"})
for n in plan["notes"]:
    if n.get("text") == "Froggy Bottom Bog":
        n["text"] = "Songbird Spring"

# ---- the southern meadows: footbridges and a path ----
# The meadows between the Winsome and Everfree streams and south of the Everfree Road's stream could only be
# left by walking round the springs, 300 m and more (detour_check.py); Pinkie was found standing in one. Three
# footbridges and a meadow path join them to Apple Road and to the Everfree Road by Dr. Caballeron's.
def footbridge(x, z):
    """A bridge square across the stream nearest (x, z), there."""
    best = None
    for r in plan["rivers"]:
        for i in range(len(r["points"]) - 1):
            d, q = G.seg_point((x, z), r["points"][i], r["points"][i + 1])
            if best is None or d < best[0]:
                a_, b_ = r["points"][i], r["points"][i + 1]; L = math.dist(a_, b_)
                best = (d, q, ((b_[0] - a_[0]) / L, (b_[1] - a_[1]) / L), r["width"])
    _, q, (tx, tz), width = best
    half = width / 2 + 1.0
    return {"width": 3.0, "a": [round(q[0] - tz * half, 2), round(q[1] + tx * half, 2)], "b": [round(q[0] + tz * half, 2), round(q[1] - tx * half, 2)]}


def ordered(b, toward):
    """The bridge's ends, the one nearer `toward` first."""
    return (b["a"], b["b"]) if math.dist(b["a"], toward) <= math.dist(b["b"], toward) else (b["b"], b["a"])


plan["bridges"] = [b for b in plan["bridges"] if not b.get("meadow")]
plan["roads"] = [r for r in plan["roads"] if r.get("name") not in ("Meadow Path", "Meadow Path East", "Winsome Path")]
f_west, f_mid, f_east = footbridge(91.5, -14.0), footbridge(176.0, -50.0), footbridge(262.0, -42.0)
for b in (f_west, f_mid, f_east):
    b["meadow"] = True; plan["bridges"].append(b)
apple_at = min(apple, key=lambda q: abs(q[1] + 9.0))
w_near, w_far = ordered(f_west, apple_at)
m_near, m_far = ordered(f_mid, w_far)
e_far, e_near = ordered(f_east, m_far)                      # e_far: the meadow side; e_near: the Everfree Road side
plan["roads"].append({"name": "Winsome Path", "type": "dirt", "width": 2.5,
                      "points": [[round(v, 2) for v in q] for q in G.smooth([list(apple_at), [(apple_at[0] + w_near[0]) / 2, (apple_at[1] + w_near[1]) / 2 - 1.5], list(w_near)], 1)]})
plan["roads"].append({"name": "Meadow Path", "type": "dirt", "width": 2.5,
                      "points": [[round(v, 2) for v in q] for q in G.smooth([list(w_far), [118.0, -26.0], [146.0, -40.0], list(m_near)], 2)]})
ever = road("Everfree Road")["points"]
_, ever_at = min((G.seg_point((e_near[0] + 12, e_near[1] - 30), ever[i], ever[i + 1]) for i in range(len(ever) - 1)), key=lambda t: t[0])
plan["roads"].append({"name": "Meadow Path East", "type": "dirt", "width": 2.5,
                      "points": [[round(v, 2) for v in q] for q in G.smooth([list(m_far), [205.0, -47.0], [240.0, -38.0], list(e_far)], 2)]
                      + [[round(v, 2) for v in q] for q in G.smooth([list(e_near), [e_near[0] + 9.0, e_near[1] - 14.0], list(ever_at)], 1)]})

# ---- bridges: each end at least 3 m past its bank ----
REACH = 3.0


def bank(p):
    """How far a point stands from the water's edge (negative: in the water)."""
    d = min(G.line_dist(p, r["points"]) - r["width"] / 2 for r in plan["rivers"] if min(abs(q[0] - p[0]) + abs(q[1] - p[1]) for q in r["points"]) < 80)
    for lake in plan["lakes"]:
        ring = lake["points"] + lake["points"][:1]
        d = min(d, -G.line_dist(p, ring) if G.inside(lake["points"], p) else G.line_dist(p, ring))
    return d


for b in plan["bridges"]:
    for end, other in (("a", "b"), ("b", "a")):
        e, o = b[end], b[other]
        length = math.dist(e, o); ux, uz = (e[0] - o[0]) / length, (e[1] - o[1]) / length
        grow = 0.0
        while bank([e[0] + ux * grow, e[1] + uz * grow]) < REACH and grow < 5.0:
            grow += 0.25
        if grow:
            b[end] = [round(e[0] + ux * grow, 2), round(e[1] + uz * grow, 2)]
    print(f"bridge at ({(b['a'][0] + b['b'][0]) / 2:.0f}, {(b['a'][1] + b['b'][1]) / 2:.0f}): {math.dist(b['a'], b['b']):.1f} m, banks {bank(b['a']):.1f} and {bank(b['b']):.1f} m")

# ---- bunting, the boutique's path ----
for r in plan["railways"]:
    if not r.get("outside") and not r.get("name") and max(math.dist(q, (135.5, -175.9)) for q in r["points"]) < 60:
        r["name"] = "bunting"
for r in plan["roads"]:
    if not r.get("name") and r.get("type") == "town" and math.dist(r["points"][-1], (101.5, -101.2)) < 6:
        r["name"] = "Boutique Walk"

# ---- report: what stands how close to what ----
for i in ("goldenoaklibrary_01", "alicornstatue_01", "airballoon_01", "picnictable_03", "picnictable_04", "schoolhouse_01", "school_sign_01", "teatherpoll_01",
          "teatherball_01", "picnictable_01", "picnictable_02", "general_hospital_sign_01", "lyrasbench_02", "lyrasbench_03", "lamppost_03", "lamppost_04",
          "partycannon_large_02", "henhouse_02"):
    s = G.shape(L[i])
    near = min(((G.gap(s, G.shape(o)), o.get("id") or o.get("name") or f"house at ({o['x']:.0f}, {o['z']:.0f})") for o in plan["houses"] + plan["landmarks"]
                if o is not L[i] and math.dist((o["x"], o["z"]), (L[i]["x"], L[i]["z"])) < 50), default=(99, ""))
    roads = min(((min(G.line_dist(q, r["points"]) for q in G.probes(s)) - r["width"] / 2, r.get("name")) for r in plan["roads"] if len(r["points"]) > 1
                 and r.get("name") not in ("Library Path", "School Path")), default=(99, ""))
    print(f"{i}: ({L[i]['x']}, {L[i]['z']}); nearest building {near[0]:.1f} m ({near[1]}); nearest road edge {roads[0]:.1f} m ({roads[1]}); water {G.wet(plan, s):.1f}")
plan["version"] = 8
plan["built_from"] = "ponyville_planV7.json + playtest_fixes.py"
json.dump(plan, open(OUT, "w", encoding="utf-8"), separators=(",", ":"))
print("wrote", OUT)

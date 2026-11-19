"""Make HorseBucker's V13 (his edit of the house redesign, V12) ready to build: writes V14.

usage: python tools/town_planner/finish_homes.py <planV13.json> <planV14.json> [<planV8.json> [<planV12.json>]]

- The planner edits a house's name, not its list of residents: each real home's residents are read from its name
  ("Derpy Hooves & Dinky Doo"; "Linky" is the pony the game calls shoeshine), and a home with no name has none.
  A name the game has no pony for is reported and the home left unowned.
- Houses he added or moved (those not in V12 as they are, the fourth argument) are checked against streets, roads,
  water, landmarks and other houses; one that overlaps something is slid the least way that clears it (up to
  4 m), a background house before a real home, and reported. Houses he left alone are left alone.
- The library's path starts at the middle of its door ramp's foot and the station's at the middle of its steps,
  both reaching under the ramp or steps a little so no grass shows between (apply_paint.py now lays a narrow
  path evenly either side of its line; before, a 2 m path lay half a metre to one side).
- The bunting lines come back from V8 when the plan has lost them (third argument).
"""
import json, math, re, sys, os
import plan_geometry as G

SRC, OUT = sys.argv[1], sys.argv[2]
ROOT = os.path.join(G.HERE, "..", "..")
plan = json.load(open(SRC, encoding="utf-8"))
L = {l["id"]: l for l in plan["landmarks"]}

# ---- residents from names ----
assign = json.load(open(os.path.join(ROOT, "world/population/default_assignments.json"), encoding="utf-8"))["assignments"]
SPECIAL = {"dr. hooves": "drwhooves", "dr. caballeron": "dr_caballeron", "bon bon": "sweetie_drops", "linky": "shoeshine", "shoeshine": "shoeshine",
           "carrot top": "golden_harvest", "big mac": "big_mcintosh"}


def pony_id(name):
    key = name.strip().lower()
    if key in SPECIAL:
        return SPECIAL[key]
    pid = re.sub(r"[^a-z0-9]+", "_", key).strip("_")
    return pid if pid in assign else None


owners = {}
for h in plan["houses"]:
    if len(h["design"]) != 1 or h.get("filler", True):
        h.pop("residents", None)
        continue
    name = (h.get("name") or "").strip()
    if not name:
        h.pop("residents", None)
        continue
    ids = [pony_id(n) for n in name.split("&")]
    if None in ids:
        print("NO SUCH PONY in the name %r at (%.0f, %.0f): the home is left unowned" % (name, h["x"], h["z"]))
        h.pop("residents", None)
        continue
    for i in ids:
        if i in owners:
            print("TWO HOMES for %s: (%.0f, %.0f) and (%.0f, %.0f); the first keeps them" % (i, owners[i]["x"], owners[i]["z"], h["x"], h["z"]))
    ids = [i for i in ids if i not in owners]
    if ids:
        h["residents"] = ids; h.pop("vacant", None)
        for i in ids:
            owners[i] = h
    else:
        h.pop("residents", None)
away = sorted(i for i in owners if assign.get(i) != "ponyville")
print("households:", sum(1 for h in plan["houses"] if h.get("residents")), "; ponies with a home here who live elsewhere in default_assignments.json:", away)

# ---- houses that stand in something ----
STREETS = [r for r in plan["roads"] if r.get("type", "town") == "town" and len(r["points"]) > 1]
DIRT = [r for r in plan["roads"] if r.get("type") == "dirt" and len(r["points"]) > 1]
RAILS = [r for r in plan.get("railways", []) if r.get("name") != "bunting" and len(r["points"]) > 1]


def trouble(h, i):
    """What a house stands in: a list of words (empty: nothing)."""
    shape = G.shape(h); pr = G.probes(shape); out = []
    if min(G.line_dist(p, r["points"]) - r["width"] / 2 for p in pr for r in STREETS) < -1.0:
        out.append("street")
    if any(G.inside(g["points"], p) and G.line_dist(p, g["points"] + g["points"][:1]) > 1.5 for p in pr for g in plan["grounds"]):
        out.append("square")
    if any(min(G.line_dist(p, r["points"]) for p in pr) - r["width"] / 2 < -0.3 for r in DIRT):
        out.append("road")
    if any(min(G.line_dist(p, r["points"]) for p in pr) < 4.0 for r in RAILS):
        out.append("railway")
    if G.wet(plan, shape, 1.0) > 0.0:
        out.append("water")
    for l in plan["landmarks"]:
        if math.dist((l["x"], l["z"]), (h["x"], h["z"])) < 40 and G.gap(shape, G.shape(l)) < 0.3:
            out.append(l["id"])
    for j, o in enumerate(plan["houses"]):
        if j != i and math.dist((o["x"], o["z"]), (h["x"], h["z"])) < 30 and G.gap(shape, G.shape(o)) < 0.0:
            out.append("house at (%.0f, %.0f)" % (o["x"], o["z"]))
    return out


slid = 0
old = set()
if len(sys.argv) > 4:
    old = {(round(o["x"], 1), round(o["z"], 1), o["design"]) for o in json.load(open(sys.argv[4], encoding="utf-8"))["houses"]}
changed = [i for i, h in enumerate(plan["houses"]) if (round(h["x"], 1), round(h["z"], 1), h["design"]) not in old]
print("houses added or moved since the last plan:", len(changed))
for i in sorted(changed, key=lambda i: not plan["houses"][i].get("filler", True)):      # background houses give way first
    h = plan["houses"][i]
    if len(h["design"]) != 1:
        continue
    why = trouble(h, i)
    if not why:
        continue
    fixed = False
    for r in (0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0):
        for k in range(16):
            a = k * math.pi / 8
            c = dict(h, x=round(h["x"] + math.sin(a) * r, 2), z=round(h["z"] + math.cos(a) * r, 2))
            if not trouble(c, i):
                print("%s house %s at (%.1f, %.1f) stood in %s: slid %.1f m to (%.1f, %.1f)" % ("real" if not h.get("filler", True) else "background", h["design"], h["x"], h["z"], ", ".join(why), r, c["x"], c["z"]))
                h["x"], h["z"] = c["x"], c["z"]; fixed = True; slid += 1; break
        if fixed:
            break
    if not fixed and not h.get("filler", True):
        # a real home hemmed in by a neighbour he did not move: the neighbour gives way instead (an unowned house
        # first), then the home is tried again
        for j, o in sorted(enumerate(plan["houses"]), key=lambda t_: bool(t_[1].get("residents"))):
            if j == i or len(o["design"]) != 1 or math.dist((o["x"], o["z"]), (h["x"], h["z"])) > 30 or G.gap(G.shape(h), G.shape(o)) >= 0.0:
                continue
            for r in (0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0):
                for k in range(16):
                    a = k * math.pi / 8
                    c = dict(o, x=round(o["x"] + math.sin(a) * r, 2), z=round(o["z"] + math.cos(a) * r, 2))
                    plan["houses"][j] = c
                    if not trouble(c, j):
                        print("house %s at (%.1f, %.1f) gave way to the home at (%.1f, %.1f): slid %.1f m to (%.1f, %.1f)" % (o["design"], o["x"], o["z"], h["x"], h["z"], r, c["x"], c["z"]))
                        fixed = True; slid += 1; break
                    plan["houses"][j] = o
                if fixed:
                    break
        why = trouble(h, i)
        fixed = not why
        if why == ["street"]:
            for r in (0.5, 1.0, 1.5, 2.0):
                for k in range(16):
                    a = k * math.pi / 8
                    c = dict(h, x=round(h["x"] + math.sin(a) * r, 2), z=round(h["z"] + math.cos(a) * r, 2))
                    if not trouble(c, i):
                        print("and the home slid %.1f m to (%.1f, %.1f), out of the street" % (r, c["x"], c["z"]))
                        h["x"], h["z"] = c["x"], c["z"]; fixed = True; break
                if fixed:
                    break
    if not fixed:
        print("STILL IN THE WAY: %s house %s (%s) at (%.1f, %.1f) stands in %s" % ("real" if not h.get("filler", True) else "background", h["design"], h.get("name", ""), h["x"], h["z"], ", ".join(why)))
print("houses slid clear:", slid)


# ---- the two door paths ----
def local(l, x, z):
    p = G.turn([[x, z]], l["yaw"])[0]
    return l["x"] + p[0], l["z"] + p[1]


def road(name):
    return next((r for r in plan["roads"] if r.get("name") == name), None)


lib = L["goldenoaklibrary_01"]
_s = G.SCEN["goldenoaklibrary_01"]
_d = G.turn([[-24.5 - _s["x"], -259.2 - _s["z"]]], lib["yaw"] - _s["yaw"])[0]
foot = (lib["x"] + _d[0], lib["z"] + _d[1])                                    # the ramp's foot (the game's GOLDEN_OAK)
out = (math.sin(lib["yaw"]), math.cos(lib["yaw"]))
p = road("Library Path")
join = p["points"][-1]
for k in range(1, 60):
    q = (foot[0] + out[0] * k * 0.5, foot[1] + out[1] * k * 0.5)
    if min(G.line_dist(q, r["points"]) - r["width"] / 2 for r in STREETS) < -0.8:
        join = q; break
p.update(width=1.6, narrow=True, points=[[round(foot[0] - out[0] * 0.8, 2), round(foot[1] - out[1] * 0.8, 2)], [round(join[0], 2), round(join[1], 2)]])
station = L["trainstation_01"]
steps = local(station, 9.5, 5.6)                                               # under the steps' foot (they reach z 6.55)
p = road("Station Steps Path")
west_row = road("West Row")["points"]
ahead = local(station, 9.5, 20.0)
# straight out from the steps to West Row
best = None
for k in range(1, 80):
    q = (steps[0] + (ahead[0] - steps[0]) * k / 80.0, steps[1] + (ahead[1] - steps[1]) * k / 80.0)
    if G.line_dist(q, west_row) < 1.0:
        best = q; break
p.update(width=2.0, narrow=True, points=[[round(steps[0], 2), round(steps[1], 2)], [round((best or p["points"][-1])[0], 2), round((best or p["points"][-1])[1], 2)]])
print("Library Path", road("Library Path")["points"], "; Station Steps Path", p["points"])

# ---- bunting ----
if len(sys.argv) > 3 and not any(r.get("name") == "bunting" for r in plan["railways"]):
    plan["railways"] += [r for r in json.load(open(sys.argv[3], encoding="utf-8"))["railways"] if r.get("name") == "bunting"]
    print("bunting lines carried over")

real = [h for h in plan["houses"] if not h.get("filler", True) and len(h["design"]) == 1]
print("real homes %d: %s; background houses %d" % (len(real), {d: sum(1 for h in real if h["design"] == d) for d in "abcdefgh"},
                                                   sum(1 for h in plan["houses"] if h.get("filler", True) and len(h["design"]) == 1)))
plan["version"] = 14
plan["built_from"] = os.path.basename(SRC) + " + finish_homes.py"
json.dump(plan, open(OUT, "w", encoding="utf-8"), separators=(",", ":"))
print("wrote", OUT)

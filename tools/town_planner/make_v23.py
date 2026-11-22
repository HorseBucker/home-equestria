"""Plan V23 at the lower densities (2026-11-21): HorseBucker edits the high plan in the planner (ponyville_planV24_high.json:
Mayor Mare's house, a B and an A north of Octavia's, bench notes); this carries his house moves down to every density
that has the house, and his greens removed on high out of the lower ones too. V22's hills stay at every density.

A house counts as moved when V22's high plan has it and V23's has none at that spot but one of the same design within
8 m (the nearest). Notes are the high plan's at every density (the build reads only the high plan's).

usage: python tools/town_planner/make_v23.py
"""
import json, math, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
v22 = json.load(open(os.path.join(HERE, "ponyville_planV22_high.json"), encoding="utf-8"))
v23 = json.load(open(os.path.join(HERE, "ponyville_planV24_high.json"), encoding="utf-8"))


def key(h):
    return (h["design"], round(h["x"], 2), round(h["z"], 2))


new_spots = {key(h) for h in v23["houses"]}
old_spots = {key(h) for h in v22["houses"]}
moved = {}
for h in v22["houses"]:
    if key(h) in new_spots:
        continue
    near = [n for n in v23["houses"] if n["design"] == h["design"] and key(n) not in old_spots and math.dist((n["x"], n["z"]), (h["x"], h["z"])) < 8.0]
    if near:
        n = min(near, key=lambda n: math.dist((n["x"], n["z"]), (h["x"], h["z"])))
        moved[(h["x"], h["z"])] = (n["x"], n["z"], n["yaw"])
        print(f"moved: {h['design']} {h.get('name') or ''} ({h['x']:.2f}, {h['z']:.2f}) -> ({n['x']:.2f}, {n['z']:.2f}), "
              f"turned {math.degrees(n['yaw'] - h['yaw']):+.1f} deg")
    else:
        print(f"note: {h['design']} at ({h['x']:.2f}, {h['z']:.2f}) is not in V23 (left as it is below high)")
gone_greens = [g for g in v22["greens"] if not any(g["points"] == n["points"] or
               (len(g["points"]) == len(n["points"]) and all(math.dist(a, b) < 0.02 for a, b in zip(g["points"], n["points"]))) for n in v23["greens"])]
print(f"greens taken out on high: {len(gone_greens)}")

for s in ("medium", "low", "minimum"):
    plan = json.load(open(os.path.join(HERE, f"ponyville_planV22_{s}.json"), encoding="utf-8"))
    for h in plan["houses"]:
        for (x, z), (nx, nz, yaw) in moved.items():
            if math.dist((h["x"], h["z"]), (x, z)) < 0.05:
                h["x"], h["z"], h["yaw"] = nx, nz, yaw
    plan["greens"] = [g for g in plan["greens"] if not any(
        len(g["points"]) == len(o["points"]) and all(math.dist(a, b) < 0.02 for a, b in zip(g["points"], o["points"])) for o in gone_greens)]
    plan["notes"] = v23["notes"]
    plan["version"] = 24
    plan["built_from"] = f"ponyville_planV22_{s}.json + make_v23.py (HorseBucker's V23-V24 high edits)"
    out = os.path.join(HERE, f"ponyville_planV24_{s}.json")
    json.dump(plan, open(out, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    run = subprocess.run([sys.executable, os.path.join(HERE, "elevation.py"), out], capture_output=True, text=True)
    print(s, "real homes", sum(1 for h in plan["houses"] if not h.get("filler", True)), "greens", len(plan["greens"]), "| elevation", "ok" if run.returncode == 0 else run.stderr[-300:])

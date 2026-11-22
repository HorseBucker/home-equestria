"""Plan V21 (2026-11-21 play test, batch 1): V19 with the river fishing pier where HorseBucker drew it in V20 (a 2 m
"bridge" from the shore of Marigold Lake out over the water, and the note "River fishing spot"), kept as the plan's
"fishing_pier" [shore end, water end] (plan_navigation.py lays the pier along it) instead of a bridge.
V20's other edits (three houses moved) are not in it yet.

usage: python tools/town_planner/make_v21.py
"""
import json, math, os, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
v20 = json.load(open(os.path.join(HERE, "ponyville_planV20_high.json"), encoding="utf-8"))
v19 = json.load(open(os.path.join(HERE, "ponyville_planV19_high.json"), encoding="utf-8"))
note = next(n for n in v20["notes"] if n["text"].strip().lower() == "river fishing spot")
pier = min(v20["bridges"], key=lambda b: min(math.dist(b["a"], (note["x"], note["z"])), math.dist(b["b"], (note["x"], note["z"]))))
shore, out = (pier["a"], pier["b"]) if math.dist(pier["a"], (note["x"], note["z"])) < math.dist(pier["b"], (note["x"], note["z"])) else (pier["b"], pier["a"])
v19["fishing_pier"] = [[round(shore[0], 2), round(shore[1], 2)], [round(out[0], 2), round(out[1], 2)]]
json.dump(v19, open(os.path.join(HERE, "ponyville_planV21_high.json"), "w", encoding="utf-8"), separators=(",", ":"))
for d in ("medium", "low", "minimum"):
    shutil.copyfile(os.path.join(HERE, f"ponyville_planV19_{d}.json"), os.path.join(HERE, f"ponyville_planV21_{d}.json"))
print("V21: fishing pier", v19["fishing_pier"])

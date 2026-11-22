"""Plan V26 (2026-11-21 play test): V25 at each density, with "no_door_path_houses": the houses HorseBucker wants no
path to ("Remove the roads leading to the following houses completely"); apply_paint.py leaves out the door path of the
house nearest each spot (within 4 m).

usage: python tools/town_planner/make_v26.py
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
NO_PATH = [[-17, -129], [75, -91], [-22, -143], [47, -138], [28, -148], [35, -212], [96, -282], [140, -226]]
for s in ("high", "medium", "low", "minimum"):
    p = json.load(open(os.path.join(HERE, f"ponyville_planV25_{s}.json"), encoding="utf-8"))
    p["no_door_path_houses"] = NO_PATH
    p["version"] = 26; p["built_from"] = f"ponyville_planV25_{s}.json + make_v26.py"
    json.dump(p, open(os.path.join(HERE, f"ponyville_planV26_{s}.json"), "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
print("V26 written")

"""Plan V16 (2026-11-18 play test, round 8) from the V15 density plans: the planner shows what this round changes.

usage: python tools/town_planner/make_v16.py
writes ponyville_planV16_<setting>.json for minimum, low, medium and high, never touching V15.

- Medium: the design A house by the schoolhouse (56.3, -19.2) is a real (vacant) home, as it is on High; on
  Minimum and Low it stays a background house.
- Every setting: a note "chess table" at (119, -188), east of the fountain, where the Board Games mod's public
  table stands (world/towns/ponyville/plaza_table_spot.gd reads it from density/houses.json at build time). Its
  two seats are set either side of the line from the fountain, so both players have the fountain to their side.
  Move the note in the planner to move the table; "chess table <degrees>" turns it by hand instead (0 = the
  seats along x).
"""
import json, math, os

HERE = os.path.dirname(os.path.abspath(__file__))
SCHOOL_HOUSE = (56.32, -19.2)
CHESS = {"x": 119.0, "z": -188.0, "text": "chess table"}

high = json.load(open(os.path.join(HERE, "ponyville_planV15_high.json"), encoding="utf-8"))
real = next(h for h in high["houses"] if math.dist((h["x"], h["z"]), SCHOOL_HOUSE) < 0.5)

for setting in ("minimum", "low", "medium", "high"):
    plan = json.load(open(os.path.join(HERE, f"ponyville_planV15_{setting}.json"), encoding="utf-8"))
    if setting == "medium":
        house = next(h for h in plan["houses"] if math.dist((h["x"], h["z"]), SCHOOL_HOUSE) < 0.5)
        house.update({"filler": False, "scale": real["scale"], "vacant": True})
    plan["notes"] = [n for n in plan.get("notes", []) if not str(n.get("text", "")).lower().startswith("chess table")] + [dict(CHESS)]
    plan["version"] = 16
    plan["built_from"] = f"ponyville_planV15_{setting}.json + make_v16.py"
    out = os.path.join(HERE, f"ponyville_planV16_{setting}.json")
    json.dump(plan, open(out, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    print("wrote", os.path.basename(out), sum(1 for h in plan["houses"] if not h.get("filler", True)), "real homes")

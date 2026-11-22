"""Plan V25 (2026-11-21 play test): HorseBucker's V24 high plan (the Sparkling Lake bench note moved), and:

- the Golden Oak's dirt path wide enough for the whole of its door ramp: 3.2 m, its right edge where it was, widened
  toward the left as one looks at the door ("Red shows where I want the dirt to go to")
- "paint_lawn": grass over the end of the street before it, so the street does not reach out toward the library
  ("The green line indicated where I want the town road trimmed down a bit with grass"); apply_paint.py reads it

The lower densities are V24's with the high plan's roads, notes and paint_lawn.

usage: python tools/town_planner/make_v25.py
"""
import json, math, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
high = json.load(open(os.path.join(HERE, "ponyville_planV24_high.json"), encoding="utf-8"))
path = next(r for r in high["roads"] if r.get("name") == "Library Path")
(ax, az), (bx, bz) = path["points"]
# left as one stands in the street looking at the door: the door is at a, the street end at b
fx, fz = ax - bx, az - bz
n = math.hypot(fx, fz); fx, fz = fx / n, fz / n
lx, lz = fz, -fx
SHIFT, WIDTH = 0.8, 3.2
path["points"] = [[round(ax + lx * SHIFT, 2), round(az + lz * SHIFT, 2)], [round(bx + lx * SHIFT, 2), round(bz + lz * SHIFT, 2)]]
path["width"] = WIDTH
high["paint_lawn"] = [[[-11.5, -247.6], [-1.5, -247.6], [-1.5, -251.5], [-11.5, -251.5]]]
high["version"] = 25
high["built_from"] = "ponyville_planV24_high.json + make_v25.py"
plans = {"high": high}
for s in ("medium", "low", "minimum"):
    p = json.load(open(os.path.join(HERE, f"ponyville_planV24_{s}.json"), encoding="utf-8"))
    p["roads"] = high["roads"]; p["notes"] = high["notes"]; p["paint_lawn"] = high["paint_lawn"]
    p["version"] = 25; p["built_from"] = f"ponyville_planV24_{s}.json + make_v25.py"
    plans[s] = p
for s, p in plans.items():
    out = os.path.join(HERE, f"ponyville_planV25_{s}.json")
    json.dump(p, open(out, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    run = subprocess.run([sys.executable, os.path.join(HERE, "elevation.py"), out], capture_output=True, text=True)
    print(s, "ok" if run.returncode == 0 else run.stderr[-300:])
print("library path", path)

"""Plan V17 (2026-11-19 play test) from the V16 density plans: a proposal to look at in the planner before building.

usage: python tools/town_planner/make_v17.py
writes ponyville_planV17_<setting>.json (minimum, low, medium, high) and runs elevation.py on each, so the planner's
"Planned ground" layer shows the new heights. V16 is left as it is.

- The flower meadow is gone ("it uses up resources, and it just doesn't look as good as I'd hoped"); in its place a
  big grassy hill to overlook the town from: note `hill <height> <radius>` (flat top HILL_TOP m across for a picnic,
  no steeper than the plan's max_slope, no path up), and a note `picnic tree` on its top.
- Small mounds on the town's open lawns ("a little bit of elevation change ... in places where there are no
  homes"): notes `mound <height> <radius>`, found here where the lawn is clear of houses, landmarks, streets and
  water by at least the mound's radius plus a margin.
Move, add or delete the notes in the planner, then run elevation.py on the plan to see the ground again.
"""
import json, math, os, subprocess, sys
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
HILL = {"x": 372.0, "z": -290.0, "text": "hill 11 80"}
TREE = {"x": 372.0, "z": -290.0, "text": "picnic tree"}
MOUNDS = 9
SPACING = 45.0


def segments(lines):
    for pts in lines:
        for a, b in zip(pts, pts[1:]):
            yield a, b


def mound_spots(plan):
    """Open lawn in the village: a 2 m grid, distance to anything built or wet, the clearest spots first."""
    xs = np.arange(-120, 300, 2.0); zs = np.arange(-360, -40, 2.0)
    X, Z = np.meshgrid(xs, zs)
    blocked = np.zeros(X.shape, bool)
    def mark_disc(x, z, r):
        blocked[(X - x) ** 2 + (Z - z) ** 2 < r * r] = True
    for h in plan["houses"]:
        mark_disc(h["x"], h["z"], 7.0 * (h.get("scale") or 9.5) / 9.5 + (6.0 if len(h["design"]) > 1 else 0.0))
    for l in plan["landmarks"]:
        mark_disc(l["x"], l["z"], 12.0)
    for kind, width in (("roads", 4.0), ("rivers", 6.0), ("railways", 4.0)):
        for item in plan.get(kind, []):
            pts = item["points"]
            for (ax, az), (bx, bz) in zip(pts, pts[1:]):
                d = np.hypot(bx - ax, bz - az) or 1.0
                t = np.clip(((X - ax) * (bx - ax) + (Z - az) * (bz - az)) / (d * d), 0, 1)
                blocked |= np.hypot(X - (ax + t * (bx - ax)), Z - (az + t * (bz - az))) < width
    for lake in plan.get("lakes", []):
        import matplotlib.path as mp
        inside = mp.Path(lake["points"]).contains_points(np.c_[X.ravel(), Z.ravel()]).reshape(X.shape)
        blocked |= ndimage.binary_dilation(inside, iterations=3)
    # only inside the village: near its houses
    near = np.zeros(X.shape, bool)
    for h in plan["houses"]:
        near |= (X - h["x"]) ** 2 + (Z - h["z"]) ** 2 < 40.0 ** 2
    clear = ndimage.distance_transform_edt(~blocked) * 2.0
    clear[~near] = 0
    spots = []
    for _ in range(MOUNDS):
        i = np.unravel_index(np.argmax(clear), clear.shape)
        c = float(clear[i])
        if c < 9.0:
            break
        x, z = float(X[i]), float(Z[i])
        r = min(c - 2.0, 14.0)
        h = round(min(1.6, max(0.8, r / 8.5)), 1)
        spots.append({"x": round(x, 1), "z": round(z, 1), "text": f"mound {h} {round(r)}"})
        clear[(X - x) ** 2 + (Z - z) ** 2 < SPACING ** 2] = 0
    return spots


high = json.load(open(os.path.join(HERE, "ponyville_planV16_high.json"), encoding="utf-8"))
mounds = mound_spots(high)
print("mounds:", [m["text"] + " at %.0f,%.0f" % (m["x"], m["z"]) for m in mounds])
for setting in ("minimum", "low", "medium", "high"):
    plan = json.load(open(os.path.join(HERE, f"ponyville_planV16_{setting}.json"), encoding="utf-8"))
    plan["fields"] = [f for f in plan["fields"] if f.get("crop") != "flower meadow"]
    keep = [n for n in plan.get("notes", []) if str(n.get("text", "")).lower().split()[:1] not in (["hill"], ["mound"]) and not str(n.get("text", "")).lower().startswith("picnic tree")]
    plan["notes"] = keep + [dict(HILL), dict(TREE)] + [dict(m) for m in mounds]
    plan["version"] = 17
    plan["built_from"] = f"ponyville_planV16_{setting}.json + make_v17.py"
    out = os.path.join(HERE, f"ponyville_planV17_{setting}.json")
    json.dump(plan, open(out, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    subprocess.run([sys.executable, os.path.join(HERE, "elevation.py"), out], check=True, capture_output=True)
    print("wrote", os.path.basename(out))

"""The build input for the game: canterlot_plan.json from the approved planner plan, at the game's scale.

    python tools/town_planner/canterlot/prepare_build.py [in=canterlot_planV10.json]

1. The whole plan grows by GROW about the centre plaza (2026-11-30: V5 halved the designer's V4, and in the game that
   was too small; 72.5% of V4 is the size wanted). Positions grow by GROW; river and bridge widths by WIDE; the sunken
   pieces' depths (the basins, the amphitheater, the balcony) by DEEP; wall heights, gates and the docks' levels stay.
2. The mountain's far marks are then drawn in (beyond R0 of the plaza distances shrink by K, eased over BLEND m):
   its footprint, the Mountain tier, the rebuilt area, the roads and the rivers' upper reaches. The city and the
   mountain round it stay exactly as drawn. build_mountain.py maps its summits the same way (`place`).
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV10.json")
DST = os.path.join(HERE, "canterlot_plan.json")
C = (822.07, -2268.85)          # the centre plaza
GROW, WIDE, DEEP = 1.45, 1.2, 1.2
R0, BLEND, K = 380.0 * GROW, 140.0, 0.62


def pull_r(r):
    """Distance from the plaza after the drawing in: unchanged to R0, then K per metre (eased over BLEND m)."""
    r = np.asarray(r, float)
    s = np.where(r < R0, 0.0, np.where(r < R0 + BLEND, (r - R0) ** 2 / (2 * BLEND), r - R0 - BLEND / 2))
    return r - (1 - K) * s


def pull(x, z):
    dx, dz = np.asarray(x, float) - C[0], np.asarray(z, float) - C[1]
    r = np.hypot(dx, dz); f = np.where(r > 1e-6, pull_r(r) / np.maximum(r, 1e-6), 1.0)
    return C[0] + dx * f, C[1] + dz * f


def grow(x, z):
    return C[0] + (np.asarray(x, float) - C[0]) * GROW, C[1] + (np.asarray(z, float) - C[1]) * GROW


def place(x, z):
    """A point of the planner's plan to the game: grown, then (far off) drawn in."""
    return pull(*grow(x, z))


if __name__ == "__main__":
    plan = json.load(open(SRC, encoding="utf-8"))

    def pts_grow(pts, width=False, far=False):
        a = np.array([q[:2] for q in pts], float)
        x, z = (place if far else grow)(a[:, 0], a[:, 1])
        out = []
        for xi, zi, q in zip(x, z, pts):
            rest = list(q[2:])
            if width and rest: rest[0] = round(float(rest[0]) * WIDE, 2)
            out.append([round(float(xi), 2), round(float(zi), 2)] + rest)
        return out

    before = max(np.hypot(*(np.array([q[:2] for q in plan["greens"][0]["points"]]) - C).T))
    for d in plan["districts"]:
        d["points"] = pts_grow(d["points"])
        if d.get("level", 0) < -6: d["level"] = round(d["level"] * DEEP)          # (the sunken pieces deeper)
        elif d.get("name", "").startswith("viewing") or (d.get("name") == "Cliff terrace"): d["level"] = round(d["level"] * DEEP)
        if d.get("rise"): d["rise"] = round(d["rise"] * GROW)
    for l in plan["lakes"]: l["points"] = pts_grow(l["points"])
    for w in plan["walls"]: w["points"] = pts_grow(w["points"])
    for r in plan["rivers"]:
        r["points"] = pts_grow(r["points"], width=True, far=True); r["width"] = round(float(r["width"]) * WIDE, 2)
    for key in ("greens", "tiers", "edges", "roads"):
        for item in plan.get(key, []):
            item["points"] = pts_grow(item["points"], far=True)
    for g in plan["gates"]:
        g["x"], g["z"] = [round(float(v), 2) for v in grow(g["x"], g["z"])]; g["width"] = round(float(g.get("width", 8)) * WIDE, 1)
    for t in plan["towers"]:
        t["x"], t["z"] = [round(float(v), 2) for v in grow(t["x"], t["z"])]; t["radius"] = round(float(t.get("radius", 5)) * WIDE, 1)
    for b in plan["bridges"]:
        b["a"] = [round(float(v), 2) for v in grow(*b["a"])]; b["b"] = [round(float(v), 2) for v in grow(*b["b"])]
        b["width"] = round(float(b.get("width", 8)) * WIDE, 1)
    for f in plan["falls"]:
        f["x"], f["z"] = [round(float(v), 2) for v in place(f["x"], f["z"])]
        if f.get("width"): f["width"] = round(float(f["width"]) * WIDE, 2)
    for dk in plan["docks"]:
        dk["x"], dk["z"] = [round(float(v), 2) for v in grow(dk["x"], dk["z"])]; dk["radius"] = round(dk["radius"] * GROW, 1)
    for n in plan.get("notes", []):
        n["x"], n["z"] = [round(float(v), 2) for v in grow(n["x"], n["z"])]
    after = max(np.hypot(*(np.array([q[:2] for q in plan["greens"][0]["points"]]) - C).T))
    fr = plan.get("frame") or {}
    fr["note"] = fr.get("note", "") + " Built for the game by prepare_build.py (grown x%.2f; the mountain drawn in beyond %.0f m)." % (GROW, R0)
    plan["frame"] = fr
    json.dump(plan, open(DST, "w", encoding="utf-8"), indent="\t")
    print("canterlot_plan.json from %s: grown x%.2f; the footprint reaches %.0f m from the plaza (was %.0f; x%.2f overall)"
          % (os.path.basename(SRC), GROW, after, before, after / before))
    cast = next(d for d in plan["districts"] if d["name"] == "Castle")
    a = np.array(cast["points"]); area = 0.5 * abs(np.sum(a[:, 0] * np.roll(a[:, 1], 1) - np.roll(a[:, 0], 1) * a[:, 1]))
    print("the castle's grounds: %.0f m2 (radius %.0f m); levels: %s" % (area, np.sqrt(area / np.pi),
          sorted({(d["name"][:14], d.get("level")) for d in plan["districts"] if d.get("level") is not None})))

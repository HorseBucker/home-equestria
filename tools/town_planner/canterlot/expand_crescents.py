"""Canterlot V6: the Inner (upper) and Lower crescents widened, so buildings fit after V5's halving.

    python tools/town_planner/canterlot/expand_crescents.py [in=canterlot_planV5.json]

Writes canterlot_planV6.json and the planner's starting plan (data/canterlot.js). It does not touch canterlot_plan.json
(what build_mountain.py builds): copy V6 over it once the layout is agreed.

A radial push out from the centre plaza, over the crescents' side of the city only (the west):
  r <= INNER_IN        nothing moves (the Centre and the channel round it)
  INNER_IN..INNER_OUT  stretched: the Inner crescent widens by GROW_INNER m
  INNER_OUT..LOWER_OUT stretched: the Lower crescent widens by GROW_LOWER m more
  beyond               moved out by the whole GROW_INNER + GROW_LOWER (the harbor's arms, the West Pool terrace, the
                       footprint's edge), easing back to nothing between FADE_FROM and FADE_TO m out
Round the plaza the push is full between the crescents' ends and eases to nothing at them (ANGLES), so the castle,
the North bank, the connector's root and the docks keep their places. Everything in the plan moves by the same rule
(districts, rivers, roads, bridges, falls, notes, the footprint, the rebuilt area): what touched stays touching.
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV5.json")
GROW_INNER, GROW_LOWER = 20.0, 20.0                # m each crescent widens by (at its middle)
INNER_IN, INNER_OUT, LOWER_OUT = 118.0, 149.0, 210.0   # m from the plaza: the crescents' bands (V5)
FADE_FROM, FADE_TO = 330.0, 450.0
ANGLES = (178.0, 198.0, 242.0, 262.0)              # degrees round the plaza (x east, z south): ease in, full, ease out


def smoothstep(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def grow(r):
    if r <= INNER_IN: return 0.0
    if r <= INNER_OUT: return GROW_INNER * (r - INNER_IN) / (INNER_OUT - INNER_IN)
    if r <= LOWER_OUT: return GROW_INNER + GROW_LOWER * (r - INNER_OUT) / (LOWER_OUT - INNER_OUT)
    return (GROW_INNER + GROW_LOWER) * (1 - smoothstep((r - FADE_FROM) / (FADE_TO - FADE_FROM)))


def weight(th):
    a0, a1, a2, a3 = ANGLES
    return smoothstep((th - a0) / (a1 - a0)) * (1 - smoothstep((th - a2) / (a3 - a2)))


plan = json.load(open(SRC, encoding="utf-8"))
C = np.array(plan["frame"]["origin"], float)


def push(x, z):
    dx, dz = x - C[0], z - C[1]
    r = math.hypot(dx, dz)
    if r < 1e-6: return x, z
    th = math.degrees(math.atan2(dz, dx)) % 360
    k = (r + grow(r) * weight(th)) / r
    return round(C[0] + dx * k, 2), round(C[1] + dz * k, 2)


# the push must never fold: r + grow(r) rising everywhere
rs = np.linspace(0, 600, 6001)
assert np.all(np.diff([r + grow(r) for r in rs]) > 0)


def walk(o, key=None):
    if isinstance(o, dict):
        if key in ("reference", "frame"): return
        if isinstance(o.get("x"), (int, float)) and isinstance(o.get("z"), (int, float)):
            o["x"], o["z"] = push(o["x"], o["z"])
        for k, v in o.items():
            if k in ("points", "a", "b") and isinstance(v, list):
                pts = v if k == "points" else [v]
                for p in pts:
                    if isinstance(p, list) and len(p) >= 2 and all(isinstance(c, (int, float)) for c in p[:2]):
                        p[0], p[1] = push(p[0], p[1])
            else:
                walk(v, k)
    elif isinstance(o, list):
        for v in o: walk(v, key)


area = lambda pts: 0.5 * abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1])))
before = {d["name"]: area(d["points"]) for d in plan["districts"] if "crescent" in d["name"].lower()}
walk(plan)
plan["frame"]["note"] = "origin: the centre plaza. V6: V5 with the Inner and Lower crescents widened (expand_crescents.py)."
for d in plan["districts"]:
    if d["name"] == "Inner crescent":
        d["note"] = "hugs the centre across the thin channel; two rows of houses either side of one street, bridged to the centre (V6: widened %d m)" % GROW_INNER
out = json.dumps(plan, indent="\t")
open(os.path.join(HERE, "canterlot_planV6.json"), "w", encoding="utf-8").write(out)

js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
head = text[:text.index("window.CANTERLOT = ")]
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
blue = json.loads(out); blue["reference"] = dict(blue.get("reference") or {}, opacity=0.5)
data["blueprint"] = blue
open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")

for d in plan["districts"]:
    if d["name"] in before:
        pts = d["points"]
        a = area(pts)
        r = [math.hypot(p[0] - C[0], p[1] - C[1]) for p in pts]
        print("%-16s %6.0f -> %6.0f m2 (x%.2f), %3.0f..%3.0f m from the plaza" % (d["name"], before[d["name"]], a, a / before[d["name"]], min(r), max(r)))
print("wrote canterlot_planV6.json, data/canterlot.js (canterlot_plan.json untouched)")

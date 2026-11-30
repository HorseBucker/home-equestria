"""Canterlot V6: one river between the Centre and the castle, not two.

    python tools/town_planner/canterlot/merge_castle_channel.py [plan=canterlot_planV6.json]

The designer drew the Castle Channel (round the Centre from the North River to the junction by the Royal Spillway) and
the West Channel (from that junction out to the West Pool) side by side along the gap between the Centre and the castle,
filling it in. It is meant to be one river. Here the Castle Channel runs down the middle of the gap to the junction, as
wide as the West Channel, and the West Channel branches off it where the gap ends (where the castle meets the Inner
crescent) and runs on to the West Pool as drawn. Rewrites the plan in place and the planner's starting plan.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
NAME = sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV6.json"
PARALLEL = 12.0                                   # m: a West Channel point this near the Castle Channel runs beside it

plan = json.load(open(os.path.join(HERE, NAME), encoding="utf-8"))
cc = next(r for r in plan["rivers"] if r["name"] == "Castle Channel")
wc = next(r for r in plan["rivers"] if r["name"] == "West Channel")
C = np.array([q[:2] for q in cc["points"]], float)
W = np.array([q[:2] for q in wc["points"]], float)


def nearest_on(pt, pl):
    a, b = pl[:-1], pl[1:]; v = b - a
    t = np.clip(((pt - a) * v).sum(1) / ((v * v).sum(1) + 1e-9), 0, 1)
    q = a + t[:, None] * v; d = np.hypot(*(q - pt).T); k = d.argmin()
    return q[k], d[k]


near = [nearest_on(q, C)[1] < PARALLEL for q in W]
n = 0
while n < len(W) and near[n]: n += 1                # West Channel points 0..n-1 run beside the Castle Channel
assert 2 <= n < len(W), "nothing to merge (already one river?)"
# the middle of the gap: halfway between the castle's and the Centre's outlines (junction outward)
ring = lambda name: (lambda a: np.vstack([a, a[:1]]))(np.array(next(d for d in plan["districts"] if d["name"] == name)["points"], float)[:, :2])
castle, centre = ring("Castle"), ring("Centre")
mid = []
for i in range(n):
    q = (W[i] + nearest_on(W[i], C)[0]) / 2
    for _ in range(4):                                # settle on the gap's centre line
        q = (nearest_on(q, castle)[0] + nearest_on(q, centre)[0]) / 2
    mid.append(q)
fork = mid[-1]
# the Castle Channel up to where the gap begins, then down its middle to the junction (its own end kept)
keep = [i for i in range(len(C)) if nearest_on(C[i], W[:n])[1] >= PARALLEL]
width = max(float(wc["width"]), float(cc["width"]))
tail = [m for m in mid[::-1]][:-1] + [C[-1]]
cc["points"] = [cc["points"][i] for i in keep] + [[round(float(x), 2), round(float(z), 2), width] for x, z in tail]
wc["points"] = [[round(float(fork[0]), 2), round(float(fork[1]), 2), float(wc["width"])]] + wc["points"][n:]
cc["note"] = "one river between the Centre and the castle (merge_castle_channel.py): the castle's moat on that side"
wc["note"] = "branches off the Castle Channel where the castle meets the Inner crescent, out to the West Pool"
out = json.dumps(plan, indent="\t")
open(os.path.join(HERE, NAME), "w", encoding="utf-8").write(out)

js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
head = text[:text.index("window.CANTERLOT = ")]
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
blue = json.loads(out); blue["reference"] = dict(blue.get("reference") or {}, opacity=0.5)
data["blueprint"] = blue
open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")
print("merged %d West Channel points into the Castle Channel (now %d points, %.1f m wide at the gap); fork at (%.1f, %.1f)"
      % (n, len(cc["points"]), width, fork[0], fork[1]))

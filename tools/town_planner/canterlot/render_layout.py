"""Canterlot layout sheet: the plan seated in its mountain, for review.

    python tools/town_planner/canterlot/render_layout.py [plan.json] [out.png] [--zoom]

Draws the mountain footprint (the green mark), the Mountain tier and the rebuilt area under the districts, the districts
on top with their levels (m above the centre plaza), the water, the docks, and hatches what projects over the drop
(the parts of the city outside the footprint). --zoom frames the city alone.
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
args = [a for a in sys.argv[1:] if not a.startswith("--")]
plan = json.load(open(args[0] if args else os.path.join(HERE, "canterlot_plan.json"), encoding="utf-8"))
OUT = args[1] if len(args) > 1 else os.path.join(HERE, "out", "layout.png")
ZOOM = "--zoom" in sys.argv
if ZOOM:
    xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
    X0, X1, Z0, Z1 = min(xs) - 60, max(xs) + 160, min(zs) - 60, max(zs) + 80
    S = 1500 / (X1 - X0)
else:
    pts = [p for g in plan["greens"] for p in g["points"]]
    X0, X1 = min(p[0] for p in pts) - 250, max(p[0] for p in pts) + 120
    Z0, Z1 = min(p[1] for p in pts) - 80, max(p[1] for p in pts) + 80
    S = 1300 / (X1 - X0)
W, H = int((X1 - X0) * S), int((Z1 - Z0) * S)
font = lambda n, b=False: ImageFont.truetype("C:/Windows/Fonts/" + ("arialbd.ttf" if b else "arial.ttf"), n)
uv = lambda p: ((p[0] - X0) * S, (p[1] - Z0) * S)
P = lambda pts: [uv(q) for q in pts]
im = Image.new("RGB", (W, H), (206, 222, 236)); d = ImageDraw.Draw(im, "RGBA")
step = 50 if ZOOM else 100
for x in range(int(X0 // step) * step, int(X1) + 1, step): d.line([uv((x, Z0)), uv((x, Z1))], fill=(255, 255, 255, 110))
for z in range(int(Z0 // step) * step, int(Z1) + 1, step): d.line([uv((X0, z)), uv((X1, z))], fill=(255, 255, 255, 110))
# the mountain under everything
for g in plan["greens"]: d.polygon(P(g["points"]), fill=(150, 140, 160, 255), outline=None)
for t in plan["tiers"]: d.polygon(P(t["points"]), fill=(112, 102, 124, 255))
for e in plan["edges"]: d.polygon(P(e["points"]), fill=(255, 255, 255, 28))
# districts on top, with their levels
order = sorted(plan["districts"], key=lambda q: q["name"] == "Sky Harbor")
for q in order:
    c = q.get("color") or "#ff8040"; c = tuple(int(c[i:i + 2], 16) for i in (1, 3, 5))
    d.polygon(P(q["points"]), fill=c + (235,), outline=(70, 55, 80))
for l in plan["lakes"]: d.polygon(P(l["points"]), fill=(52, 128, 220, 255))
for r in plan["rivers"]:
    pts = r["points"]
    for a, b in zip(pts, pts[1:]):
        w = (a[2] + b[2]) / 2 if len(a) > 2 and len(b) > 2 else float(r["width"])
        d.line([uv(a), uv(b)], fill=(52, 128, 220), width=max(1, int(round(w * S))))
        rr = w * S / 2; ub = uv(b)                            # round joints: a curved river draws smooth
        d.ellipse([ub[0] - rr, ub[1] - rr, ub[0] + rr, ub[1] + rr], fill=(52, 128, 220))
for b in plan["bridges"]: d.line([uv(b["a"]), uv(b["b"])], fill=(250, 248, 240), width=max(2, int(float(b["width"]) * S * 0.6)))
for r in plan["roads"]: d.line(P(r["points"]), fill=(130, 95, 50), width=max(2, int(float(r["width"]) * S)))
# what projects: city outside the footprint, hatched
gx0, gz0 = int(X0), int(Z0); nx, nz = int(X1 - X0) + 1, int(Z1 - Z0) + 1
m = lambda polys: [cv2.fillPoly(a := np.zeros((nz, nx), np.uint8), [np.array([[p[0] - gx0, p[1] - gz0] for p in q], np.int32) for q in polys], 1), a][1]
city = m([q["points"] for q in plan["districts"]]); foot = m([g["points"] for g in plan["greens"]])
proj = (city > 0) & (foot == 0)
hatch = Image.new("RGBA", (W, H), (0, 0, 0, 0)); hd = ImageDraw.Draw(hatch)
for k in range(-H, W, 9): hd.line([(k, H), (k + H, 0)], fill=(120, 20, 40, 150), width=2)
pm = cv2.resize(proj.astype(np.uint8) * 255, (W, H), interpolation=cv2.INTER_NEAREST)
im.paste(hatch, (0, 0), Image.fromarray(pm).point(lambda v: 255 if v else 0).convert("L") if pm.any() else None)
d = ImageDraw.Draw(im, "RGBA")
# the footprint's edge and the rebuilt area's, on top
for g in plan["greens"]: d.line(P(g["points"] + g["points"][:1]), fill=(40, 30, 50), width=3)
for e in plan["edges"]:
    pts = P(e["points"] + e["points"][:1])
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b); n = max(1, int(L / 12))
        for k in range(0, n, 2): d.line([(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n), (a[0] + (b[0] - a[0]) * (k + 1) / n, a[1] + (b[1] - a[1]) * (k + 1) / n)], fill=(230, 40, 40), width=2)
for dk in plan.get("docks", []):
    u = uv((dk["x"], dk["z"])); r = dk["radius"] * S
    d.ellipse([u[0] - r, u[1] - r, u[0] + r, u[1] + r], outline=(20, 60, 120), width=2)
    d.text((u[0] - 14, u[1] - 7), "%+d" % dk["level"], fill=(20, 40, 90), font=font(13, True))
for f in plan["falls"]:
    u = uv((f["x"], f["z"])); d.ellipse([u[0] - 4, u[1] - 4, u[0] + 4, u[1] + 4], fill=(255, 255, 255), outline=(20, 60, 140))
    if ZOOM: d.text((u[0] + 6, u[1] - 6), f["name"], fill=(10, 40, 110), font=font(12))
for q in plan["districts"]:
    if q["name"] == "Sky Harbor": continue
    xs = [p[0] for p in q["points"]]; zs = [p[1] for p in q["points"]]
    c = uv((sum(xs) / len(xs), sum(zs) / len(zs)))
    lv = q.get("level")
    txt = q["name"].replace(", connected to south district", "").replace("Inner Crescent sky harbor connector", "connector")
    if lv is not None: txt += "\n%+d m" % lv + (" to %+d" % (lv + q["rise"]) if q.get("rise") else "")
    if ZOOM or q["name"] in ("Centre", "Castle", "South city"):
        d.multiline_text((c[0] - 30, c[1] - 10), txt, fill=(25, 15, 35), font=font(13 if ZOOM else 11, True), align="center")
# legend and scale
lx, ly = 12, H - 120
d.rectangle([lx - 6, ly - 8, lx + 420, H - 8], fill=(255, 255, 255, 215))
items = [((150, 140, 160), "the mountain (footprint: the green mark)"), ((112, 102, 124), "Mountain tier: the steep cliff behind the city"),
         ((120, 20, 40), "hatched: projects over the drop (no rock below)"), ((230, 40, 40), "dashed: rebuilt area, slopes into the mountain")]
for k, (c, t) in enumerate(items):
    d.rectangle([lx, ly + k * 22, lx + 16, ly + k * 22 + 14], fill=c); d.text((lx + 24, ly + k * 22), t, fill=(20, 20, 20), font=font(13))
bar = 200 if ZOOM else 500
d.line([uv((X1 - bar - 30, Z1 - 25)), uv((X1 - 30, Z1 - 25))], fill=(20, 20, 20), width=4)
u = uv((X1 - bar - 30, Z1 - 25)); d.text((u[0], u[1] - 20), "%d m" % bar, fill=(20, 20, 20), font=font(14, True))
d.text((12, 10), "Canterlot %s: levels in m above the centre plaza; grid %d m" % (("V6" if "V6" in (plan.get("frame") or {}).get("note", "") else "V5" if plan.get("docks") else ""), step), fill=(20, 20, 20), font=font(15, True))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
im.save(OUT); print(OUT, W, H)

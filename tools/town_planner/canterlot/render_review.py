"""Review sheets for the Canterlot plan: what a critic needs to judge it against the painting.

    python tools/town_planner/canterlot/render_review.py [plan=canterlot_planV6.json] [prefix=out/review]

  <prefix>_overlay.png   the plan's outlines and rivers over the straightened painting, as the planner places it
  <prefix>_castle.png    the castle, its moat, the branches and the two basins, close up (grid 25 m)
  <prefix>_ring.png      the Centre and its ring river (grid 25 m)
  <prefix>_stats.txt     district areas and sizes, river widths, the castle's and Centre's circles, gaps and overlaps
(and render_layout.py's sheets: <prefix>_layout.png, <prefix>_layout_city.png)
"""
import json
import math
import os
import subprocess
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PLAN = os.path.join(HERE, sys.argv[1] if len(sys.argv) > 1 else "canterlot_planV6.json")
PRE = os.path.join(HERE, sys.argv[2] if len(sys.argv) > 2 else "out/review")
plan = json.load(open(PLAN, encoding="utf-8"))
font = lambda n, b=False: ImageFont.truetype("C:/Windows/Fonts/" + ("arialbd.ttf" if b else "arial.ttf"), n)
t = open(os.path.join(HERE, "data", "canterlot.js"), encoding="utf-8").read()
refs = json.loads(t[t.index("window.CANTERLOT = ") + 19:].rstrip().rstrip(";"))["references"]


def colour(q):
    c = q.get("color") or "#ff8040"
    return tuple(int(c[i:i + 2], 16) for i in (1, 3, 5))


def draw_plan(d, uv, S, fill=True, label=True):
    for g in plan["greens"]:
        d.line([uv(p) for p in g["points"]] + [uv(g["points"][0])], fill=(60, 40, 70, 255), width=2)
    for q in sorted(plan["districts"], key=lambda q: q["name"] == "Sky Harbor"):
        P = [uv(p) for p in q["points"]]
        if fill: d.polygon(P, fill=colour(q) + (235,), outline=(70, 55, 80, 255))
        else: d.line(P + [P[0]], fill=(255, 255, 255, 255), width=2)
    for l in plan["lakes"]:
        d.polygon([uv(p) for p in l["points"]], fill=(52, 128, 220, 255 if fill else 120), outline=(10, 40, 120, 255))
    for r in plan["rivers"]:
        pts = r["points"]
        for a, b in zip(pts, pts[1:]):
            w = (a[2] + b[2]) / 2 if len(a) > 2 and len(b) > 2 else float(r["width"])
            d.line([uv(a), uv(b)], fill=(52, 128, 220, 255 if fill else 170), width=max(1, int(round(w * S))))
            rr = w * S / 2; ub = uv(b)
            d.ellipse([ub[0] - rr, ub[1] - rr, ub[0] + rr, ub[1] + rr], fill=(52, 128, 220, 255 if fill else 170))
    for b in plan["bridges"]:
        d.line([uv(b["a"]), uv(b["b"])], fill=(250, 248, 240, 255), width=max(2, int(float(b["width"]) * S * 0.6)))
    for w in plan.get("walls", []):                       # walls: crenellated red, plain dark, balustrade grey
        col = {"crenellated": (200, 30, 30, 255), "plain": (40, 30, 40, 255)}.get(w.get("style"), (120, 120, 130, 255))
        P = [uv(p) for p in w["points"]] + ([uv(w["points"][0])] if w.get("closed") else [])
        d.line(P, fill=col, width=max(2, int(round(float(w.get("thickness", 1)) * S))))
    for g in plan.get("gates", []):
        u_ = uv((g["x"], g["z"])); d.rectangle([u_[0] - 5, u_[1] - 5, u_[0] + 5, u_[1] + 5], fill=(255, 200, 0, 255), outline=(0, 0, 0, 255))
    for f in plan["falls"]:
        u_ = uv((f["x"], f["z"])); d.ellipse([u_[0] - 4, u_[1] - 4, u_[0] + 4, u_[1] + 4], fill=(255, 255, 255, 255), outline=(0, 0, 0, 255))
    if label:
        for q in plan["districts"]:
            if q["name"] == "Sky Harbor": continue
            c = np.array(q["points"], float)[:, :2].mean(0)
            d.text(uv(c), "%s %+d" % (q["name"][:22], q.get("level", 0)), fill=(20, 10, 30, 255), font=font(12, True))
        for r in plan["rivers"]:
            if not r.get("name"): continue
            q = r["points"][len(r["points"]) // 2]
            d.text(uv(q), r["name"], fill=(0, 20, 110, 255), font=font(11))


def sheet(out, x0, x1, z0, z1, px=1400, grid=25):
    S = px / (x1 - x0)
    im = Image.new("RGB", (px, int((z1 - z0) * S)), (206, 222, 236)); d = ImageDraw.Draw(im, "RGBA")
    uv = lambda p: ((p[0] - x0) * S, (p[1] - z0) * S)
    for g in plan["greens"]: d.polygon([uv(p) for p in g["points"]], fill=(150, 140, 160, 255))
    for x in range(int(x0 // grid) * grid, int(x1) + 1, grid): d.line([uv((x, z0)), uv((x, z1))], fill=(255, 255, 255, 90))
    for z in range(int(z0 // grid) * grid, int(z1) + 1, grid): d.line([uv((x0, z)), uv((x1, z))], fill=(255, 255, 255, 90))
    draw_plan(d, uv, S)
    d.text((8, 8), "%s  grid %d m" % (os.path.basename(PLAN), grid), fill=(0, 0, 0), font=font(14, True))
    im.save(out)


# ---- over the painting ----
ref = refs["painting"]
img = Image.open(os.path.join(HERE, "data", "painting_topdown.jpg")).convert("RGB")
mpp = ref["width"] / img.width
RX0, RZ0 = ref["x"] - ref["width"] / 2, ref["z"] - img.height * mpp / 2
xs = [p[0] for q in plan["districts"] for p in q["points"]]; zs = [p[1] for q in plan["districts"] for p in q["points"]]
x0, x1, z0, z1 = min(xs) - 80, max(xs) + 80, min(zs) - 80, max(zs) + 80
crop = img.crop((int((x0 - RX0) / mpp), int((z0 - RZ0) / mpp), int((x1 - RX0) / mpp), int((z1 - RZ0) / mpp)))
S = 1600 / (x1 - x0)
crop = crop.resize((1600, int((z1 - z0) * S)))
over = Image.new("RGBA", crop.size, (0, 0, 0, 0)); d = ImageDraw.Draw(over)
draw_plan(d, lambda p: ((p[0] - x0) * S, (p[1] - z0) * S), S, fill=False, label=False)
side = Image.new("RGB", (crop.width * 2 + 10, crop.height), (255, 255, 255))
side.paste(crop, (0, 0)); comp = crop.convert("RGBA"); comp.alpha_composite(over); side.paste(comp.convert("RGB"), (crop.width + 10, 0))
side.save(PRE + "_overlay.png")

# ---- close-ups ----
castle = next(q for q in plan["districts"] if q["name"] == "Castle")
cp = np.array(castle["points"], float)[:, :2]; ccen = cp.mean(0)
sheet(PRE + "_castle.png", ccen[0] - 150, ccen[0] + 180, ccen[1] - 160, ccen[1] + 150)
centre = next(q for q in plan["districts"] if q["name"] == "Centre")
ep = np.array(centre["points"], float)[:, :2]; ecen = ep.mean(0)
sheet(PRE + "_ring.png", ecen[0] - 170, ecen[0] + 170, ecen[1] - 170, ecen[1] + 170)
subprocess.run([sys.executable, os.path.join(HERE, "render_layout.py"), PLAN, PRE + "_layout_city.png", "--zoom"], check=True, capture_output=True)
subprocess.run([sys.executable, os.path.join(HERE, "render_layout.py"), PLAN, PRE + "_layout.png"], check=True, capture_output=True)

# ---- numbers ----
area = lambda pts: 0.5 * abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1])))
L = []


def circ(pts):
    A = np.c_[2 * pts, np.ones(len(pts))]; s = np.linalg.lstsq(A, (pts ** 2).sum(1), rcond=None)[0]
    c = s[:2]; r = math.sqrt(s[2] + c @ c); return c, r, np.abs(np.hypot(*(pts - c).T) - r).max()


for nm, pts in (("Castle", cp), ("Centre", ep)):
    c, r, e = circ(pts); L.append("%s: circle centre (%.1f, %.1f), radius %.1f m, worst deviation %.2f m, %d points" % (nm, c[0], c[1], r, e, len(pts)))
L.append("")
L.append("districts (area m2, bbox m, level, points):")
for q in plan["districts"]:
    p = np.array(q["points"], float)[:, :2]; b = p.max(0) - p.min(0)
    L.append("  %-42s %8.0f  %4.0f x %4.0f  %+4s  %d" % (q["name"][:42], area([list(x) for x in p]), b[0], b[1], q.get("level", ""), len(p)))
L.append("")
L.append("rivers (width min..max m, length m, points):")
for r in plan["rivers"]:
    pts = np.array([q[:2] for q in r["points"]], float)
    ws = [q[2] if len(q) > 2 else r["width"] for q in r["points"]]
    L.append("  %-26s %5.1f..%5.1f  %6.0f  %d   (field width %s)" % (r.get("name") or "(unnamed)", min(ws), max(ws), np.hypot(*np.diff(pts, axis=0).T).sum(), len(pts), r.get("width")))
L.append("")
# overlaps between districts (m2), on a 0.5 m raster
Q = 0.5
allp = np.vstack([np.array(q["points"], float)[:, :2] for q in plan["districts"]])
X0, Z0 = allp.min(0) - 5; X1, Z1 = allp.max(0) + 5
W, H = int((X1 - X0) / Q) + 1, int((Z1 - Z0) / Q) + 1
masks = []
for q in plan["districts"]:
    m = np.zeros((H, W), np.uint8); cv2.fillPoly(m, [np.round((np.array(q["points"], float)[:, :2] - [X0, Z0]) / Q).astype(np.int32)], 1)
    masks.append(cv2.erode(m, np.ones((3, 3), np.uint8)))      # a shared edge is not an overlap: only > 0.5 m deep counts
L.append("district overlaps (more than 0.5 m deep, > 2 m2):")
for i in range(len(masks)):
    for j in range(i + 1, len(masks)):
        o = (masks[i] & masks[j]).sum() * Q * Q
        if o > 2: L.append("  %s / %s: %.0f m2" % (plan["districts"][i]["name"], plan["districts"][j]["name"], o))
open(PRE + "_stats.txt", "w", encoding="utf-8").write("\n".join(L) + "\n")
print("\n".join(L))

# ---- holes and seams: ground that is no district, no river and no lake, enclosed by them or a thin strip between two
cover = np.zeros((H, W), np.uint8)
for q in plan["districts"]:
    cv2.fillPoly(cover, [np.round((np.array(q["points"], float)[:, :2] - [X0, Z0]) / Q).astype(np.int32)], 1)
for l in plan["lakes"]:
    cv2.fillPoly(cover, [np.round((np.array(l["points"], float)[:, :2] - [X0, Z0]) / Q).astype(np.int32)], 1)
for r in plan["rivers"]:
    pts = r["points"]
    for a, b in zip(pts, pts[1:]):
        w = ((a[2] if len(a) > 2 else r["width"]) + (b[2] if len(b) > 2 else r["width"])) / 2
        pa = tuple(np.round((np.array(a[:2]) - [X0, Z0]) / Q).astype(int)); pb = tuple(np.round((np.array(b[:2]) - [X0, Z0]) / Q).astype(int))
        cv2.line(cover, pa, pb, 1, max(1, int(round(w / Q))))
empty = (cover == 0).astype(np.uint8)
n, cc = cv2.connectedComponents(empty, connectivity=4)
border = set(np.unique(np.concatenate([cc[0], cc[-1], cc[:, 0], cc[:, -1]])))
L2 = ["", "enclosed holes (> 2 m2):"]
for i in range(1, n):
    if i in border: continue
    m = cc == i; a = m.sum() * Q * Q
    if a > 2:
        ys, xs = np.nonzero(m); L2.append("  %.0f m2 at (%.0f, %.0f)" % (a, X0 + xs.mean() * Q, Z0 + ys.mean() * Q))
# thin open seams: empty cells closed off by a 3 m closing of the cover
seam = (cv2.morphologyEx(cover, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (13, 13))) > 0) & (cover == 0)
n, cs_ = cv2.connectedComponents(seam.astype(np.uint8), connectivity=8)
L2.append("open seams and wedges narrower than ~3 m (> 2 m2):")
for i in range(1, n):
    m = cs_ == i; a = m.sum() * Q * Q
    if a > 2:
        ys, xs = np.nonzero(m); L2.append("  %.0f m2 at (%.0f, %.0f)" % (a, X0 + xs.mean() * Q, Z0 + ys.mean() * Q))
open(PRE + "_stats.txt", "a", encoding="utf-8").write("\n".join(L2) + "\n")
print("\n".join(L2))

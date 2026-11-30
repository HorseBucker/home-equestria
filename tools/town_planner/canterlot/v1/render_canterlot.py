"""Canterlot blueprint pictures: draws a Canterlot plan top-down, coloured by elevation tier.

    python tools/town_planner/canterlot/render_canterlot.py [plan.json]

Plan defaults to canterlot_plan.json beside this script (save the planner's Canterlot tab over it to redraw). Writes:
  blueprint.png          for review: the plan with a legend, the tiers' heights, a scale and each district's estimate
  blueprint_overlay.png  the plan alone on a clear background, laid over the planner (Official map -> Blueprint diagram)
Both are 0.5 m per pixel over the plan's frame.bounds. Also prints how many buildings each district holds at High
density (its open ground, less streets, plazas, parks, water and landmarks, times coverage over ground per building).
"""
import json
import math
import os
import random
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
RES = 0.5                     # metres per pixel
FONTS = "C:/Windows/Fonts/"


def font(size, bold=False):
    for name in (("arialbd.ttf" if bold else "arial.ttf"), "DejaVuSans.ttf"):
        try: return ImageFont.truetype(FONTS + name if os.path.exists(FONTS + name) else name, size)
        except OSError: pass
    return ImageFont.load_default()


def hexcolour(h, alpha=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), alpha)


ROAD = {"avenue": (182, 174, 160), "street": (198, 191, 177), "lane": (214, 207, 192), "path": (232, 220, 192), "trail": (184, 157, 106)}
SIDEWALK = (246, 242, 233)
WATER = (64, 146, 214)
CANAL_EDGE = (236, 232, 222)
STONE = (238, 234, 226)
WALL = (92, 84, 104)
HEDGE = (38, 102, 44)
TOWER = (108, 76, 143)
GATE = (222, 170, 40)
SITE = (176, 120, 222)
DISTRICT = (120, 40, 90)


class Canvas:
    def __init__(self, bounds):
        self.x0, self.x1, self.z0, self.z1 = bounds
        self.w = int(round((self.x1 - self.x0) / RES)); self.h = int(round((self.z1 - self.z0) / RES))
        self.img = np.zeros((self.h, self.w, 4), np.uint8)

    def px(self, points):
        return np.array([[(p[0] - self.x0) / RES * 8, (p[1] - self.z0) / RES * 8] for p in points], np.int32)

    def poly(self, points, colour, outline=None, thick=1):
        pts = self.px(points)
        cv2.fillPoly(self.img, [pts], colour, cv2.LINE_AA, shift=3)
        if outline: cv2.polylines(self.img, [pts], True, outline, thick, cv2.LINE_AA, shift=3)

    def line(self, points, colour, width_m, closed=False, min_px=1):
        t = max(min_px, int(round(width_m / RES)))
        cv2.polylines(self.img, [self.px(points)], closed, colour, t, cv2.LINE_AA, shift=3)

    def dot(self, p, r_m, colour, outline=None, min_px=2):
        c = tuple(int(v) for v in self.px([p])[0])
        r = max(min_px, int(round(r_m / RES))) * 8
        cv2.circle(self.img, c, r, colour, -1, cv2.LINE_AA, shift=3)
        if outline: cv2.circle(self.img, c, r, outline, 2, cv2.LINE_AA, shift=3)

    def blend(self, layer, alpha):
        a = (layer[..., 3:4].astype(np.float32) / 255.0) * alpha
        self.img[..., :3] = (self.img[..., :3] * (1 - a) + layer[..., :3] * a).astype(np.uint8)
        self.img[..., 3] = np.maximum(self.img[..., 3], (layer[..., 3] * alpha).astype(np.uint8))


def dashed(canvas, points, colour, width_px, dash_m=8, gap_m=6, closed=False):
    pts = list(points) + ([points[0]] if closed else [])
    on, left = True, dash_m
    for a, b in zip(pts, pts[1:]):
        length = math.hypot(b[0] - a[0], b[1] - a[1]); t = 0.0
        while t < length:
            step = min(left, length - t)
            p = (a[0] + (b[0] - a[0]) * t / length, a[1] + (b[1] - a[1]) * t / length)
            q = (a[0] + (b[0] - a[0]) * (t + step) / length, a[1] + (b[1] - a[1]) * (t + step) / length)
            if on: cv2.line(canvas.img, tuple(int(v) for v in canvas.px([p])[0]), tuple(int(v) for v in canvas.px([q])[0]), colour, width_px, cv2.LINE_AA, shift=3)
            t += step; left -= step
            if left <= 1e-6: on = not on; left = dash_m if on else gap_m


def along(points, spacing):
    """Points every `spacing` metres along a polyline, with the direction there."""
    out, carry = [], 0.0
    for a, b in zip(points, points[1:]):
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        if length == 0: continue
        ux, uz = (b[0] - a[0]) / length, (b[1] - a[1]) / length
        t = carry
        while t < length:
            out.append(((a[0] + ux * t, a[1] + uz * t), (ux, uz))); t += spacing
        carry = t - length
    return out


def centroid(points):
    xs = [p[0] for p in points]; zs = [p[1] for p in points]
    return (sum(xs) / len(xs), sum(zs) / len(zs))


def inside(points, x, z):
    hit = False
    for i in range(len(points)):
        a, b = points[i], points[i - 1]
        if (a[1] > z) != (b[1] > z) and x < (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) + a[0]: hit = not hit
    return hit


def draw_plan(plan, canvas, review):
    # tiers, in the plan's order (the later one is on top where they overlap)
    for t in plan["tiers"]:
        colour = hexcolour(t.get("color", "#dddddd"))
        canvas.poly(t["points"], colour, tuple(int(c * 0.72) for c in colour[:3]) + (255,), 2)
    # trees: dots, thicker where the woods are denser
    density = {"scattered": 0.0012, "sparse": 0.0026, "medium": 0.006, "dense": 0.011, "forest": 0.016}
    rng = random.Random(7)
    for wood in plan["woods"]:
        pts = wood["points"]; xs = [p[0] for p in pts]; zs = [p[1] for p in pts]
        area = (max(xs) - min(xs)) * (max(zs) - min(zs))
        blossom = "lossom" in wood.get("name", "")
        for _ in range(int(area * density.get(wood["density"], 0.004))):
            x, z = rng.uniform(min(xs), max(xs)), rng.uniform(min(zs), max(zs))
            if inside(pts, x, z):
                canvas.dot((x, z), rng.uniform(2.2, 3.6), (232, 150, 190, 255) if blossom and rng.random() < 0.7 else (58, 120, 62, 255), min_px=2)
    for g in plan["greens"]: canvas.poly(g["points"], (140, 196, 112, 255), (88, 140, 70, 255), 2)
    for g in plan["grounds"]: canvas.poly(g["points"], STONE + (255,), (170, 162, 148, 255), 2)
    for l in plan["lakes"]: canvas.poly(l["points"], WATER + (255,), (36, 96, 170, 255), 3)
    for r in plan["rivers"]:
        if r.get("canal"): canvas.line(r["points"], CANAL_EDGE + (255,), r["width"] + 3, closed=False)
        canvas.line(r["points"], WATER + (255,), r["width"])
    for r in plan["roads"]:
        if r.get("sidewalk"): canvas.line(r["points"], SIDEWALK + (255,), r["width"] + 2 * r["sidewalk"])
    for r in plan["roads"]:
        colour = ROAD.get(r["type"], ROAD["street"])
        if r["type"] == "trail":
            dashed(canvas, r["points"], colour + (255,), max(3, int(r["width"] / RES)), 5, 3)
        else:
            canvas.line(r["points"], colour + (255,), r["width"])
    for b in plan["bridges"]:
        canvas.line([b["a"], b["b"]], (120, 110, 100, 255), b["width"] + 1.6)
        canvas.line([b["a"], b["b"]], (250, 247, 240, 255), b["width"])
    for h in plan["hedges"]: canvas.line(h["points"], HEDGE + (255,), max(1.2, h.get("width", 1)), min_px=3)
    for wl in plan["walls"]:
        pts = wl["points"]; closed = wl.get("closed", False)
        if wl["style"] == "balustrade":
            canvas.line(pts, (250, 250, 250, 255), 1.6, closed, min_px=3)
            canvas.line(pts, (150, 140, 120, 255), 0.6, closed, min_px=1)
        elif wl["style"] == "crenellated":
            canvas.line(pts, WALL + (255,), wl.get("thickness", 2.5) + 0.5, closed, min_px=4)
            for p, (ux, uz) in along(pts + ([pts[0]] if closed else []), 4.0):
                q = (p[0] - uz * 1.8, p[1] + ux * 1.8)
                canvas.poly([(q[0] - ux * 0.9 - uz * 0.9, q[1] - uz * 0.9 + ux * 0.9), (q[0] + ux * 0.9 - uz * 0.9, q[1] + uz * 0.9 + ux * 0.9),
                             (q[0] + ux * 0.9 + uz * 0.9, q[1] + uz * 0.9 - ux * 0.9), (q[0] - ux * 0.9 + uz * 0.9, q[1] - uz * 0.9 - ux * 0.9)], WALL + (255,))
        else:
            canvas.line(pts, WALL + (255,), wl.get("thickness", 1.2) + 0.5, closed, min_px=3)
    for s in plan["sites"]:
        canvas.poly(s["points"], SITE + (235,), (96, 50, 140, 255), 3)
    for t in plan["towers"]:
        if t.get("shape") == "square":
            r = t["radius"]; canvas.poly([(t["x"] - r, t["z"] - r), (t["x"] + r, t["z"] - r), (t["x"] + r, t["z"] + r), (t["x"] - r, t["z"] + r)], TOWER + (255,), (40, 24, 60, 255), 2)
        else:
            canvas.dot((t["x"], t["z"]), t["radius"], TOWER + (255,), (40, 24, 60, 255))
        cap = {"spire": (242, 196, 70, 255), "dome": (190, 220, 245, 255), "crenellated": (200, 190, 210, 255)}.get(t.get("roof"), (255, 255, 255, 255))
        canvas.dot((t["x"], t["z"]), t["radius"] * 0.4, cap, min_px=2)
    for g in plan["gates"]:
        yaw = g["yaw"]; fx, fz = math.sin(yaw), math.cos(yaw); rx, rz = fz, -fx
        hw, hd = g["width"] / 2 + 1.5, 2.2
        canvas.poly([(g["x"] - rx * hw - fx * hd, g["z"] - rz * hw - fz * hd), (g["x"] + rx * hw - fx * hd, g["z"] + rz * hw - fz * hd),
                     (g["x"] + rx * hw + fx * hd, g["z"] + rz * hw + fz * hd), (g["x"] - rx * hw + fx * hd, g["z"] - rz * hw + fz * hd)], GATE + (255,), (120, 84, 10, 255), 2)
    for f in plan["falls"]:
        yaw = f["yaw"]; fx, fz = math.sin(yaw), math.cos(yaw); rx, rz = fz, -fx
        for k in range(3):
            c = (f["x"] + fx * k * 4.5, f["z"] + fz * k * 4.5); hw = f["width"] / 2
            canvas.line([(c[0] - rx * hw, c[1] - rz * hw), (c[0] + fx * 4, c[1] + fz * 4), (c[0] + rx * hw, c[1] + rz * hw)], (235, 248, 255, 255), 1.6, min_px=3)
    for r in plan["railways"]:
        pts, hs = r["points"], r.get("heights", [0] * len(r["points"]))
        for i in range(1, len(pts)):
            under = min(hs[i - 1], hs[i]) < -3
            if under: dashed(canvas, [pts[i - 1], pts[i]], (120, 70, 40, 255), 5, 3, 3)
            else: canvas.line([pts[i - 1], pts[i]], (110, 64, 34, 255), 3.2)
    for a in plan.get("anchors", []):
        canvas.dot((a["x"], a["z"]), 4.5, (230, 50, 60, 255), (255, 255, 255, 255))
    for d in plan["districts"]:
        dashed(canvas, d["points"], DISTRICT + (230,), 5 if review else 4, 10, 7, closed=True)


def labels(plan, canvas, review):
    """Text drawn with PIL over the canvas."""
    image = Image.fromarray(canvas.img, "RGBA")
    draw = ImageDraw.Draw(image)
    to = lambda p: ((p[0] - canvas.x0) / RES, (p[1] - canvas.z0) / RES)

    def text(p, s, size, fill, bold=False, anchor="mm", halo=(255, 255, 255, 235)):
        draw.text(to(p), s, font=font(size, bold), fill=fill, anchor=anchor, stroke_width=max(2, size // 9), stroke_fill=halo)

    tiers = {t["name"]: t for t in plan["tiers"]}
    seen = set()
    for d in plan["districts"]:
        c = centroid(d["points"])
        if d["name"] == "Outer Ring": c = (c[0] + 0, c[1] - 152)
        if d["name"] == "Crown Quarter": c = (c[0], c[1] - 72)
        if d["name"] == "Highmeadow": c = (c[0] + 30, c[1] - 30)
        t = next((u for u in plan["tiers"] if u["name"] == d["tier"] and str(u.get("note", "")).startswith(d["name"])), tiers.get(d["tier"], {}))
        heights = ("%+g" % t["height"]) + (" to %+g" % t["top"] if "top" in t else "") + " m" if t else ""
        if d["tier"] == "Cliff Terraces":
            r = max(abs(p[1] - c[1]) for p in d["points"])
            text((c[0], c[1] + r + 9), d["name"], 19, (70, 20, 60, 255), True)
            text((c[0], c[1] + r + 20), heights, 16, (70, 20, 60, 255))
            continue
        if d["name"] == "Sky Harbor": c = (c[0] - 60, c[1] - 150)
        text(c, d["name"].upper(), 30, (70, 20, 60, 255), True)
        if heights and d["name"] not in seen: text((c[0], c[1] + 14), heights, 22, (70, 20, 60, 255))
        seen.add(d["name"])
    for s in plan["sites"]:
        size = 26 if s["kind"] == "landmark" else 20
        name = s["name"]
        if name in ("Sun and Moon Fountain", "Amphitheatre"): continue
        off = 0 if s.get("width", 0) > 30 else -(s.get("depth", 10) / 2 + 6)
        text((s["x"], s["z"] + off), name, size, (60, 20, 90, 255), s["kind"] == "landmark")
    big = {"Station Avenue", "Theatre Avenue", "Royal Mile", "Harbor Avenue", "Falls Avenue", "Crown Circle", "Middle Circle",
           "Low Circle", "Market Row", "Summit Trail", "North Road", "Blossom Road", "Lantern Street", "Rampart Promenade", "Edge Promenade"}
    done = set()
    for r in plan["roads"]:
        if r["name"] in big and r["name"] not in done and review:
            pts = r["points"]; i = len(pts) // 2
            p = pts[i] if len(pts) > 2 else (pts[0][0] + (pts[1][0] - pts[0][0]) * 0.74, pts[0][1] + (pts[1][1] - pts[0][1]) * 0.74)
            if r["name"] == "Rampart Promenade": p = pts[len(pts) * 5 // 8]
            text(p, r["name"], 18, (60, 52, 40, 255), False, halo=(246, 242, 233, 230)); done.add(r["name"])
    for w in plan["rivers"] + plan["lakes"]:
        pts = w["points"]; p = centroid(pts) if w in plan["lakes"] else pts[len(pts) // 3]
        if w["name"] == "Ring Canal": p = pts[len(pts) * 3 // 8]
        text(p, w["name"], 18, (20, 70, 140, 255), False, halo=(225, 240, 252, 230))
    if review:
        for f in plan["falls"]:
            if "Weir" in f["name"]: continue
            text((f["x"] + 6, f["z"] - 12), "%s (%d m)" % (f["name"], f["drop"]), 17, (20, 70, 140, 255), False, "lm", (225, 240, 252, 230))
        for g in plan["gates"]:
            text((g["x"] + math.sin(g["yaw"]) * 10, g["z"] + math.cos(g["yaw"]) * 10), g["name"], 16, (110, 70, 0, 255))
        for n in plan["notes"]:
            draw.ellipse([to((n["x"] - 3, n["z"] - 3)), to((n["x"] + 3, n["z"] + 3))], fill=(255, 90, 160, 255))
            text((n["x"] + 6, n["z"]), n["text"], 16, (150, 20, 80, 255), False, "lm")
        for a in plan.get("anchors", []):
            text((a["x"] + 8, a["z"] + 10), a["label"], 18, (170, 20, 30, 255), True, "lm")
        for t in plan["towers"]:
            if t["name"] in ("Highmeadow Observatory", "Harbor Beacon"):
                text((t["x"], t["z"] - t["radius"] - 9), t["name"], 18, (60, 20, 90, 255), True)
    return image


def capacity(plan, bounds):
    """Buildings each district holds at High density, from its open ground."""
    step = 2.0
    x0, x1, z0, z1 = bounds
    w, h = int((x1 - x0) / step), int((z1 - z0) / step)
    px = lambda pts: np.array([[(p[0] - x0) / step, (p[1] - z0) / step] for p in pts], np.int32)
    owner = np.full((h, w), -1, np.int32)
    for i, d in enumerate(plan["districts"]):
        m = np.zeros((h, w), np.uint8); cv2.fillPoly(m, [px(d["points"])], 1); owner[m > 0] = i
    blocked = np.zeros((h, w), np.uint8)
    for r in plan["roads"]: cv2.polylines(blocked, [px(r["points"])], False, 1, max(1, int(round((r["width"] + 2 * r.get("sidewalk", 0)) / step))))
    for r in plan["rivers"]: cv2.polylines(blocked, [px(r["points"])], False, 1, max(1, int(round((r["width"] + 6) / step))))
    for kind in ("grounds", "greens", "lakes", "sites"):
        for g in plan[kind]: cv2.fillPoly(blocked, [px(g["points"])], 1)
    for b in plan["bridges"]: cv2.line(blocked, tuple(px([b["a"]])[0]), tuple(px([b["b"]])[0]), 1, max(1, int(b["width"] / step)))
    rows = []
    for i, d in enumerate(plan["districts"]):
        own = owner == i
        area = float(own.sum()) * step * step
        free = float((own & (blocked == 0)).sum()) * step * step
        n = int(round(free * d.get("coverage", 0) / d["lot"])) if d.get("lot") else 0
        rows.append((d["name"], area, free, n))
    return rows


def legend(plan, image, rows):
    panel_w = 1250
    out = Image.new("RGBA", (image.width + panel_w, image.height), (250, 248, 243, 255))
    out.paste(image, (0, 0), image)
    draw = ImageDraw.Draw(out)
    x = image.width + 50; y = 50
    base = plan.get("frame", {}).get("base_y", 240)
    draw.text((x, y), "Canterlot: blueprint", font=font(64, True), fill=(60, 20, 80)); y += 84
    draw.text((x, y), "Top-down, north up, 0.5 m per pixel. Heights are metres above the city's base,", font=font(26), fill=(70, 70, 70)); y += 34
    draw.text((x, y), "world y %g (the game's Canterlot station platform)." % base, font=font(26), fill=(70, 70, 70)); y += 60
    draw.text((x, y), "Elevation tiers", font=font(36, True), fill=(40, 40, 40)); y += 52
    seen = []
    for t in plan["tiers"]:
        if t["name"] in seen: continue
        seen.append(t["name"])
        hs = [u["height"] for u in plan["tiers"] if u["name"] == t["name"]] + [u.get("top", u["height"]) for u in plan["tiers"] if u["name"] == t["name"]]
        lo, hi = min(hs), max(hs)
        draw.rectangle([x, y, x + 54, y + 36], fill=hexcolour(t["color"]), outline=(90, 90, 90))
        span = ("%+g m" % lo) if lo == hi else ("%+g to %+g m" % (lo, hi))
        world = ("y %g" % (base + lo)) if lo == hi else ("y %g to %g" % (base + lo, base + hi))
        draw.text((x + 72, y + 2), t["name"], font=font(28, True), fill=(30, 30, 30))
        draw.text((x + 430, y + 2), span, font=font(28), fill=(30, 30, 30))
        draw.text((x + 720, y + 2), world, font=font(28), fill=(110, 110, 110))
        y += 48
    y += 26
    draw.text((x, y), "Symbols", font=font(36, True), fill=(40, 40, 40)); y += 52

    def sym(label, painter):
        nonlocal y
        painter(x, y + 18); draw.text((x + 100, y + 2), label, font=font(26), fill=(30, 30, 30)); y += 44
    sym("Avenue / street / lane, with sidewalks", lambda a, b: [draw.line([a, b, a + 80, b], fill=SIDEWALK, width=20), draw.line([a, b, a + 80, b], fill=ROAD["avenue"], width=12)])
    sym("Garden path / mountain trail", lambda a, b: [draw.line([a, b, a + 80, b], fill=ROAD["path"], width=8), draw.line([a + 4, b + 12, a + 24, b + 12], fill=ROAD["trail"], width=5), draw.line([a + 36, b + 12, a + 56, b + 12], fill=ROAD["trail"], width=5)])
    sym("Canal (stone banks) / river / pool", lambda a, b: [draw.line([a, b, a + 80, b], fill=CANAL_EDGE, width=18), draw.line([a, b, a + 80, b], fill=WATER, width=12)])
    sym("Bridge", lambda a, b: draw.rectangle([a, b - 9, a + 80, b + 9], fill=(250, 247, 240), outline=(120, 110, 100), width=3))
    sym("Waterfall (chevrons point downstream)", lambda a, b: [draw.line([a + 10 + k * 20, b - 12, a + 22 + k * 20, b, a + 10 + k * 20, b + 12], fill=(40, 120, 200), width=5) for k in range(3)])
    sym("Crenellated wall", lambda a, b: [draw.line([a, b, a + 80, b], fill=WALL, width=7)] + [draw.rectangle([a + k * 16, b + 4, a + k * 16 + 7, b + 11], fill=WALL) for k in range(6)])
    sym("Plain wall", lambda a, b: draw.line([a, b, a + 80, b], fill=WALL, width=5))
    sym("Balustrade (low rail at an edge)", lambda a, b: [draw.line([a, b, a + 80, b], fill=(250, 250, 250), width=6), draw.line([a, b, a + 80, b], fill=(150, 140, 120), width=2)])
    sym("Tower (gold: spire, blue: dome, grey: battlements)", lambda a, b: [draw.ellipse([a + 22, b - 16, a + 54, b + 16], fill=TOWER), draw.ellipse([a + 32, b - 6, a + 44, b + 6], fill=(242, 196, 70))])
    sym("Gate", lambda a, b: draw.rectangle([a + 14, b - 10, a + 66, b + 10], fill=GATE, outline=(120, 84, 10), width=3))
    sym("Hedge", lambda a, b: draw.line([a, b, a + 80, b], fill=HEDGE, width=6))
    sym("Landmark / shop footprint", lambda a, b: draw.rectangle([a + 10, b - 14, a + 70, b + 14], fill=SITE, outline=(96, 50, 140), width=3))
    sym("Plaza paving / lawn", lambda a, b: [draw.rectangle([a, b - 14, a + 36, b + 14], fill=STONE, outline=(170, 162, 148)), draw.rectangle([a + 44, b - 14, a + 80, b + 14], fill=(140, 196, 112))])
    sym("District boundary", lambda a, b: [draw.line([a + k * 22, b, a + k * 22 + 14, b], fill=DISTRICT, width=5) for k in range(4)])
    sym("The game's rail (dashed: in tunnel) / station", lambda a, b: [draw.line([a, b, a + 36, b], fill=(110, 64, 34), width=6), draw.ellipse([a + 52, b - 10, a + 72, b + 10], fill=(230, 50, 60), outline=(255, 255, 255), width=2)])
    y += 26
    draw.text((x, y), "Buildings at High density (estimate)", font=font(36, True), fill=(40, 40, 40)); y += 52
    total = 0
    for name, area, free, n in rows:
        if not n: continue
        draw.text((x, y), name, font=font(26), fill=(30, 30, 30))
        draw.text((x + 380, y), "%5.1f ha" % (area / 1e4), font=font(26), fill=(110, 110, 110))
        draw.text((x + 560, y), "%d" % n, font=font(26, True), fill=(30, 30, 30)); y += 36; total += n
    draw.text((x, y + 4), "Total", font=font(28, True), fill=(30, 30, 30)); draw.text((x + 560, y + 4), "%d" % total, font=font(28, True), fill=(30, 30, 30)); y += 48
    for line in ("Open ground (less streets, sidewalks, plazas, parks, water", "and landmarks) x coverage / ground per building. The real", "count comes when lots are laid out with the kit's sizes."):
        draw.text((x, y), line, font=font(22), fill=(110, 110, 110)); y += 28
    # scale bar and north
    y = image.height - 170
    for k in range(5):
        draw.rectangle([x + k * 200, y, x + (k + 1) * 200, y + 20], fill=(40, 40, 40) if k % 2 == 0 else (250, 248, 243), outline=(40, 40, 40))
        draw.text((x + k * 200, y + 28), "%d m" % (k * 100), font=font(24), fill=(40, 40, 40), anchor="mt")
    draw.text((x + 1000, y + 28), "500 m", font=font(24), fill=(40, 40, 40), anchor="mt")
    nx, ny = x + 1110, y - 80
    draw.polygon([(nx, ny - 60), (nx - 26, ny + 20), (nx, ny), (nx + 26, ny + 20)], fill=(40, 40, 40))
    draw.text((nx, ny - 66), "N", font=font(36, True), fill=(40, 40, 40), anchor="mb")
    return out


def grid(image, bounds):
    draw = ImageDraw.Draw(image)
    x0, x1, z0, z1 = bounds
    for x in range(int(math.ceil(x0 / 100) * 100), int(x1) + 1, 100):
        u = (x - x0) / RES; draw.line([u, 0, u, image.height], fill=(255, 255, 255, 70), width=1); draw.text((u + 4, 4), str(x), font=font(18), fill=(255, 255, 255, 200))
    for z in range(int(math.ceil(z0 / 100) * 100), int(z1) + 1, 100):
        v = (z - z0) / RES; draw.line([0, v, image.width, v], fill=(255, 255, 255, 70), width=1); draw.text((4, v + 4), str(z), font=font(18), fill=(255, 255, 255, 200))


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "canterlot_plan.json")
    plan = json.load(open(path, encoding="utf-8"))
    for kind in ("tiers", "districts", "roads", "rivers", "lakes", "falls", "bridges", "walls", "towers", "gates", "hedges", "grounds", "greens", "woods", "sites", "railways", "notes", "anchors"):
        plan.setdefault(kind, [])
    bounds = plan["frame"]["bounds"]
    # the overlay for the planner: clear where nothing is planned
    overlay = Canvas(bounds); draw_plan(plan, overlay, False)
    labels(plan, overlay, False).save(os.path.join(HERE, "blueprint_overlay.png"))
    # the review picture: the void below the cliffs in a cloud blue
    review = Canvas(bounds); review.img[:] = (196, 214, 226, 255)
    draw_plan(plan, review, True)
    image = labels(plan, review, True)
    grid(image, bounds)
    rows = capacity(plan, bounds)
    legend(plan, image, rows).convert("RGB").save(os.path.join(HERE, "blueprint.png"), optimize=True)
    print("%-22s %9s %9s %6s" % ("district", "area ha", "open ha", "bldgs"))
    for name, area, free, n in rows: print("%-22s %9.2f %9.2f %6d" % (name, area / 1e4, free / 1e4, n))
    print("total buildings", sum(r[3] for r in rows))


if __name__ == "__main__":
    main()

"""Canterlot shape map: draws a Canterlot plan's footprint, crescents and rivers top-down for review.

    python tools/town_planner/canterlot/render_canterlot.py [plan.json]

Plan defaults to canterlot_plan.json beside this script (save the planner's Canterlot tab over it to redraw). Writes:
  shape_map.png          for review: the masses, the water, bridges and falls, sizes, a grid and a scale
  shape_on_painting.png  the outlines and rivers over the straightened painting, to check the form against it
  shape_overlay.png      the shapes alone on a clear background, for the planner (Reference picture -> Shape map)
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
RES = 0.5                     # metres per pixel
FONTS = "C:/Windows/Fonts/"
SKY = (200, 216, 228)
WATER = (58, 138, 212)
WATER_EDGE = (30, 92, 168)
BRIDGE = (250, 248, 242)
INK = (60, 44, 70)


def font(size, bold=False):
    for name in (("arialbd.ttf" if bold else "arial.ttf"), "DejaVuSans.ttf"):
        try: return ImageFont.truetype(FONTS + name if os.path.exists(FONTS + name) else name, size)
        except OSError: pass
    return ImageFont.load_default()


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


class Canvas:
    def __init__(self, bounds, background=None):
        self.x0, self.x1, self.z0, self.z1 = bounds
        self.w = int(round((self.x1 - self.x0) / RES)); self.h = int(round((self.z1 - self.z0) / RES))
        self.img = np.zeros((self.h, self.w, 4), np.uint8)
        if background is not None: self.img[:] = background

    def uv(self, p):
        return ((p[0] - self.x0) / RES, (p[1] - self.z0) / RES)

    def px(self, points):
        return np.array([[(p[0] - self.x0) / RES * 8, (p[1] - self.z0) / RES * 8] for p in points], np.int32)

    def poly(self, points, colour, outline=None, thick=2):
        pts = self.px(points)
        if colour: cv2.fillPoly(self.img, [pts], colour, cv2.LINE_AA, shift=3)
        if outline: cv2.polylines(self.img, [pts], True, outline, thick, cv2.LINE_AA, shift=3)

    def river(self, points, fallback, colour, extra=0.0):
        """A river whose width changes along it: each stretch as wide as its ends, round at the joins."""
        pts = [(p[0], p[1], (p[2] if len(p) > 2 else fallback) + extra) for p in points]
        for a, b in zip(pts, pts[1:]):
            t = max(1, int(round((a[2] + b[2]) / 2 / RES)))
            q = self.px([a, b])
            cv2.line(self.img, tuple(int(v) for v in q[0]), tuple(int(v) for v in q[1]), colour, t, cv2.LINE_AA, shift=3)
        for p in pts:
            c = tuple(int(v) for v in self.px([p])[0])
            cv2.circle(self.img, c, max(1, int(p[2] / 2 / RES * 8)), colour, -1, cv2.LINE_AA, shift=3)

    def line(self, points, colour, width_px, closed=False):
        cv2.polylines(self.img, [self.px(points)], closed, colour, width_px, cv2.LINE_AA, shift=3)


def label_spot(points, bounds):
    """The point deepest inside a shape, and how wide the shape is there (its widest inscribed circle, metres)."""
    x0, z0 = min(p[0] for p in points) - 4, min(p[1] for p in points) - 4
    x1, z1 = max(p[0] for p in points) + 4, max(p[1] for p in points) + 4
    step = 1.0
    mask = np.zeros((int((z1 - z0) / step) + 1, int((x1 - x0) / step) + 1), np.uint8)
    cv2.fillPoly(mask, [np.array([[(p[0] - x0) / step, (p[1] - z0) / step] for p in points], np.int32)], 1)
    dist = cv2.distanceTransform(mask, cv2.DIST_L2, 5)
    v, u = np.unravel_index(np.argmax(dist), dist.shape)
    return (x0 + u * step, z0 + v * step), 2 * dist.max() * step, mask.sum() * step * step


def length(points):
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(points, points[1:]))


def draw_shapes(plan, canvas, review):
    for d in plan["districts"]:
        colour = rgb(d.get("color") or "#dddddd")
        canvas.poly(d["points"], colour + (255 if review else 200,), (90, 70, 90, 255) if review else (90, 70, 90, 230), 2)
    for r in plan["rivers"]:
        canvas.river(r["points"], r["width"], WATER_EDGE + (255,), 2.0)
    for l in plan["lakes"]:
        canvas.poly(l["points"], WATER_EDGE + (255,), WATER_EDGE + (255,), 4)
    for r in plan["rivers"]:
        canvas.river(r["points"], r["width"], WATER + (255,))
    for l in plan["lakes"]:
        canvas.poly(l["points"], WATER + (255,))
    for b in plan["bridges"]:
        canvas.line([b["a"], b["b"]], (70, 60, 70, 255), int(b["width"] / RES) + 4)
        canvas.line([b["a"], b["b"]], BRIDGE + (255,), int(b["width"] / RES))
    for f in plan["falls"]:
        fx, fz = math.sin(f["yaw"]), math.cos(f["yaw"]); rx, rz = fz, -fx; hw = f["width"] / 2 + 3
        for k in range(3):
            c = (f["x"] + fx * k * 6, f["z"] + fz * k * 6)
            canvas.line([(c[0] - rx * hw, c[1] - rz * hw), (c[0] + fx * 6, c[1] + fz * 6), (c[0] + rx * hw, c[1] + rz * hw)], (240, 250, 255, 255), 5)


def outline_shapes(plan, canvas):
    for d in plan["districts"]:
        canvas.line(d["points"], (255, 255, 255, 255), 7, True)
        canvas.line(d["points"], rgb(d.get("color") or "#dddddd")[::1] + (255,), 3, True)
    for r in plan["rivers"]:
        canvas.line([p[:2] for p in r["points"]], (20, 70, 200, 255), 6)
        canvas.line([p[:2] for p in r["points"]], (120, 210, 255, 255), 3)
    for l in plan["lakes"]:
        canvas.line(l["points"], (120, 210, 255, 255), 4, True)


def stats(plan):
    """Each mass: where to label it, its widest point and area (masses sharing a name are summed)."""
    out = {}
    for d in plan["districts"]:
        spot, wide, area = label_spot(d["points"], None)
        row = out.setdefault(d["name"], {"spot": spot, "wide": wide, "area": 0.0, "colour": d.get("color"), "note": d.get("note", ""), "big": 0})
        row["area"] += area
        if area > row["big"]: row.update(spot=spot, wide=wide, big=area)
    return out


def text_on(image, bounds, plan, rows, light):
    draw = ImageDraw.Draw(image)
    x0, z0 = bounds[0], bounds[2]
    uv = lambda p: ((p[0] - x0) / RES, (p[1] - z0) / RES)
    halo = (255, 255, 255) if light else (20, 20, 30)
    ink = INK if light else (255, 255, 255)

    def say(p, s, size, fill, bold=False, turn=0.0, back=None):
        if not turn:
            draw.text(uv(p), s, font=font(size, bold), fill=fill, anchor="mm", stroke_width=4, stroke_fill=back or halo); return
        f = font(size, bold); box = draw.textbbox((0, 0), s, font=f, stroke_width=4)
        tile = Image.new("RGBA", (box[2] + 8, box[3] + 8), (0, 0, 0, 0))
        ImageDraw.Draw(tile).text((4, 4), s, font=f, fill=fill, stroke_width=4, stroke_fill=back or halo)
        tile = tile.rotate(turn, expand=True, resample=Image.BICUBIC)
        u, v = uv(p); image.alpha_composite(tile, (int(u - tile.width / 2), int(v - tile.height / 2)))

    centre = rows.get("Centre", {}).get("spot")

    for name, row in rows.items():
        if name == "Cliff terrace": continue
        turn = 0.0
        if "crescent" in name.lower() and centre:
            # along the band: at right angles to the line from the centre
            turn = -math.degrees(math.atan2(row["spot"][1] - centre[1], row["spot"][0] - centre[0])) + 90
            turn = (turn + 90) % 180 - 90
        say(row["spot"], name.upper(), 30 if turn else 34, ink, True, turn)
    terraces = [d for d in plan["districts"] if d["name"] == "Cliff terrace"]
    if terraces:
        t = max(terraces, key=lambda d: max(p[1] for p in d["points"]))
        say((sum(p[0] for p in t["points"]) / len(t["points"]), max(p[1] for p in t["points"]) + 18), "CLIFF TERRACES", 24, ink, True)
    for r in plan["rivers"]:
        pts = r["points"]; mid = pts[len(pts) // 2]
        if r["name"] in ("Castle Channel", "Lake Canal"): mid = pts[int(len(pts) * (0.12 if r["name"] == "Castle Channel" else 0.33))]
        ws = [p[2] for p in pts if len(p) > 2] or [r["width"]]
        say((mid[0], mid[1] - 16), "%s  %d-%d m" % (r["name"], round(min(ws)), round(max(ws))), 21, (16, 70, 150) if light else (190, 230, 255), True)
    for l in plan["lakes"]:
        c = (sum(p[0] for p in l["points"]) / len(l["points"]), sum(p[1] for p in l["points"]) / len(l["points"]))
        if l["name"] == "Falls Lake": say(c, "Falls Lake", 22, (255, 255, 255), True, back=(20, 60, 120))
    for f in plan["falls"]:
        say((f["x"] + 26, f["z"] + 22), "%s %d m" % (f["name"], f["drop"]), 19, (16, 70, 150) if light else (190, 230, 255))
    for n in plan["notes"]:
        say((n["x"], n["z"]), n["text"], 20, (130, 40, 90) if light else (255, 200, 230))


def grid(image, bounds, light):
    draw = ImageDraw.Draw(image)
    x0, x1, z0, z1 = bounds
    line = (255, 255, 255, 120) if light else (255, 255, 255, 60)
    for x in range(int(math.ceil(x0 / 100) * 100), int(x1) + 1, 100):
        u = (x - x0) / RES; draw.line([u, 0, u, image.height], fill=line, width=1); draw.text((u + 4, 4), str(x), font=font(18), fill=(80, 90, 110))
    for z in range(int(math.ceil(z0 / 100) * 100), int(z1) + 1, 100):
        v = (z - z0) / RES; draw.line([0, v, image.width, v], fill=line, width=1); draw.text((4, v + 4), str(z), font=font(18), fill=(80, 90, 110))


def dimension(image, bounds, a, b, text, offset=0):
    draw = ImageDraw.Draw(image)
    x0, z0 = bounds[0], bounds[2]
    pa = ((a[0] - x0) / RES, (a[1] - z0) / RES); pb = ((b[0] - x0) / RES, (b[1] - z0) / RES)
    draw.line([pa, pb], fill=(110, 40, 80), width=3)
    for p in (pa, pb):
        draw.ellipse([p[0] - 6, p[1] - 6, p[0] + 6, p[1] + 6], fill=(110, 40, 80))
    m = ((pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2 + offset)
    draw.text(m, text, font=font(24, True), fill=(110, 40, 80), anchor="mm", stroke_width=5, stroke_fill=(255, 255, 255))


def legend(plan, image, rows, footprint):
    panel_w = 1150
    out = Image.new("RGBA", (image.width + panel_w, image.height), (250, 248, 243, 255))
    out.paste(image, (0, 0))
    d = ImageDraw.Draw(out)
    x, y = image.width + 50, 50
    d.text((x, y), "Canterlot: shape map", font=font(60, True), fill=INK); y += 90
    for line in ("Top-down, north up, 0.5 m per pixel. Footprint and water only:",
                 "no streets, districts, buildings or heights yet. Traced from the",
                 "reference painting at %.2f m per painting unit." % plan["frame"].get("scale", 1)):
        d.text((x, y), line, font=font(26), fill=(90, 90, 100)); y += 34
    y += 30
    d.text((x, y), "Masses", font=font(36, True), fill=INK); y += 52
    d.text((x + 480, y), "area", font=font(22, True), fill=(110, 110, 120)); d.text((x + 620, y), "widest", font=font(22, True), fill=(110, 110, 120)); y += 32
    for name, row in rows.items():
        d.rectangle([x, y + 2, x + 50, y + 30], fill=rgb(row["colour"] or "#dddddd"), outline=(90, 70, 90))
        d.text((x + 66, y), name, font=font(26, True), fill=INK)
        d.text((x + 480, y), "%.1f ha" % (row["area"] / 1e4), font=font(26), fill=INK)
        d.text((x + 620, y), "%d m" % round(row["wide"]), font=font(26), fill=INK)
        y += 34
        if row["note"]:
            words, line = row["note"].split(), ""
            for w in words:
                if len(line + " " + w) > 70: d.text((x + 66, y), line, font=font(21), fill=(110, 110, 120)); y += 27; line = w
                else: line = (line + " " + w).strip()
            d.text((x + 66, y), line, font=font(21), fill=(110, 110, 120)); y += 27
        y += 10
    built = sum(r["area"] for r in rows.values())
    y += 20
    d.text((x, y), "Size", font=font(36, True), fill=INK); y += 52
    centre = rows.get("Centre", {}).get("wide", 0)
    for line in ("Whole footprint: %d m east-west by %d m north-south" % footprint,
                 "Land in the masses: %.0f ha" % (built / 1e4),
                 "Centre district: %d m across (the first layout's: 400 m)" % round(centre),
                 "Walk across the centre: about %d s at Anon's 5.5 m/s" % round(centre / 5.5),
                 "Walk the whole city north to south: about %d min" % round(footprint[1] / 5.5 / 60)):
        d.text((x, y), line, font=font(26), fill=INK); y += 36
    y += 30
    d.text((x, y), "Water", font=font(36, True), fill=INK); y += 52
    for r in plan["rivers"]:
        ws = [p[2] for p in r["points"] if len(p) > 2] or [r["width"]]
        d.text((x, y), r["name"], font=font(24, True), fill=(16, 70, 150))
        d.text((x + 330, y), "%d m long, %d to %d m wide" % (round(length(r["points"])), round(min(ws)), round(max(ws))), font=font(24), fill=INK); y += 32
    d.text((x, y + 6), "%d bridges (white), %d waterfalls (chevrons point downstream)" % (len(plan["bridges"]), len(plan["falls"])), font=font(24), fill=INK); y += 46
    # scale bar and north arrow
    sx, sy = x, out.height - 120
    for i in range(5):
        d.rectangle([sx + i * 200, sy, sx + (i + 1) * 200, sy + 18], fill=(40, 40, 50) if i % 2 == 0 else (255, 255, 255), outline=(40, 40, 50))
        d.text((sx + i * 200, sy + 26), "%d m" % (i * 100), font=font(22), fill=INK)
    d.text((sx + 1000, sy + 26), "500 m", font=font(22), fill=INK)
    ax = out.width - 90
    d.polygon([(ax, sy - 90), (ax - 22, sy - 20), (ax, sy - 34), (ax + 22, sy - 20)], fill=INK)
    d.text((ax, sy - 110), "N", font=font(36, True), fill=INK, anchor="mm")
    return out


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "canterlot_plan.json")
    plan = json.load(open(path, encoding="utf-8"))
    for kind in ("districts", "rivers", "lakes", "falls", "bridges", "notes"):
        plan.setdefault(kind, [])
    for r in plan["rivers"]: r.setdefault("name", "")
    for l in plan["lakes"]: l.setdefault("name", "")
    bounds = plan["frame"]["bounds"]
    rows = stats(plan)
    xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
    footprint = (round(max(xs) - min(xs)), round(max(zs) - min(zs)))

    # for the planner: the shapes alone
    overlay = Canvas(bounds); draw_shapes(plan, overlay, False)
    Image.fromarray(overlay.img, "RGBA").save(os.path.join(HERE, "shape_overlay.png"))

    # for review
    review = Canvas(bounds, SKY + (255,)); draw_shapes(plan, review, True)
    image = Image.fromarray(review.img, "RGBA")
    grid(image, bounds, True)
    dimension(image, bounds, (min(xs), max(zs) + 40), (max(xs), max(zs) + 40), "%d m" % footprint[0], -24)
    dimension(image, bounds, (max(xs) + 40, min(zs)), (max(xs) + 40, max(zs)), "%d m" % footprint[1])
    text_on(image, bounds, plan, rows, True)
    legend(plan, image, rows, footprint).convert("RGB").save(os.path.join(HERE, "shape_map.png"), optimize=True)

    # over the painting
    ref = plan.get("reference") or {}
    painting = cv2.imread(os.path.join(HERE, "data", "painting_topdown.jpg"))
    if painting is not None and ref:
        k = painting.shape[1] / ref["width"]          # painting pixels per metre
        px0 = ref["x"] - ref["width"] / 2; pz0 = ref["z"] - painting.shape[0] / k / 2
        m = np.float32([[k * RES, 0, (bounds[0] - px0) * k], [0, k * RES, (bounds[2] - pz0) * k]])
        canvas = Canvas(bounds)
        under = cv2.warpAffine(painting, m, (canvas.w, canvas.h), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderValue=(40, 38, 35))
        canvas.img[..., :3] = cv2.cvtColor(under, cv2.COLOR_BGR2RGB); canvas.img[..., 3] = 255
        outline_shapes(plan, canvas)
        image = Image.fromarray(canvas.img, "RGBA")
        text_on(image, bounds, {"rivers": [], "lakes": [], "falls": [], "notes": [], "districts": plan["districts"]}, rows, False)
        image.convert("RGB").save(os.path.join(HERE, "shape_on_painting.png"), optimize=True)

    print("footprint %d x %d m" % footprint)
    for name, row in rows.items(): print("%-16s %7.1f ha   widest %4d m" % (name, row["area"] / 1e4, round(row["wide"])))
    for r in plan["rivers"]:
        ws = [p[2] for p in r["points"] if len(p) > 2] or [r["width"]]
        print("%-16s %5d m long  %d-%d m wide" % (r["name"], round(length(r["points"])), round(min(ws)), round(max(ws))))


if __name__ == "__main__":
    main()

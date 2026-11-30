"""Canterlot shape plan (V2): the city's footprint, its crescents and its rivers, traced from the reference painting.

    python tools/town_planner/canterlot/make_canterlot_plan.py

Only the silhouette and the water: no streets, district names, buildings or heights yet, and nothing past the lake
and the rivers that bound the city (the mountain and the meadows come later). The old Canterlot, its station and
its track are ignored: everything inside the region is wiped and rebuilt, and the station is placed afterwards.

Writes, in tools/town_planner/canterlot/:
  canterlot_plan.json          the plan (open it in the planner's Canterlot tab, or edit it there and save over it)
  data/canterlot.js            the same plan as the tab's starting blueprint, and where its pictures lie
  data/painting_topdown.jpg    the reference painting straightened to a top-down view at the plan's scale

Shapes are traced in the painting's own frame ("p" units: the inner city's edge is 200 there, x east, z south, the
centre plaza at 0,0), then scaled by SCALE to metres and set so the city sits in the middle of the Canterlot region.
River widths are metres and change along each river: a river's points are [x, z, width].
"""
import json
import math
import os

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))

SCALE = 1.15                     # metres per painting unit: the first layout was 1.0 (a 400 m inner city)
REGION_CENTRE = (780.0, -1990.0)  # world x z of the Canterlot region (world/world_layout.json); the city is centred on it

# ---- the painting frame: radii and angles (degrees: 0 east, 90 south, 180 west, 270 north) ----
CENTRE_R = 200                   # the centre district's edge
CHANNEL_R = 211                  # the thin water channel round its west side
INNER_IN, INNER_END_W, INNER_MID_W = 218, 36, 48     # inner crescent: inner edge, width at its tips and middle
INNER_A = (172, 258)
LOWER_END_W, LOWER_MID_W = 56, 106                     # lower crescent, outside the inner one
LOWER_A = (178, 260)
CANAL_R = 214                    # the canal round the south and east, from the lake to the castle


def P(r, a):
    t = math.radians(a)
    return (r * math.cos(t), r * math.sin(t))


def spline(points, closed=False, step=6.0):
    """A Catmull-Rom curve through the points, about one point every `step` painting units. Extra values on a point
    (a river's width) are interpolated along with it."""
    pts = [tuple(p) for p in points]
    n = len(pts)
    out = []
    segments = n if closed else n - 1
    for i in range(segments):
        p0 = pts[(i - 1) % n] if closed else pts[max(i - 1, 0)]
        p1, p2 = pts[i % n], pts[(i + 1) % n]
        p3 = pts[(i + 2) % n] if closed else pts[min(i + 2, n - 1)]
        length = math.hypot(p2[0] - p1[0], p2[1] - p1[1])
        k = max(2, int(length / step))
        for j in range(k):
            t = j / k
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
                             for a, b, c, d in zip(p0, p1, p2, p3)))
    if not closed: out.append(pts[-1])
    return out


def polar(a0, a1, radius, step=4.0, width=None):
    """Points along a curve round the centre, `radius(a)` from it (and `width(a)` with them)."""
    n = max(2, int(abs(a1 - a0) / step) + 1)
    out = []
    for i in range(n):
        a = a0 + (a1 - a0) * i / (n - 1)
        x, z = P(radius(a), a)
        out.append((x, z, width(a)) if width else (x, z))
    return out


def crescent(a0, a1, inner, w_end, w_mid):
    """A band round the centre from a0 to a1: `inner(a)` from it, w_end wide at its tips and w_mid in the middle,
    the tips rounded off."""
    def w(a):
        t = (a - a0) / (a1 - a0)
        return w_end + (w_mid - w_end) * math.sin(math.pi * t) ** 1.3
    outer = polar(a0, a1, lambda a: inner(a) + w(a), 3)
    back = polar(a1, a0, inner, 3)
    def tip(a, sign):
        # a half-round end, as wide as the band there
        rc, half = inner(a) + w(a) / 2, w(a) / 2
        out = []
        for f in np.linspace(0.12, 0.88, 7):
            t = math.pi * f
            r = rc + half * math.cos(t)
            out.append(P(r, a + sign * math.degrees(half * math.sin(t) / r)))
        return out
    return outer + tip(a1, 1) + back + tip(a0, -1)[::-1]


def wobble(a, amp, *waves):
    return amp * sum(math.sin(math.radians(a * k + ph)) for k, ph in waves) / len(waves)


# ======================= water (painting units; widths in metres) =======================
# The rivers come down off the mountain from the north-east into the lake and the North River. The lake's canal
# wraps the centre district's south and east sides and, with the thin channel round its west side, meets at the
# castle, where the Royal Spillway drops over the cliff. The East River leaves the lake's far end and bounds the
# city on the east, widening to the south cliff. Two garden brooks wind down through the south city.
SOURCE = (398, -468)
rivers = {}
rivers["North River"] = spline([(*SOURCE, 7), (360, -432, 7), (305, -410, 8), (250, -393, 8), (192, -386, 9), (140, -366, 10),
                                (92, -352, 10), (48, -326, 12), (16, -292, 13), (-6, -256, 15), (*P(CHANNEL_R + 2, 262), 12)])
rivers["Castle Channel"] = [(x, z, w) for x, z, w in polar(262, 140, lambda a: CHANNEL_R + wobble(a, 2.5, (5, 0), (9, 40)),
                                                           4, lambda a: 7 + 2.5 * math.sin(math.radians((a - 140) * 1.5)) ** 2)]
lake_in = [(296, -112, 10), (264, -94, 11), (238, -72, 13)]
rivers["Lake Canal"] = spline(lake_in + [(x, z, w) for x, z, w in polar(-14, 136, lambda a: CANAL_R + wobble(a, 6, (3, 20), (5, 70)), 6,
                                                                         lambda a: 14 + 12 * math.sin(math.radians((a + 14) * 1.2)) ** 2)])
rivers["Royal Spillway"] = spline([(*P(CANAL_R, 138), 14), (-170, 168, 12), (-181, 212, 10), (-186, 262, 10), (-178, 318, 11),
                                   (-170, 368, 12), (-165, 405, 13)])
rivers["Twin Falls Run"] = spline([(*SOURCE, 6), (366, -430, 5), (344, -378, 5), (322, -322, 6), (309, -262, 7), (313, -208, 8), (330, -168, 9)])
rivers["Great Falls Run"] = spline([(478, -338, 10), (458, -280, 11), (440, -222, 12), (424, -172, 12)])
rivers["East River"] = spline([(448, -132, 10), (463, -92, 10), (474, -32, 11), (471, 38, 13), (458, 118, 15), (433, 188, 17),
                               (396, 248, 19), (346, 299, 21), (292, 343, 22), (237, 383, 23), (190, 418, 24), (166, 450, 24)])
rivers["Garden Brook"] = spline([(*P(CANAL_R + 4, 82), 5), (38, 262, 5), (24, 300, 6), (40, 336, 7), (53, 376, 8), (58, 428, 9)])
rivers["Lantern Brook"] = spline([(*P(CANAL_R + 4, 112), 4), (-72, 250, 4), (-44, 290, 5), (-8, 318, 5), (36, 334, 6)])


def lake(cx, cz, a, b, turn, waves):
    pts = []
    for i in range(36):
        t = 2 * math.pi * i / 36
        f = 1 + sum(amp * math.sin(k * t + ph) for amp, k, ph in waves)
        x, z = a * f * math.cos(t), b * f * math.sin(t)
        c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
        pts.append((cx + x * c - z * s, cz + x * s + z * c))
    return pts


lakes = {"Falls Lake": lake(366, -128, 90, 38, -7, [(0.08, 3, 0.4), (0.05, 5, 1.7)])}

# ======================= the city's masses =======================
masses = []   # name, colour, closed outline (painting units)


def mass(name, colour, points, note=""):
    masses.append((name, colour, points, note))


inner_in = lambda a: INNER_IN
inner_w = lambda a: INNER_END_W + (INNER_MID_W - INNER_END_W) * math.sin(math.pi * (a - INNER_A[0]) / (INNER_A[1] - INNER_A[0])) ** 1.3
lower_in = lambda a: INNER_IN + inner_w(min(max(a, INNER_A[0]), INNER_A[1])) - 2

mass("Lower crescent", "#d9c7ef", crescent(*LOWER_A, lower_in, LOWER_END_W, LOWER_MID_W),
     "a step down from the inner crescent; room for four or five rows of houses; the Sky Harbor leaves from it")
mass("Inner crescent", "#f6d58e", crescent(*INNER_A, inner_in, INNER_END_W, INNER_MID_W),
     "hugs the centre across the thin channel; two rows of houses either side of one street, bridged to the centre")

# the Sky Harbor: piers off the lower crescent, platforms at their ends
def pier(a, r0, r1, bend, width):
    line = [P(r0 + (r1 - r0) * f, a + bend * math.sin(math.pi * f / 2)) for f in np.linspace(0, 1, 8)]
    left, right = [], []
    for i, p in enumerate(line):
        q = line[min(i + 1, len(line) - 1)]; o = line[max(i - 1, 0)]
        dx, dz = q[0] - o[0], q[1] - o[1]; d = math.hypot(dx, dz)
        nx, nz = -dz / d * width / 2, dx / d * width / 2
        left.append((p[0] + nx, p[1] + nz)); right.append((p[0] - nx, p[1] - nz))
    return left + right[::-1], line[-1]


def ring(c, r, n=28):
    return [(c[0] + r * math.cos(2 * math.pi * i / n), c[1] + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


harbor = []
for a, r0, r1, bend, w, pads in ((240, 330, 548, 4, 12, (34, 40)), (212, 330, 468, -4, 10, (28,)), (188, 315, 408, 3, 8, (22,))):
    shape, end = pier(a, r0, r1, bend, w)
    harbor.append(shape)
    harbor.append(ring(end, pads[-1]))
    if len(pads) > 1: harbor.append(ring(P(440, a - 1), pads[0]))
for shape in harbor:
    mass("Sky Harbor", "#bfe0f0", shape, "piers and mooring platforms over the drop")

mass("North bank", "#cfe5b0",
     [(x, z) for x, z, _ in rivers["North River"][::-1]] + [(x, z) for x, z, _ in rivers["Twin Falls Run"][1:]]
     + [(300, -118), (262, -94)] + polar(-16, -98, lambda a: CENTRE_R + 1, 4),
     "the slope between the North River, the falls and the centre")
south = (polar(-16, 128, lambda a: CENTRE_R + 1, 4)
         + spline([(-160, 155), (-176, 200), (-184, 262), (-174, 330), (-162, 392)])
         + spline([(-125, 404), (-84, 424), (-30, 438), (28, 446), (86, 452), (132, 458), (164, 452)])
         + [(x, z) for x, z, _ in rivers["East River"][::-1]]
         + [(442, -112), (380, -94), (306, -100)])
mass("South city", "#f2e2b2", south, "the lower city below the canal and the slope out to the East River")
for c, r, note in (((-163, 436), 46, "a terrace below the cliff edge: the spillway's pool"),
                   ((-40, 430), 40, "a terrace below the cliff edge"),
                   ((80, 492), 44, "a terrace below the cliff edge: the brooks' pool")):
    mass("Cliff terrace", "#c9d9e4", ring(c, r, 30), note)
mass("Castle", "#c6a3e6", spline([(-178, 118), (-205, 62), (-262, 30), (-330, 18), (-392, 48), (-414, 118), (-404, 204),
                                  (-360, 286), (-290, 334), (-222, 322), (-190, 268), (-188, 196)], closed=True),
     "the castle's promontory, between the channel, the canal and the spillway")
mass("Centre", "#f4c47a", polar(0, 356, lambda a: CENTRE_R, 4), "the round centre district")

# pools in the cliff terraces
lakes["Spillway Pool"] = ring((-163, 440), 22, 24)
lakes["Brook Pool"] = ring((80, 500), 20, 24)

# ======================= bridges and falls =======================
def nearest(points, target):
    i = min(range(len(points)), key=lambda k: (points[k][0] - target[0]) ** 2 + (points[k][1] - target[1]) ** 2)
    a, b = points[max(i - 1, 0)], points[min(i + 1, len(points) - 1)]
    d = math.hypot(b[0] - a[0], b[1] - a[1])
    return points[i], ((b[0] - a[0]) / d, (b[1] - a[1]) / d)


BRIDGES = [("Castle Channel", P(CHANNEL_R, a), 10) for a in (180, 206, 232, 252)] \
    + [("Lake Canal", P(CANAL_R, a), 12) for a in (14, 52, 92, 122)] + [("Lake Canal", (250, -82), 8)] \
    + [("North River", (192, -386), 8), ("North River", (20, -296), 10), ("Royal Spillway", (-184, 262), 10),
       ("Garden Brook", (26, 300), 6), ("Lantern Brook", (-44, 290), 5), ("Twin Falls Run", (318, -300), 5),
       ("East River", (471, 38), 8)]
FALLS = [("Twin Falls", "Twin Falls Run", (309, -262), 40), ("Great Falls", "Great Falls Run", (440, -222), 80),
         ("East Falls", "East River", (166, 450), 160), ("Royal Falls", "Royal Spillway", (-165, 405), 12),
         ("Garden Falls", "Garden Brook", (58, 428), 10)]

# ======================= into metres and the world =======================
everything = [p for _, _, pts, _ in masses for p in pts] + [p for pts in lakes.values() for p in pts]
xs = [p[0] * SCALE for p in everything]; zs = [p[1] * SCALE for p in everything]
ORIGIN = (round(REGION_CENTRE[0] - (min(xs) + max(xs)) / 2), round(REGION_CENTRE[1] - (min(zs) + max(zs)) / 2))


def W(p):
    return [round(ORIGIN[0] + p[0] * SCALE, 2), round(ORIGIN[1] + p[1] * SCALE, 2)]


def Wpts(points):
    return [W(p) for p in points]


plan = {k: [] for k in ("tiers", "districts", "houses", "roads", "rivers", "lakes", "bridges", "falls", "walls", "towers", "gates",
                        "hedges", "sites", "flats", "notes", "edges", "grounds", "greens", "railways", "woods", "anchors")}
for name, colour, pts, note in masses:
    plan["districts"].append({"name": name, "color": colour, "note": note, "points": Wpts(pts[::2] if len(pts) > 80 else pts)})
for name, pts in rivers.items():
    plan["rivers"].append({"name": name, "width": max(p[2] for p in pts), "canal": False, "level": 0,
                           "points": [W(p) + [round(p[2], 1)] for p in pts[::2] + ([pts[-1]] if len(pts) % 2 == 0 else [])]})
for name, pts in lakes.items():
    plan["lakes"].append({"name": name, "level": 0, "points": Wpts(pts)})
for river, target, width in BRIDGES:
    pts = rivers[river]
    (x, z, w), (ux, uz) = nearest(pts, target)
    half = (w + 8) / 2 / SCALE     # spans the water with 4 m on each bank
    plan["bridges"].append({"name": "", "width": width, "deck": 0, "a": W((x - uz * half, z + ux * half)), "b": W((x + uz * half, z - ux * half))})
for name, river, target, drop in FALLS:
    (x, z, w), (ux, uz) = nearest(rivers[river], target)
    plan["falls"].append({"name": name, "x": W((x, z))[0], "z": W((x, z))[1], "yaw": round(math.atan2(ux, uz), 4),
                          "width": round(w, 1), "lip": 0, "drop": drop})

xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
footprint = (round(max(xs) - min(xs)), round(max(zs) - min(zs)))
BOUNDS = [round(min(xs) - 90), round(max(xs) + 90), round(min(zs) - 90), round(max(zs) + 90)]
plan["frame"] = {"origin": list(ORIGIN), "scale": SCALE, "bounds": BOUNDS,
                 "note": "origin: the centre plaza. Shape plan only: no heights yet; the whole region is flattened and rebuilt."}
plan["notes"].append({"x": W((300, -500))[0], "z": W((300, -500))[1], "text": "The rivers come down off the mountain here (not planned yet)"})

# ======================= the painting, straightened to the plan's scale =======================
painting = cv2.imread(os.path.join(HERE, "data", "reference_painting.png"))
source = np.float32([[640, 430], [1125, 415], [880, 290], [885, 592]])   # the inner city's edge: left, right, top, bottom
R = CENTRE_R * SCALE
pic_x0, pic_z0 = round(-700 * SCALE), round(-1000 * SCALE)
pic_w, pic_h = round(1900 * SCALE), round(1650 * SCALE)
target = np.float32([[-R, 0], [R, 0], [0, -R], [0, R]]) + np.float32([-pic_x0, -pic_z0])
flat = cv2.warpPerspective(painting, cv2.getPerspectiveTransform(source, target), (pic_w, pic_h), flags=cv2.INTER_LINEAR, borderValue=(40, 38, 35))
cv2.imwrite(os.path.join(HERE, "data", "painting_topdown.jpg"), flat, [cv2.IMWRITE_JPEG_QUALITY, 88])
references = {
    "painting": {"label": "Painting, straightened", "file": "canterlot/data/painting_topdown.jpg",
                 "x": ORIGIN[0] + pic_x0 + pic_w / 2, "z": ORIGIN[1] + pic_z0 + pic_h / 2, "width": pic_w},
    "shape": {"label": "Shape map", "file": "canterlot/shape_overlay.png",
              "x": (BOUNDS[0] + BOUNDS[1]) / 2, "z": (BOUNDS[2] + BOUNDS[3]) / 2, "width": BOUNDS[1] - BOUNDS[0]},
}
plan["reference"] = dict(image="painting", x=references["painting"]["x"], z=references["painting"]["z"], width=pic_w, turn=0, opacity=0.5)

with open(os.path.join(HERE, "canterlot_plan.json"), "w", encoding="utf-8") as f:
    json.dump(plan, f, indent="\t")
with open(os.path.join(HERE, "data", "canterlot.js"), "w", encoding="utf-8") as f:
    f.write("// Written by tools/town_planner/canterlot/make_canterlot_plan.py: the Canterlot tab's starting plan.\n")
    f.write("window.CANTERLOT = " + json.dumps({"blueprint": plan, "references": references,
                                                 "view": {"x": ORIGIN[0] + 40, "z": ORIGIN[1] + 40, "scale": 0.6}}) + ";\n")
print("centre plaza at world", ORIGIN, "| footprint %d x %d m" % footprint, "| bounds", BOUNDS)
print({k: len(v) for k, v in plan.items() if isinstance(v, list) and v})

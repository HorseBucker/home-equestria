"""Canterlot blueprint: the first plan of the remade Canterlot, laid out cleanly from the reference painting.

    python tools/town_planner/canterlot/make_canterlot_plan.py

Writes, in tools/town_planner/canterlot/:
  canterlot_plan.json          the plan (open it in the planner's Canterlot tab, or edit it there and save over it)
  data/canterlot.js            the same plan as the planner's starting blueprint, and where its pictures lie
  data/painting_topdown.jpg    the reference painting straightened to a top-down view, 1 px = 1 m

The city is designed in a local frame centred on the Sun and Moon Plaza (x east, z south, metres) and set into
the world so the game's own Canterlot station (world/railway/network_built.json) falls on the Star Quarter's
bastion. Heights are metres above the city's base, world y 240 (the station platform).

Everything is a parameter near the top: change a radius or a height and run it again.
"""
import json
import math
import os

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))

# ---- where the city sits ----
STATION = (783.0, -1983.5)        # the game's Canterlot station, world x z (fixed: the main game's railway)
STATION_LOCAL = (205.0, 320.0)    # where the plan puts it, local
ORIGIN = (STATION[0] - STATION_LOCAL[0], STATION[1] - STATION_LOCAL[1])   # world x z of the Sun Plaza
BASE_Y = 240.0                    # world y of height 0 (the station platform is 240.3)

# ---- the rings (metres from the Sun Plaza) ----
SUN_PLAZA = 34        # paved plaza radius
CROWN = 40            # Crown Circle (street centre)
MIDDLE = 110          # Middle Circle
PROMENADE = 190       # Rampart Promenade, inside the ring wall
RING_WALL = 200       # the Upper Ring's edge: a retaining wall with a balustrade
CANAL = 212           # Ring Canal centre line
CANAL_WIDTH = 14
OUTER_BANK = 222      # where the outer districts begin
LOW_CIRCLE = 290
MARKET_ROW = 365
FRONT = 432           # the south cliff edge
BASTION = 520         # the Station Bastion's edge
EAST_BANK = 468       # the Lower City and Blossom Hill end at the East River's bank
EAST_RIVER = 482

# ---- tiers: name, height (m above base), top (sloped tiers rise to this), colour ----
TIERS = {
    "Mountain": (10, 320, "#9d9184"),
    "Highmeadow": (16, 50, "#a8cf8a"),
    "North Bank": (6, 16, "#cde6ae"),
    "Blossom Hill": (4, 18, "#f2c4d6"),
    "Lower City": (0, 3, "#f1e1b0"),
    "Cliff Terraces": (-12, -8, "#9fc0d0"),
    "Upper Ring": (6, 12, "#f4c47a"),
    "Royal Plateau": (14, 14, "#c8a2e6"),
    "Castle Terrace": (18, 18, "#a77fd0"),
    "Sky Harbor": (6, 6, "#bfe2f2"),
}
# What a district holds at High density (render_canterlot.py estimates its buildings from these): lot = ground
# per building in m2 (with its yard), coverage = share of the open ground (not street, plaza, park or landmark) built on.
DENSITY = {
    "Crown Quarter": (220, 0.60), "Outer Ring": (130, 0.68), "Theatre Quarter": (130, 0.66), "Star Quarter": (130, 0.62),
    "Blossom Hill": (420, 0.30), "North Bank": (300, 0.40), "Highmeadow": (650, 0.22), "Royal Plateau": (0, 0),
    "Sky Harbor": (300, 0.35), "Royal Pools": (0, 0), "Amphitheatre Terrace": (0, 0), "Garden Terrace": (0, 0),
}
ROAD_LOOK = {"avenue": (12, 3), "street": (8, 2), "lane": (5, 0), "path": (3, 0), "trail": (3, 0)}   # width, sidewalk


def P(r, a):
    """The point r metres from the Sun Plaza at a degrees (0 east, 90 south, 180 west, 270 north)."""
    t = math.radians(a)
    return (r * math.cos(t), r * math.sin(t))


def arc(r, a0, a1, step=4.0):
    n = max(2, int(abs(a1 - a0) / step) + 1)
    return [P(r, a0 + (a1 - a0) * i / (n - 1)) for i in range(n)]


def circle(cx, cz, r, n=36):
    return [(cx + r * math.cos(2 * math.pi * i / n), cz + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def sector(a0, a1, r0, r1, step=4.0):
    return arc(r1, a0, a1, step) + arc(r0, a1, a0, step)


def box(cx, cz, w, d, yaw):
    """A w x d rectangle; its front (local +z) faces (sin yaw, cos yaw), as the planner places houses."""
    c, s = math.cos(yaw), math.sin(yaw)
    return [(cx + x * c + z * s, cz - x * s + z * c) for x, z in ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2))]


def facing(x, z, tx, tz):
    return math.atan2(tx - x, tz - z)


def W(p):
    """Local to world, rounded."""
    return [round(ORIGIN[0] + p[0], 2), round(ORIGIN[1] + p[1], 2)]


def Wl(points):
    return [W(p) for p in points]


def line_between(a, b, n=2):
    return [(a[0] + (b[0] - a[0]) * i / (n - 1), a[1] + (b[1] - a[1]) * i / (n - 1)) for i in range(n)]


plan = {"version": 1, "town": "canterlot", "tiers": [], "districts": [], "roads": [], "rivers": [], "lakes": [], "falls": [],
        "bridges": [], "walls": [], "towers": [], "gates": [], "hedges": [], "grounds": [], "greens": [], "woods": [],
        "sites": [], "houses": [], "railways": [], "notes": [], "edges": [], "flats": [], "fields": [], "landmarks": [], "anchors": []}


def tier(name, points, **extra):
    h, top, colour = TIERS[name]
    row = {"name": name, "height": h, "color": colour, "points": Wl(points)}
    if top != h: row["top"] = top
    row.update(extra)
    plan["tiers"].append(row)


def district(name, points, tier_name):
    lot, coverage = DENSITY.get(name, (0, 0))
    plan["districts"].append({"name": name, "tier": tier_name, "lot": lot, "coverage": coverage, "points": Wl(points)})


def road(kind, points, name="", width=None, sidewalk=None):
    w, s = ROAD_LOOK[kind]
    plan["roads"].append({"type": kind, "width": width or w, "sidewalk": s if sidewalk is None else sidewalk, "name": name, "points": Wl(points)})


def river(name, points, width, level, canal=False):
    plan["rivers"].append({"name": name, "width": width, "level": level, "canal": canal, "points": Wl(points)})


def bridge(name, a, b, width, deck):
    plan["bridges"].append({"name": name, "width": width, "deck": deck, "a": W(a), "b": W(b)})


def wall(name, points, style, height, closed=False, thickness=None):
    plan["walls"].append({"name": name, "style": style, "height": height, "thickness": thickness or (2.5 if style == "crenellated" else 1.2 if style == "plain" else 0.6),
                          "closed": closed, "points": Wl(points)})


def tower(name, p, radius, height, shape="round", roof="spire"):
    x, z = W(p)
    plan["towers"].append({"name": name, "x": x, "z": z, "radius": radius, "height": height, "shape": shape, "roof": roof})


def gate(name, p, yaw, width, style="arch"):
    x, z = W(p)
    plan["gates"].append({"name": name, "x": x, "z": z, "yaw": round(yaw, 4), "width": width, "style": style})


def falls(name, p, yaw, width, lip, drop):
    x, z = W(p)
    plan["falls"].append({"name": name, "x": x, "z": z, "yaw": round(yaw, 4), "width": width, "lip": lip, "drop": drop})


def site(name, kind, p, w, d, yaw, height, shape=None, note=""):
    x, z = W(p)
    row = {"name": name, "kind": kind, "x": x, "z": z, "yaw": round(yaw, 4), "width": w, "depth": d, "height": height,
           "points": Wl(shape if shape else box(p[0], p[1], w, d, yaw))}
    if note: row["note"] = note
    plan["sites"].append(row)


def hedge(points, height=1.6, width=1.0, name=""):
    plan["hedges"].append({"name": name, "height": height, "width": width, "points": Wl(points)})


# ======================= tiers and districts =======================
mountain = [(560, -790), (980, -900), (1000, -200), (950, 300), (700, 450), (470, 330), (430, 275)] + \
    [P(494, a) for a in (30, 20, 10, 0, -8)] + [(430, -150), (380, -185), (352, -260), (356, -364), (346, -494), (440, -610)]
tier("Mountain", mountain, note="slopes up from the East River and Highmeadow to the peaks behind the city")
river_north = [(560, -790), (440, -610), (346, -494), (280, -420), (200, -395), (120, -375), (55, -320), (10, -262), P(CANAL, 262)]
highmeadow = [P(OUTER_BANK, 258), (-50, -300), (-20, -420), (40, -520), (100, -640), (160, -760), (300, -805), (450, -825), (560, -790),
              (440, -610), (346, -494), (280, -420), (200, -395), (120, -375), (55, -320), (10, -262)]
tier("Highmeadow", highmeadow, note="rises north-east toward the mountain")
district("Highmeadow", highmeadow, "Highmeadow")
north_bank = arc(OUTER_BANK, 262, 338) + [(250, -110), (290, -185), (325, -260), (345, -360), (346, -480), (280, -420), (200, -395), (120, -375), (55, -320), (10, -262)]
tier("North Bank", north_bank, note="between the Ring Canal and the North River, rising north")
district("North Bank", north_bank, "North Bank")
blossom = sector(-14, 18, OUTER_BANK, 470)
tier("Blossom Hill", blossom, note="a rounded hill: low at the canal and the river, its crest at the Rotunda")
district("Blossom Hill", blossom, "Blossom Hill")


def lower_outer(a):
    if a < 36: return EAST_BANK
    if a < 40: return EAST_BANK + (BASTION - EAST_BANK) * (a - 36) / 4
    if a <= 66: return BASTION
    if a < 70: return BASTION + (FRONT - BASTION) * (a - 66) / 4
    return FRONT


def lower_sector(a0, a1):
    outer = [P(lower_outer(a), a) for a in np.arange(a0, a1 + 0.01, 2.0)]
    return outer + arc(OUTER_BANK, a1, a0)


lower = lower_sector(18, 126)
tier("Lower City", lower, note="rises gently from the cliff edge to the Ring Canal")
district("Star Quarter", lower_sector(18, 76), "Lower City")
district("Theatre Quarter", lower_sector(76, 126), "Lower City")
lobes = {"Royal Pools": (P(470, 127), 52, -12), "Amphitheatre Terrace": (P(447, 90), 46, -10), "Garden Terrace": (P(474, 79), 40, -8)}
for name, (c, r, h) in lobes.items():
    shape = circle(c[0], c[1], r, 32)
    plan["tiers"].append({"name": "Cliff Terraces", "height": h, "color": TIERS["Cliff Terraces"][2], "points": Wl(shape),
                          "note": name + ": hangs below the city edge"})
    district(name, shape, "Cliff Terraces")
ring = circle(0, 0, RING_WALL + 4, 90)
tier("Upper Ring", ring, note="a low dome: the ring wall's top is +6, the Sun and Moon Plaza +12")
district("Outer Ring", circle(0, 0, RING_WALL, 90), "Upper Ring")
district("Crown Quarter", circle(0, 0, MIDDLE, 60), "Upper Ring")
plateau = arc(226, 172, 130, 3) + [P(392, 130)] + arc(482, 134, 168, 2) + [P(392, 172)]
tier("Royal Plateau", plateau, note="the castle's grounds, walled, 8 m above the Upper Ring's edge")
district("Royal Plateau", plateau, "Royal Plateau")
CASTLE = P(415, 151)
castle_yaw = facing(CASTLE[0], CASTLE[1], 0, 0)
tier("Castle Terrace", box(CASTLE[0], CASTLE[1], 136, 124, castle_yaw), note="the castle stands on its own terrace")
harbor_quay = sector(228, 256, OUTER_BANK, 262, 2)
DOCKS = {"Western Mooring": ((-237, -164), 18), "Harbor Platform": ((-120, -300), 24), "Northwest Mooring": ((-218, -340), 20),
         "Dock Circle": ((-64, -404), 28), "Garden Wheel": ((-22, -604), 52), "North Mooring": ((54, -776), 22)}
tier("Sky Harbor", harbor_quay, note="Harbor Quay, on the cliff edge")
for name, (c, r) in DOCKS.items():
    plan["tiers"].append({"name": "Sky Harbor", "height": 6, "color": TIERS["Sky Harbor"][2], "points": Wl(circle(c[0], c[1], r, 28)),
                          "note": name + ": a platform on a stalk, over the drop"})
district("Sky Harbor", harbor_quay, "Sky Harbor")

# ======================= water =======================
river("Ring Canal", arc(CANAL, 0, 360, 4), CANAL_WIDTH, 0, canal=True)
river("North River", river_north, 10, 45)
river("Twin Falls Run", [(346, -494), (354, -364), (340, -250), (335, -190)], 6, 40)
river("Basin Canal", [(268, -128), (240, -92), P(CANAL, -16)], 12, 10, canal=True)
east_river = [(432, -128), (470, -60), P(EAST_RIVER, 0), P(EAST_RIVER, 12), P(EAST_RIVER, 22), P(486, 30), (418, 262)]
river("East River", east_river, 12, 8)
stream = [P(CANAL, 75), (62, 250), (70, 300), (74, 350), (79, 400), (84, 428)]
river("Garden Stream", stream, 6, 0, canal=True)
spill = [P(CANAL, 126), P(300, 125), P(380, 125), P(428, 126)]
river("Royal Spillway", spill, 6, 0, canal=True)
plan["lakes"].append({"name": "Falls Basin", "level": 10, "points": Wl([(350 + 88 * math.cos(t) * math.cos(0.25) - 50 * math.sin(t) * math.sin(0.25),
                                                                         -140 + 88 * math.cos(t) * math.sin(0.25) + 50 * math.sin(t) * math.cos(0.25))
                                                                        for t in np.linspace(0, 2 * math.pi, 40, endpoint=False)])})
for name, (c, r, h) in lobes.items():
    if name != "Amphitheatre Terrace":
        plan["lakes"].append({"name": name.replace("Terrace", "Pool").replace("Royal Pools", "Royal Pool"), "level": h - 1, "points": Wl(circle(c[0], c[1], r * 0.45, 24))})
falls("Great Falls", (468, -262), facing(468, -262, 350, -140), 26, 90, 80)
falls("Twin Falls", (352, -330), facing(352, -330, 340, -200), 8, 40, 26)
falls("Highmeadow Cascade", (346, -494), facing(346, -494, 280, -420), 10, 50, 6)
falls("East Falls", (418, 262), facing(0, 0, 418, 262), 14, 2, 170)
falls("Garden Falls", (84, 428), facing(0, 0, 84, 428), 6, -1, 7)
falls("Terrace Falls", P(512, 79), facing(0, 0, *P(512, 79)), 6, -9, 160)
falls("Royal Falls", P(428, 126), facing(0, 0, *P(428, 126)), 6, -1, 11)
falls("Pool Falls", P(520, 127), facing(0, 0, *P(520, 127)), 6, -13, 160)
for i, p in enumerate([(254, -110), (228, -80)]):
    falls("Basin Weir %d" % (i + 1), p, facing(p[0], p[1], *P(CANAL, -16)), 12, 7 - 4 * i, 3)

# ======================= streets =======================
road("street", arc(CROWN, 0, 360, 6), "Crown Circle")
road("street", arc(MIDDLE, 0, 360, 4), "Middle Circle")
road("avenue", arc(PROMENADE, 0, 360, 3), "Rampart Promenade", width=8, sidewalk=3)
GRAND = {60: "Station Avenue", 90: "Theatre Avenue", 150: "Royal Mile", 240: "Harbor Avenue", 330: "Falls Avenue"}
GATES = {0: "East Gate", 60: "Station Gate", 90: "Theatre Gate", 120: "Lantern Gate", 150: "Royal Gate", 240: "Harbor Gate", 300: "North Gate"}
for a in range(0, 360, 30):
    name = GRAND.get(a, "Spoke %d" % (a // 30 + 1))
    road("avenue" if a in GRAND else "street", [P(CROWN, a), P(RING_WALL - 1, a)], name)
for a in range(15, 360, 30):
    road("lane", [P(MIDDLE, a), P(PROMENADE, a)])
for a, name in GATES.items():
    w = 12 if a in GRAND else 8
    bridge(name.replace("Gate", "Bridge"), P(RING_WALL, a), P(OUTER_BANK + 2, a), w + 4, 5)
    gate(name, P(RING_WALL, a), math.radians(90 - a) + math.pi, w + 2, "portcullis" if a in (150, 240) else "arch")
    tower(name + " (left)", P(RING_WALL, a - 4), 4.5, 18)
    tower(name + " (right)", P(RING_WALL, a + 4), 4.5, 18)
# the Lower City
STAR = P(310, 60)
road("avenue", [P(OUTER_BANK, 60), P(310 - 32, 60)], "Station Avenue")
road("avenue", [P(OUTER_BANK, 90), P(FRONT - 34, 90)], "Theatre Avenue")
road("street", [P(OUTER_BANK, 120), P(FRONT - 6, 120)], "Lantern Street")
road("street", arc(LOW_CIRCLE, 18, 124, 3), "Low Circle")
road("street", arc(MARKET_ROW, 20, 124, 3), "Market Row")
road("path", arc(FRONT - 12, 70, 124, 3), "Edge Promenade", sidewalk=0, width=6)
for a, r0, r1 in ((105, LOW_CIRCLE, FRONT - 12), (30, OUTER_BANK, LOW_CIRCLE), (100, OUTER_BANK, LOW_CIRCLE), (112, MARKET_ROW, FRONT - 12),
                  (42, LOW_CIRCLE, MARKET_ROW)):
    road("lane", [P(r0, a), P(r1, a)])
for deg, length, name in ((0, 225, "Star Street"), (45, 70, "Station Walk"), (90, 125, "South Street"), (135, 120, "Bakers' Row"),
                          (180, 150, "West Star Street"), (315, 105, "Blossom Street")):
    t = math.radians(deg)
    road("street", [(STAR[0] + 33 * math.cos(t), STAR[1] + 33 * math.sin(t)), (STAR[0] + length * math.cos(t), STAR[1] + length * math.sin(t))], name)
for r, name in ((LOW_CIRCLE, "Low Circle Bridge"), (MARKET_ROW, "Market Row Bridge"), (FRONT - 12, "Promenade Bridge")):
    a = math.degrees(math.atan2(*reversed(min(stream, key=lambda p: abs(math.hypot(*p) - r)))))
    bridge(name, P(r, a - 3.2), P(r, a + 3.2), 10, 3)
for r, name in ((LOW_CIRCLE, "Spillway Bridge"), (MARKET_ROW, "Lantern Bridge")):
    bridge(name, P(r, 122.5), P(r, 128), 9, 3)
# Blossom Hill, the North Bank, Highmeadow and the mountain
ROTUNDA = (392, -36)
road("street", [P(OUTER_BANK, 0), P(EAST_BANK - 2, 0)], "Blossom Road")
road("lane", [P(300, 0), (330, -20), (360, -34), (ROTUNDA[0] - 12, ROTUNDA[1])], "Rotunda Walk")
road("lane", [P(OUTER_BANK, 20), P(300, 30), P(360, 34), P(EAST_BANK - 4, 30)], "Orchard Lane")
road("lane", [P(OUTER_BANK, -8), (250, -60)], "Basin Walk")
bridge("Blossom Bridge", P(EAST_BANK, 0), P(EAST_RIVER + 10, 0), 8, 9)
road("trail", [P(EAST_RIVER + 10, 0), (540, -60), (600, -120), (650, -170), (610, -230), (690, -280), (760, -350), (720, -420), (800, -480)], "Summit Trail")
road("street", [P(OUTER_BANK, 300), (150, -300), (180, -370)], "North Road")
bridge("North River Bridge", (180, -370), (200, -420), 10, 18)
road("street", [(200, -420), (216, -466)], "Observatory Road")
road("lane", [(216, -494), (260, -560), (330, -620), (300, -690), (400, -740)], "Highmeadow Lane")
road("lane", [(-30, -300), (20, -340), (120, -340)], "North Bank Lane")
road("lane", [P(OUTER_BANK, 330), (230, -170), (285, -215)], "Falls Lane")
road("lane", [(-30, -320), (0, -420), (60, -520)], "Cliff Walk")
# the Royal Plateau
road("avenue", [P(OUTER_BANK + 4, 150), P(347, 150)], "Royal Mile", sidewalk=4)
road("path", arc(312, 136, 164, 2), "Garden Walk", width=4)
# the Sky Harbor
road("avenue", [P(OUTER_BANK, 240), P(262, 240)], "Harbor Avenue", width=10)
for a, b, name in ((P(258, 232), (-237 + 14, -164 + 4), "Western Skywalk"), (P(258, 246), (-120 + 10, -300 + 20), "Harbor Skywalk"),
                   ((-120 - 20, -300 - 10), (-218 + 14, -340 + 6), "Mooring Skywalk"), ((-120 + 12, -300 - 20), (-64 - 14, -404 + 24), "Dock Skywalk"),
                   ((-64 + 4, -404 - 28), (-22 - 4, -604 + 52), "Wheel Skywalk"), ((-22 + 26, -604 - 46), (54 - 6, -776 + 21), "North Skywalk")):
    bridge(name, a, b, 5, 6)
# the cliff terraces: stairs down from the edge
road("path", [P(FRONT - 6, 90), P(447 - 34, 90)], "Amphitheatre Steps", width=10)
road("path", [P(FRONT - 12, 82), P(474 - 30, 80)], "Terrace Stair", width=4)
road("path", [P(FRONT - 12, 122), P(470 - 40, 124)], "Pool Stair", width=4)

# ======================= plazas, parks, trees =======================
plan["grounds"].append({"name": "Sun and Moon Plaza", "points": Wl(circle(0, 0, SUN_PLAZA, 48))})
plan["grounds"].append({"name": "Star Plaza", "points": Wl(circle(STAR[0], STAR[1], 32, 40))})
plan["grounds"].append({"name": "Castle Forecourt", "points": Wl(box(*P(344, 151), 76, 26, castle_yaw))})
plan["grounds"].append({"name": "Harbor Quay", "points": Wl(sector(232, 252, 236, 260, 2))})
plan["grounds"].append({"name": "Market Square", "points": Wl(circle(*P(330, 108), 22, 28))})
plan["grounds"].append({"name": "Station Forecourt", "points": Wl(box(174, 312, 40, 24, facing(205, 320, STAR[0], STAR[1])))})
park = [P(OUTER_BANK + 2, 66)] + [(p[0] - 16, p[1]) for p in stream[1:]] + [(p[0] + 18, p[1]) for p in stream[1:][::-1]] + [P(OUTER_BANK + 2, 84)]
plan["greens"].append({"name": "Garden Stream Park", "points": Wl(park)})
plan["greens"].append({"name": "Royal Gardens", "points": Wl(arc(234, 134, 166, 2) + arc(340, 166, 134, 2))})
plan["greens"].append({"name": "Rotunda Green", "points": Wl(circle(ROTUNDA[0], ROTUNDA[1], 30, 28))})
plan["greens"].append({"name": "Crown Gardens", "points": Wl(circle(0, 0, 25, 36))})
plan["woods"].append({"density": "sparse", "name": "Blossom orchards", "points": Wl(sector(-12, 16, 250, 460))})
plan["woods"].append({"density": "scattered", "points": Wl(north_bank)})
plan["woods"].append({"density": "scattered", "points": Wl(highmeadow)})
plan["woods"].append({"density": "medium", "points": Wl([(470, 330), (430, 275)] + [P(500, a) for a in (30, 20, 10, 0, -8)] +
                                                         [(450, -170), (520, -300), (700, -380), (900, -200), (950, 300), (700, 450)])})
plan["woods"].append({"density": "dense", "points": Wl([(520, -300), (430, -500), (560, -760), (900, -860), (960, -300), (700, -380)])})

# ======================= walls, towers, gates =======================
wall("Ring Wall", arc(RING_WALL, 0, 360, 3), "balustrade", 1.1, closed=True)
wall("West Rampart", arc(OUTER_BANK + 4, 172, 226, 3), "crenellated", 6)
for a in (180, 195, 210):
    tower("Rampart Tower", P(OUTER_BANK + 4, a), 6, 16, roof="crenellated")
wall("Royal Wall", arc(226, 130, 172, 3), "crenellated", 7)
wall("Royal Wall", [P(226, 172), P(392, 172), P(482, 168)], "crenellated", 7)
wall("Royal Wall", [P(226, 130), P(392, 130), P(482, 134)], "crenellated", 7)
for p in (P(226, 130), P(226, 172), P(392, 130), P(392, 172), P(482, 134), P(482, 168)):
    tower("Royal Wall Tower", p, 6.5, 24)
gate("Castle Gate", P(232, 150), math.radians(90 - 150) + math.pi, 14, "portcullis")
wall("Front Parapet", [P(FRONT, a) for a in np.arange(126, 69.9, -2)] + [P(BASTION, 66)], "balustrade", 1.1)
wall("Bastion Wall", arc(BASTION, 66, 40, 2) + [P(EAST_BANK, 36)], "crenellated", 5)
tower("Bastion Tower", P(BASTION, 66), 7, 20, roof="crenellated")
tower("Bastion Tower", P(BASTION, 40), 7, 20, roof="crenellated")
for name, (c, r, h) in lobes.items():
    wall(name + " Balustrade", circle(c[0], c[1], r, 32), "balustrade", 1.1, closed=True)
wall("Harbor Balustrade", arc(262, 228, 256, 2), "balustrade", 1.1)
wall("Garden Wheel Balustrade", circle(-22, -604, 52, 32), "balustrade", 1.1, closed=True)
tower("Highmeadow Observatory", (216, -480), 8, 30, roof="dome")
tower("Harbor Beacon", (54, -776), 3.5, 22)
tower("Rotunda Belfry", (ROTUNDA[0] + 22, ROTUNDA[1] - 18), 3, 14, shape="square", roof="spire")

# ======================= hedges =======================
MAZE = P(290, 141)
maze_yaw = facing(MAZE[0], MAZE[1], *P(290, 150))


def rotated(points, centre, yaw):
    c, s = math.cos(yaw), math.sin(yaw)
    return [(centre[0] + x * c + z * s, centre[1] - x * s + z * c) for x, z in points]


for k, half in enumerate((22, 16, 10, 4)):
    gap = 3.0
    side = k % 4                                   # each ring opens on a different side
    corners = [(-half, -half), (half, -half), (half, half), (-half, half)]
    ring_pts = corners[side:] + corners[:side] + [corners[side]]
    a, b = ring_pts[0], ring_pts[1]
    mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    ux, uz = (b[0] - a[0]) / (2 * half), (b[1] - a[1]) / (2 * half)
    start = (mid[0] + ux * gap, mid[1] + uz * gap)
    end = (mid[0] - ux * gap, mid[1] - uz * gap)
    hedge(rotated([start] + ring_pts[1:-1] + [ring_pts[-1], end], MAZE, maze_yaw), 2.2, 1.2, "Royal Maze" if k == 0 else "")
    if half > 6:
        bar = [(0, half), (0, half - 6)] if side % 2 == 0 else [(half, 0), (half - 6, 0)]
        hedge(rotated(bar, MAZE, maze_yaw), 2.2, 1.2)
PARTERRE = P(290, 160)
for sx in (-1, 1):
    for sz in (-1, 1):
        hedge(rotated([(sx * 4, sz * 20), (sx * 20, sz * 20), (sx * 20, sz * 4)], PARTERRE, maze_yaw), 0.9, 0.8, "Parterre" if sx == sz == -1 else "")
        hedge(rotated([(sx * 4, sz * 13), (sx * 13, sz * 13), (sx * 13, sz * 4)], PARTERRE, maze_yaw), 0.9, 0.8)
for side in (-1, 1):
    hedge([P(240, 150 + side * 2.6), P(330, 150 + side * 1.75)], 1.2, 1.0, "Royal Mile hedge" if side < 0 else "")
for k in range(12):
    hedge(arc(28, k * 30 + 5, k * 30 + 25, 5), 0.9, 0.8, "Sun Plaza hedges" if k == 0 else "")

# ======================= landmarks and shop slots =======================
site("Canterlot Castle", "landmark", CASTLE, 120, 110, castle_yaw, 150, note="the dev's model; ask early whether its rooms must fit inside")
site("Royal Guard Barracks", "civic", P(330, 134), 46, 18, facing(*P(330, 134), *P(330, 150)), 12)
site("Sun and Moon Fountain", "landmark", (0, 0), 18, 18, 0, 8, shape=circle(0, 0, 9, 24))
site("Canterlot Library", "landmark", P(76, 195), 40, 26, facing(*P(76, 195), 0, 0), 18)
site("Canterlot Carousel", "shop", P(76, 45), 24, 18, facing(*P(76, 45), 0, 0), 14, note="Rarity's Canterlot boutique: clothes, hats, glasses")
site("Canterlot Cafe", "shop", P(128, 97.5), 20, 15, facing(*P(128, 97.5), 0, 0), 10)
DONUT = (STAR[0] - 6, STAR[1] - 50)
site("Donut Joe's", "shop", DONUT, 15, 12, facing(DONUT[0], DONUT[1], *STAR), 9)
site("Home goods shop", "shop", P(128, 67.5), 20, 15, facing(*P(128, 67.5), 0, 0), 10, note="mod shelf slots: furniture, decor, TVs")
site("Toy and game shop", "shop", P(128, 52.5), 18, 14, facing(*P(128, 52.5), 0, 0), 10, note="mod shelf slots: board games")
site("Music shop", "shop", P(402, 104), 18, 14, facing(*P(402, 104), *P(FRONT - 12, 104)), 10, note="mod shelf slots: instruments, records")
site("Florist", "shop", P(236, 9), 14, 12, facing(*P(236, 9), *P(236, 0)), 8, note="mod shelf slots: flowers")
STATION_HALL = (STATION_LOCAL[0] - 15.5, STATION_LOCAL[1] + 4.2)
site("Canterlot Station", "civic", STATION_HALL, 80, 22, math.atan2(0.25882, 0.96593) - math.pi / 2, 16,
     note="stands beside the game's track; its platform end is fixed")
amph = [P(447, 90)] + [(P(447, 90)[0] + 40 * math.cos(t), P(447, 90)[1] - 40 * math.sin(t)) for t in np.linspace(0, math.pi, 19)]
site("Amphitheatre", "landmark", P(447, 90), 80, 40, 0, 6, shape=[(p[0], p[1] + 0) for p in amph][1:],
     note="seats step down from the street to a stage at the terrace's edge")
site("Sky Harbor Terminal", "civic", P(250, 240), 36, 18, facing(*P(250, 240), 0, 0), 12)
site("Blossom Rotunda", "landmark", ROTUNDA, 20, 20, 0, 12, shape=circle(ROTUNDA[0], ROTUNDA[1], 10, 24))
site("Summit Lookout", "landmark", (800, -480), 24, 24, 0, 4, shape=circle(800, -480, 12, 24), note="+140 m above the city")
site("Market Hall", "civic", P(330, 96), 30, 18, facing(*P(330, 96), *P(330, 108)), 12)

# ======================= the rail (fixed) =======================
built = json.load(open(os.path.join(ROOT, "world/railway/network_built.json"), encoding="utf-8"))


def find_segment(node, ident):
    if isinstance(node, dict):
        if node.get("id") == ident and "points" in node: return node
        for v in node.values():
            found = find_segment(v, ident)
            if found: return found
    elif isinstance(node, list):
        for v in node:
            found = find_segment(v, ident)
            if found: return found
    return None


track = find_segment(built, "seg33")["points"]
inside = [p for p in track if p[2] < ORIGIN[1] + 640]
plan["railways"].append({"name": "Canterlot Express (the game's track: fixed)", "fixed": True,
                         "points": [[round(p[0], 2), round(p[2], 2)] for p in inside[::2] + [inside[-1]]],
                         "heights": [round(p[1] - BASE_Y, 1) for p in inside[::2] + [inside[-1]]]})
plan["anchors"].append({"id": "canterlot_station", "label": "Canterlot station (the game's: fixed)", "x": STATION[0], "z": STATION[1],
                        "yaw": round(math.atan2(0.25882, 0.96593), 4)})

# ======================= notes, the rebuilt area, the frame =======================
for p, text in (((300, 400), "The rail climbs in a spiral under here (0 to -86 m): no deep cellars or water over it"),
                ((240, 575), "Rail tunnel mouth in the cliff face, 86 m below the city"),
                ((-470, 60), "Cliff below the castle: rock meshes (terrain cannot overhang)"),
                ((-300, -560), "Sky Harbor: airships moor here, toward Cloudsdale")):
    x, z = W(p)
    plan["notes"].append({"x": x, "z": z, "text": text})
plan["edges"].append({"flatten": False, "height": None, "points": Wl([(-580, -860), (1000, -940), (1030, 480), (620, 600), (-580, 600)])})
BOUNDS = [round(ORIGIN[0] - 600, 1), round(ORIGIN[0] + 1050, 1), round(ORIGIN[1] - 960, 1), round(ORIGIN[1] + 620, 1)]
plan["frame"] = {"origin": [ORIGIN[0], ORIGIN[1]], "base_y": BASE_Y, "bounds": BOUNDS,
                 "note": "origin: the Sun and Moon Plaza's centre. Heights in the plan are metres above base_y."}

# ======================= the painting, straightened =======================
painting = cv2.imread(os.path.join(HERE, "data", "reference_painting.png"))
# the inner ring's edge at its left, right, top and bottom in the painting, and where they lie on the ground
source = np.float32([[640, 430], [1125, 415], [880, 290], [885, 592]])
R = RING_WALL
target = np.float32([[-R, 0], [R, 0], [0, -R], [0, R]])
pic_x0, pic_z0, pic_w, pic_h = -700, -1000, 1900, 1650      # local metres the straightened picture covers
target += np.float32([-pic_x0, -pic_z0])
homography = cv2.getPerspectiveTransform(source, target)
flat = cv2.warpPerspective(painting, homography, (pic_w, pic_h), flags=cv2.INTER_LINEAR, borderValue=(40, 38, 35))
cv2.imwrite(os.path.join(HERE, "data", "painting_topdown.jpg"), flat, [cv2.IMWRITE_JPEG_QUALITY, 88])
references = {
    "painting": {"label": "Painting, straightened", "file": "canterlot/data/painting_topdown.jpg",
                 "x": round(ORIGIN[0] + pic_x0 + pic_w / 2, 2), "z": round(ORIGIN[1] + pic_z0 + pic_h / 2, 2), "width": pic_w},
    "blueprint": {"label": "Blueprint diagram", "file": "canterlot/blueprint_overlay.png",
                  "x": round((BOUNDS[0] + BOUNDS[1]) / 2, 2), "z": round((BOUNDS[2] + BOUNDS[3]) / 2, 2), "width": round(BOUNDS[1] - BOUNDS[0], 2)},
}
plan["reference"] = dict(image="painting", x=references["painting"]["x"], z=references["painting"]["z"], width=pic_w, turn=0, opacity=0.5)

with open(os.path.join(HERE, "canterlot_plan.json"), "w", encoding="utf-8") as f:
    json.dump(plan, f, indent="\t")
with open(os.path.join(HERE, "data", "canterlot.js"), "w", encoding="utf-8") as f:
    f.write("// Written by tools/town_planner/canterlot/make_canterlot_plan.py: the Canterlot tab's starting blueprint.\n")
    f.write("window.CANTERLOT = " + json.dumps({"blueprint": plan, "references": references, "view": {"x": ORIGIN[0] + 180, "z": ORIGIN[1] - 120, "scale": 0.55}}) + ";\n")
counts = {k: len(v) for k, v in plan.items() if isinstance(v, list) and v}
print("Sun Plaza at world", ORIGIN, "base y", BASE_Y, "bounds", BOUNDS)
print(counts)

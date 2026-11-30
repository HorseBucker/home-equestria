"""Canterlot shape plan, third pass: the Sky Harbor as drawn by hand in V3, brought to scale, and the East River as a moat.

    python tools/town_planner/canterlot/refine_harbor_moat.py [in.json] [out.json]

In defaults to ../canterlot_planV3.json, out to canterlot_plan.json (and the tab's starting plan, data/canterlot.js).
Everything else drawn by hand is kept as it is.

  Sky Harbor   the hand-drawn layout (which platform joins which, which way each one sits, where the stairs are)
               rebuilt at airship scale: platforms about two thirds of the drawn size, causeways shortened to
               match, boarding fingers about 30 m long to a mooring pad (an airship of about 60 m ties up alongside),
               and the joins filleted so each part reads as one built structure
  East River   no longer meanders: it runs smooth against the South city's wall from the lake to the East Falls,
               widening steadily, and the South city's edge follows it
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "canterlot_planV3.json")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "canterlot_plan.json")
V2 = os.path.join(HERE, "canterlot_planV2.json")     # the East River's smooth course, as drawn before it meandered

plan = json.load(open(SRC, encoding="utf-8"))
districts = plan["districts"]
DOCK_NAMES = ("dock", "viewing area", "Sky Harbor")
hand_docks = [d for d in districts if d["name"] in DOCK_NAMES]
masses = [d for d in districts if d not in hand_docks]
connector = next(d for d in masses if "connector" in d["name"].lower())
lower = next(d for d in masses if d["name"] == "Lower crescent")

# ======================= the East River, a moat against the South city's wall =======================
BANK = 1                                    # m of ground past the moat's far side, as on the other edge rivers
river = next(r for r in plan["rivers"] if r["name"] == "East River")
smooth = next(r for r in json.load(open(V2, encoding="utf-8"))["rivers"] if r["name"] == "East River")["points"]


def resample(pts, step):
    out = [list(pts[0])]
    for a, b in zip(pts, pts[1:]):
        n = max(1, int(math.dist(a[:2], b[:2]) // step))
        for i in range(1, n + 1):
            t = i / n
            out.append([a[k] + (b[k] - a[k]) * t for k in range(3)])
    return out


pts = np.array(resample(smooth, 3.0))
# a light pass, ends pinned: takes out the kinks left by hand without moving the course
for _ in range(6):
    pts[1:-1, :2] = (pts[:-2, :2] + 2 * pts[1:-1, :2] + pts[2:, :2]) / 4
w = np.interp(np.linspace(0, 1, len(pts)), [0, 1], [pts[0, 2], pts[-1, 2]])      # widening steadily, lake to falls
pts[:, 2] = np.round(w * 2) / 2
river["points"] = [[round(float(x), 2), round(float(z), 2), float(v)] for x, z, v in pts[::3].tolist() + ([pts[-1].tolist()] if (len(pts) - 1) % 3 else [])]
river["width"] = float(max(p[2] for p in river["points"]))
river.pop("note", None)

# the South city runs out to the moat's far bank, and no further
south = next(d for d in masses if d["name"] == "South city")
B = plan["frame"]["bounds"]
gx0, gz0 = B[0] - 300, B[2] - 300
W, H = int(B[1] - B[0] + 600), int(B[3] - B[2] + 600)          # 1 m per pixel
px = lambda ps: np.round(np.array([[p[0] - gx0, p[1] - gz0] for p in ps], np.float32)).astype(np.int32)


def disc(r):
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))


rp = np.array(river["points"])
tang = np.gradient(rp[:, :2], axis=0); tang /= np.linalg.norm(tang, axis=1, keepdims=True)
normal = np.stack([-tang[:, 1], tang[:, 0]], 1)
sc = np.zeros((H, W), np.uint8); cv2.fillPoly(sc, [px(south["points"])], 1)
centroid = np.argwhere(sc).mean(0)[::-1] + [gx0, gz0]
side = np.sign(((centroid - rp[:, :2]) * normal).sum(1).mean())          # +1: the normal points into the city
far = rp[:, :2] - side * normal * (rp[:, 2:3] / 2 + BANK)                 # the far bank
inner = rp[:, :2] + side * normal * (rp[:, 2:3] / 2 + 45)                 # 45 m into the city
band = np.zeros_like(sc); cv2.fillPoly(band, [px(np.vstack([far, inner[::-1]]))], 1)
others = np.zeros_like(sc)
for d in masses:
    if d is not south: cv2.fillPoly(others, [px(d["points"])], 1)
beyond = np.zeros_like(sc)                                                 # everything past the far bank
out_far = far - side * normal * 400
beyond_poly = np.vstack([far, out_far[::-1]])
cv2.fillPoly(beyond, [px(beyond_poly)], 1)
sc = ((sc | band) & (1 - beyond)).astype(np.uint8)
sc[(others > 0) & (band > 0)] = 0
lake = np.zeros_like(sc)                                                   # and runs in under Falls Lake's south shore
for l in plan["lakes"]: cv2.fillPoly(lake, [px(l["points"])], 1)
sc |= cv2.dilate(lake, disc(6)) & cv2.dilate(sc, disc(20)) & (1 - others) & (1 - beyond)
sc = cv2.morphologyEx(cv2.morphologyEx(sc, cv2.MORPH_OPEN, disc(6)), cv2.MORPH_CLOSE, disc(10))
comp, n = ndimage.label(sc)
sc = (comp == 1 + int(np.argmax(ndimage.sum(sc, comp, range(1, n + 1))))).astype(np.uint8)


def outline(mask, x0, z0, scale=1.0, eps=0.8, window=7):
    contours, _ = cv2.findContours(mask.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    out = []
    for c in sorted(contours, key=cv2.contourArea, reverse=True):
        c = c[:, 0, :].astype(np.float32); k = len(c); h = window // 2
        c = np.array([c[[(i + j) % k for j in range(-h, h + 1)]].mean(0) for i in range(k)], np.float32)
        c = cv2.approxPolyDP(c.reshape(-1, 1, 2), eps, True)[:, 0, :]
        out.append(([[round(x0 + (float(u) + 0.5) * scale, 2), round(z0 + (float(v) + 0.5) * scale, 2)] for u, v in c], cv2.contourArea(c) * scale * scale))
    return out


south["points"] = outline(sc, gx0, gz0)[0][0]
south["note"] = "the lower city below the canal; its east and south walls stand on the East River, its moat"

# ======================= the Sky Harbor =======================
# Read off the hand-drawn V3 harbor: where each platform sits and which way it leaves its parent. Sizes are set
# here, at airship scale: an airship about 60 m long moors alongside a 30 m boarding finger and its end pad.
STAIR = 10           # m wide: the stairs between levels
WALK = 9             # m wide: causeways
FINGER = 7           # m wide: boarding fingers
FINGER_LEN = 30      # m out from a platform's rim to the pad's centre
PAD = 9              # m: radius of the mooring pad at a finger's end


def unit(a, b):
    d = (b[0] - a[0], b[1] - a[1]); n = math.hypot(*d)
    return (d[0] / n, d[1] / n)


def along(p, u, s):
    return (p[0] + u[0] * s, p[1] + u[1] * s)


def ang(deg):
    t = math.radians(deg)
    return (math.cos(t), math.sin(t))


hx0, hz0, HR = 200.0, -2850.0, 0.5            # the harbor is drawn at 0.5 m per pixel
HW, HH = int(900 / HR), int(800 / HR)
hp = lambda p: (int(round((p[0] - hx0) / HR * 4)), int(round((p[1] - hz0) / HR * 4)))
hmask = np.zeros((HH, HW), np.uint8)


def capsule(a, b, w):
    cv2.line(hmask, hp(a), hp(b), 1, max(1, int(round(w / HR))), cv2.LINE_8, 2)
    for p in (a, b): cv2.circle(hmask, hp(p), int(round(w / 2 / HR * 4)), 1, -1, cv2.LINE_8, 2)


def platform(c, r):
    cv2.circle(hmask, hp(c), int(round(r / HR * 4)), 1, -1, cv2.LINE_8, 2)


def finger(c, r, u, length=FINGER_LEN, pad=PAD):
    end = along(c, u, r + length)
    capsule(along(c, u, r - 2), end, FINGER); platform(end, pad)
    return end


notes_at = {}                                  # the hand-written notes, moved with the platforms they describe

# --- up the mountain: the middle dock, the upper dock with its west ledge, the viewing area ---
foot = (701.0, -2337.0)                        # the connector's north rim, where the first stairs start (note 1)
mid_r = 50
mid = along(foot, unit(foot, (720, -2424)), 16 + mid_r)
capsule(foot, along(mid, unit(mid, foot), mid_r - 2), STAIR); platform(mid, mid_r)
notes_at["Stairs leading up to dock"] = along(foot, unit(foot, mid), 8)
up_r = 82
up = along(mid, unit((720, -2424), (805, -2608)), mid_r + 18 + up_r)
capsule(along(mid, unit(mid, up), mid_r - 2), along(up, unit(up, mid), up_r - 2), STAIR); platform(up, up_r)
notes_at["Stairs leading even higher"] = along(mid, unit(mid, up), mid_r + 9)
ledge = [along(up, ang(a), up_r - 4) for a in range(140, 216, 3)] +         [along(up, ang(a), up_r + 16 * math.sin(math.pi * (a - 140) / 75) ** 0.5) for a in range(215, 139, -3)]   # the ledge, tapering into the rim
cv2.fillPoly(hmask, [np.array([hp(p) for p in ledge], np.int32)], 1, cv2.LINE_8, 2)
view_r = 30
view = along(up, unit((805, -2608), (998, -2714)), up_r + 22 + view_r)
capsule(along(up, unit(up, view), up_r - 2), along(view, unit(view, up), view_r - 2), STAIR); platform(view, view_r)
notes_at["stairs leading up to this platform"] = along(up, unit(up, view), up_r + 11)

# --- out over the drop from the ledge: the North Hub, its three fingers, a finger off its causeway ---
hub_r = 32
hub = along(up, unit((805, -2608), (529, -2575)), up_r + 16 + 50 + hub_r)
a, b = along(up, unit(up, hub), up_r + 10), along(hub, unit(hub, up), hub_r - 2)
capsule(a, b, 14); platform(hub, hub_r)
finger(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), 6, unit((630, -2574), (634, -2534)))
for tip in ((518, -2685), (410, -2600), (430, -2515)):
    finger(hub, hub_r, unit((529, -2575), tip))
notes_at["this part is sticking out"] = hub

# --- the West Hub, on a causeway from the connector, with a long arm out to a mooring platform ---
west_foot = (614.0, -2312.0)                   # the connector's west rim
west_u = unit(west_foot, (485, -2419))
west_r = 24
west = along(west_foot, west_u, 0.8 * 164)
capsule(west_foot, along(west, west_u, -(west_r - 2)), WALK); platform(west, west_r)
arm_u = unit((485, -2419), (345, -2393))
moor = along(west, arm_u, west_r + 62 + 16)
capsule(along(west, arm_u, west_r - 2), moor, WALK); platform(moor, 16)
finger(west, west_r, unit((485, -2419), (476, -2448)), 18, 7)
notes_at["this area is connected to the upper crescent connector"] = west
door = along(west_foot, west_u, 0.585 * math.dist(west_foot, west))   # where the stairs come up inside (note 7)
notes_at["door here with stairs inside"] = door

# --- the Lower Hub, on the lower crescent's rim: a finger west, a walk up to the door, a small pier ---
low_r = 18
low = (414.0, -2252.0)
platform(low, low_r)
finger(low, low_r, unit(low, (312, -2240)), 62, 13)
bend = (417.0, -2321.0)
capsule(along(low, unit(low, bend), low_r - 2), bend, FINGER); platform(bend, 7)
capsule(bend, door, FINGER)
k = 0.42
stub = (bend[0] + (door[0] - bend[0]) * k, bend[1] + (door[1] - bend[1]) * k)
finger(stub, 3, unit((453, -2345), (454, -2367)), 16, 6)
notes_at["this part is connected to the lower crescent"] = low

# --- a small pier on the lower crescent's west rim ---
small = (372.0, -2123.0)
platform(small, 12)
finger(small, 12, unit(small, (336, -2126)), 26, 7)

# join to the connector and the crescent, fillet the joins, then trace
anchor = np.zeros_like(hmask)
for d in (connector, lower):
    cv2.fillPoly(anchor, [np.array([hp(p) for p in d["points"]], np.int32)], 1, cv2.LINE_8, 2)
joined = cv2.morphologyEx(hmask | anchor, cv2.MORPH_CLOSE, disc(int(4 / HR)))
hmask = (joined & ((1 - anchor) | hmask)).astype(np.uint8)          # under the anchors only where it was drawn
hmask = cv2.morphologyEx(hmask, cv2.MORPH_OPEN, disc(int(1.5 / HR)))
pieces = [(p, a) for p, a in outline(hmask, hx0, hz0, HR, eps=0.6, window=5) if a > 150]
NOTE = ("the hand-drawn harbor at airship scale: platforms about two thirds of the drawn size, causeways to match, "
        "30 m boarding fingers to mooring pads (a 60 m airship ties up alongside)")
harbor = [{"name": "Sky Harbor", "color": "#bfe0f0", "note": NOTE, "points": p} for p, _ in pieces]
area = sum(a for _, a in pieces)

for n in plan["notes"]:
    for key, at in notes_at.items():
        if n["text"].startswith(key):
            n["x"], n["z"] = round(at[0], 2), round(at[1], 2)

# ======================= write it =======================
plan["districts"] = harbor + masses
xs = [p[0] for d in plan["districts"] for p in d["points"]]; zs = [p[1] for d in plan["districts"] for p in d["points"]]
plan["frame"]["bounds"] = [round(min(xs) - 90), round(max(xs) + 90), round(min(zs) - 90), round(max(zs) + 90)]
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(plan, f, indent="\t")

js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
data["blueprint"] = plan
b = plan["frame"]["bounds"]
data["references"]["shape"].update(x=(b[0] + b[1]) / 2, z=(b[2] + b[3]) / 2, width=b[1] - b[0])
with open(js, "w", encoding="utf-8") as f:
    f.write("// Written by tools/town_planner/canterlot/make_canterlot_plan.py and its refine scripts: the Canterlot tab's starting plan.\n")
    f.write("window.CANTERLOT = " + json.dumps(data) + ";\n")
print("wrote", os.path.relpath(OUT, HERE), "| bounds", plan["frame"]["bounds"], "| harbor pieces", len(harbor),
      "| harbor %.1f ha" % (area / 1e4), "| East River %g-%g m" % (rp[0, 2], rp[-1, 2]))

"""Canterlot V6: the castle's district a perfect circle, the Centre round with its river ringing it, and everything
round them hugging them, as in the painting.

    python tools/town_planner/canterlot/round_castle.py <in plan> [out=canterlot_planV6.json]

Run on the plan after trace_water.py (the mountain's rivers and the Falls Lake traced from the painting). Writes the
plan and the planner's starting plan (data/canterlot.js).

  Centre      a circle, CENTRE_R about its fitted centre
  ring river  round the Centre on a circle half its width out, from the north round the west and south:
                the North River sweeps in from the north-east and runs on round the Centre's north-west (tangentially,
                at NORTH_JOIN degrees) as the Castle Channel;
                the Lake Canal leaves the Falls Lake's south-west shore CANAL_OUT m wide, sweeps down and meets the
                Centre tangentially on its east (LAKE_JOIN degrees), then runs round its south RING_W wide;
                both reach the castle as its moat (MOAT_W), at the point where the castle touches the ring
  castle      a circle CASTLE_R round, CASTLE_ANGLE round the Centre, touching the ring river's outer bank
  moat        from that touching point both ways round the castle's wall (MOAT_W) to the two basins, where it bends
              out and falls over the pool's lip
  basins      round bowls almost filled by their pools, touching the castle: the West Pool's to the castle's north,
              the Royal Spillway's to its south-east (toward where the painting has it); the viewing area beside the
              Royal one, on the South city's side
  districts   every district round the Centre and the castle rebuilt by area: its old ground plus the bare ground
              beside it up to the rivers and walls, each cell to the nearest district, cut back to every river's
              banks, the walls and the basins; no wedges, gaps or slivers
  footprint   the castle stays off it (it hangs); the ground the old castle left to the districts, and the basins,
              join it
  bridges     every bridge over a river re-centred across it, square to it, at least its width + 4 m long
"""
import json
import math
import os
import sys

import cv2
import numpy as np
from matplotlib.path import Path
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1]
DST = os.path.join(HERE, sys.argv[2] if len(sys.argv) > 2 else "canterlot_planV6.json")
CENTRE_R = 115.5                   # m: the Centre's radius (its V5 size)
CASTLE_R = 55.0                    # m: the castle's grounds (the painting's disc: about 55 m)
CASTLE_ANGLE = 150.0               # degrees round the Centre (x east, z south): where the painting has it
MOAT_W = 7.5                       # m: the moat (the ring river where it passes the castle, and both branches)
RING_W = 10.0                      # m: the ring river round the Centre's south
CANAL_OUT = 15.0                   # m: the Lake Canal where it leaves the Falls Lake
NORTH_W = 6.5                      # m: the North River where it joins the ring
NORTH_JOIN, LAKE_JOIN = 255.0, 40.0  # degrees round the Centre where the North River and the Lake Canal meet it
LAKE_OUTLET = (1032.0, -2322.0)    # where the painted river leaves the Falls Lake
CANAL_COURSE = [(1022, -2315), (1004, -2301), (981, -2285), (960, -2265)]   # the painted river's middle (measured)
ROYAL_TOWARD = (725.0, -2060.0)    # the Royal Spillway's basin in the painting (it touches the castle on this side)
BASINS = {"West Channel": ("West Falls", 21.0, 30), "Royal Spillway": ("Royal Falls", 25.0, 35)}  # rim radius, fall drop
RIM = 4.0                          # m: a basin's rim round its pool
STEP = 2.5                         # m between river points
Q = 0.25                           # m per cell, rebuilding districts
REACH = 32.0                       # m: a district's edge this near a river, a wall or a basin is brought to it
THROUGH = ("Garden Brook",)        # rivers that run through a district (every other river is a district's edge)

plan = json.load(open(SRC, encoding="utf-8"))
D = {}
for d in plan["districts"]: D.setdefault(d["name"], []).append(d)
R_ = {r["name"]: r for r in plan["rivers"] if r.get("name")}
old_centre = np.array(D["Centre"][0]["points"], float)[:, :2]
old_castle = np.array(D["Castle"][0]["points"], float)[:, :2]
u = lambda deg: np.array([math.cos(math.radians(deg)), math.sin(math.radians(deg))])
ang_of = lambda p, c: math.degrees(math.atan2(p[1] - c[1], p[0] - c[0])) % 360
A = np.c_[2 * old_centre, np.ones(len(old_centre))]
sol = np.linalg.lstsq(A, (old_centre ** 2).sum(1), rcond=None)[0]
Cc = sol[:2]
Pc = Cc + (CENTRE_R + MOAT_W + CASTLE_R) * u(CASTLE_ANGLE)
T = Cc + (CENTRE_R + MOAT_W / 2) * u(CASTLE_ANGLE)            # where the castle touches the ring: the confluence
TOUCH = (CASTLE_ANGLE + 180) % 360                           # that point's angle round the castle
sm = lambda t: (lambda t: t * t * (3 - 2 * t))(min(max(t, 0.0), 1.0))
P2 = lambda p: [round(float(p[0]), 2), round(float(p[1]), 2)]


def circle(c, r, step=STEP):
    n = max(48, int(2 * math.pi * r / step))
    return [c + r * u(a) for a in np.linspace(0, 360, n, endpoint=False)]


def hermite(p0, t0, p1, t1, step=STEP):
    """A smooth curve from p0 (heading t0) to p1 (arriving heading t1)."""
    L = np.hypot(*(p1 - p0))
    m0, m1 = t0 / np.linalg.norm(t0) * L, t1 / np.linalg.norm(t1) * L
    n = max(3, int(L * 1.3 / step))
    s = np.linspace(0, 1, n)[:, None]
    return (2 * s ** 3 - 3 * s ** 2 + 1) * p0 + (s ** 3 - 2 * s ** 2 + s) * m0 + (-2 * s ** 3 + 3 * s ** 2) * p1 + (s ** 3 - s ** 2) * m1


def ring_arc(a0, a1, w_at, step=STEP):
    """Points round the Centre from angle a0 to a1 (the given way), each half its width out."""
    n = max(2, int(abs(a1 - a0) / 360 * 2 * math.pi * CENTRE_R / step) + 1)
    out = []
    for k, a in enumerate(np.linspace(a0, a1, n)):
        w = w_at(k / (n - 1))
        p = Cc + (CENTRE_R + w / 2) * u(a); out.append(P2(p) + [round(w, 2)])
    return out


def width_curve(pts, w0, w1):
    n = len(pts)
    return [P2(p) + [round(w0 + (w1 - w0) * sm(i / max(1, n - 1)), 2)] for i, p in enumerate(pts)]


# ======================= the Centre and the castle =======================
D["Centre"][0]["points"] = [P2(p) for p in circle(Cc, CENTRE_R)]
D["Castle"][0]["points"] = [P2(p) for p in circle(Pc, CASTLE_R)]
D["Castle"][0]["note"] = ("the castle's grounds: a round walled disc (a crenellated wall round it), on the Centre's level "
                          "across the moat; the castle hangs partly off its north-west. The whole disc projects over the drop")

# ======================= the ring river =======================
# the North River: as traced down the mountain, then one sweep into the ring at NORTH_JOIN, heading round it
nr = R_["North River"]
pl = np.array([q[:2] for q in nr["points"]], float)
k = next(i for i, p in enumerate(pl) if np.hypot(*(p - Cc)) < CENTRE_R + 45)
p0 = pl[k - 1]; t0 = pl[k - 1] - pl[k - 4]
J_N = Cc + (CENTRE_R + NORTH_W / 2) * u(NORTH_JOIN)
tN = np.array([math.sin(math.radians(NORTH_JOIN)), -math.cos(math.radians(NORTH_JOIN))])
w0 = float(nr["points"][k - 1][2]) if len(nr["points"][k - 1]) > 2 else float(nr["width"])
nr["points"] = [list(q) for q in nr["points"][:k - 1]] + width_curve(hermite(p0, t0, J_N, tN), w0, NORTH_W)[:-1] + \
    [P2(J_N) + [NORTH_W]]
nr["note"] = "down the mountain (traced from the painting), sweeping into the ring river round the Centre's north-west"
# the Castle Channel: round the Centre's north-west and west from there to the castle
cc = R_["Castle Channel"]
cc["points"] = ring_arc(NORTH_JOIN, CASTLE_ANGLE, lambda t: NORTH_W + (MOAT_W - NORTH_W) * sm(t))
cc["points"][-1][:2] = P2(T)
cc["width"] = MOAT_W
cc["note"] = "the ring river round the Centre's north-west and west, to the castle's moat"
# the Lake Canal: from the Falls Lake, one sweep down to the Centre's east, then round its south to the castle
lc = R_["Lake Canal"]
lake = next(l for l in plan["lakes"] if l["name"] == "Falls Lake")
lp = np.array(lake["points"], float)[:, :2]
O = lp[np.argmin(np.hypot(*(lp - LAKE_OUTLET).T))]
tO = O - lp.mean(0); tO /= np.linalg.norm(tO)
J_L = Cc + (CENTRE_R + RING_W / 2) * u(LAKE_JOIN)
tL = np.array([-math.sin(math.radians(LAKE_JOIN)), math.cos(math.radians(LAKE_JOIN))])
from scipy.interpolate import CubicSpline
way = np.array([O] + [p for p in CANAL_COURSE if np.hypot(*(np.array(p) - O)) > 6] + [J_L], float)
sc = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(way, axis=0).T))])
spl = CubicSpline(sc, way, bc_type=((1, tO), (1, tL)))
ss = np.linspace(0, sc[-1], max(3, int(sc[-1] / STEP) + 1))
sweep = width_curve(spl(ss), CANAL_OUT, RING_W)
lc["points"] = sweep[:-1] + ring_arc(LAKE_JOIN, CASTLE_ANGLE, lambda t: RING_W + (MOAT_W - RING_W) * sm((t - 0.7) / 0.3))
lc["points"][-1][:2] = P2(T)
lc["width"] = RING_W
lc["note"] = "leaves the Falls Lake wide, sweeps down to the Centre and rings its south to the castle's moat"


def ring_r_at(deg):
    """The ring river's centre-line radius and width round the Centre at an angle (None where none runs)."""
    for r, a0, a1 in ((cc, CASTLE_ANGLE, NORTH_JOIN), (lc, LAKE_JOIN, CASTLE_ANGLE)):
        if a0 - 0.01 <= deg <= a1 + 0.01:
            pts = r["points"] if r is cc else r["points"][len(sweep) - 1:]
            a = np.array([ang_of(q, Cc) for q in pts]); w = np.array([q[2] for q in pts])
            o = np.argsort(a)
            return float(np.interp(deg, a[o], w[o]))
    return None


# the brooks leaving the ring start on it
for r in plan["rivers"]:
    if r is lc or r is cc or r is nr: continue
    q = np.array(r["points"][0][:2], float)
    rr = np.hypot(*(q - Cc))
    if CENTRE_R - 5 < rr < CENTRE_R + 20:
        w = ring_r_at(ang_of(q, Cc))
        if w is not None:
            p = Cc + (CENTRE_R + w / 2) * u(ang_of(q, Cc)); r["points"][0][:2] = P2(p)

# ======================= the basins and the moat round the castle =======================
moved = {}
for river_name, (fall_name, rb, drop) in BASINS.items():
    r = R_[river_name]
    fall = next(f for f in plan["falls"] if f["name"] == fall_name)
    fp = np.array([fall["x"], fall["z"]])
    terr = min((d for d in plan["districts"] if d["name"] == "Cliff terrace"),
               key=lambda d: np.hypot(*(np.array(d["points"], float)[:, :2].mean(0) - fp)))
    pool = min(plan["lakes"], key=lambda l: np.hypot(*(np.array(l["points"], float)[:, :2].mean(0) - fp)))
    toward = ROYAL_TOWARD if river_name == "Royal Spillway" else tuple(np.array(terr["points"], float)[:, :2].mean(0))
    phi = ang_of(toward, Pc)
    B = Pc + (CASTLE_R + MOAT_W + rb) * u(phi)
    lip = Pc + (CASTLE_R + MOAT_W + RIM) * u(phi)                # the pool's lip facing the castle: the falls
    pool["points"] = [P2(p) for p in circle(B, rb - RIM, 1.5)]
    # the moat: from the touching point round the wall, then a bend out over the lip
    span = (phi - TOUCH + 180) % 360 - 180
    sgn = 1 if span > 0 else -1
    bend_at = TOUCH + span - sgn * 22.0                         # unwrapped: the short way round from the touching point
    n = max(2, int(abs(bend_at - TOUCH) / 360 * 2 * math.pi * (CASTLE_R + MOAT_W / 2) / STEP) + 1)
    arc_pts = [Pc + (CASTLE_R + MOAT_W / 2) * u(a) for a in np.linspace(TOUCH, bend_at, n)]
    ta = sgn * np.array([-math.sin(math.radians(bend_at)), math.cos(math.radians(bend_at))])
    bend = hermite(arc_pts[-1], ta, lip - 5.0 * u(phi), u(phi), 1.5)
    path = arc_pts[:-1] + list(bend) + [lip - 2.5 * u(phi), lip]          # its last 5 m straight onto the lip
    path[0] = T
    r["points"] = [P2(p) + [MOAT_W] for p in path]
    r["width"] = MOAT_W
    r["note"] = "the castle's moat round its wall, falling over the lip into %s" % pool["name"]
    fall["x"], fall["z"] = P2(lip)
    fall["yaw"] = round(math.atan2(math.cos(math.radians(phi)), math.sin(math.radians(phi))), 4)
    fall["drop"] = float(drop); fall["width"] = MOAT_W
    terr["note"] = "a round basin %d m below the city, almost filled by its pool; the moat falls in over its lip" % drop
    moved[river_name] = dict(terr=terr, B=B, rb=rb, phi=phi, sgn=sgn)
# the viewing area: a small round platform on the Royal basin's rim, on the South city's side
rv = moved["Royal Spillway"]
for d in D.get("viewing area, connected to south district", []):
    V = rv["B"] + (rv["rb"] + 4.5) * u(rv["phi"] - 95.0)
    d["points"] = [P2(p) for p in circle(V, 5.0, 1.0)]
    d["note"] = "a couple of stairs down from the South city to this round platform on the Royal basin's rim"
south_basin = next(d for d in plan["districts"] if d["name"] == "Cliff terrace" and d.get("level") == -60)
sbp = np.array(south_basin["points"], float)[:, :2]
sb = Path(sbp)
# its pool fills the bowl to a RIM-wide rock rim, as the other two basins (the falls at its edge drop into water)
sbl = next(l for l in plan["lakes"] if l["name"] == "South Basin")
o_ = sbp.min(0) - 5; g_ = 0.25
m_ = np.zeros((int((sbp[:, 1].max() - o_[1] + 5) / g_), int((sbp[:, 0].max() - o_[0] + 5) / g_)), np.uint8)
cv2.fillPoly(m_, [np.round((sbp - o_) / g_).astype(np.int32)], 1)
m_ = cv2.erode(m_, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(RIM / g_) + 1,) * 2))
cs_, _ = cv2.findContours(m_, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
c_ = max(cs_, key=cv2.contourArea)[:, 0, :].astype(float)
n_ = len(c_); c_ = np.array([c_[[(i + j) % n_ for j in range(-4, 5)]].mean(0) for i in range(n_)])
sbl["points"] = [P2(p) for p in cv2.approxPolyDP((c_ * g_ + o_).astype(np.float32).reshape(-1, 1, 2), 0.1, True)[:, 0, :]]
for fall_name, river_name in (("East Falls", "East River"), ("Garden Falls", "Garden Brook")):
    f = next(x for x in plan["falls"] if x["name"] == fall_name); r = R_[river_name]
    pl = np.array([q[:2] for q in r["points"]], float)
    ins = sb.contains_points(pl)
    if ins.any() and np.argmax(ins) > 0:
        k = int(np.argmax(ins)); a_, b_ = pl[k - 1], pl[k]; lo, hi = 0.0, 1.0
        for _ in range(30):
            m_ = (lo + hi) / 2
            if sb.contains_point(a_ + (b_ - a_) * m_): hi = m_
            else: lo = m_
        end = a_ + (b_ - a_) * hi
        r["points"] = r["points"][:k] + [P2(end) + [r["points"][k - 1][2] if len(r["points"][k - 1]) > 2 else r["width"]]]
    else:                                                     # carried straight on to the lip
        d_ = pl[-1] - pl[-2]; d_ /= np.linalg.norm(d_)
        ext = [pl[-1] + d_ * t_ for t_ in np.arange(1.0, 40, 1.0)]
        k = next((i for i, p in enumerate(ext) if sb.contains_point(p)), None)
        if k is not None:
            r["points"] = r["points"] + [P2(ext[k]) + [r["points"][-1][2] if len(r["points"][-1]) > 2 else r["width"]]]
    pl = np.array([q[:2] for q in r["points"]], float)
    # the last few metres eased straight onto the lip (no hook), the falls there facing down them
    if len(pl) > 6:
        sm_ = ndimage.gaussian_filter1d(pl, 1.5, axis=0, mode="nearest")
        wgt = np.clip((np.arange(len(pl)) - (len(pl) - 8)) / 6, 0, 1)[:, None]
        pl = pl * (1 - wgt) + sm_ * wgt; pl[-1] = np.array(r["points"][-1][:2])
        for q, p in zip(r["points"], pl): q[0], q[1] = P2(p)
    seg = pl[-1] - pl[max(0, len(pl) - 4)]
    f["width"] = round(float(r["points"][-1][2] if len(r["points"][-1]) > 2 else r["width"]), 1)
    f["x"], f["z"] = P2(pl[-1])
    f["yaw"] = round(math.atan2(seg[0], seg[1]), 4)
    f["drop"] = 60.0

# ======================= every district round the Centre and the castle, by area =======================
adj = []
for name, ds in D.items():
    if name in ("Castle", "Centre", "Sky Harbor", "Cliff terrace") or name.startswith("viewing area"): continue
    for d in ds:
        pl = np.array(d["points"], float)[:, :2]
        near = min(np.hypot(*(pl - Cc).T).min() - CENTRE_R, np.hypot(*(pl - Pc).T).min() - CASTLE_R)
        if near < 60 or name == "Inner Crescent sky harbor connector": adj.append((name, d))
win = np.vstack([np.array(d["points"], float)[:, :2] for _, d in adj] + [old_castle, np.array(circle(Pc, CASTLE_R + 60))])
WX0, WZ0 = win.min(0) - 30; WX1, WZ1 = win.max(0) + 30
WW, WH = int((WX1 - WX0) / Q) + 1, int((WZ1 - WZ0) / Q) + 1
cell = lambda pl: np.round((np.asarray(pl, float)[:, :2] - [WX0, WZ0]) / Q).astype(np.int32)
gx_, gz_ = np.meshgrid(WX0 + np.arange(WW) * Q, WZ0 + np.arange(WH) * Q)
rp = np.hypot(gx_ - Pc[0], gz_ - Pc[1]); rc = np.hypot(gx_ - Cc[0], gz_ - Cc[1])
fillp = lambda pl: cv2.fillPoly(np.zeros((WH, WW), np.uint8), [cell(pl)], 1) > 0
# the rivers' water, at their widths (each segment a capsule)
water = np.zeros((WH, WW), np.uint8)
for r in plan["rivers"]:
    if (r.get("name") or "").startswith(THROUGH): continue         # (brooks through a district stay in it)
    pts = r["points"]
    for a, b in zip(pts, pts[1:]):
        w = ((a[2] if len(a) > 2 else r["width"]) + (b[2] if len(b) > 2 else r["width"])) / 2
        cv2.line(water, tuple(cell([a])[0]), tuple(cell([b])[0]), 1, max(1, int(w / Q) - 2))
for l in plan["lakes"]:
    if l["name"] in ("Falls Lake",) or any(np.hypot(*(np.array(l["points"], float)[:, :2].mean(0) - mv)) < 3 for mv in [m_["B"] for m_ in moved.values()]):
        cv2.fillPoly(water, [cell(l["points"])], 1)
water = water > 0
solid = (rc < CENTRE_R) | (rp < CASTLE_R) | water                     # never district ground
harbor = np.zeros((WH, WW), bool)
for d in D["Sky Harbor"]: harbor |= fillp(d["points"])
others = np.zeros((WH, WW), bool)
for d in plan["districts"]:
    if any(d is mv["terr"] for mv in moved.values()): continue      # (the basins: their new round shapes, below)
    if any(d is x for _, x in adj) or d["name"] in ("Castle", "Centre", "Sky Harbor"): continue   # (the harbor's
    others |= fillp(d["points"])                                                                 # walkways cross over)
def iso_outline(mask):
    """A region's outline on the half-way line between its cells and the next (two neighbouring regions share it
    exactly: no seam), smoothed along itself, then thinned."""
    import contourpy
    z = np.pad(mask.astype(float), 1)
    lines = contourpy.contour_generator(z=z, line_type=contourpy.LineType.Separate).lines(0.5)
    area = lambda c: 0.5 * abs(np.sum(c[:, 0] * np.roll(c[:, 1], 1) - np.roll(c[:, 0], 1) * c[:, 1]))
    c = max(lines, key=area)
    if np.hypot(*(c[0] - c[-1])) < 1e-6: c = c[:-1]
    n_ = len(c); c = np.array([c[[(i + j) % n_ for j in range(-3, 4)]].mean(0) for i in range(n_)])
    c = (c - 1) * Q + [WX0, WZ0]
    return [P2(p) for p in cv2.approxPolyDP(c.astype(np.float32).reshape(-1, 1, 2), 0.05, True)[:, 0, :]]


# each basin, round, touching the castle's wall on its far side and the moat's bank on the near side
for k_, mv in moved.items():
    t = mv["terr"]
    m = (np.hypot(gx_ - mv["B"][0], gz_ - mv["B"][1]) < mv["rb"])
    al = math.degrees(math.asin(mv["rb"] / (CASTLE_R + MOAT_W + mv["rb"]))) * 0.95
    a_p = np.degrees(np.arctan2(gz_ - Pc[1], gx_ - Pc[0])) % 360
    da = (a_p - mv["phi"] + 180) % 360 - 180
    m |= (rp < CASTLE_R + MOAT_W + mv["rb"] * 0.6) & (np.abs(da) < al)
    m = cv2.morphologyEx(m.astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (41, 41))) > 0
    for vd in D.get("viewing area, connected to south district", []): m &= ~fillp(vd["points"])
    m &= (rp >= CASTLE_R) & ~(water & ~fillp(next(l for l in plan["lakes"] if np.hypot(*(np.array(l["points"], float)[:, :2].mean(0) - mv["B"])) < 3)["points"]))
    t["points"] = iso_outline(m)
    others |= m
for d in D.get("viewing area, connected to south district", []): others |= fillp(d["points"])
blocked = solid | others
lab = np.zeros((WH, WW), np.int32)
for k_, (n, d) in reversed(list(enumerate(adj, 1))):      # the planner draws later districts on top: they win
    lab[fillp(d["points"]) & (lab == 0) & ~blocked] = k_
# each free cell to the district that reaches it first without crossing water, a wall or a basin (a straight-line
# nearest would hand ground on one bank to the district across the river)
grown = lab.copy(); near_d = np.where(lab > 0, 0.0, np.inf); free = ~blocked
for it in range(1, int(REACH / Q) + 1):
    nb = ndimage.grey_dilation(grown, size=(3, 3))
    new = (grown == 0) & free & (nb > 0)
    if not new.any(): break
    grown[new] = nb[new]; near_d[new] = it * Q
disc_ = lambda r_m: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(r_m / Q) + 1,) * 2)
everything = ((lab > 0) | blocked).astype(np.uint8)
gaps = (cv2.morphologyEx(everything, cv2.MORPH_CLOSE, disc_(8.0)) > 0) & (everything == 0)
oc = fillp(old_castle)
moat_line = np.zeros((WH, WW), np.uint8)
for bn in BASINS: cv2.polylines(moat_line, [cell([q[:2] for q in R_[bn]["points"]])], False, 1, 1)
d_moat = ndimage.distance_transform_edt(moat_line == 0) * Q
newland = ((gaps & (near_d < 10)) | (oc & (d_moat < 40)) |
           ((near_d < REACH) & (cv2.dilate(blocked.astype(np.uint8), disc_(REACH - 2)) > 0))) & ~blocked
# and any hole the districts, rivers and walls close round (not open to the air round the city)
empty = ((lab == 0) & ~blocked & ~newland).astype(np.uint8)
nl, cc_ = cv2.connectedComponents(empty, connectivity=4)
edge_ids = set(np.unique(np.concatenate([cc_[0], cc_[-1], cc_[:, 0], cc_[:, -1]])))
newland |= (cc_ > 0) & ~np.isin(cc_, list(edge_ids))
# only within the city's own outline (its districts and what lies between them): never out into the open air
envelope = np.zeros((WH, WW), np.uint8)
for d in plan["districts"]:
    if d["name"] not in ("Sky Harbor",): cv2.fillPoly(envelope, [cell(d["points"])], 1)
envelope = cv2.morphologyEx(envelope | blocked.astype(np.uint8), cv2.MORPH_CLOSE, disc_(15.0)) > 0
envelope |= (cv2.dilate(others.astype(np.uint8), disc_(8.0)) > 0) & (cv2.dilate((lab > 0).astype(np.uint8), disc_(8.0)) > 0)
newland &= envelope | oc
L = np.where(lab > 0, lab, np.where(newland, grown, 0))
# a piece cut off from its district (a river now between them) goes to the district that reaches it over dry ground
for _ in range(3):
    loose = np.zeros((WH, WW), bool)
    for k_ in range(1, len(adj) + 1):
        nl, cm = cv2.connectedComponents((L == k_).astype(np.uint8), connectivity=4)
        if nl > 2:
            sizes = np.bincount(cm.ravel()); sizes[0] = 0
            loose |= (cm > 0) & (cm != sizes.argmax())
    if not loose.any(): break
    L[loose] = 0
    for it in range(int(REACH / Q) * 2):
        nb = ndimage.grey_dilation(np.where(loose, 0, L), size=(3, 3))
        new = loose & (L == 0) & (nb > 0)
        if not new.any(): break
        L[new] = nb[new]; loose &= ~new
names = [n for n, _ in adj]
conn_k = names.index("Inner Crescent sky harbor connector") + 1 if "Inner Crescent sky harbor connector" in names else -1
L = np.where(harbor & (L != conn_k), 0, L)                    # the harbor's platforms are not the crescents' ground
for k_, (n, d) in enumerate(adj, 1):
    m = (L == k_)
    # one piece (the largest), without slivers or necks under 2 m (a strip left along a river's far bank)
    core = cv2.morphologyEx(m.astype(np.uint8), cv2.MORPH_OPEN, disc_(1.0))
    nl, cm = cv2.connectedComponents(core, connectivity=4)
    if nl > 2:
        sizes = np.bincount(cm.ravel()); sizes[0] = 0; core = (cm == sizes.argmax()).astype(np.uint8)
    m = m & (cv2.dilate(core, disc_(1.0)) > 0)
    nl, cm = cv2.connectedComponents(m.astype(np.uint8), connectivity=4)
    if nl > 2:
        sizes = np.bincount(cm.ravel()); sizes[0] = 0; m = cm == sizes.argmax()
    d["points"] = iso_outline(m)

# ======================= bridges and the castle's gate =======================
def nearest_river(m):
    best = None
    for r in plan["rivers"]:
        pl = np.array([q[:2] for q in r["points"]], float)
        a, b = pl[:-1], pl[1:]; v = b - a
        t = np.clip(((m - a) * v).sum(1) / ((v * v).sum(1) + 1e-9), 0, 1)
        q = a + t[:, None] * v; d = np.hypot(*(q - m).T); k = int(d.argmin())
        if best is None or d[k] < best[0]:
            w = r["points"][k][2] if len(r["points"][k]) > 2 else r["width"]
            best = (d[k], q[k], v[k] / (np.linalg.norm(v[k]) + 1e-9), float(w), r)
    return best


castle_bridge = min(plan["bridges"], key=lambda b: np.hypot(*((np.array(b["a"]) + np.array(b["b"])) / 2 - T)))
for b in plan["bridges"]:
    if b is castle_bridge: continue
    a0, b0 = np.array(b["a"][:2], float), np.array(b["b"][:2], float)
    d, q, t, w, r = nearest_river((a0 + b0) / 2)
    if d > 30: continue
    n = np.array([-t[1], t[0]]); half = max(w / 2 + 2.0, np.hypot(*(b0 - a0)) / 2)
    b["a"], b["b"] = P2(q - n * half), P2(q + n * half)
castle_bridge["a"] = P2(Cc + (CENTRE_R - 2) * u(CASTLE_ANGLE))
castle_bridge["b"] = P2(Pc + (CASTLE_R - 2) * u(TOUCH))
for g in plan.get("gates", []):
    if np.hypot(g["x"] - T[0], g["z"] - T[1]) < 60:
        gp = Pc + CASTLE_R * u(TOUCH)
        g["x"], g["z"] = P2(gp)
        g["yaw"] = round(math.atan2(*(Cc - Pc)), 4)

# ======================= the footprint =======================
G = 1.0
gr = plan["greens"][0]
gpts = np.array(gr["points"], float)[:, :2]
allp = np.vstack([gpts] + [np.array(d["points"], float)[:, :2] for d in plan["districts"]])
X0, Z0 = allp.min(0) - 20; X1, Z1 = allp.max(0) + 20
W, H = int((X1 - X0) / G) + 1, int((Z1 - Z0) / G) + 1
px = lambda pl: np.round((np.asarray(pl, float)[:, :2] - [X0, Z0]) / G).astype(np.int32)
F = np.zeros((H, W), np.uint8); cv2.fillPoly(F, [px(gpts)], 1)
ocF = np.zeros_like(F); cv2.fillPoly(ocF, [px(old_castle)], 1)
ocF = cv2.dilate(ocF, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (41, 41)))
add = np.zeros_like(F)
for d in plan["districts"]:
    if d["name"] in ("Castle", "Sky Harbor"): continue
    m = np.zeros_like(F); cv2.fillPoly(m, [px(d["points"])], 1)
    if any(d is mv["terr"] for mv in moved.values()) or d["name"].startswith("viewing area"): add |= m
    else: add |= m & ocF
for r in plan["rivers"]:
    if r["name"] in ("Castle Channel", "Lake Canal") + tuple(BASINS):
        cv2.polylines(add, [px([q[:2] for q in r["points"]])], False, 1, 14)
F = cv2.morphologyEx(F | cv2.dilate(add, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))), cv2.MORPH_CLOSE,
                     cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))
dsk = np.zeros_like(F); cv2.circle(dsk, tuple(int(v) for v in np.round((Pc - [X0, Z0]) / G)), int(round(CASTLE_R / G)), 1, -1)
F[dsk > 0] = 0
cs, _ = cv2.findContours(F, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
c = cv2.approxPolyDP(max(cs, key=cv2.contourArea), 0.8, True)[:, 0, :].astype(float) * G + [X0, Z0]
gr["points"] = [P2(p) for p in c]

# ======================= write =======================
out = json.dumps(plan, indent="\t")
open(DST, "w", encoding="utf-8").write(out)
js = os.path.join(HERE, "data", "canterlot.js")
text = open(js, encoding="utf-8").read()
head = text[:text.index("window.CANTERLOT = ")]
data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
blue = json.loads(out); blue["reference"] = dict(blue.get("reference") or {}, opacity=0.5)
data["blueprint"] = blue
open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")
print("centre (%.1f, %.1f) r %.1f; castle (%.1f, %.1f) r %.1f; touching point (%.1f, %.1f)" % (*Cc, CENTRE_R, *Pc, CASTLE_R, *T))
for k_, mv in moved.items(): print("%s's basin at (%.1f, %.1f), %.0f degrees round the castle" % (k_, *mv["B"], mv["phi"]))
print("footprint %d points; wrote %s and data/canterlot.js" % (len(gr["points"]), os.path.basename(DST)))

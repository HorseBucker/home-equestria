"""Canterlot V6: the mountain's rivers and the Falls Lake traced from the painting.

    python tools/town_planner/canterlot/trace_water.py <in plan> <out plan>

The straightened painting (data/painting_topdown.jpg, placed as the planner places it) shows its water as one clear
colour (cyan-blue, bright). For each river through nature (the cascades, the streams on the mountain, the East River
below the lake) every few metres along it a cut across it finds the painted water: the river's line moves onto the
water's middle and takes its width, both smoothed along the river (a natural, meandering line, no ruler segments). The
Falls Lake takes the painted lake's outline (water and the falls' white foam, without the cascades running into it).
Rivers between districts are left alone (round_castle.py sets those).
"""
import json
import math
import os
import sys

import cv2
from matplotlib.path import Path
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
plan = json.load(open(sys.argv[1], encoding="utf-8"))
OUT = sys.argv[2]
t = open(os.path.join(HERE, "data", "canterlot.js"), encoding="utf-8").read()
ref = json.loads(t[t.index("window.CANTERLOT = ") + 19:].rstrip().rstrip(";"))["references"]["painting"]
img = cv2.imread(os.path.join(HERE, "data", "painting_topdown.jpg"))
MPP = ref["width"] / img.shape[1]
RX0, RZ0 = ref["x"] - ref["width"] / 2, ref["z"] - img.shape[0] * MPP / 2
hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV).astype(int)
WATER = ((hsv[..., 0] >= 90) & (hsv[..., 0] <= 112) & (hsv[..., 2] > 150) & (hsv[..., 1] > 40)).astype(np.float32)
FOAM = ((hsv[..., 1] < 60) & (hsv[..., 2] > 200)).astype(np.float32)
STEP = 3.0                                   # m between cuts
REACH = (48.0, 20.0, 12.0)                   # m either side of the line a cut looks for water, pass by pass
SMOOTH = 5.0                                 # cuts: the smoothing along the river (sigma)
W_MIN, W_MAX = 4.0, 22.0

# the rivers through nature, by where they start (x, z) (unnamed ones have no name)
NATURE = [(1050.4, -2539.4), (1096.4, -2464.8), (1079.1, -2346.3), (1097.8, -2466.5), (1050.8, -2540.4), (1084.7, -2200.8)]
SOURCE = (1170.0, -2688.0)                   # the cascades' common source (the painting's top bridge)


def to_px(p): return ((p[..., 0] - RX0) / MPP, (p[..., 1] - RZ0) / MPP)


def sample(mask, pts):
    u, v = to_px(pts)
    return ndimage.map_coordinates(mask, [v.ravel(), u.ravel()], order=1, mode="constant").reshape(u.shape)


def resample(pl, step):
    seg = np.hypot(*np.diff(pl, axis=0).T); cum = np.concatenate([[0], np.cumsum(seg)])
    n = max(2, int(cum[-1] / step) + 1); ts = np.linspace(0, cum[-1], n)
    return np.stack([np.interp(ts, cum, pl[:, 0]), np.interp(ts, cum, pl[:, 1])], 1)


def untangle(pl):
    """Drops points that double back (a loop or a hook left by a cut that found the wrong water)."""
    out = [pl[0]]
    for p in pl[1:]:
        if len(out) >= 2:
            a = out[-1] - out[-2]; b = p - out[-1]
            if np.dot(a, b) < 0.2 * np.linalg.norm(a) * np.linalg.norm(b): continue
        if np.hypot(*(p - out[-1])) > 0.5: out.append(p)
    return np.array(out)


def trace(pl, w0, mask, pin_start=True):
    pl = resample(pl, STEP)
    for reach in REACH:
        tan = np.gradient(pl, axis=0); tan /= np.linalg.norm(tan, axis=1, keepdims=True) + 1e-9
        nor = np.stack([-tan[:, 1], tan[:, 0]], 1)
        offs = np.arange(-reach, reach + 0.01, 0.5)
        cut = pl[:, None, :] + offs[None, :, None] * nor[:, None, :]
        wet = sample(mask, cut) > 0.5
        centre = np.zeros(len(pl)); width = np.full(len(pl), np.nan)
        for i in range(len(pl)):
            lab, n = ndimage.label(wet[i])
            if n == 0: continue
            best = None
            for k in range(1, n + 1):
                idx = np.nonzero(lab == k)[0]
                o0, o1 = offs[idx[0]], offs[idx[-1]]
                if o1 - o0 < 2.0: continue
                d = 0 if o0 <= 0 <= o1 else min(abs(o0), abs(o1))
                if best is None or d < best[0]: best = (d, (o0 + o1) / 2, o1 - o0 + 0.5)
            if best and best[0] < reach * 0.8: centre[i], width[i] = best[1], best[2]
        found = ~np.isnan(width)
        if found.sum() < 3: return None
        width = np.interp(np.arange(len(pl)), np.nonzero(found)[0], width[found])
        centre = np.interp(np.arange(len(pl)), np.nonzero(found)[0], centre[found])
        centre = ndimage.gaussian_filter1d(centre, SMOOTH, mode="nearest")
        width = ndimage.gaussian_filter1d(np.clip(width, W_MIN, W_MAX), SMOOTH, mode="nearest")
        # the ends stay where the river joins something
        keep = np.ones(len(pl)); keep[-1] = 0
        if pin_start: keep[0] = 0
        keep = ndimage.gaussian_filter1d(keep, 2, mode="nearest") * ((np.arange(len(pl)) > 0) | (not pin_start)) * (np.arange(len(pl)) < len(pl) - 1)
        pl = pl + nor * (centre * np.clip(keep * 2, 0, 1))[:, None]
        pl = ndimage.gaussian_filter1d(pl, 1.5, axis=0, mode="nearest"); pl[0], pl[-1] = pl[0], pl[-1]
        pl = resample(untangle(pl), STEP)
        width = np.interp(np.linspace(0, 1, len(pl)), np.linspace(0, 1, len(width)), width)
    return pl, width


report = []
for r in plan["rivers"]:
    st = tuple(r["points"][0][:2])
    if not any(math.hypot(st[0] - a, st[1] - b) < 3 for a, b in NATURE): continue
    pl = np.array([q[:2] for q in r["points"]], float)
    if math.hypot(st[0] - 1050.8, st[1] + 2540.4) < 3:       # the meander: on up to the cascades' source
        pl = np.vstack([pl, SOURCE])
    if math.hypot(st[0] - 1097.8, st[1] + 2466.5) < 3:       # the cascade above the Great Falls: from the same source
        k = int(np.argmin(np.hypot(*(pl - SOURCE).T)))
        pl = np.vstack([pl[:k], SOURCE]) if k > 0 else pl
    # the cascades are pale, foaming water; the far stream runs on past the city on its own (its end is not a join)
    cascade = r.get("name") in ("Great Falls Run", "Twin Falls Run") or math.hypot(st[0] - 1097.8, st[1] + 2466.5) < 3
    free = math.hypot(st[0] - 1084.7, st[1] + 2200.8) < 3
    got = trace(pl, float(r["width"]), np.clip(WATER + FOAM, 0, 1) if cascade else WATER, pin_start=not free)
    if got is None: report.append("%s: no water found, left as drawn" % (r.get("name") or st)); continue
    pl, w = got
    if free:                                     # its lower end: from where the painted stream starts, not a jog to it
        wet = sample(WATER, pl[None])[0] > 0.5
        run = np.convolve(wet.astype(int), np.ones(6, int), "valid")
        dry = int(np.argmax(~wet[:len(wet) // 3])) if (~wet[:len(wet) // 3]).any() else 0   # past the East River it starts on
        k = dry + int(np.argmax(run[dry:] >= 6))
        pl, w = pl[k:], w[k:]
    pts =[[round(float(x), 2), round(float(z), 2), round(float(ww), 1)] for (x, z), ww in zip(pl, w)]
    r["points"] = pts; r["width"] = round(float(np.median(w)), 1)
    r["note"] = (r.get("note", "") + " " if r.get("note") else "") + "traced from the painting (trace_water.py)"
    report.append("%-20s %4d pts, width %.1f..%.1f m (median %.1f)" % (r.get("name") or "(unnamed %d,%d)" % st, len(pts), w.min(), w.max(), np.median(w)))

# ---- the Falls Lake: the painted lake, without the cascades and the canal running into it ----
lake = next(l for l in plan["lakes"] if l["name"] == "Falls Lake")
lp = np.array(lake["points"], float)[:, :2]
x0, z0 = lp.min(0) - 40; x1, z1 = lp.max(0) + 40
u0, v0 = int((x0 - RX0) / MPP), int((z0 - RZ0) / MPP); u1, v1 = int((x1 - RX0) / MPP), int((z1 - RZ0) / MPP)
m = ((WATER + FOAM)[v0:v1, u0:u1] > 0.5).astype(np.uint8)
k = lambda r_m: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(r_m / MPP) + 1,) * 2)
m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k(2.0))
m = cv2.morphologyEx(m, cv2.MORPH_OPEN, k(7.0))                   # the cascades and the canal are narrower than this
n, lab = cv2.connectedComponents(m)
cu, cv_ = ((lp.mean(0)[0] - RX0) / MPP - u0, (lp.mean(0)[1] - RZ0) / MPP - v0)
best = max(range(1, n), key=lambda i: (lab == i).sum() - 0.0 * i)
blob = (lab == best).astype(np.uint8)
blob = cv2.GaussianBlur(blob.astype(np.float32), (0, 0), 2.0 / MPP) > 0.5
cs, _ = cv2.findContours(blob.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
c = max(cs, key=cv2.contourArea)[:, 0, :].astype(float)
c = cv2.approxPolyDP(c.astype(np.float32).reshape(-1, 1, 2), 0.6 / MPP, True)[:, 0, :].astype(float)
world = np.stack([(c[:, 0] + u0) * MPP + RX0, (c[:, 1] + v0) * MPP + RZ0], 1)
lake["points"] = [[round(float(x), 2), round(float(z), 2)] for x, z in world]
area = 0.5 * abs(np.sum(world[:, 0] * np.roll(world[:, 1], 1) - np.roll(world[:, 0], 1) * world[:, 1]))
report.append("Falls Lake: %d points, %.0f m2, centre (%.0f, %.0f)" % (len(world), area, *world.mean(0)))
# the lake's shore a little smoothed (Chaikin), no straight cuts
for _ in range(2):
    nxt = np.roll(world, -1, 0)
    world = np.stack([0.75 * world + 0.25 * nxt, 0.25 * world + 0.75 * nxt], 1).reshape(-1, 2)
lake["points"] = [[round(float(x), 2), round(float(z), 2)] for x, z in world]
# the rivers running into or out of the lake meet its shore along their own course: cut where they cross it, or carried
# straight on to it (moving an end point onto the nearest shore point kinked them)
lake_path = Path(world)


def to_shore(pl):
    """pl runs toward the lake (its last point nearest it): cut at the shore, or carried on to it."""
    ins = lake_path.contains_points(pl)
    if ins.any():
        k = int(np.argmax(ins))
        if k == 0: return pl
        a_, b_ = pl[k - 1], pl[k]
        lo, hi = 0.0, 1.0
        for _ in range(30):
            m = (lo + hi) / 2
            if lake_path.contains_point(a_ + (b_ - a_) * m): hi = m
            else: lo = m
        return np.vstack([pl[:k], a_ + (b_ - a_) * hi])
    d = pl[-1] - pl[-2]; d /= np.linalg.norm(d)
    ext = [pl[-1] + d * t for t in np.arange(STEP, 45, STEP)]
    k = next((i for i, p in enumerate(ext) if lake_path.contains_point(p)), None)
    return np.vstack([pl, ext[:k + 1]]) if k is not None else pl


for r in plan["rivers"]:
    if r["name"] in ("Lake Canal",): continue
    pts = r["points"]; pl = np.array([q[:2] for q in pts], float)
    for end in (0, -1):
        dmin = np.hypot(*(world - pl[end]).T).min()
        if dmin > 45 and not lake_path.contains_point(pl[end]): continue
        seq = pl if end == -1 else pl[::-1]
        wseq = [q[2] if len(q) > 2 else r["width"] for q in (pts if end == -1 else pts[::-1])]
        new = to_shore(seq)
        wnew = (wseq + [wseq[-1]] * len(new))[:len(new)]
        new_pts = [[round(float(x), 2), round(float(z), 2), round(float(w), 1)] for (x, z), w in zip(new, wnew)]
        pts = new_pts if end == -1 else new_pts[::-1]
        pl = np.array([q[:2] for q in pts], float)
    r["points"] = pts
# the far-east stream runs on down the painted line (measured) and joins the East River there, tangentially
FAR_DOWN = [(1151, -2230), (1126, -2187), (1105, -2154)]   # the painted line, down to where it meets the East River
FAR_JOIN = (1075.0, -2132.0)
far = next((r for r in plan["rivers"] if "traced" in r.get("note", "") and not r.get("name")
            and np.hypot(*(np.array(r["points"][0][:2]) - FAR_DOWN[0])) < 60), None)
east = next(r for r in plan["rivers"] if r.get("name") == "East River")
if far is not None:
    from scipy.interpolate import CubicSpline
    ep = np.array([q[:2] for q in east["points"]], float)
    k = int(np.argmin(np.hypot(*(ep - FAR_JOIN).T)))
    cum_e = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(ep, axis=0).T))])
    k = int(np.argmin(np.abs(cum_e - (cum_e[k] + 20.0))))     # a little downstream: it merges at a shallow angle
    J = ep[k]; flow = ep[min(k + 1, len(ep) - 1)] - ep[max(k - 1, 0)]; flow /= np.linalg.norm(flow)
    fp = np.array([q[:2] for q in far["points"]], float)
    k0 = int(np.argmin(np.hypot(*(fp - FAR_DOWN[0]).T)))     # cut the traced line where the painted course is measured
    far["points"] = far["points"][k0:]; fp = fp[k0:]
    keep = 3                                              # its first points there, as traced
    way = np.vstack([J] + [np.array(p, float) for p in FAR_DOWN[::-1][:-1]] + [fp[:keep]])
    sc = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(way, axis=0).T))])
    t1 = fp[keep] - fp[keep - 1]; t1 /= np.linalg.norm(t1)
    spl = CubicSpline(sc, way, bc_type=((1, -flow), (1, t1)))
    ss = np.linspace(0, sc[-1], max(3, int(sc[-1] / STEP) + 1))
    w0 = float(far["points"][0][2])
    head = [[round(float(x), 2), round(float(z), 2), round(w0, 1)] for x, z in spl(ss)]
    far["points"] = head[:-1] + far["points"][keep - 1:]
    far["points"] = far["points"][::-1]                   # flowing down: from the mountain to the East River
    report.append("far-east stream carried on to the East River at (%.0f, %.0f)" % tuple(J))
# the cascades' falls on their (traced) cascades, facing down them (yaw = atan2(dx, dz) of the flow, as the plan has it)
for f in plan["falls"]:
    if f["name"] not in ("Twin Falls", "Great Falls"): continue
    fp = np.array([f["x"], f["z"]])
    best = None
    for r in plan["rivers"]:
        pl = np.array([q[:2] for q in r["points"]], float)
        d = np.hypot(*(pl - fp).T); k = int(d.argmin())
        if best is None or d[k] < best[0]: best = (d[k], pl, k)
    _, pl, k = best
    f["x"], f["z"] = round(float(pl[k][0]), 2), round(float(pl[k][1]), 2)
    tg = pl[min(k + 1, len(pl) - 1)] - pl[max(k - 1, 0)]
    f["yaw"] = round(math.atan2(tg[0], tg[1]), 4)
json.dump(plan, open(OUT, "w", encoding="utf-8"), indent="\t")
print("\n".join(report))

"""Plan V19 (2026-11-19 play test, round 11): from HorseBucker's V18 (high) and the V17 density plans.

usage: python tools/town_planner/make_v19.py
writes ponyville_planV19_<setting>.json for minimum, low, medium and high, runs elevation.py on each (the planner's
"Planned ground" layer shows the result) and prints where a rise had to come out lower than asked.

- Rises on greens: every green (lawn) may carry "rise" (metres); elevation.py swells it inside its own outline,
  eased to nothing at its edge, its top rounded, clear of houses, streets and water. The 33 greens of V18 get a
  height each, from their size with some variety. Edit a green's outline in the planner to reshape its rise, its
  "Rise" field to change its height (0: flat lawn).
- The nine round mounds of V17 ("very uniform ... all basically look the same") are now greens of their own shapes:
  lobed, kidney, teardrop, a long ridge, a double hump, a comma; different sizes and heights.
- The big hill is a little taller ("hill 12.5 105"), and eases smoothly all the way to a rounded top.
- Medium and low: the H house at (-34.6, -124.7) is a real home; on medium the G at (-38.5, -135.8) and the B at
  (-26.5, -117) are background houses instead, so the count of real homes stays on target.
- Lower densities: a few more rises where the high town's houses are not built ("a lot more empty space in
  Ponyville when on minimum density").
"""
import copy, json, math, os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
H_HOME = (-34.6, -124.7)
MEDIUM_BACKGROUND = [(-38.5, -135.8), (-26.5, -117.0)]
HILL = "hill 12.5 105"
EXTRA = {"minimum": 6, "low": 4, "medium": 2, "high": 0}


def blob(cx, cz, radius, kind, turn, rng):
    """An organic outline round (cx, cz): its radius wavers with the angle in a way set by its kind."""
    pts = []
    for i in range(36):
        a = math.tau * i / 36
        if kind == "lobed":
            r = 1 + 0.18 * math.cos(2 * a + rng.uniform(0, 6)) + 0.1 * math.cos(3 * a + rng.uniform(0, 6))
        elif kind == "kidney":
            r = 1 + 0.12 * math.cos(2 * a) - 0.28 * max(0.0, math.cos(a)) ** 3
        elif kind == "teardrop":
            r = 0.75 + 0.45 * (0.5 + 0.5 * math.cos(a)) ** 2
        elif kind == "ridge":
            r = 1 / math.sqrt((math.cos(a) / 1.9) ** 2 + (math.sin(a) / 0.75) ** 2) * 0.75 + 0.06 * math.cos(4 * a)
        elif kind == "comma":
            r = 0.85 + 0.3 * math.cos(a) + 0.12 * math.sin(2 * a)
        else:
            r = 1 + 0.08 * math.cos(3 * a + 1)
        r *= radius * (1 + rng.uniform(-0.04, 0.04))
        x, z = r * math.cos(a), r * math.sin(a)
        c, s = math.cos(turn), math.sin(turn)
        pts.append([round(cx + x * c - z * s, 2), round(cz + x * s + z * c, 2)])
    return pts


def area(points):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1]))) / 2


def rise_for(points, rng):
    """A height for a green from its size, with variety: small patches swell a little, big ones more."""
    return round(float(np.clip((0.45 + math.sqrt(area(points)) / 16.0) * rng.uniform(0.7, 1.3), 0.5, 2.6)), 1)


def near(h, spot, d=1.5):
    return math.dist((h["x"], h["z"]), spot) < d


high = json.load(open(os.path.join(HERE, "ponyville_planV18_high.json"), encoding="utf-8"))
rng = np.random.default_rng(19)
# V18's own greens (HorseBucker's patches): a height each
for i, g in enumerate(high["greens"]):
    g.setdefault("rise", rise_for(g["points"], rng))
    g.setdefault("seed", 100 + i)
# the nine mounds become shapes of their own
kinds = ["lobed", "kidney", "teardrop", "ridge", "double", "comma", "lobed", "teardrop", "kidney"]
mound_greens = []
mounds = [n for n in high["notes"] if str(n.get("text", "")).lower().startswith("mound")]
for k, n in enumerate(mounds):
    kind = kinds[k % len(kinds)]
    radius = float(rng.uniform(10.0, 17.0))
    turn = float(rng.uniform(0, math.tau))
    if kind == "double":
        for dx, f, h in ((-0.45, 0.75, 1.0), (0.5, 0.6, 1.6)):
            mound_greens.append({"points": blob(n["x"] + dx * radius * math.cos(turn), n["z"] + dx * radius * math.sin(turn), radius * f, "lobed", turn, rng),
                                 "rise": round(h * float(rng.uniform(0.8, 1.2)), 1), "seed": 200 + len(mound_greens)})
        continue
    mound_greens.append({"points": blob(n["x"], n["z"], radius, kind, turn, rng),
                         "rise": round(float(rng.uniform(0.6, 2.4)), 1), "seed": 200 + len(mound_greens)})
high["notes"] = [n for n in high["notes"] if not str(n.get("text", "")).lower().startswith(("mound", "hill"))] + \
    [dict(next(n for n in json.load(open(os.path.join(HERE, "ponyville_planV17_high.json"), encoding="utf-8"))["notes"] if n["text"].startswith("hill")), text=HILL)]
high["greens"] = high["greens"] + mound_greens
high["version"] = 19
high["built_from"] = "ponyville_planV18_high.json + make_v19.py"


def extra_rises(plan, count):
    """Rises where houses of the high town are not built at this density: the biggest clusters of them."""
    if count <= 0:
        return []
    have = [(h["x"], h["z"]) for h in plan["houses"]]
    gone = [(h["x"], h["z"]) for h in high["houses"] if len(h["design"]) == 1 and not any(math.dist((h["x"], h["z"]), p) < 1.5 for p in have)]
    picked = []
    rng2 = np.random.default_rng(len(gone))
    while gone and len(picked) < count:
        best = max(gone, key=lambda p: sum(1 for q in gone if math.dist(p, q) < 30))
        group = [q for q in gone if math.dist(best, q) < 30]
        if len(group) < 2:
            break
        cx = sum(q[0] for q in group) / len(group); cz = sum(q[1] for q in group) / len(group)
        spread = max(8.0, min(20.0, max(math.dist((cx, cz), q) for q in group) + 5.0))
        picked.append({"points": blob(cx, cz, spread, ["lobed", "kidney", "comma", "teardrop"][len(picked) % 4], float(rng2.uniform(0, math.tau)), rng2),
                       "rise": round(float(rng2.uniform(0.8, 2.0)), 1), "seed": 300 + len(picked)})
        gone = [q for q in gone if math.dist((cx, cz), q) > 34]
    return picked


for setting in ("minimum", "low", "medium", "high"):
    if setting == "high":
        plan = high
    else:
        plan = json.load(open(os.path.join(HERE, f"ponyville_planV17_{setting}.json"), encoding="utf-8"))
        plan["notes"] = copy.deepcopy(high["notes"])
        plan["greens"] = copy.deepcopy(high["greens"])
        if setting in ("medium", "low"):
            h_home = next(h for h in high["houses"] if near(h, H_HOME))
            plan["houses"] = [h for h in plan["houses"] if not near(h, H_HOME)] + [dict(copy.deepcopy(h_home), filler=False)]
        if setting == "medium":
            for h in plan["houses"]:
                if any(near(h, spot) for spot in MEDIUM_BACKGROUND):
                    h["filler"] = True; h.pop("vacant", None); h.pop("residents", None)
        plan["greens"] += extra_rises(plan, EXTRA[setting])
        plan["version"] = 19
        plan["built_from"] = f"ponyville_planV17_{setting}.json + V18's greens + make_v19.py"
    out = os.path.join(HERE, f"ponyville_planV19_{setting}.json")
    json.dump(plan, open(out, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    run = subprocess.run([sys.executable, os.path.join(HERE, "elevation.py"), out], capture_output=True, text=True)
    risen = [l for l in run.stdout.splitlines() if l.startswith("greens risen")]
    print(setting, "real homes", sum(1 for h in plan["houses"] if not h.get("filler", True)), "|", risen[0] if risen else run.stderr[-300:])

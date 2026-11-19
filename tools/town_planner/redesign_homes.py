"""Better houses for the real homes (2026-11-16): made to HorseBucker's V11, writes V12 for him to look over.

usage: python tools/town_planner/redesign_homes.py <planV11.json> <planV12.json> [<planV8.json>] [--picture <png>]

Designs b and c have little more than a bed inside, and nopony much wants to live in one. So the real homes
(the walk-in ones; background houses are left alone) become designs g, h, f and a wherever one fits:

- a household's house first, the best-loved ponies first and with the biggest designs (g, h, f); mares and
  families next (a, f, g); Scootaloo and the stallions get design a, the smallest of the good ones;
- then the homes nopony owns yet, the four designs in turn;
- the new house keeps its door where the old door was (its way to the street stays), so it grows backwards and
  sideways; it may be slid a little along its street or back from it;
- a background house in its way goes (two at most for one home); for a household's house one unowned b or c
  home may go too; nothing may come to stand in a street, a square, a road, water, a landmark or another home;
- a household still left in a b or c moves to the nearest unowned good house, if there is one near.

The third argument restores the bunting lines when the plan has lost them (they were not in V9 or V11).
"""
import json, math, sys
import plan_geometry as G

args = [a for a in sys.argv[1:] if not a.startswith("--")]
SRC, OUT = args[0], args[1]
plan = json.load(open(SRC, encoding="utf-8"))
H = plan["houses"]
HOME = plan.get("design", {}).get("home", 0.95)           # a real home's size against its design's own
GOOD = ("g", "h", "f", "a")
POOR = ("b", "c")

# how well loved each household is (my reading of the show's following): 1 gets the biggest designs
TIER = {1: ["derpy_hooves", "vinyl_scratch", "lyra_heartstrings", "sweetie_drops", "starlight_glimmer", "pinkie_pie", "minuette",
            "berry_punch", "roseluck", "mayor_mare", "cheerilee", "applejack", "golden_harvest", "nurse_redheart", "amethyst_star",
            "lemon_hearts", "aloe", "lotus_blossom", "diamond_tiara"],
        2: ["daisy", "lily_valley", "flitter", "cherry_berry", "strawberry_sunrise", "shoeshine", "silver_spoon"],
        3: ["scootaloo", "caramel", "noteworthy", "pokey_pierce", "dr_caballeron", "drwhooves", "comet_tail"]}
PREFS = {1: ["g", "h", "f", "a"], 2: ["a", "f", "g"], 3: ["a"]}


def tier(h):
    lead = (h.get("residents") or [""])[0]
    return next((t for t, who in TIER.items() if lead in who), 2 if h.get("residents") else 0)


STREETS = [r for r in plan["roads"] if r.get("type", "town") == "town" and len(r["points"]) > 1]
DIRT = [r for r in plan["roads"] if r.get("type") == "dirt" and len(r["points"]) > 1]
RAILS = [r for r in plan.get("railways", []) if r.get("name") != "bunting" and len(r["points"]) > 1]
EDGE = plan["edges"][0]["points"]


def street_edge(p):
    d = min(G.line_dist(p, r["points"]) - r["width"] / 2 - 0.5 for r in STREETS)
    for g in plan["grounds"]:
        ring = g["points"] + g["points"][:1]
        d = min(d, -G.line_dist(p, ring) if G.inside(g["points"], p) else G.line_dist(p, ring))
    return d


def ground_clear(shape):
    """How clear an outline is of streets, squares, roads, rails: the least margin (negative: in one)."""
    pr = G.probes(shape)
    m = min(street_edge(p) for p in pr)
    for r in DIRT:
        m = min(m, min(G.line_dist(p, r["points"]) for p in pr) - r["width"] / 2 - 0.3)
    for r in RAILS:
        m = min(m, min(G.line_dist(p, r["points"]) for p in pr) - 5.0)
    return m


def as_design(h, design, along=0.0, back=0.0):
    """The house as another design, its door where the old door was, slid `along` its front and `back` from it."""
    k = round(G.TOWN["designs"][design]["scale"] * HOME, 4)
    new = dict(h, design=design, scale=k)
    d_old = G.TOWN["designs"][h["design"]]["door"]; k_old = G.house_scale(h)
    d_new = G.TOWN["designs"][design]["door"]
    # the door's sill: its x, and the front wall of the model
    old = (d_old[0] * k_old, G.MODEL[h["design"]][3] * k_old)
    new_l = (d_new[0] * k, G.MODEL[design][3] * k)
    off = G.turn([[old[0] - new_l[0] + along, old[1] - new_l[1] - back]], h["yaw"])[0]
    new["x"] = round(h["x"] + off[0], 2); new["z"] = round(h["z"] + off[1], 2)
    return new


gone = set()             # indices of houses taken out
done = {}                # index -> the new house
log = []
count = {d: 0 for d in GOOD}


def fits(i, new, max_fill, max_real):
    """None if it cannot stand there, else the houses that must go for it."""
    shape = G.shape(new)
    old_clear = ground_clear(G.shape(H[i]))
    if ground_clear(shape) < min(0.2, old_clear) - 0.05:
        return None
    if G.wet(plan, shape) > 0.0 or not all(G.inside(EDGE, p) for p in shape):
        return None
    for l in plan["landmarks"]:
        if math.dist((l["x"], l["z"]), (new["x"], new["z"])) < 40 and G.gap(shape, G.shape(l)) < 1.5:
            return None
    for b in plan["bridges"]:
        if min(math.dist(p, e) for p in G.probes(shape) for e in (b["a"], b["b"])) < 4.0:
            return None
    for w in plan.get("wells", []):
        if min(math.dist(p, w) for p in G.probes(shape)) < 3.0:
            return None
    for n in plan.get("notes", []):
        if n.get("text") == "banner" and min(math.dist(p, (n["x"], n["z"])) for p in G.probes(shape)) < 3.0:
            return None
    out_fill, out_real = [], []
    for j, o in enumerate(H):
        if j == i or j in gone or math.dist((o["x"], o["z"]), (new["x"], new["z"])) > 30:
            continue
        other = done.get(j, o)
        if G.gap(shape, G.shape(other)) >= 1.0:
            continue
        if len(o["design"]) != 1:
            return None
        if o.get("filler", True):
            out_fill.append(j)
        elif not o.get("residents") and not o.get("vacant") and j not in done and o["design"] in POOR:
            out_real.append(j)
        else:
            return None
    if len(out_fill) > max_fill or len(out_real) > max_real:
        return None
    return out_fill + out_real


def upgrade(i, prefs, max_fill, max_real, rank_first):
    h = H[i]
    best = None
    for rank, design in enumerate(prefs):
        for back in (0.0, 1.0, 2.0):
            for along in (0.0, 1.5, -1.5, 3.0, -3.0):
                new = as_design(h, design, along, back)
                out = fits(i, new, max_fill, max_real)
                if out is None:
                    continue
                reals = sum(1 for j in out if not H[j].get("filler", True))
                cost = (rank, reals, len(out), abs(along) + back) if rank_first else (reals, len(out), rank, abs(along) + back)
                if best is None or cost < best[0]:
                    best = (cost, new, out)
    if best is None:
        return False
    _, new, out = best
    done[i] = new; gone.update(out); count[new["design"]] += 1
    log.append((i, h["design"], new["design"], [("background " if H[j].get("filler", True) else "unowned home ") + H[j]["design"] for j in out]))
    return True


real = [i for i, h in enumerate(H) if not h.get("filler", True) and len(h["design"]) == 1]
before = {d: sum(1 for i in real if H[i]["design"] == d) for d in "abcdefgh"}
# 1. households, the best loved first
for t in (1, 2, 3):
    for i in real:
        if tier(H[i]) == t and H[i]["design"] in POOR and i not in gone:
            upgrade(i, PREFS[t], 2, 1 if t < 3 else 0, True)
# 1b. a best-loved household in a design a: a bigger one where it fits (a background house may go for it)
for i in real:
    if tier(H[i]) == 1 and H[i]["design"] == "a" and i not in gone:
        upgrade(i, ["g", "h", "f"], 1, 0, True)
# 2. the homes nopony owns: the four designs in turn (the one there are fewest of first)
for i in real:
    h = H[i]
    if h.get("residents") or h["design"] not in POOR or i in gone or i in done:
        continue
    have = {d: count[d] + before[d] for d in GOOD}
    prefs = sorted(GOOD, key=lambda d: have[d])
    upgrade(i, prefs, 2, 0, False)
# 3. a household still in a b or c: to the nearest good house nopony owns
moved = []
for t in (1, 2, 3):
    for i in real:
        h = done.get(i, H[i])
        if tier(H[i]) != t or h["design"] not in POOR or i in gone:
            continue
        near = sorted((math.dist((H[j]["x"], H[j]["z"]), (h["x"], h["z"])), j) for j in real
                      if j not in gone and not H[j].get("residents") and done.get(j, H[j])["design"] in (PREFS[t] if t < 3 else GOOD))
        if near and near[0][0] <= 45.0:
            j = near[0][1]
            a, b = done.get(i, H[i]), done.get(j, H[j])
            b = dict(b, name=a.get("name", ""), residents=a["residents"]); b.pop("vacant", None)
            a = dict(a, name=""); a.pop("residents", None)
            done[i], done[j] = a, b
            moved.append((H[i].get("name"), round(near[0][0]), b["design"]))

plan["houses"] = [done.get(i, h) for i, h in enumerate(H) if i not in gone]
if len(args) > 2 and not any(r.get("name") == "bunting" for r in plan["railways"]):
    plan["railways"] += [r for r in json.load(open(args[2], encoding="utf-8"))["railways"] if r.get("name") == "bunting"]

# ---- report ----
after_real = [h for h in plan["houses"] if not h.get("filler", True) and len(h["design"]) == 1]
print("real homes: %d -> %d; background houses: %d -> %d" % (len(real), len(after_real), sum(1 for h in H if h.get("filler", True) and len(h["design"]) == 1),
                                                           sum(1 for h in plan["houses"] if h.get("filler", True) and len(h["design"]) == 1)))
print("design   before  after")
for d in "abcdefgh":
    print("   %s     %4d   %4d" % (d, before[d], sum(1 for h in after_real if h["design"] == d)))
print("background houses taken out:", sum(1 for j in gone if H[j].get("filler", True)), "; unowned b/c homes taken out:", sum(1 for j in gone if not H[j].get("filler", True)))
print("households:")
for h in sorted(after_real, key=lambda h: (tier(h), h.get("name", ""))):
    if h.get("residents"):
        was = next((H[i]["design"] for i in real if H[i].get("residents") == h["residents"]), "?")
        print("   tier %d  %-40s %s -> %s  at (%.0f, %.0f)" % (tier(h), h["name"], was, h["design"], h["x"], h["z"]))
print("moved to another house:", moved)
print("unowned homes left as b or c:", sum(1 for h in after_real if not h.get("residents") and h["design"] in POOR))
plan["version"] = 12
plan["built_from"] = SRC.replace("\\", "/").split("/")[-1] + " + redesign_homes.py"
json.dump(plan, open(OUT, "w", encoding="utf-8"), separators=(",", ":"))
print("wrote", OUT)

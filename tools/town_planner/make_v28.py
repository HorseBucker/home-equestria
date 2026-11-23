"""Plan V28 from V27 (2026-11-23 play test).
- "there's another road leading to a house, which I'd rather not have a road going to. It's the house at (180, -186)":
  the background house at (181.2, -185.7) (high and medium; the lower settings do not build it) joins
  "no_door_path_houses", so no sage path is painted from its door to the street.
- "the dirt path leading to the bridge in front of Fluttershy's home is a bit of a mess. It's going into the water, and
  there's a small speck of dirt road on Fluttershy's side of the river": Everfree Road and Meadow Road met on the
  bridge's north end (402.1, -27.57), a metre out over the bank, and Meadow Road's first stretch ran along the stream
  that comes east of the bridge to Songbird Spring (its 3.5 m of paint about a metre from the water). Now Everfree Road
  curves in to end square on the bridge's north end, along its axis, and Meadow Road leaves it 4 m back from the bridge
  and swings north-east, clear of the water (both at least 3.6 m from it), rejoining its old line at (413.45, -38.69).
  "Cottage Path" (all eight points at (404.94, -20.46), the paint's 3 m dot on Fluttershy's bank) is dropped."""
import json, math, os
HERE = os.path.dirname(os.path.abspath(__file__))

BRIDGE_N, BRIDGE_S = (402.1, -27.57), (405.37, -19.39)
_len = math.dist(BRIDGE_N, BRIDGE_S)
_u = ((BRIDGE_S[0] - BRIDGE_N[0]) / _len, (BRIDGE_S[1] - BRIDGE_N[1]) / _len)


def _back(k):
    """k metres back from the bridge's north end along its axis."""
    return (BRIDGE_N[0] - k * _u[0], BRIDGE_N[1] - k * _u[1])


def _bezier(p0, p1, p2, n):
    return [[round((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0], 2),
             round((1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1], 2)] for t in [i / n for i in range(n + 1)]]


def _fluttershy_bridge(plan):
    roads = plan["roads"]
    plan["roads"] = roads = [r for r in roads if not (r.get("name") == "Cottage Path" and len({tuple(p) for p in r["points"]}) == 1)]
    ever = next(r for r in roads if r.get("name") == "Everfree Road")
    meadow = next(r for r in roads if r.get("name") == "Meadow Road")
    cut = next(i for i, p in enumerate(ever["points"]) if p == [393.33, -30.06])
    ever["points"] = ever["points"][:cut] + _bezier((393.33, -30.06), _back(5.5), BRIDGE_N, 6)
    join = next(i for i, p in enumerate(meadow["points"]) if p == [413.45, -38.69])
    meadow["points"] = _bezier(_back(4.0), (405.2, -36.2), (413.45, -38.69), 5) + meadow["points"][join + 1:]


for density in ["high", "medium", "low", "minimum"]:
    plan = json.load(open(os.path.join(HERE, "ponyville_planV27_%s.json" % density), encoding="utf-8"))
    spots = plan.setdefault("no_door_path_houses", [])
    if [181, -186] not in spots: spots.append([181, -186])
    _fluttershy_bridge(plan)
    plan["version"] = "V28"
    json.dump(plan, open(os.path.join(HERE, "ponyville_planV28_%s.json" % density), "w", encoding="utf-8"), indent=1)
    print("V28", density)

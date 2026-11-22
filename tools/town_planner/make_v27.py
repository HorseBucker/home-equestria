"""Plan V27 from V26 (2026-11-22 play test: "fix up the Riverside path ... It goes into the water ... and I see it
occasionally confuse pony's pathfinding into walking into the water a bit. It needs to be further from the water").
Riverside Path (the dirt path between the two north-east bridges) starts at each bridge's end instead of 1.3 m past it
toward the river, and bows east to 255.5 (its edge 6.4 m from the water, was 4.5)."""
import json, os, math
HERE = os.path.dirname(os.path.abspath(__file__))
POINTS = [[250.9, -291.1], [252.3, -291.4], [254.0, -292.3], [255.2, -294.0], [255.6, -296.5], [255.5, -299.5],
          [255.0, -302.5], [254.0, -305.3], [252.6, -307.8], [251.4, -309.3], [250.5, -309.9]]
for density in ["high", "medium", "low", "minimum"]:
    plan = json.load(open(os.path.join(HERE, "ponyville_planV26_%s.json" % density), encoding="utf-8"))
    hits = [r for r in plan["roads"] if r.get("name") == "Riverside Path"]
    assert len(hits) == 1, density
    hits[0]["points"] = [list(p) for p in POINTS]
    plan["version"] = "V27"
    json.dump(plan, open(os.path.join(HERE, "ponyville_planV27_%s.json" % density), "w", encoding="utf-8"), indent=1)
    print("V27", density)

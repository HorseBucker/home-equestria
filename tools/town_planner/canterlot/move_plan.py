"""Moves a Canterlot plan (and the tab's starting plan) by dx, dz metres.

    python tools/town_planner/canterlot/move_plan.py <dx> <dz> [plan.json ...]

With no plans named it moves canterlot_plan.json and the blueprint, references and view in data/canterlot.js.
Stage 2 moved the plan to its site with: move_plan.py 60 -280
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DX, DZ = float(sys.argv[1]), float(sys.argv[2])


def move(plan):
    for key in ("districts", "rivers", "lakes", "walls", "hedges", "roads", "railways", "edges", "grounds", "greens", "woods", "tiers", "fields"):
        for item in plan.get(key, []):
            item["points"] = [[round(p[0] + DX, 2), round(p[1] + DZ, 2)] + list(p[2:]) for p in item.get("points", [])]
    for key in ("bridges", "gates", "falls", "notes", "houses", "landmarks", "sites", "towers", "anchors", "flats"):
        for item in plan.get(key, []):
            if "x" in item: item["x"] = round(item["x"] + DX, 2); item["z"] = round(item["z"] + DZ, 2)
    for ref in [plan.get("reference")]:
        if ref and "x" in ref: ref["x"] += DX; ref["z"] += DZ
    f = plan.get("frame")
    if f:
        f["origin"] = [round(f["origin"][0] + DX, 2), round(f["origin"][1] + DZ, 2)]
        b = f["bounds"]; f["bounds"] = [b[0] + DX, b[1] + DX, b[2] + DZ, b[3] + DZ]
    return plan


paths = sys.argv[3:] or [os.path.join(HERE, "canterlot_plan.json")]
for path in paths:
    plan = move(json.load(open(path, encoding="utf-8")))
    json.dump(plan, open(path, "w", encoding="utf-8"), indent="\t")
    print("moved", os.path.relpath(path, HERE), "to origin", plan["frame"]["origin"])
if len(sys.argv) <= 3:
    js = os.path.join(HERE, "data", "canterlot.js")
    text = open(js, encoding="utf-8").read()
    head = text[:text.index("window.CANTERLOT = ")]
    data = json.loads(text[text.index("window.CANTERLOT = ") + len("window.CANTERLOT = "):].rstrip().rstrip(";"))
    data["blueprint"] = move(data["blueprint"])
    for ref in data["references"].values():
        ref["x"] += DX; ref["z"] += DZ
    data["view"]["x"] += DX; data["view"]["z"] += DZ
    open(js, "w", encoding="utf-8").write(head + "window.CANTERLOT = " + json.dumps(data) + ";\n")
    print("moved data/canterlot.js")

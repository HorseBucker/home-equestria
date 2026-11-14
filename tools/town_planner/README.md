# Ponyville planner

A page for laying out a new Ponyville by hand: houses (real homes and background houses), landmarks,
roads, rivers, lakes, bridges and levelled ground, drawn over the game's real ground and the official
map. It saves one file, `ponyville_plan.json`, which the build tools (not written yet) turn into the town.

Open `planner.html` in a browser (double-click it). The plan is kept in the browser between visits;
"Save plan" downloads it as a file.

## Refreshing the data

The page shows what `data/` holds. To rebuild it from the game (after a game update, or a town change):

```
godot --headless --xr-mode off --path <project> --script res://tools/town_planner/export_ground.gd
python tools/town_planner/build_data.py
```

The first writes the ground heights and paint as the game builds them (generated terrain plus the
published sculpt and paint overlays); the second gathers the town layout, scenery and water and makes
the pictures. `data/reference.jpg` is the official map used for tracing. Its scale bar makes it about 500 m
wide, but its houses are then only 3-4 m across; laid 820 m wide (the default), its small houses
come out the size of the game's small houses (5-6 m) and the built-up town about 300 m across.

## The plan file

World metres, x east, z south (north is -z), yaw in radians about the up axis.
- `houses`: design (a-h), `filler` (true: background house nopony enters), x, z, yaw, name (a note)
- `landmarks`: id of a building in world/props/ponyville/rnl_scenery.json, and where it goes
- `roads`: `type` (`town`: Ponyville's own sage-green packed-earth streets, `dirt`: the game's dirt road), width and a line of points
- `grounds`: outlines of open sage town ground (squares, the space between houses)
- `greens`: outlines of grass left inside the town ground (lawns, gardens)
- `railways`: lines of track; where one leaves the map it joins the game's network (see `rail_links`)
- `terrain`: the planned ground made by `elevation.py` (settings, and a 2 m height grid for the planner)
- a house's `residents`: the ponies who live there (from `assign_residents.py`); a real home with nopony in it is vacant, for the player
- `fields`: outlines with a `crop` (wheat, carrots, vegetable rows, apple orchard, farmyard, flower meadow)
- `woods`: outlines with a tree `density` (scattered, sparse, medium, dense, forest); thicker inside thinner
- `rail_network`: how the game's lines run once the plan's railway replaces the old Ponyville track
- a house may carry `scale` (its size in model units) when it is smaller than its design's usual size
- `rivers`: width and a line of points; `lakes`, `flats`: an outline (flats: optional height)
- `bridges`: width and the two bank points; `notes`: text at a spot
- `edges`: the outline of the area that is rebuilt; the old town inside it is cleared, outside it nothing changes;
  `flatten` (default true) levels the ground inside to `height` (null: the average along the edge),
  blending into the hills outside over the last 20 m
- `reference`: where the tracing map lies

## Tracing the official map

The traced plan, `ponyville_traced_plan.json`, is made in four steps (run from the project folder; each
writes the plan file it is given, or a new one):

```
python tools/town_planner/trace_map.py <project> plan.json        # buildings, town ground, water, roads, railway
python tools/town_planner/tidy_plan.py plan.json                  # join roads, rivers, lakes, bridges, railway
python tools/town_planner/assign_residents.py <project> plan.json # a real home for every Ponyville resident
python tools/town_planner/elevation.py plan.json --preview ground.png
```

- `trace_map.py` reads `data/reference.jpg` by colour: every drawn building becomes a background house
  (design picked to fit and to vary from its neighbours, shrunk to no less than 85% and eased apart so
  none overlap, kept out of water), the sage town ground and its lawns, lakes, rivers, bridges, dirt roads
  and the railway, and the game's landmarks at the map's labels (`MARKS`, as Jacob placed them). R5, R6
  and R7 are left out. It writes `check_*.png` pictures into the folder it runs in.
- `tidy_plan.py` carries every loose road and river end on to what it should meet, lays a road to each
  bridge end, joins the railway pieces, and records where the railway meets the game's network
  (`rail_links`). It lists the ends it left alone. It can be run on any plan, after hand edits too.
- `assign_residents.py` reads the game's residents and households and names their houses.
- `elevation.py` shapes the ground (see the top of the file); it is deterministic, so the build runs it
  again at 1 m from the same plan. Rerun it after moving water, the town ground or buildings.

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
- `scale_plan.py <plan> <factor> <out>` spreads a plan apart while keeping every building its real size
  (the game's houses are bigger than the map draws them: roofs, porches and steps reach 1-2 m past the
  walls). `ponyville_planV3.json` is V2 at 1.5x: no roofs touch, one background house left out.
- `elevation.py` shapes the ground (see the top of the file); it is deterministic, so the build runs it
  again at 1 m from the same plan. Rerun it after moving water, the town ground or buildings.

## Building it into the game

Each step writes game data from `ponyville_planV3.json`; run them from the project folder.

Steps 1-2, ground and water:

```
python tools/town_planner/build/apply_ground.py . tools/town_planner/ponyville_planV3.json
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_ground_half.gd
godot --xr-mode off --path . --script res://tools/town_planner/build/capture_ground.gd [-- view names]
```

- `apply_ground.py` runs `elevation.py` at 1 m and writes a new published sculpt overlay
  (`world/terrain/sculpt/<region>/ponyville_overhaul_20261113`) for each of the four regions under the
  plan: the old overlay's heights elsewhere, the plan's ground over the edge's box; `index.json` points
  at them (the old folders stay, to go back). It replaces `world/water/ponyville_canals.json` with one
  water surface over every river and lake (level, except that a river leaving the map rises or falls to
  meet the ground outside), and cuts the old river ribbons in `world/water/rivers.json` at the edge.
  Run it again after changing the plan: it starts from the earlier overlays, so first restore
  `world/terrain/sculpt/index.json` from git.
- `apply_ground_half.gd` writes the same ground into the "Very Low" quality copy (`world/terrain/data_half`).
Step 3, the ground's paint:

```
python tools/town_planner/build/make_sage_texture.py .        # once: world/terrain/textures_gen/pv_town_sage.png (texture id 22)
python tools/town_planner/build/apply_paint.py . tools/town_planner/ponyville_planV3.json
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_ground_half.gd
```

- `apply_paint.py` paints every square metre inside the edge (sage town ground with no grass blades,
  lawns, a grass ring round the fountain and grass along the sides and back of about one house in four,
  dirt roads, gravel under the railway, river bed under the water, fields, forest floor, the Everfree)
  as a new published surface overlay per region; `world/biomes/authored/bundle.json` (which the game
  reads) and `surface_index.json` point at them. To run again, restore both from git first.
- `apply_ground_half.gd` also writes the paint into the "Very Low" copy once `build/out/control.u32` exists.

Step 4, the houses:

```
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/make_background_houses.gd
python tools/town_planner/build/build_town.py . tools/town_planner/ponyville_planV3.json    # on town.tscn from git
```

- `make_background_houses.gd` makes `world/towns/ponyville/background/house_X_bg.scn` for each design:
  the outside only, merged (7-8 draws), identical materials shared, opaque lilac windows, the door shut,
  no rooms and no interior script (so no resident, bed, furniture or home grant ever uses it), box walls.
- `build_town.py` edits `town.tscn` as text: the old houses, foundations and stair ramps go; each real
  home is the full house as `plot_NNN` (`reserved_for` its first resident, or `vacant`); each background
  house is `BackgroundHouses/bg_NNN`; Sugarcube Corner and the Town Hall move. Every other node is kept
  as it was.
- `capture_ground.gd -- --town ...` draws the pictures with the town scene loaded.

Step 5, landmarks and bridges:

```
python tools/town_planner/build/plan_scenery.py . tools/town_planner/ponyville_planV3.json
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_scenery.gd   # on rnl_scenery.scn from git
```

- `plan_scenery.py` puts each landmark exactly where the plan does (same node names, so the walk-in homes,
  shops and events still find them) and moves its dressing with it; the second market goes by the plaza
  and Twilight's balloon near the library. The plan's bridges replace the old four (the old bridge,
  copied and stretched to each span). Everything else inside the edge is taken out. It updates
  `rnl_scenery.json`, the bridge list in `world/navigation/river_crossings.gd`, `pad_lifts.json` (emptied:
  the old pads are gone) and the town scene's own position pins in `rnl_scenery_defaults.tscn`, and
  writes `build/out/scenery_moves.json`. To run again, restore those files from git first.
- `apply_scenery.gd` edits the baked `rnl_scenery.scn` (its baker is not in the source release).

Step 6, trees and props:

```
python tools/town_planner/build/plan_props.py . tools/town_planner/ponyville_planV3.json
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_props.gd     # on the scenes from git
```

- `plan_props.py` writes the vegetation tiles for the town (meadow round the edge, Sweet Apple Acres'
  orchard inside its fence, the Everfree's edge) and points `bundle.json` and `index.json` at them; it
  places street trees, lamps along the streets, benches and tables by the plaza and lakes, flowerbeds and
  daisies (`build/out/props.json`), the house kit (mailboxes, planters, steps) beside the real homes in
  `world/props/ponyville_kit/placements.json`, and the farm's fences and orchard in `farm_layout.json`.
- `apply_props.gd` rebuilds `town_trees.scn` and `outdoor_props.scn` from those spots.

Step 7, pathing:

```
python tools/town_planner/build/plan_navigation.py . tools/town_planner/ponyville_planV3.json
```

- Adds the town scene, its background houses, `bundle.json` and the farm layout to the walk grid's
  fingerprint (`navigation_revision` in `world/terrain/world_terrain.gd`), so every install rebuilds its
  walk grids for the new town, and moves the river fishing dock to the town shore of Marigold Lake.

Notes:

- `capture_ground.gd` loads only the terrain and water under a plain sky and saves pictures to
  `build/out/captures`; it also checks the water against the ground.
- `export_ground.gd -- --out res://tools/town_planner/build/out/check/` samples the terrain as the game
  builds it, to compare with the plan.
- Source runs need `tools/gaea_study/material_bank.gd` (a stand-in for a developer script the source
  release leaves out) or the ground renders white.
- Before packaging, let Godot import the new `coverage.png` files (exported builds read imported images).

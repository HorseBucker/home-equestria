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
- `bridges`: width and the two bank points; `notes`: text at a spot, and optionally `yaw` (radians, the way the noted thing faces: 0 = +z, pi/2 = +x; the planner draws it as an arrow: press and drag when placing a note, drag its arrow, Q/E, or the Facing field). Notes the build reads: `bench` (a bench exactly there, facing its arrow; plan_props.py), `no bench` (no bench within 4 m)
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
  and the railway, and the game's landmarks at the map's labels (`MARKS`, as HorseBucker placed them). R5, R6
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

## The street redesign (plan V4)

`ponyville_planV4.json` is made from `ponyville_planV3.json` and `town_design.json`:

```
python tools/town_planner/layout_town.py tools/town_planner/ponyville_planV3.json tools/town_planner/town_design.json tools/town_planner/ponyville_planV4.json
python tools/town_planner/elevation.py tools/town_planner/ponyville_planV4.json
python tools/town_planner/rail_route.py . tools/town_planner/ponyville_planV4.json
python tools/town_planner/render_plan.py tools/town_planner/ponyville_planV4.json picture.png [--around x z radius] [--labels]
```

- `town_design.json` is the design, in metres on the shrunken map: the town's streets (middle line, width, which
  sides get houses), its squares, the dirt roads, where landmarks stand and what their fronts face, spots kept
  free, anchors (things the game sets down by code, such as the painting easel) and how rivers begin and end.
- `layout_town.py` shrinks the whole map by the design's `factor` (0.6667: 820 m wide, the scale of V2), sets
  rows of houses along the streets (background houses 0.9 and real homes 0.95 of the game's size: a home's
  door is 1.94 m high at full size and the player 1.8 m), gives every real home the place nearest to where it
  stood, sets every bridge square across its river, joins road ends to bridge ends, and ends every river that
  ran off the map in a spring pool (or the bog) inside it. It prints what it did.
- Changing a house or landmark in the planner afterwards is fine; running `layout_town.py` again starts over
  from V3 and the design, so put lasting changes in `town_design.json`.
- `render_plan.py` draws a plan as a picture (real homes cream, background houses grey, landmarks purple with a
  red line out of their front).
- Landmark fronts: `plan_geometry.py` `MODEL_FRONT` (and the same table in `planner.html`) says which way each
  model's door faces; the station, Hayburger, boutique, kiosks, hot dog stand and Trixie's wagon face their -z.
  `build/qc/model_shots.gd` takes the pictures that table was read from.
- In the plan: `roads` of type `town` are the streets (sage ground is painted along them), `grounds` the squares;
  everything else in town is grass. `anchors`: id, label, x, z, yaw. A lake may be a `spring` or a `bog`.
  `design`: the house sizes the planner gives new houses.

## Checking and finishing a plan

```
python tools/town_planner/check_plan.py tools/town_planner/ponyville_planV5.json [picture.png]
python tools/town_planner/finish_plan.py tools/town_planner/ponyville_planV5.json tools/town_planner/ponyville_planV6.json [--drop-bridge x z]
python tools/town_planner/roof_check.py tools/town_planner/ponyville_planV6.json
python tools/town_planner/elevation.py tools/town_planner/ponyville_planV6.json
python tools/town_planner/rail_route.py . tools/town_planner/ponyville_planV6.json
```

- `check_plan.py`: roofs that overlap, houses standing in a street, road, bridge, the railway or water, whether
  every real home's door and every landmark can be reached on foot from the Town Square, bridges (over their
  river, square across it, a road at each end), residents named twice, a vacant home of every design.
- `finish_plan.py`: the small repairs before a build (a lane to a bridge end no road reaches, the stream
  straightened under a bridge drawn askew, roofs eased apart, one home per pony). V5 is the plan as drawn in
  the planner; V6 is V5 after these, and is what is built.
- `roof_check.py`: the exact roof test, from each design's real outline (`build/qc/export_outlines.gd`);
  `check_plan.py` measures roofs as boxes and so cries wolf for the L-shaped designs.

## The second play test (plan V8)

`ponyville_planV7.json` is the plan as edited in the planner after the first play test of the built town;
`ponyville_planV8.json` is V7 after `playtest_fixes.py`, and is what is built:

```
python tools/town_planner/playtest_fixes.py tools/town_planner/ponyville_planV7.json tools/town_planner/ponyville_planV8.json
python tools/town_planner/elevation.py tools/town_planner/ponyville_planV8.json
python tools/town_planner/detour_check.py tools/town_planner/ponyville_planV8.json <elevation --export dir> [picture.png]
```

- `playtest_fixes.py`: the Golden Oak off the street and turned, with its path; the schoolhouse set back with its
  path, sign and yard; the hospital's sign and benches in front; the party cannon behind Sugarcube Corner; the
  henhouse beside Fluttershy's cottage; Songbird Spring (it was named Froggy Bottom Bog); every bridge's ends 3 m
  past its banks; three footbridges and a meadow path to the southern meadows; the lines drawn with the railway
  tool round the Town Hall named "bunting". The pieces it places are plan landmarks, so the planner shows them and
  they can be dragged.
- In the plan: a note with the text `banner` is a Town Hall street banner (it faces the hall); a railway line
  named `bunting` is a string of pennants, tied at each of its corners to the banner, the Town Hall or the house
  standing there. No build tool lays track or gravel along a line named `bunting`.
- A green (lawn) with a `rise` (planner: select it, "Rise (m)") swells to that height inside its own outline, its
  top rounded, kept clear of houses, streets and water (`elevation.py`; a green too narrow for the slope rises less,
  and the run says which). A note `hill <height> <radius>` is a big smooth hill, `picnic tree` puts a tree there.
- Town densities (`build/build_density.py`) each get their own ground (`apply_ground.py --density`: their own rises)
  and paint (`apply_paint.py --density`: door paths only to their houses); the game picks them by the setting
  (`terrain_sculptor.gd`, `biome_field.gd`).
- A note `chess table [degrees]` is where the Board Games mod's public chess table stands (build_density.py writes
  it to `density/houses.json`; `world/towns/ponyville/plaza_table_spot.gd` moves the mod's table there as it is
  built, on the grass). Without degrees its two seats are set either side of the line from the fountain.
- The pack (`build/make_overhaul_pack.py`) also carries `world/railway/track.scn` (gitignored): the game's track
  with the old line cut out of the town by `cut_track.gd` (run by the `spots` step).
- `plan["terrain"]`: `pad_levels` (a building's pad at a given height instead of the land's own), `door_slopes`
  (the ground rises gently to a door whose sill stands a step up). `elevation.py` also levels both feet of every
  bridge to one height and eases the ground round each pad to `pad_slope` (no scarps).
- `detour_check.py`: the walk from the Town Hall to every spot against the straight line; prints land that the
  rivers cut off or leave a long way round.
- Checks inside the game (its `--lab` hook, with a window; set `APPDATA` to a scratch folder):
  `build/qc/town_lab.gd` (things off the ground, pictures of 50 views in `build/out/lab`) and
  `build/qc/nav_lab.gd` (a pony's route over every bridge, every doorstep, routes to a spread of doors).

## The third play test (plan V10)

`ponyville_planV9.json` is V8 as edited in the planner after the second play test (the paths to the three
footbridges redrawn); `ponyville_planV10.json` is V9 after `playtest_fixes2.py`, and is what is built:

```
python tools/town_planner/playtest_fixes2.py tools/town_planner/ponyville_planV9.json tools/town_planner/ponyville_planV10.json tools/town_planner/ponyville_planV8.json
python tools/town_planner/elevation.py tools/town_planner/ponyville_planV10.json
```

- The Town Hall stands flat on the square: no plinth; its node 4 cm under the ground, so the cobble foundation
  and the stone ramp before its steps are buried (`build_town.py`), and `hall_interior.gd` lifts the spot a pony
  goes in from onto the ground.
- The Golden Oak at (-15.5, -267), its door to the bend of Library Street, with its path; the fountain's four
  lamps spread over the Town Square; the plan key `wells` (a list of [x, z]) places a well exactly
  (`plan_props.py` keeps trees, bushes and gardens off it, and gives that square no other).
- `plan_props.py`: six benches against the Town Hall's sides and back, facing away from it; flowerbeds and garden
  flowers never in a street.
- `plan_scenery.py` `DROP`: the bush clump on the slope behind Fluttershy's cottage and the plant pot in the
  middle of the Town Square are left out.
- The brook is heard from the bank (`world/audio/soundscape.gd`: `STREAM_UNIT`, `STREAM_DB`, `STREAM_REACH`).
- V9 had lost its three `bunting` lines; the script carries them over from V8 (third argument).

Fourth round, same day (still V9 to V10 by `playtest_fixes2.py`):

- A whole ring of grass round the Town Hall, open only for a walk as wide as its steps (`apply_paint.py`).
- A dirt road marked `"narrow": true` is painted its own width (the library's path from its ramp's foot, the
  station's path from its steps to West Row); the plan key `no_door_path` lists landmarks that get no strip of
  town ground to their door.
- `plan_scenery.py` `SEAT`: the barn and the stage by Trixie's wagon stand down in the ground so their cobble
  foundations do not show; `HouseInterior.outside()` lifts any spot before a door that lies under the ground
  onto it (this replaces the Town Hall's own override).
- Game code, by hand: the Cloudominium's door faces the town as it drifts (`cloud_drift.gd`, `FACE_TOWN`); no
  apples while the crowns are bare (`season_state.gd` `crowns_out`, `harvest_state.gd`); the boutique's doorstep
  and furniture (`world/buildings/boutique/`); still water in the Town Square fountain, made at run time
  (`world/water/fountain_water.gd`), its sound very soft and placed at the fountain; the brook loop without
  its bubbling (`make_stream_sound.py`); a day step `drink_fountain` (`world/life/day/actions/drink_at_fountain.gd`,
  `day_tables.json`).
- `qc/probe_scene.gd`, `qc/probe_low.gd`: what a building scene is made of; where a scenery model's steps are.

## Better houses for the real homes (plans V11 to V14)

`ponyville_planV11.json` is V10 as edited in the planner (two kiosks and the party cannon). Designs b and c have
little more than a bed inside, so the real homes become designs g, h, f and a wherever one fits:

```
python tools/town_planner/redesign_homes.py tools/town_planner/ponyville_planV11.json tools/town_planner/ponyville_planV12.json tools/town_planner/ponyville_planV8.json
python tools/town_planner/finish_homes.py tools/town_planner/ponyville_planV13.json tools/town_planner/ponyville_planV14.json tools/town_planner/ponyville_planV8.json tools/town_planner/ponyville_planV12.json
python tools/town_planner/elevation.py tools/town_planner/ponyville_planV14.json
```

- `redesign_homes.py` (V11 to V12, a proposal): each real b or c home becomes a bigger design with its door where
  the old door was; households first, the best-loved ponies with the biggest designs (the `TIER` table); a
  background house in the way goes.
- `ponyville_planV13.json` is V12 as edited in the planner: houses added back so the streets stay full, ponies
  moved between homes, four new residents named on their houses.
- `finish_homes.py` (V13 to V14, what is built): the planner edits a house's name, not its residents, so each
  home's `residents` are read from its name ("Linky" is the pony the game calls shoeshine); houses added or moved
  since V12 that overlap something are slid clear (a neighbour gives way to a hemmed-in home); the library's and
  the station's paths start under their ramp and steps.
- Build steps changed with it: a `narrow` dirt road is laid by distance from its line (`apply_paint.py`: a line
  two cells thick lay half a cell to one side); `plan_scenery.py` `SEAT` lowers the boutique onto its foundation
  and `SINK` sets the fountain on the ground; `make_background_houses.gd` finishes each door as the game does for
  a real house (cleaned door panel, arched doors set back with a jamb) and keeps parts of different vertex
  layouts in separate surfaces.
- Game data, by hand: Cloudchaser, Thunderlane, Sunshower Raindrops and White Lightning live in Ponyville
  (`default_assignments.json`, and a one-time move for existing worlds in `pony_population_config.gd`); Linky is
  named just Linky; Amethyst Star talks at length (her prompt).

## Building it into the game

Each step writes game data from `ponyville_planV8.json`. One command runs them all, in order:

```
python tools/town_planner/build/build_all.py . tools/town_planner/ponyville_planV8.json [--from scenery]
```

Every step starts from the game's own files as shipped; `build/reset_inputs.py . <step>...` puts them back
(`build_all.py` does this itself). The steps, as `build_all.py` runs them:

```
python tools/town_planner/build/reset_inputs.py . all
python tools/town_planner/build/apply_ground.py . tools/town_planner/ponyville_planV8.json                 # 1-2 ground, water
python tools/town_planner/build/make_sage_texture.py .                                                     # 3 once
python tools/town_planner/build/bake_flow.py . tools/town_planner/ponyville_planV8.json                    # 1-2 which way the rivers run
python tools/town_planner/build/apply_paint.py . tools/town_planner/ponyville_planV8.json                  # 3 paint
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_ground_half.gd       # the "Very Low" copy
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/make_background_houses.gd  # 4
python tools/town_planner/build/build_town.py . tools/town_planner/ponyville_planV8.json                   # 4 houses
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/dump_scenery.gd            # 5 (on the scenes from git)
python tools/town_planner/build/plan_scenery.py . tools/town_planner/ponyville_planV8.json                 # 5
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_scenery.gd           # 5
python tools/town_planner/build/plan_props.py . tools/town_planner/ponyville_planV8.json                   # 6
godot --headless --xr-mode off --path . --script res://tools/town_planner/build/apply_props.gd             # 6
python tools/town_planner/build/plan_navigation.py . tools/town_planner/ponyville_planV8.json              # 7
python tools/town_planner/build/plan_code_spots.py . tools/town_planner/ponyville_planV8.json              # 7
godot --xr-mode off --path . --script res://tools/town_planner/build/cut_track.gd -- <x0> <x1> <z0> <z1>   # 7 (the edge's box; needs a window)
```

Steps 1-2, ground and water (`apply_ground.py`, `apply_ground_half.gd`):

- Runs `elevation.py` at 1 m and writes a new published sculpt overlay
  (`world/terrain/sculpt/<region>/ponyville_overhaul_20261113`) for each of the four regions under the plan: the
  old overlay's heights elsewhere, the plan's ground over the edge's box; `index.json` points at them. It
  replaces `world/water/ponyville_canals.json` with one water surface over every river, lake, spring and the bog,
  and cuts the old river ribbons in `world/water/rivers.json` at the edge (the game does not draw them near the
  town anyway: their surface stands far above today's ground).
- `apply_ground_half.gd` writes the same ground, and the paint once `build/out/control.u32` exists, into the
  "Very Low" quality copy (`world/terrain/data_half`).

Step 3, the ground's paint (`make_sage_texture.py`, `apply_paint.py`):

- The town's own texture (id 22, `world/terrain/textures_gen/pv_town_sage.png`, a 6 m tile: flat sage with a
  fine grain, pale patches, small pebbles and a few dark scuffs, no grass blades, a path for ponies).
- Sage along every town street (roof line to roof line), over the squares, and as a short path from each front
  door to its street; everything else in the village is lawn. Dirt roads, gravel under the railway, river bed
  under the water, fields, forest floor, the Everfree. A new published surface overlay per region;
  `world/biomes/authored/bundle.json` (which the game reads) and `surface_index.json` point at them.

Step 4, the houses (`make_background_houses.gd`, `build_town.py`):

- `world/towns/ponyville/background/house_X_bg.scn` for each design: the outside only, merged (8-9 draws),
  opaque lilac windows whose panes reach in behind their frames, a lilac lining inside the walls so no daylight
  shows past a pane, the door shut, no rooms and no interior script, box walls.
- `build_town.py` edits `town.tscn` as text: the old houses, foundations and stair ramps go; each real home is
  the full house as `plot_NNN` (`reserved_for` its first resident, or `vacant`); each background house is
  `BackgroundHouses/bg_NNN`; Sugarcube Corner and the Town Hall move (the Town Hall 4 cm proud of the ground).

Step 5, landmarks and bridges (`dump_scenery.gd`, `plan_scenery.py`, `apply_scenery.gd`):

- `dump_scenery.gd` reads where every piece of the baked scenery really stands. The scenery list
  (`rnl_scenery.json`) keeps a building's lowest ground, not its floor, and nothing of the Cloudominium's height
  in the sky; the first build used the list and sank the buildings.
- `plan_scenery.py` puts each landmark where the plan does, its floor 12 cm clear of the highest ground under
  it (the Cloudominium at its height in the sky), and moves its dressing with it; a piece that would stand in
  something steps aside up to 8 m. The market's stalls and goods, the balloon and its tables stand where the
  plan has them. The fountain's benches turn their backs to it. Trixie's trunk and cannon stand beside her
  walk-in wagon. Boulders and pebbles (copies of the old river bank's) stand round the head of each spring
  pool, on the side its rise stands. A stall's goods stay on its counter; loose goods that cannot lie by their
  stall are left out. The plan's bridges replace the old four. Everything else inside the edge is taken out. It
  updates `rnl_scenery.json` (doors carried along), `world/navigation/river_crossings.gd`, `pad_lifts.json`
  (emptied) and the town scene's own pins in `rnl_scenery_defaults.tscn`.
- `apply_scenery.gd` edits the baked `rnl_scenery.scn` (its baker is not in the source release).

Step 6, trees and props (`plan_props.py`, `apply_props.gd`):

- Vegetation tiles (meadow round the village, woods, the Everfree; none in the village, whose lawns grow grass
  blades from the ground's own texture); town trees on the lawns behind the rows and in a ring outside; lamps
  along the street edges; benches, tables, flowerbeds, daisies; the garden kit beside the houses in
  `world/props/ponyville_kit/placements.json` (a real home's rows are named for its node, `house:plot_NNN`, so
  its resident tends that garden; two wells); Sweet Apple Acres' fences and orchard in `farm_layout.json`.

Step 7, pathing and the code's own spots (`plan_navigation.py`, `plan_code_spots.py`):

- The walk-grid fingerprint (`navigation_revision` in `world/terrain/world_terrain.gd`) covers the town scene,
  its background houses, `bundle.json` and the farm layout, so every install rebuilds its walk grids; the
  fishing dock moves to the town shore of Marigold Lake.
- `plan_code_spots.py` rewrites the world coordinates written into game scripts and data: Trixie's walk-in wagon,
  the painting easel, the town bell and rooster, where Twilight's teleport lands and the library door, the title
  screen's views, the cider press, Anon's row of saplings and the farm's ground probe; the stations' and jobs'
  work points, Hearth's Warming's arch and tree, the Ponyville region's middle and spawn point, `PlayerSpawn` in
  `world/main.tscn`, the map's fallback markers.
- `cut_track.gd` takes the old railway (rails, bed, the old platform, their collision) out of
  `world/railway/track.scn` inside the plan's edge: it ran through what are now houses. The file is not in git;
  the first run keeps an untouched copy in `build/out/originals/track.scn`, which later runs start from. The
  plan's own line still has to be laid: the track's builder is not in the source release.
- `world/mechanics/jobs/cider_stand.gd` now stays hidden until the farm stall it lines up with exists (the stall
  is only built once the player is near the farm; until then the stand, keg and all, stood at the world's origin).

Step 8, the town at each density (`build_density.py`, after the full build of the high plan):

```
python tools/town_planner/make_density_plans.py tools/town_planner/ponyville_planV14.json                  # plans for each setting
python tools/town_planner/fill_vacant_homes.py tools/town_planner/ponyville_planV14_{minimum,low,medium,high}.json
python tools/town_planner/build/build_density.py . tools/town_planner/ponyville_planV14.json tools/town_planner/ponyville_planV15_{minimum,low,medium}.json
```

- Settings > Graphics > Town density (Follow preset, Minimum, Low, Medium, High; Follow preset is Minimum on Very
  Low, Low, Medium, then High): 75, 130, 190 or 260 houses. The choice is kept in `user://town_density.cfg`
  (`[town] density`), not in settings.cfg: the game's Settings script loads before any mod, so a mod cannot add a
  row to it; `settings_page.gd` draws the row itself. High is `town.tscn` as built; the
  others are `town_<setting>.tscn`, `town.tscn` with that plan's houses: a house the full town has as the same
  kind and size is its node as built, one that changed is made as `build_town.py` makes it. A house has one name
  at every setting (the full town's; `plot_5NN` / `bg_5NN` for those real or background only below High).
- The gardens of each lower town (`world/props/ponyville_kit/density/<setting>.json`, plan_props.py's gardens step
  run on that plan, nothing else of it): they replace `placements.json`'s garden rows (group `house:*`, id
  `*_ovNNNN`) when the town loads at that setting (`town_density.gd kit_entries`, read by `kit_dressing.gd` and
  `kit_spots.gd`). Trees, street furniture, bunting, farm and vegetation are the full town's everywhere.
- `world/towns/ponyville/density/houses.json`: every house that is a real home at some setting, and each design's
  footprint, for keeping the player's home.
- The game: `main.tscn`'s PonyvilleTown is an empty root (`town_root.gd`) that fills itself with the chosen town
  as it becomes ready (`town_density.gd fill`), before `game.gd` finds it; the title screen loads the scene
  alongside `main.tscn`. A change applies at the next world load (Settings > Graphics > Reload world now saves and
  reloads the world). `game.gd`, `game_saves.gd`, `game_town_adapters.gd` and `director_prompts.gd` are the game's
  own: the bundled Board Games mods replace them too, so the overhaul does not (the fountain attaches from `fill`,
  a mid-flight balloon save is put right by `balloon.gd` itself). The walk grid keys itself on the
  colliders, so each density has its own cache.
- The player's home is kept at every density: `arrival_story.gd` remembers each world's home in
  `user://town_homes.json` (scene, name, transform) whenever it is found; when a town is instanced, every
  remembered home this setting lacks as a real home is put back, and the background houses its footprint stands
  on are taken out (never a pony's home or another remembered one). A world's home from before this setting is
  found once from its saved `arrival.home` against `houses.json`. The setting's note warns about any world whose
  home could not be remembered (none, unless the file cannot be written).
- Checks: `build/qc/lab_density.gd` (the loaded town, its houses, gardens and kept homes; `--grant` gives a home
  and shows it remembered) with `[town] density="low"` in the scratch folder's `town_density.cfg`; `perf_lab.gd`
  the same way.
- After a rebuild of the high plan, run the three commands again: the density plans come from the built plan.

Old saves (`world/towns/ponyville/overhaul_migration.gd`, from `arrival_story.gd prepare`): the first time a world
from the game's own Ponyville loads with the overhaul, its home (an old house's place id) is let go, so Mayor Mare or
Princess Celestia can give a new one of the player's choosing (HorseBucker, 2026-11-18). Only the pony who gave the old
house is told, as a memory of hers: it needed major repairs and is closed for renovation, his belongings are in the
Town Hall chest, and he is welcome to move into another house. Nothing says the town changed. Everything of his out
in the world that the new town could have buried (furniture placed in the old home, things left lying in town) goes
into the Town Hall chest, never the briefcase (27 slots, may be full). The player saved in town is put at the Town
Hall's door, ponies saved in town start at home, the balloon goes back to its pad. The world's state and autosave are
copied to its `saves/archive` first (`autosave_before_ponyville_overhaul.json`). It runs once (state
`ponyville_overhaul`); a new world is stamped at once. Ponies' own homes (the world's `homes.json`) need nothing.

The Town Hall chest (`world/props/town_chest/`): a storage chest against the hall's west wall, in front of the ledge
that runs round it (`town_chest.gd`, built from simple shapes after the show's chest: golden box, zigzag foot, iron band
with rivets, round lock plate, rounded lid). E (desktop) or a VR trigger touch opens it: the lid swings open and its
page (`chest_menu.gd`) lists the chest beside the briefcase, to move things either way (Take, Take all, Store, Store
all) or throw them away (Discard 1, Discard all, which asks "Sure?" first). One chest per world, kept in the world's
state (`chest_store.gd`, world_context "town_hall_chest"), so it is saved with the world without touching
`game_saves.gd`. Placed by `town_density.gd fill`. Checks: `build/qc/lab_chest.gd` (pictures shut, open and of the
page; the moves), `build/qc/lab_hall.gd` (the hall's floor by rays and pictures inside).

Watch Party (HorseBucker's mod, separate: `../home-equestria-watch-party`, a sparse worktree of branch `watch-party-0.3.1`):
1.2.1 places its market stand inside the market's white tent (the game's `tent_friagram_lightbrown_01`, beside the pink
furniture tent) relative to that tent, and the vintage set at the Everfree's edge by Fluttershy's cottage, from its
`spots.json`. `tools/town_planner/watch_party_spots.py <plan> --mark` writes a copy of a plan with the spots as notes;
moving or adding notes `tv stand [deg]`, `tv crt [deg]` and running it without `--mark` writes them back. Build with
`python ../home-equestria-watch-party/tools/mods/pack_mod.py watch_party --out <file>`. `build/qc/lab_wp.gd` shows
where they stand.

The mod pack (`build/make_overhaul_pack.py`): `ponyville_overhaul.pck` for the game's mods folder, every game file
the overhaul changed since the game's own source (git `8919fff`, 0.3.1.2), read from what is staged in git (so
nothing untracked slips in; a file with unstaged changes stops the build). Scripts and text scenes go in with a
`.remap` to themselves (the game's own remap to its compiled copy would win), imported textures and sounds as
their `.import` and `.godot/imported` data. `game_version` is the game's, so the loader does not hold it back.
Tested in the installed game with a scratch APPDATA (`[debug] unlocked=true` in its settings.cfg lets the player
build take `--world-id`, `--new-game`, `--skip-title`, `--lab`; a lab script goes in a second small pack).

What the 2026-11-18 play test changed:

- Old saves (`overhaul_migration.gd`, version 3): a mod's item (`chest_store.gd from_mod`: goods the game's own
  list lacks, as Watch Party's sets, or anything drawn from `res://mods/`, as the Pedal Copter and Mirror Pool) goes
  into the briefcase, never the chest (its mod looks for it in the briefcase and the world only, and made another);
  the ponies' gifts set out in their old houses (`pony_belongings` rows with a pose, which cannot be picked up) go
  into the chest. The giver's memory of the old house is short and plain ("closed for some repair work ... do not
  bring it up yourself"); the vivid first version had every pony talking about floors and roofs. A world brought up
  to date by version 2 is tidied once on load (`_tidy`, `_soften`): mod items back to the briefcase or let go where
  the player has another, gifts to the chest, the memory corrected. The chest refuses mod items.
- Background houses (`make_background_houses.gd _back_door`): a closed dark box tight behind the front door
  (back, floor, sides, top) instead of a board half a metre back; the leaf is a few centimetres narrower than its
  opening and E and G showed the grass under the house through the gaps. `build/qc/lab_bgdoor.gd` pictures a real
  and a background door of each design.
- Seats (`plan_scenery.py SEAT`): the day spa, the schoolhouse and the windmill by the school sit down until their
  cobble bases do not show (measured with `build/qc/lab_tent.gd --node <name> --dist <m>`).
- The Town Hall's benches (`plan_props.py`): one centred on each side and one behind, their backs nearly against
  the wall (`BENCH_OUT`), where two a side had left a wedge a pony got stuck in.
- Density plans (`make_density_plans.py HIGH_ONLY`): the A house outside Golden Oak (x 3, z -252), and the E house
  beside it that took its place, only in the full town; a player whose home it is keeps it (`keep_homes`).
- School lessons (`world/ai/director_group.gd _lesson`, `school.gd` meta `school_class`): with the class in the
  schoolyard and Anon near, every LESSON_EVERY seconds the exchange is a lesson Cheerilee leads on a topic she picks.
- Crusades (`routines.json`, `day_planner.gd`, `crusade.gd`): a row's `chance` (0.55 for the Crusaders, one roll for
  all three) and a place's `ideas` (one picked per day: step.idea); their intents name the place and the idea, and
  as they set off from the clubhouse with Anon near they talk over that plan (`director_group.gd request_scene`), so
  what they say and where they go agree.

Checking the build:

```
godot --xr-mode off --path . -- --new-game --skip-title --lab res://tools/town_planner/build/qc/town_lab.gd [--lab-views name,name]
```

- `build/qc/town_lab.gd` runs inside the real game (set `APPDATA` to a scratch folder first): it reports what
  stands at the world's origin, anything off the ground, homes and ponies, then visits a list of views, saving
  a picture and the frame's cost for each in `build/out/lab`.
- `build/qc/probe_town.gd` (what stands near a spot in the town scene), `model_shots.gd` (a model from above
  and both sides), `list_parts.gd`, `count_house.gd`: smaller checks without the game.
- `capture_ground.gd` draws the terrain and water (with `-- --town`, the town scene) without the game's systems.
- Source runs need `tools/gaea_study/material_bank.gd` (a stand-in for a developer script the source release
  leaves out) or the ground renders white.
- Before packaging, let Godot import the new `coverage.png` files (exported builds read imported images).

What the second play test added to the steps (2026-11-15):

- Ground: `bake_flow.py` writes `world/water/ponyville_flow.json` (the current's direction and speed in every river,
  from each spring to the lakes, and the rivers' lines for the brook sound); the water shader drifts its pattern
  and soft foam streaks along it, and `world/audio/soundscape.gd` plays a quiet brook at the nearest stretches of
  river (`make_stream_sound.py` made `world/audio/soundscape/stream.ogg`).
- Paint: a band of grass along the Town Hall's walls (not before its steps); sage paths to landmarks' doors; the
  town ground's tile is turned and shifted from place to place (`world/terrain/textures.json`), its pale patches
  fainter.
- Houses: each background house leans a little its own way (`lean` on its node; `plan_geometry.house_leans`).
- Scenery: a building's seat can differ from "12 cm clear" (`SEAT`: the Golden Oak's roots and the henhouse stand
  into the ground, the barn's floor half a metre over it); dressing may not come to stand in a street; the Town
  Hall's banners are copies at the plan's `banner` notes, 1.45 times the size; bridges are as long as the plan
  draws them and no steeper than `BRIDGE_CLIMB` at their feet, a little under their level ground; the old round
  crop patches are gone; the barn carries a `NavigationAnchor` in its yard.
- Props: lamps stand on the grass beside the sage of every street and square and clear of every way in to a door;
  no trees before a landmark's door, on steep ground or round the henhouse; the school's white picket fence
  along Apple Road; beds of crops over Carrot Top's fields; drifts of flowers over the flower meadow; apple trees
  round the Crusaders' clubhouse; bunting.
- Game code, by hand (not rewritten by a build): `world/buildings/house_ceilings.gd` and the route choice in
  `world/navigation/walk_grid_service.gd` (both from modChad's Pathfinding Fix 1.1.0), `CACHE_VERSION` 8;
  each pony's avoidance circle follows her size, also from it (`pony_navigator.gd` `sync_agent_size`, called from
  `set_body_scale` in `pony_locomotion.gd` and `spike.gd`, and from `princess_hybrid.gd`, whose clearance is now times her size);
  getting to and into places (2026-11-23): the ground merge after the native sampler (`walk_grid_service.gd`
  `_merge_terrain`, from PR #20), a landmark's arrival spot never under a roof unless it is a walk-in building
  (`navigator_commands.gd` `_roofed`), the Hayburger met beside its door (`place_directory.gd`), a landmark with a
  walk-in home names the home's place for going in (`place_directory.gd` prompt lines), a failed long trip not
  re-planned without end (`pony_navigator.gd`), a long flight into a house lands at its door (`navigator_routes.gd`),
  the Golden Oak's and boutique's door approach on the ground (`golden_oak/home.gd`), a porch on the Cloudominium's
  cloud (`cloudominium/home.gd`); PR #20's doorway following, standing fallback and indoor departure as published
  (`pony_action_executor.gd`, `doorway_follow.gd`, `house_travel.gd`, `pony_posture.gd`, `navigator_commands.gd`);
  `world/navigation/river_crossings.gd` (a trip is led over a chain of bridges, not one bridge only; the build
  rewrites only its `BRIDGE_ENDS` and no longer resets the file); `world/props/ponyville_kit/kit_dressing.gd` (the
  flower meadow's clumps are dots of colour past their own range); `world/buildings/cloudominium/cloud_drift.gd`;
  `world/life/living_world_runtime.gd` (no meeting spots found across water); `world/buildings/homes.json` (the
  barn's own place id); `world/characters/princesses/princess_hybrid.gd` (Celestia's 1.85 m).

# Canterlot planner

The remade Canterlot's layout, worked out in stages. **Stage 1 (now): the shape plan.** It holds the city's footprint,
its crescents and its rivers, traced from the reference painting. Streets, district names, buildings and heights come
later. So do the mountain, the meadows and the station.

| | |
|---|---|
| `make_canterlot_plan.py` | Traces the shape plan from the measurements at its top. Writes `canterlot_plan.json`, `data/canterlot.js` (the tab's starting plan) and `data/painting_topdown.jpg` (the painting straightened to the plan's scale). |
| `refine_canterlot_plan.py [in] [out]` | Cleans up a hand-edited plan. In defaults to `canterlot_planV2.json`, out to `canterlot_plan.json` and the tab's starting plan. It builds the Sky Harbor as one dock, rounds the masses' tips and pinch points, makes the rivers on open ground meander and vary in width (never at a bridge, gate or fall), and gives every river a basin to end in. Everything drawn by hand is kept. |
| `refine_harbor_moat.py [in] [out]` | The third pass. In defaults to `../canterlot_planV3.json` (the hand-drawn harbor), out to `canterlot_plan.json` and the tab's starting plan. It rebuilds the hand-drawn Sky Harbor at airship scale (same layout, stairs and notes; platforms about two thirds of the drawn size, 30 m boarding fingers) and runs the East River smooth against the South city's wall as its moat. |
| `canterlot_planV2.json` | The plan as edited by hand in the tab, the refiner's input. Running `make_canterlot_plan.py` again would start over without these edits. |
| `render_canterlot.py [plan]` | Draws a plan. Writes `shape_map.png` (for review: sizes, water, a grid and a scale), `shape_on_painting.png` (the outlines over the painting) and `shape_overlay.png` (for the planner). |
| `canterlot_plan.json` | The plan. Save the Canterlot tab over it, then render it again. |
| `data/reference_painting.png` | The reference painting as given. |
| `v1/` | The first, full layout (anchored on the old station). Kept for reference only. |

Open `../planner.html`, then click **Canterlot** at the top (or open `planner.html?town=canterlot`). The tab keeps
its own plan in the browser, apart from Ponyville's. **Reset to blueprint** brings back the generated plan. Under
**Reference picture**, choose the straightened painting or the shape map to trace over.

## Placement and scale

- **Clean slate:** everything inside the Canterlot region is wiped and rebuilt, including the old station and track
  and the mountain. The plan ignores all of it, and the station goes in once the layout is settled.
- **Centred on the region:** the footprint is centred on the region's centre, world (780, −1990). The centre plaza
  lands at world (761, −1992). The city faces south, toward Ponyville.
- **Scale:** 1.15 m per painting unit, against 1.0 in the first layout. The centre district is 460 m across
  (it was 400 m).

| | |
|---|---|
| Whole footprint | about 1,050 m east–west by 1,230 m north–south, world x 254–1307, z −2604 to −1376 |
| Centre district | 460 m across |
| Inner crescent | 41 m at its tips, 55 m in the middle: two rows of houses with a street between |
| Lower crescent | 64 m at its tips, about 120 m in the middle: four or five rows of houses |
| Walking | across the centre about 1½ min, north to south about 4 min (at Anon's 5.5 m/s) |

## The masses

| Mass | What it is |
|---|---|
| Centre | The round centre district. |
| Inner crescent | Hugs the centre's west side across the Castle Channel. Bridged to the centre in four places. |
| Lower crescent | Outside the inner crescent and a step below it. The Sky Harbor leaves from it. |
| Sky Harbor | Up the mountain from the connector: the middle dock, the upper dock and a viewing area, each up a flight of stairs. Out over the drop: the North Hub off the upper dock's ledge, the West Hub on a causeway from the connector, and the Lower Hub on the lower crescent, joined to that causeway by stairs inside it. Boarding fingers end in mooring pads. |
| Castle | The castle's promontory, between the channel, the canal and the spillway. |
| South city | Below the Lake Canal, out to the East River and the south cliff. |
| North bank | The slope between the North River, Twin Falls and the centre. |
| Cliff terraces | Three lobes hanging off the south cliff, two with pools. |

## The water

- **Sources:** the North River and Twin Falls Run come down off the mountain from one source. Twin Falls and the
  Great Falls drop into **Falls Lake**.
- **Round the centre:** the **Lake Canal** leaves the lake's west end and wraps the centre's east and south sides,
  widening from 10 m to 26 m. The thin **Castle Channel** (7–10 m) wraps the west side, between the centre and the
  inner crescent. The two meet at the castle.
- **Over the cliff:** the **Royal Spillway** drops over the cliff from the castle. The **East River** leaves the lake's
  east end, runs smooth against the South city's wall as its moat, widening from 10 m to 24 m before the East Falls. Two brooks wind through the south
  city to the Garden Falls.

**River widths:** each river point is `[x, z, width]`. In the tab, select a river, then click one of its points:
**Width here** sets the width at that point.

## Stage 2: the site

The old Canterlot mountain and plateau are wiped to open ground, ready for the new mountain.

| | |
|---|---|
| `export_terrain.gd` | Writes the world ground as the game builds it (`terrain.json` + `terrain.f32`) over a box, at any step. |
| `wipe_site.py <ground dir> [--write]` | Takes a 1 m export of the ground from BEFORE the wipe. Draws `out/site_before.png` and `out/site_after.png`; with `--write`, writes the sculpt overlays `world/terrain/sculpt/<region>/canterlot_wipe_20261128`, points `index.json` at them (the regions' earlier overlays are listed in `wipe_undo.json`) and leaves `out/wipe_half.*`. |
| `apply_wipe_half.gd` | Bakes the wipe into the "Very Low" terrain copy (`world/terrain/data_half`). |

- **The wipe:** a box from x −520 to 2050 and z −3300 to −1420, rounded, holding the old mountain and the new site.
  A second box fills the old pit at the mountain's foot (the "heartland_arena" terrain stamp, x −630 to 70, z −2116 to
  −1416: nothing in the game used it). It stays clear of the railways to Cloudsdale and to the Heartland and of the
  Neighagra river. The new ground
  is a membrane stretched from the land all round it (no bumps of its own), and the old ground fades into it over
  250 m, so no seam shows.
- **The new site (proposed):** the shape plan moved 60 m east and 280 m north (`SHIFT` in `wipe_site.py`). The plan
  files are not moved yet.
- **To see it in the game:** run `view_site.cmd`. It starts the game from this source folder (with its own save folder,
  so real saves are untouched) and puts you in flight above the foothills facing the site (`lab_visit.gd`; `--at x,y,z
  --face x,z` for another spot). Space up, Ctrl down, Shift faster, `\` walk or fly, `` ` `` the console.
- **Undo:** put each region in `wipe_undo.json` back in `world/terrain/sculpt/index.json` (or restore `index.json`
  from git) and restore `world/terrain/data_half` from git.

## Stage 3: the mountain (V5)

V5 is the designer's V4 at half size, seated into the mountain. The green (lawn/garden) mark is the mountain's
footprint: whatever part of the city lies inside it stands on the mountain; whatever lies outside it projects over the
drop on a rock slab (the terrain heightmap cannot overhang).

| | |
|---|---|
| `make_v5.py [in=canterlot_planV4.json]` | Makes `canterlot_planV5.json` and `canterlot_plan.json`, and the planner's starting plan in `data/canterlot.js`. The city is halved about the centre plaza; the marks round it (footprint, rebuilt area, Mountain tier, roads) are halved with it near the city and left as drawn from 1.5 km out. Rivers and falls are halved (no narrower than 5 m and 4 m); roads, bridges, gates and towers keep their widths. Each district gets a `level` (m above the plaza); the docks are listed in `docks`. The footprint drops the castle (it hangs completely) and takes in the docks, the cliff terraces and the harbor connector (they sit on ledges). |
| `render_layout.py [plan] [out.png] [--zoom]` | A layout sheet: the mountain under the districts, levels, docks, and the parts that project hatched (`out/v5_layout.png`, `out/v5_layout_city.png`; `out/v4_layout*.png` for comparison). |
| `build_mountain.py <ground dir> [--write]` | Takes a 1 m export of the ground with no mountain on it (`export_terrain.gd -- --bounds 0 2450 -3800 -1200 1`). Draws `out/mountain_map.png`, writes `out/platform.json` (the slabs). With `--write`, also writes the heights (`world/terrain/sculpt/<region>/canterlot_mountain_20261128`), the paint (`world/biomes/authored/surface/<region>/canterlot_mountain_20261128`) and `out/mountain_half.*`. A rerun starts again from the overlays listed in `mountain_undo.json`. `CANTERLOT_DEBUG=1` also saves its fields to `out/debug.npz`. |
| `build_platform.gd` | Makes `world/canterlot/platform.scn` from `out/platform.json`, with collision. |
| `world/canterlot/canterlot_ground.gd` | Puts the slabs in the world; `world/towns/ponyville/town_root.gd` (an overhaul file) attaches it. |
| `apply_wipe_half.gd [-- --name mountain]` | Bakes the wipe, then the mountain, into the "Very Low" terrain copy (restore `world/terrain/data_half` from git first). |

- **The city:** 515 × 622 m (0.20 km²), the plaza at 850 m. The Centre, Inner crescent, South city and the harbor
  connector are on the plaza's level, and so is the castle, across its moat; the North bank climbs 20 m toward the
  mountain; the Lower crescent is 4 m down, the viewing terrace 10 m. The basins are sunk deep: the West Pool's 30 m,
  the Royal Spillway's 35 m, the South Basin 60 m (the lowest). The docks are at +8, +16 and +24 m.
- **Channels:** the plan's rivers through the city are cut 5 m into its ground; round the castle 10 m (its moat). The
  lakes are 3 m pools. No water yet.
- **What projects** (20% of the city): the castle (about 550 m of air under its outer part), the outer cliff edges of
  the South city and the Lower crescent, and the harbor's outer hubs. A slab's mesh reaches 6 m back over the city's
  ground; its underside falls at 50° in from its free rim and, near its root, dives into the cliff, so the overhang
  grows out of the rock. The terrain under a slab only keeps 1.5 m below its top (it is never cut to fit).
- **No hard steps:** the terrain is a height grid, and a height that jumps between two neighbouring samples along a
  mask drawn on the 2 m grid shows as a row of teeth (the mask's staircase), and as shards where a slab meets the rock.
  Every level, edge, channel and blend in `build_mountain.py` works from smoothed signed distances and eased weights,
  never from a 0/1 mask, and the 1 m write upsamples smoothly. Keep it that way in later passes.
- **Round the city:** the rock rises gently first (inside the rebuilt area about 40 m over 150 m, elsewhere a 0.6
  grade over 110 m), then steeply. The Mountain tier's cliff (+320 m) climbs after a 120 m apron, sheer only where
  Twin and Great Falls come down.
- **Below the city:** the footprint's edge near the city is the cliff's top. The cliff drops plumb under the castle and
  about 83° elsewhere, with buttresses, short staggered rock ledges and a talus flare at its foot. Under the harbor it is
  a slope (about 53°) reaching out to the docks.
- **The mountain** (`PEAKS`, `DOME`): the summit (about 2,000 m) behind the city to the east-north-east, a 1,650 m
  spire behind the docks, ridges of 1,550 and 1,500 m framing the city; foothills about 750 m over the plain across the
  rest of the footprint, with irregular spurs. The entrance path (the plan's street) is a ledge falling at 10% from the
  city's gate round the south flank.
- **Kept clear:** the railway to Cloudsdale crosses the footprint's north end in a pass; the Neighagra river keeps
  its banks.
- **Undo:** point each region in `mountain_undo.json` back in the two indexes, restore `world/terrain/data_half` from
  git, and delete `world/canterlot/platform.scn`.

## The V6 plan (planner only so far)

V5 with the crescents widened and the castle made round, laid against the painting. `canterlot_plan.json` (what
`build_mountain.py` builds) is still V5 until V6 is agreed; copy `canterlot_planV6.json` over it to build V6.

| | |
|---|---|
| `expand_crescents.py` | V5 → V6: the Inner and Lower crescents widened 20 m each, outward (everything beyond them moved out with them, fading away by 450 m). |
| `merge_castle_channel.py` | One river between the Centre and the old castle (superseded by `round_castle.py`, which rebuilds it). |
| `canterlot_planV6_crescents.json` | V6 at that stage: the starting point of the two steps below. |
| `trace_water.py <in> <out>` | The mountain's rivers, the cascades and the Falls Lake traced from the painting's water (its colour), at its widths; the far-east stream carried down to the East River. |
| `round_castle.py <in> [out]` | The castle a circle (r 55) touching the ring river across its 7.5 m moat; the Centre a circle (r 115.5); the river ringing it, joined tangentially by the North River and the Lake Canal (15 m from the lake, 10 m round the south, 7.5 m at the moat); the moat round the castle to the two round basins (falls over the pool's lip); the South Basin's pool filling its bowl; every district round them rebuilt by area to the rivers' banks, the walls and the basins (shared edges, no gaps). Writes the plan and the planner's starting plan. |
| `render_review.py [plan] [prefix]` | Review sheets: the plan over the painting, close-ups, the layout, and numbers (circle fits, widths, overlaps, holes, seams). |

To rebuild V6: `python trace_water.py canterlot_planV6_crescents.json <tmp>` then `python round_castle.py <tmp>`.

## The V8 plan (planner only so far)

`canterlot_planV7.json` is the hand-edited plan (walls, gates, the mountain pushed back to the basins).
`python make_v8.py` builds `canterlot_planV8.json` from it and makes it the planner's blueprint.
Its docstring lists what it changes. In short:
- districts are rebuilt to their walls;
- the viewing balcony overhangs the Spillway Pool;
- the South Basin is flush on the south wall, with the East River falling into its north-east tip;
- the basins are stone bowls (`"support": "masonry"`) off the mountain, each with an overflow (`"overflow": true` falls).

`python make_v10.py` builds `canterlot_planV10.json` from the hand-edited `canterlot_planV9.json`, and makes it the planner's blueprint:
- the mountain ends on the South city's walls from the amphitheater to the castle;
- the balcony is the hand-drawn W21 outline, scaled to the painting;
- the harbor's northern hub is round;
- the Lake Canal runs 7 m wide from the lake and widens to 10 m on the ring.

## Stage 4: the V10 blockout in the game (work in progress)

V10 (the approved layout) is built in the game as a blockout: terrain, stone, walls and water. **Status, known problems
and next steps: [NEXT_STEPS.md](NEXT_STEPS.md).** `canterlot_planV10_review.json` is V10 with only the essential notes
(the planner's current blueprint).

| Step | Script | What it does |
|---|---|---|
| 1 | `prepare_build.py` | Writes `canterlot_plan.json` from `canterlot_planV10.json`: the whole layout grown 1.45x about the plaza (about 72% of the designer's V4); river and bridge widths 1.2x, the sunken basins 1.2x deeper; the mountain's far marks drawn in. |
| 2 | `blockout.py pieces` | Writes `out/pieces.json`: the exact polygons of everything built of stone (the castle, the city's front edges, the basins, the amphitheater, the balcony, the harbor's outer hubs, river troughs over air) and the stairs. |
| 3 | `build_mountain.py <ground> [--write]` | The terrain: a tall fluted crag north-east of the city (summit ~1,860 m) on a broad base, a hydraulic erosion pass, the city's districts dead level, the shoulder under the city's front, the forecourt and the start of the road; the rock carved below every stone piece. Saves `out/terrain_h.npy` for step 5. |
| 4 | `check_terrain.py` | Spikes, teeth along banks, the districts' levels, the rock under the stone; `out/check_shade.png`. |
| 5 | `blockout.py meshes` | Writes `out/blockout.json` (the stone, walls, gates, towers, bridges, stairs, quays, water and falls). |
| 6 | `apply_wipe_half.gd`, then `-- --name mountain` | Bakes the Very Low terrain copy (restore `world/terrain/data_half` from ponyville-overhaul first). |
| 7 | `build_blockout.gd` | Makes `world/canterlot/platform.scn` (8 meshes, ~125k triangles); `world/canterlot/canterlot_ground.gd` puts it in the world. |

**The ground export for step 3** is a 1 m export of the site with no mountain on it, `-400..2700 x -4200..-800`. Point
the regions listed in `mountain_undo.json` back at their earlier overlays in `world/terrain/sculpt/index.json`, then
run `export_terrain.gd -- --out <dir> --bounds -400 2700 -4200 -800 1`. Put the index back afterwards (step 3's
`--write` rewrites it).

# Canterlot: where it stands and what's next

A work-in-progress handoff. The layout (V10) is settled; the 3D blockout in the game is a first pass with known
problems, listed below in rough priority order.

## Where it stands

- **Layout:** `canterlot_planV10_review.json` (open it in `../planner.html?town=canterlot`). In the game it is 1.45x
  that size (`prepare_build.py`). The castle district is a circle of radius about 80 m (~20,000 m²), with room
  for the castle, a barracks, a hedge maze and paths.
- **In the game:** run `view_site.cmd` to fly round it. The pipeline and the files are in the README's Stage 4.
  - The city's districts are dead level on the mountain. Its outer parts are white masonry: the castle's grounds, the
    front edges, the basins hung on tall walls with overflow chutes, the amphitheater, the viewing balcony over the
    Spillway Pool, and the Sky Harbor's outer hubs.
  - Walls, gates, towers, bridges, quays (not on Garden Brook, which is a natural brook), stairs (walked as smooth
    ramps) and water (rivers, pools, falls) are in.
  - The mountain is a tall crag behind the city, as in the target painting below, on a broad eroded base.
- **Performance:** about 125k triangles in 8 meshes; only the big stone, grass and roofs cast shadows.

## Target look for the mountain

The city clings to the side of one tall, steep, fluted rock crag that towers far above it (about 1,000 m). The crag
stands on a broad base that flares out into foothills, and waterfalls pour off the city. The reference image for this
is a separate painting from the user (a sunset view of Canterlot from below; ask for it).

## Next steps

1. **The road's beginning.**
   - Bug: the route in `build_mountain.py` ("the entrance road") turns toward the city instead of away from it. It
     doubles back in its first 60 m and then runs under the city's ground, so no road visibly leaves the forecourt.
     The fix is to flip `direction` so the road turns away from the city.
   - The road should leave the forecourt's outer edge as one ramp that narrows as it goes, then wrap round the whole
     mountain as it descends (a spiral, not a zig-zag down one face). Only the first part needs to look right for
     now.
2. **The forecourt.** It is big, flat and on a fill, but it reads as a tabletop on a ridge. Its uphill side should
   meet the crag's foot and slope up it as a gentle apron; the gully between them should be filled.
3. **The falls.** Twin Falls and Great Falls come down the crag's face but render as hairlines. Make the sheets 15–30
   m wide and bright, flaring at the foot, so they read from Ponyville. See `sheet()` in `blockout_meshes.py`.
4. **The city's base reads as white silos.** The plain masonry drums under the districts dominate distant views. Make
   them shorter with the rock higher beneath, or break them up with buttress ribs.
5. **The mountain's surface.**
   - The erosion (`erode()` in `build_mountain.py`) leaves fine stepped ripples rather than broad gullies.
     `check_terrain.py` flags them as "teeth". Run it coarser (an 8 m grid), or fewer droplets with a wider brush.
   - The crag's upper faces are big plain facets; they need vertical fluting.
   - A few needle-like spikes are left on the crag's steepest faces and by the docks.
6. **Smaller.**
   - Some basin piers are thin; make them at least a third of the basin's radius.
   - There are stepped banks along the Falls Lake's west shore.
   - A wall stub at the docks ends abruptly at the cliff edge.
   - The basins' overflow chutes are thin.
7. **Terrain texture on steep faces.** The terrain's paint stretches down near-vertical rock. A triplanar rock
   material in the terrain shader (`world/terrain/gaea_fragment.gdshaderinc`) would fix it, but that shader is shared
   with the rest of the world.

## Undoing it

- Point each region in `mountain_undo.json` back in `world/terrain/sculpt/index.json`,
  `world/biomes/authored/bundle.json` and `surface_index.json`.
- Restore `world/terrain/data_half` from ponyville-overhaul.
- Delete `world/canterlot/platform.scn`.

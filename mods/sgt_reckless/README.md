# Sgt. Reckless

A resident mod for Home: Equestria 0.3.3.2. Sgt. Reckless moves into Ponyville: a sturdy earth pony
mare with a golden blonde mane, white stockings and a blaze. On Earth she was the U.S. Marines'
pack horse in the Korean War; now she hauls loads for anypony, trots around town every morning and
eats anything she can get her hooves on.

## Install

Put `sgt_reckless.pck` in the game's `mods` folder (next to `bundled`, not inside it) and start the
game. A new world has her from the start. A world made before the mod gets her once, the first
time it loads; move or remove her in **Settings > World > Who lives where** like any other pony.

## What it does

- **Her look:** the game's pony body with her own markings: four stockings and a blaze, painted on
  the body's and head's UVs (`textures/*_marks.png`) and laid over her coat colour when she loads,
  so the coat colour is a single setting in `sgt_reckless.tres`. Amethyst Star's mane and tail, all
  one blonde. Her sun cutie mark on both flanks and on the map.
- **Her eyes:** a larger iris, a smaller pupil, a brighter iris shading mask with a thin dark rim
  (`textures/eye_tint_*.png`, import with mipmaps on) and a little self-glow, set on her own eye
  materials (`reckless_pony.gd`). Chosen with `tools/mods/sgt_reckless/eye_lab.tscn`.
- **Her persona:** `sgt_reckless.md`, listed under **Settings > Prompts > Personas**.
- **Meeting her:** the game tells every pony at a first meeting that no pony has ever seen a
  creature like human Anon. Reckless served with the Marines, so `ext/player_bonds.gd` gives her
  alone a first meeting where she knows a human on sight. What she knows of Anon himself (a
  stranger, his name only once he gives it) is unchanged.

## Building

The tools are in `tools/mods/sgt_reckless/`:

- `probe.gd` dumps the body and head geometry the painter needs.
- `paint_coat.py <probe dir>` paints the marking layers.
- `cut_mark.py` lifts the cutie mark and map icon off a clean picture of it (`mark_source.png`,
  not included). Import both mark PNGs with mipmaps on (their `.import` files are not in git): the
  game's own marks have them, and without them the flank patch drew a pale rim around the mark.
- `build_hair.gd` grafts a mane onto Amethyst Star's hair rig (`hair/reckless_amethyst.scn`).
- `portrait.tscn` takes pictures of her for review.
- `eye_masks.py` makes the brighter iris masks; `eye_lab.tscn` renders iris/pupil/colour grids.
- `test_bonds.gd` prints her first-meeting line next to another pony's.

Then pack with `tools/modding/build_mod.gd -- sgt_reckless`.

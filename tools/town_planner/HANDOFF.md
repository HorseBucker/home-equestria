# Ponyville overhaul: hand-over notes (2026-11-16, evening)

For whoever continues this work (written for Claude Opus 5.5 taking over from Fable 5.2). Read this first, then
`tools/town_planner/README.md` (how the planner and the build work) and the memory file `ponyville-overhaul.md`.

## Standing rules (from the user; do not relax them)

- The user contributes only under the pseudonym **HorseBucker**. Never put a real name, email or personal detail
  in commits, files or requests to outside services.
- **Commit or push only when he asks.** The last commit is `d403b59` (plan V8). Everything since (plans V9 to V14,
  rounds three to six, all game-code work below) is **uncommitted** on branch `ponyville-overhaul`. Ask before
  committing; never push unasked. Leave `.uid` files, `.import` changes, `project.godot` and his other untracked
  folders (`mods/`, `tools/mods/`, `world/audio/ponese/...`, Trixie accessories) out of overhaul commits.
- Do not add railway track to the map. Plan lines drawn with the railway tool and named `bunting` are bunting.
  **He wants the bunting kept.** He deletes those lines in the planner only because they looked like track; the
  planner now draws them as coloured pennants, and the fix scripts restore them from V8 if a plan lacks them.
- He likes Opus agents used for separable work, but four in parallel exhausted the 5-hour limit three times in a
  row within minutes. Run **one or two at a time**, brief them to be frugal, and resume a stopped agent with
  SendMessage instead of starting a new one.

## What he cares about (learned over six rounds)

- Art direction of the show: no visible cobblestone foundations, mounds or ramps under buildings (seat the
  building lower and let `HouseInterior.outside()` lift the door spot onto the ground); nothing standing in a
  street (dressing, flowerbeds, mailboxes, lamps); streets should feel full of houses.
- NPC function comes first: every change must keep ponies able to path to doors and over bridges. Re-run the
  pathing lab after any build.
- Real homes should be designs g, h, f or a; b and c only have a bed inside. Popular ponies get bigger houses.
- He edits the latest built plan in the planner and saves it under a new version number. The planner edits a
  house's **name**, never its `residents`: always derive residents from names (`finish_homes.py` does this).
- He tests in VR and on desktop, reports with screenshots and map coordinates (x east, z south).

## The plan chain (never hand-edit a generated plan)

```
V7 (his) -> playtest_fixes.py  -> V8
V8 -> his edit -> V9  -> playtest_fixes2.py -> V10
V10 -> his edit -> V11 -> redesign_homes.py  -> V12 (proposal)
V12 -> his edit -> V13 -> finish_homes.py    -> V14   <- what is built now
```

For his next edit: he will save V15 from V14 in the planner. Then either build V15 directly (after
`finish_homes.py`-style checks: residents from names, bunting restored, overlaps), or write a small new script
for that round's changes that takes V15 and writes V16. Commands are in the README. To build:

```
python tools/town_planner/elevation.py tools/town_planner/<plan>.json
python tools/town_planner/build/build_all.py . tools/town_planner/<plan>.json [--from scenery|props|...]
```

A full build takes about 8 minutes. `--from props` is enough for prop-only changes (plan_props.py),
`--from scenery` when scenery seats or landmarks change; ground or paint changes need the full build.

## How to check work

- Parse check: `C:/Tools/Godot/godot.exe --headless --xr-mode off --path . --check-only --script res://<file>.gd`
- Pictures in the real game: `tools/town_planner/build/qc/town_lab.gd` through the game's `--lab` hook, with
  `APPDATA` set to a scratch folder and `--lab-views name,name` to pick views (`--lab-winter` for winter). Add a
  view to its `VIEWS` list for each thing changed, make a contact sheet with PIL, and look at it critically.
- Pathing: `tools/town_planner/build/qc/nav_lab.gd` (all bridges both ways, the last 6 m to every walk-in door,
  22 long trips). Last result on V14: 13/13 bridges, 103/105 doors (the Cloudominium is in the sky, Zecora's hut
  is outside the area), 22/22 trips. Flags: `--nav-skip-bridges`, `--nav-skip-doors`, `--nav-doors a,b`.
- Probes (headless): `probe_models.gd` (a scenery node's box, extras, collisions), `probe_scene.gd` (any building
  scene), `probe_low.gd` (where a model's steps are), `probe_door*.gd`, `probe_bg_door.gd`.
- Shell gotchas: Bash heredocs that contain apostrophes fail in this harness: write patch scripts with the
  Write tool and run them. Foreground `sleep` is blocked. Each lab run takes 3 to 15 minutes.

## State of the work at hand-over

Done, built into the game (plan V14) and checked in game unless noted:

- Rounds 3 and 4: Town Hall flat with a grass ring and a walk to its steps; library at (-15.5, -267) with a narrow
  path from its ramp; station path and bench; barn, stage and boutique seated into the ground; lamps spread
  over the square; well at (74, -228); footbridge paths; boutique doorstep flicker and interior; Cloudominium
  door faces the town; no apples on bare trees; brook sound without bubbling; still water in the fountain.
- Round 5: house redesign (V12 to V14); Cloudchaser, Thunderlane, Sunshower Raindrops and White Lightning live in
  Ponyville (with a one-time move for existing worlds); Linky renamed; Amethyst Star chatty (prompt only, not
  tested in talk); fountain on the ground and never frozen; brook capped near the water (not checked by ear);
  meadow flowers and crop rows gone in winter; streets show through snow; background house doors dressed like
  real ones (fixes design h).
- Round 6: mailboxes off the streets (63 of 71 moved); planner draws bunting as pennants.

In progress when Fable's access ended (Opus agents; their partial edits are in the working tree, unreviewed):

1. **School, clubhouse, Carrot Top, awareness**: DONE (agent D, 2026-11-17), parse-checked and seen in game.
   New `world/life/day/tables/routines.json` (fixed daily routines, merged by `day_planner.gd`), handlers
   `actions/school.gd`, `actions/crusade.gd`, `actions/tend_fields.gd`, helper `world/life/day/gather_points.gd`;
   edits in `day_planner.gd` (weekdays: day 0 is a Sunday, school Monday to Friday except Hearth's Warming;
   conditions `filly`, `school_day`), `day_runner.gd`, `kit_spots.gd` (`of_kind`), `director_prompts.gd` (the
   weekday in the time line). Labs `qc/lab_agent_d*.gd`. Seen in game: Cheerilee teaching in the yard; the foals
   lying in rows facing her once loaded (4 of 9 were loaded in the last lab, closest pair 1.44 m: the lab's
   pictures came out behind the pause menu, so the class has not been seen in a picture); the Crusaders meeting
   at the clubhouse and running to the windmill together; Carrot Top watering up to 9 crop rows. Not seen:
   Cheerilee's pacing, a pony arriving mid-class; Carrot Top's footing was tightened after a picture showed her
   partly on a row, not re-photographed. Before this the game had no weekdays, no school, no Crusader meet-up,
   and nopony tended the farm's crop rows; fishing and fountain drinking were already reported to the dialogue.
2. **Fountain drinking pose by pony size** (agent was testing). `world/life/day/actions/drink_at_fountain.gd`,
   lab `qc/lab_agent_f.gd`. Wanted: at canon and JTRHNBR heights, forelegs up on the rim and head down to the
   water; taller presets walk closer and lean down; eyes closed while drinking; always restore pose, eyes and
   navigation on interruption. The rim top is about 0.77 m above the ground since the fountain was re-seated.
3. **Cherry Berry flies the balloon**: a first version is DONE and was seen working in game once (walk over,
   check, board, take off, a loop within 380 m of the Town Hall at about 32 m, land exactly on the pad, climb
   out; the player rode along as her passenger). Files: new `world/vehicles/balloon/pony_pilot.gd`,
   `world/life/day/actions/fly_balloon.gd`, `world/life/day/tables/balloon.json`; edits in
   `world/vehicles/balloon/balloon.gd`, `world/game_saves.gd`, `world/life/night_rest.gd`,
   `world/ai/pony_awareness.gd`, `cherry_berry.md`; lab `qc/lab_agent_e.gd`. Still to test in game: talking to
   her while she is aloft, loading a save made mid-flight, bad weather or her turn-home hour bringing her back,
   the empty-balloon fallback, how often the step comes up on real days; three small fixes after the lab run
   are parse-checked only. The new prompt strings are not in `world/ai/prompts/catalog.json` until
   `tools/ai/build_prompt_catalog.py` is run. Decisions made for him to confirm: she always pilots (his rope
   pulls do nothing while she flies), a mid-flight save reloads with the balloon on its pad, she only flies it
   from its own pad, and only in clear, cloudy or misty weather.

4. **Balloon rides on request (2026-11-17)**: DONE. modChad's Balloon Boarding 1.0.0 folded into
   `balloon.gd` (credited): a pony set down in the basket stays aboard as a passenger (waits up to 60 s for the
   player, hops out when he walks off), a follower stuck near the ramp is helped up, and a pony who agreed in
   conversation to go to the balloon is invited aboard once he is in; `placement_recovery.gd` no longer moves a
   pony let go inside the basket. Cherry Berry gives rides when asked through the existing `[use: balloon_ride]`
   action (`mechanics.gd` offers it, with the refusal reason when she can't: weather, dark, bedtime, balloon
   away or in use); `fly_balloon.gd` `request_ride` injects the ride step; `pony_pilot.gd` waits up to 90 s for
   him at the helm. Seen in game: carried-in pony stays, ride end to end, refusals. Not seen: the conversation
   path with a live AI, talking to her aloft, the stuck-at-ramp rule. Lab `qc/lab_agent_e2.gd` (it resets the
   pause menu's idle timer: an unfocused game window pauses and pictures come out behind the menu).
5. **Crusaders anywhere, sprinting, regrouping after a chat (2026-11-17)**: done by hand (Fable). `routines.json`
   lists 19 Ponyville places (one picked per day; one not loaded is passed over for the next: `crusade.gd`
   `_destination`, the planner passes `step.places`); `pony_navigator.gd` has `sprint` (the pace from the gallop
   band; crusade.gd sets it while travelling and clears it on arrival, stop and release); one the player talks to
   is marked away (`_meet.away`) and the others hold for up to `AWAY_SECONDS` (180 real seconds: game minutes pass about 40 times faster) at the
   clubhouse, on the way (the leader stops) or at the place; after the chat the runner restarts her step and she
   sprints to the leader's flank. Lab `qc/lab_cmc.gd` (a chat as the director holds one: player beside her and
   `characters[id].chat_last` kept fresh). Seen: gallop speeds 2.0-2.8 m/s for fillies (their gallop band),
   the new place list in use.
6. **Background G and E doors see-through (2026-11-17)**: `make_background_houses.gd` puts a dark board just
   behind every background door (`_back_door`); regenerated.
7. **Fountain drinking pose (2026-11-17)**: the Opus agent built `fountain_drink_pose.gd` and
   `fountain_drinker.gd` (a SkeletonModifier3D pose: lean for tall ponies, forehooves on the rim for short ones,
   eyes shut, everything restored on interruption) but every size was refused. Fable set the sip point just
   inside the rim (`SIP_R` 2.54), `MAX_PITCH` 55 degrees and looser fit tolerances in `fountain_drinker.gd`
   `choose()`: now the 1.35, 1.7 and 2.3 sizes lean over and drink at the water (eyes shut); the canon size rears
   with forehooves on the rim but its muzzle stops at the rim's edge (its neck is too short for a 0.77 m rim);
   foals are not offered the step. Lab `qc/lab_agent_f.gd`.
8. **In-game map picture (2026-11-17)**: `qc/capture_map.gd` (straight-down orthographic shots in the game,
   256 m tiles, HUD hidden, the player kept out of the Everfree's fog) and `build/make_map_tiles.py` (crops,
   grades, colour-matches to the old imagery, writes `world/ui/aerial_map/town/*`, blends into the 1 m and 4 m
   tiles and the overview; manifest updated). The Everfree corner south-east of town (x 0..512, z 0..256) keeps
   the old picture. To redo after a rebuild: restore `world/ui/aerial_map` from git first, run both again.

9. **Performance for weaker PCs (2026-11-17)**: measured with `qc/perf_lab.gd` (fixed views, noon, frame time,
   draws, triangles, memory; `--perf-tag`; a fresh APPDATA with `home-equestria-public/settings.cfg` holding
   `[video] quality="Very Low"` measures that preset), `qc/perf_variant.py` (vacant homes swapped to background) and
   `qc/perf_trim.py` (town trimmed to N houses). Done: background houses get mesh LODs (`make_background_houses.gd`:
   `st.index()` + `generate_lods`; they only show below High, whose `mesh_lod_threshold` is 1.0); the flower meadow
   batches its clumps on 72 m squares and its far dots in one batch per flower with a per-pixel distance fade
   (`kit_dressing.gd`), and is hidden on Very Low (`quality.gd` key `flower_meadow`). Density plans:
   `make_density_plans.py` wrote `ponyville_planV14_{minimum,low,medium,high}.json` (75, 130, 190, 260 houses;
   lived-in homes kept, the rest background; `plan.density.vacant_target` 8, 16, 32, 59) and the planner shows
   the vacant count against the target under the house counts. V15 (`fill_vacant_homes.py` on the V14 density plans): each plan's
   vacant real homes filled to its target (Minimum one of each design; Low and Medium mostly g, h, f, a), spread
   through town, front doors on streets, never a house the bunting is tied to; `make_density_plans.py` keeps the
   two bunting houses and one spare house of every design at every setting. Built (2026-11-17, README "Step 8"): Settings > Graphics > Town density
   loads `town_<setting>.tscn` (`build/build_density.py`; `world/towns/ponyville/town_density.gd`) with its own
   gardens; the player's home is kept at every setting (`user://town_homes.json`, put back where a setting lacks it).
   Checked with `qc/lab_density.gd` and `perf_lab.gd` at every setting. Not done: the in-game map's aerial picture
   shows the full town at every setting; flowerbeds by doors (outdoor_props.scn) are the full town's.

To finish these: review the diffs of the files above (`git diff -- world/life world/ai`), parse-check, run each
agent lab, look at the pictures, then run `town_lab.gd` and `nav_lab.gd` once over everything. If an agent's
work is half done and unclear, it is safer to finish it by hand from its brief than to start again.

Other open items:

- VR has not been checked for any of this (frame rate in the flower meadow is the heaviest spot).
- Not verified by ear: brook level from the bank and on bridges, fountain sound, Amethyst Star's talk.
- The plan's real railway is still not laid as track in the game; the in-game map's aerial picture is old.
- Missing models he asked about earlier: swing, flagpole, horseshoe pitch at the school.
- `README.md` has a section per round; add one for each new round (what changed in which build step and why).

## Sharing the overhaul with other players

The game's mod loader (`world/modding/mod_loader.gd`) can replace any game file from a `.pck`, and the build
tools can make patch packs (`tools/build/release_patch.py`, `HomeEquestria-update-<version>.pck`), so a
drop-in pack is possible. But this overhaul replaces terrain data, the town scene, baked scenery, paint and
about 60 game scripts: a pack of it only fits the exact game version it was made from (0.3.1-maredev) and
will break or be skipped when the game updates. Best route: offer it to the game's developer as a pull request
from the `ponyville-overhaul` branch so it ships in the game; until then, share a version-locked patch pack
for testers, clearly labelled with the game version, and tell them to start a new world.

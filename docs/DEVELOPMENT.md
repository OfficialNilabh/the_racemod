# Building the race mod

For players: see the [front page](../README.md). This is how the mod is made.

A racing overhaul for The Zone FPV that is active on one custom map only: `the_racemod`.
It replaces no game file. A loader autoload mounts one pack with new files under `res://racemod`, and the mod adds
its nodes to the running level. Timing, laps, sounds and the OSD are the game's own TrackHandler.

## What is in it

| Part | Where |
|---|---|
| Mod scripts (GDScript) | `godot/racemod/*.gd`, `*.gdshader` |
| 543 gates, flags, cones and building parts (made in Blender; the model sources are not in this repo) | `godot/racemod/gates/` + `catalog.json`, icons in `godot/racemod/icons/` |
| Map: Kowloon Tsai Park since 2026-12-25 (`map/` holds the old, self-built one) | `map_kowloon/` -> `dist/custom_maps/the_racemod/` (GLB, occluder, `racemod_zones.json`, `manifest.json`) |
| Zip for other players | `tools/make_zip.py` -> `dist/The_Zone_Race_Mod.zip`. In the zip the map is `custom_maps/the_racemod-1071/the_racemod-1071.glb` (`MAP_ID`), the place the game downloads it to: same name and size = "Play" in the online list. After a new upload the zips have to be made again |
| Small update for players who have the mod | `tools/build_update.py` -> `dist/mods/thezone_racemod_update.pck`: every file that changed since the released big pack (`tools/base_files.json` lists that one). `tools/make_zip.py --update` -> `dist/The_Zone_Race_Mod_Update.zip`, a few hundred KB |
| Test of the zip | `tools/install_test.py`: unpacks it into a mock Steam library (links to the game, empty user data) and plays it; `--updated` puts the update zip over the zip of the first release |
| Map upload | `test/upload_map.gd` (the game's own upload page; only on the owner's word). Uploaded 2026-12-26 as `the_racemod-1071`; an upload makes a new map id, then `MAP_ID` in `godot/racemod/online.gd` has to follow |
| Online leaderboards | `godot/racemod/online.gd`: every built-in track is also a race of the uploaded map on the game's server, found by its name; Ranked runs are posted the way the game posts its own, nothing else is. `ZR_NO_ONLINE=1` switches it off (test runs set it). Check: `test/probe_online.gd` |
| Guides | `docs/Install_Guide.pdf`, `docs/Track_Builder_Guide.pdf` |
| Built pack and loader | `dist/mods/thezone_racemod.pck` (940 MB, not in the repo), `dist/mods/zracemod_boot.gd` |
| Exported tracks for the game without the mod | `vanilla/zone_races.gd` (starter), `vanilla/races/` (the RaceGOW 6 tracks), `tools/make_zip.py --vanilla` -> `dist/The_Zone_RaceGOW_6_Races.zip` |
| Pictures of the front page | `docs/img/`: `tools/page_art.py` (banner, strip, pieces), `test/shots_page.gd` (screenshots) |
| Tools | `tools/` |
| In-game test scripts and screenshots | `test/probe_racemod.gd`, `test/probe_esc.gd`, `test/shots/` |

## Install / remove

```
powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Action install     (game closed)
powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Action uninstall
powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Action status
```

Install copies the pack and loader into `<game>\mods`, the map into `<game>\custom_maps\the_racemod`, and adds one
line to `<game>\override.cfg` (`ZRaceMod="*res://mods/zracemod_boot.gd"` under `[autoload]`; the file as it was is
kept as `override.cfg.before_racemod`). An empty file `<game>\mods\RACEMOD_DISABLED` switches the mod off.
The player's tracks are in `%APPDATA%\Godot\app_userdata\The Zone\racemod\My Tracks\`, everything else (times, ghosts, settings, drafts) next to it
in the hidden folder `data` (`Game.tidy_user_folder()` moves the files of earlier versions there).

## Rebuild

- Scripts and tracks: edit `godot/racemod`, raise `VERSION` in `main.gd`, then `bash tools/go.sh`. It leaves the big pack of the release alone and builds
  the small `thezone_racemod_update.pck` with everything that changed since; the loader mounts it first, so its files win. For a release: `tools/make_zip.py`
  and `tools/make_zip.py --update`.
- Many new gates or textures: `bash tools/go.sh full` builds the big pack anew and makes it the base of the next updates. Everybody downloads 1 GB again.
  (`work/pack.sh` writes the big pack too: follow it with `tools/build_update.py --base` for a new release, or put the released pack back.)
- Gates: `export_gates.py` (Blender) -> `render_icons.py` (Blender) -> `build_catalog.py` -> `gate_gutter.py --write` (room between the pieces of a
  texture sheet) -> `bash work/pack.sh` (`stale_scenes.py`, Godot 4.7.2 editor `--headless --path godot --import`, `relink_scenes.py`,
  `gate_mips.py`, `build_pck.py`).
  - Godot imports a glTF again only when the `.gltf` changes, NOT its `.bin`: `stale_scenes.py` drops the old imports, `build_pck.py` refuses old ones,
    `gate_same.py <backup>` compares every gate's colours with a backup.
  - `gate_mips.py` makes the smaller sizes of the sheets piece by piece and packs the colour blocks on visible edges again. Without it a thin light line
    shows in the headers from about 5 m away (owner, 2026-12-25).
- `tools/tower_cloth.py` puts the cloth of a full gate under the raised gates (tower gates and their modules); `tools/smooth_pipes.py` shades the pipes of
  the RaceGOW frames round (up to 50 degrees; the dent where two pipes meet stays an edge). Both change the `.gltf`/`.bin` in place and may run again;
  then `bash work/pack.sh`. `render_icons.py --game ID ...` draws the tile of a piece from that file.
- Boards with the best times: `drone-gates/build/gk_board.py` + `board_prints.py` (Blender, bakes LB1 = banner of the big field, LB2 = board of a court)
  -> `godot/racemod/board/` -> `bash work/pack.sh`. `board.gd` prints the list in the game (`board_print.gdshader`) and drives the lamp clock (`board_led.gdshader`).
  One stands on every court all the time (17): the one in use shows the track in use, the others the shipped track last picked there. Places:
  `racemod_zones.json` "board" (from `map_kowloon/zones.py`; `LIFT` = raised over a fence). Their boxes are solid, also for the menu camera.
  Checks: `test/probe_boards.gd` (feet on the ground, distance of every line and piece to every board, pictures), `test/probe_evening.gd` (test flights,
  practice, categories, wheel), cost: `test/probe_perf.gd --set boards=1` (under 0.4 ms on the weak chip).
- Map and places of the tracks: see "The map" below.
- Compile check without the game: copy `godot/racemod/*.gd` into `test/checkproj/racemod` and run the Godot
  console exe with `--headless --path test/checkproj --check-only --script res://racemod/<file>.gd`.
- In-game check: `tools\run_game_script.ps1 -Script test\probe_racemod.gd -Graphics -QuitAfter 0` (Steam running,
  game closed). It adds a temporary autoload, runs the real game, and restores `override.cfg`.

## The map (2026-12-25)

`the_racemod` is the park of `drone-gates/sports_map/hillpark` (game map `kowloon_tsai_park`), turned by 35 degrees, with the court nets
taken out where tracks stand (the beach volleyball court keeps its nets; every track fits at full size on 17 courts). Map data
(c) OpenStreetMap contributors: named in the GLB, in `racemod_zones.json` and in the zip's text; name it wherever the map is published.

The basketball hoops: `hoop/build.py` (Blender: model and bake) -> `hoop/put.py` puts them into the finished map; run it last, after `cells.py`.

Order, all in `map_kowloon/` with `.venv/Scripts/python.exe` (`PYTHONIOENCODING=utf8`):
1. `make_map.py` map without nets -> `out/the_racemod/`; `cells.py` cuts it into smaller pieces (same triangles, 583 -> 1453 pieces, so what is
   behind the camera is not drawn; the uncut file stays as `out/the_racemod_uncut.glb`); copy the GLB to `dist/custom_maps/the_racemod/`; `wide.py`, `areas.py` free space over every court; `nav.py` room for the menu camera -> `godot/racemod/map/nav.bin`
2. `place.py` / `assign.py` which track stands on which court, and where -> `placements.json` (`FIX` = chosen by hand)
3. `zones.py` courts, grids, cameras, scoreboards (`PALE`: courts with a light floor, where the racing line keeps its colours and gets a dark outline) -> `racemod_zones.json`; copy it to `dist/custom_maps/the_racemod/` and as `zones.json` to `godot/racemod/map/`
4. `place_tracks.py --write` moves the tracks there. It reads the tracks of the old map from `backups/2026-12-25_before_hillside/builtin_tracks`:
   `make_tracks.py` / `add_tracks.py` still write old-map coordinates, so run it after them (new tracks have to be put into that folder first)
5. `tools/go.sh` compile check, pack, install. `tools/offline.sh camera_test.gd`, `orbit_test.gd` and `hasty_test.gd` (turning in mid-flight): menu camera without the game

`racemod_zones.json` version 2: a place has the turn of its court (`yaw`), its half sizes (`half`), a roof (`ceiling`) and a floor (`ground_y`).
Checks in the game: `tools/qa_line_run.py --script test/probe_newmap.gd --mode views` (camera flight and picture of every track),
`tools/qa_chain.sh <run>` (racing lines), `tools/qa_line_versus.py <old run> <new run>`, `--script test/probe_editor_map.gd --mode editor` (builder on every court).
The map of 2026-12-15 and its tracks: `backups/2026-12-25_before_hillside/`.

The menu camera (`camera_nav.gd`, `overview.gd`) looks for a free place that shows the whole track, flies there round everything solid, and is
held off by walls, masts and trees while the player turns it.

## 1 lap, 3 laps, and the replay (Ver 1.0.2, 2026-12-30)

- A track raced over another number of laps than its own is a race of its own for times and ghost: `<id>~1lap`, `<id>~3laps`, after `~mirror` where both
  apply (`tracks.gd`: `lap_free`, `base_id`, `laps_now`, `raced`, `race_of`). The pref `race_laps` holds the switch (0 = as the track has it).
  On the game's server the plain id is the race with the track's name; another number of laps is "<name> (1 lap)" (2026-12-31: all 67 tracks
  that aren't one lap long anyway, race ids 104-170). `online.gd` finds them by name, laps and gates. A race is hidden on the server while its author time is 0;
  its owner still gets it in the list, so of two races with one name the one on show counts (RaceGOW 5 Track 4 and 5: 171, 172; the old 95, 96 are hidden).
- `laps.gd` keeps what was flown for as long as the game's recording reaches back: `loads` (a race stood ready from .. to, with a copy of an own track)
  and `runs` (every start, its passes, how it ended, the best time then), on the wall clock the game stamps on its samples. Nothing is written to disk.
- `replay.gd` shows it again while the game's replay is open: gates of its own (`checkpoint.gd` `lights_only`; the live ones are held dark), flags
  (`flags.gd` `replay_dark`, from the path that was flown), line, ghost, sounds, and the times (`race_osd.gd`, also laid into the frames of an exported
  video; the gate sounds are mixed into its sound file). A saved `.zonereplay` gets the races appended after the game's data, which the game ignores.
- The racing quad: `tracks.gd` `RACE_SPECS` goes over the weight and thrust of the 5 inch racer on every shipped track. `layout_hash` leaves it out, so
  times and ghosts stay when it changes (`test/probe_racequad.gd`).
- The racing line's look is `guide.gdshader` alone. Leave `guide.gd` as it is for that: `map/lines.bin` only counts for the `guide.gd` it was made with.
- Checks: `test/checkproj/tests/replay_logic.gd` (no game needed), `tools/clean_run.py --run replay --mode replay --script test/probe_replay.gd` (hundreds of
  moments against what the race showed, a replay file, a video), `--run laps1 --mode laps1 --script test/probe_lapswitch.gd` (every track over every number of laps).

## Speed

- **Ready-made racing lines**: `godot/racemod/map/lines.bin` holds the line of every built-in track (its head carries the md5 of `guide.gd`).
  After ANY change to `guide.gd`, a track, a gate or the ground, bake it again, or every click on a track costs up to half a second:
  `bash tools/go.sh`, then `tools/qa_line_run.py --run lines --mode lines --script test/bake_lines.gd`, then `bash tools/go.sh`.
- **Weak computers** (`map_load.gd`, only for the race map): takes the top steps off the textures by the game's texture quality (High is untouched)
  and builds distance models while the map loads (about 0.3 s). `main.gd` `DETAIL_PX` says how many pixels they may be off (High 1.0: not visible).
  Godot copies a GLTFDocumentExtension for every import, so values set on it are lost: use static ones.
- Nothing that hangs on a whole track may run every frame (`flags.gd`, `hud.gd`, `main.gd` compare a stamp first); the ghost drone is built before the race.

Measuring (all without a window on the screens):

| Script | What |
|---|---|
| `test/probe_transition.gd` (`qa_line_run.py --mode trans`), `work/trans_sum.py` | click, delay, flight time and slowest picture per track step |
| `test/probe_block.gd` | what a click on a track costs, part by part |
| `test/probe_perf.gd`, `work/perf_sum.py` | a race: pictures per second, script time, gates, laps, finish (`--set finish=1`) |
| `test/probe_weight.gd`, `work/weight_sum.py`, `work/lod_diff.py` | what each part of the map costs; pictures with and without distance models (`--set shots=1`) |
| `test/probe_mem.gd`, `test/probe_start.gd` | graphics memory; start of the map |
| `tools/clean_run.py` | the same in a clean copy of the game (`work/clean`: only this mod or none, own user data, `--glb FILE` for another map file) |

`--gpu-index 2 --cores 4` (in the scripts: `--gpu 2 --cores 4`) runs the game on the processor's small built-in graphics with four threads: the stand-in
for a weak computer. Index 0 and 1 are both the big card. `work/clean` holds junctions to the real game (`maps2`, `library`): remove those with
rmdir before deleting the folder.

## How it hooks into the game

- `main.gd` waits for `/root/IngameMain` on the map `the_racemod`, then:
  - registers `zr_cp` in `TrackHandler.GateTypes` (a light trigger, `checkpoint.gd`) and swaps `TrackHandler.api`
    for a local object, so finished runs are stored on this PC and nothing is posted to the game's server;
  - adds `ZRCourse` to the map (gate models with colliders, start pad, path cones, and the racing line, which shows only in a race and in the editor);
  - adds the level view, the Racing page and the editor to the pause menu. The game's own Racing page stays as
    the nav target but is made invisible.
- A race is `TrackHandler.load_dynamic_track()` with checkpoints built from the track; the gate models are not
  rebuilt on a reset.
- Zones (bounds, grid, camera, spawn, cut-away prefix, lights) come from `racemod_zones.json` next to the map.

## Who may do what (owner, 2026-12-25)

- **Ranked** (built-in tracks only): the track's drone is locked and times go to the board. **Practice**: any drone, no times, on every track; it comes
  before the drone lock. Own and edited tracks are always practice (`tracks.gd`: `ranked`, `race_locked`).
- Shipped are the owner's Mambo tracks and the tracks of real events, 70 in all; `tools/track_index.py` keeps their order in `index.json`.
- Tracks for everyone come only from the pack (owner: `tools/add_mambo_track.py`). A share code only adds a track to the receiver's own list.
- "Fly from here" in the builder: B (or the button on the Racing page) leads back to the builder, same view and selection. The drone chosen in the
  builder is always the one flown.
- A selected gate, stack or tower gate has a blue arrow that points up: dragging it sets the height (steps of 25 cm and whole gates, Ctrl = free).
  A raised gate keeps at least 65 cm under it (`LIFT_LEAST`). Only the gate itself can be raced: the room under a raised gate is no opening. Test: `test/probe_lift.gd`.
- Frames of pipes (RaceGOW lattices, MCK cubes) work like gates: every square with pipes on three sides or more is an opening (`editor.gd` `_frame_faces()`).
  A selected frame shows arrows that add the next pipe or cube on that side and a plus on every opening that is not in the race yet; raced openings have
  the pink outline and their number, and the order list names them by place ("Level 1, flown north"). Taking a pipe out keeps the passes of the squares
  that still stand. Tests: `test/probe_kit.gd`, `test/probe_frames.gd`.
- Own categories in the track list are stored per player with the settings.
- There is no AI pilot in the mod. Some tests look for one in `test/ai/`; it is not in this repo.

## One export for the game with and without the mod

An exported file is the mod's track file plus the four fields of the game's own races: `map_id`, `vehicle_id`, `author_time_ms` and
`data {version, spawn_point, gates [{type, transform}]}`. `name` and `laps` mean the same in both. The game reads its fields and leaves the rest;
the mod reads the rest and drops those (`tracks.gd` `GAME_KEYS`), so files also open in older versions of the mod.
`course.gd` `game_fields()` picks the game's gates: `gp_gate` (stands on the ground, at the scale that makes it as high as ours) for an upright 5 inch
opening on the ground or on another such gate, `custom_gate` (the floating frame) for everything else, at the same place and size.

The game itself has no way to load a race from a file, it takes races only from its server. `vanilla/zone_races.gd` adds the files in `mods/races` to
the game's own Racing page and keeps the player's own times on this PC. The body the server takes for a new race is the same record.

Checks: `test/probe_export.gd` (every built-in track out and back in), `test/probe_vanilla.gd` in a game without the mod (`tools/clean_run.py --no-mod
--races FOLDER`): `--mode vanilla` through the menu, `--mode sweep` every file one lap.

## Track file

`user://racemod/My Tracks/<name>.json`, read again whenever the folder changes: `zone`, `laps`, `spawn {pos, yaw, auto}`, `items [{gate, pos, yaw, on}]`,
`route [{item, opening, flip}]`. World coordinates in metres, yaw in degrees. Next to them `map_id`, `vehicle_id`, `data {spawn_point, gates}`: the
same track as a race of the game itself. A file is always the player's own: ids that belong to shipped tracks get a new one (`Tracks._own_id`), and
only tracks from the pack have a leaderboard (`Tracks.ranked`). Test: `tools/clean_run.py --mode share --script test/probe_share.gd`.

## Built-in tracks (real layouts, 2025 and 2026 only)

`research/tracks/<slug>/` holds each organiser's sheet and a `layout.json`; `INDEX.md` there lists sources,
how positions were obtained and what could not be found. `tools/track_table.json` says where each goes;
`python tools/make_tracks.py` writes `godot/racemod/tracks/*.json` + `index.json`.
One gate model per track: MultiGP 7 x 6 ft gate (C02, stack module C02S under raised or double gates) with the kit's
flag and hurdle; 30 in pop-up (A01b) for the Drones in School tracks.

RaceGOW (PVC lattices): the flight order exists only as an animated diagram. Pipeline per track:
1. read the pipes off the still picture into `layout.json` -> `structure_pipes` (lattice nodes `abc-def`);
2. `python tools/rg_calib.py <slug>` fits the diagram's camera to them (overlay `work/racegow/<slug>_fit.png`;
   a loss under about 2 px means the reading is consistent with the picture);
3. `python tools/rg_planes.py <slug>` matches every highlighted plane to a lattice rectangle and takes the direction
   from the arrow's motion (check sheet `work/racegow/<slug>_planes.jpg`);
4. `blender -b --factory-startup --python tools/rg_build_asset.py -- <ID> <pipes.json> work/racegow/asset <icon>`
   builds the structure, `python tools/rg_catalog.py ...` adds it to the gate set (run again after
   `build_catalog.py`), then editor import -> `relink_scenes.py` -> `make_tracks.py` -> `build_pck.py`.
5. RaceGOW 5 Track 4 and 5: last, `python tools/rg_official_order.py`. Their order was read again frame by frame on 2026-12-29 (`tools/rg_official_paths.json`:
   the organiser's flight path in space, solved from the diagram and compared with the organiser's own flights); steps 1 to 3 had two passes of each wrong
   or undecided. The tool writes the route and lays that path as the racing line. `--check` only compares. Run it again after anything that writes
   these two files anew.
Route entries of these tracks carry their own `plane` (in the structure's space) and `either` where the diagram
does not show the direction clearly. A plane may have `also` (more faces of the same pass, for the L and V shaped ones: any of them counts)
and `line` (where the racing line crosses it, when that is not the middle).
Does the race count every pass? `tools/clean_run.py --run passes --mode passes --script test/probe_passes.gd` carries the drone along the line of every
built-in track and compares (`--set ids=racegow`, `--set mirror=1`).

## Known gaps of this draft

- Leader boards are local (this PC only): on the Racing page and on the modelled board next to the course.
- Flags, cones and poles are markers; only gates, hurdles and RaceGOW planes are timed.
- Flight ORDER of the MultiGP / CDRA tracks was read from official renders (the sheets print stake positions
  only); loops and double passes are uncertain, see each `layout.json` -> `gaps`.
- MultiGP Championship 2025 has no printed scale (assumed from gate width).
- Dive gates are raised upright gates of the same type (one gate type per track, no horizontal gate).
- RaceGOW: season 5 tracks 3, 5, 6, 7, 8 only. Planes were matched automatically; some fly-around planes are
  L-shaped in the diagram and are stored as their main rectangle; 3 to 11 planes per track count in either
  direction. Pipe gauge (1/2 in) is an estimate. Tracks 1, 2, 4 (download blocked) and all of season 6
  (photos and videos only) are missing.
- Gate textures are at half the baked size (1K / 512) to keep the pack near 300 MB.
- Tested by script in the real game (map load, menu, drawer, export / import, drone lock, editor, races, Escape);
  not yet flown by hand with a radio.

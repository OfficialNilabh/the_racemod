extends RefCounted
# Zones of the map (racemod_zones.json next to the map, else the copy in the pack), the track library and the local
# best times. A zone is a court of the park: its middle ("bounds"), size ("half") and turn ("yaw"), its floor, a roof
# ("ceiling") if it has one. large, medium and small are where new tracks of the three drone sizes start.
#
# Tracks are JSON files. Built-in ones ship in the pack (res://racemod/tracks, listed in index.json); the
# player's own, and any file somebody else exported, live in the TRACKS FOLDER:
#     %APPDATA%\Godot\app_userdata\The Zone\racemod\My Tracks     (user://racemod/My Tracks)
# Every .json dropped into that folder is picked up by itself (scan_user, polled while the menu is open).
# "Export" writes a copy to ...\racemod\exports for sharing. It also carries the fields of the game's own races ("map_id", "vehicle_id",
# "author_time_ms", "data" with the game's gates: course.gd game_fields), so the same file runs without the mod too: the game reads
# those and leaves the rest, the mod reads the rest and drops those (_clean).
#
# Track file (version 2). Positions are metres RELATIVE TO THE ZONE: x east and z south of the zone's centre,
# y above its ground, so a file keeps working when the map's layout moves. Yaw in degrees around +Y.
#   { "version": 2, "id": str, "name": str, "zone": id of the place it stands in, "laps": int,
#     "series": str (what the track is sorted under, e.g. "MultiGP 2025"; none = "My tracks"),
#     "source": str (where a real-world layout comes from, optional), "author": str,
#     "drone": { "vehicle": game drone id, "specs": { weight, thrust, top_speed, ... } },
#       With the player's leaderboard switch on (Ranked) every pilot flies this drone with these values and times count;
#       with it off (practice) any drone and any tuning on every track, and nothing is kept,
#     "drone_lock": false in some older files (a track maker's choice that practice took over 2026-12-25): it only
#       stays part of the layout hash, so the times flown on those tracks keep counting,
#     "spawn": { "pos": [x,y,z], "yaw": deg, "auto": bool },
#     "preview": { "pos": [x,y,z], "look": [x,y,z], "fov": deg }   (optional: the track maker's camera for the menu),
#     "items": [ { "gate": catalogue id, "pos": [x,y,z], "yaw": deg, "on": index of the item it sits on or -1 } ],
#     "route": [ { "item": index, "opening": index, "flip": bool } ] }
#   A route entry { "item": index, "mark": "left"|"right" } is a turn round a flag or pole on that side: not timed,
#   it shapes the racing line the way the real rule ("pass the flag on its left") shapes the flight.
#   An item may carry "mirror": true (mirror-track mode, structures only): its model is mirrored left-right.
#   A route entry may carry its own plane instead of an opening of the gate (used for RaceGOW structures, whose
#   lattice faces are flown in a fixed order): "plane": { "center": [x,y,z], "normal": [x,y,z], "up": [x,y,z],
#   "size": [w,h] } in the item's own space, and "either": true when it counts in both directions. "also": [ planes ] in
#   it are more faces of the same pass: flying through any one of them counts (an L or V shaped pass of a diagram); the
#   racing line goes through the first. "line": [x,y,z] in it is where the racing line crosses, when that is not the middle
#   (a tall opening nobody flies in the middle); the opening itself stays what it is.
#   "line_shape": [ { "after": route index, "pos": [x,y,z] } ] (optional): the track maker's shaping points of the racing
#   line, each passed between that route entry and the next (gates are still crossed at their centres).
# In memory (everything the rest of the mod sees) positions are in WORLD space.

const Game = preload("res://racemod/game.gd")

const ZONE_ORDER: Array = ["large", "medium", "small"]
const ZONES_FILE: String = "res://racemod/map/zones.json"
const BUILTIN_DIR: String = "res://racemod/tracks"
const USER_DIR: String = "user://racemod/My Tracks"      # = game.gd TRACKS_DIR
const TIMES_PATH: String = "user://racemod/data/times.json"
# Per track (and its ~mirror): the layout the stored times and ghost were flown on (see layout_hash).
const LAYOUTS_PATH: String = "user://racemod/data/layouts.json"
const PREFS_PATH: String = "user://racemod/data/prefs.json"
const MAX_RECORDS: int = 20
# The fields of an exported file that only the game without the mod reads.
const GAME_KEYS: Array = ["map_id", "vehicle_id", "author_time_ms", "data"]
const OWN_SERIES: String = "My tracks"
# The racing quad of every 5 inch race (owner 2026-12-30: "for the racing quad go with 463g for weight and up the thrust until the
# T - W ratio is 15:1"): over the game's own numbers (480 g, 6000 g) and over those a shipped track was saved with. Everything else
# of the drone stays the game's. Best times stay too: layout_hash looks at the drone without this.
const RACE_SPECS: Dictionary = {"5in_racer": {"weight": 463.0, "thrust": 6945.0}}
# The drone a new track of each class starts with.
const CLASS_VEHICLE: Dictionary = {"5inch": "5in_racer", "micro": "2.5in_freestyle", "whoop": "65mm_freestyle"}

var zones: Dictionary = {}
var map_bounds: Dictionary = {}
var prefs: Dictionary = {"line": true, "cones": true, "ghost": true, "mirror": false, "race_laps": 0, "leaderboards": true, "zone": "large", "snap": 0}

var _catalog: RefCounted
var _builtin: Dictionary = {}
# What the last reading of My Tracks found, for the page to say: a new track, or a file that is none.
var news: String = ""
var news_good: bool = true
var _quiet: bool = true                      # the mod itself changed the folder: nothing to tell
var _files: Dictionary = {}                  # file -> when it was written, as last read
# course.game_fields: a track as the game's own race (file_of).
var game_fields: Callable = Callable()
var _user: Dictionary = {}
var _times: Dictionary = {}
var _layouts: Dictionary = {}
# The latest finished run per track in this session (shown against the best in the split stack).
var last_run: Dictionary = {}
var _signature: String = ""


func setup(catalog: RefCounted) -> bool:
	_catalog = catalog
	var data: Variant = Game.read_json(Game.map_dir().path_join("racemod_zones.json"))
	if not (data is Dictionary) or int((data as Dictionary).get("version", 1)) < 2:
		data = Game.read_json(ZONES_FILE)      # a map downloaded in the game comes without the file
	if not (data is Dictionary) or not (data.get("zones") is Dictionary):
		push_warning("[racemod] racemod_zones.json missing or invalid in " + Game.map_dir())
		return false
	for id: String in ZONE_ORDER:
		if data["zones"].has(id):
			zones[id] = data["zones"][id]
	for id: String in data["zones"]:
		if not zones.has(id):
			zones[id] = data["zones"][id]
	if data.get("map") is Dictionary:
		map_bounds = data["map"]
	if zones.is_empty():
		return false
	var saved: Variant = Game.read_json(PREFS_PATH)
	if saved is Dictionary:
		for key: String in saved:
			prefs[key] = saved[key]
	if not zones.has(str(prefs.get("zone", ""))):
		prefs["zone"] = zones.keys()[0]
	var times: Variant = Game.read_json(TIMES_PATH)
	if times is Dictionary:
		_times = times
	var layouts: Variant = Game.read_json(LAYOUTS_PATH)
	if layouts is Dictionary:
		_layouts = layouts
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	_load_builtin()
	scan_user()
	_quiet = false
	check_layouts()
	return true


func save_prefs() -> void:
	Game.write_json(PREFS_PATH, prefs)


# ---------------------------------------------------------------------------------------------------- zones

func zone(id: String) -> Dictionary:
	return zones.get(id, {})


func zone_min(id: String) -> Vector3:
	return Game.vec3(zone(id).get("bounds", {}).get("min"))


func zone_max(id: String) -> Vector3:
	return Game.vec3(zone(id).get("bounds", {}).get("max"), Vector3(10, 5, 10))


func zone_ground(id: String) -> float:
	return float(zone(id).get("ground_y", zone_min(id).y))


# The part of the map tracks may use: inside the site fence (racemod_zones.json "map", else this map's fence).
func map_min() -> Vector3:
	return Game.vec3(map_bounds.get("min"), Vector3(-131, -2, -101))


func map_max() -> Vector3:
	return Game.vec3(map_bounds.get("max"), Vector3(181, 60, 111))


func zone_center(id: String) -> Vector3:
	var lo: Vector3 = zone_min(id)
	var hi: Vector3 = zone_max(id)
	return Vector3((lo.x + hi.x) * 0.5, zone_ground(id), (lo.z + hi.z) * 0.5)


# How the place is turned (radians about +Y): its long side runs along its own x.
func zone_yaw(id: String) -> float:
	return deg_to_rad(float(zone(id).get("yaw", 0.0)))


# The same turn brought to -45..45 degrees, for squaring a grid or a gate up with the court.
func zone_square(id: String) -> float:
	return wrapf(zone_yaw(id), -PI * 0.25, PI * 0.25)


func zone_half(id: String) -> Vector2:
	var h: Variant = zone(id).get("half")
	if h is Array and (h as Array).size() == 2:
		return Vector2(float(h[0]), float(h[1]))
	var size: Vector3 = zone_max(id) - zone_min(id)
	return Vector2(size.x, size.z) * 0.5


# A point of the world in the place's own frame (x along its long side, z across, from its middle).
func to_zone(id: String, pos: Vector3) -> Vector3:
	return (pos - zone_center(id)).rotated(Vector3.UP, -zone_yaw(id))


# Metres outside the place's lines (0 inside them).
func outside_zone(id: String, pos: Vector3) -> float:
	var p: Vector3 = to_zone(id, pos)
	var h: Vector2 = zone_half(id)
	return Vector2(maxf(absf(p.x) - h.x, 0.0), maxf(absf(p.z) - h.y, 0.0)).length()


# Height of the roof tracks stay under (INF outdoors).
func zone_ceiling(id: String) -> float:
	return float(zone(id).get("ceiling", INF))


func zone_grid(id: String, fine: bool) -> float:
	var z: Dictionary = zone(id)
	return float(z.get("fine_grid", 0.5)) if fine else float(z.get("grid", 1.0))


func zone_spawn(id: String) -> Transform3D:
	var s: Variant = zone(id).get("spawn", {})
	var pos: Vector3 = zone_center(id) + Vector3(0, 0.3, 0)
	var yaw: float = 0.0
	if s is Dictionary:
		pos = Game.vec3(s.get("pos"), pos)
		yaw = float(s.get("yaw", 0.0))
	return Game.spawn_transform(pos, yaw)


# ---------------------------------------------------------------------------------------------------- drones

# A track's drone class (owner 2026-12-17: "make it so any track can be made anywhere and not limited to a specific
# location"): the track's own "class" (5inch / micro / whoop) sets its grid, snapping, line scale and drone wherever its
# gates stand; tracks without one take the class of the place they stand in.
func class_of(track: Dictionary) -> String:
	var c: String = str(track.get("class", ""))
	if CLASS_VEHICLE.has(c):
		return c
	return str(zone(str(track.get("zone", "large"))).get("drone_class", "5inch"))


# The place a class is at home in (where a new track of that class starts), or the first place.
func home_of(cls: String) -> String:
	for id: String in zones:
		if str(zones[id].get("drone_class", "")) == cls:
			return id
	return zones.keys()[0] if not zones.is_empty() else "large"


func class_grid(cls: String, fine: bool) -> float:
	for id: String in zones:
		if str(zones[id].get("drone_class", "")) == cls:
			return zone_grid(id, fine)
	var g: float = float({"5inch": 3.048, "micro": 1.524, "whoop": 0.3048}.get(cls, 1.0))
	return g * 0.5 if fine else g


func default_drone(zone_id: String) -> Dictionary:
	return default_drone_class(str(zone(zone_id).get("drone_class", "5inch")))


# The flight values a drone races with here.
func race_specs(id: String) -> Dictionary:
	var out: Dictionary = Game.vehicle_specs(id)
	if not out.is_empty():
		out.merge(RACE_SPECS.get(id, {}), true)
	return out


func default_drone_class(cls: String, plain: bool = false) -> Dictionary:
	var id: String = str(CLASS_VEHICLE.get(cls, "5in_racer"))
	if Game.vehicle(id).is_empty():
		var list: Array = Game.vehicles()
		id = str(list[0].get("id")) if not list.is_empty() else id
	return {"vehicle": id, "specs": Game.vehicle_specs(id) if plain else race_specs(id)}


# The crown switch on the leaderboard (owner 2026-12-17: "turning it on toggles leaderboards on and you're in
# ranked"): on = Ranked, every track locked to its drone and values and times kept; off = practice, no times kept.
func leaderboards_on() -> bool:
	return bool(prefs.get("leaderboards", true))


# Only the tracks that ship with the mod have a leaderboard. A player's own and edited tracks, and any track from a file
# or a share code, are practice whatever the switch says (owner 2026-12-25: "user tracks or edited tracks shouldn't have
# leaderboards only practice"). Nothing in the tracks folder can pass as a shipped one: scan_user marks it all as the
# player's and gives a taken id a new one, so tracks for everyone come from the pack alone (tools/add_mambo_track.py).
func ranked(track: Dictionary) -> bool:
	return leaderboards_on() and bool(track.get("builtin", false))


# How this player races a track now: Ranked locks it to its drone and values; practice flies any drone with any tuning
# on every track (owner 2026-12-25: "practice mode should supercede drone lock on all tracks").
func race_locked(track: Dictionary) -> bool:
	return ranked(track)


# A track's drone with every missing value filled in. `plain`: as the game and the track's file have it, without RACE_SPECS.
func drone_of(track: Dictionary, plain: bool = false) -> Dictionary:
	var d: Variant = track.get("drone")
	if not (d is Dictionary) or Game.vehicle(str(d.get("vehicle", ""))).is_empty():
		return default_drone_class(class_of(track), plain)
	var specs: Dictionary = Game.vehicle_specs(str(d["vehicle"])) if plain else race_specs(str(d["vehicle"]))
	var given: Variant = d.get("specs", {})
	if given is Dictionary:
		for key: String in specs:
			if given.has(key) and (given[key] is float or given[key] is int):
				specs[key] = float(given[key])
	if not plain and bool(track.get("builtin", false)):
		specs.merge(RACE_SPECS.get(str(d["vehicle"]), {}), true)
	return {"vehicle": str(d["vehicle"]), "specs": specs}


# ---------------------------------------------------------------------------------------------------- library

# Where on the map a track stands (the zone its gates are in). Tracks have no size of their own any more; this only
# picks the camera, grid and ground rules of the place.
func place_of(track: Dictionary) -> String:
	var items: Array = track.get("items", [])
	if items.is_empty():
		return str(track.get("zone", ZONE_ORDER[0]))
	var sum: Vector3 = Vector3.ZERO
	for item: Variant in items:
		sum += Game.vec3((item as Dictionary).get("pos"))
	var c: Vector3 = sum / float(items.size())
	# The court it stands in; between two of them the nearest, and the one it was in while that is as near.
	var best: String = str(track.get("zone", ""))
	var best_d: float = maxf(outside_zone(best, c) - 0.5, 0.0) if zones.has(best) else INF
	for id: String in zones:
		var d: float = outside_zone(id, c)
		if d < best_d:
			best = id
			best_d = d
	return best


func all_tracks() -> Array:
	# Shipped tracks in the order of the pack's list, wherever they stand; then the player's own.
	var shipped: Array = []
	var mine: Array = []
	for zone_id: String in zones:
		for t: Dictionary in tracks_for(zone_id):
			(shipped if bool(t.get("builtin", false)) else mine).append(t)
	shipped.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("order", 0)) < int(b.get("order", 0)))
	mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name")).naturalnocasecmp_to(str(b.get("name"))) < 0)
	return shipped + mine


func tracks_for(zone_id: String) -> Array:
	var out: Array = []
	for id: String in _builtin:
		if str(_builtin[id].get("zone")) == zone_id:
			out.append(_builtin[id])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("order", 0)) < int(b.get("order", 0)))
	var mine: Array = []
	for id: String in _user:
		if str(_user[id].get("zone")) == zone_id:
			mine.append(_user[id])
	mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name")).naturalnocasecmp_to(str(b.get("name"))) < 0)
	out.append_array(mine)
	return out


# The series a track is sorted under: a shipped track's own "series" ("MultiGP 2025" ...) or "Other"; every track
# in the tracks folder (the player's own, their edited copies, files others shared) sits on the player's shelf,
# whatever series its file names, so nothing there can pass as a shipped track (owner 2026-12-17).
func series_of(track: Dictionary) -> String:
	if not bool(track.get("builtin", false)):
		return OWN_SERIES
	var series: String = str(track.get("series", "")).strip_edges()
	return series if series != "" else "Other"


func series_list() -> Array:
	var out: Array = []
	for track: Dictionary in all_tracks():
		var series: String = series_of(track)
		if not out.has(series):
			out.append(series)
	# The player's own tracks always come last.
	if out.has(OWN_SERIES):
		out.erase(OWN_SERIES)
		out.append(OWN_SERIES)
	return out


func tracks_in_series(series: String) -> Array:
	var out: Array = []
	for track: Dictionary in all_tracks():
		if series_of(track) == series:
			out.append(track)
	return out


func get_track(id: String) -> Dictionary:
	if _user.has(id):
		return _user[id]
	return _builtin.get(id, {})


func _new_id() -> String:
	return "user_%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]


func new_track(zone_id: String, cls: String = "") -> Dictionary:
	if not CLASS_VEHICLE.has(cls):
		cls = str(zone(zone_id).get("drone_class", "5inch"))
	var n: int = 1
	var names: Array = []
	for t: Dictionary in tracks_for(zone_id):
		names.append(str(t.get("name")))
	while names.has("My track %d" % n):
		n += 1
	var spawn: Transform3D = zone_spawn(zone_id)
	return {
		"version": 2, "id": _new_id(), "name": "My track %d" % n, "zone": zone_id, "laps": 3, "builtin": false,
		"author": Game.pilot_name(), "drone": default_drone_class(cls), "class": cls, "created": false,
		"spawn": {"pos": Game.arr3(spawn.origin), "yaw": rad_to_deg(spawn.basis.get_euler().y), "auto": true},
		"items": [], "route": [],
	}


# An editable copy of a track: a new track in its own right, so its drone can be set again.
func copy_of(track: Dictionary) -> Dictionary:
	var copy: Dictionary = track.duplicate(true)
	copy["id"] = _new_id()
	copy["builtin"] = false
	copy["created"] = false
	copy["name"] = str(track.get("name", "Track")) + " (copy)"
	copy["author"] = Game.pilot_name()
	copy["drone"] = drone_of(track)
	# The copy is the player's: off the shipped series, but it remembers what it came from.
	copy.erase("series")
	var origin: Variant = track.get("based_on")
	copy["based_on"] = origin if origin is Dictionary and not bool(track.get("builtin", false)) \
			else {"id": str(track.get("id", "")), "name": str(track.get("name", "")), "builtin": bool(track.get("builtin", false))}
	copy.erase("_file")
	copy.erase("order")
	return copy


# The copy the editor opens when a track is edited: named "<name>_Edit" (then _Edit2, _Edit3 ... if taken).
func edit_copy(track: Dictionary) -> Dictionary:
	var copy: Dictionary = copy_of(track)
	var names: Array = []
	for t: Dictionary in all_tracks():
		names.append(str(t.get("name")))
	var stem: String = str(track.get("name", "Track")) + "_Edit"
	var name: String = stem
	var n: int = 2
	while names.has(name):
		name = "%s%d" % [stem, n]
		n += 1
	copy["name"] = name
	return copy


static func _safe_name(text: String) -> String:
	var out: String = ""
	for ch: String in text.strip_edges():
		out += ch if ch.is_valid_identifier() or ch.is_valid_int() or ch in [" ", "-", "(", ")", "."] else "_"
	out = out.strip_edges().left(48)
	return out if out != "" else "track"


# World <-> file coordinates (see the header).
func _shift(track: Dictionary, factor: float) -> void:
	var zone_id: String = str(track.get("zone", ""))
	if not zones.has(zone_id):
		return
	var c: Vector3 = zone_center(zone_id) * factor
	for item: Variant in track.get("items", []):
		if item is Dictionary and item.has("pos"):
			item["pos"] = Game.arr3(Game.vec3(item["pos"]) + c)
	var spawn: Variant = track.get("spawn")
	if spawn is Dictionary and spawn.has("pos"):
		spawn["pos"] = Game.arr3(Game.vec3(spawn["pos"]) + c)
	var preview: Variant = track.get("preview")
	if preview is Dictionary:
		for key: String in ["pos", "look"]:
			if preview.has(key):
				preview[key] = Game.arr3(Game.vec3(preview[key]) + c)
	for sp: Variant in track.get("line_shape", []) if track.get("line_shape") is Array else []:
		if sp is Dictionary and sp.get("pos") is Array:
			sp["pos"] = Game.arr3(Game.vec3(sp["pos"]) + c)
			if sp.get("c") is Array:
				sp["c"] = Game.arr3(Game.vec3(sp["c"]) + c)
	for view: Variant in track.get("views", []) if track.get("views") is Array else []:
		if view is Dictionary:
			for key: String in ["pos", "look"]:
				if (view as Dictionary).get(key) is Array:
					view[key] = Game.arr3(Game.vec3(view[key]) + c)
	for cone: Variant in track.get("cones", []) if track.get("cones") is Array else []:
		if cone is Dictionary and cone.get("pos") is Array:
			cone["pos"] = Game.arr3(Game.vec3(cone["pos"]) + c)


func _file_form(track: Dictionary) -> Dictionary:
	var out: Dictionary = track.duplicate(true)
	_shift(out, -1.0)
	out["version"] = 2
	out["drone"] = drone_of(track)
	for key: String in ["_file", "builtin", "created", "order"]:
		out.erase(key)
	return out


# Numbers a track file may carry: finite and inside the world (a hand-made file or share code with 1e308 / NaN would
# reach the racing line, the colliders and the renderer as INF / NaN).
const MAX_COORD: float = 20000.0


static func _num_ok(v: Variant, limit: float) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and absf(float(v)) <= limit


static func _vec_ok(v: Variant, limit: float) -> bool:
	if not (v is Array) or (v as Array).size() != 3:
		return false
	for x: Variant in v:
		if not _num_ok(x, limit):
			return false
	return true


# Reads one track file into its in-memory (world) form. {} when it is not a usable track for this map.
func _read(path: String) -> Dictionary:
	var data: Variant = Game.read_json(path)
	if not (data is Dictionary):
		return {}
	var track: Dictionary = data
	if str(track.get("id", "")) == "":
		track["id"] = "file_" + path.get_file().get_basename()
	if str(track.get("name", "")).strip_edges() == "":
		track["name"] = path.get_file().get_basename()
	return _clean(track)


# An in-memory track from outside the track files (an autosaved draft) put through the same checks as a file.
# {} when it is not usable.
func clean_world(world: Dictionary) -> Dictionary:
	if not zones.has(str(world.get("zone", ""))):
		return {}
	var out: Dictionary = _clean(_file_form(world))
	if out.is_empty():
		return out
	for key: String in ["_file", "builtin", "order"]:
		if world.has(key):
			out[key] = world[key]
		else:
			out.erase(key)
	if not bool(world.get("created", true)):
		out.erase("created")
	return out


# The checks and clean-up of a track in file form (zone-relative); returns it in world form.
func _clean(track: Dictionary) -> Dictionary:
	if not (track.get("items") is Array) or not (track.get("route") is Array):
		return {}
	if not zones.has(str(track.get("zone", ""))):
		return {}
	track["laps"] = clampi(int(track.get("laps", 3)), 1, 50)
	for key: String in GAME_KEYS:
		track.erase(key)
	# Drop what this version of the mod cannot place, and the route entries that pointed at it.
	var items: Array = track["items"]
	var keep: Array = []
	var remap: Dictionary = {}
	for i: int in items.size():
		var item: Variant = items[i]
		if item is Dictionary and _catalog.has(str(item.get("gate", ""))) and _vec_ok(item.get("pos"), MAX_COORD):
			remap[i] = keep.size()
			keep.append(item)
	for item: Dictionary in keep:
		var on: int = int(item.get("on", -1))
		item["on"] = int(remap.get(on, -1))
		# "beside": the gate this one was added next to in the editor (they move together).
		if item.has("beside"):
			item["beside"] = int(remap.get(int(item.get("beside", -1)), -1))
		# Angles kept as written (building blocks tip in quarter turns, to 180); only unusable ones are dropped.
		item["yaw"] = float(item["yaw"]) if _num_ok(item.get("yaw"), 1e6) else 0.0
		if item.has("pitch") and not _num_ok(item["pitch"], 1e6):
			item.erase("pitch")
		if item.has("lift") and not _num_ok(item["lift"], 1000.0):
			item.erase("lift")
	# A piece standing on itself, or two standing on each other, would send every "walk down the column" round
	# forever (Mirror, Repeat, moving): the link that closes such a loop is cut.
	for i: int in keep.size():
		var at: int = i
		for _step: int in keep.size():
			var it: Dictionary = keep[at]
			var up: int = int(it.get("on", -1))
			if up < 0:
				up = int(it.get("beside", -1))
			if up < 0:
				break
			if up == i:
				keep[i]["on"] = -1
				keep[i].erase("beside")
				break
			at = up
	var route: Array = []
	var slot_map: Dictionary = {}
	for old_slot: int in (track["route"] as Array).size():
		var entry: Variant = track["route"][old_slot]
		if entry is Dictionary and remap.has(int(entry.get("item", -1))):
			slot_map[old_slot] = route.size()
			if entry.has("mark"):
				# A turn round a flag or pole, on its "left" or "right" (untimed; shapes the racing line).
				var mk: Dictionary = {"item": int(remap[int(entry["item"])]), "mark": "right" if str(entry["mark"]) == "right" else "left"}
				# "arc": false: the line_shape points round this flag draw its turn (built-in tracks follow the line
				# drawn on their reference this way).
				if entry.has("arc") and not bool(entry["arc"]):
					mk["arc"] = false
				# "orbit": true: a full 360 round the flag (the gate-and-flag circles of real tracks).
				if bool(entry.get("orbit", false)):
					mk["orbit"] = true
				_keep_auto(entry, mk, ["side", "move"])
				if bool(entry.get("off", false)):
					mk["off"] = true          # disconnected in the editor: keeps its number, not flown
				route.append(mk)
				continue
			var kept: Dictionary = {"item": int(remap[int(entry["item"])]), "opening": int(entry.get("opening", 0)), "flip": bool(entry.get("flip", false))}
			# A pass through a plane of its own (RaceGOW lattice faces) instead of one of the gate's openings.
			if entry.get("plane") is Dictionary:
				if not _plane_ok(entry["plane"]):
					slot_map.erase(old_slot)
					continue
				kept["plane"] = entry["plane"]
				kept["either"] = bool(entry.get("either", false))
			# Vertical moves of the racing line on this pass: a split-S into it, a power loop out of it.
			for move: String in ["split_s", "loop_over"]:
				if bool(entry.get(move, false)):
					kept[move] = true
			_keep_auto(entry, kept, ["dir", "entry", "exit"])
			if bool(entry.get("off", false)):
				kept["off"] = true
			# Drawn-curve handles of this crossing (track "line_curve"), in the opening's own frame.
			for handle: String in ["h_in", "h_out"]:
				if _vec_ok(entry.get(handle), 500.0):
					kept[handle] = entry[handle]
			route.append(kept)
	track["items"] = keep
	track["route"] = route
	# "line_shape": the track maker's shaping points of the racing line, each set after a route entry.
	var shape: Array = []
	for sp: Variant in track.get("line_shape", []) if track.get("line_shape") is Array else []:
		if sp is Dictionary and _vec_ok(sp.get("pos"), MAX_COORD) and slot_map.has(int(sp.get("after", -1))):
			var kept_sp: Dictionary = {"after": int(slot_map[int(sp["after"])]), "pos": sp["pos"]}
			# A loop made in one click (editor Loop left / right): its points move and resize together.
			if sp.has("loop") and _vec_ok(sp.get("c"), MAX_COORD):
				kept_sp["loop"] = str(sp["loop"])
				kept_sp["c"] = sp["c"]
			# Drawn-curve handles (track "line_curve"): offsets from the point, world space.
			for handle: String in ["in", "out"]:
				if _vec_ok(sp.get(handle), 500.0):
					kept_sp[handle] = sp[handle]
			shape.append(kept_sp)
	if not bool(track.get("line_curve", false)):
		track.erase("line_curve")
	if shape.is_empty():
		track.erase("line_shape")
	else:
		track["line_shape"] = shape
	# "run_up": flags rounded once on the launch run before the first gate (not part of the lap).
	var run_up: Array = []
	for entry: Variant in track.get("run_up", []) if track.get("run_up") is Array else []:
		if entry is Dictionary and remap.has(int(entry.get("item", -1))):
			run_up.append({"item": int(remap[int(entry["item"])]), "mark": "right" if str(entry.get("mark")) == "right" else "left"})
	if run_up.is_empty():
		track.erase("run_up")
	else:
		track["run_up"] = run_up
	# "cones": cones placed as on the reference course, [{id, pos}]; "cone_spacing": metres between path cones.
	var cones: Array = []
	for cone: Variant in track.get("cones", []) if track.get("cones") is Array else []:
		if cone is Dictionary and _vec_ok(cone.get("pos"), MAX_COORD) and cones.size() < 4000:
			cones.append({"id": str(cone.get("id", "C14b")).left(16), "pos": Game.arr3(Game.vec3(cone["pos"]))})
	if cones.is_empty():
		track.erase("cones")
	else:
		track["cones"] = cones
	if track.has("cone_spacing"):
		track["cone_spacing"] = clampf(float(track["cone_spacing"]), -1.0, 20.0)
	# Start pad, menu camera and saved views: dropped when their numbers are not usable (the pad is then placed
	# in front of the first gate again).
	var spawn: Variant = track.get("spawn")
	if track.has("spawn") and not (spawn is Dictionary and _vec_ok(spawn.get("pos"), MAX_COORD) and _num_ok(spawn.get("yaw", 0.0), 1e6)):
		track.erase("spawn")
	var preview: Variant = track.get("preview")
	if track.has("preview") and not (preview is Dictionary and _vec_ok(preview.get("pos"), MAX_COORD) and _vec_ok(preview.get("look"), MAX_COORD)):
		track.erase("preview")
	if track.get("views") is Array:
		# Kept slot for slot (a view's number is its key); an unusable one becomes an empty slot.
		var views: Array = track["views"]
		for k: int in views.size():
			var v: Variant = views[k]
			if not (v is Dictionary and ((v as Dictionary).is_empty()
					or (_vec_ok(v.get("pos"), MAX_COORD) and _vec_ok(v.get("look"), MAX_COORD)))):
				views[k] = {}
	if int(track.get("version", 1)) >= 2:
		_shift(track, 1.0)
	track["drone"] = drone_of(track, true)
	track["created"] = true
	return track


# A pass's own plane (RaceGOW lattice faces): finite, a real normal and up, a real size.
static func _plane_ok(plane: Dictionary) -> bool:
	if plane.has("line") and not _vec_ok(plane["line"], 1000.0):
		return false
	for more: Variant in plane["also"] if plane.get("also") is Array else []:
		if not (more is Dictionary) or (more as Dictionary).has("also") or not _plane_ok(more):
			return false
	if not (_vec_ok(plane.get("center"), 1000.0) and _vec_ok(plane.get("normal"), 1000.0)):
		return false
	var n: Vector3 = Game.vec3(plane["normal"])
	if n.length() < 0.001:
		return false
	if plane.has("up"):
		if not _vec_ok(plane["up"], 1000.0):
			return false
		var u: Vector3 = Game.vec3(plane["up"])
		if u.length() < 0.001 or absf(u.normalized().dot(n.normalized())) > 0.999:
			return false
	var size: Variant = plane.get("size")
	if size != null:
		if not (size is Array and (size as Array).size() == 2 and _num_ok(size[0], 1000.0) and _num_ok(size[1], 1000.0)
				and float(size[0]) > 0.0 and float(size[1]) > 0.0):
			return false
	return true


func _load_builtin() -> void:
	_builtin.clear()
	var index: Variant = Game.read_json(BUILTIN_DIR.path_join("index.json"))
	if not (index is Array):
		return
	for n: int in (index as Array).size():
		var track: Dictionary = _read(BUILTIN_DIR.path_join(str(index[n])))
		if track.is_empty() or (track["route"] as Array).size() < 2:
			push_warning("[racemod] built-in track not usable: " + str(index[n]))
			continue
		track["builtin"] = true
		track["order"] = n
		_builtin[str(track["id"])] = track


# Reads the tracks folder again when anything in it changed. Returns true when the library changed.
func scan_user() -> bool:
	var names: PackedStringArray = DirAccess.get_files_at(USER_DIR)
	var parts: PackedStringArray = PackedStringArray()
	var files: Array = []
	for file: String in names:
		if file.get_extension().to_lower() != "json":
			continue
		var path: String = USER_DIR.path_join(file)
		files.append(path)
		parts.append("%s:%d:%d" % [file, FileAccess.get_modified_time(path), FileAccess.get_size(path)])
	var signature: String = "|".join(parts)
	if signature == _signature:
		return false
	_signature = signature
	news = ""
	var before: Dictionary = _files
	_files = {}
	_user.clear()
	call_deferred("check_layouts")
	for path: String in files:
		var track: Dictionary = _read(path)
		_files[path] = FileAccess.get_modified_time(path)
		if track.is_empty():
			if not _quiet and before.get(path) != _files[path]:
				news = "%s is not a track of this map" % path.get_file()
				news_good = false
			continue
		if not _quiet and not before.has(path):
			news = "New in My tracks: %s" % str(track["name"])
			news_good = true
		var id: String = _own_id(str(track["id"]))
		# Two files with one id (a copied file): both stay usable.
		while _user.has(id) or _builtin.has(id):
			id += "_2"
		track["id"] = id
		track["builtin"] = false
		track["_file"] = path
		_user[id] = track
	_quiet = false
	return true


# A track from a file is never taken for a shipped one: not by its id, nor by the id of a shipped track's mirrored twin, its
# 1 and 3 lap races or its older layouts ("<id>~mirror", "<id>~1lap", "<id>@<layout>"), which have times of their own (owner 2026-12-25: "the player might try to
# replace official tracks to get their map into the leader board").
static func _own_id(id: String) -> String:
	if id.begins_with("builtin_") or id != base_id(id) or id.contains(MIRROR_SUFFIX) or id.contains("@") or id.contains("|"):
		return "file_" + id.md5_text().left(12)
	return id


# The name of the track's file: the track's own name, so a file someone sends says what it is.
func _file_for(track: Dictionary) -> String:
	var now: String = str(track.get("_file", "")).replace("user://racemod/tracks/", USER_DIR + "/")
	if not now.begins_with(USER_DIR + "/"):
		now = ""
	var want: String = _safe_name(str(track.get("name", "track")))
	if now != "":
		var base: String = now.get_file().get_basename()
		if base == want or (base.begins_with(want + " (") and base.trim_prefix(want + " (").trim_suffix(")").is_valid_int()):
			return now
	var path: String = USER_DIR.path_join(want + ".json")
	var n: int = 2
	while FileAccess.file_exists(path):
		path = USER_DIR.path_join("%s (%d).json" % [want, n])
		n += 1
	return path


# A track as it is written to a file: the mod's own fields and, next to them, the same track as a race of the game itself. One
# file runs in the game with and without the mod; each leaves out what it does not know (owner 2026-12-25).
func file_of(track: Dictionary) -> Dictionary:
	var form: Dictionary = _file_form(track)
	if game_fields.is_valid():
		form.merge(game_fields.call(track), true)
	return form


func save_user_track(track: Dictionary) -> bool:
	track["builtin"] = false
	track["created"] = true
	var id: String = str(track.get("id"))
	var was: String = str(track.get("_file", ""))
	var path: String = _file_for(track)
	var ok: bool = Game.write_json(path, file_of(track))
	if ok and was != path and was.begins_with(USER_DIR + "/") and FileAccess.file_exists(was):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(was))      # renamed: the file goes with it
	track["_file"] = path
	_user[id] = track.duplicate(true)
	_signature = "?"
	_quiet = true
	scan_user()
	check_layouts()
	return ok


func delete_user_track(id: String) -> void:
	if not _user.has(id):
		return
	var path: String = str(_user[id].get("_file", ""))
	_user.erase(id)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_signature = "?"
	_quiet = true
	scan_user()


# Share codes (owner 2026-12-21, the builder review: sharing was a file in a folder only): the track file packed into
# one line of text that can be pasted in chat. "ZRT1." + base64 of [byte size, zstd of the file's JSON].
const SHARE_PREFIX: String = "ZRT1."


func share_code(track: Dictionary) -> String:
	if track.is_empty():
		return ""
	var form: Dictionary = _file_form(track)
	for key: String in ["id", "based_on"]:
		form.erase(key)
	var raw: PackedByteArray = JSON.stringify(form).to_utf8_buffer()
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var head: PackedByteArray = PackedByteArray()
	head.resize(4)
	head.encode_u32(0, raw.size())
	return SHARE_PREFIX + Marshalls.raw_to_base64(head + packed)


# A pasted share code saved as a new track of the player's. Returns its id, or "" when the text is not a usable track.
func import_code(text: String) -> String:
	var code: String = text.strip_edges().replace("\n", "").replace(" ", "")
	var at: int = code.find(SHARE_PREFIX)
	if at < 0:
		return ""
	var bytes: PackedByteArray = Marshalls.base64_to_raw(code.substr(at + SHARE_PREFIX.length()))
	if bytes.size() < 5:
		return ""
	var size: int = bytes.decode_u32(0)
	if size <= 0 or size > 16 * 1024 * 1024:
		return ""
	var raw: PackedByteArray = bytes.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var data: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not (data is Dictionary):
		return ""
	var id: String = _new_id()
	(data as Dictionary)["id"] = id
	var path: String = _file_for({"name": str((data as Dictionary).get("name", "track"))})
	if not Game.write_json(path, data):
		return ""
	if _read(path).is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return ""
	_signature = "?"
	_quiet = true
	scan_user()
	return id if _user.has(id) else ""


func tracks_folder() -> String:
	return ProjectSettings.globalize_path(USER_DIR)


# ---------------------------------------------------------------------------------------------------- times

func records(id: String) -> Array:
	if not _builtin.has(base_id(id)):
		return []            # times set on own tracks before 2026-12-25 stay in the file, unused
	var list: Variant = _times.get(id, [])
	return list if list is Array else []


func best_ms(id: String) -> int:
	var list: Array = records(id)
	return int(list[0].get("time_ms", 0)) if not list.is_empty() else 0


# splits: time from the start of the run at every gate passed (ms), as the game's race timer keeps them.
func add_record(id: String, time_ms: int, laps: int, splits: Array = []) -> void:
	if not _builtin.has(base_id(id)):
		return
	var list: Array = records(id).duplicate()
	var clean: Array = []
	for v: Variant in splits:
		clean.append(int(v))
	var rec: Dictionary = {
		"time_ms": time_ms, "laps": laps, "vehicle": Game.vehicle_id(), "pilot": Game.pilot_name(),
		"date": Time.get_datetime_string_from_system(false, true).left(16), "splits": clean,
	}
	list.append(rec)
	last_run[id] = {"time_ms": time_ms, "splits": clean}
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("time_ms", 0)) < int(b.get("time_ms", 0)))
	if list.size() > MAX_RECORDS:
		list.resize(MAX_RECORDS)
	_times[id] = list
	Game.write_json(TIMES_PATH, _times)
	_stamp_layout(id)


func clear_records(id: String) -> void:
	_times.erase(id)
	Game.write_json(TIMES_PATH, _times)
	_layouts.erase(id)
	Game.write_json(LAYOUTS_PATH, _layouts)


# ---------------------------------------------------------------------------------------------------- layouts
# A best time only counts on the course it was flown on. When a shipped track is updated (or a track file changed
# by hand) its old times and ghost are put aside under "<id>@<old layout>" and the board starts again; nothing is
# deleted. Name, series, preview camera and the drawn racing line are not part of the layout.

func layout_hash(track: Dictionary) -> String:
	var form: Dictionary = _file_form(track)
	# The gates' drawn-curve handles are part of the drawn line, not of the course flown.
	var route: Array = []
	for entry: Variant in form.get("route", []):
		if entry is Dictionary:
			var e: Dictionary = (entry as Dictionary).duplicate()
			e.erase("h_in")
			e.erase("h_out")
			route.append(e)
		else:
			route.append(entry)
	var key: Dictionary = {"zone": form.get("zone"), "laps": form.get("laps"), "drone": drone_of(track, true),
			"items": form.get("items", []), "route": route, "run_up": form.get("run_up", [])}
	if not bool(track.get("drone_lock", true)):
		key["drone_lock"] = false   # older files only (see the file format above): they keep the hashes they had
	return JSON.stringify(key, "", true).md5_text()


func _stamp_layout(id: String) -> void:
	var track: Dictionary = get_track(base_id(id))
	if track.is_empty():
		return
	_layouts[id] = layout_hash(track)
	Game.write_json(LAYOUTS_PATH, _layouts)


# Times and ghosts set before layouts were stamped are taken as set on the layout installed now.
func check_layouts() -> void:
	var changed: bool = false
	var moved: bool = false
	var hashes: Dictionary = {}
	for track: Dictionary in all_tracks():
		hashes[str(track.get("id"))] = layout_hash(track)
	var ghosts: Dictionary = {}
	for file: String in DirAccess.get_files_at(GHOST_DIR) if DirAccess.dir_exists_absolute(GHOST_DIR) else PackedStringArray():
		ghosts[GHOST_DIR.path_join(file)] = true
	for base: String in hashes:
		for id: String in variant_ids(base):
			var now: String = str(hashes[base])
			# A track put back to an earlier layout gets that layout's times and ghost back.
			var back: String = "%s@%s" % [id, now.left(8)]
			if not _times.has(id) and _times.has(back):
				_times[id] = _times[back]
				_times.erase(back)
				var old_ghost: String = _ghost_path(back)
				if ghosts.has(old_ghost) and not ghosts.has(_ghost_path(id)):
					DirAccess.rename_absolute(ProjectSettings.globalize_path(old_ghost), ProjectSettings.globalize_path(_ghost_path(id)))
					ghosts.erase(old_ghost)
					ghosts[_ghost_path(id)] = true
				_layouts.erase(id)
				moved = true
			var has_data: bool = _times.has(id) or ghosts.has(_ghost_path(id))
			if not has_data:
				continue
			var was: String = str(_layouts.get(id, ""))
			if was == now:
				continue
			if was != "":
				var old: String = "%s@%s" % [id, was.left(8)]
				if _times.has(id):
					_times[old] = _times[id]
					_times.erase(id)
					moved = true
				var ghost: String = _ghost_path(id)
				if ghosts.has(ghost):
					DirAccess.rename_absolute(ProjectSettings.globalize_path(ghost), ProjectSettings.globalize_path(_ghost_path(old)))
				last_run.erase(id)
				push_warning("[racemod] %s changed since its times were set: kept them as %s" % [id, old])
			_layouts[id] = now
			changed = true
	if moved:
		Game.write_json(TIMES_PATH, _times)
	if changed:
		Game.write_json(LAYOUTS_PATH, _layouts)


# ---------------------------------------------------------------------------------------------------- mirror

const MIRROR_SUFFIX: String = "~mirror"


static func is_mirror_id(id: String) -> bool:
	return lap_free(id).ends_with(MIRROR_SUFFIX)


static func base_id(id: String) -> String:
	return lap_free(id).trim_suffix(MIRROR_SUFFIX)


# ---------------------------------------------------------------------------------------------------- 1 lap, 3 laps
# Every track can be raced over 1 or 3 laps too (owner 2026-12-30: "a 1 lap version for each track and a way to switch between
# 1 and 3 laps"). The number of laps the track itself has stays its race: the one with the online leaderboard, under the plain
# id. Another number is a race of its own for times and ghost, "<id>~1lap" / "<id>~3laps", after "~mirror" where both apply.
# The player's choice is the pref "race_laps": 0 = as the track has it.
const LAP_SUFFIX: Dictionary = {1: "~1lap", 3: "~3laps"}


# The id without its number of laps: the course that is flown.
static func lap_free(id: String) -> String:
	for n: int in LAP_SUFFIX:
		if id.ends_with(LAP_SUFFIX[n]):
			return id.trim_suffix(LAP_SUFFIX[n])
	return id


# The numbers of laps a track can be raced over, fewest first.
static func lap_choices(track: Dictionary) -> Array:
	var out: Array = LAP_SUFFIX.keys()
	var own: int = int(track.get("laps", 3))
	if not out.has(own):
		out.append(own)
		out.sort()
	return out


# The number of laps a track is raced over now.
func laps_now(track: Dictionary) -> int:
	var want: int = int(prefs.get("race_laps", 0))
	return want if LAP_SUFFIX.has(want) else int(track.get("laps", 3))


# The laps of the race with this id.
func laps_of(id: String) -> int:
	for n: int in LAP_SUFFIX:
		if id.ends_with(LAP_SUFFIX[n]):
			return n
	return int(get_track(base_id(id)).get("laps", 0))


static func variant_ids(base: String) -> Array:
	var out: Array = []
	for side: String in [base, base + MIRROR_SUFFIX]:
		out.append(side)
		for n: int in LAP_SUFFIX:
			out.append(side + str(LAP_SUFFIX[n]))
	return out


# Gives a track (mirrored or not) this number of laps; only its label changes, never the course.
static func set_laps(track: Dictionary, laps: int) -> void:
	var own: int = int(track.get("own_laps", track.get("laps", 3)))
	track["own_laps"] = own
	track["laps"] = laps
	track["id"] = lap_free(str(track.get("id", ""))) + (str(LAP_SUFFIX.get(laps, "")) if laps != own else "")


# What the times, the ghost and the texts of a track go by, with the player's switches: its id, its laps. Without the
# mirrored gates (raced() has them).
func label_of(track: Dictionary) -> Dictionary:
	if track.is_empty():
		return track
	var out: Dictionary = track.duplicate()
	if bool(prefs.get("mirror", false)):
		out["id"] = str(track.get("id")) + MIRROR_SUFFIX
	set_laps(out, laps_now(track))
	return out


# The track as it is raced with the player's switches: mirrored or not, over the chosen number of laps.
func raced(track: Dictionary, catalog: RefCounted) -> Dictionary:
	var out: Dictionary = mirrored(track, catalog) if bool(prefs.get("mirror", false)) else track.duplicate(true)
	set_laps(out, laps_now(track))
	return out


# The race with this id, whatever the switches say; {} when its track is gone.
func race_of(id: String, catalog: RefCounted) -> Dictionary:
	var track: Dictionary = get_track(base_id(id))
	if track.is_empty():
		return {}
	var out: Dictionary = mirrored(track, catalog) if is_mirror_id(id) else track.duplicate(true)
	set_laps(out, laps_of(id))
	return out


# The track mirrored left-right as seen from its first gate. The mirror line runs along whichever side of the court
# (zone "yaw") is closest to the direction the first gate is flown: through the middle of the court where that is the same
# left and right (zone "mirror": "court") and the whole track stands on it, so the mirrored track is as free as the
# original; elsewhere through the middle of the track, which then keeps its own footprint.
func mirrored(track: Dictionary, catalog: RefCounted) -> Dictionary:
	var out: Dictionary = track.duplicate(true)
	out["id"] = str(track.get("id")) + MIRROR_SUFFIX
	out["name"] = str(track.get("name", "Track")) + " (mirrored)"
	out["mirror_of"] = str(track.get("id"))
	var items: Array = out.get("items", [])
	if items.is_empty():
		return out
	var zone_id: String = str(track.get("zone", ""))
	var known: bool = zones.has(zone_id)
	var square: float = zone_yaw(zone_id) if known else 0.0
	var origin: Vector3 = zone_center(zone_id) if known else Vector3.ZERO
	origin.y = 0.0
	var lo: Vector3 = Vector3(INF, 0, INF)
	var hi: Vector3 = Vector3(-INF, 0, -INF)
	var inside: bool = known and str(zone(zone_id).get("mirror", "")) == "court"
	for item: Dictionary in items:
		var at: Vector3 = Game.vec3(item.get("pos"))
		var p: Vector3 = (at - origin).rotated(Vector3.UP, -square)
		lo = Vector3(minf(lo.x, p.x), 0, minf(lo.z, p.z))
		hi = Vector3(maxf(hi.x, p.x), 0, maxf(hi.z, p.z))
		inside = inside and outside_zone(zone_id, at) < 0.7
	var centre: Vector3 = Vector3.ZERO if inside else (lo + hi) * 0.5
	# Direction of the first timed opening (gate yaw; flown along its -Z, or +Z when flipped), against the court.
	var along_x: bool = true
	for entry: Variant in out.get("route", []):
		if entry is Dictionary and not entry.has("mark"):
			var first: Dictionary = items[int(entry.get("item", 0))]
			var yaw: float = deg_to_rad(float(first.get("yaw", 0.0))) - square
			var dir: Vector3 = Vector3(-sin(yaw), 0, -cos(yaw))
			along_x = absf(dir.x) >= absf(dir.z) - 0.0001
			break
	# Flying along x, left and right are the two sides in z: mirror z (and the other way round).
	var turned: float = rad_to_deg(square)
	var over: Callable = func(v: Vector3) -> Vector3:
		var q: Vector3 = v.rotated(Vector3.UP, -square)
		return (Vector3(q.x, q.y, -q.z) if along_x else Vector3(-q.x, q.y, q.z)).rotated(Vector3.UP, square)
	var middle: Vector3 = origin + centre.rotated(Vector3.UP, square)
	var flip: Callable = func(p: Vector3) -> Vector3:
		return middle + over.call(p - middle)
	var turn: Callable = func(yaw: float) -> float:
		return wrapf(((180.0 - (yaw - turned)) if along_x else -(yaw - turned)) + turned, -180.0, 180.0)
	for item: Dictionary in items:
		item["pos"] = Game.arr3(flip.call(Game.vec3(item.get("pos"))))
		item["yaw"] = snappedf(turn.call(float(item.get("yaw", 0.0))), 0.01)
		# Gates are symmetric and carry print that must stay readable: they are only turned. Lattice structures
		# are not symmetric: their model is mirrored.
		if str(catalog.kind(str(item.get("gate")))) == "structure":
			item["mirror"] = not bool(item.get("mirror", false))
	for entry: Variant in out.get("route", []):
		if entry is Dictionary and entry.has("mark"):
			entry["mark"] = "left" if str(entry["mark"]) == "right" else "right"
	var spawn: Variant = out.get("spawn")
	if spawn is Dictionary and spawn.has("pos"):
		spawn["pos"] = Game.arr3(flip.call(Game.vec3(spawn["pos"])))
		spawn["yaw"] = snappedf(turn.call(float(spawn.get("yaw", 0.0))), 0.01)
	for cone: Variant in out.get("cones", []) if out.get("cones") is Array else []:
		if cone is Dictionary and cone.get("pos") is Array:
			cone["pos"] = Game.arr3(flip.call(Game.vec3(cone["pos"])))
	var preview: Variant = out.get("preview")
	if preview is Dictionary:
		for key: String in ["pos", "look"]:
			if preview.has(key):
				preview[key] = Game.arr3(flip.call(Game.vec3(preview[key])))
	for sp: Variant in out.get("line_shape", []) if out.get("line_shape") is Array else []:
		if sp is Dictionary and sp.get("pos") is Array:
			sp["pos"] = Game.arr3(flip.call(Game.vec3(sp["pos"])))
			# Drawn-curve handles are offsets: mirrored about the same axis.
			for handle: String in ["in", "out", "c"]:
				if sp.get(handle) is Array:
					var v: Vector3 = Game.vec3(sp[handle])
					sp[handle] = Game.arr3(flip.call(v) if handle == "c" else over.call(v))
	# Gate handles are in the opening's frame, whose side axis turns over in the mirror.
	for entry: Variant in out.get("route", []):
		if entry is Dictionary:
			for handle: String in ["h_in", "h_out"]:
				if (entry as Dictionary).get(handle) is Array:
					var hv: Vector3 = Game.vec3(entry[handle])
					entry[handle] = Game.arr3(Vector3(-hv.x, hv.y, hv.z))
	return out


# ---------------------------------------------------------------------------------------------------- ghosts

const GHOST_DIR: String = "user://racemod/data/ghosts"


static func _ghost_path(id: String) -> String:
	return GHOST_DIR.path_join(id.validate_filename() + ".ghost")


# samples: PackedFloat32Array of [t, x, y, z, qx, qy, qz, qw] per sample (t in seconds from the start of the run).
func save_ghost(id: String, vehicle: String, samples: PackedFloat32Array) -> void:
	DirAccess.make_dir_recursive_absolute(GHOST_DIR)
	var f: FileAccess = FileAccess.open(_ghost_path(id), FileAccess.WRITE)
	if f == null:
		return
	f.store_var({"version": 1, "vehicle": vehicle, "samples": samples})
	f.close()
	_stamp_layout(id)


func load_ghost(id: String) -> Dictionary:
	var path: String = _ghost_path(id)
	if not _builtin.has(base_id(id)) or not FileAccess.file_exists(path):
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data: Variant = f.get_var()
	f.close()
	if data is Dictionary and data.get("samples") is PackedFloat32Array:
		return data
	return {}


func delete_ghost(id: String) -> void:
	var path: String = _ghost_path(id)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# "auto": the choices of a pass the auto line makes (autoline.gd): gates "dir", "entry", "exit"; flags "side", "move".
static func _keep_auto(entry: Dictionary, kept: Dictionary, allowed: Array) -> void:
	if not (entry.get("auto") is Array):
		return
	var auto: Array = []
	for f: Variant in entry["auto"]:
		if str(f) in allowed and not (str(f) in auto):
			auto.append(str(f))
	if not auto.is_empty():
		kept["auto"] = auto

# Obstacles on a track (owner 2026-12-19: "lists the number of obstacles (gates, flags and other items used) cones
# dont count and dont divide it by gate types"): one total. Pieces of a pipe lattice (pipes and joints) make up one
# structure: each connected lattice (parts within 2 m of each other) counts once.
func obstacle_count(t: Dictionary) -> int:
	var count: int = 0
	var parts: Array = []
	for it: Variant in t.get("items", []):
		if not (it is Dictionary):
			continue
		var kind: String = str(_catalog.call("kind", str((it as Dictionary).get("gate")))) if _catalog != null else "gate"
		if kind == "cone":
			continue
		if kind == "part":
			parts.append(Game.vec3((it as Dictionary).get("pos")))
		else:
			count += 1
	# Lattices: flood fill over the parts.
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(parts.size())
	for i: int in parts.size():
		if seen[i] == 1:
			continue
		count += 1
		seen[i] = 1
		var todo: Array = [i]
		while not todo.is_empty():
			var a: int = int(todo.pop_back())
			for j: int in parts.size():
				if seen[j] == 0 and (parts[a] as Vector3).distance_to(parts[j]) <= 2.0:
					seen[j] = 1
					todo.append(j)
	return count

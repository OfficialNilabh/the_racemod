extends RefCounted
# The Zone race mod: every access to the game goes through here, by node path. No game class or autoload is named
# in any mod script, so the mod compiles on its own and a game update cannot break it at parse time.

const MAP_NAME: String = "the_racemod"
const CUSTOM_MAP_ID: String = "5"


static func root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


static func tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


static func gamestate() -> Node:
	return root().get_node_or_null("ZGamestate")


static func settings() -> Node:
	return root().get_node_or_null("ZSettings")


static func ingame() -> Node:
	return root().get_node_or_null("IngameMain")


static func track_handler() -> Node:
	var ig: Node = ingame()
	return ig.get_node_or_null("TrackHandler") if ig != null else null


static func pause_menu() -> Control:
	var ig: Node = ingame()
	if ig == null:
		return null
	return ig.get_node_or_null("%PauseMenu") as Control


static func map_node() -> Node3D:
	var ig: Node = ingame()
	if ig == null:
		return null
	return ig.get_node_or_null("Map") as Node3D


static func player() -> Node3D:
	var ig: Node = ingame()
	if ig == null:
		return null
	return ig.get_node_or_null("%Player") as Node3D


static func loading_done() -> bool:
	var ig: Node = ingame()
	if ig == null:
		return false
	var screen: Node = ig.get_node_or_null("%LoadingScreen")
	return screen != null and not bool(screen.get("visible"))


static func is_racemod_map() -> bool:
	var gs: Node = gamestate()
	if gs == null:
		return false
	if gs.get("selected_level") != null:
		return false
	return is_racemod_folder(str(gs.get("selected_custom_map_name")))


# The race map's folder: "the_racemod", or "the_racemod-<number>" when it was downloaded from the game's map list.
static func is_racemod_folder(folder: String) -> bool:
	return folder == MAP_NAME or (folder.begins_with(MAP_NAME + "-") and folder.trim_prefix(MAP_NAME + "-").is_valid_int())


static func map_dir() -> String:
	var gs: Node = gamestate()
	var folder: String = str(gs.get("selected_custom_map_name")) if gs != null else ""
	return OS.get_executable_path().get_base_dir().path_join("custom_maps").path_join(folder if is_racemod_folder(folder) else MAP_NAME)


static func is_paused() -> bool:
	var gs: Node = gamestate()
	return gs != null and bool(gs.get("is_paused"))


static func set_paused(paused: bool) -> void:
	var gs: Node = gamestate()
	if gs != null:
		gs.call("set_paused", paused)


# Where the drone comes back on a respawn (R, the respawn switch, a crash reset), and where "reset spawn point"
# (X) returns to.
static func set_respawn(xf: Transform3D) -> void:
	var gs: Node = gamestate()
	if gs != null:
		gs.set("respawn_transform", xf)
		gs.set("default_respawn", xf)


static func respawn_player() -> void:
	var p: Node3D = player()
	if p != null and p.has_method("respawn"):
		p.call("respawn")


static func vehicle_id() -> String:
	var gs: Node = gamestate()
	return str(gs.get("selected_vehicle_id")) if gs != null else ""


# ---------------------------------------------------------------------------------------------------- drones

const VEHICLES_SCRIPT: String = "res://common/default_vehicles.gd"
# The flight values a track fixes. Camera angle, field of view and fisheye stay the pilot's own.
const SPEC_KEYS: Array = ["weight", "thrust", "top_speed", "surface_area_x_multi", "surface_area_y_multi", "surface_area_z_multi", "pid_authority_roll", "pid_authority_pitch", "pid_authority_yaw"]
const SPEC_LABELS: Dictionary = {
	"weight": "Weight (grams)", "thrust": "Thrust (grams)", "top_speed": "Top speed (km/h)",
	"surface_area_x_multi": "Drag left / right %", "surface_area_y_multi": "Drag top / bottom %", "surface_area_z_multi": "Drag front / back %",
	"pid_authority_roll": "Roll authority", "pid_authority_pitch": "Pitch authority", "pid_authority_yaw": "Yaw authority",
}


# The game's drone list: Array of { id, name, adjustable_settings, ... }.
static func vehicles() -> Array:
	var script: Variant = load(VEHICLES_SCRIPT) if ResourceLoader.exists(VEHICLES_SCRIPT) else null
	if script == null:
		return []
	var list: Variant = script.call("get_vehicles")
	return list if list is Array else []


static func vehicle(id: String) -> Dictionary:
	for v: Variant in vehicles():
		if v is Dictionary and str(v.get("id")) == id:
			return v
	return {}


static func vehicle_name(id: String) -> String:
	return str(vehicle(id).get("name", id))


# The stock flight values of a drone, limited to the keys a track fixes.
static func _num(v: float) -> String:
	return "%.0f" % v if v == roundf(v) else String.num(v, 2)


# A track's locked flight values in one line (owner 2026-12-17: "is there a way for the player to know the drone
# stats?"): weight, thrust, top speed, drag, then roll / pitch / yaw authority.
static func specs_line(specs: Dictionary) -> String:
	var g: Callable = func(k: String) -> String: return _num(float(specs.get(k, 0.0)))
	return "%s g  ·  %s g thrust  ·  %s km/h top  ·  drag %s / %s / %s %%  ·  authority %s / %s / %s" % [
		g.call("weight"), g.call("thrust"), g.call("top_speed"),
		g.call("surface_area_x_multi"), g.call("surface_area_y_multi"), g.call("surface_area_z_multi"),
		g.call("pid_authority_roll"), g.call("pid_authority_pitch"), g.call("pid_authority_yaw")]


# The same, one value per line with its full name.
static func specs_list(specs: Dictionary) -> String:
	var lines: PackedStringArray = []
	for key: String in SPEC_KEYS:
		if specs.has(key):
			lines.append("%s:  %s" % [str(SPEC_LABELS.get(key, key)), _num(float(specs[key]))])
	return "\n".join(lines)


# The player's own tuning of a drone (the game's saved values over the stock ones): what an open-stats track flies.
static func own_specs(id: String) -> Dictionary:
	var out: Dictionary = vehicle_specs(id)
	var s: Node = settings()
	var saved: Variant = s.get("VEHICLE_SETTINGS") if s != null else null
	var mine: Variant = (saved as Dictionary).get(id) if saved is Dictionary else null
	if mine is Dictionary:
		for key: String in out:
			if (mine as Dictionary).get(key) is float or (mine as Dictionary).get(key) is int:
				out[key] = float(mine[key])
	return out


static func vehicle_specs(id: String) -> Dictionary:
	var out: Dictionary = {}
	var stock: Variant = vehicle(id).get("adjustable_settings", {})
	if stock is Dictionary:
		for key: String in SPEC_KEYS:
			if stock.has(key):
				out[key] = float(stock[key])
	return out


static func select_vehicle(id: String) -> void:
	var gs: Node = gamestate()
	if gs == null or str(gs.get("selected_vehicle_id")) == id or vehicle(id).is_empty():
		return
	var menu: Control = pause_menu()
	if menu != null and menu.has_method("pick_vehicle"):
		menu.call("pick_vehicle", id)
	else:
		gs.set("selected_vehicle_id", id)
	var p: Node3D = player()
	if p != null and p.has_method("reload_vehicle"):
		p.call("reload_vehicle")


# The player's Steam name, for the leader board rows.
static func pilot_name() -> String:
	var steam: Node = root().get_node_or_null("ZSteam")
	var pilot: String = str(steam.get("PERSONAL_NAME")) if steam != null and steam.get("PERSONAL_NAME") != null else ""
	return pilot if pilot.strip_edges() != "" else "Pilot"


# One of the race's own sounds ("GatePassed", "FinishPassed", "NewPB"), played the way the game's TrackHandler plays it.
static func race_sound(kind: String, pitch: float) -> void:
	var handler: Node = track_handler()
	var sound: AudioStreamPlayer = handler.get_node_or_null(kind) as AudioStreamPlayer if handler != null else null
	if sound == null:
		return
	var all: Node = settings()
	var volume: float = float(all.get("AUDIO_VOLUME")) if all != null and all.get("AUDIO_VOLUME") != null else 0.5
	sound.pitch_scale = pitch
	sound.volume_db = linear_to_db(maxf(volume * 2.0, 0.0001))
	sound.play()


static func osd(key: String, value: String) -> void:
	var gs: Node = gamestate()
	if gs == null:
		return
	var values: Variant = gs.get("OSD_VALUES")
	if values is Dictionary:
		values[key] = value


# Spawn transform for a drone standing at `pos` with its nose along the horizontal direction given by `yaw_deg`
# (0 = looking down -Z, counter-clockwise seen from above, like Node3D.rotation.y).
static func spawn_transform(pos: Vector3, yaw_deg: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)


static func vec3(a: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func arr3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	return JSON.parse_string(text)


# The mod's folder of the player, user://racemod: "My Tracks" is all there is to see in it, one file a track. Times, settings,
# ghosts and drafts are in the hidden folder beside it (owner 2026-12-25: "only show the my tracks folder and hide everything
# else"). What an earlier version kept in other places moves there once.
const USER_ROOT: String = "user://racemod"
const TRACKS_DIR: String = "user://racemod/My Tracks"
const DATA_DIR: String = "user://racemod/data"


static func tidy_user_folder() -> void:
	for dir: String in [TRACKS_DIR, DATA_DIR]:
		DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.set_hidden_attribute(DATA_DIR, true)
	var old: String = USER_ROOT.path_join("tracks")
	for file: String in DirAccess.get_files_at(old) if DirAccess.dir_exists_absolute(old) else PackedStringArray():
		_move(old.path_join(file), TRACKS_DIR.path_join(file))
	for gone: String in [old, USER_ROOT.path_join("exports")]:      # empty: not needed any more
		if DirAccess.dir_exists_absolute(gone) and DirAccess.get_files_at(gone).is_empty() and DirAccess.get_directories_at(gone).is_empty():
			DirAccess.remove_absolute(gone)
	for part: String in DirAccess.get_files_at(USER_ROOT) + DirAccess.get_directories_at(USER_ROOT):
		if part != TRACKS_DIR.get_file() and part != DATA_DIR.get_file():
			_move(USER_ROOT.path_join(part), DATA_DIR.path_join(part))


static func _move(from: String, to: String) -> void:
	if not FileAccess.file_exists(to) and not DirAccess.dir_exists_absolute(to):
		DirAccess.rename_absolute(from, to)


static func write_json(path: String, data: Variant) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true

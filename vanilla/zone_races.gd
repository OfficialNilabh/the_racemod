extends Node
# Tracks exported from The Zone race mod, for the game WITHOUT the mod. Every .json in the folder "races" next to this
# file shows up on the game's own Racing page of its map and is flown with the game's own gates, laps and clock; the
# rest of the file (gate models, flags, racing line) is for the mod and is left alone. The game takes its races only
# from its server, this just adds the files to that list. Your times on them stay on this PC. override.cfg starts it:
#     [autoload]
#     ZRaces="*res://mods/zone_races.gd"
# With the full race mod installed it does nothing: put track files into the mod's My Tracks folder there.

const FOLDER: String = "mods/races"
const TIMES: String = "user://zone_races_times.json"
const GATES: Array = ["base_gate", "gp_gate", "custom_gate"]


# One exported file as the race record the game works with. {} when it is not one.
static func read_race(path: String, kept: Dictionary) -> Dictionary:
	var file: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (file is Dictionary) or not (file.get("data") is Dictionary) or not (file["data"].get("gates") is Array):
		return {}
	var data: Dictionary = file["data"]
	if not _nine(data.get("spawn_point")) or (data["gates"] as Array).size() < 2:
		return {}
	for g: Variant in data["gates"]:
		if not (g is Dictionary) or not (g.get("type") in GATES) or not _nine(g.get("transform")):
			return {}
	var title: String = str(file.get("name", path.get_file().get_basename()))
	# A track that was changed starts with an empty board.
	var key: String = title + " " + JSON.stringify([data["gates"], file.get("laps")]).md5_text().left(8)
	var times: Array = kept.get(key, []) if kept.get(key) is Array else []
	return {"id": -1 - absi(hash(key)), "key": key, "name": title, "map_id": str(file.get("map_id", "")), "laps": clampi(int(file.get("laps", 1)), 1, 50),
			"vehicle_id": str(file.get("vehicle_id", "")), "hidden": false, "medals": [], "world_record": null, "times": times,
			"personal_best": {"time_ms": int(times[0])} if not times.is_empty() else null, "data": data}


static func _nine(v: Variant) -> bool:
	return v is Array and v.size() == 9 and v.all(func(x: Variant) -> bool: return (x is float or x is int) and is_finite(x) and absf(x) < 20000.0)


class Api extends z_api:
	var races: Callable                      # map id -> Array of race records
	var keep: Callable                       # race record: its times changed

	func _ours(id: int) -> Dictionary:
		for r: Dictionary in races.call(""):
			if r["id"] == id:
				return r
		return {}

	func get_race_tracks(map_id: String, include_hidden: String, callback: Callable):
		var ours: Array = races.call(map_id)
		if ours.is_empty():
			return super(map_id, include_hidden, callback)
		callback.call(null, ours)
		super(map_id, include_hidden, func(err: Variant, list: Variant) -> void:
			if err == null and list is Array and not (list as Array).is_empty():
				callback.call(null, merged(ours, list)))
		return OK

	# A race that is on the server too shows up once, as the server's: that one has the online leaderboard.
	static func merged(ours: Array, list: Array) -> Array:
		var rest: Array = list.duplicate()
		var out: Array = []
		for r: Dictionary in ours:
			var twin: Array = rest.filter(func(s: Variant) -> bool: return _same(r, s))
			out.append(r if twin.is_empty() else twin[0])
			if not twin.is_empty():
				rest.erase(twin[0])
		return out + rest

	static func _same(a: Dictionary, b: Variant) -> bool:
		if not (b is Dictionary) or str(b.get("name")) != a["name"] or not (b.get("data") is Dictionary) or not (b["data"].get("gates") is Array) \
				or int(b.get("laps", 0)) != int(a["laps"]) or (b["data"]["gates"] as Array).size() != (a["data"]["gates"] as Array).size():
			return false
		for i: int in (a["data"]["gates"] as Array).size():
			var g: Dictionary = a["data"]["gates"][i]
			var h: Variant = b["data"]["gates"][i]
			if not (h is Dictionary) or h.get("type") != g["type"] or not (h.get("transform") is Array) or (h["transform"] as Array).size() != 9:
				return false
			for k: int in 9:
				if absf(float(g["transform"][k]) - float(h["transform"][k])) > 0.02:
					return false
		return true

	func get_leaderboard(track_id: int, run_type: String, callback: Callable):
		var r: Dictionary = _ours(track_id)
		if r.is_empty():
			return super(track_id, run_type, callback)
		var rows: Array = []
		for ms: Variant in r["times"]:
			rows.append({"rank": rows.size() + 1, "name": "You", "time_ms": int(ms)})
		callback.call(null, rows)
		return OK

	func post_race_run(track_id: int, data, callback: Callable):
		var r: Dictionary = _ours(track_id)
		if r.is_empty():
			return super(track_id, data, callback)
		if not data["is_dnf"]:
			var times: Array = r["times"]
			times.append(int(data["time_ms"]))
			times.sort()
			times.resize(mini(times.size(), 10))
			r["personal_best"] = {"time_ms": times[0]}
			keep.call(r)
		return OK


var _races: Array = []
var _seen: String = ""
var _times: Dictionary = {}


func _ready() -> void:
	var kept: Variant = JSON.parse_string(FileAccess.get_file_as_string(TIMES)) if FileAccess.file_exists(TIMES) else null
	_times = kept if kept is Dictionary else {}
	get_tree().node_added.connect(_on_node)


# The races for one map ("" = all). The folder is read again when a file in it changed.
func _list(map_id: String) -> Array:
	var dir: String = OS.get_executable_path().get_base_dir().path_join(FOLDER)
	var files: Array = Array(DirAccess.get_files_at(dir)).filter(func(f: String) -> bool: return f.get_extension().to_lower() == "json")
	files.sort()
	var seen: String = "|".join(files.map(func(f: String) -> String: return f + str(FileAccess.get_modified_time(dir.path_join(f)))))
	if seen != _seen:
		_seen = seen
		_races.clear()
		for f: String in files:
			var r: Dictionary = read_race(dir.path_join(f), _times)
			if r.is_empty():
				push_warning("[zone races] %s is not a track exported from the race mod 1.0 or newer" % f)
			elif not _races.any(func(q: Dictionary) -> bool: return q["id"] == r["id"]):
				_races.append(r)
	if map_id == "":
		return _races
	# A map from the game's map list has its number behind the name: the_racemod-1071.
	return _races.filter(func(r: Dictionary) -> bool: return map_id == r["map_id"] or map_id.begins_with(str(r["map_id"]) + "-"))


func _keep(r: Dictionary) -> void:
	_times[r["key"]] = r["times"]
	var f: FileAccess = FileAccess.open(TIMES, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_times, "\t"))
		f.close()


# The three places of the game that ask its server about races: the list, the page of one race, and the race itself.
func _on_node(node: Node) -> void:
	if node.get_script() == null or not (node.has_method("load_tracks") or node.has_method("load_dynamic_track")) or not ("api" in node):
		return
	if get_node_or_null("/root/ZRaceMod/Mod") != null:
		return
	var api: Api = Api.new()
	api.races = _list
	api.keep = _keep
	node.set("api", api)

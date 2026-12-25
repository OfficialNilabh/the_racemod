extends Node
# Sharing own tracks: one visible folder "My Tracks", a file dropped in shows up by itself, and no file gets a leaderboard or
# takes the place of a shipped track (owner 2026-12-25). In the clean copy, with its own user data:
#   python tools/clean_run.py --run share --mode share --script test/probe_share.gd
const ROOT: String = "user://racemod/"
const MINE: String = "user://racemod/My Tracks/"
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var fails: int = 0
var mod: Node
var gs: Node
var tracks: RefCounted
var page: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	if not OS.get_user_data_dir().contains("clean_appdata"):      # it empties the folder: never the owner's own
		_log("FAIL  not the clean copy: nothing done")
		get_tree().quit()
		return
	_old_layout()
	_run.call_deferred()


func _process(_d: float) -> void:
	Engine.max_fps = 90


func _log(t: String) -> void:
	_lines.append(t)
	print("[share] ", t)
	_write(OUT + "log_share.txt", "\n".join(_lines))


func _check(ok: bool, what: String) -> void:
	fails += 0 if ok else 1
	_log(("ok    " if ok else "FAIL  ") + what)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.9)


func _clear(dir: String) -> void:
	for d: String in DirAccess.get_directories_at(dir):
		_clear(dir.path_join(d))
		DirAccess.remove_absolute(dir.path_join(d))
	for f: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))


# The folder as a version before this one left it.
func _old_layout() -> void:
	_clear("user://racemod/data")      # hidden: not in the list of folders
	DirAccess.remove_absolute("user://racemod/data")
	_clear("user://racemod")
	var own: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/vanilla/races/Sabbath Slalom - Beginner.json"))
	for k: String in ["data", "map_id", "vehicle_id", "author_time_ms", "series"]:
		own.erase(k)
	own["id"] = "user_1700000000_0001"
	own["name"] = "Old one"
	_write(ROOT + "tracks/user_1700000000_0001.json", JSON.stringify(own, "\t"))
	_write(ROOT + "prefs.json", JSON.stringify({"favorites": ["user_1700000000_0001"], "zone": "large", "leaderboards": true}))
	_write(ROOT + "times.json", JSON.stringify({"builtin_mambo_two_towers_beginner": [{"time_ms": 9000, "laps": 1, "pilot": "Me", "date": "2026-12-25 12:00", "splits": []}]}))
	_write(ROOT + "ghosts/x.ghost", "x")
	_write(ROOT + "exports/an old export.json", "{}")
	_write(ROOT + "ai_lines/y.bin", "y")


func _hidden(path: String) -> bool:
	return FileAccess.get_hidden_attribute(path)


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	gs = get_tree().root.get_node("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(2.0)
	tracks = mod.get("tracks")
	page = mod.get("page")
	_log("folder: %s  %s" % [DirAccess.get_directories_at("user://racemod"), DirAccess.get_files_at("user://racemod")])
	_check(Array(DirAccess.get_directories_at("user://racemod")) == ["My Tracks"], "only My Tracks is to be seen (hidden folders are not listed)")
	_check(DirAccess.get_files_at("user://racemod").is_empty(), "no loose files beside them")
	_check(_hidden("user://racemod/data") and not _hidden("user://racemod/My Tracks"), "data is hidden, My Tracks is not")
	_check(not (tracks.call("get_track", "user_1700000000_0001") as Dictionary).is_empty(), "the track of the earlier version is there")
	_check(int(tracks.call("best_ms", "builtin_mambo_two_towers_beginner")) == 9000, "its times too")
	_check((tracks.get("prefs") as Dictionary).get("favorites") == ["user_1700000000_0001"], "its settings too")
	_check(FileAccess.file_exists("user://racemod/data/ghosts/x.ghost"), "its ghosts too")
	gs.call("set_paused", true)
	await _wait(0.5)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	# ---- shared: the file carries the track's name and runs in both games
	mod.call("select_track", "user_1700000000_0001")
	await _wait(0.5)
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.4)
	_check((page.get("_export") as Control).visible, "Share is there for an own track")
	var t: Dictionary = (tracks.call("get_track", "user_1700000000_0001") as Dictionary).duplicate(true)
	_check(bool(tracks.call("save_user_track", t)), "saved")
	_log("files: %s" % [DirAccess.get_files_at(MINE)])
	_check(Array(DirAccess.get_files_at(MINE)) == ["Old one.json"], "its file is named after it, the old file is gone")
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MINE + "Old one.json"))
	_check(file.has("items") and file.has("map_id") and (file["data"]["gates"] as Array).size() > 3, "the file has the track for both games (%d gates)" % (file["data"]["gates"] as Array).size())
	t = (tracks.call("get_track", "user_1700000000_0001") as Dictionary).duplicate(true)
	t["name"] = "New name?"
	tracks.call("save_user_track", t)
	_check(Array(DirAccess.get_files_at(MINE)) == ["New name_.json"], "renamed: the file goes with it %s" % [DirAccess.get_files_at(MINE)])
	_check(str(tracks.get("news")) == "", "own saves are no news")
	mod.call("select_track", "builtin_mambo_two_towers_beginner")
	await _wait(0.6)
	_check(not (page.get("_export") as Control).visible, "no Share on a shipped track")
	# ---- another player's file dropped in while the page is open
	var other: Dictionary = file.duplicate(true)
	other["id"] = "user_1711111111_2222"
	other["name"] = "From a friend"
	other["author"] = "Friend"
	_write(MINE + "From a friend.json", JSON.stringify(other, "\t"))
	await _wait(2.6)
	_check(not (tracks.call("get_track", "user_1711111111_2222") as Dictionary).is_empty(), "a friend's file shows up by itself")
	_check(str((page.get("_toast_label") as Label).text) == "New in My tracks: From a friend", "and is announced (%s)" % (page.get("_toast_label") as Label).text)
	page.call("_series_pressed", "My tracks")
	await _wait(0.3)
	await _shot("friend")
	# ---- files that try to pass for shipped tracks
	var n0: int = tracks.call("tracks_in_series", "Mambo").size()
	var k: int = 0
	for id: String in ["builtin_mambo_two_towers_beginner", "builtin_mambo_two_towers_beginner~mirror", "builtin_mambo_two_towers_beginner@12345678", "builtin_new_official", "x|y"]:
		var fake: Dictionary = other.duplicate(true)
		fake["id"] = id
		fake["name"] = "Fake %d" % k
		fake["builtin"] = true
		fake["series"] = "Mambo"
		fake["order"] = 0
		_write(MINE + "fake%d.json" % k, JSON.stringify(fake))
		k += 1
	await _wait(2.6)
	_check(tracks.call("tracks_in_series", "Mambo").size() == n0, "Mambo has the same %d tracks" % n0)
	_check(tracks.call("tracks_in_series", "My tracks").size() == 7, "all are in My tracks (%d)" % tracks.call("tracks_in_series", "My tracks").size())
	_check(str((tracks.call("get_track", "builtin_mambo_two_towers_beginner") as Dictionary)["name"]) == "Two Towers - Beginner", "the shipped track is still itself")
	var before: String = JSON.stringify(tracks.get("_times"))
	for own: Dictionary in tracks.call("tracks_in_series", "My tracks"):
		var id2: String = str(own["id"])
		_check(not bool(tracks.call("ranked", own)), "%s (%s): practice only" % [own["name"], id2])
		mod.call("select_track", id2)
		await _wait(0.2)
		mod.call("race_finished", id2, 1000, [])
		mod.call("race_finished", id2 + "~mirror", 1000, [])
		tracks.call("add_record", id2, 1000, 1, [])
	_check(JSON.stringify(tracks.get("_times")) == before, "finishing them leaves the leaderboards as they were")
	# ---- no track at all
	_write(MINE + "shopping.json", "{\"milk\": 2}")
	_write(MINE + "notes.txt", "hello")
	await _wait(2.6)
	_check((page.get("_toast_label") as Label).text == "shopping.json is not a track of this map", "a wrong file is told (%s)" % (page.get("_toast_label") as Label).text)
	_check(tracks.call("tracks_in_series", "My tracks").size() == 7, "and changes nothing")
	# ---- the builder's Share tab
	mod.call("select_track", "user_1711111111_2222")
	mod.call("open_editor", false, "user_1711111111_2222", "", "", true)
	await _wait(1.5)
	var editor: Control = mod.get("editor")
	editor.set("selected", -1)
	editor.set("_home_tab", "share")
	editor.call("_refresh_selection")
	await _wait(0.4)
	await _shot("share_tab")
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	_log("DONE, %d failed" % fails)
	_clear("user://racemod")
	_write(OUT + "done_share.json", "{\"fails\":%d}" % fails)
	get_tree().quit()

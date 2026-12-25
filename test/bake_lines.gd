extends Node
# Writes godot/racemod/map/lines.bin: the racing lines of all the mod's own tracks, plain and mirrored, as the game lays them out
# (guide.build_kept), so choosing a track does not have to work them out.  Again after every change to guide.gd, the tracks, the
# gates or the map; then build the pack once more:
#   bash tools/go.sh && python tools/qa_line_run.py --run lines --mode lines --script test/bake_lines.gd && bash tools/go.sh
var cfg: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(2.0)
	var tracks: RefCounted = mod.get("tracks")
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	var guide: Node3D = mod.get("course").get("guide")
	var script: Script = guide.get_script()
	script.set("keep_max", 2000)
	var before: int = int(guide.get("kept_hits"))
	(script.get("kept") as Dictionary).clear()
	script.set("keep_from", true)
	# Not from an older file.
	script.set("_lines_open", true)
	script.set("_lines_at", {})
	var n: int = 0
	for mirror: bool in [false, true]:
		(tracks.get("prefs") as Dictionary)["mirror"] = mirror
		for t: Dictionary in tracks.call("all_tracks"):
			if not bool(t.get("builtin", false)):
				continue
			mod.call("select_track", str(t["id"]))
			n += 1
			await get_tree().process_frame
			await get_tree().process_frame
	var out: String = "D:/ClaudeProjects/zone-racemod/godot/racemod/map/lines.bin"
	var written: int = script.call("write_kept", out)
	var f: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_lines.json" % cfg["run"], FileAccess.WRITE)
	f.store_string(JSON.stringify({"shown": n, "lines": written, "from_before": int(guide.get("kept_hits")) - before, "bytes": FileAccess.get_file_as_bytes(out).size()}))
	f.close()
	get_tree().quit()

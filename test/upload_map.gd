extends Node
# Uploads the race map with the game's own upload page (title screen > custom maps > the_racemod > Upload), as the player would.
# Only by the owner's word (2026-12-25: "upload the map").  Each run makes a new entry on the game's server, so it runs once:
#   python tools/qa_line_run.py --run upload --mode upload --script test/upload_map.gd --timeout 7000
# With "only" = look it stops before the button.
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	_run.call_deferred()

# No more frames than needed: the PC went down under full load on 2026-12-25.
func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	var f: FileAccess = FileAccess.open(OUT + "log_upload.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(OUT + label + ".jpg", 0.88)

func _finish(res: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(OUT + "done_upload.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(res))
	f.close()
	_log("DONE " + JSON.stringify(res))
	get_tree().quit()

func _find(node: Node, script_end: String) -> Node:
	var s: Script = node.get_script()
	if s != null and s.resource_path.ends_with(script_end) and (not node is CanvasItem or (node as CanvasItem).is_visible_in_tree()):
		return node
	for c: Node in node.get_children():
		var hit: Node = _find(c, script_end)
		if hit != null:
			return hit
	return null

func _run() -> void:
	await _wait(4.0)
	get_tree().root.get_node("ZGamestate").set("selected_custom_map_name", "the_racemod")
	var scene: Node = get_tree().current_scene
	scene.call("_go", "offline")
	await _wait(3.0)
	await _shot("maps")
	scene.call("_go", "upload")
	await _wait(2.5)
	var page: Node = _find(get_tree().root, "custom_map_upload.gd")
	if page == null:
		await _shot("no_page")
		_finish({"error": "upload page not found"})
		return
	var status: Label = page.get_node("%StatusLabel") as Label
	_log("page: name %s, file %s, button off %s" % [page.get_node("%MapNameInput").get("text"), page.get_node("%FileInfo").get("text"), page.get_node("%UploadButton").get("disabled")])
	await _shot("page")
	if str(cfg.get("only", "")) == "look" or bool(page.get_node("%UploadButton").get("disabled")):
		_finish({"looked": true})
		return
	(page.get_node("%UploadButton") as BaseButton).pressed.emit()
	var last: String = ""
	var quiet: float = 0.0
	while quiet < 900.0:
		await _wait(1.0)
		quiet += 1.0
		if status.text != last:
			last = status.text
			quiet = 0.0
			_log(last)
		if last.begins_with("Upload complete") or (not bool(page.get("_uploading")) and last != ""):
			break
	await _wait(1.0)
	await _shot("end")
	_finish({"status": last, "id": str(page.get("map_id"))})

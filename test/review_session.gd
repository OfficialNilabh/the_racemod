extends Node
# Line review session (owner 2026-12-17: "send me a ref ... open it in the game in edit mode so i can make the change,
# after i make the change ill type done and we move on to the next track"). Loads the race mod's map, then whenever
# user://racemod/data/review_open.txt names another track it opens that track in the editor (as its "_Edit" copy, line tool
# selected). It never saves anything itself; an unsaved editor is never closed. State goes to review_state.json.
# Installed for one launch by tools/review_session.ps1 (which puts override.cfg back as soon as this has loaded).

const OPEN: String = "user://racemod/data/review_open.txt"
const STATE: String = "user://racemod/data/review_state.json"

var _mod: Node
var _gs: Node
var _shown: String = ""
var _note: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[review] session loaded")
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _run() -> void:
	await _wait(2.0)
	_gs = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	_mod = boot.get_node_or_null("Mod") if boot != null else null
	if _mod == null or _gs == null:
		_state("mod not loaded")
		return
	_gs.set("selected_map_id", "5")
	_gs.set("selected_custom_map_name", "the_racemod")
	_gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(_mod.get("_attached_to")) == 0 and waited < 180.0:
		await _wait(0.5)
		waited += 0.5
	if int(_mod.get("_attached_to")) == 0:
		_state("map did not load")
		return
	await _wait(2.0)
	_state("ready")
	while true:
		await _wait(0.5)
		await _poll()


func _poll() -> void:
	if int(_mod.get("_attached_to")) == 0:
		return
	# "<track id>" or "<track id> smooth" (then the editor's Smooth line runs once after opening; Ctrl+Z undoes it).
	var words: PackedStringArray = (FileAccess.get_file_as_string(OPEN).strip_edges() if FileAccess.file_exists(OPEN) else "").split(" ", false)
	var want: String = words[0] if words.size() > 0 else ""
	var smooth: bool = words.has("smooth")
	var editor: Control = _mod.get("editor")
	if want == "" or want == _shown:
		_state(_note)
		return
	if editor != null and editor.visible and bool(editor.get("dirty")):
		_state("unsaved changes in the editor: not switching")
		return
	var t: Dictionary = (_mod.get("tracks") as RefCounted).call("get_track", want)
	if t.is_empty():
		_state("no track " + want)
		_shown = want
		return
	if editor != null and editor.visible:
		_mod.call("close_editor", "", false)
		await _wait(0.8)
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	_gs.call("set_paused", true)
	await _wait(0.4)
	pause.call("open_page", "Racing")
	await _wait(0.4)
	_mod.call("select_zone", str(t.get("zone", "large")))
	_mod.call("select_track", want)
	await _wait(0.8)
	_mod.call("open_editor", false, want)
	await _wait(1.2)
	editor = _mod.get("editor")
	if editor != null and editor.has_method("set_tool"):
		editor.call("set_tool", "line")
	if smooth and editor != null and editor.has_method("_line_smooth_all"):
		await _wait(0.6)
		editor.call("_line_smooth_all")
		print("[review] smoothed ", want)
	_shown = want
	_note = "editing " + want
	_state(_note)
	print("[review] opened ", want)


func _state(text: String) -> void:
	var editor: Control = _mod.get("editor") if _mod != null else null
	var data: Dictionary = {"note": text, "shown": _shown,
			"editor_open": editor != null and editor.visible,
			"dirty": editor != null and editor.visible and bool(editor.get("dirty")),
			"time": Time.get_datetime_string_from_system()}
	var f: FileAccess = FileAccess.open(STATE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

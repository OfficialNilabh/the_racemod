extends Node
# In-game check of the 2026-12-18 browser work: the "Track styles" header, the style organisers in the series column,
# Favorites (in memory only: prefs are restored and never saved), and one fixed browser size whatever the list holds.
# Also selects a few new tracks (style + RaceGOW) for a look. Shots + log in test/shots_browser1218/.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_browser1218/"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()

func _log(text: String) -> void:
	_lines.append(text)
	print("[probe] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)
	_log("shot %02d %s" % [_n, label])

func _popup_rect(page: Control) -> String:
	var p: Control = page.get("_track_popup")
	return "popup %s  list %s  series %s" % [p.get_global_rect(), (page.get("_scroll") as Control).size, (page.get("_sort_scroll") as Control).size]

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	var mod: Node = boot.get_node_or_null("Mod") if boot != null else null
	if mod == null or gs == null:
		_log("FAIL mod not loaded")
		get_tree().quit()
		return
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	if int(mod.get("_attached_to")) == 0:
		_log("FAIL not attached")
		get_tree().quit()
		return
	await _wait(2.0)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var page: Control = mod.get("page")
	var tracks: RefCounted = mod.get("tracks")
	var prefs: Dictionary = tracks.get("prefs")
	var saved_favs: Variant = prefs.get("favorites", null)
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	await _wait(1.5)
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.6)
	_log("all: " + _popup_rect(page))
	await _shot("browser_all")
	# The series column: the header and the style organisers under it.
	var sort_box: Control = page.get("_sort_box")
	var names: PackedStringArray = PackedStringArray()
	for c: Node in sort_box.get_children():
		names.append((c as Label).text if c is Label else ((c as Button).text if c is Button else c.name))
	_log("series column: " + " | ".join(names))
	(page.get("_sort_scroll") as ScrollContainer).scroll_vertical = 100000
	await _wait(0.4)
	await _shot("series_column_bottom")
	var orgs: Array = []
	for t: Dictionary in tracks.all_tracks():
		if str(t.get("style", "")) != "":
			var o: String = str(page.call("_split_series", tracks.series_of(t))[0])
			if not orgs.has(o):
				orgs.append(o)
	_log("style organisers: %s" % [orgs])
	for o: String in orgs + ["Mambo"]:
		page.call("_series_pressed", o)
		await _wait(0.5)
		_log("%s: %s  rows %d" % [o, _popup_rect(page), (page.get("_rows") as Dictionary).size()])
		await _shot("browser_" + o.to_lower().replace(" ", "_"))
	page.call("_series_pressed", "RaceGOW")
	await _wait(0.5)
	var rg: PackedStringArray = PackedStringArray()
	for t: Dictionary in page.call("listed_tracks"):
		rg.append(str(t.get("name")))
	_log("RaceGOW order: " + " | ".join(rg))
	_log("RaceGOW: " + _popup_rect(page))
	await _shot("browser_racegow")
	# Favorites: empty, then two starred (in memory), the star buttons, then restored.
	prefs["favorites"] = []
	page.call("_series_pressed", "Favorites")
	await _wait(0.5)
	_log("favorites empty: " + _popup_rect(page))
	await _shot("favorites_empty")
	prefs["favorites"] = ["builtin_racegow_2026_s6t1", "builtin_multigp_gq_2026"]
	page.call("refresh")
	await _wait(0.5)
	_log("favorites two: rows %s  %s" % [(page.get("_rows") as Dictionary).keys(), _popup_rect(page)])
	await _shot("favorites_two")
	if saved_favs == null:
		prefs.erase("favorites")
	else:
		prefs["favorites"] = saved_favs
	page.call("_all_pressed")
	await _wait(0.4)
	page.call("close_drawer")
	# A look at a few of the new tracks.
	for id: String in ["builtin_mambo_two_towers_beginner", "builtin_racegow_2026_s6t3", "builtin_multigp_gq_2025_spring", "builtin_racegow_2025_s5t1", "builtin_multigp_gq_2026"]:
		mod.call("select_track", id)
		await _wait(2.5)
		var g: Node3D = (mod.get("course") as Node3D).get("guide")
		_log("%s warnings %s" % [id, g.get("warnings")])
		await _shot(id.replace("builtin_", ""))
	_log("favorites restored: %s" % [prefs.get("favorites", null)])
	_log("DONE")
	get_tree().quit()

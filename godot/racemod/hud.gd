extends CanvasLayer
# Split times on screen while a race is flown (owner 2026-12-16: "splits should be visible in game when racing").
# A small panel in the top right corner: the last gates passed, the time each leg took and how far the run is ahead (-)
# or behind (+) the best run at that gate. Hidden in the menu, in free flight and by the Splits switch.
# Top left: the drone the track locks, with its weight and thrust (owner 2026-12-17: "the player should be able to see
# the drone stats on the top left as weight and thrust"). Shown whenever a race is flown.

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Icons = preload("res://racemod/icons.gd")
const GOLD: Color = Color(1.0, 0.84, 0.2)

const ROWS: int = 6
const GOOD: Color = Color(0.35, 1.0, 0.5)
const BAD: Color = Color(1.0, 0.38, 0.32)
const DIM: Color = Color(0.72, 0.76, 0.84)

var main: Node
var _panel: PanelContainer
var _title: Label
var _rows: VBoxContainer
var _key: String = ""
var _drone_panel: PanelContainer
var _drone_name: Label
var _rank_icon: TextureRect
var _rank_label: Label
var _drone_stats: Label
var _drone_key: String = ""
var _keys: PanelContainer


func _init() -> void:
	name = "ZRSplitsHud"
	layer = 5


func setup(p_main: Node) -> void:
	main = p_main
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.62), 8, Color(1, 1, 1, 0.08), 1, 10))
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Top right, out of the middle of the view (owner 2026-12-17: "move the splits to the top when in game instead
	# of the center"); the game's own timer and frame graph sit top centre.
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.offset_right = -24
	_panel.offset_left = -24
	_panel.offset_top = 24
	_panel.offset_bottom = 24
	_panel.custom_minimum_size = Vector2(250, 0)
	add_child(_panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_title = UI.label("SPLITS", &"", 15, UI.ACCENT)
	box.add_child(_title)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_rows)
	_drone_panel = PanelContainer.new()
	_drone_panel.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.62), 8, Color(1, 1, 1, 0.08), 1, 10))
	_drone_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drone_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_drone_panel.offset_left = 24
	_drone_panel.offset_top = 24
	add_child(_drone_panel)
	var dbox: VBoxContainer = VBoxContainer.new()
	dbox.add_theme_constant_override("separation", 3)
	dbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drone_panel.add_child(dbox)
	var rank: HBoxContainer = HBoxContainer.new()
	rank.add_theme_constant_override("separation", 6)
	rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dbox.add_child(rank)
	_rank_icon = TextureRect.new()
	_rank_icon.texture = Icons.get_icon("crown", 18)
	_rank_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_rank_icon.custom_minimum_size = Vector2(20, 20)
	_rank_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank.add_child(_rank_icon)
	_rank_label = UI.label("", &"", 15)
	rank.add_child(_rank_label)
	_drone_name = UI.label("", &"", 15, UI.ACCENT)
	dbox.add_child(_drone_name)
	_drone_stats = UI.label("", &"", 15, Color(1, 1, 1))
	dbox.add_child(_drone_stats)
	# Bottom centre, only while a test flight out of the builder is flown (owner 2026-12-25: "there should also be a
	# button prompt for how to exit fly from here").
	_keys = PanelContainer.new()
	_keys.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.62), 8, Color(1, 1, 1, 0.08), 1, 8))
	_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keys.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_keys.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_keys.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_keys.offset_top = -24
	_keys.offset_bottom = -24
	_keys.visible = false
	add_child(_keys)
	var kbox: HBoxContainer = HBoxContainer.new()
	kbox.add_theme_constant_override("separation", 20)
	kbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keys.add_child(kbox)
	for k: Array in [["B", "Back to the builder"], ["R", "Start again"], ["Esc", "Menu"]]:
		kbox.add_child(_key_hint(str(k[0]), str(k[1])))
	visible = false


# A key drawn as a key cap with what it does beside it.
func _key_hint(cap: String, text: String) -> HBoxContainer:
	var pair: HBoxContainer = HBoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var face: PanelContainer = PanelContainer.new()
	var look: StyleBoxFlat = UI.flat(Color(0.93, 0.94, 0.97), 5, Color(0.55, 0.58, 0.66), 0, 0)
	look.border_width_bottom = 3
	look.content_margin_left = 8
	look.content_margin_right = 8
	look.content_margin_bottom = 2
	face.add_theme_stylebox_override("panel", look)
	face.custom_minimum_size = Vector2(30, 28)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var letter: Label = UI.label(cap, &"", 16, Color(0.07, 0.08, 0.11))
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	face.add_child(letter)
	pair.add_child(face)
	pair.add_child(UI.label(text, &"", 16, Color(1, 1, 1)))
	return pair


func _process(_delta: float) -> void:
	if main == null or main.course == null or not is_instance_valid(main.course):
		visible = false
		return
	var laps: Node = main.laps if main.laps != null and is_instance_valid(main.laps) else null
	# The game's replay (laps.gd): the panel shows the replayed run at the playhead.
	if laps != null and laps.in_replay():
		var st: Dictionary = laps.replay_state
		visible = not (st.get("run", {}) as Dictionary).is_empty()
		_drone_panel.visible = false
		_keys.visible = false
		_drone_key = ""
		_place_panel(true)
		if visible:
			_panel.visible = true
			_replay_rows(laps, st)
		return
	_place_panel(false)
	_drone_panel.visible = true
	var handler: Node = Game.track_handler()
	var id: String = main.shown_id()
	var loaded: String = str(handler.call("loaded_track_id")) if handler != null and bool(handler.call("has_track")) else ""
	var section: bool = laps != null and laps.section_active()
	var racing: bool = loaded != "" and (loaded == id or section)
	var show: bool = racing and not Game.is_paused()
	visible = show
	if not show:
		_key = ""
		_drone_key = ""
		return
	_show_drone()
	_keys.visible = main.testing()
	_panel.visible = bool(main.tracks.prefs.get("splits", true))
	if not _panel.visible:
		_key = ""
		return
	if section:
		var sec: Dictionary = laps.section
		var skey: String = "sec|%d|%d|%d" % [int(sec.get("count", 0)), int(sec.get("best", 0)), int(sec.get("from", 0))]
		if skey != _key:
			_key = skey
			_section_rows(sec)
		return
	var started: Variant = handler.get("_race_started_at")
	var timings: Array = (handler.get("_gate_timings") as Array) if started != null else []
	var records: Array = main.tracks.records(id) if main.tracks.race_locked(main.course.track) else []
	var lap_count: int = laps.session.size() if laps != null else 0
	var key: String = "%s|%d|%d|%d" % [id, timings.size(), records.size(), lap_count]
	if key == _key:
		return
	_key = key
	_rebuild(timings, records)
	if laps != null and laps.session_track == id:
		_lap_rows(laps, id)


func _rebuild(timings: Array, records: Array) -> void:
	UI.clear(_rows)
	var gates: int = maxi(main.course.checkpoints().size(), 1)
	var best: Array = records[0].get("splits", []) if not records.is_empty() else []
	var laps: int = int(main.course.track.get("laps", 3))
	if timings.size() < 2:
		_title.text = "SPLITS"
		_rows.add_child(UI.label("Through the start gate to start the clock" if timings.is_empty() else "Clock running", &"", 14, DIM))
		return
	var passed: int = timings.size() - 1
	_title.text = "SPLITS   lap %d / %d" % [mini(passed / gates + 1, laps), laps]
	for k: int in range(maxi(1, timings.size() - ROWS), timings.size()):
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var gate: int = k % gates
		var name_text: String = "Lap %d" % (k / gates) if gate == 0 else "Gate %d" % (gate + 1)
		var name_label: Label = UI.label(name_text, &"", 15, DIM)
		name_label.custom_minimum_size = Vector2(70, 0)
		line.add_child(name_label)
		var seg: Label = UI.label(UI.time_text(int(timings[k]) - int(timings[k - 1])), &"", 15, Color(1, 1, 1))
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(seg)
		var delta_label: Label = UI.label("", &"", 15)
		delta_label.custom_minimum_size = Vector2(62, 0)
		delta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if k < best.size():
			var delta: int = int(timings[k]) - int(best[k])
			delta_label.text = ("+" if delta > 0 else "-") + ("%.2f" % (absf(float(delta)) / 1000.0))
			delta_label.add_theme_color_override("font_color", BAD if delta > 0 else GOOD)
		line.add_child(delta_label)
		_rows.add_child(line)


# In the game's replay its side bar covers the top right: the panel moves to the top left (the drone panel is hidden
# there).
var _left: bool = false


func _place_panel(left: bool) -> void:
	if left == _left:
		return
	_left = left
	_key = ""
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT if left else Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = 24.0 if left else -24.0
	_panel.offset_right = 24.0 if left else -24.0
	_panel.offset_top = 24
	_panel.offset_bottom = 24


# ---- laps (owner 2026-12-19, sims' "lap history" and "best 3 consecutive laps")

const LAP_ROWS: int = 5


func _lap_rows(laps: Node, id: String) -> void:
	var sess: Array = laps.session
	if sess.is_empty():
		return
	_rows.add_child(HSeparator.new())
	var best: int = laps.session_best_lap()
	var kept: Dictionary = laps.stats(id)
	var head: HBoxContainer = _row_box()
	head.add_child(_cell("LAPS", 14, UI.ACCENT, 70, false))
	head.add_child(_cell("this session  %d" % sess.size(), 13, DIM, 0, true))
	_rows.add_child(head)
	for i: int in range(maxi(0, sess.size() - LAP_ROWS), sess.size()):
		var l: Dictionary = sess[i]
		var ms: int = int(l["ms"])
		var line: HBoxContainer = _row_box()
		var practice: bool = bool(l["assisted"])
		line.add_child(_cell("Lap %d" % (i + 1), 15, DIM, 70, false))
		line.add_child(_cell(UI.time_text(ms), 15, GOLD if ms == best and not practice else Color(1, 1, 1), 0, true))
		var d: String = "practice" if practice else ("best" if ms == best else "+%.2f" % (float(ms - best) / 1000.0))
		line.add_child(_cell(d, 13, DIM if practice else (GOOD if ms == best else BAD), 62, true))
		_rows.add_child(line)
	var b3: Array = laps.session_best_consecutive(3)
	var kb: Dictionary = kept.get("best_lap", {})
	var k3: Dictionary = kept.get("best3", {})
	_rows.add_child(_stat_line("Best lap", best, int(kb.get("ms", 0))))
	_rows.add_child(_stat_line("Best 3 in a row", int(b3[0]) if not b3.is_empty() else 0, int(k3.get("ms", 0))))


func _stat_line(title: String, session_ms: int, kept_ms: int) -> HBoxContainer:
	var line: HBoxContainer = _row_box()
	line.add_child(_cell(title, 14, DIM, 120, false))
	line.add_child(_cell(UI.time_text(session_ms) if session_ms > 0 else "-", 14, Color(1, 1, 1), 0, true))
	var rec: String = ("PB " + UI.time_text(kept_ms)) if kept_ms > 0 else ""
	line.add_child(_cell(rec, 13, GOLD, 92, true))
	return line


func _section_rows(sec: Dictionary) -> void:
	UI.clear(_rows)
	var n: int = maxi(main.course.checkpoints().size(), 1)
	_title.text = "SECTION   gate %d  >  gate %d" % [int(sec.get("from", 0)) + 1, int(sec.get("to", 0)) % n + 1]
	var last: int = int(sec.get("last", 0))
	if int(sec.get("count", 0)) == 0:
		_rows.add_child(UI.label("Through the first gate to start the clock.  R starts it over.", &"", 14, DIM))
	else:
		_rows.add_child(_stat_line("Last", last, 0))
		_rows.add_child(_stat_line("Best today", int(sec.get("session_best", 0)), int(sec.get("best", 0))))
		var runs: HBoxContainer = _row_box()
		runs.add_child(_cell("Runs", 14, DIM, 120, false))
		runs.add_child(_cell(str(int(sec.get("count", 0))), 14, Color(1, 1, 1), 0, true))
		_rows.add_child(runs)


func _replay_rows(laps: Node, st: Dictionary) -> void:
	var run: Dictionary = st.get("run", {})
	var p: int = int(st.get("passed", 0))
	var key: String = "rp|%s|%s|%d|%d" % [str(run.get("track", "")), str(run.get("start", 0.0)), p, int(laps.replay_run_time_s() * 10.0)]
	if key == _key:
		return
	_key = key
	UI.clear(_rows)
	var g: int = maxi(int(run.get("gates", 1)), 1)
	var total: int = maxi(int(run.get("laps", 1)), 1)
	var section: bool = str(run.get("track", "")).ends_with("#section")
	_title.text = "REPLAY   %s" % str(run.get("name", ""))
	var line: HBoxContainer = _row_box()
	line.add_child(_cell("Lap %d / %d" % [clampi(int(st.get("lap", 0)), 1, total), total] if not section else "Section", 15, DIM, 90, false))
	line.add_child(_cell("%.2f s" % laps.replay_run_time_s(), 18, Color(1, 1, 1), 0, true))
	_rows.add_child(line)
	if bool(run.get("assisted", false)):
		_rows.add_child(UI.label("practice run (back to gate used)", &"", 13, DIM))
	var splits: Array = st.get("splits", [])
	var records: Array = main.tracks.records(str(run.get("track", "")))
	var best: Array = records[0].get("splits", []) if not records.is_empty() else []
	for k: int in range(maxi(1, splits.size() - ROWS + 2), splits.size()):
		var row: HBoxContainer = _row_box()
		var gate: int = k % g
		row.add_child(_cell("Lap %d" % (k / g) if gate == 0 else "Gate %d" % (gate + 1), 15, DIM, 70, false))
		row.add_child(_cell(UI.time_text(int(splits[k]) - int(splits[k - 1])), 15, Color(1, 1, 1), 0, true))
		var dt: String = ""
		var col: Color = DIM
		if k < best.size():
			var delta: int = int(splits[k]) - int(best[k])
			dt = ("+" if delta > 0 else "-") + ("%.2f" % (absf(float(delta)) / 1000.0))
			col = BAD if delta > 0 else GOOD
		row.add_child(_cell(dt, 15, col, 62, true))
		_rows.add_child(row)
	var done: Array = laps.replay_laps()
	if not done.is_empty():
		_rows.add_child(HSeparator.new())
		for i: int in done.size():
			var lr: HBoxContainer = _row_box()
			lr.add_child(_cell("Lap %d" % (i + 1), 15, DIM, 70, false))
			lr.add_child(_cell(UI.time_text(int(done[i])), 15, Color(1, 1, 1), 0, true))
			_rows.add_child(lr)


func _row_box() -> HBoxContainer:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _cell(text: String, size: int, color: Color, width: float, right: bool) -> Label:
	var l: Label = UI.label(text, &"", size, color)
	if width > 0.0:
		l.custom_minimum_size = Vector2(width, 0)
	else:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


var _drone_stamp: Array = []


func _show_drone() -> void:
	# In flight the track, the drone and Ranked are all it depends on; the values are the player's own to change only in
	# the menu, and coming out of it clears the key.
	var stamp: Array = [main.shown_id(), main.course.guide.get("builds"), main.tracks.leaderboards_on(), Game.vehicle_id()]
	if _drone_key != "" and stamp == _drone_stamp:
		return
	_drone_stamp = stamp
	var locked: bool = main.tracks.race_locked(main.course.track)
	var drone: Dictionary = main.tracks.drone_of(main.course.track) if locked else {"vehicle": Game.vehicle_id()}
	var specs: Dictionary = drone.get("specs", {}) if locked else Game.own_specs(Game.vehicle_id())
	var ranked: bool = main.tracks.ranked(main.course.track)
	var key: String = "%s|%d|%d" % [str(drone.get("vehicle")), specs.hash(), 1 if ranked else 0]
	if key == _drone_key:
		return
	_drone_key = key
	var weight: float = float(specs.get("weight", 0.0))
	var thrust: float = float(specs.get("thrust", 0.0))
	# Ranked in gold with the crown, practice in grey (owner 2026-12-17: "make the UI reflect it").
	_rank_icon.visible = ranked
	_rank_icon.modulate = GOLD
	_rank_label.text = "RANKED" if ranked else "PRACTICE  ·  no times kept"
	_rank_label.add_theme_color_override("font_color", GOLD if ranked else DIM)
	_drone_panel.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.62), 8, Color(GOLD.r, GOLD.g, GOLD.b, 0.8) if ranked else Color(1, 1, 1, 0.08), 2 if ranked else 1, 10))
	# Ranked: the HUD's letters and borders gold; practice: the normal look.
	_panel.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.62), 8, Color(GOLD.r, GOLD.g, GOLD.b, 0.8) if ranked else Color(1, 1, 1, 0.08), 2 if ranked else 1, 10))
	_title.add_theme_color_override("font_color", GOLD if ranked else UI.ACCENT)
	_drone_name.add_theme_color_override("font_color", GOLD if ranked else UI.ACCENT)
	_drone_name.text = Game.vehicle_name(str(drone.get("vehicle", ""))).to_upper() + ("   (locked)" if locked else "   (open)")
	_drone_stats.text = "Weight  %s g     Thrust  %s g" % [Game._num(weight), Game._num(thrust)]
	if weight > 0.0:
		_drone_stats.text += "     T/W  %.1f" % (thrust / weight)

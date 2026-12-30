extends Control
# The mod's Racing page, laid over the pause menu to the right of its side bar. The screen is the live view of
# the level with the selected track standing in it; the controls keep to the edges:
#   bottom left   Sort (by size, or by series such as "MultiGP 2025") and, apart from it, the track selector
#                 between its previous / next buttons, the number of laps (owner 2026-12-30: "a 1 lap version for each
#                 track and a way to switch between 1 and 3 laps"), then Start race. Sort and the selector each open a
#                 small list right above themselves, so the view stays free;
#   top right     Leader Boards (always shown, crown on the leader) and under it the split stack: time at every
#                 gate of the best run against the latest one;
#   bottom right  the player's switches (racing line, path cones, ghost, mirror track) and Track Editor, which opens
#                 a chooser above itself: + New track, or a track from the list to edit (owner 2026-12-17: an edit
#                 is a copy named "<name>_Edit" by default, the original and its times stay as they are).

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Icons = preload("res://racemod/icons.gd")

const SIDE_NAV_WIDTH: float = 272.0
const BOARD_WIDTH: float = 440.0
const BOARD_ROWS: int = 10
const BAR_HEIGHT: float = 64.0
const EDGE: float = 24.0
# The game's side bar puts its Fly button 48 px down: the leaderboard's top lines up with it.
const TOP_EDGE: float = 48.0
const EDITOR_BUTTON_WIDTH: float = 300.0
const SORT_WIDTH: float = 250.0
const SELECTOR_MIN: float = 190.0       # below this, parts of the bar move into a row of their own above it
const SORT_POPUP_WIDTH: float = 300.0
const OWN_SERIES: String = "My tracks"  # = tracks.gd OWN_SERIES
# Owner 2026-12-18: "add a Mambo Category with 0 tracks ill add them myself"; 2026-12-25: "put all tracks > favorites >
# mambo first then list the other a-z and new category should always be at the bottom".
const PINNED_SERIES: String = "Mambo"
# The series column's Favorites row (owner 2026-12-18: "add in a way to favorite tracks"): the starred tracks, kept in
# prefs "favorites" (track ids).
const FAVORITES: String = "Favorites"
# The player's own categories (owner 2026-12-25: "add in a way to add in own sort category"): any track, shipped or own,
# in as many as they like. Kept in prefs "categories": [{"name": str, "tracks": [track ids]}]. In `_series` they carry
# this mark in front, so a category may be named like a series.
const CATEGORY: String = "@"
const POPUP_GAP: float = 8.0
const RANKED_TIP: String = "On: Ranked. Every track is raced locked to its drone and values, and times go on The Zone's online leaderboard under your Steam name.\nOff: practice. Any drone with your own tuning on every track; no times are kept."
const OWN_NOTE: String = "Your own and edited tracks are practice only: any drone, no leaderboard."
const GOLD: Color = UI.GOLD
const GOOD: Color = Color(0.35, 1.0, 0.5)
const BAD: Color = Color(1.0, 0.38, 0.32)
const ZONE_SUB: Dictionary = {"5inch": "5 inch", "micro": "2.5 - 3 inch", "whoop": "Tiny whoop", "diy": "Any"}

var _editor_extra: HBoxContainer
var main: Node

var _sort_button: Button
var _sort_box: VBoxContainer
var _sort_scroll: ScrollContainer
var _new_cat_box: VBoxContainer          # under the list: "New category", always in sight
var _editor_search: LineEdit
var _editor_current: VBoxContainer
var _selector: Button
var _sel_badge: Label
var _sel_title: Label
var _sel_hint: Label
var _sel_note: Label
var _track_popup: PanelContainer
var _list: VBoxContainer
var _scroll: ScrollContainer
var _rows: Dictionary = {}
var _laps_pick: PanelContainer
var _bar: HBoxContainer
var _upper: HBoxContainer                 # in a small window: what the bar has no room for
var _bar_gap: Control
var _next: Button
var _has_laps: bool = false
var _laps_buttons: Array = []       # one per number of laps, fewest first; meta "laps"
var _builder_back: Button
var _cat_menu: PopupMenu            # the categories a track is in / rename and delete of a category
var _cat_menu_for: Array = []       # ["track", id] or ["category", name]
var _cat_naming: Array = []         # [] = no name asked for, else [old name or "", track id to put in or ""]
var _start: Button
var _delete: Button
var _export: Button
var _status: Label
var _toggles: Dictionary = {}
var _toast: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _board: PanelContainer
var _board_list: VBoxContainer
var _board_title: Label
var _board_drone: Label
var _splits_panel: PanelContainer
var _splits_list: VBoxContainer
var _splits_scroll: ScrollContainer
var _laps_panel: PanelContainer
var _laps_best: Label
var _laps_b3: Label
var _laps_session: Label
var _sec_from: SpinBox
var _sec_to: SpinBox
var _editor_button: Button
var _editor_popup: PanelContainer
var _editor_list: VBoxContainer
var _editor_scroll: ScrollContainer
var _solid: Array = []
var _board_crown: TextureRect
var _board_fire: ColorRect
const CROWN_FIRE: Shader = preload("res://racemod/crown_fire.gdshader")
const CROWN_GLINT: Shader = preload("res://racemod/crown_glint.gdshader")
var _board_head: Label
var _ranked: CheckButton
# The sort the track list follows: "" = by size (the zone shown in the level), else a series name.
var _series: String = ""


func _init() -> void:
	name = "ZRRacePage"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func build(p_main: Node) -> void:
	main = p_main

	# ---- bottom left: sort, then the track selector with previous / next, then Start race
	var bar: HBoxContainer = HBoxContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = SIDE_NAV_WIDTH + EDGE
	bar.offset_right = -(EDGE + EDITOR_BUTTON_WIDTH + 16.0)
	bar.offset_bottom = -EDGE
	bar.offset_top = -(EDGE + BAR_HEIGHT)
	bar.add_theme_constant_override("separation", 10)
	add_child(bar)
	_bar = bar
	_upper = HBoxContainer.new()
	_upper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_upper.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_upper.offset_left = bar.offset_left
	_upper.offset_right = bar.offset_left
	_upper.offset_bottom = bar.offset_top - 10.0
	_upper.offset_top = _upper.offset_bottom - BAR_HEIGHT
	_upper.add_theme_constant_override("separation", 10)
	add_child(_upper)
	resized.connect(_fit_bar)

	_sort_button = _bar_button()
	_sort_button.custom_minimum_size = Vector2(SORT_WIDTH, BAR_HEIGHT)
	_sort_button.tooltip_text = "Browse the tracks: series on the left, tracks on the right"
	_sort_button.toggled.connect(func(on: bool) -> void: _open_popup(_track_popup if on else null))
	bar.add_child(_sort_button)
	_solid.append(_sort_button)
	var sort_box: VBoxContainer = VBoxContainer.new()
	sort_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	sort_box.offset_left = 16
	sort_box.offset_right = -16
	sort_box.alignment = BoxContainer.ALIGNMENT_CENTER
	sort_box.add_theme_constant_override("separation", 0)
	sort_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sort_button.add_child(sort_box)
	sort_box.add_child(UI.label("Sort", &"HintLabel", 13))
	var sort_value: Label = UI.label("", &"", 19, UI.ACCENT)
	sort_value.name = "Value"
	sort_value.clip_text = true
	sort_value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sort_box.add_child(sort_value)
	# The list opens upward, above the button.
	var sort_caret: TextureRect = TextureRect.new()
	sort_caret.texture = Icons.get_icon("chevron_up")
	sort_caret.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sort_caret.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sort_caret.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sort_caret.modulate = Color(1, 1, 1, 0.6)
	sort_caret.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	sort_caret.offset_left = -36
	sort_caret.offset_right = -14
	sort_caret.offset_top = -11
	sort_caret.offset_bottom = 11
	_sort_button.add_child(sort_caret)
	sort_box.offset_right = -40

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(14, 0)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)
	_bar_gap = spacer

	var prev: Button = _step_button("<", "Previous track")
	prev.pressed.connect(func() -> void: main.step_track(-1))
	bar.add_child(prev)
	_solid.append(prev)

	_selector = _bar_button()
	_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selector.tooltip_text = "Choose a track"
	_selector.toggled.connect(func(on: bool) -> void: _open_popup(_track_popup if on else null))
	bar.add_child(_selector)
	_solid.append(_selector)
	var sel_box: HBoxContainer = HBoxContainer.new()
	sel_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	sel_box.offset_left = 16
	sel_box.offset_right = -16
	sel_box.add_theme_constant_override("separation", 10)
	sel_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_selector.add_child(sel_box)
	_sel_badge = UI.label("", &"", 14, UI.ACCENT)
	_sel_badge.custom_minimum_size = Vector2(66, 0)
	_sel_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sel_badge.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sel_box.add_child(_sel_badge)
	var sel_text: VBoxContainer = VBoxContainer.new()
	sel_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sel_text.alignment = BoxContainer.ALIGNMENT_CENTER
	sel_text.add_theme_constant_override("separation", 0)
	sel_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_box.add_child(sel_text)
	_sel_title = UI.label("", &"", 19)
	_sel_title.clip_text = true
	_sel_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sel_text.add_child(_sel_title)
	_sel_hint = UI.label("", &"HintLabel", 13)
	_sel_hint.clip_text = true
	_sel_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sel_text.add_child(_sel_hint)
	_sel_note = UI.label("", &"", 15)
	_sel_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sel_note.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sel_box.add_child(_sel_note)

	var next: Button = _step_button(">", "Next track")
	next.pressed.connect(func() -> void: main.step_track(1))
	bar.add_child(next)
	_next = next
	_solid.append(next)

	# How many laps: 1, 3 and, where it is neither, the number the track itself has.
	_laps_pick = PanelContainer.new()
	_laps_pick.add_theme_stylebox_override("panel", UI.flat(UI.PANEL_BG, 10, Color(1, 1, 1, 0.1), 1, 5))
	bar.add_child(_laps_pick)
	_solid.append(_laps_pick)
	var laps_row: HBoxContainer = HBoxContainer.new()
	laps_row.add_theme_constant_override("separation", 4)
	laps_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_laps_pick.add_child(laps_row)
	for i: int in 3:
		var pick: Button = _bar_button()
		pick.custom_minimum_size = Vector2(72, BAR_HEIGHT - 10.0)
		pick.add_theme_font_size_override("font_size", 17)
		pick.add_theme_stylebox_override("normal", UI.flat(Color(1, 1, 1, 0.03), 7, Color(0, 0, 0, 0), 0, 4))
		pick.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 7, Color(0, 0, 0, 0), 0, 4))
		pick.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 7, UI.ACCENT, 2, 4))
		pick.add_theme_stylebox_override("hover_pressed", UI.flat(UI.ROW_ON, 7, UI.ACCENT, 2, 4))
		pick.pressed.connect(_laps_pressed.bind(pick))
		laps_row.add_child(pick)
		_laps_buttons.append(pick)

	# While a test flight started in the builder is paused (B in flight does the same).
	_builder_back = UI.icon_text_button("edit", "Back to the builder", false, Vector2(230, BAR_HEIGHT), 22)
	_builder_back.add_theme_font_size_override("font_size", 19)
	_builder_back.tooltip_text = "End the test flight and go on building (B in flight)"
	_builder_back.pressed.connect(func() -> void: main.back_to_builder())
	_builder_back.visible = false
	bar.add_child(_builder_back)
	_solid.append(_builder_back)

	_start = UI.button("Start race", true, Vector2(170, BAR_HEIGHT))
	_start.add_theme_font_size_override("font_size", 21)
	_start.tooltip_text = "Timed laps. Fly (side bar) is free flight on this track."
	_start.pressed.connect(func() -> void: main.start_race())
	bar.add_child(_start)
	_solid.append(_start)

	# ---- the track browser, opening above the bar from either the Sort button or the selector. Owner 2026-12-17:
	# "the new sorting feature sucks as you have to keep swapping drawers and windows ... its adding way too many
	# clicks": the series (one row per organiser, its years beside it) sit on the left of the track list in ONE
	# panel. A series click narrows the list in place; a track click picks it and closes the panel.
	_track_popup = _popup()
	var browse: HBoxContainer = HBoxContainer.new()
	browse.add_theme_constant_override("separation", 12)
	_track_popup.add_child(browse)
	_sort_scroll = ScrollContainer.new()
	_sort_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sort_scroll.custom_minimum_size = Vector2(SORT_POPUP_WIDTH, 0)
	_sort_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sort_column: VBoxContainer = VBoxContainer.new()
	sort_column.add_theme_constant_override("separation", 8)
	browse.add_child(sort_column)
	sort_column.add_child(_sort_scroll)
	_new_cat_box = VBoxContainer.new()
	sort_column.add_child(_new_cat_box)
	_sort_box = VBoxContainer.new()
	_sort_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sort_box.add_theme_constant_override("separation", 6)
	_sort_scroll.add_child(_sort_box)
	browse.add_child(VSeparator.new())
	var list_box: VBoxContainer = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	browse.add_child(list_box)
	_cat_menu = PopupMenu.new()
	_cat_menu.id_pressed.connect(_on_cat_menu)
	add_child(_cat_menu)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_box.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	_scroll.add_child(_list)
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	list_box.add_child(foot)
	var new_button: Button = UI.icon_text_button("add", "New track", false, Vector2(0, 38))
	new_button.tooltip_text = "Open the track editor with an empty track"
	new_button.pressed.connect(func() -> void:
		close_drawer()
		main.open_editor(true))
	foot.add_child(new_button)
	_export = UI.icon_button("export", "Share: shows the file of this track in My Tracks. Send it: whoever puts it into their own My Tracks folder has the track. It also runs in the game without the race mod", 38)
	_export.pressed.connect(func() -> void: main.export_selected())
	foot.add_child(_export)
	var folder: Button = UI.icon_button("folder", "My Tracks folder: put a track file from someone else in there and it shows up here by itself", 38)
	folder.pressed.connect(func() -> void: main.open_tracks_folder())
	foot.add_child(folder)
	_delete = UI.icon_button("delete", "Delete the selected track (your own tracks only)", 38)
	_delete.visible = false
	_delete.pressed.connect(func() -> void: main.ask_delete_selected())
	foot.add_child(_delete)
	_status = UI.label("", &"HintLabel", 13)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.clip_text = true
	foot.add_child(_status)

	# ---- top right: leader boards, always on screen, and the split stack under it
	var right: VBoxContainer = VBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -EDGE - BOARD_WIDTH
	right.offset_right = -EDGE
	right.offset_top = TOP_EDGE
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.add_theme_constant_override("separation", 10)
	add_child(right)
	_board = UI.panel(16)
	_board.add_theme_stylebox_override("panel", UI.flat(UI.PANEL_BG, 10, UI.ACCENT, 2, 16))
	right.add_child(_board)
	_solid.append(_board)
	var board_box: VBoxContainer = VBoxContainer.new()
	board_box.add_theme_constant_override("separation", 6)
	_board.add_child(board_box)
	# Header: crown, "Leaderboard", and the switch that turns leaderboards on = Ranked (owner 2026-12-17).
	var board_head: HBoxContainer = HBoxContainer.new()
	board_head.add_theme_constant_override("separation", 8)
	board_box.add_child(board_head)
	# The crown, with a fire behind it while Ranked (owner 2026-12-17: "the leaderboards Crown has a fire behind it").
	var crown_holder: Control = Control.new()
	crown_holder.custom_minimum_size = Vector2(38, 28)
	crown_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board_head.add_child(crown_holder)
	# Maxed-out game gear look (owner 2026-12-18): banded cartoon fire with embers and a glow (crown_fire.gdshader),
	# the crown's bottom in its heart, a shine sweeping over the crown (crown_glint.gdshader).
	_board_fire = ColorRect.new()
	var fire_mat: ShaderMaterial = ShaderMaterial.new()
	fire_mat.shader = CROWN_FIRE
	_board_fire.material = fire_mat
	_board_fire.position = Vector2(4, -4)
	_board_fire.size = Vector2(30, 32)
	_board_fire.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crown_holder.add_child(_board_fire)
	_board_crown = TextureRect.new()
	_board_crown.texture = Icons.get_icon("crown", 52)
	_board_crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_board_crown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_board_crown.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_crown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glint: ShaderMaterial = ShaderMaterial.new()
	glint.shader = CROWN_GLINT
	_board_crown.material = glint
	crown_holder.add_child(_board_crown)
	_board_head = UI.label("Leaderboard", &"", 21, UI.ACCENT)
	_board_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_head.add_child(_board_head)
	_ranked = CheckButton.new()
	_ranked.focus_mode = Control.FOCUS_NONE
	_ranked.tooltip_text = RANKED_TIP
	_ranked.set_pressed_no_signal(main.tracks.leaderboards_on())
	_ranked.toggled.connect(func(on: bool) -> void:
		main.set_pref("leaderboards", on)
		_show_toast("Ranked: leaderboards on" if on else "Practice: leaderboards off", on)
		refresh())
	board_head.add_child(_ranked)
	_solid.append(_ranked)
	_board_title = UI.label("", &"HintLabel", 14)
	_board_title.clip_text = true
	_board_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	board_box.add_child(_board_title)
	# The drone every pilot races this track with, and its locked values (owner 2026-12-17).
	_board_drone = UI.label("", &"HintLabel", 14)
	_board_drone.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_board_drone.mouse_filter = Control.MOUSE_FILTER_PASS
	board_box.add_child(_board_drone)
	_board_list = VBoxContainer.new()
	_board_list.add_theme_constant_override("separation", 3)
	board_box.add_child(_board_list)

	_splits_panel = UI.panel(14)
	right.add_child(_splits_panel)
	_solid.append(_splits_panel)
	var splits_box: VBoxContainer = VBoxContainer.new()
	splits_box.add_theme_constant_override("separation", 4)
	_splits_panel.add_child(splits_box)
	var head: HBoxContainer = HBoxContainer.new()
	splits_box.add_child(head)
	var head_title: Label = UI.label("Splits", &"", 18)
	head_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_title)
	for column: Array in [["Best", 82], ["Latest", 82], ["+/-", 76]]:
		var c: Label = UI.label(str(column[0]), &"HintLabel", 13)
		c.custom_minimum_size = Vector2(float(column[1]), 0)
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(c)
	_splits_scroll = ScrollContainer.new()
	_splits_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	splits_box.add_child(_splits_scroll)
	_splits_list = VBoxContainer.new()
	_splits_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_splits_list.add_theme_constant_override("separation", 1)
	_splits_scroll.add_child(_splits_list)

	# ---- laps and practice (owner 2026-12-19, what racers ask sims for: best lap and best 3 consecutive laps, the
	# lap history, reset to the last gate and section practice; laps.gd)
	_laps_panel = UI.panel(14)
	right.add_child(_laps_panel)
	_solid.append(_laps_panel)
	var laps_box: VBoxContainer = VBoxContainer.new()
	laps_box.add_theme_constant_override("separation", 4)
	_laps_panel.add_child(laps_box)
	laps_box.add_child(UI.label("Laps & practice", &"", 18))
	_laps_best = UI.label("", &"", 14)
	laps_box.add_child(_laps_best)
	_laps_b3 = UI.label("", &"", 14)
	laps_box.add_child(_laps_b3)
	_laps_session = UI.label("", &"HintLabel", 13)
	_laps_session.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	laps_box.add_child(_laps_session)
	var sec: HBoxContainer = HBoxContainer.new()
	sec.add_theme_constant_override("separation", 6)
	laps_box.add_child(sec)
	sec.add_child(UI.label("Section  gate", &"HintLabel", 14))
	_sec_from = SpinBox.new()
	_sec_from.min_value = 1
	_sec_from.custom_minimum_size = Vector2(76, 36)
	_sec_from.tooltip_text = "The section starts at this gate (1 = the start gate)"
	sec.add_child(_sec_from)
	sec.add_child(UI.label("to", &"HintLabel", 14))
	_sec_to = SpinBox.new()
	_sec_to.min_value = 2
	_sec_to.custom_minimum_size = Vector2(76, 36)
	_sec_to.tooltip_text = "The section ends at this gate (one more than the last gate = back through the start gate)"
	sec.add_child(_sec_to)
	var go: Button = UI.button("Fly section", false, Vector2(0, 36))
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.tooltip_text = "Fly these gates over and over, timed from the first to the last; you start a few metres before\nthe first gate and go back there after the last. R starts it over. Not a race record."
	go.pressed.connect(func() -> void:
		var a: int = int(_sec_from.value) - 1
		var b: int = int(_sec_to.value) - 1
		if not main.laps.start_section(a, b):
			_show_toast("Choose a section of at least two gates", false))
	sec.add_child(go)
	for c: Control in [_sec_from, _sec_to, go]:
		_solid.append(c)
	var tip: Label = UI.label("In flight: G puts you back in the last gate passed (that run is then practice, not timed).", &"HintLabel", 12)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	laps_box.add_child(tip)

	# ---- bottom right: the player's switches and Track Editor
	# One row of icon switches, lit when on (owner's UX review: the old pills looked the same on and off).
	var switches: HBoxContainer = HBoxContainer.new()
	switches.add_theme_constant_override("separation", 8)
	switches.alignment = BoxContainer.ALIGNMENT_END
	switches.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	switches.offset_left = -(EDGE + EDITOR_BUTTON_WIDTH)
	switches.offset_right = -EDGE
	switches.offset_bottom = -(EDGE + BAR_HEIGHT + 10)
	switches.offset_top = -(EDGE + BAR_HEIGHT + 10 + 52)
	switches.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(switches)
	for spec: Array in [["line", "line", "Racing line: the line through the gates, in the preview and during a race", "Racing line"], ["cones", "cones", "Path cones: saucer cones along the path between gates", "Path cones"], ["ghost", "ghost", "Ghost: your best run flown alongside you", "Ghost"], ["splits", "splits", "Splits: split times on screen while you race", "Splits"], ["mirror", "mirror", "Mirror track: the track mirrored left to right as seen from its first gate (times and ghost of its own)", "Mirror track"]]:
		var t: Button = UI.icon_toggle(str(spec[0]), str(spec[2]), 52.0, 26)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL       # the row spans the Track Editor button exactly
		var pref: String = str(spec[1])
		var title: String = str(spec[3])
		t.set_pressed_no_signal(bool(main.tracks.prefs.get(pref, pref != "mirror")))
		UI.sync_toggle(t)
		t.toggled.connect(func(on: bool) -> void:
			main.set_pref(pref, on)
			_show_toast("%s  %s" % [title, "on" if on else "off"], on))
		switches.add_child(t)
		_solid.append(t)
		_toggles[pref] = t

	# What a switch just did (owner 2026-12-17: "pressing the icons should also prompt a toggle message"): a short
	# note right above the switches that fades out.
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", UI.flat(Color(0.02, 0.025, 0.04, 0.92), 8, UI.ACCENT, 1, 10))
	_toast.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_right = -EDGE
	_toast.offset_left = -EDGE
	_toast.offset_bottom = switches.offset_top - 8.0
	_toast.offset_top = _toast.offset_bottom
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)
	_toast_label = UI.label("", &"", 17)
	_toast.add_child(_toast_label)

	# A plain secondary button: Start race is the one main action on this page.
	_editor_button = UI.icon_text_button("edit", "Track Editor", false, Vector2(EDITOR_BUTTON_WIDTH, BAR_HEIGHT), 22)
	_editor_button.add_theme_font_size_override("font_size", 20)
	_editor_button.add_theme_stylebox_override("normal", UI.flat(UI.PANEL_BG, 10, Color(1, 1, 1, 0.16), 1, 12))
	_editor_button.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 10, UI.ACCENT, 1, 12))
	_editor_button.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 10, UI.ACCENT, 2, 12))
	_editor_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_editor_button.offset_left = -(EDGE + EDITOR_BUTTON_WIDTH)
	_editor_button.offset_right = -EDGE
	_editor_button.offset_top = -(EDGE + BAR_HEIGHT)
	_editor_button.offset_bottom = -EDGE
	_editor_button.tooltip_text = "Make a new track, or edit a copy of one from the list"
	_editor_button.pressed.connect(func() -> void:
		_open_popup(null if _editor_popup.visible else _editor_popup))
	add_child(_editor_button)
	_solid.append(_editor_button)

	# ---- the editor chooser, opening right above the Track Editor button
	_editor_popup = _popup()
	_editor_popup.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	var choose: VBoxContainer = VBoxContainer.new()
	choose.add_theme_constant_override("separation", 8)
	_editor_popup.add_child(choose)
	# A new track is of a drone class (owner 2026-12-17: "how would one start the grid based race gow track maker", then
	# "any track can be made anywhere and not limited to a specific location"): it starts where that class is at home,
	# but its gates go anywhere on the map and its grid, snapping and drone go with it.
	choose.add_child(UI.label("New track (build it anywhere on the map)", &"HintLabel", 15))
	var places: HBoxContainer = HBoxContainer.new()
	places.add_theme_constant_override("separation", 6)
	choose.add_child(places)
	for kind: Array in [["5inch", "5 inch", "5 inch race gates on a 10 ft grid"], ["micro", "3 inch", "3 inch gates on a 5 ft grid"],
			["whoop", "Whoop · RaceGOW", "Whoop gates and RaceGOW 24 in cube cells on the 1 ft grid, whole cells and quarter turns"]]:
		var create: Button = UI.icon_text_button("add", str(kind[1]), true, Vector2(0, 48), 22)
		create.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		create.tooltip_text = "New empty track: %s. Starts at its usual place; put the gates anywhere on the map." % str(kind[2])
		create.pressed.connect(func() -> void:
			close_drawer()
			main.open_editor(true, "", main.tracks.home_of(str(kind[0])), str(kind[0])))
		places.add_child(create)
	# Share codes and an unsaved track left in the editor (owner 2026-12-21, builder review).
	_editor_extra = HBoxContainer.new()
	_editor_extra.add_theme_constant_override("separation", 6)
	choose.add_child(_editor_extra)
	var edit_hint: Label = UI.label("Or edit a track: it is saved as a copy named <name>_Edit, the original keeps its times. Your own tracks: the pen on the right edits the track itself.", &"HintLabel", 14)
	edit_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	choose.add_child(edit_hint)
	# The selected track first: the one the player most likely wants to edit.
	_editor_current = VBoxContainer.new()
	_editor_current.add_theme_constant_override("separation", 4)
	choose.add_child(_editor_current)
	_editor_search = LineEdit.new()
	_editor_search.placeholder_text = "Search tracks"
	_editor_search.right_icon = Icons.get_icon("search", 22)
	_editor_search.custom_minimum_size = Vector2(0, 38)
	_editor_search.clear_button_enabled = true
	_editor_search.text_changed.connect(func(_t: String) -> void: _fill_editor_list())
	choose.add_child(_editor_search)
	_editor_scroll = ScrollContainer.new()
	_editor_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	choose.add_child(_editor_scroll)
	_editor_list = VBoxContainer.new()
	_editor_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_list.add_theme_constant_override("separation", 5)
	_editor_scroll.add_child(_editor_list)


func _bar_button() -> Button:
	var b: Button = Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, BAR_HEIGHT)
	b.add_theme_stylebox_override("normal", UI.flat(UI.PANEL_BG, 10, Color(1, 1, 1, 0.1), 1, 0))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 10, UI.ACCENT, 1, 0))
	b.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 10, UI.ACCENT, 2, 0))
	b.add_theme_stylebox_override("hover_pressed", UI.flat(UI.ROW_ON, 10, UI.ACCENT, 2, 0))
	return b


func _step_button(text: String, tip: String) -> Button:
	var b: Button = UI.button(text, false, Vector2(BAR_HEIGHT, BAR_HEIGHT))
	b.add_theme_font_size_override("font_size", 28)
	b.tooltip_text = tip
	b.add_theme_stylebox_override("normal", UI.flat(UI.PANEL_BG, 10, Color(1, 1, 1, 0.1), 1, 0))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 10, UI.ACCENT, 1, 0))
	b.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 10, UI.ACCENT, 2, 0))
	return b


func _popup() -> PanelContainer:
	var p: PanelContainer = UI.panel(12)
	# Solid, so the controls behind a list do not show through it.
	p.add_theme_stylebox_override("panel", UI.flat(Color(0.025, 0.03, 0.045, 0.98), 10, Color(1, 1, 1, 0.1), 1, 12))
	p.visible = false
	p.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	_solid.append(p)
	return p


# Opens one list right above its own button (or closes both with null).
func _open_popup(which: PanelContainer) -> void:
	for p: PanelContainer in [_track_popup, _editor_popup]:
		p.visible = p == which
	_sort_button.set_pressed_no_signal(which == _track_popup)
	_selector.set_pressed_no_signal(which == _track_popup)
	_upper.visible = which != _track_popup           # the list opens right there
	if which == null:
		return
	which.move_to_front()               # in a small window it lies over the panels on the right
	_status.text = ""
	refresh()
	if which == _editor_popup:
		_editor_search.text = ""
		_fill_editor_extra()
		_fill_editor_list()
		which.offset_right = -EDGE
		which.offset_left = -(EDGE + maxf(EDITOR_BUTTON_WIDTH, 460.0))
		which.offset_bottom = -(EDGE + BAR_HEIGHT + POPUP_GAP)
		which.offset_top = which.offset_bottom
		return
	# From the Sort button's left edge to the selector's right edge, wide enough for both columns.
	var left: float = _sort_button.get_global_rect().position.x - get_global_rect().position.x
	var right_edge: float = _selector.get_global_rect().end.x - get_global_rect().position.x
	var width: float = minf(maxf(right_edge - left, SORT_POPUP_WIDTH + 560.0), get_rect().size.x - left - EDGE)
	_size_browser()
	which.offset_left = left
	which.offset_right = left + width
	which.offset_bottom = -(EDGE + BAR_HEIGHT + POPUP_GAP)
	which.offset_top = which.offset_bottom
	# The list is shorter than the track count now: show the selected track in it.
	if _rows.has(main.track_id):
		_scroll.ensure_control_visible.call_deferred(_rows[main.track_id])


# Escape closes an open list before it closes the pause menu.
func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and drawer_open() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if not _cat_naming.is_empty():
			_cat_naming = []
			refresh()
			return
		close_drawer()


func close_drawer() -> void:
	_cat_naming = []
	_open_popup(null)


func drawer_open() -> bool:
	return _track_popup.visible or _editor_popup.visible


# The chooser's list: the selected track first ("Edit this track"), then every track by series, narrowed by the
# search box. A click opens that track's _Edit copy in the editor.
func _fill_editor_list() -> void:
	UI.clear(_editor_current)
	UI.clear(_editor_list)
	var tracks: RefCounted = main.tracks
	var current: Dictionary = tracks.get_track(main.track_id)
	var query: String = _editor_search.text.strip_edges().to_lower()
	_editor_current.visible = not current.is_empty() and query == ""
	if _editor_current.visible:
		_editor_current.add_child(UI.label("Edit this track", &"HintLabel", 13))
		_editor_current.add_child(_edit_row(current, true))
	var count: int = 0
	for series: String in tracks.series_list():
		var rows: Array = []
		for track: Dictionary in tracks.tracks_in_series(series):
			if query != "" and not (str(track.get("name", "")) + " " + series).to_lower().contains(query):
				continue
			rows.append(_edit_row(track, false))
		if rows.is_empty():
			continue
		_editor_list.add_child(UI.label(series, &"HintLabel", 13))
		for row: Button in rows:
			_editor_list.add_child(row)
		count += rows.size()
	_editor_scroll.custom_minimum_size = Vector2(0, clampf(float(maxi(count, 1)) * 55.0 + 40.0, 80.0, 340.0))
	if count == 0:
		_editor_list.add_child(UI.label("No track matches." if query != "" else "No tracks yet. Make one with New track.", &"HintLabel", 15))
	if _ranked_now():
		_tint_tree(_editor_popup, true)


func _fill_editor_extra() -> void:
	UI.clear(_editor_extra)
	var paste: Button = UI.icon_text_button("paste", "Paste a share code", false, Vector2(0, 40), 18)
	paste.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paste.tooltip_text = "Adds the track from a share code on the clipboard to your tracks (the editor's Share tab copies one)"
	paste.pressed.connect(func() -> void:
		var id: String = main.tracks.import_code(DisplayServer.clipboard_get())
		if id == "":
			_show_toast("No track code on the clipboard (it starts with ZRT1.)", false)
			return
		main.select_track(id)
		_fill_editor_list()
		_show_toast("Added: %s" % str(main.tracks.get_track(id).get("name", "track")), true))
	_editor_extra.add_child(paste)
	var drafts: Array = main.editor.drafts() if main.editor != null and main.editor.has_method("drafts") else []
	for draft: Dictionary in drafts.slice(0, 3):
		var path: String = str(draft.get("path", ""))
		var restore: Button = UI.icon_text_button("undo", "Restore unsaved: %s" % str(draft.get("name", "track")), true, Vector2(0, 40), 18)
		restore.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		restore.clip_text = true
		restore.tooltip_text = "The editor had changes that were never saved (the game closed while editing). Open them again."
		restore.pressed.connect(func() -> void:
			close_drawer()
			main.open_draft(path))
		_editor_extra.add_child(restore)


func _edit_row(track: Dictionary, highlight: bool) -> Button:
	var id: String = str(track.get("id"))
	var row: Button = UI.row(str(track.get("name", "Track")), "%s  ·  %s" % [main.tracks.series_of(track), _describe(track, main.tracks)], "", 52.0)
	row.tooltip_text = str(track.get("name", "Track"))
	(row.get_node("Box/Text/Title") as Label).add_theme_font_size_override("font_size", 17)
	row.set_pressed_no_signal(highlight)
	# Only the player's own tracks carry a pen, and it is a button: it edits the track itself. The row (on every
	# track) edits a copy, so a pen that only looked like one on built-in rows said something it did not do.
	if not bool(track.get("builtin", false)):
		var own: Button = UI.icon_button("edit", "Edit this track itself (no copy). Its best times stay only if the gates and race order stay the same.", 36, 20)
		own.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		own.pressed.connect(func() -> void:
			close_drawer()
			main.open_editor(false, id, "", "", true))
		row.get_node("Box").add_child(own)
		row.tooltip_text = str(track.get("name", "Track")) + "\nClick: edit a copy. The pen: edit this track itself."
	row.pressed.connect(func() -> void:
		close_drawer()
		main.open_editor(false, id))
	return row


func _process(_delta: float) -> void:
	if _builder_back != null and main != null and _builder_back.visible != main.testing():
		_builder_back.visible = not _builder_back.visible
		_fit_bar()


# The number of laps to race over, for every track until it is changed again. The number a track has itself is no choice of
# its own: it goes back to "as the track has it", so the next track is raced over what it has.
func _laps_pressed(pick: Button) -> void:
	var n: int = int(pick.get_meta("laps", 3))
	var track: Dictionary = main.tracks.get_track(main.track_id)
	if track.is_empty():
		return
	if n == main.tracks.laps_now(track):
		pick.set_pressed_no_signal(true)
		return
	var own: bool = n == int(track.get("laps", 3))
	main.set_pref("race_laps", 0 if own else n)
	_show_toast(_laps_text(n) if own or not bool(track.get("builtin", false)) else "%s: times and ghost of its own" % _laps_text(n), true)


# Keeps the track selector wide enough to read: in a small window the way back to the builder, the laps and the Sort button
# (in this order) move from the bar into the row above it.
func _fit_bar() -> void:
	if _start == null:
		return
	var gap: float = _bar.get_theme_constant("separation")
	var free: float = size.x - _bar.offset_left + _bar.offset_right - SELECTOR_MIN - (2.0 * (BAR_HEIGHT + gap) + _start.get_combined_minimum_size().x + gap)
	var back: bool = _builder_back.visible
	var full: bool = false
	for part: Control in [_sort_button, _laps_pick, _builder_back]:
		var shown: bool = back if part == _builder_back else (_has_laps if part == _laps_pick else true)
		if not shown:
			part.visible = false
			continue
		free -= part.get_combined_minimum_size().x + gap + (_bar_gap.custom_minimum_size.x + gap if part == _sort_button else 0.0)
		full = full or free < 0.0
		var home: HBoxContainer = _upper if full else _bar
		if part.get_parent() != home:
			part.reparent(home, false)
		# The row above ends at the switches: there the way back to the builder takes the place of the laps.
		part.visible = not (full and back and part == _laps_pick)
	_bar_gap.visible = _sort_button.get_parent() == _bar
	if _bar_gap.visible:
		_bar.move_child(_sort_button, 0)
	for part: Control in [_builder_back, _laps_pick]:
		if part.get_parent() == _bar:
			_bar.move_child(part, _next.get_index() + (0 if part.get_index() < _next.get_index() else 1))
	for part: Control in [_sort_button, _laps_pick, _builder_back]:
		if part.get_parent() == _upper:
			_upper.move_child(part, -1)


func _refresh_laps_pick(track: Dictionary) -> void:
	_has_laps = not track.is_empty()
	if track.is_empty():
		_fit_bar()
		return
	var choices: Array = main.tracks.lap_choices(track)
	var now: int = main.tracks.laps_now(track)
	for i: int in _laps_buttons.size():
		var b: Button = _laps_buttons[i]
		b.visible = i < choices.size()
		if not b.visible:
			continue
		var n: int = choices[i]
		b.set_meta("laps", n)
		b.text = _laps_text(n)
		b.set_pressed_no_signal(n == now)
		if not bool(track.get("builtin", false)):
			b.tooltip_text = "Race this track over %s" % _laps_text(n)
		elif n == int(track.get("laps", 3)):
			b.tooltip_text = "%s: the race this track is known for, with The Zone's online leaderboard" % _laps_text(n)
		else:
			var other: Dictionary = track.duplicate()
			main.tracks.set_laps(other, n)
			b.tooltip_text = "Race this track over %s: times and a ghost of its own, %s" % [_laps_text(n), "with The Zone's online leaderboard" if not main.online.race_of(other).is_empty() else "kept on this PC"]
	_fit_bar()


# The game's server has answered.
func online_changed() -> void:
	refresh_board()
	_refresh_laps_pick(main.tracks.get_track(main.track_id))


# The number of laps was changed: the course and the list of tracks stay.
func refresh_laps() -> void:
	if _track_popup.visible:
		refresh()
	else:
		refresh_selection()


func show_status(text: String) -> void:
	_status.text = text


# Controls that block the view: the mouse does not move the camera while it is over one of them.
func solid_controls() -> Array:
	return _solid


# ---------------------------------------------------------------------------------------------------- refresh

static func _describe(track: Dictionary, tracks: RefCounted) -> String:
	var drone: Dictionary = tracks.drone_of(track)
	var counts: Vector2i = route_counts(track)
	var origin: String = "built-in" if bool(track.get("builtin", false)) else str(track.get("author", "yours"))
	# One total of the obstacles on the track, cones left out (owner 2026-12-19: "dont divide it by gate types or flag
	# types").
	var n: int = int(tracks.call("obstacle_count", track)) if tracks.has_method("obstacle_count") else counts.x + counts.y
	var parts: Array = [Game.vehicle_name(str(drone.get("vehicle"))), _laps_text(int(track.get("laps", 3))),
			"%d obstacle%s" % [n, "" if n == 1 else "s"], origin]
	var based: Variant = track.get("based_on")
	if based is Dictionary and str(based.get("name", "")) != "" and not bool(track.get("builtin", false)):
		parts.append("based on " + str(based["name"]))
	return "  ·  ".join(parts)


static func _laps_text(n: int) -> String:
	return "%d lap%s" % [n, "" if n == 1 else "s"]


# Gates flown through (x) and flags gone round (y) in a track's race order: the words the editor uses as well.
static func route_counts(track: Dictionary) -> Vector2i:
	var out: Vector2i = Vector2i.ZERO
	for entry: Variant in track.get("route", []):
		if entry is Dictionary and not bool((entry as Dictionary).get("off", false)):
			if entry.has("mark"):
				out.y += 1
			else:
				out.x += 1
	return out


# "MultiGP 2025" -> ["MultiGP", "2025"]; a series without a year is its own organiser.
static func _split_series(series: String) -> Array:
	var cut: int = series.rfind(" ")
	if cut > 0:
		var year: String = series.substr(cut + 1)
		if year.length() == 4 and year.is_valid_int():
			return [series.substr(0, cut), year]
	return [series, ""]


# A series narrows the list beside it; the selected track stays until a row is clicked.
func _series_pressed(series: String) -> void:
	_series = series
	refresh()
	_scroll.scroll_vertical = 0


# The tracks the list shows now: all, one organiser (every year) or one series (owner 2026-12-16: "drop sizes all
# together").
func listed_tracks() -> Array:
	if _series == "":
		return main.tracks.all_tracks()
	if _series.begins_with(CATEGORY):
		var ids: Array = _category(_series.substr(1)).get("tracks", [])
		return main.tracks.all_tracks().filter(func(t: Dictionary) -> bool: return ids.has(str(t.get("id"))))
	if _series == FAVORITES:
		var favs: Array = _favorites()
		return main.tracks.all_tracks().filter(func(t: Dictionary) -> bool: return favs.has(str(t.get("id"))))
	var out: Array = []
	for track: Dictionary in main.tracks.all_tracks():
		var series: String = main.tracks.series_of(track)
		if series == _series or _split_series(series)[0] == _series:
			out.append(track)
	return out


func _favorites() -> Array:
	var f: Variant = main.tracks.prefs.get("favorites", [])
	return (f as Array) if f is Array else []


func is_favorite(id: String) -> bool:
	return _favorites().has(id)


# Star / unstar a track. The list stays where it is (in the Favorites view an unstarred track leaves it).
func toggle_favorite(id: String) -> void:
	var favs: Array = _favorites().duplicate()
	if favs.has(id):
		favs.erase(id)
	else:
		favs.append(id)
	main.tracks.prefs["favorites"] = favs
	main.tracks.save_prefs()
	var keep: int = _scroll.scroll_vertical
	refresh()
	_scroll.set_deferred("scroll_vertical", keep)


func _star_button(id: String) -> Button:
	var on: bool = is_favorite(id)
	var b: Button = UI.icon_button("star_solid" if on else "star", "Remove from favorites" if on else "Add to favorites", 34, 20)
	b.flat = true
	var tint: Color = UI.ACCENT if on else Color(1, 1, 1, 0.45)
	for st: String in ["icon_normal_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(st, tint)
	b.add_theme_color_override("icon_hover_color", UI.ACCENT)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(toggle_favorite.bind(id))
	return b


# ---- the player's own categories

func _categories() -> Array:
	var c: Variant = main.tracks.prefs.get("categories", [])
	return (c as Array) if c is Array else []


func _category(cat: String) -> Dictionary:
	for c: Variant in _categories():
		if c is Dictionary and str((c as Dictionary).get("name", "")) == cat:
			return c
	return {}


func _save_categories(list: Array) -> void:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0)
	main.tracks.prefs["categories"] = list
	main.tracks.save_prefs()
	var keep: int = _scroll.scroll_vertical
	refresh()
	_scroll.set_deferred("scroll_vertical", keep)


func set_in_category(cat: String, id: String, on: bool) -> void:
	var list: Array = _categories().duplicate(true)
	for c: Dictionary in list:
		if str(c.get("name", "")) != cat:
			continue
		var ids: Array = c.get("tracks", [])
		ids.erase(id)
		if on:
			ids.append(id)
		c["tracks"] = ids
	_save_categories(list)


# A new category (old = "") or a new name for one. Returns what is wrong with the name, "" when it was taken.
func name_category(old: String, wanted: String, id: String = "") -> String:
	var cat: String = wanted.strip_edges().left(28)
	if cat == "":
		return "Type a name for the category"
	var list: Array = _categories().duplicate(true)
	for c: Dictionary in list:
		if str(c.get("name", "")).to_lower() == cat.to_lower() and str(c.get("name", "")) != old:
			return "There is a category with that name already"
	if old == "":
		list.append({"name": cat, "tracks": [id] if id != "" else []})
	else:
		for c: Dictionary in list:
			if str(c.get("name", "")) == old:
				c["name"] = cat
	# A track put into a new category: the list stays as it is; an empty new one is opened.
	if id == "" and (old == "" or _series == CATEGORY + old):
		_series = CATEGORY + cat
	_cat_naming = []
	_save_categories(list)
	return ""


func delete_category(cat: String) -> void:
	var list: Array = _categories().filter(func(c: Dictionary) -> bool: return str(c.get("name", "")) != cat)
	if _series == CATEGORY + cat:
		_series = ""
	_save_categories(list)


func _folder_button(id: String) -> Button:
	var on: bool = _categories().any(func(c: Dictionary) -> bool: return (c.get("tracks", []) as Array).has(id))
	var b: Button = UI.icon_button("folder" if on else "folder_add", "Your categories: put this track in, or take it out", 34, 20)
	b.flat = true
	var tint: Color = UI.ACCENT if on else Color(1, 1, 1, 0.45)
	for st: String in ["icon_normal_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(st, tint)
	b.add_theme_color_override("icon_hover_color", UI.ACCENT)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func() -> void:
		_cat_menu.clear()
		_cat_menu_for = ["track", id]
		var i: int = 0
		for c: Dictionary in _categories():
			_cat_menu.add_check_item(str(c.get("name", "")), i)
			_cat_menu.set_item_checked(i, (c.get("tracks", []) as Array).has(id))
			i += 1
		if i > 0:
			_cat_menu.add_separator("", 1000)
		_cat_menu.add_item("New category...", 1001)
		_open_cat_menu(b))
	return b


func _open_cat_menu(at: Control) -> void:
	_cat_menu.reset_size()
	var r: Rect2 = at.get_global_rect()
	_cat_menu.popup(Rect2i(Vector2i(at.get_screen_position() + Vector2(0.0, r.size.y)), Vector2i.ZERO))


func _on_cat_menu(item: int) -> void:
	if _cat_menu_for.size() < 2:
		return
	var what: String = str(_cat_menu_for[1])
	if str(_cat_menu_for[0]) == "track":
		if item == 1001:
			_ask_category("", what)
		elif item < _categories().size():
			var c: Dictionary = _categories()[item]
			set_in_category(str(c["name"]), what, not (c.get("tracks", []) as Array).has(what))
		return
	if item == 0:
		_ask_category(what)
	elif item == 1:
		var gone: Callable = func() -> void: delete_category(what)
		var prompt: Node = Game.pause_menu().get_node_or_null("%Prompt")
		if prompt == null or (_category(what).get("tracks", []) as Array).is_empty():
			gone.call()
			return
		prompt.call("ask", {"title": "Delete category", "text": "Delete the category \"%s\"? Its tracks stay in the list." % what,
				"stay": "Keep it", "choices": [{"text": "Delete", "primary": true, "do": gone}]}, func() -> void: pass)


# Asks for a category's name in the list of categories: a new one (old = "", with this track in it) or a new name.
func _ask_category(old: String, id: String = "") -> void:
	_cat_naming = [old, id]
	refresh()


# The row under the categories: "New category", or the box its name is typed in.
func _category_entry() -> Control:
	if _cat_naming.is_empty():
		var add: Button = UI.icon_text_button("add", "New category", false, Vector2(0, 38), 18)
		add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add.tooltip_text = "A category of your own: name it, then put tracks in with the folder button on a track"
		add.pressed.connect(_ask_category.bind(""))
		return add
	var old: String = str(_cat_naming[0])
	var id: String = str(_cat_naming[1])
	var edit: LineEdit = LineEdit.new()
	edit.text = old
	edit.placeholder_text = "Category name, then Enter"
	edit.max_length = 28
	edit.custom_minimum_size = Vector2(0, 38)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(func(text: String) -> void:
		var wrong: String = name_category(old, text, id)
		if wrong != "":
			_show_toast(wrong, false))
	edit.ready.connect(func() -> void:
		edit.grab_focus()
		edit.select_all()
		if _sort_box.is_ancestor_of(edit):
			_sort_scroll.ensure_control_visible.call_deferred(edit))
	return edit


func _category_chip(cat: Dictionary) -> Control:
	var cat_name: String = str(cat.get("name", ""))
	var ids: Array = cat.get("tracks", [])
	var count: int = main.tracks.all_tracks().filter(func(t: Dictionary) -> bool: return ids.has(str(t.get("id")))).size()
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 4)
	var chip: Button = _sort_chip("%s   %d" % [cat_name, count], CATEGORY + cat_name, count, true)
	chip.tooltip_text = "%s  ·  %d track%s (your category)" % [cat_name, count, "" if count == 1 else "s"]
	chip.icon = Icons.get_icon("folder")
	chip.add_theme_constant_override("icon_max_width", 18)
	line.add_child(chip)
	var more: Button = UI.icon_button("edit", "Rename or delete this category", 40, 18)
	more.pressed.connect(func() -> void:
		_cat_menu.clear()
		_cat_menu_for = ["category", cat_name]
		_cat_menu.add_item("Rename", 0)
		_cat_menu.add_item("Delete category", 1)
		_open_cat_menu(more))
	line.add_child(more)
	return line


func _all_pressed() -> void:
	_series = ""
	refresh()
	_scroll.scroll_vertical = 0


# What the previous / next buttons walk through: the list the sort shows.
func step_pool() -> Array:
	return listed_tracks()


func _sort_chip(text: String, key: String, count: int, wide: bool) -> Button:
	var b: Button = Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.text = text
	b.tooltip_text = "%s  ·  %d track%s" % [key if key != "" else "All tracks", count, "" if count == 1 else "s"]
	b.custom_minimum_size = Vector2(0 if wide else 62, 40)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT if wide else HORIZONTAL_ALIGNMENT_CENTER
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if wide:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 16 if wide else 15)
	b.add_theme_stylebox_override("normal", UI.flat(UI.ROW_BG, 6, Color(0, 0, 0, 0), 0, 10))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 6, Color(0, 0, 0, 0), 0, 10))
	b.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 6, UI.ACCENT, 2, 10))
	b.add_theme_stylebox_override("hover_pressed", UI.flat(UI.ROW_ON, 6, UI.ACCENT, 2, 10))
	b.set_pressed_no_signal(_series == key)
	if key == "":
		b.pressed.connect(_all_pressed)
	else:
		b.pressed.connect(_series_pressed.bind(key))
	return b


func refresh() -> void:
	var tracks: RefCounted = main.tracks
	var all_series: Array = tracks.series_list()
	# Organisers, each with its years newest first.
	var orgs: Dictionary = {}
	var org_counts: Dictionary = {}
	for series: String in all_series:
		var parts: Array = _split_series(series)
		if not orgs.has(parts[0]):
			orgs[parts[0]] = []
			org_counts[parts[0]] = 0
		if str(parts[1]) != "":
			(orgs[parts[0]] as Array).append(series)
		org_counts[parts[0]] = int(org_counts[parts[0]]) + tracks.tracks_in_series(series).size()
	if not orgs.has(PINNED_SERIES):
		orgs[PINNED_SERIES] = []
		org_counts[PINNED_SERIES] = 0
	# Always there, empty too: it is where a friend's file turns up.
	if not orgs.has(OWN_SERIES):
		orgs[OWN_SERIES] = []
		org_counts[OWN_SERIES] = 0
	if _series.begins_with(CATEGORY):
		if _category(_series.substr(1)).is_empty():
			_series = ""
	elif _series != "" and _series != FAVORITES and not orgs.has(_series):
		_series = _split_series(_series)[0] if orgs.has(_split_series(_series)[0]) else ""
	(_sort_button.find_child("Value", true, false) as Label).text = _series.trim_prefix(CATEGORY) if _series != "" else "All tracks"
	for key: String in _toggles:
		(_toggles[key] as Button).set_pressed_no_signal(bool(tracks.prefs.get(key, key != "mirror")))
		UI.sync_toggle(_toggles[key])

	UI.clear(_sort_box)
	UI.clear(_new_cat_box)
	# All tracks, Favorites, Mambo, then the organisers and the player's own categories together from A to Z. Organisers
	# only (owner 2026-12-17: "by year sorting is unnecessary"): each row's year shows in the track list beside it.
	_sort_box.add_child(_sort_chip("All tracks   %d" % tracks.all_tracks().size(), "", tracks.all_tracks().size(), true))
	var fav_count: int = tracks.all_tracks().filter(func(t: Dictionary) -> bool: return is_favorite(str(t.get("id")))).size()
	var fav_chip: Button = _sort_chip("Favorites   %d" % fav_count, FAVORITES, fav_count, true)
	fav_chip.icon = Icons.get_icon("star_solid")
	fav_chip.add_theme_constant_override("icon_max_width", 18)
	fav_chip.add_theme_color_override("icon_normal_color", UI.ACCENT)
	fav_chip.add_theme_color_override("icon_pressed_color", UI.ACCENT)
	fav_chip.add_theme_color_override("icon_hover_color", UI.ACCENT)
	_sort_box.add_child(fav_chip)
	var rest: Array = [[PINNED_SERIES, null]]
	for org: String in orgs:
		if org != PINNED_SERIES:
			rest.append([org, null])
	for cat: Dictionary in _categories():
		rest.append([str(cat.get("name", "")), cat])
	rest.sort_custom(func(a: Array, b: Array) -> bool:
		if (str(a[0]) == PINNED_SERIES and a[1] == null) != (str(b[0]) == PINNED_SERIES and b[1] == null):
			return str(a[0]) == PINNED_SERIES and a[1] == null
		return str(a[0]).naturalnocasecmp_to(str(b[0])) < 0)
	for entry: Array in rest:
		if entry[1] is Dictionary:
			var renaming: bool = not _cat_naming.is_empty() and str(_cat_naming[0]) == str(entry[0])
			_sort_box.add_child(_category_entry() if renaming else _category_chip(entry[1]))
		else:
			_sort_box.add_child(_sort_chip("%s   %d" % [entry[0], int(org_counts[entry[0]])], str(entry[0]), int(org_counts[entry[0]]), true))
	# "New category" stays below the list, whatever it is scrolled to.
	if _cat_naming.is_empty() or str(_cat_naming[0]) == "":
		_new_cat_box.add_child(_category_entry())

	UI.clear(_list)
	_rows.clear()
	var list: Array = listed_tracks()
	for track: Dictionary in list:
		var id: String = str(track.get("id"))
		var best: int = main.best_of(track)
		var hint: String = _describe(tracks.label_of(track), tracks)
		hint = "%s  ·  %s" % [tracks.series_of(track), hint]
		var row: Button = UI.row(str(track.get("name", "Track")), hint, UI.time_text(best) if best > 0 else "", 54.0)
		row.tooltip_text = str(track.get("name", "Track"))
		(row.get_node("Box/Text/Title") as Label).add_theme_font_size_override("font_size", 17)
		row.pressed.connect(_row_pressed.bind(id))
		var row_box: HBoxContainer = row.get_node("Box")
		var star: Button = _star_button(id)
		row_box.add_child(star)
		row_box.move_child(star, 0)
		var sorter: Button = _folder_button(id)
		row_box.add_child(sorter)
		row_box.move_child(sorter, 1)
		_list.add_child(row)
		_rows[id] = row
	_size_browser()
	if list.is_empty():
		var empty: String = "No tracks here yet. Make one with New track."
		if _series == FAVORITES:
			empty = "No favorites yet. Star a track in the list (the star on its left)."
		elif _series == PINNED_SERIES:
			empty = "No tracks in Mambo yet."
		elif _series == OWN_SERIES:
			empty = "Nothing here yet. Make a track with New track, or put a friend's track file into the My Tracks folder (the folder button below)."
		elif _series.begins_with(CATEGORY):
			empty = "Nothing in this category yet. Open All tracks and press the folder button on a track to put it in."
		var note: Label = UI.label(empty, &"HintLabel", 15)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(note)
	_styled = -1
	refresh_selection()


# Owner 2026-12-18: "make the race selector fixed size" (marked about a third of the screen above the bar): one height
# whatever the list holds - both columns scroll inside it - never more than the room above the bar.
const BROWSER_LIST_HEIGHT: float = 280.0


func _size_browser() -> void:
	var room: float = get_rect().size.y - (EDGE + BAR_HEIGHT + POPUP_GAP) - EDGE - 40.0
	var h: float = minf(BROWSER_LIST_HEIGHT, maxf(room - 50.0, 160.0))
	_scroll.custom_minimum_size = Vector2(0, h)
	_sort_scroll.custom_minimum_size = Vector2(SORT_POPUP_WIDTH, h + 50.0 - 46.0)     # less the New category row under it
	if _track_popup.visible:
		_track_popup.offset_top = _track_popup.offset_bottom      # height only: the width stays as _open_popup set it


func _show_toast(text: String, on: bool) -> void:
	_toast_label.text = text
	_toast_label.add_theme_color_override("font_color", _accent() if on else Color(0.75, 0.78, 0.85))
	# Grow left and up from the bottom-right corner it hangs on (reset_size would grow it to the right, off screen).
	var need: Vector2 = _toast.get_combined_minimum_size()
	_toast.offset_left = _toast.offset_right - need.x
	_toast.offset_top = _toast.offset_bottom - need.y
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.4)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)


func _row_pressed(id: String) -> void:
	main.select_track(id)
	close_drawer()


func refresh_selection() -> void:
	var tracks: RefCounted = main.tracks
	var selected: String = main.track_id
	for id: String in _rows:
		(_rows[id] as Button).set_pressed_no_signal(id == selected)
	var track: Dictionary = tracks.get_track(selected)
	var has: bool = not track.is_empty()
	_sel_badge.text = ""
	_sel_badge.visible = false
	if has:
		var mirrored: bool = bool(tracks.prefs.get("mirror", false))
		_sel_title.text = str(track.get("name", "Track")) + ("  (mirrored)" if mirrored else "")
		_sel_hint.text = "%s  ·  %s" % [tracks.series_of(track), _describe(tracks.label_of(track), tracks)]
		_selector.tooltip_text = "%s\n%s\nClick to choose another track" % [_sel_title.text, _sel_hint.text]
		var best: int = main.best_of(track)
		_sel_note.text = ("Best  " + UI.time_text(best)) if best > 0 else "No time yet"
	else:
		_sel_title.text = "No track"
		_sel_hint.text = "Open the list and make one with New track"
		_sel_note.text = ""
	_refresh_laps_pick(track)
	_start.disabled = not has or not main.course.can_race()
	# In a race the game's own side bar has Resume race / End race; this button then starts the race over.
	var handler: Node = Game.track_handler()
	var racing: bool = handler != null and bool(handler.call("has_track"))
	_start.text = "Restart race" if racing else "Start race"
	# Ranked races carry the crown.
	_start.icon = Icons.get_icon("crown", 22) if _ranked_now() else null
	_start.add_theme_constant_override("icon_max_width", 22)
	_start.tooltip_text = "Start this race over from the start pad. Resume race and End race are in the side bar." if racing else "Timed laps. Fly (side bar) is free flight on this track."
	_delete.visible = has and not bool(track.get("builtin", false))
	_export.visible = _delete.visible
	refresh_board()


# Ranked turns the page's accent letters and borders gold, with the crown on fire; practice keeps the normal look
# (owner 2026-12-17: "when in open race the UI is normal when in ranked the UI letter and borders turn golden").
# Recolouring walks the whole page (every row of the list), so it runs only when the look changes or the rows are new,
# not on every click on another track (owner 2026-12-25: "there feels like a delay").
var _styled: int = -1


func _style_board(on: bool) -> void:
	_ranked.set_pressed_no_signal(on)
	var own: bool = not main.course.track.is_empty() and not bool(main.course.track.get("builtin", false))
	_ranked.disabled = own
	_ranked.tooltip_text = OWN_NOTE if own else RANKED_TIP
	if _styled == int(on):
		return
	_styled = int(on)
	_board.add_theme_stylebox_override("panel", UI.flat(UI.PANEL_BG, 10, GOLD if on else UI.ACCENT, 2, 16))
	_board_crown.modulate = Color(GOLD.r / 0.89, GOLD.g / 0.89, GOLD.b / 0.89) if on else Color(UI.ACCENT.r / 0.89, UI.ACCENT.g / 0.89, UI.ACCENT.b / 0.89)
	_board_fire.visible = on
	(_board_crown.material as ShaderMaterial).set_shader_parameter("on", on)
	_board_head.text = "Leaderboard  ·  Ranked" if on else "Leaderboard  ·  off"
	_board_head.add_theme_color_override("font_color", GOLD if on else UI.ACCENT)
	_tint_tree(self, on)


func _accent() -> Color:
	return GOLD if _ranked_now() else UI.ACCENT


# Is the shown track raced Ranked? Own and edited tracks never are (tracks.gd ranked()).
func _ranked_now() -> bool:
	return main.tracks.ranked(main.course.track)


# Swaps the accent blue and gold in letters and borders (and the lit switches' fill) through the page. The board's
# own rows keep their medal colours.
const LIT_FILLS: Array = [[Color(0.1, 0.45, 0.58), Color(0.42, 0.33, 0.06)], [Color(0.13, 0.52, 0.66), Color(0.5, 0.4, 0.08)],
		[Color(0.1, 0.22, 0.3), Color(0.27, 0.22, 0.06)]]


static func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.03


static func _swap(col: Color, pairs: Array, gold: bool) -> Color:
	for pair: Array in pairs:
		var from: Color = pair[0] if gold else pair[1]
		var to: Color = pair[1] if gold else pair[0]
		if _near(col, from):
			return Color(to.r, to.g, to.b, col.a)
	return col


func _tint_tree(node: Node, gold: bool) -> void:
	if node == _board_list:
		return
	if node is Control:
		var c: Control = node
		var text_pairs: Array = [[UI.ACCENT, GOLD]]
		if c.has_theme_color_override("font_color"):
			var col: Color = c.get_theme_color("font_color")
			var swapped: Color = _swap(col, text_pairs, gold)
			if swapped != col:
				c.add_theme_color_override("font_color", swapped)
		for box_name: String in ["panel", "normal", "hover", "pressed", "hover_pressed"]:
			if c.has_theme_stylebox_override(box_name):
				var sb: StyleBoxFlat = c.get_theme_stylebox(box_name) as StyleBoxFlat
				if sb != null:
					sb.border_color = _swap(sb.border_color, text_pairs, gold)
					sb.bg_color = _swap(sb.bg_color, LIT_FILLS, gold)
	for child: Node in node.get_children():
		_tint_tree(child, gold)


func refresh_board() -> void:
	if _board == null:
		return
	_style_board(_ranked_now())
	UI.clear(_board_list)
	var id: String = main.shown_id()
	var track: Dictionary = main.course.track
	if track.is_empty():
		_board_title.text = "Select a track"
		_board_drone.text = ""
		_splits_panel.visible = false
		return
	_board_title.text = "%s  ·  %s" % [str(track.get("name", "Track")), _laps_text(int(track.get("laps", 3)))]
	var drone: Dictionary = main.tracks.drone_of(track)
	var specs: Dictionary = drone.get("specs", {})
	# One short line (owner 2026-12-17: "no need for a huge description"); the values are in its tooltip.
	var ranked: bool = _ranked_now()
	# Practice: the drone the player has picked is the one that flies.
	_board_drone.text = "%s  ·  %s" % [Game.vehicle_name(str(drone.get("vehicle")) if ranked else Game.vehicle_id()), "locked" if ranked else "practice"]
	_board_drone.tooltip_text = ("Flight values, the same for every pilot:\n" + Game.specs_list(specs)) if ranked else "Practice: any drone, your own tuning (pick it on the Drone page). This track is made for the %s." % Game.vehicle_name(str(drone.get("vehicle")))
	if not bool(track.get("builtin", false)):
		var own_note: Label = UI.label(OWN_NOTE, &"HintLabel", 15)
		own_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_board_list.add_child(own_note)
		_refresh_splits(id, [])
		_refresh_laps(id, track)
		return
	main.online.want(track, true)
	var records: Array = main.board_records(track) if ranked else []
	if ranked:
		_board_title.text += "  ·  online" if main.online.rows(track) is Array else "  ·  on this PC"
	for i: int in mini(records.size(), BOARD_ROWS):
		_board_list.add_child(_board_row(records[i], i))
	# The player always has a row: "## <name> 00:00:00" until they have a time (owner 2026-12-17).
	# Only the top ten show; the player always has a row: their place with a trash bag when outside the top ten, or
	# "## <name> 00:00:00" before their first time (owner 2026-12-17).
	var pilot_name: String = Game.pilot_name()
	var own: int = -1
	for k: int in records.size():
		if main.own_record(records[k]):
			own = k
			break
	if own < 0:
		_board_list.add_child(_board_row({"pilot": pilot_name}, -1))
	elif own >= BOARD_ROWS:
		_board_list.add_child(_board_row(records[own], int(records[own].get("rank", own + 1)) - 1))
	_refresh_splits(id, main.tracks.records(id) if ranked else [])
	_refresh_laps(id, track)


func _refresh_laps(id: String, track: Dictionary) -> void:
	var laps: Node = main.laps
	_laps_panel.visible = laps != null and not track.is_empty() and main.course.can_race()
	if not _laps_panel.visible:
		return
	var st: Dictionary = laps.stats(id)
	var bl: Dictionary = st.get("best_lap", {})
	var b3: Dictionary = st.get("best3", {})
	var ranked: bool = _ranked_now()
	_laps_best.text = "Best lap   " + ((UI.time_text(int(bl["ms"])) + "   " + str(bl.get("date", "")).replace("T", " ").left(10)) if not bl.is_empty() else ("-" if ranked else "-   (kept in Ranked)"))
	_laps_b3.text = "Best 3 laps in a row   " + ((UI.time_text(int(b3["ms"])) + "   " + str(b3.get("date", "")).replace("T", " ").left(10)) if not b3.is_empty() else "-")
	var sess: Array = laps.session if laps.session_track == main.tracks.lap_free(id) else []
	if sess.is_empty():
		_laps_session.text = "This session: no laps yet"
	else:
		var c3: Array = laps.session_best_consecutive(3)
		_laps_session.text = "This session: %s  ·  best %s%s" % [_laps_text(sess.size()), UI.time_text(laps.session_best_lap()),
				("  ·  3 in a row " + UI.time_text(int(c3[0]))) if not c3.is_empty() else ""]
	var n: int = main.course.checkpoints().size()
	_sec_from.max_value = maxi(n, 1)
	_sec_to.max_value = maxi(n + 1, 2)
	if _sec_to.value <= _sec_from.value:
		_sec_to.value = minf(_sec_from.value + 1.0, _sec_to.max_value)


# One leaderboard row; index -1 is the player's empty row ("## <name> 00:00:00").
func _board_row(rec: Dictionary, i: int) -> PanelContainer:
	var leader: bool = i == 0
	var empty: bool = i < 0
	var medal: Color = UI.MEDALS[i] if i >= 0 and i < 3 else Color(0, 0, 0, 0)
	var row: PanelContainer = PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", UI.flat(Color(GOLD.r, GOLD.g, GOLD.b, 0.13) if leader else UI.ROW_BG, 5, Color(GOLD.r, GOLD.g, GOLD.b, 0.7) if leader else Color(0, 0, 0, 0), 1 if leader else 0, 5))
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	# Top three: a numbered crown, gold / silver / bronze (owner 2026-12-17); the rest their place number.
	if i >= 0 and i < 3:
		line.add_child(UI.crown_badge(i + 1, 28, 13, 52.0))
	elif i >= BOARD_ROWS:
		line.add_child(UI.trash_place(i + 1, 30, 12, 52.0))
	else:
		var place: Label = UI.label("##" if empty else "%d" % (i + 1), &"", 16, Color(0.7, 0.72, 0.78))
		place.custom_minimum_size = Vector2(52, 0)
		place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_child(place)
	var pilot: Label = UI.label(str(rec.get("pilot", "Pilot")), &"", 16, medal)
	pilot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pilot.clip_text = true
	line.add_child(pilot)
	var date: Label = UI.label(str(rec.get("date", "")).replace("T", " ").left(10), &"HintLabel", 12)
	date.custom_minimum_size = Vector2(84, 0)
	line.add_child(date)
	var time: Label = UI.label("00:00:00" if empty else UI.time_text(int(rec.get("time_ms", 0))), &"", 16, medal)
	time.custom_minimum_size = Vector2(80, 0)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(time)
	if empty:
		row.modulate = Color(1, 1, 1, 0.6)
	return row


# The split stack: for every gate passed in a run, the time since the last gate in the best run and in the latest
# run, and how far the latest run is ahead (-) or behind (+) the best at that gate.
func _refresh_splits(id: String, records: Array) -> void:
	UI.clear(_splits_list)
	var best: Array = records[0].get("splits", []) if not records.is_empty() else []
	var latest: Array = (main.tracks.last_run.get(id, {}) as Dictionary).get("splits", [])
	# Nothing to compare before the first finished race: no empty panel.
	_splits_panel.visible = best.size() >= 2 or latest.size() >= 2
	if not _splits_panel.visible:
		return
	var gates: int = maxi(main.course.checkpoints().size(), 1)
	var count: int = maxi(best.size(), latest.size())
	for k: int in range(1, count):
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 0)
		var lap: int = (k - 1) / gates + 1
		var gate: int = k % gates + 1
		var name_text: String = "Finish" if k == count - 1 else "Lap %d  ·  gate %d" % [lap, gate]
		var label: Label = UI.label(name_text, &"", 14, Color(0.78, 0.8, 0.86))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(label)
		var seg_best: int = int(best[k]) - int(best[k - 1]) if k < best.size() else -1
		var seg_last: int = int(latest[k]) - int(latest[k - 1]) if k < latest.size() else -1
		for value: int in [seg_best, seg_last]:
			var c: Label = UI.label(UI.time_text(value) if value >= 0 else "", &"", 14)
			c.custom_minimum_size = Vector2(82, 0)
			c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			line.add_child(c)
		var delta_text: String = ""
		var delta_color: Color = Color(1, 1, 1)
		if k < best.size() and k < latest.size():
			var delta: int = int(latest[k]) - int(best[k])
			delta_text = ("+" if delta > 0 else "-") + ("%.2f" % (absf(float(delta)) / 1000.0))
			delta_color = BAD if delta > 0 else GOOD
		var d: Label = UI.label(delta_text, &"", 14, delta_color)
		d.custom_minimum_size = Vector2(76, 0)
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(d)
		_splits_list.add_child(line)
	_splits_scroll.custom_minimum_size = Vector2(0, clampf(float(count - 1) * 22.0, 22.0, 300.0))

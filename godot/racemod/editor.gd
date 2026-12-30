extends Control
# Track editor. Shown instead of the pause menu's pages, over the live view of the level.
#   Drag a gate from the list into the level (or click it, then click in the level). A see-through ghost shows
#   where and how it will stand: green on the ground, cyan when it snaps onto a matching gate (stack modules on
#   their own kind, flags on a gate's top corner), red where it cannot go.
#   Positions snap to the zone's grid (G cycles grid / fine grid / 5-90 cm / free) and always to the ground below.
#   Selected gate: square slots on its top corners add a flag, triangle slots on top and at the sides add a gate
#   (the gate below turns into its stack module, so a double or triple stack is the real stacked model). Move tool:
#   arrows along the gate's own axes and a ring round them to turn it (one gizmo since 2026-12-21). Every edit can be undone (Ctrl+Z / Ctrl+Y).

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Course = preload("res://racemod/course.gd")
const Icons = preload("res://racemod/icons.gd")
const RacePage = preload("res://racemod/race_page.gd")
const AutoLine = preload("res://racemod/autoline.gd")
const CurveFit = preload("res://racemod/curve_fit.gd")
const Sets = preload("res://racemod/sets.gd")
const Picker = preload("res://racemod/picker.gd")
# A pass added in the editor leaves its line choices to the auto line (autoline.gd); the track maker can set any of
# them himself in the pass's advanced settings.
const AUTO_GATE: Array = ["dir", "entry", "exit"]
const AUTO_FLAG: Array = ["side", "move"]

const PAD: int = -2
const NONE: int = -1
const GHOST_OK: Color = Color(0.3, 1.0, 0.5)
const GHOST_SNAP: Color = Color(0.25, 0.85, 1.0)
const GHOST_BAD: Color = Color(1.0, 0.22, 0.18)
const DRAG_START_PIXELS: float = 6.0
# Snap steps (owner's note 2026-12-16): turning in 5, 10, 15, 45 or 90 degrees; moving on the racing-guide grid,
# its fine grid, in 5 / 10 / 15 / 45 / 90 cm steps, or free.
const ROT_STEPS: Array = [5.0, 10.0, 15.0, 45.0, 90.0]
const MOVE_STEPS: Array = [-1.0, -2.0, 0.05, 0.10, 0.15, 0.45, 0.90, 0.0]
# Race gate sets (owner 2026-12-16: "every color scheme is a set and it should have all the pieces"): per colour
# scheme a start gate (the scheme with its two main colours swapped), the gate, its stack module (doubles and
# triples stacked in the same print; side by side is the gate itself), a dive gate, an arch and the flags: PVC flag
# and feather flag, each also inverted (start-gate colours), taller (PVC flag 20 %, feather flag 44 %: owner 2026-12-17), and taller inverted.
# The stack slot adds the same set's gate; any gate dropped close on top of or beside another still snaps to it.
# The pieces, their colours and styles are in sets.gd.
var SETS: Dictionary = Sets.build()
var _set_index: Dictionary = Sets.index(SETS)
# A gate with no stack module of its own that becomes another model when a gate is added on top of it.
var TOP_UPGRADE: Dictionary = Sets.top_upgrades()
# A piece that becomes another model when it goes on top of one of its kind: the MCK cube's upper cube has no
# bottom square, so a double stack has no doubled tubes in the joint. STACK_BASE turns it back on the ground.
# Palette width: the class tabs and two tile columns need 398 px (at 372 the panel grew under the drone panel).
const PALETTE_W: float = 404.0
const STACK_TOP: Dictionary = {"C27h": "C27i", "C27j": "C27k", "RGC": "RGCT", "C27a": "C27l"}
# Lift tower gates (owner 2026-12-17: "a height button that turns it into a tower gate of variable height max height is
# 3 gates and min is just the normal gate ... support structure that snaps to the ground and a long shaft that can go
# under the map"): the 7x6 set gate (and its stack module) <-> its tower version on a 5.2 m shaft; the stand (TOWER_BASE)
# is drawn under a tower gate that stands on the ground (course.gd), not under one stacked on another gate.
var TOWER_OF: Dictionary = Sets.towers()
const TOWER_BASE: String = "ZTB"
const LIFT_MAX: float = 2.0 * 2.471            # two stack pitches: the gate's top at three gates high
const LIFT_LEAST: float = 0.65                 # the banner under a raised gate (tools/tower_cloth.py) just clears the grass
const MAX_STACK: int = 20                      # gates in one column (owner: "make the max stackable to 20")
const STACK_BASE: Dictionary = {"C27i": "C27h", "C27k": "C27j", "RGCT": "RGC", "C27l": "C27a"}
# RaceGOW lattice cells (24 in PVC cubes on the whoop room's grid): every face is an opening to fly through.
const LATTICE: Array = ["RGC", "RGCT"]
# Everything on the RaceGOW 24 in lattice (owner 2026-12-17: "add in racegow pole and gate that can be dragged in level
# to stack and make the racegow track"): cells, the gate RGG (a cell's front face) and the pole RGV (its front left
# post). All have their origin at a cell centre, so they snap, stack and sit side by side the same way.
const LATTICE_SNAP: Array = ["RGC", "RGCT", "RGG", "RGV"]
# Cubes (owner 2026-12-17: "for cubes mark them as 4 gates so the maker just sets in the order and the line does its
# thing and they should also be able to stackable on all sides except bottom"): RaceGOW cells and MCK cubes go into
# the race order as their four side faces, and other cubes snap onto their top and all four sides at any level.
const CUBES: Array = ["RGC", "RGCT", "RGG", "RGV", "C27h", "C27i", "C27j", "C27k", "C27g"]
const SLOT_FLAG: Color = Color(0.25, 0.85, 1.0)
const SLOT_GATE: Color = Color(1.0, 0.32, 0.78)
# Blender's axis colours: X red, Y green, Z blue.
const AXIS_X: Color = Color(0.93, 0.27, 0.33)
const AXIS_Y: Color = Color(0.49, 0.78, 0.18)
const AXIS_Z: Color = Color(0.24, 0.53, 0.95)
const RING_YAW: Color = Color(1.0, 0.76, 0.2)   # gold: apart from the cyan selection circle
const GIZMO_PX: float = 80.0
const RING_COLOR: Color = Color(1.0, 0.7, 0.2)
const HANDLE_PIXELS: float = 18.0
const REFIT_KINK_DEG: float = 55.0   # a re-laid drawn stretch turning sharper than this per 0.25 m gets room before a kept gate way
# Drawn-line refit warnings (line QA r4 2026-12-22): race-order slot -> why the stretch into it could not be laid clean.
var _refit_warn: Dictionary = {}
var refit_debug: Array = []         # what the refit tried where nothing was clean (tests)
var refit_debug_off: bool = true    # tests: where along the stretch each kink is
# The hint bar keeps to the few keys needed all the time; the ? button lists every key (owner's UX review 2026-12-17).
const HINT_GATES: String = "Q / E turn  ·  F flip  ·  Del remove  ·  middle-drag orbit  ·  right-drag forward / back  ·  WASD move  ·  wheel zoom  ·  ? all keys"
const HINT_LINE: String = "Drag a point: move  ·  Shift + click or box: select more  ·  click a point or gate: its 2 handles (Alt: one side)  ·  Shift + drag: height  ·  click the line: add  ·  Del remove  ·  . frame"
# Handle markers of the drawn racing line.
const HANDLE_COLOR: Color = Color(1.0, 0.95, 0.35)
# The full list behind the ? button and the ? key (owner 2026-12-21: "put all the hints and shortcuts in a list that can
# be accessed by pressing the ? button"): sections of [keys, what they do]; an empty key is a plain hint.
const HELP: Array = [
	["Pieces", [
		["click", "select a piece (a gate or flag picks the gate tool, the racing line the Line tool)"],
		["1 or 2 / 3", "Move and turn tool / Line tool"],
		["drag the arrows / the gold ring", "move the selected piece along its sides / turn it (the sweep shows by how much)"],
		["drag the blue up arrow", "a gate's height: from the normal gate up to a tower three gates high"],
		["Q / E", "turn the selected piece (several selected: they turn together round their centre)"],
		["R", "turn it a quarter turn (90 degrees)"],
		["wheel while dragging", "turn the piece you are placing or dragging"],
		["F", "flip its direction"],
		["Shift + click", "add to / take out of the selection (drag one: they all move)"],
		["drag on empty ground", "box select (Shift adds, Ctrl takes away)"],
		["Shift + D", "duplicate the selection (not in the race order)"],
		["Ctrl + D", "duplicate it into the race order"],
		["Ctrl + C / Ctrl + V", "copy the selection / paste it (on this or any other track)"],
		["Del, Backspace or X", "remove the selected piece(s) (what stood on them settles down)"],
		["Shift + Del", "remove its whole stack and group"],
		["Shift while placing", "keep placing more of the same piece"],
		["right-click while placing", "cancel the new piece"],
		["Ctrl + Z / Ctrl + Y", "undo / redo (Ctrl + Shift + Z redoes too)"],
		["Ctrl + S", "save (the track stays open)"],
		["Esc", "cancel a drag, else drop the selection, else leave the builder"]]],
	["Snapping and display", [
		["G", "move increment: guide grid, fine grid, 5-90 cm"],
		["Shift + Tab", "move snapping on / off"],
		["Ctrl while dragging", "snapping the other way round for that drag"],
		["T", "turn snap: 5, 10, 15, 45, 90 degrees"],
		["C", "path cone spacing: Ref, Auto, 0.5-6 m"],
		["N", "race order numbers on the gates on / off (the 123 button)"]]],
	["Racing line (Line tool)", [
		["click the line", "add a shaping point"],
		["drag a point", "bend the line"],
		["Shift + drag", "change its height"],
		["Shift + click", "add points to the selection (drag one: they all move)"],
		["drag on empty ground", "box select (Shift adds, Ctrl takes away)"],
		["click a point or gate", "show its 2 handles (Alt: move one side only)"],
		["Shift + D", "duplicate the points (click puts them down, right-click cancels)"],
		["drag onto a centre dot", "a point dropped on a gate's centre dot or a flag's dot snaps on: the gate joins the race order there"],
		["Del", "remove the point(s); on a gate: disconnect that pass, its number stays"],
		["Shift + Del on a gate", "take it out of the race order, the later gates move up one"]]],
	["View", [
		[".  (numpad . too)", "frame the selection (nothing selected: the whole track)"],
		["Home", "frame the whole place"],
		["middle-drag", "orbit (like Blender)"],
		["right-drag", "move the view forward and back"],
		["Shift + middle-drag, W A S D or arrow keys", "move"],
		["Ctrl + middle-drag, wheel", "zoom"],
		["numpad 7 / 1 / 3", "top, front, side view (Ctrl: back, other side)"],
		["numpad 5", "orthographic on / off"],
		["numpad 9", "view from the opposite side"],
		["numpad 4 6 8 2", "orbit in 15 degree steps"],
		["V / Shift + V", "pilot's eye: the next / the previous gate as the pilot comes in"],
		["Ctrl + F1-F4", "save the view"],
		["Shift + F1-F4", "go to a saved view"]]],
	["Hints", [
		["", "New pieces stay out of the race order until you connect them: Line tool, drag from a gate's centre dot to the next one, or select it and press Add to the race order."],
		["", "Pieces left out of the race order stay on the map as obstacles. With the 123 switch on they have no number."],
		["", "Select one piece to type its X / Z (metres from the middle of the place) and turn; gates on their own also take a tilt, and pieces without the tower slider a height."],
		["", "Select one or more pieces for Copy, Paste, Save piece (your own palette piece), Mirror and Repeat (copies in a row)."],
		["", "The play button on a piece's Order line flies the track from that gate. In that flight: R starts again, B comes back here."],
		["", "Select nothing to see the track tabs: Order (drag rows, Reverse), Checks, Info (author), Share (share code, file) and Views (saved views, pilot's eye)."],
		["", "Pieces palette: pick the kind of piece, its size, then the colour and the print style; the half-filled circle swaps the two colours. Every piece is in the list once, in what you picked."],
		["", "Select placed set gates or flags to change their colour, style or swap in the panel on the right (box select a whole track to change it all)."],
		["", "Search finds pieces by name, size or colour (\"flag red\"). Right-click a piece to star it; the star button shows your starred and saved pieces."],
		["", "The track saves a draft every 20 seconds. If the game closes first, the Racing page offers Restore unsaved."],
		["", "Racing page: clicking a track edits a copy; the pen on your own tracks edits the original. Paste a share code from the editor menu there."],
		["? or the ? button", "this list (Esc or ? closes it)"]]],
]
var _help_panel: PanelContainer
var _help_button: Button

var main: Node
var track: Dictionary = {}
var dirty: bool = false
var selected: int = NONE
# Shift + click (owner 2026-12-18: "multi select using shift click"): the other selected pieces; `selected` is the
# active one (its panel and gizmo), like Blender's active object.
var _multi: Array = []
var _multi_rings: Array = []
var move_snap: int = 0
var rot_snap: int = 2
var tool_mode: String = "move"
var flag_choice: String = ""
var _flag_kind: int = 0
var class_filter: String = ""
var _picker: Picker = Picker.new()
var _search: LineEdit = null
var _mine_button: Button = null

var _drag: Dictionary = {}
var _ghost: Node3D
var _ghost_color: Color = Color(0, 0, 0, 0)
var _arrow: MeshInstance3D
var _ring: MeshInstance3D
var _grid: MeshInstance3D
var _cam_drag: int = 0
var _press_pos: Vector2 = Vector2.ZERO
var _drop_ms: int = -100000
var _connect_preview: Node3D
var _dot_mats: Dictionary = {}
var _pending_pick: int = NONE

var _name_edit: LineEdit
var _drone_button: Button
var _drone_panel: PanelContainer
var _drone_box: VBoxContainer
var _laps: SpinBox
var _snap_button: Button
var _status: Label
# Obstacles on the track (owner 2026-12-19): every gate, flag and other piece, cones left out, one total.
var _count_label: Label
var _palette_box: VBoxContainer
var _class_buttons: Dictionary = {}
var _sel_panel: PanelContainer
var _sel_box: VBoxContainer
var _sel_scroll: ScrollContainer
var _hint: Label
var _solid: Array = []
var _turn_snap_button: Button
var _cones_toggle: Button
var _cone_button: Button
var _ortho_button: Button
var _view_title: Label
var _tool_buttons: Dictionary = {}
var _undo_button: Button
var _redo_button: Button
var _history: Array = []
var _history_at: int = -1
var _handles: Node3D
var _slots: Array = []
var _hover_slot: int = -1
var _gizmo: Dictionary = {}
var _gizmo_root: Node3D
var _gizmo_hover: String = ""
var _snap_popup: PopupMenu
var _magnet: Button
var _turn_magnet: Button
# Line tool: the selected shaping point (index in track "line_shape"), the one being dragged, and their markers.
var _line_sel: int = -1
# Shift + click on race-line points (owner 2026-12-18: "shift select and delete should also work on the curve points"):
# the other selected points; _line_sel is the active one.
var _line_multi: Array = []
# The gate crossing selected in the Line tool (its route slot), whose two curve handles show.
var _line_gate: int = -1
var _line_drag: Dictionary = {}
var _line_root: Node3D
var _line_built_ms: int = 0
# Stretches of the line (one route entry to the next) taken apart by an order change, kept so they come back as
# they were when the same two are put together again: "<from>><to>" -> {"points", "h_out", "h_in", "ends"}.
var _line_stash: Dictionary = {}
# Set by an edit that already re-laid the drawn line's points for the new race order (see _remap_line_shape).
var _remap_skip: bool = false
# Box select (drag on empty ground, like Blender): {"mouse", "moved", "tool"} while the box is drawn.
var _box: Dictionary = {}
var _box_panel: Panel
# The arrows under the gates that show which way each pass is flown, rebuilt when the route or the pieces change.
var _arrow_root: Node3D
var _arrow_hash: int = 0
# Race-order numbers on the gates (owner 2026-12-21: "a switch that shows the race order as numbers on the gates").
var _num_root: Node3D
var _num_hash: int = 0
var _numbers_toggle: Button
var _outline_mats: Dictionary = {}
const MERGE_PIXELS: float = 28.0


func _init() -> void:
	name = "ZRTrackEditor"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


# ---------------------------------------------------------------------------------------------------- build

func build(p_main: Node) -> void:
	main = p_main

	var top: PanelContainer = UI.panel(12)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 16
	top.offset_right = -16
	top.offset_top = 16
	top.offset_bottom = 80
	add_child(top)
	_solid.append(top)
	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	top.add_child(bar)
	var back: Button = UI.icon_button("back", "Back to the Racing page (asks before leaving unsaved changes)", 44)
	back.pressed.connect(request_exit)
	bar.add_child(back)
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(300, 44)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.size_flags_stretch_ratio = 3.0
	_name_edit.placeholder_text = "Track name"
	_name_edit.max_length = 40
	_name_edit.text_changed.connect(func(text: String) -> void:
		track["name"] = text.strip_edges()
		_mark_dirty())
	_name_edit.text_submitted.connect(func(_t: String) -> void: _name_edit.release_focus())
	bar.add_child(_name_edit)
	bar.add_child(UI.label("Laps", &"HintLabel", 16))
	_laps = SpinBox.new()
	_laps.min_value = 1
	_laps.max_value = 50
	_laps.custom_minimum_size = Vector2(90, 44)
	_laps.value_changed.connect(func(v: float) -> void:
		track["laps"] = int(v)
		_mark_dirty())
	bar.add_child(_laps)
	_drone_button = UI.icon_text_button("drone", "Drone", false, Vector2(230, 44))
	_drone_button.toggle_mode = true
	_drone_button.clip_text = true
	_drone_button.tooltip_text = "The drone this track is raced with, and its flight values"
	_drone_button.toggled.connect(func(on: bool) -> void:
		_drone_panel.visible = on
		_place_view_title()
		_refresh_drone())
	bar.add_child(_drone_button)
	# Snapping as in Blender's header, move and turn each on their own: a magnet switches it on and off, the menu
	# beside it holds the increment. Fixed widths, so nothing in the bar shifts when a label changes.
	for turn: bool in [false, true]:
		var snap_row: HBoxContainer = HBoxContainer.new()
		snap_row.add_theme_constant_override("separation", 2)
		bar.add_child(snap_row)
		var magnet: Button = UI.icon_toggle("magnet", ("Turn snapping" if turn else "Move snapping (Shift + Tab)") + ". Hold Ctrl while dragging for the opposite", 44, 22)
		magnet.set_pressed_no_signal(bool(main.tracks.prefs.get("turn_snap_on" if turn else "snap_on", true)))
		UI.sync_toggle(magnet)
		magnet.toggled.connect(func(_on: bool) -> void: toggle_snap(turn))
		snap_row.add_child(magnet)
		var menu: Button = UI.icon_text_button("rotate" if turn else "move", "", false, Vector2(96 if turn else 150, 44), 18)
		menu.clip_text = true
		menu.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		menu.tooltip_text = "Turn increment (T cycles)" if turn else "Move increment (G cycles)"
		menu.pressed.connect(_open_snap_menu.bind(turn))
		snap_row.add_child(menu)
		if turn:
			_turn_magnet = magnet
			_turn_snap_button = menu
		else:
			_magnet = magnet
			_snap_button = menu
	_snap_popup = PopupMenu.new()
	_snap_popup.id_pressed.connect(_on_snap_menu)
	add_child(_snap_popup)
	_cones_toggle = UI.icon_toggle("cones", "Path cones: saucer cones along the path between gates", 44, 22)
	_cones_toggle.set_pressed_no_signal(bool(main.tracks.prefs.get("cones", true)))
	UI.sync_toggle(_cones_toggle)
	_cones_toggle.toggled.connect(func(on: bool) -> void: main.set_pref("cones", on))
	var cone_row: HBoxContainer = HBoxContainer.new()
	cone_row.add_theme_constant_override("separation", 2)
	bar.add_child(cone_row)
	cone_row.add_child(_cones_toggle)
	_numbers_toggle = UI.icon_toggle("numbers", "Race order numbers on the gates (N)", 44, 22)
	_numbers_toggle.set_pressed_no_signal(bool(main.tracks.prefs.get("order_numbers", false)))
	UI.sync_toggle(_numbers_toggle)
	_numbers_toggle.toggled.connect(func(on: bool) -> void: set_order_numbers(on))
	cone_row.add_child(_numbers_toggle)
	cone_row.move_child(_numbers_toggle, 0)
	# Cone spacing: a menu like the snap increments (the cones toggle beside it shows or hides them).
	_cone_button = UI.icon_text_button("chevron_down", "Auto", false, Vector2(104, 44), 16)
	_cone_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cone_button.clip_text = true
	_cone_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cone_button.tooltip_text = "Path cone spacing (C cycles): the reference course's cones (Ref), one grid step (Auto) or 0.5 to 6 m"
	_cone_button.pressed.connect(_open_cone_menu)
	cone_row.add_child(_cone_button)
	_count_label = UI.label("", &"HintLabel", 15)
	_count_label.custom_minimum_size = Vector2(150, 0)
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.tooltip_text = "Obstacles on the track: gates, flags and every other piece (a stacked gate counts on its own, a pipe lattice counts once). Cones are not counted."
	bar.add_child(_count_label)
	_status = UI.label("", &"HintLabel", 15)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.custom_minimum_size = Vector2(90, 0)
	# Clipped: a long message must not widen the bar and push the buttons around.
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.add_child(_status)
	var save_button: Button = UI.icon_button("save", "Save (the track stays open)", 44)
	save_button.pressed.connect(func() -> void: save())
	bar.add_child(save_button)
	var test: Button = UI.icon_text_button("play", "Save and race", true, Vector2(170, 44), 22)
	test.tooltip_text = "Save the track and fly a race on it"
	test.pressed.connect(test_fly)
	bar.add_child(test)

	# ---- palette
	var palette: PanelContainer = UI.panel(14)
	palette.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	palette.offset_left = 16
	palette.offset_top = 92
	palette.offset_bottom = -16
	palette.offset_right = 16 + PALETTE_W
	add_child(palette)
	_solid.append(palette)
	var pbox: VBoxContainer = VBoxContainer.new()
	pbox.add_theme_constant_override("separation", 10)
	palette.add_child(pbox)
	var filters: HBoxContainer = HBoxContainer.new()
	filters.add_theme_constant_override("separation", 6)
	pbox.add_child(filters)
	var group: ButtonGroup = ButtonGroup.new()
	for entry: Array in [["", "All"], ["5inch", "5 inch"], ["micro", "3 inch"], ["whoop", "Whoop"], ["diy", "DIY"]]:
		var fb: Button = UI.button(str(entry[1]), false, Vector2(0, 36))
		fb.add_theme_font_size_override("font_size", 16)
		fb.toggle_mode = true
		fb.button_group = group
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.pressed.connect(_set_class_filter.bind(str(entry[0])))
		filters.add_child(fb)
		_class_buttons[str(entry[0])] = fb
	# Search (owner 2026-12-21 builder review: ~390 pieces and no way to find one by name).
	_search = LineEdit.new()
	_search.placeholder_text = "Search pieces"
	_search.tooltip_text = "Search by name, size or colour"
	_search.clear_button_enabled = true
	_search.right_icon = Icons.get_icon("search", 20)
	_search.custom_minimum_size = Vector2(0, 36)
	_search.text_changed.connect(func(_t: String) -> void: _set_class_filter(class_filter))
	_search.text_submitted.connect(func(_t: String) -> void: _search.release_focus())
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var search_row: HBoxContainer = HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 6)
	search_row.add_child(_search)
	# Mine: the starred pieces and your own saved pieces (beside the search, so the class filters keep their width).
	_mine_button = UI.icon_toggle("star", "Mine: your starred pieces (right-click a piece to star it) and the pieces you saved", 36, 20)
	_mine_button.toggled.connect(func(on: bool) -> void:
		UI.sync_toggle(_mine_button)
		_set_class_filter("fav" if on else main.tracks.class_of(track)))
	search_row.add_child(_mine_button)
	pbox.add_child(search_row)
	_picker.setup(self, pbox)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pbox.add_child(scroll)
	_palette_box = VBoxContainer.new()
	_palette_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_palette_box)

	# ---- drone panel (under the top bar, beside the list)
	_drone_panel = UI.panel(14)
	_drone_panel.visible = false
	_drone_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_drone_panel.offset_left = 16 + PALETTE_W + 12
	_drone_panel.offset_top = 92
	_drone_panel.offset_right = 16 + PALETTE_W + 12 + 400
	_drone_panel.offset_bottom = 92
	_drone_panel.grow_vertical = Control.GROW_DIRECTION_END
	add_child(_drone_panel)
	_solid.append(_drone_panel)
	_drone_box = VBoxContainer.new()
	_drone_box.add_theme_constant_override("separation", 6)
	_drone_panel.add_child(_drone_box)

	# ---- selection panel
	_sel_panel = UI.panel(14)
	_sel_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_sel_panel.offset_left = -456
	_sel_panel.offset_right = -16
	_sel_panel.offset_bottom = -16          # bottom level with the palette's
	_sel_panel.offset_top = -16
	_sel_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_sel_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(_sel_panel)
	_solid.append(_sel_panel)
	# Scrolls when it is taller than the room under the view buttons (the racing line panel ran under them and off
	# the bottom of the screen: 2026-12-21 UI review).
	_sel_scroll = ScrollContainer.new()
	_sel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sel_panel.add_child(_sel_scroll)
	_sel_box = VBoxContainer.new()
	_sel_box.add_theme_constant_override("separation", 8)
	_sel_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_scroll.add_child(_sel_box)
	_sel_box.minimum_size_changed.connect(_fit_sel_panel)

	# ---- tools: move and turn, line, undo, redo, help (top right, under the bar)
	var tools_panel: PanelContainer = UI.panel(8)
	tools_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tools_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools_panel.offset_right = -16
	tools_panel.offset_left = -16
	tools_panel.offset_top = 92
	tools_panel.offset_bottom = 92
	add_child(tools_panel)
	_solid.append(tools_panel)
	var tools_row: HBoxContainer = HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 6)
	tools_panel.add_child(tools_row)
	var tool_group: ButtonGroup = ButtonGroup.new()
	for spec: Array in [["move", "move", "Move and turn (1 / 2): drag the arrows or the gate itself to move it, the gold ring round it to turn it"],
			["line", "line", "Line tool (3): click the racing line to add a shaping point, drag a point to bend the line (Shift + drag: height), Delete removes it"]]:
		var tb: Button = _tool_button(str(spec[1]), str(spec[2]))
		UI.caption(tb, {"move": "Move", "line": "Line"}[str(spec[0])], 12, 64)
		tb.custom_minimum_size.x = 70
		tb.toggle_mode = true
		tb.button_group = tool_group
		tb.button_pressed = str(spec[0]) == tool_mode
		tb.pressed.connect(set_tool.bind(str(spec[0])))
		tools_row.add_child(tb)
		_tool_buttons[str(spec[0])] = tb
	var sep: VSeparator = VSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	tools_row.add_child(sep)
	_undo_button = UI.caption(_tool_button("undo", "Undo (Ctrl+Z)"), "Undo", 12, 64)
	_undo_button.custom_minimum_size.x = 70
	_undo_button.pressed.connect(undo)
	tools_row.add_child(_undo_button)
	_redo_button = UI.caption(_tool_button("redo", "Redo (Ctrl+Y)"), "Redo", 12, 64)
	_redo_button.custom_minimum_size.x = 70
	_redo_button.pressed.connect(redo)
	tools_row.add_child(_redo_button)
	_help_button = UI.caption(_tool_button("help", "All keys and hints (?)"), "Help", 12, 64)
	_help_button.custom_minimum_size.x = 70
	_help_button.toggle_mode = true
	_help_button.toggled.connect(func(on: bool) -> void: show_help(on))
	tools_row.add_child(_help_button)
	_build_nav()

	# The key hint sits centred in the gap between the palette and the selection panel, bottoms level with both.
	var hint_row: HBoxContainer = HBoxContainer.new()
	hint_row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint_row.offset_left = 16 + PALETTE_W + 12
	hint_row.offset_right = -(456 + 12)
	hint_row.offset_bottom = -16
	hint_row.offset_top = -16
	hint_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint_row)
	var hint_panel: PanelContainer = UI.panel(8)
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	hint_row.add_child(hint_panel)
	_hint = UI.label(HINT_GATES, &"HintLabel", 14)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_panel.add_child(_hint)

	# ---- helpers in the 3D world (children of the course so they live in the level)
	_ring = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 6
	_ring.mesh = torus
	var ring_mat: StandardMaterial3D = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(UI.ACCENT.r, UI.ACCENT.g, UI.ACCENT.b, 0.9)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.no_depth_test = true
	_ring.material_override = ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	main.course.add_child(_ring)

	_grid = MeshInstance3D.new()
	var grid_mat: StandardMaterial3D = StandardMaterial3D.new()
	grid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Cyan reads on the field's grass and on the light concrete of the rooms (white at 16 % vanished on concrete).
	grid_mat.albedo_color = Color(1, 1, 1, 1)
	grid_mat.vertex_color_use_as_albedo = true
	grid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grid.material_override = grid_mat
	_grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grid.visible = false
	main.course.add_child(_grid)

	_handles = Node3D.new()
	_handles.name = "EditorHandles"
	main.course.add_child(_handles)
	_line_root = Node3D.new()
	_line_root.name = "EditorLineShape"
	main.course.add_child(_line_root)
	_connect_preview = Node3D.new()
	_connect_preview.name = "EditorConnectPreview"
	main.course.add_child(_connect_preview)
	_arrow_root = Node3D.new()
	_arrow_root.name = "EditorPassArrows"
	main.course.add_child(_arrow_root)
	_num_root = Node3D.new()
	_num_root.name = "EditorOrderNumbers"
	main.course.add_child(_num_root)


func _tool_button(icon_name: String, tip: String) -> Button:
	var b: Button = UI.icon_button(icon_name, tip, 52, 26)
	b.add_theme_stylebox_override("pressed", UI.flat(Color(0.1, 0.45, 0.58, 0.97), 8, UI.ACCENT, 2, 0))
	b.add_theme_stylebox_override("hover_pressed", UI.flat(Color(0.13, 0.52, 0.66, 0.98), 8, UI.ACCENT, 2, 0))
	return b


func solid_controls() -> Array:
	return _solid


# ---------------------------------------------------------------------------------------------------- open/close

func open(p_track: Dictionary) -> void:
	track = p_track.duplicate(true)
	dirty = false
	selected = NONE
	_eye_slot = -1
	_drag = {}
	move_snap = clampi(int(main.tracks.prefs.get("move_snap", 0)), 0, MOVE_STEPS.size() - 1)
	if float(MOVE_STEPS[move_snap]) == 0.0:
		# "Free" was a step before the magnet: it is the magnet switched off now.
		move_snap = 0
		main.tracks.prefs["move_snap"] = 0
		main.tracks.prefs["snap_on"] = false
	rot_snap = clampi(int(main.tracks.prefs.get("rot_snap", 2)), 0, ROT_STEPS.size() - 1)
	_history = []
	_history_at = -1
	_plan_known = _route_keys()
	_line_sel = -1
	_line_gate = -1
	_line_drag = {}
	_line_multi.clear()
	_line_stash = {}
	_box = {}
	_arrow_hash = 0
	_num_hash = 0
	_name_edit.text = str(track.get("name", ""))
	_laps.set_value_no_signal(int(track.get("laps", 3)))
	# The class stays with the track wherever its gates go (an edited copy keeps the class it had where it stood).
	track["class"] = main.tracks.class_of(track)
	_set_class_filter(str(track["class"]))
	main.course.show_track(track)
	_home_planes([])
	if bool((track.get("spawn", {}) as Dictionary).get("auto", true)):
		main.course.auto_spawn()
		main.course.refresh_route()
	# A drawn line saved flying a gate the wrong way (its handles pointing backwards, which the line panel warns of):
	# laid through it the way it is flown again, here in memory - the file changes only when the track is saved.
	var repaired: Array = _gate_problems()
	if not repaired.is_empty():
		_curve_fit_around(repaired)
		main.course.refresh_route()
	track["drone"] = main.tracks.drone_of(track)
	_autosave_wait = AUTOSAVE_S
	# Open by itself only on a brand-new empty track (an edited copy can still set it from the Drone button).
	_drone_button.set_pressed_no_signal(not bool(track.get("created", true)) and _items().is_empty())
	_drone_panel.visible = _drone_button.button_pressed
	_place_view_title()
	_refresh_drone()
	_update_snap_button()
	_rebuild_grid()
	visible = true
	_refresh_selection()
	_refresh_pass_arrows()
	_set_status("")
	if not repaired.is_empty():
		_mark_dirty()
		_set_status("The drawn line went through race order %s the wrong way: laid through the right way (save to keep it)" % ", ".join(repaired.map(func(x: Variant) -> String: return str(int(x) + 1))))
	_push_history()
	_take_history()


func close() -> void:
	# Undo steps are kept for the session only when the track was saved or left unchanged: after Discard, undo
	# must not bring the thrown-away changes back.
	if dirty:
		_histories.erase(str(track.get("id", "")))
	else:
		_keep_history()
	show_help(false)
	_clear_draft()
	_plan_wait = -1.0
	_plan_stop()
	_cancel_drag()
	selected = NONE
	_ring.visible = false
	_grid.visible = false
	visible = false
	_clear_handles()
	_line_drag = {}
	_box = {}
	if _box_panel != null:
		_box_panel.visible = false
	_refresh_line_marks()


func _mark_dirty() -> void:
	dirty = true
	_set_status("Not saved")


func _set_status(text: String) -> void:
	_status.text = text
	# The bar clips long messages: the whole one on hover.
	_status.tooltip_text = text


# The selection panel is as tall as what it shows, up to the room left under the view buttons (then it scrolls).
func _fit_sel_panel() -> void:
	if _sel_scroll == null or _sel_box == null:
		return
	var room: float = maxf(get_viewport_rect().size.y - 16.0 - 480.0, 220.0)
	var want: float = _sel_box.get_combined_minimum_size().y
	_sel_scroll.custom_minimum_size = Vector2(408, minf(want, room))
	_sel_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if want > room else ScrollContainer.SCROLL_MODE_DISABLED


func _place_view_title() -> void:
	if _view_title != null and _drone_panel != null:
		_view_title.position = Vector2(16 + PALETTE_W + 16 + (412.0 if _drone_panel.visible else 0.0), 96)


func save() -> bool:
	var track_name: String = str(track.get("name", "")).strip_edges()
	if track_name == "":
		track["name"] = "My track"
		_name_edit.text = "My track"
	if not main.tracks.save_user_track(track):
		_set_status("Could not write the track file")
		return false
	dirty = false
	_clear_draft()
	_set_status("Saved")
	return true


func test_fly() -> void:
	if not main.course.can_race():
		_set_status("A race needs at least two gates to fly through")
		return
	var back: Dictionary = _way_back()
	_take_drone()
	if save():
		main.close_editor(str(track.get("id")), true)
		main.begin_test(back)


# What the builder shows now, for coming back to it from a test flight (main.back_to_builder).
func _way_back() -> Dictionary:
	return {"view": main.overview.view_state(), "selected": selected, "tool": tool_mode}


# A test flight is flown with the track's drone (any other can still be picked in it: own tracks are practice).
func _take_drone() -> void:
	Game.select_vehicle(str((track.get("drone", {}) as Dictionary).get("vehicle", "")))


func come_back(back: Dictionary) -> void:
	# Another drone picked during the test flight is the track's from now on.
	var flown: String = Game.vehicle_id()
	if flown != "" and flown != str((track.get("drone", {}) as Dictionary).get("vehicle", "")):
		track["drone"] = {"vehicle": flown, "specs": main.tracks.race_specs(flown)}
		_mark_dirty()
		_refresh_drone()
	main.overview.restore_view(back.get("view", {}))
	if str(back.get("tool", tool_mode)) != tool_mode:
		set_tool(str(back["tool"]))
	var pick: int = int(back.get("selected", NONE))
	if pick >= 0 and pick < _items().size():
		selected = pick
		_refresh_selection()


func request_exit() -> void:
	if not dirty:
		main.close_editor(str(track.get("id")) if not main.tracks.get_track(str(track.get("id"))).is_empty() else "", false)
		return
	var prompt: Node = Game.pause_menu().get_node_or_null("%Prompt")
	if prompt == null:
		save()
		main.close_editor(str(track.get("id")), false)
		return
	var question: Dictionary = {
		"title": "Unsaved track", "text": "Save the changes to \"%s\" before leaving the editor?" % str(track.get("name", "Track")),
		"stay": "Keep editing",
		"choices": [
			{"text": "Discard"},
			{"text": "Save", "primary": true, "do": func() -> void: save()},
		],
	}
	prompt.call("ask", question, func() -> void:
		var id: String = str(track.get("id"))
		main.close_editor(id if not main.tracks.get_track(id).is_empty() else "", false))


# ---------------------------------------------------------------------------------------------------- drone

# The drone every pilot races this track with. It can be changed at any time (owner 2026-12-25: "I cant change the drone
# after doing a test run": a test run saves the track, and the first save used to fix the drone). The drone is part of
# tracks.layout_hash, so times flown with another drone are put aside and come back with it.
func _refresh_drone() -> void:
	var drone: Dictionary = track.get("drone", {})
	var id: String = str(drone.get("vehicle", ""))
	_drone_button.text = "Drone: %s" % Game.vehicle_name(id)
	UI.clear(_drone_box)
	if not _drone_panel.visible:
		return
	_drone_box.add_child(UI.label("Drone for this track", &"", 19))
	var hint: Label = UI.label("Your test flights start with this drone; one you pick on the Drone page in a test flight becomes the track's. Your own tracks are practice only, so others can fly them with any drone.", &"HintLabel", 14)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drone_box.add_child(hint)
	var specs: Dictionary = drone.get("specs", {})
	var pick: OptionButton = OptionButton.new()
	pick.focus_mode = Control.FOCUS_NONE
	pick.custom_minimum_size = Vector2(0, 40)
	var ids: Array = []
	for v: Variant in Game.vehicles():
		ids.append(str(v.get("id")))
		pick.add_item(str(v.get("name", v.get("id"))))
		if str(v.get("id")) == id:
			pick.select(ids.size() - 1)
	pick.item_selected.connect(func(index: int) -> void:
		track["drone"] = {"vehicle": str(ids[index]), "specs": main.tracks.race_specs(str(ids[index]))}
		_mark_dirty()
		_refresh_drone())
	_drone_box.add_child(pick)
	for key: String in Game.SPEC_KEYS:
		if not specs.has(key):
			continue
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		var name_label: Label = UI.label(str(Game.SPEC_LABELS.get(key, key)), &"", 15)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var box: SpinBox = SpinBox.new()
		box.min_value = 1
		box.max_value = 200000
		box.step = 1
		box.custom_minimum_size = Vector2(130, 34)
		box.set_value_no_signal(float(specs[key]))
		box.value_changed.connect(func(v: float) -> void:
			(track["drone"]["specs"] as Dictionary)[key] = v
			_mark_dirty())
		line.add_child(box)
		_drone_box.add_child(line)
	var stock: Button = UI.button("Stock values", false, Vector2(0, 36))
	stock.pressed.connect(func() -> void:
		track["drone"] = {"vehicle": id, "specs": main.tracks.race_specs(id)}
		_mark_dirty()
		_refresh_drone())
	_drone_box.add_child(stock)


# ---------------------------------------------------------------------------------------------------- palette

func _set_class_filter(filter: String) -> void:
	class_filter = filter
	for key: String in _class_buttons:
		(_class_buttons[key] as Button).set_pressed_no_signal(key == filter)
	if _mine_button != null and _mine_button.button_pressed != (filter == "fav"):
		_mine_button.set_pressed_no_signal(filter == "fav")
		UI.sync_toggle(_mine_button)
	UI.clear(_palette_box)
	var query: String = _search.text.strip_edges().to_lower() if _search != null else ""
	if query != "" or filter == "fav":
		_picker.hide_rows()
	if query != "":
		_fill_search(query)
	elif filter == "fav":
		_fill_mine()
	else:
		_picker.fill(filter, _palette_box)


# ---- gate sizes: a short size for the picker names, a size class for the size filter, a rank for sorting.
const SIZE_CHIPS: Array = [["", "All sizes"], ["7x6", "7×6 ft"], ["5x5", "5×5 ft"], ["48x40", "48×40 in"], ["30in", "30 in"],
		["25in", "25 in"], ["other", "Other sizes"], ["marker", "Flags & poles"]]


# Opening (width, height) in metres from the catalogue's size line, or Vector2.ZERO for a piece without an opening.
func _opening_of(id: String) -> Vector2:
	var m: RegExMatch = RegEx.create_from_string("opening ([\\d.]+) x ([\\d.]+) m").search(str(main.catalog.info(id).get("size_line", "")))
	if m == null:
		# No nominal opening (a cube top piece, the arch): the measured one.
		var ops: Array = main.catalog.openings(id)
		if ops.is_empty() or main.catalog.kind(id) in ["flag", "pole", "pylon", "cone"]:
			return Vector2.ZERO
		var sz: Variant = (ops[0] as Dictionary).get("size")
		return Vector2(float(sz[0]), float(sz[1])) if sz is Array and (sz as Array).size() >= 2 else Vector2.ZERO
	return Vector2(float(m.get_string(1)), float(m.get_string(2)))


func _size_tag(id: String) -> String:
	var line: String = str(main.catalog.info(id).get("size_line", ""))
	var ft: RegExMatch = RegEx.create_from_string("\\((\\d+) x (\\d+) ft\\)").search(line)
	if ft != null:
		return "%s×%s ft" % [ft.get_string(1), ft.get_string(2)]
	var o: Vector2 = _opening_of(id)
	var cls: String = _size_class(id)
	for chip: Array in SIZE_CHIPS:
		if str(chip[0]) == cls and not (cls in ["", "other", "marker"]):
			return str(chip[1])
	if o != Vector2.ZERO:
		var inch: Vector2 = o / 0.0254
		if absf(inch.x - roundf(inch.x / 2.0) * 2.0) < 0.6 and absf(inch.y - roundf(inch.y / 2.0) * 2.0) < 0.6 and o.x < 1.4:
			return ("%d in" % roundi(inch.x)) if absi(roundi(inch.x) - roundi(inch.y)) <= 1 else "%d×%d in" % [roundi(inch.x), roundi(inch.y)]
		return "%.2f×%.2f m" % [o.x, o.y]
	var tall: RegExMatch = RegEx.create_from_string("([\\d.]+) m tall").search(line)
	if tall != null:
		return "%.1f m tall" % float(tall.get_string(1))
	var overall: RegExMatch = RegEx.create_from_string("([\\d.]+) x ([\\d.]+) m overall").search(line)
	if overall != null:
		return "%.2f×%.2f m" % [float(overall.get_string(1)), float(overall.get_string(2))]
	return ""


func _size_class(id: String) -> String:
	var kind: String = main.catalog.kind(id)
	if kind in ["flag", "pole", "pylon", "cone"]:
		return "marker"
	var o: Vector2 = _opening_of(id)
	var near := func(a: Vector2, b: Vector2) -> bool: return absf(a.x - b.x) < maxf(0.04, b.x * 0.05) and absf(a.y - b.y) < maxf(0.04, b.y * 0.05)
	if near.call(o, Vector2(2.134, 1.829)):
		return "7x6"
	if near.call(o, Vector2(1.524, 1.524)):
		return "5x5"
	if near.call(o, Vector2(1.219, 1.016)) or near.call(o, Vector2(1.016, 1.219)):
		return "48x40"
	if near.call(o, Vector2(0.762, 0.762)):
		return "30in"
	if near.call(o, Vector2(0.635, 0.635)):
		return "25in"
	return "other"


# Smallest first: opening area, then height (flags and poles by height).
func _size_rank(id: String) -> float:
	var o: Vector2 = _opening_of(id)
	return o.x * o.y * 100.0 + main.catalog.aabb(id).size.y


# A whole RaceGOW track's structure (the built-in RaceGOW tracks use it): not a part, so not in the picker
# (owner 2026-12-17: "remove the race gow full tracks from the picker as they are full tracks and not parts").
func _is_full_track(id: String) -> bool:
	return str(main.catalog.info(id).get("family", "")) == "RaceGOW structures" and not LATTICE_SNAP.has(id)


func _palette_button(id: String, title: String) -> Button:
	var info: Dictionary = main.catalog.info(id)
	var b: Button = Button.new()
	b.custom_minimum_size = Vector2(160, 176)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	var tag: String = _size_tag(id)
	b.text = (title if title != "" else str(info.get("name", id))) + ("\n" + tag if tag != "" else "")
	b.icon = main.catalog.icon(id)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("normal", UI.flat(UI.ROW_BG, 6, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 6, UI.ACCENT, 1, 6))
	b.add_theme_stylebox_override("pressed", UI.flat(UI.ROW_ON, 6, UI.ACCENT, 2, 6))
	b.tooltip_text = "%s\n%s\n%s\nRight-click: %s favourites" % [str(info.get("full_name", id)), str(info.get("size_line", "")), str(info.get("standard", "")),
			"take out of" if _is_fav(id) else "add to"]
	if _is_fav(id):
		b.text = "★ " + b.text
	b.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			_toggle_fav(id)
			b.accept_event())
	return b


func _class_of(filter: String) -> String:
	return filter if filter != "" else main.tracks.class_of(track)


func _sets_of(cls: String) -> Array:
	var out: Array = []
	for gate_set: Dictionary in SETS.get(cls, []):
		if main.catalog.gates.has(str(gate_set.get("gate"))):
			out.append(gate_set)
	return out


# The set of this class in the colour and style chosen in the list, or {}.
func _set_for(filter: String) -> Dictionary:
	var sets: Array = _sets_of(_class_of(filter))
	for want: int in [_picker.style(), 1]:
		for gate_set: Dictionary in sets:
			if str(gate_set["key"]) == _picker.color_key() and int(gate_set["style"]) == want:
				return gate_set
	return sets[0] if not sets.is_empty() else {}


# The set a piece belongs to, or {}.
func _set_of(gid: String) -> Dictionary:
	return _set_index.get(gid, {})


# Real size of a picker entry (gate id, side by side count, stack count) in metres: width, height.
func _entry_size(gid: String, across: int, up: int) -> Vector2:
	var box: AABB = main.catalog.aabb(gid)
	var w: float = maxf(box.size.x, box.size.z * 0.6)
	return Vector2(w * (1.0 + 0.93 * (across - 1)), box.size.y * (1.0 + 0.97 * (up - 1)))


# Pixels per metre of a group (owner 2026-12-17: "icons are too small zoom them in"): the scale fills a tile with the
# group's middle piece, so most pieces stay true to scale against each other and only the bigger ones (triple stacks,
# ladders, the 3-wide row) are shrunk to fit their tile. Flags and poles get their own scale from the tallest, so a tall
# flag still shows twice a short one.
func _group_scale(entries: Array, pct: float = 0.45) -> float:
	var sizes: Array = []
	for e: Array in entries:
		var sz: Vector2 = _entry_size(str(e[0]), int(e[1]), int(e[2]))
		sizes.append(maxf(0.3, maxf(sz.x * 0.8, sz.y)))
	if sizes.is_empty():
		return 100.0
	sizes.sort()
	return 248.0 / float(sizes[int(floor(pct * float(sizes.size() - 1)))])


# Picker picture of a gate group (owner 2026-12-17: "the name should match the icon"): the gate's own picture put
# side by side (shared posts overlap) or stacked on its stack module, scaled back into one icon.
var _combo_icons: Dictionary = {}


func _icon_image(id: String) -> Image:
	var tex: Texture2D = main.catalog.icon(id)
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var used: Rect2i = img.get_used_rect()
	return img.get_region(used) if used.size.x > 0 and used.size.y > 0 else null


func _combo_icon(gid: String, across: int, up: int, ppm: float) -> Texture2D:
	var key: String = "%s/%d/%d/%.2f" % [gid, across, up, ppm]
	if _combo_icons.has(key):
		return _combo_icons[key]
	# Side by side and stacked entries have real renders of the pieces where the editor puts them (owner
	# 2026-12-18: "make it an actual stack image. no cheats"); the pasted-together picture is only a fallback.
	if across > 1 or up > 1:
		var real: Texture2D = _real_combo_icon(gid, across, up, ppm)
		if real != null:
			_combo_icons[key] = real
			return real
	var top: Image = _icon_image(gid)
	if top == null:
		return null
	var module: String = ""
	if up > 1:
		var own: Dictionary = _set_of(gid)
		module = str((own.get("module_of", {}) as Dictionary).get(gid, ""))
		if module == "" or not main.catalog.gates.has(module):
			module = _module_for(gid)
	var low: Image = _icon_image(module) if module != "" else null
	if low == null:
		low = top
	var w: int = top.get_width()
	var h: int = top.get_height()
	var step_x: int = int(w * 0.93)
	var step_y: int = int(h * 0.97)
	var canvas: Image = Image.create_empty(step_x * (across - 1) + w, step_y * (up - 1) + h, false, Image.FORMAT_RGBA8)
	for row: int in up:
		var piece: Image = top if row == up - 1 else low
		# Bottom row first, so each gate above sits on the one below it.
		var y: int = canvas.get_height() - piece.get_height() - row * step_y
		for col: int in across:
			canvas.blend_rect(piece, Rect2i(Vector2i.ZERO, piece.get_size()), Vector2i(col * step_x, maxi(y, 0)))
	var size: int = 256
	# The gate's picture is its height tall: scale to ppm pixels per metre (never past the icon, never a speck).
	var k: float = ppm * maxf(main.catalog.aabb(gid).size.y, 0.05) / float(h)
	k = minf(k, minf(float(size - 6) / canvas.get_width(), float(size - 6) / canvas.get_height()))
	k = maxf(k, 40.0 / float(maxi(canvas.get_height(), 1)))
	canvas.resize(maxi(1, int(canvas.get_width() * k)), maxi(1, int(canvas.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	var out: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	out.blit_rect(canvas, Rect2i(Vector2i.ZERO, canvas.get_size()), Vector2i((size - canvas.get_width()) / 2, size - 3 - canvas.get_height()))
	var tex: ImageTexture = ImageTexture.create_from_image(out)
	_combo_icons[key] = tex
	return tex


var _combo_heights: Dictionary = {}


func _real_combo_icon(gid: String, across: int, up: int, ppm: float) -> Texture2D:
	var combo_name: String = "%s__%dx%d" % [gid, across, up]
	var path: String = "res://racemod/icons/combo/%s.png" % combo_name
	if not ResourceLoader.exists(path):
		return null
	if _combo_heights.is_empty():
		var idx: Variant = Game.read_json("res://racemod/icons/combo/index.json")
		_combo_heights = idx if idx is Dictionary else {"-": 0}
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var used: Rect2i = img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return null
	var canvas: Image = img.get_region(used)
	var size: int = 256
	# Same scale as the single pieces: the picture is the combo's real height tall at ppm pixels per metre.
	var height: float = float(_combo_heights.get(combo_name, main.catalog.aabb(gid).size.y * float(up)))
	var k: float = ppm * maxf(height, 0.05) / float(canvas.get_height())
	k = minf(k, minf(float(size - 6) / canvas.get_width(), float(size - 6) / canvas.get_height()))
	k = maxf(k, 40.0 / float(maxi(canvas.get_height(), 1)))
	canvas.resize(maxi(1, int(canvas.get_width() * k)), maxi(1, int(canvas.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	var out: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	out.blit_rect(canvas, Rect2i(Vector2i.ZERO, canvas.get_size()), Vector2i((size - canvas.get_width()) / 2, size - 3 - canvas.get_height()))
	return ImageTexture.create_from_image(out)


# ---------------------------------------------------------------------------------------------------- helpers

func _zone() -> String:
	return str(track.get("zone", "large"))


func _items() -> Array:
	return track["items"]


func _route() -> Array:
	return track["route"]


func _local_mouse() -> Vector2:
	return main.overview.pointer()


func _over_ui() -> bool:
	# Any other panel under the pointer (the game's own, a list that pops up) is UI too; not when a check points itself.
	if main.overview.pointer_override == null and UI.on_widget(get_viewport()):
		return true
	var mouse: Vector2 = main.overview.pointer_global()
	for c: Control in _solid:
		if not c.is_visible_in_tree():
			continue
		var local: Vector2 = c.get_global_transform().affine_inverse() * mouse
		if Rect2(Vector2.ZERO, c.size).has_point(local):
			return true
	return false


func _typing() -> bool:
	var focus: Control = get_viewport().gui_get_focus_owner()
	return focus is LineEdit or (focus != null and focus.get_parent() is SpinBox)


func _yaw_step() -> float:
	if _grid_only():
		return 90.0
	return float(ROT_STEPS[rot_snap])


# Movement step in metres (0 = free).
func _move_step(raw: bool = false) -> float:
	var cls: String = main.tracks.class_of(track)
	if _grid_only():
		return main.tracks.class_grid(cls, false)
	if not raw and not _snap_active():
		return 0.0
	var v: float = float(MOVE_STEPS[move_snap])
	if v == -1.0:
		return main.tracks.class_grid(cls, false)
	if v == -2.0:
		return main.tracks.class_grid(cls, true)
	return v


# The tiny-whoop room is laid out on its grid only (whole cells, quarter turns), like the lattice tracks built in it.
func _grid_only() -> bool:
	return main.tracks.class_of(track) == "whoop"


# The grid follows the court: its lines run along the court's sides (the courts of the park are turned every way). A whoop
# track keeps the grid its own pieces stand on.
func _grid_turn() -> float:
	var court: float = main.tracks.zone_square(_zone())
	if not _grid_only() or absf(court) < 0.0001:
		return court
	var with_court: int = 0
	var with_map: int = 0
	for item: Variant in _items():
		var yaw: float = deg_to_rad(float((item as Dictionary).get("yaw", 0.0)))
		if absf(wrapf(yaw - court, -PI / 8.0, PI / 8.0)) < 0.02:
			with_court += 1
		if absf(wrapf(yaw, -PI / 8.0, PI / 8.0)) < 0.02:
			with_map += 1
	return court if with_court > with_map else 0.0


# A crossing of the grid: the corner of the court, or for whoop tracks a corner of their first lattice cell.
func _grid_origin() -> Vector3:
	if _grid_only():
		var first: Variant = null
		for item: Variant in _items():
			if LATTICE_SNAP.has(str((item as Dictionary).get("gate"))):
				var step: float = main.tracks.class_grid("whoop", false)
				return Game.vec3((item as Dictionary).get("pos")) - Vector3(step, 0.0, step).rotated(Vector3.UP, _grid_turn())
			if first == null:
				first = item
		if first != null:
			return Game.vec3((first as Dictionary).get("pos"))
	var h: Vector2 = main.tracks.zone_half(_zone())
	return main.tracks.zone_center(_zone()) + Vector3(-h.x, 0.0, -h.y).rotated(Vector3.UP, main.tracks.zone_yaw(_zone()))


func _dependents(index: int) -> Array:
	# Everything standing on this item, directly or through another item.
	var out: Array = []
	var queue: Array = [index]
	var items: Array = _items()
	while not queue.is_empty():
		var at: int = queue.pop_back()
		for i: int in items.size():
			if (int(items[i].get("on", -1)) == at or int(items[i].get("beside", -1)) == at) and not out.has(i) and i != index:
				out.append(i)
				queue.append(i)
	return out


func _space() -> PhysicsDirectSpaceState3D:
	return main.course.get_world_3d().direct_space_state


# ---------------------------------------------------------------------------------------------------- targets

# The nearest of the given items whose bounding box the ray crosses: { index, distance }, or {} for none.
# The box is the gate's own size plus a little padding, optionally taller by `extra_up` metres.
func _ray_item(origin: Vector3, dir: Vector3, candidates: Array, extra_up: float = 0.0) -> Dictionary:
	var items: Array = _items()
	var pad: float = maxf(0.08, main.course.scale_hint() * 0.08)
	var best: Dictionary = {}
	for i: Variant in candidates:
		var index: int = int(i)
		var item: Dictionary = items[index]
		var inv: Transform3D = Course.item_transform(item).affine_inverse()
		var o: Vector3 = inv * origin
		var d: Vector3 = inv.basis * dir
		var box: AABB = main.catalog.aabb(str(item.get("gate")))
		# Not what is under the ground; of a raised gate the gate and the banner under it, not its poles.
		var low: float = -minf(float(item.get("lift", 0.0)), LIFT_LEAST)
		if box.position.y < low:
			box.size.y += box.position.y - low
			box.position.y = low
		box = box.grow(pad)
		box.size.y += extra_up
		var t: float = -1.0
		if box.has_point(o):
			t = 0.0
		else:
			var hit: Variant = box.intersects_ray(o, d)
			if hit != null:
				t = ((hit as Vector3) - o).length()
		if t >= 0.0 and (best.is_empty() or t < float(best["distance"])):
			best = {"index": index, "distance": t}
	return best


# Where the gate under the cursor would go: { pos, yaw (NAN = keep), on, snap ("ground"|"stack"|"mount"), valid }.
func _target(gate_id: String, moving: int, ground_only: bool = false) -> Dictionary:
	var course: Node3D = main.course
	var catalog: RefCounted = main.catalog
	var ray: Array = main.overview.ray(main.overview.pointer())
	var origin: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var space: PhysicsDirectSpaceState3D = _space()
	var items: Array = _items()
	var skip: Array = []
	if moving >= 0:
		skip = _dependents(moving)
		skip.append(moving)
	var exclude: Array[RID] = []
	for i: int in skip:
		var node: Node3D = course.item_node(i)
		if node != null:
			var body: StaticBody3D = node.get_node_or_null("Visual/Body") as StaticBody3D
			if body != null:
				exclude.append(body.get_rid())

	# 0. RaceGOW building blocks snap onto the frame wherever they fit.
	var block: bool = LATTICE_SNAP.has(gate_id)
	if block and not ground_only:
		var bt: Dictionary = _block_target(gate_id, skip, origin, dir)
		if not bt.is_empty():
			return bt

	# 1. onto another gate? Hovering anywhere over a matching gate (its frame, its opening, or the space right
	# above it where the new one will sit) is enough: nobody should have to hit a 3 cm pipe with the cursor.
	var my_stack: Dictionary = catalog.stack(gate_id)
	var is_flag: bool = _on_corner(gate_id)
	var my_height: float = catalog.aabb(gate_id).end.y
	var stack_bases: Array = []
	# Slalom poles stack pole on pole (owner 2026-12-17: "the slalom pole should be stackable too").
	var pole_stack: bool = is_flag and not my_stack.is_empty()
	if not ground_only and not block and (not is_flag or pole_stack) and not my_stack.is_empty() and bool(my_stack.get("can_sit", false)):
		stack_bases = _stack_bases(gate_id, moving, skip)
		var over: Dictionary = _ray_item(origin, dir, stack_bases, my_height * 0.7)
		if not over.is_empty():
			return _stack_spot(int(over["index"]), gate_id, moving)
	if is_flag and not ground_only:
		var holders: Array = []
		for i: int in items.size():
			if not skip.has(i) and not catalog.flag_mounts(str(items[i].get("gate"))).is_empty():
				holders.append(i)
		var over_flag: Dictionary = _ray_item(origin, dir, holders, 0.6)
		if not over_flag.is_empty():
			var holder_index: int = int(over_flag["index"])
			var holder: Dictionary = items[holder_index]
			var holder_xf: Transform3D = Course.item_transform(holder)
			var best: Vector3 = Vector3.ZERO
			var best_d: float = INF
			for m: Variant in catalog.flag_mounts(str(holder.get("gate"))):
				var world: Vector3 = holder_xf * Game.vec3(m)
				# Distance from the corner to the line of sight.
				var d: float = (world - origin).cross(dir).length()
				if d < best_d:
					best_d = d
					best = world
			return {"pos": best, "yaw": NAN, "on": holder_index, "snap": "mount", "valid": true}

	# 2. on the ground, snapped to the grid
	var all_bodies: Array[RID] = course.item_bodies() + course.hidden_bodies
	var gq: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * 2000.0, 1, all_bodies)
	var ghit: Dictionary = space.intersect_ray(gq)
	var ground: float = main.tracks.zone_ground(_zone())
	var point: Vector3
	if not ghit.is_empty():
		point = ghit["position"]
	elif absf(dir.y) > 0.0001 and (ground - origin.y) / dir.y > 0.0:
		point = origin + dir * ((ground - origin.y) / dir.y)
	else:
		return {"pos": Vector3.ZERO, "yaw": NAN, "on": -1, "snap": "ground", "valid": false}
	var inside: bool = course.in_zone(point, 0.0)
	var surface_y: float = point.y
	var snapped_point: Vector3 = course.clamp_to_zone(point)
	var step: float = _move_step()
	var from: Vector3 = _grid_origin()
	var turn: float = _grid_turn()
	var cell: Vector3 = (snapped_point - from).rotated(Vector3.UP, -turn)
	if step > 0.0 and LATTICE_SNAP.has(gate_id):
		# Cells keep to the 24 in lattice wherever they stand (the whoop room's grid step).
		step = main.tracks.class_grid("whoop", false)
		# Lattice cells go cell by cell: centres between the bold 24 in lines, edges on them (two grid steps a cell).
		cell.x = (roundf((cell.x - step) / (2.0 * step)) * 2.0 + 1.0) * step
		cell.z = (roundf((cell.z - step) / (2.0 * step)) * 2.0 + 1.0) * step
		snapped_point = course.clamp_to_zone(from + cell.rotated(Vector3.UP, turn))
	elif step > 0.0:
		cell.x = round(cell.x / step) * step
		cell.z = round(cell.z / step) * step
		snapped_point = course.clamp_to_zone(from + cell.rotated(Vector3.UP, turn))
	snapped_point.y = course.ground_at(snapped_point, surface_y + 0.6)
	# 2b. close over a gate it can stand on (owner 2026-12-17: "if im close enough to a placed gate the ghost gate
	# should show me snapped gate placement for stacking and side by side"): the ground point within the middle of
	# its footprint stacks it, without having to point at the frame. The top of a column is the one offered.
	if not stack_bases.is_empty():
		var near_i: int = -1
		var near_d: float = INF
		for i: int in stack_bases:
			var bgid: String = str(items[i].get("gate"))
			var local: Vector3 = Course.item_transform(items[i]).affine_inverse() * point
			var half: float = catalog.aabb(bgid).size.x * 0.5
			if absf(local.x) < half * 0.6 and absf(local.z) < maxf(0.6, half * 0.45):
				var d0: float = Vector2(local.x, local.z).length()
				if d0 < near_d:
					near_d = d0
					near_i = i
		if near_i >= 0:
			return _stack_spot(near_i, gate_id, moving)
	# 2c. a flag close to a gate's corner (on the ground under it or beside it) goes onto that corner (owner: "same
	# for flags").
	if is_flag and not ground_only:
		var best_mount: Dictionary = {}
		var best_md: float = maxf(0.8, main.course.scale_hint() * 0.5)
		for i: int in items.size():
			if skip.has(i):
				continue
			var mounts: Array = catalog.flag_mounts(str(items[i].get("gate")))
			if mounts.is_empty():
				continue
			var hxf: Transform3D = Course.item_transform(items[i])
			for m: Variant in mounts:
				var world: Vector3 = hxf * Game.vec3(m)
				var md: float = Vector2(world.x - point.x, world.z - point.z).length()
				if md < best_md:
					best_md = md
					best_mount = {"pos": world, "yaw": NAN, "on": i, "snap": "mount", "valid": true}
		if not best_mount.is_empty():
			return best_mount
	# 3. dropped close beside a gate: uprights together, side by side (any two gates with openings; a different
	# kind stands its own half width away).
	if not is_flag and not block and not catalog.openings(gate_id).is_empty():
		var best_side: Dictionary = {}
		var best_d: float = INF
		var cube: bool = CUBES.has(gate_id)
		for i: int in items.size():
			if skip.has(i) or (int(items[i].get("on", -1)) >= 0 and not (cube and CUBES.has(str(items[i].get("gate"))))):
				continue
			var other: String = str(items[i].get("gate"))
			if _on_corner(other) or (catalog.openings(other).is_empty() and not LATTICE_SNAP.has(other)) or LATTICE_SNAP.has(other) != LATTICE_SNAP.has(gate_id):
				continue
			var ost: Dictionary = catalog.stack(other)
			var same: bool = not ost.is_empty() and not my_stack.is_empty() and str(ost.get("group")) == str(my_stack.get("group"))
			var spacing: float = maxf(_side_spacing(other), _side_spacing(gate_id)) if same \
					else (catalog.aabb(other).size.x + catalog.aabb(gate_id).size.x) * 0.5 + 0.02
			var oxf: Transform3D = Course.item_transform(items[i])
			var both_cubes: bool = cube and CUBES.has(other)
			var sides: Array = [Vector3(-1, 0, 0), Vector3(1, 0, 0)]
			if both_cubes:
				sides.append_array([Vector3(0, 0, -1), Vector3(0, 0, 1)])
			for side: Vector3 in sides:
				var spot: Vector3 = oxf * (side * spacing)
				# Cubes: on equal footing the lowest free level first (a column fills from the ground up).
				var d: float = Vector2(spot.x - point.x, spot.z - point.z).length() + (spot.y * 0.001 if both_cubes else 0.0)
				if d < maxf(spacing * 0.45, 0.4) and d < best_d:
					var taken: bool = false
					for j: int in items.size():
						if j == i or skip.has(j):
							continue
						var jp: Vector3 = Game.vec3(items[j].get("pos"))
						if both_cubes:
							if not _on_corner(str(items[j].get("gate"))) and jp.distance_to(spot) < spacing * 0.3:
								taken = true
						elif int(items[j].get("on", -1)) < 0 and Vector2(jp.x - spot.x, jp.z - spot.z).length() < spacing * 0.3:
							taken = true
					if not taken:
						best_d = d
						if not both_cubes:
							spot.y = course.ground_at(spot, spot.y + 1.5)
						best_side = {"pos": spot, "yaw": float(items[i].get("yaw", 0.0)), "on": -1, "snap": "side", "valid": true, "beside": i}
		if not best_side.is_empty():
			return best_side
	return {"pos": snapped_point, "yaw": NAN, "pitch": 0.0, "on": -1, "snap": "ground", "valid": inside}


# ---------------------------------------------------------------------------------------------------- RaceGOW building blocks
# Owner 2026-12-18: "i want to be able to stack pole to pole in any 90 degrees direction with the joints updating. pole
# to gate and pole to cube" / "think of it like a big modular building block system. anything can snap anywhere as long
# as it fits". Every RaceGOW piece (pole, gate, cells) is a set of 24 in edges on one shared lattice: a piece snaps to
# any place where, turned any of the 90 degree ways, one of its nodes meets a node of the frame already built and it
# adds at least one edge of its own. The frame's joints are worked out from the edges (course._redraw), so they update.

const BLOCK_YAWS: Array = [0.0, 90.0, 180.0, -90.0]
const BLOCK_PITCHES: Array = [0.0, 90.0, 180.0, -90.0]


func _block_segs(gid: String) -> Array:
	var out: Array = []
	var piece: Variant = (main.catalog.lattice.get("pieces", {}) as Dictionary).get(gid)
	if piece is Dictionary:
		for sg: Variant in (piece as Dictionary).get("segs", []):
			out.append([Game.vec3(sg[0]), Game.vec3(sg[1])])
	return out


static func _block_key(v: Vector3) -> String:
	return "%d,%d,%d" % [roundi(v.x * 200.0), roundi(v.y * 200.0), roundi(v.z * 200.0)]


static func _block_edge(a: Vector3, b: Vector3) -> String:
	var ka: String = _block_key(a)
	var kb: String = _block_key(b)
	return (ka + "|" + kb) if ka < kb else (kb + "|" + ka)


# The frame built so far from RaceGOW pieces: {"nodes": {key: Vector3}, "edges": {key: [end, end, piece]}}.
func _block_world(skip: Array) -> Dictionary:
	var nodes: Dictionary = {}
	var edges: Dictionary = {}
	var items: Array = _items()
	for i: int in items.size():
		var gid: String = str(items[i].get("gate"))
		if skip.has(i) or not LATTICE_SNAP.has(gid):
			continue
		var xf: Transform3D = Course.item_transform(items[i])
		var mirrored: bool = bool(items[i].get("mirror", false))
		for sg: Array in _block_segs(gid):
			var la: Vector3 = sg[0]
			var lb: Vector3 = sg[1]
			if mirrored:
				la.x = -la.x
				lb.x = -lb.x
			var a: Vector3 = xf * la
			var b: Vector3 = xf * lb
			nodes[_block_key(a)] = a
			nodes[_block_key(b)] = b
			edges[_block_edge(a, b)] = [a, b, i]
	return {"nodes": nodes, "edges": edges}


# The distinct ways a piece can be turned: [yaw, pitch, basis]. Cells are the same every way round: upright only.
func _block_turns(gid: String) -> Array:
	var segs: Array = _block_segs(gid)
	var out: Array = []
	var seen: Dictionary = {}
	for pitch: float in ([0.0] if LATTICE.has(gid) else BLOCK_PITCHES):
		for yaw: float in BLOCK_YAWS:
			var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
			# Pieces that look the same turned (a pole flipped end over end) are offered once.
			var keys: Array = []
			var centre: Vector3 = Vector3.ZERO
			for sg: Array in segs:
				centre += (basis * (sg[0] as Vector3) + basis * (sg[1] as Vector3)) * 0.5
			centre /= maxf(segs.size(), 1)
			for sg: Array in segs:
				keys.append(_block_edge(basis * (sg[0] as Vector3) - centre, basis * (sg[1] as Vector3) - centre))
			keys.sort()
			var key: String = ",".join(keys)
			if seen.has(key):
				continue
			seen[key] = true
			out.append([yaw, pitch, basis])
	return out


# Where a RaceGOW piece snaps onto the frame under the cursor: {pos, yaw, pitch, on, snap "block", valid}, or {}
# when no fitting place is near the line of sight.
func _block_target(gate_id: String, skip: Array, origin: Vector3, dir: Vector3) -> Dictionary:
	var kit: Dictionary = (main.catalog.lattice.get("kits", {}) as Dictionary).get("rg", {})
	if kit.is_empty():
		return {}
	var h: float = float(kit.get("h", 0.6096))
	var z0: float = float(kit.get("z0", 0.0138))
	var world: Dictionary = _block_world(skip)
	var near: Array = []
	for key: String in world["nodes"]:
		var p: Vector3 = world["nodes"][key]
		var along: float = (p - origin).dot(dir)
		if along <= 0.0:
			continue
		var off: float = ((p - origin) - dir * along).length()
		if off < h * 1.6:
			near.append([off, p])
	if near.is_empty():
		return {}
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	near = near.slice(0, 14)
	var floors: Dictionary = {}
	var floor_at: Callable = func(p: Vector3) -> float:
		var fk: String = "%d,%d" % [roundi(p.x * 20.0), roundi(p.z * 20.0)]
		if not floors.has(fk):
			floors[fk] = main.course.ground_at(p, p.y + 0.3) + z0
		return floors[fk]
	var segs: Array = _block_segs(gate_id)
	var is_pole: bool = segs.size() == 1
	var best: Dictionary = {}
	var best_d: float = h * 0.55
	for turn: Array in _block_turns(gate_id):
		var basis: Basis = turn[2]
		var rs: Array = []
		var ends: Dictionary = {}
		for sg: Array in segs:
			var ra: Vector3 = basis * (sg[0] as Vector3)
			var rb: Vector3 = basis * (sg[1] as Vector3)
			rs.append([ra, rb])
			ends[_block_key(ra)] = ra
			ends[_block_key(rb)] = rb
		for nd: Array in near:
			for pk: String in ends:
				var shift: Vector3 = (nd[1] as Vector3) - (ends[pk] as Vector3)
				var fits: bool = true
				var adds: bool = false
				var all_low: bool = true
				var centre: Vector3 = Vector3.ZERO
				for s: Array in rs:
					var a: Vector3 = (s[0] as Vector3) + shift
					var b: Vector3 = (s[1] as Vector3) + shift
					var fa: float = floor_at.call(a)
					var fb: float = floor_at.call(b)
					if a.y < fa - 0.01 or b.y < fb - 0.01:
						fits = false
						break
					if a.y > fa + 0.05 or b.y > fb + 0.05:
						all_low = false
					if not (world["edges"] as Dictionary).has(_block_edge(a, b)):
						adds = true
					centre += (a + b) * 0.5
				# Nothing new (it is already all there), into the floor, or a gate or cell lying flat on the floor.
				if not fits or not adds or (all_low and not is_pole):
					continue
				centre /= float(rs.size())
				var along: float = (centre - origin).dot(dir)
				if along <= 0.0:
					continue
				var off: float = ((centre - origin) - dir * along).length()
				if off < best_d:
					best_d = off
					best = {"pos": shift, "yaw": float(turn[0]), "pitch": float(turn[1]), "on": -1, "snap": "block", "valid": true}
	return best


# ---------------------------------------------------------------------------------------------------- dragging

func _begin_new(gate_id: String, armed: bool, preset: Dictionary = {}) -> void:
	_cancel_drag()
	_clear_handles()
	if _on_corner(gate_id):
		flag_choice = gate_id
		var flag_set: Dictionary = _set_of(gate_id)
		if not flag_set.is_empty():
			_flag_kind = maxi((flag_set["flags"] as Array).find(gate_id), 0)
	_drag = {"mode": "new", "gate": gate_id, "yaw": _default_yaw(), "item": NONE, "armed": armed, "moved": false, "valid": false, "on": -1, "pos": Vector3.ZERO, "snap": "ground", "preset": preset, "lift": float(preset.get("lift", 0.0))}
	_press_pos = _local_mouse()
	_make_ghost(gate_id, preset)


func _begin_move(index: int) -> void:
	_cancel_drag()
	var item: Dictionary = _items()[index]
	_clear_handles()
	_drag = {"mode": "move", "gate": str(item.get("gate")), "yaw": float(item.get("yaw", 0.0)), "pitch": float(item.get("pitch", 0.0)), "item": index, "armed": false, "moved": true, "valid": false, "on": int(item.get("on", -1)), "pos": Game.vec3(item.get("pos")), "snap": "ground", "lift": float(item.get("lift", 0.0))}
	_drag["solid"] = true
	_make_ghost(str(item.get("gate")), {"lift": float(item.get("lift", 0.0)), "mirror": bool(item.get("mirror", false))}, true)
	# Whatever stands on it or beside it moves with it.
	var hidden: Array = [index]
	var base_inv: Transform3D = Course.item_transform(item).affine_inverse()
	var carried: Array = _dependents(index)
	# The rest of a Shift + click selection moves along, as one piece with it.
	var sel: Array = _selection()
	var group: Array = []
	if sel.size() > 1 and sel.has(index):
		for r0: int in _selection_roots(sel):
			# A gate stacked on one left out of the selection moves with its whole column (carried alone it kept
			# standing "on" a gate metres away).
			var r: int = _column_bottom(r0)
			if r == index or carried.has(r) or group.has(r):
				continue
			group.append(r)
			for j: int in [r] + _dependents(r):
				if not carried.has(j) and j != index:
					carried.append(j)
	_drag["group"] = group
	for dep: int in carried:
		var d: Dictionary = _items()[dep]
		var g: Node3D = main.catalog.instantiate(str(d.get("gate")), bool(d.get("mirror", false)))
		g.transform = base_inv * Course.item_transform(d)
		_ghost.add_child(g)
		hidden.append(dep)
	main.course.hide_items(hidden)


func _begin_pad() -> void:
	_cancel_drag()
	_drag = {"mode": "pad", "moved": true}


func _default_yaw() -> float:
	# New gates face the way the track is going: same heading as the last gate of the route.
	var route: Array = _route()
	if not route.is_empty():
		var last: int = int(route[route.size() - 1].get("item", -1))
		if last >= 0 and last < _items().size():
			return float(_items()[last].get("yaw", 0.0))
	return rad_to_deg(main.course.spawn_transform().basis.get_euler().y)


# The see-through ghost is for placing a new piece only (owner 2026-12-18); moving or turning a placed one shows
# the piece itself (`solid`).
func _ghost_part(id: String, solid: bool, mirrored: bool = false) -> Node3D:
	return main.catalog.instantiate(id, mirrored) if solid else main.catalog.ghost(id, GHOST_OK)


func _make_ghost(gate_id: String, preset: Dictionary = {}, solid: bool = false) -> void:
	var stack_n: int = int(preset.get("stack", 1))
	var side_n: int = int(preset.get("side", 1))
	var module: String = _module_for(gate_id) if stack_n > 1 else ""
	_ghost = _ghost_part(module if module != "" else gate_id, solid, bool(preset.get("mirror", false)))
	_ghost_color = GHOST_OK
	_ghost.visible = false
	main.course.add_child(_ghost)
	if module != "":
		var top_h: float = float(main.catalog.stack(module).get("top", 0.0))
		for level: int in range(1, stack_n):
			var g: Node3D = _ghost_part(module if level < stack_n - 1 else gate_id, solid)
			g.position = Vector3(0, top_h * level, 0)
			_ghost.add_child(g)
	var width: float = _side_spacing(gate_id)
	for k: int in range(1, side_n):
		var g2: Node3D = _ghost_part(gate_id, solid)
		g2.position = Vector3(width * k, 0, 0)
		_ghost.add_child(g2)
	# A tower gate's stand, on the ground under the lifted gate (hidden while it snaps onto another gate).
	var lift: float = float(preset.get("lift", 0.0))
	if lift > 0.0 and main.catalog.gates.has(TOWER_BASE):
		var stand: Node3D = _ghost_part(TOWER_BASE, solid)
		stand.name = "TowerStand"
		stand.position = Vector3(0, -lift, 0)
		_ghost.add_child(stand)
	# Arrow on the ground in front of the gate: the direction it is flown through.
	var openings: Array = main.catalog.openings(gate_id)
	if not openings.is_empty():
		_arrow = MeshInstance3D.new()
		var prism: PrismMesh = PrismMesh.new()
		var hint: float = main.course.scale_hint()
		prism.size = Vector3(hint * 0.5, hint * 0.7, 0.01)
		_arrow.mesh = prism
		var normal: Vector3 = Game.vec3(openings[0].get("normal"), Vector3(0, 0, -1))
		normal.y = 0.0
		normal = normal.normalized() if normal.length() > 0.1 else Vector3(0, 0, -1)
		var bounds: AABB = main.catalog.aabb(gate_id)
		var reach: float = maxf(bounds.size.z * 0.5, 0.1) + hint * 0.9
		# A PrismMesh points along +Y: lay it flat, tip along the normal.
		_arrow.transform = Transform3D(Basis(normal.cross(Vector3.UP).normalized(), normal, Vector3.UP), normal * reach + Vector3(0, 0.03 - lift, 0))
		_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(_arrow)
		if solid:
			_arrow.material_override = main.catalog.ghost_material(GHOST_OK)
	if not solid:
		main.catalog.tint_ghost(_ghost, GHOST_OK)


func _update_drag() -> void:
	if _drag.is_empty():
		return
	if str(_drag.get("mode")) == "pad":
		_update_pad()
		return
	if str(_drag.get("mode")) == "pad_gizmo":
		_update_pad_gizmo()
		return
	if str(_drag.get("mode")) == "lift":
		_update_lift()
		return
	if not bool(_drag["moved"]) and _local_mouse().distance_to(_press_pos) > DRAG_START_PIXELS:
		_drag["moved"] = true
	var over_ui: bool = _over_ui()
	if _ghost == null:
		return
	if _drag.has("axis") or _drag.has("spin"):
		_update_gizmo_drag()
		return
	if over_ui and str(_drag["mode"]) == "new":
		_ghost.visible = false
		_drag["valid"] = false
		return
	var t: Dictionary = _target(str(_drag["gate"]), int(_drag["item"]), not (_drag.get("preset", {}) as Dictionary).is_empty())
	_drag["valid"] = bool(t["valid"])
	_drag["on"] = int(t["on"])
	_drag["beside"] = int(t.get("beside", -1))
	_drag["pos"] = t["pos"]
	_drag["snap"] = t["snap"]
	if not is_nan(float(t["yaw"])):
		_drag["yaw"] = float(t["yaw"])
	_drag["pitch"] = float(t.get("pitch", 0.0))
	_ghost.visible = true
	var lift: float = float(_drag.get("lift", 0.0))
	var ghost_basis: Basis = Basis(Vector3.UP, deg_to_rad(float(_drag["yaw"])))
	if float(_drag["pitch"]) != 0.0:
		ghost_basis = ghost_basis * Basis(Vector3.RIGHT, deg_to_rad(float(_drag["pitch"])))
	_ghost.transform = Transform3D(ghost_basis, (t["pos"] as Vector3) + Vector3(0, lift, 0))
	var stand: Node = _ghost.get_node_or_null("TowerStand")
	if stand != null:
		(stand as Node3D).visible = str(t["snap"]) != "stack"
	var color: Color = GHOST_BAD
	if bool(t["valid"]):
		color = GHOST_OK if str(t["snap"]) == "ground" else GHOST_SNAP
	if color != _ghost_color and not bool(_drag.get("solid", false)):
		_ghost_color = color
		main.catalog.tint_ghost(_ghost, color)
	_set_status({"ground": "On the ground", "stack": "Stacks on the gate below", "mount": "On the gate's corner", "side": "Side by side with the gate next to it", "block": "Snaps onto the RaceGOW frame"}.get(str(t["snap"]), "") if bool(t["valid"]) else "Cannot be placed here")


func _update_pad() -> void:
	var ray: Array = main.overview.ray(main.overview.pointer())
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 2000.0, 1, main.course.item_bodies() + main.course.hidden_bodies)
	var hit: Dictionary = _space().intersect_ray(q)
	if hit.is_empty():
		return
	var pos: Vector3 = main.course.clamp_to_zone(hit["position"])
	pos.y = main.course.ground_at(pos, float(hit["position"].y) + 0.6) + 0.08 + main.course.scale_hint() * 0.04
	var spawn: Dictionary = track.get("spawn", {})
	spawn["pos"] = Game.arr3(pos)
	spawn["auto"] = false
	track["spawn"] = spawn
	main.course.refresh_route()
	_place_ring()


func _cancel_drag() -> void:
	_clear_turn()
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	_arrow = null
	if not _drag.is_empty() and str(_drag.get("mode")) in ["move", "lift"]:
		main.course.hide_items([])
	_drag = {}


func _drop() -> void:
	if _drag.is_empty():
		return
	var mode: String = str(_drag["mode"])
	if mode == "pad" or mode == "pad_gizmo":
		_drag = {}
		_mark_dirty()
		_push_history()
		if main.has_method("pad_changed"):
			main.call("pad_changed")
		_refresh_selection()
		return
	if mode == "lift":
		var lifted: int = int(_drag["item"])
		var to_h: float = float(_drag["lift"])
		var changed: bool = absf(to_h - float(_drag["start_lift"])) > 0.0005
		_cancel_drag()
		_drop_ms = Time.get_ticks_msec()
		if changed:
			set_lift(lifted, to_h)
		else:
			_refresh_selection()
		return
	if not bool(_drag["valid"]) or _ghost == null or not _ghost.visible:
		if mode == "move":
			_cancel_drag()
			_refresh_selection()
		return
	var lift: float = float(_drag.get("lift", 0.0))
	var pos: Vector3 = (_drag["pos"] as Vector3) + Vector3(0, lift, 0)
	var yaw: float = wrapf(float(_drag["yaw"]), -180.0, 180.0)
	var keep: bool = mode == "new" and Input.is_key_pressed(KEY_SHIFT)
	var gate_id: String = str(_drag["gate"])
	var snapped_on: int = int(_drag.get("on", -1))
	if str(_drag.get("snap")) == "stack" and snapped_on >= 0 and snapped_on < _items().size():
		# The gate below turns into its stack module (its own set's), so it carries the new one; under a narrower
		# gate it stays as it is (the new one stands on its top bar).
		var below: Dictionary = _items()[snapped_on]
		var module: String = _module_for(str(below.get("gate")))
		if module != "" and _stack_fit(str(below.get("gate")), gate_id) == "same":
			below["gate"] = module
	if mode == "new":
		var preset: Dictionary = _drag.get("preset", {})
		var stack_n: int = int(preset.get("stack", 1))
		var placed: String = gate_id
		if stack_n > 1 and _module_for(gate_id) != "":
			placed = _module_for(gate_id)
		if str(_drag.get("snap")) == "stack":
			placed = str(STACK_TOP.get(placed, placed))
		_items().append({"gate": placed, "pos": Game.arr3(pos), "yaw": snappedf(yaw, 0.01), "on": int(_drag["on"])})
		var index: int = _items().size() - 1
		if float(_drag.get("pitch", 0.0)) != 0.0:
			_items()[index]["pitch"] = snappedf(float(_drag["pitch"]), 0.01)
		if lift > 0.0:
			_items()[index]["lift"] = snappedf(lift, 0.001)
		if int(_drag.get("beside", -1)) >= 0:
			_items()[index]["beside"] = int(_drag["beside"])
		if stack_n > 1 and placed != gate_id:
			# Built level by level: each new level is the gate on the module below; the levels in between
			# become modules as the next one goes on.
			_stack_up(index, gate_id, stack_n)
		var last: int = index
		for k: int in range(1, int(preset.get("side", 1))):
			var next: int = _add_beside(last, 1, gate_id)
			if next >= 0:
				last = next
		# A new piece stays out of the race order (owner 2026-12-18: "race line shouldn't directly connect to a
		# newly drawn gate"): it joins when connected (drag from a gate's centre, or Add to the race order).
		selected = index
	else:
		var moved_item: Dictionary = _items()[int(_drag["item"])]
		if int(_drag.get("beside", -1)) >= 0 and not _dependents(int(_drag["item"])).has(int(_drag["beside"])):
			moved_item["beside"] = int(_drag["beside"])
		elif not _drag.has("spin") and (not _drag.has("axis") or pos.distance_to(_drag["start_pos"]) > 0.01):
			# Moved away (a free drag, or along an arrow) it is on its own; turned in place it stays beside.
			moved_item.erase("beside")
		var left_below: int = int(moved_item.get("on", -1))
		var moved_gid: String = str(moved_item.get("gate"))
		if str(_drag.get("snap")) == "stack":
			moved_item["gate"] = str(STACK_TOP.get(moved_gid, moved_gid))
		elif int(_drag["on"]) < 0 and STACK_BASE.has(moved_gid):
			moved_item["gate"] = str(STACK_BASE[moved_gid])
		var lead_old: Vector3 = Game.vec3(moved_item.get("pos"))
		var lead_old_yaw: float = float(moved_item.get("yaw", 0.0))
		_move_item(int(_drag["item"]), pos, yaw, int(_drag["on"]))
		var turn_by: float = float(moved_item.get("yaw", 0.0)) - lead_old_yaw
		var carry: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(turn_by)), Game.vec3(moved_item.get("pos"))) \
				* Transform3D(Basis(), -lead_old)
		for r: int in _drag.get("group", []):
			var other: Dictionary = _items()[r]
			var was: Vector3 = Game.vec3(other.get("pos"))
			var to_p: Vector3 = carry * was
			# Each piece of the group keeps its own height over the ground (the lead is set on the ground when
			# dragged: carried by its drop, a piece standing lower than a raised lead went under the ground).
			if int(other.get("on", -1)) < 0:
				to_p.y = main.course.ground_at(to_p, was.y + 0.6) + (was.y - main.course.ground_at(was, was.y + 0.6))
			_move_item(r, to_p, wrapf(float(other.get("yaw", 0.0)) + turn_by, -180.0, 180.0), int(other.get("on", -1)))
		if not (_drag.get("group", []) as Array).is_empty():
			_loose_beside([int(_drag["item"])] + (_drag["group"] as Array))
		if not (_drag.has("axis") or _drag.has("spin")) or bool(_drag.get("pitch_spin", false)):
			if float(_drag.get("pitch", 0.0)) != 0.0:
				moved_item["pitch"] = snappedf(float(_drag["pitch"]), 0.01)
			else:
				moved_item.erase("pitch")
		if left_below >= 0 and left_below != int(_drag["on"]) and not _carries_gate(left_below) \
				and not _on_corner(str(moved_item.get("gate"))):
			# Taken off a stack: the module it stood on is a plain gate again.
			_items()[left_below]["gate"] = _plain_for(str(_items()[left_below].get("gate")))
		selected = int(_drag["item"])
	_cancel_drag()
	_drop_ms = Time.get_ticks_msec()
	_after_edit(true)
	if keep:
		_begin_new(gate_id, true, {"lift": lift} if lift > 0.0 else {})


func _move_item(index: int, pos: Vector3, yaw: float, on: int) -> void:
	var items: Array = _items()
	var item: Dictionary = items[index]
	var old: Transform3D = Course.item_transform(item)
	item["pos"] = Game.arr3(pos)
	item["yaw"] = snappedf(yaw, 0.01)
	item["on"] = on
	var now: Transform3D = Course.item_transform(item)
	# Carry whatever stands on it along, as one rigid piece.
	var delta: Transform3D = now * old.affine_inverse()
	var turn: float = float(item["yaw"]) - rad_to_deg(old.basis.get_euler().y)
	for dep: int in _dependents(index):
		var d: Dictionary = items[dep]
		d["pos"] = Game.arr3(delta * Game.vec3(d.get("pos")))
		d["yaw"] = snappedf(wrapf(float(d.get("yaw", 0.0)) + turn, -180.0, 180.0), 0.01)


func _after_edit(rebuild: bool) -> void:
	# No sizes: the track belongs to the place its gates stand in (grid, ground and camera rules follow it).
	var place: String = main.tracks.place_of(track)
	if place != _zone():
		track["zone"] = place
		_update_snap_button()
	_rebuild_grid()
	if bool((track.get("spawn", {}) as Dictionary).get("auto", true)):
		main.course.auto_spawn()
	var remapped: Dictionary = _remap_line_shape()
	_refit_warn.clear()
	if main.course.curve_on():
		_curve_sync(remapped)
	if rebuild:
		main.course.rebuild()
	else:
		main.course.refresh_route()
	_mark_dirty()
	_refresh_selection()
	_refresh_line_marks()
	_push_history()
	_plan_soon()


# ---------------------------------------------------------------------------------------------------- edits

func rotate_selected(degrees: float) -> void:
	if not _drag.is_empty() and _drag.has("yaw"):
		if str(_drag.get("snap")) == "stack":
			return
		_drag["yaw"] = wrapf(float(_drag["yaw"]) + degrees, -180.0, 180.0)
		_update_drag()
		return
	if selected == PAD:
		var spawn: Dictionary = track.get("spawn", {})
		if not spawn.has("pos"):
			var xf: Transform3D = main.course.spawn_transform()
			spawn["pos"] = Game.arr3(xf.origin)
		var now: float = float(spawn.get("yaw", rad_to_deg(main.course.spawn_transform().basis.get_euler().y)))
		spawn["yaw"] = snappedf(wrapf(now + degrees, -180.0, 180.0), 0.01)
		spawn["auto"] = false
		track["spawn"] = spawn
		_after_edit(false)
		if main.has_method("pad_changed"):
			main.call("pad_changed")
		return
	if selected < 0:
		return
	# Several pieces selected (owner 2026-12-19: "multi object move and delete and rotate"): the whole group turns as
	# one piece round its centre; each carries its own stack along.
	var roots: Array = _selection_roots(_selection())
	if roots.size() > 1:
		var free: Array = []
		for r: int in roots:
			var it: Dictionary = _items()[r]
			if int(it.get("on", -1)) < 0 or _on_corner(str(it.get("gate"))):
				free.append(r)
		if free.is_empty():
			return
		var centre: Vector3 = Vector3.ZERO
		for r: int in free:
			centre += Game.vec3(_items()[r].get("pos"))
		centre /= float(free.size())
		var spin: Basis = Basis(Vector3.UP, deg_to_rad(degrees))
		for r: int in free:
			var it: Dictionary = _items()[r]
			var p: Vector3 = Game.vec3(it.get("pos"))
			var q: Vector3 = centre + spin * Vector3(p.x - centre.x, 0.0, p.z - centre.z)
			_move_item(r, Vector3(q.x, p.y, q.z), wrapf(float(it.get("yaw", 0.0)) + degrees, -180.0, 180.0), int(it.get("on", -1)))
		_loose_beside(free)
		_set_status("%d pieces turned %+.0f°" % [free.size(), degrees])
		_after_edit(true)
		return
	var item: Dictionary = _items()[selected]
	if int(item.get("on", -1)) >= 0 and not _on_corner(str(item.get("gate"))):
		_set_status("Stacked gates turn with the gate below")
		return
	_move_item(selected, Game.vec3(item.get("pos")), wrapf(float(item.get("yaw", 0.0)) + degrees, -180.0, 180.0), int(item.get("on", -1)))
	_after_edit(true)


func delete_selected() -> void:
	var sel: Array = _selection()
	if sel.is_empty():
		return
	# Delete in the middle of a drag: the drag ends first (it holds the piece's number; dropped after the delete it
	# moved another piece, or crashed the game when the number was gone).
	if not _drag.is_empty():
		_cancel_drag()
	sel.sort()
	_home_planes(sel)
	for k: int in range(sel.size() - 1, -1, -1):
		_delete_one(int(sel[k]))
	_multi.clear()
	selected = NONE
	_after_edit(true)


func _delete_one(index: int) -> void:
	var items: Array = _items()
	var below: int = int(items[index].get("on", -1))
	if below >= 0 and _on_corner(str(items[below].get("gate"))):
		below = -1
	var drop: float = 0.0
	if below >= 0:
		drop = _stack_top(str(items[below].get("gate")), str(items[index].get("gate")))
	# Only the selected piece goes. What stood on it settles down onto the piece below it (or the ground), and
	# everything stacked higher comes down with it.
	var gone_y: float = Game.vec3(items[index].get("pos")).y
	for dep: int in _dependents(index):
		var d: Dictionary = items[dep]
		if int(d.get("beside", -1)) == index:
			d.erase("beside")
		if int(d.get("on", -1)) != index:
			continue
		var p: Vector3 = Game.vec3(d.get("pos"))
		var new_y: float
		if below >= 0:
			d["on"] = below
			if _on_corner(str(d.get("gate"))):
				new_y = p.y - drop
			else:
				new_y = Game.vec3(items[below].get("pos")).y + _stack_top(str(items[below].get("gate")), str(d.get("gate")))
		else:
			d["on"] = -1
			new_y = gone_y if int(items[index].get("on", -1)) < 0 else main.course.ground_at(p)
		_shift_stack(dep, Vector3(0.0, new_y - p.y, 0.0))
	_remove_item(index)
	if below > index:
		below -= 1
	if below >= 0 and not _carries_gate(below):
		# The top came off: the module below is a plain gate again (elbows, not open tees).
		items[below]["gate"] = _plain_for(str(items[below].get("gate")))


# The active piece first, then the others picked with Shift + click (stale or repeated ones left out).
func _selection() -> Array:
	var out: Array = []
	var n: int = _items().size()
	if selected >= 0 and selected < n:
		out.append(selected)
	for i: Variant in _multi:
		if int(i) >= 0 and int(i) < n and not out.has(int(i)):
			out.append(int(i))
	return out


# Selected pieces that do not stand on (or beside) another selected one: each carries its own stack along.
# Pieces moved as a group: one that was beside a piece left where it stood, or a flag on the corner of a gate left
# where it stood, is on its own now (it kept the link and stood metres away from the piece it was marked as beside
# or on).
func _loose_beside(roots: Array) -> void:
	var moved: Dictionary = {}
	for r: int in roots:
		for j: int in [r] + _dependents(r):
			moved[j] = true
	for j: Variant in moved:
		var it: Dictionary = _items()[int(j)]
		if it.has("beside") and not moved.has(int(it["beside"])):
			it.erase("beside")
		var on: int = int(it.get("on", -1))
		if on >= 0 and not moved.has(on) and _on_corner(str(it.get("gate"))):
			it["on"] = -1


func _selection_roots(sel: Array) -> Array:
	var inside: Dictionary = {}
	for i: int in sel:
		for d: int in _dependents(i):
			inside[d] = true
	var out: Array = []
	for i: int in sel:
		if not inside.has(i):
			out.append(i)
	return out


func _toggle_multi(hit: int) -> void:
	if hit == selected:
		# The active one leaves the selection: the last one picked becomes active.
		selected = int(_multi.pop_back()) if not _multi.is_empty() else NONE
	elif _multi.has(hit):
		_multi.erase(hit)
	else:
		if selected >= 0:
			_multi.append(selected)
		selected = hit
	_multi = _selection().slice(1)
	_set_status("%d selected" % _selection().size())


# Shift + D duplicates the selection, out of the race order; Ctrl + D duplicates it into the race order (owner
# 2026-12-18). Each piece's stack and side gates come along. The copies then follow the mouse: click to place them
# (right-click / Esc leaves them where the originals stand, as in Blender).
func duplicate_selected(connect: bool = false) -> void:
	if tool_mode == "line" or not _drag.is_empty():
		return
	var sel: Array = _selection()
	if sel.is_empty():
		return
	var items: Array = _items()
	var copy_set: Array = []
	for i: int in _selection_roots(sel):
		for j: int in [i] + _dependents(i):
			if not copy_set.has(j):
				copy_set.append(j)
	var base: int = items.size()
	var map: Dictionary = {}
	for k: int in copy_set.size():
		map[copy_set[k]] = base + k
	for orig: int in copy_set:
		var c: Dictionary = (items[orig] as Dictionary).duplicate(true)
		var on: int = int(c.get("on", -1))
		if on >= 0:
			c["on"] = int(map.get(on, -1))
		if c.has("beside"):
			if map.has(int(c["beside"])):
				c["beside"] = int(map[int(c["beside"])])
			else:
				c.erase("beside")
		items.append(c)
	if connect:
		# The copies' passes go right after the originals' last one, in the same order and directions; copies of
		# pieces not flown yet join the end, the way new gates used to.
		var route: Array = _route()
		var copies: Array = []
		var last: int = -1
		for slot: int in route.size():
			var e: Dictionary = route[slot]
			if map.has(int(e.get("item", -1))):
				var ce: Dictionary = e.duplicate(true)
				ce["item"] = int(map[int(e["item"])])
				ce.erase("h_in")
				ce.erase("h_out")
				copies.append(ce)
				last = slot
		var at: int = last + 1 if last >= 0 else route.size()
		for ce: Dictionary in copies:
			route.insert(at, ce)
			at += 1
		for orig: int in copy_set:
			if not _route_slots(orig).is_empty():
				continue
			if not _item_openings(orig).is_empty():
				route.append({"item": int(map[orig]), "opening": 0, "flip": false, "auto": AUTO_GATE.duplicate()})
	var new_roots: Array = []
	for i: int in _selection_roots(sel):
		new_roots.append(int(map[i]))
	selected = new_roots[0]
	_multi = new_roots.slice(1)
	_after_edit(true)
	_begin_move(selected)
	_set_status("Duplicated %d piece%s%s: move and click to place" % [copy_set.size(), "" if copy_set.size() == 1 else "s",
			" (in the race order)" if connect else ""])


func _route_slots(index: int) -> Array:
	var out: Array = []
	var route: Array = _route()
	for i: int in route.size():
		if int(route[i].get("item", -1)) == index:
			out.append(i)
	return out


func _shift_route(slot: int, by: int) -> void:
	var route: Array = _route()
	var to: int = slot + by
	if slot < 0 or to < 0 or slot >= route.size() or to >= route.size():
		return
	var first: Variant = route[0]
	var entry: Variant = route[slot]
	route[slot] = route[to]
	route[to] = entry
	var note: String = _pad_follows_first(first)
	_after_edit(false)
	if note != "":
		_set_status("Race order: %d -> %d%s" % [slot + 1, to + 1, note])


func _make_first(slot: int) -> void:
	var route: Array = _route()
	if slot <= 0 or slot >= route.size():
		return
	var first: Variant = route[0]
	var turned: Array = route.slice(slot) + route.slice(0, slot)
	route.clear()
	route.append_array(turned)
	var note: String = _pad_follows_first(first)
	_after_edit(false)
	if note != "":
		_set_status("New first gate" + note)


# A start pad placed by hand faced the first gate: when another one becomes first, the pad is placed again in front
# of it (as Reverse does). Returns the note for the status line, "" when nothing changed.
func _pad_follows_first(old_first: Variant) -> String:
	var route: Array = _route()
	if route.is_empty() or is_same(route[0], old_first):
		return ""
	var spawn: Dictionary = track.get("spawn", {})
	if bool(spawn.get("auto", true)):
		return ""
	spawn["auto"] = true
	track["spawn"] = spawn
	return " (the start pad was placed again in front of the new first gate)"


func flip_selected() -> void:
	var slots: Array = _route_slots(selected)
	if slots.is_empty():
		return
	for slot: int in slots:
		var entry: Dictionary = _route()[slot]
		if entry.has("mark"):
			entry["mark"] = "left" if str(entry["mark"]) == "right" else "right"
			_drop_auto(entry, "side")
		else:
			entry["flip"] = not bool(entry.get("flip", false))
			_drop_auto(entry, "dir")
	_after_edit(false)


func _add_pass() -> void:
	if selected < 0:
		return
	var count: int = _item_openings(selected).size()
	if count == 0:
		return
	var used: int = _route_slots(selected).size()
	_route().append({"item": selected, "opening": used % count, "flip": false, "auto": AUTO_GATE.duplicate()})
	_after_edit(false)


func _remove_pass() -> void:
	var slots: Array = _route_slots(selected)
	if slots.is_empty():
		return
	_route().remove_at(int(slots[slots.size() - 1]))
	_after_edit(false)


func cycle_snap() -> void:
	if _grid_only():
		_set_status("A whoop track snaps to its grid only")
		return
	move_snap = (move_snap + 1) % MOVE_STEPS.size()
	if float(MOVE_STEPS[move_snap]) == 0.0:
		move_snap = (move_snap + 1) % MOVE_STEPS.size()
	main.tracks.prefs["move_snap"] = move_snap
	main.tracks.save_prefs()
	_update_snap_button()
	_rebuild_grid()
	_update_drag()


func cycle_turn_snap() -> void:
	if _grid_only():
		_set_status("A whoop track turns in quarter turns only")
		return
	rot_snap = (rot_snap + 1) % ROT_STEPS.size()
	main.tracks.prefs["rot_snap"] = rot_snap
	main.tracks.save_prefs()
	_update_snap_button()


func _update_snap_button() -> void:
	var on: bool = _grid_only() or bool(main.tracks.prefs.get("snap_on", true))
	var turn_on: bool = _grid_only() or bool(main.tracks.prefs.get("turn_snap_on", true))
	_snap_button.text = _move_label(move_snap if float(MOVE_STEPS[move_snap]) != 0.0 else 0)
	_turn_snap_button.text = "90°" if _grid_only() else "%d°" % int(ROT_STEPS[rot_snap])
	_snap_button.modulate = Color.WHITE if on else Color(1, 1, 1, 0.55)
	_turn_snap_button.modulate = Color.WHITE if turn_on else Color(1, 1, 1, 0.55)
	for pair: Array in [[_magnet, on], [_turn_magnet, turn_on]]:
		var m: Button = pair[0]
		if m != null and m.button_pressed != bool(pair[1]):
			m.set_pressed_no_signal(bool(pair[1]))
			UI.sync_toggle(m)
	_update_cone_button()


func _rebuild_grid() -> void:
	# Only grids coarse enough to read are drawn (the guide grids, 45 and 90 cm), magnet on or off.
	var step: float = _move_step(true)
	_grid.visible = step >= 0.3 or (_grid_only() and step > 0.0)
	if not _grid.visible:
		return
	# The grid snaps everywhere on the map; it is drawn over the court, a strip round it and wherever the track's pieces
	# stand (a fine whoop grid over the whole map would be thousands of lines). Lines in the grid's own frame.
	var turn: float = _grid_turn()
	var from: Vector3 = _grid_origin()
	from.y = main.tracks.zone_ground(_zone()) + 0.02
	_grid.transform = Transform3D(Basis(Vector3.UP, turn), from)
	var half: Vector2 = main.tracks.zone_half(_zone())
	var centre: Vector3 = main.tracks.zone_center(_zone())
	var zlo: Vector3 = Vector3.ZERO
	var box_lo: Vector3 = Vector3(INF, 0, INF)
	var box_hi: Vector3 = Vector3(-INF, 0, -INF)
	for side: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var p: Vector3 = (centre + Vector3(side.x * half.x, 0.0, side.y * half.y).rotated(Vector3.UP, main.tracks.zone_yaw(_zone())) - from).rotated(Vector3.UP, -turn)
		box_lo = Vector3(minf(box_lo.x, p.x), 0, minf(box_lo.z, p.z))
		box_hi = Vector3(maxf(box_hi.x, p.x), 0, maxf(box_hi.z, p.z))
	var pts: Array = [main.course.spawn_transform().origin]
	for it: Variant in _items():
		pts.append(Game.vec3((it as Dictionary).get("pos")))
	var mid: Vector3 = Vector3.ZERO
	for q: Vector3 in pts:
		var p: Vector3 = (q - from).rotated(Vector3.UP, -turn)
		box_lo = Vector3(minf(box_lo.x, p.x), 0, minf(box_lo.z, p.z))
		box_hi = Vector3(maxf(box_hi.x, p.x), 0, maxf(box_hi.z, p.z))
		mid += p
	mid /= float(pts.size())
	# At most ~900 lines a way round the track's middle; the strip round it is a few metres wide.
	var cap: float = step * 450.0
	var reach: float = clampf(step * 4.0, 1.5, 6.0)
	var lo: Vector3 = Vector3(maxf(box_lo.x, mid.x - cap) - reach, 0, maxf(box_lo.z, mid.z - cap) - reach)
	var hi: Vector3 = Vector3(minf(box_hi.x, mid.x + cap) + reach, 0, minf(box_hi.z, mid.z + cap) + reach)
	lo.x = -ceil(-lo.x / step) * step
	lo.z = -ceil(-lo.z / step) * step
	var y: float = 0.0
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	# In the whoop room every second line is a 24 in lattice cell edge: drawn stronger.
	var minor: Color = Color(0.3, 0.85, 1.0, 0.3)
	var major: Color = Color(0.3, 0.85, 1.0, 0.65)
	var every: int = 2 if _grid_only() else 0
	var x: float = lo.x
	var k: int = int(round((x - zlo.x) / step))
	while x <= hi.x + 0.001:
		var c: Color = major if every > 0 and posmod(k, every) == 0 else minor
		verts.append(Vector3(x, y, lo.z))
		verts.append(Vector3(x, y, hi.z))
		cols.append(c)
		cols.append(c)
		x += step
		k += 1
	var z: float = lo.z
	k = int(round((z - zlo.z) / step))
	while z <= hi.z + 0.001:
		var c: Color = major if every > 0 and posmod(k, every) == 0 else minor
		verts.append(Vector3(lo.x, y, z))
		verts.append(Vector3(hi.x, y, z))
		cols.append(c)
		cols.append(c)
		z += step
		k += 1
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_grid.mesh = mesh


# ---------------------------------------------------------------------------------------------------- gate set building

# The stack module of a gate's kind (open tee tops that carry the next level), "" when it has none.
# Gates the dragged one could stand on: a fit (_stack_fit) and nothing on top of them yet (a column offers its top).
func _stack_bases(gate_id: String, moving: int, skip: Array) -> Array:
	var items: Array = _items()
	var bases: Array = []
	for i: int in items.size():
		if skip.has(i) or _stack_fit(str(items[i].get("gate")), gate_id) == "":
			continue
		var carried: bool = false
		for j: int in items.size():
			if j != moving and int(items[j].get("on", -1)) == i \
					and (not _on_corner(str(items[j].get("gate"))) or _on_corner(str(items[i].get("gate")))):
				carried = true
		if not carried:
			bases.append(i)
	return bases


# The stacked placement on a base gate, as a drop target.
func _stack_spot(base_index: int, gate_id: String, moving: int) -> Dictionary:
	var items: Array = _items()
	var base: Dictionary = items[base_index]
	var pos: Vector3 = Course.item_transform(base).origin + Vector3.UP * _stack_top(str(base.get("gate")), gate_id)
	var fits: bool = _column_levels(base_index) < MAX_STACK
	return {"pos": pos, "yaw": float(base.get("yaw", 0.0)), "on": base_index, "snap": "stack", "valid": fits}


# Gates in the column this item belongs to (flags and poles on corners do not count).
func _column_levels(index: int) -> int:
	var items: Array = _items()
	var at: int = _column_top(index)
	var n: int = 0
	var guard: int = 0
	while at >= 0 and at < items.size() and guard < 64:
		if not _on_corner(str(items[at].get("gate"))):
			n += 1
		at = int(items[at].get("on", -1))
		guard += 1
	return n


# Flags and poles (the MCK slalom pole is flown like a flag, owner 2026-12-17) go on gate corners and stay with them.
func _on_corner(gid: String) -> bool:
	return main.catalog.kind(gid) in ["flag", "pole"]


# How a gate can stand on another: "same" (same kind: the one below becomes its stack module), "narrow" (a narrower
# pipe gate on the top bar of a wider one) or "" (not at all).
func _stack_fit(base_gid: String, gid: String) -> String:
	var st: Dictionary = main.catalog.stack(base_gid)
	var mine: Dictionary = main.catalog.stack(gid)
	if st.is_empty() or mine.is_empty() or st.get("group") == null or mine.get("group") == null:
		return ""
	if str(st.get("group")) == str(mine.get("group")):
		return "same" if bool(st.get("can_carry", false)) or _module_for(base_gid) != "" else ""
	# Only a flat frame stands on a top bar (a cube's or a footed gate's legs would hang in the air).
	if main.catalog.aabb(gid).size.x <= main.catalog.aabb(base_gid).size.x - 0.05 and main.catalog.aabb(gid).size.z <= 0.3 \
			and not main.catalog.openings(base_gid).is_empty():
		return "narrow"
	return ""


# Height above the gate below where a gate stacked on it stands.
func _stack_top(base_gid: String, gid: String) -> float:
	if _stack_fit(base_gid, gid) == "same":
		return float(main.catalog.stack(_module_for(base_gid)).get("top", 0.0))
	var st: Dictionary = main.catalog.stack(base_gid)
	if bool(st.get("can_carry", false)) and st.get("top") != null:
		return float(st["top"])
	return main.catalog.aabb(base_gid).end.y


func _module_for(gid: String) -> String:
	var own: Dictionary = _set_of(gid)
	var module_of: Dictionary = own.get("module_of", {})
	if module_of.has(gid) or module_of.values().has(gid):
		var m: String = str(module_of.get(gid, gid))
		return m if main.catalog.gates.has(m) else ""
	if str(own.get("module", "")) != "" and main.catalog.gates.has(str(own["module"])):
		return str(own["module"])
	var st: Dictionary = main.catalog.stack(gid)
	if st.is_empty() or st.get("group") == null:
		return ""
	if bool(st.get("can_carry", false)) and st.get("top") != null:
		return gid
	for id: String in main.catalog.order:
		var other: Dictionary = main.catalog.stack(id)
		if other.is_empty() or str(other.get("group")) != str(st.get("group")):
			continue
		if bool(other.get("can_carry", false)) and other.get("top") != null and main.catalog.openings(id).size() == 1:
			return id
	return ""


# The plain gate of a stack module's kind (elbow tops: the top level of a stack, or a gate on its own). The race
# set's gate wins where it is of that kind; a start gate is never the gate added next to or on top of another.
func _plain_for(gid: String) -> String:
	# A set's stack module or start gate -> its gate of the same size (a 5x5 one became the set's 7x6 gate: 2026-12-23).
	var p: Dictionary = Sets.parse(gid)
	var plain: String = str({"M": "G", "S": "G", "G": "G", "QM": "Q", "QS": "Q", "Q": "Q", "BS": "B", "B": "B", "WS": "W", "W": "W", "TM": "T"}.get(str(p.get("piece", "")), ""))
	if plain != "" and main.catalog.gates.has(Sets.make_id(str(p["key"]), plain, int(p["style"]))):
		return Sets.make_id(str(p["key"]), plain, int(p["style"]))
	var own: Dictionary = _set_of(gid)
	if not own.is_empty() and main.catalog.gates.has(str(own["gate"])):
		return str(own["gate"])
	var st: Dictionary = main.catalog.stack(gid)
	var gate_set: Dictionary = _set_for("")
	var set_gate: String = str(gate_set.get("gate", ""))
	if st.is_empty() or st.get("group") == null:
		return set_gate if gid == str(gate_set.get("start", "")) and set_gate != "" else gid
	var set_st: Dictionary = main.catalog.stack(set_gate)
	if not set_st.is_empty() and str(set_st.get("group")) == str(st.get("group")) and not bool(set_st.get("can_carry", false)):
		return set_gate
	if not bool(st.get("can_carry", false)):
		return gid
	for id: String in main.catalog.order:
		var other: Dictionary = main.catalog.stack(id)
		if not other.is_empty() and str(other.get("group")) == str(st.get("group")) and not bool(other.get("can_carry", false)) \
				and id != str(gate_set.get("start", "")):
			return id
	return gid


# Is there a gate (not a flag) standing on this item?
func _carries_gate(index: int) -> bool:
	for item: Dictionary in _items():
		if int(item.get("on", -1)) == index and not _on_corner(str(item.get("gate"))):
			return true
	return false


# Centre to centre of two gates standing side by side, uprights touching.
func _side_spacing(gid: String) -> float:
	# Lattice cells share their pipes with the next cell: one 24 in pitch apart, not frame width apart.
	if LATTICE_SNAP.has(gid):
		return float(main.catalog.stack(gid).get("top", 0.6096))
	# MCK cubes share their wall with the next cube (course.gd draws the frame once): one cube width apart.
	if CUBES.has(gid):
		return 2.0 * 1.1244
	return main.catalog.aabb(gid).size.x + 0.02


func _column_bottom(index: int) -> int:
	var items: Array = _items()
	var guard: int = 0
	while guard < 64 and not _on_corner(str(items[index].get("gate"))):
		var on: int = int(items[index].get("on", -1))
		if on < 0 or on >= items.size():
			break
		index = on
		guard += 1
	return index


func _column_top(index: int) -> int:
	var items: Array = _items()
	var guard: int = 0
	var moved: bool = true
	while moved and guard < 64:
		moved = false
		guard += 1
		for i: int in items.size():
			if int(items[i].get("on", -1)) == index and not _on_corner(str(items[i].get("gate"))):
				index = i
				moved = true
				break
	return index


# Race order position after every pass through the item's column (bottom to top), or the end of the order.
func _after_column_slot(index: int) -> int:
	var column: Array = [_column_bottom(index)]
	column.append_array(_dependents(column[0]))
	var last: int = -1
	var route: Array = _route()
	for i: int in route.size():
		if column.has(int(route[i].get("item", -1))):
			last = i
	return last + 1 if last >= 0 else route.size()


# Is any gate of this one's column in the race order? A gate added on top of it or beside it joins the order only then
# (new pieces stay out of it until they are connected).
func _column_flown(index: int) -> bool:
	var column: Array = [_column_bottom(index)]
	column.append_array(_dependents(column[0]))
	return column.any(func(i: Variant) -> bool: return not _route_slots(int(i)).is_empty())


func _flip_of(index: int) -> bool:
	for entry: Variant in _route():
		if int(entry.get("item", -1)) == index and not entry.has("mark"):
			return bool(entry.get("flip", false))
	return false


func _stack_up(index: int, gate_id: String, levels: int) -> void:
	var top: int = index
	for level: int in range(1, levels):
		var next: int = _add_on_top(top, gate_id)
		if next < 0:
			break
		top = next


# A gate on top of this one: it becomes its stack module and the new gate sits on its tees. Flags on its top
# corners go up with the top. Returns the new top's index, or -1.
func _add_on_top(index: int, gate_id: String = "") -> int:
	var items: Array = _items()
	var item: Dictionary = items[index]
	var gid: String = str(item.get("gate"))
	if TOP_UPGRADE.has(gid):
		# No stack module: the gate turns into its double model, flown through both openings (if it is flown).
		var flip: bool = _flip_of(index)
		item["gate"] = str(TOP_UPGRADE[gid])
		if _column_flown(index):
			_route().insert(_after_column_slot(index), {"item": index, "opening": 1, "flip": flip})
		return index
	var module: String = _module_for(gid)
	if module == "":
		_set_status("This gate does not stack")
		return -1
	var top_gid: String = gate_id if gate_id != "" else _plain_for(gid)
	top_gid = str(STACK_TOP.get(top_gid, top_gid))
	var top_h: float = float(main.catalog.stack(module).get("top", 0.0))
	var base_pos: Vector3 = Game.vec3(item.get("pos"))
	if _column_levels(index) >= MAX_STACK:
		_set_status("A stack is at most %d gates" % MAX_STACK)
		return -1
	var slot: int = _after_column_slot(index)
	var flip2: bool = _flip_of(index)
	var flown: bool = _column_flown(index)
	item["gate"] = module
	items.append({"gate": top_gid, "pos": Game.arr3(base_pos + Vector3.UP * top_h), "yaw": float(item.get("yaw", 0.0)), "on": index})
	var top_index: int = items.size() - 1
	for i: int in items.size():
		if i == top_index or int(items[i].get("on", -1)) != index or not _on_corner(str(items[i].get("gate"))):
			continue
		var p: Vector3 = Game.vec3(items[i].get("pos"))
		items[i]["pos"] = Game.arr3(p + Vector3.UP * top_h)
		items[i]["on"] = top_index
	if flown and main.catalog.openings(top_gid).size() == 1:
		_route().insert(slot, {"item": top_index, "opening": 0, "flip": flip2})
	return top_index


# A gate standing right next to this one's column (side = +1 its right, -1 its left, looking along its normal
# reversed, i.e. its own +X), uprights touching. It is linked to it ("beside") so they move as one.
func _add_beside(index: int, side: int, gate_id: String = "") -> int:
	var items: Array = _items()
	var bottom: int = _column_bottom(index)
	var base: Dictionary = items[bottom]
	var base_gid: String = str(base.get("gate"))
	var gid: String = gate_id if gate_id != "" else _plain_for(base_gid)
	var width: float = maxf(_side_spacing(base_gid), _side_spacing(gid))
	var xf: Transform3D = Course.item_transform(base)
	var pos: Vector3 = xf * Vector3(float(side) * width, 0.0, 0.0)
	var lo: Vector3 = main.tracks.map_min()
	var hi: Vector3 = main.tracks.map_max()
	if pos.x < lo.x or pos.x > hi.x or pos.z < lo.z or pos.z > hi.z:
		_set_status("No room beside it: the edge of the map")
		return -1
	pos.y = main.course.ground_at(pos, pos.y + 1.5)
	var slot: int = _after_column_slot(bottom)
	var flown: bool = _column_flown(bottom)
	items.append({"gate": gid, "pos": Game.arr3(pos), "yaw": float(base.get("yaw", 0.0)), "on": -1, "beside": bottom})
	var new_index: int = items.size() - 1
	if flown and not main.catalog.openings(gid).is_empty():
		_route().insert(slot, {"item": new_index, "opening": 0, "flip": _flip_of(bottom)})
	return new_index


# A flag on one of the gate's top corners; its panel hangs outwards.
func _add_flag(index: int, mount: Vector3) -> int:
	var items: Array = _items()
	var holder: Dictionary = items[index]
	# The gate's own set's flag, of the kind last picked from the list (PVC flag or feather flag).
	# A pole picked last (the MCK slalom pole) goes on as it is, and MCK pieces (no colour set) take it by default.
	var flag: String = ""
	var holder_gid: String = str(holder.get("gate"))
	var holder_set: Dictionary = _set_of(holder_gid)
	var mck: bool = holder_gid.begins_with("C27")
	if mck and (flag_choice == "" or main.catalog.kind(flag_choice) != "pole") and main.catalog.gates.has("C27d"):
		flag = "C27d"
	elif flag_choice != "" and main.catalog.kind(flag_choice) == "pole":
		flag = flag_choice
	else:
		if holder_set.is_empty():
			holder_set = _set_for("")
		var flags: Array = holder_set.get("flags", [])
		if not flags.is_empty():
			flag = str(flags[mini(_flag_kind, flags.size() - 1)])
	if flag == "" or not main.catalog.gates.has(flag):
		flag = flag_choice
	if flag == "" or not main.catalog.gates.has(flag):
		return -1
	var world: Vector3 = Course.item_transform(holder) * mount
	var yaw: float = float(holder.get("yaw", 0.0)) + (180.0 if mount.x < 0.0 else 0.0)
	items.append({"gate": flag, "pos": Game.arr3(world), "yaw": snappedf(wrapf(yaw, -180.0, 180.0), 0.01), "on": index})
	return items.size() - 1


# ---------------------------------------------------------------------------------------------------- handles

func _clear_handles() -> void:
	if _handles == null:
		return
	for child: Node in _handles.get_children():
		_handles.remove_child(child)
		child.queue_free()
	_slots.clear()
	_gizmo = {}
	_gizmo_root = null
	_gizmo_hover = ""
	_hover_slot = -1


func _marker_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 10
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


# A slot marker: a square (flag slot) or a plus (an opening) facing the camera, or an arrowhead pointing where the next
# piece goes, drawn over everything.
func _make_marker(kind: String, pos: Vector3, size: float, dir: Vector3 = Vector3.UP) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mat: StandardMaterial3D = _marker_material(SLOT_FLAG if kind == "flag" else SLOT_GATE)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	if kind == "open":
		mi.mesh = _plus_mesh(size, 0.0)
		mat.albedo_color = Color(1, 1, 1, 0.97)
		# (a dark rim, so it reads on white lines and the sky)
		var rim: MeshInstance3D = MeshInstance3D.new()
		rim.mesh = _plus_mesh(size, size * 0.09)
		var dark: StandardMaterial3D = _marker_material(Color(0.02, 0.02, 0.03, 0.9))
		dark.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		dark.billboard_keep_scale = true
		dark.render_priority = 9
		rim.material_override = dark
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(rim)
	elif kind == "flag":
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(size, size, size * 0.1)
		mi.mesh = box
	else:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
		mi.mesh = _cone(size * 0.58, size)
		var ref_up: Vector3 = Vector3.UP if absf(dir.y) < 0.9 else Vector3.BACK
		var across: Vector3 = dir.cross(ref_up).normalized()
		mi.basis = Basis(across, dir, across.cross(dir))
		# (a dark rim, as the plus has)
		var edge: MeshInstance3D = MeshInstance3D.new()
		edge.mesh = _cone(size * 0.68, size * 1.26)
		edge.position = Vector3(0, size * 0.04, 0)
		var ink: StandardMaterial3D = _marker_material(Color(0.02, 0.02, 0.03, 0.9))
		ink.render_priority = 9
		edge.material_override = ink
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(edge)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	_handles.add_child(mi)
	return mi


static func _cone(radius: float, height: float) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 24
	m.rings = 1
	return m


# A plus sign in the XY plane (the marker turns to the camera), grown by `rim` all round.
static func _plus_mesh(size: float, rim: float) -> ArrayMesh:
	var a: float = size * 0.5 + rim
	var b: float = size * 0.13 + rim
	var verts: PackedVector3Array = PackedVector3Array()
	for q: Array in [[-a, -b, a, b], [-b, b, b, a], [-b, -a, b, -b]]:
		for c: Vector2 in [Vector2(q[0], q[1]), Vector2(q[2], q[1]), Vector2(q[2], q[3]), Vector2(q[0], q[1]), Vector2(q[2], q[3]), Vector2(q[0], q[3])]:
			verts.append(Vector3(c.x, c.y, 0.0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _refresh_handles() -> void:
	_clear_handles()
	if _handles == null or not visible or not _drag.is_empty():
		return
	_open_mark = null
	# The start pad and the racing line's points have the gizmo too (owner 2026-12-18: "there is no gizmo for starting
	# point nor a point").
	if tool_mode == "line":
		if _line_sel >= 0 and _line_sel < _shape().size():
			_build_gizmo(NONE, Game.vec3((_shape()[_line_sel] as Dictionary).get("pos")), 0.0, "point")
		return
	if selected == PAD:
		var pad_xf: Transform3D = main.course.spawn_transform()
		_build_gizmo(NONE, pad_xf.origin + Vector3.UP * 0.05, rad_to_deg(pad_xf.basis.get_euler().y), "pad")
		return
	var items: Array = _items()
	if selected < 0 or selected >= items.size():
		return
	var catalog: RefCounted = main.catalog
	var hint: float = main.course.scale_hint()
	var bottom: int = _column_bottom(selected)
	var top: int = _column_top(selected)
	var bottom_item: Dictionary = items[bottom]
	var top_item: Dictionary = items[top]
	var top_gid: String = str(top_item.get("gate"))
	var bottom_gid: String = str(bottom_item.get("gate"))
	var marker: float = clampf(hint * 0.13, 0.06, 0.28)
	var gid: String = str((items[selected] as Dictionary).get("gate"))
	var cube: bool = CUBES.has(gid)
	if cube:
		_cube_markers(selected, marker)
	if (catalog.kind(bottom_gid) == "gate" or LATTICE.has(bottom_gid)) and not catalog.openings(bottom_gid).is_empty():
		# Squares: flag slots on the top corners of the column's top gate.
		var top_xf: Transform3D = Course.item_transform(top_item)
		for m: Variant in catalog.flag_mounts(top_gid):
			var world: Vector3 = top_xf * Game.vec3(m)
			var taken: bool = false
			for item: Dictionary in items:
				if int(item.get("on", -1)) == top and _on_corner(str(item.get("gate"))) \
						and Game.vec3(item.get("pos")).distance_to(world) < 0.2:
					taken = true
			if not taken:
				_slots.append({"kind": "flag", "item": top, "arg": Game.vec3(m), "pos": world + Vector3.UP * marker * 0.9,
						"node": _make_marker("flag", world + Vector3.UP * marker * 0.9, marker)})
		# Triangle on top: one more level.
		if (_module_for(top_gid) != "" or TOP_UPGRADE.has(top_gid)) and top_gid != "RGG":
			var above: Vector3 = top_xf * Vector3(0.0, catalog.aabb(top_gid).end.y + marker * 1.4, 0.0)
			_slots.append({"kind": "top", "item": top, "arg": 0, "pos": above, "node": _make_marker("top", above, marker * 1.2)})
		# Triangles at the sides: a gate beside it, unless one stands there already.
		var bottom_xf: Transform3D = Course.item_transform(bottom_item)
		var inv: Transform3D = bottom_xf.affine_inverse()
		var width: float = _side_spacing(bottom_gid)
		var openings: Array = catalog.openings(bottom_gid)
		var mid_y: float = Game.vec3(openings[0].get("center")).y
		for side: int in ([-1, 1] if not cube else []):
			var taken_side: bool = false
			for i: int in items.size():
				if i == bottom or int(items[i].get("on", -1)) >= 0:
					continue
				var local: Vector3 = inv * Game.vec3(items[i].get("pos"))
				if absf(local.x - float(side) * width) < width * 0.3 and absf(local.z) < 0.6:
					taken_side = true
			if taken_side:
				continue
			var at: Vector3 = bottom_xf * Vector3(float(side) * (width * 0.5 + marker * 1.6), mid_y, 0.0)
			_slots.append({"kind": "side", "item": bottom, "arg": side, "pos": at, "node": _make_marker("side", at, marker * 1.2, (bottom_xf.basis.x * float(side)).normalized())})
	# A plus in every opening of the piece that is not in the race order yet, and in every square of pipes round it.
	if not catalog.one_sided(gid):
		var flown: Array = _pass_frames()
		for o: int in _item_openings(selected).size():
			var fr: Dictionary = main.course.checkpoint_frame({"item": selected, "opening": o})
			if not fr.is_empty() and not _in_order(fr, flown):
				_slots.append({"kind": "open", "item": selected, "arg": o, "pos": fr["pos"], "node": _make_marker("open", fr["pos"], marker * 1.3)})
	if LATTICE_SNAP.has(gid):
		for face: Dictionary in _free_faces(selected):
			_slots.append({"kind": "face", "item": selected, "arg": face, "pos": face["pos"], "node": _make_marker("open", face["pos"], marker * 1.3)})
	_build_gizmo(bottom)


# Move tool: Blender-style arrows along the gate's own flat axes (red X = its side, green Y = its flight direction)
# and a white circle in the middle to move it freely; the gold ring round them turns it (yaw); building blocks
# also get a red ring that tips them over (pitch). Drawn the same size on screen however far away (GIZMO_PX).
func _build_gizmo(index: int, at: Vector3 = Vector3.ZERO, yaw_deg: float = 0.0, target: String = "item") -> void:
	var gid: String = ""
	var centre: Vector3 = at
	if target == "item":
		var item: Dictionary = _items()[index]
		gid = str(item.get("gate"))
		var xf: Transform3D = Course.item_transform(item)
		var box: AABB = main.catalog.aabb(gid)
		centre = xf * Vector3(box.get_center().x, 0.0, box.get_center().z)
		centre.y = Game.vec3(item.get("pos")).y + 0.05
		yaw_deg = float(item.get("yaw", 0.0))
	var yaw_basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	_gizmo_root = Node3D.new()
	_gizmo_root.position = centre
	_handles.add_child(_gizmo_root)
	var mats: Dictionary = {}
	# One gizmo moves and turns (owner 2026-12-21: "make it so the rotate and move gizmo both work when a flag or gate
	# is selected"): the arrows and the free circle inside, the turning ring round them (not for a line point).
	var rings: Array = [] if target == "point" else _build_rings(gid, yaw_basis, mats)
	var axes: Array = []
	var specs: Array = [["x", yaw_basis.x, AXIS_X], ["y", -yaw_basis.z, AXIS_Y]]
	if target == "point":
		specs.append(["z", Vector3.UP, AXIS_Z])     # a line point also goes up and down
	elif target == "item" and _can_lift(gid):
		# Owner 2026-12-26: "the variable height tower needs a Z axis Arrow for easy Height Adjustment".
		specs.append(["lift", Vector3.UP, AXIS_Z])
	for spec: Array in specs:
		var dir: Vector3 = spec[1]
		# The height arrow is longer, thicker and black-edged: it stands in the opening, in front of anything.
		var tall: bool = str(spec[0]) == "lift"
		var mat2: StandardMaterial3D = _marker_material(spec[2])
		_gizmo_root.add_child(_arrow_stick(dir, 0.16, 1.62 if tall else 1.1, 0.055 if tall else 0.035, 0.11 if tall else 0.075, 0.3 if tall else 0.22, mat2, tall))
		mats[spec[0]] = [mat2, spec[2]]
		axes.append({"key": spec[0], "dir": dir, "reach": 1.64 if tall else 1.12})
	var free: MeshInstance3D = MeshInstance3D.new()
	free.mesh = _annulus(0.15, 0.19, 40)
	var fmat: StandardMaterial3D = _marker_material(Color(1, 1, 1, 0.9))
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fmat.billboard_keep_scale = true
	free.material_override = fmat
	free.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gizmo_root.add_child(free)
	mats["free"] = [fmat, Color(1, 1, 1, 0.9)]
	_gizmo = {"item": index, "target": target, "centre": centre, "radius": 1.0, "axes": axes, "rings": rings, "mats": mats}
	_place_gizmo()


# An arrow along `dir` from `a` to `b` (a square shaft and a cone), with a black edge round it if wanted.
func _arrow_stick(dir: Vector3, a: float, b: float, thick: float, wide: float, head: float, mat: StandardMaterial3D, edge: bool) -> Node3D:
	var out: Node3D = Node3D.new()
	var ref_up: Vector3 = Vector3.UP if absf(dir.y) < 0.9 else Vector3.BACK
	var side_axis: Vector3 = dir.cross(ref_up).normalized()
	for grow: float in [thick * 0.42, 0.0] if edge else [0.0]:
		var m: StandardMaterial3D = mat
		if grow > 0.0:
			m = _marker_material(Color(0.02, 0.03, 0.06, 0.95))
			m.render_priority = 9
		var shaft: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(thick + grow * 2.0, thick + grow * 2.0, b - head - a + grow)
		shaft.mesh = bm
		shaft.transform = Transform3D(Basis.looking_at(dir, ref_up), dir * (a + b - head) * 0.5)
		var tip: MeshInstance3D = MeshInstance3D.new()
		var cone: CylinderMesh = CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = wide + grow * 1.6
		cone.height = head + grow * 3.4
		tip.mesh = cone
		tip.transform = Transform3D(Basis(side_axis, dir, side_axis.cross(dir)), dir * (b - head * 0.5 + grow * 0.7))
		for part: MeshInstance3D in [shaft, tip]:
			part.material_override = m
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			out.add_child(part)
	return out


# The turning ring (owner 2026-12-21: "use a better gizmo for rotation"): a broad band outside the move arrows, tick
# marks every 45 degrees like a protractor, and two big double arrowheads that say "drag me round". Building blocks
# also get the red ring that tips them over.
const RING_R: float = 1.5
const RING_W: float = 0.075


func _build_rings(gid: String, yaw_basis: Basis, mats: Dictionary) -> Array:
	var rings: Array = [{"key": "yaw", "u": Vector3.RIGHT, "v": Vector3.BACK, "axis": Vector3.UP, "color": RING_YAW}]
	if LATTICE_SNAP.has(gid):
		rings.append({"key": "pitch", "u": Vector3.UP, "v": yaw_basis.z, "axis": yaw_basis.x, "color": AXIS_X})
	for r: Dictionary in rings:
		var u: Vector3 = r["u"]
		var v: Vector3 = r["v"]
		var n: Vector3 = u.cross(v)
		var mat: StandardMaterial3D = _marker_material(r["color"])
		var band: MeshInstance3D = MeshInstance3D.new()
		band.mesh = _annulus(RING_R - RING_W, RING_R + RING_W, 120)
		band.material_override = mat
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		band.basis = Basis(u, v, n)
		_gizmo_root.add_child(band)
		# A faint fill inside the band so the ring reads as a dial, not a stray line.
		var fill: MeshInstance3D = MeshInstance3D.new()
		fill.mesh = _annulus(RING_R - RING_W * 3.2, RING_R - RING_W, 120)
		var fmat: StandardMaterial3D = _marker_material(Color(r["color"].r, r["color"].g, r["color"].b, 0.18))
		fill.material_override = fmat
		fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fill.basis = band.basis
		_gizmo_root.add_child(fill)
		mats[r["key"]] = [mat, r["color"]]
		for k: int in 8:
			var a: float = TAU * float(k) / 8.0
			var d: Vector3 = u * cos(a) + v * sin(a)
			var tick: MeshInstance3D = MeshInstance3D.new()
			var tb: BoxMesh = BoxMesh.new()
			tb.size = Vector3(0.03, 0.03, 0.2 if k % 2 == 0 else 0.12)
			tick.mesh = tb
			tick.material_override = mat
			tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tick.transform = Transform3D(Basis.looking_at(d, n), d * (RING_R - RING_W - float(tb.size.z) * 0.5))
			_gizmo_root.add_child(tick)
		# Double arrowheads riding on the band at two opposite points: it turns either way.
		for ang: float in [PI * 0.25, PI * 1.25]:
			var p: Vector3 = (u * cos(ang) + v * sin(ang)) * RING_R
			var tan: Vector3 = (-u * sin(ang) + v * cos(ang)).normalized()
			for sgn: float in [-1.0, 1.0]:
				var dir: Vector3 = tan * sgn
				var head: MeshInstance3D = MeshInstance3D.new()
				var cone: CylinderMesh = CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = 0.14
				cone.height = 0.3
				cone.radial_segments = 16
				head.mesh = cone
				head.material_override = mat
				head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var side: Vector3 = dir.cross(n).normalized()
				head.transform = Transform3D(Basis(side, dir, side.cross(dir)), p + dir * 0.26)
				_gizmo_root.add_child(head)
	return rings


# A flat ring in the XY plane (inner and outer radius), both sides drawn.
static func _annulus(inner: float, outer: float, segments: int) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	for k: int in segments + 1:
		var a: float = TAU * float(k) / float(segments)
		var d: Vector3 = Vector3(cos(a), sin(a), 0.0)
		verts.append(d * inner)
		verts.append(d * outer)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	return mesh


# Keeps the gizmo GIZMO_PX pixels across on screen, whatever the zoom.
func _place_gizmo() -> void:
	if _gizmo.is_empty() or _gizmo_root == null or not is_instance_valid(_gizmo_root):
		return
	var s: float = float(main.overview.world_per_pixel(_gizmo["centre"])) * GIZMO_PX
	_gizmo_root.scale = Vector3.ONE * s
	_gizmo["radius"] = s


func _set_gizmo_hover(key: String) -> void:
	if key == _gizmo_hover:
		return
	_gizmo_hover = key
	var mats: Dictionary = _gizmo.get("mats", {})
	for k: String in mats:
		var pair: Array = mats[k]
		(pair[0] as StandardMaterial3D).albedo_color = (pair[1] as Color).lightened(0.55) if k == key else (pair[1] as Color)


# Blender's magnet: move snapping (Shift + Tab) and turn snapping each on or off; Ctrl held while dragging does the
# opposite for that drag.
func _snap_active(turn: bool = false) -> bool:
	var on: bool = bool(main.tracks.prefs.get("turn_snap_on" if turn else "snap_on", true))
	if not _drag.is_empty() and Input.is_key_pressed(KEY_CTRL):
		on = not on
	return on


func toggle_snap(turn: bool = false) -> void:
	var key: String = "turn_snap_on" if turn else "snap_on"
	main.tracks.prefs[key] = not bool(main.tracks.prefs.get(key, true))
	main.tracks.save_prefs()
	_update_snap_button()
	_update_drag()
	_set_status(("Turn" if turn else "Move") + " snapping " + ("on" if bool(main.tracks.prefs[key]) else "off"))


func _move_label(i: int) -> String:
	var v: float = float(MOVE_STEPS[i])
	if v < 0.0:
		var cls: String = main.tracks.class_of(track)
		var feet: float = main.tracks.class_grid(cls, v == -2.0) / 0.3048
		return ("Grid " if v == -1.0 else "Fine ") + (str(int(round(feet))) if absf(feet - round(feet)) < 0.01 else "%.1f" % feet) + " ft"
	return "%d cm" % int(round(v * 100.0))


func _open_snap_menu(turn: bool) -> void:
	var pm: PopupMenu = _snap_popup
	pm.clear()
	if turn:
		pm.add_separator("Turn increment")
		for i: int in ROT_STEPS.size():
			pm.add_radio_check_item("%d°" % int(ROT_STEPS[i]), 100 + i)
			pm.set_item_checked(pm.item_count - 1, i == rot_snap)
	else:
		pm.add_separator("Move increment")
		for i: int in MOVE_STEPS.size():
			if float(MOVE_STEPS[i]) == 0.0:
				continue
			pm.add_radio_check_item(_move_label(i), i)
			pm.set_item_checked(pm.item_count - 1, i == move_snap)
	var r: Rect2 = (_turn_snap_button if turn else _snap_button).get_global_rect()
	pm.reset_size()
	pm.popup(Rect2i(Vector2i(r.position + Vector2(0, r.size.y + 4)), Vector2i(0, 0)))


func _on_snap_menu(id: int) -> void:
	if id >= 200:
		var steps: Array = _snap_popup.get_meta("cone_steps", [])
		if id - 200 < steps.size():
			_set_cone_spacing(float(steps[id - 200]))
		return
	if _grid_only():
		_set_status("A whoop track snaps to its grid and quarter turns only")
		return
	if id >= 100:
		rot_snap = clampi(id - 100, 0, ROT_STEPS.size() - 1)
		main.tracks.prefs["rot_snap"] = rot_snap
	else:
		move_snap = clampi(id, 0, MOVE_STEPS.size() - 1)
		main.tracks.prefs["move_snap"] = move_snap
	main.tracks.prefs["turn_snap_on" if id >= 100 else "snap_on"] = true
	main.tracks.save_prefs()
	_update_snap_button()
	_rebuild_grid()
	_update_drag()


func _nearer(a: Vector3, b: Vector3) -> bool:
	var eye: Vector3 = main.overview.camera.global_position
	return eye.distance_squared_to(a) < eye.distance_squared_to(b)


static func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> Array:
	var ab: Vector2 = b - a
	var t: float = 0.0 if ab.length_squared() < 1e-6 else clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return [p.distance_to(a + ab * t), t]


# The slot or gizmo part under the mouse pointer: { "kind": "slot", "index" } / { "kind": "axis", "axis" } /
# { "kind": "ring" }, or {}.
func _handle_at_pointer() -> Dictionary:
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: Dictionary = {}
	var best_d: float = HANDLE_PIXELS
	for i: int in _slots.size():
		var pos: Vector3 = _slots[i]["pos"]
		if overview.is_behind(pos):
			continue
		var d: float = mouse.distance_to(overview.unproject(pos))
		# Two over each other on screen (a cube's front and back): the one in front.
		var over: bool = not best.is_empty() and absf(d - best_d) < 5.0 and d < HANDLE_PIXELS
		if (_nearer(pos, _slots[int(best["index"])]["pos"]) if over else d < best_d):
			best_d = d
			best = {"kind": "slot", "index": i}
	if not best.is_empty() or _gizmo.is_empty():
		return best
	var centre: Vector3 = _gizmo["centre"]
	var radius: float = _gizmo["radius"]
	if overview.is_behind(centre):
		return {}
	var c2: Vector2 = overview.unproject(centre)
	# The very middle is the free move even where an arrow points at the camera and lies over it on screen.
	if mouse.distance_to(c2) < GIZMO_PX * 0.13:
		return {"kind": "free", "key": "free"}
	for axis: Dictionary in _gizmo["axes"]:
		var a3: Vector3 = centre + (axis["dir"] as Vector3) * radius * 0.15
		var b3: Vector3 = centre + (axis["dir"] as Vector3) * radius * float(axis.get("reach", 1.12))
		if overview.is_behind(a3) or overview.is_behind(b3):
			continue
		var r2: Array = _segment_distance(mouse, overview.unproject(a3), overview.unproject(b3))
		if float(r2[0]) < 10.0:
			return {"kind": "axis", "key": axis["key"], "axis": axis["dir"]}
	if mouse.distance_to(c2) < GIZMO_PX * 0.21:
		return {"kind": "free", "key": "free"}
	var best_ring: Dictionary = {}
	var ring_d: float = 10.0
	var view: Vector3 = (centre - main.overview.camera.global_position).normalized()
	for r: Dictionary in _gizmo.get("rings", []):
		if absf((r["axis"] as Vector3).dot(view)) < 0.3:
			continue          # seen nearly edge-on: a line across the piece, clicks there mean the piece
		var prev: Vector2 = Vector2.ZERO
		for k: int in 97:
			var ang: float = TAU * float(k) / 96.0
			var w: Vector3 = centre + ((r["u"] as Vector3) * cos(ang) + (r["v"] as Vector3) * sin(ang)) * radius * RING_R
			var sp: Vector2 = overview.unproject(w)
			if k > 0 and not overview.is_behind(w):
				var dd: float = float(_segment_distance(mouse, prev, sp)[0])
				if dd < ring_d:
					ring_d = dd
					best_ring = {"kind": "ring", "key": r["key"], "axis": r["axis"]}
			prev = sp
	return best_ring


func _use_handle(handle: Dictionary) -> void:
	var target: String = str(_gizmo.get("target", "item"))
	if target == "pad" and str(handle["kind"]) != "slot":
		_use_pad_handle(handle)
		return
	if target == "point" and str(handle["kind"]) != "slot":
		_use_point_handle(handle)
		return
	match str(handle["kind"]):
		"slot":
			var slot: Dictionary = _slots[int(handle["index"])]
			var keep: int = _column_bottom(selected)
			var made: int = -1
			if str(slot["kind"]) == "open":
				_add_opening(int(slot["item"]), int(slot["arg"]))
				return
			if str(slot["kind"]) == "face":
				_add_face(int(slot["item"]), slot["arg"])
				return
			if str(slot["kind"]) == "piece":
				# The new piece is the selected one: the next click goes on from there.
				_items().append((slot["arg"] as Dictionary).duplicate(true))
				selected = _items().size() - 1
				_after_edit(true)
				_set_status("%s added: click one of its arrows to go on" % str(main.catalog.info(str(slot["arg"]["gate"])).get("name", "Piece")))
				return
			match str(slot["kind"]):
				"flag":
					made = _add_flag(int(slot["item"]), slot["arg"])
				"top":
					made = _add_on_top(int(slot["item"]))
				"side":
					made = _add_beside(int(slot["item"]), int(slot["arg"]))
			if made < 0:
				return
			selected = keep
			_after_edit(true)
			_set_status({"flag": "Flag added on the corner", "top": "Gate added on top", "side": "Gate added beside it"}.get(str(slot["kind"]), ""))
		"axis":
			var index: int = int(_gizmo["item"])
			if str(handle.get("key")) == "lift":
				_begin_lift(index)
				return
			var start_pos: Vector3 = Game.vec3(_items()[index].get("pos"))
			_begin_move(index)
			_drag["axis"] = handle["axis"]
			_drag["lattice"] = LATTICE_SNAP.has(str(_items()[index].get("gate")))
			_drag["start_pos"] = start_pos
			# Along the arrow as it lies on screen: works from any view, top and side views included.
			_drag["start_mouse"] = main.overview.pointer()
			_drag["axis_px"] = main.overview.unproject(start_pos + (handle["axis"] as Vector3)) - main.overview.unproject(start_pos)
		"free":
			_begin_move(int(_gizmo["item"]))
		"ring":
			var index2: int = int(_gizmo["item"])
			var centre: Vector3 = _gizmo["centre"]
			_begin_move(index2)
			_drag["spin"] = true
			_drag["spin_axis"] = handle["axis"]
			if str(handle.get("key")) == "pitch":
				_drag["pitch_spin"] = true
			_drag["start_pitch"] = float(_items()[index2].get("pitch", 0.0))
			_drag["start_yaw"] = float(_items()[index2].get("yaw", 0.0))
			_drag["centre_px"] = main.overview.unproject(centre)
			_drag["last_angle"] = (main.overview.pointer() - (_drag["centre_px"] as Vector2)).angle()
			_drag["turned"] = 0.0
			_drag["start_pos"] = Game.vec3(_items()[index2].get("pos"))
			_drag["spin_centre"] = centre
			_drag["spin_from"] = _grab_dir(centre)


func _use_pad_handle(handle: Dictionary) -> void:
	var xf: Transform3D = main.course.spawn_transform()
	match str(handle["kind"]):
		"free":
			_begin_pad()
		"axis":
			_cancel_drag()
			_drag = {"mode": "pad_gizmo", "moved": true, "axis": handle["axis"], "start_pos": xf.origin, "start_mouse": main.overview.pointer(),
					"axis_px": main.overview.unproject(xf.origin + (handle["axis"] as Vector3)) - main.overview.unproject(xf.origin)}
		"ring":
			_cancel_drag()
			var c_px: Vector2 = main.overview.unproject(_gizmo["centre"])
			_drag = {"mode": "pad_gizmo", "moved": true, "spin": true, "spin_axis": Vector3.UP, "centre_px": c_px,
					"last_angle": (main.overview.pointer() - c_px).angle(), "turned": 0.0,
					"start_yaw": rad_to_deg(xf.basis.get_euler().y), "start_pos": xf.origin,
					"spin_centre": _gizmo["centre"], "spin_from": _grab_dir(_gizmo["centre"])}


func _update_pad_gizmo() -> void:
	var spawn: Dictionary = track.get("spawn", {})
	var start: Vector3 = _drag["start_pos"]
	if _drag.has("axis"):
		var axis: Vector3 = _drag["axis"]
		var axis_px: Vector2 = _drag["axis_px"]
		var moved: float = 0.0
		if axis_px.length_squared() > 4.0:
			moved = (main.overview.pointer() - (_drag["start_mouse"] as Vector2)).dot(axis_px) / axis_px.length_squared()
		var step: float = _move_step()
		if step > 0.0:
			moved = roundf(moved / step) * step
		var pos: Vector3 = main.course.clamp_to_zone(start + axis * moved)
		pos.y = main.course.ground_at(pos, start.y + 0.6) + 0.08 + main.course.scale_hint() * 0.04
		spawn["pos"] = Game.arr3(pos)
		_set_status("Moved %.2f m" % moved)
	else:
		var angle: float = (main.overview.pointer() - (_drag["centre_px"] as Vector2)).angle()
		_drag["turned"] = float(_drag["turned"]) + wrapf(angle - float(_drag["last_angle"]), -PI, PI)
		_drag["last_angle"] = angle
		var facing: float = 1.0 if Vector3.UP.dot(main.overview.camera.global_transform.basis.z) >= 0.0 else -1.0
		var turn: float = -rad_to_deg(float(_drag["turned"])) * facing
		var step2: float = _yaw_step() if _snap_active(true) else 1.0
		turn = roundf(turn / step2) * step2
		if not spawn.has("pos"):
			spawn["pos"] = Game.arr3(start)
		spawn["yaw"] = snappedf(wrapf(float(_drag["start_yaw"]) + turn, -180.0, 180.0), 0.01)
		_set_status("Turned %d°" % int(turn))
		_show_turn(turn)
	spawn["auto"] = false
	track["spawn"] = spawn
	main.course.refresh_route()
	_place_ring()
	if _gizmo_root != null and is_instance_valid(_gizmo_root):
		_gizmo_root.position = main.course.spawn_transform().origin + Vector3.UP * 0.05
		_gizmo["centre"] = _gizmo_root.position


func _use_point_handle(handle: Dictionary) -> void:
	var k: int = _line_sel
	if k < 0 or k >= _shape().size():
		return
	var at: Vector3 = Game.vec3((_shape()[k] as Dictionary).get("pos"))
	if str(handle["kind"]) == "axis":
		_line_drag = {"index": k, "start": at, "moved": true, "mouse": main.overview.pointer(), "axis": handle["axis"],
				"axis_px": main.overview.unproject(at + (handle["axis"] as Vector3)) - main.overview.unproject(at)}
	else:
		_line_drag = {"index": k, "start": at, "moved": true, "mouse": main.overview.pointer()}


# Where the mouse ray meets the level plane at height y.
func _plane_hit(y: float) -> Vector3:
	var ray: Array = main.overview.ray(main.overview.pointer())
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	if absf(d.y) < 1e-4:
		return o + d * 50.0
	var t: float = (y - o.y) / d.y
	if t < 0.0:
		t = 200.0
	return o + d * t


func _update_gizmo_drag() -> void:
	# A tower gate stands `lift` over its spot: the spot is what moves (_drop adds the lift again; turned in place a
	# tower climbed by its own height).
	var up: Vector3 = Vector3(0, float(_drag.get("lift", 0.0)), 0)
	var start: Vector3 = (_drag["start_pos"] as Vector3) - up
	var pos: Vector3 = start
	var yaw: float = float(_drag["yaw"])
	if _drag.has("axis"):
		var axis: Vector3 = _drag["axis"]
		var axis_px: Vector2 = _drag["axis_px"]
		var moved: float = 0.0
		if axis_px.length_squared() > 4.0:
			moved = (main.overview.pointer() - (_drag["start_mouse"] as Vector2)).dot(axis_px) / axis_px.length_squared()
		var step: float = _move_step()
		if step > 0.0 and bool(_drag.get("lattice", false)) and _grid_only():
			step *= 2.0                   # a lattice cell moves a whole cell at a time
		if step > 0.0:
			moved = roundf(moved / step) * step
		pos = start + axis * moved
		pos.y = main.course.ground_at(pos, start.y + 1.5)
		_set_status("Moved %.2f m" % moved)
	else:
		var angle: float = (main.overview.pointer() - (_drag["centre_px"] as Vector2)).angle()
		_drag["turned"] = float(_drag["turned"]) + wrapf(angle - float(_drag["last_angle"]), -PI, PI)
		_drag["last_angle"] = angle
		# Screen angles grow clockwise; with the ring's axis toward the camera, clockwise is a negative turn.
		var spin_axis: Vector3 = _drag.get("spin_axis", Vector3.UP)
		var facing: float = 1.0 if spin_axis.dot(main.overview.camera.global_transform.basis.z) >= 0.0 else -1.0
		var turn: float = -rad_to_deg(float(_drag["turned"])) * facing
		if bool(_drag.get("pitch_spin", false)):
			# Building blocks tip over in quarter turns: the frame only fits square.
			turn = roundf(turn / 90.0) * 90.0
			_drag["pitch"] = wrapf(float(_drag["start_pitch"]) + turn, -180.0, 180.0)
			_set_status("Tipped %d°" % int(turn))
		else:
			var step2: float = _yaw_step() if _snap_active(true) else 1.0
			turn = roundf(turn / step2) * step2
			yaw = wrapf(float(_drag["start_yaw"]) + turn, -180.0, 180.0)
			_set_status("Turned %d°" % int(turn))
			_show_turn(turn)
	var lo: Vector3 = main.tracks.map_min()
	var hi: Vector3 = main.tracks.map_max()
	var inside: bool = pos.x >= lo.x and pos.x <= hi.x and pos.z >= lo.z and pos.z <= hi.z
	_drag["pos"] = pos
	_drag["yaw"] = yaw
	_drag["valid"] = inside
	var dragged: Dictionary = _items()[int(_drag["item"])]
	var on_now: int = int(dragged.get("on", -1))
	# A flag or pole on a gate's corner dragged away by an arrow stands on its own (it kept the link and went back to
	# the gate's corner later, or stood metres from the gate it was marked as standing on).
	if on_now >= 0 and _on_corner(str(dragged.get("gate"))) and Vector2(pos.x - start.x, pos.z - start.z).length() > 0.01:
		on_now = -1
	_drag["on"] = on_now
	_ghost.visible = true
	_ghost.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(float(_drag.get("pitch", 0.0)))), pos + up)
	var color: Color = GHOST_OK if inside else GHOST_BAD
	if color != _ghost_color and not bool(_drag.get("solid", false)):
		_ghost_color = color
		main.catalog.tint_ghost(_ghost, color)


# While the ring is dragged: the sweep from where it was grabbed to where it is now, the old and new arms, and the
# angle in big numbers at the moving arm, so the turn reads at a glance.
var _turn_fx: Node3D


func _grab_dir(centre: Vector3) -> Vector3:
	var ray: Array = main.overview.ray(main.overview.pointer())
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	if absf(d.y) > 1e-4:
		var t: float = (centre.y - o.y) / d.y
		if t > 0.0:
			var flat: Vector3 = o + d * t - centre
			flat.y = 0.0
			if flat.length() > 1e-3:
				return flat.normalized()
	var fwd: Vector3 = -main.overview.camera.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length() > 1e-3 else Vector3.FORWARD


func _clear_turn() -> void:
	if _turn_fx != null and is_instance_valid(_turn_fx):
		_turn_fx.queue_free()
	_turn_fx = null


func _show_turn(turn_deg: float) -> void:
	if not _drag.has("spin_centre"):
		return
	_clear_turn()
	_turn_fx = Node3D.new()
	_turn_fx.name = "EditorTurnSweep"
	main.course.add_child(_turn_fx)
	var c: Vector3 = (_drag["spin_centre"] as Vector3) + Vector3.UP * 0.02
	var r: float = float(main.overview.world_per_pixel(c)) * GIZMO_PX * RING_R
	var from: Vector3 = _drag["spin_from"]
	var steps: int = maxi(2, int(absf(turn_deg) / 4.0) + 1)
	var verts: PackedVector3Array = PackedVector3Array()
	for k: int in steps:
		var a0: float = deg_to_rad(turn_deg) * float(k) / float(steps)
		var a1: float = deg_to_rad(turn_deg) * float(k + 1) / float(steps)
		verts.append(c)
		verts.append(c + from.rotated(Vector3.UP, a0) * r)
		verts.append(c + from.rotated(Vector3.UP, a1) * r)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh: ArrayMesh = ArrayMesh.new()
	if absf(turn_deg) > 0.01:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var fan: MeshInstance3D = MeshInstance3D.new()
	fan.mesh = mesh
	fan.material_override = _marker_material(Color(RING_YAW.r, RING_YAW.g, RING_YAW.b, 0.45))
	fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_turn_fx.add_child(fan)
	# The dial stays in view while it turns (the gizmo itself is hidden during a drag).
	var dial: MeshInstance3D = MeshInstance3D.new()
	dial.mesh = _annulus(r * (1.0 - RING_W / RING_R), r * (1.0 + RING_W / RING_R), 120)
	dial.material_override = _marker_material(RING_YAW)
	dial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dial.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), c)
	_turn_fx.add_child(dial)
	var now: Vector3 = from.rotated(Vector3.UP, deg_to_rad(turn_deg))
	var thick: float = r * 0.03
	for arm: Array in [[from, Color(1, 1, 1, 0.45)], [now, Color(1, 1, 1, 1)]]:
		var stick: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(thick, thick, r)
		stick.mesh = bm
		stick.material_override = _marker_material(arm[1])
		stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stick.transform = Transform3D(Basis.looking_at(arm[0], Vector3.UP), c + (arm[0] as Vector3) * r * 0.5)
		_turn_fx.add_child(stick)
	_turn_fx.add_child(_fx_label("%+d°" % int(turn_deg) if absf(turn_deg) >= 0.5 else "0°", c + now * r * 1.18))


# The big figures beside a drag: the angle turned, the height.
func _fx_label(text: String, at: Vector3) -> Label3D:
	var lab: Label3D = Label3D.new()
	lab.text = text
	lab.position = at
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.fixed_size = true
	lab.no_depth_test = true
	lab.shaded = false
	lab.pixel_size = NUM_PIXEL
	lab.font_size = 48
	lab.outline_size = 14
	lab.outline_modulate = Color(0, 0, 0)
	lab.render_priority = 12
	lab.outline_render_priority = 11
	return lab


func _update_hover() -> void:
	if (_slots.is_empty() and _gizmo.is_empty()) or _over_ui():
		if _hover_slot >= 0:
			_set_hover(-1)
		_set_gizmo_hover("")
		return
	var handle: Dictionary = _handle_at_pointer()
	_set_hover(int(handle["index"]) if not handle.is_empty() and str(handle["kind"]) == "slot" else -1)
	_set_gizmo_hover(str(handle.get("key", "")) if not handle.is_empty() and str(handle["kind"]) != "slot" else "")


func _set_hover(index: int) -> void:
	if index == _hover_slot:
		return
	if _hover_slot >= 0 and _hover_slot < _slots.size():
		(_slots[_hover_slot]["node"] as Node3D).scale = Vector3.ONE
	_hover_slot = index
	if index >= 0:
		(_slots[index]["node"] as Node3D).scale = Vector3.ONE * 1.4
		var what: Dictionary = _slots[index]
		match str(what["kind"]):
			"flag":
				_set_status("Click: a flag on this corner")
			"top":
				_set_status("Click: another one on top")
			"side":
				_set_status("Click: a gate beside it")
			"piece":
				_set_status("Click: another %s here" % str(main.catalog.info(str((what["arg"] as Dictionary).get("gate"))).get("name", "piece")))
			"face":
				_set_status("Click: this square becomes the next gate of the race")
			"open":
				_set_status("Click: it becomes the next gate of the race" if _item_openings(int(what["item"])).size() == 1 else "Click: %s becomes the next gate of the race" % _opening_name(int(what["item"]), int(what["arg"])).to_lower())


func set_tool(mode: String) -> void:
	tool_mode = mode
	for key: String in _tool_buttons:
		(_tool_buttons[key] as Button).set_pressed_no_signal(key == mode)
	_line_drag = {}
	_hint.text = HINT_LINE if mode == "line" else HINT_GATES
	if mode == "line":
		_cancel_drag()
		selected = NONE
	else:
		_line_sel = -1
		_line_gate = -1
	_refresh_selection()
	_refresh_line_marks()
	if mode == "line":
		_curve_ensure()


# ---------------------------------------------------------------------------------------------------- undo / redo

func _snapshot() -> Dictionary:
	return {
		"items": _items().duplicate(true), "route": _route().duplicate(true),
		"spawn": (track.get("spawn", {}) as Dictionary).duplicate(true),
		"preview": (track["preview"] as Dictionary).duplicate(true) if track.get("preview") is Dictionary else null,
		"line_shape": (track["line_shape"] as Array).duplicate(true) if track.get("line_shape") is Array else [],
		"line_curve": bool(track.get("line_curve", false)),
		"cone_spacing": track.get("cone_spacing"),
		# The place follows the pieces (a gate dropped in another place moves the track there) and Delete renumbers
		# the launch-run flags: both are put back with the rest.
		"zone": str(track.get("zone", "")),
		"run_up": (track["run_up"] as Array).duplicate(true) if track.get("run_up") is Array else null,
	}


func _push_history() -> void:
	var snap: Dictionary = _snapshot()
	# An edit that changed nothing (a drag dropped where it started, a fix that found nothing) is no step to undo.
	if _history_at >= 0 and _history_at < _history.size() and JSON.stringify(_history[_history_at]) == JSON.stringify(snap):
		_update_undo_buttons()
		return
	if _history_at < _history.size() - 1:
		_history.resize(_history_at + 1)
	_history.append(snap)
	if _history.size() > 200:
		_history.pop_front()
	_history_at = _history.size() - 1
	_update_undo_buttons()


func undo() -> void:
	if _history_at <= 0:
		return
	_history_at -= 1
	_restore(_history[_history_at])
	_set_status("Undone")


func redo() -> void:
	if _history_at >= _history.size() - 1:
		return
	_history_at += 1
	_restore(_history[_history_at])
	_set_status("Redone")


func _restore(state: Dictionary) -> void:
	_cancel_drag()
	# Undo / redo win over a plan still running for the old route.
	_plan_rev += 1
	_plan_wait = -1.0
	_plan_stop()
	# The course shows this same track dictionary: replace its contents, not the dictionary.
	track["items"] = (state["items"] as Array).duplicate(true)
	track["route"] = (state["route"] as Array).duplicate(true)
	track["spawn"] = (state["spawn"] as Dictionary).duplicate(true)
	if state.get("preview") is Dictionary:
		track["preview"] = (state["preview"] as Dictionary).duplicate(true)
	else:
		track.erase("preview")
	track["line_shape"] = (state.get("line_shape", []) as Array).duplicate(true)
	if bool(state.get("line_curve", false)):
		track["line_curve"] = true
	else:
		track.erase("line_curve")
	var spacing_before: Variant = track.get("cone_spacing")
	if state.get("cone_spacing") != null:
		track["cone_spacing"] = state["cone_spacing"]
	else:
		track.erase("cone_spacing")
	if spacing_before != track.get("cone_spacing"):
		main.course.refresh_cones()
		_update_cone_button()
	if state.get("run_up") is Array:
		track["run_up"] = (state["run_up"] as Array).duplicate(true)
	elif state.has("run_up"):
		track.erase("run_up")
	var zone_was: String = str(state.get("zone", ""))
	if zone_was != "" and zone_was != _zone():
		track["zone"] = zone_was
		_update_snap_button()
		_rebuild_grid()
	_line_drag = {}
	if _line_sel >= (track["line_shape"] as Array).size():
		_line_sel = -1
	if _line_gate >= _route().size():
		_line_gate = -1
	if selected >= _items().size():
		selected = NONE
	main.course.rebuild()
	dirty = true
	_refresh_selection()
	_refresh_line_marks()
	_update_undo_buttons()


func _update_undo_buttons() -> void:
	if _undo_button != null:
		_undo_button.disabled = _history_at <= 0
		_redo_button.disabled = _history_at >= _history.size() - 1


# ---------------------------------------------------------------------------------------------------- turn marks

# "Order 3 of 20": a gate's or flag's place in the race order. The same words for both, and the Racing page counts
# them apart ("14 gates · 6 flags"), so the numbers never disagree (owner's UX review 2026-12-17).
func _order_text(slot: int) -> String:
	return "Order %d of %d" % [slot + 1, _route().size()]


# Earlier / later in the race order, as two arrow icons.
func _order_buttons(line: HBoxContainer, slot: int, side: float = 36.0) -> void:
	var earlier: Button = UI.icon_button("up", "Earlier in the race order", side, 20)
	earlier.disabled = slot == 0
	earlier.pressed.connect(_shift_route.bind(slot, -1))
	line.add_child(earlier)
	var later: Button = UI.icon_button("down", "Later in the race order", side, 20)
	later.disabled = slot == _route().size() - 1
	later.pressed.connect(_shift_route.bind(slot, 1))
	line.add_child(later)


# Flags, poles and cones have no opening: in the race order they are turns, gone round on their left or right
# (the pilots' rule "pass the flag on its left"). Not timed; the racing line goes round them that side.
func _mark_panel(slots: Array) -> void:
	var kind: String = main.catalog.kind(str(_items()[selected].get("gate")))
	if not (kind in ["flag", "pole", "pylon", "cone"]):
		_sel_box.add_child(UI.label("Prop: not part of the race order", &"HintLabel", 14))
		return
	if slots.is_empty():
		var hint: Label = UI.label("Not in the race order. Add it as a turn: the auto line picks the side and the move, or keep it on a side yourself.", &"HintLabel", 14)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(hint)
		var add_auto: Button = UI.button("Add as a turn", true, Vector2(0, 36))
		add_auto.pressed.connect(func() -> void:
			_route().append({"item": selected, "mark": "left", "auto": AUTO_FLAG.duplicate()})
			_after_edit(false))
		_sel_box.add_child(add_auto)
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		for side: String in ["left", "right"]:
			var b: Button = UI.button("Keep it on the %s" % side, false, Vector2(0, 36))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(func() -> void:
				_route().append({"item": selected, "mark": side, "auto": ["move"]})
				_after_edit(false))
			line.add_child(b)
		_sel_box.add_child(line)
		if not _item_openings(selected).is_empty():
			var as_gate: Button = UI.button("Pass it like a gate", false, Vector2(0, 36))
			as_gate.tooltip_text = "Through the opening beside the cloth, towards its face, without going round it (F flips the way)"
			as_gate.pressed.connect(_add_pass)
			_sel_box.add_child(as_gate)
		return
	for slot: int in slots:
		var entry: Dictionary = _route()[slot]
		var line2: HBoxContainer = HBoxContainer.new()
		line2.add_theme_constant_override("separation", 6)
		var title: Label = UI.label("%s  ·  on its %s" % [_order_text(slot), str(entry.get("mark", "left"))], &"", 16)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line2.add_child(title)
		_order_buttons(line2, slot)
		_sel_box.add_child(line2)
		_pass_moves(slot)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	var swap: Button = UI.icon_text_button("swap_side", "Other side", false, Vector2(0, 38))
	swap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	swap.tooltip_text = "Go round the flag on its other side (F)"
	swap.pressed.connect(flip_selected)
	actions.add_child(swap)
	var out: Button = UI.icon_button("remove_circle", "Take the flag out of the race order (it stays on the map)", 38)
	out.pressed.connect(_remove_pass)
	actions.add_child(out)
	_sel_box.add_child(actions)
	var turned: Array = _flag_turn_slots().filter(func(sl: Variant) -> bool: return slots.has(sl))
	if not turned.is_empty():
		var conv: Button = UI.icon_text_button("swap_side", "Pass it like a gate instead", false, Vector2(0, 36))
		conv.tooltip_text = "Through the opening beside the cloth, towards its face, without going round it; the flag turns on its pole so the opening is on the side the line passes it now"
		conv.pressed.connect(func() -> void: _flags_to_gates(turned))
		_sel_box.add_child(conv)


# ---------------------------------------------------------------------------------------------------- line moves
# Each pass's line choices (owner 2026-12-17: "for advanced setting i should be able to set the entry and exit type
# and the move + direction"). Every choice is Auto (the auto line decides) or the track maker's own:
#   gate   Direction  as placed / reversed     Entry  straight / split-S     Exit  straight / power loop
#   flag   Side       left / right             Move   180 / 360
const MOVE_ROWS_GATE: Array = [
	["dir", "Direction", [["front", "As placed", "Fly through it the way it was placed"], ["back", "Reversed", "Fly through it the other way"]]],
	["entry", "Entry", [["straight", "Straight", "Straight in"], ["split_s", "Split-S", "Over the top the other way, a half loop down behind it, then through it"]]],
	["exit", "Exit", [["straight", "Straight", "Straight out"], ["loop", "Power loop", "Through it, then a half loop up and back over the top of it"]]],
]
const MOVE_ROWS_FLAG: Array = [
	["side", "Side", [["left", "Left", "Keep the flag on your left"], ["right", "Right", "Keep the flag on your right"]]],
	["move", "Move", [["180", "180", "Round it and back (the shortest way round)"], ["360", "360", "All the way round it (a full circle)"]]],
]
var _moves_open: bool = false


static func _drop_auto(entry: Dictionary, field: String) -> void:
	if entry.get("auto") is Array:
		(entry["auto"] as Array).erase(field)
		if (entry["auto"] as Array).is_empty():
			entry.erase("auto")


static func _move_value(entry: Dictionary, field: String) -> String:
	match field:
		"dir":
			return "back" if bool(entry.get("flip", false)) else "front"
		"entry":
			return "split_s" if bool(entry.get("split_s", false)) else "straight"
		"exit":
			return "loop" if bool(entry.get("loop_over", false)) else "straight"
		"side":
			return "right" if str(entry.get("mark", "left")) == "right" else "left"
		"move":
			return "360" if bool(entry.get("orbit", false)) else "180"
	return ""


static func _set_move_value(entry: Dictionary, field: String, value: String) -> void:
	match field:
		"dir":
			entry["flip"] = value == "back"
		"entry":
			if value == "split_s":
				entry["split_s"] = true
			else:
				entry.erase("split_s")
		"exit":
			if value == "loop":
				entry["loop_over"] = true
			else:
				entry.erase("loop_over")
		"side":
			entry["mark"] = value
		"move":
			if value == "360":
				entry["orbit"] = true
			else:
				entry.erase("orbit")


# One line under a pass: what the racing line does there (auto choices marked), and its advanced settings.
func _pass_moves(slot: int) -> void:
	var entry: Dictionary = _route()[slot]
	var rows: Array = MOVE_ROWS_FLAG if entry.has("mark") else MOVE_ROWS_GATE
	var auto: Array = entry.get("auto", []) if entry.get("auto") is Array else []
	var parts: Array = []
	for row: Array in rows:
		var value: String = _move_value(entry, str(row[0]))
		for opt: Array in row[2]:
			if str(opt[0]) == value:
				parts.append(str(opt[1]).to_lower() + (" (auto)" if str(row[0]) in auto else ""))
	var summary: Label = UI.label("Line: " + "  ·  ".join(parts), &"HintLabel", 14)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_box.add_child(summary)
	if not _moves_open:
		var more: Button = UI.button("Advanced: " + ", ".join(rows.map(func(r: Array) -> String: return str(r[1]).to_lower())), false, Vector2(0, 32))
		more.tooltip_text = "Set this pass's moves yourself instead of leaving them to the auto line"
		more.pressed.connect(func() -> void:
			_moves_open = true
			_refresh_selection())
		_sel_box.add_child(more)
		return
	for row: Array in rows:
		var field: String = str(row[0])
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 4)
		var name_l: Label = UI.label(str(row[1]), &"", 14)
		name_l.custom_minimum_size = Vector2(76, 0)
		line.add_child(name_l)
		var is_auto: bool = field in auto
		var value: String = _move_value(entry, field)
		var choices: Array = [["auto", "Auto", "Let the auto line choose (it is %s now)" % value.replace("_", "-")]] + (row[2] as Array)
		for opt: Array in choices:
			var on: bool = (str(opt[0]) == "auto" and is_auto) or (not is_auto and str(opt[0]) == value)
			var b: Button = UI.button(str(opt[1]), on, Vector2(0, 30))
			b.tooltip_text = str(opt[2])
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(_choose_move.bind(slot, field, str(opt[0])))
			line.add_child(b)
		_sel_box.add_child(line)
	var less: Button = UI.button("Hide advanced", false, Vector2(0, 28))
	less.pressed.connect(func() -> void:
		_moves_open = false
		_refresh_selection())
	_sel_box.add_child(less)


func _choose_move(slot: int, field: String, value: String) -> void:
	if slot >= _route().size():
		return
	var entry: Dictionary = _route()[slot]
	if value == "auto":
		if not (entry.get("auto") is Array):
			entry["auto"] = []
		if not (field in entry["auto"]):
			(entry["auto"] as Array).append(field)
		_set_status("%s: auto" % field.capitalize())
	else:
		_drop_auto(entry, field)
		_set_move_value(entry, field, value)
		_set_status("%s: %s" % [field.capitalize(), value.replace("_", "-")])
	if main.course.curve_on():
		# The drawn line takes the new move on the stretches either side of this pass.
		_curve_fit_around([slot])
	_after_edit(false)


# ---------------------------------------------------------------------------------------------------- auto line
# Runs after every race-order edit when any pass has auto choices: on a worker thread (a 200 m lap takes ~20 s of
# trial lines), restarted by the next edit, applied only if nothing changed meanwhile. Undo / redo do not start it.
var _plan: RefCounted = null
var _plan_thread: Thread = null
var _plan_cancel: bool = false
var _plan_rev: int = 0
var _plan_for_rev: int = -1
var _plan_wait: float = -1.0
var _plan_shown: float = 0.0
var _applying_plan: bool = false


# Passes the auto line has already settled (route keys). While the line is drawn (curve on) the planner only decides
# passes that are new since then: the rest, and the curves drawn through them, stay as they are (owner 2026-12-18:
# "only edits the curve coming to it from the last gate ... adding in a new gate in between the order messes
# everything").
var _plan_known: Dictionary = {}


func _route_keys() -> Dictionary:
	var out: Dictionary = {}
	for e: Variant in _route():
		out[_plan_key(e)] = true
	return out


func _plan_may_change(e: Variant) -> bool:
	if not (e is Dictionary) or not ((e as Dictionary).get("auto") is Array) or ((e as Dictionary)["auto"] as Array).is_empty():
		return false
	return not main.course.curve_on() or not _plan_known.has(_plan_key(e))


# A pass as the planner knows it: which piece and opening (or flag), not the way it is flown - flipping a pass on
# a drawn line is the track maker's choice, the planner leaves it (and its moves) alone, so flipping back gives the
# line back as it was.
func _plan_key(e: Variant) -> String:
	if not (e is Dictionary):
		return ""
	var index: int = int((e as Dictionary).get("item", -1))
	if index < 0 or index >= _items().size():
		return ""
	var p: Vector3 = Game.vec3((_items()[index] as Dictionary).get("pos")).snapped(Vector3.ONE * 0.01)
	return "%s|%s|%s" % [str((_items()[index] as Dictionary).get("gate")), str(p), "m" if (e as Dictionary).has("mark") else str(int((e as Dictionary).get("opening", 0)))]


func _route_has_auto() -> bool:
	for e: Variant in _route():
		if _plan_may_change(e):
			return true
	return false


func _plan_soon() -> void:
	if _applying_plan:
		return
	_plan_rev += 1
	_plan_stop()
	if _route_has_auto():
		_plan_wait = 0.8


func _plan_stop() -> void:
	if _plan_thread != null:
		_plan_cancel = true
		_plan_thread.wait_to_finish()
		_plan_thread = null
	_plan = null


func _exit_tree() -> void:
	_plan_stop()


func _plan_tick(delta: float) -> void:
	if _plan_wait > 0.0:
		_plan_wait -= delta
		if _plan_wait <= 0.0:
			_plan_start()
	if _plan != null and _plan_thread != null:
		_plan_shown -= delta
		if _plan_shown <= 0.0:
			_plan_shown = 0.3
			_set_status("Auto line: finding the best line ... %d %%" % int(100.0 * float(_plan.call("progress"))))


func _plan_start() -> void:
	_plan_stop()
	var ctx: Dictionary = main.course.line_context()
	var cps: int = 0
	for nd: Variant in ctx["nodes"]:
		if str((nd as Dictionary).get("type")) == "cp":
			cps += 1
	if cps < 2:
		return
	_plan = AutoLine.new()
	_plan_for_rev = _plan_rev
	_plan_cancel = false
	_plan_thread = Thread.new()
	_plan_thread.start(_plan_work.bind(_plan, ctx))


func _plan_work(p: RefCounted, ctx: Dictionary) -> void:
	p.call("setup", ctx)
	while not bool(p.call("step")):
		if _plan_cancel:
			p.call("free_guide")
			return
	_plan_done.call_deferred(p)


func _plan_done(p: RefCounted) -> void:
	if _plan_thread != null:
		_plan_thread.wait_to_finish()
		_plan_thread = null
	if p != _plan or _plan_rev != _plan_for_rev or not visible:
		return
	_plan = null
	var best: Dictionary = p.get("best")
	var route: Array = _route()
	var changed: bool = false
	var changed_slots: Array = []
	for k: Variant in best:
		var slot: int = int(k)
		if slot >= route.size() or not (route[slot] is Dictionary):
			continue
		var e: Dictionary = route[slot]
		if not _plan_may_change(e):
			continue
		var auto: Array = e.get("auto", []) if e.get("auto") is Array else []
		var ch: Dictionary = best[k]
		var before: String = JSON.stringify(e)
		if e.has("mark"):
			if "side" in auto:
				e["mark"] = str(ch["mark"])
			if "move" in auto:
				_set_move_value(e, "move", "360" if bool(ch["orbit"]) else "180")
		else:
			if "dir" in auto:
				e["flip"] = bool(ch["flip"])
			if "entry" in auto:
				_set_move_value(e, "entry", "split_s" if bool(ch["split_s"]) else "straight")
			if "exit" in auto:
				_set_move_value(e, "exit", "loop" if bool(ch["loop_over"]) else "straight")
		if JSON.stringify(e) != before:
			changed = true
			changed_slots.append(slot)
	# Free-standing flags turn so their cloth points to the side the line passes (the flag opening beside the cloth).
	var turned: bool = false
	var yaws: Dictionary = p.get("flag_yaws")
	for item: Variant in yaws:
		var i: int = int(item)
		if i < 0 or i >= _items().size() or int(_items()[i].get("on", -1)) >= 0:
			continue
		var auto_here: bool = false
		for e2: Variant in route:
			if e2 is Dictionary and int((e2 as Dictionary).get("item", -1)) == i and _plan_may_change(e2):
				auto_here = true
		var want_yaw: float = _logical_yaw(i, float(yaws[item]))
		if auto_here and absf(wrapf(float(_items()[i].get("yaw", 0.0)) - want_yaw, -180.0, 180.0)) > 1.0:
			_items()[i]["yaw"] = want_yaw
			turned = true
	if not changed and not turned:
		_plan_known.merge(_route_keys())
		_set_status("Auto line: this is already the best line")
		return
	_applying_plan = true
	if main.course.curve_on() and not changed_slots.is_empty():
		_curve_fit_around(changed_slots)
	if turned:
		main.course.rebuild()
	else:
		main.course.refresh_route()
	_mark_dirty()
	_refresh_selection()
	_refresh_line_marks()
	_push_history()
	_plan_known.merge(_route_keys())
	_applying_plan = false
	_set_status("Auto line: best line set (%d trial lines)" % int(p.get("evals")))


# ---------------------------------------------------------------------------------------------------- selection

func _place_ring() -> void:
	_place_multi_rings()
	if selected == PAD:
		var spawn: Transform3D = main.course.spawn_transform()
		_ring.visible = true
		_ring.position = Vector3(spawn.origin.x, main.course.ground_at(spawn.origin, spawn.origin.y + 0.5) + 0.03, spawn.origin.z)
		_ring.scale = Vector3.ONE * main.course.scale_hint() * 0.5
		return
	if selected < 0 or selected >= _items().size():
		_ring.visible = false
		return
	var item: Dictionary = _items()[selected]
	var bounds: AABB = main.catalog.aabb(str(item.get("gate")))
	var radius: float = maxf(Vector2(bounds.size.x, bounds.size.z).length() * 0.5, main.course.scale_hint() * 0.3) + 0.1
	var xf: Transform3D = Course.item_transform(item)
	var centre: Vector3 = xf * Vector3(bounds.get_center().x, 0.0, bounds.get_center().z)
	_ring.visible = true
	_ring.position = centre + Vector3(0, 0.03, 0)
	_ring.scale = Vector3(radius, radius, radius)


func _place_multi_rings() -> void:
	for r: Variant in _multi_rings:
		if is_instance_valid(r):
			(r as Node).queue_free()
	_multi_rings.clear()
	if selected < 0 or tool_mode == "line":
		_multi.clear()
		return
	var sel: Array = _selection()
	for k: int in range(1, sel.size()):
		var item: Dictionary = _items()[int(sel[k])]
		var bounds: AABB = main.catalog.aabb(str(item.get("gate")))
		var radius: float = maxf(Vector2(bounds.size.x, bounds.size.z).length() * 0.5, main.course.scale_hint() * 0.3) + 0.1
		var centre: Vector3 = Course.item_transform(item) * Vector3(bounds.get_center().x, 0.0, bounds.get_center().z)
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.mesh = _ring.mesh
		var mat: StandardMaterial3D = (_ring.material_override as StandardMaterial3D).duplicate()
		mat.albedo_color = Color(1.0, 0.55, 0.15, 0.85)        # Blender: the others darker orange, the active one bright
		ring.material_override = mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = centre + Vector3(0, 0.03, 0)
		ring.scale = Vector3.ONE * radius
		main.course.add_child(ring)
		_multi_rings.append(ring)


func _refresh_selection() -> void:
	if _count_label != null:
		_count_label.text = "Obstacles: %d" % main.tracks.obstacle_count(track)
	_place_ring()
	_refresh_handles()
	UI.clear(_sel_box)
	if tool_mode == "line":
		_line_panel()
		return
	if selected == PAD:
		_sel_box.add_child(UI.label("Start pad", &"", 19))
		_sel_box.add_child(UI.label("Where the drone starts. Drag it; turn it with the buttons, Q / E or the mouse wheel while dragging.", &"HintLabel", 14))
		(_sel_box.get_child(_sel_box.get_child_count() - 1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Turn buttons (owner 2026-12-17: "make the start position rotatable"), the heading shown between them.
		var turn_row: HBoxContainer = HBoxContainer.new()
		turn_row.add_theme_constant_override("separation", 6)
		var pad_step: float = _yaw_step()
		var heading: float = wrapf(float((track.get("spawn", {}) as Dictionary).get("yaw", rad_to_deg(main.course.spawn_transform().basis.get_euler().y))), 0.0, 360.0)
		for spec: Array in [["turn_left", "Turn left %s° (Q)" % String.num(pad_step, 0), pad_step], ["turn_right", "Turn right %s° (E)" % String.num(pad_step, 0), -pad_step]]:
			var turn_b: Button = UI.icon_button(str(spec[0]), str(spec[1]), 40)
			turn_b.pressed.connect(rotate_selected.bind(float(spec[2])))
			turn_row.add_child(turn_b)
			if str(spec[0]) == "turn_left":
				var h_label: Label = UI.label("%d°" % roundi(heading), &"", 16)
				h_label.custom_minimum_size = Vector2(56, 0)
				h_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				turn_row.add_child(h_label)
		var back: Button = UI.button("Turn round", false, Vector2(0, 40))
		back.tooltip_text = "Face the other way (180°)"
		back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		back.pressed.connect(rotate_selected.bind(180.0))
		turn_row.add_child(back)
		_sel_box.add_child(turn_row)
		var auto: Button = UI.button("Put it in front of gate 1", false, Vector2(0, 38))
		auto.pressed.connect(func() -> void:
			main.course.auto_spawn()
			_after_edit(false)
			if main.has_method("pad_changed"):
				main.call("pad_changed"))
		_sel_box.add_child(auto)
		return
	if selected < 0 or selected >= _items().size():
		_home_panel()
		return
	var item: Dictionary = _items()[selected]
	var gate_id: String = str(item.get("gate"))
	var info: Dictionary = main.catalog.info(gate_id)
	_sel_box.add_child(UI.label(str(info.get("name", gate_id)), &"", 19))
	var size_line: Label = UI.label(str(info.get("size_line", "")), &"HintLabel", 14)
	size_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_box.add_child(size_line)
	if _multi.is_empty():
		_transform_panel(selected)
	_picker.selection_rows(_sel_box, _selection())
	if _can_lift(gate_id):
		_lift_panel(selected)
	var slots: Array = _route_slots(selected)
	var openings: int = _item_openings(selected).size()
	var fixed: bool = false
	for slot: int in slots:
		if _route()[slot].get("plane") is Dictionary:
			fixed = true
	if LATTICE_SNAP.has(gate_id) and not LATTICE.has(gate_id):
		_frame_panel()
	elif fixed and not LATTICE.has(gate_id):
		var note: Label = UI.label("%d gates of the race are squares of this structure, outlined on the map (numbers %d to %d of %d). They move and turn with it; change their order in the race order list." % [slots.size(), int(slots[0]) + 1, int(slots[slots.size() - 1]) + 1, _route().size()], &"HintLabel", 14)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(note)
	elif openings == 0 or slots.any(func(sl: Variant) -> bool: return (_route()[int(sl)] as Dictionary).has("mark")) \
			or (slots.is_empty() and main.catalog.one_sided(gate_id)):
		_mark_panel(slots)
	elif openings > 1:
		_openings_panel(slots)
	elif slots.is_empty():
		_sel_box.add_child(UI.label("Not in the race order", &"HintLabel", 14))
		var add: Button = UI.button("Add to the race order", false, Vector2(0, 38))
		add.pressed.connect(_add_pass)
		_sel_box.add_child(add)
	else:
		for slot: int in slots:
			var line: HBoxContainer = HBoxContainer.new()
			line.add_theme_constant_override("separation", 6)
			var title: Label = UI.label(_order_text(slot), &"", 16)
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(title)
			var fly: Button = UI.icon_button("play", "Fly from here: saves, then flies the race from a few metres before this gate to the finish, over and over (R starts again)", 36, 20)
			fly.pressed.connect(fly_from.bind(slot))
			line.add_child(fly)
			_order_buttons(line, slot)
			_sel_box.add_child(line)
			_pass_moves(slot)
		# Race-order actions as one row of icons; each says what it does on hover.
		var actions: HBoxContainer = HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		_sel_box.add_child(actions)
		var flip: Button = UI.caption(UI.icon_button("flip", "Flip direction: fly through it the other way (F)", 40), "Flip")
		flip.pressed.connect(flip_selected)
		actions.add_child(flip)
		var first: Button = UI.caption(UI.icon_button("start_flag", "Make it gate 1: the start and finish gate", 40), "Start")
		first.disabled = int(slots[0]) == 0
		first.pressed.connect(_make_first.bind(int(slots[0])))
		actions.add_child(first)
		var again: Button = UI.caption(UI.icon_button("repeat_add", "Fly it again later: adds another pass through this gate at the end of the race order", 40), "Fly again")
		again.pressed.connect(_add_pass)
		actions.add_child(again)
		var less: Button = UI.caption(UI.icon_button("remove_circle", "Remove a pass: takes this gate's last pass out of the race order (the gate stays on the map)", 40), "Take out")
		less.pressed.connect(_remove_pass)
		actions.add_child(less)

		if main.catalog.one_sided(gate_id):
			var round_b: Button = UI.icon_text_button("swap_side", "Go round it instead", false, Vector2(0, 36))
			round_b.tooltip_text = "A turn round the flag on the side its opening is now, instead of passing it like a gate"
			round_b.pressed.connect(func() -> void: _flags_to_turns(slots))
			_sel_box.add_child(round_b)
	# Object actions: turn, copy, delete.
	var tools: HBoxContainer = HBoxContainer.new()
	tools.add_theme_constant_override("separation", 6)
	var step: float = _yaw_step()
	for spec: Array in [["turn_left", "Turn left %s° (Q)" % String.num(step, 0), step, "Turn left"], ["turn_right", "Turn right %s° (E)" % String.num(step, 0), -step, "Turn right"]]:
		var turn: Button = UI.caption(UI.icon_button(str(spec[0]), str(spec[1]), 40), str(spec[3]))
		turn.pressed.connect(rotate_selected.bind(float(spec[2])))
		tools.add_child(turn)
	var copy: Button = UI.caption(UI.icon_button("duplicate", "Duplicate (Shift + D)", 40), "Duplicate")
	copy.tooltip_text = "Duplicate (Shift + D). Ctrl + D: the copy joins the race order"
	copy.pressed.connect(duplicate_selected.bind(false))
	tools.add_child(copy)
	var remove: Button = UI.caption(UI.icon_button("delete", "Delete (Del)", 40), "Delete")
	remove.tooltip_text = "Delete (Del). Shift + click (Shift + Del): the whole stack and group"
	remove.pressed.connect(func() -> void:
		if Input.is_key_pressed(KEY_SHIFT):
			delete_stack()
		else:
			delete_selected())
	tools.add_child(remove)
	_sel_box.add_child(tools)
	_group_panel()


# ---------------------------------------------------------------------------------------------------- openings
# Owner 2026-12-25: "the 3 stack mck and cubes are treated as one gate i wanna add the other gates to the race order
# too". Every way through a piece has a name, a button in the panel and a plus in the 3D view, and goes into the race
# order on its own.

# What each opening is called, by where it is now: "Bottom" / "Middle" / "Top" of a stack, "Left" / "Right" side by side,
# "North side" ... for a cube (as its RaceGOW cousins), "Open top" for a square flown from above or below.
static func opening_names(ops: Array, xf: Transform3D) -> Array:
	var levels: Array = []
	var upright: Array = ops.map(func(op: Dictionary) -> bool: return absf(Game.vec3(op.get("normal"), Vector3.FORWARD).y) < 0.7)
	for o: int in ops.size():
		var y: float = Game.vec3((ops[o] as Dictionary).get("center")).y
		if upright[o] and not levels.any(func(h: float) -> bool: return absf(h - y) < 0.4 * float((ops[o]["size"] as Array)[1])):
			levels.append(y)
	levels.sort()
	var level_of: Array = []
	for o: int in ops.size():
		var y: float = Game.vec3((ops[o] as Dictionary).get("center")).y
		var at: int = -1
		for k: int in levels.size():
			if upright[o] and (at < 0 or absf(levels[k] - y) < absf(levels[at] - y)):
				at = k
		level_of.append(at)
	var out: Array = []
	var flat: Array = range(ops.size()).filter(func(k: int) -> bool: return not upright[k])
	for o: int in ops.size():
		if not upright[o]:
			# (A cell of pipes is open above and below.)
			var y0: float = Game.vec3((ops[o] as Dictionary).get("center")).y
			var low: bool = flat.any(func(k: int) -> bool: return Game.vec3((ops[k] as Dictionary).get("center")).y > y0 + 0.1)
			out.append("Open top" if flat.size() == 1 else ("Bottom" if low else "Top"))
			continue
		var words: Array = []
		if levels.size() > 1:
			words.append((["Bottom", "Top"] if levels.size() == 2 else ["Bottom", "Middle", "Top"])[level_of[o]] if levels.size() < 4 else "Level %d" % (int(level_of[o]) + 1))
		var n: Vector3 = Game.vec3((ops[o] as Dictionary).get("normal"), Vector3.FORWARD)
		var row: Array = range(ops.size()).filter(func(k: int) -> bool: return level_of[k] == level_of[o])
		if row.any(func(k: int) -> bool: return Game.vec3((ops[k] as Dictionary).get("normal"), Vector3.FORWARD).dot(n) < 0.9):
			var w: Vector3 = xf.basis * n
			words.append(["North", "East", "South", "West"][posmod(roundi((atan2(w.x, -w.z) + 0.02) / (PI * 0.5)), 4)] + " side")
		elif row.size() > 1:
			var x: float = Game.vec3((ops[o] as Dictionary).get("center")).x
			var left: int = row.filter(func(k: int) -> bool: return Game.vec3((ops[k] as Dictionary).get("center")).x < x - 0.05).size()
			words.append((["Left", "Right"] if row.size() == 2 else ["Left", "Middle", "Right"])[left] if row.size() < 4 else "Column %d" % (left + 1))
		out.append(" · ".join(words) if not words.is_empty() else "Opening %d" % (o + 1))
	return out


func _opening_name(index: int, o: int) -> String:
	var ops: Array = _item_openings(index)
	if o < 0 or o >= ops.size():
		return "?"
	return opening_names(ops, Course.item_transform(_items()[index]))[o]


# The race order numbers of one opening, first to last.
func _opening_slots(index: int, o: int) -> Array:
	return _route_slots(index).filter(func(sl: Variant) -> bool:
		var e: Dictionary = _route()[int(sl)]
		return not e.has("mark") and not e.has("plane") and int(e.get("opening", 0)) == o)


func _add_opening(index: int, o: int) -> void:
	_route().append({"item": index, "opening": o, "flip": false, "auto": AUTO_GATE.duplicate()})
	var at: int = _route().size()
	_after_edit(false)
	_set_status("Race order %d: %s" % [at, _opening_name(index, o)])


# The button of an opening: in the race order it takes it out again, else it goes in as the next gate.
func _toggle_opening(o: int) -> void:
	var slots: Array = _opening_slots(selected, o)
	if slots.is_empty():
		_add_opening(selected, o)
		return
	_route().remove_at(int(slots[slots.size() - 1]))
	_after_edit(false)
	_set_status("%s taken out of the race order" % _opening_name(selected, o))


func _openings_panel(slots: Array) -> void:
	var ops: Array = _item_openings(selected)
	var names: Array = opening_names(ops, Course.item_transform(_items()[selected]))
	_sel_box.add_child(_wrap_hint("%d ways through it. Click one here, or its plus on the map: it becomes the next gate of the race." % ops.size()))
	# One row per level (top first), one button per opening of that level.
	var rows: Dictionary = {}
	for o: int in ops.size():
		var parts: PackedStringArray = str(names[o]).split(" · ")
		var level: String = parts[0] if parts.size() > 1 else ("" if str(names[o]).ends_with("side") or str(names[o]) in ["Left", "Right"] else str(names[o]))
		var y: float = Game.vec3((ops[o] as Dictionary).get("center")).y
		if not rows.has(level):
			rows[level] = {"y": y, "ops": []}
		(rows[level]["ops"] as Array).append(o)
	var order: Array = rows.keys()
	order.sort_custom(func(a: String, b: String) -> bool: return float(rows[a]["y"]) > float(rows[b]["y"]))
	for level: String in order:
		var line2: HBoxContainer = HBoxContainer.new()
		line2.add_theme_constant_override("separation", 4)
		var these: Array = rows[level]["ops"]
		if level != "" and these.size() > 1:
			var cap: Label = UI.label(level, &"", 14)
			cap.custom_minimum_size = Vector2(54, 0)
			line2.add_child(cap)
		these.sort_custom(func(a: int, b: int) -> bool: return _side_rank(names[a]) < _side_rank(names[b]))
		for o: int in these:
			var nums: Array = _opening_slots(selected, o).map(func(sl: Variant) -> String: return str(int(sl) + 1))
			var short: String = level if these.size() == 1 and level != "" else str(names[o]).get_slice(" · ", str(names[o]).get_slice_count(" · ") - 1).trim_suffix(" side")
			var pick: Button = UI.button(short + ("" if nums.is_empty() else "  %s" % "·".join(nums)), not nums.is_empty(), Vector2(0, 34))
			pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pick.clip_text = true
			pick.add_theme_font_size_override("font_size", 14)
			pick.tooltip_text = "%s: %s" % [names[o], "click to add it to the race order" if nums.is_empty() else "in the race order (%s), click to take it out" % ", ".join(nums)]
			pick.pressed.connect(_toggle_opening.bind(o))
			pick.mouse_entered.connect(_show_opening.bind(o, true))
			pick.mouse_exited.connect(_show_opening.bind(o, false))
			line2.add_child(pick)
		_sel_box.add_child(line2)
	for slot: int in slots:
		_pass_row(slot, names[clampi(int((_route()[slot] as Dictionary).get("opening", 0)), 0, ops.size() - 1)])
	_more_moves(slots)


# One pass of a piece that has several: its number and name, and its buttons.
func _pass_row(slot: int, title: String) -> void:
	_sel_box.add_child(UI.label("%d  ·  %s" % [slot + 1, title], &"", 16))
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	for spec: Array in [["play", "Fly from here: saves, then flies the race from a few metres before this gate to the finish, over and over (R starts again)", fly_from.bind(slot)],
			["flip", "Flip direction: fly through it the other way", _flip_slot.bind(slot)],
			["repeat_add", "Fly it again later: adds another pass through this opening at the end of the race order", _pass_again.bind(slot)],
			["start_flag", "Make it gate 1: the start and finish gate", _make_first.bind(slot)]]:
		var b: Button = UI.icon_button(str(spec[0]), str(spec[1]), 34, 19)
		b.pressed.connect(spec[2])
		b.disabled = str(spec[0]) == "start_flag" and slot == 0
		line.add_child(b)
	_order_buttons(line, slot, 34)
	var drop: Button = UI.icon_button("remove_circle", "Take this pass out of the race order (the piece stays on the map)", 34, 19)
	drop.pressed.connect(func() -> void:
		_route().remove_at(slot)
		_after_edit(false))
	line.add_child(drop)
	_sel_box.add_child(line)
	if _moves_open:
		_pass_moves(slot)


func _more_moves(slots: Array) -> void:
	if slots.is_empty() or _moves_open:
		return
	var more: Button = UI.button("Advanced: direction, entry, exit", false, Vector2(0, 32))
	more.tooltip_text = "Set the moves yourself instead of leaving them to the auto line"
	more.pressed.connect(func() -> void:
		_moves_open = true
		_refresh_selection())
	_sel_box.add_child(more)


# Another pass through the same opening, at the end of the race order.
func _pass_again(slot: int) -> void:
	var was: Dictionary = _route()[slot]
	var entry: Dictionary = {"item": int(was["item"]), "opening": int(was.get("opening", 0)), "flip": false, "auto": AUTO_GATE.duplicate()}
	if was.get("plane") is Dictionary:
		entry["plane"] = (was["plane"] as Dictionary).duplicate(true)
	_route().append(entry)
	_after_edit(false)
	_set_status("Race order %d: through it again" % _route().size())


static func _side_rank(title: String) -> int:
	for k: int in 6:
		if title.contains(["North", "East", "South", "West", "Left", "Right"][k]):
			return k
	return 6


# The opening a button of the panel stands for, outlined on the map while the pointer is on the button.
func _show_opening(o: int, on: bool) -> void:
	_mark_frame(main.course.checkpoint_frame({"item": selected, "opening": o}) if on and selected >= 0 else {})


func _mark_frame(f: Dictionary) -> void:
	if _open_mark != null and is_instance_valid(_open_mark):
		_open_mark.queue_free()
	_open_mark = null
	if f.is_empty() or _handles == null:
		return
	_open_mark = Node3D.new()
	_open_mark.transform = f["xf"]
	var half: Vector2 = (f["size"] as Vector2) * 0.5
	var t: float = clampf(minf(half.x, half.y) * 0.07, 0.015, 0.06)
	var mat: StandardMaterial3D = _marker_material(RING_COLOR)
	for bar: Array in [[Vector3(0, half.y, 0), Vector3(half.x * 2.0 + t, t, t)], [Vector3(0, -half.y, 0), Vector3(half.x * 2.0 + t, t, t)],
			[Vector3(half.x, 0, 0), Vector3(t, half.y * 2.0, t)], [Vector3(-half.x, 0, 0), Vector3(t, half.y * 2.0, t)]]:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = bar[1]
		mi.mesh = bm
		mi.position = bar[0]
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_open_mark.add_child(mi)
	_handles.add_child(_open_mark)


var _open_mark: Node3D = null


# ---------------------------------------------------------------------------------------------------- frames of pipes
# Owner 2026-12-26: "there are no indicators for click and extending the gates + the race line and gate order is hard to
# understand. do it like the gates and flags same for the MCK keep consistency across". RaceGOW pipes are gates by the
# squares they make: every square of the frame with pipes on three sides or more is one, whichever pieces the pipes came
# from. It has a plus while it is not in the race order; a number, an outline and an arrow once it is; a dot in the Line
# tool; and it moves in the order like any gate. Every piece of a frame has an arrow wherever the next one can go.

const FACE_SIZE: float = 0.5796                # a 24 in square, inside its pipes (as the shipped RaceGOW tracks have it)
var _faces_at: int = -1
var _faces: Array = []


static func _cell_find(table: Dictionary, p: Vector3) -> int:
	for dx: float in [-0.02, 0.02]:
		for dy: float in [-0.02, 0.02]:
			for dz: float in [-0.02, 0.02]:
				var k: Vector3i = Vector3i(((p + Vector3(dx, dy, dz)) / 0.2).floor())
				if table.has(k):
					return int(table[k])
	return -1


# Every square the pipes on the map make: {"pos", "n" (its normal), "up", "items" (the pieces its pipes belong to)}.
# Squares that are a piece's own opening (a RaceGOW gate, a cell) are left out: that opening stands for them.
func _frame_faces() -> Array:
	if _faces_at == main.course.stamp:
		return _faces
	_faces_at = main.course.stamp
	_faces = []
	var pipes: Array = (_block_world([])["edges"] as Dictionary).values()
	if pipes.is_empty():
		return _faces
	var items: Array = _items()
	var cells: Dictionary = {}
	var ends: Dictionary = {}
	var count: int = 0
	for e: Array in pipes:
		var pair: Array = []
		for k: int in 2:
			var id: int = _cell_find(cells, e[k])
			if id < 0:
				id = count
				count += 1
				cells[Vector3i(((e[k] as Vector3) / 0.2).floor())] = id
			pair.append(id)
		ends[Vector2i(mini(pair[0], pair[1]), maxi(pair[0], pair[1]))] = int(e[2])
	var own: Array = []
	for i: int in items.size():
		if LATTICE_SNAP.has(str((items[i] as Dictionary).get("gate"))):
			for o: int in _item_openings(i).size():
				own.append(main.course.checkpoint_frame({"item": i, "opening": o}))
	var seen: Dictionary = {}
	for e: Array in pipes:
		var a: Vector3 = e[0]
		var b: Vector3 = e[1]
		var d: Vector3 = (b - a).normalized()
		var basis: Basis = Course.item_transform(items[int(e[2])]).basis
		for ax: Vector3 in [basis.x, basis.y, basis.z]:
			if absf(ax.dot(d)) > 0.5:
				continue
			for s: float in [1.0, -1.0]:
				var step: Vector3 = ax * s * a.distance_to(b)
				var ids: Array = [_cell_find(cells, a), _cell_find(cells, b), _cell_find(cells, b + step), _cell_find(cells, a + step)]
				if ids.has(-1):
					continue
				var by: Array = []
				for k: int in 4:
					var side: Vector2i = Vector2i(mini(ids[k], ids[(k + 1) % 4]), maxi(ids[k], ids[(k + 1) % 4]))
					if ends.has(side):
						by.append(ends[side])
				if by.size() < 3:
					continue
				ids.sort()
				if seen.has(ids):
					continue
				seen[ids] = true
				var n: Vector3 = d.cross(ax).normalized()
				var face: Dictionary = {"pos": (a + b + step) * 0.5, "n": n, "up": Vector3.UP if absf(n.y) < 0.7 else ax, "items": by}
				if not _in_order({"pos": face["pos"], "dir": n}, own):
					_faces.append(face)
	return _faces


# The openings of the race order, as they stand (disconnected ones too: they keep their number).
func _pass_frames() -> Array:
	var out: Array = []
	for e: Variant in _route():
		if e is Dictionary and not (e as Dictionary).has("mark"):
			var f: Dictionary = main.course.checkpoint_frame(e)
			if not f.is_empty():
				out.append(f)
	return out


# Is this opening one of these (or does it lie in one of them)? Two cubes side by side share a wall: one opening.
static func _in_order(f: Dictionary, frames: Array) -> bool:
	for g: Dictionary in frames:
		if g.is_empty() or absf((g["dir"] as Vector3).dot(f["dir"])) < 0.9:
			continue
		var d: Vector3 = (f["pos"] as Vector3) - (g["pos"] as Vector3)
		var size: Vector2 = g["size"]
		if absf(d.dot(g["dir"])) < 0.08 and d.length() < minf(size.x, size.y) * 0.55:
			return true
	return false


# The squares that are not in the race order; index >= 0: only the ones that piece is a side of.
func _free_faces(index: int = -1) -> Array:
	var flown: Array = _pass_frames()
	return _frame_faces().filter(func(face: Dictionary) -> bool:
		return (index < 0 or (face["items"] as Array).has(index)) and not _in_order({"pos": face["pos"], "dir": face["n"]}, flown))


# A square as a route entry's own plane, in the frame of the piece that holds it.
func _face_plane(at: Vector3, n: Vector3, up: Vector3, size: Array, owner_index: int) -> Dictionary:
	var item: Dictionary = _items()[owner_index]
	var inv: Transform3D = Course.item_transform(item).affine_inverse()
	var c: Vector3 = inv * at
	var nl: Vector3 = inv.basis * n
	var ul: Vector3 = inv.basis * up
	if bool(item.get("mirror", false)):
		c.x = -c.x
		nl.x = -nl.x
		ul.x = -ul.x
	return {"center": Game.arr3(c), "normal": Game.arr3(nl), "up": Game.arr3(ul), "size": size, "shape": "rect"}


func _add_face(index: int, face: Dictionary) -> void:
	_route().append({"item": index, "opening": 0, "flip": false, "auto": AUTO_GATE.duplicate(),
			"plane": _face_plane(face["pos"], face["n"], face["up"], [FACE_SIZE, FACE_SIZE], index)})
	var at: int = _route().size()
	_after_edit(false)
	_set_status("Race order %d: the square at %s" % [at, _plane_name(_route()[at - 1])])


# "level 2, flown north": where a square of pipes is and which way the race goes through it.
func _plane_name(entry: Dictionary) -> String:
	var f: Dictionary = main.course.checkpoint_frame(entry)
	if f.is_empty():
		return "?"
	var p: Vector3 = f["pos"]
	# (The level its lower edge is on: a square of two levels counts by the first.)
	var foot: float = p.y - main.course.ground_at(p, p.y) - (absf((f["xf"] as Transform3D).basis.y.y) * (f["size"] as Vector2).y * 0.5)
	var level: int = 1 + maxi(0, roundi(foot / 0.6096))
	var d: Vector3 = f["dir"]
	if absf(d.y) > 0.7:
		return "on level %d, flown %s" % [maxi(1, level - 1), "up" if d.y > 0.0 else "down"]
	return "level %d, flown %s" % [level, _compass(d).to_lower()]


static func _compass(d: Vector3) -> String:
	return ["North", "East", "South", "West"][posmod(roundi((atan2(d.x, -d.z) + 0.02) / (PI * 0.5)), 4)]


# Is this piece one of the sides of an opening?
func _borders(index: int, f: Dictionary) -> bool:
	var xf: Transform3D = Course.item_transform(_items()[index])
	var inv: Transform3D = (f["xf"] as Transform3D).affine_inverse()
	var half: Vector2 = (f["size"] as Vector2) * 0.5
	for sg: Array in _block_segs(str((_items()[index] as Dictionary).get("gate"))):
		var m: Vector3 = inv * (xf * (((sg[0] as Vector3) + (sg[1] as Vector3)) * 0.5))
		if absf(m.z) < 0.06 and absf(m.x) < half.x + 0.06 and absf(m.y) < half.y + 0.06 and (absf(m.x) > half.x - 0.06 or absf(m.y) > half.y - 0.06):
			return true
	return false


# A pass through a square of pipes is kept with one of the square's own pipes (the shipped tracks keep them all with one
# pole: deleting that one took the whole race with it, and moving it moved every gate). doomed: pieces about to be
# deleted, which can not keep any. The step before in the undo history is told the same, so the racing line's points
# still know their gates.
func _home_planes(doomed: Array) -> void:
	var items: Array = _items()
	var before: Array = (_history[_history_at] as Dictionary).get("route", []) if _history_at >= 0 and _history_at < _history.size() else []
	var route: Array = _route()
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		var at: int = int(e.get("item", -1))
		if not (e.get("plane") is Dictionary) or at < 0 or at >= items.size() or not LATTICE_SNAP.has(str((items[at] as Dictionary).get("gate"))):
			continue
		var f: Dictionary = main.course.checkpoint_frame(e)
		if f.is_empty():
			continue
		# The pipes round it; one the race flies free of any pipe (a turn in the air) goes with the nearest piece.
		var round_it: Array = []
		var near: int = -1
		var near_d: float = INF
		for i: int in items.size():
			if not LATTICE_SNAP.has(str((items[i] as Dictionary).get("gate"))):
				continue
			if _borders(i, f):
				round_it.append(i)
			var d: float = _frame_middle(i).distance_to(f["pos"])
			if not doomed.has(i) and d < near_d:
				near_d = d
				near = i
		if round_it.has(at) and not doomed.has(at):
			continue
		var to: int = near if round_it.is_empty() else -1
		for i: int in round_it:
			if not doomed.has(i):
				to = i
				break
		if to < 0 or to == at:
			continue
		var way: Vector3 = f["dir"]
		var plane: Dictionary = _face_plane(f["pos"], -way if bool(e.get("flip", false)) else way, (f["xf"] as Transform3D).basis.y, [(f["size"] as Vector2).x, (f["size"] as Vector2).y], to)
		plane["shape"] = str((e["plane"] as Dictionary).get("shape", "rect"))
		if before.size() == route.size() and int((before[slot] as Dictionary).get("item", -1)) == at:
			before[slot]["item"] = to
			before[slot]["plane"] = plane.duplicate(true)
		e["item"] = to
		e["plane"] = plane


# Does this pass go through the opening (or round the flag) a dot stands for?
func _passes_dot(e: Dictionary, dot: Dictionary) -> bool:
	if bool(dot.get("mark", false)) != e.has("mark"):
		return false
	if e.get("plane") is Dictionary or dot.get("plane") is Dictionary:
		if not (e.get("plane") is Dictionary and dot.get("plane") is Dictionary):
			return false
		var f: Dictionary = main.course.checkpoint_frame(e)
		return not f.is_empty() and (f["pos"] as Vector3).distance_to(dot["pos"]) < 0.06 and absf((f["dir"] as Vector3).dot(dot["dir"])) > 0.9
	if int(e.get("item", -1)) != int(dot.get("item", NONE)):
		return false
	return e.has("mark") or int(e.get("opening", 0)) == int(dot.get("opening", 0))


# The Line tool's dots of the squares: the ones in the race order, and the ones that could be.
func _frame_dots() -> Array:
	var out: Array = []
	for e: Variant in _route():
		if not (e is Dictionary) or not ((e as Dictionary).get("plane") is Dictionary):
			continue
		var f: Dictionary = main.course.checkpoint_frame(e)
		if f.is_empty():
			continue
		var on: bool = not Course.is_off(e)
		var twice: bool = false
		for d: Dictionary in out:
			if (d["pos"] as Vector3).distance_to(f["pos"]) < 0.06:
				d["routed"] = bool(d["routed"]) or on
				twice = true
		if not twice:
			out.append({"item": int(e["item"]), "opening": 0, "plane": e["plane"], "pos": f["pos"], "centre": f["pos"], "dir": f["dir"], "routed": on})
	for face: Dictionary in _free_faces():
		var by: int = int((face["items"] as Array)[0])
		out.append({"item": by, "opening": 0, "plane": _face_plane(face["pos"], face["n"], face["up"], [FACE_SIZE, FACE_SIZE], by),
				"pos": face["pos"], "centre": face["pos"], "dir": face["n"], "routed": false})
	return out


# Cubes that share a wall have an opening each there: one dot for both, the one that is flown.
func _one_dot_each(dots: Array) -> Array:
	var walls: Array = []
	var out: Array = []
	for d: Dictionary in dots:
		if bool(d.get("mark", false)) or not CUBES.has(str((_items()[int(d["item"])] as Dictionary).get("gate"))):
			out.append(d)
			continue
		var same: int = -1
		for k: int in walls.size():
			var w: Vector3 = walls[k]["pos"]
			if absf(w.x - (d["pos"] as Vector3).x) < 0.08 and w.distance_to(d["pos"]) < 0.08:
				same = k
				break
		if same < 0:
			walls.append(d)
		elif bool(d["routed"]) and not bool(walls[same]["routed"]):
			walls[same] = d
	out.append_array(walls)
	return out


# Where the next piece can go: an arrow on every side of a cube, at both ends of a pole and round a RaceGOW gate.
func _cube_markers(index: int, marker: float) -> void:
	var items: Array = _items()
	var item: Dictionary = items[index]
	var gid: String = str(item.get("gate"))
	var xf: Transform3D = Course.item_transform(item)
	var width: float = _side_spacing(gid)
	var lo: Vector3 = main.tracks.map_min()
	var hi: Vector3 = main.tracks.map_max()
	var put: Callable = func(piece: Dictionary, at: Vector3, dir: Vector3) -> void:
		var p: Vector3 = Game.vec3(piece["pos"])
		if p.x < lo.x or p.x > hi.x or p.z < lo.z or p.z > hi.z:
			return
		_slots.append({"kind": "piece", "item": index, "arg": piece, "pos": at, "node": _make_marker("side", at, marker * 1.2, dir)})
	if gid == "RGV":
		var kit: Dictionary = (main.catalog.lattice.get("kits", {}) as Dictionary).get("rg", {})
		var pipes: Dictionary = _block_world([])["edges"]
		var sg: Array = _block_segs(gid)[0]
		var ends: Array = [xf * (sg[0] as Vector3), xf * (sg[1] as Vector3)]
		var along: Vector3 = ((ends[1] as Vector3) - (ends[0] as Vector3)).normalized()
		for k: int in 2:
			var from: Vector3 = ends[k]
			for ax: Vector3 in [xf.basis.x.normalized(), xf.basis.y.normalized(), xf.basis.z.normalized()]:
				for s: float in [1.0, -1.0]:
					var dir: Vector3 = ax * s
					if dir.dot(along) * (1.0 if k == 0 else -1.0) > 0.5:
						continue                    # (back along the pole itself)
					var to: Vector3 = from + dir * width
					if to.y < main.course.ground_at(to, maxf(to.y, from.y) + 0.3) + float(kit.get("z0", 0.0138)) - 0.01 or _pipe_there(pipes, from, to):
						continue
					var spot: Dictionary = _pole_spot(from, dir, float(item.get("yaw", 0.0)))
					if not spot.is_empty():
						put.call(spot, from + dir * width * 0.42, dir)
		return
	var ops: Array = _item_openings(index)
	var mid_y: float = Game.vec3((ops[0] as Dictionary).get("center")).y if not ops.is_empty() else main.catalog.aabb(gid).get_center().y
	# (A RaceGOW gate is the front of its cell: it goes on beside itself and on top.)
	var gate_z: float = -width * 0.5 if gid == "RGG" else 0.0
	var ways: Array = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0)] if gid == "RGG" \
			else [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	for way: Vector3 in ways:
		var at2: Vector3 = xf * (way * width)
		var there: bool = false
		for i: int in items.size():
			var other: String = str((items[i] as Dictionary).get("gate"))
			if i != index and (other == gid or (CUBES.has(other) and not (other in ["RGV", "RGG"]) and gid != "RGG")) \
					and Game.vec3(items[i].get("pos")).distance_to(at2) < width * 0.3:
				there = true
		if there:
			continue
		var next: Dictionary = {"gate": str(STACK_BASE.get(gid, gid)), "pos": Game.arr3(at2), "yaw": float(item.get("yaw", 0.0)), "on": -1, "beside": index}
		if float(item.get("pitch", 0.0)) != 0.0:
			next["pitch"] = float(item["pitch"])
		put.call(next, xf * (Vector3(0.0, mid_y, gate_z) + way * (width * 0.5 + marker * 1.6)), (xf.basis * way).normalized())


static func _pipe_there(pipes: Dictionary, a: Vector3, b: Vector3) -> bool:
	var m: Vector3 = (a + b) * 0.5
	for e: Array in pipes.values():
		if (((e[0] as Vector3) + (e[1] as Vector3)) * 0.5).distance_to(m) < 0.03:
			return true
	return false


# A pole that starts at this node of the frame and runs one step along dir.
func _pole_spot(from: Vector3, dir: Vector3, yaw: float) -> Dictionary:
	var sg: Array = _block_segs("RGV")[0]
	for pitch: float in BLOCK_PITCHES:
		for turn: float in BLOCK_YAWS:
			var b: Basis = Basis(Vector3.UP, deg_to_rad(yaw + turn)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
			if (b * ((sg[1] as Vector3) - (sg[0] as Vector3))).normalized().dot(dir) > 0.99:
				var out: Dictionary = {"gate": "RGV", "pos": Game.arr3(from - b * (sg[0] as Vector3)), "yaw": snappedf(wrapf(yaw + turn, -180.0, 180.0), 0.01), "on": -1}
				if pitch != 0.0:
					out["pitch"] = pitch
				return out
	return {}


# The middle of a piece's pipes.
func _frame_middle(index: int) -> Vector3:
	var mid: Vector3 = Vector3.ZERO
	var segs: Array = _block_segs(str((_items()[index] as Dictionary).get("gate")))
	for sg: Array in segs:
		mid += Course.item_transform(_items()[index]) * (((sg[0] as Vector3) + (sg[1] as Vector3)) * 0.5) / float(segs.size())
	return mid


# The panel of a RaceGOW pole or gate: the squares of pipes it is a side of, as buttons, and its passes.
func _frame_panel() -> void:
	var mid: Vector3 = _frame_middle(selected)
	var side: Callable = func(at: Vector3) -> String:
		var d: Vector3 = at - mid
		if d.length() < 0.1:
			return "This gate"
		if absf(d.y) > maxf(absf(d.x), absf(d.z)):
			return "Above" if d.y > 0.0 else "Below"
		return _compass(d)
	var passes: Array = []
	for slot: int in _route().size():
		var e: Dictionary = _route()[slot]
		var f: Dictionary = main.course.checkpoint_frame(e) if not e.has("mark") else {}
		if not f.is_empty() and (int(e.get("item", -1)) == selected or (e.has("plane") and _borders(selected, f))):
			passes.append([slot, side.call(f["pos"])])
	var picks: Array = []
	var flown: Array = _pass_frames()
	for o: int in _item_openings(selected).size():
		var fr: Dictionary = main.course.checkpoint_frame({"item": selected, "opening": o})
		if not _in_order(fr, flown):
			picks.append([side.call(fr["pos"]), _add_opening.bind(selected, o), fr])
	for face: Dictionary in _free_faces(selected):
		var up: Vector3 = face["up"]
		var n: Vector3 = face["n"]
		picks.append([side.call(face["pos"]), _add_face.bind(selected, face), {"xf": Transform3D(Basis(up.cross(n), up, n), face["pos"]), "size": Vector2(FACE_SIZE, FACE_SIZE)}])
	var hint: String = "A pipe of a RaceGOW frame. Click an arrow on the map: the next pipe goes there. A square with pipes on three sides or more is a gate."
	if not picks.is_empty():
		hint = "Click a square here, or its plus on the map: it becomes the next gate of the race. The arrows add the next piece."
	elif not passes.is_empty():
		hint = "The arrows on the map add the next piece."
	_sel_box.add_child(_wrap_hint(hint))
	if not picks.is_empty():
		var grid: GridContainer = GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		_sel_box.add_child(grid)
		picks.sort_custom(func(a: Array, b: Array) -> bool: return _side_rank(a[0]) < _side_rank(b[0]))
		for p: Array in picks:
			var where: String = str(p[0])
			var b: Button = UI.button(where, false, Vector2(0, 34))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_font_size_override("font_size", 14)
			b.tooltip_text = "Add it to the race order" if where == "This gate" else "The square of pipes %s: add it to the race order" % (where.to_lower() + " it" if where in ["Above", "Below"] else "to its " + where.to_lower())
			b.pressed.connect(p[1])
			b.mouse_entered.connect(_mark_frame.bind(p[2]))
			b.mouse_exited.connect(_mark_frame.bind({}))
			grid.add_child(b)
	for row: Array in passes:
		_pass_row(int(row[0]), "%s, %s" % [row[1], _plane_name(_route()[int(row[0])])])
	_more_moves(passes)


# An opening of the race that has no cloth or frame of its own to tell it by (one of several in a piece, a square of
# pipes) is outlined like a flag's, and lightly filled, so the order can be read off the map.
func _needs_outline(entry: Dictionary) -> bool:
	var index: int = int(entry.get("item", -1))
	return entry.get("plane") is Dictionary or _item_openings(index).size() > 1 or CUBES.has(str((_items()[index] as Dictionary).get("gate")))


func _outline_pass(xf: Transform3D, half: Vector2, col: Color, r: float, fill: bool) -> void:
	var c: Array = [xf * Vector3(-half.x, -half.y, 0), xf * Vector3(half.x, -half.y, 0), xf * Vector3(half.x, half.y, 0), xf * Vector3(-half.x, half.y, 0)]
	for tone: Color in [col, Color(col, 0.12)]:
		if not _outline_mats.has(tone.to_html()):
			var om: StandardMaterial3D = _marker_material(tone)
			om.no_depth_test = false
			om.render_priority = 0
			_outline_mats[tone.to_html()] = om
	for k: int in 4:
		var stick: MeshInstance3D = _line_stick(c[k], c[(k + 1) % 4], r, col)
		stick.material_override = _outline_mats[col.to_html()]
		_arrow_root.add_child(stick)
	if fill:
		var pane: MeshInstance3D = MeshInstance3D.new()
		var quad: QuadMesh = QuadMesh.new()
		quad.size = half * 2.0
		pane.mesh = quad
		pane.transform = xf
		pane.material_override = _outline_mats[Color(col, 0.12).to_html()]
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arrow_root.add_child(pane)


# ---------------------------------------------------------------------------------------------------- tower gates
# Owner 2026-12-17: "for normal gates there is a height button that turns it into a tower gate of variable height max
# height is 3 gates and min is just the normal gate". The height is how far the gate stands above its ground spot
# (item "lift"); at 0 it is the normal gate again. The stand is drawn by course.gd, only when the tower is not
# stacked on another gate.

func _normal_of(gid: String) -> String:
	for normal: String in TOWER_OF:
		if str(TOWER_OF[normal]) == gid:
			return normal
	return ""


func _can_lift(gid: String) -> bool:
	if not main.catalog.gates.has(TOWER_BASE):
		return false
	if TOWER_OF.has(gid):
		return main.catalog.gates.has(str(TOWER_OF[gid]))
	return _normal_of(gid) != ""


# Items standing on this one (on-chains only: gates beside it stay where they are).
func _on_chain(index: int) -> Array:
	var items: Array = _items()
	var out: Array = []
	var queue: Array = [index]
	while not queue.is_empty():
		var at: int = queue.pop_back()
		for i: int in items.size():
			if int(items[i].get("on", -1)) == at and not out.has(i) and i != index:
				out.append(i)
				queue.append(i)
	return out


func set_lift(index: int, height: float) -> void:
	if index < 0 or index >= _items().size():
		return
	var item: Dictionary = _items()[index]
	var gid: String = str(item.get("gate"))
	if not _can_lift(gid):
		return
	var h: float = clampf(snappedf(height, 0.001), 0.0, LIFT_MAX)
	var old: float = float(item.get("lift", 0.0))
	if h < 0.02:
		h = 0.0
	elif h < LIFT_LEAST:
		h = LIFT_LEAST if h > old else 0.0
	var dy: float = h - old
	var was: String = gid
	if h > 0.0:
		item["gate"] = str(TOWER_OF.get(gid, gid))
		item["lift"] = h
	else:
		var normal: String = _normal_of(gid)
		item["gate"] = normal if normal != "" else gid
		item.erase("lift")
	if absf(dy) < 0.0005 and str(item["gate"]) == was:
		return
	for i: int in [index] + _on_chain(index):
		var d: Dictionary = _items()[i]
		var p: Vector3 = Game.vec3(d.get("pos"))
		p.y += dy
		d["pos"] = Game.arr3(p)
	_set_status("Tower gate, %.2f m up" % h if h > 0.0 else "Normal gate")
	_after_edit(true)


# Placed set pieces in another colour ("" keeps it), style (0 keeps it) or with their colours swapped (-1 keeps it).
func restyle(indices: Array, key: String, style: int = 0, swap: int = -1) -> void:
	var n: int = 0
	for i: int in indices:
		if i < 0 or i >= _items().size():
			continue
		var was: String = str(_items()[i].get("gate"))
		var now: String = Sets.variant(main.catalog.gates, was, key, style, swap)
		if now != was:
			_items()[i]["gate"] = now
			n += 1
	if n > 0:
		_set_status("%d piece%s changed" % [n, "" if n == 1 else "s"])
		_after_edit(true)


# The blue up arrow of the gizmo (owner 2026-12-26): the gate follows the pointer up and down on its shaft, its stand
# stays on the ground, what stands on it goes along; the height is written beside it. Let go to keep it.
func _begin_lift(index: int) -> void:
	_cancel_drag()
	var item: Dictionary = _items()[index]
	var gid: String = str(item.get("gate"))
	var lift: float = float(item.get("lift", 0.0))
	var mirrored: bool = bool(item.get("mirror", false))
	_clear_handles()
	_drag = {"mode": "lift", "item": index, "gate": gid, "moved": true, "valid": true, "solid": true, "start_lift": lift, "lift": lift}
	var xf: Transform3D = Course.item_transform(item)
	_ghost = Node3D.new()
	_ghost.name = "LiftGhost"
	_ghost.transform = Transform3D(xf.basis, xf.origin - Vector3(0, lift, 0))
	main.course.add_child(_ghost)
	var up: Node3D = Node3D.new()
	up.name = "Up"
	_ghost.add_child(up)
	var normal: String = gid if TOWER_OF.has(gid) else _normal_of(gid)
	var plain: Node3D = main.catalog.instantiate(normal, mirrored)
	plain.name = "Plain"
	up.add_child(plain)
	var tower: Node3D = main.catalog.instantiate(str(TOWER_OF.get(gid, gid)), mirrored)
	tower.name = "Tower"
	up.add_child(tower)
	if int(item.get("on", -1)) < 0:
		var stand: Node3D = main.catalog.instantiate(TOWER_BASE, mirrored)
		stand.name = "TowerStand"
		_ghost.add_child(stand)
	var hidden: Array = [index]
	var inv: Transform3D = xf.affine_inverse()
	for i: int in _on_chain(index):
		var d: Dictionary = _items()[i]
		var g: Node3D = main.catalog.instantiate(str(d.get("gate")), bool(d.get("mirror", false)))
		g.transform = inv * Course.item_transform(d)
		up.add_child(g)
		hidden.append(i)
	main.course.hide_items(hidden)
	_drag["grab"] = _pointer_height(_ghost.position) - lift
	_show_lift()


# How high over the point `at` the pointer is, on the upright line through it (NAN seen from straight above).
func _pointer_height(at: Vector3) -> float:
	var ray: Array = main.overview.ray(main.overview.pointer())
	var o: Vector3 = ray[0]
	var d: Vector3 = (ray[1] as Vector3).normalized()
	var flat: float = 1.0 - d.y * d.y
	if flat < 0.03:
		return NAN
	var w: Vector3 = o - at
	return w.y - d.y * (w.dot(d) - d.y * w.y) / flat


func _update_lift() -> void:
	var y: float = _pointer_height(_ghost.position)
	if is_nan(y):
		return
	if is_nan(float(_drag["grab"])):
		_drag["grab"] = y - float(_drag["lift"])
	var h: float = clampf(y - float(_drag["grab"]), 0.0, LIFT_MAX)
	if _snap_active():
		# A quarter metre at a time, and exactly one, two or three gates high.
		var pitch: float = LIFT_MAX * 0.5
		var level: float = roundf(h / pitch) * pitch
		h = level if absf(h - level) < 0.13 else minf(roundf(h / 0.25) * 0.25, LIFT_MAX)
	else:
		h = snappedf(h, 0.01)
	if h < LIFT_LEAST:
		h = 0.0 if h < LIFT_LEAST * 0.5 else LIFT_LEAST
	if absf(h - float(_drag["lift"])) < 0.0005:
		return
	_drag["lift"] = h
	_show_lift()


func _show_lift() -> void:
	var h: float = float(_drag["lift"])
	var up: Node3D = _ghost.get_node("Up")
	up.position = Vector3(0, h, 0)
	(up.get_node("Plain") as Node3D).visible = h <= 0.0
	(up.get_node("Tower") as Node3D).visible = h > 0.0
	var stand: Node3D = _ghost.get_node_or_null("TowerStand")
	if stand != null:
		stand.visible = h > 0.0
	var text: String = "%.2f m" % h if h > 0.0 else "Normal gate"
	_set_status("Height %.2f m, %s gates high" % [h, String.num(1.0 + h / (LIFT_MAX * 0.5), 1)] if h > 0.0 else text)
	# The arrow it hangs on, from the ground to a little over the gate's foot, and the height in big figures.
	_clear_turn()
	_turn_fx = Node3D.new()
	_turn_fx.name = "EditorLiftArrow"
	main.course.add_child(_turn_fx)
	var box: AABB = main.catalog.aabb(str(_drag["gate"]))
	var foot: Vector3 = _ghost.transform * Vector3(box.get_center().x, 0.0, box.get_center().z)
	var s: float = float(main.overview.world_per_pixel(foot + Vector3(0, h, 0))) * GIZMO_PX
	var reach: float = h + s * 1.62
	var stick: Node3D = _arrow_stick(Vector3.UP, 0.0, reach, s * 0.055, s * 0.11, s * 0.3, _marker_material(AXIS_Z), true)
	stick.position = foot
	_turn_fx.add_child(stick)
	_turn_fx.add_child(_fx_label(text, foot + Vector3(0, reach + s * 0.34, 0)))


var _lift_dragging: bool = false


func _lift_panel(index: int) -> void:
	var lift: float = float(_items()[index].get("lift", 0.0))
	var pitch: float = LIFT_MAX * 0.5
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	var text := func(h: float) -> String:
		if h <= 0.0:
			return "Height: normal gate"
		return "Height: +%.2f m (%s gates high)" % [h, String.num(1.0 + h / pitch, 1)]
	var label: Label = UI.label(text.call(lift), &"", 16)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(label)
	for spec: Array in [["-", "Lower it by a quarter metre", -0.25], ["+", "Raise it by a quarter metre (a tower gate)", 0.25]]:
		var b: Button = UI.button(str(spec[0]), false, Vector2(40, 34))
		b.tooltip_text = str(spec[1])
		b.pressed.connect(func() -> void: set_lift(index, snappedf(lift + float(spec[2]), 0.25)))
		head.add_child(b)
	var top: Button = UI.button("3 high", false, Vector2(0, 34))
	top.tooltip_text = "Tower gate at three gates high"
	top.pressed.connect(func() -> void: set_lift(index, LIFT_MAX))
	head.add_child(top)
	_sel_box.add_child(head)
	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = LIFT_MAX
	slider.step = 0.05
	slider.set_value_no_signal(lift)
	slider.focus_mode = Control.FOCUS_NONE
	slider.tooltip_text = "Height above the ground: from the normal gate up to three gates high"
	slider.drag_started.connect(func() -> void: _lift_dragging = true)
	slider.value_changed.connect(func(v: float) -> void:
		label.text = text.call(v)
		if not _lift_dragging:
			set_lift.call_deferred(index, v))
	slider.drag_ended.connect(func(_changed: bool) -> void:
		_lift_dragging = false
		set_lift.call_deferred(index, slider.value))
	_sel_box.add_child(slider)


# ---------------------------------------------------------------------------------------------------- racing line tool
# Owner 2026-12-17: "add a feature to edit the race line curves". The Line tool (3) bends the racing line between
# gates and flags with shaping points (track "line_shape", each set after a route entry). The line passes through
# them, held loosely so it stays smooth; gates are still crossed at their centres.

func _shape() -> Array:
	if not (track.get("line_shape") is Array):
		track["line_shape"] = []
	return track["line_shape"]


func _refresh_line_marks() -> void:
	if _line_root == null:
		return
	_refresh_pass_arrows()
	for child: Node in _line_root.get_children():
		_line_root.remove_child(child)
		child.queue_free()
	_line_root.visible = visible and tool_mode == "line"
	if not _line_root.visible:
		return
	var hint: float = main.course.scale_hint()
	var radius: float = clampf(hint * 0.06, 0.02, 0.18)
	var shape: Array = _shape()
	if _line_sel < 0 or _line_sel >= shape.size():
		_line_multi.clear()
	_line_multi = _line_multi.filter(func(i: Variant) -> bool: return int(i) >= 0 and int(i) < shape.size() and int(i) != _line_sel)
	for k: int in shape.size():
		var at: Vector3 = Game.vec3((shape[k] as Dictionary).get("pos"))
		var picked: bool = k == _line_sel or _line_multi.has(k)
		var mat: StandardMaterial3D = _marker_material(RING_COLOR if k == _line_sel else (Color(1.0, 0.55, 0.15) if picked else SLOT_FLAG))
		var ball: MeshInstance3D = MeshInstance3D.new()
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = radius * (1.35 if picked else 1.0)
		sphere.height = sphere.radius * 2.0
		ball.mesh = sphere
		ball.material_override = mat
		ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ball.position = at
		_line_root.add_child(ball)
		# A thin stalk down to the ground, so its height reads from any angle.
		var ground: float = main.course.ground_at(at)
		if at.y - ground > 0.05:
			var stalk: MeshInstance3D = MeshInstance3D.new()
			var cyl: CylinderMesh = CylinderMesh.new()
			cyl.top_radius = radius * 0.18
			cyl.bottom_radius = radius * 0.18
			cyl.height = at.y - ground
			stalk.mesh = cyl
			stalk.material_override = _marker_material(Color(SLOT_FLAG, 0.45))
			stalk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stalk.position = Vector3(at.x, (at.y + ground) * 0.5, at.z)
			_line_root.add_child(stalk)
	_draw_connect_dots(radius)
	if not main.course.curve_on():
		return
	# Gate crossings are points of the drawn line too: fixed at the opening's centre, their handles bend the line
	# into and out of the gate.
	var backwards: Array = _gate_problems()
	for a: Variant in main.course.guide.get("curve_anchors"):
		if not bool((a as Dictionary).get("cp", false)):
			continue
		var sel: bool = int(a["slot"]) == _line_gate
		var bad: bool = backwards.has(int(a["slot"]))
		_line_root.add_child(_line_ball(a["pos"], radius * (1.2 if sel else (1.0 if bad else 0.8)), RING_COLOR if sel else (Color(1.0, 0.25, 0.2) if bad else SLOT_GATE)))
	# The selected point's two handles: the sub-points that set how the line leaves and reaches it.
	var an: Dictionary = _sel_anchor()
	if an.is_empty():
		return
	for which: String in ["in", "out"]:
		var tip: Vector3 = (an["pos"] as Vector3) + (an[which] as Vector3)
		_line_root.add_child(_line_stick(an["pos"], tip, radius * 0.16, Color(HANDLE_COLOR, 0.8)))
		_line_root.add_child(_line_ball(tip, radius * 0.75, HANDLE_COLOR))


func _line_ball(at: Vector3, r: float, color: Color) -> MeshInstance3D:
	var ball: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = r
	sphere.height = r * 2.0
	ball.mesh = sphere
	ball.material_override = _marker_material(color)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.position = at
	return ball


func _line_stick(a: Vector3, b: Vector3, r: float, color: Color) -> MeshInstance3D:
	var stick: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = maxf(a.distance_to(b), 0.001)
	cyl.radial_segments = 8
	stick.mesh = cyl
	stick.material_override = _marker_material(color)
	stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir: Vector3 = b - a
	var basis: Basis = Basis(Quaternion(Vector3.UP, dir.normalized())) if dir.length() > 1e-4 else Basis()
	stick.transform = Transform3D(basis, (a + b) * 0.5)
	return stick


func _line_panel() -> void:
	var shape: Array = _shape()
	var drawn: bool = main.course.curve_on()
	_sel_box.add_child(UI.label("Racing line: %d point%s" % [shape.size(), "" if shape.size() == 1 else "s"], &"", 18))
	var link_text: String = "Race order: drag from a gate's centre dot to the next gate's dot (a flag: its dot in the opening beside the cloth passes it like a gate, a side dot goes round it on that side; Shift adds a second pass). The start pad's dot sets the first gate. "
	var how_text: String = link_text + "Click the line to add a point, drag to bend it. Loop left / right turns a point into a loop; Ctrl + drag moves a whole loop. Gates are still flown through their centres."
	if drawn:
		how_text = link_text + "Drag a point to move it. Click a point or a gate centre to show its 2 handles: drag a handle to bend the line (the other side follows; Alt + drag bends one side only). Click the line to add a point. The line is flown exactly as drawn."
	var how: Label = UI.label(how_text, &"HintLabel", 14)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_box.add_child(how)
	var wrong: Array = _flag_problems()
	if not wrong.is_empty():
		var names: Array = wrong.map(func(sl: Variant) -> String: return str(int(sl) + 1))
		var warn: Label = UI.label("The line passes flag%s %s on the wrong side (or not round it): red dots." % ["" if wrong.size() == 1 else "s", ", ".join(names)], &"", 15, Color(1.0, 0.45, 0.35))
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(warn)
		var relay: Button = UI.icon_text_button("reset", "Lay the line round %s again" % ("it" if wrong.size() == 1 else "them"), false, Vector2(0, 36))
		relay.tooltip_text = "Draws the stretches into and out of each such flag again, round its side"
		relay.pressed.connect(func() -> void:
			_curve_fit_around(wrong)
			_after_edit(false)
			_set_status("Line laid round the flag%s again" % ("" if wrong.size() == 1 else "s")))
		_sel_box.add_child(relay)
	var cuts: Array = _flag_cuts()
	if not cuts.is_empty():
		var cnames: Array = cuts.map(func(c: Array) -> String: return "%d (%+.0f°)" % [int(c[0]) + 1, float(c[1])])
		var cwarn: Label = UI.label("The line hardly turns into flag%s %s: a pilot can fly straight past. A flag should be turned into from its entry side - 20-30° in a slalom, 90-180° for a turn - and lead into the next gate or flag. Move it towards the line, or let the editor try its other side and the other way of taking it." % ["" if cuts.size() == 1 else "s", ", ".join(cnames)], &"", 15, Color(1.0, 0.7, 0.3))
		cwarn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(cwarn)
		var cfix: Button = UI.icon_text_button("swap_side", "Fix %s" % ("it" if cuts.size() == 1 else "them"), false, Vector2(0, 36))
		cfix.tooltip_text = "Tries the flag's other side, then going round it / passing it like a gate: keeps the first one the line turns into without breaking anything else (one undo step)"
		cfix.pressed.connect(func() -> void: _fix_flag_cuts(_flag_cuts().map(func(c: Array) -> int: return int(c[0]))))
		_sel_box.add_child(cfix)
	var backwards: Array = _gate_problems()
	if not backwards.is_empty():
		var gnames: Array = backwards.map(func(sl: Variant) -> String: return str(int(sl) + 1))
		var gwarn: Label = UI.label("The line goes through gate%s %s the wrong way (red points): drawn before the gate was flipped?" % ["" if backwards.size() == 1 else "s", ", ".join(gnames)], &"", 15, Color(1.0, 0.45, 0.35))
		gwarn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(gwarn)
		var grelay: Button = UI.icon_text_button("reset", "Lay the line through %s again" % ("it" if backwards.size() == 1 else "them"), false, Vector2(0, 36))
		grelay.tooltip_text = "Draws the stretches into and out of each such gate again, the way it is flown"
		grelay.pressed.connect(func() -> void:
			_curve_fit_around(backwards)
			_after_edit(false)
			_set_status("Line laid through the gate%s again" % ("" if backwards.size() == 1 else "s")))
		_sel_box.add_child(grelay)
	if drawn and not _refit_warn.is_empty():
		var rnames: Array = []
		for sl3: Variant in _refit_warn:
			rnames.append("%d (%s)" % [int(sl3) + 1, str(_refit_warn[sl3])])
		var rwarn: Label = UI.label("The line into gate%s %s could not be laid again cleanly after the edit: bend it with the handles, or move the gate." % ["" if rnames.size() == 1 else "s", ", ".join(rnames)], &"", 15, Color(1.0, 0.7, 0.3))
		rwarn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(rwarn)
	var turns: Array = _flag_turn_slots()
	if not turns.is_empty():
		var tnames: Array = turns.map(func(sl: Variant) -> String: return str(int(sl) + 1))
		var tnote: Label = UI.label("Flag%s %s %s gone round. A flag can also be passed like a gate: through an opening beside its cloth, towards its face." % ["" if turns.size() == 1 else "s", ", ".join(tnames), "is" if turns.size() == 1 else "are"], &"HintLabel", 14)
		tnote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sel_box.add_child(tnote)
		var conv: Button = UI.icon_text_button("swap_side", "Pass %s like gates" % ("it" if turns.size() == 1 else "them all"), false, Vector2(0, 36))
		conv.tooltip_text = "Each flag turns on its pole so its cloth points to the side the line passes it; the line then goes through the opening beside the cloth"
		conv.pressed.connect(func() -> void: _flags_to_gates(_flag_turn_slots()))
		_sel_box.add_child(conv)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	if _line_gate >= 0 and _line_gate < _route().size():
		_sel_box.add_child(UI.label("Gate crossing (race order %d)" % (_line_gate + 1), &"", 16))
		if drawn:
			var square: Button = UI.icon_text_button("reset", "Square to the gate", false, Vector2(0, 38))
			square.tooltip_text = "Points both handles straight through the opening (keeps their lengths)"
			square.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			square.pressed.connect(_line_square_gate)
			_sel_box.add_child(square)
		var cross_row: HBoxContainer = HBoxContainer.new()
		cross_row.add_theme_constant_override("separation", 6)
		var flip_b: Button = UI.icon_text_button("flip", "Flip direction", false, Vector2(0, 38))
		flip_b.tooltip_text = "Flies the gate the other way (F)"
		flip_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flip_b.pressed.connect(func() -> void: _flip_slot(_line_gate))
		cross_row.add_child(flip_b)
		var off_b: Button = UI.icon_text_button("remove_circle", "Take out of the order", false, Vector2(0, 38))
		off_b.tooltip_text = "Removes this pass from the race order (the gate stays)"
		off_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		off_b.pressed.connect(func() -> void:
			if _line_gate >= 0 and _line_gate < _route().size():
				_route().remove_at(_line_gate)
				_line_gate = -1
				_after_edit(false))
		cross_row.add_child(off_b)
		_sel_box.add_child(cross_row)
	if drawn and _line_sel >= 0 and _line_sel < shape.size():
		var smooth: Button = UI.icon_text_button("reset", "Align handles", false, Vector2(0, 38))
		smooth.tooltip_text = "Lines the two handles up again, so the line runs through the point without a kink"
		smooth.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		smooth.pressed.connect(_line_smooth_point)
		_sel_box.add_child(smooth)
	if _line_sel >= 0 and _line_sel < shape.size():
		var at: Vector3 = Game.vec3((shape[_line_sel] as Dictionary).get("pos"))
		var height: float = at.y - main.course.ground_at(at)
		_sel_box.add_child(UI.label("Point %d: %.1f m above the ground" % [_line_sel + 1, height], &"", 16))
		var step: float = clampf(main.course.scale_hint() * 0.1, 0.05, 0.5)
		for spec: Array in [["down", "Lower the point %s m" % String.num(step, 2), -step], ["up", "Raise the point %s m (or Shift + drag)" % String.num(step, 2), step]]:
			var b: Button = UI.icon_button(str(spec[0]), str(spec[1]), 38)
			b.pressed.connect(_line_raise.bind(float(spec[2])))
			row.add_child(b)
		var remove: Button = UI.icon_button("delete", "Remove the point (Del)", 38)
		remove.pressed.connect(func() -> void: _line_remove(_line_sel))
		row.add_child(remove)
		# Loops (owner 2026-12-17: "the line is very hard to shape into a loop"): one click turns the point into a
		# round loop of shaping points; its size and place change as one.
		var loops: HBoxContainer = HBoxContainer.new()
		loops.add_theme_constant_override("separation", 6)
		var loop_id: String = str((shape[_line_sel] as Dictionary).get("loop", ""))
		if loop_id == "":
			for spec: Array in [["turn_left", "Loop left", true], ["turn_right", "Loop right", false]]:
				var lb: Button = UI.icon_text_button(str(spec[0]), str(spec[1]), false, Vector2(0, 38))
				lb.tooltip_text = "Turns this point into a full loop, turning %s, the size of a gate. Then: Loop size, or Ctrl + drag a loop point to move the whole loop." % ("left" if bool(spec[2]) else "right")
				lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lb.pressed.connect(_line_make_loop.bind(bool(spec[2])))
				loops.add_child(lb)
		else:
			loops.add_child(UI.label("Loop", &"", 16))
			for spec: Array in [["down", "Smaller loop", 1.0 / 1.15], ["up", "Bigger loop", 1.15]]:
				var sb: Button = UI.icon_button(str(spec[0]), str(spec[1]), 38)
				sb.pressed.connect(_line_scale_loop.bind(loop_id, float(spec[2])))
				loops.add_child(sb)
			var drop: Button = UI.icon_text_button("delete", "Remove loop", false, Vector2(0, 38))
			drop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			drop.pressed.connect(_line_remove_loop.bind(loop_id))
			loops.add_child(drop)
		_sel_box.add_child(loops)
	var smooth_all: Button = UI.icon_text_button("line", "Smooth line", true, Vector2(0, 38))
	smooth_all.tooltip_text = "Smooths the curves between the points of the racing line; every point and gate crossing stays where it is"
	smooth_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	smooth_all.pressed.connect(_line_smooth_all)
	row.add_child(smooth_all)
	var reset: Button = UI.icon_text_button("reset", "Reset line", false, Vector2(0, 38))
	reset.tooltip_text = "Throws away your shaping: new points are laid over the automatic line (moves and flag sides count again)"
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.disabled = shape.is_empty() and not drawn
	reset.pressed.connect(func() -> void:
		track.erase("line_shape")
		track.erase("line_curve")
		for entry: Variant in _route():
			if entry is Dictionary:
				(entry as Dictionary).erase("arc")
				(entry as Dictionary).erase("h_in")
				(entry as Dictionary).erase("h_out")
		_line_sel = -1
		_line_gate = -1
		main.course.refresh_route()
		if tool_mode == "line" and _curve_fit([]):
			track["line_curve"] = true
		_after_edit(false)
		_set_status("Racing line reset: points laid over the automatic line"))
	row.add_child(reset)
	_sel_box.add_child(row)


# ---------------------------------------------------------------------------------------------------- connect
# Owner 2026-12-18: "drag a raceline from gates center point to the other center point and based on how it connects
# and the direction toggle the curve appears for flags there would be two points". Every opening has a dot at its
# centre, every flag or pole two (one each side, across the way the line comes at it), the start pad one.

const FLAG_KINDS: Array = ["flag", "pole", "pylon", "cone"]


func _dot_material(color: Color) -> StandardMaterial3D:
	var key: String = color.to_html()
	if not _dot_mats.has(key):
		_dot_mats[key] = _marker_material(color)
	return _dot_mats[key]


# from: where the line comes from (lays a flag's two dots across that way); null = across the flag's cloth.
func _connect_dots(from: Variant = null) -> Array:
	var out: Array = []
	var items: Array = _items()
	var routed: Dictionary = {}
	for entry: Variant in _route():
		if entry is Dictionary and not Course.is_off(entry) and not (entry as Dictionary).has("plane"):
			var e: Dictionary = entry
			routed["%d/%s" % [int(e.get("item", -1)), "m" if e.has("mark") else str(int(e.get("opening", 0)))]] = true
	var r: float = maxf(main.course.scale_hint() * 0.35, 0.15)
	for i: int in items.size():
		var gid: String = str((items[i] as Dictionary).get("gate"))
		var ops: Array = _item_openings(i)
		if not ops.is_empty():
			for o: int in ops.size():
				var f: Dictionary = main.course.checkpoint_frame({"item": i, "opening": o})
				if f.is_empty():
					continue
				out.append({"item": i, "opening": o, "pos": f["pos"], "centre": f["pos"], "dir": f["dir"],
						"routed": routed.has("%d/%d" % [i, o])})
			# A flag is passed either way (owner 2026-12-18: "there should also be an option to pas flags without going
			# around same as gates"): its gate dot (in the opening beside the cloth) passes it like a gate, its two side
			# dots go round it.
			if not main.catalog.one_sided(gid):
				continue
		if not (main.catalog.kind(gid) in FLAG_KINDS):
			continue
		var xf: Transform3D = Course.item_transform(items[i])
		var top: float = main.catalog.aabb(gid).end.y
		var mid: Vector3 = xf.origin + Vector3.UP * clampf(top * 0.5, 0.2, 1.5)
		var lat: Vector3 = Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
		if from is Vector3:
			var t: Vector3 = mid - (from as Vector3)
			t.y = 0.0
			if t.length() > 0.1:
				lat = Vector3(-t.z, 0.0, t.x)
		lat = lat.normalized() if lat.length() > 1e-3 else Vector3.RIGHT
		for side: float in [1.0, -1.0]:
			out.append({"item": i, "mark": true, "pos": mid + lat * r * side, "centre": mid, "routed": routed.has("%d/m" % i)})
	out = _one_dot_each(out)
	out.append_array(_frame_dots())
	var spawn: Transform3D = main.course.spawn_transform()
	out.append({"pad": true, "item": PAD, "pos": spawn.origin + Vector3.UP * 0.3, "centre": spawn.origin + Vector3.UP * 0.3, "routed": true})
	return out


static func _same_dot(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	if a.has("plane") or b.has("plane"):
		return a.has("plane") and b.has("plane") and (a["pos"] as Vector3).distance_to(b["pos"]) < 0.06
	if int(a.get("item", NONE)) != int(b.get("item", NONE)):
		return false
	if bool(a.get("mark", false)) != bool(b.get("mark", false)):
		return false
	return bool(a.get("mark", false)) or int(a.get("opening", 0)) == int(b.get("opening", 0))


func _connect_dot_at_pointer(from: Variant = null, skip: Dictionary = {}, pixels: float = HANDLE_PIXELS) -> Dictionary:
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: Dictionary = {}
	var best_d: float = pixels
	for dot: Dictionary in _connect_dots(from):
		if _same_dot(dot, skip) or overview.is_behind(dot["pos"]):
			continue
		var d: float = mouse.distance_to(overview.unproject(dot["pos"]))
		# Two over each other on screen (a cube's front and back face): the one in front.
		var over: bool = not best.is_empty() and absf(d - best_d) < 5.0 and d < pixels and int(best.get("item", NONE)) == int(dot.get("item", NONE))
		if (_nearer(dot["pos"], best["pos"]) if over else d < best_d):
			best_d = d
			best = dot
	return best


func _draw_connect_dots(radius: float) -> void:
	var drawn: bool = main.course.curve_on()
	_flag_bad_items.clear()
	for sl: Variant in _flag_problems():
		_flag_bad_items[int((_route()[int(sl)] as Dictionary).get("item", -1))] = true
	for dot: Dictionary in _connect_dots():
		var routed: bool = bool(dot.get("routed", false))
		if bool(dot.get("pad", false)):
			_line_root.add_child(_dot_ball(dot["pos"], radius * 0.9, Color(0.35, 1.0, 0.45)))
		elif bool(dot.get("mark", false)):
			# Same colours as the gates' dots (owner 2026-12-18): cyan is the race line's own points. Red: the drawn
			# line passes this flag on the wrong side.
			var bad: bool = routed and _flag_bad_items.has(int(dot.get("item", -1)))
			_line_root.add_child(_dot_ball(dot["pos"], radius * (0.85 if bad else 0.7), Color(1.0, 0.25, 0.2) if bad else (SLOT_GATE if routed else Color(1, 1, 1, 0.6))))
		elif not (routed and drawn):
			# (Flown openings of a drawn line already show their crossing point.)
			_line_root.add_child(_dot_ball(dot["pos"], radius * 0.8, SLOT_GATE if routed else Color(1, 1, 1, 0.6)))


var _dot_mesh: SphereMesh


func _dot_ball(at: Vector3, r: float, color: Color) -> MeshInstance3D:
	if _dot_mesh == null:
		_dot_mesh = SphereMesh.new()
		_dot_mesh.radius = 1.0
		_dot_mesh.height = 2.0
		_dot_mesh.radial_segments = 16
		_dot_mesh.rings = 8
	var ball: MeshInstance3D = MeshInstance3D.new()
	ball.mesh = _dot_mesh
	ball.material_override = _dot_material(color)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.transform = Transform3D(Basis.from_scale(Vector3.ONE * r), at)
	return ball


# The route slot a dot stands for (a flag: its turn; a gate: that opening's pass), -1 when not in the order.
func _dot_slot(dot: Dictionary, last: bool) -> int:
	var route: Array = _route()
	var found: int = -1
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		if Course.is_off(e) or not _passes_dot(e, dot):
			continue
		found = slot
		if not last:
			break
	return found


# _dot_slot for a dot that stands for several passes: the one flown along `way` (else the last / first as _dot_slot).
func _dot_slot_way(dot: Dictionary, way: Vector3, last: bool) -> int:
	var route: Array = _route()
	var all_slots: Array = []
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		if Course.is_off(e) or not _passes_dot(e, dot):
			continue
		all_slots.append(slot)
	if all_slots.size() <= 1 or bool(dot.get("mark", false)) or way.length() < 1e-4:
		return _dot_slot(dot, last)
	var fits: Array = []
	for slot2: Variant in all_slots:
		var f: Dictionary = main.course.checkpoint_frame(route[int(slot2)])
		if not f.is_empty() and (f["dir"] as Vector3).dot(way) > 0.0:
			fits.append(int(slot2))
	if fits.is_empty():
		return _dot_slot(dot, last)
	return int(fits[fits.size() - 1]) if last else int(fits[0])


# A flag's side from the way the line comes at it: its dot on the right of the flight = the flag kept on the
# pilot's left (a left turn round it).
static func _mark_side(from: Vector3, flag: Vector3, dot: Vector3) -> String:
	var t: Vector2 = Vector2(flag.x - from.x, -(flag.z - from.z))
	var o: Vector2 = Vector2(dot.x - flag.x, -(dot.z - flag.z))
	return "left" if t.cross(o) < 0.0 else "right"


func _connect_update() -> void:
	var src: Dictionary = _line_drag["connect"]
	if not bool(_line_drag.get("moved", false)):
		if main.overview.pointer().distance_to(_line_drag["mouse"]) <= DRAG_START_PIXELS:
			return
		_line_drag["moved"] = true
	for child: Node in _connect_preview.get_children():
		_connect_preview.remove_child(child)
		child.queue_free()
	var from: Vector3 = src["centre"]
	var dst: Dictionary = _connect_dot_at_pointer(from, src)
	var hint: float = main.course.scale_hint()
	var radius: float = clampf(hint * 0.06, 0.02, 0.18)
	var end: Vector3 = dst["pos"] if not dst.is_empty() else _plane_hit(from.y)
	_connect_preview.add_child(_line_stick(from, end, radius * 0.25, Color(RING_COLOR, 0.9)))
	_connect_preview.add_child(_dot_ball(end, radius * 1.2, RING_COLOR))
	if dst.is_empty():
		_set_status("Drop on the next gate's centre dot (a flag: on the side you pass it)")
	elif bool(dst.get("pad", false)):
		_set_status("The start pad comes first: drag from it to the first gate")
	elif bool(dst.get("mark", false)):
		var side: String = _mark_side(from, dst["centre"], dst["pos"])
		_set_status("Round the flag: a %s turn%s" % [side, " (Shift: another pass)" if dst.get("routed", false) else ""])
	else:
		var way: String = "a new pass" if not bool(dst.get("routed", false)) or Input.is_key_pressed(KEY_SHIFT) else "moved here in the order"
		_set_status("Through the gate: %s (F flips its direction after)" % way)


func _connect_release() -> void:
	var src: Dictionary = _line_drag["connect"]
	var moved: bool = bool(_line_drag.get("moved", false))
	_line_drag = {}
	for child: Node in _connect_preview.get_children():
		_connect_preview.remove_child(child)
		child.queue_free()
	if not moved:
		# A click: the crossing is selected (its handles and buttons), as before.
		var slot: int = _dot_slot(src, false) if not bool(src.get("pad", false)) else -1
		_line_sel = -1
		_line_gate = slot if slot >= 0 and not bool(src.get("mark", false)) else -1
		if slot < 0 and not bool(src.get("pad", false)):
			_set_status("Not in the race order yet: drag from the previous gate's dot onto this one")
		_refresh_selection()
		_refresh_line_marks()
		return
	var from: Vector3 = src["centre"]
	var dst: Dictionary = _connect_dot_at_pointer(from, src)
	if dst.is_empty() or bool(dst.get("pad", false)):
		_set_status("Not connected")
		return
	_connect(src, dst, Input.is_key_pressed(KEY_SHIFT))


func _connect(src: Dictionary, dst: Dictionary, extra: bool) -> void:
	# Dragging A onto B: "after A comes B".
	#   A in the order, B not (or Shift): B goes in right after A, flown the way the line comes from A.
	#   both in it: B moves to right after A (re-aimed from A); already next (closing the lap): nothing changes.
	#   A not in it, B in it: the same as dragging B onto A (owner 2026-12-18: "connect the two point in any order"):
	#   A goes in right after B, flown from it; onto the lap's first gate it goes last instead, flown towards it.
	#   neither: both go on the end of the order. From the start pad: B is the first of the lap.
	var route: Array = _route()
	_drop_placeholders(src)
	_drop_placeholders(dst)
	var from: Vector3 = src["centre"]
	var to: Vector3 = dst["centre"]
	var pad: bool = bool(src.get("pad", false))
	# A gate flown twice (one way, then back the other way) has one dot for both passes: the drag's way picks the
	# pass - out of the gate the way it is flown towards B, into B the way the line comes from A.
	var s: int = -1 if pad else _dot_slot_way(src, to - from, true)
	var t: int = -1 if extra else _dot_slot_way(dst, to - from, false)
	var at: int = -1
	var aimed: Dictionary = {}
	# A pass already in the order keeps the way it is flown when it moves to another place in it (owner 2026-12-18:
	# switching the order back must bring the line back); F still flips it.
	var keep_way: bool = false
	if pad:
		if t >= 0:
			var turned: Array = route.slice(t) + route.slice(0, t)
			route.clear()
			route.append_array(turned)
			at = 0
		else:
			aimed = _new_entry(dst)
			route.insert(0, aimed)
			at = 0
	elif s >= 0 and t >= 0:
		if t == (s + 1) % route.size():
			at = t
		else:
			aimed = route[t]
			route.remove_at(t)
			if t < s:
				s -= 1
			at = s + 1
			route.insert(at, aimed)
			keep_way = true
	elif s >= 0:
		aimed = _new_entry(dst)
		at = s + 1
		route.insert(at, aimed)
	else:
		var first: Dictionary = _new_entry(src)
		if t > 0:
			# Joins after B, flown the way the line comes from B.
			if first.has("mark"):
				first["mark"] = _mark_side(to, from, src["pos"])
				_drop_auto(first, "side")
			else:
				first["flip"] = (src["dir"] as Vector3).dot(from - to) < 0.0
				_drop_auto(first, "dir")
			route.insert(t + 1, first)
			at = t + 1
		elif t == 0:
			# Onto the first gate: last of the lap, flown towards it.
			if not first.has("mark"):
				first["flip"] = (src["dir"] as Vector3).dot(to - from) < 0.0
				_drop_auto(first, "dir")
			route.append(first)
			at = route.size() - 1
		else:
			if not first.has("mark"):
				first["flip"] = (src["dir"] as Vector3).dot(to - from) < 0.0
				_drop_auto(first, "dir")
			route.append(first)
			aimed = _new_entry(dst)
			route.append(aimed)
			at = route.size() - 1
	if not aimed.is_empty() and not keep_way:
		if aimed.has("mark"):
			aimed["mark"] = _mark_side(from, to, dst["pos"])
			_drop_auto(aimed, "side")
		else:
			aimed["flip"] = (dst["dir"] as Vector3).dot(to - from) < 0.0
			_drop_auto(aimed, "dir")
	var entry: Dictionary = route[at]
	_line_sel = -1
	_line_gate = at if not entry.has("mark") else -1
	_after_edit(false)
	_set_status("Race order %d: %s%s" % [at + 1, ("a %s turn round the flag" % str(entry["mark"])) if entry.has("mark") else "through the gate",
			"" if entry.has("mark") else " (F flips its direction)"])


# Takes out the disconnected (off) passes standing for this dot, so connecting it again leaves no stale number.
func _drop_placeholders(dot: Dictionary) -> void:
	var route: Array = _route()
	for slot: int in range(route.size() - 1, -1, -1):
		var e: Dictionary = route[slot]
		if Course.is_off(e) and _passes_dot(e, dot):
			route.remove_at(slot)


# Delete on a gate point (owner 2026-12-18): the pass is disconnected - the line no longer goes through it - but keeps
# its place, so no other number changes. Shift + Delete takes it out of the order and the later ones move up.
func _line_cut_gate(slot: int, renumber: bool) -> void:
	var route: Array = _route()
	if slot < 0 or slot >= route.size():
		return
	if renumber:
		route.remove_at(slot)
		_set_status("Taken out of the race order: the later gates moved up one")
	else:
		(route[slot] as Dictionary)["off"] = true
		_set_status("Disconnected (race order %d kept). Shift + Delete takes it out and renumbers" % (slot + 1))
	_line_gate = -1
	_after_edit(false)


# A race-line point dropped on a gate's centre dot (or a flag's side dot): the gate joins the race order right there,
# where the point was on the line, flown the way the line ran (owner 2026-12-18: "drag in a point into the gate point
# and they should merge to form a new gate order").
func _line_merge(k: int, start: Vector3, dot: Dictionary) -> void:
	var shape: Array = _shape()
	if k < 0 or k >= shape.size() or bool(dot.get("pad", false)):
		return
	var after: int = int((shape[k] as Dictionary).get("after", -1))
	var heading: Vector3 = _line_heading_at(start)
	var dropped: Dictionary = shape[k]
	if dropped.get("out") is Array and Game.vec3(dropped["out"]).length() > 1e-4:
		heading = Game.vec3(dropped["out"]).normalized()
	var route: Array = _route()
	var old_order: Array = route.duplicate()
	var after_orig: int = after
	# The points either side of the gap it leaves keep their place; their handles towards it are eased to a third of
	# the new distance, so the stretch it leaves does not fold into a loop.
	if k > 0 and k + 1 < shape.size():
		var pa: Dictionary = shape[k - 1]
		var pb: Dictionary = shape[k + 1]
		var gap: float = Game.vec3(pa["pos"]).distance_to(Game.vec3(pb["pos"]))
		if pa.get("out") is Array and Game.vec3(pa["out"]).length() > gap / 3.0:
			pa["out"] = Game.arr3(Game.vec3(pa["out"]).normalized() * gap / 3.0)
		if pb.get("in") is Array and Game.vec3(pb["in"]).length() > gap / 3.0:
			pb["in"] = Game.arr3(Game.vec3(pb["in"]).normalized() * gap / 3.0)
	shape.remove_at(k)
	# Where it stood before (connected or disconnected), it goes.
	var entry: Dictionary = {}
	var left_at: int = -1
	for slot: int in range(route.size() - 1, -1, -1):
		var e: Dictionary = route[slot]
		if not _passes_dot(e, dot):
			continue
		if entry.is_empty() and not Course.is_off(e):
			entry = e
			left_at = slot
		route.remove_at(slot)
		if slot <= after:
			after -= 1
	if entry.is_empty():
		entry = _new_entry(dot)
	entry.erase("off")
	if entry.has("mark"):
		# The side from the way the line runs there (the point may already be past the flag).
		entry["mark"] = _mark_side((dot["centre"] as Vector3) - heading, dot["centre"], dot["pos"])
		_drop_auto(entry, "side")
	else:
		entry["flip"] = (dot["dir"] as Vector3).dot(heading) < 0.0
		_drop_auto(entry, "dir")
	var at: int = clampi(after + 1, 0, route.size())
	route.insert(at, entry)
	# Dropped where the line runs along the opening rather than through it (a flag's opening beside the line, a gate
	# side-on): the point's handles would only touch the opening and turn back, so the stretches either side are laid
	# through it again instead.
	var relay: bool = false
	if not entry.has("mark") and main.course.curve_on():
		var fr0: Dictionary = main.course.checkpoint_frame(entry)
		relay = not fr0.is_empty() and absf((fr0["dir"] as Vector3).dot(heading.normalized())) < 0.7
	if not entry.has("mark") and main.course.curve_on() and not relay:
		# The gate takes the dropped point's handles, so the line keeps its bend through it.
		var frame: Dictionary = main.course.checkpoint_frame(entry)
		if not frame.is_empty() and dropped.get("in") is Array and dropped.get("out") is Array:
			var h_in: Vector3 = Game.vec3(dropped["in"])
			var h_out: Vector3 = Game.vec3(dropped["out"])
			if h_out.dot(frame["dir"]) < 0.0:
				var t: Vector3 = h_in
				h_in = -h_out
				h_out = -t
			entry["h_in"] = main.course.handle_local(frame["xf"], h_in)
			entry["h_out"] = main.course.handle_local(frame["xf"], h_out)
	# The drawn line stays as it was drawn: the points before the dropped one stay on the stretch into the gate (or
	# flag), the ones after it go on the stretch out of it. A flag keeps the dropped point too, where it was put down
	# beside it: the line goes round that side.
	var where: Callable = func(old_slot: int) -> int:
		for back: int in old_order.size():
			var ref: Dictionary = old_order[(old_slot - back + old_order.size()) % old_order.size()]
			for s2: int in route.size():
				if is_same(route[s2], ref):
					return s2
		return 0
	for j: int in shape.size():
		var sp: Dictionary = shape[j]
		var a: int = int(sp.get("after", -1))
		if a == after_orig and j >= k:
			sp["after"] = at
		elif a >= 0 and a < old_order.size():
			sp["after"] = where.call(a)
	if entry.has("mark"):
		# Kept where it was put down, beside the flag, its handles turned round the flag the way it is passed (the
		# ones it had pointed along the line where it came from).
		var keep_pt: Dictionary = dropped.duplicate(true)
		keep_pt["after"] = at
		var pole: Vector3 = Course.item_transform(_items()[int(entry["item"])]).origin
		var o: Vector3 = Game.vec3(keep_pt["pos"]) - pole
		o.y = 0.0
		if o.length() > 1e-3:
			var tan: Vector3 = Vector3(o.z, 0.0, -o.x).normalized()
			if str(entry["mark"]) == "right":
				tan = -tan
			var reach: float = clampf(o.length() * 1.2, 0.2, main.course.scale_hint() * 1.5)
			keep_pt["in"] = Game.arr3(-tan * reach)
			keep_pt["out"] = Game.arr3(tan * reach)
		shape.insert(k, keep_pt)
	_remap_skip = true
	if left_at >= 0 and main.course.curve_on():
		# It was flown elsewhere in the order: the stretch it left is laid again from the automatic line.
		var gap: int = where.call((left_at - 1 + old_order.size()) % old_order.size())
		_curve_fit([], 0, {gap: true}, {gap: true})
	if relay:
		_curve_fit_around([at])
	_line_sel = -1
	_line_multi.clear()
	_line_gate = at if not entry.has("mark") else -1
	_after_edit(false)
	_set_status("Merged: race order %d %s" % [at + 1, "(a %s turn round the flag)" % str(entry["mark"]) if entry.has("mark") else "(F flips its direction)"])


func _new_entry(dot: Dictionary) -> Dictionary:
	if bool(dot.get("mark", false)):
		return {"item": int(dot["item"]), "mark": "left", "auto": AUTO_FLAG.duplicate()}
	var entry: Dictionary = {"item": int(dot["item"]), "opening": int(dot.get("opening", 0)), "flip": false, "auto": AUTO_GATE.duplicate()}
	if dot.get("plane") is Dictionary:
		entry["plane"] = (dot["plane"] as Dictionary).duplicate(true)
	return entry


func _flip_slot(slot: int) -> void:
	if slot < 0 or slot >= _route().size():
		return
	var entry: Dictionary = _route()[slot]
	if entry.has("mark"):
		entry["mark"] = "left" if str(entry["mark"]) == "right" else "right"
		_drop_auto(entry, "side")
	else:
		entry["flip"] = not bool(entry.get("flip", false))
		_drop_auto(entry, "dir")
	_after_edit(false)
	_set_status("Direction flipped")


func _pixels_to(at: Vector3) -> float:
	if main.overview.is_behind(at):
		return INF
	return main.overview.pointer().distance_to(main.overview.unproject(at))


func _line_point_at_pointer() -> int:
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: int = -1
	var best_d: float = HANDLE_PIXELS
	var shape: Array = _shape()
	for k: int in shape.size():
		var at: Vector3 = Game.vec3((shape[k] as Dictionary).get("pos"))
		if overview.is_behind(at):
			continue
		var d: float = mouse.distance_to(overview.unproject(at))
		if d < best_d:
			best_d = d
			best = k
	return best


func _line_press() -> void:
	if main.course.curve_on():
		var handle: String = _line_handle_at_pointer()
		if handle != "":
			_line_drag = {"handle": handle, "moved": false, "mouse": main.overview.pointer()}
			return
	var k: int = _line_point_at_pointer()
	# A gate's centre dot (or a flag's side dot, or the start pad): dragged onto another one it sets the race order;
	# a plain click selects the crossing as before. When a line point lies on it too, the nearer one is taken.
	var dot: Dictionary = _connect_dot_at_pointer()
	if not dot.is_empty() and (k < 0 or _pixels_to(dot["pos"]) <= _pixels_to(Game.vec3((_shape()[k] as Dictionary).get("pos")))):
		_line_drag = {"connect": dot, "moved": false, "mouse": main.overview.pointer()}
		return
	if k < 0 and main.course.curve_on():
		var slot: int = _line_gate_at_pointer()
		if slot >= 0:
			_line_sel = -1
			_line_gate = slot
			_refresh_selection()
			_refresh_line_marks()
			return
	if k < 0 and not Input.is_key_pressed(KEY_SHIFT) and not Input.is_key_pressed(KEY_CTRL):
		k = _line_add_at_pointer()
	if k < 0:
		# Empty ground: a drag draws a selection box, a click lets go of the selection (on release).
		_box = {"mouse": main.overview.pointer(), "moved": false, "tool": "line"}
		return
	var at: Vector3 = Game.vec3((_shape()[k] as Dictionary).get("pos"))
	var grip: Vector3 = at - _plane_hit(at.y)
	grip.y = 0.0
	if Input.is_key_pressed(KEY_SHIFT):
		# Shift + click adds it to the selection (or takes it out); Shift + drag still changes its height.
		_line_drag = {"index": k, "start": at, "moved": false, "mouse": main.overview.pointer(), "toggle": true, "grip": grip}
		return
	if not _line_multi.has(k) and k != _line_sel:
		_line_multi.clear()
	_line_multi.erase(k)
	if _line_sel >= 0 and _line_sel != k and not _line_multi.is_empty():
		_line_multi.append(_line_sel)
	_line_gate = -1
	_line_sel = k
	_line_drag = {"index": k, "start": at, "moved": false, "mouse": main.overview.pointer(), "grip": grip}
	_refresh_selection()
	_refresh_line_marks()


# A new shaping point where the pointer is on the racing line, set after the route entry whose stretch it lies on.
func _line_add_at_pointer() -> int:
	var guide: Node3D = main.course.guide
	var pts: PackedVector3Array = guide.get("loop_points")
	var loop_s: PackedFloat32Array = guide.get("loop_s")
	var node_s: PackedFloat32Array = guide.get("node_s")
	if pts.size() < 4 or loop_s.size() != pts.size():
		return -1
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: int = -1
	var best_d: float = 12.0
	for i: int in pts.size():
		if overview.is_behind(pts[i]):
			continue
		var d: float = mouse.distance_to(overview.unproject(pts[i]))
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return -1
	var nodes: Array = main.course.path_nodes()
	if nodes.size() != node_s.size():
		return -1
	# The node just before this spot along the lap (round the end of the lap to the last one).
	var s: float = loop_s[best]
	var before: int = -1
	var last: int = -1
	for j: int in nodes.size():
		if node_s[j] < 0.0:
			continue
		if node_s[j] <= s and (before < 0 or node_s[j] >= node_s[before]):
			before = j
		if last < 0 or node_s[j] > node_s[last]:
			last = j
	if before < 0:
		before = last
	if before < 0:
		return -1
	var node: Dictionary = nodes[before]
	var slot: int = int(node.get("slot", -1))
	if slot < 0:
		return -1
	var shape: Array = _shape()
	var at: int = shape.size()
	if str(node.get("type")) == "via":
		at = int(node.get("shape", shape.size() - 1)) + 1
	else:
		for k: int in shape.size():
			if int((shape[k] as Dictionary).get("after", -1)) == slot:
				at = k
				break
	var new_sp: Dictionary = {"after": slot, "pos": Game.arr3(pts[best])}
	if main.course.curve_on():
		var split: Dictionary = _curve_split_at(best)
		if not split.is_empty():
			split["after"] = slot
			new_sp = split
	shape.insert(at, new_sp)
	_line_sel = at
	_line_gate = -1
	main.course.refresh_route()
	_mark_dirty()
	_set_status("Shaping point added: drag it to bend the line")
	return at


func _line_update() -> void:
	if _line_drag.has("handle"):
		_line_handle_update()
		return
	if _line_drag.has("connect"):
		_connect_update()
		return
	var k: int = int(_line_drag.get("index", -1))
	var shape: Array = _shape()
	if k < 0 or k >= shape.size():
		_line_drag = {}
		return
	if not bool(_line_drag.get("moved", false)):
		if main.overview.pointer().distance_to(_line_drag["mouse"]) <= DRAG_START_PIXELS:
			return
		_line_drag["moved"] = true
	var at: Vector3 = Game.vec3((shape[k] as Dictionary).get("pos"))
	# Where the point would be without snapping (a snapped point sits on the dot, not under the pointer).
	var base: Vector3 = _line_drag.get("free", at)
	var target: Vector3
	if _line_drag.has("axis"):
		# Along a gizmo arrow, as it lies on screen.
		var axis: Vector3 = _line_drag["axis"]
		var axis_px: Vector2 = _line_drag["axis_px"]
		var along: float = 0.0
		if axis_px.length_squared() > 4.0:
			along = (main.overview.pointer() - (_line_drag["mouse"] as Vector2)).dot(axis_px) / axis_px.length_squared()
		var step: float = _move_step()
		if step > 0.0:
			along = roundf(along / step) * step
		var start: Vector3 = _line_drag["start"]
		target = start + axis * along
		target.y = maxf(target.y, main.course.ground_at(target) + 0.1)
	elif Input.is_key_pressed(KEY_SHIFT) and not bool(_line_drag.get("grab", false)):
		# Height: along a vertical plane through the point, facing the camera.
		var ray: Array = main.overview.ray(main.overview.pointer())
		var o: Vector3 = ray[0]
		var d: Vector3 = ray[1]
		var nrm: Vector3 = Vector3(d.x, 0.0, d.z)
		if nrm.length() < 1e-3:
			return
		nrm = nrm.normalized()
		var den: float = d.dot(nrm)
		if absf(den) < 1e-4:
			return
		var hit: Vector3 = o + d * ((base - o).dot(nrm) / den)
		target = Vector3(base.x, maxf(hit.y, main.course.ground_at(base) + 0.1), base.z)
	else:
		target = _plane_hit(base.y) + (_line_drag.get("grip", Vector3.ZERO) as Vector3)
		target.y = base.y
	_line_drag["free"] = target
	# The other selected points move with it (owner 2026-12-18: "move multiple selected points together").
	var group: Array = _line_group(k)
	# Alone, dragged near a gate's centre dot or a flag's dot, it snaps onto it: let go there and the gate joins the
	# race order at that spot (owner 2026-12-18: "i still cant snap points into the flag").
	var onto: Dictionary = {}
	if group.is_empty() and not _line_drag.has("axis") and not Input.is_key_pressed(KEY_SHIFT):
		onto = _merge_target()
	_show_merge_target(onto)
	if not onto.is_empty():
		_line_drag["onto"] = onto
		target = onto["pos"]
	else:
		_line_drag.erase("onto")
	if not group.is_empty():
		var delta: Vector3 = target - at
		for j: Variant in group:
			var pj: Vector3 = Game.vec3((shape[int(j)] as Dictionary).get("pos")) + delta
			pj.y = maxf(pj.y, main.course.ground_at(pj) + 0.1)
			shape[int(j)]["pos"] = Game.arr3(pj)
	var loop_id: String = str((shape[k] as Dictionary).get("loop", ""))
	if loop_id != "" and Input.is_key_pressed(KEY_CTRL):
		# The whole loop moves with the point.
		var delta: Vector3 = target - at
		for sp: Variant in shape:
			if sp is Dictionary and str(sp.get("loop", "")) == loop_id:
				sp["pos"] = Game.arr3(Game.vec3(sp["pos"]) + delta)
				if sp.has("c"):
					sp["c"] = Game.arr3(Game.vec3(sp["c"]) + delta)
	else:
		shape[k]["pos"] = Game.arr3(target)
	if str(_gizmo.get("target", "")) == "point" and _gizmo_root != null and is_instance_valid(_gizmo_root):
		_gizmo_root.position = Game.vec3((shape[k] as Dictionary).get("pos"))
		_gizmo["centre"] = _gizmo_root.position
	# The markers follow at once; the line itself is rebuilt a few times a second while dragging.
	_refresh_line_marks()
	var now: int = Time.get_ticks_msec()
	if now - _line_built_ms > 120:
		_line_built_ms = now
		main.course.refresh_route()


func _line_release() -> void:
	if _line_drag.has("connect"):
		_connect_release()
		return
	_show_merge_target({})
	if bool(_line_drag.get("toggle", false)) and not bool(_line_drag.get("moved", false)):
		_line_toggle(int(_line_drag["index"]))
		_line_drag = {}
		_refresh_selection()
		_refresh_line_marks()
		return
	var moved: bool = bool(_line_drag.get("moved", false))
	var was_handle: bool = _line_drag.has("handle")
	if moved and not was_handle and _line_drag.has("index") and not _line_drag.has("axis"):
		var onto: Dictionary = _line_drag.get("onto", {})
		if not onto.is_empty() and not bool(onto.get("pad", false)):
			var k: int = int(_line_drag["index"])
			var start: Vector3 = _line_drag["start"]
			_line_drag = {}
			_line_merge(k, start, onto)
			return
	var grabbed: int = int(_line_drag.get("copies", 0))
	_line_drag = {}
	if grabbed > 0:
		_set_status("%d point%s duplicated" % [grabbed, "" if grabbed == 1 else "s"])
	elif moved:
		_set_status("Curve bent" if was_handle else "Racing line shaped")
	_after_edit(false)


func _line_raise(by: float) -> void:
	var shape: Array = _shape()
	if _line_sel < 0 or _line_sel >= shape.size():
		return
	for k: Variant in [_line_sel] + _line_group(_line_sel):
		var at: Vector3 = Game.vec3((shape[int(k)] as Dictionary).get("pos"))
		at.y = maxf(at.y + by, main.course.ground_at(at) + 0.1)
		shape[int(k)]["pos"] = Game.arr3(at)
	_after_edit(false)


func _line_remove(k: int) -> void:
	var shape: Array = _shape()
	var doomed: Array = []
	for i: Variant in [k] + _line_multi:
		if int(i) >= 0 and int(i) < shape.size() and not doomed.has(int(i)):
			doomed.append(int(i))
	if doomed.is_empty():
		return
	doomed.sort()
	for j: int in range(doomed.size() - 1, -1, -1):
		shape.remove_at(int(doomed[j]))
	_line_sel = -1
	_line_multi.clear()
	_set_status("Shaping point removed" if doomed.size() == 1 else "%d shaping points removed" % doomed.size())
	_after_edit(false)


func _line_toggle(k: int) -> void:
	if k == _line_sel:
		_line_sel = int(_line_multi.pop_back()) if not _line_multi.is_empty() else -1
	elif _line_multi.has(k):
		_line_multi.erase(k)
	else:
		if _line_sel >= 0:
			_line_multi.append(_line_sel)
		_line_sel = k
	_line_gate = -1
	_set_status("%d points selected (Del removes them)" % (_line_multi.size() + (1 if _line_sel >= 0 else 0)))


# The way the racing line runs at a spot (level, unit length), from the built line nearest to it.
func _line_heading_at(at: Vector3) -> Vector3:
	var pts: PackedVector3Array = main.course.guide.get("loop_points")
	if pts.size() < 5:
		return Vector3.FORWARD
	var best: int = 0
	var best_d: float = INF
	for i: int in pts.size():
		var d: float = pts[i].distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = i
	var n: int = pts.size()
	var t: Vector3 = pts[mini(best + 3, n - 1)] - pts[maxi(best - 3, 0)]
	t.y = 0.0
	return t.normalized() if t.length() > 1e-4 else Vector3.FORWARD


# Replaces the selected shaping point with a loop: six points round a circle beside it, flown on from the way the line
# comes in and left the same way, so the line runs round once and carries on.
func _line_make_loop(left: bool) -> void:
	var shape: Array = _shape()
	if _line_sel < 0 or _line_sel >= shape.size():
		return
	var sp: Dictionary = shape[_line_sel]
	var at: Vector3 = Game.vec3(sp.get("pos"))
	var t: Vector3 = _line_heading_at(at)
	if main.course.curve_on():
		_curve_make_loop(left, t)
		return
	var side: Vector3 = Vector3.UP.cross(t) * (1.0 if left else -1.0)
	var radius: float = clampf(main.course.scale_hint() * 0.9, 0.25, 3.0)
	var centre: Vector3 = at + side * radius
	var start: Vector3 = at - centre
	var id: String = "L%d" % Time.get_ticks_usec()
	var points: Array = []
	for step_i: int in 6:
		var ang: float = deg_to_rad(30.0 + 60.0 * float(step_i)) * (1.0 if left else -1.0)
		var p: Vector3 = centre + start.rotated(Vector3.UP, ang)
		p.y = at.y
		points.append({"after": int(sp.get("after", 0)), "pos": Game.arr3(p), "loop": id, "c": Game.arr3(centre)})
	shape.remove_at(_line_sel)
	for k: int in points.size():
		shape.insert(_line_sel + k, points[k])
	_set_status("Loop %s added: Loop size changes it, Ctrl + drag moves it" % ("left" if left else "right"))
	_after_edit(false)


func _line_scale_loop(id: String, factor: float) -> void:
	var min_r: float = clampf(main.course.scale_hint() * 0.3, 0.1, 1.0)
	for sp: Variant in _shape():
		if not (sp is Dictionary and str(sp.get("loop", "")) == id and sp.has("c")):
			continue
		var c: Vector3 = Game.vec3(sp["c"])
		var p: Vector3 = Game.vec3(sp["pos"])
		var off: Vector3 = Vector3(p.x - c.x, 0.0, p.z - c.z)
		if factor < 1.0 and off.length() * factor < min_r:
			return
	var members: Array = []
	for sp: Variant in _shape():
		if sp is Dictionary and str(sp.get("loop", "")) == id and sp.has("c"):
			members.append(sp)
	for m_i: int in members.size():
		var sp: Dictionary = members[m_i]
		var c2: Vector3 = Game.vec3(sp["c"])
		var p2: Vector3 = Game.vec3(sp["pos"])
		sp["pos"] = Game.arr3(Vector3(c2.x + (p2.x - c2.x) * factor, p2.y, c2.z + (p2.z - c2.z) * factor))
		# Drawn-curve handles round the loop scale with it (not the ones joining it to the rest of the line).
		for handle: String in ["in", "out"]:
			if sp.get(handle) is Array and not (handle == "in" and m_i == 0) and not (handle == "out" and m_i == members.size() - 1):
				sp[handle] = Game.arr3(Game.vec3(sp[handle]) * factor)
	_set_status("Loop %s" % ("bigger" if factor > 1.0 else "smaller"))
	_after_edit(false)


func _line_remove_loop(id: String) -> void:
	var keep: Array = []
	for sp: Variant in _shape():
		if not (sp is Dictionary and str(sp.get("loop", "")) == id):
			keep.append(sp)
	track["line_shape"] = keep
	_line_sel = -1
	_set_status("Loop removed")
	_after_edit(false)


# ---------------------------------------------------------------------------------------------------- drawn curve
# Owner 2026-12-17: "the line is still fighting with me. make the race line already have points that i can manipulate
# for smoother line. also add in 2 sub points to control the curve point better". Opening the Line tool lays points
# over the line (track "line_curve"): from then on the line is a Bezier through the gates and those points, each with
# two handles, flown exactly as drawn. Route changes and new moves re-lay only the stretches they touch.

# The drawn curve, laid over the line the track has now, the first time the Line tool opens on it.
func _curve_ensure() -> void:
	if main.course.curve_on() or main.course.checkpoints().size() < 2:
		return
	if not _curve_fit([]):
		return
	_line_stash = {}
	track["line_curve"] = true
	_line_sel = -1
	_line_gate = -1
	_after_edit(false)
	_set_status("The racing line has points now: drag one to move it; click one (or a gate centre) and drag its 2 handles to bend the line")


# Lays drawn-curve points over the automatic line on the stretches (crossing to crossing) that hold one of the route
# slots in `only`, or touch a gate in it; on the whole lap when `only` is empty. Gates outside `only` keep the way
# their handles point. False when there is no line to follow.
var _fit_memo: Array = []     # [inputs, loop points, loop_s, gate_s, node_s] of the last automatic line _curve_fit built


func _curve_fit(only: Array, smooth: int = 0, pairs: Dictionary = {}, changed: Dictionary = {}) -> bool:
	var course: Node3D = main.course
	var ctx: Dictionary = course.line_context()
	var nodes: Array = ctx["nodes"]
	var pts: PackedVector3Array
	var loop_s: PackedFloat32Array
	var gate_s: PackedFloat32Array
	var node_s: PackedFloat32Array
	if smooth > 0:
		# Smoothing starts from the drawn line as it is shown, not from the automatic one.
		course.refresh_route()
		nodes = course.path_nodes()
		var shown: Node3D = course.guide
		pts = shown.get("loop_points")
		loop_s = shown.get("loop_s")
		gate_s = shown.get("gate_s")
		node_s = shown.get("node_s")
		if pts.size() < 8 or loop_s.size() != pts.size() or node_s.size() != nodes.size():
			return false
		var sm: Array = _smooth_loop(pts, loop_s, gate_s, node_s, smooth)
		pts = sm[0]
		loop_s = sm[1]
		gate_s = sm[2]
		node_s = sm[3]
	else:
		# Builder r5 2026-12-22 (line QA r5: a flag's side flipped on a drawn line stalled 2.9 s): one edit can lay
		# stretches over the automatic line twice (the edit's own, then the new route entries' in _curve_sync), from
		# the very same course - the line built for the first is used again (same inputs, same line).
		var args: Array = [ctx["spawn"], ctx["spawn_dir"], nodes, ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"]]
		if _fit_memo.size() == 5 and _fit_memo[0] == args:
			pts = (_fit_memo[1] as PackedVector3Array).duplicate()
			loop_s = (_fit_memo[2] as PackedFloat32Array).duplicate()
			gate_s = (_fit_memo[3] as PackedFloat32Array).duplicate()
			node_s = (_fit_memo[4] as PackedFloat32Array).duplicate()
		else:
			var key: Array = args.duplicate(true)
			var g: Node3D = (ctx["guide_script"] as Script).new()
			g.set("measure_only", true)
			g.call("build", ctx["spawn"], ctx["spawn_dir"], nodes, ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"])
			pts = g.get("loop_points")
			loop_s = g.get("loop_s")
			gate_s = g.get("gate_s")
			node_s = g.get("node_s")
			g.free()
			_fit_memo = [key, pts.duplicate(), loop_s.duplicate(), gate_s.duplicate(), node_s.duplicate()]
	var cps: Array = []
	for i: int in nodes.size():
		if str((nodes[i] as Dictionary).get("type", "cp")) == "cp":
			cps.append(i)
	var m: int = cps.size()
	if m < 1 or gate_s.size() != m or pts.size() < 4 or node_s.size() != nodes.size():
		return false
	var route: Array = _route()
	var cp_slots: Array = []
	for i: int in cps:
		cp_slots.append(int((nodes[i] as Dictionary)["slot"]))
	# The stretch each route slot's points belong to: from the crossing at or before it.
	var seg_of_slot: Dictionary = {}
	var seg: int = m - 1
	for step_i: int in route.size():
		var slot: int = (int(cp_slots[0]) + step_i) % route.size()
		var ci: int = cp_slots.find(slot)
		if ci >= 0:
			seg = ci
		seg_of_slot[slot] = seg
	var redo: Dictionary = {}
	var by_pair: bool = not pairs.is_empty()
	if by_pair:
		# A flag is no point of the drawn curve: the stretches into it and out of it are one bend, so a new one on
		# either side takes the other with it (up to the gates).
		pairs = pairs.duplicate()
		var nr0: int = route.size()
		var grew: bool = true
		while grew and nr0 > 0:
			grew = false
			for sl: Variant in pairs.keys():
				var here: int = int(sl)
				var ea0: Variant = route[here % nr0]
				var eb0: Variant = route[(here + 1) % nr0]
				if ea0 is Dictionary and (ea0 as Dictionary).has("mark") and not pairs.has((here - 1 + nr0) % nr0):
					pairs[(here - 1 + nr0) % nr0] = true
					grew = true
				if eb0 is Dictionary and (eb0 as Dictionary).has("mark") and not pairs.has((here + 1) % nr0):
					pairs[(here + 1) % nr0] = true
					grew = true
	for slot: Variant in pairs:
		if seg_of_slot.has(int(slot)):
			redo[int(seg_of_slot[int(slot)])] = true
	if only.is_empty() and not by_pair:
		for k: int in m:
			redo[k] = true
	for slot: Variant in only:
		if seg_of_slot.has(int(slot)):
			redo[int(seg_of_slot[int(slot)])] = true
			if cp_slots.has(int(slot)):
				redo[(int(seg_of_slot[int(slot)]) - 1 + m) % m] = true
	var tol: float = clampf(float(ctx["hint"]) * 0.04, 0.02, 0.15)
	var n_pts: int = pts.size()
	# The line's way through each gate, shared by the stretch into it and the one out of it (the lap's last point is
	# its first one again).
	var gate_tan: Array = []
	var gate_i: Array = []
	for k: int in m:
		var i: int = _index_at_s(loop_s, gate_s[k])
		gate_i.append(i)
		var ahead: Vector3 = pts[(i + 3) % (n_pts - 1)]
		var behind: Vector3 = pts[(i - 3 + n_pts - 1) % (n_pts - 1)]
		var tan: Vector3 = ahead - behind
		gate_tan.append(tan.normalized() if tan.length() > 1e-5 else ((nodes[cps[k]] as Dictionary).get("dir", Vector3.FORWARD) as Vector3))
	var fitted: Dictionary = {}
	var replaced: Dictionary = {}
	var gate_nodes: Array = []
	for ci: int in cps:
		gate_nodes.append(nodes[ci])
	for k: Variant in redo:
		var ka: int = int(k)
		var kb: int = (ka + 1) % m
		var na: Dictionary = nodes[cps[ka]]
		var nb: Dictionary = nodes[cps[kb]]
		var ea: Dictionary = route[int(na["slot"])]
		var eb: Dictionary = route[int(nb["slot"])]
		var i0: int = int(gate_i[ka])
		var i1: int = n_pts - 1 if kb == 0 else int(gate_i[kb])
		var q: PackedVector3Array = pts.slice(i0, i1 + 1) if i1 > i0 else PackedVector3Array([na["pos"], nb["pos"]])
		q[0] = na["pos"]
		q[q.size() - 1] = nb["pos"]
		var t0: Vector3 = gate_tan[ka]
		var t1: Vector3 = gate_tan[kb]
		var nr: int = route.size()
		var sa: int = int(na["slot"])
		var sb: int = int(nb["slot"])
		if by_pair:
			# A gate keeps the way the line goes through it while a stretch on either side is kept.
			var d0: Variant = _kept_dir(na["xf"], ea, not pairs.has((sa - 1 + nr) % nr), not changed.has(sa), true)
			if d0 is Vector3:
				t0 = d0
			var d1: Variant = _kept_dir(nb["xf"], eb, not pairs.has(sb), not changed.has(sb), false)
			if d1 is Vector3:
				t1 = d1
		elif not only.is_empty() and not only.has(int(na["slot"])) and ea.get("h_out") is Array:
			var keep0: Vector3 = course.handle_world(na["xf"], ea["h_out"])
			if keep0.length() > 1e-4:
				t0 = keep0.normalized()
		if not only.is_empty() and not only.has(int(nb["slot"])) and eb.get("h_in") is Array:
			var keep1: Vector3 = course.handle_world(nb["xf"], eb["h_in"])
			if keep1.length() > 1e-4:
				t1 = -keep1.normalized()
		# Line QA r4 2026-12-22: a way through a gate that is not kept comes from the automatic line; it is never taken
		# against the way the gate is flown (the stretch then crossed a flipped gate backwards).
		var za: Vector3 = (na["xf"] as Transform3D).basis.z
		var zb: Vector3 = (nb["xf"] as Transform3D).basis.z
		if not bool(na.get("either", false)) and t0.dot(za) < (0.0 if t0 != gate_tan[ka] else 0.2):
			t0 = za
		if not bool(nb.get("either", false)) and t1.dot(zb) < (0.0 if t1 != gate_tan[kb] else 0.2):
			t1 = zb
		var q_full: PackedVector3Array = q
		var marks_here: Array = []
		for nm: Variant in nodes:
			if str((nm as Dictionary).get("type", "cp")) == "mark" and int(seg_of_slot.get(int((nm as Dictionary).get("slot", -1)), -1)) == ka:
				marks_here.append(nm)
		# Line QA r4 2026-12-22 (a gate flipped on a drawn line: 70-177 degree kinks next to the gates either side, and
		# once the flipped gate crossed backwards): every way of laying the stretch is measured the way the QA measures
		# the line and the first clean one is kept (_refit_stretch); none clean leaves a builder warning.
		# The line either side as it is shown now, where that stretch is kept: a corner where the new stretch meets it
		# is measured with it (a straight carry-on missed a hook into a gate that the kept stretch turned on from).
		var l_hint: float = maxf(float(ctx["hint"]), 0.6)
		var before: PackedVector3Array = PackedVector3Array()
		var after_pts: PackedVector3Array = PackedVector3Array()
		if by_pair and not pairs.has((sa - 1 + nr) % nr):
			before = _shown_near(na["pos"], t0, false, 0.3 * l_hint + 0.3)
		if by_pair and not pairs.has(sb):
			after_pts = _shown_near(nb["pos"], t1, true, 0.3 * l_hint + 0.3)
		var pick: Dictionary = _refit_stretch(q, t0, t1, gate_tan[ka], gate_tan[kb], tol, float(ctx["hint"]), na, nb, gate_nodes, ctx["frames"], marks_here, before, after_pts)
		var res: Dictionary = pick["res"]
		q = pick["q"]
		if bool(pick["ok"]):
			_refit_warn.erase(int(nb["slot"]))
		else:
			_refit_warn[int(nb["slot"])] = str(pick["why"])
		if not by_pair or pairs.has(sa):
			ea["h_out"] = course.handle_local(na["xf"], t0 * float(res["a0"]))
		if not by_pair or pairs.has((sb - 1 + nr) % nr):
			eb["h_in"] = course.handle_local(nb["xf"], -t1 * float(res["a1"]))
		# Each new point goes after the last route entry (gate or flag) the line has passed by then.
		var s0: float = gate_s[ka]
		var from_j: int = 0
		for mid: Variant in res["mid"]:
			var pos: Vector3 = mid[0]
			# (Where the stretch was re-laid on a turn the anchors are no points of the automatic line: the nearest one.)
			var j: int = from_j
			var j_d: float = INF
			for jj: int in range(from_j, q_full.size()):
				var dd: float = q_full[jj].distance_squared_to(pos)
				if dd < j_d:
					j_d = dd
					j = jj
					if dd <= 1e-10:
						break
			from_j = j
			var s_here: float = loop_s[mini(i0 + j, n_pts - 1)]
			var after: int = int(na["slot"])
			var best_s: float = s0
			for ni: int in nodes.size():
				var nd: Dictionary = nodes[ni]
				if str(nd.get("type", "cp")) != "mark" or int(seg_of_slot.get(int(nd.get("slot", -1)), -1)) != ka:
					continue
				var ms: float = node_s[ni]
				if ms >= best_s and ms <= s_here:
					best_s = ms
					after = int(nd["slot"])
			if not fitted.has(after):
				fitted[after] = []
			(fitted[after] as Array).append({"after": after, "pos": Game.arr3(pos), "in": Game.arr3(mid[1]), "out": Game.arr3(mid[2])})
		for slot: Variant in seg_of_slot:
			if int(seg_of_slot[slot]) == ka and (not by_pair or pairs.has(int(slot))):
				replaced[int(slot)] = true
	var old: Array = _shape()
	var out: Array = []
	for slot: int in route.size():
		if replaced.has(slot):
			out.append_array(fitted.get(slot, []))
		else:
			for sp: Variant in old:
				if sp is Dictionary and int((sp as Dictionary).get("after", -1)) == slot:
					out.append(sp)
	track["line_shape"] = out
	if _line_sel >= out.size():
		_line_sel = -1
	return true


# Re-lays only the two stretches either side of each of these passes (into it and out of it); the rest of the drawn
# line keeps its points.
# The Bezier chain a fit gives for the points q: its two ends with their handles and the anchors it added.
static func _fit_chain(q: PackedVector3Array, t0: Vector3, t1: Vector3, res: Dictionary) -> Array:
	var chain: Array = [[q[0], -t0 * float(res["a0"]), t0 * float(res["a0"])]]
	chain.append_array(res["mid"])
	chain.append([q[q.size() - 1], -t1 * float(res["a1"]), t1 * float(res["a1"])])
	return chain


# q without its points within `free0` metres (along it) after its first point and `free1` before its last one.
static func _fit_trim(q: PackedVector3Array, free0: float, free1: float) -> PackedVector3Array:
	var n: int = q.size()
	var a: int = 1
	var run: float = 0.0
	while a < n - 1 and free0 > 0.0:
		run += q[a].distance_to(q[a - 1])
		if run > free0:
			break
		a += 1
	var b: int = n - 2
	run = 0.0
	while b > a and free1 > 0.0:
		run += q[b + 1].distance_to(q[b])
		if run > free1:
			break
		b -= 1
	var out: PackedVector3Array = PackedVector3Array([q[0]])
	if b >= a:
		out.append_array(q.slice(a, b + 1))
	out.append(q[n - 1])
	return out


# Line QA r4 2026-12-22 (the drawn line after F: champs_2025 126 deg, cdra27 106, gq_2026 71 and its flipped gate flown
# backwards, io_2026 73, whoop cube 70-177): the stretch between gates a and b laid again over the automatic line q,
# leaving a along t0 and reaching b along t1 (a kept way through a gate the automatic line may now reach from
# elsewhere). The fixed 0.6-3 m of automatic line let go before such a gate meant nothing on a whoop cube and too
# little on a 5 inch hairpin, the best try was kept however bad, and nothing checked the gates. Now, in order, each
# try is measured as the QA measures the line - the sharpest turn per 0.25 m, the kink over a tenth of the scale, both
# gates crossed inside their openings the way they are flown, the flags of the stretch on their side, no frame or other
# opening crossed that the automatic line does not cross - and the first clean one is kept:
#   1. the automatic line as it is (every stretch whose ends keep the automatic line's way: as before);
#   2. its last metres before a bent gate way let go, as far as a turn of the drone's size needs for that bend;
#   3. a real turn (turn - straight - turn on a drone radius) from the kept way onto the automatic line a little on;
#   4. that turn all the way from gate to gate.
# None clean: the least bad, and a builder warning. Returns {"res", "q", "ok", "why"}.
func _refit_stretch(q: PackedVector3Array, t0: Vector3, t1: Vector3, auto0: Vector3, auto1: Vector3, tol: float, hint: float,
		na: Dictionary, nb: Dictionary, gates: Array, frames: Array, marks: Array, before: PackedVector3Array = PackedVector3Array(),
		after_pts: PackedVector3Array = PackedVector3Array()) -> Dictionary:
	var l: float = maxf(hint, 0.6)
	var ds: float = clampf(l * 0.03, 0.015, 0.1)
	var ends_ctx: Array = [before, after_pts]
	var res0: Dictionary = CurveFit.fit(q, t0, t1, tol)
	# Frames and other openings: no more crossed than the plain fit of the automatic line crosses.
	var core0: PackedVector3Array = CurveFit.dense(_fit_chain(q, t0, t1, res0), ds)
	var ref: Dictionary = {"hits": _refit_solid_hits(core0, frames), "open": _refit_openings(core0, gates, na, nb)}
	var m0: Dictionary = _refit_measure(_fit_chain(q, t0, t1, res0), hint, ds, na, nb, gates, frames, marks, ref, ends_ctx)
	var best: Dictionary = {"res": res0, "q": q, "ok": bool(m0["ok"]), "why": m0["why"]}
	if bool(m0["ok"]):
		return best
	var best_score: float = float(m0["score"])
	var length: float = _poly_len(q)
	var bend0: float = t0.angle_to(auto0) if auto0.length() > 1e-5 else 0.0
	var bend1: float = t1.angle_to(auto1) if auto1.length() > 1e-5 else 0.0
	var bent0: bool = bend0 > deg_to_rad(15.0)
	var bent1: bool = bend1 > deg_to_rad(15.0)
	# Turns of the drone's size: never under 0.28 m (the QA probe's 55 degrees per 0.25 m) nor a third of the scale.
	var radii: Array = [maxf(0.5 * l, 0.3), maxf(0.35 * l, 0.28)]
	var tries: Array = []
	if q.size() > 8 and (bent0 or bent1):
		for r: float in radii + [l]:
			var f0: float = minf(bend0 * r + 0.5 * r, length * 0.45) if bent0 else 0.0
			var f1: float = minf(bend1 * r + 0.5 * r, length * 0.45) if bent1 else 0.0
			var q2: PackedVector3Array = _fit_trim(q, f0, f1)
			if q2.size() >= 4:
				tries.append(q2)
	var ends: Array = [[bent0, bent1]] if (bent0 or bent1) else []
	for e2: Array in [[true, false], [false, true], [true, true]]:
		if not ends.has(e2):
			ends.append(e2)
	for e: Array in ends:
		for r2: float in radii:
			for d_mul: float in [1.5, 2.5, 4.0]:
				var hy: PackedVector3Array = _refit_turn_onto(q, t0, t1, r2, d_mul * r2, ds, bool(e[0]), bool(e[1]))
				if hy.size() >= 4:
					tries.append(hy)
	# A corner inside the automatic line itself (a whoop's flag turn tighter than the drone's turn): the line eased
	# round it, a little more each try, the gates' ends held.
	var rq: PackedVector3Array = CurveFit.resample(q, ds)
	for iters: int in [8, 24, 64, 160]:
		var sm: PackedVector3Array = _refit_ease(rq, iters)
		if sm.size() >= 4:
			tries.append(sm)
	# Round each flag of the stretch on its side, a drone's turn from gate to flag to gate (where the automatic line
	# itself folds round a flag tighter than a drone turns).
	if not marks.is_empty():
		for r4: float in radii:
			for room_k: float in [1.0, 1.6]:
				var via: PackedVector3Array = _refit_via_flags(q, t0, t1, marks, r4, maxf(0.25, 0.35 * l) * room_k, ds)
				if via.size() >= 4:
					tries.append(via)
	for r3: float in radii:
		var whole: PackedVector3Array = CurveFit.turn_path(q[0], t0, q[q.size() - 1], t1, r3, ds)
		if whole.size() >= 2:
			whole.append(q[q.size() - 1])
			tries.append(whole)
	var dbg: Array = ["slot %d: bend %.0f/%.0f len %.1f base %.0f (%s)" % [int(nb.get("slot", -1)), rad_to_deg(bend0), rad_to_deg(bend1), length, best_score, m0["why"]]]
	for qt: PackedVector3Array in tries:
		var res: Dictionary = CurveFit.fit(qt, t0, t1, tol)
		var m: Dictionary = _refit_measure(_fit_chain(qt, t0, t1, res), hint, ds, na, nb, gates, frames, marks, ref, ends_ctx)
		dbg.append("%.0f(%s)" % [float(m["score"]), m["why"]])
		if float(m["score"]) < best_score - 1e-3:
			best_score = float(m["score"])
			best = {"res": res, "q": qt, "ok": bool(m["ok"]), "why": m["why"]}
		if bool(m["ok"]):
			break
	if not bool(best["ok"]):
		refit_debug.append(" | ".join(dbg))
	return best


# q with the automatic line's start (and/or end) replaced by a drone's turn on radius r from the kept way onto the
# automatic line about `reach` metres along it.
func _refit_turn_onto(q: PackedVector3Array, t0: Vector3, t1: Vector3, r: float, reach: float, ds: float, at0: bool, at1: bool) -> PackedVector3Array:
	var n: int = q.size()
	if n < 6:
		return PackedVector3Array()
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(n)
	cum[0] = 0.0
	for i: int in range(1, n):
		cum[i] = cum[i - 1] + q[i].distance_to(q[i - 1])
	var total: float = cum[n - 1]
	var a: int = 0
	var b: int = n - 1
	if at0:
		while a < n - 3 and cum[a] < minf(reach, total * (0.45 if at1 else 0.8)):
			a += 1
	if at1:
		while b > a + 2 and total - cum[b] < minf(reach, total * (0.45 if at0 else 0.8)):
			b -= 1
	if b - a < 2:
		return PackedVector3Array()
	var out: PackedVector3Array = PackedVector3Array()
	if at0 and a > 0:
		var ta: Vector3 = q[mini(a + 2, n - 1)] - q[maxi(a - 2, 0)]
		var head: PackedVector3Array = CurveFit.turn_path(q[0], t0, q[a], ta, r, ds)
		if head.size() < 2 or _poly_len(head) > reach * 3.0 + TAU * r:
			return PackedVector3Array()
		out.append_array(head)
	else:
		a = 0
	out.append_array(q.slice(a, b + 1 if not (at1 and b < n - 1) else b))
	if at1 and b < n - 1:
		var tb: Vector3 = q[mini(b + 2, n - 1)] - q[maxi(b - 2, 0)]
		var tail: PackedVector3Array = CurveFit.turn_path(q[b], tb, q[n - 1], t1, r, ds)
		if tail.size() < 2 or _poly_len(tail) > reach * 3.0 + TAU * r:
			return PackedVector3Array()
		out.append_array(tail)
		out.append(q[n - 1])
	return out


# Up to `length` metres of the line shown now leaving `at` along t (ahead) or arriving there along t (not ahead): the
# pass of that gate flown that way, nearest to its centre (start / end point excluded).
func _shown_near(at: Vector3, t: Vector3, ahead: bool, length: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var pts: PackedVector3Array = main.course.guide.get("loop_points")
	var n: int = pts.size()
	if n < 8:
		return out
	var m: int = n - 1          # the closing point repeats the first
	var best: int = -1
	var best_d: float = 0.05
	for i: int in m:
		var d: float = pts[i].distance_to(at)
		if d < best_d:
			var tan: Vector3 = pts[(i + 1) % m] - pts[(i - 1 + m) % m]
			if tan.dot(t) > 0.0:
				best_d = d
				best = i
	if best < 0:
		return out
	var run: float = 0.0
	var k: int = best
	var steps: Array = []
	while run < length and steps.size() < m:
		var nk: int = (k + 1) % m if ahead else (k - 1 + m) % m
		run += pts[nk].distance_to(pts[k])
		steps.append(pts[nk])
		k = nk
	if not ahead:
		steps.reverse()
	for p: Variant in steps:
		out.append(p)
	return out


# From gate to gate through a point beside each flag (on its side, `room` off its pole, flown round it), each piece a
# drone's turn of radius r; empty when a piece cannot be laid.
func _refit_via_flags(q: PackedVector3Array, t0: Vector3, t1: Vector3, marks: Array, r: float, room: float, ds: float) -> PackedVector3Array:
	var ways: Array = [[q[0], t0, 0]]
	for mk: Dictionary in marks:
		var pole: Vector3 = mk["pos"]
		var best: int = -1
		var best_d: float = INF
		for i: int in q.size():
			var d: float = Vector2(q[i].x - pole.x, q[i].z - pole.z).length()
			if d < best_d:
				best_d = d
				best = i
		if best <= 0 or best >= q.size() - 1:
			return PackedVector3Array()
		var w: Vector3 = q[best] - pole
		w.y = 0.0
		var tan_q: Vector3 = q[mini(best + 3, q.size() - 1)] - q[maxi(best - 3, 0)]
		tan_q.y = 0.0
		var left: bool = str(mk.get("side", "left")) == "left"
		if w.length() < 1e-3:
			w = (Vector3.UP.cross(tan_q) * (-1.0 if left else 1.0)) if tan_q.length() > 1e-4 else Vector3.RIGHT
		w = w.normalized()
		# The flag stays on its side: the point beside it is on the other side of the pole from the flag's side.
		var heading: Vector3 = Vector3.UP.cross(w) * (1.0 if left else -1.0)
		if tan_q.length() > 1e-4 and heading.dot(tan_q) < 0.0:
			w = -w
			heading = -heading
		ways.append([Vector3(pole.x, q[best].y, pole.z) + w * room, heading, best])
	ways.append([q[q.size() - 1], t1, q.size() - 1])
	var out: PackedVector3Array = PackedVector3Array()
	for k: int in ways.size() - 1:
		if int(ways[k + 1][2]) <= int(ways[k][2]) and k + 1 < ways.size() - 1:
			return PackedVector3Array()
		var piece: PackedVector3Array = CurveFit.turn_path(ways[k][0], ways[k][1], ways[k + 1][0], ways[k + 1][1], r, ds)
		if piece.size() < 2:
			return PackedVector3Array()
		out.append_array(piece)
	out.append(q[q.size() - 1])
	return out


# p relaxed `iters` times (each point half way to the middle of its neighbours), its first and last three held.
static func _refit_ease(p: PackedVector3Array, iters: int) -> PackedVector3Array:
	var n: int = p.size()
	if n < 8:
		return PackedVector3Array()
	var a: PackedVector3Array = p.duplicate()
	var b: PackedVector3Array = p.duplicate()
	for it: int in iters:
		for i: int in range(3, n - 3):
			b[i] = a[i] + ((a[i - 1] + a[i + 1]) * 0.5 - a[i]) * 0.5
		for i2: int in range(3, n - 3):
			a[i2] = b[i2]
	return a


static func _poly_len(p: PackedVector3Array) -> float:
	var t: float = 0.0
	for i: int in range(1, p.size()):
		t += p[i].distance_to(p[i - 1])
	return t


# How a laid stretch (its Bezier chain) measures up: {"score" (lower is better), "ok", "why"}.
func _refit_measure(chain: Array, hint: float, ds: float, na: Dictionary, nb: Dictionary, gates: Array, frames: Array, marks: Array, ref: Dictionary, ends_ctx: Array = []) -> Dictionary:
	var l: float = maxf(hint, 0.6)
	# The QA probe's measure (per 0.25 m) and the QA metric's (over a tenth of the scale), carried past both ends - along
	# the kept line there, else straight on.
	var core: PackedVector3Array = CurveFit.dense(chain, ds)
	var poly: PackedVector3Array = CurveFit.dense(chain, ds, 0.3 * l)
	if ends_ctx.size() == 2 and ((ends_ctx[0] as PackedVector3Array).size() > 1 or (ends_ctx[1] as PackedVector3Array).size() > 1):
		var pre: PackedVector3Array = ends_ctx[0]
		var post: PackedVector3Array = ends_ctx[1]
		var t0e: Vector3 = (chain[0][2] as Vector3).normalized()
		var t1e: Vector3 = -(chain[chain.size() - 1][1] as Vector3).normalized()
		var joined: PackedVector3Array = PackedVector3Array()
		if pre.size() > 1:
			joined.append_array(pre)
		else:
			joined.append(core[0] - t0e * 0.3 * l)
		joined.append_array(core)
		if post.size() > 1:
			joined.append_array(post)
		else:
			joined.append(core[core.size() - 1] + t1e * 0.3 * l)
		poly = CurveFit.resample(joined, ds)
	var step_at: Vector2 = CurveFit.step_worst(poly, 0.25)
	var step_deg: float = step_at.x
	var span_deg: float = CurveFit.kink(poly, ds, 0.1 * l)
	var why: Array = []
	var score: float = maxf(step_deg - 45.0, 0.0) * 2.0 + maxf(span_deg - 30.0, 0.0)
	if step_deg > REFIT_KINK_DEG:
		why.append("a %.0f° kink" % step_deg + ("" if refit_debug_off else " at %.2f" % step_at.y))
	elif span_deg > 40.0:
		why.append("a %.0f° kink" % span_deg)
	for g: Dictionary in [na, nb]:
		var c: Vector2i = _refit_cross(poly, g)
		if c.x < 1:
			score += 1000.0
			why.append("gate %d not flown through" % (int(g.get("slot", -1)) + 1))
	for mk: Dictionary in marks:
		var side_ok: int = _refit_flag_ok(core, mk)
		if side_ok < 0:
			score += 500.0
			why.append("flag %d on the wrong side" % (int(mk.get("slot", -1)) + 1))
	var hits: int = _refit_solid_hits(core, frames)
	if hits > int(ref["hits"]):
		score += 200.0 * float(hits - int(ref["hits"]))
		why.append("through a frame")
	var opens: Dictionary = _refit_openings(core, gates, na, nb)
	var base_open: Dictionary = ref["open"]
	for key: Variant in opens:
		if int(opens[key]) > int(base_open.get(key, 0)):
			score += 200.0
			why.append("through another gate")
			break
	return {"score": score, "ok": why.is_empty(), "why": ", ".join(why)}


# Crossings of a gate's opening (inside 92 % of it, as the QA probe counts): x = the way it is flown, y = backwards.
static func _refit_cross(poly: PackedVector3Array, g: Dictionary) -> Vector2i:
	var xf: Transform3D = g["xf"]
	var half: Vector2 = (g.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
	var z: Vector3 = xf.basis.z.normalized()
	var out: Vector2i = Vector2i.ZERO
	for i: int in range(1, poly.size()):
		var da: float = (poly[i - 1] - xf.origin).dot(z)
		var db: float = (poly[i] - xf.origin).dot(z)
		var fwd: bool = da < 0.0 and db >= 0.0
		var back: bool = da >= 0.0 and db < 0.0
		if not fwd and not back:
			continue
		var t: float = da / (da - db) if absf(da - db) > 1e-9 else 0.0
		var c: Vector3 = poly[i - 1].lerp(poly[i], t) - xf.origin
		if absf(c.dot(xf.basis.x.normalized())) < half.x * 0.92 and absf(c.dot(xf.basis.y.normalized())) < half.y * 0.92:
			if fwd:
				out.x += 1
			else:
				out.y += 1
	if bool(g.get("either", false)):
		out.x += out.y
	return out


# A flag between the stretch's gates: 1 = passed on its side clear of the pole, -1 = not, 0 = not near (no verdict).
static func _refit_flag_ok(poly: PackedVector3Array, mk: Dictionary) -> int:
	var pole: Vector3 = mk["pos"]
	var best: int = -1
	var best_d: float = INF
	for i: int in poly.size():
		var d: float = Vector2(poly[i].x - pole.x, poly[i].z - pole.z).length()
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or best_d > 6.0:
		return 0
	var tan: Vector3 = poly[mini(best + 2, poly.size() - 1)] - poly[maxi(best - 2, 0)]
	tan.y = 0.0
	if tan.length() < 1e-6:
		return 0
	var to_pole: Vector3 = pole - poly[best]
	to_pole.y = 0.0
	var left: bool = Vector3.UP.cross(tan.normalized()).dot(to_pole) > 0.0
	if (str(mk.get("side", "left")) == "left") != left or best_d <= 0.15:
		return -1
	return 1


# Crossings of a frame's solid part (outside every opening) by a stretch.
static func _refit_solid_hits(poly: PackedVector3Array, frames: Array) -> int:
	var hits: int = 0
	for f: Variant in frames:
		var fd: Dictionary = f
		if fd.has("pole") or not fd.has("xf"):
			continue
		var inv: Transform3D = (fd["xf"] as Transform3D).affine_inverse()
		var box: AABB = fd["box"]
		var holes: Array = fd.get("holes", [])
		for i: int in poly.size() - 1:
			var a: Vector3 = inv * poly[i]
			var b: Vector3 = inv * poly[i + 1]
			if (a.z > 0.0) == (b.z > 0.0) or absf(a.z - b.z) < 1e-6:
				continue
			var t: float = a.z / (a.z - b.z)
			var x: float = lerpf(a.x, b.x, t)
			var y: float = lerpf(a.y, b.y, t)
			if x < box.position.x - 0.05 or x > box.end.x + 0.05 or y < box.position.y or y > box.end.y + 0.05:
				continue
			var inside: bool = false
			for h: Variant in holes:
				var hh: Array = h
				if absf(x - float(hh[0])) <= float(hh[2]) and absf(y - float(hh[1])) <= float(hh[3]):
					inside = true
			if not inside:
				hits += 1
	return hits


# Crossings (either way, inside the opening) of every other gate of the race order: opening centre -> count.
static func _refit_openings(poly: PackedVector3Array, gates: Array, na: Dictionary, nb: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var pa: Vector3 = na["pos"]
	var pb: Vector3 = nb["pos"]
	for g: Dictionary in gates:
		var at: Vector3 = g["pos"]
		if at.distance_to(pa) < 0.05 or at.distance_to(pb) < 0.05:
			continue
		var c: Vector2i = _refit_cross(poly, g.merged({"either": false}, true))
		var key: String = str(at.snapped(Vector3.ONE * 0.01))
		out[key] = int(out.get(key, 0)) + c.x + c.y
	return out

func _curve_fit_around(slots: Array) -> void:
	var n: int = _route().size()
	if n == 0:
		return
	var pairs: Dictionary = {}
	var changed: Dictionary = {}
	for s: Variant in slots:
		pairs[(int(s) - 1 + n) % n] = true
		pairs[int(s) % n] = true
		changed[int(s)] = true
	_curve_fit([], 0, pairs, changed)


func _index_at_s(loop_s: PackedFloat32Array, s: float) -> int:
	for i: int in loop_s.size():
		if loop_s[i] >= s - 1e-4:
			return i
	return loop_s.size() - 1


# After an edit in drawn mode: passes that have no handles yet (new gates) and route entries that were not there
# before (new gates and flags) get their stretches laid over the automatic line.
# Only the stretches that are new (two entries that were not next to each other before, or a piece moved well
# away) are laid over the automatic line; every other stretch keeps its points and handles (owner 2026-12-18:
# "only edits the curve coming to it from the last gate and not all the way").
func _curve_sync(remapped: Dictionary = {}) -> void:
	var fresh: Dictionary = (remapped.get("fresh", {}) as Dictionary).duplicate()
	var changed: Dictionary = (remapped.get("changed", {}) as Dictionary).duplicate()
	var route: Array = _route()
	var n: int = route.size()
	for slot: int in n:
		var entry: Variant = route[slot]
		if not (entry is Dictionary) or (entry as Dictionary).has("mark") or Course.is_off(entry):
			continue
		if not ((entry as Dictionary).get("h_in") is Array and (entry as Dictionary).get("h_out") is Array):
			fresh[slot] = true
			fresh[(slot - 1 + n) % n] = true
			changed[slot] = true
	if not fresh.is_empty():
		_curve_fit([], 0, fresh, changed)


# The selected point of the drawn line (a shaping point or a gate crossing): {"gate", "pos", "in", "out"} with the
# handles as offsets in world space; {} when nothing is selected.
func _sel_anchor() -> Dictionary:
	var built: Dictionary = {}
	for a: Variant in main.course.guide.get("curve_anchors"):
		var ad: Dictionary = a
		if (_line_gate >= 0 and bool(ad.get("cp", false)) and int(ad.get("slot", -1)) == _line_gate) \
				or (_line_sel >= 0 and not bool(ad.get("cp", false)) and int(ad.get("shape", -1)) == _line_sel):
			built = ad
			break
	if _line_gate >= 0 and _line_gate < _route().size():
		var entry: Dictionary = _route()[_line_gate]
		var frame: Dictionary = main.course.checkpoint_frame(entry)
		if frame.is_empty():
			return {}
		var h_in: Variant = main.course.handle_world(frame["xf"], entry.get("h_in"))
		var h_out: Variant = main.course.handle_world(frame["xf"], entry.get("h_out"))
		return {"gate": true, "pos": frame["pos"],
				"in": h_in if h_in is Vector3 else built.get("in", -(frame["dir"] as Vector3)),
				"out": h_out if h_out is Vector3 else built.get("out", frame["dir"])}
	var shape: Array = _shape()
	if _line_sel >= 0 and _line_sel < shape.size():
		var sp: Dictionary = shape[_line_sel]
		var at: Vector3 = Game.vec3(sp.get("pos"))
		var t: Vector3 = _line_heading_at(at)
		return {"gate": false, "pos": at,
				"in": Game.vec3(sp["in"]) if sp.get("in") is Array else built.get("in", -t),
				"out": Game.vec3(sp["out"]) if sp.get("out") is Array else built.get("out", t)}
	return {}


func _set_sel_handles(h_in: Vector3, h_out: Vector3) -> void:
	if _line_gate >= 0 and _line_gate < _route().size():
		var entry: Dictionary = _route()[_line_gate]
		var frame: Dictionary = main.course.checkpoint_frame(entry)
		if not frame.is_empty():
			entry["h_in"] = main.course.handle_local(frame["xf"], h_in)
			entry["h_out"] = main.course.handle_local(frame["xf"], h_out)
		return
	var shape: Array = _shape()
	if _line_sel >= 0 and _line_sel < shape.size():
		shape[_line_sel]["in"] = Game.arr3(h_in)
		shape[_line_sel]["out"] = Game.arr3(h_out)


# One handle of a point of the built line (an entry of guide.curve_anchors), written into the track.
func _anchor_set(a: Dictionary, which: String, v: Vector3) -> void:
	if bool(a.get("cp", false)):
		var slot: int = int(a.get("slot", -1))
		if slot < 0 or slot >= _route().size():
			return
		var frame: Dictionary = main.course.checkpoint_frame(_route()[slot])
		if not frame.is_empty():
			_route()[slot]["h_" + which] = main.course.handle_local(frame["xf"], v)
		return
	var k: int = int(a.get("shape", -1))
	if k >= 0 and k < _shape().size():
		_shape()[k][which] = Game.arr3(v)


# A new point on the drawn line at loop point i, splitting the curve there so its shape does not change:
# {"pos", "in", "out"} with the neighbours' handles shortened to match, or {} when i is not on a drawn stretch.
func _curve_split_at(i: int) -> Dictionary:
	var anchors: Array = main.course.guide.get("curve_anchors")
	var n_pts: int = (main.course.guide.get("loop_points") as PackedVector3Array).size()
	if anchors.size() < 2:
		return {}
	var ka: int = -1
	for k: int in anchors.size():
		if int(anchors[k]["i"]) <= i:
			ka = k
	if ka < 0:
		return {}
	var kb: int = (ka + 1) % anchors.size()
	var ia: int = int(anchors[ka]["i"])
	var ib: int = n_pts - 1 if kb == 0 else int(anchors[kb]["i"])
	if ib <= ia:
		return {}
	var a: Dictionary = anchors[ka]
	var b: Dictionary = anchors[kb]
	var t: float = clampf(float(i - ia) / float(ib - ia), 0.02, 0.98)
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	var parts: Array = CurveFit.split(pa, pa + (a["out"] as Vector3), pb + (b["in"] as Vector3), pb, t)
	var mid: Vector3 = parts[2]
	_anchor_set(a, "in", a["in"])
	_anchor_set(a, "out", (parts[0] as Vector3) - pa)
	_anchor_set(b, "in", (parts[4] as Vector3) - pb)
	_anchor_set(b, "out", b["out"])
	return {"pos": Game.arr3(mid), "in": Game.arr3((parts[1] as Vector3) - mid), "out": Game.arr3((parts[3] as Vector3) - mid)}


func _line_handle_at_pointer() -> String:
	var an: Dictionary = _sel_anchor()
	if an.is_empty():
		return ""
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: String = ""
	var best_d: float = HANDLE_PIXELS
	for which: String in ["in", "out"]:
		var tip: Vector3 = (an["pos"] as Vector3) + (an[which] as Vector3)
		if overview.is_behind(tip):
			continue
		var d: float = mouse.distance_to(overview.unproject(tip))
		if d < best_d:
			best_d = d
			best = which
	# Zoomed out, a short handle's tip sits on its point: the point itself wins when it is nearer.
	if best != "" and not overview.is_behind(an["pos"]) and mouse.distance_to(overview.unproject(an["pos"])) <= best_d:
		return ""
	return best


func _line_gate_at_pointer() -> int:
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var best: int = -1
	var best_d: float = HANDLE_PIXELS
	for a: Variant in main.course.guide.get("curve_anchors"):
		if not bool((a as Dictionary).get("cp", false)) or overview.is_behind(a["pos"]):
			continue
		var d: float = mouse.distance_to(overview.unproject(a["pos"]))
		if d < best_d:
			best_d = d
			best = int(a["slot"])
	return best


func _line_handle_update() -> void:
	var an: Dictionary = _sel_anchor()
	if an.is_empty():
		_line_drag = {}
		return
	if not bool(_line_drag.get("moved", false)):
		if main.overview.pointer().distance_to(_line_drag["mouse"]) <= DRAG_START_PIXELS:
			return
		_line_drag["moved"] = true
	var which: String = str(_line_drag["handle"])
	var other: String = "out" if which == "in" else "in"
	var at: Vector3 = an["pos"]
	var tip: Vector3 = at + (an[which] as Vector3)
	var target: Vector3 = tip
	if Input.is_key_pressed(KEY_SHIFT):
		# Height: along a vertical plane through the handle, facing the camera.
		var ray: Array = main.overview.ray(main.overview.pointer())
		var o: Vector3 = ray[0]
		var d: Vector3 = ray[1]
		var nrm: Vector3 = Vector3(d.x, 0.0, d.z)
		if nrm.length() < 1e-3:
			return
		nrm = nrm.normalized()
		var den: float = d.dot(nrm)
		if absf(den) < 1e-4:
			return
		target = Vector3(tip.x, (o + d * ((tip - o).dot(nrm) / den)).y, tip.z)
	else:
		target = _plane_hit(tip.y)
		target.y = tip.y
	var v: Vector3 = target - at
	if v.length() < 0.02:
		return
	var ov: Vector3 = an[other]
	if not Input.is_key_pressed(KEY_ALT):
		# The other handle stays in line, so the curve runs smoothly through the point.
		ov = -v.normalized() * maxf(ov.length(), 0.02)
	if which == "in":
		_set_sel_handles(v, ov)
	else:
		_set_sel_handles(ov, v)
	_refresh_line_marks()
	var now: int = Time.get_ticks_msec()
	if now - _line_built_ms > 120:
		_line_built_ms = now
		main.course.refresh_route()


func _line_square_gate() -> void:
	var an: Dictionary = _sel_anchor()
	if an.is_empty() or not bool(an.get("gate", false)):
		return
	var frame: Dictionary = main.course.checkpoint_frame(_route()[_line_gate])
	var dir: Vector3 = frame["dir"]
	# Either-way passes keep the way they are flown.
	if (an["out"] as Vector3).dot(dir) < 0.0:
		dir = -dir
	_set_sel_handles(-dir * maxf((an["in"] as Vector3).length(), 0.05), dir * maxf((an["out"] as Vector3).length(), 0.05))
	_set_status("Handles square to the gate")
	_after_edit(false)


func _line_smooth_point() -> void:
	var an: Dictionary = _sel_anchor()
	if an.is_empty():
		return
	var h_in: Vector3 = an["in"]
	var h_out: Vector3 = an["out"]
	var t: Vector3 = h_out.normalized() - h_in.normalized()
	if t.length() < 1e-4:
		return
	t = t.normalized()
	_set_sel_handles(-t * h_in.length(), t * h_out.length())
	_set_status("Point smoothed")
	_after_edit(false)


# Loop left / right on the drawn line: four quarter arcs round a circle beside the point (Bezier circle handles),
# from the point back to it, so the line runs round once and carries on the way it came.
func _curve_make_loop(left: bool, heading: Vector3) -> void:
	var shape: Array = _shape()
	var sp: Dictionary = shape[_line_sel]
	var at: Vector3 = Game.vec3(sp.get("pos"))
	var an: Dictionary = _sel_anchor()
	var t: Vector3 = heading
	if not an.is_empty():
		var flat: Vector3 = (an["out"] as Vector3) - (an["in"] as Vector3)
		flat.y = 0.0
		if flat.length() > 1e-4:
			t = flat.normalized()
	var side: Vector3 = Vector3.UP.cross(t) * (1.0 if left else -1.0)
	var radius: float = clampf(main.course.scale_hint() * 0.9, 0.25, 3.0)
	var centre: Vector3 = at + side * radius
	var start: Vector3 = at - centre
	var k_len: float = radius * 0.5523
	var id: String = "L%d" % Time.get_ticks_usec()
	var points: Array = []
	for q_i: int in 5:
		var ang: float = deg_to_rad(90.0 * float(q_i)) * (1.0 if left else -1.0)
		var off: Vector3 = start.rotated(Vector3.UP, ang)
		var p: Vector3 = centre + off
		p.y = at.y
		var tan: Vector3 = Vector3.UP.cross(off).normalized() * (1.0 if left else -1.0)
		var h_in: Vector3 = -tan * k_len
		var h_out: Vector3 = tan * k_len
		if q_i == 0 and not an.is_empty():
			h_in = an["in"]
		if q_i == 4 and not an.is_empty():
			h_out = an["out"]
		points.append({"after": int(sp.get("after", 0)), "pos": Game.arr3(p), "loop": id, "c": Game.arr3(centre), "in": Game.arr3(h_in), "out": Game.arr3(h_out)})
	shape.remove_at(_line_sel)
	for k: int in points.size():
		shape.insert(_line_sel + k, points[k])
	_set_status("Loop %s added: Loop size changes it, Ctrl + drag moves it" % ("left" if left else "right"))
	_after_edit(false)


# The route or the pieces changed (gates reordered, added, removed, moved, flipped). The line is kept stretch by
# stretch - a stretch runs from one route entry to the next: while those two are still next to each other in the
# order it keeps its points and handles; a stretch that is gone is put aside, and comes back as it was when the same
# two are put together again (owner 2026-12-18: switching the order left the line stretched and jagged, and switching
# back did not bring it back). Returns {"fresh": slots whose stretch to the next entry is new, "changed": slots whose
# pass is new, flipped or moved well away}.
func _remap_line_shape() -> Dictionary:
	var out: Dictionary = {"fresh": {}, "changed": {}}
	if _remap_skip:
		# The edit laid the points out for the new order itself (a point merged into a gate or flag).
		_remap_skip = false
		return out
	if _history_at < 0 or _history_at >= _history.size():
		return out
	var prev: Dictionary = _history[_history_at]
	var old_route: Array = prev.get("route", [])
	var old_items: Array = prev.get("items", [])
	var route: Array = _route()
	var items: Array = _items()
	if old_route == route and old_items == items:
		return out
	var item_of: Dictionary = _item_map(old_items, items)
	var far: float = maxf(main.course.scale_hint() * 0.5, 0.75)
	var moved: Dictionary = {}
	for i: Variant in item_of:
		var j: int = int(item_of[i])
		if Game.vec3((old_items[int(i)] as Dictionary).get("pos")).distance_to(Game.vec3((items[j] as Dictionary).get("pos"))) > far:
			moved[j] = true
	var old_ids: Array = []
	for entry: Variant in old_route:
		old_ids.append(_entry_id(entry, item_of))
	var new_ids: Array = []
	for entry: Variant in route:
		new_ids.append(_entry_id(entry, null))
	var n: int = route.size()
	for slot: int in n:
		if not old_ids.has(new_ids[slot]) or moved.has(int((route[slot] as Dictionary).get("item", -1))):
			out["changed"][slot] = true
	var old_segs: Array = _segments_of(old_route, old_ids)
	var new_segs: Array = _segments_of(route, new_ids)
	var same: bool = old_segs.size() == new_segs.size()
	if same:
		for s: int in new_segs.size():
			same = same and str(old_segs[s]["key"]) == str(new_segs[s]["key"])
	# An automatic line only keeps its shaping points (the built-in tracks' flag turns): they follow their stretch
	# to its new slots, and stay where they are when a gate moves. Nothing of it is stashed - its (pointless,
	# handle-only) stretches would come back over a drawn line later. (Before, they kept their old slot numbers:
	# reordering or deleting left them on the wrong stretch, and the line went off to them past other gates.)
	var drawn: bool = main.course.curve_on()
	if not drawn and _shape().is_empty():
		return out
	if same and (moved.is_empty() or not drawn):
		return out
	# The stretches as they were - gate to gate, the flags between included (a flag is no point of the drawn curve,
	# so the bend round it belongs to the whole stretch) - each with its points and the handles at its two gates.
	var n_old: int = old_route.size()
	var groups: Dictionary = {}
	for s: int in n_old:
		var sg: Dictionary = old_segs[s]
		var key: String = sg["key"]
		if groups.has(key) or int(sg["start"]) != s:
			continue
		var ea: Dictionary = old_route[int(sg["start"])]
		var eb: Dictionary = old_route[int(sg["end"])]
		var ends: Array = []
		for k2: int in int(sg["len"]) + 1:
			ends.append(_item_pos(old_items, int((old_route[(s + k2) % n_old] as Dictionary).get("item", -1))))
		groups[key] = {"points": [], "h_out": ea.get("h_out"), "h_in": eb.get("h_in"), "ends": ends}
	for sp: Variant in _shape():
		var after: int = int((sp as Dictionary).get("after", -1))
		if after >= 0 and after < n_old:
			var sg2: Dictionary = old_segs[after]
			if groups.has(str(sg2["key"])):
				var c0: Dictionary = (sp as Dictionary).duplicate(true)
				c0["rel"] = (after - int(sg2["start"]) + n_old) % n_old
				(groups[str(sg2["key"])]["points"] as Array).append(c0)
	if drawn:
		for key: Variant in groups:
			_line_stash[key] = groups[key]
	var keep: Array = []
	var state: Array = []
	state.resize(n)
	state.fill("fresh")
	for s: int in n:
		var sg3: Dictionary = new_segs[s]
		if int(sg3["start"]) != s:
			continue
		var key3: String = sg3["key"]
		var span: int = int(sg3["len"])
		var slots: Array = []
		var moved_here: bool = false
		for k3: int in span + 1:
			var e3: Dictionary = route[(s + k3) % n]
			moved_here = moved_here or moved.has(int(e3.get("item", -1)))
			if k3 < span:
				slots.append((s + k3) % n)
		var from_old: bool = groups.has(key3)
		var st: Variant = groups[key3] if from_old else (_line_stash.get(key3) if drawn else null)
		var fits: bool = st is Dictionary and (from_old or _stash_fits(st, route, s, span, far))
		if (moved_here and drawn) or not fits:
			for sl: Variant in slots:
				out["fresh"][int(sl)] = true
			continue
		for sp2: Variant in st["points"]:
			var c: Dictionary = (sp2 as Dictionary).duplicate(true)
			c["after"] = (s + int(c.get("rel", 0))) % n
			c.erase("rel")
			keep.append(c)
		var ea2: Dictionary = route[s]
		var eb2: Dictionary = route[(s + span) % n]
		if not from_old:
			if st["h_out"] is Array:
				ea2["h_out"] = (st["h_out"] as Array).duplicate()
			if st["h_in"] is Array:
				eb2["h_in"] = (st["h_in"] as Array).duplicate()
		for sl2: Variant in slots:
			state[int(sl2)] = "kept" if from_old else "back"
	# In route order, each stretch's points in their own order (the line is built from them as they come).
	var by_slot: Dictionary = {}
	for c2: Dictionary in keep:
		if not by_slot.has(int(c2["after"])):
			by_slot[int(c2["after"])] = []
		(by_slot[int(c2["after"])] as Array).append(c2)
	keep = []
	for s4: int in n:
		keep.append_array(by_slot.get(s4, []))
	# A gate between a kept stretch and one brought back: the brought-back handle lines up with the kept one, so the
	# line does not kink in the gate.
	for g: int in n:
		var e: Dictionary = route[g]
		if e.has("mark") or not (e.get("h_in") is Array and e.get("h_out") is Array):
			continue
		var s_in: String = state[(g - 1 + n) % n]
		var s_out: String = state[g]
		if s_in != "back" and s_out != "back":
			continue
		var hi: Vector3 = Game.vec3(e["h_in"])
		var ho: Vector3 = Game.vec3(e["h_out"])
		if hi.length() < 1e-4 or ho.length() < 1e-4:
			continue
		var d: Vector3
		if s_in == "kept":
			d = -hi.normalized()
		elif s_out == "kept":
			d = ho.normalized()
		elif s_in == "back" and s_out == "back":
			d = (ho.normalized() - hi.normalized()).normalized()
		else:
			continue
		if d.length() < 1e-4:
			continue
		e["h_in"] = Game.arr3(-d * hi.length())
		e["h_out"] = Game.arr3(d * ho.length())
	track["line_shape"] = keep
	_line_sel = -1
	_line_multi.clear()
	return out


# The race order cut into the drawn line's stretches: gate to gate (a connected gate is a point of the drawn curve;
# flags and disconnected gates are not). Per slot: {"key" (the ids from the stretch's first gate to its last), "start"
# (slot of its first gate), "end", "len" (slots from start to end)}. With no gate the whole lap is one stretch.
static func _segments_of(route: Array, ids: Array) -> Array:
	var n: int = route.size()
	var out: Array = []
	if n == 0:
		return out
	var anchor: Array = []
	for s: int in n:
		var e: Variant = route[s]
		anchor.append(e is Dictionary and not (e as Dictionary).has("mark") and not Course.is_off(e))
	var any: bool = anchor.has(true)
	for s: int in n:
		var start: int = s
		if any:
			while not bool(anchor[start]):
				start = (start - 1 + n) % n
		else:
			start = 0
		var span: int = n
		if any:
			for k: int in range(1, n + 1):
				if bool(anchor[(start + k) % n]):
					span = k
					break
		var parts: Array = []
		for k2: int in span + 1:
			parts.append(str(ids[(start + k2) % n]))
		out.append({"key": ">".join(parts), "start": start, "end": (start + span) % n, "len": span})
	# The same stretch flown more than once a lap (A B A B) is a stretch per time: numbered in order, so their points
	# are kept apart (one key for both gave each of them the points of all, doubling the line at every edit).
	var count: Dictionary = {}
	var uniq: Dictionary = {}
	for s2: int in n:
		var sg: Dictionary = out[s2]
		if int(sg["start"]) == s2:
			var k3: String = sg["key"]
			var c: int = int(count.get(k3, 0))
			count[k3] = c + 1
			uniq[s2] = k3 if c == 0 else "%s#%d" % [k3, c]
	for s3: int in n:
		out[s3]["key"] = str(uniq.get(int(out[s3]["start"]), out[s3]["key"]))
	return out


# Old item index -> new one across an edit: the same list when its length did not change (a move, a turn), else
# matched by place (pieces added or taken away).
static func _item_map(old_items: Array, items: Array) -> Dictionary:
	var out: Dictionary = {}
	if old_items.size() == items.size():
		for i: int in items.size():
			out[i] = i
		return out
	var where: Dictionary = {}
	for j: int in items.size():
		var key: String = str(Game.vec3((items[j] as Dictionary).get("pos")).snapped(Vector3.ONE * 0.01))
		if not where.has(key):
			where[key] = j
	for i: int in old_items.size():
		var key2: String = str(Game.vec3((old_items[i] as Dictionary).get("pos")).snapped(Vector3.ONE * 0.01))
		if where.has(key2):
			out[i] = where[key2]
	return out


# A route entry by what it is (piece, opening, direction, flag side); item_of maps an older item numbering.
static func _entry_id(entry: Variant, item_of: Variant) -> String:
	if not (entry is Dictionary):
		return "?"
	var e: Dictionary = entry
	var i: int = int(e.get("item", -1))
	if item_of is Dictionary:
		i = int((item_of as Dictionary).get(i, -100000 - i))
	var id: String = "%d|%d|%s|%s" % [i, int(e.get("opening", 0)), str(bool(e.get("flip", false))), str(e.get("mark", ""))]
	# A structure's passes all name the same piece and opening 0: the plane tells them apart (without it every
	# stretch of a RaceGOW track had one key, each got the points of all, and they multiplied at every edit).
	if e.get("plane") is Dictionary:
		id += "|" + str((e["plane"] as Dictionary).get("center", "")) + str((e["plane"] as Dictionary).get("normal", ""))
	return id


static func _item_pos(items: Array, i: int) -> Vector3:
	if i < 0 or i >= items.size():
		return Vector3.INF
	return Game.vec3((items[i] as Dictionary).get("pos"))


# A put-aside stretch only comes back while its gates and flags still stand where they stood.
func _stash_fits(st: Dictionary, route: Array, start: int, span: int, far: float) -> bool:
	var ends: Array = st.get("ends", [])
	if ends.size() != span + 1:
		return false
	var items: Array = _items()
	for k: int in span + 1:
		var e: Dictionary = route[(start + k) % route.size()]
		if _item_pos(items, int(e.get("item", -1))).distance_to(ends[k]) > far:
			return false
	return true


# The way the line runs through a gate that a stretch on its other side keeps (or that is the same pass as before):
# start = leaving it, else arriving at it. null: none to keep.
func _kept_dir(xf: Transform3D, e: Dictionary, other_kept: bool, same_pass: bool, start: bool) -> Variant:
	var kept: Variant = _kept_dir_raw(xf, e, other_kept, same_pass, start)
	# A handle drawn the wrong way through the gate (before it was flipped) is not kept: the new stretch goes through
	# it the way it is flown.
	if kept is Vector3 and not bool(e.get("either", false)) and (kept as Vector3).dot(xf.basis.z) < 0.0:
		return null
	return kept


func _kept_dir_raw(xf: Transform3D, e: Dictionary, other_kept: bool, same_pass: bool, start: bool) -> Variant:
	var other: Variant = main.course.handle_world(xf, e.get("h_in" if start else "h_out"))
	var own: Variant = main.course.handle_world(xf, e.get("h_out" if start else "h_in"))
	if other_kept and other is Vector3 and (other as Vector3).length() > 1e-4:
		return -(other as Vector3).normalized() if start else (other as Vector3).normalized()
	if same_pass and own is Vector3 and (own as Vector3).length() > 1e-4:
		return (own as Vector3).normalized() if start else -(own as Vector3).normalized()
	return null


func _pick() -> int:
	# The start pad, the placed object under the cursor (its whole box counts, opening included), or nothing.
	var ray: Array = main.overview.ray(main.overview.pointer())
	var gq: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 2000.0, 1, main.course.item_bodies())
	var ghit: Dictionary = _space().intersect_ray(gq)
	if not ghit.is_empty():
		var spawn: Vector3 = main.course.spawn_transform().origin
		var flat: Vector3 = (ghit["position"] as Vector3) - spawn
		flat.y = 0.0
		if flat.length() < main.course.scale_hint() * 0.4:
			return PAD
	var over: Dictionary = _ray_item(ray[0], ray[1], range(_items().size()))
	if not over.is_empty():
		return int(over["index"])
	return NONE


# ---------------------------------------------------------------------------------------------------- input

func _process(delta: float) -> void:
	if not visible:
		return
	_plan_tick(delta)
	_sync_view_buttons()
	_place_gizmo()
	_autosave_tick(delta)
	_scale_order_numbers()
	if not _typing():
		var move: Vector2 = Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			move.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			move.y -= 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move.x += 1.0
		if move != Vector2.ZERO and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_SHIFT):
			main.overview.move(move.normalized(), delta)
	if not _line_drag.is_empty():
		_line_update()
	elif not _drag.is_empty():
		_update_drag()
	elif not _box.is_empty():
		_box_update()
	else:
		_update_hover()


func _input(event: InputEvent) -> void:
	if not visible or not Game.is_paused():
		return
	var prompt: Node = Game.pause_menu().get_node_or_null("%Prompt")
	if prompt != null and bool(prompt.get("visible")):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _help_panel != null and _help_panel.visible:
			show_help(false)
		elif _typing():
			get_viewport().gui_release_focus()
		elif bool(_line_drag.get("grab", false)):
			_line_grab_cancel()
		elif not _drag.is_empty():
			_cancel_drag()
			_refresh_selection()
		elif tool_mode == "line" and (_line_sel >= 0 or _line_gate >= 0):
			_line_sel = -1
			_line_multi.clear()
			_line_gate = -1
			_refresh_selection()
			_refresh_line_marks()
		elif selected != NONE or not _multi.is_empty():
			selected = NONE
			_multi.clear()
			_refresh_selection()
		else:
			request_exit()
		return
	if event is InputEventKey:
		_key(event as InputEventKey)
	elif event is InputEventMouseButton:
		_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		if _cam_drag == 1:
			main.overview.orbit(motion.relative)
		elif _cam_drag == 2:
			main.overview.pan(motion.relative)
		elif _cam_drag == 3:
			main.overview.dolly((motion.relative.x - motion.relative.y) * 0.04)
		if _pending_pick >= 0 and _local_mouse().distance_to(_press_pos) > DRAG_START_PIXELS:
			var index: int = _pending_pick
			_pending_pick = NONE
			_begin_move(index)
		elif _pending_pick == PAD and _local_mouse().distance_to(_press_pos) > DRAG_START_PIXELS:
			_pending_pick = NONE
			_begin_pad()


func _key(event: InputEventKey) -> void:
	if not event.pressed:
		return
	if _typing():
		return
	if _view_key(event):
		get_viewport().set_input_as_handled()
		return
	if event.unicode == 63 and not event.echo:  # "?" on any keyboard layout
		show_help(_help_panel == null or not _help_panel.visible)
		get_viewport().set_input_as_handled()
		return
	var handled: bool = true
	match event.keycode:
		KEY_Q:
			rotate_selected(_yaw_step())
		KEY_E:
			rotate_selected(-_yaw_step())
		KEY_R:
			rotate_selected(90.0)
		KEY_F:
			if tool_mode == "line" and _line_gate >= 0:
				_flip_slot(_line_gate)
			else:
				flip_selected()
		KEY_G:
			if not event.echo:
				cycle_snap()
		KEY_TAB:
			if event.shift_pressed and not event.echo:
				toggle_snap()
			else:
				handled = false
		KEY_N:
			if not event.echo and not event.ctrl_pressed and not event.shift_pressed and not event.alt_pressed:
				set_order_numbers(not bool(main.tracks.prefs.get("order_numbers", false)))
			else:
				handled = false
		KEY_C:
			if not event.echo and not event.ctrl_pressed:
				cycle_cone_spacing()
			elif event.ctrl_pressed and not event.echo and tool_mode != "line":
				copy_selection()
			else:
				handled = false
		KEY_V:
			if event.ctrl_pressed and not event.echo and tool_mode != "line":
				paste_clip()
			elif not event.ctrl_pressed and not event.echo:
				pilot_eye(_eye_slot + (-1 if event.shift_pressed else 1))
			else:
				handled = false
		KEY_F1, KEY_F2, KEY_F3, KEY_F4:
			var k: int = int(event.keycode - KEY_F1)
			if event.ctrl_pressed and not event.echo:
				save_view(k)
			elif event.shift_pressed and not event.echo:
				go_view(k)
			else:
				handled = false
		KEY_T:
			if not event.echo:
				cycle_turn_snap()
		KEY_1:
			set_tool("move")
		KEY_2:
			set_tool("move")
		KEY_3:
			set_tool("line")
		KEY_Z:
			if event.ctrl_pressed:
				if event.shift_pressed:
					redo()
				else:
					undo()
			else:
				handled = false
		KEY_Y:
			if event.ctrl_pressed:
				redo()
			else:
				handled = false
		KEY_DELETE, KEY_BACKSPACE, KEY_X:
			if not event.echo:
				if tool_mode == "line":
					if _line_sel < 0 and _line_gate >= 0:
						_line_cut_gate(_line_gate, event.shift_pressed)
					else:
						_line_remove(_line_sel)
				elif event.shift_pressed:
					delete_stack()
				else:
					delete_selected()
		KEY_D:
			if (event.ctrl_pressed or event.shift_pressed) and not event.echo and tool_mode != "line":
				duplicate_selected(event.ctrl_pressed)
			elif event.shift_pressed and not event.ctrl_pressed and not event.echo and tool_mode == "line":
				_line_duplicate()
			else:
				handled = false
		KEY_PERIOD, KEY_KP_PERIOD:
			if not event.echo:
				focus_selected()
		KEY_S:
			if event.ctrl_pressed and not event.echo:
				save()
			else:
				handled = false
		KEY_HOME:
			main.frame_zone(false)
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _mouse_button(event: InputEventMouseButton) -> void:
	var over_ui: bool = _over_ui()
	if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if not event.pressed or over_ui:
			return
		var step: float = 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
		if not _drag.is_empty() and (_drag.has("yaw") or str(_drag.get("mode")) == "pad"):
			rotate_selected(step * _yaw_step())
		else:
			main.overview.zoom(step)
		get_viewport().set_input_as_handled()
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and bool(_line_drag.get("grab", false)):
			_line_grab_cancel()
			get_viewport().set_input_as_handled()
			return
		if event.pressed and not over_ui:
			if not _drag.is_empty() and str(_drag.get("mode")) == "new":
				_cancel_drag()
				_refresh_selection()
			else:
				# Right-drag moves the view forward and back (owner 2026-12-18); orbit is the middle mouse.
				_cam_drag = 3
			get_viewport().set_input_as_handled()
		elif not event.pressed:
			_cam_drag = 0
		return
	if event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed and not over_ui:
			# Blender: middle-drag orbits, Shift + middle-drag moves, Ctrl + middle-drag zooms.
			_cam_drag = 2 if event.shift_pressed else (3 if event.ctrl_pressed else 1)
			get_viewport().set_input_as_handled()
		elif not event.pressed:
			_cam_drag = 0
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		if over_ui:
			return
		get_viewport().gui_release_focus()
		_press_pos = _local_mouse()
		if bool(_line_drag.get("grab", false)):
			# Shift + D: the copies follow the pointer until this click puts them down.
			_line_release()
			get_viewport().set_input_as_handled()
			return
		if not _drag.is_empty():
			# Click-to-place: the ghost is already following the cursor.
			_update_drag()
			_drop()
			get_viewport().set_input_as_handled()
			return
		if tool_mode == "line":
			if not (main.course.curve_on() and _line_handle_at_pointer() != ""):
				var gh: Dictionary = _handle_at_pointer()
				# The start pad's dot sits right on its gizmo's centre (and a gate's on its own when selected): in the
				# Line tool the race-order dot wins over the gizmo's free move; its arrows still work.
				if not gh.is_empty() and str(gh["kind"]) == "free" and not _connect_dot_at_pointer().is_empty():
					gh = {}
				if not gh.is_empty() and str(gh["kind"]) != "slot":
					_use_handle(gh)
					get_viewport().set_input_as_handled()
					return
			# Smart switch: a gate, flag or the start pad clicked away from the line and its points goes back to
			# the gate tool with it selected.
			if not _line_under_pointer():
				var item_hit: int = _pick()
				if item_hit != NONE:
					set_tool("move")
					selected = item_hit
					_pending_pick = item_hit
					_refresh_selection()
					_set_status("Gate tool")
					get_viewport().set_input_as_handled()
					return
			_line_press()
			get_viewport().set_input_as_handled()
			return
		var handle: Dictionary = _handle_at_pointer()
		if not handle.is_empty():
			_use_handle(handle)
			get_viewport().set_input_as_handled()
			return
		var hit: int = _pick()
		if hit == NONE and Time.get_ticks_msec() - _drop_ms > 600 and _line_near_pointer():
			# Smart switch: the racing line clicked away from any gate - only the tool changes (owner 2026-12-18:
			# "creates a new point instead of switching just the mode"); a shaping point clicked is picked up.
			set_tool("line")
			if _line_point_at_pointer() >= 0:
				_line_press()
			_set_status("Line tool: click the line to add a point")
			get_viewport().set_input_as_handled()
			return
		if hit == NONE:
			# Empty ground: a drag draws a selection box (Shift adds, Ctrl takes away), a click lets go of the
			# selection (on release).
			_box = {"mouse": main.overview.pointer(), "moved": false, "tool": "gate"}
			_pending_pick = NONE
			get_viewport().set_input_as_handled()
			return
		if event.shift_pressed and hit >= 0:
			_toggle_multi(hit)
			_pending_pick = hit if _selection().has(hit) else NONE
			_refresh_selection()
			get_viewport().set_input_as_handled()
			return
		if hit < 0 or not _selection().has(hit):
			_multi.clear()
		else:
			# One of the selection: it becomes the active one; a drag moves them all.
			_multi = _selection()
			_multi.erase(hit)
		selected = hit
		_pending_pick = hit
		_refresh_selection()
		get_viewport().set_input_as_handled()
	else:
		_pending_pick = NONE
		if not _box.is_empty():
			_box_finish()
			return
		if not _line_drag.is_empty() and not bool(_line_drag.get("grab", false)):
			_line_release()
			return
		if _drag.is_empty():
			return
		var mode: String = str(_drag.get("mode"))
		if mode == "new":
			if bool(_drag.get("armed", false)):
				return
			if over_ui or not bool(_drag.get("moved", false)):
				# A plain click on the list: keep the gate on the cursor and place it with the next click.
				_drag["armed"] = true
				return
			_update_drag()
			_drop()
		else:
			_update_drag()
			_drop()


# ---------------------------------------------------------------------------------------------------- views, cones

const CONE_STEPS: Array = [0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.5, 6.0]


func _has_placed_cones() -> bool:
	return track.get("cones") is Array and not (track["cones"] as Array).is_empty()


# C: path cone spacing - the reference course's own cones (when the track has them), one grid step, or 0.5 - 6 m.
func cycle_cone_spacing() -> void:
	var placed: bool = _has_placed_cones()
	var steps: Array = ([-1.0] if placed else []) + CONE_STEPS
	var cur: float = Course.cone_spacing_of(track)
	var at: int = -1
	for i: int in steps.size():
		if absf(float(steps[i]) - cur) < 0.01:
			at = i
	_set_cone_spacing(float(steps[(at + 1) % steps.size()]))


func _open_cone_menu() -> void:
	var pm: PopupMenu = _snap_popup
	pm.clear()
	pm.add_separator("Cone spacing")
	var cur: float = Course.cone_spacing_of(track)
	var steps: Array = ([-1.0] if _has_placed_cones() else []) + CONE_STEPS
	for i: int in steps.size():
		pm.add_radio_check_item(_cone_label(float(steps[i])), 200 + i)
		pm.set_item_checked(pm.item_count - 1, absf(float(steps[i]) - cur) < 0.01)
	pm.set_meta("cone_steps", steps)
	var r: Rect2 = _cone_button.get_global_rect()
	pm.reset_size()
	pm.popup(Rect2i(Vector2i(r.position + Vector2(0, r.size.y + 4)), Vector2i(0, 0)))


static func _cone_label(v: float) -> String:
	if v < 0.0:
		return "Ref"
	if v == 0.0:
		return "Auto"
	return "%s m" % (str(int(v)) if v == floorf(v) else "%.1f" % v)


func _set_cone_spacing(next: float) -> void:
	var placed: bool = _has_placed_cones()
	if (placed and next < 0.0) or (not placed and next == 0.0):
		track.erase("cone_spacing")
	else:
		track["cone_spacing"] = next
	if not bool(main.tracks.prefs.get("cones", true)):
		main.set_pref("cones", true)
		_cones_toggle.set_pressed_no_signal(true)
		UI.sync_toggle(_cones_toggle)
	main.course.refresh_cones()
	_update_cone_button()
	_mark_dirty()
	_push_history()


func _update_cone_button() -> void:
	if _cone_button == null:
		return
	_cone_button.text = _cone_label(Course.cone_spacing_of(track))


func _view_key(event: InputEventKey) -> bool:
	var ov: Control = main.overview
	match event.keycode:
		KEY_KP_7:
			ov.set_view(0.0, 90.0)
		KEY_KP_1:
			ov.set_view(180.0 if event.ctrl_pressed else 0.0, 0.0)
		KEY_KP_3:
			ov.set_view(-90.0 if event.ctrl_pressed else 90.0, 0.0)
		KEY_KP_5:
			ov.toggle_ortho()
		KEY_KP_9:
			ov.flip_view()
		KEY_KP_4:
			ov.step_view(15.0, 0.0)
		KEY_KP_6:
			ov.step_view(-15.0, 0.0)
		KEY_KP_8:
			ov.step_view(0.0, 15.0)
		KEY_KP_2:
			ov.step_view(0.0, -15.0)
		_:
			return false
	return true


func _sync_view_buttons() -> void:
	if _ortho_button != null and _ortho_button.button_pressed != main.overview.is_ortho():
		_ortho_button.set_pressed_no_signal(main.overview.is_ortho())
		UI.sync_toggle(_ortho_button)
	if _view_title != null:
		_view_title.text = main.overview.view_title()


# ---------------------------------------------------------------------------------------------------- smooth line

# Smooth line (owner 2026-12-19: "keep the points as the user made them but just smooth it so the curves are smoother
# point to point"): no point moves, none is added or taken away, and every point (gate crossings too) keeps the way the
# line goes through it, so loops and hooks drawn with the handles stay. What changes: each point's two handles are put
# in line (no corner at a point) and each stretch's two handles get the same length, the one that makes it a round arc
# as long as it is now (no bulge from one long handle and one short one). Measured on the saved Ursa / Sagittarius
# lines (work, 2026-12-19): sharpest turn 37 -> 27 / 22 -> 23 deg, wobble down a fifth; turning the points to a circle
# through their neighbours, or a bending-energy spline, made both worse (they flatten hooks drawn with the handles).
func _line_smooth_all() -> void:
	if not main.course.curve_on():
		_curve_ensure()
	if not main.course.curve_on():
		_set_status("Nothing to smooth yet")
		return
	main.course.refresh_route()
	var anchors: Array = main.course.guide.get("curve_anchors")
	var m: int = anchors.size()
	if m < 2:
		_set_status("Could not smooth this line")
		return
	var ways: Array = []
	var lengths: Array = []
	for k: int in m:
		var an: Dictionary = anchors[k]
		var h_in: Vector3 = an["in"]
		var h_out: Vector3 = an["out"]
		var t: Vector3 = h_out.normalized() - h_in.normalized()
		if t.length() < 1e-4:
			t = h_out if h_out.length() > 1e-4 else -h_in
		ways.append(t.normalized() if t.length() > 1e-4 else Vector3.FORWARD)
		# The stretch to the next point as it is now.
		var nx: Dictionary = anchors[(k + 1) % m]
		var p0: Vector3 = an["pos"]
		var p3: Vector3 = nx["pos"]
		var p1: Vector3 = p0 + h_out
		var p2: Vector3 = p3 + (nx["in"] as Vector3)
		var reach: float = 0.0
		var last: Vector3 = p0
		for j: int in range(1, 33):
			var q: Vector3 = CurveFit.point(p0, p1, p2, p3, float(j) / 32.0)
			reach += q.distance_to(last)
			last = q
		lengths.append(reach)
	for k: int in m:
		var kb: int = (k + 1) % m
		var chord: float = (anchors[k]["pos"] as Vector3).distance_to(anchors[kb]["pos"])
		var turn: float = minf((ways[k] as Vector3).angle_to(ways[kb]), deg_to_rad(170.0))
		# A round arc of length L turning by a has handles L * 4/3 tan(a/4) / a long (L/3 when straight); never
		# shorter than the round arc over the chord.
		var h: float = float(lengths[k]) / 3.0 if turn < 1e-3 else float(lengths[k]) * (4.0 / 3.0) * tan(turn * 0.25) / turn
		var c4: float = cos(turn * 0.25)
		h = maxf(h, maxf(chord / (3.0 * c4 * c4) * 0.9, 0.05))
		_anchor_set(anchors[k], "out", (ways[k] as Vector3) * h)
		_anchor_set(anchors[kb], "in", -(ways[kb] as Vector3) * h)
	_after_edit(false)
	_set_status("Racing line smoothed - every point kept where it is")


# [points, loop_s, gate_s, node_s] of the closed line after `passes` Taubin rounds; gates stay where they are.
func _smooth_loop(pts: PackedVector3Array, loop_s: PackedFloat32Array, gate_s: PackedFloat32Array, node_s: PackedFloat32Array, passes: int) -> Array:
	var lap: float = loop_s[loop_s.size() - 1]
	var step: float = clampf(main.course.scale_hint() * 0.2, 0.1, 0.5)
	var count: int = maxi(int(round(lap / step)), 24)
	step = lap / float(count)
	var q: PackedVector3Array = PackedVector3Array()
	q.resize(count)
	var j: int = 0
	for k: int in count:
		var s: float = float(k) * step
		while j < loop_s.size() - 2 and loop_s[j + 1] < s:
			j += 1
		var span: float = loop_s[j + 1] - loop_s[j]
		var t: float = 0.0 if span <= 1e-6 else clampf((s - loop_s[j]) / span, 0.0, 1.0)
		q[k] = pts[j].lerp(pts[j + 1], t)
	# Each crossing is held as a short straight pass through the gate, along the line's way through it.
	var pinned: Dictionary = {}
	var gate_k: Array = []
	var held: Array = []
	for gs: float in gate_s:
		var gk: int = int(round(gs / step)) % count
		gate_k.append(gk)
		var way: Vector3 = (q[(gk + 3) % count] - q[(gk - 3 + count) % count]).normalized()
		held.append([gk, q[gk], way])
	for h: Array in held:
		for d: int in range(-1, 2):
			var at: int = (int(h[0]) + d + count) % count
			pinned[at] = true
			q[at] = (h[1] as Vector3) + (h[2] as Vector3) * step * float(d)
	for _it: int in passes:
		for f: float in [0.5, -0.53]:
			var nq: PackedVector3Array = q.duplicate()
			for k: int in count:
				if pinned.has(k):
					continue
				var mid: Vector3 = (q[(k - 1 + count) % count] + q[(k + 1) % count]) * 0.5
				nq[k] = q[k] + (mid - q[k]) * f
			q = nq
	var out_pts: PackedVector3Array = q.duplicate()
	out_pts.append(q[0])
	var out_s: PackedFloat32Array = PackedFloat32Array()
	out_s.resize(out_pts.size())
	var acc: float = 0.0
	for k: int in out_pts.size():
		if k > 0:
			acc += out_pts[k].distance_to(out_pts[k - 1])
		out_s[k] = acc
	var out_gate: PackedFloat32Array = PackedFloat32Array()
	for gk: int in gate_k:
		out_gate.append(out_s[gk])
	var out_node: PackedFloat32Array = PackedFloat32Array()
	for ns: float in node_s:
		out_node.append(out_s[int(round(fposmod(ns, lap) / step)) % count])
	return [out_pts, out_s, out_gate, out_node]


# ---------------------------------------------------------------------------------------------------- stacks

# Shift + Delete: the whole stack and group the selection is part of - everything joined to it by standing on or
# beside, in either direction (gates side by side, the levels above them, the flags on top).
func delete_stack() -> void:
	if selected < 0:
		return
	if not _drag.is_empty():
		_cancel_drag()
	var items: Array = _items()
	var block_nodes: Dictionary = {}
	for i: int in items.size():
		var gid: String = str(items[i].get("gate"))
		if not LATTICE_SNAP.has(gid):
			continue
		var xf: Transform3D = Course.item_transform(items[i])
		var keys: Dictionary = {}
		for sg: Array in _block_segs(gid):
			for lp: Vector3 in [sg[0], sg[1]]:
				var q: Vector3 = lp
				if bool(items[i].get("mirror", false)):
					q.x = -q.x
				keys[_block_key(xf * q)] = true
		block_nodes[i] = keys
	var doomed: Array = _selection()
	var queue: Array = doomed.duplicate()
	while not queue.is_empty():
		var at: int = queue.pop_back()
		var links: Array = [int(items[at].get("on", -1)), int(items[at].get("beside", -1))]
		for i: int in items.size():
			if int(items[i].get("on", -1)) == at or int(items[i].get("beside", -1)) == at:
				links.append(i)
		# RaceGOW blocks are joined by the frame nodes they share, not by "on".
		if block_nodes.has(at):
			for i: int in block_nodes:
				if i != at and not doomed.has(i):
					for k: String in block_nodes[at]:
						if (block_nodes[i] as Dictionary).has(k):
							links.append(i)
							break
		for j: int in links:
			if j >= 0 and j < items.size() and not doomed.has(j):
				doomed.append(j)
				queue.append(j)
	doomed.sort()
	for k: int in range(doomed.size() - 1, -1, -1):
		_remove_item(int(doomed[k]))
	_multi.clear()
	selected = NONE
	_after_edit(true)
	_set_status("Removed the stack / group (%d pieces)" % doomed.size())


# Takes one item out of the list and renumbers everything that points at items (stacks, sides, route, run-up).
func _remove_item(index: int) -> void:
	var items: Array = _items()
	for item: Dictionary in items:
		if int(item.get("beside", -1)) == index:
			item.erase("beside")
		if int(item.get("on", -1)) == index:
			item["on"] = -1
	items.remove_at(index)
	for item: Dictionary in items:
		var on: int = int(item.get("on", -1))
		if on > index:
			item["on"] = on - 1
		var beside: int = int(item.get("beside", -1))
		if beside > index:
			item["beside"] = beside - 1
	var route: Array = _route()
	for i: int in range(route.size() - 1, -1, -1):
		var at: int = int(route[i].get("item", -1))
		if at == index:
			route.remove_at(i)
		elif at > index:
			route[i]["item"] = at - 1
	var run_up: Array = track.get("run_up", []) if track.get("run_up") is Array else []
	for i: int in range(run_up.size() - 1, -1, -1):
		var at2: int = int(run_up[i].get("item", -1))
		if at2 == index:
			run_up.remove_at(i)
		elif at2 > index:
			run_up[i]["item"] = at2 - 1


# Moves an item and everything standing on it (or beside something standing on it) by the same offset.
func _shift_stack(index: int, delta: Vector3) -> void:
	var items: Array = _items()
	for i: int in [index] + _dependents(index):
		var d: Dictionary = items[i]
		d["pos"] = Game.arr3(Game.vec3(d.get("pos")) + delta)


# Blender's corner of the view (owner 2026-12-18): the navigation gizmo top right with zoom, move and orthographic
# under it; the view's name top left.
func _build_nav() -> void:
	var nav: VBoxContainer = VBoxContainer.new()
	nav.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	nav.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	nav.offset_right = -20
	nav.offset_left = -20
	nav.offset_top = 176
	nav.add_theme_constant_override("separation", 6)
	add_child(nav)
	_solid.append(nav)
	var gizmo: Control = preload("res://racemod/nav_gizmo.gd").new()
	gizmo.overview = main.overview
	gizmo.tooltip_text = "Click an axis for that view (numpad 7 / 1 / 3), drag to orbit"
	nav.add_child(gizmo)
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 6)
	nav.add_child(col)
	var ov: Control = main.overview
	col.add_child(_nav_drag_button("zoom", "Hold the left mouse and drag: up or right moves the view forward, down or left back (Ctrl + middle-drag)", Control.CURSOR_VSIZE,
			func(rel: Vector2) -> void: ov.dolly((rel.x - rel.y) * 0.04)))
	col.add_child(_nav_drag_button("hand", "Drag to move the view (Shift + middle-drag)", Control.CURSOR_MOVE,
			func(rel: Vector2) -> void: ov.pan(rel)))
	_ortho_button = UI.icon_toggle("ortho", "Orthographic view (numpad 5). Axis views switch it on, orbiting switches it off", 44, 22)
	_ortho_button.toggled.connect(func(_on: bool) -> void: ov.toggle_ortho())
	col.add_child(_ortho_button)
	_view_title = UI.label("User Perspective", &"HintLabel", 16)
	_view_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view_title.position = Vector2(16 + PALETTE_W + 16, 96)
	add_child(_view_title)


func _nav_drag_button(icon_name: String, tip: String, cursor: Control.CursorShape, act: Callable) -> Button:
	var b: Button = UI.icon_button(icon_name, tip, 44, 22)
	b.add_theme_stylebox_override("normal", UI.flat(Color(0.02, 0.025, 0.04, 0.82), 22, Color(1, 1, 1, 0.14), 1, 0))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 22, Color(1, 1, 1, 0.35), 1, 0))
	b.add_theme_stylebox_override("pressed", UI.flat(Color(0.1, 0.45, 0.58, 0.97), 22, UI.ACCENT, 2, 0))
	b.mouse_default_cursor_shape = cursor
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseMotion and ((e as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			act.call((e as InputEventMouseMotion).relative))
	return b


# Smart tool switch: is the pointer on the racing line (within a few pixels of it, in front of the camera)?
func _line_near_pointer() -> bool:
	if not main.course.guide.visible:
		return false
	var pts: PackedVector3Array = main.course.guide.get("loop_points")
	var overview: Control = main.overview
	var mouse: Vector2 = overview.pointer()
	var prev: Vector2 = Vector2.INF
	for i: int in pts.size():
		if overview.is_behind(pts[i]):
			prev = Vector2.INF
			continue
		var sp: Vector2 = overview.unproject(pts[i])
		if prev != Vector2.INF and float(_segment_distance(mouse, prev, sp)[0]) < 9.0:
			return true
		prev = sp
	return false


# The line tool's own things under the pointer: a handle, a shaping point, a gate's anchor, or the line itself.
func _line_under_pointer() -> bool:
	if main.course.curve_on() and (_line_handle_at_pointer() != "" or _line_gate_at_pointer() >= 0):
		return true
	if not _connect_dot_at_pointer().is_empty():
		return true
	return _line_point_at_pointer() >= 0 or _line_near_pointer()


# ---------------------------------------------------------------------------------------------------- 2026-12-18 batch

# The . key (numpad . too), like Blender's View Selected: the view glides round to what is selected - the race-line
# points (or the gate crossing) in the Line tool, else the selected pieces or the start pad; nothing selected: the
# whole track.
func focus_selected() -> void:
	var pts: Array = []
	var what: String = ""
	if tool_mode == "line":
		var shape: Array = _shape()
		for k: Variant in [_line_sel] + _line_multi:
			if int(k) >= 0 and int(k) < shape.size():
				pts.append(Game.vec3((shape[int(k)] as Dictionary).get("pos")))
		what = "%d point%s" % [pts.size(), "" if pts.size() == 1 else "s"]
		if pts.is_empty() and _line_gate >= 0 and _line_gate < _route().size():
			var f: Dictionary = main.course.checkpoint_frame(_route()[_line_gate])
			if not f.is_empty():
				var xf: Transform3D = f["xf"]
				var sz: Vector2 = f["size"]
				for c: Vector2 in [Vector2(-1, -1), Vector2(1, 1)]:
					pts.append(xf.origin + xf.basis.x * sz.x * 0.5 * c.x + xf.basis.y * sz.y * 0.5 * c.y)
				what = "the gate crossing"
	if pts.is_empty():
		var sel: Array = _selection()
		if selected == PAD:
			pts.append(main.course.spawn_transform().origin)
			what = "the start pad"
		for i: Variant in sel:
			pts.append_array(_item_corners(int(i)))
		if not sel.is_empty():
			what = "%d piece%s" % [sel.size(), "" if sel.size() == 1 else "s"]
	if pts.is_empty():
		for i: int in _items().size():
			pts.append_array(_item_corners(i))
		pts.append(main.course.spawn_transform().origin)
		what = "the whole track"
	var box: AABB = AABB(pts[0], Vector3.ZERO)
	for p: Vector3 in pts:
		box = box.expand(p)
	var radius: float = maxf(box.size.length() * 0.5, main.course.scale_hint() * 0.6)
	main.overview.frame(box.get_center(), radius)
	_set_status("View: %s" % what)


func _item_corners(i: int) -> Array:
	var out: Array = []
	if i < 0 or i >= _items().size():
		return out
	var item: Dictionary = _items()[i]
	var xf: Transform3D = Course.item_transform(item)
	var bb: AABB = main.catalog.aabb(str(item.get("gate")))
	for c: int in 8:
		out.append(xf * bb.get_endpoint(c))
	return out


# An arrow at the foot of every opening in the race order, pointing the way it is flown (owner 2026-12-18: "add an
# arrow in the bottom of the gate pointing towards how the drone should pass it"). Disconnected passes: faint.
func _refresh_pass_arrows() -> void:
	_refresh_order_numbers()
	if _arrow_root == null:
		return
	_arrow_root.visible = visible
	if not visible:
		return
	var h: int = JSON.stringify([_route(), _items()]).hash()
	if h == _arrow_hash:
		return
	_arrow_hash = h
	for child: Node in _arrow_root.get_children():
		_arrow_root.remove_child(child)
		child.queue_free()
	var r: float = clampf(main.course.scale_hint() * 0.012, 0.008, 0.03)
	for entry: Variant in _route():
		if not (entry is Dictionary) or (entry as Dictionary).has("mark"):
			continue
		var f: Dictionary = main.course.checkpoint_frame(entry)
		if f.is_empty():
			continue
		var xf: Transform3D = f["xf"]
		var sz: Vector2 = f["size"]
		var base: Vector3 = xf.origin - xf.basis.y * (sz.y * 0.5) + xf.basis.y * 0.03
		if absf(xf.basis.z.y) < 0.5:
			base.y = maxf(base.y, main.course.ground_at(base, base.y + 0.5) + 0.03)
		var framed: bool = _needs_outline(entry)
		var length: float = clampf(minf(sz.x, sz.y) * (0.45 if framed else 0.6), 0.25, 2.2)
		var off: bool = Course.is_off(entry)
		if framed:
			_outline_pass(xf, sz * 0.5, Color(1, 1, 1, 0.3) if off else SLOT_GATE, r, not off)
		_arrow_root.add_child(_arrow_mesh(base, xf.basis.z, xf.basis.x, length, Color(1, 1, 1, 0.35) if off else SLOT_GATE))
	# A flag's opening has no frame of its own: its outline shows where it is (beside the cloth), in the race order's
	# colour once it is flown, faint while it is not.
	var flown: Dictionary = {}
	for entry2: Variant in _route():
		if entry2 is Dictionary and not (entry2 as Dictionary).has("mark") and not Course.is_off(entry2):
			flown[int((entry2 as Dictionary).get("item", -1))] = true
	var items: Array = _items()
	for i: int in items.size():
		if not main.catalog.one_sided(str((items[i] as Dictionary).get("gate"))) or _item_openings(i).is_empty():
			continue
		var fo: Dictionary = main.course.checkpoint_frame({"item": i, "opening": 0})
		if fo.is_empty():
			continue
		_outline_pass(fo["xf"], (fo["size"] as Vector2) * 0.5, SLOT_GATE if flown.has(i) else Color(1, 1, 1, 0.3), r, false)


func show_help(on: bool) -> void:
	if on and _help_panel == null:
		_build_help()
	if _help_panel != null:
		_help_panel.visible = on
		if on:
			_fit_help()
	if _help_button != null:
		_help_button.set_pressed_no_signal(on)


func _build_help() -> void:
	_help_panel = UI.panel(18)
	_help_panel.set_anchors_preset(Control.PRESET_CENTER)
	add_child(_help_panel)
	_solid.append(_help_panel)
	var outer: VBoxContainer = VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	_help_panel.add_child(outer)
	var head: HBoxContainer = HBoxContainer.new()
	outer.add_child(head)
	var title: Label = UI.label("Keys and hints", &"", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var shut: Button = UI.icon_button("close", "Close (Esc)", 38, 18)
	shut.pressed.connect(show_help.bind(false))
	head.add_child(shut)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	for section: Array in HELP:
		if body.get_child_count() > 0:
			var gap: Control = Control.new()
			gap.custom_minimum_size = Vector2(0, 8)
			body.add_child(gap)
		body.add_child(UI.label(str(section[0]), &"", 18, UI.ACCENT))
		for row: Array in section[1]:
			var line: HBoxContainer = HBoxContainer.new()
			line.add_theme_constant_override("separation", 14)
			body.add_child(line)
			var keys: String = str(row[0])
			var k: Label = UI.label(keys if keys != "" else "•", &"", 15)
			k.custom_minimum_size = Vector2(250, 0)
			k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			k.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			if keys != "":
				k.add_theme_color_override("font_color", Color(1, 0.86, 0.45))
			else:
				k.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			line.add_child(k)
			var text: Label = UI.label(str(row[1]), &"", 15)
			text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(text)


# Centred over the view, as tall as the screen allows; the list scrolls inside.
func _fit_help() -> void:
	var vp: Vector2 = get_viewport_rect().size
	var w: float = minf(900.0, vp.x - 160.0)
	var h: float = minf(980.0, vp.y - 140.0)
	_help_panel.offset_left = -w * 0.5
	_help_panel.offset_right = w * 0.5
	_help_panel.offset_top = -h * 0.5 + 20.0
	_help_panel.offset_bottom = h * 0.5 + 20.0


func set_order_numbers(on: bool) -> void:
	main.set_pref("order_numbers", on)
	if _numbers_toggle != null:
		_numbers_toggle.set_pressed_no_signal(on)
		UI.sync_toggle(_numbers_toggle)
	_refresh_order_numbers()
	_set_status("Race order numbers " + ("on" if on else "off"))


# One number per pass, in the middle of the opening it goes through, drawn over everything and always facing the view
# at the same screen size. A gate flown more than once shows all its numbers ("2 · 9"); a flag that is rounded gets its
# number above it. Passes that are not connected show faint.
func _refresh_order_numbers() -> void:
	if _num_root == null:
		return
	var on: bool = visible and bool(main.tracks.prefs.get("order_numbers", false))
	_num_root.visible = on
	if not on:
		return
	var h: int = JSON.stringify([_route(), _items()]).hash()
	if h == _num_hash:
		return
	_num_hash = h
	for child: Node in _num_root.get_children():
		_num_root.remove_child(child)
		child.queue_free()
	var spots: Dictionary = {}  # rounded position -> {"pos", "nums": [], "off": bool}
	var order: Array = []
	var route: Array = _route()
	var items: Array = _items()
	for slot: int in route.size():
		var e: Variant = route[slot]
		if not (e is Dictionary):
			continue
		var entry: Dictionary = e
		var pos: Vector3
		var f: Dictionary = main.course.checkpoint_frame(entry)
		if entry.has("mark"):
			# A flag rounded on one side: its number in the middle of the flag's square gate area (owner 2026-12-21),
			# the outline drawn beside the cloth. A pole with no such area keeps its number above it.
			var mi: int = int(entry.get("item", -1))
			f = main.course.checkpoint_frame({"item": mi, "opening": 0}) if not _item_openings(mi).is_empty() else {}
		if not f.is_empty():
			pos = f["pos"]
		else:
			var idx: int = int(entry.get("item", -1))
			if idx < 0 or idx >= items.size():
				continue
			var item: Dictionary = items[idx]
			var bb: AABB = main.catalog.aabb(str(item.get("gate")))
			pos = Course.item_transform(item) * (bb.position + bb.size * Vector3(0.5, 1.0, 0.5)) + Vector3.UP * 0.4
		var key: String = "%d,%d,%d" % [roundi(pos.x * 10.0), roundi(pos.y * 10.0), roundi(pos.z * 10.0)]
		if not spots.has(key):
			spots[key] = {"pos": pos, "nums": [], "off": true}
			order.append(key)
		(spots[key]["nums"] as Array).append(str(slot + 1))
		if not Course.is_off(entry):
			spots[key]["off"] = false
	for key: String in order:
		var spot: Dictionary = spots[key]
		var lab: Label3D = Label3D.new()
		lab.text = "  ·  ".join(spot["nums"])
		lab.position = spot["pos"]
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.fixed_size = true
		lab.no_depth_test = true
		lab.double_sided = true
		lab.shaded = false
		lab.pixel_size = NUM_PIXEL * (_num_scale if _num_scale > 0.0 else 1.0)
		lab.font_size = 56
		lab.outline_size = 16
		lab.render_priority = 12
		lab.outline_render_priority = 11
		lab.modulate = Color(1, 1, 1, 0.45) if spot["off"] else Color(1, 1, 1)
		lab.outline_modulate = Color(0, 0, 0, 0.5) if spot["off"] else Color(0, 0, 0)
		_num_root.add_child(lab)


# Fixed screen size up close; zoomed out they all shrink a little together (owner 2026-12-21: "slightly smaller when
# zoomed out"): by the view's zoom (camera to the point it orbits), down to NUM_FAR_SCALE at NUM_FAR_M. An orthographic
# view counts as the distance that shows as much.
const NUM_PIXEL: float = 0.00075
const NUM_NEAR_M: float = 15.0
const NUM_FAR_M: float = 80.0
const NUM_FAR_SCALE: float = 0.65
var _num_scale: float = -1.0


func _scale_order_numbers() -> void:
	if _num_root == null or not _num_root.visible or _num_root.get_child_count() == 0:
		return
	var cam: Camera3D = main.overview.camera
	if cam == null:
		return
	var d: float = cam.global_position.distance_to(main.overview.get("_target"))
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		d = cam.size * 0.5 / tan(deg_to_rad(55.0) * 0.5)
	var t: float = clampf((d - NUM_NEAR_M) / (NUM_FAR_M - NUM_NEAR_M), 0.0, 1.0)
	var k: float = snappedf(lerpf(1.0, NUM_FAR_SCALE, t), 0.01)
	if is_equal_approx(k, _num_scale):
		return
	_num_scale = k
	for child: Node in _num_root.get_children():
		var lab: Label3D = child as Label3D
		if lab != null:
			lab.pixel_size = NUM_PIXEL * k


func _arrow_mesh(base: Vector3, fwd: Vector3, side: Vector3, length: float, color: Color) -> MeshInstance3D:
	var h: float = length * 0.5
	var neck: float = length * 0.08
	var corners: Array = [Vector2(-h, -0.12), Vector2(neck, -0.12), Vector2(neck, -0.32), Vector2(h, 0.0),
			Vector2(neck, 0.32), Vector2(neck, 0.12), Vector2(-h, 0.12)]
	var at: Array = []
	for c: Vector2 in corners:
		at.append(base + fwd * c.x + side * c.y * length)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri: Array in [[0, 1, 5], [0, 5, 6], [2, 3, 4]]:
		for v: int in tri:
			st.add_vertex(at[v])
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = st.commit()
	var key: String = "arrow" + color.to_html()
	if not _dot_mats.has(key):
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if color.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_dot_mats[key] = mat
	mi.material_override = _dot_mats[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# The other selected race-line points that move with point k (none when k is not one of the selection).
func _line_group(k: int) -> Array:
	var shape: Array = _shape()
	if k != _line_sel and not _line_multi.has(k):
		return []
	var out: Array = []
	for j: Variant in [_line_sel] + _line_multi:
		if int(j) != k and int(j) >= 0 and int(j) < shape.size() and not out.has(int(j)):
			out.append(int(j))
	return out


# While a race-line point is dragged: the gate centre or flag dot it would join - the dot near the pointer, or a
# flag's nearer dot when the pointer is on the flag itself. {} for none.
func _merge_target() -> Dictionary:
	var dot: Dictionary = _connect_dot_at_pointer(null, {}, MERGE_PIXELS)
	if not dot.is_empty():
		return {} if bool(dot.get("pad", false)) else dot
	var hit: int = _pick()
	if hit < 0 or hit >= _items().size() or not (main.catalog.kind(str(_items()[hit].get("gate"))) in FLAG_KINDS):
		return {}
	var mouse: Vector2 = main.overview.pointer()
	var best: Dictionary = {}
	var best_d: float = INF
	for d: Dictionary in _connect_dots():
		if int(d.get("item", NONE)) != hit or not bool(d.get("mark", false)):
			continue
		var px: float = mouse.distance_to(main.overview.unproject(d["pos"]))
		if px < best_d:
			best_d = px
			best = d
	return best


func _show_merge_target(onto: Dictionary) -> void:
	if _connect_preview == null:
		return
	for child: Node in _connect_preview.get_children():
		_connect_preview.remove_child(child)
		child.queue_free()
	if onto.is_empty():
		return
	var radius: float = clampf(main.course.scale_hint() * 0.06, 0.02, 0.18)
	_connect_preview.add_child(_dot_ball(onto["pos"], radius * 1.9, Color(RING_COLOR, 0.45)))
	var slot: int = _dot_slot(onto, false)
	if bool(onto.get("mark", false)):
		_set_status("Let go: the flag %s here" % ("moves to this place in the race order" if slot >= 0 else "joins the race order"))
	else:
		_set_status("Let go: the gate %s here" % ("moves to this place in the race order" if slot >= 0 else "joins the race order"))


func _box_update() -> void:
	var now: Vector2 = main.overview.pointer()
	if not bool(_box.get("moved", false)):
		if now.distance_to(_box["mouse"]) <= DRAG_START_PIXELS:
			return
		_box["moved"] = true
	if _box_panel == null:
		_box_panel = Panel.new()
		_box_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.07)
		sb.border_color = Color(1, 1, 1, 0.85)
		sb.set_border_width_all(1)
		_box_panel.add_theme_stylebox_override("panel", sb)
		main.overview.add_child(_box_panel)
	var r: Rect2 = Rect2(_box["mouse"], Vector2.ZERO).expand(now)
	_box_panel.position = r.position
	_box_panel.size = r.size
	_box_panel.visible = true


func _box_finish() -> void:
	var box: Dictionary = _box
	_box = {}
	if _box_panel != null:
		_box_panel.visible = false
	var shift: bool = Input.is_key_pressed(KEY_SHIFT)
	var ctrl: bool = Input.is_key_pressed(KEY_CTRL)
	var line: bool = str(box.get("tool")) == "line"
	if not bool(box.get("moved", false)):
		if shift or ctrl:
			return
		# A click on empty ground: nothing is selected any more.
		if line:
			_line_sel = -1
			_line_multi.clear()
			_line_gate = -1
		else:
			selected = NONE
			_multi.clear()
		_refresh_selection()
		_refresh_line_marks()
		return
	var ov: Control = main.overview
	var rect: Rect2 = Rect2(box["mouse"], Vector2.ZERO).expand(ov.pointer())
	var picked: Array = []
	var cur: Array = []
	if line:
		var shape: Array = _shape()
		for k: int in shape.size():
			var p: Vector3 = Game.vec3((shape[k] as Dictionary).get("pos"))
			if not ov.is_behind(p) and rect.has_point(ov.unproject(p)):
				picked.append(k)
		for k: Variant in [_line_sel] + _line_multi:
			if int(k) >= 0 and int(k) < shape.size() and not cur.has(int(k)):
				cur.append(int(k))
	else:
		for i: int in _items().size():
			var item: Dictionary = _items()[i]
			var mid: Vector3 = Course.item_transform(item) * main.catalog.aabb(str(item.get("gate"))).get_center()
			if not ov.is_behind(mid) and rect.has_point(ov.unproject(mid)):
				picked.append(i)
		cur = _selection()
	if ctrl:
		cur = cur.filter(func(v: Variant) -> bool: return not picked.has(v))
	elif shift:
		for v: Variant in picked:
			if not cur.has(v):
				cur.append(v)
	else:
		cur = picked
	if line:
		_line_gate = -1
		_line_sel = int(cur.pop_back()) if not cur.is_empty() else -1
		_line_multi = cur
		var count: int = _line_multi.size() + (1 if _line_sel >= 0 else 0)
		_set_status("%d point%s selected (drag one: they all move; Del removes them)" % [count, "" if count == 1 else "s"])
	else:
		selected = int(cur.pop_back()) if not cur.is_empty() else NONE
		_multi = cur
		var count2: int = _selection().size()
		_set_status("%d piece%s selected" % [count2, "" if count2 == 1 else "s"])
	_refresh_selection()
	_refresh_line_marks()


# Shift + D in the Line tool: the selected points are copied (each right after its original, on the same stretch)
# and the copies follow the pointer until a click puts them down; right-click or Esc takes them away again.
func _line_duplicate() -> void:
	var shape: Array = _shape()
	var sel: Array = []
	for k: Variant in [_line_sel] + _line_multi:
		if int(k) >= 0 and int(k) < shape.size() and not sel.has(int(k)):
			sel.append(int(k))
	if sel.is_empty():
		_set_status("Select race-line points first (click, Shift + click or a box)")
		return
	var primary: int = int(sel[0])
	sel.sort()
	var copies: Array = []
	var new_primary: int = -1
	var shift_by: int = 0
	for k: Variant in sel:
		var at: int = int(k) + shift_by
		var c: Dictionary = (shape[at] as Dictionary).duplicate(true)
		c.erase("loop")
		c.erase("c")
		shape.insert(at + 1, c)
		shift_by += 1
		copies.append(at + 1)
		if int(k) == primary:
			new_primary = at + 1
	_line_sel = new_primary
	_line_multi = copies.filter(func(v: Variant) -> bool: return int(v) != new_primary)
	_line_gate = -1
	var start: Vector3 = Game.vec3((shape[new_primary] as Dictionary).get("pos"))
	var grip: Vector3 = start - _plane_hit(start.y)
	grip.y = 0.0
	_line_drag = {"index": new_primary, "start": start, "moved": true, "mouse": main.overview.pointer(), "grab": true,
			"grip": grip, "copies": copies.size(), "copy_at": copies.duplicate()}
	main.course.refresh_route()
	_refresh_line_marks()
	_set_status("%d point%s copied: move the mouse, click to put %s down (right-click: cancel)" % [copies.size(),
			"" if copies.size() == 1 else "s", "it" if copies.size() == 1 else "them"])


func _line_grab_cancel() -> void:
	var made: Array = (_line_drag.get("copy_at", []) as Array).duplicate()
	_line_drag = {}
	_show_merge_target({})
	made.sort()
	var shape: Array = _shape()
	for j: int in range(made.size() - 1, -1, -1):
		if int(made[j]) < shape.size():
			shape.remove_at(int(made[j]))
	_line_sel = -1
	_line_multi.clear()
	main.course.refresh_route()
	_refresh_line_marks()
	_set_status("Duplicate cancelled")


var _flag_bad_items: Dictionary = {}


# Gates the drawn line goes through against the way they are flown (its handles point backwards): slots.
func _gate_problems() -> Array:
	var out: Array = []
	if not main.course.curve_on():
		return out
	var route: Array = _route()
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		if e.has("mark") or Course.is_off(e) or bool(e.get("either", false)):
			continue
		var f: Dictionary = main.course.checkpoint_frame(e)
		if f.is_empty():
			continue
		var d: Vector3 = f["dir"]
		var hi: Variant = main.course.handle_world(f["xf"], e.get("h_in"))
		var ho: Variant = main.course.handle_world(f["xf"], e.get("h_out"))
		if (ho is Vector3 and (ho as Vector3).length() > 1e-4 and (ho as Vector3).dot(d) < 0.0) \
				or (hi is Vector3 and (hi as Vector3).length() > 1e-4 and (hi as Vector3).dot(d) > 0.0):
			out.append(slot)
	return out


# Race-order slots of the flags the drawn line passes on the wrong side, through the pole or nowhere near (between
# the passes before and after it). The automatic line always rounds them right; a drawn one follows its points.
func _flag_problems() -> Array:
	var out: Array = []
	if not main.course.curve_on():
		return out
	var guide: Node3D = main.course.guide
	var pts: PackedVector3Array = guide.get("loop_points")
	var loop_s: PackedFloat32Array = guide.get("loop_s")
	var node_s: PackedFloat32Array = guide.get("node_s")
	var nodes: Array = main.course.path_nodes()
	if pts.size() < 10 or loop_s.size() != pts.size() or node_s.size() != nodes.size():
		return out
	var lap: float = float(guide.get("lap_length"))
	var keyed: Array = []
	for ni: int in nodes.size():
		var kind: String = str((nodes[ni] as Dictionary).get("type", "cp"))
		if kind == "cp" or kind == "mark":
			keyed.append(ni)
	for k: int in keyed.size():
		var nd: Dictionary = nodes[int(keyed[k])]
		if str(nd.get("type")) != "mark":
			continue
		var s_prev: float = node_s[int(keyed[(k - 1 + keyed.size()) % keyed.size()])]
		var s_next: float = node_s[int(keyed[(k + 1) % keyed.size()])]
		if s_next <= s_prev:
			s_next += lap
		var pole: Vector3 = nd["pos"]
		var best_d: float = INF
		var best_i: int = -1
		for i: int in pts.size():
			var s: float = loop_s[i]
			if s < s_prev:
				s += lap
			if s < s_prev or s > s_next:
				continue
			var d: float = Vector2(pts[i].x - pole.x, pts[i].z - pole.z).length()
			if d < best_d:
				best_d = d
				best_i = i
		if best_i < 0:
			out.append(int(nd.get("slot", -1)))
			continue
		var tan: Vector3 = pts[mini(best_i + 2, pts.size() - 1)] - pts[maxi(best_i - 2, 0)]
		tan.y = 0.0
		var to_pole: Vector3 = pole - pts[best_i]
		to_pole.y = 0.0
		var left: bool = Vector3.UP.cross(tan.normalized()).dot(to_pole) > 0.0
		if left != (str(nd.get("side", "left")) == "left") or best_d < 0.15 or best_d > 6.0:
			out.append(int(nd.get("slot", -1)))
	return out


# Owner 2026-12-18: "use the flag as a way to guide the player ... if the player can cheat the line its not placed
# correctly" - "the player should always go into the turn from the entry side ... minimal 20-30 degrees into a slalom
# or anything from a 90 to a 180 for turns and going around" - "and it should always lead into the next flag or gate".
# Flags (gone round, or passed like a gate) the line turns less than 20 degrees into: [slot, degrees].
func _flag_cuts() -> Array:
	var out: Array = []
	var guide: Node3D = main.course.guide
	if guide == null:
		return out
	var nodes: Array = main.course.path_nodes()
	var poles: Dictionary = {}
	var by_slot: Dictionary = main.course.flag_poles()
	for ni: int in nodes.size():
		var nd: Dictionary = nodes[ni]
		if str(nd.get("type")) == "cp" and by_slot.has(int(nd.get("slot", -1))):
			poles[ni] = by_slot[int(nd["slot"])]
	var turns: Dictionary = guide.call("flag_turns", nodes, poles)
	for ni2: Variant in turns:
		if float(turns[ni2]) < float(guide.get("FLAG_TURN_MIN")):
			out.append([int((nodes[int(ni2)] as Dictionary).get("slot", -1)), float(turns[ni2])])
	out.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	return out


# Owner 2026-12-18: "make a flag into an one sided gate the passing direction is towards the cloth". Route slots
# still holding a free-standing flag as an old turn mark ("pass it on its left / right"): they can become one-sided
# flag gates. Mounted flags (on a gate's corner) hang the way the gate holds them and stay turns.
# A placed piece's openings as the race order uses them: a flag (free-standing, or on a gate's corner - owner
# 2026-12-18: "half gates are missing the indicator") has its one-sided gate beside the cloth.
func _item_openings(index: int) -> Array:
	var items: Array = _items()
	if index < 0 or index >= items.size():
		return []
	return main.catalog.openings(str((items[index] as Dictionary).get("gate")))


func _flag_turn_slots() -> Array:
	var out: Array = []
	var items: Array = _items()
	var route: Array = _route()
	for slot: int in route.size():
		var e: Variant = route[slot]
		if not (e is Dictionary) or not (e as Dictionary).has("mark") or Course.is_off(e):
			continue
		var index: int = int((e as Dictionary).get("item", -1))
		if index < 0 or index >= items.size():
			continue
		var item: Dictionary = items[index]
		if not main.catalog.one_sided(str(item.get("gate"))):
			continue
		out.append(slot)
	return out


# The way the line goes past a route node (horizontal, unit): its closest point to the node between the passes
# before and after it; the way from the node before to the one after when there is no line.
func _pass_way(nodes: Array, ni: int) -> Vector3:
	var guide: Node3D = main.course.guide
	var nd: Dictionary = nodes[ni]
	var pole: Vector3 = nd["pos"]
	if guide != null:
		var pts: PackedVector3Array = guide.get("loop_points")
		var loop_s: PackedFloat32Array = guide.get("loop_s")
		var node_s: PackedFloat32Array = guide.get("node_s")
		if pts.size() >= 10 and loop_s.size() == pts.size() and node_s.size() == nodes.size():
			var lap: float = float(guide.get("lap_length"))
			var keyed: Array = []
			for k: int in nodes.size():
				var kind: String = str((nodes[k] as Dictionary).get("type", "cp"))
				if kind == "cp" or kind == "mark":
					keyed.append(k)
			var at: int = keyed.find(ni)
			if at >= 0 and node_s[ni] >= 0.0:
				var s_prev: float = node_s[int(keyed[(at - 1 + keyed.size()) % keyed.size()])]
				var s_next: float = node_s[int(keyed[(at + 1) % keyed.size()])]
				if s_next <= s_prev:
					s_next += lap
				var best_d: float = INF
				var best_i: int = -1
				for i: int in pts.size():
					var s: float = loop_s[i]
					if s < s_prev:
						s += lap
					if s < s_prev or s > s_next:
						continue
					var d: float = Vector2(pts[i].x - pole.x, pts[i].z - pole.z).length()
					if d < best_d:
						best_d = d
						best_i = i
				if best_i >= 0:
					var tan: Vector3 = pts[mini(best_i + 2, pts.size() - 1)] - pts[maxi(best_i - 2, 0)]
					tan.y = 0.0
					if tan.length() > 1e-3:
						return tan.normalized()
	var n: int = nodes.size()
	var way: Vector3 = (nodes[(ni + 1) % n]["pos"] as Vector3) - (nodes[(ni - 1 + n) % n]["pos"] as Vector3)
	way.y = 0.0
	return way.normalized() if way.length() > 1e-3 else Vector3.FORWARD


# Turns these flag marks into one-sided flag gates, kept on the same side: each flag turns on its pole so its cloth
# (and the opening beside it) points to the side the line passes it, its opening square to the way the line goes there,
# flown that way. A drawn line is laid through the new openings again (the stretches either side of each).
func _flags_to_gates(slots: Array) -> int:
	var route: Array = _route()
	var items: Array = _items()
	var nodes: Array = main.course.path_nodes()
	var plan: Array = []
	for sl: Variant in slots:
		var slot: int = int(sl)
		if slot < 0 or slot >= route.size() or not (route[slot] as Dictionary).has("mark"):
			continue
		var ni: int = -1
		for k: int in nodes.size():
			if int((nodes[k] as Dictionary).get("slot", -1)) == slot and str(nodes[k].get("type")) == "mark":
				ni = k
				break
		var t: Vector3 = _pass_way(nodes, ni) if ni >= 0 else Vector3.FORWARD
		plan.append([slot, t])
	if plan.is_empty():
		return 0
	var done: Array = []
	for p: Array in plan:
		var slot2: int = int(p[0])
		var t2: Vector3 = p[1]
		var old: Dictionary = route[slot2]
		var index: int = int(old.get("item", -1))
		var item: Dictionary = items[index]
		# "left": the flag kept on the pilot's left, so the line passes on its right.
		var right: Vector3 = Vector3(-t2.z, 0.0, t2.x)
		var side: Vector3 = right if str(old.get("mark", "left")) == "left" else -right
		var cloth: Vector3 = -side if bool(item.get("mirror", false)) else side
		item["yaw"] = _logical_yaw(index, snappedf(rad_to_deg(atan2(-cloth.z, cloth.x)), 0.1))
		var entry: Dictionary = {"item": index, "opening": 0, "flip": false}
		var auto: Array = old.get("auto", []) if old.get("auto") is Array else []
		if "side" in auto:
			entry["auto"] = ["dir"]
		var f: Dictionary = main.course.checkpoint_frame(entry)
		if not f.is_empty() and (f["dir"] as Vector3).dot(t2) < 0.0:
			entry["flip"] = true
		route[slot2] = entry
		done.append(slot2)
	_remap_skip = true
	if main.course.curve_on():
		_curve_fit_around(done)
	_after_edit(true)
	_set_status("%d flag%s passed like a gate now: through the opening beside the cloth, towards its face (F flips one)" % [done.size(), "" if done.size() == 1 else "s"])
	return done.size()


# The other way round: flag gates in these slots become turns round the flag, on the side their opening is on (the
# flag stays as it stands). A drawn line is laid round them again.
func _flags_to_turns(slots: Array) -> int:
	var route: Array = _route()
	var done: Array = []
	for sl: Variant in slots:
		var slot: int = int(sl)
		if slot < 0 or slot >= route.size():
			continue
		var e: Dictionary = route[slot]
		if e.has("mark") or not main.catalog.one_sided(str((_items()[int(e.get("item", -1))] as Dictionary).get("gate"))):
			continue
		var f: Dictionary = main.course.checkpoint_frame(e)
		if f.is_empty():
			continue
		var d: Vector3 = f["dir"]
		var pole: Vector3 = Course.item_transform(_items()[int(e["item"])]).origin
		var off: Vector3 = (f["pos"] as Vector3) - pole
		# The opening on the pilot's right: the flag is kept on the left.
		var side: String = "left" if Vector3(-d.z, 0.0, d.x).dot(off) > 0.0 else "right"
		var entry: Dictionary = {"item": int(e["item"]), "mark": side}
		# The auto line may pick the side again only where it picked the way before (it turns auto flags too).
		if e.get("auto") is Array and "dir" in (e["auto"] as Array):
			entry["auto"] = ["side", "move"]
		route[slot] = entry
		done.append(slot)
	if done.is_empty():
		return 0
	_remap_skip = true
	if main.course.curve_on():
		_curve_fit_around(done)
	_after_edit(false)
	_set_status("Gone round on the %s now (F: the other side)" % ("flag" if done.size() == 1 else "flags"))
	return done.size()


# Owner 2026-12-18: "if the player can cheat the line its not placed correctly" - a flag the line hardly turns into
# (_flag_cuts). Each such flag tries, in turn, its other side, the other way of taking it (gone round <-> passed like
# a gate) and that on its other side; the first one the line really turns into (FLAG_TURN_MIN or more) with no new
# wrong-way gate, wrong-side flag or kink is kept. The rest stay as they were (those need moving). One undo step.
# Returns [fixed slots with how, slots left].
func _fix_flag_cuts(slots: Array) -> Array:
	var start_at: int = _history_at
	var fixed: Array = []
	var guide: Node3D = main.course.guide
	var todo: Array = slots.duplicate()
	# Round again while something got fixed: one flag fixed can free the one before it.
	for round_i: int in 3:
		var progress: bool = false
		var cut_now: Array = _flag_cuts().map(func(c: Array) -> int: return int(c[0]))
		for sl: Variant in todo:
			var slot: int = int(sl)
			if slot < 0 or slot >= _route().size() or guide == null or not cut_now.has(slot):
				continue
			var base_at: int = _history_at
			var cuts0: int = _flag_cuts().size()
			var gates0: int = _gate_problems().size()
			var flags0: int = _flag_problems().size()
			var sharp0: float = _line_sharpest()
			var tries: Array
			if (_route()[slot] as Dictionary).has("mark"):
				tries = [[["side"], "gone round on its other side"], [["gates"], "passed like a gate"], [["side", "gates"], "passed like a gate on its other side"]]
			else:
				tries = [[["turns", "side", "gates"], "passed on its other side"], [["turns"], "gone round instead"], [["turns", "side"], "gone round on its other side"]]
			var done: String = ""
			for tr: Array in tries:
				for op: String in tr[0]:
					match op:
						"side":
							_flip_slot_side(slot)
						"gates":
							_flags_to_gates([slot])
						"turns":
							_flags_to_turns([slot])
				var cuts: Array = _flag_cuts()
				var cut: bool = cuts.any(func(c: Array) -> bool: return int(c[0]) == slot)
				if not cut and cuts.size() < cuts0 and _gate_problems().size() <= gates0 and _flag_problems().size() <= flags0 and _line_sharpest() <= maxf(sharp0, 65.0):
					done = str(tr[1])
					break
				while _history_at > base_at:
					undo()
			if not done.is_empty():
				# Kept as fixed: the auto line may not pick it back.
				(_route()[slot] as Dictionary).erase("auto")
				fixed.append([slot, done])
				progress = true
		if not progress:
			break
	var left: Array = _flag_cuts().map(func(c: Array) -> int: return int(c[0])).filter(func(x: int) -> bool: return slots.has(x))
	if not fixed.is_empty():
		# All of it one undo step.
		_history.resize(start_at + 1)
		_history_at = start_at
		_after_edit(false)
	var parts: Array = fixed.map(func(f: Array) -> String: return "flag %d %s" % [int(f[0]) + 1, str(f[1])])
	if not left.is_empty():
		parts.append("flag%s %s: no side or way works - move %s towards the line" % ["" if left.size() == 1 else "s", ", ".join(left.map(func(x: Variant) -> String: return str(int(x) + 1))), "it" if left.size() == 1 else "them"])
	_set_status("; ".join(parts))
	return [fixed, left]


# The other side of a flag gone round (a drawn line is laid round it again).
func _flip_slot_side(slot: int) -> void:
	var e: Dictionary = _route()[slot]
	if not e.has("mark"):
		return
	e["mark"] = "left" if str(e["mark"]) == "right" else "right"
	_drop_auto(e, "side")
	_remap_skip = true
	if main.course.curve_on():
		_curve_fit_around([slot])
	_after_edit(false)


# The sharpest turn of the racing line: resampled every 0.25 m, degrees per step (the probes' kink measure).
func _line_sharpest() -> float:
	var guide: Node3D = main.course.guide
	if guide == null:
		return 0.0
	var pts: PackedVector3Array = guide.loop_points
	if pts.size() < 3:
		return 0.0
	var rs: PackedVector3Array = PackedVector3Array([pts[0]])
	var carry: float = 0.0
	for i: int in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var seg: float = a.distance_to(pts[i])
		var at: float = 0.25 - carry
		while at <= seg:
			rs.append(a.lerp(pts[i], at / maxf(seg, 1e-6)))
			at += 0.25
		carry = seg - (at - 0.25)
	var worst: float = 0.0
	for i: int in range(2, rs.size()):
		var u: Vector3 = rs[i - 1] - rs[i - 2]
		var v: Vector3 = rs[i] - rs[i - 1]
		if u.length() > 0.05 and v.length() > 0.05:
			worst = maxf(worst, rad_to_deg(u.angle_to(v)))
	return worst


# Owner 2026-12-18: "always keep the tall flag perpendicular to the gate if its side by side [with] it ... or lock to 90
# degree angles based on how the drone needs to turn" - "these rules are for you only the track maker should be able
# to rotate them how ever". Only where the editor turns a flag itself (the auto line, "Pass it like a gate"): a tall
# set flag (palette "Tall ...") standing free just off a gate's side, in the gate's plane, turns in 90 degree steps
# from that gate, the step nearest the way the line wants its cloth (the turn the drone makes there). The track
# maker's own turns (R, the rotate ring) are never changed.
func _is_tall_flag(gid: String) -> bool:
	var m: RegExMatch = RegEx.create_from_string("^Z[A-Z]([FXN])(T?)(I?)$").search(gid)
	return m != null and m.get_string(2) == "T" and main.catalog.kind(gid) == "flag"


# The gate (or hurdle) a flag stands beside: its pole within 0.75 m of the gate's plane and up to 3 m off its side.
# -1 when none (the nearest one when several).
func _gate_beside_flag(index: int) -> int:
	var items: Array = _items()
	var pole: Vector3 = Course.item_transform(items[index]).origin
	var best: int = -1
	var best_d: float = INF
	for g: int in items.size():
		var it: Dictionary = items[g]
		if g == index or absf(float(it.get("pitch", 0.0))) > 1.0:
			continue
		var gid: String = str(it.get("gate"))
		if not (main.catalog.kind(gid) in ["gate", "hurdle"]):
			continue
		var box: AABB = main.catalog.aabb(gid)
		var p: Vector3 = Course.item_transform(it).affine_inverse() * pole
		if absf(p.z) > 0.75:
			continue
		var off: float = p.x - box.end.x if p.x > 0.0 else box.position.x - p.x
		if off < -0.15 or off > 3.0:
			continue
		if off < best_d:
			best_d = off
			best = g
	return best


# Owner 2026-12-18: "keep the gates perpendicular for slalom too". Flags flown one after another in a row (three or
# more free-standing flags next in the race order, their poles near one straight line): item -> the row's way.
func _slalom_rows() -> Dictionary:
	var out: Dictionary = {}
	var items: Array = _items()
	var run: Array = []
	var route: Array = _route().duplicate()
	route.append(null)
	for e: Variant in route:
		var index: int = -1
		if e is Dictionary and not Course.is_off(e):
			index = int((e as Dictionary).get("item", -1))
		var flag_here: bool = index >= 0 and index < items.size() and main.catalog.one_sided(str((items[index] as Dictionary).get("gate"))) \
				and int((items[index] as Dictionary).get("on", -1)) < 0
		if flag_here and not run.has(index):
			run.append(index)
			continue
		if run.size() >= 3:
			var a: Vector3 = Course.item_transform(items[run[0]]).origin
			var b: Vector3 = Course.item_transform(items[run[run.size() - 1]]).origin
			var way: Vector3 = Vector3(b.x - a.x, 0.0, b.z - a.z)
			if way.length() >= 2.0:
				var dn: Vector3 = way.normalized()
				var band: float = maxf(1.5, way.length() * 0.3)
				var straight: bool = true
				for i: Variant in run:
					var p: Vector3 = Course.item_transform(items[int(i)]).origin - a
					if absf(p.x * dn.z - p.z * dn.x) > band:
						straight = false
				if straight:
					for i2: Variant in run:
						if not out.has(int(i2)):
							out[int(i2)] = dn
		run = [index] if flag_here else []
	return out


# The way a flag's turns are locked to (its cloth then goes in 90 degree steps from it): a tall flag beside a gate
# follows that gate, a flag in a slalom row follows the row, a mini flag always follows something (the gate beside
# it, its row, the nearest gate, the world). Vector3.ZERO: free.
func _flag_lock(index: int, rows: Variant = null) -> Vector3:
	var items: Array = _items()
	if index < 0 or index >= items.size():
		return Vector3.ZERO
	var item: Dictionary = items[index]
	if not main.catalog.one_sided(str(item.get("gate"))):
		return Vector3.ZERO
	# On a gate's corner: in 90 degree steps from that gate.
	var host: int = int(item.get("on", -1))
	if host >= 0:
		if host >= items.size():
			return Vector3.ZERO
		var hz: Vector3 = Course.item_transform(items[host]).basis.z
		hz.y = 0.0
		return hz.normalized() if hz.length() > 1e-3 else Vector3.ZERO
	if _is_tall_flag(str(item.get("gate"))):
		var g: int = _gate_beside_flag(index)
		if g >= 0:
			var gz: Vector3 = Course.item_transform(items[g]).basis.z
			gz.y = 0.0
			if gz.length() > 1e-3:
				return gz.normalized()
	# Poles too (owner 2026-12-18: "same for poles"): passed on one side, always in 90 degree steps.
	# Owner 2026-12-18 "half flags": the set's flags shorter than the tall ones (regular, about half a tall flag's
	# height, and the minis) - every flag but a tall one.
	var mini: bool = not _is_tall_flag(str(item.get("gate")))
	if mini:
		var g2: int = _gate_beside_flag(index)
		if g2 >= 0:
			var gz2: Vector3 = Course.item_transform(items[g2]).basis.z
			gz2.y = 0.0
			if gz2.length() > 1e-3:
				return gz2.normalized()
	var r: Dictionary = rows if rows is Dictionary else _slalom_rows()
	if r.has(index) or not mini:
		return r.get(index, Vector3.ZERO)
	# Owner 2026-12-18: "do the same for half flags one side to pass and always at 90 degree angles": a mini flag on its
	# own goes by the nearest gate, else by the world's axes.
	var pole: Vector3 = Course.item_transform(item).origin
	var best_d: float = INF
	var axis: Vector3 = Vector3(0, 0, 1)
	for k: int in items.size():
		var gid: String = str((items[k] as Dictionary).get("gate"))
		if k == index or not (main.catalog.kind(gid) in ["gate", "hurdle"]):
			continue
		var kxf: Transform3D = Course.item_transform(items[k])
		var d: float = kxf.origin.distance_to(pole)
		var kz: Vector3 = Vector3(kxf.basis.z.x, 0.0, kxf.basis.z.z)
		if d < best_d and kz.length() > 1e-3:
			best_d = d
			axis = kz.normalized()
	return axis


# The yaw a flag may take: for a locked flag (tall beside a gate, or in a slalom row) the one of its four 90 degree
# steps nearest `want`; else `want` itself.
func _square_yaw(index: int, want: float, rows: Variant = null) -> float:
	var n: Vector3 = _flag_lock(index, rows)
	if n == Vector3.ZERO:
		return want
	var across: Vector3 = Vector3(-n.z, 0.0, n.x)
	var best: float = want
	var best_d: float = INF
	for c: Vector3 in [n, -n, across, -across]:
		var y: float = snappedf(rad_to_deg(atan2(-c.z, c.x)), 0.1)
		var d: float = absf(wrapf(y - want, -180.0, 180.0))
		if d < best_d:
			best_d = d
			best = y
	return best


# Owner 2026-12-18: "don't put the flag facing the gate when the player has to go through the gate. logical
# placements" ... "for tall flags". How badly a flag would stand at this yaw: a tall flag's face turned to a gate close
# by (1 each); any flag's opening on a gate's frame or in front of its mouth (5 each). 0: a sensible placement.
func _yaw_penalty(index: int, yaw: float) -> float:
	var items: Array = _items()
	var item: Dictionary = items[index]
	var keep: float = float(item.get("yaw", 0.0))
	item["yaw"] = yaw
	var xf: Transform3D = Course.item_transform(item)
	var f: Dictionary = main.course.checkpoint_frame({"item": index, "opening": 0}) if not _item_openings(index).is_empty() else {}
	item["yaw"] = keep
	var pole: Vector3 = xf.origin
	var face: Vector3 = Vector3(xf.basis.z.x, 0.0, xf.basis.z.z).normalized()
	var samples: Array = []
	if not f.is_empty():
		var oxf: Transform3D = f["xf"]
		var half: Vector2 = (f["size"] as Vector2) * 0.5
		# Along its bottom edge: an opening that starts above a gate's top (a flag on its corner) is clear of it.
		for k: int in 5:
			samples.append(oxf.origin - oxf.basis.y * (half.y - 0.1) + oxf.basis.x * half.x * (float(k) / 2.0 - 1.0))
	var pen: float = 0.0
	var tall: bool = _is_tall_flag(str(item.get("gate")))
	for g: int in items.size():
		var gid: String = str((items[g] as Dictionary).get("gate"))
		if g == index or not (main.catalog.kind(gid) in ["gate", "hurdle"]):
			continue
		var gxf: Transform3D = Course.item_transform(items[g])
		var box: AABB = main.catalog.aabb(gid)
		var mid: Vector3 = gxf * box.get_center()
		var to_g: Vector3 = Vector3(mid.x - pole.x, 0.0, mid.z - pole.z)
		if tall and to_g.length() < 4.5 and to_g.length() > 1e-3 and absf(face.dot(to_g.normalized())) > 0.7:
			pen += 1.0
		var inv: Transform3D = gxf.affine_inverse()
		for p: Variant in samples:
			var q: Vector3 = inv * (p as Vector3)
			var in_x: bool = q.x > box.position.x - 0.3 and q.x < box.end.x + 0.3
			# On the frame (in its plane), or in the mouth's way within a couple of metres in front or behind; not one
			# above the gate (a flag on its corner).
			if in_x and absf(q.z) < 2.0 and q.y < box.end.y - 0.1 and g != int(item.get("on", -1)):
				pen += 5.0
				break
	return pen


# The yaw the editor gives a flag it turns itself (the auto line, "Pass it like a gate"): of the yaws it may take (the
# 90 degree steps of a locked flag, else the wanted one and its quarter turns), the one that makes the pilot follow the
# line (owner 2026-12-18: "place it in a way that the player has to follow the line": `want` puts the opening where
# the line passes, square to its way) and stands sensibly (a quarter turn off the line weighs as much as a tall flag
# facing a gate; an opening in a gate's way more). The 90 degree steps win over the line ("90 degree rule supercedes"):
# a locked flag only ever takes one of them. The track maker's own turns are never changed.
func _logical_yaw(index: int, want: float) -> float:
	var lock: Vector3 = _flag_lock(index)
	var all: Array = []
	if lock != Vector3.ZERO:
		var base: float = _square_yaw(index, want)
		for k: int in 4:
			all.append(wrapf(base + 90.0 * k, -180.0, 180.0))
	else:
		for k2: int in 4:
			all.append(wrapf(want + 90.0 * k2, -180.0, 180.0))
	# The opening stays on the side the line passes the flag (`want` points the cloth there): a turn that puts it on the
	# other side of the pole would change which side the race goes past it.
	var cands: Array = all.filter(func(y: Variant) -> bool: return absf(wrapf(float(y) - want, -180.0, 180.0)) < 89.0)
	if cands.is_empty():
		cands = all
	var best: float = want
	var best_score: float = INF
	for y: Variant in cands:
		var score: float = _yaw_penalty(index, float(y)) * 10.0 + absf(wrapf(float(y) - want, -180.0, 180.0)) / 9.0
		if score < best_score - 1e-6:
			best_score = score
			best = snappedf(float(y), 0.1)
	return best



# ---------------------------------------------------------------------------------------------------- typed values
# Owner 2026-12-21 ("implement them", the track builder review): the selected piece's place typed in - X / Z in metres
# from the middle of its place (the numbers track files keep), height above the ground, turn and tilt in degrees.

func _num_box(value: float, lo: float, hi: float, step: float, suffix: String, tip: String, apply: Callable) -> SpinBox:
	var box: SpinBox = SpinBox.new()
	box.min_value = lo
	box.max_value = hi
	box.step = 0.001 if step < 0.01 else 0.01
	box.custom_arrow_step = step
	box.allow_greater = false
	box.allow_lesser = false
	box.suffix = suffix
	box.select_all_on_focus = true
	box.set_value_no_signal(value)
	box.custom_minimum_size = Vector2(0, 34)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.get_line_edit().custom_minimum_size = Vector2(56, 0)
	box.tooltip_text = tip
	box.value_changed.connect(func(v: float) -> void: _apply_typed.call_deferred(apply, v))
	box.get_line_edit().text_submitted.connect(func(_t: String) -> void: box.get_line_edit().release_focus())
	return box


# A typed value goes in one frame late (the panel it sits in is rebuilt by the edit). If the focus had moved on to the
# next box (Tab), the same box in the rebuilt panel takes it back.
func _apply_typed(apply: Callable, v: float) -> void:
	# The boxes take "nan" / "0/0" as typed text: never let that into the track (it reaches the line, the colliders
	# and the files). The panel is rebuilt to show the value the piece still has.
	if not is_finite(v):
		_set_status("That is not a number")
		_refresh_selection()
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	var key: String = ""
	if focus != null and focus.get_parent() is SpinBox:
		key = str(focus.get_parent().get_meta("num_key", ""))
	apply.call(v)
	if key == "":
		return
	for sb: Node in _sel_box.find_children("*", "SpinBox", true, false):
		if str(sb.get_meta("num_key", "")) == key:
			(sb as SpinBox).get_line_edit().grab_focus()
			break


func _num_row(parts: Array) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for p: Variant in parts:
		if p is String:
			var l: Label = UI.label(str(p), &"HintLabel", 14)
			row.add_child(l)
		else:
			row.add_child(p as Control)
	return row


func _transform_panel(index: int) -> void:
	var item: Dictionary = _items()[index]
	var gid: String = str(item.get("gate"))
	var stacked: bool = int(item.get("on", -1)) >= 0
	var p: Vector3 = Game.vec3(item.get("pos"))
	var c: Vector3 = main.tracks.zone_center(_zone())
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	if stacked or _grid_only():
		# The whoop room keeps every piece on its grid and square (cycle_snap refuses free moves there too).
		box.add_child(_wrap_hint("Stands on another piece: it moves and turns with the one below." if stacked
				else "A whoop track keeps its pieces on its grid: drag the arrows or the ring to move and turn them."))
		_sel_box.add_child(box)
		return
	var x_box: SpinBox = _num_box(snappedf(p.x - c.x, 0.01), -400.0, 400.0, 0.1, " m", "East (+) / west (-) of the middle of the place, in metres",
			func(v: float) -> void: _set_place(index, Vector2(v + c.x, float(Game.vec3(_items()[index].get("pos")).z))))
	var z_box: SpinBox = _num_box(snappedf(p.z - c.z, 0.01), -400.0, 400.0, 0.1, " m", "South (+) / north (-) of the middle of the place, in metres",
			func(v: float) -> void: _set_place(index, Vector2(float(Game.vec3(_items()[index].get("pos")).x), v + c.z)))
	x_box.set_meta("num_key", "x")
	z_box.set_meta("num_key", "z")
	box.add_child(_num_row(["X", x_box, "Z", z_box]))
	var yaw_box: SpinBox = _num_box(snappedf(float(item.get("yaw", 0.0)), 0.1), -180.0, 180.0, _yaw_step(), "°", "Turn: the heading in degrees (Q / E turn by the turn increment)",
			func(v: float) -> void: _set_turn(index, v))
	yaw_box.set_meta("num_key", "turn")
	var parts: Array = ["Turn", yaw_box]
	# Tilt: a gate leaning forward or back on its feet (building blocks tip in quarter turns with the ring instead).
	if not CUBES.has(gid) and not LATTICE.has(gid) and not main.catalog.openings(gid).is_empty():
		var tilt_box: SpinBox = _num_box(snappedf(float(item.get("pitch", 0.0)), 0.1), -75.0, 75.0, 5.0, "°", "Tilt: lean the gate forward (+) or back (-) on its feet, in degrees",
				func(v: float) -> void: _set_tilt(index, v))
		tilt_box.set_meta("num_key", "tilt")
		if not _dependents(index).is_empty():
			tilt_box.editable = false
			tilt_box.tooltip_text = "Tilt: only a gate on its own leans (this one has others on it or beside it)"
		parts += ["Tilt", tilt_box]
	box.add_child(_num_row(parts))
	if not _can_lift(gid):
		var ground: float = main.course.ground_at(p, p.y + 0.6)
		var h_box: SpinBox = _num_box(snappedf(p.y - ground, 0.01), 0.0, 30.0, 0.25, " m", "Height above the ground: 0 stands on it; higher hangs the piece in the air",
				func(v: float) -> void: _set_height(index, v))
		h_box.set_meta("num_key", "height")
		box.add_child(_num_row(["Height", h_box]))
	_sel_box.add_child(box)


# Moves a piece (and what stands on or beside it) to a new spot on the map, keeping its height above the ground.
func _set_place(index: int, xz: Vector2) -> void:
	if index < 0 or index >= _items().size():
		return
	var item: Dictionary = _items()[index]
	var p: Vector3 = Game.vec3(item.get("pos"))
	var lo: Vector3 = main.tracks.map_min()
	var hi: Vector3 = main.tracks.map_max()
	var to: Vector3 = Vector3(clampf(xz.x, lo.x, hi.x), p.y, clampf(xz.y, lo.z, hi.z))
	# What stands on it or beside it moves along: the move is cut short so none of them goes past the fence either.
	for dep: int in _dependents(index):
		var q: Vector3 = Game.vec3(_items()[dep].get("pos"))
		var off: Vector3 = q - p
		to.x = clampf(to.x, lo.x - minf(off.x, 0.0), hi.x - maxf(off.x, 0.0))
		to.z = clampf(to.z, lo.z - minf(off.z, 0.0), hi.z - maxf(off.z, 0.0))
	if to.distance_to(p) < 0.0005:
		return
	var above: float = p.y - main.course.ground_at(p, p.y + 0.6)
	to.y = main.course.ground_at(to, p.y + 0.6) + above
	_shift_stack(index, to - p)
	item.erase("beside")          # typed away from the piece it was beside: on its own now, as after a drag
	_after_edit(true)
	var c: Vector3 = main.tracks.zone_center(_zone())
	_set_status("Moved to %.2f, %.2f" % [to.x - c.x, to.z - c.z])


# The turn typed for the piece the panel shows, even if the selection changed before it went in (a click elsewhere
# commits the box): that piece is turned on its own, then the selection is put back.
func _set_turn(index: int, v: float) -> void:
	if index < 0 or index >= _items().size():
		return
	var delta: float = wrapf(v - float(_items()[index].get("yaw", 0.0)), -180.0, 180.0)
	if absf(delta) <= 0.005:
		return
	var keep_sel: int = selected
	var keep_multi: Array = _multi.duplicate()
	var other: bool = keep_sel != index or not keep_multi.is_empty()
	if other:
		selected = index
		_multi.clear()
	rotate_selected(delta)
	if other:
		selected = keep_sel
		_multi = keep_multi
		_refresh_selection()


func _set_height(index: int, h: float) -> void:
	if index < 0 or index >= _items().size():
		return
	var p: Vector3 = Game.vec3(_items()[index].get("pos"))
	var ground: float = main.course.ground_at(p, p.y + 0.6)
	var dy: float = ground + maxf(h, 0.0) - p.y
	if absf(dy) < 0.0005:
		return
	_shift_stack(index, Vector3(0, dy, 0))
	_set_status("Height %.2f m" % maxf(h, 0.0))
	_after_edit(true)


func _set_tilt(index: int, degrees: float) -> void:
	if index < 0 or index >= _items().size():
		return
	var item: Dictionary = _items()[index]
	var t: float = clampf(snappedf(degrees, 0.1), -75.0, 75.0)
	if absf(t - float(item.get("pitch", 0.0))) < 0.05:
		return
	if absf(t) < 0.05:
		item.erase("pitch")
	else:
		item["pitch"] = t
	_set_status("Tilted %+.0f°" % t if absf(t) >= 0.05 else "Upright")
	_after_edit(true)


# ---------------------------------------------------------------------------------------------------- nothing selected
# The panel with nothing selected (owner 2026-12-21, the builder review): tabs for the race order list, the placement
# checks, the track's details, sharing and the camera, one open at a time.

const HOME_TABS: Array = [["order", "list", "Race order: every pass in flying order (drag a row, or the arrows, to move it)", "Order"],
		["checks", "warning", "Checks: pieces in each other, gates left out of the race order", "Checks"],
		["info", "info", "Track details: author and what it is based on", "Info"],
		["share", "share", "Share: the file to send, a share code, the My Tracks folder", "Share"],
		["views", "camera", "Camera: saved views, the pilot's eye and the preview shot for the Racing menu", "Views"]]
var _home_tab: String = "order"


func _home_panel() -> void:
	var counts: Vector2i = RacePage.route_counts(track)
	_sel_box.add_child(UI.label("Race order: %d gate%s, %d flag%s  ·  %d objects" % [counts.x, "" if counts.x == 1 else "s", counts.y, "" if counts.y == 1 else "s", _items().size()], &"", 17))
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	var problem_list: Array = _placement_problems()
	var problems: int = problem_list.size()
	for spec: Array in HOME_TABS:
		var key: String = str(spec[0])
		var b: Button = _tool_button(str(spec[1]), str(spec[2]))
		b.custom_minimum_size = Vector2(44, 40)
		UI.caption(b, str(spec[3]), 12, 56)
		b.toggle_mode = true
		b.set_pressed_no_signal(key == _home_tab)
		if key == "checks" and problems > 0:
			b.modulate = Color(1.0, 0.75, 0.45)
			b.tooltip_text += "\n%d to look at" % problems
		b.pressed.connect(func() -> void:
			_home_tab = key
			_refresh_selection())
		tabs.add_child(b)
	_sel_box.add_child(tabs)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_sel_box.add_child(box)
	match _home_tab:
		"order":
			_order_tab(box)
		"checks":
			_checks_tab(box, problem_list)
		"info":
			_info_tab(box)
		"share":
			_share_tab(box)
		_:
			_views_tab(box)


func _wrap_hint(text: String) -> Label:
	var l: Label = UI.label(text, &"HintLabel", 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _views_tab(box: VBoxContainer) -> void:
	# The camera the track is shown with in the Racing menu.
	var has_preview: bool = track.get("preview") is Dictionary
	box.add_child(UI.label("Preview camera: " + ("set by you" if has_preview else "automatic"), &"", 16))
	box.add_child(_wrap_hint("Move the view to the shot you want the track shown with in the Racing menu, then press Use this view."))
	var cam_line: HBoxContainer = HBoxContainer.new()
	cam_line.add_theme_constant_override("separation", 6)
	var use: Button = UI.button("Use this view", true, Vector2(0, 36))
	use.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	use.pressed.connect(func() -> void:
		var shot: Dictionary = main.overview.current_shot()
		track["preview"] = {"pos": Game.arr3(shot["pos"]), "look": Game.arr3(shot["look"]), "fov": snappedf(float(shot["fov"]), 0.1)}
		_mark_dirty()
		_set_status("Preview camera set")
		_refresh_selection())
	cam_line.add_child(use)
	var auto_cam: Button = UI.button("Automatic", false, Vector2(0, 36))
	auto_cam.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auto_cam.disabled = not has_preview
	auto_cam.pressed.connect(func() -> void:
		track.erase("preview")
		_mark_dirty()
		_refresh_selection())
	cam_line.add_child(auto_cam)
	box.add_child(cam_line)
	if has_preview:
		var look: Button = UI.button("Show the preview shot", false, Vector2(0, 34))
		look.pressed.connect(func() -> void:
			var p: Dictionary = track["preview"]
			main.overview.fly_to(Game.vec3(p.get("pos")), Game.vec3(p.get("look")), float(p.get("fov", 55.0))))
		box.add_child(look)
	_views_extra(box)


# ---- race order list (owner 2026-12-21: no list of the order, no drag-reorder, no reverse)

func _slot_title(slot: int) -> String:
	var e: Dictionary = _route()[slot]
	var idx: int = int(e.get("item", -1))
	var name_text: String = "?"
	if idx >= 0 and idx < _items().size():
		var gid: String = str(_items()[idx].get("gate"))
		name_text = str(main.catalog.info(gid).get("name", gid))
	if e.has("mark"):
		name_text += "  ·  on its %s" % str(e["mark"])
	elif e.get("plane") is Dictionary:
		name_text = _plane_name(e).substr(0, 1).to_upper() + _plane_name(e).substr(1) + "  ·  RaceGOW"
	elif _item_openings(idx).size() > 1:
		name_text = _opening_name(idx, int(e.get("opening", 0))) + "  ·  " + name_text      # (what tells it apart first: long rows are cut off)
	if bool(e.get("flip", false)) and not e.has("mark") and not (e.get("plane") is Dictionary):
		name_text += "  ·  flipped"
	if Course.is_off(e):
		name_text += "  ·  not connected"
	return name_text


func _order_tab(box: VBoxContainer) -> void:
	var route: Array = _route()
	if route.is_empty():
		box.add_child(_wrap_hint("No race order yet. New gates stay out of it until you connect them: Line tool (3), drag from a gate's centre dot to the next one. Or select a gate and press Add to the race order."))
		return
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	var note: Label = _wrap_hint("Click a row to select it, drag a row to move it.")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(note)
	var rev: Button = UI.icon_text_button("reverse", "Reverse", false, Vector2(0, 34), 18)
	rev.tooltip_text = "Fly the whole race the other way round: the same start gate, every gate flown backwards, flags gone round on\nthe other side. A drawn racing line is reset (it was drawn for the other way) and the start pad is placed again."
	rev.disabled = route.size() < 3
	rev.pressed.connect(_reverse_route)
	head.add_child(rev)
	box.add_child(head)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, clampf(float(route.size()) * 40.0, 40.0, 300.0))
	box.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for slot: int in route.size():
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 4)
		var row: Button = UI.button("%d   %s" % [slot + 1, _slot_title(slot)], false, Vector2(0, 36))
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.clip_text = true
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_theme_font_size_override("font_size", 15)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if Course.is_off(route[slot]):
			row.modulate = Color(1, 1, 1, 0.5)
		row.pressed.connect(func() -> void:
			var idx: int = int((_route()[slot] as Dictionary).get("item", -1))
			if idx >= 0 and idx < _items().size():
				selected = idx
				_multi.clear()
				_refresh_selection()
				focus_selected())
		row.set_drag_forwarding(
			func(_at: Vector2) -> Variant:
				var ghost: Label = UI.label("%d   %s" % [slot + 1, _slot_title(slot)], &"", 15)
				row.set_drag_preview(ghost)
				return {"zr_slot": slot},
			func(_at: Vector2, data: Variant) -> bool: return data is Dictionary and (data as Dictionary).has("zr_slot"),
			func(_at: Vector2, data: Variant) -> void: _move_route(int((data as Dictionary)["zr_slot"]), slot))
		line.add_child(row)
		# (outlined on the map while the pointer is on its row)
		row.mouse_entered.connect(func() -> void:
			var pass_entry: Dictionary = _route()[slot]
			_mark_frame(main.course.checkpoint_frame(pass_entry) if not pass_entry.has("mark") else {}))
		row.mouse_exited.connect(_mark_frame.bind({}))
		_order_buttons(line, slot, 34.0)
		list.add_child(line)


func _move_route(from: int, to: int) -> void:
	var route: Array = _route()
	if from == to or from < 0 or to < 0 or from >= route.size() or to >= route.size():
		return
	var first: Variant = route[0]
	var entry: Variant = route.pop_at(from)
	route.insert(to, entry)
	var note: String = _pad_follows_first(first)
	_set_status("Race order: %d -> %d%s" % [from + 1, to + 1, note])
	_after_edit(false)


func _reverse_route() -> void:
	var route: Array = _route()
	if route.size() < 3:
		return
	var rest: Array = route.slice(1)
	rest.reverse()
	var turned: Array = [route[0]] + rest
	for e: Variant in turned:
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		if d.has("mark"):
			d["mark"] = "left" if str(d["mark"]) == "right" else "right"
			_drop_auto(d, "side")
		elif not bool(d.get("either", false)):
			d["flip"] = not bool(d.get("flip", false))
			_drop_auto(d, "dir")
		for key: String in ["h_in", "h_out", "arc"]:
			d.erase(key)
	route.clear()
	route.append_array(turned)
	var had_line: bool = track.has("line_shape") or track.has("line_curve")
	track.erase("line_shape")
	track.erase("line_curve")
	_line_sel = -1
	_line_multi.clear()
	# A hand-placed start pad faced the old way into gate 1: it is placed again for the new direction.
	var spawn: Dictionary = track.get("spawn", {})
	var pad_reset: bool = not bool(spawn.get("auto", true))
	if pad_reset:
		spawn["auto"] = true
		track["spawn"] = spawn
	_after_edit(true)
	var notes: Array = []
	if had_line:
		notes.append("the drawn racing line was reset")
	if pad_reset:
		notes.append("the start pad was placed again")
	_set_status("Race order reversed" + (" (%s)" % ", ".join(notes) if not notes.is_empty() else ""))


# ---- placement checks (owner 2026-12-21: no overlap or placement checks, no list of gates left out of the order)

func _root_of(i: int) -> int:
	var items: Array = _items()
	var at: int = i
	var guard: int = 0
	while guard < 64:
		guard += 1
		var it: Dictionary = items[at]
		var up: int = int(it.get("on", -1))
		if up < 0:
			up = int(it.get("beside", -1))
		if up < 0 or up >= items.size():
			return at
		at = up
	return at


func _footprint(i: int) -> Dictionary:
	var item: Dictionary = _items()[i]
	var xf: Transform3D = Course.item_transform(item)
	var bb: AABB = main.catalog.aabb(str(item.get("gate")))
	var lo: float = INF
	var hi: float = -INF
	for k: int in 8:
		var y: float = (xf * bb.get_endpoint(k)).y
		lo = minf(lo, y)
		hi = maxf(hi, y)
	var c3: Vector3 = xf * bb.get_center()
	var ax: Vector3 = xf.basis.x
	var az: Vector3 = xf.basis.z
	var ax2: Vector2 = Vector2(ax.x, ax.z)
	var az2: Vector2 = Vector2(az.x, az.z)
	ax2 = ax2.normalized() if ax2.length() > 0.01 else Vector2(1, 0)
	az2 = az2.normalized() if az2.length() > 0.01 else Vector2(0, 1)
	# A little inside the real outline: pieces built to touch (a flag at a gate's post, lattice cells) are fine.
	return {"c": Vector2(c3.x, c3.z), "ax": ax2, "az": az2, "hx": maxf(bb.size.x * 0.5 * 0.88 - 0.02, 0.01),
			"hz": maxf(bb.size.z * 0.5 * 0.88 - 0.02, 0.01), "y0": lo, "y1": hi}


static func _footprints_cross(a: Dictionary, b: Dictionary) -> bool:
	if float(a["y1"]) <= float(b["y0"]) + 0.02 or float(b["y1"]) <= float(a["y0"]) + 0.02:
		return false
	var d: Vector2 = (b["c"] as Vector2) - (a["c"] as Vector2)
	for n: Vector2 in [a["ax"], a["az"], b["ax"], b["az"]]:
		var ra: float = float(a["hx"]) * absf((a["ax"] as Vector2).dot(n)) + float(a["hz"]) * absf((a["az"] as Vector2).dot(n))
		var rb: float = float(b["hx"]) * absf((b["ax"] as Vector2).dot(n)) + float(b["hz"]) * absf((b["az"] as Vector2).dot(n))
		if absf(d.dot(n)) >= ra + rb:
			return false
	return true


# [{ "text": what is wrong, "items": [indices to select] }]
func _placement_problems() -> Array:
	var out: Array = []
	var items: Array = _items()
	var n: int = items.size()
	var feet: Array = []
	var roots: Array = []
	for i: int in n:
		feet.append(_footprint(i))
		roots.append(_root_of(i))
	var pairs: Array = []
	for i: int in n:
		for j: int in range(i + 1, n):
			if int(roots[i]) == int(roots[j]):
				continue
			if _footprints_cross(feet[i], feet[j]):
				pairs.append([i, j])
	for pr: Array in pairs.slice(0, 12):
		var a: String = str(main.catalog.info(str(items[int(pr[0])].get("gate"))).get("name", "piece"))
		var b: String = str(main.catalog.info(str(items[int(pr[1])].get("gate"))).get("name", "piece"))
		out.append({"text": "%s and %s stand in each other" % [a, b], "items": pr})
	if pairs.size() > 12:
		out.append({"text": "... and %d more pairs in each other" % (pairs.size() - 12), "items": []})
	var left_out: Array = []
	for i: int in n:
		var gid: String = str(items[i].get("gate"))
		if CUBES.has(gid) or main.catalog.one_sided(gid) or main.catalog.openings(gid).is_empty():
			continue
		if int(items[i].get("on", -1)) >= 0 and STACK_BASE.has(gid):
			continue
		if _route_slots(i).is_empty():
			# Part of a stack or a side-by-side group that is flown: a spare opening of the group, not a forgotten gate.
			var flown_group: bool = false
			for j: int in n:
				if j != i and int(roots[j]) == int(roots[i]) and not _route_slots(j).is_empty():
					flown_group = true
					break
			if not flown_group:
				left_out.append(i)
	if not left_out.is_empty():
		out.append({"text": "%d gate%s not in the race order" % [left_out.size(), "" if left_out.size() == 1 else "s"], "items": left_out})
	var off: Array = []
	for slot: int in _route().size():
		if Course.is_off(_route()[slot]):
			off.append(int((_route()[slot] as Dictionary).get("item", -1)))
	if not off.is_empty():
		out.append({"text": "%d pass%s not connected (skipped in the race)" % [off.size(), "" if off.size() == 1 else "es"], "items": off})
	return out


func _checks_tab(box: VBoxContainer, problems: Array) -> void:
	if problems.is_empty():
		var ok: Label = _wrap_hint("Nothing to fix: no pieces in each other, every gate is in the race order.")
		ok.add_theme_color_override("font_color", UI.GREEN)
		box.add_child(ok)
		return
	for pr: Dictionary in problems:
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		var l: Label = UI.label(str(pr["text"]), &"", 15, Color(1.0, 0.75, 0.45))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(l)
		var sel_items: Array = pr["items"]
		if not sel_items.is_empty():
			var show: Button = UI.button("Show", false, Vector2(72, 34))
			show.tooltip_text = "Select them and frame them in the view"
			show.pressed.connect(func() -> void:
				selected = int(sel_items[0])
				_multi = sel_items.slice(1)
				_refresh_selection()
				focus_selected())
			line.add_child(show)
		box.add_child(line)


# ---- track details and sharing (owner 2026-12-21 builder review asked for an editable author and sharing from the builder)

func _info_tab(box: VBoxContainer) -> void:
	var author: LineEdit = LineEdit.new()
	author.text = str(track.get("author", ""))
	author.placeholder_text = "Who built it"
	author.max_length = 32
	author.custom_minimum_size = Vector2(0, 36)
	author.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	author.text_changed.connect(func(t: String) -> void:
		if t.strip_edges() == "":
			track.erase("author")
		else:
			track["author"] = t.strip_edges()
		_mark_dirty())
	author.text_submitted.connect(func(_t: String) -> void: author.release_focus())
	box.add_child(_num_row(["Author", author]))
	var origin: Variant = track.get("based_on")
	if origin is Dictionary and str((origin as Dictionary).get("name", "")) != "":
		box.add_child(_wrap_hint("Based on: %s" % str(origin["name"])))
	box.add_child(_wrap_hint("Laps (top bar): 1 to 50. The drone is set while the track is new (Drone button)."))


func _share_tab(box: VBoxContainer) -> void:
	var row1: HBoxContainer = HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	var file_b: Button = UI.icon_text_button("export", "Share file", true, Vector2(0, 38), 18)
	file_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_b.tooltip_text = "Saves the track and shows its file in My Tracks. With the mod it goes into the My Tracks folder, without the mod into mods\\races"
	file_b.pressed.connect(func() -> void:
		if save():
			main.show_file(str(track.get("id")))
			_set_status("Saved: send this file"))
	row1.add_child(file_b)
	var code_b: Button = UI.icon_text_button("copy", "Copy share code", false, Vector2(0, 38), 18)
	code_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_b.tooltip_text = "The whole track packed into one line of text, copied to the clipboard. To take one in: Racing page, Track Editor, Paste a share code"
	code_b.pressed.connect(func() -> void:
		var code: String = main.tracks.share_code(track)
		DisplayServer.clipboard_set(code)
		_set_status("Share code copied (%d characters)" % code.length()))
	row1.add_child(code_b)
	box.add_child(row1)
	box.add_child(_wrap_hint("Send the file: in another player's My Tracks folder it is on their Racing page at once. It also runs in the game without the mod."))
	var b: Button = UI.icon_text_button("folder", "My Tracks folder", false, Vector2(0, 36), 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = "Open the folder in Explorer. A track file from someone else put in there shows up by itself"
	b.pressed.connect(func() -> void: main.open_tracks_folder())
	box.add_child(b)


# ---- camera (owner 2026-12-21: no camera bookmarks, no pilot's view)

const VIEW_SLOTS: int = 4
var _eye_slot: int = -1


func _views_extra(box: VBoxContainer) -> void:
	box.add_child(HSeparator.new())
	box.add_child(UI.label("Saved views (kept with the track)", &"", 16))
	var views: Array = track.get("views", []) if track.get("views") is Array else []
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for k: int in VIEW_SLOTS:
		var has: bool = k < views.size() and views[k] is Dictionary and not (views[k] as Dictionary).is_empty()
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 4)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var go: Button = UI.icon_text_button("bookmark", "View %d" % (k + 1), false, Vector2(0, 34), 16)
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.disabled = not has
		go.tooltip_text = "Go to saved view %d (Shift + F%d)" % [k + 1, k + 1]
		go.pressed.connect(go_view.bind(k))
		line.add_child(go)
		var keep: Button = UI.icon_button("save", "Save the view you have now as view %d (Ctrl + F%d)" % [k + 1, k + 1], 34, 18)
		keep.pressed.connect(save_view.bind(k))
		line.add_child(keep)
		grid.add_child(line)
	box.add_child(grid)
	box.add_child(HSeparator.new())
	var eye: HBoxContainer = HBoxContainer.new()
	eye.add_theme_constant_override("separation", 4)
	var prev: Button = UI.icon_button("chevron_left", "Pilot's eye at the gate before", 36, 18)
	prev.pressed.connect(func() -> void: pilot_eye(_eye_slot - 1))
	eye.add_child(prev)
	var look: Button = UI.icon_text_button("fpv", "Pilot's eye" if _eye_slot < 0 else "Pilot's eye: order %d" % (_eye_slot + 1), false, Vector2(0, 36), 18)
	look.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	look.tooltip_text = "What the pilot sees coming into a gate: from the start pad, then gate by gate with the arrows (V)"
	look.pressed.connect(func() -> void: pilot_eye(_eye_slot))
	eye.add_child(look)
	var nxt: Button = UI.icon_button("chevron_right", "Pilot's eye at the next gate", 36, 18)
	nxt.pressed.connect(func() -> void: pilot_eye(_eye_slot + 1))
	eye.add_child(nxt)
	box.add_child(eye)


func save_view(k: int) -> void:
	var views: Array = track.get("views", []) if track.get("views") is Array else []
	while views.size() <= k:
		views.append({})
	var shot: Dictionary = main.overview.current_shot()
	views[k] = {"pos": Game.arr3(shot["pos"]), "look": Game.arr3(shot["look"]), "fov": snappedf(float(shot["fov"]), 0.1)}
	track["views"] = views
	_mark_dirty()
	_set_status("View %d saved" % (k + 1))
	if selected < 0:
		_refresh_selection()


func go_view(k: int) -> void:
	var views: Array = track.get("views", []) if track.get("views") is Array else []
	if k < 0 or k >= views.size() or not (views[k] is Dictionary) or (views[k] as Dictionary).is_empty():
		_set_status("No view %d saved yet (Ctrl + F%d saves it)" % [k + 1, k + 1])
		return
	var v: Dictionary = views[k]
	main.overview.set_ortho(false)
	_sync_view_buttons()
	main.overview.fly_to(Game.vec3(v.get("pos")), Game.vec3(v.get("look")), float(v.get("fov", 55.0)))
	_set_status("View %d" % (k + 1))


# The view from the drone: -1 = on the start pad looking down the start, else just before the race order's pass `slot`,
# at its height, looking through it.
func pilot_eye(slot: int) -> void:
	var route: Array = _route()
	var hint: float = main.course.scale_hint()
	slot = clampi(slot, -1, route.size() - 1)
	_eye_slot = slot
	var pos: Vector3
	var look: Vector3
	if slot < 0:
		var xf: Transform3D = main.course.spawn_transform()
		pos = xf.origin + Vector3(0, 0.25 * minf(hint / 3.0, 1.0) + 0.1, 0)
		look = pos - xf.basis.z * 6.0
	else:
		var f: Dictionary = {} if Course.is_mark(route[slot]) else main.course.checkpoint_frame(route[slot])
		if f.is_empty():
			# A flag turn: look at the flag from back along the way the line comes in.
			var it: Dictionary = _items()[int((route[slot] as Dictionary).get("item", 0))]
			var at: Vector3 = Game.vec3(it.get("pos")) + Vector3(0, 0.6 * minf(hint / 3.0, 1.0), 0)
			var from: Vector3 = main.course.spawn_transform().origin if slot == 0 else at + Vector3(hint * 2.0, 0, 0)
			if slot > 0:
				var pf: Dictionary = main.course.checkpoint_frame(route[slot - 1])
				if not pf.is_empty():
					from = (pf["xf"] as Transform3D).origin
			var way: Vector3 = (at - from)
			way.y = 0.0
			way = way.normalized() if way.length() > 0.1 else Vector3.FORWARD
			pos = at - way * hint * 2.5
			look = at
		else:
			var gx: Transform3D = f["xf"]
			var fwd: Vector3 = gx.basis.z.normalized()
			pos = gx.origin - fwd * maxf(hint * 1.6, 1.0)
			look = gx.origin + fwd * hint
	main.overview.set_ortho(false)
	_sync_view_buttons()
	main.overview.fly_to(pos, look, 80.0)
	_set_status("Pilot's eye: " + ("start pad" if slot < 0 else "order %d of %d" % [slot + 1, route.size()]))
	if selected < 0 and tool_mode != "line":
		_refresh_selection()


# ---------------------------------------------------------------------------------------------------- copy, pieces, mirror, array
# Owner 2026-12-21 (builder review): copy and paste between tracks, your own saved pieces (a group of gates kept to
# place again on any track), mirror and array tools.

const CLIP_PATH: String = "user://racemod/data/clipboard.json"
const PIECES_DIR: String = "user://racemod/data/pieces"
var _clip: Dictionary = {}
var _group_tool: String = ""
var _piece_name_focus: bool = false
var _array_count: int = 3
var _array_step: float = 4.0
var _array_way: String = "ahead"
var _array_order: bool = true


# The selection with everything standing on or beside it, in a stable order.
func _copy_set(sel: Array) -> Array:
	var out: Array = []
	for i: int in _selection_roots(sel):
		for j: int in [i] + _dependents(i):
			if not out.has(j):
				out.append(j)
	return out


# Pieces as a group: positions from the first piece, "on" / "beside" as indices into the group.
func _group_of(sel: Array) -> Dictionary:
	var set_i: Array = _copy_set(sel)
	if set_i.is_empty():
		return {}
	var items: Array = _items()
	var anchor: Vector3 = Game.vec3(items[int(set_i[0])].get("pos"))
	var local: Dictionary = {}
	for k: int in set_i.size():
		local[int(set_i[k])] = k
	var out: Array = []
	for orig: int in set_i:
		var c: Dictionary = (items[orig] as Dictionary).duplicate(true)
		c["pos"] = Game.arr3(Game.vec3(c.get("pos")) - anchor)
		var on: int = int(c.get("on", -1))
		c["on"] = int(local.get(on, -1)) if on >= 0 else -1
		if c.has("beside"):
			if local.has(int(c["beside"])):
				c["beside"] = int(local[int(c["beside"])])
			else:
				c.erase("beside")
		out.append(c)
	return {"items": out}


# Adds a group at `at` (its first piece there on the ground) and picks it up to place with the mouse.
func _place_group(group: Dictionary, what: String) -> void:
	var g_items: Array = group.get("items", [])
	if g_items.is_empty():
		return
	if tool_mode == "line":
		set_tool("move")          # pieces are placed with the gate tool
	if not _drag.is_empty():
		_cancel_drag()
	var items: Array = _items()
	var base: int = items.size()
	var at: Vector3 = main.overview.target()
	at.y = main.course.ground_at(at, at.y + 2.0)
	# New index of each group piece. A piece this game does not have is left out, and so is what stood on it or
	# beside it, so every "on" / "beside" still points at the right piece.
	var new_of: Dictionary = {}
	for k: int in g_items.size():
		if not (g_items[k] is Dictionary):
			continue
		var c0: Dictionary = g_items[k]
		# Unknown pieces, and numbers no piece can have (a hand-edited or damaged clipboard / piece file).
		if not main.catalog.gates.has(str(c0.get("gate"))) or not main.tracks._vec_ok(c0.get("pos"), 2000.0) \
				or not main.tracks._num_ok(c0.get("yaw", 0.0), 1e6) or not main.tracks._num_ok(c0.get("pitch", 0.0), 90.0):
			continue
		var on0: int = int(c0.get("on", -1))
		var by0: int = int(c0.get("beside", -1))
		if (on0 >= 0 and not new_of.has(on0)) or (by0 >= 0 and not new_of.has(by0)):
			continue
		new_of[k] = base + new_of.size()
	if new_of.is_empty():
		_set_status("%s: none of its pieces exist in this version of the game" % what)
		return
	# The group stands on the ground by its lowest free-standing piece (heights are kept from the first piece copied:
	# when that one hung in the air, the rest went under the ground).
	var low: float = INF
	for k1: int in new_of:
		if int((g_items[k1] as Dictionary).get("on", -1)) < 0:
			low = minf(low, Game.vec3((g_items[k1] as Dictionary).get("pos")).y)
	if is_finite(low):
		at.y -= low
	var roots: Array = []
	for k: int in g_items.size():
		if not new_of.has(k):
			continue
		var c: Dictionary = (g_items[k] as Dictionary).duplicate(true)
		c["pos"] = Game.arr3(at + Game.vec3(c.get("pos")))
		var on: int = int(c.get("on", -1))
		c["on"] = int(new_of[on]) if on >= 0 else -1
		if c.has("beside"):
			c["beside"] = int(new_of[int(c["beside"])])
		elif on < 0:
			roots.append(int(new_of[k]))
		items.append(c)
	selected = int(roots[0])
	_multi = roots.slice(1)
	_after_edit(true)
	_begin_move(selected)
	var left: int = g_items.size() - new_of.size()
	_set_status("%s: %d piece%s, move and click to place%s" % [what, new_of.size(), "" if new_of.size() == 1 else "s",
			"" if left == 0 else " (%d left out: not in this version of the game, or unreadable)" % left])


func copy_selection() -> void:
	var sel: Array = _selection()
	if sel.is_empty():
		_set_status("Select the pieces to copy first")
		return
	_clip = _group_of(sel)
	Game.write_json(CLIP_PATH, _clip)
	_set_status("Copied %d piece%s (Ctrl + V pastes, on this or any other track)" % [(_clip["items"] as Array).size(), "" if (_clip["items"] as Array).size() == 1 else "s"])


func paste_clip() -> void:
	if _clip.is_empty():
		var saved: Variant = Game.read_json(CLIP_PATH)
		if saved is Dictionary:
			_clip = saved
	if _clip.is_empty():
		_set_status("Nothing copied yet (Ctrl + C copies the selection)")
		return
	_place_group(_clip, "Pasted")


# ---- your own pieces: a saved group, shown under "Mine" in the palette
func _pieces() -> Array:
	var out: Array = []
	DirAccess.make_dir_recursive_absolute(PIECES_DIR)
	for file: String in DirAccess.get_files_at(PIECES_DIR):
		if file.get_extension() != "json":
			continue
		var data: Variant = Game.read_json(PIECES_DIR.path_join(file))
		if data is Dictionary and (data as Dictionary).get("items") is Array:
			(data as Dictionary)["_path"] = PIECES_DIR.path_join(file)
			out.append(data)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0)
	return out


func save_piece(piece_name: String) -> void:
	var sel: Array = _selection()
	var clean: String = piece_name.strip_edges()
	if sel.is_empty() or clean == "":
		return
	var group: Dictionary = _group_of(sel)
	group["name"] = clean
	var file: String = clean.validate_filename().left(40)
	if not Game.write_json(PIECES_DIR.path_join(file + ".json"), group):
		_set_status("Could not save the piece")
		return
	_group_tool = ""
	_set_status("Saved \"%s\": in the palette under Mine" % clean)
	_refresh_selection()
	if class_filter == "fav":
		_set_class_filter("fav")


# The piece at the foot of the column this one stands in (follows "on"; bounded, so a bad file cannot hang it).
func _column_base(i: int) -> int:
	var items: Array = _items()
	var r: int = i
	for _step: int in items.size():
		var up: int = int(items[r].get("on", -1))
		if up < 0 or up >= items.size() or up == i:
			break
		r = up
	return r


# ---- mirror: the selection turned over left-right about its own middle, or a mirrored copy beside it
func mirror_selection(axis: String, as_copy: bool) -> void:
	var items: Array = _items()
	# A piece standing on another is mirrored with the whole column it stands in (stacked pieces move and turn with
	# the one below): mirrored alone it would twist on its base, or leave it while still marked as standing on it.
	var sel: Array = []
	for i0: int in _selection():
		var r: int = _column_base(i0)
		if not sel.has(r):
			sel.append(r)
	if sel.is_empty():
		return
	var set_i: Array = _copy_set(sel)
	var lo: Vector3 = Vector3(INF, 0, INF)
	var hi: Vector3 = Vector3(-INF, 0, -INF)
	# Across the court's own sides (its grid), wherever the court is turned.
	var turn: float = _grid_turn()
	var turn_deg: float = rad_to_deg(turn)
	for i: int in set_i:
		for corner: Vector3 in _item_corners(i):
			var c: Vector3 = corner.rotated(Vector3.UP, -turn)
			lo = Vector3(minf(lo.x, c.x), 0, minf(lo.z, c.z))
			hi = Vector3(maxf(hi.x, c.x), 0, maxf(hi.z, c.z))
	# A copy goes beside the originals (just past their outline), mirrored about that edge.
	var mid: Vector3 = (lo + hi) * 0.5
	var plane: float = (hi.x + 0.5 if as_copy else mid.x) if axis == "x" else (hi.z + 0.5 if as_copy else mid.z)
	var over: Callable = func(p: Vector3) -> Vector3:
		var q: Vector3 = p.rotated(Vector3.UP, -turn)
		return (Vector3(2.0 * plane - q.x, q.y, q.z) if axis == "x" else Vector3(q.x, q.y, 2.0 * plane - q.z)).rotated(Vector3.UP, turn)
	for i_chk: int in set_i:
		if not _inside_map(over.call(Game.vec3(items[i_chk].get("pos")))):
			_set_status("Mirror: the %s would stand outside the map" % ("copy" if as_copy else "mirrored pieces"))
			return
	var targets: Array = set_i
	if as_copy:
		var base: int = items.size()
		var local: Dictionary = {}
		for k: int in set_i.size():
			local[int(set_i[k])] = base + k
		for orig: int in set_i:
			var c: Dictionary = (items[orig] as Dictionary).duplicate(true)
			var on: int = int(c.get("on", -1))
			c["on"] = int(local.get(on, -1)) if on >= 0 else -1
			if c.has("beside"):
				if local.has(int(c["beside"])):
					c["beside"] = int(local[int(c["beside"])])
				else:
					c.erase("beside")
			items.append(c)
		targets = []
		for k: int in set_i.size():
			targets.append(base + k)
	# The ground can differ on the mirrored side: each piece on the ground keeps its height above it, and what stands
	# on it rises or sinks with it.
	var lift_of: Dictionary = {}
	for i: int in targets:
		var it0: Dictionary = items[i]
		if int(it0.get("on", -1)) < 0:
			var old: Vector3 = Game.vec3(it0.get("pos"))
			var to: Vector3 = over.call(old)
			lift_of[i] = main.course.ground_at(to, old.y + 0.6) - main.course.ground_at(old, old.y + 0.6)
	for i: int in targets:
		var it: Dictionary = items[i]
		var p: Vector3 = over.call(Game.vec3(it.get("pos")))
		it["yaw"] = snappedf(wrapf((0.0 if axis == "x" else 180.0) - float(it.get("yaw", 0.0)) + 2.0 * turn_deg, -180.0, 180.0), 0.01)
		var r2: int = _column_base(i)
		p.y += float(lift_of.get(r2, 0.0))
		it["pos"] = Game.arr3(p)
		if str(main.catalog.kind(str(it.get("gate")))) == "structure":
			it["mirror"] = not bool(it.get("mirror", false))
		if not as_copy:
			for slot: int in _route_slots(i):
				var e: Dictionary = _route()[slot]
				if e.has("mark"):
					e["mark"] = "left" if str(e["mark"]) == "right" else "right"
					_drop_auto(e, "side")
				for key: String in ["h_in", "h_out"]:
					e.erase(key)
	var roots: Array = []
	for i: int in targets:
		if int(items[i].get("on", -1)) < 0 and not items[i].has("beside"):
			roots.append(i)
	if not roots.is_empty():
		selected = int(roots[0])
		_multi = roots.slice(1)
	_group_tool = ""
	_after_edit(true)
	_set_status("%s %d piece%s %s" % ["Mirrored copy of" if as_copy else "Mirrored", set_i.size(), "" if set_i.size() == 1 else "s",
			"east-west" if axis == "x" else "north-south"])


# ---- array: copies in a row, ahead of the active gate (the way it is flown) or beside it, each `step` metres on
func array_selection(count: int, step: float, way: String, in_order: bool) -> void:
	var items: Array = _items()
	# Whole columns, as in mirror_selection: a stacked piece copied alone would float where it stood.
	var sel: Array = []
	for i0: int in _selection():
		var r: int = _column_base(i0)
		if not sel.has(r):
			sel.append(r)
	if sel.is_empty() or count < 1:
		return
	var set_i: Array = _copy_set(sel)
	var lead_i: int = selected if selected >= 0 and sel.has(selected) else int(sel[0])
	var lead: Dictionary = items[lead_i]
	var yaw: float = deg_to_rad(float(lead.get("yaw", 0.0)))
	var ahead: Vector3 = Vector3(-sin(yaw), 0, -cos(yaw))
	# "Ahead" is the way the gate is flown: a pass flown flipped goes the other way.
	for e0: Variant in _route():
		if e0 is Dictionary and int((e0 as Dictionary).get("item", -1)) == lead_i and not (e0 as Dictionary).has("mark"):
			if bool((e0 as Dictionary).get("flip", false)):
				ahead = -ahead
			break
	var side: Vector3 = Vector3(cos(yaw), 0, -sin(yaw))
	var dir: Vector3 = ahead if way == "ahead" else side
	var route: Array = _route()
	var last_slot: int = -1
	for slot: int in route.size():
		if set_i.has(int((route[slot] as Dictionary).get("item", -1))):
			last_slot = slot
	var insert_at: int = last_slot + 1 if last_slot >= 0 else route.size()
	var made: int = 0
	for n: int in range(1, count + 1):
		var shift: Vector3 = dir * step * float(n)
		# Copies stop at the map's fence (a copy past it could not be flown or reached).
		var fits: bool = true
		for orig0: int in set_i:
			fits = fits and _inside_map(Game.vec3((items[orig0] as Dictionary).get("pos")) + shift)
		if not fits:
			break
		made += 1
		var base: int = items.size()
		var local: Dictionary = {}
		for k: int in set_i.size():
			local[int(set_i[k])] = base + k
		for orig: int in set_i:
			var c: Dictionary = (items[orig] as Dictionary).duplicate(true)
			var on: int = int(c.get("on", -1))
			c["on"] = int(local.get(on, -1)) if on >= 0 else -1
			if c.has("beside"):
				if local.has(int(c["beside"])):
					c["beside"] = int(local[int(c["beside"])])
				else:
					c.erase("beside")
			var p: Vector3 = Game.vec3(c.get("pos"))
			var q: Vector3 = p + shift
			if int(c.get("on", -1)) < 0:
				q.y = main.course.ground_at(q, p.y + 0.6) + (p.y - main.course.ground_at(p, p.y + 0.6))
			else:
				q.y = p.y + (main.course.ground_at(p + shift, p.y + 0.6) - main.course.ground_at(p, p.y + 0.6))
			c["pos"] = Game.arr3(q)
			items.append(c)
		if in_order:
			# The copies' passes follow the originals' in the same order and directions (a slalom or a straight).
			var copies: Array = []
			for slot: int in route.size():
				var e: Dictionary = route[slot]
				if local.has(int(e.get("item", -1))):
					var ce: Dictionary = e.duplicate(true)
					ce["item"] = int(local[int(e["item"])])
					ce.erase("h_in")
					ce.erase("h_out")
					copies.append(ce)
			for ce: Dictionary in copies:
				route.insert(insert_at, ce)
				insert_at += 1
	if made == 0:
		_set_status("Repeat: the first copy would stand outside the map")
		return
	_group_tool = ""
	_after_edit(true)
	_set_status("Repeat: %d cop%s %.2f m %s" % [made, "y" if made == 1 else "ies", step, "ahead" if way == "ahead" else "to the side"]
			+ (", in the race order" if in_order and last_slot >= 0 else "")
			+ ("" if made == count else " (%d more would stand outside the map)" % (count - made)))


func _inside_map(p: Vector3) -> bool:
	var lo: Vector3 = main.tracks.map_min()
	var hi: Vector3 = main.tracks.map_max()
	return p.x >= lo.x and p.x <= hi.x and p.z >= lo.z and p.z <= hi.z


# The group row under a selected piece: copy, save as your piece, mirror, array (each opens its few settings).
func _group_panel() -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var n: int = _selection().size()
	var title: Label = UI.label("Group" if n > 1 else "Piece", &"HintLabel", 14)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	_sel_box.add_child(row)
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var cb: Button = UI.caption(UI.icon_button("copy", "Copy (Ctrl + C): paste it with Ctrl + V on this or any other track", 38, 20), "Copy")
	cb.pressed.connect(copy_selection)
	row.add_child(cb)
	var pb: Button = UI.caption(UI.icon_button("paste", "Paste (Ctrl + V) what was copied", 38, 20), "Paste")
	pb.pressed.connect(paste_clip)
	row.add_child(pb)
	for spec: Array in [["prefab", "piece", "Save as your own piece: it shows in the palette under Mine, for any track", "Save piece"],
			["mirror", "mirror", "Mirror: turn the selection over, or make a mirrored copy beside it", "Mirror"],
			["array", "array", "Repeat (array): copies in a row, ahead or to the side, in the race order if you like", "Repeat"]]:
		var key: String = str(spec[1])
		if key == "mirror":
			# Copy, Paste, Save piece on one row; Mirror and Repeat on the next, so every caption has room.
			_sel_box.add_child(row)
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
		var b: Button = UI.caption(_tool_button(str(spec[0]), str(spec[2])), str(spec[3]))
		b.custom_minimum_size.x = 38
		b.add_theme_constant_override("icon_max_width", 20)
		b.toggle_mode = true
		b.set_pressed_no_signal(_group_tool == key)
		b.pressed.connect(func() -> void:
			_group_tool = "" if _group_tool == key else key
			_piece_name_focus = _group_tool == "piece"
			_refresh_selection())
		row.add_child(b)
	_sel_box.add_child(row)
	match _group_tool:
		"piece":
			var name_row: HBoxContainer = HBoxContainer.new()
			name_row.add_theme_constant_override("separation", 6)
			var edit: LineEdit = LineEdit.new()
			edit.placeholder_text = "Name for this piece"
			edit.max_length = 40
			edit.custom_minimum_size = Vector2(0, 36)
			edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			edit.text_submitted.connect(func(t: String) -> void: save_piece(t))
			name_row.add_child(edit)
			var ok: Button = UI.button("Save", true, Vector2(70, 36))
			ok.pressed.connect(func() -> void: save_piece(edit.text))
			name_row.add_child(ok)
			_sel_box.add_child(name_row)
			if _piece_name_focus:
				# Only when Save piece was just opened: later refreshes (another click) leave the keys to the builder.
				_piece_name_focus = false
				edit.grab_focus.call_deferred()
		"mirror":
			var grid: GridContainer = GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 6)
			for spec2: Array in [["Flip east-west", "x", false], ["Flip north-south", "z", false], ["Mirrored copy east", "x", true], ["Mirrored copy south", "z", true]]:
				var mb: Button = UI.button(str(spec2[0]), false, Vector2(0, 34))
				mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				mb.pressed.connect(mirror_selection.bind(str(spec2[1]), bool(spec2[2])))
				grid.add_child(mb)
			_sel_box.add_child(grid)
		"array":
			var count: SpinBox = _num_box(float(_array_count), 1.0, 30.0, 1.0, "", "How many copies", func(v: float) -> void: _array_count = int(v))
			count.step = 1.0
			var gap: SpinBox = _num_box(_array_step, 0.25, 60.0, 0.25, " m", "Distance from one copy to the next", func(v: float) -> void: _array_step = v)
			_sel_box.add_child(_num_row(["Copies", count, "every", gap]))
			var opts: HBoxContainer = HBoxContainer.new()
			opts.add_theme_constant_override("separation", 6)
			var way_b: Button = UI.button("Ahead" if _array_way == "ahead" else "To the side", false, Vector2(0, 34))
			way_b.tooltip_text = "Ahead: along the way the gate is flown. To the side: beside it (click to switch)"
			way_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			way_b.pressed.connect(func() -> void:
				_array_way = "side" if _array_way == "ahead" else "ahead"
				_refresh_selection())
			opts.add_child(way_b)
			var ord: CheckBox = CheckBox.new()
			ord.text = "In the race order"
			ord.button_pressed = _array_order
			ord.toggled.connect(func(on: bool) -> void: _array_order = on)
			opts.add_child(ord)
			var go: Button = UI.button("Make", true, Vector2(80, 34))
			go.pressed.connect(func() -> void: array_selection(_array_count, _array_step, _array_way, _array_order))
			opts.add_child(go)
			_sel_box.add_child(opts)



# ---------------------------------------------------------------------------------------------------- palette search, Mine
# Owner 2026-12-21 (builder review): no palette search, no favourites. Right-click a piece to star it; Mine lists the
# starred pieces and your own saved pieces (groups).

func _is_fav(id: String) -> bool:
	return (main.tracks.prefs.get("fav_pieces", []) as Array).has(id)


func _toggle_fav(id: String) -> void:
	var favs: Array = (main.tracks.prefs.get("fav_pieces", []) as Array).duplicate()
	if favs.has(id):
		favs.erase(id)
		_set_status("Taken out of favourites")
	else:
		favs.append(id)
		_set_status("Added to favourites (Mine)")
	main.set_pref("fav_pieces", favs)
	_set_class_filter(class_filter)


func _piece_grid(ids: Array) -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var ppm: float = _group_scale(ids.map(func(id: String) -> Array: return [id, 1, 1]), 0.45)
	for id: String in ids:
		var b: Button = _palette_button(id, "")
		var sized: Texture2D = _combo_icon(id, 1, 1, ppm)
		if sized != null:
			b.icon = sized
		b.button_down.connect(_begin_new.bind(id, false))
		grid.add_child(b)
	return grid


func _fill_search(query: String) -> void:
	var words: PackedStringArray = query.split(" ", false)
	var hits: Array = []
	# A set piece shows in the chosen colour and style only, unless the search names a colour or a style.
	var names_color: bool = Sets.COLORS.any(func(c: Array) -> bool: return Array(words).has(str(c[1]).to_lower()))
	var names_style: bool = Sets.STYLES.any(func(c: Array) -> bool: return Array(words).has(str(c[1]).to_lower()))
	for id: String in main.catalog.order:
		if _is_full_track(id) or main.catalog.kind(id) == "part" or id == TOWER_BASE:
			continue
		var own: Dictionary = Sets.parse(id)
		if not own.is_empty() and ((not names_color and str(own["key"]) != _picker.color_key())
				or (not names_style and int(own["style"]) != _picker.style() and Sets.variant(main.catalog.gates, id, "", _picker.style()) != id)):
			continue
		var info: Dictionary = main.catalog.info(id)
		var hay: String = ("%s %s %s %s %s %s" % [id, info.get("name", ""), info.get("full_name", ""), info.get("family", ""), _size_tag(id), info.get("size_line", "")]).to_lower()
		if not own.is_empty():
			hay += " %s %s" % [str(Sets.COLORS[Sets.color_index(str(own["key"]))][1]).to_lower(), str(Sets.STYLES[int(own["style"]) - 1][1]).to_lower()]
		if Array(words).all(func(w: String) -> bool: return hay.contains(w)):
			hits.append(id)
	_palette_box.add_child(UI.label("%d piece%s match \"%s\"" % [hits.size(), "" if hits.size() == 1 else "s", query], &"HintLabel", 14))
	if not hits.is_empty():
		_palette_box.add_child(_piece_grid(hits.slice(0, 80)))
		if hits.size() > 80:
			_palette_box.add_child(UI.label("... %d more: type more of the name" % (hits.size() - 80), &"HintLabel", 14))


func _fill_mine() -> void:
	var pieces: Array = _pieces()
	_palette_box.add_child(UI.label("Your pieces (select pieces on a track, then Save as your own piece)", &"HintLabel", 14))
	(_palette_box.get_child(_palette_box.get_child_count() - 1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for piece: Dictionary in pieces:
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		var count: int = (piece["items"] as Array).size()
		var b: Button = UI.icon_text_button("prefab", "%s   (%d)" % [str(piece.get("name", "Piece")), count], false, Vector2(0, 40), 18)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.tooltip_text = "Place it: it follows the mouse, click to put it down (%d pieces)" % count
		b.pressed.connect(_place_group.bind(piece, str(piece.get("name", "Piece"))))
		line.add_child(b)
		var del: Button = UI.icon_button("delete", "Delete this saved piece (the tracks it was placed on keep theirs)", 40, 20)
		var path: String = str(piece["_path"])
		del.pressed.connect(func() -> void:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			_set_class_filter("fav"))
		line.add_child(del)
		_palette_box.add_child(line)
	var favs: Array = (main.tracks.prefs.get("fav_pieces", []) as Array).filter(func(id: Variant) -> bool: return main.catalog.gates.has(str(id)))
	_palette_box.add_child(UI.label("Favourites (right-click any piece in the palette to star it)", &"HintLabel", 14))
	(_palette_box.get_child(_palette_box.get_child_count() - 1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not favs.is_empty():
		_palette_box.add_child(_piece_grid(favs))



# ---------------------------------------------------------------------------------------------------- fly from here, autosave
# Owner 2026-12-21 (builder review): test flying only ever started at the start pad; the editor lost everything when
# the game closed, and its undo when it was left.

func fly_from(slot: int) -> void:
	if not main.course.can_race():
		_set_status("A race needs at least two gates to fly through")
		return
	var cp: int = 0
	var route: Array = _route()
	for k: int in mini(slot, route.size()):
		if not Course.is_mark(route[k]) and not Course.is_off(route[k]) and not main.course.checkpoint_frame(route[k]).is_empty():
			cp += 1
	var back: Dictionary = _way_back()
	_take_drone()
	if not save():
		return
	var id: String = str(track.get("id"))
	main.close_editor(id, cp == 0)
	if cp > 0:
		var n: int = main.course.checkpoints().size()
		# Past the last timed gate (a flag turn at the end): from the last timed gate, not the whole race.
		if not main.laps.start_section(mini(cp, n - 1), n):
			main.start_race()
	main.begin_test(back)


const AUTOSAVE_S: float = 20.0
# One draft per track (a crash while editing track A must not be lost by opening and closing track B), plus the single
# draft file of the first version, still read.
const DRAFTS_DIR: String = "user://racemod/data/drafts/"
const DRAFT_PATH: String = "user://racemod/data/editor_draft.json"
var _autosave_wait: float = AUTOSAVE_S
# Undo history per track for this session: leaving the editor and coming back to the same track keeps it.
var _histories: Dictionary = {}


func _autosave_tick(delta: float) -> void:
	if not dirty:
		_autosave_wait = AUTOSAVE_S
		return
	_autosave_wait -= delta
	if _autosave_wait > 0.0 or not _drag.is_empty() or not _line_drag.is_empty():
		return
	_autosave_wait = AUTOSAVE_S
	Game.write_json(_draft_path(), {"track": track, "name": str(track.get("name", "Track")), "at": int(Time.get_unix_time_from_system())})


func _draft_path() -> String:
	return DRAFTS_DIR + str(track.get("id", "new")).validate_filename() + ".json"


# The current track's draft only (saved or discarded); other tracks' drafts stay for the Racing page.
func _clear_draft() -> void:
	for path: String in [_draft_path(), DRAFT_PATH]:
		if not FileAccess.file_exists(path):
			continue
		if path == DRAFT_PATH:
			var old: Variant = Game.read_json(path)
			if not (old is Dictionary and old.get("track") is Dictionary and str(old["track"].get("id", "")) == str(track.get("id", ""))):
				continue
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# Every unsaved draft, newest first: {"path", "name", "at", "track"}.
func drafts() -> Array:
	var out: Array = []
	if visible:
		return out
	var paths: Array = [DRAFT_PATH]
	if DirAccess.dir_exists_absolute(DRAFTS_DIR):
		for f: String in DirAccess.get_files_at(DRAFTS_DIR):
			if f.ends_with(".json"):
				paths.append(DRAFTS_DIR + f)
	for path: String in paths:
		if not FileAccess.file_exists(path):
			continue
		var d: Variant = Game.read_json(path)
		if d is Dictionary and (d as Dictionary).get("track") is Dictionary:
			var e: Dictionary = (d as Dictionary).duplicate()
			e["path"] = path
			out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("at", 0)) > int(b.get("at", 0)))
	return out


func draft_info() -> Dictionary:
	var all: Array = drafts()
	return all[0] if not all.is_empty() else {}


func draft_track(path: String = "") -> Dictionary:
	for d: Dictionary in drafts():
		if path == "" or str(d["path"]) == path:
			# Through the same checks as a track file (a draft is written by the game, but may be old or edited).
			return main.tracks.clean_world(d["track"] as Dictionary)
	return {}


func _keep_history() -> void:
	var id: String = str(track.get("id", ""))
	if id != "" and not _history.is_empty():
		_histories[id] = {"history": _history.duplicate(), "at": _history_at}


func _take_history() -> void:
	var kept: Variant = _histories.get(str(track.get("id", "")))
	if not (kept is Dictionary):
		return
	var old: Array = (kept as Dictionary)["history"]
	if old.is_empty():
		return
	# The kept steps, then the track as it opens now (if it changed since, that is one more step).
	var now: Variant = _history[_history.size() - 1] if not _history.is_empty() else null
	_history = old.slice(0, int(kept["at"]) + 1)
	if now != null and JSON.stringify(now) != JSON.stringify(_history[_history.size() - 1]):
		_history.append(now)
	_history_at = _history.size() - 1
	_update_undo_buttons()

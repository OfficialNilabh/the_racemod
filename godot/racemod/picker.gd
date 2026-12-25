extends RefCounted
# The piece picker of the track builder: what kind of piece, which size, which colour and print style - each chosen once,
# so every gate and flag is in the list once (owner 2026-12-23: "should be easy to switch in the selector to reduce clutter
# and color and style spam", "add in a color and style selector / sorted in the menu", "also improve the size and type
# selector in the menu too").

const UI = preload("res://racemod/ui.gd")
const Icons = preload("res://racemod/icons.gd")
const Sets = preload("res://racemod/sets.gd")

# Type of piece -> [key, name, tooltip]. The order is the order of the sections under "All".
const TYPES: Array = [
	["gate", "Gates", "Single gates"],
	["stack", "Stacks", "Doubles, triples, ladders and tower gates"],
	["flag", "Flags", "Feather, teardrop and square flags"],
	["pole", "Poles", "Slalom poles and cones"],
	["round", "Rings", "Round gates, arches and tunnels"],
	["cube", "Cubes", "Cube gates and the RaceGOW blocks"],
	["dive", "Dive", "Dive, launch and split-S gates, hurdles"],
	["metal", "Metal", "Box-frame, LED, truss and panel show gates"],
	["air", "Inflated", "Inflatable gates and pylons"]]
const FAMILY_TYPE: Dictionary = {
	"Pipe-and-banner gates": "gate", "Stack modules, towers and ladders": "stack", "Dive, launch, hurdle and combination gates": "dive",
	"Pop-up gates and cubes": "gate", "Rod arches and tunnel": "round", "Ring, hoop and keyhole gates": "round",
	"LED, printed and soft whoop gates": "round", "DIY gates": "gate", "Box-frame show gates": "metal", "Hub-corner light gates": "metal", "Neon and LED frame gates": "metal",
	"Truss gates": "metal", "Padded steel gates": "metal", "Panel gates": "metal",
	"Metal and LED show gates": "metal", "MCK practice gates": "gate", "Inflatable gates": "air", "RaceGOW structures": "cube"}
# The metal gates go by their build instead of their size: [key, label, order, tooltip].
const METAL_KIND: Dictionary = {
	"Box-frame show gates": ["box", "Box frame", 1.0, "Printed box frames: squares, rings, cubes, portals"],
	"Hub-corner light gates": ["hub", "Hub corner", 2.0, "Straight light panels on round corner hubs"],
	"Neon and LED frame gates": ["led", "LED", 3.0, "Thin neon and LED outlines"],
	"Truss gates": ["truss", "Truss", 4.0, "Aluminium stage truss"],
	"Panel gates": ["panel", "Panels", 5.0, "Printed panel gates"],
	"Padded steel gates": ["pad", "Padded", 6.0, "Padded steel tube gates"]}
const PIECE_TYPE: Dictionary = {
	"A01a": "round", "A03a": "cube", "A03b": "cube", "C21b": "cube", "A03c": "cube", "A05": "air", "A06": "gate", "D01": "round", "D02b": "stack",
	"D02c": "cube", "D03a": "round", "D03b": "round", "D03c": "round", "C27b": "stack", "C27c": "round", "C27d": "pole", "C27e": "round",
	"C27f": "stack", "C27g": "cube", "C27h": "cube", "C27i": "cube", "C27j": "cube", "C27k": "cube", "C23b": "air"}
const SET_TYPE: Dictionary = {"T": "stack", "WE": "stack", "D": "dive", "L": "dive", "H": "dive", "A": "round"}

var ed: Control                       # the editor
var type_filter: String = ""
var size_filter: String = ""
var type_row: GridContainer
var size_row: HFlowContainer
var color_row: HBoxContainer
var style_row: HBoxContainer


func setup(editor: Control, box: VBoxContainer) -> void:
	ed = editor
	type_row = GridContainer.new()
	type_row.columns = 5
	type_row.add_theme_constant_override("h_separation", 4)
	type_row.add_theme_constant_override("v_separation", 4)
	box.add_child(type_row)
	size_row = HFlowContainer.new()
	size_row.add_theme_constant_override("h_separation", 4)
	size_row.add_theme_constant_override("v_separation", 4)
	box.add_child(size_row)
	color_row = HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 5)
	box.add_child(color_row)
	style_row = HBoxContainer.new()
	style_row.add_theme_constant_override("separation", 6)
	box.add_child(style_row)


# ---------------------------------------------------------------------------------------------------- what is chosen

func color_key() -> String:
	var prefs: Dictionary = ed.main.tracks.prefs
	var key: String = str(prefs.get("gate_color", ""))
	if Sets.color_index(key) >= 0:
		return key
	# Before 2026-12-23 every class kept the number of its set.
	return str(Sets.COLORS[clampi(int(prefs.get("gate_set_" + ed._class_of(""), 0)), 0, Sets.COLORS.size() - 1)][0])


func style() -> int:
	return clampi(int(ed.main.tracks.prefs.get("gate_style", 1)), 1, 2)


func swapped() -> bool:
	return bool(ed.main.tracks.prefs.get("gate_swap", false))


func _choose(pref: String, value: Variant) -> void:
	ed.main.tracks.prefs[pref] = value
	ed.main.tracks.save_prefs()
	refresh()


func refresh() -> void:
	ed._set_class_filter(ed.class_filter)


# ---------------------------------------------------------------------------------------------------- the pieces

func type_of(id: String) -> String:
	if PIECE_TYPE.has(id):
		return str(PIECE_TYPE[id])
	var catalog: RefCounted = ed.main.catalog
	var kind: String = catalog.kind(id)
	if kind == "flag":
		return "flag"
	if kind in ["pole", "cone", "pylon"]:
		return "pole"
	var p: Dictionary = Sets.parse(id)
	if not p.is_empty():
		return str(SET_TYPE.get(str(p["piece"]), "gate"))
	return str(FAMILY_TYPE.get(str(catalog.info(id).get("family", "")), "gate"))


# Size of a piece for the size buttons: [key, label, order, tooltip]. Flags go by height, gates by their opening.
func size_of(id: String) -> Array:
	var catalog: RefCounted = ed.main.catalog
	var kind: String = catalog.kind(id)
	if kind == "flag":
		var top: float = catalog.aabb(id).end.y
		for step: Array in [[1.7, "f1", "Mini", "Mini flags, 1.35 m"], [2.8, "f2", "2.5 m", "Flags about 2.5 m high: one gate"], [4.0, "f3", "3 m", "Flags 3 to 3.4 m high"], [99.0, "f5", "5 m", "Flags 4.5 to 5 m high: two gates"]]:
			if top <= float(step[0]):
				return [step[1], step[2], float(step[0]), step[3]]
	if kind in ["pole", "cone", "pylon"]:
		return ["", "", 0.0, ""]
	var o: Vector2 = ed._opening_of(id)
	if o == Vector2.ZERO:
		var box: Vector3 = catalog.aabb(id).size
		o = Vector2(box.x, box.y)
	for known: Array in [[Vector2(2.134, 1.829), "7x6", "7×6 ft"], [Vector2(1.524, 1.524), "5x5", "5×5 ft"], [Vector2(1.219, 1.016), "48x40", "48×40 in"],
			[Vector2(0.762, 0.762), "30in", "30 in"], [Vector2(0.635, 0.635), "25in", "25 in"]]:
		var k: Vector2 = known[0]
		if absf(o.x - k.x) < maxf(0.04, k.x * 0.05) and absf(o.y - k.y) < maxf(0.04, k.y * 0.05):
			return [known[1], known[2], sqrt(k.x * k.y), "Opening %s" % known[2]]
	var side: float = sqrt(o.x * o.y)
	if side < 1.0:
		return ["s", "Under 1 m", 0.9, "Other openings under 1 m"]
	if side < 2.25:
		return ["m", "1–2 m", 1.75, "Other openings between 1 and 2.2 m"]
	return ["l", "Over 2 m", 3.0, "Openings over 2.2 m"]


# What the row under the types sorts a piece by: its size, or the build of a metal gate.
func chip_of(id: String) -> Array:
	if type_filter == "metal":
		return METAL_KIND.get(str(ed.main.catalog.info(id).get("family", "")), size_of(id))
	return size_of(id)


# Everything the list can show for a class: [id, title, extra, type, set piece]. Set pieces come in the chosen colour, style
# and colour swap, once each.
func entries(filter: String) -> Array:
	var out: Array = []
	var cls: String = ed._class_of(filter)
	var gates: Dictionary = ed.main.catalog.gates
	var shown: Dictionary = {}
	var key: String = color_key()
	var add := func(piece: String, title: String, extra: Dictionary = {}, type: String = "") -> void:
		var base: String = Sets.make_id(key, piece, 1)
		if not gates.has(base):
			return
		var gid: String = Sets.variant(gates, base, key, style(), -1)
		shown[piece] = true
		out.append([gid, title, extra, type if type != "" else type_of(gid), true])
	var sw: bool = swapped()
	var pieces := func(list: Array) -> void:
		for e: Array in list:
			var piece: String = str(e[0])
			shown[piece] = true
			if sw and Sets.SWAP.has(piece):
				piece = str(Sets.SWAP[piece])
			elif e.size() > 3 and bool(e[3]):           # the start gate's own tile: not beside its swapped twin
				if sw:
					continue
			add.call(piece, str(e[1]), e[2] if e.size() > 2 else {})
	match cls:
		"5inch":
			pieces.call([["S", "Start gate", {}, true], ["G", "Gate"], ["G", "2 side by side", {"side": 2}], ["G", "3 side by side", {"side": 3}],
					["QS", "Start gate", {}, true], ["Q", "Gate"]])
			add.call("G", "Double stack", {"stack": 2}, "stack")
			add.call("G", "Triple stack", {"stack": 3}, "stack")
			if gates.has(ed.TOWER_BASE):
				add.call("T", "Tower gate, 3 high", {"lift": ed.LIFT_MAX})
			add.call("Q", "Double stack", {"stack": 2}, "stack")
			pieces.call([["X", "Feather flag"], ["XT", "Tall feather flag"], ["F", "Flag"], ["FT", "Tall flag"]])
			pieces.call([["A", "Arch"], ["D", "Dive gate"], ["L", "Launch gate"], ["H", "Hurdle"]])
		"micro":
			pieces.call([["BS", "Start gate", {}, true], ["B", "Gate"], ["B", "2 side by side", {"side": 2}], ["B", "3 side by side", {"side": 3}],
					["QS", "Start gate", {}, true], ["Q", "Gate"]])
			add.call("Q", "Double stack", {"stack": 2}, "stack")
			pieces.call([["N", "Mini flag"]])
		"whoop":
			pieces.call([["WS", "Start gate", {}, true], ["W", "Gate"], ["W", "2 side by side", {"side": 2}], ["W", "3 side by side", {"side": 3}], ["P", "Pop-up square"]])
			add.call("WE", "Double stack")
			pieces.call([["N", "Mini flag"]])
	var rest: Array = []
	for group: Dictionary in ed.main.catalog.palette(filter):
		for id: String in group["ids"]:
			if ed._is_full_track(id) or ed.main.catalog.kind(id) == "part" or not Sets.parse(id).is_empty() or id == ed.TOWER_BASE:
				continue
			if shown.has(str(Sets.SAME_AS.get(id, "-"))):
				continue
			rest.append([id, "", {}, type_of(id), false])
	rest.sort_custom(func(a: Array, b: Array) -> bool: return ed._size_rank(str(a[0])) < ed._size_rank(str(b[0])))
	out.append_array(rest)
	return out


# ---------------------------------------------------------------------------------------------------- the list

func hide_rows() -> void:
	for row: Control in [type_row, size_row, color_row, style_row]:
		row.visible = false


func fill(filter: String, box: VBoxContainer) -> void:
	var all: Array = entries(filter)
	var types: Dictionary = {}
	for e: Array in all:
		types[str(e[3])] = true
	if type_filter != "" and not types.has(type_filter):
		type_filter = ""
	_fill_types(types)
	var typed: Array = all.filter(func(e: Array) -> bool: return type_filter == "" or str(e[3]) == type_filter)
	_fill_sizes(typed)
	var sets: Array = typed.filter(func(e: Array) -> bool: return bool(e[4]))
	_fill_colors(sets)
	var list: Array = typed.filter(func(e: Array) -> bool: return size_filter == "" or str(chip_of(str(e[0]))[0]) == size_filter)
	for t: Array in TYPES:
		var of_type: Array = list.filter(func(e: Array) -> bool: return str(e[3]) == str(t[0]))
		if of_type.is_empty():
			continue
		if type_filter == "":
			box.add_child(UI.label(str(t[2]), &"HintLabel", 14))
		if str(t[0]) == "cube" and of_type.any(func(e: Array) -> bool: return ed.LATTICE_SNAP.has(str(e[0]))):
			var note: Label = UI.label("RaceGOW 24 in blocks snap onto each other on every side", &"HintLabel", 13)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(note)
		box.add_child(_tiles(of_type, str(t[0])))


func _tiles(list: Array, type: String) -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	# Every picture of a section at one scale (owner: "the icons should be reflective of size").
	var marks: bool = type in ["flag", "pole"]
	var ppm: float = ed._group_scale(list.map(func(e: Array) -> Array: return [str(e[0]), int((e[2] as Dictionary).get("side", 1)), int((e[2] as Dictionary).get("stack", 1))]), 1.0 if marks else 0.45)
	for e: Array in list:
		var id: String = str(e[0])
		var extra: Dictionary = e[2]
		var b: Button = ed._palette_button(id, str(e[1]))
		var sized: Texture2D = ed._combo_icon(id, int(extra.get("side", 1)), int(extra.get("stack", 1)), ppm)
		if sized != null:
			b.icon = sized
		b.button_down.connect(ed._begin_new.bind(id, false, extra))
		grid.add_child(b)
	return grid


# ---------------------------------------------------------------------------------------------------- the selectors

func _fill_types(present: Dictionary) -> void:
	type_row.visible = present.size() > 1
	UI.clear(type_row)
	var group: ButtonGroup = ButtonGroup.new()
	for t: Array in [["", "All", "Every kind of piece"]] + TYPES:
		var key: String = str(t[0])
		if key != "" and not present.has(key):
			continue
		var b: Button = UI.icon_toggle("type_" + (key if key != "" else "all"), str(t[2]), 46, 24)
		UI.caption(b, str(t[1]), 11, 50.0)
		b.button_group = group
		b.set_pressed_no_signal(key == type_filter)
		b.tooltip_text = str(t[2])
		b.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
		b.pressed.connect(func() -> void:
			type_filter = key
			size_filter = ""
			refresh())
		type_row.add_child(b)


func _fill_sizes(list: Array) -> void:
	UI.clear(size_row)
	var present: Dictionary = {}
	for e: Array in list:
		var s: Array = chip_of(str(e[0]))
		# Under "All" the buttons are the gate sizes; flags have theirs when only flags are listed.
		if str(s[0]) != "" and (type_filter == "flag" or not str(s[0]).begins_with("f")):
			present[str(s[0])] = s
	size_row.visible = present.size() > 1
	if not present.has(size_filter):
		size_filter = ""
	var sizes: Array = present.values()
	sizes.sort_custom(func(a: Array, b: Array) -> bool: return float(a[2]) < float(b[2]))
	var group: ButtonGroup = ButtonGroup.new()
	for s: Array in [["", "All", 0.0, "Every build" if type_filter == "metal" else "Every size"]] + sizes:
		var key: String = str(s[0])
		var b: Button = _chip(str(s[1]), str(s[3]), key == size_filter)
		b.button_group = group
		b.pressed.connect(func() -> void:
			size_filter = key
			refresh())
		size_row.add_child(b)


func _chip(text: String, tip: String, on: bool) -> Button:
	var b: Button = UI.button(text, false, Vector2(0, 28))
	b.toggle_mode = true
	b.tooltip_text = tip
	b.set_pressed_no_signal(on)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("normal", UI.flat(UI.ROW_BG, 14, Color(1, 1, 1, 0.1), 1, 0))
	b.add_theme_stylebox_override("hover", UI.flat(UI.ROW_HOVER, 14, UI.ACCENT, 1, 0))
	b.add_theme_stylebox_override("pressed", UI.flat(Color(0.1, 0.45, 0.58, 0.97), 14, UI.ACCENT, 1, 0))
	b.add_theme_stylebox_override("hover_pressed", UI.flat(Color(0.13, 0.52, 0.66, 0.98), 14, UI.ACCENT, 1, 0))
	for box: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(box) as StyleBoxFlat
		sb.content_margin_left = 9
		sb.content_margin_right = 9
	return b


func _fill_colors(sets: Array) -> void:
	color_row.visible = not sets.is_empty()
	style_row.visible = false
	if sets.is_empty():
		return
	var gates: Dictionary = ed.main.catalog.gates
	var can_swap: bool = sets.any(func(e: Array) -> bool: return Sets.can_swap(str(Sets.parse(str(e[0])).get("piece", ""))))
	fill_color_row(color_row, color_key(), func(key: String) -> void: _choose("gate_color", key), can_swap, swapped(),
			func(on: bool) -> void: _choose("gate_swap", on))
	# The style of the first gate listed that has both.
	for e: Array in sets:
		var one: String = Sets.variant(gates, str(e[0]), "", 1)
		var two: String = Sets.variant(gates, str(e[0]), "", 2)
		if one != two:
			style_row.visible = true
			fill_style_row(style_row, one, two, style(), func(st: int) -> void: _choose("gate_style", st))
			break


# Nine swatches and the colour swap: picked by the piece list (its next pieces) and by the selection panel (the placed ones).
func fill_color_row(row: HBoxContainer, chosen: String, pick: Callable, can_swap: bool, swap_on: bool, swap: Callable) -> void:
	UI.clear(row)
	for c: Array in Sets.COLORS:
		var key: String = str(c[0])
		var col: Color = c[2]
		var on: bool = key == chosen
		var b: Button = Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = str(c[1])
		b.add_theme_stylebox_override("normal", UI.flat(col, 15, Color(1, 1, 1, 0.95) if on else Color(1, 1, 1, 0.22), 3 if on else 1))
		b.add_theme_stylebox_override("hover", UI.flat(col.lightened(0.15), 15, UI.ACCENT, 2))
		b.add_theme_stylebox_override("pressed", UI.flat(col, 15, UI.ACCENT, 3))
		if on:
			b.icon = Icons.get_icon("check_dark" if col.get_luminance() > 0.45 else "check")
			b.add_theme_constant_override("icon_max_width", 16)
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(func() -> void: pick.call(key))
		row.add_child(b)
	if can_swap:
		var gap: Control = Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(gap)
		var s: Button = UI.icon_toggle("invert", "Swap the two colours, as on a start gate", 34, 20)
		s.set_pressed_no_signal(swap_on)
		UI.sync_toggle(s)
		s.toggled.connect(func(on: bool) -> void: swap.call(on))
		row.add_child(s)


# The two print styles as two pictures of the same piece.
func fill_style_row(row: HBoxContainer, one: String, two: String, chosen: int, pick: Callable) -> void:
	UI.clear(row)
	var group: ButtonGroup = ButtonGroup.new()
	for spec: Array in [[1, one, "Chequers", "Chequered ends and a stripe"], [2, two, "Steps", "Two halves that break up into each other in squares"]]:
		var st: int = int(spec[0])
		var b: Button = _chip(str(spec[2]), str(spec[3]), st == chosen)
		b.custom_minimum_size = Vector2(0, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_group = group
		b.icon = ed.main.catalog.icon(str(spec[1]))
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 44)
		b.add_theme_constant_override("h_separation", 8)
		b.pressed.connect(func() -> void: pick.call(st))
		row.add_child(b)


# ---------------------------------------------------------------------------------------------------- placed pieces

# Colour, style and colour swap of the selected pieces, for the selection panel.
func selection_rows(box: Container, picked: Array) -> void:
	var gates: Dictionary = ed.main.catalog.gates
	var first: Dictionary = {}
	var first_id: String = ""
	var can_swap: bool = false
	for i: int in picked:
		if i < 0 or i >= ed._items().size():
			continue
		var gid: String = str(ed._items()[i].get("gate"))
		var p: Dictionary = Sets.parse(gid)
		if p.is_empty():
			continue
		can_swap = can_swap or Sets.can_swap(str(p["piece"]))
		if first.is_empty() or (int(first["style"]) == 1 and Sets.variant(gates, first_id, "", 2) == first_id):
			first = p
			first_id = gid
	if first.is_empty():
		return
	var colors: HBoxContainer = HBoxContainer.new()
	colors.add_theme_constant_override("separation", 5)
	fill_color_row(colors, str(first["key"]), func(key: String) -> void: ed.restyle(picked, key), can_swap, Sets.is_swapped(str(first["piece"])),
			func(on: bool) -> void: ed.restyle(picked, "", 0, 1 if on else 0))
	box.add_child(colors)
	var one: String = Sets.variant(gates, first_id, "", 1)
	var two: String = Sets.variant(gates, first_id, "", 2)
	if one != two:
		var styles: HBoxContainer = HBoxContainer.new()
		styles.add_theme_constant_override("separation", 6)
		fill_style_row(styles, one, two, int(first["style"]), func(st: int) -> void: ed.restyle(picked, "", st))
		box.add_child(styles)

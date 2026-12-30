extends RefCounted
# Small helpers for the mod's menus. Everything is built in code on top of the game's own theme (its type
# variations PrimaryButton, NavButton, HeadlineLabel, HintLabel), so the pages match the pause menu.

const Icons = preload("res://racemod/icons.gd")

const ACCENT: Color = Color(0.298, 0.824, 0.961)
const PINK: Color = Color(0.957, 0.184, 0.698)
const GREEN: Color = Color(0.25, 0.9, 0.5)
const GOLD: Color = Color(1.0, 0.84, 0.2)
const PANEL_BG: Color = Color(0.02, 0.025, 0.04, 0.86)
const ROW_BG: Color = Color(0.09, 0.105, 0.14, 0.9)
const ROW_HOVER: Color = Color(0.13, 0.16, 0.21, 0.95)
const ROW_ON: Color = Color(0.1, 0.22, 0.3, 0.98)


static func flat(bg: Color, radius: int = 8, border: Color = Color(0, 0, 0, 0), border_width: int = 0, margin: int = 0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	sb.anti_aliasing_size = 0.7
	if border_width > 0:
		sb.border_color = border
		sb.set_border_width_all(border_width)
	sb.set_content_margin_all(margin)
	return sb


static func panel(margin: int = 20) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.add_theme_stylebox_override("panel", flat(PANEL_BG, 10, Color(1, 1, 1, 0.06), 1, margin))
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	return p


# Gold, silver, bronze: the top three places (owner 2026-12-17).
const MEDALS: Array = [Color(1.0, 0.84, 0.2), Color(0.82, 0.85, 0.9), Color(0.88, 0.56, 0.3)]


# A top-three place badge: a crown in its medal colour with the place number on it. px = crown size, width = the
# column it is centred in (0 = px).
static func crown_badge(place: int, px: int, font_size: int, width: float = 0.0) -> Control:
	var box: Control = Control.new()
	box.custom_minimum_size = Vector2(maxf(width, float(px)), float(px))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var crown: TextureRect = TextureRect.new()
	crown.texture = Icons.get_icon("crown_solid", px * 2)
	crown.set_anchors_preset(Control.PRESET_FULL_RECT)
	crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var c: Color = MEDALS[clampi(place - 1, 0, 2)]
	crown.modulate = Color(c.r / 0.89, c.g / 0.89, c.b / 0.89)     # the icon is drawn #E3E3E3
	crown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(crown)
	var n: Label = Label.new()
	n.text = str(place)
	n.add_theme_font_size_override("font_size", font_size)
	n.add_theme_color_override("font_color", Color(0.08, 0.07, 0.06))
	n.set_anchors_preset(Control.PRESET_FULL_RECT)
	n.offset_top = float(px) * 0.24          # onto the crown's band, below its points
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(n)
	return box


# The place for a pilot outside the board's top rows (owner 2026-12-17): like the crowns, their number on a trash bag.
static func trash_place(place: int, px: int, font_size: int, width: float, _color: Color = Color.WHITE) -> Control:
	var box: Control = Control.new()
	box.custom_minimum_size = Vector2(maxf(width, float(px)), float(px))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bag: TextureRect = TextureRect.new()
	bag.texture = Icons.get_icon("trash_bag", px * 2)      # its own greys (the owner's tied bin bag reference)
	bag.set_anchors_preset(Control.PRESET_FULL_RECT)
	bag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(bag)
	var n: Label = Label.new()
	n.text = str(place)
	n.add_theme_font_size_override("font_size", font_size)
	n.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	n.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.12))
	n.add_theme_constant_override("outline_size", maxi(2, font_size / 5))
	n.set_anchors_preset(Control.PRESET_FULL_RECT)
	n.offset_top = float(px) * 0.3           # onto the bag's body, below the tie
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(n)
	return box


static func label(text: String, variation: StringName = &"", font_size: int = 0, color: Color = Color(0, 0, 0, 0)) -> Label:
	var l: Label = Label.new()
	l.text = text
	if variation != &"":
		l.theme_type_variation = variation
	if font_size > 0:
		l.add_theme_font_size_override("font_size", font_size)
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, primary: bool = false, min_size: Vector2 = Vector2(0, 44)) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	if primary:
		b.theme_type_variation = &"PrimaryButton"
	b.focus_mode = Control.FOCUS_NONE
	return b


# A square button showing only an icon; what it does is in its hover tooltip.
static func icon_button(icon_name: String, tip: String, side: float = 44.0, icon_px: int = 22) -> Button:
	var b: Button = Button.new()
	b.icon = Icons.get_icon(icon_name)
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(side, side)
	b.focus_mode = Control.FOCUS_NONE
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", icon_px)
	b.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.25))
	return b


# An icon button with a short caption under its icon (owner 2026-12-21: "even a complete beginner can make a track ...
# or get an idea of what a button might do"). The caption is clipped rather than widening the row it sits in.
static func caption(b: Button, text: String, font_px: int = 12, height: float = 58.0) -> Button:
	b.text = text
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", font_px)
	b.add_theme_constant_override("h_separation", 2)
	b.custom_minimum_size = Vector2(b.custom_minimum_size.x, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


# A button with an icon in front of its text.
static func icon_text_button(icon_name: String, text: String, primary: bool = false, min_size: Vector2 = Vector2(0, 44), icon_px: int = 20) -> Button:
	var b: Button = button(text, primary, min_size)
	b.icon = Icons.get_icon(icon_name)
	b.add_theme_constant_override("icon_max_width", icon_px)
	b.add_theme_constant_override("h_separation", 8)
	return b


# An on / off switch as an icon: lit (accent fill, white icon) when on, dark with a dim icon when off. The tooltip
# says what it is, with "(on)" / "(off)" kept up to date by sync_toggle.
static func icon_toggle(icon_name: String, tip: String, side: float = 48.0, icon_px: int = 24) -> Button:
	var b: Button = icon_button(icon_name, tip, side, icon_px)
	b.toggle_mode = true
	b.set_meta("tip", tip)
	b.add_theme_stylebox_override("normal", flat(Color(0.02, 0.025, 0.04, 0.82), 10, Color(1, 1, 1, 0.14), 1, 0))
	b.add_theme_stylebox_override("hover", flat(ROW_HOVER, 10, Color(1, 1, 1, 0.35), 1, 0))
	b.add_theme_stylebox_override("pressed", flat(Color(0.1, 0.45, 0.58, 0.97), 10, ACCENT, 2, 0))
	b.add_theme_stylebox_override("hover_pressed", flat(Color(0.13, 0.52, 0.66, 0.98), 10, ACCENT, 2, 0))
	b.add_theme_color_override("icon_normal_color", Color(0.5, 0.53, 0.6))
	b.add_theme_color_override("icon_hover_color", Color(0.85, 0.88, 0.95))
	b.add_theme_color_override("icon_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("icon_hover_pressed_color", Color(1, 1, 1))
	b.toggled.connect(func(_on: bool) -> void: sync_toggle(b))
	sync_toggle(b)
	return b


# Keeps an icon_toggle's tooltip in step with its state (set_pressed_no_signal does not emit `toggled`).
static func sync_toggle(b: Button) -> void:
	b.tooltip_text = "%s  (%s)" % [str(b.get_meta("tip", "")), "on" if b.button_pressed else "off"]


# A list row: toggle button with a title, a hint line under it and a right-aligned note.
static func row(title: String, hint: String, note: String, min_height: float = 62.0) -> Button:
	var b: Button = Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(0, min_height)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", flat(ROW_BG, 6, Color(0, 0, 0, 0), 0, 0))
	b.add_theme_stylebox_override("hover", flat(ROW_HOVER, 6, Color(0, 0, 0, 0), 0, 0))
	b.add_theme_stylebox_override("pressed", flat(ROW_ON, 6, ACCENT, 2, 0))
	b.add_theme_stylebox_override("hover_pressed", flat(ROW_ON, 6, ACCENT, 2, 0))
	var box: HBoxContainer = HBoxContainer.new()
	box.name = "Box"
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 16
	box.offset_right = -16
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var left: VBoxContainer = VBoxContainer.new()
	left.name = "Text"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(left)
	var t: Label = label(title, &"", 19)
	t.name = "Title"
	t.clip_text = true
	left.add_child(t)
	if hint != "":
		var h: Label = label(hint, &"HintLabel", 14)
		h.name = "Hint"
		h.clip_text = true
		left.add_child(h)
	var n: Label = label(note, &"", 16)
	n.name = "Note"
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(n)
	return b


# Is the pointer on a panel, list or control - the mod's or the game's own (quick bar, chat, side bar)? The wheel and the
# mouse buttons are its then, not the level view's behind it (owner 2026-12-25: "then scrolling the UI the map zooms
# in and out too"). A control nearly as large as the screen is a page, not a panel.
static func on_widget(view: Viewport) -> bool:
	if view == null:
		return false
	var screen: Vector2 = view.get_visible_rect().size
	var c: Node = view.gui_get_hovered_control()
	while c is Control:
		if c is BaseButton or c is ScrollContainer or c is PanelContainer or c is Panel or c is Range or c is LineEdit \
				or c is TextEdit or c is ItemList or c is Tree or c is RichTextLabel:
			var s: Vector2 = (c as Control).get_global_rect().size
			if s.x < screen.x * 0.8 or s.y < screen.y * 0.8:
				return true
		c = c.get_parent()
	return false


static func time_text(ms: int) -> String:
	if ms <= 0:
		return "--"
	var total: float = float(ms) / 1000.0
	if total >= 60.0:
		return "%d:%06.3f" % [int(total / 60.0), fmod(total, 60.0)]
	return "%.3fs" % total


static func clear(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()

extends Control
# Blender's navigation gizmo (owner 2026-12-18: "make the ortho and other positionings in the same place as blender"):
# top right of the view, the three axes as seen from the camera. Click an axis ball for that view (the one already
# facing you flips to the opposite side), drag the gizmo to orbit. X is east, Y north, Z up, as in Blender.

const RADIUS: float = 46.0
const BALL: float = 11.0
const SMALL: float = 8.5

var overview: Control

var _hover: String = ""
var _down: bool = false
var _moved: float = 0.0


func _init() -> void:
	custom_minimum_size = Vector2(124, 124)
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = ""


func _axes() -> Array:
	return [
		["X", Vector3(1, 0, 0), Color(0.93, 0.27, 0.33), true], ["-X", Vector3(-1, 0, 0), Color(0.93, 0.27, 0.33), false],
		["Y", Vector3(0, 0, -1), Color(0.49, 0.78, 0.18), true], ["-Y", Vector3(0, 0, 1), Color(0.49, 0.78, 0.18), false],
		["Z", Vector3(0, 1, 0), Color(0.24, 0.53, 0.95), true], ["-Z", Vector3(0, -1, 0), Color(0.24, 0.53, 0.95), false],
	]


# x, y on screen (y down) and z toward the camera, for a world direction.
func _screen(v: Vector3) -> Vector3:
	var b: Basis = overview.camera.global_transform.basis
	return Vector3(v.dot(b.x), -v.dot(b.y), v.dot(b.z))


func _ball_at(pos: Vector2) -> String:
	if overview == null:
		return ""
	var c: Vector2 = size * 0.5
	var best: String = ""
	var best_z: float = -INF
	for a: Array in _axes():
		var s: Vector3 = _screen(a[1])
		var p: Vector2 = c + Vector2(s.x, s.y) * RADIUS
		if p.distance_to(pos) <= (BALL if bool(a[3]) else SMALL) + 3.0 and s.z > best_z:
			best = str(a[0])
			best_z = s.z
	return best


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	if overview == null:
		return
	var c: Vector2 = size * 0.5
	if _hover != "" or _down or get_global_rect().has_point(get_global_mouse_position()):
		draw_circle(c, RADIUS + BALL + 4.0, Color(1, 1, 1, 0.09))
	var list: Array = []
	for a: Array in _axes():
		list.append([_screen(a[1]), a])
	list.sort_custom(func(l: Array, r: Array) -> bool: return (l[0] as Vector3).z < (r[0] as Vector3).z)
	var font: Font = get_theme_default_font()
	for e: Array in list:
		var s: Vector3 = e[0]
		var a: Array = e[1]
		var col: Color = a[2]
		var p: Vector2 = c + Vector2(s.x, s.y) * RADIUS
		var lit: bool = _hover == str(a[0])
		if bool(a[3]):
			draw_line(c, p, col.darkened(0.15), 2.5, true)
			draw_circle(p, BALL, col.lightened(0.25) if lit else col)
			var label: String = str(a[0])
			var fs: int = 14
			var w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, p + Vector2(-w * 0.5, fs * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.05, 0.05, 0.07))
		else:
			draw_circle(p, SMALL, Color(col, 0.55 if lit else 0.3))
			draw_arc(p, SMALL, 0.0, TAU, 24, col.lightened(0.3) if lit else col, 1.5, true)


func _gui_input(event: InputEvent) -> void:
	if overview == null:
		return
	if event is InputEventMouseMotion:
		var m: InputEventMouseMotion = event
		if _down:
			_moved += m.relative.length()
			if _moved > 3.0:
				overview.orbit(m.relative)
		else:
			_hover = _ball_at(m.position)
		accept_event()
	elif event is InputEventMouseButton:
		var b: InputEventMouseButton = event
		if b.button_index != MOUSE_BUTTON_LEFT:
			return
		if b.pressed:
			_down = true
			_moved = 0.0
		else:
			_down = false
			if _moved <= 3.0:
				var hit: String = _ball_at(b.position)
				if hit != "":
					snap(hit)
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and not _down:
		_hover = ""


# Click an axis: look along it toward the centre, from that side. The ball already pointing at you flips round.
func snap(axis: String) -> void:
	for a: Array in _axes():
		if str(a[0]) == axis and _screen(a[1]).z > 0.995:
			axis = axis.substr(1) if axis.begins_with("-") else "-" + axis
			break
	match axis:
		"X":
			overview.set_view(90.0, 0.0)
		"-X":
			overview.set_view(-90.0, 0.0)
		"Y":
			overview.set_view(180.0, 0.0)
		"-Y":
			overview.set_view(0.0, 0.0)
		"Z":
			overview.set_view(0.0, 90.0)
		"-Z":
			overview.set_view(0.0, -90.0)

extends Node
# Race-line stress test (2026-12-18 goal: "work on the Race line and UI with rigorous testing till its usable in game
# and easy to edit ... the race order kind of doesn't work well with the flags ... make sure the race line works in
# close complex movements with constant left and right turns ... test it on the two races i edited").
# Everything goes through the editor's own mouse and key handlers (pointer_override stands in for the mouse); after
# every step the built line is checked: it goes through each gate the right way inside the opening, round each flag
# on its side, in the race order, without kinks; round trips (reorder, flip, undo) must give the line back exactly.
# Nothing is saved.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_line/"
const SAG: String = "user_1797574202_1067"
const URSA: String = "builtin_multigp_gq_2025_spring"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0
var _fails: int = 0
var _passes: int = 0
var mod: Node
var ed: Control
var course: Node3D
var ov: Control
var gs: Node
var only: String = ""
var _silent: bool = false
var _tally: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	var arg_file: String = OUT.path_join("../line_stress_only.txt")
	if FileAccess.file_exists(arg_file):
		only = FileAccess.get_file_as_string(arg_file).strip_edges()
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[stress] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _ok(cond: bool, what: String) -> bool:
	if _silent:
		if not cond:
			var cat: String = "other"
			for kw: Array in [["wrong side", "wrong side"], ["through the pole", "through pole"], ["never comes near", "far off"], ["kink", "kink"], ["not flown through", "gate missed"], ["out of turn", "order"], ["no line", "no line"]]:
				if what.contains(str(kw[0])):
					cat = str(kw[1])
					break
			_tally[cat] = int(_tally.get(cat, 0)) + 1
		return cond
	if cond:
		_passes += 1
	else:
		_fails += 1
		_log("  FAIL " + what)
	return cond


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.88)


static func v3(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _route() -> Array:
	return ed.get("track")["route"]


func _items() -> Array:
	return ed.get("track")["items"]


func _route_str(moves: bool = true) -> String:
	var parts: Array = []
	for e: Dictionary in _route():
		var s: String = ("%d:%s" % [e["item"], str(e["mark"]).left(1)]) if e.has("mark") else ("%d%s" % [e["item"], "<" if e.get("flip", false) else ">"])
		if int(e.get("opening", 0)) > 0:
			s += "/o%d" % int(e["opening"])
		if moves and e.get("split_s", false):
			s += "S"
		if moves and e.get("loop_over", false):
			s += "L"
		parts.append(s + ("(off)" if e.get("off", false) else ""))
	return " ".join(parts)


# Waits for the auto planner (it runs a short while after every race-order edit).
func _settle() -> void:
	var t: float = 0.0
	await _frames(2)
	while (float(ed.get("_plan_wait")) > 0.0 or ed.get("_plan_thread") != null) and t < 90.0:
		await _wait(0.25)
		t += 0.25
	await _frames(3)


# ---------------------------------------------------------------------------------------------------- the checks

# The line as built now, checked against the race order. Returns the number of failures.
# The guide's input at a failure, for replaying it headless (test/checkproj/tests/ctx_replay.gd).
var _dumps: int = 0


func _plain(v: Variant) -> Variant:
	if v is Vector3:
		return {"v3": [v.x, v.y, v.z]}
	if v is Vector2:
		return {"v2": [v.x, v.y]}
	if v is Transform3D or v is AABB:
		return str(v)
	if v is Dictionary:
		var o: Dictionary = {}
		for k: Variant in v:
			o[str(k)] = _plain(v[k])
		return o
	if v is Array or v is PackedVector3Array or v is PackedFloat32Array or v is PackedVector2Array:
		var a: Array = []
		for x: Variant in v:
			a.append(_plain(x))
		return a
	if v is float and (is_inf(v) or is_nan(v)):
		return {"inf": 1.0 if v > 0.0 else -1.0}
	if v is Object:
		return null
	return v


func _dump_ctx(label: String) -> void:
	var ctx: Dictionary = course.call("line_context")
	var out: Dictionary = {"label": label}
	for k: String in ["spawn", "spawn_dir", "nodes", "hint", "floor", "ceiling", "tops", "frames", "run_up"]:
		out[k] = _plain(ctx.get(k))
	_dumps += 1
	var path: String = "D:/ClaudeProjects/zone-racemod/test/shots_line/ctx_%02d.json" % _dumps
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	_log("    guide input saved: " + path)


func _check(label: String) -> int:
	var before: int = _fails
	var guide: Node3D = course.get("guide")
	var pts: PackedVector3Array = guide.get("loop_points")
	if not _ok(pts.size() >= 10, "%s: no line (%d points)" % [label, pts.size()]):
		return _fails - before
	var gap: float = 0.0
	var length: float = 0.0
	for i: int in range(1, pts.size()):
		var d: float = pts[i].distance_to(pts[i - 1])
		gap = maxf(gap, d)
		length += d
		if is_nan(pts[i].x) or is_nan(pts[i].y):
			_ok(false, "%s: NaN in the line" % label)
			break
	_ok(gap < 1.2, "%s: line has a gap of %.2f m" % [label, gap])
	# Kinks: resampled every 0.25 m, a turn sharper than 65 degrees per step (radius under ~0.22 m).
	var rs: PackedVector3Array = _resample(pts, 0.25)
	var worst: float = 0.0
	var worst_at: Vector3 = Vector3.ZERO
	var worst_i: int = 0
	for i: int in range(2, rs.size()):
		var a: Vector3 = rs[i - 1] - rs[i - 2]
		var b: Vector3 = rs[i] - rs[i - 1]
		if a.length() > 0.05 and b.length() > 0.05:
			var ang: float = rad_to_deg(a.angle_to(b))
			if ang > worst:
				worst = ang
				worst_at = rs[i - 1]
				worst_i = i - 1
	if not _ok(worst < 65.0, "%s: kink of %.0f deg at %s" % [label, worst, str(worst_at.snapped(Vector3.ONE * 0.1))]) and not _silent:
		var near_pts: Array = []
		for j: int in range(maxi(worst_i - 10, 0), mini(worst_i + 11, rs.size())):
			near_pts.append(str(Vector3(rs[j].x, rs[j].y, rs[j].z).snapped(Vector3.ONE * 0.01)))
		_log("    around it: " + " ".join(near_pts))
		var fields: Array = []
		for e: Dictionary in _route():
			var extra: Array = []
			for f: String in ["split_s", "loop_over", "off", "auto", "h_in", "h_out"]:
				if e.has(f):
					extra.append("%s=%s" % [f, str(e[f])])
			if not extra.is_empty():
				fields.append("%d:%s" % [int(e["item"]), ",".join(extra)])
		_log("    route fields: " + "  ".join(fields).left(900))
		_dump_ctx(label)
	# Gates: a crossing of the opening's plane, inside the opening, the right way.
	var route: Array = _route()
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		if e.has("mark") or e.get("off", false):
			continue
		var f: Dictionary = course.call("checkpoint_frame", e)
		if f.is_empty():
			continue
		var xf: Transform3D = f["xf"]
		var half: Vector2 = (f["size"] as Vector2) * 0.5
		var through: bool = false
		var best_miss: float = INF
		for i: int in range(1, pts.size()):
			var da: float = (pts[i - 1] - xf.origin).dot(xf.basis.z)
			var db: float = (pts[i] - xf.origin).dot(xf.basis.z)
			if da < 0.0 and db >= 0.0:
				var t: float = da / (da - db)
				var c: Vector3 = pts[i - 1].lerp(pts[i], t) - xf.origin
				var lx: float = absf(c.dot(xf.basis.x))
				var ly: float = absf(c.dot(xf.basis.y))
				best_miss = minf(best_miss, maxf(lx - half.x, ly - half.y))
				if lx < half.x * 0.92 and ly < half.y * 0.92:
					through = true
					break
		_ok(through, "%s: race order %d (item %d%s) not flown through the right way (closest %.2f m outside)" % [label, slot + 1, int(e["item"]), " flipped" if e.get("flip", false) else "", best_miss])
	# Flags: on their side, not through the pole, actually rounded (near).
	var nodes: Array = course.call("path_nodes")
	var node_s: PackedFloat32Array = guide.get("node_s")
	var loop_s: PackedFloat32Array = guide.get("loop_s")
	if node_s.size() == nodes.size() and loop_s.size() == pts.size():
		var lap: float = float(guide.get("lap_length"))
		var keyed: Array = []
		for ni: int in nodes.size():
			var nd: Dictionary = nodes[ni]
			var kind: String = str(nd.get("type", "cp"))
			if kind == "cp" or kind == "mark":
				keyed.append([int(nd.get("slot", -1)), node_s[ni], ni])
		for k: int in keyed.size():
			var slot2: int = int(keyed[k][0])
			var nd2: Dictionary = nodes[int(keyed[k][2])]
			if str(nd2.get("type")) != "mark":
				continue
			var s_prev: float = float(keyed[(k - 1 + keyed.size()) % keyed.size()][1])
			var s_next: float = float(keyed[(k + 1) % keyed.size()][1])
			if s_next <= s_prev:
				s_next += lap
			var pole: Vector3 = nd2["pos"]
			var best_d: float = INF
			var best_i: int = -1
			for i: int in pts.size():
				var s: float = loop_s[i]
				if s < s_prev:
					s += lap
				if s < s_prev or s > s_next:
					continue
				var d2: float = Vector2(pts[i].x - pole.x, pts[i].z - pole.z).length()
				if d2 < best_d:
					best_d = d2
					best_i = i
			if not _ok(best_i >= 0, "%s: flag at race order %d: no line between its neighbours" % [label, slot2 + 1]):
				continue
			var tan: Vector3 = pts[mini(best_i + 2, pts.size() - 1)] - pts[maxi(best_i - 2, 0)]
			tan.y = 0.0
			var to_pole: Vector3 = pole - pts[best_i]
			to_pole.y = 0.0
			var left: bool = Vector3.UP.cross(tan.normalized()).dot(to_pole) > 0.0
			var want: String = str(nd2.get("side", "left"))
			_ok((want == "left") == left, "%s: flag at race order %d (item %d) passed on the wrong side (want it on the %s)" % [label, slot2 + 1, int(nd2.get("item", -1)), want])
			_ok(best_d > 0.15, "%s: flag at race order %d: line goes through the pole (%.2f m)" % [label, slot2 + 1, best_d])
			_ok(best_d < 6.0, "%s: flag at race order %d: line never comes near it (%.1f m)" % [label, slot2 + 1, best_d])
		# Order: the passes come one after the other along the lap.
		var back: int = 0
		for k: int in range(1, keyed.size()):
			if float(keyed[k][1]) + 0.01 < float(keyed[k - 1][1]):
				back += 1
		_ok(back <= 1, "%s: the line visits the race order out of turn (%d steps back)" % [label, back])
	var fails: int = _fails - before
	if _silent:
		return 0
	_log("%s: %s | %.1f m, sharpest %.0f deg, %d points%s" % [label, "ok" if fails == 0 else "%d FAILS" % fails, length, worst, pts.size(),
			", drawn" if course.call("curve_on") else ""])
	return fails


static func _resample(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if pts.size() < 2:
		return out
	out.append(pts[0])
	var carry: float = 0.0
	for i: int in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var b: Vector3 = pts[i]
		var seg: float = a.distance_to(b)
		var at: float = step - carry
		while at <= seg:
			out.append(a.lerp(b, at / seg))
			at += step
		carry = seg - (at - step)
	return out


# ---------------------------------------------------------------------------------------------------- UI actions

func _press(at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	ov.set("pointer_override", at)
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = at
	ed.call("_input", ev)
	await _frames(1)


func _release(at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	ov.set("pointer_override", at)
	await _frames(1)
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = false
	ev.position = at
	ed.call("_input", ev)
	await _frames(1)


func _drag(a: Vector2, b: Vector2, steps: int = 10) -> void:
	await _press(a)
	for i: int in steps:
		ov.set("pointer_override", a.lerp(b, float(i + 1) / float(steps)))
		await _frames(1)
	await _release(b)


func _key(code: Key, shift: bool = false) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	ev.shift_pressed = shift
	ed.call("_input", ev)
	await _frames(1)


func _hold_shift(on: bool) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_SHIFT
	ev.pressed = on
	Input.parse_input_event(ev)
	await _frames(2)


func _look(points: Array, pad: float = 3.0) -> void:
	var box: AABB = AABB(points[0], Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand(p)
	ov.call("set_view", 30.0, 58.0, false)
	ov.call("frame", box.get_center(), maxf(box.size.length() * 0.5 + pad, 4.0))
	await _wait(0.9)


func _dots_of(item: int, opening: int, mark: bool, from: Variant = null) -> Array:
	var out: Array = []
	for d: Dictionary in ed.call("_connect_dots", from):
		if d.has("pad") or int(d["item"]) != item:
			continue
		if mark != d.has("mark"):
			continue
		if not mark and int(d.get("opening", 0)) != opening:
			continue
		out.append(d)
	return out


func _pad_dot() -> Dictionary:
	for d: Dictionary in ed.call("_connect_dots"):
		if d.has("pad"):
			return d
	return {}


# Drags a race-order connection from one route element to the next with the mouse, the way a track maker does:
# from the source's dot onto the target's dot (a flag: the dot on the side it is passed). want = {"item", "opening",
# "mark" (side) or "flip"}. Fixes the direction with F when the drag guessed it wrong. Returns the F presses.
func _ui_connect(src: Variant, want: Dictionary, extra: bool) -> int:
	var s_dot: Dictionary
	if src is Dictionary and (src as Dictionary).has("pad"):
		s_dot = _pad_dot()
	else:
		var sd: Dictionary = src
		s_dot = _dots_of(int(sd["item"]), int(sd.get("opening", 0)), sd.has("mark"))[0]
	var from: Vector3 = s_dot["centre"]
	var cands: Array = _dots_of(int(want["item"]), int(want.get("opening", 0)), want.has("mark"), from)
	if cands.is_empty():
		_ok(false, "no dot for item %d" % int(want["item"]))
		return 0
	var t_dot: Dictionary = cands[0]
	if want.has("mark"):
		for d: Dictionary in cands:
			if ed.call("_mark_side", from, d["centre"], d["pos"]) == str(want["mark"]):
				t_dot = d
	await _look([from, t_dot["pos"]])
	ed.set("_line_sel", -1)
	ed.set("_line_gate", -1)
	ed.call("_refresh_line_marks")
	await _frames(1)
	if extra:
		await _hold_shift(true)
	var before_n: int = _route().size()
	var sp: Vector2 = ov.call("unproject", s_dot["pos"])
	var tp: Vector2 = ov.call("unproject", t_dot["pos"])
	var near: Array = []
	for d: Dictionary in ed.call("_connect_dots"):
		var dp: Vector2 = ov.call("unproject", d["pos"])
		if (dp.distance_to(sp) < 30.0 and d["pos"] != s_dot["pos"]) or (dp.distance_to(tp) < 30.0 and d["pos"] != t_dot["pos"]):
			near.append("%s%d@%s" % ["pad" if d.has("pad") else ("flag" if d.has("mark") else "gate"), int(d["item"]), str(dp.round())])
	var before_state: String = _line_state()
	ov.set("pointer_override", sp)
	await _frames(1)
	var k_at: int = ed.call("_line_point_at_pointer")
	var d_at: Dictionary = ed.call("_connect_dot_at_pointer")
	var h_at: String = ed.call("_line_handle_at_pointer") if bool(course.call("curve_on")) else ""
	var tool_before: String = str(ed.get("tool_mode"))
	await _press(sp)
	var after_press: String = "tool %s->%s line_drag %s drag %s box %s" % [tool_before, str(ed.get("tool_mode")), str((ed.get("_line_drag") as Dictionary).keys()), str((ed.get("_drag") as Dictionary).keys()), str((ed.get("_box") as Dictionary).keys())]
	for i: int in 10:
		ov.set("pointer_override", sp.lerp(tp, float(i + 1) / 10.0))
		await _frames(1)
	var before_rel: String = "line_drag %s moved %s, dot at dst: %s" % [str((ed.get("_line_drag") as Dictionary).keys()), str((ed.get("_line_drag") as Dictionary).get("moved", "-")), str((ed.call("_connect_dot_at_pointer", s_dot["centre"], s_dot) as Dictionary).get("item", "none"))]
	await _release(tp)
	if _line_state() == before_state:
		_log("  (connect %s -> item %d failed: src %s dst %s, status '%s', at src: point %d dot %s handle '%s'; after press: %s; before release: %s; other dots near: %s)" % ["pad" if s_dot.has("pad") else str(s_dot["item"]), int(want["item"]), str(sp.round()), str(tp.round()), str(ed.get("_status").text), k_at, "pad" if d_at.has("pad") else str(d_at.get("item", "-")), h_at, after_press, before_rel, ", ".join(near)])
	if extra:
		await _hold_shift(false)
	ov.set("pointer_override", null)
	await _settle()
	var presses: int = 0
	if not want.has("mark"):
		var slot: int = int(ed.get("_line_gate"))
		if slot >= 0 and slot < _route().size():
			var e: Dictionary = _route()[slot]
			if bool(e.get("flip", false)) != bool(want.get("flip", false)):
				await _key(KEY_F)
				await _settle()
				presses = 1
	return presses


# Builds the race order from nothing by dragging connections in the order of `order` (from the start pad).
func _build_order(order: Array, label: String) -> void:
	var t: Dictionary = ed.get("track")
	(t["route"] as Array).clear()
	t["line_shape"] = []
	t["line_curve"] = false
	ed.call("_after_edit", false)
	await _settle()
	ed.call("set_tool", "line")
	var presses: int = 0
	var seen: Dictionary = {}
	for k: int in order.size():
		var want: Dictionary = order[k]
		var key: String = "%d/%s" % [int(want["item"]), "m" if want.has("mark") else str(int(want.get("opening", 0)))]
		var extra: bool = seen.has(key)
		seen[key] = true
		presses += await _ui_connect({"pad": true} if k == 0 else order[k - 1], want, extra)
		var at_k: Dictionary = _route()[k] if k < _route().size() else {}
		if at_k.is_empty() or int(at_k["item"]) != int(want["item"]) or at_k.has("mark") != want.has("mark"):
			_log("  step %d (-> item %d): route now %s" % [k, int(want["item"]), _route_str()])
	var got: Array = []
	var ok_order: bool = _route().size() == order.size()
	for k: int in mini(_route().size(), order.size()):
		var e: Dictionary = _route()[k]
		var w: Dictionary = order[k]
		var same: bool = int(e["item"]) == int(w["item"]) and e.has("mark") == w.has("mark")
		if same and w.has("mark"):
			same = str(e["mark"]) == str(w["mark"])
		elif same:
			same = int(e.get("opening", 0)) == int(w.get("opening", 0)) and bool(e.get("flip", false)) == bool(w.get("flip", false))
		ok_order = ok_order and same
	_ok(ok_order, "%s: built order differs\n    want %s\n    got  %s" % [label, _order_str(order), _route_str()])
	_log("%s: order built by dragging, %d F presses to fix directions: %s" % [label, presses, _route_str()])


static func _order_str(order: Array) -> String:
	var parts: Array = []
	for e: Dictionary in order:
		parts.append(("%d:%s" % [e["item"], str(e["mark"]).left(1)]) if e.has("mark") else ("%d%s" % [e["item"], "<" if e.get("flip", false) else ">"]))
	return " ".join(parts)


# ---------------------------------------------------------------------------------------------------- edit rounds

func _line_state() -> String:
	var t: Dictionary = ed.get("track")
	return JSON.stringify(t.get("line_shape", [])) + "|" + JSON.stringify((t["route"] as Array).map(func(e: Dictionary) -> Array: return [e.get("item"), e.get("opening", 0), e.get("flip", false), e.get("mark", ""), e.get("off", false)]))


func _edits(label: String) -> void:
	# Auto line first: flip the first gate after the start with F and back (the planner runs on each).
	var route0: Array = _route()
	var g0: int = -1
	for k: int in range(1, route0.size()):
		if not (route0[k] as Dictionary).has("mark") and not _is_flag(int((route0[k] as Dictionary)["item"])):
			g0 = k
			break
	var auto_state: String = _line_state()
	ed.set("_line_sel", -1)
	ed.set("_line_gate", g0)
	await _key(KEY_F)
	await _settle()
	await _check(label + " auto, gate flipped")
	await _shot_at(course.call("checkpoint_frame", route0[g0])["pos"], label.replace(" ", "_") + "_flipped_auto")
	ed.set("_line_gate", g0)
	await _key(KEY_F)
	await _settle()
	await _check(label + " auto, flipped back")
	_ok(_route_str(false) == _route_str_of(auto_state), label + ": auto flip round trip changed the order: %s vs %s" % [_route_str(false), _route_str_of(auto_state)])
	# Drawn line from the auto line.
	ed.call("_curve_ensure")
	await _settle()
	await _check(label + " drawn")
	var route: Array = _route()
	var base_state: String = _line_state()
	# 1. Reorder round trip with the mouse: A B C -> A C B -> A B C.
	var a: int = -1
	for k: int in range(1, route.size() - 2):
		var ok3: bool = true
		for j: int in 3:
			var ej: Dictionary = route[k + j]
			ok3 = ok3 and not ej.has("mark") and not ej.get("off", false)
		if ok3:
			a = k
			break
	if a >= 0:
		var ea: Dictionary = route[a]
		var eb: Dictionary = route[a + 1]
		var ec: Dictionary = route[a + 2]
		await _ui_connect(ea, {"item": ec["item"], "opening": ec.get("opening", 0), "flip": ec.get("flip", false)}, false)
		await _check(label + " reordered A C B")
		await _ui_connect(ea, {"item": eb["item"], "opening": eb.get("opening", 0), "flip": eb.get("flip", false)}, false)
		await _check(label + " reordered back")
		_ok(_line_state() == base_state, label + ": reorder round trip did not give the line back exactly")
		_diff(base_state)
	# 2. Flip a gate with F and back.
	var g: int = -1
	for k: int in range(1, route.size()):
		if not (route[k] as Dictionary).has("mark") and not _is_flag(int((route[k] as Dictionary)["item"])):
			g = k
			break
	ed.set("_line_sel", -1)
	ed.set("_line_gate", g)
	await _key(KEY_F)
	await _settle()
	var before_flip_e: Dictionary = (_route()[g] as Dictionary).duplicate(true)
	await _check(label + " gate flipped")
	var fe7: Dictionary = _route()[g]
	var fr7: Dictionary = course.call("checkpoint_frame", fe7)
	var ctx: Dictionary = course.call("line_context")
	var mg: Node3D = (ctx["guide_script"] as Script).new()
	mg.set("measure_only", true)
	mg.call("build", ctx["spawn"], ctx["spawn_dir"], ctx["nodes"], ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"])
	var mp: PackedVector3Array = mg.get("loop_points")
	var mbest: int = 0
	for i: int in mp.size():
		if mp[i].distance_to(fr7["pos"]) < mp[mbest].distance_to(fr7["pos"]):
			mbest = i
	var mt: Vector3 = (mp[mini(mbest + 3, mp.size() - 1)] - mp[maxi(mbest - 3, 0)]).normalized() if mp.size() > 6 else Vector3.ZERO
	mg.free()
	_log("    flip dbg: entry before %s | after %s | frame dir %s | auto line tangent at gate %s (%d pts, nearest %.2f m)" % [JSON.stringify(before_flip_e).left(300), JSON.stringify(fe7).left(300), str(fr7["dir"]), str(mt.snapped(Vector3.ONE * 0.01)), mp.size(), mp[mbest].distance_to(fr7["pos"]) if mp.size() > 0 else -1.0])
	_log("    world h_in %s h_out %s" % [str(course.call("handle_world", fr7["xf"], fe7.get("h_in"))), str(course.call("handle_world", fr7["xf"], fe7.get("h_out")))])
	await _shot_at(course.call("checkpoint_frame", route[g])["pos"], label.replace(" ", "_") + "_flipped_drawn")
	ed.set("_line_gate", g)
	await _key(KEY_F)
	await _settle()
	await _check(label + " flipped back")
	_ok(_line_state() == base_state, label + ": flip round trip did not give the line back exactly")
	_diff(base_state)
	# 3. Delete on a gate point (disconnect) and drag it back in from the one before.
	ed.set("_line_sel", -1)
	ed.set("_line_gate", g)
	await _key(KEY_DELETE)
	await _settle()
	await _check(label + " gate disconnected")
	var eg: Dictionary = route[g]
	await _ui_connect(route[g - 1], {"item": eg["item"], "opening": eg.get("opening", 0), "flip": eg.get("flip", false)}, false)
	await _check(label + " gate reconnected")
	_ok(_route_str(false) == _route_str_of(base_state), label + ": reconnect did not restore the order: %s vs %s" % [_route_str(false), _route_str_of(base_state)])
	# 4. A flag not in the race order yet (taken out of it), and the line's nearest point dragged onto its dot on the
	# near side, the way a track maker adds a flag: it joins the order there, passed on that side. Undone after.
	var flag_slot: int = -1
	for k: int in route.size():
		if _is_flag(int((route[k] as Dictionary)["item"])) and not (route[k] as Dictionary).get("off", false):
			flag_slot = k
			break
	if flag_slot >= 0 and bool(course.call("curve_on")):
		var before_flag: String = _line_state()
		var fe: Dictionary = route[flag_slot]
		var f_item: int = int(fe["item"])
		var fpos: Vector3 = v3((ed.get("track")["items"] as Array)[f_item]["pos"])
		(_route() as Array).remove_at(flag_slot)
		ed.call("_after_edit", false)
		await _settle()
		await _shot_at(fpos, label.replace(" ", "_") + "_flag_taken_out")
		var shape: Array = ed.get("track")["line_shape"]
		var pk: int = -1
		var pk_d: float = 6.0
		for i: int in shape.size():
			var dd: float = v3(shape[i]["pos"]).distance_to(fpos)
			if dd < pk_d:
				pk = i
				pk_d = dd
		if pk >= 0:
			var p0: Vector3 = v3(shape[pk]["pos"])
			var dots: Array = _dots_of(f_item, 0, fe.has("mark"))
			var dot: Dictionary = dots[0]
			for d: Dictionary in dots:
				if (d["pos"] as Vector3).distance_to(p0) < (dot["pos"] as Vector3).distance_to(p0):
					dot = d
			await _look([p0, dot["pos"]])
			ed.set("_line_sel", pk)
			ed.call("_refresh_line_marks")
			await _frames(1)
			await _drag(ov.call("unproject", p0), ov.call("unproject", dot["pos"]), 14)
			ov.set("pointer_override", null)
			await _settle()
			var back_in: bool = false
			for e2: Dictionary in _route():
				back_in = back_in or int(e2["item"]) == f_item
			_ok(back_in, label + ": a line point dropped on the flag's dot did not put it in the race order")
			await _check(label + " flag joined by dragging a point onto it")
			_log("    joined: point %s dot %s side now %s; route %s" % [str(p0.snapped(Vector3.ONE * 0.01)), str((dot["pos"] as Vector3).snapped(Vector3.ONE * 0.01)), str(_route().filter(func(e3: Dictionary) -> bool: return int(e3["item"]) == f_item).map(func(e3: Dictionary) -> String: return str(e3.get("mark", "<" if e3.get("flip", false) else ">")))), _route_str()])
			await _shot_at(fpos, label.replace(" ", "_") + "_flag_joined")
			ed.call("undo")
			await _settle()
		ed.call("undo")
		await _settle()
		_ok(_line_state() == before_flag, label + ": undo after the flag join did not give the line back")
	# 5. Move a gate 0.6 m and back with its gizmo arrow (drawn stretches stay).
	await _check(label + " after edits")
	_log("%s: edits done" % label)


# Proof for the flag guard: the drawn line pushed about the way a track maker does it (points near flags dragged up
# to 2 m, flags moved up to 1.5 m after the line was drawn), each state built with the guard off and on.
func _flag_fuzz(label: String, rounds: int) -> void:
	var t: Dictionary = ed.get("track")
	var guide: Node3D = course.get("guide")
	var base_shape: Array = (t["line_shape"] as Array).duplicate(true)
	var base_items: Array = (t["items"] as Array).duplicate(true)
	var state0: String = _line_state()
	var flags: Array = []
	for e: Dictionary in _route():
		if _is_flag(int(e["item"])) and not e.get("off", false) and not flags.has(int(e["item"])):
			flags.append(int(e["item"]))
	if flags.is_empty() or base_shape.is_empty():
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1218
	var bad: Dictionary = {"off": 0, "on": 0}
	var tally: Dictionary = {"off": {}, "on": {}}
	var guards: int = 0
	var changed_good: int = 0
	var good_states: int = 0
	for it: int in rounds:
		var shape2: Array = base_shape.duplicate(true)
		var items2: Array = base_items.duplicate(true)
		if it % 2 == 0:
			var moves: int = rng.randi_range(1, 3)
			for mv: int in moves:
				var fi: int = flags[rng.randi_range(0, flags.size() - 1)]
				var fp: Vector3 = v3(base_items[fi]["pos"])
				var cands: Array = []
				for k: int in shape2.size():
					if v3(shape2[k]["pos"]).distance_to(fp) < 5.0:
						cands.append(k)
				if cands.is_empty():
					continue
				var k2: int = cands[rng.randi_range(0, cands.size() - 1)]
				var off: Vector3 = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.3, 2.0)
				var np: Vector3 = v3(shape2[k2]["pos"]) + off
				shape2[k2]["pos"] = [np.x, np.y, np.z]
		else:
			var fi2: int = flags[rng.randi_range(0, flags.size() - 1)]
			var off2: Vector3 = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.3, 1.5)
			var fp2: Vector3 = v3(items2[fi2]["pos"]) + off2
			items2[fi2]["pos"] = [fp2.x, fp2.y, fp2.z]
		t["line_shape"] = shape2
		t["items"] = items2
		var lens: Array = []
		var off_good: bool = false
		for mode: String in ["off", "on"]:
			guide.set("flag_guard", mode == "on")
			course.call("refresh_route")
			_silent = true
			_tally = {}
			await _check("fuzz")
			_silent = false
			lens.append(float(guide.get("lap_length")))
			var n_bad: int = 0
			for c: Variant in _tally:
				n_bad += int(_tally[c])
				tally[mode][c] = int(tally[mode].get(c, 0)) + int(_tally[c])
			if n_bad > 0:
				bad[mode] += 1
			elif mode == "off":
				good_states += 1
				off_good = true
			if mode == "on":
				guards += (guide.get("guarded") as Dictionary).size()
		if off_good and absf(float(lens[0]) - float(lens[1])) > 0.01:
			changed_good += 1
		await _frames(1)
	t["line_shape"] = base_shape
	t["items"] = base_items
	guide.set("flag_guard", true)
	course.call("refresh_route")
	ed.call("_after_edit", false)
	await _settle()
	_log("%s flag fuzz, %d edited states: guard OFF -> %d broken states %s | guard ON -> %d broken states %s | turns laid in %d; good lines the guard changed: %d of %d" % [label, rounds, int(bad["off"]), str(tally["off"]), int(bad["on"]), str(tally["on"]), guards, changed_good, good_states])
	_ok(int(bad["on"]) <= int(bad["off"]), label + ": the flag guard made things worse")
	_ok(_line_state() == state0, label + ": fuzz did not restore the track")


# Every locked flag (a tall flag beside a gate, a flag in a slalom row) is on one of its 90 degree steps (owner
# 2026-12-18).
func _tall_square(label: String, only_items: Array) -> void:
	var items: Array = ed.get("track")["items"]
	var n: int = 0
	for i: int in only_items:
		var lock: Vector3 = ed.call("_flag_lock", i)
		if lock == Vector3.ZERO:
			continue
		n += 1
		var y: float = float(items[i].get("yaw", 0.0))
		_ok(absf(wrapf(float(ed.call("_square_yaw", i, y)) - y, -180.0, 180.0)) < 0.5, "%s: flag %d is not on a 90 degree step of its gate or row (yaw %.1f)" % [label, i, y])
	for i2: int in only_items:
		var pen: float = ed.call("_yaw_penalty", i2, float(items[i2].get("yaw", 0.0)))
		var best_pen: float = INF
		for k: int in [-1, 0, 1]:
			best_pen = minf(best_pen, float(ed.call("_yaw_penalty", i2, float(items[i2].get("yaw", 0.0)) + 90.0 * k)))
		_log("    flag %d placement penalty %.0f (yaw %.1f, best of its steps on that side %.0f)" % [i2, pen, float(items[i2].get("yaw", 0.0)), best_pen])
		_ok(pen < 5.0 or best_pen >= 5.0, "%s: flag %d turned so its opening is in a gate's way, though a step on that side was clear" % [label, i2])
	_log("%s: %d locked flags checked (tall beside a gate, slalom rows)" % [label, n])


# The pure automatic line of the current route (what a drawn stretch is fitted to): its sharpest turn and where.
func _auto_kink() -> String:
	var ctx: Dictionary = course.call("line_context")
	var g: Node3D = (ctx["guide_script"] as Script).new()
	g.set("measure_only", true)
	g.call("build", ctx["spawn"], ctx["spawn_dir"], ctx["nodes"], ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"])
	var pts: PackedVector3Array = g.get("loop_points")
	var warns: Array = g.get("warnings")
	g.free()
	var rs: PackedVector3Array = _resample(pts, 0.25)
	var worst: float = 0.0
	var at: int = 0
	for i: int in range(2, rs.size()):
		var a: Vector3 = rs[i - 1] - rs[i - 2]
		var b: Vector3 = rs[i] - rs[i - 1]
		if a.length() > 0.05 and b.length() > 0.05 and rad_to_deg(a.angle_to(b)) > worst:
			worst = rad_to_deg(a.angle_to(b))
			at = i - 1
	var near: Array = []
	for j: int in range(maxi(at - 8, 0), mini(at + 9, rs.size())):
		near.append(str(rs[j].snapped(Vector3.ONE * 0.01)))
	return "sharpest %.0f deg at %s; %s | warnings %s" % [worst, str(rs[at].snapped(Vector3.ONE * 0.1)) if rs.size() > 0 else "-", " ".join(near), str(warns)]


func _is_flag(item: int) -> bool:
	var items: Array = ed.get("track")["items"]
	if item < 0 or item >= items.size():
		return false
	return bool(mod.get("catalog").call("one_sided", str(items[item].get("gate"))))


func _guard_dbg() -> void:
	var tr: RefCounted = mod.get("tracks")
	for pair: Array in [[SAG, "Sagittarius"], [URSA, "Ursa"]]:
		await _open(str(pair[0]))
		var guide: Node3D = course.get("guide")
		await _check(str(pair[1]) + " saved")
		var pts: PackedVector3Array = guide.get("loop_points")
		var gap_i: int = -1
		for i: int in range(1, pts.size()):
			if pts[i].distance_to(pts[i - 1]) > 0.6:
				gap_i = i
				_log("  big step %.2f m at %d: %s -> %s" % [pts[i].distance_to(pts[i - 1]), i, str(pts[i - 1]), str(pts[i])])
		for g: Dictionary in guide.get("guard_log"):
			_log("  guard %s" % JSON.stringify(g))
		var nodes: Array = course.call("path_nodes")
		for g2: Dictionary in guide.get("guard_log"):
			var nd: Dictionary = nodes[int(g2["node"])] if int(g2["node"]) < nodes.size() else {}
			_log("    node %d = %s side %s at %s, mounted %s" % [int(g2["node"]), str(nd.get("type")), str(nd.get("side")), str(nd.get("pos")), str(nd.get("mounted"))])
		if str(pair[1]) == "Ursa":
			var sg: Dictionary = tr.call("get_track", URSA)
			await _build_order(_expected_from(sg["route"], ["split_s", "loop_over"]), "Ursa dbg")
			await _check("Ursa dbg auto")
			for g3: Dictionary in guide.get("guard_log"):
				_log("  auto guard %s" % JSON.stringify(g3))
			var nodes2: Array = course.call("path_nodes")
			for ni: int in nodes2.size():
				var nd2: Dictionary = nodes2[ni]
				if str(nd2.get("type")) == "mark":
					_log("    mark node %d slot %d item %d side %s pos %s s %.2f" % [ni, int(nd2["slot"]), int(nd2["item"]), str(nd2["side"]), str(nd2["pos"]), float((guide.get("node_s") as PackedFloat32Array)[ni]) if ni < (guide.get("node_s") as PackedFloat32Array).size() else -1.0])
			var cross: Dictionary = _crossings()
			_log("    gate crossings (slot -> line index): %s" % str(cross))
			var pts2: PackedVector3Array = guide.get("loop_points")
			var c14: Vector3 = v3((ed.get("track")["items"] as Array)[14]["pos"])
			var route2: Array = _route()
			var slots_sorted: Array = cross.keys()
			slots_sorted.sort()
			for k: int in slots_sorted.size():
				var sa: int = int(slots_sorted[k])
				var sb: int = int(slots_sorted[(k + 1) % slots_sorted.size()])
				var ia: int = int(cross[sa])
				var ib: int = int(cross[sb])
				if ib <= ia:
					ib = pts2.size() - 1
				var bi: int = -1
				var bd: float = INF
				for i: int in range(ia, ib + 1):
					var d: float = Vector2(pts2[i].x - c14.x, pts2[i].z - c14.z).length()
					if d < bd:
						bd = d
						bi = i
				if bd < 3.0:
					var tn: Vector3 = pts2[mini(bi + 2, pts2.size() - 1)] - pts2[maxi(bi - 2, 0)]
					tn.y = 0.0
					var tp: Vector3 = c14 - pts2[bi]
					tp.y = 0.0
					_log("    flag 14 passed between slot %d and %d (line %d..%d) at %d, %.2f m, on the pilot's %s" % [sa, sb, ia, ib, bi, bd, "left" if Vector3.UP.cross(tn.normalized()).dot(tp) > 0.0 else "right"])
			ov.call("set_view", 0.0, 90.0)
			var it14: Vector3 = v3((ed.get("track")["items"] as Array)[14]["pos"])
			ov.call("frame", it14, 7.0)
			await _wait(1.0)
			await _shot("ursa_flag14_auto")


# Where the line goes through each gate of the race order the right way (slot -> line point index).
func _crossings() -> Dictionary:
	var out: Dictionary = {}
	var pts: PackedVector3Array = course.get("guide").get("loop_points")
	var route: Array = _route()
	for slot: int in route.size():
		var e: Dictionary = route[slot]
		if e.has("mark") or e.get("off", false):
			continue
		var f: Dictionary = course.call("checkpoint_frame", e)
		if f.is_empty():
			continue
		var xf: Transform3D = f["xf"]
		var half: Vector2 = (f["size"] as Vector2) * 0.5
		for i: int in range(1, pts.size()):
			var da: float = (pts[i - 1] - xf.origin).dot(xf.basis.z)
			var db: float = (pts[i] - xf.origin).dot(xf.basis.z)
			if da < 0.0 and db >= 0.0:
				var c: Vector3 = pts[i - 1].lerp(pts[i], da / (da - db)) - xf.origin
				if absf(c.dot(xf.basis.x)) < half.x and absf(c.dot(xf.basis.y)) < half.y:
					out[slot] = i
					break
	return out


func _shot_at(at: Vector3, name: String) -> void:
	ov.call("set_view", 0.0, 90.0)
	ov.call("frame", at, 9.0)
	await _wait(0.9)
	await _shot(name)


# What differs from an earlier line state: per route slot, the handles and the shaping points after it.
func _diff(state: String) -> void:
	if _line_state() == state:
		return
	var was: Array = JSON.parse_string(state.get_slice("|", 0))
	var now: Array = ed.get("track")["line_shape"]
	var per: Dictionary = {}
	for sp: Dictionary in was:
		per[int(sp["after"])] = per.get(int(sp["after"]), 0) + 1
	var per2: Dictionary = {}
	for sp: Dictionary in now:
		per2[int(sp["after"])] = per2.get(int(sp["after"]), 0) + 1
	_log("    points per slot was %s now %s" % [str(per), str(per2)])
	var n: int = mini(was.size(), now.size())
	var first: int = -1
	for i: int in n:
		if JSON.stringify(was[i]) != JSON.stringify(now[i]):
			first = i
			break
	if first >= 0:
		_log("    first differing point %d: %s vs %s" % [first, JSON.stringify(was[first]).left(160), JSON.stringify(now[first]).left(160)])
	_log("    route was %s now %s" % [state.get_slice("|", 1).left(300), _line_state().get_slice("|", 1).left(300)])


func _route_str_of(state: String) -> String:
	var parts: Array = []
	var arr: Array = JSON.parse_string(state.get_slice("|", 1))
	for e: Array in arr:
		var s: String = ("%d:%s" % [int(e[0]), str(e[3]).left(1)]) if str(e[3]) != "" else ("%d%s" % [int(e[0]), "<" if e[2] else ">"])
		if int(e[1]) > 0:
			s += "/o%d" % int(e[1])
		parts.append(s + ("(off)" if e[4] else ""))
	return " ".join(parts)


# ---------------------------------------------------------------------------------------------------- tracks

func _expected_from(route: Array, keep: Array = []) -> Array:
	var out: Array = []
	for e: Dictionary in route:
		if e.get("off", false):
			continue
		var w: Dictionary = {"item": int(e["item"])}
		if e.has("mark"):
			w["mark"] = str(e["mark"])
		else:
			w["opening"] = int(e.get("opening", 0))
			w["flip"] = bool(e.get("flip", false))
			for f: String in keep:
				if e.get(f, false):
					w[f] = true
		out.append(w)
	return out


func _open(id: String, new_track: bool = false) -> void:
	if ed.visible:
		ed.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.6)
	if new_track:
		mod.call("open_editor", true, "", "large", "")
	else:
		var tr: RefCounted = mod.get("tracks")
		var t: Dictionary = tr.call("get_track", id)
		mod.call("select_zone", str(t.get("zone", "large")))
		mod.call("select_track", id)
		await _wait(0.5)
		mod.call("open_editor", false, id)
	await _wait(1.5)
	# A new track opens with the drone panel over the view: closed, as a track maker does before building.
	var db: Button = ed.get("_drone_button")
	if db != null and db.button_pressed:
		db.button_pressed = false
	ed.call("set_tool", "line")
	await _frames(2)


func _place(items: Array) -> void:
	var t: Dictionary = ed.get("track")
	t["items"] = items
	(t["route"] as Array).clear()
	ed.call("_after_edit", true)
	await _settle()


# A gate turned so its opening faces along `heading` (a level direction).
func _gate(gid: String, at: Vector3, heading: Vector3) -> Dictionary:
	var item: Dictionary = {"gate": gid, "pos": [at.x, at.y, at.z], "yaw": 0.0, "on": -1}
	# Opening normal of the model at yaw 0 (catalog), turned to the heading.
	var cat: RefCounted = mod.get("catalog")
	var op: Dictionary = (cat.call("openings", gid) as Array)[0]
	var n: Vector3 = v3(op.get("normal", [0, 0, -1]))
	item["yaw"] = wrapf(rad_to_deg(atan2(heading.x, heading.z) - atan2(n.x, n.z)), -180.0, 180.0)
	return item


func _flag(gid: String, at: Vector3) -> Dictionary:
	return {"gate": gid, "pos": [at.x, at.y, at.z], "yaw": 0.0, "on": -1}


func _synthetic() -> void:
	# Slalom: a gate, six flags 3.5 m apart on a straight line passed left, right, left..., a gate, a hairpin flag,
	# a chicane of three gates turned against each other, a last hairpin flag back to the start gate.
	await _open("", true)
	var y: float = 0.0
	var o: Vector3 = Vector3(0.0, y, -6.0)
	var items: Array = []
	items.append(_gate("ZCG", o + Vector3(-15.0, 0, 0), Vector3.RIGHT))          # 0
	for k: int in 6:
		items.append(_flag("ZCX", o + Vector3(-9.0 + 3.5 * k, 0, 0)))             # 1..6
	items.append(_gate("ZCG", o + Vector3(14.0, 0, 0), Vector3.RIGHT))           # 7
	items.append(_flag("ZCX", o + Vector3(19.0, 0, 3.0)))                       # 8
	items.append(_gate("ZCG", o + Vector3(10.0, 0, 9.0), Vector3(-1, 0, 0.6).normalized()))   # 9
	items.append(_gate("ZCG", o + Vector3(4.0, 0, 11.0), Vector3(-1, 0, -0.6).normalized()))  # 10
	items.append(_gate("ZCG", o + Vector3(-2.0, 0, 9.0), Vector3(-1, 0, 0.6).normalized()))   # 11
	items.append(_flag("ZCX", o + Vector3(-19.0, 0, 4.0)))                      # 12
	await _place(items)
	var order: Array = [{"item": 0, "opening": 0, "flip": false}]
	for k: int in 6:
		order.append({"item": 1 + k, "mark": "left" if k % 2 == 0 else "right"})
	order.append({"item": 7, "opening": 0, "flip": false})
	order.append({"item": 8, "mark": "left"})
	for g: int in [9, 10, 11]:
		order.append({"item": g, "opening": 0, "flip": false})
	order.append({"item": 12, "mark": "left"})
	await _flag_track("slalom", order)
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot("slalom_auto_top")
	await _edits("slalom")
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot("slalom_drawn_top")

	# Tight: flags 2.5 m apart, staggered 0.8 m either side of the line, passed alternately.
	var items2: Array = []
	items2.append(_gate("ZCG", o + Vector3(-12.0, 0, 0), Vector3.RIGHT))
	for k: int in 7:
		items2.append(_flag("ZCX", o + Vector3(-7.0 + 2.5 * k, 0, 0.8 if k % 2 == 0 else -0.8)))
	items2.append(_gate("ZCG", o + Vector3(13.0, 0, 0), Vector3.RIGHT))
	items2.append(_flag("ZCX", o + Vector3(17.0, 0, 4.0)))
	items2.append(_flag("ZCX", o + Vector3(-16.0, 0, 4.0)))
	await _place(items2)
	var order2: Array = [{"item": 0, "opening": 0, "flip": false}]
	for k: int in 7:
		order2.append({"item": 1 + k, "mark": "right" if k % 2 == 0 else "left"})
	order2.append({"item": 8, "opening": 0, "flip": false})
	order2.append({"item": 9, "mark": "left"})
	order2.append({"item": 10, "mark": "left"})
	await _flag_track("tight slalom", order2)
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot("tight_auto_top")
	await _edits("tight slalom")
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot("tight_drawn_top")

	# Locked flags (owner 2026-12-18): a mini-flag slalom, a tall flag beside a gate and a lone mini flag, all placed at
	# odd angles: each turns to a 90 degree step of its row / gate.
	var cat: RefCounted = mod.get("catalog")
	var hw: float = (cat.call("aabb", "ZCG") as AABB).end.x
	var items3: Array = []
	items3.append(_gate("ZCG", o + Vector3(-12.0, 0, 0), Vector3.RIGHT))                          # 0
	var tall: Dictionary = _flag("ZCXT", o + Vector3(6.0, 0, -(hw + 0.8)))                         # 1
	tall["yaw"] = 60.0
	items3.append(tall)
	for k: int in 3:
		var mf: Dictionary = _flag("ZCN", o + Vector3(-6.0 + 3.0 * k, 0, 0.6 if k % 2 == 0 else -0.6))  # 2..4
		mf["yaw"] = [23.0, 41.0, -17.0][k]
		items3.append(mf)
	items3.append(_gate("ZCG", o + Vector3(6.0, 0, 0), Vector3.RIGHT))                            # 5
	var lone: Dictionary = _flag("ZCN", o + Vector3(-18.0, 0, -3.0))                               # 6
	lone["yaw"] = 37.0
	items3.append(lone)
	var pole: Dictionary = _flag("C27d", o + Vector3(-20.0, 0, 4.0))                              # 7
	pole["yaw"] = -28.0
	items3.append(pole)
	await _place(items3)
	var order3: Array = [{"item": 0, "opening": 0, "flip": false}, {"item": 2, "mark": "right"}, {"item": 3, "mark": "left"},
			{"item": 4, "mark": "right"}, {"item": 5, "opening": 0, "flip": false}, {"item": 1, "mark": "left"}, {"item": 6, "mark": "left"}, {"item": 7, "mark": "right"}]
	await _flag_track("locked flags", order3)
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot("locked_auto_top")
	await _edits("locked flags")


# Flags as one-sided gates (owner 2026-12-18): the track's old flag turns (route "mark" entries, set in the data as
# older tracks hold them) made gates with the editor's button, drawn and auto, fuzzed both ways; then the race order
# built again from nothing by dragging onto the flags' gate dots.
# The flags the line hardly turns into (owner 2026-12-18: turned into from the entry side, 20 deg or more).
func _cut_log(label: String) -> void:
	var cuts: Array = ed.call("_flag_cuts")
	_log("    %s: flags turned into less than 20 deg: %s" % [label, str(cuts.map(func(c: Array) -> String: return "%d (%+.0f)" % [int(c[0]) + 1, float(c[1])]))])


# The cut warning's "Fix them" button: every flag it reports is fixed or reported as needing a move, the line stays
# sound, and one undo gives the line back.
func _fix_cuts(label: String, keep: bool = true) -> void:
	var cuts: Array = ed.call("_flag_cuts")
	if cuts.is_empty():
		return
	var before: String = _line_state() + JSON.stringify(_items())
	var at0: int = int(ed.get("_history_at"))
	var res: Array = ed.call("_fix_flag_cuts", cuts.map(func(c: Array) -> int: return int(c[0])))
	_log("    %s, right after the fix (before the auto line re-plans): route %s, history at %d" % [label, _route_str(), int(ed.get("_history_at"))])
	_cut_log(label + " right after the fix")
	await _settle()
	_log("    %s, settled: history at %d" % [label, int(ed.get("_history_at"))])
	_log("    %s, Fix button: fixed %s, left %s; route %s" % [label, str(res[0]), str((res[1] as Array).map(func(x: Variant) -> int: return int(x) + 1)), _route_str()])
	await _check(label + " cut flags fixed")
	_cut_log(label + " cut flags fixed")
	var still: Array = (ed.call("_flag_cuts") as Array).map(func(c: Array) -> int: return int(c[0]))
	for f: Array in res[0]:
		_ok(not still.has(int(f[0])), "%s: flag %d still cut after the fix" % [label, int(f[0]) + 1])
	if not (res[0] as Array).is_empty():
		# One step for the fix (plus one if the auto line re-planned after it).
		var steps: int = int(ed.get("_history_at")) - at0
		_ok(steps >= 1 and steps <= 2, "%s: the fix took %d undo steps" % [label, steps])
		for k: int in steps:
			ed.call("undo")
			await _settle()
		_ok(_line_state() + JSON.stringify(_items()) == before, label + ": undo did not take the cut fix back")
		if keep:
			for k2: int in steps:
				ed.call("redo")
				await _settle()


func _flag_track(label: String, legacy: Array) -> void:
	var t: Dictionary = ed.get("track")
	t["route"] = legacy.duplicate(true)
	t["line_shape"] = []
	t["line_curve"] = false
	var yaws0: String = JSON.stringify((t["items"] as Array).map(func(it: Dictionary) -> float: return float(it.get("yaw", 0.0))))
	ed.call("_after_edit", false)
	await _settle()
	# The track maker's own turns stay as placed (the 90 degree locks are only for the editor's own turning).
	_ok(JSON.stringify((t["items"] as Array).map(func(it: Dictionary) -> float: return float(it.get("yaw", 0.0)))) == yaws0, label + ": an edit turned the track maker's flags")
	await _check(label + " old flag turns, auto")
	_cut_log(label + " old flag turns")
	if label == "locked flags":
		# Its mini-flag slalom stands 0.6 m either side of a straight line: flown straight past - the editor must say so.
		_ok(not (ed.call("_flag_cuts") as Array).is_empty(), label + ": a straight-line slalom (flags a pilot can fly past) was not reported")
	# The warning's Fix button on these flags (taken back after).
	await _fix_cuts(label + " old flag turns", false)
	ed.call("_curve_ensure")
	await _settle()
	await _check(label + " old flag turns, drawn")
	var order: Array = await _flags_made_gates(label, [])
	await _build_order(order, label)
	await _check(label + " auto")


# Makes the drawn line's flag turns one-sided gates with the editor's button and checks it (fuzz before and after:
# the same edits on the turn marks and on the gates), undoes it exactly, then keeps the flags turned the way the
# button set them (their gates' sides) for the order built after. Returns that order.
func _flags_made_gates(label: String, keep: Array) -> Array:
	var t: Dictionary = ed.get("track")
	var turns: Array = ed.call("_flag_turn_slots")
	if turns.is_empty():
		return _expected_from(_route(), keep)
	await _flag_fuzz(label + " flag turns", 80)
	var before: String = _line_state() + JSON.stringify(t["items"])
	var legacy: Array = (_route() as Array).duplicate(true)
	var n: int = ed.call("_flags_to_gates", turns)
	await _settle()
	_log("%s: %d flag turns made one-sided gates: %s" % [label, n, _route_str()])
	_ok(n == turns.size() and (ed.call("_flag_turn_slots") as Array).is_empty(), label + ": not every flag turn became a gate")
	await _check(label + " flags made gates, drawn")
	_tall_square(label + " flags made gates", turns.map(func(sl: Variant) -> int: return int((_route()[int(sl)] as Dictionary)["item"])))
	_log("%s: editor warns of gates backwards at race order %s" % [label, str((ed.call("_gate_problems") as Array).map(func(x: Variant) -> int: return int(x) + 1))])
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot(label.replace(" ", "_") + "_flag_gates_top")
	for e: Dictionary in _route():
		if _is_flag(int(e["item"])):
			await _shot_at(course.call("checkpoint_frame", e)["pos"], label.replace(" ", "_") + "_flag_gate_close")
			break
	# The other way back on one flag: "Go round it instead" gives the turn on the side it had.
	var conv_state: String = _line_state() + JSON.stringify(t["items"])
	var one: int = int(turns[0])
	ed.call("_flags_to_turns", [one])
	await _settle()
	_ok(str((_route()[one] as Dictionary).get("mark", "")) == str((legacy[one] as Dictionary).get("mark", "?")), label + ": gate -> turn gave side %s, was %s" % [str((_route()[one] as Dictionary).get("mark", "none")), str((legacy[one] as Dictionary).get("mark"))])
	await _check(label + " one flag gone round again")
	_log("    auto line there: %s" % _auto_kink())
	ed.call("undo")
	await _settle()
	_ok(_line_state() + JSON.stringify(t["items"]) == conv_state, label + ": undo after going round again did not give the gates back")
	await _flag_fuzz(label + " flag gates", 80)
	var order: Array = _expected_from(_route(), keep)
	var turned: Array = (t["items"] as Array).duplicate(true)
	ed.call("undo")
	await _settle()
	_ok(_line_state() + JSON.stringify(t["items"]) == before, label + ": undo after making the flags gates did not give the track back")
	t["items"] = turned
	ed.call("_after_edit", true)
	await _settle()
	return order


func _reference(id: String, label: String) -> void:
	# (Line QA r2 builder 2026-12-21: the owner's Sagittarius copy is no longer in his user tracks and the run stopped
	# here. A missing track is skipped and said so; the built-in Sagittarius is not opened in the editor instead - the
	# owner's line_curve tracks stay out of the editor.)
	if ((mod.get("tracks") as RefCounted).call("get_track", id) as Dictionary).is_empty():
		_log("%s: track %s is not there - skipped" % [label, id])
		return
	await _open(id)
	var t: Dictionary = ed.get("track")
	var own: String = _route_str()
	_log("%s: own order %s" % [label, own])
	await _check(label + " as saved")
	_cut_log(label + " as saved")
	course.get("guide").set("flag_guard", false)
	course.call("refresh_route")
	await _frames(2)
	await _check(label + " as saved, flag guard off")
	course.get("guide").set("flag_guard", true)
	course.call("refresh_route")
	await _frames(2)
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot(label.replace(" ", "_") + "_as_saved_top")
	# The editor's own warnings on the saved line, and its one-click fixes (undone after: probes never save).
	var gb: Array = ed.call("_gate_problems")
	var fb: Array = ed.call("_flag_problems")
	_log("%s: editor warns of gates backwards at race order %s, flags %s" % [label, str(gb.map(func(x: Variant) -> int: return int(x) + 1)), str(fb.map(func(x: Variant) -> int: return int(x) + 1))])
	if not gb.is_empty() or not fb.is_empty():
		var saved_state: String = _line_state()
		if not gb.is_empty():
			ed.call("_curve_fit_around", gb)
			ed.call("_after_edit", false)
			await _settle()
		var fb2: Array = ed.call("_flag_problems")
		if not fb2.is_empty():
			ed.call("_curve_fit_around", fb2)
			ed.call("_after_edit", false)
			await _settle()
		await _check(label + " as saved, after the editor's fix buttons")
		_log("%s: after the fixes the editor warns of gates %s, flags %s" % [label, str((ed.call("_gate_problems") as Array).map(func(x: Variant) -> int: return int(x) + 1)), str((ed.call("_flag_problems") as Array).map(func(x: Variant) -> int: return int(x) + 1))])
		await _shot(label.replace(" ", "_") + "_as_saved_fixed_top")
		while _line_state() != saved_state and bool(ed.call("can_undo") if ed.has_method("can_undo") else true):
			ed.call("undo")
			await _settle()
			if _line_state() == saved_state:
				break
			if int(ed.get("_history_at")) <= 0:
				break
		_ok(_line_state() == saved_state, label + ": undo did not bring the saved line back")
		# His line with its gates laid the right way again (as he would after the warning), for what follows.
		if not gb.is_empty():
			ed.call("_curve_fit_around", gb)
			ed.call("_after_edit", false)
			await _settle()
	var order: Array = await _flags_made_gates(label, ["split_s", "loop_over"])
	await _build_order(order, label)
	# Vertical moves of the reference set from the crossing panel's choices.
	for slot: int in mini(order.size(), _route().size()):
		var w: Dictionary = order[slot]
		if w.get("split_s", false):
			ed.call("_choose_move", slot, "entry", "split_s")
		if w.get("loop_over", false):
			ed.call("_choose_move", slot, "exit", "loop")
	await _settle()
	await _check(label + " reference order, auto line")
	_cut_log(label + " reference order, auto line")
	await _fix_cuts(label + " reference order")
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(1.0)
	await _shot(label.replace(" ", "_") + "_reference_top")
	await _edits(label)


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	gs = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	mod = boot.get_node_or_null("Mod") if boot != null else null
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
	gs.call("set_paused", true)
	await _wait(1.0)
	ed = mod.get("editor")
	course = mod.get("course")
	ov = mod.get("overview")
	var started: int = Time.get_ticks_msec()

	if only.contains("guarddbg"):
		await _guard_dbg()
	if only == "" or only.contains("synthetic"):
		await _synthetic()
	# The owner's own race orders for his two edited tracks (owner 2026-12-18: "use my race order for the 2 tracks"),
	# vertical moves included.
	if only == "" or only.contains("sag"):
		await _reference(SAG, "Sagittarius")
	if only == "" or only.contains("ursa"):
		await _reference(URSA, "Ursa")
	if only.contains("smoothkeep"):
		await _smooth_keep(URSA, "Ursa")
		await _smooth_keep("builtin_multigp_gq_2025_summer", "Sagittarius")

	if ed.visible:
		ed.set("dirty", false)
		mod.call("close_editor", "", false)
	_log("DONE: %d checks passed, %d failed, %.0f s" % [_passes, _fails, (Time.get_ticks_msec() - started) / 1000.0])
	get_tree().quit()


# Sagittarius as the MultiGP render flies it (research layout.json order, built-in route) on the owner's layout:
# his items 0-8 = the built-in's, 9 = flag n6, 10 = flag n9, 11 = flag n14, 12 = flag n16, 13 = his stand-alone flag
# for n2, 14 = gate n17; the built-in's gate n15 is not in his layout.
func _sag_order() -> Array:
	return [
		{"item": 0, "opening": 0, "flip": false},
		{"item": 13, "mark": "left"},
		{"item": 1, "opening": 0, "flip": false},
		{"item": 2, "opening": 0, "flip": false},
		{"item": 3, "opening": 0, "flip": false},
		{"item": 9, "mark": "left"},
		{"item": 4, "opening": 0, "flip": false},
		{"item": 1, "opening": 0, "flip": true},
		{"item": 10, "mark": "left"},
		{"item": 5, "opening": 0, "flip": false},
		{"item": 6, "opening": 0, "flip": false},
		{"item": 7, "opening": 0, "flip": false},
		{"item": 8, "opening": 0, "flip": false},
		{"item": 11, "mark": "left"},
		{"item": 12, "mark": "left"},
		{"item": 14, "opening": 0, "flip": false},
	]


# ---------------------------------------------------------------------------------------------------- smooth line keeps points
# Owner 2026-12-19: "keep the points as the user made them but just smooth it so the curves are smoother point to
# point". The handles are roughed up (each one turned a different way), then Smooth line: every point and gate crossing
# must stay where it is, no point added or lost, each point's two handles in line, and the line turning less.
func _anchor_snap() -> Array:
	var out: Array = []
	for a: Variant in course.get("guide").get("curve_anchors"):
		out.append([(a as Dictionary)["pos"], (a as Dictionary)["in"], (a as Dictionary)["out"], bool((a as Dictionary).get("cp", false))])
	return out


func _dump_anchors(label: String, rough: Array, smooth: Array) -> void:
	var dump: Array = []
	for pair: Array in [["rough", rough], ["smooth", smooth]]:
		var rows: Array = []
		for r: Array in pair[1]:
			rows.append([_plain(r[0]), _plain(r[1]), _plain(r[2]), r[3]])
		dump.append({"name": pair[0], "anchors": rows})
	var df: FileAccess = FileAccess.open(OUT + "anchors_%s.json" % label, FileAccess.WRITE)
	df.store_string(JSON.stringify(dump))
	df.close()


func _turning() -> Array:
	var pts: PackedVector3Array = _resample(course.get("guide").get("loop_points"), 0.25)
	var total: float = 0.0
	var worst: float = 0.0
	for i: int in range(1, pts.size() - 1):
		var a: Vector3 = pts[i] - pts[i - 1]
		var b: Vector3 = pts[i + 1] - pts[i]
		if a.length() < 1e-4 or b.length() < 1e-4:
			continue
		var ang: float = rad_to_deg(a.angle_to(b))
		total += ang
		worst = maxf(worst, ang)
	return [total, worst]


func _smooth_keep(id: String, label: String) -> void:
	await _open(id)
	var waited: float = 0.0
	while (course.get("guide").get("loop_points") as PackedVector3Array).size() < 10 and waited < 30.0:
		await _wait(0.5)
		waited += 0.5
	await _settle()
	if not bool(course.call("curve_on")):
		ed.call("_curve_ensure")
		await _settle()
	# The line as saved, smoothed.
	var saved: Array = _anchor_snap()
	var ts0: Array = _turning()
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(0.8)
	await _shot(label + "_saved")
	ed.call("_line_smooth_all")
	await _settle()
	var saved_sm: Array = _anchor_snap()
	var ts1: Array = _turning()
	_dump_anchors(label + "_saved", saved, saved_sm)
	var moved0: float = 0.0
	for k: int in mini(saved.size(), saved_sm.size()):
		moved0 = maxf(moved0, (saved[k][0] as Vector3).distance_to(saved_sm[k][0]))
	_ok(saved.size() == saved_sm.size() and moved0 < 0.005, "%s saved smooth: points %d -> %d, moved %.3f m" % [label, saved.size(), saved_sm.size(), moved0])
	_log("%s saved line smoothed: turning %.0f -> %.0f deg, sharpest step %.1f -> %.1f deg" % [label, float(ts0[0]), float(ts1[0]), float(ts0[1]), float(ts1[1])])
	await _shot(label + "_saved_smoothed")
	await _check(label + " saved, smoothed")
	# Roughed up: every free point's handles turned a different way and stretched; gates keep their way through.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1219
	var anchors: Array = course.get("guide").get("curve_anchors")
	for a: Variant in anchors:
		var gate: bool = bool((a as Dictionary).get("cp", false))
		for which: String in ["in", "out"]:
			var h: Vector3 = (a as Dictionary)[which]
			var turned: Vector3 = h * rng.randf_range(0.5, 1.6)
			if not gate:
				turned = turned.rotated(Vector3.UP, deg_to_rad(rng.randf_range(-35.0, 35.0)))
			ed.call("_anchor_set", a, which, turned)
	ed.call("_after_edit", false)
	await _settle()
	var rough: Array = _anchor_snap()
	var t0: Array = _turning()
	mod.call("frame_zone", true)
	ov.call("set_view", 0.0, 90.0)
	await _wait(0.8)
	await _shot(label + "_rough")
	var fails_before: int = _fails
	await _check(label + " roughed up (before smoothing; failures here are the roughing's)")
	_log("%s roughed line: %d failures before smoothing" % [label, _fails - fails_before])
	_fails = fails_before
	ed.call("_line_smooth_all")
	await _settle()
	var smooth: Array = _anchor_snap()
	var t1: Array = _turning()
	_dump_anchors(label, rough, smooth)
	_ok(smooth.size() == rough.size(), "%s smooth: %d points became %d" % [label, rough.size(), smooth.size()])
	var moved: float = 0.0
	var bent: float = 0.0
	for k: int in mini(smooth.size(), rough.size()):
		moved = maxf(moved, (smooth[k][0] as Vector3).distance_to(rough[k][0]))
		bent = maxf(bent, rad_to_deg((-(smooth[k][1] as Vector3)).angle_to(smooth[k][2])))
	_ok(moved < 0.005, "%s smooth: a point moved %.3f m" % [label, moved])
	_ok(bent < 1.0, "%s smooth: handles out of line by %.1f deg" % [label, bent])
	_ok(float(t1[0]) < float(t0[0]), "%s smooth: line turns %.0f deg in all, was %.0f" % [label, float(t1[0]), float(t0[0])])
	_log("%s smooth: %d points kept (moved %.4f m), turning %.0f -> %.0f deg, sharpest step %.1f -> %.1f deg" % [label, smooth.size(), moved, float(t0[0]), float(t1[0]), float(t0[1]), float(t1[1])])
	await _shot(label + "_smoothed")
	await _check(label + " smoothed")
	# Pressing again: a little more, nothing breaks.
	ed.call("_line_smooth_all")
	await _settle()
	var again: Array = _anchor_snap()
	var drift: float = 0.0
	for k: int in mini(again.size(), smooth.size()):
		drift = maxf(drift, (again[k][1] as Vector3).distance_to(smooth[k][1]) + (again[k][2] as Vector3).distance_to(smooth[k][2]))
	var t2: Array = _turning()
	_ok(again.size() == smooth.size(), "%s smooth: a second press changed the points" % label)
	_log("%s second press: handles moved up to %.3f m, turning %.0f -> %.0f deg, sharpest %.1f deg" % [label, drift, float(t1[0]), float(t2[0]), float(t2[1])])
	await _check(label + " smoothed twice")
	ed.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(0.6)

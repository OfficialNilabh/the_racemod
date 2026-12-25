extends Node
# Racing-line QA in the real game (2026-12-21, QA round "race line is still severely bugged").
# Run through tools/qa_line_run.py (lock, user-file backup + byte check, timeout), which writes the config:
#   test/line_qa/<run>/config_<mode>.json  {run, mode, from, to, only, ...}; path passed in env ZR_QA_CFG.
# Modes:
#   built    - every track's automatic / drawn line as the menu preview and the editor show it (AI line held off),
#              plus 3 small-edit rebuilds per track (stability) -> <run>/tracks/<id>.json
#   ai       - the AI pilot's flown line (what races and the menu show once it has flown) -> <run>/ai/<id>.json
#   beginner - scripted beginner layouts built with the editor's own calls on NEW tracks (never saved), each
#              dumped, then nudged (5 cm / 3 deg / 1 m) and dumped again -> <run>/beginner/<name>[_edit].json
#   shots    - screenshots listed in <run>/shots.json (written by tools/qa_line_metrics.py) -> <run>/shots/*.jpg
# Every dump holds the line points, the run-up, gates (frames), flags, items, and what only the game knows: the
# map's ground under every point and every hit of the line (ray) or of a drone-sized ball on the line against the
# map and the track's pieces. tools/qa_line_metrics.py turns the dumps into summary.json + plots.
# Nothing is saved: prefs/tracks/drafts are restored by the driver; the editor is closed with Discard.

const ROOT: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"
const OWNER_DRAWN: Array = ["builtin_multigp_gq_2025_spring", "builtin_multigp_gq_2025_summer"]

var cfg: Dictionary = {}
var OUT: String = ""
var mod: Node
var course: Node3D
var catalog: RefCounted
var tracks: RefCounted
var gs: Node
var overview: Control
var _log_lines: PackedStringArray = PackedStringArray()
var _t0: int = 0
var _ray: PhysicsRayQueryParameters3D
var _ball: PhysicsShapeQueryParameters3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	var path: String = OS.get_environment("ZR_QA_CFG")
	if path == "":
		path = ROOT + "config.json"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	cfg = parsed if parsed is Dictionary else {}
	OUT = ROOT + str(cfg.get("run", "run")) + "/"
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _log(text: String) -> void:
	_log_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	print("[line_qa] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_%s.txt" % str(cfg.get("mode", "built")), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_log_lines))
		f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


static func _v(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


func _elapsed() -> float:
	return float(Time.get_ticks_msec() - _t0) / 1000.0


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(0.5)
	gs = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	mod = boot.get_node_or_null("Mod") if boot != null else null
	if mod == null or gs == null:
		_log("FAIL mod not loaded")
		_finish({"error": "mod not loaded"})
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
		_finish({"error": "not attached"})
		return
	await _wait(1.5)
	tracks = mod.get("tracks")
	course = mod.get("course")
	catalog = mod.get("catalog")
	overview = mod.get("overview")
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	(tracks.get("prefs") as Dictionary)["mirror"] = bool(cfg.get("mirror", false))
	(tracks.get("prefs") as Dictionary)["line"] = true
	var ai: Node = mod.get("ai")
	if ai != null:
		ai.call("cancel")
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collide_with_areas = false
	_ray.collision_mask = 0xFFFFFFFF
	_ball = PhysicsShapeQueryParameters3D.new()
	_ball.collide_with_areas = false
	_ball.collision_mask = 0xFFFFFFFF
	var mode: String = str(cfg.get("mode", "built"))
	_log("boot %.1f s, mode %s" % [_elapsed(), mode])
	var res: Dictionary = {}
	if mode == "built" or mode == "ai":
		res = await _all_tracks(mode)
	elif mode == "beginner":
		res = await _beginner()
	elif mode == "shots":
		res = await _shots()
	elif mode == "follow":
		res = await _follow_all()
	_finish(res)


func _finish(res: Dictionary) -> void:
	res["seconds"] = _elapsed()
	res["mode"] = str(cfg.get("mode", ""))
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % str(cfg.get("mode", "built")), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(res, "\t"))
		f.close()
	_log("DONE %s" % JSON.stringify(res))
	get_tree().quit()


# ---------------------------------------------------------------------------------------------------- all tracks

func _all_tracks(mode: String) -> Dictionary:
	var sub: String = "tracks/" if mode == "built" else "ai/"
	DirAccess.make_dir_recursive_absolute(OUT + sub)
	var only: String = str(cfg.get("only", ""))
	var from: int = int(cfg.get("from", 0))
	var to: int = int(cfg.get("to", 100000))
	var budget: float = float(cfg.get("budget_s", 520.0))
	var ai: Node = mod.get("ai")
	var all: Array = tracks.call("all_tracks")
	var n: int = 0
	var how_counts: Dictionary = {}
	var stopped_at: int = -1
	for idx: int in all.size():
		var t: Dictionary = all[idx]
		var id: String = str(t.get("id"))
		if idx < from or idx >= to or (only != "" and not id.contains(only)):
			continue
		if _elapsed() > budget:
			stopped_at = idx
			_log("budget reached at index %d" % idx)
			break
		mod.call("select_track", id)
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().process_frame
		var how: String = "built"
		if mode == "ai":
			how = _ai_line(ai)
		how_counts[how.left(40)] = int(how_counts.get(how.left(40), 0)) + 1
		var d: Dictionary = _dump(id, how)
		d["index"] = idx
		d["selftest"] = _selftest()
		if mode == "built" and not bool(course.call("curve_on")):
			d["stability"] = _stability(id)
		elif mode == "built":
			d["stability"] = _stability(id)
		var f: FileAccess = FileAccess.open(OUT + sub + id + ".json", FileAccess.WRITE)
		f.store_string(JSON.stringify(d))
		f.close()
		n += 1
		if n % 10 == 0:
			_log("%d tracks (%s)" % [n, id])
		if mode == "ai":
	return {"tracks": n, "lines": how_counts, "stopped_at": stopped_at, "total": all.size()}


# The AI pilot's flight on the shown track, kept as the line the way races show it (copy of probe_raceaudit's).
func _ai_line(ai: Node) -> String:
	if bool(course.call("curve_on")):
		return "drawn"
	ai.call("cancel")
	if str(ai.call("_begin", false)) != "":
		return "built (no flight)"
	var p: RefCounted = ai.get("_pilot")
	p.work(1e9)
	var r: Dictionary = p.result
	ai.call("_done", r)
	(tracks.get("prefs") as Dictionary)["ai_line"] = true
	ai.set("_state", "")
	ai.call("_keep_line")
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	ai.set("_state", "")
	if bool(course.guide.get("flown")):
		return "ai"
	var why: Array = (r["fails"] as Array).map(func(fl: Dictionary) -> String: return str(fl["why"]))
	if why.has("crash"):
		return "built (AI crash: %s)" % str(ai.get("hit_what"))
	return "built (AI %s)" % ("not clean: " + str(why) if not bool(r["clean"]) else "line refused: " + str(ai.get("last_fault")))


# ---------------------------------------------------------------------------------------------------- one dump

func _dump(id: String, how: String) -> Dictionary:
	var shown: Dictionary = course.get("track")
	var guide: Node3D = course.get("guide")
	var hint: float = float(course.call("scale_hint"))
	var spawn: Transform3D = course.call("spawn_transform")
	var d: Dictionary = {"id": id, "name": shown.get("name"), "zone": shown.get("zone"), "series": shown.get("series", ""),
		"class": tracks.call("class_of", shown), "hint": hint, "curve": bool(course.call("curve_on")), "line_from": how,
		"owner_drawn": OWNER_DRAWN.has(id), "user": id.begins_with("user_"),
		"spawn": _a(spawn.origin), "spawn_dir": _a(-spawn.basis.z),
		"floor": float(course.call("ground_at", spawn.origin, spawn.origin.y + 0.5)),
		"zone_ground": float(tracks.call("zone_ground", str(shown.get("zone")))),
		"drone_radius": clampf(0.045 * hint, 0.045, 0.14), "has_shape": (shown.get("line_shape", []) is Array and not (shown.get("line_shape", []) as Array).is_empty())}
	var zb: Variant = (tracks.call("zone", str(shown.get("zone"))) as Dictionary).get("bounds")
	d["zone_bounds"] = zb
	var roof: float = tracks.call("zone_ceiling", str(shown.get("zone")))
	d["ceiling"] = roof if is_finite(roof) else null
	var loop: PackedVector3Array = guide.get("loop_points")
	var run: PackedVector3Array = guide.get("run_points")
	d["lap"] = Array(loop).map(func(p: Vector3) -> Array: return _a(p))
	d["run"] = Array(run).map(func(p: Vector3) -> Array: return _a(p))
	d["gate_s"] = Array(guide.get("gate_s"))
	d["node_s"] = Array(guide.get("node_s"))
	d["lap_length"] = float(guide.get("lap_length"))
	d["warnings"] = (guide.get("warnings") as Array).duplicate()
	d["flown"] = bool(guide.get("flown"))
	# Route nodes as the line sees them.
	var nodes: Array = []
	for nd: Dictionary in course.call("path_nodes"):
		var o: Dictionary = {"type": str(nd.get("type")), "slot": int(nd.get("slot", -1)), "pos": _a(nd["pos"])}
		if nd.has("dir"):
			o["dir"] = _a(nd["dir"])
		if nd.has("size"):
			o["size"] = [(nd["size"] as Vector2).x, (nd["size"] as Vector2).y]
		if nd.has("xf"):
			var xf: Transform3D = nd["xf"]
			o["xf"] = {"o": _a(xf.origin), "x": _a(xf.basis.x), "y": _a(xf.basis.y), "z": _a(xf.basis.z)}
			o["shape"] = int(nd.get("shape", 1))
		for key: String in ["side", "orbit", "arc", "either", "split_s", "loop_over", "item", "top", "mounted", "kind", "flag"]:
			if nd.has(key):
				o[key] = nd[key]
		if nd.has("cloth"):
			o["cloth"] = _a(nd["cloth"])
		nodes.append(o)
	d["nodes"] = nodes
	# Every piece: footprint for plots, kind for checks.
	var items: Array = []
	var its: Array = shown.get("items", [])
	for i: int in its.size():
		var it: Dictionary = its[i]
		var gid: String = str(it.get("gate"))
		var xf2: Transform3D = course.call("item_transform", it)
		var box: AABB = catalog.call("aabb", gid)
		items.append({"i": i, "gate": gid, "kind": catalog.call("kind", gid), "o": _a(xf2.origin), "x": _a(xf2.basis.x), "y": _a(xf2.basis.y), "z": _a(xf2.basis.z),
			"box": [box.position.x, box.position.y, box.position.z, box.end.x, box.end.y, box.end.z], "on": int(it.get("on", -1))})
	d["items"] = items
	d["route"] = (shown.get("route", []) as Array).duplicate(true)
	var frames: Array = []
	for fr: Dictionary in course.call("structure_frames"):
		if fr.has("pole"):
			frames.append({"pole": _a(fr["pole"]), "top": fr["top"], "bottom": fr.get("bottom", -1e9), "centre": _a(fr.get("centre", fr["pole"])), "radius": fr.get("radius", 0.0)})
	d["poles"] = frames
	d["run_up_marks"] = (course.call("run_up_nodes") as Array).map(func(m: Dictionary) -> Dictionary: return {"pos": _a(m["pos"]), "side": m["side"]})
	_physics(d, loop, run, hint)
	return d


# Ground under every point, every segment of the line against everything solid (ray), and a drone-sized ball at
# every point against the track's pieces and the map.
func _physics(d: Dictionary, loop: PackedVector3Array, run: PackedVector3Array, hint: float) -> void:
	var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
	var rad: float = clampf(0.045 * hint, 0.045, 0.14)
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = rad
	_ball.shape = sphere
	var item_rids: Dictionary = {}
	var rids: Array = course.call("item_bodies")
	for k: int in rids.size():
		item_rids[rids[k]] = true
	for part: Array in [["lap", loop], ["run", run]]:
		var pts: PackedVector3Array = part[1]
		var ground: Array = []
		var ground_top: Array = []
		var ray_hits: Array = []
		var ball_hits: Array = []
		for i: int in pts.size():
			var p: Vector3 = pts[i]
			ground.append(snappedf(float(course.call("ground_at", p, p.y + 0.6)), 0.001))
			ground_top.append(snappedf(float(course.call("ground_at", p)), 0.001))
			if i > 0:
				var a: Vector3 = pts[i - 1]
				if a.distance_to(p) > 1e-4:
					_ray.from = a
					_ray.to = p
					_ray.exclude = []
					var h: Dictionary = space.intersect_ray(_ray)
					if not h.is_empty():
						ray_hits.append({"i": i, "at": _a(h["position"]), "what": _name(h.get("collider")), "item": _item_of(h.get("collider"))})
						# Through a thin piece: look for more on the same segment beyond it.
					_ray.from = p
					_ray.to = a
					var h2: Dictionary = space.intersect_ray(_ray)
					if not h2.is_empty() and (h.is_empty() or (h2["position"] as Vector3).distance_to(h["position"]) > 0.02):
						ray_hits.append({"i": i, "at": _a(h2["position"]), "what": _name(h2.get("collider")), "item": _item_of(h2.get("collider")), "back": true})
			_ball.transform = Transform3D(Basis(), p)
			var hs: Array = space.intersect_shape(_ball, 6)
			for hh: Dictionary in hs:
				ball_hits.append({"i": i, "what": _name(hh.get("collider")), "item": _item_of(hh.get("collider"))})
		d[part[0] + "_ground"] = ground
		d[part[0] + "_ground_top"] = ground_top
		d[part[0] + "_ray"] = ray_hits
		d[part[0] + "_ball"] = ball_hits


# The checks see the pieces: a ray across the first timed gate's side post and a ball on it must hit that piece.
func _selftest() -> Dictionary:
	for nd: Dictionary in course.call("path_nodes"):
		if str(nd.get("type")) != "cp" or not nd.has("xf"):
			continue
		var xf: Transform3D = nd["xf"]
		var half: Vector2 = (nd["size"] as Vector2) * 0.5
		var post: Vector3 = xf.origin + xf.basis.x * (half.x + 0.06)
		var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
		_ray.from = post - xf.basis.z * 1.0
		_ray.to = post + xf.basis.z * 1.0
		var h: Dictionary = space.intersect_ray(_ray)
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = 0.1
		_ball.shape = sphere
		_ball.transform = Transform3D(Basis(), post)
		var hs: Array = space.intersect_shape(_ball, 4)
		_ball.transform = Transform3D(Basis(), xf.origin)
		var centre: Array = space.intersect_shape(_ball, 4)
		return {"item": int(nd.get("item", -1)), "ray_post": _name(h.get("collider")) if not h.is_empty() else "", "ball_post": hs.size(), "ball_centre": centre.size()}
	return {}


func _name(o: Variant) -> String:
	if o is Node:
		var p: String = str((o as Node).get_path())
		return p.replace("/root/IngameMain/Map/", "")
	return str(o)


func _item_of(o: Variant) -> int:
	if not (o is Node):
		return -1
	var p: String = str((o as Node).get_path())
	var at: int = p.find("/Items/Item")
	if at < 0:
		return -1
	var rest: String = p.substr(at + 11)
	var slash: int = rest.find("/")
	return int(rest.substr(0, slash if slash >= 0 else rest.length()))


# ---------------------------------------------------------------------------------------------------- stability

# The same line built twice, and after three tiny edits (one gate 5 cm sideways, one gate turned 2 degrees, one
# flag 5 cm): how far the line moves (max over the lap of the distance to the other line), vs the edit size.
func _stability(id: String) -> Dictionary:
	var out: Dictionary = {}
	var base: Dictionary = (course.get("track") as Dictionary).duplicate(true)
	var a: PackedVector3Array = _measure(base)
	var b: PackedVector3Array = _measure(base)
	out["rebuild_same"] = a == b
	out["rebuild_dev"] = snappedf(_dev(a, b), 0.001)
	var route: Array = base.get("route", [])
	var items: Array = base.get("items", [])
	var gate_items: Array = []
	var flag_items: Array = []
	for e: Variant in route:
		if not (e is Dictionary):
			continue
		var k: int = int((e as Dictionary).get("item", -1))
		if k < 0 or k >= items.size() or int((items[k] as Dictionary).get("on", -1)) >= 0:
			continue
		if (e as Dictionary).has("mark"):
			if not flag_items.has(k):
				flag_items.append(k)
		elif not gate_items.has(k):
			gate_items.append(k)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(id)
	var edits: Array = []
	if not gate_items.is_empty():
		edits.append(["gate_move_5cm", gate_items[rng.randi() % gate_items.size()], 0.05, 0.0])
		edits.append(["gate_turn_2deg", gate_items[rng.randi() % gate_items.size()], 0.0, 2.0])
	if not flag_items.is_empty():
		edits.append(["flag_move_5cm", flag_items[rng.randi() % flag_items.size()], 0.05, 0.0])
	var rows: Array = []
	for ed: Array in edits:
		var t2: Dictionary = base.duplicate(true)
		var its2: Array = t2["items"]
		var k2: int = int(ed[1])
		var it: Dictionary = its2[k2]
		var yaw: float = float(it.get("yaw", 0.0))
		var p: Array = (it.get("pos") as Array).duplicate()
		var side: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(yaw))
		p[0] = float(p[0]) + side.x * float(ed[2])
		p[2] = float(p[2]) + side.z * float(ed[2])
		it["pos"] = p
		it["yaw"] = yaw + float(ed[3])
		# Pieces standing on it move with it.
		for j: int in its2.size():
			if int((its2[j] as Dictionary).get("on", -1)) == k2:
				var pj: Array = ((its2[j] as Dictionary).get("pos") as Array).duplicate()
				pj[0] = float(pj[0]) + side.x * float(ed[2])
				pj[2] = float(pj[2]) + side.z * float(ed[2])
				(its2[j] as Dictionary)["pos"] = pj
		var c: PackedVector3Array = _measure(t2)
		var dv: float = _dev(a, c)
		rows.append({"edit": ed[0], "item": k2, "dev": snappedf(dv, 0.001), "len_a": _length(a), "len_b": _length(c), "pts": Array(c).map(func(q: Vector3) -> Array: return _a(q)) if dv > 1.0 else []})
	out["edits"] = rows
	# Put the shown track back (the measurements swapped course.track).
	course.set("track", base)
	return out


func _length(p: PackedVector3Array) -> float:
	var s: float = 0.0
	for i: int in range(1, p.size()):
		s += p[i].distance_to(p[i - 1])
	return snappedf(s, 0.01)


# The line course.refresh_route would build for track t, without drawing it.
func _measure(t: Dictionary) -> PackedVector3Array:
	var keep: Dictionary = course.get("track")
	course.set("track", t)
	var spawn: Transform3D = course.call("spawn_transform")
	var hint: float = float(course.call("scale_hint"))
	var ceiling: float = tracks.call("zone_ceiling", str(t.get("zone")))
	var g: Node3D = (course.get("guide") as Node3D).get_script().new()
	g.set("measure_only", true)
	g.call("build", spawn.origin, -spawn.basis.z, course.call("path_nodes"), hint, course.call("ground_at", spawn.origin, spawn.origin.y + 0.5), ceiling,
		course.call("structure_tops"), course.call("structure_frames"), course.call("run_up_nodes"))
	var pts: PackedVector3Array = g.get("loop_points")
	g.free()
	course.set("track", keep)
	return pts


# Largest distance from a point of one line to the other line (both ways).
static func _dev(a: PackedVector3Array, b: PackedVector3Array) -> float:
	if a.is_empty() or b.is_empty():
		return INF if a.size() != b.size() else 0.0
	var worst: float = 0.0
	for pair: Array in [[a, b], [b, a]]:
		var p: PackedVector3Array = pair[0]
		var q: PackedVector3Array = pair[1]
		var step: int = maxi(p.size() / 400, 1)
		for i: int in range(0, p.size(), step):
			var best: float = INF
			for j: int in range(1, q.size()):
				var seg: Vector3 = q[j] - q[j - 1]
				var l2: float = seg.length_squared()
				var t: float = 0.0 if l2 < 1e-12 else clampf((p[i] - q[j - 1]).dot(seg) / l2, 0.0, 1.0)
				best = minf(best, p[i].distance_squared_to(q[j - 1] + seg * t))
			worst = maxf(worst, sqrt(best))
	return worst


# ---------------------------------------------------------------------------------------------------- beginner layouts

var ed: Control


# Layouts as a beginner makes them: pieces dropped round the place, then the race order dragged dot to dot in the
# line tool (editor._connect, which sets each pass's way from the drag), the auto planner left to run as in the
# editor. Positions are relative to the zone's centre (x east, z south), yaw in degrees (0 = flown north, -z).
func _layouts() -> Array:
	var L: Array = []
	# 1. Four gates round a rectangle, all flown the same way round.
	L.append({"name": "b01_box4", "zone": "large", "items": [["ZPG", -10, 8, 0], ["ZPG", -10, -8, 90], ["ZPG", 10, -8, 180], ["ZPG", 10, 8, -90]],
		"order": [[0, "g"], [1, "g"], [2, "g"], [3, "g"]]})
	# 2. Out through a gate, round a flag 15 m on, back through the same gate the other way (drag back onto it).
	L.append({"name": "b02_gate_flag_back", "zone": "large", "items": [["ZPG", 0, 5, 0], ["ZPX", 0, -12, 0]],
		"order": [[0, "g"], [1, "m"], [0, "g+"]]})
	# 3. Slalom: start gate, four flags in a row, a gate at the far end facing back, home.
	L.append({"name": "b03_slalom", "zone": "large", "items": [["ZPG", 0, 14, 0], ["ZPX", -1.5, 4, 0], ["ZPX", 1.5, -2, 0], ["ZPX", -1.5, -8, 0], ["ZPX", 1.5, -14, 0], ["ZPG", 6, -20, 90]],
		"order": [[0, "g"], [1, "m"], [2, "m"], [3, "m"], [4, "m"], [5, "g"]]})
	# 4. Gates dropped at odd angles all over (no care for the flow), connected in the order placed.
	L.append({"name": "b04_random6", "zone": "large", "items": [["ZPG", -15, 10, 35], ["ZPG", -4, -6, 130], ["ZPG", 9, 12, -60], ["ZPG", 18, -10, 10], ["ZPG", 2, -18, 200], ["ZPG", -14, -14, 75]],
		"order": [[0, "g"], [1, "g"], [2, "g"], [3, "g"], [4, "g"], [5, "g"]]})
	# 5. Two gates close together at 90 degrees, and two far ones.
	L.append({"name": "b05_tight_corner", "zone": "large", "items": [["ZPG", 0, 0, 0], ["ZPG", 4, -4, 90], ["ZPG", 20, 6, 180], ["ZPG", -8, 14, -90]],
		"order": [[0, "g"], [1, "g"], [2, "g"], [3, "g"]]})
	# 6. Two gates facing each other 10 m apart (a drag-race out and back), flags at both ends.
	L.append({"name": "b06_out_back", "zone": "large", "items": [["ZPG", 0, 5, 0], ["ZPG", 0, -5, 180], ["ZPX", 0, -16, 0], ["ZPX", 0, 16, 0]],
		"order": [[0, "g"], [1, "g"], [2, "m"], [1, "g+"], [0, "g+"], [3, "m"]]})
	# 7. Double stack (gate on a module) flown low then high, then a gate further on.
	L.append({"name": "b07_stack", "zone": "large", "items": [["ZPS2", 0, 0, 0], ["ZPG", 12, -14, 90], ["ZPX", -10, -12, 0]],
		"order": [[0, "g"], [1, "g"], [2, "g"], [3, "m"]]})
	# 8. Three gates in a straight line, then a long way back past a flag.
	L.append({"name": "b08_line3", "zone": "large", "items": [["ZPG", 0, 15, 0], ["ZPG", 0, 5, 0], ["ZPG", 0, -5, 0], ["ZPX", 8, -14, 0]],
		"order": [[0, "g"], [1, "g"], [2, "g"], [3, "m"]]})
	# 9. Courts: micro gates and flags.
	L.append({"name": "b09_courts", "zone": "medium", "items": [["ZPB", -4, 6, 0], ["ZPB", -4, -6, 0], ["ZPN", 3, -10, 0], ["ZPB", 4, 0, 180], ["ZPN", 0, 12, 0]],
		"order": [[0, "g"], [1, "g"], [2, "m"], [3, "g"], [4, "m"]]})
	# 10. Whoop room: four whoop gates round the room, one flag.
	L.append({"name": "b10_whoop", "zone": "small", "items": [["ZPW", -1.5, 1.2, 0], ["ZPW", -1.2, -1.6, 90], ["ZPN", 1.6, -1.8, 0], ["ZPW", 1.6, 0.2, 180], ["ZPW", 0.0, 2.0, -90]],
		"order": [[0, "g"], [1, "g"], [2, "m"], [3, "g"], [4, "g"]]})
	# 11. Gate, flag right behind it (2.5 m), next gate off to the side.
	L.append({"name": "b11_flag_close", "zone": "large", "items": [["ZPG", 0, 0, 0], ["ZPX", 0.5, -2.5, 0], ["ZPG", 10, 8, 180], ["ZPX", -6, 10, 0]],
		"order": [[0, "g"], [1, "m"], [2, "g"], [3, "m"]]})
	# 12. Hurdle and a raised dive-style course: hurdle, gate, flag.
	L.append({"name": "b12_hurdle", "zone": "large", "items": [["ZPH", 0, 8, 0], ["ZPG", 0, -8, 0], ["ZPX", -10, -14, 0], ["ZPG", -12, 6, 180]],
		"order": [[0, "g"], [1, "g"], [2, "m"], [3, "g"]]})
	return L


func _beginner() -> Dictionary:
	DirAccess.make_dir_recursive_absolute(OUT + "beginner/")
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	gs.call("set_paused", true)
	await _wait(0.8)
	pause.call("open_page", "Racing")
	await _wait(0.8)
	var only: String = str(cfg.get("only", ""))
	var done: Array = []
	for lay: Dictionary in _layouts():
		if only != "" and not str(lay["name"]).contains(only):
			continue
		var r: Dictionary = await _one_layout(lay)
		done.append({"name": lay["name"], "ok": r.get("ok", false), "why": r.get("why", "")})
	if ed != null and is_instance_valid(ed) and ed.visible:
		ed.set("dirty", false)
		mod.call("close_editor", "", false)
	return {"layouts": done}


func _gate_id(want: String, zone: String) -> String:
	# The pink set's pieces: ZPG may not exist (pink set reuses C02): fall back to C02 / C02S stack.
	var ids: Dictionary = {"ZPG": ["ZPG", "C02"], "ZPS2": ["C02S"], "ZPX": ["ZPX"], "ZPB": ["ZPB"], "ZPN": ["ZPN"], "ZPW": ["ZPW"], "ZPH": ["ZPH", "C09"]}
	for gid: String in ids.get(want, [want]):
		if bool(catalog.call("has", gid)):
			return gid
	return ""


func _one_layout(lay: Dictionary) -> Dictionary:
	var zone: String = str(lay["zone"])
	mod.call("select_zone", zone)
	await _frames(2)
	mod.call("open_editor", true, "", zone)
	await _frames(3)
	ed = mod.get("editor")
	if ed == null or not ed.visible:
		_log("%s: editor did not open" % lay["name"])
		return {"ok": false, "why": "editor"}
	ed.set("_autosave_wait", 1.0e9)
	var c: Vector3 = tracks.call("zone_center", zone)
	var items: Array = (ed.get("track") as Dictionary)["items"]
	# Pieces dropped (placed straight into the track, as _drop leaves them: on the ground, given yaw).
	var made: Array = []
	for spec: Array in lay["items"]:
		var gid: String = _gate_id(str(spec[0]), zone)
		if gid == "":
			_log("%s: no piece for %s" % [lay["name"], spec[0]])
			return {"ok": false, "why": "piece " + str(spec[0])}
		var at: Vector3 = Vector3(c.x + float(spec[1]), 0.0, c.z + float(spec[2]))
		at.y = float(course.call("ground_at", at))
		if str(spec[0]) == "ZPS2":
			# Module + gate on top.
			items.append({"gate": "C02S", "pos": _a(at), "yaw": float(spec[3]), "on": -1})
			var top: float = 2.471
			items.append({"gate": "C02", "pos": _a(at + Vector3.UP * top), "yaw": float(spec[3]), "on": items.size() - 1})
			made.append(items.size() - 2)
			made.append(items.size() - 1)
		else:
			items.append({"gate": gid, "pos": _a(at), "yaw": float(spec[3]), "on": -1})
			made.append(items.size() - 1)
	ed.call("_after_edit", true)
	await _frames(2)
	# The race order: drag from each dot onto the next one (first from the pad).
	var prev: Dictionary = {}
	for k: int in (lay["order"] as Array).size():
		var o: Array = lay["order"][k]
		var item: int = made[int(o[0])]
		var kind: String = str(o[1])
		var from_pos: Variant = (prev["centre"] as Vector3) if not prev.is_empty() else null
		var dot: Dictionary = _find_dot(item, kind.begins_with("m"), from_pos)
		if dot.is_empty():
			_log("%s: no dot for item %d (%s)" % [lay["name"], item, kind])
			return {"ok": false, "why": "dot"}
		if prev.is_empty():
			# The first pass: from the start pad.
			var pad: Dictionary = {}
			for dd: Dictionary in ed.call("_connect_dots"):
				if bool(dd.get("pad", false)):
					pad = dd
			ed.call("_connect", pad, dot, false)
		else:
			ed.call("_connect", prev, dot, kind.ends_with("+"))
		ed.set("_autosave_wait", 1.0e9)
		await _frames(1)
		prev = dot
	# Close the lap: last onto the first (already next = nothing changes).
	await _settle_plan()
	var name: String = str(lay["name"])
	var d: Dictionary = _dump("beginner_" + name, "built")
	d["layout"] = lay
	d["track"] = (ed.get("track") as Dictionary).duplicate(true)
	d["route_after_plan"] = ((ed.get("track") as Dictionary).get("route", []) as Array).duplicate(true)
	d["items_yaw_after_plan"] = ((ed.get("track") as Dictionary)["items"] as Array).map(func(it: Dictionary) -> float: return float(it.get("yaw", 0.0)))
	var base_pts: PackedVector3Array = (course.get("guide") as Node3D).get("loop_points")
	# Small edits, as a beginner nudges pieces: each from the layout as planned, the planner run again after it.
	var edits: Array = []
	var gi: int = made[0]
	for spec2: Array in [["move_5cm", 0.05, 0.0], ["turn_3deg", 0.0, 3.0], ["move_1m", 1.0, 0.0]]:
		var snap: Dictionary = (ed.get("track") as Dictionary).duplicate(true)
		var pick: int = made[mini(1, made.size() - 1)]
		var it: Dictionary = (ed.get("track") as Dictionary)["items"][pick]
		if str(catalog.call("kind", str(it.get("gate")))) == "flag" or int(it.get("on", -1)) >= 0:
			pick = gi
			it = (ed.get("track") as Dictionary)["items"][pick]
		var yaw: float = float(it.get("yaw", 0.0))
		var p: Vector3 = _v(it.get("pos"))
		var side: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(yaw))
		if float(spec2[1]) != 0.0:
			ed.call("_set_place", pick, Vector2(p.x + side.x * float(spec2[1]), p.z + side.z * float(spec2[1])))
		if float(spec2[2]) != 0.0:
			ed.set("selected", pick)
			ed.set("_multi", [])
			ed.call("rotate_selected", float(spec2[2]))
		ed.set("_autosave_wait", 1.0e9)
		await _settle_plan()
		var pts: PackedVector3Array = (course.get("guide") as Node3D).get("loop_points")
		var dv: float = _dev(base_pts, pts)
		var de: Dictionary = _dump("beginner_%s_%s" % [name, spec2[0]], "built")
		de["edit"] = {"what": spec2[0], "item": pick, "dev": dv}
		de["route_after_plan"] = ((ed.get("track") as Dictionary).get("route", []) as Array).duplicate(true)
		de["track"] = (ed.get("track") as Dictionary).duplicate(true)
		_save(OUT + "beginner/%s_%s.json" % [name, spec2[0]], de)
		edits.append({"what": spec2[0], "item": pick, "dev": snappedf(dv, 0.001), "route_changed": JSON.stringify(de["route_after_plan"]) != JSON.stringify(d["route_after_plan"])})
		# Back to the planned layout.
		ed.call("open", snap)
		ed.set("_autosave_wait", 1.0e9)
		await _frames(2)
	d["edits"] = edits
	_save(OUT + "beginner/%s.json" % name, d)
	_log("%s: %d items, route %s, edits %s" % [name, (ed.get("track")["items"] as Array).size(), JSON.stringify(d["route_after_plan"]).left(300), JSON.stringify(edits)])
	ed.set("dirty", false)
	mod.call("close_editor", "", false)
	await _frames(3)
	return {"ok": true}


func _save(path: String, d: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()


func _find_dot(item: int, mark: bool, from_pos: Variant) -> Dictionary:
	var best: Dictionary = {}
	for dd: Dictionary in ed.call("_connect_dots", from_pos):
		if int(dd.get("item", -9)) != item or bool(dd.get("pad", false)):
			continue
		if mark != bool(dd.get("mark", false)):
			continue
		if best.is_empty():
			best = dd
	return best


# Lets the editor's auto planner run (as it does 0.8 s after an edit) and finish.
func _settle_plan() -> void:
	ed.set("_plan_wait", 0.01)
	var t: float = 0.0
	await _frames(3)
	while t < 25.0:
		await _wait(0.1)
		t += 0.1
		ed.set("_autosave_wait", 1.0e9)
		if float(ed.get("_plan_wait")) <= 0.0 and ed.get("_plan") == null:
			break
	await _frames(3)


# ---------------------------------------------------------------------------------------------------- screenshots

# shots.json: [{"name", "id" (track id or beginner layout file), "src": built|ai|beginner, "views": [{"pos", "look", "fov"}],
# "marks": [[x,y,z], ...]}]. Each view -> shots/<name>_<k>.jpg with the whole-lap preview line, UI hidden.
func _shots() -> Dictionary:
	DirAccess.make_dir_recursive_absolute(OUT + "shots/")
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT + "shots.json"))
	if not (list is Array):
		return {"error": "no shots.json"}
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	gs.call("set_paused", true)
	await _wait(0.8)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	var ai: Node = mod.get("ai")
	var n: int = 0
	var markers: Node3D = Node3D.new()
	course.add_child(markers)
	for s: Dictionary in list:
		if _elapsed() > float(cfg.get("budget_s", 520.0)):
			break
		var src: String = str(s.get("src", "built"))
		var id: String = str(s.get("id"))
		if src == "beginner":
			var bd: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT + "beginner/" + id + ".json"))
			if not (bd is Dictionary):
				continue
			# The layout as the editor had it (shown as a track, never saved).
			mod.call("select_zone", str((bd as Dictionary)["zone"]))
			await _frames(2)
			course.call("show_track", ((bd as Dictionary)["track"] as Dictionary).duplicate(true))
		else:
			mod.call("select_track", id)
			if src == "ai":
				_ai_line(ai)
		await _frames(3)
		for ch: Node in markers.get_children():
			markers.remove_child(ch)
			ch.queue_free()
		var hint: float = float(course.call("scale_hint"))
		for m: Variant in s.get("marks", []):
			var mi: MeshInstance3D = MeshInstance3D.new()
			var sm: SphereMesh = SphereMesh.new()
			sm.radius = clampf(hint * 0.06, 0.03, 0.2)
			sm.height = sm.radius * 2.0
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.albedo_color = Color(1, 0.1, 0.1)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.no_depth_test = true
			sm.material = mat
			mi.mesh = sm
			markers.add_child(mi)
			mi.global_position = _v(m)
		# The menu stays open (the level view and its camera only exist while it is): its small panels stay in the
		# picture's top right / bottom right corners.
		var views: Array = s.get("views", [])
		for k: int in views.size():
			var vw: Dictionary = views[k]
			overview.call("fly_to", _v(vw["pos"]), _v(vw["look"]), float(vw.get("fov", 50.0)), true)
			await _frames(4)
			await RenderingServer.frame_post_draw
			var img: Image = get_tree().root.get_texture().get_image()
			if img.get_width() > 1600:
				img.resize(1600, int(1600.0 * float(img.get_height()) / float(img.get_width())), Image.INTERPOLATE_LANCZOS)
			img.save_jpg(OUT + "shots/%s_%d.jpg" % [str(s.get("name")), k], 0.88)
			n += 1
	markers.queue_free()
	return {"shots": n}


# ---------------------------------------------------------------------------------------------------- race highlight (r2)

# QA round 2: the race view's lit window (guide.set_progress) driven the way main.gd drives it, by a simulated drone
# flying the shown line: "on" = on the line, "cut" = a pilot cutting the corners (the line averaged over +-0.75 L).
# Each frame: next gate from where the drone is, set_progress(next, true, drone), then guide._follow_s against the
# drone's true distance along the lap. Writes <run>/follow/<id>.json: per path the error trace (sampled) + worst.
func _follow_all() -> Dictionary:
	DirAccess.make_dir_recursive_absolute(OUT + "follow/")
	var all: Array = tracks.call("all_tracks")
	var only: String = str(cfg.get("only", ""))
	var n: int = 0
	for idx: int in all.size():
		var id: String = str((all[idx] as Dictionary).get("id"))
		if only != "" and not id.contains(only):
			continue
		if _elapsed() > float(cfg.get("budget_s", 520.0)):
			break
		mod.call("select_track", id)
		await get_tree().physics_frame
		await get_tree().process_frame
		var guide: Node3D = course.get("guide")
		var r: Dictionary = _follow_one(guide)
		r["id"] = id
		# The map fence guard's lift: the shown line against the same line built without the map (measure_only).
		var shown_pts: PackedVector3Array = guide.get("loop_points")
		var bare: PackedVector3Array = _measure((course.get("track") as Dictionary).duplicate(true))
		r["bare_n"] = bare.size()
		r["shown_n"] = shown_pts.size()
		if bare.size() == shown_pts.size():
			var dy: Array = []
			var dxz: float = 0.0
			for i: int in bare.size():
				dy.append(snappedf(shown_pts[i].y - bare[i].y, 0.001))
				dxz = maxf(dxz, Vector2(shown_pts[i].x - bare[i].x, shown_pts[i].z - bare[i].z).length())
			r["lift"] = dy
			r["lift_dxz"] = dxz
			# What the bare line runs into where it was lifted (the map piece the guard went over).
			var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
			var what: Array = []
			for i2: int in range(1, bare.size()):
				if absf(float(dy[i2])) < 0.01 or bare[i2].distance_to(bare[i2 - 1]) < 1e-4:
					continue
				for pair: Array in [[bare[i2 - 1], bare[i2]], [bare[i2], bare[i2 - 1]]]:
					_ray.from = pair[0]
					_ray.to = pair[1]
					_ray.exclude = course.call("item_bodies")
					var h: Dictionary = space.intersect_ray(_ray)
					if not h.is_empty():
						what.append({"i": i2, "what": _name(h.get("collider")), "at": _a(h["position"])})
						break
			_ray.exclude = []
			r["lift_hits"] = what
		r["warnings"] = (guide.get("warnings") as Array).duplicate()
		r["hint"] = float(course.call("scale_hint"))
		_save(OUT + "follow/" + id + ".json", r)
		n += 1
	return {"tracks": n}


func _follow_one(guide: Node3D) -> Dictionary:
	var pts: PackedVector3Array = guide.get("loop_points")
	var ls: PackedFloat32Array = guide.get("loop_s")
	var gs_: PackedFloat32Array = guide.get("gate_s")
	var lap: float = float(guide.get("lap_length"))
	var hint: float = float(course.call("scale_hint"))
	var out: Dictionary = {"lap": lap, "gate_s": Array(gs_)}
	if pts.size() < 4 or gs_.size() < 2 or lap <= 0.0:
		return out
	var L: float = maxf(hint, 0.6)
	for kind: String in ["on", "cut"]:
		guide.set("_follow_key", Vector2i(-9, -9))
		var s0: float = gs_[0]
		var ds: float = 0.3 if L > 1.0 else 0.12
		var steps: int = int(lap / ds)
		var trace: Array = []
		var worst_ahead: float = 0.0
		var worst_ahead_s: float = 0.0
		var worst_lag: float = 0.0
		var bad_m: float = 0.0
		for k: int in steps:
			var s: float = s0 + float(k) * ds
			var sl: float = fposmod(s, lap)
			var p: Vector3 = _at_s(pts, ls, sl)
			if kind == "cut":
				var acc: Vector3 = Vector3.ZERO
				for j: int in 7:
					acc += _at_s(pts, ls, fposmod(s + (float(j) - 3.0) / 3.0 * 0.75 * L, lap))
				p = acc / 7.0
			# The race's next gate: the first gate crossing ahead of the drone.
			var nxt: int = 0
			var best: float = INF
			for g: int in gs_.size():
				var ahead: float = fposmod(gs_[g] - sl, lap)
				if ahead > 1e-4 and ahead < best:
					best = ahead
					nxt = g
			guide.call("set_progress", nxt, true, p)
			var fs: float = float(guide.get("_follow_s"))
			var err: float = fs - sl
			err = fposmod(err + lap * 0.5, lap) - lap * 0.5
			if err > worst_ahead:
				worst_ahead = err
				worst_ahead_s = sl
			worst_lag = minf(worst_lag, err)
			if err > maxf(1.5 * L, 2.0):
				bad_m += ds
			if k % 3 == 0:
				trace.append([snappedf(sl, 0.01), snappedf(err, 0.01), nxt])
		out[kind] = {"worst_ahead": worst_ahead, "worst_ahead_s": worst_ahead_s, "worst_lag": worst_lag, "hidden_m": bad_m, "trace": trace}
	guide.set("_follow_key", Vector2i(-9, -9))
	return out


static func _at_s(pts: PackedVector3Array, ls: PackedFloat32Array, s: float) -> Vector3:
	var lo: int = 0
	var hi: int = ls.size() - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) / 2
		if ls[mid] <= s:
			lo = mid
		else:
			hi = mid
	var span: float = ls[hi] - ls[lo]
	var t: float = 0.0 if span < 1e-6 else clampf((s - ls[lo]) / span, 0.0, 1.0)
	return pts[lo].lerp(pts[hi], t)

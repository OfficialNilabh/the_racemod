extends SceneTree
# Offline twin of test/line_qa.gd "built" mode (builder loop, 2026-12-21): rebuilds every line the QA run <base>
# dumped (test/line_qa/<base>/tracks/*.json) with the CURRENT racemod scripts and writes the same dump format to
# test/line_qa/<out>/tracks/, so tools/qa_line_metrics.py <out> --src tracks scores it. No map physics here: the
# ray / ball hits are left out (through_map / clips need the game), ground = the QA run's floor.
# Args (after --): <base run> <out run> [filter substring] [stab 0|1]

const QA: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"
const SRC: String = "D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/"
const ZONES: String = "D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"

var course: Node3D
var tracks: RefCounted


static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var base: String = args[0] if args.size() > 0 else "r1"
	var out: String = args[1] if args.size() > 1 else "off"
	var only: String = args[2] if args.size() > 2 else ""
	var stab: bool = args.size() > 3 and args[3] == "1"
	var src_dir: String = args[4] if args.size() > 4 else "tracks"
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	tracks = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONES))
	tracks.zones = zd["zones"]
	if zd.get("map") is Dictionary:
		tracks.map_bounds = zd["map"]
	course = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	var user_dir: String = OS.get_environment("APPDATA").replace("\\", "/") + "/Godot/app_userdata/The Zone/racemod/tracks/"
	DirAccess.make_dir_recursive_absolute(QA + out + "/" + src_dir)
	var count: int = 0
	var t_all: int = Time.get_ticks_msec()
	for f: String in DirAccess.get_files_at(QA + base + "/" + src_dir):
		if not f.ends_with(".json") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(QA + base + "/" + src_dir + "/" + f))
		var id: String = str(d["id"])
		var t: Dictionary = {}
		if d.get("track") is Dictionary:
			# Beginner layouts: the editor's own track as it stood after the planner (JSON turns numbers to floats).
			var tmp: String = OS.get_cache_dir() + "/zr_qa_offline_track.json"
			var fw: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
			fw.store_string(JSON.stringify(d["track"]))
			fw.close()
			t = tracks._read(tmp)
		else:
			var path: String = (user_dir + id + ".json") if id.begins_with("user_") else (SRC + id.trim_prefix("builtin_") + ".json")
			if not FileAccess.file_exists(path):
				print("MISSING ", path)
				continue
			t = tracks._read(path)
		if t.is_empty():
			print("UNREADABLE ", id)
			continue
		var t0: int = Time.get_ticks_msec()
		var g: Node3D = _build(t, float(d["floor"]), false)
		var loop: PackedVector3Array = g.loop_points
		d["lap"] = Array(loop).map(func(p: Vector3) -> Array: return _a(p))
		d["run"] = Array(g.run_points).map(func(p: Vector3) -> Array: return _a(p))
		if OS.get_environment("ZR_RAW") != "":
			d["raw"] = Array(g.raw_points).map(func(p: Vector3) -> Array: return _a(p))
			var wl: Array = []
			for wy: Dictionary in g.debug_ways:
				wl.append({"pos": _a(wy["pos"]), "dir": _a(wy["dir"]), "via": bool(wy.get("via", false)), "sharp": bool(wy.get("sharp", false)), "cp": bool(wy.get("cp", false)), "node": int(wy.get("node", -1))})
			d["ways"] = wl
			var no: Array = []
			for nd2: Dictionary in course.path_nodes():
				no.append({"type": str(nd2.get("type")), "pos": _a(nd2["pos"]), "slot": int(nd2.get("slot", -1)), "orbit": bool(nd2.get("orbit", false)), "side": str(nd2.get("side", ""))})
			d["nodes_off"] = no
			d["frames_off"] = course.structure_frames().size()
		d["gate_s"] = Array(g.gate_s)
		d["node_s"] = Array(g.node_s)
		d["lap_length"] = g.lap_length
		d["warnings"] = g.warnings.duplicate()
		d["line_from"] = "built"
		d["flown"] = false
		g.free()
		for key: String in ["lap_ray", "lap_ball", "run_ray", "run_ball"]:
			d[key] = []
		var fl: float = float(d["floor"])
		var gl: Array = []
		gl.resize(loop.size())
		gl.fill(fl)
		d["lap_ground"] = gl
		d["lap_ground_top"] = gl
		var gr: Array = []
		gr.resize((d["run"] as Array).size())
		gr.fill(fl)
		d["run_ground"] = gr
		d["run_ground_top"] = gr
		var ms_build: int = Time.get_ticks_msec() - t0
		if stab and d.get("stability") is Dictionary:
			var rows: Array = []
			for e: Dictionary in (d["stability"] as Dictionary).get("edits", []):
				var t2: Dictionary = t.duplicate(true)
				var its2: Array = t2["items"]
				var k2: int = int(e["item"])
				var it: Dictionary = its2[k2]
				var yaw: float = float(it.get("yaw", 0.0))
				var mv: float = 0.05 if str(e["edit"]).contains("move") else 0.0
				var turn: float = 2.0 if str(e["edit"]).contains("turn") else 0.0
				var p: Array = (it.get("pos") as Array).duplicate()
				var side: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(yaw))
				p[0] = float(p[0]) + side.x * mv
				p[2] = float(p[2]) + side.z * mv
				it["pos"] = p
				it["yaw"] = yaw + turn
				for j: int in its2.size():
					if int((its2[j] as Dictionary).get("on", -1)) == k2:
						var pj: Array = ((its2[j] as Dictionary).get("pos") as Array).duplicate()
						pj[0] = float(pj[0]) + side.x * mv
						pj[2] = float(pj[2]) + side.z * mv
						(its2[j] as Dictionary)["pos"] = pj
				var g2: Node3D = _build(t2, float(d["floor"]), true)
				var dv: float = _dev(loop, g2.loop_points)
				rows.append({"edit": e["edit"], "item": k2, "dev": snappedf(dv, 0.001), "len_a": 0.0, "len_b": 0.0, "pts": []})
				g2.free()
			d["stability"] = {"rebuild_same": true, "rebuild_dev": 0.0, "edits": rows}
		elif not stab:
			d.erase("stability")
		var fo: FileAccess = FileAccess.open(QA + out + "/" + src_dir + "/" + f, FileAccess.WRITE)
		fo.store_string(JSON.stringify(d))
		fo.close()
		count += 1
		if ms_build > 3000:
			print("slow %s %d ms" % [id, ms_build])
	print("rebuilt %d lines in %.1f s" % [count, (Time.get_ticks_msec() - t_all) / 1000.0])
	course.free()
	quit()


func _build(t: Dictionary, floor_y: float, measure: bool) -> Node3D:
	course.track = t
	var spawn: Transform3D = course.spawn_transform()
	var ceiling: float = INF
	var zb: Variant = tracks.zone(str(t.get("zone"))).get("bounds")
	if str(t.get("zone")) == "small" and zb is Dictionary:
		var mx: Array = (zb as Dictionary).get("max")
		ceiling = float(mx[1])
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.measure_only = measure
	g.build(spawn.origin, -spawn.basis.z, course.path_nodes(), course.scale_hint(), floor_y, ceiling, course.structure_tops(),
		course.structure_frames(), course.run_up_nodes())
	return g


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
				var tt: float = 0.0 if l2 < 1e-12 else clampf((p[i] - q[j - 1]).dot(seg) / l2, 0.0, 1.0)
				best = minf(best, p[i].distance_squared_to(q[j - 1] + seg * tt))
			worst = maxf(worst, sqrt(best))
	return worst

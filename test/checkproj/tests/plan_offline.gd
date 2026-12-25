extends SceneTree
# Line QA r4: the editor's auto planner (autoline.gd) offline on a beginner dump: the planned base layout's route (the
# plan on file) with the items of an edited dump, as the editor replans after a nudge. Prints the scores and plans.
# Args: <run> <base dump> [<edited dump>]

const QA: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"
const ZONES: String = "D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(QA + args[0] + "/beginner/" + args[1] + ".json"))
	var edited: Dictionary = base if args.size() < 3 else JSON.parse_string(FileAccess.get_file_as_string(QA + args[0] + "/beginner/" + args[2] + ".json"))
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONES))
	tracks.zones = zd["zones"]
	if zd.get("map") is Dictionary:
		tracks.map_bounds = zd["map"]
	var course: Node3D = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	course.set("guide", load("res://racemod/guide.gd").new())
	var t0: Dictionary = (base["track"] as Dictionary).duplicate(true)
	t0["items"] = (edited["track"] as Dictionary)["items"]
	var tmp: String = OS.get_cache_dir() + "/zr_plan_offline.json"
	var fw: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	fw.store_string(JSON.stringify(t0))
	fw.close()
	var t: Dictionary = tracks._read(tmp)
	course.track = t
	var ctx: Dictionary = course.line_context()
	ctx["floor"] = float(base["floor"])
	var A: GDScript = load("res://racemod/autoline.gd")
	var a: RefCounted = A.new()
	a.setup(ctx)
	print("on file %.3f  first %.3f  start %s" % [float(a.get("_on_file_score")), float(a.get("first_score")), JSON.stringify(a.get("best"))])
	# The plan on file's line on this layout, for plotting.
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.set("measure_only", true)
	g.build(ctx["spawn"], ctx["spawn_dir"], a.call("_nodes_for", a.get("_on_file")), float(ctx["hint"]), float(ctx["floor"]), float(ctx["ceiling"]), ctx["tops"], ctx["frames"], ctx["run_up"])
	var pts: Array = []
	for q: Vector3 in g.loop_points:
		pts.append([q.x, q.y, q.z])
	var nd: Array = []
	for n: Dictionary in ctx["nodes"]:
		nd.append([(n["pos"] as Vector3).x, (n["pos"] as Vector3).z, str(n.get("type"))])
	var fo: FileAccess = FileAccess.open(OS.get_cache_dir() + "/zr_plan_line_%s.json" % (args[2] if args.size() > 2 else "base"), FileAccess.WRITE)
	fo.store_string(JSON.stringify({"pts": pts, "nodes": nd}))
	fo.close()
	g.free()
	while not a.step():
		pass
	print("best %.3f after %d evals: %s" % [float(a.get("best_score")), int(a.get("evals")), JSON.stringify(a.get("best"))])
	var g2: Node3D = load("res://racemod/guide.gd").new()
	g2.set("measure_only", true)
	g2.build(ctx["spawn"], ctx["spawn_dir"], a.call("_nodes_for", a.get("best")), float(ctx["hint"]), float(ctx["floor"]), float(ctx["ceiling"]), ctx["tops"], ctx["frames"], ctx["run_up"])
	var pts2: Array = []
	for q: Vector3 in g2.loop_points:
		pts2.append([q.x, q.y, q.z])
	var fo2: FileAccess = FileAccess.open(OS.get_cache_dir() + "/zr_plan_line_%s_best.json" % (args[2] if args.size() > 2 else "base"), FileAccess.WRITE)
	fo2.store_string(JSON.stringify({"pts": pts2, "nodes": nd}))
	fo2.close()
	g2.free()
	course.free()
	quit()

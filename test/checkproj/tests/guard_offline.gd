extends SceneTree
# Offline check of guide._map_guard (line QA r2 builder, 2026-12-21): a stand-in for the tennis-court fence (plane
# z = -4.0, x 95..140, up to y 3.0) answers map_probe; builds the given tracks and prints the lift, the steepest
# climb (deg over 0.3 m) and any segment still through the fence. Args: <track id>...
const SRC: String = "D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/"
const ZONES: String = "D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"

func _fence(a: Vector3, b: Vector3) -> bool:
	if (a.z > -4.0) == (b.z > -4.0):
		return false
	var t: float = (a.z + 4.0) / (a.z - b.z)
	var p: Vector3 = a.lerp(b, t)
	return p.x > 95.0 and p.x < 140.0 and p.y < 3.0

func _init() -> void:
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONES))
	tracks.zones = zd["zones"]
	var course: Node3D = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	for id: String in OS.get_cmdline_user_args():
		var t: Dictionary = tracks._read(SRC + id + ".json")
		course.track = t
		var spawn: Transform3D = course.spawn_transform()
		var res: Array = []
		for guarded: bool in [false, true]:
			var g: Node3D = load("res://racemod/guide.gd").new()
			if guarded:
				g.map_probe = _fence
			g.build(spawn.origin, -spawn.basis.z, course.path_nodes(), course.scale_hint(), 0.0, INF, course.structure_tops(), course.structure_frames(), course.run_up_nodes())
			res.append([g.loop_points.duplicate(), g.run_points.duplicate(), g.warnings.duplicate()])
			g.free()
		for part: int in 2:
			var a: PackedVector3Array = res[0][part]
			var b: PackedVector3Array = res[1][part]
			if a.size() != b.size():
				print(id, " part ", part, " sizes differ ", a.size(), " ", b.size())
				continue
			var maxl: float = 0.0
			var hits: int = 0
			var steep: float = 0.0
			var kink: float = 0.0
			var steep_at: String = ""
			var kink_at: String = ""
			for i: int in b.size():
				maxl = maxf(maxl, b[i].y - a[i].y)
				if i > 0 and _fence(b[i - 1], b[i]):
					hits += 1
					print("  still through at ", b[i])
			var acc: PackedFloat32Array = PackedFloat32Array([0.0])
			for i: int in range(1, b.size()):
				acc.append(acc[i - 1] + b[i].distance_to(b[i - 1]))
			var j: int = 0
			var k: int = 0
			for i: int in b.size():
				while j < i and acc[i] - acc[j] > 0.3:
					j += 1
				while k < b.size() - 1 and acc[k] - acc[i] < 0.3:
					k += 1
				if b[i].y - a[i].y < 0.01 and b[j].y - a[j].y < 0.01 and b[k].y - a[k].y < 0.01:
					continue
				var u: Vector3 = b[i] - b[j]
				var v: Vector3 = b[k] - b[i]
				if u.length() > 0.2 and v.length() > 0.2:
					var h: float = Vector2(v.x, v.z).length()
					if rad_to_deg(atan2(absf(v.y), h)) > steep:
						steep = rad_to_deg(atan2(absf(v.y), h))
						steep_at = "s %.1f %s" % [acc[i], str(b[i])]
					if rad_to_deg(u.angle_to(v)) > kink:
						kink = rad_to_deg(u.angle_to(v))
						kink_at = "s %.1f %s" % [acc[i], str(b[i])]
			print("%s %s: lift max %.2f, still through %d, steepest %.0f deg, sharpest turn %.0f deg/0.3m, warnings %s (steepest at %s, sharpest at %s)" % [id, "lap" if part == 0 else "run-up", maxl, hits, steep, kink, str(res[1][2]), steep_at, kink_at])
	course.free()
	quit()

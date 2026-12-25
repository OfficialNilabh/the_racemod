extends SceneTree
# Builds the racing line of every dumped track (test/audit/*.json) offline and counts kinks (direction change over
# 25 degrees across ~0.3 m) and the sharpest turn, to tune the line without the game.

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

var g_off_max: float = 0.0
var g_off_sum: float = 0.0
var g_off_n: int = 0

func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var total: int = 0
	var total_miss: int = 0
	var total_order: int = 0
	var total_side: int = 0
	g_off_max = 0.0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		var nodes: Array = []
		for n: Dictionary in d["nodes"]:
			var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
			if n.has("dir"):
				o["dir"] = v(n["dir"])
			if n.has("size"):
				o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
			if n.has("side"):
				o["side"] = n["side"]
			if n.has("arc"):
				o["arc"] = n["arc"]
			if n.has("orbit"):
				o["orbit"] = n["orbit"]
			for mv: String in ["split_s", "loop_over"]:
				if n.has(mv):
					o[mv] = bool(n[mv])
			if n.has("either"):
				o["either"] = true
			for key2: String in ["top", "curve"]:
				if n.has(key2):
					o[key2] = n[key2]
			for key3: String in ["h_in", "h_out"]:
				if n.has(key3):
					o[key3] = v(n[key3])
			nodes.append(o)
		var tops: Array = []
		for t: Array in d["tops"]:
			tops.append(v(t))
		var G: GDScript = load("res://racemod/guide.gd")
		var g: Node3D = G.new()
		var ceiling: float = INF
		if str(d["zone"]) == "small":
			ceiling = 3.05
		var frames: Array = []
		for fr: Dictionary in d.get("frames", []):
			if fr.has("pole"):
				var pf: Dictionary = {"pole": v(fr["pole"]), "top": float(fr["top"])}
				if fr.has("centre"):
					pf["centre"] = v(fr["centre"])
					pf["radius"] = float(fr["radius"])
					pf["bottom"] = float(fr["bottom"])
				frames.append(pf)
			else:
				var bb: Array = fr["box"]
				frames.append({"xf": Transform3D(Basis(v(fr["bx"]), v(fr["by"]), v(fr["bz"])), v(fr["origin"])),
					"box": AABB(Vector3(bb[0], bb[1], bb[2]), Vector3(bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2])), "holes": fr["holes"]})
		var run_up: Array = []
		for m: Dictionary in d.get("run_up", []):
			run_up.append({"type": "mark", "pos": v(m["pos"]), "side": m["side"]})
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), ceiling, tops, frames, run_up)
		var pts: PackedVector3Array = g.loop_points
		var kinks: int = 0
		var where: Array = []
		# A kink is a turn sharper than a tight turn of this drone class: 25 degrees within a tenth of its size
		# (0.15 m for a 5 inch quad, 3 cm for a whoop).
		var window: float = clampf(float(d["hint"]) * 0.1, 0.03, 0.15)
		var step: int = maxi(int(round(window / maxf(g.lap_length / float(pts.size()), 0.005))), 1)
		var i: int = step
		while i + step < pts.size():
			var u: Vector3 = pts[i] - pts[i - step]
			var w: Vector3 = pts[i + step] - pts[i]
			if u.length() > 1e-4 and w.length() > 1e-4 and rad_to_deg(u.angle_to(w)) > 25.0:
				kinks += 1
				if where.size() < 4:
					var best: int = 0
					for k: int in nodes.size():
						if (nodes[k]["pos"] as Vector3).distance_to(pts[i]) < (nodes[best]["pos"] as Vector3).distance_to(pts[i]):
							best = k
					var bn: Dictionary = nodes[best]
					var prev_t: String = str(nodes[(best - 1 + nodes.size()) % nodes.size()]["type"])
					var next_t: String = str(nodes[(best + 1) % nodes.size()]["type"])
					where.append("s=%.1f %.0fdeg @%s#%d(%.2fm, %s>%s>%s)" % [g.loop_s[i], rad_to_deg(u.angle_to(w)), bn["type"], best, (bn["pos"] as Vector3).distance_to(pts[i]), prev_t, bn["type"], next_t])
			i += step
		total += kinks
		# Every opening must be crossed inside its frame (less a small margin), in the direction it is flown.
		var missed: Array = []
		var cross_s: Array = []
		var off_max: float = 0.0
		var off_sum: float = 0.0
		var off_n: int = 0
		for k: int in nodes.size():
			var nd: Dictionary = nodes[k]
			if str(nd["type"]) != "cp":
				continue
			var c: Vector3 = nd["pos"]
			var dn: Vector3 = (nd["dir"] as Vector3).normalized()
			var half: Vector2 = (nd.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
			var right: Vector3 = Vector3.UP.cross(dn)
			right = right.normalized() if right.length() > 0.1 else Vector3.RIGHT
			var upv: Vector3 = dn.cross(right).normalized()
			var ok: bool = false
			var good_s: Array = []
			var best_off: float = INF
			for q: int in pts.size() - 1:
				var da: float = (pts[q] - c).dot(dn)
				var db: float = (pts[q + 1] - c).dot(dn)
				if (da < 0.0 and db >= 0.0) or (bool(nd.get("either", false)) and da >= 0.0 and db < 0.0):
					var x: Vector3 = pts[q].lerp(pts[q + 1], da / (da - db)) - c
					best_off = minf(best_off, Vector2(x.dot(right), x.dot(upv)).length())
					if absf(x.dot(right)) <= half.x - 0.05 and absf(x.dot(upv)) <= half.y - 0.05:
						ok = true
						good_s.append(g.loop_s[q] if q < g.loop_s.size() else 0.0)
			if best_off > 0.1 and best_off < INF:
				print("  OFF ", f, " #", k, " ", snappedf(best_off, 0.001))
			if best_off < INF:
				off_max = maxf(off_max, best_off)
				off_sum += best_off
				off_n += 1
				g_off_max = maxf(g_off_max, best_off)
				g_off_sum += best_off
				g_off_n += 1
			if not ok:
				missed.append(k)
			cross_s.append(good_s)
		if not missed.is_empty():
			print("  MISS ", f, " openings not crossed inside / right way: ", missed)
		# Flag sides: the closest point of the line and its winding round the pole between the gates either side must
		# both put the flag on the wrong side to count (each alone is fooled by hooks and gate-corner flags).
		var cp_s: Array = Array(g.gate_s)
		for k: int in nodes.size():
			var mk: Dictionary = nodes[k]
			if str(mk["type"]) != "mark" or k >= g.node_s.size() or g.node_s[k] < 0.0 or cp_s.is_empty():
				continue
			var pole: Vector3 = mk["pos"]
			var want_left: bool = str(mk.get("side", "left")) == "left"
			var sm: float = g.node_s[k]
			var s0: float = -INF
			var s1: float = INF
			for gsv: Variant in cp_s:
				if float(gsv) <= sm + 1e-3 and float(gsv) > s0:
					s0 = float(gsv)
				if float(gsv) > sm + 1e-3 and float(gsv) < s1:
					s1 = float(gsv)
			if is_inf(s0):
				s0 = float(cp_s[-1]) - g.lap_length
			if is_inf(s1):
				s1 = float(cp_s[0]) + g.lap_length
			var swept: float = 0.0
			var prev_v: Vector2 = Vector2.INF
			var near_d: float = INF
			var near_left: bool = want_left
			for q: int in pts.size():
				var sq: float = g.loop_s[q] if q < g.loop_s.size() else 0.0
				var inr: bool = (sq >= s0 and sq <= s1) or (sq - g.lap_length >= s0 and sq - g.lap_length <= s1) or (sq + g.lap_length >= s0 and sq + g.lap_length <= s1)
				if not inr:
					prev_v = Vector2.INF
					continue
				var v2: Vector2 = Vector2(pts[q].x - pole.x, pts[q].z - pole.z)
				if prev_v != Vector2.INF and v2.length() > 1e-3 and prev_v.length() > 1e-3:
					swept += atan2(prev_v.y * v2.x - prev_v.x * v2.y, prev_v.dot(v2))
				prev_v = v2
				if v2.length() < near_d and q > 0 and q < pts.size() - 1:
					near_d = v2.length()
					var tq: Vector3 = pts[q + 1] - pts[q - 1]
					near_left = tq.cross(pole - pts[q]).y > 0.0
			var wind_left: bool = swept > 0.0
			if wind_left != want_left and near_left != want_left and absf(rad_to_deg(swept)) > 45.0:
				print("  SIDE ", f, " flag node ", k, " passed on the ", "left" if wind_left else "right", " (winds ", snappedf(rad_to_deg(swept), 1.0), " deg), wants ", mk.get("side"))
				total_side += 1
		# Race order: from a crossing of the first opening, each next one crossed later along the lap (wrapping once).
		if missed.is_empty() and not cross_s.is_empty():
			var lap: float = g.lap_length
			var best_n: int = 0
			for s0: Variant in cross_s[0]:
				var at: float = float(s0)
				var got: int = 1
				for kk: int in range(1, cross_s.size()):
					var nxt: float = INF
					for sv: Variant in cross_s[kk]:
						var s2: float = float(sv)
						if s2 < at - 1e-3:
							s2 += lap
						if s2 > at + 1e-3 and s2 < nxt:
							nxt = s2
					if nxt == INF or nxt > float(s0) + lap + 1e-3:
						break
					at = nxt
					got += 1
				best_n = maxi(best_n, got)
			if best_n < cross_s.size():
				print("  ORDER ", f, " only ", best_n, " of ", cross_s.size(), " openings crossed in race order")
				total_order += 1
		total_miss += missed.size()
		if true:
			var dump_pts: Array = []
			for p: Vector3 in pts:
				dump_pts.append([p.x, p.y, p.z])
			var raw_nodes: Array = []
			for nd: Dictionary in nodes:
				raw_nodes.append({"type": nd["type"], "pos": [(nd["pos"] as Vector3).x, (nd["pos"] as Vector3).y, (nd["pos"] as Vector3).z], "dir": [(nd.get("dir", Vector3.ZERO) as Vector3).x, (nd.get("dir", Vector3.ZERO) as Vector3).y, (nd.get("dir", Vector3.ZERO) as Vector3).z]})
			var fo: FileAccess = FileAccess.open(dir + "_line_" + f, FileAccess.WRITE)
			fo.store_string(JSON.stringify({"pts": dump_pts, "s": Array(g.loop_s), "nodes": raw_nodes, "hint": d["hint"], "step": step, "gate_s": Array(g.gate_s), "miss": missed, "raw": Array(g.raw_points).map(func(q: Vector3) -> Array: return [q.x, q.y, q.z])}))
			fo.close()
		for wmsg: Variant in g.warnings:
			print("  WARN ", f, ": ", wmsg)
		var via_max: float = 0.0
		for nd: Dictionary in nodes:
			if str(nd["type"]) == "via":
				var best_v: float = INF
				for q: Vector3 in pts:
					best_v = minf(best_v, q.distance_to(nd["pos"]))
				via_max = maxf(via_max, best_v)
		if via_max > 0.0:
			print("  VIA ", f, " furthest shaping point from the line ", snappedf(via_max, 0.001))
		print("%-44s lap %6.1f  kinks %3d  centre off max %.3f mean %.3f  %s" % [f.replace("builtin_", "").replace(".json", ""), g.lap_length, kinks, off_max, off_sum / maxf(float(off_n), 1.0), " ".join(where)])
		g.free()
	print("TOTAL kinks %d  missed openings %d  out of order %d  flags wrong side %d  centre off max %.3f mean %.3f" % [total, total_miss, total_order, total_side, g_off_max, g_off_sum / maxf(float(g_off_n), 1.0)])
	quit()

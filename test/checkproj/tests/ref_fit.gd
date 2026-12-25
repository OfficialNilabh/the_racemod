extends SceneTree
# Shapes each built-in track's racing line to the line drawn on its reference (owner 2026-12-17: "if the track
# reference has line follow them"). Reads the in-game dump (test/audit/builtin_<slug>.json) and the track file's
# "ref_line" (tools/ref_lines.py -> make_tracks.py), then:
#  1. every flag the drawn line rounds on the route's side: its turn is taken from the drawing - shaping points along
#     the drawn line round it, and the flag's own arc is switched off ("arc": false);
#  2. wherever the guide still strays from the drawing (more than DEV x drone size), one more shaping point on the
#     drawn line there, until it follows (gates keep their own centre crossing: none near an opening).
# Writes research/tracks/<slug>/ref_fit.json {"line_shape": [{"after", "pos"}], "arc_off": [slot], "report"} in the
# track file's coordinates; make_tracks.py merges it. usage: godot -s tests/ref_fit.gd [-- <slug part>]

const ROOT: String = "D:/ClaudeProjects/zone-racemod/"
const DEV: float = 0.25          # x hint (3 m for 5 inch): a gap over 0.75 m gets a point
const MAX_POINTS: int = 40
const FLAG_REACH: float = 2.5    # x hint: the drawn turn round a flag counts within this of the pole
const FLAG_PASS: float = 0.35    # x hint: closest pass to a flag pole (1 m for 5 inch); a drawing wider than that (icons
                                 # drawn large, the line round the icon) is pulled in towards the pole, keeping its shape

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

var d: Dictionary
var nodes: Array = []
var hint: float = 3.0
var ref: PackedVector2Array = PackedVector2Array()
var ref_t: PackedVector2Array = PackedVector2Array()
var ref_s: PackedFloat32Array = PackedFloat32Array()


func _init() -> void:
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var dir: String = ROOT + "test/audit/"
	for f: String in DirAccess.get_files_at(dir):
		if not f.begins_with("builtin_") or not f.ends_with(".json") or (only != "" and not f.contains(only)):
			continue
		var slug: String = f.trim_prefix("builtin_").trim_suffix(".json")
		var tpath: String = ROOT + "godot/racemod/tracks/" + slug + ".json"
		if not FileAccess.file_exists(tpath):
			continue
		var T: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tpath))
		if not T.has("ref_line"):
			continue
		d = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		_fit(slug, T)
	quit()


func _load_nodes() -> void:
	nodes = []
	for i: int in (d["nodes"] as Array).size():
		var n: Dictionary = d["nodes"][i]
		if str(n["type"]) == "via":
			continue          # fitted afresh: earlier shaping points and switched-off flag turns are ignored
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"]), "slot": nodes.size()}
		if n.has("dir"): o["dir"] = v(n["dir"])
		if n.has("size"): o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		if n.has("side"): o["side"] = n["side"]
		if n.has("either"): o["either"] = true
		nodes.append(o)


# Builds the guide with the shaping points (each {"after", "pos", "k"}: k orders points after the same slot).
func _build(vias: Array, arc_off: Dictionary) -> Node3D:
	var list: Array = []
	var sorted_v: Array = vias.duplicate()
	sorted_v.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["after"] < b["after"] or (a["after"] == b["after"] and a["k"] < b["k"]))
	for nd: Dictionary in nodes:
		var o: Dictionary = nd.duplicate()
		if arc_off.has(int(nd["slot"])):
			o["arc"] = false
		list.append(o)
		for vv: Dictionary in sorted_v:
			if int(vv["after"]) == int(nd["slot"]):
				list.append({"type": "via", "pos": vv["pos"], "slot": nd["slot"]})
	var tops: Array = []
	for t: Array in d["tops"]:
		tops.append(v(t))
	var frames: Array = []
	for fr: Dictionary in d.get("frames", []):
		if fr.has("pole"):
			frames.append({"pole": v(fr["pole"]), "top": float(fr["top"])})
		else:
			var bb: Array = fr["box"]
			frames.append({"xf": Transform3D(Basis(v(fr["bx"]), v(fr["by"]), v(fr["bz"])), v(fr["origin"])),
				"box": AABB(Vector3(bb[0], bb[1], bb[2]), Vector3(bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2])), "holes": fr["holes"]})
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.set_meta("list", list)
	g.build(v(d["spawn"]), v(d["spawn_dir"]), list, hint, float(d["floor"]), 3.05 if str(d["zone"]) == "small" else INF, tops, frames, [])
	return g


# Ordered match of the lap onto the drawn line: per lap sample, the drawn-line index it corresponds to (moving
# forward only, preferring the nearest point heading the same way). Returns [match (PackedInt32Array), dev].
func _match(pts: PackedVector3Array) -> Array:
	var m: PackedInt32Array = PackedInt32Array()
	var dev: PackedFloat32Array = PackedFloat32Array()
	m.resize(pts.size())
	dev.resize(pts.size())
	var nr: int = ref.size()
	# Start: the first drawn point at the first gate's crossing heading its way.
	var t0: Vector2 = Vector2(pts[1].x - pts[0].x, pts[1].z - pts[0].z).normalized()
	var p0: Vector2 = Vector2(pts[0].x, pts[0].z)
	var j: int = -1
	var best: float = INF
	for k: int in nr:
		var dd: float = ref[k].distance_to(p0)
		if dd < hint and ref_t[k].dot(t0) > 0.6:
			j = k
			break
		if ref_t[k].dot(t0) > 0.6 and dd < best:
			best = dd
			j = k
	var ds_ref: float = ref_s[nr - 1] / float(nr - 1)
	var window: int = int(hint * 8.0 / ds_ref)
	for i: int in pts.size():
		var p: Vector2 = Vector2(pts[i].x, pts[i].z)
		var t: Vector2 = Vector2(pts[(i + 1) % pts.size()].x - pts[i].x, pts[(i + 1) % pts.size()].z - pts[i].z)
		t = t.normalized() if t.length() > 1e-6 else t0
		var bk: int = j
		var bc: float = INF
		for k: int in range(j, mini(j + window, nr)):
			var dd: float = ref[k].distance_to(p)
			var cost: float = dd + (0.0 if ref_t[k].dot(t) > 0.3 else hint) + maxf(0.0, ref_s[k] - ref_s[j] - hint) * 0.08
			if cost < bc:
				bc = cost
				bk = k
		j = bk
		m[i] = j
		dev[i] = ref[j].distance_to(p)
	return [m, dev]


# Where along the drawn line each node of the course is passed: in route order, moving forward only. A gate: the
# first close pass heading its way; a flag: the first close approach. Returns PackedInt32Array (ref index per node).
func _node_passes() -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var nr: int = ref.size()
	var j: int = 0
	for i: int in nodes.size():
		var nd: Dictionary = nodes[i]
		var p: Vector2 = Vector2((nd["pos"] as Vector3).x, (nd["pos"] as Vector3).z)
		var cp: bool = str(nd["type"]) == "cp"
		var dir: Vector2 = Vector2((nd["dir"] as Vector3).x, (nd["dir"] as Vector3).z).normalized() if cp else Vector2.ZERO
		# Closest pass over the rest of the line (heading the gate's way), then the first local minimum along the line
		# that comes within a little of it - a later pass of the same spot belongs to a later node.
		var best: float = INF
		for k: int in range(j, nr):
			if cp and ref_t[k].dot(dir) < 0.3 and not bool(nd.get("either", false)):
				continue
			best = minf(best, ref[k].distance_to(p))
		var lim: float = best + hint * 0.7
		var pick: int = -1
		for k: int in range(j, nr):
			if cp and ref_t[k].dot(dir) < 0.3 and not bool(nd.get("either", false)):
				continue
			var dd: float = ref[k].distance_to(p)
			if dd <= lim:
				# walk to the bottom of this approach
				var kk: int = k
				while kk + 1 < nr and ref[kk + 1].distance_to(p) < ref[kk].distance_to(p):
					kk += 1
				pick = kk
				break
		if pick < 0:
			pick = j
		out.append(pick)
		j = pick + 1 if pick + 1 < nr else pick
	# The drawing often starts at the start pad and comes into the first gate the way the lap does: the nodes after the
	# last gate (the lap's way back into the first one) may be drawn on that lead-in instead of at the end.
	var last_cp: int = -1
	for i: int in nodes.size():
		if str(nodes[i]["type"]) == "cp":
			last_cp = i
	var lead_end: int = out[0]
	var j0: int = 0
	for i: int in range(last_cp + 1, nodes.size()):
		var p: Vector2 = Vector2((nodes[i]["pos"] as Vector3).x, (nodes[i]["pos"] as Vector3).z)
		var dd: float = ref[out[i]].distance_to(p)
		var bk: int = -1
		var bd: float = dd if dd > hint * 1.2 else -INF
		for k: int in range(j0, lead_end):
			var e: float = ref[k].distance_to(p)
			if e < bd - 0.5:
				bd = e
				bk = k
		if bk >= 0:
			out[i] = bk
			j0 = bk + 1
	return out


func _fit(slug: String, T: Dictionary) -> void:
	hint = float(d["hint"])
	_load_nodes()
	# Track file -> world shift (the game moves file positions to the zone).
	var c: Vector3 = v(d["items"][0]["pos"]) - v(T["items"][0]["pos"])
	var line: Array = (T["ref_line"]["lines"] as Array)[0]
	ref = PackedVector2Array()
	for q: Array in line:
		ref.append(Vector2(float(q[0]) + c.x, float(q[1]) + c.z))
	# The drawing starts at the start box: its run-up to where the lap's end joins it is no part of the lap (recheck
	# 2026-12-19, Misato 2022 / Kitahama 2024: shaping points from it pulled the lap's end down the start lane).
	var tail0: int = int(ref.size() * 0.8)
	var cut: int = 0
	while cut < ref.size() / 4:
		var near_tail: float = INF
		for k: int in range(tail0, ref.size()):
			near_tail = minf(near_tail, ref[cut].distance_to(ref[k]))
		if near_tail <= hint * 0.5:
			break
		cut += 1
	if cut > 0 and cut < ref.size() / 4:
		print("  %s: drawn run-up of %d points (%.1f m) left out" % [slug, cut, ref[0].distance_to(ref[cut])])
		ref = ref.slice(cut)
	var nr: int = ref.size()
	ref_t.resize(nr)
	ref_s.resize(nr)
	for k: int in nr:
		var a: Vector2 = ref[maxi(k - 2, 0)]
		var b: Vector2 = ref[mini(k + 2, nr - 1)]
		ref_t[k] = (b - a).normalized()
		ref_s[k] = 0.0 if k == 0 else ref_s[k - 1] + ref[k].distance_to(ref[k - 1])
	var nk: PackedInt32Array = _node_passes()
	if OS.get_environment("ZR_FIT_DEBUG") != "":
		for i: int in nodes.size():
			var pp: Vector3 = nodes[i]["pos"]
			print("  node %d %s k %d s %.1f d %.2f" % [i, nodes[i]["type"], nk[i], ref_s[nk[i]], ref[nk[i]].distance_to(Vector2(pp.x, pp.z))])
	var nn: int = nodes.size()
	var vias: Array = []
	var arc_off: Dictionary = {}
	var report: Array = []
	var g: Node3D = _build(vias, arc_off)
	var lap0: float = g.lap_length
	var dev0: float = _deviation(g, nk, vias, {}, [])[0]
	var pts: PackedVector3Array = g.loop_points
	# 1. Flags: the drawn turn round each one, never past half way to the neighbouring nodes' passes.
	var stretch: Dictionary = {}     # node -> [k0, k1] taken by its shaping points
	for i: int in nn:
		var nd: Dictionary = nodes[i]
		if str(nd["type"]) != "mark":
			continue
		var fp: Vector2 = Vector2((nd["pos"] as Vector3).x, (nd["pos"] as Vector3).z)
		var ka: int = nk[i]
		var da: float = ref[ka].distance_to(fp)
		if da > hint * FLAG_REACH:
			report.append("flag#%d: drawn line %.1f m away, own turn kept" % [i, da])
			continue
		var tt: Vector2 = Vector2(ref_t[ka].x, -ref_t[ka].y)
		var to_f: Vector2 = Vector2(fp.x - ref[ka].x, -(fp.y - ref[ka].y))
		var side: String = "left" if tt.cross(to_f) > 0.0 else "right"
		if side != str(nd.get("side", "left")):
			report.append("flag#%d: drawn line passes it on the %s, route says %s: own turn kept" % [i, side, str(nd.get("side"))])
			continue
		var lo: int = (nk[i - 1] + ka) / 2 + 1 if i > 0 and nk[i - 1] < ka else maxi(ka - int(hint * 2.0 / maxf(ref_s[1], 0.01)), 0)
		var hi: int = (nk[i + 1] + ka) / 2 - 1 if i + 1 < nn and nk[i + 1] > ka else mini(ka + int(hint * 2.0 / maxf(ref_s[1], 0.01)), nr - 1)
		var reach: float = maxf(da * 1.5 + hint * 0.3, hint * 0.7)
		var ka0: int = ka
		while ka0 > lo and ref[ka0 - 1].distance_to(fp) < reach:
			ka0 -= 1
		var ka1: int = ka
		while ka1 < hi and ref[ka1 + 1].distance_to(fp) < reach:
			ka1 += 1
		var span: float = ref_s[ka1] - ref_s[ka0]
		var count: int = clampi(int(round(span / maxf(hint * 0.5, 0.3))), 2, 12)
		var y: float = _height_near(pts, fp, g, g.node_s[(i - 1 + nn) % nn], g.node_s[(i + 1) % nn])
		for q: int in count + 1:
			var sk: float = ref_s[ka0] + span * float(q) / float(count)
			var kk: int = ka0
			while kk < ka1 and ref_s[kk] < sk:
				kk += 1
			var q2: Vector2 = ref[kk]
			# Pulled in towards the pole, most at the closest pass, fading out to both ends of the drawn turn.
			# never more than a third of the turn's length on its shorter side, so the pulled turn stays round
			var pull: float = minf(maxf(da - hint * FLAG_PASS, 0.0), 0.45 * minf(ref_s[ka] - ref_s[ka0], ref_s[ka1] - ref_s[ka]))
			if pull > 0.0:
				var u: float = absf(ref_s[kk] - ref_s[ka]) / maxf(ref_s[ka1] - ref_s[ka] if ref_s[kk] >= ref_s[ka] else ref_s[ka] - ref_s[ka0], 1e-3)
				var w: float = 0.5 + 0.5 * cos(PI * clampf(u, 0.0, 1.0))
				var to: Vector2 = fp - q2
				var dl: float = to.length()
				if dl > 1e-3:
					q2 += to / dl * minf(pull * w, maxf(dl - hint * FLAG_PASS, 0.0))
			var at: Vector3 = Vector3(q2.x, y, q2.y)
			if _near_cp(at, nodes, hint * 0.6):
				continue
			vias.append({"after": i, "pos": at, "k": kk})
		arc_off[i] = true
		stretch[i] = [ka0, ka1]
	g.free()
	# 2. Where the line still strays from the drawing (either way round: the drawing far from the line, or the line
	# far from the drawing), one more point on the drawn line at the worst spot, again.
	var added: int = 0
	var st: Array = []
	for it: int in 80:
		g = _build(vias, arc_off)
		st = _deviation(g, nk, vias, stretch, [])
		g.free()
		if added >= MAX_POINTS or int(st[2]) < 0:
			break
		var kk: int = st[2]
		var after: int = st[3]
		g = _build(vias, arc_off)
		var y: float = _height_near(g.loop_points, ref[kk], g, -1.0, INF)
		g.free()
		vias.append({"after": after, "pos": Vector3(ref[kk].x, y, ref[kk].y), "k": kk})
		added += 1
	g = _build(vias, arc_off)
	st = _deviation(g, nk, vias, stretch, [])
	var out_pts: Array = []
	for p: Vector3 in g.loop_points:
		out_pts.append([p.x, p.y, p.z])
	var shape: Array = []
	var sorted_v: Array = vias.duplicate()
	sorted_v.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["after"] < b["after"] or (a["after"] == b["after"] and a["k"] < b["k"]))
	for vv: Dictionary in sorted_v:
		var p: Vector3 = (vv["pos"] as Vector3) - c
		shape.append({"after": int(vv["after"]), "pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]})
	var res: Dictionary = {"line_shape": shape, "arc_off": arc_off.keys(), "report": report,
		"dev_before_mean": dev0, "dev_after_mean": st[0], "dev_after_max": st[1], "lap_before": lap0, "lap_after": g.lap_length}
	var f: FileAccess = FileAccess.open(ROOT + "research/tracks/" + slug + "/ref_fit.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(res, " "))
	f.close()
	var lf: FileAccess = FileAccess.open(ROOT + "test/audit/_reffit_" + slug + ".json", FileAccess.WRITE)
	lf.store_string(JSON.stringify({"line": out_pts}))
	lf.close()
	print("%-34s flags %2d of %2d drawn, +%2d points, dev mean %.2f -> %.2f m (max %.2f), lap %.1f -> %.1f m%s" % [slug, arc_off.size(),
		_count_marks(), added, dev0, st[0], st[1], lap0, g.lap_length, ("  | " + "; ".join(report)) if not report.is_empty() else ""])
	g.free()


# Compares the line and the drawing stretch by stretch between consecutive nodes. Returns [mean, max, ref index of the
# worst spot to add a point at (-1 when all is within DEV), the slot it goes after].
func _deviation(g: Node3D, nk: PackedInt32Array, vias: Array, stretch: Dictionary, _unused: Array) -> Array:
	var list: Array = g.get_meta("list")
	var nn: int = nodes.size()
	# lap distance of each course node in the built list
	var ns: PackedFloat32Array = PackedFloat32Array()
	ns.resize(nn)
	for li: int in list.size():
		if str(list[li]["type"]) != "via":
			ns[int(list[li]["slot"])] = g.node_s[li]
	var pts: PackedVector3Array = g.loop_points
	var ls: PackedFloat32Array = g.loop_s
	var lap: float = g.lap_length
	var sum: float = 0.0
	var cnt: int = 0
	var mx: float = 0.0
	var worst_k: int = -1
	var worst_after: int = -1
	var worst_d: float = hint * DEV
	for a: int in nn:
		var b: int = (a + 1) % nn
		var k0: int = nk[a]
		var k1: int = nk[b] if b != 0 or nk[a] < nk[0] else ref.size() - 1
		if k1 <= k0:
			continue
		var s0: float = ns[a]
		var s1: float = ns[b] if b != 0 else lap
		if s1 < s0:
			s1 += lap
		# line samples of this stretch
		var seg: PackedVector2Array = PackedVector2Array()
		for i: int in pts.size():
			var s: float = ls[i]
			if s < s0:
				s += lap
			if s >= s0 and s <= s1:
				seg.append(Vector2(pts[i].x, pts[i].z))
		if seg.is_empty():
			continue
		# the drawing far from the line
		for k: int in range(k0, k1 + 1, 2):
			var dd: float = INF
			for q: Vector2 in seg:
				dd = minf(dd, q.distance_to(ref[k]))
			sum += dd
			cnt += 1
			mx = maxf(mx, dd)
			if dd > worst_d and _free(k, a, b, nk, vias, stretch):
				worst_d = dd
				worst_k = k
				worst_after = a
		# the line far from the drawing (an orbit or a detour the drawing does not make)
		for qi: int in range(0, seg.size(), 2):
			var dd: float = INF
			var at: int = k0
			for k: int in range(k0, k1 + 1):
				var e: float = seg[qi].distance_to(ref[k])
				if e < dd:
					dd = e
					at = k
			mx = maxf(mx, dd)
			if dd > worst_d and _free(at, a, b, nk, vias, stretch):
				worst_d = dd
				worst_k = at
				worst_after = a
	return [sum / maxf(float(cnt), 1.0), mx, worst_k, worst_after]


# A drawn spot can take a new point: not in a gate's approach, not on a flag's drawn turn, not on top of another point.
func _free(k: int, a: int, b: int, nk: PackedInt32Array, vias: Array, stretch: Dictionary) -> bool:
	var p: Vector2 = ref[k]
	for i: int in [a, b]:
		var nd: Dictionary = nodes[i]
		if str(nd["type"]) == "cp" and Vector2((nd["pos"] as Vector3).x, (nd["pos"] as Vector3).z).distance_to(p) < hint * 0.7:
			return false
		if stretch.has(i) and k >= int(stretch[i][0]) and k <= int(stretch[i][1]):
			return false
	return not _near_via(p, vias, hint * 0.3)


func _count_marks() -> int:
	var k: int = 0
	for nd: Dictionary in nodes:
		if str(nd["type"]) == "mark":
			k += 1
	return k


func _dev_stats(dev: PackedFloat32Array) -> Array:
	var s: float = 0.0
	var mx: float = 0.0
	for x: float in dev:
		s += x
		mx = maxf(mx, x)
	return [s / maxf(float(dev.size()), 1.0), mx]


func _ref_at(g: Node3D, match: PackedInt32Array, s: float) -> int:
	var pts_s: PackedFloat32Array = g.loop_s
	var lo: int = 0
	for k: int in pts_s.size():
		if pts_s[k] >= s:
			lo = k
			break
	return match[clampi(lo, 0, match.size() - 1)]


func _height_near(pts: PackedVector3Array, fp: Vector2, g: Node3D, s0: float, s1: float) -> float:
	var best: float = INF
	var y: float = pts[0].y
	for k: int in pts.size():
		var s: float = g.loop_s[k]
		var inside: bool = (s >= s0 and s <= s1) if s1 >= s0 else (s >= s0 or s <= s1)
		if not inside:
			continue
		var dd: float = Vector2(pts[k].x, pts[k].z).distance_to(fp)
		if dd < best:
			best = dd
			y = pts[k].y
	return y


func _near_cp(p: Vector3, list: Array, r: float) -> bool:
	for nd: Dictionary in list:
		if str(nd["type"]) == "cp" and (nd["pos"] as Vector3).distance_to(p) < r:
			return true
	return false


func _near_via(p: Vector2, vias: Array, r: float) -> bool:
	for vv: Dictionary in vias:
		var q: Vector3 = vv["pos"]
		if Vector2(q.x, q.z).distance_to(p) < r:
			return true
	return false


# The course slot of the last node (gate, flag or shaping point) before lap distance s.
func _slot_before(g: Node3D, list: Array, s: float) -> int:
	var best: int = -1
	var bs: float = -INF
	var last: int = 0
	var ls: float = -INF
	for i: int in list.size():
		var ns: float = g.node_s[i]
		if ns < 0.0:
			continue
		if ns <= s and ns > bs:
			bs = ns
			best = i
		if ns > ls:
			ls = ns
			last = i
	if best < 0:
		best = last
	return int(list[best]["slot"])

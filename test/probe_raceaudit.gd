extends Node
# Race audit in the game (owner 2026-12-19: "Race line needs more work some are into the ground and don't follow race
# order at all some small flags are not active too. get it right"). For every built-in track (and the owner's own,
# read only) as the game shows it:
#   ground  - every point of the line (lap and run-up from the pad) against the map's ground under it;
#   order   - the line's crossings of the timed openings, in race order, the right way, none missed or doubled;
#   flags   - each flag / pole in the race order: the line keeps it on its side, in order, and flies through its pass
#             panel (what makes the flag count in a race); a flag's cloth outline has lit pixels;
#   loose   - flags standing on the track that are in no race order at all.
# Writes test/raceaudit/<id>.json + summary.txt. Selecting tracks writes the owner's prefs: every file in
# user://racemod/ is put back as it was.
# AI line mode (test/raceaudit_ai.txt present): every track's line is first the AI pilot's flown lap (ai_run.gd), as
# races show it; results in test/raceaudit_ai/. Otherwise the built lines (the background AI line is held off).
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/raceaudit/"
var ai_mode: bool = FileAccess.file_exists("D:/ClaudeProjects/zone-racemod/test/raceaudit_ai.txt")
const GROUND_FAIL: float = -0.02   # below the ground
const GROUND_LOW: float = 0.25     # scraping it at 5 inch scale (a drone flies higher); x hint / 3 for smaller

var _lines: PackedStringArray = PackedStringArray()
var _backup: Dictionary = {}
var mod: Node
var course: Node3D
var catalog: RefCounted
var tracks: RefCounted
var _outline_ok: Dictionary = {}
var _dbg_done: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if ai_mode:
		OUT = "D:/ClaudeProjects/zone-racemod/test/raceaudit_ai/"
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[raceaudit] ", text)


func _flush() -> void:
	var f: FileAccess = FileAccess.open(OUT + "summary.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _save_aside() -> void:
	var dir: String = "user://racemod/"
	for f: String in DirAccess.get_files_at(dir):
		_backup[dir + f] = FileAccess.get_file_as_bytes(dir + f)


func _put_back() -> void:
	var dir: String = "user://racemod/"
	for f: String in DirAccess.get_files_at(dir):
		if not _backup.has(dir + f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + f))
	for p: String in _backup:
		var cur: PackedByteArray = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
		if cur != (_backup[p] as PackedByteArray):
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(_backup[p])
			f.close()
	_log("owner files put back: %d" % _backup.size())


static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	_save_aside()
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.0)
	tracks = mod.get("tracks")
	course = mod.get("course")
	catalog = mod.get("catalog")
	var only: String = ""
	if FileAccess.file_exists("D:/ClaudeProjects/zone-racemod/test/raceaudit_only.txt"):
		only = FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/raceaudit_only.txt").strip_edges()
	tracks.prefs["ai_line"] = false
	var ai: Node = mod.get("ai")
	var ai_counts: Dictionary = {}
	var bad_tracks: int = 0
	var n: int = 0
	var totals: Dictionary = {}
	for t: Dictionary in tracks.all_tracks():
		var id: String = str(t.get("id"))
		if only != "" and not id.contains(only):
			continue
		mod.call("select_track", id)
		await get_tree().process_frame
		await get_tree().process_frame
		var how: String = "built"
		if ai_mode:
			how = await _ai_line(ai)
			ai_counts[how] = int(ai_counts.get(how, 0)) + 1
		var res: Dictionary = _audit(id)
		res["line_from"] = how
		if ai_mode:
			_log("%s line: %s" % [id, how])
		n += 1
		var probs: Array = res["problems"]
		for p: Dictionary in probs:
			totals[p["kind"]] = int(totals.get(p["kind"], 0)) + 1
		if not probs.is_empty():
			bad_tracks += 1
			var kinds: Dictionary = {}
			for p: Dictionary in probs:
				kinds[p["kind"]] = int(kinds.get(p["kind"], 0)) + 1
			_log("%s (%s): %s" % [id, str(res["name"]), str(kinds)])
			for p: Dictionary in probs.slice(0, 12):
				_log("    " + str(p["text"]))
		var f: FileAccess = FileAccess.open(OUT + id + ".json", FileAccess.WRITE)
		f.store_string(JSON.stringify(res))
		f.close()
		if n % 10 == 0:
			_flush()
	_log("DONE %d tracks, %d with problems: %s  lines %s" % [n, bad_tracks, str(totals), str(ai_counts)])
	_put_back()
	_flush()
	get_tree().quit()


# Flies the shown track's AI line now (the background flight, all at once) and shows it. Says where the line is from.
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
	tracks.prefs["ai_line"] = true
	ai.set("_state", "")
	ai.call("_keep_line")
	tracks.prefs["ai_line"] = false
	ai.set("_state", "")
	if bool(course.guide.get("flown")):
		return "ai"
	var why: Array = (r["fails"] as Array).map(func(f: Dictionary) -> String: return str(f["why"]))
	if why.has("crash"):
		return "built (AI crash: %s)" % str(ai.get("hit_what"))
	return "built (AI %s)" % ("not clean: " + str(why) if not bool(r["clean"]) else "line refused: " + str(ai.get("last_fault")))


func _audit(id: String) -> Dictionary:
	var shown: Dictionary = course.get("track")
	var guide: Node3D = course.get("guide")
	var res: Dictionary = {"id": id, "name": shown.get("name"), "zone": shown.get("zone"), "curve": course.call("curve_on"),
			"hint": course.call("scale_hint"), "problems": []}
	var probs: Array = res["problems"]
	var loop: PackedVector3Array = guide.get("loop_points")
	var run: PackedVector3Array = guide.get("run_points")
	res["line"] = Array(loop).map(func(p: Vector3) -> Array: return _a(p))
	res["run"] = Array(run).map(func(p: Vector3) -> Array: return _a(p))
	if loop.size() < 4:
		probs.append({"kind": "no line", "text": "no racing line"})
		return res
	var nodes: Array = course.call("path_nodes")
	var cps: Array = []
	for nd: Dictionary in nodes:
		if str(nd.get("type")) == "cp":
			cps.append(nd)
	# ---- ground
	var run_from: float = 0.0
	for part: Array in [["lap", loop], ["run-up", run]]:
		var pts: PackedVector3Array = part[1]
		var worst: float = INF
		var worst_at: Vector3 = Vector3.ZERO
		var under: int = 0
		var scrape: int = 0
		var last: Vector3 = Vector3(INF, INF, INF)
		var along: float = 0.0
		var prev_p: Vector3 = pts[0] if not pts.is_empty() else Vector3.ZERO
		for p: Vector3 in pts:
			along += p.distance_to(prev_p)
			prev_p = p
			if p.distance_to(last) < 0.25:
				continue
			last = p
			# Taking off from the pad; flying through a low opening.
			if str(part[0]) == "run-up" and along < 2.0:
				continue
			var in_gate: bool = false
			for cp: Dictionary in cps:
				var lp0: Vector3 = (cp["xf"] as Transform3D).affine_inverse() * p
				var hs: Vector2 = (cp["size"] as Vector2) * 0.5
				if absf(lp0.z) < 0.6 and absf(lp0.x) <= hs.x and absf(lp0.y) <= hs.y:
					in_gate = true
					break
			if in_gate:
				continue
			var g: float = course.call("ground_at", p, p.y + 0.6)
			var c: float = p.y - g
			if c < worst:
				worst = c
				worst_at = p
			if c < GROUND_FAIL:
				under += 1
				var sp3: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
				var q3: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 3.0, 1, course.call("item_bodies"))
				var h3: Dictionary = sp3.intersect_ray(q3)
				if not h3.is_empty():
					var col: Object = h3["collider"]
					print("UNDERHIT ", res["id"], " ", p, " y=", h3["position"].y, " ", (col as Node).get_path() if col is Node else col, " ", col.get_class())
			elif c < GROUND_LOW * minf(float(res["hint"]) / 3.0, 1.0):
				scrape += 1
		if under > 0:
			probs.append({"kind": "underground", "text": "%s: %d samples below the ground, worst %.2f m at %s" % [part[0], under, worst, str(_a(worst_at))], "at": _a(worst_at)})
		elif scrape > 0:
			probs.append({"kind": "scrapes ground", "text": "%s: %d samples under %.2f m above the ground, lowest %.2f m at %s" % [part[0], scrape, GROUND_LOW, worst, str(_a(worst_at))], "at": _a(worst_at)})
	# ---- order of the timed openings
	var m: int = cps.size()
	var crossings: Array = []   # [s, cp index, forward]
	var s_acc: float = 0.0
	for i: int in range(1, loop.size()):
		var a: Vector3 = loop[i - 1]
		var b: Vector3 = loop[i]
		for k: int in m:
			var xf: Transform3D = cps[k]["xf"]
			var nrm: Vector3 = xf.basis.z
			var da: float = (a - xf.origin).dot(nrm)
			var db: float = (b - xf.origin).dot(nrm)
			if (da >= 0.0) == (db >= 0.0) or absf(da - db) < 1e-9:
				continue
			var t: float = da / (da - db)
			var hit: Vector3 = a.lerp(b, t)
			var local: Vector3 = xf.affine_inverse() * hit
			var half: Vector2 = (cps[k]["size"] as Vector2) * 0.5
			var inside: bool
			if int(cps[k].get("shape", 1)) % 10 == 2 or int(cps[k].get("shape", 1)) % 10 == 0:
				inside = Vector2(local.x / maxf(half.x, 0.01), local.y / maxf(half.y, 0.01)).length() <= 1.0
			else:
				inside = absf(local.x) <= half.x and absf(local.y) <= half.y
			if inside:
				# The opening's normal points the way it is flown (frame z = the flight way through).
				crossings.append([s_acc + a.distance_to(b) * t, k, db > da])
		s_acc += a.distance_to(b)
	res["crossings"] = crossings.map(func(c: Array) -> Array: return [snappedf(float(c[0]), 0.01), c[1], c[2]])
	# Crossings at one spot (an opening in the race order twice: both entries cross there) form one group; the order is
	# matched group by group, from whichever pass of the first gate gives the most gates in order.
	var groups: Array = []
	for c: Array in crossings:
		if not groups.is_empty() and absf(float((groups[-1] as Array)[0][0]) - float(c[0])) < 0.05:
			(groups[-1] as Array).append(c)
		else:
			groups.append([c])
	var best_seen: Array = []
	var best_expect: int = -1
	var best_extra: Array = []
	for g0: int in groups.size():
		var has0: bool = false
		for c0: Array in groups[g0]:
			if int(c0[1]) == 0 and (bool(c0[2]) or bool(cps[0].get("either", false))):
				has0 = true
		if not has0 and g0 != 0:
			continue
		var order: Array = groups.slice(g0) + groups.slice(0, g0)
		var ex: int = 0
		var sn: Array = []
		sn.resize(m)
		sn.fill(0)
		var xtra: Array = []
		for grp: Array in order:
			var hit_k: int = -1
			for c1: Array in grp:
				var k1: int = int(c1[1])
				if k1 == ex % m and (bool(c1[2]) or bool(cps[k1].get("either", false))):
					hit_k = k1
			if hit_k >= 0:
				sn[hit_k] += 1
				ex += 1
			else:
				xtra.append(grp[0])
		if ex > best_expect:
			best_expect = ex
			best_seen = sn
			best_extra = xtra
	var expect: int = maxi(best_expect, 0)
	var seen: Array = best_seen
	if seen.is_empty():
		seen.resize(m)
		seen.fill(0)
	var extra: Array = best_extra
	for k: int in m:
		if int(seen[k]) == 0:
			var near: float = INF
			for p: Vector3 in loop:
				near = minf(near, p.distance_to(cps[k]["pos"]))
			var wrong_way: bool = false
			for c: Array in crossings:
				if int(c[1]) == k and not bool(c[2]):
					wrong_way = true
			probs.append({"kind": "gate missed", "text": "gate %d of %d (route slot %d) not flown in order%s; line comes within %.2f m of its centre" % [k + 1, m, int(cps[k]["slot"]), " (crossed the wrong way)" if wrong_way else "", near], "at": _a(cps[k]["pos"])})
	if expect != m and expect > 0:
		probs.append({"kind": "order", "text": "line crosses %d of %d openings in race order" % [expect, m]})
	for c: Array in extra:
		var k2: int = int(c[1])
		if int(seen[k2]) == 0:
			continue
		probs.append({"kind": "through other gate", "text": "line flies through gate %d (slot %d) again out of order at %.1f m%s" % [k2 + 1, int(cps[k2]["slot"]), float(c[0]), "" if bool(c[2]) else ", backwards"], "at": _a(cps[k2]["pos"])})
	# ---- flags in the race order
	var flags: Node = mod.get("flags")
	flags.call("_build")
	var panels: Dictionary = flags.get("_panels")
	var node_s: PackedFloat32Array = guide.get("node_s")
	var items: Array = shown.get("items", [])
	var flag_rows: Array = []
	for i: int in nodes.size():
		var nd: Dictionary = nodes[i]
		if str(nd.get("type")) != "mark":
			continue
		var slot: int = int(nd["slot"])
		var item: int = int(nd.get("item", -1))
		var gid: String = str((items[item] as Dictionary).get("gate")) if item >= 0 and item < items.size() else "?"
		var row: Dictionary = {"slot": slot, "item": item, "gate": gid, "side": nd.get("side"), "top": nd.get("top")}
		var label: String = "flag slot %d (item %d %s, top %.1f m)" % [slot, item, gid, float(nd.get("top", 0.0))]
		# Nearest approach of the line and the side it keeps the pole on.
		var pole: Vector3 = nd["pos"]
		var best: float = INF
		var bi: int = -1
		for j: int in loop.size():
			var d: float = Vector2(loop[j].x - pole.x, loop[j].z - pole.z).length()
			if d < best:
				best = d
				bi = j
		row["near"] = snappedf(best, 0.01)
		# Which way the line winds round the pole between the gate before the flag and the gate after it.
		var gate_s: PackedFloat32Array = guide.get("gate_s")
		var loop_s: PackedFloat32Array = guide.get("loop_s")
		var lap: float = loop_s[loop_s.size() - 1] if loop_s.size() > 0 else 0.0
		var sm: float = node_s[i] if i < node_s.size() else -1.0
		if sm >= 0.0 and gate_s.size() > 0 and lap > 0.0:
			var s0: float = -INF
			var s1: float = INF
			for gsv: float in gate_s:
				if gsv <= sm + 1e-3 and gsv > s0:
					s0 = gsv
				if gsv > sm + 1e-3 and gsv < s1:
					s1 = gsv
			if is_inf(s0):
				s0 = gate_s[gate_s.size() - 1] - lap
			if is_inf(s1):
				s1 = gate_s[0] + lap
			var swept: float = 0.0
			var prev_v: Vector2 = Vector2.INF
			for j2: int in loop.size():
				var sj: float = loop_s[j2]
				var in_range: bool = (sj >= s0 and sj <= s1) or (sj - lap >= s0 and sj - lap <= s1) or (sj + lap >= s0 and sj + lap <= s1)
				if not in_range:
					prev_v = Vector2.INF
					continue
				var v2: Vector2 = Vector2(loop[j2].x - pole.x, loop[j2].z - pole.z)
				if prev_v != Vector2.INF and v2.length() > 1e-3 and prev_v.length() > 1e-3:
					# (v1 x v2).y with y up = v1.z*v2.x - v1.x*v2.z
					swept += atan2(prev_v.y * v2.x - prev_v.x * v2.y, prev_v.dot(v2))
				prev_v = v2
			var left: bool = swept > 0.0
			row["swept_deg"] = snappedf(rad_to_deg(swept), 1.0)
			row["kept_left"] = left
			if left != (str(nd.get("side", "left")) == "left") and absf(rad_to_deg(swept)) > 45.0:
				probs.append({"kind": "flag wrong side", "text": "%s: the line winds %.0f deg round it (%s), race order says %s" % [label, rad_to_deg(swept), "left" if left else "right", str(nd.get("side"))], "at": _a(pole)})
		if not panels.has(slot):
			probs.append({"kind": "flag not active", "text": "%s has no pass panel in a race (node_s %.1f)" % [label, node_s[i] if i < node_s.size() else -1.0], "at": _a(pole)})
			flag_rows.append(row)
			continue
		var panel: Node3D = panels[slot]
		var pxf: Transform3D = panel.transform
		# The panel's box: unit quad scaled by (w, h) in its own x / y, crossed along its z.
		var hit_panel: bool = false
		var pn: Vector3 = pxf.basis.z.normalized()
		for j: int in range(1, loop.size()):
			var da2: float = (loop[j - 1] - pxf.origin).dot(pn)
			var db2: float = (loop[j] - pxf.origin).dot(pn)
			if (da2 < 0.0) == (db2 < 0.0):
				continue
			var hp: Vector3 = loop[j - 1].lerp(loop[j], da2 / (da2 - db2))
			var lp: Vector3 = pxf.affine_inverse() * hp
			var psz: Vector2 = panel.get("size")
			if absf(lp.x) <= psz.x * 0.5 and absf(lp.y) <= psz.y * 0.5:
				hit_panel = true
				break
		row["through_panel"] = hit_panel
		if not hit_panel:
			var top_y: float = pxf.origin.y + (panel.get("size") as Vector2).y * 0.5
			var line_y: float = loop[bi].y if bi >= 0 else 0.0
			probs.append({"kind": "flag not counted", "text": "%s: the line never flies through its pass panel (line %.2f m off the pole at %.2f m high, panel top %.2f m)" % [label, best, line_y, top_y], "at": _a(pole)})
		var outline: Variant = panel.get("outline")
		row["outline"] = outline != null and is_instance_valid(outline)
		if catalog.kind(gid) == "flag":
			if not _outline_lit(gid):
				probs.append({"kind": "flag not lit", "text": "%s: its cloth outline has no lit edge" % label, "at": _a(pole)})
			elif not bool(row["outline"]):
				probs.append({"kind": "flag not lit", "text": "%s: no cloth outline in the race" % label, "at": _a(pole)})
		flag_rows.append(row)
	# Marks in the order the line meets them, against the race order.
	var mark_s: Array = []
	for i: int in nodes.size():
		if str((nodes[i] as Dictionary).get("type")) == "mark" and i < node_s.size():
			mark_s.append([node_s[i], int((nodes[i] as Dictionary)["slot"])])
	res["flags"] = flag_rows
	flags.call("_clear")
	# ---- flags in no race order
	var used: Dictionary = {}
	for e: Variant in shown.get("route", []):
		if e is Dictionary:
			used[int((e as Dictionary).get("item", -1))] = true
	for e2: Variant in shown.get("run_up", []) if shown.get("run_up") is Array else []:
		if e2 is Dictionary:
			used[int((e2 as Dictionary).get("item", -1))] = true
	var loose: Array = []
	for i: int in items.size():
		var gid2: String = str((items[i] as Dictionary).get("gate"))
		if catalog.kind(gid2) == "flag" and not used.has(i):
			loose.append("%d %s" % [i, gid2])
	res["loose_flags"] = loose
	if not loose.is_empty():
		probs.append({"kind": "flag in no order", "text": "flags in no race order: %s" % ", ".join(loose)})
	return res


# The cloth outline texture of a flag model has pixels on its line.
func _outline_lit(gid: String) -> bool:
	if _outline_ok.has(gid):
		return _outline_ok[gid]
	var data: Dictionary = catalog.flag_outline(gid)
	var ok: bool = false
	if not data.is_empty():
		var tex: Texture2D = data["sdf"]
		var img: Image = tex.get_image() if tex != null else null
		var line: float = float(data["line"])
		if img != null:
			if img.is_compressed():
				img.decompress()
			for y: int in img.get_height():
				for x: int in img.get_width():
					var v: float = img.get_pixel(x, y).r
					if v > 0.0 and v <= line:
						ok = true
						break
				if ok:
					break
	_outline_ok[gid] = ok
	return ok

extends SceneTree
# Builder r5 (2026-12-22): headless replay of saved guide inputs (QA r4 fuzz states, zstd var text with "ctx" and
# "gates"), built with one or two guide scripts: per state the build time, the timed openings the closed line does not
# fly through (as test/line_qa/r5/probe_states.gd measures them) and a digest of the line, so a change can be checked
# for speed and for bit-identical output.
#   godot --headless --path test/checkproj -s tests/states_ab.gd -- <states dir> <out.json> <guideA> [<guideB>] [filter]
# guide paths: res://racemod/guide.gd or an absolute file path (loaded from source).

static func _missed(loop: PackedVector3Array, gates: Array, frac: float) -> Array:
	var out: Array = []
	var n: int = loop.size()
	for gi: int in gates.size():
		var g: Dictionary = gates[gi]
		var xf: Transform3D = g["xf"]
		var half: Vector2 = (g.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5 * frac
		var z: Vector3 = xf.basis.z.normalized()
		var x: Vector3 = xf.basis.x.normalized()
		var y: Vector3 = xf.basis.y.normalized()
		var either: bool = bool(g.get("either", false))
		var ok: bool = false
		for i: int in n:
			var a: Vector3 = loop[i]
			var b: Vector3 = loop[(i + 1) % n]
			var da: float = (a - xf.origin).dot(z)
			var db: float = (b - xf.origin).dot(z)
			var fwd: bool = da < 0.0 and db >= 0.0
			var back: bool = da >= 0.0 and db < 0.0
			if not fwd and not (either and back):
				continue
			var t: float = da / (da - db) if absf(da - db) > 1e-9 else 0.0
			var c: Vector3 = a.lerp(b, t) - xf.origin
			if absf(c.dot(x)) <= half.x and absf(c.dot(y)) <= half.y:
				ok = true
				break
		if not ok:
			out.append(int(g.get("slot", gi)))
	return out


# QA's opening check (tools/qa_line_openings.py): [slot, "through"/"skim", |z|, s] where the closed line crosses (or comes
# within SKIM of) a gate opening away from that gate's own crossings.
static func _openings(lp: PackedVector3Array, gates: Array, gate_s: PackedFloat32Array, hint: float) -> Array:
	var out: Array = []
	var n: int = lp.size()
	if n < 4 or gate_s.size() != gates.size():
		return out
	var S: PackedFloat64Array = PackedFloat64Array()
	S.resize(n)
	for i: int in range(1, n):
		S[i] = S[i - 1] + lp[i].distance_to(lp[i - 1])
	var lap: float = S[n - 1]
	var L: float = maxf(hint, 0.6)
	var skim: float = minf(maxf(L * 0.1, 0.08), 0.3)
	for gi: int in gates.size():
		var g: Dictionary = gates[gi]
		var xf: Transform3D = g["xf"]
		var o: Vector3 = xf.origin
		var ax: Vector3 = xf.basis.x
		var ay: Vector3 = xf.basis.y
		var az: Vector3 = xf.basis.z
		var hw: float = (g["size"] as Vector2).x / 2.0
		var hh: float = (g["size"] as Vector2).y / 2.0
		var own: Array = []
		for k: int in gates.size():
			if ((gates[k] as Dictionary)["xf"] as Transform3D).origin.distance_to(o) < 0.05:
				own.append(gate_s[k])
		var zs: PackedFloat64Array = PackedFloat64Array()
		zs.resize(n)
		var ins: PackedByteArray = PackedByteArray()
		ins.resize(n)
		var near_own: PackedByteArray = PackedByteArray()
		near_own.resize(n)
		for i: int in n:
			var q: Vector3 = lp[i] - o
			zs[i] = q.dot(az)
			ins[i] = 1 if absf(q.dot(ax)) <= hw + 0.1 and absf(q.dot(ay)) <= hh + 0.1 else 0
			for gs0: Variant in own:
				var dd: float = absf(fposmod(S[i] - float(gs0) + lap / 2.0, lap) - lap / 2.0)
				if dd < maxf(0.35 * L, 0.3) + 0.2:
					near_own[i] = 1
		var crossed: PackedByteArray = PackedByteArray()
		crossed.resize(n)
		for i: int in n - 1:
			if signf(zs[i]) != signf(zs[i + 1]) and ins[i] == 1 and ins[i + 1] == 1:
				crossed[i] = 1
				if near_own[i] == 0:
					out.append([int(g.get("slot", gi)), "through", 0.0, snappedf(S[i], 0.1)])
		var i2: int = 0
		while i2 < n:
			if ins[i2] == 1 and absf(zs[i2]) < skim and near_own[i2] == 0:
				var j: int = i2
				while j + 1 < n and ins[j + 1] == 1 and absf(zs[j + 1]) < skim and near_own[j + 1] == 0:
					j += 1
				var any_cross: bool = false
				for c: int in range(maxi(i2 - 3, 0), mini(j + 3, n)):
					if crossed[c] == 1:
						any_cross = true
				if not any_cross:
					var kmin: int = i2
					for c2: int in range(i2, j + 1):
						if absf(zs[c2]) < absf(zs[kmin]):
							kmin = c2
					out.append([int(g.get("slot", gi)), "skim", snappedf(absf(zs[kmin]), 0.001), snappedf(S[kmin], 0.1)])
				i2 = j + 1
			else:
				i2 += 1
	return out


const _AI = preload("res://racemod/ai_run.gd")


func _script(path: String) -> Script:
	if path.begins_with("res://"):
		return load(path)
	var s: GDScript = GDScript.new()
	s.source_code = FileAccess.get_file_as_string(path)
	if s.reload() != OK:
		print("FAIL reload ", path)
		return null
	return s


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var dir: String = args[0]
	var out_path: String = args[1]
	var scripts: Array = []
	var names: Array = []
	var filt: String = ""
	for k: int in range(2, args.size()):
		if args[k].ends_with(".gd"):
			scripts.append(_script(args[k]))
			names.append(String.chr(65 + names.size()))
		else:
			filt = args[k]
	var files: PackedStringArray = DirAccess.get_files_at(dir)
	var rows: Array = []
	var tot: Dictionary = {}
	var t0: int = Time.get_ticks_msec()
	for fn: String in files:
		if filt != "" and not fn.contains(filt):
			continue
		var f: FileAccess = FileAccess.open_compressed(dir.path_join(fn), FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			continue
		var rec: Variant = str_to_var(f.get_as_text())
		f.close()
		if not (rec is Dictionary):
			continue
		var r: Dictionary = rec
		if bool(r.get("curve", false)):
			tot["curve_skipped"] = int(tot.get("curve_skipped", 0)) + 1
			continue
		var ctx: Dictionary = r["ctx"]
		var gates: Array = r["gates"]
		var row: Dictionary = {"file": fn}
		for w: int in scripts.size():
			var g: Node3D = (scripts[w] as Script).new()
			g.set("measure_only", true)
			var t: int = Time.get_ticks_usec()
			g.call("build", ctx["spawn"], ctx["spawn_dir"], ctx["nodes"], ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"])
			var ms: float = float(Time.get_ticks_usec() - t) / 1000.0
			var lp: PackedVector3Array = g.get("loop_points")
			var nm: String = names[w]
			row[nm + "_ms"] = ms
			row[nm + "_miss"] = _missed(lp, gates, 1.0)
			row[nm + "_hash"] = var_to_str(lp).hash()
			row[nm + "_n"] = lp.size()
			var kk: float = float((scripts[0] as Script).call("_kink_score", lp, float(ctx["hint"]), 0.1)) if lp.size() > 8 else 0.0
			row[nm + "_kink"] = kk
			var ev: Array = _openings(lp, gates, g.get("gate_s"), float(ctx["hint"]))
			row[nm + "_open"] = ev
			row[nm + "_gs"] = Array(g.get("gate_s"))
			row[nm + "_lap"] = float(g.get("lap_length"))
			tot[nm + "_through"] = int(tot.get(nm + "_through", 0)) + ev.filter(func(e: Array) -> bool: return e[1] == "through").size()
			tot[nm + "_skim"] = int(tot.get(nm + "_skim", 0)) + ev.filter(func(e: Array) -> bool: return e[1] == "skim").size()
			tot[nm + "_kink"] = float(tot.get(nm + "_kink", 0.0)) + kk
			# QA-style score (ai_run.line_score without the level's physics) and its counts.
			var ns: PackedFloat32Array = g.get("node_s")
			if lp.size() > 8 and ns.size() == (ctx["nodes"] as Array).size():
				var sctx: Dictionary = _AI.score_context(ctx["nodes"], float(ctx["hint"]), float(ctx["floor"]), float(ctx.get("ceiling", INF)), INF, g.get("gate_s"), ns, float(g.get("lap_length")))
				var sc: Dictionary = _AI.line_score(lp, ns, sctx, {})
				row[nm + "_score"] = sc["score"]
				row[nm + "_counts"] = sc["counts"]
				tot[nm + "_score"] = float(tot.get(nm + "_score", 0.0)) + float(sc["score"])
				tot[nm + "_loops"] = int(tot.get(nm + "_loops", 0)) + int((sc["counts"] as Dictionary).get("loop", 0))
			g.free()
			tot[nm + "_ms"] = float(tot.get(nm + "_ms", 0.0)) + ms
			tot[nm + "_ms_max"] = maxf(float(tot.get(nm + "_ms_max", 0.0)), ms)
			tot[nm + "_over300"] = int(tot.get(nm + "_over300", 0)) + (1 if ms > 300.0 else 0)
			tot[nm + "_miss_gates"] = int(tot.get(nm + "_miss_gates", 0)) + (row[nm + "_miss"] as Array).size()
		if scripts.size() > 1:
			if int(row["A_hash"]) != int(row["B_hash"]):
				tot["differ"] = int(tot.get("differ", 0)) + 1
			if (row["A_miss"] as Array).size() != (row["B_miss"] as Array).size():
				tot["miss_differ"] = int(tot.get("miss_differ", 0)) + 1
		row["slots"] = gates.map(func(x: Dictionary) -> int: return int(x.get("slot", -1)))
		rows.append(row)
		tot["states"] = int(tot.get("states", 0)) + 1
	tot["wall_s"] = (Time.get_ticks_msec() - t0) / 1000.0
	print("TOTAL ", JSON.stringify(tot))
	for sc: Variant in scripts:
		var pr: Variant = (sc as Script).get("PROF")
		if pr is Dictionary:
			var keys: Array = (pr as Dictionary).keys()
			keys.sort()
			for k: Variant in keys:
				print("PROF %-16s %8.0f ms" % [str(k), float(pr[k]) / 1000.0])
	var fo: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	fo.store_string(JSON.stringify({"tot": tot, "rows": rows}))
	fo.close()
	quit()

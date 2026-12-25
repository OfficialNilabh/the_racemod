extends SceneTree
# Builder r5: builds one saved guide input (zstd var text, see states_ab.gd) and writes JSON for Python analysis:
# nodes (type, pos, dir, side, orbit, slot, size, xf), gates, frames (gate boxes), loop points, gate_s, node_s, warnings.
#   godot --headless --path test/checkproj -s tests/dump_build.gd -- <ctx.txt> <out.json> [guide.gd]

static func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func _xf(x: Transform3D) -> Dictionary:
	return {"o": _v(x.origin), "x": _v(x.basis.x), "y": _v(x.basis.y), "z": _v(x.basis.z)}


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var f: FileAccess = FileAccess.open_compressed(args[0], FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var rec: Dictionary = str_to_var(f.get_as_text())
	f.close()
	var ctx: Dictionary = rec["ctx"]
	var path: String = args[2] if args.size() > 2 else "res://racemod/guide.gd"
	var scr: Script
	if path.begins_with("res://"):
		scr = load(path)
	else:
		var gs: GDScript = GDScript.new()
		gs.source_code = FileAccess.get_file_as_string(path)
		gs.reload()
		scr = gs
	var g: Node3D = scr.new()
	g.set("measure_only", true)
	var t: int = Time.get_ticks_usec()
	g.call("build", ctx["spawn"], ctx["spawn_dir"], ctx["nodes"], ctx["hint"], ctx["floor"], ctx["ceiling"], ctx["tops"], ctx["frames"], ctx["run_up"])
	var ms: float = float(Time.get_ticks_usec() - t) / 1000.0
	var nodes: Array = []
	for nd: Dictionary in ctx["nodes"]:
		var o: Dictionary = {}
		for k: Variant in nd:
			var v: Variant = nd[k]
			if v is Vector3:
				o[k] = _v(v)
			elif v is Vector2:
				o[k] = [v.x, v.y]
			elif v is Transform3D:
				o[k] = _xf(v)
			elif v is String or v is bool or v is int or v is float:
				o[k] = v
		nodes.append(o)
	var gates: Array = []
	for gd: Dictionary in rec["gates"]:
		gates.append({"xf": _xf(gd["xf"]), "size": [(gd["size"] as Vector2).x, (gd["size"] as Vector2).y], "slot": gd.get("slot", -1), "either": gd.get("either", false)})
	var frames: Array = []
	for fr: Dictionary in ctx["frames"]:
		if fr.has("pole"):
			frames.append({"pole": _v(fr["pole"]), "radius": fr.get("radius", 0.0), "top": fr.get("top", 0.0)})
		elif fr.has("xf"):
			var b: AABB = fr["box"]
			frames.append({"xf": _xf(fr["xf"]), "box": [_v(b.position), _v(b.end)], "holes": fr.get("holes", [])})
	var lp: Array = []
	for p: Vector3 in g.get("loop_points"):
		lp.append(_v(p))
	var out: Dictionary = {"label": rec.get("label", ""), "hint": ctx["hint"], "ms": ms, "nodes": nodes, "gates": gates, "frames": frames,
		"lap": lp, "gate_s": Array(g.get("gate_s")), "node_s": Array(g.get("node_s")), "warnings": g.get("warnings")}
	var fo: FileAccess = FileAccess.open(args[1], FileAccess.WRITE)
	fo.store_string(JSON.stringify(out))
	fo.close()
	g.free()
	print("built %.0f ms, %d points" % [ms, lp.size()])
	quit()

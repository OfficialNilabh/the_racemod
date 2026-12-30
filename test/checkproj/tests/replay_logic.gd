extends SceneTree
# replay.gd without the game: many short runs one after another (the owner starts again every few seconds), finishes that
# carry on, a section; the state at any moment against a plain event-by-event simulation; the races in a replay file
# written and read back; the gate sounds put into a sound file.
const Replay = preload("res://racemod/replay.gd")
const Tracks = preload("res://racemod/tracks.gd")


class FakeTracks extends RefCounted:
	var prefs: Dictionary = {}
	func lap_free(id: String) -> String: return Tracks.lap_free(id)
	func base_id(id: String) -> String: return Tracks.base_id(id)
	func get_track(id: String) -> Dictionary: return {"id": id, "zone": "large", "laps": 3, "items": [], "route": []}
	func layout_hash(t: Dictionary) -> String: return JSON.stringify(t).md5_text()
	func _file_form(t: Dictionary) -> Dictionary: return t.duplicate(true)
	func best_ms(_id: String) -> int: return 0


class FakeMain extends Node:
	var tracks: RefCounted = FakeTracks.new()


class FakeLaps extends Node:
	var data: Dictionary = {}
	func flown() -> Dictionary: return data
	func _replay_node() -> Node: return null


class FakeRec extends RefCounted:
	var count: int = 0
	var times: PackedFloat64Array = []
	var unix: PackedFloat64Array = []
	var positions: PackedVector3Array = []
	var cuts: PackedByteArray = []
	func index_at(t: float) -> int: return clampi(times.bsearch(t, false) - 1, 0, count - 1)


class FakeNode extends Node:
	var _shown_file: String = ""


var bad: int = 0


func check(ok: bool, text: String) -> void:
	if not ok:
		bad += 1
		if bad < 25:
			print("BAD  ", text)


func _init() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var t0: float = 1798650000.0
	var runs: Array = []
	var loads: Array = []
	var events: Array = []                       # [unix, kind, data] in order
	var now: float = t0
	for race: int in 6:
		var section: bool = race == 3
		var g: int = [5, 9, 1 + 2, 4, 6, 2][race]
		var laps_n: int = [3, 1, 3, 1, 1, 3][race]
		var id: String = "own_%d%s" % [race, ["", "~1lap", "~mirror~3laps", "#section", "", ""][race]]
		var ready: Dictionary = {"track": id, "start": now, "stop": INF}
		if section:
			ready["from"] = 2
			ready["to"] = 5
		events.append([now, "load", ready])
		loads.append(ready)
		var carry_from: float = -1.0
		for k: int in 14:
			var run: Dictionary = {"track": id, "name": "n", "gates": g, "laps": laps_n, "from": 2 if section else 0, "carry": carry_from >= 0.0, "vehicle": "v", "ranked": k % 2 == 0,
					"best": [0, 900, 1800] if k % 3 else [], "pb": 5000 if k else 0, "passes": []}
			var passes: Array = run["passes"]
			if carry_from >= 0.0:
				run["start"] = carry_from
				passes.append(0)
			else:
				now += rng.randf_range(0.5, 4.0)          # waiting on the pad
				run["start"] = now
				passes.append(rng.randi_range(0, 2))
			events.append([run["start"], "run", run])
			var want: int = g if section else g * laps_n + 1
			var stop_after: int = want if rng.randf() < 0.45 else rng.randi_range(1, want)
			var ms: int = passes[0]
			while passes.size() < stop_after:
				ms += rng.randi_range(120, 2600)
				passes.append(ms)
			if passes.size() == want:
				run["end"] = "finish"
				run["stop"] = float(run["start"]) + float(ms) / 1000.0
				carry_from = -1.0 if section else run["stop"]
				now = float(run["stop"]) + (0.7 if section else 0.0)
			else:
				run["end"] = "reset"
				run["stop"] = float(run["start"]) + float(ms) / 1000.0 + rng.randf_range(0.05, 3.0)
				carry_from = -1.0
				now = run["stop"]
			run["assisted"] = false
			events.append([run["stop"], "end", run])
			runs.append(run)
		ready["stop"] = now + 1.0
		events.append([now + 1.0, "unload", ready])
		now += 3.0
	var rec: FakeRec = FakeRec.new()
	var tt: float = 0.0
	var u: float = t0 + 5.0
	while u < now:
		rec.times.append(tt)
		rec.unix.append(u)
		rec.positions.append(Vector3.ZERO)
		rec.cuts.append(0)
		tt += 0.008
		u += 0.008
	rec.count = rec.times.size()
	var fake_main: FakeMain = FakeMain.new()
	var fake_laps: FakeLaps = FakeLaps.new()
	fake_laps.data = {"runs": runs, "loads": loads}
	var rp: Node = Replay.new()
	rp.main = fake_main
	rp.laps = fake_laps
	var node: FakeNode = FakeNode.new()
	rp._node = node
	rp._bind(rec)
	print("runs %d, loads %d, sounds %d" % [rp._runs.size(), rp._loads.size(), rp._sounds.size()])
	var n: int = compare(rp, runs, loads, rec, rng)
	# --- through a file
	var path: String = OS.get_user_data_dir().path_join("replay_logic.zonereplay")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	var body: PackedByteArray = PackedByteArray()
	body.resize(5000)
	for i: int in body.size():
		body[i] = rng.randi() & 255
	body[0] = 1
	body.encode_u32(13, body.size())
	f.store_buffer(body)
	f.close()
	check(rp.read_file(path).is_empty(), "a plain file has no races")
	rp.append_to_file(path)
	var size1: int = FileAccess.get_file_as_bytes(path).size()
	rp.append_to_file(path)
	check(size1 == FileAccess.get_file_as_bytes(path).size(), "appended once only")
	check(FileAccess.get_file_as_bytes(path).slice(0, body.size()) == body, "the game's part is untouched")
	print("file: %d bytes of races for %d runs" % [size1 - body.size(), rp._runs.size()])
	node._shown_file = path
	rp._bind(rec)
	check(rp._runs.size() > 50 and rp._loads.size() == loads.size(), "races read back: %d runs, %d loads" % [rp._runs.size(), rp._loads.size()])
	n += compare(rp, runs, loads, rec, rng)
	# broken files: cut short, flipped bytes, nonsense values
	var whole: PackedByteArray = FileAccess.get_file_as_bytes(path)
	for i: int in 300:
		var broken: PackedByteArray = whole.duplicate()
		if i % 3 == 0:
			broken.resize(rng.randi_range(10, whole.size() - 1))
		else:
			for k: int in 1 + i % 4:
				broken[rng.randi_range(0 if i % 3 == 1 else body.size(), whole.size() - 1)] = rng.randi() & 255
		var bf: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		bf.store_buffer(broken)
		bf.close()
		rp.read_file(path)
	for junk: Variant in [{"v": 1.0, "runs": 5, "loads": "x"}, {"v": 1.0, "runs": [1, null, {}, {"track": "a", "start": 1.0, "stop": NAN, "passes": [], "gates": 1.0, "laps": 1.0}],
			"loads": [null, {"track": "a"}, {"track": "a", "start": 1.0, "stop": 2.0, "n": 1e300}], "tracks": {}},
			{"v": 1.0, "runs": [{"track": "a", "start": 1.0, "stop": 2.0, "passes": [3.0, 1.0], "gates": 1.0, "laps": 1.0}], "loads": [], "tracks": [3]}]:
		var out: Dictionary = rp._checked(junk)
		check((out.get("runs", []) as Array).is_empty(), "junk run let through")
	DirAccess.remove_absolute(path)
	# --- sound
	var wav: String = OS.get_user_data_dir().path_join("replay_logic.wav")
	var w: FileAccess = FileAccess.open(wav, FileAccess.WRITE)
	var silent: PackedByteArray = PackedByteArray()
	silent.resize(44 + 48000 * 4 * 3)
	w.store_buffer(silent)
	w.close()
	var tone: AudioStreamWAV = AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 44100
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(44100 * 2 / 5)
	for i: int in pcm.size() / 2:
		pcm.encode_s16(i * 2, int(12000.0 * sin(TAU * 1000.0 * float(i) / 44100.0)))
	tone.data = pcm
	var first: Thread = Thread.new()
	first.start(func() -> int: OS.delay_msec(50); return OK)
	var second: Thread = Thread.new()
	second.start(Replay._mix.bind(first, wav, [false], [[1.0, tone, 1.0], [2.0, tone, 1.35]]))
	check(second.wait_to_finish() == OK, "mix")
	var got: PackedByteArray = FileAccess.get_file_as_bytes(wav)
	check(got.size() == silent.size(), "sound file keeps its length")
	for test: Array in [[1.0, 1000.0, 0.2], [2.0, 1350.0, 0.148]]:
		var start: int = -1
		var last: int = -1
		var ups: int = 0
		var before: int = 0
		var peak: int = 0
		for i: int in range(int((test[0] - 0.3) * 48000.0), int((test[0] + 0.6) * 48000.0)):
			var v: int = got.decode_s16(44 + i * 4)
			peak = maxi(peak, absi(v))
			if absi(v) > 500:
				start = i if start < 0 else start
				last = i
			if before <= 0 and v > 0:
				ups += 1
			before = v
		var length: float = float(last - start) / 48000.0
		print("tone at %.4f s, %.3f s long, %.0f Hz, peak %d" % [float(start) / 48000.0, length, float(ups) / maxf(length, 0.001), peak])
		check(absf(float(start) / 48000.0 - test[0]) < 0.005 and absf(length - test[2]) < 0.01 and absf(float(ups) / maxf(length, 0.001) - test[1]) < test[1] * 0.03, "tone %s" % str(test))
	DirAccess.remove_absolute(wav)
	print("%d moments compared, %d bad" % [n, bad])
	for x: Node in [rp, node, fake_main, fake_laps]:
		x.free()
	quit(1 if bad else 0)


func compare(rp: Node, runs: Array, loads: Array, rec: FakeRec, rng: RandomNumberGenerator) -> int:
	for i: int in 6000:
		var k: int = rng.randi_range(0, rec.count - 2)
		var u: float = rec.unix[k] + rng.randf_range(0.0, 0.0079)
		var st: Dictionary = rp._work_out(rp._unix_at(rec.times[k] + (u - rec.unix[k])))
		# plain simulation
		var track: String = ""
		var next: int = 0
		var passed: int = 0
		var lap: int = 0
		var edge: bool = false
		for l: Dictionary in loads:
			edge = edge or absf(u - float(l["start"])) < 0.002 or absf(u - float(l["stop"])) < 0.002
			if u >= float(l["start"]) and u <= float(l["stop"]):
				track = l["track"]
				next = int(l.get("from", 0))
		for r: Dictionary in runs:
			edge = edge or absf(u - float(r["start"])) < 0.002 or absf(u - float(r["stop"])) < 0.002
			if u >= float(r["start"]) and u < float(r["stop"]):
				var g: int = r["gates"]
				passed = 0
				next = 0
				lap = 0
				for p: int in r["passes"]:
					var at: float = float(r["start"]) + float(p) / 1000.0
					edge = edge or absf(at - u) < 0.002
					if at <= u:
						passed += 1
						if next == 0:
							lap += 1
						next = (next + 1) % g
				next += int(r["from"])
		if edge:
			continue
		check(str(st["track"]) == track, "track at %.3f: %s, wanted %s" % [u, st["track"], track])
		check(int(st["next"]) == next and int(st["passed"]) == passed, "next at %.3f: %d/%d, wanted %d/%d (%s)" % [u, st["next"], st["passed"], next, passed, track])
		if passed > 0:
			check(int(st["lap"]) == lap, "lap at %.3f: %d, wanted %d (%s)" % [u, st["lap"], lap, track])
	return 6000

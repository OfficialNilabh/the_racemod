extends RefCounted
# The race sets: the same pieces in nine colours, two print styles and with their colours swapped (owner 2026-12-23: "keep
# this and also do this", "2 styles", "should be easy to switch in the selector to reduce clutter and color and style
# spam"). A piece's ID says it all: Z<colour key><piece>[2 = second style], swapped pieces have their own piece code
# (G gate <-> S start gate, X feather flag <-> XI ...). The pink 7x6 gate and its stack module are the kit's C02 / C02S.

# key, name, colour of the cloth (build/cloth/prints.py INK)
const COLORS: Array = [
	["P", "Pink", Color8(255, 26, 148)], ["C", "Cyan", Color8(0, 190, 255)], ["W", "White", Color8(247, 247, 243)],
	["R", "Red", Color8(240, 22, 44)], ["N", "Violet", Color8(116, 38, 255)], ["K", "Black", Color8(17, 15, 32)],
	["Y", "Yellow", Color8(255, 212, 0)], ["O", "Orange", Color8(255, 90, 0)], ["L", "Lime", Color8(180, 255, 0)]]
const STYLES: Array = [[1, "Chequers"], [2, "Steps"]]
const SWAP: Dictionary = {"G": "S", "Q": "QS", "B": "BS", "W": "WS", "X": "XI", "XT": "XTI", "F": "FI", "FT": "FTI", "N": "NI"}
# Pieces that come in the second style too: every gate with banners on straight pipes.
const STYLED: Array = ["G", "S", "M", "T", "TM", "Q", "QS", "QM", "B", "BS", "W", "WS", "WE"]
const PIECES: Array = ["G", "S", "M", "T", "TM", "Q", "QS", "QM", "B", "BS", "W", "WS", "WE", "P", "D", "A", "H", "L",
		"X", "XT", "XI", "XTI", "F", "FT", "FI", "FTI", "N", "NI"]
# The kit's own single-colour models of pieces the sets have in every colour: left out of the lists, still found by search.
const SAME_AS: Dictionary = {"C01": "Q", "C01S": "Q", "C02": "G", "C02S": "G", "C05a": "Q", "C05b": "G", "C06a": "Q", "C06b": "G",
		"C07": "D", "C08": "L", "C09": "H", "C20b": "A", "C13a": "X", "C13c": "F", "A13": "N", "A01b": "P", "B01": "B",
		"A01d": "W", "A01e": "W"}


static func parse(gid: String) -> Dictionary:
	if gid == "C02":
		return {"key": "P", "piece": "G", "style": 1}
	if gid == "C02S":
		return {"key": "P", "piece": "M", "style": 1}
	if gid.length() < 3 or not gid.begins_with("Z") or color_index(gid[1]) < 0:
		return {}
	var piece: String = gid.substr(2)
	var style: int = 1
	if piece.ends_with("2"):
		style = 2
		piece = piece.substr(0, piece.length() - 1)
	return {"key": gid[1], "piece": piece, "style": style} if PIECES.has(piece) else {}


static func make_id(key: String, piece: String, style: int = 1) -> String:
	if style == 2 and STYLED.has(piece):
		return "Z%s%s2" % [key, piece]
	if key == "P" and piece == "G":
		return "C02"
	if key == "P" and piece == "M":
		return "C02S"
	return "Z%s%s" % [key, piece]


static func color_index(key: String) -> int:
	for i: int in COLORS.size():
		if str(COLORS[i][0]) == key:
			return i
	return -1


static func is_swapped(piece: String) -> bool:
	return SWAP.values().has(piece)


static func can_swap(piece: String) -> bool:
	return SWAP.has(piece) or SWAP.values().has(piece)


static func swapped(piece: String, on: bool) -> String:
	if on:
		return str(SWAP.get(piece, piece))
	var normal: Variant = SWAP.find_key(piece)
	return str(normal) if normal != null else piece


# The same piece in another colour (key), style (1, 2) or with its colours swapped (0, 1); "" / 0 / -1 keeps what it is.
# A piece that does not come in the second style keeps the first. The same ID back when there is no such piece.
static func variant(gates: Dictionary, gid: String, key: String = "", style: int = 0, swap: int = -1) -> String:
	var p: Dictionary = parse(gid)
	if p.is_empty():
		return gid
	var piece: String = str(p["piece"]) if swap < 0 else swapped(str(p["piece"]), swap == 1)
	var k: String = key if key != "" else str(p["key"])
	var st: int = style if style > 0 else int(p["style"])
	for id: String in [make_id(k, piece, st), make_id(k, piece, 1)]:
		if gates.has(id):
			return id
	return gid


# The sets the editor works with, per drone class: every colour in the first style, then every colour in the second.
static func build() -> Dictionary:
	var out: Dictionary = {"5inch": [], "micro": [], "whoop": []}
	for style: int in [1, 2]:
		for c: Array in COLORS:
			var k: String = str(c[0])
			var id: Callable = func(piece: String) -> String: return make_id(k, piece, style)
			var base: Dictionary = {"key": k, "style": style, "name": str(c[1]), "color": c[2]}
			var sprint: Array = [[id.call("Q"), "5x5 gate"], [id.call("QS"), "5x5 start gate"]]
			var sprint_module: Dictionary = {id.call("Q"): id.call("QM"), id.call("QS"): id.call("QM")}
			var big: Dictionary = base.duplicate()
			big.merge({"start": id.call("S"), "gate": id.call("G"), "module": id.call("M"), "dive": id.call("D"), "arch": id.call("A"),
					"hurdle": id.call("H"), "launch": id.call("L"), "more": sprint, "module_of": sprint_module.merged({id.call("T"): id.call("TM")}),
					"flags": ["X", "XT", "XI", "XTI", "F", "FT", "FI", "FTI"].map(id)})
			out["5inch"].append(big)
			var court: Dictionary = base.duplicate()
			court.merge({"start": id.call("BS"), "gate": id.call("B"), "module": "", "more": sprint, "module_of": sprint_module, "flags": ["N", "NI"].map(id)})
			out["micro"].append(court)
			var room: Dictionary = base.duplicate()
			room.merge({"start": id.call("WS"), "gate": id.call("W"), "module": "", "more": [[id.call("P"), "Pop-up square"]], "flags": ["N", "NI"].map(id)})
			out["whoop"].append(room)
	# The plain kits stay last, for when the set pieces are missing.
	out["micro"].append({"key": "", "style": 1, "name": "Micro", "color": Color(0.93, 0.94, 0.96), "start": "B01", "gate": "B01", "module": "", "flags": ["A13"]})
	out["whoop"].append({"key": "", "style": 1, "name": "Whoop", "color": Color(0.298, 0.824, 0.961), "start": "A01d", "gate": "A01d", "module": "", "flags": ["A13"]})
	return out


# Every piece of the sets -> its set (a piece of several sets: the first, as the 5x5 gate of the 5 inch and the 3 inch sets).
static func index(sets: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for cls: String in sets:
		for s: Dictionary in sets[cls]:
			var ids: Array = []
			for part: String in ["start", "gate", "module", "dive", "arch", "hurdle", "launch"]:
				ids.append(str(s.get(part, "")))
			for more: Array in s.get("more", []):
				ids.append(str(more[0]))
			ids.append_array((s.get("module_of", {}) as Dictionary).keys())
			ids.append_array((s.get("module_of", {}) as Dictionary).values())
			ids.append_array(s.get("flags", []))
			for id: String in ids:
				if id != "" and not out.has(id):
					out[id] = s
	return out


# A 7x6 gate or its stack module -> its lift tower version.
static func towers() -> Dictionary:
	var out: Dictionary = {}
	for style: int in [1, 2]:
		for c: Array in COLORS:
			out[make_id(str(c[0]), "G", style)] = make_id(str(c[0]), "T", style)
			out[make_id(str(c[0]), "M", style)] = make_id(str(c[0]), "TM", style)
	return out


# A gate with no stack module of its own that becomes another model when a gate is added on top of it.
static func top_upgrades() -> Dictionary:
	var out: Dictionary = {"A01d": "A01e"}
	for style: int in [1, 2]:
		for c: Array in COLORS:
			out[make_id(str(c[0]), "W", style)] = make_id(str(c[0]), "WE", style)
	return out

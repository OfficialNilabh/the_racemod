extends SceneTree
func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	var n: int = 40
	var env := PackedFloat32Array(); env.resize(n)
	var base := PackedFloat32Array(); base.resize(n)
	var seg := PackedInt32Array(); seg.resize(n)
	for i in n:
		base[i] = 1.0
		seg[i] = 0
	seg[0] = -1
	for i in range(8, 11): env[i] = 2.0
	for i in range(18, 21): env[i] = 2.2
	for i in range(30, 34): base[i] = 3.0
	var out: PackedFloat32Array = G._fill_height(env, base, 12, true, seg)
	var row: String = ""
	for i in n: row += "%.1f " % (base[i] + out[i])
	print(row)
	quit()

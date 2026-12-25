extends SceneTree
# Every arm set on a cube lattice node (all 63 non-empty subsets of the six axes) must match exactly one joint class
# of course.gd under some cube turn, and the turned class arms must equal the set.
func _init() -> void:
	var C: GDScript = load("res://racemod/course.gd")
	var arms_all: Array = [Vector3i(1,0,0), Vector3i(-1,0,0), Vector3i(0,1,0), Vector3i(0,-1,0), Vector3i(0,0,1), Vector3i(0,0,-1)]
	var turns: Array = C._cube_turns()
	print("turns ", turns.size())
	var bad: int = 0
	var counts: Dictionary = {}
	for mask: int in range(1, 64):
		var want: Array = []
		for b: int in 6:
			if mask & (1 << b):
				want.append(arms_all[b])
		var hit: int = -1
		for c: int in C.JOINT_ARMS.size():
			if (C.JOINT_ARMS[c] as Array).size() != want.size():
				continue
			for r: Basis in turns:
				var ok: bool = true
				for arm: Vector3i in C.JOINT_ARMS[c]:
					var t: Vector3 = r * Vector3(arm)
					if not want.has(Vector3i(roundi(t.x), roundi(t.y), roundi(t.z))):
						ok = false
						break
				if ok:
					hit = c
					break
			if hit >= 0:
				break
		if hit < 0:
			bad += 1
			print("NO CLASS ", want)
		counts[hit] = int(counts.get(hit, 0)) + 1
	print("classes ", counts, " unmatched ", bad)
	quit()

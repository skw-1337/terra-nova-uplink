# Offline test of the pickup dropship kept out of the ground (viewer.gd ship_lift, branch v56-dropship2), without the
# game, the bridge or a window. The ground is TNData.height_at's planes over triangles (1-unit cells, 4 outside the
# middle 512): ship_lift now takes the exact highest ground under the turned foot (corners, cell vertices inside, edge
# crossings of the cells' sides and diagonals). Checked against a brute force over the foot every 0.02:
#  1. a crest one cell wide between 055201d's 3 x 3 rows: the old sampling missed it, the new lift sees it;
#  2. flat ground lifts nothing, in the air or landed 0.133 in it (as the game draws it);
#  3. a ship flown as the game does (0.3 over the ground at its origin) across a crest, along and across it, turned 0 to
#     180 degrees, over rough ground and over the outside's 4-unit cells: never under the brute force, never over the
#     true highest point, and no jump (a 0.05 move changes it by at most twice the steepest slope x 0.05);
#  4. the dropship (foot[2] = 0) with its drawn bottom under the ground at its origin clears the crest (the residual
#     clip of the hidden rig, mission 12, 14/12/2026); types 8 to 14 keep their 0.133 in flat ground (SHIP_SINK).
#   godot --headless --audio-driver Dummy --path . --script res://live/test_ship_lift.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")
const TND = preload("res://scripts/tn_data.gd")

var checks := 0
var fails := 0
var done := false


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func grid(n: int, f: Callable) -> Dictionary:
	var h := PackedFloat32Array()
	h.resize(n * n)
	for y in n:
		for x in n:
			h[y * n + x] = f.call(x, y)
	return {"n": n, "h": h}


func world(detail: Callable, outer: Callable = Callable()) -> Dictionary:
	return {"detail": grid(64, detail), "outer": grid(64, outer) if outer.is_valid() else {}}


func old_lift(foot: Array, m: Dictionary, x: float, y: float, heading: float, oy: float) -> float:
	"""055201d's 3 x 3 sampling, for comparison"""
	var r: Rect2 = foot[1]
	var c := cos(-heading)
	var s := sin(-heading)
	var top := -INF
	for k in 9:
		var lx := r.position.x + r.size.x * 0.5 * float(k % 3)
		var lz := r.position.y + r.size.y * 0.5 * float(k / 3)
		top = maxf(top, TND.height_at(m, x + lx * c + lz * s, y - lx * s + lz * c))
	return maxf(0.0, top - maxf(oy + float(foot[0]), TND.height_at(m, x, y)))


func brute(foot: Array, m: Dictionary, x: float, y: float, heading: float, oy: float, step := 0.02) -> float:
	var r: Rect2 = foot[1]
	var c := cos(-heading)
	var s := sin(-heading)
	var top := -INF
	var lx := r.position.x
	while lx <= r.end.x + 1e-6:
		var lz := r.position.y
		while lz <= r.end.y + 1e-6:
			top = maxf(top, TND.height_at(m, x + lx * c + lz * s, y - lx * s + lz * c))
			lz += step
		lx += step
	var bottom := oy + float(foot[0])
	var sink: float = float(foot[2]) if foot.size() > 2 else INF
	return maxf(0.0, top - maxf(bottom, minf(TND.height_at(m, x, y), bottom + sink)))


# A run of the ship along a path: each point checked against the brute force (within slope x step: the brute force
# can only under-read) and the step from the last point (no jump).
func run(name: String, foot: Array, m: Dictionary, path: Array, slope: float, above := 0.3) -> void:
	var under := 0
	var over := 0
	var worst := 0.0
	var prev := -1.0
	var lifted := 0
	for p in path:
		var oy := TND.height_at(m, p.x, p.y) + above          # (the game: 0.2 to 0.4 over the ground at its origin)
		var l: float = Viewer.ship_lift(foot, m, p.x, p.y, p.z, oy)
		var b := brute(foot, m, p.x, p.y, p.z, oy)
		if l < b - 1e-4:
			under += 1
		if l > b + slope * 0.03 + 1e-4:
			over += 1
		if l > 0.0:
			lifted += 1
		if prev >= 0.0:
			worst = maxf(worst, absf(l - prev))
		prev = l
	check(under == 0 and over == 0, "%s: exact vs brute force over %d points (%d under, %d over; lifted at %d)" %
			[name, path.size(), under, over, lifted])
	check(worst <= 2.0 * slope * 0.05 + 1e-3, "%s: no jump (largest step %.4f, bound %.4f)" %
			[name, worst, 2.0 * slope * 0.05])


func _process(_delta: float) -> bool:
	if done:
		return false
	done = true
	if TestGuard.stop(self):
		return false
	var foot := [0.0, Rect2(-2.0, -2.0, 4.0, 4.0)]     # (bottom at the origin's height, a 4 x 4 foot)
	var crest := world(func(x, _y): return 2.0 if x == 20 else 0.0)
	# 1. the crest between the old rows (origin at x 18: old rows at 16, 18, 20... use 19: rows 17, 19, 21, crest 20)
	var o := old_lift(foot, crest, 19.0, 30.0, 0.0, 0.3)
	var nw: float = Viewer.ship_lift(foot, crest, 19.0, 30.0, 0.0, 0.3)
	check(o < 0.01, "old sampling missed the crest between its rows (%.3f)" % o)
	check(absf(nw - 1.7) < 1e-4, "exact lift sees it: the crest 2.0 over its bottom 0.3 (%.4f)" % nw)
	# 2. flat ground: nothing
	var flat := world(func(_x, _y): return 0.0)
	check(Viewer.ship_lift(foot, flat, 19.0, 30.0, 0.0, 0.3) == 0.0, "flat ground, in the air: no lift")
	check(Viewer.ship_lift([-0.133, foot[1]], flat, 19.0, 30.0, 0.0, 0.0) == 0.0,
			"landed on flat ground 0.133 in it: no lift (kept as the game draws it)")
	# 3. paths
	var across := []
	var x := 14.0
	while x <= 26.0:
		across.append(Vector3(x, 30.0, 0.0))
		x += 0.05
	run("across a crest", foot, crest, across, 2.0)
	var turned := []
	x = 14.0
	while x <= 26.0:
		turned.append(Vector3(x, 30.0 + 0.3 * x, deg_to_rad(37.0)))
		x += 0.05
	run("across a crest, turned 37 degrees", foot, crest, turned, 2.0)
	var turn := []
	for k in 181:
		turn.append(Vector3(18.6, 30.0, deg_to_rad(float(k))))
	run("turning over a crest's side", foot, crest, turn, 2.0)
	var rough := world(func(gx, gy): return 0.5 * sin(gx * 1.7) * cos(gy * 1.3) + (1.5 if (gx + gy) % 7 == 0 else 0.0))
	var wander := []
	for k in 240:
		var t := float(k) * 0.05
		wander.append(Vector3(20.0 + t, 22.0 + 0.6 * t + sin(t), t * 0.3))
	run("over rough ground, wandering and turning", foot, rough, wander, 3.0)
	# the outside's 4-unit cells (x < 0): a crest on grid column 40 is world x 4 * 40 - 256 = -96
	var outer := {"detail": grid(64, func(_x, _y): return 0.0), "outer": grid(64, func(gx, _y): return 3.0 if gx == 40 else 0.0)}
	var out_path := []
	x = -104.0
	while x <= -88.0:
		out_path.append(Vector3(x, -100.0, deg_to_rad(20.0)))
		x += 0.05
	run("outside, over a 4-unit cell crest", foot, outer, out_path, 0.75)
	# 4. a foot past SHIP_FOOT_GRID cells skips the lines (still corners): runs, never negative
	var big := [0.0, Rect2(-40.0, -40.0, 80.0, 80.0)]
	check(Viewer.ship_lift(big, crest, 20.0, 30.0, 0.0, 0.3) >= 0.0, "an 80-unit foot: runs")
	# 5. the dropship (foot[2] = 0): its drawn bottom under the ground at its origin (mission 12: z 0.075 over a crest,
	#    the bottom 0.425 under it). Floored at the origin's ground, its nose stayed in the crest; now it clears it.
	var ds := [0.0, foot[1], 0.0]
	var floored: float = Viewer.ship_lift(foot, crest, 19.0, 30.0, 0.0, -0.425)
	var cleared: float = Viewer.ship_lift(ds, crest, 19.0, 30.0, 0.0, -0.425)
	check(absf(floored - 2.0) < 1e-4, "no foot[2]: bottom floored at the origin's ground, 0.425 left in the crest (%.4f)" % floored)
	check(absf(cleared - 2.425) < 1e-4, "dropship: its bottom up to the crest (%.4f)" % cleared)
	check(absf(Viewer.ship_lift(ds, flat, 19.0, 30.0, 0.0, -0.3) - 0.3) < 1e-4, "dropship 0.3 into flat ground: up onto it")
	check(Viewer.ship_lift(ds, flat, 19.0, 30.0, 0.0, 0.3) == 0.0, "dropship over flat ground: no lift")
	var ships := [-0.133, foot[1], Viewer.SHIP_SINK]
	check(Viewer.ship_lift(ships, flat, 19.0, 30.0, 0.0, 0.0) == 0.0, "types 8 to 14 0.133 in flat ground: kept (SHIP_SINK)")
	check(absf(Viewer.ship_lift(ships, flat, 19.0, 30.0, 0.0, -0.3) - (0.3 - Viewer.SHIP_SINK + 0.133)) < 1e-4,
			"types 8 to 14 deeper than SHIP_SINK: up to it")
	run("dropship across a crest, bottom 0.2 under its origin's ground", ds, crest, across, 2.0, -0.3)
	run("dropship over rough ground, bottom 0.4 under", ds, rough, wander, 3.0, -0.4)
	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
	return false

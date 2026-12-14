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
#     clip of the hidden rig, mission 12, 14/12/2026); types 8 to 14 keep their 0.133 in flat ground (SHIP_SINK);
#  6. the exact lift over the hull (v564: the most of ground - hull over its faces looking down or sideways) against a
#     brute force over every face of the mesh every 0.02: a box, a slanted wedge, a thin keel as type 13's, over a
#     crest, rough ground, turning, the outside's 4-unit cells; flat ground unchanged;
#  7. landed on a uniform slope: a box's lowest corner exactly on the ground; a hull narrowing under its bottom quarter
#     no longer held above it; 8. the time of one lift over a dropship-sized hull;
#  9. an open model (v564 b): a wing of single faces looking up, its tip drooping to the ground (type 12's, MISS26
#     hidden rig 14/12/2026: its tip stayed 0.34 in a dune when only faces looking down or sideways were taken).
# 10. across the middle 512's sides (x or y = 0 and 512), where the ground steps between the two zones' grids: a hull
#     sliding and turning over them, flown level, against the brute force sampling both sides, and no jump (the lift
#     takes the higher side); on a step map made for it and on a map laid out as TNData's loader does (the outside
#     copying every 4th point of the middle, its column and row 192 its own).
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


# A hull from convex pieces, each 8 corners (the 4 of its bottom, then the 4 of its top, both in turn), faces turned
# outward as Godot has them (clockwise in front: (c - a) x (b - a) out of the piece)
func hull_mesh(pieces: Array) -> ArrayMesh:
	var v := PackedVector3Array()
	for pc: Array in pieces:
		var mid := Vector3.ZERO
		for q: Vector3 in pc:
			mid += q / 8.0
		for f: Array in [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
			for t: Array in [[f[0], f[1], f[2]], [f[0], f[2], f[3]]]:
				var a: Vector3 = pc[t[0]]
				var b: Vector3 = pc[t[1]]
				var c: Vector3 = pc[t[2]]
				if (c - a).cross(b - a).dot((a + b + c) / 3.0 - mid) < 0.0:
					var sw := b
					b = c
					c = sw
				v.append_array([a, b, c])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func box(lo: Vector3, hi: Vector3) -> Array:
	return [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
			Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]


func give_of(foot: Array, m: Dictionary, x: float, y: float, oy: float) -> float:
	var bottom := oy + float(foot[0])
	var sink: float = float(foot[2]) if foot.size() > 2 else INF
	return maxf(bottom, minf(TND.height_at(m, x, y), bottom + sink)) - bottom


# ground - hull at its most over every face of the mesh (all of them, not only those ship_lift keeps), each sampled
# every step at most (its corners and edges included)
func hull_most(mesh: Mesh, m: Dictionary, x: float, y: float, heading: float, oy: float, step := 0.02) -> float:
	var c := cos(-heading)
	var s := sin(-heading)
	var most := -INF
	var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for t in range(0, v.size(), 3):
		var a := v[t]
		var e1 := v[t + 1] - a
		var e2 := v[t + 2] - a
		var n := ceili(maxf(e1.length(), maxf(e2.length(), (e2 - e1).length())) / step)
		for i in n + 1:
			for j in n + 1 - i:
				var p := a + e1 * (float(i) / n) + e2 * (float(j) / n)
				most = maxf(most, TND.height_at(m, x + p.x * c + p.z * s, y - p.x * s + p.z * c) - (oy + p.y))
	return most


func hull_brute(foot: Array, mesh: Mesh, m: Dictionary, x: float, y: float, heading: float, oy: float) -> float:
	return maxf(0.0, hull_most(mesh, m, x, y, heading, oy) - give_of(foot, m, x, y, oy))


# A run of a hull along a path: every point for the jumps, one in `every` against the brute force over the mesh's
# faces (never under it; never over by more than (ground slope + the hull's own slant) x the step)
func run_hull(name: String, mesh: Mesh, sink: float, m: Dictionary, path: Array, slope: float, above := 0.3,
		slant := 0.0, every := 5, level := INF, seam_step := -1.0) -> void:
	var foot: Array = Viewer._foot_of(mesh, sink)
	var hv: PackedVector3Array = foot[3]["v"]
	var touched := false                                      # (seam_step: the hull reached a side of the middle 512)
	var entries := 0
	var entry_worst := 0.0
	var under := 0
	var over := 0
	var lifted := 0
	var tested := 0
	var worst := 0.0
	var gap := 0.0
	var prev := -1.0
	for k in path.size():
		var p: Vector3 = path[k]
		var oy := TND.height_at(m, p.x, p.y) + above if level == INF else level   # (level: flown at that height)
		var l: float = Viewer.ship_lift(foot, m, p.x, p.y, p.z, oy)
		if l > 0.0:
			lifted += 1
		var touches := seam_step >= 0.0 and touches_side(hv, p)
		if prev >= 0.0:
			if touches != touched:
				entries += 1
				entry_worst = maxf(entry_worst, absf(l - prev))
			else:
				worst = maxf(worst, absf(l - prev))
		prev = l
		touched = touches
		if k % every != 0:
			continue
		tested += 1
		var b := hull_brute(foot, mesh, m, p.x, p.y, p.z, oy)
		gap = maxf(gap, l - b)
		if l < b - 1e-4:
			under += 1
		if l > b + (slope + slant) * 0.02 + 1e-4:
			over += 1
	check(under == 0 and over == 0 and lifted > 0,
			"%s: exact vs brute force over the hull at %d points (%d under, %d over, most over %.4f; lifted at %d of %d)" %
			[name, tested, under, over, gap, lifted, path.size()])
	check(worst <= 2.0 * slope * 0.05 + 1e-3, "%s: no jump (largest step %.4f, bound %.4f)" %
			[name, worst, 2.0 * slope * 0.05])
	if seam_step >= 0.0:
		# reaching the step or leaving it: up or down by no more than the step itself
		check(entries > 0 and entry_worst <= seam_step + 2.0 * slope * 0.05 + 1e-3,
				"%s: onto and off the step %d times, by %.4f at most (the step %.4f)" % [name, entries, entry_worst, seam_step])


# Whether a hull (its corners hv, its origin and heading p) reaches across a side of the middle 512 (x or y = 0 or
# 512, the other between 0 and 512)
func touches_side(hv: PackedVector3Array, p: Vector3) -> bool:
	var c := cos(-p.z)
	var s := sin(-p.z)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for q in hv:
		var w := Vector2(p.x + q.x * c + q.z * s, p.y - q.x * s + q.z * c)
		lo = lo.min(w)
		hi = hi.max(w)
	for side: float in [0.0, 512.0]:
		if lo.x <= side and hi.x >= side and hi.y >= 0.0 and lo.y <= 512.0:
			return true
		if lo.y <= side and hi.y >= side and hi.x >= 0.0 and lo.x <= 512.0:
			return true
	return false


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
	# 6. the exact lift over the hull (v564): ground - hull at its most over the faces looking down or sideways
	var boxm := hull_mesh([box(Vector3(-1.0, 0.0, -0.8), Vector3(1.0, 0.8, 0.8))])
	var bf: Array = Viewer._foot_of(boxm, 0.0)
	var bh: Dictionary = bf[3]
	check(bh["v"].size() == 8 and bh["e"].size() == 2 * 18 and bh["f"].size() == 3 * 4,
			"a box's faces: 8 corners, 18 edges, its 2 bottom and 2 top faces inside (%d, %d, %d)" %
			[bh["v"].size(), bh["e"].size() / 2, bh["f"].size() / 3])
	check(Viewer.ship_lift(bf, flat, 19.0, 30.0, 0.0, 0.3) == 0.0, "hull over flat ground, in the air: no lift")
	check(Viewer.ship_lift(bf, flat, 19.0, 30.0, 0.0, 0.0) == 0.0, "dropship hull landed on flat ground: no lift")
	check(absf(Viewer.ship_lift(bf, flat, 19.0, 30.0, 0.0, -0.3) - 0.3) < 1e-6, "dropship hull 0.3 into flat ground: up onto it")
	var bs: Array = Viewer._foot_of(hull_mesh([box(Vector3(-1.0, -0.133, -0.8), Vector3(1.0, 0.8, 0.8))]), Viewer.SHIP_SINK)
	check(Viewer.ship_lift(bs, flat, 19.0, 30.0, 0.0, 0.0) == 0.0, "types 8 to 14 hull 0.133 in flat ground: kept (SHIP_SINK)")
	check(absf(Viewer.ship_lift(bs, flat, 19.0, 30.0, 0.0, -0.3) - (0.433 - Viewer.SHIP_SINK)) < 1e-6,
			"types 8 to 14 hull deeper than SHIP_SINK: up to it")
	var across_h := []
	x = 15.0
	while x <= 25.0:
		across_h.append(Vector3(x, 30.0, 0.0))
		x += 0.05
	run_hull("box hull across a crest", boxm, 0.0, crest, across_h, 2.0)
	run_hull("box hull across a crest, bottom 0.3 under", boxm, 0.0, crest, across_h, 2.0, -0.3)
	var turned_h := []
	x = 15.0
	while x <= 25.0:
		turned_h.append(Vector3(x, 30.0 + 0.3 * x, deg_to_rad(37.0)))
		x += 0.05
	run_hull("box hull across a crest, turned 37 degrees", boxm, Viewer.SHIP_SINK, crest, turned_h, 2.0)
	var turn_h := []
	for k in 181:
		turn_h.append(Vector3(19.0, 30.0, deg_to_rad(float(k))))
	run_hull("box hull turning over a crest's side", boxm, 0.0, crest, turn_h, 2.0)
	var wander_h := []
	for k in 200:
		var t := float(k) * 0.05
		wander_h.append(Vector3(20.0 + t, 22.0 + 0.6 * t + sin(t), t * 0.3))
	run_hull("box hull over rough ground, wandering and turning", boxm, 0.0, rough, wander_h, 3.0, -0.2)
	var out_h := []
	x = -101.0
	while x <= -91.0:
		out_h.append(Vector3(x, -100.0, deg_to_rad(20.0)))
		x += 0.05
	run_hull("box hull outside, over a 4-unit cell crest", boxm, 0.0, outer, out_h, 0.75)
	# a slanted hull: a wedge, its bottom from 0 to 0.5 high over its 2-unit length (a slant of 0.25)
	var wedge := hull_mesh([[Vector3(-1.0, 0.0, -0.8), Vector3(1.0, 0.5, -0.8), Vector3(1.0, 0.5, 0.8),
			Vector3(-1.0, 0.0, 0.8), Vector3(-1.0, 0.9, -0.8), Vector3(1.0, 0.9, -0.8), Vector3(1.0, 0.9, 0.8),
			Vector3(-1.0, 0.9, 0.8)]])
	run_hull("wedge hull across a crest", wedge, 0.0, crest, across_h, 2.0, 0.3, 0.25)
	run_hull("wedge hull over rough ground, wandering and turning", wedge, 0.0, rough, wander_h, 3.0, -0.2, 0.25)
	# a thin keel as type 13's: a strip 0.14 wide under a wide upper part (inside the bottom quarter: the old flat
	# bottom spread under all of it)
	var keel := hull_mesh([box(Vector3(-1.5, 0.0, -0.07), Vector3(1.5, 0.1, 0.07)),
			box(Vector3(-1.8, 0.1, -1.5), Vector3(1.8, 0.7, 1.5))])
	var across_k := []
	var yk := 26.0
	while yk <= 34.0:
		across_k.append(Vector3(30.0, yk, 0.0))             # (along the keel's side: x is its length)
		yk += 0.05
	var crest_y := world(func(_x, gy): return 2.0 if gy == 30 else 0.0)
	run_hull("keel hull across a crest along its side", keel, Viewer.SHIP_SINK, crest_y, across_k, 2.0)
	run_hull("keel hull over rough ground, wandering and turning", keel, 0.0, rough, wander_h, 3.0, -0.2)
	# 7. landed on a uniform slope: its lowest corner ends exactly on the ground (the flat bottom of 9ee6ba4 held a
	#    hull narrowing under its bottom quarter above it)
	var slope_w := world(func(gx, gy): return 0.3 * gx + 0.1 * gy)
	for hd: float in [0.0, 0.5, 2.0]:
		var oy := TND.height_at(slope_w, 30.0, 30.0)
		var l: float = Viewer.ship_lift(bf, slope_w, 30.0, 30.0, hd, oy)
		var low := INF
		var c := cos(-hd)
		var s := sin(-hd)
		for cx: float in [-1.0, 1.0]:
			for cz: float in [-0.8, 0.8]:
				low = minf(low, oy + l - TND.height_at(slope_w, 30.0 + cx * c + cz * s, 30.0 - cx * s + cz * c))
		check(absf(low) < 1e-4, "box landed on a slope, heading %.1f: its lowest corner on the ground (%.6f)" % [hd, low])
	var pod := hull_mesh([[Vector3(-0.5, 0.0, -0.5), Vector3(0.5, 0.0, -0.5), Vector3(0.5, 0.0, 0.5),
			Vector3(-0.5, 0.0, 0.5), Vector3(-1.5, 0.2, -1.5), Vector3(1.5, 0.2, -1.5), Vector3(1.5, 0.2, 1.5),
			Vector3(-1.5, 0.2, 1.5)], box(Vector3(-1.5, 0.2, -1.5), Vector3(1.5, 1.0, 1.5))])
	var pf: Array = Viewer._foot_of(pod, 0.0)
	var oyp := TND.height_at(slope_w, 30.0, 30.0)
	var flat_l: float = Viewer.ship_lift([pf[0], pf[1], 0.0], slope_w, 30.0, 30.0, 0.0, oyp)
	var hull_l: float = Viewer.ship_lift(pf, slope_w, 30.0, 30.0, 0.0, oyp)
	var touch := hull_most(pod, slope_w, 30.0, 30.0, 0.0, oyp + hull_l, 0.05)
	check(flat_l - hull_l > 0.05, "narrowing hull on a slope: lower than the flat bottom (%.4f vs %.4f)" % [hull_l, flat_l])
	check(absf(touch) < 1e-4, "narrowing hull on a slope: touches the ground, nowhere in it (%.6f)" % touch)
	run_hull("narrowing hull landed, sliding over rough ground", pod, 0.0, rough, wander_h, 3.0, 0.0, 1.0)
	# 8. speed: a lift on a slope over a dropship-sized hull of 250 faces
	var big_pieces := []
	for i in 5:
		for j in 5:
			big_pieces.append(box(Vector3(-2.4 + 0.95 * i, 0.05 * (i + j), -1.9 + 0.75 * j),
					Vector3(-1.45 + 0.95 * i, 1.5, -1.15 + 0.75 * j)))
	var bigm := hull_mesh(big_pieces)
	var bgf: Array = Viewer._foot_of(bigm, 0.0)
	var t0 := Time.get_ticks_usec()
	for k in 50:
		Viewer.ship_lift(bgf, rough, 30.0 + 0.1 * k, 30.0, 0.02 * k, TND.height_at(rough, 30.0 + 0.1 * k, 30.0) - 0.3)
	print("     (a 4.7 x 3.8 hull of %d corners, landed on rough ground: %.0f us a lift)" %
			[(bgf[3]["v"] as PackedVector3Array).size(), (Time.get_ticks_usec() - t0) / 50.0])
	# 9. an open model: a box with a wing of two single faces looking up, its tip at 0.03 out at x -2.2
	var wing_v: PackedVector3Array = boxm.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for tri: Array in [[Vector3(-1.0, 0.5, -0.3), Vector3(-1.0, 0.6, 0.0), Vector3(-2.2, 0.03, 0.0)],
			[Vector3(-1.0, 0.6, 0.0), Vector3(-1.0, 0.5, 0.3), Vector3(-2.2, 0.03, 0.0)]]:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		if (c - a).cross(b - a).y < 0.0:                   # (looking up, as Godot turns its front faces)
			var sw := b
			b = c
			c = sw
		wing_v.append_array([a, b, c])
	var warr := []
	warr.resize(Mesh.ARRAY_MAX)
	warr[Mesh.ARRAY_VERTEX] = wing_v
	var wingm := ArrayMesh.new()
	wingm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warr)
	var wf: Array = Viewer._foot_of(wingm, Viewer.SHIP_SINK)
	check((wf[4] as Rect2).position.x < -2.19, "open wing: its tip in the model's rectangle (%.3f)" % (wf[4] as Rect2).position.x)
	var across_w := []
	x = 17.0
	while x <= 27.0:
		across_w.append(Vector3(x, 30.0, 0.0))
		x += 0.05
	run_hull("open wing across a crest", wingm, Viewer.SHIP_SINK, crest, across_w, 2.0, 0.3, 0.4)
	run_hull("open wing over rough ground, wandering and turning", wingm, 0.0, rough, wander_h, 3.0, -0.2, 0.4)
	# landed (0.133 in the ground at its origin) on a slope rising under the wing (x falling): the box clears it, the
	# wing's tip did not
	var slope_x := world(func(gx, _gy): return -0.2 * gx)
	var oyw := TND.height_at(slope_x, 30.0, 30.0) - 0.133
	var lw: float = Viewer.ship_lift(wf, slope_x, 30.0, 30.0, 0.0, oyw)
	var tip := hull_most(wingm, slope_x, 30.0, 30.0, 0.0, oyw + lw, 0.05)
	check(lw > 0.3, "open wing landed on a slope: lifted for its tip, not only its box (0.2) (%.4f)" % lw)
	check(absf(tip - 0.133) < 1e-4, "open wing landed on a slope: nowhere deeper than its 0.133 at its origin (%.4f)" % tip)
	seams(boxm)
	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
	return false


# A path from a to b (x, y, heading), every 0.05 on the map
func line(a: Vector3, b: Vector3) -> Array:
	var out := []
	var n := ceili(Vector2(b.x - a.x, b.y - a.y).length() / 0.05)
	for k in n + 1:
		out.append(a.lerp(b, float(k) / n))
	return out


# 10. the seams between the middle 512 and the outside
func seams(boxm: Mesh) -> void:
	# a step map: the middle rising to 2.4 at x = 512 where the outside is about 0; the outside rising to 2.5 at y = 0
	# (its row 64) where the middle is about 0. Read on one side only, the higher side's edge was missed.
	var step := {"detail": grid(513, func(gx, gy): return 0.4 * maxf(0.0, gx - 506.0) + 0.3 * sin(0.7 * gy)),
			"outer": grid(257, func(gx, gy): return 2.5 if gy == 64 else (0.5 if gy == 63 else 0.2 * sin(float(gx))))}
	var d512 := TND.height_at(step, 511.999, 256.0)
	var o512 := TND.height_at(step, 512.0, 256.0)
	# (the step: 2.4 + 0.3 at most at x = 512, 2.5 + 0.3 at y = 0; 2.8 a bound)
	check(d512 - o512 > 2.0, "step map: the ground steps at x = 512 (%.3f inside, %.3f outside)" % [d512, o512])
	var top: float = Viewer._ground_hi(step, 512.0, 256.0)
	check(absf(top - maxf(d512, o512)) < 0.01, "on x = 512: both sides read, the higher kept (%.3f)" % top)
	check(Viewer._ground_hi(step, 600.0, 256.0) == TND.height_at(step, 600.0, 256.0)
			and Viewer._ground_hi(step, 300.0, 256.0) == TND.height_at(step, 300.0, 256.0)
			and Viewer._ground_hi(step, 512.0, 600.0) == TND.height_at(step, 512.0, 600.0), "off the sides: the ground as it is")
	run_hull("box hull sliding over x = 512, turning", boxm, 0.0, step,
			line(Vector3(508.5, 256.0, 0.0), Vector3(515.5, 256.3, 0.6)), 0.7, 0.0, 0.0, 5, 1.0, 2.8)
	run_hull("box hull sliding over y = 0, turning", boxm, 0.0, step,
			line(Vector3(256.0, -3.5, 0.3), Vector3(256.4, 3.5, 1.2)), 0.7, 0.0, 0.0, 5, 0.5, 2.8)
	run_hull("box hull over the corner (512, 0), turning", boxm, 0.0, step,
			line(Vector3(509.5, 2.5, 0.0), Vector3(514.5, -2.5, 2.0)), 0.7, 0.0, 0.0, 5, 0.5, 2.8)
	var wedge := hull_mesh([[Vector3(-1.0, 0.0, -0.8), Vector3(1.0, 0.5, -0.8), Vector3(1.0, 0.5, 0.8),
			Vector3(-1.0, 0.0, 0.8), Vector3(-1.0, 0.9, -0.8), Vector3(1.0, 0.9, -0.8), Vector3(1.0, 0.9, 0.8),
			Vector3(-1.0, 0.9, 0.8)]])
	run_hull("wedge hull sliding over x = 512, turning", wedge, 0.0, step,
			line(Vector3(515.5, 255.7, 2.5), Vector3(508.5, 256.0, 3.3)), 0.7, 0.0, 0.25, 5, 1.0, 2.8)
	# the loader's layout (TNData: resource 85 with its middle 128 x 128 overwritten by every 4th point of 86)
	var fd := func(gx, gy): return 0.6 * sin(0.9 * gx) * cos(0.7 * gy) + (1.2 if (3 * gx + gy) % 11 == 0 else 0.0)
	var fo := func(gx, gy):
		if gx >= 64 and gx < 192 and gy >= 64 and gy < 192:
			return fd.call(4 * (gx - 64), 4 * (gy - 64))
		return 0.8 * sin(0.5 * gx) + 0.5 * cos(0.3 * gy) + 0.6
	var lay := {"detail": grid(513, fd), "outer": grid(257, fo)}
	var worst := 0.0
	for j in 512:
		worst = maxf(worst, absf(TND.height_at(lay, 0.0, j) - TND.height_at(lay, -1e-4, j)))
		worst = maxf(worst, absf(TND.height_at(lay, 511.9999, j) - TND.height_at(lay, 512.0, j)))
	check(worst > 0.5, "loader's layout: the ground steps on the sides (%.3f at most)" % worst)
	run_hull("loader's layout: box hull sliding over x = 0, turning", boxm, 0.0, lay,
			line(Vector3(-3.5, 100.3, 0.2), Vector3(3.5, 100.9, 1.4)), 2.5, 0.0, 0.0, 5, 0.0, worst)
	run_hull("loader's layout: box hull sliding over y = 512, turning", boxm, 0.0, lay,
			line(Vector3(300.7, 508.5, 0.5), Vector3(301.2, 515.5, -0.7)), 2.5, 0.0, 0.0, 5, 0.0, worst)
	run_hull("loader's layout: box hull over the corner (512, 512), turning", boxm, 0.0, lay,
			line(Vector3(509.0, 509.5, 0.0), Vector3(515.0, 514.5, 3.0)), 2.5, 0.0, 0.0, 5, 0.0, worst)

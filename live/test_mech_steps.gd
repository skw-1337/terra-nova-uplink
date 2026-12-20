# Test of the walker's own steps (viewer.gd _mech_game_pose / _mech_steps / _mech_own_pose, TN_MECH_STEPS), without
# the game: the Bipede Mech (1/9) that glided with stiff legs where the game holds its standing pose (the host looking
# away, far, never drawn: hidden two-window runs of 19-20/12/2026). A walker of the game's sizes, its frames 4 ms apart:
#  1. it walks along its facing at 0.5 u/s, packets every 32 ms as the bridge sends them: 0-2 s the game's walking
#     poses, 2-5 s its standing pose, 5-7 s walking poses again, 7-9.5 s stopped; then a walker never posed walks 3 s
#     and stops. Off (the old drawing) the standing pose is drawn on the moving walker (its ankles' gap still); on, its
#     own steps from MECH_STALE after the standing pose, a planted foot that stays put, knees bent, back on the game's
#     poses MECH_BACK after they come again, no joint jumping, nothing moving once stopped;
#  2. a walker never posed walks a crabbing curve (its heading turning 0.25 rad/s, its way 35 degrees off its facing, as
#     the game's walkers drift), straight on, turns in place, stops: the planted foot never slips in the world;
#  3. a walker put elsewhere in one frame (MECH_JUMP: a teleport, a big correction after lost packets; 3, 1.2 and 8
#     units) never draws a foot from where it was: both feet re-seated under the body, and it steps on;
#  4. its steps against the game's walking walkers, measured from the drawn ankles alone (no planted side from the
#     code): body travel per step, the ankles' gap and its sideways part at 0.4, 0.9 and 1.5 u/s. The game's figures
#     (its memory, walkers it draws, 25 hidden runs of 19-20/12/2026): 0.27 u a step at 0.15-0.6 u/s, 0.47 at 0.6-1.2,
#     0.54 at 1.2-2; the ankles' gap p50 0.40, 0.46, 0.48, sideways 0.35 to 0.38.
# The runs "on" take the viewer's own setting: with TN_MECH_STEPS=0 (the fix off) checks 1 to 4 fail.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_mech_steps.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")

var fails := 0
var checks := 0
var done := false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# a viewer as the player gets it (TN_MECH_STEPS read by viewer.gd), or with the old drawing
func _viewer(old := false):
	var v = Viewer.new()
	if old:
		v.mech_steps = false
	return v


# the walker's standing pose (right, up, forward): toes 0-1, ankles 2-3, knees 4-5, hips 6-7, pelvis 8, top 9
func _rest() -> Array:
	var p: Array[Vector3] = []
	p.resize(16)
	var half := 0.198
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		p[i] = Vector3(s * half, 0.0, 0.18)
		p[2 + i] = Vector3(s * half, 0.134, 0.0)
		p[4 + i] = Vector3(s * half, (0.66 + 0.134) / 2.0, 0.0)
		p[6 + i] = Vector3(s * half, 0.66, 0.0)
	p[8] = Vector3(0.0, 0.66, 0.0)
	p[9] = Vector3(0.0, 0.96, 0.0)
	return p


# a walker node as _add_mech builds it (its parts, bones and standing pose)
func _walker(v) -> Node3D:
	var n := Node3D.new()
	root.add_child(n)
	var parts := []
	for pr in [[2, 0], [3, 1], [4, 2], [5, 3], [6, 4], [7, 5], [8, 9]]:
		var mi := MeshInstance3D.new()
		n.add_child(mi)
		parts.append([mi, pr[0], pr[1]])
	n.set_meta("mech", parts)
	n.set_meta("mech_bones", Vector2(0.3003, 0.3911))
	n.set_meta("mech_rest", _rest())
	v._pose_mech(n, _rest())
	return n


func _ang(a: Vector3, b: Vector3, c: Vector3) -> float:
	return rad_to_deg((a - b).angle_to(c - b))


# the packet branch of _live_update for a walker, without the feet's height
func _packet(v, n: Node3D, j: Array) -> bool:
	if not v._mech_game_pose(n, j):
		return false
	var mp: Array = v._mech_knees(n, j)
	v._pose_mech(n, mp)
	n.set_meta("mech_pose", mp)
	return true


# 1. the game's poses, then its standing pose on the move (posed), or a walker never posed
func _run_steps(old: bool, posed: bool) -> Dictionary:
	var v = _viewer(old)
	var n := _walker(v)
	var r := {"own_range": [], "off_range": [], "slip": 0.0, "kang_max": 0.0, "back_at": -1, "still_change": 0.0,
			"own_at": -1, "jump": 0.0}
	var t := 10000
	var x := 0.0
	var win: Array = []
	var planted_x := -1.0
	var planted_side := -1
	var last_shown: Array = []
	var still_ref: Array = []
	while t < 19500:
		v.clock_stop = t
		var sec := (t - 10000) / 1000.0
		if sec < 7.0:
			x += 0.5 * 0.004
		n.position = Vector3(x, 0.0, 0.0)
		if t % 32 == 0 and posed:
			var j: Array
			if sec < 2.0 or (sec >= 5.0 and sec < 7.0):
				var phase := fmod(x, 1.2)                # (a game walking pose stand-in: the same model's)
				j = v._mech_own_pose(_rest(), 0 if phase < 0.6 else 1, fmod(phase, 0.6), 1.0)
			else:
				j = _rest()
			_packet(v, n, j)
		if not n.has_meta("mech_steps") and n.has_meta("mech_pose"):
			v._pose_mech(n, n.get_meta("mech_pose"))       # (the eased pose drawn every frame: _unit_smooth)
		v._mech_steps(n, t, 0.004, {})
		var sh: Array = n.get_meta("mech_shown")
		if not last_shown.is_empty():
			for k in 10:
				var jd: float = (sh[k] as Vector3).distance_to(last_shown[k])
				if jd > r["jump"]:
					r["jump"] = jd
					r["jump_at"] = "%d ms joint %d own %s" % [t - 10000, k, n.has_meta("mech_steps")]
		last_shown = sh
		var own := n.has_meta("mech_steps")
		if own and r["own_at"] < 0 and (sec >= 2.0 or not posed):
			r["own_at"] = t - 10000
		if r["own_at"] >= 0 and not own and r["back_at"] < 0 and sec >= 5.0:
			r["back_at"] = t - 10000
		# 1 s windows of the ankles' gap while moving between 2.5 and 4.9 s (own steps, or the old drawn rest pose)
		if sec >= 2.5 and sec < 4.9:
			win.append((sh[2] as Vector3).distance_to(sh[3]))
			if own:
				r["kang_max"] = maxf(r["kang_max"], minf(_ang(sh[6], sh[4], sh[2]), _ang(sh[7], sh[5], sh[3])))
				# the planted foot on the ground: its x + the walker's x while it stays planted
				var st: Array = n.get_meta("mech_steps")
				var side := int(st[0])
				var wx: float = x + (sh[2 + side] as Vector3).z
				if side == planted_side:
					r["slip"] = maxf(r["slip"], absf(wx - planted_x))
				else:
					planted_side = side
					planted_x = wx
		if win.size() >= 250:
			(r["off_range"] if old else r["own_range"]).append(win.max() - win.min())
			win.clear()
		if sec >= 8.5:
			if still_ref.is_empty():
				still_ref = sh
			for k in 10:
				r["still_change"] = maxf(r["still_change"], (sh[k] as Vector3).distance_to(still_ref[k]))
		t += 4
	n.free()
	v.free()
	return r


# 2. a crabbing curve, straight on, a turn in place, stopped: the planted foot in the world
func _run_slip() -> Dictionary:
	var v = _viewer()
	var n := _walker(v)
	var r := {"slip": 0.0, "slip_turn": 0.0, "steps": 0, "jump": 0.0, "still": 0.0, "lift_max": 0.0}
	var t := 10000
	var x := Vector2.ZERO
	var yaw := 0.0
	var plant_w := Vector3.INF
	var plant_side := -1
	var last: Array = []
	var still_ref: Array = []
	while t < 22000:
		v.clock_stop = t
		var sec := (t - 10000) / 1000.0
		var dt := 0.004
		if sec < 6.0:                                    # crabbing curve
			yaw += 0.25 * dt
			var way := yaw + deg_to_rad(35.0)
			x += Vector2(cos(way), -sin(way)) * 0.5 * dt
		elif sec < 8.0:                                  # straight on
			x += Vector2(cos(yaw), -sin(yaw)) * 0.5 * dt
		elif sec < 10.0:                                 # turning in place
			yaw += 0.8 * dt
		n.position = Vector3(x.x, 0.0, x.y)
		n.rotation = Vector3(0.0, yaw, 0.0)
		v._mech_steps(n, t, dt, {})
		var sh: Array = n.get_meta("mech_shown")
		if not last.is_empty():
			for k in 10:
				r["jump"] = maxf(r["jump"], (sh[k] as Vector3).distance_to(last[k]))
		last = sh
		if n.has_meta("mech_steps") and sec > 0.5 and sec < 10.0:
			var st: Array = n.get_meta("mech_steps")
			var side := int(st[0])
			var a: Vector3 = sh[2 + side]
			var w: Vector3 = n.global_transform * Vector3(a.z, a.y, a.x)
			var o: Vector3 = sh[3 - side]
			r["lift_max"] = maxf(r["lift_max"], o.y - a.y)
			if side != plant_side:
				plant_side = side
				plant_w = w
				r["steps"] += 1
			else:
				var sl := Vector2(w.x - plant_w.x, w.z - plant_w.z).length()
				if sec < 8.0:
					r["slip"] = maxf(r["slip"], sl)
				else:
					r["slip_turn"] = maxf(r["slip_turn"], sl)
		if sec >= 11.0:
			if still_ref.is_empty():
				still_ref = sh
			for k in 10:
				r["still"] = maxf(r["still"], (sh[k] as Vector3).distance_to(still_ref[k]))
		t += 4
	n.free()
	v.free()
	return r


# 3. walking straight on at 0.6 u/s, put 3 u (then 1.2 u, then 8 u) aside in one frame, walking on: every frame's
# largest horizontal distance of an ankle from the body, before and after the jumps
func _run_jump() -> Dictionary:
	var v = _viewer()
	var n := _walker(v)
	var r := {"reach_before": 0.0, "reach_after": 0.0, "steps_after": 0, "jump_draw": 0.0}
	var t := 10000
	var x := Vector2.ZERO
	var yaw := 0.3
	var jumps := {3000: Vector2(0.0, 3.0), 6000: Vector2(1.2, 0.0), 9000: Vector2(-5.0, 6.0)}
	var side := -1
	var last_rel: Array = []
	while t < 22000:
		v.clock_stop = t
		var ms := t - 10000
		var dt := 0.004
		x += Vector2(cos(yaw), -sin(yaw)) * 0.6 * dt
		var jumped := false
		for k in jumps:
			if ms == k:
				x += jumps[k]
				jumped = true
		n.position = Vector3(x.x, 0.0, x.y)
		n.rotation = Vector3(0.0, yaw, 0.0)
		v._mech_steps(n, t, dt, {})
		var sh: Array = n.get_meta("mech_shown")
		var reach := 0.0
		var rel: Array = []
		for a in [sh[2], sh[3]]:
			var w: Vector3 = n.global_transform * Vector3((a as Vector3).z, (a as Vector3).y, (a as Vector3).x)
			var d := Vector2(w.x - x.x, w.z - x.y)
			reach = maxf(reach, d.length())
			rel.append(d)
		if ms > 500 and ms < 3000:
			r["reach_before"] = maxf(r["reach_before"], reach)
		elif ms >= 3000:
			r["reach_after"] = maxf(r["reach_after"], reach)
			var st: Array = n.get_meta("mech_steps", [])
			if not st.is_empty() and int(st[0]) != side:
				side = int(st[0])
				r["steps_after"] += 1
		if jumped and not last_rel.is_empty():           # the drawn feet against the body: no leap at the jump itself
			for k in 2:
				r["jump_draw"] = maxf(r["jump_draw"], (rel[k] as Vector2).distance_to(last_rel[k]))
		last_rel = rel
		t += 4
	n.free()
	v.free()
	return r


# 4. straight on at `speed` for 8 s; from 2 s on: the stance foot (the lower ankle by > 0.01), body travel between
# stance changes, the ankles' gap and its sideways part
func _run_gait(speed: float) -> Dictionary:
	var v = _viewer()
	var n := _walker(v)
	var t := 10000
	var x := Vector2.ZERO
	var yaw := 0.7
	var side := -1
	var at_change := 0.0
	var trav := 0.0
	var lens: Array = []
	var gaps: Array = []
	var sides: Array = []
	while t < 18000:
		v.clock_stop = t
		var dt := 0.004
		var step := Vector2(cos(yaw), -sin(yaw)) * speed * dt
		x += step
		trav += step.length()
		n.position = Vector3(x.x, 0.0, x.y)
		n.rotation = Vector3(0.0, yaw, 0.0)
		v._mech_steps(n, t, dt, {})
		var sh: Array = n.get_meta("mech_shown")
		var a: Vector3 = sh[2]
		var b: Vector3 = sh[3]
		if t >= 12000:
			gaps.append(Vector2(a.x - b.x, a.z - b.z).length())
			sides.append(absf(a.x - b.x))
			if absf(a.y - b.y) > 0.01:
				var s := 0 if a.y < b.y else 1
				if s != side:
					if side >= 0:
						lens.append(trav - at_change)
					side = s
					at_change = trav
		t += 4
	n.free()
	v.free()
	lens.sort()
	gaps.sort()
	sides.sort()
	return {"len": lens[lens.size() / 2] if lens.size() > 0 else 0.0, "n": lens.size(),
		"gap": gaps[gaps.size() / 2], "side": sides[sides.size() / 2]}


func _process(_delta: float) -> bool:
	if done:
		return false
	done = true
	if TestGuard.stop(self):
		return false
	if OS.get_environment("TN_MECH_STEPS") == "0":
		print("(TN_MECH_STEPS=0: the walker's own steps off, the checks of their runs must fail)")
	print("1. the game's standing pose on a moving walker")
	var off: Dictionary = _run_steps(true, true)
	var on: Dictionary = _run_steps(false, true)
	var never: Dictionary = _run_steps(false, false)
	_check(not off["off_range"].is_empty() and off["off_range"].max() < 0.03,
			"old drawing (the fault): the standing pose drawn while it walks, ankles' gap range a second %s" % [off["off_range"]])
	_check(not on["own_range"].is_empty() and on["own_range"].min() > 0.08,
			"own steps while the game sends its standing pose, ankles' gap range a second %s" % [on["own_range"]])
	_check(on["own_at"] > 2000 and on["own_at"] <= 2000 + Viewer.MECH_STALE + 40,
			"own steps from %d ms (the standing pose from 2000)" % on["own_at"])
	_check(on["slip"] < 0.01, "a planted foot slips %.4f units on the ground (< 0.01)" % on["slip"])
	_check(on["kang_max"] < 170.0 and on["kang_max"] > 0.0, "knees bent, widest %.1f degrees" % on["kang_max"])
	_check(on["back_at"] >= 5000 + Viewer.MECH_BACK and on["back_at"] <= 5000 + Viewer.MECH_BACK + 80,
			"back on the game's poses at %d ms (them from 5000)" % on["back_at"])
	_check(on["jump"] < 0.05, "no joint jumps more than %.3f units in a frame (fades) %s" % [on["jump"], on.get("jump_at", "")])
	_check(on["still_change"] < 0.0005, "stopped, no pose change in the last second (%.5f)" % on["still_change"])
	_check(not never["own_range"].is_empty() and never["own_range"].min() > 0.08 and never["own_at"] == 0,
			"never posed: own steps from the start, ankles' gap range a second %s" % [never["own_range"]])
	_check(never["still_change"] < 0.0005, "never posed, stopped: no pose change in the last second (%.5f)" % never["still_change"])
	_check(never["jump"] < 0.05, "never posed: no joint jumps more than %.3f units in a frame" % never["jump"])
	print("2. crabbing, turning, stopping")
	var sl: Dictionary = _run_slip()
	_check(sl["steps"] >= 6, "steps taken on the curve, the straight and the turn: %d" % sl["steps"])
	_check(sl["slip"] < 0.01, "crabbing and turning: the planted foot slips %.4f units in the world (< 0.01)" % sl["slip"])
	_check(sl["slip_turn"] < 0.01, "turning in place: the planted foot slips %.4f units (< 0.01)" % sl["slip_turn"])
	_check(sl["lift_max"] > 0.05, "the swinging foot lifts (%.3f)" % sl["lift_max"])
	_check(sl["jump"] < 0.12, "no joint jumps more than %.3f units in a frame" % sl["jump"])
	_check(sl["still"] < 0.0005, "stopped: no pose change (%.5f)" % sl["still"])
	print("3. put elsewhere in one frame")
	var jp: Dictionary = _run_jump()
	_check(jp["reach_before"] < 0.75, "walking: an ankle at most %.3f units from the body (< 0.75)" % jp["reach_before"])
	_check(jp["reach_after"] < 0.75, "after jumps of 3, 1.2 and 8 units: an ankle at most %.3f units from the body (< 0.75)" % jp["reach_after"])
	_check(jp["jump_draw"] < 0.75, "at the jump frame, the feet move %.3f units against the body (< 0.75)" % jp["jump_draw"])
	_check(jp["steps_after"] >= 8 and jp["steps_after"] <= 30,
			"it steps on after the jumps, about a step per 0.6 u of its 5.4 u: %d steps (8 to 30)" % jp["steps_after"])
	print("4. its steps against the game's walking walkers")
	# [speed, step length low, high (the game's +-25 %), ankles' gap p50 at most, sideways p50 low, high]
	for c in [[0.4, 0.20, 0.34, 0.50, 0.28, 0.44], [0.9, 0.35, 0.59, 0.58, 0.28, 0.46], [1.5, 0.40, 0.68, 0.60, 0.28, 0.46]]:
		var g: Dictionary = _run_gait(c[0])
		_check(g["len"] >= c[1] and g["len"] <= c[2], "%.1f u/s: %.3f u a step over %d steps (the game's +-25 %%: %.2f to %.2f)"
				% [c[0], g["len"], g["n"], c[1], c[2]])
		_check(g["gap"] <= c[3], "%.1f u/s: ankles' gap p50 %.3f (at most %.2f)" % [c[0], g["gap"], c[3]])
		_check(g["side"] >= c[4] and g["side"] <= c[5], "%.1f u/s: sideways gap p50 %.3f (%.2f to %.2f)" % [c[0], g["side"], c[4], c[5]])
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)
	return true

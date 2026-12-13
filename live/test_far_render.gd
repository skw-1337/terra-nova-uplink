# Offline test of the far-render fixes (branch far-render), without the game, the bridge or a window.
#  1. Far suits in full (viewer.gd _far_simple / far_simple_size, TN_FAR_POSE): a suit walking away from the game's
#     player and back, its distance wobbling as a bob would, goes on its own steps once the game would draw it simplified
#     (under 16 of its pixels) and never misses one, and flips twice only; the game's walk (suit_gait.gd) at detail 99
#     solves the knees and swings the arms where detail 14 (the game's far pose) leaves them half way and hanging.
#  2. Sprites from high up (steep_face.gdshaderinc, TN_STEEP_SPRITES): the shaders compile (Godot's own parser, the
#     dummy renderer), and the include's math, ported here line for line: up to 45 degrees down nothing changes; looking
#     straight down a plant shows nearly its whole height (it was a line), never flat on the ground, without a jump on
#     the way; an effect's middle comes over its foot, the same size on the screen, and it stands with the world when
#     the camera rolls.
#  3. The camera rolled (TN_ROLL_HORIZON): the sky's haze rows (viewer.gd sky_row_axes) are level, the horizon at one
#     row from end to end; water.gdshader compiles, and its mirror (horizon_line, to_horizon / from_horizon, ported)
#     puts a far hill's reflection where the hill mirrored about the horizon's line is, rolled as well as level.
#  Review of 13/12/2026: only the game's simplified walk is replaced (viewer.gd pose_far_walk read back from the game's
#     walk at detail 14 and 99, a fall, a stagger), a far suit drawn in a pose of its own keeps it (_far_simple on a
#     viewer), the guest's window decides as the host's (distance from the host's suit), the walks' cost measured and
#     capped (FAR_OWN_HZ); rolled past 90 degrees ~87 down the sprites' across axis does not turn about; the sky's rows
#     turn smoothly through straight down (no snap at |r| < 1e-3).
#  v55-walk-glide: the simplified walk read with its knees a picture late (as the bridge reads a suit the game moves by
#     its cheap update), on real poses of the stress scene's tape (live/testdata/far_walk_tape.json), and near suits
#     the game poses in that walk (behind its player) on their own steps (far_near_walk, TN_FAR_POSE_NEAR).
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_far_render.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")
const SuitGait = preload("res://scripts/suit_gait.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok:   ", what)


var done := false


func _process(_delta: float) -> bool:
	if done:
		return false
	done = true
	if TestGuard.stop(self):
		return false
	_test_far_switch()
	_test_far_pose()
	_test_far_walk_read()
	_test_far_keep()
	_test_far_walk_lag()
	_test_far_walk_tape()
	_test_far_near()
	_test_far_cost()
	_test_steep_roll()
	_test_sky_vertical()
	_test_steep_compile()
	_test_steep_sprite()
	_test_steep_effect()
	_test_roll_sky()
	_test_roll_water()
	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
	return false


# 1a. the switch: lod 272 (TN+ 848 x 480), a suit 0.18 + 0.32 tall
func _test_far_switch() -> void:
	var lod := 272.0
	var hgt := 0.5
	var held := false
	var flips := 0
	var missed := 0
	var near_own := 0
	var n := 2000
	for i in n + 1:
		var u := float(i) / n
		var base := 5.0 + 7.0 * (1.0 - absf(2.0 * u - 1.0))          # 5 -> 12 -> 5 units
		var dist := base + 0.3 * sin(float(i) * 0.7)                  # the bob, the game's own detail 4 a second
		var on := Viewer.far_simple_size(lod, hgt, dist, held)
		if on != held:
			flips += 1
		held = on
		if roundi(lod * hgt / dist) < 16 and not on:
			missed += 1                                              # (the game draws it simplified: must be ours)
		if dist < 6.5 and on:
			near_own += 1
	_check(missed == 0, "no suit the game draws simplified is left on its pose (missed %d)" % missed)
	_check(flips == 2, "two flips only on the way out and back, through a 0.3 unit wobble (%d)" % flips)
	_check(near_own == 0, "near suits (under 6.5 units) keep the game's own pose (%d frames)" % near_own)
	# a smaller lod (the game's 320 x 200: 102 pixels at 1 unit): the cutoff comes nearer, at ~3.2 units
	_check(Viewer.far_simple_size(102.0, hgt, 3.5, false) and not Viewer.far_simple_size(102.0, hgt, 2.5, false),
			"the cutoff follows the game's screen (lod 102: own steps from ~2.8 units)")


# 1b. the game's walk ported: a suit walking 1 unit a second, seen at detail 14 (the game's far pose) and 99 (all)
func _walk(detail: int) -> Dictionary:
	var sg := SuitGait.new()
	sg.ground = func(_x: float, _y: float) -> float: return 0.0
	sg.glances = false
	sg.detail = detail
	var knee_off := 0.0
	var hand_lo := 1e9
	var hand_hi := -1e9
	var t := 0.0
	var dt := 1.0 / 60.0
	for i in 180:
		t += dt
		var x := t * 1.0
		sg.step(x, 0.0, sg.zoff, 0.0, dt, t, 0.9, 0.0, 0, Vector2(1.0, 0.0))
		sg.pose()
		if i < 60:
			continue
		for leg in 2:
			var mid: Vector3 = ((sg.J[6 + leg] as Vector3) + (sg.J[2 + leg] as Vector3)) * 0.5
			knee_off = maxf(knee_off, (sg.J[4 + leg] as Vector3).distance_to(mid))
		var hx: float = (sg.J[14] as Vector3).x - x                   # the left hand ahead of the body
		hand_lo = minf(hand_lo, hx)
		hand_hi = maxf(hand_hi, hx)
	return {"knee": knee_off, "swing": hand_hi - hand_lo}


func _test_far_pose() -> void:
	var far := _walk(14)
	var full := _walk(99)
	print("      detail 14: knee off the hip-ankle middle %.4f, hand swing %.4f" % [far["knee"], far["swing"]])
	print("      detail 99: knee off the hip-ankle middle %.4f, hand swing %.4f" % [full["knee"], full["swing"]])
	_check(far["knee"] < 0.002, "detail 14 (the game's far pose): knees half way, legs straight")
	_check(full["knee"] > 0.01, "detail 99 (far suits now): the knees bend")
	_check(full["swing"] > far["swing"] + 0.01, "detail 99: the arms swing with the steps")


# 1c. (13/12 review) only the game's simplified walk is replaced: read back from its poses (viewer.gd pose_far_walk).
# The game's walk at detail 14 (its far pose: walking, standing, crouching) is that walk on every picture; at detail 99
# (drawn in full) on none; a pose of its own (a fall: the suit tipped over; a stagger: its arms flung up) is not.
static func _pose_of(sg) -> Array:
	var p := []
	for j in 16:
		var w: Vector3 = sg.J[j]
		p.append(Vector3(w.x, w.z, w.y))             # (the game's x, y, z up -> right, up, forward as the bridge's)
	return p


func _walk_poses(detail: int, speed: float, hf: float, stance: int, aim := PackedFloat32Array()) -> Array:
	var sg := SuitGait.new()
	sg.ground = func(_x: float, _y: float) -> float: return 0.0
	sg.glances = false
	sg.detail = detail
	if aim.size() == 6:
		sg.aim = aim.duplicate()
	var out := []
	var t := 0.0
	var dt := 1.0 / 60.0
	for i in 180:
		t += dt
		sg.step(t * speed, 0.0, sg.zoff, 0.3, dt, t, hf, 0.0, stance, Vector2(speed, 0.0))
		sg.pose()
		if i >= 30:
			out.append(_pose_of(sg))
	return out


func _test_far_walk_read() -> void:
	for c in [["walking", 1.0, 0.9, 0], ["standing", 0.0, 0.9, 0], ["crouching", 0.0, 0.6, 1], ["running", 3.0, 0.9, 0]]:
		var far := 0
		var full := 0
		var a: Array = _walk_poses(14, c[1], c[2], c[3])
		var b: Array = _walk_poses(99, c[1], c[2], c[3])
		for p in a:
			far += 1 if Viewer.pose_far_walk(p) else 0
		for p in b:
			full += 1 if Viewer.pose_far_walk(p) else 0
		_check(far == a.size(), "%s, the game's far pose: read as its simplified walk on %d of %d pictures" % [c[0], far, a.size()])
		_check(full == 0, "%s, drawn in full: never read as the simplified walk (%d of %d)" % [c[0], full, b.size()])
	var p0: Array = _walk_poses(14, 1.0, 0.9, 0)[40]
	var fall := []                                   # tipped 60 degrees forward about its feet
	var pivot: Vector3 = ((p0[2] as Vector3) + (p0[3] as Vector3)) * 0.5
	for w in p0:
		fall.append(pivot + ((w as Vector3) - pivot).rotated(Vector3.RIGHT, deg_to_rad(60.0)))
	_check(not Viewer.pose_far_walk(fall), "a fall (tipped over): not the simplified walk, the game's pose kept")
	var stag := p0.duplicate()                       # its arms flung up and out
	for arm in [[10, 12, 14], [11, 13, 15]]:
		var sh: Vector3 = stag[arm[0]]
		stag[arm[1]] = sh + ((stag[arm[1]] as Vector3) - sh).rotated(Vector3.FORWARD, 2.0)
		stag[arm[2]] = (stag[arm[1]] as Vector3) + Vector3(0.0, 0.08, 0.05)
	_check(not Viewer.pose_far_walk(stag), "a stagger (arms flung up): not the simplified walk")
	var bent := p0.duplicate()                       # a knee off the middle (a crouch drawn its own way)
	bent[4] = (bent[4] as Vector3) + Vector3(0.0, 0.0, 0.05)
	_check(not Viewer.pose_far_walk(bent), "a knee bent off the hip-ankle middle: not the simplified walk")
	# (second review) aiming as it walks: the game lifts its arms to the aim at any size (suit_gait.gd _aim), its knees
	# still the simplified walk's: read as that walk with the arms' aim given (else every far suit aiming kept stiff
	# legs), never when drawn in full, nor with a knee off the middle
	var aim := PackedFloat32Array([0.4, -0.1, 0.7, 0.4, -0.1, 0.0])
	var aimed: Array = _walk_poses(14, 1.0, 0.9, 0, aim)
	var aimed_full: Array = _walk_poses(99, 1.0, 0.9, 0, aim)
	var n_aim := 0
	var n_plain := 0
	var n_full := 0
	for p in aimed:
		n_aim += 1 if Viewer.pose_far_walk(p, aim) else 0
		n_plain += 1 if Viewer.pose_far_walk(p) else 0
	for p in aimed_full:
		n_full += 1 if Viewer.pose_far_walk(p, aim) else 0
	_check(n_plain < aimed.size(), "aiming, far: its arm off the walk's hanging one (read as the walk without its aim on %d of %d)" % [n_plain, aimed.size()])
	_check(n_aim == aimed.size(), "aiming, far: read as the simplified walk with its aim on %d of %d pictures" % [n_aim, aimed.size()])
	_check(n_full == 0, "aiming, drawn in full: never the simplified walk (%d of %d)" % [n_full, aimed_full.size()])
	var bent_aim: Array = (aimed[40] as Array).duplicate()
	bent_aim[4] = (bent_aim[4] as Vector3) + Vector3(0.0, 0.0, 0.05)
	_check(not Viewer.pose_far_walk(bent_aim, aim), "aiming, a knee off the middle: not the simplified walk")
	var stag_one := p0.duplicate()                   # the arm without a share still read: flung up, not the walk
	stag_one[13] = (stag_one[11] as Vector3) + Vector3(0.0, 0.1, 0.0)
	_check(not Viewer.pose_far_walk(stag_one, aim), "aiming with one arm, the other flung up: not the simplified walk")


# 1d. (13/12 review) the viewer itself: a far suit the game draws in a pose of its own keeps it (_far_simple false for
# FAR_KEEP_MS), back on its own steps after; and the co-op guest's window decides as the host's (the game's player:
# the host's suit there).
func _suit(at: Vector3) -> Node3D:
	var n := Node3D.new()
	root.add_child(n)
	n.global_position = at
	var gk := PackedFloat32Array()
	gk.resize(20)
	gk[0] = 0.18                                     # (torso + legs: 0.5 tall)
	gk[18] = 0.32
	n.set_meta("gk", [gk, 1, false, 0.9, 0.0, 0, PackedFloat32Array([0, 0, 0, 0, 0, 0]), Vector2(0.9, 0.0)])
	return n


func _viewer(guest: bool, own_at: Vector3, host_at: Vector3) -> Object:
	var v = Viewer.new()
	v.camera = Camera3D.new()
	root.add_child(v.camera)
	v.camera.global_position = own_at + Vector3(0.0, 0.5, 0.0)
	v.live_lod = 272.0
	v.guest_win = guest
	var own := _suit(own_at)
	own.set_meta("player_body", true)
	v.live_player_node = own
	if guest:
		var hs := GDScript.new()
		hs.source_code = "extends Node\nvar host_ent := 7\nvar entity := 9\nvar state := 0\n"
		hs.reload()
		var hud := Node.new()
		hud.set_script(hs)
		v.add_child(hud)
		v.live_extra[7] = _suit(host_at)
		v.live_extra[9] = own
	return v


func _test_far_keep() -> void:
	var v = _viewer(false, Vector3.ZERO, Vector3.ZERO)
	var far := _suit(Vector3(0.0, 0.0, 15.0))
	_check(v._far_simple(far), "a suit 15 units from the game's player: on its own steps")
	var p0: Array = _walk_poses(14, 1.0, 0.9, 0)[40]
	var fall := []
	var pivot: Vector3 = ((p0[2] as Vector3) + (p0[3] as Vector3)) * 0.5
	for w in p0:
		fall.append(pivot + ((w as Vector3) - pivot).rotated(Vector3.RIGHT, deg_to_rad(60.0)))
	var now: int = v._ticks()
	v._far_note_pose(far, p0, now)
	_check(v._far_simple(far), "the game draws it in its simplified walk: still on its own steps")
	v._far_note_pose(far, fall, now)
	_check(not v._far_simple(far), "the game draws it falling: its pose kept (no walk over a death fall)")
	far.set_meta("far_game", now - v.FAR_KEEP_MS - 10)
	_check(v._far_simple(far), "FAR_KEEP_MS after its last own pose: on its own steps again")
	v._far_note_pose(far, fall, now)
	v.far_keep = false
	_check(v._far_simple(far), "TN_FAR_POSE_KEEP=0: on its own steps whatever the game draws (as before)")
	v.free()
	# host and guest windows: the host at the origin, the guest 14 units off, a suit 15 units from the host and 1
	# from the guest (the game poses it simplified: it is far from ITS player, the host)
	var h = _viewer(false, Vector3.ZERO, Vector3.ZERO)
	var g = _viewer(true, Vector3(0.0, 0.0, 14.0), Vector3.ZERO)
	var s1 := _suit(Vector3(0.0, 0.0, 15.0))
	var s2 := _suit(Vector3(0.0, 0.0, 15.0))
	var s3 := _suit(Vector3(0.0, 0.0, 3.0))
	var s4 := _suit(Vector3(0.0, 0.0, 3.0))
	_check(h._far_simple(s1) and g._far_simple(s2), "a suit far from the host: on its own steps in both windows (host %s, guest %s)" % [
			h._far_simple(s1), g._far_simple(s2)])
	_check(not h._far_simple(s3) and not g._far_simple(s4), "a suit near the host, far from the guest: the game's pose in both windows")
	h.free()
	g.free()


# 1f. (v55-walk-glide) the knees one picture late. A suit the game draws under 4 of its pixels (beyond ~35 units) is
# moved by its cheap update (suit_gait.gd _cheap: hips and feet put back under the body, its feet together) and its
# knees, shoulders, elbows and hands written only by its draw after: the bridge reads in between (the stress scene's
# tape: knees at their middles on 15 % of such poses, on 90 % of the stepping ones). The game's walk read that way
# (after its update, before its draw) is still that walk, walking, running, sideways, turning; drawn in full it never
# is; a knee off on its own, or both further off than a picture's move, is not.
func _lagged_poses(detail: int, vel: Vector2, turn: float, aim := PackedFloat32Array(), dt := 1.0 / 60.0) -> Array:
	var sg := SuitGait.new()
	sg.ground = func(_x: float, _y: float) -> float: return 0.0
	sg.glances = false
	sg.detail = detail
	if aim.size() == 6:
		sg.aim = aim.duplicate()
	var out := []
	var t := 0.0
	for i in 180:
		t += dt
		sg.step(t * vel.x, t * vel.y, sg.zoff, 0.3 + turn * t, dt, t, 0.9, 0.0, 0, vel)
		if i >= 30:
			out.append(_pose_of(sg))                     # (read between the update and the draw)
		sg.pose()
		if detail < 15:
			sg.lod = 3                                   # (drawn under 4 pixels: its next update the cheap one)
	return out


func _test_far_walk_lag() -> void:
	for c in [["walking", Vector2(1.0, 0.0), 0.0], ["running", Vector2(3.0, 0.0), 0.0], ["sideways", Vector2(0.0, 1.2), 0.0],
			["turning on the spot", Vector2.ZERO, 2.0], ["walking and turning", Vector2(1.0, 0.0), 1.0]]:
		var far: Array = _lagged_poses(14, c[1], c[2])
		var full: Array = _lagged_poses(99, c[1], c[2])
		var n_far := 0
		var n_full := 0
		for p in far:
			n_far += 1 if Viewer.pose_far_walk(p) else 0
		for p in full:
			n_full += 1 if Viewer.pose_far_walk(p) else 0
		_check(n_far == far.size(), "%s, the far walk with its knees a picture late: read as that walk on %d of %d" % [c[0], n_far, far.size()])
		_check(n_full == 0, "%s, drawn in full, a picture late: never the simplified walk (%d of %d)" % [c[0], n_full, full.size()])
	var aim := PackedFloat32Array([0.4, -0.1, 0.7, 0.4, -0.1, 0.0])
	var aimed: Array = _lagged_poses(14, Vector2(1.0, 0.0), 0.0, aim)
	var n_aim := 0
	for p in aimed:
		n_aim += 1 if Viewer.pose_far_walk(p, aim) else 0
	_check(n_aim == aimed.size(), "aiming as it walks, a picture late: read as the walk on %d of %d" % [n_aim, aimed.size()])
	var p0: Array = _lagged_poses(14, Vector2(1.0, 0.0), 0.0)[40]
	var one: Array = p0.duplicate()
	one[4] = (one[4] as Vector3) + Vector3(0.0, 0.0, 0.03)
	_check(not Viewer.pose_far_walk(one), "one knee 0.03 off on its own: not the simplified walk")
	var both: Array = p0.duplicate()
	for j in [4, 5]:
		both[j] = (both[j] as Vector3) + Vector3(0.0, 0.0, Viewer.FAR_WALK_LAG + 0.03)
	_check(not Viewer.pose_far_walk(both), "both knees further off than a picture's move (a crouch drawn its own way): not the walk")
	var fall := []
	var pivot: Vector3 = ((p0[2] as Vector3) + (p0[3] as Vector3)) * 0.5
	for w in p0:
		fall.append(pivot + ((w as Vector3) - pivot).rotated(Vector3.RIGHT, deg_to_rad(60.0)))
	_check(not Viewer.pose_far_walk(fall), "a fall from a late pose: not the simplified walk, the game's pose kept")
	# (review) a running suit on a slower host: 4.5 units a second, the game at 30 pictures a second, its knees 0.15 late
	var fast: Array = _lagged_poses(14, Vector2(4.5, 0.0), 0.0, PackedFloat32Array(), 1.0 / 30.0)
	var fast_full: Array = _lagged_poses(99, Vector2(4.5, 0.0), 0.0, PackedFloat32Array(), 1.0 / 30.0)
	var n_fast := 0
	var n_fixed := 0
	var n_fast_full := 0
	for p in fast:
		n_fast += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(4.5, 0.0, 0.0)) else 0
		n_fixed += 1 if Viewer.pose_far_walk(p) else 0
	for p in fast_full:
		n_fast_full += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(4.5, 0.0, 0.0)) else 0
	_check(n_fast == fast.size(), "running 4.5 units a second, the game at 30 pictures a second: read as the walk on %d of %d (a fixed %.2f cap: %d)" % [
			n_fast, fast.size(), Viewer.FAR_WALK_LAG, n_fixed])
	_check(n_fast_full == 0, "the same drawn in full: never the simplified walk (%d of %d)" % [n_fast_full, fast_full.size()])
	var crouch: Array = p0.duplicate()
	for j in [4, 5]:
		crouch[j] = (crouch[j] as Vector3) + Vector3(0.0, 0.0, Viewer.FAR_WALK_LAG + 0.03)
	_check(not Viewer.pose_far_walk(crouch, PackedFloat32Array(), Vector3(1.0, 0.0, 0.0)), "both knees off further than a walking suit's picture: still not the walk")
	# (laptop review) the knees' lag must be the suit's move of a picture: behind it, along its velocity. A pose drawn in
	# full with both knees bent the same way (standing, or a crouch-run at speed) was read as the walk (its symmetric
	# offset taken for the lag, the cap 0.05 s x speed: 0.4 at 8 units a second)
	for c in [["walking", Vector2(1.0, 0.0), 0.0, 1.0 / 60.0], ["running", Vector2(3.0, 0.0), 0.0, 1.0 / 60.0],
			["sideways", Vector2(0.0, 1.2), 0.0, 1.0 / 60.0], ["walking and turning", Vector2(1.0, 0.0), 1.0, 1.0 / 60.0],
			["backwards and sideways", Vector2(-2.0, 1.0), 0.0, 1.0 / 60.0], ["sprinting, 30 pictures a second", Vector2(8.0, 0.0), 0.0, 1.0 / 30.0]]:
		var walk_v: Array = _lagged_poses(14, c[1], c[2], PackedFloat32Array(), c[3])
		var n_v := 0
		for p in walk_v:
			n_v += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(c[1].x, 0.0, c[1].y)) else 0
		_check(n_v == walk_v.size(), "%s with its velocity: the late knees read as the walk on %d of %d" % [c[0], n_v, walk_v.size()])
		var full_v: Array = _lagged_poses(99, c[1], c[2], PackedFloat32Array(), c[3])
		var n_fv := 0
		for p in full_v:
			n_fv += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(c[1].x, 0.0, c[1].y)) else 0
		_check(n_fv == 0, "%s with its velocity, drawn in full: never the walk (%d of %d)" % [c[0], n_fv, full_v.size()])
	# the viewer's own axes: a suit turned (node basis about UP by -heading, as viewer.gd sets it) moving along its
	# forward (+X of the node): in its pose's axes, straight forward
	var h := 0.8
	var bas := Basis(Vector3.UP, -h)
	var fwd_world: Vector3 = bas * Vector3(1.0, 0.0, 0.0)
	var pv := Viewer.pose_velocity(bas, Vector2(fwd_world.x, fwd_world.z) * 2.0)
	_check(pv.distance_to(Vector3(0.0, 0.0, 2.0)) < 1e-4, "pose_velocity: a turned suit moving along its facing: forward in its pose (%s)" % pv)
	var right_world: Vector3 = bas * Vector3(0.0, 0.0, 1.0)
	pv = Viewer.pose_velocity(bas, Vector2(right_world.x, right_world.z))
	_check(pv.distance_to(Vector3(1.0, 0.0, 0.0)) < 1e-4, "pose_velocity: moving to its right: right in its pose (%s)" % pv)
	var still: Array = _lagged_poses(14, Vector2.ZERO, 0.0)[40]
	var bent_still: Array = still.duplicate()
	for j in [4, 5]:
		bent_still[j] = (bent_still[j] as Vector3) + Vector3(0.0, 0.0, 0.06)
	_check(not Viewer.pose_far_walk(bent_still, PackedFloat32Array(), Vector3.ZERO),
			"standing, both knees bent 0.06 the same way (a full-detail pose): not the walk (no move to be late on)")
	var run8: Array = _lagged_poses(14, Vector2(8.0, 0.0), 0.0)[40]
	var crouch_run: Array = run8.duplicate()
	for j in [4, 5]:
		crouch_run[j] = (crouch_run[j] as Vector3) + Vector3(0.3, 0.0, 0.0)   # (knees bent forward, the way it runs)
	_check(not Viewer.pose_far_walk(crouch_run, PackedFloat32Array(), Vector3(8.0, 0.0, 0.0)),
			"a crouch-run at 8 units a second, knees bent forward 0.3: not the walk (its offset ahead, not behind)")
	var crouch_side: Array = run8.duplicate()
	for j in [4, 5]:
		crouch_side[j] = (crouch_side[j] as Vector3) + Vector3(0.0, 0.0, 0.3)
	_check(not Viewer.pose_far_walk(crouch_side, PackedFloat32Array(), Vector3(8.0, 0.0, 0.0)),
			"knees bent 0.3 across the run: not the walk (not along its velocity)")
	var too_late: Array = _lagged_poses(14, Vector2(2.0, 0.0), 0.0)[40]
	for j in [4, 5]:
		too_late[j] = (too_late[j] as Vector3) + Vector3(-0.2, 0.0, 0.0)
	_check(not Viewer.pose_far_walk(too_late, PackedFloat32Array(), Vector3(2.0, 0.0, 0.0)),
			"behind but 0.23 at 2 units a second (over its move in 0.05 s): not the walk")
	# a slow suit on a slow host: 1 unit a second, the game at 12 pictures a second, its knees 0.083 behind (more than its
	# move in 0.05 s, under FAR_WALK_LAG: read as the walk before the direction rule, and still)
	for c in [["walking, 12 pictures a second", Vector2(1.0, 0.0)], ["sideways, 12 pictures a second", Vector2(0.0, 1.0)]]:
		var slow: Array = _lagged_poses(14, c[1], 0.0, PackedFloat32Array(), 1.0 / 12.0)
		var n_slow := 0
		for p in slow:
			n_slow += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(c[1].x, 0.0, c[1].y)) else 0
		_check(n_slow == slow.size(), "%s with its velocity: read as the walk on %d of %d (the FAR_WALK_LAG floor kept)" % [c[0], n_slow, slow.size()])
		var slow_full: Array = _lagged_poses(99, c[1], 0.0, PackedFloat32Array(), 1.0 / 12.0)
		var n_sf := 0
		for p in slow_full:
			n_sf += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(), Vector3(c[1].x, 0.0, c[1].y)) else 0
		_check(n_sf == 0, "%s, drawn in full: never the walk (%d of %d)" % [c[0], n_sf, slow_full.size()])


# 1g. (v55-walk-glide) real poses: walking suits as the bridge sent them on the stress scene's tape (11/12/2026,
# live/testdata/far_walk_tape.json, sampled at random). Far ones (beyond 35 units) and mid ones (12 to 35) are the
# game's simplified walk (read as it: 6 and 30 of 50 before); near ones behind the player too (2 of 30 before); near
# ones ahead of him (drawn in full) never.
func _test_far_walk_tape() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://live/testdata/far_walk_tape.json"))
	_check(d is Dictionary and d.has("groups"), "far_walk_tape.json read")
	if not (d is Dictionary and d.has("groups")):
		return
	var want := {"far": 0.95, "mid": 0.95, "near_behind": 0.85, "near_ahead": 0.0}
	for g in want:
		var poses: Array = d["groups"][g]
		var n := 0
		for e in poses:
			var f: Array = e["pose"]
			var p := []
			for j in 16:
				p.append(Vector3(f[3 * j], f[3 * j + 1], f[3 * j + 2]))
			n += 1 if Viewer.pose_far_walk(p, PackedFloat32Array(e["aim"])) else 0
		var share := float(n) / maxf(poses.size(), 1.0)
		if g == "near_ahead":
			_check(n == 0, "tape, %s (drawn in full): never read as the simplified walk (%d of %d)" % [g, n, poses.size()])
		else:
			_check(share >= float(want[g]), "tape, %s walking: read as the simplified walk on %d of %d (want %d %%)" % [
					g, n, poses.size(), roundi(100.0 * float(want[g]))])


# 1h. (v55-walk-glide) the viewer: a suit near the game's player that it poses in its simplified walk (behind him) walks
# on its own steps; drawn in full, or after FAR_KEEP_MS without that walk, it keeps the game's pose; TN_FAR_POSE_NEAR=0:
# as before (the game's pose under the size's cutoff)
func _test_far_near() -> void:
	var v = _viewer(false, Vector3.ZERO, Vector3.ZERO)
	var s := _suit(Vector3(0.0, 0.0, 3.0))
	_check(not v._far_simple(s), "a suit 3 units from the game's player, no pose yet: the game's pose")
	var walk: Array = _lagged_poses(14, Vector2(1.0, 0.0), 0.0)[40]
	var full: Array = _lagged_poses(99, Vector2(1.0, 0.0), 0.0)[40]
	var now: int = v._ticks()
	v._far_note_pose(s, walk, now)
	_check(v._far_simple(s), "posed in the simplified walk (behind the player) 3 units away: on its own steps")
	v.far_near = false
	_check(not v._far_simple(s), "TN_FAR_POSE_NEAR=0: the game's pose (as before)")
	v.far_near = true
	v._far_note_pose(s, full, now)
	_check(not v._far_simple(s), "then drawn in full: the game's pose")
	v._far_note_pose(s, walk, now)
	s.set_meta("far_walk", now - v.FAR_KEEP_MS - 10)
	s.set_meta("far_game", -100000)
	_check(not v._far_simple(s), "no simplified walk for FAR_KEEP_MS: the game's pose")
	_check(Viewer.far_near_walk(1000, 900, 800) and not Viewer.far_near_walk(1000, 900, 950) and
			not Viewer.far_near_walk(1000 + Viewer.FAR_KEEP_MS, 900, 800), "far_near_walk: the last pose the walk, under FAR_KEEP_MS")
	v.free()


# 1e. the cost of a far suit's own steps in full (13/12 review: 60 a second each), and with the cap (FAR_OWN_HZ)
func _test_far_cost() -> void:
	var sgs := []
	for k in 30:
		var sg := SuitGait.new()
		sg.ground = func(_x: float, _y: float) -> float: return 0.0
		sg.glances = false
		sg.detail = 99
		sgs.append(sg)
	var t0 := Time.get_ticks_usec()
	var n := 0
	for i in 120:
		for k in sgs.size():
			var sg = sgs[k]
			var t := (i + 1) / 60.0
			sg.step(t + k, float(k), sg.zoff, 0.0, 1.0 / 60.0, t, 0.9, 0.0, 0, Vector2(1.0, 0.0))
			sg.pose()
			n += 1
	var us := float(Time.get_ticks_usec() - t0) / n
	var at60 := us * 30.0 / 1000.0
	var capped := at60 * Viewer.FAR_OWN_HZ / 60.0
	print("      one far suit's walk in full: %.1f us; 30 such suits every frame (60 a second): %.2f ms a frame, capped at %d a second: %.2f ms" % [
			us, at60, int(Viewer.FAR_OWN_HZ), capped])
	_check(Viewer.FAR_OWN_HZ <= 30.0 and capped <= 0.5 * at60 + 1e-6, "far suits' steps capped to half the work or less")


# 2b. (13/12 review) rolled past 90 degrees and looking ~87 degrees down, a sprite's across axis no longer turns about
func _test_steep_roll() -> void:
	var inc := FileAccess.get_file_as_string("res://steep_face.gdshaderinc")
	_check(inc.contains("xl *= dot(xl, r) < -1e-5 ? -1.0 : 1.0;"), "steep_face.gdshaderinc: the right axis turned to the across's side")
	for old in [false, true]:
		steep_old_side = old
		var worst := 1.0
		for i in 600:
			var p := deg_to_rad(84.0 + i * 0.01)
			for roll in [deg_to_rad(155.0), deg_to_rad(170.0), deg_to_rad(-160.0)]:
				var a := _steep_basis(_cam(p, 0.7, roll), true)
				var o := _steep_basis(_cam(p, 0.7, 0.0), true)
				worst = minf(worst, a.x.dot(o.x))
		if old:
			_check(worst < 0.0, "before: rolled 155 to 200 degrees it turned about (%.3f)" % worst)
		else:
			_check(worst > 0.9, "rolled 155 to 200 degrees, 84 to 90 down: across as unrolled (%.3f at worst)" % worst)
	steep_old_side = false


# 3b. (13/12 review) the sky's rows near straight up or down: no snap from level to the screen's
func _test_sky_vertical() -> void:
	var jump := 0.0
	var prev := Basis()
	for i in 4001:
		var p := deg_to_rad(89.0 + i * 0.00025)
		var b := Basis.from_euler(Vector3(-p, 0.6, deg_to_rad(40.0)))
		var r := Viewer.sky_row_axes(b, true)
		if i > 0:
			jump = maxf(jump, r.x.distance_to(prev.x))
		prev = r
	_check(jump < 0.01, "looking down from 89 to 90 degrees, rolled 40: the rows turn smoothly (%.4f at most a step)" % jump)


# 2. ---------------------------------------------------------------------------------------------------------------
# steep_face.gdshaderinc, ported (keep in step with it)
const STEEP_FROM := 0.8
const STEEP_FULL := 1.2
const STEEP_MAX := 1.31
static var steep_old_side := false


static func _cam(pitch_down: float, yaw: float, roll := 0.0) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-pitch_down, yaw, roll)), Vector3(0.0, 5.0, 0.0))


static func _steep_w(p: float, on: bool) -> float:
	return (1.0 if on else 0.0) * smoothstep(STEEP_FROM, STEEP_FULL, p)


static func _steep_basis(cam: Transform3D, on: bool) -> Basis:
	var up := Vector3.UP
	var r := up.cross(cam.basis.z)
	if not on:
		return Basis(r.normalized(), up, cam.basis.x.cross(up).normalized())
	var k := 1.0 - smoothstep(0.0, 0.3, r.length())
	var xl := Vector3(cam.basis.x.x, 0.0, cam.basis.x.z)
	if steep_old_side:                             # (the include before the 13/12 review: to see the test catch it)
		r = (r + k * 0.05 * xl + Vector3(1e-7, 0.0, 0.0)).normalized()
	else:
		xl *= -1.0 if xl.dot(r) < -1e-5 else 1.0
		r = (r + k * 0.05 * xl + Vector3(1e-7, 0.0, 0.0)).normalized()
	var f := up.cross(r)
	var p := asin(clampf(cam.basis.z.y, -1.0, 1.0))
	var t := minf(p, STEEP_MAX) * _steep_w(p, on)
	var u := cos(t) * up + sin(t) * f
	return Basis(r, u, r.cross(u))


static func _steep_effect(o: Vector3, xy: Vector2, mid: float, cam: Transform3D, on: bool) -> Vector3:
	if not on:
		return o + Vector3(xy.x, xy.y, 0.0)
	var view := cam.affine_inverse()
	var u := view.basis * _steep_basis(cam, on).y
	var d := Vector2(u.x, u.y).normalized() if Vector2(u.x, u.y).length() > 1e-5 else Vector2(0.0, 1.0)
	var ud := Vector3(d.x, d.y, 0.0)
	var rd := Vector3(d.y, -d.x, 0.0)
	var s := ud.lerp(view.basis * Vector3.UP, _steep_w(asin(clampf(cam.basis.z.y, -1.0, 1.0)), on))
	return o + rd * xy.x + ud * (xy.y - mid) + s * mid


# a point of the world on the screen (a 1:1 frustum: x, y over the depth)
static func _screen(cam: Transform3D, w: Vector3) -> Vector2:
	var v := cam.affine_inverse() * w
	return Vector2(v.x, v.y) / maxf(-v.z, 1e-4)


static func _screen_v(v: Vector3) -> Vector2:
	return Vector2(v.x, v.y) / maxf(-v.z, 1e-4)


func _test_steep_compile() -> void:
	for path in ["res://sprite.gdshader", "res://anim.gdshader", "res://anim_soft.gdshader"]:
		var sh: Shader = load(path)
		var names := []
		for u in sh.get_shader_uniform_list():
			names.append(u["name"])
		var want := "mid_y" if path.contains("anim") else "tex"
		_check(names.has(want), "%s compiles with the include (%d uniforms)" % [path.get_file(), names.size()])


# a plant 1 unit tall, 6 units ahead and below the eye along the view
func _plant_size(pitch: float, on: bool) -> Dictionary:
	var cam := _cam(pitch, 0.3)
	var foot := cam.origin - cam.basis.z * 6.0
	var b := _steep_basis(cam, on)
	var top := foot + b.y * 1.0
	var a := _screen(cam, foot)
	var c := _screen(cam, top)
	return {"h": a.distance_to(c) * 6.0, "up": b.y, "b": b}   # (x the distance: its height in units as seen)


func _test_steep_sprite() -> void:
	var same := true
	for i in 46:
		var p := deg_to_rad(float(i))
		for roll in [0.0, 0.4]:
			var cam := _cam(p, 1.1, roll)
			var a := _steep_basis(cam, true)
			var o := _steep_basis(cam, false)
			if not (a.x.is_equal_approx(o.x) and a.y.is_equal_approx(o.y)):
				same = false
	_check(same, "0 to 45 degrees down (the game's own range), rolled or not: the plants as before")
	var down_on: Dictionary = _plant_size(deg_to_rad(88.0), true)
	var down_off: Dictionary = _plant_size(deg_to_rad(88.0), false)
	var level: Dictionary = _plant_size(0.0, true)
	print("      a 1 unit plant seen 88 degrees down: %.2f of its height (before: %.2f; level: %.2f)" % [
			down_on["h"], down_off["h"], level["h"]])
	_check(down_off["h"] < 0.1, "before: a thin line from overhead")
	_check(down_on["h"] > 0.9, "now: nearly its whole height from overhead")
	var lowest := 1.0
	var jump := 0.0
	var prev: Vector3 = _plant_size(0.0, true)["up"]
	for i in range(1, 901):
		var u: Vector3 = _plant_size(deg_to_rad(i * 0.1), true)["up"]
		lowest = minf(lowest, u.y)
		jump = maxf(jump, u.distance_to(prev))
		prev = u
	_check(lowest > 0.25, "never flat on the ground (its top at least %.2f of its height up)" % lowest)
	_check(jump < 0.01, "no jump from 0 to 90 degrees down (at most %.4f a tenth of a degree)" % jump)
	var cam := _cam(PI / 2.0, 0.7)
	var b := _steep_basis(cam, true)
	_check(is_finite(b.x.x) and absf(b.x.length() - 1.0) < 1e-4, "straight down: its axes still defined")


func _test_steep_effect() -> void:
	var mid := 0.4                                   # a fireball 0.8 tall on its foot
	var same := true
	for i in 46:
		var cam := _cam(deg_to_rad(float(i)), 0.2)
		var o := Vector3(0.3, -1.0, -6.0)
		for c in [Vector2(-0.4, 0.0), Vector2(0.4, 0.8)]:
			if not _steep_effect(o, c, mid, cam, true).is_equal_approx(_steep_effect(o, c, mid, cam, false)):
				same = false
	_check(same, "0 to 45 degrees down, no roll: the effects as before")
	var cam := _cam(deg_to_rad(89.0), 0.2)
	var o := cam.affine_inverse() * (cam.origin - cam.basis.z * 6.0)      # its foot in the view
	var mid_on := _screen_v(_steep_effect(o, Vector2(0.0, mid), mid, cam, true))
	var mid_off := _screen_v(_steep_effect(o, Vector2(0.0, mid), mid, cam, false))
	var foot := _screen_v(o)
	var tall_on := _screen_v(_steep_effect(o, Vector2(0.0, 0.8), mid, cam, true)).distance_to(
			_screen_v(_steep_effect(o, Vector2(0.0, 0.0), mid, cam, true)))
	var tall_off := _screen_v(_steep_effect(o, Vector2(0.0, 0.8), mid, cam, false)).distance_to(foot)
	print("      89 degrees down: its middle %.3f from its foot on the screen (before %.3f), %.3f tall (before %.3f)" % [
			mid_on.distance_to(foot), mid_off.distance_to(foot), tall_on, tall_off])
	_check(mid_on.distance_to(foot) < 0.1 * mid_off.distance_to(foot), "from overhead its middle is over its foot")
	_check(absf(tall_on - tall_off) < 0.08 * tall_off, "the same size on the screen")
	# rolled 30 degrees, level: its height along the world's vertical on the screen, not the screen's
	var rc := _cam(0.0, 0.0, deg_to_rad(30.0))
	var ro := rc.affine_inverse() * Vector3(0.0, 5.0, -6.0)
	var dir := _screen_v(_steep_effect(ro, Vector2(0.0, 0.8), mid, rc, true)) - _screen_v(_steep_effect(ro, Vector2.ZERO, mid, rc, true))
	var world := _screen(rc, Vector3(0.0, 5.8, -6.0)) - _screen(rc, Vector3(0.0, 5.0, -6.0))
	_check(dir.normalized().dot(world.normalized()) > 0.999, "rolled: upright with the world, not with the screen")


# 3. ---------------------------------------------------------------------------------------------------------------
func _test_roll_sky() -> void:
	var level := Basis.from_euler(Vector3(-0.2, 0.9, 0.0))
	var rows := Viewer.sky_row_axes(level, true)
	_check(rows.x.is_equal_approx(level.x) and rows.y.is_equal_approx(level.y), "no roll: the sky's rows as before")
	var rolled := Basis.from_euler(Vector3(-0.2, 0.9, deg_to_rad(25.0)))
	var on := Viewer.sky_row_axes(rolled, true)
	var off := Viewer.sky_row_axes(rolled, false)
	# two points of the horizon, left and right of the view: their row (up over ahead, as ceiling_r takes it)
	var f := -rolled.z
	var hf := Vector3(f.x, 0.0, f.z).normalized()
	var side := hf.cross(Vector3.UP).normalized()
	var spread := []
	for ax in [on, off]:
		var a := []
		for sgn in [-1.0, 1.0]:
			var d: Vector3 = (hf + sgn * 0.5 * side).normalized()
			a.append(d.dot(ax.y) / d.dot(-ax.z))
		spread.append(absf(a[1] - a[0]))
	print("      rolled 25 degrees: the horizon's row from left to right differs by %.4f (before %.4f)" % [spread[0], spread[1]])
	_check(spread[0] < 1e-4, "rolled: the horizon on one row of the sky's haze (level bands)")
	_check(spread[1] > 0.1, "before: the bands slanted across the horizon")
	var up := Viewer.sky_row_axes(Basis.from_euler(Vector3(PI / 2.0, 0.3, 0.4)), true)
	_check(is_finite(up.x.x), "straight up: its rows still defined")


# water.gdshader's horizon, ported (keep in step with it). Pixels as FRAGCOORD: x right, y down the rows.
const VP := Vector2(1280.0, 720.0)


static func _px(proj: Projection, view: Transform3D, w: Vector4) -> Vector2:
	var v := view * Vector3(w.x, w.y, w.z) if w.w > 0.5 else view.basis * Vector3(w.x, w.y, w.z)
	var hp := proj * Vector4(v.x, v.y, v.z, w.w)
	return Vector2(0.5 + 0.5 * hp.x / hp.w, 0.5 - 0.5 * hp.y / hp.w) * VP


static func _horizon(cam: Transform3D, proj: Projection, on: bool) -> Array:
	var view := cam.affine_inverse()
	var fwd := -cam.basis.z
	var hd := (Vector3(fwd.x, 0.0, fwd.z) + Vector3(1e-6, 0.0, 0.0)).normalized()
	var p0 := _px(proj, view, Vector4(hd.x, hd.y, hd.z, 0.0))
	var dir := Vector2(1.0, 0.0)
	if on:
		var rt := hd.cross(Vector3.UP).normalized()
		var q := (hd + 0.2 * rt).normalized()
		var e := _px(proj, view, Vector4(q.x, q.y, q.z, 0.0)) - p0
		dir = e.normalized() if e.length() > 1e-3 else dir
	return [p0, dir]


static func _to_h(p: Vector2, p0: Vector2, dir: Vector2) -> Vector2:
	var q := p - p0
	return p0 + Vector2(q.dot(dir), q.dot(Vector2(-dir.y, dir.x)))


static func _from_h(p: Vector2, p0: Vector2, dir: Vector2) -> Vector2:
	var q := p - p0
	return p0 + dir * q.x + Vector2(-dir.y, dir.x) * q.y


# where the screen's mirror reads for the water at the reflection of hill (the hill mirrored in the water's plane y 0)
func _mirror_err(roll: float, on: bool) -> float:
	var cam := Transform3D(Basis.from_euler(Vector3(-0.08, 0.4, roll)), Vector3(0.0, 0.6, 0.0))
	var proj := Projection.create_perspective(70.0, VP.x / VP.y, 0.05, 4000.0)
	var view := cam.affine_inverse()
	var hz := _horizon(cam, proj, on)
	var worst := 0.0
	for k in 5:
		var hill := cam.origin + (-cam.basis.z * Vector3(1, 0, 1)).normalized().rotated(Vector3.UP, (k - 2) * 0.25) * 900.0
		hill.y = 25.0
		var refl := Vector3(hill.x, -hill.y, hill.z)
		var fh := _to_h(_px(proj, view, Vector4(refl.x, refl.y, refl.z, 1.0)), hz[0], hz[1])
		var src := _from_h(Vector2(fh.x, 2.0 * (hz[0] as Vector2).y - fh.y), hz[0], hz[1])
		worst = maxf(worst, src.distance_to(_px(proj, view, Vector4(hill.x, hill.y, hill.z, 1.0))))
	return worst


func _test_roll_water() -> void:
	var sh: Shader = load("res://water.gdshader")
	var names := []
	for u in sh.get_shader_uniform_list():
		names.append(u["name"])
	_check(names.has("view_rows"), "water.gdshader compiles (%d uniforms)" % names.size())
	var level_on := _mirror_err(0.0, true)
	var level_off := _mirror_err(0.0, false)
	var roll_on := _mirror_err(deg_to_rad(20.0), true)
	var roll_off := _mirror_err(deg_to_rad(20.0), false)
	print("      a far hill's reflection off the hill mirrored about the horizon, pixels of 720: level %.2f (before %.2f), rolled 20 degrees %.2f (before %.2f)" % [
			level_on, level_off, roll_on, roll_off])
	_check(absf(level_on - level_off) < 0.01, "no roll: the water's mirror as before")
	_check(roll_on < 3.0, "rolled: the hills mirrored about the horizon's own line")
	_check(roll_off > 30.0, "before: mirrored about a screen row, far off when rolled")

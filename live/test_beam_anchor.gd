# Test of the host's laser drawn by the co-op guest (coop_motion.gd anchor, TN_COOP_BEAM_ANCHOR), without the game.
# The host goes up at 20 units/s (his jets) and fires: each picture (every 25 ms, the online views' pace) the gun
# piece of his laser starts at his gun (0.04 forward, 0.12 aside, 0.01 up from his eye, coop_gun_flash.py) with a
# second piece end to end with it. The guest's window draws his eye (watching) or his suit (from the guest's own suit)
# 60 ms behind (viewer.gd CLOCK_DELAY), as the camera and the units are eased.
#  - "state": the piece is in the game's state with the view of its picture (watching, and from his own suit), in the
#    game's entity of an older piece 0.4 away (the old way eased it on from there);
#  - "flash": it came and went before the guest's view (viewer.gd _beam_flashes / 'BEAX'): drawn with the next view,
#    1 to 6 pictures late (25 to 150 ms; 'BEAX' is 250 ms at most).
# Checks: with the anchor its drawn start stays on the drawn gun (ERR_OK) while that picture is not yet reached, and
# where the game had it once it is; the piece after it stays joined; off, the old way: off the gun by more than
# ERR_OLD while that picture is not reached. And a standing host seen while the guest's camera is still on its way.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_beam_anchor.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const SPEED := Vector3(0.0, 20.0, 0.0)   # units/s (up: his jets, the owner's "in the air")
const DELAY := 60.0                       # ms the eye / suit is drawn behind
const STEP := 25.0                        # ms between two views (pictures)
const GUN := Vector3(0.04, 0.01, -0.12)   # gun from the eye (forward +x, up +y, aside)
const SUIT_EYE := Vector3(0.0, 0.5, 0.0)  # eye above the suit's place (coop_motion.gd SUIT_UP)
const ERR_OK := 0.02                      # units
const ERR_OLD := 0.25

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


var done := false


func _initialize() -> void:
	if TestGuard.stop(self):
		done = true


func _process(_delta: float) -> bool:              # (from the first frame: the camera then in the tree)
	if not done:
		done = true
		_all()
	return false


func _all() -> void:
	for watch in [true, false]:
		for late in [0, 1, 2, 6]:
			if watch and late == 0:
				var on := _run(true, 0, true)
				var off := _run(true, 0, false)
				_check(on[0] < ERR_OK, "watching, state piece (its entity an older piece's 0.4 away): off its gun at most %.4f with the anchor" % on[0])
				_check(off[0] > 0.3, "... without the anchor %.4f (eased on from the older piece)" % off[0])
				continue
			var a := _run(watch, late, true)
			var b := _run(watch, late, false)
			var tag := "%s, %s" % ["watching" if watch else "from his own suit", "state piece" if late == 0 else "flash %d pictures late" % late]
			_check(a[0] < ERR_OK, "%s: off its gun at most %.4f with the anchor (before its picture is reached)" % [tag, a[0]])
			_check(a[1] < ERR_OK, "%s: the next piece joined within %.4f" % [tag, a[1]])
			if late * STEP < DELAY:
				_check(b[0] > ERR_OLD or b[0] > a[0] + 0.1, "%s: without the anchor %.4f off its gun" % [tag, b[0]])
			else:
				_check(b[0] < ERR_OK, "%s: past its picture, where the game had it, as without the anchor (%.4f)" % [tag, b[0]])
	for anc in [true, false]:                  # the host's suit standing, the guest's camera still on its way
		var e := _still(anc)
		if anc:
			_check(e < ERR_OK, "standing host, the guest's camera 0.5 behind its view: his laser off his gun at most %.4f" % e)
		else:
			_check(e > ERR_OLD, "... without the anchor: %.4f (moved with the guest's camera)" % e)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# [worst error of the gun end against the drawn gun, worst gap at the joint]
func _run(watch: bool, late: int, anchor: bool) -> Array:
	var v = load("res://scripts/viewer.gd").new()
	v.guest_win = true
	v.smooth = true
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	v.world = Node3D.new()
	root.add_child(v.camera)
	root.add_child(v.world)
	var m = load("res://scripts/coop_motion.gd").new()
	m.v = v
	m.anchor = anchor
	m.follow = false
	v.coop_motion = m
	var suit := Node3D.new()
	root.add_child(suit)
	var start := Vector3(100.0, 50.0, 100.0)
	var t0 := 100000.0
	var eye_at := func(t: float) -> Vector3: return start + SPEED * ((t - t0) / 1000.0)
	var worst := 0.0
	var joint := 0.0
	var fired := -1
	var gun_k := Vector3.ZERO
	for k in 12:
		var tk := t0 + STEP * k                  # picture k's time (its due: tk + DELAY)
		var eye_k: Vector3 = eye_at.call(tk)
		var place_k := eye_k - SUIT_EYE
		if k == 3:
			fired = k
			gun_k = eye_k + GUN
		if k == 2 and late == 0:                 # (the game's entity of an older piece 0.4 away, taken again at k)
			v.beams[40] = [eye_k + GUN + Vector3(-0.4, 0.0, 0.0), eye_k + GUN + Vector3(0.8, 0.0, 0.0), 0x28]
		# the view of picture k comes at tk; the camera / suit drawn DELAY behind
		var now := tk
		v.cam_to = [eye_k if watch else start + Vector3(0, 0, -6), 0.0, 0.0]
		v.state_due = tk + DELAY
		v.camera.position = eye_at.call(now - DELAY) if watch else start + Vector3(0, 0, -6)
		suit.position = eye_at.call(now - DELAY) - SUIT_EYE
		suit.set_meta("sm", [[suit.position], [place_k], 0, 1.0, false, 0, true])
		v.smooth_nodes = [suit] as Array[Node3D]
		for mi in v.live_fx.values():
			mi.visible = false
		if k == 2 and late == 0:
			_mesh(v, 40)
			_capture(v, m, now)
			continue
		v.beams.clear()
		v.beam_flash.clear()
		var shown := fired >= 0 and k == fired + late
		var piece := [gun_k, gun_k + Vector3(1.2, 0.0, 0.0), 0x28]
		var piece2 := [gun_k + Vector3(1.2, 0.0, 0.0), gun_k + Vector3(2.4, 0.0, 0.0), 0x28]
		if shown and late == 0:
			v.beams[40] = piece
			v.beams[41] = piece2
			_mesh(v, 40)
			_mesh(v, 41)
		elif shown:
			v.beam_flash = [[40, piece, 0, true], [41, piece2, 0, true]]
			_mesh(v, -1)
			_mesh(v, -2)
		m.st.erase(-1)
		m.st.erase(-2)
		_capture(v, m, now)
		if not shown:
			continue
		var i0: int = 40 if late == 0 else -1
		var i1: int = 41 if late == 0 else -2
		for f in 5:                              # frames until the next view
			var tf := now + STEP * f / 5.0
			v.clock_stop = int(tf)
			var cam: Vector3 = eye_at.call(tf - DELAY)
			var drawn_gun: Vector3 = cam + GUN          # (watching: his eye; else the suit drawn as late, its eye)
			var s0 = m.st.get(i0)
			var d0: Vector3 = piece[0] if s0 == null else m._at(s0, tf)[0]
			var d1: Vector3 = piece[1] if s0 == null else m._at(s0, tf)[1]
			var s1 = m.st.get(i1)
			var e0: Vector3 = piece2[0] if s1 == null else m._at(s1, tf)[0]
			var reached: bool = tf >= float(fired) * STEP + t0 + DELAY
			var want: Vector3 = piece[0] if reached else drawn_gun
			worst = maxf(worst, d0.distance_to(want))
			joint = maxf(joint, d1.distance_to(e0))
	v.camera.queue_free()
	v.world.queue_free()
	suit.queue_free()
	v.free()
	return [worst, joint]


func _mesh(v, idx: int) -> void:
	var mi := MeshInstance3D.new()
	mi.set_meta("kind", 13)
	mi.mesh = ImmediateMesh.new()
	mi.visible = true
	v.world.add_child(mi)
	v.live_fx[idx] = mi


func _capture(v, m, now: float) -> void:
	v.clock_stop = int(now)
	m.capture()


# the host's suit standing at its place; the guest's camera 0.5 below its view's place (its way left): [worst error]
func _still(anchor: bool) -> float:
	var v = load("res://scripts/viewer.gd").new()
	v.guest_win = true
	v.smooth = true
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	v.world = Node3D.new()
	root.add_child(v.camera)
	root.add_child(v.world)
	var m = load("res://scripts/coop_motion.gd").new()
	m.v = v
	m.anchor = anchor
	m.follow = false
	var suit := Node3D.new()
	root.add_child(suit)
	var place := Vector3(100.0, 50.0, 100.0)
	suit.position = place
	var worst := 0.0
	for k in 4:
		var now := 100000.0 + STEP * k
		v.cam_to = [place + Vector3(0, 0, -6), 0.0, 0.0]
		v.camera.position = place + Vector3(0, -0.5, -6)
		v.state_due = now + DELAY
		suit.set_meta("sm", [[place], [place], 0, 1.0, false, 0])   # (settled: no lead flag, viewer.gd _unit_still)
		v.smooth_nodes = [suit] as Array[Node3D]
		for mi in v.live_fx.values():
			mi.visible = false
		v.beams.clear()
		var gun := place + SUIT_EYE + GUN
		if k == 3:
			v.beams[40] = [gun, gun + Vector3(1.2, 0.0, 0.0), 0x28]
			_mesh(v, 40)
		_capture(v, m, now)
		if k == 3:
			for f in 5:
				var tf := now + STEP * f / 5.0
				worst = maxf(worst, (m._at(m.st[40], tf)[0] as Vector3).distance_to(gun))
	v.camera.queue_free()
	v.world.queue_free()
	suit.queue_free()
	v.free()
	return worst

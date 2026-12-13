# Test: a beam not fired by the suit it ends at is not drawn from that suit (coop_motion.gd anchor). The guest stands on
# his own suit (his camera still). A suit (the host, a squadmate) jets up at 20 units/s and is drawn 60 ms behind its
# place; another shooter (an enemy: an eased standing suit, or no eased unit at all, a turret) fires a laser that ends at
# the moving suit's middle. Its shooter's end must stay where the game has it (or on the eased shooter), as it was
# before the anchor. And the moving suit's own laser still starts at its drawn gun, also drawn once after it went in the
# slot the guest's own gun flash had in the view before (coop_motion.gd guns, cleared only by the next frame).
#   godot --headless --audio-driver Dummy --path . --script res://live/test_beam_foe.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const SPEED := Vector3(0.0, 20.0, 0.0)
const DELAY := 60.0
const STEP := 25.0
const SUIT_EYE := Vector3(0.0, 0.5, 0.0)
const MIDDLE := Vector3(0.0, 0.35, 0.0)    # where a shot at a suit ends (its middle, coop_hud.gd _draw_lock)

var fails := 0
var checks := 0
var done := false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		done = true


func _process(_delta: float) -> bool:
	if not done:
		done = true
		for flash in [false, true]:
			for shooter_eased in [false, true]:
				var on := _run(flash, shooter_eased, true, false)
				var off := _run(flash, shooter_eased, true, true)
				var tag := "%s, shooter %s" % ["flash" if flash else "state beam", "an eased standing suit" if shooter_eased else "no eased unit"]
				_check(on < 0.02, "%s: its shooter's end off where it is drawn at most %.4f (anchor off: %.4f)" % [tag, on, off])
		var own := _run(false, false, false, false)
		_check(own < 0.02, "the moving suit's own laser: off its drawn gun at most %.4f" % own)
		var own_f := _run(true, false, false, false)
		_check(own_f < 0.02, "... drawn once after it went (flash): at most %.4f" % own_f)
		var stale := _run(true, false, false, false, true)
		_check(stale < 0.02, "... in the slot of the guest's own gun flash of the view before: at most %.4f" % stale)
		print("%d / %d checks passed" % [checks - fails, checks])
		quit(1 if fails else 0)
	return false


# worst distance of the beam's shooter end from where the shooter is drawn (foe: the enemy's shot at the moving suit;
# else the moving suit's own shot, its gun end against its drawn gun)
func _run(flash: bool, shooter_eased: bool, foe: bool, anchor_off: bool, stale_gun := false) -> float:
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
	m.anchor = not anchor_off
	m.follow = false
	v.coop_motion = m
	var suit := Node3D.new()
	root.add_child(suit)
	var enemy := Node3D.new()
	root.add_child(enemy)
	var start := Vector3(100.0, 50.0, 100.0)
	var enemy_place := start + Vector3(5.0, 0.0, 3.0)
	enemy.position = enemy_place
	var t0 := 100000.0
	var place_at := func(t: float) -> Vector3: return start + SPEED * ((t - t0) / 1000.0)
	var worst := 0.0
	var beam := []
	for k in 10:
		var tk := t0 + STEP * k
		var place_k: Vector3 = place_at.call(tk)
		var now := tk
		v.live_seen = k + 1
		if stale_gun and k == 2:                  # (his own gun's flash in slot -1 with the view before: gun_beam)
			var gd: Dictionary = m.guns
			gd[-1] = [Vector3.ZERO, Vector3.ZERO, 0x28, v.live_seen]
		v.cam_to = [start + Vector3(0, 0.5, -6), 0.0, 0.0]
		v.camera.position = start + Vector3(0, 0.5, -6)
		v.state_due = tk + DELAY
		suit.position = place_at.call(now - DELAY)
		suit.set_meta("sm", [[suit.position], [place_k], 0, 1.0, false, 0, true])
		enemy.set_meta("sm", [[enemy_place], [enemy_place], 0, 1.0, false, 0])
		var nodes: Array[Node3D] = [suit]
		if shooter_eased:
			nodes.append(enemy)
		v.smooth_nodes = nodes
		for mi in v.live_fx.values():
			mi.visible = false
		v.beams.clear()
		v.beam_flash.clear()
		if stale_gun and k == 2:
			_mesh(v, -1)                          # (drawn: its entry stays until a frame of the next view)
		var fired := k == 3
		if fired:
			if foe:
				beam = [enemy_place + SUIT_EYE, place_k + MIDDLE, 0x28]   # (the game's start: the gun, as the host's)
			else:
				beam = [place_k + SUIT_EYE + Vector3(0.04, 0.01, -0.12), place_k + SUIT_EYE + Vector3(3.0, 0.0, 0.0), 0x28]
			if flash:
				v.beam_flash = [[0x20000, beam, 0, true]]
				_mesh(v, -1)
			else:
				v.beams[40] = beam
				_mesh(v, 40)
		v.clock_stop = int(now)
		m.capture()
		if not fired:
			continue
		var i0: int = -1 if flash else 40
		for f in 5:
			var tf := now + STEP * f / 5.0
			var s0 = m.st.get(i0)
			var d0: Vector3 = beam[0] if s0 == null else m._at(s0, tf)[0]
			var want: Vector3 = enemy_place + SUIT_EYE if foe else place_at.call(tf - DELAY) + SUIT_EYE + Vector3(0.04, 0.01, -0.12)
			if tf >= tk + DELAY:
				want = beam[0]
			worst = maxf(worst, d0.distance_to(want))
	v.camera.queue_free()
	v.world.queue_free()
	suit.queue_free()
	enemy.queue_free()
	v.free()
	return worst


func _mesh(v, idx: int) -> void:
	var mi := MeshInstance3D.new()
	mi.set_meta("kind", 13)
	mi.mesh = ImmediateMesh.new()
	mi.visible = true
	v.world.add_child(mi)
	v.live_fx[idx] = mi

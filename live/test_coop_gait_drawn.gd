# Test of the co-op guest's gliding allies (viewer.gd gait_drawn, TN_COOP_GAIT_DRAWN), without the game: a suit on its
# own steps (the real _gait_game, its place eased by _smooth_capture / _live_smooth as in the guest's window, its
# packets' moves by _note_move) walks at 3 units/s with views every 25 ms, no view for 250 or 400 ms at 1 s (a gap:
# the suit drawn stops at the end of its lead, then catches up 0.75 or 1.2 units), then stops for real at 2 s (views go
# on, the same place); the unit's settling (unit_settle) on and off. Checks:
#  1. with TN_COOP_GAIT_DRAWN on its steps go as the suit drawn does: it moves under GLIDE_OK in all with its steps
#     nearly still (under GLIDE_VEL); off (the old way) over GLIDE_OLD after the gap: its legs still, the body gliding;
#  2. at the real stop, on and off: its steps' speed under 0.1 within 0.3 s, never a step backwards;
#  3. a suit new in the list takes the last GAIT's walk at once (_gaits_apply), off and in the host's window only at
#     the next GAIT;
#  4. the host's suit lost a moment: the game's player stays where it was (_far_eye), off the guest's own camera;
#  5. a far suit (steps 80 ms apart) put elsewhere (respawn, teleport) 1.2 units on in one packet: told by its packets
#     (_note_move), no burst of running steps (the real _gait_game; without the check: one at ~14 units/s); a catch-up
#     drawn at 10 units/s still steps; a walk from a GAIT over GAIT_GIVE_MS old is not given to a suit new in the list.
# No port, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_coop_gait_drawn.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")
const SuitGait = preload("res://scripts/suit_gait.gd")

const SPEED := 3.0            # units/s
const VIEW_MS := 25
const T0 := 10000
const GAP_AT := 11000         # no view from here (for gap_ms)
const STOP_AT := 12000
const END_AT := 12700
const GLIDE_VEL := 0.5        # units/s: its steps nearly still...
const GLIDE_OK := 0.05        # ... while the suit drawn goes this far at most (units; the steps' own easing: 0.03)
const GLIDE_OLD := 0.15       # (without the fix: 0.2 to 0.3 after each gap)

var fails := 0
var checks := 0
var done := false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _process(_delta: float) -> bool:
	if done:
		return false
	done = true
	if TestGuard.stop(self):
		return false
	for gap in [250, 400]:
		for settle in [true, false]:
			var on: Dictionary = _walk(true, gap, settle)
			var off: Dictionary = _walk(false, gap, settle)
			var nm := "gap %d ms, settle %s" % [gap, "on" if settle else "off"]
			_check(off["glide"] > GLIDE_OLD, "%s, off (the bug): the suit drawn glides %.3f units with its steps under %.1f units/s (drawn at up to %.2f units/s)" % [nm, off["glide"], GLIDE_VEL, off["glide_v"]])
			_check(on["glide"] < GLIDE_OK, "%s, on: it glides %.3f units so (%.2f)" % [nm, on["glide"], GLIDE_OK])
			_check(on["kept"] > 0 and off["kept"] == 0, "%s: steps kept going counted: %d on, %d off" % [nm, on["kept"], off["kept"]])
			_check(on["walk_min"] > 2.5, "%s, on: walking with views, its steps never under %.3f units/s" % [nm, on["walk_min"]])
			for r in [on, off]:
				var w: String = "on" if r == on else "off"
				_check(r["still_ms"] >= 0 and r["still_ms"] <= 300, "%s, %s: its steps under 0.1 unit/s %d ms after the real stop (300)" % [nm, w, r["still_ms"]])
				_check(r["back"] < 0.05, "%s, %s: no step backwards after the stop (%.3f units/s; the suit drawn goes back at up to %.3f)" % [nm, w, r["back"], r["drawn_back"]])
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(3.0, 0.0), Vector2(0.99, 0.0), Vector2(1.0, 0.0), 0.004) == Vector2.ZERO,
			"gait_drawn_vel: the suit drawn going back against the packets' last way (eased back after a stop): no steps")
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(3.0, 0.0), Vector2(1.012, 0.0), Vector2(1.0, 0.0), 0.004).is_equal_approx(Vector2(3.0, 0.0)),
			"gait_drawn_vel: no move in the packets, the suit drawn going on: its speed as drawn")
	_check(Viewer.gait_drawn_vel(Vector2(2.0, 0.0), Vector2(3.0, 0.0), Vector2(1.012, 0.0), Vector2(1.0, 0.0), 0.004) == Vector2(2.0, 0.0),
			"gait_drawn_vel: the packets' speed while they move it")
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(0.0, 3.0), Vector2(1.012, 0.0), Vector2(1.0, 0.0), 0.004).is_equal_approx(Vector2(3.0, 0.0)),
			"gait_drawn_vel: across the packets' last way (turning in the gap): its speed as drawn")
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(3.0, 0.0), Vector2(1.0004, 0.0), Vector2(1.0, 0.0), 0.004) == Vector2.ZERO,
			"gait_drawn_vel: the easing settling (0.1 unit/s): no steps")
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(3.0, 0.0), Vector2(1.4, 0.0), Vector2(1.0, 0.0), 0.08).is_equal_approx(Vector2(5.0, 0.0)),
			"gait_drawn_vel: a far suit running 5 units/s, steps 80 ms apart: its speed as drawn")
	_check(Viewer.gait_drawn_vel(Vector2.ZERO, Vector2(3.0, 0.0), Vector2(1.04, 0.0), Vector2(1.0, 0.0), 0.004).is_equal_approx(Vector2(10.0, 0.0)),
			"gait_drawn_vel: the catch-up after a gap (10 units/s drawn for a walk of 3): its speed as drawn (no cap at a run)")
	_test_teleport()
	_test_gaits_apply()
	_test_gaits_stale()
	_test_far_eye()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)
	return true


func _gk() -> Array:
	var d := SuitGait.new()
	var g := PackedFloat32Array([d.torso, d.shup, d.shw, d.hipw, d.uarm, d.farm, d.thigh, d.shin, d.footh, d.f1, d.f5,
			d.lead, d.toeout, d.walk, d.run, d.reach, d.w217, d.zoff, d.legtot, d.ts])
	return [g, 1, false, 0.9, 0.0, 0, PackedFloat32Array([0, 0, 0, 0, 0, 0]), Vector2(0.9, 0.0)]


# the viewer in the tree (the suit's pose looks for the camera) without its own frame's work
func _viewer_in_tree() -> Node:
	var s := GDScript.new()
	s.source_code = "extends \"res://scripts/viewer.gd\"\nfunc _ready() -> void:\n\tpass\nfunc _process(_d: float) -> void:\n\tpass\nfunc _input(_e: InputEvent) -> void:\n\tpass\n"
	s.reload()
	var v: Node = s.new()
	root.add_child(v)
	return v


func _walk(fix: bool, gap_ms: int, settle: bool) -> Dictionary:
	var v = _viewer_in_tree()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.coop_feel = feel
	v.guest_win = true
	v.gait_drawn = fix
	v.smooth = true
	v.unit_smooth = true
	v.unit_settle = settle
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	root.add_child(v.camera)
	v.camera.position = Vector3(50.0, 2.0, 25.0)
	v.camera.current = true
	var unit := Node3D.new()
	root.add_child(unit)
	unit.set_meta("soldier", true)
	unit.set_meta("gk", _gk())
	unit.set_meta("sp", Viewer.SuitParts.new())      # (no limbs to pose: the pose is not what is tested)
	unit.position = Vector3(50.0, 0.0, 30.0)
	v.live_extra[7] = unit
	v.live_ents[7] = [1]
	var m := {"detail": {"n": 2, "h": PackedFloat32Array([0.0, 0.0, 0.0, 0.0])}, "outer": {}}
	var clock := 500000
	var t := T0
	var next_view := t
	var ux := 50.0
	var r := {"glide": 0.0, "glide_v": 0.0, "walk_min": 1e9, "still_ms": -1, "back": 0.0, "drawn_back": 0.0, "kept": 0}
	var last_x := -1.0
	while t < END_AT:
		v.clock_stop = t
		if t >= next_view:
			ux = 50.0 + SPEED * (mini(t, STOP_AT) - T0) / 1000.0
			clock += VIEW_MS
			feel._clock(clock)
			v._state_clock(t)
			v._cam_target(Vector3(50.0, 2.0, 25.0), 0.0, 0.0)
			unit.set_meta("ez", 0.0)
			unit.set_meta("pkt", Vector2(ux, 30.0))
			v._note_move(unit, Vector2(ux, 30.0))
			unit.position = Vector3(ux, unit.position.y if unit.has_meta("gait") else 0.0, 30.0)
			v._smooth_capture()
			next_view = t + VIEW_MS
			if next_view >= GAP_AT and t < GAP_AT:
				next_view = GAP_AT + gap_ms
		v._live_smooth()
		v._gait_place(unit, t)
		v._gait_game(unit, m, 0.004)
		var vel: Vector2 = (unit.get_meta("gait") as Dictionary)["vel"]
		var x := unit.position.x
		var drawn := (x - last_x) / 0.004 if last_x >= 0.0 else 0.0
		if t >= T0 + 300 and drawn > 0.0 and vel.length() < GLIDE_VEL:
			r["glide"] += drawn * 0.004
			r["glide_v"] = maxf(r["glide_v"], drawn)
		if t >= T0 + 300 and t < STOP_AT and (t < GAP_AT or t > GAP_AT + gap_ms + 150):
			r["walk_min"] = minf(r["walk_min"], vel.length())
		if t >= STOP_AT:
			if r["still_ms"] < 0 and vel.length() < 0.1:
				r["still_ms"] = t - STOP_AT
			elif vel.length() >= 0.1:
				r["still_ms"] = -1                                 # (moving again: not still yet)
			r["back"] = maxf(r["back"], -vel.x)
			r["drawn_back"] = maxf(r["drawn_back"], -drawn)
		last_x = x
		t += 4
	r["kept"] = v.gait_n[0]
	v.camera.free()
	unit.free()
	v.free()
	return r


# 3. a suit new in the list: the last GAIT's walk at once in the guest's window (gait_drawn), else at the next GAIT
func _test_gaits_apply() -> void:
	for c in [["guest, on", true, true], ["guest, off", true, false], ["host", false, true]]:
		var v = Viewer.new()
		v.guest_win = c[1]
		v.gait_drawn = c[2]
		var old := Node3D.new()
		old.set_meta("soldier", true)
		v.live_extra[5] = old
		v.clock_stop = 50000
		v.live_gaits = {5: _gk(), 7: _gk()}
		v.live_gaits_t = {5: 49800, 7: 49800}
		v.live_gaits_new = true
		v._gaits_apply({5: [1]})
		var given_old := old.has_meta("gk")
		var fresh := Node3D.new()                     # (new in the list, no GAIT since)
		fresh.set_meta("soldier", true)
		v.live_extra[7] = fresh
		v._gaits_apply({5: [1], 7: [1]})
		var given := fresh.has_meta("gk")
		v._gaits_apply({5: [1], 7: [1]})
		var late: int = v.gait_n[3]
		if c[1] and c[2]:
			_check(given_old and given and late == 1, "%s: a suit new in the list gets its walk at once (%s), counted once (%d)" % [c[0], given, late])
		else:
			_check(given_old and not given and late == 0, "%s: a GAIT's walk given (%s), a suit new in the list only at the next GAIT (has it: %s)" % [c[0], given_old, given])
		v.live_gaits_new = true
		v._gaits_apply({5: [1], 7: [1]})
		_check(fresh.has_meta("gk"), "%s: the next GAIT gives it" % c[0])
		old.free()
		fresh.free()
		v.free()


# 4. the game's player in the guest's window: the host's suit; lost a moment, where it was (on), the guest's camera (off)
func _test_far_eye() -> void:
	for fix in [true, false]:
		var v = Viewer.new()
		v.camera = Camera3D.new()
		root.add_child(v.camera)
		v.camera.global_position = Vector3(0.0, 0.5, 14.0)
		v.guest_win = true
		v.gait_drawn = fix
		var hs := GDScript.new()
		hs.source_code = "extends Node\nvar host_ent := 7\nvar entity := 9\nvar state := 0\n"
		hs.reload()
		var hud := Node.new()
		hud.set_script(hs)
		v.add_child(hud)
		var host := Node3D.new()
		root.add_child(host)
		host.global_position = Vector3(50.0, 0.0, 0.0)
		v.live_extra[7] = host
		var seen: Vector3 = v._far_eye()
		v.live_extra.erase(7)                          # (the host's suit not in the list a moment)
		v.far_eye_frame = -1
		var lost: Vector3 = v._far_eye()
		if fix:
			_check(seen == Vector3(50.0, 0.0, 0.0) and lost == Vector3(50.0, 0.0, 0.0), "on: the host's suit lost, the game's player stays where it was %s (seen %s)" % [lost, seen])
		else:
			_check(seen == Vector3(50.0, 0.0, 0.0) and lost == v.camera.global_position, "off (the bug): the host's suit lost, the game's player is the guest's camera %s" % lost)
		host.free()
		v.camera.free()
		v.free()


# 5. a far suit put elsewhere between two of its steps (80 ms apart; packets every 40 ms): the real _note_move and
# _gait_game, no burst of running steps; without the packets' jump check (gait_jump_t taken away) the burst is there
func _test_teleport() -> void:
	for c in [["standing", 0.0, true], ["standing, no jump check", 0.0, false], ["walking 3 units/s", 3.0, true]]:
		var v = _viewer_in_tree()
		v.guest_win = true
		v.gait_drawn = true
		v.camera = Camera3D.new()
		root.add_child(v.camera)
		v.camera.position = Vector3(50.0, 2.0, 0.0)
		var unit := Node3D.new()
		root.add_child(unit)
		unit.set_meta("soldier", true)
		unit.set_meta("gk", _gk())
		unit.set_meta("sp", Viewer.SuitParts.new())
		var m := {"detail": {"n": 2, "h": PackedFloat32Array([0.0, 0.0, 0.0, 0.0])}, "outer": {}}
		var x := 50.0
		var top := 0.0
		var flagged := false
		for k in 16:
			var t := T0 + 40 * k
			v.clock_stop = t
			x += float(c[1]) * 0.04
			if k == 8:
				x += 1.2                                    # (put 1.2 units on in one packet)
			v._note_move(unit, Vector2(x, 30.0))
			flagged = flagged or unit.has_meta("gait_jump_t")
			if not c[2]:
				unit.remove_meta("gait_jump_t")
			unit.position = Vector3(x, 0.0, 30.0)
			if k % 2 == 0:                                  # (its steps every 80 ms)
				v._gait_game(unit, m, 0.08)
				if k >= 8:
					top = maxf(top, ((unit.get_meta("gait") as Dictionary)["vel"] as Vector2).length())
		if c[2]:
			_check(flagged and top < float(c[1]) + 1.0, "%s, put 1.2 units on: told by its packets, its steps at most %.2f units/s" % [c[0], top])
		else:
			_check(top > 5.0, "%s (the finding): a burst of steps at %.2f units/s" % [c[0], top])
		v.camera.free()
		unit.free()
		v.free()


# 5. a suit new in the list: a walk from a GAIT long gone (its index maybe someone else's now) is not given
func _test_gaits_stale() -> void:
	var v = Viewer.new()
	v.guest_win = true
	v.gait_drawn = true
	v.clock_stop = 50000
	var a := Node3D.new()
	a.set_meta("soldier", true)
	var b := Node3D.new()
	b.set_meta("soldier", true)
	v.live_extra[5] = a
	v.live_extra[7] = b
	v.live_gaits = {5: _gk(), 7: _gk()}
	v.live_gaits_t = {5: 50000 - Viewer.GAIT_GIVE_MS - 500, 7: 49500}
	v._gaits_apply({5: [1], 7: [1]})
	_check(not a.has_meta("gk") and b.has_meta("gk") and v.gait_n[3] == 1,
			"a walk from a GAIT %d ms old is not given (%s), one 500 ms old is (%s)" % [Viewer.GAIT_GIVE_MS + 500, a.has_meta("gk"), b.has_meta("gk")])
	a.free()
	b.free()
	v.free()

# Test of a unit seen by the watching guest when it stops (viewer.gd _smooth_capture, _unit_still, _unit_drawn,
# _unit_lead_x, coop_feel.gd amax), without the game: views at the game's pace (steps of 13 to 17 ms) on time (0 to
# 2 ms late), late (0 to 30 ms), and a game that pauses (its clock stopped 3 s, the same picture again meanwhile) at
# the stop; the guest drawing 250 frames a second. A unit walks 1.5 s at 4 units/s and stops; "half": one the game
# moves every other picture (its walk must keep its lead: no more halts than without the fix). A view of the same
# picture 8 ms after each one, as the host's views come more often than the game's pictures: it puts the unit where
# the game has it, as _live_place does; with the fix the unit never jumps back (BACK_OK).
# Checks, from when the first picture after the stop is due ("half": the second, the first leaves it where it was
# anyway; in the pause: once the pause is seen, clock_pause_ms,
# and eased back, STILL_EASE): with TN_COOP_UNIT_SETTLE on (unit_settle) never past its last place by more than
# OVER_OK; off, the old way: still past it by more than OVER_OLD.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_spec_unit.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const OVER_OK := 0.002        # units
const OVER_OLD := 0.03       # (0.08 to 0.09 on time; 0.034 to 0.07 with late pictures or every other picture)
const SPEED := 4.0            # units/s
const BACK_OK := 0.01         # units in a frame (easing back past its place: 0.004 at most)

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var halts := {}
	for sc in ["walk", "half", "pause"]:
		for jit in [2, 8, 30]:
			for fix in [true, false]:
				var r := _run(sc, jit, fix)
				halts["%s%d%s" % [sc, jit, fix]] = r
	for jit in [2, 8, 30]:                     # (the walk itself: the fix stops no unit that still walks)
		var on: int = halts["half%dtrue" % jit]
		var off: int = halts["half%dfalse" % jit]
		_check(on <= off + 2, "half, late 0-%d ms: frames the walking unit stood still: %d with the fix, %d without" % [jit, on, off])
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _run(sc: String, jit: int, fix: bool) -> int:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.coop_feel = feel
	v.guest_win = true
	v.smooth = true
	v.unit_smooth = true
	v.unit_settle = fix
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	var unit := Node3D.new()
	v.live_extra[7] = unit
	v.live_ents[7] = [2]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var clock := 500000
	var k := 0
	var ux := 50.0                 # the unit's place in the game
	var t_stop := 13000            # it stops (our ms)
	var t := 10000
	var next_pic := t
	var base_t := t
	var moves := 0
	var check_from := -1.0         # when the first picture after the stop is due ("half": the second)
	var after := 0
	var worst := 0.0               # past its last place from then on
	var over := 0.0                # ... from the stop
	var halts := 0
	var last_dx := -1.0
	var dup_at := -1               # a view of the same picture (the host's views come more often than pictures)
	var back := 0.0                # the biggest step back of a frame
	while t < t_stop + 4500:
		v.clock_stop = t
		if t >= next_pic:
			var step := 13 + (k % 3) * 2
			k += 1
			var paused: bool = sc == "pause" and t >= t_stop and t < t_stop + 3000
			if not paused:
				clock += step
			if t < t_stop and t >= t_stop - 1500 and not paused:
				moves += 1
				if sc != "half" or moves % 2 == 0:
					ux += SPEED * (step if sc != "half" else step * 2) / 1000.0
			feel._clock(clock)
			v._state_clock(t)
			v._cam_target(Vector3(100.0, 5.0, 100.0), 0.0, 0.0)
			unit.position = Vector3(ux, 0.0, 30.0)
			v._smooth_capture()
			if t >= t_stop:
				after += 1
			if t >= t_stop and check_from < 0.0 and after >= (2 if sc == "half" else 1):
				check_from = maxf(float(t), v.state_due)
				if sc == "pause":
					check_from = float(t_stop) + v.clock_pause_ms + v.STILL_EASE + 20.0
			base_t += 13 + (k % 3) * 2
			next_pic = maxi(base_t + rng.randi_range(0, jit), t + 1)
			dup_at = t + 8 if t + 8 < next_pic else -1
		elif dup_at >= 0 and t >= dup_at:
			dup_at = -1
			v._state_clock(t)
			v._cam_target(Vector3(100.0, 5.0, 100.0), 0.0, 0.0)
			unit.position = Vector3(ux, 0.0, 30.0)      # (each view places the units where the game has them)
			v._smooth_capture()
		v._live_smooth()
		var dx := unit.position.x
		if t >= t_stop:
			over = maxf(over, dx - ux)
		if check_from >= 0.0 and float(t) >= check_from:
			worst = maxf(worst, dx - ux)
		if t > t_stop - 1300 and t < t_stop - 100 and last_dx >= 0.0 and is_equal_approx(dx, last_dx):
			halts += 1
		if t > t_stop - 1400 and last_dx >= 0.0:
			back = maxf(back, last_dx - dx)
		last_dx = dx
		t += 4
	var name := "%s, late 0-%d ms, settle %s" % [sc, jit, "on" if fix else "off"]
	var info := "(lead %.1f ms, step %.1f ms): past its place %.4f unit from one picture after the stop, %.4f from the stop; biggest step back in a frame %.4f" % [feel.lead, feel.step_med, worst, over, back]
	_check(worst < OVER_OK if fix else worst > OVER_OLD, "%s %s" % [name, info])
	if fix:
		_check(back < BACK_OK, "%s: no jump back (%.4f unit in a frame)" % [name, back])
	v.camera.free()
	unit.free()
	v.free()
	return halts

# Test of the watching guest's camera after the host stops (viewer.gd _state_clock, _cam_target, _cam_settle, _cam_a,
# coop_feel.gd _clock / amax), without the game: views at the game's pace (steps of 13 to 17 ms, 0 to 2 / 8 / 30 ms
# late), the guest drawing 250 frames a second, and a tiny camera change every 2.5 s while the host stands.
# Scenarios: a heading jump of 33.75 deg in one picture, a mouse turn (300 deg/s for 0.3 s) and a dead stop, the start
# of watching (40 deg and a unit away), a walk at 4 units/s and a stop (the camera's place), and the guest's own suit
# walking then standing while he goes on turning (his camera's place and his body's), and a mouse turn the game
# pauses on (its clock stopped 3 s, the same picture again meanwhile, no picture with the same camera before it).
# And with it on, the yaw never past the host's after the stop (over), save in the pause (no picture said it stopped).
# Checks, from 0.4 s after the stop: with TN_COOP_LEAD_SETTLE on (lead_settle) the yaw within 0.05 deg of the host's
# and the place within 0.002 unit; off, the old way: held past it (over 1 deg, over 0.02 unit).
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_spec_yaw.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const YAW_OK := 0.05          # deg
const YAW_OLD := 1.0
const PLACE_OK := 0.002       # units
const PLACE_OLD := 0.02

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
	for sc in ["abrupt", "mouse", "start", "walkstop", "own", "pause"]:
		for jit in [2, 8, 30]:
			for fix in [true, false]:
				_run(sc, jit, fix)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _run(sc: String, jit: int, fix: bool) -> void:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.coop_feel = feel
	v.smooth = true
	v.lead_settle = fix
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	var body: Node3D = null
	if sc == "own":
		feel.own = true
		body = Node3D.new()
		body.set_meta("soldier", true)
		body.set_meta("player_body", true)
		v.live_player_node = body
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var clock := 500000
	var k := 0
	var hy := 0.0                  # the host's yaw (rad)
	var hx := 100.0                # ... and his camera's x
	var pt := 0.0
	var t_ev := 13000              # the event (our ms)
	var t_stop := t_ev + (300 if sc in ["mouse", "pause"] else 0)
	var t := 10000
	var next_pic := t
	var base_t := t
	var bump_next := t_ev + 2500
	var worst_yaw := 0.0           # from 0.4 s after the stop
	var worst_place := 0.0
	var worst_body := 0.0
	var over := 0.0                # past the host's yaw, its way, from the stop
	while t < t_ev + 12000:
		v.clock_stop = t
		if t >= next_pic:
			var step := 13 + (k % 3) * 2            # the game's step: 13, 15, 17 ms
			k += 1
			var rel := t - t_ev
			if not (sc == "pause" and rel >= 300 and rel < 3300):
				clock += step                       # (paused: the same picture again, its clock stopped)
			if sc == "abrupt" and rel >= 0 and hy == 0.0:
				hy = deg_to_rad(33.75)
			elif sc in ["mouse", "pause"] and rel >= 0 and rel < 300:
				hy += deg_to_rad(300.0) * step / 1000.0
			elif sc == "start" and rel >= 0 and hy == 0.0:
				hy = deg_to_rad(40.0)
				hx += 1.0
			elif (sc == "walkstop" or sc == "own") and rel >= -1500 and rel < 0:
				hx += 4.0 * step / 1000.0
			if sc == "own":
				hy += deg_to_rad(60.0) * step / 1000.0  # (he goes on turning: views that only turn him)
			if t >= bump_next and not (sc == "pause" and rel >= 300 and rel < 3300):                      # (the host standing: a camera that differs, now and then)
				bump_next += 2500
				pt += 0.0002
			feel._clock(clock)
			v._state_clock(t)
			v._cam_target(Vector3(hx, 5.0, 100.0), hy, pt)
			if body != null:
				body.set_meta("pkt", Vector2(hx, 100.0))
				body.set_meta("ez", 4.5)
				body.rotation.y = hy
				v._own_body_capture()
			base_t += 13 + (k % 3) * 2
			next_pic = maxi(base_t + rng.randi_range(0, jit), t + 1)
		var a: float = v._cam_a(float(t))
		var yaw: float = lerp_angle(v.cam_from[1], v.cam_to[1], a)
		var px: float = lerpf((v.cam_from[0] as Vector3).x, (v.cam_to[0] as Vector3).x, a)
		var bx := hx
		if body != null and body.has_meta("own_to"):
			var at: Array = v._own_body_at(body, float(t))
			body.set_meta("own_drawn", at)          # (as _own_body_place: the next view eased from here)
			bx = (at[0] as Vector2).x
		if t >= t_stop and sc != "own":
			over = maxf(over, rad_to_deg(wrapf(yaw - hy, -PI, PI)))
		if t - t_stop >= 400:
			if sc != "own":                         # (his own look is turned by coop_feel, not by the views)
				worst_yaw = maxf(worst_yaw, absf(rad_to_deg(wrapf(yaw - hy, -PI, PI))))
			worst_place = maxf(worst_place, absf(px - hx))
			worst_body = maxf(worst_body, absf(bx - hx))
		t += 4
	var name := "%s, late 0-%d ms, settle %s" % [sc, jit, "on" if fix else "off"]
	var info := "(lead %.1f ms, step %.1f ms): yaw %.3f deg, place %.4f, body %.4f, over %.3f deg" % [feel.lead, feel.step_med, worst_yaw, worst_place, worst_body, over]
	if sc in ["abrupt", "mouse", "start"]:
		_check((worst_yaw < YAW_OK and over < YAW_OK) if fix else worst_yaw > YAW_OLD, "%s %s" % [name, info])
	elif sc == "pause":                         # (no picture told it the turn had stopped: past it until the pause)
		_check(worst_yaw < YAW_OK if fix else worst_yaw > YAW_OLD, "%s %s" % [name, info])
	elif sc == "walkstop":
		_check(worst_place < PLACE_OK if fix else worst_place > PLACE_OLD, "%s %s" % [name, info])
	else:
		_check(worst_place < PLACE_OK and worst_body < PLACE_OK if fix else worst_place > PLACE_OLD, "%s %s" % [name, info])
	v.camera.free()
	if body != null:
		body.free()
	v.free()

# Probe of the watching guest's camera from the start of watching (viewer.gd _state_clock, _cam_target, _cam_a,
# coop_feel.gd _clock / amax), without the game: the host turns at 90 deg/s without a stop, the game's pictures every
# 13 to 17 ms, each view on its way to the guest's window for a base time plus a random part (on one PC, online), and in
# "burst" the first second slower (views late by up to 150 ms more meanwhile, as when a link is loaded at the start).
# The guest draws 250 frames a second. For each second after the first view: the frames whose yaw step is off the
# host's steady turn by more than STEP_BAD of it ("jerky" frames, %).
# What it shows (13/12/2026): the camera's own easing is smooth from its first second on a steady link, and after a
# burst it is smooth again within the next second: a view "not smooth at first, smooth after a while" of several
# seconds is not this easing settling (see coop_rate.gd HELD_MS: the view rate cut by a window that stood still).
# Checks: from the 2nd second on, at most JERK_OK % jerky frames; without a burst, the first second too.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_spec_start.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const RATE := 90.0            # deg/s
const STEP_BAD := 0.5         # a frame's yaw step off the steady one by more than half of it
const JERK_OK := 3.0          # %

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
	var quick := OS.get_environment("TN_TEST_QUICK") == "1"
	for net in [[2, 6, false], [30, 15, false], [30, 15, true], [60, 40, true]]:
		for seed in ([3] if quick else [3, 11, 29]):
			_run(net[0], net[1], net[2], seed)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _run(base: int, jit: int, burst: bool, seed: int) -> void:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.coop_feel = feel
	v.smooth = true
	v.smooth_clock = true
	v.ease_mode = 0
	v.camera = Camera3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var clock := 500000
	var k := 0
	var t0 := 10000
	var pics: Array = []           # [arrival (our ms), clock, yaw]
	var tg := t0
	var hy := 0.0
	while tg < t0 + 12000:         # the game's pictures and when each view reaches the guest
		var step := 13 + (k % 3) * 2
		k += 1
		tg += step
		clock += step
		hy += deg_to_rad(RATE) * step / 1000.0
		var late := base + rng.randi_range(0, jit)
		if burst and tg - t0 < 1000:
			late += rng.randi_range(0, 150)
		pics.append([tg + late, clock, hy])
	pics.sort_custom(func(a, b): return a[0] < b[0])
	var newest := -1               # (a view older than one already taken: ENet's unreliable channel drops it)
	var i := 0
	var t := t0
	var last_yaw := NAN
	var start_t := -1
	var bins := {}                 # second after the first view -> [frames, jerky]
	var ideal := deg_to_rad(RATE) * 4.0 / 1000.0
	while t < t0 + 12000:
		v.clock_stop = t
		while i < pics.size() and int(pics[i][0]) <= t:
			var p: Array = pics[i]
			i += 1
			if int(p[1]) <= newest:
				continue
			newest = int(p[1])
			if start_t < 0:
				start_t = t
			feel._clock(int(p[1]))
			v._state_clock(t)
			v._cam_target(Vector3(100.0, 5.0, 100.0), float(p[2]), 0.0)
		if start_t >= 0:
			var a: float = v._cam_a(float(t))
			var yaw: float = lerp_angle(v.cam_from[1], v.cam_to[1], a)
			if not is_nan(last_yaw):
				var s := int((t - start_t) / 1000)
				var b: Array = bins.get(s, [0, 0])
				b[0] += 1
				if absf(wrapf(yaw - last_yaw, -PI, PI) - ideal) > STEP_BAD * ideal:
					b[1] += 1
				bins[s] = b
			last_yaw = yaw
		t += 4
	var pct := func(s0: int, s1: int) -> float:
		var n := 0
		var j := 0
		for s in range(s0, s1):
			if bins.has(s):
				n += bins[s][0]
				j += bins[s][1]
		return 100.0 * j / maxf(n, 1.0)
	var first: float = pct.call(0, 1)
	var second: float = pct.call(1, 2)
	var rest: float = pct.call(2, 11)
	var name := "base %d ms + 0-%d%s, seed %d: jerky frames 1st s %.1f %%, 2nd s %.1f %%, after %.1f %% (delay %.0f ms)" % [
			base, jit, " + start burst" if burst else "", seed, first, second, rest, feel.delay]
	_check(rest <= JERK_OK and second <= JERK_OK and (burst or first <= JERK_OK), name)
	v.camera.free()
	v.free()

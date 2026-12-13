# Test of the co-op guest's easing clock when the host's game runs slower than ours (viewer.gd _state_clock with
# TN_COOP_CLOCK_FOLLOW, coop_feel.gd _clock), without the game: views at the game's pace with a little jitter.
#  - a game clock 1 % slow for 60 s: with the switch on, the views stay due ahead of their arrival and the delay under
#    its most; off, the old latch (the delay at DELAY_MAX, every view due before it came: hold and snap)
#  - views 150 ms later for good (a slower route): on, due ahead again within 7 s; off, still due late 7 to 12 s after
#  - views 80 ms later for 6 s, then on time again: on, the view not thrown forward by it (the game's way in 10 states)
#  - a game at our pace: on and off give the very same state_due at every view (nothing changed there)
#  - the host's window (guest_win false: films with TN_SMOOTH=2): on and off the same, even 1 % slow
#  - coop_feel.gd has no test-only clock skew (TN_EASE_SKEW, removed before a release)
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_coop_clock_follow.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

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
	# a game 1 % slow, 16 ms steps (a local session)
	var on := _run(true, true, 0.01, 16, 0.0)
	var off := _run(false, true, 0.01, 16, 0.0)
	_check(on["late_pct"] == 0.0, "slow 1 %%, on: no view due before it came in the last 30 s (%.1f %%)" % on["late_pct"])
	_check(on["dmax"] < 110.0, "slow 1 %%, on: the delay under its most (at most %.1f ms)" % on["dmax"])
	_check(off["late_pct"] > 90.0, "slow 1 %%, off: views due before they came, as before (%.1f %%)" % off["late_pct"])
	_check(off["dlast"] >= 119.9, "slow 1 %%, off: the delay at its most, as before (%.1f ms)" % off["dlast"])
	# online: fewer states (25 ms steps), 0.8 % slow, more jitter
	on = _run(true, true, 0.008, 25, 0.0, 12)
	off = _run(false, true, 0.008, 25, 0.0, 12)
	_check(on["late_pct"] == 0.0, "online slow 0.8 %%, on: no view due before it came (%.1f %%)" % on["late_pct"])
	_check(off["late_pct"] > 50.0, "online slow 0.8 %%, off: views due before they came, as before (%.1f %%)" % off["late_pct"])
	# views 150 ms later for good from 20 s on, at our pace (online)
	on = _run(true, true, 0.0, 25, 150.0, 12)
	off = _run(false, true, 0.0, 25, 150.0, 12)
	_check(on["late_after5"] == 0.0, "+150 ms, on: due ahead again 7 s after (%.1f %% late 7-12 s after)" % on["late_after5"])
	_check(off["late_after5"] > 25.0, "+150 ms, off: still due late 7-12 s after, as before (%.1f %%)" % off["late_after5"])
	# views 80 ms later for 6 s from 20 s on, then on time again (online): what clk_off went up by let go slowly
	on = _run(true, true, 0.0, 25, 80.0, 12, 26000.0)
	off = _run(false, true, 0.0, 25, 80.0, 12, 26000.0)
	_check(on["skip"] < off["skip"] + 15.0, "+80 ms for 6 s, on: no throw forward after (%.1f ms of the game in 10 states, off %.1f)" % [on["skip"], off["skip"]])
	# at our pace: the very same
	on = _run(true, true, 0.0, 16, 0.0)
	off = _run(false, true, 0.0, 16, 0.0)
	_check(on["dues"] == off["dues"], "our pace: on and off the same state_due at all %d views" % on["dues"].size())
	_check(on["late_pct"] == 0.0, "our pace: no view due before it came (%.1f %%)" % on["late_pct"])
	# the host's window: the switch changes nothing
	on = _run(true, false, 0.01, 16, 0.0)
	off = _run(false, false, 0.01, 16, 0.0)
	_check(on["dues"] == off["dues"], "host window, slow 1 %: on and off the same state_due")
	var props := []
	for pr in load("res://scripts/coop_feel.gd").get_script_property_list():
		props.append(str(pr["name"]))
	_check(not props.has("skew") and not props.has("skew_c0") and props.has("delay"),
			"coop_feel.gd: the test-only clock skew (TN_EASE_SKEW) gone, a release takes the stamps' clock as it is")
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# slow: the game clock this much slower than ours; step: the game's step (ms); jump: ms all views come later from 20 s
func _run(follow: bool, guest: bool, slow: float, step: int, jump: float, jit: int = 6, jump_end: float = INF) -> Dictionary:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.clock_follow_on = follow
	v.guest_win = guest
	v.smooth_clock = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 38
	var clock := 500000
	var real := 10000.0                                   # our ms when the game made the state
	var dues := []
	var late := 0
	var n := 0
	var late5 := 0
	var n5 := 0
	var dmax := 0.0
	var t_end := 60000.0
	var t := 0
	var t_last := 0
	var due_last := -1.0
	var lost: Array = []
	var skip := 0.0
	while real - 10000.0 < t_end:
		clock += step
		real += float(step) / (1.0 - slow)
		var el := real - 10000.0
		t = int(real + 4.0 + float(rng.randi_range(0, jit)) + (jump if el > 20000.0 and el < jump_end else 0.0))
		t = maxi(t, t_last)                              # (views come in order)
		t_last = t
		v.clock_stop = t                                  # (the viewer's clock frozen at our t: _ticks)
		feel._clock(clock)
		v._state_clock(t)
		dues.append(v.state_due)
		var cd: float = maxf(v.state_due, float(t) + 1.0)   # (the camera there: _cam_target)
		if el > 12000.0 and due_last > 0.0:
			lost.append(float(step) - (cd - due_last))         # (the game's ms shown in none of ours)
			if lost.size() > 10:
				lost.pop_front()
			skip = maxf(skip, lost.reduce(func(a, b): return a + b, 0.0))
		due_last = cd
		if el > 30000.0:
			n += 1
			dmax = maxf(dmax, feel.delay)
			if v.state_due - float(t) <= 1.0:
				late += 1
		if el > 27000.0 and el < 32000.0:
			n5 += 1
			if v.state_due - float(t) <= 1.0:
				late5 += 1
	var r := {"late_pct": 100.0 * late / maxf(n, 1), "dmax": dmax, "dlast": feel.delay, "dues": dues,
			"late_after5": 100.0 * late5 / maxf(n5, 1), "skip": skip}
	v.free()
	return r

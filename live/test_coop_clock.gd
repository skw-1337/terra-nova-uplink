# Test of the view clock after the game stood still (viewer.gd _state_clock, coop_feel.gd _clock), without the game:
# views at the game's pace, a 3 s pause (game clock stopped, real time on), then the game again. Checks: the state
# right after the pause is taken afresh (state_due 0), the ones after it are due in the future again, the delay is not
# pushed to its most; with TN_COOP_PAUSE_REBASE off (clock_pause_on false), the old way (due in the past for minutes).
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_coop_clock.gd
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
	for on in [true, false]:
		_run(on)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _run(on: bool) -> void:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	v.clock_pause_on = on
	v.smooth_clock = true
	var t := 10000
	var clock := 500000
	var due_ahead := []
	var dmax := 0.0
	for i in 400:
		if i == 200:
			t += 3000                                    # the game stands still 3 s
		t += 25
		clock += 25
		v.clock_stop = t                                  # (the viewer's clock frozen at our t: _ticks)
		feel._clock(clock)
		v._state_clock(t)
		if i > 200:
			dmax = maxf(dmax, feel.delay)
		if i == 200:
			_check(v.state_due == 0.0 if on else v.state_due > 0.0, "%s: the state after the pause %s" % [on, "taken afresh" if on else "by the old clock"])
		if i > 205:
			due_ahead.append(v.state_due - float(t))
	var ahead: float = due_ahead.min()
	if on:
		_check(ahead > 0.0, "on: every view after it due ahead (least %.1f ms)" % ahead)
		_check(dmax < 60.0, "on: the delay not pushed up after it (at most %.1f ms)" % dmax)
	else:
		_check(ahead < -1000.0, "off: views due in the past as before (%.1f ms)" % ahead)
		_check(dmax > 100.0, "off: the delay pushed up as before (%.1f ms)" % dmax)
	v.free()

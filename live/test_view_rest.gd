# Test of the view's small drifts of 14/12/2026 ("rarely, with no input, the view moves a few pixels by itself and
# stays", host and guest), window side, without the game:
#  1. view_drift.gd "look: first 'M' after N s quiet": the first 'M' after a second with none, whatever its size, once;
#     not for the 'M's of a move going on; TN_VIEW_FIRST_M_LOG off: none.
#  2. viewer.gd _play_rest_drop: the mouse's sub-count rest dropped after REST_DROP_MS with nothing added to it; a
#     mouse's one-count jitter long after then sends no 'M' (before: rest + jitter = a turn that stayed). Kept while it
#     changes (a move, a key turn). TN_VIEW_REST_DROP off: kept, as before. _live_update calls it.
#  3. pad_map.gd look_step: the look stick starts past 0.25, stops under 0.2 (its dead zone as it comes); sticks() at
#     rest with it; TN_VIEW_STICK_HYST off: the dead zone alone. view_drift.gd: a stick held past 0.2 is input then.
#  4. coop_net.gd _pad_due: the guest's all-zero 'P' sent three times once his pad rests; TN_VIEW_PAD_ZERO off: once.
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_view_rest.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const ViewDrift := preload("res://scripts/view_drift.gd")
const PadMap := preload("res://scripts/pad_map.gd")

var fails := 0
var checks := 0
var lines: Array = []


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_first_m()
	_rest_drop()
	_stick()
	_pad_zero()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _count(prefix: String) -> int:
	var n := 0
	for l in lines:
		if str(l).begins_with(prefix):
			n += 1
	return n


# ---- 1. the first 'M' after a quiet second
func _first_m() -> void:
	for on in [true, false]:
		lines = []
		var d: RefCounted = ViewDrift.new()
		d.on = true
		d.first_on = on
		d.out = func(s: String) -> void: lines.append(s)
		var t := 5000
		d.mouse(Vector2(40, 0), t)
		d.sent_m(40, 0, t)                              # (the very first: after "ever")
		lines = []
		for i in 30:                                   # a move going on: 'M' every 15 ms
			t += 15
			d.mouse(Vector2(6, 0), t)
			d.sent_m(6, 0, t)
		t += 2500                                      # 2.5 s quiet, then a big one
		d.mouse(Vector2(9, 0), t)
		d.sent_m(9, 2, t)
		if on:
			_check(_count("look: first 'M' after 2.5 s quiet: 9 2 counts") == 1, "an 'M' of 9 / 2 after 2.5 s with none: logged (%s)" % str(lines))
		else:
			_check(_count("look: first 'M'") == 0, "TN_VIEW_FIRST_M_LOG off: not logged (%s)" % str(lines))
		lines = []
		for i in 30:
			t += 15
			d.mouse(Vector2(6, 0), t)
			d.sent_m(6, 0, t)
		_check(lines.is_empty(), "%s: the 'M's of the move that follows: nothing (%s)" % ["on" if on else "off", str(lines)])


# ---- 2. viewer.gd: the sub-count rest dropped
func _rest_drop() -> void:
	for drop in [true, false]:
		var v = load("res://scripts/viewer.gd").new()
		v.rest_drop = drop
		var t := 10000
		v.play_dx = 0.6                                # (a move's end: 0.6 count left, 0.4 count of pitch)
		v.play_dy = -0.4
		v._play_rest_drop(t)
		for i in 10:                                   # 150 ms still: kept
			t += 15
			v._play_rest_drop(t)
		var kept_150: bool = is_equal_approx(v.play_dx, 0.6) and is_equal_approx(v.play_dy, -0.4)
		for i in 10:                                   # 300 ms still
			t += 15
			v._play_rest_drop(t)
		t += 30000                                     # 30 s later, the still mouse's one-count jitter (sensitivity 0.5)
		v.play_dx += 0.5
		var sent := absf(v.play_dx) >= 1.0 or absf(v.play_dy) >= 1.0   # (_live_update's test for an 'M')
		if drop:
			_check(kept_150, "the rest kept 150 ms")
			_check(not sent, "dropped after %d ms: the jitter alone 30 s later sends no 'M' (%.2f)" % [v.REST_DROP_MS, v.play_dx])
		else:
			_check(sent, "TN_VIEW_REST_DROP off: the rest kept, rest + jitter sends an 'M' as before (%.2f)" % v.play_dx)
		v.free()
	var w = load("res://scripts/viewer.gd").new()
	var t2 := 0
	w.play_dx = 0.3
	for i in 40:                                       # a key turn adds a little every frame for 600 ms: never dropped
		t2 += 15
		w.play_dx += 0.05
		w._play_rest_drop(t2)
	_check(w.play_dx > 2.0, "a rest that keeps changing (a key turn adding to it): kept (%.2f)" % w.play_dx)
	w.free()
	var src := FileAccess.get_file_as_string("res://scripts/viewer.gd")
	var lu := src.find("func _live_update()")
	_check(lu >= 0 and src.find("_play_rest_drop(_ticks())", lu) > lu and src.find("_play_rest_drop(_ticks())", lu) < src.find("func ", lu + 10),
			"viewer.gd _live_update calls _play_rest_drop")


# ---- 3. the look stick's hysteresis
func _stick() -> void:
	var on := false
	var seq := [[0.22, false], [0.24, false], [0.26, true], [0.22, true], [0.205, true], [0.19, false], [0.22, false], [0.3, true]]
	var good := true
	var got := []
	for s in seq:
		on = PadMap.look_step(on, float(s[0]), 0.0, 0.2)
		got.append(on)
		if on != bool(s[1]):
			good = false
	_check(good, "look stick: starts past 0.25, stops under 0.2 (%s)" % str(got))
	_check(PadMap.look_step(false, 0.0, -0.3, 0.2) and PadMap.look_step(true, 0.1, -0.21, 0.2) and not PadMap.look_step(true, 0.1, 0.1, 0.2),
			"either axis starts it; both under the dead zone stop it")
	_check(PadMap.look_step(false, 0.36, 0.0, 0.3) and not PadMap.look_step(false, 0.34, 0.0, 0.3),
			"a dead zone of 0.3 set: starts past 0.35")
	var pm = PadMap.new()
	pm.model = load("res://scripts/controls.gd").new()
	pm.hyst = true
	var st: Array = pm.sticks()
	_check(st == [0, 0, 0, 0] and not pm.look_on, "sticks() with no pad (hysteresis on): all at rest (%s)" % str(st))
	pm.hyst = false
	st = pm.sticks()
	_check(st == [0, 0, 0, 0], "... and off")
	pm.free()
	var d: RefCounted = ViewDrift.new()
	_check(is_equal_approx(d.pad_held, 0.2) == (OS.get_environment("TN_VIEW_STICK_HYST") != "0"),
			"view_drift.gd: a stick counts as held past %.2f (the look stick's stop)" % d.pad_held)
	lines = []
	d.on = true
	d.pad_held = ViewDrift.PAD_HELD_LOOK
	d.out = func(s: String) -> void: lines.append(s)
	d.pad([0.0, 0.0, 0.22, 0.0, 0.0, 0.0], 9000)
	_check(d.last_input == 9000, "... a look stick at 0.22 (moving the view): input")
	d.pad_held = ViewDrift.PAD_HELD
	d.pad([0.0, 0.0, 0.22, 0.0, 0.0, 0.0], 9500)
	_check(d.last_input == 9000, "... with TN_VIEW_STICK_HYST off (0.25): not, as before")
	var vsrc := FileAccess.get_file_as_string("res://scripts/viewer.gd")
	_check(vsrc.contains("absf(event.axis_value) > view_drift.pad_held"), "viewer.gd _drift_input: the same threshold")


# ---- 4. the guest's last all-zero 'P'
func _pad_zero() -> void:
	for n in [3, 1]:
		var net = load("res://scripts/coop_net.gd").new()   # (not in the tree: no _ready, no port, no Steam)
		net.pad_zero_n = n
		var seq := []
		seq.append(net._pad_due(false))                # idle from the start: nothing
		seq.append(net._pad_due(true))
		seq.append(net._pad_due(true))
		for i in 5:
			seq.append(net._pad_due(false))
		var want := [false, true, true] + ([true, true, true, false, false] if n == 3 else [true, false, false, false, false])
		_check(seq == want, "%s: %s" % ["the pad let go: three all-zero 'P'" if n == 3 else "TN_VIEW_PAD_ZERO off: one, as before", str(seq)])
		net.free()

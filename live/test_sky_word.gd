# Test of the sky's drift with the bridge's still byte (viewer.gd _sky_in / _sky_steady_at, SKYO's 17th byte from
# live_bridge.py), without the game: the game's cloud offset moved at a steady wind, read by the bridge ten times a
# second and relayed as coop_guest.py relay does online (when it changes, at most 5 a second, at once when the byte
# changes, every 2 s whatever), the sky drawn every 4 ms. Checks, with the byte: in play the sky never stops (offsets
# 5 a second, or only every 2 s) and goes at the wind's speed; through a pause it stands still, and after it never
# steps back nor jumps (the game's offset still or moving during the pause, its sway phase drawn ahead); without the byte (an older bridge, a
# guest without the views' clock), the rules as before: offsets every 2 s stop it 1.8 s in each 2 s, and a pause
# whose offsets move is not held (what was seen live on 13/12/2026).
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_sky_word.gd
extends SceneTree

const WIND := 0.003                    # texels a ms (3 a second, as mission 36)
const FRAME := 4
const SWAY := 45.0                     # the sway's phase a ms (+193 a tick), still while paused

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	var r := _run(true, 200, -1, -1, false)
	_check(r["frozen"] < 300, "word, offsets 5 a second: never still in play (longest %d ms)" % r["frozen"])
	_check(absf(r["speed"] / WIND - 1.0) < 0.05, "word, offsets 5 a second: the wind's speed (%.2f of it)" % (r["speed"] / WIND))
	r = _run(true, 2000, -1, -1, false)
	_check(r["frozen"] < 300, "word, offsets every 2 s: never still in play (longest %d ms)" % r["frozen"])
	_check(r["back"] < 0.01, "word, offsets every 2 s: never back (%.3f texels)" % r["back"])
	_check(absf(r["speed"] / WIND - 1.0) < 0.1, "word, offsets every 2 s: the wind's speed (%.2f of it)" % (r["speed"] / WIND))
	for moving in [false, true]:
		r = _run(true, 200, 15000, 25000, moving)
		var what := "word, a pause (its offset %s)" % ("moving" if moving else "still")
		_check(r["pause_move"] < 0.01, "%s: the sky holds through it (%.3f texels)" % [what, r["pause_move"]])
		_check(r["back"] < 0.01, "%s: never back (%.3f texels)" % [what, r["back"]])
		_check(r["step_max"] < 0.2, "%s: no jump (largest step %.3f texels)" % [what, r["step_max"]])
		_check(r["sway_back"] < 1.0 and r["sway_step"] < 400.0, "%s: its sway never back nor a jump (%.1f back, largest step %.1f)" % [what, r["sway_back"], r["sway_step"]])
		_check(r["frozen_after"] < 700, "%s: on again after it (still %d ms)" % [what, r["frozen_after"]])
	_check(_sway_ahead(), "word, a pause: the sway drawn ahead of the game's (late offsets) is no new start (no jump)")
	r = _run(false, 2000, -1, -1, false)
	_check(r["frozen"] >= 1500, "no word, offsets every 2 s: still 1.8 s in each 2 s as before (%d ms)" % r["frozen"])
	r = _run(false, 200, 15000, 25000, true)
	_check(r["pause_move"] > 10.0, "no word, a pause whose offsets move: not held, as before (%.1f texels)" % r["pause_move"])
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# word: the bridge sends the still byte; gap: the relay's least gap (ms; 2000: only its every-2-s); p0, p1: a pause
# (ms, -1 none); moving: the game's offset goes on during the pause
func _run(word: bool, gap: int, p0: int, p1: int, moving: bool) -> Dictionary:
	var v = load("res://scripts/viewer.gd").new()
	var off := 100.0
	var sway := 1000.0
	var last_pk := []
	var last_sent := -100000
	var queue := []                                     # [arrival ms, offset, byte]
	var prev := NAN
	var frozen := 0
	var run := 0
	var back := 0.0
	var step_max := 0.0
	var pause_at := NAN
	var pause_move := 0.0
	var frozen_after := 0
	var x0 := NAN
	var prev_s := NAN
	var sway_back := 0.0
	var sway_step := 0.0
	var x1 := NAN
	var t := 0
	while t < 30000:
		var paused := p0 >= 0 and t >= p0 and t < p1
		if not paused or moving:
			off += WIND * FRAME
		if not paused:
			sway += SWAY * FRAME
		if t % 100 == 0:                                  # the bridge's read, then coop_guest.py relay
			var still := 1 if paused else 0
			var pk := [snappedf(off, 0.0001), still, int(sway)]
			var force := not last_pk.is_empty() and int(last_pk[1]) != still
			if (pk != last_pk and (t - last_sent >= gap or force)) or t - last_sent >= 2000:
				last_pk = pk
				last_sent = t
				queue.append([t + 6, fposmod(float(pk[0]), 256.0), still, int(pk[2])])
		while not queue.is_empty() and int(queue[0][0]) <= t:
			var q: Array = queue.pop_front()
			if word:                                      # (viewer.gd's SKYO: the byte, then the offset)
				v.sky_flag = int(q[2])
				v.sky_flag_t = t
			v._sky_in(t, Vector2(float(q[1]), 0.0), int(q[3]))
		v._sky_steady_at(float(t))
		var x := float(v.sky_draw[0])
		if t >= 3000 and not is_nan(prev):                # (the first offsets: its speed being learnt)
			var d := x - prev
			var in_pause := p0 >= 0 and t >= p0 and t < p1 + 100
			if absf(d) < 1e-9 and t != p1:                # (after a pause: counted from its end)
				run += FRAME
			else:
				run = 0
			if not in_pause and not (p1 >= 0 and t < p1 + 1500):
				frozen = maxi(frozen, run)
			if p1 >= 0 and t >= p1 and t < p1 + 1500:
				frozen_after = maxi(frozen_after, run)
			back = maxf(back, -d)
			step_max = maxf(step_max, absf(d))
			if p0 >= 0 and t >= p0 + 300 and t < p1:      # (the byte's way: a few ms)
				if is_nan(pause_at):
					pause_at = x
				pause_move = maxf(pause_move, absf(x - pause_at))
		var sw := float(v.sky_draw[2])
		if t >= 3000 and not is_nan(prev_s):
			sway_back = maxf(sway_back, prev_s - sw)
			sway_step = maxf(sway_step, absf(sw - prev_s))
		prev_s = sw
		if t == 5000:
			x0 = x
		if t == 13000:
			x1 = x
		prev = x
		t += FRAME
	v.free()
	return {"frozen": frozen, "speed": (x1 - x0) / 8000.0, "back": back, "step_max": step_max,
			"pause_move": pause_move, "frozen_after": frozen_after, "sway_back": sway_back, "sway_step": sway_step}


# The sway drawn ahead of the game's when it pauses (its last offsets late): the next offsets of the pause carry a
# phase behind the drawn one, which is no new start (the sky set back to the game's offset: a jump)
func _sway_ahead() -> bool:
	var v = load("res://scripts/viewer.gd").new()
	var t := 0
	var off := 100.0
	var sway := 1000
	while t <= 3000:                                    # in play, offsets 5 a second
		if t % 200 == 0:
			v.sky_flag = 0
			v.sky_flag_t = t
			v._sky_in(t, Vector2(off, 0.0), sway)
		v._sky_steady_at(float(t))
		off += WIND * FRAME
		sway += int(SWAY * FRAME)
		t += FRAME
	v.sky_draw[2] = float(v.sky_draw[2]) + 2000.0       # (drawn ahead of the game's phase)
	var ok := true
	var x := NAN
	while t <= 9000:                                    # paused: the game's offset and phase still
		if t % 200 == 0:
			v.sky_flag = 1
			v.sky_flag_t = t
			v._sky_in(t, Vector2(off, 0.0), sway)
		v._sky_steady_at(float(t))
		if t >= 3300:
			if is_nan(x):
				x = float(v.sky_draw[0])
			ok = ok and absf(float(v.sky_draw[0]) - x) < 0.001
		t += FRAME
	v.free()
	return ok

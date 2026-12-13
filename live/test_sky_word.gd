# Test of the sky's drift with the bridge's still byte (viewer.gd _sky_in / _sky_steady_at, SKYO's 17th byte from
# live_bridge.py), without the game: the game's cloud offset moved at a steady wind, read by the bridge ten times a
# second and relayed as coop_guest.py relay does online (when it changes, at most 5 a second, at once when the byte
# changes, every 2 s whatever), the sky drawn every 4 ms. Checks, with the byte: in play the sky never stops (offsets
# 5 a second, or only every 2 s) and goes at the wind's speed; through a pause it stands still, and after it never
# steps back nor jumps (the game's offset still or moving during the pause, its sway phase drawn ahead); without the byte (an older bridge, a
# guest without the views' clock), the rules as before: offsets every 2 s stop it 1.8 s in each 2 s, and a pause
# whose offsets move is not held (what was seen live on 13/12/2026).
# The packets are the bridge's own bytes (SKYO + 2 floats + the sway word + the 17th byte, 16 bytes without it) fed to
# viewer.gd's _sky_live as they come; the relay as coop_guest.py's (RELAY_GAP 0.2 s, RELAY_KEEP 0.5 s, at once when
# the byte changes), and the way to the guest as coop_net.gd sends it: SKYO unreliable (send_fast), so a stall of the
# reliable channel (the cockpit's picture, a keyframe) loses some and never holds the others back; sent reliable as
# before, they all came at once after the stall and the sky stepped back (shown as the old way); offsets bunched by
# the network, or none for 3 s, never take it back. And: the word gone stale (no offsets for 6 s, the game running)
# never takes the sky back; coop_net.gd send_fast takes LIV SKYO only.
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_sky_word.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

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
	if TestGuard.stop(self):
		return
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
	r = _run(true, 200, -1, -1, false, 500, [[8000, 11000], [20000, 23000]])
	_check(r["back"] < 0.01, "unreliable (send_fast), two 3 s stalls of the reliable channel (half the offsets lost meanwhile): never back (%.3f texels)" % r["back"])
	_check(r["step_max"] < 0.2, "... no jump (largest step %.3f texels)" % r["step_max"])
	_check(absf(r["speed"] / WIND - 1.0) < 0.05, "... the wind's speed (%.2f of it)" % (r["speed"] / WIND))
	r = _run(true, 200, -1, -1, false, 500, [[8000, 11000]], "reliable")
	_check(r["back"] > 1.0, "(sent reliable as before: they all came at the stall's end, the sky stepped back %.1f texels)" % r["back"])
	r = _run(true, 200, -1, -1, false, 500, [[8000, 8400], [12000, 12300]], "bunch")
	_check(r["back"] < 0.01 and r["step_max"] < 0.2, "offsets bunched by the network (0.4 s, 0.3 s at once): never back nor a jump (%.3f back, step %.3f)" % [r["back"], r["step_max"]])
	r = _run(true, 200, -1, -1, false, 500, [[8000, 11000]], "cut")
	_check(r["back"] < 0.01, "the link cut 3 s (nothing comes): never back (%.3f texels)" % r["back"])
	r = _run(true, 200, 15000, 25000, true, 500, [[14900, 15200]], "cut")
	_check(r["pause_move"] < 0.01, "the byte's change lost (link cut as the pause began): the sky held through the pause from 0.3 s (%.3f texels)" % r["pause_move"])
	r = _run(true, 200, -1, -1, false, 500, [[8000, 14000]], "cut")
	_check(r["back"] < 0.01, "the word gone stale (no offsets for 6 s, the game running): never back (%.3f texels)" % r["back"])
	r = _run(true, 200, -1, -1, false, 2000, [[8000, 11000]])
	_check(r["back"] < 0.01, "(relay every 2 s as before, unreliable, a stall: never back either, %.3f texels)" % r["back"])
	_check(_send_fast(), "coop_net.gd send_fast: LIV SKYO unreliable, the other LIV tags reliable, deltas as before")
	r = _run(false, 2000, -1, -1, false)
	_check(r["frozen"] >= 1500, "no word, offsets every 2 s: still 1.8 s in each 2 s as before (%d ms)" % r["frozen"])
	r = _run(false, 200, 15000, 25000, true)
	_check(r["pause_move"] > 10.0, "no word, a pause whose offsets move: not held, as before (%.1f texels)" % r["pause_move"])
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# word: the bridge sends the still byte; gap: the relay's least gap (ms; 2000: only its every-2-s); p0, p1: a pause
# (ms, -1 none); moving: the game's offset goes on during the pause; keep: the relay's resend of an unchanged offset
# (ms); stalls: [from, to] ms; way: in them, "unreliable" every other SKYO lost (the reliable channel held up by a big
# message, the link full), "reliable" each waits for the stall's end (SKYO before send_fast), "bunch" each held and
# all given at once at its end (the network's jitter), "cut" all lost (no link: the word goes stale if long)
func _run(word: bool, gap: int, p0: int, p1: int, moving: bool, keep := 2000, stalls := [],
		way := "unreliable") -> Dictionary:
	var v = load("res://scripts/viewer.gd").new()
	v.cloud_steady = true
	var off := 100.0
	var sway := 1000.0
	var last_pk := []
	var last_sent := -100000
	var sent_in := 0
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
			if (pk != last_pk and (t - last_sent >= gap or force)) or t - last_sent >= keep:
				last_pk = pk
				last_sent = t
				var bytes := "SKYO".to_ascii_buffer()     # (live_bridge.py: offsets / 65536 as floats, the sway word)
				bytes.resize(17 if word else 16)
				bytes.encode_float(4, fposmod(float(pk[0]), 256.0))
				bytes.encode_float(8, 0.0)
				bytes.encode_u32(12, int(pk[2]))
				if word:
					bytes[16] = still
				var at := t + 6
				var lost := false
				for st in stalls:
					if t >= int(st[0]) and t < int(st[1]):
						sent_in += 1
						if way == "cut" or (way == "unreliable" and sent_in % 2 == 1):
							lost = true
						elif way == "reliable" or way == "bunch":
							at = int(st[1]) + 6
				if not lost:
					queue.append([at, bytes])
		while not queue.is_empty() and int(queue[0][0]) <= t:
			var q: Array = queue.pop_front()
			v._sky_live(q[1], t)                          # (viewer.gd's own SKYO reading, byte for byte)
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


# coop_net.gd's choice of the way: LIV + SKYO unreliable (no delay), the other LIV tags reliable as before, a delta
# unreliable, a keyframe reliable, nothing over the unreliable limit
func _send_fast() -> bool:
	var net = load("res://scripts/coop_net.gd")
	var liv := func(t: String, n := 17) -> PackedByteArray:
		var b := ("LIV" + t).to_ascii_buffer()
		b.resize(3 + n)
		return b
	var big := "VDL".to_ascii_buffer()
	big.resize(net.UNRELIABLE_MAX + 1)
	return net.send_fast(liv.call("SKYO")) and not net.send_fast(liv.call("WAYP", 16)) \
			and not net.send_fast(liv.call("DEBR", 40)) and net.send_fast("VDL1234".to_ascii_buffer()) \
			and net.send_fast("GHD1234".to_ascii_buffer()) and not net.send_fast("VKF1234".to_ascii_buffer()) \
			and not net.send_fast("GPW1234".to_ascii_buffer()) and not net.send_fast(big) \
			and not net.send_fast("LIV".to_ascii_buffer())

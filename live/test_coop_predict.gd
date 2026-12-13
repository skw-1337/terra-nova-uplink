# Test of the co-op guest's prediction (scripts/coop_predict_core.gd), without the game, the bridge or a network: a
# simulated host game sends stamped views over a simulated link (one-way delay, jitter, losses; his keys as reliable
# packets that a loss makes later, his numbered moves unreliable); a simulated guest window eases them as viewer.gd /
# coop_feel.gd do (its clock started afresh after a pause, following a slower one, never back) and asks the core for
# its lead every frame.
# The host is NOT the core's model: its suit speeds up and slows down by time constants of its own (HOST_A: slower to
# start and quicker to stop than the core's; HOST_B: quicker to start, much slower to stop), its Stop is half speed
# (coop_guest.py), a full stop or dropped, it pauses (P: its clock stands, views still come), stalls (H: nothing for
# 0.1-0.4 s, its clock going on from where it stood), runs 3-4 % slow, leaves a step out now and then, has a wall.
# Checks, over ALL frames (keys held, changed and let go, gates, the cut-off, pauses):
#  - never a step back: his drawn place never moves (faster than BACK_SPEED) against every way his suit went (more than
#    107 degrees from each), from what the views showed to a round trip after an input sent now lands (a key sent
#    again); the views' place alone passes it (checked);
#  - never a halt: the prediction stopped (a gate, the cut-off, old views, keys not learnt) while his keys are held and
#    the views' place moves, his drawn place, still ahead, goes at least HALT_SHARE as fast;
#  - never a snap: no frame moves his drawn place by more than SNAP + SNAP_SPEED x its time, unless the views' place
#    jumped as much (the window's own: when the window's views' place jumps alone, his drawn place must not);
#  - the error against where his suit really is when an input sent now lands (p95 under 0.1 on flat ground);
#  - his stop learnt: let go, his drawn place no more than 0.03 past where his suit comes to rest;
#  - a wall: the lead out of it within 0.35 s of the views showing it, never behind the views' place;
#  - the cut-off stays closed on a clean walk, pauses, stalls, a slow clock and a jittery link, and trips on a truth that oscillates
#    and on inputs whose delay varies too much; the gates; Stop; crouch held; never NaN; the caps; coop_feel's walking
#    lead none while the prediction moves him; the switch; the glue and its log; a trace replays within 0.0005.
# No port opened, no window, no file kept (the glue's empty numbered moves fail on a socket with no address: the
# "ERR_UNCONFIGURED" lines are those).
#   godot --headless --path . --script res://live/test_coop_predict.gd
#   ... -- --replay <trace.jsonl>     replay a trace written by TN_COOP_PREDICT_TRACE=1 (live game) and say how far apart
#   ... -- --quick                    fewer link cases
# A link so slow that his suit goes further than CAP_WALK in the time his inputs take (from about 160 ms of round
# trip) cannot be brought under 0.1 with that cap: there the error is checked against the views alone less the cap.
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Core = preload("res://scripts/coop_predict_core.gd")

const W := Core.B_FWD
const B := Core.B_BACK
const L := Core.B_LEFT
const R := Core.B_RIGHT
const STOP := Core.B_STOP
const SHIFT := Core.B_SHIFT
const RUN := Core.B_RUN
const JETS := Core.B_JETS
const CROUCH := Core.B_CROUCH
const PAD := Core.B_PAD

const BACK_SPEED := 0.15             # units/s: slower than this back is no step back (a leftover going)
const SIDE_COS := -0.3  # (a step back: more than 107 degrees from every way his suit went; across is not)
const HALT_SHARE := 0.25
const SNAP := 0.02                   # units in one frame on top of SNAP_SPEED x its time
const SNAP_SPEED := 4.0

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
		done = true                                     # (refused: no "stopped on an error" line after it)
		return
	var args := OS.get_cmdline_user_args()
	var ri := args.find("--replay")
	if ri >= 0 and ri + 1 < args.size():
		_replay_file(args[ri + 1])
	else:
		_all("--quick" in args)
	print("%d / %d checks passed" % [checks - fails, checks])
	done = true
	quit(1 if fails else 0)


func _process(_delta: float) -> bool:
	if not done:                                        # (a script error stopped the checks half way: a failure)
		print("FAIL the test stopped on an error")
		done = true
		quit(2)
	return false


# ---- the key scripts ----

# a walk: first each set of keys it uses held long and steady (learnt by WARM), then a play of short and long holds
# of them, stops and turns about: [ms, bits]
const WARM := 16500.0


func _walk_keys(dur: float, sets := [W, R, W | R, B, STOP, L], seed := 3) -> Array:
	var out := [[0.0, 0]]
	var t := 600.0
	for b in sets:
		out.append([t, b])
		out.append([t + 2200.0, 0])
		t += 2700.0
	t = maxf(t, WARM - 300.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	while t < dur:
		var b: int = sets[rng.randi_range(0, sets.size() - 1)] if rng.randf() < 0.8 else 0
		out.append([t, b])
		t += rng.randf_range(300.0, 1600.0)
	return out


func _bits_at(keys: Array, t: float) -> int:
	var b := 0
	for e in keys:
		if float(e[0]) <= t:
			b = int(e[1])
		else:
			break
	return b


# ---- the simulated game, link and window ----

const TRUE_PACE := {W: Vector2(1.3, 0.0), B: Vector2(-1.1, 0.0), R: Vector2(0.0, 1.2), L: Vector2(0.0, -1.2),
		W | R: Vector2(1.0, 0.85), W | SHIFT | RUN: Vector2(2.3, 0.0)}
# the host's suit: time constants (s) of its fast and slow parts speeding up, then slowing down; its Stop
const HOST_A := {"up": [0.14, 0.42], "down": [0.13, 0.13], "stop": "half"}
const HOST_B := {"up": [0.07, 0.25], "down": [0.30, 0.30], "stop": "half"}
const HOST_OLD := {"up": [0.09, 0.33], "down": [0.24, 0.24], "stop": "half"}   # (this test's host before 13/12/2026)


# his suit's pace for the keys the host has: his crouch key held changes nothing (walking stands him up,
# coop_crouch.py), Shift only with Run; Stop forward at half speed unless Forward is held (coop_guest.py), or a full
# stop, or dropped (an older bridge: nothing)
func _true_pace(bits: int, host: Dictionary) -> Vector2:
	var k := bits & (W | B | L | R | STOP | SHIFT | RUN)
	if not (bits & RUN):
		k &= ~SHIFT
	if k & STOP:
		k &= ~STOP
		if not (k & W) and str(host.get("stop", "half")) == "half":
			var f: Vector2 = TRUE_PACE.get((k | W) & ~B, Vector2.ZERO) * 0.5
			return f + TRUE_PACE.get(k & B, Vector2.ZERO)
	return TRUE_PACE.get(k, Vector2.ZERO)


static func _lag(vp: Array, to: Vector2, dt: float, host: Dictionary) -> Array:   # (the host's own lags)
	var v1: Vector2 = vp[0]
	var v2: Vector2 = vp[1]
	var rising := to.length() >= (v1 + v2).length() - 0.01
	var tt: Array = host["up"] if rising else host["down"]
	var t1 := float(tt[0])
	var t2 := float(tt[1])
	var e1 := exp(-dt / t1)
	var e2 := exp(-dt / t2)
	var g1 := to * 0.3
	var g2 := to * 0.7
	var w := g1 * dt + (v1 - g1) * t1 * (1.0 - e1) + g2 * dt + (v2 - g2) * t2 * (1.0 - e2)
	return [[g1 + (v1 - g1) * e1, g2 + (v2 - g2) * e2], w]


static func _in(spans: Array, t: float) -> String:
	for sp in spans:
		if t >= float(sp[0]) and t < float(sp[1]):
			return str(sp[2])
	return ""


func _sim(cfg: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.get("seed", 7))
	var core = Core.new()
	core.mode = int(cfg.get("mode", 1))
	core.breaker_on = bool(cfg.get("breaker", true))
	core.trace_on = bool(cfg.get("trace", false))
	var rtt := float(cfg.get("rtt", 80.0))
	var owd := rtt / 2.0
	var jit := float(cfg.get("jitter", 6.0))
	var loss := float(cfg.get("loss", 0.0))
	var k_late := float(cfg.get("k_late", 0.0))            # share of his key packets lost once (sent again a round trip later)
	var up_jit := float(cfg.get("up_jitter", 0.0))        # (extra jitter on his moves only: the inputs' delay varying)
	var vps := float(cfg.get("vps", 40.0))
	var fps := float(cfg.get("fps", 60.0))
	var dur := float(cfg.get("dur", 30000.0))
	var keys: Array = cfg.get("keys", _walk_keys(dur))
	var host_rate := float(cfg.get("host_rate", 1.0))
	var host: Dictionary = cfg.get("host", HOST_A)
	var wall := float(cfg.get("wall", INF))              # (his suit cannot go past this x)
	var osc := float(cfg.get("osc", 0.0))                # (the views' place shaken along x this much, 3 a second)
	var air: Array = cfg.get("air", [])                  # [[from ms, to ms]]: his suit in the air in the views
	var pauses: Array = cfg.get("pauses", [])            # [[from ms, to ms, "P" or "H"]]: the host's game stands
	var kicks: Array = cfg.get("kicks", [])              # [[ms, Vector2]]: the window's views' place on by this at once
	var slow: Array = cfg.get("slow", [])                # [[from ms, to ms, share]]: his suit slower (a slope, a slide)
	var warm := float(cfg.get("warm", WARM))
	var yaw := float(cfg.get("yaw", 0.6))
	var turn := float(cfg.get("turn", 0.0))              # rad/s of his mouse
	# the host
	var h_next := 0.0
	var h_clock := 200000.0
	var h_bits := 0
	var h_m := -1
	var h_pos := Vector2(200.0, 200.0)
	var h_vel := [Vector2.ZERO, Vector2.ZERO]
	var h_hist: Array = []                               # [our ms, place]
	var h_owe := Vector2.ZERO                            # (a step the game left him where he was: given at the next)
	var h_n := 0
	var h_yaw := yaw
	var next_view := 0.0
	var up_q: Array = []                                 # [ms it arrives, "K" / "M", value]
	var k_last := 0.0
	var down_q: Array = []
	var down_last := 0.0
	# the window (viewer.gd _state_clock: afresh after a pause, following a slower clock; coop_feel.gd's delay)
	var states: Array = []
	var last_clock := -1.0
	var last_clock_t := -1.0
	var lat_win: Array = []
	var clk_off := INF
	var need: Array = []
	var steps: Array = []
	var delay := 30.0
	var last_arr := -1.0
	var step_med := 20.0
	var g_next := 0.0
	var seq := 0
	var sent_bits := 0
	var cd_last := -INF                                  # (the views' place eased: never back in the game's time)
	# the results
	var nan := false
	var cap_over := 0.0
	var frames := []                                     # [ms, |off|, active, bits]
	var fr := []                                         # [ms, drawn, views' place, bits, ms since the keys changed, predicting]
	var last_change := 0.0
	var prev_off := 0.0
	var t := 0.0
	while t < dur:
		t += 1.0
		# his packets reach the host
		while not up_q.is_empty() and float(up_q[0][0]) <= t:
			var u: Array = up_q.pop_front()
			if u[1] == "K":
				h_bits = int(u[2])
			else:
				h_m = int(u[2])
		var paused := _in(pauses, t)
		if paused != "":
			h_next = t + 1.0                                  # (no step; after it, on from where it stood)
			if paused == "P" and t >= next_view:              # (views of the game standing: the same clock)
				next_view += 1000.0 / vps
				if rng.randf() >= loss:
					var arrive := maxf(t + owd + rng.randf() * jit, down_last)
					down_last = arrive
					down_q.append([arrive, h_clock, h_pos, 7 if h_m >= 0 else 5, maxi(h_m, 0), 0.0])
			elif paused == "H":
				next_view = t + 1.0
		# the host's game steps
		if t >= h_next:
			var st: float = [17.2, 21.5, 25.8][rng.randi_range(0, 2)]
			h_clock += st
			h_n += 1
			var pace := _true_pace(h_bits, host)
			for sl in slow:
				if t >= float(sl[0]) and t < float(sl[1]):
					pace *= float(sl[2])
			var to := Core.fwd_of(h_yaw) * pace.x + Core.right_of(h_yaw) * pace.y
			var r := _lag(h_vel, to, st / 1000.0, host)
			h_vel = r[0]
			var step_way: Vector2 = r[1] + h_owe
			h_owe = Vector2.ZERO
			if h_n % 7 == 0:
				h_owe = step_way                              # (the game leaves him there this update, twice as far next)
				step_way = Vector2.ZERO
			h_pos += step_way
			if h_pos.x > wall:
				h_pos.x = wall
				h_vel = [Vector2(0.0, (h_vel[0] as Vector2).y), Vector2(0.0, (h_vel[1] as Vector2).y)]
			h_hist.append([t, h_pos])
			h_next = maxf(h_next + st / host_rate, t - 50.0)
			if t >= next_view:
				next_view += 1000.0 / vps
				if rng.randf() >= loss:
					var shown := h_pos + Vector2(osc * sin(TAU * 3.0 * t / 1000.0), 0.0)
					var up := 0.0
					for ar in air:
						if t >= float(ar[0]) and t < float(ar[1]):
							up = 1.0
					var arrive := maxf(t + owd + rng.randf() * jit, down_last)
					down_last = arrive
					down_q.append([arrive, h_clock, shown, 7 if h_m >= 0 else 5, maxi(h_m, 0), up])
		# views reach his window
		while not down_q.is_empty() and float(down_q[0][0]) <= t:
			var d: Array = down_q.pop_front()
			var clock := float(d[1])
			if clock > last_clock:
				var stp := clock - last_clock if last_clock >= 0.0 else 0.0
				var fresh := last_clock < 0.0 or stp >= 250.0 or t - last_clock_t - stp > 150.0   # (viewer.gd: afresh)
				if fresh:
					clk_off = INF
					lat_win.clear()
				else:
					steps.append([t, stp])
					while steps.size() > 1 and t - float(steps[0][0]) > 1500.0:
						steps.pop_front()
					var ss: Array = steps.map(func(e): return float(e[1]))
					ss.sort()
					step_med = float(ss[ss.size() / 2])
					if clk_off < INF:
						need.append([t, t - clock - clk_off + stp])
				var late := t - clock
				while not lat_win.is_empty() and t - float(lat_win[0][0]) > 2000.0:
					lat_win.pop_front()
				lat_win.append([t, late])
				var mn := INF
				for e in lat_win:
					mn = minf(mn, float(e[1]))
				if clk_off == INF:
					clk_off = mn
				elif mn > clk_off:                            # (the least lateness, followed at most 4 % of a step faster)
					clk_off = minf(late, clk_off + minf(mn - clk_off, 0.1 + 0.04 * stp))
				else:
					clk_off = mn
				while not need.is_empty() and t - float(need[0][0]) > 1500.0:
					need.pop_front()
				var want := 6.0
				for e in need:
					want = maxf(want, float(e[1]) + 3.0)
				want = minf(want, 120.0)
				var played := clampf(t - last_arr, 0.0, 200.0) if last_arr >= 0.0 else 0.0
				delay = minf(want, delay + 0.04 * played) if want > delay else maxf(want, delay - 0.02 * played)
				last_arr = t
				last_clock = clock
				last_clock_t = t
				states.append([clock, d[2]])
				while states.size() > 2 and clock - float(states[0][0]) > 3000.0:
					states.pop_front()
			core.view(t, clock, d[2], int(d[3]), int(d[4]), 1, float(d[5]), step_med)
		# his window's frame
		if t >= g_next:
			g_next += 1000.0 / fps * (1.0 + 0.05 * (rng.randf() - 0.5))
			yaw += turn * (1000.0 / fps) / 1000.0
			h_yaw = yaw                                       # (his look reaches the host a little later: left out here)
			var bits := _bits_at(keys, t)
			if bits != sent_bits:
				sent_bits = bits
				last_change = t
				var arrive := t + owd + rng.randf() * jit
				if rng.randf() < k_late or rng.randf() < loss * 0.5:
					arrive += 2.0 * owd + 30.0                # (lost once, sent again)
				arrive = maxf(arrive, k_last)                 # (reliable: in order)
				k_last = arrive
				up_q.append([arrive, "K", bits & ~(RUN | PAD)])
			var send_m := rng.randf() < 0.5 or core.want_refresh(t)
			if send_m:
				seq = (seq + 1) & 0xFFFF
				core.sent_move(seq, t)
				if rng.randf() >= loss:
					up_q.append([t + owd + rng.randf() * jit + rng.randf() * up_jit, "M", seq])
			up_q.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
			var a := Vector2(200.0, 200.0)
			if not states.is_empty():
				var cd := maxf(t - clk_off - delay, cd_last) if clk_off < INF else maxf(float(states[-1][0]), cd_last)
				cd_last = cd
				a = states[-1][1]
				if cd <= float(states[0][0]):
					a = states[0][1]
				else:
					for i in range(states.size() - 1, 0, -1):
						if float(states[i - 1][0]) <= cd and cd <= float(states[i][0]):
							var f := (cd - float(states[i - 1][0])) / maxf(float(states[i][0]) - float(states[i - 1][0]), 0.001)
							a = (states[i - 1][1] as Vector2).lerp(states[i][1], f)
							break
			for kk in kicks:
				if t >= float(kk[0]):
					a += kk[1]
			var off: Vector2 = core.frame(t, a, bits, yaw, clk_off, delay, true)
			if cfg.has("probe"):
				(cfg["probe"] as Callable).call(t, core)          # (debugging: the core after each frame)
			var drawn := a + off
			if not drawn.is_finite() or not off.is_finite():
				nan = true
			var walking := Core.cmd_of(bits) != Vector2.ZERO
			var cap := Core.CAP_WALK if walking else Core.CAP
			cap_over = maxf(cap_over, off.length() - maxf(cap, prev_off))   # (over it only while it shrinks to it)
			prev_off = off.length()
			frames.append([t, off.length(), core.active, bits])
			fr.append([t, drawn, a, bits, t - last_change, core.active])
	var res := {"nan": nan, "cap_over": cap_over, "tripped": core.tripped, "why": core.trip_reason, "frames": frames,
			"core": core, "active": _share(frames, warm), "fr": fr, "h_hist": h_hist}
	res.merge(_metrics(fr, h_hist, warm, rtt, owd, jit, pauses))
	return res


# the measures over all frames from 1 s (the error from warm): see the header. Around the host's pauses: no step back
# counted while one starts unseen (from a round trip before to when the views show it: his drawn place went where
# his suit would have gone, which it does once the game goes on), no error while his inputs do not land (the game
# stands, and 0.5 s after)
func _metrics(fr: Array, h_hist: Array, warm: float, rtt: float, owd: float, jit: float, pauses := []) -> Dictionary:
	var errs := []
	var base_errs := []
	var backs := 0
	var backs_views := 0
	var halts := 0
	var snaps := 0
	var jumps := 0
	var first_back := []
	var back_ts := []
	var lo := 0
	var halt_ts := []
	for n in range(1, fr.size()):
		var t := float(fr[n][0])
		var dt := (t - float(fr[n - 1][0])) / 1000.0
		var s: Vector2 = (fr[n][1] as Vector2) - (fr[n - 1][1] as Vector2)
		var sa: Vector2 = (fr[n][2] as Vector2) - (fr[n - 1][2] as Vector2)
		if t < 1000.0 or dt <= 0.0:
			continue
		while lo < h_hist.size() - 1 and float(h_hist[lo + 1][0]) < t - rtt - 400.0:
			lo += 1
		var blind := false
		var stands := false
		for pz in pauses:
			blind = blind or (float(pz[0]) >= t - rtt - 100.0 and float(pz[0]) <= t + owd + rtt + jit + 200.0)
			stands = stands or (t + owd >= float(pz[0]) and t + owd < float(pz[1]) + 500.0)
		for pair in [[s, false], [sa, true]]:
			if blind:
				break
			var st: Vector2 = pair[0]
			if st.length() / dt <= BACK_SPEED:
				continue
			var sh := st.normalized()
			var went := false
			var k := lo
			while k < h_hist.size() - 1 and float(h_hist[k][0]) <= t + owd + rtt + jit + 200.0:
				var hs: Vector2 = (h_hist[k + 1][1] as Vector2) - (h_hist[k][1] as Vector2)
				if hs.length() > 1e-4 and hs.normalized().dot(sh) > SIDE_COS:
					went = true
					break
				k += 1
			if not went:
				if pair[1]:
					backs_views += 1
				else:
					backs += 1
					back_ts.append(roundi(t))
					if first_back.size() < 3:
						first_back.append("%d ms %.2f u/s keys %d" % [roundi(t), st.length() / dt, int(fr[n][3])])
		# (a halt: the prediction stopped, his keys held, the views moving and his lead not gone: his drawn place stands)
		if not fr[n][5] and Core.cmd_of(int(fr[n][3])) != Vector2.ZERO and sa.length() / dt > 0.5 \
				and ((fr[n - 1][1] as Vector2) - (fr[n - 1][2] as Vector2)).length() > 0.01 \
				and s.dot(sa.normalized()) < HALT_SHARE * sa.length():
			halts += 1
			if halt_ts.size() < 4:
				halt_ts.append("%d ms keys %d" % [roundi(t), int(fr[n][3])])
		if s.length() > SNAP + SNAP_SPEED * dt:
			jumps += 1
			if s.length() > sa.length() + 0.005:
				snaps += 1
		if t >= warm and not stands:
			var truth := _at(h_hist, t + owd + jit / 2.0)
			if truth.is_finite():
				errs.append((fr[n][1] as Vector2).distance_to(truth))
				base_errs.append((fr[n][2] as Vector2).distance_to(truth))
	return {"p95": _pct(errs, 0.95), "base95": _pct(base_errs, 0.95), "backs": backs, "backs_views": backs_views,
			"halts": halts, "snaps": snaps, "jumps": jumps, "halt_ts": halt_ts, "first_back": first_back, "back_ts": back_ts}


# each time he lets go after a move held 1.5 s or more: how far past where his suit comes to rest his drawn place
# went along his way (the first `skip` of them aside: his stop being learnt)
func _overshoot(r: Dictionary, skip: int) -> float:
	var fr: Array = r["fr"]
	var most := 0.0
	var n := 0
	for i in range(1, fr.size()):
		if int(fr[i][3]) != 0 or int(fr[i - 1][3]) == 0 or float(fr[i - 1][4]) < 1500.0:
			continue
		n += 1
		var t0 := float(fr[i][0])
		var rest := _at(r["h_hist"], t0 + 1450.0)
		var before := _at(r["h_hist"], t0 - 200.0)
		if n <= skip or not rest.is_finite() or rest.distance_to(before) < 0.1:
			continue
		var dir := (rest - before).normalized()
		for j in range(i, fr.size()):
			if float(fr[j][0]) > t0 + 1450.0 or int(fr[j][3]) != 0:
				break
			most = maxf(most, ((fr[j][1] as Vector2) - rest).dot(dir))
	return most


static func _at(hist: Array, t: float) -> Vector2:
	if hist.is_empty() or t > float(hist[-1][0]):
		return Vector2.INF
	for i in range(hist.size() - 1, 0, -1):
		if float(hist[i - 1][0]) <= t:
			var f := (t - float(hist[i - 1][0])) / maxf(float(hist[i][0]) - float(hist[i - 1][0]), 0.001)
			return (hist[i - 1][1] as Vector2).lerp(hist[i][1], clampf(f, 0.0, 1.0))
	return hist[0][1]


static func _pct(a: Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return float(s[int(p * (s.size() - 1))])


static func _share(frames: Array, from: float, mask := -1) -> float:
	var n := 0
	var on := 0
	for f in frames:
		if float(f[0]) >= from and Core.cmd_of(int(f[3])) != Vector2.ZERO and (mask < 0 or int(f[3]) & mask == mask):
			n += 1
			on += 1 if f[2] else 0
	return float(on) / maxf(n, 1)


# ---- the checks ----

func _basic(name: String, r: Dictionary, p95_max: float) -> void:
	_check(not r["nan"], "%s: never NaN" % name)
	_check(float(r["cap_over"]) <= 1e-4, "%s: the lead within its caps (over by %.4f at most)" % [name, float(r["cap_over"])])
	_never_back(name, r)
	# (a link so slow that his suit goes further than CAP_WALK in the time his inputs take: the cap leaves the rest, as
	# the views alone would, less the cap)
	var lim := maxf(p95_max, float(r["base95"]) - Core.CAP_WALK + 0.07)
	_check(float(r["p95"]) < lim, "%s: error p95 %.3f under %.2f%s (views alone %.3f, predicting %d%% of walking frames)" % [
			name, float(r["p95"]), lim, " (capped)" if lim > p95_max else "", float(r["base95"]), roundi(100.0 * float(r["active"]))])


func _never_back(name: String, r: Dictionary) -> void:
	_check(int(r["backs"]) == 0 and int(r["backs_views"]) == 0, "%s: never a step back, all frames (%d; views alone %d) %s" % [
			name, r["backs"], r["backs_views"], ", ".join(r["first_back"])])
	_check(int(r["halts"]) == 0, "%s: never a halt while the views move (%d frames) %s" % [name, r["halts"], ", ".join(r["halt_ts"])])
	_check(int(r["snaps"]) == 0, "%s: never a snap (%d frames)" % [name, r["snaps"]])


func _all(quick: bool) -> void:
	var t0 := Time.get_ticks_msec()
	# links: delay x losses, 40 views a second, 60 frames a second, host A
	var rtts := [30.0, 80.0, 160.0, 250.0]
	var losses := [0.03, 0.10, 0.20]
	if quick:
		rtts = [30.0, 160.0]
		losses = [0.03, 0.20]
	for rtt in rtts:
		for ls in losses:
			var r := _sim({"rtt": rtt, "loss": ls, "seed": int(rtt) + int(ls * 100)})
			var name := "link %d ms, %d%% lost" % [rtt, roundi(ls * 100)]
			_basic(name, r, 0.1)
			_check(not r["tripped"], "%s: the breaker stays closed on a clean walk %s" % [name, r["why"]])
	# the other hosts: quick to start and slow to stop; this test's host before
	for h in [["host B", HOST_B], ["the old test host", HOST_OLD]]:
		var r := _sim({"rtt": 80.0, "loss": 0.05, "host": h[1], "seed": 21})
		_basic(h[0], r, 0.12)
		_check(not r["tripped"], "%s: the breaker stays closed %s" % [h[0], r["why"]])
	# view rates and window rates
	for vps in ([20.0, 10.0, 8.0] if not quick else [8.0]):
		var r := _sim({"rtt": 80.0, "loss": 0.03, "vps": vps, "seed": 30 + int(vps)})
		_basic("%d views a second" % vps, r, 0.1)
		_check(not r["tripped"], "%d views a second: the breaker stays closed %s" % [vps, r["why"]])
	for fps in ([30.0, 144.0, 240.0] if not quick else [240.0]):
		var r := _sim({"rtt": 80.0, "loss": 0.03, "fps": fps, "seed": 50 + int(fps)})
		_basic("window at %d a second" % fps, r, 0.1)
		_check(not r["tripped"], "window at %d a second: the breaker stays closed %s" % [fps, r["why"]])
	# a late picture caught up by the window (its views' place 0.06 on at once) while he walks, at 240 and 60 frames
	var kicks := []
	for k in range(18000, 30000, 1500):
		kicks.append([float(k), Vector2(0.06, 0.0)])
	for fps in [240.0, 60.0]:
		var wk := [[0, 0], [600, W], [30000, 0]]
		var r := _sim({"rtt": 80.0, "loss": 0.03, "fps": fps, "keys": wk, "kicks": kicks, "yaw": -PI / 2.0, "seed": 57})
		_check(int(r["jumps"]) == 0, "a late picture caught up at %d frames a second: no snap (%d frames)" % [fps, r["jumps"]])
	# his keys late (a reliable packet lost and sent again)
	var rk := _sim({"rtt": 80.0, "loss": 0.03, "k_late": 0.3, "seed": 71})
	_basic("keys late (30% sent twice)", rk, 0.15)
	_check(not rk["tripped"], "keys late: the breaker stays closed %s" % rk["why"])
	# turning while he walks
	var rt := _sim({"rtt": 80.0, "loss": 0.03, "turn": 0.8, "seed": 72})
	_check(not rt["nan"] and float(rt["cap_over"]) <= 1e-4, "turning while walking: no NaN, within caps")
	_check(float(rt["p95"]) < 0.15, "turning while walking: error p95 %.3f under 0.15 (views alone %.3f)" % [float(rt["p95"]), float(rt["base95"])])
	# a host whose game runs slow
	for hr in [0.97, 0.96]:
		var rs := _sim({"rtt": 80.0, "loss": 0.03, "host_rate": hr, "seed": 73})
		var nm := "host's game %d%% slow" % roundi(100.0 - hr * 100.0)
		_basic(nm, rs, 0.1)
		_check(absf(float(rs["core"].rate) - hr) < 0.01, "%s: its rate seen %.3f" % [nm, float(rs["core"].rate)])
		_check(not rs["tripped"], "%s: the breaker stays closed %s" % [nm, rs["why"]])
	# the host's game paused (P: its clock stands, views still come) and stalled (H: nothing comes), mid-walk
	var pa := [[19000.0, 21500.0, "P"], [25000.0, 26000.0, "P"]]
	var st := [[18200.0, 18350.0, "H"], [20100.0, 20500.0, "H"], [22300.0, 22420.0, "H"], [24000.0, 24250.0, "H"],
			[26900.0, 27200.0, "H"], [28500.0, 28640.0, "H"]]
	for pc in [["paused (P) twice", pa], ["stalled 0.12-0.4 s six times", st], ["paused and stalled, 4% slow", pa + st]]:
		var cfg := {"rtt": 80.0, "loss": 0.03, "pauses": pc[1], "seed": 77}
		if str(pc[0]).ends_with("slow"):
			cfg["host_rate"] = 0.96
		var rp := _sim(cfg)
		_basic("host " + str(pc[0]), rp, 0.12)
		_check(not rp["tripped"], "host %s: the breaker stays closed %s" % [pc[0], rp["why"]])
		var after := 0
		var walk := 0
		for f in rp["frames"]:
			if float(f[0]) > 29000.0 and Core.cmd_of(int(f[3])) != Vector2.ZERO:
				walk += 1
				after += 1 if f[2] else 0
		_check(walk == 0 or after > walk / 2, "host %s: predicting again after it (%d of %d walking frames)" % [pc[0], after, walk])
	# a jittery link (each picture and move 0 to 60 / 100 ms late, in order): a late picture is no pause of the game
	# (the pictures after it come as much early), so the inputs' delay stays steady and the cut-off closed
	for jc in [[60.0, 80.0], [100.0, 80.0], [100.0, 160.0]]:
		var nm := "jitter %d ms, link %d ms" % [jc[0], jc[1]]
		var rj := _sim({"rtt": jc[1], "loss": 0.03, "jitter": jc[0], "seed": 11 + int(jc[0])})
		_basic(nm, rj, 0.12)
		_check(not rj["tripped"], "%s: the breaker stays closed %s" % [nm, rj["why"]])
	# a slope or a slide along a wall: his suit at half his pace or a little more, or varying, is no wall (the lead
	# goes on at that pace, not pulled back at once)
	var slv := []
	var srng := RandomNumberGenerator.new()
	srng.seed = 4
	for k in range(17000, 30000, 400):
		slv.append([float(k), float(k + 400), srng.randf_range(0.45, 0.75)])
	for sc in [["x0.5", [[17000.0, 30000.0, 0.5]]], ["x0.58", [[17000.0, 30000.0, 0.58]]], ["varying 0.45-0.75", slv]]:
		var rsl := _sim({"rtt": 80.0, "loss": 0.03, "seed": 3, "slow": sc[1]})
		_never_back("slope " + str(sc[0]), rsl)
		_check(not rsl["tripped"], "slope %s: the breaker stays closed %s" % [sc[0], rsl["why"]])
	# run (Shift with his launcher's Run): learnt as its own set
	var rr := _sim({"rtt": 80.0, "loss": 0.03, "keys": _walk_keys(30000.0, [W, W | SHIFT | RUN, R]), "seed": 74})
	_basic("running (Shift = run)", rr, 0.12)
	# crouch held while he walks (TN_COOP_CROUCH_HOLD: walking stands him up): its own set, predicted
	var rc := _sim({"rtt": 80.0, "loss": 0.03, "keys": _walk_keys(30000.0, [W, W | CROUCH, R | CROUCH]), "seed": 78})
	_never_back("crouch held", rc)
	var csh := _share(rc["frames"], WARM, CROUCH)
	_check(csh > 0.5, "crouch held: predicted while he walks with it (%d%% of those frames)" % roundi(100.0 * csh))
	# his stop learnt: let go, his drawn place not past where his suit comes to rest (host A quick to stop, B slow)
	var sk2 := []
	var tt := 0.0
	for i in 14:
		sk2.append([tt + 500.0, W if i % 2 == 0 else R])
		sk2.append([tt + 2500.0, 0])
		tt += 4000.0
	sk2.append([tt, 0])
	for h in [["host A", HOST_A], ["host B", HOST_B]]:
		var r := _sim({"rtt": 80.0, "loss": 0.03, "keys": sk2, "dur": tt + 1500.0, "host": h[1], "warm": 9000.0, "seed": 79})
		var ov := _overshoot(r, 4)
		var td = r["core"].get("tau_down")
		_check(ov <= 0.03, "%s, let go: never more than 0.03 past where his suit rests (%.3f; stop learnt %s s)" % [h[0], ov, td])
		_never_back(h[0] + ", let go", r)
	# against a wall: he walks into it and keeps pressing
	var wk := [[0, 0], [600, W], [2600, 0], [3400, W], [5400, 0], [6000, W], [8000, 0], [8600, W], [12000, 0], [12600, W], [16000, 0]]
	var rw := _sim({"rtt": 80.0, "loss": 0.03, "keys": wk, "dur": 17000.0, "yaw": -PI / 2.0, "wall": 206.0, "warm": 5400.0, "seed": 75})
	_check(not rw["nan"], "against a wall: never NaN")
	_check(not rw["tripped"], "against a wall: the breaker stays closed %s" % rw["why"])
	_wall(rw, 206.0, 80.0)
	# the gates: lead back to none within 0.5 s of each jump key (or his suit in the air) as the views catch up with
	# it, open again 250 ms after, never a step back
	for g in [["Space (jets)", JETS], ["Shift + a direction (Bound)", SHIFT], ["crouch", CROUCH], ["gamepad stick", PAD], ["in the air", 0]]:
		var gk := _walk_keys(WARM).filter(func(e): return float(e[0]) < WARM - 300.0)
		gk.append([WARM - 300.0, 0])
		gk.append([WARM, W])
		gk.append([WARM + 1600.0, W | int(g[1])] if int(g[1]) != 0 else [WARM + 1600.0, W])
		gk.append([WARM + 2200.0, W])
		gk.append([WARM + 3600.0, 0])
		var cfg := {"rtt": 80.0, "loss": 0.03, "keys": gk, "dur": WARM + 4100.0, "seed": 80}
		if int(g[1]) == 0:
			cfg["air"] = [[WARM + 1500.0, WARM + 2100.0]]
		var r := _sim(cfg)
		var before := 0.0
		var after := 1.0
		var reopened := false
		var g0 := WARM + 1600.0 if int(g[1]) != 0 else WARM + 1500.0 + 40.0 + 6.0   # (the air seen when its view comes)
		for f in r["frames"]:
			if float(f[0]) > g0 - 300.0 and float(f[0]) < g0 - 50.0:
				before = maxf(before, float(f[1]))
			if float(f[0]) >= g0 + 500.0 and float(f[0]) < g0 + 600.0:
				after = minf(after, -float(f[1]))
			if float(f[0]) > WARM + 2900.0 and float(f[0]) < WARM + 3600.0 and f[2]:
				reopened = true
		after = -after
		_check(before > 0.02, "gate %s: leading before it (%.3f)" % [g[0], before])
		_check(after <= 0.005, "gate %s: lead back to %.4f within 0.5 s" % [g[0], after])
		_check(reopened, "gate %s: predicting again after it" % g[0])
		_never_back("gate " + str(g[0]), r)
	# the breaker
	var ro := _sim({"rtt": 80.0, "loss": 0.03, "osc": 0.15, "seed": 90, "dur": 25000.0})
	_check(ro["tripped"], "breaker: trips on a truth that oscillates (%s)" % ro["why"])
	var ro2 := _sim({"rtt": 80.0, "loss": 0.03, "osc": 0.08, "seed": 90, "dur": 25000.0})
	_check(ro2["tripped"] and str(ro2["why"]).begins_with("oscillation"), "breaker: its oscillation count trips on a smaller shake (%s)" % ro2["why"])
	var rj := _sim({"rtt": 80.0, "loss": 0.03, "up_jitter": 400.0, "seed": 91, "dur": 25000.0})
	_check(rj["tripped"] and str(rj["why"]).begins_with("latency"), "breaker: trips on inputs whose delay varies (%s)" % rj["why"])
	var rn := _sim({"rtt": 80.0, "loss": 0.03, "osc": 0.15, "breaker": false, "seed": 90, "dur": 25000.0})
	_check(not rn["tripped"], "breaker off (TN_COOP_PREDICT_BREAKER=0): never trips")
	var core_o = ro["core"]
	_check(not core_o.active, "breaker: off for the rest of the mission once tripped")
	core_o.reset_mission()
	_check(not core_o.tripped, "breaker: a new mission starts it again")
	# Stop alone, then W then Stop: half speed (coop_guest.py), a full stop, dropped by an older bridge
	var sk := [[0, 0], [600, STOP], [3000, 0], [3600, STOP], [6000, 0], [6600, STOP], [9000, 0], [9600, STOP], [12000, 0]]
	var ws := []
	tt = 12500.0
	for i in 6:
		ws.append([tt, W])
		ws.append([tt + 1800.0, STOP])
		ws.append([tt + 3600.0, W if i % 2 == 0 else 0])
		ws.append([tt + 4400.0, 0])
		tt += 5000.0
	for sm in ["half", "full", "drop"]:
		var hs := HOST_A.duplicate()
		hs["stop"] = sm
		var r := _sim({"rtt": 80.0, "loss": 0.03, "keys": sk + ws, "dur": tt + 500.0, "host": hs, "warm": 12500.0, "seed": 92})
		var lead := 0.0
		for f in r["frames"]:
			if float(f[0]) < 12000.0 and int(f[3]) & STOP:
				lead = maxf(lead, float(f[1]))
		if sm == "half":
			_check(lead > 0.02, "Stop (half speed): predicted once learnt (lead %.3f)" % lead)
		else:
			_check(lead < 0.005, "Stop (%s): no lead from standing (%.3f)" % [sm, lead])
		_never_back("W then Stop (%s)" % sm, r)
	# nothing predicted before LEARN_N measures of a set of keys
	var r_new := _sim({"rtt": 80.0, "loss": 0.03, "keys": sk, "dur": 12500.0, "warm": 0.0, "seed": 92})
	var first_on := INF
	for f in r_new["frames"]:
		if f[2] and int(f[3]) != 0:
			first_on = float(f[0])
			break
	_check(first_on > 1500.0, "nothing predicted before its pace is learnt (first at %d ms)" % roundi(first_on))
	# views mode
	var rv := _sim({"rtt": 80.0, "loss": 0.03, "mode": 2, "seed": 93})
	_check(not rv["nan"] and float(rv["cap_over"]) <= 1e-4, "views mode: no NaN, within caps")
	print("     views mode (a diagnosis, not a target): error p95 %.3f (views alone %.3f), steps back %d, halts %d" % [
			float(rv["p95"]), float(rv["base95"]), rv["backs"], rv["halts"]])
	_forget_checks()
	_walk_lead()
	_switch()
	_glue()
	_trace_replay()
	_trip_said()
	_latency_ref()
	print("     (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))


# a wall: once the views show it (have him against it, and a round trip and 0.15 s after he pressed his key: what a
# suit from standing takes to show a move) for 0.35 s with his key held, his drawn place no further in than 0.02;
# never behind the views' place along his way; never a step back but while it comes out of the wall
func _wall(r: Dictionary, wall: float, rtt: float) -> void:
	var fr: Array = r["fr"]
	var deep := 0.0
	var behind := 0.0
	var at := -1.0
	var backs := 0
	for i in range(1, fr.size()):
		var t := float(fr[i][0])
		var dr: Vector2 = fr[i][1]
		var a: Vector2 = fr[i][2]
		var held := int(fr[i][3]) & W != 0
		if held and a.x >= wall - 0.01:
			if at < 0.0:
				at = maxf(t, t - float(fr[i][4]) + rtt + 150.0)
		else:
			at = -1.0
		if at >= 0.0 and t - at >= 350.0:
			deep = maxf(deep, dr.x - wall)
		if held:
			behind = maxf(behind, a.x - dr.x)
		var dt := (t - float(fr[i - 1][0])) / 1000.0
		var prev: Vector2 = fr[i - 1][1]
		if t > 1000.0 and dt > 0.0 and prev.x <= wall + 0.005 and (prev.x - dr.x) / dt > BACK_SPEED:
			backs += 1
	_check(deep <= 0.02, "against a wall: the lead out of it within 0.35 s of the views showing it (in by %.3f)" % deep)
	_check(behind <= 0.01, "against a wall: never behind the views' place (%.3f)" % behind)
	_check(backs == 0, "against a wall: never a step back but out of the wall (%d frames)" % backs)
	_check(int(r["halts"]) == 0 and int(r["snaps"]) == 0, "against a wall: no halt, no snap (%d, %d)" % [r["halts"], r["snaps"]])


# what is learnt is forgotten for another suit and when the game's clock goes back; kept over a jump of his place
func _forget_checks() -> void:
	var c = Core.new()
	var learnt := {Core.combo(W): [Vector2(1.3, 0), Vector2(1.3, 0), Vector2(1.3, 0)]}
	c.view(0.0, 1000.0, Vector2(10, 10), 7, 0, 5, 0.0, 20.0)
	c.learned = learnt.duplicate(true)
	c.view(30.0, 1030.0, Vector2(20, 10), 7, 0, 5, 0.0, 20.0)
	_check(c.known(W), "forget: kept over a jump of his place")
	var tt := 30.0
	var cc := 1030.0
	for i in 100:                                            # (2 s at the game's pace, then it stands 3 s, then on)
		tt += 25.0
		cc += 25.0
		c.view(tt, cc, Vector2(20, 10), 7, 0, 5, 0.0, 20.0)
	tt += 3000.0
	for i in 20:
		tt += 25.0
		cc += 25.0
		c.view(tt, cc, Vector2(20, 10), 7, 0, 5, 0.0, 20.0)
	_check(absf(c.rate - 1.0) < 0.01, "a pause of the game is not taken as a slow clock (rate %.3f)" % c.rate)
	c.view(60.0, 1010.0, Vector2(20, 10), 7, 0, 5, 0.0, 20.0)
	_check(not c.known(W), "forget: all learnt forgotten when the game's clock goes back")
	c.learned = learnt.duplicate(true)
	c.view(90.0, 1100.0, Vector2(20, 10), 7, 0, 6, 0.0, 20.0)
	_check(not c.known(W), "forget: all learnt forgotten for another suit")
	c.view(120.0, 20000.0, Vector2(20, 10), 7, 0, 6, 0.0, 20.0)
	c.learned = learnt.duplicate(true)
	c.tripped = true
	c.view(150.0, 100.0, Vector2(20, 10), 7, 0, 6, 0.0, 20.0)
	_check(not c.tripped and not c.known(W), "forget: the game's clock far back (another mission): the breaker too")


# coop_feel.gd: no walking lead while the prediction moves him; as before otherwise
func _walk_lead() -> void:
	var v = load("res://scripts/viewer.gd").new()
	var feel = load("res://scripts/coop_feel.gd").new()
	feel.v = v
	feel.clock_set = true
	feel.step_med = 20.0
	feel.lead = 30.0
	v.play_held = {0x11: true}
	var before: float = feel.amax(25.0)
	feel.predict_walk = true
	var with: float = feel.amax(25.0)
	v.play_held = {}
	var still: float = feel.amax(25.0)
	feel.predict_walk = false
	var still0: float = feel.amax(25.0)
	_check(is_equal_approx(before, 1.8), "walk lead: as before without the prediction (%.3f)" % before)
	_check(is_equal_approx(with, 1.0), "walk lead: none while the prediction moves him and he walks (%.3f)" % with)
	_check(is_equal_approx(still, still0), "walk lead: standing, the same either way (%.3f)" % still)
	v.free()


# TN_COOP_PREDICT unset / 0 / anything else: no object, nothing loaded; 1 / true / on / views (spaces and case aside):
# made
func _switch() -> void:
	var was := OS.get_environment("TN_COOP_PREDICT")
	var on_ := {"1": 1, " 1": 1, "1 ": 1, "true": 1, "TRUE": 1, "on": 1, " On ": 1, "views": 2, " Views": 2, "VIEWS": 2}
	for e in ["", "0", " 0 ", "yes", "off", "false", "2", "view", "1", " 1", "1 ", "true", "TRUE", "on", " On ", "views", " Views", "VIEWS"]:
		OS.set_environment("TN_COOP_PREDICT", e)
		var v = load("res://scripts/viewer.gd").new()
		v.guest_win = true
		var made = v._coop_predict()
		var want: bool = on_.has(e)
		_check((made != null) == want, "switch \"%s\": %s" % [e, "made" if want else "nothing made"])
		if made != null:
			_check(int(made.core.mode) == int(on_.get(e, 0)), "switch \"%s\": mode %d" % [e, made.core.mode])
		v.guest_win = false
		v.coop_predict = null
		v.coop_predict_env = "1"
		_check(v._coop_predict() == null, "switch \"%s\": never for the host or solo window" % e)
		v.free()
	OS.set_environment("TN_COOP_PREDICT", was)
	if was == "":
		OS.unset_environment("TN_COOP_PREDICT")


# coop_predict.gd in a viewer (not in a tree: no window): stamped views and frames through its four hooks' calls, his
# W held. Its reads of the viewer (names, types) work, the core gets the views and his keys, his camera is moved by
# the core's lead and the walking lead of coop_feel.gd is off while it predicts. No packet leaves: the viewer's play
# socket is one with no address (its sends fail, "unconfigured")


func _glue() -> void:
	OS.set_environment("TN_COOP_PREDICT", "1")
	var v = load("res://scripts/viewer.gd").new()
	OS.unset_environment("TN_COOP_PREDICT")
	v.guest_win = true
	v.camera = Camera3D.new()
	v.current = {"map_path": "test", "entry": 1}
	v.smooth_clock = true
	v.play_held = {}
	v.play_udp = PacketPeerUDP.new()
	var feel = v._coop_feel()
	var pr = v._coop_predict()
	_check(pr != null and feel != null, "glue: made in a guest window with TN_COOP_PREDICT=1")
	if pr == null:
		v.free()
		return
	pr.core.breaker_on = false
	pr.sum_t = 1e15                                          # (no status line: nothing written)
	var t := 1000.0
	var clock := 500000
	var pos := Vector2(100.0, 100.0)
	var vel := 0.0
	var moved := 0.0
	var walked := false
	for i in 1500:
		t += 1000.0 / 60.0
		v.ease_frame = t
		if i == 60:
			v.play_held = {0x11: true}
		if i % 2 == 0:                                       # (a view every other frame, the game 25 ms a step)
			clock += 33
			if i >= 60 + 6:
				vel = minf(vel + 0.2, 1.3)
				pos += Core.fwd_of(v.yaw) * vel * 0.033
			v.clk_off = t - 40.0 - float(clock) if i < 4 else minf(float(v.clk_off), t - 40.0 - float(clock))
			v.clock_delay = 50.0
			var pk := PackedByteArray()
			pk.resize(52)
			pk.encode_float(0, pos.x)
			pk.encode_float(4, pos.y)
			pk.encode_s32(24, 0)
			pk.encode_s32(28, 5)
			pk.encode_u32(32, 0x50545347)                   # ("GSTP")
			pk.encode_u32(36, clock)
			pk.encode_u16(40, feel.seq)                      # (each of his moves taken at once)
			pk[42] = 7
			pr.view_in(pk)
		var a := Vector3(pos.x, 0.0, pos.y)
		v.camera.position = a
		v.cam_extra = Vector3.ZERO
		pr.apply()
		v.camera.position = a                                # (the views' place set again in the same frame, as
		v.cam_extra = Vector3.ZERO                           # _live_smooth does: moved again by the same lead)
		pr.apply()
		if pr.core.active and Core.cmd_of(pr._bits()) != Vector2.ZERO:
			walked = true
			moved = maxf(moved, (v.camera.position - a).length())
			_check_quiet(v.camera.position.is_equal_approx(a + Vector3(pr.core.off.x, pr.dy, pr.core.off.y)), "glue: camera = views + lead")
			_check_quiet(feel.predict_walk, "glue: coop_feel's walking lead off while predicting")
	_check(pr.core.states.size() > 0 and pr.core.in_ok, "glue: the core got his views and the time his moves take (%d views kept)" % pr.core.states.size())
	_check(pr._bits() == Core.B_FWD, "glue: W held read as forward (%d)" % pr._bits())
	_check(walked and moved > 0.01, "glue: his camera led by the prediction while he walks (%.3f; its views take his moves at once: a short lead)" % moved)
	_check(quiet_fails == 0, "glue: camera moved by the same lead at each placing in a frame, coop_feel told (%d bad frames)" % quiet_fails)
	v.camera.free()
	v.free()


var quiet_fails := 0


func _check_quiet(ok: bool, _what: String) -> void:
	if not ok:
		quiet_fails += 1


# a trace kept while running, written as the window writes it (a JSON line each), read back and replayed
func _trace_replay() -> void:
	var r := _sim({"rtt": 80.0, "loss": 0.1, "k_late": 0.2, "trace": true, "dur": 20000.0, "seed": 95})
	var core = r["core"]
	var text := JSON.stringify({"mode": core.mode, "breaker": core.breaker_on}, "", false, true) + "\n"
	for e in core.trace:
		text += JSON.stringify(e, "", false, true) + "\n"
	var d := _replay_text(text)
	_check(d >= 0.0 and d < 0.0005, "trace replay: %d calls, offsets within %.6f" % [core.trace.size(), d])


func _replay_text(text: String) -> float:
	var lines := text.split("\n", false)
	if lines.is_empty():
		return -1.0
	var head = JSON.parse_string(lines[0])
	var ev := []
	for i in range(1, lines.size()):
		var e = JSON.parse_string(lines[i])
		if e is Dictionary:
			ev.append(e)
	return Core.replay(ev, int(head.get("mode", 1)), bool(head.get("breaker", true)))


func _replay_file(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var d := _replay_text(text)
	_check(d >= 0.0 and d < 0.0005, "replay of %s: offsets within %.6f" % [path, d])


# the glue's log of the cut-off: once a trip, and again for a second trip after the core started again by itself (a
# game clock far back) in the same mission. Its log goes to a temporary file, deleted when closed
func _trip_said() -> void:
	OS.set_environment("TN_COOP_PREDICT", "1")
	var v = load("res://scripts/viewer.gd").new()
	OS.unset_environment("TN_COOP_PREDICT")
	v.guest_win = true
	v.camera = Camera3D.new()
	v.current = {"map_path": "test", "entry": 1}
	v.smooth_clock = true
	v.play_held = {}
	v.play_udp = PacketPeerUDP.new()
	v._coop_feel()
	var pr = v._coop_predict()
	pr.sum_t = 1e15
	pr.log_f = FileAccess.create_temp(FileAccess.WRITE_READ, "tn_predict_test", "log")
	var t := 1000.0
	var said := []
	for step in ["trip", "same", "restart", "trip"]:
		if step == "trip":
			pr.core._trip("test")
		elif step == "restart":
			pr.core._reset()
		t += 16.0
		v.ease_frame = t
		v.camera.position = Vector3.ZERO
		pr.apply()
		said.append(pr.get("trip_logs"))
	_check(said == [1, 1, 1, 2], "glue: each cut-off logged once, a second one after a restart too (%s)" % [said])
	pr.log_f = null
	v.camera.free()
	v.free()


# the time his inputs take, against a host whose game stands still now and then (a pause, a stall) and runs slow: a
# steady link is no delay that varies. The core alone, its views and moves only: a view every 25 ms of the game while
# it goes (none while it stands), 40 ms each way, his moves every 16 ms
func _latency_ref() -> void:
	for cs in [["paused 2.5 s, stalled 0.12-0.4 s", 1.0], ["the same and 4% slow", 0.96], ["4% slow alone", 0.96, true]]:
		var c = Core.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var stands := [[3000.0, 3150.0], [5000.0, 7500.0], [9000.0, 9400.0], [11000.0, 11120.0], [13000.0, 13250.0]]
		if cs.size() > 2:
			stands = []
		var clock := 100000.0
		var seq := 0
		var got := -1
		var up_q: Array = []
		var down_q: Array = []
		var next_step := 0.0
		var next_move := 0.0
		var lo := INF
		var hi := -INF
		for i in 16000:
			var t := float(i)
			while not up_q.is_empty() and float(up_q[0][0]) <= t:
				got = int(up_q.pop_front()[1])
			var standing := false
			for sp in stands:
				standing = standing or (t >= float(sp[0]) and t < float(sp[1]))
			if standing:
				next_step = t + 1.0
			elif t >= next_step:
				clock += 25.0
				next_step = t + 25.0 / float(cs[1])
				down_q.append([t + 40.0 + rng.randf() * 6.0, clock, got])
			while not down_q.is_empty() and float(down_q[0][0]) <= t:
				var d: Array = down_q.pop_front()
				c.view(t, float(d[1]), Vector2(10, 10), 7, maxi(int(d[2]), 0), 1, 0.0, 25.0)
			if t >= next_move:
				next_move = t + 16.0
				seq += 1
				c.sent_move(seq, t)
				up_q.append([t + 40.0 + rng.randf() * 6.0, seq])
			if i % 250 == 0 and t > 2000.0 and c.in_ok and c.get("in_delay") != null:
				lo = minf(lo, float(c.get("in_delay")))
				hi = maxf(hi, float(c.get("in_delay")))
		_check(not c.tripped, "inputs' delay, host %s: the breaker stays closed %s" % [cs[0], c.trip_reason])
		_check(hi - lo < 30.0, "inputs' delay, host %s: steady (%.0f to %.0f ms of the game)" % [cs[0], lo, hi])

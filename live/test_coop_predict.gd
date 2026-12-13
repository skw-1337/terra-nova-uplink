# Test of the co-op guest's prediction (scripts/coop_predict_core.gd), without the game, the bridge or a network: a
# simulated host game (its own steps, uneven moves, a suit that speeds up and slows down by its own lags, a wall) sends
# stamped views over a simulated link (one-way delay, jitter, losses; his keys as reliable packets that a loss makes
# later, his numbered moves unreliable); a simulated guest window eases them as viewer.gd / coop_feel.gd do and asks
# the core for its lead every frame. Checks: never NaN, the caps, never a step back while a move key is held (his drawn
# place never further back along his way than the views alone would put it, while his suit goes on along it), the error
# against where his suit really is when an input sent now lands (p95 under 0.1 on flat ground, 0.3 against a wall),
# each gate brings the lead back to none within 0.3 s, the breaker trips on a truth that oscillates and on inputs
# whose delay varies too much and never on a clean walk, Stop dropped by an older host is never predicted, coop_feel's
# walking lead is none while the prediction moves him, the switch unset creates nothing, a trace replays within 0.0005.
# No port opened, no window, no file written (the glue's empty numbered moves fail on a socket with no address: the
# "ERR_UNCONFIGURED" lines are those).
#   godot --headless --path . --script res://live/test_coop_predict.gd
#   ... -- --replay <trace.jsonl>     replay a trace written by TN_COOP_PREDICT_TRACE=1 (live game) and say how far apart
#   ... -- --quick                    fewer link cases
# A link so slow that his suit goes further than CAP_WALK in the time his inputs take (from about 160 ms of round
# trip) cannot be brought under 0.1 with that cap: there the error is checked against the views alone less the cap.
extends SceneTree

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

var fails := 0
var checks := 0
var done := false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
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
		W | R: Vector2(1.0, 0.85), STOP: Vector2(0.65, 0.0), W | SHIFT | RUN: Vector2(2.3, 0.0)}


func _true_pace(bits: int, old_host: bool) -> Vector2:
	var k := bits & (W | B | L | R | STOP | SHIFT | RUN)
	if not (bits & RUN):
		k &= ~SHIFT
	if old_host:
		k &= ~STOP                                            # (an older bridge drops his Stop)
	return TRUE_PACE.get(k, Vector2.ZERO)


static func _lag(vp: Array, to: Vector2, dt: float) -> Array:   # (the game's own lags, a little off the core's)
	var v1: Vector2 = vp[0]
	var v2: Vector2 = vp[1]
	var rising := to.length() >= (v1 + v2).length() - 0.01
	var t1 := 0.09 if rising else 0.24
	var t2 := 0.33 if rising else 0.24
	var e1 := exp(-dt / t1)
	var e2 := exp(-dt / t2)
	var g1 := to * 0.3
	var g2 := to * 0.7
	var w := g1 * dt + (v1 - g1) * t1 * (1.0 - e1) + g2 * dt + (v2 - g2) * t2 * (1.0 - e2)
	return [[g1 + (v1 - g1) * e1, g2 + (v2 - g2) * e2], w]


func _sim(cfg: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.get("seed", 7))
	var core = Core.new()
	core.mode = int(cfg.get("mode", 1))
	core.breaker_on = bool(cfg.get("breaker", true))
	core.trace_on = bool(cfg.get("trace", false))
	var owd := float(cfg.get("rtt", 80.0)) / 2.0
	var jit := float(cfg.get("jitter", 6.0))
	var loss := float(cfg.get("loss", 0.0))
	var k_late := float(cfg.get("k_late", 0.0))            # share of his key packets lost once (sent again a round trip later)
	var up_jit := float(cfg.get("up_jitter", 0.0))        # (extra jitter on his moves only: the inputs' delay varying)
	var vps := float(cfg.get("vps", 40.0))
	var fps := float(cfg.get("fps", 60.0))
	var dur := float(cfg.get("dur", 30000.0))
	var keys: Array = cfg.get("keys", _walk_keys(dur))
	var host_rate := float(cfg.get("host_rate", 1.0))
	var old_host := bool(cfg.get("old_host", false))
	var wall := float(cfg.get("wall", INF))              # (his suit cannot go past this x)
	var osc := float(cfg.get("osc", 0.0))                # (the views' place shaken along x this much, 3 a second)
	var air: Array = cfg.get("air", [])                  # [[from ms, to ms]]: his suit in the air in the views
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
	# the window
	var states: Array = []
	var last_clock := -1.0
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
	var prev_drawn := Vector2.INF
	var prev_a := Vector2.INF
	var prev_bits := -1
	var prev_active := false
	# the results
	var errs := []
	var base_errs := []
	var backs := 0
	var nan := false
	var cap_over := 0.0
	var frames := []                                     # [ms, |off|, active, bits]
	var back_at := []
	var last_change := 0.0
	var drawn_at := []                                   # [ms, drawn, views' place] (their truth known at the end)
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
		# the host's game steps
		if t >= h_next:
			var st: float = [17.2, 21.5, 25.8][rng.randi_range(0, 2)]
			h_clock += st
			h_n += 1
			var pace := _true_pace(h_bits, old_host)
			var to := Core.fwd_of(h_yaw) * pace.x + Core.right_of(h_yaw) * pace.y
			var r := _lag(h_vel, to, st / 1000.0)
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
				if last_clock >= 0.0:
					var stp := clock - last_clock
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
				var cd := t - clk_off - delay if clk_off < INF else float(states[-1][0])
				a = states[-1][1]
				if cd <= float(states[0][0]):
					a = states[0][1]
				else:
					for i in range(states.size() - 1, 0, -1):
						if float(states[i - 1][0]) <= cd and cd <= float(states[i][0]):
							var f := (cd - float(states[i - 1][0])) / maxf(float(states[i][0]) - float(states[i - 1][0]), 0.001)
							a = (states[i - 1][1] as Vector2).lerp(states[i][1], f)
							break
			var off: Vector2 = core.frame(t, a, bits, yaw, clk_off, delay, true)
			var drawn := a + off
			if not drawn.is_finite() or not off.is_finite():
				nan = true
			var walking := Core.cmd_of(bits) != Vector2.ZERO
			var cap := Core.CAP_WALK if walking else Core.CAP
			cap_over = maxf(cap_over, off.length() - cap)
			if walking and bits == prev_bits and prev_drawn.is_finite() and t >= 3000.0:
				var c := Core.cmd_of(bits)
				var dir := (Core.fwd_of(yaw) * c.x + Core.right_of(yaw) * c.y).normalized()
				if (drawn - prev_drawn).dot(dir) < minf((a - prev_a).dot(dir), 0.0) - 1e-4:   # (back further than the views)
					back_at.append([t, dir, (drawn - prev_drawn).dot(dir), core.active, off.length(), (a - prev_a).dot(dir)])   # (a step back if his suit was going on)
			prev_drawn = drawn
			prev_a = a
			prev_bits = bits
			prev_active = core.active
			frames.append([t, off.length(), core.active, bits])
			if t >= warm:
				drawn_at.append([t, drawn, a, core.active, t - last_change])
	for e in back_at:                                    # (his suit going on along his way then: an elastic)
		var tt := float(e[0]) + owd + jit / 2.0
		var p0 := _at(h_hist, tt - 30.0)
		var p1 := _at(h_hist, tt)
		if p0.is_finite() and p1.is_finite() and (p1 - p0).dot(e[1]) / 0.03 > 0.05:
			backs += 1
	for e in drawn_at:                                   # (where his suit is when an input sent then lands)
		var truth := _at(h_hist, float(e[0]) + owd + jit / 2.0)
		if truth.is_finite():
			errs.append((e[1] as Vector2).distance_to(truth))
			base_errs.append((e[2] as Vector2).distance_to(truth))
	return {"p95": _pct(errs, 0.95), "base95": _pct(base_errs, 0.95), "backs": backs, "nan": nan, "cap_over": cap_over,
			"tripped": core.tripped, "why": core.trip_reason, "frames": frames, "core": core, "step_backs": core.step_backs,
			"active": _share(frames, warm)}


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


static func _share(frames: Array, from: float) -> float:
	var n := 0
	var on := 0
	for f in frames:
		if float(f[0]) >= from and Core.cmd_of(int(f[3])) != Vector2.ZERO:
			n += 1
			on += 1 if f[2] else 0
	return float(on) / maxf(n, 1)


# ---- the checks ----

func _basic(name: String, r: Dictionary, p95_max: float) -> void:
	_check(not r["nan"], "%s: never NaN" % name)
	_check(float(r["cap_over"]) <= 1e-4, "%s: the lead within its caps (over by %.4f at most)" % [name, float(r["cap_over"])])
	_check(int(r["backs"]) == 0 and int(r["step_backs"]) == 0, "%s: never a step back (%d, %d by a cap)" % [name, r["backs"], r["step_backs"]])
	# (a link so slow that his suit goes further than CAP_WALK in the time his inputs take: the cap leaves the rest, as
	# the views alone would, less the cap)
	var lim := maxf(p95_max, float(r["base95"]) - Core.CAP_WALK + 0.06)
	_check(float(r["p95"]) < lim, "%s: error p95 %.3f under %.2f%s (views alone %.3f, predicting %d%% of walking frames)" % [
			name, float(r["p95"]), lim, " (capped)" if lim > p95_max else "", float(r["base95"]), roundi(100.0 * float(r["active"]))])


func _all(quick: bool) -> void:
	var t0 := Time.get_ticks_msec()
	# links: delay x losses, 40 views a second, 60 frames a second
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
	# view rates and window rates
	for vps in ([20.0, 10.0, 8.0] if not quick else [8.0]):
		var r := _sim({"rtt": 80.0, "loss": 0.03, "vps": vps, "seed": 30 + int(vps)})
		_basic("%d views a second" % vps, r, 0.1)
		_check(not r["tripped"], "%d views a second: the breaker stays closed %s" % [vps, r["why"]])
	for fps in ([30.0, 144.0] if not quick else [144.0]):
		var r := _sim({"rtt": 80.0, "loss": 0.03, "fps": fps, "seed": 50 + int(fps)})
		_basic("window at %d a second" % fps, r, 0.1)
		_check(not r["tripped"], "window at %d a second: the breaker stays closed %s" % [fps, r["why"]])
	# his keys late (a reliable packet lost and sent again)
	var rk := _sim({"rtt": 80.0, "loss": 0.03, "k_late": 0.3, "seed": 71})
	_basic("keys late (30% sent twice)", rk, 0.15)
	_check(not rk["tripped"], "keys late: the breaker stays closed %s" % rk["why"])
	# turning while he walks
	var rt := _sim({"rtt": 80.0, "loss": 0.03, "turn": 0.8, "seed": 72})
	_check(not rt["nan"] and float(rt["cap_over"]) <= 1e-4, "turning while walking: no NaN, within caps")
	_check(float(rt["p95"]) < 0.15, "turning while walking: error p95 %.3f under 0.15 (views alone %.3f)" % [float(rt["p95"]), float(rt["base95"])])
	# a host whose game runs slow
	var rs := _sim({"rtt": 80.0, "loss": 0.03, "host_rate": 0.97, "seed": 73})
	_basic("host's game 3% slow", rs, 0.1)
	_check(absf(float(rs["core"].rate) - 0.97) < 0.01, "host's game 3%% slow: its rate seen %.3f" % float(rs["core"].rate))
	# run (Shift with his launcher's Run): learnt as its own set
	var rr := _sim({"rtt": 80.0, "loss": 0.03, "keys": _walk_keys(30000.0, [W, W | SHIFT | RUN, R]), "seed": 74})
	_basic("running (Shift = run)", rr, 0.12)
	# against a wall: he walks into it and keeps pressing
	var wk := [[0, 0], [600, W], [2600, 0], [3400, W], [5400, 0], [6000, W], [8000, 0], [8600, W], [12000, 0], [12600, W], [16000, 0]]
	var rw := _sim({"rtt": 80.0, "loss": 0.03, "keys": wk, "dur": 17000.0, "yaw": -PI / 2.0, "wall": 206.0, "warm": 5400.0, "seed": 75})
	_basic("against a wall", rw, 0.3)
	_check(not rw["tripped"], "against a wall: the breaker stays closed %s" % rw["why"])
	# the gates: lead back to none within 0.3 s of each jump key (or his suit in the air), open again 250 ms after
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
			if float(f[0]) >= g0 + 300.0 and float(f[0]) < g0 + 400.0:
				after = minf(after, -float(f[1]))
			if float(f[0]) > WARM + 2900.0 and float(f[0]) < WARM + 3600.0 and f[2]:
				reopened = true
		after = -after
		_check(before > 0.02, "gate %s: leading before it (%.3f)" % [g[0], before])
		_check(after <= 0.005, "gate %s: lead back to %.4f within 0.3 s" % [g[0], after])
		_check(reopened, "gate %s: predicting again after it" % g[0])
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
	# Stop dropped by an older host: never predicted
	var sk := [[0, 0], [600, STOP], [3000, 0], [3600, STOP], [6000, 0], [6600, STOP], [9000, 0], [9600, STOP], [12000, 0]]
	var r_old := _sim({"rtt": 80.0, "loss": 0.03, "keys": sk, "dur": 12500.0, "old_host": true, "warm": 0.0, "seed": 92})
	var stop_on := 0
	var stop_off := 0.0
	for f in r_old["frames"]:
		if int(f[3]) & STOP:
			stop_on += 1 if f[2] else 0
			stop_off = maxf(stop_off, float(f[1]))
	_check(stop_on == 0 and stop_off == 0.0, "Stop on an older host (dropped): never predicted (%d frames, lead %.3f)" % [stop_on, stop_off])
	var r_new := _sim({"rtt": 80.0, "loss": 0.03, "keys": sk, "dur": 12500.0, "warm": 0.0, "seed": 92})
	var stop_new := 0
	for f in r_new["frames"]:
		if int(f[3]) & STOP and f[2]:
			stop_new += 1
	_check(stop_new > 0, "Stop on a newer host (half speed): predicted once learnt (%d frames)" % stop_new)
	# nothing predicted before LEARN_N measures of a set of keys
	var first_on := INF
	for f in r_new["frames"]:
		if f[2] and int(f[3]) != 0:
			first_on = float(f[0])
			break
	_check(first_on > 1500.0, "nothing predicted before its pace is learnt (first at %d ms)" % roundi(first_on))
	# views mode
	var rv := _sim({"rtt": 80.0, "loss": 0.03, "mode": 2, "seed": 93})
	_check(not rv["nan"] and float(rv["cap_over"]) <= 1e-4, "views mode: no NaN, within caps")
	print("     views mode (a diagnosis, not a target): error p95 %.3f (views alone %.3f), steps back %d, %d by a cap" % [
			float(rv["p95"]), float(rv["base95"]), rv["backs"], rv["step_backs"]])
	_forget_checks()
	_walk_lead()
	_switch()
	_glue()
	_trace_replay()
	_trip_said()
	_latency_ref()
	print("     (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))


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

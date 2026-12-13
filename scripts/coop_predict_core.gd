extends RefCounted
# The co-op guest's own suit drawn where his move keys are taking it: the sums alone, no viewer, no file, no network
# (coop_predict.gd feeds it from his window; live/test_coop_predict.gd from simulated links; a trace replays into it).
# Built from the 02/12/2026 prototype (scripts/coop_predict.gd as first committed), with the plan of 13/12/2026
# (Uplink_publish_2.8/PREDICTION_INVITE_plan.md):
#  - his keys as the host's bridge reads them (live/coop_guest.py: forward = W, or Stop at half; back S; a step left /
#    right on the wire's 0x1E / 0x20, which his window sends for the game's Z / C: his A / D turn his view, viewer.gd
#    _play_scancode, guest_keys.gd);
#  - his suit's pace learnt from the views for each set of keys (walk, run, Stop, diagonals, crouch held): LEARN_N
#    steady measures before that set is predicted at all; all forgotten for another suit or a game clock that went
#    back. A Stop that leaves his suit standing (an older bridge drops it, TN_COOP_STOP=0) is learnt as a stop;
#  - how fast his suit stops when he lets go learnt from the views as well (tau_down, TAU_DOWN0 until then: a little
#    short, so his view stops before the views rather than past them);
#  - never a step back, whatever happens (keys held, changed or let go, a gate, the cut-off, old views): his drawn
#    place never goes back along his way (his keys' while held, the last one after) further than his predicted suit's
#    own way or the views' place goes that frame. A lead the sums no longer explain (the prediction stopped, or held
#    keys and too much of it) fades only as the views catch up with it (at most BETA of their way each frame, so his
#    view never halts while they move); one left over once all stands still goes at RESID_SPEED. A wall or a unit
#    (his keys say go, the views have him still): the lead goes back to the views' place over COLLAPSE_TAU, never past;
#  - at most CAP_WALK ahead while a move key is held, CAP otherwise (a lead over it fades as above);
#  - a gate shut from the moment a jump's key goes down (Space, Shift with a direction and no run, the crouch key's
#    press, the gamepad's stick) or his suit is off the ground, open again GATE_OPEN_MS after: shut, nothing new is
#    predicted and the lead fades as above;
#  - no new picture for STALE_STEPS of the views' gaps: the lead stops growing at once (his view goes on with the
#    views' place only);
#  - the time his inputs take measured against the host's game clock as it comes (a line through the pictures'
#    arrivals, made continuous over the game's pauses, stalls and screens: c_shift), so a pause or a host's clock a few
#    % slow is not a delay that varies; inputs sent before such a pause are no measure. A picture only late on the link
#    (the ones after it come as much early, within LATE_MS) is no pause: what was added for it is given back;
#  - a set of keys learnt mid-way: his view glides to its lead (at most CORR_SPEED faster than his suit), forward;
#  - a host's game clock slower than ours: his predicted pace as much slower (the game moves him by its clock);
#  - the breaker: within BRK_WIN, BRK_BIG_N big corrections, an oscillation, an error that lasts or inputs whose delay
#    varies too much: off until the mission ends (trip_reason says why). breaker_on false: never (bench only).
# 13/12/2026, after the laptop's review: the delay against the pause-free clock, never a step back in every case (it
# was only with the same keys held), the stop's time learnt, the wall, Stop as a stop, crouch, the leap at any frame
# rate. Still unproven in a real game. Then: a jittery link's late pictures given back (they tripped the cut-off from
# about 100 ms of jitter), and only a wall (eta under ETA_WALL) pulls the lead back, not a slope that slows him.
# Mode 1: as above. Mode 2 ("views"): the lead from the views' own speed only, nothing guessed from his keys.
# Everything that goes in is given by its caller; trace (when on) keeps each call, replay() runs them again.

const B_FWD := 1                       # his keys held, as his window sent them (coop_predict.gd bits)
const B_BACK := 2
const B_LEFT := 4
const B_RIGHT := 8
const B_STOP := 16
const B_SHIFT := 32
const B_JETS := 64
const B_CROUCH := 128
const B_PAD := 256                     # (his gamepad's left stick off centre: not predicted)
const B_RUN := 512                     # (his launcher's Run instead of Bound: Shift runs)

const HIST_MS := 900.0
const STATES_MS := 1600.0
const ANCHOR_MS := 200.0
const ANCHOR_TAU := 0.05
const ANCHOR_GAPS := 2.5               # (at least this many of the views' gaps: three pictures)
const STALL_N := 3
const STALL_MS := 90.0
const STALL_START := 150.0
const LAT_MAX := 450.0
const CAP := 0.6                       # units ahead at most
const CAP_WALK := 0.25                 # ... while a move key is held
const CORR_TAU := 0.15
const CORR_SPEED := 1.0
const FADE_TAU := 0.06
const STALE_MS := 300.0                # no view at all for this long: off
const STALE_STEPS := 1.5               # no new picture for this many of the views' gaps: the lead stops growing
const LEAP_SPEED := 15.0
const LEAP_DIST := 0.3                 # (and at least this far in one frame: a late picture caught up is no leap)
const IN_MS := 4000.0
const IN_MIN := 3
const IN_STEP := 0.5
const IN_GAP := 0.5
const AIR_FROM := 0.35
const FAST_SHARE := 0.3
const TAU_FAST := 0.1
const TAU_SLOW := 0.3
const TAU_DOWN0 := 0.12               # (s) his suit's stop before any is measured (tau_down)
const TAU_DOWN_MIN := 0.03
const TAU_DOWN_MAX := 0.6
const REL_SPAN := 1000.0               # ms of the game after he let go that a stop is measured over
const REL_PRE := 200.0                 # ... his pace taken over this much before
const REL_KEEP := 5
const BETA := 0.6                      # a lead the sums no longer explain: at most this share of the views' way back
const RESID_SPEED := 0.1               # units/s: a lead left once the views stand still
const STILL_SPEED := 0.05              # units/s: the views slower than this stand still
const COLLAPSE_TAU := 0.08             # (s) a wall: the lead back to the views' place
const COLLAPSE_SPEED := 3.0            # units/s at most
const BACK_SPEED := 0.15               # units/s back along his way: counted in step_backs (the status line)
const PAUSE_MIN := 60.0                # game ms lost between two pictures: the game stood still (a pause, a stall)
const LATE_MS := 1000.0                # (ms) ... unless the pictures after it come as much early within this: a late one
const TAU_UP := 0.3
const ETA_RATE := 8.0
const ETA_LOW := 0.6
const ETA_HIGH := 0.85
const ETA_WALL := 0.25                 # (a wall or a unit: _stalled puts eta to none; a slope or a slide along a wall
                                       # that only slows him stays predicted, at eta)
const DEV_FREE := 0.3
const LEARN_N := 3                     # steady measures of a set of keys before it is predicted
const LEARN_KEEP := 7
const LEARN_EVERY := 150.0             # ms between two measures
const LEARN_MIN := 0.3                 # units/s: slower is no measure (a wall; Stop on an older host, which drops it)
const GATE_OPEN_MS := 250.0
const RATE_WIN := 3000.0               # ms of views the host's clock rate is taken over
const RATE_SPAN := 1500.0              # ... at least
const RATE_MIN := 0.5
const BRK_WIN := 10000.0
const BRK_BIG := 0.2                   # a big correction: his drawn place this far from where the views and his keys say
const BRK_BIG_LOW := 0.1               # (counted again once back under this)
const BRK_BIG_N := 3
const BRK_OSC := 0.04                  # along his way: the error's side changing beyond this...
const BRK_OSC_N := 8                   # ... this often
const BRK_ERR := 0.12                  # an error over this...
const BRK_ERR_MS := 2000.0             # ... this long
const BRK_LAT_N := 8                   # his inputs' delay: at least this many...
const BRK_LAT_SPREAD := 120.0          # ... spread over more than this (ms, 10th to 90th)
const TRACE_MAX := 200000

var mode := 1
var breaker_on := true
var trace_on := false
var trace: Array = []

# what comes out
var off := Vector2.ZERO                # his view and suit moved by this (x z) from the views' place
var active := false
var tripped := false
var trip_reason := ""
var gate_open := true
var lat := 0.0
var rate := 1.0
var err := 0.0                         # his drawn place from where the views and his keys put him (units)
var step_backs := 0                    # frames his drawn place went back along his way faster than BACK_SPEED, a wall
                                       # aside (should stay 0)
var tau_down := TAU_DOWN0              # his suit's stop (s): learnt from the views when he lets go
var taus: Array = []

var learned: Dictionary = {}           # set of keys -> [Vector2 (forward, right) units a game second]
var hist: Array = []                   # [ms, bits, yaw, v_keys]
var states: Array = []                 # [game clock ms, Vector2]
var arrivals: Array = []               # [ms, game clock] of new pictures (the host's clock rate)
var sent: Dictionary = {}
var sent_last := -100000.0
var ack_seen := -1
var ins: Array = []
var in_delay := 0.0                    # (game ms) an input sent at s lands at the host's clock _ref(s) + this (_land)
var in_ok := false
var c_shift := 0.0                     # game ms the host's game stood still since the clock was taken (added to it)
var rebase_t := -100000.0              # (our ms) the last time it stood still: inputs sent before are no measure
var lates: Array = []                  # [our ms, ms added to c_shift, ms given back, lateness since, rebase_t before]
var ref_n := 0.0                       # the line through the pictures' arrivals: our ms, the game's (+ c_shift), slope
var ref_c := 0.0
var ref_k := 1.0
var own_view := false
var suit := -1
var clock_ok := false
var view_t := -100000.0
var picture_t := -100000.0
var up := 0.0
var gap_med := 25.0
var gaps: Array = []
var eta := 1.0
var cmd := Vector2.ZERO
var cmd_bits := 0
var cmd_t := -100000.0
var mdir := Vector2.ZERO               # his way while he last walked (after he lets go: what never goes back)
var rel_t := -1.0                      # (our ms) he let go after a steady walk: his stop measured (-1: none)
var dir_last := Vector2.ZERO
var zero_t := -100000.0
var learn_t := 0.0
var gate_t := -100000.0
var last_t := -1.0
var last_a := Vector2.INF
var drawn := Vector2.INF
var was_active := false
var v_anchor := Vector2.ZERO
var c_anchor := 0.0
var anchor_ok := false
var v_end := Vector2.ZERO
var v_keys := [Vector2.ZERO, Vector2.ZERO]
var way := Vector2.ZERO
var refresh_t := -100000.0
# the breaker's
var big_ev: Array = []
var big_hi := false
var osc_ev: Array = []
var osc_side := 0
var err_t0 := -1.0
var settled := false                   # (since it started predicting, his drawn place came near where it should once)
# the summary's (since the last one)
var sum_frames := 0
var sum_active := 0
var sum_err: Array = []
var sum_big := 0


static func cmd_of(bits: int) -> Vector2:
	var f := (1.0 if bits & B_FWD else (0.5 if bits & B_STOP else 0.0)) - (1.0 if bits & B_BACK else 0.0)
	var s := (1.0 if bits & B_RIGHT else 0.0) - (1.0 if bits & B_LEFT else 0.0)
	return Vector2(f, s)


# a set of keys: his way (forward in halves, a step), whether Shift runs with it, whether his crouch key is held
static func combo(bits: int) -> int:
	var c := cmd_of(bits)
	var run := 1 if bits & B_SHIFT and bits & B_RUN else 0
	var low := 1 if bits & B_CROUCH else 0
	return (roundi(c.x * 2.0) + 2) + 5 * (roundi(c.y) + 1) + 15 * run + 30 * low


static func fwd_of(yaw: float) -> Vector2:                  # (the viewer's yaw: forward -sin, -cos; right cos, -sin)
	return Vector2(-sin(yaw), -cos(yaw))


static func right_of(yaw: float) -> Vector2:
	return Vector2(cos(yaw), -sin(yaw))


func known(bits: int) -> bool:
	if cmd_of(bits) == Vector2.ZERO:
		return true
	var m = learned.get(combo(bits))
	return m != null and (m as Array).size() >= LEARN_N


# his pace for that set of keys (the median of its measures, each part on its own)
func pace(bits: int) -> Vector2:
	if cmd_of(bits) == Vector2.ZERO:
		return Vector2.ZERO
	var m = learned.get(combo(bits))
	if m == null or (m as Array).size() < LEARN_N:
		return Vector2.ZERO
	var xs: Array = (m as Array).map(func(e): return (e as Vector2).x)
	var ys: Array = (m as Array).map(func(e): return (e as Vector2).y)
	xs.sort()
	ys.sort()
	return Vector2(float(xs[xs.size() / 2]), float(ys[ys.size() / 2]))


# a set of keys his suit stands still with (its pace learnt as none)
func _halts(bits: int) -> bool:
	return pace(bits).length() < 0.05


func _base(bits: int, yaw: float) -> Vector2:
	var p := pace(bits)
	return fwd_of(yaw) * p.x + right_of(yaw) * p.y


func reset_mission() -> void:
	if trace_on:
		_trace({"e": "r"})
	_reset()


func _reset() -> void:
	learned.clear()
	hist.clear()
	states.clear()
	arrivals.clear()
	gaps.clear()
	ins.clear()
	sent.clear()
	in_ok = false
	c_shift = 0.0
	lates.clear()
	rebase_t = -100000.0
	taus.clear()
	tau_down = TAU_DOWN0
	rel_t = -1.0
	mdir = Vector2.ZERO
	ack_seen = -1
	anchor_ok = false
	off = Vector2.ZERO
	drawn = Vector2.INF
	way = Vector2.ZERO
	eta = 1.0
	rate = 1.0
	tripped = false
	trip_reason = ""
	big_ev.clear()
	osc_ev.clear()
	big_hi = false
	osc_side = 0
	err_t0 = -1.0
	step_backs = 0


func _forget() -> void:
	learned.clear()
	states.clear()
	gaps.clear()
	arrivals.clear()
	c_shift = 0.0
	lates.clear()
	anchor_ok = false
	rel_t = -1.0


func _trace(e: Dictionary) -> void:
	if trace.size() < TRACE_MAX:
		trace.append(e)


# his numbered move s left at now (coop_feel.gd look_sent)
func sent_move(s: int, now: float) -> void:
	if trace_on:
		_trace({"e": "s", "s": s, "t": now})
	sent[s] = now
	sent_last = now
	if sent.size() > 256:
		for n in sent.keys():
			if now - float(sent[n]) > 3000.0:
				sent.erase(n)


# a view without a stamp (an older host): nothing predicted
func view_plain(now: float) -> void:
	if trace_on:
		_trace({"e": "p", "t": now})
	own_view = false
	clock_ok = false


# a stamped view: its picture's game clock, his place in it (x z), its flags (1: his own suit, 2: ack holds one of his
# moves, 4: the clock is the game's), the last of his moves it holds, the suit it is seen from, that suit over the
# ground, and the game's usual step (coop_feel.gd step_med)
func view(now: float, clock: float, p: Vector2, flags: int, ack: int, who: int, height: float, step: float) -> void:
	if trace_on:
		_trace({"e": "v", "t": now, "c": clock, "x": p.x, "z": p.y, "f": flags, "a": ack, "w": who, "u": height, "st": step})
	view_t = now
	own_view = flags & 1 != 0
	clock_ok = flags & 4 != 0
	if who != suit:                                         # (another suit of his: everything of the last one forgotten)
		suit = who
		_forget()
		off = Vector2.ZERO
		drawn = Vector2.INF
	if clock_ok and (states.is_empty() or clock != float(states[-1][0])):
		if not states.is_empty() and clock < float(states[-1][0]) - 5000.0:
			_reset()                                        # (the game's clock far back: another mission, a reload)
		elif not states.is_empty() and clock < float(states[-1][0]):
			_forget()                                       # (the clock back: his pace learnt again)
		elif not states.is_empty() and p.distance_to(states[-1][1]) > 4.0:
			states.clear()                                  # (a jump: his way in the views afresh)
			gaps.clear()
			anchor_ok = false
		if not states.is_empty():
			gaps.append(clock - float(states[-1][0]))
			if gaps.size() > 40:
				gaps.pop_front()
			var g := gaps.duplicate()
			g.sort()
			gap_med = clampf(float(g[g.size() / 2]), 4.0, 150.0)
		up = height
		states.append([clock, p])
		while states.size() > 2 and clock - float(states[0][0]) > STATES_MS:
			states.pop_front()
		# (the game stood still since the last picture: a pause, a game screen, DOSBox short of time. Its clock goes on
		# from where it stopped: the time it lost is added from here, so the line through the arrivals goes straight on
		# and neither its rate nor the inputs' delay jump)
		if not arrivals.is_empty():
			var lost := (now - float(arrivals[-1][0])) * rate - (clock + c_shift - float(arrivals[-1][1]))
			# (a picture late on the link, the ones after it come as much early: not a pause. What was added for it is
			# given back as they show it, from the pictures since it: the line stays straight with a jittery link)
			while not lates.is_empty() and now - float(lates[0][0]) > LATE_MS:
				lates.pop_front()
			for k in range(lates.size() - 1, -1, -1):
				var lt: Array = lates[k]
				lt[3] = float(lt[3]) + lost
				var g := clampf(-float(lt[3]), 0.0, float(lt[1])) - float(lt[2])
				if g > 0.0:
					lt[2] = float(lt[2]) + g
					c_shift -= g
					for e in arrivals:
						if float(e[0]) >= float(lt[0]):
							e[1] = float(e[1]) - g
					if float(lt[2]) >= float(lt[1]) - 1e-3 and k == lates.size() - 1:
						rebase_t = float(lt[4])                 # (all of it given back: no pause after all)
						lates.pop_back()
			if lost > PAUSE_MIN:
				lates.append([now, lost, 0.0, 0.0, rebase_t])
				c_shift += lost
				rebase_t = now
		picture_t = now
		arrivals.append([now, clock + c_shift])
		while arrivals.size() > 2 and now - float(arrivals[0][0]) > RATE_WIN:
			arrivals.pop_front()
		var span := now - float(arrivals[0][0])
		if span >= RATE_SPAN:
			rate = clampf((clock + c_shift - float(arrivals[0][1])) / span, RATE_MIN, 1.0)
		else:
			rate = 1.0
		_fit_ref()
	if flags & 2 and ack != ack_seen:
		ack_seen = ack
		# (no measure from a move sent before the game last stood still, nor while it stands: its clock is not going)
		if sent.has(ack) and float(sent[ack]) >= rebase_t and clock_ok and now - picture_t <= PAUSE_MIN \
				and not arrivals.is_empty():
			var st: float = step if step > 0.0 else 16.0
			ins.append([now, clock + c_shift + IN_STEP * st - IN_GAP * gap_med - _ref(float(sent[ack]))])
			while ins.size() > 1 and now - float(ins[0][0]) > IN_MS:
				ins.pop_front()
			if ins.size() >= IN_MIN:
				var o: Array = ins.map(func(e): return float(e[1]))
				o.sort()
				in_delay = float(o[o.size() / 2])
				in_ok = true
				if breaker_on and not tripped and o.size() >= BRK_LAT_N:
					var spread := float(o[int(0.9 * (o.size() - 1))]) - float(o[int(0.1 * (o.size() - 1))])
					if spread > BRK_LAT_SPREAD:
						_trip("latency (inputs' delay spread %d ms)" % roundi(spread))


# the line through the pictures' arrivals (the host's clock plus c_shift as it comes, against ours): at their mean,
# with their own slope once they span 300 ms (a host's clock a few % slow is then no drift)
func _fit_ref() -> void:
	var n := arrivals.size()
	var sn := 0.0
	var sc := 0.0
	for e in arrivals:
		sn += float(e[0])
		sc += float(e[1])
	ref_n = sn / n
	ref_c = sc / n
	ref_k = rate
	if n >= 4 and float(arrivals[-1][0]) - float(arrivals[0][0]) >= 300.0:
		var num := 0.0
		var den := 0.0
		for e in arrivals:
			var dn := float(e[0]) - ref_n
			num += dn * (float(e[1]) - ref_c)
			den += dn * dn
		if den > 0.0:
			ref_k = clampf(num / den, RATE_MIN, 1.05)


# the host's clock (plus c_shift) of the picture that comes at our ms t
func _ref(t: float) -> float:
	return ref_c + ref_k * (t - ref_n)


# the host's game clock at which an input sent at our ms s lands, and back
func _land(s: float) -> float:
	return _ref(s) - c_shift + in_delay


func _sent_of(c: float) -> float:
	return ref_n + (c + c_shift - in_delay - ref_c) / maxf(ref_k, RATE_MIN)


# an empty numbered move is due now (the time his inputs take kept known while he sends none)
func want_refresh(now: float) -> bool:
	if not own_view or not clock_ok:
		return false
	if now - refresh_t < (1500.0 if ins.size() >= IN_MIN else 500.0):
		return false
	if now - sent_last < (1000.0 if ins.size() >= IN_MIN else 400.0):
		return false
	refresh_t = now
	return true


func _trip(why: String) -> void:
	tripped = true
	trip_reason = why


# each frame: now (the frame's own time, ms), the views' place of his view (x z), his keys (bits), his yaw, the
# viewer's clock offset and delay, ok (nothing of the viewer's against it: his own view, no photo mode, no menu, no
# fade, a map), and whether the views' place jumped. Out: off
func frame(now: float, a: Vector2, bits: int, yaw: float, clk_off: float, delay: float, ok_ext: bool) -> Vector2:
	if trace_on:
		var e := {"e": "f", "t": now, "x": a.x, "z": a.y, "b": bits, "y": yaw, "d": delay, "o": ok_ext}
		if is_finite(clk_off):
			e["k"] = clk_off                                # (none: not known yet)
		_trace(e)
	_frame(now, a, bits, yaw, clk_off, delay, ok_ext)
	if trace_on:
		trace[-1]["out"] = [off.x, off.y]
	return off


func _frame(now: float, a: Vector2, bits: int, yaw: float, clk_off: float, delay: float, ok_ext: bool) -> void:
	var dt := clampf((now - last_t) / 1000.0, 0.0, 0.1) if last_t >= 0.0 else 0.0
	last_t = now
	var c := cmd_of(bits)
	var pressed := bits & ~cmd_bits
	var air := up > AIR_FROM
	if combo(bits) != combo(cmd_bits) or c != cmd:
		# (he let go after a steady walk, on the ground: how fast his suit stops is measured from the views)
		var was_steady := cmd != Vector2.ZERO and now - cmd_t >= lat + 3.0 * TAU_UP * 1000.0
		rel_t = now if c == Vector2.ZERO and was_steady and gate_open and not air and eta >= ETA_HIGH and in_ok else -1.0
		cmd_t = now
		if c != Vector2.ZERO:
			if dir_last == Vector2.ZERO or c.normalized().dot(dir_last) < 0.7 or (cmd == Vector2.ZERO and now - zero_t > 300.0):
				eta = 1.0
			dir_last = c.normalized()
		else:
			zero_t = now
	cmd = c
	cmd_bits = bits
	var jump_key := bits & (B_JETS | B_PAD) != 0 or pressed & B_CROUCH != 0 \
			or (bits & B_SHIFT != 0 and bits & B_RUN == 0 and c != Vector2.ZERO)
	if jump_key or air:
		gate_t = now
		rel_t = -1.0
	gate_open = now - gate_t >= GATE_OPEN_MS
	var r := rate if mode == 1 else 1.0
	if not hist.is_empty() and dt > 0.0 and not air:
		var hp: Array = hist[-1]
		var to: Vector2 = _base(int(hp[1]), float(hp[2])) * eta if known(int(hp[1])) else v_anchor
		v_keys = _seg(v_keys, to, dt * r, tau_down)[0]
	hist.append([now, bits, yaw, v_keys.duplicate()])
	while hist.size() > 2 and now - float(hist[1][0]) > HIST_MS:
		hist.pop_front()
	var jumped: bool = not a.is_finite() or (last_a.is_finite() and a.distance_to(last_a) > 4.0)
	var a_len := (a - last_a).length() if last_a.is_finite() and not jumped else 0.0
	var leap: bool = dt > 0.0 and a_len > LEAP_DIST and a_len / dt > LEAP_SPEED
	var a_step := (a - last_a) if last_a.is_finite() and not jumped else Vector2.ZERO
	last_a = a
	var walking := c != Vector2.ZERO
	var dir := Vector2.ZERO                                  # (his way: his suit's own for those keys once learnt)
	if walking:
		var pb := _base(bits, yaw) if mode == 1 and known(bits) else Vector2.ZERO
		dir = pb.normalized() if pb.length() > 0.05 else (fwd_of(yaw) * c.x + right_of(yaw) * c.y).normalized()
		mdir = dir
	var u := dir if walking else mdir                       # (what must not go back: his way, or the last one)
	var cap := CAP_WALK if walking else CAP
	var was := drawn if drawn.is_finite() and not jumped else a
	var still := dt <= 0.0 or a_step.length() / dt < STILL_SPEED
	var ok: bool = ok_ext and own_view and clock_ok and in_ok and clk_off < INF and not tripped \
			and now - view_t < STALE_MS and not jumped and not states.is_empty() and gate_open
	sum_frames += 1
	if mode == 1 and not states.is_empty() and in_ok:
		_stop_learn()
	if ok:
		var c_draw := now - clk_off - delay
		lat = clampf(_land(now) - c_draw, 0.0, LAT_MAX)
		var c_end := minf(c_draw, float(states[-1][0]))
		var fit := _fit(c_end - maxf(ANCHOR_MS, ANCHOR_GAPS * gap_med), c_end)   # (few views a second: over more of them)
		if not fit.is_empty():
			var ka := 1.0 - exp(-dt / ANCHOR_TAU) if anchor_ok and dt > 0.0 else 1.0
			v_anchor = v_anchor.lerp(fit[0], ka)
			c_anchor = lerpf(c_anchor, float(fit[1]), ka) if anchor_ok else float(fit[1])
			anchor_ok = true
		elif not anchor_ok:
			v_anchor = Vector2.ZERO
			c_anchor = c_end
		c_anchor = minf(c_anchor, c_end)
		var s_a := _sent_of(c_anchor)
		var s_d := now - lat
		var i := hist.size() - 1
		while i > 0 and float(hist[i][0]) > s_a:
			i -= 1
		var armed := true
		if mode == 1:
			for j in range(i, hist.size()):
				if not known(int(hist[j][1])):
					armed = false
					break
		if armed:
			var w := Vector2.ZERO
			var vel: Array
			if mode == 1:
				var h0: Array = hist[i]
				var t := maxf(s_a, float(h0[0]))
				vel = (h0[3] as Array).duplicate()
				if t > float(h0[0]):
					vel = _seg(vel, _base(int(h0[1]), float(h0[2])) * eta, (t - float(h0[0])) / 1000.0 * r, tau_down)[0]
				vel = _taken(vel)
				while i < hist.size() and t < now:
					var h: Array = hist[i]
					var t1 := minf(float(hist[i + 1][0]) if i + 1 < hist.size() else now, now)
					while t1 > t:
						var cut := s_d if s_d > t and s_d < t1 else t1
						var tgt: Vector2 = _base(int(h[1]), float(h[2])) * eta
						var sg := _seg(vel, tgt, (cut - t) / 1000.0 * r, tau_down)
						if t >= s_d:
							w += sg[1]
						vel = sg[0]
						t = cut
					i += 1
				v_end = (vel[0] as Vector2) + (vel[1] as Vector2)
			else:                                           # (views: on at the views' own speed)
				w = v_anchor * (lat / 1000.0)
				v_end = v_anchor
			if mode == 1:
				_learn(now, dt, air, yaw)
				if _stalled(c_end):
					eta = 0.0
			var stale := now - picture_t > STALE_STEPS * gap_med
			var way_was := way
			way = w.limit_length(cap)
			if stale:
				way = way_was                                   # (no new picture for a while: the lead as it was)
			# (a wall, a unit: his keys say go, the views have him still)
			var blocked := walking and mode == 1 and eta < ETA_WALL and known(bits) and not _halts(bits) and not stale
			if blocked:
				way = Vector2.ZERO                              # (none into it)
			var want := a + way
			var own := a_step if stale else v_end * dt * r
			var go := was + own
			var k := 1.0 - exp(-dt / (COLLAPSE_TAU if blocked else CORR_TAU)) if dt > 0.0 and not leap else 1.0
			var slide := (want - go) * k
			if not leap:
				slide = slide.limit_length((COLLAPSE_SPEED if blocked else CORR_SPEED) * dt)
			# (his keys held long enough that the lead should stand: more of it than wanted fades as the views come)
			var steady := walking and now - cmd_t >= lat + 3.0 * TAU_UP * 1000.0
			var uo := _lead_dir(was, a, a_step)
			_place(go + slide, a, was, a_step, [[u, minf(own.dot(u), a_step.dot(u))], [uo, minf(own.dot(uo), a_step.dot(uo))]],
					cap, steady, blocked, still, dt)
			var want_c := a + way.limit_length(CAP_WALK)       # (what a lead within the walking cap would draw: a cap
			err = (want_c - drawn).length()                  # that opens as he lets go is no error)
			_breaker(now, want_c, dir, walking)
			active = true
			sum_active += 1
			sum_err.append(err)
			was_active = true
			return
		else:
			if mode == 1:
				_learn(now, dt, air, yaw)
	# not predicting: back to the views' place, as fast as they catch up with his drawn one (never a step back)
	active = false
	v_end = Vector2.ZERO
	way = Vector2.ZERO
	err = 0.0
	err_t0 = -1.0
	big_hi = false
	settled = false
	if jumped or not own_view:
		off = Vector2.ZERO
		drawn = a
		was_active = false
		return
	var fo := off * (exp(-dt / FADE_TAU) if dt > 0.0 else 1.0)
	if fo.length() < 1e-5:
		fo = Vector2.ZERO
	var p := a + fo
	if still and drawn.is_finite():                          # (all stands still: no more than RESID_SPEED, any way)
		p = was + (p - was).limit_length(RESID_SPEED * dt)
	var uo := _lead_dir(was, a, a_step)
	_place(p, a, was, a_step, [[u, a_step.dot(u)], [uo, a_step.dot(uo)]], maxf(cap, off.length()), true, false, still, dt)
	if off.length() < 1e-5:
		off = Vector2.ZERO
		drawn = a
	was_active = off != Vector2.ZERO


# the way his lead points last frame (none if under 0.01)
static func _lead_dir(was: Vector2, a: Vector2, a_step: Vector2) -> Vector2:
	var o := was - (a - a_step)
	return o.normalized() if o.length() > 0.01 else Vector2.ZERO


# his drawn place p, a, the views' place now (a_step: theirs this frame), was, his drawn place last frame. Along each
# way u of us ([u, free]: his keys' way or the last one, and his lead's own) it never goes back further than free (his
# suit's own way this frame, or the views') goes back; fade (the lead is more than the sums want): the lead along u
# shrinks at most BETA of the views' way this frame; a wall (blocked): back to the views' place over COLLAPSE_TAU, never
# behind it; all standing still: RESID_SPEED. Never further than cap from the views', unless keeping that would go
# back more than the above along his keys' way (then it shrinks so)
func _place(p: Vector2, a: Vector2, was: Vector2, a_step: Vector2, us: Array, cap: float, fade: bool, blocked: bool,
		still: bool, dt: float) -> void:
	var need := -INF                                         # (the least lead along u0 this frame may keep)
	var u0: Vector2 = us[0][0]
	var backed := false
	if drawn.is_finite():
		for e in us:
			var u: Vector2 = e[0]
			if u == Vector2.ZERO:
				continue
			var au := a_step.dot(u)
			var o_prev := (was - (a - a_step)).dot(u)
			var lo := minf(minf(float(e[1]), au), 0.0)
			if fade and o_prev > 0.0 and au > 0.0:
				lo = maxf(lo, (1.0 - BETA) * au)
			var give := 0.0
			if blocked:
				give = maxf(o_prev, 0.0) * (1.0 - exp(-dt / COLLAPSE_TAU)) if dt > 0.0 else 0.0
				give = minf(maxf(give, CORR_SPEED * dt), COLLAPSE_SPEED * dt)
			elif still:
				give = RESID_SPEED * dt
			var lo0 := lo
			if give > 0.0:                                   # (never behind the views' place for it)
				lo = maxf(lo - give, minf(lo, au - o_prev))
			var d := (p - was).dot(u)
			if d < lo:
				p += u * (lo - d)
			if u == u0:
				need = o_prev - au + lo
			if dt > 0.0 and lo0 - (p - was).dot(u) > BACK_SPEED * dt and not blocked and not backed:
				backed = true
				step_backs += 1                             # (back more than his suit or the views went: a leftover)
	var o := p - a
	if o.length() > cap:
		var oc := o.limit_length(cap)
		if u0 != Vector2.ZERO and oc.dot(u0) < need - 1e-6:
			if need <= cap:                                  # (the cap taken from across his way first)
				var across := o - u0 * o.dot(u0)
				oc = u0 * need + across.limit_length(sqrt(maxf(cap * cap - need * need, 0.0)))
			else:
				oc = u0 * need                               # (over the cap: it shrinks no faster than above)
		o = oc
	off = o
	drawn = a + off


func _breaker(now: float, want: Vector2, dir: Vector2, walking: bool) -> void:
	if not breaker_on or tripped:
		return
	while not big_ev.is_empty() and now - float(big_ev[0]) > BRK_WIN:
		big_ev.pop_front()
	while not osc_ev.is_empty() and now - float(osc_ev[0]) > BRK_WIN:
		osc_ev.pop_front()
	if err < BRK_BIG_LOW:
		settled = true
	# (not while his drawn place first glides to where it should, nor a wall, nor his suit still: no error of ours)
	var counts := settled and eta >= ETA_HIGH and v_anchor.length() >= LEARN_MIN
	if err > BRK_BIG and not big_hi and counts:
		big_hi = true
		big_ev.append(now)
		sum_big += 1
	elif err < BRK_BIG_LOW:
		big_hi = false
	if walking and settled:
		var lon := (want - drawn).dot(dir)
		if absf(lon) > BRK_OSC:
			var side := 1 if lon > 0.0 else -1
			if osc_side != 0 and side != osc_side:
				osc_ev.append(now)
			osc_side = side
	if err > BRK_ERR and walking and counts:
		if err_t0 < 0.0:
			err_t0 = now
		elif now - err_t0 > BRK_ERR_MS:
			_trip("error (%.2f units for %.1f s)" % [err, (now - err_t0) / 1000.0])
	else:
		err_t0 = -1.0
	if big_ev.size() >= BRK_BIG_N:
		_trip("corrections (%d big ones in %d s)" % [big_ev.size(), roundi(BRK_WIN / 1000.0)])
	elif osc_ev.size() >= BRK_OSC_N:
		_trip("oscillation (%d turns in %d s)" % [osc_ev.size(), roundi(BRK_WIN / 1000.0)])


# one stretch of dt s of his suit towards a speed, as the game takes it (its fast and slow parts; td: its stop):
# [parts, way gone]
static func _seg(vp: Array, to: Vector2, dt: float, td: float) -> Array:
	var v1: Vector2 = vp[0]
	var v2: Vector2 = vp[1]
	var rising := to.length() >= (v1 + v2).length() - 0.01
	var t1 := TAU_FAST if rising else td
	var t2 := TAU_SLOW if rising else td
	var g1 := to * FAST_SHARE
	var g2 := to * (1.0 - FAST_SHARE)
	var e1 := exp(-dt / t1)
	var e2 := exp(-dt / t2)
	var w := g1 * dt + (v1 - g1) * t1 * (1.0 - e1) + g2 * dt + (v2 - g2) * t2 * (1.0 - e2)
	return [[g1 + (v1 - g1) * e1, g2 + (v2 - g2) * e2], w]


func _fit(c0: float, c1: float) -> Array:
	var n := 0
	var sc := 0.0
	var sp := Vector2.ZERO
	for e in states:
		if float(e[0]) >= c0 and float(e[0]) <= c1:
			n += 1
			sc += float(e[0])
			sp += e[1]
	if n < 3:
		return []
	var cm := sc / n
	var pm := sp / n
	var num := Vector2.ZERO
	var den := 0.0
	for e in states:
		if float(e[0]) >= c0 and float(e[0]) <= c1:
			var dc := float(e[0]) - cm
			num += ((e[1] as Vector2) - pm) * dc
			den += dc * dc
	if den <= 0.0:
		return []
	return [num / den * 1000.0, cm]


# his keys say go, the views up to the game's time c have him still (STALL_N pictures over STALL_MS, not a hair of
# a move): a wall, a unit in the way, once STALL_START of the game has gone by since his keys took effect (a suit
# from standing moves within it)
func _stalled(c: float) -> bool:
	if cmd == Vector2.ZERO or states.size() < STALL_N + 1 or not known(cmd_bits) or _halts(cmd_bits):
		return false
	var j := states.size() - 1
	while j > 0 and float(states[j][0]) > c:
		j -= 1
	if j < STALL_N:
		return false
	var p: Vector2 = states[j][1]
	var q := j - 1
	while q >= 0 and (states[q][1] as Vector2).distance_to(p) <= 0.001:
		q -= 1
	q += 1
	if j - q < STALL_N or float(states[j][0]) - float(states[q][0]) < STALL_MS:
		return false
	return float(states[j][0]) - _land(cmd_t) > STALL_START      # (_land: the game's time his keys took effect)


func _taken(vp: Array) -> Array:
	if not anchor_ok:
		return vp
	var vel: Vector2 = (vp[0] as Vector2) + (vp[1] as Vector2)
	var dev := v_anchor - vel
	var dz := DEV_FREE * maxf(vel.length(), 0.5)
	if dev.length() <= dz:
		return vp
	var d := dev * (1.0 - dz / dev.length())
	return [(vp[0] as Vector2) + d * FAST_SHARE, (vp[1] as Vector2) + d * (1.0 - FAST_SHARE)]


# his keys held long enough for the views to show what they make: a measure of that set's pace (in his suit's own
# frame, at the yaw he had then), and a much slower way than learnt (a wall, a slope: eta)
func _learn(now: float, dt: float, air: bool, yaw: float) -> void:
	if cmd == Vector2.ZERO or air or dt <= 0.0 or not anchor_ok or not gate_open \
			or now - picture_t > STALE_STEPS * gap_med:              # (no new picture: nothing new to learn)
		return
	var steady := now - cmd_t >= lat + 3.0 * TAU_UP * 1000.0
	var seen := v_anchor.length()
	if known(cmd_bits):
		var base := pace(cmd_bits).length()
		if base < 0.05:
			return
		var r := seen / base
		if not steady:
			if eta < 1.0 and r >= ETA_HIGH:
				eta = lerpf(eta, 1.0, 1.0 - exp(-dt * 2.5 * ETA_RATE))
			return
		var want := r if r <= ETA_LOW else (1.0 if r >= ETA_HIGH else lerpf(ETA_LOW, 1.0, (r - ETA_LOW) / (ETA_HIGH - ETA_LOW)))
		eta = lerpf(eta, want, 1.0 - exp(-dt * (ETA_RATE if want < eta else 2.5 * ETA_RATE)))
		if r < ETA_LOW:
			return                                          # (against something: no measure)
	if not steady or now - learn_t < LEARN_EVERY:
		return
	var stop_set := cmd_bits & B_STOP != 0 and cmd_bits & B_FWD == 0 and cmd.y == 0.0
	if seen < LEARN_MIN and not (stop_set and not known(cmd_bits)):
		return
	learn_t = now
	if seen < LEARN_MIN:                                     # (his Stop leaves him standing: learnt as a stop)
		var ms: Array = learned.get(combo(cmd_bits), [])
		ms.append(Vector2.ZERO)
		while ms.size() > LEARN_KEEP:
			ms.pop_front()
		learned[combo(cmd_bits)] = ms
		return
	# (the yaw he had when the game did what the views show: his keys' history at that time)
	var s_a := _sent_of(c_anchor)
	var y := yaw
	for h in hist:
		if float(h[0]) <= s_a:
			y = float(h[2])
	var rv := v_anchor / maxf(rate, RATE_MIN)              # (per second of the game's clock)
	var m: Array = learned.get(combo(cmd_bits), [])
	m.append(Vector2(rv.dot(fwd_of(y)), rv.dot(right_of(y))))
	while m.size() > LEARN_KEEP:
		m.pop_front()
	learned[combo(cmd_bits)] = m


# he let go after a steady walk (rel_t): once the views reach REL_SPAN of the game past the moment it took effect, the
# way his suit went on from there over its pace then is its stop's time (s of the game: tau_down, the median of the
# last REL_KEEP). Not if his suit had not come to rest by then, went slower than LEARN_MIN, or the views jumped
func _stop_learn() -> void:
	if rel_t < 0.0:
		return
	var c_r := _land(rel_t)
	if float(states[-1][0]) < c_r + REL_SPAN:
		return
	rel_t = -1.0
	if float(states[0][0]) > c_r - REL_PRE:
		return
	var fit := _fit(c_r - REL_PRE, c_r)
	if fit.is_empty():
		return
	var v: Vector2 = fit[0]
	if v.length() < 2.0 * LEARN_MIN:
		return
	var p_r := _state_at(c_r)
	var p_f := _state_at(c_r + REL_SPAN)
	if p_f.distance_to(_state_at(c_r + REL_SPAN - 200.0)) > 0.02 or p_f.distance_to(p_r) > 4.0:
		return
	taus.append(clampf((p_f - p_r).dot(v.normalized()) / v.length(), TAU_DOWN_MIN, TAU_DOWN_MAX))
	while taus.size() > REL_KEEP:
		taus.pop_front()
	var ts := taus.duplicate()
	ts.sort()
	tau_down = float(ts[ts.size() / 2])


# his place in the views at the game's time c (between the two pictures around it)
func _state_at(c: float) -> Vector2:
	if c <= float(states[0][0]):
		return states[0][1]
	for j in range(states.size() - 1, 0, -1):
		if float(states[j - 1][0]) <= c:
			var c0 := float(states[j - 1][0])
			var f := clampf((c - c0) / maxf(float(states[j][0]) - c0, 0.001), 0.0, 1.0)
			return (states[j - 1][1] as Vector2).lerp(states[j][1], f)
	return states[-1][1]


# the status line every 10 s (coop_predict.gd writes it), and its counts started again
func summary() -> String:
	var e := sum_err.duplicate()
	e.sort()
	var p95 := float(e[int(0.95 * (e.size() - 1))]) if not e.is_empty() else 0.0
	var s := "predict: %s, active %d%% of %d frames, error p95 %.3f, big %d, lat %d ms, rate %.3f, sets learnt %d, stop %.2f s, step backs %d" % [
			("OFF: " + trip_reason) if tripped else ("on" if mode == 1 else "views"),
			roundi(100.0 * sum_active / maxf(sum_frames, 1)), sum_frames, p95, sum_big, roundi(lat), rate,
			learned.keys().filter(func(k): return (learned[k] as Array).size() >= LEARN_N).size(), tau_down, step_backs]
	sum_frames = 0
	sum_active = 0
	sum_err.clear()
	sum_big = 0
	return s


# a trace (each call as trace kept it) run again into a fresh core: the most its offsets came out apart (units)
static func replay(events: Array, m: int, brk: bool) -> float:
	var c = load("res://scripts/coop_predict_core.gd").new()
	c.mode = m
	c.breaker_on = brk
	var most := 0.0
	for e in events:
		match str(e["e"]):
			"r":
				c.reset_mission()
			"s":
				c.sent_move(int(e["s"]), float(e["t"]))
			"p":
				c.view_plain(float(e["t"]))
			"v":
				c.view(float(e["t"]), float(e["c"]), Vector2(float(e["x"]), float(e["z"])), int(e["f"]), int(e["a"]),
						int(e["w"]), float(e["u"]), float(e["st"]))
			"f":
				var o: Vector2 = c.frame(float(e["t"]), Vector2(float(e["x"]), float(e["z"])), int(e["b"]), float(e["y"]),
						float(e["k"]) if e.has("k") else INF, float(e["d"]), bool(e["o"]))
				if e.has("out"):
					most = maxf(most, o.distance_to(Vector2(float(e["out"][0]), float(e["out"][1]))))
	return most

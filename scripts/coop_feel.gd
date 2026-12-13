extends RefCounted
# The co-op guest's own view between two views of the host (his window only; made by viewer.gd _coop_feel).
# Measured on the hidden co-op rig (01/12/2026, 245 pictures a second, views 90 a second on one PC, 40 online with
# 25-35 ms each way): his view turned 12 ms (on one PC) / 77 ms (online) after his mouse and got there 29 / 106 ms
# after it (it waited for the view with his turn in it, then eased); the picture stood still on 8-14 % of his frames
# while he moved, and from one picture to the next the scenery went 20 to 50 % faster or slower (each view eased from
# when it came, over the mean gap: views come unevenly, and with the game's pictures caught at another rhythm).
# With a host that stamps his views (live/coop_guest.py stamp):
#  - his mouse turns his view at once: each 'M' he sends is numbered and carries his moves' totals so far; his view is
#    the last view's turned by his moves not yet in it, as the host's bridge turns his suit by them (the same counts,
#    the same limits; online a lost 'M' is taken with the next by its totals, as nothing of his turn is lost). A turn
#    that is not his own (his gamepad) is eased away over CORR_TAU. TN_COOP_LOOK=0: off.
#  - each picture of the game is placed at the game's own time (viewer.gd's TN_SMOOTH=2 way, the game's clock in the
#    stamp), as late as all the views of the last 1.5 s needed to come before they were due (+ DELAY_MARGIN), so the
#    view goes at the game's pace; that delay changes the pace by at most 4 % (more) / 2 % (less) while it moves (a
#    delay grown in one go slowed the view to a fifth, then it rushed). A picture that comes late anyway: the view goes
#    on along its way for at most LEAD_STEPS of the game's steps (viewer.gd _cam_a). At 60 pictures a second that is
#    about 50 ms on one PC (his window takes the last view of each picture: a game step and a picture's wait), 60 to
#    80 ms online with 25-35 ms each way (95 % of them only: 5 ms less, the view less even). TN_COOP_CLOCK=0: off.
# What the host sends stays the truth: only when it is drawn changes.
# While he walks (his move keys held, 12/12/2026: "rubber-banding" online), a late picture is gone on past for at most
# LEAD_WALK_STEPS / LEAD_WALK_MAX instead: his place comes only from the host's views (it is not predicted here), and
# a view carried on 45 ms then pulled back to the real picture was felt as his suit snapping back, more so as the host's
# game slowed and its steps grew. Unproven online (not replayed in a real session). TN_COOP_WALK_LEAD=0: as before.
# While coop_predict.gd moves his view ahead by his keys (TN_COOP_PREDICT, predict_walk), none at all while he walks:
# its lead is worked out from the views' place at their own time, and this one on top was 20 ms of way too much.

const LOOK_MAX := 200              # counts of one 'M' the bridge takes at most (coop_guest.py LOOK_MAX)
const PITCH_LIM := 0.9             # his pitch's limit (coop_guest.py PITCH_LIM)
const JUMP := 0.35                 # rad: a view's turn beyond what his moves explain by more than this is taken at once
const CORR_TAU := 0.05             # s: a turn not his own, eased away
const PEND_MAX := 600
const DELAY_WINDOW := 1500         # ms of views the delay is worked out from
const DELAY_PCT := 1.0             # ... in time this share of them
const DELAY_MARGIN := 3.0          # ms
const DELAY_MIN := 6.0
const DELAY_MAX := 120.0
const DELAY_UP := 0.04             # ms of delay a ms of play while it grows (the view 4 % slower)...
const DELAY_DOWN := 0.02           # ... while it shrinks (2 % faster)
const LEAD_STEPS := 1.5            # a late picture: on along the way for at most this many of the game's steps
const LEAD_MAX := 45.0             # ms
const LEAD_WALK_STEPS := 1.0       # ... while he walks
const LEAD_WALK_MAX := 20.0        # ms
const MOVE_KEYS := [0x11, 0x1F, 0x1E, 0x20]   # the game's Forward, Back, Sidesteps (his keys as sent: viewer key_map)

var v: Node                        # the viewer
var look_on := OS.get_environment("TN_COOP_LOOK") != "0"
var clock_on := OS.get_environment("TN_COOP_CLOCK") != "0"
var walk_lead_on := OS.get_environment("TN_COOP_WALK_LEAD") != "0"
var predict_walk := false          # coop_predict.gd is moving his view now (never set without TN_COOP_PREDICT)
var seq := 0                       # his last numbered move
var tot := Vector2i.ZERO           # his moves' totals since his window came (int32, as in each 'M')
var pend: Array = []               # [number, dx, dy] sent and not yet in a view
var acked := false                 # the host's views tell which of his moves they hold
var own := false                   # ... and the view is his suit's own: turned here
var base := Vector2.ZERO           # the last view's (yaw, pitch), as the viewer has them
var k := Vector2(12.0 / 65536.0 * TAU, 0.003)   # radians a count (across, up / down), from the stamp
var corr := Vector2.ZERO           # a turn not his own, eased away
var corr_t := 0
var last_clock := -1
var last_state_t := -1             # (msec) when the last new picture came
var need: Array = []               # [ms, delay that view needed]
var steps: Array = []              # [ms, the game's step to that picture (ms)]
var delay := 30.0
var lead := 0.0                    # ms a late picture is gone on past
var step_med := 0.0                # ms: the game's usual step between two pictures (the last DELAY_WINDOW)
var clock_set := false             # the viewer's easing put on the game's clock here
var stamped := false               # a stamp came (the host is a newer one)
var hello_t := -100000             # (msec) an empty numbered move last sent to it
# TEST ONLY (13/12/2026): TN_EASE_SKEW=<percent> takes the stamps' game clock as running that much slower than it does
# (a host's game short of time, as measured 0.6 to 1.3 % on the hidden rig), to replay the easing's hold-and-snap at will
var skew := float(OS.get_environment("TN_EASE_SKEW")) / 100.0 if OS.get_environment("TN_EASE_SKEW") != "" else 0.0
var skew_c0 := -1


# the stamp at the end of a view (coop_guest.py stamp), or {}
static func stamp_of(pk: PackedByteArray) -> Dictionary:
	var n := pk.size()
	if n < 52 or pk.slice(n - 20, n - 16).get_string_from_ascii() != "GSTP":
		return {}
	return {"clock": pk.decode_u32(n - 16), "ack": pk.decode_u16(n - 12), "flags": int(pk[n - 10]),
			"k": Vector2(pk.decode_float(n - 8), pk.decode_float(n - 4))}


# his 'M' (5 bytes) numbered, with his totals: 'M' dx dy (i16) number (u16) totals (2 i32), then flags (bit 0: his look
# takes the pitch a count from the views' stamp, look_down.gd too: the bridge then turns it as the host's own look,
# coop_guest.py LOOK_PITCH_HOST); older bridges read 5 or 15 bytes
func look_sent(b: PackedByteArray, dx: int, dy: int) -> PackedByteArray:
	seq = (seq + 1) & 0xFFFF
	tot = Vector2i(_wrap32(tot.x + dx), _wrap32(tot.y + dy))
	b.resize(16)
	b.encode_u16(5, seq)
	b.encode_s32(7, tot.x)
	b.encode_s32(11, tot.y)
	b[15] = 1
	if stamped:
		pend.append([seq, dx, dy])
		if pend.size() > PEND_MAX:
			pend.pop_front()
	return b


static func _wrap32(x: int) -> int:
	return ((x + 0x80000000) & 0xFFFFFFFF) - 0x80000000


func predicted() -> Vector2:
	var y := base.x
	var p := base.y
	for e in pend:
		y -= clampi(int(e[1]), -LOOK_MAX, LOOK_MAX) * k.x       # (the game's heading up: the viewer's yaw down)
		p = clampf(p - clampi(int(e[2]), -LOOK_MAX, LOOK_MAX) * k.y, -PITCH_LIM, PITCH_LIM)
	return Vector2(y, p)


# a view came (before the viewer takes it): its stamp's clock for the easing, its moves for his look
func view_in(pk: PackedByteArray) -> void:
	var st := stamp_of(pk)
	if st.is_empty():
		if own:
			own = false
			pend.clear()
		acked = false
		if clock_set:                  # (views without a stamp now: the easing as before)
			clock_set = false
			v.smooth_clock = OS.get_environment("TN_SMOOTH") == "2"
			v.state_due = 0.0
			last_clock = -1
			last_state_t = -1
			need.clear()
			steps.clear()
			lead = 0.0
		return
	stamped = true
	if clock_on and int(st["flags"]) & 4:
		var c := int(st["clock"])
		if skew != 0.0:                                # (TEST ONLY: TN_EASE_SKEW)
			if skew_c0 < 0:
				skew_c0 = c
			c = skew_c0 + int(floor(float(c - skew_c0) * (1.0 - skew)))
		_clock(c)
	if look_on and not int(st["flags"]) & 2 and Time.get_ticks_msec() - hello_t > 500:
		hello_t = Time.get_ticks_msec()               # (a stamping host that has none of his moves yet: an empty one,
		v._play_send(look_sent(PackedByteArray([0x4D, 0, 0, 0, 0]), 0, 0))   # his look his own from his first move)
	var h := pk.decode_float(12)
	var nb := Vector2(atan2(-cos(h), -sin(h)), pk.decode_float(16))
	var was := predicted() + corr if own else Vector2(v.yaw, v.pitch)
	acked = int(st["flags"]) & 2 != 0
	var a := int(st["ack"])
	while acked and not pend.is_empty() and ((a - int(pend[0][0])) & 0xFFFF) < 0x8000:
		pend.pop_front()                               # (in this view; the others are on their way to the host)
	base = nb
	k = st["k"]
	var now_own := look_on and acked and int(st["flags"]) & 1 != 0
	if now_own:
		var j := predicted() - was
		j.x = wrapf(j.x, -PI, PI)
		corr = Vector2.ZERO if absf(j.x) > JUMP or absf(j.y) > JUMP else -j   # (drawn on from where it was)
		if not own:
			corr_t = Time.get_ticks_usec()
	own = now_own


# the game's time of the view's picture (viewer.gd _state_clock), as late as the views need
func _clock(clock: int) -> void:
	var now: int = v._ticks()
	if clock == last_clock:
		return
	var step := clock - last_clock
	# (the game stood still since the last picture, then went on: viewer.gd starts its clock afresh, and that gap
	# is no view's need: 120 ms of delay for 1.5 s after it, with a clk_off already stale)
	var paused: bool = v.clock_pause_on and last_clock >= 0 and last_state_t >= 0 and step > 0 \
			and float(now - last_state_t - step) > float(v.clock_pause_ms)
	if paused:
		need.clear()
		steps.clear()
	elif last_clock >= 0 and step > 0 and step < 250 and v.clk_off < INF:
		# due at its clock + clk_off + delay: the view before this one needed this one here by then
		need.append([now, float(now) - float(clock) - float(v.clk_off) + float(step)])
		steps.append([now, float(step)])
	var played := clampf(float(now - last_state_t), 0.0, 200.0) if last_state_t >= 0 else 0.0
	last_state_t = now
	last_clock = clock
	while not need.is_empty() and now - int(need[0][0]) > DELAY_WINDOW:
		need.pop_front()
	while not steps.is_empty() and now - int(steps[0][0]) > DELAY_WINDOW:
		steps.pop_front()
	var want := DELAY_MIN
	if not need.is_empty():
		var n := need.map(func(e): return float(e[1]))
		n.sort()
		want = maxf(want, float(n[mini(n.size() - 1, int(DELAY_PCT * n.size()))]) + DELAY_MARGIN)
	want = minf(want, DELAY_MAX)
	delay = minf(want, delay + DELAY_UP * played) if want > delay else maxf(want, delay - DELAY_DOWN * played)
	v.clock_delay = delay
	if not steps.is_empty():
		var s := steps.map(func(e): return float(e[1]))
		s.sort()
		step_med = float(s[s.size() / 2])
		lead = minf(LEAD_STEPS * step_med, LEAD_MAX)
	v.gt_c = 0                        # (a stamp: _state_clock takes the clock)
	v.gt_clock = clock
	v.smooth_clock = true
	clock_set = true


# how far an easing of span ms may go past its end (1: none) while the next picture is late (the game's clock only).
# A view that came after its time is eased over a moment (a span of a ms or so: viewer.gd _cam_target): that is no
# way of the game's to go on along, and gone on 1 + lead / 1 ms times it (46), each late view threw the camera further,
# the other way each time, to 1e38 units and then NaN (online over a slow link, views later than DELAY_MAX: the guest's
# window then logged thousands of warnings a second and stalled, hidden co-op tests of 02/12/2026): none past it. And
# never more than its own way once more: past that, a run of late pictures made each miss bigger than the one before
func amax(span: float) -> float:
	if not clock_set or span < 0.5 * step_med:
		return 1.0
	var l := lead
	if predict_walk and walking():
		l = 0.0
	elif walk_lead_on and walking():
		l = minf(l, minf(LEAD_WALK_STEPS * step_med, LEAD_WALK_MAX))
	return 1.0 + minf(l / maxf(span, 1.0), 1.0)


# his move keys held (as his window sent them to the host)
func walking() -> bool:
	for sc in MOVE_KEYS:
		if v.play_held.has(sc):
			return true
	return false


# his look drawn: the last view's turned by his moves since, a turn not his eased away (after each _live_smooth)
func apply() -> void:
	if not own:
		return
	var t := Time.get_ticks_usec()
	var dt := (t - corr_t) / 1e6
	corr_t = t
	if dt > 0.0 and dt < 1.0:
		corr *= exp(-dt / CORR_TAU)
	var p := predicted() + corr
	v.yaw = p.x
	v.pitch = p.y
	if not v.photo_on:
		v.camera.rotation = Vector3(v.pitch + v.look_off.y + (v.look_dn.extra if v.look_dn != null else 0.0),
				v.yaw + v.look_off.x, 0)

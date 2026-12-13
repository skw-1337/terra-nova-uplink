extends RefCounted
# The co-op guest's own suit drawn where his keys are taking it (his window only; made by viewer.gd _coop_predict).
# His keys go to the host's game, which moves his suit at its next update; the host's views of it come back and his
# window draws each one a little after it came (coop_feel.gd: the game's own pace). So his view moved a while after
# his key. Here his window moves his view (and his suit's legs) at once, as his suit is going to move: from where the
# views have him, on with his keys since then, at his suit's own pace (how it gets up to speed and slows down: the
# game's, measured on the guest's suit; its pace learnt from his views: a heavier suit, a slope).
# The host's views stay the truth: his view slides to where they put him (and his keys since) over CORR_TAU, so a
# wall, a push or a shot that threw him is taken in without a jump. Only his own suit: the other suits, the host's
# window and solo are as before.
#  - when his inputs take effect: each of his numbered mouse moves comes back in a view's stamp (coop_feel.gd), the
#    game's clock of that view against when it left gives the game's time of an input sent now; with the window's
#    own delay (coop_feel.gd, viewer.gd _state_clock) that is how far behind his drawn place is (lat).
#  - his suit in the air (jets, a Bound, a fall): his keys do nothing to it (the game's), its way goes on as it was.
#  - a way that the views show slower than his keys say (a wall, a slope): taken in at once (eta).
#  - not his own view (no suit: the host's view, his drone's), the photo mode, the game's own screens and fades, no
#    view for a while, no stamp (an older host): his view where the views put it, as before.
# Measured on the hidden co-op rig (02/12/2026: online through the fake Steam, mission 30, his window at 60 pictures a
# second, on and off by turns in the same games, W S A D from standing): his key to the first picture where his view
# had moved 130-136 ms (95 %: 150-186) with a 30 ms round trip and 184 ms (209) with 80 ms and jitter, 27 ms (36-48)
# with this, as the host's own key to his own view (21-27 ms); 2 cm of way 211-216 / 265 ms -> 94-112 ms. Walking,
# its step from one picture to the next changed by up to 14-31 mm (pictures over 25 % off their step: 1.4-3.5 %), with
# this 1-4 mm (0.3-0.6 %), the views' late ones no longer felt.
# TN_COOP_PREDICT=0: off, 1: on (the default).

const CoopFeel = preload("res://scripts/coop_feel.gd")
const TNData = preload("res://scripts/tn_data.gd")

const DEFAULT_ON := true
const KW := 0x11                     # the bridge's keys (coop_guest.py KEYS): forward, back, a step left / right
const KS := 0x1F
const KA := 0x1E
const KD := 0x20
const HIST_MS := 900.0               # his inputs kept (ms)
const STATES_MS := 1200.0            # his suit's places from the views kept (game clock, ms)
const ANCHOR_MS := 200.0             # his speed in the views: a line through his places over this much of the game's time
const ANCHOR_TAU := 0.05             # s: ... smoothed so
const STALL_N := 3                   # this many pictures with him still while his keys say go: stopped (a wall)...
const STALL_MS := 90.0               # ... over this much of the game's time (the game leaves him an update now and then)
const LAT_MAX := 450.0               # ms: never ahead by more (a link that slow: the rest as before)
const OFF_MAX := 0.6                 # units: never further than this from where the views put him
const CORR_TAU := 0.15               # s: where the views put him (and his keys since), reached so...
const CORR_SPEED := 1.0              # ... never faster than this (units/s) on top of his own way
const FADE_TAU := 0.06               # s: off, his view goes back to the views' this fast
const STALE_MS := 300.0              # ms without a view: no further ahead
const LEAP_SPEED := 15.0             # units/s: the views' place faster than this: his view taken there with it
const IN_MS := 4000.0                # ms of his moves' acks the input time is worked out from
const IN_MIN := 3                    # ... at least this many
const IN_STEP := 0.5                 # an input acts this many of the game's steps after the update that took it
const IN_GAP := 0.5                  # ... and the view that says so came this many of the views' gaps after it
const AIR_FROM := 0.35               # his suit this high over the ground: in the air (viewer.gd AIR_FROM)
const AIR_SPAN := 0.4
# his suit on flat ground with W / S / A, D held (units a second), and how it gets there: the game's, measured on the
# guest's suit (hidden rig, 02/12/2026): a share of its pace at once (FAST_SHARE over TAU_FAST), the rest slowly
# (TAU_SLOW); let go, it slows down as one (TAU_DOWN: the game's 0.22 to 0.29 s by key and ground, the short side
# taken: stopped a little short, his view goes on as the suit's own last slow steps do, where too long it went past
# and back). Its pace then learnt from his views (SPEED_LEARN)
const SPEED := {"f": 1.3, "b": 1.3, "s": 1.3}
const FAST_SHARE := 0.3
const TAU_FAST := 0.1
const TAU_SLOW := 0.3
const TAU_DOWN := 0.21
const TAU_UP := 0.3                  # (about how long his suit takes to be well on its way: _learn, _stalled)
const SPEED_LEARN := 0.06            # of the pace seen taken in at each steady 100 ms
const ETA_RATE := 8.0                # 1/s: a much slower way than his keys say (a wall, a slope) taken in this fast...
const ETA_LOW := 0.6                 # ... under this share of what they say; over ETA_HIGH, as they say
const ETA_HIGH := 0.85
const DEV_FREE := 0.3                # his speed in the views this far from his keys' (of it): their unevenness

var v: Node                          # the viewer
var on := _switch()
var active := false                  # moving his view now
var hist: Array = []                 # [ms, forward, right, yaw, his keys' speed then (fast, slow parts)] each frame
var states: Array = []               # [game clock ms, Vector2 place (x z)] of each new picture in his views
var sent: Dictionary = {}            # number of his 'M' -> when it left (ms)
var sent_last := -100000.0           # ... the last one
var seq_seen := -1
var ack_seen := -1
var ins: Array = []                  # [ms, the game's clock less ours for an input of his]
var in_off := 0.0
var in_ok := false
var own_view := false                # the last view is his suit's own (stamp flag 1)
var suit := -1                       # the entity the views are seen from
var clock_ok := false
var view_t := -100000.0              # (ms) the last view came
var up := 0.0                        # his suit over the ground in the last view (units)
var gap_med := 25.0                  # ms of the game between two pictures in his views
var gaps: Array = []
var speed := SPEED.duplicate()
var eta := 1.0                       # his way against what his keys say (1: as they say; a wall: 0)
var cmd := Vector2.ZERO              # his keys now: forward, right
var cmd_t := -100000.0               # ... the same since then
var dir_last := Vector2.ZERO         # the way his last keys pressed said
var zero_t := -100000.0              # (when he last let go of them all)
var learn_t := 0.0
var frame := -1
var last_t := -1.0
var last_a := Vector3.INF
var drawn := Vector3.INF             # his view's place drawn last frame (the views' place + off)
var off := Vector3.ZERO              # what his view and suit are moved by now
var lat := 0.0                       # ms: his inputs to his drawn place
var v_anchor := Vector2.ZERO         # his speed in the views (units/s, x z)
var c_anchor := 0.0                  # ... the game's time it is his speed at
var anchor_ok := false
var v_end := Vector2.ZERO            # ... and as his keys make it now
var v_free := Vector2.ZERO           # (his keys alone at the views' time)
var v_keys := [Vector2.ZERO, Vector2.ZERO]   # his keys alone now, fast and slow parts (kept frame by frame)
var way := Vector2.ZERO              # (x z) where his keys put him, ahead of the views' place
var corr := 0.0                      # units: the last frame's slide towards it
var refresh_t := -100000.0


static func _switch() -> bool:
	var e := OS.get_environment("TN_COOP_PREDICT")
	return DEFAULT_ON if e == "" else e != "0"


# a view came (viewer.gd _live_update, after coop_feel.gd view_in): its picture's clock, his place in it, the last of
# his moves it holds
func view_in(pk: PackedByteArray) -> void:
	var now := _now()
	var st := CoopFeel.stamp_of(pk)
	if st.is_empty():
		own_view = false
		clock_ok = false
		return
	view_t = now
	var flags := int(st["flags"])
	own_view = flags & 1 != 0
	clock_ok = flags & 4 != 0
	var clock := float(st["clock"])
	var p := Vector2(pk.decode_float(0), pk.decode_float(4))
	var who := pk.decode_s32(28) if pk.size() >= 32 else -1
	if who != suit:                                         # (another suit of his: F6, after a death)
		suit = who
		states.clear()
		gaps.clear()
		anchor_ok = false
		off = Vector3.ZERO
		drawn = Vector3.INF
	if clock_ok and (states.is_empty() or clock != float(states[-1][0])):
		if not states.is_empty() and (clock < float(states[-1][0]) or p.distance_to(states[-1][1]) > 4.0):
			states.clear()                                  # (a new mission, a reload, a jump)
			gaps.clear()
		if not states.is_empty():
			gaps.append(clock - float(states[-1][0]))
			if gaps.size() > 40:
				gaps.pop_front()
			var g := gaps.duplicate()
			g.sort()
			gap_med = clampf(float(g[g.size() / 2]), 4.0, 100.0)
		up = _up_of(pk)
		states.append([clock, p])
		while states.size() > 2 and clock - float(states[0][0]) > STATES_MS:
			states.pop_front()
	if flags & 2 and int(st["ack"]) != ack_seen:
		ack_seen = int(st["ack"])
		if sent.has(ack_seen):
			# the bridge took that move in the game's update the view is from (or in one of the updates before it
			# whose view it did not send); his keys of that moment act from a later update of the game
			var fl = v.get("coop_feel")
			var step: float = float(fl.step_med) if fl != null and float(fl.step_med) > 0.0 else 16.0
			ins.append([now, clock + IN_STEP * step - IN_GAP * gap_med - float(sent[ack_seen])])
			while ins.size() > 1 and now - float(ins[0][0]) > IN_MS:
				ins.pop_front()
			if ins.size() >= IN_MIN:
				var o := ins.map(func(e): return float(e[1]))
				o.sort()
				in_off = float(o[o.size() / 2])
				in_ok = true


# his suit's height over the ground in the view (the view's own entity)
func _up_of(pk: PackedByteArray) -> float:
	if not v.current.has("map") or pk.size() < 32:
		return 0.0
	var me := pk.decode_s32(28)
	var n := clampi(pk.decode_s32(24), 0, (pk.size() - 32) / 32)
	for k in n:
		var o := 32 + 32 * k
		if pk.decode_s32(o) == me:
			return pk.decode_float(o + 24) - TNData.height_at(v.current["map"], pk.decode_float(o + 16), pk.decode_float(o + 20))
	return 0.0


func _now() -> float:                                       # (the frame's own time, as the views' easing: viewer.gd ease_frame)
	var e := float(v.ease_frame)
	return e if e > 0.0 else v._ticks_usec() / 1000.0


# his keys (as sent to the bridge) and his gamepad's left stick: forward, a step right (coop_guest.py step)
func _cmd() -> Vector2:
	var held: Dictionary = v.play_held
	var f := (1.0 if held.has(KW) else 0.0) - (1.0 if held.has(KS) else 0.0)
	var s := (1.0 if held.has(KD) else 0.0) - (1.0 if held.has(KA) else 0.0)
	var pm = v.get("pad_map")
	if pm != null and is_instance_valid(pm) and pm.has_method("sticks") and 0 in Input.get_connected_joypads():
		var st: Array = pm.sticks()
		s += float(st[0]) / 127.0
		f += float(st[1]) / 127.0
	return Vector2(clampf(f, -1.0, 1.0), clampf(s, -1.0, 1.0))


# his speed as his keys alone would make it (x z; the viewer's yaw: forward -sin, -cos, right cos, -sin)
func _base(f: float, s: float, yaw: float) -> Vector2:
	var b := Vector2(f * (float(speed["f"]) if f > 0.0 else float(speed["b"])), s * float(speed["s"]))
	return Vector2(-sin(yaw), -cos(yaw)) * b.x + Vector2(cos(yaw), -sin(yaw)) * b.y


# one stretch of dt s of his suit towards a speed, as the game takes it (its fast and slow parts, each a lag): [its
# parts at the end, way gone]
static func _seg(vp: Array, to: Vector2, dt: float) -> Array:
	var v1: Vector2 = vp[0]
	var v2: Vector2 = vp[1]
	var up := to.length() >= (v1 + v2).length() - 0.01
	var t1 := TAU_FAST if up else TAU_DOWN
	var t2 := TAU_SLOW if up else TAU_DOWN
	var g1 := to * FAST_SHARE
	var g2 := to * (1.0 - FAST_SHARE)
	var e1 := exp(-dt / t1)
	var e2 := exp(-dt / t2)
	var way := g1 * dt + (v1 - g1) * t1 * (1.0 - e1) + g2 * dt + (v2 - g2) * t2 * (1.0 - e2)
	return [[g1 + (v1 - g1) * e1, g2 + (v2 - g2) * e2], way]


# each frame, once his view is placed by the views (viewer.gd _live_smooth, after coop_feel.gd apply): his view moved
# to where his inputs take it; called again in the same frame (the views' place set again): moved again by the same
func apply() -> void:
	var cam: Camera3D = v.camera
	var f := Engine.get_process_frames()
	if f != frame:
		frame = f
		_update(cam.position)
	if off != Vector3.ZERO and not v.photo_on:
		cam.position += off
		v.cam_extra += off                                  # (not the game's view: the easing starts without it)


func _update(a: Vector3) -> void:
	var now := _now()
	var dt := clampf((now - last_t) / 1000.0, 0.0, 0.1) if last_t >= 0.0 else 0.0
	last_t = now
	var fl = v.get("coop_feel")
	if fl != null:
		_seen_sent(int(fl.seq), now)                        # his numbered moves as they left this frame
	var c := _cmd()
	if (c * 5.0).round() != (cmd * 5.0).round():           # (a stick: by fifths)
		cmd_t = now
		if c != Vector2.ZERO:
			# his keys as they say again, unless he goes on the way a wall stopped (let go and pressed again at once)
			if dir_last == Vector2.ZERO or c.normalized().dot(dir_last) < 0.7 or (cmd == Vector2.ZERO and now - zero_t > 300.0):
				eta = 1.0
			dir_last = c.normalized()
		else:
			zero_t = now
	cmd = c
	# his keys alone, frame by frame (his suit as they would take it, the views left out): their speed with each frame
	var air := up > AIR_FROM
	if not hist.is_empty() and dt > 0.0 and not air:
		var hp: Array = hist[-1]
		v_keys = _seg(v_keys, _base(float(hp[1]), float(hp[2]), float(hp[3])) * eta, dt)[0]
	hist.append([now, c.x, c.y, float(v.yaw), v_keys.duplicate()])
	while hist.size() > 2 and now - float(hist[1][0]) > HIST_MS:
		hist.pop_front()
	var jumped: bool = not a.is_finite() or (last_a.is_finite() and a.distance_to(last_a) > 4.0)
	# the views' place moving faster than a suit goes (the viewer easing his view to another suit, a jump): his view
	# with it, not slid after it
	var leap: bool = last_a.is_finite() and dt > 0.0 and Vector2(a.x - last_a.x, a.z - last_a.z).length() / dt > LEAP_SPEED
	last_a = a
	var fade = v.get("game_fade")
	var ok: bool = on and own_view and clock_ok and in_ok and fl != null and v.smooth_clock and float(v.clk_off) < INF \
			and not v.photo_on and not v.menu_mode and not v.current.is_empty() and now - view_t < STALE_MS \
			and (fade == null or float(fade) >= 0.7) and not jumped and not states.is_empty()
	if on and fl != null and own_view and clock_ok:
		_refresh(now, fl)
	active = ok
	if not ok:
		v_end = Vector2.ZERO
		way = Vector2.ZERO
		corr = 0.0
		anchor_ok = false
		if jumped or not on:
			off = Vector3.ZERO
		elif dt > 0.0:
			off *= exp(-dt / FADE_TAU)
			if off.length() < 0.001:
				off = Vector3.ZERO
		drawn = a + off
		return
	var delay := float(v.clock_delay)
	lat = clampf(float(v.clk_off) + delay + in_off, 0.0, LAT_MAX)
	var c_draw := now - float(v.clk_off) - delay            # the game's time of the place drawn now
	var c_end := minf(c_draw, float(states[-1][0]))
	var fit := _fit(c_end - ANCHOR_MS, c_end)
	if not fit.is_empty():
		var ka := 1.0 - exp(-dt / ANCHOR_TAU) if anchor_ok and dt > 0.0 else 1.0
		v_anchor = v_anchor.lerp(fit[0], ka)
		c_anchor = lerpf(c_anchor, float(fit[1]), ka) if anchor_ok else float(fit[1])
		anchor_ok = true
	elif not anchor_ok:
		v_anchor = Vector2.ZERO
		c_anchor = c_end
	c_anchor = minf(c_anchor, c_end)
	# from the time the views' speed is his speed at: his keys' speed then (or the views' where they clearly show
	# another: a push, a Bound, his suit in the air; beyond the views' own unevenness, DEV_FREE), on with his keys since,
	# his way summed from the place drawn
	var s_a := c_anchor - in_off                            # (when he sent what the game was doing at the views' speed)
	var s_d := now - lat
	var i := hist.size() - 1
	while i > 0 and float(hist[i][0]) > s_a:
		i -= 1
	var h0: Array = hist[i]
	var t := maxf(s_a, float(h0[0]))
	var vel: Array = (h0[4] as Array).duplicate()
	if t > float(h0[0]) and not air:
		vel = _seg(vel, _base(float(h0[1]), float(h0[2]), float(h0[3])) * eta, (t - float(h0[0])) / 1000.0)[0]
	v_free = (vel[0] as Vector2) + (vel[1] as Vector2)
	vel = _taken(vel, air)
	var w := Vector2.ZERO
	while i < hist.size() and t < now:
		var h: Array = hist[i]
		var t1 := minf(float(hist[i + 1][0]) if i + 1 < hist.size() else now, now)
		while t1 > t:
			var cut := s_d if s_d > t and s_d < t1 else t1
			var to: Vector2 = (vel[0] as Vector2) + (vel[1] as Vector2) if air else _base(float(h[1]), float(h[2]), float(h[3])) * eta
			var r := _seg(vel, to, (cut - t) / 1000.0)
			if t >= s_d:
				w += r[1]
			vel = r[0]
			t = cut
		i += 1
	_learn(now, dt, air)
	if not air and _stalled(c_end):
		eta = 0.0                                           # (his keys say go, the views have him still: a wall)
	v_end = (vel[0] as Vector2) + (vel[1] as Vector2)
	way = w.limit_length(OFF_MAX)
	# his view: on at his speed as his keys make it, slid towards the views' place + that way
	var want := Vector2(a.x, a.z) + way
	var was := Vector2(drawn.x, drawn.z) if drawn.is_finite() else Vector2(a.x, a.z)
	var go := was + v_end * dt
	var k := 1.0 - exp(-dt / CORR_TAU) if dt > 0.0 and not leap else 1.0
	var slide := (want - go) * k
	if not leap:
		slide = slide.limit_length(CORR_SPEED * dt)          # (back from a wall: a glide, not a jolt)
	var p := go + slide
	corr = slide.length()
	var o := (p - Vector2(a.x, a.z)).limit_length(OFF_MAX)
	var dy := 0.0
	if v.current.has("map"):                                # on the ground: as high as the ground is there
		var m: Dictionary = v.current["map"]
		dy = TNData.height_at(m, a.x + o.x, a.z + o.y) - TNData.height_at(m, a.x, a.z)
		dy = clampf(dy, -0.5, 0.5) * (1.0 - clampf((up - AIR_FROM) / AIR_SPAN, 0.0, 1.0))
	off = Vector3(o.x, dy, o.y)
	drawn = a + off


# his speed in the views: the straight line through his places from the game's time c0 to c1 (the game moves him
# unevenly: an update that leaves him where he was, the next twice as far): [speed (units/s), its time], or []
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


# the last STALL_N pictures up to the game's time c have him still while his keys had been saying go long before (his
# suit up to speed by then): a wall, a unit in the way
func _stalled(c: float) -> bool:
	if cmd == Vector2.ZERO or states.size() < STALL_N + 1:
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
	q += 1                                                  # (the first of those that have him still)
	if j - q < STALL_N or float(states[j][0]) - float(states[q][0]) < STALL_MS:
		return false
	return float(states[q][0]) - in_off - cmd_t > 3.0 * TAU_UP * 1000.0


# his speed at the views' time: as his keys made it, or the views' where they clearly show another (a push, a Bound;
# in the air the views' own): beyond the views' own unevenness (the game moves him by uneven steps), DEV_FREE of it
func _taken(vp: Array, air: bool) -> Array:
	if not anchor_ok:
		return vp
	var vel: Vector2 = (vp[0] as Vector2) + (vp[1] as Vector2)
	if air:
		return [v_anchor * FAST_SHARE, v_anchor * (1.0 - FAST_SHARE)]
	var dev := v_anchor - vel
	var dz := DEV_FREE * maxf(vel.length(), 0.5)
	if dev.length() <= dz:
		return vp
	var d := dev * (1.0 - dz / dev.length())
	return [(vp[0] as Vector2) + d * FAST_SHARE, (vp[1] as Vector2) + d * (1.0 - FAST_SHARE)]


# what his keys say against what the views show, once his keys have been the same long enough for the views to show
# what they make (lat, and his suit up to speed): a way much slower (a wall, a slope he cannot climb: eta, at once),
# his suit's own pace (slowly: a heavier suit, a slope)
func _learn(now: float, dt: float, air: bool) -> void:
	if cmd == Vector2.ZERO or air or dt <= 0.0:
		return
	var base := _base(cmd.x, cmd.y, float(v.yaw)).length()
	if base < 0.3:
		return
	var seen := v_anchor.length()
	var r := seen / base
	if now - cmd_t < lat + 3.0 * TAU_UP * 1000.0:
		if eta < 1.0 and r >= ETA_HIGH:                     # (going again at his pace: as his keys say, at once)
			eta = lerpf(eta, 1.0, 1.0 - exp(-dt * 2.5 * ETA_RATE))
		return
	var want := r if r <= ETA_LOW else (1.0 if r >= ETA_HIGH else lerpf(ETA_LOW, 1.0, (r - ETA_LOW) / (ETA_HIGH - ETA_LOW)))
	eta = lerpf(eta, want, 1.0 - exp(-dt * (ETA_RATE if want < eta else 2.5 * ETA_RATE)))   # (going again: at once)
	if now - learn_t > 100.0 and (absf(cmd.x) < 0.01 or absf(cmd.y) < 0.01) and r > ETA_LOW:
		learn_t = now                                       # (steady on one key, not against a wall: his pace)
		var key := "s" if absf(cmd.y) > 0.01 else ("f" if cmd.x > 0.0 else "b")
		var pace := seen / maxf(absf(cmd.x) + absf(cmd.y), 0.1)
		speed[key] = clampf(lerpf(float(speed[key]), pace, SPEED_LEARN), 0.5, 3.5)


# his numbered moves sent since the last frame, as they left (coop_feel.gd look_sent)
func _seen_sent(s: int, now: float) -> void:
	if seq_seen < 0 or ((s - seq_seen) & 0xFFFF) > 64:
		seq_seen = s
		return
	while seq_seen != s:
		seq_seen = (seq_seen + 1) & 0xFFFF
		sent[seq_seen] = now
		sent_last = now
	if sent.size() > 256:
		for n in sent.keys():
			if now - float(sent[n]) > 3000.0:
				sent.erase(n)


# an empty numbered move now and then while he sends none: the time his inputs take, kept up to date (twice a second
# until it is known)
func _refresh(now: float, fl) -> void:
	if now - refresh_t < (1500.0 if ins.size() >= 3 else 500.0):
		return
	if now - sent_last < (1000.0 if ins.size() >= 3 else 400.0):
		return
	refresh_t = now
	v._play_send(fl.look_sent(PackedByteArray([0x4D, 0, 0, 0, 0]), 0, 0))
	_seen_sent(int(fl.seq), now)


# his suit's own body (viewer.gd _own_body_place): moved as his view is
func body_off() -> Vector3:
	return Vector3.ZERO if v.photo_on else off

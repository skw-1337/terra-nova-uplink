extends RefCounted
# The co-op guest's own suit moved at once by his move keys, the host's views then taken in (his window only; made by
# viewer.gd _coop_predict, only when TN_COOP_PREDICT is "1" / "true" / "on" or "views", spaces and case aside:
# otherwise this file is never loaded).
# His keys go to the host's game, which moves his suit at its next update; its views come back and his window draws
# each a little after it came (coop_feel.gd). So walking, stepping aside or stopping took a round trip. Here his
# window draws his view (and his suit's legs) where his keys are taking it, from where the views have him; the sums
# are coop_predict_core.gd's (its header says what is predicted and what guards it). The host's views stay the truth:
# nothing of this goes to the host, the bridge or TN+ (its only packets are the empty numbered moves coop_feel.gd
# already sends, 'M' with no move, to keep the time his inputs take known).
# Not predicted: his suit in the air (jets, a Bound, a fall), his gamepad, his fire, his lock, the other units.
#  TN_COOP_PREDICT        unset / 0 / anything else: off (nothing loaded, nothing changed); 1, true or on: on;
#                         views: the lead from the views' own speed only (his keys not guessed: says which half
#                         makes an elastic). Spaces around and upper case are taken as well (" 1", "On", "VIEWS")
#  TN_COOP_PREDICT_BREAKER=0   no automatic cut-off (bench only)
#  TN_COOP_PREDICT_TRACE=1     every input of the sums (and the lead that came out) written as it goes, a line each,
#                              to user://coop_logs/predict_trace_<date>.jsonl (live/test_coop_predict.gd replays one:
#                              godot --headless --path . --script res://live/test_coop_predict.gd -- --replay <file>)
# A status line every 10 s, and the cut-off's reason, in user://coop_logs/guest_predict_<date>.log.
# Unproven in a real game: built and tested offline only (13/12/2026).

const Core = preload("res://scripts/coop_predict_core.gd")
const CoopFeel = preload("res://scripts/coop_feel.gd")
const TNData = preload("res://scripts/tn_data.gd")

const KW := 0x11                     # the keys his window sends to the bridge (coop_guest.py KEYS, STOP_KEY)
const KS := 0x1F
const KL := 0x1E                     # (a step left / right on the wire: the game's Z / C; his A / D turn, viewer.gd)
const KR := 0x20
const KSTOP := 0x5F
const KJETS := 0x39
const KCROUCH := 0x29
const SHIFTS := [0x2A, 0x36]
const AIR_SPAN := 0.4
const SUMMARY_S := 10.0
const TRACE_FILE_MAX := 256 << 20   # bytes of trace at most (TN_COOP_PREDICT_TRACE=1)

var v: Node                          # the viewer
var core = Core.new()
var frame_t := -1.0                  # (the frame last worked out: viewer.gd ease_frame)
var seq_seen := -1
var mission_ref = null              # (the viewer's current mission, as it was last frame)
var log_f: FileAccess
var sum_t := -1.0
var dy := 0.0
var tripped_said := false
var trip_logs := 0                   # (cut-offs written to the log: tests)
var run := OS.get_environment("TN_RUN") == "1"
var trace_f: FileAccess


static func wanted() -> int:
	match OS.get_environment("TN_COOP_PREDICT").strip_edges().to_lower():
		"1", "true", "on":
			return 1
		"views":
			return 2
	return 0


func _init() -> void:
	core.mode = maxi(wanted(), 1)
	core.breaker_on = OS.get_environment("TN_COOP_PREDICT_BREAKER") != "0"
	core.trace_on = OS.get_environment("TN_COOP_PREDICT_TRACE") == "1"


func _now() -> float:                # (the frame's own time, as the views' easing: viewer.gd ease_frame)
	var e := float(v.ease_frame)
	return e if e > 0.0 else v._ticks_usec() / 1000.0


# a view came (viewer.gd _live_update, after coop_feel.gd view_in)
func view_in(pk: PackedByteArray) -> void:
	var now := _now()
	_mission(now)
	var st := CoopFeel.stamp_of(pk)
	if st.is_empty():
		core.view_plain(now)
		return
	var fl = v.get("coop_feel")
	_sent(now, fl)
	var who := pk.decode_s32(28) if pk.size() >= 32 else -1
	var step: float = float(fl.step_med) if fl != null else 0.0
	core.view(now, float(st["clock"]), Vector2(pk.decode_float(0), pk.decode_float(4)), int(st["flags"]), int(st["ack"]),
			who, _up_of(pk), step)
	_trace_out()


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


# his numbered moves sent since (coop_feel.gd look_sent), each with when it left
func _sent(now: float, fl) -> void:
	if fl == null:
		return
	var s := int(fl.seq)
	if seq_seen < 0 or ((s - seq_seen) & 0xFFFF) > 64:
		seq_seen = s
		return
	while seq_seen != s:
		seq_seen = (seq_seen + 1) & 0xFFFF
		core.sent_move(seq_seen, now)


func _bits() -> int:
	var held: Dictionary = v.play_held
	var b := 0
	if held.has(KW):
		b |= Core.B_FWD
	if held.has(KS):
		b |= Core.B_BACK
	if held.has(KL):
		b |= Core.B_LEFT
	if held.has(KR):
		b |= Core.B_RIGHT
	if held.has(KSTOP):
		b |= Core.B_STOP
	if held.has(KJETS):
		b |= Core.B_JETS
	if held.has(KCROUCH):
		b |= Core.B_CROUCH
	for sc in SHIFTS:
		if held.has(sc):
			b |= Core.B_SHIFT
	if run:
		b |= Core.B_RUN
	var pm = v.get("pad_map")
	if pm != null and is_instance_valid(pm) and pm.has_method("sticks") and 0 in Input.get_connected_joypads():
		var st: Array = pm.sticks()
		if absi(int(st[0])) > 8 or absi(int(st[1])) > 8:
			b |= Core.B_PAD
	return b


# a new mission (the viewer's world built again, or left): everything learnt and the cut-off forgotten
func _mission(_now: float) -> void:
	if not is_same(v.current, mission_ref):
		if mission_ref != null:
			core.reset_mission()
			tripped_said = false
		mission_ref = v.current


# each frame, once his view is placed by the views (viewer.gd _live_smooth, after coop_feel.gd apply); called again in
# the same frame (the views' place set again): moved again by the same
func apply() -> void:
	var cam: Camera3D = v.camera
	var now := _now()
	if now != frame_t:
		frame_t = now
		_update(cam.position, now)
	var o := Vector3(core.off.x, dy, core.off.y)
	if o != Vector3.ZERO and not v.photo_on:
		cam.position += o
		v.cam_extra += o                                    # (not the game's view: the easing starts without it)


func _update(a: Vector3, now: float) -> void:
	_mission(now)
	var fl = v.get("coop_feel")
	_sent(now, fl)
	if fl != null and core.want_refresh(now):
		v._play_send(fl.look_sent(PackedByteArray([0x4D, 0, 0, 0, 0]), 0, 0))
		_sent(now, fl)
	var fade = v.get("game_fade")
	var ok_ext: bool = fl != null and bool(v.smooth_clock) and not v.photo_on and not v.menu_mode \
			and not v.current.is_empty() and (fade == null or float(fade) >= 0.7)
	var o: Vector2 = core.frame(now, Vector2(a.x, a.z), _bits(), float(v.yaw), float(v.clk_off), float(v.clock_delay), ok_ext)
	if fl != null:
		fl.predict_walk = core.active                       # (coop_feel.gd: no walking lead on top of this one)
	dy = 0.0
	if o != Vector2.ZERO and v.current.has("map"):         # (on the ground: as high as the ground is there)
		var m: Dictionary = v.current["map"]
		dy = TNData.height_at(m, a.x + o.x, a.z + o.y) - TNData.height_at(m, a.x, a.z)
		dy = clampf(dy, -0.5, 0.5) * (1.0 - clampf((core.up - Core.AIR_FROM) / AIR_SPAN, 0.0, 1.0))
	_trace_out()
	if core.tripped and not tripped_said:
		tripped_said = true
		trip_logs += 1
		_log("cut off until the mission ends: " + core.trip_reason)
	elif not core.tripped:
		tripped_said = false                                # (the core started again by itself: a game clock far back)
	if sum_t < 0.0:
		sum_t = now
	elif now - sum_t >= SUMMARY_S * 1000.0:
		sum_t = now
		_log(core.summary())
		if trace_f != null:
			trace_f.flush()


# his suit's own body (viewer.gd _own_body_place): moved as his view is
func body_off() -> Vector3:
	return Vector3.ZERO if v.photo_on else Vector3(core.off.x, dy, core.off.y)


func _log(msg: String) -> void:
	if log_f == null:
		DirAccess.make_dir_recursive_absolute("user://coop_logs")
		log_f = FileAccess.open("user://coop_logs/guest_predict_%s.log" % Time.get_datetime_string_from_system().replace(":", "-"),
				FileAccess.WRITE)
		if log_f == null:
			return
	log_f.store_line("[%s] %s" % [Time.get_time_string_from_system(), msg])
	log_f.flush()


# the trace's new lines written out (TN_COOP_PREDICT_TRACE=1): a first line with the mode, then one per call
func _trace_out() -> void:
	if not core.trace_on or core.trace.is_empty():
		return
	if trace_f == null:
		DirAccess.make_dir_recursive_absolute("user://coop_logs")
		trace_f = FileAccess.open("user://coop_logs/predict_trace_%s.jsonl" % Time.get_datetime_string_from_system().replace(":", "-"),
				FileAccess.WRITE)
		if trace_f == null:
			core.trace_on = false
			return
		trace_f.store_line(JSON.stringify({"mode": core.mode, "breaker": core.breaker_on}, "", false, true))
	for e in core.trace:
		trace_f.store_line(JSON.stringify(e, "", false, true))
	core.trace.clear()
	if trace_f.get_position() > TRACE_FILE_MAX:             # (about 80 MB an hour at 144 frames a second: stopped there)
		trace_f.close()
		trace_f = null
		core.trace_on = false
		_log("trace stopped at %d MB" % (TRACE_FILE_MAX >> 20))

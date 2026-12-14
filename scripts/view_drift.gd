# The view at rest, logs only (14/12/2026): "rarely, on the host and on the guest, the view moves a few pixels by
# itself, nobody touching anything". live/test_view_still.gd proves that a game state that stays the same never moves
# the camera: what moved it came from upstream. Two lines tell which side it came from (viewer.gd calls them, solo,
# host and co-op guest alike; nothing here changes what is sent or drawn):
#  - "look: idle mouse nudge dx dy (N s still)": an 'M' of 3 counts or less sent after more than STILL_MS with no real
#    move of the mouse (more than BIG_MOVE counts within BIG_WIN ms, or the same way within NET_WIN ms: a slow aim) and
#    no key, button or pad (a stick held past its threshold included, see held). The sub-count rest
#    viewer.gd keeps in play_dx / play_dy, topped up by a mouse's own one-count jitter, goes out this way.
#  - "view: moved with no input: dyaw dpitch dpos (entity, state)": the game's view (viewer.gd cam_to) left where it
#    stood still (for REST_MS at least) by more than YAW_MIN / PITCH_MIN rad or POS_MIN units while nothing was sent
#    for QUIET_MS ('M', key, button, pad). Not for the views the game moves by itself (a video, a game screen, a
#    fade, the photo mode, a mission loading, the co-op guest watching through another's eyes: viewer.gd
#    _drift_scripted), nor for a jump of more than POS_JUMP (a new place, a new mission) or another entity's view.
#  - "look: first 'M' after N s quiet: dx dy counts" (14/12/2026): any 'M' after FIRST_QUIET_MS with none, whatever its
#    size (a nudge of more than NUDGE_MAX counts, or one the mouse's own moves explain, said too). TN_VIEW_FIRST_M_LOG=0:
#    not.
# Each kind is printed at most once a second; more than that: held and summed up every SUM_MS (tick).
# TN_VIEW_DRIFT_LOG=0: none of the first two. A gamepad axis counts as held past PAD_HELD (0.25), the look stick's
# (look_axes) past look_held (axis_held): where it moves the view now, pad_map.gd look_held() (its dead zone while it
# moves, its start at rest), set by viewer.gd every frame; < 0 (TN_VIEW_STICK_HYST=0, no pad_map): PAD_HELD, as before.
extends RefCounted

const NUDGE_MAX := 3                         # |dx| + |dy| of an 'M' counted as a nudge
const STILL_MS := 1500
const BIG_MOVE := 3.0                        # mouse counts within BIG_WIN ms: a real move
const BIG_WIN := 100
const NET_WIN := 500                         # ms: a slow aim's counts the same way, summed this long
const PAD_HELD := 0.25                       # a gamepad axis past this: held (the move stick, the triggers)
const QUIET_MS := 1000
const FIRST_QUIET_MS := 1000                 # "look: first 'M'": the first after this long with none, whatever its size
const REST_MS := 500
const YAW_MIN := 2e-4                        # rad
const PITCH_MIN := 2e-4
const POS_MIN := 0.003                       # units
const POS_JUMP := 4.0                        # (viewer.gd SMOOTH_JUMP)
const EVERY_MS := 1000                       # a kind printed at most this often...
const SUM_MS := 5000                         # ... the rest summed up this often

var on := OS.get_environment("TN_VIEW_DRIFT_LOG") != "0"
var first_on := OS.get_environment("TN_VIEW_FIRST_M_LOG") != "0"
var look_held := -1.0                        # the look stick's threshold now (pad_map.gd look_held), < 0: PAD_HELD
var look_axes := [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]   # (pad_map.gd look_axes: the sticks may be swapped)
var out := Callable()                        # (tests: the lines; else print)
var last_big := -100000                      # (ms) the last real move of the mouse
var last_input := -100000                    # ... key, button, pad (pressed, let go, or held)
var last_m := -100000                        # ... 'M' sent
var marks := []                              # [ms, counts] the mouse's moves of the last NET_WIN ms...
var net := Vector2.ZERO                      # ... summed
var near_q := []                             # [ms, |counts|] the last BIG_WIN ms...
var near := 0.0                              # ... summed
var ref = null                               # [place, yaw, pitch] where the view stands
var ref_ent := -2
var rest_t := 0                              # since when it stands there
var held := {}                               # kind -> {t, n, line, w} (the rate limit)


func input(now: int) -> void:
	last_input = now


# a real move: more than BIG_MOVE counts within the last BIG_WIN ms (a sliding window: a move cut in two by a window's
# edge counts too), or a slow aim drawing more than BIG_MOVE counts the same way within NET_WIN ms (a worn mouse's
# jitter goes back and forth: its sum stays small)
func mouse(rel: Vector2, now: int) -> void:
	marks.append([now, rel])                      # (running sums: a 1000 Hz mouse costs a few steps an event)
	net += rel
	near_q.append([now, absf(rel.x) + absf(rel.y)])
	near += absf(rel.x) + absf(rel.y)
	while marks.size() > 1 and now - int(marks[0][0]) > NET_WIN:
		net -= marks.pop_front()[1]
	while near_q.size() > 1 and now - int(near_q[0][0]) > BIG_WIN:
		near -= float(near_q.pop_front()[1])
	if marks.size() == 1:                          # (the sums afresh when the mouse rested: no float creep)
		net = marks[0][1]
	if near_q.size() == 1:
		near = float(near_q[0][1])
	if near > BIG_MOVE + 1e-3 or absf(net.x) + absf(net.y) > BIG_MOVE + 1e-3:
		last_big = now


# a gamepad axis (JoyAxis) at v: held
func axis_held(axis: int, v: float) -> bool:
	return absf(v) > (look_held if look_held >= 0.0 and axis in look_axes else PAD_HELD)


# every frame: the gamepad's axes as they stand, in JoyAxis order (a stick held still sends no event: past
# axis_held, it is input)
func pad(axes: Array, now: int) -> void:
	for i in axes.size():
		if axis_held(i, float(axes[i])):
			last_input = now
			return


# an 'M' went out (whole counts)
func sent_m(dx: int, dy: int, now: int) -> void:
	var quiet_m := now - last_m
	last_m = now
	if first_on and quiet_m >= FIRST_QUIET_MS:
		_say("first", "look: first 'M' after %.1f s quiet: %d %d counts (mouse still %.1f s)"
				% [quiet_m / 1000.0, dx, dy, (now - maxi(last_big, last_input)) / 1000.0], now)
	if not on or absi(dx) + absi(dy) > NUDGE_MAX:
		return
	var still := now - maxi(last_big, last_input)
	if still > STILL_MS:
		_say("nudge", "look: idle mouse nudge %d %d (%.1f s still)" % [dx, dy, still / 1000.0], now)


# a new view of the game: its place, yaw, pitch, whose it is; scripted: why the game moves it by itself ("": not)
func view(p: Vector3, y: float, pt: float, ent: int, scripted: String, state: String, now: int) -> void:
	if not on:
		return
	if ref == null or scripted != "" or ent != ref_ent or not p.is_finite():
		ref = [p, y, pt]
		ref_ent = ent
		rest_t = now
		return
	var dy := angle_difference(float(ref[1]), y)
	var dp := pt - float(ref[2])
	var dpos := p.distance_to(ref[0])
	if absf(dy) <= YAW_MIN and absf(dp) <= PITCH_MIN and dpos <= POS_MIN:
		return
	var quiet := now - maxi(last_m, last_input)
	if dpos <= POS_JUMP and quiet > QUIET_MS and now - rest_t >= REST_MS:
		_say("view", "view: moved with no input: %.5f %.5f %.4f (entity %d, %s, still %.1f s, quiet %.1f s)"
				% [dy, dp, dpos, ent, state, (now - rest_t) / 1000.0, quiet / 1000.0], now)
	ref = [p, y, pt]
	rest_t = now


# every frame: the lines held summed up
func tick(now: int) -> void:
	for k in held:
		var s: Dictionary = held[k]
		if int(s["n"]) > 0 and now - int(s["w"]) >= SUM_MS:
			_emit("%s [x%d in %.0f s]" % [s["line"], s["n"], (now - int(s["w"])) / 1000.0])
			s["n"] = 0
			s["t"] = now
			s["w"] = now


func _say(kind: String, line: String, now: int) -> void:
	var s: Dictionary = held.get(kind, {"t": -100000, "n": 0, "line": "", "w": -100000})
	held[kind] = s
	if int(s["n"]) == 0 and now - int(s["t"]) >= EVERY_MS:
		_emit(line)
		s["t"] = now
		s["w"] = now
		return
	s["n"] = int(s["n"]) + 1
	s["line"] = line
	tick(now)


func _emit(line: String) -> void:
	if out.is_valid():
		out.call(line)
	else:
		print(line)

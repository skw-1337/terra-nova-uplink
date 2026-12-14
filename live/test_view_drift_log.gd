# Test of the view-at-rest logs and the two small fixes of 14/12/2026 ("rarely, on the host and on the guest, the view
# moves a few pixels by itself"), without the game:
#  1. view_drift.gd "look: idle mouse nudge": an 'M' of a few counts long after the mouse rested is logged; never while
#     the mouse moves (a 1000 Hz mouse's one-count events too), right after a key, or for a big 'M'; at most a line a
#     second, the rest summed up.
#  2. view_drift.gd "view: moved with no input": the view leaving its rest with nothing sent is logged (a step, a slow
#     creep); not while walking or turning, nor right after it, nor for a jump (a new place), another entity's view,
#     or the views the game moves by itself (viewer.gd _drift_scripted: menu, photo, loading, fade, video, pause, film,
#     the co-op guest watching). Ten minutes of the same state through viewer.gd _cam_target (host and guest): silent.
#  3. look_down.gd stand_step: standing / walking with hysteresis over ~150 ms (TN_LOOK_EYE_HYST); the old way flips.
#  4. viewer.gd: the co-op guest's free look cleared when his window loses the focus; its way back turns the camera as
#     _live_smooth does (look_down.gd's turn past the limit included).
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_view_drift_log.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const ViewDrift := preload("res://scripts/view_drift.gd")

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
	_nudge()
	_view_moves()
	_pad_held()
	_viewer_scripted()
	_viewer_still(false)
	_viewer_still(true)
	_stand()
	_free_look()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _drift() -> RefCounted:
	lines = []
	var d: RefCounted = ViewDrift.new()
	d.on = true
	d.first_on = false                               # (the "first 'M'" line: live/test_view_rest.gd)
	d.look_held = -1.0                               # (the look stick's own threshold: live/test_view_rest.gd)
	d.out = func(s: String) -> void: lines.append(s)
	return d


func _count(prefix: String) -> int:
	var n := 0
	for l in lines:
		if str(l).begins_with(prefix):
			n += 1
	return n


# ---- 1. idle mouse nudge
func _nudge() -> void:
	var d := _drift()
	d.mouse(Vector2(40, 0), 1000)                    # a real move...
	d.sent_m(40, 0, 1000)
	d.sent_m(1, 0, 3200)                             # ... then 2.2 s of nothing: one count goes out
	_check(_count("look: idle mouse nudge 1 0 (2.2 s still)") == 1, "an 'M' of 1 count 2.2 s after the mouse rested: logged (%s)" % str(lines))

	d = _drift()
	var t := 1000
	for i in 6000:                                   # 60 s of play: the mouse moving, small 'M's every frame
		t += 7
		d.mouse(Vector2(2, 2), t)
		d.sent_m(1, 1, t)
	_check(lines.is_empty(), "60 s of the mouse moving with 1-count 'M's: nothing logged")

	d = _drift()
	t = 1000
	for i in 3000:                                   # a slow move of a 1000 Hz mouse: 1-count events, 7 a frame
		for k in 7:
			d.mouse(Vector2(1, 0), t + k)
		t += 7
		if i % 3 == 0:
			d.sent_m(1, 0, t)
	_check(lines.is_empty(), "a slow move of a 1000 Hz mouse (one count an event): nothing logged")

	d = _drift()
	d.mouse(Vector2(40, 0), 1000)
	d.input(2900)                                    # a key 0.3 s before
	d.sent_m(1, 0, 3200)
	d.sent_m(9, 0, 9000)                             # a big one after a long rest: a real move, not a nudge
	_check(lines.is_empty(), "after a key, or an 'M' of 9 counts: nothing logged")

	d = _drift()
	d.mouse(Vector2(40, 0), 0)
	for i in 300:                                    # a nudge every 100 ms for 30 s (a worn mouse's jitter)
		d.sent_m(1, 0, 2000 + i * 100)
		d.tick(2000 + i * 100)
	d.tick(40000)
	var n := _count("look: idle mouse nudge")
	_check(n >= 6 and n <= 8 and str(lines[-1]).contains("[x"),
			"300 nudges in 30 s: %d lines (a first one, then summed up every 5 s: %s)" % [n, str(lines[-1])])

	d = _drift()
	d.on = false
	d.mouse(Vector2(40, 0), 0)
	d.sent_m(1, 0, 5000)
	_check(lines.is_empty(), "TN_VIEW_DRIFT_LOG=0: nothing")

	d = _drift()                                     # a move of 4 counts across 100 ms windows' edge, back and forth
	d.mouse(Vector2(1, 0), 1000)
	d.mouse(Vector2(-2, 0), 1090)
	d.mouse(Vector2(2, 0), 1105)
	_check(d.last_big == 1105, "4 counts within 100 ms across a window's edge: a real move (sliding window, last %d)" % d.last_big)

	d = _drift()
	t = 1000
	d.mouse(Vector2(40, 0), t)
	for i in 100:                                    # a slow aim: a count every 60 ms the same way, for 6 s
		t += 60
		d.mouse(Vector2(1, 0), t)
		if i % 3 == 2:
			d.sent_m(1, 0, t)
	_check(lines.is_empty(), "a slow aim (a count every 60 ms the same way, 6 s): nothing logged (%s)" % str(lines))

	d = _drift()
	d.mouse(Vector2(40, 0), 0)
	t = 0
	for i in 16:                                     # a worn mouse's jitter: a count back and forth every 300 ms
		t += 300
		d.mouse(Vector2(1 if i % 2 == 0 else -1, 0), t)
	d.sent_m(1, 0, t + 10)
	_check(_count("look: idle mouse nudge 1 0") == 1, "a worn mouse's jitter back and forth: still a nudge (%s)" % str(lines))

	d = _drift()                                     # 1000 Hz for 60 s: the window stays small
	t = 0
	for i in 60000:
		t += 1
		d.mouse(Vector2(1 if i % 2 == 0 else -1, 0), t)
	_check(d.marks.size() <= 501 and d.near_q.size() <= 101 and absf(d.net.x) <= 1.0,
			"60 s of a 1000 Hz mouse: kept to its windows (%d, %d marks, net %.1f)" % [d.marks.size(), d.near_q.size(), d.net.x])


# a stick held still (no event): input, as a key held is (viewer.gd _drift_held gives the axes every frame)
func _pad_held() -> void:
	var p := Vector3(201.37, 14.41, 187.91)
	for held in [true, false]:
		var d := _drift()
		var t := 0
		for i in 130:
			t += 15
			d.view(p, 1.0, -0.06, 29, "", "host/solo", t)
		var q := p
		for i in 200:                                # 3 s: pushed against a wall, then sliding slowly along it
			t += 15
			d.pad([0.0, -0.9 if held else -0.1, 0.0, 0.0, 0.0, 0.0], t)
			if i > 100:
				q += Vector3(0.004, 0, 0)
			d.view(q, 1.0, -0.06, 29, "", "host/solo", t)
		if held:
			_check(lines.is_empty(), "a stick held (no event) and he slides: nothing logged (%s)" % str(lines))
		else:
			_check(_count("view: moved with no input") == 1, "a stick at rest (0.1) and he slides by himself: logged (%d)" % lines.size())


# ---- 2. view moved with no input (view_drift.gd alone)
func _view_moves() -> void:
	var p := Vector3(201.37, 14.41, 187.91)
	var d := _drift()
	var t := 0
	for i in 130:                                    # 2 s at rest
		t += 15
		d.view(p, 1.0, -0.06, 29, "", "host/solo", t)
	d.view(p, 1.002, -0.06, 29, "", "host/solo", t + 15)   # 0.002 rad by itself
	_check(_count("view: moved with no input: 0.00200 0.00000 0.0000 (entity 29, host/solo") == 1,
			"at rest 2 s, the view turns 0.002 rad with nothing sent: logged (%s)" % str(lines))

	d = _drift()
	t = 0
	for i in 130:
		t += 15
		d.view(p, 1.0, -0.06, 29, "", "guest", t)
	var y := 1.0
	for i in 20:                                     # a slow creep, under the threshold a view
		t += 15
		y += 0.00005
		d.view(p, y, -0.06, 29, "", "guest", t)
	_check(_count("view: moved with no input") == 1, "a slow creep (5e-5 rad a view) from rest: logged once (%d)" % lines.size())

	d = _drift()
	t = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 4000:                                   # a minute at rest, the view's own float noise
		t += 15
		d.view(p + Vector3(rng.randf_range(-0.001, 0.001), 0, 0), 1.0 + rng.randf_range(-1e-4, 1e-4), -0.06, 29, "", "host/solo", t)
	_check(lines.is_empty(), "a minute at rest with noise under the thresholds: nothing logged")

	d = _drift()
	t = 0
	var q := p
	for i in 130:
		t += 15
		d.view(q, 1.0, -0.06, 29, "", "host/solo", t)
	for i in 300:                                    # walking (W held: a key every frame, viewer.gd _drift_held)...
		t += 15
		d.input(t)
		q += Vector3(0.03, 0, 0)
		d.view(q, 1.0, -0.06, 29, "", "host/solo", t)
	for i in 30:                                     # ... let go: he slows down over 0.45 s
		t += 15
		q += Vector3(0.03 * (1.0 - i / 30.0), 0, 0)
		d.view(q, 1.0, -0.06, 29, "", "host/solo", t)
	for i in 200:                                    # ... and stands
		t += 15
		d.view(q, 1.0, -0.06, 29, "", "host/solo", t)
	y = 1.0
	for i in 200:                                    # turning with the mouse
		t += 15
		d.sent_m(6, 0, t)
		y += 0.01
		d.view(q, y, -0.06, 29, "", "host/solo", t)
	for i in 4:                                      # (the game's last views of the turn, after the last 'M')
		t += 15
		y += 0.005
		d.view(q, y, -0.06, 29, "", "host/solo", t)
	_check(lines.is_empty(), "walking, stopping, turning, the turn's tail: nothing logged (%s)" % str(lines))

	d = _drift()
	t = 0
	for i in 130:
		t += 15
		d.view(p, 1.0, -0.06, 29, "", "host/solo", t)
	d.view(p + Vector3(60, 0, 3), 2.0, 0.1, 29, "", "host/solo", t + 15)   # a new place (a new mission, a teleport)
	t += 15
	for i in 130:
		t += 15
		d.view(p + Vector3(60, 0, 3), 2.0, 0.1, 29, "", "host/solo", t)
	d.view(p, 0.5, 0.0, 31, "", "host/solo", t + 15)                       # another entity's view
	_check(lines.is_empty(), "a jump to a new place, another entity's view: nothing logged")

	for why in ["menu", "photo", "loading", "fade", "video", "paused", "film", "watching"]:
		d = _drift()
		t = 0
		for i in 130:
			t += 15
			d.view(p, 1.0, -0.06, 29, "", "guest", t)
		y = 1.0
		for i in 200:                                # 3 s of the game moving the view by itself
			t += 15
			y += 0.003
			d.view(p + Vector3(0.01 * i, 0, 0), y, -0.06, 29, why, "guest", t)
		for i in 20:                                 # and the views right after it (its last ones, a fade back)
			t += 15
			y += 0.003
			d.view(p + Vector3(0.01 * (200 + i), 0, 0), y, -0.06, 29, "", "guest", t)
		_check(lines.is_empty(), "scripted view (%s) and the views right after it: nothing logged" % why)


# ---- viewer.gd _drift_scripted, each case
func _viewer_scripted() -> void:
	var v = load("res://scripts/viewer.gd").new()
	v.live = true
	v.play = true
	v.current = {"map": 1}
	v.live_units_seen = 5
	v.game_pause_t = -1000000
	_check(v._drift_scripted() == "", "viewer: in a mission, nothing scripted")
	var cases := [["menu_mode", true, "menu"], ["photo_on", true, "photo"], ["live_units_seen", 0, "loading"],
			["game_fade", 0.5, "fade"]]
	for c in cases:
		var was = v.get(c[0])
		v.set(c[0], c[1])
		_check(v._drift_scripted() == c[2], "viewer: %s -> %s (%s)" % [c[0], c[2], v._drift_scripted()])
		v.set(c[0], was)
	v.current = {}
	_check(v._drift_scripted() == "loading", "viewer: no map yet -> loading")
	v.current = {"map": 1}
	v.game_pause_t = Time.get_ticks_msec()
	_check(v._drift_scripted() == "paused", "viewer: the game paused -> paused")
	v.game_pause_t = -1000000
	v.guest_win = true
	var hud := Node.new()
	hud.set_script(_fake_hud())
	v.coop_hud_node = hud
	hud.set("state", 2)
	_check(v._drift_scripted() == "watching", "viewer: co-op guest watching -> watching")
	hud.set("state", 0)
	_check(v._drift_scripted() == "", "viewer: co-op guest on his own suit -> nothing")
	v.coop_hud_node = null
	hud.free()
	v.free()


func _fake_hud() -> GDScript:
	var s := GDScript.new()
	s.source_code = "extends Node\nvar state := 0\nvar entity := 0\nvar host_ent := 0\n"
	s.reload()
	return s


# ten minutes of the very same view through viewer.gd's own path (_state_clock, _cam_target, then view_drift.gd as
# _live_update calls it): silent
func _viewer_still(guest: bool) -> void:
	var v = load("res://scripts/viewer.gd").new()
	var cam := Camera3D.new()
	v.camera = cam
	v.live = true
	v.play = true
	v.guest_win = guest
	v.smooth = true
	v.smooth_clock = true
	v.current = {"map": 1}
	v.live_units_seen = 5
	v.game_pause_t = -1000000
	lines = []
	v.view_drift.out = func(s: String) -> void: lines.append(s)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var clock := 900000
	var now := 10000.0
	var views := 0
	while now < 10000.0 + 600000.0:
		now += 15.4 + rng.randf_range(-3.0, 3.0)
		v.clock_stop = int(now)
		v.ease_frame = now
		v.gt_c = views
		v.gt_clock = clock
		v._state_clock(v._ticks())
		v._drift_held()                              # (no key, no pad here)
		var h := 0x5A3C / 65536.0 * TAU
		v._cam_target(Vector3(201.37, 14.4136, 187.91), atan2(-cos(h), -sin(h)), -0.0612)
		v.view_drift.view(v.cam_to[0], v.cam_to[1], v.cam_to[2], 29, v._drift_scripted(), "guest" if guest else "host/solo", v._ticks())
		v.view_drift.tick(v._ticks())
		v._live_smooth()
		clock += 15
		views += 1
	_check(lines.is_empty() and views > 30000, "%s: ten minutes of the same view (%d views) through viewer.gd: nothing logged"
			% ["guest" if guest else "host", views])
	v.free()
	cam.free()


# ---- 3. look_down.gd stand_step
func _stand() -> void:
	for hyst in [true, false]:
		var ld = load("res://scripts/look_down.gd").new()
		ld.eye_hyst = hyst
		var flips := 0
		var was_k: float = ld.stand_k
		var trend := 0
		var dt := 1.0 / 144.0
		var p := Vector3(100, 10, 100)
		var game_p := p
		var t := 0.0
		var min_k := 1.0
		# a slow creep (0.1 unit a second: shuffling his feet, the eased body), the game's place moving 30 times a
		# second; the body eased towards it, as the viewer draws it
		for i in 144 * 20:
			t += dt
			if int(t * 30.0) != int((t - dt) * 30.0):
				game_p += Vector3(0.1 / 30.0, 0, 0)
			p = p.lerp(game_p, 0.5)
			ld.stand_step(p, dt)
			var k: float = ld.stand_k
			var tr := 1 if k > was_k + 1e-6 else (-1 if k < was_k - 1e-6 else 0)
			if tr != 0 and trend != 0 and tr != trend:
				flips += 1
			if tr != 0:
				trend = tr
			was_k = k
			min_k = minf(min_k, k)
		if hyst:
			_check(flips == 0 and min_k > 0.99, "hysteresis: shuffling at 0.1 u/s, game steps at 30 Hz: no flip (%d), stands (k >= %.3f)"
					% [flips, min_k])
		else:
			_check(flips > 20, "TN_LOOK_EYE_HYST=0 (as before): the same shuffle flips standing / walking %d times in 20 s" % flips)
		ld.free()
	var ld = load("res://scripts/look_down.gd").new()
	var dt := 1.0 / 144.0
	var p := Vector3(100, 10, 100)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 144 * 10:                               # standing, his body's place trembling by 2 mm
		ld.stand_step(p + Vector3(rng.randf_range(-0.002, 0.002), 0, rng.randf_range(-0.002, 0.002)), dt)
	_check(ld.standing and ld.stand_k > 0.99, "standing with 2 mm of tremble: standing (k %.3f)" % ld.stand_k)
	var walk_at := -1.0
	for i in 144 * 3:                                # walking at 1.5 u/s
		p += Vector3(1.5 * dt, 0, 0)
		ld.stand_step(p, dt)
		if walk_at < 0.0 and not ld.standing:
			walk_at = (i + 1) * dt
	_check(walk_at > 0.0 and walk_at < 0.2 and ld.stand_k < 0.01, "walking at 1.5 u/s: walking after %.2f s (k %.3f)" % [walk_at, ld.stand_k])
	var stand_at := -1.0
	for i in 144 * 3:                                # stops
		ld.stand_step(p, dt)
		if stand_at < 0.0 and ld.standing:
			stand_at = (i + 1) * dt
	_check(stand_at > 0.0 and stand_at < 0.25, "he stops: standing after %.2f s" % stand_at)
	ld.free()


# ---- 4. the co-op guest's free look on leaving the window, and its way back's turn
func _free_look() -> void:
	var v = load("res://scripts/viewer.gd").new()
	var cam := Camera3D.new()
	v.camera = cam
	v.live = true
	v.play = true
	v.guest_win = true
	var sink := PacketPeerUDP.new()                  # (what it sends: to a port of this test's own, on this machine)
	sink.bind(0, "127.0.0.1")
	v.play_udp = PacketPeerUDP.new()
	v.play_udp.set_dest_address("127.0.0.1", sink.get_local_port())
	v.free_look = true
	v.look_off = Vector2(0.8, -0.3)
	v._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not v.free_look and v.look_off == Vector2.ZERO, "guest: his window loses the focus with the free look on: back to his view at once")
	v.look_off = Vector2(0.8, -0.3)
	v.guest_win = false
	v._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(v.look_off == Vector2.ZERO, "host/solo: the same (no free look there: nothing changes for him)")

	v.guest_win = true
	var ld = load("res://scripts/look_down.gd").new()
	ld.extra = -0.25
	v.look_dn = ld
	v.yaw = 1.0
	v.pitch = -0.4
	v.look_off = Vector2(0.5, 0.1)
	v._guest_look_return(0.01)
	var want := Vector3(-0.4 + v.look_off.y - 0.25, 1.0 + v.look_off.x, 0.0)
	_check(cam.rotation.distance_to(want) < 1e-5, "guest: the free look's way back turns the camera with the look past the limit (%s, %s)"
			% [cam.rotation, want])
	_check(v._look_rotation().is_equal_approx(want), "... as _live_smooth turns it (_look_rotation)")
	v.look_dn = null
	ld.free()
	v.free()
	cam.free()
	sink.close()

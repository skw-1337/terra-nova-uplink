# Test of the view at rest, the Godot side (viewer.gd _state_clock, _cam_target, _cam_settle, _live_smooth; own_look.gd
# for the host and the solo player, coop_feel.gd for the co-op guest), without the game: "rarely, with nobody moving,
# the view moves a few pixels by itself" (13/12/2026, host and guest). Ten minutes of the very same game state, as the
# bridge sends it while the suit stands still (live/eye_hold.py keeps its eye; live/test_view_drift.py checks that
# side), views 65 a second with an uneven arrival (2 to 14 ms late, now and then 40 ms: a late picture, the guest's
# camera led on past it, coop_feel.gd amax), drawn 144 frames a second: the camera never moves, its place and its
# turn the same at every frame.
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_view_still.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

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
	for guest in [false, true]:
		var r := _run(guest)
		var who := "guest" if guest else "host"
		_check(r["frames"] > 80000, "%s: %d frames drawn over 10 min, %d views" % [who, r["frames"], r["views"]])
		_check(r["moved"] == 0, "%s: the camera never moved at rest (%d frames off, at most %.6f units, %.6f rad)"
				% [who, r["moved"], r["dp"], r["dr"]])
		# (the test sees it: the eye read 1 cm off on one view in 500, as before live/eye_hold.py)
		r = _run(guest, true)
		_check(r["moved"] > 0, "%s: an eye 1 cm off now and then moves it (%d frames, at most %.4f units)" % [who, r["moved"], r["dp"]])
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# the view packet as the bridge sends it (camera x, y, z, heading, pitch, field of view, no entity), then the host's
# HLK1 stamp (own_look.gd) or the guest's GSTP one (coop_feel.gd)
func _view(guest: bool, clock: int, ack: Vector2i, dz := 0.0) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(32)
	b.encode_float(0, 201.37)
	b.encode_float(4, 187.91)
	b.encode_float(8, 14.4136 + dz)
	b.encode_float(12, 0x5A3C / 65536.0 * TAU)
	b.encode_float(16, -0.0612)
	b.encode_float(20, 1.4)
	if guest:
		var s := PackedByteArray()
		s.resize(20)
		s.encode_u32(0, 0x50545347)                  # "GSTP"
		s.encode_u32(4, clock)
		s.encode_u16(8, 0)
		s[10] = 1 | 2 | 4                            # (his suit's own, his moves numbered, a clock)
		s.encode_float(12, 12.0 / 65536.0 * TAU)
		s.encode_float(16, 0.003)
		var pad := PackedByteArray()
		pad.resize(4)
		b.append_array(pad)
		b.append_array(s)
	else:
		var s := PackedByteArray()
		s.resize(28)
		s.encode_u32(0, 0x314B4C48)                  # "HLK1"
		s.encode_s32(4, ack.x)
		s.encode_s32(8, ack.y)
		s.encode_float(12, 12.0 / 65536.0 * TAU)
		s.encode_float(16, 8.0 / 65536.0 * TAU)
		s.encode_float(20, -0.9)
		s.encode_float(24, 0.9)
		b.append_array(s)
	return b


func _run(guest: bool, jit := false) -> Dictionary:
	var v = load("res://scripts/viewer.gd").new()
	var cam := Camera3D.new()
	v.camera = cam
	v.live = true
	v.play = true
	v.guest_win = guest
	v.smooth = true
	v.smooth_clock = true
	var feel: RefCounted = v._coop_feel() if guest else null
	var own: RefCounted = null if guest else v._own_look()
	var rng := RandomNumberGenerator.new()
	rng.seed = 55
	var clock := 900000
	var t_game := 10000.0                          # our ms when the game made its picture
	var next_view := t_game + 6.0
	var frame := 10000.0
	var views := 0
	var frames := 0
	var moved := 0
	var dp := 0.0
	var dr := 0.0
	var ref_set := false
	var ref_p := Vector3.ZERO
	var ref_r := Vector3.ZERO
	while frame < 10000.0 + 600000.0:
		frame += 1000.0 / 144.0
		while next_view <= frame:                     # (the views come in order, each when it arrives)
			v.clock_stop = int(next_view)
			var pk := _view(guest, clock, own.tot if own != null else Vector2i.ZERO, 0.01 if jit and views % 500 == 499 else 0.0)
			if guest:
				feel.view_in(pk)
			else:
				v.gt_c = views
				v.gt_clock = clock
				own.view_in(pk, atan2(-cos(pk.decode_float(12)), -sin(pk.decode_float(12))), pk.decode_float(16))
			v._state_clock(v._ticks())
			var h := pk.decode_float(12)
			v._cam_target(Vector3(pk.decode_float(0), pk.decode_float(8), pk.decode_float(4)), atan2(-cos(h), -sin(h)), pk.decode_float(16))
			views += 1
			clock += 15 + (1 if rng.randf() < 0.4 else 0)
			t_game += 15.4
			next_view = maxf(next_view, t_game + rng.randf_range(2.0, 14.0) + (40.0 if rng.randf() < 0.01 else 0.0))
		v.clock_stop = int(frame)
		v.ease_frame = frame
		v._live_smooth()
		frames += 1
		if frame < 11000.0:
			continue
		if not ref_set:
			ref_set = true
			ref_p = cam.position
			ref_r = cam.rotation
			continue
		var p := cam.position.distance_to(ref_p)
		var r := (cam.rotation - ref_r).length()
		if p > 0.0 or r > 0.0:
			moved += 1
			dp = maxf(dp, p)
			dr = maxf(dr, r)
	var out := {"frames": frames, "views": views, "moved": moved, "dp": dp, "dr": dr}
	v.free()
	cam.free()
	return out

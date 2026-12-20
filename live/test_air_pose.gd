# Test of the air pose in the host's window and solo (viewer.gd _pose_stuck / _suit_air, TN_AIR_POSE), without the
# game: in the air the game holds a suit's legs in the pose it draws, and on the pictures it does not draw that suit, a
# cheaper one it never shows; the bridge sends both, and the host's window snapped between them where the guest's held
# the drawn pose (hidden rig, missions 22, 29 and 37, 20/12/2026; the game's own picture at 320x400: one pose held until
# it lands). A suit flies at 1.6 u/s, 2 units over flat ground; packets every 33 ms carry the game's two still air poses
# as its memory does: the drawn one (ankles 0.103 apart) for 0.6 s, then the undrawn one (0.047) for 0.6 s, and so on.
#  1. the host's window leaves both out after the hold after each switch (STUCK_HOLD_MS), as the guest's does;
#  2. on the ground it takes every pose (the host's window), and with TN_AIR_POSE=0 (old way) in the air too.
# The host's run "on" takes the viewer's own setting: with TN_AIR_POSE=0 (the fix off) checks 1 fail.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_air_pose.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# a pose of the bridge: only the ankles (2-3) and knees (4-5) matter here
func _pose(ank: float, kne: float) -> Array:
	var p := []
	for i in 16:
		p.append(Vector3.ZERO)
	p[2] = Vector3(-ank / 2.0, 0.0, 0.0)
	p[3] = Vector3(ank / 2.0, 0.0, 0.0)
	p[4] = Vector3(-kne / 2.0, 0.15, 0.0)
	p[5] = Vector3(kne / 2.0, 0.15, 0.0)
	return p


func _flat_map() -> Dictionary:
	var h := PackedFloat32Array()
	h.resize(9)
	h.fill(-60.0)
	return {"detail": {"n": 3, "h": h}, "outer": {}}


# one run: the guest's window or the host's, height over the ground, the old way (TN_AIR_POSE=0) or the viewer's own
# setting; returns [poses taken, poses left out] after the first 0.4 s
func _run(guest: bool, up: float, old := false) -> Vector2i:
	var v = Viewer.new()
	v.guest_win = guest
	v.unit_lead = true
	if old:
		v.air_pose = false
	v.current = {"map": _flat_map()}
	v.clock_stop = 1000
	var n := Node3D.new()
	root.add_child(n)
	var taken := 0
	var out := 0
	for k in 120:                                   # 4 s, a packet every 33 ms
		var now := 1000 + k * 33
		v.clock_stop = now
		var x := 1.0 + 1.6 * now / 1000.0
		n.position = Vector3(x, -60.0 + up, 1.0)
		n.set_meta("pkt", Vector2(x, 1.0))
		n.set_meta("ez", -60.0 + up)
		v._note_move(n, Vector2(x, 1.0))
		var drawn := (k / 18) % 2 == 0
		var j := _pose(0.1033, 0.1088) if drawn else _pose(0.0466, 0.0546)
		var stuck: bool = v._pose_stuck(n, j, now)
		if k >= 12:
			if stuck:
				out += 1
			else:
				taken += 1
	n.free()
	v.free()
	return Vector2i(taken, out)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	if OS.get_environment("TN_AIR_POSE") == "0":
		print("(TN_AIR_POSE=0: the host's air pose off, its checks must fail)")
	var g_air := _run(true, 2.0)
	var h_air := _run(false, 2.0)
	var h_gnd := _run(false, 0.0)
	var h_old := _run(false, 2.0, true)
	var g_gnd := _run(true, 0.0)
	print("taken / left out: guest in the air ", g_air, ", host in the air ", h_air, ", host on the ground ", h_gnd,
			", host in the air the old way ", h_old, ", guest on the ground ", g_gnd)
	_check(h_air.y > 0 and h_air.x <= g_air.x + 2, "host's window in the air: the still poses left out as in the guest's (%s vs %s)" % [h_air, g_air])
	_check(absi(h_air.x - g_air.x) <= 2 and absi(h_air.y - g_air.y) <= 2, "host = guest in the air")
	# each switch between the two still poses is taken for the hold (200 ms = 6 packets), then left out
	_check(h_air.x >= 6 and h_air.x <= 6 * 7 + 2, "host: only the hold after each switch is taken (%d)" % h_air.x)
	_check(h_gnd.y == 0, "host's window on the ground: every pose taken (%s)" % h_gnd)
	_check(h_old.y == 0, "the old way (TN_AIR_POSE=0): the host's window takes every pose as before (%s)" % h_old)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

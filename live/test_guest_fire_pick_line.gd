# Test of the co-op guest's pick (coop_fire_pick.gd pick, 14/12/2026), without the game: with nothing under his
# crosshair (kind 0) the 3 floats are now his crosshair's line (the game's x, y, z: the viewer's x, z, y), of length 1,
# for the bridge to aim along (coop_aim.py from_pick, test_coop_aim_line.py); the ground under it is still kind 2 with
# its point; and each pick leaves how far it met something (aim_dist, aim_t) for his own shot's flash
# (coop_motion.gd _own_aim). A flat ground at height 0, no unit, his eye 10 units up.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_guest_fire_pick_line.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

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
		done = true


func _process(_delta: float) -> bool:
	if not done:
		done = true
		_all()
	return false


static func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s


func _all() -> void:
	var h := PackedFloat32Array()
	h.resize(4)
	var vp: Node3D = _script("extends Node3D\nvar current := {}\nvar live_ents := {}\nvar live_player := -1\n" +
			"var look_dn = null\nvar live := false\nvar pitch := 0.0\nvar yaw := 0.0\nvar camera: Camera3D\n").new()
	vp.current = {"map": {"detail": {"n": 2, "h": h}, "outer": {}}}
	vp.camera = Camera3D.new()
	vp.add_child(vp.camera)
	var hud: Node = _script("extends Node\nvar state := 0\nvar entity := 0\nfunc _drawn(_i): return null\n").new()
	vp.add_child(hud)
	var fp = load("res://scripts/coop_fire_pick.gd").new()
	fp.hud = hud
	fp.on = false                                       # (no sending: _process does nothing without his fire anyway)
	hud.add_child(fp)
	root.add_child(vp)
	vp.camera.position = Vector3(200.0, 10.0, 200.0)

	for c in [[0.3, 0.1], [-2.0, 0.25], [1.2, 0.0]]:
		vp.yaw = c[0]
		vp.pitch = c[1]
		var pk: PackedByteArray = fp.pick()
		var dir: Vector3 = Basis.from_euler(Vector3(c[1], c[0], 0.0)) * Vector3(0.0, 0.0, -1.0)
		var got := Vector3(pk.decode_float(3), pk.decode_float(7), pk.decode_float(11))
		var want := Vector3(dir.x, dir.z, dir.y)
		_check(pk[0] == 0 and got.distance_to(want) < 1e-5 and absf(got.length() - 1.0) < 1e-5,
				"yaw %.1f pitch %.2f, nothing under it: kind 0 with his line %s" % [c[0], c[1], got])
		_check(absf(float(fp.aim_dist) - fp.REACH) < 1e-3 and Time.get_ticks_msec() - int(fp.aim_t) < 1000,
				"... and its distance: his reach, %.0f" % fp.aim_dist)

	vp.yaw = 0.5
	vp.pitch = -0.5                                     # (the ground 10 units below: 10 / sin(0.5) along his line)
	var pk: PackedByteArray = fp.pick()
	var gd := 10.0 / sin(0.5)
	_check(pk[0] == 2 and absf(pk.decode_float(11)) < 0.05, "looking down: kind 2, the ground point (z %.3f)" % pk.decode_float(11))
	_check(absf(float(fp.aim_dist) - gd) < 0.05, "... its distance %.2f (the ground at %.2f)" % [fp.aim_dist, gd])

	vp.queue_free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

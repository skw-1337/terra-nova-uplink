# Test of the co-op guest's own gun piece on his screen (coop_motion.gd gun_beam, TN_COOP_GUN_PIN), without the game.
# The bridge adds the piece from his gun of the moment the cave fired (coop_gun_flash.py: 0.04 forward of that eye,
# 0.12 to the game's (sin h, -cos h) side for GUN_ID + 1, level), and his window gets it with a view of a picture or
# more later. He jumps (4 units/s up) or runs aside, the view LAG ms after the shot:
#  - pinned: its gun end drawn at his gun in his camera's frame (0.12 aside, 0.01 up, 0.04 forward), whatever the
#    view; on the side the bridge chose (the viewer's yaw from the game's heading, viewer.gd _cam_target);
#  - not pinned (TN_COOP_GUN_PIN=0): with the bridge's gun end of now (below), at his gun as well;
#  - (13/12 review) the packet's gun end is now his gun at his eye of NOW (coop_gun_flash.py GUN_NOW): with his camera
#    at that eye, the pinned gun end is exactly where the host's window draws it (the packet's), the piece's numbers
#    read from coop_gun_flash.py itself (GUN_F, GUN_SIDE, GUN_UP), not copied here; the Python test
#    (test_coop_gun_flash.py) checks the bridge's real output against GUN_AT the other way round.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_guest_gun_pin.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

var GUN_F := -1.0                          # (coop_gun_flash.py's, read in _all)
var SIDE := -1.0
var GUN_UP := -1.0
const LAG := 0.06                          # s: the view after the shot
var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


var done := false


func _initialize() -> void:
	if TestGuard.stop(self):
		done = true


func _process(_delta: float) -> bool:
	if not done:
		done = true
		_all()
	return false


static func _w(g: Vector3) -> Vector3:      # the game's (x, y, z) in the viewer's world (viewer.gd 'BEAM': x, z, y)
	return Vector3(g.x, g.z, g.y)


# the gun piece as coop_gun_flash.py adds it (GUN_NOW): the chain fired from eye (heading h), his eye now_eye, side 1
# or 2: [gun end (his gun of now), near end (the chain's)] (game)
func _piece(eye: Vector3, now_eye: Vector3, h: float, side: int) -> Array:
	var f := Vector3(cos(h), sin(h), 0.0)
	var r := Vector3(sin(h), -cos(h), 0.0) * (1.0 if side == 1 else -1.0)
	return [now_eye + f * GUN_F + r * SIDE + Vector3(0.0, 0.0, GUN_UP), eye + f * 1.0 + r * SIDE]


# a number of coop_gun_flash.py (NAME = x, or NAME, OTHER = x, y)
static func _py(src: String, name: String, k: int = 0) -> float:
	var re := RegEx.new()
	re.compile("(?m)^" + name + "[^=]*= *([-0-9.]+)(?:, *([-0-9.]+))?")
	var m := re.search(src)
	return float(m.get_string(k + 1)) if m != null and m.get_string(k + 1) != "" else -1.0


func _all() -> void:
	var py := FileAccess.get_file_as_string("res://live/coop_gun_flash.py")
	GUN_F = _py(py, "GUN_F")
	SIDE = _py(py, "GUN_SIDE")
	GUN_UP = _py(py, "GUN_SIDE", 1)
	_check(GUN_F > 0.0 and SIDE > 0.0 and GUN_UP >= 0.0, "coop_gun_flash.py: its gun forward %.2f, aside %.2f, up %.2f" % [GUN_F, SIDE, GUN_UP])
	var v = load("res://scripts/viewer.gd").new()
	v.guest_win = true
	v.camera = Camera3D.new()
	v.world = Node3D.new()
	root.add_child(v.camera)
	root.add_child(v.world)
	var m = load("res://scripts/coop_motion.gd").new()
	m.v = v
	v.coop_motion = m
	var eye := Vector3(100.0, 120.0, 10.0)   # game
	for move in [["jump", Vector3(0.0, 0.0, 4.0)], ["run aside", Vector3(0.0, 5.0, 0.0)], ["standing", Vector3.ZERO]]:
		for h in [0.0, 0.7, 2.0, -2.6]:
			for side in [1, 2]:
				var now_eye: Vector3 = eye + (move[1] as Vector3) * LAG
				var b: Array = _piece(eye, now_eye, h, side)
				var yaw := atan2(-cos(h), -sin(h))   # (viewer.gd _cam_target)
				v.cam_to = [_w(now_eye), yaw, 0.0]
				v.yaw = yaw
				v.pitch = 0.0
				v.camera.position = _w(now_eye)
				var res := {}
				for pin in [true, false]:
					m.gun_pin = pin
					m.guns.clear()
					m.gun_beam(-1, [_w(b[0]), _w(b[1]), 0x28], side)
					res[pin] = m.guns[-1][0]
				var tag := "%s, heading %.1f, side %d" % [move[0], h, side]
				var want := Vector3(SIDE * (-1.0 if side == 1 else 1.0), 0.01, -GUN_F)
				_check((res[true] as Vector3).distance_to(want) < 1e-5, "%s: pinned at his gun in his camera's frame" % tag)
				var off: float = (res[false] as Vector3).distance_to(want)
				_check(off < 1e-4, "%s: not pinned, the packet's gun end is at his gun too now (off %.5f)" % [tag, off])
				# his camera at his eye of now: the pinned gun end in the world against the packet's (the host's window)
				var cam := Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), _w(now_eye))
				var d := (cam * (res[true] as Vector3)).distance_to(_w(b[0]))
				_check(d < 1e-4, "%s: where the host's window draws it (%.5f)" % [tag, d])
	m.gun_pin = true
	m.guns.clear()
	m.gun_beam(-1, [_w(eye), _w(eye + Vector3(1, 0, 0)), 0x28])
	_check((m.guns[-1][0] as Vector3).is_equal_approx(m._view_xf().affine_inverse() * _w(eye)),
			"a beam with no side (the host's, watched: _beam_follow): not pinned")
	v.camera.queue_free()
	v.world.queue_free()
	v.free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

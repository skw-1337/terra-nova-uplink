# Offline test of the far-render fixes (branch far-render), without the game, the bridge or a window.
#  1. Far suits in full (viewer.gd _far_simple / far_simple_size, TN_FAR_POSE): a suit walking away from the game's
#     player and back, its distance wobbling as a bob would, goes on its own steps once the game would draw it simplified
#     (under 16 of its pixels) and never misses one, and flips twice only; the game's walk (suit_gait.gd) at detail 99
#     solves the knees and swings the arms where detail 14 (the game's far pose) leaves them half way and hanging.
#  2. Sprites from high up (steep_face.gdshaderinc, TN_STEEP_SPRITES): the shaders compile (Godot's own parser, the
#     dummy renderer), and the include's math, ported here line for line: up to 45 degrees down nothing changes; looking
#     straight down a plant shows nearly its whole height (it was a line), never flat on the ground, without a jump on
#     the way; an effect's middle comes over its foot, the same size on the screen, and it stands with the world when
#     the camera rolls.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_far_render.gd
extends SceneTree

const Viewer = preload("res://scripts/viewer.gd")
const SuitGait = preload("res://scripts/suit_gait.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok:   ", what)


func _init() -> void:
	_test_far_switch()
	_test_far_pose()
	_test_steep_compile()
	_test_steep_sprite()
	_test_steep_effect()
	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)


# 1a. the switch: lod 272 (TN+ 848 x 480), a suit 0.18 + 0.32 tall
func _test_far_switch() -> void:
	var lod := 272.0
	var hgt := 0.5
	var held := false
	var flips := 0
	var missed := 0
	var near_own := 0
	var n := 2000
	for i in n + 1:
		var u := float(i) / n
		var base := 5.0 + 7.0 * (1.0 - absf(2.0 * u - 1.0))          # 5 -> 12 -> 5 units
		var dist := base + 0.3 * sin(float(i) * 0.7)                  # the bob, the game's own detail 4 a second
		var on := Viewer.far_simple_size(lod, hgt, dist, held)
		if on != held:
			flips += 1
		held = on
		if roundi(lod * hgt / dist) < 16 and not on:
			missed += 1                                              # (the game draws it simplified: must be ours)
		if dist < 6.5 and on:
			near_own += 1
	_check(missed == 0, "no suit the game draws simplified is left on its pose (missed %d)" % missed)
	_check(flips == 2, "two flips only on the way out and back, through a 0.3 unit wobble (%d)" % flips)
	_check(near_own == 0, "near suits (under 6.5 units) keep the game's own pose (%d frames)" % near_own)
	# a smaller lod (the game's 320 x 200: 102 pixels at 1 unit): the cutoff comes nearer, at ~3.2 units
	_check(Viewer.far_simple_size(102.0, hgt, 3.5, false) and not Viewer.far_simple_size(102.0, hgt, 2.5, false),
			"the cutoff follows the game's screen (lod 102: own steps from ~2.8 units)")


# 1b. the game's walk ported: a suit walking 1 unit a second, seen at detail 14 (the game's far pose) and 99 (all)
func _walk(detail: int) -> Dictionary:
	var sg := SuitGait.new()
	sg.ground = func(_x: float, _y: float) -> float: return 0.0
	sg.glances = false
	sg.detail = detail
	var knee_off := 0.0
	var hand_lo := 1e9
	var hand_hi := -1e9
	var t := 0.0
	var dt := 1.0 / 60.0
	for i in 180:
		t += dt
		var x := t * 1.0
		sg.step(x, 0.0, sg.zoff, 0.0, dt, t, 0.9, 0.0, 0, Vector2(1.0, 0.0))
		sg.pose()
		if i < 60:
			continue
		for leg in 2:
			var mid: Vector3 = ((sg.J[6 + leg] as Vector3) + (sg.J[2 + leg] as Vector3)) * 0.5
			knee_off = maxf(knee_off, (sg.J[4 + leg] as Vector3).distance_to(mid))
		var hx: float = (sg.J[14] as Vector3).x - x                   # the left hand ahead of the body
		hand_lo = minf(hand_lo, hx)
		hand_hi = maxf(hand_hi, hx)
	return {"knee": knee_off, "swing": hand_hi - hand_lo}


func _test_far_pose() -> void:
	var far := _walk(14)
	var full := _walk(99)
	print("      detail 14: knee off the hip-ankle middle %.4f, hand swing %.4f" % [far["knee"], far["swing"]])
	print("      detail 99: knee off the hip-ankle middle %.4f, hand swing %.4f" % [full["knee"], full["swing"]])
	_check(far["knee"] < 0.002, "detail 14 (the game's far pose): knees half way, legs straight")
	_check(full["knee"] > 0.01, "detail 99 (far suits now): the knees bend")
	_check(full["swing"] > far["swing"] + 0.01, "detail 99: the arms swing with the steps")


# 2. ---------------------------------------------------------------------------------------------------------------
# steep_face.gdshaderinc, ported (keep in step with it)
const STEEP_FROM := 0.8
const STEEP_FULL := 1.2
const STEEP_MAX := 1.31


static func _cam(pitch_down: float, yaw: float, roll := 0.0) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-pitch_down, yaw, roll)), Vector3(0.0, 5.0, 0.0))


static func _steep_w(p: float, on: bool) -> float:
	return (1.0 if on else 0.0) * smoothstep(STEEP_FROM, STEEP_FULL, p)


static func _steep_basis(cam: Transform3D, on: bool) -> Basis:
	var up := Vector3.UP
	var r := up.cross(cam.basis.z)
	if not on:
		return Basis(r.normalized(), up, cam.basis.x.cross(up).normalized())
	var k := 1.0 - smoothstep(0.0, 0.3, r.length())
	r = (r + k * 0.05 * Vector3(cam.basis.x.x, 0.0, cam.basis.x.z) + Vector3(1e-7, 0.0, 0.0)).normalized()
	var f := up.cross(r)
	var p := asin(clampf(cam.basis.z.y, -1.0, 1.0))
	var t := minf(p, STEEP_MAX) * _steep_w(p, on)
	var u := cos(t) * up + sin(t) * f
	return Basis(r, u, r.cross(u))


static func _steep_effect(o: Vector3, xy: Vector2, mid: float, cam: Transform3D, on: bool) -> Vector3:
	if not on:
		return o + Vector3(xy.x, xy.y, 0.0)
	var view := cam.affine_inverse()
	var u := view.basis * _steep_basis(cam, on).y
	var d := Vector2(u.x, u.y).normalized() if Vector2(u.x, u.y).length() > 1e-5 else Vector2(0.0, 1.0)
	var ud := Vector3(d.x, d.y, 0.0)
	var rd := Vector3(d.y, -d.x, 0.0)
	var s := ud.lerp(view.basis * Vector3.UP, _steep_w(asin(clampf(cam.basis.z.y, -1.0, 1.0)), on))
	return o + rd * xy.x + ud * (xy.y - mid) + s * mid


# a point of the world on the screen (a 1:1 frustum: x, y over the depth)
static func _screen(cam: Transform3D, w: Vector3) -> Vector2:
	var v := cam.affine_inverse() * w
	return Vector2(v.x, v.y) / maxf(-v.z, 1e-4)


static func _screen_v(v: Vector3) -> Vector2:
	return Vector2(v.x, v.y) / maxf(-v.z, 1e-4)


func _test_steep_compile() -> void:
	for path in ["res://sprite.gdshader", "res://anim.gdshader", "res://anim_soft.gdshader"]:
		var sh: Shader = load(path)
		var names := []
		for u in sh.get_shader_uniform_list():
			names.append(u["name"])
		var want := "mid_y" if path.contains("anim") else "tex"
		_check(names.has(want), "%s compiles with the include (%d uniforms)" % [path.get_file(), names.size()])


# a plant 1 unit tall, 6 units ahead and below the eye along the view
func _plant_size(pitch: float, on: bool) -> Dictionary:
	var cam := _cam(pitch, 0.3)
	var foot := cam.origin - cam.basis.z * 6.0
	var b := _steep_basis(cam, on)
	var top := foot + b.y * 1.0
	var a := _screen(cam, foot)
	var c := _screen(cam, top)
	return {"h": a.distance_to(c) * 6.0, "up": b.y, "b": b}   # (x the distance: its height in units as seen)


func _test_steep_sprite() -> void:
	var same := true
	for i in 46:
		var p := deg_to_rad(float(i))
		for roll in [0.0, 0.4]:
			var cam := _cam(p, 1.1, roll)
			var a := _steep_basis(cam, true)
			var o := _steep_basis(cam, false)
			if not (a.x.is_equal_approx(o.x) and a.y.is_equal_approx(o.y)):
				same = false
	_check(same, "0 to 45 degrees down (the game's own range), rolled or not: the plants as before")
	var down_on: Dictionary = _plant_size(deg_to_rad(88.0), true)
	var down_off: Dictionary = _plant_size(deg_to_rad(88.0), false)
	var level: Dictionary = _plant_size(0.0, true)
	print("      a 1 unit plant seen 88 degrees down: %.2f of its height (before: %.2f; level: %.2f)" % [
			down_on["h"], down_off["h"], level["h"]])
	_check(down_off["h"] < 0.1, "before: a thin line from overhead")
	_check(down_on["h"] > 0.9, "now: nearly its whole height from overhead")
	var lowest := 1.0
	var jump := 0.0
	var prev: Vector3 = _plant_size(0.0, true)["up"]
	for i in range(1, 901):
		var u: Vector3 = _plant_size(deg_to_rad(i * 0.1), true)["up"]
		lowest = minf(lowest, u.y)
		jump = maxf(jump, u.distance_to(prev))
		prev = u
	_check(lowest > 0.25, "never flat on the ground (its top at least %.2f of its height up)" % lowest)
	_check(jump < 0.01, "no jump from 0 to 90 degrees down (at most %.4f a tenth of a degree)" % jump)
	var cam := _cam(PI / 2.0, 0.7)
	var b := _steep_basis(cam, true)
	_check(is_finite(b.x.x) and absf(b.x.length() - 1.0) < 1e-4, "straight down: its axes still defined")


func _test_steep_effect() -> void:
	var mid := 0.4                                   # a fireball 0.8 tall on its foot
	var same := true
	for i in 46:
		var cam := _cam(deg_to_rad(float(i)), 0.2)
		var o := Vector3(0.3, -1.0, -6.0)
		for c in [Vector2(-0.4, 0.0), Vector2(0.4, 0.8)]:
			if not _steep_effect(o, c, mid, cam, true).is_equal_approx(_steep_effect(o, c, mid, cam, false)):
				same = false
	_check(same, "0 to 45 degrees down, no roll: the effects as before")
	var cam := _cam(deg_to_rad(89.0), 0.2)
	var o := cam.affine_inverse() * (cam.origin - cam.basis.z * 6.0)      # its foot in the view
	var mid_on := _screen_v(_steep_effect(o, Vector2(0.0, mid), mid, cam, true))
	var mid_off := _screen_v(_steep_effect(o, Vector2(0.0, mid), mid, cam, false))
	var foot := _screen_v(o)
	var tall_on := _screen_v(_steep_effect(o, Vector2(0.0, 0.8), mid, cam, true)).distance_to(
			_screen_v(_steep_effect(o, Vector2(0.0, 0.0), mid, cam, true)))
	var tall_off := _screen_v(_steep_effect(o, Vector2(0.0, 0.8), mid, cam, false)).distance_to(foot)
	print("      89 degrees down: its middle %.3f from its foot on the screen (before %.3f), %.3f tall (before %.3f)" % [
			mid_on.distance_to(foot), mid_off.distance_to(foot), tall_on, tall_off])
	_check(mid_on.distance_to(foot) < 0.1 * mid_off.distance_to(foot), "from overhead its middle is over its foot")
	_check(absf(tall_on - tall_off) < 0.08 * tall_off, "the same size on the screen")
	# rolled 30 degrees, level: its height along the world's vertical on the screen, not the screen's
	var rc := _cam(0.0, 0.0, deg_to_rad(30.0))
	var ro := rc.affine_inverse() * Vector3(0.0, 5.0, -6.0)
	var dir := _screen_v(_steep_effect(ro, Vector2(0.0, 0.8), mid, rc, true)) - _screen_v(_steep_effect(ro, Vector2.ZERO, mid, rc, true))
	var world := _screen(rc, Vector3(0.0, 5.8, -6.0)) - _screen(rc, Vector3(0.0, 5.0, -6.0))
	_check(dir.normalized().dot(world.normalized()) > 0.999, "rolled: upright with the world, not with the screen")

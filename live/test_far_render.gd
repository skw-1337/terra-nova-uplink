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
#  3. The camera rolled (TN_ROLL_HORIZON): the sky's haze rows (viewer.gd sky_row_axes) are level, the horizon at one
#     row from end to end; water.gdshader compiles, and its mirror (horizon_line, to_horizon / from_horizon, ported)
#     puts a far hill's reflection where the hill mirrored about the horizon's line is, rolled as well as level.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_far_render.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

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
	if TestGuard.stop(self):
		return
	_test_far_switch()
	_test_far_pose()
	_test_steep_compile()
	_test_steep_sprite()
	_test_steep_effect()
	_test_roll_sky()
	_test_roll_water()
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


# 3. ---------------------------------------------------------------------------------------------------------------
func _test_roll_sky() -> void:
	var level := Basis.from_euler(Vector3(-0.2, 0.9, 0.0))
	var rows := Viewer.sky_row_axes(level, true)
	_check(rows.x.is_equal_approx(level.x) and rows.y.is_equal_approx(level.y), "no roll: the sky's rows as before")
	var rolled := Basis.from_euler(Vector3(-0.2, 0.9, deg_to_rad(25.0)))
	var on := Viewer.sky_row_axes(rolled, true)
	var off := Viewer.sky_row_axes(rolled, false)
	# two points of the horizon, left and right of the view: their row (up over ahead, as ceiling_r takes it)
	var f := -rolled.z
	var hf := Vector3(f.x, 0.0, f.z).normalized()
	var side := hf.cross(Vector3.UP).normalized()
	var spread := []
	for ax in [on, off]:
		var a := []
		for sgn in [-1.0, 1.0]:
			var d: Vector3 = (hf + sgn * 0.5 * side).normalized()
			a.append(d.dot(ax.y) / d.dot(-ax.z))
		spread.append(absf(a[1] - a[0]))
	print("      rolled 25 degrees: the horizon's row from left to right differs by %.4f (before %.4f)" % [spread[0], spread[1]])
	_check(spread[0] < 1e-4, "rolled: the horizon on one row of the sky's haze (level bands)")
	_check(spread[1] > 0.1, "before: the bands slanted across the horizon")
	var up := Viewer.sky_row_axes(Basis.from_euler(Vector3(PI / 2.0, 0.3, 0.4)), true)
	_check(is_finite(up.x.x), "straight up: its rows still defined")


# water.gdshader's horizon, ported (keep in step with it). Pixels as FRAGCOORD: x right, y down the rows.
const VP := Vector2(1280.0, 720.0)


static func _px(proj: Projection, view: Transform3D, w: Vector4) -> Vector2:
	var v := view * Vector3(w.x, w.y, w.z) if w.w > 0.5 else view.basis * Vector3(w.x, w.y, w.z)
	var hp := proj * Vector4(v.x, v.y, v.z, w.w)
	return Vector2(0.5 + 0.5 * hp.x / hp.w, 0.5 - 0.5 * hp.y / hp.w) * VP


static func _horizon(cam: Transform3D, proj: Projection, on: bool) -> Array:
	var view := cam.affine_inverse()
	var fwd := -cam.basis.z
	var hd := (Vector3(fwd.x, 0.0, fwd.z) + Vector3(1e-6, 0.0, 0.0)).normalized()
	var p0 := _px(proj, view, Vector4(hd.x, hd.y, hd.z, 0.0))
	var dir := Vector2(1.0, 0.0)
	if on:
		var rt := hd.cross(Vector3.UP).normalized()
		var q := (hd + 0.2 * rt).normalized()
		var e := _px(proj, view, Vector4(q.x, q.y, q.z, 0.0)) - p0
		dir = e.normalized() if e.length() > 1e-3 else dir
	return [p0, dir]


static func _to_h(p: Vector2, p0: Vector2, dir: Vector2) -> Vector2:
	var q := p - p0
	return p0 + Vector2(q.dot(dir), q.dot(Vector2(-dir.y, dir.x)))


static func _from_h(p: Vector2, p0: Vector2, dir: Vector2) -> Vector2:
	var q := p - p0
	return p0 + dir * q.x + Vector2(-dir.y, dir.x) * q.y


# where the screen's mirror reads for the water at the reflection of hill (the hill mirrored in the water's plane y 0)
func _mirror_err(roll: float, on: bool) -> float:
	var cam := Transform3D(Basis.from_euler(Vector3(-0.08, 0.4, roll)), Vector3(0.0, 0.6, 0.0))
	var proj := Projection.create_perspective(70.0, VP.x / VP.y, 0.05, 4000.0)
	var view := cam.affine_inverse()
	var hz := _horizon(cam, proj, on)
	var worst := 0.0
	for k in 5:
		var hill := cam.origin + (-cam.basis.z * Vector3(1, 0, 1)).normalized().rotated(Vector3.UP, (k - 2) * 0.25) * 900.0
		hill.y = 25.0
		var refl := Vector3(hill.x, -hill.y, hill.z)
		var fh := _to_h(_px(proj, view, Vector4(refl.x, refl.y, refl.z, 1.0)), hz[0], hz[1])
		var src := _from_h(Vector2(fh.x, 2.0 * (hz[0] as Vector2).y - fh.y), hz[0], hz[1])
		worst = maxf(worst, src.distance_to(_px(proj, view, Vector4(hill.x, hill.y, hill.z, 1.0))))
	return worst


func _test_roll_water() -> void:
	var sh: Shader = load("res://water.gdshader")
	var names := []
	for u in sh.get_shader_uniform_list():
		names.append(u["name"])
	_check(names.has("view_rows"), "water.gdshader compiles (%d uniforms)" % names.size())
	var level_on := _mirror_err(0.0, true)
	var level_off := _mirror_err(0.0, false)
	var roll_on := _mirror_err(deg_to_rad(20.0), true)
	var roll_off := _mirror_err(deg_to_rad(20.0), false)
	print("      a far hill's reflection off the hill mirrored about the horizon, pixels of 720: level %.2f (before %.2f), rolled 20 degrees %.2f (before %.2f)" % [
			level_on, level_off, roll_on, roll_off])
	_check(absf(level_on - level_off) < 0.01, "no roll: the water's mirror as before")
	_check(roll_on < 3.0, "rolled: the hills mirrored about the horizon's own line")
	_check(roll_off > 30.0, "before: mirrored about a screen row, far off when rolled")

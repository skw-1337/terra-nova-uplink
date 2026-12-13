# Offline test of the far-render fixes (branch far-render), without the game, the bridge or a window.
#  1. Far suits in full (viewer.gd _far_simple / far_simple_size, TN_FAR_POSE): a suit walking away from the game's
#     player and back, its distance wobbling as a bob would, goes on its own steps once the game would draw it simplified
#     (under 16 of its pixels) and never misses one, and flips twice only; the game's walk (suit_gait.gd) at detail 99
#     solves the knees and swings the arms where detail 14 (the game's far pose) leaves them half way and hanging.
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

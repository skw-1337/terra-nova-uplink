# Test of viewer.gd _menu_is_game3d (bc22805, bounded by the sweep of 14/12/2026), solo and co-op alike: a picture of
# the game's screen not at its screen size is cut to black only for a short time, never for good.
#  1. 640 x 480 frame still (the bridge's 'MOD' late), a 320 x 200 picture: black just after it took that size, shown
#     once MENU_STALE_MS went by with no cockpit picture.
#  2. a still screen (the game's own menu entered from play) that came within 400 ms of the last cockpit picture: black
#     at first, shown once no cockpit picture came for MENU_GAME3D_HOLD_MS, even with no new picture of it.
#  3. as before: cockpit pictures still flowing -> black; the game's screen size or 320 x 400 (fail_box) -> shown.
# The viewer node is never put in the tree (no _ready, no window, no port, no file).
#   godot --headless --path . --script res://live/test_menu_game3d.gd
extends SceneTree

const Viewer = preload("res://scripts/viewer.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("  ok    " if ok else "  FAIL  ") + what)


func _initialize() -> void:
	var v = Viewer.new()
	var now := Time.get_ticks_msec()
	var small := Image.create(320, 200, false, Image.FORMAT_RGB8)

	# 1. the 640 x 480 rule
	v.menu_img = small
	v.menu_frame = Vector2i(640, 480)
	v.hud_t = now - 100000
	v.menu_img_t = now
	v.menu_size_t = now
	_check(v._menu_is_game3d(), "640 x 480 frame, 320 x 200 picture just come: black (the 'MOD' may be late)")
	v.menu_size_t = now - v.MENU_STALE_MS - 50
	v.menu_img_t = now - 20                                 # (resent since: the same size)
	_check(not v._menu_is_game3d(), "640 x 480 frame, the 320 x 200 picture there for > MENU_STALE_MS: shown")
	v.hud_t = now - 50
	_check(v._menu_is_game3d(), "... but cockpit pictures still flowing: black")

	# 2. a still screen entered from play
	v.menu_frame = Vector2i(320, 200)
	v.menu_img = Image.create(640, 360, false, Image.FORMAT_RGB8)    # (the bridge's half-window grab)
	v.menu_size_t = now - 5000
	v.hud_t = now - 10
	v.menu_img_t = now - 5
	_check(v._menu_is_game3d(), "still screen just after a cockpit picture: black")
	v.hud_t = now - 600
	v.menu_img_t = now - 590
	_check(v._menu_is_game3d(), "still screen, came with the cockpit pictures, 600 ms ago: black yet")
	v.hud_t = now - v.MENU_GAME3D_HOLD_MS - 50
	v.menu_img_t = v.hud_t + 10
	_check(not v._menu_is_game3d(), "still screen, no new picture of it, no cockpit picture for > MENU_GAME3D_HOLD_MS: shown")
	v.menu_img_t = now - 10
	_check(not v._menu_is_game3d(), "a later picture of it (no cockpit picture since): shown")

	# 3. as before
	v.menu_img = Image.create(320, 200, false, Image.FORMAT_RGB8)
	v.menu_frame = Vector2i(320, 200)
	v.hud_t = now
	_check(not v._menu_is_game3d(), "picture at the game's screen size: shown")
	v.menu_img = Image.create(320, 400, false, Image.FORMAT_RGB8)
	v.menu_frame = Vector2i(640, 480)
	v.menu_size_t = now
	_check(not v._menu_is_game3d(), "320 x 400 (fail_box): shown")
	v.menu_img = null
	_check(not v._menu_is_game3d(), "no picture: not cut")

	v.free()
	print("%d / %d checks pass" % [checks - fails, checks])
	quit(1 if fails else 0)

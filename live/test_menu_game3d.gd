# Test of viewer.gd _menu_is_game3d (bc22805, bounded by the sweep of 14/12/2026), solo and co-op alike: a picture of
# the game's screen not at its screen size is cut to black only for a short time, never for good.
#  1. 640 x 480 frame still (the bridge's 'MOD' late), a 320 x 200 picture: black just after it took that size, shown
#     once MENU_STALE_MS went by with no cockpit picture.
#  2. a still screen (the game's own menu entered from play) that came within 400 ms of the last cockpit picture: black
#     at first, shown once no cockpit picture came for MENU_GAME3D_HOLD_MS, even with no new picture of it.
#  3. as before: cockpit pictures still flowing -> black; the game's screen size or 320 x 400 (fail_box) -> shown.
#  4. a film (demo_tape.py 'TAPE'): the windows divided by its speed (8x: a screen recorded 1 s after the last cockpit
#     picture comes 125 ms after it, shown once the 125 ms hold went by; 0.25x: black for 4 s); after a jump on its time
#     line (its last pictures sent again at once) not cut for MENU_JUMP_MS; no 'MOD' yet since the load (a clip cut
#     mid-menu, or a jump back): the default 640 x 480 frame does not cut; a 'TAPE' handled late is not a jump; the
#     jump's own cockpit picture handled after it does not count; a paused film keeps its answer.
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
	v.menu_mod_seen = true                                  # (a 'MOD' came: see 4 for none)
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

	# 4. a film
	var half := Image.create(640, 360, false, Image.FORMAT_RGB8)
	v.menu_img = half
	v.menu_frame = Vector2i(320, 200)
	v.menu_size_t = now - 5000
	v._tape_note(10.0, false, 8.0)                          # (8x)
	now = Time.get_ticks_msec()
	v.hud_t = now - 200                                     # (1.6 s of the recording ago)
	v.menu_img_t = now - 190
	_check(not v._menu_is_game3d(), "film at 8x: a screen 200 ms after the last cockpit picture (1.6 s recorded): shown")
	v.hud_t = now - 15
	v.menu_img_t = now - 10
	_check(v._menu_is_game3d(), "film at 8x: cockpit pictures still flowing (15 ms, the window 50): black")
	v._tape_note(v.tape_pos, false, 0.25)                   # (0.25x: no jump, the same place)
	_check(v.tape_jump_t < now - 1000, "the speed changed in place: not a jump")
	now = Time.get_ticks_msec()
	v.hud_t = now - 2000                                    # (0.5 s of the recording ago)
	v.menu_img_t = now - 1990
	_check(v._menu_is_game3d(), "film at 0.25x: a screen that came with the cockpit pictures, 2 s ago (0.5 s recorded): black")
	v.hud_t = now - 4100
	v.menu_img_t = now - 4090
	_check(not v._menu_is_game3d(), "film at 0.25x: 4.1 s (1.02 s recorded) with no cockpit picture: shown")
	# a jump on the time line: the last cockpit picture and the screen sent again at once
	v._tape_note(v.tape_pos, false, 1.0)
	v._tape_note(v.tape_pos + 30.0, false, 1.0)             # (TREL +30)
	now = Time.get_ticks_msec()
	_check(now - v.tape_jump_t < 100, "a position 30 s on: a jump")
	v.hud_t = now
	v.menu_img_t = now
	_check(not v._menu_is_game3d(), "just after a jump, the last cockpit picture and the screen together: not cut")
	v.tape_jump_t = now - v.MENU_JUMP_MS - 10
	_check(v._menu_is_game3d(), "MENU_JUMP_MS after the jump, cockpit pictures flowing: black again")
	v._tape_note(v.tape_pos - 20.0, true, 1.0)              # (Home / dragged back, paused)
	_check(Time.get_ticks_msec() - v.tape_jump_t < 100, "a position 20 s back: a jump")
	_check(not v.menu_mod_seen, "... back: the 640 x 480 rule waits for a 'MOD' again")
	# a 'TAPE' handled late (a 1 s frame: the clock went on, the packet carries the older position): never a jump
	v.menu_mod_seen = true
	v.tape_jump_t = -100000
	for spd in [1.0, 8.0]:
		v._tape_note(v.tape_pos, false, spd)
		v.tape_t = Time.get_ticks_msec() - 1000
		v._tape_note(v.tape_pos + 0.1 * spd, false, spd)   # (the next one, 100 ms of the film later)
		_check(v.tape_jump_t == -100000, "a 'TAPE' handled 1 s late at %sx: not a jump" % spd)
	v._tape_note(v.tape_pos + 30.0, false, 8.0)
	_check(Time.get_ticks_msec() - v.tape_jump_t < 100, "... a real jump at 8x (30 s on): still one")
	# the jump's cockpit picture handled after its 'TAPE' (a slow film): not counted once MENU_JUMP_MS went by
	v._tape_note(v.tape_pos, false, 0.25)
	now = Time.get_ticks_msec()
	v.tape_jump_t = now - v.MENU_JUMP_MS - 10
	v.tape_jump_open = true
	v.hud_t = v.tape_jump_t + 5
	v.menu_img_t = v.tape_jump_t + 5
	_check(not v._menu_is_game3d(), "film at 0.25x: the cockpit picture sent again by the jump, none since: shown")
	v.hud_t = Time.get_ticks_msec()
	_check(v._menu_is_game3d(), "... cockpit pictures flowing after it: black")
	# a paused film: its answer stays as it was (no picture comes while paused)
	v._tape_note(v.tape_pos, true, 0.1)
	v.hud_t = Time.get_ticks_msec() - 60000
	v.menu_img_t = v.hud_t
	_check(v._menu_is_game3d(), "paused at 0.1x: black as it was, however long the pause")
	v._tape_note(v.tape_pos, false, 0.1)
	_check(not v._menu_is_game3d(), "... played again: 60 s with no cockpit picture, shown")
	v.tape_t = Time.get_ticks_msec() - 5000                 # (the film closed: no more 'TAPE')
	_check(is_equal_approx(v._menu_time_k(), 1.0), "no 'TAPE' for 5 s: the real clock again")
	# a clip cut mid-menu: pictures, no 'MOD' since the load
	var w = Viewer.new()
	w.menu_img = small
	now = Time.get_ticks_msec()
	w.menu_size_t = now
	w.menu_img_t = now
	_check(w.menu_frame == Vector2i(640, 480) and not w._menu_is_game3d(), "no 'MOD' yet (640 x 480 the default): a 320 x 200 picture not cut")
	w.menu_mod_seen = true
	_check(w._menu_is_game3d(), "... the same once a 'MOD' said 640 x 480: black (the rule of 1)")
	w.free()

	v.free()
	print("%d / %d checks pass" % [checks - fails, checks])
	quit(1 if fails else 0)

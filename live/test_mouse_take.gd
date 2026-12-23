# Offline test of who gets the mouse as a mission starts (22/12/2026): Uplink's window in front takes it; behind another
# window it does not (Windows would lock the cursor in it, wherever the player is), it is owed until he comes back, by
# Alt+Tab or with a click, which only takes it. Also the game's big map closing, and Uplink's own menu open meanwhile.
# The viewer's own code runs here with its mouse mode kept in the engine (a headless Godot has no mouse), its window's
# focus and its buttons given by the test, its sends kept (no port), its scene not made.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_mouse_take.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const CAPTURED := Input.MOUSE_MODE_CAPTURED
const VISIBLE := Input.MOUSE_MODE_VISIBLE

var fails := 0
var checks := 0


func check(what: String, ok: bool) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok    " if ok else "FAIL  ") + what)


# viewer.gd with its mouse mode in Engine's meta and the lines below in place of what needs a window
func _viewer() -> Node:
	var src := FileAccess.get_file_as_string("res://scripts/viewer.gd").replace("\r\n", "\n")
	var w := RegEx.create_from_string("(?m)\\bInput\\.mouse_mode = ([^#\\n]*?)([ \\t]*#[^\\n]*)?$")
	src = w.sub(src, "Engine.set_meta(\"tmouse\", $1)$2", true)
	src = src.replace("Input.mouse_mode", "int(Engine.get_meta(\"tmouse\", 0))")
	for f in [["_ready() -> void", "pass"], ["_process(delta: float) -> void", "pass"],
			["_play_send(bytes: PackedByteArray) -> void", "sent.append(bytes)"],
			["_window_front() -> bool", "return t_front"], ["_mouse_held() -> bool", "return t_held"]]:
		var head := "\nfunc %s:\n" % f[0]
		if src.count(head) != 1:
			check("the viewer still has %s" % f[0], false)
			return null
		src = src.replace(head, head + "\t%s\n\nfunc _real%s:\n" % [f[1], f[0]])
	src += "\nvar sent: Array = []\nvar t_front := true\nvar t_held := false\n"
	var s := GDScript.new()
	s.source_code = src
	if s.reload() != OK:
		check("the viewer's code runs here", false)
		return null
	var v: Node = s.new()
	root.add_child(v)
	v.play = true
	v.live = true
	return v


func _mode() -> int:
	return int(Engine.get_meta("tmouse", 0))


func _button(v: Node, down: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = down
	e.position = Vector2(300, 200)
	v._input(e)


# frames for ms of the real clock (the wait of _mouse_back is on it)
func _frames(v: Node, ms: int) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < ms:
		v._mouse_back()
		await process_frame


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var v := _viewer()
	if v == null:
		quit(1)
		return
	await process_frame
	var wait: int = v.MOUSE_BACK_MS
	# in front: as before
	v._set_menu_mode(true)
	check("a game screen: the mouse is not locked", _mode() != CAPTURED)
	v._set_menu_mode(false)
	check("the mission starts with Uplink in front: the mouse is taken", _mode() == CAPTURED and v.play_started and not v.mouse_owed)
	# he left for another window on a game screen, came back, played on: no click needed at the start
	v._set_menu_mode(true)
	v._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check("another window in front: the mouse is free", _mode() == VISIBLE and not v.play_started)
	v._set_menu_mode(false)
	check("back before the mission starts: the mouse is taken", _mode() == CAPTURED and v.play_started)
	# behind another window as the mission starts
	v._set_menu_mode(true)
	v.t_front = false
	v._set_menu_mode(false)
	check("the mission starts behind another window: the mouse is not taken", _mode() == VISIBLE and not v.play_started and v.mouse_owed)
	await _frames(v, wait * 3)
	check("... and not while he stays there", _mode() == VISIBLE and v.mouse_owed)
	v.t_front = true
	v._mouse_back()
	check("back in front: not in the same frame (his click may still come)", _mode() == VISIBLE)
	await _frames(v, wait * 2)
	check("back with Alt+Tab: the mouse is taken", _mode() == CAPTURED and v.play_started and not v.mouse_owed)
	# the same, back with a click in the window
	v._set_menu_mode(true)
	v.t_front = false
	v._set_menu_mode(false)
	v._mouse_back()
	v.t_front = true
	v.sent.clear()
	_button(v, true)
	check("back with a click: it takes the mouse", _mode() == CAPTURED and v.play_started)
	_button(v, false)
	check("... and fires nothing (%d sent)" % v.sent.size(), v.sent.is_empty())
	await _frames(v, wait * 2)
	check("... nothing owed any more", not v.mouse_owed and _mode() == CAPTURED)
	_button(v, true)
	check("the next click is a shot", v.sent.size() == 1 and v.sent[0] == PackedByteArray([0x42, 1, 1]))
	_button(v, false)
	# the window moved by its title bar as he comes back: a button is held, no click for the viewer
	v._set_menu_mode(true)
	v.t_front = false
	v._set_menu_mode(false)
	v.t_front = true
	v.t_held = true
	await _frames(v, wait * 3)
	check("a button held on the window's frame: not taken", _mode() == VISIBLE and v.mouse_owed)
	v.t_held = false
	await _frames(v, wait * 2)
	check("let go: taken", _mode() == CAPTURED and not v.mouse_owed)
	# the mission left before he is back
	v._set_menu_mode(true)
	v.t_front = false
	v._set_menu_mode(false)
	v._set_menu_mode(true)
	v.t_front = true
	await _frames(v, wait * 2)
	check("on a game screen again: nothing owed, the mouse free", not v.mouse_owed and _mode() != CAPTURED)
	v._set_menu_mode(false)
	check("... and taken at the next start", _mode() == CAPTURED)
	# the game's big map closes while he is elsewhere
	v.map_freed = true
	Engine.set_meta("tmouse", Input.MOUSE_MODE_HIDDEN)
	v.t_front = false
	v._map_cursor(false)
	check("the big map closes behind another window: the mouse is not taken", _mode() == VISIBLE and v.mouse_owed)
	v.t_front = true
	await _frames(v, wait * 2)
	check("... taken when he is back", _mode() == CAPTURED)
	v.map_freed = true
	Engine.set_meta("tmouse", Input.MOUSE_MODE_HIDDEN)
	v._map_cursor(false)
	check("the big map closes in front: taken at once", _mode() == CAPTURED and not v.mouse_owed)
	# Uplink's own menu open as the mission starts
	var m := FakeMenu.new()
	v.uplink_menu = m
	v._set_menu_mode(true)
	v._play_release_all()
	m.shown = true
	v._set_menu_mode(false)
	check("Uplink's menu open: the mouse is left to it, its closing takes it", _mode() == VISIBLE and m.was_captured and not v.mouse_owed)
	v.uplink_menu = null
	m.free()
	# a co-op guest in his lobby
	v.guest_win = true
	v._set_menu_mode(true)
	v.play_started = false
	Engine.set_meta("tmouse", VISIBLE)
	v._set_menu_mode(false)
	check("a co-op guest still in his lobby: left alone", _mode() == VISIBLE and not v.mouse_owed)
	# the window's own test: a headless one is not in front by itself, but the call works
	check("the real window test runs", v._real_window_front() in [true, false])
	# (_mouse_back is called by this test above; in the window _live_update calls it at each picture, read here)
	var each := FileAccess.get_file_as_string("res://scripts/viewer.gd").replace("\r\n", "\n").get_slice("\nfunc _live_update() -> void:\n", 1).get_slice("\nfunc ", 0)
	check("the window looks at each picture whether the mouse is owed", each.contains("\n\tif play and not photo_on:\n\t\t_mouse_back()\n"))
	v.queue_free()
	print("MOUSE TAKE: %d checks, %d failed" % [checks, fails])
	quit(1 if fails else 0)


class FakeMenu extends Node:
	var shown := false
	var was_captured := false
	func is_open() -> bool:
		return shown
	func menu_input(_e: InputEvent) -> bool:
		return false

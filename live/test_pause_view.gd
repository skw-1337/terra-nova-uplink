# Offline test of the host's view during the game's pause (branch v55-host-pause-view, 13/12/2026): the bridge's 'MOD'
# with its byte 13 (live/fail_box.py plain_pause) keeps Uplink's 3D view (viewer.gd: no menu mode) with a small
# "Paused" note, gone when the pause ends or the bridge stops saying it; never on a co-op guest's window (his own note
# stays host_state.gd's); none over a game screen; Esc stays the game's meanwhile (uplink_menu.gd _esc_ours).
# No port, no window, no file written (the viewer's own _ready is not run: its scene and data are not needed).
#   godot --headless --audio-driver Dummy --path . --script res://live/test_pause_view.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

var fails := 0
var checks := 0


func check(what: String, ok: bool) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok    " if ok else "FAIL  ") + what)


func _viewer() -> Node:
	var s := GDScript.new()
	s.source_code = "extends \"res://scripts/viewer.gd\"\nfunc _ready() -> void:\n\tpass\nfunc _process(_d: float) -> void:\n\tpass\nfunc _input(_e: InputEvent) -> void:\n\tpass\n"
	s.reload()
	var v: Node = s.new()
	root.add_child(v)
	return v


# the viewer with its sends kept here (no socket) and the frame's other work left out
func _turner() -> Node:
	var s := GDScript.new()
	s.source_code = "extends \"res://scripts/viewer.gd\"\nvar sent: Array = []\nfunc _ready() -> void:\n\tpass\nfunc _process(_d: float) -> void:\n\tpass\nfunc _input(_e: InputEvent) -> void:\n\tpass\nfunc _play_send(b: PackedByteArray) -> void:\n\tsent.append(b)\nfunc _menu_place() -> void:\n\tpass\nfunc _puffs_update() -> void:\n\tpass\nfunc _anims_update() -> void:\n\tpass\nfunc _oldschool_palette() -> void:\n\tpass\n"
	s.reload()
	var v: Node = s.new()
	v.udp = PacketPeerUDP.new()                          # (never bound: no packet, no port)
	root.add_child(v)
	return v


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var v := _viewer()
	await process_frame                                  # (in the tree: its viewport)
	check("the viewer in the tree", v.is_inside_tree() and v.get_viewport() != null)
	v.live = true
	check("no pause said: not paused", not v.game_paused())
	v._pause_note_update()
	check("no pause said: no note made", v.pause_note == null)
	v.game_pause_t = Time.get_ticks_msec()
	check("the bridge says the pause: paused", v.game_paused())
	v._pause_note_update()
	check("the note shown (\"Paused\")", v.pause_note != null and v.pause_note.visible and v.pause_note.text == "Paused")
	check("the note at the top, in the middle (%s)" % v.pause_note.position, v.pause_note.position.y > 0.0 and
			absf(v.pause_note.position.x + v.pause_note.size.x * 0.5 - v.get_viewport().get_visible_rect().size.x * 0.5) < 2.0)
	check("the 3D view kept (no menu mode)", not v.menu_mode)
	v.menu_mode = true
	v._pause_note_update()
	check("a game screen up: no note over it", not v.pause_note.visible)
	v.menu_mode = false
	v.photo_on = true
	v._pause_note_update()
	check("the photo mode: its own line, no note", not v.pause_note.visible)
	v.photo_on = false
	v.guest_win = true
	v._pause_note_update()
	check("a co-op guest's window: never (his own note is host_state.gd's)", not v.pause_note.visible)
	v.guest_win = false
	v.game_pause_t = Time.get_ticks_msec() - v.PAUSE_NOTE_MS - 50
	v._pause_note_update()
	check("the bridge stopped saying it: the note gone", not v.game_paused() and not v.pause_note.visible)
	# the note in the host's language (his game's: _own_french, as the subtitles): "Pause" on a French game
	v.own_fr = 1
	v.game_pause_t = Time.get_ticks_msec()
	v._pause_note_update()
	check("a French game: the note says \"Pause\" (%s)" % v.pause_note.text, v.pause_note.visible and v.pause_note.text == "Pause")
	v.game_pause_t = -100000
	v._pause_note_update()
	v.own_fr = 0
	v.game_pause_t = Time.get_ticks_msec()
	v._pause_note_update()
	check("an English game again: \"Paused\"", v.pause_note.visible and v.pause_note.text == "Paused")
	v.game_pause_t = -100000
	v._pause_note_update()

	# Esc during the pause: the game's, as when the pause was shown as its screen
	var menu: Node = load("res://scripts/uplink_menu.gd").new()
	menu.v = v
	menu.esc_menu = true
	v.current = {"map": 1}
	v.live_units_seen = 5
	var e := InputEventKey.new()
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	check("Esc in the 3D, no pause: Uplink's menu", menu._esc_ours(e))
	v.game_pause_t = Time.get_ticks_msec()
	check("Esc in the game's pause: the game's", not menu._esc_ours(e))
	var f5 := InputEventKey.new()
	f5.physical_keycode = menu.menu_key[0]
	f5.pressed = true
	check("Uplink's menu key in the game's pause: still Uplink's (its menu reachable, uplink_menu.gd)", menu._is_key(f5, menu.menu_key))
	menu.free()

	# the mouse during the game's pause: no turn sent (the bridge writes an 'M' into the paused game: the suit turned)
	var t := _turner()
	await process_frame
	t.live = true
	t.play = true
	t.photo_on = true                                    # (only to skip the cursor / orders / subtitles calls here)
	t.play_dx = 40.0
	t.play_dy = -12.0
	t.game_pause_t = Time.get_ticks_msec()
	t._live_update()
	check("the game's pause: no 'M' sent, the moves dropped (%s)" % [t.sent], not t.sent.any(func(b): return b[0] == 0x4D)
			and t.play_dx == 0.0 and t.play_dy == 0.0)
	t.game_pause_t = -100000
	t.play_dx = 40.0
	t._live_update()
	check("no pause: the 'M' sent", t.sent.any(func(b): return b[0] == 0x4D))
	t.free()
	print("%d checks, %d failed" % [checks, fails] if fails else "%d checks, all passed" % checks)
	quit(1 if fails else 0)

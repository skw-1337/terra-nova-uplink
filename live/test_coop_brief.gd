# Test, without the game, of the co-op guest's text briefing over his view (host_state.gd brief_place, 14/12/2026:
# the old panel covered 42 to 49 % of the screen at 1080p). At 1280x720, 1920x1080, 2560x1440 and 3840x2160: inside
# the window, 34 % of its width and 25 % of its height at most, its text 11 px or more; under the host's line when
# the two meet, even one changed this frame; never over the guest's own status line (coop_net.gd, (12, 8), two lines
# at 16 px: CONNECTED TO HOST, LINK LOST, CONNECTION FAILED); a long text rolls (BRIEF_HOLD_S, then a line every BRIEF_STEP_S, then from the top again), a short one
# does not; dimmed after BRIEF_FADE_S; F1 folds it and opens it again, its press and release kept from the game, not
# when the panel is not there or Uplink's menu is open; TN_COOP_BRIEF_SMALL=0 (brief_small false): the old panel,
# centred at 13 % of the height. The host_state.gd node is never put in the tree (no _ready: no port); only its panel
# is, under a layer of the test's own.
#   godot --headless --path . --script res://live/test_coop_brief.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const HostState := preload("res://scripts/host_state.gd")
const SIZES := [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440), Vector2(3840, 2160)]
const SHORT := "Secure the landing zone and wait for the dropship. The area is quiet, but keep your squad together and watch the ridge to the north."

var fails := 0
var checks := 0


class Menu:
	extends Node
	var open := false
	func is_open() -> bool:
		return open


class Viewer:
	extends Node
	var uplink_menu := Menu.new()


# coop_net.gd as the guest's window has it: a CanvasLayer (layer 10) and its status 'label' at (12, 8), font 16, two lines
class Status:
	extends CanvasLayer
	var label: Label


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _long() -> String:
	var s := PackedStringArray()
	for i in 40:
		s.append("Sentence %d of a long briefing about the enemy base, its turrets and the walkers around it." % i)
	return " ".join(s.slice(0, 20)) + "\n\n" + " ".join(s.slice(20))


func _host(small: bool) -> Object:
	var hs = HostState.new()                         # (not in the tree: no port)
	hs.brief_small = small
	hs.names_read = true
	var b := PackedStringArray()
	b.resize(40)
	b[22] = _long()
	b[5] = SHORT
	hs.briefs = b
	hs.mission = 22
	hs.layer = CanvasLayer.new()
	root.add_child(hs.layer)
	hs.label = Label.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 600
	hs.label.add_theme_font_override("font", f)
	hs.label.visible = false
	hs.layer.add_child(hs.label)
	hs.v = Viewer.new()
	return hs


func _key(code: Key, down: bool, echo := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	e.echo = echo
	return e


func _first(hs) -> String:
	return hs.panel_text.text.split("\n")[0]


# brief_place as each frame calls it: the containers' sizes settle at the frame's end (one frame late, as in the game)
func _place(hs, vs: Vector2) -> void:
	hs.brief_place(vs)
	await process_frame
	await process_frame
	hs.brief_place(vs)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_run()


func _run() -> void:
	var hs = _host(true)
	for vs in SIZES:
		var tag := "%dx%d" % [vs.x, vs.y]
		for with_line in [false, true]:
			hs.label.visible = with_line
			if with_line:                                # the host's line as _process puts it: centred at 6 %
				var k := clampf(vs.y / 1080.0, 0.7, 2.2)
				hs.label.add_theme_font_size_override("font_size", maxi(12, roundi(22 * k)))
				hs.label.text = "The host is watching the briefing of Mission 29 (Operation Sparkplug). You join when he picks the squad."
				hs.label.reset_size()
				hs.label.position = Vector2(roundf((vs.x - hs.label.size.x) * 0.5), roundf(vs.y * 0.06))
			await _place(hs, vs)
			var r: Rect2 = Rect2(hs.panel.position, hs.panel.size)
			var t := tag + (" (under the host's line)" if with_line else "")
			_check(hs.panel.visible, t + ": shown")
			_check(Rect2(Vector2.ZERO, vs).encloses(r), t + ": inside the window (%s)" % r)
			_check(r.size.x <= vs.x * 0.34 + 0.5, t + ": width %.1f %% <= 34 %%" % (r.size.x / vs.x * 100))
			_check(r.size.y <= vs.y * 0.25 + 0.5, t + ": height %.1f %% <= 25 %%" % (r.size.y / vs.y * 100))
			_check(r.position.x < vs.x * 0.05, t + ": at the left (x %d)" % r.position.x)
			_check(hs.panel_text.get_theme_font_size("font_size") >= 11, t + ": text %d px >= 11" % hs.panel_text.get_theme_font_size("font_size"))
			_check(hs.panel_text.text.split("\n").size() >= 2, t + ": %d lines shown" % hs.panel_text.text.split("\n").size())
			_check(hs.brief_lines.size() > hs.panel_text.text.split("\n").size(), t + ": the long text does not fit: it rolls (%d lines)" % hs.brief_lines.size())
			if with_line:
				var lr := Rect2(hs.label.position, hs.label.size)
				_check(not lr.intersects(r), t + ": not over the host's line")
			else:
				_check(r.position.y < vs.y * 0.05, t + ": at the top (y %d)" % r.position.y)
	hs.label.visible = false

	# the guest's own status line (coop_net.gd, top left, never hidden on his side): never under the panel
	root.add_child(hs.v)
	var st := Status.new()
	st.layer = 10
	st.label = Label.new()
	st.label.position = Vector2(12, 8)
	st.label.add_theme_font_size_override("font_size", 16)
	st.label.add_theme_constant_override("outline_size", 4)
	st.add_child(st.label)
	hs.v.add_child(st)
	const STATUS := ["● ONLINE · CONNECTED TO HOST\n   skw-1337   2.4 Mbit/s · 38 ms",
		"● ONLINE · LINK LOST\n   nothing from A-Rather-Long-Steam-Name for 12 s",
		"● ONLINE · CONNECTION FAILED\n   Could not connect to skw-1337 (firewall or network): timeout"]
	for vs in SIZES:
		var k := clampf(vs.y / 1080.0, 0.7, 2.2)
		for i in STATUS.size() + 1:
			var hls := Vector2.ZERO
			var with_line: bool = i == STATUS.size()
			st.label.text = STATUS[mini(i, STATUS.size() - 1)]
			hs.label.visible = with_line
			if with_line:
				hs.label.add_theme_font_size_override("font_size", maxi(12, roundi(22 * k)))
				hs.label.text = "The host is watching the briefing of Mission 29 (Operation Sparkplug). You join when he picks the squad."
				await process_frame                      # (a new font size reaches the Label's theme a frame late)
				hs.label.reset_size()
				hls = hs.label.get_combined_minimum_size()
				hs.label.position = hs._line_at(vs, hls)
			await _place(hs, vs)
			var r: Rect2 = Rect2(hs.panel.position, hs.panel.size)
			var sr := Rect2(st.label.position, st.label.get_combined_minimum_size())
			var t := "%dx%d status '%s'%s" % [vs.x, vs.y, st.label.text.split("\n")[0], " + host's line" if with_line else ""]
			_check(not sr.intersects(r), t + ": not over the status line (%s, panel %s)" % [sr, r])
			if with_line:
				_check(not Rect2(hs.label.position, hls).intersects(r), t + ": not over the host's line (%s)" % Rect2(hs.label.position, hls))
			_check(Rect2(Vector2.ZERO, vs).encloses(r), t + ": inside the window")
			_check(r.size.x <= vs.x * 0.34 + 0.5, t + ": width %.1f %% <= 34 %%" % (r.size.x / vs.x * 100))
			_check(r.size.y <= vs.y * 0.25 + 0.5, t + ": height %.1f %% <= 25 %%" % (r.size.y / vs.y * 100))
	hs.label.visible = false
	st.label.visible = false
	var vs0 := Vector2(1920, 1080)
	await _place(hs, vs0)
	_check(hs.panel.position.y < vs0.y * 0.05, "status line hidden: the panel at the top again (y %d)" % hs.panel.position.y)
	st.visible = false
	st.label.visible = true
	await _place(hs, vs0)
	_check(hs.panel.position.y < vs0.y * 0.05, "its layer hidden: the panel at the top (y %d)" % hs.panel.position.y)
	st.visible = true

	# the host's line changed this frame, not laid out again yet: kept clear of its new text all the same
	st.label.visible = false
	hs.label.visible = true
	hs.label.text = "Briefing"
	hs.label.reset_size()
	hs.label.position = hs._line_at(vs0, hs.label.size)
	await _place(hs, vs0)
	_check(hs.panel.position.y < vs0.y * 0.05, "a short host's line clear of it: the panel at the top (y %d)" % hs.panel.position.y)
	hs.label.text = "The host is watching the briefing of Mission 29 (Operation Sparkplug). You join when he picks the squad."
	hs.brief_place(vs0)                              # (same frame: no layout in between)
	var ms: Vector2 = hs.label.get_combined_minimum_size()
	var fresh := Rect2(hs._line_at(vs0, ms), ms)
	_check(not fresh.intersects(Rect2(hs.panel.position, hs.panel.size)), "the host's new line, same frame: not under the panel")
	hs.label.visible = false
	st.label.visible = true
	st.label.text = ""

	# rolling, at 1080p
	var vs := Vector2(1920, 1080)
	var t0: float = hs.brief_t
	var lines: PackedStringArray = hs.brief_lines
	hs.clock = t0 + 0.1
	await _place(hs, vs)
	var n: int = hs.panel_text.text.split("\n").size()
	_check(_first(hs) == lines[0], "from its first line")
	hs.clock = t0 + 5.9
	await _place(hs, vs)
	_check(_first(hs) == lines[0], "held 6 s")
	hs.clock = t0 + 6.1
	await _place(hs, vs)
	_check(_first(hs) == lines[1], "then one line up")
	hs.clock = t0 + 6.0 + 3.5 + 0.1
	await _place(hs, vs)
	_check(_first(hs) == lines[2], "and another 3.5 s later")
	var extra: int = lines.size() - n
	hs.clock = t0 + 6.0 + extra * 3.5 + 1.0
	await _place(hs, vs)
	_check(hs.panel_text.text.split("\n")[-1] == lines[-1], "to its last line")
	hs.clock = t0 + 12.0 + extra * 3.5 + 0.5
	await _place(hs, vs)
	_check(_first(hs) == lines[0], "then from the top again")

	# fade
	hs.clock = t0 + 29.0
	await _place(hs, vs)
	_check(is_equal_approx(hs.panel.modulate.a, 1.0), "bright for 30 s (%.2f)" % hs.panel.modulate.a)
	hs.clock = t0 + 31.5
	await _place(hs, vs)
	_check(is_equal_approx(hs.panel.modulate.a, 0.55), "then dimmed to 0.55 (%.2f)" % hs.panel.modulate.a)

	# fold
	var h_open: float = hs.panel.size.y
	_check(not hs.brief_key(_key(KEY_F2, true)), "F2: not its key")
	_check(hs.brief_key(_key(KEY_F1, true)), "F1 pressed: kept from the game")
	await _place(hs, vs)
	_check(hs.brief_folded and not hs.panel_text.visible, "folded: only its title")
	_check(hs.panel.size.y < h_open * 0.5, "folded: smaller (%d < %d)" % [hs.panel.size.y, h_open])
	_check(hs.brief_hint.text == "F1 show", "its hint: F1 show")
	_check(hs.brief_key(_key(KEY_F1, true, true)), "F1 repeat: kept too, not a second fold")
	_check(hs.brief_folded, "still folded after the repeat")
	_check(hs.brief_key(_key(KEY_F1, false)), "F1 released: kept too")
	_check(not hs.brief_key(_key(KEY_F1, false)), "a second release: not ours")
	hs.clock = t0 + 40.0
	_check(hs.brief_key(_key(KEY_F1, true)), "F1 again")
	hs.brief_key(_key(KEY_F1, false))
	await _place(hs, vs)
	_check(not hs.brief_folded and hs.panel_text.visible, "open again")
	_check(is_equal_approx(hs.panel.modulate.a, 1.0) and _first(hs) == lines[0], "open again: bright, from the top")
	_check(hs.brief_hint.text == "F1 hide", "its hint: F1 hide")
	hs.v.uplink_menu.open = true
	_check(not hs.brief_key(_key(KEY_F1, true)), "Uplink's menu open: F1 is the menu's")
	hs.brief_key(_key(KEY_F1, false))
	hs.v.uplink_menu.open = false
	hs.panel.visible = false
	_check(not hs.brief_key(_key(KEY_F1, true)), "no panel: F1 goes on")
	_check(not hs.brief_key(_key(KEY_F1, false)), "no panel: its release goes on")
	_check(not hs.brief_folded, "no panel: nothing folded")

	# a new mission, short text: no rolling, open
	hs.brief_folded = true
	hs.mission = 5
	hs.clock = t0 + 100.0
	await _place(hs, vs)
	_check(not hs.brief_folded, "a new mission: open")
	var all: String = "\n".join(hs.brief_lines)
	_check(hs.panel_text.text == all, "a short text: all of it (%d lines)" % hs.brief_lines.size())
	hs.clock = t0 + 100.0 + 20.0
	await _place(hs, vs)
	_check(hs.panel_text.text == all, "a short text: never rolls")
	hs.layer.free()
	hs.v.uplink_menu.free()
	hs.v.free()
	hs.free()

	# TN_COOP_BRIEF_SMALL=0: the old panel
	var old = _host(false)
	for s in SIZES:
		await _place(old, s)
		var k := clampf(s.y / 1080.0, 0.7, 2.2)
		var r: Rect2 = Rect2(old.panel.position, old.panel.size)
		var tag := "old panel %dx%d" % [s.x, s.y]
		_check(absf(r.get_center().x - s.x * 0.5) <= 1.0, tag + ": centred")
		_check(r.position.y == roundf(s.y * 0.13), tag + ": at 13 % of the height")
		_check(is_equal_approx(old.panel_text.custom_minimum_size.x, minf(s.x * 0.62, 1100.0 * k) - 44 * k), tag + ": as wide as before")
		_check(old.panel_text.text == old.briefs[22].strip_edges(), tag + ": the whole text")
	_check(old.brief_hint == null, "old panel: no F1 hint")
	_check(not old.brief_key(_key(KEY_F1, true)), "old panel: F1 goes on")
	old.layer.free()
	old.v.uplink_menu.free()
	old.v.free()
	old.free()

	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

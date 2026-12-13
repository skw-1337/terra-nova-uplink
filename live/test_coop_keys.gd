# Test of the co-op guest's keys from his TNPlus.ini (controls.gd key_map, viewer.gd _play_scancode), without the
# game: a Counter-Strike player on an AZERTY keyboard (Z Q S D to move, Crouch on left Ctrl, Shift left as the
# Bound, Space the jets, Use ASF on E, weapons on the number row & e " ' , a few commands on grey keys and Alt).
# Each physical key is turned as his window does and the code sent to the host's bridge is checked against the one
# the bridge knows for that command (live/coop_guest.py read_input: 29 crouch, 2A Shift = Bound, 39 jets, 02-05
# weapons, 11 / 1F / 1E / 20 moves, 1C dropship, 14 next target). Then the presses and their releases (and Alt-Tab:
# _play_release_all) as packets. With TN_COOP_KEYS_EXT=0, the old turning: the gaps (Crouch on Ctrl, grey keys).
# Then Uplink's "Counter-Strike (AZERTY)" preset (controls.gd PRESET_CS): TN+'s AZERTY keys and the wheel on weapons
# 1 / 2 in TNPlus.ini, no Ctrl alone there (TN+ shares it with a host's or a solo game), his left Ctrl Crouch from
# viewer.cfg [keys] uplink_preset, kept over a restart, gone when a key changes or another preset is picked.
# Writes only its own TNPlus.ini files in Godot's user folder, and viewer.cfg there (put back as it was). No port,
# no window.
#   godot --headless --path . --script res://live/test_coop_keys.gd
extends SceneTree

var Controls: GDScript                                    # (loaded after viewer.gd: its preloads first)

var fails := 0
var checks := 0

# TNPlus.ini as TN+ writes it (key_game_<id> = scancode, the grey block as 0x80 + code)
const INI := """keys_version = 4
keys_layout = AZERTY
key_freelook = 21
key_game_back = 1F
key_game_stop = 2D
key_game_sidel = 1E
key_game_sider = 20
key_game_turnl = 2C
key_game_turnr = 2E
key_game_crouch = 1D
key_game_asf = 12
key_game_lookr = 00
key_game_drop = 9C
key_game_tnext = 9D
key_game_sq1 = C8
key_game_squadinfo = 38
"""

# physical key, location (Ctrl / Shift / Alt), what it is for him, the code the bridge must get (0: nothing sent)
const CASES := [
	[KEY_CTRL, KEY_LOCATION_LEFT, "Crouch on left Ctrl", 0x29],
	[KEY_QUOTELEFT, 0, "the key Crouch left (2 on AZERTY): nothing", 0],
	[KEY_SHIFT, KEY_LOCATION_LEFT, "Bound on left Shift (not moved)", 0x2A],
	[KEY_SHIFT, KEY_LOCATION_RIGHT, "right Shift (the bridge's Bound too)", 0x36],
	[KEY_SPACE, 0, "jump jets on Space", 0x39],
	[KEY_W, 0, "forward on Z", 0x11],
	[KEY_S, 0, "back on S", 0x1F],
	[KEY_A, 0, "sidestep left on Q", 0x1E],
	[KEY_D, 0, "sidestep right on D", 0x20],
	[KEY_1, 0, "weapon 1 on &", 0x02],
	[KEY_2, 0, "weapon 2 on é", 0x03],
	[KEY_3, 0, "weapon 3 on \"", 0x04],
	[KEY_4, 0, "weapon 4 on '", 0x05],
	[KEY_E, 0, "Use ASF on E", 0x06],
	[KEY_5, 0, "the key Use ASF left ((): nothing", 0],
	[KEY_KP_ENTER, 0, "Call dropship on keypad Enter", 0x1C],
	[KEY_ENTER, 0, "Enter, Call dropship's own key, now nobody's", 0],
	[KEY_CTRL, KEY_LOCATION_RIGHT, "Next target on right Ctrl", 0x14],
	[KEY_T, 0, "T, Next target's own key, now nobody's", 0],
	[KEY_UP, 0, "Call squadmate 1 on the up arrow", 0x3B],
	[KEY_ALT, KEY_LOCATION_LEFT, "Squad info on left Alt", 0x43],
	[KEY_ALT, KEY_LOCATION_RIGHT, "Alt Gr (nothing on it): as itself", 0xE038],
]


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	load("res://scripts/viewer.gd")
	Controls = load("res://scripts/controls.gd")
	var ini := ProjectSettings.globalize_path("user://test_coop_keys_TNPlus.ini")
	var f := FileAccess.open(ini, FileAccess.WRITE)
	f.store_string(INI.replace("\n", "\r\n"))
	f.close()
	OS.set_environment("TN_TNPLUS_INI", ini)
	_run(true)
	_run(false)
	_releases()
	_saved(ini)
	_cs()
	OS.set_environment("TN_TNPLUS_INI", ini)
	OS.set_environment("TN_COOP_KEYS_EXT", "")
	DirAccess.remove_absolute(ini)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _viewer(ext: bool) -> Node:
	OS.set_environment("TN_COOP_KEYS_EXT", "1" if ext else "0")
	var s := GDScript.new()
	s.source_code = "extends \"res://scripts/viewer.gd\"\nvar sent := []\nfunc _play_send(b: PackedByteArray) -> void:\n\tsent.append(b)\n"
	s.reload()
	var v: Node = s.new()
	v.guest_win = true
	v.key_map = Controls.new().key_map()                    # (as uplink_menu.gd gives it: his TNPlus.ini)
	return v


func _key(k: Key, loc: int, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.location = loc as KeyLocation
	e.pressed = down
	return e


func _run(ext: bool) -> void:
	print("--- TN_COOP_KEYS_EXT %s" % ("on" if ext else "0 (as before)"))
	var v := _viewer(ext)
	var missed := []
	for c in CASES:
		var sc: int = v._play_scancode(_key(c[0], c[1], true))
		v._play_scancode(_key(c[0], c[1], false))
		if ext:
			_check(sc == int(c[3]), "%s: sends %X (the bridge's %X)" % [c[2], sc, c[3]])
		elif sc != int(c[3]):
			missed.append("%s (sends %X, not %X)" % [c[2], sc, c[3]])
	if not ext:
		# the old turning: a command on Ctrl / Shift / Alt alone or on a grey key never reached the bridge
		for m in missed:
			print("     not reaching the bridge before: " + m)
		var want := ["Crouch on left Ctrl", "Call dropship on keypad Enter", "Next target on right Ctrl",
				"Call squadmate 1 on the up arrow", "Squad info on left Alt", "Enter, Call dropship's own key, now nobody's",
				"T, Next target's own key, now nobody's"]
		for w in want:
			var seen := false
			for m in missed:
				seen = seen or (m as String).begins_with(w)
			_check(seen, "as before (TN_COOP_KEYS_EXT=0): %s did not reach the bridge" % w)
		_check(missed.size() == want.size(), "as before: only those (%d, %d expected)" % [missed.size(), want.size()])
		_check(v._play_scancode(_key(KEY_CTRL, KEY_LOCATION_LEFT, true)) == 0x1D, "as before: left Ctrl sent as Ctrl")
	# Alt looks around (his free look) unless a command is on an Alt key
	_check(v._guest_alt_look() == false, "Alt held not pressed: no look")
	_check(v.key_map.has(0x38) or not ext, "Squad info on Alt in his key map")
	v.free()


# presses and releases as the bridge gets them ('K' code down / up), and Alt-Tab with keys held
func _releases() -> void:
	print("--- presses, releases, Alt-Tab")
	var v := _viewer(true)
	var hold := func(k: Key, loc: int, down: bool) -> void:
		var sc: int = v._play_scancode(_key(k, loc, down))
		v._key_hold(sc, "", down)
	hold.call(KEY_SHIFT, KEY_LOCATION_LEFT, true)            # Shift (Bound) held, then Ctrl (crouch) pressed and
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, true)             # let go after Shift
	hold.call(KEY_SHIFT, KEY_LOCATION_LEFT, false)
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, false)
	var got := []
	for b in v.sent:
		got.append("%X%s" % [b.decode_u16(1), "+" if b[3] else "-"])
	_check(got == ["2A+", "29+", "2A-", "29-"], "Shift, Ctrl down, Shift, Ctrl up: %s" % [got])
	v.sent.clear()
	hold.call(KEY_W, 0, true)                                # Z, Shift, Ctrl held, then the window leaves (Alt-Tab)
	hold.call(KEY_SHIFT, KEY_LOCATION_LEFT, true)
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, true)
	v._play_release_all()
	var ups := {}
	for b in v.sent:
		if b[0] == 0x4B and b[3] == 0:
			ups[b.decode_u16(1)] = true
	_check(ups.has(0x11) and ups.has(0x2A) and ups.has(0x29), "Alt-Tab with Z, Shift, Ctrl held: all three let go (%s)" % [ups.keys()])
	_check(v.play_held.is_empty() and v.key_holders.is_empty(), "nothing left held")
	v.free()


# the Controls page's change kept in TNPlus.ini (Ctrl alone, right Ctrl, an arrow) and read back the same
func _saved(ini: String) -> void:
	print("--- kept in TNPlus.ini")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var m: RefCounted = Controls.new()
	m.set_key("crouch", [0xE01D, 0])
	m.set_key("tnext", [0x1D, 0])
	m.set_key("sq2", [0xE050, 0])
	_check(m.save_tnplus(), "saved")
	var t := FileAccess.get_file_as_string(ini)
	_check("key_game_crouch = 9D" in t and "key_game_tnext = 1D" in t and "key_game_sq2 = D0" in t, "written as TN+ writes keys")
	var km: Dictionary = Controls.new().key_map()
	_check(km.get(0xE01D, -1) == 0x29 and km.get(0x1D, -1) == 0x14 and km.get(0xE050, -1) == 0x3C,
			"read back: right Ctrl crouch, left Ctrl next target, down arrow squadmate 2")
	_check(km.get(0x29, -1) == 0, "Crouch's own key nobody's")


# Uplink's Counter-Strike (AZERTY) preset, from TN+'s keys as they come
func _cs() -> void:
	print("--- the Counter-Strike (AZERTY) preset")
	var cfg_path := ProjectSettings.globalize_path("user://viewer.cfg")
	var had := FileAccess.file_exists(cfg_path)
	var was := FileAccess.get_file_as_bytes(cfg_path) if had else PackedByteArray()
	var ini := ProjectSettings.globalize_path("user://test_coop_keys_cs_TNPlus.ini")
	var f := FileAccess.open(ini, FileAccess.WRITE)
	f.store_string("sound = 0\r\nkeys_version = 4\r\n")
	f.close()
	OS.set_environment("TN_TNPLUS_INI", ini)
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var c0 := ConfigFile.new()
	c0.load(cfg_path)
	c0.set_value("keys", "uplink_preset", "")
	c0.save(cfg_path)
	var m: RefCounted = Controls.new()
	_check(Controls.PRESET_CS == 6 and Controls.PRESET_COUNT == 7 and Controls.LAYOUT_NAMES.size() == 6,
			"id 6 after TN+'s six layouts (theirs unchanged)")
	m.apply_preset(Controls.PRESET_CS)
	_check(m.current_preset() == Controls.PRESET_CS and m.cs_on(), "picked: it is the preset now")
	_check(m.save_tnplus(), "saved")
	m.save_uplink()
	var t := FileAccess.get_file_as_string(ini)
	_check("keys_layout = AZERTY" in t and "mouse_w1 = WHEELUP" in t and "mouse_w2 = WHEELDOWN" in t and "sound = 0" in t,
			"TNPlus.ini: keys_layout = AZERTY (TN+'s name), the wheel on weapons 1 / 2, its other settings kept")
	var bad := []
	for l in t.split("\n"):
		var kv := l.strip_edges().split("=")
		if kv.size() == 2 and kv[0].strip_edges().begins_with("key_game_"):
			var v := kv[1].strip_edges().to_upper()
			if v in ["1D", "2A", "36", "38", "9D", "B8"] or "+" in v and kv[0].strip_edges() in ["key_game_crouch", "key_game_bound", "key_game_jump"]:
				bad.append(l.strip_edges())
	_check(bad.is_empty() and not "key_game_crouch" in t and not "key_game_bound" in t and not "key_game_jump" in t
			and not "key_game_w1" in t and not "key_game_w4" in t,
			"TNPlus.ini: no Ctrl / Shift / Alt alone (TN+'s Crouch, Bound, jets, weapons as they come) %s" % [bad])
	var az: Dictionary = m.preset_keys(Controls.PRESET_CS_BASE)
	_check(m.preset_keys(Controls.PRESET_CS) == az and m.find("crouch")["key"] == [0x29, 0], "TN+'s part: AZERTY's keys, Crouch on its own key")
	var vc := ConfigFile.new()
	vc.load(cfg_path)
	_check(str(vc.get_value("keys", "uplink_preset", "")) == "cs", "viewer.cfg [keys] uplink_preset = cs")
	# a restart: read again from the files
	var m2: RefCounted = Controls.new()
	var km: Dictionary = m2.key_map()
	_check(m2.current_preset() == Controls.PRESET_CS and km.get(0x1D, -1) == 0x29 and not km.has(0x29),
			"after a restart: still the preset, left Ctrl -> Crouch (29), Crouch's own key still his (%s)" % [km])
	_check(int(m2.find("w1")["mouse"]) == 4 and int(m2.find("w2")["mouse"]) == 5, "after a restart: wheel up weapon 1, down weapon 2")
	var v := _viewer(true)
	v.key_map = km
	var want := [[KEY_CTRL, KEY_LOCATION_LEFT, 0x29, "left Ctrl: Crouch"], [KEY_QUOTELEFT, 0, 0x29, "the key left of 1: Crouch too"],
			[KEY_CTRL, KEY_LOCATION_RIGHT, 0xE01D, "right Ctrl: Ctrl (his drone back: right Ctrl + Home)"],
			[KEY_SHIFT, KEY_LOCATION_LEFT, 0x2A, "left Shift: Bound"], [KEY_SPACE, 0, 0x39, "Space: jets"],
			[KEY_W, 0, 0x11, "Z: forward"], [KEY_A, 0, 0x1E, "Q: sidestep left"], [KEY_S, 0, 0x1F, "S: back"],
			[KEY_D, 0, 0x20, "D: sidestep right"], [KEY_1, 0, 0x02, "&: weapon 1"], [KEY_4, 0, 0x05, "': weapon 4"]]
	for w in want:
		var sc: int = v._play_scancode(_key(w[0], w[1], true))
		v._play_scancode(_key(w[0], w[1], false))
		_check(sc == int(w[2]), "CS preset, %s: sends %X" % [w[3], sc])
	var hold := func(k: Key, loc: int, down: bool) -> void:
		v._key_hold(v._play_scancode(_key(k, loc, down)), "", down)
	v.sent.clear()
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, true)
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, false)
	hold.call(KEY_CTRL, KEY_LOCATION_LEFT, true)
	v._play_release_all()
	var got := []
	for b in v.sent:
		if b[0] == 0x4B:
			got.append("%X%s" % [b.decode_u16(1), "+" if b[3] else "-"])
	_check(got == ["29+", "29-", "29+", "29-"], "left Ctrl down / up, down then Alt-Tab: Crouch pressed and let go each time %s" % [got])
	v.free()
	# TN_COOP_KEYS_EXT=0: his window does not turn a Ctrl alone: no left Ctrl Crouch
	OS.set_environment("TN_COOP_KEYS_EXT", "0")
	var m3: RefCounted = Controls.new()
	_check(not m3.cs_on() and not m3.key_map().has(0x1D), "TN_COOP_KEYS_EXT=0: no left Ctrl Crouch")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	# a key changed by hand: no longer the preset, its left Ctrl Crouch gone (also once saved and read again)
	m2.set_key("crouch", [0x2F, 0])
	_check(m2.current_preset() != Controls.PRESET_CS and not m2.key_map().has(0x1D), "Crouch moved by hand: not the preset, no left Ctrl")
	m2.save_tnplus()
	m2.save_uplink()
	var m4: RefCounted = Controls.new()
	_check(m4.uplink_preset == "" and not m4.key_map().has(0x1D), "... saved and read again: uplink_preset cleared")
	# another preset picked from it: its wheel goes too
	m4.apply_preset(Controls.PRESET_CS)
	_check(m4.cs_on(), "picked again")
	m4.apply_preset(Controls.PRESET_CS_BASE)
	_check(m4.uplink_preset == "" and int(m4.find("w1")["mouse"]) == 0 and int(m4.find("w2")["mouse"]) == 0
			and m4.current_preset() == Controls.PRESET_CS_BASE, "AZERTY picked from it: the wheel off weapons 1 / 2, AZERTY")
	m4.apply_preset(Controls.PRESET_CS)
	m4.reset()
	_check(m4.uplink_preset == "" and not m4.key_map().has(0x1D), "Reset all to defaults: not the preset")
	DirAccess.remove_absolute(ini)
	if had:
		var o := FileAccess.open(cfg_path, FileAccess.WRITE)
		o.store_buffer(was)
		o.close()
	else:
		DirAccess.remove_absolute(cfg_path)

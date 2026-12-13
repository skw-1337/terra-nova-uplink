# Test of the co-op guest's keys (controls.gd key_map, viewer.gd _play_scancode), without the game: a Counter-Strike
# player on an AZERTY keyboard (Z Q S D to move, Crouch on left Ctrl, Shift left as the Bound, Space the jets, Use ASF
# on E, weapons on the number row & e " ' , a few commands on grey keys and Alt).
# Each physical key is turned as his window does and the code sent to the host's bridge is checked against the one
# the bridge knows for that command (live/coop_guest.py read_input: 29 crouch, 2A Shift = Bound, 39 jets, 02-05
# weapons, 11 / 1F / 1E / 20 moves, 1C dropship, 14 next target). Then the presses and their releases (and Alt-Tab:
# _play_release_all) as packets; both Shift keys let go in any order and two keys on one command (Ctrl and ²); Alt
# held looks around unless a command is on it. With TN_COOP_KEYS_EXT=0, the old turning: the gaps (Crouch on Ctrl,
# grey keys).
# A command on Ctrl, Shift or Alt alone is Uplink's alone (controls.gd mod_binds: viewer.cfg [keys] mod_<id>): never
# in TNPlus.ini, which a host's or a solo game's TN+ reads on the same PC. Checked: the lone modifiers an older Uplink
# wrote into TNPlus.ini move to viewer.cfg and leave both TN+ copies (tnplus\ and tnplus_coop\) at the next save; a new
# one goes to viewer.cfg only; the panel shows both ("Ctrl, ²"); a preset or a reset clears them; a host's window
# neither shows, changes nor turns them. Then Uplink's "Counter-Strike (AZERTY)" preset (controls.gd PRESET_CS): TN+'s
# AZERTY keys and the wheel on weapons 1 / 2 in TNPlus.ini, its left Ctrl Crouch one of those Uplink-only binds; and
# the same preset on each of TN+'s modern layouts (QWERTY, AZERTY, QWERTZ, Dvorak, Colemak): saved, read again as its
# own, left by a key changed or another preset, and an older viewer.cfg's uplink_preset = cs still AZERTY's.
# Files: only its own, in a folder of Godot's user folder (TN_TNPLUS_INI, TN_TNPLUS_HOME, TN_VIEWER_CFG point there:
# the real viewer.cfg and TNPlus.ini are never opened), removed at the end. It refuses to run unless Godot's user
# folder is a private one under TEMP (APPDATA set to a temporary folder) or on a CI runner. No port, no window.
#   APPDATA=<temp folder> godot --headless --path . --script res://live/test_coop_keys.gd
extends SceneTree

var Controls: GDScript                                    # (loaded after viewer.gd: its preloads first)

var fails := 0
var checks := 0
var dir := ""                                             # the test's own folder (in Godot's user folder)

# TNPlus.ini as an older Uplink wrote it (key_game_<id> = scancode, the grey block as 0x80 + code), Ctrl / Alt alone
# among them (c8701be: Crouch on left Ctrl 1D, Next target on right Ctrl 9D, Squad info on left Alt 38)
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
const LONE := ["1D", "9D", "2A", "36", "38", "B8"]       # Ctrl, Shift, Alt alone as TN+ reads them

# physical key, location (Ctrl / Shift / Alt), what it is for him, the code the bridge must get (0: nothing sent)
const CASES := [
	[KEY_CTRL, KEY_LOCATION_LEFT, "Crouch on left Ctrl", 0x29],
	[KEY_QUOTELEFT, 0, "Crouch's key in TNPlus.ini (left of 1): Crouch too", 0x29],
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
	[KEY_T, 0, "T, Next target's key in TNPlus.ini: Next target too", 0x14],
	[KEY_UP, 0, "Call squadmate 1 on the up arrow", 0x3B],
	[KEY_ALT, KEY_LOCATION_LEFT, "Squad info on left Alt", 0x43],
	[KEY_ALT, KEY_LOCATION_RIGHT, "Alt Gr (nothing on it): as itself", 0xE038],
]


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# Godot's user folder: a private one (APPDATA under TEMP / TMP), or a CI runner's
static func _private_user_dir() -> bool:
	if OS.get_environment("CI") != "":
		return true
	var ud := OS.get_user_data_dir().replace("\\", "/").to_lower()
	for t in ["TEMP", "TMP"]:
		var tmp := OS.get_environment(t).replace("\\", "/").to_lower().trim_suffix("/")
		if tmp != "" and ud.begins_with(tmp + "/"):
			return true
	return false


func _initialize() -> void:
	if not _private_user_dir():
		print("REFUSED: Godot's user folder is %s: run with APPDATA (and LOCALAPPDATA) set to a temporary folder" % OS.get_user_data_dir())
		quit(2)
		return
	dir = OS.get_user_data_dir().path_join("test_coop_keys")
	_rmtree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	OS.set_environment("TN_VIEWER_CFG", dir.path_join("viewer.cfg"))      # (never the real viewer.cfg)
	OS.set_environment("TN_TNPLUS_HOME", dir.path_join("none"))           # (never a real TN+)
	load("res://scripts/viewer.gd")
	Controls = load("res://scripts/controls.gd")
	_check(Controls.cfg_file() == dir.path_join("viewer.cfg"), "viewer.cfg: the test's own (%s)" % Controls.cfg_file())
	var ini := dir.path_join("TNPlus.ini")
	_write(ini, INI)
	OS.set_environment("TN_TNPLUS_INI", ini)
	_run(true)
	_run(false)
	_releases()
	_saved(ini)
	_both_copies()
	_host()
	_cs()
	_cs_layouts()
	OS.set_environment("TN_TNPLUS_INI", "")
	OS.set_environment("TN_TNPLUS_HOME", "")
	OS.set_environment("TN_VIEWER_CFG", "")
	OS.set_environment("TN_COOP_KEYS_EXT", "")
	_rmtree(dir)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


static func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text.replace("\n", "\r\n"))
	f.close()


static func _rmtree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_rmtree(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


# a guest's model, as uplink_menu.gd makes it
func _guest_model() -> RefCounted:
	var m: RefCounted = Controls.new()
	m.guest = true
	return m


func _viewer(ext: bool) -> Node:
	OS.set_environment("TN_COOP_KEYS_EXT", "1" if ext else "0")
	var s := GDScript.new()
	s.source_code = ("extends \"res://scripts/viewer.gd\"\nvar sent := []\nvar alt := false\n"
			+ "func _play_send(b: PackedByteArray) -> void:\n\tsent.append(b)\n"
			+ "func _alt_down() -> bool:\n\treturn alt\n")             # (Alt held or not, as the test says)
	s.reload()
	var v: Node = s.new()
	v.guest_win = true
	v.keys_ext = ext
	v.key_map = _guest_model().key_map()                    # (as uplink_menu.gd gives it)
	return v


func _key(k: Key, loc: int, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.location = loc as KeyLocation
	e.pressed = down
	return e


# the key_game_ lines of a TNPlus.ini on Ctrl, Shift or Alt alone (with or without a modifier before)
static func _lone_lines(text: String) -> Array:
	var bad := []
	for l in text.split("\n"):
		var kv := l.strip_edges().split("=")
		if kv.size() == 2 and kv[0].strip_edges().begins_with("key_game_"):
			var v := kv[1].strip_edges().to_upper()
			if v.get_slice("+", v.get_slice_count("+") - 1) in LONE:
				bad.append(l.strip_edges())
	return bad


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
				"Call squadmate 1 on the up arrow", "Squad info on left Alt", "Enter, Call dropship's own key, now nobody's"]
		for w in want:
			var seen := false
			for m in missed:
				seen = seen or (m as String).begins_with(w)
			_check(seen, "as before (TN_COOP_KEYS_EXT=0): %s did not reach the bridge" % w)
		_check(missed.size() == want.size(), "as before: only those (%d, %d expected)" % [missed.size(), want.size()])
		_check(v._play_scancode(_key(KEY_CTRL, KEY_LOCATION_LEFT, true)) == 0x1D, "as before: left Ctrl sent as Ctrl")
	# Alt held looks around (his free look) unless a command is on an Alt key
	_check(v.key_map.has(0x38) == ext, "Squad info on Alt in his key map: %s" % ("yes" if ext else "no (as before)"))
	_check(v._guest_alt_look() == false, "Alt not held: no look")
	v.alt = true
	_check(v._guest_alt_look() == (not ext),
			"Alt held: %s" % ("no look (Squad info on it)" if ext else "the look, as before"))
	v.key_map.erase(0x38)
	_check(v._guest_alt_look() == true, "Alt held, no command on Alt: the look")
	v.free()


# presses and releases as the bridge gets them ('K' code down / up), and Alt-Tab with keys held
func _releases() -> void:
	print("--- presses, releases, Alt-Tab")
	var v := _viewer(true)
	var hold := func(k: Key, loc: int, down: bool) -> void:
		v._play_key_event(_key(k, loc, down))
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
	_two_shifts(true)
	_two_shifts(false)
	_two_keys()


static func _sent(v: Node) -> Array:
	var got := []
	for b in v.sent:
		got.append("%X%s" % [b.decode_u16(1), "+" if b[3] else "-"])
	v.sent.clear()
	return got


# both Shift keys held, Windows telling only of the last one let go (either one), or of both: nothing stays down.
# With TN_COOP_KEYS_EXT, Crouch on left Shift alone (viewer.cfg mod_crouch = 2A), right Shift the Bound
func _two_shifts(ext: bool) -> void:
	print("--- both Shift keys held, Crouch on left Shift: %s" % ("on" if ext else "TN_COOP_KEYS_EXT=0"))
	var l := "29" if ext else "2A"
	for last in [KEY_LOCATION_RIGHT, KEY_LOCATION_LEFT, 0]:
		var v := _viewer(ext)
		v.key_map[0x2A] = 0x29
		v._play_key_event(_key(KEY_SHIFT, KEY_LOCATION_LEFT, true))
		v._play_key_event(_key(KEY_SHIFT, KEY_LOCATION_RIGHT, true))
		var what := "both let go, told of each"
		if last == 0:
			v._play_key_event(_key(KEY_SHIFT, KEY_LOCATION_LEFT, false))
			v._play_key_event(_key(KEY_SHIFT, KEY_LOCATION_RIGHT, false))
		else:
			v._play_key_event(_key(KEY_SHIFT, last, false))
			what = "told only of the %s one" % ("right" if last == KEY_LOCATION_RIGHT else "left")
		var got := _sent(v)
		_check(got.slice(0, 2) == [l + "+", "36+"] and got.has(l + "-") and got.has("36-"),
				"left, right Shift down, %s: %s" % [what, got])
		_check(v.play_held.is_empty() and v.key_holders.is_empty() and v.shift_down.is_empty(), "... nothing left held")
		v.free()


# two keys on one command: Crouch on left Ctrl alone and on its TN+ key (²). Held on Ctrl, a tap of ² keeps it down
# (with TN_COOP_CROUCH_HOLD he stays crouched); up with the last of the two let go, in either order
func _two_keys() -> void:
	print("--- Crouch on left Ctrl and on ²")
	var v := _viewer(true)
	v._play_key_event(_key(KEY_CTRL, KEY_LOCATION_LEFT, true))
	v._play_key_event(_key(KEY_QUOTELEFT, 0, true))
	v._play_key_event(_key(KEY_QUOTELEFT, 0, false))
	_check(_sent(v) == ["29+"] and v.key_holders.has(0x29), "Ctrl held, a tap of ²: Crouch still held")
	v._play_key_event(_key(KEY_CTRL, KEY_LOCATION_LEFT, false))
	_check(_sent(v) == ["29-"] and v.key_holders.is_empty(), "... let go with Ctrl")
	v._play_key_event(_key(KEY_QUOTELEFT, 0, true))
	v._play_key_event(_key(KEY_CTRL, KEY_LOCATION_LEFT, true))
	v._play_key_event(_key(KEY_CTRL, KEY_LOCATION_LEFT, false))
	_check(_sent(v) == ["29+"], "² held, a tap of Ctrl: Crouch still held")
	v._play_key_event(_key(KEY_QUOTELEFT, 0, false))
	_check(_sent(v) == ["29-"] and v.play_held.is_empty(), "... let go with ²")
	v.free()


# the Controls page's changes: Ctrl alone into viewer.cfg (and the old file's lone modifiers moved there), an arrow
# into TNPlus.ini; read back the same
func _saved(ini: String) -> void:
	print("--- a lone modifier in viewer.cfg, never in TNPlus.ini")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var m := _guest_model()
	_check(m.moved_from_ini == {"crouch": 0x1D, "tnext": 0xE01D, "squadinfo": 0x38},
			"read: the old file's lone modifiers taken as Uplink's (%s)" % [m.moved_from_ini])
	_check(m.find("crouch")["key"] == [0x29, 0] and m.find("tnext")["key"] == [0x14, 0],
			"... their commands back on their own keys for TN+")
	var t_name: String = m.key_text(m.find("crouch"))
	_check(t_name.begins_with("Ctrl, ") and t_name.length() > 6, "the panel shows both: \"%s\"" % t_name)
	_check(m.key_text(m.find("tnext")).begins_with("Right Ctrl, "), "... \"%s\"" % m.key_text(m.find("tnext")))
	m.set_key("crouch", [0xE01D, 0])                         # right Ctrl: off Next target onto Crouch
	m.set_key("tnext", [0x1D, 0])
	m.set_key("sq2", [0xE050, 0])
	m.set_key("o_attack", [0x38, 0])                         # (an order, on Alt + a key: not on one alone)
	_check(m.mod_binds.get("crouch", 0) == 0xE01D and m.mod_binds.get("tnext", 0) == 0x1D and not m.mod_binds.has("o_attack"),
			"Crouch on right Ctrl, Next target on left Ctrl, no order on Alt alone (%s)" % [m.mod_binds])
	_check(m.find("o_attack")["key"] == m.find("o_attack")["def"], "... the order's key unchanged")
	_check(m.conflicts().has("bound") == false, "no clash shown")
	_check(m.save_tnplus(), "saved")
	m.save_uplink()
	var t := FileAccess.get_file_as_string(ini)
	_check(_lone_lines(t).is_empty() and not "key_game_crouch" in t and not "key_game_tnext" in t and not "key_game_squadinfo" in t,
			"TNPlus.ini: no Ctrl / Shift / Alt alone, Crouch, Next target, Squad info as they come there %s" % [_lone_lines(t)])
	_check("key_game_sq2 = D0" in t and "key_game_drop = 9C" in t, "TNPlus.ini: the grey keys written as TN+ writes them")
	var vc := ConfigFile.new()
	vc.load(Controls.cfg_file())
	_check(str(vc.get_value("keys", "mod_crouch", "")) == "E01D" and str(vc.get_value("keys", "mod_tnext", "")) == "1D"
			and str(vc.get_value("keys", "mod_squadinfo", "")) == "38",
			"viewer.cfg [keys]: mod_crouch = E01D, mod_tnext = 1D, mod_squadinfo = 38")
	var m2 := _guest_model()
	var km: Dictionary = m2.key_map()
	_check(km.get(0xE01D, -1) == 0x29 and km.get(0x1D, -1) == 0x14 and km.get(0xE050, -1) == 0x3C and km.get(0x38, -1) == 0x43,
			"read back: right Ctrl crouch, left Ctrl next target, down arrow squadmate 2, left Alt squad info")
	_check(not km.has(0x29) and not km.has(0x14), "Crouch's and Next target's own keys still theirs")
	_check(m2.moved_from_ini.is_empty(), "nothing left to move from TNPlus.ini")
	# another key pressed for it replaces both; Backspace: none at all
	m2.set_key("crouch", [0x2F, 0])
	_check(not m2.mod_binds.has("crouch") and m2.key_text(m2.find("crouch")) == m2.name_of([0x2F, 0]), "Crouch on V: right Ctrl gone")
	m2.set_key("tnext", [0, 0])
	_check(not m2.mod_binds.has("tnext"), "Next target: none (Backspace): left Ctrl gone")
	# one command per modifier
	m2.set_key("jump", [0x38, 0])
	_check(m2.mod_binds.get("jump", 0) == 0x38 and not m2.mod_binds.has("squadinfo"), "left Alt onto the jets: off Squad info")
	# TN_COOP_KEYS_EXT=0: kept, but neither shown nor turned
	OS.set_environment("TN_COOP_KEYS_EXT", "0")
	_check(not m2.key_map().has(0x38) and m2.key_text(m2.find("jump")) == m2.name_of(m2.find("jump")["key"]),
			"TN_COOP_KEYS_EXT=0: not turned, not shown")
	m2.set_key("w4", [0x2A, 0])                              # (left Shift, the Bound's: a clash only when turned)
	_check(not m2.conflicts().has("w4") and not m2.conflicts().has("bound"), "TN_COOP_KEYS_EXT=0: no clash from them (%s)" % [m2.conflicts()])
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	_check(m2.conflicts().has("w4") and m2.conflicts().has("bound"), "... on again: the clash with the Bound")
	m2.mod_binds.erase("w4")
	# a preset, a reset: gone
	m2.apply_preset(1)
	_check(m2.mod_binds.is_empty() and m2.current_preset() == 1, "a preset picked: no Uplink-only bind left")
	m2.set_key("crouch", [0x1D, 0])
	_check(m2.current_preset() == -1, "Ctrl alone on Crouch over QWERTY: custom keys")
	OS.set_environment("TN_COOP_KEYS_EXT", "0")
	_check(m2.current_preset() == 1, "... TN_COOP_KEYS_EXT=0 (not turned): QWERTY still")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	m2.reset()
	_check(m2.mod_binds.is_empty(), "Reset all to defaults: none left")
	m2.save_uplink()
	vc = ConfigFile.new()
	vc.load(Controls.cfg_file())
	var left := []
	for k in (vc.get_section_keys("keys") if vc.has_section("keys") else PackedStringArray()):
		if str(k).begins_with("mod_"):
			left.append(k)
	_check(left.is_empty(), "... and none in viewer.cfg once saved %s" % [left])


# both TN+ copies of this Uplink (tnplus\ and tnplus_coop\): neither ever gets a lone modifier, the old ones cleaned
func _both_copies() -> void:
	print("--- tnplus\\ and tnplus_coop\\")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	OS.set_environment("TN_TNPLUS_INI", "")
	var home := dir.path_join("comp")
	OS.set_environment("TN_TNPLUS_HOME", home)
	var a := home.path_join("tnplus").path_join("TNPlus.ini")
	var b := home.path_join("tnplus_coop").path_join("TNPlus.ini")
	DirAccess.make_dir_recursive_absolute(a.get_base_dir())
	DirAccess.make_dir_recursive_absolute(b.get_base_dir())
	_write(a, "sound = 1\nkeys_version = 4\nkey_game_crouch = 1D\nkey_game_jump = 2A\nkey_game_w1 = 36\nkey_game_sq1 = B8\n")
	_write(b, "coop_only = 7\nkeys_version = 4\nkey_game_tnext = 9D\nkey_game_crouch = 38\n")
	var m := _guest_model()
	_check(m.ini_path == a, "reads tnplus\\ first")
	m.set_key("sq3", [0x36, 0])                              # right Shift: off weapon 1 onto squadmate 3
	m.set_key("w4", [0x2A, 0])                               # left Shift (the Bound's): weapon 4
	_check(m.conflicts().has("w4") and m.conflicts().has("bound"), "left Shift on weapon 4: a clash with the Bound shown")
	_check(m.save_tnplus(), "saved")
	m.save_uplink()
	for p in [a, b]:
		var t := FileAccess.get_file_as_string(p)
		_check(_lone_lines(t).is_empty() and not "key_game_crouch" in t and not "key_game_jump" in t and not "key_game_w1" in t
				and not "key_game_sq1" in t and not "key_game_tnext" in t and not "key_game_sq3" in t and not "key_game_w4" in t,
				"%s: no Ctrl / Shift / Alt alone %s" % [p.get_base_dir().get_file(), _lone_lines(t)])
	_check("sound = 1" in FileAccess.get_file_as_string(a) and "coop_only = 7" in FileAccess.get_file_as_string(b),
			"their other settings kept")
	var vc := ConfigFile.new()
	vc.load(Controls.cfg_file())
	var got := {}
	for k in vc.get_section_keys("keys"):
		if str(k).begins_with("mod_"):
			got[str(k)] = str(vc.get_value("keys", k))
	_check(got == {"mod_crouch": "1D", "mod_sq1": "E038", "mod_sq3": "36", "mod_w4": "2A"},
			"viewer.cfg: Uplink's own, one command per modifier (right Shift off weapon 1, left Shift off the jets) %s" % [got])
	var km: Dictionary = _guest_model().key_map()
	_check(km.get(0x1D, -1) == 0x29 and km.get(0xE038, -1) == 0x3B and km.get(0x36, -1) == 0x3D and km.get(0x2A, -1) == 0x05,
			"his key map: left Ctrl crouch, Alt Gr squadmate 1, right Shift squadmate 3, left Shift weapon 4 (%s)" % [km])
	OS.set_environment("TN_TNPLUS_HOME", dir.path_join("none"))


# a host's (or solo) window: TN+'s keys only; the guest's Uplink-only binds neither shown, changed nor turned, and
# kept in viewer.cfg as they are
func _host() -> void:
	print("--- a host's window")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var ini := dir.path_join("host_TNPlus.ini")
	_write(ini, "keys_version = 4\n")
	OS.set_environment("TN_TNPLUS_INI", ini)
	var cfg := ConfigFile.new()
	cfg.set_value("keys", "mod_crouch", "1D")
	cfg.set_value("keys", "mod_squadinfo", "38")
	cfg.save(Controls.cfg_file())
	var h: RefCounted = Controls.new()                       # (guest false: uplink_menu.gd's for a host)
	_check(h.key_text(h.find("crouch")) == h.name_of([0x29, 0]), "Crouch shown on its TN+ key only: \"%s\"" % h.key_text(h.find("crouch")))
	_check(not h.key_map().has(0x1D) and not h.key_map().has(0x38), "no Ctrl / Alt alone in its key map")
	_check(h.conflicts().is_empty(), "no clash from them")
	h.set_key("bound", [0x36, 0])
	h.set_key("crouch", [0x1D, 0])
	_check(h.find("crouch")["key"] == [0x29, 0] and h.find("bound")["key"] == [0x2A, 0] and h.mod_binds == {"crouch": 0x1D, "squadinfo": 0x38},
			"a Ctrl / Shift alone given there: nothing changes")
	h.set_key("crouch", [0x2F, 0])
	h.apply_preset(2)
	h.reset()
	_check(h.save_tnplus(), "saved")
	h.save_uplink()
	_check(_lone_lines(FileAccess.get_file_as_string(ini)).is_empty(), "its TNPlus.ini: no lone modifier")
	var vc := ConfigFile.new()
	vc.load(Controls.cfg_file())
	_check(str(vc.get_value("keys", "mod_crouch", "")) == "1D" and str(vc.get_value("keys", "mod_squadinfo", "")) == "38",
			"its keys changed, a preset, a reset: the guest's binds still in viewer.cfg")
	var g := _guest_model()
	_check(g.key_map().get(0x1D, -1) == 0x29 and g.key_map().get(0x38, -1) == 0x43, "... and his window has them")
	# an older Uplink's lone modifier in TNPlus.ini, read in a host's window: moved too, the file cleaned
	_write(ini, "keys_version = 4\nkey_game_jump = 1D\n")
	cfg = ConfigFile.new()
	cfg.save(Controls.cfg_file())
	var h2: RefCounted = Controls.new()
	_check(h2.find("jump")["key"] == [0x39, 0], "host: an old Ctrl alone on the jets read as their own key (Space)")
	h2.save_tnplus()
	h2.save_uplink()
	vc = ConfigFile.new()
	vc.load(Controls.cfg_file())
	_check(_lone_lines(FileAccess.get_file_as_string(ini)).is_empty() and str(vc.get_value("keys", "mod_jump", "")) == "1D",
			"host saved: gone from TNPlus.ini, kept for the guest in viewer.cfg")
	DirAccess.remove_absolute(ini)


const AZ := 2                                             # TN+'s AZERTY layout
const CS := 7                                             # Counter-Strike (AZERTY): Controls.cs_preset(AZ)


# Uplink's Counter-Strike (AZERTY) preset, from TN+'s keys as they come
func _cs() -> void:
	print("--- the Counter-Strike (AZERTY) preset")
	var cfg_path: String = Controls.cfg_file()
	var ini := dir.path_join("cs_TNPlus.ini")
	_write(ini, "sound = 0\nkeys_version = 4\n")
	OS.set_environment("TN_TNPLUS_INI", ini)
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var c0 := ConfigFile.new()
	c0.save(cfg_path)
	var m := _guest_model()
	_check(Controls.PRESET_CS == 6 and Controls.PRESET_COUNT == 11 and Controls.LAYOUT_NAMES.size() == 6 and Controls.cs_preset(AZ) == CS,
			"ids 6-10 after TN+'s six layouts (theirs unchanged), AZERTY's 7")
	m.apply_preset(CS)
	_check(m.current_preset() == CS and m.cs_on() and m.mod_binds == {"crouch": 0x1D},
			"picked: it is the preset now, left Ctrl on Crouch as an Uplink-only bind")
	_check(m.key_text(m.find("crouch")).begins_with("Ctrl, "), "the panel: \"%s\"" % m.key_text(m.find("crouch")))
	_check(m.save_tnplus(), "saved")
	m.save_uplink()
	var t := FileAccess.get_file_as_string(ini)
	_check("keys_layout = AZERTY" in t and "mouse_w1 = WHEELUP" in t and "mouse_w2 = WHEELDOWN" in t and "sound = 0" in t,
			"TNPlus.ini: keys_layout = AZERTY (TN+'s name), the wheel on weapons 1 / 2, its other settings kept")
	var bad := _lone_lines(t)
	_check(bad.is_empty() and not "key_game_crouch" in t and not "key_game_bound" in t and not "key_game_jump" in t
			and not "key_game_w1" in t and not "key_game_w4" in t,
			"TNPlus.ini: no Ctrl / Shift / Alt alone (TN+'s Crouch, Bound, jets, weapons as they come) %s" % [bad])
	var az: Dictionary = m.preset_keys(AZ)
	_check(m.preset_keys(CS) == az and m.find("crouch")["key"] == [0x29, 0], "TN+'s part: AZERTY's keys, Crouch on its own key")
	var vc := ConfigFile.new()
	vc.load(cfg_path)
	_check(str(vc.get_value("keys", "uplink_preset", "")) == "cs" and str(vc.get_value("keys", "mod_crouch", "")) == "1D",
			"viewer.cfg [keys] uplink_preset = cs, mod_crouch = 1D")
	# a restart: read again from the files
	var m2 := _guest_model()
	var km: Dictionary = m2.key_map()
	_check(m2.current_preset() == CS and km.get(0x1D, -1) == 0x29 and not km.has(0x29),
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
		v._play_key_event(_key(k, loc, down))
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
	var m3 := _guest_model()
	_check(not m3.cs_on() and not m3.key_map().has(0x1D), "TN_COOP_KEYS_EXT=0: no left Ctrl Crouch")
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	# a host's window: AZERTY, no Ctrl
	var h: RefCounted = Controls.new()
	_check(h.current_preset() == AZ and not h.key_map().has(0x1D), "a host's window: AZERTY, no left Ctrl")
	# another key changed by hand: custom keys, his left Ctrl Crouch kept
	m2.set_key("sq1", [0x2F, 0])
	_check(m2.current_preset() == -1 and m2.key_map().get(0x1D, -1) == 0x29, "Squadmate 1 moved by hand: custom keys, left Ctrl still Crouch")
	m2.set_key("sq1", m2.find("sq1")["def"])
	_check(m2.current_preset() == CS, "... put back: the preset again")
	# Crouch moved by hand: its left Ctrl goes (also once saved and read again)
	m2.set_key("crouch", [0x2F, 0])
	_check(m2.current_preset() != CS and not m2.key_map().has(0x1D), "Crouch moved by hand: not the preset, no left Ctrl")
	m2.save_tnplus()
	m2.save_uplink()
	var m4 := _guest_model()
	_check(m4.uplink_preset == "" and m4.mod_binds.is_empty() and not m4.key_map().has(0x1D), "... saved and read again: uplink_preset, mod_crouch cleared")
	# another preset picked from it: its wheel and its Ctrl go too
	m4.apply_preset(CS)
	_check(m4.cs_on(), "picked again")
	m4.apply_preset(AZ)
	_check(m4.uplink_preset == "" and int(m4.find("w1")["mouse"]) == 0 and int(m4.find("w2")["mouse"]) == 0 and m4.mod_binds.is_empty()
			and m4.current_preset() == AZ, "AZERTY picked from it: the wheel off weapons 1 / 2, no Ctrl, AZERTY")
	m4.apply_preset(CS)
	m4.reset()
	_check(m4.uplink_preset == "" and m4.mod_binds.is_empty() and not m4.key_map().has(0x1D), "Reset all to defaults: not the preset")
	# viewer.cfg of the Uplink before mod_ lines (uplink_preset = cs only): still his left Ctrl Crouch
	m.apply_preset(CS)
	m.save_tnplus()
	var old := ConfigFile.new()
	old.set_value("keys", "uplink_preset", "cs")
	old.save(cfg_path)
	var m5 := _guest_model()
	_check(m5.current_preset() == CS and m5.key_map().get(0x1D, -1) == 0x29, "an older viewer.cfg (uplink_preset = cs): the preset, left Ctrl Crouch")
	DirAccess.remove_absolute(ini)


# the Counter-Strike preset on each of TN+'s modern layouts (QWERTY, AZERTY, QWERTZ, Dvorak, Colemak): the same shape
# on every one (the moves on the keys where W A S D are on QWERTY, Space jets, Shift Bound, weapons on the number row,
# the wheel on weapons 1 / 2, left Ctrl alone on Crouch), kept and read again as its own; an older "cs" stays AZERTY's
func _cs_layouts() -> void:
	print("--- the Counter-Strike preset on each layout")
	var cfg_path: String = Controls.cfg_file()
	var ini := dir.path_join("csl_TNPlus.ini")
	OS.set_environment("TN_TNPLUS_INI", ini)
	OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var names: Array = load("res://scripts/uplink_menu.gd").get_script_constant_map()["CS_PRESET_NAMES"]
	var presets: Array = load("res://scripts/uplink_menu.gd").get_script_constant_map()["KEY_PRESETS"]
	_check(presets.size() == 6 and names == ["Counter-Strike (QWERTY)", "Counter-Strike (AZERTY)", "Counter-Strike (QWERTZ)",
			"Counter-Strike (Dvorak)", "Counter-Strike (Colemak)"], "the menu: five names, TN+'s six presets unchanged")
	var want_ids := ["", "cs_qwerty", "cs", "cs_qwertz", "cs_dvorak", "cs_colemak"]
	var seen := {}
	for l in range(1, 6):
		var lname: String = Controls.LAYOUT_NAMES[l]
		var p: int = Controls.cs_preset(l)
		_check(p == 5 + l and Controls.is_cs(p) and Controls.cs_base(p) == l and not Controls.is_cs(l), "%s: id %d, its layout %d" % [lname, p, l])
		_write(ini, "sound = 0\nkeys_version = 4\n")
		var c0 := ConfigFile.new()
		c0.save(cfg_path)
		var m := _guest_model()
		m.apply_preset(p)
		_check(m.current_preset() == p and m.cs_layout() == l and m.mod_binds == {"crouch": 0x1D}, "%s: picked, it is the preset now" % lname)
		var shape := true
		for kv in [["fwd", 0x11], ["back", 0x1F], ["sidel", 0x1E], ["sider", 0x20], ["jump", 0x39], ["bound", 0x2A],
				["crouch", 0x29], ["w1", 0x02], ["w2", 0x03], ["w3", 0x04], ["w4", 0x05]]:
			if m.find(kv[0])["key"] != [kv[1], 0]:
				shape = false
				print("     %s: %s on %s" % [lname, kv[0], m.find(kv[0])["key"]])
		_check(shape and m.preset_keys(p) == m.preset_keys(l), "%s: the moves on W A S D's places, Space jets, Shift Bound, weapons 1-4 on 1-4, TN+'s part its layout's" % lname)
		seen[str(m.preset_keys(l))] = seen.get(str(m.preset_keys(l)), []) + [lname]
		_check(m.save_tnplus(), "%s: saved" % lname)
		m.save_uplink()
		var t := FileAccess.get_file_as_string(ini)
		_check(("keys_layout = %s" % lname) in t and "mouse_w1 = WHEELUP" in t and "mouse_w2 = WHEELDOWN" in t and _lone_lines(t).is_empty()
				and not "key_game_crouch" in t, "%s: TNPlus.ini keys_layout = %s, the wheel on weapons 1 / 2, no Ctrl alone" % [lname, lname])
		var vc := ConfigFile.new()
		vc.load(cfg_path)
		_check(str(vc.get_value("keys", "uplink_preset", "")) == want_ids[l] and str(vc.get_value("keys", "mod_crouch", "")) == "1D",
				"%s: viewer.cfg uplink_preset = %s, mod_crouch = 1D" % [lname, want_ids[l]])
		var m2 := _guest_model()
		var km: Dictionary = m2.key_map()
		_check(m2.current_preset() == p and m2.uplink_preset == want_ids[l] and km.get(0x1D, -1) == 0x29 and int(m2.find("w1")["mouse"]) == 4
				and int(m2.find("w2")["mouse"]) == 5, "%s: after a restart, still that preset, left Ctrl -> Crouch, the wheel" % lname)
		var v := _viewer(true)
		v.key_map = km
		var sent := []
		for k in [[KEY_CTRL, KEY_LOCATION_LEFT], [KEY_W, 0], [KEY_A, 0], [KEY_S, 0], [KEY_D, 0], [KEY_SPACE, 0],
				[KEY_SHIFT, KEY_LOCATION_LEFT], [KEY_1, 0], [KEY_2, 0]]:
			sent.append(v._play_scancode(_key(k[0], k[1], true)))
			v._play_scancode(_key(k[0], k[1], false))
		v.free()
		_check(sent == [0x29, 0x11, 0x1E, 0x1F, 0x20, 0x39, 0x2A, 0x02, 0x03], "%s: his window sends Crouch, the moves, jets, Bound, weapons 1 / 2 %s" % [lname, sent])
		# a host's window on the same files: that layout, no left Ctrl
		var h: RefCounted = Controls.new()
		_check(h.current_preset() == l and not h.key_map().has(0x1D), "%s: a host's window shows %s, no left Ctrl" % [lname, lname])
		# another key by hand: custom; back: the preset again; another CS layout, then its own modern one
		m2.set_key("sq1", [0x2F, 0])
		_check(m2.current_preset() == -1 and m2.key_map().get(0x1D, -1) == 0x29, "%s: a key moved by hand: custom keys, left Ctrl kept" % lname)
		m2.set_key("sq1", m2.find("sq1")["def"])
		_check(m2.current_preset() == p, "%s: ... put back: the preset again" % lname)
		var other: int = Controls.cs_preset(l % 5 + 1)
		m2.apply_preset(other)
		_check(m2.current_preset() == other and m2.uplink_preset == want_ids[l % 5 + 1] and m2.mod_binds == {"crouch": 0x1D}, "%s: another layout's Counter-Strike picked from it" % lname)
		m2.apply_preset(p)
		m2.apply_preset(l)
		_check(m2.current_preset() == l and m2.uplink_preset == "" and int(m2.find("w1")["mouse"]) == 0 and int(m2.find("w2")["mouse"]) == 0
				and m2.mod_binds.is_empty(), "%s: its modern preset picked from it: the wheel and left Ctrl go" % lname)
		m2.save_tnplus()
		m2.save_uplink()
		var vc3 := ConfigFile.new()
		vc3.load(cfg_path)
		_check(str(vc3.get_value("keys", "uplink_preset", "x")) == "" and not vc3.has_section_key("keys", "mod_crouch"),
				"%s: ... saved: uplink_preset, mod_crouch cleared (%s, %s)" % [lname, vc3.get_value("keys", "uplink_preset", "x"), vc3.get_value("keys", "mod_crouch", "-")])
		# TN_COOP_KEYS_EXT=0: not offered (the menu shows its layout), no left Ctrl
		m2.apply_preset(p)
		OS.set_environment("TN_COOP_KEYS_EXT", "0")
		_check(not m2.cs_on() and not m2.key_map().has(0x1D), "%s: TN_COOP_KEYS_EXT=0, no left Ctrl Crouch" % lname)
		OS.set_environment("TN_COOP_KEYS_EXT", "1")
	var same := []
	for k in seen:
		if seen[k].size() > 1:
			same.append(seen[k])
	print("     layouts giving the same TN+ keys: %s" % [same])
	# older files: what the tip before this wrote (uplink_preset = cs + mod_crouch = 1D, keys_layout = AZERTY), and
	# the very first (uplink_preset = cs alone): Counter-Strike (AZERTY), kept as "cs"
	for with_mod in [true, false]:
		var m := _guest_model()
		m.apply_preset(CS)
		m.save_tnplus()
		var old := ConfigFile.new()
		old.set_value("keys", "uplink_preset", "cs")
		if with_mod:
			old.set_value("keys", "mod_crouch", "1D")
		old.save(cfg_path)
		var m5 := _guest_model()
		_check(m5.current_preset() == CS and m5.cs_layout() == AZ and m5.key_map().get(0x1D, -1) == 0x29,
				"an older viewer.cfg (uplink_preset = cs%s): Counter-Strike (AZERTY)" % (", mod_crouch = 1D" if with_mod else " alone"))
		m5.save_uplink()
		var vc2 := ConfigFile.new()
		vc2.load(cfg_path)
		_check(str(vc2.get_value("keys", "uplink_preset", "")) == "cs", "... saved again: still uplink_preset = cs")
	_check(Controls.cs_layout_of("cs") == 2 and Controls.cs_layout_of("CS_QWERTY") == 1 and Controls.cs_layout_of("cs_colemak") == 5
			and Controls.cs_layout_of("") == -1 and Controls.cs_layout_of("cs_azerty") == -1 and Controls.cs_layout_of("csx") == -1, "uplink_preset names read")
	# a saved name whose keys are another layout's: the keys decide (cs_qwerty written, AZERTY's keys): AZERTY's
	var m6 := _guest_model()
	m6.apply_preset(CS)
	m6.save_tnplus()
	var odd := ConfigFile.new()
	odd.set_value("keys", "uplink_preset", "cs_qwerty")
	odd.set_value("keys", "mod_crouch", "1D")
	odd.save(cfg_path)
	_check(_guest_model().current_preset() == CS, "uplink_preset = cs_qwerty with AZERTY's keys: Counter-Strike (AZERTY), as the keys are")
	DirAccess.remove_absolute(ini)

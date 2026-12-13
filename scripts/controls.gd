# Every key of Terra Nova Uplink, as one model for the in-game menu's Controls page (uplink_menu.gd). The list is
# data/controls.txt, which the launcher's Controls page reads as well (TerraNovaUplink.cs, Controls), with the same
# rules:
# - the game's commands are Terra Nova Plus's (its TNPlus.ini next to this Uplink: tnplus\, else tnplus_coop\):
#   key_game_<id> = [SHIFT+|CTRL+|ALT+]scancode, written only when not as it comes, mouse_<id> = MID / M4 / M5 /
#   WHEELUP / WHEELDOWN / PGUP..., its own keys key_freelook... Read as TN+ reads them (its keys' version 4: freelook
#   on F and Centre view without a key; settings with keys from before keep freelook on Y, Centre view on F, and a
#   plain game key on one of TN+'s own goes to a spare key). TN+ reads its settings when the game starts: a host's
#   game keys change at the next start, or at once with the menu's Apply (the bridge writes TN+'s key table again in
#   the running game, live/tnp_keys.py); a guest's are turned by his own Uplink (the viewer's key_map): at once.
#   The key lines are written into every TN+ of this Uplink (tnplus\ and tnplus_coop\, as the launcher's SyncKeys
#   does when it hosts): the game that runs reads the same keys, and its next start keeps them.
# - presets: TN+'s keyboard layouts (TNPlusKeys.cs LayoutChords: the game's own keys, or moves on W A S D / Z Q S D
#   with the letter shortcuts where the keyboard prints them), applied to the game's commands (apply_preset).
# - Uplink's own keys are the launcher's (TN_KEY_* when it starts this window). A change made here is kept in this
#   Uplink's viewer.cfg, [launcher] key_<id>, with the time it was made: the launcher takes it over (it reads that
#   section when it starts and whenever its window comes to the front) and gives it again at the next start.
# Keys are physical places (a key's position, as the game reads them): AZERTY or QWERTY, the same command stays on
# the same key; its name is the one printed there on this keyboard.
extends RefCounted

const CFG := "user://viewer.cfg"
const SPARE := [0x25, 0x26, 0x27, 0x08, 0x09, 0x0A, 0x0B]      # TN+: a game key on one of its own goes to the first free
# TN+'s layout presets (TNPlusKeys.cs: LAYOUT_NAMES, LAYOUT_ROWS, LETTER_KEYS), its commands in its own order
const LAYOUT_NAMES := ["GAME", "QWERTY", "AZERTY", "QWERTZ", "DVORAK", "COLEMAK"]
const LAYOUT_ROWS := [["QWERTYUIOP", "ASDFGHJKL;", "ZXCVBNM"], ["AZERTYUIOP", "QSDFGHJKLM", "WXCVBN"],
		["QWERTZUIOP", "ASDFGHJKL\u00d6", "YXCVBNM"], ["',.PYFGCRL", "AOEUIDHTNS", ";QJKXBMWVZ"],
		["QWFPGJLUY;", "ARSTDHNEIO", "ZXCVBKM"]]
const LETTER_KEYS := [["full", "G"], ["ir", "I"], ["recentre", "N"], ["v360", "B"], ["maphud", "M"], ["pause", "P"],
		["tnext", "T"], ["tprev", "Y"], ["o_attack", "A"], ["o_cover", "C"], ["o_caution", "D"], ["o_form", "F"],
		["o_hold", "H"], ["o_follow", "M"], ["o_nav", "N"], ["o_pickup", "P"], ["o_retreat", "R"],
		["o_status", "S"], ["o_target", "T"], ["exit", "X"]]
const TNP_ORDER := ["fwd", "back", "turnl", "turnr", "stop", "sidel", "sider", "jump", "crouch", "bound", "lookup",
		"lookdn", "lookl", "lookr", "centre", "v360", "full", "ir", "zoomin", "zoomout", "mfd", "w1", "w2", "w3", "w4",
		"asf", "tnext", "tprev", "sq1", "sq2", "sq3", "sqall", "drop", "o_attack", "o_cover", "o_caution", "o_form",
		"o_hold", "o_follow", "o_nav", "o_pickup", "o_retreat", "o_status", "o_target", "recentre", "maphud", "mapout",
		"mapin", "squadinfo", "sensor", "wrange", "minfo", "d_up", "d_down", "d_recall", "pause", "objectives", "help",
		"exit", "options", "abort"]
const TOOL_IDS := ["freelook", "noclip", "distance", "stereo"]
# Uplink's own presets after TN+'s six: "Counter-Strike (QWERTY)" ... "Counter-Strike (Colemak)", one on each of TN+'s
# modern layouts, for a co-op guest (TN_COOP_KEYS_EXT on). TN+'s part is that layout (the moves on the keys where
# W A S D are on a QWERTY keyboard, Z Q S D on AZERTY: keys are places; Space the jets, Shift the Bound, weapons 1-4 on
# the number row: as they come) with the wheel up / down on weapons 1 / 2 (mouse_w1 / mouse_w2, TN+'s own second
# binds), saved as keys_layout = <that layout>: TN+ only knows its own names. Crouch on left Ctrl is one of the guest's
# Uplink-only binds (mod_binds, below): TN+'s Crouch stays on its own key (the one left of 1), which still crouches the
# guest too. Ids: PRESET_CS + layout - 1 (6 QWERTY, 7 AZERTY, 8 QWERTZ, 9 Dvorak, 10 Colemak; never saved as numbers).
# Kept in viewer.cfg as [keys] uplink_preset = cs_qwerty / cs / cs_qwertz / cs_dvorak / cs_colemak: "cs" stays the
# AZERTY one, the only one an Uplink before this knew (and wrote). Known limit: where Windows' keyboard layout has
# Alt Gr (French AZERTY, German QWERTZ, UK or international QWERTY, Colemak...), Alt Gr comes as left Ctrl + right Alt,
# so Alt Gr crouches the guest; his drone back is then right Ctrl + Home (left Ctrl is his Crouch). A US QWERTY or
# Dvorak layout has a right Alt instead: no such limit there.
const PRESET_CS := 6                               # the first: Counter-Strike (QWERTY)
const PRESET_COUNT := 11
const CS_IDS := ["", "cs_qwerty", "cs", "cs_qwertz", "cs_dvorak", "cs_colemak"]   # by layout (uplink_preset)
# The co-op guest's game commands on Ctrl, Shift or Alt alone (left or right: TN_COOP_KEYS_EXT) are Uplink's alone:
# kept in this Uplink's viewer.cfg, [keys] mod_<id> = 1D / E01D / 2A / 36 / 38 / E038, turned by his window's key map
# (key_map), never written into TNPlus.ini. That file is shared with a host's or a solo game on this PC, and TN+ reads a
# key_game_<id> = 1D from it (its KEYBOARD page refuses one, its ini does not): its key table would turn left Ctrl itself
# into that command there, so its Ctrl chords (drone Ctrl+PgUp / PgDn / Home, abort Ctrl+Esc) could break. The command
# keeps its TN+ key (shown as "Ctrl, ²"), which still works for him too. One command per modifier, one modifier per
# command; in his window another key pressed for the command, a preset or Reset all to defaults takes it away. Only a
# guest's window (guest, set by uplink_menu.gd) shows, changes and turns them; a host's or a solo player's window leaves
# them as they are in viewer.cfg (its key map is the launcher's, TN_KEYS from TNPlus.ini). Lone modifiers written into
# TNPlus.ini by an Uplink before this are moved here when read (the command back on its own key there), and the file
# is written without them at the next save, in either window.
const MOD_SCS := [0x1D, 0xE01D, 0x2A, 0x36, 0x38, 0xE038]
const MOUSE_INI := ["", "MID", "M4", "M5", "WHEELUP", "WHEELDOWN", "PGUP", "PGDN", "HOME", "END", "INS", "DEL"]
const MOUSE_SHORT := ["", "Middle", "Mouse 4", "Mouse 5", "Wheel up", "Wheel down", "PgUp", "PgDn", "Home", "End", "Ins", "Del"]
const MID := -1                    # an Uplink key on a mouse button (the order wheel's)
const M4 := -2
const M5 := -3
# Uplink's own keys: the environment the launcher gives (as TN_KEY_<NAME>), the launcher's ini name
const UPLINK_ENV := {"menu": "TN_KEY_MENU", "order": "TN_ORDER_KEY", "photo": "TN_KEY_PHOTO", "oldschool": "TN_KEY_OLDSCHOOL",
		"sharp": "TN_KEY_SHARP", "shot": "TN_KEY_SHOT", "fps": "TN_KEY_FPS", "record": "TN_KEY_RECORD"}

var cmds := []                     # each: {group, id, name, kind ("game", "fixed", "tnplus", "uplink", "pad"), def: [sc, mods], key: [sc, mods], mouse,
                                   #        pad_def, pad: the co-op guest's gamepad ("B0", "A5+", "": none)}
var ini_path := ""                 # TN+'s settings ("": none found: the game's keys are shown, not kept)
var layout := -1                   # the preset picked last (TN+'s keys_layout), -1: none
var uplink_preset := ""            # Uplink's own preset as it is (viewer.cfg [keys] uplink_preset: one of CS_IDS or "")
var mod_binds := {}                # the guest's commands on Ctrl / Shift / Alt alone: id -> scancode (viewer.cfg [keys] mod_<id>)
var moved_from_ini := {}           # of those, the ones read from TNPlus.ini (an older Uplink's): id -> scancode
var guest := false                 # a co-op guest's window (uplink_menu.gd): his Uplink-only binds shown and counted
var scancodes := {}                # Godot's physical key -> PC scancode (viewer.gd SCANCODES)


func _init() -> void:
	scancodes = load("res://scripts/viewer.gd").SCANCODES
	reload()


# ---------------------------------------------------------------- keys as text
# A key here: [sc, mods]: sc a PC scancode (E0xx: the grey block's), or MID / M4 / M5, 0: none; mods 1 Shift, 2 Ctrl, 4 Alt.
static func parse(spec: String) -> Array:
	var s := spec.strip_edges().to_upper()
	if s == "" or s == "-":
		return [0, 0]
	if s == "MID":
		return [MID, 0]
	if s == "M4" or s == "M5":
		return [M4 if s == "M4" else M5, 0]
	var parts := s.split("+", false)
	var mods := 0
	for i in parts.size() - 1:
		mods |= int({"SHIFT": 1, "CTRL": 2, "ALT": 4}.get(parts[i].strip_edges(), 0))
	return [parts[parts.size() - 1].strip_edges().hex_to_int(), mods]


static func spec(k: Array) -> String:
	if int(k[0]) == 0:
		return ""
	if int(k[0]) < 0:
		return ["", "MID", "M4", "M5"][-int(k[0])]
	var s := ""
	for m in [[1, "SHIFT+"], [2, "CTRL+"], [4, "ALT+"]]:
		if int(k[1]) & int(m[0]):
			s += m[1]
	return s + ("%04X" % int(k[0]) if int(k[0]) > 0xFF else "%02X" % int(k[0]))


# TN+'s way: one modifier (1 Shift, 2 Ctrl, 3 Alt), the grey block's keys as 0x80 + code
static func _from_tnp(sc: int, mod: int) -> Array:
	return [0xE000 | (sc & 0x7F) if sc >= 0x80 else sc, [0, 1, 2, 4][clampi(mod, 0, 3)]]


static func _to_tnp(k: Array) -> String:
	var sc := int(k[0])
	var code := (0x80 | (sc & 0x7F)) if sc >= 0xE000 else sc
	var m := int(k[1])
	return ("ALT+" if m & 4 else "CTRL+" if m & 2 else "SHIFT+" if m & 1 else "") + "%02X" % code


func physical(sc: int) -> Key:
	for k in scancodes:
		if int(scancodes[k]) == sc:
			return k
	return KEY_NONE


# the key as this keyboard prints it: "Shift+F12", "A", "Middle mouse"
func name_of(k: Array) -> String:
	var sc := int(k[0])
	if sc == 0:
		return "-"
	if sc < 0:
		return ["", "Middle mouse", "Mouse 4", "Mouse 5"][-sc]
	var s := ""
	for m in [[1, "Shift+"], [2, "Ctrl+"], [4, "Alt+"]]:
		if int(k[1]) & int(m[0]):
			s += m[1]
	var own: String = {0x2A: "Shift", 0x36: "Right Shift", 0x1D: "Ctrl", 0xE01D: "Right Ctrl", 0x38: "Alt", 0xE038: "Alt Gr"}.get(sc, "")
	if own != "":
		return s + own
	var pk := physical(sc)
	if pk == KEY_NONE:
		return s + "key %02X" % sc
	var lab := pk
	if DisplayServer.get_name() != "headless":
		lab = DisplayServer.keyboard_get_label_from_physical(pk)
	var t := OS.get_keycode_string(lab if lab != KEY_NONE else pk)
	return s + (t if t != "" else OS.get_keycode_string(pk))


# ---------------------------------------------------------------- reading
func reload() -> void:
	cmds = []
	var f := FileAccess.open("res://data/controls.txt", FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var l := f.get_line().strip_edges()
		if l == "" or l.begins_with("#"):
			continue
		var p := l.split("|")
		if p.size() < 5:
			continue
		var d := parse(p[3])
		if p[4] != "uplink" and int(d[0]) >= 0x80 and int(d[0]) < 0x100:
			d[0] = 0xE000 | (int(d[0]) & 0x7F)            # (TN+ writes the grey block's keys as 0x80 + code)
		var pd := p[5].strip_edges().to_upper() if p.size() > 5 else ""
		cmds.append({"group": p[0], "id": p[1], "name": p[2], "kind": p[4], "def": d, "key": d.duplicate(), "mouse": 0,
				"pad_def": pd, "pad": pd})
	_read_tnplus()
	_read_uplink()
	_mods_from_ini()
	_read_pad()


# viewer.cfg: Uplink's settings (TN_VIEWER_CFG: another file, for the checks)
static func cfg_file() -> String:
	var e := OS.get_environment("TN_VIEWER_CFG")
	return e if e != "" else CFG


# the folder of this Uplink's TN+ (tnplus\, tnplus_coop\): next to Uplink's (TN_TNPLUS_HOME: another, for the checks)
static func _comp() -> String:
	var e := OS.get_environment("TN_TNPLUS_HOME")
	return e if e != "" else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()


# a key that is Ctrl, Shift or Alt alone (left or right)
static func lone_mod(k: Array) -> bool:
	return int(k[0]) in MOD_SCS and int(k[1]) == 0


func find(id: String) -> Dictionary:
	for c in cmds:
		if c["id"] == id:
			return c
	return {}


func _tnplus_ini() -> String:
	if OS.get_environment("TN_TNPLUS_INI") != "":                 # (checks: another file)
		return OS.get_environment("TN_TNPLUS_INI")
	var comp := _comp()
	for d in ["tnplus", "tnplus_coop"]:
		var p := comp.path_join(d).path_join("TNPlus.ini")
		if FileAccess.file_exists(p):
			return p
	return ""


func _read_tnplus() -> void:
	ini_path = _tnplus_ini()
	layout = -1
	var lines := PackedStringArray()
	if ini_path != "":
		lines = FileAccess.get_file_as_string(ini_path).split("\n")
	var kv := 0
	var saw_keys := false
	var saw := {}
	var vals := {}
	for raw in lines:
		var l := raw.strip_edges()
		if l.begins_with(";") or not "=" in l:
			continue
		var k := l.substr(0, l.find("=")).strip_edges().to_lower()
		var v := l.substr(l.find("=") + 1).strip_edges()
		if k.begins_with("key_") or k.begins_with("keys_"):
			saw_keys = true
		if k == "keys_version":
			kv = v.to_int()
		if k == "keys_layout":
			layout = LAYOUT_NAMES.find(v.to_upper())
		saw[k] = true
		vals[k] = v
	# as it comes (version 4): Centre view without a key, freelook on F; before it: on F and on Y
	var old := saw_keys and kv < 4
	for c in cmds:
		if c["kind"] == "game" or c["kind"] == "fixed":
			if c["id"] == "centre" and not old:
				c["def"] = [0, 0]
			c["key"] = c["def"].duplicate()
			var gk := "key_game_" + str(c["id"])
			if c["kind"] == "game" and vals.has(gk):
				var p := parse(str(vals[gk]))
				var code := int(p[0])
				var tnp_mod := 3 if int(p[1]) & 4 else 2 if int(p[1]) & 2 else 1 if int(p[1]) & 1 else 0
				if code > 0 and code < 0x100 and not (c["id"] == "bound" and tnp_mod != 0):
					c["key"] = _from_tnp(code, tnp_mod)
			var mk := "mouse_" + str(c["id"])
			c["mouse"] = maxi(0, MOUSE_INI.find(str(vals.get(mk, "")).to_upper()))
		elif c["kind"] == "tnplus":
			var tk := "key_" + str(c["id"])
			if c["id"] == "freelook" and old:
				c["def"] = [0x15, 0]
			c["key"] = [str(vals[tk]).hex_to_int(), 0] if vals.has(tk) else c["def"].duplicate()
			if c["id"] == "distance" and kv < 3 and int(c["key"][0]) == 0x17:
				c["key"] = [0x24, 0]
			c["mouse"] = maxi(0, MOUSE_INI.find(str(vals.get("mouse_" + str(c["id"]), "")).to_upper()))
	_tool_clashes()


# TN+'s ResolveToolClashes: a plain game key on one of its own keys goes to the first spare key free
func _tool_clashes() -> void:
	var tools := {}
	for c in cmds:
		if c["kind"] == "tnplus":
			tools[int(c["key"][0])] = true
	for c in cmds:
		if c["kind"] == "game" and int(c["key"][1]) == 0 and int(c["key"][0]) > 0 and int(c["key"][0]) < 0x80 and tools.has(int(c["key"][0])):
			for f in SPARE:
				if not tools.has(f) and _game_owner([f, 0]).is_empty():
					c["key"] = [f, 0]
					break


func _game_owner(k: Array) -> Dictionary:
	for c in cmds:
		if (c["kind"] == "game" or c["kind"] == "fixed") and int(c["key"][0]) == int(k[0]) and int(c["key"][1]) == int(k[1]):
			return c
	return {}


func _read_uplink() -> void:
	var cfg := ConfigFile.new()
	cfg.load(cfg_file())
	uplink_preset = str(cfg.get_value("keys", "uplink_preset", ""))
	mod_binds = {}
	moved_from_ini = {}
	if cfg.has_section("keys"):
		for key in cfg.get_section_keys("keys"):
			if not str(key).begins_with("mod_"):
				continue
			var c := find(str(key).trim_prefix("mod_"))
			var k := parse(str(cfg.get_value("keys", key, "")))
			if mod_ok(c) and lone_mod(k) and k != _ini_default(c) and _mod_owner(int(k[0])) == "":
				mod_binds[c["id"]] = int(k[0])
	if cs_layout_of(uplink_preset) > 0 and mod_binds.is_empty():
		mod_binds["crouch"] = 0x1D                    # (the preset as an Uplink before the mod_ lines kept it)
	for c in cmds:
		if c["kind"] != "uplink":
			continue
		var e := OS.get_environment(UPLINK_ENV.get(c["id"], ""))
		var s := str(cfg.get_value("launcher", "key_" + str(c["id"]), e if e != "" else "__default__"))
		if s == "" and c["id"] == "oldschool" and e != "":
			s = e                                         # (an older Uplink's "": F12 then; the launcher says which)
		c["key"] = c["def"].duplicate() if s == "__default__" or s == "" else parse(s)
	# the old school look's three companions follow its key unless set (as the launcher's SharpKey, ShotKey, FpsKey)
	var old := find("oldschool")
	var olds := str(cfg.get_value("launcher", "key_oldschool", OS.get_environment("TN_KEY_OLDSCHOOL")))
	var plain := int(old["key"][1]) == 0
	for p in [["sharp", 1, "TN_KEY_SHARP"], ["shot", 2, "TN_KEY_SHOT"], ["fps", 3, "TN_KEY_FPS"]]:
		var c := find(p[0])
		var set_ := str(cfg.get_value("launcher", "key_" + str(p[0]), OS.get_environment(p[2])))
		var d := [old["key"][0], int(old["key"][1]) | int(p[1])] if (plain or p[0] == "sharp") and not (p[0] == "sharp" and int(old["key"][1]) & 1) else [0, 0]
		c["def"] = d
		if set_ == "" or olds != "" and set_ == "":
			c["key"] = d.duplicate()


# a game command on Ctrl, Shift or Alt alone in TNPlus.ini (an older Uplink wrote them): into mod_binds, the command
# back on its own key there; the file loses it at the next save (save_tnplus never writes one)
func _mods_from_ini() -> void:
	for c in cmds:
		if c["kind"] != "game" or not (int(c["key"][0]) in MOD_SCS) or c["key"] == _ini_default(c):
			continue
		var sc := int(c["key"][0])
		if mod_ok(c) and not mod_binds.has(c["id"]) and _mod_owner(sc) == "":
			mod_binds[c["id"]] = sc
			moved_from_ini[c["id"]] = sc
		c["key"] = _ini_default(c)


# a command the guest's window can put on Ctrl, Shift or Alt alone: a game command whose own key is a plain one (not
# the orders' Alt + key, the drone's Ctrl + key, Exit's Alt + X: his key map cannot send those)
func mod_ok(c: Dictionary) -> bool:
	if c.is_empty() or c["kind"] != "game":
		return false
	var own := parse(_own_default(c["id"]))
	return int(own[0]) > 0 and int(own[1]) == 0


# a command's key as it comes, as TNPlus.ini has it (key_game_<id> written only when not this)
func _ini_default(c: Dictionary) -> Array:
	return [0, 0] if c["id"] == "centre" else (c["def"] as Array).duplicate()


# the command an Uplink-only bind of that scancode is on ("": none)
func _mod_owner(sc: int) -> String:
	for id in mod_binds:
		if int(mod_binds[id]) == sc:
			return id
	return ""


# the key cell's text: a guest's Uplink-only bind first ("Ctrl, ²"), then the key TN+ has (TN_COOP_KEYS_EXT=0: not his)
func key_text(c: Dictionary) -> String:
	if not (guest and keys_ext() and mod_binds.has(c["id"])):
		return name_of(c["key"])
	var m := name_of([int(mod_binds[c["id"]]), 0])
	return m if int(c["key"][0]) == 0 else m + ", " + name_of(c["key"])


# ---------------------------------------------------------------- what is wrong
# commands that share a key with another (not counting the game's fixed keys), keys as they come included: none of those
# share one (the old school look left F12, the game's Mission info, for \), so a clash shown is a real one
func conflicts() -> Dictionary:
	var out := {}
	for i in cmds.size():
		var a: Dictionary = cmds[i]
		if a["kind"] == "fixed" or int(a["key"][0]) == 0:
			continue
		for j in cmds.size():
			var b: Dictionary = cmds[j]
			if i == j or b["kind"] == "fixed" or int(b["key"][0]) != int(a["key"][0]) or int(b["key"][1]) != int(a["key"][1]):
				continue
			out[a["id"]] = b["name"]
	if guest and keys_ext():                          # (his Uplink-only binds against the keys: Shift is the Bound's)
		for id in mod_binds:
			var sc := int(mod_binds[id])
			for b in cmds:
				if b["id"] != id and b["kind"] != "fixed" and int(b["key"][0]) == sc and int(b["key"][1]) == 0:
					out[id] = b["name"]
					out[b["id"]] = find(id)["name"]
	return out


# ---------------------------------------------------------------- writing
# a game command on Ctrl, Shift or Alt alone (not its own key): an Uplink-only bind (mod_binds), its TN+ key kept;
# any other key replaces both
func set_key(id: String, k: Array) -> void:
	var c := find(id)
	if c.is_empty() or c["kind"] == "fixed":
		return
	if c["kind"] == "game" and lone_mod(k) and k != _ini_default(c):
		if not guest or not mod_ok(c):
			return                                    # (a host's window, a command on Alt / Ctrl + a key: none alone)
		var was := _mod_owner(int(k[0]))
		if was != "":
			mod_binds.erase(was)                      # (one command per modifier)
		mod_binds[id] = int(k[0])
		return
	c["key"] = k
	if guest:
		mod_binds.erase(id)


func set_mouse(id: String, m: int) -> void:
	var c := find(id)
	if c.is_empty() or c["kind"] == "fixed" or c["kind"] == "uplink":
		return
	for o in cmds:                                    # a second bind is on one command at most
		if m != 0 and int(o["mouse"]) == m:
			o["mouse"] = 0
	c["mouse"] = m


func reset() -> void:
	for c in cmds:
		c["key"] = c["def"].duplicate() if c["kind"] != "game" or c["id"] != "centre" else [0, 0]
		if c["id"] == "freelook":
			c["key"] = [0x21, 0]
		c["mouse"] = 0
		c["pad"] = c["pad_def"]
	sticks = STICKS.duplicate()
	uplink_preset = ""
	if guest:
		mod_binds = {}


# TN+'s settings: the game's keys that are not as they come, its own keys, its keys' version 4; the rest kept
func save_tnplus() -> bool:
	if ini_path == "":
		return false
	var keep := PackedStringArray()
	for raw in FileAccess.get_file_as_string(ini_path).split("\n"):
		var l := raw.strip_edges(false, true)
		var k := l.strip_edges().to_lower()
		if k.begins_with("key_game_") or k.begins_with("mouse_") or k.begins_with("keys_version") or k.begins_with("key_freelook") \
				or (k.begins_with("keys_layout") and layout >= 0) \
				or k.begins_with("key_noclip") or k.begins_with("key_distance") or k.begins_with("key_stereo"):
			continue
		keep.append(l)
	while keep.size() > 0 and keep[keep.size() - 1] == "":
		keep.remove_at(keep.size() - 1)
	for c in cmds:
		if c["kind"] == "tnplus":
			keep.append("key_%s = %02X" % [c["id"], int(c["key"][0])])
	keep.append("keys_version = 4")
	if layout >= 0:
		keep.append("keys_layout = %s" % LAYOUT_NAMES[layout])
	for c in cmds:
		if c["kind"] != "game":
			continue
		var v4_def: Array = [0, 0] if c["id"] == "centre" else c["def"]
		if c["id"] == "centre":
			v4_def = [0, 0]
		if int(c["key"][0]) in MOD_SCS and c["key"] != v4_def:
			continue                                  # (never a Ctrl / Shift / Alt: Uplink's own, mod_binds)
		if c["key"] != v4_def and int(c["key"][0]) > 0:
			keep.append("key_game_%s = %s" % [c["id"], _to_tnp(c["key"])])
		elif c["key"] != v4_def:
			keep.append("key_game_%s = 00" % c["id"])
	for c in cmds:
		if int(c["mouse"]) > 0:
			keep.append("mouse_%s = %s" % [c["id"], MOUSE_INI[int(c["mouse"])]])
	var f := FileAccess.open(ini_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\r\n".join(keep) + "\r\n")
	f.close()
	for other in _tnplus_inis():                       # (the other TN+ of this Uplink: its key lines the same)
		if other != ini_path:
			copy_keys(ini_path, other)
	return true


# every TNPlus.ini of this Uplink (tnplus\, tnplus_coop\); only the checks' own file when one is given
func _tnplus_inis() -> Array:
	if OS.get_environment("TN_TNPLUS_INI") != "":
		return [OS.get_environment("TN_TNPLUS_INI")]
	var out := []
	var comp := _comp()
	for d in ["tnplus", "tnplus_coop"]:
		var p := comp.path_join(d).path_join("TNPlus.ini")
		if FileAccess.file_exists(p):
			out.append(p)
	return out


# the key lines of one TNPlus.ini into another, its other settings kept (the launcher's CopyKeys, KEY_LINES)
static func copy_keys(from: String, to: String) -> bool:
	var is_key := func(l: String) -> bool:
		var t := l.strip_edges(true, false)
		return t.begins_with("key_") or t.begins_with("keys_") or t.begins_with("mouse_") or t.begins_with("invert_y")
	if not FileAccess.file_exists(from) or not FileAccess.file_exists(to):
		return false
	var mine := PackedStringArray()
	for l in FileAccess.get_file_as_string(to).replace("\r\n", "\n").split("\n"):
		if not is_key.call(l):
			mine.append(l)
	while mine.size() > 0 and mine[mine.size() - 1] == "":
		mine.remove_at(mine.size() - 1)
	for l in FileAccess.get_file_as_string(from).replace("\r\n", "\n").split("\n"):
		if is_key.call(l):
			mine.append(l)
	var f := FileAccess.open(to, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\r\n".join(mine) + "\r\n")
	return true


# ---------------------------------------------------------------- presets (TN+'s LayoutChords, LayoutMoves)
func _tool_keys() -> Dictionary:
	var t := {}
	for c in cmds:
		if c["kind"] == "tnplus" and int(c["key"][0]) > 0:
			t[int(c["key"][0])] = true
	return t


func _letter_sc(l: int, ch: String) -> int:
	var start := [0x10, 0x1E, 0x2C]
	for r in 3:
		var i: int = str(LAYOUT_ROWS[l - 1][r]).find(ch)
		if i >= 0:
			return start[r] + i
	return 0


# Counter-Strike presets: the one on TN+'s layout l (1 QWERTY ... 5 COLEMAK), and back
static func cs_preset(l: int) -> int:
	return PRESET_CS + l - 1 if l >= 1 and l < LAYOUT_NAMES.size() else -1


static func is_cs(p: int) -> bool:
	return p >= PRESET_CS and p < PRESET_COUNT


# its TN+ layout (1 ... 5), -1: not a Counter-Strike preset
static func cs_base(p: int) -> int:
	return p - PRESET_CS + 1 if is_cs(p) else -1


# the layout of a saved uplink_preset ("cs": AZERTY, as an Uplink before the other layouts wrote it), -1: none
static func cs_layout_of(id: String) -> int:
	var l := CS_IDS.find(id.strip_edges().to_lower())
	return l if l > 0 else -1


# the keys a preset gives each of TN+'s commands: {id: [sc, mods]} (Counter-Strike: its layout's)
func preset_keys(l: int) -> Dictionary:
	if is_cs(l):
		l = cs_base(l)
	var ch := {}
	var fixed := {}
	for id in TNP_ORDER:
		var c := find(id)
		if c.is_empty():
			continue
		ch[id] = ([0, 0] if id == "centre" else (c["def"] as Array).duplicate())
		fixed[id] = c["kind"] == "fixed"
	var tools := _tool_keys()
	if l > 0:
		ch["back"] = [0x1F, 0]
		ch["stop"] = [0x2D, 0]
		ch["sidel"] = [0x1E, 0]
		ch["sider"] = [0x20, 0]
		ch["turnl"] = [0x2C, 0]
		ch["turnr"] = [0x2E, 0]
		var moved := true
		while moved:
			moved = false
			for lk in LETTER_KEYS:
				var id: String = lk[0]
				var sc := _letter_sc(l, lk[1])
				if not ch.has(id) or sc == 0 or sc == int(ch[id][0]):
					continue
				var free: bool = not (int(ch[id][1]) == 0 and tools.has(sc))
				for j in ch:
					if j != id and int(ch[j][0]) == sc and int(ch[j][1]) == int(ch[id][1]):
						free = false
						break
				if free:
					ch[id] = [sc, int(ch[id][1])]
					moved = true
	for id in TNP_ORDER:                               # (off TN+'s own keys, as ResolveToolClashes)
		if not ch.has(id) or fixed[id] or int(ch[id][1]) != 0 or not tools.has(int(ch[id][0])):
			continue
		for f in SPARE:
			var used: bool = tools.has(f)
			for j in ch:
				if int(ch[j][0]) == f and int(ch[j][1]) == 0:
					used = true
			if not used:
				ch[id] = [f, 0]
				break
	return ch


func apply_preset(l: int) -> void:
	var ch := preset_keys(l)
	for id in ch:
		var c := find(id)
		if c["kind"] == "game":
			c["key"] = ch[id]
	if is_cs(l):
		set_mouse("w1", MOUSE_INI.find("WHEELUP"))
		set_mouse("w2", MOUSE_INI.find("WHEELDOWN"))
		if guest:
			mod_binds = {"crouch": 0x1D}
		uplink_preset = CS_IDS[cs_base(l)]
		layout = cs_base(l)
		return
	if cs_layout_of(uplink_preset) > 0 and _cs_wheel():   # (leaving one: its wheel off weapons 1 / 2 too)
		set_mouse("w1", 0)
		set_mouse("w2", 0)
	if guest:
		mod_binds = {}                                # (a preset: no Uplink-only bind)
	uplink_preset = ""
	layout = l


# the Counter-Strike preset's wheel: up on weapon 1, down on weapon 2
func _cs_wheel() -> bool:
	return int(find("w1")["mouse"]) == MOUSE_INI.find("WHEELUP") and int(find("w2")["mouse"]) == MOUSE_INI.find("WHEELDOWN")


# the game's keys are all as preset l gives them
func _keys_as(l: int) -> bool:
	var ch := preset_keys(l)
	for id in ch:
		if find(id)["key"] != ch[id]:
			return false
	return true


# TN+'s layouts to try, in order: the given ones first (-1 / repeats left out), then the keyboard's, then the rest
func _layout_order(first: Array) -> Array:
	var order := []
	for l in first + [detect_layout()] + range(LAYOUT_NAMES.size()):
		if int(l) >= 0 and int(l) < LAYOUT_NAMES.size() and not order.has(int(l)):
			order.append(int(l))
	return order


# the layout of the Counter-Strike preset the keys are still as (its TN+ part, its wheel, left Ctrl alone on Crouch):
# 1 QWERTY ... 5 COLEMAK, -1: none. Two layouts giving the same keys: the one picked last (keys_layout), then the
# saved one (uplink_preset), then the keyboard's.
func cs_layout() -> int:
	if not _cs_wheel() or mod_binds != {"crouch": 0x1D}:
		return -1
	for l in _layout_order([layout, cs_layout_of(uplink_preset)]):
		if l > 0 and _keys_as(l):
			return l
	return -1


func cs_keys() -> bool:
	return cs_layout() > 0


# the guest's keys are the Counter-Strike preset's, his window turning a Ctrl alone (TN_COOP_KEYS_EXT)
func cs_on() -> bool:
	return keys_ext() and cs_keys()


# the preset the game's keys are as (the one picked first, then the keyboard's), -1: none (custom keys)
func current_preset() -> int:
	if guest:
		var cl := cs_layout()
		if cl > 0:
			return cs_preset(cl)
	if guest and keys_ext() and not mod_binds.is_empty():
		return -1                                     # (an Uplink-only bind: custom keys; TN_COOP_KEYS_EXT=0: not his)
	for l in _layout_order([layout]):
		if _keys_as(l):
			return l
	return -1


# this keyboard's layout, from where its letters are (TN+'s DetectLayout): 1 QWERTY ... 5 COLEMAK
static func detect_layout() -> int:
	if DisplayServer.get_name() == "headless":
		return 1                                      # (the checks: no keyboard to ask)
	var lab := func(k: Key) -> Key: return DisplayServer.keyboard_get_label_from_physical(k)
	if lab.call(KEY_Q) == KEY_A:
		return 2
	if lab.call(KEY_Y) == KEY_Z:
		return 3
	if lab.call(KEY_E) == KEY_F:
		return 5
	if lab.call(KEY_R) == KEY_P:
		return 4
	return 1


# Uplink's own keys: in viewer.cfg for the launcher to take over (with the time: newer than its own)
func save_uplink() -> void:
	var cfg := ConfigFile.new()
	cfg.load(cfg_file())
	for c in cmds:
		if c["kind"] == "uplink":
			# (the old school look's key always written: "" stood for F12 before it came on \, and still does for an
			# installation made before, see the launcher's OldKey)
			cfg.set_value("launcher", "key_" + str(c["id"]), spec(c["key"]) if c["key"] != c["def"] or c["id"] == "oldschool" else "")
	cfg.set_value("launcher", "stamp", int(Time.get_unix_time_from_system()))
	uplink_preset = CS_IDS[maxi(cs_layout(), 0)]      # ("": none; "cs" the AZERTY one, as before)
	cfg.set_value("keys", "uplink_preset", uplink_preset)
	if cfg.has_section("keys"):                       # his Uplink-only binds: written again, as they are
		for key in cfg.get_section_keys("keys"):
			if str(key).begins_with("mod_"):
				cfg.erase_section_key("keys", key)
	for id in mod_binds:
		cfg.set_value("keys", "mod_" + str(id), spec([int(mod_binds[id]), 0]))
	cfg.save(cfg_file())


# The guest's key turning (as the launcher's KeyMap): a game command he moved to another plain key -> its own key;
# the own key of a moved command, now no command's, gives nothing (Shift, the bound's, stays Shift).
# TN_COOP_KEYS_EXT (on unless "0"): the key may also be one of the grey block (arrows, Home / End, PgUp / PgDn, Ins /
# Del, keypad Enter and /, right Ctrl, Alt Gr: E0xx), and his Uplink-only binds (a Ctrl, Shift or Alt alone: mod_binds)
# come in, which his window turns (viewer.gd _play_scancode). A command on a key with Shift, Ctrl or Alt stays out (see
# keys_ext). Only a guest's window uses this map: a host's has the launcher's (TN_KEYS, from TNPlus.ini).
func key_map() -> Dictionary:
	var m := {}
	var moved := {}
	var ext := keys_ext()
	for c in cmds:
		if c["kind"] != "game" or int(c["def"][1]) != 0 and c["id"] != "centre":
			continue
		var own: Array = parse(_own_default(c["id"]))
		if int(own[1]) != 0:
			continue
		var k: Array = c["key"]
		var plain := int(k[0]) > 0 and int(k[0]) < 0x80 or ext and int(k[0]) > 0xE000 and int(k[0]) < 0xE080
		if int(k[1]) == 0 and plain and int(k[0]) != int(own[0]):
			moved[int(k[0])] = int(own[0])
		elif int(k[0]) == 0:
			moved[-int(own[0])] = int(own[0])     # (no key: its own key is nobody's)
	for nk in moved:
		if nk > 0:
			m[nk] = moved[nk]
	for nk in moved:
		var own_sc: int = moved[nk]
		if not m.has(own_sc) and own_sc != 0x2A:
			m[own_sc] = 0
	if ext and guest:                                 # his Uplink-only binds: Ctrl / Shift / Alt alone -> the command's own key
		for id in mod_binds:
			var own: Array = parse(_own_default(id))
			if int(own[1]) == 0 and int(own[0]) > 0:
				m[int(mod_binds[id])] = int(own[0])
	return m


# The co-op guest's wider keys (TN_COOP_KEYS_EXT, on unless "0"; "0": as before): a game command on Ctrl, Shift or
# Alt alone (his Controls page takes one let go with no other key) or on a grey key turned by his window like any key.
# No chords (a command moved onto Ctrl / Alt + a key): where Windows' layout has Alt Gr (AZERTY, QWERTZ, UK or
# international QWERTY, Colemak...) Alt Gr comes as left Ctrl + right Alt,
# so Ctrl + a key and Alt Gr + a key cannot be told apart; and the host's bridge only knows Ctrl + Home itself.
static func keys_ext() -> bool:
	return OS.get_environment("TN_COOP_KEYS_EXT") != "0"


# the game's own key for a command (data/controls.txt's, before Centre view lost its key)
func _own_default(id: String) -> String:
	var f := FileAccess.open("res://data/controls.txt", FileAccess.READ)
	while f and not f.eof_reached():
		var p := f.get_line().split("|")
		if p.size() >= 5 and p[1] == id:
			return p[3]
	return ""


# ---------------------------------------------------------------- the gamepad
# Uplink's (pad_map.gd), solo, host and co-op guest. Kept in viewer.cfg, [gamepad]: bind_<id> = "B3" / "A5+" / ""
# (none), written only when not as it comes, and the sticks' settings. The launcher's Controls page reads and writes
# the same lines (one place: the window reads them as it starts, and the in-game page changes them at once).
const STICKS := {"sens_x": 1.0, "sens_y": 1.0, "invert_y": false, "dead": 0.2, "swap": false, "trigger": 0.25}
const PAD_NAMES := {0: ["A", "Cross"], 1: ["B", "Circle"], 2: ["X", "Square"], 3: ["Y", "Triangle"], 4: ["Back", "Share"],
		5: ["Guide", "PS"], 6: ["Start", "Options"], 7: ["Left stick press", "L3"], 8: ["Right stick press", "R3"],
		9: ["LB", "L1"], 10: ["RB", "R1"], 11: ["D-pad up", "D-pad up"], 12: ["D-pad down", "D-pad down"],
		13: ["D-pad left", "D-pad left"], 14: ["D-pad right", "D-pad right"], 15: ["Misc", "Mic"]}
const AXIS_NAMES := {"A0-": "Left stick left", "A0+": "Left stick right", "A1-": "Left stick up", "A1+": "Left stick down",
		"A2-": "Right stick left", "A2+": "Right stick right", "A3-": "Right stick up", "A3+": "Right stick down"}
var sticks := STICKS.duplicate()


# a pad that Godot names as Sony's: its buttons' own names
static func playstation(joy_name: String) -> bool:
	var n := joy_name.to_lower()
	return n.contains("ps3") or n.contains("ps4") or n.contains("ps5") or n.contains("playstation") or n.contains("dualshock") or n.contains("dualsense") or n.contains("sony")


static func pad_name(spec_: String, ps := false) -> String:
	var s := spec_.strip_edges().to_upper()
	if s == "":
		return "-"
	if s == "A4+":
		return "L2" if ps else "LT"
	if s == "A5+":
		return "R2" if ps else "RT"
	if AXIS_NAMES.has(s):
		return AXIS_NAMES[s]
	if s.begins_with("B") and s.substr(1).is_valid_int():
		var b := s.substr(1).to_int()
		return PAD_NAMES[b][1 if ps else 0] if PAD_NAMES.has(b) else "Button %d" % b
	return s


# the commands a gamepad can drive: the game's (the player's keys), TN+'s and Uplink's own keys, the pad's own
func pad_ok(c: Dictionary) -> bool:
	return c["kind"] == "game" or c["kind"] == "pad" or c["kind"] == "tnplus" or c["kind"] == "uplink"


func _read_pad() -> void:
	var cfg := ConfigFile.new()
	cfg.load(cfg_file())
	for c in cmds:
		c["pad"] = str(cfg.get_value("gamepad", "bind_" + str(c["id"]), c["pad_def"])).strip_edges().to_upper()
	sticks = STICKS.duplicate()
	for k in STICKS:
		var v = cfg.get_value("gamepad", k, STICKS[k])
		sticks[k] = bool(v) if STICKS[k] is bool else clampf(float(v), 0.0, 4.0)


func set_pad(id: String, s: String) -> void:
	var c := find(id)
	if not c.is_empty() and pad_ok(c):
		c["pad"] = s.strip_edges().to_upper()


# commands on the same pad input
func pad_conflicts() -> Dictionary:
	var out := {}
	for a in cmds:
		if str(a["pad"]) == "" or not pad_ok(a):
			continue
		for b in cmds:
			if b != a and pad_ok(b) and str(b["pad"]) == str(a["pad"]):
				out[a["id"]] = b["name"]
	return out


func save_pad() -> void:
	var cfg := ConfigFile.new()
	cfg.load(cfg_file())
	if cfg.has_section("gamepad"):
		cfg.erase_section("gamepad")
	for c in cmds:
		if pad_ok(c) and str(c["pad"]) != str(c["pad_def"]):
			cfg.set_value("gamepad", "bind_" + str(c["id"]), str(c["pad"]))
	for k in STICKS:
		if sticks[k] != STICKS[k]:
			cfg.set_value("gamepad", k, sticks[k])
	cfg.save(cfg_file())

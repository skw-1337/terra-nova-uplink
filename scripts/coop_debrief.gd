# Co-op guest: his debriefing once the mission is over, from the host's game's own statistics (live/coop_debrief.py:
# 'DBF', through host_state.gd). The game draws its debriefing in the host's program only; this is the same content
# in a panel of his window, in the words of his own game files:
#   RESPTERM.RES 1451: 0x10F "MISSION", 0xE1 "Mission status: ", 0xE4 "Total mission time", 0xDE "Squad status",
#   0xD9 "Kills", 0xDB "Assists", 0xDC "Accuracy", 0xEB + state "OK" / "Wounded" / "Dead" / "Failed",
#   0xEF "Achieved", 0xEE "Failed", 0xF0 "Aborted"
#   RESGAME.RES 364 the pilots' names, 370 the objectives' words (10 + k "Primary objective: ", 12 + state their
#   states), 373 the objectives' lines (mission x 3 + k)
# After the host's death or an abort the game writes no end of mission (no time, no "won"): the squad's counts and
# the objectives are still there and shown, without the time.
extends Node

const LGRes = preload("res://scripts/lgres.gd")
const BLUE := Color8(61, 139, 240)
const ORANGE := Color8(232, 134, 42)
const GREEN := Color8(96, 200, 110)
const RED := Color8(226, 84, 70)
const TEXT := Color8(214, 226, 220)
const DIM := Color8(150, 165, 160)

var hs: Node                                       # host_state.gd
var layer: CanvasLayer
var panel: PanelContainer
var body: VBoxContainer
var got := {}                                      # the last 'DBF', decoded
var got_t := -100.0
var shown := PackedByteArray()                     # (the packet the panel was built from)
var term := PackedStringArray()
var game_res = null
var read_done := false


func _ready() -> void:
	layer = CanvasLayer.new()
	layer.layer = 26
	add_child(layer)


# 'DBF' + version, flags, mission, time, won, in use (3), states (3), times (3 x u32), members, his line, members x 12
func feed(pk: PackedByteArray, clock: float) -> void:
	if pk.size() < 31 or pk[3] < 1:
		return
	var n: int = pk[30]
	if pk.size() < 32 + 12 * n:
		return
	var d := {"flags": pk[4], "mission": pk.decode_u16(5), "secs": pk.decode_u32(7), "won": pk[11],
			"use": [pk[12], pk[13], pk[14]], "state": [pk[15], pk[16], pk[17]], "row": pk.decode_s8(31), "m": []}
	for k in n:
		var o := 32 + 12 * k
		d["m"].append({"state": pk[o], "pilot": pk[o + 1], "hits": pk.decode_u16(o + 2), "shots": pk.decode_u16(o + 4),
				"kills": pk.decode_u16(o + 6), "assists": pk.decode_u16(o + 8), "health": pk[o + 10]})
	got_t = clock
	if pk != shown:
		shown = pk
		got = d
		print("coop: debriefing of mission %d: flags %d, %d s, won %d, objectives %s, his line %d, squad %s" % [
				d["mission"], d["flags"], d["secs"], d["won"], d["state"], d["row"], d["m"]])
		_build()


func _read() -> void:
	if read_done:
		return
	read_done = true
	var vp: Node = hs.v
	if vp and vp.get("data") and vp.data.has_method("data_dir"):
		var r = LGRes.open(vp.data.data_dir().path_join("RESPTERM.RES"))
		if r and r.has(1451):
			term = r.strings(1451)
		game_res = LGRes.open(vp.data.data_dir().path_join("RESGAME.RES"))


func _t(k: int, otherwise: String) -> String:
	return term[k].strip_edges() if k < term.size() and term[k].strip_edges() != "" else otherwise


func _g(rid: int, k: int, otherwise: String) -> String:
	if game_res and game_res.has(rid):
		var s: PackedStringArray = game_res.strings(rid)
		if k < s.size() and s[k].strip_edges() != "":
			return s[k].strip_edges()
	return otherwise


func _label(t: String, size: int, col: Color, bold := false) -> Label:
	var l := Label.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	if bold:
		f.font_weight = 600
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.text = t
	return l


func _k() -> float:
	return clampf(get_viewport().get_visible_rect().size.y / 1080.0, 0.7, 2.2)


func _build() -> void:
	_read()
	var k := _k()
	if panel == null:
		panel = PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.10, 0.094, 0.93)
		sb.border_color = BLUE
		sb.border_width_left = 4
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(22 * k)
		panel.add_theme_stylebox_override("panel", sb)
		body = VBoxContainer.new()
		body.add_theme_constant_override("separation", roundi(8 * k))
		panel.add_child(body)
		panel.visible = false
		layer.add_child(panel)
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var fs := maxi(11, roundi(20 * k))
	var flags: int = got["flags"]
	var m: int = got["mission"]
	body.add_child(_label("DEBRIEFING  ·  " + hs.mission_title(m), maxi(12, roundi(24 * k)), ORANGE, true))
	# the mission's status, as the game's: achieved when it says won; the host's death or abort first
	var st := ""
	var col := TEXT
	if flags & 4:
		st = _t(0xF0, "Aborted")
		col = RED
	elif flags & 2:
		st = _t(0xEE, "Failed") + "  (" + _t(0xED, "Dead") + ": " + _host_name() + ")"
		col = RED
	elif got["won"]:
		st = _t(0xEF, "Achieved")
		col = GREEN
	elif flags & 1:
		st = _t(0xEE, "Failed")
		col = RED
	if st != "":
		var row := HBoxContainer.new()
		row.add_child(_label(_t(0xE1, "Mission status: "), fs, DIM))
		row.add_child(_label(st, fs, col, true))
		body.add_child(row)
	if flags & 1 and got["secs"] > 0:
		var s: int = got["secs"]
		var row := HBoxContainer.new()
		row.add_child(_label(_t(0xE4, "Total mission time") + ":  ", fs, DIM))
		row.add_child(_label("%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60], fs, TEXT, true))
		body.add_child(row)
	# the objectives: the game's lines of this mission, with their states (as his F8)
	var any := false
	for i in 3:
		var line := _g(373, m * 3 + i, "")
		if line.length() < 2 or not got["use"][i]:
			continue
		if not any:
			any = true
			body.add_child(HSeparator.new())
		var os: int = got["state"][i]
		var row := HBoxContainer.new()
		var lt := _label(_g(370, 10 + i, "") + line, fs, TEXT)
		lt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lt.custom_minimum_size.x = 620 * k
		row.add_child(lt)
		row.add_child(_label("  " + _g(370, 12 + os, ""), fs, GREEN if os == 1 else (TEXT if os == 2 else RED), true))
		body.add_child(row)
	# the squad: one line each, his own in orange
	body.add_child(HSeparator.new())
	body.add_child(_label(_t(0xDE, "Squad status"), fs, DIM, true))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", roundi(28 * k))
	grid.add_theme_constant_override("v_separation", roundi(4 * k))
	for h in ["", _t(0xE5, "Status"), _t(0xD9, "Kills"), _t(0xDB, "Assists"), _t(0xDC, "Accuracy")]:
		grid.add_child(_label(h, fs, DIM))
	var mates: Array = got["m"]
	for i in mates.size():
		var r: Dictionary = mates[i]
		var mine: bool = i == got["row"]
		var c := ORANGE if mine else TEXT
		var nm := _g(364, r["pilot"], "#%d" % i) if r["pilot"] < 33 else "#%d" % i
		if i == 0:
			nm += "  (" + _host_name() + ")"
		elif mine:
			nm += "  (you)"
		grid.add_child(_label(nm, fs, c, mine))
		var ss: int = r["state"]
		grid.add_child(_label(_t(0xEB + ss, "?") if ss <= 3 else "?", fs, GREEN if ss == 0 else (RED if ss >= 2 else c), mine))
		grid.add_child(_label(str(r["kills"]), fs, c, mine))
		grid.add_child(_label(str(r["assists"]), fs, c, mine))
		var acc: String = "-" if r["shots"] == 0 else "%d %%" % roundi(100.0 * minf(r["hits"], r["shots"]) / r["shots"])
		grid.add_child(_label(acc, fs, c, mine))
	body.add_child(grid)


func _host_name() -> String:
	var vp: Node = hs.v
	var n := ""
	if vp:
		for c in vp.get_children():                  # (coop_hud.gd: the host's name, as on his HUD)
			if "mate_name" in c:
				n = str(c.mate_name)
				break
	return n if n != "" and n != "Host" else "Player 1"


# each frame: shown while the host's game is past the mission and the host still sends it
func show(on: bool) -> void:
	if panel == null:
		return
	on = on and hs.clock - got_t < 4.0
	panel.visible = on
	if not on:
		return
	var vs: Vector2 = get_viewport().get_visible_rect().size
	panel.reset_size()
	panel.position = Vector2(roundf((vs.x - panel.size.x) * 0.5), roundf(vs.y * 0.13))

# Co-op guest: where the host's game is, in a line at the top of his window (the host's bridge sends it,
# live/host_state.py: 'HST' + version, state, mission number, the video playing, flags). Plain and short: what the
# host is doing and what the guest is waiting for. Nothing while the mission is being played.
# While the host watches the briefing (a Smacker video Godot cannot play), the guest reads it: the game's own text
# briefing of that mission (its options' "Briefings: Text"), from his own game files: RESPTERM.RES 1455, the string of
# the mission's number (MISSn.RES -> [n]).
# The video itself, when asked for (coop_movie.gd: TN_COOP_VIDEOS / the guest's Options): a newer host adds the
# frame the game's video shows (u16 after the 16 bytes: 0xFFFF no video plays, 0xFFFE not known yet).
# Flag 4 (a newer host): the host is down, his suit burst; the mission is over for both, with no debriefing (it read
# "Mission over: the host is on the debriefing" while the host's game played his death's video).
# Flag 8 (a newer host): the host aborted the mission (Ctrl+Esc or the options, or he left the map). The game shows
# the same menu as after his death, but he is alive (it read "Mission failed: the host is down." there).
# Flags 16, 32, 64 (a newer host, host_state.py): one of the game's Yes / No boxes waits for the host's answer (it read
# the same "paused" line as his options, the guest not knowing a question was open); the host's photo mode holds the
# mission (it read nothing, the guest frozen); the mission's objectives failed (with 8: the host said Yes to the game's
# own "Abort Mission?", it read "Mission aborted by the host.").
# 'TNB' (a newer host, live/coop_build.py; online through coop_net.gd): the host's game runs an older TN+ coop build
# than his Uplink expects. A short notice (NOTE_S s, once nothing plays over the window), once: again only when it
# changes, or after the host said nothing of it for NOTE_AGAIN s (another session).
# The mission's name is the host's own, in his game's language (the lobby's 'GLB' state: its "op" and "msnfile", read
# from the same dword as the number here; coop_lobby.gd passes them on, host_name()). The guest's own RESMISS.RES gave
# it in his language: a French host on MISS22 read "Operation Sparkplug" on an English guest's banner while his own
# screens said "Operation Delco" (13/12/2026: one mission, two languages, not a name left from another session).
# The squad's size comes the same way (host_squad): a one-man mission's line no longer says "take a column below".
# The text briefing goes in the lobby's briefing panel while the lobby is up (coop_lobby.gd set_briefing): over the
# window it covered the outfitting screen's columns and loadout (13/12/2026).
# The line itself goes in the lobby's own row while the lobby is up (coop_lobby.gd set_host_line): floating at the top it
# covered the lobby's orange help line and its READY badge (13/12/2026).
# His debriefing (coop_debrief.gd) waits for the host's game to have shown its end of mission: the mission over, his
# game first plays its video (state LOADING or AFTER with a video playing), then its debriefing. Shown as soon as the
# state read AFTER, it came for a second before that video, then again after it (13/12/2026, each mission's end). It
# shows once a video of the end has played (or the state went through LOADING), or after DEBRIEF_WAIT s without one.
# Never while the host is down or has aborted (flags 4, 8: the game's death menu, no debriefing): a death menu longer
# than the 3 s DEBRIEF_WAIT was showed the guest's debriefing over it (gone on Replay Mission, or shown twice after an
# abort and its end video; v5.6 review, 14/12/2026). The line says the host is choosing there. DEBRIEF_WAIT is past
# the death's way to that menu (4.4 to 4.7 s, measured 02/12/2026: the flag 4 may come only with the menu), and the
# debriefing waits DEBRIEF_QUIET s after his copy of a video stopped (the death's video ends, the menu's flag follows).
# The versus mode (the lobby's 'GLB' "versus"): no column asked of him, no one-man line (his suit is the other side's).
# The text briefing over his view (no lobby up) is small (14/12/2026: centred, 62 % of the width and with no height
# cap, it covered 42 to 49 % of the screen at 1080p, a long one ran off the bottom): in the top left corner (under
# his status line and the host's line when it would meet them: _brief_avoid), a third
# of the width at most (BRIEF_W), a quarter of the height at most (BRIEF_MAXH); a longer text rolls a line every
# BRIEF_STEP_S s after BRIEF_HOLD_S s (then from the top again), dims to BRIEF_FADE_A after BRIEF_FADE_S s. F1 folds it
# to its title and back (bright again, from the top). F1 is kept from the game while the panel shows (brief_key): the
# host's bridge does nothing with a guest's 0x3B anyway (coop_guest.py read_input: none of its keys, and nothing of his
# in the briefing), nor does the skip vote (Space / Enter / Esc, coop_skip.gd). TN_COOP_BRIEF_SMALL=0: the old panel.
extends Node

const LGRes = preload("res://scripts/lgres.gd")
const CoopMovie = preload("res://scripts/coop_movie.gd")
const CoopDebrief = preload("res://scripts/coop_debrief.gd")
const CoopSkip = preload("res://scripts/coop_skip.gd")
const PORT := 47836
var port := PORT                                    # (live/test_coop_net.gd moves it off the app's)
const BLUE := Color8(61, 139, 240)
const ORANGE := Color8(232, 134, 42)
# campaign order (mission 1..37) -> MISSn.RES (as the launcher's CAMPAIGN, tn_data.gd)
const CAMPAIGN := [37, 38, 1, 2, 3, 4, 5, 6, 7, 8, 9, 32, 33, 10, 11, 12, 13, 34, 29, 15, 17, 16, 36,
		14, 20, 39, 21, 35, 22, 23, 19, 24, 27, 25, 26, 30, 31]
enum {NONE, INTRO, MENU, SAVES, LOADING, BASE, BRIEFING, OUTFIT, LAUNCH, MISSION_ON, PAUSED, AFTER}

var udp := PacketPeerUDP.new()
var v: Node
var layer: CanvasLayer
var label: Label
var state := -1
var mission := 0
var movie := ""
var custom := false
var host_down := false                              # (flag 4: his suit burst, the mission failed)
var host_aborted := false                           # (flag 8: he aborted the mission)
var host_box := false                               # (flag 16: one of the game's boxes waits for his answer)
var host_photo := false                             # (flag 32: his photo mode holds the mission)
var host_failed := false                            # (flag 64: the mission's objectives failed)
var last := -100.0
var clock := 0.0
var names := PackedStringArray()
var names_read := false
var host_op_m := 0                                  # the host's own name of mission MISSn host_op_m (0: none said yet)
var host_op := ""
var squad := 0                                      # the host's squad size, the lobby's 'GLB' "squad" (0 not known)
var versus := false                                 # the lobby's 'GLB' "versus" (coop_lobby.gd feed)
var lobby_node: Node                                # coop_lobby.gd (the guest's outfitting screen), once found
var lobby_brief := false                            # the briefing text handed to it
var briefs := PackedStringArray()
var briefs_read := false
var panel: PanelContainer
var panel_text: Label
var panel_of := -1
var brief_small := OS.get_environment("TN_COOP_BRIEF_SMALL") != "0"
const BRIEF_W := 0.34                               # of the window's width, at most
const BRIEF_MAXH := 0.25                            # of its height, at most
const BRIEF_HOLD_S := 6.0                           # a longer text: its first lines held that long...
const BRIEF_STEP_S := 3.5                           # ... then a line rolls up every that many s
const BRIEF_FADE_S := 30.0                          # then dimmed to BRIEF_FADE_A
const BRIEF_FADE_A := 0.55
var brief_t := 0.0                                  # (clock) the text shown from its top
var brief_folded := false                           # F1: only its title
var brief_eaten := false                            # an F1 press kept from the game: its release too
var brief_lines := PackedStringArray()              # the text wrapped to the panel's width
var brief_wrap := ""                                # (what it was wrapped for: mission, width, size)
var brief_hint: Label
var brief_k := -1.0                                 # (the scale its sizes were set for)
var movie_frame := -1                               # (-1 not said: an older host; -2 no video plays; -3 not known yet)
var movie_node: CoopMovie                           # coop_movie.gd
var debrief: CoopDebrief                            # his debriefing after the mission ('DBF', coop_debrief.gd)
var skip: CoopSkip                                  # the vote to skip the host's video ('SKP' / 'SKV', coop_skip.gd)
const NOTE_S := 12.0
const NOTE_AGAIN := 30.0
var note := ""                                      # the host's TN+ coop build is older: the notice ("" none)
var note_said := ""                                 # the one last shown
var note_t := -1.0                                  # when it began to show (-1: not yet)
var note_seen := -100.0                             # the last 'TNB'
var note_label: Label
const DEBRIEF_WAIT := 6.0
const DEBRIEF_QUIET := 1.0
var video_t := -100.0                               # his copy of the host's video last playing or wanted (DEBRIEF_QUIET)
var end_t := -100.0                                 # the mission's end (MISSION_ON / PAUSED -> another state); -100: none
var end_seen := true                                # since then, the end's video (or LOADING) seen: his debriefing may show
var line_in_lobby := false                          # the line handed to the lobby's row (coop_lobby.gd set_host_line)


func _ready() -> void:
	v = get_parent()
	udp.bind(port, "127.0.0.1")
	layer = CanvasLayer.new()
	layer.layer = 26                                    # over the HUD and the waiting panel, under Uplink's menu
	add_child(layer)
	label = Label.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 600
	label.add_theme_font_override("font", f)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.visible = false
	layer.add_child(label)
	movie_node = CoopMovie.new()
	movie_node.v = v
	add_child(movie_node)
	debrief = CoopDebrief.new()
	debrief.hs = self
	add_child(debrief)
	skip = CoopSkip.new()
	skip.v = v
	skip.host_heard = func() -> bool: return state >= 0 and clock - last < 6.0
	add_child(skip)


func _process(delta: float) -> void:
	clock += delta
	while udp.get_available_packet_count() > 0:
		var pk := udp.get_packet()
		if pk.size() >= 16 and pk.slice(0, 3).get_string_from_ascii() == "HST" and pk[3] >= 1:
			var was_state := state
			state = pk[4]
			mission = pk.decode_u16(5)
			movie = pk.slice(7, 15).get_string_from_ascii().strip_edges()
			custom = pk[15] & 2 != 0
			host_down = pk[15] & 4 != 0
			host_aborted = pk[15] & 8 != 0
			host_box = pk[15] & 16 != 0
			host_photo = pk[15] & 32 != 0
			host_failed = pk[15] & 64 != 0
			last = clock
			movie_frame = -1
			if pk.size() >= 18:
				var fr := pk.decode_u16(16)
				movie_frame = -2 if fr == 0xFFFF else (-3 if fr == 0xFFFE else fr)
			_end_step(was_state)
			movie_node.host(state, movie, movie_frame, mission, custom)
		elif pk.size() > 3 and pk.slice(0, 3).get_string_from_ascii() == "TNB":
			_tnp_build(pk)
		elif pk.size() > 3 and pk.slice(0, 3).get_string_from_ascii() == "DBF":
			debrief.feed(pk, clock)                     # his debriefing (coop_debrief.gd)
		elif pk.size() >= 15 and pk.slice(0, 3).get_string_from_ascii() == "SKP":
			skip.feed(pk)                               # the vote to skip the host's video (coop_skip.gd)
	if clock - last > 6.0 and movie_node.want != "":
		movie_node.want = ""                            # (no news from the host: his video not played on)
	_briefing_text()
	if movie_node.is_playing() and state in [LOADING, AFTER]:
		end_seen = true                                 # (the end's video: his debriefing comes after it)
	# (nor while his copy of the host's video is still to come: 'want' set, decoding or held. LOADING sets end_seen as
	# this packet comes, before his own video opens: the debriefing came up for the decoding's time, then the video)
	if movie_node.is_playing() or movie_node.want != "":
		video_t = clock
	debrief.show(debrief_due(state, end_seen, clock - end_t, host_down or host_aborted) and clock - last < 6.0
		and clock - video_t >= DEBRIEF_QUIET)
	_note()
	var t := _text()
	if movie_node.is_playing():
		t = ""                                          # (his video over the whole window: nothing in the way)
	var lob: Node = _lobby_up()
	if lob and lob.has_method("set_host_line"):
		lob.set_host_line(t)                            # (the lobby's own row: nothing of it covered)
		line_in_lobby = true
		t = ""
	elif line_in_lobby:
		line_in_lobby = false
		if lobby_node and is_instance_valid(lobby_node):
			lobby_node.set_host_line("")
	label.visible = t != ""
	if t == "":
		return
	label.text = t
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var k := clampf(vs.y / 1080.0, 0.7, 2.2)
	label.add_theme_font_size_override("font_size", maxi(12, roundi(22 * k)))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.10, 0.094, 0.88)
	sb.border_color = BLUE
	sb.border_width_bottom = maxi(2, roundi(3 * k))
	sb.content_margin_left = 18 * k
	sb.content_margin_right = 18 * k
	sb.content_margin_top = 8 * k
	sb.content_margin_bottom = 8 * k
	label.add_theme_stylebox_override("normal", sb)
	label.reset_size()
	label.position = _line_at(vs, label.size)


# each 'HST': the mission's end noted (its debriefing waits for the end's video: debrief_due)
func _end_step(was: int) -> void:
	if was in [MISSION_ON, PAUSED] and state not in [MISSION_ON, PAUSED]:
		end_t = clock
		end_seen = false
	elif state == LOADING:
		end_seen = true                                 # (the game's loading picture / the end's video on the way)


# his debriefing may show: the host's game on it (AFTER), after the end's video (or LOADING), or DEBRIEF_WAIT s after the
# mission's end without one; never with the host down or the mission aborted (down: the game's death menu, no debriefing)
static func debrief_due(st: int, seen: bool, since_end: float, down := false) -> bool:
	return st == AFTER and not down and (seen or since_end >= DEBRIEF_WAIT)


func _text() -> String:
	if state < 0:
		return ""
	if clock - last > 6.0:
		return "No news from the host's game (closed, or his Uplink stopped)."
	var m := _mission_name()
	match state:
		INTRO:
			return "The host's game is starting."
		MENU:
			return "The host is on the game's main menu."
		SAVES:
			return "The host is picking a saved game."
		LOADING:
			return _ended("The host's game is loading.")
		BASE:
			return "The host is in the base, on the way to the briefing" + (" of " + m if m != "" else "") + "."
		BRIEFING:
			return "The host is watching the briefing" + (" of " + m if m != "" else "") + ". You join when he picks the squad."
		OUTFIT:
			if versus:
				return "The host is outfitting his squad" + (" for " + m if m != "" else "") + ": in versus, you fight it."
			if squad == 1:
				return "The host is outfitting" + (" for " + m if m != "" else "") + ": a one-man mission, you follow him."
			return "The host is picking the squad" + (" for " + m if m != "" else "") + ": take a column below."
		LAUNCH:
			return "The squad is set: loading " + (m if m != "" else "the mission") + "..."
		PAUSED:
			if host_box:
				return ("Mission failed. " if host_failed else "") + "The host's game is asking him a question (Yes / No)."
			if host_photo:
				return "The host is in photo mode: his game is paused."
			return "The host's game is paused (pause, options, map, help)."
		AFTER:
			var e := _ended("Mission over: the host is on the debriefing.")
			if host_down or host_aborted:
				e += " He is choosing: Replay Mission or the main menu."   # (the game's death menu)
			return e
		MISSION_ON:
			if host_photo:
				return "The host is in photo mode: his game is paused."
	return ""                                            # (in the mission: nothing in the way)


# the line after a mission: his death or his abort (a newer host's flags), else what the state says
func _ended(otherwise: String) -> String:
	if host_down:
		return "Mission failed: the host is down."
	if host_aborted and host_failed:
		return "Mission failed: its objectives can no longer be met."
	return "Mission aborted by the host." if host_aborted else otherwise


func _mission_name() -> String:
	if custom:
		return "a custom mission"
	return mission_title(mission)


# "Mission 12 (Name)" of the MISSn number m ("" not known)
func mission_title(m: int) -> String:
	if m <= 0:
		return ""
	if not names_read:
		names_read = true
		if v.get("data") and v.data.has_method("data_dir"):
			var res = LGRes.open(v.data.data_dir().path_join("RESMISS.RES"))
			if res and res.has(1706):
				names = res.strings(1706)
	var nm := ""
	if m == host_op_m and host_op != "":
		nm = host_op.capitalize()                       # (the host's language: as his own screens and the lobby say it)
	elif m - 1 < names.size():
		nm = names[m - 1].strip_edges().capitalize()
	var pos := CAMPAIGN.find(m)
	var num := "Mission %d" % (pos + 1) if pos >= 0 else "MISS%d" % m
	return num + (" (" + nm + ")" if nm != "" else "")


# the host's name of his mission, from the lobby's state (coop_lobby.gd feed): "MISS22.RES" and "OPERATION DELCO".
# A generated mission (no number, no name) or an older host (no "op") changes nothing.
func host_name(msnfile: String, op: String) -> void:
	var u := msnfile.strip_edges().to_upper()
	var n := u.substr(4, u.length() - 8)
	if not (u.begins_with("MISS") and u.ends_with(".RES") and n.is_valid_int()) or op.strip_edges() == "":
		return
	host_op_m = n.to_int()
	host_op = op.strip_edges()


# the host's squad size (coop_lobby.gd feed, the lobby's "squad": 1 a one-man mission, 0 not known)
func host_squad(n: int) -> void:
	squad = n


# the versus mode (coop_lobby.gd feed, the lobby's "versus"; an older host: false)
func host_versus(on: bool) -> void:
	versus = on


# the guest's outfitting screen (coop_lobby.gd), when it is up: the briefing text goes in its panel
func _lobby_up() -> Node:
	if lobby_node == null or not is_instance_valid(lobby_node):
		lobby_node = null
		for n in v.get_children():
			var l = n.get("lobby")
			if l is Node and l.has_method("set_briefing"):
				lobby_node = l
				break
	return lobby_node if lobby_node and bool(lobby_node.get("shown")) else null


# the text briefing while the host's game plays the briefing's video: in the lobby's briefing panel when the lobby is
# up (never over its columns), else over the guest's view
func _briefing_text() -> void:
	var want := state == BRIEFING and clock - last < 6.0 and mission > 0 and not custom and not movie_node.is_playing()
	var lob: Node = _lobby_up() if want else null
	if lobby_brief and (lob == null or not want):
		lobby_brief = false
		if lobby_node and is_instance_valid(lobby_node):
			lobby_node.set_briefing("")
	if not want or lob:
		if panel:
			panel.visible = false
		if not want:
			return
	if not briefs_read:
		briefs_read = true
		if v.get("data") and v.data.has_method("data_dir"):
			var res = LGRes.open(v.data.data_dir().path_join("RESPTERM.RES"))
			if res and res.has(1455):
				briefs = res.strings(1455)
	if mission >= briefs.size() or briefs[mission].strip_edges().length() < 40:
		return
	if lob:
		lobby_brief = true
		lob.set_briefing(briefs[mission])
		return
	brief_place(get_viewport().get_visible_rect().size)


# the text briefing's panel over the guest's view, in a window of size vs (the test calls it: live/test_coop_brief.gd)
func brief_place(vs: Vector2) -> void:
	if brief_small:
		_brief_small(vs)
		return
	var k := clampf(vs.y / 1080.0, 0.7, 2.2)
	if panel == null:
		panel = PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.10, 0.094, 0.93)
		sb.border_color = BLUE
		sb.border_width_left = 4
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(22 * k)
		panel.add_theme_stylebox_override("panel", sb)
		var col := VBoxContainer.new()
		panel.add_child(col)
		var head := Label.new()
		head.name = "head"
		head.add_theme_font_override("font", label.get_theme_font("font"))
		head.add_theme_color_override("font_color", ORANGE)
		head.add_theme_font_size_override("font_size", maxi(12, roundi(24 * k)))
		col.add_child(head)
		panel_text = Label.new()
		panel_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
		panel_text.add_theme_font_override("font", f)
		panel_text.add_theme_font_size_override("font_size", maxi(11, roundi(21 * k)))
		panel_text.add_theme_color_override("font_color", Color8(214, 226, 220))
		col.add_child(panel_text)
		layer.add_child(panel)
	if panel_of != mission:
		panel_of = mission
		panel_text.text = briefs[mission].strip_edges()
	var head := panel.get_child(0).get_node("head") as Label
	var ht := "BRIEFING  ·  " + _mission_name()             # (again each time: the host's name may come after)
	if head.text != ht:
		head.text = ht
	var w := minf(vs.x * 0.62, 1100.0 * k)
	panel_text.custom_minimum_size.x = w - 44 * k
	panel.reset_size()
	panel.position = Vector2(roundf((vs.x - panel.size.x) * 0.5), roundf(vs.y * 0.13))
	panel.visible = true


# the small panel: the top left corner, BRIEF_W of the width and BRIEF_MAXH of the height at most, its title and F1 on
# the first row; a text longer than its lines rolls; dimmed after BRIEF_FADE_S s; folded (F1) to its first row
func _brief_small(vs: Vector2) -> void:
	var k := clampf(vs.y / 1080.0, 0.7, 2.2)
	var m := roundf(12 * k)
	var fs_h := maxi(12, roundi(17 * k))
	var fs := maxi(11, roundi(15 * k))                   # (11 px at 720p)
	var ls := maxi(1, roundi(2 * k))
	var sep := maxi(2, roundi(4 * k))
	var head: Label
	if panel == null:
		panel = PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var col := VBoxContainer.new()
		col.name = "col"
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(col)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(row)
		head = Label.new()
		head.name = "head"
		head.add_theme_font_override("font", label.get_theme_font("font"))
		head.add_theme_color_override("font_color", ORANGE)
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # (a long name: cut, never wider)
		row.add_child(head)
		brief_hint = Label.new()
		brief_hint.add_theme_font_override("font", label.get_theme_font("font"))
		brief_hint.add_theme_color_override("font_color", Color8(150, 165, 158))
		row.add_child(brief_hint)
		panel_text = Label.new()
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
		panel_text.add_theme_font_override("font", f)
		panel_text.add_theme_color_override("font_color", Color8(214, 226, 220))
		col.add_child(panel_text)
		layer.add_child(panel)
		panel.visible = false
	head = panel.get_child(0).get_child(0).get_node("head") as Label
	var bw := maxi(2, roundi(3 * k))
	if brief_k != k:                                    # (sizes set again only when the window's height changes)
		brief_k = k
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.10, 0.094, 0.88)
		sb.border_color = BLUE
		sb.border_width_left = bw
		sb.set_corner_radius_all(roundi(5 * k))
		sb.set_content_margin_all(m)
		panel.add_theme_stylebox_override("panel", sb)
		(panel.get_child(0) as VBoxContainer).add_theme_constant_override("separation", sep)
		head.add_theme_font_size_override("font_size", fs_h)
		brief_hint.add_theme_font_size_override("font_size", maxi(11, roundi(14 * k)))
		panel_text.add_theme_font_size_override("font_size", fs)
		panel_text.add_theme_constant_override("line_spacing", ls)
	if panel_of != mission:
		panel_of = mission
		brief_folded = false
		brief_t = clock
		brief_wrap = ""
	elif not panel.visible:
		brief_t = clock                                  # (back after his own video, say: from the top again)
	var ht := "BRIEFING  ·  " + _mission_name()             # (again each time: the host's name may come after)
	if head.text != ht:
		head.text = ht
	var hint := "F1 show" if brief_folded else "F1 hide"
	if brief_hint.text != hint:
		brief_hint.text = hint
	var w := floorf(minf(vs.x * BRIEF_W, 640.0 * k))
	var inner := w - 2 * m - bw
	var tf: Font = panel_text.get_theme_font("font")
	var key := "%d %d %d" % [mission, inner, fs]
	if brief_wrap != key:
		brief_wrap = key
		brief_lines = PackedStringArray()
		var blank := true
		for para in briefs[mission].replace("\r", "").strip_edges().split("\n"):
			var p := para.strip_edges()
			if p == "":
				if not blank:
					brief_lines.append("")
				blank = true
				continue
			blank = false
			brief_lines.append_array(preload("res://scripts/coop_net.gd").wrap_words(p, inner, tf, fs).split("\n"))
	# the lines that fit: the panel's height (margins, title row, gap, n lines) within BRIEF_MAXH of the window's
	var fh := tf.get_height(fs)
	var row_h := maxf(head.get_theme_font("font").get_height(fs_h), brief_hint.get_theme_font("font").get_height(brief_hint.get_theme_font_size("font_size")))
	var room := vs.y * BRIEF_MAXH - 2 * m - row_h - sep
	var n := maxi(2, floori((room + ls) / (fh + ls)))
	var t := clock - brief_t
	var extra := brief_lines.size() - n
	var skip := 0
	if extra > 0:                                       # rolls, then holds the end, then from the top again
		var p := fmod(t, BRIEF_HOLD_S * 2 + extra * BRIEF_STEP_S)
		if p >= BRIEF_HOLD_S:
			skip = mini(extra, int((p - BRIEF_HOLD_S) / BRIEF_STEP_S) + 1)
	var shown := "\n".join(brief_lines.slice(skip, skip + n))
	if panel_text.text != shown:
		panel_text.text = shown
	panel_text.visible = not brief_folded
	panel.custom_minimum_size = Vector2(w, 0)
	panel.reset_size()
	panel.size = Vector2(w, panel.get_combined_minimum_size().y)
	# under what it would cover: his own status line (coop_net.gd, top left), the host's line (centred). Its height is
	# set above from the window's alone: moved down, it stays within BRIEF_MAXH
	var at := Vector2(roundf(16 * k), roundf(16 * k))
	var h := panel.size.y
	var avoid := _brief_avoid(vs)
	for i in avoid.size() + 1:
		var moved := false
		for r: Rect2 in avoid:
			if r.intersects(Rect2(at, Vector2(w, h))):
				at.y = r.end.y + roundf(8 * k)
				moved = true
		if not moved:
			break
	at.y = minf(at.y, vs.y - h)
	panel.position = at
	panel.modulate.a = lerpf(1.0, BRIEF_FADE_A, clampf(t - BRIEF_FADE_S, 0.0, 1.0))
	panel.visible = true


# what the small panel keeps clear of, as they are this frame: the guest's status line (coop_net.gd's 'label' at
# (12, 8), layer 10: ONLINE · CONNECTED TO HOST, LINK LOST..., never hidden on the guest's side) and the host's line
# (this node's, centred: _line_at; measured from its text, not its last laid-out size)
func _brief_avoid(vs: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if v != null:
		for n in v.get_children():
			if n is CanvasLayer and (n as CanvasLayer).visible:
				var l = n.get("label")
				if l is Label and (l as Label).visible and (l as Label).text != "":
					out.append(Rect2((l as Label).position, (l as Label).get_combined_minimum_size()))
	if label.visible and label.text != "":
		var s := label.get_combined_minimum_size()
		out.append(Rect2(_line_at(vs, s), s))
	return out


# the host's line: centred, at 6 % of the window's height
func _line_at(vs: Vector2, s: Vector2) -> Vector2:
	return Vector2(roundf((vs.x - s.x) * 0.5), roundf(vs.y * 0.06))


# F1 while the small panel shows: folds it or opens it again; kept from the game (its release too). Not while Uplink's
# menu is open (a key being chosen there)
func brief_key(ev: InputEvent) -> bool:
	if not (ev is InputEventKey) or (ev as InputEventKey).physical_keycode != KEY_F1:
		return false
	if not ev.is_pressed():
		var was := brief_eaten
		brief_eaten = false
		return was
	if not (brief_small and panel != null and panel.visible) or _menu_open():
		return brief_eaten and ev.is_echo()
	brief_eaten = true
	if not ev.is_echo():
		brief_folded = not brief_folded
		if not brief_folded:
			brief_t = clock                              # (open again: bright, from the top)
	return true


func _menu_open() -> bool:
	var um = v.get("uplink_menu") if v != null else null
	return um is Node and um.has_method("is_open") and um.is_open()


# before the viewer's own _input (a child's comes first): its F1 never goes on to the host's game
func _input(event: InputEvent) -> void:
	if brief_key(event):
		get_viewport().set_input_as_handled()


# 'TNB': the host's TN+ coop build (live/coop_build.py): as his Uplink expects, or what the guest misses with it
func _tnp_build(pk: PackedByteArray) -> void:
	var j = JSON.parse_string(pk.slice(3).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return
	note_seen = clock
	var t: String = "" if bool(j.get("ok", true)) else str(j.get("guest", ""))
	if t == note:
		return
	note = t
	print("coop: the host's TN+ coop build: ", t if t != "" else "as his Uplink expects")
	if t == "":
		note_said = ""                                  # (put right: an older one later is said again)
		note_t = -1.0


# the notice of the host's older TN+ coop build, at the top: under the line of where his game is, or the briefing, or
# (in a mission) under the cockpit's top bars
func _note() -> void:
	if note_said != "" and clock - note_seen > NOTE_AGAIN:
		note_said = ""                                  # (nothing from the host a while: another session says it again)
	var hidden := movie_node.is_playing()               # (his video over the whole window: it waits)
	if note != "" and note != note_said and not hidden:
		note_said = note
		note_t = clock
	var on := note != "" and note == note_said and note_t >= 0.0 and clock - note_t < NOTE_S and not hidden
	if note_label == null:
		if not on:
			return
		note_label = Label.new()
		note_label.add_theme_font_override("font", label.get_theme_font("font"))
		note_label.add_theme_color_override("font_color", Color.WHITE)
		note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(note_label)
	note_label.visible = on
	if not on:
		return
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var k := clampf(vs.y / 1080.0, 0.7, 2.2)
	var fs := maxi(12, roundi(20 * k))
	note_label.add_theme_font_size_override("font_size", fs)
	note_label.text = preload("res://scripts/coop_net.gd").wrap_words(note, vs.x * 0.9 - 36 * k, note_label.get_theme_font("font"), fs)   # (9 tenths of the window at most)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.10, 0.094, 0.9)
	sb.border_color = ORANGE
	sb.border_width_bottom = maxi(2, roundi(3 * k))
	sb.content_margin_left = 18 * k
	sb.content_margin_right = 18 * k
	sb.content_margin_top = 8 * k
	sb.content_margin_bottom = 8 * k
	note_label.add_theme_stylebox_override("normal", sb)
	note_label.modulate.a = clampf((NOTE_S - (clock - note_t)) / 0.5, 0.0, 1.0)
	note_label.reset_size()
	var y := roundf(vs.y * 0.13)                        # (in a mission: under the cockpit's top bars, at the top of the view)
	if panel and panel.visible:
		y = panel.position.y + panel.size.y + roundf(10 * k)
	elif label.visible:
		y = label.position.y + label.size.y + roundf(10 * k)
	note_label.position = Vector2(roundf((vs.x - note_label.size.x) * 0.5), y)

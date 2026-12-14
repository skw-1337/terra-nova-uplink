# Test of scripts/coop_lobby.gd (the guest's Mission Outfitting lobby) without the game: a real lobby state captured
# from the game (live/test_coop_lobby_state.json, Mission 27) fed as 'GLB' packets, the buttons and lists used as a
# click would, and the 'L' requests read on a port of ours. Checks: no column of his before he takes one (the host's
# is never offered), "Take this column" asks for that column, the picker opens once it is his, a pilot that is not
# available can't be picked, the pilot / suit / weapon / ASF choices ask for the right items, a two-slot weapon locks
# the arm's second slot, the Scout suit hides it, the specialty's ASF can't be changed, the state sent twice does not
# send anything, a locked column has no controls, a mission hides the lobby.
# 13/12/2026 session: a pilot the mission placed (the column's "fixed") can't be changed and shows red; items outside
# the mission's lists by the names the host sends; a one-man mission hides the loadout and READY (his banner says so,
# host_state.gd); the host's briefing text goes in the briefing panel, under the columns; the host's lines (coop_net.gd).
# 13/12/2026 evening (RAPPORT_VIDEOS_1213): LEAVE right after TAKE THIS COLUMN (a double click) sends nothing; no key
# reaches the lobby's buttons; no column on yet: no "take a column", no placeholder loadout; the host's line in its own
# row; his debriefing after the end's video; the host's panel hidden over his videos; the guest's move keys by his map.
#   godot --headless --path . --script res://live/test_coop_lobby.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Lobby := preload("res://scripts/coop_lobby.gd")
const PORT := 48864                   # (off the app's ports, as test_coop_net.gd's)

var lobby
var rx := PacketPeerUDP.new()
var base := {}
var fails := 0
var checks := 0


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	rx.bind(PORT, "127.0.0.1")
	base = JSON.parse_string(FileAccess.get_file_as_string("res://live/test_coop_lobby_state.json"))
	lobby = Lobby.new()
	lobby.play_port = PORT
	var own := OS.get_user_data_dir().path_join("test_coop_lobby")   # (never the player's coop_loadouts.json)
	DirAccess.make_dir_recursive_absolute(own)
	lobby.loadouts_file = own.path_join("coop_loadouts.json")
	root.add_child(lobby)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _feed(st: Dictionary) -> void:
	lobby.feed(("GLB" + JSON.stringify(st)).to_utf8_buffer())


func _sent() -> Array:
	var out := []
	while rx.get_available_packet_count() > 0:
		var pk := rx.get_packet()
		if pk.size() > 1 and pk[0] == 76:            # 'L'
			out.append(JSON.parse_string(pk.slice(1).get_string_from_utf8()))
	return out


func _with(changes: Dictionary) -> Dictionary:
	var st: Dictionary = base.duplicate(true)
	for k in changes:
		st[k] = changes[k]
	return st


func _buttons(n: Node, out: Array) -> Array:
	for c in n.get_children():
		if c is Button and not (c is OptionButton):
			out.append(c)
		_buttons(c, out)
	return out


func _wait() -> void:
	await process_frame
	await process_frame
	OS.delay_msec(30)


func _run() -> void:
	# 1. not joined: three "Take this column" buttons (columns 2-4), none for the host's
	_feed(_with({"col": 0}))
	await _wait()
	var b := _buttons(lobby.cols_box, [])
	_check(b.size() == 3 and b.all(func(x): return x.text == "TAKE THIS COLUMN"), "3 columns to take, none for the host")
	var none_free := true
	for i in lobby.pilots_list.item_count:
		none_free = none_free and lobby.pilots_list.is_item_disabled(i)
	_check(none_free and lobby.suit_opt.disabled and lobby.ready_btn.disabled, "no pilot / loadout / ready before a column is his")
	_check(lobby.title.text.contains("OPERATION AEGIS"), "the operation in the title")
	_check(lobby.note_label.text.begins_with("Nik, we can't"), "the screen's note in the briefing")
	_check(lobby.root.visible, "lobby shown on the outfitting screen")
	b[1].pressed.emit()                              # column 3
	await _wait()
	var s := _sent()
	_check(s.size() == 1 and s[0]["act"] == "join" and int(s[0]["col"]) == 2, "take column 3 -> join col 2 (%s)" % [s])

	# 2. column 2 is his
	var cols: Array = base["cols"].duplicate(true)
	_feed(_with({"col": 1, "cols": cols}))
	await _wait()
	_check(not lobby.suit_opt.disabled and not lobby.ready_btn.disabled, "loadout and ready once the column is his")
	_check(lobby.spec_label.text.contains("Sensors") and lobby.slot_opts[0].tooltip_text.contains("Range"), "spec lines: his suit, his weapons on their drop-downs")
	var editing := false
	for c in lobby.cols_box.get_children():
		for l in c.find_children("*", "Label", true, false):
			editing = editing or l.text == "HOST EDITING"
	_check(editing, "the column the host is on is marked")
	b = _buttons(lobby.cols_box, [])
	_check(b.size() == 3 and b.any(func(x): return x.text == "LEAVE"), "a Leave button on his column")
	var leave_btn: Button = b.filter(func(x): return x.text == "LEAVE")[0]
	leave_btn.pressed.emit()                         # (the second click of a double click on TAKE THIS COLUMN)
	await _wait()
	_check(_sent().is_empty(), "LEAVE right after TAKE THIS COLUMN (its card built again under the mouse): nothing sent")
	lobby.join_t = -100.0
	leave_btn.pressed.emit()
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "leave", "LEAVE later: sent (%s)" % [s])
	_check(b.all(func(x): return x.focus_mode == Control.FOCUS_NONE) and lobby.ready_btn.focus_mode == Control.FOCUS_NONE
		and lobby.pilots_list.focus_mode == Control.FOCUS_NONE, "no key reaches READY, LEAVE, TAKE or the pilots (Space or Enter meant for a video)")
	_check(_sent().is_empty(), "showing the state sends nothing")
	_feed(_with({"col": 1, "cols": cols}))
	await _wait()
	_check(_sent().is_empty(), "the same state again sends nothing")

	# pilots: an available one is asked for, one away is disabled
	var pl: ItemList = lobby.pilots_list
	var dewitt := -1
	var ashford := -1
	for i in pl.item_count:
		var t := pl.get_item_text(i)
		if t.begins_with("DeWitt"):
			dewitt = i
		if t.begins_with("Ashford"):
			ashford = i
	_check(dewitt >= 0 and not pl.is_item_disabled(dewitt), "DeWitt available")
	_check(ashford >= 0 and pl.is_item_disabled(ashford), "Ashford (away) can't be picked")
	pl.item_selected.emit(dewitt)
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "pilot" and int(s[0]["row"]) == int(pl.get_item_metadata(dewitt)), "pick DeWitt -> pilot row (%s)" % [s])

	# suit: Standard
	var so: OptionButton = lobby.suit_opt
	var std := -1
	for i in so.item_count:
		if so.get_item_text(i) == "Standard Suit":
			std = i
	so.item_selected.emit(std)
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "suit" and int(s[0]["id"]) == 1, "Standard Suit -> suit 1 (%s)" % [s])

	# weapon: Laser in left arm 1
	var o0: OptionButton = lobby.slot_opts[0]
	var laser := -1
	for i in o0.item_count:
		if o0.get_item_text(i) == "Laser":
			laser = i
	o0.item_selected.emit(laser)
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "weapon" and int(s[0]["slot"]) == 0 and int(s[0]["id"]) == 4, "Laser in left arm 1 (%s)" % [s])

	# a two-slot weapon on the right arm: its second slot is locked; the Scout suit has no Missile Launcher
	var c1: Dictionary = cols[1].duplicate(true)
	c1["w"] = [4, 11, 10, 0]
	c1["suit"] = 2
	var cols2: Array = cols.duplicate(true)
	cols2[1] = c1
	_feed(_with({"col": 1, "cols": cols2}))
	await _wait()
	_check(lobby.slot_opts[3].disabled and not lobby.slot_opts[2].disabled, "Missile Launcher: right arm 2 locked")
	_check(lobby.slot_opts[2].get_item_text(lobby.slot_opts[2].selected).begins_with("Missile Launcher"), "right arm 1 shows the Missile Launcher")
	c1 = c1.duplicate(true)
	c1["suit"] = 0
	c1["w"] = [4, 4, 4, 4]
	cols2[1] = c1
	_feed(_with({"col": 1, "cols": cols2}))
	await _wait()
	var missile := false
	for i in lobby.slot_opts[0].item_count:
		missile = missile or lobby.slot_opts[0].get_item_text(i).begins_with("Missile")
	_check(not missile, "Scout Suit: no Missile Launcher offered")

	# ASF: the specialty's one is fixed, another one can be changed
	_check(lobby.asf_opt.disabled, "Demolition Pack (specialty) can't be changed")
	c1 = c1.duplicate(true)
	c1["asf"] = 8
	c1["suit"] = 2
	cols2[1] = c1
	_feed(_with({"col": 1, "cols": cols2}))
	await _wait()
	_check(not lobby.asf_opt.disabled, "Personal Shield can be changed")
	var jj := -1
	for i in lobby.asf_opt.item_count:
		if lobby.asf_opt.get_item_text(i) == "Jump Jet Booster":
			jj = i
	lobby.asf_opt.item_selected.emit(jj)
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "asf" and int(s[0]["id"]) == 4, "Jump Jet Booster -> asf 4 (%s)" % [s])

	# locked by the host: no controls, no Leave, no other column
	_feed(_with({"col": 1, "cols": cols2, "locked": true}))
	await _wait()
	b = _buttons(lobby.cols_box, [])
	_check(b.is_empty(), "locked: no column buttons")
	_check(lobby.suit_opt.disabled and lobby.slot_opts.all(func(x): return x.disabled) and lobby.asf_opt.disabled, "locked: loadout disabled")
	var all_off := true
	for i in lobby.pilots_list.item_count:
		all_off = all_off and lobby.pilots_list.is_item_disabled(i)
	_check(all_off, "locked: no pilot can be picked")

	# ready, chat, saved loadouts
	_feed(_with({"col": 1, "cols": cols2}))
	await _wait()
	_sent()
	lobby.ready_btn.toggled.emit(true)
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "ready" and s[0]["on"] == true, "READY -> ready on (%s)" % [s])
	lobby.chat_edit.text_submitted.emit("on y va ?")
	await _wait()
	s = _sent()
	_check(s.size() == 1 and s[0]["act"] == "chat" and s[0]["text"] == "on y va ?", "chat line sent (%s)" % [s])
	_feed(_with({"col": 1, "cols": cols2, "chat": [[1, "host", "ok go"], [2, "guest", "on y va ?"]]}))
	await _wait()
	_check(lobby.chat_log.text.contains("ok go") and lobby.chat_log.text.contains("on y va ?"), "chat shown")
	DirAccess.remove_absolute(lobby.loadouts_file)
	lobby.save_btns[1].pressed.emit()
	await _wait()
	_check(_sent().is_empty() and FileAccess.file_exists(lobby.loadouts_file) and not FileAccess.file_exists(Lobby.LOADOUTS), "SAVE 2 writes the file, sends nothing")
	lobby.load_btns[1].pressed.emit()
	await _wait()
	s = _sent()
	var acts := s.map(func(x): return x["act"])
	_check(acts.size() >= 3 and acts[0] == "suit" and acts.has("weapon") and acts[-1] == "asf", "LOAD 2 -> suit, weapons, ASF (%s)" % [acts])
	DirAccess.remove_absolute(lobby.loadouts_file)

	# a pilot the mission placed (red on the game's screen): no pilot to pick on his column, the plate red
	var cf: Array = base["cols"].duplicate(true)
	cf[1]["fixed"] = 1
	_feed(_with({"col": 1, "cols": cf}))
	await _wait()
	var none := true
	for i in lobby.pilots_list.item_count:
		none = none and lobby.pilots_list.is_item_disabled(i)
	_check(none and not lobby.suit_opt.disabled, "fixed pilot: no pilot to pick, his loadout still his")
	var red_fixed := false
	for l in lobby.cols_box.get_child(1).find_children("*", "Label", true, false):
		red_fixed = red_fixed or l.text.ends_with("fixed")
	_check(red_fixed, "fixed pilot: said on his column")
	_check(lobby.info.text.contains("mission's"), "fixed pilot: said in the line (%s)" % lobby.info.text)

	# items outside the mission's lists: the host's names (MISS39: pirate suit 3, weapons 15, 16, 17)
	var cn: Array = base["cols"].duplicate(true)
	cn[0]["suit"] = 3
	cn[0]["w"] = [15, 16, 17, 0]
	_feed(_with({"col": 0, "cols": cn, "names": {"s": {"3": "Pirate Suit"}, "w": {"15": "Pulsar", "16": "Particle Cannon", "17": "Grenade Launcher"}}}))
	await _wait()
	var texts := []
	for l in lobby.cols_box.get_child(0).find_children("*", "Label", true, false):
		texts.append(l.text)
	_check(texts.has("Pirate Suit") and texts.has("Particle Cannon") and texts.has("Grenade Launcher")
		and not texts.any(func(x): return x.begins_with("#") or x.begins_with("Suit ")), "host's pirate items by name (%s)" % [texts])

	# a one-man mission: no loadout, no READY
	var c_one: Array = base["cols"].duplicate(true)
	for k in [1, 2, 3]:
		c_one[k]["on"] = 0
	_feed(_with({"col": 0, "cols": c_one, "squad": 1}))
	await _wait()
	_check(not lobby.loadout_panel.visible and not lobby.ready_btn.is_visible_in_tree(), "one-man mission: loadout and READY hidden")
	_check(lobby.info.text.begins_with("A one-man mission"), "one-man mission: the line says so")
	_feed(_with({"col": 1, "cols": cols2}))
	await _wait()
	_check(lobby.loadout_panel.visible, "a squad again: loadout shown")

	# the host's briefing text: in the briefing panel, under the columns, never over them
	lobby.set_briefing("Nik, the briefing text. ".repeat(60))
	await _wait()
	var cr: Rect2 = lobby.cols_box.get_global_rect()
	var br: Rect2 = lobby.brief_scroll.get_global_rect()
	_check(lobby.brief_scroll.is_visible_in_tree() and lobby.picker.is_ancestor_of(lobby.brief_scroll), "briefing text in the lobby's briefing panel")
	_check(br.size.y > 0 and br.position.y >= cr.end.y - 1.0 and not br.intersects(cr), "briefing text under the columns (%s / %s)" % [br, cr])
	lobby.set_briefing("")
	await _wait()
	_check(not lobby.brief_scroll.visible and lobby.note_label.visible, "briefing gone: the note back")

	# the host's lines (coop_net.gd)
	var CN = load("res://scripts/coop_net.gd")
	_check(CN.lock_text(false, 1) == "Guest column: none (one-man mission)" and CN.lock_text(false, 4) == "Guest column: unlocked", "host: lock button on a one-man mission")
	# (Outfit Complete held for him: the bridge's 'hold', coop_lobby.py start_hold; no more "takes him as he is")
	var nr: String = CN.lobby_line({"outfit": true, "col": 1, "ready": false, "hold": "ready"})
	_check(nr.contains("NOT READY") and nr.contains("waits for him to press READY") and not nr.contains("as he is") and CN.guest_not_ready({"outfit": true, "col": 1, "hold": "ready"}), "host: guest not ready, Outfit Complete waits (%s)" % nr)
	var nc: String = CN.lobby_line({"outfit": true, "col": 0, "ready": false, "hold": "column", "squad": 4})
	_check(nc.contains("no column yet") and nc.contains("take one and press READY") and CN.guest_not_ready({"outfit": true, "col": 0, "hold": "column"}), "host: no column yet, Outfit Complete waits (%s)" % nc)
	_check(not CN.guest_not_ready({"outfit": true, "col": 1, "ready": true, "hold": ""}) and not CN.guest_not_ready({"outfit": true, "col": 0}), "host: no warning when ready or no hold")
	_check(not CN.guest_not_ready({"outfit": true, "col": 1, "hold": "ready", "mission": true}), "host: no warning in the mission")
	# (the guard off: TN_COOP_READY_GUARD=0 or versus, the state's 'guard' false: the warning as before, never silent)
	var off: String = CN.lobby_line({"outfit": true, "col": 1, "ready": false, "hold": "", "guard": false})
	_check(off.contains("GUEST NOT READY") and off.contains("as he is") and CN.guest_not_ready({"outfit": true, "col": 1, "hold": "", "guard": false}), "host: guard off, not READY: warned as before (%s)" % off)
	_check(not CN.guest_not_ready({"outfit": true, "col": 1, "ready": true, "hold": "", "guard": false}) and not CN.guest_not_ready({"outfit": true, "col": 0, "hold": "", "guard": false}), "host: guard off, READY or no column: no warning")
	_check(not CN.guest_not_ready({"outfit": true, "col": 1, "hold": "", "guard": true}), "host: guard on, nothing held: no warning")
	_check(CN.refused_text({"hold": "ready"}, "Callum") == "Waiting for Callum to press READY. Click again to start without him." and CN.refused_text({"hold": "column"}, "Callum").contains("take a column"), "host: the refusal's toast")
	# the guest's line over the columns (coop_lobby.gd info_text): the host waits for him
	_check(Lobby.info_text({"outfit": true, "squad": 4, "hold": "ready", "cols": []}, 2, false).contains("The host is waiting for you: press READY"), "guest: his column, not READY: the host waits for him")
	_check(Lobby.info_text({"outfit": true, "squad": 4, "hold": "ready", "cols": []}, 2, true).contains("press READY"), "guest: locked column, not READY: READY still asked")
	_check(Lobby.info_text({"outfit": true, "squad": 4, "hold": "column", "cols": []}, 0, false).contains("press READY: the host is waiting"), "guest: no column yet: take one and press READY")
	_check(Lobby.info_text({"outfit": true, "squad": 4, "hold": "", "ready": true, "cols": []}, 2, false).contains("Outfit Complete is his"), "guest: READY: Outfit Complete is the host's")
	_check(Lobby.info_text({"outfit": true, "squad": 1, "hold": "", "cols": []}, 0, false).contains("one-man"), "guest: one-man mission: no READY asked")
	_check(CN.lobby_line({"outfit": true, "col": 0, "squad": 1}).contains("one-man"), "host: one-man line")

	# the guest's banner (host_state.gd): a one-man mission doesn't say "take a column"
	var HS = load("res://scripts/host_state.gd")
	var hs = HS.new()
	var no_data := Node.new()
	hs.v = no_data                                   # (not in a viewer: no game files, the number only)
	hs.last = hs.clock
	hs.state = HS.OUTFIT
	hs.mission = 39
	hs.host_squad(1)
	var line: String = hs._text()
	_check(not line.contains("take a column") and line.contains("one-man"), "banner, one-man mission (%s)" % line)
	hs.host_squad(4)
	_check(hs._text().contains("take a column below"), "banner, a squad: take a column")
	hs.free()
	no_data.free()

	# 13/12/2026 evening: the launch, the host's line, the columns not set yet (RAPPORT_VIDEOS_1213)
	_check(CN.move_keys({}) == [0x11, 0x2D, 0x1E, 0x20], "guest's waiting screen: the game's move keys when none moved")
	_check(CN.move_keys({0x2C: 0x11, 0x11: 0}) == [0x2C, 0x2D, 0x1E, 0x20], "guest's waiting screen: forward moved onto another key")
	_check(CN.move_keys({0x11: 0}) == [0, 0x2D, 0x1E, 0x20], "guest's waiting screen: forward on no key")
	var hst := "HST".to_ascii_buffer()
	hst.append_array(PackedByteArray([1, 7, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF]))
	_check(not CN.hst_video(hst), "host: the outfitting screen, no video: his panel shown")
	hst[4] = 8
	_check(CN.hst_video(hst), "host: the launch (LAUNCH): his panel hidden")
	hst[4] = 5
	hst.encode_u16(16, 12)
	_check(CN.hst_video(hst), "host: a video's frame: his panel hidden")
	var menu_pk := hst.duplicate()
	menu_pk[4] = 2
	for i in 8:
		menu_pk[7 + i] = "HISPLASA".unicode_at(i)
	menu_pk.encode_u16(16, 5)
	_check(not CN.hst_video(menu_pk), "host: the main menu's animation (state 2, HISPLASA, frame 5): his panel shown")
	menu_pk[4] = 5
	_check(not CN.hst_video(menu_pk), "host: HISPLASA in any state: his panel shown")
	menu_pk[4] = 3
	menu_pk[7] = 0x53
	_check(not CN.hst_video(menu_pk), "host: a frame read in the saves list (state 3): his panel shown")
	_check(Lobby.cols_on({"cols": [{"on": 1}, {"on": 1}]}) and not Lobby.cols_on({"cols": [{"on": 1}, {"on": 0}, {"on": 0}]}), "cols_on: a teammate's column on")
	var wait_line: String = Lobby.info_text({"outfit": false, "squad": 0, "cols": [{"on": 1}, {"on": 0}, {"on": 0}, {"on": 0}]}, 0, false)
	_check(not wait_line.contains("already take a column") and wait_line.contains("come with it"), "no column on yet: no \"take a column\" (%s)" % wait_line)
	_check(Lobby.info_text({"outfit": false, "squad": 0, "cols": [{"on": 1}, {"on": 1}]}, 0, false).contains("already take a column"), "columns on before the outfitting screen: he can take one")
	_feed(_with({"col": 2, "outfit": false, "ready": true, "cols": [base["cols"][0], {"on": 0}, {"on": 0}, {"on": 0}]}))
	await _wait()
	_check(_buttons(lobby.cols_box, []).filter(func(x): return not x.is_queued_for_deletion()).is_empty() and not lobby.loadout_panel.visible,
		"no column on yet: no teammate's column, no loadout of placeholder gear, no READY (%d buttons, loadout %s)" % [
		_buttons(lobby.cols_box, []).filter(func(x): return not x.is_queued_for_deletion()).size(), lobby.loadout_panel.visible])
	lobby.set_host_line("The host is in the base.")
	await _wait()
	_check(lobby.host_line.visible and lobby.host_line.get_global_rect().end.y <= lobby.info.get_global_rect().position.y + 0.5,
		"the host's line in its own row, over the help line (%s / %s)" % [lobby.host_line.get_global_rect(), lobby.info.get_global_rect()])
	lobby.set_host_line("")
	_check(not lobby.host_line.visible, "the host's line gone")
	_check(not HS.debrief_due(HS.AFTER, false, 0.5) and HS.debrief_due(HS.AFTER, true, 0.5) and HS.debrief_due(HS.AFTER, false, HS.DEBRIEF_WAIT + 0.5)
		and not HS.debrief_due(HS.LOADING, true, 9.0), "his debriefing: after the end's video, or DEBRIEF_WAIT s after the end without one")
	# v5.6 review (14/12/2026): the death menu (host down / aborted): no debriefing however long it lasts (4)
	_check(not HS.debrief_due(HS.AFTER, false, 4.0) and HS.DEBRIEF_WAIT > 4.7, "his debriefing: not before the death's way to its menu (4.7 s)")
	_check(not HS.debrief_due(HS.AFTER, true, 30.0, true) and not HS.debrief_due(HS.AFTER, false, 30.0, true), "his debriefing: never with the host down or aborted (death menu)")
	var hs2 = HS.new()
	var no_data2 := Node.new()
	hs2.v = no_data2
	hs2.last = hs2.clock
	hs2.state = HS.AFTER
	hs2.host_down = true
	_check(hs2._text().contains("choosing"), "death menu: the host is choosing (%s)" % hs2._text())
	hs2.host_down = false
	_check(not hs2._text().contains("choosing"), "a won mission's debriefing: no choosing line")
	# versus (9): the banner asks no column, says no one-man
	hs2.state = HS.OUTFIT
	hs2.mission = 39
	hs2.host_squad(1)
	hs2.host_versus(true)
	_check(hs2._text().contains("versus") and not hs2._text().contains("one-man") and not hs2._text().contains("take a column"), "banner, versus (%s)" % hs2._text())
	hs2.free()
	no_data2.free()
	_check(Lobby.info_text({"outfit": true, "squad": 1, "versus": true, "hold": "", "cols": []}, 0, false).begins_with("Versus")
		and not Lobby.info_text({"outfit": true, "squad": 4, "versus": true, "hold": "", "cols": []}, 0, false).contains("Take a teammate"), "guest's line, versus: no one-man, no column asked")
	# the host's panel over a frozen frame number (2): hidden while it moves, shown once it stays 2 s
	var fz := "HST".to_ascii_buffer()
	fz.append_array(PackedByteArray([1, 11, 6, 0, 0x53, 0x4E, 0x48, 0x4E, 0x41, 0, 0, 0, 0, 0, 0]))
	var mem := {}
	fz.encode_u16(16, 40)
	var a1: bool = CN.hst_video_at(fz, mem, 10.0)
	fz.encode_u16(16, 44)
	var a2: bool = CN.hst_video_at(fz, mem, 10.25)
	var a3: bool = CN.hst_video_at(fz, mem, 11.0)
	var a4: bool = CN.hst_video_at(fz, mem, 12.5)
	_check(a1 and a2 and a3 and not a4, "host: a frame that moves hides his panel, one still 2 s does not (%s %s %s %s)" % [a1, a2, a3, a4])
	fz.encode_u16(16, 0)
	var h1: bool = CN.hst_video_at(fz, mem, 13.0)
	var h2: bool = CN.hst_video_at(fz, mem, 13.0 + CN.HST_HELD + 0.1)
	_check(h1 and not h2, "host: frame 0 held, then HST_HELD s on: shown (%s %s)" % [h1, h2])
	fz[4] = 8
	fz.encode_u16(16, 0xFFFF)
	_check(CN.hst_video_at(fz, mem, 30.0), "host: LAUNCH, no video (the mission loading): hidden as before")
	fz.encode_u16(16, 77)
	CN.hst_video_at(fz, mem, 31.0)
	_check(CN.hst_video_at(fz, mem, 33.5) and CN.hst_video_at(fz, mem, 60.0), "host: LAUNCH with a frozen frame number (the launch's video over, the mission loading): hidden as before")
	fz[4] = 6
	fz.encode_u16(16, 120)
	CN.hst_video_at(fz, mem, 70.0)
	var s1: bool = CN.hst_video_at(fz, mem, 72.5)
	fz.encode_u16(16, 121)
	var s2: bool = CN.hst_video_at(fz, mem, 72.75)
	_check(not s1 and s2, "host: a stall 2.5 s mid-video shows his panel, hidden again once the frame moves (%s %s)" % [s1, s2])
	# the guest's copy of the video (coop_movie.gd): held for good (1), a frozen frame / a video ended (2)
	var CM = load("res://scripts/coop_movie.gd")
	var mv = CM.new()
	root.add_child(mv)
	mv.failed["NODECODE"] = true                     # (nothing decoded: host() alone)
	mv.host(6, "BRIEF07A", -3, 7, false)
	_check(mv.want == "BRIEF07A" and mv.held, "video: frame not known: held on its first frame")
	mv.first_seen_us -= int((CM.HELD_MAX + 1.0) * 1e6)
	mv._process(0.0)
	_check(mv.want == "" and mv.ended == "BRIEF07A", "video: held past HELD_MAX s: stopped (want %s)" % mv.want)
	mv.host(6, "BRIEF07A", -3, 7, false)
	_check(mv.want == "", "video: the same name still said: not opened again")
	mv.host(6, "BRIEF07A", -2, 7, false)
	mv.host(6, "BRIEF07A", 1, 7, false)
	_check(mv.want == "BRIEF07A" and mv.ended == "", "video: 'none' said, then it plays again: opened")
	mv.host(8, "LOPTA", 50, 7, false)
	mv.host(8, "LOPTA", 51, 7, false)
	mv.still_us -= int((CM.STILL_MAX + 0.5) * 1e6)
	mv.host(8, "LOPTA", 51, 7, false)
	_check(mv.want == "" and mv.ended == "LOPTA", "video: its frame still STILL_MAX s: stopped")
	mv.host(8, "LOPTA", 51, 7, false)
	mv.host(8, "LOPTA", 50, 7, false)
	_check(mv.want == "" and mv.ended == "LOPTA", "video: stopped still, the same name and frame (or lower) said again: not reopened (no loop)")
	mv.host(8, "LOPTA", 52, 7, false)
	_check(mv.want == "LOPTA" and mv.ended == "", "video: stopped still, its frames going on again (a stall mid-video): reopened")
	mv.host(6, "BRIEF07A", -3, 7, false)
	mv.first_seen_us -= int((CM.HELD_MAX + 1.0) * 1e6)
	mv._process(0.0)
	mv.host(6, "BRIEF07A", 0, 7, false)
	_check(mv.want == "", "video: held too long, still frame 0: not reopened")
	mv.host(6, "BRIEF07A", 1, 7, false)
	_check(mv.want == "BRIEF07A" and mv.ended == "", "video: held too long, then released from its first frame: played")
	mv._end()
	mv.host(6, "BRIEF07A", 400, 7, false)
	_check(mv.want == "" and mv.ended == "BRIEF07A", "video: played to its end here: never reopened, whatever frame is said")
	mv.host(8, "SOPNKA", 3, 7, false)
	_check(mv.want == "SOPNKA" and mv.ended == "", "video: another video: played")
	mv.want = "SOPNKA"
	mv._end()
	_check(mv.want == "" and mv.ended == "SOPNKA", "video: played to its end (_end): not opened again while said")
	mv.queue_free()
	_feed(_with({"col": 1, "cols": cols}))
	await _wait()
	_check(lobby.root.visible and not lobby.shield.visible, "the outfitting screen again: shown, not covered")

	# in a mission: hidden
	_feed(_with({"col": 1, "mission": true, "outfit": false}))
	await _wait()
	_check(not lobby.root.visible, "mission: lobby hidden")

	# versus (9): no column to take, no loadout
	_feed(_with({"col": 0, "versus": true, "squad": 1}))
	await _wait()
	_check(_buttons(lobby.cols_box, []).filter(func(x): return not x.is_queued_for_deletion()).is_empty() and not lobby.loadout_panel.visible
		and lobby.info.text.begins_with("Versus"), "versus: no column to take, no loadout, its own line (%s)" % lobby.info.text)

	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

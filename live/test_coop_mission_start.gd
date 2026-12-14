# Test of the co-op guest's start of a mission without the game, Steam or a window: which map his window loads
# (scripts/coop_mission_pick.gd, coop_net.gd _follow_mission) and when the host's views wait behind the waiting
# screen (_map_hold), on the messages of the 13/12/2026 session (missions 2 -> 3, 4 -> 5: his window loaded MAP1,
# MAP38, MAP1); his COMM panel's rows once a squadmate is picked up (coop_hud.gd squad_shown). The coop_net.gd node
# is never put in the tree (no _ready: no Steam, no port, no log file); its viewer is a stand-in that records what it
# is asked to load. Files written only in its user folder (test_guard.gd: a private one), removed at the end.
#   godot --headless --path . --script res://live/test_coop_mission_start.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Pick := preload("res://scripts/coop_mission_pick.gd")
const CoopHud := preload("res://scripts/coop_hud.gd")
const BASE := 5
const BRIEFING := 6
const OUTFIT := 7
const LAUNCH := 8
const MISSION_ON := 9
const PAUSED := 10
const AFTER := 11

var fails := 0
var checks := 0


class Viewer:
	extends Node
	var current := {}
	var load_pending := ""
	var missions := [{"label": "02  OPERATION PANAMA", "file": "C:/TN/MISS38.RES"},
		{"label": "03  OPERATION EAGLE EYE", "file": "C:/TN/MISS1.RES"},
		{"label": "04  OPERATION SHERWOOD", "file": "C:/TN/MISS2.RES"},
		{"label": "05  OPERATION SEAGULL", "file": "C:/TN/MISS3.RES"},
		{"label": "Generator  FLAT", "file": "C:/TN/MISSFLAT.RES"}]
	var asked: Array[String] = []
	var instant := true                    # the load done at once (else: on_its_way, finished by done())
	var fail := false                      # the load fails: nothing changes (the viewer's "Cannot read")
	var editor = null                      # the mission editor (Editor: unsaved changes or not)

	func _load_by_label(t: String) -> void:
		asked.append(t)
		if fail:
			return
		if instant:
			done(t)
		else:
			load_pending = t

	func done(t: String) -> void:
		load_pending = ""
		current = {"entry": {"file": "C:/TN/" + t}, "map_path": "C:/TN/MAP_" + t}


class Editor:                              # mission_editor.gd as the follow sees it: unsaved changes (its box opens)
	extends RefCounted
	var dirty := false
	var lg = {}


class Hud:                                 # coop_hud.gd as coop_net.gd sees it: its lobby's state
	extends Node
	var lobby := Lobby.new()
	var ck_wait := false
	var ck_wait_t := -1.0


class Lobby:
	extends RefCounted
	var st := {}


class FakeSteam:
	extends RefCounted
	func sendP2PPacket(_peer, _data, _how, _ch) -> bool:
		return true
	func getFriendPersonaName(_id) -> String:
		return "friend"


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_targets()
	_holds()
	_follow()
	_squad()
	_hud_out()
	_stale_hold()
	_stale_launch()
	_reconnect()
	_retry()
	_lobby_clock()
	_hst_gate()
	_old_host_back()
	_msn_cross()
	_not_here()
	_hud_key()
	_hud_ckq()
	_sum()
	_load_grace()
	_msn_late()
	_stale_lag()
	_hud_stamp()
	_old_host_return()
	_editor_box()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _targets() -> void:
	# the host's game names the next mission from the debriefing on; his viewer's 'MSN' still says the one before
	_check(Pick.target(MISSION_ON, 38, false, "MISS38.RES", "MISS38.RES") == "MISS38.RES", "in mission 2: its map")
	_check(Pick.target(AFTER, 1, false, "MISS1.RES", "MISS38.RES") == "MISS1.RES", "debriefing: the next mission, not 'MSN'")
	for s in [BASE, BRIEFING, OUTFIT, LAUNCH]:
		_check(Pick.target(s, 1, false, "MISS1.RES", "MISS38.RES") == "MISS1.RES", "state %d: the next mission ahead" % s)
	_check(Pick.target(PAUSED, 1, false, "", "MISS38.RES") == "MISS1.RES", "PAUSED between LAUNCH and MISSION_ON: still the new one")
	_check(Pick.target(MISSION_ON, 1, false, "", "MISS38.RES") == "MISS1.RES", "first second of the mission, 'MSN' late: the new one")
	_check(Pick.target(2, 12, false, "", "MISS38.RES") == "", "main menu: nothing loaded (an old number)")
	_check(Pick.target(-1, 0, false, "", "M07.MIS") == "M07.MIS", "an older host (no 'HST'): 'MSN' as before")
	_check(Pick.target(-1, 0, false, "miss1.res", "MISS38.RES") == "MISS1.RES", "an older host, the lobby names the next: not the late 'MSN'")
	# a generated mission whose lobby file is blank (no MISS*.RES name): the host window's 'MSN' as the last mission
	# ended still names it for the new one's first seconds
	_check(Pick.target(MISSION_ON, 43, true, "", "MISS93.RES", "MISS93.RES") == "", "generated, no lobby file, 'MSN' still the last one: not loaded")
	_check(Pick.target(MISSION_ON, 43, true, "", "MISS94.RES", "MISS93.RES") == "MISS94.RES", "... its own 'MSN' then: loaded")
	_check(Pick.target(MISSION_ON, 3, false, "", "MISS3.RES", "MISS3.RES") == "MISS3.RES", "a campaign mission: never taken as stale")
	_check(Pick.target(OUTFIT, 43, true, "MISS93.RES", "MISS1.RES") == "MISS93.RES", "generated mission: the lobby's file")
	_check(Pick.target(MISSION_ON, 43, true, "", "MISS93.RES") == "MISS93.RES", "generated, no lobby file: 'MSN' in the mission")
	_check(Pick.target(OUTFIT, 43, true, "", "MISS1.RES") == "", "generated, no lobby file, out of it: nothing")
	_check(Pick.target(BASE, 0, false, "miss5.res", "") == "MISS5.RES", "no number yet: the lobby's file")


func _holds() -> void:
	_check(Pick.hold("MISS1.RES", "MISS38.RES", true, 1.0, MISSION_ON, "MISS38.RES"), "views of mission 3 on map 38: held")
	_check(not Pick.hold("MISS1.RES", "MISS1.RES", true, 1.0, MISSION_ON, "MISS38.RES"), "its map loaded: shown")
	_check(not Pick.hold("MISS1.RES", "MISS38.RES", false, 1.0, MISSION_ON, "MISS38.RES"), "a mission not in his files: shown on what he has")
	_check(not Pick.hold("MISS1.RES", "MISS38.RES", true, Pick.HOLD_MAX + 1.0, MISSION_ON, ""), "a load that never came: not held for ever")
	_check(Pick.hold("MISS1.RES", "MISS1.RES", true, 0.0, AFTER, "MISS38.RES"), "debriefing, next map loaded ahead: the last views not on it")
	_check(not Pick.hold("MISS38.RES", "MISS38.RES", true, 0.0, AFTER, "MISS38.RES"), "debriefing, same map: nothing held")
	_check(not Pick.hold("M07.MIS", "", false, 0.0, -1, ""), "an older host: never held")
	_check(Pick.listed([{"file": "C:/x/MISS1.RES"}], "miss1.res") and not Pick.listed([{"file": "C:/x/MISS1.RES"}], "MISS2.RES"), "listed")


# coop_net.gd as the guest's: the messages of a mission change, in their order, frame by frame
func _net() -> Array:
	var vp := Viewer.new()
	var hud := Hud.new()
	vp.add_child(hud)
	var cn = load("res://scripts/coop_net.gd").new()
	cn.host_mode = false
	cn.steam = FakeSteam.new()
	cn.peer = 1
	vp.add_child(cn)
	return [vp, hud, cn]


func _step(cn, st: int, mission: int, msn: String, lobby: String, hud) -> void:
	cn.host_game = st
	cn.host_mission = mission
	cn.msn_host = msn
	hud.lobby.st = {"msnfile": lobby}
	cn.clock += 0.5
	cn._follow_mission()


func _follow() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	_step(cn, MISSION_ON, 38, "MISS38.RES", "MISS38.RES", hud)
	_check(vp.asked == ["MISS38.RES"], "mission 2: its map once (%s)" % str(vp.asked))
	vp.asked.clear()
	cn.view_map = "MISS38.RES"
	_check(not cn._map_hold(), "mission 2's views on its map: shown")
	# 22:33:46 debriefing (the game already on mission 3), the video, the base, the briefing, outfitting; the host's
	# window says MISS38 every 2 s all along, and for the first seconds of mission 3
	_step(cn, AFTER, 1, "MISS38.RES", "MISS1.RES", hud)
	_check(cn._map_hold(), "debriefing with the next map loaded ahead: a late view of mission 2 not shown on it")
	for k in 6:
		_step(cn, AFTER, 1, "MISS38.RES", "MISS1.RES", hud)
	for s in [BASE, BRIEFING, OUTFIT, LAUNCH, PAUSED]:
		for k in 4:
			_step(cn, s, 1, "MISS38.RES", "MISS1.RES", hud)
	for k in 6:
		_step(cn, MISSION_ON, 1, "MISS38.RES" if k < 3 else "MISS1.RES", "MISS1.RES", hud)
	_check(vp.asked == ["MISS1.RES"], "mission 2 -> 3: MAP1 once, never MAP38 again (%s)" % str(vp.asked))
	_check(not cn._map_hold(), "mission 3's first views: on its map, shown")

	# a load that takes a while (the lobby's own or ours): asked once, held until it is there
	vp.asked.clear()
	vp.instant = false
	_step(cn, AFTER, 2, "MISS1.RES", "MISS2.RES", hud)
	_step(cn, BASE, 2, "MISS1.RES", "MISS2.RES", hud)
	_check(vp.asked == ["MISS2.RES"], "mission 4 asked once while it loads (%s)" % str(vp.asked))
	_step(cn, MISSION_ON, 2, "MISS1.RES", "MISS2.RES", hud)
	_check(cn._map_hold(), "mission 4's views before its map: held")
	vp.done("MISS2.RES")
	_step(cn, MISSION_ON, 2, "MISS2.RES", "MISS2.RES", hud)
	_check(not cn._map_hold() and vp.asked == ["MISS2.RES"], "its map there: shown, nothing more asked")
	# the lobby asked first: on its way, not asked twice
	vp.asked.clear()
	vp.load_pending = "MISS3.RES"
	_step(cn, AFTER, 3, "MISS2.RES", "MISS3.RES", hud)
	_check(vp.asked.is_empty(), "the lobby's load on its way: not asked again")
	# another map came in its place (the mission editor, an old 'MIS'): asked again
	vp.instant = true
	vp.load_pending = ""
	vp.done("MISS3.RES")
	_step(cn, OUTFIT, 3, "MISS2.RES", "MISS3.RES", hud)
	vp.done("MISSFLAT.RES")
	_step(cn, OUTFIT, 3, "MISS2.RES", "MISS3.RES", hud)
	_check(vp.asked == ["MISS3.RES"], "its map replaced by another: asked again (%s)" % str(vp.asked))
	# a mission he does not have: nothing asked, nothing held
	vp.asked.clear()
	cn.view_map = "MISS3.RES"
	_step(cn, BASE, 77, "MISS3.RES", "MISS77.RES", hud)
	_check(vp.asked.is_empty() and not cn._map_hold(), "a mission not in his files: not asked, views not held")
	# his HUD waiting for the new mission's cockpit picture: the views wait with it, once its 'GHD' came
	hud.ck_wait = true
	_check(not cn._hud_waits(), "HUD waiting, no 'GHD' yet: views not held for it")
	hud.ck_wait_t = 3.0
	_check(cn._hud_waits(), "HUD waiting after its first 'GHD': views held with it")
	hud.ck_wait = false
	_check(not cn._hud_waits(), "its cockpit came: views shown")
	# an older host (no 'HST'): 'MSN' followed as before
	var o := _net()
	_step(o[2], -1, 0, "MISS2.RES", "", o[1])
	_check((o[0] as Viewer).asked == ["MISS2.RES"], "an older host: his window's mission loaded")
	for n in [vp, o[0]]:
		n.free()


func _squad() -> void:
	var seen := {}
	var before: Array = CoopHud.squad_shown([[30, 100, 0], [49, 80, 4], [50, 90, 6], [51, 70, 7]], PackedByteArray([100, 60, 95, 40]), seen)
	_check(before[0].size() == 4, "with their pilots: all shown")
	var rows := [[30, 100, 0], [49, 80, 255], [50, 90, 6], [51, 70, 255]]
	var r: Array = CoopHud.squad_shown(rows, PackedByteArray([100, 60, 95, 40]), seen)
	_check(r[0] == [[30, 100, 0], [50, 90, 6]] and r[1] == PackedByteArray([100, 95]),
		"picked up (pilot 255 after a pilot): their rows go, the health bytes in step (%s %s)" % [str(r[0]), str(r[1])])
	var h: Array = CoopHud.squad_shown([[30, 100, 255]], PackedByteArray(), {})
	_check(h[0].size() == 1, "the host's row stays whatever its pilot")
	var s: Array = CoopHud.squad_shown([[30, 100, 0], [40, 50, 3]], PackedByteArray([100]), {})
	_check(s[0].size() == 2 and s[1].size() == 1, "an older host's short health: kept as it came")
	# versus (coop_guest.py enemies_now): suits with no pilot record, pilot 255 all along
	var vs := {}
	var v: Array = CoopHud.squad_shown([[60, 100, 255], [61, 80, 255], [62, 70, 255]], PackedByteArray([100, 80, 70]), vs)
	v = CoopHud.squad_shown([[60, 100, 255], [61, 80, 255], [62, 70, 255]], PackedByteArray([100, 80, 70]), vs)
	_check(v[0].size() == 3 and v[1].size() == 3, "versus: the pilotless suits all stay (%s)" % str(v[0]))


func _hud_out() -> void:
	_check(not CoopHud.out_long(MISSION_ON, 10.0), "in a mission: never dropped")
	_check(CoopHud.out_long(BASE, 1.0) and not CoopHud.out_long(BASE, 0.5), "the base: dropped after 1 s")
	_check(not CoopHud.out_long(AFTER, 1.2), "AFTER read 1.2 s (his entity's record, a flicker): kept")
	_check(CoopHud.out_long(AFTER, 3.0), "AFTER 3 s: the mission's end, dropped")


# a generated mission with no lobby file: the late 'MSN' (the last one) not loaded, the views held while it lasts
func _stale_hold() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	cn.host_custom = true
	cn.msn_host = "MISSFLAT.RES"
	hud.lobby.st = {"msnfile": ""}
	vp.done("MISSFLAT.RES")
	cn._hst_said(MISSION_ON)
	cn.clock += 5.0
	cn._hst_said(AFTER)                          # (the last mission's end: his window says MISSFLAT)
	cn._hst_said(OUTFIT)
	cn.clock += 5.0
	cn._hst_said(MISSION_ON)                     # (the next generated one, the same 'MSN' still)
	_check(cn.msn_stale == "MISSFLAT.RES" and cn.mission_in_t == cn.clock, "'MSN' kept as his game left the mission")
	cn.clock += 1.0
	cn._follow_mission()
	_check(vp.asked.is_empty() and cn._map_hold(), "late 'MSN' of the last generated mission: nothing asked, views held")
	cn.clock += Pick.STALE_MAX
	_check(not cn._map_hold(), "... not longer than STALE_MAX (the same mission again)")
	vp.free()


# the same with the lobby's LAUNCH (8) between Mission Outfitting and MISSION_ON (host_state.py: the launch video, then
# the mission loading with his entity in use and his views coming, LOAD_HOLD s at most): held there too, not shown on
# the last mission's map
func _stale_launch() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	cn.host_custom = true
	cn.msn_host = "MISSFLAT.RES"
	hud.lobby.st = {"msnfile": ""}
	vp.done("MISSFLAT.RES")
	cn._hst_said(MISSION_ON)
	cn.view_map = "MISSFLAT.RES"
	cn.clock += 5.0
	cn._hst_said(AFTER)
	cn._hst_said(OUTFIT)
	cn.clock += 5.0
	_check(not cn._map_hold(), "LAUNCH case: Mission Outfitting, nothing held")
	cn._hst_said(LAUNCH)                         # (the launch video, then the loading: views come, same 'MSN')
	cn.clock += 12.0                             # (a long launch video: the hold has no clock of its own here)
	cn._follow_mission()
	_check(vp.asked.is_empty() and cn._map_hold(), "LAUNCH (loading), late 'MSN': nothing asked, views held")
	cn.msn_host = "MISSHILL.RES"                 # (his window names the new one: no longer stale)
	_check(not Pick.stale(LAUNCH, true, "", cn.msn_host, cn.msn_stale), "LAUNCH, its own 'MSN': not stale")
	cn.msn_host = "MISSFLAT.RES"
	cn.clock += 1.0
	cn._hst_said(MISSION_ON)
	_check(cn.mission_in_t == cn.clock and cn._map_hold(), "MISSION_ON after LAUNCH, 'MSN' still late: held")
	cn.clock += Pick.STALE_MAX
	_check(not cn._map_hold(), "... not longer than STALE_MAX from MISSION_ON")
	_check(not Pick.stale(LAUNCH, false, "", "MISS3.RES", "MISS3.RES"), "LAUNCH of a campaign mission: never stale")
	_check(not Pick.stale(LAUNCH, true, "MISS93.RES", "MISS93.RES", "MISS93.RES"), "LAUNCH, a lobby file: never stale")
	vp.free()


# a map asked of a host, then a reconnect: asked again, the last views' map forgotten
func _reconnect() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var cn = r[2]
	cn.msn_want = "MISS12.RES"
	cn.msn_want_t = 5.0
	cn.view_map = "MISS38.RES"
	cn.hold_said = "MISS12.RES"
	cn.msn_stale = "MISS38.RES"
	cn._link_reset()
	_check(cn.msn_want == "" and cn.view_map == "" and cn.hold_said == "" and cn.msn_stale == "" and cn.msn_want_t < 0.0,
		"a reconnect: the last host's asked map, views' map and late 'MSN' forgotten")
	vp.free()


# (review of 14/12/2026) a load that failed: asked again RETRY_S apart, RETRY_MAX times, then again from his base;
# the hold's clock from the first ask (never held for ever)
func _retry() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.fail = true
	_step(cn, OUTFIT, 2, "", "MISS2.RES", hud)
	_check(vp.asked == ["MISS2.RES"], "failed load: asked once (%s)" % str(vp.asked))
	_step(cn, OUTFIT, 2, "", "MISS2.RES", hud)
	_check(vp.asked.size() == 1, "... not again at once")
	for k in 40:
		_step(cn, OUTFIT, 2, "", "MISS2.RES", hud)
	_check(vp.asked.size() == 1 + Pick.RETRY_MAX, "... again RETRY_S apart, RETRY_MAX times (%d asks)" % vp.asked.size())
	cn.host_game = OUTFIT
	_step(cn, MISSION_ON, 2, "", "MISS2.RES", hud)
	_check(not cn._map_hold(), "a load that never came: views not held for ever")
	cn.host_game = MISSION_ON
	cn._hst_said(AFTER)
	cn._hst_said(BASE)
	_step(cn, BASE, 2, "", "MISS2.RES", hud)
	_check(vp.asked.size() == 2 + Pick.RETRY_MAX, "... and again from his base (%d asks)" % vp.asked.size())
	vp.fail = false
	for k in 10:
		_step(cn, BASE, 2, "", "MISS2.RES", hud)
	_check(vp.current["entry"]["file"].ends_with("MISS2.RES") and cn.msn_want == "", "the retry that works: loaded, nothing more asked")
	vp.free()


# the lobby's load on its way when the follow looks: its clock taken, its failure not holding his views for ever
func _lobby_clock() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.load_pending = "MISS3.RES"
	_step(cn, MISSION_ON, 3, "", "MISS3.RES", hud)
	_check(vp.asked.is_empty() and cn.msn_want == "MISS3.RES", "the lobby's load on its way: taken as asked, not asked twice")
	_check(cn._map_hold(), "... its views held meanwhile")
	vp.load_pending = ""                          # (it failed: the viewer's "Cannot read")
	cn.clock += Pick.HOLD_MAX + 0.5
	_check(not cn._map_hold(), "... not longer than HOLD_MAX (it failed)")
	vp.free()


# after a join: his 'HST' waited for (HST_GATE_S at most) before anything is followed; an older host after it
func _hst_gate() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	cn._link_reset()
	hud.lobby.st = {"msnfile": "MISS38.RES"}      # (the lobby's state of before: the mission before)
	cn.msn_host = "MISS38.RES"
	cn.clock += 0.5
	cn._follow_mission()
	_check(vp.asked.is_empty(), "joined, nothing heard yet: nothing loaded")
	cn._heard()
	cn.clock += 0.3
	cn._follow_mission()
	_check(vp.asked.is_empty(), "first packets, no 'HST' yet: the lobby's late state not followed")
	cn.hst_t = cn.clock                           # (his 'HST': mission 3)
	cn.host_mission = 1
	cn._hst_said(MISSION_ON)
	cn._follow_mission()
	_check(vp.asked == ["MISS1.RES"], "his 'HST' came: his mission, once (%s)" % str(vp.asked))
	# an older host: no 'HST' ever, HST_GATE_S after the first packet the lobby's file / 'MSN' as before
	var o := _net()
	var ocn = o[2]
	ocn._link_reset()
	ocn.msn_host = "MISS2.RES"
	ocn._heard()
	ocn.clock += 0.5
	ocn._follow_mission()
	_check((o[0] as Viewer).asked.is_empty(), "an older host: waited HST_GATE_S first")
	ocn.clock += Pick.HOLD_MAX
	ocn._follow_mission()
	_check((o[0] as Viewer).asked == ["MISS2.RES"], "... then his window's mission (%s)" % str((o[0] as Viewer).asked))
	# a link back after it was lost: a fresh 'HST' waited for again
	cn.clock += 0.5
	cn.heard_t = cn.clock
	cn.clock += 0.2
	cn.host_mission = 2
	cn._follow_mission()
	_check(vp.asked == ["MISS1.RES"], "link back: the last 'HST' not followed before a fresh one")
	cn.clock += 1.0
	cn._follow_mission()
	_check(vp.asked == ["MISS1.RES", "MISS2.RES"], "... HST_GATE_S later: followed (%s)" % str(vp.asked))
	for n in [vp, o[0]]:
		n.free()


# an older host: his map never followed back to the one it left (the lobby's next one, then a late 'MSN' alone)
func _old_host_back() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.done("MISS38.RES")
	_step(cn, -1, 0, "MISS38.RES", "MISS1.RES", hud)
	_check(vp.asked == ["MISS1.RES"], "older host: the lobby's next mission")
	_step(cn, -1, 0, "MISS38.RES", "", hud)
	_step(cn, -1, 0, "MISS38.RES", "", hud)
	_check(vp.asked == ["MISS1.RES"], "... the lobby's file gone, his late 'MSN': not back to the map left (%s)" % str(vp.asked))
	_step(cn, -1, 0, "MISS2.RES", "", hud)
	_check(vp.asked == ["MISS1.RES", "MISS2.RES"], "... another 'MSN': followed")
	vp.free()


# 'HST' number and 'MSN' that disagree in a mission (two of his 'MSN' at least): 'MSN' trusted, said; agreeing: nothing
func _msn_cross() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	cn.host_mission = 1
	cn.msn_host = "MISS38.RES"
	hud.lobby.st = {"msnfile": ""}
	cn._hst_said(MISSION_ON)
	cn._follow_mission()
	_check(vp.asked == ["MISS1.RES"], "in mission: the 'HST' number first")
	cn.msn_host = "MISS2.RES"
	for k in 20:
		cn.clock += 0.5
		cn._follow_mission()
	_check(cn.msn_trust and cn.map_target() == "MISS2.RES" and vp.asked == ["MISS1.RES", "MISS2.RES"], "'MSN' disagreeing for long: trusted (%s)" % str(vp.asked))
	cn._hst_said(AFTER)
	_check(not cn.msn_trust and not cn.msn_checked, "the mission over: checked again in the next")
	var o := _net()
	var ocn = o[2]
	ocn.host_mission = 1
	ocn.msn_host = "MISS1.RES"
	o[1].lobby.st = {"msnfile": ""}
	ocn._hst_said(MISSION_ON)
	for k in 12:
		ocn.clock += 0.5
		ocn._follow_mission()
	_check(not ocn.msn_trust and ocn.msn_checked, "agreeing: nothing changed")
	var q := _net()                               # (a late 'MSN', the last mission's: never trusted)
	var qcn = q[2]
	qcn.host_mission = 1
	qcn.msn_host = "MISS38.RES"
	q[1].lobby.st = {"msnfile": ""}
	qcn._hst_said(MISSION_ON)
	qcn.clock += 1.0
	qcn._hst_said(AFTER)
	qcn._hst_said(MISSION_ON)
	for k in 12:
		qcn.clock += 0.5
		qcn._follow_mission()
	_check(not qcn.msn_trust, "a late 'MSN' (the last mission's): not trusted")
	for n in [vp, o[0], q[0]]:
		n.free()


# a mission not in his files: said on screen, not only in the log; again as the mission starts
func _not_here() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	_step(cn, BASE, 77, "", "MISS77.RES", hud)
	_check(cn.toast_said == cn.NOT_HERE_TEXT, "not in his files: a notice on his screen")
	cn.toast_said = ""
	cn._hst_said(MISSION_ON)
	_check(cn.toast_said == cn.NOT_HERE_TEXT, "... again as the mission starts")
	vp.free()


# coop_hud.gd: another mission seen with no end between (the link lost across it, a rejoin): the last one's HUD dropped
const HudReset := "extends \"res://scripts/coop_hud.gd\"\nvar resets := 0\nvar sends := 0\nfunc _mission_reset() -> void:\n\tresets += 1\n\tck_wait = true\n\tck_wait_t = -1.0\n\tckq_n = 0\nfunc _ck_send() -> void:\n\tsends += 1\n"
const KeyNet := "extends Node\nvar key := \"\"\nfunc mission_key() -> String:\n\treturn key\n"
const HostState := "extends Node\nvar movie_node = null\nvar state := 9\nvar last := 0.0\nvar clock := 0.0\n"


func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s


func _hud_key() -> void:
	var vp := Node.new()
	var kn := Node.new()
	kn.set_script(_script(KeyNet))
	vp.add_child(kn)
	var h: Node = _script(HudReset).new()
	vp.add_child(h)
	kn.key = "38"
	h._mission_watch()
	_check(h.resets == 0, "first mission seen: nothing dropped")
	kn.key = ""
	h._mission_watch()
	kn.key = "38"
	h._mission_watch()
	_check(h.resets == 0, "a rejoin on the same mission: kept")
	kn.key = "1"
	h._mission_watch()
	_check(h.resets == 1, "another mission with no end seen (link lost across it): dropped")
	h.mission_cleared = true                      # (its end seen: dropped then already)
	kn.key = "2"
	h._mission_watch()
	_check(h.resets == 1, "another mission after an end seen: not dropped twice")
	_check(CoopHud.out_long(BRIEFING, 1.5) == false and CoopHud.out_long(BRIEFING, 3.0), "BRIEFING (a flicker in a mission can read it): 3 s")
	_check(CoopHud.out_long(OUTFIT, 1.0) and CoopHud.out_long(LAUNCH, 1.0), "outfitting, launch: 1 s as before")
	vp.free()


# coop_hud.gd: his own suit, his HUD coming, no cockpit picture in the mission: asked again ('CKQ'), bounded
func _hud_ckq() -> void:
	var vp := Node.new()
	var hs := Node.new()
	hs.set_script(_script(HostState))
	vp.add_child(hs)
	var h: Node = _script(HudReset).new()
	vp.add_child(h)
	h.cockpit = TextureRect.new()
	h.state = 0
	h.ck_wait = false
	for k in 100:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends >= 2 and h.sends <= CoopHud.CKQ_MAX, "no cockpit in his mission: asked again, a few times (%d)" % h.sends)
	for k in 400:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends == CoopHud.CKQ_MAX, "... CKQ_MAX times at most (%d)" % h.sends)
	var n0: int = h.sends
	h.cockpit.texture = ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
	h._mission_reset()
	h.cockpit.texture = ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
	for k in 50:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends == n0, "his cockpit there: nothing asked")
	h.cockpit.texture = null
	h.state = 1
	for k in 50:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends == n0, "watching the host (no suit of his): nothing asked")
	h.state = 0
	hs.state = 11
	for k in 50:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends == n0, "out of the mission: nothing asked")
	hs.state = 9
	h.ck_wait = true
	h.ck_wait_t = -1.0
	for k in 50:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends == n0, "a new mission before its first 'GHD': nothing asked (its own picture comes at the take)")
	h.ck_wait_t = h.clock
	for k in 30:
		h.clock += 0.1
		hs.clock = h.clock
		hs.last = h.clock
		h.last = h.clock
		h._ck_ask()
	_check(h.sends > n0, "... after it, none come: asked")
	h.cockpit.free()
	vp.free()


# the lobby's stamp of the host's mission file ("msnsum", coop_lobby.py): another version of it here said on screen;
# the host's file changed and this game's is now the same: loaded again
func _sum() -> void:
	var dir := OS.get_user_data_dir().path_join("follow_sum_test")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("MISS18.RES")
	var put := func(t: String) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(t)
		f.close()
	put.call("mine")
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.missions = [{"label": "My mission  X", "file": path}]
	var md5 := func(t: String) -> String:
		return t.md5_text()
	hud.lobby.st = {"msnfile": "MISS18.RES", "msnsum": md5.call("the host's")}
	cn.host_game = OUTFIT
	cn.host_mission = 18
	cn._follow_mission()
	vp.current = {"entry": {"file": path}, "map_path": ""}
	cn._follow_mission()
	_check(cn.toast_said == cn.NOT_SAME_TEXT, "another version of the mission here: said on screen")
	cn.toast_said = ""
	cn._follow_mission()
	_check(cn.toast_said == "", "... once")
	vp.asked.clear()
	put.call("the host's new")                    # (the host saved it again, and this game got his file)
	hud.lobby.st = {"msnfile": "MISS18.RES", "msnsum": md5.call("the host's new")}
	cn._follow_mission()
	_check(vp.asked == ["MISS18.RES"] and cn.toast_said == "", "the host's new file, the same here now: loaded again (%s)" % str(vp.asked))
	vp.asked.clear()
	cn._follow_mission()
	_check(vp.asked.is_empty(), "... once")
	var o := _net()                               # (an older host: no stamp, nothing said)
	(o[0] as Viewer).missions = [{"label": "My mission  X", "file": path}]
	(o[0] as Viewer).current = {"entry": {"file": path}, "map_path": ""}
	o[1].lobby.st = {"msnfile": "MISS18.RES"}
	o[2].host_game = OUTFIT
	o[2].host_mission = 18
	o[2]._follow_mission()
	_check(o[2].toast_said == "", "no stamp (an older host): nothing said")
	for n in [vp, o[0]]:
		n.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)


# host: a guest whose last word was "I load a map" (LDS) not let go after guest_drop_s: LOAD_GRACE_S more
func _load_grace() -> void:
	var cn = load("res://scripts/coop_net.gd").new()
	cn.host_mode = true
	cn.steam = FakeSteam.new()
	cn.peer = 1
	cn.lobby_id = 7
	cn.peer_ok = true
	cn.peer_hello = true
	cn.clock = 20.0
	cn.rx_t = 20.0
	cn.guest_load_t = 20.0
	cn.clock += cn.guest_drop_s + 2.0
	cn._watch_guest()
	_check(cn.peer_ok and not cn.guest_gone, "his window loading a map (LDS): not let go after guest_drop_s")
	_check(cn.clock - cn.rx_t < cn.guest_drop_s + cn.LOAD_GRACE_S and cn.rx_t - cn.guest_load_t < 1.0,
		"... LOAD_GRACE_S more at most")
	cn.free()


# (2nd review of 14/12/2026) joined in his base, his window's 'MSN' late into the mission for longer than STALE_MAX +
# MSN_DIFF_S (its start map, the map before the join; a slow load, the editor's box): never trusted, the 'HST' map kept;
# 'MSN' trusted only on the same other value twice, followed as it is, let go when it names the 'HST' number's
func _msn_late() -> void:
	for late in ["MISSFLAT.RES", "MISS2.RES"]:
		var r := _net()
		var vp: Viewer = r[0]
		var hud: Hud = r[1]
		var cn = r[2]
		cn._link_reset()
		cn._heard()
		cn.hst_t = cn.clock
		_step(cn, BASE, 3, "MISS2.RES", "", hud)
		_check(vp.asked == ["MISS3.RES"], "joined in his base: the 'HST' map (%s)" % str(vp.asked))
		_step(cn, LAUNCH, 3, late, "", hud)
		cn._hst_said(MISSION_ON)
		for k in 20:                              # (10 s of a late 'MSN')
			_step(cn, MISSION_ON, 3, late, "", hud)
		_check(not cn.msn_trust and cn.map_target() == "MISS3.RES" and vp.asked == ["MISS3.RES"],
			"'MSN' still %s 10 s into the mission: not trusted, nothing loaded (%s)" % [late, str(vp.asked)])
		for k in 8:
			_step(cn, MISSION_ON, 3, "MISS3.RES", "", hud)
		_check(cn.map_target() == "MISS3.RES" and vp.asked == ["MISS3.RES"], "... then right: the guest ends on the 'HST' map")
		vp.free()
	# two different readings in turn: never the same one twice, not trusted
	var f := _net()
	var fcn = f[2]
	fcn.host_mission = 1
	fcn.msn_host = "MISS38.RES"
	fcn._hst_said(MISSION_ON)
	for k in 24:
		_step(fcn, MISSION_ON, 1, "MISS2.RES" if (k / 3) % 2 == 0 else "MISS3.RES", "", f[1])
	_check(not fcn.msn_trust and (f[0] as Viewer).asked == ["MISS1.RES"], "'MSN' changing each reading: not trusted (%s)" % str((f[0] as Viewer).asked))
	# trusted, then it moves on (followed as it is), then it names the 'HST' number's: the number again
	var t := _net()
	var tcn = t[2]
	tcn.host_mission = 1
	tcn.msn_host = "MISS38.RES"
	tcn._hst_said(MISSION_ON)
	for k in 20:
		_step(tcn, MISSION_ON, 1, "MISS2.RES", "", t[1])
	_check(tcn.msn_trust and tcn.map_target() == "MISS2.RES", "the same other 'MSN' for long: trusted")
	_step(tcn, MISSION_ON, 1, "MISS3.RES", "", t[1])
	_check(tcn.map_target() == "MISS3.RES", "... followed as it is now, not a copy")
	_step(tcn, MISSION_ON, 1, "MISS1.RES", "", t[1])
	_check(not tcn.msn_trust and tcn.map_target() == "MISS1.RES", "... it names the 'HST' number's: trust let go")
	for n in [f[0], t[0]]:
		n.free()


# a generated mission with no lobby file, his window's 'MSN' late 6 s (more than STALE_MAX): the last map never loaded
# again; the same file reused and loaded here already: taken as its own after STALE_MAX (nothing loaded by it)
func _stale_lag() -> void:
	for here in ["MISS3.RES", "MISS38.RES"]:
		var r := _net()
		var vp: Viewer = r[0]
		var hud: Hud = r[1]
		var cn = r[2]
		cn.host_custom = true
		_step(cn, MISSION_ON, 43, "MISS38.RES", "", hud)
		cn._hst_said(MISSION_ON)
		cn.clock += 5.0
		cn._hst_said(AFTER)
		cn._hst_said(OUTFIT)
		cn.clock += 5.0
		cn._hst_said(MISSION_ON)
		vp.done(here)                             # (the map loaded here as the next mission starts)
		vp.asked.clear()
		for k in 12:                              # (6 s of the last 'MSN')
			_step(cn, MISSION_ON, 44, "MISS38.RES", "", hud)
		_check(vp.asked.is_empty(), "late 'MSN' 6 s, %s loaded here: the last map not loaded (%s)" % [here, str(vp.asked)])
		if here == "MISS38.RES":
			_check(cn.msn_stale == "" and cn.map_target() == "MISS38.RES", "... the same file loaded here: its own after STALE_MAX")
		_step(cn, MISSION_ON, 44, "MISS2.RES", "", hud)
		_check(vp.asked == ["MISS2.RES"], "... its own 'MSN' then: loaded once (%s)" % str(vp.asked))
		vp.free()


# two generated missions on the same file (the lobby's stamp differs): a rejoin across them drops the last one's HUD;
# a stamp missing a moment (a read error) or coming late: the same mission
func _hud_stamp() -> void:
	var r := _net()
	var hud: Hud = r[1]
	var cn = r[2]
	cn.host_custom = true
	cn.host_game = MISSION_ON
	hud.lobby.st = {"msnfile": "MISS18.RES", "msnsum": "AA"}
	_check(cn.mission_key() == "c:MISS18.RES#aa", "custom key: the file and its stamp (%s)" % cn.mission_key())
	hud.lobby.st = {"msnfile": "MISS18.RES"}
	_check(cn.mission_key() == "c:MISS18.RES", "... no stamp: the file alone")
	(r[0] as Node).free()
	_check(CoopHud.same_mission("c:F#a", "c:F") and CoopHud.same_mission("c:F", "c:F#a") and not CoopHud.same_mission("c:F#a", "c:F#b")
		and not CoopHud.same_mission("c:F", "c:G") and CoopHud.same_mission("3", "3") and not CoopHud.same_mission("3", "4"), "same_mission")
	var vp := Node.new()
	var kn := Node.new()
	kn.set_script(_script(KeyNet))
	vp.add_child(kn)
	var h: Node = _script(HudReset).new()
	vp.add_child(h)
	kn.key = "c:MISS18.RES"
	h._mission_watch()
	kn.key = "c:MISS18.RES#aa"
	h._mission_watch()
	_check(h.resets == 0, "the stamp coming after the file: the same mission")
	kn.key = "c:MISS18.RES"
	h._mission_watch()
	kn.key = "c:MISS18.RES#aa"
	h._mission_watch()
	_check(h.resets == 0 and h.mission_key_seen == "c:MISS18.RES#aa", "a stamp missing a moment: the same mission, kept with it")
	kn.key = ""
	h._mission_watch()
	kn.key = "c:MISS18.RES#bb"
	h._mission_watch()
	_check(h.resets == 1, "a rejoin in another generated mission on the same file: dropped")
	vp.free()


# an older host: once his window named the map asked, a later 'MSN' of the one left is followed (a save of it loaded)
func _old_host_return() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.done("MISS38.RES")
	_step(cn, -1, 0, "MISS38.RES", "MISS1.RES", hud)
	_step(cn, -1, 0, "MISS38.RES", "", hud)
	_check(vp.asked == ["MISS1.RES"], "older host, late 'MSN' of the map left: not followed")
	_step(cn, -1, 0, "MISS1.RES", "", hud)
	_step(cn, -1, 0, "MISS38.RES", "", hud)
	_check(vp.asked == ["MISS1.RES", "MISS38.RES"], "... his window on the new map, then back on the one left: followed (%s)" % str(vp.asked))
	vp.free()


# the guest's mission editor with unsaved changes: its box opened once, not again by the retries nor from his base
func _editor_box() -> void:
	var r := _net()
	var vp: Viewer = r[0]
	var hud: Hud = r[1]
	var cn = r[2]
	vp.fail = true                                 # (the box up: nothing loaded)
	vp.editor = Editor.new()
	vp.editor.dirty = true
	_step(cn, OUTFIT, 2, "", "MISS2.RES", hud)
	for k in 40:
		_step(cn, OUTFIT, 2, "", "MISS2.RES", hud)
	_check(vp.asked == ["MISS2.RES"], "unsaved changes: asked once, not again (%s)" % str(vp.asked))
	var t0: float = cn.msn_want_t
	cn._hst_said(LAUNCH)
	_step(cn, LAUNCH, 2, "", "MISS2.RES", hud)
	_check(vp.asked.size() == 1 and cn.msn_want_t == t0, "... nor from his launch (the hold's clock kept)")
	vp.editor.dirty = false                        # (he answered: not loaded, e.g. he kept his changes then saved)
	for k in 10:
		_step(cn, LAUNCH, 2, "", "MISS2.RES", hud)
	_check(vp.asked.size() == 2, "... no changes left: asked again (%d asks)" % vp.asked.size())
	vp.free()

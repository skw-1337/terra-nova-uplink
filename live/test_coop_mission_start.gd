# Test of the co-op guest's start of a mission without the game, Steam or a window: which map his window loads
# (scripts/coop_mission_pick.gd, coop_net.gd _follow_mission) and when the host's views wait behind the waiting
# screen (_map_hold), on the messages of the 13/12/2026 session (missions 2 -> 3, 4 -> 5: his window loaded MAP1,
# MAP38, MAP1); his COMM panel's rows once a squadmate is picked up (coop_hud.gd squad_shown). The coop_net.gd node
# is never put in the tree (no _ready: no Steam, no port, no log file); its viewer is a stand-in that records what it
# is asked to load. No file written.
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

	func _load_by_label(t: String) -> void:
		asked.append(t)
		if instant:
			done(t)
		else:
			load_pending = t

	func done(t: String) -> void:
		load_pending = ""
		current = {"entry": {"file": "C:/TN/" + t}, "map_path": "C:/TN/MAP_" + t}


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

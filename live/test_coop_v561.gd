# Test of the windows' side of the 14/12/2026 fixes (the laptop's read-only review), no game, no port, no file:
#  A. the lobby loads its mission's map only when the host's game is not known to be on another one
#     (coop_lobby.gd map_wanted: a guest who joined mid-mission, the lobby still naming the next mission);
#  B. (1) the target's armour bar: none for ARM_UNKNOWN (coop_hud.gd lock_bar), and an older window's formula draws it
#     full as the 100 sent before; (3) the view's own body freed (a spectator's watched suit's slot reused, a map loaded
#     again): read as null, never as a freed instance (viewer.gd _player_node and those that read it);
#  C. the cockpit's pictures on their own channel only to a guest that said "+ch2" (coop_net.gd view_channel), 'MSN'
#     on a change and every 10 s (msn_due);
#  D. a new mission's units against the editor's limits, the squad counted (mission_new.gd room_error).
# The viewer node is never put in the tree (no _ready, no window, no port, no file).
#   godot --headless --path . --script res://live/test_coop_v561.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Lobby := preload("res://scripts/coop_lobby.gd")
const Hud := preload("res://scripts/coop_hud.gd")
const Net := preload("res://scripts/coop_net.gd")
const MissionNew := preload("res://scripts/mission_new.gd")
const Viewer := preload("res://scripts/viewer.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("  ok    " if ok else "  FAIL  ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	# ---- A
	_check(Lobby.map_wanted("MISS13.RES", ""), "A: the host's map not known: the lobby's mission loaded")
	_check(Lobby.map_wanted("MISS13.RES", "MISS13.RES"), "A: the same map: loaded")
	_check(Lobby.map_wanted("miss13.res", "MISS13.RES"), "A: the same, another case: loaded")
	_check(not Lobby.map_wanted("MISS13.RES", "MISS12.RES"), "A: the host's game on mission 12: the lobby's 13 not loaded")
	_check(not Lobby.map_wanted("MISS13.RES", "USER01.RES"), "A: on a generated mission: not loaded")
	# the same through the lobby's own look-up (_net_target: the viewer's child with map_target, a stub of coop_net.gd)
	var stub_src := GDScript.new()
	stub_src.source_code = "extends Node\nvar t := \"\"\nfunc map_target() -> String:\n\treturn t\n"
	stub_src.reload()
	var lob = Lobby.new()
	var vp := Node.new()
	_check(lob._net_target(vp) == "", "A: no coop_net node: no target (the lobby's mission loaded)")
	var net = stub_src.new()
	vp.add_child(Node.new())
	vp.add_child(net)
	net.t = "MISS12.RES"                                       # (in a mission on another map: a guest who joined mid-way)
	_check(not Lobby.map_wanted("MISS13.RES", lob._net_target(vp)), "A: stub, host in mission 12: the lobby's 13 skipped")
	net.t = "MISS13.RES"                                       # (in the lobby, MissionPick.target on the lobby's file)
	_check(Lobby.map_wanted("MISS13.RES", lob._net_target(vp)), "A: stub, the lobby's own file: loaded")
	net.t = ""                                                 # (nothing known yet)
	_check(Lobby.map_wanted("MISS13.RES", lob._net_target(vp)), "A: stub, no target: loaded")
	vp.free()
	lob.free()
	# ---- B (1)
	_check(Hud.lock_bar(Hud.ARM_UNKNOWN) == 0, "B1: armour unknown: no bar (its end dots only)")
	_check(Hud.lock_bar(100) == 12 and Hud.lock_bar(50) == 6 and Hud.lock_bar(0) == 1, "B1: a suit's %: as before")
	_check(Hud.lock_bar(180) == 12, "B1: over 100 (never sent): full")
	_check(maxi(1, 255 * 12 / 100) >= 12, "B1: an older window's formula draws 255 as a full bar (the 100 it had)")
	# ---- B (3)
	var v = Viewer.new()
	var n := Node3D.new()
	v.live_player_node = n
	_check(v._player_node() == n, "B3: a live body: itself")
	n.free()
	_check(v._player_node() == null, "B3: freed: null")
	v._own_body_follow()                                       # (each raised 'previously freed instance' before)
	v._own_body_capture()
	v._own_shadow_fit()
	_check(true, "B3: the body's readers ran with it freed (no error above)")
	v.free()
	# ---- C
	var gck := "GCK".to_ascii_buffer()
	gck.resize(4000)
	var gpn := "GPN".to_ascii_buffer()
	gpn.resize(12000)
	var gpc := "GPC".to_ascii_buffer()
	gpc.resize(300)
	var hst := "HST".to_ascii_buffer()
	hst.resize(16)
	var gpw := "GPW".to_ascii_buffer()
	gpw.resize(2000)
	_check(Net.view_channel(gpw, true) == Net.CH_BIG and Net.view_channel(gpw, true) == Net.view_channel(gck, true),
			"C: GPW to a newer guest: the cockpit picture's channel (its palette arrives first)")
	_check(Net.view_channel(gpw, false) == Net.CH_VIEW and Net.view_channel(gpw, false) == Net.view_channel(gck, false),
			"C: GPW to an older guest: the views' channel, with the picture")
	_check(Net.view_channel(gck, true) == Net.CH_BIG and Net.view_channel(gpn, true) == Net.CH_BIG \
			and Net.view_channel(gpc, true) == Net.CH_BIG, "C: GCK, GPN and GPC to a newer guest: their own channel")
	_check(Net.view_channel(gck, false) == Net.CH_VIEW and Net.view_channel(gpn, false) == Net.CH_VIEW,
			"C: to an older guest (no +ch2): the views' channel, as before")
	_check(Net.view_channel(hst, true) == Net.CH_VIEW, "C: HST stays on the views' channel")
	_check(Net.CH_BIG != Net.CH_VIEW and Net.CH_BIG != Net.CH_INPUT, "C: a channel of its own")
	_check(Net.msn_due("MISS12.RES", "", 0.0), "C: MSN: the first at once")
	_check(not Net.msn_due("MISS12.RES", "MISS12.RES", 2.5), "C: MSN: not every 2 s any more")
	_check(Net.msn_due("MISS12.RES", "MISS12.RES", 10.0), "C: MSN: again after 10 s")
	_check(Net.msn_due("MISS13.RES", "MISS12.RES", 0.1), "C: MSN: at once on a change")
	_check(Net.hello_fresh(10.0, -100.0) and Net.hello_fresh(20.0, 10.0), "C: a first HELLO, or one after a silence: fresh")
	_check(not Net.hello_fresh(12.0, 10.0), "C: his HELLO every 2 s: not fresh (MSN kept at its 10 s)")
	# ---- D
	_check(MissionNew.room_error(_units(296, 0)) == "", "D: 296 units and the squad: 300, fits")
	_check(MissionNew.room_error(_units(297, 0)) != "", "D: 297 units and the squad: refused")
	_check(MissionNew.room_error(_units(56, 2)) == "", "D: 56 soldiers and the squad: 60 driven, fits")
	var e := MissionNew.room_error(_units(57, 2))
	_check(e.contains("60"), "D: 57 soldiers: refused, said (%s)" % e)
	_check(MissionNew.room_error(_units(56, 2), 1) != "", "D: 56 and one brought in later: refused")
	_check(MissionNew.room_error(_units(200, 4)) == "", "D: 200 unarmed buildings: not driven, fits")
	_check(MissionNew.room_error(_units(57, 4, true)) != "", "D: 57 armed buildings (group set): driven, refused")
	print("%d / %d checks pass" % [checks - fails, checks])
	quit(1 if fails else 0)


func _units(count: int, cls: int, grouped := false) -> Array:
	var out := []
	for i in count:
		var r := PackedByteArray()
		r.resize(MissionNew.REC)
		r[0] = cls
		r[7] = 1 if (cls != 4 or grouped) else 0
		out.append(r)
	return out

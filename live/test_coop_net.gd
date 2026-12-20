# Test of scripts/coop_net.gd without Steam: a host and a guest coop_net in one process over scripts/fake_steam.gd,
# the host bridge simulated by live/coop_net_sim_bridge.py (coop_view.py messages to the host's view port). This
# script plays the rest: the bridge's coop port (guest input, 'R' and 'VHZ' relayed to the simulator), the guest's
# viewer (live port, play port) and the guest's coop_hud.gd. Every port is the app's + 1000 (48834, 48831, 48841...):
# never a real session's (its fake packets went into one on 18/11/2026). Checks: the host's
# lobby, a guest turned away by a host with another coop version, a guest with another version (and one that never
# says HELLO) whose input stays out of the bridge, a late guest (HELLO, peer_ok, 'R', views rebuilt on its live port,
# HUD packets, mission name, the effects' frames, lightning and ground tiles (ANM, BLT, TXL: live/coop_fx_relay.py),
# input), the guest's own 'R', 20% loss, a slow upload on the host's side (the view rate, scripts/coop_rate.gd), the
# guest leaving and coming back (told on the host's screen; in a mission the invite list folded to its button; back by
# an invite, then by "Join game" in his friends list), a guest gone silent (let go, then taken back; with his jets on:
# his jets let go sooner, and what he still holds sent again), the lobby's controls hidden over the game's screens
# after a mission, an older TN+ coop build in the host's game (his line, the guest's notice), a link that never comes
# up (both told, Retry), Steam's refusals in words (a lobby not created, a place taken, a game closed), the host
# leaving.
# Files: only in its own folder of Godot's user folder (coop_recent.json, the session logs, the simulator's output),
# and it refuses to run unless that user folder is a temporary one (live/test_guard.gd).
#   APPDATA=<temp folder> godot --headless --path . --script res://live/test_coop_net.gd   (PYTHON: the python, else python3)
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const FakeSteam := preload("res://scripts/fake_steam.gd")
const CoopNet := preload("res://scripts/coop_net.gd")
const CoopView := preload("res://scripts/coop_view.gd")
const BRIDGE_IN := 48834             # the bridge's coop port: coop_net.gd's input_out (the app's 47834 + 1000)
const LIVE := 48831                  # (47831 + 1000)
const HUD := 48832                   # (47832 + 1000)
const PLAY := 48844                  # the guest's play port (the bridge's is BRIDGE_IN here: one machine)
const CTL := 48851                   # the simulator's control port
const VIEW_IN := 48841               # the host's coop_net.gd: what the bridge sends the guest (47841 + 1000)
const VIEW_IN3 := 48862              # (a third coop_net, a host whose lobby Steam refuses)
const HST := 48836                   # the guest's 'HST' to host_state.gd (47836 + 1000)
const CH_INPUT := 1


class Viewer:
	extends Node
	var current := {}
	var loaded: Array[String] = []

	func _load_by_label(t: String) -> void:
		loaded.append(t)
		current = {"entry": {"file": t}}


class RefusingSteam:                 # Steam's servers do not answer the first lobby asked for (EResult 16), then do
	extends "res://scripts/fake_steam.gd"
	var refuse := 1

	func createLobby(type_: int, max_members: int) -> void:
		if refuse > 0:
			refuse -= 1
			_later("lobby_created", [16, 0])
			return
		super(type_, max_members)


var net: FakeSteam.Net
var hs: FakeSteam                    # the host's Steam user
var gs: FakeSteam                    # the guest's
var host: CoopNet
var guest: CoopNet
var host_vp: Viewer
var guest_vp: Viewer
var bridge_in := PacketPeerUDP.new()
var live := PacketPeerUDP.new()
var hud := PacketPeerUDP.new()
var play := PacketPeerUDP.new()
var ctl := PacketPeerUDP.new()
var sim_pid := -1
var sim_out := ""
var own := ""                        # the test's folder in Godot's user folder
var t0 := 0.0
var inputs := []                     # [t, packet, host peer_ok then] at the bridge's coop port (not 'R')
var resyncs := []                    # t of each 'R' at the bridge's coop port
var lefts := []                      # t of each 'X' there (a guest left: his teammate back to the game's AI)
var rates := []                      # [t, views a second] of each 'VHZ' there (the view rate his link carries)
var views := []                      # [t, md5] on the guest's live port
var huds := []                       # [t, hex] on the guest's HUD port
var fxs := []                        # [t, packet] FX29 on the guest's live port (what each 6/29 is)
var livs := []                       # [t, packet] HAZE / IRVW on the guest's live port (relayed 'LIV')
var fxl := []                        # [t, packet] ANIM / BOLT / TEXL on the guest's live port (coop_fx_relay.gd)
var results := []                    # [ok, name, detail]
var own_huds := {}                   # (hex) HUD packets this script sent as the bridge would (the lobby's 'GLB')


func now() -> float:
	return Time.get_ticks_usec() / 1e6 - t0


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	t0 = Time.get_ticks_usec() / 1e6
	Engine.max_fps = 120
	_run()


func _process(_delta: float) -> bool:
	while bridge_in.get_available_packet_count() > 0:
		var pk := bridge_in.get_packet()
		if pk.size() == 1 and pk[0] == 82:                 # 'R': to the simulator, as the bridge would apply it
			resyncs.append([now()])
			ctl.put_packet(pk)
		elif pk.size() == 1 and pk[0] == 88:               # 'X': not the guest's input but the host's word on him
			lefts.append([now()])
		elif pk.size() == 4 and pk.slice(0, 3).get_string_from_ascii() == "VHZ":   # the view rate: to the simulator
			rates.append([now(), int(pk[3])])
			ctl.put_packet(pk)
		else:
			inputs.append([now(), pk, host.peer_ok if host else false])
	while live.get_available_packet_count() > 0:
		var lp := live.get_packet()
		if lp.size() >= 4 and lp.slice(0, 4).get_string_from_ascii() == "FX29":
			fxs.append([now(), lp])
		elif lp.size() >= 4 and lp.slice(0, 4).get_string_from_ascii() in ["HAZE", "IRVW"]:
			livs.append([now(), lp])
		elif lp.size() >= 4 and lp.slice(0, 4).get_string_from_ascii() in ["ANIM", "BOLT", "TEXL"]:
			fxl.append([now(), lp])
		else:
			views.append([now(), _md5(lp)])
	while hud.get_available_packet_count() > 0:
		huds.append([now(), hud.get_packet().hex_encode()])
	return false


func _md5(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(b)
	return h.finish().hex_encode()


func check(ok: bool, name: String, detail := "") -> void:
	results.append([ok, name, detail])
	print(("  ok    " if ok else "  FAIL  ") + name + ("   (" + detail + ")" if detail != "" else ""))


func wait(s: float) -> void:
	await create_timer(s).timeout


func until(cond: Callable, limit: float) -> float:
	var start := now()
	while not cond.call() and now() - start < limit:
		await process_frame
	return now() - start


func count(a: Array, from: float, to := 1e9) -> int:
	var n := 0
	for e in a:
		if e[0] >= from and e[0] < to:
			n += 1
	return n


func pct(a: Array, q: float) -> float:                    # the q-quantile of a list of numbers (0.5 = median, 1 = max); 9 if empty
	if a.is_empty():
		return 9.0
	var s := a.duplicate()
	s.sort()
	return s[clampi(ceili(q * s.size()) - 1, 0, s.size() - 1)]


func input_pk(tag: int, k: int) -> PackedByteArray:
	var pk := PackedByteArray([tag, 0, 0, 0])
	pk.encode_u16(1, 30 + k % 20)                           # K: scan code, down; M: dx, dy as the viewer would
	pk[3] = k & 1
	return pk


func send_input(tag: int, k: int) -> void:
	play.put_packet(input_pk(tag, k))


func got_input(tag: int, from: float, to := 1e9) -> int:
	var n := 0
	for e in inputs:
		if e[0] >= from and e[0] < to and e[1].size() > 0 and e[1][0] == tag:
			n += 1
	return n


func _run() -> void:
	print("coop_net.gd over fake Steam")
	bridge_in.bind(BRIDGE_IN, "127.0.0.1")
	live.bind(LIVE, "127.0.0.1")
	hud.bind(HUD, "127.0.0.1")
	play.set_dest_address("127.0.0.1", PLAY)
	ctl.set_dest_address("127.0.0.1", CTL)
	own = OS.get_user_data_dir().path_join("test_coop_net")
	DirAccess.make_dir_recursive_absolute(own)
	sim_out = own.path_join("coop_net_sim.txt")
	var py := OS.get_environment("PYTHON")
	if py == "":
		py = "python" if OS.get_name() == "Windows" else "python3"
	sim_pid = OS.create_process(py, [ProjectSettings.globalize_path("res://live/coop_net_sim_bridge.py"),
		"--out", sim_out, "--seconds", "180", "--ctl", str(CTL), "--view-port", str(VIEW_IN)])
	if sim_pid <= 0:
		check(false, "bridge simulator started", py)
		_end()
		return

	net = FakeSteam.Net.new()
	net.delay = 0.04
	net.jitter = 0.02
	net.rng.seed = 7
	hs = FakeSteam.new(net, "Host player")
	gs = FakeSteam.new(net, "Guest player")
	host_vp = Viewer.new()
	host_vp.current = {"entry": {"file": "C:/TN/MISSIONS/M07.MIS"}}
	guest_vp = Viewer.new()
	host = CoopNet.new()
	host.role = "host"
	host.fake_steam = hs
	guest = CoopNet.new()
	guest.role = "guest"
	guest.fake_steam = gs
	guest.play_in = PLAY
	for cn in [host, guest]:
		_test_ports(cn)
	root.add_child(host_vp)
	root.add_child(guest_vp)
	host_vp.add_child(host)
	guest_vp.add_child(guest)

	# --- the host's lobby
	await until(func(): return host.lobby_id != 0, 2.0)
	check(host.lobby_id != 0 and hs.getLobbyData(host.lobby_id, "coop_version") == CoopNet.COOP_VERSION,
		"host opens a lobby with coop_version", "lobby %d, version '%s'" % [host.lobby_id, hs.getLobbyData(host.lobby_id, "coop_version")])
	check(hs.rich.get("connect", "") == "+connect_lobby %d" % host.lobby_id, "host's rich presence: +connect_lobby")
	check(guest.peer == 0 and guest.wait_panel.visible, "guest waits for an invite")

	# --- the friends lists that replace Steam's overlay: the host's Invite buttons, the guest's JOIN on the host
	var row_btn := func(cn, who: String) -> Button:
		for h in cn.friends_box.get_children():
			if h is HBoxContainer and h.get_child(1).text == who:   # status dot, name, button
				return h.get_child(2)
		return null
	await until(func(): return row_btn.call(host, "Guest player") != null and row_btn.call(guest, "Host player") != null, 5.0)
	var inv: Button = row_btn.call(host, "Guest player")
	var join: Button = row_btn.call(guest, "Host player")
	check(host.friends_panel.visible and inv != null and inv.text == "Invite", "host: the guest in INVITE A FRIEND")
	check(guest.friends_panel.visible and join != null and join.text == "JOIN", "guest: the host in FRIENDS HOSTING A GAME")
	host.friends_search.text = "zzz"
	host.friends_search.text_changed.emit("zzz")
	await wait(0.2)
	var none_left: bool = row_btn.call(host, "Guest player") == null
	host.friends_search.text = "gues"
	host.friends_search.text_changed.emit("gues")
	await wait(0.2)
	check(none_left and row_btn.call(host, "Guest player") != null, "host: the search filters the friends list")
	host.friends_search.text = ""
	host.friends_search.text_changed.emit("")

	# --- a host with another coop version: the guest leaves its lobby
	var old_host := FakeSteam.new(net, "Old host")
	old_host.steamInitEx()
	old_host.createLobby(1, 2)
	var old_lobby := 0
	for id in net.lobbies:
		if net.lobbies[id]["owner"] == old_host.steam_id:
			old_lobby = id
	old_host.setLobbyData(old_lobby, "coop_version", "2")
	old_host.invite(gs.steam_id, old_lobby)
	await until(func(): return guest.version_msg != "", 2.0)
	check(guest.version_msg.contains("host 2") and guest.peer == 0 and guest.lobby_id == 0, "guest turned away by a host with another version",
		guest.version_msg)
	check(old_host.getNumLobbyMembers(old_lobby) == 1, "guest left that lobby", "%d members" % old_host.getNumLobbyMembers(old_lobby))
	old_host.leaveLobby(old_lobby)

	# --- the same coop protocol but another Uplink release (2.9 here), and a 2.7 host (coop 3, no uplink_version)
	for case in [["Next host", CoopNet.COOP_VERSION, "2.9.0", "friend is on Uplink 2.9"], ["2.7 host", "3", "", "friend is on Uplink 2.7"]]:
		guest.version_msg = ""
		var other := FakeSteam.new(net, case[0])
		other.steamInitEx()
		other.createLobby(1, 2)
		var other_lobby := 0
		for id in net.lobbies:
			if net.lobbies[id]["owner"] == other.steam_id:
				other_lobby = id
		other.setLobbyData(other_lobby, "coop_version", case[1])
		if case[2] != "":
			other.setLobbyData(other_lobby, "uplink_version", case[2])
		other.invite(gs.steam_id, other_lobby)
		await until(func(): return guest.version_msg != "", 2.0)
		check(guest.version_msg.contains(case[3]) and guest.peer == 0 and guest.lobby_id == 0, "%s: the guest is told who runs what" % case[0], guest.version_msg)
		other.leaveLobby(other_lobby)
	check(CoopNet.release_name("2.8.0-beta.1", "4") == "Uplink 2.8 beta" and CoopNet.release_name("2.7.1", "") == "Uplink 2.7.1"
		and CoopNet.release_name("", "3") == "Uplink 2.7", "release names", CoopNet.release_name("2.8.0-beta.1", "4"))
	check(CoopNet.same_release("2.8.0-beta.1", "2.8.0") and not CoopNet.same_release("2.8.0", "2.9.0") and CoopNet.same_release("", "2.9.0"),
		"same release: major and minor")

	# --- guests the host must not listen to: one that never says HELLO, one with another version
	var old_guest := FakeSteam.new(net, "Old guest")
	old_guest.steamInitEx()
	old_guest.joinLobby(host.lobby_id)
	await until(func(): return host.peer == old_guest.steam_id, 2.0)
	check(host.peer == old_guest.steam_id, "host sees a guest join (lobby_chat_update)")
	var t_old := now()
	for k in 5:
		old_guest.sendP2PPacket(hs.steam_id, input_pk(75, k), 2, CH_INPUT)
	await wait(0.5)
	check(not host.peer_hello and got_input(75, t_old) == 0, "no HELLO yet: its input stays out of the bridge", "%d at the bridge" % got_input(75, t_old))
	old_guest.sendP2PPacket(hs.steam_id, "HELLO2".to_ascii_buffer(), 2, CH_INPUT)
	for k in 5:
		old_guest.sendP2PPacket(hs.steam_id, input_pk(75, k), 2, CH_INPUT)
		old_guest.sendP2PPacket(hs.steam_id, "R".to_ascii_buffer(), 2, CH_INPUT)
	await wait(0.6)
	check(host.peer_hello and not host.peer_ok, "HELLO2: host knows the guest has another version", host.label.text.replace("\n", " "))
	old_guest.sendP2PPacket(hs.steam_id, ("HELLO" + CoopNet.COOP_VERSION + " 2.9.0").to_ascii_buffer(), 2, CH_INPUT)
	await wait(0.4)
	check(host.peer_hello and not host.peer_ok and host.label.text.contains("friend is on Uplink 2.9"), "HELLO with Uplink 2.9: host says who runs what",
		host.label.text.replace("\n", " "))
	check(got_input(75, t_old) == 0 and count(resyncs, t_old) == 0, "... and keeps its input and 'R' out of the bridge",
		"%d input, %d R" % [got_input(75, t_old), count(resyncs, t_old)])
	old_guest.run_callbacks()
	check(old_guest.getAvailableP2PPacketSize(0) == 0, "... and sends it no view", "%d bytes waiting" % old_guest.getAvailableP2PPacketSize(0))
	# the same version but no "+fx" in his HELLO (a 2.8 beta 1 or 2 guest, which drops them): no ANM / BLT / TXL for
	# him, the rest as before (here FXS)
	old_guest.sendP2PPacket(hs.steam_id, ("HELLO" + CoopNet.COOP_VERSION + " " + host.uplink_version).to_ascii_buffer(), 2, CH_INPUT)
	await until(func(): return host.peer_ok, 2.0)
	await wait(0.3)
	old_guest.run_callbacks()
	while old_guest.getAvailableP2PPacketSize(0) > 0:
		old_guest.readP2PPacket(old_guest.getAvailableP2PPacketSize(0), 0)
	var fxp := PacketPeerUDP.new()
	fxp.set_dest_address("127.0.0.1", VIEW_IN)
	for tg in ["ANM", "BLT", "TXL", "FXS"]:
		fxp.put_packet((tg + "\u0001\u0002\u0003\u0004").to_ascii_buffer())
	await wait(0.5)
	old_guest.run_callbacks()
	var got_tags := {}
	while old_guest.getAvailableP2PPacketSize(0) > 0:
		var op: Dictionary = old_guest.readP2PPacket(old_guest.getAvailableP2PPacketSize(0), 0)
		got_tags[(op.get("data", PackedByteArray()) as PackedByteArray).slice(0, 3).get_string_from_ascii()] = true
	check(host.peer_ok and not host.peer_fx and got_tags.has("FXS") and not (got_tags.has("ANM") or got_tags.has("BLT") or got_tags.has("TXL")),
		"a guest whose HELLO has no +fx: no ANM / BLT / TXL sent to him, the rest is", str(got_tags.keys()))
	old_guest.leaveLobby(host.lobby_id)
	await until(func(): return host.peer == 0, 2.0)
	check(host.peer == 0 and not host.peer_hello and host.label.text.contains("CONNECTABLE"), "that guest leaves: host connectable again")

	# --- the guest joins late (the bridge has been sending for a few seconds)
	await wait(maxf(0.0, 4.0 - now()))
	var t_join := now()
	hs.invite(gs.steam_id, host.lobby_id)
	var took := await until(func(): return host.peer_ok and guest.peer != 0, 4.0)
	check(guest.lobby_id == host.lobby_id and guest.peer == hs.steam_id and host.peer == gs.steam_id, "guest joins the host's lobby",
		"%.2f s" % took)
	check(host.peer_ok and host.peer_hello, "HELLO3: peer_ok on the host", host.label.text.replace("\n", " "))
	await until(func(): return count(resyncs, t_join) > 0, 2.0)
	check(count(resyncs, t_join) > 0, "host asks the bridge for decor and keyframe ('R')", "%d" % count(resyncs, t_join))
	await until(func(): return count(views, t_join) > 0, 4.0)
	var t_view := now()
	check(count(views, t_join) > 0, "late guest: view rebuilt on its live port", "first after %.2f s" % (t_view - t_join))
	await wait(3.0)
	var rate := count(views, t_view, t_view + 3.0) / 3.0
	check(rate > 16.0, "views on the guest's live port, no loss", "%.1f a second (20 sent)" % rate)
	check(not guest.wait_panel.visible and guest.label.text.contains("CONNECTED TO HOST"), "guest shows connected, no waiting screen",
		guest.label.text.replace("\n", " "))
	check(count(huds, t_join) >= 4, "GHD packets on the guest's HUD port", "%d in %.1f s" % [count(huds, t_join), now() - t_join])
	check(guest_vp.loaded.has("M07.MIS"), "guest loads the host's mission (MSN)", str(guest_vp.loaded))
	# what each 6/29 is (a jetpack's trail, a tree's smoke), as coop_guest.py fx29 sends it: FXS -> FX29 on his viewer
	var pay := PackedByteArray([2, 0, 7, 0, 0, 0, 9, 9, 0, 0, 0, 8])   # entity 7 a jetpack's trail, 9 smoke
	var fx_pk := "FXS".to_ascii_buffer()
	fx_pk.append_array(pay)
	var fx_out := PacketPeerUDP.new()
	fx_out.set_dest_address("127.0.0.1", VIEW_IN)
	var t_fx := now()
	fx_out.put_packet(fx_pk)
	await until(func(): return count(fxs, t_fx) > 0, 2.0)
	check(count(fxs, t_fx) == 1 and (fxs[-1][1] as PackedByteArray).slice(4) == pay, "6/29 sorts reach the guest's viewer (FXS -> FX29)",
		"%d" % count(fxs, t_fx))
	# the bridge's own packets about the picture, as coop_guest.py relay sends them: 'LIV' + packet, listed tags only
	var haze := "LIVHAZE".to_ascii_buffer()
	haze.append_array(PackedByteArray([0, 0, 0xC6, 0x42]))   # k 99.0
	var irvw := "LIVIRVW".to_ascii_buffer()
	irvw.append(1)                                           # the host's infrared view: his own, not relayed
	var t_liv := now()
	fx_out.put_packet(irvw)
	fx_out.put_packet(haze)
	await until(func(): return count(livs, t_liv) > 0, 2.0)
	await wait(0.3)
	check(count(livs, t_liv) == 1 and (livs[-1][1] as PackedByteArray) == haze.slice(3), "LIV: HAZE reaches the guest's viewer as the bridge sent it, IRVW does not",
		"%d" % count(livs, t_liv))
	# the effects' frames, the SIR's lightning and snow on two ground tiles as coop_guest.py sends them online
	# (live/coop_fx_relay.py, from the simulator): ANM, BLT, TXL -> ANIM, BOLT, TEXL on his viewer, byte for byte as
	# the Python decoding gives them (the tiles: the same 8192 palette indices); a whole SIR shot's lightning in
	# several parts: all its lines once the last part is in
	var t_fxl := now()
	ctl.put_packet("F".to_ascii_buffer())
	await until(func(): return count(fxl, t_fxl) >= 10, 3.0)
	await wait(0.3)
	var wants := []
	var big := ""
	var big_parts := 0
	for l in FileAccess.get_file_as_string(sim_out).split("\n"):
		if l.begins_with("F ") or l.begins_with("T "):
			wants.append(l.strip_edges())
		elif l.begins_with("B "):
			big_parts = int(l.split(" ")[1])
			big = "F " + l.split(" ")[2].strip_edges()
	var got := []
	for e in fxl:
		if e[0] < t_fxl:
			continue
		var lp: PackedByteArray = e[1]
		if lp.slice(0, 4).get_string_from_ascii() == "TEXL":
			var tpx := lp.slice(6).decompress(lp[5] * 4096, FileAccess.COMPRESSION_DEFLATE)
			var hc := HashingContext.new()
			hc.start(HashingContext.HASH_MD5)
			hc.update(tpx)
			got.append("T %d %d %s" % [lp[4], lp[5], hc.finish().hex_encode()])
		else:
			got.append("F " + lp.hex_encode())
	var missing := 0
	for w in wants:
		if not got.has(w):
			missing += 1
	# (8 and one a part of the big one, or 1 or 2 more when the jitter put an end before what it ends: then an end
	# made by the guest's side after it)
	check(wants.size() == 8 and big_parts >= 2 and got.size() >= 8 + big_parts and got.size() <= 10 + big_parts and missing == 0,
		"ANM / BLT / TXL reach the guest's viewer as ANIM / BOLT / TEXL", "%d expected and %d parts, %d came, %d missing" % [
		wants.size(), big_parts, got.size(), missing])
	check(big != "" and got.has(big), "BLT in parts: the whole lightning on the guest's viewer", "%d parts, %d bytes" % [big_parts, big.length() / 2])
	var tex := wants.filter(func(w): return w.begins_with("T "))
	check(tex.size() == 2 and got.filter(func(w): return w.begins_with("T ")) == tex, "TXL: the tiles whole, then XOR the last sent, in order")
	var t_end := now()                                       # a lightning and effects whose ends were lost: ended here
	ctl.put_packet("G".to_ascii_buffer())
	await wait(1.2)
	var ends := {}
	for e in fxl:
		var lp: PackedByteArray = e[1]
		if e[0] >= t_end and lp.size() == 6 and lp.decode_u16(4) == 0:
			ends[lp.slice(0, 4).get_string_from_ascii()] = e[0] - t_end
	check(ends.has("BOLT") and ends.has("ANIM") and ends["BOLT"] < 0.6 and ends["ANIM"] < 1.0,
		"a lost end of the lightning / the effects: ended by the guest's side", str(ends))

	# --- the guest's input, to the bridge (peer_ok)
	var t_in := now()
	for k in 20:
		send_input(75, k)                                   # K: reliable
		send_input(77, k)                                   # M: unreliable
		await wait(0.02)
	await wait(0.5)
	check(got_input(75, t_in) == 20 and got_input(77, t_in) == 20, "guest input reaches the bridge",
		"K %d / 20, M %d / 20" % [got_input(75, t_in), got_input(77, t_in)])
	var early := 0
	for e in inputs:
		var pk: PackedByteArray = e[1]
		var release := (pk[0] == 75 and pk[3] == 0) or (pk[0] == 66 and pk[2] == 0) or (pk[0] == 80 and pk.slice(1).count(0) == pk.size() - 1)
		if not e[2] and not release:                    # the host lets go of a leaving guest's keys: allowed
			early += 1
	check(early == 0, "no input at the bridge before peer_ok", "%d" % early)
	# the guest's keys as his window sends them (the bridge's own: forward, back, the steps, the jets, 1-4, F8, Enter)
	# and his map marker ('W' + world x, y): each one at the bridge, byte for byte
	var sent: Array[PackedByteArray] = []
	for sc in [0x11, 0x1F, 0x1E, 0x20, 0x39, 0x02, 0x05, 0x42, 0x1C]:
		for down in [1, 0]:
			sent.append(PackedByteArray([0x4B, sc, 0, down]))
	var mark := PackedByteArray([0x57, 0, 0, 0, 0, 0, 0, 0, 0])
	mark.encode_float(1, 123.5)
	mark.encode_float(5, 321.25)
	sent.append(mark)
	var t_keys := now()
	for pk in sent:
		play.put_packet(pk)
		await wait(0.01)
	await wait(0.5)
	var there := 0
	var at := 0
	for e in inputs:                                        # (in the order sent: a key let go before it went down stays held)
		if e[0] >= t_keys and at < sent.size() and e[1] == sent[at]:
			at += 1
			there += 1
	check(there == sent.size(), "the guest's keys and his map marker reach the bridge as sent, in order", "%d / %d" % [there, sent.size()])
	# how late his input comes (40 ms one way and 20 ms of jitter here): 3 s of keys and mouse moves at 60 a second,
	# each one's delay at the bridge, the first second against the last (a queue would grow)
	var lat := []
	var t_lat := now()
	var sent_at := {}
	for k in 180:
		var kp := PackedByteArray([0x4B, 0, 0, k & 1])
		kp.encode_u16(1, 0x100 + k)                        # (a scan code no test uses: its number is its index)
		sent_at[0x100 + k] = now()
		play.put_packet(kp)
		play.put_packet(PackedByteArray([0x4D, 1, 0, 0, 0]))
		await wait(1.0 / 60.0)
	await wait(0.5)
	for e in inputs:
		var ip: PackedByteArray = e[1]
		if e[0] >= t_lat and ip.size() >= 4 and ip[0] == 0x4B and sent_at.has(ip.decode_u16(1)):
			lat.append([sent_at[ip.decode_u16(1)], e[0] - sent_at[ip.decode_u16(1)]])
	# judged on the 95th percentile and on medians: one stall of the machine (a shared CI runner) is not a queue; a
	# big stall still fails (worst), and the slowest five are printed
	var delays := []
	var firsts := []
	var lasts := []
	for l in lat:
		delays.append(l[1])
		if l[0] - t_lat < 1.0:
			firsts.append(l[1])
		elif l[0] - t_lat > 2.0:
			lasts.append(l[1])
	var p95 := pct(delays, 0.95)
	var worst := pct(delays, 1.0)
	var m_first := pct(firsts, 0.5)
	var m_last := pct(lasts, 0.5)
	var slow := lat.duplicate()
	slow.sort_custom(func(a, b): return a[1] > b[1])
	var top := PackedStringArray()
	for l in slow.slice(0, 5):
		top.append("%d ms at %.2f s" % [l[1] * 1000, l[0] - t_lat])
	check(lat.size() == 180 and p95 < 0.04 + 0.02 + 0.05 and worst < 0.25 and m_last < m_first + 0.03,
		"the guest's input at the bridge within the network's delay and a frame or two, no queue growing",
		"%d / 180, 95th percentile %d ms, worst %d ms, median first second %d ms, last second %d ms; slowest: %s"
			% [lat.size(), p95 * 1000, worst * 1000, m_first * 1000, m_last * 1000, ", ".join(top)])

	# --- the guest's own 'R': its decor table lost (a new decoder), it must ask again
	var r_before := count(resyncs, 0.0)
	guest.view = CoopView.new()
	var t_r := now()
	await until(func(): return count(views, t_r + 0.1) > 0 and guest.view.decor_ok, 4.0)
	check(count(resyncs, t_r) > 0 and guest.view.decor_ok and count(views, t_r + 0.1) > 0, "guest without the decor asks 'R' and gets it",
		"%d R, %.2f s" % [count(resyncs, 0.0) - r_before, now() - t_r])

	# --- 20% loss
	net.loss = 0.2
	var lost0 := net.lost
	var t_loss := now()
	for k in 60:
		send_input(75, k)
		send_input(77, k)
		await wait(0.1)
	var t_loss_end := now()
	net.loss = 0.0
	await wait(1.0)
	var lrate := count(views, t_loss + 0.5, t_loss_end) / (t_loss_end - t_loss - 0.5)
	check(lrate > 8.0, "views with 20% loss", "%.1f a second, %d unreliable packets lost" % [lrate, net.lost - lost0])
	check(got_input(75, t_loss) == 60, "keys (reliable) all arrive with 20% loss", "%d / 60" % got_input(75, t_loss))
	var m := got_input(77, t_loss)
	check(m >= 35 and m < 60, "mouse (unreliable) about 80% with 20% loss", "%d / 60" % m)
	check(host.peer_ok and guest.peer == hs.steam_id, "still connected after the loss")
	var t_after := now()
	await wait(1.0)
	check(count(views, t_after) >= 15, "views back to full rate", "%d in 1 s" % count(views, t_after))

	# --- a slow upload on the host's side (128 kbit/s, under the simulator's ~25 KB/s), the queue in his modem (Steam
	# shows none: only the round trip of the host's pings does, 'PNH' / 'PNR', scripts/coop_rate.gd): the bridge is told
	# fewer views a second ('VHZ'), the queue stays short and his views keep coming; the link back: the rate goes up
	var t_cap := now()
	var told0 := rates.size()
	hs.up_kbps = 128.0
	hs.up_report = false
	var qs := []
	for k in 24:
		await wait(0.5)
		qs.append(hs.up_queued())
	var cut := 99
	for e in rates.slice(told0):
		cut = mini(cut, int(e[1]))
	var q_end: int = pct(qs.slice(16), 1.0)
	var late := count(views, t_cap + 8.0)
	check(cut < 20 and q_end < 24000 and late >= 10,
		"a slow upload (128 kbit/s, a queue Steam does not show): fewer views a second, the queue kept short, views keep coming",
		"rate down to %d, queue at most %d bytes in the last 4 s (without the rate: it grows ~9 KB a second), %d views in the last 4 s"
			% [cut, q_end, late])
	hs.up_kbps = 0.0
	var t_free := now()
	await wait(6.0)
	var back := 0
	for e in rates:
		if e[0] >= t_free:
			back = maxi(back, int(e[1]))
	check(back > cut, "the link back to normal: the rate goes up again", "%d -> %d" % [cut, back])

	# --- the guest leaves (window closed) and comes back; the host is in a mission (his bridge's 'HST': state 9)
	# (as host_state.py sends it: no video playing, frame 0xFFFF at 16; a frame 0 there is a video held on its first
	# frame, and the host's lobby controls hide over it since 7a03de1)
	var hst := func(st: int) -> void:
		var h := "HST".to_ascii_buffer()
		h.append_array(PackedByteArray([1, st, 30, 0]))
		h.resize(18)
		h.encode_u16(16, 0xFFFF)
		fx_out.put_packet(h)
	hst.call(9)
	await until(func(): return host.host_game == 9, 1.0)
	var t_gone := now()
	gs.leaveLobby(host.lobby_id)
	await until(func(): return host.peer == 0, 2.0)
	check(host.peer == 0 and not host.peer_ok and host.label.text.contains("CONNECTABLE"), "guest gone: host connectable again")
	await until(func(): return count(lefts, t_gone) > 0, 1.0)
	check(count(lefts, t_gone) == 1, "guest gone: his teammate back to the game's AI ('X' to the bridge)", "%d" % count(lefts, t_gone))
	check(host.toast != null and host.toast.visible and host.toast.text.contains("Guest player left"), "guest gone: the host is told (a notice)",
		host.toast.text if host.toast else "no notice")
	await wait(0.2)
	check(not host.friends_panel.visible and host.friends_open.visible, "... in a mission: the invite list folded to its button",
		"list %s, button %s" % [host.friends_panel.visible, host.friends_open.visible])
	hst.call(1)                                              # (back in the game's menus: the list itself again)
	await until(func(): return host.friends_panel.visible, 1.0)
	check(host.friends_panel.visible and not host.friends_open.visible, "... in the game's menus: the list again")
	# a packet of his still on its way as he left (an answer to the host's ping): Steam asks the host for a session with
	# him, refused then (he is gone), and does not ask again; his HELLO when he comes back must not wait behind it
	gs.sendP2PPacket(hs.steam_id, "PNR\u0001\u0002\u0003\u0004\u0005\u0006\u0007\u0008".to_ascii_buffer(), 0, CH_INPUT)
	await wait(0.3)
	var t_back := now()
	hs.invite(gs.steam_id, host.lobby_id)
	await until(func(): return host.peer_ok and count(views, t_back + 0.3) > 0, 5.0)
	check(host.peer_ok and count(views, t_back + 0.3) > 0, "guest comes back: peer_ok and views again", "%.2f s" % (now() - t_back))
	# "Join game" in his Steam friends list on the host: Steam sends the host's rich presence "connect" string
	# (join_game_requested), not a lobby request
	# (and he loads a map just before he leaves, 'LDS': that load is the last link's, not the next one's)
	var lds_was := host.guest_load_t
	guest.load_told()
	await until(func(): return host.guest_load_t != lds_was, 1.0)
	var lds_old := host.guest_load_t
	gs.leaveLobby(host.lobby_id)
	await until(func(): return host.peer == 0, 2.0)
	var t_jg := now()
	hs.join_game(gs.steam_id)
	await until(func(): return host.peer_ok and count(views, t_jg + 0.3) > 0, 5.0)
	check(host.peer_ok and guest.lobby_id == host.lobby_id and count(views, t_jg + 0.3) > 0,
		"Join game from the friends list (rich presence +connect_lobby): joined, views again", "%.2f s" % (now() - t_jg))
	check(lds_old != lds_was and host.guest_load_t != lds_old,
		"... the map load he said on his last link is forgotten (no 12 s load grace carried over)",
		"LDS %.2f, now %.2f" % [lds_old, host.guest_load_t])
	check(CoopNet.lobby_in(PackedStringArray(["+connect_lobby", "109775240000000123"])) == 109775240000000123
		and CoopNet.lobby_in(PackedStringArray(["--connect-lobby", "5"])) == 5 and CoopNet.lobby_in(PackedStringArray(["+connect"])) == 0,
		"the lobby read from a +connect_lobby string")

	# --- the guest goes silent without leaving the lobby (his window frozen, his network cut): after guest_drop_s
	# the host lets him go (his keys, the jets and both Shifts released, 'X') and says so; his HELLO takes him back
	host.guest_drop_s = 1.5
	# (his last LDS, "I load a map", from the rejoin above: 1 s of it behind, or the host rightly adds LOAD_GRACE_S)
	var t_lds := now()
	await until(func(): return host.clock - host.guest_load_t > 1.2, 3.0)
	var lds_wait := now() - t_lds
	var t_frz := now()
	guest.set_process(false)
	await until(func(): return host.guest_gone, 6.0)
	await wait(0.2)
	var rel := {}
	for e in inputs:
		var ip: PackedByteArray = e[1]
		if e[0] >= t_frz and ip.size() >= 4 and ip[0] == 0x4B and ip[3] == 0:
			rel[ip[1]] = true
	check(host.guest_gone and not host.peer_ok and count(lefts, t_frz) == 1, "a silent guest is let go ('X' to the bridge)",
		"%.1f s (waited %.2f s for an LDS to age)" % [now() - t_frz, lds_wait])
	check(rel.has(0x11) and rel.has(0x39) and rel.has(0x2A) and rel.has(0x36), "... his keys, the jets (Space) and both Shifts released",
		str(rel.keys()))
	check(host.label.text.contains("NOT ANSWERING") and host.toast.visible and host.toast.text.contains("not answering"),
		"... and the host is told", host.label.text.replace("\n", " ") + " | " + host.toast.text)
	var t_thaw := now()
	guest.set_process(true)
	await until(func(): return host.peer_ok, 6.0)
	await wait(0.3)
	check(host.peer_ok and not host.guest_gone and count(resyncs, t_thaw) > 0 and host.toast.text.contains("is back"),
		"the silent guest answers again: taken back ('R', a notice)", "%.1f s" % (now() - t_thaw))
	host.guest_drop_s = 5.0

	# --- the same with his jets on (Space and W held as his window went silent): his jets let go sooner (Space up for
	# the bridge: his suit no longer climbs on them), not him (he is let go at guest_drop_s as before); heard again
	# before that, or taken back after it, his window sends again what he still holds ('HLD')
	host.guest_drop_s = 3.0
	var downs := func(from: float) -> Dictionary:           # the keys pressed at the bridge since from
		var d := {}
		for e in inputs:
			var ip: PackedByteArray = e[1]
			if e[0] >= from and ip.size() >= 4 and ip[0] == 0x4B and ip[3] == 1:
				d[ip.decode_u16(1)] = true
		return d
	await wait(0.6)
	play.put_packet(PackedByteArray([0x4B, 0x11, 0, 1]))
	play.put_packet(PackedByteArray([0x4B, 0x39, 0, 1]))
	await until(func(): return host.jets_held, 2.0)
	await wait(0.5)
	var t_jet := now()
	guest.set_process(false)
	await until(func(): return host.jets_cut, 3.0)
	var jet_s := now() - t_jet
	await wait(0.1)
	var space_up := 0
	for e in inputs:
		var ip: PackedByteArray = e[1]
		if e[0] >= t_jet and ip.size() >= 4 and ip[0] == 0x4B and ip.decode_u16(1) == 0x39 and ip[3] == 0:
			space_up += 1
	check(host.jets_cut and not host.guest_gone and space_up >= 1 and jet_s < host.guest_drop_s - 1.0,
		"a silent guest with his jets on: his jets let go sooner (Space up for the bridge), not him",
		"%.1f s (he is let go at %.1f s)" % [jet_s, host.guest_drop_s])
	var t_j2 := now()
	guest.set_process(true)
	await until(func(): return not host.jets_cut, 3.0)
	await wait(0.8)
	var again: Dictionary = downs.call(t_j2)
	check(not host.guest_gone and host.peer_ok and again.has(0x11) and again.has(0x39),
		"... heard again before the let-go: what he still holds is sent again ('HLD': W, Space)", str(again.keys()))
	await wait(0.5)
	var t_j3 := now()
	guest.set_process(false)
	await until(func(): return host.guest_gone, 6.0)
	var gone_s := now() - t_j3
	var t_jb := now()
	guest.set_process(true)
	await until(func(): return host.peer_ok, 6.0)
	await wait(0.8)
	var again2: Dictionary = downs.call(t_jb)
	check(gone_s > host.guest_drop_s - 0.3 and host.peer_ok and again2.has(0x11) and again2.has(0x39),
		"... silent past guest_drop_s: let go as before, then taken back: what he still holds is sent again",
		"let go after %.1f s; %s" % [gone_s, str(again2.keys())])
	play.put_packet(PackedByteArray([0x4B, 0x11, 0, 0]))
	play.put_packet(PackedByteArray([0x4B, 0x39, 0, 0]))
	host.guest_drop_s = 5.0
	await wait(0.3)

	# --- the lobby's controls (the column lock, his column, the chat) over the game's own screens after a mission
	# (its death menu: 'HST' 11): hidden, and back on Mission Outfitting (7)
	var glb := "GLB".to_ascii_buffer()
	glb.append_array(JSON.stringify({"mission": false, "col": 2, "ready": false, "chat": [[1, "guest", "hi"]]}).to_utf8_buffer())
	own_huds[glb.hex_encode()] = true
	fx_out.put_packet(glb)
	await until(func(): return host.lobby_heard, 1.0)
	var shown := func() -> bool: return host.lock_btn.visible and host.chat_edit.visible and host.lobby_label.visible
	var lobby_on: bool = shown.call()
	hst.call(11)
	await until(func(): return host.host_game == 11, 1.0)
	await wait(0.1)
	var lobby_off: bool = not host.lock_btn.visible and not host.chat_edit.visible and not host.lobby_label.visible
	var owns_off: bool = not host.owns_point(host.lock_btn.position + Vector2(5, 5)) and not host.owns_point(host.chat_edit.position + Vector2(5, 5))
	hst.call(4)
	await until(func(): return host.host_game == 4, 1.0)
	await wait(0.1)
	var still_off: bool = not host.lock_btn.visible and not host.chat_edit.visible
	hst.call(7)
	await until(func(): return host.host_game == 7, 1.0)
	await wait(0.1)
	check(lobby_on and lobby_off and owns_off and still_off and shown.call(),
		"the lobby's controls: hidden over the game's screens after a mission (death menu), back on Mission Outfitting",
		"between missions %s, after the mission %s (clicks the game's %s), its loading %s, outfitting %s" % [
			lobby_on, lobby_off, owns_off, still_off, shown.call()])

	# --- the game's TN+ coop build older than this Uplink expects (the bridge's 'TNB', live/coop_build.py): a line under
	# the host's status, what sits under it moved down; passed on to the guest, his window's notice (host_state.gd, on
	# its own port here); as expected again: both gone, the column lock back in its place
	var gstate = load("res://scripts/host_state.gd").new()
	gstate.port = HST
	guest_vp.add_child(gstate)
	var tnb := func(ok: bool) -> void:
		var j := {"v": 1, "want": 6, "ok": ok, "missing": [] if ok else ["target"],
			"host": "" if ok else "Older TN+ coop build: the guest's missiles fly flat at his lock. Fix: put this Uplink's TN+ coop in components\\tnplus_coop and host again.",
			"guest": "" if ok else "The host's TN+ coop build is older than his Uplink: your missiles fly flat at your lock. Ask him to update it."}
		var p := "TNB".to_ascii_buffer()
		p.append_array(JSON.stringify(j).to_utf8_buffer())
		fx_out.put_packet(p)
	var lock_y: float = host.lock_btn.position.y
	tnb.call(false)
	await until(func(): return host.tnp_note != "" and gstate.note != "", 2.0)
	await wait(0.2)
	var nl: Label = host.tnp_label
	var nl_end: float = nl.position.y + nl.get_combined_minimum_size().y if nl else 0.0
	check(nl != null and nl.visible and nl.text.contains("Older TN+ coop build") and host.lock_btn.visible and host.lock_btn.position.y >= nl_end
		and nl.position.y >= host.label.position.y + host.label.get_combined_minimum_size().y - 0.5,
		"an older TN+ coop build: a line under the host's status, the column lock moved under it",
		"line %.0f-%.0f, lock at %.0f (was %.0f): %s" % [nl.position.y if nl else 0.0, nl_end, host.lock_btn.position.y, lock_y,
			nl.text.strip_edges() if nl else "no line"])
	# (its lines at most as wide as left of the invite list leaves, 360 px or more: this headless window is narrow)
	var fr: Rect2 = host.friends_panel.get_global_rect()
	var room: float = clampf(host.get_viewport().get_visible_rect().size.x - 400.0, 360.0, 980.0)
	var widest := 0.0
	for l in (nl.text if nl else "").split("\n"):
		widest = maxf(widest, nl.get_theme_font("font").get_string_size(l.strip_edges(), HORIZONTAL_ALIGNMENT_LEFT, -1, nl.get_theme_font_size("font_size")).x)
	check(nl != null and nl.text.count("\n") >= 1 and widest <= room and (fr.position.x < 12.0 + room or nl.get_global_rect().end.x <= fr.position.x),
		"... in lines that keep left of the invite list", "%d lines, widest %.0f of %.0f px, list from %.0f" % [
			nl.text.count("\n") + 1 if nl else 0, widest, room, fr.position.x])
	check(gstate.note.contains("older than his Uplink") and gstate.note_label != null and gstate.note_label.visible,
		"... passed on to the guest: his window's notice", gstate.note)
	tnb.call(true)
	await until(func(): return host.tnp_note == "" and gstate.note == "", 2.0)
	await wait(0.1)
	check(nl != null and not nl.visible and host.lock_btn.position.y == lock_y and gstate.note_label != null and not gstate.note_label.visible,
		"as expected again: the line and the notice gone, the column lock back in its place", "lock at %.0f" % host.lock_btn.position.y)
	gstate.queue_free()

	# --- a link that never comes up (the lobby works, no packet gets through: a firewall): both told, then Retry
	gs.leaveLobby(host.lobby_id)
	await until(func(): return host.peer == 0, 2.0)
	net.blocked = true
	net.fail_after = 2.0
	host.link_fail_s = 3.0
	guest.link_fail_s = 3.0
	var t_blk := now()
	hs.invite(gs.steam_id, host.lobby_id)
	await until(func(): return host.link_err != "" and guest.link_err != "", 8.0)
	await wait(0.3)
	check(not host.peer_ok and host.label.text.contains("CONNECTION FAILED") and host.link_box != null and host.link_box.visible,
		"no link: the host says connection failed, with Retry", "%.1f s, %s" % [now() - t_blk, host.label.text.replace("\n", " ")])
	check(guest.wait_panel.visible and guest.wait_text.text.contains("Could not connect") and guest.link_box != null and guest.link_box.visible,
		"no link: the guest says it too, with Retry and Leave", guest.wait_text.text.replace("\n", " "))
	net.blocked = false
	var t_retry := now()
	for b in [host.link_box.get_child(0), guest.link_box.get_child(0)]:
		(b as Button).pressed.emit()
	await until(func(): return host.peer_ok and count(views, t_retry + 0.3) > 0, 8.0)
	check(host.peer_ok and host.link_err == "" and guest.link_err == "" and not guest.link_box.visible and count(views, t_retry + 0.3) > 0,
		"Retry once the link is free: connected, views again", "%.1f s" % (now() - t_retry))
	host.link_fail_s = 15.0
	guest.link_fail_s = 15.0

	# --- Steam's refusals in words: a place taken, a game closed, a lobby not created (and Retry)
	guest._link_leave()                                      # (his own Leave: out of the lobby, back to the list)
	await until(func(): return host.peer == 0, 2.0)
	var other := FakeSteam.new(net, "Other friend")
	other.steamInitEx()
	other.joinLobby(host.lobby_id)
	await until(func(): return host.peer == other.steam_id, 2.0)
	guest.join_msg = ""
	gs.joinLobby(host.lobby_id)
	await until(func(): return guest.join_msg != "", 2.0)
	await wait(0.1)
	check(guest.join_msg.contains("place is taken") and guest.wait_text.text.contains("place is taken") and not guest.label.text.contains("(4)"),
		"a full game: the guest reads the place is taken", guest.wait_text.text.replace("\n", " "))
	other.leaveLobby(host.lobby_id)
	await until(func(): return host.peer == 0, 2.0)
	guest.join_msg = ""
	gs.joinLobby(12345)
	await until(func(): return guest.join_msg != "", 2.0)
	await wait(0.1)
	check(guest.join_msg.contains("game is closed"), "a closed game: the guest reads it is closed", guest.join_msg)
	var rs := RefusingSteam.new(net, "Host three")
	var host3 := CoopNet.new()
	host3.role = "host"
	host3.fake_steam = rs
	_test_ports(host3)
	host3.view_in = VIEW_IN3
	var vp3 := Viewer.new()
	root.add_child(vp3)
	vp3.add_child(host3)
	await until(func(): return host3.link_err != "", 2.0)
	await wait(0.1)
	check(host3.lobby_id == 0 and host3.label.text.contains("did not answer") and not host3.label.text.contains("result 16")
		and host3.link_box != null and host3.link_box.visible, "a lobby Steam does not make: said in words, with Retry",
		host3.label.text.replace("\n", " "))
	(host3.link_box.get_child(0) as Button).pressed.emit()
	await until(func(): return host3.lobby_id != 0, 2.0)
	check(host3.lobby_id != 0 and host3.link_err == "" and not host3.link_box.visible, "... Retry: the lobby is made", "%d" % host3.lobby_id)
	rs.leaveLobby(host3.lobby_id)
	vp3.queue_free()
	hs.invite(gs.steam_id, host.lobby_id)                    # (back with the host for what follows)
	await until(func(): return host.peer_ok, 5.0)

	# --- the host leaves
	hs.leaveLobby(host.lobby_id)
	await until(func(): return guest.peer == 0, 2.0)
	await wait(0.5)
	check(guest.peer == 0 and guest.lobby_id == 0 and guest.wait_panel.visible, "host gone: the guest waits for an invite again",
		"peer %d, lobby %d, %s" % [guest.peer, guest.lobby_id, guest.label.text.replace("\n", " ")])

	# --- every view the guest rebuilt is one the bridge's lossless decoder made; every HUD packet is the bridge's
	ctl.put_packet("Q".to_ascii_buffer())
	await wait(0.5)
	var ref_views := {}
	var ref_huds := {}
	var f := FileAccess.open(sim_out, FileAccess.READ)
	while f and not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("V "):
			ref_views[line.substr(2)] = true
		elif line.begins_with("H "):
			ref_huds[line.substr(2)] = true
	var wrong := 0
	for v in views:
		if not ref_views.has(v[1]):
			wrong += 1
	check(views.size() > 0 and wrong == 0, "every rebuilt view is the host's (byte for byte)", "%d views, %d wrong" % [views.size(), wrong])
	wrong = 0
	for h in huds:
		if not ref_huds.has(h[1]) and not own_huds.has(h[1]):
			wrong += 1
	check(huds.size() > 0 and wrong == 0, "every GHD packet as the bridge sent it", "%d, %d wrong" % [huds.size(), wrong])
	var snds := 0
	for h in huds:
		if str(h[1]).begins_with("534e44"):
			snds += 1
	check(snds > 0, "the game's sounds ('SND') reach the guest's coop_hud.gd", "%d" % snds)
	_end()


# a coop_net on the test's ports and files, never the app's
func _test_ports(cn: CoopNet) -> void:
	cn.view_in = VIEW_IN
	cn.input_out = BRIDGE_IN
	cn.live_in = LIVE
	cn.hud_out_port = HUD
	cn.hst_out_port = HST
	cn.recent_file = own.path_join("coop_recent.json")
	cn.log_dir = own.path_join("coop_logs")


func _end() -> void:
	if sim_pid > 0 and OS.is_process_running(sim_pid):
		OS.kill(sim_pid)
	var bad := 0
	for r in results:
		if not r[0]:
			bad += 1
	print("%d / %d passed" % [results.size() - bad, results.size()])
	print("FAILED" if bad or results.is_empty() else "OK")
	for n in [host_vp, guest_vp]:
		if n:
			n.queue_free()
	quit(1 if bad or results.is_empty() else 0)

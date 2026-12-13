# Test, without the game, of what the co-op guest's window says of the host's mission (13/12/2026 session):
# host_state.gd names it in the host's language once the lobby's state said it (a French host's "OPERATION DELCO" for
# MISS22, never the guest's own "Operation Sparkplug"), and from the guest's own files before or for another mission;
# coop_net.gd's status line rate in B/s under 1 KB/s and with a decimal under 10 KB/s ("0 KB/s out" it read);
# coop_lobby.gd says a one-man mission only when the host's bridge says so ("squad" 1).
#   godot --headless --path . --script res://live/test_coop_names.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const HostState := preload("res://scripts/host_state.gd")
const CoopNet := preload("res://scripts/coop_net.gd")
const Lobby := preload("res://scripts/coop_lobby.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var hs = HostState.new()                         # (not in the tree: no port, no layer)
	hs.names_read = true
	var en := PackedStringArray()
	en.resize(39)
	en[21] = "OPERATION SPARKPLUG"
	en[38] = "OPERATION COLD WAR"
	hs.names = en
	_check(hs.mission_title(22) == "Mission 29 (Operation Sparkplug)", "no host name yet: the guest's own (%s)" % hs.mission_title(22))
	hs.host_name("MISS22.RES", "OPERATION DELCO")
	_check(hs.mission_title(22) == "Mission 29 (Operation Delco)", "the host's name (%s)" % hs.mission_title(22))
	_check(hs.mission_title(39) == "Mission 26 (Operation Cold War)", "another mission: the guest's own (%s)" % hs.mission_title(39))
	hs.host_name("missaim.res", "")
	hs.host_name("MISS39.RES", "")
	_check(hs.mission_title(22) == "Mission 29 (Operation Delco)", "a generated mission / no name said: kept")
	hs.host_name("MISS39.RES", "OPERATION GUERRE FROIDE")
	_check(hs.mission_title(39) == "Mission 26 (Operation Guerre Froide)", "the host's next mission (%s)" % hs.mission_title(39))
	_check(hs.mission_title(22) == "Mission 29 (Operation Sparkplug)", "the one before: the guest's own again")
	_check(hs.mission_title(0) == "", "no mission: nothing")
	hs.free()

	_check(CoopNet.rate_text(0, 1.0) == "0 B/s", "nothing sent: 0 B/s")
	_check(CoopNet.rate_text(350, 1.0) == "350 B/s", "350 bytes: B/s (%s)" % CoopNet.rate_text(350, 1.0))
	_check(CoopNet.rate_text(1536, 1.0) == "1.5 KB/s", "1.5 KB: one decimal (%s)" % CoopNet.rate_text(1536, 1.0))
	_check(CoopNet.rate_text(30 * 1024, 1.0) == "30 KB/s", "30 KB: whole (%s)" % CoopNet.rate_text(30 * 1024, 1.0))
	_check(CoopNet.rate_text(1100, 1.1) == "1000 B/s", "over the time it took (%s)" % CoopNet.rate_text(1100, 1.1))

	_check(Lobby.one_man({"squad": 1}), "the host says a one-man mission")
	_check(not Lobby.one_man({"squad": 3}), "a 3-man squad: not one man")
	_check(not Lobby.one_man({"cols": [{"on": 1}, {"on": 0}, {"on": 0}, {"on": 0}]}),
		"an older host (no squad said), every teammate's flag off: not said one man")
	_check(not Lobby.one_man({"squad": 0}), "a generated mission (0, not known): not one man")

	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

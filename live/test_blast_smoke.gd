# Test of the smoke fade in fx_smoke.gd, without the game (20/12/2026): a cloud left out of a smoke packet ended in
# the game (every packet lists them all): its billows fade now.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_blast_smoke.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")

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
	var v = Viewer.new()
	# C. fx_smoke.sent: a cloud left out of a smoke packet ended in the game: its billows start fading at once
	var fx = load("res://scripts/fx_smoke.gd").new()
	fx.v = v
	v.clock_stop = 500000
	fx.cloud(70, Vector3(10, 1, 20), 180)
	fx.cloud(71, Vector3(30, 1, 20), 180)
	fx.cloud(999999, Vector3(50, 1, 20), 190)
	fx.sent({70: true, 71: true})
	_check(float(fx.clouds[70][5]) < 0.0 and float(fx.clouds[71][5]) < 0.0, "C1 both clouds in the packet: none fading")
	v.clock_stop = 500050
	fx.sent({70: true})
	_check(float(fx.clouds[70][5]) < 0.0, "C2 the cloud still sent: not fading")
	_check(absf(float(fx.clouds[71][5]) - 500.05) < 0.001 and int(fx.clouds[71][2]) == 0, "C2 the cloud left out: fading from now, no new billows")
	_check(float(fx.clouds[999999][5]) < 0.0, "C2 the lab's test cloud (never in a packet): left alone")
	v.clock_stop = 500100
	fx.sent({70: true})
	_check(absf(float(fx.clouds[71][5]) - 500.05) < 0.001, "C3 still left out: its fade start kept")
	fx.cloud(71, Vector3(30, 1, 20), 120)
	_check(float(fx.clouds[71][5]) < 0.0, "C4 sent again (one packet missed it): not fading any more")
	fx.sent({})
	_check(float(fx.clouds[70][5]) >= 0.0 and float(fx.clouds[71][5]) >= 0.0, "C5 the empty packet at the end: all fading")
	fx.free()
	print("BLAST SMOKE: %d checks, %d failed" % [checks, fails])
	v.free()
	quit(1 if fails else 0)

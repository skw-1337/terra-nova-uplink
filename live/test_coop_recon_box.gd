# Test of the small box over the map in the guest's window (scripts/coop_hud.gd box_rect) without the game: its place
# comes from the cockpit picture's panel corners ('RGN', reg_move) as the game's helmet files have it (resource 763,
# record 6): the usual cockpit 146, 226; RESHLMHN 147, 226; the recon (RESHLMHS) 147, 218, 8 rows higher (13/12/2026:
# his weapon was drawn 8 rows low there, over the box's frame); a cockpit not known: the usual place. No port, no file.
#   godot --headless --path . --script res://live/test_coop_recon_box.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

var fails := 0
var checks := 0


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_run()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# the HUD after a cockpit picture whose 'RGN' gave these COMM, map, WEAPON and compass corners
func _with(h: Node, corners: Array) -> Rect2i:
	for k in 4:
		h.reg_move[k] = Vector2(corners[k]) - h.REG_HOME[k]
	return h.box_rect()


func _run() -> void:
	var h: Node = load("res://scripts/coop_hud.gd").new()
	_check(h.box_rect() == Rect2i(146, 226, 26, 26), "no cockpit picture yet: the usual box")
	_check(_with(h, [Vector2i(17, 276), Vector2i(118, 264), Vector2i(217, 264), Vector2i(33, 6)]) == Rect2i(146, 226, 26, 26),
			"the usual cockpit (RESHLMHH): 146, 226")
	_check(_with(h, [Vector2i(28, 272), Vector2i(118, 260), Vector2i(210, 272), Vector2i(32, 5)]) == Rect2i(147, 226, 26, 26),
			"RESHLMHN: 147, 226")
	var r := _with(h, [Vector2i(30, 272), Vector2i(118, 256), Vector2i(209, 272), Vector2i(32, 6)])
	_check(r == Rect2i(147, 218, 26, 26), "the recon (RESHLMHS): 147, 218, 8 rows higher (%s)" % r)
	_check(_with(h, [Vector2i(3, 258), Vector2i(117, 284), Vector2i(234, 258), Vector2i(42, 116)]) == Rect2i(147, 30, 25, 25),
			"the pirate suit (RESHLMHP): 147, 30, 25 x 25, in its 3D window")
	_check(_with(h, [Vector2i(20, 270), Vector2i(118, 262), Vector2i(215, 266), Vector2i(33, 6)]) == Rect2i(146, 226, 26, 26),
			"a cockpit not known: the usual box")
	_check(h.box_rect(true) == Rect2i(146, 224, 26, 26), "... with follow_map: moved as its map panel (_spec_place)")
	_with(h, [Vector2i(30, 272), Vector2i(118, 256), Vector2i(209, 272), Vector2i(32, 6)])
	_check(h.box_rect(true) == Rect2i(147, 218, 26, 26), "follow_map: a known cockpit keeps its own box")
	# the same table as the host's bridge (coop_guest.py HELMET_BOX), read from its source
	var src := FileAccess.get_file_as_string("res://live/coop_guest.py")
	var same := true
	for e: Array in h.HELMET_BOX:
		var b: Rect2i = e[3]
		var line := "((%d, %d), (%d, %d), (%d, %d), (%d, %d, %d, %d))" % [e[0].x, e[0].y, e[1].x, e[1].y, e[2].x, e[2].y,
				b.position.x, b.position.y, b.end.x, b.end.y]
		same = same and src.contains(line)
	_check(same, "the same helmets and boxes as coop_guest.py's HELMET_BOX")
	h.free()

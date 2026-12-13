# Test of scripts/coop_spec.gd (the words of the co-op guest's line while he watches through the host's eyes) without
# the game: his window's 'GHD' entities and the host's 'GLB' lobby states (a real one captured from the game,
# live/test_coop_lobby_state.json, read as coop_lobby.gd reads it) in the order a session sends them. Checks: a mission
# where he never had a suit says "IN THIS MISSION" (the trainings, the campaign's first mission), one where his suits
# went down says "LEFT", the lobby's states in a mission change nothing, the next mission (out of a mission between them)
# starts afresh, a lobby state without "mission" changes nothing. No port, no file written.
#   godot --headless --path . --script res://live/test_coop_spec.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Spec := preload("res://scripts/coop_spec.gd")
const LEFT := "NO TEAMMATE LEFT - watching the host"
const NONE_HERE := "NO TEAMMATE IN THIS MISSION - watching the host"

var base := {}
var fails := 0
var checks := 0


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	base = JSON.parse_string(FileAccess.get_file_as_string("res://live/test_coop_lobby_state.json"))
	_run()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# the lobby state as the host's bridge sends it ('GLB' + JSON) and coop_lobby.gd parses it
func _lobby(s, in_mission: bool) -> void:
	var st: Dictionary = base.duplicate(true)
	st["mission"] = in_mission
	st["outfit"] = not in_mission
	var pk := ("GLB" + JSON.stringify(st)).to_utf8_buffer()
	s.lobby(JSON.parse_string(pk.slice(3).get_string_from_utf8()))


func _ghd(s, entities: Array) -> void:
	for e in entities:
		s.ghd(e)


func _run() -> void:
	# a training (MISS46 / 47) or the campaign's first mission (MISS37): no squadmate, he watches from the start
	var s = Spec.new()
	_lobby(s, false)
	_ghd(s, [0, 0, 0])
	_check(s.text() == NONE_HERE, "first mission with no suit for him -> IN THIS MISSION (%s)" % s.text())
	_lobby(s, true)
	_ghd(s, [0])
	_check(s.text() == NONE_HERE, "the lobby's state in the mission changes nothing")

	# the next one has squadmates: he drives suit 64, it goes down (0), then none is left
	_lobby(s, false)
	_ghd(s, [64, 64, 64])
	_check(s.text() == LEFT, "a suit of his in this mission -> LEFT once he watches")
	_ghd(s, [0, 0])
	_lobby(s, true)
	_ghd(s, [0, 0])
	_check(s.text() == LEFT, "his suits gone -> NO TEAMMATE LEFT (%s)" % s.text())
	_ghd(s, [65, 0])
	_check(s.text() == LEFT, "the next squadmate taken, then gone too -> LEFT")

	# back to a mission with no squadmate (a training after the campaign, a replay of the first mission)
	_lobby(s, false)
	_lobby(s, false)
	_ghd(s, [0, 0])
	_check(s.text() == NONE_HERE, "next mission, none for him -> IN THIS MISSION again (%s)" % s.text())

	# a lobby state without the flag (not a lobby this window knows): kept as it was
	_ghd(s, [26])
	s.lobby({"cols": []})
	_check(s.text() == LEFT, "a lobby state without \"mission\" changes nothing")

	# a window started in the middle of a mission, with no suit for him: never had one here
	var w = Spec.new()
	_ghd(w, [0])
	_check(w.text() == NONE_HERE, "a window started mid-mission with no suit -> IN THIS MISSION")

	# the line waits until the host's bridge has looked for a suit for him (13/12/2026, mission 10: "IN THIS MISSION"
	# for a moment before his suit came): said at once in a one-man mission, else after WAIT_S of watching
	var q = Spec.new()
	_lobby(q, false)
	_check(not q.shown(100.0) and not q.shown(100.0 + Spec.WAIT_S - 0.1), "mission start, state 2, no suit yet: nothing said yet")
	_ghd(q, [0, 71])
	_check(q.shown(102.0), "his suit came: the line can be said (LEFT once he watches)")
	var one = Spec.new()
	var st1: Dictionary = base.duplicate(true)
	st1["mission"] = false
	st1["squad"] = 1
	one.lobby(st1)
	_check(one.shown(5.0) and one.text() == NONE_HERE, "a one-man mission: IN THIS MISSION at once")
	var late = Spec.new()
	_check(not late.shown(10.0) and late.shown(10.0 + Spec.WAIT_S), "no suit for him after WAIT_S: IN THIS MISSION said")
	_lobby(late, true)
	_lobby(late, false)
	_check(not late.shown(50.0), "the next mission: waits again")

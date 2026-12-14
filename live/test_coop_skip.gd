# Test, without the game, of the co-op vote to skip a video in the windows (scripts/coop_skip.gd; the host's side is
# live/coop_skip.py, its own test live/test_coop_skip.py): the 'SKV' it sends is the bytes the bridge reads, its line's
# words for each state on both sides, a vote's number taken from 'SKP' (a new number: his press forgotten), a closed
# vote or a refused skip; and the scripts that make it (coop_net.gd, host_state.gd) still load.
#   godot --headless --path . --script res://live/test_coop_skip.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const CoopSkip := preload("res://scripts/coop_skip.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _skp(n: int, fl: int, name: String) -> PackedByteArray:
	var b := "SKP".to_ascii_buffer()
	b.append(1)
	b.resize(7)
	b.encode_u16(4, n)
	b[6] = fl
	var nb := name.to_ascii_buffer()
	nb.resize(8)
	b.append_array(nb)
	return b


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	for p in ["res://scripts/coop_skip.gd", "res://scripts/coop_net.gd", "res://scripts/host_state.gd"]:
		var s: GDScript = load(p)
		_check(s != null and s.can_instantiate(), "%s loads" % p)
	_check(CoopSkip.vote_packet(0x1234, true) == PackedByteArray([83, 75, 86, 0x34, 0x12, 1]), "SKV: the bridge's bytes (vote)")
	_check(CoopSkip.vote_packet(0, false) == PackedByteArray([83, 75, 86, 0, 0, 0]), "SKV: the heartbeat")
	var O := CoopSkip.OPEN
	var H := CoopSkip.HOST
	var G := CoopSkip.GUEST
	var S := CoopSkip.SENT
	var C := CoopSkip.CANT
	var w := func(fl: int, host: bool) -> String: return CoopSkip.words(fl, host, "Bob")
	_check(w.call(0, true) == "" and w.call(0, false) == "", "no vote: no line")
	_check(w.call(O, true) == "Press SPACE to skip the video   0/2", "host, nobody: %s" % w.call(O, true))
	_check(w.call(O, false) == "Press SPACE (pad: A) to skip the video   0/2", "guest, nobody: %s" % w.call(O, false))
	_check(w.call(O | H, true) == "Waiting for Bob to skip   1/2   (SPACE again: skip alone)", "host voted, host's line: %s" % w.call(O | H, true))
	_check(w.call(O | H, false) == "The host wants to skip: press SPACE (pad: A)   1/2", "host voted, guest's line: %s" % w.call(O | H, false))
	_check(w.call(O | G, true) == "Bob wants to skip: press SPACE   1/2", "guest voted, host's line: %s" % w.call(O | G, true))
	_check(w.call(O | G, false) == "Waiting for the host to skip   1/2", "guest voted, guest's line: %s" % w.call(O | G, false))
	_check(w.call(O | H | G | S, false) == "Skipping...   2/2", "both: %s" % w.call(O | H | G | S, false))
	_check(w.call(O | H | S, true) == "Skipping...", "the host alone (guest gone): %s" % w.call(O | H | S, true))
	_check(w.call(O | H | G | S | C, true) == "This video can't be skipped.", "refused: %s" % w.call(O | H | G | S | C, true))
	_check(CoopSkip.words(O | H, true, "").begins_with("Waiting for your friend to skip   1/2"), "no name yet: your friend")
	var A := CoopSkip.ALONE
	var F := CoopSkip.FREE
	_check(w.call(O | H | S | A, false) == "The host skipped." and w.call(O | H | S | A, true) == "You skipped the video.",
		"the host's override, both lines: %s / %s" % [w.call(O | H | S | A, true), w.call(O | H | S | A, false)])
	_check(w.call(O | F, true) == "Press SPACE to skip the video" and w.call(O | F, false) == "The host can skip the video now",
		"held long enough, both lines: %s / %s" % [w.call(O | F, true), w.call(O | F, false)])
	_check(w.call(O | F | H | G | S, true) == "Skipping...   2/2", "held long enough but already sent: Skipping")
	_check(CoopSkip.ALONE == 32 and CoopSkip.FREE == 64, "flags as coop_skip.py's (ALONE 32, FREE 64)")
	var k = CoopSkip.new()                            # (not in the tree: no port used, no layer)
	k.feed(_skp(7, O, "BRIEF30A"))
	_check(k.num == 7 and k.flags == O and k.name_ == "BRIEF30A", "SKP read: number, flags, video")
	k.voted = 7
	k.feed(_skp(7, O | G, "BRIEF30A"))
	_check(k.voted == 7, "the same vote: his press kept")
	k.feed(_skp(8, O, "SOPHTA"))
	_check(k.num == 8 and k.voted != k.num, "a new vote: his press is not for it")
	k.feed(_skp(8, 0, "SOPHTA"))
	_check(k.num == 0 and k.flags == 0, "closed: no vote")
	k.feed(_skp(9, O | C, "SCEN18A"))
	_check(k.cant_of == 9, "a refused skip noted (said a few seconds)")
	k.feed("SKX".to_ascii_buffer())
	_check(k.num == 9, "not a SKP: nothing")
	k.free()
	# the guest's window: the host's line gone stale forgets his press (a bridge started again numbers from elsewhere,
	# but never counted for him anyway); coop_net.gd's chat with the keys: no vote. Port 9 (discard), never the app's,
	# and the host never heard: no heartbeat sent
	var fake_v := Node.new()
	root.add_child(fake_v)
	var k2 = CoopSkip.new()
	k2.v = fake_v
	k2.play_port = 9
	k2.host_heard = func() -> bool: return false
	fake_v.add_child(k2)
	k2.feed(_skp(5, O, "BRIEF30A"))
	k2.voted = 5
	k2._process(CoopSkip.STALE + 0.1)
	_check(k2.num == 0 and k2.voted == 0, "the line stale: the vote and his press forgotten")
	k2.feed(_skp(5, O, "BRIEF30A"))
	_check(k2.num == 5 and k2.voted != k2.num, "the same number again: not voted")
	_check(not k2._typing(), "nothing has the keys: he can vote")
	var chat := GDScript.new()
	chat.source_code = "extends Node\nfunc wants_keys() -> bool:\n\treturn true\n"
	chat.reload()
	var c := Node.new()
	c.set_script(chat)
	fake_v.add_child(c)
	_check(k2._typing(), "coop_net.gd's chat has the keys: no vote")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_SPACE
	ev.pressed = true
	k2._input(ev)
	_check(k2.voted == 0, "SPACE typed into the chat: no vote")
	c.free()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	k2._input(click)
	_check(k2.voted == 0, "a click is no vote (it only focuses the window or the chat)")
	k2.feed(_skp(6, O | H | S | A, "BRIEF30A"))
	k2._input(ev)
	_check(k2.voted == 0, "the host skipped alone: no vote of his any more")
	k2.feed(_skp(5, O, "BRIEF30A"))
	k2._input(ev)                                    # (its socket is not set up outside a ready tree: Godot says
	_check(k2.voted == 5, "SPACE: his vote")      # ERR_UNCONFIGURED, nothing is sent)
	fake_v.free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

# Test of the host's ask for the guest's large Steam avatar (coop_net.gd _ask_big_avatar, _on_avatar_image,
# _big_avatar_tick, _on_avatar) and the face kept by the host's window (viewer.gd set_guest_face, clear_guest_face),
# without Steam: a stand-in that, like Steam, has no large picture at the first ask (nothing comes), fetches it and
# says so ('avatar_image_loaded'), then gives it on the next ask. Checks: asked again when Steam says it has it, the
# 184 x 184 one reaches the window over the 64 x 64 one, no more asks once it came; without the signal (an older
# GodotSteam) asked again every BIG_AVATAR_GAP s, at most BIG_AVATAR_TRIES times; another guest's 'avatar_image_loaded'
# ignored; the next guest's face taken even when smaller; TN_COOP_AVATAR_RETRY off: asked once, as before.
# Review of 13/12/2026: both ways (the guest asks for the host's large one, again when Steam has it or every gap, and
# keeps it over a medium one that comes later); another guest's picture clears the last guest's face first, on any
# path (not only the host's lobby-leave one).
# No port, no window, no file written (the UDP "peer_addr" errors printed: nothing is sent, no port is set).
#   godot --headless --path . --script res://live/test_coop_avatar.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

var fails := 0
var checks := 0


class Steamy:
	extends RefCounted
	signal avatar_loaded(id: int, size: int, data: PackedByteArray)
	signal avatar_image_loaded(id: int, index: int, w: int, h: int)
	var asks := []                   # [size, id]
	var have_big := {}               # id -> fetched
	var fetch_says := true           # emit avatar_image_loaded once fetched

	func getPlayerAvatar(size: int, id: int) -> void:
		asks.append([size, id])
		var w := 184 if size == 3 else 64
		if size == 3 and not have_big.has(id):
			have_big[id] = true                          # (Steam goes to fetch it: nothing now)
			if fetch_says:
				avatar_image_loaded.emit.call_deferred(id, 7, 184, 184)
			return
		var d := PackedByteArray()
		d.resize(w * w * 4)
		d.fill(200)
		avatar_loaded.emit(id, w, d)

	func getSteamID() -> int:
		return 1

	func getFriendPersonaName(_id: int) -> String:
		return "Mate"

	func bigs() -> int:
		var n := 0
		for a in asks:
			n += 1 if a[0] == 3 else 0
		return n


class Win:
	extends Node
	var faces := []
	var cleared := 0

	func set_guest_face(img: Image) -> void:
		faces.append(img.get_width())

	func clear_guest_face() -> void:
		cleared += 1


class Hud:                                   # (the guest's coop_hud.gd: the host's face in his COMM panel)
	extends Node
	var mates := []

	func set_mate(_mate: String, face: Image) -> void:
		mates.append(face.get_width() if face else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_run.call_deferred()


func _net(st: Steamy, retry: bool) -> Node:
	var net = load("res://scripts/coop_net.gd").new()
	net.AVATAR_RETRY = retry
	net.steam = st
	net.host_mode = true
	net.peer = 42
	st.avatar_loaded.connect(net._on_avatar)
	if retry:
		st.avatar_image_loaded.connect(net._on_avatar_image)
	var w := Win.new()
	w.add_child(net)                                     # (outside the tree: no _ready, no _process, no port, no Steam)
	return net


func _run() -> void:
	# Steam says when it has fetched it
	var st := Steamy.new()
	var net = _net(st, true)
	var w: Win = net.get_parent()
	st.getPlayerAvatar(2, 42)
	net._ask_big_avatar(42)
	_check(w.faces == [64], "first ask: only the medium one came (%s)" % [w.faces])
	await process_frame
	await process_frame
	_check(w.faces == [64, 184], "Steam fetched it: asked again, the 184 x 184 one came (%s)" % [w.faces])
	_check(net.big_avatar_got, "marked as come")
	var n := st.bigs()
	net.clock += 100.0
	for i in 10:
		net._big_avatar_tick()
	_check(st.bigs() == n, "no more asks once it came (%d)" % st.bigs())
	net._on_avatar_image(99, 1, 184, 184)
	_check(st.bigs() == n, "another user's picture fetched: nothing asked")
	# the guest leaves, another comes: his face taken whatever its size
	var win = load("res://scripts/viewer.gd").new()
	var img := Image.create(184, 184, false, Image.FORMAT_RGBA8)
	win.set_guest_face(img)
	win.set_guest_face(Image.create(64, 64, false, Image.FORMAT_RGBA8))
	_check(win.guest_face_tex.get_width() == 184, "the same guest: the smaller one does not replace the large one")
	win.clear_guest_face()
	win.set_guest_face(Image.create(64, 64, false, Image.FORMAT_RGBA8))
	_check(win.guest_face_tex != null and win.guest_face_tex.get_width() == 64, "after clear_guest_face: the next guest's 64 x 64 one taken")
	win.free()
	w.free()

	# an older GodotSteam: no word when fetched: asked again every BIG_AVATAR_GAP s, at most BIG_AVATAR_TRIES times
	st = Steamy.new()
	st.fetch_says = false
	net = _net(st, true)
	w = net.get_parent()
	net._ask_big_avatar(42)
	net._big_avatar_tick()
	_check(st.bigs() == 1, "no signal: not asked again before the gap")
	net.clock += net.BIG_AVATAR_GAP + 0.01
	net._big_avatar_tick()
	_check(w.faces.has(184) and net.big_avatar_got, "no signal: the next ask, a gap later, got it (%s)" % [w.faces])
	# a Steam that never has it (another guest, 43): the asks stop at BIG_AVATAR_TRIES
	var never := Steamy.new()
	never.fetch_says = false
	net.steam = never
	net.peer = 43
	net._ask_big_avatar(43)
	for i in 20:
		never.have_big.erase(43)                         # (each ask: still not there)
		net.clock += net.BIG_AVATAR_GAP + 0.01
		net._big_avatar_tick()
	_check(never.bigs() == net.BIG_AVATAR_TRIES, "never there: %d asks, then no more" % never.bigs())
	w.free()

	# TN_COOP_AVATAR_RETRY=0: asked once, as before
	st = Steamy.new()
	net = _net(st, false)
	w = net.get_parent()
	net._ask_big_avatar(42)
	await process_frame
	await process_frame
	for i in 10:
		net.clock += 10.0
		net._big_avatar_tick()
	_check(st.bigs() == 1 and w.faces.is_empty(), "switch off: one ask, the large one never came (as before)")
	w.free()

	# (review) another guest whose picture comes with no lobby-leave seen: the last guest's face cleared first
	st = Steamy.new()
	net = _net(st, true)
	w = net.get_parent()
	net._ask_big_avatar(42)
	await process_frame
	await process_frame
	var c0: int = w.cleared
	net.peer = 43
	st.getPlayerAvatar(2, 43)
	_check(w.cleared > c0 and w.faces[-1] == 64, "a new guest (no leave seen): the old face cleared, his 64 x 64 one shown (cleared %d)" % [w.cleared - c0])
	st.getPlayerAvatar(2, 43)
	_check(w.cleared == c0 + 1, "the same guest again: not cleared again")
	w.free()

	# (review) the guest's window: the host's large avatar, asked as the host asks his
	for says in [true, false]:
		st = Steamy.new()
		st.fetch_says = says
		net = _net(st, true)
		net.host_mode = false
		w = net.get_parent()
		var hud := Hud.new()
		w.add_child(hud)
		st.getPlayerAvatar(2, 42)
		net._ask_big_avatar(42)
		await process_frame
		await process_frame
		if not says:
			net.clock += net.BIG_AVATAR_GAP + 0.01
			net._big_avatar_tick()
		_check(hud.mates.size() >= 2 and net.big_avatar_got,
				"guest (%s): the host's large avatar came (%s)" % ["Steam says when" if says else "no signal: asked again", hud.mates])
		var big_w: int = hud.mates[-1] if not hud.mates.is_empty() else 0
		_check(big_w == 184, "guest: his COMM panel's face from the 184 x 184 one (%d wide)" % big_w)
		st.getPlayerAvatar(2, 42)
		_check(hud.mates[-1] == 184, "guest: a medium one after it does not replace it (%s)" % [hud.mates])
		w.free()
	await process_frame
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

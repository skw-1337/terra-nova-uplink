# Offline test of scripts/hud_pump.gd: one of the game's pages as the bridge sends it (6 packets of 60 000 bytes, 8 ms apart)
# to a window that draws 20 pictures a second. Read once a picture, as up to 2.8.0, none comes whole and the window stays
# black; taken by the thread, they all do. A port of the system's choice: never Uplink's own.
#   APPDATA=<temp folder> godot --headless --path . --script res://live/test_hud_pump.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const PAGES := 10
const PARTS := 6

var checks := 0
var fails := 0


func check(ok: bool, what: String, more := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "  (%s)" % more if more != "" else ""])


# the bridge's side (live_bridge.py menu_step), on a thread: page number, part number, then filling
func _send(port: int, pages: int, gap: int, rest: int) -> void:
	var s := PacketPeerUDP.new()
	s.set_dest_address("127.0.0.1", port)
	for page in pages:
		for part in PARTS:
			var pk := PackedByteArray()
			pk.resize(60000)
			pk[0] = page
			pk[1] = part
			s.put_packet(pk)
			OS.delay_msec(gap)
		OS.delay_msec(rest)


func _made(threaded: bool) -> Node:
	var sock := PacketPeerUDP.new()
	sock.bind(0, "127.0.0.1", 1 << 22)                    # (as viewer.gd _hud_setup, but for the port)
	var pump: Node = load("res://scripts/hud_pump.gd").new()
	root.add_child(pump)
	if threaded:
		pump.start(sock)
	else:
		pump.sock = sock                                  # (no thread: read when the window asks, as before)
	return pump


# the window's side: how many pages came whole, whether each one's parts came in their order
func _watch(threaded: bool, gap := 8, picture := 50) -> Array:
	var pump := _made(threaded)
	var got := {}
	var bridge := Thread.new()
	bridge.start(_send.bind(pump.sock.get_local_port(), PAGES, gap, 60))
	var last := false
	while not last:
		last = not bridge.is_alive()
		OS.delay_msec(picture)                            # (a picture that takes that long)
		for pk: PackedByteArray in pump.take():
			got[int(pk[0])] = got.get(int(pk[0]), []) + [int(pk[1])]
	bridge.wait_to_finish()
	root.remove_child(pump)
	var ended: bool = pump.worker == null
	pump.free()
	var whole := got.values().filter(func(p): return p.size() == PARTS)
	return [whole.size(), got.values().all(func(p): var q: Array = p.duplicate(); q.sort(); return q == p), ended]


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	await process_frame                                   # (before: the root is not in the tree, nor what is put in it)
	if OS.get_name() == "Windows":                        # (the others keep more than 64 KB of what comes)
		var before := _watch(false, 0)                    # (at once: on a busy PC 8 ms last longer, and some would come whole)
		check(before[0] <= 2, "read once a picture, at 20 a second: the pages are lost", "%d whole of %d" % [before[0], PAGES])
	var now := _watch(true)
	check(now[0] >= PAGES - 2, "taken by the thread: they come whole", "%d whole of %d" % [now[0], PAGES])
	check(now[1], "each page's parts in their order")
	check(now[2], "the thread ends with its node")
	var slow := _watch(true, 8, 200)
	check(slow[0] >= PAGES - 2 and slow[1], "at 5 pictures a second too: two pages wait at once", "%d whole of %d" % [slow[0], PAGES])
	# the window busy for seconds (a map loading): what waits stays under the socket's 4 MB, or Godot would complain in the
	# log of each packet it throws away; then all goes on as before
	var pump := _made(true)
	var bridge := Thread.new()
	bridge.start(_send.bind(pump.sock.get_local_port(), 25, 8, 0))
	while bridge.is_alive():
		OS.delay_msec(50)
	bridge.wait_to_finish()
	var held: int = pump.waiting
	check(held >= pump.MANY and held * 60024 < 1 << 22, "the window busy: what waits has an end", "%d packets of %d sent" % [held, 25 * PARTS])
	var old: int = pump.take().size()
	bridge = Thread.new()
	bridge.start(_send.bind(pump.sock.get_local_port(), 1, 8, 0))
	bridge.wait_to_finish()
	OS.delay_msec(60)
	check(old >= held and pump.take().size() == PARTS, "... and the next page comes whole", "%d taken before" % old)
	root.remove_child(pump)
	pump.free()
	var s := PacketPeerUDP.new()
	s.bind(0, "127.0.0.1")
	var loose: Node = load("res://scripts/hud_pump.gd").new()   # (freed without having been in the tree: it ends all the same,
	loose.start(s)                                              # or this program would never close)
	OS.delay_msec(50)
	var th: Thread = loose.worker
	loose.free()
	check(not is_instance_valid(loose) and not th.is_alive(), "a node that never was in the tree ends its thread too")
	# the viewer: its window starts the thread (not tried here, that port is Uplink's own); one made by hand with its
	# socket alone, as in live/test_pause_view.gd, reads it as it draws
	var src := FileAccess.get_file_as_string("res://scripts/viewer.gd")
	check(src.contains("hud_pump.start(hud_udp)") and src.contains("hud_pump.take()") and not src.contains("hud_udp.get_packet"),
			"the viewer reads its pages that way")
	var made := GDScript.new()
	made.source_code = "extends \"res://scripts/viewer.gd\"\nfunc _ready() -> void:\n\tpass\nfunc _process(_d: float) -> void:\n\tpass\n"
	made.reload()
	var v: Node = made.new()
	root.add_child(v)
	v.hud_udp = s
	var fade := PackedByteArray([0x46, 0x41, 0x44, 0, 0, 0, 0, 0, 0, 0, 0])    # ('FAD', the picture's number, how dark)
	fade.encode_float(7, 0.25)
	var to := PacketPeerUDP.new()
	to.set_dest_address("127.0.0.1", s.get_local_port())
	to.put_packet(fade)
	OS.delay_msec(30)
	v._hud_update()
	check(v.game_fade == 0.25, "a viewer with its socket alone reads it all the same", "the game's fade: %s" % v.game_fade)
	v.free()
	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)

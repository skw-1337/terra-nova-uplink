# Test of the window's packet buffer (23/12/2026), without the game. At a mission's start on a full PC the window stood
# still for over a minute: what the bridge says filled the engine's own buffer (64 KB) while a long picture lasted, the
# engine then drops packets one by one with a warning each, slower than the next ones come, and that picture goes on.
#  1. viewer.gd opens the bridge's socket with LIVE_RING.
#  2. A socket opened the same way keeps 2 MB nobody has taken yet (about 2 seconds of a big fight): none lost, in order,
#     whole.
# A free port of this PC given by Windows, nothing else sent or written, no window.
#   godot --headless --path . --script res://live/test_live_ring.gd
extends SceneTree

const SIZE := 1200           # bytes, about the mean of the bridge's packets
const PIECE := 40            # packets between two looks: under what Windows itself keeps (64 KB)
const PIECES := 44           # 2.1 MB in all

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/viewer.gd")
	_check(src.count("udp.bind(LIVE_PORT, \"127.0.0.1\", LIVE_RING)") == 1, "viewer.gd opens the bridge's socket with LIVE_RING")
	var ring := int(load("res://scripts/viewer.gd").get_script_constant_map().get("LIVE_RING", 0))
	_check(ring >= 1 << 21, "LIVE_RING holds 2 MB or more (%d bytes)" % ring)
	if ring >= 1 << 21:
		_kept(ring)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _kept(ring: int) -> void:
	var rx := PacketPeerUDP.new()
	_check(rx.bind(0, "127.0.0.1", ring) == OK, "a socket opened the same way, on a free port")
	var tx := PacketPeerUDP.new()
	tx.set_dest_address("127.0.0.1", rx.get_local_port())
	var sent := 0
	var waiting := 0
	for k in PIECES:
		for i in PIECE:
			var b := PackedByteArray()
			b.resize(SIZE)
			b.fill(sent & 0xFF)
			b.encode_u32(0, sent)
			if tx.put_packet(b) == OK:
				sent += 1
		var until := Time.get_ticks_msec() + 500
		waiting = rx.get_available_packet_count()       # (the look at each packet's turn: it brings in all that has come)
		while waiting < sent and Time.get_ticks_msec() < until:
			OS.delay_msec(1)
			waiting = rx.get_available_packet_count()
	_check(sent == PIECE * PIECES and waiting == sent, "%d packets sent, %d waiting (%.1f MB)" % [sent, waiting, waiting * SIZE / 1048576.0])
	var good := 0
	while rx.get_available_packet_count() > 0:
		var q := rx.get_packet()
		if q.size() == SIZE and q.decode_u32(0) == good and q[SIZE - 1] == (good & 0xFF):
			good += 1
	_check(good == sent, "taken one by one: %d whole and in order" % good)
	rx.close()
	tx.close()

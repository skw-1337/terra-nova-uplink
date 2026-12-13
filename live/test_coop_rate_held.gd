# Test of scripts/coop_rate.gd (the view rate the guest's link carries) with windows that stand still, without Steam:
# the host's frames every 7 ms, a ping each 250 ms ('PNH'), the guest answering in his own frames (every 7 ms), the link
# 3 ms each way; the answers that came during a frame of ours read by coop_net.gd itself (_read, from a stand-in for
# Steam: its 'PNR' packets, our ms through coop_net.gd _ms; since the review of 13/12/2026, not coop_rate.gd answers
# fed directly). Scenarios:
#  - "guest stall": his window stands still 2 s (a mission's map built as it starts): the pings that came meanwhile
#    answered in one go at its end;
#  - "host stall": ours stands still 1.5 s right after a ping went: no ping goes, its answer read after it;
#  - "both": his 1.2 s, then ours 1 s, 3 s later;
#  - "queue": a real queue of ours (a slow upload: each ping waits behind 0.6 s more of views than the one before,
#    for 4 s), no stall: the rate must still be cut;
#  - "steady": nothing happens: 40 all through;
#  - (review) "slow host queue": our window at 5 frames a second (200 ms each) and the same real queue: the rate must
#    still be cut (every answer read after a frame over HELD_MS was dropped: it never came down);
#  - (review) "slow host steady": 5 frames a second, no queue: 40 all through.
#  - (second review) "far host hitch": a link of 70 ms each way, ours standing still 0.4 s twice, each 20 ms after a
#    ping went: that answer, read after the long frame, must not lower the link's own round trip (its round trip less
#    the frame is only 14 ms: taken as the link's own, every later answer looked 130 ms over it and cut the rate);
#  - (second review) "slow host far steady": 5 frames a second on that 70 ms link, no queue: 40 all through.
# Checks: with TN_COOP_RATE_HELD on (held_on) the stalls never cut the rate (40 all through, no ping counted lost), the
# queue still does, steady stays; off, the old way: his stalls cut it (to make sure the test sees what it tests; a stall
# of ours alone never did: a fresh ping goes right after it).
# No port, no window, no file written.
#   godot --headless --path . --script res://live/test_coop_rate_held.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Rate := preload("res://scripts/coop_rate.gd")


class Steamy:                        # (Steam's P2P reads as coop_net.gd _read makes them)
	extends RefCounted
	var q: Array = []
	var peer := 5

	func getAvailableP2PPacketSize(_ch: int) -> int:
		return (q[0] as PackedByteArray).size() if not q.is_empty() else 0

	func readP2PPacket(_n: int, _ch: int) -> Dictionary:
		return {"data": q.pop_front(), "remote_steam_id": peer}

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
	for sc in ["guest stall", "host stall", "both", "queue", "steady", "slow host queue", "slow host steady", "far host hitch",
			"slow host far steady"]:
		for fix in [true, false]:
			_run(sc, fix)
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# a stall of his: [start, end] (ms); of ours: [from, length(, after)] (ms): it starts right after the first ping that goes
# from then (or that many ms after it)
func _stalls(sc: String) -> Dictionary:
	match sc:
		"guest stall":
			return {"guest": [[10000, 12000]], "host": []}
		"host stall":
			return {"guest": [], "host": [[10000, 1500]]}
		"both":
			return {"guest": [[10000, 11200]], "host": [[14200, 1000]]}
		"far host hitch":
			return {"guest": [], "host": [[10000, 400, 20], [16000, 400, 20]]}
	return {"guest": [], "host": []}


static func _in(spans: Array, t: int) -> Array:
	for s in spans:
		if t >= int(s[0]) and t < int(s[1]):
			return s
	return []


func _run(sc: String, fix: bool) -> void:
	var r = Rate.new()
	r.held_on = fix
	var net = load("res://scripts/coop_net.gd").new()   # (not in the tree: no _ready, no port, no Steam, no log file)
	var steamy := Steamy.new()
	net.steam = steamy
	net.host_mode = true
	net.peer = steamy.peer
	net.link = r
	var frame := 200 if sc.begins_with("slow host") else 7
	var st := _stalls(sc)
	var one_way := 70 if sc in ["far host hitch", "slow host far steady"] else 3
	var pings: Array = []          # [our ms it went, its stamp]
	var answers: Array = []        # [our ms the answer reaches us, stamp]
	var got: Array = []            # read this frame
	var lowest := 99
	var t := 0
	var last_frame := 0
	var pnh_t := -1000
	var queue_extra := 0
	var host_spans: Array = st["host"].duplicate()
	var stall_at := -1
	var stall_len := 0
	while t < 30000:
		if stall_at >= 0 and t > stall_at:
			t = stall_at + stall_len   # (ours stood still: the next frame comes at its end)
			stall_at = -1
		var frame_ms := float(t - last_frame)
		last_frame = t
		var clock := t / 1000.0
		if t - pnh_t >= 250:       # (coop_net.gd: _link_tick before _read)
			pnh_t = t
			if not host_spans.is_empty() and t >= int(host_spans[0][0]):
				stall_at = t + (int(host_spans[0][2]) if host_spans[0].size() > 2 else 0)
				stall_len = int(host_spans[0][1])
				host_spans.pop_front()
			var wait := 0
			if sc.ends_with("queue") and t >= 10000 and t < 14000:
				queue_extra += 150 # (a queue that grows: 0.6 s more a second)
				wait = queue_extra
			elif sc.ends_with("queue") and t >= 14000:
				queue_extra = maxi(0, queue_extra - 100)
				wait = queue_extra
			var arrive := t + one_way + wait
			var gs := _in(st["guest"], arrive)
			var answered := arrive
			if not gs.is_empty():
				answered = int(gs[1])          # (his window answers it once it goes on)
			else:
				answered = arrive + (7 - arrive % 7) % 7   # (in his next frame)
			answers.append([answered + one_way, t])
			var hz: int = r.tick(clock, 0)
			lowest = mini(lowest, hz)
		got = []
		var keep: Array = []
		for a in answers:
			if int(a[0]) <= t:
				got.append(int(a[1]))
			else:
				keep.append(a)
		answers = keep
		for stamp in got:              # (his answers, read by coop_net.gd as in a session)
			var pk := "PNR".to_ascii_buffer()
			pk.resize(11)
			pk.encode_u64(3, stamp)
			steamy.q.append(pk)
		net.clock = clock
		net.ms_clock = t
		net.frame_ms = frame_ms
		net._read(net.CH_VIEW)
		t += frame
	net.free()
	var lost: float = r.loss(0.0, 28.0)
	var name := "%s, held %s: lowest rate %d views a second, %d answers held, pings lost %.2f" % [sc, "on" if fix else "off", lowest, r.helds, lost]
	match sc:
		"guest stall", "both":
			_check((lowest == 40 and lost <= 0.0) if fix else lowest < 40, name)
		"host stall":               # (a stall of ours alone cut nothing before either: a fresh ping goes right after it,
			_check(lowest == 40 and lost <= 0.0, name)   # its answer the least of the second; held only keeps it out)
		"far host hitch":
			_check(lowest == 40 and lost <= 0.0 if fix else true, name)
		"slow host far steady":     # (its last ping's answer read after the end at 5 frames a second: 0.04 lost)
			_check(lowest == 40 if fix else true, name)
		"queue":
			_check(lowest < 40, name)
		"slow host queue":
			_check(lowest < 40 if fix else true, name)
		"slow host steady":
			_check(lowest == 40, name)
		_:
			_check(lowest == 40 and r.helds == 0, name)

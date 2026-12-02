extends RefCounted
# Online co-op, the host's side (made by coop_net.gd): the view rate his upload can carry. The bridge sends the guest
# view_hz views a second (40) and, with each, the beams, dust and effects of that moment. A slow upload (ADSL, 0.5 to
# 1 Mbit/s) cannot carry that in a fight or when he joins, and what does not go out waits in a queue (Steam's own, or
# the modem's): each view later than the one before, his view a second or more behind the game, the newest views
# dropped. Measured on the fake Steam with an upload cap and a send queue (live/coop_net_sim_bridge.py; hidden
# co-op games, 02/12/2026): 512 kbit/s with 60 ms each way, mission 30.
# Two signs of a queue on the way: Steam's own (getP2PSessionState: bytes_queued_for_send; 0 when it does not tell),
# and the round trip of our pings ('PNH' + our clock 4 a second, the guest answers 'PNR' + it; an older guest does
# not: his own ping then, every 2 s), which grows with a queue anywhere on the way, the modem's too. While either
# shows one and does not shrink, the rate is cut by a quarter (at most every CUT_GAP s); once both are clear for
# CLEAR_FOR s it comes back by UP views a second each second. The bridge is told ('VHZ' + u8, coop_guest.py) and sends
# the views and what goes with them at that rate. A link that carries it all: 40 a second, as before.
# TN_COOP_RATE=0: always the bridge's own rate (as before).

const HZ_MAX := 40
const HZ_MIN := 8
const Q_FULL := 16384             # bytes in Steam's send queue: a queue
const Q_CLEAR := 4096
const RTT_MARGIN := 80.0          # ms over the link's own round trip: a queue (jitter stays under it)...
const RTT_SHARE := 0.35           # ... or this share of the round trip, the larger
const CUT := 0.75
const CUT_GAP := 0.6              # s
const UP := 2
const UP_GAP := 1.0               # s
const CLEAR_FOR := 2.0            # s
const BASE_SPAN := 60.0           # s: the link's own round trip is the least of this long (a route that changes)

var on := OS.get_environment("TN_COOP_RATE") != "0"
var hz := HZ_MAX
var rtt := -1.0                   # ms, smoothed
var mins: Array = []              # [start of a 5 s span, least round trip in it]
var fast_t := -100.0              # when the last 'PNR' came (then the guest's own ping is not used)
var cut_t := -100.0
var cut_rtt := 0.0
var cut_q := 0
var up_t := -100.0
var clear_t := -1.0
var q := 0
var cuts := 0                     # (for the log)


func reset() -> void:
	hz = HZ_MAX
	rtt = -1.0
	mins = []
	fast_t = -100.0
	cut_t = -100.0
	up_t = -100.0
	clear_t = -1.0
	q = 0


func base() -> float:
	var b := -1.0
	for m in mins:
		b = float(m[1]) if b < 0.0 else minf(b, float(m[1]))
	return b


# a round trip (ms): fast = our ping answered ('PNR'), else the guest's own ping as his 'PNG' says it
func sample(t: float, ms: float, fast: bool) -> void:
	if ms <= 0.0 or ms > 5000.0 or (not fast and t - fast_t < 3.0):
		return
	if fast:
		fast_t = t
	if mins.is_empty() or t - float(mins[-1][0]) >= 5.0:
		mins.append([t, ms])
	else:
		mins[-1][1] = minf(float(mins[-1][1]), ms)
	while not mins.is_empty() and t - float(mins[0][0]) > BASE_SPAN:
		mins.pop_front()
	rtt = ms if rtt < 0.0 else rtt + 0.3 * (ms - rtt)


# the rate to keep now; queued: Steam's send queue (bytes, 0 when not told)
func tick(t: float, queued: int) -> int:
	if not on:
		return HZ_MAX
	q = queued
	var b := base()
	var margin := maxf(RTT_MARGIN, RTT_SHARE * b)
	var over := q > Q_FULL or (b > 0.0 and rtt > b + margin)
	var clear := q < Q_CLEAR and (b < 0.0 or rtt < b + 0.5 * margin)
	if over:
		clear_t = -1.0
		# again only while it does not shrink (a queue takes a while to go: cut on, and the rate fell to nothing)
		if t - cut_t >= CUT_GAP and (t - cut_t > 3.0 or rtt >= cut_rtt - 10.0 or q >= cut_q):
			cut_t = t
			cut_rtt = rtt
			cut_q = q
			hz = maxi(HZ_MIN, int(hz * CUT))
			cuts += 1
	elif clear:
		if clear_t < 0.0:
			clear_t = t
		if t - clear_t >= CLEAR_FOR and t - up_t >= UP_GAP and hz < HZ_MAX:
			up_t = t
			hz = mini(HZ_MAX, hz + UP)
	else:
		clear_t = -1.0
	return hz

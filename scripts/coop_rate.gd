extends RefCounted
# Online co-op, the host's side (made by coop_net.gd): the view rate his upload can carry. The bridge sends the guest
# view_hz views a second (40) and, with each, the beams, dust and effects of that moment. A slow upload (ADSL, 0.5 to
# 1 Mbit/s) cannot carry that in a fight or when he joins, and what does not go out waits in a queue (Steam's own, or
# the modem's): each view later than the one before, his view a second or more behind the game, the newest views
# dropped. Measured on the fake Steam with an upload cap and a send queue (hidden co-op games, 02/12/2026, mission 30,
# 60 ms each way): at 512 kbit/s a queue of up to 120 KB (2 s), 7 views a second at his window, 57 % of his pictures
# the same while he walked, his view 1.2 s behind the game.
# Two signs of a queue on the way: Steam's own (getP2PSessionState: bytes_queued_for_send; 0 when it does not tell),
# and the round trip of our pings ('PNH' + our clock 4 a second, the guest answers 'PNR' + it; an older guest does
# not: his own ping then, every 2 s), which grows with a queue anywhere on the way, the modem's too. Each is judged on
# its least over the last WINDOW s: a link with room empties its queue between two bursts (one big message, his
# cockpit picture, goes out by itself), a full one never does. While one shows a queue and it does not shrink, the
# rate is cut by a quarter (at most every CUT_GAP s); once both are clear for CLEAR_FOR s it comes back by UP views a
# second each second. The bridge is told ('VHZ' + u8, coop_guest.py) and sends the views and what goes with them at
# that rate. A link that carries it all: 40 a second, as before. TN_COOP_RATE=0: always the bridge's own rate.

const HZ_MAX := 40
const HZ_MIN := 8
const WINDOW := 1.0               # s: each sign's least over this long
const Q_FULL := 16384             # bytes in Steam's send queue all through WINDOW: a queue
const Q_CLEAR := 4096
const RTT_MARGIN := 80.0          # ms over the link's own round trip: a queue (jitter stays under it)...
const RTT_SHARE := 0.35           # ... or this share of the round trip, the larger
const SLOW_AGE := 3.0             # s an older guest's round trip (one every 2 s) counts
const CUT := 0.75
const CUT_GAP := 1.0              # s (the signs' least then covers the time since the last cut)
const UP := 2
const UP_GAP := 1.0               # s
const CLEAR_FOR := 2.0            # s
const BASE_SPAN := 60.0           # s: the link's own round trip is the least of this long (a route that changes)

var on := OS.get_environment("TN_COOP_RATE") != "0"
var hz := HZ_MAX
var rtt := -1.0                   # ms: the last round trip (for the log)
var rts: Array = []               # [t, ms] round trips
var qs: Array = []                # [t, bytes] Steam's queue
var mins: Array = []              # [start of a 5 s span, least round trip in it]
var fast_t := -100.0              # when the last 'PNR' came (then the guest's own ping is not used)
var cut_t := -100.0
var cut_r := 0.0
var cut_q := 0
var cut_n := 0
var samples := 0                  # round trips taken so far
var up_t := -100.0
var clear_t := -1.0
var since := -1.0                 # the first tick since he joined
var q := 0
var cuts := 0                     # (for the log)


func reset() -> void:
	hz = HZ_MAX
	rtt = -1.0
	rts = []
	qs = []
	mins = []
	since = -1.0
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
	if ms <= 0.0 or ms > 5000.0 or (not fast and t - fast_t < SLOW_AGE):
		return
	if fast:
		fast_t = t
	if mins.is_empty() or t - float(mins[-1][0]) >= 5.0:
		mins.append([t, ms])
	else:
		mins[-1][1] = minf(float(mins[-1][1]), ms)
	while not mins.is_empty() and t - float(mins[0][0]) > BASE_SPAN:
		mins.pop_front()
	rtt = ms
	rts.append([t, ms])
	samples += 1


# the least of [t, v] over the last WINDOW s (keep_last: the last one while it is under max_age s old), -1 if none
static func least(a: Array, t: float, keep_last: float = 0.0) -> float:
	while a.size() > 1 and t - float(a[0][0]) > WINDOW:
		a.pop_front()
	if a.is_empty() or t - float(a[-1][0]) > maxf(WINDOW, keep_last):
		return -1.0
	var m := -1.0
	for e in a:
		if t - float(e[0]) <= maxf(WINDOW, keep_last):
			m = float(e[1]) if m < 0.0 else minf(m, float(e[1]))
	return m


# the rate to keep now; queued: Steam's send queue (bytes, 0 when not told)
func tick(t: float, queued: int) -> int:
	if not on:
		return HZ_MAX
	q = queued
	if since < 0.0:
		since = t
	qs.append([t, queued])
	var qmin := least(qs, t)
	var full := t - since >= WINDOW                       # (a whole WINDOW of it seen)
	var rmin := least(rts, t, SLOW_AGE if t - fast_t > SLOW_AGE else 0.0)
	var b := base()
	var margin := maxf(RTT_MARGIN, RTT_SHARE * b)
	var over_q := full and qmin > Q_FULL
	var over_r := b > 0.0 and rmin > b + margin
	var clear := qmin < Q_CLEAR and (b < 0.0 or rmin < 0.0 or rmin < b + 0.5 * margin)
	if over_q or over_r:
		clear_t = -1.0
		# again only while it does not shrink (a queue takes a while to go: cut on, the rate fell to nothing), and for
		# the round trip on a newer one (an older guest's comes every 2 s)
		if t - cut_t >= CUT_GAP and (t - cut_t > 3.0 or (over_q and qmin >= cut_q) or
				(over_r and samples > cut_n and rmin >= cut_r - 10.0)):
			cut_t = t
			cut_r = rmin
			cut_q = int(qmin)
			cut_n = samples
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

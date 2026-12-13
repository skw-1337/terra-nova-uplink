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
# The link's own round trip may also rise and stay there with no queue at all (a Steam relay's new route, a Wi-Fi
# spell): the cuts then lower nothing. The link's own was the least of the last 60 s, so it went on cutting to 8 views a
# second for about a minute (offline, 02/12/2026: 120 -> 260 ms at 30 s, 72 s under 40). A queue of ours does one of
# two things when the rate is cut: it shrinks (the round trip comes down), or, still too much for the link and full,
# it drops what comes (its round trip stuck at its size, our pings lost too). So now, with a newer guest (he answers
# our pings: we know which are lost) and no queue from Steam: a cut on the round trip alone goes no lower than
# HZ_RTT_MIN while the round trip neither grows from one cut to the next, nor loses more than LOSS_Q of our pings, nor
# is BIG_MS over the link's own, and no queue of ours was seen in the last OURS_SPAN s (else a queue of ours: cut to
# HZ_MIN as before); and when FLAT_CUTS cuts in a row neither lowered it nor saw it grow, over REBASE_AFTER s with at
# most LOSS_OK of the pings lost, its least since it went up is learnt as the link's own round trip and the rate before
# those cuts comes back. If our pings then start to go lost (a full queue of ours after all), that is undone within
# GUARD_SPAN s and not tried again for BLOCK_SPAN s. An older guest: as before. Offline (02/12/2026, the same models):
# a lasting rise of 80 to 140 ms, or a 6 s Wi-Fi spell, 4.3 s under 40 and none under 20 (before: 26 to 72 s, down to
# 8); uploads of 128 kbit/s to 1 Mbit/s with the queue in the modem: the waits and drops of before (at most 7 ms more
# on average, at 280 kbit/s).

# the most views a second: 40, or the launcher's coop_view_hz (TN_COOP_VIEW_HZ, 41 to 120: a fast link, the host's
# game making more pictures than 40 a second; 12/12/2026 on a LAN: one picture of the game in two or three reached
# the guest). Unproven in a real session: off unless set.
const HZ_DEFAULT := 40
var hz_max := clampi(int(OS.get_environment("TN_COOP_VIEW_HZ")), HZ_DEFAULT, 120) if OS.get_environment("TN_COOP_VIEW_HZ").is_valid_int() else HZ_DEFAULT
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
const HZ_RTT_MIN := 20            # the least a cut on the round trip alone gives while it is not a queue of ours
const GROW_MS := 20.0             # ms over the round trip at the last cut (or GROW_SHARE of it, the larger): it grows
const GROW_SHARE := 0.1
const LOSS_WAIT := 1.5            # s: a ping not answered after this long is lost (or 1.25 round trips + 0.25 s, the
const LOSS_SPAN := 2.5            # less, at least 0.5 s), judged on the pings of LOSS_SPAN s before that
const LOSS_Q := 0.2               # more of them lost: a full queue (it drops what comes)
const LOSS_OK := 0.1              # the most lost over the spell for the link's own round trip to be learnt
const BIG_MS := 400.0             # ms over the link's own: a full queue, not a route (a relay's new route adds less)
const OURS_SPAN := 30.0           # s after a queue of ours: the link is that slow, cut as low as it takes
const FLAT_CUTS := 2              # cuts in a row after the first that neither lowered the round trip nor saw it grow...
const REBASE_AFTER := 4.0         # ... over at least this long (s): the link's own round trip changed
const HIST_SPAN := 12.0           # s of round trips and pings kept for that
const GUARD_SPAN := 8.0           # s after learning it: our pings lost again: undone...
const BLOCK_SPAN := 60.0          # ... and not learnt again for this long

var on := OS.get_environment("TN_COOP_RATE") != "0"
# A window that stands still a moment (the guest's or ours: a mission's map being built as it starts, a hitch) holds our
# pings' answers: his window answers all those that came meanwhile in one go, ours reads all those that waited in one
# go. Their round trips then grew by the stall, not by any queue on the way, and four of them in a second cut the rate
# to 30 views a second, back at 40 only 7 s later, with 60 s of slow cockpit, panels and host's screen for a watching
# guest after it (GCK_SLOW): the real sessions logged it right as a mission started (13/12/2026 14:43:34, mission 22,
# the link's own round trip 3 ms; 12/12/2026 22:55:38: 250 ms over 3 ms, Steam's queue empty), the guest watching
# saw a view "not smooth at first, smooth after a while". Answers read together whose pings went HELD_MS apart or more
# (ours go every 250 ms: a queue on the way lets them out as far apart as they went in, or nearly), or read after a
# frame of ours longer than HELD_MS: answered (no ping lost), their round trips not taken. TN_COOP_RATE_HELD=0: as
# before, every answer's round trip taken.
# Review of 13/12/2026: every answer read after a frame of ours over HELD_MS was dropped, real round trips too, so a
# host under ~7 frames a second never had one and his rate never came down, whatever the queue. Such an answer came
# at most that frame's length before we read it: its round trip less the frame is taken now (a queue still shows: it
# adds far more), and only the answers whose pings went HELD_MS apart (his stall) are left out.
# That round trip less the frame is only what went before our frame began (anything from 0 to the real one): as the
# link's own (the least of BASE_SPAN, and what a spell learns) it took a link of 140 ms down to 14 after one 0.4 s
# hitch of ours, and every answer after it looked a queue (cut to 20, second review of 13/12/2026). Now it counts
# for a queue only (rts, the least of WINDOW: never above the real one, so never a queue that is not there); the
# link's own takes the whole wait instead (never below the real one).
const HELD_MS := 150
var held_on := OS.get_environment("TN_COOP_RATE_HELD") != "0"
var helds := 0                    # (for the log) answers held by a stall, not taken as round trips
var hz := hz_max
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
var hist: Array = []              # [t, ms] round trips of the last HIST_SPAN s
var pings: Array = []             # when each of our pings went (a tick each: coop_net.gd sends one before it)
var answered: Array = []          # when each answered one went (its round trip back from its answer)
var spell_t := -1.0               # when the round trip went over with no queue from Steam (-1: it is not)
var spell_hz := hz_max            # the rate then
var flat_n := 0                   # cuts since then that neither lowered it nor saw it grow
var rebases := 0                  # (for the log: the link's own round trip learnt again)
var undone := 0                   # (for the log: learnt, then undone)
var rebase_t := -1.0
var rebase_low := hz_max          # the rate before the last learning
var old_mins: Array = []
var block_t := -100.0
var ours_t := -100.0              # the last cut for a queue of ours


func reset() -> void:
	hz = hz_max
	rtt = -1.0
	rts = []
	qs = []
	mins = []
	hist = []
	pings = []
	answered = []
	since = -1.0
	fast_t = -100.0
	cut_t = -100.0
	up_t = -100.0
	clear_t = -1.0
	q = 0
	spell_t = -1.0
	flat_n = 0
	rebase_t = -1.0
	block_t = -100.0
	ours_t = -100.0


func base() -> float:
	var b := -1.0
	for m in mins:
		b = float(m[1]) if b < 0.0 else minf(b, float(m[1]))
	return b


# a round trip (ms): fast = our ping answered ('PNR'), else the guest's own ping as his 'PNG' says it; sent_ms: how
# long ago that ping went (ms, when not the round trip itself: answers read late, see answers; then also the most
# its round trip can be, for the link's own: mins and hist)
func sample(t: float, ms: float, fast: bool, sent_ms: float = -1.0) -> void:
	if ms <= 0.0 or ms > 5000.0 or (not fast and t - fast_t < SLOW_AGE):
		return
	var own := ms if sent_ms < 0.0 else maxf(ms, sent_ms)   # (the link's own: never under the real round trip)
	if fast:
		fast_t = t
		answered.append(t - (ms if sent_ms < 0.0 else sent_ms) / 1000.0)
		while not answered.is_empty() and t - float(answered[0]) > HIST_SPAN:
			answered.pop_front()
	if mins.is_empty() or t - float(mins[-1][0]) >= 5.0:
		mins.append([t, own])
	else:
		mins[-1][1] = minf(float(mins[-1][1]), own)
	while not mins.is_empty() and t - float(mins[0][0]) > BASE_SPAN:
		mins.pop_front()
	rtt = ms
	rts.append([t, ms])
	hist.append([t, own])
	while not hist.is_empty() and t - float(hist[0][0]) > HIST_SPAN:
		hist.pop_front()
	samples += 1


# our pings' answers read in one frame of ours (coop_net.gd _read): stamps, our ms when each ping went; now_ms: our ms
# now; frame_ms: how long that frame of ours took (see HELD_MS)
func answers(t: float, now_ms: int, stamps: Array, frame_ms: float = 0.0) -> void:
	if stamps.is_empty():
		return
	var held := false
	var late := 0.0                                        # ms an answer may have waited in our long frame
	if held_on:
		var lo := int(stamps[0])
		var hi := lo
		for s in stamps:
			lo = mini(lo, int(s))
			hi = maxi(hi, int(s))
		held = hi - lo >= HELD_MS
		late = frame_ms if frame_ms > HELD_MS else 0.0
	for s in stamps:
		var ms := float(now_ms - int(s))
		if not held and ms - late > 0.0:
			sample(t, ms - late, true, ms)                 # (read after a long frame: the round trip less that frame)
		elif ms > 0.0:
			fast_t = t                                     # (he answers: as sample, but no round trip of it)
			answered.append(t - ms / 1000.0)
			while not answered.is_empty() and t - float(answered[0]) > HIST_SPAN:
				answered.pop_front()
			helds += 1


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


# the share of our pings sent from a to b (old enough for their answers) that never came back; -1: none sent
func loss(a: float, b: float) -> float:
	var n := 0
	for p in pings:
		if float(p) >= a and float(p) <= b:
			n += 1
	if n == 0:
		return -1.0
	var k := 0
	for p in answered:
		if float(p) >= a - 0.02 and float(p) <= b + 0.02:
			k += 1
	return clampf(1.0 - float(k) / n, 0.0, 1.0)


# the rate to keep now; queued: Steam's send queue (bytes, 0 when not told)
func tick(t: float, queued: int) -> int:
	if not on:
		return hz_max
	q = queued
	if since < 0.0:
		since = t
	pings.append(t)
	while not pings.is_empty() and t - float(pings[0]) > HIST_SPAN:
		pings.pop_front()
	qs.append([t, queued])
	var qmin := least(qs, t)
	var full := t - since >= WINDOW                       # (a whole WINDOW of it seen)
	var rmin := least(rts, t, SLOW_AGE if t - fast_t > SLOW_AGE else 0.0)
	var b := base()
	var margin := maxf(RTT_MARGIN, RTT_SHARE * b)
	var over_q := full and qmin > Q_FULL
	var over_r := b > 0.0 and rmin > b + margin
	var clear := qmin < Q_CLEAR and (b < 0.0 or rmin < 0.0 or rmin < b + 0.5 * margin)
	var no_q := qmin < Q_CLEAR                             # (Steam shows no queue, or does not tell)
	var newer := t - fast_t < SLOW_AGE                     # (he answers our pings: we know which are lost)
	var lw := clampf(rmin * 1.25 / 1000.0 + 0.25, 0.5, LOSS_WAIT) if rmin > 0.0 else LOSS_WAIT
	var lost := loss(t - lw - LOSS_SPAN, t - lw) if newer and t - since > lw + LOSS_SPAN else -1.0
	var lossy := lost > LOSS_Q or (b > 0.0 and rmin > b + BIG_MS)   # (a full queue of ours: it drops, or it is big)
	if rebase_t >= 0.0:                                    # learnt lately: our pings lost now, a full queue of ours
		if lossy and t - rebase_t > lw:                    # after all: undone
			mins = old_mins
			hz = mini(hz, rebase_low)
			rebase_t = -1.0
			block_t = t + BLOCK_SPAN
			undone += 1
			cut_t = -100.0
			b = base()
			margin = maxf(RTT_MARGIN, RTT_SHARE * b)
			over_r = b > 0.0 and rmin > b + margin
			clear = qmin < Q_CLEAR and (b < 0.0 or rmin < 0.0 or rmin < b + 0.5 * margin)
		elif t - rebase_t > GUARD_SPAN:
			rebase_t = -1.0
	if over_q or not no_q or clear or not newer:
		spell_t = -1.0
	elif over_r and spell_t < 0.0:
		spell_t = t
		spell_hz = hz
		flat_n = 0
	if over_q or over_r:
		clear_t = -1.0
		# again only while it does not shrink (a queue takes a while to go: cut on, the rate fell to nothing), and for
		# the round trip on a newer one (an older guest's comes every 2 s)
		if t - cut_t >= CUT_GAP and (t - cut_t > 3.0 or (over_q and qmin >= cut_q) or
				(over_r and samples > cut_n and rmin >= cut_r - 10.0)):
			var again := t - cut_t <= 3.0                  # (a cut that follows the last one)
			var grows := over_r and again and rmin > cut_r + maxf(GROW_MS, GROW_SHARE * cut_r)
			if spell_t >= 0.0:
				flat_n = 0 if grows or lossy else flat_n + (1 if again else 0)
			# a queue of ours (Steam's, or one that grows, or drops our pings), or an older guest's round trip (no
			# telling), or a link found that slow lately (a queue of ours in the last OURS_SPAN s, or the rate under
			# HZ_RTT_MIN: only a queue of ours took it there): as low as it takes; else not under HZ_RTT_MIN
			var ours := over_q or not no_q or grows or lossy
			if ours:
				ours_t = t
			var low := HZ_MIN if ours or not newer or hz < HZ_RTT_MIN or t - ours_t < OURS_SPAN else HZ_RTT_MIN
			cut_t = t
			cut_r = rmin
			cut_q = int(qmin)
			cut_n = samples
			hz = maxi(maxi(HZ_MIN, int(hz * CUT)), mini(hz, low))
			cuts += 1
		# cut after cut it neither came down nor grew, our pings coming back, Steam showing no queue: not a queue of
		# ours but the link's own round trip, now higher: learnt (the least since it went up), and the rate those cuts
		# took back
		if spell_t >= 0.0 and flat_n >= FLAT_CUTS and t - spell_t >= REBASE_AFTER and t >= block_t:
			var sl := loss(spell_t, t - lw)
			var nb := -1.0
			for e in hist:
				if float(e[0]) >= spell_t:
					nb = float(e[1]) if nb < 0.0 else minf(nb, float(e[1]))
			if nb > 0.0 and sl >= 0.0 and sl <= LOSS_OK:
				old_mins = mins.duplicate(true)
				rebase_low = hz
				mins = [[t, nb]]
				hz = maxi(hz, spell_hz)
				rebases += 1
				rebase_t = t
				cut_t = t
				spell_t = -1.0
				flat_n = 0
	elif clear:
		if clear_t < 0.0:
			clear_t = t
		if t - clear_t >= CLEAR_FOR and t - up_t >= UP_GAP and hz < hz_max:
			up_t = t
			hz = mini(hz_max, hz + UP)
	else:
		clear_t = -1.0
	return hz

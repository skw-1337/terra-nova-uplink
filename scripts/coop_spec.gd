# Co-op guest: the words of the line in the middle of his window while he watches through the host's eyes (the host's
# 'GHD' in state 2: the bridge found no suit of the host's squad for him, coop_guest.py SPECTATE). Either the suits he
# drove in this mission are all gone, or the host has no squadmate in this mission at all: the trainings and the
# campaign's first mission (MISS46, MISS47, MISS37) give the player none, so the guest watches from the start. It said
# "NO TEAMMATE LEFT" there too, as if his squadmates had died (02/12/2026: three missions watched that way).
# A suit of his since the mission began (a 'GHD' with his entity, > 0) says which. The next mission starts afresh: the
# host's lobby says when his game is out of a mission ('GLB' "mission": false, twice a second between two missions; every
# host's bridge since the co-op lobby, 20/10/2026, sends it). No new packet: any host, older or newer, says enough.
# A window started in the middle of a mission with no suit for him says "in this mission" (he never had one in it).
# The line waits until that is known (shown): as a mission starts the host's bridge looks for a suit for him and sends
# state 2 until one is in place; "IN THIS MISSION" came for a moment before his suit (13/12/2026, mission 10). Said at
# once in a one-man mission (the lobby's "squad": 1), else after WAIT_S of watching with no suit of his in it.
extends RefCounted

const LEFT := "NO TEAMMATE LEFT - watching the host"
const NONE_HERE := "NO TEAMMATE IN THIS MISSION - watching the host"

var had_mate := false                  # he drove a suit in this mission
var squad := 0                         # the host's squad size ('GLB' "squad": 1 a one-man mission, 0 not known)
var watch_t := -1.0                    # (his window's clock) when he began to watch in this mission with no suit yet
const WAIT_S := 5.0


# a 'GHD' (his HUD state, 10 a second): the entity he drives (0: none, his suit down, flown out, or he watches)
func ghd(entity: int) -> void:
	if entity > 0:
		had_mate = true


# a 'GLB' (the host's lobby state): out of a mission, the next one starts afresh (in one: every 3 s, nothing changes)
func lobby(st: Dictionary) -> void:
	if st.has("squad"):
		squad = int(st["squad"])
	if st.has("mission") and not bool(st["mission"]):
		had_mate = false
		watch_t = -1.0


func text() -> String:
	return LEFT if had_mate else NONE_HERE


# the line can be said at now (his window's clock, while he watches): he had a suit in this mission, or it is a
# one-man mission, or the host's bridge found none for him for WAIT_S
func shown(now: float) -> bool:
	if had_mate or squad == 1:
		return true
	if watch_t < 0.0:
		watch_t = now
	return now - watch_t >= WAIT_S

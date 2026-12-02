# Co-op guest: the words of the line in the middle of his window while he watches through the host's eyes (the host's
# 'GHD' in state 2: the bridge found no suit of the host's squad for him, coop_guest.py SPECTATE). Either the suits he
# drove in this mission are all gone, or the host has no squadmate in this mission at all: the trainings and the
# campaign's first mission (MISS46, MISS47, MISS37) give the player none, so the guest watches from the start. It said
# "NO TEAMMATE LEFT" there too, as if his squadmates had died (02/12/2026: three missions watched that way).
# A suit of his since the mission began (a 'GHD' with his entity, > 0) says which. The next mission starts afresh: the
# host's lobby says when his game is out of a mission ('GLB' "mission": false, twice a second between two missions; every
# host's bridge since the co-op lobby, 20/10/2026, sends it). No new packet: any host, older or newer, says enough.
# A window started in the middle of a mission with no suit for him says "in this mission" (he never had one in it).
extends RefCounted

const LEFT := "NO TEAMMATE LEFT - watching the host"
const NONE_HERE := "NO TEAMMATE IN THIS MISSION - watching the host"

var had_mate := false                  # he drove a suit in this mission


# a 'GHD' (his HUD state, 10 a second): the entity he drives (0: none, his suit down, flown out, or he watches)
func ghd(entity: int) -> void:
	if entity > 0:
		had_mate = true


# a 'GLB' (the host's lobby state): out of a mission, the next one starts afresh (in one: every 3 s, nothing changes)
func lobby(st: Dictionary) -> void:
	if st.has("mission") and not bool(st["mission"]):
		had_mate = false


func text() -> String:
	return LEFT if had_mate else NONE_HERE

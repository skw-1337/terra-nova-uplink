# Co-op guest: which mission's map his window loads, and when the host's views may be shown on it (coop_net.gd).
# 13/12/2026 (missions 3, 5, 7, 9): between two missions his window loaded the next map, then the one before, then the
# next again (22:33:47 MAP1, 22:33:48 MAP38, 22:34:13 MAP1). The lobby loaded the next mission as soon as the host's
# lobby state named it (coop_lobby.gd _mission_map); the host's window still said every 2 s the mission ITS viewer had
# loaded ('MSN'), the one before, until the host was back in the game's 3D; the guest followed both, one after the
# other (every second mission: when the mission before had come through the lobby, 'MSN' still differed from the last
# one it asked for). The host's first views then came on the mission before's map for 2 to 4 s, and the right map came
# over them with a freeze of 0.3 to 0.55 s.
# Now his window follows where the host's GAME is: the 'HST' mission number (host_state.py, the same dword the lobby
# reads), from the base, the briefing and Mission Outfitting on, so the map is loaded ahead, once, while the host is
# still in his screens. A generated mission has no number: the lobby's file ("msnfile"), else 'MSN' once the host is
# in it. An older host that sends no 'HST': 'MSN' as before. The host's views wait behind the waiting screen while the
# map loaded here is not that mission's (hold), and after a mission while a newer map is loaded here (the next one,
# loaded ahead: one picture of it came before the debriefing).
extends RefCounted

const IN_MISSION := [9, 10]           # host_state.gd MISSION_ON, PAUSED
const NUMBER_STATES := [5, 6, 7, 8, 9, 10, 11]   # BASE, BRIEFING, OUTFIT, LAUNCH, MISSION_ON, PAUSED, AFTER: the
                                      # number is the mission's (on the main menu or the saves it may be any old one)
const HOLD_MAX := 8.0                 # s: a map asked for and still not there is not waited for longer (it failed)


# the mission file the host's game is on ("" none to follow): hst_state -1 no 'HST' came (an older host)
static func target(hst_state: int, hst_mission: int, custom: bool, lobby_file: String, msn_file: String) -> String:
	if hst_state < 0:
		return msn_file.to_upper()                            # (an older host: his window's mission, as before)
	if hst_state in NUMBER_STATES and not custom and hst_mission > 0 and hst_mission < 100:
		return "MISS%d.RES" % hst_mission
	if (custom or hst_state in NUMBER_STATES) and lobby_file.strip_edges() != "":
		return lobby_file.strip_edges().to_upper()            # (a generated mission: the lobby's file)
	if hst_state in IN_MISSION:
		return msn_file.to_upper()
	return ""


# the host's views not shown yet: the map loaded here is not his mission's (asked asked_age s ago at most HOLD_MAX,
# and one this window has), or out of a mission a map other than the last views' is loaded here
static func hold(want: String, loaded: String, loadable: bool, asked_age: float, hst_state: int, view_map: String) -> bool:
	if want != "" and loadable and loaded != want and asked_age < HOLD_MAX:
		return true
	var in_mission := hst_state < 0 or hst_state in IN_MISSION
	return not in_mission and view_map != "" and loaded != view_map


# a mission file of the viewer's list (its entries' "file"), as _load_by_label finds it
static func listed(missions: Array, f: String) -> bool:
	for m in missions:
		if str(m.get("file", "")).get_file().to_upper() == f.to_upper() and f != "":
			return true
	return false

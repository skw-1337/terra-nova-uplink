# Coop over Steam (TN+ Coop build, prototype). Steam test App ID 480 ("Spacewar"), friends-only lobby for two, P2P
# through Steam's relays: no port is opened on either PC.
#  --coop-host  (the player's window): opens the lobby, shows ONLINE / CONNECTABLE / GUEST CONNECTED (invite: the list).
#               The bridge (live_bridge.py --guest-remote) sends the guest's view to 127.0.0.1:47841 as coop_view.py
#               messages: keyframes (VKF) and decor (VDC) go reliable, deltas (VDL, VDP parts) unreliable; the guest's
#               input comes back and goes to 127.0.0.1:47834 (the bridge's coop module, which only turns it into move /
#               turn / aim / fire commands). A guest that connects gets an 'R' to the bridge: decor and keyframe now.
#  --coop-guest (the second player's window, his own copy of the game files): joins the host's lobby (Steam invite,
#               "Join game" in the friends list, or --connect-lobby ID / +connect_lobby ID), rebuilds the full view
#               packet (coop_view.gd) for its own live port, asks for the decor again ('R') while it lacks it, and sends its keys, mouse and buttons (its --play port) to the host, plus its
#               gamepad ('P' packets, ~60 a second: left stick move / strafe, right stick look, right trigger fire).
#               HUD packets ('GHD') from the host go as they are to 127.0.0.1:47832 (coop_hud.gd). F6: next teammate
#               (F8: his objectives, coop_info.gd).
# Both sides must run the same coop files: the lobby carries "coop_version" and the guest says "HELLO" + COOP_VERSION;
# a guest with another version leaves, the host ignores the input of one that stays (an older guest).
# Both must also run the same Uplink release (2.7 / 2.8: major and minor): the lobby carries "uplink_version" and the
# HELLO adds it ("HELLO4 2.8.0-beta.1"); each side then says who runs what ("Your friend is on Uplink 2.8 beta"), the
# launcher shows that line. An Uplink from before (no "uplink_version") is told by its coop protocol: COOP_RELEASES.
# GodotSteam (addons/godotsteam) is loaded at run time and reached through Engine.get_singleton("Steam").
# --fake-steam: scripts/fake_steam.gd instead (one process only: nobody else to meet). live/test_coop_net.gd runs a
# host and a guest side by side over one fake Steam (fake_steam, role and the ports set before _ready).
# The link between the two PCs is watched (see "the link" below): never up, a guest gone silent, a host gone silent.
extends CanvasLayer

const COOP_VERSION := "4"           # bump when the host / guest packets change
const COOP_RELEASES := {"3": "2.7", "4": "2.8"}   # the Uplink release that spoke each coop protocol (before uplink_version)
var uplink_version: String = str(ProjectSettings.get_setting("application/config/version", ""))   # as the launcher's VERSION
var peer_release := ""               # host: the guest's Uplink as its HELLO says it ("2.8 beta"), "" when not said
const APP_ID := 480
const LOBBY_FRIENDS_ONLY := 1        # ELobbyType
const RESULT_OK := 1                 # EResult
const SEND_UNRELIABLE_NO_DELAY := 1
const SEND_RELIABLE := 2
const UNRELIABLE_MAX := 1200         # Steam P2P: the biggest unreliable packet (the bridge cuts deltas to fit)
const CH_VIEW := 0                   # host -> guest: view (coop_view messages), HUD and mission name
const CH_INPUT := 1                  # guest -> host: HELLO, input packets (K / M / B) as the viewer sends them, gamepad (P), R
# host -> guest: the cockpit's picture ('GCK', reliable, tens of KB), the host's panels while he is watched ('GPN', ~12 KB
# every 0.25 to 0.5 s), the clock tile sent after the picture ('GPC', kept in order behind it) and the host's screen over
# its 3D while he is watched ('GPW', coloured with the picture's palette: kept behind it too): on CH_VIEW they held
# the views' small reliable packets (HST, SKP, GTK, MSN) behind them. Only to a guest whose HELLO says he reads this
# channel ("+ch2"): an older window polls CH_VIEW alone, and gets them there as before. NOT MEASURED (14/12/2026):
# sendP2PPacket is the old Steam P2P API, now built on one connection per peer, where reliable messages may still share
# one ordered stream whatever the channel; then nothing is gained here and the cure is fewer GCK / GPN (to measure on
# two PCs: HST's delay behind a GCK or GPN burst, with and without +ch2)
const CH_BIG := 2
const BIG_TAGS := ["GCK", "GPN", "GPC", "GPW"]
const MSN_EVERY := 10.0              # host: 'MSN' when his viewer's mission changes, and again this often
const VIEW_IN := 47841               # host: the bridge's guest view
const INPUT_OUT := 47834             # host: to the bridge's coop module
const LIVE_IN := 47831               # guest: its viewer's live port
const PLAY_IN := 47834               # guest: its viewer's play port
const HUD_OUT := 47832               # guest: its coop_hud.gd
const PAD_DEAD := 0.2
# host -> guest 'LIV' + one of the bridge's own live packets about the picture (coop_guest.py relay): only these
# reach the guest's viewer (an older guest drops 'LIV': no version change)
const LIV_TAGS := ["SKYO", "WAYP", "HAZE", "SLEN", "ARMS", "GAIT", "SUBT", "DEBR", "HLDN"]   # (SUBT: the squad's subtitles, viewer.gd;
# DEBR: a blown-up building's pieces)
# host -> guest 'ANM', 'BLT' (unreliable) and 'TXL' (reliable): the effects' frames, the SIR's lightning and the ground
# tiles made small for Steam (live/coop_fx_relay.py), turned back for his viewer by scripts/coop_fx_relay.gd; sent only
# to a guest whose HELLO says he reads them ("+fx" after the versions: an older guest dropped them, ~5 KB/s of the
# host's upload for nothing; an older host reads only the two versions: no version change)
const FX_TAGS := ["ANM", "BLT", "TXL"]
# The view rate the guest's link carries (scripts/coop_rate.gd): the host pings him 4 a second ('PNH' + its clock, u64
# ms; a newer guest answers 'PNR' + the same 8 bytes, an older one drops it) and reads Steam's send queue, and tells the
# bridge the rate ('VHZ' + u8 views a second, coop_guest.py)
const PING_FAST := 0.25

var steam: Object = null
var fake_steam: Object = null        # set before _ready (tests): this instead of GodotSteam; --fake-steam: a lone one
var role := ""                       # set before _ready (tests): "host" / "guest"; else from --coop-guest
var view_in := VIEW_IN               # the ports, which the tests move (host and guest in one process)
var input_out := INPUT_OUT
var live_in := LIVE_IN
var play_in := PLAY_IN
var hud_out_port := HUD_OUT
var host_mode := true
var lobby_id := 0
var peer := 0                        # the other player's Steam ID
var peer_hello := false              # host: the guest said HELLO...
var peer_ok := false                 # ... with our coop version (only then its input goes to the bridge)
var peer_fx := false                 # ... and that he reads ANM / BLT / TXL ("+fx")
var peer_ch2 := false                # ... and that he reads CH_BIG ("+ch2")
var msn_sent := ""                   # host: the mission last said in 'MSN' (msn_due)
var hello_in_t := -100.0             # host: the guest's last HELLO (hello_fresh)
var link: RefCounted = preload("res://scripts/coop_rate.gd").new()   # host: the view rate his link carries
var rate_hz := 0                     # host: the rate the bridge was last told ('VHZ'; 0: not yet)
var rate_told_t := -100.0
var rate_log_t := -100.0
var pnh_t := -100.0
var version_msg := ""                # guest: the host runs another coop version
var hello_t := -100.0
var pad_t := -100.0
var pad_live := false                # guest: the last gamepad packet was not all zero
var pad_zeros := 0                   # guest: all-zero packets still to send once the pad rests (PAD_ZEROS)
# the pad let go: its all-zero 'P' sent PAD_ZEROS times (unreliable: one lost left the host turning his suit on his
# last stick for its 0.3 s, 14/12/2026). TN_VIEW_PAD_ZERO=0: once, as before
const PAD_ZEROS := 3
var pad_zero_n := PAD_ZEROS if OS.get_environment("TN_VIEW_PAD_ZERO") != "0" else 1
var udp_in := PacketPeerUDP.new()
var udp_out := PacketPeerUDP.new()
var hud_out := PacketPeerUDP.new()
var hst_out: PacketPeerUDP = null      # guest: to host_state.gd ('HST': where the host's game is)
const HST_OUT := 47836
var hst_out_port := HST_OUT          # (moved by live/test_coop_net.gd, as the ports above)
var label: Label
var sent := 0
var recv := 0
var rate_t := 0.0
var rate := ""
# ping: the guest sends 'PNG' + its clock (ms, 8 bytes) + its last ping (u16) every 2 s, the host answers 'PNO' + the
# same clock; both show it. Session log: user://coop_logs/<host|guest>_<date>.log (events, and a status every 10 s)
var ping_ms := -1
var ping_t := 0.0
var log_f: FileAccess
# host: the guest's name over his suit, from the HUD packets the bridge sends him through us (online only)
var marker: Control
var guest_pos := Vector3.ZERO
var guest_seen := -100.0
var guest_ent := 0                    # host: the guest's suit (his name follows it as the viewer draws it)
var status_t := 0.0
# guest: waiting screen until the host's view arrives (not connected yet, or the host is in the game's menus)
var wait_panel: ColorRect
var wait_title: Label
var wait_text: Label
var last_view := -100.0
var view: RefCounted = preload("res://scripts/coop_view.gd").new()   # guest: rebuilds the host's view
var fx_relay: RefCounted = preload("res://scripts/coop_fx_relay.gd").new()   # guest: effects' frames, lightning, tiles
var resync_t := -100.0
var clock := 0.0
var mission_t := 0.0
var msn_want := ""                   # guest: the host's mission last asked of the viewer (loading takes a while)
var skip_line: Node                  # host: the vote to skip the game's video, his line (coop_skip.gd, live/coop_skip.py)
# guest: the mission his map follows (coop_mission_pick.gd): the host's game's ('HST' number, custom flag), the host
# window's ('MSN'), when it was asked of the viewer, and the map the last views were shown on
const MissionPick = preload("res://scripts/coop_mission_pick.gd")
var host_mission := 0
var host_custom := false
var msn_host := ""
var msn_want_t := -100.0
var view_map := ""
var hold_said := ""                  # (the mission said missing from his files, once)
var hold_on := false                 # (the views held, said once each way)
var msn_stale := ""                  # ('MSN' as the host's game left its last mission: late in the next one's start)
var mission_in_t := -100.0           # (clock) the host's game back in a mission
# (review of 14/12/2026) a failed load asked again a few times (msn_tries, RETRY_S apart: msn_retry_t); the host's
# 'HST' waited for after a join or a link back (heard_t: the first packet then, -1 none yet; hst_t: the last 'HST');
# 'MSN' trusted over the 'HST' number once they disagree in a mission (msn_trust, msn_checked); an older host's map
# never followed back to the one left (old_prev); the lobby's content stamp of the host's file (coop_lobby.py
# "msnsum"): the guest's own file's (own_sum_of, own_sum), the one the map loaded here had (loaded_file, loaded_sum)
var msn_retry_t := -100.0
var msn_tries := 0
var heard_t := -100.0
var hst_t := -100.0
var msn_trust := false               # (2nd review: 'MSN' followed as it is now while set, not a copy of one reading)
var msn_checked := false
var old_prev := ""
var old_prev_lobby := false
var old_next := ""                    # (the map asked then: once his 'MSN' names it, old_prev is let go)
var sum_said := ""
var msn_diff_t := -100.0
var msn_diff_m := ""                  # (the 'MSN' that disagreed: the same one MSN_DIFF_S later, else counted again)
var msn_in := ""                      # ('MSN' as his game went into the mission: his window's map before it, never trusted)
const FLAT_MAP := "MISSFLAT.RES"      # (the host's viewer's start map, before the game's 'MIS': never trusted)
const MSN_DIFF_S := 2.5
var loaded_file := ""
var loaded_sum := ""
const HST_GATE_S := 1.0               # s: an 'HST' waited for after a join before an older host is assumed
const LOAD_GRACE_S := 12.0            # host: s more before a guest that said he loads a map (LDS) is let go
var guest_load_t := -100.0            # host: (clock) his last LDS
var lock_btn: Button                 # host: locks the guest's column on the Mission Outfitting screen (coop_lobby.py)
var lobby_mission := false           # host: the bridge's lobby state says the mission is on (the lock button hidden)
var lobby_heard := false             # host: a lobby state came (the chat shows from then on)
var lobby_label: Label               # host: the guest's column / ready, and the lobby chat ('GLB' packets going by)
var chat_edit: LineEdit
var guest_locked := false
var lobby_squad := 0                 # host: the mission's squad size the lobby state says (1: a one-man mission)
var lobby_refused := -1              # host: the lobby state's count of Outfit Complete refused (-1: none heard yet)
var friends_panel: PanelContainer      # host: online friends with an Invite button / guest: friends hosting, Join
var friends_box: VBoxContainer
var friends_title: Label
var friends_t := -100.0
var friends_sig := ""
var invited := {}                     # host: friend id -> clock of the invite
var friends_search: LineEdit          # host: filters the list by name
var friends_hidden := false           # host: End or its x hides the invite list (in the way in a mission)
var friends_open: Button              # host: brings it back while it is hidden
var friends_scroll: ScrollContainer
var friends_fold: Button
var friends_folded := false
var recent := {}                      # friend id -> unix time: invited or played with (user://coop_recent.json)
const RECENT_FILE := "user://coop_recent.json"
var recent_file := RECENT_FILE        # (and the session logs' folder: live/test_coop_net.gd points both at its own)
var log_dir := "user://coop_logs"
const STATE_NAMES := ["offline", "online", "busy", "away", "snooze", "online", "online"]
var ok_col := Color(0.35, 1.0, 0.45)
var warn_col := Color(1.0, 0.75, 0.25)
var bad_col := Color(1.0, 0.35, 0.3)
# ---- the link (see _watch_guest / _watch_host). The lobby (Steam's servers) can work while the link between the two
# PCs (Steam's P2P session) never comes up: a firewall, Steam's relays blocked. Nobody was told: the host stayed on
# "GUEST JOINING", the guest read "Waiting for the host to start a mission". Now link_fail_s with nothing from the
# other side since he came (host: no HELLO; guest: not one packet), or Steam's own p2p_session_connect_fail, and both
# read "connection failed (firewall or network)" with Retry. A guest says HELLO and pings every 2 s: one silent for
# guest_drop_s (window frozen, network cut, PC gone without leaving the lobby) is let go by the host as one who left
# (keys, jets and Shift released, his teammate back to the game's AI, told on screen and in the log) and taken back
# when his HELLO comes again. A guest whose host has gone silent for link_lost_s reads "link lost", told apart from a
# host in the game's menus (his pings and 'HST' still come, no view). The tests shorten the times (set before _ready).
var link_fail_s := 15.0
var guest_drop_s := 5.0
var link_lost_s := 6.0
var peer_name := ""                   # the other player's Steam name (kept: a guest gone may have no name any more)
var peer_t := -100.0                  # when the link with this peer began (joined, or Retry)
var rx_t := -100.0                    # the last packet from the peer
var link_err := ""                    # the link failed: why, in words ("" while it is fine or still being made)
var guest_gone := false               # host: the guest stopped answering (let go: his teammate is the AI's)
# His jets: a window that stops with Space held left them on until the let-go, 5 s later (hidden test 02/12/2026:
# 6.8 to 17.1 u). While his last word on Space is "held", a newer guest (he answers our pings, 4 a second) has his jets
# let go after jets_drop_s with JETS_PINGS of them unanswered (our own frames late are not his silence): Space up at
# the bridge, his suit kept for him until guest_drop_s as before. (Not his suit let go then: in the air, the game's AI
# fires its own jets: the same test let go at 1.3 s climbed to 24.4 u.) When he is heard again (or taken back) the
# host says 'HLD' and his window sends again the keys he still holds (_held_again): taken back with W still held, his
# suit stood 8 s until he let W go and pressed it again. An older guest ignores 'HLD'; an older host never says it.
var jets_held := false                # host: his last 'K' for Space was a press
var jets_cut := false                 # host: his jets let go for his silence (he is not let go yet)
var jets_drop_s := 1.2
const JETS_PINGS := 4
var pnh_unanswered := 0               # host: our pings sent since his last packet
var pnr_got: Array = []               # host: the stamps of our pings answered in this frame (coop_rate.gd answers)
var frame_ms := 0.0                   # how long the last frame took (ms, by the engine's clock)
var ms_clock := -1                    # (tests only: our ms for the pings' stamps, test_coop_rate_held.gd; -1: the engine's)
var frame_at := -1
var held_log_t := -100.0
const HELD_KEYS := [0x11, 0x1F, 0x1E, 0x20, 0x39, 0x2A, 0x36, 0x5F]   # W S A D, Space (jets), both Shifts (Bound), his Stop (guest_keys.gd)
var held := {}                        # guest: the keys of HELD_KEYS he holds, as his window sent them
var fire_held := false                # guest: his fire button, the same
var host_game := -1                   # the state of the host's game ('HST', host_state.py): 9 in a mission, 10 paused
var host_video := false               # host: our game plays one of its videos ('HST': its frame, or LAUNCH): the panel waits
var over_mission := false             # host: the game shows its own screens over a mission's end ('HST' 11: its death
                                      # menu, the debriefing; and the loading the death goes through): the lobby's
                                      # controls hidden (they sat over the death menu's Replay Mission button)
var join_msg := ""                    # guest: Steam refused his JOIN (in words)
var link_box: HBoxContainer           # Retry (and the guest's Leave) when the link failed or was lost
var toast: Label                      # host: a few seconds' notice (the guest left, stopped answering, is back)
var toast_t := -100.0
var toast_said := ""                    # (its last text: the tests)
var tnp_note := ""                    # host: the game's TN+ coop build is older than this Uplink expects (the bridge's
var tnp_label: Label                  # 'TNB', live/coop_build.py): what is off and how to fix it, under the status
var friends_opened := false           # host: the list opened by him in this mission (else it folds to its button)
const TOAST_S := 6.0
const MARKER_MARGIN := 200.0         # host: the guest's name drawn while his head is this many pixels off the window at most
# Steam's refusals in words (they went to the screen as numbers: "lobby not created (result 16)"); the number goes to
# the log. createLobby: EResult; joinLobby: EChatRoomEnterResponse; the P2P session: EP2PSessionError
const LOBBY_RESULTS := {
	2: "Steam answered with an error: try again in a minute",
	3: "Steam is not connected to its servers (offline in Steam?): check that Steam is online",
	15: "Steam refused: this Steam account may not open a game here",
	16: "Steam's servers did not answer: try again",
	25: "too many games opened in a short time: wait a few minutes"}
const JOIN_RESPONSES := {
	2: "that game is closed (the host stopped hosting, or left)",
	3: "Steam did not let you in: only the host's Steam friends can join",
	4: "the place is taken (another friend joined the host first)",
	5: "Steam had an error: try again",
	6: "you are banned from that game",
	7: "your Steam account is limited (nothing bought on it yet): Steam does not let it join games",
	8: "Steam does not let your account join games",
	9: "Steam does not let your account join games (community ban)",
	10: "the host has blocked you on Steam",
	11: "you have blocked the host on Steam",
	15: "too many tries in a short time: wait a minute"}
const P2P_ERRORS := {
	1: "Steam: his Uplink is not running",
	2: "Steam: this account may not use this program",
	3: "Steam: he is not logged in",
	4: "Steam: no answer from his PC"}


func _ready() -> void:
	_log_open()
	host_mode = role == "host" if role != "" else not ("--coop-guest" in OS.get_cmdline_user_args())
	layer = 21 if host_mode else 10       # host: over the game's screens (menus, quarters: layer 10); guest: under his lobby
	if not host_mode:
		wait_panel = ColorRect.new()
		wait_panel.color = Color(0.04, 0.06, 0.08)
		wait_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		wait_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(wait_panel)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_CENTER)
		box.grow_horizontal = Control.GROW_DIRECTION_BOTH
		box.grow_vertical = Control.GROW_DIRECTION_BOTH
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		wait_panel.add_child(box)
		wait_title = Label.new()
		wait_title.text = "TERRA NOVA  ·  COOP"
		wait_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wait_title.add_theme_font_size_override("font_size", 44)
		wait_title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
		box.add_child(wait_title)
		wait_text = Label.new()
		wait_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wait_text.add_theme_font_size_override("font_size", 20)
		wait_text.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
		box.add_child(wait_text)
	marker = Control.new()
	marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.draw.connect(_draw_marker)
	add_child(marker)
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	if host_mode:
		lock_btn = Button.new()
		lock_btn.position = Vector2(12, 64)
		lock_btn.focus_mode = Control.FOCUS_NONE           # keys stay the game's
		lock_btn.tooltip_text = "Mission Outfitting: the guest's column (pilot and loadout) can't be changed by him"
		lock_btn.pressed.connect(_toggle_lock)
		add_child(lock_btn)
		_paint_lock()
		lobby_label = Label.new()
		lobby_label.position = Vector2(12, 100)
		lobby_label.add_theme_font_size_override("font_size", 14)
		lobby_label.add_theme_color_override("font_outline_color", Color.BLACK)
		lobby_label.add_theme_constant_override("outline_size", 4)
		add_child(lobby_label)
		chat_edit = LineEdit.new()
		chat_edit.placeholder_text = "Lobby chat (Enter)"
		chat_edit.custom_minimum_size = Vector2(320, 0)
		chat_edit.position = Vector2(12, 300)
		chat_edit.max_length = 120
		chat_edit.text_submitted.connect(_on_chat)
		chat_edit.visible = false
		add_child(chat_edit)
	_build_friends()
	_show("STEAM...", "", warn_col)
	if fake_steam == null and ("--fake-steam" in OS.get_cmdline_user_args() or OS.get_environment("TN_TEST_STEAM_FAILS") != ""):
		fake_steam = load("res://scripts/fake_steam.gd").new()
	if fake_steam:
		steam = fake_steam
	else:
		if not Engine.has_singleton("Steam"):
			var r := GDExtensionManager.load_extension("res://addons/godotsteam/godotsteam.gdextension")
			if r != GDExtensionManager.LOAD_STATUS_OK and r != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
				_steam_offline("GodotSteam not loaded (%d)" % r, false)
				return
		steam = Engine.get_singleton("Steam")
	steam_api = steam                                    # (OFFLINE: tried again, see _steam_start)
	steam = null
	_steam_start()


func _steam_online() -> void:
	steam.connect("lobby_created", _on_lobby_created)
	steam.connect("lobby_chat_update", _on_lobby_update)
	steam.connect("lobby_joined", _on_lobby_joined)
	steam.connect("join_requested", _on_join_requested)
	if steam.has_signal("join_game_requested"):            # "Join game" in Steam's friends list (rich presence)
		steam.connect("join_game_requested", _on_join_game)
	steam.connect("p2p_session_request", _on_p2p_request)
	if steam.has_signal("avatar_loaded"):
		steam.connect("avatar_loaded", _on_avatar)
	if AVATAR_RETRY and steam.has_signal("avatar_image_loaded"):   # (the large avatar, once Steam has fetched it)
		steam.connect("avatar_image_loaded", _on_avatar_image)
	if steam.has_signal("p2p_session_connect_fail"):
		steam.connect("p2p_session_connect_fail", _on_p2p_fail)
	if host_mode:
		udp_in.bind(view_in, "127.0.0.1", 1 << 22)        # (his whole view passes here: 64 KB filled between two frames)
		udp_out.set_dest_address("127.0.0.1", input_out)
		_show("ONLINE", "%s - opening a friends-only lobby..." % steam.getPersonaName(), warn_col)
		steam.createLobby(LOBBY_FRIENDS_ONLY, 2)
	else:
		udp_in.bind(play_in, "127.0.0.1")
		udp_out.set_dest_address("127.0.0.1", live_in)
		hud_out.set_dest_address("127.0.0.1", hud_out_port)
		var want := _lobby_arg()
		if want:
			_show("ONLINE", "joining the host's lobby...", warn_col)
			steam.joinLobby(want)
		else:
			_show("ONLINE", "%s - waiting for an invite (or Join game from your friends list)" % steam.getPersonaName(), warn_col)


func _lobby_arg() -> int:
	return lobby_in(OS.get_cmdline_args() + OS.get_cmdline_user_args())


# a packet for the guest sent unreliable, no delay (see _process): each one replaces the last, a lost one breaks
# nothing, and reliable it waited behind the big reliable messages. (Not GPW: its tiles are changes, a lost one stayed
# on his screen.) 'LIV' + SKYO, the sky's offset with the bridge's still byte: it came 2.6 s or more late behind them,
# and the guest's sky snapped, or fell back to the rule without the byte (the clouds stopped in play); the relay sends
# one at least every 0.5 s (coop_guest.py RELAY_KEEP), a lost one is soon replaced. The other LIV tags stay reliable
# (sent when they change: a lost one stayed). An older guest reads both ways alike on the channel
static func send_fast(pk: PackedByteArray) -> bool:
	if pk.size() < 3 or pk.size() > UNRELIABLE_MAX:
		return false
	var tag := pk.slice(0, 3).get_string_from_ascii()
	if tag == "LIV":
		return pk.size() >= 7 and pk.slice(3, 7).get_string_from_ascii() == "SKYO"
	return tag in ["VDL", "VDP", "BMS", "BMX", "SBV", "PTS", "GHD", "GMK", "SND", "MUS", "ANM", "BLT"]


# host: the channel a bridge packet goes to the guest on (CH_BIG: the big cockpit pictures, to a guest that reads it)
static func view_channel(pk: PackedByteArray, ch2: bool) -> int:
	return CH_BIG if ch2 and pk.size() >= 3 and pk.slice(0, 3).get_string_from_ascii() in BIG_TAGS else CH_VIEW


# host: 'MSN' due now: his viewer's mission changed since the last one said, or MSN_EVERY s went by
static func msn_due(name: String, last: String, since: float) -> bool:
	return name != last or since >= MSN_EVERY


# host: a HELLO after none for HELLO_GAP s (his window says one every 2 s): a window started again (or back after a
# silence) without leaving the lobby: 'MSN' at once for it, not up to MSN_EVERY s later
const HELLO_GAP := 6.0
static func hello_fresh(now: float, last: float) -> bool:
	return now - last > HELLO_GAP


# the lobby of "+connect_lobby <id>" (or --connect-lobby) in a command line's words, 0 if none
static func lobby_in(a: PackedStringArray) -> int:
	for i in a.size() - 1:
		if a[i] == "+connect_lobby" or a[i] == "--connect-lobby":
			return int(a[i + 1])
	return 0


# "Join game" on the host in Steam's friends list: our rich presence has "connect" (_on_lobby_created), so Steam sends
# that string (GameRichPresenceJoinRequested_t, GodotSteam's join_game_requested(friend, connect)) and not a lobby
# request: its lobby joined as an invite's (with Uplink closed Steam starts the program with the string as arguments
# instead: _lobby_arg)
func _on_join_game(friend = 0, conn = "") -> void:
	var s := str(conn) if conn is String else str(friend) if friend is String else ""
	var id := lobby_in(s.split(" ", false))
	if host_mode or id == 0:
		return
	_log("Join game from the friends list: %s" % s)
	_on_join_requested(id, int(friend) if not (friend is String) else 0)


func _process(delta: float) -> void:
	clock += delta
	var fnow := Time.get_ticks_msec()
	frame_ms = float(fnow - frame_at) if frame_at >= 0 else 0.0
	frame_at = fnow
	if wait_panel:
		_waiting()
	if not steam:
		_steam_tick()
		return
	steam.run_callbacks()
	_big_avatar_tick()
	if clock - friends_t > 3.0:
		friends_t = clock
		_fill_friends()
	if host_mode:
		while udp_in.get_available_packet_count() > 0:
			var pk := udp_in.get_packet()
			if pk.size() >= 5 and pk[0] == 72 and pk[1] == 83 and pk[2] == 84:   # 'HST': where our own game is
				_host_game(pk[4], hst_video_at(pk, hst_seen, clock))
			elif pk.size() > 3 and pk[0] == 84 and pk[1] == 78 and pk[2] == 66:   # 'TNB': our game's TN+ coop build
				_tnp_build(pk)
			elif pk.size() >= 15 and pk[0] == 83 and pk[1] == 75 and pk[2] == 80:   # 'SKP': the vote to skip our video
				_skip_seen(pk)                             # (his line here; passed on to the guest below)
			if peer_ok and pk.size() >= 3:                 # only to a guest that said HELLO with our version
				var tag := pk.slice(0, 3).get_string_from_ascii()
				if tag == "GLB" and lobby_label:
					_lobby_seen(pk)
				# a lost delta, a moment's beams, a HUD state (10 a second) or a sound (the bridge says the voices still
				# playing twice a second: a lost end is caught up) breaks nothing; sent reliable, they waited behind the
				# big reliable messages (the cockpit's picture, keyframes, decor) and came late, more and more so
				# (PTS: the shots' dust, with each view: the next replaces a lost one; ANM, BLT: effects' frames, lightning)
				if not peer_fx and tag in FX_TAGS:
					continue                                   # (an older guest: he drops them)
				var fast := send_fast(pk)
				if tag == "GHD" and pk.size() >= 40:
					guest_pos = Vector3(pk.decode_float(28), pk.decode_float(36) - 0.12, pk.decode_float(32))
					if pk[3] != 0:                         # (no suit of his: destroyed, flown out in EVAC MODE, the
						guest_pos = Vector3.ZERO           # host's view: no name over a suit that is gone)
					guest_ent = pk.decode_u16(8)
					guest_seen = clock
				steam.sendP2PPacket(peer, pk, SEND_UNRELIABLE_NO_DELAY if fast else SEND_RELIABLE, view_channel(pk, peer_ch2))
				sent += pk.size()
		mission_t += delta
		var vp := get_parent()
		if peer_ok and vp and not vp.current.is_empty():
			var mname := str(vp.current["entry"]["file"]).get_file().to_upper()
			if msn_due(mname, msn_sent, mission_t):
				mission_t = 0.0
				msn_sent = mname
				steam.sendP2PPacket(peer, ("MSN" + mname).to_ascii_buffer(), SEND_RELIABLE, CH_VIEW)
		if peer_ok and clock - pnh_t >= PING_FAST:
			_link_tick()
		_read(CH_INPUT)
		_drop(CH_VIEW)                                  # nothing comes this way: never let it pile up
		_drop(CH_BIG)
		_watch_guest()
	else:
		while udp_in.get_available_packet_count() > 0:
			var pk := udp_in.get_packet()
			_held_seen(pk)
			if peer and pk.size() > 0:
				# mouse moves may be dropped; keys and buttons must arrive
				steam.sendP2PPacket(peer, pk, SEND_UNRELIABLE_NO_DELAY if pk[0] == 77 else SEND_RELIABLE, CH_INPUT)
				sent += pk.size()
		if peer:
			if clock - ping_t > 2.0:
				ping_t = clock
				var png := "PNG".to_ascii_buffer()
				png.resize(13)
				png.encode_u64(3, Time.get_ticks_msec())
				png.encode_u16(11, ping_ms if ping_ms >= 0 else 65535)
				steam.sendP2PPacket(peer, png, SEND_UNRELIABLE_NO_DELAY, CH_INPUT)
			if clock - hello_t > 2.0:                       # again now and then: the host may have missed it
				_hello()
			_pad()
		_read(CH_VIEW)
		_read(CH_BIG)                                   # (the cockpit's pictures: a newer host, "+ch2")
		_follow_mission()
		for fl in fx_relay.tick(clock):                 # (a lightning or effects whose end was lost: ended)
			udp_out.put_packet(fl)
		if peer and view.waiting_decor() and clock - resync_t > 1.0:   # joined late: the decor again, please
			resync_t = clock
			steam.sendP2PPacket(peer, "R".to_ascii_buffer(), SEND_RELIABLE, CH_INPUT)
			sent += 1
		_drop(CH_INPUT)
		_watch_host()
	if toast and toast.visible:
		toast.modulate.a = clampf((TOAST_S - (clock - toast_t)) / 0.5, 0.0, 1.0)
		toast.visible = clock - toast_t < TOAST_S
	rate_t += delta
	if rate_t >= 1.0:
		rate = "%s out, %s in" % [rate_text(sent, rate_t), rate_text(recv, rate_t)]
		sent = 0
		recv = 0
		rate_t = 0.0
		_refresh()
	if host_mode:
		marker.queue_redraw()
	status_t += delta
	if status_t >= 10.0:
		status_t = 0.0
		if peer:
			_log("status: %s, %s, ping %s, %s" % [steam.getFriendPersonaName(peer), rate,
				"%d ms" % ping_ms if ping_ms >= 0 else "?",
				(("guest ok, views %d a second" % rate_hz) if peer_ok else "guest not ok") if host_mode else ("last view %.1f s ago" % (clock - last_view))])
			if not host_mode and view.has_method("counts"):
				var vc: Array[int] = view.counts()             # (coop_view.gd order_on: only when something came out of order)
				if vc[0] + vc[1] + vc[2] + vc[3] > 0:
					_log("views out of order, last 10 s: %d older ones dropped, %d deltas shown in place of their late keyframe, %d deltas of a keyframe that never came, %d deltas in parts never whole" % [vc[0], vc[1], vc[2], vc[3]])


func _read(ch: int) -> void:
	var n: int = steam.getAvailableP2PPacketSize(ch)
	while n > 0:
		var r: Dictionary = steam.readP2PPacket(n, ch)
		var data: PackedByteArray = r.get("data", PackedByteArray())
		var from: int = int(r.get("remote_steam_id", 0))      # GodotSteam 4: remote_steam_id
		if from == peer and data.size() > 0:
			recv += data.size()
			_heard()
			var tag := data.slice(0, 3).get_string_from_ascii()
			if host_mode and jets_cut and peer_ok:           # (heard again before the let-go: what he still holds, Space
				jets_cut = false                             # too, his window says it again)
				jets_held = false
				steam.sendP2PPacket(peer, "HLD".to_ascii_buffer(), SEND_RELIABLE, CH_VIEW)
				_log("guest %s answers again: his jets were let go, what he holds asked again" % peer_name)
			if host_mode:
				if tag == "PNG" and data.size() >= 13:
					ping_ms = data.decode_u16(11) if data.decode_u16(11) < 65535 else -1
					var pong := "PNO".to_ascii_buffer()
					pong.append_array(data.slice(3, 11))
					steam.sendP2PPacket(peer, pong, SEND_UNRELIABLE_NO_DELAY, CH_VIEW)
					link.sample(clock, float(ping_ms), false)       # (an older guest's only round trip: his own)
				elif tag == "PNR" and data.size() >= 11:          # our ping answered (coop_rate.gd): those of this frame
					pnr_got.append(int(data.decode_u64(3)))        # together, once all are read (coop_rate.gd answers)
				elif data.size() >= 5 and data.slice(0, 5).get_string_from_ascii() == "HELLO":
					var said := data.get_string_from_ascii().substr(5).split(" ", false)    # HELLO<coop> [<uplink version> [+fx]]
					var gc: String = said[0] if said.size() > 0 else ""
					var gu: String = said[1] if said.size() > 1 else ""
					var ok := gc == COOP_VERSION and same_release(gu, uplink_version)
					var was := peer_release
					peer_release = release_name(gu, gc)
					peer_fx = said.has("+fx")
					peer_ch2 = said.has("+ch2")
					if hello_fresh(clock, hello_in_t):
						msn_sent = ""                     # (MSN at once: msn_due)
					hello_in_t = clock
					if ok != peer_ok or not peer_hello or peer_release != was:
						_log("guest %s said HELLO: %s" % [steam.getFriendPersonaName(peer), "same version" if ok else "ANOTHER VERSION: " + data.get_string_from_ascii()])
						var back := guest_gone
						if guest_gone:                    # (he had stopped answering: let go, now taken back)
							guest_gone = false
							_log("guest %s answers again: his teammate is his again" % peer_name)
							_toast("%s is back." % peer_name)
						peer_hello = true
						peer_ok = ok
						if ok:
							_remember(peer)               # first in the friends list next time
						if ok:
							link.reset()                      # (his link: the full rate again until it shows a queue)
							rate_hz = 0
							udp_out.put_packet("R".to_ascii_buffer())   # the bridge: full decor and a keyframe for him
							udp_out.put_packet(("N" + steam.getFriendPersonaName(peer)).to_utf8_buffer())   # his name on our HUD
							if steam.has_method("getPlayerAvatar"):
								steam.getPlayerAvatar(2, peer)          # and his avatar as the portrait (avatar_loaded)
								_ask_big_avatar(peer)                   # (and large: our window draws it over the portrait)
							if back:                          # (the keys he still holds: again, his window says them)
								steam.sendP2PPacket(peer, "HLD".to_ascii_buffer(), SEND_RELIABLE, CH_VIEW)
						_refresh()
				elif tag == "LDS":                         # the guest's window loads a map (_follow_mission): a few
					guest_load_t = clock                   # seconds frozen, not taken for a guest gone (_watch_guest)
				elif peer_ok and tag != "VHZ":
					udp_out.put_packet(data)               # guest input: the bridge validates and uses it
					if data.size() >= 4 and data[0] == 0x4B and data.decode_u16(1) == 0x39:
						jets_held = data[3] != 0             # (his jets: _watch_guest)
			elif tag == "PNO" and data.size() >= 11:
				ping_ms = int(Time.get_ticks_msec() - data.decode_u64(3))
			elif tag == "PNH" and data.size() >= 11:          # the host's ping (coop_rate.gd): answered at once
				var pnr := "PNR".to_ascii_buffer()
				pnr.append_array(data.slice(3, 11))
				steam.sendP2PPacket(peer, pnr, SEND_UNRELIABLE_NO_DELAY, CH_INPUT)
				sent += pnr.size()
			elif tag == "HLD":                               # the host took us back: what we hold, again
				_held_again()
			elif tag == "GHD" or tag == "GMK" or tag == "GCK" or tag == "GPN" or tag == "GPC" or tag == "GPW" or tag == "GLB" or tag == "SND" or tag == "GEQ" or tag == "MUS" or tag == "GTK":   # HUD, cockpit (GPN: the host's panels, watching him; GPC: his clock), lobby, the game's sounds and music, his drone / A.S.F., his task (GTK, coop_task.gd): to coop_hud.gd
				hud_out.put_packet(data)                   # HUD packet: to coop_hud.gd as it is (not zlib)
			elif tag == "HST" or tag == "TNB" or tag == "DBF" or tag == "SKP":   # where the host's game is, his TN+ coop build (coop_build.py), his debriefing (coop_debrief.py), the vote to skip his video (coop_skip.py):
				if tag == "HST" and data.size() >= 5:     # to host_state.gd (host_state.py)
					hst_t = clock
					if data.size() >= 16:                 # (and the mission his map follows: _follow_mission)
						host_mission = data.decode_u16(5)
						host_custom = data[15] & 2 != 0
					_hst_said(data[4])
				if hst_out == null:
					hst_out = PacketPeerUDP.new()
					hst_out.set_dest_address("127.0.0.1", hst_out_port)
				hst_out.put_packet(data)
			elif data.size() > 3 and tag == "MSN":           # the mission the host's VIEWER has (late between two
				msn_host = data.slice(3).get_string_from_ascii()   # missions: the one before), see _follow_mission
			elif tag == "WTH" and data.size() == 15:          # snow / rain (coop_guest.py weather)
				var wf := "WTHR".to_ascii_buffer()
				wf.append_array(data.slice(3))
				udp_out.put_packet(wf)
			elif tag == "LIV" and data.size() >= 7 and data.slice(3, 7).get_string_from_ascii() in LIV_TAGS:
				udp_out.put_packet(data.slice(3))          # the host's sky, waypoint, haze, bone lengths (coop_guest.py relay)
			elif tag == "FXS" and data.size() >= 5:           # what each 6/29 is (coop_guest.py fx29): jetpack, smoke
				var ff := "FX29".to_ascii_buffer()
				ff.append_array(data.slice(3))
				udp_out.put_packet(ff)
			elif tag == "BMS" and data.size() >= 5:           # the game's beams (coop_guest.py beams): as the bridge sends them
				var bf := "BEAM".to_ascii_buffer()
				bf.append_array(data.slice(3))
				udp_out.put_packet(bf)
			elif tag == "SBV" and data.size() >= 6:           # the host's side views while he watches (coop_guest.py subv)
				var sb2 := "SUBV".to_ascii_buffer()
				sb2.append_array(data.slice(3))
				udp_out.put_packet(sb2)
			elif tag == "BMX" and data.size() >= 5:           # the beams between two views (coop_guest.py extras)
				var bx := "BEAX".to_ascii_buffer()
				bx.append_array(data.slice(3))
				udp_out.put_packet(bx)
			elif tag == "PTS" and data.size() > 3:           # the shots' dust (coop_guest.py dust)
				var pb := data.slice(3).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
				if pb.size() >= 2:
					var pf := "PART".to_ascii_buffer()
					pf.append_array(pb)
					udp_out.put_packet(pf)
			elif tag == "ANM" or tag == "BLT" or tag == "TXL":   # effects' frames, the SIR's lightning, the ground's
				var fl: PackedByteArray = fx_relay.to_live(tag, data, clock)   # tiles (live/coop_fx_relay.py)
				if fl.size() > 0:
					udp_out.put_packet(fl)
			elif tag == "SMK" and data.size() > 3:           # smoke grenades' clouds (coop_guest.py smoke)
				var sb := data.slice(3).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
				if sb.size() > 0:
					var full := "SMKC".to_ascii_buffer()
					full.append_array(sb)
					udp_out.put_packet(full)               # to the viewer, as the bridge sends it
			elif tag == "VKF" or tag == "VDL" or tag == "VDP" or tag == "VDC":
				var full: PackedByteArray = view.feed(data)
				if full.size() > 0:
					if clock - last_view > 5.0:
						_log("views from the host: %s" % ("first" if last_view < 0 else "again after %.1f s" % (clock - last_view)))
					udp_out.put_packet(full)                   # the same packet as the local coop's
					last_view = clock
					if not _map_hold():                      # (the map they are shown on: _waiting)
						view_map = _map_loaded()
					var late: PackedByteArray = view.held()      # (a delta that came before this keyframe: after it)
					if late.size() > 0:
						udp_out.put_packet(late)
		n = steam.getAvailableP2PPacketSize(ch)
	if not pnr_got.is_empty():
		var hb: int = link.helds
		link.answers(clock, _ms(), pnr_got, frame_ms)
		if link.helds != hb and clock - held_log_t >= 10.0:
			held_log_t = clock
			_log("link: %d answers to our pings held by a window that stood still (%d ms frame here), not taken as a queue" % [
				link.helds - hb, int(frame_ms)])
		pnr_got = []


# host: our ping (his answer gives the round trip), Steam's send queue, the view rate his link carries (coop_rate.gd)
# told to the bridge when it changes and every 2 s
func _link_tick() -> void:
	pnh_t = clock
	var p := "PNH".to_ascii_buffer()
	p.resize(11)
	p.encode_u64(3, _ms())
	steam.sendP2PPacket(peer, p, SEND_UNRELIABLE_NO_DELAY, CH_VIEW)
	pnh_unanswered += 1
	var queued := 0
	if steam.has_method("getP2PSessionState"):
		var st = steam.getP2PSessionState(peer)
		if st is Dictionary:
			queued = int(st.get("bytes_queued_for_send", 0))
	var rb: int = link.rebases
	var ud: int = link.undone
	var hz: int = link.tick(clock, queued)
	if link.rebases != rb:
		_log("the link's own round trip learnt again: %d ms, no queue (a new route): views to the guest %d a second" % [
			int(link.base()), hz])
	elif link.undone != ud:
		_log("the link's own round trip back to %d ms (a queue of ours after all): views to the guest %d a second" % [
			int(link.base()), hz])
	if hz == rate_hz and clock - rate_told_t < 2.0:
		return
	if hz != rate_hz and rate_hz != 0 and clock - rate_log_t >= 5.0:
		rate_log_t = clock
		_log("views to the guest: %d a second (round trip %d ms, the link's own %d ms, Steam's queue %d KB)" % [
			hz, int(link.rtt), int(link.base()), queued / 1024])
	rate_hz = hz
	rate_told_t = clock
	var m := "VHZ".to_ascii_buffer()
	m.append(hz)
	udp_out.put_packet(m)


# host: the bridge's 'SKP' (live/coop_skip.py): the vote to skip the game's video, shown on his window too (made at the
# first 'SKP'; the bridge says a vote open only while a guest who votes is here, so alone the line never shows)
func _skip_seen(pk: PackedByteArray) -> void:
	if skip_line == null:
		skip_line = preload("res://scripts/coop_skip.gd").new()
		skip_line.host_side = true
		skip_line.v = get_parent()
		add_child(skip_line)
	skip_line.mate = peer_name
	skip_line.feed(pk)


func _drop(ch: int) -> void:
	var n: int = steam.getAvailableP2PPacketSize(ch)
	while n > 0:
		steam.readP2PPacket(n, ch)
		n = steam.getAvailableP2PPacketSize(ch)


# host: the guest left (or another one came, or he stopped answering): let go of his keys and fire, their releases will
# never arrive: W S A D, the jets (Space: a returning guest's new teammate went off on its jets) and both Shifts (Bound),
# and his Crouch (0x29: held to crouch with TN_COOP_CROUCH_HOLD=1, coop_crouch.py; not in HELD_KEYS, whose keys his
# window sends again when the host takes him back, which would toggle a crouch)
func _release_input() -> void:
	for sc in HELD_KEYS + [0x29]:
		udp_out.put_packet(PackedByteArray([0x4B, sc, 0, 0]))
	udp_out.put_packet(PackedByteArray([0x42, 1, 0]))
	udp_out.put_packet(PackedByteArray([80, 0, 0, 0, 0, 0]))
	jets_held = false
	jets_cut = false


# guest: what his window sends that he holds (a key of HELD_KEYS, his fire button), for _held_again
func _held_seen(pk: PackedByteArray) -> void:
	if pk.size() >= 4 and pk[0] == 0x4B and pk.decode_u16(1) in HELD_KEYS:
		if pk[3] != 0:
			held[pk.decode_u16(1)] = true
		else:
			held.erase(pk.decode_u16(1))
	elif pk.size() >= 3 and (pk[0] == 0x42 or pk[0] == 0x43) and pk[1] == 1:   # 'B' 1 his fire; 'C' 1 0 let go freed
		fire_held = pk[2] != 0 and pk[0] == 0x42


# guest: the host took him back ('HLD'): the keys he still holds, again (the host let them go when he went silent)
func _held_again() -> void:
	var names := []
	for sc in held:
		steam.sendP2PPacket(peer, PackedByteArray([0x4B, int(sc) & 0xFF, int(sc) >> 8, 1]), SEND_RELIABLE, CH_INPUT)
		names.append("%02X" % int(sc))
	if fire_held:
		steam.sendP2PPacket(peer, PackedByteArray([0x42, 1, 1]), SEND_RELIABLE, CH_INPUT)
		names.append("fire")
	_log("the host took us back: what we hold sent again (%s)" % (", ".join(names) if not names.is_empty() else "nothing"))


# Steam's overlay (and its invite dialog) doesn't open in Uplink: the host invites from a list of his online friends,
# the guest joins from a list of the friends who host one (their rich presence game is our lobby).
func _build_friends() -> void:
	var f := FileAccess.open(recent_file, FileAccess.READ)
	if f:
		var j = JSON.parse_string(f.get_as_text())
		if j is Dictionary:
			for k in j:
				recent[int(k)] = int(j[k])
	friends_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.07, 0.9)
	sb.border_color = Color(0.3, 0.55, 0.38)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	friends_panel.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	friends_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	friends_title = Label.new()
	friends_title.add_theme_font_size_override("font_size", 16)
	friends_title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
	friends_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(friends_title)
	friends_fold = Button.new()
	friends_fold.text = "–"
	friends_fold.focus_mode = Control.FOCUS_NONE
	friends_fold.tooltip_text = "Fold / unfold the list"
	friends_fold.pressed.connect(func():
		friends_folded = not friends_folded
		friends_fold.text = "+" if friends_folded else "–"
		if friends_search and friends_search.has_focus():
			friends_search.release_focus()
		friends_sig = ""
		_fill_friends())
	head.add_child(friends_fold)
	if host_mode:
		var close := Button.new()
		close.text = "×"
		close.focus_mode = Control.FOCUS_NONE
		close.tooltip_text = "Close the list (End, or the Invite a friend button brings it back)"
		close.pressed.connect(_hide_friends.bind(true))
		head.add_child(close)
	if host_mode:
		friends_search = LineEdit.new()
		friends_search.placeholder_text = "Search a friend...  (Esc: back to game)"
		friends_search.clear_button_enabled = true
		friends_search.text_changed.connect(func(_t): friends_sig = ""; _fill_friends())
		v.add_child(friends_search)
	friends_scroll = ScrollContainer.new()
	friends_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(friends_scroll)
	friends_box = VBoxContainer.new()
	friends_box.add_theme_constant_override("separation", 2)
	friends_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	friends_scroll.add_child(friends_box)
	friends_panel.visible = false
	if host_mode:
		friends_panel.custom_minimum_size = Vector2(320, 0)
		add_child(friends_panel)
		# its right edge 12 px from the screen's, growing to the left (with only a position it grew off the screen,
		# its fold and close buttons out of reach)
		friends_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
		friends_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		friends_panel.offset_top = 44
		friends_open = Button.new()
		friends_open.text = "Invite a friend"
		friends_open.focus_mode = Control.FOCUS_NONE
		friends_open.visible = false
		friends_open.pressed.connect(_hide_friends.bind(false))
		add_child(friends_open)
		friends_open.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
		friends_open.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		friends_open.offset_top = 44
	else:
		friends_panel.custom_minimum_size = Vector2(440, 0)
		wait_title.get_parent().add_child(friends_panel)


func _remember(id: int) -> void:
	# a friend invited or played with: first in the list next time (and Steam's "recently played with")
	if id == 0:
		return
	recent[id] = int(Time.get_unix_time_from_system())
	var f := FileAccess.open(recent_file, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(recent))
	if steam and steam.has_method("setPlayedWith"):
		steam.setPlayedWith(id)


func _fill_friends() -> void:
	if not friends_panel:
		return
	var want := steam != null and (lobby_id != 0 and not peer if host_mode else peer == 0 and version_msg == "")
	# host in a mission: the list does not open over the game by itself (it did when his guest left): its small
	# Invite a friend button instead, the list when he clicks it (or End)
	var folded := host_mode and _host_in_mission() and not friends_opened
	friends_panel.visible = want and not friends_hidden and not folded
	if friends_open:
		friends_open.visible = want and (friends_hidden or folded)
	if not want or friends_hidden or folded:
		return
	# [id, name, state, lobby, recent time]: friends hosting a game first, then recent ones, online, away
	var rows := []
	var online := 0
	if steam.has_method("getFriendCount"):
		for i in steam.getFriendCount(4):                 # k_EFriendFlagImmediate: the friends list
			var id: int = steam.getFriendByIndex(i, 4)
			var st: int = steam.getFriendPersonaState(id)
			if st == 0:                                   # offline
				continue
			online += 1
			var lobby := 0
			var g: Dictionary = steam.getFriendGamePlayed(id)
			if int(g.get("id", 0)) == APP_ID:
				lobby = int(g.get("lobby", 0))
			if host_mode or lobby != 0:
				rows.append([id, steam.getFriendPersonaName(id), st, lobby, int(recent.get(id, 0))])
	var q := friends_search.text.strip_edges().to_lower() if friends_search else ""
	if q != "":
		rows = rows.filter(func(r): return r[1].to_lower().contains(q))
	var rank := func(r) -> int:
		if r[3] != 0: return 0                            # hosting / in a coop lobby
		if r[4] != 0: return 1                            # recent
		return 2 if r[2] in [1, 5, 6] else 3 if r[2] == 2 else 4
	rows.sort_custom(func(a, b):
		var ra: int = rank.call(a)
		var rb: int = rank.call(b)
		if ra != rb: return ra < rb
		if ra == 1 and a[4] != b[4]: return a[4] > b[4]
		return a[1].nocasecmp_to(b[1]) < 0)
	var free := Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	var sig := str(rows) + str(invited.keys()) + str(free) + str(friends_folded) + q
	if sig == friends_sig:
		return
	friends_sig = sig
	if host_mode:
		var vp := get_parent()                               # (the key the player gave the freelook: viewer.gd look_key)
		var key: String = vp.look_key_name() if vp.has_method("look_key_name") else "Y"
		friends_title.text = "INVITE A FRIEND  (%d online)" % online + ("" if free else "   %s: free the mouse" % key)
	else:
		friends_title.text = "FRIENDS HOSTING A GAME"
	if friends_search:
		friends_search.visible = not friends_folded
	friends_scroll.visible = not friends_folded
	if friends_folded:
		return
	var keep := friends_scroll.scroll_vertical
	for c in friends_box.get_children():
		c.queue_free()
	if rows.is_empty():
		var l := Label.new()
		l.text = ("No friend online matches \"%s\"." % q if q != "" else "No friend online in Steam.") if host_mode else \
			"Nobody yet. Your friend clicks HOST A GAME,\nthen his name shows up here."
		l.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85))
		friends_box.add_child(l)
	var section := -1
	var heads := ["HOSTING A COOP GAME", "RECENT", "ONLINE", "BUSY", "AWAY"]
	for r in rows:
		var rk: int = rank.call(r)
		if host_mode and rk != section:
			section = rk
			var hl := Label.new()
			hl.text = heads[rk]
			hl.add_theme_font_size_override("font_size", 11)
			hl.add_theme_color_override("font_color", Color(0.5, 0.65, 0.58))
			friends_box.add_child(hl)
		var h := HBoxContainer.new()
		var dot := Label.new()
		dot.text = "●"
		dot.add_theme_color_override("font_color", Color(0.35, 1.0, 0.45) if r[2] in [1, 5, 6] else Color(0.95, 0.75, 0.3) if r[2] == 2 else Color(0.5, 0.6, 0.65))
		h.add_child(dot)
		var n := Label.new()
		n.text = r[1]
		n.tooltip_text = "%s (%s)" % [r[1], STATE_NAMES[clampi(r[2], 0, 6)]]
		n.mouse_filter = Control.MOUSE_FILTER_PASS
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.clip_text = true
		h.add_child(n)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		var id: int = r[0]
		if host_mode:
			var done: bool = invited.has(id) and clock - invited[id] < 60.0
			b.text = "Invited" if done else "Invite"
			b.disabled = done
			b.pressed.connect(func():
				steam.inviteUserToLobby(lobby_id, id)
				invited[id] = clock
				_remember(id)
				_log("invited %s" % steam.getFriendPersonaName(id))
				friends_sig = ""
				_fill_friends())
		else:
			var lobby: int = r[3]
			b.text = "JOIN"
			b.custom_minimum_size = Vector2(90, 0)
			b.pressed.connect(func():
				_remember(id)
				join_msg = ""
				_show("ONLINE", "joining %s..." % steam.getFriendPersonaName(id), warn_col)
				steam.joinLobby(lobby))
		h.add_child(b)
		friends_box.add_child(h)
	# as many rows as fit: the list scrolls past half the window's height. Measured on the rows just made (the old ones,
	# freed at the end of the frame, still counted: the box was a row short, then grew and the screen jumped, 13/12/2026;
	# the two lines of "Nobody yet" showed one, with a scroll bar)
	var tall := 4.0
	var sep := float(friends_box.get_theme_constant("separation"))
	for c in friends_box.get_children():
		if not c.is_queued_for_deletion():
			tall += maxf(c.get_combined_minimum_size().y, 24.0) + sep
	friends_scroll.custom_minimum_size = Vector2(0, minf(tall, get_viewport().get_visible_rect().size.y * 0.55))
	friends_scroll.set_deferred("scroll_vertical", keep)


func wants_keys() -> bool:
	# typing in the search or the chat: the keys are for it, not the game (viewer.gd asks)
	for c in [friends_search, chat_edit]:
		if c and c.is_visible_in_tree() and c.has_focus():
			return true
	return false


func owns_point(p: Vector2) -> bool:
	# a click here is for these buttons, not the game (viewer.gd asks before sending the mouse to the game)
	if _steam_owns(p):
		return true
	for c in [friends_panel, friends_open, lock_btn, chat_edit, link_box]:
		if c and c.is_visible_in_tree() and c.get_global_rect().has_point(p):
			return true
	return false


# out of the search or the chat (their keys are theirs while they have the focus, see wants_keys): Esc, Enter in the
# search, or a click anywhere else gives the game its keys back (a click in the view did not: the player was stuck)
func _input(event: InputEvent) -> void:
	if host_mode and friends_panel and event is InputEventKey and event.physical_keycode == KEY_END \
			and not (get_parent().get("binds") is Dictionary and get_parent().binds.has("END")):   # (a second bind on End: the game's)
		if event.pressed and not event.echo:              # End: the invite list hidden / shown (a key the game does not use)
			_hide_friends(friends_panel.visible)
		get_viewport().set_input_as_handled()
		return
	if not wants_keys():
		return
	var owner := get_viewport().gui_get_focus_owner()
	if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_ESCAPE or
			(owner == friends_search and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER])):
		get_viewport().gui_release_focus()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and not owns_point(event.position):
		get_viewport().gui_release_focus()


func _hide_friends(hide: bool) -> void:
	friends_hidden = hide
	friends_opened = not hide                            # (in a mission: opened by him, not folded to its button)
	if hide:
		get_viewport().gui_release_focus()
	friends_sig = ""
	_fill_friends()


func _on_lobby_created(result: int, id: int) -> void:
	if result != RESULT_OK:
		_log("lobby not created: Steam result %d" % result)
		link_err = "Could not open the game: " + str(LOBBY_RESULTS.get(result, "Steam refused (its code %d)" % result)) + "."
		_show("ONLINE · NO GAME OPEN", link_err, bad_col)
		_link_buttons(true)
		return
	link_err = ""
	_link_buttons(false)
	lobby_id = id
	steam.setLobbyJoinable(id, true)
	steam.setLobbyData(id, "game", "terra-nova-coop")
	steam.setLobbyData(id, "coop_version", COOP_VERSION)
	steam.setLobbyData(id, "uplink_version", uplink_version)
	steam.setRichPresence("connect", "+connect_lobby %d" % id)
	steam.setRichPresence("status", "Terra Nova coop: room for a second player")
	_refresh()


func _on_join_requested(id: int, _friend: int) -> void:
	if not host_mode:
		version_msg = ""
		join_msg = ""
		if lobby_id and lobby_id != id:
			steam.leaveLobby(lobby_id)
			if peer:
				steam.closeP2PSessionWithUser(peer)
			lobby_id = 0
			peer = 0
		_show("ONLINE", "joining the host's lobby...", warn_col)
		steam.joinLobby(id)


func _on_lobby_joined(id: int, _permissions: int, _locked: int, response: int) -> void:
	if host_mode:
		return
	if response != 1:                                       # k_EChatRoomEnterResponseSuccess
		_log("could not join lobby %d: Steam response %d" % [id, response])
		join_msg = "Could not join: " + str(JOIN_RESPONSES.get(response, "Steam refused (its code %d)" % response)) + "."
		_show("ONLINE · COULD NOT JOIN", join_msg, bad_col)
		return
	join_msg = ""
	var hv := str(steam.getLobbyData(id, "coop_version"))
	var hu := str(steam.getLobbyData(id, "uplink_version"))
	if hv != COOP_VERSION or not same_release(hu, uplink_version):
		steam.leaveLobby(id)
		peer = 0
		lobby_id = 0
		var hs := hv if hv != "" else "older"
		var theirs := release_name(hu, hv)
		version_msg = "Your friend is on %s, you on %s: both need the same version (the launcher's Settings > Updates). (host %s, you %s)" % [
			theirs, release_name(uplink_version, COOP_VERSION), hs, COOP_VERSION]
		_show("ONLINE · ANOTHER COOP VERSION", "friend is on %s (host %s, you %s)" % [theirs, hs, COOP_VERSION], bad_col)
		return
	version_msg = ""
	lobby_id = id
	peer = steam.getLobbyOwner(id)
	_link_reset()
	view = preload("res://scripts/coop_view.gd").new()     # nothing kept from another host
	_hello()                                                # opens the P2P session
	for n in get_parent().get_children():                   # the host's name now, his avatar when Steam has it
		if n.has_method("set_mate"):
			n.set_mate(steam.getFriendPersonaName(peer), null)
	face_for = 0                                            # (his face just cleared: the next one taken whatever its
	face_size = 0                                           # size, the same host's medium one too on joining again)
	if steam.has_method("getPlayerAvatar"):
		steam.getPlayerAvatar(2, peer)
		steam.getPlayerAvatar(2, steam.getSteamID())          # ours too: the lobby shows both players
		if AVATAR_RETRY:
			_ask_big_avatar(peer)                             # (and the host's large one, as he asks ours)
	_refresh()


func _hello() -> void:
	hello_t = clock
	# (+fx: we read ANM / BLT / TXL; +ch2: we read CH_BIG; only after a version: an older host takes the second word for it)
	steam.sendP2PPacket(peer, ("HELLO" + COOP_VERSION + (" " + uplink_version + " +fx +ch2" if uplink_version != "" else "")).to_ascii_buffer(), SEND_RELIABLE, CH_INPUT)


# guest: gamepad 0 through Godot, XInput signs (stick up = positive), at most 60 packets a second while it is used:
# 'P' + lx, ly, rx, ry (int8, -127..127) + fire (0 / 1); the host's coop_guest.py drops values older than 0.3 s
func _pad() -> void:
	if clock - pad_t < 1.0 / 60.0 or not (0 in Input.get_connected_joypads()) or OS.get_environment("TN_NO_PAD") == "1":
		return
	var lx := _axis(JOY_AXIS_LEFT_X, 1.0)
	var ly := _axis(JOY_AXIS_LEFT_Y, -1.0)                # Godot: up = negative
	var rx := _axis(JOY_AXIS_RIGHT_X, 1.0)
	var ry := _axis(JOY_AXIS_RIGHT_Y, -1.0)
	var fire := 0
	var pm: Node = get_parent().get("pad_map") if get_parent() else null
	if pm:                                                # his bindings and sticks (pad_map.gd; the jets: their key)
		var st: Array = pm.sticks()
		lx = st[0]
		ly = st[1]
		rx = st[2]
		ry = st[3]
		fire = pm.bits                                    # bit 0 fire, bit 1 jump, bit 2 lock target
	else:
		fire = 1 if Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.25 else 0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
			fire |= 2                                     # bit 1: jump
		if Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER):
			fire |= 4                                     # bit 2: lock target
		if Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > 0.25:
			fire |= 8                                     # bit 3: jump jets
	var used := lx != 0 or ly != 0 or rx != 0 or ry != 0 or fire != 0
	if not _pad_due(used):                               # idle pad: nothing to send (its last all-zero packets sent)
		return
	pad_live = used
	pad_t = clock
	var pk := PackedByteArray([80, 0, 0, 0, 0, fire])     # 'P'
	pk.encode_s8(1, lx)
	pk.encode_s8(2, ly)
	pk.encode_s8(3, rx)
	pk.encode_s8(4, ry)
	steam.sendP2PPacket(peer, pk, SEND_UNRELIABLE_NO_DELAY, CH_INPUT)
	sent += pk.size()


# a 'P' to send: the pad in use, or one of its PAD_ZEROS all-zero packets once it rests
func _pad_due(used: bool) -> bool:
	if used:
		pad_zeros = pad_zero_n
		return true
	if pad_zeros <= 0:
		return false
	pad_zeros -= 1
	return true


func _axis(a: JoyAxis, sign_: float) -> int:
	var v := Input.get_joy_axis(0, a) * sign_
	if absf(v) < PAD_DEAD:
		return 0
	return clampi(roundi(signf(v) * (absf(v) - PAD_DEAD) / (1.0 - PAD_DEAD) * 127.0), -127, 127)


# host: the guest's Steam avatar, 21 x 27 like the game's portraits (the bridge turns it into the game's colours)
func _on_avatar(id: int, size: int, data: PackedByteArray) -> void:
	if size <= 0 or data.size() != size * size * 4:
		return
	if not host_mode and id == steam.getSteamID():          # guest: ours, for the lobby (coop_lobby.gd)
		var me := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, data)
		for n in get_parent().get_children():
			if n.has_method("set_self"):
				n.set_self(steam.getPersonaName(), me)
		return
	if id != peer:
		return
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, data)
	if size >= BIG_AVATAR and id == big_avatar_for:
		big_avatar_got = true                               # (no more asks: _big_avatar_tick)
	if host_mode and get_parent() != null and get_parent().has_method("set_guest_face"):
		if id != face_for and get_parent().has_method("clear_guest_face"):
			get_parent().clear_guest_face()                 # (another guest: his face whatever its size, not the last one's)
		face_for = id
		get_parent().set_guest_face(img.duplicate())        # (smooth, over the game's portrait: viewer.gd)
	if host_mode:                                           # the menus have square pixels: 64 x 64 for the lobby's
		var sq := img.duplicate()                           # portrait on our outfitting screen (coop_lobby.py)
		sq.resize(64, 64, Image.INTERPOLATE_LANCZOS)
		sq.convert(Image.FORMAT_RGB8)
		udp_out.put_packet("Q".to_ascii_buffer() + sq.get_data())
	# the game's screen has half-height rows (320 x 400 shown 4:3): a portrait's 21 x 27 pixels show a wide band,
	# 1.73 wide for 1 high; the avatar's middle band, a little above the centre (faces)
	var h := int(size / 1.73)
	img = img.get_region(Rect2i(0, int((size - h) * 0.4), size, h))
	if not host_mode:                                       # guest: the host's face in our cockpit's COMM panel
		if id == face_for and size < face_size:
			return                                          # (the medium one after the large one: the large one kept)
		face_for = id
		face_size = size
		for n in get_parent().get_children():
			if n.has_method("set_mate"):
				n.set_mate(steam.getFriendPersonaName(peer), img)
		return
	img.resize(21, 27, Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGB8)
	udp_out.put_packet("A".to_ascii_buffer() + img.get_data())


# host: the guest's large avatar (184 x 184), the one our window draws smooth over his portrait (viewer.gd
# set_guest_face). Steam keeps a friend's large avatar only once asked: the first getPlayerAvatar(3) finds no picture
# yet (GetLargeFriendAvatar -1, GodotSteam emits nothing), Steam fetches it and says so later (AvatarImageLoaded_t:
# 'avatar_image_loaded'), which nothing here listened to. Only the medium one (64 x 64) came, blown up 2.6 times over
# the portrait at 2560 x 1440 ("too pixelated", 12/12/2026). Now: asked again when Steam has it, and again a few
# times meanwhile (an older GodotSteam without that signal). TN_COOP_AVATAR_RETRY=0: asked once, as before.
# Both ways since the review of 13/12/2026: the guest asks for the host's large one too (his COMM panel's face), and
# keeps it over a medium one that comes after. face_for: whose face we show (another guest or host: his, whatever its
# size; set_guest_face keeps the widest it got, and a new guest kept the last one's face until then).
var AVATAR_RETRY := OS.get_environment("TN_COOP_AVATAR_RETRY") != "0"
const BIG_AVATAR := 128              # (a picture this wide or more: the large one; Steam's are 184)
const BIG_AVATAR_TRIES := 4
const BIG_AVATAR_GAP := 2.0          # s between two asks
var big_avatar_for := 0              # host: the guest whose large avatar is wanted (0: none)
var big_avatar_got := false
var big_avatar_tries := 0
var big_avatar_next := 0.0
var face_for := 0                    # whose face we show (host: the guest's over his portrait; guest: the host's)
var face_size := 0                   # guest: the size of the host's face shown


func _ask_big_avatar(id: int) -> void:
	if steam == null or not steam.has_method("getPlayerAvatar"):
		return
	if id != big_avatar_for:
		big_avatar_for = id
		big_avatar_got = false
		big_avatar_tries = 0
	if big_avatar_got:
		steam.getPlayerAvatar(3, id)                     # (in Steam's cache: it comes at once)
		return
	big_avatar_tries += 1
	big_avatar_next = clock + BIG_AVATAR_GAP
	steam.getPlayerAvatar(3, id)


# Steam has fetched an avatar (avatar_id, avatar_index, width, height): the guest's large one asked again, now there
func _on_avatar_image(...args: Array) -> void:
	if args.size() < 3 or int(args[0]) != peer or peer == 0 or big_avatar_got:
		return
	if int(args[2]) >= BIG_AVATAR:
		steam.getPlayerAvatar(3, peer)


func _big_avatar_tick() -> void:
	if not AVATAR_RETRY or peer == 0 or big_avatar_for != peer or big_avatar_got:
		return
	if clock >= big_avatar_next and big_avatar_tries < BIG_AVATAR_TRIES:
		_ask_big_avatar(peer)


func _on_p2p_request(remote: int) -> void:
	if remote == peer or (host_mode and lobby_id and _in_lobby(remote)):
		steam.acceptP2PSessionWithUser(remote)


func _in_lobby(id: int) -> bool:
	for i in steam.getNumLobbyMembers(lobby_id):
		if steam.getLobbyMemberByIndex(lobby_id, i) == id:
			return true
	return false


func _on_lobby_update(lobby: int, changed: int, _maker: int, change: int) -> void:
	if not host_mode and peer and lobby == lobby_id and changed == peer and change & 30:   # host left / disconnected
		steam.leaveLobby(lobby_id)                          # (else Steam makes us the owner of an empty room)
		_log("the host %s (lobby change %d)" % ["left" if change & 2 else "was lost by Steam", change])
		peer = 0
		lobby_id = 0
		big_avatar_for = 0
		_link_reset()
		view = preload("res://scripts/coop_view.gd").new()
		_show("ONLINE", "the host left - waiting for an invite (or Join game from your friends list)", warn_col)
		return
	if host_mode:
		var was := peer
		var was_name := peer_name
		var had := peer_ok or guest_gone                     # (he had a teammate: one who never got linked had none)
		peer = 0
		for i in steam.getNumLobbyMembers(lobby_id):
			var m: int = steam.getLobbyMemberByIndex(lobby_id, i)
			if m != steam.getSteamID():
				peer = m
		if peer != was:
			if was:
				steam.closeP2PSessionWithUser(was)
				_release_input()
				udp_out.put_packet("X".to_ascii_buffer())   # the bridge: his teammate back to the game's AI
				# (said on screen and in the log: only the status line changed, and the invite list came over the mission)
				var how := "left" if change & 2 else "was lost by Steam" if change & 4 else "was removed" if change & 24 else "is gone"
				_log("guest %s %s (lobby change %d)%s" % [was_name, how, change,
					": his keys released, his teammate back to the game's AI" if had else ", never linked"])
				_toast("%s %s%s" % [was_name if was_name != "" else "Your friend", how, ": his squadmate is back with the AI." if had else "."])
				if AVATAR_RETRY and get_parent() != null and get_parent().has_method("clear_guest_face"):
					get_parent().clear_guest_face()             # (the next guest's face, not the last one's kept)
				big_avatar_for = 0
			peer_hello = false
			peer_ok = false
			_link_reset()
			peer_fx = false
			peer_ch2 = false
			msn_sent = ""
			link.reset()
			rate_hz = 0
			if peer:
				# his session at once: a packet of his still on its way when he last left (an answer to our ping) made
				# Steam ask for a session we refused then, and it does not ask again: his HELLO waited behind it
				steam.acceptP2PSessionWithUser(peer)
	elif lobby_id and peer and not _in_lobby(peer):         # guest: the host left (quit, crash, Steam closed)
		steam.leaveLobby(lobby_id)
		steam.closeP2PSessionWithUser(peer)
		_log("the host left the lobby")
		lobby_id = 0
		peer = 0
		msn_want = ""
		_link_reset()
		_show("ONLINE", "the host left - waiting for an invite", warn_col)
		return
	_refresh()


func _on_chat(t: String) -> void:
	chat_edit.clear()
	chat_edit.release_focus()
	var vp := get_parent()
	if t.strip_edges() != "" and vp and vp.has_method("_play_send"):
		vp._play_send(("CHAT" + t.strip_edges()).to_utf8_buffer())


# host: the lobby state going to the guest (the bridge's 'GLB'): his column, ready, the chat, under the lock button
func _lobby_seen(pk: PackedByteArray) -> void:
	var j = JSON.parse_string(pk.slice(3).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return
	var show: bool = not bool(j.get("mission", false))
	lobby_heard = true
	lobby_mission = not show                             # (the lock button belongs to the outfitting screen only:
	_lobby_controls()                                    # it stayed at the top left all through the mission)
	if not show:
		lobby_label.text = ""
		return
	if int(j.get("squad", 0)) != lobby_squad:
		lobby_squad = int(j.get("squad", 0))
		_paint_lock()
	var t := lobby_line(j)
	lobby_label.add_theme_color_override("font_color", warn_col if guest_not_ready(j) else Color.WHITE)
	var who: String = steam.getFriendPersonaName(peer) if steam and peer else "Player 2"
	var refused := int(j.get("refused", 0))
	if lobby_refused >= 0 and refused > lobby_refused:  # (his Outfit Complete just refused: said where he looks)
		_toast(refused_text(j, who))
	lobby_refused = refused
	for c in j.get("chat", []).slice(-8):
		t += "
%s: %s" % ["You" if c[1] == "host" else who, c[2]]
	lobby_label.text = t


# host: the guest's line under the lock button. Not READY on the outfitting screen: Outfit Complete waits for him (the
# bridge keeps the host's click on it from the game while the guest is not READY: coop_lobby.py start_hold, 'hold')
static func lobby_line(j: Dictionary) -> String:
	var col := int(j.get("col", 0))
	if int(j.get("squad", 0)) == 1:
		return "Player 2: no column (one-man mission), he follows you"
	if guest_not_ready(j):
		if not guard_on(j):                  # (TN_COOP_READY_GUARD=0, versus: the host may start, warned as before)
			return "Player 2: column %d  ·  GUEST NOT READY (Outfit Complete takes him as he is)" % (col + 1)
		if str(j.get("hold", "")) == "column":
			return "Player 2: no column yet  ·  NOT READY: Outfit Complete waits for him to take one and press READY"
		return "Player 2: column %d  ·  NOT READY: Outfit Complete waits for him to press READY" % (col + 1)
	return "Player 2: " + ("column %d%s" % [col + 1, "  ·  READY" if j.get("ready", false) else "  ·  choosing"] if col else "no column yet")


# host: Outfit Complete is held for the guest now (the bridge's 'hold': "ready" or "column"). The guard off (the
# state's 'guard' false: TN_COOP_READY_GUARD=0, versus; or a bridge with no 'hold' at all): the warning as before,
# his column and not READY
static func guest_not_ready(j: Dictionary) -> bool:
	if not bool(j.get("outfit", false)) or bool(j.get("mission", false)):
		return false
	if not guard_on(j):
		return int(j.get("col", 0)) > 0 and not bool(j.get("ready", false))
	return str(j.get("hold", "")) != ""


static func guard_on(j: Dictionary) -> bool:
	return bool(j.get("guard", j.has("hold")))


# host: the toast when his Outfit Complete was refused; his next press within 3 s starts without the guest (the
# bridge's override, coop_lobby.py OVERRIDE_S: a guest away from his keyboard never holds him for good)
static func refused_text(j: Dictionary, who: String) -> String:
	var again := ". Click again to start without him."
	if str(j.get("hold", "")) == "column":
		return "Waiting for %s to take a column and press READY%s" % [who, again]
	return "Waiting for %s to press READY%s" % [who, again]


static func lock_text(locked: bool, squad: int) -> String:
	if squad == 1:
		return "Guest column: none (one-man mission)"
	return "Guest column: " + ("locked" if locked else "unlocked")


func _toggle_lock() -> void:
	if lobby_squad == 1:
		return                                           # (no column of his in a one-man mission)
	guest_locked = not guest_locked
	var vp := get_parent()
	if vp and vp.has_method("_play_send"):
		vp._play_send(("LOCK1" if guest_locked else "LOCK0").to_ascii_buffer())   # to the bridge (live_bridge.py)
	_paint_lock()


func _paint_lock() -> void:
	lock_btn.text = lock_text(guest_locked, lobby_squad)
	lock_btn.modulate = warn_col if guest_locked and lobby_squad != 1 else Color.WHITE
	lock_btn.disabled = lobby_squad == 1


func _refresh() -> void:
	if not steam:
		return
	if host_mode:
		label.visible = not host_video or not peer_ok      # (as _lobby_controls: a link that went wrong meanwhile shows)
		if not lobby_id:
			return
		if peer and peer_ok:
			_show("ONLINE · GUEST CONNECTED", "%s   %s%s" % [steam.getFriendPersonaName(peer), rate, _ping_text()], ok_col)
		elif peer and guest_gone:
			_show("ONLINE · GUEST NOT ANSWERING", "%s: nothing from him for %d s, his squadmate is back with the AI" % [
				peer_name, int(clock - rx_t)], warn_col)
		elif peer and link_err != "":
			_show("ONLINE · CONNECTION FAILED", "Could not connect to %s (firewall or network): %s" % [peer_name, link_err], bad_col)
		elif peer and peer_hello:
			_show("ONLINE · GUEST HAS ANOTHER VERSION", "Your friend is on %s, you on %s: both need the same version (%s, yours: %s)" % [
				peer_release, release_name(uplink_version, COOP_VERSION), steam.getFriendPersonaName(peer), COOP_VERSION], warn_col)
		elif peer:
			_show("ONLINE · GUEST JOINING", steam.getFriendPersonaName(peer), warn_col)
		else:
			_show("ONLINE · CONNECTABLE", "invite a friend: the button on the right" if _host_in_mission() and not friends_opened
				else "invite a friend from the list on the right", ok_col)
	elif peer and link_err != "":
		_show("ONLINE · CONNECTION FAILED", "Could not connect to %s (firewall or network): %s" % [peer_name, link_err], bad_col)
	elif peer and _link_lost():
		_show("ONLINE · LINK LOST", "nothing from %s for %d s" % [peer_name, int(clock - rx_t)], bad_col)
	elif peer:
		_show("ONLINE · CONNECTED TO HOST", "%s   %s%s" % [steam.getFriendPersonaName(peer), rate, _ping_text()],
			ok_col if ping_ms < 150 else warn_col)


func _waiting() -> void:
	var held := steam != null and peer != 0 and clock - last_view < 2.0 and (_map_hold() or _hud_waits())
	var live := steam != null and peer != 0 and clock - last_view < 2.0 and not held
	var trouble := steam != null and peer != 0 and (link_err != "" or _link_lost())
	if held != hold_on:                                  # (said once each way in the log)
		hold_on = held
		_log("the host's views %s (map here %s, his mission %s)" % ["held behind the waiting screen" if held else "shown",
			_map_loaded(), map_target()])
	wait_panel.visible = not live
	if link_box:
		link_box.visible = trouble and not live
	if live:
		return
	var dots := ".".repeat(1 + int(clock * 2.0) % 3)
	wait_text.add_theme_color_override("font_color", bad_col if (version_msg != "" or join_msg != "") and peer == 0 or trouble
		else Color(0.8, 0.85, 0.9))
	if steam == null:
		wait_text.text = "Steam: %s\n%s" % [steam_err, _steam_hint()]
	elif peer == 0 and version_msg != "":
		wait_text.text = version_msg
	elif peer == 0 and join_msg != "":
		wait_text.text = join_msg + "\nClick JOIN next to a friend below, or accept a Steam invite."
	elif peer == 0:
		wait_text.text = "Waiting for a game%s\nClick JOIN next to your friend below, or accept his Steam invite." % dots
	elif link_err != "":
		wait_text.text = "Could not connect to %s (firewall or network).\n%s.\nA firewall or a router can block Steam's link between two PCs. Retry, or Leave." % [
			peer_name, link_err]
	elif _link_lost():
		wait_text.text = "The link with %s is lost: nothing from his PC for %d s.\nWaiting for it to come back%s  Retry, or Leave." % [
			peer_name, int(clock - rx_t), dots]
	elif held:
		wait_text.text = "Connected to %s.\nLoading the mission%s" % [steam.getFriendPersonaName(peer), dots]
	else:
		wait_text.text = "Connected to %s.\n%s%s\nYou will drive the teammate of your column (else the one nearest to the host): %s, mouse, left button to fire,\nor a gamepad (left stick move, right stick look, right trigger fire). F6: next teammate, F8: objectives." % [
			steam.getFriendPersonaName(peer), "The host is in a mission: his view is on its way" if host_game == 9 or host_game == 10
			else "Waiting for the host to start a mission", dots, _move_keys_text()]


func _draw_marker() -> void:
	var cam := get_viewport().get_camera_3d()
	if not (host_mode and peer_ok) or clock - guest_seen > 1.0 or guest_pos == Vector3.ZERO or cam == null:
		return
	var vp := get_parent()
	var n: Node3D = vp._live_node(guest_ent) if guest_ent > 0 and vp != null and vp.has_method("_live_node") else null
	var top := (n.global_position if n != null and is_instance_valid(n) and n.visible else guest_pos) + Vector3(0, 0.72, 0)   # just over his head
	if cam.is_position_behind(top):
		return
	var font := ThemeDB.fallback_font
	# (not cam.unproject_position: wrong with the cockpit's frustum camera, see the viewer's _order_pixel)
	var c: Vector2 = vp._order_pixel(top) if vp != null and vp.has_method("_order_pixel") and vp.get("camera") == cam else cam.unproject_position(top)
	# off the window: nothing to draw. (Nearly level with the camera's side plane, just past its near plane, his head
	# came out tens of thousands of pixels away: Godot's triangulation of the name's little triangle then failed, in
	# float32, and wrote "Invalid polygon data" dozens of times a mission, 02/12/2026)
	if not c.is_finite() or not Rect2(Vector2.ZERO, marker.size).grow(MARKER_MARGIN).has_point(c):
		return
	var fs := int(clampf(marker.size.y * 0.028, 12.0, 26.0))
	var t := "%s  %dm" % [steam.getFriendPersonaName(peer), int(round(cam.global_position.distance_to(top) * 6.0))]   # the game's metres (its lock reads 51 m where 8.5 units)
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := c - Vector2(w / 2.0, 6.0)
	marker.draw_string_outline(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color.BLACK)
	marker.draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.45, 0.85, 1.0))
	marker.draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -2), c + Vector2(5, -2), c + Vector2(0, 5)]),
		Color(0.45, 0.85, 1.0))


func _ping_text() -> String:
	return "   ping %d ms" % ping_ms if ping_ms >= 0 else ""


func _log_open() -> void:
	DirAccess.make_dir_recursive_absolute(log_dir)
	var role := "guest" if "--coop-guest" in OS.get_cmdline_user_args() else "host"
	var path := log_dir.path_join("%s_%s.log" % [role, Time.get_datetime_string_from_system().replace(":", "-")])
	log_f = FileAccess.open(path, FileAccess.WRITE)
	_log("Terra Nova Uplink coop %s, version %s, %s" % [role, COOP_VERSION, OS.get_name()])
	_log("log file: %s" % ProjectSettings.globalize_path(path))


func _log(msg: String) -> void:
	var line := "[%s] %s" % [Time.get_time_string_from_system(), msg]
	print("coop: ", line)
	if log_f:
		log_f.store_line(line)
		log_f.flush()


# the status line's rate: n bytes over secs seconds. Under 1 KB/s in B/s, under 10 KB/s with one decimal (the guest's
# upload, his keys and mouse, is a few hundred bytes a second: "0 KB/s out" it read with a whole number of KB)
static func rate_text(n: int, secs: float) -> String:
	var bps := float(n) / maxf(secs, 0.001)
	if bps < 1024.0:
		return "%d B/s" % roundi(bps)
	if bps < 10240.0:
		return "%.1f KB/s" % (bps / 1024.0)
	return "%d KB/s" % roundi(bps / 1024.0)


# "2.8.0-beta.1" -> "Uplink 2.8 beta"; no version said: the release of that coop protocol ("Uplink 2.7"), or "another Uplink"
static func release_name(v: String, coop: String) -> String:
	var m := RegEx.create_from_string("^(\\d+)\\.(\\d+)(?:\\.(\\d+))?(?:-([0-9A-Za-z]+))?").search(v)
	if m:
		var patch := m.get_string(3)
		return "Uplink %s.%s%s%s" % [m.get_string(1), m.get_string(2), ("." + patch) if patch != "" and patch != "0" else "",
			(" " + m.get_string(4)) if m.get_string(4) != "" else ""]
	if COOP_RELEASES.has(coop):
		return "Uplink " + COOP_RELEASES[coop]
	return "another Uplink (coop %s)" % coop if coop != "" else "an older Uplink"


# the same release: same major and minor (2.8.0-beta.1 and 2.8.0 play together, 2.7 and 2.8 do not); a side that does
# not say its version is judged by the coop protocol alone
static func same_release(a: String, b: String) -> bool:
	if a == "" or b == "":
		return true
	var ra := RegEx.create_from_string("^(\\d+)\\.(\\d+)")
	var ma := ra.search(a)
	var mb := ra.search(b)
	if not ma or not mb:
		return a == b
	return ma.get_string(1) == mb.get_string(1) and ma.get_string(2) == mb.get_string(2)


func _show(t: String, d: String, c: Color) -> void:
	if label and not label.text.begins_with("● " + t):
		_log("%s  %s" % [t, d])
	label.text = "● " + t + ("\n   " + d if d != "" else "")
	var cv := preload("res://scripts/colour_vision.gd")   # (colour-blind mode: its own fine / warning / bad colours)
	label.add_theme_color_override("font_color", cv.led(0, c) if c == ok_col else (cv.led(1, c) if c == warn_col else (cv.led(2, c) if c == bad_col else c)))
	if tnp_label:
		_below_status()                                  # (the status has two lines, or three: the TN+ coop line under it)


# ---------------------------------------------------------------- the link (see link_fail_s)
var link_was_lost := false            # guest: _link_lost() at the last look (said once in the log each way)


# a packet from the other player: the link works (said again if it had been called failed)
# our ms for our pings' stamps and their answers (coop_rate.gd)
func _ms() -> int:
	return ms_clock if ms_clock >= 0 else Time.get_ticks_msec()


func _heard() -> void:
	if heard_t == -1.0:                                  # (guest: the first packet since the join, _follow_mission)
		heard_t = clock
	rx_t = clock
	pnh_unanswered = 0
	if link_err != "" and lobby_id != 0:
		_log("the link with %s works" % peer_name)
		link_err = ""
		peer_t = clock                                   # (his HELLO may come a frame later: not "failed" again)
		_link_buttons(false)
		_refresh()


# a new peer, a Retry, a peer gone: the watch starts again
func _link_reset() -> void:
	peer_t = clock
	rx_t = -100.0
	link_err = ""
	guest_gone = false
	guest_load_t = -100.0                              # (an LDS of the last link is not this one's)
	link_was_lost = false
	peer_name = steam.getFriendPersonaName(peer) if steam and peer else ""
	if not host_mode:
		host_game = -1
		host_mission = 0                                 # (another host: his mission said again, _follow_mission)
		host_custom = false
		msn_host = ""
		msn_want = ""                                    # (a map asked of the last host, even one that failed: asked
		msn_want_t = -100.0                              # again; the last views' map, not this host's)
		view_map = ""
		hold_said = ""
		msn_stale = ""
		mission_in_t = -100.0
		msn_retry_t = -100.0
		msn_tries = 0
		heard_t = -1.0                                   # (his 'HST' waited for before anything is followed)
		hst_t = -100.0
		msn_trust = false
		msn_checked = false
		msn_diff_t = -100.0
		msn_diff_m = ""
		msn_in = ""
		old_prev = ""
		old_prev_lobby = false
		old_next = ""
		sum_said = ""
	friends_t = -100.0                                  # (the invite / join list as it now is, at the next frame)
	_link_buttons(false)


# guest: the link was up (something came) and nothing since link_lost_s
func _link_lost() -> bool:
	return not host_mode and peer != 0 and rx_t >= peer_t and clock - rx_t > link_lost_s


func _host_in_mission() -> bool:
	return host_game == 9 or host_game == 10              # MISSION_ON, PAUSED (host_state.py)


# ---------------------------------------------------------------- guest: the host's mission's map (coop_mission_pick.gd)
# the mission file the host's game is on, as his map follows it ("" none known); coop_hud.gd tags his cockpit's
# palette with it
func map_target() -> String:
	if host_mode:
		return ""
	if msn_trust and _host_in_mission():                     # ('HST' and 'MSN' disagreed in this mission: _msn_check;
		var m := msn_host.strip_edges().to_upper()           # 'MSN' as it is now, not as it was when trusted)
		if m != "" and m != FLAT_MAP:
			return m
	var lf := _lobby_file()
	return MissionPick.target(host_game, host_mission, host_custom, lf, msn_host, msn_stale)


# the key of the mission the host's game is on, for coop_hud.gd (a change: the last mission's HUD dropped, even with no
# time out of a mission seen: the link lost across a mission change, a rejoin); "" not known
func mission_key() -> String:
	if host_mode or not (host_game in MissionPick.NUMBER_STATES):
		return ""
	if host_custom:                                          # (with the lobby's stamp of the file when it says one: two
		var lf := _lobby_file().strip_edges().to_upper()     # generated missions on the same file told apart; a key
		if lf == "":                                         # without it is the same as one with it, coop_hud.gd
			return ""                                        # same_mission)
		var s := _lobby_sum()
		return "c:" + lf + ("#" + s if s != "" else "")
	return "%d" % host_mission if host_mission > 0 else ""


# the lobby's mission file ("msnfile", coop_lobby.py; "" none)
func _lobby_file() -> String:
	return str(_lobby_st().get("msnfile", ""))


# the lobby's content stamp of the host's mission file ("msnsum", coop_lobby.py: its MD5; "" none, an older host)
func _lobby_sum() -> String:
	return str(_lobby_st().get("msnsum", "")).to_lower()


func _lobby_st() -> Dictionary:
	var vp := get_parent()
	for n in (vp.get_children() if vp else []):
		var l = n.get("lobby")
		if l is Object and "st" in l:
			return l.st if l.st is Dictionary else {}
	return {}


# the guest's own file of a mission of the viewer's list: its MD5 ("" not there)
func _own_sum(f: String) -> String:
	var vp := get_parent()
	if vp == null or not ("missions" in vp):
		return ""
	for m in vp.missions:
		var p := str(m.get("file", ""))
		if p.get_file().to_upper() == f.to_upper() and f != "":
			return FileAccess.get_md5(p) if FileAccess.file_exists(p) else ""
	return ""


# the mission file the viewer has loaded ("" none)
func _map_loaded() -> String:
	var vp := get_parent()
	if vp == null or not ("current" in vp) or vp.current.is_empty():
		return ""
	return str(vp.current["entry"]["file"]).get_file().to_upper()


# the host's mission's map asked of the viewer once (again if another map came in its place later): ahead, while the
# host is still in his base, briefing or Mission Outfitting; never the one before ('MSN' late, see coop_mission_pick.gd)
func _follow_mission() -> void:
	var vp := get_parent()
	# (after a join or a link back: his 'HST' first, HST_GATE_S at most; an older host sends none. His lobby's state
	# and 'MSN' alone, before it, made a first load of the wrong map, then the right one)
	if heard_t == -1.0 or (clock - heard_t < HST_GATE_S and hst_t < heard_t):
		return
	_msn_check()
	if msn_stale != "" and _host_in_mission():
		var ms := msn_host.strip_edges().to_upper()
		if ms != "" and ms != msn_stale.to_upper():
			msn_stale = ""                               # (his window moved on: its 'MSN' its own from now)
		elif clock - mission_in_t >= MissionPick.STALE_MAX and _map_loaded() == msn_stale.to_upper():
			msn_stale = ""                               # (a generated mission on the same file as the last, loaded
			                                             # here already: named, nothing loaded by it. Not on time alone:
			                                             # a window later than STALE_MAX loaded the last map again)
	if old_prev != "" and msn_host.strip_edges().to_upper() == old_next:
		old_prev = ""                                    # (an older host's window on the map asked: a later 'MSN' of
		                                                 # the one left is a real way back, a save of it loaded)
	var want := map_target()
	if vp == null or want == "" or not vp.has_method("_load_by_label"):
		return
	var cur := _map_loaded()
	if cur != loaded_file:                                   # (another map loaded here, ours or the lobby's: its stamp)
		loaded_file = cur
		loaded_sum = _own_sum(cur) if cur != "" and _lobby_sum() != "" else ""   # (only with a host that stamps)
	var sum := _lobby_sum() if want == _lobby_file().strip_edges().to_upper() else ""
	if cur == want:
		if msn_want == want:
			msn_want = ""                                    # (there: asked again only if another map comes in its place)
			msn_tries = 0
		_sum_check(vp, want, sum)
		return
	if host_game < 0 and want == old_prev and old_prev_lobby and want != _lobby_file().strip_edges().to_upper():
		return                                               # (an older host: never back to the map left, late 'MSN')
	if str(vp.get("load_pending")) == want:
		if msn_want != want:                                 # (the lobby's load on its way: the hold's clock from now,
			msn_want = want                                  # else a load of the lobby's that failed held his views
			msn_want_t = clock                               # for ever, coop_mission_pick.gd hold)
			msn_retry_t = clock
			msn_tries = 0
		return
	if msn_want == want:                                     # (asked: on its way, or it failed. Again RETRY_S apart,
		if msn_tries >= MissionPick.RETRY_MAX or clock - msn_retry_t < MissionPick.RETRY_S:   # RETRY_MAX times)
			return
		if _editor_waits(vp):                                # (the mission editor's unsaved-changes box: his answer
			msn_retry_t = clock                              # loads it, the box not opened again)
			return
		msn_tries += 1
		msn_retry_t = clock
		_log("map of the host's mission %s still not loaded here (%s): asked again (%d of %d)" % [
			want, cur if cur != "" else "none", msn_tries, MissionPick.RETRY_MAX])
		_load_ask(vp, want)
		return
	if "missions" in vp and not MissionPick.listed(vp.missions, want):
		if hold_said != want:
			hold_said = want
			_log("the host's mission %s is not in this game's files: his views on the map loaded here (%s)" % [want, cur])
			_toast(NOT_HERE_TEXT, true)
		return
	if host_game < 0:
		old_prev = cur                                       # (an older host: the map left, not followed back to)
		old_prev_lobby = want == _lobby_file().strip_edges().to_upper()
		old_next = want
	msn_want = want
	msn_want_t = clock
	msn_retry_t = clock
	msn_tries = 0
	_log("map of the host's mission %s asked (his game: state %d, mission %d%s; loaded here: %s)" % [
		want, host_game, host_mission, ", custom" if host_custom else "", cur if cur != "" else "none"])
	_load_ask(vp, want)


# the viewer's mission editor has unsaved changes: a load opens its "unsaved changes" box (mission_editor.gd allow_load)
# and waits for his answer, which loads it then
func _editor_waits(vp: Node) -> bool:
	var ed = vp.get("editor") if vp else null
	return ed is Object and bool(ed.get("dirty")) and ed.get("lg") != null


const NOT_HERE_TEXT := "This mission isn't in your game files: you see the host's view on another map."
const NOT_SAME_TEXT := "Your copy of this mission differs from the host's: the map may not match his view."


# a map loaded at his window's ask: the host told first (the load holds this window a second or more: HELLO and LDS
# just before, not taken for a guest gone, _watch_guest LOAD_GRACE_S)
func _load_ask(vp: Node, want: String) -> void:
	load_told()
	vp._load_by_label(want)


# the host told this window loads a map now (also the lobby's own load, coop_lobby.gd _mission_map)
func load_told() -> void:
	if not host_mode and steam != null and peer != 0:
		_hello()
		steam.sendP2PPacket(peer, "LDS".to_ascii_buffer(), SEND_RELIABLE, CH_INPUT)


# the map loaded here is the host's mission's by its name: by its content too, when the lobby says the host's file's
# stamp ("msnsum", coop_lobby.py). Another: said once; the file changed here since it was loaded and now the host's: again
func _sum_check(vp: Node, want: String, sum: String) -> void:
	if sum == "":
		return
	var key := want + "#" + sum
	if sum_said == key:
		return
	sum_said = key
	var own := _own_sum(want)
	if own != "" and own != sum:
		_log("the host's mission %s is another version than this game's (its stamp %s, here %s): his views on this one's map" % [
			want, sum, own])
		_toast(NOT_SAME_TEXT, true)
	elif own == sum and loaded_sum != "" and loaded_sum != own:
		_log("the host's mission %s: this game's file changed since it was loaded, now the host's: loaded again" % want)
		loaded_file = ""
		_load_ask(vp, want)


# once in a mission, STALE_MAX s in (his window's 'MSN' had time to name it): the 'HST' number and 'MSN' should name the
# same mission. Not, the same other one MSN_DIFF_S on (two of his 'MSN'): said, and 'MSN' followed (as it is, map_target)
# until it names the 'HST' number's. Never a window not on this mission yet: its late 'MSN' (msn_stale), the map it had
# as the mission began (msn_in: his viewer loads the mission's map only at the game's 'MIS', a slow load or the mission
# editor's unsaved-changes box can hold it there for longer), its start map (FLAT_MAP)
func _msn_check() -> void:
	if (msn_checked and not msn_trust) or not _host_in_mission() or clock - mission_in_t < MissionPick.STALE_MAX \
			or host_custom:
		return
	var by_no := MissionPick.target(host_game, host_mission, false, "", "", "")
	var m := msn_host.strip_edges().to_upper()
	if m == "" or by_no == "":
		return
	if m == by_no:
		if msn_trust:
			_log("the host's window now has mission %d's map (%s): his game's number followed again" % [host_mission, by_no])
		msn_trust = false
		msn_checked = true                                   # (the same: done for this mission)
		msn_diff_t = -100.0
		return
	if msn_trust:
		return
	if m == msn_stale.to_upper() or m == msn_in or m == FLAT_MAP:
		msn_diff_t = -100.0                                  # (his window not on this mission yet)
		return
	if msn_diff_t < mission_in_t or m != msn_diff_m:         # (another: the same one MSN_DIFF_S later)
		msn_diff_t = clock
		msn_diff_m = m
		return
	if clock - msn_diff_t < MSN_DIFF_S:
		return
	msn_checked = true
	msn_trust = true
	_log("the host's game says mission %d (%s) but his window has %s loaded: his window's followed" % [host_mission, by_no, m])


# guest: the host's game's state from his 'HST'; out of a mission, the 'MSN' his window says then kept (late, it still
# names that mission in the next one's first seconds: coop_mission_pick.gd stale), and when he is back in one
func _hst_said(st: int) -> void:
	var was_in := _host_in_mission()
	var was := host_game
	host_game = st
	if was_in and not _host_in_mission():
		msn_stale = msn_host
		msn_trust = false                                # (the next mission's 'HST' and 'MSN' checked again: _msn_check)
		msn_checked = false
		msn_diff_t = -100.0
	elif _host_in_mission() and not was_in:
		mission_in_t = clock
		msn_in = msn_host.strip_edges().to_upper()
		if hold_said != "" and hold_said == map_target():   # (said as his base named it: again as it starts)
			_toast(NOT_HERE_TEXT, true)
	if st != was and (st == MissionPick.BASE or st == MissionPick.LAUNCH) and msn_want != "" and msn_want != _map_loaded() \
			and not _editor_waits(get_parent()):             # (his editor's box up: his answer loads it, not asked again)
		_log("map %s asked and still not loaded here: asked again from his %s" % [msn_want, "base" if st == MissionPick.BASE else "launch"])
		msn_want = ""                                    # (a load that failed: asked again, _follow_mission)
		msn_tries = 0


# the host's views kept behind the waiting screen: the map here is not his mission's yet, or a newer one came after
# the last views (coop_mission_pick.gd hold)
func _map_hold() -> bool:
	if host_mode:
		return false
	var vp := get_parent()
	var want := map_target()
	var loadable: bool = vp != null and "missions" in vp and MissionPick.listed(vp.missions, want)
	# (a generated mission's late 'MSN': its own on its way. During LAUNCH, its loading, as long as it lasts: host_state.py
	# ends it LOAD_HOLD s at most after the host's entity is in use; then STALE_MAX s from MISSION_ON at most)
	if want == "" and (host_game == MissionPick.LAUNCH or clock - mission_in_t < MissionPick.STALE_MAX) \
			and MissionPick.stale(host_game, host_custom, _lobby_file(), msn_host, msn_stale):
		return true
	return MissionPick.hold(want, _map_loaded(), loadable, clock - msn_want_t if msn_want == want else 0.0, host_game, view_map)


# his HUD waits for the new mission's own cockpit picture (coop_hud.gd ck_wait, a few seconds at most): the view with it
func _hud_waits() -> bool:
	var vp := get_parent()
	for n in (vp.get_children() if vp else []):
		if "ck_wait" in n:                               # (only once its 'GHD' came: CK_WAIT_S from then at most)
			return bool(n.ck_wait) and float(n.ck_wait_t) >= 0.0
	return false


# an 'HST' says the host's game plays a video: its frame (a newer bridge: u16 at 16, 0xFFFF none, 0xFFFE not known),
# or the launch (LAUNCH, 8: its video, then the mission loading). Not the main menu's own animation (HISPLASA, a Smacker
# video under the menu) nor a frame read in the menus, the outfitting screen or a mission (2, 3, 7, 9, 10): as the
# guest's coop_movie.gd host() (the host's panel stays up while he waits on the menu for the guest)
static func hst_video(pk: PackedByteArray) -> bool:
	if pk.size() >= 5 and pk[4] == 8:
		return true
	if pk.size() < 18 or pk[4] in [2, 3, 7, 9, 10] or pk.slice(7, 15).get_string_from_ascii().strip_edges() == "HISPLASA":
		return false
	return pk.decode_u16(16) < 0xFFFE


# hst_video with what the packets before said (mem: this window's, hst_seen): a frame number that no longer moves is no
# video playing (v5.6 review, 14/12/2026: the host's video over, its player not cleared, the frame said stayed the last
# one, and the host's lobby controls stayed hidden): a frame >= 1 the same for HST_STILL s, frame 0 (held on its first
# frame) for HST_HELD s. LAUNCH (8) hidden as before, frozen frame or not (the launch's video over, the mission loading:
# host_state.py ends LAUNCH as the mission begins, or the briefing again, LAUNCH_MAX s at most)
const HST_STILL := 2.0
const HST_HELD := 6.0
var hst_seen := {}


static func hst_video_at(pk: PackedByteArray, mem: Dictionary, now: float) -> bool:
	var fr := pk.decode_u16(16) if pk.size() >= 18 else -1
	var key := (pk.slice(7, 15).get_string_from_ascii().strip_edges() if pk.size() >= 15 else "") + "/%d" % fr
	if key != str(mem.get("key", "")):
		mem["key"] = key
		mem["t"] = now
	if pk.size() >= 5 and pk[4] != 8 and fr >= 0 and fr < 0xFFFE and now - float(mem["t"]) >= (HST_STILL if fr >= 1 else HST_HELD):
		return false
	return hst_video(pk)


# host: the state of our own game, from the bridge's 'HST' (it goes to the guest when one is connected). Its videos:
# the lobby's controls, the chat and the status hidden meanwhile (they sat over the launch's video, 13/12/2026)
func _host_game(st: int, video := false) -> void:
	var was := _host_in_mission()
	host_game = st
	if video != host_video:
		host_video = video
		_lobby_controls()
	var over := over_mission
	if st == 11:                                         # AFTER: the mission's end, its death menu, the debriefing
		over_mission = true
	elif st != 4:                                        # (LOADING: the death goes through it, kept as it was)
		over_mission = false
	if over_mission != over:
		_lobby_controls()
	if _host_in_mission() != was:
		friends_opened = false                           # (each mission: the invite list folded to its button)
		friends_sig = ""
		_fill_friends()
		_refresh()


# host: the lobby's controls (the guest's column lock, his column and the lobby chat) are for the game's screens
# between missions: hidden in a mission (the bridge's lobby state) and while the game shows its own screens over a
# mission's end (HST): they sat over the death menu's Replay Mission button and owns_point() kept the clicks there;
# the lock button also under Retry / Steam's buttons (same place)
func _lobby_controls() -> void:
	var show := not lobby_mission and not over_mission and not host_video
	if label and host_mode:
		label.visible = not host_video or not peer_ok    # (the status: kept over a video when something is wrong)
	if chat_edit:
		if not show and chat_edit.has_focus():
			chat_edit.release_focus()
		chat_edit.visible = show and lobby_heard             # (the chat: once the bridge's lobby has spoken)
	if lobby_label:
		lobby_label.visible = show
	if lock_btn:
		lock_btn.visible = show and not (link_box != null and link_box.visible) and not (steam_box != null and steam_box.visible)
	_below_status()


# host: the bridge's word on our game's TN+ coop build ('TNB', live/coop_build.py), each look (5 s) and at once when it
# changes. Older than this Uplink expects: a line under the status, what is off and how to fix it (session 2 of
# 02/12/2026: the host ran an older build, it was only in the bridge's log). It also goes on to the guest like the
# rest (his notice: host_state.gd; an older guest drops it)
func _tnp_build(pk: PackedByteArray) -> void:
	var j = JSON.parse_string(pk.slice(3).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return
	var note: String = "" if bool(j.get("ok", true)) else str(j.get("host", ""))
	if note == tnp_note:
		return
	tnp_note = note
	_log("TN+ coop build: " + (note if note != "" else "as this Uplink expects"))
	if tnp_label == null:
		if note == "":
			return
		tnp_label = Label.new()
		tnp_label.add_theme_font_size_override("font_size", 15)
		tnp_label.add_theme_color_override("font_outline_color", Color.BLACK)
		tnp_label.add_theme_constant_override("outline_size", 4)
		tnp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tnp_label)
	tnp_label.add_theme_color_override("font_color", preload("res://scripts/colour_vision.gd").led(1, warn_col))   # (colour-blind mode)
	tnp_label.visible = note != ""
	_lobby_controls()


# host: the TN+ coop line right under the status line (two lines, three when OFFLINE), and what sits under the status
# (the column lock, Retry, Steam's buttons, the lobby's text and chat: their places in _ready, _link_buttons and
# _steam_buttons) moved down by its height while it shows
func _below_status() -> void:
	if not host_mode:
		return
	var dy := 0.0
	if tnp_label and tnp_label.visible:
		# (wrapped left of the invite list, 320 wide and its margins, 12 from the window's right edge; its own line breaks:
		# an autowrapped Label is measured before its width applies, it came out 2900 high for a moment)
		var t := "   " + wrap_words(tnp_note, clampf(get_viewport().get_visible_rect().size.x - 400.0, 360.0, 980.0),
			tnp_label.get_theme_font("font"), tnp_label.get_theme_font_size("font_size"), "\n   ")
		if tnp_label.text != t:
			tnp_label.text = t
		tnp_label.position = Vector2(12, label.position.y + label.get_combined_minimum_size().y)
		dy = tnp_label.get_combined_minimum_size().y + 4.0
	if lock_btn:
		lock_btn.position.y = 64 + dy
	if lobby_label:
		lobby_label.position.y = 100 + dy
	if chat_edit:
		chat_edit.position.y = 300 + dy
	if link_box:
		link_box.position.y = 64 + dy
	if steam_box:
		steam_box.position.y = 84 + dy


# guest: his move keys as his keyboard prints them (the waiting screen said "W/X/A/D", the game's own keys on a QWERTY,
# whatever his layout or his own keys): forward, back, turn left, turn right, from his key map (viewer.gd key_map, his
# launcher's Game keys: the key pressed -> the game's key for that command)
var move_keys_said := ""


func _move_keys_text() -> String:
	if move_keys_said == "":
		var vp := get_parent()
		var km: Dictionary = vp.key_map if vp and "key_map" in vp else {}
		var ctl = load("res://scripts/controls.gd").new()
		var names := []
		for sc in move_keys(km):
			names.append(ctl.name_of([sc, 0]) if sc else "-")
		move_keys_said = "%s / %s forward / back, %s / %s turn" % names
	return move_keys_said


# the keys of forward, back, turn left, turn right (the game's 11, 2D, 1E, 20) in a key map (pressed -> the game's key;
# 0: that key does nothing): the key moved onto each, else the game's own if it was not moved away (0: none)
static func move_keys(km: Dictionary) -> Array:
	var out := []
	for cmd in [0x11, 0x2D, 0x1E, 0x20]:
		var k: int = cmd if not km.has(cmd) or int(km[cmd]) == cmd else 0
		if k == 0:
			var ks := km.keys()
			ks.sort()
			for sc in ks:
				if int(km[sc]) == cmd:
					k = int(sc)
					break
		out.append(k)
	return out


# t's words in lines of at most w pixels in that font and size, joined by sep (host_state.gd's notice too)
static func wrap_words(t: String, w: float, f: Font, fs: int, sep := "\n") -> String:
	var lines := PackedStringArray()
	var line := ""
	for word in t.split(" ", false):
		var longer: String = word if line == "" else line + " " + word
		if line != "" and f.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			lines.append(line)
			line = word
		else:
			line = longer
	lines.append(line)
	return sep.join(lines)


# host: the guest's link, each frame
func _watch_guest() -> void:
	if not peer or not lobby_id:
		return
	# his jets on and his window silent: his jets let go sooner (if he answered our pings until he went silent and
	# enough of them since went unanswered), his suit still his until guest_drop_s
	if peer_ok and jets_held and not jets_cut and link.fast_t >= rx_t - 1.0 and pnh_unanswered >= JETS_PINGS \
			and clock - rx_t > jets_drop_s:
		jets_cut = true
		udp_out.put_packet(PackedByteArray([0x4B, 0x39, 0, 0]))   # (Space up for the bridge)
		_log("guest %s not answering with his jets on (nothing for %.1f s): his jets let go" % [peer_name, clock - rx_t])
	if peer_ok and clock - rx_t > guest_drop_s + (LOAD_GRACE_S if rx_t - guest_load_t < 1.0 else 0.0):
		# (his last word was "I load a map", LDS: his window frozen by the load a while, LOAD_GRACE_S more)
		# his window frozen, his network cut or his PC gone while he is still in the lobby: let go as one who left;
		# his HELLO (every 2 s while his window runs) takes him back
		guest_gone = true
		peer_ok = false
		peer_hello = false
		_release_input()
		udp_out.put_packet("X".to_ascii_buffer())       # the bridge: his teammate back to the game's AI
		_log("guest %s not answering (nothing for %.1f s): his keys released, his teammate back to the game's AI" % [
			peer_name, clock - rx_t])
		_toast("%s is not answering: his squadmate is back with the AI." % peer_name)
		_refresh()
	elif not peer_hello and not guest_gone and link_err == "" and clock - peer_t > link_fail_s:
		link_err = "no answer from his PC in %d s" % int(link_fail_s)
		_log("no link with guest %s after %.0f s (%s)" % [peer_name, clock - peer_t, "nothing came" if rx_t < peer_t else "no HELLO"])
		_link_buttons(true)
		_refresh()


# guest: the host's link, each frame
func _watch_host() -> void:
	if not peer:
		return
	if link_err == "" and rx_t < peer_t and clock - peer_t > link_fail_s:
		link_err = "no answer from his PC in %d s" % int(link_fail_s)
		_log("no link with the host %s after %.0f s: nothing came" % [peer_name, clock - peer_t])
		_link_buttons(true)
		_refresh()
	var lost := _link_lost()
	if lost != link_was_lost:
		link_was_lost = lost
		if not lost:
			heard_t = clock                              # (back: his game may be on another mission, a fresh 'HST'
			                                             # waited for before his map is followed, _follow_mission)
		_log("the link with the host %s: %s" % [peer_name, "lost (nothing for %.0f s)" % (clock - rx_t) if lost else "back"])
		_link_buttons(lost or link_err != "")
		_refresh()


# Steam: the P2P session with someone could not be made (old API: EP2PSessionError). A link that was up is called
# lost by the watches instead (the guest silent: let go after guest_drop_s; the host silent: "link lost")
func _on_p2p_fail(remote: int, err: int) -> void:
	_log("Steam: the link with %s failed (P2P session error %d)" % [steam.getFriendPersonaName(remote), err])
	if remote != peer or peer == 0 or (peer_hello if host_mode else rx_t >= peer_t):
		return
	link_err = str(P2P_ERRORS.get(err, "Steam: error %d" % err))
	_link_buttons(true)
	_refresh()


# Retry (and the guest's Leave): under the status line (host) or the waiting screen's text (guest)
func _link_buttons(on: bool) -> void:
	if link_box == null:
		if not on:
			return
		link_box = HBoxContainer.new()
		link_box.add_theme_constant_override("separation", 16)
		var buttons := [["Retry", _link_retry]]
		if not host_mode:
			buttons.append(["Leave", _link_leave])
		for b in buttons:
			var btn := Button.new()
			btn.text = b[0]
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size = Vector2(120, 40) if wait_panel else Vector2(100, 30)
			btn.add_theme_font_size_override("font_size", 18 if wait_panel else 15)
			btn.pressed.connect(b[1])
			link_box.add_child(btn)
		if wait_panel:
			link_box.alignment = BoxContainer.ALIGNMENT_CENTER
			wait_text.get_parent().add_child(link_box)
			wait_text.get_parent().move_child(link_box, wait_text.get_index() + 1)
		else:
			link_box.position = Vector2(12, 64)
			add_child(link_box)
	link_box.visible = on
	_lobby_controls()


func _link_retry() -> void:
	if host_mode and lobby_id == 0:                      # (no game open: Steam refused the lobby) open one again
		link_err = ""
		_link_buttons(false)
		_show("ONLINE", "%s - opening a friends-only lobby..." % steam.getPersonaName(), warn_col)
		steam.createLobby(LOBBY_FRIENDS_ONLY, 2)
		return
	if not peer:
		return
	_log("Retry: the link with %s made again" % peer_name)
	steam.closeP2PSessionWithUser(peer)                  # (Steam makes a new session at the next packet)
	_link_reset()
	if not host_mode:
		_hello()                                         # (and from this side at once)
	_refresh()


func _link_leave() -> void:
	_log("Leave: out of %s's game" % peer_name)
	if peer:
		steam.closeP2PSessionWithUser(peer)
	if lobby_id:
		steam.leaveLobby(lobby_id)
	lobby_id = 0
	peer = 0
	msn_want = ""
	_link_reset()
	view = preload("res://scripts/coop_view.gd").new()
	_show("ONLINE", "%s - waiting for an invite (or Join game from your friends list)" % steam.getPersonaName(), warn_col)
	friends_sig = ""
	_fill_friends()


# host: a few seconds' notice at the top of the window (the guest left, stopped answering, came back)
func _toast(text: String, guest_too := false) -> void:
	if not host_mode and not guest_too:                  # (the guest: only what his map follows says, guest_too)
		return
	if not is_inside_tree():                             # (the tests' node: no window)
		toast_t = clock
		toast_said = text
		return
	toast_said = text
	if toast == null:
		toast = Label.new()
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
		f.font_weight = 600
		toast.add_theme_font_override("font", f)
		toast.add_theme_color_override("font_color", Color(0.93, 0.95, 0.93))
		toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(toast)
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var k := clampf(vs.y / 1080.0, 0.75, 2.2)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.07, 0.07, 0.82)
	sb.set_corner_radius_all(roundi(8 * k))
	sb.border_color = preload("res://scripts/colour_vision.gd").led(1, warn_col)
	sb.border_width_left = maxi(2, roundi(3 * k))
	sb.border_width_right = sb.border_width_left
	sb.content_margin_left = 16 * k
	sb.content_margin_right = 16 * k
	sb.content_margin_top = 6 * k
	sb.content_margin_bottom = 7 * k
	toast.add_theme_stylebox_override("normal", sb)
	toast.add_theme_font_size_override("font_size", maxi(12, roundi(20 * k)))
	toast.text = text
	toast.visible = true
	toast.modulate.a = 1.0
	toast.reset_size()
	toast.size = toast.get_combined_minimum_size()
	toast.position = Vector2(roundf((vs.x - toast.size.x) * 0.5), roundf(vs.y * 0.12))
	toast_t = clock


# ---------------------------------------------------------------- Steam not there (yet)
# Steam closed, still starting, not logged in, or too old for this window ("No SteamUtils011"): OFFLINE with what to
# do, and Retry / Exit buttons (the window had no way out but the launcher's STOP). Steam is tried again every few
# seconds meanwhile: the launcher may have just started it. Test switch: TN_TEST_STEAM_FAILS=N (N:old for the "too
# old" error) fails the first N tries, then a fake Steam answers (a test never reaches the real one).
const STEAM_RETRY_S := 4.0
var steam_api: Object = null          # GodotSteam (or the fake), kept while steam is null (OFFLINE)
var steam_err := ""
var steam_old := false               # Steam answered too old for this window: update it
var steam_tries := 0
var steam_next := 0.0
var steam_box: HBoxContainer          # Retry, Exit


func _steam_start() -> void:
	steam_tries += 1
	var init := _steam_init()
	var st := int(init.get("status", 1))
	if st != 0:
		var verbal := str(init.get("verbal", "?"))
		# (EAPIInitResult 3 = version mismatch; "No SteamUtils011" and such: an interface this Steam doesn't have)
		_steam_offline(verbal, st == 3 or verbal.contains("SteamUtils") or verbal.contains("out of date") or verbal.contains("version"))
		return
	steam = steam_api
	if steam_tries > 1:
		_log("Steam up at try %d" % steam_tries)
	_steam_buttons(false)
	_steam_online()


func _steam_init() -> Dictionary:
	var test := OS.get_environment("TN_TEST_STEAM_FAILS")
	if test != "":
		if steam_tries <= int(test.get_slice(":", 0)):
			if test.ends_with(":old"):
				return {"status": 3, "verbal": "No SteamUtils011 (test)"}
			return {"status": 2, "verbal": "Cannot connect to Steam, client probably isn't running (test)"}
		if not (steam_api is RefCounted):                # (the fake is one, GodotSteam's singleton isn't)
			steam_api = load("res://scripts/fake_steam.gd").new()
	if steam_api == null:                                # (GodotSteam not loaded)
		return {"status": 1, "verbal": steam_err}
	return steam_api.steamInitEx(APP_ID, false)


func _steam_offline(err: String, old: bool) -> void:
	steam = null
	steam_err = err
	steam_old = old
	steam_next = clock + STEAM_RETRY_S
	_show("OFFLINE", "Steam: %s\n   %s" % [err, _steam_hint()], bad_col)
	_steam_buttons(true)


func _steam_hint() -> String:
	if steam_api == null:
		return "Uplink's Steam files are missing: install Uplink again."
	if steam_old:
		return "Update Steam: Steam menu > Check for Steam Client Updates, restart it, then Retry."
	return "Start Steam and log in, then Retry (it is tried again every few seconds)."


func _steam_tick() -> void:
	if steam_api != null and steam_box != null and steam_box.visible and clock >= steam_next:
		_steam_start()


func _steam_buttons(on: bool) -> void:
	if steam_box == null:
		if not on:
			return
		steam_box = HBoxContainer.new()
		steam_box.add_theme_constant_override("separation", 16)
		for b in [["Retry", _steam_retry], ["Exit", _steam_exit]]:
			var btn := Button.new()
			btn.text = b[0]
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size = Vector2(120, 40)
			btn.add_theme_font_size_override("font_size", 18)
			btn.pressed.connect(b[1])
			steam_box.add_child(btn)
		if wait_panel:                                   # guest: under the waiting screen's text
			steam_box.alignment = BoxContainer.ALIGNMENT_CENTER
			wait_text.get_parent().add_child(steam_box)
			wait_text.get_parent().move_child(steam_box, wait_text.get_index() + 1)
		else:                                            # host: under the OFFLINE line
			steam_box.position = Vector2(12, 84)
			add_child(steam_box)
	steam_box.visible = on
	_lobby_controls()


func _steam_retry() -> void:
	_show("STEAM...", "", warn_col)
	_steam_start()


func _steam_exit() -> void:
	var m: Node = get_parent().get("uplink_menu") if get_parent() else null
	if not host_mode and m and m.has_method("leave"):
		m.leave()                                        # (as the guest's Leave: his launcher then as after STOP)
	else:
		get_tree().quit()


func _steam_owns(p: Vector2) -> bool:
	# OFFLINE: its buttons, and for a guest the whole waiting screen (no game behind it to click)
	if steam_box == null or not steam_box.is_visible_in_tree():
		return false
	return wait_panel != null or steam_box.get_global_rect().has_point(p)

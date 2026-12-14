# Coop lobby on the game's Mission Outfitting screen (English exe): the guest takes a teammate's column (2 to 4),
# picks its pilot and loadout from his window, the host sees it at once on his screen and can lock the column.
# Found 20-21/10/2026 (TerraNovaCoop/re/NOTES.md, "Mission Outfitting screen"):
#   squad columns   0x391E50 + c * 0x32: +6 pilot id, +8 suit, +9..+0xC weapons (left 1, left 2, right 1, right 2;
#                   a two-slot weapon leaves 0 in the second), +0xD ASF
#   pilot rows      0x390348 + r * 494: +0 pilot id (name: RESGAME 0x16C), +5 specialty; id -> row: 0x391F4D + id
#   (code addresses below, 0x2B....: offsets in the exe image (en_img.bin), NOT run-time addresses for g.read: at run
#   time add 0x352A4 (measured on the French exe), e.g. its builder 0x2B6A80 is 0x2EBD24 in the frame of fail_box.py; data addresses are
#   run-time)
#   list            rows shown 0x43D2FC.., status byte 0x43E61D + row (0 available, 1 injured, 2 away; in a column:
#                   ready). Read in both exes (14/12/2026): a screen setup the game's scripts call (0x2B6BD8, the one that
#                   takes the mission note 0x428BF0; the outfitting screen's, not checked live) builds it
#                   (0x2B6A90): specialty 0 to 5, rows 1 to 12 of that specialty, in that order (row 0, the host's, never
#                   in it; row -> place 0x43D476 + row); the count is not kept anywhere: the game's pick list always
#                   shows 12 places (0x2B9A7D). Word 0x43D468 is NOT its count: the squad's size (0x2B6C74: 1 in
#                   mission 29, else byte 0x391F6E), the columns the game's status (0x2B6B24: "in squad" = in
#                   columns 1 to that size - 1, never past it) and setup look at. Before
#                   that setup the list is zeros: row 0 twelve times on the guest's window (13/12/2026)
#   mission items   suits 0x4412BC (count 0x35D0F2), weapons 0x4412BF (0x35D0F0), ASF 0x4412B0 (0x35D0F1; the
#                   first two, Demolition / Repair pack, come with the specialty), two-slot flag 0x395111 + w * 0x24
#   suit rules      RESMISS 0x6B4 (weapons) / 0x6B5 (ASF): high byte of word [id] = the suits allowed (bit = suit)
#   specs           weapon w: range word 0x39511E + w * 0x24 (x 6 m), shots word 0x39511A (shown when > 1), damage
#                   RESPTERM 0x5AB string 0x149 + w; suit s: speed 0x170 + s, visuals 0x174 + s, weapon slots
#                   0x178 + s, jets 0x17C + s, sensors words 0x395BEB / 0x395BE7 + s * 70
#   mission         number dword 0x359708 (its file MISSn.RES), name RESMISS 0x6AA string [n - 1], note 0x428BF0;
#                   a Random Scenario Builder mission (dword 0x35CD9C != 0) has no number: its file is RESCUSTM
#                   0x974 string 0x21 + byte 0x442F18 (FFLoadMission 0x244BE8), missaim.res, missice.res...
#   squad size      RESMISS 0x6A6 (1702): one byte per MISSn number, the player included (1: a one-man mission,
#                   MISS39 "Cold War", MISS14, MISS15, MISS37, the trainings). The guest was offered a column and
#                   READY in MISS39 (13/12/2026): the squad table's slot flags (+0) did not say those slots are off
#                   (left from the mission before?). The columns past that size are sent as off, never joined nor
#                   written. Slots 18 and 28 (EDITOR_SLOTS) have no mission file in the game, only the mission
#                   editor's (Uplink F6), which never writes this table: their byte (1) is not theirs, size not known
#   pilot locks     4 bytes 0x390320, one per column (0: free; column 0 always 1): the game sets it for a pilot the
#                   mission places itself (RESMISS 1703 value 5), draws his name red (0x2BB663) and refuses another
#                   pilot there (0x2B9A35). Mission 31 checks pilot 1 (B. ap Io) for its fuel dome (0x2706FE): the guest
#                   could put another there from his window (13/12/2026); refused now, 'fixed' sent per column.
#                   The table is the game's for one mission number (EN 0x2792D4, from the outfitting screen's setup
#                   0x279C00): byte 0x43E637 (FR 0x43E6E7) holds the number it was built for; another mission number
#                   there: cleared (0x27934E), column 0 set (0x27935F), the placed pilots set (0x2794F7; 0x279A79 sets
#                   them too, never clears). Until the next mission's screen is set up it is the last mission's: read
#                   only when that byte (signed, as the game compares it) is the mission number (locks_live), so a
#                   lock of the mission before never refuses a pilot once the number is the next one's. Between two
#                   screens (debriefing, briefing) the number alone can't tell a retry of the same mission (its locks
#                   current: the game does not build them again) from the next one with the number not yet moved on:
#                   read there as before v5.5 (a mission's red pilot is never replaced; a refusal there lasts until
#                   its outfitting screen is set up)
#   redraw          the screen's task [0x36F4B4] waits for event 0x101: posting 0x0B there (as 0x2E809C does)
#                   redraws every column, no click; the column the host clicked last: byte 0x35CF20
#   host's screen   the guest's name: resource 364's offset for his pilot pointed at a string of ours (the coop
#                   data page, 0x46C400); his face: RESBASE 215 (64 x 64 portraits, in memory while the screen is
#                   up) offset for his pilot pointed at a raw 64 x 64 picture written over two portraits no
#                   campaign pilot has (31, 32). Both put back when he leaves, the mission starts or the bridge ends.
import atexit, base64, hashlib, json, os, struct, time
SCAN_CACHE = os.environ.get('TN_COOP_SCAN_CACHE') != '0'
from game_addr import ga

SQUAD, SQUAD_N = ga(0x391E50), 0x32
ROWS, ROW_N, ID2ROW = ga(0x390348), 494, ga(0x391F4D)
LIST, LIST_COUNT, STATUS = ga(0x43D2FC), ga(0x43D468), ga(0x43E61D)   # (LIST_COUNT: the squad's size, see above)
LIST_MAX, LIST_SPECS = 12, 6           # the game's list: rows 1 to 12, specialties 0 to 5 (0x2B6A90)
SUITS, WEAPONS, ASFS = ga(0x4412BC), ga(0x4412BF), ga(0x4412B0)
N_SUITS, N_WEAPONS, N_ASF = ga(0x35D0F2), ga(0x35D0F0), ga(0x35D0F1)
TWO_SLOT, ASF_DEFAULT, ASF_OVERRIDE = ga(0x395111), ga(0x390328), ga(0x43D2F8)
W_TABLE, W_N = ga(0x395110), 0x24
SUIT_SENSE, SUIT_N = ga(0x395BE7), 70
MISSION_NO, NOTE = ga(0x359708), ga(0x428BF0)
RSB_FLAG, RSB_INDEX, RSB_FIRST = ga(0x35CD9C), ga(0x442F18), 0x21
TASK, WAKE, REDRAW = ga(0x36F4B4), 0x101, 0x0B
HOST_COL = ga(0x35CF20)
LOCKS = ga(0x390320)                   # the game's red pilot locks, one byte per column (see above)
BUILT = ga(0x43E637)                   # the mission number the lock table was built for (a signed byte: see above)
EDITOR_SLOTS = (18, 28)                # MISSn numbers with no file in the game: the mission editor's (see above)
OUTFIT_SIG = bytes.fromhex('9b1a14')   # the task's script position (+0x10) while the outfitting screen waits
LASER = 4
PALETTE = ga(0x44AE90)                 # the game's 256 colours (8 bits each): the portraits' on the outfitting screen
NAME_AT = 0x46C400                 # the coop data page (TN+ Coop exe): the guest's name for the host's screen
SPARE_FACES = (31, 32)             # RESBASE 215 portraits no campaign pilot has: room for his face
SPECS = {1: 'Recon', 2: 'Weapons', 3: 'Demolitions', 4: 'Electronics', 5: 'Repair'}
STATUS_NAMES = ['Available', 'Injured', 'Away on Mission', 'Ready']
UNDO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'logs', 'coop_lobby_undo.json')
# The host and the guest pick at the same time. The redraw (0x0B) is handed to the screen's task by the game's own way
# (0x2E809C: only while the task waits for 0x101, else dropped), and while the task redraws, every click of the host
# that comes is dropped the same way (the task is not waiting): a redraw of ours costs the host the clicks of that
# moment. So it is posted only while the host is idle: the screen waiting where it waits between clicks
# (OUTFIT_SIG), the game's mouse queue empty, no mouse event of his for IDLE seconds, at most one each REDRAW_GAP.
# Picks of the guest meanwhile are already in his column's data; they show at that redraw or at the host's own next
# click (the game redraws every column after each of its own picks).
IDLE, REDRAW_GAP = 0.8, 1.0
# A pick list open on the game's outfitting screen (measured 18/11/2026, English exe, mission 20): the task waits at the
# same place (OUTFIT_SIG) whether a list is open or not, but this dword is 0 while one is open (a pointer otherwise).
# A redraw posted then wiped the list off the screen while the game still waited for a pick in it: the host's next
# clicks went into a list he could no longer see ("the host could not choose"). No redraw while it is 0.
POPUP = ga(0x447090)
# The host can't start the mission while the guest is not READY (owner's decision, 13/12/2026: the host's window only
# warned, "Outfit Complete takes him as he is", and the host started 5 times in one evening with the guest not READY).
# Outfit Complete is the game's button at the bottom right of its outfitting screen (measured on the game's 640 x 480
# screen: 447-583 x 432-457, "Outfit Complete"; mission_play.py clicks it at 515, 445 in both the English and the French
# game, whose screens share the layout). The host's clicks reach the game through the bridge (live_bridge.py, 'C':
# Uplink's window over DOSBox, the click's place on the game's screen, put in the game's own mouse queue): a left
# click there is kept from the game while the guard holds (start_hold), its release with it, and Enter with them (a
# key the game may take for its button). Nothing of the game is held: the host's next click, once the guest is READY
# (or gone), starts the mission as always. The guard holds only while (start_hold):
#   - an online guest is joined (coop_net.gd's 'X' when he leaves or stops answering: lifted at once; the local
#     coop test on one PC has no guard: no host window lobby line either),
#   - the outfitting screen is up, and the mission has a column for him: his column (one of this mission's; squad not
#     known: on in the game's table, col_counts) and he is not READY; or no column of his yet in a mission for more
#     than one with a column he can take. A one-man mission (he follows the host), a squad not known (a generated
#     mission, an editor slot: their table may be stale) with no column of his: no guard. Versus: no guard.
# A left press beside the button dragged onto it: its release goes to the game off the button (off_outfit_button;
# whether the game's buttons go on the press or the release is not known). A press kept whose release never came is
# forgotten at the next press of that key or button (start_input): never a later press eaten for it.
# READY is cleared as before (another column, the mission begun or retried, another mission number: follow); a locked
# column still lets him press READY (request). Refused: said in the bridge's log, in the lobby chat (both windows,
# once each REFUSE_SAY s), and 'refused' (a count) and 'hold' in the lobby state: the host's window shows why, the
# guest's window that the host waits for him. TN_COOP_READY_GUARD=0: as before (the warning only: the state's
# 'guard' false, coop_net.gd warns from his column and READY as it did).
# Never the host trapped by it (review of 14/12/2026): a guest away from his keyboard, or whose window froze with the
# link still up, never presses READY. The host's override: refused once, his next press of Outfit Complete (or Enter)
# OVERRIDE_MIN to OVERRIDE_S s later starts the mission all the same (a double click is not one: it must follow the
# refusal he was told of), said in the log and the lobby chat of both windows ("The host started without <name>: not
# READY"); the refusal's toast on his window says "Click again to start without him" (coop_net.gd refused_text).
# One of the game's own Yes / No boxes up over the screen (box_up, the bridge's: fail_box.dialog_waiting): Enter and the
# clicks are the box's, never kept, and no launch taken from them.
READY_GUARD = os.environ.get('TN_COOP_READY_GUARD', '1') != '0'
OVERRIDE_MIN, OVERRIDE_S = 0.5, 3.0
REPEAT_S = 0.6                         # a key's press that soon after the last one kept, its release not seen: a repeat
OUTFIT_BUTTON = (440, 426, 592, 464)   # x0, y0, x1, y1 (included) on the game's 640 x 480: the button, a few pixels around
START_KEYS = (0x1C, 0xE01C)            # Enter, the keypad's Enter
REFUSE_SAY = 4.0
# The guest's choices once the host's mission is launching (Outfit Complete went: host_state.py LAUNCH, its video and the
# mission loading; coop_guest.py lobby_step sets 'launching'): refused, the chat only. His window's lobby stayed under
# the launch video (which lets the clicks through): a click there to skip the video was a click on LEAVE or READY.
# Twice on 13/12/2026 (launcher (7).log 22:40:59 'not ready', 22:54:54 'left the squad'): READY lost as the mission
# began, and his column too: he got the squad's first suit (entity 38 of [38, 39, 40]) for the Gomez he had taken. His
# window keeps its lobby from those clicks now (coop_lobby.gd); this is the host's own side of it.
# Also from the guard itself (start_input): the host's click on Outfit Complete or his Enter let through to the game on
# the outfitting screen (launch_t). host_state.py reads a launch with no video name of its own as OUTFIT (the screen's
# last video '' too: after Replay Mission, a save loaded), so that launch was open to his changes. Held once that screen
# is gone, until the mission begins or LAUNCH_MAX s; the screen still waiting: forgotten per the queue rule below
# (LAUNCH_SETTLE / LAUNCH_PENDING).
# The screen still waiting after the press: the game may not have taken it yet (a slow game, its mouse queue still
# holding it): the press is forgotten only once the screen has waited LAUNCH_SETTLE s with that queue empty (the press
# taken, nothing came of it), or LAUNCH_PENDING s after it at most (v5.6 review, 14/12/2026: a fixed 1.5 s forgot a
# launch the game took late, the guest's changes then let through as the mission loaded). Only a queue the game has not
# read from since the press counts (its read index as it was then): a queue kept busy by later events (more clicks of
# his, our redraws) is one the game is reading, the press taken (fix review, 14/12/2026)
# Forgotten too on a sure sign that the press did not launch: one of the game's boxes up, or the host's game read in
# his main menu or his saves list (host_state's MENU, SAVES: host_screen, coop_guest.py lobby_step). Once the screen
# is gone, never on a timer alone shorter than LAUNCH_MAX: a launch with no video of its own stays OUTFIT in
# host_state's eyes for all of its loading, however long that is.
LAUNCH_SETTLE = 1.5
LAUNCH_PENDING = 8.0
LAUNCH_MAX = 120.0
NOT_LAUNCH = (2, 3)                    # host_state.py's MENU, SAVES (test_coop_launch.py checks them)


def on_outfit_button(pos):
    """(x, y) of the game's 640 x 480 outfitting screen is on its Outfit Complete button"""
    x0, y0, x1, y1 = OUTFIT_BUTTON
    return pos is not None and x0 <= pos[0] <= x1 and y0 <= pos[1] <= y1


def off_outfit_button(pos):
    """where a left release on the button goes to the game while the guard holds and its press was not kept: just right
    of the button, at its height (the frame's edge there: Return To Base is above, the text box on the left)"""
    return (min(639, OUTFIT_BUTTON[2] + 16), pos[1])


def col_counts(squad, col, in_squad, on):
    """the guest's column counts as one of this mission's: squad known (squad_size), one of its columns; not known (a
    generated mission, an editor slot), the game's table must have it on (a column left from the mission before may
    be none of this one's: no guard for it, the host never held for nothing)"""
    return bool(col) and bool(in_squad) and (squad > 0 or bool(on))


def start_hold(joined, outfit, squad, col, col_in_squad, ready, open_col, on=None):
    """why the host may not start the mission now: '' he may, 'ready' the guest has a column of this mission and is not
    READY, 'column' a mission for more than one (squad known) with a column he could take and none taken yet.
    joined: an online guest is there; outfit: the outfitting screen is up; squad: the mission's squad (0 not known,
    squad_size); col: the guest's column (0 none); col_in_squad: that column is this mission's; open_col: a teammate's
    column this mission has, on in the game's table"""
    if not (READY_GUARD if on is None else on) or not joined or not outfit or squad == 1:
        return ''
    if col and col_in_squad:
        return '' if ready else 'ready'
    return 'column' if squad > 1 and open_col else ''
# the game's mouse library (as mission_play.py / live_bridge.py find it): movzx esi, word [read index] / shl esi, 4 /
# lea esi, [esi + queue]; the write index is the word before the read index
MOUSE_SIG = rb'\x0f\xbf\x35(....)\xc1\xe6\x04\x8d\xb6(....)'


# the mission files whose stamp the guest's window checks (msn_sum): the mission editor's two slots and the generator's
# own files, the ones a host may have made or changed. Not the campaign's: a copy in another language differs too
STAMPED_SLOTS = ('MISS18.RES', 'MISS28.RES')


def stamped(msnfile):
    u = msnfile.strip().upper()
    return u in STAMPED_SLOTS or (u.startswith('MISS') and u.endswith('.RES') and not u[4:-4].isdigit())


class Lobby:
    def __init__(self, g, data_dir=None):
        self.g = g
        self.col = 0                     # the guest's column (1-3), 0 none
        self.locked = False              # the host locked it: the guest can't change it any more
        self.ready = False               # the guest said he is ready
        self.chat = []                   # [[n, 'host' / 'guest', text]], the last ones
        self.chat_n = 0
        self.guest_name, self.guest_face = 'Player 2', None   # his Steam name, his avatar (64 x 64 RGB)
        self.dirty = False               # a redraw to post as soon as the screen waits for it
        self.pal, self.pal_t = b'', 0.0   # the palette last sent (again every 5 s, his window may have restarted)
        self.was_outfit, self.note = False, ''
        self.pilots_said, self.list_rebuilt = None, False    # (the pilot list said in the log on this screen)
        self.names, self.wnames, self.snames, self.anames, self.opnames = {}, {}, {}, {}, []
        self.rsb_files = []              # RESCUSTM 0x974: the Random Scenario Builder's mission files
        self.wmask, self.amask, self.outfit_str = {}, {}, []
        self.squad_sizes = []            # RESMISS 0x6A6: the squad's size, the player included, by MISSn number
        self.faces_file = b''            # RESBASE 215 as on disk: where it is in memory, its offsets
        self.tag = None                  # what the host's screen shows of the guest: (pilot, name, ready, face)
        self.face_done, self.face_t = False, 0.0   # his face put on that screen (RESBASE 215 is not always loaded)
        self.outfit_t = 0.0              # the outfitting screen last seen: a redraw makes it busy for a moment
        self.undo = []                   # [(address, old bytes, new bytes)]
        self.mouse = None                # (read index, write index) of the game's mouse queue; False: not found
        self.mouse_w, self.mouse_t = None, 0.0   # its write index last seen, and when it last moved (the host's input)
        self.redraw_t = 0.0              # our last redraw
        self.redraws = 0                 # (tests: how many were posted)
        self.mine = None                 # the guest's column as he left it (pilot .. ASF): the host may not change it
        self.kept = 0                    # (tests: how many host changes to it were put back)
        self.seen = None                 # (in a mission, which mission) last seen: a new one or a retry clears READY
        self.size_live = False           # the mission number is the host's current one (outfitting screen / mission)
        self.joined = False              # an online guest is joined (coop_guest.py lobby_step): the guard's first need
        self.versus = False              # versus (coop_guest.py lobby_step): no guard (his column means nothing there)
        self.hold = ''                   # why Outfit Complete is refused now (start_hold, each tick; '' it is not)
        self.refused, self.refused_t = 0, -1e9   # how many host's starts were refused, the last said in the chat
        self.kept_down = set()           # the host's presses kept from the game ('C', 1) / ('K', sc): their release too
        self.kept_t = {}                 # when each was last pressed (a key's repeat: REPEAT_S)
        self.launching = False           # the host's mission is launching (coop_guest.py lobby_step): no change of his
        self.launch_t = None             # the host's Outfit Complete went to the game (start_input): when (launch_seen)
        self.host_screen = None          # host_state's state of the host's game (coop_guest.py lobby_step; None not known)
        self.refuse_t = None             # the host's last start refused (a new press: his override, OVERRIDE_S)
        self.forced_key = None           # the press his override let through: its release goes as it is
        self.forced = 0                  # how many starts he forced (the lobby state's 'forced')
        self.forced_on = False           # the last start was forced (follow's log line)
        self.box_up = None               # the bridge's: one of the game's Yes / No boxes is up (start_input)
        self.launch_wait_t = None        # the game's mouse queue last seen holding events since (launch_seen)
        self.launch_rd = None            # the queue's read index at the press (launch_seen)
        self.begun = 0                   # missions begun (follow): a generated mission's note is its own run's (_mission_key)
        self.note_of = None              # the mission (_mission_key) the screen's note was read in
        self.data_dir = data_dir         # the host's game files: his mission file's stamp (msn_sum)
        self.sums = {}                   # (file, size, mtime) -> its MD5
        self._load(data_dir)
        self._undo_old_run()
        atexit.register(self.untag)

    def _load(self, d):
        import lgres
        if not d or not os.path.isdir(d):
            return
        try:
            game = lgres.load(os.path.join(d, 'RESGAME.RES'))
            pilots = lgres.strings(game[0x16C][2])
            items = lgres.strings(game[0x16E][2])
            self.names = dict(enumerate(pilots))
            self.wnames = {i: s for i, s in enumerate(items[:0x30]) if s}
            self.anames = {i - 0x30: s for i, s in enumerate(items) if i >= 0x30 and s}
            term = lgres.load(os.path.join(d, 'RESPTERM.RES'))
            self.outfit_str = lgres.strings(term[0x5AB][2])
            self.snames = {i: self.outfit_str[0x110 + i] for i in range(4)}
            miss = lgres.load(os.path.join(d, 'RESMISS.RES'))
            for rid, out in ((0x6B4, self.wmask), (0x6B5, self.amask)):
                fr = lgres.frames(miss[rid][2])[0]
                for i in range(len(fr) // 2):
                    out[i] = fr[2 * i + 1]
            self.opnames = lgres.strings(miss[0x6AA][2])
            self.squad_sizes = list(lgres.frames(miss[0x6A6][2])[0])
            self.faces_file = lgres.load(os.path.join(d, 'RESBASE.RES'))[215][2]
        except (OSError, KeyError, IndexError, struct.error):
            pass
        try:
            self.rsb_files = lgres.strings(lgres.load(os.path.join(d, 'RESCUSTM.RES'))[0x974][2])
        except (OSError, KeyError, IndexError, struct.error):
            pass

    def u8(self, a):
        return self.g.read(a, 1)[0]

    def u16(self, a):
        return struct.unpack('<H', self.g.read(a, 2))[0]

    # ---- reading
    def squad_size(self, live=None):
        """the mission's squad, the player included (1 to 4); 0 not known (a generated mission, no table, a mission
        editor slot, or the mission number not yet the host's current one: see follow). live: True in a mission"""
        if not (self.size_live if live is None else live):
            return 0
        if struct.unpack('<I', self.g.read(RSB_FLAG, 4))[0]:
            return 0
        no = struct.unpack('<I', self.g.read(MISSION_NO, 4))[0]
        if no in EDITOR_SLOTS:
            return 0
        n = self.squad_sizes[no] if 0 < no < len(self.squad_sizes) else 0
        return n if 1 <= n <= 4 else 0

    def in_squad(self, c, live=None):
        """column c is one this mission has (not known: as the game's table says)"""
        n = self.squad_size(live)
        return c < n if n else True

    def follow(self, in_mission):
        """the host's mission as it goes: its number trusted only on the outfitting screen or in the mission (before,
        the dword 0x359708 may still hold the mission before: a one-man mission's 1 said in the next one's base); a
        mission begun (a new one or a retry) or another mission number on the screens: his READY cleared (he confirms
        his loadout again; his column kept)"""
        self.size_live = bool(in_mission) or self.outfit_up(in_mission)
        now = (bool(in_mission), self.g.read(MISSION_NO, 4), self.g.read(RSB_FLAG, 4), self.u8(RSB_INDEX))
        if now[0] and (self.seen is None or not self.seen[0]):
            self.begun += 1                            # (a mission begun: _mission_key)
        if self.seen is not None and now != self.seen and (now[0] or now[1:] != self.seen[1:]):
            if now[0] and not self.seen[0] and self.col and self.in_squad(self.col, True) and not self.ready:
                # (the guard keeps Outfit Complete from the game while he is not READY: start_hold. Said if a start got
                # by: the guard off, the guest gone a moment, the game's own window clicked, a key of the game's)
                print('lobby: the host started the mission with the guest NOT READY (column %d)%s' % (
                    self.col + 1, ' (the host\'s override)' if self.forced_on else
                    '' if READY_GUARD and self.joined and not self.versus else ' (no guard: %s)' % (
                        'TN_COOP_READY_GUARD=0' if not READY_GUARD else 'versus' if self.versus else
                        'no online guest joined')), flush=True)
            self.ready, self.mine = False, None
            if now[0]:
                self.forced_on = False
        self.seen = now

    def column(self, c):
        r = self.g.read(SQUAD + SQUAD_N * c, SQUAD_N)
        return {'on': r[0], 'pilot': r[6], 'suit': r[8], 'w': list(r[9:13]), 'asf': r[13]}   # on 0: no such slot here

    def locks_live(self):
        """the lock table is the current mission's: built for its number (BUILT, compared signed as the game does). Not
        tied to size_live: off the outfitting screen and the mission (a retry's debriefing and briefing) the table
        of the same number is still the game's for it (it is built again only for another number)"""
        built = struct.unpack('<b', self.g.read(BUILT, 1))[0]
        return built == struct.unpack('<i', self.g.read(MISSION_NO, 4))[0]

    def fixed(self, c):
        """the game placed column c's pilot itself (red on its screen): no other pilot there. A table left from the
        mission before (locks_live): nothing fixed"""
        return c > 0 and self.locks_live() and self.u8(LOCKS + c) != 0

    def list_rows(self):
        """the rows of the game's pilot list, in its order, each once (see LIST above): the game's list where it holds
        them, else (not built yet: zeros, row 0 the host's twelve times, 13/12/2026) the order the game builds.
        Always the order the game builds (rows 1 to 12, specialty 0 to 5, 0x2B6A90): its list is that once its setup
        ran; rebuilt True when the game's list is not that (not built yet, or left from an older build: zeros, stale
        places, duplicates, a row whose specialty changed since). The 12 specialty bytes read in one block"""
        blk = self.g.read(ROWS + ROW_N + 5, ROW_N * (LIST_MAX - 1) + 1)
        spec = {r: blk[ROW_N * (r - 1)] for r in range(1, LIST_MAX + 1)}
        built = [r for s in range(LIST_SPECS) for r in range(1, LIST_MAX + 1) if spec[r] == s]
        return built, list(self.g.read(LIST, LIST_MAX)[:len(built)]) != built

    def squad_rows(self):
        """the rows in the squad's columns as the game's status (0x2B6B24) sees them: columns 1 to its word 0x43D468
        (the squad's size, signed) - 1; that word out of 1..4: squad_size(), else the four columns"""
        n = struct.unpack('<h', self.g.read(LIST_COUNT, 2))[0]
        if not 1 <= n <= 4:
            n = self.squad_size() or 4
        return {self.u8(ID2ROW + self.column(c)['pilot']) for c in range(1, n)}

    def pilots(self):
        rows, self.list_rebuilt = self.list_rows()
        used = self.squad_rows()
        out = []
        for row in rows:
            pid = self.u8(ROWS + ROW_N * row)
            spec = self.u8(ROWS + ROW_N * row + 5)
            st = 3 if row in used else self.u8(STATUS + row)
            out.append({'row': row, 'id': pid, 'name': self.names.get(pid, '#%d' % pid), 'spec': SPECS.get(spec, ''),
                        'status': st, 'status_name': STATUS_NAMES[st] if st < 4 else '?'})
        return out

    def items(self):
        g = self.g
        suits = list(g.read(SUITS, self.u8(N_SUITS)))
        weapons = list(g.read(WEAPONS, self.u8(N_WEAPONS)))
        asf = list(g.read(ASFS, self.u8(N_ASF)))[2:]
        return suits, weapons, asf

    def two_slot(self, w):
        return w and self.u8(TWO_SLOT + w * 0x24) != 0

    def allowed(self, mask, item, suit):
        return (mask.get(item, 0xFF) >> suit) & 1 == 1

    def _s(self, i):
        return self.outfit_str[i] if i < len(self.outfit_str) else ''

    def weapon_spec(self, w):
        """the game's Weapon Specs panel (0x2B8200): range, damage, arm slots, shots"""
        rng = self.u16(W_TABLE + W_N * w + 0xE) * 6
        shots = self.u16(W_TABLE + W_N * w + 0xA)
        out = ['Range %dm' % rng, 'Damage %s' % (self._s(0x149 + w) or '?'), 'Arm slots %d' % (2 if self.two_slot(w) else 1)]
        if shots > 1:
            out.append('Shots %d' % shots)
        return '  ·  '.join(out)

    def suit_spec(self, s):
        """the game's Suit Specs panel (0x2B88F3): speed, sensors, visuals, weapon slots, jets"""
        far, near = self.u16(SUIT_SENSE + 4 + SUIT_N * s), self.u16(SUIT_SENSE + SUIT_N * s)
        return '  ·  '.join(['Speed %s kph' % self._s(0x170 + s), 'Sensors %d/%dm' % (far, near),
                             'Visuals %s' % self._s(0x174 + s), 'Weapon slots %s' % self._s(0x178 + s),
                             'Jets %s' % self._s(0x17C + s)])

    def state(self, in_mission):
        suits, weapons, asf = self.items()
        cols = []
        here = self.in_squad(self.col)                 # (his column, in this mission's squad)
        for c in range(4):
            col = self.column(c)
            if not self.in_squad(c):
                col['on'] = 0                          # (a one-man mission: no teammate's column at all)
            pid = col['pilot']
            spec = self.u8(ROWS + ROW_N * self.u8(ID2ROW + pid) + 5)
            cols.append(dict(col, name=self.names.get(pid, '#%d' % pid), spec=SPECS.get(spec, ''),
                             who='host' if c == 0 else 'guest' if c == self.col else 'ai', fixed=int(self.fixed(c))))
        outfit = self.outfit_up(in_mission)
        extra = {}
        if outfit:                                     # the portraits' colours, when they changed or every 5 s
            pal = self.g.read(PALETTE, 768)
            if pal != self.pal or time.time() - self.pal_t > 5.0:
                self.pal, self.pal_t = pal, time.time()
                extra['pal'] = base64.b64encode(pal).decode('ascii')
            key = self._mission_key()
            if not self.was_outfit or key != self.note_of:   # just came in, or the mission's number / generator index
                self.note = (self.g.read(NOTE, 600) or b'').split(b'\0')[0].replace(b'\x01', b'\n').decode('cp850', 'replace')
                self.note_of = key                     # settled a tick after the screen: its note read again then
        self.was_outfit = outfit
        pilots = self.pilots()
        said = (self.list_rebuilt, [p['row'] for p in pilots])
        if outfit and self.pilots_said != said:        # once per outfitting screen, again if it changes there
            print('coop: lobby: pilots count %d list %s%s' % (
                len(pilots), said[1],
                ' (the game\'s list not built: in the game\'s order)' if self.list_rebuilt else ''), flush=True)
        self.pilots_said = said if outfit else None
        no = struct.unpack('<I', self.g.read(MISSION_NO, 4))[0]
        op = self.opnames[no - 1] if 0 < no <= len(self.opnames) else ''
        msnfile = 'MISS%d.RES' % no if 0 < no < 100 else ''
        if struct.unpack('<I', self.g.read(RSB_FLAG, 4))[0]:   # generator: no number (0x359708 = 42-44 or stale)
            k = RSB_FIRST + self.u8(RSB_INDEX)
            f = self.rsb_files[k].strip().upper() if k < len(self.rsb_files) else ''
            op, msnfile = '', f if f.startswith('MISS') and f.endswith('.RES') else ''
        # names of what the columns carry that this mission's lists lack (the host's pirate suit and weapons in a
        # one-man mission read "Suit 3, #15, #16, #17" on the guest's screen)
        inames = {'s': {}, 'w': {}}
        for col in cols:
            if col['on']:
                if col['suit'] not in suits and col['suit'] in self.snames:
                    inames['s'][str(col['suit'])] = self.snames[col['suit']]
                for w in col['w']:
                    if w and w not in weapons and w in self.wnames:
                        inames['w'][str(w)] = self.wnames[w]
        return {**extra, 'outfit': outfit, 'mission': in_mission, 'col': self.col if here else 0,
                'hold': self.hold if outfit else '', 'refused': self.refused, 'forced': self.forced,
                'guard': READY_GUARD and not self.versus,   # (off: the host's window warns as before, coop_net.gd)
                'versus': bool(self.versus),           # (his window: no column to ask of him, no one-man line)
                'locked': self.locked, 'ready': self.ready and here, 'host_col': self.u8(HOST_COL) & 3,
                'op': op, 'note': self.note if self.note_of == self._mission_key() else '', 'squad': self.squad_size(),
                'msnfile': msnfile, 'msnsum': self.msn_sum(msnfile), 'chat': self.chat[-12:],
                'cols': cols, 'pilots': pilots,
                'suits': [[s, self.snames.get(s, 'Suit %d' % s), self.suit_spec(s)] for s in suits],
                'weapons': [[w, self.wnames.get(w, '#%d' % w), self.wmask.get(w, 0xFF), 1 if self.two_slot(w) else 0,
                             self.weapon_spec(w)] for w in weapons],
                'asf': [[a, self.anames.get(a, '#%d' % a), self.amask.get(a, 0xFF)] for a in asf],
                'names': inames,
                'fixed_asf': {'Demolitions': self.anames.get(0, ''), 'Repair': self.anames.get(1, '')}}

    def msn_sum(self, msnfile):
        """the host's mission file's stamp (its MD5, '' none): the guest's window tells another version of it from his
        own (a generated or edited mission on the same file name, coop_net.gd _sum_check). Read again only when its size
        or time changes"""
        d = getattr(self, 'data_dir', None)             # (a Lobby made without __init__: the tests')
        if not msnfile or not d or not stamped(msnfile):
            return ''
        sums = self.__dict__.setdefault('sums', {})
        p = os.path.join(d, msnfile)
        try:
            st = os.stat(p)
            key = (msnfile.upper(), st.st_size, st.st_mtime_ns)
            if key not in sums:
                if len(sums) >= 16:
                    sums.clear()
                with open(p, 'rb') as f:
                    sums[key] = hashlib.md5(f.read()).hexdigest()
            return sums[key]
        except OSError:
            return ''

    def _mission_key(self):
        """the mission the screens are on (its number, the generator's flag and index): the outfitting screen's note is
        that mission's only. It was sent on until the next outfitting screen: the guest's briefing panel showed the
        next mission's name over the last one's note (13/12/2026, six times in the evening). A generated mission: also
        the missions begun (follow), as two generated missions of the same index have the same key (the last one's
        note was sent over the next one's briefing; v5.6 review, 14/12/2026): its note lasts until its mission begins"""
        rsb = self.g.read(RSB_FLAG, 4)
        return (self.g.read(MISSION_NO, 4), rsb, self.u8(RSB_INDEX), self.begun if rsb != bytes(4) else 0)

    def packet(self, in_mission):
        return b'GLB' + json.dumps(self.state(in_mission), separators=(',', ':')).encode('utf-8')

    def say(self, who, text):
        text = ''.join(c for c in str(text) if c >= ' ')[:120].strip()
        if text:
            self.chat_n += 1
            self.chat = (self.chat + [[self.chat_n, who, text]])[-30:]

    # ---- the outfitting screen
    def task(self):
        return struct.unpack('<I', self.g.read(TASK, 4))[0]

    def on_screen(self):
        t = self.task()
        if not t or struct.unpack('<H', self.g.read(t + 0x24, 2))[0] != WAKE:
            return False
        return self.g.read(t + 0x10, 3) == OUTFIT_SIG    # another screen waiting for 0x101 never gets our event

    def _mouse_at(self):
        if self.mouse is None:
            import re
            self.mouse = False
            try:
                m = re.search(MOUSE_SIG, self.g.read(0x244000, 0x111000), re.S)
                if m:
                    rd = struct.unpack('<I', m.group(1))[0]
                    self.mouse = (rd, rd - 4)
            except (OSError, TypeError):
                pass
        return self.mouse

    def popup_open(self):
        """a pick list open on the game's outfitting screen (the host is choosing in it)"""
        return struct.unpack('<I', self.g.read(POPUP, 4))[0] == 0

    def host_idle(self, now=None):
        """the host is not using the screen: his mouse queue empty and nothing new in it for IDLE seconds"""
        now = time.time() if now is None else now
        m = self._mouse_at()
        if not m:
            return now - self.redraw_t > 3.0             # (not found: rarely, as a last resort)
        rd, wr = (self.u16(a) for a in m)
        if wr != self.mouse_w:
            self.mouse_w, self.mouse_t = wr, now
        return rd == wr and now - self.mouse_t >= IDLE

    def redraw(self):
        """the redraw (0x0B) wanted: posted to the outfitting task when it waits for it between the host's clicks and
        he is idle (see IDLE), else kept for later (tick)"""
        self.dirty = True
        now = time.time()
        if now - self.redraw_t < REDRAW_GAP or not self.host_idle(now) or self.popup_open():
            return False
        t = self.task()
        if not t or not self.on_screen():
            return False
        o = self.g.read(t, 0x84)
        i = struct.unpack_from('<i', o, 0x7E)[0] >> 16
        self.g.write(t + 0x30 + 4 * i, struct.pack('<I', REDRAW))
        self.g.write(t + 0x70 + i, b'\x00')
        self.g.write(t + 0x80, struct.pack('<H', (struct.unpack_from('<H', o, 0x80)[0] + 1) & 0xFFFF))
        self.g.write(t + 0x24, b'\x00\x00')          # last: the task wakes up and draws
        self.dirty = False
        self.redraw_t = now
        self.redraws += 1
        return True

    def outfit_up(self, in_mission):
        """the outfitting screen is up (seen waiting in the last 3 s: our own redraw keeps it busy a moment)"""
        if in_mission:
            self.outfit_t = 0.0
            return False
        if self.on_screen():
            self.outfit_t = time.time()
        return time.time() - self.outfit_t < 3.0

    def tick(self, in_mission):
        """the guest on the host's screen (his name and face on his column), kept up to date; and the redraw"""
        want = None
        if in_mission:
            self.launch_t = self.launch_wait_t = None  # (the launch is over: launch_seen)
        self.follow(in_mission)
        mine = self.col and self.in_squad(self.col)    # (a column this mission has: else none of his on the screen)
        if mine and self.outfit_up(in_mission):
            want = (self.column(self.col)['pilot'], self.guest_name, self.ready, self.guest_face)
        if want != self.tag:
            self.untag()
            if not want:                               # (the outfitting screen gone: the game may load its resources
                self.names_at = self.faces_at = 0      # elsewhere next time; found again by the scan)
            if want:
                self._put_tag(*want)
            self.tag = want
            self.dirty = True
        elif want and want[3] and not self.face_done and time.time() - self.face_t > 1.0:
            self.face_t = time.time()                  # his face: the portraits were not loaded, again (written only:
            if self._put_face(want[0], want[3]):       # it shows at the next redraw, no redraw of its own)
                self.dirty = True
        if mine and self.outfit_up(in_mission):
            self.guard()
        else:
            self.mine = None
        if self.dirty and self.outfit_up(in_mission):
            self.redraw()
        self._hold_step(in_mission)

    def _hold_step(self, in_mission):
        """the guard on Outfit Complete (start_hold), for this tick; its changes said in the log. Versus: no guard (his
        suit is one of the other side's, coop_guest.py pick: a teammate's column means nothing there)"""
        up = self.outfit_up(in_mission)
        squad = self.squad_size()
        hold = start_hold(self.joined and not self.versus, up, squad, self.col,
                          col_counts(squad, self.col, self.in_squad(self.col), self.column(self.col)['on']),
                          self.ready, up and any(self.column(c)['on'] and self.in_squad(c) for c in (1, 2, 3)))
        if hold != self.hold:
            print('lobby: Outfit Complete %s' % (
                'held: the guest is not READY (column %d)' % (self.col + 1) if hold == 'ready' else
                'held: the guest has no column yet' if hold == 'column' else 'free'), flush=True)
            self.hold = hold
            self.refuse_t = None                       # (his override answers only the refusal he was just shown)

    def start_input(self, what, down, now=None):
        """one of the host's clicks (('C', btn, (x, y)): on the game's screen) or keys (('K', sc)) on its way to the
        game: True when it is kept from it. A left click on Outfit Complete, or Enter, while the guard holds (and the
        outfitting screen waits, or was seen waiting within the second: a redraw of ours keeps it busy a moment);
        the release of a press kept, whatever the guard is by then. A left release on the button whose press was not
        kept (pressed beside it, dragged onto it) while the guard holds: (x, y) returned, the place off the button it
        goes to the game at (whether the game's buttons go on the press or on the release is not known: neither
        starts the mission then).
        A press kept whose release never came here (the window left with Enter down, the cursor captured meanwhile:
        its release a 'B', a packet lost) is forgotten at the next press of the same key or button: that press is
        weighed again as any other (kept only on the button / Enter while the guard holds), never kept for the stale
        entry alone"""
        now = time.time() if now is None else now
        key = tuple(what[:2])
        if not down:
            if key in self.kept_down:
                self.kept_down.discard(key)
                return True
            if key == self.forced_key:
                self.forced_key = None                 # (his override's press went: its release goes as it is)
                return False
            if (self.hold and what[0] == 'C' and what[1] == 1 and on_outfit_button(what[2])
                    and (now - self.outfit_t < 1.0 or self.on_screen())
                    and not self._box('the release goes to it, not the READY guard')):
                return off_outfit_button(what[2])
            return False
        # (a key held: Windows repeats its press, ~30 a second. A button never repeats, and a key's press long after
        # the last is a new one: a release lost on the way never made every later press a "repeat", never counted)
        repeat = key in self.kept_down and what[0] == 'K' and now - self.kept_t.get(key, -1e9) < REPEAT_S
        self.kept_down.discard(key)
        if what[0] == 'C':
            if what[1] != 1 or not on_outfit_button(what[2]):
                return False
        elif what[0] != 'K' or what[1] not in START_KEYS:
            return False
        if not (now - self.outfit_t < 1.0 or self.on_screen()):
            return False
        if self._box('the %s goes to it, not the READY guard' % ('click' if what[0] == 'C' else 'Enter')):
            return False                               # (one of the game's boxes: the press is its answer)
        if self.forced_key == key:
            self.forced_key = None
        if not self.hold:
            self.launch_t, self.launch_wait_t = now, None   # (let through: the mission launches, launch_seen)
            q = self._mouse_ptrs()
            self.launch_rd = q[0] if q else None
            return False
        who = self.guest_name or 'Player 2'
        if (not repeat and self.refuse_t is not None and OVERRIDE_MIN <= now - self.refuse_t <= OVERRIDE_S):
            # (his override: refused, told, and pressed again: the mission starts without him)
            self.refuse_t, self.forced_key, self.launch_t, self.forced_on = None, key, now, True
            self.launch_wait_t = None                  # (a launch like any let through: launch_seen)
            q = self._mouse_ptrs()
            self.launch_rd = q[0] if q else None
            self.forced += 1
            print('lobby: Outfit Complete forced by the host (%s): started without %s, not READY' % (
                'click' if what[0] == 'C' else 'Enter', who), flush=True)
            self.say('host', '* The host started without %s: not READY *' % who)
            self.refused_t = -1e9
            return False
        self.kept_down.add(key)
        self.kept_t[key] = now
        if repeat:
            return True                                # (a repeat of a key kept: kept, not counted or said again)
        self.refuse_t = now
        self.refused += 1
        why = ('%s to press READY' % who) if self.hold == 'ready' else ('%s to take a column and press READY' % who)
        print('lobby: Outfit Complete refused (%s): waiting for %s' % ('click' if what[0] == 'C' else 'Enter', why),
              flush=True)
        if now - self.refused_t >= REFUSE_SAY:
            self.refused_t = now
            self.say('host', '* Waiting for %s: the mission starts once he is READY *' % why)
        return True

    def _box(self, why=None):
        """one of the game's Yes / No boxes is up (the bridge's box_up; not known: no). why: what it lets go, said in
        the log each time (the box's read on this screen not measured yet: every time it turns the guard off, audited)"""
        try:
            up = self.box_up is not None and self.box_up() is True
        except Exception:
            return False
        if up and why:
            print('lobby: a game box is up: %s' % why, flush=True)
        return up

    def launch_seen(self, now=None):
        """the host's Outfit Complete went to the game (start_input) and the mission is on its way: off the outfitting
        screen, until the mission begins (tick), or LAUNCH_MAX s. The screen still waiting: not (yet) launching, and
        forgotten per the queue rule (LAUNCH_SETTLE / LAUNCH_PENDING: the press did nothing)"""
        if self.launch_t is None:
            return False
        now = time.time() if now is None else now
        if self.on_screen():
            q = self._mouse_ptrs()
            if q and q[0] != q[1] and q[0] == self.launch_rd:
                self.launch_wait_t = now                # (the game not reading since the press: the settling counts from here)
            if (now - max(self.launch_t, self.launch_wait_t or 0.0) >= LAUNCH_SETTLE
                    or now - self.launch_t >= LAUNCH_PENDING):
                self.launch_t = self.launch_wait_t = None
            return False
        if self.host_screen in NOT_LAUNCH:
            self.launch_t = self.launch_wait_t = None  # (his main menu, his saves: the press did not launch)
            print('lobby: no launch after all (the host\'s game in its %s)' % (
                'main menu' if self.host_screen == NOT_LAUNCH[0] else 'saves list'), flush=True)
            return False
        if self._box('the launch is forgotten'):
            self.launch_t = self.launch_wait_t = None  # (a box of the game's came up: the press did not launch)
            return False
        if now - self.launch_t > LAUNCH_MAX:
            self.launch_t = self.launch_wait_t = None
            return False
        return True

    def _mouse_ptrs(self):
        """the game's mouse queue: (read index, write index); None not found"""
        m = self._mouse_at()
        if not m:
            return None
        try:
            return tuple(self.u16(a) for a in m)
        except (OSError, struct.error, TypeError):
            return None

    def _mine_now(self):
        return self.g.read(SQUAD + SQUAD_N * self.col + 6, 8)

    def guard(self):
        """the guest's column is his: what the host changes in it (a click on that column of the game's screen) is
        put back, unless the host locked it (then it is the host's to set); the host's own column is never written"""
        now = self._mine_now()
        if self.mine is None or self.locked:
            self.mine = now
        elif now != self.mine:
            self.g.write(SQUAD + SQUAD_N * self.col + 6, self.mine)
            self.kept += 1
            self.dirty = True
            if self.kept == 1 or self.kept % 10 == 0:
                self.say('host', '* %s\'s column is his own: change it after locking it *' % (self.guest_name or 'The guest'))

    # ---- the host's screen: the guest's name and face on his column
    def _write(self, a, data):
        self.undo.append((a, self.g.read(a, len(data)), data))
        self.g.write(a, data)

    def _put_tag(self, pilot, name, ready, face):
        name = ''.join(c for c in name if 32 <= ord(c) < 127).strip()[:20] or 'Player 2'
        names = self._find_names()
        if names:
            self.g.write(NAME_AT, (name + ('  READY' if ready else '')).encode('ascii') + b'\0')
            self._write(names + 2 + 4 * pilot, struct.pack('<I', (NAME_AT - names) & 0xFFFFFFFF))
        self.face_done = False
        if face:
            self._put_face(pilot, face)
        self._undo_save()

    def _put_face(self, pilot, face):
        faces = self._find_faces() if len(face) == 64 * 64 * 3 else 0
        if not faces:
            return False
        offs = struct.unpack_from('<34I', self.faces_file, 2)
        spare = offs[SPARE_FACES[0]]
        if offs[SPARE_FACES[1] + 1] - spare < 0x1C + 4096:
            return False
        self._write(faces + spare, self._face_frame(face))
        self._write(faces + 2 + 4 * pilot, struct.pack('<I', spare))
        self._undo_save()
        self.face_done = True
        return True

    def untag(self):
        """puts back what _put_tag changed (only where memory still holds what it wrote: the screen may be gone)"""
        for a, old, new in reversed(self.undo):
            if self.g.read(a, len(new)) == new:
                self.g.write(a, old)
        self.undo = []
        self.tag = None
        self.face_done = False
        self._undo_save()

    def _find_names(self):
        """resource 364 (pilot names) in memory: the start of its strings, as coop_name.py finds it (the place found
        last is tried first: a scan of 12 MB cost about 90 ms of the bridge's loop at each change of the lobby)"""
        first = b'N. ap Io\x00B. ap Io\x00'
        old = getattr(self, 'names_at', 0)
        if old and SCAN_CACHE and self.g.read(old + 0x3A2, len(first)) == first and self.u16(old) > 230 \
                and struct.unpack('<I', self.g.read(old + 2, 4))[0] == 0x3A2:
            return old
        for chunk in range(0x400000, 0x1000000, 0x100000):
            m = self.g.read(chunk, 0x100000 + 32)
            i = m.find(first) if m else -1
            if i >= 0:
                base = chunk + i - 0x3A2
                if self.u16(base) > 230 and struct.unpack('<I', self.g.read(base + 2, 4))[0] == 0x3A2:
                    self.names_at = base
                    return base
        return 0

    def _find_faces(self):
        """RESBASE 215 in memory (loaded while the outfitting screen is up), by its first bytes on disk"""
        if len(self.faces_file) < 64:
            return 0
        old = getattr(self, 'faces_at', 0)              # (the place found last first: see _find_names)
        if old and SCAN_CACHE and self.g.read(old, 64) == self.faces_file[:64]:
            return old
        for chunk in range(0x400000, 0x2000000, 0x100000):
            m = self.g.read(chunk, 0x100000 + 64)
            i = m.find(self.faces_file[:64]) if m else -1
            if i >= 0:
                self.faces_at = chunk + i
                return chunk + i
        return 0

    def _face_frame(self, rgb):
        """his avatar as a raw 64 x 64 portrait in the screen's colours (those the portraits use), with the blue
        frame the game's portraits have"""
        import lgres
        pal = self.g.read(PALETTE, 768)
        used = set()
        for f in lgres.frames(self.faces_file)[:15]:   # the colours of the campaign pilots' portraits
            used |= set(f[0x1C:])
        cols = [(i, pal[3 * i], pal[3 * i + 1], pal[3 * i + 2]) for i in sorted(used) if i]
        frame_col = min(range(256), key=lambda i: (pal[3 * i] - 16) ** 2 + (pal[3 * i + 1] - 32) ** 2 + (pal[3 * i + 2] - 200) ** 2)
        out, memo = bytearray(), {}
        for y in range(64):
            for x in range(64):
                if x < 2 or y < 2 or x > 61 or y > 61:
                    out.append(frame_col)
                    continue
                j = 3 * (y * 64 + x)
                c = tuple(rgb[j:j + 3])
                if c not in memo:
                    memo[c] = min(cols, key=lambda q: (q[1] - c[0]) ** 2 * 3 + (q[2] - c[1]) ** 2 * 4 + (q[3] - c[2]) ** 2 * 2)[0]
                out.append(memo[c])
        hdr = bytearray(0x1C)
        hdr[4] = 2                                   # raw pixels
        struct.pack_into('<HHHBB', hdr, 8, 64, 64, 64, 6, 6)
        return bytes(hdr) + bytes(out)

    def _undo_save(self):
        try:
            if not self.undo:
                if os.path.exists(UNDO):
                    os.remove(UNDO)
                return
            os.makedirs(os.path.dirname(UNDO), exist_ok=True)
            json.dump([(a, old.hex(), new.hex()) for a, old, new in self.undo], open(UNDO, 'w'))
        except OSError:
            pass

    def _undo_old_run(self):
        """a bridge closed hard left the guest's name / face pointers in the game: put back (if still there)"""
        try:
            u = json.load(open(UNDO))
        except (OSError, ValueError):
            return
        self.undo = [(a, bytes.fromhex(o), bytes.fromhex(n)) for a, o, n in u]
        self.untag()
        print('lobby: the guest\'s name and face from a closed session put back', flush=True)

    # ---- the guest's requests ('L' + JSON)
    def request(self, msg, in_mission):
        """returns a short text for the log, or None"""
        act = msg.get('act')
        if act == 'chat':
            self.say('guest', msg.get('text', ''))
            return 'chat'
        if in_mission:
            return None
        if self.launching or self.launch_seen():
            return '%s refused: the mission is launching' % act
        if act == 'ready':
            self.ready = bool(msg.get('on')) and self.col > 0 and self.in_squad(self.col)
            return 'ready' if self.ready else 'not ready'
        if act == 'join':
            c = int(msg.get('col', 0))
            if c not in (1, 2, 3) or not self.column(c)['on'] or not self.in_squad(c):
                return None
            if self.locked and self.col and self.in_squad(self.col):
                return 'join refused: locked'          # (a locked column this mission doesn't have holds him not)
            self.col, self.ready, self.mine = c, False, None
            return 'joined column %d' % (c + 1)
        if act == 'leave':
            if self.locked and self.col and self.in_squad(self.col):
                return 'leave refused: locked'
            self.col, self.ready, self.mine = 0, False, None
            return 'left the squad'
        if not self.col or self.locked or not self.in_squad(self.col):
            return None
        base = SQUAD + SQUAD_N * self.col
        col = self.column(self.col)
        suits, weapons, asf = self.items()
        if act == 'pilot':
            row = int(msg.get('row', -1))
            if self.fixed(self.col):
                return 'pilot refused: the mission placed him (red)'
            if row not in [p['row'] for p in self.pilots() if p['status'] == 0]:
                return 'pilot refused'
            pid = self.u8(ROWS + ROW_N * row)
            self.g.write(base + 6, bytes([pid]))
            self._asf_for_pilot(row)
        elif act == 'suit':
            s = int(msg.get('id', -1))
            if s not in suits:
                return 'suit refused'
            self.g.write(base + 8, bytes([s]))
            self._fit_suit(s)
        elif act == 'weapon':
            slot, w = int(msg.get('slot', -1)), int(msg.get('id', -1))
            if slot not in range(4) or w not in weapons or not self.allowed(self.wmask, w, col['suit']):
                return 'weapon refused'
            if self.two_slot(w) and col['suit'] == 0:
                return 'weapon refused'
            arm = slot // 2 * 2
            ws = col['w']
            if self.two_slot(w):
                ws[arm], ws[arm + 1] = w, 0
            else:
                if self.two_slot(ws[arm]):           # was a two-slot weapon: the other half gets a laser
                    ws[arm], ws[arm + 1] = LASER, LASER
                ws[slot] = w
            self.g.write(base + 9, bytes(ws))
        elif act == 'asf':
            a = int(msg.get('id', -1))
            if col['asf'] < 2 or a not in asf or not self.allowed(self.amask, a, col['suit']):
                return 'ASF refused'
            self.g.write(base + 0xD, bytes([a]))
        else:
            return None
        self.mine = self._mine_now()                   # (his own change: not one to put back)
        self.dirty = True                              # (shown at the next redraw the host's idleness allows)
        return '%s %s' % (act, msg.get('id', msg.get('row', '')))

    def _asf_for_pilot(self, row):
        """the game's rule (0x2B9AC4): Demolitions -> Demolition Pack, Repair -> Repair Pack, else the column's
        override or the specialty's default when it had one of those two"""
        base = SQUAD + SQUAD_N * self.col
        spec = self.u8(ROWS + ROW_N * row + 5)
        cur = self.u8(base + 0xD)
        if spec == 3:
            a = 0
        elif spec == 5:
            a = 1
        elif cur >= 2:
            return
        else:
            a = self.u8(ASF_OVERRIDE + self.col) or self.u8(ASF_DEFAULT + spec * 6)
        self.g.write(base + 0xD, bytes([a]))

    def _fit_suit(self, s):
        """weapons and ASF the new suit can't carry become lasers / the first allowed ASF"""
        base = SQUAD + SQUAD_N * self.col
        col = self.column(self.col)
        ws = col['w']
        for arm in (0, 2):
            if s == 0 and self.two_slot(ws[arm]):
                ws[arm], ws[arm + 1] = LASER, LASER
            for k in (arm, arm + 1):
                if ws[k] and not self.allowed(self.wmask, ws[k], s):
                    if self.two_slot(ws[k]):
                        ws[arm], ws[arm + 1] = LASER, LASER
                    else:
                        ws[k] = LASER
        self.g.write(base + 9, bytes(ws))
        if col['asf'] >= 2 and not self.allowed(self.amask, col['asf'], s):
            ok = [a for a in self.items()[2] if self.allowed(self.amask, a, s)]
            if ok:
                self.g.write(base + 0xD, bytes([ok[0]]))


def find_data(g):
    """the game's TNOVA/DATA: TN_GAME_DATA, else from the DOSBox executable (its folder or a parent), else the usual
    Steam and GOG folders"""
    if os.environ.get('TN_GAME_DATA'):
        return os.environ['TN_GAME_DATA']
    cands = []
    try:
        import ctypes
        k32 = ctypes.windll.kernel32
        h = k32.OpenProcess(0x1000, False, g.pid)
        buf = ctypes.create_unicode_buffer(1024); n = ctypes.c_ulong(1024)
        if k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)):
            d = os.path.dirname(buf.value)
            for _ in range(3):
                cands.append(d)
                d = os.path.dirname(d)
        k32.CloseHandle(h)
    except (AttributeError, OSError):
        pass
    pf = os.environ.get('ProgramFiles(x86)', r'C:\Program Files (x86)')
    cands += [os.path.join(pf, 'Steam', 'steamapps', 'common', 'Terra Nova Strike Force Centauri'),
              os.path.join(pf, 'GOG Galaxy', 'Games', 'Terra Nova Strike Force Centauri')]
    for d in cands:
        if os.path.isfile(os.path.join(d, 'TNOVA', 'DATA', 'RESMISS.RES')):
            return os.path.join(d, 'TNOVA', 'DATA')
    return None

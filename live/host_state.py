# Where the host's game is, for the co-op guest's window ('HST' packets; scripts/host_state.gd shows it): its own
# front end (main menu, a save being picked or loaded, the base, the briefing, Mission Outfitting), the mission
# being started, played (or on one of the game's screens over it: paused, options, map), and after it.
# Read in the game (English exe, measured 17/11/2026 on a campaign save, mission 30): the front end is a script the
# game runs in a task, its object at [0x36F4B4]; the script's position (word +0x10) says which screen waits, the
# word +0x24 what for. The video playing: the last .SMK file DOS opened (the bridge's own way, menu_step). In a
# mission: the player's entity record in use (as coop_guest.py). Over the mission, one of the game's screens: the
# bridge's own flag (its menu_step: the 3D stopped or a menu's mouse frame).
#   'HST' + version (1) + state (u8) + mission number (u16, the MISSn file; 0: not known) + video (8 bytes, ASCII,
#   zero-padded: the .SMK playing) + flags (u8: 1 the host is the one choosing, 2 the mission is a custom one, 4 the
#   host is down: his suit burst or his pilot was killed, or the game's death menu came, the mission is over for
#   both, there is no debriefing; 8 the host aborted the mission: the same death menu, he is alive; then, a newer
#   host, TN_COOP_BOX_NOTES not 0: 16 one of the game's Yes / No boxes waits for the host's answer in the mission
#   (Alt+X, Ctrl+Esc, the failed mission's "Abort Mission?": fail_box.py), 32 the host's photo mode holds the mission
#   (his game paused, the state still MISSION_ON), 64 the mission's objectives failed (the game's "Abort Mission?"
#   came by itself: its "shown" flag; with 8, the host said Yes to it: a failed mission, not his own abort))
#   then (a newer host) the frame of the video the game shows (u16; 0xFFFF: no video plays, 0xFFFE: not known), for
#   the guest's window to play the same video in step (scripts/coop_movie.gd)
# An older guest drops what it does not know; an older host sends none (the guest's window then says nothing).
# The video's frame: the game's Smacker player (RAD's library, in the exe at 0x300885) keeps its structure with the
# file's 104-byte header at its start ('SMK2', width, height, frames, rate...) and the next frame to show at +0x370;
# the game shows the one before. Closed (the video over or skipped), the structure is cleared. Measured 18/11/2026
# (English exe, BRIEF30A and SOPHTA): one structure, at 0x733BB8; the counter 15 a second; the frame shown on the
# game's screen = the counter - 1 (or - 2, the screen caught a little later). It holds the first frame about half a
# second (a briefing; its sound loading?) before it goes on.
import os, re, struct, sys, time
from game_addr import ga

TASK, MISSION, RSB = ga(0x36F4B4), ga(0x359708), ga(0x35CD9C)
SUITS, SUIT_N, PILOT_HP = ga(0x3A5608), 0x582, 0x9C   # suit records; +0x9C: its pilot's record (+1 max, +3 now)
NONE, INTRO, MENU, SAVES, LOADING, BASE, BRIEFING, OUTFIT, LAUNCH, MISSION_ON, PAUSED, AFTER = range(12)
# the script's position where a screen waits -> the state (main menu, the saves list, a save loading, the base's
# hall and its briefing room, Mission Outfitting)
SCRIPT = {0x269B: MENU, 0x017A: SAVES, 0x207D: LOADING, 0x0720: BASE, 0x0975: BASE, 0x1A9B: OUTFIT}
# where the script waits on the game's death menu (Replay Mission / Back to Main Menu / Exit). It comes after the
# player's death AND after an aborted mission. The script is RESBABL2.RES's module 'base' (its function 16; a position
# is an offset in that resource): once the mission is over it shows its loading picture (8317, 8327), then if the game
# says the mission failed (0x35B77C) or was aborted (0x35A95C) it goes to that menu: aborted, through 5062 (a fade,
# under 0.1 s); not aborted (his death), through his death's video (8583, then 239 for about 4 s). Measured on
# 02/12/2026, English exe, mission 30: 9 deaths went 230 (the mission) -> 8317, 8327, 8583, 239 -> 5177, 4.4 to 4.7 s
# after his entity cleared; a Ctrl+Esc abort went 8317, 8327, 5062 -> 5177 in 1.1 s; a win 6044 / 6083 (the
# debriefing). The death camera and the pilot's health tell a death sooner but not always: 1 death of 9 gave neither
# (the guest then read "the host is on the debriefing" over the game's death menu)
DEATH_MENU = 0x1439
# an aborted mission: the game's own dword (the script's variable 20: its table of variables at 0x35DBE8), set to 1
# when the player confirms "Abort Mission?" (Ctrl+Esc or the options: 0x283DD5, 0x244B98, 0x2CCB1A) or walks off the
# map (0x289D07), cleared as a mission begins (0x26180D); and the script's position on that way to the death menu
ABORTED, SCRIPT_VAR20, ABORT_PATH = ga(0x35A95C), ga(0x35DBE8) + 20 * 4, 0x13C6
SEND_EVERY = 0.5
SEND_EVERY_VIDEO = 0.25                 # (while a video plays: the guest's window keeps its step from these)
MEMSIZE = 29 * 1024 * 1024
NOTES = os.environ.get('TN_COOP_BOX_NOTES', '1') != '0'     # flags 16, 32, 64
FRAME_AT = 0x370
# Mission Outfitting left for a moment (13/12/2026, launcher (7).log): the script's position is off the screen's while the
# game redraws it (each pick of the host's, each redraw of the bridge's lobby), and the last video opened is still the
# briefing's: it read BRIEFING (6) a dozen times on that screen, the guest's banner saying "the host is watching the
# briefing, you join when he picks the squad" while he picked it, and once more as the launch began. Off that screen
# (and not in a mission) with the video last opened as it was there: still OUTFIT (a redraw, a box of that screen);
# another video opened since (Outfit Complete: the launch's own): LAUNCH. A launch with no video of its own reads
# OUTFIT until the mission begins (the guest's lobby takes no change from the launch on: coop_lobby.py launching).
# The mission loading after the launch: the host's entity in use while the bridge's menu flag still says a game screen
# (the 3D not running yet) read PAUSED (10) for about a second between LAUNCH and MISSION_ON (launcher (7).log
# 23:10:59, 23:13:14): the guest read "The host's game is paused" over the launch. Come from Mission Outfitting and
# before the mission has run once (MISSION_ON seen), for LOAD_HOLD s at most: LAUNCH. (A bridge started with the host
# paused in a mission: PAUSED as before.)
LOAD_HOLD = 5.0
# Off Mission Outfitting with another video than its last one, not in a mission (v5.6 review, 14/12/2026): it read LAUNCH
# for as long as it lasted, with no limit, and before the briefing's own check: the host going back from the outfitting
# screen to the briefing (BRIEFnnA played again) read LAUNCH, the guest's lobby hidden and his changes refused, the
# host's lobby controls hidden. Now a briefing's video really playing there (its frame read) is BRIEFING (the screen's
# redraws, no video playing, stay OUTFIT). LAUNCH lasts through the whole mission load as before (coop_net.gd _map_hold,
# coop_guest.py lobby.launching and the guest's hidden lobby count on it), until the mission begins, a screen of SCRIPT,
# the briefing's video or the mission's end; LAUNCH_MAX s at most against a state stuck there (then LOADING). A short
# bound (8 s after the launch's video) was tried: a load longer than that read LOADING mid-load (fix review, 14/12/2026;
# the gap between the launch's video and the mission was never measured)
LAUNCH_MAX = 120.0


def campaign_no(mission):
    """for the log: ' (campaign 29)' after the MISSn number it says (22), as the launcher and the guest's banner count
    the missions ('' not a campaign mission). 'mission 22' read as stale on a host playing the campaign's Mission 29:
    it is that mission's file, MISS22.RES"""
    try:
        from mission_play import CAMPAIGN
        return ' (campaign %d)' % (CAMPAIGN.index(mission) + 1) if mission in CAMPAIGN else ''
    except Exception:                   # (the log line only: never the host's state)
        return ''


class MovieFrame:
    """the frame the game's video shows: its Smacker structure found once a video (where it was last, else searched)"""

    def __init__(self, g):
        self.g, self.addr, self.name, self.head, self.search_t, self.gave_up_t = g, 0x733BB8, '', b'', 0.0, 0.0

    def _ok(self, a):
        h = self.g.read(a, 24)
        if h[:4] != b'SMK2':
            return None
        w, hh, n = struct.unpack_from('<III', h, 4)
        return h if 0 < w <= 1280 and 0 < hh <= 1024 and 0 < n < 100000 and not (w | hh) & 3 else None

    def frame(self, name):
        if not name:
            self.name = ''
            return 0xFFFF
        now = time.time()
        if name != self.name:
            self.name, self.head, self.search_t, self.gave_up_t = name, b'', 0.0, now + 10.0
        try:
            if not self.head:
                h = self._ok(self.addr)
                if h is None and now - self.search_t > 0.5 and now < self.gave_up_t:
                    self.search_t = now
                    mem = self.g.read(0, MEMSIZE) or b''
                    i = mem.find(b'SMK2')
                    while i >= 0:
                        h = self._ok(i)
                        if h is not None and struct.unpack_from('<I', mem, i + FRAME_AT)[0] <= struct.unpack_from('<I', h, 12)[0]:
                            self.addr = i
                            break
                        h = None
                        i = mem.find(b'SMK2', i + 4)
                if h is None:
                    return 0xFFFE if now < self.gave_up_t else 0xFFFF
                self.head = h                              # (this video's: another one there is another video)
            h = self.g.read(self.addr, 24)
            if h != self.head:
                return 0xFFFF                              # closed: over or skipped
            n = struct.unpack('<I', self.g.read(self.addr + FRAME_AT, 4))[0]
            frames = struct.unpack_from('<I', h, 12)[0]
            return min(max(n - 1, 0), frames - 1)
        except (OSError, struct.error, TypeError):
            return 0xFFFE

    def frames(self):
        """the video's length in frames, from its header (0: not known)"""
        return struct.unpack_from('<I', self.head, 12)[0] if len(self.head) >= 16 else 0


class HostState:
    def __init__(self, g, master, pid_addr, send):
        """g: the game's memory; send(packet): to the guest's window (the bridge's own way: local or through Steam)"""
        self.g, self.master, self.pid_addr, self.send = g, master, pid_addr, send
        self.state, self.last_t, self.was_in, self.seen_t, self.outfitted = NONE, 0.0, False, 0.0, False
        self.said = None
        self.movie = MovieFrame(g)
        self.last_movie, self.last_frame, self.last_frames = '', 0xFFFF, 0   # (the last look: the skip vote's, coop_skip.py)
        self.last_state = None
        self.down = False                       # the host's suit burst in this mission (flag 4)
        self.aborted = False                    # the host aborted this mission (flag 8)
        self.failed = False                     # its objectives failed: the game's own "Abort Mission?" came (flag 64)
        self.why = ''                           # (the log: what said he is down, or aborted, first)
        self.stale = False                      # the death camera's dword already set as this mission began
        self.abort_at = None                    # the game's abort dword (0: not this exe; None: not checked yet)
        self.fail_open = False                  # in this mission, a box seen open while the failed mission's "shown"
        self.fail_no = False                    # flag is set ... and answered No: a later abort (Ctrl+Esc, the
                                                # options) is the host's own, not a Yes to the failed mission's box
        self.outfit_mov = ''                    # the video last opened while Mission Outfitting was seen
        self.in_t, self.played = 0.0, False     # this mission's start; it has run once (LOAD_HOLD)
        self.launch_t0 = None                   # LAUNCH off the outfitting screen: since (LAUNCH_MAX)

    def _u16(self, a):
        return struct.unpack('<H', self.g.read(a, 2))[0]

    def _u32(self, a):
        return struct.unpack('<I', self.g.read(a, 4))[0]

    def _dead(self):
        """the game's death camera is on: the player's (the host's) suit burst. Its dword (the bridge's A_DEATH, found
        by its code: live_bridge.py camera_mort) stays set until the next mission loads. Not found: never down"""
        a = getattr(sys.modules.get('__main__'), 'A_DEATH', None)
        return bool(a) and self._u32(a) != 0

    def _pilot_dead(self, me):
        """his pilot killed: his health at 0. A suit that bursts sets the death camera (_dead), but a pilot killed in
        his suit does not (a blast with his health low: 2 deaths of 7 in hidden tests on 02/12/2026, the guest then read
        "the host is on the debriefing"); his entity stays in use about a second after, read here meanwhile"""
        try:
            p = self._u32(SUITS + SUIT_N * self._u16(self.master + me * 0x25 + 3) + PILOT_HP)
            if not 0x380000 <= p < 0x470000:
                return False
            hmax, hnow = struct.unpack('<HH', self.g.read(p + 1, 4))
            return hmax > 0 and hnow == 0
        except (OSError, struct.error):
            return False

    def _aborted(self, pos):
        """the mission just over was aborted, not lost by his death: what says so ('' nothing). The game's own dword
        (ABORTED), looked for once through the script's table of variables (another exe: not used), or the script seen
        on its abort's way to the death menu (under 0.1 s there: mostly missed)"""
        if self.abort_at is None:
            self.abort_at = ABORTED if self._u32(SCRIPT_VAR20) == ABORTED else 0
        if self.abort_at and self._u32(self.abort_at) == 1:
            if self._fail_shown() and not self.fail_no:
                self.failed = True
                return "the game's abort flag, after its objectives failed"
            return "the game's abort flag"
        return "the script's abort path" if pos == ABORT_PATH else ''

    def _fail_shown(self):
        """the game's "Abort Mission?" of a failed mission came in this mission (fail_box.py: its "shown" flag,
        cleared as a mission starts)"""
        fb = getattr(sys.modules.get('__main__'), 'FAIL_BOX', None)
        try:
            return bool(NOTES and fb) and self.g.read(fb[0], 1) == b'\x01'
        except (OSError, TypeError):
            return False

    def _fail_answer(self):
        """in a mission: the failed mission's box answered No (fail_no). The game's dialog (fail_box.py) clears
        [answered] as it opens and sets it with the answer in the byte after (EN 0x245788: Yes 1, No 0); its "shown"
        flag stays set after a No, so a later box (Ctrl+Esc) reads the same: once a No came, the next Yes is taken for
        the host's own abort (if the game asked again itself, it is said as his abort, not as the failure)"""
        fb = getattr(sys.modules.get('__main__'), 'FAIL_BOX', None)
        if not (NOTES and fb):
            return
        try:
            shown, answered, answer = self.g.read(fb[0], 1), self.g.read(fb[1], 1), self.g.read(fb[1] + 1, 1)
        except (OSError, TypeError):
            return
        if shown != b'\x01':
            self.fail_open = False
        elif answered == b'\x00':
            self.fail_open = True
        elif self.fail_open:
            self.fail_open = False
            if answer == b'\x00':
                self.fail_no = True

    def notes(self, st):
        """flags 16 (a box waits for the host's answer), 32 (his photo mode), 64 (the objectives failed)"""
        if not NOTES:
            return 0
        m = sys.modules.get('__main__')
        f = 0
        if st in (MISSION_ON, PAUSED):
            box = getattr(m, 'boite_attend', None)
            try:
                if st == PAUSED and box and box():
                    f |= 16
            except Exception:
                pass
            ph = getattr(m, 'photo', None)
            if isinstance(ph, dict) and (ph.get('ours') or (ph.get('want') and not ph.get('fail'))):   # (not when
                # the game would not pause for it)
                f |= 32
            if self._fail_shown():
                f |= 64
        elif self.failed:
            f |= 64
        return f

    def _video_frame(self, movie):
        """the frame of the video playing now (MovieFrame: 0xFFFF none, 0xFFFE not known)"""
        return self.movie.frame(movie)

    def _launch(self, movie, now):
        """off the outfitting screen with another video than its last one: LAUNCH until the mission begins (read()),
        LAUNCH_MAX s after it began at most; then False (a state stuck: another screen)"""
        if self.launch_t0 is None:
            self.launch_t0 = now
        return now - self.launch_t0 <= LAUNCH_MAX

    def read(self, menu_flag=False, movie='', now=None):
        now = time.time() if now is None else now
        g = self.g
        me = __import__('coop_guest').host_entity(g, self.pid_addr)   # (never the guest's suit: coop_guest)
        in_mission = me < 0x1000 and g.read(self.master + me * 0x25, 2) == b'\x01\x01'
        t = self._u32(TASK)
        pos = self._u16(t + 0x10) if t else 0
        mission = self._u32(MISSION)
        mission = mission if 0 < mission < 0x10000 else 0
        dead = self._dead()
        if not in_mission and self.was_in and not self.down and not self.aborted:
            why = self._aborted(pos)                    # (before the death menu below: an abort ends there too, and
            if why:                                     # from the loading picture on, the guest reads it)
                self.aborted, self.why = True, why
        if in_mission:
            if not self.was_in:                         # (come from Mission Outfitting: its launch, the mission
                self.in_t, self.played = now, not self.outfitted   # loading; else as before)
            if not menu_flag:
                self.played = True
            st = MISSION_ON if not menu_flag else PAUSED if self.played or now - self.in_t > LOAD_HOLD else LAUNCH
            # no video in a mission: the bridge's name is the last .SMK DOS opened, read while a game screen is over the
            # 3D (its menu flag), so the briefing's or the base's ('SOPHTA' in the log while paused in another mission)
            movie = ''
            if not self.was_in:
                self.stale = dead                       # (set as this mission begins: the last one's death)
            elif not dead:
                self.stale = False
            if not self.was_in or (self.aborted and self.abort_at and self._u32(self.abort_at) == 0):
                # (an abort: said once it is over; kept if his entity reads in use again a moment after the end, the
                # notes flickered; a new mission clears the game's abort dword, 0x26180D)
                self.aborted = self.failed = self.fail_open = self.fail_no = False
            self.was_in, self.outfitted = True, False
            self.launch_t0 = None
            if not self.aborted:
                self._fail_answer()
            dead = dead and not self.stale
            if not self.down and (dead or self._pilot_dead(me)):   # (the death camera rides his suit's torso until
                self.down = True                        # the end; kept: his pilot's record may clear before his entity)
                self.why = 'the death camera' if dead else 'his pilot killed'
        elif pos in SCRIPT:                             # (first: the last video's name stays after it ended)
            st = SCRIPT[pos]
            if st in (MENU, SAVES, BASE, OUTFIT):       # (Mission Outfitting too: after Replay Mission the launch
                self.was_in = self.outfitted = self.down = self.aborted = self.failed = False   # read as the mission's end, the
                self.fail_open = self.fail_no = False
                self.why = ''                           # host down)
            if st == OUTFIT:
                self.outfitted, self.outfit_mov = True, movie
                self.launch_t0 = None
        elif self.outfitted and movie.startswith('BRIEF') and self._video_frame(movie) < 0xFFFE:
            st = BRIEFING                               # back to the briefing: its video playing again (before LAUNCH)
            self.outfitted = False
            self.launch_t0 = None
        elif self.outfitted and movie == self.outfit_mov:
            st = OUTFIT                                 # a redraw of that screen
        elif self.outfitted and self._launch(movie, now):
            st = LAUNCH                                 # Outfit Complete: its video, the mission loading
        elif movie.startswith('BRIEF'):
            st = BRIEFING
        elif movie in ('LGA', 'OPENERA', 'OPENERF'):  # (OPENERF: the French game's opening film)
            st = INTRO
        elif self.was_in:
            st = AFTER                                  # the mission over: its end, the debriefing, back to the base
            dead = dead and not self.stale
            if not self.down and (dead or (pos == DEATH_MENU and not self.aborted)):   # (or his death: no debriefing,
                self.down = True                        # his death's video, then the game's death menu; that menu
                self.why = 'the death camera' if dead else "the game's death menu"   # also ends an abort)
        else:
            st = self.state if self.state not in (NONE, LAUNCH) else LOADING   # (a LAUNCH past LAUNCH_MAX: not kept)
        return st, mission, movie

    def step(self, menu_flag=False, movie=''):
        now = time.time()
        if now - self.last_t < 0.1:
            return
        try:
            st, mission, movie = self.read(menu_flag, movie)
        except (OSError, struct.error):
            return
        self.last_t = now
        fr = self.movie.frame(movie) if st not in (MISSION_ON, PAUSED) else 0xFFFF
        self.last_movie, self.last_frame, self.last_state = movie, fr, st
        self.last_frames = self.movie.frames() if fr < 0xFFFE else 0
        playing = fr < 0xFFFE
        notes = self.notes(st)
        # (said at once when the game leaves its first frame, or when the host is down or has aborted the mission, or
        # a box, his photo mode, the objectives' failure come or go)
        key = (st, mission, movie, playing, 1 <= fr < 0xFFFE, self.down, self.aborted, notes)
        if key != self.said or now - self.seen_t > (SEND_EVERY_VIDEO if playing else SEND_EVERY):
            was = self.said or (None, None, None, None, None, False, False, 0)
            if (key[:3] != was[:3] and st != self.state) or key[5:] != was[5:]:
                note = ((' (the host is down: %s)' % self.why if self.why else ' (the host is down)') if self.down else
                        ' (the host aborted the mission: %s)' % self.why if self.aborted else '')
                camp = '' if self._u32(RSB) else campaign_no(mission)   # (a generated mission: no campaign number)
                print('host state: %d mission %d%s video %r%s' % (st, mission, camp, movie, note), flush=True)
            self.said, self.seen_t, self.state = key, now, st
            if notes != was[7]:
                print('host state: notes %d (16 a box waits, 32 photo mode, 64 objectives failed)' % notes, flush=True)
            flags = (2 if self._u32(RSB) else 0) | (4 if self.down else 0) | (8 if self.aborted else 0) | notes
            self.send(b'HST' + struct.pack('<BBH8sBH', 1, st, mission, movie.encode('ascii', 'replace')[:8], flags, fr))


def bridge_view():
    """what the bridge itself knows (it runs this module): a game screen over the mission, the video playing"""
    import sys
    m = sys.modules.get('__main__')
    cur = getattr(m, 'curseur', None) or {}
    ms = getattr(m, 'menu_step', None)
    return bool(cur.get('menu')), str(getattr(ms, 'mov', '') or '')


PORT = 47836                      # the guest window's host_state.gd (online: through the host window's coop_net.gd)


def tick(guest):
    """coop_guest.py's step, each pass: the host's state sent to his window (made at the first call)"""
    hs = getattr(guest, 'host_state', None)
    if hs is None:
        import coop_guest
        to = ('127.0.0.1', coop_guest.REMOTE_VIEW if guest.remote else PORT)
        hs = guest.host_state = HostState(guest.g, guest.master, guest.pid_addr, lambda pk: guest.s.sendto(pk, to))
        import coop_debrief                               # (his debriefing: 'DBF', coop_debrief.py)
        hs.debrief = coop_debrief.Debrief(guest.g) if coop_debrief.ON else None
    hs.step(*bridge_view())
    import coop_skip                                      # (both players skip the game's videos: 'SKP', coop_skip.py)
    coop_skip.tick(hs, guest)
    if hs.debrief:
        hs.debrief.step(hs, guest.gid, hs.send)

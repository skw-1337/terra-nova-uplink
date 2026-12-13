# Co-op: the game's videos (briefings, the launch and landing films, the scenes between missions, the return to the
# base...) skipped by both players together. While one plays and a guest who can vote is here, both Uplink windows show
# a small line at the bottom ("Press SPACE to skip  0/2"); each player presses his key; once both have, the host's
# bridge skips the video in the game, the way the game itself skips it, and the guest's copy of it (coop_movie.gd)
# stops with the host's (the frame host_state.py sends goes to "no video").
# How the game skips a video (read in the English __FF.EXE, 13/12/2026; its "play a movie", the scripts' native 70,
# at 0x2DC254 in the game's memory): called with "can be skipped" set (the briefings, the opening films: all its own
# calls), it reads the keyboard's events and the three mouse buttons at each frame, and ANY key pressed or ANY button
# ends it (Alt + X there quits the game; a key already held as the video began counts only once let go). After it, it
# empties the keyboard's events: a key still waiting is never seen by the next screen. Called without it (some of the
# scripts' videos), it reads nothing: a key sent then is emptied the same way at its end, nothing happens. Esc is the
# key sent here, as the bridge's "Skip the intro videos" sends it (measured on LGA / OPENERA).
# The host's own keys go to the game through his bridge (Uplink's 'K', 'B', 'C' packets, live_bridge.py handle_input):
# while a vote is open with a guest who votes, the bridge sends the game none of his key presses nor his mouse buttons
# (their releases still go, and Shift / Ctrl / Alt), so the host can no longer skip alone; SPACE, Enter or his left
# button is his vote. With no guest (solo, the guest gone, or an older guest whose window never answers the vote):
# nothing is held back, the game's keys skip as they always did.
# Never a vote: the game's main menu's own animation (HISPLASA: Esc there closes the game) and the intro (LGA, OPENERA,
# OPENERF: the launcher's "Skip the intro videos" has its own way). Not in its last half second either (the press could
# land on the next screen); a video whose skip the game ignores (one played without "can be skipped") is said so, and
# nothing of the host's is held back for the rest of it. Never in the host's menus, his saves list, Mission Outfitting or
# the mission itself (host_state.py's state: the states where coop_movie.gd plays nothing either).
# The line shows only while a guest who votes is here: alone (in the lobby before his friend joins, or with an older
# guest's window), the host's window shows nothing and his keys skip as they always did.
#   host -> both windows  'SKP' + version (1) + the vote's number (u16; a new one for each video) + flags (u8: 1 a vote
#                         is open with a guest who votes, 2 the host voted, 4 the guest voted, 8 the skip was sent to
#                         the game, 16 the game did not take it; 0: no line) + the video (8 bytes, ASCII, zero-padded). Sent when it changes and 4 times a
#                         second while a vote is open (and a second after it closed). Its numbers start at a random
#                         one (a bridge started again never gives a vote the number of one a guest's window pressed for): through the host window's
#                         coop_net.gd (its own line) to the guest's (host_state.gd: his line)
#   guest -> host         'SKV' + the vote's number (u16) + u8 (1 he wants to skip, 0 he only sees it). His window
#                         says it as soon as a vote opens and twice a second while it is open: the same message again
#                         changes nothing, another vote's number is dropped. With no vote open, 'SKV' + 0 + 0 every 2 s:
#                         this guest's window votes. None heard for HEARD_S (an older guest never sends it, or he is
#                         gone): the host alone decides, as before
# TN_COOP_SKIP_VOTE=0: none of it (the host skips alone, as before).
import os, random, struct, threading, time

ON = os.environ.get('TN_COOP_SKIP_VOTE', '1') != '0'
NEVER = ('HISPLASA', 'LGA', 'OPENERA', 'OPENERF')
SKIP_KEY = 0x01                         # Esc
VOTE_KEYS = (0x39, 0x1C, 0xE01C)        # Space, Enter, the keypad's Enter (and the left button: host_button)
MODS = (0x1D, 0xE01D, 0x38, 0xE038, 0x2A, 0x36)
END_FRAMES = 8                          # the video's last frames (15 a second): no vote, no skip sent
AGAIN_S = 1.0                           # the video still there that long after the skip: sent once more...
TRIES = 2                               # ... then the game is taken not to skip this one
SEND_EVERY = 0.25
AFTER_S = 1.0                           # a closed vote said that long after
HEARD_S = 10.0                          # the guest's window counted as voting that long after its last 'SKV'
STUCK_S = 5.0                           # its frame still that long: no vote (never the host's keys held for good if
                                        # the game's player were read as playing when it is not)
OPEN, HOST, GUEST, SENT, CANT = 1, 2, 4, 8, 16
NO_VOTE_STATES = (2, 3, 7, 9, 10)       # host_state.py's MENU, SAVES, OUTFIT, MISSION_ON, PAUSED (coop_movie.gd's own list)


def skippable(name):
    return bool(name) and name.upper() not in NEVER


def packet(num, flags, name):
    return b'SKP' + struct.pack('<BHB8s', 1, num & 0xFFFF, flags & 0xFF, (name or '').encode('ascii', 'replace')[:8])


def parse(pk):
    """'SKP' -> (number, flags, name), None if it is not one"""
    if len(pk) < 15 or pk[:3] != b'SKP' or pk[3] < 1:
        return None
    num, flags = struct.unpack_from('<HB', pk, 4)
    return num, flags, pk[7:15].rstrip(b'\x00').decode('ascii', 'replace')


def vote_packet(num, want):
    return b'SKV' + struct.pack('<HB', num & 0xFFFF, 1 if want else 0)


class Vote:
    """the vote, on the host's side: what the game's video does (step), the host's presses (host_key, host_button),
    the guest's messages (guest_msg). Pure: the skip itself is the caller's (step's answer)"""

    def __init__(self, log=None, start=None):
        self.log = log or (lambda *a: None)
        self.num = random.randrange(0, 0xFFFF) if start is None else start   # (the last vote's number; a vote's is 1..0xFFFF)
        self.open = False
        self.name = ''
        self.host = self.guest = False
        self.sent_t = None              # the skip sent to the game (None: not yet)
        self.tries = 0
        self.cant = False               # the game did not take it: nothing held back for the rest of this video
        self.frame = -1
        self.heard_t = None             # this guest's window's last 'SKV' (None: none, or he left since)
        self.here = False               # a guest is here (joined) and votes: the host's presses are held back
        self.said, self.said_t, self.closed_t = None, 0.0, -1e9
        self.moved_t = 0.0              # when its frame last changed
        self.stuck = None               # (video, frame) given up as stuck: no new vote until it moves

    # ------------------------------------------------------------------ the game's video
    def step(self, now, name, frame, frames, guest_here, state=None):
        """each look at the host's game: name the video playing ('' none), frame its frame (0xFFFF none, 0xFFFE not
        known), frames its length (0 not known), guest_here a guest is joined, state host_state.py's (None not known).
        Returns (the 'SKP' to send or None, True when the skip key must go to the game now)"""
        self.here = bool(guest_here and self.heard_t is not None and now - self.heard_t < HEARD_S)
        press = False
        if state in NO_VOTE_STATES:
            name = ''                                       # (his menus, outfitting, the mission: never a vote)
        if self.open and name != self.name:
            # (another video, even while its frame is not known yet: the old vote never holds his keys over it; the
            # new one opens once its frame is known, below)
            self._close(now, 'another video' if name else 'no video')
        if frame == 0xFFFE:
            pass                                            # (not known this time: as it was)
        elif frame == 0xFFFF or not skippable(name):
            self._close(now, 'its end' if frame == 0xFFFF else 'another video')
        elif not self.open:
            if not (frames and frame >= frames - END_FRAMES) and self.stuck != (name, frame):
                self._begin(now, name, frame)
        elif frame + 30 < self.frame:                       # (the same video from its start again: a new vote)
            self._close(now, 'started again')
            self._begin(now, name, frame)
        if self.open and frame < 0xFFFE:
            if frame != self.frame:
                self.frame, self.moved_t = frame, now
            if frames and frame >= frames - END_FRAMES and self.sent_t is None:
                self._close(now, 'its last frames')         # (a skip now could land on the next screen)
            elif now - self.moved_t > STUCK_S:
                self.stuck = (name, frame)
                self._close(now, 'its frame stands still')
        if frame == 0xFFFF or (self.stuck is not None and self.stuck != (name, frame) and frame != 0xFFFE):
            self.stuck = None
        if self.open and not self.cant:
            if self.sent_t is None:
                if self.host and (self.guest or not self.here):
                    press, self.sent_t, self.tries = True, now, 1
                    self.log('skip vote %d: %s skipped (%s)' % (self.num, self.name, 'both players' if self.guest else
                                                                  'the host alone, no guest voting'))
            elif now - self.sent_t > AGAIN_S:
                if frames and self.frame >= frames - END_FRAMES:
                    pass                                    # (its end is near: it ends by itself)
                elif self.tries < TRIES:
                    press, self.sent_t, self.tries = True, now, self.tries + 1
                else:
                    self.cant = True
                    self.log('skip vote %d: the game did not skip %s (a video it plays to its end)' % (self.num, self.name))
        return self._say(now), press

    def _begin(self, now, name, frame):
        self.num = self.num % 0xFFFF + 1
        self.open, self.name, self.frame, self.moved_t = True, name, frame, now
        self.host = self.guest = self.cant = False
        self.sent_t, self.tries = None, 0

    def _close(self, now, why):
        if self.open:
            self.open = False
            self.closed_t = now
            if self.host or self.guest:
                self.log('skip vote %d: over (%s), host %s, guest %s' % (self.num, why, 'yes' if self.host else 'no',
                                                                         'yes' if self.guest else 'no'))

    def flags(self):
        if not self.open or not self.here:
            return 0                                        # (no guest who votes: no line, on either window)
        return (OPEN | (HOST if self.host else 0) | (GUEST if self.guest else 0) | (SENT if self.sent_t is not None else 0)
                | (CANT if self.cant else 0))

    def _say(self, now):
        key = (self.num, self.flags())
        if self.said is not None and self.said[1] and not key[1]:
            self.closed_t = now                             # (the line goes: said a second more, whatever the reason)
        if key != self.said or (now - self.said_t >= SEND_EVERY and (key[1] or now - self.closed_t < AFTER_S)):
            self.said, self.said_t = key, now
            return packet(self.num, key[1], self.name)
        return None

    # ------------------------------------------------------------------ the players
    def holding(self):
        """the host's presses kept from the game: a vote open, a guest who votes here, the game not refusing it"""
        return self.open and self.here and not self.cant

    def host_key(self, sc, down):
        """a key of the host's (Uplink's 'K'): True when it is NOT sent to the game (a press while holding; SPACE or
        Enter is his vote). Releases and Shift / Ctrl / Alt always go"""
        if not down or sc in MODS or not self.holding():
            return False
        if sc in VOTE_KEYS and not self.host:
            self.host = True
            self.log('skip vote %d: the host wants to skip %s' % (self.num, self.name))
        return True

    def host_button(self, btn, down):
        """a mouse button of the host's (Uplink's 'B' / 'C'): as host_key, the left one his vote"""
        if not down or not self.holding():
            return False
        if btn == 1 and not self.host:
            self.host = True
            self.log('skip vote %d: the host wants to skip %s' % (self.num, self.name))
        return True

    def guest_msg(self, pk, now=None):
        """'SKV' from the guest's window: it votes (any of them); his wish for this vote only"""
        if len(pk) < 6 or pk[:3] != b'SKV':
            return
        num, want = struct.unpack_from('<HB', pk, 3)
        if self.heard_t is None:
            self.log('skip vote: the guest\'s window votes')
        self.heard_t = time.time() if now is None else now
        if want and self.open and num == self.num and not self.guest:
            self.guest = True
            self.log('skip vote %d: the guest wants to skip %s' % (self.num, self.name))

    def guest_left(self):
        """he left (or stopped answering): his vote with him; his window says again that it votes when he comes back"""
        self.heard_t, self.here, self.guest = None, False, False


def press_skip(post_key, lock=None, mods=None):
    """the skip key to the game: Esc down, up 60 ms later (on a timer: never the caller's loop held). mods: the
    bridge's ordre_mods: the host's Shift, Ctrl and Alt let go in the game around it and pressed again after if he still
    holds them (else the key reaches DOSBox as Alt + Esc, a window switch, or Ctrl + Esc; the game's video loop reads
    Alt + X as quit)"""
    pris = None
    if mods is not None:
        try:
            pris = mods()
        except Exception:
            pris = None
    def key(down):
        try:
            if lock is not None:
                with lock:
                    post_key(SKIP_KEY, down)
            else:
                post_key(SKIP_KEY, down)
        finally:
            if not down and mods is not None:
                mods(pris or [])                            # (always: the bridge's Ctrl / Alt held back until this)
    key(True)
    t = threading.Timer(0.06, key, (False,))
    t.daemon = True
    t.start()


def tick(hs, guest, now=None):
    """host_state.py's tick: the vote stepped on what HostState read last; its 'SKP' sent the HST way"""
    if not ON or not getattr(guest, 'remote', False):        # (online only: the host's line is his coop_net.gd's)
        return
    sv = getattr(hs, 'skip', None)
    if sv is None:
        sv = hs.skip = Vote(log=lambda *a: print(*a, flush=True))
    now = time.time() if now is None else now
    pk, press = sv.step(now, getattr(hs, 'last_movie', ''), getattr(hs, 'last_frame', 0xFFFF),
                        getattr(hs, 'last_frames', 0), bool(getattr(guest, 'joined', False)), getattr(hs, 'last_state', None))
    if press:
        import sys
        m = sys.modules.get('__main__')
        pkey = getattr(m, 'post_key', None)
        if pkey is not None:
            press_skip(pkey, getattr(m, 'touches', None), getattr(m, 'ordre_mods', None))
    if pk is not None:
        hs.send(pk)


def of(guest):
    """the vote of the bridge's guest (None: no guest, no vote yet)"""
    hs = getattr(guest, 'host_state', None) if guest is not None else None
    return getattr(hs, 'skip', None) if hs is not None else None

# Uplink's window kept in front of the game's DOSBox window (live_bridge.py devant), the rules apart from Windows so
# they can be checked offline (test_keep_front.py).
#   The launcher keeps DOSBox restored right under Uplink's window (KeepGameBehind: the bridge photographs the game's
# menus from it, PrintWindow, which a minimized window can't give). The bridge used to put Uplink back only when
# DOSBox had the keyboard focus. A DOSBox window raised without the focus (SDL resetting its window at a video mode
# change, such as the game's 320 x 400 screen of its boxes and pause, or another program restoring windows) then stayed
# over a windowed Uplink: the launcher leaves it there too (it only moves it when minimized or out of place), and the
# player saw the game's "Abort Mission?" box in DOSBox's window, over Uplink's (laptop host, 13/12/2026). A fullscreen
# Uplink in front is "always on top" (barre_loop), so DOSBox could not come over it there.
#   Now: DOSBox above Uplink in the windows' order: put right under it again, never activated (the focus stays where
# it is, another application's too); DOSBox with the focus: also Uplink brought back in front, as before. Said in the
# log, at most once every LOG_EVERY s, with what the game was doing then (ctx: its video mode, a game screen or the
# 3D, the co-op guest's last join or leave). The fight seen as a guest rejoined (13/12/2026 20:34, laptop host) came
# with the host's death a second after the join (20:34:36 joined, 20:34:37 dead: the death camera, then the death
# menu, each a video mode change of DOSBox): the join itself moves no window (nothing in the bridge or the host's
# Uplink touches a window on a join). The next log line says which it was.
#   Its window: the largest visible top-level window of the process with no owner and not a tool window (main_window):
# the first one Windows listed could be DOSBox's console or a popup of Godot's, and the wrong window was put back.
#   Its order and barre_loop's "always on top" (Uplink's window, on another thread) are read and set under one lock
# (ORDER_LOCK): Uplink's flag read here, then changed by barre_loop before DOSBox was put after it, put DOSBox over it
# (or made it "always on top" itself). DOSBox's own move is posted to its thread (asynchronous): the next turn
# (0.25 to 0.5 s) checks the order again.
#   Another application brought in front (the player's Alt+Tab to the launcher, for its STOP): barre_loop takes
# Uplink's "always on top" off, and HWND_NOTOPMOST puts it at the top of the ordinary windows, over the launcher that
# had just been given the focus: the fullscreen host window stayed in front and STOP could not be reached (13/12/2026).
# Now Uplink goes right under that window (set_topmost's fg), unless it is "always on top" itself (then it is over
# Uplink anyway; after it Uplink would become "always on top" again) or one of the game's or Uplink's own (fg None:
# devant() gives DOSBox's focus back to Uplink, and Uplink's own popups stay with it). Not only as the flag goes off:
# a turn that lands while the Alt+Tab switcher or the taskbar is in front ("always on top", explorer's: Uplink not put
# after it) left Uplink at the top of the ordinary windows, and the next turn, the launcher in front, saw the flag
# already off: Uplink stayed over the launcher (laptop review, 13/12/2026). Now every turn, an ordinary window of
# another application in front and below Uplink: Uplink put right under it. Never under the desktop (a click on the
# wallpaper makes explorer's Progman / WorkerW the window in front, and it is the bottom one: Uplink put after it went
# behind the wallpaper; desk(h): that window).
#   A move Windows refuses (DOSBox run as administrator: a program can't move a more privileged one's windows) or
# that never holds: after TRIES turns in a row with DOSBox still over Uplink, the moves stop for BACKOFF s (doubled
# each time, to BACKOFF_MAX), said once each time; the 'activate' (Uplink given the focus back) goes on.
import threading
LOG_EVERY = 5.0
HWND_NOTOPMOST = -2
HWND_TOPMOST = -1
SWP_FLAGS = 0x0001 | 0x0002 | 0x0010 | 0x4000      # no size, no move, not activated, posted to its thread
TRIES, BACKOFF, BACKOFF_MAX = 8, 2.0, 60.0
ORDER_LOCK = threading.Lock()
SKIP_CLASSES = ('ConsoleWindowClass', 'IME', 'MSCTFIME UI', 'tooltips_class32')


def main_window(wins, titled=False):
    """the process's main window among its visible top-level ones [(handle, title, class, area, owned, tool)] in the
    order Windows lists them: no console, no IME; titled: with a title; those with no owner and not tool windows first,
    then the largest (the first of equal ones); None if none"""
    ok = [w for w in wins if w[2] not in SKIP_CLASSES and not (titled and (not w[1] or 'IME' in w[1] or 'MSCTF' in w[1]))]
    if not ok: return None
    best = max(range(len(ok)), key=lambda i: (not ok[i][4] and not ok[i][5], ok[i][3], -i))
    return ok[best][0]


def restack(u, dos, up, ptr=lambda v: v, lock=ORDER_LOCK):
    """DOSBox's window right under Uplink's (u: user32, ptr: the handle type of its calls), under the lock barre_loop
    takes for Uplink's "always on top": True when Windows took every call"""
    with lock:
        ok = True
        if u.GetWindowLongW(dos, -20) & 8:                 # (DOSBox "always on top": not any more)
            ok = bool(u.SetWindowPos(dos, ptr(HWND_NOTOPMOST), 0, 0, 0, 0, SWP_FLAGS)) and ok
        dessus = bool(u.GetWindowLongW(up, -20) & 8)       # (Uplink "always on top", barre_loop)
        ok = bool(u.SetWindowPos(dos, ptr(insert_after(up, dessus)), 0, 0, 0, 0, SWP_FLAGS)) and ok
    return ok


DESKTOP_CLASSES = ('Progman', 'WorkerW')     # (explorer's desktop: its wallpaper and icons, the bottom window)


def set_topmost(u, hw, want, ptr=lambda v: v, lock=ORDER_LOCK, fg=None, prev=None, desk=None):
    """Uplink's window "always on top" or not (barre_loop), its flag read and set under the lock. fg: the window in
    front, another application's (None: none, or the game's or Uplink's own): Uplink taken off the top goes right
    under it, not over it; and every turn while Uplink is not wanted on top and that window is an ordinary one below
    Uplink (prev: GetWindow(h, GW_HWNDPREV), see over). desk(h): h is the desktop (never put under it). True when
    Uplink was put under fg this turn"""
    if fg and desk is not None and desk(fg):
        fg = None
    with lock:
        top = bool(u.GetWindowLongW(hw, -20) & 8)
        if top != want:
            u.SetWindowPos(hw, ptr(HWND_TOPMOST if want else HWND_NOTOPMOST), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)
        if not want and fg and fg != hw and not u.GetWindowLongW(fg, -20) & 8 and \
                (top or (prev is not None and over(fg, hw, prev))):
            u.SetWindowPos(hw, ptr(fg), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)
            return True                                    # (put under fg: UnderLog)
    return False


# Uplink put under another application's window brought in front (set_topmost True): said in the host's log, at most
# once every UNDER_EVERY s (the turns between counted: '+N since'), with that window's title (cut to TITLE_MAX characters) and class
# only: nothing else of the player's (14/12/2026: to tell, from the log, which window took Uplink's place). The same
# window as the last line said: its title not said again ("the same window"; a title can hold a mail's subject or a
# name, and host logs go into bug reports: COOP.md says the log has it).
UNDER_EVERY, TITLE_MAX, CLASS_MAX = 5.0, 40, 64


def clip(s, n):
    """s on one line, printable characters only, at most n characters ('...' at the end when cut)"""
    s = ''.join(ch if ch.isprintable() else ' ' for ch in (s or '')).strip()
    return s if len(s) <= n else s[:n - 3].rstrip() + '...'


class UnderLog:
    def __init__(self, log, every=UNDER_EVERY):
        self.log, self.every = log, every
        self.said_t, self.quiet, self.last = None, 0, None

    def say(self, now, title, cls):
        """Uplink went under the window (title, cls) this turn: said unless said less than every s ago (whatever the
        window: never a line a turn); True when said"""
        w = (clip(title, TITLE_MAX), clip(cls, CLASS_MAX))
        if self.said_t is not None and now - self.said_t < self.every:
            self.quiet += 1
            return False
        more = ' (+%d since)' % self.quiet if self.quiet else ''
        what = 'the same window' if w == self.last else '"%s"' % w[0]   # (a title said once, not every 5 s)
        self.log('keep_front: under %s [%s]%s' % (what, w[1], more))
        self.said_t, self.quiet, self.last = now, 0, w
        return True


def over(up, dos, prev, limit=4000):
    """True when the window dos is above the window up in the windows' order (prev(h): the window just above h, 0 or
    None at the top: GetWindow(h, GW_HWNDPREV))"""
    if not up or not dos or up == dos: return False
    h = prev(up)
    while h and limit > 0:
        if h == dos: return True
        h = prev(h)
        limit -= 1
    return False


def insert_after(up, up_topmost):
    """where DOSBox goes to be right under Uplink: after Uplink's window; Uplink "always on top": at the top of the
    ordinary windows (after a topmost window, DOSBox would become topmost itself)"""
    return HWND_NOTOPMOST if up_topmost else up


class KeepFront:
    def __init__(self, log, every=LOG_EVERY, ctx=None):
        self.log, self.every = log, every
        self.ctx = ctx                        # (what the game was doing, for the log line: '' or ', video mode ...')
        self.said_t, self.quiet, self.last = None, 0, None
        self.n = 0                            # (times put back, for the tests and the log)
        self.tries, self.wait_until, self.wait_s = 0, 0.0, BACKOFF   # (moves that did not hold: see TRIES)
        self.moved = False                    # a move asked last turn

    def refused(self, now):
        """Windows refused the move (SetWindowPos 0): counted as TRIES at once"""
        self.tries = TRIES - 1
        self._missed(now)

    def _missed(self, now):
        self.tries += 1
        if self.tries >= TRIES:
            self.wait_until = now + self.wait_s
            self.log('DOSBox\'s window could not be put under Uplink\'s (%d tries; DOSBox run as administrator?): '
                     'tried again in %.0f s' % (self.tries, self.wait_s))
            self.wait_s = min(BACKOFF_MAX, self.wait_s * 2)
            self.tries = 0

    def step(self, now, up, dos, fg_is_dos, dos_over, dos_iconic=False, up_iconic=False, fg_none=False):
        """what to do this turn: a set of 'restack' (DOSBox right under Uplink, not activated) and 'activate' (Uplink
        brought in front with the focus). up / dos: the windows (None: not found); fg_is_dos: DOSBox's process has the
        focus; dos_over: DOSBox above Uplink (over); a minimized DOSBox is never over. Uplink minimized by the player: the
        windows' order is left alone (a minimized window is at the bottom: everything is over it). fg_none: no window
        has the focus (as a window is being made again): Uplink takes it, as before, not said"""
        act = set()
        if not up: return act
        if fg_none: act.add('activate')
        if fg_is_dos: act.add('activate')
        want = dos and not dos_iconic and not up_iconic and (fg_is_dos or dos_over)
        if self.moved and want and dos_over:
            self._missed(now)                 # (moved last turn, over again: it did not hold)
        elif self.moved and not dos_over:
            self.tries, self.wait_s = 0, BACKOFF
        self.moved = False
        if want and now >= self.wait_until:
            act.add('restack')
            self.moved = True
        if fg_is_dos or 'restack' in act:
            self.n += 1
            why = 'it had the focus' if fg_is_dos else 'over Uplink\'s window'
            if self.said_t is None or now - self.said_t >= self.every:
                more = ' (+%d since)' % self.quiet if self.quiet else ''
                try:
                    why += self.ctx() if self.ctx else ''
                except Exception:
                    pass
                self.log('DOSBox came in front: put Uplink back (%s)%s' % (why, more))
                self.said_t, self.quiet = now, 0
            else:
                self.quiet += 1
        return act

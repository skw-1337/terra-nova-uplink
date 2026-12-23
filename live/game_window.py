# The game's window out of sight while nobody looks at it (TN_HIDE_WINDOW: auto, 1 or 0; the launcher's hide_window).
#
# DOSBox's window lies behind Uplink's for the whole game, and DOSBox shows every picture of the game in it from the very
# thread that runs the game. On a small graphics chip that Uplink keeps busy, each showing waits for the chip, and DOSBox
# forgets any wait over 20 ms: the whole game runs in slow motion (a laptop's Intel chip, 23/12/2026: 0.67 s of game a
# second, 60 % of that thread inside Windows' BitBlt). While Uplink draws the mission itself, nobody sees those pictures.
# With an EMPTY REGION (SetWindowRgn) the window has no point left to show them on: 1.00 s a second on that same chip.
# Only the game's speed is repaired: Uplink's own pictures a second stay what they were.
#
# An empty region, not a hidden window (ShowWindow 0, as fast): for Windows the window stays "visible", at its place and
# in the taskbar. The bridge, the launcher and Terra Nova Plus, public ones too, find it as before, and it closes when it
# is asked to; a hidden one is found by none of them and has to be killed.
#
# A photo of it (the game's own pages: menus, films, options, help; live_bridge.py, grab) is black meanwhile. So it is
# away only while the 3D of a mission runs, given back for everything else (turn), and a photo is only taken of a picture
# DOSBox has drawn since (photo): its last one, from before, comes back with the window and stays for 20 to 50 ms.
#
# auto: only where the game is seen to run slow (clock), and tried before it is believed. Away, does the clock come back?
# Shown again, is it slow again? (Where it comes and goes, in a fight: the next slow moment, does it last with the window
# there, and end as the window goes?) Then: away for the rest of this game, and written down for the next ones on that
# graphics chip and at that size of Uplink's window (FILE). A PC that was only busy for a few seconds keeps its window, and
# nothing is written. What is written is a head start, no more: the first seconds of 3D of each game are measured again
# with the window there. A slow one: away at once. Three right ones in a row: the line goes out of the file.
#
# The region stays on the window when the program that put it there dies, and the game is then heard and not seen. So the
# window only goes away while a second process sleeps beside the bridge (guard): it wakes when the bridge ends, however it
# ends, and gives the window back. And a bridge that starts gives back first what an earlier one left (left_behind).
#
# The launcher closed during a game, then Uplink's window: nobody is left to close the game, as the launcher would. The
# bridge does it then (live_bridge.py), or the second process when the bridge is gone too: only if no launcher of that
# folder is open (one may have been opened again, and that game is its own: launcher_open), only if Uplink was closed and
# did not crash (its exit code), and never a game the player started himself (the launcher gives no TN_LAUNCHER for one).
#
# A co-op guest's window follows the game's clock, and catches up on a slow one at 4 % a second only, holding every view
# meanwhile: 5 s of slow motion were 33 s of jerks. So the host sends him no view for a third of a second once the game
# is right again (guest_waits), and his clock starts afresh, as after a pause.
import ctypes, os, subprocess, sys, threading, time

SLICE = 1.0              # s: the game's clock is laid beside the real one over slices of play of this long
SLOW, ROW = 0.95, 3      # slower than this, this many slices in a row: slow motion
GOOD, EVEN = 0.97, 0.04  # as it should be again; or clearly better, and as much from the first second on
STILL, GAP = 0.35, 0.5   # s: the clock standing still, a turn of the bridge this late: no play (a box, a load, the PC asleep)
SETTLE = 0.3             # s after the window went or came back: not measured yet
AGAIN = 0.5              # s of running 3D before the window goes away
DEAF = 1.5               # s without a turn of the bridge's loop: the window back (Uplink's own view stands still too)
REST, MISSES = 30.0, 4   # s before another try after one for nothing (then twice as long...), and how many a game
TRIES = 12               # how many in all
NEW_WAIT, NEW_MAX = 0.25, 1.0     # s: the wait for a new picture in one photo; past that long, any picture will do
MARK = (1, 2, 3)         # the mark's colour (R, G, B): the game has 64 steps a colour, never these
LATE, WAIT = 60.0, 0.3   # ms the game's clock has got behind; s without a view for a co-op guest then (over his 250 ms)
FILE = os.path.join(os.environ.get('APPDATA') or os.path.dirname(os.path.abspath(__file__)),
                    'Godot', 'app_userdata', 'Terra Nova Uplink', 'slow_motion.txt')
HEAD = ('# On these graphics chips the game ran in slow motion while its window, behind Uplink\'s, was being drawn. Uplink keeps\n'
        '# that window out of sight during the missions (hide_window in TerraNovaUplink.ini: auto, 1 always, 0 never).\n'
        '# The game\'s clock beside the real one, before -> after. Delete this file to have it measured again.\n')


class Windows:
    """What is asked of Windows. No driver, nothing put into DOSBox: ordinary calls on a window, those any program has"""
    def __init__(self):
        import ctypes.wintypes as wt
        self.wt, P, I, R = wt, ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(wt.RECT)
        self.u, self.g = ctypes.WinDLL('user32'), ctypes.WinDLL('gdi32')     # (its own: the bridge's have their own types)
        for lib, name, res, args in (
                (self.u, 'SetWindowRgn', I, (P, P, wt.BOOL)), (self.u, 'GetWindowRgnBox', I, (P, R)),
                (self.u, 'GetWindowThreadProcessId', wt.DWORD, (P, ctypes.POINTER(wt.DWORD))),
                (self.u, 'GetWindowRect', wt.BOOL, (P, R)), (self.u, 'GetClientRect', wt.BOOL, (P, R)),
                (self.u, 'IsWindowVisible', wt.BOOL, (P,)), (self.u, 'IsIconic', wt.BOOL, (P,)),
                (self.u, 'GetForegroundWindow', P, ()), (self.u, 'GetDC', P, (P,)), (self.u, 'ReleaseDC', I, (P, P)),
                (self.u, 'SendMessageTimeoutW', P, (P, wt.UINT, P, P, wt.UINT, wt.UINT, P)),
                (self.u, 'PostMessageW', wt.BOOL, (P, wt.UINT, P, P)),
                (self.g, 'CreateRectRgn', P, (I, I, I, I)), (self.g, 'CreateSolidBrush', P, (wt.DWORD,)),
                (self.g, 'SelectObject', P, (P, P)), (self.g, 'DeleteObject', wt.BOOL, (P,)),
                (self.g, 'PatBlt', wt.BOOL, (P, I, I, I, I, wt.DWORD)), (self.g, 'GdiFlush', wt.BOOL, ())):
            f = getattr(lib, name)
            f.restype, f.argtypes = res, args

    def owner(self, h):
        """the process of that window; 0: it is gone"""
        q = self.wt.DWORD()
        self.u.GetWindowThreadProcessId(h, ctypes.byref(q))
        return q.value

    def away(self, h):
        """out of sight: a region, with nothing in it (asked of Windows alone: never waits for the game). A no is asked three
        times: of two that look at the very same instant, one can be told that there is no region (measured, 1 in 300)"""
        r = self.wt.RECT()
        return any(self.u.GetWindowRgnBox(h, ctypes.byref(r)) == 1 for _ in range(3))

    def put(self, h, away):
        """out of sight, or whole again (waits for the game's own thread, as a photo does)"""
        r = self.g.CreateRectRgn(0, 0, 0, 0) if away else None
        ok = bool(self.u.SetWindowRgn(h, r, True))
        if r and not ok: self.g.DeleteObject(r)              # (the window has it otherwise)
        return ok

    def mark(self, h):
        """a few points of a colour the game does not have, in the middle: gone with its next picture"""
        r = self.wt.RECT()
        self.u.GetClientRect(h, ctypes.byref(r))
        dc = self.u.GetDC(h) if r.right >= 16 and r.bottom >= 16 else None
        if not dc: return False
        br = self.g.CreateSolidBrush(MARK[0] | MARK[1] << 8 | MARK[2] << 16)
        old = self.g.SelectObject(dc, br)
        ok = bool(self.g.PatBlt(dc, r.right // 2 - 4, r.bottom // 2 - 4, 8, 8, 0x00F00021))     # (PATCOPY)
        self.g.SelectObject(dc, old); self.g.DeleteObject(br); self.g.GdiFlush(); self.u.ReleaseDC(h, dc)
        return ok

    def unseen(self, up, h):
        """nobody can be looking at the game's window: Uplink's is on the screen, over its middle, and the game's is not in
        front. (Its middle, not all of it: Uplink's may be the smaller one, and an edge that shows around it is no page)"""
        u = self.u
        if not up or not u.IsWindowVisible(up) or u.IsIconic(up) or u.IsIconic(h) or u.GetForegroundWindow() == h:
            return False
        a, b = self.wt.RECT(), self.wt.RECT()
        if not u.GetWindowRect(up, ctypes.byref(a)) or not u.GetWindowRect(h, ctypes.byref(b)): return False
        x, y = (b.left + b.right) // 2, (b.top + b.bottom) // 2
        return a.left <= x < a.right and a.top <= y < a.bottom

    def answers(self, h, ms):
        """the game takes its messages (WM_NULL, SMTO_ABORTIFHUNG)"""
        return bool(self.u.SendMessageTimeoutW(h, 0, None, None, 2, ms, None))

    def shut(self, h):
        """asked to close, as by its X (WM_CLOSE: what the launcher's STOP sends it)"""
        return bool(self.u.PostMessageW(h, 0x0010, None, None))

    def hold(self, mark):
        """a mark of that name held until this program ends (a named mutex, nobody's to wait for): see held"""
        f = ctypes.WinDLL('kernel32').CreateMutexW
        f.restype, f.argtypes = ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_int, ctypes.c_wchar_p]
        return bool(f(None, False, mark))


def marked(im):
    """the mark still in that photo (rows, columns, R G B)"""
    return tuple(int(v) for v in im[im.shape[0] // 2, im.shape[1] // 2]) == MARK


class Pace:
    """The game's clock beside the real one (1.0: as it should be), a slice of play after the other in `last` (`end`: the
    last third of a second of it alone). One in which the clock stood still, went back or was not looked at for a while is
    no play: all is counted again from there."""
    def __init__(self):
        self.drop()

    def drop(self):
        self.t, self.last, self.end, self.late = None, [], 1.0, 0.0       # (late: ms behind since it was all counted again)

    def feed(self, now, clk):
        """the slice just ended, None in the middle of one"""
        if self.t is None or clk < self.clk or now - self.t > GAP or (clk == self.clk and now - self.moved > STILL):
            self.last = []
            self.t = self.t0 = self.t1 = self.moved = self.t_ = now
            self.clk = self.c0 = self.c1 = self.c_ = clk
            self.late = 0.0
            return None
        if clk != self.clk: self.moved = now
        self.t, self.clk, self.late = now, clk, (now - self.t_) * 1000.0 - (clk - self.c_)
        if now - self.t0 < SLICE - 0.33: self.t1, self.c1 = now, clk
        if now - self.t0 < SLICE: return None
        r = (clk - self.c0) / 1000.0 / (now - self.t0)
        self.end = (clk - self.c1) / 1000.0 / (now - self.t1)
        self.t0, self.c0 = now, clk
        self.last = self.last[-7:] + [r]
        return r


def rows(path=None):
    """[(chip, what was measured)] of the file"""
    try:
        with open(path or FILE, encoding='utf-8') as f:
            return [tuple(l.rstrip('\n').rsplit(' = ', 1)) for l in f if ' = ' in l and not l.startswith('#')]
    except (OSError, UnicodeError):
        return []


def known(chip, path=None):
    """an earlier game ran in slow motion on that graphics chip, and its window out of sight cured it"""
    return any(c == chip for c, _ in rows(path))


def keep(chip, slow, good, path=None):
    return write([r for r in rows(path) if r[0] != chip][-7:] + [(chip, '%.2f -> %.2f, %s' % (slow, good, time.strftime('%Y-%m-%d')))], path)


def forget(chip, path=None):
    return write([r for r in rows(path) if r[0] != chip], path)


def write(all_, path=None):
    path = path or FILE
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path + '.tmp', 'w', encoding='utf-8') as f: f.write(HEAD + ''.join('%s = %s\n' % r for r in all_))
        os.replace(path + '.tmp', path)
        return True
    except OSError:
        return False


class GameWindow:
    """The game's window, for one bridge. clock() comes from its loop, turn() and photo() from its menus' thread.
    after(): (the launcher's mark, Uplink's process), for the second process: see guard."""
    def __init__(self, h, game, mode='auto', log=print, win=None, path=None, quiet=False, after=lambda: ('', 0)):
        self.h, self.game, self.mode, self.log, self.path, self.after = h, game, mode, log, path, after
        self.w = win or Windows()
        self.quiet = quiet                     # (a demo recorded or played, a benchmark: nothing is tried in the middle)
        self.phase = 'sure' if mode == '1' else 'watch'      # watch, first (written down), try (away), check (shown), sure, off
        self.chip, self.pace, self.rest, self.misses, self.slow, self.good = '', Pace(), 0.0, 0, 0.0, 0.0
        self.once, self.tries = False, 0       # (once: a slow moment ended as the window went away, but not to be back with it)
        self.live, self.since, self.out, self.was = False, None, False, False     # (out: away now; was: once in this game)
        self.moved, self.heard, self.new_t = 0.0, None, None
        self.run, self.late = Pace(), False                  # (all the time: how far the game's clock has got behind ours)
        self.proc, self.ready, self.starts, self.start_t = None, threading.Event(), 0, 0.0
        self.w.hold(looked_after(game))                      # (for the second process of an earlier bridge: guard)
        if mode == '1': self.log('game window: out of sight during the missions (hide_window = 1)')

    # ---- the bridge's loop
    def clock(self, clk, now=None):
        """each turn of the loop, with the game's clock (ms): is the game slow, and is its window why?"""
        now = time.perf_counter() if now is None else now
        self.heard = now
        self.run.feed(now, clk)
        if self.late and now - self.moved > WAIT:            # (made good: guest_waits)
            self.late = False
            self.run.drop()
        if self.phase in ('sure', 'off') or self.quiet: return
        if not self.live or now - self.moved < SETTLE or self.out != (self.phase == 'try'):
            self.pace.drop(); return
        r = self.pace.feed(now, clk)
        if r is None: return
        last = self.pace.last
        if self.phase == 'watch':
            n = ROW + (2 if self.once else 0)
            if len(last) >= n and max(last[-n:]) < SLOW and self.pace.end < SLOW and now >= self.rest:         # (slow still)
                self.slow = sum(last[-ROW:]) / ROW
                self.tries += 1
                self.go('try', 'the game runs slow (its clock at %.2f of the real one): its window out of sight, to see' % self.slow)
            elif self.once and r >= SLOW and len(last) > ROW and max(last[-ROW - 1:-1]) < SLOW:
                self.once = False                            # (such a moment ends by itself too)
        elif self.phase == 'first':                          # (slow in an earlier game: and in this one?)
            if r < SLOW: self.go('sure', 'slow with it, as in an earlier game (%.2f): out of sight during the missions' % r)
            elif len(last) >= ROW:                           # (not on one: a mission runs right while its view still opens)
                forget(self.chip, self.path)
                self.go('watch', 'right with it (%.2f), slow in an earlier game: not written down any more' % r)
        elif self.phase == 'try' and len(last) >= 2:
            self.good = min(last[-2:])
            better, even = self.good - self.slow >= (1 - self.slow) / 2, max(last[-2:]) - self.good <= EVEN
            if self.good < GOOD and better and not even and len(last) < 4:
                return                                       # (much better, but for a stumble of the PC: a second or two more)
            if self.good < GOOD and not (better and even):
                self.misses += 1                             # (no better, or only by and by: something else has ended)
                self.rest = now + REST * 2 ** (self.misses - 1)
                self.again('no faster without its window (%.2f): the window is not why' % self.good)
            elif self.once: self.sure('slow with it, two times (%.2f)' % self.slow)
            else: self.go('check')
        elif self.phase == 'check':
            if r < SLOW and r - self.slow < (self.good - self.slow) / 2: self.sure('slow with it (%.2f, then %.2f)' % (self.slow, r))
            elif len(last) >= ROW:                           # (slow by moments only: this chip, or another program at work?
                self.once = True                             # The next one is left alone for longer: one that ends as the
                self.again('right with its window too by now (%.2f): its next slow moment will tell' % r)      # window goes)

    def again(self, why):
        if self.misses >= MISSES or self.tries >= TRIES: self.rest = float('inf')         # (enough of them for this game)
        self.go('watch', why)

    def sure(self, why):
        kept = keep(self.chip or '?', self.slow, self.good, self.path)
        self.go('sure', '%s, right without (%.2f): out of sight during the missions from now on%s' % (
            why, self.good, '' if kept else ' (not written down for the next game: no room for it)'))

    def go(self, phase, why=None):
        self.phase = phase
        self.pace.drop()
        if why: self.log('game window: ' + why)

    def chip_is(self, name):
        """the graphics chip Uplink draws with and the size of its window (its 'GPUN' packet): a laptop has two chips, and
        only one of them may be too small; a smaller window may leave it the time. Another one: measured again"""
        name = ' '.join(name.split())[:120]
        if not name or name == self.chip: return
        old, self.chip = self.chip, name
        if self.mode != 'auto' or self.phase == 'off' or (self.phase != 'watch' and not old): return
        self.misses, self.tries, self.rest, self.once = 0, 0, 0.0, False
        if known(name, self.path):
            self.go('sure' if self.quiet else 'first', 'an earlier game was slow with it on this chip (%s)' % name)
        elif self.phase != 'watch': self.go('watch', 'measured again (%s)' % name)

    # ---- the menus' thread
    def turn(self, live, up, now=None):
        """each turn of that thread. live: the 3D of a mission runs, and nothing of the game's window is needed; up:
        Uplink's window"""
        now = time.perf_counter() if now is None else now
        if not live: self.since = None
        elif self.since is None: self.since = now
        self.live = bool(live and now - self.since >= AGAIN)
        use = self.phase in ('try', 'sure')
        if not use and not self.was: return                  # (nothing asked of Windows on a PC that needs none of it)
        want = use and self.live and self.heard is not None and now - self.heard < DEAF and self.guarded(now) \
            and self.w.unseen(up, self.h)
        away = self.w.away(self.h)
        if want and not away and self.w.owner(self.h) == self.game and self.w.answers(self.h, 50):    # (busy: next turn)
            self.was = True                                  # (first: a call that waits, and another thread's photo meanwhile)
            if self.w.put(self.h, True):
                self.late = self.run.late > LATE
                away, self.moved, self.new_t = True, now, None
        elif away and not want:
            self.back(now)
            away = False
        self.out = away

    def guest_waits(self, now=None):
        """the game was slow and has just got right (its window gone away): no view to a co-op guest for a moment"""
        return self.late and self.out and (time.perf_counter() if now is None else now) - self.moved < WAIT

    def back(self, now):
        """whole again, with the mark on its old picture"""
        t = time.perf_counter()
        self.w.put(self.h, False)
        now += time.perf_counter() - t                       # (it waits for the game: a busy one, for longer than NEW_MAX)
        self.out, self.moved = False, now
        self.new_t = now if self.w.mark(self.h) else now - NEW_MAX + 0.1        # (no mark: a tenth of a second instead)

    def photo(self, grab):
        """grab(), of a picture drawn since the window is there again; None: not yet"""
        if not self.was: return grab()                       # (as if none of this existed)
        t = time.perf_counter()
        if self.w.away(self.h): self.back(t)
        while True:
            im = grab()
            if im is None or self.w.away(self.h): return None                    # (gone away meanwhile: a black photo)
            if self.new_t is None: return im
            now = time.perf_counter()
            if now - self.new_t >= NEW_MAX or (self.new_t >= self.moved and not marked(im)):
                self.new_t = None
                return im
            if now - t > NEW_WAIT: return None
            time.sleep(0.004)

    # ---- the second process
    def guarded(self, now):
        """it is there, and has said so. (Started when first needed: a second Python is 10 MB and a moment of a slow PC)"""
        p = self.proc
        if p is not None and p.poll() is None: return self.ready.is_set()
        if self.starts and now - self.start_t < 5.0 * self.starts: return False
        if self.starts >= 3:
            self.phase = 'off'                               # (the loop's own to change otherwise: go())
            self.log('game window: stays in sight, the process that would give it back does not stay up')
            return False
        self.starts, self.start_t = self.starts + 1, now
        ready = self.ready = threading.Event()
        try:
            self.proc = p = guard_start(self.h, self.game, *self.after())
        except OSError as ex:
            self.log('game window: its guard: %r' % (ex,))
            return False

        def hear():
            try:
                if p.stdout.read(1): ready.set()
            except (OSError, ValueError):
                pass
        threading.Thread(target=hear, daemon=True).start()
        return False

    def close(self, secs=0.0):
        """the bridge ends: given back here if the game answers (else by the second process, a moment later). secs: tried
        again for that long (the bridge goes on without all this)"""
        self.phase = 'off'
        end = time.perf_counter() + secs
        try:
            while self.was and self.w.away(self.h):
                if self.w.answers(self.h, 300) and self.w.put(self.h, False): return
                if time.perf_counter() >= end: return
                time.sleep(0.05)                             # (a game hung for 5 s: Windows says so at once, no 300 ms)
        except Exception:
            pass


def looked_after(game):
    """the name of the mark a bridge holds for that game"""
    return 'Terra Nova Uplink, the game %d' % game


def held(mark):
    """a program holds the mark of that name (gone with it, however it ends)"""
    k = ctypes.WinDLL('kernel32', use_last_error=True)
    k.OpenMutexW.restype, k.OpenMutexW.argtypes = ctypes.c_void_p, [ctypes.c_uint, ctypes.c_int, ctypes.c_wchar_p]
    k.CloseHandle.argtypes = [ctypes.c_void_p]
    m = k.OpenMutexW(0x00100000, False, mark)                # (SYNCHRONIZE)
    if m: k.CloseHandle(m)
    return bool(m) or ctypes.get_last_error() != 2           # (2: there is none)


def launcher_open(mark):
    """a launcher of that folder is open, whichever: each holds a mark of that name for as long as it runs (its Main). Not
    asked of the one that started the game: it may have been closed and opened again, and that one looks after the game"""
    return held(mark)


def left_behind(h, win=None, log=print):
    """a bridge's first act: the window back, if one stopped dead left it away"""
    w = win or Windows()
    if not w.away(h): return False
    log('game window: left out of sight by an earlier bridge: given back')
    return w.put(h, False)


def guard_start(h, game, mark='', up=0):
    """guard() in a process of its own, with no window and no console (pythonw: the launcher's STOP, which ends the bridges
    it finds, does not take it for one of them), and nothing of the bridge's: not its sockets, not its output, not its folder"""
    exe = os.path.join(os.path.dirname(sys.executable), 'pythonw.exe')
    return subprocess.Popen([exe if os.path.exists(exe) else sys.executable, '-I', '-S', os.path.abspath(__file__), '--guard',
                             str(h), str(game), str(os.getpid()), mark, str(up)], stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, close_fds=True,
                            cwd=os.environ.get('SystemRoot') or None, creationflags=0x08000000)       # (CREATE_NO_WINDOW)


def guard(h, game, bridge, mark='', up=0):
    """The second process: asleep until the bridge or the game ends. The bridge first: the game's window given back, if it
    is still that game's, and looked at again for a second and a half (a game busy with something else answers late).
    Then, for a game a launcher started (mark: see launcher_open; up: Uplink's process), it waits for Uplink to be closed: no
    launcher open by then, and no other bridge on that game (the launcher starts one by itself when the first ends in its
    first seconds, and the first one's Uplink, a still picture by then, is the player's to close), the game is asked to
    close, nobody else would. After a crash of Uplink's the game is left, its window there, for the launcher's next PLAY."""
    k = ctypes.WinDLL('kernel32')
    k.OpenProcess.restype = ctypes.c_void_p
    k.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    k.WaitForMultipleObjects.argtypes = [ctypes.c_uint, ctypes.c_void_p, ctypes.c_int, ctypes.c_uint]
    k.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    over = lambda p, ms=0: k.WaitForSingleObject(p, ms) == 0
    w = Windows()                                            # (SYNCHRONIZE: to wait for their end; Uplink's: and its exit code)
    game_, bridge_, up_ = (k.OpenProcess(a, False, p) if p > 0 else None for a, p in ((0x100000, game), (0x100000, bridge), (0x101000, up)))
    if not game_: return
    if bridge_:                                              # (else: the bridge is already gone)
        os.write(1, b'.')
        if k.WaitForMultipleObjects(2, (ctypes.c_void_p * 2)(game_, bridge_), False, 0xFFFFFFFF) == 0: return      # (the game has ended)
    for _ in range(15):
        if w.owner(h) != game: return
        if w.away(h): w.put(h, False)
        if over(game_, 100): return
    while mark and up_:
        if over(up_):
            code = ctypes.c_uint(1)
            k.GetExitCodeProcess(up_, ctypes.byref(code))
            if code.value == 0 and not launcher_open(mark) and not held(looked_after(game)) and w.owner(h) == game: w.shut(h)
            return
        if over(game_, 500): return


if __name__ == '__main__' and sys.argv[1:2] == ['--guard']:
    guard(*(int(a) for a in sys.argv[2:5]), sys.argv[5], int(sys.argv[6]))

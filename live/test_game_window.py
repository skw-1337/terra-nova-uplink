# Checks of game_window.py (the game's window out of sight while nobody looks at it): on made-up clocks and a made-up
# Windows, what `auto` sees, tries, believes and remembers (a chip too small, one that is slow only in the fights, a PC
# busy for a moment, a PC slow for another reason, a fast one: not one call), what it measures again in the next games and
# for another size of window, when the window comes back (a page, a pause, a loop that stands still, Uplink gone), when a
# co-op guest is sent no view, that no black or old picture is ever photographed; then on Windows, with a real window (never
# shown) of a program of the test's own: the bridge ended by force five times, the game first, both guards' ends, and who
# closes the game when Uplink ends: closed or crashed, its launcher open, closed, or opened again.
#   python live/test_game_window.py        (exit 0 = all passed; nothing on the screen, no game: offline)
import ctypes
import os
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)


def a_game():
    """a program with a window it never shows, and answers for"""
    import ctypes.wintypes as wt
    u = ctypes.WinDLL('user32')
    u.CreateWindowExW.restype = ctypes.c_void_p
    u.CreateWindowExW.argtypes = [wt.DWORD, wt.LPCWSTR, wt.LPCWSTR, wt.DWORD] + [ctypes.c_int] * 4 + [ctypes.c_void_p] * 4
    h = u.CreateWindowExW(0, 'Static', 'a game', 0x00CF0000, 0, 0, 640, 480, None, None, None, None)
    print(h, flush=True)
    m = wt.MSG()
    while u.IsWindow(ctypes.c_void_p(h)) and u.GetMessageW(ctypes.byref(m), None, 0, 0) > 0: u.DispatchMessageW(ctypes.byref(m))


def a_bridge(h, game, mark='', up=0):
    """a bridge that puts that window away and keeps it so (its loop and its menus' thread in one)"""
    import game_window
    w = game_window.Windows()
    w.unseen = lambda up, h: True                          # (the test's window is on no screen)
    gw = game_window.GameWindow(int(h), int(game), '1', win=w, log=lambda m: None, after=lambda: (mark, int(up)))
    said = False
    while True:
        gw.clock(0); gw.turn(True, 1)
        if gw.out and not said:
            said = True
            print('away', flush=True)
        time.sleep(0.01)


def a_launcher(mark):
    """an open launcher: it holds its folder's mark, as its Main does"""
    k = ctypes.WinDLL('kernel32')
    k.CreateMutexW.restype, k.CreateMutexW.argtypes = ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_int, ctypes.c_wchar_p]
    print('open' if k.CreateMutexW(None, False, mark) else 'no mark', flush=True)
    sys.stdin.readline()


if sys.argv[1:2] == ['--game']: a_game(); sys.exit()
if sys.argv[1:2] == ['--bridge']: a_bridge(*sys.argv[2:])
if sys.argv[1:2] == ['--launcher']: a_launcher(sys.argv[2]); sys.exit()
if sys.argv[1:2] == ['--uplink']: sys.exit(int(sys.stdin.readline() or 1))             # (it ends with the code it is told)

import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('game_window')
import game_window  # noqa: E402
test_guard.seal()

fails = []


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok: fails.append(what)


class Fake:
    """Windows, made up: one window, its region, what calls were made"""
    def __init__(self):
        self.region, self.calls, self.seen, self.pid = False, 0, True, 7

    def owner(self, h): self.calls += 1; return self.pid
    def away(self, h): self.calls += 1; return self.region
    def put(self, h, away): self.calls += 1; self.region = away; return True
    def mark(self, h): self.calls += 1; return True
    def unseen(self, up, h): self.calls += 1; return bool(up) and self.seen
    def answers(self, h, ms): return True
    def hold(self, mark): self.held = mark


class Guard:
    """its second process, made up"""
    def __init__(self): self.code, self.stdout = None, self
    def poll(self): return self.code
    def read(self, n): return b'.'


guards = []


def start(h, game, mark, up):
    guards.append(Guard())
    return guards[-1]


game_window.guard_start = start
FILE = game_window.FILE


class Play:
    """a game played in made-up time: speed(away, t) = the pace of its clock; a turn of the loop every 8 ms, of the menus'
    thread every 48"""
    def __init__(self, speed, mode='auto', chip='Small Chip', **kw):
        self.t, self.clk, self.speed, self.log = 100.0, 5000.0, speed, []
        self.w = Fake()
        self.gw = game_window.GameWindow(1, 7, mode, log=self.log.append, win=self.w, **kw)
        self.live, self.up, self.loop, self.runs, self.k = True, 1, True, True, 0
        self.away_s = 0.0
        if chip: self.gw.chip_is(chip)

    def go(self, secs, until=None):
        """plays; until(self): stops there. The time it took"""
        t0 = self.t
        while self.t - t0 < secs:
            self.t += 0.008; self.k += 1
            if self.runs: self.clk += 8.0 * self.speed(self.w.region, self.t)
            if self.w.region: self.away_s += 0.008
            if self.loop: self.gw.clock(int(self.clk) // 4 * 4, self.t)          # (a clock that goes by steps)
            if self.k % 6 == 0:
                self.gw.turn(self.live, self.up, self.t)
                time.sleep(0)
                if self.gw.proc is not None: self.gw.ready.wait(1)               # (its thread's word)
            if until and until(self): break
        return self.t - t0


small = lambda away, t: 1.0 if away else 0.67

# the pace
p = game_window.Pace()
got = [p.feed(10 + i * 0.008, i * 8) for i in range(700)]
check('a clock that goes as it should: %s' % ['%.2f' % r for r in p.last], len(p.last) == 5 and all(abs(r - 1) < 0.02 for r in p.last))
p.feed(10 + 700 * 0.008 + 0.6, 700 * 8 + 600)
check('a turn that comes 0.6 s late: counted again from there', p.last == [])
p = game_window.Pace(); t = 0.0
for i in range(300): p.feed(i * 0.008, min(i, 200) * 8)
check('a clock that stands still: no slow slice', p.last == [] or min(p.last) > 0.9)
p.feed(3.0, 5)
check('a clock that goes back: counted again from there', p.last == [])

# a PC that needs none of it
f = Play(lambda away, t: 1.0, chip='Big Chip')
f.go(600)
check('a fast PC, ten minutes: %d calls to Windows, %d log lines, no file' % (f.w.calls, len(f.log)),
      f.w.calls == 0 and not f.log and not guards and not os.path.exists(FILE))
f = Play(lambda away, t: 0.965 + 0.03 * (int(t * 3) % 2))
f.go(300)
check('a clock a hair late (0.965 to 0.995): nothing tried', f.gw.phase == 'watch' and f.w.calls == 0)

# a chip too small
s = Play(small)
d = s.go(30, lambda s: s.gw.phase == 'sure')
check('a chip too small: seen and believed in %.1f s (%.1f of them already at the right speed)' % (d, s.away_s),
      d < 9 and s.away_s > 1.5 and len(guards) == 1)
s.go(60)
check('and out of sight from then on', s.w.region and s.gw.out)
check('written down for that chip: %r' % game_window.rows(), game_window.known('Small Chip') and not game_window.known('Big Chip'))
check('said in the log: %d lines' % len(s.log), len(s.log) == 2 and all(l.startswith('game window: ') for l in s.log))
s2 = Play(small)
d = s2.go(5, lambda s: s.w.region)
check('the next game: its first second measured with the window there, out of sight %.2f s after its 3D has started' % d,
      1.4 < d < 1.8 and s2.gw.phase == 'sure' and s2.gw.tries == 0)
s2.live = False; s2.go(2); s2.live = True; d = s2.go(5, lambda s: s.w.region)
check('... %.2f s after each page from then on' % d, d < 0.7)
s2 = Play(lambda away, t: 1.0 if away or t < 101.6 else 0.67); d = s2.go(12, lambda s: s.w.region)
check('... a start that runs well for 1.6 s, the view still opening (the laptop, 23/12: a good second): away after %.2f s all the same, still written' % d,
      d < 3 and s2.gw.phase == 'sure' and game_window.known('Small Chip'))
s3 = Play(small, chip='Big Chip'); s3.go(2.5)
check('the same PC with its other chip: not', not s3.w.region and s3.w.calls == 0)
s4 = Play(small, chip=None); s4.go(2)
s4.gw.chip_is('  Small   Chip\n'); s4.go(2)
check('its chip told late: out of sight from there', s4.w.region)

# written down, and right by now: another driver, or a line that was wrong
n = game_window.keep('Cured Chip, 1920x1080', 0.7, 1.0) and game_window.keep('Other Chip', 0.7, 1.0)
c = Play(lambda away, t: 1.0, chip='Cured Chip, 1920x1080'); c.go(60)
check('written down but right in this game: the line taken out, the others kept, not one call (%s)' % c.log[-1:],
      n and c.gw.phase == 'watch' and not c.w.calls and not game_window.known('Cured Chip, 1920x1080') and game_window.known('Other Chip') and game_window.known('Small Chip'))
c = Play(lambda away, t: 1.0 if t < 110 else small(away, t), chip='Other Chip'); c.go(9); n = game_window.known('Other Chip'); c.go(30)
check('... slow later in the same game: seen and written down again', not n and c.gw.phase == 'sure' and game_window.known('Other Chip'))

# another size of Uplink's window, another chip: measured again
c = Play(lambda away, t: 1.0 if away or c.small_ else 0.67, chip='Laptop Chip, 1920x1080'); c.small_ = False; c.go(20)
c.small_ = True; c.gw.chip_is('Laptop Chip, 1280x720'); d = c.go(20)
check('a smaller window, where it has the time: whole again, and nothing written for that size', not c.w.region and c.gw.phase == 'watch'
      and game_window.known('Laptop Chip, 1920x1080') and not game_window.known('Laptop Chip, 1280x720'))
c.small_ = False; c.gw.chip_is('Laptop Chip, 1920x1080'); d = c.go(20, lambda s: s.w.region)
check('... the large one again: known, away after %.2f s' % d, d < 1.8 and c.gw.phase == 'sure')
c.gw.chip_is('Laptop Chip, 1920x1080'); c.go(1); check('... the same said again (every 5 s): nothing changes', c.w.region and c.gw.phase == 'sure')
c.gw.chip_is('Laptop Chip, 1600x900'); d = c.go(20, lambda s: s.gw.phase == 'sure')
check('... a third one, slow as well: seen and believed in %.1f s' % d, d < 9 and game_window.known('Laptop Chip, 1600x900'))
for i in range(20): game_window.keep('Resized, %dx700' % i, 0.7, 1.0)
check('its window made larger by hand twenty times: %d lines in all' % len(game_window.rows()), len(game_window.rows()) == 8)
for r_ in game_window.rows(): game_window.forget(r_[0])
check('the file emptied: none left', game_window.rows() == [])
game_window.keep('Small Chip', 0.67, 1.0)

# a co-op guest: no view for a moment once the game is right again after slow motion, so that his clock starts afresh
c = Play(small); c.go(5, lambda s: s.w.region); held = [c.gw.guest_waits(c.t)]
d = c.go(2, lambda s: not s.gw.guest_waits(s.t)); c.go(5, lambda s: s.gw.guest_waits(s.t))
check('a co-op guest: no view for %.2f s as the game gets its pace back, once' % d, held == [True] and 0.25 < d < 0.36 and not c.gw.guest_waits(c.t))
c.live = c.runs = False; c.go(3); c.live = c.runs = True; c.go(5, lambda s: s.w.region)
check('... again after a page (half a second of slow motion)', c.gw.guest_waits(c.t))
c = Play(lambda away, t: 1.0, mode='1'); c.go(5, lambda s: s.w.region); c.go(0.1)
check('... not where the game was never slow (hide_window = 1)', c.w.region and not c.gw.guest_waits(c.t))

# one that is slow only when there is much to draw (a fight): so many s in 20, with the window
for secs, tries in ((12, 1), (6, 2)):
    s5 = Play(lambda away, t: 1.0 if away or (t - 100) % 20 > secs else 0.67, chip='Fights %d' % secs)
    d = s5.go(120, lambda s: s.gw.phase == 'sure')
    check('slow %d s in 20 only: believed after %.0f s, %d tries (%s)' % (secs, d, s5.gw.tries, s5.log[-1:]),
          s5.gw.phase == 'sure' and s5.gw.tries == tries and game_window.known('Fights %d' % secs))

# cured, but for a stumble of the PC in the very seconds that are measured: looked at for a second or two more
for rates, chip in (((0.9,), 'Stumble 1'), ((1.0, 0.92), 'Stumble 2')):
    gone = []

    def stumbles(away, t, rates=rates, gone=gone):
        if not away: return 0.67
        if not gone: gone.append(t + game_window.SETTLE)     # (its first second without the window, its second one...)
        return (rates + (1.0,) * 9)[min(8, max(0, int(t - gone[0])))]
    s5 = Play(stumbles, chip=chip); d = s5.go(60, lambda s: s.gw.phase == 'sure')
    check('right without its window but for a second at %.2f: believed in %.1f s, %d try' % (min(rates), d, s5.gw.tries),
          d < 12 and s5.gw.tries == 1 and game_window.known(chip))
s5 = Play(lambda away, t: 0.67 if not away else 1.0 if int(t * 2) % 4 < 2 else 0.88, chip='Never Even'); d = s5.go(20, lambda s: s.gw.misses)
check('one that never gets even: given back %.1f s after it went away, nothing written' % s5.away_s, 3.5 < s5.away_s < 5.5 and not game_window.known('Never Even'))

# what brings it back
for what, set_, unset in (('a page, a box, a pause', lambda s: setattr(s, 'live', False), lambda s: setattr(s, 'live', True)),
                          ('Uplink out of sight or behind', lambda s: setattr(s.w, 'seen', False), lambda s: setattr(s.w, 'seen', True)),
                          ('no window of Uplink', lambda s: setattr(s, 'up', None), lambda s: setattr(s, 'up', 1))):
    set_(s); d = s.go(1, lambda s: not s.w.region)
    check('%s: back after %.0f ms' % (what, d * 1000), d < 0.06)
    s.go(3); check('... and stays', not s.w.region)
    unset(s); d = s.go(3, lambda s: s.w.region)
    check('... over: away again after %.2f s' % d, 0 < d < 0.7)
s.loop = False; d = s.go(5, lambda s: not s.w.region)
check('the bridge\'s loop stands still: back after %.1f s' % d, 1.4 < d < 1.7)
s.loop = True; s.go(1); check('... it goes on: away again', s.w.region)
s.w.region = False; s.go(0.1); check('given back by another program while nobody looks: away again', s.w.region)
s.w.pid = 8; s.w.region = False; s.go(1); check('the window is another program\'s by now: left alone', not s.w.region)
s.w.pid = 7; s.go(0.2)
s.gw.proc.code = 1; d = s.go(1, lambda s: not s.w.region)
check('its guard gone: back after %.0f ms' % (d * 1000), d < 0.06)
s.go(20); check('... another one started, away again', s.gw.starts == 2 and s.w.region)
for i in range(6): s.gw.proc.code = 1; s.go(20)
check('... guards that never stay: %d started, the window left in sight' % s.gw.starts, s.gw.starts == 3 and not s.w.region and s.gw.phase == 'off')
s = Play(small, mode='1', chip='Third Chip'); s.go(1)
check('hide_window = 1: at once, and nothing written', s.w.region and not game_window.known('Third Chip'))
s.gw.close(); check('the bridge ends: whole again', not s.w.region)
s.w.region = True; asked = []; s.w.answers = lambda h, ms: asked.append(ms); t = time.perf_counter(); s.gw.close(0.6)
check('a game that hangs, tried for 0.6 s (a fault in it): asked %d times, no loop at full speed' % len(asked), 3 < len(asked) < 15 and 0.5 < time.perf_counter() - t < 1.0)
s.w.answers = lambda h, ms: True; s.w.put = lambda h, away: asked.append(0) and False; t = time.perf_counter(); s.gw.close(0.3)
check('a window that Windows does not give back: not tried for ever', time.perf_counter() - t < 0.8)

# what must not be believed
b = Play(lambda away, t: 0.5 if 101 < t < 105.7 else 1.0, chip='Busy PC')
b.go(60)
check('a PC busy for 4.7 s: tried, given back, nothing written (%s)' % b.log[-1:], not b.w.region and b.gw.phase == 'watch' and not game_window.known('Busy PC'))
b = Play(lambda away, t: 0.5 if (t - 100) % 9 < 2.6 else 1.0, chip='Bursts PC')
b.go(1800)
check('a PC busy 2.6 s in 9, half an hour: tried %d times, not believed, nothing written' % b.gw.tries,
      b.gw.phase != 'sure' and not b.w.region and b.gw.tries <= game_window.TRIES and not game_window.known('Bursts PC'))
b = Play(lambda away, t: 0.7, chip='Slow PC')
b.go(900)
check('a PC slow for another reason: tried %d times in 15 min, %.0f s in all, then left' % (b.gw.misses, b.away_s),
      b.gw.misses == game_window.MISSES and b.gw.rest == float('inf') and not b.w.region and b.away_s < 15 and not game_window.known('Slow PC'))
b.gw.chip_is('Slow PC, 1280x720'); b.go(10)
check('... another size of window: tried again', b.gw.tries == 1)
b = Play(lambda away, t: 1.0, chip='Pauses')
for i in range(200):
    b.runs = b.live = i % 2 == 0; b.go(1.3)
check('200 pauses and boxes: nothing tried', b.gw.phase == 'watch' and b.w.calls == 0)
b = Play(small, chip='Demo', quiet=True); b.go(60)
check('a demo or a benchmark: nothing tried in the middle', b.w.calls == 0)

# the photos: as DOSBox answers, its old picture first, the mark over it, then its new one
try:
    import numpy as np
except ImportError:
    np = None
if np is not None:
    page = lambda v: np.full((48, 84, 3), v, np.uint8)
    s = Play(small, mode='1'); s.go(1)
    old, new, black = page(90), page(200), page(0)
    back = [None]

    def put(h, away, real=s.w.put):
        back[0] = None if away else time.perf_counter()
        return real(h, away)

    def photo_at(after):
        """a grab() of a game that shows its page `after` s after the window is back"""
        def grab():
            if s.w.region: return black
            if time.perf_counter() - back[0] >= after: return new
            im = old.copy(); im[20:28, 38:46] = game_window.MARK
            return im
        return grab
    s.w.put = put
    for after in (0.0, 0.03, 0.12):
        s.w.region = True
        t = time.perf_counter(); im = s.gw.photo(photo_at(after)); d = time.perf_counter() - t
        check('a photo of a window out of sight, its page %d ms later: the new page after %d ms' % (after * 1000, d * 1000),
              im is new and after <= d < after + 0.06)
    s.w.put = lambda h, away: (time.sleep(1.1), put(h, away))[1]; s.w.region = True; grab = photo_at(0.06); im = s.gw.photo(grab)
    while im is None: im = s.gw.photo(grab)
    check('a game busy for 1.1 s as its window is given back: the new page still, not the old picture', im is new); s.w.put = put
    s.w.region = True; t = time.perf_counter(); grab = photo_at(9); im = s.gw.photo(grab)
    check('a game that shows nothing new: no photo for now', im is None and time.perf_counter() - t < 0.4)
    while im is None: im = s.gw.photo(grab)
    d = time.perf_counter() - t
    check('... its last picture after %.1f s, never a black one' % d, 0.95 < d < 1.4 and im[0, 0, 0] == 90)
    s.w.region = True; s.w.mark = lambda h: False; t = time.perf_counter(); im = s.gw.photo(photo_at(0.0))
    check('no mark could be made: the photo a tenth of a second later', im is new and 0.09 < time.perf_counter() - t < 0.2)
    f = Play(lambda away, t: 1.0, chip='Big Chip'); one = object()
    check('never away in this game: the photo as it always was, not one call more', f.gw.photo(lambda: one) is one and f.w.calls == 0)
else:
    print('(no numpy: the photos not checked)')

# a real window, never shown, and the real second process
if os.name == 'nt':
    import ctypes.wintypes as wt
    w, k = game_window.Windows(), ctypes.WinDLL('kernel32')
    me = os.path.abspath(__file__)
    quiet = dict(stdout=subprocess.PIPE, creationflags=0x08000000, text=True)
    game = subprocess.Popen([sys.executable, me, '--game'], **quiet)
    h = int(game.stdout.readline())
    check('a real window of another program, never shown', w.owner(h) == game.pid and not w.u.IsWindowVisible(h) and not w.away(h))

    class Told:
        """Windows, one of its answers wrong: "no region" (0) for a window that has one, asked by two at the same instant"""
        said = [0, 1]
        def GetWindowRgnBox(self, h, r): return self.said.pop(0) if self.said else 0
    w.u, real = Told(), w.u
    check('told once that a window out of sight has no region: asked again', w.away(h) and not w.away(h))
    w.u = real

    def children(pid):
        """the processes that one started and that still run"""
        class PE(ctypes.Structure):
            _fields_ = [('size', wt.DWORD), ('usage', wt.DWORD), ('pid', wt.DWORD), ('heap', ctypes.c_size_t), ('mod', wt.DWORD),
                        ('threads', wt.DWORD), ('parent', wt.DWORD), ('pri', wt.LONG), ('flags', wt.DWORD), ('exe', ctypes.c_wchar * 260)]
        k.CreateToolhelp32Snapshot.restype = ctypes.c_void_p
        k.CloseHandle.argtypes = [ctypes.c_void_p]
        s = k.CreateToolhelp32Snapshot(2, 0)
        e, out = PE(), []
        e.size = ctypes.sizeof(PE)
        more = k.Process32FirstW(ctypes.c_void_p(s), ctypes.byref(e))
        while more:
            if e.parent == pid: out.append((e.pid, e.exe))
            more = k.Process32NextW(ctypes.c_void_p(s), ctypes.byref(e))
        k.CloseHandle(s)
        return out

    def gone(pid, secs=5.0):
        t = time.time()
        while time.time() - t < secs:
            q = k.OpenProcess(0x00100000, False, pid)
            if not q: return time.time() - t
            r = k.WaitForSingleObject(ctypes.c_void_p(q), 0); k.CloseHandle(q)
            if r == 0: return time.time() - t
            time.sleep(0.02)
        return None

    times = []
    for i in range(5):
        b = subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid)], **quiet)
        said = b.stdout.readline().strip()
        ok = said == 'away' and w.away(h)
        kids = children(b.pid)
        time.sleep(0.05 * i)
        b.kill(); t = time.perf_counter()                    # (TerminateProcess: no atexit, no word)
        while w.away(h) and time.perf_counter() - t < 5: time.sleep(0.001)
        times.append((time.perf_counter() - t) * 1000)
        left = [g for g, exe in kids if gone(g) is None]
        if not ok or left or not any('python' in e.lower() for _, e in kids):
            check('run %d: said %r, its processes %r, still there %r' % (i, said, kids, left), False)
    check('the bridge ended by force, five times: the window back after %s ms, its guard gone too' % ', '.join('%.0f' % t for t in times),
          max(times) < 2000 and not w.away(h))
    # the guard ended first, by force: the bridge gives the window back, starts another
    b = subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid)], **quiet)
    b.stdout.readline()
    kid = [g for g, exe in children(b.pid) if 'python' in exe.lower()][0]
    q = k.OpenProcess(1, False, kid); k.TerminateProcess(ctypes.c_void_p(q), 1); k.CloseHandle(q)
    t = time.perf_counter()
    while w.away(h) and time.perf_counter() - t < 5: time.sleep(0.001)
    check('its guard ended by force: back after %.0f ms' % ((time.perf_counter() - t) * 1000), not w.away(h) and time.perf_counter() - t < 1)
    b.kill(); b.wait()
    # both at once, by force: the next bridge's first act
    b = subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid)], **quiet)
    b.stdout.readline()
    w.put(h, False)
    b.kill(); b.wait(); time.sleep(0.2)
    w.put(h, True)
    said = []
    check('left away by both: the next bridge gives it back first', game_window.left_behind(h, log=said.append) and not w.away(h) and len(said) == 1)
    check('... and does nothing to a window left whole', not game_window.left_behind(h, log=said.append) and len(said) == 1)
    # the game ends first: its guard does not stay
    b = subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid)], **quiet)
    b.stdout.readline()
    kid = [g for g, exe in children(b.pid) if 'python' in exe.lower()][0]
    game.kill(); game.wait()
    d = gone(kid)
    check('the game ends first: its guard goes (%s s)' % ('%.2f' % d if d is not None else 'never'), d is not None and d < 1)
    b.kill(); b.wait()

    # Uplink's end, the launcher's, the bridge's, in every order: who is left to close the game
    MARK = 'Terra Nova Uplink, test %d' % os.getpid()
    prog = lambda *a: subprocess.Popen([sys.executable, me] + list(a), stdin=subprocess.PIPE, **quiet)

    def launcher():
        q = prog('--launcher', MARK)
        q.stdout.readline()
        return q

    def over(q, word=None):
        """one ended: told so (with its code), or by force"""
        if word is None: q.kill()
        else: q.communicate(word + '\n')
        q.wait()

    l, l2 = launcher(), launcher()
    seen = [game_window.launcher_open(MARK)]
    for q in (l, l2): over(q, 'end'); seen.append(game_window.launcher_open(MARK))
    l = launcher(); over(l); seen.append(game_window.launcher_open(MARK))
    check('a launcher of the folder: found while one of two is open, not after, nor one ended by force: %r' % seen, seen == [True, True, False, False])

    def play_out(what, steps, closes, own=False):
        """steps: L the launcher closed, N another one opened, U Uplink closed by the player, X Uplink crashes, B the bridge
        ended by force, R another bridge on that game, . the guard given the time to be done with the window"""
        ls, up, more = [launcher()], prog('--uplink'), []
        game = subprocess.Popen([sys.executable, me, '--game'], **quiet)
        h = int(game.stdout.readline())
        b = subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid), '' if own else MARK, str(up.pid)], **quiet)
        b.stdout.readline()
        kids = [g for g, exe in children(b.pid) if 'python' in exe.lower()]
        back = 9.0
        for x in steps:
            if x == 'L': over(ls.pop(), 'end')
            elif x == 'N': ls.append(launcher())
            elif x == 'U': over(up, '0')
            elif x == 'X': over(up)
            elif x == '.': time.sleep(1.8)
            elif x == 'R':
                more = [prog('--uplink')]
                more.insert(0, subprocess.Popen([sys.executable, me, '--bridge', str(h), str(game.pid), MARK, str(more[0].pid)], **quiet))
                more[0].stdout.readline()
            elif x == 'B':
                b.kill(); t = time.perf_counter()
                while w.away(h) and game.poll() is None and time.perf_counter() - t < 5: time.sleep(0.001)
                back = time.perf_counter() - t
        try: code = game.wait(2.5 if closes else 3.5)
        except subprocess.TimeoutExpired: code = None
        waits_on = code is None and not own and up.poll() is None                  # (for Uplink's end: its last job)
        stays = [g for g in kids if gone(g, 2.0) is None] if not waits_on else []
        check('%s: its window back after %.0f ms, the game %s' % (what, back * 1000, 'still there' if code is None else 'closed (code %d)' % code),
              back < 2 and code == (0 if closes else None) and len(kids) == 1 and not stays)
        for q in ls + [game, b, up] + more:
            q.kill(); q.wait()

    play_out('the launcher closed, the bridge dies, Uplink still there', 'LB.', False)
    play_out('... then Uplink closed', 'LB.U', True)
    play_out('... then Uplink crashes', 'LB.X', False)
    play_out('the bridge dies, the launcher closed after it, then Uplink', 'B.LU', True)
    play_out('the launcher closed, then Uplink, the bridge dead just after', 'LUB', True)
    play_out('the launcher, Uplink and the bridge all by force', 'LXB', False)
    play_out('the launcher closed and opened again, PLAY ends the bridge, then Uplink', 'LNBX', False)
    play_out('... Uplink, then the bridge', 'LNXB', False)
    play_out('... and Uplink closed by the player', 'LNB.U', False)
    play_out('the launcher open: the bridge dies, then Uplink closed', 'B.U', False)
    play_out('the bridge dies, the launcher starts another and is closed, then the first one\'s Uplink', 'B.RLU', False)
    play_out('the player\'s own game, all of them gone', 'LUB', False, own=True)

print('FAILED: %d' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

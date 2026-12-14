# Checks of keep_front.py (Uplink's window kept in front of the game's DOSBox window, live_bridge.py devant) against
# made-up windows' orders: DOSBox raised over Uplink without the focus put right under it again and never activated,
# DOSBox with the focus also Uplink brought back, another application in front left alone, a minimized DOSBox or
# Uplink left alone, Uplink "always on top", the log line said at most once every 5 s; its main window picked (not a
# console, not a popup), the order and barre_loop's "always on top" under one lock, moves that never hold or are
# refused kept off a while.
#   python live/test_keep_front.py        (exit 0 = all passed; no window, no game: offline)
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('keep_front')
import keep_front
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = []


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok: fails.append(what)


def order(*hs):
    """the windows' order, top first: prev(h) = the window just above h"""
    up = {hs[i]: hs[i - 1] for i in range(1, len(hs))}
    return lambda h: up.get(h, 0)


UP, DOS, OTHER, BAR = 0x100, 0x200, 0x300, 0x400

# the windows' order
check('over: DOSBox just above Uplink', keep_front.over(UP, DOS, order(DOS, UP)))
check('over: DOSBox above Uplink, another window between', keep_front.over(UP, DOS, order(BAR, DOS, OTHER, UP)))
check('over: DOSBox under Uplink: no', not keep_front.over(UP, DOS, order(OTHER, UP, DOS)))
check('over: Uplink at the top: no', not keep_front.over(UP, DOS, order(UP, OTHER, DOS)))
check('over: no DOSBox window: no', not keep_front.over(UP, None, order(UP)))
check('over: no Uplink window: no', not keep_front.over(None, DOS, order(DOS)))
check('over: a loop in a broken order ends', not keep_front.over(UP, DOS, lambda h: UP, limit=50))
check('insert_after: after Uplink\'s window', keep_front.insert_after(UP, False) == UP)
check('insert_after: Uplink always on top: top of the ordinary windows',
      keep_front.insert_after(UP, True) == keep_front.HWND_NOTOPMOST)

said = []
k = keep_front.KeepFront(said.append)
# the laptop's case: the fail box's video mode, DOSBox raised over a windowed Uplink, Uplink keeps the focus
a = k.step(10.0, UP, DOS, False, True)
check('raised without the focus: put under Uplink, not activated', a == {'restack'})
check('raised without the focus: said', len(said) == 1 and said[0].startswith('DOSBox came in front: put Uplink back'))
# DOSBox with the focus: as before, plus put under
a = k.step(10.2, UP, DOS, True, True)
check('DOSBox with the focus: Uplink brought back and DOSBox put under', a == {'restack', 'activate'})
check('said at most once every 5 s', len(said) == 1)
for t in (11.0, 12.0, 13.0):
    k.step(t, UP, DOS, False, True)
k.step(15.0, UP, DOS, False, True)
check('said again after 5 s, with the count of the quiet ones', len(said) == 2 and '(+4 since)' in said[1])
# DOSBox under Uplink, Uplink in front: nothing
n0 = len(said)
check('in order: nothing done', k.step(30.0, UP, DOS, False, False) == set() and len(said) == n0)
# another application in front, DOSBox under Uplink: left alone (no focus taken)
check('another application in front: left alone', k.step(31.0, UP, DOS, False, False) == set())
# another application in front and DOSBox over Uplink: DOSBox put under, never activated (the focus stays there)
check('another application in front, DOSBox over Uplink: put under, not activated',
      k.step(40.0, UP, DOS, False, True) == {'restack'})
# a minimized DOSBox (the editions' own setting) is never over: nothing
check('DOSBox minimized: nothing', k.step(50.0, UP, DOS, False, True, dos_iconic=True) == set())
# Uplink minimized by the player: the windows' order left alone; DOSBox with the focus still gives it back (as before)
check('Uplink minimized: order left alone', k.step(60.0, UP, DOS, False, True, up_iconic=True) == set())
check('Uplink minimized, DOSBox with the focus: as before', k.step(61.0, UP, DOS, True, True, up_iconic=True) == {'activate'})
# no window has the focus: Uplink takes it as before, not said
n0 = len(said)
check('nobody with the focus: Uplink activated, not said', k.step(70.0, UP, DOS, False, False, fg_none=True) == {'activate'}
      and len(said) == n0)
# no Uplink window (closing): nothing; no DOSBox window found: only the focus
check('no Uplink window: nothing', k.step(80.0, None, DOS, True, True) == set())
check('no DOSBox window, its process with the focus: Uplink activated', k.step(81.0, UP, None, True, False) == {'activate'})

# ---- its window (main_window): not the console, not a popup, the largest main one (D3)
W = lambda h, t, c, a, owned=False, tool=False: (h, t, c, a, owned, tool)
dosbox = [W(1, 'C:\\DOSBox\\dosbox.exe', 'ConsoleWindowClass', 1200 * 800), W(2, 'DOSBox 0.74, Cpu speed', 'SDL_app', 640 * 480)]
check('main_window: DOSBox\'s console listed first and larger: not it', keep_front.main_window(dosbox, True) == 2)
uplink = [W(7, 'Menu', 'Engine', 300 * 200, owned=True), W(8, '', 'Engine', 200 * 50, tool=True),
          W(9, 'Terra Nova Uplink', 'Engine', 1920 * 1080)]
check('main_window: a popup of Godot\'s (owned) or a tool window listed first: the main one', keep_front.main_window(uplink) == 9)
check('main_window: a popup larger than the main window still second to it',
      keep_front.main_window([W(7, 'Big popup', 'Engine', 4000 * 3000, owned=True), W(9, 'Uplink', 'Engine', 800 * 600)]) == 9)
check('main_window: titled: no title, IME, MSCTF left out',
      keep_front.main_window([W(3, '', 'SDL_app', 9e6), W(4, 'Default IME', 'IME', 1), W(5, 'MSCTFIME UI', 'x', 1),
                              W(6, 'DOSBox', 'SDL_app', 100)], True) == 6)
check('main_window: two equal: the first listed', keep_front.main_window([W(1, 'a', 'x', 10), W(2, 'b', 'x', 10)]) == 1)
check('main_window: none', keep_front.main_window([]) is None and keep_front.main_window([dosbox[0]]) is None)

# ---- its order and barre_loop's "always on top" under one lock (D4)
import threading
import time as _t


class U:
    """user32 for two windows: their "always on top" flags; barre_loop's thread tries to clear Uplink's flag right after
    restack read it"""
    def __init__(self):
        self.top = {UP: True, DOS: False}
        self.calls, self.flip = [], None

    def GetWindowLongW(self, h, i):
        v = 8 if self.top[h] else 0
        if h == UP and self.flip is None:
            self.flip = threading.Thread(target=keep_front.set_topmost, args=(self, UP, False))
            self.flip.start()
            self.flip.join(0.2)                    # (it waits for the lock: restack still holds it)
        return v

    def SetWindowPos(self, h, after, x, y, w, hh, fl):
        self.calls.append((h, after, self.top[UP]))
        if h == UP:
            self.top[UP] = after == keep_front.HWND_TOPMOST
        return 1


u = U()
ok = keep_front.restack(u, DOS, UP)
u.flip.join(2.0)
dos_call = [c for c in u.calls if c[0] == DOS][-1]
check('restack under the lock: barre_loop\'s change waited (it came after DOSBox was put)',
      [c[0] for c in u.calls] == [DOS, UP] and ok)
check('restack: DOSBox put where Uplink\'s flag said as it was put (top of the ordinary windows)',
      dos_call[1] == keep_front.HWND_NOTOPMOST and dos_call[2] is True)


class Refuse(U):
    def SetWindowPos(self, h, after, *a): return 0


r = Refuse()
r.flip = False
check('restack: Windows refuses (DOSBox as administrator): said False', keep_front.restack(r, DOS, UP) is False)

# ---- moves that do not hold, or refused: kept off a while, doubled, said once each time; the focus still given (B4)
said = []
k = keep_front.KeepFront(said.append)
t = 100.0
acts = []
for i in range(keep_front.TRIES + 1):              # DOSBox stays over Uplink whatever is done (its moves refused silently)
    acts.append(k.step(t, UP, DOS, False, True))
    t += 0.25
check('moves that never hold: stopped after %d tries' % keep_front.TRIES, acts[-1] == set() and
      all(a == {'restack'} for a in acts[:-1]) and sum('could not be put' in x for x in said) == 1)
check('... said with the wait (%s)' % said[-1], 'tried again in 2 s' in said[-1])
check('... the focus still given back meanwhile', k.step(t, UP, DOS, True, True) == {'activate'})
t = k.wait_until + 0.01
check('... tried again after the wait', k.step(t, UP, DOS, False, True) == {'restack'})
for i in range(keep_front.TRIES):
    t += 0.25
    k.step(t, UP, DOS, False, True)
check('... failing again: the wait doubled (4 s)', 'tried again in 4 s' in said[-1])
t = k.wait_until + 0.01
k.step(t, UP, DOS, False, True)
t += 0.25
k.step(t, UP, DOS, False, False)                   # this time it held
check('a move that holds: the count and the wait back to the start', k.tries == 0 and k.wait_s == keep_front.BACKOFF)
k2 = keep_front.KeepFront(said.append)
k2.step(200.0, UP, DOS, False, True)
k2.refused(200.0)
check('SetWindowPos refused: kept off at once', k2.step(200.25, UP, DOS, False, True) == set() and k2.wait_until > 200.25)
k3 = keep_front.KeepFront(lambda m: None)
check('DOSBox raised again and again but each move holds: never kept off', all(
    k3.step(300.0 + i, UP, DOS, False, i % 2 == 0) == ({'restack'} if i % 2 == 0 else set()) for i in range(40)))

# ---- the log line says what the game was doing (ctx); a ctx that fails changes nothing
said = []
kc = keep_front.KeepFront(said.append, ctx=lambda: ', video mode 0x8a, the 3D, guest joined 1.0 s ago')
kc.step(500.0, UP, DOS, True, False)
check('the line with the game\'s state (%s)' % said[-1:], said and said[-1].endswith('(it had the focus, video mode 0x8a, '
      'the 3D, guest joined 1.0 s ago)'))
said = []
kd = keep_front.KeepFront(said.append, ctx=lambda: 1 / 0)
check('a ctx that fails: said all the same', kd.step(600.0, UP, DOS, True, False) == {'activate', 'restack'} and
      said == ['DOSBox came in front: put Uplink back (it had the focus)'])


# ---- Uplink taken off the top for another application (the launcher after an Alt+Tab): right under it, not over it
class Z:
    """user32 for a windows' order (top first) with "always on top" flags; SetWindowPos moves as Windows does"""
    def __init__(self, order_, top):
        self.z, self.top = list(order_), dict(top)

    def GetWindowLongW(self, h, i):
        return 8 if self.top.get(h) else 0

    def SetWindowPos(self, h, after, x, y, w, hh, fl):
        self.z.remove(h)
        tops = [x_ for x_ in self.z if self.top.get(x_)]
        if after == keep_front.HWND_TOPMOST:
            self.top[h] = True
            self.z.insert(0, h)
        elif after == keep_front.HWND_NOTOPMOST:
            self.top[h] = False
            self.z.insert(len(tops), h)
        else:
            if self.top.get(after): self.top[h] = True
            self.z.insert(self.z.index(after) + 1, h)
        return 1


LAUNCHER = 0x500
z = Z([UP, LAUNCHER, DOS, OTHER], {UP: True})       # (the launcher just given the focus, under the topmost Uplink)
keep_front.set_topmost(z, UP, False, fg=LAUNCHER)
check('off the top, the launcher in front: Uplink right under it (%s)' % [hex(h) for h in z.z],
      z.z[:2] == [LAUNCHER, UP] and not z.top[UP])
z = Z([UP, LAUNCHER, DOS, OTHER], {UP: True})
keep_front.set_topmost(z, UP, False)
check('off the top, no other application named (as before e293e80): top of the ordinary windows', z.z[0] == UP)
z = Z([BAR, UP, LAUNCHER, DOS], {BAR: True, UP: True})
keep_front.set_topmost(z, UP, False, fg=BAR)
check('off the top, an "always on top" window in front: Uplink not made "always on top" again', not z.top[UP])
z = Z([LAUNCHER, UP, DOS], {})
n0 = list(z.z)
keep_front.set_topmost(z, UP, False, fg=LAUNCHER)
check('already off the top: nothing moved', z.z == n0)
z = Z([UP, DOS], {UP: True})
keep_front.set_topmost(z, UP, False, fg=UP)
check('Uplink itself in front: not after itself', z.z == [UP, DOS])

# the review's case (laptop, 13/12): the Alt+Tab switcher or the taskbar (both "always on top", explorer's) in front as
# the tick takes the flag off, then the launcher given the focus next tick: Uplink right under the launcher then too
z = Z([BAR, UP, LAUNCHER, DOS], {BAR: True, UP: True})
keep_front.set_topmost(z, UP, False, fg=BAR, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0)
z.z.remove(BAR); z.z.append(BAR)                      # (the switcher gone)
z.top[BAR] = True
keep_front.set_topmost(z, UP, False, fg=LAUNCHER, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0)
check('BAR then LAUNCHER: Uplink right under the launcher on the next tick (%s)' % [hex(h) for h in z.z],
      z.z.index(LAUNCHER) < z.z.index(UP) and not z.top[UP])
z = Z([LAUNCHER, UP, DOS], {})
n0 = list(z.z)
keep_front.set_topmost(z, UP, False, fg=LAUNCHER, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0)
check('the launcher already over Uplink: nothing moved each tick', z.z == n0)
moves = []
z = Z([UP, LAUNCHER, DOS], {})
z_set = z.SetWindowPos
z.SetWindowPos = lambda *a: (moves.append(a[0]), z_set(*a))[1]
keep_front.set_topmost(z, UP, False, fg=None, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0)
check('the game\'s or Uplink\'s own window in front (fg None): Uplink not moved (devant() deals with those)', moves == [])

# the desktop in front (a click on the wallpaper: explorer's Progman / WorkerW, the bottom window, "ordinary"): Uplink
# never put after it (it went behind the wallpaper), whether its flag goes off this turn or was off already
DESK = 0x600
desk = lambda h: h == DESK
z = Z([UP, LAUNCHER, DOS, DESK], {UP: True})
keep_front.set_topmost(z, UP, False, fg=DESK, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0, desk=desk)
check('off the top, the desktop in front: Uplink not put under the desktop (%s)' % [hex(h) for h in z.z],
      z.z.index(UP) < z.z.index(DESK) and not z.top[UP])
z = Z([LAUNCHER, UP, DOS, DESK], {})
n0 = list(z.z)
keep_front.set_topmost(z, UP, False, fg=DESK, prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0, desk=desk)
check('the desktop in front, every turn: nothing moved (%s)' % [hex(h) for h in z.z], z.z == n0)
check('the desktop\'s classes: Progman, WorkerW', set(keep_front.DESKTOP_CLASSES) == {'Progman', 'WorkerW'})

# ---- Uplink put under another window: said (title cut to 40 characters, class), at most once every 5 s (14/12/2026)
z = Z([UP, LAUNCHER, DOS, OTHER], {UP: True})
check('set_topmost: True when Uplink was put under the window in front', keep_front.set_topmost(z, UP, False, fg=LAUNCHER))
check('set_topmost: False when nothing was put under it', not keep_front.set_topmost(z, UP, False, fg=LAUNCHER,
      prev=lambda h: z.z[z.z.index(h) - 1] if z.z.index(h) else 0) and not keep_front.set_topmost(z, UP, True))
z = Z([UP, LAUNCHER, DOS, DESK], {UP: True})
check('set_topmost: the desktop in front: False', not keep_front.set_topmost(z, UP, False, fg=DESK, desk=desk))
said = []
ul = keep_front.UnderLog(said.append)
check('under: said', ul.say(10.0, 'Terra Nova Uplink Launcher', 'WindowsForms10.Window.8.app.0.1') and
      said == ['keep_front: under "Terra Nova Uplink Launcher" [WindowsForms10.Window.8.app.0.1]'])
check('under: not again within 5 s, another window either', not ul.say(11.0, 'x', 'y') and not ul.say(14.9, 'Terra', 'z')
      and len(said) == 1)
check('under: again after 5 s, with the count of the quiet ones (%s)' % said[-1:], ul.say(15.0, 'Notepad', 'Notepad') and
      said[-1] == 'keep_front: under "Notepad" [Notepad] (+2 since)')
long = 'A very long window title of some document - Some Application'
ul.say(30.0, long, 'C' * 100)
t = said[-1].split('"')[1]
check('under: title cut to 40 characters (%s)' % t, len(t) == 40 and t.endswith('...') and long.startswith(t[:-3]))
check('under: class cut to 64 characters', len(said[-1].split('[')[1].split(']')[0]) == 64)
ul.say(40.0, 'two\nlines\x07', '')
check('under: one line, printable only (%r)' % said[-1], '\n' not in said[-1] and '\x07' not in said[-1]
      and said[-1] == 'keep_front: under "two lines" []')
ul.say(50.0, None, None)
check('under: no title, no class', said[-1] == 'keep_front: under "" []')
ul.say(60.0, None, None)
check('under: the same window again: its title not said again (%s)' % said[-1],
      said[-1] == 'keep_front: under the same window []')
ul.say(70.0, 'Notepad', 'Notepad')
check('under: another window: its title said', said[-1] == 'keep_front: under "Notepad" [Notepad]')

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

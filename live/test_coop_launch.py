# Checks, without the game, of the co-op launch as the 13/12/2026 evening showed it (RAPPORT_VIDEOS_1213 1.5, 1.6,
# 1.9, 1.10, 1.11):
#   host_state.py read() turn by turn on a stand-in for the game's memory: Mission Outfitting redrawn (the script off
#   its screen a moment, the briefing's video still the last one) stays OUTFIT, never BRIEFING; Outfit Complete (the
#   launch's video) is LAUNCH; the mission loading with the menu flag still up is LAUNCH, not PAUSED; a pause once the
#   mission ran is PAUSED; a host already paused in a mission when the bridge starts: PAUSED;
#   coop_lobby.py: while the host's mission is launching the guest's LEAVE, READY off, another column, a loadout pick are
#   refused (his column and READY kept to the mission), the chat goes; the outfitting screen's note is only its own
#   mission's (the next mission's number: no note; a number settling a tick after the screen: read again); the launch
#   seen by the guard itself (Outfit Complete or Enter let through: no video name needed); coop_guest.py lobby_step's
#   'launching' from host_state's LAUNCH, and Guest.step ticking host_state first.
#   python live/test_coop_launch.py   (plain python: coop_guest needs numpy; exit 0 = all passed)
import io
import os
import struct
import sys
import types
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_launch')
import host_state  # noqa: E402
import coop_lobby  # noqa: E402
import coop_guest  # noqa: E402
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

coop_lobby.UNDO = test_guard.path('undo.json')
fails = []


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok:
        fails.append(what)


class Mem:
    def __init__(self):
        self.b = bytearray(0x480000)

    def read(self, a, n):
        return bytes(self.b[a:a + n])

    def write(self, a, d):
        self.b[a:a + len(d)] = d

    def u32(self, a, v):
        self.write(a, struct.pack('<I', v))


# ---- host_state.py
coop_guest.host_entity = lambda g, pid: 5   # (host_state.py reads the host's entity through it)
MASTER, TASK_AT = 0x3C3240, 0x300000
m = Mem()
m.u32(host_state.TASK, TASK_AT)
m.u32(host_state.MISSION, 6)
hs = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
T = [1000.0]


def turn(pos, movie='', playing=False, menu=False, dt=0.1):
    T[0] += dt
    m.write(MASTER + 5 * 0x25, b'\x01\x01' if playing else b'\x00\x00')
    m.write(TASK_AT + 0x10, struct.pack('<H', pos))
    return hs.read(menu, movie, now=T[0])[0]


OUT = 0x1A9B                          # Mission Outfitting's place in the script
check('the base: BASE', turn(0x0720, 'RETBASEA') == host_state.BASE)
check('the briefing\'s video: BRIEFING', turn(0x0100, 'BRIEF06A') == host_state.BRIEFING)
check('Mission Outfitting: OUTFIT', turn(OUT, 'BRIEF06A') == host_state.OUTFIT)
check('the screen redrawn (off its place a moment, the briefing\'s video the last one): OUTFIT, not BRIEFING',
      turn(0x0200, 'BRIEF06A') == host_state.OUTFIT and turn(0x0200, 'BRIEF06A', dt=2.0) == host_state.OUTFIT)
check('back on the screen: OUTFIT', turn(OUT, 'BRIEF06A') == host_state.OUTFIT)
check('Outfit Complete: the launch\'s video opened: LAUNCH at once', turn(0x0200, 'LOPTA') == host_state.LAUNCH)
check('the video name gone (launcher (7).log 22:37:42, \'\'): LAUNCH', turn(0x0200, '') == host_state.LAUNCH)
check('the mission loading, the menu flag still up: LAUNCH, not PAUSED',
      turn(0x0200, '', playing=True, menu=True) == host_state.LAUNCH and
      turn(0x0200, '', playing=True, menu=True, dt=1.0) == host_state.LAUNCH)
check('the mission running: MISSION_ON', turn(0x0200, '', playing=True) == host_state.MISSION_ON)
check('a pause once it ran: PAUSED', turn(0x0200, '', playing=True, menu=True) == host_state.PAUSED)
check('the mission over: AFTER', turn(0x0300, 'SNHNA') == host_state.AFTER)

h2 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
T[0] += 1.0
m.write(MASTER + 5 * 0x25, b'\x01\x01')
first = h2.read(True, '', now=T[0])[0]
late = h2.read(True, '', now=T[0] + host_state.LOAD_HOLD + 0.5)[0]
check('the bridge started with the host paused in a mission: PAUSED (%d, %d)' % (first, late),
      first == host_state.PAUSED and late == host_state.PAUSED)

# a text briefing (no briefing video: the last one opened is the base's) then the outfitting screen redrawn
h3 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h3
check('a text briefing: the outfitting screen with the base\'s video the last one: OUTFIT',
      turn(OUT, 'RETBASEA', playing=False) == host_state.OUTFIT)
check('... redrawn: still OUTFIT (not LAUNCH: the guest\'s lobby would refuse his choices)',
      turn(0x0200, 'RETBASEA') == host_state.OUTFIT)
check('... Outfit Complete, its video: LAUNCH', turn(0x0200, 'SOPNKA') == host_state.LAUNCH)

# ---- coop_lobby.py
g = Mem()
SQ, N = coop_lobby.SQUAD, coop_lobby.SQUAD_N
for c in range(4):
    g.write(SQ + N * c, b'\x01')
    g.write(SQ + N * c + 6, bytes([c * 2]))
    g.write(SQ + N * c + 8, b'\x01')
    g.write(SQ + N * c + 9, bytes([4, 4, 4, 4]))
for pid in range(12):
    g.write(coop_lobby.ID2ROW + pid, bytes([pid]))
    g.write(coop_lobby.ROWS + coop_lobby.ROW_N * pid, bytes([pid]))
g.write(coop_lobby.LIST, bytes(range(12)) + bytes(4))
g.u32(coop_lobby.MISSION_NO, 6)
g.write(coop_lobby.BUILT, bytes([6]))
g.write(coop_lobby.N_SUITS, b'\x02')
g.write(coop_lobby.SUITS, bytes([1, 2]))
g.write(coop_lobby.N_WEAPONS, b'\x02')
g.write(coop_lobby.WEAPONS, bytes([4, 5]))
g.write(coop_lobby.NOTE, b'Eagle\'s Nest note\0')
lob = coop_lobby.Lobby(g)
lob.squad_sizes = [0] + [4] * 47
TASK2 = 0x470000


def screen(outfit=False, played=False):
    g.u32(coop_lobby.TASK, TASK2 if outfit else 0)
    g.write(TASK2 + 0x24, struct.pack('<H', coop_lobby.WAKE))
    g.write(TASK2 + 0x10, coop_lobby.OUTFIT_SIG)
    if not outfit:
        lob.outfit_t = 0.0
    with redirect_stdout(io.StringIO()):
        lob.tick(played)


lob.joined = True
screen(outfit=True)
lob.request({'act': 'join', 'col': 2}, False)
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
st = lob.state(False)
check('on the screen: his column 3, READY, the note of this mission', st['col'] == 2 and st['ready'] and
      st['note'] == 'Eagle\'s Nest note')
lob.launching = True
screen(outfit=False)
for msg, what in (({'act': 'leave'}, 'LEAVE'), ({'act': 'ready', 'on': False}, 'READY off'),
                  ({'act': 'join', 'col': 1}, 'another column'), ({'act': 'suit', 'id': 2}, 'a suit')):
    r = lob.request(msg, False)
    check('launching: %s refused (%r), his column and READY kept' % (what, r),
          r and 'refused' in r and lob.col == 2 and lob.ready)
n = len(lob.chat)
check('launching: the chat goes', lob.request({'act': 'chat', 'text': 'go'}, False) == 'chat' and len(lob.chat) == n + 1)
with redirect_stdout(io.StringIO()) as out:
    lob.tick(True)
check('the mission begins with him READY: no NOT READY line', 'NOT READY' not in out.getvalue())
lob.launching = False
screen(outfit=False)
g.u32(coop_lobby.MISSION_NO, 7)                     # the next mission's number, before its outfitting screen
screen(outfit=False)
check('the next mission\'s number: the last one\'s note not sent', lob.state(False)['note'] == '')
g.write(coop_lobby.NOTE, b'Mariner note\0')
screen(outfit=True)
check('its outfitting screen: its own note', lob.state(False)['note'] == 'Mariner note')
r = lob.request({'act': 'leave'}, False)
check('not launching: LEAVE goes as before (%r)' % r, r == 'left the squad' and lob.col == 0)

# the outfitting screen's note: the mission's number settling a tick after the screen came up
g.u32(coop_lobby.MISSION_NO, 7)
screen(outfit=False)
lob.was_outfit = False
g.u32(coop_lobby.MISSION_NO, 6)                     # (the number before, on the screen's first tick)
g.write(coop_lobby.NOTE, b'old note\0')
screen(outfit=True)
g.u32(coop_lobby.MISSION_NO, 7)
g.write(coop_lobby.NOTE, b'Mariner note again\0')
screen(outfit=True)
check('the number settled a tick after the screen: the note read again (%r)' % lob.state(False)['note'],
      lob.state(False)['note'] == 'Mariner note again')

# the launch seen by the guard itself (no video name: host_state.py reads OUTFIT, launching stays False)
h4 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h4
check('Mission Outfitting with no video name (after Replay Mission): OUTFIT', turn(OUT, '') == host_state.OUTFIT)
check('... a launch with no video name either: OUTFIT (the guard covers it below)', turn(0x0200, '') == host_state.OUTFIT)
lob.request({'act': 'join', 'col': 2}, False)
lob.request({'act': 'ready', 'on': True}, False)
lob.joined, lob.launching = True, False
screen(outfit=True)
BTN = ('C', 1, (500, 440))
check('the guest READY: the host\'s click on Outfit Complete goes to the game', lob.start_input(BTN, True) is False)
check('... the screen still waiting: not launching yet (his changes go as before)', lob.launch_t is not None and
      not lob.launch_seen())
screen(outfit=False)
check('... the screen gone: the launch is seen', lob.launch_seen())
for msg, what in (({'act': 'leave'}, 'LEAVE'), ({'act': 'ready', 'on': False}, 'READY off')):
    r = lob.request(msg, False)
    check('launch seen by the guard: %s refused (%r)' % (what, r), r and 'refused' in r and lob.col == 2 and lob.ready)
lob.launch_t -= coop_lobby.LAUNCH_SETTLE + 1.0
check('... still off the outfitting screen later: still launching', lob.launch_seen())
screen(outfit=False, played=True)
check('the mission begun: the launch over', lob.launch_t is None and not lob.launch_seen())
screen(outfit=False)
lob.ready = True                                    # (the mission begun cleared it: follow)
screen(outfit=True)
check('Enter let through on the screen: noted', lob.start_input(('K', 0x1C), True) is False and lob.launch_t is not None)
lob.launch_t -= coop_lobby.LAUNCH_SETTLE + 1.0
check('... the screen still waiting after it (Enter did nothing): forgotten', not lob.launch_seen() and lob.launch_t is None)
screen(outfit=False)
check('... the screen left later (Return To Base): not launching', not lob.launch_seen())
screen(outfit=True)
lob.start_input(BTN, True)
lob.start_input(BTN, False)
screen(outfit=False)
lob.launch_t -= coop_lobby.LAUNCH_MAX + 1.0
check('a launch seen LAUNCH_MAX s ago and no mission: over', not lob.launch_seen())
lob.ready = False
screen(outfit=True)
check('the guest not READY: the click kept, no launch', lob.start_input(BTN, True) is True and not lob.launch_seen())
lob.start_input(BTN, False)
check('a click elsewhere on the screen: no launch', lob.start_input(('C', 1, (100, 100)), True) is False and
      not lob.launch_seen())

# a press let through that did not launch (review of 14/12/2026): forgotten only on a sure sign, never on a short timer
check('NOT_LAUNCH is host_state\'s MENU, SAVES', coop_lobby.NOT_LAUNCH == (host_state.MENU, host_state.SAVES))
lob.ready = True
screen(outfit=True)
lob.start_input(BTN, True)
lob.start_input(BTN, False)
screen(outfit=False)
lob.host_screen = host_state.OUTFIT                 # (a launch with no video of its own: host_state reads OUTFIT)
check('let through, off the screen: launching', lob.launch_seen())
lob.launch_t -= 60.0
check('... 60 s off the screen, host_state still OUTFIT (a long no-video load): still launching', lob.launch_seen())
for st, name in ((host_state.MENU, 'main menu'), (host_state.SAVES, 'saves list')):
    screen(outfit=True)
    lob.start_input(BTN, True)
    lob.start_input(BTN, False)
    screen(outfit=False)
    lob.host_screen = st
    with redirect_stdout(io.StringIO()) as out:
        gone = not lob.launch_seen() and lob.launch_t is None
    check('... the host\'s game in its %s: forgotten at once, said (%s)' % (name, out.getvalue().strip()),
          gone and 'no launch' in out.getvalue())
lob.host_screen = None
screen(outfit=True)
lob.start_input(BTN, True)
lob.start_input(BTN, False)
screen(outfit=False)
lob.box_up = lambda: True                           # (a Yes / No box of the game's over the screen)
with redirect_stdout(io.StringIO()) as out:
    gone = not lob.launch_seen() and lob.launch_t is None
check('... one of the game\'s boxes up instead: forgotten at once, logged', gone and 'game box' in out.getvalue())
lob.box_up = None
gst0 = types.SimpleNamespace(host_state=types.SimpleNamespace(state=host_state.SAVES), lobby=lob, lobby_msgs=[],
                             name='skw', remote=True, joined=True, versus=False, lobby_in=False, lobby_t=0.0,
                             s=types.SimpleNamespace(sendto=lambda pk, to: None))
with redirect_stdout(io.StringIO()):
    coop_guest.Guest.lobby_step(gst0, False)
check('lobby_step gives the lobby host_state\'s state (host_screen)', lob.host_screen == host_state.SAVES)
lob.host_screen = None

# coop_guest.py Guest.lobby_step: 'launching' from host_state's LAUNCH, before the queued requests
lob.ready, lob.launch_t = True, None
screen(outfit=False)


class Sock:
    def sendto(self, pk, to):
        pass


hs_stub = types.SimpleNamespace(state=host_state.LAUNCH)
gst = types.SimpleNamespace(host_state=hs_stub, lobby=lob, lobby_msgs=[{'act': 'leave'}], name='skw', remote=True,
                            joined=True, versus=False, lobby_in=False, lobby_t=0.0, s=Sock())
with redirect_stdout(io.StringIO()) as out:
    coop_guest.Guest.lobby_step(gst, False)
check('lobby_step with the host on LAUNCH: launching, his LEAVE refused (%s)' % out.getvalue().strip(),
      lob.launching and 'refused' in out.getvalue() and lob.col == 2)
with redirect_stdout(io.StringIO()):
    coop_guest.Guest.lobby_step(gst, True)
check('lobby_step in the mission: launching off', not lob.launching)
hs_stub.state = host_state.OUTFIT
gst.lobby_msgs = [{'act': 'leave'}]
with redirect_stdout(io.StringIO()) as out:
    coop_guest.Guest.lobby_step(gst, False)
check('lobby_step on the outfitting screen: his LEAVE goes', not lob.launching and lob.col == 0)
src = __import__('inspect').getsource(coop_guest.Guest.step)
check('Guest.step: host_state.tick before lobby_step (launching read from this turn\'s state)',
      0 <= src.find('host_state.tick(self)') < src.find('self.lobby_step('))

# ---- v5.6 review (14/12/2026)
# back from Mission Outfitting to the briefing: its video playing again is BRIEFING, never LAUNCH (3/6)
h5 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h5
FR = {}                                             # movie -> the frame MovieFrame would give (else none: 0xFFFF)
h5._video_frame = lambda mv: FR.get(mv, 0xFFFF)
check('v5.6: Mission Outfitting: OUTFIT', turn(OUT, 'BRIEF06A') == host_state.OUTFIT)
check('v5.6: ... redrawn, the briefing\'s video not playing: OUTFIT', turn(0x0200, 'BRIEF06A') == host_state.OUTFIT)
FR['BRIEF06A'] = 3
check('v5.6: back to the briefing, its video playing again (same name): BRIEFING, not LAUNCH',
      turn(0x0100, 'BRIEF06A') == host_state.BRIEFING and turn(0x0100, 'BRIEF06A', dt=5.0) == host_state.BRIEFING)
FR.clear()
check('v5.6: ... the briefing over, the outfitting screen again: OUTFIT', turn(OUT, 'BRIEF06A') == host_state.OUTFIT)
h6 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h6
h6._video_frame = lambda mv: FR.get(mv, 0xFFFF)
turn(OUT, '')
FR['BRIEF06A'] = 0xFFFE
check('v5.6: after Replay Mission (no video name), the briefing\'s video opened but its frame not known: LAUNCH '
      'as before (no proof it plays)', turn(0x0100, 'BRIEF06A') == host_state.LAUNCH)
FR['BRIEF06A'] = 2
check('v5.6: ... its frame read: BRIEFING', turn(0x0100, 'BRIEF06A') == host_state.BRIEFING)
# LAUNCH through the whole mission load (fix review: a short bound read LOADING mid-load); LAUNCH_MAX s at most
h7 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h7
h7._video_frame = lambda mv: FR.get(mv, 0xFFFF)
FR.clear()
turn(OUT, 'BRIEF06A')
FR['LOPTA'] = 10
check('v5.6: Outfit Complete, its video playing: LAUNCH', turn(0x0200, 'LOPTA') == host_state.LAUNCH)
check('v5.6: ... still playing 20 s on: LAUNCH', turn(0x0200, 'LOPTA', dt=10.0) == host_state.LAUNCH and
      turn(0x0200, 'LOPTA', dt=10.0) == host_state.LAUNCH)
del FR['LOPTA']
check('fix: ... the video over (its player cleared), a 20 s load: still LAUNCH',
      all(turn(0x0200, 'LOPTA', dt=1.0) == host_state.LAUNCH for _ in range(20)))
check('fix: ... the mission begins: MISSION_ON', turn(0x0200, '', playing=True) == host_state.MISSION_ON)
h7b = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h7b
h7b._video_frame = lambda mv: FR.get(mv, 0xFFFF)
turn(OUT, 'BRIEF06A')
check('fix: a launch stuck off the mission: LAUNCH until LAUNCH_MAX s',
      turn(0x0200, 'LOPTA') == host_state.LAUNCH and turn(0x0200, 'LOPTA', dt=host_state.LAUNCH_MAX - 1.0) == host_state.LAUNCH)
check('fix: ... past LAUNCH_MAX s: LOADING', turn(0x0200, 'LOPTA', dt=2.0) == host_state.LOADING)
h8 = host_state.HostState(m, MASTER, 0x441350, lambda pk: None)
hs = h8
h8._video_frame = lambda mv: FR.get(mv, 0xFFFF)
turn(OUT, 'BRIEF06A')
check('v5.6: another video name, nothing playing: LAUNCH (no short bound)',
      turn(0x0200, 'SOPHTA') == host_state.LAUNCH and turn(0x0200, 'SOPHTA', dt=15.0) == host_state.LAUNCH)
check('v5.6: ... back on the outfitting screen: OUTFIT', turn(OUT, 'SOPHTA') == host_state.OUTFIT)
check('fix: ... then back to the base (Return To Base): BASE', turn(0x0720, 'SOPHTA') == host_state.BASE)

# coop_lobby.py launch_seen: the press still in the game's mouse queue (a slow game): not forgotten (7)
lob.ready, lob.launch_t, lob.launching = True, None, False
lob.request({'act': 'join', 'col': 2}, False)
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
Q = [(3, 4)]                                        # the game's mouse queue (read, write); None not found
lob._mouse_ptrs = lambda: Q[0]
t0 = 5000.0
check('v5.6: Outfit Complete let through', lob.start_input(BTN, True, now=t0) is False and lob.launch_t == t0)
check('v5.6: ... the screen still waiting, the press still queued 3 s on: kept (not launching yet)',
      not lob.launch_seen(now=t0 + 3.0) and lob.launch_t == t0)
Q[0] = (4, 4)
check('v5.6: ... taken: kept LAUNCH_SETTLE s more', not lob.launch_seen(now=t0 + 3.5) and lob.launch_t == t0)
screen(outfit=False)
check('v5.6: ... the screen gone (the game took it late): the launch is seen', lob.launch_seen(now=t0 + 4.0))
screen(outfit=True)
lob.launch_t, lob.launch_wait_t = None, None
lob.start_input(BTN, True, now=t0)
check('v5.6: ... the queue empty, the screen waiting LAUNCH_SETTLE s on (the press did nothing): forgotten',
      not lob.launch_seen(now=t0 + coop_lobby.LAUNCH_SETTLE + 0.1) and lob.launch_t is None)
Q[0] = (4, 5)
lob.start_input(BTN, True, now=t0)
check('v5.6: ... a queue never read from: forgotten LAUNCH_PENDING s on at most',
      not lob.launch_seen(now=t0 + coop_lobby.LAUNCH_PENDING + 0.1) and lob.launch_t is None)
lob.start_input(BTN, True, now=t0)
Q[0] = (6, 8)
check('fix: a queue kept busy by later events, the game reading it: no longer kept past LAUNCH_SETTLE s',
      not lob.launch_seen(now=t0 + 1.0) and lob.launch_t == t0)
Q[0] = (9, 11)
check('fix: ... (forgotten at LAUNCH_SETTLE s)',
      not lob.launch_seen(now=t0 + coop_lobby.LAUNCH_SETTLE + 0.1) and lob.launch_t is None)
screen(outfit=False)
check('fix: ... the host back to the briefing then: not launching', not lob.launch_seen(now=t0 + 3.0))
screen(outfit=True)
Q[0] = None
lob.start_input(BTN, True, now=t0)
check('fix: the queue not found: forgotten at LAUNCH_SETTLE s as before',
      not lob.launch_seen(now=t0 + coop_lobby.LAUNCH_SETTLE + 0.1) and lob.launch_t is None)
del lob._mouse_ptrs

# the note of a generated mission: its own run's (13)
g.u32(coop_lobby.RSB_FLAG, 1)
g.write(coop_lobby.RSB_INDEX, b'\x02')
g.write(coop_lobby.NOTE, b'generated note one\0')
lob.was_outfit = False
screen(outfit=True)
check('v5.6: a generated mission\'s outfitting screen: its note', lob.state(False)['note'] == 'generated note one')
screen(outfit=False, played=True)
screen(outfit=False)
check('v5.6: the next generated mission of the same index, before its outfitting screen: the last one\'s note not '
      'sent (%r)' % lob.state(False)['note'], lob.state(False)['note'] == '')
g.write(coop_lobby.NOTE, b'generated note two\0')
screen(outfit=True)
check('v5.6: ... its outfitting screen: its own note', lob.state(False)['note'] == 'generated note two')
g.u32(coop_lobby.RSB_FLAG, 0)
g.u32(coop_lobby.MISSION_NO, 7)
g.write(coop_lobby.NOTE, b'Mariner note\0')
lob.was_outfit = False
screen(outfit=True)
lob.state(False)                                    # (the state sent on that screen: its note read)
screen(outfit=False, played=True)
screen(outfit=False)
check('v5.6: a campaign mission retried (same number): its note kept as before',
      lob.state(False)['note'] == 'Mariner note')

# versus said to the guest's window (9)
lob.versus = False
check('v5.6: the state says versus (off)', lob.state(False)['versus'] is False)
lob.versus = True
check('v5.6: ... (on), no hold asked of him', lob.state(False)['versus'] is True and lob.state(False)['hold'] == '')
lob.versus = False

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

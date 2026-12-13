# Checks, without the game, of what the co-op guest is told of the host's mission (13/12/2026 session):
#   coop_lobby.py   a one-man mission (RESMISS 0x6A6 squad size 1, MISS39 "Cold War") sends its teammates' columns as
#                   off, his column as none and not ready, refuses a join, a READY and a pick there; a 4-man mission and
#                   a generated one (no number: as the game's table says) as before; his column kept over missions and
#                   retries but READY cleared at each (he confirms his loadout again); the number trusted only on the
#                   outfitting screen or in the mission; a locked column the next squad lacks holds him not; the
#                   mission editor's slots 18 / 28 size not known
#   host_state.py   in a mission (played or paused) no video name is sent (the last .SMK opened stayed: 'SOPHTA' in the
#                   log while paused in another mission); out of it as before; the log says the campaign's number
#                   after the MISSn number (MISS22 = the campaign's Mission 29)
#   python live/test_coop_names.py [game folder ...]   (exit 0 = all passed)
# A game folder given: its RESMISS.RES squad sizes read as coop_lobby.py reads them (MISS39 one man, MISS22 four).
import io
import os
import struct
import sys
import types
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_names')
import coop_lobby
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

coop_lobby.UNDO = test_guard.path('undo.json')   # (never the bridge's own file; removed at exit)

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


# ---------------------------------------------------------------- coop_lobby.py: the squad's size
SIZES = [0] * 48
for n in range(1, 48):
    SIZES[n] = 4
for n in (14, 15, 18, 28, 37, 39, 46, 47):
    SIZES[n] = 1                                           # (18, 28: as the game's table has them, no mission file)
SIZES[38], SIZES[2], SIZES[3] = 2, 2, 3

g = Mem()
for c in range(4):
    g.write(coop_lobby.SQUAD + coop_lobby.SQUAD_N * c, bytes([1]))   # the game's slot flags all on (as seen live)
lob = coop_lobby.Lobby(g)
lob.squad_sizes = list(SIZES)
TASK_AT = 0x470000                                         # the outfitting screen's task, as on_screen finds it


def mission(no, rsb=0):
    g.u32(coop_lobby.MISSION_NO, no)
    g.u32(coop_lobby.RSB_FLAG, rsb)


def screen(outfit=False, played=False):
    """the host's game: on the outfitting screen (its task waiting there), in the mission, or in the menus between
    (base, briefing); one turn of the bridge's lobby (tick)"""
    g.u32(coop_lobby.TASK, TASK_AT if outfit else 0)
    g.write(TASK_AT + 0x24, struct.pack('<H', coop_lobby.WAKE))
    g.write(TASK_AT + 0x10, coop_lobby.OUTFIT_SIG)
    if not outfit:
        lob.outfit_t = 0.0                                 # (its 3 s grace over)
    with redirect_stdout(io.StringIO()):
        lob.tick(played)


mission(22)
screen(outfit=True)
check('MISS22: 4 men', lob.squad_size() == 4 and all(lob.in_squad(c) for c in range(4)))
check('MISS22: column 2 joined', lob.request({'act': 'join', 'col': 2}, False) is not None and lob.col == 2)
lob.request({'act': 'ready', 'on': True}, False)
st = lob.state(False)
check('MISS22: his column and ready sent, all columns on', st['col'] == 2 and st['ready'] and
      [c['on'] for c in st['cols']] == [1, 1, 1, 1])
screen(outfit=True)
check('MISS22: READY kept while the screen stays', lob.state(False)['ready'])

# a retry: the mission played, then its outfitting screen again (same number): column kept, READY to confirm again
screen(played=True)
check('MISS22 played: READY cleared at its start', not lob.ready)
screen(outfit=True)
st = lob.state(False)
check('MISS22 retry: his column kept, not ready (he confirms his loadout again)', st['col'] == 2 and not st['ready'])
lob.request({'act': 'ready', 'on': True}, False)
check('MISS22 retry: READY again when he says it', lob.state(False)['ready'])

# a new mission without one played between (a saved game loaded): READY cleared too
mission(23)
screen(outfit=True)
check('MISS23 (another number on the screen): column kept, not ready', lob.col == 2 and not lob.ready)
lob.request({'act': 'ready', 'on': True}, False)
screen(played=True)
mission(39)
screen(played=True)
screen(outfit=True)
st = lob.state(False)
check('MISS39 (one man): teammates\' columns off', [c['on'] for c in st['cols']] == [1, 0, 0, 0])
check('MISS39: his column from the last mission sent as none, not ready', st['col'] == 0 and not st['ready'])
check('MISS39: not ready underneath either (no READY carried to the next mission)', not lob.ready)
check('MISS39: his column kept for the next mission (to confirm there)', lob.col == 2)
check('MISS39: squad 1 said to the guest', st['squad'] == 1)
check('MISS39: no READY', lob.request({'act': 'ready', 'on': True}, False) == 'not ready' and not lob.ready)
check('MISS39: no pick written', lob.request({'act': 'suit', 'id': 1}, False) is None)
check('MISS39: no join', lob.request({'act': 'join', 'col': 1}, False) is None and lob.col == 2)
with redirect_stdout(io.StringIO()):
    lob.tick(False)
check('MISS39: nothing of his on the host\'s screen', lob.tag is None)

# the next mission's base and briefing: the dword still says 39 (not the host's current mission yet): not one man
screen(played=True)
screen()
st = lob.state(False)
check('after MISS39, the next base (dword still 39): size not known, not "one man" (N6)',
      st['squad'] == 0 and [c['on'] for c in st['cols']] == [1, 1, 1, 1])
check('... his column shown again there, not ready', st['col'] == 2 and not st['ready'])
mission(22)
screen(outfit=True)
check('... its outfitting screen (dword 22): 4 men', lob.state(False)['squad'] == 4)

# a locked column the next squad doesn't have: not a trap (N4)
check('MISS22: column 4 joined', lob.request({'act': 'join', 'col': 3}, False) is not None and lob.col == 3)
lob.locked = True
check('MISS22 locked: join refused', lob.request({'act': 'join', 'col': 1}, False) == 'join refused: locked')
check('MISS22 locked: leave refused', lob.request({'act': 'leave'}, False) == 'leave refused: locked' and lob.col == 3)
screen(played=True)
mission(3)
screen(outfit=True)
check('MISS3 (3 men): his locked column 4 sent as none', lob.state(False)['col'] == 0)
check('MISS3: locked column 4 gone, column 2 joined', lob.request({'act': 'join', 'col': 1}, False) == 'joined column 2'
      and lob.col == 1)
check('MISS3: column 2 locked again: held there', lob.request({'act': 'leave'}, False) == 'leave refused: locked')
lob.locked = False
lob.request({'act': 'leave'}, False)
check('MISS3 unlocked: left', lob.col == 0)

st = lob.state(False)
check('MISS3 (3 men): column 4 off, 2 and 3 on', [c['on'] for c in st['cols']] == [1, 1, 1, 0])
check('MISS3: squad 3 said', st['squad'] == 3)
check('MISS3: column 4 not joined', lob.request({'act': 'join', 'col': 3}, False) is None)
check('MISS3: column 3 joined', lob.request({'act': 'join', 'col': 2}, False) is not None and lob.col == 2)

for no in coop_lobby.EDITOR_SLOTS:                         # the mission editor's slots: their table byte (1) not theirs
    mission(no)
    screen(outfit=True)
    st = lob.state(False)
    check('MISS%d (mission editor slot): size not known, the game\'s table as before (N10)' % no,
          st['squad'] == 0 and [c['on'] for c in st['cols']] == [1, 1, 1, 1] and lob.in_squad(3))
mission(39, rsb=1)
screen(outfit=True)
check('generated mission: size not known, the game\'s table as before',
      lob.squad_size() == 0 and [c['on'] for c in lob.state(False)['cols']] == [1, 1, 1, 1])
mission(0)
screen(outfit=True)
check('no mission number: as before', lob.squad_size() == 0 and lob.in_squad(3))
lob.squad_sizes = []
mission(39)
screen(outfit=True)
check('no table (RESMISS not read): as before', lob.squad_size() == 0 and lob.in_squad(3))
check('in a mission, asked as such (coop_guest pick): MISS39 one man', (lob.squad_sizes.extend(SIZES) or
      lob.squad_size(live=True) == 1) and not lob.in_squad(2, live=True))

for d in sys.argv[1:]:
    real = coop_lobby.Lobby(Mem(), os.path.join(d, 'TNOVA', 'DATA'))
    s = real.squad_sizes
    check('%s: squad sizes read, MISS39 one man, MISS22 four, MISS15 one' % d,
          len(s) == 48 and s[39] == 1 and s[22] == 4 and s[15] == 1)

# ---------------------------------------------------------------- host_state.py: no video in a mission
fake = types.ModuleType('coop_guest')
fake.host_entity = lambda g, pid: 5
sys.modules['coop_guest'] = fake
import host_state

MASTER, PID = 0x3C3240, 0x441350
h = Mem()
h.u32(host_state.MISSION, 22)
sent = []
hs = host_state.HostState(h, MASTER, PID, sent.append)


def in_mission(on):
    h.write(MASTER + 5 * 0x25, b'\x01\x01' if on else b'\x00\x00')


in_mission(True)
check('played: no video', hs.read(False, 'SOPHTA') == (host_state.MISSION_ON, 22, ''))
check('paused: no video (the last .SMK opened)', hs.read(True, 'SOPHTA') == (host_state.PAUSED, 22, ''))
in_mission(False)
hs2 = host_state.HostState(h, MASTER, PID, sent.append)
check('out of a mission: the briefing\'s video as before', hs2.read(False, 'BRIEF22A') == (host_state.BRIEFING, 22, 'BRIEF22A'))

in_mission(True)
hs3 = host_state.HostState(h, MASTER, PID, sent.append)
out = io.StringIO()
with redirect_stdout(out):
    hs3.step(True, 'SOPHTA')
check('log: the campaign\'s number after MISS22, no video (%r)' % out.getvalue().strip(),
      out.getvalue().startswith("host state: 10 mission 22 (campaign 29) video ''"))
pk = sent[-1] if sent else b''
check('packet: paused, MISS22, no video', pk[:3] == b'HST' and pk[4] == host_state.PAUSED and
      struct.unpack_from('<H', pk, 5)[0] == 22 and pk[7:15] == bytes(8))
check('campaign numbers', host_state.campaign_no(37) == ' (campaign 1)' and host_state.campaign_no(39) == ' (campaign 26)'
      and host_state.campaign_no(46) == '' and host_state.campaign_no(0) == '')

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

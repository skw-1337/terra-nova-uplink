# Checks, without the game, of three lobby defects of the 13/12/2026 session (coop_lobby.py):
#   a pilot the mission placed itself (red on the game's screen, lock table 0x390320) can't be replaced from the
#   guest's window (mission 31 needs pilot 1, B. ap Io, for its fuel dome), and each column says 'fixed';
#   the names of what a column carries outside the mission's lists (the host's pirate suit and weapons in MISS39)
#   are sent; the host starting the mission while the guest is not READY is said in the log (allowed: he decides)
#   python live/test_coop_lobby_fixed.py   (exit 0 = all passed)
import io
import os
import struct
import sys
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_lobby_fixed')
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


g = Mem()
SQ, N = coop_lobby.SQUAD, coop_lobby.SQUAD_N
# MISS31: four columns, pilots 0 (host), 1 B. ap Io (red), 5, 6; free pilots in rows 7 and 8
PIDS = [0, 1, 5, 6]
for c in range(4):
    g.write(SQ + N * c, bytes([1]))
    g.write(SQ + N * c + 6, bytes([PIDS[c]]))
    g.write(SQ + N * c + 8, bytes([1]))
    g.write(SQ + N * c + 9, bytes([4, 4, 4, 4]))
for pid in range(12):
    g.write(coop_lobby.ID2ROW + pid, bytes([pid]))
    g.write(coop_lobby.ROWS + coop_lobby.ROW_N * pid, bytes([pid]))
    g.write(coop_lobby.ROWS + coop_lobby.ROW_N * pid + 5, bytes([4]))
g.write(coop_lobby.LIST, bytes(range(12)) + bytes(4))
g.write(coop_lobby.LOCKS, bytes([1, 1, 0, 0]))           # (column 0 always 1; column 1: B. ap Io placed by the mission)
g.u32(coop_lobby.MISSION_NO, 31)
if hasattr(coop_lobby, 'BUILT'):
    g.write(coop_lobby.BUILT, bytes([31]))               # (the table built for mission 31: see 4.)
g.write(coop_lobby.N_SUITS, b'\x02')
g.write(coop_lobby.SUITS, bytes([1, 2]))
g.write(coop_lobby.N_WEAPONS, b'\x02')
g.write(coop_lobby.WEAPONS, bytes([4, 5]))
lob = coop_lobby.Lobby(g)
lob.squad_sizes = [0] + [4] * 47
lob.squad_sizes[39] = 1
lob.snames = {0: 'Recon PBA', 1: 'Standard PBA', 2: 'Heavy PBA', 3: 'Pirate PBA'}
lob.wnames = {4: 'Laser', 5: 'Pulsar', 15: 'Pulsar', 16: 'Particle Cannon', 17: 'Grenade Launcher'}
TASK_AT = 0x470000


def screen(outfit=False, played=False):
    g.u32(coop_lobby.TASK, TASK_AT if outfit else 0)
    g.write(TASK_AT + 0x24, struct.pack('<H', coop_lobby.WAKE))
    g.write(TASK_AT + 0x10, coop_lobby.OUTFIT_SIG)
    if not outfit:
        lob.outfit_t = 0.0
    out = io.StringIO()
    with redirect_stdout(out):
        lob.tick(played)
    return out.getvalue()


screen(outfit=True)
st = lob.state(False)
check('state: column 2 fixed (red), the others not', [c.get('fixed') for c in st['cols']][1:] == [1, 0, 0])

# 1. the red pilot: the guest takes his column (allowed), but can't put another pilot there
check('join the red column: allowed', lob.request({'act': 'join', 'col': 1}, False) == 'joined column 2')
r = lob.request({'act': 'pilot', 'row': 7}, False)
check('another pilot on the red column: refused (%r)' % r, r is not None and r.startswith('pilot refused: the mission placed'))
check('... B. ap Io still there', g.read(SQ + N * 1 + 6, 1) == b'\x01')
check('his loadout still his to pick there', lob.request({'act': 'suit', 'id': 2}, False) == 'suit 2')
check('a free column: another pilot taken', lob.request({'act': 'join', 'col': 2}, False) == 'joined column 3'
      and lob.request({'act': 'pilot', 'row': 7}, False) == 'pilot 7' and g.read(SQ + N * 2 + 6, 1) == b'\x07')

# 2. the names of items outside the mission's lists (the host's pirate suit 3 and weapons 15, 16, 17)
g.write(SQ + 8, b'\x03')
g.write(SQ + 9, bytes([15, 16, 17, 0]))
st = lob.state(False)
check('names: the pirate suit sent', st.get('names', {}).get('s') == {'3': 'Pirate PBA'})
check('names: weapons 15, 16, 17 sent, not those of the lists',
      st.get('names', {}).get('w') == {'15': 'Pulsar', '16': 'Particle Cannon', '17': 'Grenade Launcher'})

# 3. the host starts while the guest is not READY: allowed, said in the log; READY: nothing said
lob.request({'act': 'ready', 'on': False}, False)
log = screen(played=True)
check('started, guest not READY: in the log (%r)' % log.strip(), 'NOT READY' in log and 'column 3' in log)
log = screen(outfit=True)
lob.request({'act': 'ready', 'on': True}, False)
log = screen(played=True)
check('started, guest READY: nothing said', 'NOT READY' not in log)

# 4. a lock table left from the mission before (laptop review, 13/12/2026): the game clears and builds it again only as
# the outfitting screen is set up for another mission number (EN 0x2792D4: byte 0x43E637, the mission it was built
# for, against dword 0x359708). Until then it is the last mission's: a pilot change there is not refused
lob.request({'act': 'ready', 'on': False}, False)
g.write(coop_lobby.LOCKS, bytes([1, 1, 0, 0]))           # (MISS31's: B. ap Io red on column 2)
g.write(coop_lobby.BUILT, bytes([31]))
g.u32(coop_lobby.MISSION_NO, 32)                         # (the host on to mission 32, its screen not built yet)
screen(outfit=False)
st = lob.state(False)
check('stale table (built for 31, mission 32): no column fixed (%s)' % [c.get('fixed') for c in st['cols']],
      [c.get('fixed') for c in st['cols']][1:] == [0, 0, 0])
lob.request({'act': 'join', 'col': 1}, False)
r = lob.request({'act': 'pilot', 'row': 8}, False)
check('stale table: a pilot change on column 2 not refused (%r)' % r, r == 'pilot 8' and g.read(SQ + N * 1 + 6, 1) == b'\x08')
screen(outfit=True)
check('stale table, the outfitting screen up but not yet built for 32: still not fixed', not lob.fixed(1))
g.write(coop_lobby.LOCKS, bytes([1, 0, 0, 1]))           # (the game builds it for 32: column 4 placed)
g.write(coop_lobby.BUILT, bytes([32]))
screen(outfit=True)
check('built for 32 (its byte), the screen up: its own locks read', [lob.fixed(c) for c in range(1, 4)] == [False, False, True])
g.u32(coop_lobby.MISSION_NO, 0xFFFFFFE0)
g.write(coop_lobby.BUILT, bytes([0xE0]))
check('the byte compared signed, as the game does (sar 24)', lob.fixed(3))
g.u32(coop_lobby.MISSION_NO, 32)
g.write(coop_lobby.BUILT, bytes([32]))
screen(outfit=False)
check('built for 32, neither its screen nor its mission seen (a retry\'s debriefing): its locks still read', lob.fixed(3))
lob.request({'act': 'join', 'col': 3}, False)
r = lob.request({'act': 'pilot', 'row': 8}, False)
check('... the guest\'s pilot change on that column refused there (%r)' % r, r.startswith('pilot refused: the mission placed'))
log = screen(played=True)
check('in mission 32: its locks read', lob.fixed(3))

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

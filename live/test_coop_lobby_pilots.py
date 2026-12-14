# Checks, without the game, of the guest's 'Review personnel' list (coop_lobby.py pilots, 13/12/2026: the host's
# row, "N. ap Io · Weapons · In squad", twelve times). The game's list (0x43D2FC) is built by the game
# (0x2B6A90): rows 1 to 12 by specialty 0 to 5; its count is kept nowhere (word 0x43D468 is the squad's size).
#   python live/test_coop_lobby_pilots.py   (exit 0 = all passed)
import io
import os
import struct
import sys
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_lobby_pilots')
import coop_lobby
test_guard.seal()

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


g = Mem()
SQ, N = coop_lobby.SQUAD, coop_lobby.SQUAD_N
ROWS, ROW_N = coop_lobby.ROWS, coop_lobby.ROW_N
# the host (pilot 0, row 0: Weapons) and three teammates (pilots 5, 6, 7) in a squad of four
PIDS = [0, 5, 6, 7]
for c in range(4):
    g.write(SQ + N * c, bytes([1]))
    g.write(SQ + N * c + 6, bytes([PIDS[c]]))
    g.write(SQ + N * c + 8, bytes([1]))
for pid in range(13):
    g.write(coop_lobby.ID2ROW + pid, bytes([pid]))
    g.write(ROWS + ROW_N * pid, bytes([pid]))
g.u32(coop_lobby.MISSION_NO, 20)
g.write(coop_lobby.N_SUITS, b'\x01')
g.write(coop_lobby.SUITS, bytes([1]))
lob = coop_lobby.Lobby(g)
lob.squad_sizes = [0] + [4] * 47
lob.names = {0: 'N. ap Io', 5: 'Five', 6: 'Six', 7: 'Seven'}
TASK_AT = 0x470000


def specs(sp):
    """sp[r] for rows 0 to 12"""
    for r, s in enumerate(sp):
        g.write(ROWS + ROW_N * r + 5, bytes([s]))


def game_list(sp):
    """the order the game builds (0x2B6A90)"""
    return [r for s in range(6) for r in range(1, 13) if sp[r] == s]


def rows():
    return [p['row'] for p in lob.pilots()]


SP = [2, 1, 2, 3, 4, 5, 1, 2, 3, 4, 5, 1, 2]           # row 0 (the host) never in the list
ORDER = game_list(SP)
specs(SP)

# 1. the game's list as the game builds it: as it is
g.write(coop_lobby.LIST, bytes(ORDER) + bytes([9, 9, 9, 9]))
check('the game\'s list: twelve rows in its order', rows() == ORDER and len(ORDER) == 12)
st = {p['row']: p['status'] for p in lob.pilots()}
check('the squad\'s pilots in squad (3), the others available', st[5] == st[6] == st[7] == 3 and st[1] == 0)

# 2. zeros (the list not built yet: the 13/12 defect, row 0 twelve times)
g.write(coop_lobby.LIST, bytes(16))
r = rows()
check('zeros: the twelve real soldiers in the game\'s order, never row 0 (%r)' % r, r == ORDER)
check('zeros: said rebuilt', lob.list_rebuilt)

# 3. fewer than 12 (rows 10 to 12 out of any specialty) with stale places after them
SP3 = SP[:10] + [9, 0xFF, 6]
specs(SP3)
O3 = game_list(SP3)
g.write(coop_lobby.LIST, bytes(O3) + bytes([O3[0]] * (16 - len(O3))))
r = rows()
check('count 9 with stale places: the 9 once each, in order (%r)' % r, r == O3 and len(O3) == 9)
check('... not said rebuilt', not lob.list_rebuilt)

# 4. none (count 0): an empty list whatever the bytes
specs([0xFF] * 13)
g.write(coop_lobby.LIST, bytes([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3, 4]))
check('count 0: no row (%r)' % rows(), rows() == [])

# 5. more than 12 in the 16 bytes: at most 12, never a row past 12
specs(SP)
g.write(coop_lobby.LIST, bytes(ORDER) + bytes([13, 14, 15, 1]))
r = rows()
check('16 bytes of rows: twelve at most, none past 12 (%r)' % r, r == ORDER)
g.write(coop_lobby.LIST, bytes([13, 14] + ORDER[:10]) + bytes(ORDER[10:]) + bytes([0, 0]))
r = rows()
check('rows past 12 in the list: dropped, the twelve in the game\'s order (%r)' % r, r == ORDER)
check('... said rebuilt', lob.list_rebuilt)

# 6. duplicates: each row once, in the game's order
dup = [ORDER[3], ORDER[3], ORDER[0], ORDER[3]] + ORDER[4:] + [ORDER[0], ORDER[0]]
g.write(coop_lobby.LIST, bytes(dup[:16]))
r = rows()
check('duplicates: once each, the game\'s order (%r)' % r, r == ORDER and lob.list_rebuilt)

# 6b. a list left from an older build (a row's specialty changed since): the order the game builds now
g.write(coop_lobby.LIST, bytes(ORDER) + bytes(4))
SP6 = list(SP)
SP6[ORDER[0]] = 5
specs(SP6)
r = rows()
check('older build: the order the game builds now (%r)' % r, r == game_list(SP6) and r != ORDER and lob.list_rebuilt)
specs(SP)


# 6c. the specialty bytes: one block read, the list one read (was 72 one-byte reads a tick)
class Count:
    def __init__(self, m):
        self.m, self.n = m, 0

    def read(self, a, n):
        self.n += 1
        return self.m.read(a, n)


cnt = Count(g)
lob.g = cnt
lob.list_rows()
lob.g = g
check('list_rows: two reads (%d)' % cnt.n, cnt.n == 2)

# 6d. 'In squad' as the game's status (0x2B6B24): columns 1 to the squad's size (word 0x43D468) - 1 only
g.write(coop_lobby.LIST, bytes(ORDER) + bytes(4))


def squad_word(n):
    g.write(coop_lobby.LIST_COUNT, struct.pack('<h', n))
    return {p['row']: p['status'] for p in lob.pilots()}


st = squad_word(2)
check('a 2-man mission: column 1 in squad, a stale pilot in columns 2 and 3 not (%r)' % st,
      st[5] == 3 and st[6] == 0 and st[7] == 0)
st = squad_word(3)
check('a 3-man mission: columns 1 and 2', st[5] == 3 and st[6] == 3 and st[7] == 0)
st = squad_word(1)
check('a one-man mission: nobody in squad', st[5] == st[6] == st[7] == 0)
st = squad_word(4)
check('four: the three columns', st[5] == st[6] == st[7] == 3)
st = squad_word(-1)
check('the word out of 1..4: the four columns', st[5] == st[6] == st[7] == 3)
squad_word(0)
check('a pilot from the list taken by the guest', lob.request({'act': 'join', 'col': 2}, False) == 'joined column 3'
      and lob.request({'act': 'pilot', 'row': 3}, False) == 'pilot 3')
g.write(SQ + N * 2 + 6, bytes([6]))
check('row 0 never taken from the list', lob.request({'act': 'pilot', 'row': 0}, False) == 'pilot refused')


# 7. the log: once per outfitting screen
def screen(outfit):
    g.u32(coop_lobby.TASK, TASK_AT if outfit else 0)
    g.write(TASK_AT + 0x24, struct.pack('<H', coop_lobby.WAKE))
    g.write(TASK_AT + 0x10, coop_lobby.OUTFIT_SIG)
    if not outfit:
        lob.outfit_t = 0.0
    out = io.StringIO()
    with redirect_stdout(out):
        lob.tick(False)
        lob.state(False)
        lob.state(False)
    return out.getvalue()


g.write(coop_lobby.LIST, bytes(ORDER) + bytes(4))
logs = [screen(True), screen(True), screen(False), screen(True)]
lines = [[x for x in s.splitlines() if 'coop: lobby: pilots' in x] for s in logs]
check('log: one line on the screen (%r)' % lines[0], len(lines[0]) == 1
      and lines[0][0] == 'coop: lobby: pilots count 12 list %s' % ORDER)
check('log: not again on the same screen, nor off it', lines[1] == [] and lines[2] == [])
check('log: again on the next outfitting screen', len(lines[3]) == 1)
screen(False)
g.write(coop_lobby.LIST, bytes(16))
s = [x for x in screen(True).splitlines() if 'coop: lobby: pilots' in x]
check('log: the list not built said (%r)' % s, len(s) == 1 and 'not built' in s[0])
g.write(coop_lobby.LIST, bytes(ORDER) + bytes(4))       # the game's setup a tick later, same screen
s = [x for x in screen(True).splitlines() if 'coop: lobby: pilots' in x]
check('log: said again when it changes on the same screen (%r)' % s, len(s) == 1 and 'not built' not in s[0])
s = [x for x in screen(True).splitlines() if 'coop: lobby: pilots' in x]
check('log: then not again', s == [])

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

# unit_fix.py, offline, with no game: which patches go in unless told otherwise, the plants patch's code and its table
# of the player's squadmates (whom plants let through).   python live/test_unit_fix.py   (exit 0 = all passed)
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('unit_fix')
import unit_fix as U
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

n = [0]


def check(what, ok):
    n[0] += 1
    if not ok:
        print('FAILED:', what)
        sys.exit(1)


class Mem:
    def __init__(self): self.b = bytearray(0x400000)
    def read(self, a, k): return bytes(self.b[a:a + k])
    def write(self, a, d): self.b[a:a + len(d)] = d; self.writes = getattr(self, 'writes', 0) + 1


# the switches: plants on, the two others off, unless the environment says otherwise
g = Mem()
out = U.install(g, env={}, log=lambda *a, **k: None, register_exit=False)
check('a memory that is not the game: nothing written', out['written'] == [] and not any(g.b))
check('plants on unless TN_UNIT_PLANTS=0', U._sw({}, 'TN_UNIT_PLANTS') and not U._sw({'TN_UNIT_PLANTS': '0'}, 'TN_UNIT_PLANTS'))
src = open(os.path.join(HERE, 'unit_fix.py'), encoding='utf-8').read()
for k in ('UNSTICK', 'SPACING'):
    check('%s off unless asked for' % k.lower(), "_sw(env, 'TN_UNIT_%s', '0')" % k in src
          and not U._sw({}, 'TN_UNIT_' + k, '0') and U._sw({'TN_UNIT_' + k: '1'}, 'TN_UNIT_' + k, '0'))

# the plants patch's code: it ends before its table, its counter and its enable byte; its fields inside it
P = dict(CAVE=0x29775C, OBJINT=0x297924, TILEINT=0x2979AC, ENT=0x3C3240, TT=0x3CC8F4, CALLER=0x35ED20, PHYS_ENT=0x4463F8,
         PLAYER=0x441350, SHAPE_R=0x35C024, EDMS_RET=0x2F0842)
for name, t, f in (('', U.P1S_TPL, U.P1S_FIELDS), ('count', U.P1SC_TPL, U.P1SC_FIELDS)):
    b = U.fill(t, f, P)
    check('plants %s: the code ends before its table' % name, len(b) <= U.P1_SQUAD and U.P1_SQUAD + 8 <= U.P1_CNT < U.P1_FLAG < U.P1_DEAD)
    check('... its second entry where the tiles\' call goes', b[U.P1_TILE - 3:U.P1_TILE] == bytes.fromhex('c21000') and b[U.P1_TILE] == 0x55)
    check('... it looks the soldier up in the table', b'\x6a\x04\x59\xbf' + struct.pack('<I', P['CAVE'] + U.P1_SQUAD) + b'\xf2\x66\xaf' in b)
    check('... and starts as the older one (what tells ours)', b[:32] == U.fill(U.P1_TPL, U.P1_FIELDS, P)[:32])

# the table
g = Mem()
blob = U.fill(U.P1S_TPL, U.P1S_FIELDS, P)
g.write(P['CAVE'], blob); g.write(P['CAVE'] + U.P1_SQUAD, b'\xff' * 8)
table = lambda: struct.unpack('<4H', g.read(P['CAVE'] + U.P1_SQUAD, 8))
before = g.read(0, len(g.b))
U.squad([5, 6])
check('no patch of ours known: nothing written', g.read(0, len(g.b)) == before)
U.state.update(g=g, flag=P['CAVE'] + U.P1_FLAG, blob=blob, cave=P['CAVE'], squad=P['CAVE'] + U.P1_SQUAD, mates=None)
U.squad([46, 44, 45])
check('the squadmates in the table', table() == (44, 45, 46, 0xFFFF))
w = g.writes
U.squad([44, 45, 46])
check('... written only when they change', g.writes == w)
U.squad([45])
check('... one left', table() == (45, 0xFFFF, 0xFFFF, 0xFFFF))
U.squad([])
check('... none outside a mission', table() == (0xFFFF,) * 4)
U.squad([0, -3, 400, 7])
check('... never a number that is no entity', table() == (7, 0xFFFF, 0xFFFF, 0xFFFF))
os.environ['TN_UNIT_SQUAD'] = '0'
U.squad([44, 45])
check('TN_UNIT_SQUAD=0: nobody in it', table() == (0xFFFF,) * 4)
del os.environ['TN_UNIT_SQUAD']
g.write(P['CAVE'], bytes(32)); w = g.writes
U.squad([46])
check('the code no longer ours: nothing written', g.writes == w)
print('unit fix: %d checks passed' % n[0])

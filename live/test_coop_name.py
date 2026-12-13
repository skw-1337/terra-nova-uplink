# Test of live/coop_name.py without the game: a fake memory with a made-up resource 364 (231 strings laid out as the
# game's: count, offsets, strings), four pilots, 33 portraits. Checks that the guest's name shows through his pilot's
# six strings while the pilot keeps his index (his radio voice), that nothing else of the resource changes, and that
# everything comes back: restore(), a bridge closed hard, the lobby's tag still on, an undo file of the 2.8 betas.
#   python live/test_coop_name.py
import json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_name')
import coop_name as cn
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

cn.UNDO = test_guard.path('undo.json')   # (removed at exit)
ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


BASE, FACES, N = 0x84E9A4, 0x9A0010, 231
LOBBY_AT = 0x46C400                                    # (coop_lobby.py NAME_AT)


def strings():
    """231 strings in the game's order: 33 last names, 32 nicknames, 33 full, 33 first last, 34 others, 33 last, 33 first"""
    last = lambda p: (chr(65 + p % 26) + 'abcdefghijk')[:2 + (p * 7) % 10]
    out = [b'N. ap Io', b'B. ap Io'] + [last(p).encode() for p in range(2, 33)]
    out += [('"%s"' % ('nick%02d' % p)[:3 + p % 6]).encode() for p in range(32)]
    out += [('First%02d "nick" %s' % (p, last(p))).encode() for p in range(33)]
    out += [('First%02d %s' % (p, last(p))).encode() for p in range(33)]
    out += [b'other%02d' % p for p in range(34)]
    out += [last(p).encode() for p in range(33)]
    out += [('F%02d' % p + 'xyz'[:p % 4]).encode() for p in range(33)]
    assert len(out) == N
    return out


class Mem:
    def __init__(self):
        self.b = bytearray(0x1000000)
        self.writes = []
        strs = strings()
        offs, blob = [cn.STR0], b''
        for s in strs:
            blob += s + b'\0'
            offs.append(cn.STR0 + len(blob))
        self.res = struct.pack('<H', N) + struct.pack('<%dI' % (N + 1), *offs) + blob
        self.b[BASE:BASE + len(self.res)] = self.res
        for i, (ent, idx) in enumerate(((1, 0), (63, 1), (64, 2), (65, 14))):
            r = cn.PILOTS + i * cn.PILOT_N
            self.b[r:r + 8] = struct.pack('<HHHBB', 1, ent, 0, idx, 0)
        for k in range(33):
            a = FACES + k * cn.P_STEP
            self.b[a:a + len(cn.PORTRAIT)] = cn.PORTRAIT
            self.b[a + cn.P_DATA:a + cn.P_DATA + cn.PW * cn.PH] = bytes([16 + k]) * (cn.PW * cn.PH)
        self.b[cn.PAL:cn.PAL + 768] = bytes(i // 3 for i in range(768))
        self.start = bytes(self.b)

    def read(self, a, n):
        return bytes(self.b[a:a + n])

    def write(self, a, data):
        self.writes.append((a, len(data)))
        self.b[a:a + len(data)] = data

    def text(self, i):
        """string i as the game reads it: resource + offset, up to its 0 (0x2E3194)"""
        a = (BASE + struct.unpack_from('<I', self.b, BASE + 2 + 4 * i)[0]) & 0xFFFFFFFF
        return bytes(self.b[a:self.b.index(0, a)])

    def resource(self):
        return bytes(self.b[BASE:BASE + len(self.res)])

    def index(self, i):
        return self.b[cn.PILOTS + i * cn.PILOT_N + 6]

    def same_but_page(self):
        """memory as at the start, the coop data page aside (the name's strings stay there, pointed at by nothing)"""
        now = bytearray(self.b)
        now[0x46C000:0x46D000] = self.start[0x46C000:0x46D000]
        return bytes(now) == self.start


LONGEST = {f: max(len(s) for s in strings()[f:f + cn.NAMES]) for f in cn.FORMS}

print('the name through the pilot\'s own strings')
m = Mem()
t = cn.NameTag(m)
before = [m.text(i) for i in range(N)]
check('put', t.put(65, 'skw-1337') is True)
check('the pilot keeps his index (his voice)', m.index(3) == 14, m.index(3))
check('last name (COMM)', m.text(14) == b'skw-1337', m.text(14))
check('nickname, in quotes', m.text(14 + 33) == b'"skw-1337"'[:LONGEST[33]], m.text(14 + 33))
check('full name (STAT)', m.text(14 + 65) == b'skw-1337', m.text(14 + 65))
check('the other forms', [m.text(14 + f) for f in (98, 165, 198)] == [b'skw-1337'[:LONGEST[f]] for f in (98, 165, 198)])
mine = {14 + f for f in cn.FORMS}
check('the 225 other strings read as before', all(m.text(i) == before[i] for i in range(N) if i not in mine))
check('the strings themselves are not written', m.resource()[cn.STR0:] == m.res[cn.STR0:])
check('six offsets changed, nothing else in the resource',
      sum(1 for i in range(0, len(m.res), 1) if m.resource()[i] != m.res[i]) <= 24 and
      all(m.resource()[2 + 4 * i:6 + 4 * i] == m.res[2 + 4 * i:6 + 4 * i] for i in range(N + 1) if i not in mine))
check('undo file written', os.path.exists(cn.UNDO))
t.restore()
check('restore: the resource as the game\'s', m.resource() == m.res)
check('restore: memory as at the start', m.same_but_page())
check('undo file gone', not os.path.exists(cn.UNDO))

print('a long name')
check('put', t.put(64, 'A very long Steam name, longer than any pilot') is True)
check('each form no longer than the game\'s longest of that form',
      all(len(m.text(2 + f)) == LONGEST[f] for f in cn.FORMS), [len(m.text(2 + f)) for f in cn.FORMS])
check('none over the room of its string in the data page', max(LONGEST.values()) < cn.NAME_STEP, max(LONGEST.values()))
t.put(65, 'Other')                                     # another suit: the first one is put back
check('another suit: the first pilot\'s name is back', m.text(2) == before[2] and m.text(14) == b'Other')
t.restore()
check('restore', m.same_but_page())

print('the pilots whose strings tell the resource (index 0 and 1)')
check('put on index 1', t.put(63, 'Guest') is True and m.text(1) == b'Guest' and m.text(0) == before[0])
check('the resource is still found', t._table() == (BASE, N))
t.restore()
check('restore', m.same_but_page())

print('the lobby\'s tag still on his pilot when the mission starts')
m.b[LOBBY_AT:LOBBY_AT + 16] = b'skw-1337  READY\0'
m.b[BASE + 2 + 4 * 14:BASE + 6 + 4 * 14] = struct.pack('<I', (LOBBY_AT - BASE) & 0xFFFFFFFF)
check('put', t.put(65, 'skw-1337') is True and m.text(14) == b'skw-1337')
t.restore()
check('restore: the game\'s own offset, not the lobby\'s', m.resource() == m.res)

print('a bridge closed hard')
m = Mem()
cn.NameTag(m).put(65, 'skw-1337', bytes(range(256)) * 6 + bytes(cn.PW * cn.PH * 3 - 256 * 6))
check('name and face on', m.text(14) == b'skw-1337' and
      m.read(FACES + 14 * cn.P_STEP + cn.P_DATA, 4) != bytes([30]) * 4)
t = cn.NameTag(m)                                      # the next bridge
check('the next bridge puts all back', m.same_but_page())
check('undo file gone', not os.path.exists(cn.UNDO))

print('the face')
face = bytes([200, 100, 50]) * (cn.PW * cn.PH)
check('put with a face', t.put(65, 'skw-1337', face) is True)
px = m.read(FACES + 14 * cn.P_STEP + cn.P_DATA, cn.PW * cn.PH)
check('his pilot\'s own portrait gets it', px != bytes([30]) * len(px) and len(set(px)) == 1)
check('the other portraits are not touched',
      all(m.read(FACES + k * cn.P_STEP + cn.P_DATA, 4) == bytes([16 + k]) * 4 for k in range(33) if k != 14))
t.restore()
check('restore', m.same_but_page())

print('the resource loaded again while the name is on')
t.put(65, 'skw-1337')
m.b[BASE:BASE + len(m.res)] = m.res                    # (the game's own bytes, at the same place)
n = len(m.writes)
t.restore()
check('restore writes nothing there', len(m.writes) == n and m.resource() == m.res)

print('a table that is not as expected: nothing is written')
m = Mem()
t = cn.NameTag(m)
m.b[BASE + 2 + 4 * 13:BASE + 6 + 4 * 13] = struct.pack('<I', 0x7FFFFFF0)     # the string before his: a wild offset
check('put refused', t.put(65, 'skw-1337') is False and not m.writes, m.writes[:3])
m = Mem()
t = cn.NameTag(m)
m.b[BASE + 2 + 4 * 14:BASE + 6 + 4 * 14] = struct.pack('<I', cn.STR0 + 5)    # his own: inside the strings, wrong
check('put refused', t.put(65, 'skw-1337') is False and not m.writes, m.writes[:3])
m = Mem()
t = cn.NameTag(m)
check('no such suit', t.put(99, 'skw-1337') is False and not m.writes)
check('an empty name', t.put(65, '\x01\x02') is False and not m.writes)

print('the old way, for tests (TN_COOP_NAME_BORROW=1)')
m = Mem()
cn.BORROW = True
t = cn.NameTag(m)
check('put', t.put(65, 'skw-1337') is True)
check('a spare pilot\'s index', m.index(3) == 3 and m.text(3) == b'skw-1337' and m.text(14) == before[14], m.index(3))
t.restore()
check('restore: his index and the strings', m.index(3) == 14 and m.same_but_page())
t.put(65, 'skw-1337')
t = cn.NameTag(m)
check('closed hard: the next bridge puts his index back', m.index(3) == 14 and m.same_but_page())
cn.BORROW = False

print('an undo file of the 2.8 betas (the name written over a spare pilot\'s strings, his index changed)')
m = Mem()
a = BASE + struct.unpack_from('<I', m.b, BASE + 2 + 4 * 31)[0]
old = m.read(a, len(before[31]))
new = (b'skw-1337' + bytes(len(old)))[:len(old)]
m.b[a:a + len(old)] = new
rec = cn.PILOTS + 3 * cn.PILOT_N
m.b[rec + 6] = 31
os.makedirs(os.path.dirname(cn.UNDO), exist_ok=True)
json.dump({'bytes': [(a, old.hex(), new.hex())], 'pilot': (rec, 14, 31)}, open(cn.UNDO, 'w'))
t = cn.NameTag(m)
check('undone', m.same_but_page() and m.index(3) == 14)

print('ALL OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

# Test of the bridge's putting back of the game's cursor pictures (live_bridge.py: cursor_note, cursor_meme,
# cursor_restore), on a made-up game memory, no game: a picture emptied by the bridge is put back at its address only
# if that place is still that picture (the bytes the game keeps right before its pixels unchanged, the pixels still
# the emptied ones); a block the game freed and gave to something else is left alone, even all zeros; a picture the
# game wrote again itself is left alone; one emptied before the bytes before it were noted is treated as before.
#   python live/test_cursor_restore.py
import ast, contextlib, io, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('cursor_restore')
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)
HERE = os.path.dirname(os.path.abspath(__file__))
WANT = ('cursor_note', 'cursor_meme', 'cursor_restore')
tree = ast.parse(open(os.path.join(HERE, 'live_bridge.py'), 'rb').read())
defs = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in WANT]

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


class Mem:
    """the game's memory: 64 KB from BASE, its writes counted"""
    BASE = 0x900000

    def __init__(self):
        self.b = bytearray(0x10000); self.writes = []

    def read(self, a, n):
        return bytes(self.b[a - self.BASE:a - self.BASE + n])

    def write(self, a, data):
        self.b[a - self.BASE:a - self.BASE + len(data)] = data; self.writes.append((a, len(data)))


check('the three routines are in live_bridge.py', sorted(d.name for d in defs) == sorted(WANT), [d.name for d in defs])
g = Mem()
ns = {'g': g, 'cur_tete': {}, 'curseur': {'orig': {}, 'vide': set(), 'non': set(), 'own': True, 'mission': True, 'remis': {1: 2}}}
exec(compile(ast.Module(defs, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
st = ns['curseur']
HEAD = bytes.fromhex('0200 0100 0d00 1600 0d00 0304 0600 0a00 0700 0c00 00000000')   # (kind 2, 13 x 22, its tips)
PIX = bytes((7 * k) % 251 or 1 for k in range(13 * 22))
EMPTY = bytes(len(PIX))


def picture(a, noted=True):
    """a cursor's picture at a, as the bridge leaves it: its copy taken, its pixels emptied"""
    g.b[a - 0x18 - g.BASE:a - g.BASE] = HEAD
    g.b[a - g.BASE:a - g.BASE + len(PIX)] = PIX
    st['orig'][a] = (PIX, EMPTY)
    if noted: ns['cursor_note'](a)
    g.b[a - g.BASE:a - g.BASE + len(PIX)] = EMPTY
    st['vide'].add(a)


def restore():
    g.writes.clear()
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        ns['cursor_restore']()
    return out.getvalue()


A, B, C, D = 0x902000, 0x904000, 0x906000, 0x908000
picture(A)
said = restore()
check('a picture emptied, its place unchanged: put back', g.read(A, len(PIX)) == PIX and g.writes == [(A, len(PIX))] and said == '', (g.writes, said))
check('... and nothing is left to put back, the mission cursor no longer held', not st['vide'] and st['mission'] is False and not st['remis'] and st['own'] is False)

picture(B)
g.b[B - 0x18 - g.BASE:B - g.BASE + len(PIX)] = bytes(0x18 + len(PIX))        # freed, given to something all zeros
said = restore()
check('its block freed and given to something else, all zeros: nothing written, said', g.writes == [] and
      'no longer the cursor emptied there' in said and '%#x' % B in said, (g.writes, said))

picture(C)
g.b[C - 0x18 - g.BASE:C - 0x18 - g.BASE + 4] = b'\x40\x1f\x00\x00'            # (other bytes before, the pixels' place still zeros)
said = restore()
check('other bytes before its pixels (another thing lives there): nothing written', g.writes == [] and said.count('\n') == 1, (g.writes, said))

picture(D)
g.b[D - g.BASE:D - g.BASE + len(PIX)] = PIX                                    # the game loaded it again itself
said = restore()
check('a picture the game wrote again itself: left alone, nothing said', g.writes == [] and said == '', (g.writes, said))

picture(A, noted=False)                                                        # (nothing noted of it: as before)
said = restore()
check('a picture whose place was never noted: put back on its pixels alone, as before', g.read(A, len(PIX)) == PIX and said == '', (g.writes, said))

picture(A); picture(B)
g.b[B - 0x18 - g.BASE:B - g.BASE] = bytes(0x18)
said = restore()
check('two pictures, one of them gone: the other is put back', g.writes == [(A, len(PIX))] and g.read(B, len(PIX)) == EMPTY, (g.writes, said))
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

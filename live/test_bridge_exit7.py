# Test of live_bridge.py's settle_camera, without the game: the bridge's exit 7 (an exe it has no addresses for: the
# launcher closes the game) only when the same unknown entity table comes back on 5 reads in a row (2 s); one wrong
# read while the game loads is read again. Its own code, taken from live_bridge.py (it cannot be imported: it attaches
# to the game at once), run on fake reads with a fake clock.   python live/test_bridge_exit7.py
# And its whole_code: a game whose program is loaded but has not all its addresses put right yet is read again until it has
# (TN_CODE_IMAGES=dir with en_img.bin / fr_img.bin, base 0x1AB000: tried on the game's real code too).
import ast, os, sys

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
nodes = [n for n in ast.parse(src).body if (isinstance(n, ast.FunctionDef) and n.name in ('settle_camera', 'whole_code')) or
         (isinstance(n, ast.Assign) and any(getattr(t, 'id', '') in ('KNOWN_MASTERS', '_DATA') for t in n.targets))]
ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all &= bool(ok)
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  %r' % (detail,)))


check('live_bridge.py: KNOWN_MASTERS, settle_camera, _DATA and whole_code found', len(nodes) == 4, len(nodes))
ns = {'time': __import__('time'), 're': __import__('re')}
exec(compile(ast.Module(body=nodes, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
settle, EN, FR = ns['settle_camera'], 0x3C3240, 0x3C32F0
check('exit 7 still tested on KNOWN_MASTERS after settle_camera',
      src.index('settle_camera(read_camera)') < src.index('if A_MASTER not in KNOWN_MASTERS') < src.index('sys.exit(7)'))


def run(masters):
    """masters: the entity table of each read (None: no signature). -> (verdict, reads, seconds waited, last master)"""
    seq, clock = list(masters), [0.0]
    n = [0]

    def read():
        m = seq[min(n[0], len(seq) - 1)]
        n[0] += 1
        return b'code%d' % n[0], ([] if m is None else [([0x3A0000, m, 0, 0, 0, 0], 0)])

    def sleep(s):
        clock[0] += s
    code, caps, verdict = settle(read, sleep=sleep)
    return verdict, n[0], clock[0], (caps[0][0][1] if caps else None)


v = run([EN])
check('English exe: used at the first read, no wait', v == (None, 1, 0.0, EN), v)
v = run([FR])
check('French exe: used at the first read', v == (None, 1, 0.0, FR), v)
v = run([None])
check('no signature: back at once (the assert, as before)', v == (None, 1, 0.0, None), v)
v = run([0x3C5000, EN])
check('ONE wrong read while loading, then the English table: no exit 7, English used', v == (None, 2, 0.5, EN), v)
v = run([0x3C5000, 0x3C5000, 0x3C5000, 0x3C5000, FR])
check('4 same wrong reads then the French table: no exit 7', v[0] is None and v[3] == FR, v)
v = run([0x3C1111])
check('the same unknown table on 5 reads over 2 s: exit 7', v == ('unknown', 5, 2.0, 0x3C1111), v)
v = run([0x3C1111, 0x3C2222] * 10)
check('an unknown table that keeps changing: not exit 7 (unsteady, the launcher tries again)', v[0] == 'unsteady' and v[1] == 12, v)
check('...and back within the launcher\'s 12 s', v[2] < 12, v)
v = run([0x3C1111, 0x3C1111, 0x3C2222, 0x3C2222, 0x3C2222, 0x3C2222, 0x3C2222])
check('a change restarts the count: exit 7 on the 5th read of the new value', v == ('unknown', 7, 3.0, 0x3C2222), v)

# ---- the rest of the code
whole, DATA, PAGES, LEN = ns['whole_code'], ns['_DATA'], 320, 0x140000
check('the code is made whole before anything is looked for in it',
      src.index('assert caps,') < src.index('whole_code(read_camera, code, caps)') < src.index('cap = caps[0][0]'))
# a program as the game has it: each page holds "mov eax, [an address of its data]", but 0x2A9000; and the same as it is
# loaded, before its addresses are put right (0x355000 less)
made = bytearray(bytes(0x44000) + b'\x90' * (LEN - 0x44000))
for p in range(0x44, PAGES):
    if p != 0xA9: made[p * 0x1000 + 0x800:p * 0x1000 + 0x805] = b'\xa1' + (0x39A530 + p).to_bytes(4, 'little')


def loaded(img):
    """that code before any address is put right"""
    out = bytearray(img)
    for m in DATA.finditer(img, 0x44000):
        out[m.end() - 4:m.end()] = (int.from_bytes(img[m.end() - 4:m.end()], 'little') - 0x355000).to_bytes(4, 'little', signed=True)
    return bytes(out)


def load(pages, master=EN, img=bytes(made)):
    """pages: how many of the 320 pages read have their addresses right at each read (None: the camera's place not seen
    in it). -> (reads after the first, seconds waited, whether the code kept is the whole one, the table kept, that code)"""
    raw, seq, clock, n = loaded(img), list(pages), [0.0], [0]

    def read():
        k = seq[min(n[0], len(seq) - 1)]
        n[0] += 1
        return img[:(k or 0) * 0x1000] + raw[(k or 0) * 0x1000:], ([] if k is None else [([0x3A0000, master, 0, 0, 0, 0], 0)])

    def sleep(s):
        clock[0] += s
    code, caps = read()
    code, caps = whole(read, code, caps, sleep=sleep)
    return n[0] - 1, clock[0], code == img, caps[0][0][1] if caps else None, code


for name, m in (('English', EN), ('French', FR)):
    v = load([PAGES], m)
    check('%s, ready: not read again, no wait' % name, v[:4] == (0, 0.0, True, m), v[:4])
    v = load([0x6A, 0x83, 0x120, PAGES], m)
    check('%s, read while its addresses are put right: read again until they all are' % name, v[:4] == (3, 0.75, True, m), v[:4])
v = load(range(0x6A, PAGES + 1))
check('a page at a time, slowly: waited for to the end', v[2:4] == (True, EN) and v[1] > 50, v[:4])
v = load([0x6A] * 11 + [0x90] * 12 + [PAGES])
check('stopped for 2.5 s, twice: waited for', v[2:4] == (True, EN), v[:4])
v = load([300])
check('an exe where some never are: taken as it is after 3 s', v[:4] == (12, 3.0, False, EN), v[:4])
v = load([0x6A], 0x3C5000)
check('a table nobody knows: not our business', v[:2] == (0, 0.0), v[:4])
v = load([0x6A, None, PAGES])
check("the camera's place not seen in one read: the one known is kept", v[2:4] == (True, EN), v[:4])
v = load([0x44, PAGES], EN, bytes(made[:0x44000]) + bytes(LEN - 0x44000))
check('nothing loaded yet: 3 s at most', v[:2] == (12, 3.0), v[:4])
cimg = os.environ.get('TN_CODE_IMAGES')
if cimg:
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import fail_box, options_clean
    places = lambda c: [bool(f) for f in (fail_box.find(c), options_clean.find(c, 0x200000))]
    for ed, m in (('en', EN), ('fr', FR)):
        img = open(os.path.join(cimg, ed + '_img.bin'), 'rb').read()[0x200000 - 0x1AB000:0x340000 - 0x1AB000]
        v = load([PAGES], m, img)
        check('%s, the game\'s own code, ready: no wait' % ed, v[:3] == (0, 0.0, True), v[:4])
        half = img[:0x6A000] + loaded(img)[0x6A000:]
        check('%s: right up to 0x26A000 only: neither the "Abort Mission?" box, nor the 3D\'s table found' % ed, not any(places(half)), places(half))
        v = load([0x6A, 0x83, 0xF0, PAGES], m, img)
        check('%s: ... and all found in what is kept now' % ed, v[:3] == (3, 0.75, True) and all(places(v[4])) and fail_box.find_dialog(v[4]), (v[:4], places(v[4])))
        v = load([PAGES - 1, PAGES], m, img)
        check('%s: waited for to the last page' % ed, v[:3] == (1, 0.25, True), v[:4])
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

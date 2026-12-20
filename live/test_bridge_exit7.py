# Test of live_bridge.py's settle_camera, without the game: the bridge's exit 7 (an exe it has no addresses for: the
# launcher closes the game) only when the same unknown entity table comes back on 5 reads in a row (2 s); one wrong
# read while the game loads is read again. Its own code, taken from live_bridge.py (it cannot be imported: it attaches
# to the game at once), run on fake reads with a fake clock.   python live/test_bridge_exit7.py
import ast, os, sys

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
nodes = [n for n in ast.parse(src).body if (isinstance(n, ast.FunctionDef) and n.name == 'settle_camera') or
         (isinstance(n, ast.Assign) and any(getattr(t, 'id', '') == 'KNOWN_MASTERS' for t in n.targets))]
ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all &= bool(ok)
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  %r' % (detail,)))


check('live_bridge.py: KNOWN_MASTERS and settle_camera found', len(nodes) == 2, len(nodes))
ns = {'time': __import__('time')}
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
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

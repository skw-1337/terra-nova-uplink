# Test of live/demo_tape.py without Uplink: a small film written and read again (gzip and xz), slim (the benchmark's
# film: HUD pictures blank under their numbers, cursor and unchanged ground tiles out, snow kept), a damaged film
# refused with its ERROR line, and the shipped film (data/benchmark_stress) read whole.   python live/test_demo_tape.py
import gzip, io, lzma, os, struct, subprocess, sys, tempfile, zlib
from contextlib import redirect_stdout
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
box = test_guard.sandbox('demo_tape')
import demo_tape as dt
test_guard.seal()

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


U, H = dt.UPLINK[1], 47823
tile = lambda v: bytes([v]) * 4096


def film(snow):
    pk = [(0.0, H, b'MOD' + struct.pack('<I', 1) + b'\x01\x80\x02\xe0\x01\x01'),
          (0.0, H, b'CUR' + struct.pack('<I', 0) + struct.pack('<4h', 2, 2, 0, 0) + bytes(16)),
          (0.5, H, b'MIS' + struct.pack('<I', 0) + b'MISS12.RES\0')]
    for i in range(30):
        t = 1.0 + i * 0.1
        pk.append((t, U, struct.pack('<4f', i, 2, 3, 4) + bytes(240)))                       # a state (no name)
        pk.append((t, H, b'HUZ' + struct.pack('<I', 100 + i) + zlib.compress(os.urandom(64) + bytes(320 * 400 * 2 - 64), 1)))
        pk.append((t, U, b'TEXL' + bytes([0, 2]) + zlib.compress(tile(7 if not (snow and i > 20) else 30) + tile(8), 6)))
    return pk


def write(path, pk, xz=False):
    with (lzma.open if xz else gzip.open)(path, 'wb') as f:
        for t, port, p in pk:
            f.write(struct.pack('<dHI', t, port, len(p))); f.write(p)


d = tempfile.mkdtemp(dir=box)
one = film(False)
for xz in (False, True):
    p = os.path.join(d, 'f%d.gz' % xz)
    write(p, one, xz)
    check('read back (%s)' % ('xz' if xz else 'gzip'), dt.read(p, True) == one)

for snow in (False, True):
    src, out = os.path.join(d, 's%d.gz' % snow), os.path.join(d, 'o%d.gz' % snow)
    write(src, film(snow))
    with redirect_stdout(io.StringIO()):
        dt.slim(src, out)
    a, b = dt.read(src, True), dt.read(out, True)
    check('slim: packed as xz', open(out, 'rb').read(6) == dt.XZ)
    kinds = [dt.kind(x[1], x[2]) for x in b]
    check('slim: cursor out', b'hCUR' not in kinds)
    check('slim: ground tiles %s' % ('kept (snow)' if snow else 'out (never changed)'), (b'TEXL' in kinds) == snow)
    huz_a = [x for x in a if dt.kind(x[1], x[2]) == b'hHUZ']
    huz_b = [x for x in b if dt.kind(x[1], x[2]) == b'hHUZ']
    check('slim: every HUD picture there, same time and number', [(x[0], x[2][:7]) for x in huz_a] == [(x[0], x[2][:7]) for x in huz_b])
    check('slim: HUD pictures blank', all(zlib.decompress(x[2][7:]) == bytes(320 * 400 * 2) for x in huz_b))
    rest = lambda l: [x for x in l if dt.kind(x[1], x[2]) not in (b'hHUZ', b'hCUR', b'TEXL')]
    check('slim: the rest untouched, in order', rest(a) == rest(b))
    check('slim: smaller', os.path.getsize(out) < os.path.getsize(src), (os.path.getsize(src), os.path.getsize(out)))

# a damaged film: the ERROR line the launcher shows, exit 1, Uplink never started (no Godot named that exists). It
# binds the film's order port (47826) for a moment: TN_TEST_NO_PORT=1 skips it (an Uplink of the owner's open)
bad = os.path.join(d, 'bad.gz')
whole = open(os.path.join(d, 'o0.gz'), 'rb').read()
open(bad, 'wb').write(whole[:len(whole) // 2])
env = dict(os.environ, GODOT=os.path.join(d, 'no_godot.exe'))
if os.environ.get('TN_TEST_NO_PORT') != '1':
    r = subprocess.run([sys.executable, os.path.join(HERE, 'demo_tape.py'), 'play', '--bench', '--tape', bad], capture_output=True, text=True, env=env, timeout=60)
    check('damaged film: exit 1 and its ERROR line', r.returncode == 1 and r.stdout.startswith('ERROR: The benchmark\'s film could not be read'),
          (r.returncode, r.stdout.strip()[:120], r.stderr.strip()[-200:]))
    # packed and whole but no film in it (xz of other bytes): the same line, on stdout (the launcher reads it there only)
    nofilm = os.path.join(d, 'nofilm.gz')
    open(nofilm, 'wb').write(lzma.compress(os.urandom(4000)))
    r = subprocess.run([sys.executable, os.path.join(HERE, 'demo_tape.py'), 'play', '--bench', '--tape', nofilm], capture_output=True, text=True, env=env, timeout=60)
    check('no film in it: exit 1 and the damaged line on stdout', r.returncode == 1 and r.stdout.startswith('ERROR: The benchmark\'s film could not be read'),
          (r.returncode, r.stdout.strip()[:120], r.stderr.strip()[-200:]))
    # the order port taken (a film window left open): its ERROR line on stdout too
    import socket
    held = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        held.bind(dt.ORDERS)
        r = subprocess.run([sys.executable, os.path.join(HERE, 'demo_tape.py'), 'play', '--bench', '--tape', os.path.join(d, 'f0.gz')], capture_output=True, text=True, env=env, timeout=60)
        check('another film open: exit 1 and its ERROR line on stdout', r.returncode == 1 and r.stdout.startswith('ERROR: Another film is still open'),
              (r.returncode, r.stdout.strip()[:120], r.stderr.strip()[-200:]))
    finally:
        held.close()

# the film Uplink ships: read whole, xz, every packet in time order, nothing of the game's cockpit or ground in it
ship = os.path.join(os.path.dirname(HERE), 'data', 'benchmark_stress', 'tape.gz')
if os.path.exists(ship):
    pk = dt.read(ship, True)
    kinds = {dt.kind(x[1], x[2]) for x in pk}
    check('shipped film: read whole', len(pk) > 50000 and pk[-1][0] > 100.0, (len(pk), pk[-1][0] if pk else None))
    check('shipped film: in time order', all(pk[i][0] <= pk[i + 1][0] for i in range(len(pk) - 1)))
    check('shipped film: no ground tiles, no cursor', not (kinds & {b'TEXL', b'hCUR'}))
    check('shipped film: HUD pictures blank', all(zlib.decompress(x[2][7:]) == bytes(320 * 400 * 2) for x in pk if dt.kind(x[1], x[2]) == b'hHUZ'))
else:
    check('shipped film there', False, ship)

print('ALL OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

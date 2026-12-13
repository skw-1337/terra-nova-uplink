# Test of tnre.Guest's reads when the game goes away, on a real process (a child Python, no game): a wrong address in
# a game still running gives None; a game whose memory no longer reads at all (DOSBox closing by itself: the game's
# Exit, its window closed) or whose process has ended stops the bridge with one line and exit code 0, no traceback;
# during the bridge's own exit handlers (quiet) a failed read is None again. And its writes: never outside the game's
# memory (refused, said once a place), the last one said when the game closes, with DOSBox's exit code and what the
# bridge was doing; and DOSBox's own last lines (its stderr.txt in the game's _DOSBOX folder) when it did not end by
# its own exit or when they tell of a failure.   python live/test_tnre_gone.py
import contextlib, ctypes, io, os, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('tnre_gone')
import tnre
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


def read(g, lin):
    """(what the read gave, the exit code it asked for or None, what it printed)"""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            return g.read(lin, 8), None, out.getvalue()
        except SystemExit as e:
            return None, e.code, out.getvalue()


child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(120)'], stdin=subprocess.DEVNULL)
tmp = test_guard.fake_game()                                    # ("the game's folder", a fake one: DOSBox's stderr.txt in _DOSBOX)
os.makedirs(os.path.join(tmp, '_DOSBOX'))
ERR = os.path.join(tmp, '_DOSBOX', 'stderr.txt')
PLAIN = ['2026-12-06 16:54:4%d.111 | DISPLAY: VESA 848x480 256-colour graphics mode 222h at 69.944 Hz VFR' % k for k in range(9)]
FAILED = ['2026-12-06 16:56:35.026 | Illegal read from 95b0617, CS:IP      180:      11',
          '2026-12-06 16:56:35.027 | ABORT: CALL:Descriptor type 0x13 unsupported']


def put(lines):
    with open(ERR, 'w') as fh:
        fh.write(os.linesep.join(lines) + os.linesep)


put(PLAIN)
os.environ['TN_GAME_DIR'] = tmp
try:
    time.sleep(0.5)
    g = tnre.Guest.__new__(tnre.Guest)
    g.pid = child.pid
    g.h = tnre.k32.OpenProcess(0x0010 | 0x0020 | 0x0008 | 0x0400, False, child.pid)
    ctypes.windll.kernel32.GetModuleHandleW.restype = ctypes.c_void_p
    image = ctypes.windll.kernel32.GetModuleHandleW(None)        # (the same python.exe: the same address in the child)
    NOWHERE = 0x1000                                             # (never mapped in any process)
    check('the child is open and its image reads', bool(g.h) and (g._raw_read(image, 2) == b'MZ'), hex(image or 0))

    g.base = image - tnre.BIOS_DATE_OFF                          # ("the game's memory" is there: its BIOS date reads)
    r, code, said = read(g, tnre.BIOS_DATE_OFF)
    check('a good address: its bytes', r is not None and r[:2] == b'MZ' and code is None and said == '', (r, code, said))
    r, code, said = read(g, NOWHERE - g.base)
    check('a wrong address in a game still running: None, nothing said, the bridge goes on', r is None and code is None and said == '', (r, code, said))

    g.base = NOWHERE - tnre.BIOS_DATE_OFF                        # (the game's memory freed, its process still there)
    tnre._gone_said.clear()
    r, code, said = read(g, 0x449)
    check('the game\'s memory gone, DOSBox still closing: one line, exit 0', code == 0 and said.count('\n') == 1 and
          'the game was closed (DOSBox pid %d is closing): the bridge stops' % child.pid in said, (r, code, said))
    r, code, said = read(g, 0x449)
    check('again (another thread): exit 0, not said twice', code == 0 and said == '', (code, said))

    # writes: a block of the child's own that can be written (its "game memory": 2 MB), nothing outside it
    k = tnre.k32
    k.VirtualAllocEx.restype = ctypes.c_void_p
    k.VirtualAllocEx.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_uint32]
    mem = k.VirtualAllocEx(g.h, None, 0x200000, 0x3000, 0x04)
    g.base = mem
    g.size = g._size()
    check("the game's memory: its size is its block's", g.size == 0x200000, hex(g.size))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        g.write(0x20, b'abcd'); inside = g._raw_read(mem + 0x20, 4)
        g.write(0x1FFFFC, b'wxyz'); edge = g._raw_read(mem + 0x1FFFFC, 4)
        g.write(0x1FFFFD, b'1234'); g.write(-4, b'1234'); g.write(0x7FFFFFFF, b'1'); g.write(0x1FFFFD, b'1234')
    said = out.getvalue()
    check('a write inside: done', inside == b'abcd' and edge == b'wxyz', (inside, edge))
    check('a write outside (past the end, before the start, far away): refused, said once a place, nothing written',
          said.count('write refused') == 3 and g._raw_read(mem + 0x1FFFFC, 4) == b'wxyz' and g.last_write[0] == 0x1FFFFC, said)
    check('the refusal names the line that asked', 'test_tnre_gone.py line' in said, said)

    check("DOSBox's last lines: the last six of its stderr.txt", tnre.dosbox_said() == PLAIN[-6:], tnre.dosbox_said())
    old = time.time() - 600; os.utime(ERR, (old, old))
    check("... not an earlier session's (a file ten minutes old), nor with no such folder",
          tnre.dosbox_said() == [] and tnre.dosbox_said(os.path.join(tmp, 'none')) == [])
    put(PLAIN + FAILED)
    g.base = NOWHERE - tnre.BIOS_DATE_OFF
    tnre._gone_said.clear()
    r, code, said = read(g, 0x449)
    check('DOSBox closing after a failure of the game: its last lines are said',
          code == 0 and said.count('DOSBox said: ') == 6 and said.rstrip().endswith('DOSBox said: ' + FAILED[1]), said)
    put(PLAIN)

    g.base = image - tnre.BIOS_DATE_OFF
    child.kill(); child.wait()
    tnre._gone_said.clear()
    tnre.last_words[0] = lambda: "an order's keys were going"
    r, code, said = read(g, tnre.BIOS_DATE_OFF)
    check('the process ended: said with its exit code, exit 0', code == 0 and
          'the game was closed (DOSBox pid %d ended, exit code 0x1): the bridge stops' % child.pid in said, (r, code, said))
    check('and the last write and what the bridge was doing', 'last write to the game: 0x1ffffc (4 bytes), ' in said and
          "at that moment: an order's keys were going" in said, said)
    check("and DOSBox's last lines (it did not end by its own exit)", said.count('DOSBox said: ') == 6, said)
    tnre.last_words[0] = None

    tnre.quiet()
    r, code, said = read(g, tnre.BIOS_DATE_OFF)
    check('during the bridge\'s exit handlers: None, nothing said', r is None and code is None and said == '', (r, code, said))
finally:
    tnre._quiet[0] = False
    if child.poll() is None: child.kill()
    shutil.rmtree(tmp, ignore_errors=True)
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

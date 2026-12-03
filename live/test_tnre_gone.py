# Test of tnre.Guest's reads when the game goes away, on a real process (a child Python, no game): a wrong address in
# a game still running gives None; a game whose memory no longer reads at all (DOSBox closing by itself: the game's
# Exit, its window closed) or whose process has ended stops the bridge with one line and exit code 0, no traceback;
# during the bridge's own exit handlers (quiet) a failed read is None again.   python live/test_tnre_gone.py
import contextlib, ctypes, io, os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import tnre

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

    g.base = image - tnre.BIOS_DATE_OFF
    child.kill(); child.wait()
    tnre._gone_said.clear()
    r, code, said = read(g, tnre.BIOS_DATE_OFF)
    check('the process ended: one line, exit 0', code == 0 and 'the game was closed (DOSBox pid %d ended): the bridge stops' % child.pid in said, (r, code, said))

    tnre.quiet()
    r, code, said = read(g, tnre.BIOS_DATE_OFF)
    check('during the bridge\'s exit handlers: None, nothing said', r is None and code is None and said == '', (r, code, said))
finally:
    tnre._quiet[0] = False
    if child.poll() is None: child.kill()
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

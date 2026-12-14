# Static checks of the launcher's handling of a game run as administrator and of reused pids (sweep of 14/12/2026).
# Reads TerraNovaUplink.cs / TerraNovaCoop.cs only: no build, no process, no window.
#   python live/test_launcher_admin.py
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
L = os.path.join(HERE, '..', 'launcher')
fails = 0


def check(name, ok):
    global fails
    print(('ok    ' if ok else 'FAIL  ') + name)
    if not ok:
        fails += 1


def body(src, head):
    i = src.index(head)
    j = src.index('\n    }\n', i)
    return src[i:j]


up = open(os.path.join(L, 'TerraNovaUplink.cs'), 'rb').read()
co = open(os.path.join(L, 'TerraNovaCoop.cs'), 'rb').read()
check('TerraNovaUplink.cs and TerraNovaCoop.cs byte-identical', up == co)
src = up.decode('utf-8').replace('\r\n', '\n')

el = body(src, 'static void Elevated(Process p)')
check('Elevated: hint keyed by pid and start time', 'string key = ProcKey(p);' in el and 'elevatedSaid.Add(key)' in el)
check('Elevated: the red hint only when no game of ours is open (another admin DOSBox game is not ours)',
      'Status(ADMIN_HINT, CRed)' in el and '!GameOpen()' in el and el.index('!GameOpen()') < el.index('Status(ADMIN_HINT'))
check('Elevated: a young program asked again soon, not said', 'if (young) return;' in el and el.index('if (young) return;') < el.index('Status(ADMIN_HINT'))

al = body(src, 'static bool Alive(int id, long ticks)')
check('Alive: exited -> false', 'if (st == 0) return false;' in al)
check('Alive: start time known -> compared (a reused pid is not alive)', 'return SameStart(start, ticks);' in al)
check('Alive: nothing readable (not even the wait) -> pruned',
      'if (st == -1) return false;' in al and al.index('SameStart(start, ticks)') < al.index('if (st == -1) return false;') < al.index('return true;'))
check('Alive: no HasExited (access denied read as exited before)', 'HasExited' not in al)

ps = body(src, 'static int ProcState(int pid, out DateTime startUtc)')
check('ProcState: limited query + SYNCHRONIZE, then SYNCHRONIZE alone', 'PROC_QUERY_LIMITED | PROC_SYNCHRONIZE' in ps and 'OpenProcess(PROC_SYNCHRONIZE' in ps)
check('ProcState: still running = WAIT_TIMEOUT', '0x102' in ps)

print('all passed' if not fails else '%d failed' % fails)
sys.exit(1 if fails else 0)

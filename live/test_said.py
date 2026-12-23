# Checks of live/said.py: the launcher's window closed while its programs run (their lines are read by nobody any more).
#   python live/test_said.py        (no game, no window; exit 0 = all pass)
import ast
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import said                                                  # noqa: E402

fails = 0


def check(ok, name):
    global fails
    print(('ok   ' if ok else 'FAIL ') + name)
    fails += 0 if ok else 1


CHILD = '''
import sys, threading
sys.path.insert(0, sys.argv[1])
if sys.argv[2] == 'yes':
    import said
    said.keep_going()
print('first', flush=True)
print('first', file=sys.stderr, flush=True)
sys.stdin.readline()                                         # (the launcher closes meanwhile)
for i in range(3000):
    print('line %d ' % i + 'x' * 60, flush=i % 2 == 0)
    print('line %d' % i, file=sys.stderr, flush=True)
t = threading.Thread(target=lambda: print('another thread', flush=True))
t.start(); t.join()
open(sys.argv[3], 'w').write('reached')
'''


def run(kept, close):
    """a program started as the launcher starts it, both pipes closed (or read to their end) once it has spoken:
    (exit code, it got to its end, what was read)"""
    with tempfile.TemporaryDirectory() as d:
        end = os.path.join(d, 'end.txt')
        p = subprocess.Popen([sys.executable, '-u', '-c', CHILD, HERE, 'yes' if kept else 'no', end], stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        out = [p.stdout.readline(), p.stderr.readline()]
        if close:
            p.stdout.close(); p.stderr.close()
            p.stdin.write(b'go\n'); p.stdin.close()
            code = p.wait(60)
        else:
            a, b = p.communicate(b'go\n', 60)
            out, code = [out[0] + a, out[1] + b], p.returncode
        return code, os.path.exists(end), out


code, reached, out = run(False, True)
check(code != 0 and not reached, 'as before: the launcher closed, the program stops at its next line (exit code %d)' % code)
code, reached, out = run(True, True)
check(code == 0 and reached, 'the launcher closed: the program goes on to its end, its other threads too (exit code %d)' % code)
code, reached, out = run(True, False)
check(code == 0 and reached and out[0].count(b'line ') == 3000 and out[1].count(b'line ') == 3000 and b'another thread' in out[0],
      'the launcher open: every line reaches it, in both pipes')
was = sys.stdout, sys.stderr
said.keep_going(); one = sys.stdout; said.keep_going()
same, sys.stdout, sys.stderr = sys.stdout is one and one.encoding == was[0].encoding, was[0], was[1]
check(same, 'asked twice: wrapped once, the rest of the stream as it was')


class Cut:
    """a pipe nobody reads any more, which says so at each call (the child above only sees its lines fail)"""

    def write(self, s):
        raise OSError(22, 'cut')

    def flush(self):
        raise BrokenPipeError(32, 'cut')


w = said.Lines(Cut())
try:
    ok = w.write('a line') == 6 and w.flush() is None
except OSError:
    ok = False
check(ok, 'a cut pipe: neither the line nor its flush stops the program')


def where(name):
    """in this program: the lines of said.keep_going() and of the first print that is not inside a function"""
    tree = ast.parse(open(os.path.join(HERE, name), encoding='utf-8').read())
    calls = [n for n in ast.walk(tree) if isinstance(n, ast.Call)]
    inside = {id(c) for f in ast.walk(tree) if isinstance(f, (ast.FunctionDef, ast.Lambda)) for c in ast.walk(f)}
    keep = [n.lineno for n in calls if ast.unparse(n.func) == 'said.keep_going']
    first = [n.lineno for n in calls if ast.unparse(n.func) == 'print' and id(n) not in inside]
    return keep, min(first or [1 << 30])


for f in ('live_bridge.py', 'mission_play.py'):
    keep, first = where(f)
    check(len(keep) == 1 and keep[0] < first, '%s asks for it before its first line' % f)

# the launcher watches the bridge for its first 12 seconds: its window closed then (stopping, as STOP, and quitting) must
# not close that bridge, or its Uplink stays on a still picture
cs = open(os.path.join(HERE, '..', 'launcher', 'TerraNovaUplink.cs'), encoding='utf-8').read()
at = cs.index('closing the bridge started during STOP')
rule = cs[cs.rindex('\n        if (', 0, at) + 1:at].split('\n')[0]
closing = cs[cs.index('form.FormClosing += delegate'):].split('\n')[0]
check('!quitting' in rule and 'quitting = true;' in closing, 'the launcher closed in the first seconds of the bridge: left alone too')

print('%d failed' % fails)
sys.exit(1 if fails else 0)

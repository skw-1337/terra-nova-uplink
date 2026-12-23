# A thread of the bridge is started once every name its functions read at module level is there. The cockpit's was
# started 650 lines above `guest = None`: on a game already in a mission it could end on its first picture (NameError),
# and the window stayed without a cockpit until Uplink was started again (22/12/2026). Read from the source, nothing run.
#   python live/test_bridge_threads.py
import ast
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def bound(tree):
    """module level: {name: the line it first gets a value}, {function: its node}"""
    first, funcs = {}, {}

    def walk(body):
        for st in body:
            if isinstance(st, (ast.FunctionDef, ast.ClassDef)):
                first.setdefault(st.name, st.lineno)
                funcs[st.name] = st
                continue
            if isinstance(st, (ast.Import, ast.ImportFrom)):
                for a in st.names:
                    first.setdefault((a.asname or a.name).split('.')[0], st.lineno)
            elif isinstance(st, (ast.If, ast.For, ast.While, ast.Try, ast.With)):
                if isinstance(st, ast.For):
                    for x in ast.walk(st.target):
                        if isinstance(x, ast.Name):
                            first.setdefault(x.id, st.lineno)
                for part in ('body', 'orelse', 'finalbody'):
                    walk(getattr(st, part, None) or [])
                for h in getattr(st, 'handlers', None) or []:
                    walk(h.body)
            else:
                for x in ast.walk(st):
                    if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Store):
                        first.setdefault(x.id, x.lineno)
    walk(tree.body)
    return first, funcs


def read(fn):
    """the names a function takes from outside itself"""
    own = {a.arg for a in ast.walk(fn) if isinstance(a, ast.arg)}
    own |= {h.name for h in ast.walk(fn) if isinstance(h, ast.ExceptHandler) and h.name}
    own |= {(a.asname or a.name).split('.')[0] for x in ast.walk(fn) if isinstance(x, (ast.Import, ast.ImportFrom)) for a in x.names}
    own |= {x.id for x in ast.walk(fn) if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Store)}
    own -= {n for x in ast.walk(fn) if isinstance(x, ast.Global) for n in x.names}
    return {x.id for x in ast.walk(fn) if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Load)} - own


def too_late(src):
    """[(thread's function, line started, name, line the name is there from, functions that read it)]"""
    tree = ast.parse(src)
    first, funcs = bound(tree)
    out, n = [], 0
    for call in ast.walk(tree):
        if not (isinstance(call, ast.Call) and isinstance(call.func, ast.Attribute) and call.func.attr == 'Thread'):
            continue
        for k in call.keywords:
            if k.arg != 'target' or not isinstance(k.value, ast.Name) or k.value.id not in funcs:
                continue
            n += 1
            seen, todo, late = set(), [k.value.id], {}
            while todo:
                f = todo.pop()
                if f in seen:
                    continue
                seen.add(f)
                for name in read(funcs[f]):
                    if name in funcs:
                        todo.append(name)
                    if first.get(name, 0) > call.lineno:
                        late.setdefault(name, set()).add(f)
            out += [(k.value.id, call.lineno, name, first[name], sorted(fs)) for name, fs in sorted(late.items())]
    return n, out


# the test itself: a thread started too soon is found, one started after is not
n, bad = too_late('import threading\ndef f():\n    return x\ndef g():\n    f()\nthreading.Thread(target=g).start()\nx = 1\n')
assert (n, [b[:3] for b in bad]) == (1, [('g', 6, 'x')]), (n, bad)
assert too_late('import threading\ndef f():\n    return x\nx = 1\nthreading.Thread(target=f).start()\n') == (1, [])

n, bad = too_late(open(os.path.join(HERE, 'live_bridge.py'), encoding='utf-8').read())
for f, line, name, there, by in bad:
    print('FAIL: %s, started at line %d, reads %s (%s), there from line %d only' % (f, line, name, ', '.join(by), there))
print('test_bridge_threads: %d threads, %d names read before they are there' % (n, len(bad)))
sys.exit(1 if bad or n < 3 else 0)

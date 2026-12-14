# The intro's videos by name, in the English and the French game (OPENERF.SMK: the French opening film): the bridge's
# "Skip the intro videos" (live_bridge.py menu_step) and the host's state for the co-op guest (host_state.py, INTRO)
# know both, as coop_skip.py's NEVER does. Reads the sources only (nothing started, no port).
#   python live/test_intro_names.py
import ast, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
fails = 0


def check(ok, what):
    global fails
    fails += not ok
    print(('  ok    ' if ok else '  FAIL  ') + what)


def tuples(path, pattern):
    src = open(os.path.join(HERE, path), encoding='utf-8').read()
    return [ast.literal_eval(m) for m in re.findall(pattern, src)]


skip = tuples('live_bridge.py', r"if nom not in (\([^)]*\)) or mode == 0")
check(len(skip) == 1 and {'', 'LGA', 'OPENERA', 'OPENERF'} <= set(skip[0]), 'live_bridge.py intro skip: LGA, OPENERA, OPENERF')
intro = tuples('host_state.py', r"elif movie in (\([^)]*\)):\s*(?:#[^\n]*)?\n\s*st = INTRO")
check(len(intro) == 1 and {'LGA', 'OPENERA', 'OPENERF'} <= set(intro[0]), 'host_state.py INTRO: LGA, OPENERA, OPENERF')
never = tuples('coop_skip.py', r"(?m)^NEVER = (\([^)]*\))")
check(len(never) == 1 and 'OPENERF' in never[0], 'coop_skip.py NEVER has OPENERF')
print('%s' % ('all pass' if not fails else '%d FAIL' % fails))
sys.exit(1 if fails else 0)

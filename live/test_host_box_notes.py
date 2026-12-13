# Checks of host_state.py's notes for the co-op guest (flags 16, 32, 64 of 'HST'): a box waiting for the host's
# answer, his photo mode, the objectives failed (and a failed mission told apart from his own abort), TN_COOP_BOX_NOTES;
# and read() turn by turn on a stand-in for the game's memory: no flicker as the mission ends, a No to the failed
# mission's box then his own Ctrl+Esc abort said as his abort.
#   python live/test_host_box_notes.py   (exit 0 = all passed)
import os
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('host_box_notes')
import host_state
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = []


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok: fails.append(what)


class Mem:
    def __init__(self): self.b = bytearray(0x400000)
    def read(self, a, n): return bytes(self.b[a:a + n])


me = sys.modules['__main__']
SHOWN, ABORT = 0x35B6D0, 0x35A95C
mem = Mem()
hs = host_state.HostState(mem, 0x3C3240, 0x441350, lambda pk: None)
box = [False]
me.FAIL_BOX = (SHOWN, 0x35979E)
me.boite_attend = lambda: box[0]
me.photo = {'want': False, 'ours': False}

check('the mission running: no note', hs.notes(host_state.MISSION_ON) == 0)
box[0] = True
check('a box waits (PAUSED): 16', hs.notes(host_state.PAUSED) == 16)
check('(MISSION_ON: no box said, the game is not held)', hs.notes(host_state.MISSION_ON) == 0)
mem.b[SHOWN] = 1
check('the failed mission\'s box: 16 + 64', hs.notes(host_state.PAUSED) == 16 | 64)
box[0] = False
check('answered No, the objectives still failed: 64', hs.notes(host_state.MISSION_ON) == 64)
mem.b[SHOWN] = 0
me.photo['ours'] = True
check('the photo mode: 32', hs.notes(host_state.MISSION_ON) == 32)
me.photo['ours'] = False
me.photo.update(want=True, fail=True)
check('the photo mode asked, the game would not pause: no 32', hs.notes(host_state.MISSION_ON) == 0)
me.photo.update(fail=False)
check('the photo mode asked (the player\'s own pause): 32', hs.notes(host_state.MISSION_ON) == 32)
me.photo.update(want=False)

# after the mission: aborted, with or without the objectives failed
hs.abort_at = ABORT
mem.b[ABORT:ABORT + 4] = struct.pack('<I', 1)
hs.failed = False
check('his own abort: said as an abort', hs._aborted(0) == "the game's abort flag" and not hs.failed)
check('his own abort: no 64 after', hs.notes(host_state.AFTER) == 0)
mem.b[SHOWN] = 1
check('Yes to the failed mission\'s box: failed', 'objectives failed' in hs._aborted(0) and hs.failed)
check('then 64 after the mission', hs.notes(host_state.AFTER) == 64)

# ---- read() itself, turn by turn (B2): the failed mission's box and the abort as the game's memory has them
import types
fake = types.ModuleType('coop_guest')
fake.host_entity = lambda g, pid: 5
sys.modules['coop_guest'] = fake
MASTER, TASK_AT = 0x3C3240, 0x300000
m2 = Mem()
u32 = lambda a, v: m2.b.__setitem__(slice(a, a + 4), struct.pack('<I', v))
u32(host_state.SCRIPT_VAR20, host_state.ABORTED)            # (the script's variable 20 is the game's abort dword)
u32(host_state.TASK, TASK_AT)
u32(host_state.MISSION, 16)
box[0] = False
h2 = host_state.HostState(m2, MASTER, 0x441350, lambda pk: None)


def turn(playing, shown=None, answered=None, answer=None, abort=None, pos=0x100):
    """one read of the host's game: his entity in use or not, the fail box's flags, the abort dword, the script"""
    m2.b[MASTER + 5 * 0x25:MASTER + 5 * 0x25 + 2] = b'\x01\x01' if playing else b'\x00\x00'
    for a, v in ((SHOWN, shown), (0x35979E, answered), (0x35979F, answer)):
        if v is not None: m2.b[a] = v
    if abort is not None: u32(host_state.ABORTED, abort)
    m2.b[TASK_AT + 0x10:TASK_AT + 0x12] = struct.pack('<H', pos)
    st = h2.read(False, '')[0]
    return st, h2.notes(st)


turn(False, 0, 1, 0, 0, pos=0x1A9B)                         # Mission Outfitting
turn(True)
st, n = turn(True, shown=1, answered=0)                     # the objectives failed: the game's box, waiting
check('read: the failed mission\'s box open in the mission: 64', st == host_state.MISSION_ON and n & 64)
turn(True, answered=1, answer=1, abort=1)                   # Yes
st, n = turn(False)
check('read: Yes to it, the mission over: aborted + failed (8 + 64)', st == host_state.AFTER and h2.aborted and n == 64)
st, n = turn(True)                                          # (his entity reads in use again a moment)
check('read: his entity in use again a moment after: still aborted + failed, no flicker', h2.aborted and h2.failed)
st, n = turn(False)
check('read: ... and after it', st == host_state.AFTER and h2.aborted and n == 64)

turn(False, 0, 1, 0, 0, pos=0x1A9B)                         # Replay: Mission Outfitting again
check('read: the outfitting screen clears it', not h2.aborted and not h2.failed)
turn(True)
turn(True, shown=1, answered=0)                             # the failed mission's box ...
turn(True, answered=1, answer=0)                            # ... answered No: he plays on
st, n = turn(True)
check('read: No to it: the objectives still failed in the mission (64)', n & 64 and not h2.aborted)
turn(True, answered=0)                                      # later his own Ctrl+Esc box ("shown" still set)
turn(True, answered=1, answer=1, abort=1)                   # Yes
st, n = turn(False)
check('read: No, then his own Ctrl+Esc Yes: his abort (8), not "objectives failed"', h2.aborted and not h2.failed and n == 0)

u32(host_state.ABORTED, 0)                                  # a new mission (the game clears its abort dword) ...
st, n = turn(True)                                          # ... without the outfitting screen read between
check('read: a new mission (the abort dword cleared): no abort left', not h2.aborted and not h2.failed)

r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import host_state; print(host_state.NOTES)'
                    % os.path.dirname(os.path.abspath(__file__))], env=dict(os.environ, TN_COOP_BOX_NOTES='0'),
                   capture_output=True, text=True)
check('TN_COOP_BOX_NOTES=0: off', r.stdout.strip() == 'False')
host_state.NOTES = False
check('off: no notes', hs.notes(host_state.PAUSED) == 0 and hs.notes(host_state.AFTER) == 0)

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

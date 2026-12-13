# Checks of host_state.py's notes for the co-op guest (flags 16, 32, 64 of 'HST'): a box waiting for the host's
# answer, his photo mode, the objectives failed (and a failed mission told apart from his own abort), TN_COOP_BOX_NOTES.
#   python live/test_host_box_notes.py   (exit 0 = all passed)
import os
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import host_state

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

r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import host_state; print(host_state.NOTES)'
                    % os.path.dirname(os.path.abspath(__file__))], env=dict(os.environ, TN_COOP_BOX_NOTES='0'),
                   capture_output=True, text=True)
check('TN_COOP_BOX_NOTES=0: off', r.stdout.strip() == 'False')
host_state.NOTES = False
check('off: no notes', hs.notes(host_state.PAUSED) == 0 and hs.notes(host_state.AFTER) == 0)

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

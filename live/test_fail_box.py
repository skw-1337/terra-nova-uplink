# Checks of fail_box.py against a stand-in for the game's memory: the box's two flags found in the English and the
# French code, the game's screen sent only while the box is open in a mission, TN_FAIL_BOX=0 as before; the general
# rule (the game's pause flag in the mission's video mode: its boxes, its pause; not the help page, not the options
# page, not the photo mode), the Yes / No dialog's handler found and seen waiting, Enter held back only then, and the
# switches TN_GAME_BOX, TN_BOX_ENTER; Enter held to its release (EnterGuard), the log's words on the screen held
# (describe), the game's boxes answering presses only (in the code images when given); and the bridge's own post_key,
# entree_retenue, boite_attend and menu_step run on stand-ins (their code from live_bridge.py, not searched as text).
#   python live/test_fail_box.py [snapshot .bin.gz taken with the box open ...] [--closed snapshot ...]
#   (exit 0 = all passed; the game's code images en_img.bin / fr_img.bin, base 0x1AB000: TN_CODE_IMAGES=dir)
# A snapshot (the game's first 0x1D00000 bytes, gzip) is also checked: box found, open, and its picture in the screen;
# after --closed: a snapshot of the mission running, where nothing is sent and no box waits.
import gzip
import os
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('fail_box')
import fail_box
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = []


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok: fails.append(what)


def code_with(shown, aborted, answered, base=0x200000):
    """the two code sequences, relocated, at made-up places of a code block read from 0x200000; and an unrelocated
    copy (addresses below 0x300000) before them, which must be passed over"""
    p = lambda v: struct.pack('<I', v)
    box = lambda s, a: bytes.fromhex('c605') + p(s) + bytes.fromhex('01e8c822fcff85c07417bf01000000893d') + p(a)
    wait = lambda a: bytes.fromhex('803d') + p(a) + bytes.fromhex('00750ee8f8860900803d') + p(a) + bytes.fromhex('0074f2')
    c = bytearray(0x140000)
    c[0x1000:0x1000 + 23] = box(0xB6D0, 0xA95C)
    c[0x2000:0x2000 + 20] = wait(0x979E)
    c[0x46182:0x46182 + 20] = wait(answered)
    c[0x83DC0:0x83DC0 + 23] = box(shown, aborted)
    return bytes(c)


for name, (sh, ab, an) in {'EN': (0x35B6D0, 0x35A95C, 0x35979E), 'FR': (0x35B6F0, 0x35A97C, 0x3597BA)}.items():
    check('%s: flags found' % name, fail_box.find(code_with(sh, ab, an)) == (sh, an))
check('unknown exe: nothing found', fail_box.find(bytes(0x140000)) is None)


class Mem:
    def __init__(self, b): self.b = b
    def read(self, a, n): return bytes(self.b[a:a + n])


SHOWN, ANSW, PAL = 0x35B6D0, 0x35979E, 0x44AE90
m = bytearray(0x1000000)
sb = 0x9F7B60
m[fail_box.SB:fail_box.SB + 4] = struct.pack('<i', sb)
for y in range(400):
    m[sb + 640 * y:sb + 640 * y + 320] = bytes([(x + y) & 0xFF for x in range(320)])
    m[sb + 640 * y + 320:sb + 640 * y + 640] = b'\xEE' * 320            # (the right half: never shown)
m[PAL:PAL + 768] = bytes((i * 3 + c) & 0xFF for i in range(256) for c in range(3))
g = Mem(m)
adr = (SHOWN, ANSW)


def state(shown, answered):
    m[SHOWN], m[ANSW] = shown, answered


state(1, 0)
im = fail_box.screen(g.read, adr, (320, 400), PAL)
check('open in a mission: the screen sent', im is not None and im.shape == (400, 320, 3))
if im is not None:
    v = (17 + 5) & 0xFF
    check('its pixels through the palette (left half only)', tuple(im[5, 17]) == ((v * 3) & 0xFF, (v * 3 + 1) & 0xFF, (v * 3 + 2) & 0xFF)
          and not (im == (0xEE * 3) & 0xFF).all(2).any())
check('menus (640 x 480) with a dialog: nothing', fail_box.screen(g.read, adr, (640, 480), PAL) is None)
state(1, 1)
check('answered: nothing', fail_box.screen(g.read, adr, (320, 400), PAL) is None)
state(0, 0)
check('not shown (a mission\'s start, a pause): nothing', fail_box.screen(g.read, adr, (320, 400), PAL) is None)
state(1, 0)
check('no flags (another exe): nothing', fail_box.screen(g.read, None, (320, 400), PAL) is None)
m[fail_box.SB:fail_box.SB + 4] = bytes(4)
check('no HD screen (TN+ in its 320 x 400 display): nothing', fail_box.screen(g.read, adr, (320, 400), PAL) is None)
m[fail_box.SB:fail_box.SB + 4] = struct.pack('<i', sb)

r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import fail_box; print(fail_box.ON)'
                    % os.path.dirname(os.path.abspath(__file__))], env=dict(os.environ, TN_FAIL_BOX='0'), capture_output=True, text=True)
check('TN_FAIL_BOX=0: off', r.stdout.strip() == 'False')
r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import fail_box; print(fail_box.ON)'
                    % os.path.dirname(os.path.abspath(__file__))], env={k: v for k, v in os.environ.items() if k != 'TN_FAIL_BOX'},
                   capture_output=True, text=True)
check('default: on', r.stdout.strip() == 'True')

# ---- the general rule (mission_screen): the game's pause flag, in the mission's video mode, frame 320 x 400
PAUSE = 0x35F3F4


def held_state(pause, vmode):
    m[PAUSE], m[0x449] = pause, vmode


state(0, 1)                                         # (no fail box: its flags say nothing)
held_state(1, 0x8A)
check('rule: a box / the pause in a mission: the screen sent', fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is not None)
held_state(1, 0x69)
check('rule: the help page (video mode 0x69): nothing (its screen holds leftovers)',
      fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is None)
held_state(1, 0x8A)
check('rule: the options page (640 x 480): nothing', fail_box.mission_screen(g.read, PAUSE, (640, 480), PAL) is None)
check('rule: the photo mode\'s pause (not in_mission for it): nothing',
      fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL, in_mission=False) is None)
check('rule: no pause flag found (another exe): nothing', fail_box.mission_screen(g.read, None, (320, 400), PAL) is None)
held_state(0, 0x8A)
check('rule: the mission running: nothing', fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is None)
held_state(2, 0x8A)
check('rule: any non-zero pause byte', fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is not None)
held_state(1, 0x8A)
state(1, 1)                                         # the fail box answered No, its "shown" left set: no matter now
check('rule: the stale "shown" flag changes nothing', fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is not None)
held_state(0, 0x8A)
check('rule: stale "shown", the mission running: nothing', fail_box.mission_screen(g.read, PAUSE, (320, 400), PAL) is None)
state(0, 0)


# ---- the Yes / No dialog: found in the code, seen waiting
def dialog_code(handler, answered, a2, head, base=0x200000):
    p = lambda v: struct.pack('<I', v)
    c = bytearray(0x140000)
    junk = bytes.fromhex('b8') + p(0x1788) + bytes.fromhex('30ed31d231db882d') + p(0x479E) + b'\x88\x2d' + p(0x479F) + \
        bytes.fromhex('31c9e8') + p(0x9D78A)                   # (an unrelocated copy: small addresses, passed over)
    c[0x0D97E:0x0D97E + len(junk)] = junk
    at, inst = 0x46149, 0xE38D8
    seq = bytes.fromhex('b8') + p(handler) + bytes.fromhex('30ed31d231db882d') + p(answered) + b'\x88\x2d' + p(a2) + \
        bytes.fromhex('31c9e8')
    seq += p((inst - (at + len(seq) + 4)) & 0xFFFFFFFF)
    c[at:at + len(seq)] = seq
    hook = bytes.fromhex('5689c684c9740cb8') + p(head)
    c[inst:inst + len(hook)] = hook
    return bytes(c)


for name, d in {'EN': (0x245788, 0x35979E, 0x35979F, 0x446EF0), 'FR': (0x2457D4, 0x3597BA, 0x3597BD, 0x446FA0)}.items():
    check('%s: dialog found' % name, fail_box.find_dialog(dialog_code(*d)) == (d[0], d[1], d[3]))
check('unknown exe: no dialog', fail_box.find_dialog(bytes(0x140000)) is None)
cimg = os.environ.get('TN_CODE_IMAGES')
for name, want in (('en', (0x245788, 0x35979E, 0x446EF0)), ('fr', (0x2457D4, 0x3597BA, 0x446FA0))):
    f = os.path.join(cimg, '%s_img.bin' % name) if cimg else ''
    if f and os.path.exists(f):
        img = open(f, 'rb').read()
        check('%s code image: dialog %s' % (name.upper(), want and tuple(hex(x) for x in want)),
              fail_box.find_dialog(img[0x200000 - 0x1AB000:0x340000 - 0x1AB000]) == want)
        sh = fail_box.find(img[0x200000 - 0x1AB000:0x340000 - 0x1AB000])
        check('%s code image: fail box flags too' % name.upper(), sh is not None and sh[1] == want[1])
        # (laptop review, B5: is Alt+X's or Ctrl+Esc's box another dialog, with another handler?) The game has one
        # Yes / No routine (EN / FR 0x246094: the one find_dialog reads), and its handler is installed there only; its
        # seven callers include the box after string 0x16F00B5 (Alt+X's, called from 12 key handlers) and the two
        # after 0x16F00B9 (Ctrl+Esc's "Abort Mission?" and the failed mission's): the same handler for all of them
        import re as _re
        cc = img[0x200000 - 0x1AB000:0x340000 - 0x1AB000]
        found = [mm for mm in _re.finditer(fail_box._DIALOG, cc, _re.S)
                 if struct.unpack('<I', mm.group(1))[0] >= 0x200000]
        start = cc.rfind(bytes.fromhex('535152565755'), found[0].start() - 0x200, found[0].start()) if found else -1
        calls_ = [o for o in range(len(cc) - 5) if cc[o] == 0xE8 and
                  (o + 5 + struct.unpack('<i', cc[o + 1:o + 5])[0]) == start] if start >= 0 else []
        ids = {struct.unpack('<I', cc[o - 9:o - 5])[0] for o in calls_ if cc[o - 10] == 0xB8}
        check('%s code image: one Yes / No dialog, one handler, for Alt+X (0x16F00B5) and Ctrl+Esc / fail (0x16F00B9) '
              '(%d callers)' % (name.upper(), len(calls_)),
              len(found) == 1 and struct.unpack('<I', found[0].group(1))[0] == want[0] and start + 0x200000 == 0x246094
              and len(calls_) == 7 and {0x16F00B5, 0x16F00B9} <= ids
              and cc.count(struct.pack('<I', want[0])) == 4)

DLG = (0x245788, 0x35979E, 0x446EF0)
HEAD = DLG[2]


def handlers(*hs):
    """the game's list of key handlers: nodes at made-up places, the list's end its head + 8"""
    nodes = [0xA00000 + 0x40 * i for i in range(len(hs))]
    m[HEAD:HEAD + 4] = struct.pack('<I', nodes[0] if nodes else HEAD + 8)
    for i, (nd, h) in enumerate(zip(nodes, hs)):
        m[nd:nd + 4] = struct.pack('<I', nodes[i + 1] if i + 1 < len(nodes) else HEAD + 8)
        m[nd + 0xD:nd + 0x11] = struct.pack('<I', h)


m[DLG[1]] = 0
handlers(0x275AB4, 0x244A30, 0x2E83A0, 0x2E5B6C)
check('no box (the mission, or its pause alone): not waiting', not fail_box.dialog_waiting(g.read, DLG))
handlers(0x245788, 0x275AB4, 0x244A30, 0x2E83A0, 0x2E5B6C)
check('a box open (its handler first): waiting', fail_box.dialog_waiting(g.read, DLG))
m[DLG[1]] = 1
check('answered: not waiting', not fail_box.dialog_waiting(g.read, DLG))
m[DLG[1]] = 0
handlers(0x2E39C4, 0x275AB4, 0x244A30)              # (its answer takes it out: a do-nothing in its place)
check('its handler taken out: not waiting', not fail_box.dialog_waiting(g.read, DLG))
handlers(0x275AB4, 0x245788)
check('its handler further down the list: waiting', fail_box.dialog_waiting(g.read, DLG))
m[0xA00000:0xA00004] = struct.pack('<I', 0xA00000)    # (a list that loops: given up)
check('a looping list: not known (None), no hang', fail_box.dialog_waiting(g.read, DLG) is None)
check('no dialog found: never waiting', fail_box.dialog_waiting(g.read, None) is False)


class FailAt:
    """the game's memory, its reads failing (raise, or b'' as the bridge's read on an error) from the address lo on"""
    def __init__(self, lo, how): self.lo, self.how = lo, how
    def read(self, a, n):
        if a >= self.lo:
            if self.how == 'raise': raise OSError('read failed')
            return b''
        return bytes(m[a:a + n])


handlers(0x275AB4, 0x244A30)
check('the list not read (a read raises): not known (None)', fail_box.dialog_waiting(FailAt(0xA00000, 'raise').read, DLG) is None)
check('the list not read (an empty read): not known (None)', fail_box.dialog_waiting(FailAt(0xA00000, 'empty').read, DLG) is None)
check('the answered flag not read: not known (None)', fail_box.dialog_waiting(FailAt(DLG[1], 'empty').read, DLG) is None)
handlers(0x275AB4, 0x244A30)
m[0xA00040:0xA00044] = struct.pack('<I', 0x10)       # (a pointer out of the game's memory)
check('a broken pointer in the list: not known (None)', fail_box.dialog_waiting(g.read, DLG) is None)
handlers(0x275AB4, 0x244A30)
check('the list read to its end, no box: False (not None)', fail_box.dialog_waiting(g.read, DLG) is False)
handlers(*([0x275AB4] * 40))
check('a list longer than the walk (40 handlers): not known (None)', fail_box.dialog_waiting(g.read, DLG) is None)
handlers(0x275AB4, 0x244A30)

# ---- the pause alone (plain_pause): Uplink keeps its view; a box waiting, the fail box open: the game's screen
state(0, 0)                                         # (the fail box's "answered" is the dialog's: 0, a box could wait)
held_state(1, 0x8A)
handlers(0x275AB4, 0x244A30)
check('pause alone (P): plain', fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
handlers(0x245788, 0x275AB4)
check('a Yes / No box waits (Alt+X, Ctrl+Esc): not plain', not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
handlers(0x275AB4, 0x244A30)
state(1, 0)
check('the fail box open (its flags): not plain', not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
state(1, 1)
check('the fail box answered No ("shown" left set): plain', fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
state(0, 0)
m[0xA00000:0xA00004] = struct.pack('<I', 0xA00000)    # (a list that loops: a box can't be ruled out)
check('the list not read to its end (loop): not plain (a box may be up: the game\'s screen)',
      not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
handlers(0x275AB4, 0x244A30)
check('the list not read (a read fails): not plain', not fail_box.plain_pause(FailAt(0xA00000, 'raise').read, PAUSE,
                                                                             (320, 400), DLG, adr))
check('... nor with an empty read', not fail_box.plain_pause(FailAt(0xA00000, 'empty').read, PAUSE, (320, 400), DLG, adr))
check('the list read again: plain', fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
check('no dialog found in this exe: not plain (the screen as before)', not fail_box.plain_pause(g.read, PAUSE, (320, 400), None, adr))
check('the options page (640 x 480): not plain (photographed whole)', not fail_box.plain_pause(g.read, PAUSE, (640, 480), DLG, adr))
check('the photo mode\'s pause: not plain', not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr, in_mission=False))
held_state(0, 0x8A)
check('the mission running: not plain', not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
held_state(1, 0x69)
check('the help page (video mode 0x69): not plain', not fail_box.plain_pause(g.read, PAUSE, (320, 400), DLG, adr))
held_state(0, 0x8A)
state(0, 0)
m[DLG[1]] = 0
for val, want in (('0', 'False'), (None, 'True'), ('1', 'True')):
    env_ = {k: v for k, v in os.environ.items() if k not in ('TN_GAME_BOX', 'TN_PAUSE_VIEW', 'TN_FAIL_BOX')}
    if val is not None: env_['TN_PAUSE_VIEW'] = val
    r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import fail_box; print(fail_box.PAUSE_VIEW)'
                        % os.path.dirname(os.path.abspath(__file__))], env=env_, capture_output=True, text=True)
    check('TN_PAUSE_VIEW=%s: PAUSE_VIEW %s' % (val, want), r.stdout.strip() == want)

# ---- Enter held back while a box waits (hold_enter)
ENTER, KP_ENTER, N_, ESC, P_, Y_ = 0x1C, 0xE01C, 0x31, 0x01, 0x19, 0x15
check('box waits: Enter held back', fail_box.hold_enter(ENTER, (320, 400), True))
check('box waits: the keypad\'s Enter held back', fail_box.hold_enter(KP_ENTER, (320, 400), True))
check('box waits: a key TN+ gives the game as Enter held back', fail_box.hold_enter(0x2F, (320, 400), True, mapped=0x801C))
check('box waits: N, Esc, Y, P go', not any(fail_box.hold_enter(k, (320, 400), True) for k in (N_, ESC, Y_, P_)))
check('box waits: a key TN+ moved elsewhere goes', not fail_box.hold_enter(0x2F, (320, 400), True, mapped=0x8031))
check('the pause alone (no box): Enter goes (the dropship)', not fail_box.hold_enter(ENTER, (320, 400), False))
check('the options page\'s boxes (640 x 480): Enter goes', not fail_box.hold_enter(ENTER, (640, 480), True))
for var, attr in (('TN_GAME_BOX', 'GAME'), ('TN_BOX_ENTER', 'NO_ENTER')):
    for val, want in (('0', 'False'), (None, 'True'), ('1', 'True'), ('yes', 'True')):
        env = {k: v for k, v in os.environ.items() if k not in ('TN_GAME_BOX', 'TN_BOX_ENTER', 'TN_FAIL_BOX')}
        if val is not None: env[var] = val
        r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import fail_box; print(fail_box.%s)'
                            % (os.path.dirname(os.path.abspath(__file__)), attr)], env=env, capture_output=True, text=True)
        check('%s=%s: %s %s' % (var, val, attr, want), r.stdout.strip() == want)
r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, %r); import fail_box; print(fail_box.GAME)'
                    % os.path.dirname(os.path.abspath(__file__))], env=dict(os.environ, TN_FAIL_BOX='0', TN_GAME_BOX='1'),
                   capture_output=True, text=True)
check('TN_FAIL_BOX=0 (the master switch): the general rule off too', r.stdout.strip() == 'False')

# ---- EnterGuard: Enter held back press by press, its repeats and its release with it; the box looked at only for Enter
calls = []


def waiting_now(v):
    def f():
        calls.append(1)
        return v[0]
    return f


box_on = [True]
eg = fail_box.EnterGuard()
w = waiting_now(box_on)
check('guard: Enter down while a box waits: held', eg.key(ENTER, True, w))
check('guard: its repeats held', eg.key(ENTER, True, w) and eg.key(ENTER, True, w))
check('guard: its release held too (the game never had its press)', eg.key(ENTER, False, w) and not eg.held)
calls.clear()
check('guard: other keys go, down and up, and the box is not looked at for them (35 reads a key)',
      not any(eg.key(k, d, w) for k in (N_, ESC, Y_, P_, 0x11) for d in (True, False)) and not calls)
check('guard: a key TN+ gives the game as Enter: held (the box looked at once)',
      eg.key(0x2F, True, w, lambda: 0x801C) and len(calls) == 1)
eg.key(0x2F, False, w)
box_on[0] = False
check('guard: no box: Enter goes, down and up', not eg.key(ENTER, True, w) and not eg.key(ENTER, False, w))
box_on[0] = True
check('guard: Enter pressed before the box came, released while it waits: the release goes (not left down)',
      not eg.key(KP_ENTER, False, w))
eg.key(ENTER, True, w)
box_on[0] = False                                   # (the box answered by N or a click, Enter still held)
check('guard: the box closed mid-press: its repeats still held (no new press reaches the game: the dropship\'s key)',
      eg.key(ENTER, True, w))
check('guard: ... and its release', eg.key(ENTER, False, w))
check('guard: the next press, no box: goes', not eg.key(ENTER, True, w))
eg.key(ENTER, False, w)
fail_box.NO_ENTER = False
box_on[0] = True
calls.clear()
check('guard: TN_BOX_ENTER=0: Enter goes, the box not looked at', not eg.key(ENTER, True, w) and not calls)
fail_box.NO_ENTER = True

# ---- what the log says of the screen held (describe): the box, the failed mission's, or no box (the pause, or another)
PAUSE2 = PAUSE
m[PAUSE2], m[0x449] = 1, 0x8A
handlers(0x245788, 0x275AB4)
state(1, 0)
check('describe: the failed mission\'s box', fail_box.describe(g.read, PAUSE2, DLG, adr, 0x38FB20).startswith(
    "the failed mission's box; pause byte 0x1, map view 0x0, video mode 0x8a"))
state(0, 0)
check('describe: another Yes / No box', fail_box.describe(g.read, PAUSE2, DLG, adr, 0x38FB20).startswith('a Yes / No box'))
handlers(0x275AB4)
m[0x38FB20:0x38FB24] = struct.pack('<I', 0x3A0000)
d = fail_box.describe(g.read, PAUSE2, DLG, adr, 0x38FB20)
check('describe: no box, the map\'s view said (%s)' % d, d.startswith('no box') and 'map view 0x3a0000' in d)
m[0x38FB20:0x38FB24] = bytes(4)
m[0xA00000:0xA00004] = struct.pack('<I', 0xA00000)
d = fail_box.describe(g.read, PAUSE2, DLG, adr, 0x38FB20)
check('describe: the list not read to its end: said so (%s)' % d, d.startswith('a box not ruled out'))
handlers(0x275AB4)
check('describe: nothing found: no error', fail_box.describe(g.read, None, None, None, None).startswith('no box'))
m[PAUSE2] = 0

# ---- the game's code: its boxes answer a key's press only (D5), checked in the code images when given
for name, poster, handler in (('en', 0x2E382E, 0x245788), ('fr', 0x2E396E, 0x2457D4)):
    f = os.path.join(cimg, '%s_img.bin' % name) if cimg else ''
    if f and os.path.exists(f):
        img = open(f, 'rb').read()
        at = lambda a, n: img[a - 0x1AB000:a - 0x1AB000 + n]
        # mov eax, [esp + 0x20] / xor eax, esi (0x100) / mov edx, eax / test ah, 1 / je / mov eax, 0x200 / jmp / mov eax, esi
        check('%s: key events 0x100 a press, 0x200 a release' % name.upper(),
              at(poster, 22) == bytes.fromhex('8b44242031f089c2f6c4017407b800020000eb0289f0'))
        h = at(handler, 0x60)
        check('%s: the dialog\'s handler answers events 0x100 only (no 0x200)' % name.upper(),
              (bytes.fromhex('3d00010000') in h or bytes.fromhex('81fa00010000') in h) and bytes.fromhex('00020000') not in h)

# ---- the bridge itself: its own post_key, entree_retenue, boite_attend and menu_step run on stand-ins (no game, no
# window): their code taken from live_bridge.py as it is (ast), the module's other names given here
import ast
import threading
import types
BRIDGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py')
tree = ast.parse(open(BRIDGE, encoding='utf-8').read())


def bridge(names, env):
    mod = ast.Module(body=[n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in names], type_ignores=[])
    exec(compile(mod, BRIDGE, 'exec'), env)
    return env


posted = []


class U32:
    def MapVirtualKeyW(self, sc, k): return sc
    def PostMessageW(self, win, msg, vk, lp): posted.append((msg, vk))


import ctypes
import re
import time
frame = [320, 400]
gm2 = bytearray(0x1000000)
gm2[:] = m
FRAME_AT = 0x3F0000


class G2:
    def read(self, a, n):
        if a == FRAME_AT: return struct.pack('<hh', *frame)
        return bytes(gm2[a:a + n])


env = dict(struct=struct, time=time, sys=sys, ctypes=ctypes, fail_box=fail_box, PLAY=True, BOX_DIALOG=DLG, g=G2(),
           m_frame=FRAME_AT, maj={}, maj_tenir=lambda sc, d: None, mods_jeu=set(), HOT_ALT={0x3E, 0x3F, 0x58, 0x1C, 0xE01C},
           HOT_CTRL=set(), hot_dit=[0.0], tenues={}, alt=False, u32w=U32(), win=1, tnp_touches=lambda: False,
           entree_dit=[0.0], entree_garde=fail_box.EnterGuard(), print=lambda *a, **k: None)
bridge({'post_key', 'entree_retenue', 'boite_attend'}, env)
pkey = env['post_key']


def box_waits(on):
    hs_ = (0x245788, 0x275AB4) if on else (0x275AB4,)
    nodes = [0xA00000 + 0x40 * i for i in range(len(hs_))]
    gm2[HEAD:HEAD + 4] = struct.pack('<I', nodes[0])
    for i, (nd, h) in enumerate(zip(nodes, hs_)):
        gm2[nd:nd + 4] = struct.pack('<I', nodes[i + 1] if i + 1 < len(nodes) else HEAD + 8)
        gm2[nd + 0xD:nd + 0x11] = struct.pack('<I', h)
    gm2[DLG[1]] = 0


box_waits(True)
posted.clear()
pkey(ENTER, True); pkey(ENTER, True, True); pkey(ENTER, False)
check('bridge post_key: Enter down, a repeat, up while a box waits: nothing posted', posted == [])
pkey(N_, True); pkey(N_, False)
check('bridge post_key: N goes (down and up)', [mm for mm, _ in posted] == [0x100, 0x101])
posted.clear()
pkey(ENTER, True)
box_waits(False)                                    # (answered meanwhile)
pkey(ENTER, True, True); pkey(ENTER, False)
check('bridge post_key: the box closed mid-press: the repeat and the release not posted', posted == [])
pkey(ENTER, True); pkey(ENTER, False)
check('bridge post_key: no box: Enter posted, down and up', [mm for mm, _ in posted] == [0x100, 0x101])
posted.clear()
pkey(ENTER, True)
box_waits(True)
pkey(ENTER, False)
check('bridge post_key: Enter down before the box, its release goes (not left down in the game)',
      [mm for mm, _ in posted] == [0x100, 0x101])
posted.clear()
frame[:] = [640, 480]
pkey(ENTER, True); pkey(ENTER, False)
check('bridge post_key: the menus\' boxes (640 x 480): Enter posted', [mm for mm, _ in posted] == [0x100, 0x101])
frame[:] = [320, 400]
looks = []
real_bw = env['boite_attend']
env['boite_attend'] = lambda: looks.append(1) or real_bw()
posted.clear()
for k in (0x11, 0x1F, 0x1E, 0x20, 0x39):
    pkey(k, True); pkey(k, True, True); pkey(k, False)
check('bridge post_key: other keys (down, repeat, up) never look at the box (B3)', not looks and len(posted) == 15)
pkey(ENTER, True)
check('bridge post_key: Enter looks at it', len(looks) == 1)
pkey(ENTER, False)
env['boite_attend'] = real_bw


class Boom:
    def read(self, a, n): raise SystemExit(3)


# the list not read to its end (fail_box.dialog_waiting None): Enter held while the game is paused in the mission's
# video mode (a box could be up: Enter is its Yes), passed on while the mission runs (the dropship's key)
env['A_PAUSE'] = PAUSE
gm2[0xA00000:0xA00004] = struct.pack('<I', 0xA00000)
gm2[0xA0000D:0xA00011] = struct.pack('<I', 0x275AB4)
gm2[HEAD:HEAD + 4] = struct.pack('<I', 0xA00000)
gm2[DLG[1]] = 0
gm2[PAUSE], gm2[0x449] = 1, 0x8A
check('bridge boite_attend: the list not read, the game paused: a box may wait (True)', env['boite_attend']() is True)
gm2[PAUSE] = 0
check('bridge boite_attend: the list not read, the mission running: False (Enter is the dropship)',
      env['boite_attend']() is False)
box_waits(False)
env['g'] = Boom()
try:
    env['boite_attend']()
    check('bridge boite_attend: a SystemExit goes through (not swallowed)', False)
except SystemExit:
    check('bridge boite_attend: a SystemExit goes through (not swallowed)', True)
env['g'] = G2()

# menu_step (D2): the box said open, then the 3D back: "closed" said there and the flag cleared (devant() at 0.5 s)
said_b = []
ms_env = dict(struct=struct, time=time, sys=sys, os=os, re=re, fail_box=fail_box, PLAY=True, g=G2(), m_frame=FRAME_AT,
              d32=lambda a: copies[0], COPIES=0, photo_tient=lambda now: False, curseur={'menu': 0, 'mission': 0, 'own': 0},
              cur_lock=threading.Lock(), cursor_restore=lambda: None, SKIP_INTRO=False, fichier_mission=lambda: '',
              A_PAUSE=PAUSE, PAL=PAL, FAIL_BOX=adr, BOX_DIALOG=DLG, CARTE_VUE=None, en_mission_jeu=lambda: True,
              print=lambda *a, **k: said_b.append(' '.join(str(x) for x in a)), pal_ref=None, zlib=__import__('zlib'), cursor_hide=lambda ech, tx, now: None,
              gw=None, devant_hw=0x100)


class Tx:
    def sendto(self, pk, to): pass


copies = [0]
ms_env['STALL_S'] = next(ast.literal_eval(n.value) for n in tree.body if isinstance(n, ast.Assign) and getattr(n.targets[0], 'id', '') == 'STALL_S')
bridge({'menu_step', 'game_stalls'}, ms_env)
ms = ms_env['menu_step']
gm2[fail_box.SB:fail_box.SB + 4] = struct.pack('<i', sb)
gm2[PAUSE], gm2[0x449] = 1, 0x8A
box_waits(True)
gm2[SHOWN], gm2[ANSW] = 1, 0
ms_env['time'] = types.SimpleNamespace(time=lambda: clock[0], sleep=lambda s: None)
clock = [100.0]
st_ = (0, 0.0, 0, 0, 0, None, 0.0, 0.0, 320, 400)
grab = lambda: None
for k in range(8):                                  # the game paused (its copies counter still): the box's screen
    clock[0] += 0.1
    st_ = ms(grab, Tx(), *st_)
check('menu_step: the box said open (%s)' % (said_b[-1:] or ['nothing']),
      ms.box_dit and any(x.startswith('game box: open') and "failed mission's box" in x for x in said_b))
gm2[PAUSE] = 0
box_waits(False)
for k in range(3):                                  # the 3D runs again (its counter moves)
    clock[0] += 0.05
    copies[0] += 1
    st_ = ms(grab, Tx(), *st_)
check('menu_step: the 3D back: mode 0', st_[2] == 0)
check('menu_step: the 3D back: "closed" said and the flag cleared (D2)', not ms.box_dit and
      any(x.startswith('game box: closed') for x in said_b))


# menu_step and the game that stops for a moment (22/12/2026): no screen of the game's, Uplink's view stays (it went to
# black after 0.5 s); one of its pages (another video mode), a box (its pause flag), a mission over: after 0.5 s as before
def stop_for(secs):
    """the 3D's counter still for so many seconds, then moving again: when the mode became 1 (None: never)"""
    global st_
    t0, at = clock[0], None
    while clock[0] - t0 < secs:
        clock[0] += 0.05
        st_ = ms(grab, Tx(), *st_)
        if at is None and st_[2] == 1: at = round(clock[0] - t0, 2)
    for k in range(3):
        clock[0] += 0.05
        copies[0] += 1
        st_ = ms(grab, Tx(), *st_)
    return at


gm2[PAUSE], gm2[0x449] = 0, 0x8A
for secs in (0.4, 0.7, 1.5, 2.8):
    check('menu_step: the game stopped for %.1f s: its 3D still' % secs, stop_for(secs) is None and st_[2] == 0)
check('menu_step: stopped for good: its screen after 3 s', abs((stop_for(4.0) or 0) - 3.0) < 0.11 and st_[2] == 0)
gm2[0x449] = 0x69
check('menu_step: one of its pages: after half a second', abs((stop_for(1.5) or 0) - 0.5) < 0.11 and st_[2] == 0)
gm2[PAUSE], gm2[0x449] = 1, 0x8A
check('menu_step: a box or its pause: after half a second', abs((stop_for(1.5) or 0) - 0.5) < 0.11 and st_[2] == 0)
gm2[PAUSE] = 0
ms_env['en_mission_jeu'] = lambda: False
check('menu_step: the mission over: after half a second', abs((stop_for(1.5) or 0) - 0.5) < 0.11 and st_[2] == 0)
ms_env['en_mission_jeu'] = lambda: True
frame = (640, 480)
check('menu_step: a menu\'s mouse frame: at once', (stop_for(0.3) or 9) < 0.11)
frame = (320, 400)
stop_for(0.1)
check('menu_step: the 3D back: mode 0', st_[2] == 0)


# menu_step and the game's window out of sight (game_window.py): "the 3D runs" said only while it does, taken back 0.3 s
# after its last picture (before anything is photographed), at once for a menu's mouse frame and in the photo mode; the
# photos asked of it
class Gw:
    def __init__(self): self.said, self.shots, self.order = [], 0, []
    def turn(self, live, up): self.said.append((round(clock[0], 2), live, up)); self.order.append(live)
    def photo(self, grab_): self.shots += 1; self.order.append('photo'); return grab_()


ms_env['gw'] = gw_ = Gw()
for k in range(6):
    clock[0] += 0.05; copies[0] += 1; st_ = ms(grab, Tx(), *st_)
check('menu_step, the game\'s window: out of sight while the 3D runs', all(l and up == 0x100 for _, l, up in gw_.said) and not gw_.shots)
gm2[0x449] = 0x69; t0_ = clock[0]; gw_.said.clear(); gw_.order.clear()
stop_for(1.0)
back_ = next((t - t0_ for t, l, _ in gw_.said if not l), None)
check('menu_step, the game\'s window: back %.2f s after the 3D has stopped, before the first photo' % (back_ or 9),
      back_ is not None and back_ < 0.42 and gw_.shots and gw_.order.index(False) < gw_.order.index('photo'))
gm2[0x449] = 0x8A; gw_.said.clear()
frame = (640, 480); clock[0] += 0.05; copies[0] += 1; st_ = ms(grab, Tx(), *st_)
check('menu_step, the game\'s window: back at once for a menu', gw_.said and not gw_.said[0][1])
frame = (320, 400); stop_for(0.1); gw_.said.clear()
ms_env['photo_tient'] = lambda now: True
clock[0] += 0.05; copies[0] += 1; st_ = ms(grab, Tx(), *st_)
check('menu_step, the game\'s window: back for the photo mode', gw_.said and not gw_.said[0][1])
ms_env['photo_tient'] = lambda now: False
ms_env['gw'] = None
stop_for(0.1)
check('menu_step: the 3D back: mode 0', st_[2] == 0)


# menu_step and the pause alone (P, 13/12/2026): no game screen sent, the 'MOD' says the pause (its byte 13); a box
# coming over the pause: its screen sent, the byte 0
class TxLog:
    def __init__(self): self.pk = []
    def sendto(self, pk, to): self.pk.append(pk)


said_b.clear()
gm2[PAUSE], gm2[0x449] = 1, 0x8A
gm2[SHOWN], gm2[ANSW] = 0, 1
box_waits(False)
gm2[ANSW] = 1                                       # (the dialog's answered flag: the last box answered)
txl = TxLog()
for k in range(8):                                  # the game paused by P (its copies counter still)
    clock[0] += 0.1
    st_ = ms(grab, txl, *st_)
mods = [p_ for p_ in txl.pk if p_[:3] == b'MOD']
check('menu_step, P: no game screen sent', not any(p_[:3] == b'SCR' for p_ in txl.pk))
check('menu_step, P: the MOD says the pause (byte 13)', mods and len(mods[-1]) == 14 and mods[-1][13] == 1 and mods[-1][7] == 1)
check('menu_step, P: said in the log (%s)' % [x for x in said_b if x.startswith('game pause')][:1],
      any(x.startswith('game pause: Uplink\'s view kept') for x in said_b) and not ms.box_dit)
box_waits(True)                                     # Alt+X over the pause: a box waits
txl = TxLog()
for k in range(8):
    clock[0] += 0.1
    st_ = ms(grab, txl, *st_)
mods = [p_ for p_ in txl.pk if p_[:3] == b'MOD']
check('menu_step, a box over the pause: its screen sent', any(p_[:3] == b'SCR' for p_ in txl.pk) and ms.box_dit)
check('menu_step, a box over the pause: the MOD\'s pause byte 0', mods and mods[-1][13] == 0)
check('menu_step, a box over the pause: "game pause: over" said', any(x == 'game pause: over' for x in said_b))
gm2[PAUSE] = 0
box_waits(False)
for k in range(3):
    clock[0] += 0.05
    copies[0] += 1
    st_ = ms(grab, Tx(), *st_)
check('menu_step: the 3D back after both: mode 0', st_[2] == 0)

closed = False
for path in sys.argv[1:]:
    if path == '--closed':
        closed = True
        continue
    mem = gzip.open(path).read()
    gm = Mem(mem)
    dl = fail_box.find_dialog(mem[0x200000:0x340000])
    fr_ = dl is not None and dl[1] == 0x3597BA
    if closed:
        check('%s (running): dialog found' % os.path.basename(path), dl is not None)
        check('%s (running): no box waits' % os.path.basename(path), not fail_box.dialog_waiting(gm.read, dl))
        check('%s (running): nothing sent by the rule' % os.path.basename(path), fail_box.mission_screen(
            gm.read, 0x35F49C if fr_ else 0x35F3F4, (320, 400), 0x44AF40 if fr_ else 0x44AE90) is None)
        continue
    check('%s: dialog found, waiting' % os.path.basename(path), dl is not None and fail_box.dialog_waiting(gm.read, dl))
    rim = fail_box.mission_screen(gm.read, 0x35F49C if fr_ else 0x35F3F4, (320, 400), 0x44AF40 if fr_ else 0x44AE90)
    check('%s: the general rule sends the screen' % os.path.basename(path), rim is not None)
    a = fail_box.find(mem[0x200000:0x340000])
    check('%s: flags found %s' % (os.path.basename(path), a and tuple(hex(x) for x in a)), a is not None)
    if not a: continue
    pal = 0x44AF40 if a[0] == 0x35B6F0 else 0x44AE90
    im = fail_box.screen(gm.read, a, (320, 400), pal)
    check('%s: box open, screen sent' % os.path.basename(path), im is not None)
    if im is not None:
        # the box (EN, as drawn at 0x246094): its frame across rows ~155-245, its Yes / No buttons ~210-240; the
        # screen's middle there is not the 3D's but the box's few flat colours
        mid = im[160:240, 100:220].reshape(-1, 3)
        cols = {tuple(c) for c in mid}
        check('%s: the box\'s flat colours in the middle (%d colours)' % (os.path.basename(path), len(cols)), len(cols) < 40)
        if os.environ.get('FAIL_BOX_PNG'):
            from PIL import Image
            Image.fromarray(im).save(os.environ['FAIL_BOX_PNG'])

print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

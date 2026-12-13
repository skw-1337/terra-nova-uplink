# Checks of fail_box.py against a stand-in for the game's memory: the box's two flags found in the English and the
# French code, the game's screen sent only while the box is open in a mission, TN_FAIL_BOX=0 as before; the general
# rule (the game's pause flag in the mission's video mode: its boxes, its pause; not the help page, not the options
# page, not the photo mode), the Yes / No dialog's handler found and seen waiting, Enter held back only then, and the
# switches TN_GAME_BOX, TN_BOX_ENTER.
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
import fail_box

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
check('a looping list: not waiting, no hang', not fail_box.dialog_waiting(g.read, DLG))
check('no dialog found: never waiting', not fail_box.dialog_waiting(g.read, None))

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

# ---- the bridge: Enter filtered in post_key before the key is posted; the rule in menu_step (read in its source)
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
pk = src[src.index('def post_key('):src.index('def ordre_mods(')]
check('bridge: post_key asks entree_retenue before posting', 'entree_retenue(sc)' in pk and
      pk.index('entree_retenue(sc)') < pk.index('PostMessageW'))
ms = src[src.index('def menu_step('):]
check('bridge: menu_step uses the general rule, not in the photo mode', 'fail_box.mission_screen(' in ms and
      'not photo_tient(now)' in ms[ms.index('fail_box.mission_screen('):ms.index('fail_box.mission_screen(') + 200])
check('bridge: no pause flag in the exe: the fail box\'s own rule still', 'if fail_box.GAME and A_PAUSE:' in ms and
      'fail_box.screen(g.read, FAIL_BOX' in ms[ms.index('if fail_box.GAME and A_PAUSE:'):][:900])
check('bridge: its 0.15 s counted again after the 3D ran between', "menu_step.box_vu = now" in ms)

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

# Checks of fail_box.py against a stand-in for the game's memory: the box's two flags found in the English and the
# French code, the game's screen sent only while the box is open in a mission, TN_FAIL_BOX=0 as before.
#   python live/test_fail_box.py [memory snapshot .bin.gz taken with the box open ...]   (exit 0 = all passed)
# A snapshot (the game's first 0x1D00000 bytes, gzip) is also checked: box found, open, and its picture in the screen.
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

for path in sys.argv[1:]:
    mem = gzip.open(path).read()
    gm = Mem(mem)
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

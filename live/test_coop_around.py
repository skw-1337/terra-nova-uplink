# Offline check (no game, no port): the host in his 360 view (B) never gives the guest's cockpit a picture of that
# layout. With a suit of his: no cockpit picture, no clock tile, nothing learnt as a live readout, no screen kept for
# the votes (13/12/2026: a white bar over "Playtester" and the host's French buttons on an English guest's cockpit
# until the next picture). Watching the host: his 360 cockpit as it is. Going back to a suit of his while the host is
# in his 360 view: the last cockpit taken outside it.
# python live/test_coop_around.py
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_around')
import numpy as np
import coop_guest as cg
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Mem:
    modes = [1, 9, 2]                                      # the three panels' modes (13-15: the 360 view's cameras)

    def read(self, addr, n):
        for k in range(3):
            if addr == cg.PANELS + cg.PANEL_N * k + cg.PANEL_MODE:
                return bytes([self.modes[k]])[:n]
        return bytes(n)                                    # (no regions: REG_HOME; BIG_MAP 0)


class Sock:
    def __init__(self):
        self.sent = []

    def sendto(self, pk, to):
        self.sent.append(pk)


WIN = (40, 40, 240, 200)
rng = np.random.default_rng(3)
base = np.kron(rng.integers(0, 256, (50, 40), dtype=np.uint8), np.ones((8, 8), np.uint8))
base[base == 0x84] = 0x85                                  # (no message line at the bottom)
around = base.copy()
around[272:276, 0:110] = 0x1D                              # the 360 layout: a white bar over the COMM panel
alpha = np.full((400, 320), 255, np.uint8)
cg.GCK_THREAD = False
cg.host_entity = lambda g, p: 1


def guest():
    g = cg.Guest.__new__(cg.Guest)
    g.state, g.gck_spec, g.ck_src, g.taken_t, g.remote = cg.OK, False, None, 0.0, False
    g.pal_ok = bytes([63] * 768)
    g.frames, g.ck_clean, g.ck_live, g.ck_samples, g.gpn_last = {}, {}, {}, [], {}
    g.ck_sample_t, g.tpl_t = 0.0, 0.0
    g.clk_t, g.clk_last, g.clk_box = 0.0, None, None
    g.ind, g.ind_at, g.pid_addr = False, None, 0
    g.g, g.s = Mem(), Sock()
    g.health = lambda me: (100, 100)
    g.armour = lambda me: 50
    g.armour_max = lambda me: 50
    return g


def screen(g, s):
    g.hud_src = lambda: (s, alpha.copy(), WIN, bytes(768))


def picture(pk):
    return np.frombuffer(cg.zlib.decompress(pk[11 + 768:])[:400 * 320 * 2], np.uint8).reshape(400, 320, 2)[:, :, 0]


gu = guest()
screen(gu, base)
gu.cockpit()
check(len(gu.s.sent) == 1, 'his cockpit: a picture sent')
gu.g.modes = [13, 14, 15]
screen(gu, around)
n = len(gu.s.sent)
gu.cockpit()
check(len(gu.s.sent) == n, 'the host in his 360 view, a suit of his: no cockpit picture of that layout')
check(gu.ck_src is not None and (gu.ck_src[0][0] == base).all(), '... the cockpit kept is the one outside it')
gu.ck_whole = {}
gu.g.modes = [1, 9, 2]
gu.around_t = -1e9                                         # (out of it for long)
screen(gu, base)
gu.ck_learn()
gu.g.modes = [13, 14, 15]
screen(gu, around)
gu.ck_learn()
check(not gu.ck_live, 'his 360 view: its bar not learnt as a live readout')
gu.ck_live = {next(iter(gu.ck_clean)): np.zeros((400, 320), bool)}
gu.ck_live[next(iter(gu.ck_live))][253:262, 65:85] = True
n = len(gu.s.sent)
gu.clock_tile(100.0)
check(len(gu.s.sent) == n, 'his 360 view: no clock tile')
gu.ck_samples = [base.copy()]
gu.ck_sample(100.0)
health = gu.health
gu.health = lambda me: (40, 100)
gu.ck_sample(101.0)
check(not gu.ck_samples, 'his 360 view, hurt: no screen of it kept for the votes')
gu.health = health

# watching the host: his own cockpit, 360 view included
gu.state = cg.OK + 1
n = len(gu.s.sent)
gu.cockpit()
check(len(gu.s.sent) == n + 1 and (picture(gu.s.sent[-1])[272:276, 0:110] == 0x1D).all(),
      'watching the host: his 360 cockpit as it is')
# a suit of his again, the host still in his 360 view: the last cockpit outside it
gu.state = cg.OK
n = len(gu.s.sent)
gu.cockpit()
check(len(gu.s.sent) == n + 1 and not (picture(gu.s.sent[-1])[272:276, 0:110] == 0x1D).all(),
      'a suit of his again during the host\'s 360 view: the cockpit taken outside it')
# out of it: his panels back, but the bridge's last picture still the 360 screen (read in its own thread, the game's
# next frame after): not taken, nor a clock tile, for AROUND_SETTLE s
gu.g.modes = [1, 9, 2]
n, kept = len(gu.s.sent), gu.ck_src
gu.tpl_t = 0.0
gu.cockpit()
check(len(gu.s.sent) == n and gu.ck_src is kept, 'just out of his 360 view, its screen still there: not taken')
gu.clk_t = 0.0
gu.clock_tile(200.0)
check(len(gu.s.sent) == n, 'just out of his 360 view: no clock tile of its screen')
gu.around_t = cg.time.time() - cg.AROUND_SETTLE - 0.01
screen(gu, base)
gu.cockpit()
check(len(gu.s.sent) == n + 1, 'out of his 360 view: pictures again')

# every panel read (laptop review: only 0-2 read; the cockpit has three, N_PANELS, as the game's own loops say)
check(cg.N_PANELS == 3, 'the cockpit\'s panels: three (N_PANELS)')
for k in range(cg.N_PANELS):
    gx = guest()
    gx.g.modes = [1, 9, 2]
    gx.g.modes[k] = 14
    check(gx.host_around(), 'the 360 view on panel %d alone: seen' % (k + 1))
cimg = os.environ.get('TN_CODE_IMAGES')
f = os.path.join(cimg, 'en_img.bin') if cimg else ''
if f and os.path.exists(f):
    img = open(f, 'rb').read()
    at = lambda a, n: img[a - 0x1AB000:a - 0x1AB000 + n]
    # add eax, 0x20 / inc edx / cmp eax, 0x60 (a loop over the panels) ... add eax, 0x20 / cmp eax, 0x60
    check(at(0x26C430, 7) == bytes.fromhex('83c0204283f860') and at(0x26C45C, 6) == bytes.fromhex('83c02083f860'),
          'EN code image: the game\'s panel loops end at 0x60 (3 panels of 0x20)')

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)

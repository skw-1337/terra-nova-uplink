# A text of the game's that goes leaves nothing behind in the cockpit's picture (live_bridge.py send_hud), without the
# game. The game draws one pixel of black all round its letters (the objectives, the radio's lines) and its cloudless
# night sky is that same black: when something else had passed behind the words, that edge was taken for the cockpit's
# frame, and once they were gone it stayed over Uplink's sky, black pieces of letters, until the view moved (24/12/2026).
# The whole routine is run on a made game (its memory, its 3D, its letters are the test's); what it sends is looked at.
#   python live/test_hud_text_gone.py [another live_bridge.py]
import ast, os, struct, sys, time, types, zlib
import numpy as np

SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py')
X, Y, W, H = 1, 41, 318, 196                      # (the cockpit's 3D window on the game's 320 x 400 screen)
WIDE, SIDE = 848, 106                             # (its 3D picture: two columns for one, wider on both sides)
NIGHT, DAY, WHITE, FRAME = 0, 0xB0, 0x1F, 0x19
FONT = {'L': '10000 10000 10000 10000 10000 10000 11111', 'O': '01110 10001 10001 10001 10001 10001 01110',
        'C': '01110 10001 10000 10000 10000 10001 01110', 'K': '10001 10010 10100 11000 10100 10010 10001'}
bad = []


def check(name, ok, detail=''):
    if not ok:
        bad.append(name)
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  %s' % (detail,)))


def words(text, x, y):
    """(its letters, the black line round them), in the 3D window"""
    ink = np.zeros((H, W), bool)
    for i, c in enumerate(text):
        for r, row in enumerate(FONT.get(c, '').split()):
            for k, v in enumerate(row):
                ink[y + r, x + 7 * i + k] = v == '1'
    edge = np.zeros((H, W), bool)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            edge |= np.roll(ink, (dy, dx), (0, 1))
    return ink, edge & ~ink


class Game:
    """the made game: its sky, the hills under it (nod: rows the view is lowered by), the helmet's frame, a gauge on a
    black ground drawn over the view; and the bridge's own routine that reads its screen"""
    SCREEN, HD = 0x100000, 0x200000

    def __init__(self, sky=NIGHT):
        r = np.random.default_rng(24)
        self.sky = sky
        self.ground = r.integers(0x60, 0xA8, (H + 400, WIDE)).astype(np.uint8)
        self.line = (128 + 6 * np.sin(np.arange(WIDE) / 60.0)).astype(int)
        self.frame = np.zeros((H, W), bool)
        self.frame[:, :5] = self.frame[:, -5:] = self.frame[-8:] = True
        self.box = np.zeros((H, W), bool)
        self.box[150:176, 146:172] = True
        self.logo = np.zeros((H, W), bool)
        self.logo[158:168, 152:166] = True
        self.screen, self.hd, self.shown, self.pictures = np.zeros((400, 640), np.uint8), None, None, 0
        at = dict(SB=1, HB=2, FX=3, FY=4, FWV=5, FHV=6, FWWV=7, FSI=8, COPIES=9, PAL=10, SQUAD_COL=20)
        value = {1: self.SCREEN, 2: self.HD, 3: X, 4: Y, 5: W, 6: H, 7: WIDE, 8: SIDE}
        read = lambda a, n: (self.screen.tobytes() if a == self.SCREEN else self.hd.tobytes() if a == self.HD else bytes(n))[:n]
        self.ns = dict(at, struct=struct, zlib=zlib, os=os, time=time, NENT=1024, PLAY=False, guest=None, A_SAVH=None, A_SAVP=None,
                       HUD_MARKS=False, HUD_DRAWN=False, HUD_SPEC=False, HUD_SLIP=False, carte_hud=False, echange_hud=False,
                       g=types.SimpleNamespace(read=read), s=types.SimpleNamespace(sendto=self.sent), pal_ref=None, pal_fade=lambda p: 1.0,
                       d32=lambda a: self.pictures if a == 9 else value.get(a, 0), gm_viewer={'t': 0.0, 'v': 0}, curseur={'mission': False, 'kind': 0},
                       curseur_place=lambda scr: None, curseur_hud=lambda *a: None, coop_cursor_clean=None, hud_lock=lambda: b'', hud_targets=lambda: [],
                       hud_places=lambda rect: (0,) * 8, hud_gauges=[], hud_n=0, hud_copies=-1, hud_rate=None, hud_rect=None, hud_mobile=None,
                       hud_carte_n=0, hud_cadres=None, hud_last=None, hud_fixe={}, hud_slip={}, hud_jump={'rect': None, 'last': [], 'held': None})
        tree = ast.parse(open(SRC, encoding='utf-8').read())
        nodes = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in ('hud_torn', 'send_hud')]
        exec(compile(ast.Module(body=nodes, type_ignores=[]), 'live_bridge.py', 'exec'), self.ns)

    def sent(self, packet, to):
        if packet[:3] == b'HUZ':
            self.shown = np.frombuffer(zlib.decompress(packet[7:]), np.uint8).reshape(400, 320, 2)[Y:Y + H, X:X + W, 1] != 0

    def picture(self, text=None, nod=0, gauge=False, logo=True):
        """one picture of the game's, read by the bridge: what of the 3D window it shows (True) over Uplink's view"""
        rows = np.arange(H)[:, None] + nod
        self.hd = np.where(rows >= self.line[None, :], self.ground[np.clip(rows, 0, H + 399), np.arange(WIDE)[None, :]], np.uint8(self.sky)).astype(np.uint8)
        win = self.hd[:, SIDE:SIDE + 2 * W:2].copy()
        if gauge:
            win[self.box] = 0
            if logo:
                win[self.logo] = WHITE
        if text is not None:
            win[text[1]] = 0
            win[text[0]] = WHITE
        win[self.frame] = FRAME
        self.screen[Y:Y + H, X:X + W] = win
        self.pictures += 1
        self.ns['send_hud']()
        return self.shown

    def nodding(self, text, up=45, **k):
        """the words come, a hill passes behind them (the view lowered, then back), then nothing moves any more; how
        many of their letters' pixels were missing, at most, once they had been there for five pictures"""
        missing = 0
        for i in range(up):
            o = self.picture(text, nod=100 if 6 <= i < 10 else 0, **k)
            if i >= 5:
                missing = max(missing, int((text[0] & ~o).sum()))
        return o, missing


A, B = words('LOCK COOL', 60, 40), words('KLOCK LOCK', 57, 42)
for name, sky in (('night', NIGHT), ('day', DAY)):
    G = Game(sky)
    for _ in range(40): rest = G.picture()
    check(name + ', no words: the frame, nothing else', (rest == G.frame).all(), int((rest != G.frame).sum()))
    o, missing = G.nodding(A)
    check(name + ', the words are up, a hill has passed behind: whole', not missing, missing)
    check(name + ', their black edge too', (o & A[1]).sum() > 0.95 * A[1].sum(), (int((o & A[1]).sum()), int(A[1].sum())))
    o = G.picture()
    check(name + ', the words go: nothing of them in the next picture', (o == G.frame).all(), '%d pixels left' % (o & ~G.frame).sum())
    for _ in range(90): o = G.picture()
    check(name + ', nor 90 pictures later', (o == G.frame).all(), '%d pixels left' % (o & ~G.frame).sum())
    o, missing = G.nodding(A)
    for i in range(6): o = G.picture(B)
    left = o & ~G.frame & ~B[0] & ~B[1]
    check(name + ', another text in their place: whole, nothing left of the first', (o & B[0]).sum() == B[0].sum() and not left.any(), (int((B[0] & ~o).sum()), int(left.sum())))
    o, missing = G.nodding(B)
    for i in range(12): o = G.picture(nod=i)
    check(name + ', the words go while the view moves: nothing left', (o == G.frame).all(), '%d pixels left' % (o & ~G.frame).sum())

# a gauge drawn over the view on its own black ground (the full view's weapon, whose picture goes and comes at each shot),
# the view raised to the night sky: the black ground beside what has just gone is its own, not a text's
G = Game()
G.ns['hud_gauges'] = [(X + 146, Y + 150, X + 172, Y + 176)]
for i in range(50): o = G.picture(gauge=True)
holes = 0
for i in range(60):
    o = G.picture(gauge=True, nod=-120, logo=i % 8 < 5)
    holes = max(holes, int((G.box & ~G.logo & ~o).sum()))
check('a gauge that flashes over the night sky keeps its black ground', not holes, holes)
print('all ok' if not bad else '%d FAILED' % len(bad))
raise SystemExit(1 if bad else 0)

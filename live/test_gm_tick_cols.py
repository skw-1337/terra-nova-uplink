# Test of live_bridge.py's _gm_tick_cols and _gm_lock_p, without the game: the colours of the game's four ticks round
# its lock (the way hud_status_ticks draws them, 320 x 400) and its armour bar, with the cockpit's aiming cross over
# them (a building locked under the cross came out green and with a full bar in Uplink, red and nearly empty in the
# game, 20/12/2026), per side for a suit, at the picture's edge.   python live/test_gm_tick_cols.py
import ast, os

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
nodes = [n for n in ast.parse(src).body if isinstance(n, ast.FunctionDef) and n.name in ('_gm_tick_cols', '_gm_lock_p', '_gm_doubled')]
ns = {}
exec(compile(ast.Module(body=nodes, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
cols_of, lock_p, doubled = ns['_gm_tick_cols'], ns['_gm_lock_p'], ns['_gm_doubled']
ok_all = True
G, Y, R, CROSS = 0x84, 0x4E, 0x44, 0x84


def check(name, ok, detail=''):
    global ok_all
    ok_all &= bool(ok)
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  %r' % (detail,)))


def picture(cx, cy, cols, cross=None, w=320, h=400):
    pic = {}
    top, bot = cy - 8, cy + 7                       # (hud_status_ticks, HIRES)
    for x in range(cx - 3, cx + 4):
        pic[(x, top - 2)] = cols[0]
        pic[(x, bot + 2)] = cols[2]
    for y in range(top + 1, bot):
        pic[(cx - 6, y)] = cols[1]
        pic[(cx + 6, y)] = cols[3]
    if cross:                                       # (the aiming cross, 2 pixels thick, over the ticks)
        ax, ay = cross
        for d in range(-20, 21):
            for t in (0, 1):
                pic[(ax + t, ay + d)] = CROSS
                pic[(ax + d, ay + t)] = CROSS

    def at(x, y):
        return pic.get((x, y), 0x10) if 0 <= x < w and 0 <= y < h else -1
    return at


check('found in live_bridge.py and used for the lock', len(nodes) == 3 and 'cols = _gm_tick_cols(at, px, py)' in src
      and 'aim=_gm_doubled(at, px, py)' in src)
check('building, red, no cross', cols_of(picture(160, 150, (R,) * 4), 160, 150) == (R,) * 4)
check('building, red, under the aiming cross', cols_of(picture(160, 150, (R,) * 4, (160, 150)), 160, 150) == (R,) * 4,
      cols_of(picture(160, 150, (R,) * 4, (160, 150)), 160, 150))
check('building, red, cross one pixel off', cols_of(picture(160, 150, (R,) * 4, (159, 151)), 160, 150) == (R,) * 4)
check('suit, a colour a side, under the cross', cols_of(picture(160, 150, (G, Y, R, G), (160, 150)), 160, 150) == (G, Y, R, G))
check('green stays green under the cross', cols_of(picture(160, 150, (G,) * 4, (160, 150)), 160, 150) == (G,) * 4)
check('at the left edge: the sides it sees, green for the one off it',
      cols_of(picture(3, 150, (R,) * 4), 3, 150) == (R, G, R, R), cols_of(picture(3, 150, (R,) * 4), 3, 150))
check('nothing there: green', cols_of(lambda x, y: 0x10, 100, 100) == (G,) * 4)


def bar_pic(cx, cy, green, cross=(), junk=0x10):
    """the game's bar under P (row P.y + 12: white, green, red, white over 15 pixels), pixels in cross: the aiming
    cross's colours"""
    import numpy as np
    win = np.full((400, 320), junk, np.uint8)
    y = cy + 12
    win[y, cx - 7] = win[y, cx + 7] = 0x1D
    for i in range(13):
        win[y, cx - 6 + i] = 0x84 if i < green else 0x44
    for x in cross:
        win[y, x] = 0x18
    return win


R0 = (0, 0, 320, 400)
BOX = (150, 140, 170, 150)
check('bar alone: P and its green length', lock_p(bar_pic(160, 145, 4), R0, BOX) == (160, 145, 4))
check('bar full green', lock_p(bar_pic(160, 145, 13), R0, BOX) == (160, 145, 12))
check('bar under the aiming cross, on its red: found, its length',
      lock_p(bar_pic(160, 145, 4, (159, 160, 161)), R0, BOX) == (160, 145, 4), lock_p(bar_pic(160, 145, 4, (159, 160, 161)), R0, BOX))
check('cross over the green-red edge: found, length in the hidden middle',
      lock_p(bar_pic(160, 145, 4, (157, 158, 159)), R0, BOX) == (160, 145, 4), lock_p(bar_pic(160, 145, 4, (157, 158, 159)), R0, BOX))
check('cross on the green only: found', lock_p(bar_pic(160, 145, 9, (159, 160)), R0, BOX) is not None)
check('5 pixels hidden: not taken for a bar', lock_p(bar_pic(160, 145, 4, range(158, 163)), R0, BOX) is None)
import numpy as np
w = bar_pic(160, 145, 4); w[157, 160] = 0x84
check('green after red: not a bar', lock_p(w, R0, BOX) is None)
check('no green at all: not a bar (as before)', lock_p(bar_pic(160, 145, 0), R0, BOX) is None)
check('P outside the box: none', lock_p(bar_pic(200, 145, 4), R0, BOX) is None)
def dbl_pic(cx, cy, col=G, dbl=True, cross=None, w=320, h=400):
    """the ticks as game_marks.ticks draws them, doubled or not, the aiming cross (2 rows / columns, not armour) over"""
    pic = {}
    for x in range(cx - 3, cx + 4):
        pic[(x, cy - 10)] = pic[(x, cy + 9)] = col
    for y in range(cy - 7, cy + 7):
        pic[(cx - 6, y)] = pic[(cx + 6, y)] = col
    if dbl:
        for x in range(cx - 2, cx + 3):
            pic[(x, cy - 9)] = pic[(x, cy + 8)] = col
        for y in range(cy - 6, cy + 6):
            pic[(cx - 5, y)] = pic[(cx + 5, y)] = col
    if cross:
        ax, ay = cross
        for d in range(-20, 21):
            for t in (0, 1):
                pic[(ax + t, ay + d)] = 0x72
                pic[(ax + d, ay + t)] = 0x72

    def at(x, y):
        return pic.get((x, y), 0x23) if 0 <= x < w and 0 <= y < h else -1
    return at


check('doubled, no cross', doubled(dbl_pic(160, 150), 160, 150))
check('single, no cross', not doubled(dbl_pic(160, 150, dbl=False), 160, 150))
check('doubled, the cross over the left line (the miss of 20/12)', doubled(dbl_pic(160, 150, cross=(155, 150)), 160, 150))
check('doubled, the cross over the top line', doubled(dbl_pic(160, 150, cross=(160, 141)), 160, 150))
check('doubled, the cross on two lines (left and top)', doubled(dbl_pic(160, 150, cross=(155, 141)), 160, 150))
check('single, under the cross', not doubled(dbl_pic(160, 150, dbl=False, cross=(155, 141)), 160, 150))
check('doubled red (damaged unit)', doubled(dbl_pic(160, 150, R), 160, 150))
check('doubled at the left edge', doubled(dbl_pic(3, 150), 3, 150))
check('single at the left edge', not doubled(dbl_pic(3, 150, dbl=False), 3, 150))
check('nothing there: single', not doubled(lambda x, y: 0x23, 100, 100))

# the game's own screen at the two snaps of round 2 (S/lockfix/types/out, from the _scr.npy files): rows P-10..P+9,
# columns P.x-6..P.x+6
REAL = {
    'transport 90 m, cross on the left tick (missed before), doubled': ((169, 145), True, [
        '84 84 84 84 84 84 84 c5 c4 23 23 23 23', '04 c5 24 84 84 84 84 84 24 23 c4 c4 c4', 'b7 23 22 23 23 23 23 c3 22 23 22 23 22',
        '84 25 23 23 c4 24 c4 c3 22 21 23 24 84', '84 84 22 c4 24 c5 c4 22 24 22 23 84 84', '84 84 c4 24 25 24 25 c6 24 24 24 84 84',
        '84 84 25 24 24 24 23 23 24 b7 24 84 84', '84 84 24 2a 24 25 23 24 24 24 6f 84 84', '84 84 24 2a 24 24 24 24 c4 24 b8 84 84',
        '89 72 72 8b 24 24 24 24 24 24 23 84 84', '89 72 72 8b 24 23 24 24 23 23 24 84 84', '84 84 24 2a 24 c4 c4 c3 c4 22 22 84 84',
        '84 84 24 2a 23 c4 c3 c3 22 23 c4 84 84', '84 84 24 23 22 c3 c3 22 23 c6 c5 84 84', '84 84 24 c3 22 23 c4 23 c5 c5 c5 84 84',
        '84 84 24 25 24 c4 c5 c5 c5 c5 24 84 84', '84 c5 24 25 c4 c4 c5 c5 c5 24 24 22 84', '23 23 c5 c4 c4 c4 23 c4 c5 24 c5 c3 22',
        '24 23 24 c4 84 84 84 84 84 c4 c3 c3 22', '23 23 c4 84 84 84 84 84 84 84 c3 c3 21']),
    'truck 97 m, aim off it, single': ((182, 138), False, [
        '26 25 24 84 84 84 84 84 84 84 21 21 c5', '24 04 22 c6 c6 25 25 22 22 21 24 c5 c5', 'c4 23 c6 c6 25 22 22 22 22 24 c5 c5 24',
        '84 c6 c6 c4 23 24 24 24 c5 25 c5 c5 84', '84 c4 c4 24 24 24 24 24 c5 c5 c5 c5 84', '84 23 24 25 25 25 24 25 c5 c4 24 24 84',
        '84 23 24 25 24 25 c5 c5 c5 c4 24 24 84', '84 24 23 25 c5 c6 c5 c5 c5 c5 24 24 84', '84 c5 25 25 25 c6 c6 c5 c5 c5 c5 25 84',
        '84 25 25 25 25 25 c5 c5 c5 c5 25 25 84', '84 25 25 25 25 25 c5 c5 c5 25 25 25 84', '84 25 25 25 25 25 25 25 25 25 25 24 84',
        '84 25 25 25 25 25 25 25 25 25 25 24 84', '84 25 25 c5 c5 c5 c5 25 25 25 25 24 84', '84 25 25 c5 c5 c5 c4 25 25 c5 c5 c4 84',
        '84 c5 25 c5 c4 c4 23 24 25 c5 c5 c4 84', '84 c5 c5 c5 c4 c3 23 25 c5 c5 c5 c4 84', 'c5 25 24 c4 c4 c3 c3 25 25 25 c5 c5 c4',
        '25 25 25 24 c4 c4 24 25 25 25 c5 c5 c4', '25 25 25 84 84 84 84 84 84 84 c5 c5 c5']),
}
for name, ((px, py), want, rows) in REAL.items():
    grid = [[int(v, 16) for v in r.split()] for r in rows]
    at = (lambda g, px, py: lambda x, y: g[y - py + 10][x - px + 6] if 0 <= y - py + 10 < 20 and 0 <= x - px + 6 < 13 else 0x23)(grid, px, py)
    check('real snap: ' + name, doubled(at, px, py) == want)
print('all ok' if ok_all else 'FAILED')
raise SystemExit(0 if ok_all else 1)

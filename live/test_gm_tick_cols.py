# Test of live_bridge.py's _gm_tick_cols and _gm_lock_p, without the game: the colours of the game's four ticks round
# its lock (the way hud_status_ticks draws them, 320 x 400) and its armour bar, with the cockpit's aiming cross over
# them (a building locked under the cross came out green and with a full bar in Uplink, red and nearly empty in the
# game, 20/12/2026), per side for a suit, at the picture's edge.   python live/test_gm_tick_cols.py
import ast, os

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
nodes = [n for n in ast.parse(src).body if isinstance(n, ast.FunctionDef) and n.name in ('_gm_tick_cols', '_gm_lock_p')]
ns = {}
exec(compile(ast.Module(body=nodes, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
cols_of, lock_p = ns['_gm_tick_cols'], ns['_gm_lock_p']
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


check('found in live_bridge.py and used for the lock', len(nodes) == 2 and 'cols = _gm_tick_cols(at, px, py)' in src)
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
print('all ok' if ok_all else 'FAILED')
raise SystemExit(0 if ok_all else 1)

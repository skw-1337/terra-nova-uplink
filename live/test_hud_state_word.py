# The objectives' words over the view stay whole in the cockpit's picture while a lock or the frame of a unit close by is
# over them, their state above all (COMPLETE in green, FAILED and INCOMPLETE in red), and the game's own label and frames
# are still hidden (live_bridge.py hud_drawn_marks: Uplink draws them itself). They have the same colours: the state's
# letters went with them, only their black edge was left (24/12/2026). Without the game: a made picture.
#   python live/test_hud_state_word.py [another live_bridge.py]
import ast, os, struct, sys, time, types
import numpy as np

SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py')
COCKPIT, FULL = (1, 41, 318, 196), (0, 18, 320, 381)     # (the 3D window on the game's 320 x 400 screen, in its two views)
UNIT, SHIP = 7, 9
WHITE, RED, GREEN, YELLOW = 0x1D, 0x44, 0x84, 0x26
bad = []


def check(name, ok, detail=''):
    if not ok:
        bad.append(name)
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  %s' % (detail,)))


def machine():
    names = ('hud_drawn_marks', '_gm_lock_p', '_gm_tick_cols', '_gm_doubled', '_gmk')
    nodes = [n for n in ast.parse(open(SRC, encoding='utf-8').read()).body if isinstance(n, ast.FunctionDef) and n.name in names]
    marks = types.SimpleNamespace(pilots=lambda g: {}, contacts=lambda g, s: {}, suit=lambda *a: 0, IFF_ALL=0,
                                  bracket_colour=lambda g, master, e, *a: YELLOW if e == SHIP else 0, shot_colour=lambda *a: YELLOW,
                                  name_source=lambda *a: (0, 0), lock_values=lambda *a: (0.0, 0))
    ns = dict(struct=struct, os=os, time=time, game_marks=marks, g=types.SimpleNamespace(read=lambda a, n: bytes(n)), A_MASTER=0, hud_me=1,
              GM_LAB_W=80, GM_LAB_ROWS=120, hud_places=lambda rect: None, hud_gauges=[], hud_cadres=np.zeros(256, bool), hud_n=0,
              hud_gm={'rect': None, 'held': {}, 'info': None, 'info_t': 0.0})
    ns['hud_cadres'][[RED, GREEN]] = True
    exec(compile(ast.Module(body=nodes, type_ignores=[]), 'live_bridge.py', 'exec'), ns)
    return ns['hud_drawn_marks']


def shown(words, rect=COCKPIT, lock=None, ship=None, helmet=None):
    """what of the window is still shown after 40 pictures of the view alone, then 40 with these words over it.
    words: (first column, end, first row, colour), ten rows high or as many as a fifth value says; helmet: ten rows
    there from the first picture on"""
    step, (fx, fy, fw, fh) = machine(), rect
    where = []
    for i in range(80):
        scr, alpha = np.full((400, 320), 0x70, np.uint8), np.full((400, 320), 255, np.uint8)
        win, clear = scr[fy:fy + fh, fx:fx + fw], alpha[fy:fy + fh, fx:fx + fw]
        clear[:] = 0
        if helmet:
            win[helmet[2]:helmet[2] + 10, helmet[0]:helmet[1]] = helmet[3]
            clear[helmet[2]:helmet[2] + 10, helmet[0]:helmet[1]] = 255
        where = []
        for x0, x1, y, c, *n in words if i >= 40 else ():
            m, n = np.zeros((fh, fw), bool), n[0] if n else 10
            m[y:y + n, x0:x1] = (np.add.outer(np.arange(n), np.arange(x1 - x0)) % 5) < 2
            win[m] = c
            clear[m] = 255
            where.append(m)
        box = struct.pack('<HH4h', *((UNIT, UNIT) + lock if lock else (0,) * 6))
        step(scr, alpha, rect, box, [(SHIP,) + ship] if ship else [], False)
    return [(int((clear[m] != 0).sum()), int(m.sum())) for m in where]


def whole(name, *got):
    check(name, all(a == n for a, n in got), ', '.join('%d of %d pixels' % q for q in got))


def hidden(name, *got):
    check(name, not any(a for a, n in got), ', '.join('%d of %d pixels' % q for q in got))


# the game's own places, in the 3D window: the lines from column 15 on, the state's word up to column 250
AT, BOX = (150, 100, 172, 136), (90, 50, 300, 230)
line, done, state, label = (15, 130, 98, WHITE), (217, 250, 74, GREEN), (208, 250, 98, RED), (176, 204, 84, RED)
o = shown([line, state, label], lock=AT)
whole('a lock on, its label over the objectives: the state is whole, its line too', o[0], o[1])
hidden("... and the game's own label is hidden", o[2])
hidden('no objective shown: a label at that very place is hidden', *shown([state, label], lock=AT))
whole('no lock: all of it', *shown([line, state]))
o = shown([(15, 200, 98, WHITE), state], lock=AT)
whole('the lock right on the line: its letters are whole', o[0])

first, frame = (15, 40, 74, WHITE), (150, 160, 130, YELLOW)
o = shown([first, done, line, state, frame], ship=BOX)
whole('the ship close by, the objectives over it: COMPLETE and FAILED are whole', o[1], o[3])
hidden("... and the game's own frame is hidden", o[4])
hidden('no objective shown: a frame at that very place is hidden', *shown([done, state, frame], ship=BOX))

# every mission's lines: rows 45 to 141 of the window as it has one, two or three objectives
for name, rect in (('cockpit', COCKPIT), ('full view', FULL)):
    o = shown([(15, 60, 47, WHITE), (217, 250, 47, GREEN), (15, 60, 95, WHITE), (208, 250, 95, RED), (15, 60, 131, WHITE), (226, 250, 131, RED)],
              rect=rect, ship=(60, 40, 310, 230))
    whole('three objectives, %s: every state is whole' % name, o[1], o[3], o[5])
# what else is white there: the lock's own bar, the radio's lines (from column 28 on) and the helmet's own frame
hidden("the lock at the left edge of the view: the game's own bar is hidden", *shown([(17, 32, 125, WHITE, 1)], lock=(10, 130, 32, 160)))
hidden("a line of the radio: the game's own frame beside it is hidden", shown([(28, 180, 98, WHITE), (210, 220, 98, YELLOW)], ship=BOX)[1])
hidden("the helmet's white edge: the game's own frame beside it is hidden", *shown([(210, 220, 130, YELLOW)], ship=BOX, helmet=(0, 24, 130, WHITE)))
print('all ok' if not bad else '%d FAILED' % len(bad))
raise SystemExit(1 if bad else 0)

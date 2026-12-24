# Checks of strict.py against a stand-in for the game's memory: what it writes in a squad's AI group when the game
# changes its mind, what it types, what it never touches, and how it reads the player's own COMM keys (the order
# block and the COMM menu step by step, as the game leaves them).   python live/test_strict.py   (exit 0 = all passed)
import math
import os
import struct
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('strict')
import orders
import strict
from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)


class Mem:
    def __init__(self): self.b = bytearray(0x800000)
    def read(self, a, n): return bytes(self.b[a:a + n])
    def write(self, a, d): self.b[a:a + len(d)] = d


g = Mem()


class Game:                                   # what strict.py uses of orders.Orders
    ok = True
    typing = False
    busy = threading.Lock()
    groups, ai, master, pid, order, comm, pilots = 0x380000, 0x390000, 0x100000, 0x200000, 0x389BC0, 0x38FC80, 0x391E50
    g = g
    sent_n, sent_block = 0, None
    def u8(self, a): return g.read(a, 1)[0]
    def u16(self, a): return struct.unpack('<H', g.read(a, 2))[0]
    def u32(self, a): return struct.unpack('<I', g.read(a, 4))[0]
    def squad(self): return (4, [(1, 63, 0), (2, 64, 1), (3, 65, 2)])
    sent = []
    done = None
    def send(self, *a):
        self.sent.append(a[:6])
        Game.done = staticmethod(a[6]) if len(a) > 6 else None


o = Game()
g.write(o.pid + 2, struct.pack('<H', 1))                               # the player: entity 1
for k, e in enumerate((63, 64, 65)):                                   # three squadmates, AI records 28-30, group 14
    g.write(o.master + 0x25 * e, b'\x01')
    g.write(o.master + 0x25 * e + 0x21, bytes([28 + k]))
    g.write(o.ai + 0x14E * (28 + k) + 6, bytes([14]))
    g.write(o.pilots + 0x32 * (k + 1), struct.pack('<2H', 1, e))      # their pilot records: in the squad (state 1)
G, G2 = o.groups + 0x170 * 14, o.groups + 0x170 * 15
g.write(G + 7, b'\x01'); g.write(G2 + 7, b'\x01')                      # on the player's side
g.write(o.master + 0x25 * 9, b'\x01')                                  # an enemy: entity 9
g.write(o.master + 0x25 * 9 + 0x21, b'\x05')
logs = []
s = strict.Strict(o, log=logs.append, quiet=0.0)
state = lambda a=G: g.b[a + 0xCB]
follows = lambda a=G: o.u16(a + 0xA9)
dest = lambda a=G: struct.unpack('<2H', g.read(a + 0x91, 4))
held = lambda a=G: struct.unpack('<2H', g.read(a + 0xDA, 4))
T = [time.time() + 1000.0]                    # the clock of these checks (ahead of the real one, which callbacks use)
n = [0]


def check(what, ok):
    n[0] += 1
    if not ok:
        print('FAILED:', what, '| state %d, follows %d, goes to %s, holds %s, typed %s' % (state(), follows(), dest(), held(), o.sent))
        print('   kept:', {e: w[:2] + (w[11:] if w[0] == HOLD else []) for e, w in s.want.items()}, '| log:', logs[-6:])
        sys.exit(1)


def look(dt=1.1, times=1):
    for _ in range(times):
        T[0] += dt
        s.tick(T[0], True, True)


def place(e, x, y=300):
    g.write(o.master + 0x25 * e + 0xF, struct.pack('<2i', int(x * 65536), int(y * 65536)))


def squad_at(x, y=300):
    place(63, x - 1, y); place(64, x, y); place(65, x + 1, y)


def give(order, who=0, x=0.0, y=0.0, typed=None):
    s.given(order, who, x, y, typed=typed, now=T[0])


def block(code, x=0, y=0, par=0, who=64):     # the order block as keys of the bridge left it (the menu closed)
    g.write(o.order, struct.pack('<7H', code, 0, who, 14, x, y, par))


def keys(code, par=0, x=None, y=0, to=0, cancel=None, looks=1):
    """the player's own COMM keys as the game takes them: F1-F3 (to: that squadmate's entity) or F4 opens the menu
    (flags 0x400 / 0x200, who; the code left as it is; +0x18 cleared), a submenu clears the code, the order writes
    code, who, group and parameter (x, y: and its target; one that waits for its target sets +0x18 once shown), then
    the menu closes (flags cleared). cancel: 'top' Esc before any submenu, 'sub' Esc in the submenu. looks: the
    bridge's looks at each step (0: too fast to be seen)"""
    fl = 0x400 if to else 0x200
    g.write(o.comm, b'\x01'); g.write(o.comm + 1, struct.pack('<H', to or 64)); g.write(o.order + 2, struct.pack('<H', fl))
    g.write(o.order + strict.PICKED, bytes(4))
    look(0.1, looks)
    if cancel != 'top':
        g.write(o.order, struct.pack('<4H', 0, fl | 0x100, to or 64, 14)); g.write(o.order + 0xC, bytes(4))
        look(0.1, looks)
        if cancel != 'sub':
            g.write(o.order, struct.pack('<H', code)); g.write(o.order + 0xC, struct.pack('<H', par))
            if x is not None:
                g.write(o.order + 8, struct.pack('<2H', x, y))
                if code in strict.AIM:
                    g.write(o.order + strict.PICKED, struct.pack('<I', (int(T[0] * 70) + 750) & 0xFFFFFFFF))
    g.write(o.comm, b'\x00'); g.write(o.order + 2, bytes(2))
    look(0.1)


def alt(code, par=0):
    """an Alt key of the game's (Alt+H hold fire...): no menu, for the squad (the last squadmate picked: who)"""
    g.write(o.order, struct.pack('<4H', code, 0, 64, 14)); g.write(o.order + 0xC, struct.pack('<H', par))
    look(0.1)


def game(a=G, st=None, out=None, hold=None, fol=None, leg=None):
    if st is not None: g.write(a + 0xCB, bytes([st]))
    if out is not None: g.write(a + 0x90, bytes([out]))
    if hold is not None: g.write(a + 0xDA, struct.pack('<2H', *hold))
    if fol is not None: g.write(a + 0xA9, struct.pack('<H', fol))
    if leg is not None: g.write(a + 0x91, struct.pack('<2H', *leg))


def kept(e):
    w = s.want.get(e)
    return None if w is None else (w[0], w[1]) + ((w[11],) if w[0] == HOLD else ())


place(1, 300); squad_at(300)
# ---------------------------------------------------------------- follow me
game(st=8, fol=1); give(FOLLOW)
game(st=1); look()
check('follow me is put back', (state(), follows()) == (8, 1))
# a squadmate who lags or wanders: no order is ever typed for him (it would leave him standing for good)
place(63, 340); look(1.1, 12); place(63, 345, 310); look(1.1, 30)
check('far from the player he follows, standing or wandering: nothing typed', not o.sent and (state(), follows()) == (8, 1))
squad_at(300)

# ---------------------------------------------------------------- move there: which keys
game(out=0)
check('move there, a squad at rest: the game\'s own "go to nav point"', s.move_keys(0) == MOVE and s.move_keys(2) == MOVE)
game(out=1)
check('move there, a squad on the move (a leg out): "hold position"', s.move_keys(0) == HOLD and s.move_keys(2) == HOLD)

# ---------------------------------------------------------------- move there, a squad on the move: the point held
give(MOVE, 0, 354.0, 324.0, typed=HOLD)
game(st=4, fol=0, hold=(300, 300), leg=(310, 303)); look()
check('on the move: the point is written, nothing typed', (state(), follows(), held()) == (4, 0, (354, 324)) and not o.sent)
game(st=1, leg=(337, 311)); look()
check('... put back when the game changes its mind, the corner it walks to left alone', (state(), held(), dest()) == (4, (354, 324), (337, 311)))
# paused, in a menu, an order being typed: nothing is written
game(st=1); T[0] += 1.1; s.tick(T[0], True, False)
check('nothing while the game is paused', state() == 1)
o.typing = True; look(); o.typing = False
check('nothing while an order is being typed', state() == 1)
look()
check('... and again once the game runs', (state(), held()) == (4, (354, 324)))
# squadmates left standing short of the point (a leg still out when the point changed): "follow me" for a moment
# (written, nothing typed), then the point again; twice at most for one order. Not in the order's first 12 seconds
place(1, 352, 300)                            # (the player near the point: see below for one far from it)
give(MOVE, 0, 360.0, 300.0, typed=HOLD); game(st=4, out=1)
look(1.1, 10)
check('left standing: nothing in the order\'s first 12 s', (state(), held()) == (4, (360, 300)) and not any('short of the point (360, 300)' in l for l in logs))
look(1.1, 2)
check('... then "follow me" for a moment, nothing typed', (state(), follows()) == (8, 1) and not o.sent)
look(1.1, 3)
check('... and the point again', (state(), follows(), held()) == (4, 0, (360, 300)))
look(1.1, 50)
check('... twice at most for one order', sum(1 for l in logs if 'short of the point (360, 300)' in l) == 2 and state() == 4 and not o.sent)
# ... squadmates who walk are not left behind
give(MOVE, 0, 362.0, 300.0, typed=HOLD)
for i in range(30):
    squad_at(300 + 0.7 * i); look()
check('walking to the point: never told "follow me"', not any('short of the point (362, 300)' in l for l in logs) and state() == 4)
# ... and a squad that was at rest after all (no leg out: the point alone sets nothing walking): the game's own order
squad_at(300); game(out=0)
give(MOVE, 0, 364.0, 300.0, typed=HOLD); look(1.1, 2)
check('held point, at rest far from it: not before 3 s', not o.sent)
look(1.1, 2)
check('... then "go to nav point" is typed', o.sent == [(MOVE, 0, 2, 0, 364.0, 300.0)])
o.done(0, 0x0D); game(st=1); look(1.1, 3)
check('... and its way is left to the game', state() == 1)
del o.sent[:]

# ---------------------------------------------------------------- move there, a squad at rest: the game's own way
squad_at(300); game(st=1, out=0, hold=(1, 1))
give(MOVE, 0, 340.0, 300.0, typed=MOVE)
for i in range(8):
    squad_at(300 + 1.5 * i); look()
check('at rest: the game\'s way, nothing written nor typed while they walk', (state(), held()) == (1, (1, 1)) and not o.sent)
look(1.1, 3)
check('... standing still short of the point: not typed again before 4 s', not o.sent)
look(1.1, 2)
check('... then typed again', o.sent == [(MOVE, 0, 2, 0, 340.0, 300.0)])
o.done(0, 0x0D); look(1.1, 12)
check('... and once more', len(o.sent) == 2)
o.done(0, 0x0D); look(1.1, 30)
check('... twice at most, and still nothing written', len(o.sent) == 2 and (state(), held()) == (1, (1, 1)))
place(63, 338); place(64, 341); look()
check('... half of them at the point: held from here', (state(), follows(), held()) == (4, 0, (340, 300)))
del o.sent[:]
# a way round: moving, though no nearer the point, is not standing still
squad_at(300); game(st=1, out=0)
give(MOVE, 0, 350.0, 300.0, typed=MOVE)
for i in range(14):
    squad_at(300, 300 + 1.6 * i); look(1.5)
check('a way round (moving, no nearer): not typed again', not o.sent and state() == 1)
# taken in state 5 after all (a leg came out as it was typed): held as a point at once
squad_at(300); give(MOVE, 0, 352.0, 300.0, typed=MOVE); game(st=5, out=1); look()
check('taken in state 5: the point is held at once', (state(), held()) == (4, (352, 300)) and not o.sent)

# ---------------------------------------------------------------- the player's own keys
squad_at(300); game(out=0)
keys(0x0D, x=350, y=300); game(st=1, hold=(2, 2)); look()             # (the game takes it in state 1)
check('own keys, go to nav point at rest: the game\'s way', (state(), held()) == (1, (2, 2)))
squad_at(350); look()
check('... arrived: held', (state(), held()) == (4, (350, 300)))
# stay at location (code 0x0A, parameter 7): held where the squad stands (its middle), not the game's own point
place(63, 352, 326); place(64, 354, 324); place(65, 356, 322)
keys(0x0A, 7); game(st=4, hold=(310, 305)); look(); game(st=1); look()
check('own keys, stay at location: held where the squad stands', (state(), held()) == (4, (354, 324)) and not o.sent)
# the rules of engagement, the formation shapes, the ASF orders, status check: the order kept stands
for what, k_ in (('hold fire (Alt+H)', lambda: alt(0x0A, 10)), ('fire at will', lambda: keys(0x0A, 8)),
                 ('return fire only', lambda: keys(0x0A, 9)), ('formation WING', lambda: keys(0x1E, 2)),
                 ('formation LINE (too fast to be seen)', lambda: keys(0x1E, 4, looks=0)),
                 ('use ASF now', lambda: keys(0x2A)), ('status check (Alt+S)', lambda: alt(0x43))):
    k_(); game(st=1); look()
    check('own keys, %s: the point is still held' % what, (state(), held()) == (4, (354, 324))
          and [kept(e) for e in (63, 64, 65)] == [(HOLD, (354, 324), True)] * 3)
# the menu opened and closed with nothing chosen (Esc at once, or in a submenu): nothing changes. Before, opening
# it took the last order in the block again: the wheel's "move there" typed as "hold position" for a squad on the
# move became "stay where you are"
block(0x0A, par=7); give(MOVE, 0, 360.0, 330.0, typed=HOLD); game(out=1); look()
keys(0, cancel='top'); look()
check('own keys, the menu opened (F4) and closed (Esc): the wheel\'s point is kept', kept(63) == (HOLD, (360, 330), False) and held() == (360, 330))
keys(0, cancel='sub'); look()
check('... nor a submenu left with Esc', kept(63) == (HOLD, (360, 330), False) and held() == (360, 330))
# the same order again through the menu (a submenu gone through): taken again, where they stand now
squad_at(380); keys(0x0A, 7); look()
check('own keys, stay at location: where they stand now', kept(63) == (HOLD, (380, 300), True) and held() == (380, 300))
squad_at(390); keys(0x0A, 7); look()
check('... and the same order again: where they stand now', held() == (390, 300))
# whom for: the menu opened for one squadmate (F2: entity 64) says so, and the game clears it on closing. The game
# puts him in a group of his own (15)
give(FOLLOW); game(st=8, fol=1); look()
g.write(o.ai + 0x14E * 29 + 6, bytes([15])); game(G2, st=1)
place(64, 330, 310); keys(0x0A, 7, to=64); look()
check('own keys, stay at location for squadmate 2 alone (F2 F2 F7): only he holds', kept(64) == (HOLD, (330, 310), True)
      and kept(63)[0] == kept(65)[0] == FOLLOW and (state(G2), held(G2)) == (4, (330, 310)) and (state(), follows()) == (8, 1))
keys(0x07, to=64); look()
check('... and follow me for him alone (F2 F1 F2)', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3 and (state(G2), follows(G2)) == (8, 1))
# the menu closing between two reads of the bridge (its byte still open, the block already as the order left it):
# whom it was for stays what was seen
g.write(o.comm, b'\x01'); g.write(o.comm + 1, struct.pack('<H', 64)); g.write(o.order + 2, struct.pack('<H', 0x400)); look(0.1)
g.write(o.order, struct.pack('<4H', 0, 0x500, 64, 14)); look(0.1)
g.write(o.order, struct.pack('<4H', 0x0A, 0, 64, 14)); g.write(o.order + 0xC, struct.pack('<H', 7)); look(0.1)
g.write(o.comm, b'\x00'); look(0.1)
check('own keys, the menu closing between two reads: still for squadmate 2 alone', kept(64)[0] == HOLD and kept(63)[0] == kept(65)[0] == FOLLOW)
g.write(o.ai + 0x14E * 29 + 6, bytes([14])); squad_at(390)
# an order that waits for the target the player shows (follow object): given up, nothing changes; shown, the
# game's own way
keys(0x0A, 7); look()
keys(0x11); look(1.1, 3)
check('own keys, follow object given up: the point is still held', kept(63) == (HOLD, (390, 300), True) and held() == (390, 300))
keys(0x11, x=9); look()
check('... and with its target shown: the game\'s own way, nothing kept', not s.want)
# the same target shown again after follow me (which leaves the target word as it was): the game's stamp of a target
# shown tells it from one given up, so it counts; given up after that, still nothing
give(FOLLOW); look()
keys(0x07); look()
keys(0x11, x=9); look()
check('own keys, the same target shown again after follow me: the game\'s own way, nothing kept', not s.want)
give(FOLLOW); look()
keys(0x11); look(1.1, 3)
check('... and given up after that: follow me still kept', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3)
# an Alt key after a target shown leaves +0x18 set (only opening the menu clears it): given up after that, still nothing
keys(0x11, x=9); look()
alt(0x07); look()
keys(0x11); look(1.1, 3)
check('... and given up after an Alt key that came after a target shown: follow me still kept', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3)
# what ends the order kept: the game's own way from there on
for what, k_ in (('rush enemy', lambda: keys(0x0A, 1)), ('aggressive (Alt+A)', lambda: alt(0x0A, 2)),
                 ('cautious attack', lambda: keys(0x0A, 3)), ('take cover', lambda: keys(0x0A, 4)),
                 ('retreat (Alt+R)', lambda: alt(0x0A, 5)), ('go to pickup (Alt+P)', lambda: alt(0x0E)),
                 ('attack this', lambda: keys(0x02, x=12)), ('join soldier', lambda: keys(0x04, x=15)),
                 ('split off', lambda: keys(0x06)), ('stop and wait', lambda: keys(0x01)),
                 ('move here', lambda: keys(0x09, x=360, y=310)), ('follow this path', lambda: keys(0x0C, x=361, y=311))):
    give(FOLLOW); look()
    k_(); game(st=1); look()
    check('own keys, %s: the game\'s own way, nothing kept' % what, not s.want and state() == 1)
# a target shown: the game gives the order at the click (the group in state 1, following nobody) and closes its menu
# three quarters of a second later. Nothing is put back over it in between, nor while the menu waits for the click
for what, code, asks in (('move here', 0x09, 1), ('follow object', 0x11, 2), ('attack this', 0x02, 2)):
    for before in (FOLLOW, HOLD):
        squad_at(300); give(before); game(st=8 if before == FOLLOW else 4, fol=1 if before == FOLLOW else 0); look()
        g.write(o.comm, b'\x01'); g.write(o.comm + 1, struct.pack('<H', 64)); g.write(o.order + 2, struct.pack('<H', 0x200))
        g.write(o.order + strict.PICKED, bytes(4)); look(0.1)
        g.write(o.order, struct.pack('<4H', 0, 0x300, 64, 14)); g.write(o.order + 0xC, bytes(4)); look(0.1)
        game(st=1, fol=0); look(0.1)
        check('own keys, the menu open and no order chosen yet: the order kept is still held (%s)' % what, state() == (8 if before == FOLLOW else 4))
        g.write(o.order, struct.pack('<2H', code, 0x300 | asks)); look(0.1, 5)
        g.write(o.order + 8, struct.pack('<2H', 330 + code + before, 311)); g.write(o.order + strict.PICKED, b'\x01\x02\x00\x00')
        game(st=1, fol=0, hold=(0, 0)); look(0.1, 7)
        check('own keys, %s shown, the menu not closed yet: nothing put back over it' % what, (state(), follows(), held()) == (1, 0, (0, 0)))
        g.write(o.comm, b'\x00'); g.write(o.order + 2, bytes(2)); look(0.1); look(1.1, 3)
        check('... the menu closed: %s goes on, nothing kept' % what, not s.want and (state(), follows(), held()) == (1, 0, (0, 0)))
# ... and given up at the question: what was kept is held again as soon as the menu has closed
give(FOLLOW); game(st=8, fol=1); look()
g.write(o.comm, b'\x01'); g.write(o.order + 2, struct.pack('<H', 0x200)); g.write(o.order + strict.PICKED, bytes(4)); look(0.1)
g.write(o.order, struct.pack('<2H', 0x09, 0x301)); look(0.1, 5); game(st=1, fol=0); look(0.1, 5)
g.write(o.comm, b'\x00'); g.write(o.order + 2, bytes(2)); look(0.1)
check('own keys, move here given up at the question: "follow me" held again', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3
      and (state(), follows()) == (8, 1))
# ... for one squadmate (F2; the game puts him in a group of his own): the others' order is still held when the menu is
# opened again, though the block still has the code of "move here" (no question stands)
g.write(o.ai + 0x14E * 29 + 6, bytes([15])); game(G2, st=8, fol=1); keys(0x09, x=345, y=312, to=64); game(G2, st=1, fol=0); look()
g.write(o.comm, b'\x01'); g.write(o.order + 2, struct.pack('<H', 0x200)); g.write(o.order + strict.PICKED, bytes(4)); look(0.1)
game(st=1, fol=0); look(0.1)
check('own keys, move here for one squadmate, the menu open again: "follow me" still held for the others', kept(64) is None
      and kept(63)[0] == kept(65)[0] == FOLLOW and (state(), follows(), state(G2), follows(G2)) == (8, 1, 1, 0))
g.write(o.comm, b'\x00'); g.write(o.order + 2, bytes(2)); g.write(o.ai + 0x14E * 29 + 6, bytes([14])); look(0.1)
# keys of the bridge are never read as the player's: co-op's "hold position" for one suit, with no done(); the
# wheel's when a look of strict.py comes between its keys and their done()
give(FOLLOW); look()
block(0x0A, par=7, who=63); o.sent_n += 1; o.sent_block = g.read(o.order, 16); look()
check('the bridge\'s own keys (co-op\'s "hold position" for one suit) are not the player\'s', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3)
block(0x0D, x=354, y=324); o.sent_n += 1; o.sent_block = g.read(o.order, 16); look()
check('... nor the wheel\'s, looked at before its done()', [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3)
# a re-type of strict's refused before its keys (here its point is out of the game's range): the block stays as last
# taken, not as the bridge's last keys left it (the player's own order would be read again at each re-type)
squad_at(300); game(st=1, out=0)
keys(0x0D, x=5, y=300); look(1.1, 7)
said = sum(1 for l in logs if 'your own keys, order 0xd' in l)
check('own keys, go to nav point standing still: typed again', o.sent[-1:] == [(MOVE, 0, 2, 0, 5.0, 300.0)])
o.done(orders.NO_TARGET, 0); look(1.1, 3)
check('... that re-type refused before its keys: the player\'s order is not read again', sum(1 for l in logs if 'your own keys, order 0xd' in l) == said)
del o.sent[:], logs[:]                        # (its lines are not the next checks')
o.sent_block = None

# ---------------------------------------------------------------- hold position (the wheel)
place(63, 340); place(64, 344); place(65, 342, 303)
game(st=4, hold=(300, 300)); give(HOLD); look()
check('hold position: held where the squad stands', (state(), held()) == (4, (342, 301)))
place(63, 300); game(out=1); look(1.1, 40)
check('... one of them far from it: nothing typed', not o.sent and held() == (342, 301))
# a squadmate posted at a door 40 units from the others (a group of his own), then "hold position" for the squad:
# each group where it stands (the game keeps each group's own place), nothing typed, nobody told to follow
g.write(o.ai + 0x14E * 30 + 6, bytes([15]))
place(63, 300); place(64, 302); place(65, 340); game(st=1, out=0); game(G2, st=1, out=0)
give(HOLD); look()
check('two groups 40 units apart told "hold position": two points, each where its group stands',
      (held(), held(G2)) == ((301, 300), (340, 300)) and (state(), state(G2)) == (4, 4))
place(63, 293); game(out=1); game(G2, out=0); look(1.1, 40)
check('... no key typed, nobody told "follow me", in 44 s', not o.sent and (held(), held(G2)) == ((301, 300), (340, 300))
      and (state(), state(G2)) == (4, 4) and not any('"follow me" for a moment' in l or 'is typed' in l for l in logs[-60:]))
g.write(o.ai + 0x14E * 30 + 6, bytes([14]))
# one group a little spread (7 units around its middle): held there, nothing typed
for k_, e in enumerate((63, 64, 65)):
    place(e, 320 + 7 * math.cos(2 * math.pi * k_ / 3), 300 + 7 * math.sin(2 * math.pi * k_ / 3))
game(st=4, out=0); give(HOLD); look(1.1, 30)
check('one group 7 units around its middle: held there, nothing typed', held() == (320, 300) and not o.sent)
# ... for one squadmate (the game has given him a group of his own): where he stands
place(63, 340); place(64, 344); place(65, 342, 303); give(HOLD); look()
g.write(o.ai + 0x14E * 30 + 6, bytes([15])); game(G2, st=4)
place(65, 320, 310); give(HOLD, 3); look()
check('hold position for one squadmate: where he stands', held(G2) == (320, 310) and held() == (342, 301))
# the wheel's "move there" for him alone: his point, the others' kept
game(G2, out=1); give(MOVE, 3, 330.0, 312.0, typed=HOLD); look()
check('move there for one squadmate: his own point', held(G2) == (330, 312) and held() == (342, 301))
# a point for the entire squad, in two groups: held in both
game(out=1); give(MOVE, 0, 352.0, 301.0, typed=HOLD); look()
check('split in two groups: the point held in both', held() == (352, 301) and held(G2) == (352, 301) and state(G2) == 4)
g.write(o.ai + 0x14E * 30 + 6, bytes([14]))

# ---------------------------------------------------------------- attack my target
squad_at(352, 301)
block(0x13, x=9); give(ATTACK); game(st=1); look()
check('attack: left to the game while the target lives', state() == 1)
g.write(o.master + 0x25 * 9, b'\x00'); look(); look()
check('target down: back to the point', (state(), held()) == (4, (352, 301)) and not o.sent)
# ... but a target with no AI of its own (a building locked with the game's keys): the game's own way, nothing kept
g.write(o.master + 0x25 * 12, b'\x01')
keys(0x13, x=12); look(); game(st=1); look(); look()
check('attack on a building: left to the game, nothing comes back', state() == 1 and not s.want)
g.write(o.master + 0x25 * 9, b'\x01')
# a save loaded just as the wheel's attack was taken (strict cleared, the bridge's count already seen): its target is
# still read from the block as its keys left it
block(0x13, x=9); o.sent_block = g.read(o.order, 16); s.back(); give(ATTACK)
check('a save loaded as the wheel\'s attack was taken: its target still kept', kept(63) == (ATTACK, 9))
o.sent_block = None

# ---------------------------------------------------------------- what is never touched
give(FOLLOW); g.write(G + 7, b'\x02'); game(st=1); look()
check('an enemy group is never touched', state() == 1)
T[0] += 1.1; s.tick(T[0], False, True)
check('forgotten out of the mission', not s.want)
g.write(G + 7, b'\x01'); give(HOLD); g.write(o.master + 0x25 * 65, b'\x00'); game(st=4); look()
check('a squadmate gone is dropped', 65 not in s.want and 63 in s.want)
g.write(o.master + 0x25 * 65, b'\x01')
# a squadmate the game flies out (his pilot record's state 2, "EVAC MODE": his suit lives on in the air): left out
give(FOLLOW); look()
g.write(o.pilots + 0x32 * 3, struct.pack('<H', 2)); place(65, 500, 500); look()
check('EVAC: a squadmate flown out is no longer kept', 65 not in s.want and 63 in s.want and 64 in s.want)
place(63, 300); place(64, 302); give(HOLD); look()
check('... nor counted in the middle of a "hold position"', held() == (301, 300) and 65 not in s.want)
squad_at(300); place(65, 500, 500); game(st=1, out=0); give(MOVE, 0, 340.0, 300.0, typed=MOVE); look(1.1, 6)
check('... and "go to nav point" typed again to the squad when the two others have its point', o.sent == [(MOVE, 0, 2, 0, 340.0, 300.0)])
o.done(0, 0x0D); del o.sent[:]
g.write(o.pilots + 0x32 * 3, struct.pack('<H', 1)); squad_at(300)
# co-op: the squadmate the guest plays is left out
s.human = lambda: 63
game(st=8, fol=1, out=1); give(FOLLOW); look()
check('co-op: no order is kept for the squadmate the guest plays', 63 not in s.want and 64 in s.want)
give(HOLD, 1)
check('... an order for him alone keeps nothing', 63 not in s.want)
place(63, 400); place(64, 300); place(65, 302); give(HOLD); look()
check('... "hold position": the middle of the others', held() == (301, 300))
check('... and the keys for "move there" do not look at his group', s.move_keys(1) == MOVE)
s.human = lambda: 0
# nothing is written for 1.5 s after an order (the game is taking it in), then it is
q = strict.Strict(o, log=logs.append)
game(st=8, fol=1); q.given(FOLLOW, 0, now=T[0])
q.quiet = T[0]; game(st=1)
q.tick(T[0] + 1.0, True, True)
check('nothing written in the 1.5 s after an order', state() == 1)
q.tick(T[0] + 1.6, True, True)
check('... then the order is seen to', (state(), follows()) == (8, 1) and any('put back to "follow me"' in l for l in logs))
# "hold position": where the squad stands once the game has taken it in (the squad still walking meanwhile)
squad_at(300); q.given(HOLD, 0, now=T[0] + 2.0)
squad_at(305); q.tick(T[0] + 3.0, True, True)
check('"hold position": nothing written in its first 1.5 s', state() == 8)
squad_at(310); q.tick(T[0] + 3.6, True, True)
check('... then held where the squad stands then, not where it was', (state(), held()) == (4, (310, 300)))
# a save loaded, the mission begun again (the bridge sees the game's clock go back): what was kept is dropped
give(FOLLOW); s.back(); game(st=1); look()
check('the clock of the game went back: the orders kept are dropped', state() == 1 and not s.want and any('went back' in l for l in logs))

# ---------------------------------------------------------------- orders.py: done() before the next order can go
oo = object.__new__(orders.Orders)
oo.busy, oo.log, oo.g, oo.order = threading.Lock(), (lambda *a: None), g, o.order
oo.touched, oo.sent_n, oo.sent_block = False, 0, None


def typed_follow(*a):                         # (keys that the game takes: the block then shows "follow me")
    oo.touched = True
    g.write(o.order, struct.pack('<H', 0x07))
    return orders.OK, 0x07


oo._send = typed_follow
seen, ev = [], threading.Event()
oo.send(FOLLOW, 0, done=lambda res, code: (seen.append((res, oo.busy.locked(), oo.sent_n, oo.sent_block[:2])), ev.set()))
ev.wait(5.0)
check('orders.py: done() before the next order can go, with the block as its keys left it', seen == [(orders.OK, True, 1, b'\x07\x00')])
time.sleep(0.05)
oo.busy.acquire(); ev.clear()
oo.send(FOLLOW, 0, done=lambda res, code: (seen.append((res, oo.sent_n)), ev.set()))
ev.wait(5.0); oo.busy.release()
check('... and one refused (another order going): nothing counted as typed', seen[1:] == [(orders.BUSY, 1)])
# ---------------------------------------------------------------- a far point: a straight way (see strict.py's top)
PATH = 0x300000
def far_group(x=450, y=300):
    game(st=1, out=0, leg=(x, y))
    g.write(G + 0x24, b'\x20'); g.write(G + 0x37, b'\x02'); g.write(G + 0x99, b'\x00'); g.write(G + 0x120, b'\x00')
    g.write(G + 0x11, b'\x03'); g.write(G + 0x9A, b'\x00'); g.write(G + 0x9B, b'\x00')
    g.write(G + 0x95, struct.pack('<I', PATH)); g.write(PATH, b'\x01')
    g.write(G + 0x12, struct.pack('<2H', 300, 300))
gplace = lambda: struct.unpack('<2H', g.read(G + 0x12, 4))
for q in (s, ):
    q.want.clear(); q.leaps.clear(); q.kick.clear(); q.stand.clear()
squad_at(300); place(1, 300, 300); far_group()
give(MOVE, 0, 450.0, 300.0); look(0.2)
check('a far point: the group\'s place put 40 squares ahead on the straight line, its route asked again, one step at once',
      gplace() == (340, 300) and g.b[PATH] == 0 and g.b[G + 0x9A] == 3 and struct.unpack('<2i', g.read(G + 0x16, 8)) == (340 << 16, 300 << 16)
      and dest() == (450, 300) and any('straight way to (450, 300)' in l for l in logs))
g.write(PATH, b'\x01'); g.write(G + 0x9A, b'\x00'); look()
check('... not again while the squadmates are more than 30 squares from it', gplace() == (340, 300))
squad_at(315); look()
check('... again once they are within 30: 40 ahead of them', gplace() == (355, 300))
g.write(G + 0x24, b'\x08'); squad_at(330); look()
check('a fight (the order slot not "go to"): left alone', gplace() == (355, 300))
g.write(G + 0x24, b'\x20'); look(0.5)
check('... and for a second after it', gplace() == (355, 300))
look(1.1)
check('... then on again', gplace() == (370, 300))
g.write(G + 0x91, struct.pack('<2H', 340, 280)); squad_at(345); look(); look()
check('a destination that is not the point (the game\'s own, a fight\'s): left alone', gplace() == (370, 300))
g.write(G + 0x91, struct.pack('<2H', 450, 300)); look(); look()
check('... the point again: on', gplace() == (385, 300))
g.write(G + 0x12, struct.pack('<2H', 400, 300)); squad_at(410); look()
check('the last time: 3 squares short of the point', gplace() == (447, 300) and any('the last time' in l for l in logs))
squad_at(440); look(); look()
check('... and no more after it', gplace() == (447, 300))
g.write(G + 0x12, struct.pack('<2H', 380, 300)); squad_at(380); look()
check('... unless a fight put the group\'s place back on them, far from the point: on again', gplace() == (420, 300))
s.want.clear(); s.leaps.clear(); squad_at(300); far_group(315, 300)
give(MOVE, 0, 315.0, 300.0); look(); look(); look()
check('a near point: the game\'s own way, its place never moved', gplace() == (300, 300))
off = strict.Strict(o, log=logs.append, quiet=0.0, straight=False)
squad_at(300); far_group(); off.given(MOVE, 0, 450.0, 300.0, now=T[0])
for _ in range(4):
    T[0] += 1.1; off.tick(T[0], True, True)
check('"Shorter squad routes" off (TN_ROUTES=0): its place never moved', gplace() == (300, 300))
# the point of an order just given: written as soon as the game's record shows the order, nothing else before QUIET
q = strict.Strict(o, log=logs.append)                                  # (QUIET 1.5 s as in the game)
def qlook(dt):
    T[0] += dt; q.tick(T[0], True, True)
g.write(G + 0x24, b'\x01'); squad_at(300); game(st=1, fol=0, out=0, hold=(0, 0), leg=(300, 300))
q.given(MOVE, 0, 340.0, 300.0, typed=HOLD, now=T[0]); qlook(0.2); game(st=4, hold=(300, 300)); qlook(0.2)
check('a point just ordered: nothing in the first half second', held() == (300, 300))
qlook(0.2)
check('... then the point as soon as the group is in "stay"', (state(), held()) == (4, (340, 300)))
game(st=1, hold=(300, 300)); q.want.clear(); q.given(MOVE, 0, 345.0, 300.0, typed=HOLD, now=T[0]); qlook(0.7); qlook(0.3)
check('... not while the game has not taken it in (another state)', (state(), held()) == (1, (300, 300)))
qlook(0.6)
check('... whatever the state after QUIET', (state(), held()) == (4, (345, 300)))
far_group(); q.want.clear(); q.leaps.clear(); q.given(MOVE, 0, 450.0, 300.0, now=T[0])
g.write(G + 0x91, struct.pack('<2H', 310, 290)); qlook(0.7)
check('"go to nav point" just typed, its destination still another: its place not moved', gplace() == (300, 300))
g.write(G + 0x91, struct.pack('<2H', 450, 300)); qlook(0.1)
check('... its destination the point: moved at once', gplace() == (340, 300))
game(st=8, fol=1); q.want.clear(); q.given(FOLLOW, 0, now=T[0]); game(st=1, fol=0); qlook(0.7)
check('any other order: nothing before QUIET', state() == 1)
qlook(0.9)
check('... then kept in force', (state(), follows()) == (8, 1))
q = strict.Strict(o, log=logs.append, soon=False)
game(st=4, hold=(300, 300)); q.given(MOVE, 0, 340.0, 300.0, typed=HOLD, now=T[0]); qlook(0.7); qlook(0.7)
check('TN_STRICT_SOON=0: the point after QUIET only, as before', held() == (300, 300))
qlook(0.2); check('... then written', held() == (340, 300))
s.want.clear(); s.leaps.clear(); s.stand.clear(); o.sent.clear()

# ---------------------------------------------------------------- following him from far: their place put near him
def behind(x=300, **k):
    squad_at(x); s.want.clear(); s.leads.clear(); s.trail = []
    for i in range(330 - 29, 331): place(1, i); s._walked(1)           # (he walked from 301 to 330)
    far_group(330); game(st=8, fol=1, leg=(330, 300)); g.write(PATH, b'\x01'); give(FOLLOW)
behind(); look(0.1)
check('following from far: the group\'s place put on his way, 4 units behind him, one step at once', gplace() == (326, 300)
      and g.b[PATH] == 0 and g.b[G + 0x9A] == 3 and dest() == (330, 300) and state() == 8 and not o.sent)
g.write(PATH, b'\x01'); place(1, 331); g.write(G + 0x9A, b'\x00'); look(0.1)
check('... left there while he is no farther', gplace() == (326, 300) and g.b[PATH] == 1)
for i in range(332, 336): place(1, i); look(0.3)
check('... put on again as he walks on (4 units from its destination), that one on him', gplace()[0] > 329 and dest()[0] >= 334)
game(leg=(335, 300)); g.write(PATH, b'\x01'); g.write(G + 0x12, struct.pack('<2H', 300, 300)); look(0.1)
check('... at once when the game has put it back on them', gplace() == (331, 300))
behind(326); look(0.1)
check('near him: left to the game', gplace() == (300, 300))
behind(); s.want.clear(); look(0.1)
check('following as the mission began, with no order kept: the same', gplace() == (326, 300) and not s.want)
behind(); game(fol=2); s.want.clear(); look(0.1)
check('following somebody else: left to the game', gplace() == (300, 300))
for what, addr, val in (('in a fight (+0x90)', 0x90, 1), ('an attack task', 0x24, 8), ('holding near him', 0x24, 1), ('its route not found', 0x99, 1),
                        ('held by a region', 0x120, 1), ('not walking to a point', 0x37, 1)):
    behind(); g.write(G + addr, bytes([val])); look(0.1)
    check('following from far, %s: its place never moved' % what, gplace() == (300, 300))
behind(); g.write(o.ai + 0x14E * 29 + 0x116, b'\x01'); look(0.1)
check('... nor with a squadmate climbing a cliff', gplace() == (300, 300))
g.write(o.ai + 0x14E * 29 + 0x116, b'\x00')
behind(); place(1, 400); s.trail = []; look(0.1)
check('... nor with no way of his known (a jump, a save loaded)', gplace() == (300, 300))
behind(); look(0.1); look(2.0); look(2.5)
check('no nearer in four seconds: the place put back on them, left to the game', gplace() == (300, 300)
      and any('its way left to the game' in l for l in logs))
g.write(G + 0x12, struct.pack('<2H', 300, 300)); look(1.0); look(5.0)
check('... for ten seconds', gplace() == (300, 300))
look(2.0); look(1.5); look(1.0); look(0.1)
check('... then again', gplace() == (326, 300))
behind(); place(63, 327); place(64, 327); place(65, 270); game(leg=(310, 300)); look(0.1); look(2.0); look(2.5)
check('one stuck far back, the others at his side: its place left near him, they are not sent back', gplace() == (326, 300)
      and any('its way left to the game' in l for l in logs[-1:]))
behind(); look(0.1); g.write(G + 0x9A, b'\x00'); look(4.5); look(0.1)
check('a pause of 4.5 seconds is no time spent stuck', gplace() == (326, 300))
check('the player: the one given (co-op), else the game\'s own', s.me() == 1 and strict.Strict(o, me=lambda: 7).me() == 7)
behind(); s.lead = False; look(0.1); s.lead = True
check('TN_STRICT_LEAD=0 (or TN_ROUTES=0): its place never moved', gplace() == (300, 300))
# ... and their own pace (squad_pace.py): the body of each one far behind, nobody else's, put back afterwards
import squad_pace as SP
def body(e, slot): g.write(o.master + 0x25 * e + 0x22, bytes([e])); g.write(SP.SLOTS + 4 * e, struct.pack('<I', slot))
drive = lambda: {i: o.u32(SP.BODIES + 0xA0 * i + 0x64) for i in range(96)}
raised = lambda: sorted(i for i, v in drive().items() if v == SP.RAISED)
for i in range(96): g.write(SP.BODIES + 0xA0 * i + 0x64, struct.pack('<I', SP.OWN))
for e, sl in ((1, 0), (63, 3), (64, 2), (65, 1), (9, 4)): body(e, sl)
g.write(SP.BODIES + 0xA0 * 40 + 0x64, struct.pack('<I', SP.RAISED))
s.pace = SP.Pace(g, o.master)
check('pace: a body left raised by a bridge stopped dead is put back at start', raised() == [])
behind(); look(0.1)
check('pace: the squadmates far behind him raised, nobody else', raised() == [1, 2, 3])
place(64, 324); look(0.1)
check('... kept until he is within 5 units', raised() == [1, 2, 3])
place(64, 326); look(0.1)
check('... then his own pace again', raised() == [1, 3])
g.write(o.ai + 0x14E * 28 + 0x116, b'\x01'); look(0.1)
check('... not while he climbs', raised() == [1])
g.write(o.ai + 0x14E * 28 + 0x116, b'\x00'); place(64, 300); look(0.1); body(63, 1); body(65, 3); body(64, 4); body(9, 2); look(0.1)
check('... the bodies packed anew by the game: no stranger left raised', raised() == [1, 3, 4])
body(64, 2); body(9, 4); look(0.1)
game(out=1); look(0.1)
check('... in a fight too when very far from him (15 units and more)', raised() == [1, 2, 3])
place(63, 319); place(65, 320); look(0.1)
check('... in a fight less far: their own pace', raised() == [2])
squad_at(300); game(out=0); look(0.1); game(st=4); s.want.clear(); look(0.1)
check('... not following him: their own pace', raised() == [])
game(st=8); look(0.1); had = raised(); s.tick(T[0], False, False)
check('... the mission over: their own pace', had == [1, 2, 3] and raised() == [])
look(0.1); had = raised(); s.pace.off()
check('... the bridge ends: their own pace', had == [1, 2, 3] and raised() == [])
g.write(SP.BODIES + 0xA0 * 3 + 0x64, struct.pack('<I', 0x9999)); look(0.1)
check('... a body that does not hold the game\'s own value is never written', drive()[3] == 0x9999 and raised() == [1, 2])
s.pace.off(); g.write(SP.BODIES + 0xA0 * 7 + 0x64, struct.pack('<I', SP.RAISED)); squad_at(326); look(0.1, 10)
check('... one raised in a save that is loaded: put back within a second', raised() == []); squad_at(300)
hum = s.human; s.pace.off(); s.human = lambda: 64; look(0.1)
check('... nor the squadmate a person plays', raised() == [1]); s.human = hum
s.pace.off(); behind(); look(0.1); had = raised()
give(MOVE, 0, 340.0, 300.0, typed=HOLD); look(0.1)
check('... an order to go elsewhere just given: their own pace at once', had == [1, 2] and raised() == [])
s.pace.off(); s.pace = None
s.want.clear(); s.leads.clear(); s.trail = []; game(st=1, fol=0, out=0); g.write(G + 0x120, b'\x00')
# squadmates left standing short of a point with the player far from it: the game's own order typed, not "follow me"
s.want.clear(); s.leaps.clear(); s.kick.clear(); s.stand.clear(); o.sent.clear()
g.write(G + 0x24, b'\x01'); place(1, 0, 0); squad_at(300)
give(MOVE, 0, 366.0, 300.0, typed=HOLD); game(st=4, out=1)
look(1.1, 14)
check('left standing, the player far from the point: "go to nav point" typed, never "follow me"',
      any(a[0] == MOVE for a in o.sent) and any('the player far from it' in l for l in logs)
      and not any('(366, 300): "follow me" for a moment' in l for l in logs))

# ---------------------------------------------------------------- without the order wheel (14/12/2026)
# The launcher's switches as the bridge reads them: strict orders with TN_STRICT_ORDERS=1 (the launcher always says
# 1 or 0), the wheel on or off; neither said (a bridge started by a prototype .bat or a tool): nothing of either
check('switches: strict orders on with the wheel off', strict.wanted({'TN_STRICT_ORDERS': '1'}) == (False, True)
      and strict.wanted({'TN_ORDER_WHEEL': '0', 'TN_STRICT_ORDERS': '1'}) == (False, True))
check('switches: the wheel and strict orders', strict.wanted({'TN_ORDER_WHEEL': '1', 'TN_STRICT_ORDERS': '1'}) == (True, True))
check('switches: not said (prototype .bat, the rig\'s tools): strict orders off, the wheel off', strict.wanted({}) == (False, False)
      and strict.wanted({'TN_ORDER_WHEEL': '1'}) == (True, False))
check('switches: strict orders off (the old way: no reader at all with the wheel off)',
      strict.wanted({'TN_STRICT_ORDERS': '0'}) == (False, False)
      and strict.wanted({'TN_ORDER_WHEEL': '1', 'TN_STRICT_ORDERS': '0'}) == (True, False))
# a game where no order of the wheel ever comes: only the game's own COMM panel and Alt keys (solo, or the co-op host)
for e_ in (63, 64, 65):
    g.write(o.ai + 0x14E * (28 + (e_ - 63)) + 6, bytes([14]))         # (the squad in one group again)
    g.write(o.pilots + 0x32 * (e_ - 62), struct.pack('<2H', 1, e_))
g.write(G + 7, b'\x01'); g.write(G + 0x24, b'\x01')
g.write(o.master + 0x25 * 9, b'\x01'); g.write(o.master + 0x25 * 9 + 0x21, b'\x05')
g.write(o.ai + 0x14E * 5 + 6, bytes([16])); GE = o.groups + 0x170 * 16
g.write(GE + 7, b'\x02'); game(GE, st=1, fol=9, hold=(10, 10))          # the enemy's group: entity 9, group 16
enemy = lambda: g.read(GE, 0x170)
was_enemy = enemy()
del o.sent[:], logs[:]
o.sent_n, o.sent_block = 0, None
s = strict.Strict(o, log=logs.append, quiet=0.0)                       # (a bridge with the wheel off: given() never)
place(1, 340); squad_at(350); game(st=1, fol=0, out=0)
look(1.1, 5)
check('no wheel, no order given yet: nothing written, nothing typed', state() == 1 and not s.want and not o.sent)
keys(0x0A, 7); game(st=4, hold=(310, 305)); look(); game(st=1); look()
check('no wheel: "stay at location" from the game\'s COMM panel kept in force', (state(), held()) == (4, (350, 300))
      and [kept(e) for e in (63, 64, 65)] == [(HOLD, (350, 300), True)] * 3 and not o.sent)
for _ in range(5):
    game(st=1, fol=1); look(1.1, 2)
check('... the game changing its mind again and again: held each time', (state(), held(), follows()) == (4, (350, 300), 0))
keys(0x07); game(st=4); look()
check('no wheel: a later order ("follow me", COMM panel) replaces it', (state(), follows()) == (8, 1)
      and [kept(e)[0] for e in (63, 64, 65)] == [FOLLOW] * 3)
game(st=1, fol=0); look()
check('... and is kept in force in its turn', (state(), follows()) == (8, 1))
alt(0x0A, 7); game(st=4); look(); game(st=1); look()
check('no wheel: an Alt key of the game ("stay at location") replaces it too', state() == 4
      and [kept(e)[0] for e in (63, 64, 65)] == [HOLD] * 3)
# "go to nav point" from the COMM panel, a far point: the straight way, then held there
s.want.clear(); s.leaps.clear(); squad_at(300); place(1, 300); far_group()
keys(0x0D, x=450, y=300); look(0.5)
look(1.1)
check('no wheel: "go to nav point" from the COMM panel, a far point: the straight way',
      gplace() == (340, 300) and dest() == (450, 300) and any('straight way to (450, 300)' in l for l in logs))
squad_at(449); look()
check('... arrived: held there', (state(), held()) == (4, (450, 300)) and not o.sent)
game(st=1); look()
check('... and kept there', (state(), held()) == (4, (450, 300)))
check('no wheel: the enemy\'s group never touched', enemy() == was_enemy)

# ---------------------------------------------------------------- the bridge's gating, read in its source (never run)
# live_bridge.py: the orders reader made for the wheel or strict orders, Strict for strict orders alone, and the
# wheel's parts (its 'O' packets, its status, the map's orders) only with the wheel; co-op's keep_apart types with
# that same reader when there is one (its keys then counted in sent_n, never taken for the player's)
import ast
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
tree = ast.parse(src)
up = {}
for nd in ast.walk(tree):
    for ch in ast.iter_child_nodes(nd):
        up[ch] = nd


def guard(nd):
    """the test of the innermost if around nd, as source text (None: no if around it)"""
    while nd in up:
        p = up[nd]
        if isinstance(p, ast.If) and nd is not p.test:
            return ast.unparse(p.test)
        nd = p
    return None


def calls(name):
    return [nd for nd in ast.walk(tree) if isinstance(nd, ast.Call) and ast.unparse(nd.func) == name]


sets = [nd for nd in ast.walk(tree) if isinstance(nd, ast.Assign) and ast.unparse(nd.targets[0]).strip('()') == 'ROUE, STRICT_ON']
check('bridge: the switches read with strict.wanted (only with --play)', len(sets) == 1
      and ast.unparse(sets[0].value) == 'strict_orders.wanted(os.environ) if PLAY else (False, False)')
check('bridge: the orders reader made for the wheel or strict orders',
      any(guard(c) == 'ROUE or STRICT_ON' for c in calls('orders.Orders')))
check('bridge: Strict made only with strict orders and the reader',
      [guard(c) for c in calls('strict_orders.Strict')] == ['ordres is not None and STRICT_ON'])
packet = [nd for nd in ast.walk(tree) if isinstance(nd, ast.If) and "pk[:1] == b'O'" in ast.unparse(nd.test)]
check('bridge: the wheel\'s \'O\' packets only with the wheel', len(packet) == 1 and 'ROUE' in ast.unparse(packet[0].test).split(' and '))
check('bridge: the wheel\'s status only with the wheel', calls('ordres.status')
      and all((guard(c) or '').startswith('ROUE and ') for c in calls('ordres.status')))
check('bridge: the map\'s orders only with the wheel', calls('carte_ordres')
      and all((guard(c) or '').startswith('ROUE and ') for c in calls('carte_ordres')))
apart = calls('coop_squad.keep_apart')
check('bridge: co-op\'s keep_apart types with the same reader when there is one (its keys counted)', len(apart) == 1
      and isinstance(apart[0].args[1], ast.Lambda) and isinstance(apart[0].args[1].body, ast.BoolOp)
      and isinstance(apart[0].args[1].body.op, ast.Or) and ast.unparse(apart[0].args[1].body.values[0]) == 'ordres')
print('strict orders: %d checks passed' % n[0])

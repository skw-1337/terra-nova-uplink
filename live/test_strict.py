# Checks of strict.py against a stand-in for the game's memory: what it writes in a squad's AI group when the game
# changes its mind, what it types, and what it never touches.   python live/test_strict.py   (exit 0 = all passed)
import os
import struct
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import strict
from orders import ATTACK, MOVE, COVER, RETREAT, FOLLOW, HOLD, FORM


class Mem:
    def __init__(self): self.b = bytearray(0x800000)
    def read(self, a, n): return bytes(self.b[a:a + n])
    def write(self, a, d): self.b[a:a + len(d)] = d


g = Mem()


class Game:                                   # what strict.py uses of orders.Orders
    ok = True
    typing = False
    busy = threading.Lock()
    groups, ai, master, pid, order = 0x380000, 0x390000, 0x100000, 0x200000, 0x389BC0
    g = g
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


def own(code, par=0, x=0, y=0):               # the player's own COMM keys: the game's order block
    g.write(o.order, struct.pack('<7H', code, 0x200, 0, 0, x, y, par))


def game(a=G, st=None, out=None, hold=None, fol=None, leg=None):
    if st is not None: g.write(a + 0xCB, bytes([st]))
    if out is not None: g.write(a + 0x90, bytes([out]))
    if hold is not None: g.write(a + 0xDA, struct.pack('<2H', *hold))
    if fol is not None: g.write(a + 0xA9, struct.pack('<H', fol))
    if leg is not None: g.write(a + 0x91, struct.pack('<2H', *leg))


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
give(MOVE, 0, 360.0, 300.0, typed=HOLD); game(st=4, out=1)
look(1.1, 10)
check('left standing: nothing in the order\'s first 12 s', (state(), held()) == (4, (360, 300)) and not logs[-1:] == ['x'] and not any('short of the point (360, 300)' in l for l in logs))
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
squad_at(300); game(st=1, out=0, hold=(2, 2))
own(0x0D, 0, 350, 300); look(); look()
check('own keys, go to nav point at rest: the game\'s way', (state(), held()) == (1, (2, 2)))
squad_at(350); look()
check('... arrived: held', (state(), held()) == (4, (350, 300)))
# stay at location = code 0x0A, parameter 7: held where the squad stands (its middle), not the game's own point
place(63, 352, 326); place(64, 354, 324); place(65, 356, 322)
own(0x0A, 7); game(st=4, hold=(310, 305)); look(); game(st=1); look()
check('own keys, hold position: held where the squad stands', (state(), held()) == (4, (354, 324)) and not o.sent)
# an order strict.py leaves to the game (take cover): nothing more is held
own(0x0A, 4); look(); game(st=1); look()
check('take cover: the game\'s own way', state() == 1 and not s.want)

# ---------------------------------------------------------------- hold position (the wheel)
place(63, 340); place(64, 344); place(65, 342, 303)
game(st=4, hold=(300, 300)); give(HOLD); look()
check('hold position: held where the squad stands', (state(), held()) == (4, (342, 301)))
place(63, 300); game(out=1); look(1.1, 40)
check('... one of them far from it: nothing typed', not o.sent and held() == (342, 301))
# ... for one squadmate (the game has given him a group of his own): where he stands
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
own(0x13, 0, 9); give(ATTACK); game(st=1); look()
check('attack: left to the game while the target lives', state() == 1)
g.write(o.master + 0x25 * 9, b'\x00'); look(); look()
check('target down: back to the point', (state(), held()) == (4, (352, 301)) and not o.sent)
# ... but a target with no AI of its own (a building locked with the game's keys): the game's own way, nothing kept
g.write(o.master + 0x25 * 12, b'\x01')
own(0x13, 0, 12); look(); game(st=1); look(); look()
check('attack on a building: left to the game, nothing comes back', state() == 1 and not s.want)
g.write(o.master + 0x25 * 9, b'\x01')

# ---------------------------------------------------------------- what is never touched
give(FOLLOW); g.write(G + 7, b'\x02'); game(st=1); look()
check('an enemy group is never touched', state() == 1)
T[0] += 1.1; s.tick(T[0], False, True)
check('forgotten out of the mission', not s.want)
g.write(G + 7, b'\x01'); give(HOLD); g.write(o.master + 0x25 * 65, b'\x00'); game(st=4); look()
check('a squadmate gone is dropped', 65 not in s.want and 63 in s.want)
g.write(o.master + 0x25 * 65, b'\x01')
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
# a save loaded, the mission begun again (the bridge sees the game's clock go back): what was kept is dropped
give(FOLLOW); s.back(); game(st=1); look()
check('the clock of the game went back: the orders kept are dropped', state() == 1 and not s.want and any('went back' in l for l in logs))
print('strict orders: %d checks passed' % n[0])

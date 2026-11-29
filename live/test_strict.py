# Checks of strict.py against a stand-in for the game's memory: what it writes in a squad's AI group when the game
# changes its mind, and what it never touches.   python live/test_strict.py   (exit 0 = all passed)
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
    def send(self, *a): self.sent.append(a[:6])


o = Game()
g.write(o.pid + 2, struct.pack('<H', 1))                               # the player: entity 1
for k, e in enumerate((63, 64, 65)):                                   # three squadmates, AI records 28-30, group 14
    g.write(o.master + 0x25 * e, b'\x01')
    g.write(o.master + 0x25 * e + 0x21, bytes([28 + k]))
    g.write(o.ai + 0x14E * (28 + k) + 6, bytes([14]))
    g.write(o.master + 0x25 * e + 0xF, struct.pack('<2i', 300 << 16, 300 << 16))
G = o.groups + 0x170 * 14
PATH = 0x400000
g.write(G + 7, b'\x01')                                                # on the player's side
g.write(G + 0x95, struct.pack('<I', PATH))
g.write(o.master + 0x25 * 9, b'\x01')                                  # an enemy: entity 9
g.write(o.master + 0x25 * 9 + 0x21, b'\x05')
logs = []
s = strict.Strict(o, log=logs.append)
state = lambda: g.b[G + 0xCB]
follows = lambda: o.u16(G + 0xA9)
dest = lambda: struct.unpack('<2H', g.read(G + 0x91, 4))
held = lambda: struct.unpack('<2H', g.read(G + 0xDA, 4))
t = time.time()
n = [0]


def check(what, ok):
    n[0] += 1
    if not ok:
        print('FAILED:', what, '| state %d, follows %d, goes to %s, holds %s' % (state(), follows(), dest(), held()))
        sys.exit(1)


# follow me: the game puts the group in state 1
g.write(G + 0xCB, b'\x08'); g.write(G + 0xA9, struct.pack('<H', 1)); s.given(FOLLOW, 0)
g.write(G + 0xCB, b'\x01'); s.tick(t, True, True)
check('follow me is put back', (state(), follows()) == (8, 1))
# move there with no fight on: the game's own state for it (1) is left, only the destination is watched
s.given(MOVE, 0, 354.0, 324.0)
g.write(G + 0xCB, b'\x01'); g.write(G + 0xA9, bytes(2)); g.write(G + 0x91, struct.pack('<2H', 354, 324)); s.tick(t, True, True)
check('move there out of a fight: the game\'s state is left', (state(), dest()) == (1, (354, 324)) and g.b[PATH] == 0)
# ... in a fight the game ends the move on the way
g.write(G + 0x90, b'\x01')
g.write(G + 0xCB, b'\x01'); g.write(G + 0x91, struct.pack('<2H', 337, 311)); s.tick(t, True, True)
check('move there is put back', (state(), follows(), dest()) == (5, 0, (354, 324)))
check('... with its path taken up again', g.b[PATH] == 1 and g.read(PATH + 1, 4) == struct.pack('<2H', 354, 324))
# no nearer to the point for 4 seconds: the order is given again with the game's keys, once
s.tick(t + 3.0, True, True)
check('not given again before 4 s', not o.sent)
s.tick(t + 4.5, True, True); s.tick(t + 5.0, True, True)
check('given again after 4 s without getting nearer', o.sent == [(MOVE, 0, 2, 0, 354.0, 324.0)])
# paused, in a menu, an order being typed: nothing is written
g.write(G + 0xCB, b'\x01'); s.tick(t, True, False)
check('nothing while the game is paused', state() == 1)
o.typing = True; s.tick(t, True, True); o.typing = False
check('nothing while an order is being typed', state() == 1)
# two of the three arrive: they are told to stay at the point
for e in (63, 64):
    g.write(o.master + 0x25 * e + 0xF, struct.pack('<2i', 353 << 16, 325 << 16))
s.tick(t, True, True); s.tick(t, True, True)
check('arrived: stay at the point', state() == 4 and held() == (354, 324))
# attack my target: free while it lives, then the order before
g.write(o.order, struct.pack('<7H', 0x13, 0x200, 0, 0, 9, 0, 0)); s.given(ATTACK, 0)
g.write(G + 0xCB, b'\x01'); s.tick(t, True, True)
check('attack: left to the game while the target lives', state() == 1)
g.write(o.master + 0x25 * 9, b'\x00'); s.tick(t, True, True); s.tick(t, True, True)
check('target down: back to the point', state() == 4 and held() == (354, 324))
# ... but a target with no AI of its own (a building locked with the game's keys): the game's own way, nothing kept
g.write(o.master + 0x25 * 12, b'\x01')
g.write(o.order, struct.pack('<7H', 0x13, 0x200, 0, 0, 12, 0, 0)); s.tick(t, True, True)
g.write(G + 0xCB, b'\x01'); s.tick(t, True, True); s.tick(t, True, True)
check('attack on a building: left to the game, nothing comes back', state() == 1 and not s.want)
# the player's own keys (the game's order block): stay at location = code 0x0A, parameter 7
g.write(o.order, struct.pack('<7H', 0x0A, 0x200, 0, 0, 0, 0, 7)); g.write(G + 0xCB, b'\x04'); g.write(G + 0xDA, struct.pack('<2H', 310, 305))
s.tick(t, True, True); g.write(G + 0xCB, b'\x01'); s.tick(t, True, True)
check('own keys: the game\'s held point is kept', state() == 4 and held() == (310, 305))
# an order strict.py leaves to the game (take cover): nothing more is held
g.write(o.order, struct.pack('<7H', 0x0A, 0x200, 0, 0, 0, 0, 4)); s.tick(t, True, True)
g.write(G + 0xCB, b'\x01'); s.tick(t, True, True)
check('take cover: the game\'s own way', state() == 1 and not s.want)
# a group that is not on the player's side is never written; out of the mission all is forgotten
s.given(FOLLOW, 0); g.write(G + 7, b'\x02'); g.write(G + 0xCB, b'\x01'); s.tick(t, True, True)
check('an enemy group is never touched', state() == 1)
s.tick(t, False, True)
check('forgotten out of the mission', not s.want)
# a squadmate who is gone is dropped
g.write(G + 7, b'\x01'); s.given(HOLD, 0); g.write(o.master + 0x25 * 65, b'\x00'); g.write(G + 0xCB, b'\x04'); s.tick(t, True, True)
check('a squadmate gone is dropped', 65 not in s.want and 63 in s.want)
# a squadmate gone astray while the squad follows the player: 3 seconds far and not coming, and his order is given to
# him again, once
T = [t + 20.0]


def look(dt=1.2, times=1):
    for _ in range(times):
        T[0] += dt
        s.tick(T[0], True, True)


def place(e, x, y=300):
    g.write(o.master + 0x25 * e + 0xF, struct.pack('<2i', int(x * 65536), y << 16))


g.write(o.master + 0x25 * 65, b'\x01')
place(1, 300)                                                                      # the player
place(63, 340); place(64, 302); place(65, 298)                                     # the first 40 units away
del o.sent[:]
s.given(FOLLOW, 0); g.write(G + 0xCB, b'\x08'); g.write(G + 0xA9, struct.pack('<H', 1))
look(0.0); look(1.2, 3)
check('astray: not recalled before 3 s', not o.sent)
look()
check('astray: follow me given again to him alone', o.sent == [(FOLLOW, 1, 0, 0, 0.0, 0.0)])
look(1.2, 12)
check('astray: called back once only', len(o.sent) == 1)
# ... one who trails behind but is coming (the player ran off) is not astray; he is once he stops on the way
del o.sent[:]
place(63, 302); place(64, 340)
s.given(FOLLOW, 0)
look(0.0)
for i in range(8):
    place(64, 340 - 1.2 * (i + 1)); look()
check('trailing but coming: not called back', not o.sent)
look(1.2, 5)
check('... stopped on the way: called back', o.sent == [(FOLLOW, 2, 0, 0, 0.0, 0.0)])
# ... and one gone from the point the squad holds: sent back to it, he alone
del o.sent[:]
place(63, 340); place(64, 302)
g.write(o.order, struct.pack('<7H', 0x0A, 0x200, 0, 0, 0, 0, 7)); g.write(G + 0xCB, b'\x04'); g.write(G + 0xDA, struct.pack('<2H', 300, 300))
look(0.0); look(1.2, 4)
check('astray from a held point: sent back to it', o.sent == [(MOVE, 1, 2, 0, 300.0, 300.0)] and s.want[63][0] == MOVE and s.want[64][0] == HOLD)
# a point they cannot reach: the order given again twice, then they stay where the nearest of them is
del o.sent[:]
s.given(MOVE, 0, 350.0, 300.0)
look(0.0); look(1.5, 3)
check('no way to the point: given again after 4 s', o.sent == [(MOVE, 0, 2, 0, 350.0, 300.0)])
look(1.5, 6)
check('... and once more', len(o.sent) == 2)
look(1.5, 8)
check('... then they stay where the nearest is, no order more', len(o.sent) == 2 and state() == 4 and held() == (340, 300) and s.want[64][0] == HOLD)
# a move kept before an attack starts afresh once the target is down (not "no way there" at once)
del o.sent[:]
g.write(o.master + 0x25 * 9, b'\x01')
s.given(MOVE, 0, 350.0, 300.0); look(0.0); look(1.5, 9)
g.write(o.order, struct.pack('<7H', 0x13, 0x200, 0, 0, 9, 0, 0)); s.given(ATTACK, 0); look()
g.write(o.master + 0x25 * 9, b'\x00'); look(); look()
check('move there back after an attack: on its way again', s.want[63][0] == MOVE and s.want[63][6] == 0 and state() == 5)
g.write(o.master + 0x25 * 9, b'\x01')
# co-op: the squadmate the guest plays is left out (no order kept for him, never called back)
del o.sent[:]
s.human = lambda: 63
s.given(FOLLOW, 0); g.write(G + 0xCB, b'\x08'); g.write(G + 0xA9, struct.pack('<H', 1))
look(0.0); look(1.2, 8)
check('co-op: the squadmate the guest plays is never held nor called back', 63 not in s.want and 64 in s.want and not o.sent)
s.given(HOLD, 1)
check('... an order for him alone keeps nothing', 63 not in s.want)
s.human = lambda: 0
# a save loaded, the mission begun again (the bridge sees the game's clock go back): what was kept is dropped
s.given(FOLLOW, 0); s.back(); g.write(G + 0xCB, b'\x01'); look()
check('the clock of the game went back: the orders kept are dropped', state() == 1 and not s.want and any('went back' in l for l in logs))
print('strict orders: %d checks passed' % n[0])

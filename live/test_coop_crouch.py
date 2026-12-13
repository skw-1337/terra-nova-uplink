# Offline check of coop_crouch.py (no game, no port): the co-op guest's Crouch key on a fake suit record, the toggle
# as it was and TN_COOP_CROUCH_HOLD's held crouch (press down, let go up, walking up then down again after
# HOLD_AGAIN still, a destroyed suit left standing, his window's focus loss = a release, another suit, he left).
# python live/test_coop_crouch.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_crouch')
import coop_crouch as cc
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

MASTER, REC1, REC2 = 0x100000, 0x200000, 0x201000


class Mem:
    def __init__(self):
        self.m = bytearray(0x300000)

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.m[a:a + len(b)] = b


class Guest:
    """what GuestCrouch reads of coop_guest.CoopGuest: his suit, its record, its armour, near the ground"""
    def __init__(self):
        self.g, self.master, self.gid = Mem(), MASTER, 26
        self.recs, self.arm = {26: REC1, 27: REC2}, {26: 100, 27: 100}
        for e, r in self.recs.items():
            self.g.write(MASTER + 0x25 * e, b'\x01\x01')
            self.g.write(r + cc.FACTOR, struct.pack('<i', 0xE666))
            self.g.write(r + cc.LEAN, struct.pack('<H', 0x333))

    def suit(self, e):
        return self.recs[e]

    def armour(self, e):
        return self.arm[e]

    def near_ground(self, e):
        return True


class Clock:
    def __init__(self):
        self.t = 1000.0

    def time(self):
        return self.t


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(('ok   ' if ok else 'FAIL ') + what)
        fails += 0 if ok else 1

    clock = Clock()
    cc.time = clock                                        # (the module's time: this test's clock)
    said = []
    say = lambda s, flush=False: said.append(s)

    def fresh():
        gu = Guest()
        return gu, cc.GuestCrouch(gu, say)

    post = lambda gu, e=26: gu.g.read(gu.recs[e] + cc.POSTURE, 1)[0]
    factor = lambda gu, e=26: struct.unpack('<i', gu.g.read(gu.recs[e] + cc.FACTOR, 4))[0]

    def turn(cr, moving, dt):
        """the bridge's turns for dt seconds, 20 a second"""
        for _ in range(int(round(dt * 20))):
            clock.t += 0.05
            cr.tick(moving)

    # ---- the toggle (TN_COOP_CROUCH_HOLD unset): as before
    cc.HOLD = False
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    check(post(gu) == 1 and factor(gu) == cc.CROUCH_FACTOR, 'toggle: a press crouches')
    cr.key(cc.KEY, False, True)
    check(post(gu) == 1, 'toggle: its release leaves him down')
    cr.key(cc.KEY, True, True)
    cr.key(cc.KEY, False, True)
    check(post(gu) == 0 and factor(gu) == 0xE666, 'toggle: a second press stands him up, the factor back')
    check(cr.key(0x1D, True, True) is False and post(gu) == 0, 'toggle: another key is not his Crouch')

    # ---- held (TN_COOP_CROUCH_HOLD=1)
    cc.HOLD = True
    gu, cr = fresh()
    check(cr.key(cc.KEY, True, True) is True and post(gu) == 1 and factor(gu) == cc.CROUCH_FACTOR, 'hold: pressed -> crouched')
    cr.key(cc.KEY, True, True)
    check(post(gu) == 1, 'hold: a second press (a repeat) does nothing')
    turn(cr, False, 1.0)
    check(post(gu) == 1, 'hold: held still for 1 s, he stays down')
    cr.key(cc.KEY, False, True)
    check(post(gu) == 0 and factor(gu) == 0xE666, 'hold: let go -> standing, the factor back')
    cr.key(cc.KEY, False, True)
    check(post(gu) == 0, 'hold: a second release does nothing')

    # walking with it held: up at once, down again after HOLD_AGAIN still, not before
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    turn(cr, True, 0.05)
    check(post(gu) == 0, 'hold: walking with it held stands him up (as the game does)')
    turn(cr, True, 1.0)
    check(post(gu) == 0, '... and he stays up while he walks')
    turn(cr, False, 0.2)
    check(post(gu) == 0, '... still for 0.2 s: still up')
    turn(cr, False, 0.15)
    check(post(gu) == 1, '... still for 0.35 s: down again (key still held)')
    cr.key(cc.KEY, False, True)
    check(post(gu) == 0, '... let go: up')
    turn(cr, False, 1.0)
    check(post(gu) == 0, '... let go and still: stays up')

    # let go while he walks (stood up by the walk): nothing to undo, no crouch after
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    turn(cr, True, 0.5)
    cr.key(cc.KEY, False, True)
    turn(cr, False, 1.0)
    check(post(gu) == 0, 'hold: let go while walking, then still: standing')

    # destroyed suit: not put down again
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    turn(cr, True, 0.2)
    gu.arm[26] = 0
    turn(cr, False, 1.0)
    check(post(gu) == 0, 'hold: armour 0, he stopped with it held: not crouched again')

    # already crouched by something else (posture 1 before his press): his release leaves it as it was
    gu, cr = fresh()
    gu.g.write(REC1 + cc.POSTURE, b'\x01')
    cr.key(cc.KEY, True, True)
    cr.key(cc.KEY, False, True)
    check(post(gu) == 1, 'hold: pressed while already down (not put by this hold): its release leaves him down')

    # no suit of his when pressed: nothing, and its release nothing either
    gu, cr = fresh()
    cr.key(cc.KEY, True, False)
    turn(cr, False, 1.0)
    check(post(gu) == 0 and not cr.hold, 'hold: pressed while not active: nothing held')
    gu.gid = 0
    cr.key(cc.KEY, True, True)
    check(not cr.hold, 'hold: pressed with no suit: nothing held')

    # another suit taken with it held (take: drop): the first stands up, the new one is not put down; release ok
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    gu.gid = 27
    cr.drop()
    check(post(gu, 26) == 0, 'hold: another suit taken: the first one stands up again (drop)')
    turn(cr, False, 1.0)
    check(post(gu, 27) == 0, '... the new suit is not crouched by the key still held')
    cr.key(cc.KEY, False, True)
    check(post(gu, 27) == 0 and not cr.hold, '... its release: nothing, nothing held')

    # he left ('X': let_go sets hold False, then drop): standing, and no crouch after
    gu, cr = fresh()
    cr.key(cc.KEY, True, True)
    cr.hold = False
    cr.drop()
    turn(cr, False, 1.0)
    check(post(gu) == 0 and not cr.hold, 'hold: he left with it held: standing, nothing held')

    # TN_COOP_CROUCH=0: nothing
    cc.ON = False
    gu, cr = fresh()
    check(cr.key(cc.KEY, True, True) is False and post(gu) == 0, 'TN_COOP_CROUCH=0: his key does nothing')
    cc.ON, cc.HOLD = True, False
    print('%d failure(s)' % fails)
    return fails


if __name__ == '__main__':
    sys.exit(1 if main() else 0)

# Offline check of coop_own_sound.py (no game, no port): his own sounds on voices 20-22. A jets copy (1940, one about
# every 0.5 s while Space is held) never takes the voice of a hit or a weapon key's sound that may still play while
# another voice can make room; with nothing else, the copies take turns as before.   python live/test_coop_own_voices.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402
test_guard.sandbox('coop_own_voices')
import coop_own_sound as cos
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Clock:
    t = 1000.0


cos.time.time = lambda: Clock.t
o = cos.OwnSounds(None)


def at(t, *sounds):
    Clock.t = 1000.0 + t
    o.queue += list(sounds)
    return [(struct.unpack_from('<BH', p, 1)) for p in o.packets()]


# a hold alone: the copies take turns on 20, 21, 22
got = [at(0.5 * i, 1940)[0][0] for i in range(6)]
check(got == [20, 21, 22, 20, 21, 22], 'hold alone: 1940 on 20, 21, 22 in turn (%s)' % got)
check(o.n == 6, 'six sent (%d)' % o.n)

# a hit (2000, 1.07 s) just before a hold: the next copies never take its voice while it plays
o = cos.OwnSounds(None)
hit = at(0.06, (2000, 0, 120, 64))[0][0]
jets = [(t, at(t, 1940)[0][0]) for t in (0.33, 0.8, 1.3, 1.8, 2.3)]
cut = [t for t, v in jets if v == hit and t - 0.06 < 1.07]
check(not cut, 'hit on voice %d at 0.06 s, 1940 at %s: never on its voice before it ends (%s)' % (hit, jets, cut))

# the 2nd weapon's selection (2023 0.67 s + 1994 1.34 s) in a hold: neither cut by a copy
o = cos.OwnSounds(None)
v0 = at(0.0, 1940)[0][0]
sel = at(0.45, 2023, 1994)
jets = [(t, at(t, 1940)[0][0]) for t in (0.8, 1.3, 1.8, 2.3)]
ends = {sel[0][0]: 0.45 + 0.67, sel[1][0]: 0.45 + 1.34}
cut = [(t, v) for t, v in jets if v in ends and t < ends[v]]
check(len({p[0] for p in sel}) == 2 and not cut, 'weapon key at 0.45 s on %s, 1940 at %s: none cut (%s)' % (sel, jets, cut))

# three long sounds at once and a copy: the oldest is taken (nothing better), the packet still goes
o = cos.OwnSounds(None)
three = at(0.0, 1994, 1994, 1994)
one = at(0.2, 1940)
check(sorted(p[0] for p in three) == [20, 21, 22] and one and one[0][0] in (20, 21, 22), 'all three busy: the copy still sent (%s, %s)' % (three, one))

# his shots keep their own voice 23
o = cos.OwnSounds(None)
o.shot_now(2053)
check(at(0.0, 1940) == [(20, 1940), (23, 2053)], 'a shot on 23, the copy on 20')

print('all ok' if not fails else '%d failure(s)' % fails)
sys.exit(1 if fails else 0)

# Offline check of the end of the co-op guest's laser sound (coop_guest.py laser_off / sounds; no game, no port): with
# TN+ coop's sound piece his laser (the squadmates' 2059 on his suit's voice, 2046 on his window) is held looping while
# he fires and stopped once he lets go, also when the last held look did not see it looping (a new shot on another
# voice / sample, started after it); not a 2059 of his long after he fired. His window's loop ends ('E') as soon as
# the bridge stops holding it, once; the voice ended, an 'A' goes in the next update (an 'E' lost online). Leaving his
# suit (take 0, before any early return of the step) stops it. A single tap and the host's own sounds as before. A shot
# not started yet (pos 0) is tried again, not logged as stopped, its passes left set to one; the next suit's AI shot is
# not his. Held, one look that misses his loop does not cut nor restart it on his window, a game loop whose 'once'
# flips is not cut either: only his stopped laser (its voice and sound) is.
# python live/test_coop_laser_end.py   (numpy for coop_guest: not with python -I)
import io, os, struct, sys, time as real_time
from contextlib import redirect_stdout
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_laser_end')
import coop_own_sound as osd
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Clock:                                             # coop_guest's time, moved by the test
    t = 1000.0

    def time(self):
        return Clock.t

    def __getattr__(self, name):
        return getattr(real_time, name)


cg.time = Clock()


class Mem:
    def __init__(self):
        self.m = bytearray(0x500000)
        self.writes = []

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.writes.append((a, bytes(b)))
        self.m[a:a + len(b)] = b

    def put(self, a, b):
        self.m[a:a + len(b)] = b


class Sock:
    def __init__(self):
        self.pk = []

    def sendto(self, pk, to):
        self.pk.append(pk)


class Stub:
    def __getattr__(self, name):
        return lambda *a, **k: [] if name in ('packets', 'voices', 'tick') else None


SUIT, SAMPLE0, GID = 0x310000, 0x200000, 26


def sample(g, drv, status=4, length=40000, pos=5000, loops=1):
    p = SAMPLE0 + 0x100 * drv
    g.put(cg.SAMPLES + 4 * drv, struct.pack('<i', p))
    for o, val in ((4, status), (0x10, length), (0x18, pos), (0x30, loops)):
        g.put(p + o, struct.pack('<i', val))


def voice(g, k, drv, sound=2059, ent=GID, once=1, kind=2):
    v = cg.VOICES + cg.VOICE_N * k
    g.put(v, struct.pack('<b', drv) + struct.pack('<I', kind))
    g.put(v + 0x17, bytes([once]) + struct.pack('<HH', sound, ent))


def free(g, k):
    g.put(cg.VOICES + cg.VOICE_N * k, b'\xff')


def pos_of(g, drv):
    return struct.unpack('<i', g.read(SAMPLE0 + 0x100 * drv + 0x18, 4))[0]


def setup():
    g = Mem()
    g.put(cg.VOICE_MAX, bytes([16]))
    for k in range(16):
        free(g, k)
    g.put(osd.W_SOUNDS + osd.W_REC * 4, struct.pack('<2H', 1987, 2046))   # (the laser: the player's 2046)
    g.put(cg.SND_PIECE, b'\xe8')                         # (TN+ coop's sound piece)
    g.put(SUIT + cg.SOUND, struct.pack('<i', -1))
    gu = cg.Guest.__new__(cg.Guest)
    gu.g, gu.gid, gu.talkers, gu.line_cut, gu.private_said = g, GID, None, None, set()
    gu.s, gu.snd_piece, gu.squad, gu.master, gu.nent = Sock(), None, [], 0x300000, 300
    gu.voices, gu.voice_said, gu.raw_voices, gu.looped, gu.voices_t, gu.remote = {}, {}, {}, None, Clock.t, False
    gu.state, gu.step_ground, gu.line_kept, gu.fired_t, gu.laser_said = cg.OK, 0, {}, 0.0, None
    gu.laser_t, gu.laser_end = 0.0, None
    gu.world_snd, gu.own_snd, gu.tgt, gu.voice = Stub(), osd.OwnSounds(g), Stub(), Stub()
    gu.run, gu.crouch, gu.task, gu.tag = Stub(), Stub(), Stub(), Stub()
    gu.suit = lambda e: SUIT
    gu.own_steps = lambda me: []
    return g, gu


def his_voice(g, k):
    g.put(SUIT + cg.SOUND, struct.pack('<i', k))


def update(gu, firing=None, dt=0.05, a_due=False):
    """one bridge update: sounds(), then the step's laser_off (firing None: not driving his suit, as the early return).
    Its 'S' (voice, sound, once), 'E' and 'A' records; and what it printed"""
    Clock.t += dt
    if not a_due and gu.voices_t:
        gu.voices_t = Clock.t                            # (the twice-a-second 'A' not due: only the one asked for)
    gu.s.pk.clear()
    out = io.StringIO()
    with redirect_stdout(out):
        gu.sounds(0)
        if firing is not None:
            gu.laser_off(gu.gid, firing)
    rec = {'S': [], 'E': [], 'A': None, 'log': out.getvalue()}
    for pk in gu.s.pk:
        p = 5
        for _ in range(pk[4]):
            if pk[p] == 0x45:
                rec['E'].append(pk[p + 1])
                p += 2
            elif pk[p] == 0x41:
                rec['A'] = {pk[p + 2 + 3 * i]: struct.unpack_from('<H', pk, p + 3 + 3 * i)[0] for i in range(pk[p + 1])}
                p += 2 + 3 * pk[p + 1]
            else:
                k, snd = struct.unpack_from('<BH', pk, p + 1)
                rec['S'].append((k, snd, pk[p + 5]))
                p += 21
    return rec


def hold(g, gu, k=3, drv=2, n=4):
    """he fires: his laser on voice k (driver sample drv) held looping for n updates"""
    his_voice(g, k)
    voice(g, k, drv)
    sample(g, drv)
    recs = [update(gu, True) for _ in range(n)]
    return recs


# 1. the usual hold and release: stopped after the 0.12 s grace, his window's loop ended at once, then the voice's
#    end and an 'A' next update
g, gu = setup()
r = hold(g, gu)
check(gu.looped == (3, 2), 'held: looped (voice 3, sample 2): %s' % (gu.looped,))
check((3, 2046, 1) in r[0]['S'] and (3, 2046, 0) in r[1]['S'], 'held: his window gets 2046, then looping (%s %s)'
      % (r[0]['S'], r[1]['S']))
r = update(gu, False, dt=0.2)
check(pos_of(g, 2) == 40000 - 1024 and 'laser sound stopped (voice 3, sample 2' in r['log'] and 'not seen' not in r['log'],
      'released: its sample at its end, logged (%s)' % r['log'].strip())
check(r['E'] == [3], "released: his window's loop ended in that update ('E' once): %s" % r['E'])
g.writes.clear()
r = update(gu, False)
check(not g.writes and not r['E'] and 'stopped' not in r['log'], 'and not again: nothing written, no second end')
free(g, 3)
r = update(gu, False)
check(r['E'] == [3] and r['A'] is None, "the host's voice ended: 'E' (%s), no 'A' in that packet" % r['E'])
r = update(gu, False)
check(r['A'] == {}, "next update: 'A' at once, without voice 3 (%s)" % r['A'])
r = update(gu, False)
check(r['A'] is None, "then the 'A' twice a second as before")

# 2. released while the last held look did not see it looping: the sample ran past its end (status 2), the next shot
#    started on voice 5 / sample 6 after that look: stopped all the same (before: left ringing, ~1.3 s)
g, gu = setup()
hold(g, gu)
sample(g, 2, status=2)                                   # (ran out before it was put back to its start)
update(gu, True)
check(gu.looped is None, 'held, its sample ran out: looped dropped')
free(g, 3)
gu.laser_off(GID, True)                                  # (his last held look: no voice)
his_voice(g, 5)
voice(g, 5, 6)                                           # (his next shot, after that look)
sample(g, 6, pos=3000)
r = update(gu, False, dt=0.2)
check(pos_of(g, 6) == 40000 - 1024 and 'not seen held' in r['log'],
      'released, looped stale: stopped too (pos %d, %s)' % (pos_of(g, 6), r['log'].strip()))

# 3. a 2059 of his long after he fired (> 0.5 s): left to its end, logged once
g, gu = setup()
hold(g, gu)
update(gu, False, dt=0.2)                                # (stopped)
free(g, 3)
update(gu, False)
Clock.t += 2.0
voice(g, 5, 6)
his_voice(g, 5)
sample(g, 6, pos=3000)
g.writes.clear()
r = update(gu, False)
r2 = update(gu, False)
check(not g.writes and 'left to its end' in r['log'] and 'left' not in r2['log'],
      'not fired lately: left alone, logged once (%s)' % r['log'].strip())

# 4. a single tap: one update firing, the sound seen after it, stopped on release as a hold
g, gu = setup()
his_voice(g, 3)
update(gu, True)                                         # (the tap: no sound yet)
voice(g, 3, 2)
sample(g, 2)
r = update(gu, False)                                    # (within the grace: held, looped)
check(gu.looped == (3, 2) and (3, 2046, 0) in r['S'], 'tap: held within the grace, looping on his window')
r = update(gu, False, dt=0.2)
check(pos_of(g, 2) == 40000 - 1024 and r['E'] == [3], 'tap: stopped and ended on his window (%s)' % r['E'])

# 5. held, one look where his sample is not at status 4 (looped dropped for that update): his window's loop neither
#    ended nor started again (before: 'E' then 'S', a cut mid-burst)
g, gu = setup()
hold(g, gu)
sample(g, 2, status=2)
r = update(gu, True)
sample(g, 2)
r2 = update(gu, True)
r3 = update(gu, True)
check(r['E'] == [] and not r['S'] and r2['E'] == [] and not r2['S'] and not r3['S'] and gu.looped == (3, 2),
      'held, one look missed: no end, no restart (%s %s, %s %s)' % (r['E'], r['S'], r2['E'], r2['S']))
free(g, 3)
r = update(gu, True)
check(r['E'] == [3], "  its voice ended: 'E' (%s)" % r['E'])

# 5c. held, two looks in a row missed while the sample wrapped back to its start: his window loops on, no cut
g, gu = setup()
hold(g, gu)
sample(g, 2, status=2, pos=30000)
r = update(gu, True)
sample(g, 2, status=2, pos=100)
r2 = update(gu, True)
sample(g, 2)
r3 = update(gu, True)
check(r['E'] == [] and r2['E'] == [] and r3['E'] == [] and not r['S'] and not r2['S'] and not r3['S'],
      'held, two looks missed over a wrap: no end, no restart (%s %s, %s %s)' % (r['E'], r['S'], r2['E'], r2['S']))

# 5b. a game loop on another voice whose 'once' flips 0 -> 1, his laser held: not ended on his window
g, gu = setup()
voice(g, 8, 10, sound=1700, ent=300, once=0, kind=1)
sample(g, 10)
update(gu, None)
hold(g, gu)
voice(g, 8, 10, sound=1700, ent=300, once=1, kind=1)
r = update(gu, True)
voice(g, 8, 10, sound=1700, ent=300, once=0, kind=1)
r2 = update(gu, True)
check(8 not in r['E'] and 8 not in r2['E'] and not [s for s in r2['S'] if s[0] == 8],
      "game loop's 'once' flipped: no end, no restart (%s %s)" % (r['E'], r2['S']))

# 6. the host's own sounds: a one-shot and a game loop on other voices, his laser held and released: never ended early
g, gu = setup()
voice(g, 7, 9, sound=2650 + 0x69, ent=0, once=1, kind=4)   # (the dropship's message: sent to both)
sample(g, 9)
voice(g, 8, 10, sound=1700, ent=300, once=0, kind=1)      # (a loop of the world, the game's own)
sample(g, 10)
r = update(gu, None)
check({(7, 2650 + 0x69, 1), (8, 1700, 0)} <= set(r['S']), "the host's sounds sent (%s)" % r['S'])
ends = []
for rr in hold(g, gu):
    ends += rr['E']
for _ in range(4):
    rr = update(gu, False, dt=0.1)
    ends += rr['E']
check(7 not in ends and 8 not in ends and pos_of(g, 9) == 5000 and pos_of(g, 10) == 5000,
      "the host's sounds: never ended, nothing written to their samples (ends %s)" % ends)

# 7. leaving his suit (take 0: the step returns early from then on): stopped, also with looped stale
g, gu = setup()
hold(g, gu)
gu.looped = None                                         # (stale: its last look missed it)
out = io.StringIO()
with redirect_stdout(out):
    gu.take(0)
check(pos_of(g, 2) == 40000 - 1024 and gu.gid == 0, 'take(0): his laser stopped (%s)' % out.getvalue().strip())
r = update(gu, None)
check(r['E'] == [] or r['E'] == [3], 'then no suit: updates go on (%s)' % r['E'])
free(g, 3)
r = update(gu, None)
r2 = update(gu, None)
check(r['E'] == [3] and r2['A'] == {}, "  its voice ended: 'E', then 'A' (%s, %s)" % (r['E'], r2['A']))

# 8. the older TN+ coop build (no sound piece, the player's 2046 looping): stopped on release as before
g, gu = setup()
g.put(cg.SND_PIECE, b'\x90')
his_voice(g, 3)
voice(g, 3, 2, sound=2046, once=0, kind=0)
sample(g, 2, loops=0)
update(gu, True)
update(gu, True)
r = update(gu, False, dt=0.2)
check(struct.unpack('<i', g.read(SAMPLE0 + 0x200 + 0x30, 4))[0] == 1 and pos_of(g, 2) == 40000 - 1024,
      'older build: its last pass, at its end (%s)' % r['log'].strip())

# 9. released on a stale shot whose sample still reads its start (pos 0): nothing cut, not logged as stopped, tried
#    again next update and stopped then
g, gu = setup()
hold(g, gu)
sample(g, 2, status=2)
update(gu, True)
free(g, 3)
gu.laser_off(GID, True)
his_voice(g, 5)
voice(g, 5, 6)
sample(g, 6, pos=0)
g.writes.clear()
r = update(gu, False, dt=0.2)
check(pos_of(g, 6) == 0 and 'stopped' not in r['log'] and gu.laser_t and gu.laser_end is None,
      'pos 0: nothing cut, not logged as stopped, retry kept (%s)' % r['log'].strip())
sample(g, 6, pos=2500, loops=struct.unpack('<i', g.read(SAMPLE0 + 0x600 + 0x30, 4))[0])
r = update(gu, False)
check(pos_of(g, 6) == 40000 - 1024 and 'laser sound stopped (voice 5, sample 6' in r['log'],
      'next update: stopped (%s)' % r['log'].strip())

# 9b. the same with passes left (loops 3): set to its last pass, so it is not played three times should the retries
#     stop (the 0.5 s gate)
g, gu = setup()
hold(g, gu)
sample(g, 2, status=2)
update(gu, True)
free(g, 3)
gu.laser_off(GID, True)
his_voice(g, 5)
voice(g, 5, 6)
sample(g, 6, pos=0, loops=3)
r = update(gu, False, dt=0.2)
check(struct.unpack('<i', g.read(SAMPLE0 + 0x600 + 0x30, 4))[0] == 1 and pos_of(g, 6) == 0,
      'pos 0, loops 3: its last pass, nothing cut (%s)' % r['log'].strip())

# 9c. his laser stopped on voice 3, which ends and is taken by a game loop (1700) before the next update: the stop is
#     his laser's (voice and sound), not the slot's: the loop's 'once' flipping is not ended, the 'A' goes at once
g, gu = setup()
hold(g, gu)
update(gu, False, dt=0.2)
check(gu.laser_end == (3, 2059), 'stopped: voice and sound kept (%s)' % (gu.laser_end,))
voice(g, 3, 4, sound=1700, ent=300, once=0, kind=1)
sample(g, 4)
r = update(gu, None)
check(gu.laser_end is None and (3, 1700, 0) in r['S'], 'voice 3 taken by a game loop: stop dropped (%s)' % (gu.laser_end,))
voice(g, 3, 4, sound=1700, ent=300, once=1, kind=1)
gu.laser_end = (3, 2059)                                 # (even should it still be there)
r = update(gu, None)
check(r['E'] == [], "  its 'once' flipped: not ended (%s)" % r['E'])

# 10. he fires, then takes another suit within 0.5 s that still rings a 2059 its AI fired: not cut
SUIT2, GID2 = 0x320000, 40
g, gu = setup()
gu.suit = lambda e: SUIT if e == GID else SUIT2
hold(g, gu)
g.put(SUIT2 + cg.SOUND, struct.pack('<i', 7))
voice(g, 7, 8, ent=GID2)
sample(g, 8, pos=3000)
free(g, 3)                                               # (his laser's voice already over: nothing stopped on leaving)
with redirect_stdout(io.StringIO()):
    gu.take(0)
gu.gid = GID2                                            # (as take(GID2) leaves it)
Clock.t += 0.05
with redirect_stdout(io.StringIO()):
    gu.laser_off(GID2, False)
check(pos_of(g, 8) == 3000, "suit changed: the new suit's AI shot left alone (%d)" % pos_of(g, 8))

print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)

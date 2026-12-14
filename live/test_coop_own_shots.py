# Offline check of the guest's own shot sounds (coop_world_sound.py OWN_SHOTS, coop_own_sound.py shot_now; no game, no
# port): each new projectile of his suit is one shot sound, the player's (the squadmates' variant less 13), on his
# window's shot voice, even while the last one would still play (the game's player path starts it again at every
# shot; the squadmates' path TN+ coop puts his shots on skipped them: his machine gun heard one shot in 3). Not for
# his laser (the game loops it), not for the shots in flight of a suit he has just taken; the game's own start of that
# sound is recognised as the same shot (own_recent); his other cockpit sounds take turns on the other three voices.
# 14/12/2026 review: OWN_GAP merges one sound only; several shots of his in one update are as many sounds (spread);
# the same slot moved with its range left the same is a new projectile; a game start sent before his projectile
# (game_sent) is that shot's sound.
# python live/test_coop_own_shots.py   (numpy for coop_guest: not with python -I)
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_own_shots')
import coop_world_sound as ws
import coop_own_sound as osd
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Mem:
    def __init__(self):
        self.m = {}

    def read(self, a, n):
        return bytes(self.m.get(a + k, 0) for k in range(n))

    def write(self, a, b):
        for k, v in enumerate(b):
            self.m[a + k] = v


MASTER, NENT, HOST, GUEST, GUEST2, BRAIN = 0x200000, 24, 1, 2, 3, 5
g = Mem()
g.write(ws.W_SOUNDS + ws.W_REC * 7 + 2, struct.pack('<H', 2049))    # the machine gun's shot sound
g.write(ws.W_SOUNDS + ws.W_REC * 4 + 2, struct.pack('<H', 2046))    # the laser's
g.write(ws.W_SOUNDS + ws.W_REC * 5 + 2, struct.pack('<H', 2047))    # the pulsar's
g.write(ws.BRAIN_SIDE + ws.BRAIN_N * BRAIN, b'\x01')                 # the player's side: the squadmates' variant (+13)


def unit(e, x, y):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 1, 0]) + struct.pack('<H', e))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), int(y * 65536), 10 * 65536))
    g.write(o + 0x21, bytes([BRAIN]))


def bolt(e, rec, wtype, shooter, left=100, x=105.0):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 5, wtype]) + struct.pack('<H', rec))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), 100 * 65536, 10 * 65536))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.SHOOTER, struct.pack('<h', shooter))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.LEFT, struct.pack('<i', left))   # (its range left: going down as it flies)


class Clock:                         # the module's time: each update 150 ms after the last (his machine gun's pace)
    t = 1000.0

    def time(self):
        return self.t


clock = Clock()
real_time, ws.time = ws.time, clock


def gone(e):
    g.write(MASTER + 0x25 * e, b'\x00')


class Q:
    pass


q = Q()
q.g, q.master, q.nent, q.data_dir = g, MASTER, NENT, None
q.own_snd = osd.OwnSounds(g)
w = ws.WorldSounds(q)
unit(HOST, 100, 100)
unit(GUEST, 101, 100)
unit(GUEST2, 103, 100)


def tick(gid=GUEST, dt=0.15):
    clock.t += dt
    w.tick(HOST, gid, {}, [], True)
    shots = [x[1] for x in q.own_snd.queue if isinstance(x, tuple) and x[0] == 'shot']
    return shots


check(ws.OWN_SHOTS, 'OWN_SHOTS on by default')
check(tick() == [], 'first update: nothing new')
q.own_snd.queue = []
bolt(10, 0, 7, GUEST)
check(tick() == [2049], 'his machine gun bullet: the player\'s sound (2062 - 13), as a shot')
check(w.own_recent(2049), 'the game\'s start of that sound right after: the same shot (own_recent)')
check(not w.own_recent(2046), 'another sound: not his projectile\'s')
pk = q.own_snd.packets()
check(len(pk) == 1 and pk[0][1] == osd.SHOT_VOICE and struct.unpack_from('<H', pk[0], 2)[0] == 2049,
      'sent on his window\'s shot voice (%d), sound 2049' % osd.SHOT_VOICE)
check(pk and pk[0][4] == 0 and pk[0][5] == 1 and pk[0][6] == osd.OWN_VOL, 'not placed, once, its own volume')
# the next bullet 150 ms later: the last sound (1 s here, no RESSOUND.RES) would still play; the game's player path
# starts it again, the squadmates' path skipped it
bolt(10, 1, 7, GUEST)
check(tick() == [2049], 'the next bullet while the last sound plays: a shot again (no busy wait)')
q.own_snd.packets()
check(tick() == [], 'the same bullet flying on: nothing more')
bolt(11, 2, 4, GUEST)
check(tick() == [], 'his laser: no shot sound here (the game loops it: laser_off)')
q.own_snd.queue = []
gone(11)
bolt(12, 3, 7, GUEST2)
check(tick() == [], 'a bullet of another squadmate: not his shot')
q.own_snd.queue = []
bolt(13, 4, 7, GUEST2)
check(tick(GUEST2) == [], 'the update he takes that suit: its new bullet is not his yet')
q.own_snd.queue = []
bolt(13, 5, 7, GUEST2)
check(tick(GUEST2) == [2049], 'the next update in that suit: his shot')
# several sounds in one update: the cockpit ones take turns on 20-22, the last shot alone on the shot voice
q.own_snd.queue = []
q.own_snd.jets()
q.own_snd.shot_now(2049)
q.own_snd.jets()
q.own_snd.shot_now(2047)
q.own_snd.jets()
q.own_snd.jets()
pk = q.own_snd.packets()
vs = [p[1] for p in pk]
check(vs[:-1] == [20, 21, 22, 20] and vs[-1] == osd.SHOT_VOICE, 'cockpit sounds on 20-22, the shot on 23: %s' % vs)
check(struct.unpack_from('<H', pk[-1], 2)[0] == 2047, 'two shots in one update: the last one')
check(sum(1 for p in pk if p[1] == osd.SHOT_VOICE) == 1, 'one start of the shot voice an update')
# a bullet of his ending as the next one is fired, between two updates: the same entity slot, type and record. Its
# range left going up again tells the new one (renewed); going down is the same bullet flying on
for e in range(10, 14):
    gone(e)
q.own_snd.queue = []
tick()
bolt(14, 6, 7, GUEST, left=100)
check(tick() == [2049], 'a bullet of his in slot 14, record 6: a shot')
q.own_snd.queue = []
g.write(ws.PROJ + ws.PROJ_N * 6 + ws.LEFT, struct.pack('<i', 60))
check(tick() == [], 'its range left going down: the same bullet, nothing')
g.write(ws.PROJ + ws.PROJ_N * 6 + ws.LEFT, struct.pack('<i', 100))
check(tick() == [2049], 'the next bullet in the same slot and record (range left up again): a shot (renewed)')
check(any(r[1] == 7 for r in w.recent), 'and the last one counted as gone (its impact)')
q.own_snd.queue = []
g.write(ws.PROJ + ws.PROJ_N * 6 + ws.LEFT, struct.pack('<i', 100))
check(tick() == [], 'range left the same: nothing')
q.own_snd.queue = []
# a second projectile of his an update after the first (a two-missile weapon): one sound; 150 ms on: a shot again
bolt(15, 7, 7, GUEST)
check(tick(dt=0.15) == [2049], 'a projectile of his: a shot')
q.own_snd.queue = []
bolt(16, 8, 7, GUEST)
check(tick(dt=0.02) == [], 'another one 20 ms later: the same shot, not started again (OWN_GAP)')
check(w.own_recent(2049), "and the game's start of that sound still recognised as his")
bolt(17, 9, 7, GUEST)
check(tick(dt=0.15) == [2049], '150 ms later: a shot again')
q.own_snd.queue = []
# a projectile type his suit's weapons do not fire (above 17): not read in his weapons' table, the old way
g.write(ws.W_SOUNDS + ws.W_REC * 20 + 2, struct.pack('<H', 7))        # (junk there: no player's sound)
for e in range(14, 18):
    gone(e)
tick()
bolt(18, 10, 20, GUEST)
check(tick() == [], 'projectile type 20 of his: no shot_now (only types 1-17)')
check(not w.own_recent(7), '... and not taken as his shot sound')
q.own_snd.queue = []
gone(18)

# 14/12/2026 review
real_otime, osd.time = osd.time, clock
tick()
q.own_snd.queue = []
# (5) OWN_GAP merges one sound only: another weapon of his an update later is its own shot
bolt(19, 11, 7, GUEST)
check(tick() == [2049], 'his machine gun: a shot')
q.own_snd.queue = []
bolt(20, 12, 5, GUEST)
check(tick(dt=0.02) == [2047], "his pulsar 20 ms later (another sound): its own shot, not merged by OWN_GAP")
q.own_snd.queue = []
for e in (19, 20):
    gone(e)
tick()
q.own_snd.queue = []
# (2) two shots of his in one update (a 300 ms hitch, bullets 3 units apart): two sounds, the second spread later
bolt(21, 13, 7, GUEST, x=105.0)
bolt(22, 14, 7, GUEST, x=108.0)
check(tick(dt=0.3) == [2049], 'two bullets of his in one 300 ms update: one sound now')
check(len(q.own_snd.later) == 1 and abs(q.own_snd.later[0][0] - (clock.t + 0.15)) < 1e-6,
      '... and the second due 150 ms later: %s' % q.own_snd.later)
q.own_snd.queue = []
check(not any(p[1] == osd.SHOT_VOICE for p in q.own_snd.packets()), 'not sent before it is due')
clock.t += 0.16
pk = q.own_snd.packets()
check([p[1] for p in pk] == [osd.SHOT_VOICE] and struct.unpack_from('<H', pk[0], 2)[0] == 2049,
      'sent on his shot voice once due')
for e in (21, 22):
    gone(e)
tick()
q.own_snd.queue = []
# a two-missile weapon's pair side by side in one update (0.3 apart): one shot
bolt(13, 15, 7, GUEST, x=105.0)
bolt(14, 16, 7, GUEST, x=105.3)
check(tick(dt=0.3) == [2049] and not q.own_snd.later, 'a pair side by side in one update: one shot')
q.own_snd.queue = []
for e in (13, 14):
    gone(e)
tick()
q.own_snd.queue = []
# (4) renewed: the same slot and record, range left the same but nearer his suit (x 101): a new bullet (the last one
# read unmoved, the new one from his gun)
bolt(10, 17, 7, GUEST, left=100, x=107.0)
check(tick() == [2049], 'a bullet of his read as it was fired')
q.own_snd.queue = []
bolt(10, 17, 7, GUEST, left=100, x=105.0)
check(tick() == [2049], 'the same slot, record and range left, 2 units nearer him: a new bullet (renewed)')
q.own_snd.queue = []
check(tick() == [], 'unmoved, range left the same: nothing')
# second review: its place read a game tick after its range left (master table first, the record later): moved away
# from him with its range left of before is the same bullet flying on, no shot and no impact
n_recent = len(w.recent)
bolt(10, 17, 7, GUEST, left=100, x=107.0)
check(tick(dt=0.016) == [], 'moved 2 units away from him, range left the same (read a tick apart): the same bullet')
check(len(w.recent) == n_recent, '... and not counted as gone (no impact in mid-air)')
gone(10)
tick()
q.own_snd.queue = []
# (3) the game's start of his shot sent an update before his projectile: that shot, not started again
w.game_sent(2049, clock.t)
bolt(11, 18, 7, GUEST)
check(tick(dt=0.03) == [], "his bullet 30 ms after the game's start of its sound went: not started again")
check(w.own_recent(2049), '... and still his shot (own_recent)')
gone(11)
tick()
q.own_snd.queue = []
w.game_sent(2049, clock.t)
bolt(12, 19, 7, GUEST)
check(tick(dt=0.15) == [2049], "150 ms after (past OWN_SENT): a shot of its own")
q.own_snd.queue = []
gone(12)
tick()
q.own_snd.queue = []
# second review: the game's start sent, then that shot's two projectiles over two updates: no sound from either
w.game_sent(2049, clock.t)
bolt(13, 20, 7, GUEST)
check(tick(dt=0.016) == [], "game's start sent, his first projectile 16 ms later: not started again")
bolt(14, 21, 7, GUEST)
check(tick(dt=0.016) == [], "... the same shot's second projectile 16 ms later: merged too (OWN_GAP)")
for e in (13, 14):
    gone(e)
tick()
q.own_snd.queue = []
# second review: a 300 ms hitch with two bullets (one sound now, one at +150 ms), then a real third bullet 100 ms on:
# its own sound (OWN_GAP from when they were seen, not from the spread sound's due time)
bolt(15, 22, 7, GUEST, x=105.0)
bolt(16, 23, 7, GUEST, x=108.0)
check(tick(dt=0.3) == [2049] and len(q.own_snd.later) == 1, 'hitch: two bullets, one sound now and one later')
q.own_snd.queue = []
bolt(17, 24, 7, GUEST, x=105.0)
check(tick(dt=0.1) == [2049], 'a third bullet 100 ms later: a sound of its own (3 bullets, 3 sounds)')
q.own_snd.queue = []
q.own_snd.later = []
for e in (15, 16, 17):
    gone(e)
tick()
q.own_snd.queue = []
# second review: his spread shots dropped when he leaves his suit (or the mission ends: no suit)
bolt(15, 25, 7, GUEST, x=105.0)
bolt(16, 26, 7, GUEST, x=108.0)
tick(dt=0.3)
check(len(q.own_snd.later) == 1, 'hitch: one shot due later')
q.own_snd.queue = []
tick(gid=GUEST2, dt=0.016)
check(q.own_snd.later == [], 'his suit changed: the shot due later dropped')
tick(dt=0.016)                       # (back in his suit: an update for own_ok)
bolt(17, 27, 7, GUEST, x=105.0)
bolt(18, 28, 7, GUEST, x=108.0)
tick(dt=0.3)
q.own_snd.queue = []
had = len(q.own_snd.later)
tick(gid=0, dt=0.016)
check(had == 1 and q.own_snd.later == [], 'no suit (the mission over): the shot due later dropped (%d before)' % had)
for e in (15, 16, 17, 18):
    gone(e)
q.own_snd.queue = []
osd.time = real_otime
ws.time = real_time

# coop_guest.py sounds: the game's start of his shot (the squadmates' 2062 at his suit) is held back when a projectile
# of his made that shot's sound already (own_recent), sent as before otherwise; his laser's always as before
import coop_guest as cg              # (numpy: the user site, not with python -I)


class Big:
    def __init__(self):
        self.m = bytearray(0x500000)

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.m[a:a + len(b)] = b


class Sock:
    def __init__(self):
        self.pk = []

    def sendto(self, pk, to):
        self.pk.append(pk)


class Stub:
    def __getattr__(self, name):
        return lambda *a, **k: [] if name in ('packets', 'voices', 'tick') else None


class World(Stub):
    def __init__(self, recent):
        self.recent = recent

    def own_recent(self, sound, now=None):
        return sound in self.recent


def game_starts(sound, recent, real=False, piece=True, bullet=True):
    """the 'S' starts of one sounds() call: the game's voice 3 plays sound at his suit (entity 26). real: the real
    WorldSounds (an update before without anything, then his machine gun bullet in the update the game starts it, the
    host's suit 25), piece: TN+ coop's sound piece"""
    b = Big()
    b.write(cg.VOICE_MAX, bytes([16]))
    for k in range(16):
        b.write(cg.VOICES + cg.VOICE_N * k, b'\xff')
    b.write(osd.W_SOUNDS + osd.W_REC * 7, struct.pack('<2H', 1989, 2049))
    b.write(osd.W_SOUNDS + osd.W_REC * 4, struct.pack('<2H', 1987, 2046))
    b.write(0x310000 + cg.SOUND, struct.pack('<i', -1))   # (his suit's own voice: none)
    gu = cg.Guest.__new__(cg.Guest)
    gu.g, gu.gid, gu.talkers, gu.line_cut, gu.private_said = b, 26, None, None, set()
    gu.s, gu.snd_piece, gu.squad, gu.master, gu.nent = Sock(), piece, [], 0x300000, 300
    gu.voices, gu.voice_said, gu.raw_voices, gu.looped, gu.voices_t, gu.remote = {}, {}, {}, None, 0.0, False
    gu.state, gu.step_ground, gu.line_kept, gu.fired_t, gu.laser_said = cg.OK, 0, {}, 0.0, None
    gu.world_snd, gu.own_snd, gu.tgt, gu.voice = World(recent), osd.OwnSounds(b), Stub(), Stub()
    gu.suit = lambda e: 0x310000
    gu.own_steps = lambda me: []
    me = 0
    if real:
        me = 25
        for e, x in ((25, 100), (26, 101)):               # the host's suit and his, of the player's side
            b.write(0x300000 + 0x25 * e, bytes([1, 1, 0]) + struct.pack('<H', e))
            b.write(0x300000 + 0x25 * e + 0x0F, struct.pack('<3i', x * 65536, 100 * 65536, 10 * 65536))
            b.write(0x300000 + 0x25 * e + 0x21, bytes([5]))
        b.write(ws.BRAIN_SIDE + ws.BRAIN_N * 5, b'\x01')
        gu.world_snd = ws.WorldSounds(gu)
        gu.sounds(me)                                      # (his suit at the last update: own_gid)
        gu.s.pk = []
        if bullet:
            b.write(0x300000 + 0x25 * 40, bytes([1, 5, 7]) + struct.pack('<H', 3))
            b.write(0x300000 + 0x25 * 40 + 0x0F, struct.pack('<3i', 102 * 65536, 100 * 65536, 10 * 65536))
            b.write(ws.PROJ + ws.PROJ_N * 3 + ws.SHOOTER, struct.pack('<h', 26))
            b.write(ws.PROJ + ws.PROJ_N * 3 + ws.LEFT, struct.pack('<i', 100))
    v = cg.VOICES + cg.VOICE_N * 3
    b.write(v, b'\x02' + struct.pack('<I', 2))           # (driver sample 2; kind 2: at a unit)
    b.write(v + 0x18, struct.pack('<HH', sound, 26))
    gu.sounds(me)
    out = []
    for pk in gu.s.pk:
        p = 5
        for _ in range(pk[4]):
            if pk[p] == 0x45:
                p += 2
            elif pk[p] == 0x41:
                p += 2 + 3 * pk[p + 1]
            else:
                out.append(struct.unpack_from('<BH', pk, p + 1))
                p += 21
    return out


check(game_starts(2062, {2049}) == [], "the game's start of his bullet's sound, made from his projectile: not sent")
check(game_starts(2062, set()) == [(3, 2049)], 'no projectile of his made it (the SIR, a missed one): sent as before')
check(game_starts(2059, {2046}) == [(3, 2046)], 'his laser: sent as before (looped by laser_off)')
# the real order in sounds(): his bullet seen by WorldSounds.tick in the same call as the game's start of its sound
# (the squadmates' 2062 at his suit): only his shot voice's start (the player's 2049) goes out
r = game_starts(2062, None, real=True)
check(r == [(osd.SHOT_VOICE, 2049)], "real WorldSounds: his bullet and the game's start in one update: voice %d only: %s"
      % (osd.SHOT_VOICE, r))
r = game_starts(2062, None, real=True, bullet=False)
check(r == [(3, 2049)], "real WorldSounds, no projectile of his: the game's start sent as before: %s" % r)
r = game_starts(2062, None, real=True, piece=False)
check(r == [(3, 2049)], 'older TN+ coop (no sound piece): no shot voice, the game\'s start sent: %s' % r)
ws.ON = False
r = game_starts(2062, None, real=True)
ws.ON = True
check(r == [(3, 2049)], 'TN_COOP_WORLD_SOUNDS=0: nothing made from his projectiles, the game\'s start sent: %s' % r)

print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)

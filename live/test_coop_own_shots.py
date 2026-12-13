# Offline check of the guest's own shot sounds (coop_world_sound.py OWN_SHOTS, coop_own_sound.py shot_now; no game, no
# port): each new projectile of his suit is one shot sound, the player's (the squadmates' variant less 13), on his
# window's shot voice, even while the last one would still play (the game's player path starts it again at every
# shot; the squadmates' path TN+ coop puts his shots on skipped them: his machine gun heard one shot in 3). Not for
# his laser (the game loops it), not for the shots in flight of a suit he has just taken; the game's own start of that
# sound is recognised as the same shot (own_recent); his other cockpit sounds take turns on the other three voices.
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
g.write(ws.BRAIN_SIDE + ws.BRAIN_N * BRAIN, b'\x01')                 # the player's side: the squadmates' variant (+13)


def unit(e, x, y):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 1, 0]) + struct.pack('<H', e))
    g.write(o + 0x0F, struct.pack('<3i', int(x * 65536), int(y * 65536), 10 * 65536))
    g.write(o + 0x21, bytes([BRAIN]))


def bolt(e, rec, wtype, shooter):
    o = MASTER + 0x25 * e
    g.write(o, bytes([1, 5, wtype]) + struct.pack('<H', rec))
    g.write(o + 0x0F, struct.pack('<3i', 105 * 65536, 100 * 65536, 10 * 65536))
    g.write(ws.PROJ + ws.PROJ_N * rec + ws.SHOOTER, struct.pack('<h', shooter))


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


def tick(gid=GUEST):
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


def game_starts(sound, recent):
    """the 'S' starts of one sounds() call: the game's voice 3 plays sound at his suit (entity 26)"""
    b = Big()
    b.write(cg.VOICE_MAX, bytes([16]))
    for k in range(16):
        b.write(cg.VOICES + cg.VOICE_N * k, b'\xff')
    v = cg.VOICES + cg.VOICE_N * 3
    b.write(v, b'\x02' + struct.pack('<I', 2))           # (driver sample 2; kind 2: at a unit)
    b.write(v + 0x18, struct.pack('<HH', sound, 26))
    b.write(osd.W_SOUNDS + osd.W_REC * 7, struct.pack('<2H', 1989, 2049))
    b.write(osd.W_SOUNDS + osd.W_REC * 4, struct.pack('<2H', 1987, 2046))
    b.write(0x310000 + cg.SOUND, struct.pack('<i', -1))   # (his suit's own voice: none)
    gu = cg.Guest.__new__(cg.Guest)
    gu.g, gu.gid, gu.talkers, gu.line_cut, gu.private_said = b, 26, None, None, set()
    gu.s, gu.snd_piece, gu.squad, gu.master, gu.nent = Sock(), True, [], 0x300000, 300
    gu.voices, gu.voice_said, gu.raw_voices, gu.looped, gu.voices_t, gu.remote = {}, {}, {}, None, 0.0, False
    gu.state, gu.step_ground, gu.line_kept, gu.fired_t, gu.laser_said = cg.OK, 0, {}, 0.0, None
    gu.world_snd, gu.own_snd, gu.tgt, gu.voice = World(recent), osd.OwnSounds(b), Stub(), Stub()
    gu.suit = lambda e: 0x310000
    gu.own_steps = lambda me: []
    gu.sounds(0)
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

print('all ok' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)

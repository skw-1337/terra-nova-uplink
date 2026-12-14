# The game's world sounds around a co-op guest far from the host (coop_guest.py sounds, scripts/coop_sound.gd).
# The game starts a sound placed in the world (kind 1 at a place, 2 at a unit) only if it would hear it at its
# player's suit: 0x247A08 / 0x2471B0 give its volume from where the player's entity stands (none past 31 units on any
# axis), and 0x247B60 drops a sound played once whose volume is 0 (0x247D2F). Its player is the host: a guest more
# than ~31 units from him heard nothing of the fight around him (step 1 of the co-op checklist: 0 sounds by him with
# 9-11 enemies firing at 330 u; volume 0 already at 69 u). The bridge makes those sounds itself, from the game's
# entity table read each update, the game's way, with its sound numbers:
#   - a shot (a new projectile, class 5: its shooter at +6 of its record 0x39BDF0 + 0x1E x n, the weapon = its type):
#     0x290524 / 0x29079C: the weapon's shot sound (0x395128 + 0x24 x type, word +2); weapons 25-27 of a vehicle of
#     class 2 / 3: 2096 / 2095; a shooter of the player's side (its brain's side byte, 0x3832F5 + 0x14E x brain, not
#     2): + 13. At the shooter (kind 2), once; not while that shooter's last one still plays (its suit's voice +0x82:
#     the game skips it), and at most the two nearest a game update (0x397A50's two slots).
#   - an impact (a projectile gone, 0x2909CC -> 0x28C714): the record of its type in the game's tables (14 bytes:
#     +0 sound, +2 the most at once (0x248CE4), +3 the effect it leaves): on a unit 0x35BC68 (sound -1: the unit's
#     class's, 0x35BE60), on the ground 0x35BA8C, on water 0x35B8B0. What it hit: the effect the game leaves there at
#     that moment (a class 6 entity of that table's type), else a unit within reach of its last place, else the ground
#     under it; nothing (it flew out of range): no sound. At its place (kind 1), once.
#   - a unit destroyed (0x28C300): its class's sound (0x35BE7A + 2 x class) + one of 0x35BE84[class] at random, at its
#     place (kind 1), once, at most two at once.
# Only what the game did not start: a sound it would hear at the host's suit (the same law) is the game's own, it
# reaches the guest's window as before (coop_guest.py sounds), never twice; and only what he would hear at his suit.
# The guest's own shots far from the host (TN+ coop's sound piece puts them on the squadmates' path, at his suit): the
# player's sound, not placed, as coop_own_sound.py does with the game's. On voices 24-31 of his window (the game's
# 16, his footsteps 16-19, his cockpit 20-23): an older window ignores them. TN_COOP_WORLD_SOUNDS=0: none.
import math, os, random, struct, time

import lgres
from game_addr import ga
from coop_own_sound import shot_log                    # (TN_COOP_SHOT_VOICE_LOG=1: his shot voice's path)

PROJ, PROJ_N, SHOOTER = ga(0x39BDF0), 0x1E, 6
W_SOUNDS, W_REC = ga(0x395128), 0x24                       # weapon type t: +0 selection, +2 shot, +4 flight sounds
BRAIN_SIDE, BRAIN_N = ga(0x3832F5), 0x14E
MATE = 13                                              # a player's side shooter's variant of a shot sound (0x290694)
VEHICLE_SHOT = {2: 0x830, 3: 0x82F}                    # weapons 25-27 of a vehicle of class 2 / 3 (0x290626)
ON_UNIT, ON_GROUND, ON_WATER, CLASS_SOUND = ga(0x35BC68), ga(0x35BA8C), ga(0x35B8B0), ga(0x35BE60)
IMPACT_N, IMPACT_REC = 34, 14
DESTROY, DESTROY_N, DESTROY_MAX = ga(0x35BE7A), ga(0x35BE84), 2
NO_BLAST, LOST_MAX = 0x3D, 3                          # a building of type 0x3D: none (0x28C42B); more gone at once: none
PILOTS, PILOT_N = ga(0x391E50), 0x32                       # the squad's pilot records (+2 the entity)
TILES, TILE_ROWS, TILE_KIND, TILE_MAP, TILE_WET = ga(0x35BFB4), 0x84E, ga(0x41DA28), ga(0x41DD58), ga(0x41DD84)   # 0x28BA34
DIST = (100, 80, 64, 54, 46, 40, 34, 30, 26, 23, 21, 18, 16, 14, 13, 12, 11, 10, 9, 8, 7, 6, 6, 5, 5, 4, 3, 3, 2, 2, 1, 1)
SIDE = (128, 128, 128, 128, 128, 128, 127, 127, 127, 127, 126, 126, 126, 125, 125, 125, 124, 124, 123, 122, 122, 121,
        121, 120, 120, 120, 119, 118, 117, 116, 116, 115, 115, 114, 113, 112, 111, 111, 110, 109, 109, 108, 107, 106,
        106, 105, 104, 103, 102, 102, 101, 100, 99, 99, 98, 97, 96, 96, 95, 94, 94, 93, 92, 91)
OWN_VOL, OWN_FIRST = 2204, 1900                        # RESSOUND.RES: a placed sound's own volume, 1900-2129
VOICE0, VOICES = 24, 8
REACH = 1.6                                            # a unit this near a projectile's last place: what it hit
HIT_WAIT, HIT_REACH = 0.35, 4.5                        # hit_kind: a projectile gone this recently, this near him
HEARD = 0.25                                           # a game start this recent, this sound, there: the same one
ON = os.environ.get('TN_COOP_WORLD_SOUNDS') != '0'
# His own shots, near the host too (13/12/2026: "the machine gun is too slow and not smooth, weapons in general are
# weird", as the guest). The game plays its player's shot at every shot: 0x290524 stops the suit's voice (+0x82,
# 0x2905A7 -> 0x247744) and starts the weapon's sound again (0x2905BF). TN+ coop's sound piece puts his shots on the
# squadmates' path instead, and that path starts nothing while the suit's last shot sound still plays (0x2907DC: its
# voice +0x82 not -1, skipped): his window heard a shot only once the last sound had ended. Read in the game's tables
# (English exe): the machine gun (weapon 7) fires every 150 ms and its squadmate sound (2062) lasts 0.32 s, so he heard
# one shot in 3 (2.2 a second for 6.7, unevenly); the ion rifle (11) one in 5 (150 ms, 0.71 s); the pulsar (5) one in
# 2. Now each new projectile of his (one a shooter an update, as above) is his shot's sound, the player's, on one voice
# of his window that it starts again (coop_own_sound.py shot), as the game's player path does; the game's own start of
# it (the squadmates' variant, then and there) is no longer sent (coop_guest.py sounds: own_recent). His laser (weapon
# 4, the one shot sound the game loops while its player holds the fire, 0x290557) is left as it was: held looping by
# the bridge (coop_guest.py laser_off), and far from the host once per its length. A weapon that makes no projectile
# (the SIR's lightning) still has the game's sound. TN_COOP_OWN_SHOTS=0: as before.
OWN_SHOTS = os.environ.get('TN_COOP_OWN_SHOTS') != '0'
LOOPED = 4                                             # the laser: its player's sound loops (0x290557: cmp ah, 4)
OWN_RECENT = 0.3                                       # s: a game start of his shot sound this soon after his
                                                       # projectile's own: that shot's (not sent twice)
OWN_GAP = 0.04                                         # s: a second projectile of his this soon after the last one is
                                                       # the same shot's (a two-missile weapon whose second missile the
                                                       # bridge sees an update later): its sound not started again
LEFT = 0x16                                            # a projectile record's range left (i32, going down as it flies;
                                                       # coop_unit_hits.py): up again in the same entity slot and record
                                                       # = a new projectile there (see renewed in tick)
OWN_TYPES = 18                                         # his suit's weapons: types 1-17 (coop_own_sound.py W_TYPES), the
                                                       # only ones with a player's shot sound (1900-2299)
# 14/12/2026, review of the above:
#   - OWN_GAP merges only the same sound (own_t by sound): a second weapon of his with another sound an update later is
#     its own shot, started too (one voice: the second cuts the first, as the game's player path does).
#   - several shots of his in one update (a slow update, a hitch longer than his weapon's pace): one sound each. His new
#     projectiles of one sound more than SAME_SHOT apart are as many shots (a two-missile weapon's pair, side by side,
#     is one); the first now, the others spread over the time since the last update (when they were fired), at most
#     OWN_MAX.
#   - renewed: the game's projectile move (0x2D9540) takes range left down at each move it makes, so the same slot and
#     record with its range left the same but nearer his suit (by more than MOVED) is another projectile too (the last
#     one read before it had moved; a new one starts at his gun). Not "moved" alone: its place comes from the master
#     table read at the start of tick, its range left from a read later on, and a game tick can fall between the two
#     (a bullet in flight read moved with its range left of before: an extra shot and an impact in mid-air). Moved
#     away from him: the same bullet.
#   - the game's start of his shot sound sent (no projectile of his yet: the game's sound came an update before it, as
#     the bridge reads the voices then the entities) is that shot's: the projectile that comes within OWN_SENT of it
#     starts no second sound (game_sent, coop_guest.py sounds).
SAME_SHOT = 1.0                                        # units: two new projectiles of his of one sound nearer: one shot
OWN_MAX = 4                                            # shots of his counted in one update, at most
MOVED = 0.05                                           # units: renewed, a projectile this much nearer his suit with its
                                                       # range left the same
OWN_SENT = 0.1                                         # s: a game start of his shot sent this soon before his projectile
# 14/12/2026, weapons QA v4 (rig): a missile of his still heard 8 s after the shot on his shot voice (23), though the
# game's sounds last 1.46 s at most: the voice started again at every update. The game itself never loops a sound on a
# shot of a shooter who is not its player and ends its own on the entity's removal, never on range 0 or -1: the restart
# was renewed above. A shot frozen by the bridge (coop_unit_hits.py / versus_hits: range left 0, its place set to its
# target's, re-copied while that target moves), spent (0) or retired (-1) kept the same range left while coming nearer
# his suit (a teleport onto the target, a target closing in on him): a "new bullet" each update until its slot was
# freed. Now (TN_COOP_SHOT_SOUND_END, '0': as before): nearer with the same range left is a new bullet only while that
# range left is above 0 (a frozen, spent or retired shot is never renewed by moving; range left up again still is: a
# new one in the slot). His shot voice is never ended here: the game lets a shot's sound play out after its impact
# (review of 524a27d: ending it at range 0 clipped his close shots).
# Known limit: a new bullet of his that takes the same slot and record and hits within one update (range left 0 at
# both reads, lf == lf0 == 0) is not renewed: that shot of his gets no shot sound.
SHOT_END = os.environ.get('TN_COOP_SHOT_SOUND_END') != '0'
RENEW_LOG = 1.0                                        # s: one log line of a distance renewal at most this often
# 14/12/2026, laptop review: own_shots ran before the other steps of tick, and what the next update compares against
# (proj, fx, units) was only kept at its end. A fault in a later step (coop_guest.py logs it, the bridge goes on) left
# proj as it was an update before: at the next one all his projectiles still flying looked new, his shot voice started
# again at every update while the fault lasted (a buzz on voice 23), and that update's world sounds were lost. Now
# proj, fx and units are kept whatever happens once they are read (try / finally), and own_shots remembers the slots
# it has sounded (own_done: slot -> (type, record), kept at once, before any sound starts): the same projectile read
# as new again (not renewed: renewed is a new one in the slot) is never sounded twice. A slot that no longer holds
# that (type, record) is forgotten.


class WorldSounds:
    def __init__(self, guest):
        self.q = guest                                 # coop_guest.Guest: g, master, nent, data_dir, own_snd
        self.proj = {}                                 # entity -> (type, record, x, y, z, shooter)
        self.fx = {}                                   # class 6 entity -> (type, record)
        self.units = {}                                # entity -> (class, x, y, z, type) of the living units
        self.ends = []                                 # projectiles gone, waiting one update for the effect they leave
        self.busy = {}                                 # shooter -> when his last shot sound ends
        self.mine = []                                 # (end time, sound) of the sounds made here, still playing
        self.voice_end = [0.0] * VOICES
        self.n = 0
        self.tables = None
        self.own = None                                # RESSOUND.RES: own volume of 1900-2129, length of each sound (s)
        self.length = {}
        self.res = None
        self.recent = []                               # (time, type, x, y, z, shooter) of the projectiles gone lately
        self.heard = []                                # (time, sound, kind, entity, at) the game started lately
        self.near_now = []                             # (type, x, y, z, shooter) of the projectiles flying now
        self.made = 0
        self.own_made = {}                             # his shot sound (the player's) -> when a projectile of his made it
        self.own_gid = 0                               # his suit at the last update (another one now: its shots in
                                                       # flight are not his new ones)
        self.own_t = {}                                # his shot sound -> when it was last started (OWN_GAP)
        self.own_left = {}                             # entity slot of a projectile of his -> (its range left, place)
        self.own_sent = {}                             # his shot sound -> when the game's start of it was sent
        self.tick_t = None                             # when the last update was
        self.renew_t, self.renew_n = -1e9, 0           # distance renewal's log: when the last line went, how many since
        self.own_done = {}                             # entity slot of a projectile of his sounded -> (type, record)

    def own_recent(self, sound, now=None):
        """a projectile of his made this shot sound (the player's) within OWN_RECENT s: the game's start of it is that
        shot's, not sent again (coop_guest.py sounds)"""
        t = self.own_made.get(sound)
        return t is not None and (time.time() if now is None else now) - t < OWN_RECENT

    def game_sent(self, sound, now=None):
        """the game's start of his shot sound went to his window (no projectile of his had made it): the projectile of
        his that comes within OWN_SENT is that shot, its sound not started again (coop_guest.py sounds)"""
        self.own_sent[sound] = time.time() if now is None else now

    @staticmethod
    def shots_of(news):
        """his new projectiles of one sound this update [(x, y, z)] -> how many shots: those more than SAME_SHOT from
        every one before them (a two-missile weapon's pair is one), at most OWN_MAX"""
        kept = []
        for p in news:
            if all(math.dist(p, k) > SAME_SHOT for k in kept):
                kept.append(p)
        return max(1, min(len(kept), OWN_MAX))

    def hit_kind(self, gid):
        """the type of the projectile that hit his suit (the one gone nearest him lately, else one flying at him;
        another's before one of his own: his bolts end by him on a slope), None if none: the game's hit sound is that
        type's (0x287110; another source: none)"""
        q = self.q
        if not gid:
            return None
        me = struct.unpack('<3i', q.g.read(q.master + 0x25 * gid + 0x0F, 12))
        me = tuple(v / 65536 for v in me)
        c = [(r[5] == gid, math.dist(r[2:5], me), r[1]) for r in self.recent if math.dist(r[2:5], me) < HIT_REACH]
        if not c:
            c = [(r[4] == gid, math.dist(r[1:4], me), r[0]) for r in self.near_now if math.dist(r[1:4], me) < 1.5]
        return min(c)[2] if c else None

    # ------------------------------------------------------------------ the game's data
    def _tables(self):
        if self.tables is None:
            g = self.q.g
            self.tables = {}
            for name, a in (('unit', ON_UNIT), ('ground', ON_GROUND), ('water', ON_WATER)):
                r = g.read(a, IMPACT_N * IMPACT_REC)
                self.tables[name] = [(struct.unpack_from('<h', r, IMPACT_REC * k)[0], r[IMPACT_REC * k + 2],
                                      r[IMPACT_REC * k + 3]) for k in range(IMPACT_N)]
            self.tables['class'] = struct.unpack('<6H', g.read(CLASS_SOUND, 12))
            self.tables['destroy'] = struct.unpack('<5H', g.read(DESTROY, 10))
            self.tables['destroy_n'] = tuple(g.read(DESTROY_N, 5))
            self.tables['weapon'] = [struct.unpack_from('<H', g.read(W_SOUNDS + W_REC * t + 2, 2))[0] for t in range(IMPACT_N)]
        return self.tables

    def _res(self):
        if self.own is None:
            self.own = b''
            d = getattr(self.q, 'data_dir', None)
            try:
                self.res = lgres.load(os.path.join(d, 'RESSOUND.RES')) if d else {}
            except OSError:
                self.res = {}
            if OWN_VOL in self.res:
                self.own = bytes(f[0] if f else 0 for f in lgres.frames(self.res[OWN_VOL][2]))
        return self.own

    def own_vol(self, sound):
        own = self._res()
        i = sound - OWN_FIRST
        if not 0 <= i < len(own):
            return 0
        return own[i] - 256 if own[i] >= 128 else own[i]

    def seconds(self, sound):
        """how long the game's sample plays (its VOC: 8-bit mono blocks), 1 s if unknown"""
        if sound not in self.length:
            self._res()
            n, rate = 0, 11025
            d = self.res.get(sound, (0, 0, b''))[2] if self.res else b''
            if d[:19] == b'Creative Voice File':
                p = struct.unpack_from('<H', d, 0x14)[0]
                while p + 4 <= len(d) and d[p]:
                    k = d[p + 1] | d[p + 2] << 8 | d[p + 3] << 16
                    if d[p] == 1 and k > 2:
                        rate, n = int(1000000 / (256 - d[p + 4])), n + k - 2
                    elif d[p] == 9 and k > 12:
                        rate, n = struct.unpack_from('<I', d, p + 4)[0] or rate, n + k - 12
                    elif d[p] == 2:
                        n += k
                    p += 4 + k
            self.length[sound] = n / rate if n else 1.0
        return self.length[sound]

    # ------------------------------------------------------------------ the game's law (0x247A08, 0x2471B0)
    def volume(self, sound, src, lis):
        """the game's volume (0-127) of a sound placed at src, heard by a suit at lis = (x, y, z, heading)"""
        if lis is None:
            return 0
        dx, dy, dz = src[0] - lis[0], src[1] - lis[1], src[2] - lis[2]
        if max(abs(dx), abs(dy), abs(dz)) > 31.0:
            return 0
        d = int(math.sqrt(dx * dx + dy * dy + dz * dz))
        if d > 31:
            return 0
        vol = DIST[d]
        if vol and (abs(dx) > 1e-3 or abs(dy) > 1e-3):
            rel = (math.atan2(dy, dx) - lis[3]) % (2 * math.pi)
            pan = 64 + math.floor(math.sin(rel) * 63)
            vol = vol * SIDE[min(pan, 127 - pan)] >> 7
            if math.pi / 2 < rel < math.pi * 1.5:
                vol = vol * 3 >> 2
        if sound:
            vol = vol * self.own_vol(sound) >> 6
        return max(0, vol)

    @staticmethod
    def place(tab, e):
        o = 0x25 * e
        if e <= 0 or o + 0x25 > len(tab):
            return None
        x, y, z = (v / 65536 for v in struct.unpack_from('<3i', tab, o + 0x0F))
        return (x, y, z, struct.unpack_from('<H', tab, o + 0x1B)[0] / 65536 * 2 * math.pi)

    # ------------------------------------------------------------------ the game's sounds
    def shot_sound(self, tab, shooter, wtype):
        t = self._tables()
        if not 0 < wtype < IMPACT_N:
            return 0
        sound = t['weapon'][wtype]
        o = 0x25 * shooter
        if 25 <= wtype <= 27 and tab[o + 1] in VEHICLE_SHOT:
            sound = VEHICLE_SHOT[tab[o + 1]]
        brain = tab[o + 0x21]
        if brain and self.q.g.read(BRAIN_SIDE + BRAIN_N * brain, 1)[0] != 2:
            sound += MATE
        return sound

    def wet(self, x, y):
        """the game's tile under (x, y) is water (0x28BA34; its other case, 0x2D637C, taken as dry)"""
        try:
            g = self.q.g
            row = struct.unpack('<I', g.read(struct.unpack('<I', g.read(TILES, 4))[0] + 4 * int(y) + TILE_ROWS, 4))[0]
            k = g.read(row + 3 * int(x), 1)[0] & 0x3F                  # (a row a y, 3 bytes an x)
            if not g.read(TILE_KIND + (k >> 3), 1)[0] & (1 << (k & 7)):
                return False
            kind = g.read(struct.unpack('<I', g.read(TILE_MAP, 4))[0] + k, 1)[0]
            return bool(struct.unpack('<I', g.read(TILE_WET, 4))[0] & (1 << (kind & 31)))
        except (OSError, struct.error, IndexError):
            return False

    def impact(self, end, born_fx, tab):
        """(sound, most at once, where) of a projectile gone: what it hit, as the game's 0x2909CC finds it"""
        wtype, x, y, z = end[1], end[2], end[3], end[4]
        if not 0 <= wtype < IMPACT_N:
            return None
        t = self._tables()
        unit, ground, water = t['unit'][wtype], t['ground'][wtype], t['water'][wtype]
        where = (x, y, z)
        fx = [f for f in born_fx if math.dist(f[1:4], where) < 3.0]
        kinds = {f[0] for f in fx}
        hit = None
        if unit[2] and unit[2] in kinds and unit[2] not in (ground[2], water[2]):
            hit = 'unit'
        elif water[2] and water[2] in kinds and water[2] not in (ground[2], unit[2]):
            hit = 'water'
        elif ground[2] and ground[2] in kinds:
            hit = 'ground'
        elif unit[2] and unit[2] in kinds:
            hit = 'unit'
        elif not kinds and (unit[2] or ground[2]):
            return None                                # (it left nothing: flew out of range, as 0x2909CC's 0xFFF)
        near = [(math.dist(u[1:4], where), e, u[0]) for e, u in self.units.items() if e != end[5] and u[0] >= 1]
        near = min(near) if near else None
        if hit is None or (hit == 'unit' and not near):
            hit = 'unit' if near and near[0] < REACH else ('water' if self.wet(x, y) else 'ground')
        if hit == 'unit':
            sound, most = unit[0], unit[1]
            if sound == -1:
                c = near[2] if near else 1
                sound = t['class'][c] if c <= 4 else 0
        elif hit == 'water':
            sound, most = water[0], water[1]
        else:
            sound, most = ground[0], ground[1]
        if fx:
            where = min(fx, key=lambda f: math.dist(f[1:4], where))[1:4]
        return (sound, most, where) if sound > 0 and most > 0 else None

    def game_has(self, sound, kind, ent, where):
        """the game started this sound itself a moment ago (at this unit, or within 2 units of there): not twice"""
        for h in self.heard:
            if h[1] != sound or h[2] != kind:
                continue
            if kind == 2 and h[3] == ent:
                return True
            if kind == 1 and math.dist(h[4][:2], where[:2]) < 2.0:
                return True
        return False

    def playing(self, sound, game):
        now = time.time()
        self.mine = [m for m in self.mine if m[0] > now]
        return sum(1 for m in self.mine if m[1] == sound) + sum(1 for v in game.values() if v[0] == sound)

    def voice(self):
        now = time.time()
        k = min(range(VOICES), key=lambda i: (self.voice_end[i] > now, self.voice_end[i], (i - self.n) % VOICES))
        self.n = (k + 1) % VOICES
        return k

    def item(self, sound, kind, ent, where, vol):
        k = self.voice()
        self.voice_end[k] = time.time() + self.seconds(sound)
        self.mine.append((self.voice_end[k], sound))
        self.made += 1
        return b'S' + struct.pack('<BHBBBH3f', VOICE0 + k, sound, kind, 1, max(1, min(127, vol)), ent, *where)

    def own_shots(self, tab, gid, news, now, dt, own_ok):
        """his new projectiles this update [(type, (x, y, z)[, slot, record, renewed, range left])] -> his shot voice's
        starts (OWN_SHOTS): one a shot, of each sound; returns the projectile types taken so (his suit's weapons with a
        player's shot sound, not his laser: the others the old way). own_ok: his suit at the last update too (else its
        shots in flight are not his new ones: none). A slot sounded already with that type and record (own_done), not
        renewed: the same projectile, no sound again"""
        by, types = {}, set()
        for new in news:
            wtype, p = new[0], new[1]
            slot, rec, renew, lf = new[2:6] if len(new) >= 6 else (None, None, False, None)
            if wtype == LOOPED or not 0 < wtype < OWN_TYPES:
                continue
            sound = self.shot_sound(tab, gid, wtype)
            base = sound - MATE if sound >= OWN_FIRST + MATE else sound
            if OWN_FIRST <= base < 2300:
                types.add(wtype)
                if slot is not None and not renew and self.own_done.get(slot) == (wtype, rec):
                    shot_log('skip', 'sounded already: sound %d type %d slot %d record %d left %s', base, wtype, slot,
                             rec, lf)
                    continue
                by.setdefault(base, []).append((p, wtype, slot, rec, lf))
        if not own_ok:
            if by:
                shot_log('skip', 'his suit just taken (own_ok 0): %s', {b: len(ps) for b, ps in by.items()})
            return types
        for ps in by.values():                                 # (kept at once: a fault later in this update cannot
            for _, wtype, slot, rec, _ in ps:                  # sound them again)
                if slot is not None:
                    self.own_done[slot] = (wtype, rec)
        for base, ps in by.items():
            self.own_made[base] = now
            n = n0 = self.shots_of([x[0] for x in ps])
            if n < len(ps):
                shot_log('skip', 'merged by distance: sound %d, %d projectiles -> %d shots', base, len(ps), n)
            sent = self.own_sent.pop(base, None)
            is_sent = sent is not None and now - sent < OWN_SENT
            is_gap = not is_sent and now - self.own_t.get(base, -1e9) < OWN_GAP
            if is_sent or is_gap:
                n -= 1                                         # (sent: that shot's sound went with the game's start;
                                                               # gap: the same shot's second projectile, once)
            self.own_t[base] = now                             # (seen now, started or not: OWN_GAP is the game's time,
            step = min(dt, 0.5) / n if n > 1 else 0.0          # not when a spread sound plays; the others: spread over
            shot_log('start', 'sound %d types %s slots %s records %s left %s: n %d of %d, sent %d gap %d', base,
                     [x[1] for x in ps], [x[2] for x in ps], [x[3] for x in ps], [x[4] for x in ps], n, n0,
                     is_sent, is_gap)
            if n <= 0:
                shot_log('skip', 'sound %d: %s', base, 'sent by the game just before' if is_sent else 'gap (same shot)')
            elif n > 1:
                shot_log('spread', 'scheduled %d of sound %d, %.3f s apart', n - 1, base, step)
            for k in range(n):                                 # when they were fired)
                self.q.own_snd.shot_now(base, k * step)
                self.made += 1
        return types

    def renew_log(self, now, slot, rec, lf, drop):
        """SHOT_END: one line for a distance renewal (a projectile of his, its range left the same and above 0, read
        as a new one because it came nearer him; not the usual range-up renewal of his machine gun), at most one every
        RENEW_LOG s, with how many since the last line"""
        self.renew_n += 1
        if now - self.renew_t >= RENEW_LOG:
            print('coop: shot of the guest renewed by distance (slot %d, record %d, range left %d, %.2f units nearer '
                  'him; %d in all since the last line)' % (slot, rec, lf, drop, self.renew_n), flush=True)
            self.renew_t, self.renew_n = now, 0

    # ------------------------------------------------------------------ each update
    def tick(self, me, gid, game, started, snd_piece):
        """the 'S' starts for the guest's window: the world sounds the game did not start near him this update.
        game: the game's voices playing (voice -> (sound, kind, entity, ...)); started: (sound, kind, entity, at) of
        the ones it started since the last update; snd_piece: his shots go the squadmates' path (TN+ coop)"""
        q = self.q
        tab = q.g.read(q.master, 0x25 * q.nent)
        now = time.time()
        host, guest = self.place(tab, me), self.place(tab, gid) if gid else None
        cur, fx_now, fx_born, units = {}, {}, [], {}
        for i in range(1, q.nent):
            o = 0x25 * i
            if not tab[o]:
                continue
            c, ty, rec = tab[o + 1], tab[o + 2], struct.unpack_from('<H', tab, o + 3)[0]
            if c == 5:
                cur[i] = (ty, rec) + tuple(v / 65536 for v in struct.unpack_from('<3i', tab, o + 0x0F))
            elif c == 6:
                fx_now[i] = (ty, rec)
                if self.fx.get(i) != (ty, rec):
                    fx_born.append((ty,) + tuple(v / 65536 for v in struct.unpack_from('<3i', tab, o + 0x0F)))
            elif 1 <= c <= 4:
                units[i] = (c,) + tuple(v / 65536 for v in struct.unpack_from('<3i', tab, o + 0x0F)) + (ty,)
        self.own_done = {i: tr for i, tr in self.own_done.items() if cur.get(i, ())[:2] == tr}
        out, shots = [], []
        # projectiles fired this update (one shot a shooter), and the ones gone. A projectile of his whose slot and
        # record the next one took between two updates (his machine gun's bullet ending as the next is fired: the
        # same type, the same freed entity and record) has the same (type, record): its range left gone up again
        # tells it (renewed), else that shot of his had no sound
        renewed, left, his_new = set(), {}, []
        shot_end = SHOT_END
        for i, v in cur.items():
            was = self.proj.get(i)
            if was is not None and was[:2] == v[:2]:
                if gid and was[5] == gid and i in self.own_left and v[1] < 400:
                    lf = struct.unpack('<i', q.g.read(PROJ + PROJ_N * v[1] + LEFT, 4))[0]
                    left[i] = (lf, v[2:5])
                    lf0, at0 = self.own_left[i]
                    drop = (math.dist(at0, guest[:3]) - math.dist(v[2:5], guest[:3])) if guest is not None else 0.0
                    if lf > lf0:
                        renewed.add(i)                         # (range left up again: a new one in the slot)
                    elif lf == lf0 and guest is not None and drop > MOVED and (lf > 0 or not shot_end):
                        renewed.add(i)                         # (nearer him: SHOT_END, only above range 0)
                        if shot_end:
                            self.renew_log(now, i, v[1], lf, drop)
                if i not in renewed:
                    cur[i] = v + (was[5],)
                    continue
            rec = q.g.read(PROJ + PROJ_N * v[1], PROJ_N) if v[1] < 400 else b''
            sh = struct.unpack_from('<h', rec, SHOOTER)[0] if rec else -1
            cur[i] = v + (sh,)
            if gid and sh == gid:
                left[i] = (struct.unpack_from('<i', rec, LEFT)[0], v[2:5])
                his_new.append((v[0], v[2:5], i, v[1], i in renewed, left[i][0]))
            if 0 < sh < q.nent and sh != me and sh not in {s[0] for s in shots}:
                shots.append((sh, v[0]))
        self.own_left = left
        dt = now - self.tick_t if self.tick_t is not None else 0.0
        self.tick_t = now
        gone = [(i,) + self.proj[i][:1] + self.proj[i][2:6] for i in self.proj
                if i not in cur or cur[i][:2] != self.proj[i][:2] or i in renewed]
        self.recent = [r for r in self.recent if now - r[0] < HIT_WAIT] + [(now,) + e[1:6] for e in gone]
        self.near_now = [(v[0],) + v[2:6] for v in cur.values()]
        own_ok = self.own_gid == gid                   # (his suit at the last update too: see own_gid)
        self.own_gid = gid
        try:                                           # (kept whatever a later step does: a fault there must
                                                       # not leave proj an update old, review 14/12/2026)
            if not (own_ok and gid and ON and guest is not None and host is not None and snd_piece and OWN_SHOTS):
                if q.own_snd.later:
                    shot_log('spread', 'dropped %d (suit kept %d, suit %d, guest %d, host %d, piece %d)',
                             len(q.own_snd.later), own_ok, bool(gid), guest is not None, host is not None,
                             bool(snd_piece))
                q.own_snd.later = []                   # (his shot sounds spread later: not after his suit, the
                                                       # mission or the sound piece has gone, review 14/12/2026)
            if not ON or not gid or guest is None or host is None:
                self.ends = []
                return out
            self.heard = [h for h in self.heard if now - h[0] < HEARD] + [(now,) + tuple(s) for s in started]
            made = []
            own_types = set()                                      # (his projectile types made into his shot voice here)
            if snd_piece and OWN_SHOTS:
                own_types = self.own_shots(tab, gid, his_new, now, dt, own_ok)
            for sh, wtype in shots:
                src = self.place(tab, sh)
                if sh == gid and wtype in own_types:
                    continue                                   # (each shot of his, as the game's player path: OWN_SHOTS)
                if src is None or self.busy.get(sh, 0.0) > now:
                    if sh == gid and src is not None:
                        shot_log('skip', 'busy: type %d, his last shot sound plays %.2f s more', wtype,
                                 self.busy[sh] - now)
                    continue
                sound = self.shot_sound(tab, sh, wtype)
                if not sound or self.volume(sound, src, host) > 0 or self.game_has(sound, 2, sh, src):
                    continue                                       # (the game's own, heard at the host's suit)
                if sh == gid:
                    if not snd_piece:
                        continue                                   # (older TN+ coop: his shots are the player's)
                    base = sound - MATE if sound >= OWN_FIRST + MATE else sound
                    self.busy[sh] = now + self.seconds(sound)
                    q.own_snd.queue.append(base)                   # (his own: not placed, coop_own_sound.py)
                    self.made += 1
                    continue
                vol = self.volume(sound, src, guest)
                if vol > 0:
                    made.append((math.dist(src[:3], guest[:3]), sh, sound, src, vol))
            for _, sh, sound, src, vol in sorted(made)[:2]:        # (the game: the two nearest an update)
                self.busy[sh] = now + self.seconds(sound)
                out.append(self.item(sound, 2, sh, src[:3], vol))
            # projectiles gone: their impact, once the effect they leave has had an update to show
            ends, self.ends = self.ends + [(e, fx_born, now) for e in gone], []
            for end, born, t0 in ends:
                if not born and not fx_born and now - t0 < 0.05:
                    self.ends.append((end, born, t0))              # (nothing yet: one more update)
                    continue
                hit = self.impact(end, born + fx_born, tab)
                if hit is None:
                    continue
                sound, most, where = hit
                if self.volume(sound, where, host) > 0 or self.game_has(sound, 1, 0, where):
                    continue
                vol = self.volume(sound, where, guest)
                if vol > 0 and self.playing(sound, game) < most:
                    out.append(self.item(sound, 1, 0, where, vol))
            # units destroyed: their blast (0x28C300), then the game frees them (0x2894A0). Not the squad's suits (one
            # flown out in EVAC MODE leaves without a blast) nor many at once (a mission's end)
            lost = [e for e, u in self.units.items() if (e not in units or units[e][0] != u[0]) and e not in (me, gid)]
            if lost and len(lost) <= LOST_MAX:
                pr = q.g.read(PILOTS, 4 * PILOT_N)
                squad = {struct.unpack_from('<H', pr, PILOT_N * k + 2)[0] for k in range(4)}
                lost = [e for e in lost if e not in squad]
            for e in lost if len(lost) <= LOST_MAX else ():
                u = self.units[e]
                t = self._tables()
                c = u[0]
                if c > 4 or not t['destroy'][c] or (c == 4 and u[4] == NO_BLAST):
                    continue
                sound = t['destroy'][c] + random.randrange(max(1, t['destroy_n'][c]))
                where = u[1:4]
                if self.volume(sound, where, host) > 0 or self.game_has(sound, 1, 0, where):
                    continue
                vol = self.volume(sound, where, guest)
                if vol > 0 and self.playing(sound, game) < DESTROY_MAX:
                    out.append(self.item(sound, 1, 0, where, vol))
            return out
        finally:
            self.proj, self.fx, self.units = cur, fx_now, units

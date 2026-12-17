# The guest's own cockpit sounds, for his window (coop_guest.py sounds, scripts/coop_sound.gd).
# The game plays its player's cockpit sounds (kind 0, not placed) for the host only; the guest's suit is a squadmate's
# to it, and the bridge, not the game, moves it for his jets, Bound and weapon keys. What the host hears as his own in
# the game (measured on the game's voice table, 2026-11-18, mission 30; Uplink_audit_captures/81_sons_invite):
#   - a shot: the weapon's sound (table 0x395128 + 0x24 x type, word +2), kind 0, at its own volume (RESSOUND 2204:
#     2053 -> 110); the laser's (2046) looped while the fire is held. The guest's shots are played by the game as a
#     squadmate's: with TN+ coop's sound piece the squadmates' variant (+13, 0x290694) placed at his suit (kind 2),
#     with older builds the player's (kind 0, his suit's voice +0x82). Both become the player's sound, not placed.
#     Far from the host the game starts none (coop_world_sound.py makes it then).
#   - the jets: 1940 each time their thrust starts again (0x289241: the player's suit, its thrust word +0xA8 going from
#     0 to more): 200 ms after the suit leaves the ground (0x288EF0: its ignition), at once when Space is pressed
#     again in the air (the ignition is not run again), never for the ground kicks; letting Space go (or the game's
#     Space-up drop while it is held) puts the thrust back to 0, landing or an empty pool do not. coop_guest.py jets
#     says when: at each thrust start, its drops' too (the overlapping 1.1 s copies are the steady roar of a hold).
#   - a weapon key: 2023, then the new weapon's selection sound (table word +0), when the slot changes (0x28aa30).
#   - hit (0x287D38 -> 0x287110 -> 0x248FBC, the player's suit only): a sound of the projectile's type (0x359858 + 2 x
#     type: 1999, 2005, 2011...) + one of 3 at random, at volume 120 and the side's pan (the armour part hit: front
#     and back in the middle, back at 100, left 0, right 127); pilot's health under 40 %: the next three (base + 3), at
#     127 in the middle. The guest heard only the impact (2110). hurt() makes them from his armour going down.
# These go to his window on voices 20-22, his shots on 23 (shot_now, an older window ignores them all) with volume
# 255: "the sound's own volume";
# a hit's pan goes in x (kind 0: an older window plays it in the middle). So does his suit's "... depleted" with TN+
# coop6 (coop_target.py), as the suit's voice (kind 4) at the game's 0x4C.
# 14/12/2026, laptop review: TN_COOP_SHOT_VOICE_LOG=1 (off by default) logs the path of his shot voice: each new start
# (coop_world_sound.py own_shots: sound, types, slots, records, range left, how many, sent / gap), the spread ones
# scheduled, due or dropped (why), each send of the voice here (how many 'shot' entries it collapsed) and the skips
# (his suit just taken, sent, gap, merged by distance, sounded already, busy); at most one line per SHOT_LOG_GAP s a
# path, with how many held back since.
import os
import random
import struct
import time
from game_addr import ga

W_SOUNDS, W_REC, W_TYPES = ga(0x395128), 0x24, 18          # weapon types 1-17: +0 selection sound, +2 shot sound
MATE = 13                                               # the squadmates' variant of a shot sound (0x290694)
JET_SOUND, SELECT_SOUND = 1940, 2023
OWN_VOICE0, OWN_VOICES = 20, 4
SHOT_VOICE = OWN_VOICE0 + OWN_VOICES - 1   # his shots' own voice (shot_now): each new one starts it again; the other
                                           # sounds here share the first three (_voice)
OWN_VOL = 255
OWN_KEEP = 1.4                  # s: his longest own sound here (2nd weapon's selection 1994: 1.34 s); a voice started
                                # less long ago may still play
HIT_SOUNDS, HIT_KINDS = ga(0x359858), 34                    # the damaging projectile's type -> the hit's sound (0: none)
HIT_SIDE = {0: (64, 120), 1: (0, 120), 2: (64, 100), 3: (127, 120)}   # armour part (front, left, back, right): pan, volume
PAN_LEFT = 1                    # the game's left (0) sent as 1, as far left in his window: an x of 0 there means no side
HURT, HURT_VOL = 40, 127                                # pilot's health under this %: base + 3, 127, the middle
PARTS = [0x15 + 7 * k for k in range(4)]                # the suit's armour parts (current values, signed words)
HEALTH_PTR = 0x9C
SHOT_LOG = os.environ.get('TN_COOP_SHOT_VOICE_LOG') == '1'
SHOT_LOG_GAP = 0.2                                      # s: one line a path at most this often (5 a second)
_log_t, _log_n = {}, {}                                 # path -> when its last line went, how many held back since


def shot_log(path, msg, *args):
    """SHOT_LOG: one line of his shot voice's path ('start', 'spread', 'send', 'skip'), rate-limited per path"""
    if not SHOT_LOG:
        return
    now = time.time()
    if now - _log_t.get(path, -1e9) < SHOT_LOG_GAP:
        _log_n[path] = _log_n.get(path, 0) + 1
        return
    held = _log_n.pop(path, 0)
    _log_t[path] = now
    print('coop: shot voice %s: %s%s' % (path, msg % args if args else msg,
                                         '  (%d held back)' % held if held else ''), flush=True)


class OwnSounds:
    def __init__(self, g):
        self.g = g
        self.shots = None                               # sound the game plays for his shot -> the player's sound
        self.select = {}                                # weapon type -> its selection sound
        self.hits = None                                # projectile type -> hit sound
        self.armour = None                              # (suit record, his parts) at the last update
        self.queue = []
        self.later = []                                 # (when, sound) of his shots due later (shot_now delay)
        self.n = 0
        self.vo = [(-1e9, 0)] * (OWN_VOICES - 1)       # voices 20-22: (when, sound) of their last start

    def _table(self):
        if self.shots is None:
            self.shots = {}
            r = self.g.read(W_SOUNDS, W_REC * W_TYPES)
            for t in range(1, W_TYPES):
                sel, shot = struct.unpack_from('<2H', r, W_REC * t)
                if 1900 <= shot < 2300:
                    self.shots[shot] = shot
                    self.shots[shot + MATE] = shot
                if 1900 <= sel < 2300:
                    self.select[t] = sel
        return self.shots

    def shot(self, sound, kind, ent, gid, owned):
        """a voice of the game that is his own shot: the player's sound for it, else None. owned: the voice is his
        suit's (+0x82, older TN+ coop builds, kind 0)"""
        if not gid:
            return None
        if kind == 0 and owned:
            return self._table().get(sound, sound)
        if kind in (2, 5) and ent == gid:
            return self._table().get(sound)
        return None

    def jets(self):
        self.queue.append(JET_SOUND)

    def shot_now(self, sound, delay=0.0):
        """a shot of his (the player's sound): on his window's shot voice, which it starts again, as the game's player
        path stops the suit's last shot sound and starts the new one (0x290524; coop_world_sound.py OWN_SHOTS).
        delay: s from now (several shots of his seen in one update: spread, coop_world_sound.py own_shots)"""
        if delay > 0.0:
            self.later.append((time.time() + delay, sound))
        else:
            self.queue.append(('shot', sound))

    def voice(self, sound, vol=0x4C):
        """his suit's voice message (coop_target.py: "... depleted"), as the game plays its player's: the speech kind
        (4), not placed, at the game's volume for it (0x2CEB20), once"""
        self.queue.append((sound, 4, vol, 0))

    def selected(self, wtype):
        self._table()
        self.queue.append(SELECT_SOUND)
        if wtype in self.select:
            self.queue.append(self.select[wtype])

    def hurt(self, suit, kind_of):
        """his armour gone down since the last update (it mends 1 a game update): the game's hit sound, one a hit (a
        blast takes several parts at once, the game still plays one), on the side of the part that lost most. suit:
        his suit's record (0: none); kind_of(): the type of the projectile that hit him (None: none, the game plays
        nothing for another source)"""
        if not suit:
            self.armour = None
            return
        r = self.g.read(suit, 0x30)
        parts = [struct.unpack_from('<h', r, a)[0] for a in PARTS]
        was, self.armour = self.armour, (suit, parts)
        if was is None or was[0] != suit:
            return                                      # (a suit taken: its armour is new to us)
        down = sorted(((b - a, k) for k, (a, b) in enumerate(zip(parts, was[1])) if a < b), reverse=True)[:1]
        if not down:
            return
        kind = kind_of()
        if kind is None:
            return
        if self.hits is None:
            self.hits = struct.unpack('<%dH' % HIT_KINDS, self.g.read(HIT_SOUNDS, 2 * HIT_KINDS))
        base = self.hits[kind] if 0 <= kind < HIT_KINDS else 0
        if not base:
            return
        pct = 100
        p = struct.unpack('<I', self.g.read(suit + HEALTH_PTR, 4))[0]
        if 0x380000 <= p < 0x470000:
            mx, cur = struct.unpack('<HH', self.g.read(p + 1, 4))
            pct = cur * 100 // mx if mx else 100
        for _, k in down:
            if pct < HURT:
                self.queue.append((base + 3 + random.randrange(3), 0, HURT_VOL, 64))
            else:
                pan, vol = HIT_SIDE[k]
                self.queue.append((base + random.randrange(3), 0, vol, max(pan, PAN_LEFT)))

    def _voice(self, sound, now):
        """the voice for one of his sounds: one whose last sound is over, else the one with the oldest jets copy, else
        the oldest: a jets copy (one every ~0.5 s in a hold, 17/12/2026) never cuts a hit's or a weapon key's sound
        while another copy can make room"""
        free = [k for k, (t, s) in enumerate(self.vo) if now - t >= OWN_KEEP]
        jets = [k for k, (t, s) in enumerate(self.vo) if s == JET_SOUND]
        k = min(free or jets or range(len(self.vo)), key=lambda k: self.vo[k][0])
        self.vo[k] = (now, sound)
        return OWN_VOICE0 + k

    def packets(self):
        """'S' starts for the sounds made since the last update (not placed, own volume or a hit's, played once)"""
        out = []
        shot, shots = None, 0
        if self.later:                                  # (his shots due by now, the earliest first: the last one kept)
            now = time.time()
            due = sorted(x for x in self.later if x[0] <= now)
            self.later = [x for x in self.later if x[0] > now]
            self.queue += [('shot', s) for _, s in due]
            if due:
                shot_log('spread', 'due %d %s, %d still later', len(due), [s for _, s in due], len(self.later))
        for q in self.queue:                            # a sound, or (sound, kind, volume, pan: a hit's side in x)
            if isinstance(q, tuple) and q[0] == 'shot':
                shot, shots = q[1], shots + 1           # (several in one update: the last one, the game's player
                continue                                # path keeps only that one too)
            sound, kind, vol, pan = q if isinstance(q, tuple) else (q, 0, OWN_VOL, 0)
            out.append(b'S' + struct.pack('<BHBBBH3f', self._voice(sound, time.time()), sound, kind, 1, vol, 0,
                                          float(pan), 0.0, 0.0))
            self.n += 1
        if shot is not None:
            out.append(b'S' + struct.pack('<BHBBBH3f', SHOT_VOICE, shot, 0, 1, OWN_VOL, 0, 0.0, 0.0, 0.0))
            shot_log('send', 'voice %d sound %d (%d shot entries, %d collapsed)', SHOT_VOICE, shot, shots, shots - 1)
        self.queue = []
        return out

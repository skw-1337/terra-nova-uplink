# The voice of the guest's own suit (its computer: "Jump jet fuel low", "Laser damaged"...), made again by the bridge.
# The game says these for its player's suit only (0x2CEC20, RadioAck: sound 2650 + message), each from a test of
# "is it the player's suit" in the code that changes the value; the guest's suit is a squadmate's to it. Calling the
# game would make the HOST's computer speak, so the bridge watches the same values on the guest's suit, says the same
# messages on the same changes, and his window plays them from his own files (coop_own_sound.py voice: kind 4, the
# game's volume). Read on the English exe, 09/12/2026:
#   - jets (0x289171): while they burn, the fuel (suit +0xAA) going under a fifth of its full (+0xAC): 0x50 "Jump jet
#     fuel low" (it was at or over a fifth before), or 0x51 when it is 0. The bridge burns his fuel itself (jets()):
#     said there.
#   - systems (0x28667F): a hit taking a system (suit +0x31, 4 x 5 bytes: +1 full, +3 now) to 75 % or less: 0x33, the
#     first time in the mission; to 40 % or less: 0x34, and no damage message after it (the game's lock 0x396E1E, one
#     for the player; the guest has his own, back to 0 with each mission).
#   - weapons (0x28FA17): a hit taking a weapon's condition (suit +0x45 + 15 x n: +0 type, +2 condition; full: the
#     type's word at 0x39511C + 0x24 x type) to 0: type x 3 + 1 ("... destroyed"); into its second quarter (from
#     another): type x 3 ("... damaged"). Only hits change that word.
#   - "... depleted" (type x 3 + 2) already comes from TN+ coop's cave (coop_target.py): it goes through the same line.
# As the game: one message at a time, one already said or waiting is not added, 6 waiting at most (0x442DE8). Silent
# where the game is: mission 0x27, after the mission's end (0x35B77C), voices off or no voice slot (coop_target.py).
# TN_COOP_VOICE=0: none of these (the "depleted" alone, as before).
import os, struct, time
from game_addr import ga

ON = os.environ.get('TN_COOP_VOICE') != '0'
VOICE0 = 2650
FUEL, FUEL_FULL = 0xAA, 0xAC
SYSTEMS, SYS_N, SYS_REC = 0x31, 4, 5
WEAPONS, WPN_N, WPN_REC, WPN_FULL, WPN_TREC = 0x45, 4, 15, ga(0x39511C), 0x24
MISSION, NO_VOICE_MISSION, VOICE_HUSH, VOICE_SLOTS, SPEECH = ga(0x359708), 0x27, ga(0x35B77C), ga(0x35982D), ga(0x35DA84)
CLOCK = ga(0x446AE8)                        # the game's clock: back to its start when a mission is played again (coop_guest.py)
QUEUE_MAX, GAP = 6, 2.6                 # (no length of the sample here: the longest of these lines is about 2.4 s)


class SuitVoice:
    def __init__(self, g, say):
        self.g, self.say = g, say           # say(sound): to his window (coop_own_sound voice)
        self.queue, self.playing, self.until = [], None, 0.0
        self.mission, self.lock, self.clock = None, 0, 0
        self.suit = None
        self.systems = self.weapons = None

    def quiet(self):
        g = self.g
        return struct.unpack('<I', g.read(MISSION, 4))[0] == NO_VOICE_MISSION or g.read(VOICE_HUSH, 4) != bytes(4) or \
            not g.read(VOICE_SLOTS, 1)[0] or not g.read(SPEECH, 1)[0] & 1

    def add(self, m, why=''):
        if m == self.playing or m in self.queue or len(self.queue) >= QUEUE_MAX:
            return
        self.queue.append(m)
        print('coop voice: message %d (%s)' % (m, why), flush=True)

    def fuel(self, before, after, full):
        """the bridge burnt his jets' fuel from before to after (full: the suit's +0xAC)"""
        if not ON or after >= full // 5:
            return
        if after == 0:
            self.add(0x51, 'fuel out')
        elif before >= full // 5:
            self.add(0x50, 'fuel low')

    def tick(self, suit):
        """each update: suit = his suit's record (0: none) -> the hits' messages, and the one to say now"""
        if not ON:
            return
        g = self.g
        try:
            m = struct.unpack('<I', g.read(MISSION, 4))[0]
            c = struct.unpack('<I', g.read(CLOCK, 4))[0]
            if m != self.mission or c < self.clock:         # (a new mission, or the same one again: its clock went back)
                self.mission, self.lock, self.queue = m, 0, []
            self.clock = c
            if suit != self.suit:
                self.suit, self.systems, self.weapons = suit, None, None    # (a suit taken: its values are new)
            if suit:
                r = g.read(suit + SYSTEMS, WEAPONS + WPN_N * WPN_REC - SYSTEMS)
                sy = [struct.unpack_from('<HH', r, SYS_REC * k + 1) for k in range(SYS_N)]
                wo = WEAPONS - SYSTEMS
                wp = [(r[wo + WPN_REC * k], struct.unpack_from('<h', r, wo + WPN_REC * k + 2)[0]) for k in range(WPN_N)]
                if self.systems is not None:
                    for (full, now), (_, was) in zip(sy, self.systems):
                        if full and now < was and self.lock < 2:
                            pct = now * 100 // full
                            if pct <= 40:
                                self.lock = 2
                                self.add(0x34, 'a system at %d %%' % pct)
                            elif pct <= 75 and self.lock == 0:
                                self.lock = 1
                                self.add(0x33, 'a system at %d %%' % pct)
                if self.weapons is not None:
                    for (t, now), (t0, was) in zip(wp, self.weapons):
                        if t != t0 or not 1 <= t <= 17 or not now < was:
                            continue
                        full = struct.unpack('<h', g.read(WPN_FULL + WPN_TREC * t, 2))[0]
                        if full <= 0:
                            continue
                        if now <= 0:
                            self.add(t * 3 + 1, 'weapon %d destroyed' % t)
                        elif max(was, 0) * 4 // full != now * 4 // full and now * 4 // full == 1:
                            self.add(t * 3, 'weapon %d damaged' % t)
                self.systems, self.weapons = sy, wp
            now = time.time()
            if self.queue and now >= self.until:
                m = self.queue.pop(0)
                self.playing, self.until = m, now + GAP
                if not self.quiet():
                    self.say(VOICE0 + m)
            elif now >= self.until:
                self.playing = None
        except (OSError, struct.error):
            pass

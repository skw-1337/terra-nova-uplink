# The co-op guest's shot at the unit he has locked, and his weapon's "... depleted" (coop_guest.py), with the TN+ coop
# build 1.2.3-coop6 and later (its cave: TerraNovaCoop/coop_cave.py).
#
# The target. The player's fire (0x269E7C -> 0x2CD254) hands the game's fire 0x28A878 its lock (word 0x35A93C) as the
# target entity while the crosshair is on that unit; the game (0x28F0B4) then aims at the unit itself (0x298864) and
# gives the projectile its target (0x2D9DC4): his missile at a unit is lofted (5 units up, 4.3 s over 22 units). The
# older caves pushed 0: the guest's missile at his locked unit flew flat at its point and met the ground after 3.4
# units (01/12/2026). coop6 pushes the word G_TENT instead (when it is a living unit, else 0): the bridge writes there
# his lock while his shot aims at it and his crosshair is on its box as the game's rule has it (coop_guest.on_box),
# else 0, each frame with the aim point. The game then hits that unit itself, as
# it does for the host's shot (coop_unit_hits.py hands the game a hit only for his other shots). Not in versus (1v1):
# there his shots at the host stay as they were (coop_guest.versus_hits). TN_COOP_TARGET=0: 0 always (as before).
#
# The voice. The game's fire raises "... depleted" (0x28F7B4: 3 x weapon + 2, sound 2650 + it) for its player's suit,
# which is the guest's while the cave fires for him: the host heard the guest's as his own. coop6 keeps that message
# for the bridge instead (G_VOICE, and G_VOICE_N counts them), which plays it in the guest's window only, as the game
# plays its player's: the suit's voice, unplaced, at the game's 0x4C (0x2CEB20), once; nothing in mission 0x27 or
# while 0x35B77C is set (0x2CEC20), nor with the game's voices or speech off (0x35982D, bit 0 of 0x35DA84). With an
# older TN+ coop build the game still plays it as the host's and coop_guest.voice_mine passes it on, as before.
import os, struct
from game_addr import ga

G_TENT = 0x46C05C                  # the target entity of his shot (word; 0: none)
G_VOICE, G_VOICE_N = 0x46C05E, 0x46C05F
VOICE_PIECE = 0x28F7CA             # coop6: a call into the cave (the game's own: E8 51 F4 03 00, call 0x2CEC20)
CAVE, CAVE_END = 0x46B040, 0x46C000
VOICE0, VOICE_VOL = 2650, 0x4C
MISSION, NO_VOICE_MISSION, VOICE_HUSH = ga(0x359708), 0x27, ga(0x35B77C)
VOICE_SLOTS, SPEECH = ga(0x35982D), ga(0x35DA84)
ON = os.environ.get('TN_COOP_TARGET') != '0'


class GuestTarget:
    def __init__(self, g, say=print):
        self.g, self.say = g, say
        self.on = ON
        self.piece = None              # the coop6 cave's pieces in the game (None: not looked yet)
        self.seen = None               # the cave's count of his voices when last looked
        self.last = 0                  # (the last target said in the log)

    def cave6(self):
        """the TN+ coop build's cave has the target word and keeps his voice (coop6 and later): looked once, once
        the co-op code is in place"""
        if self.piece is None:
            r = self.g.read(VOICE_PIECE, 5)
            self.piece = r[0] == 0xE8 and CAVE <= VOICE_PIECE + 5 + struct.unpack_from('<i', r, 1)[0] < CAVE_END
            self.say('coop : his shot at his lock', 'carries it as the target, his "depleted" is his own (TN+ coop6)'
                     if self.piece else 'has no target (older TN+ coop build)', flush=True)
        return self.piece

    def aim(self, ent, versus=False):
        """his shot's target for the cave this frame: his lock while his shot aims at it, else 0. True when the game
        has it (it then hits that unit itself)"""
        ent = ent if self.on and not versus else 0
        self.g.write(G_TENT, struct.pack('<H', ent))
        if ent and ent != self.last:
            self.last = ent
            self.say('guest: his shot\'s target %d%s' % (ent, '' if self.cave6() else ' (not used: older TN+ coop)'),
                     flush=True)
        return bool(ent) and self.cave6()

    def voices(self):
        """the sounds of his weapon's voice messages the cave kept from the host since the last look (coop6)"""
        g = self.g
        if not self.cave6():
            return []
        n = g.read(G_VOICE_N, 1)[0]
        if self.seen is None or n == self.seen:
            self.seen = n
            return []
        self.seen = n
        m = g.read(G_VOICE, 1)[0]
        quiet = struct.unpack('<I', g.read(MISSION, 4))[0] == NO_VOICE_MISSION or g.read(VOICE_HUSH, 4) != bytes(4) or \
            not g.read(VOICE_SLOTS, 1)[0] or not g.read(SPEECH, 1)[0] & 1
        self.say('guest: his suit\'s voice %d (message %d)%s' % (VOICE0 + m, m, ', silent as the game' if quiet else
                 ', in his window only'), flush=True)
        return [] if quiet else [VOICE0 + m]

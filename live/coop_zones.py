# Co-op: the guest's suit seen by the mission's zones (English exe, read 02/12/2026).
# A mission's script hears of a group coming into a zone or leaving it (event 110; mission 30: "That's the ship, team"
# when a squad group enters the pickup zone 31). The game's zone test (0x253814, at the start of each AI pass) takes a
# group's place from its record (0x3804F0 + 0x170 g: +0x12 x, +0x14 y, whole units), the player's own group excepted
# (his entity's place). The game keeps that place on its members in the group's update (0x2563D0 -> 0x2571D8: the
# first member's place, or their average) only while the group stands (its state, byte +0x37, under 2); in its other
# states (2, 4) the group is left to its brains, and TN+ coop's code skips the brain of the suit the guest drives (its
# AI hook, 0x249EFC). His group's place then stays behind wherever he goes: measured in mission 30 (02/12/2026, the
# guest walking to the pickup), state 4 for a minute, the place up to 22 units off his suit; in step 1 it was stuck on
# the host's place while the guest stood alone in zone 31, no line (2 runs in 5). So while he drives a suit that is
# alone in its group, its place is kept on his suit here each tick, as 0x2571D8 keeps a standing group's (the same
# whole units). Nothing else of the group is written; a group he shares with others is left to the game (keep_apart,
# coop_squad.py, soon gives him one of his own). TN_COOP_ZONES=0: not done (as before).
import os, struct

GROUPS, GROUP_N, BRAINS, BRAIN_N, AI_MAX = 0x3804F0, 0x170, 0x3832F0, 0x14E, 0x3C
G_USED, G_COUNT, G_PLACE, G_STATE = 0x00, 0x10, 0x12, 0x37
ON = os.environ.get('TN_COOP_ZONES') != '0'


class ZonePlace:
    def __init__(self, guest, log=print):
        self.guest, self.log = guest, log
        self.on = ON
        self.said = None                  # (suit, group, its state) last told
        self.stale = False                # the group's place was off his suit by more than a unit (told once a time)
        self.writes = 0

    def tick(self):
        """each tick while he drives a suit (coop_guest.py step, state OK)"""
        gu = self.guest
        if not gu.gid:
            return
        g, d = gu.g, gu.master - 0x3C3240
        b = g.read(gu.master + 0x25 * gu.gid + 0x21, 1)[0]     # his suit's brain
        if not 0 < b < AI_MAX:
            return
        grp = g.read(BRAINS + d + BRAIN_N * b + 6, 1)[0]
        if not 0 < grp < 32:
            return
        a = GROUPS + d + GROUP_N * grp
        r = g.read(a, G_STATE + 1)
        if not r[G_USED]:
            return
        x, y = (v >> 16 for v in struct.unpack('<2i', g.read(gu.master + 0x25 * gu.gid + 0x0F, 8)))
        place = struct.unpack_from('<2h', r, G_PLACE)
        alone = r[G_COUNT] == 1
        key = (gu.gid, grp, r[G_STATE], alone)
        if key != self.said:
            self.said = key
            self.log('coop zones: suit %d in AI group %d (state %d, %d brain%s), its place (%d, %d), the suit at (%d, %d)%s' % (
                gu.gid, grp, r[G_STATE], r[G_COUNT], '' if alone else 's', place[0], place[1], x, y,
                '' if self.on else ' [kept by the game only: TN_COOP_ZONES=0]'))
        off = abs(place[0] - x) > 1 or abs(place[1] - y) > 1
        if off and not self.stale:
            self.log('coop zones: group %d\'s place (%d, %d) is off the guest\'s suit (%d, %d), group state %d%s' % (
                grp, place[0], place[1], x, y, r[G_STATE], ': kept on his suit' if self.on and alone else ''))
        self.stale = off
        if self.on and alone and place != (x, y):
            g.write(a + G_PLACE, struct.pack('<2h', x, y))
            self.writes += 1

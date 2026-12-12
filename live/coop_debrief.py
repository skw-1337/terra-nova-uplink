# The co-op guest's debriefing: the game's own mission statistics, read on the host, sent to the guest's window
# (scripts/coop_debrief.gd draws them once the mission is over). Read only: nothing written in the game.
# The game (English exe, read 08-09/12/2026): a block of 0x846 bytes, pointed to by [0x440978], cleared as a mission
# begins (0x2C6350) and kept until the next one:
#   +0x128 x k  the line of squad member k (k = his channel, 0 = the player): +0 state (0 fit, 1 wounded = under 75 %,
#               2 dead, 3), +1 pilot, +2 hits (u16), +6 shots, +8 kills, +0xA assists (counted by 0x2C6FA4, 0x2C6FD8,
#               0x2C701C from the shooter's entity: the guest's shots leave from his suit, so they are his)
#   +0x4A0 members (u16), +0x4A2 the mission's time in seconds (filled at its end, 0x2C68E8, only when it ends without
#   the player's death, an abort or a walk off the map), +0x806 the three objectives in use, +0x809 their states (2
#   open, 1 complete, 4 failed or aborted, 3), +0x80C the second each was completed, +0x81C won, +0x82B health of
#   each member in %, +0x842 the mission played (MISSn).
# Which line is the guest's: the game's squad list (4 x 0x32 at 0x391E50: +0 in use, +2 entity, +6 pilot, +7 channel;
# its 0x2665E8 finds a shooter's channel there). The guest's suit is looked up there while the mission plays, and the
# last one he had is kept for after it (the list goes with the mission).
#   'DBF' + version (1) + flags (u8: 1 the game wrote its end of mission, 2 the host is down, 4 he aborted) + mission
#   (u16) + time (u32) + won (u8) + objectives in use (3) + their states (3) + their times (3 x u32) + members (u8) +
#   the guest's line (i8, -1 not known) + per member: state, pilot (u8), hits, shots, kills, assists (u16), health (u8), 0
# Sent once a second while the host's game is past the mission (host_state AFTER), to the same port as 'HST'. An older
# guest window drops it; an older host sends none (the window then keeps its one line).
import os, struct, time
from game_addr import ga

ON = os.environ.get('TN_COOP_DEBRIEF') != '0'      # (0: none sent, as before)

STATS, BLOCK, ROW = ga(0x440978), 0x846, 0x128
SQUAD, SQUAD_N, SQUAD_SZ = ga(0x391E50), 4, 0x32
EVERY = 1.0


class Debrief:
    def __init__(self, g):
        self.g = g
        self.row, self.mission, self.sent_t = -1, 0, 0.0

    def _block(self):
        p = struct.unpack('<I', self.g.read(STATS, 4))[0]
        if not 0x380000 <= p < 0x1C00000:
            return None
        return self.g.read(p, BLOCK)

    def watch(self, gid, mission):
        """while the mission plays: the guest's line, from the game's squad list"""
        if mission != self.mission:
            self.mission, self.row = mission, -1
        if not gid:
            return
        t = self.g.read(SQUAD, SQUAD_N * SQUAD_SZ)
        for i in range(SQUAD_N):
            e = t[i * SQUAD_SZ:(i + 1) * SQUAD_SZ]
            if struct.unpack_from('<H', e, 0)[0] and struct.unpack_from('<H', e, 2)[0] == gid and e[7] < SQUAD_N:
                if self.row != e[7]:
                    print('coop debriefing: guest suit %d is line %d' % (gid, e[7]), flush=True)
                self.row = e[7]
                return

    def packet(self, down, aborted):
        b = self._block()
        if b is None:
            return None
        n = min(struct.unpack_from('<H', b, 0x4A0)[0], SQUAD_N)
        secs = struct.unpack_from('<I', b, 0x4A2)[0]
        mission = struct.unpack_from('<I', b, 0x842)[0]
        if not 0 < mission < 0x10000 or n == 0:
            return None
        flags = (1 if secs else 0) | (2 if down else 0) | (4 if aborted else 0)
        out = b'DBF' + struct.pack('<BBHIB', 1, flags, mission, secs, b[0x81C]) + b[0x806:0x809] + b[0x809:0x80C]
        out += b[0x80C:0x818] + struct.pack('<Bb', n, self.row if self.row < n else -1)
        for k in range(n):
            r = b[k * ROW:k * ROW + 0xC]
            hp = struct.unpack_from('<I', b, 0x82B + 4 * k)[0]
            out += bytes([r[0], r[1]]) + r[2:4] + r[6:8] + r[8:10] + r[10:12] + bytes([min(hp, 255), 0])
        return out

    def step(self, hs, gid, send):
        """each pass of the bridge's guest: hs the HostState (host_state.py), send to the guest's window"""
        import host_state
        try:
            if hs.state in (host_state.MISSION_ON, host_state.PAUSED):
                self.watch(gid, struct.unpack('<I', self.g.read(host_state.MISSION, 4))[0])
            elif hs.state == host_state.AFTER:
                now = time.time()
                if now - self.sent_t >= EVERY:
                    self.sent_t = now
                    pk = self.packet(hs.down, hs.aborted)
                    if pk:
                        send(pk)
        except (OSError, struct.error):
            pass
        except Exception as ex:                                # (never the bridge: said once)
            if not getattr(self, 'said_err', False):
                self.said_err = True
                print('coop debriefing: %r' % ex, flush=True)

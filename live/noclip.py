# Noclip, Uplink's side: the player's suit flown through everything (the launcher's Cheats, TN_CHEATS=1; a solo
# mission only). Terra Nova Plus has one on its own key (U unless changed), but it only reads the keyboard while the
# game's own window is in front: behind Uplink's it never sees the key. This is the same flight, done by the bridge
# with the keys Uplink's window sends it ('K' packets: the keys the player holds).
#
# How (as TN+ does it, src/TNPlus.cs): the suit's real place is its physics state, of which the entity table's place
# (x, y, z at +0x0F, +0x13, +0x17 of its entry, 16.16) is a copy divided by 6. The state is found without writing
# anything: every block of the game's memory whose x (+0), y (+16) and height (+32) are the entity's, times 6, with
# small speeds next to them (+4, +8, +20, +24, +36, +40). While the flight is on, its place and a speed of zero are
# written in each of them at every pass of the bridge: the game's own physics no longer moves the suit (but for the
# ground, which it keeps the suit above, and its ceiling some 30 units over the ground: the flight goes through
# buildings, rocks and trees, and over the hills).
#   the key (TN+'s noclip key): on / off, in a mission; off by itself when the mission ends or a co-op guest comes
#   Forward / Back / Sidestep left / right (the player's own keys for them): fly, along the suit's heading
#   Space / Left Ctrl: up / down (as high as the game lets a suit go); Left Shift: four times faster
# Its news for Uplink's window: tell(code), see NEWS.
import math, os, struct

PHYS = 6 * 65536                    # a unit of the world in the physics state
MAP_MIN, MAP_MAX = 8.0, 504.0       # the map is 512 wide: not into its last cells (the game deletes a suit there)
SPEED, FAST = 15.0, 4.0             # units a second; with Left Shift
GAP, GAP_TABLE = 5.0, 20.0          # the state / the entity table that far from the flight: no longer the suit's
PAUSED = 0.3                        # the game's clock still for that long: paused
LIFT, LATELY = 0.05, 0.15           # the state that much higher than every height written in that many seconds: the ground
CEIL_NEAR, CEIL_WAIT, CEIL_FAR = 0.3, 0.2, 3.0   # the entity table that much lower than the flight: the game's ceiling
ON, OFF, NOT_IN_MISSION, NOT_IN_COOP, ENDED = 1, 0, 2, 3, 4
NEWS = {ON: 'Noclip ON', OFF: 'Noclip OFF', NOT_IN_MISSION: 'Noclip: only in a mission',
        NOT_IN_COOP: 'Noclip: not in co-op', ENDED: 'Noclip OFF'}
SPACE, LCTRL, LSHIFT = 0x39, 0x1D, 0x2A


def keys_from(spec, default=(0x11, 0x2D, 0x2C, 0x2E)):
    """the launcher's TN_NOCLIP_KEYS: the player's Forward, Back, Sidestep left, Sidestep right, PC scancodes in hex
    (E0xx: a key of the grey block), a comma between them; the game's own (W, X, Z, C) where it does not say"""
    out = list(default)
    for i, part in enumerate((spec or '').split(',')[:4]):
        try:
            v = int(part.strip(), 16)
            if v > 0: out[i] = v
        except ValueError:
            pass
    return tuple(out)


def blocks(ram, entry):
    """the physics blocks of the entity whose table entry is at `entry` (addresses in `ram`, the game's memory from 0)"""
    import numpy as np
    mx, my, mz = struct.unpack_from('<iii', ram, entry + 0x0F)
    found = []
    for al in range(4):
        a = np.frombuffer(ram, '<i4', (len(ram) - al) // 4, al).astype(np.int64)
        for k in np.nonzero(np.abs(a[:-11] - 6 * mx) < PHYS * 0.15)[0]:
            k = int(k)
            if abs(int(a[k + 4]) - 6 * my) >= PHYS * 0.15 or abs(int(a[k + 8]) - 6 * mz) >= PHYS * 12: continue
            if any(abs(int(a[k + o])) >= 100 * 65536 for o in (1, 2, 5, 6, 9, 10)): continue
            found.append(al + 4 * k)
    return sorted(found)


class Noclip:
    def __init__(self, g, keys, tell=None, log=print):
        self.g, self.tell, self.log = g, tell or (lambda code: None), log
        self.fwd, self.back, self.left, self.right = keys
        self.on = False
        self.blocks = []
        self.x = self.y = self.z = 0.0
        self.t = self.clock_t = 0.0
        self.gap_t = self.clock = self.low_t = None
        self.table_dz = 0.0
        self.zs = []                                   # the heights written lately: (when, height)
        self.seen = [0, 0.0, 0, 0, 0, 0]               # for the log: lifts, the sum, passes paused, passes, passes elsewhere, lowerings
        self.trace = bool(os.environ.get('TN_DEBUG_NOCLIP'))
        self.trace_held = set()

    def _say(self, code, why=''):
        self.log('noclip: %s%s' % (NEWS[code], (' (%s)' % why) if why else ''))
        self.tell(code)

    def _stop(self, code, why=''):
        self.on, self.blocks = False, []
        self.log('noclip: %d passes, lifted by the ground %d times, lowered by the ceiling %d times (%.2f in all), %d passes paused, %d with the suit elsewhere' %
                 (self.seen[3], self.seen[0], self.seen[5], self.seen[1], self.seen[2], self.seen[4]))
        self._say(code, why)

    def press(self, entry, in_mission, solo, now):
        """the key: on / off"""
        if self.on:
            return self._stop(OFF)
        if not solo:
            return self._say(NOT_IN_COOP)
        if not in_mission:
            return self._say(NOT_IN_MISSION)
        found = blocks(self.g.snapshot(), entry)
        if not 1 <= len(found) <= 12:                  # (TN+ and the tests' teleport see 1 to 4 of them)
            return self._say(NOT_IN_MISSION, '%d physics blocks' % len(found))
        b = found[0]
        self.x, self.y, self.z = (struct.unpack('<i', self.g.read(b + o, 4))[0] / PHYS for o in (0, 16, 32))
        self.blocks, self.on, self.t, self.clock_t, self.gap_t, self.clock = found, True, now, now, None, None
        self.zs, self.low_t = [(now, self.z)], None
        self.table_dz = self.z - struct.unpack('<i', self.g.read(entry + 0x17, 4))[0] / 65536   # (0, or what the table had less)
        self.seen = [0, 0.0, 0, 0, 0, 0]
        self._say(ON, '%d blocks, at %.1f %.1f, height %.1f' % (len(found), self.x, self.y, self.z))

    def tick(self, entry, in_mission, solo, held, now, clock=None):
        """every pass of the bridge; held: the scancodes the player holds; clock: the game's own (it stands still
        while the game is paused: the suit then stays where it is)"""
        if not self.on: return
        if not solo:
            return self._stop(NOT_IN_COOP)
        if not in_mission:
            return self._stop(ENDED, 'the mission ended')
        g = self.g
        # the mission ended or began again (a save loaded): the state is no longer where the flight is, or the entity
        # table no longer follows it. Nothing is written from the first pass that sees it; off after a quarter second
        st = g.read(self.blocks[0], 36)
        bx, by = struct.unpack_from('<i', st, 0)[0] / PHYS, struct.unpack_from('<i', st, 16)[0] / PHYS
        mx, my = (struct.unpack('<i', g.read(entry + o, 4))[0] / 65536 for o in (0x0F, 0x13))
        if abs(bx - self.x) > GAP or abs(by - self.y) > GAP or abs(mx - self.x) > GAP_TABLE or abs(my - self.y) > GAP_TABLE:
            if self.gap_t is None: self.gap_t = now
            elif now - self.gap_t > 0.25:
                return self._stop(ENDED, 'the suit is elsewhere')
            self.t = now
            self.seen[4] += 1
            return
        self.gap_t = None
        # The game keeps a suit over the ground, and shows it no higher than about 30 units over it (measured
        # 03/12/2026: Space held, the suit stopped there; flown sideways from there over falling ground, it came down
        # with it). The flight follows both: where the game has the suit is where Space and Left Ctrl go on from.
        # Without it the flight's own height went on through the ground or the ceiling, unseen, and the way back was a
        # dead time (a quarter of a second for 4 units).
        # - the ground: the game lifts the state itself. The height read there is the game's own only when it is over
        #   every height written lately (the game also writes back the one it read a moment before);
        # - the ceiling: the state keeps the flight's height, the entity table has the suit lower. The table is a
        #   frame late: while climbing it is lower anyway, by less than CEIL_FAR; not climbing, lower for CEIL_WAIT
        #   seconds is the ceiling.
        up = (SPACE in held) - (LCTRL in held)
        bz = struct.unpack_from('<i', st, 32)[0] / PHYS
        mz = struct.unpack('<i', g.read(entry + 0x17, 4))[0] / 65536 + self.table_dz
        while self.zs and now - self.zs[0][0] > LATELY: self.zs.pop(0)
        lately = [self.z] + [z for _, z in self.zs]
        if bz > max(lately) + LIFT:
            self.seen[0] += 1; self.seen[1] += bz - self.z
            if self.trace: self.log('noclip: lifted by the game %.3f -> %.3f (lately %s)' % (self.z, bz, ' '.join('%.2f' % z for z in lately[-4:])))
            self.z = bz
        elif self.z - mz > CEIL_FAR or (up <= 0 and self.z - mz > CEIL_NEAR):
            if self.low_t is None: self.low_t = now
            if self.z - mz > CEIL_FAR or now - self.low_t > CEIL_WAIT:
                self.seen[5] += 1; self.seen[1] += self.z - mz
                if self.trace: self.log('noclip: the ceiling %.3f -> %.3f' % (self.z, mz))
                self.z, self.low_t = mz, None
        else:
            self.low_t = None
        if clock != self.clock:
            self.clock, self.clock_t = clock, now
        dt, self.t = min(max(now - self.t, 0.0), 0.1), now
        if clock is not None and now - self.clock_t > PAUSED:
            dt = 0.0                                   # (paused: the entity table would not follow)
            self.seen[2] += 1
        self.seen[3] += 1
        if self.trace and set(held) != self.trace_held:
            self.trace_held = set(held)
            self.log('noclip: %.3f held %s' % (now % 1000, ' '.join('%X' % k for k in sorted(held)) or '-'))
        v = SPEED * (FAST if LSHIFT in held else 1.0) * dt
        ahead = (self.fwd in held) - (self.back in held)
        side = (self.right in held) - (self.left in held)
        hd = struct.unpack('<H', g.read(entry + 0x1B, 2))[0] / 65536 * 2 * math.pi
        was = (self.x, self.y)
        self.x += (ahead * math.cos(hd) - side * math.sin(hd)) * v      # (the engine's y points south)
        self.y += (ahead * math.sin(hd) + side * math.cos(hd)) * v
        self.z += up * v
        self.x = max(MAP_MIN, min(MAP_MAX, self.x))
        self.y = max(MAP_MIN, min(MAP_MAX, self.y))
        self.zs.append((now, self.z))
        px, py, pz = (struct.pack('<ii', int(c * PHYS), 0) for c in (self.x, self.y, self.z))
        # the place and a speed of zero; the rest is left alone. Each block is looked at first, like the first one
        # above: one that no longer holds the flight's place is no longer the suit's (the game gave its memory to
        # something else) and is never written again
        for b in self.blocks[1:]:
            s2 = g.read(b, 20)
            if abs(struct.unpack_from('<i', s2, 0)[0] / PHYS - was[0]) > GAP or abs(struct.unpack_from('<i', s2, 16)[0] / PHYS - was[1]) > GAP:
                self.blocks = [k for k in self.blocks if k != b]
                self.log("noclip: the block at %#x no longer holds the suit's place: left alone (%d left)" % (b, len(self.blocks)))
        for b in self.blocks:
            g.write(b, px); g.write(b + 16, py); g.write(b + 32, pz)

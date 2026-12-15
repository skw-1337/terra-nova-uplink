"""The squadmates' own pace while they run after the player from far behind.

Every body the game moves has a record (0xA0 bytes, 96 of them); its dword +0x64 is how strongly it is driven towards
the speed its legs ask for: 0xB333 (0.7, 16.16) for all. A squadmate far behind has it at RAISED, and back as he comes
near, fights or climbs. His legs, his way and what he aims at stay the game's: he only gains ground faster.

The body of an entity: its handle (entity record +0x22), then the slot in the handles' table. The game keeps the
bodies packed, so a body can change slot at any instant (somebody dies): the handle and the slot are read again after
each write, and at each look all 96 bodies are gone through: RAISED on a body that is not one of ours is put back.
The only value ever replaced is the game's own 0xB333, the only one ever put back is ours."""
import atexit
import struct

from game_addr import ga

OWN, RAISED = 0xB333, 0x16666
SLOTS, BODIES = ga(0x44B9E4), ga(0x44F2EC)
NBODY, LBODY, DRIVE = 0x60, 0xA0, 0x64


class Pace:
    def __init__(self, g, master, log=print, raised=RAISED):
        self.g, self.master, self.log, self.raised = g, master, log, raised
        self.on = set()            # the squadmates whose body is raised now
        self.n = [0, 0]            # writes, strays put back
        self.idle = 0
        self.scan(set())           # (left by a bridge that was stopped dead)
        atexit.register(self.off)

    def slot(self, e):
        s = struct.unpack('<I', self.g.read(SLOTS + 4 * self.g.read(self.master + 0x25 * e + 0x22, 1)[0], 4))[0]
        return s if s < NBODY else None

    def _swap(self, s, old, new):
        """the body in slot s from old to new; whether it was old"""
        a = BODIES + LBODY * s + DRIVE
        if struct.unpack('<I', self.g.read(a, 4))[0] != old: return False
        self.g.write(a, struct.pack('<I', new))
        return True

    def scan(self, mine):
        """the raised bodies that are not in the slots `mine`: back to the game's own"""
        t = self.g.read(BODIES, LBODY * NBODY)
        for s in range(NBODY):
            if s not in mine and struct.unpack_from('<I', t, LBODY * s + DRIVE)[0] == self.raised:
                if self._swap(s, self.raised, OWN): self.n[1] += 1

    def step(self, who):
        """who: the squadmates (entities) to be raised now, everybody else as the game has it"""
        who = set(who)
        if not who and not self.on:
            self.idle += 1
            if self.idle % 10 == 0: self.scan(set())   # (a save made while one of them was raised, now loaded)
            return
        mine = set()
        for e in who:
            s = self.slot(e)
            if s is None: continue
            if self._swap(s, OWN, self.raised):
                self.n[0] += 1
                if self.slot(e) != s:                  # (the bodies were packed meanwhile: somebody else's now)
                    self._swap(s, self.raised, OWN)
                    continue
            mine.add(s)
        self.scan(mine)
        self.on = who

    def off(self):
        try: self.scan(set())
        except Exception: pass
        self.on = set()

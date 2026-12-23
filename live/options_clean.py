# The 3D's vertex index table cleaned after a game screen was drawn over it (14/12/2026: illegal memory accesses at
# the first frames of the mission that follows one where the game's Options screen was opened, 96 at each try).
# The game's 3D takes three tables from its stack allocator for each picture ("mov eax, size / call alloc /
# mov [x], eax" three times, EN 0x2ADF00, FR 0x2ADEF0) and gives them back after it: the index table (EN [0x438C34];
# 0x4000 bytes in the plain game, 0x10000 with Terra Nova Plus), the points (39 bytes each) and the polygon list.
# It gets the same addresses each time and never clears them. Its Options screen, opened in a mission, takes its
# 640 x 480 picture from the same allocator, at the same place; once it is closed the 3D's index table holds the
# picture's pixels. The terrain code writes the index of each vertex it draws (0x2AE6AA) and the polygons read them
# back (0x2B1947: index * 39 + points); a model that reads a slot not written that frame gets pixels as an index
# (0xF9F9F9 * 39: far outside the game's memory).
# Here, read and written from outside the game:
#   - the allocator's top is watched (20 times a second, 5 small reads). The 3D takes its tables for each picture
#     and gives them back: in a mission the top goes up and down, and a small block of the game's own passes over
#     the table's first bytes between two pictures (seen 2 looks in 100). The same top between the index table's
#     start and the tables' end four looks in a row, in a mission: something holds that memory (the Options screen:
#     its picture stays there as long as it is open; the full-screen MFDs, mission info and objectives do not);
#   - once it no longer does, the same top twice in a row, either at or past the tables' end (a picture being
#     drawn: the tables are the 3D's own) or at or below the table's start (the memory is free: between two
#     pictures, or the mission was left from the Options screen), the table is read and, if anything is in it,
#     zeros are written over it: what a table never drawn over holds. Once per screen left.
# The same screen opened before a mission (23/12/2026: O at the first outfitting, where the start screen says that the
# difficulty is; some 500 illegal accesses in the first pictures of the first mission, most of them writes). The menus
# hold nothing in that allocator, not one byte (measured from the main menu to the mission's first picture): a picture
# of 640 x 480 at its very bottom for four looks is a screen's, and the memory is clean again before the mission asks
# for it. Before a first mission the tables' pointers are zero, they have no place yet: then all that the picture
# covered is written over, only while nobody holds any of it.
# Zeros in the middle of a frame: a polygon whose vertex was written before and read after takes point 0 for that
# one picture (a point of the game's own table: no wild address); the terrain writes its indexes anew each frame.
# The size written: the set-up code's own size, read from the game as it runs (TN+ changes it), never past the
# points table that follows, never outside the allocator's memory. Every address comes from the game's code (the
# set-up's signature, its allocator call), so the English and French games are served alike; none found: off.
# TN_OPTIONS_CLEAN=0: nothing at all.   test_options_clean.py
import os, re, struct

ON = os.environ.get('TN_OPTIONS_CLEAN', '1') != '0'
PERIOD = 0.05
HELD = 4                             # looks in a row with the same top on the tables: a screen, not a passing block
PICTURE = 640 * 480                  # what a game screen takes there, a byte for each of its pixels
MAX_SIZE = 0x40000                   # (an index table larger than this is not believed)
_SETUP = re.compile(b'\xb8(....)\xe8(....)\xa3(....)' * 3 + b'\xe9', re.S)
_ALLOC = re.compile(b'\x53\x51\x52\x89\xc2\x80\x3d....\x00\x74\x0c\xb8(....)\xe8', re.S)


def find(code, base):
    """the 3D's table set-up in the game's code (code: the game's memory from base): its address, where the game
    keeps the pointers of the index table, the points and the polygon list, and the allocator's own
    record (base, size, top). None when the code is not there."""
    for m in _SETUP.finditer(code):
        v = [struct.unpack('<I', m.group(i))[0] for i in range(1, 10)]
        calls = [base + m.start(i) + 4 + struct.unpack('<i', m.group(i))[0] for i in (2, 5, 8)]
        if len(set(calls)) != 1 or not all(0x300000 <= p < 0x500000 for p in (v[2], v[5], v[8])):
            continue                 # (the copy of the code not relocated yet, or another routine)
        a = _ALLOC.match(code, calls[0] - base) if 0 <= calls[0] - base < len(code) else None
        if not a:
            continue
        arena = struct.unpack('<I', a.group(1))[0]
        if not 0x300000 <= arena < 0x500000:
            continue
        return {'setup': base + m.start(), 'idx': v[2], 'pts': v[5], 'poly': v[8], 'arena': arena}
    return None


class OptionsClean:
    def __init__(self, code, base, read, write, in_mission, say=print, on=None):
        self.on = ON if on is None else on
        self.read, self.write, self.in_mission, self.say = read, write, in_mission, say
        self.adr = find(code, base) if self.on else None
        self.t, self.over, self.over_top, self.armed, self.last_top, self.cleans = 0.0, 0, None, False, None, 0

    def describe(self):
        if not self.on: return 'options clean: off (TN_OPTIONS_CLEAN=0)'
        if not self.adr: return 'options clean: off (the 3D\'s table set-up not found in this game)'
        return 'options clean: on (set-up %#x, index table at [%#x], allocator %#x)' % (
            self.adr['setup'], self.adr['idx'], self.adr['arena'])

    def _u32(self, a, n=1):
        d = self.read(a, 4 * n)
        if not d or len(d) != 4 * n: return None
        return struct.unpack('<%dI' % n, d)

    def _state(self):
        """(top, table start, bytes of the table, end of the three tables, the memory's bottom), or None when anything
        is out of range. The tables without a place (no mission yet): all that a screen's picture covers"""
        A = self.adr
        ar, idx, pts, poly = self._u32(A['arena'], 3), self._u32(A['idx']), self._u32(A['pts']), self._u32(A['poly'])
        code = self.read(A['setup'], 0x23)                      # (the sizes as the game has them now: TN+ sets its own)
        if not (ar and idx and pts and poly and code and len(code) == 0x23): return None
        if not (code[0] == code[0xF] == code[0x1E] == 0xB8): return None
        n, n_pts, n_poly = (struct.unpack('<I', code[i:i + 4])[0] for i in (1, 0x10, 0x1F))
        (lo, size, top), idx, pts, poly = ar, idx[0], pts[0], poly[0]
        if not (lo and 0 < size <= 0x1000000 and lo <= top <= lo + size): return None
        if not (idx or pts or poly): return (top, lo, PICTURE, lo + size + 1, lo) if PICTURE <= size else None
        if not (0 < n <= MAX_SIZE and n % 4 == 0): return None
        if pts > idx: n = min(n, (pts - idx) & ~3)              # (never into the table that follows)
        if not (n and idx and lo <= idx and idx + n <= lo + size): return None
        end = idx + n
        for p, s in ((pts, n_pts), (poly, n_poly)):             # (the tables' end: the furthest of the three)
            if 0 < s <= 0x100000 and lo <= p and p + s <= lo + size: end = max(end, p + s)
        return top, idx, n, end, lo

    def step(self, now):
        """to call often; looks 20 times a second. True when a table was cleaned."""
        if not self.adr or now - self.t < PERIOD: return False
        self.t = now
        st = self._state()
        if st is None:
            self.over, self.last_top = 0, None
            return False
        top, idx, n, end, lo = st
        if idx < top < end:                                      # something else on the tables' memory
            self.over, self.over_top = (self.over + 1 if top == self.over_top else 1), top
            if self.over >= HELD and not self.armed and (top == lo + PICTURE or self.in_mission()): self.armed = True
            self.last_top = None
            return False
        self.over = 0
        same, self.last_top = top == self.last_top, top
        if not (self.armed and same and (top <= idx or self.in_mission())): return False
        self.armed = False
        d = self.read(idx, n)
        if not d or len(d) != n: return False
        k = sum(1 for v in struct.unpack('<%dI' % (n // 4), d) if v)
        if not k: return False
        t2 = self._u32(self.adr['arena'] + 8)
        if not t2 or t2[0] != top:                               # (the allocator moved meanwhile: next look)
            self.armed, self.last_top = True, None
            return False
        self.write(idx, bytes(n))
        self.cleans += 1
        self.say('options screen left%s (%d non-zero entries)' % (
            ': 3D index table cleaned' if idx != lo else ' before a first mission: its picture cleaned off the 3D\'s memory', k))
        return True

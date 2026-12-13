# Test of live/noclip.py without the game: a fake memory with an entity table entry and the suit's physics blocks
# (and blocks that only look like them), the key, the flight, its ends.   python live/test_noclip.py
import math, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('noclip')
import noclip as nc
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


class Mem:
    def __init__(self, size=0x200000):
        self.b = bytearray(size)
        self.writes = 0

    def read(self, a, n): return bytes(self.b[a:a + n])

    def write(self, a, data):
        self.b[a:a + len(data)] = data
        self.writes += 1

    def snapshot(self): return bytes(self.b)


ENTRY = 0x1234 * 0x25 + 0x100000                      # (odd: the table's entries are 0x25 long)


def world(x=200.5, y=310.25, z=4.0, heading=0):
    m = Mem()
    m.write(ENTRY + 0x0F, struct.pack('<iii', int(x * 65536), int(y * 65536), int(z * 65536)))
    m.write(ENTRY + 0x1B, struct.pack('<H', heading))

    def block(a, bx, by, bz, speed=0):
        m.write(a, struct.pack('<iii', int(bx * nc.PHYS), speed, speed))
        m.write(a + 16, struct.pack('<iii', int(by * nc.PHYS), speed, speed))
        m.write(a + 32, struct.pack('<iii', int(bz * nc.PHYS), speed, speed))
    block(0x150000, x, y, z)                           # the suit's state
    block(0x150101, x + 0.05, y - 0.05, z + 3.0)       # its second one, on an odd address, a little off
    block(0x160000, x, y + 2.0, z)                     # another suit, 2 units south
    block(0x170000, x, y, z + 20.0)                    # something high above
    block(0x180000, x, y, z, speed=200 * 65536)        # the same numbers, with speeds no suit has
    return m


def place(m, a=0x150000):
    return tuple(struct.unpack('<i', m.read(a + o, 4))[0] / nc.PHYS for o in (0, 16, 32))


KEYS = nc.keys_from('11,2D,2C,2E')
m = world()
check('the suit\'s blocks and no other', nc.blocks(m.snapshot(), ENTRY) == [0x150000, 0x150101], [hex(b) for b in nc.blocks(m.snapshot(), ENTRY)])
check('the keys as the launcher gives them', nc.keys_from('1F,E050, ,zz') == (0x1F, 0xE050, 0x2C, 0x2E) and nc.keys_from('') == (0x11, 0x2D, 0x2C, 0x2E))

news, said = [], []
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
w = m.writes
n.tick(ENTRY, True, True, {0x11}, 10.0)
check('off: nothing written', m.writes == w and not n.on, m.writes - w)
n.press(ENTRY, False, True, 10.0)
check('the key outside a mission: refused, said', not n.on and news == [nc.NOT_IN_MISSION], news)
n.press(ENTRY, True, False, 10.0)
check('the key with a co-op guest: refused, said', not n.on and news[-1] == nc.NOT_IN_COOP, news)
n.press(ENTRY, True, True, 10.0)
check('the key in a solo mission: on, where the suit is', n.on and news[-1] == nc.ON and abs(n.x - 200.5) < 1e-3 and abs(n.y - 310.25) < 1e-3 and abs(n.z - 4.0) < 1e-3, (n.x, n.y, n.z))

# gravity pulls the suit down between two passes: the flight holds it, speed zero
m.write(0x150000 + 32, struct.pack('<ii', int(3.8 * nc.PHYS), -5 * 65536))
n.tick(ENTRY, True, True, set(), 10.01)
check('nothing held: the suit stays where it is, its speed zero, both blocks', place(m)[2] == 4.0 and m.read(0x150000 + 36, 4) == bytes(4)
      and place(m, 0x150101) == place(m), (place(m), place(m, 0x150101)))
check('the other blocks are not touched', place(m, 0x160000)[1] == 312.25 and place(m, 0x170000)[2] == 24.0)

# heading 0 = east (x grows); the engine's y points south
n.tick(ENTRY, True, True, {0x11}, 10.11)
check('Forward, heading 0: +1.5 in x in 0.1 s', abs(place(m)[0] - 202.0) < 1e-3 and abs(place(m)[1] - 310.25) < 1e-3, place(m))
n.tick(ENTRY, True, True, {0x2E, nc.LSHIFT}, 10.21)
check('Sidestep right with Shift: +6 in y', abs(place(m)[0] - 202.0) < 1e-3 and abs(place(m)[1] - 316.25) < 1e-3, place(m))
n.tick(ENTRY, True, True, {nc.SPACE}, 10.31)
n.tick(ENTRY, True, True, {nc.LCTRL, 0x11, 0x2D}, 10.36)
check('Space up, Left Ctrl down, Forward and Back together nothing', abs(place(m)[2] - (4.0 + 1.5 - 0.75)) < 1e-3 and abs(place(m)[0] - 202.0) < 1e-3, place(m))
m.write(ENTRY + 0x1B, struct.pack('<H', 0x4000))       # a quarter turn
n.tick(ENTRY, True, True, {0x2D}, 10.46)
check('Back, heading a quarter turn: -1.5 in y', abs(place(m)[1] - 314.75) < 1e-3 and abs(place(m)[0] - 202.0) < 1e-3, place(m))
n.tick(ENTRY, True, True, {0x11}, 12.0)
check('a long gap between two passes counts for 0.1 s', abs(place(m)[1] - 316.25) < 1e-3, place(m))
m.write(ENTRY + 0x1B, struct.pack('<H', 0x8000))       # facing west
n.x = 8.5                                              # (next to the map's west edge, the game's memory with it)
for a in (0x150000, 0x150101): m.write(a, struct.pack('<i', int(8.5 * nc.PHYS)))
m.write(ENTRY + 0x0F, struct.pack('<i', int(8.5 * 65536)))
n.tick(ENTRY, True, True, {0x11, nc.LSHIFT}, 12.1)
check('not past the map\'s edge', place(m)[0] == nc.MAP_MIN, place(m))

n.press(ENTRY, True, True, 12.2)
w = m.writes
n.tick(ENTRY, True, True, {0x11}, 12.3)
check('the key again: off, nothing more written', not n.on and news[-1] == nc.OFF and m.writes == w)

# its ends by themselves
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 20.0)
n.tick(ENTRY, False, True, set(), 20.1)
check('the mission ends: off, said', not n.on and news[-1] == nc.ENDED)
n.press(ENTRY, True, True, 21.0)
n.tick(ENTRY, True, False, set(), 21.1)
check('a co-op guest comes: off, said', not n.on and news[-1] == nc.NOT_IN_COOP)
n.press(ENTRY, True, True, 22.0)
m.write(ENTRY + 0x0F, struct.pack('<ii', 40 * 65536, 40 * 65536))   # (a save loaded: the entity is elsewhere)
w = m.writes
n.tick(ENTRY, True, True, {0x11}, 22.01)
still = n.on
n.tick(ENTRY, True, True, {0x11}, 22.2)
n.tick(ENTRY, True, True, {0x11}, 22.3)
check('the entity is elsewhere (a save loaded): nothing written from the first pass, off after a quarter second',
      still and not n.on and news[-1] == nc.ENDED and m.writes == w, (still, n.on, m.writes - w))
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 23.0)
for o, c in ((0, 90.0), (16, 90.0)): m.write(0x150000 + o, struct.pack('<i', int(c * nc.PHYS)))   # (the block is something else's now)
w = m.writes
n.tick(ENTRY, True, True, set(), 23.01)
n.tick(ENTRY, True, True, set(), 23.3)
check('the state is no longer his suit: nothing written, off', not n.on and m.writes == w and news[-1] == nc.ENDED)
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 24.0)
n.tick(ENTRY, True, True, {0x11}, 24.1, clock=500)
n.tick(ENTRY, True, True, {0x11}, 24.2, clock=501)
x1 = place(m)[0]
for i in range(1, 30): n.tick(ENTRY, True, True, {0x11}, 24.2 + i * 0.1, clock=501)
x2 = place(m)[0]
n.tick(ENTRY, True, True, {0x11}, 27.2, clock=502)
n.tick(ENTRY, True, True, {0x11}, 27.3, clock=503)
check('the game paused (its clock still): the suit stays, the flight stays on; then goes on', n.on and abs(x1 - 203.5) < 1e-3 and x2 - x1 < 4.6 and
      place(m)[0] > x2 + 1.4, (x1, x2, place(m)[0]))

m = world()
for a in range(0x190000, 0x190000 + 13 * 0x100, 0x100):               # 13 more look-alikes: not sure which is his
    for o, c in ((0, 200.5), (16, 310.25), (32, 4.0)):
        m.write(a + o, struct.pack('<iii', int(c * nc.PHYS), 0, 0))
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
w = m.writes
n.press(ENTRY, True, True, 30.0)
check('too many blocks that look like the suit\'s: refused, nothing written', not n.on and news[-1] == nc.NOT_IN_MISSION and m.writes == w)
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 40.0)
n.tick(ENTRY, True, True, set(), 40.01)
m.write(0x150000 + 32, struct.pack('<i', int(6.5 * nc.PHYS)))    # the ground rose under the suit: the game lifted it
n.tick(ENTRY, True, True, set(), 40.02)
n.tick(ENTRY, True, True, {nc.SPACE}, 40.03)
check('the game lifted the suit (rising ground): the flight goes on from there, Space climbs at once',
      abs(place(m)[2] - 6.65) < 1e-3 and place(m, 0x150101)[2] == place(m)[2], place(m))
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 50.0)
old = []
for i in range(1, 101):                                          # 1 s of Left Ctrl; the game writes back the height
    old.append(m.read(0x150000 + 32, 4))                         # it read two passes before, every third pass
    if i % 3 == 0: m.write(0x150000 + 32, old[-3])
    n.tick(ENTRY, True, True, {nc.LCTRL}, 50.0 + i * 0.01)
check('going down, the game writing back a height it read a moment before: the whole way down', abs(place(m)[2] - (4.0 - 15.0)) < 0.01, place(m))
m.write(0x150000 + 32, struct.pack('<i', int(-9.0 * nc.PHYS)))   # ... and the ground is there: lifted
for i in range(1, 31): 
    n.tick(ENTRY, True, True, {nc.LCTRL}, 51.0 + i * 0.01)
    m.write(0x150000 + 32, struct.pack('<i', int(-9.0 * nc.PHYS)))
n.tick(ENTRY, True, True, set(), 51.5)
check('going down into the ground: held at the ground, no more than a short way under it', -9.0 - 15.0 * nc.LATELY - 0.2 <= n.z <= -9.0 + 1e-3 and abs(place(m)[2] + 9.0) < 1e-3, (n.z, place(m)))
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 60.0)


def game_frame(ceiling=6.0):                                     # the entity table: the state's height, no higher than the ceiling
    m.write(ENTRY + 0x17, struct.pack('<i', int(min(place(m)[2], ceiling) * 65536)))


for i in range(1, 101):                                          # Space for a second, a frame of the game every 3 passes
    n.tick(ENTRY, True, True, {nc.SPACE}, 60.0 + i * 0.01)
    if i % 3 == 0: game_frame()
over = n.z
for i in range(1, 31):
    n.tick(ENTRY, True, True, set(), 61.0 + i * 0.01)
    if i % 3 == 0: game_frame()
top = n.z
n.tick(ENTRY, True, True, {nc.LCTRL}, 61.31)
n.tick(ENTRY, True, True, {nc.LCTRL}, 61.32)
check('the ceiling of the game: the flight never far over it, at it once Space is let go, Left Ctrl comes down at once',
      over <= 6.0 + nc.CEIL_FAR + 0.2 and abs(top - 6.0) < 1e-3 and abs(place(m)[2] - (6.0 - 0.3)) < 1e-3, (over, top, place(m)))
m = world()
n = nc.Noclip(m, KEYS, tell=news.append, log=said.append)
n.press(ENTRY, True, True, 70.0)
for i in range(1, 201):                                          # 2 s of Space under the ceiling, the table 6 passes late
    n.tick(ENTRY, True, True, {nc.SPACE}, 70.0 + i * 0.01)
    if i % 6 == 0: game_frame(1000.0)
check('climbing with the entity table a frame late: the whole way up', abs(place(m)[2] - 34.0) < 0.01, place(m))
# a block the game gave to something else while the flight is on: never written again, the flight goes on
m = world()
said = []
n = nc.Noclip(m, KEYS, log=said.append)
n.press(ENTRY, True, True, 50.0)
n.tick(ENTRY, True, True, set(), 50.01)
other = struct.pack('<5i', 0x11111111, 0x22222222, 0x33333333, 0x44444444, 0x55555555)
m.write(0x150101, other)
for i in range(1, 6):
    n.tick(ENTRY, True, True, {0x11}, 50.01 + i * 0.01)
check('a block that no longer holds the suit: left alone, said once, the flight goes on',
      m.read(0x150101, 20) == other and n.on and n.blocks == [0x150000] and place(m)[0] > 200.5 and
      sum('no longer holds' in l for l in said) == 1, (m.read(0x150101, 8).hex(), n.blocks, said[-2:]))

check('every news has its text', all(c in nc.NEWS for c in news) and all(s.startswith('noclip: ') for s in said))
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

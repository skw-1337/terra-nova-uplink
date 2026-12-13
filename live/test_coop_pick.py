# Offline check of coop_guest.py pick (no game, no port): in a mission the guest is put in the suit of the column he
# took on the outfitting screen only when this mission has that column and it holds a living suit of the host's squad
# on the player's side; a one-man mission puts him in no suit (he watches the host), whatever the slot or a pilot
# record left from the mission before still names (an enemy's suit too).
# python live/test_coop_pick.py   (exit 0 = all passed)
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_pick')
import coop_guest as cg
import coop_lobby
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

coop_lobby.UNDO = test_guard.path('undo.json')   # (never the bridge's own file; removed at exit)
fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Mem:
    def __init__(self):
        self.b = bytearray(0x480000)

    def read(self, a, n):
        return bytes(self.b[a:a + n])

    def write(self, a, d):
        self.b[a:a + len(d)] = d


SIZES = [4] * 48
SIZES[39] = 1
HOST = 5
mem = Mem()
lob = coop_lobby.Lobby(mem)
lob.squad_sizes = SIZES
sides = {}                                                 # entity -> AI side (1 the player's, 2 the enemy, 0 none)
living = set()
records = []                                               # the pilot records' suits (squad_now as the game keeps it)
near = {}                                                  # entity -> distance from the host

gu = cg.Guest.__new__(cg.Guest)
gu.g, gu.lobby, gu.versus, gu.squad = mem, lob, False, []
gu.left_gid, gu.left_t = 0, 0.0
gu.side = lambda e: sides.get(e, 0)
gu.alive = lambda e: e in living
gu.squad_now = lambda me: [e for e in records if e != me and sides.get(e, 0) != 2 and e in living]
gu.enemies_now = lambda me: sorted(e for e in living if sides.get(e) == 2)
gu.dist = lambda me, e: near.get(e, 99.0)


def world(mission, slot, recs, side_of, alive=None, dist=None):
    mem.write(coop_lobby.MISSION_NO, struct.pack('<I', mission))
    for c in range(4):
        mem.write(coop_lobby.SQUAD + coop_lobby.SQUAD_N * c + 2, struct.pack('<H', slot.get(c, 0)))
    records[:] = recs
    sides.clear(); sides.update(side_of)
    living.clear(); living.update(alive if alive is not None else side_of)
    near.clear(); near.update(dist or {})


os.environ.pop('TN_GUEST_ID', None)
lob.col = 2
check(not lob.size_live, '(the lobby has not seen the outfitting screen: pick asks the size as in a mission)')

world(22, {1: 40, 2: 50, 3: 60}, [40, 50, 60], {40: 1, 50: 1, 60: 1}, dist={40: 3.0, 50: 20.0, 60: 9.0})
check(gu.pick(HOST) == 50, '4-man mission: the suit of his column (not the nearest)')

world(22, {2: 77}, [40, 60], {40: 1, 60: 1, 77: 2}, dist={40: 9.0, 60: 3.0, 77: 1.0})
check(gu.pick(HOST) == 60, 'his slot names an enemy suit: never that one, the nearest squadmate')

world(22, {2: 50}, [40, 50], {40: 1, 50: 0}, dist={40: 1.0, 50: 3.0})
check(gu.pick(HOST) == 40, 'his slot names a suit of no side (not of the player\'s): not his column\'s, a squadmate')

world(22, {2: 50}, [40], {40: 1, 50: 1}, dist={40: 3.0, 50: 1.0})
check(gu.pick(HOST) == 40, 'his slot names a friendly suit outside the squad\'s records: not that one')

world(22, {2: 50}, [40, 50], {40: 1, 50: 1}, alive={40}, dist={40: 3.0})
check(gu.pick(HOST) == 40, 'his column\'s suit dead: a living squadmate')

world(39, {1: 40, 2: 77, 3: 60}, [], {77: 2}, dist={77: 1.0})
check(gu.pick(HOST) == 0, 'one-man mission, his slot names an enemy (left from the last mission): no suit')

world(39, {2: 50}, [50], {50: 1}, dist={50: 1.0})
check(gu.pick(HOST) == 0, 'one-man mission, a pilot record left names a friendly suit: no suit, he watches the host')
check(gu.pick(HOST, after=50) == 0, '... nor with F8')

lob.col = 3
world(22, {3: 60}, [40, 60], {40: 1, 60: 1})
check(gu.pick(HOST) == 60, 'column 4 in a 4-man mission: its suit')
mem.write(coop_lobby.MISSION_NO, struct.pack('<I', 3))
lob.squad_sizes = SIZES[:3] + [3] + SIZES[4:]
records[:] = [40, 60]
near.update({40: 2.0, 60: 8.0})
check(gu.pick(HOST) == 40, 'MISS3 (3 men): column 4 not in it: its slot not used, the nearest squadmate')

gu.versus = True
lob.col = 2
world(22, {2: 50}, [40, 50], {40: 1, 50: 1, 90: 2}, dist={90: 4.0})
check(gu.pick(HOST) == 90, 'versus: the lobby column not used, an enemy suit')

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)

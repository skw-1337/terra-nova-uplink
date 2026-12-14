# Offline checks of the bridge's side of the 14/12/2026 network and spectator fixes (no game, no port):
#  - 'SND' kept within SND_MAX bytes, the rest carried to the next packet in order (snd_pack);
#  - a cockpit picture for a moved palette at most every PAL_GCK_GAP s (pal_resend_due);
#  - watching the host: the radar's tiles (the map panel) on the fast clock with the top (panel_clock);
#  - the target's armour: ARM_UNKNOWN for what has no suit's armour record, the % for a suit (lock_info);
#  - 'GHD' and every 'GMK' within 1200 bytes at the worst (the biggest head and tail, tables, a full map: coop_map_split);
#  - group numbers past the game's table not read (coop_squad.grp_ok, coop_guest activity, coop_task GuestTask._read).
#   python live/test_coop_net_caps.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_net_caps')
import coop_guest as cg
import coop_map_split
import coop_squad
import coop_task
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


# ---- 'SND'
items = [b'S' + bytes(18) for _ in range(100)]            # 100 starts of 19 bytes: 1900 bytes
pk, rest = cg.snd_pack(77, items)
check(len(pk) <= cg.SND_MAX, "one 'SND' of 100 starts: %d bytes, within %d" % (len(pk), cg.SND_MAX))
check(pk[3] == 77 and pk[4] == (len(pk) - 5) // 19 and len(rest) == 100 - pk[4], 'its count and the rest (%d sent, %d left)' % (pk[4], len(rest)))
pk2, rest2 = cg.snd_pack(77, rest)
check(rest2 == [] and pk[4] + pk2[4] == 100, 'the rest goes with the next one')
small = [b'E\x01', b'A\x00']
pk3, rest3 = cg.snd_pack(5, small)
check(pk3 == b'SND\x05\x02E\x01A\x00' and rest3 == [], 'a small one: as before')
big = [bytes(1300)]
pk4, rest4 = cg.snd_pack(5, big)
check(pk4[4] == 1 and rest4 == [], 'one item bigger than the cap alone: sent anyway (never stuck)')
order = [bytes([i]) * 100 for i in range(30)]
got, r = b'', order
for _ in range(3):
    p, r = cg.snd_pack(0, r)
    got += p[5:]
check(got == b''.join(order) and r == [], 'in order across three packets')
many = [b'E\x00'] * 300
pk5, rest5 = cg.snd_pack(0, many)
check(pk5[4] == 255 and len(rest5) == 45, '255 items at most in one, the rest carried')

# ---- the cockpit picture for a moved palette
check(cg.Guest.pal_resend_due(True, 100.0, -1e9), 'palette moved: a picture at once')
check(not cg.Guest.pal_resend_due(True, 103.0, 100.0), '... not again 3 s later')
check(cg.Guest.pal_resend_due(True, 105.0, 100.0), '... again 5 s later')
check(not cg.Guest.pal_resend_due(False, 200.0, 100.0), 'palette still: none for it')
check(not cg.Guest.pal_resend_due(True, 102.0, 100.0, 30000, 30000), 'the same still palette again 2 s later: held')
check(cg.Guest.pal_resend_due(True, 102.0, 100.0, 60000, 30000), 'another still palette 2 s later (a short fade): at once')
check(cg.Guest.pal_resend_due(True, 102.0, 100.0, 30000, None), 'none sent for it yet: at once')
check(not cg.Guest.pal_resend_due(False, 102.0, 100.0, 60000, 30000), 'not moved: none, whatever the level')

# ---- the radar's tiles on the fast clock
gu = cg.Guest.__new__(cg.Guest)
reg = [(x, y, x + 1, y + 1) for x, y in cg.REG_HOME]       # (the usual cockpit)
radar = gu.clear_boxes(reg)[2][0]
check(radar == (118, 264, 202, 372), 'the radar box of the usual cockpit: %s' % (radar,))
check(cg.Guest.panel_clock((32, 16, 48, 32), radar) == 0, 'a top tile: fast')
check(cg.Guest.panel_clock((128, 288, 144, 304), radar) == 0, 'a tile inside the radar: fast')
check(cg.Guest.panel_clock((112, 256, 128, 272), radar) == 0, 'a tile across its edge: fast')
check(cg.Guest.panel_clock((16, 288, 32, 304), radar) == 1, 'the COMM panel: slow')
check(cg.Guest.panel_clock((202, 300, 218, 316), radar) == 1, 'a tile just right of it: slow')
reg_s = [(30, 272, 31, 273), (118, 256, 119, 257), (209, 272, 210, 273), (33, 6, 34, 7)]   # (the recon's)
check(gu.clear_boxes(reg_s)[2][0] == (118, 256, 202, 364), "the recon's radar 8 rows higher")


# ---- the target's armour
class Mem:
    def __init__(self, cls, rec):
        self.cls, self.rec = cls, rec

    def read(self, addr, n):
        if addr == 0x10000 + 0x25 * 7:                       # the target (entity 7): class, its record word at +3
            b = bytearray(0x1B)
            b[1] = self.cls
            struct.pack_into('<H', b, 3, self.rec)
            struct.pack_into('<3i', b, 0x0F, 60 << 16, 0, 0)
            return bytes(b)
        return bytes(n)


def lock(cls, rec=5):
    g = cg.Guest.__new__(cg.Guest)
    g.g, g.master, g.lock, g.gid = Mem(cls, rec), 0x10000, 7, 3
    g.suit = lambda e: 0x20000
    g.u16 = lambda a: 1000
    g.armour = lambda e: 30
    g.armour_max = lambda e: 120
    return g.lock_info()


check(lock(1)[3] == 25, 'a suit: its armour % (25)')
check(lock(2)[3] == cg.ARM_UNKNOWN, 'a vehicle: unknown (%d), not a full bar' % lock(2)[3])
check(lock(4)[3] == cg.ARM_UNKNOWN, 'a building: unknown')
check(lock(1, 300)[3] == cg.ARM_UNKNOWN, 'a class-1 entity with no suit record: unknown')
check(lock(1)[:3] == b'LCK' and len(lock(2)) == 7, "'LCK' and its size as before")

# ---- 'GHD' / 'GMK' within 1200 at the worst
head = b'GHD' + bytes(86)                                  # (89: the fixed part, squad_info and hud_more at their most)
tail = bytes(7) + bytes(3 * cg.IFF_MAX) + b'IFF' + bytes([cg.IFF_MAX]) + bytes(4) + b'TCM'
marks = [bytes([1, 0, 255]) + bytes(255) for _ in range(40)] + [bytes([2, 0, 13]) + bytes(13) for _ in range(200)]
block = coop_map_split.block_of(1, 0, 0, bytes(512), marks[:255])
for budget in (coop_map_split.BUDGET, 1200):
    pk, more = coop_map_split.split(head, block, tail, 9, budget)
    big = max([len(pk)] + [len(m) for m in more])
    check(big <= 1200, "budget %d: 'GHD' %d bytes, %d 'GMK' (biggest %d), all within 1200" % (budget, len(pk), len(more), big))
check(coop_map_split.BUDGET <= 1200, 'the budget never over 1200 (%d)' % coop_map_split.BUDGET)

# ---- group numbers past the game's table
check(coop_squad.grp_ok(0) and coop_squad.grp_ok(31) and not coop_squad.grp_ok(32) and not coop_squad.grp_ok(200),
      'coop_squad: groups 0-31 read, 32 and up skipped')


class AiMem:
    def __init__(self, grp):
        self.grp, self.reads = grp, []

    def read(self, addr, n):
        self.reads.append(addr)
        if addr == 0x10000 + 0x25 * 9 + 0x21:
            return bytes([2])                                # (entity 9's AI record 2)
        if addr == cg.AI_REC + cg.AI_N * 2:
            b = bytearray(n)
            b[6] = self.grp
            return bytes(b)
        return bytes(n)


g = cg.Guest.__new__(cg.Guest)
g.g, g.master = AiMem(40), 0x10000
check(g.activity(9) == (0, 0) and cg.GROUPS + 0x170 * 40 not in g.g.reads,
      'coop_guest activity: group 40 not read, nothing shown')
g.g = AiMem(3)
g.activity(9)
check(any(a == cg.GROUPS + 0x170 * 3 for a in g.g.reads), '... group 3 read as before')


class TaskMem:
    def __init__(self, grp):
        self.grp, self.reads = grp, []

    def read(self, addr, n):
        self.reads.append(addr)
        if addr == 0x10000 + coop_task.ENT_N * 9:
            b = bytearray(n)
            b[coop_task.E_BRAIN] = 2
            return bytes(b)
        if addr == coop_task.BRAINS + coop_task.BRAIN_N * 2 + coop_task.B_GROUP:
            return bytes([self.grp])
        return bytes(n)


class Gu:
    master, nent = 0x10000, 300


t = coop_task.GuestTask(Gu())
Gu.g = TaskMem(45)
r = t._read(9)
check(r[1] == 0 and r[2] is None and coop_task.GROUPS + coop_task.GROUP_N * 45 not in Gu.g.reads,
      'coop_task: group 45 not read (no task)')
Gu.g = TaskMem(5)
r = t._read(9)
check(r[1] == 5 and r[2] is not None, '... group 5 read as before')

print('all passed' if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)

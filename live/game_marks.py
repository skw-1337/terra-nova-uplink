"""The game's marks over its 3D (0x26A188), for Uplink to draw them itself on the host / solo (TN_HUD_DRAWN): a unit's
bracket colour (0x2769E8, as coop_guest.Guest.iff_colour), the lock's distance and its weapon's range (0x26A7C8, as
coop_guest.Guest.lock_info), where the game takes the label's name (0x26A6D4). The addresses are the English exe's,
taken for the exe that runs (game_addr.py); live_bridge does not use this on the French exe."""
import math
import struct
from game_addr import ga

PILOTS, PILOT_N = ga(0x391E50), 0x32       # pilot records: +0 in use, +2 entity, +6 name (RESGAME 364), +7 squad colour
SQUAD_COL, IFF_ALL, OBJ_SPECIAL = ga(0x35B3ED), ga(0x42015A), ga(0x396868)
PBA, PBA_N, CONTACTS = ga(0x3A5608), 0x582, 0xB2
SEL, SLOTS, SLOT_N = 0xCE, 0x45, 0xF
W_RANGE, W_N = ga(0x39511E), 0x24


def u16(g, a):
    return struct.unpack('<H', g.read(a, 2))[0]


def suit(g, master, e):
    return PBA + PBA_N * u16(g, master + 0x25 * e + 3)


def pilots(g):
    """{entity: (squad colour index, pilot name index)}"""
    out = {}
    for k in range(4):
        r = g.read(PILOTS + PILOT_N * k, 8)
        e = struct.unpack_from('<H', r, 2)[0]
        if (r[0] | r[1]) and e:
            out[e] = (r[7], r[6])
    return out


def contacts(g, s):
    """the units the suit s has on its sensors (what the game brackets in their colours)"""
    n, lst = struct.unpack('<2I', g.read(s + CONTACTS + 8, 8))
    out = set()
    if 0x100000 < lst < 0x2000000 and 0 < n <= 300:
        c = g.read(lst, 6 * n)
        for k in range(n):
            e = struct.unpack_from('<H', c, 6 * k)[0]
            if not e:
                break
            out.add(e)
    return out


def colour(g, master, e, lock, pil):
    if e == lock:
        return 0x84
    b = g.read(master + 0x25 * e + 1, 2)
    if b[0] == 1:
        if e in pil:
            return g.read(SQUAD_COL + pil[e][0], 1)[0]
        return 0x6E if b[1] == 0xD else 0x44
    if b[0] == 2:
        return 0x44 if b[1] > 3 else 0x22
    if b[0] == 3:
        if e == u16(g, OBJ_SPECIAL):
            return 0x4B
        return 0x63 if b[1] < 7 else 0x50 if b[1] == 7 else 0x6E
    return 0


def bracket_colour(g, master, e, lock, pil, cont, all_c):
    """the colour the game brackets e in (0: none): its squad, or what the player's suit has on its sensors"""
    cls = g.read(master + 0x25 * e + 1, 1)[0]
    if (cls == 1 and e in pil) or (cls in (1, 2, 3) and e in cont):
        return 0x26 if all_c else colour(g, master, e, lock, pil)
    return 0


def lock_values(g, master, target, eye):
    """(distance in units, the eye's weapon range in units)"""
    t = [v / 65536 for v in struct.unpack('<3i', g.read(master + 0x25 * target + 0x0F, 12))]
    me = [v / 65536 for v in struct.unpack('<3i', g.read(master + 0x25 * eye + 0x0F, 12))]
    s = suit(g, master, eye)
    wt = g.read(s + SLOTS + SLOT_N * (g.read(s + SEL, 1)[0] & 3), 1)[0]
    return math.dist(t, me), u16(g, W_RANGE + W_N * wt)


def name_source(rec, e, pil):
    """(kind, arg) for the label (0x26A6D4): 1 RESGAME 375 string arg (the mission's own name), 2 RESGAME 364 string
    arg (a pilot), 3 the type's name, 0 none. rec: the entity's 0x25 bytes"""
    cls, n = rec[1], rec[0x24]
    if cls >= 5:
        return 0, 0
    if n:
        return (1, n) if n <= 0x1D else (0, 0)
    if cls <= 1 and e in pil:
        return 2, pil[e][1]
    return 3, 0

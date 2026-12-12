# The TN+ coop build in the host's game, against the one this Uplink expects. TN+ coop puts its code into the game at
# the main menu, all at once (TN+'s TryPieces: the cave at CAVE, then its calls at the game's sites; made by
# TerraNovaCoop/coop_cave.py, carried by TN+'s src/TNPlusCoop.cs). Each newer build brought pieces the bridge counts on
# (PIECES). Without one the co-op still plays, the old way (the bridge's own fall-backs), and the guest misses what it
# gave him. Session 2 of 02/12/2026: the colleague hosted with the stable coop build (1.2.3-coop3) instead of coop6,
# and "older TN+ coop build" was only in the bridge's log: nobody saw it. Now it is said where they look:
#  - the bridge's log: what the game has, once it is known, and each change;
#  - 'TNB' + JSON (below), at once on a change and every SEND_EVERY s: online to the host's window (coop_net.gd: a line
#    under its co-op status, what is off and how to fix it), which passes it on to the guest's; locally to the guest's
#    window (host_state.gd's port). The guest's window shows a short notice (host_state.gd). An older window drops a
#    tag it does not know (no coop version change); an older host sends none: nothing is shown;
#  - the launcher (TerraNovaUplink.cs, TnpCoopOff): with updates off (no_update.txt) it reads WANT, CAVE and the Piece
#    lines below and looks for them in components\tnplus_coop\TNPlus.exe before hosting. Keep their form.
# A new piece: one Piece line (the build that brings it, a name, its site, what the host and the guest read without
# it), then WANT = that build. 'sound' and 'target' are calls into the cave at their sites (into_cave); another kind
# gives its own test (test=): 'pace' (coop7) is a change inside the cave itself, found by its code there (its site is
# the cave's; the launcher goes by the build the exe names). The bridge's own uses: coop_target.py (target:
# GuestTarget.cave6), coop_guest.py (sound: SND_PIECE) and coop_run.py (pace: GuestRun.cave7) look for themselves;
# new code can ask has() of the guest's tnp_build.
#   'TNB' + JSON {"v": 1, "want": WANT, "ok": bool, "missing": [names], "host": text, "guest": text} ("" texts when ok)
import json, struct, time
from game_addr import ga

CAVE = 0x46B040
CAVE_END = 0x46C000
WANT = 7
# The French exe (GOG francised): this Uplink's co-op takes its addresses (game_addr.py), and a TN+ coop build that
# has the French row of its pieces (1.2.3-coop9.1 and later) carries this site, its control pass call there (the
# English one: 0x2D390B). The launcher (TnpCoopFrench) hosts on the French exe only with both. Keep its form.
FRENCH_SITE = 0x2D399B
SEND_EVERY = 5.0                  # s between two looks at the game (and two 'TNB') once it is judged
SETTLE = 1.0                      # s the cave has been in place before its pieces are judged (it is written first)
HOST_LINE = "Older TN+ coop build: {what}. Fix: put this Uplink's TN+ coop in components\\tnplus_coop and host again."
GUEST_LINE = "The host's TN+ coop build is older than his Uplink: {what}. Ask him to update it."


def into_cave(g, site):
    """a call (E8) at the site into the cave (the game's own code there is something else, or a call elsewhere)"""
    r = g.read(site, 5)
    return len(r) == 5 and r[0] == 0xE8 and CAVE <= site + 5 + struct.unpack_from('<i', r, 1)[0] < CAVE_END


PACE_SIG = b'\x66\xa1' + struct.pack('<I', ga(0x441352)) + bytes.fromhex('66a306c04600')    # coop7's cave: mov ax, [0x441352] / mov [0x46C006], ax


def cave_pace(g, site):
    """the cave drives the guest's suit with its own record (coop_run.py SIG, the same bytes)"""
    return PACE_SIG in (g.read(CAVE, CAVE_END - CAVE) or b'')


class Piece:
    def __init__(self, level, name, site, host, guest, test=into_cave):
        self.level, self.name, self.site, self.host, self.guest, self.test = level, name, site, host, guest, test


# (the build that brought it, its name, its site, without it: what the host reads, what the guest reads)
PIECES = (
    Piece(4, 'sound', 0x29055D, "the guest's shots sound like yours", "the host hears your shots as his own"),
    Piece(6, 'target', 0x28F7CA, "the guest's missiles fly flat at his lock", "your missiles fly flat at your lock"),
    Piece(7, 'pace', 0x46B040, "the guest's suit moves at your suit's pace, and nobody can run while he is there",
          "your suit moves at the host's pace, and Shift cannot run", test=cave_pace),
)


class Build:
    """the pieces of the game's TN+ coop build: judged once its cave has been in place SETTLE s, looked at again every
    SEND_EVERY s (a TN+ coop attached anew); said to the log on each change, to the windows each look"""

    def __init__(self, g, send, say=print):
        self.g, self.send, self.say = g, send, say
        self.cave_t = None                     # when the cave was first seen in place
        self.look_t = -1e9
        self.have = None                       # {name: bool} once judged
        self.said = None

    def has(self, name):
        """the game has that piece: True / False once judged, None before"""
        return None if self.have is None else self.have.get(name)

    def missing(self):
        return [p for p in PIECES if p.level <= WANT and self.have is not None and not self.have.get(p.name)]

    def tick(self, now=None):
        now = time.time() if now is None else now
        if now - self.look_t < (SEND_EVERY if self.have is not None else 0.5):
            return
        self.look_t = now
        try:
            if self.g.read(CAVE, 4) == bytes(4):
                self.cave_t = None                     # (no co-op code yet: coop_guest.py says so)
                return
            if self.cave_t is None:
                self.cave_t = now
            if now - self.cave_t < SETTLE:
                return
            self.have = {p.name: bool(p.test(self.g, p.site)) for p in PIECES}
        except (OSError, struct.error, TypeError, IndexError):
            return
        miss = self.missing()
        key = tuple(p.name for p in miss)
        if key != self.said:
            self.said = key
            if miss:
                self.say('coop : TN+ coop build OLDER than this Uplink expects (coop%d): no %s. %s' % (
                    WANT, ', '.join('%s (coop%d)' % (p.name, p.level) for p in miss), self.texts(miss)[0]), flush=True)
            else:
                self.say('coop : TN+ coop build as this Uplink expects (coop%d): %s' % (
                    WANT, ', '.join(p.name for p in PIECES)), flush=True)
        try:
            self.send(self.packet(miss))
        except OSError:
            pass

    @staticmethod
    def texts(miss):
        """the host's line and the guest's notice: what the newest missing piece gave ("" when none is missing)"""
        if not miss:
            return '', ''
        top = max(miss, key=lambda p: p.level)
        return HOST_LINE.format(what=top.host), GUEST_LINE.format(what=top.guest)

    def packet(self, miss):
        host, guest = self.texts(miss)
        j = {'v': 1, 'want': WANT, 'ok': not miss, 'missing': [p.name for p in miss], 'host': host, 'guest': guest}
        return b'TNB' + json.dumps(j, separators=(',', ':')).encode('utf-8')


def tick(guest):
    """coop_guest.py's step, each pass: made at the first call; online to the host's window (it passes it on), locally
    to the guest window's host_state.gd"""
    b = getattr(guest, 'tnp_build', None)
    if b is None:
        import coop_guest, host_state
        to = ('127.0.0.1', coop_guest.REMOTE_VIEW if guest.remote else host_state.PORT)
        b = guest.tnp_build = Build(guest.g, lambda pk: guest.s.sendto(pk, to), coop_guest.print)
    b.tick()

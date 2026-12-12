# The run in co-op: the host's, and the guest's own (TN+ coop builds whose cave drives the guest's suit with its own
# record: TerraNovaCoop coop_cave.py SAVE_REC, coop7 and later).
#
# The run (live_bridge.py courir, the launcher's "Run instead of Bound"): while Shift is down, the speed factor of the
# suit the game's control pass drives (suit record +0xC6) is RUN_F times its own, and the game's Bound does not start.
# The cave runs that control pass a second time for the guest's suit. It used to swap only the player's entity word
# (0x441350), not the suit record word the pass reads the factor from (0x441352): the guest's suit moved with the host's
# factor and heat (mission 30: 90 for the host's suit, 85 for his squadmates'), and the host's run would have run both,
# so the run was cut while a guest was there. The coop7 cave swaps the record word too (then back, while the entity is
# still swapped). With it:
# - the host runs as in solo. The record word holds the guest's record during his pass: the host's run takes a read
#   that falls there for no suit of the host's (live_bridge.py courir, avoid);
# - the guest runs from his own launcher's choice (his settings are his): his window says it every 2 s, 'GRUN' + flags
#   (bit 0: run instead of Bound; scripts/coop_run.gd), and an older window says nothing (no run, his Bound as before).
#   While he holds Shift his suit's factor is RUN_F times its own. It is back when he lets go; when the suit is no
#   longer his (he left, it was destroyed, it went back to the AI or he took another one, the mission ended:
#   coop_guest.Guest.take); while one of the game's screens is up (a save would keep the raised value); and when the
#   bridge stops (atexit). While his run is on, Shift with a move key runs instead of starting his Bound (coop_guest.py
#   jump), as for the host. While TN+ does the host's run itself (live_bridge.py tnp_court: not under Uplink's
#   launcher) the bridge leaves the run alone: his Shift is his Bound then.
# With an older TN+ coop build (no such cave) nothing changes: the run is cut while a guest is there and both keep
# the game's Bound.
import struct, time
from game_addr import ga

SIG = b'\x66\xa1' + struct.pack('<I', ga(0x441352)) + bytes.fromhex('66a306c04600')   # in the cave: mov ax, [0x441352] / mov [0x46C006], ax
CAVE, CAVE_END = 0x46B040, 0x46C000                   # (coop_guest.py CAVE: TN+ coop puts it in at the main menu)
TAG = b'GRUN'
LOOK_EVERY = 1.0                                      # (s) the cave looked at again until it is in place
FACTOR_LO, FACTOR_HI = 0x10000, 0x2000000              # a suit's factor (16.16): anything else is not touched


class GuestRun:
    def __init__(self, g, master, say=print):
        self.g, self.master, self.say = g, master, say
        self.piece = None             # the cave drives his suit with its own record (None: not looked at yet)
        self.look_t = -LOOK_EVERY
        self.choice = False           # his launcher's choice ('GRUN'): run instead of Bound
        self.heard = None             # (his choice as last logged)
        self.adr = 0                  # his suit's factor: its address (0: none), the game's own value, the raised
        self.base = 0                 # value written there (None: nothing of ours there)
        self.wrote = None
        self.tnp = False              # TN+ does the host's run itself (live_bridge.py tnp_court): none for him
        self.said_err = False

    def cave7(self):
        """the TN+ coop build's cave gives his control pass his own suit (looked at once, once the cave is in place)"""
        if self.piece is None and time.time() - self.look_t >= LOOK_EVERY:
            self.look_t = time.time()
            code = self.g.read(CAVE, CAVE_END - CAVE) or bytes(4)
            if code[:4] != bytes(4):
                self.piece = SIG in code
                self.say('coop : the guest\'s suit %s' % (
                    'moves at its own pace, and runs if his launcher says so (TN+ coop7)' if self.piece else
                    'moves at the host\'s pace, no run while he is there (older TN+ coop build)'), flush=True)
        return bool(self.piece)

    def message(self, pk):
        """'GRUN' + flags from his window: bit 0 his launcher's "Run instead of Bound" """
        if len(pk) < 5:
            return
        self.choice = bool(pk[4] & 1)
        if self.choice != self.heard:
            self.heard = self.choice
            self.say('guest: his launcher\'s Shift %s' % (
                'bounds (the game\'s Bound)' if not self.choice else 'runs' if self.piece is not False else
                'runs, not with this TN+ coop build: his Bound'), flush=True)

    def forget(self):
        """he left (or stopped answering): his choice goes with him (his window says it again when he is back)"""
        self.choice = False
        self.heard = None

    def on(self):
        """his Shift runs instead of bounding (not while TN+ does the host's run: then his Bound, as before)"""
        return self.choice and not self.tnp and self.cave7()

    def rec(self, gid):
        """his suit's record (its entity's word +3, as the cave takes it)"""
        return struct.unpack('<H', self.g.read(self.master + 0x25 * gid + 3, 2))[0]

    def avoid(self, gid):
        """the record the cave holds in the player's record word during his control pass (None: no pass for him)"""
        try:
            return self.rec(gid) if gid and self.cave7() else None
        except Exception:
            return None

    def tick(self, gid, shift, menu, tnp, factor_at, run_f):
        """each turn of the bridge in a mission: his suit's factor RUN_F times its own while he holds Shift (gid: his
        suit, 0 none; menu: one of the game's screens is up; tnp: TN+ does the host's run itself)"""
        self.tnp = bool(tnp)
        ok = not menu and not tnp
        try:
            adr = factor_at + self.rec(gid) * 0x582 if gid and self.cave7() else 0
            if adr != self.adr:
                self.back()                                    # (another suit, or none: the last one's own pace back)
                self.adr = adr
            if not adr:
                return
            cur = struct.unpack('<i', self.g.read(adr, 4))[0]
            if not FACTOR_LO <= cur <= FACTOR_HI:
                self.wrote = None
                return
            if cur != self.wrote:
                self.base = cur                                # the game's own value (the first time, or set again by it)
            held = bool(ok and shift and self.choice)
            want = int(self.base * run_f) if held else self.base
            if cur != want:
                self.g.write(adr, struct.pack('<i', want))
            self.wrote = want if held else None
        except Exception as ex:                                # (a read of the game gone wrong: tried again next turn)
            if not self.said_err:
                self.said_err = True
                self.say('guest: his run: %r' % (ex,), flush=True)

    def back(self):
        """his suit's own factor back, if the value there is still the one written here (also at the bridge's exit)"""
        try:
            if self.adr and self.wrote is not None and struct.unpack('<i', self.g.read(self.adr, 4))[0] == self.wrote:
                self.g.write(self.adr, struct.pack('<i', self.base))
        except BaseException:
            pass
        self.wrote = None

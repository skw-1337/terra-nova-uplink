# Co-op: the guest does a specialist's task himself (repair, charge, electronics, rewire a turret, a mission's task),
# with the game's own start, timer and flags.
#
# How the game runs such a task (English exe, read in its code on 13/12/2026; the French one has the same code, its data
# through ga()). The host orders a squadmate COMM -> SPECIAL -> PLACE CHARGE / REPAIR PBA / REWIRE TURRET / a mission's
# task; the SPECIAL menu is per specialty (pilot record +5: 3 demolitions, 4 electronics, 5 repair), so who may do it is
# the game's choice, made there. The order goes to the squadmate's AI GROUP (records 0x3804F0, 0x170 bytes each; the
# game first puts him in a group of his own), which keeps it:
#   +0x0F the leader's brain (brains 0x3832F0, 0x14E bytes each: +6 its group, +9 dword its entity << 16)
#   +0xA9 word the target unit; +0x159 / +0x15B words a target point (whole units)
#   +0x157 state: 2 a unit to reach, 1 a point to reach, 3 at work
#   +0x158 the worker's brain; +0x15D dword when the work began (the game's ms clock 0x446AE8); +0x161 its seconds;
#   +0x162 the task's code: 0x34 repair, 0x19 / 0x42 charge, 0x3C / 0x3D electronics (turrets, mission tasks), 9 fly
# The work begins (0x255858: state 3, +0x15D the clock, and the group's brains told so, 0x257518) on any of:
#   - the worker's body touching the target (the physics contact callback 0x2D7824 -> 0x253640);
#   - the group's look, once a second (0x2569E4, gated by the timestamp at +0xAB): the leader's entity within 0.5 unit
#     of the target's (3 units in mission 30); or within 4 units while the leader's brain dword +0x129 is not 0; or
#     within 1 unit while the byte its pointer +0xAD names is 0 (0x256B6E..0x256BC6);
#     (its distance, 0x2EC930: the larger of |dx|, |dy| plus half the smaller, counted here the same way);
#   - a point: whole-unit Manhattan distance <= 2, <= 3 while brain +0x129 is not 0 (0x2558C4).
# It ends (0x25597C) once +0x161 x 1000 ms have gone by, the target still there and the worker's brain in use: the
# dispatcher 0x27065C then does what the task does (a turret's side 0x288E40, the mission's flags 0x270930...). Walking
# away does not stop it: the game checks only the time, the target and the worker.
# Brain +0x129 is the soldier AI's "stuck" mark: its walk (0x24D804..0x24D8CE) writes the clock there when the soldier
# made no headway towards where he goes for 2 s, and clears it 750 ms later. That is how the game's own AI starts a task
# on a building whose centre it cannot reach: it walks into the wall, is stuck within 4 units, and the group starts it.
#
# In co-op the TN+ coop code skips the soldier AI of the suit the guest drives (coop_cave.py, the call at 0x249EFC), so
# the AI no longer walks him there, and his brain's stuck mark never comes: only a touch the physics catches, or 0.5
# unit from the target's centre, started his task (seen 13/12/2026: he walked into it, it "may or may not start").
# The group's look itself still runs (0x249ECC is called before that gate).
# So, his key (KEY, his window's 'K' packet): while his suit's group holds a task of the codes above for his own brain
# (the host gave it, or gives it while he stands there), and his suit is within 4 units of the target (a point: 3), the
# bridge writes in his brain the stuck mark the game's own walk would write: the game's look then starts the work by its
# own rule at its next second, with all it does at the start, its timer and its end. Nothing else is written: not the
# state, not the timer, never a mission's flag. The mark is put back as it was once the work began, after HOLD s, or as
# soon as he leaves that suit. A key with no task, or too far, only says so in his window.
# The host's own suit cannot be given such a task: the COMM menu orders squadmates (F1 - F3), the player's column has
# no SPECIAL order, and making one up would be faking the game's order. Not done.
# Both windows show the task (packets below): his ('GTK', coop_hud.gd -> coop_task.gd) and the host's ('GTSK',
# viewer.gd -> coop_task.gd): to walk there, to press his key, the work's progress from the game's own clock and
# +0x15D / +0x161, done or cut short.
#   'GTK' / 'GTSK' + version 1 (u8) + state (u8: 0 none, 1 go there, 2 near: press the key, 3 at work, 4 done, 5 the
#   key pressed but the game did not start it, 6 cut short) + code (u8) + progress (u16, per mille) + seconds left
#   (u16, tenths) + the key's name (u8 length + ASCII)
# TN_COOP_TASK=0: his key does nothing and nothing is shown, as before. TN_COOP_TASK_KEY: the key's scancode in hex
# (default 25, K: free in the game's and Uplink's keys, data/controls.txt).
import os, struct, time

from game_addr import ga

ON = os.environ.get('TN_COOP_TASK') != '0'


def _key(s):
    try:
        k = int(s, 16)
    except (TypeError, ValueError):
        return 0x25
    return k if 0 < k < 0x80 else 0x25


KEY = _key(os.environ.get('TN_COOP_TASK_KEY', '25'))
GROUPS, BRAINS, CLOCK = ga(0x3804F0), ga(0x3832F0), ga(0x446AE8)
GROUP_N, BRAIN_N, ENT_N = 0x170, 0x14E, 0x25
G_LEADER, G_TARGET, G_STATE, G_WORKER, G_PX, G_PY, G_START, G_SECS, G_CODE = (
    0x0F, 0xA9, 0x157, 0x158, 0x159, 0x15B, 0x15D, 0x161, 0x162)
B_INUSE, B_GROUP, B_ENT, B_STUCK = 0, 6, 0x0B, 0x129
E_BRAIN, E_X, E_Y = 0x21, 0x0F, 0x13
TO_POINT, TO_UNIT, AT_WORK = 1, 2, 3
CODES = {0x34: 'Repair', 0x19: 'Place charge', 0x42: 'Place charge', 0x3C: 'Electronics', 0x3D: 'Electronics',
         9: 'Fly aircraft'}
NEAR_UNIT = 0x40000                  # 4 units (16.16): the game's rule with the stuck mark, "< 4" (0x256B87)
NEAR_POINT = 3                       # whole units, Manhattan, "<= 3" with the mark (0x255964)
HOLD = 3.0                           # s the mark is kept for the game's look (once a second) to see it
EVERY = 0.1                          # s between two looks here
SEND_EVERY = 0.25                    # s between two packets while there is something to show
SHOW_END = 3.0                       # s "done" / "not started" / "cut short" stays shown
NONE, GO, NEAR, WORK, DONE, NOT_STARTED, CUT = range(7)
NAMES = {0x10: 'Q', 0x11: 'W', 0x12: 'E', 0x13: 'R', 0x14: 'T', 0x15: 'Y', 0x16: 'U', 0x17: 'I', 0x18: 'O', 0x19: 'P',
         0x1E: 'A', 0x1F: 'S', 0x20: 'D', 0x21: 'F', 0x22: 'G', 0x23: 'H', 0x24: 'J', 0x25: 'K', 0x26: 'L', 0x2C: 'Z',
         0x2D: 'X', 0x2E: 'C', 0x2F: 'V', 0x30: 'B', 0x31: 'N', 0x32: 'M'}


def key_name(sc):
    if sc in NAMES:
        return NAMES[sc]
    if 0x3B <= sc <= 0x44:
        return 'F%d' % (sc - 0x3A)
    return '%02X' % sc


# ------------------------------------------------------------------ pure reading (tests: test_coop_task.py)
def parse_group(raw):
    """a group record's task (raw: its 0x170 bytes)"""
    return {'leader': raw[G_LEADER], 'target': struct.unpack_from('<H', raw, G_TARGET)[0], 'state': raw[G_STATE],
            'worker': raw[G_WORKER], 'px': struct.unpack_from('<H', raw, G_PX)[0],
            'py': struct.unpack_from('<H', raw, G_PY)[0], 'start': struct.unpack_from('<I', raw, G_START)[0],
            'secs': raw[G_SECS], 'code': raw[G_CODE]}


def unit_dist(a, b):
    """the game's distance between two entities (x, y as 16.16 ints), in 16.16, as 0x2EC930 counts it: not the
    plane's length but the larger of |dx|, |dy| plus half the smaller (up to 12 % over it on a diagonal)"""
    dx, dy = abs(a[0] - b[0]), abs(a[1] - b[1])
    return max(dx, dy) + (min(dx, dy) >> 1)


def point_dist(a, px, py):
    """the game's distance to a point (0x2558C4): whole units, Manhattan"""
    return abs(px - (a[0] >> 16)) + abs(py - (a[1] >> 16))


def mine(task, brain):
    """a task of the codes above, waiting or at work, for this brain, which leads its group (the game measures the
    leader's distance, and gives the work to +0x158)"""
    return bool(brain) and task['code'] in CODES and task['state'] in (TO_POINT, TO_UNIT, AT_WORK) and \
        task['worker'] == brain and task['leader'] == brain


def judge(task, brain, me_xy, target_xy):
    """what his key would do now: GO (too far), NEAR (the mark would start it), WORK (at work), NONE (no task of his).
    target_xy: the target unit's position, None when it is gone (the game then drops the task)"""
    if not mine(task, brain):
        return NONE
    if task['state'] == AT_WORK:
        return WORK
    if task['state'] == TO_UNIT:
        if target_xy is None or not task['target']:
            return NONE
        return NEAR if unit_dist(me_xy, target_xy) < NEAR_UNIT else GO
    return NEAR if point_dist(me_xy, task['px'], task['py']) <= NEAR_POINT else GO


def progress(task, clock):
    """the work's progress as the game counts it (0x2559B1..0x2559D5): (per mille, tenths of a second left)"""
    total = task['secs'] * 1000
    if total <= 0:
        return 1000, 0
    gone = max(0, (clock - task['start']) & 0xFFFFFFFF)
    gone = gone if gone < 0x80000000 else 0
    return min(1000, gone * 1000 // total), max(0, (total - gone + 99) // 100)


def packet(tag, state, code, permille, left, key):
    name = key_name(key).encode('ascii')
    return tag + struct.pack('<BBBHHB', 1, state, code, max(0, min(1000, permille)), max(0, min(0xFFFF, left)),
                             len(name)) + name


# ------------------------------------------------------------------ in the bridge (coop_guest.py)
class GuestTask:
    def __init__(self, guest, say=print, now=time.time):
        self.guest, self.say, self.now = guest, say, now
        self.want = False             # his key pressed, not looked at yet
        self.held = None              # (brain, the mark's address, what was there, what we wrote, since)
        self.t = 0.0
        self.sent_t, self.last = 0.0, None   # the last packet's (state, code)
        self.end = None               # (state, code, until): done / not started / cut short, shown a moment
        self.was = None               # (brain, code, target): the task last seen at work
        self.said_err = False

    def u8(self, a):
        return self.guest.g.read(a, 1)[0]

    def key(self, sc, down, active):
        """his key (True when it was it)"""
        if not ON or sc != KEY:
            return False
        if down and active and self.guest.gid:
            self.want = True
        return True

    def drop(self):
        """he leaves that suit (another one, he left, the mission ends): the mark put back"""
        self.want, self.was = False, None
        self._put_back('his suit left')

    def _put_back(self, why):
        h = self.held
        if h is None:
            return
        self.held = None
        try:
            g = self.guest.g
            if g.read(h[1], 4) == h[3]:            # (still ours: the game did not write its own since)
                g.write(h[1], h[2])
            self.say('guest: task: stuck mark put back (%s)' % why, flush=True)
        except (OSError, struct.error):
            pass

    def _read(self, gid):
        """(his brain, its group's task, his position, the target's position or None)"""
        gu = self.guest
        g, M = gu.g, gu.master
        rec = g.read(M + ENT_N * gid, ENT_N)
        b = rec[E_BRAIN]
        if not b:
            return 0, None, None, None
        grp = self.u8(BRAINS + BRAIN_N * b + B_GROUP)
        task = parse_group(g.read(GROUPS + GROUP_N * grp, GROUP_N))
        me = (struct.unpack_from('<i', rec, E_X)[0], struct.unpack_from('<i', rec, E_Y)[0])
        tg = None
        t = task['target']
        if t and t < 0x400:
            trec = g.read(M + ENT_N * t, ENT_N)
            if trec[0]:
                tg = (struct.unpack_from('<i', trec, E_X)[0], struct.unpack_from('<i', trec, E_Y)[0])
        return b, task, me, tg

    def tick(self, active):
        """from the bridge's loop: his key looked at, the mark kept or put back, both windows told"""
        if not ON:
            return
        now = self.now()
        if now - self.t < EVERY:
            return
        self.t = now
        gu = self.guest
        gid = gu.gid if active else 0
        try:
            if not gid:
                self.want, self.was = False, None
                self._put_back('no suit of his')
                self._show(now, NONE, 0, 0, 0)
                return
            b, task, me, tg = self._read(gid)
            v = judge(task, b, me, tg) if task else NONE
            clock = struct.unpack('<I', gu.g.read(CLOCK, 4))[0]
            if self.want:
                self.want = False
                self._pressed(v, b, task, clock, now)
            if self.held is not None:
                if v == WORK:
                    self.say('guest: task: the game started the work (%s, %d s)' % (CODES.get(task['code'], '?'),
                                                                                    task['secs']), flush=True)
                    self._put_back('the work began')
                elif self.held[0] != b or v == NONE or now - self.held[4] > HOLD:
                    if v != NONE and self.held[0] == b:
                        self.end = (NOT_STARTED, task['code'], now + SHOW_END)
                        self.say('guest: task: the game did not start it within %.0f s (%s)' % (
                            HOLD, 'still %s' % ('near' if v == NEAR else 'too far')), flush=True)
                    self._put_back('not started' if v != NONE else 'the task is gone')
            # its end: the task at work last time, gone now (done when the target is still there or the group moved
            # on; the game's own end clears the state: 0x255A47 onwards)
            if v == WORK:
                self.was = (b, task['code'], task['target'], task['secs'], task['start'])
                self.end = None
            elif self.was is not None:
                wb, wc, wt, ws, wst = self.was
                self.was = None
                full = (clock - wst) & 0xFFFFFFFF >= ws * 1000 - 300
                self.end = (DONE if full else CUT, wc, now + SHOW_END)
                self.say('guest: task: %s (%s)' % ('done' if full else 'cut short (another order, or the target '
                                                   'or the suit gone)', CODES.get(wc, '?')), flush=True)
            if v == WORK:
                pm, left = progress(task, clock)
                self._show(now, WORK, task['code'], pm, left)
            elif v in (GO, NEAR):
                self._show(now, v, task['code'], 0, 0)
            else:
                self._show(now, NONE, 0, 0, 0)
        except (OSError, struct.error, IndexError) as ex:
            if not self.said_err:
                self.said_err = True
                self.say('guest: task: %r' % (ex,), flush=True)

    def _pressed(self, v, b, task, clock, now):
        gu = self.guest
        if v == NEAR:
            a = BRAINS + BRAIN_N * b + B_STUCK
            old = gu.g.read(a, 4)
            mark = struct.pack('<I', clock or 1)
            if self.held is None or self.held[0] != b:
                self._put_back('another brain')
                self.held = (b, a, old, mark, now)
            else:
                self.held = (b, a, self.held[2], mark, now)
            gu.g.write(a, mark)
            self.say('guest: task: key pressed near the target (%s, unit %d): stuck mark written, the game\'s look '
                     'starts it' % (CODES.get(task['code'], '?'), task['target']), flush=True)
        elif v == GO:
            self.say('guest: task: key pressed too far from the target (%s, unit %d)' % (
                CODES.get(task['code'], '?'), task['target']), flush=True)
        elif v == WORK:
            self.say('guest: task: key pressed while at work', flush=True)
        else:
            self.say('guest: task: key pressed, no task for his suit (the host gives it: COMM -> his squadmate -> '
                     'SPECIAL)', flush=True)

    def _show(self, now, state, code, pm, left):
        if state == NONE and self.end is not None:
            if now < self.end[2]:
                state, code, pm, left = self.end[0], self.end[1], 1000 if self.end[0] == DONE else 0, 0
            else:
                self.end = None
        elif state in (GO, NEAR) and self.end is not None and self.end[0] == NOT_STARTED and now < self.end[2]:
            state = NOT_STARTED
        key = (state, code)
        if state == NONE and self.last in (None, (NONE, 0)):
            self.last = key
            return
        if key == self.last and now - self.sent_t < SEND_EVERY:
            return
        self.sent_t, self.last = now, key
        gu = self.guest
        try:
            gu.s.sendto(packet(b'GTK', state, code, pm, left, KEY), ('127.0.0.1', gu.task_port()))
            gu.s.sendto(packet(b'GTSK', state, code, pm, left, KEY), ('127.0.0.1', gu.host_port()))
        except OSError:
            pass

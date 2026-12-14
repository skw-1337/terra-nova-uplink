# Offline check of coop_task.py (no game, no port: a fake memory and a fake socket): the co-op guest's task key on a
# fake AI group. What is checked: who may use it (a task of the known codes, for his own brain, which leads its group),
# the distances (a unit: < 4 units; a point: whole-unit Manhattan <= 3), the stuck mark written only near and put back
# once the game's state turns to "at work", after HOLD with nothing started, or when he leaves the suit (and never put
# back over a value the game wrote since), the progress from the game's clock, the end (done / cut short), the packets
# to both windows, nothing at all with TN_COOP_TASK=0. Then the game's end as the game decides it (a target destroyed or
# the worker's brain gone while at work: "target lost", not "done"), the mark's time counted on the game's clock (a
# paused game keeps it; a clock gone back puts it back), a mission restarted while at work (no false "done"), a
# TN_COOP_TASK_KEY the guest already uses (back to K), and, from coop_guest.py's source (it cannot be imported here:
# numpy), that the keys it acts on are all in coop_task.TAKEN and that it wires GuestTask as coop_task expects (built
# in Guest.__init__, key in read_input, tick, drop when he leaves a suit, the attributes and ports it reads).
# What this cannot check: the game's offsets themselves (the fake memory is built from coop_task's own constants);
# those were read in the English exe by hand (13/12/2026, see coop_task.py's top).
# python -I live/test_coop_task.py
import ast, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_task')
import coop_task as ct
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

MASTER = 0x3C3240
GID, BRAIN, GROUP, TARGET = 26, 12, 16, 140


class Mem:
    def __init__(self):
        self.m = bytearray(0x500000)
        self.writes = []
        self.fail = None              # (lo, hi): reads there raise OSError (a game that cannot be read)

    def read(self, a, n):
        if self.fail and self.fail[0] <= a < self.fail[1]:
            raise OSError('read failed')
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.writes.append((a, bytes(b)))
        self.m[a:a + len(b)] = b


class Sock:
    def __init__(self):
        self.out = []

    def sendto(self, pk, addr):
        self.out.append((pk, addr))


class Clock:
    def __init__(self):
        self.t = 1000.0

    def __call__(self):
        return self.t


class Guest:
    def __init__(self):
        self.g, self.master, self.gid, self.s, self.nent = Mem(), MASTER, GID, Sock(), 300

    def task_port(self):
        return 47832

    def host_port(self):
        return 47821


def put_ent(g, e, x, y, brain=0, cls=4, typ=7):
    a = MASTER + ct.ENT_N * e
    g.m[a] = 1
    g.m[a + ct.E_CLASS], g.m[a + ct.E_TYPE] = cls, typ
    g.m[a + ct.E_BRAIN] = brain
    struct.pack_into('<ii', g.m, a + ct.E_X, int(x * 65536), int(y * 65536))


def put_task(g, state=ct.TO_UNIT, code=0x3D, worker=BRAIN, leader=BRAIN, target=TARGET, secs=30, start=0, px=0, py=0,
             group=GROUP):
    a = ct.GROUPS + ct.GROUP_N * group
    g.m[a + ct.G_LEADER] = leader
    struct.pack_into('<H', g.m, a + ct.G_TARGET, target)
    g.m[a + ct.G_STATE] = state
    g.m[a + ct.G_WORKER] = worker
    struct.pack_into('<HHI', g.m, a + ct.G_PX, px, py, start)
    g.m[a + ct.G_SECS] = secs
    g.m[a + ct.G_CODE] = code


def set_clock(g, ms):
    struct.pack_into('<I', g.m, ct.CLOCK, ms)


def stuck(g):
    return struct.unpack_from('<I', g.m, ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK)[0]


def fresh(dist=2.0):
    gu = Guest()
    clk = Clock()
    said = []
    t = ct.GuestTask(gu, say=lambda *a, **k: said.append(a[0]), now=clk)
    put_ent(gu.g, GID, 100.0, 100.0, BRAIN)
    put_ent(gu.g, TARGET, 100.0 + dist, 100.0)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_GROUP] = GROUP
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_INUSE] = 1
    put_task(gu.g)
    set_clock(gu.g, 50000)
    return gu, clk, t, said


def step(t, clk, s=0.11, active=True):
    clk.t += s
    t.tick(active)


def last_pk(gu, tag):
    for pk, addr in reversed(gu.s.out):
        if pk[:len(tag)] == tag and pk[len(tag):len(tag) + 1] == b'\x01':
            return pk
    return None


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(('ok   ' if ok else 'FAIL ') + what)
        fails += 0 if ok else 1

    # ---- pure logic
    raw = bytearray(ct.GROUP_N)
    raw[ct.G_LEADER], raw[ct.G_STATE], raw[ct.G_WORKER], raw[ct.G_SECS], raw[ct.G_CODE] = 5, 2, 5, 20, 0x34
    struct.pack_into('<H', raw, ct.G_TARGET, 77)
    struct.pack_into('<HHI', raw, ct.G_PX, 10, 11, 1234)
    tk = ct.parse_group(bytes(raw))
    check(tk == {'leader': 5, 'target': 77, 'state': 2, 'worker': 5, 'px': 10, 'py': 11, 'start': 1234, 'secs': 20,
                 'code': 0x34}, 'parse_group reads the fields at the game\'s offsets')
    me = (100 << 16, 100 << 16)
    check(ct.judge(tk, 5, me, ((103 << 16), 100 << 16)) == ct.NEAR, 'a unit 3 units away: near')
    check(ct.judge(tk, 5, me, ((104 << 16), 100 << 16)) == ct.GO, 'a unit exactly 4 units away: too far (the game: < 4)')
    check(ct.unit_dist(me, ((103 << 16), (102 << 16))) == 0x40000, 'the game\'s distance: 3 and 2 -> 3 + 1 = 4 '
          '(0x2EC930: the larger plus half the smaller), not 3.6')
    check(ct.judge(tk, 5, me, ((103 << 16), (102 << 16))) == ct.GO, '... so 3 by 2 units away is not near')
    check(ct.unit_dist(me, ((97 << 16), (99 << 16) - 1)) == 0x30000 + (0x10001 >> 1), 'the game\'s distance: '
          'negative sides, its halving')
    check(ct.judge(tk, 5, me, None) == ct.NONE, 'the target gone: no task')
    check(ct.judge(tk, 6, me, ((101 << 16), 100 << 16)) == ct.NONE, 'another brain\'s task: none for him')
    tk2 = dict(tk, leader=9)
    check(ct.judge(tk2, 5, me, ((101 << 16), 100 << 16)) == ct.NONE, 'not the leader of his group: none (the game '
          'measures the leader)')
    tk3 = dict(tk, code=0x0D)
    check(ct.judge(tk3, 5, me, ((101 << 16), 100 << 16)) == ct.NONE, 'another order\'s code (move there): none')
    tp = dict(tk, state=1, px=102, py=101)
    check(ct.judge(tp, 5, me, None) == ct.NEAR, 'a point 2 + 1 whole units away: near (<= 3)')
    tp = dict(tk, state=1, px=103, py=101)
    check(ct.judge(tp, 5, me, None) == ct.GO, 'a point 3 + 1 whole units away: too far')
    check(ct.judge(dict(tk, state=3), 5, me, None) == ct.WORK, 'state 3: at work')
    check(ct.progress(dict(tk, state=3, start=1000, secs=20), 11000) == (500, 100), 'progress: half of 20 s, 10.0 s left')
    check(ct.progress(dict(tk, state=3, start=1000, secs=20), 900)[0] == 0, 'progress: a clock before the start: 0')
    check(ct.progress(dict(tk, state=3, start=1000, secs=20), 99000)[0] == 1000, 'progress: capped at 1000')
    check(ct.progress(dict(tk, state=3, start=0xFFFFF000, secs=10), 0x1000)[0] == 819, 'progress: the clock wrapping')
    pk = ct.packet(b'GTK', ct.WORK, 0x34, 500, 100, 0x25)
    check(pk == b'GTK' + struct.pack('<BBBHHB', 1, 3, 0x34, 500, 100, 1) + b'K', 'the packet\'s layout')
    check(ct.key_name(0x3F) == 'F5' and ct.key_name(0x25) == 'K' and ct._key('zz') == 0x25 and ct._key('16') == 0x16,
          'key names, TN_COOP_TASK_KEY parsing')

    # ---- the key near the target: the mark written, put back once the game starts the work
    gu, clk, t, said = fresh(2.0)
    step(t, clk)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] == ct.NEAR, 'near, key not pressed: nothing written, '
          '"press the key" shown')
    check(last_pk(gu, b'GTSK') is not None and any(a == ('127.0.0.1', 47821) for p, a in gu.s.out),
          '... and the host window told too')
    gu.g.writes.clear()
    check(t.key(ct.KEY, True, True) is True, 'his key is taken')
    step(t, clk)
    check(stuck(gu.g) == 50000, 'pressed near: the stuck mark = the game\'s clock')
    check(len(gu.g.writes) == 1 and gu.g.writes[0][0] == ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK,
          '... and that dword is the only thing written in the game')
    put_task(gu.g, state=ct.AT_WORK, start=50500, secs=30)       # the game's look started it
    set_clock(gu.g, 65500)
    step(t, clk)
    check(stuck(gu.g) == 0, 'the game started the work: the mark put back as it was (0)')
    p = last_pk(gu, b'GTK')
    check(p[4] == ct.WORK and struct.unpack_from('<H', p, 6)[0] == 500, 'at work: shown, 50 % from the game\'s clock')
    gu.g.writes.clear()
    put_task(gu.g, state=4, start=50500, secs=30)                 # the game's own end
    set_clock(gu.g, 80600)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.DONE and not gu.g.writes, 'its end after the full time: "done", nothing written')
    clk.t += ct.SHOW_END + 0.5
    put_task(gu.g, state=0)
    t.tick(True)
    check(last_pk(gu, b'GTK')[4] == ct.NONE, '... then nothing shown')

    # ---- the key too far: nothing written
    gu, clk, t, said = fresh(6.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] == ct.GO, 'pressed 6 units away: nothing written, "walk there"')

    # ---- no task: nothing
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, worker=BRAIN + 1, leader=BRAIN + 1)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 0 and any('no task' in s for s in said), 'another suit\'s task: nothing written, said so')

    # ---- not started within HOLD: put back, "not started" shown
    gu, clk, t, said = fresh(3.5)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 50000, 'pressed at 3.5 units: the mark written')
    set_clock(gu.g, 50000 + ct.HOLD + 100)
    step(t, clk, 3.2)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] == ct.NOT_STARTED, 'nothing started after HOLD ms of the '
          'game\'s clock: put back, "not started" shown')

    # ---- the game paused (its clock still) for longer than HOLD: the mark kept for its look on resume
    gu, clk, t, said = fresh(3.5)
    t.key(ct.KEY, True, True)
    step(t, clk)
    step(t, clk, 10.0)
    check(stuck(gu.g) == 50000, 'the game\'s clock still for 10 s of the PC\'s: the mark kept')
    set_clock(gu.g, 51200)
    step(t, clk)
    check(stuck(gu.g) == 50000, '... 1.2 s of the game\'s clock after its resume: still kept')
    set_clock(gu.g, 50000 + ct.HOLD + 1)
    step(t, clk)
    check(stuck(gu.g) == 0, '... put back after HOLD ms of the game\'s clock')
    gu, clk, t, said = fresh(3.5)
    t.key(ct.KEY, True, True)
    step(t, clk)
    step(t, clk, ct.HOLD_WALL + 1)
    check(stuck(gu.g) == 0, 'the game\'s clock stopped longer than HOLD_WALL: put back anyway')
    gu, clk, t, said = fresh(3.5)
    t.key(ct.KEY, True, True)
    step(t, clk)
    set_clock(gu.g, 200)
    step(t, clk)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] != ct.NOT_STARTED, 'the game\'s clock gone back (a restart): '
          'the mark put back, no "not started"')

    # ---- the game wrote its own mark meanwhile: left alone
    gu, clk, t, said = fresh(1.0)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK:ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK + 4] = \
        struct.pack('<I', 777)
    t.key(ct.KEY, True, True)
    step(t, clk)
    struct.pack_into('<I', gu.g.m, ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK, 999)
    set_clock(gu.g, 50000 + ct.HOLD + 100)
    step(t, clk, 3.2)
    check(stuck(gu.g) == 999, 'a value the game wrote after ours: not overwritten when putting back')

    # ---- he leaves the suit: put back at once
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    t.drop()
    check(stuck(gu.g) == 0, 'he leaves the suit (drop): the mark put back')
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    step(t, clk, active=False)
    check(stuck(gu.g) == 0, 'his suit destroyed / watching the host (not active): the mark put back')

    # ---- cut short: another order replaced it while at work
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 55000)
    step(t, clk)
    put_task(gu.g, state=ct.TO_UNIT, code=0x0D)
    set_clock(gu.g, 56000)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.CUT, 'the task replaced at 6 s of 30: "cut short"')

    # ---- the target destroyed while at work: the game keeps counting, then skips it: "target lost", not "done"
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 60000)
    step(t, clk)
    gu.g.m[MASTER + ct.ENT_N * TARGET] = 0                        # destroyed halfway
    set_clock(gu.g, 65000)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.WORK, 'target destroyed halfway: still "at work" (the game keeps state 3)')
    put_task(gu.g, state=0, start=50000, secs=30)                 # (the game's end: state 0, the rest kept)
    set_clock(gu.g, 80100)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.LOST and any('skipped' in x for x in said),
          '... at the end: "target lost", not "done"')
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 60000)
    step(t, clk)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_INUSE] = 0      # the worker's brain gone
    step(t, clk)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_INUSE] = 1
    put_task(gu.g, state=ct.GAME_END, start=50000, secs=30)
    set_clock(gu.g, 80100)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.LOST, 'the worker\'s brain gone while at work: "target lost" at the end')
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 60000)
    step(t, clk)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_INUSE] = 0      # gone at its end
    put_task(gu.g, state=0, start=50000, secs=30)
    set_clock(gu.g, 80100)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.LOST, 'the worker\'s brain gone at the end: "target lost"')
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)        # a finished task, then another one begun
    set_clock(gu.g, 60000)
    gu.g.m[MASTER + ct.ENT_N * TARGET] = 0
    step(t, clk)
    gu.g.m[MASTER + ct.ENT_N * TARGET] = 1
    put_task(gu.g, state=ct.AT_WORK, start=61000, secs=10)
    set_clock(gu.g, 62000)
    step(t, clk)
    put_task(gu.g, state=ct.GAME_END, start=61000, secs=10)
    set_clock(gu.g, 71100)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.DONE, 'a new task (another start): what the old one lost is not carried over')

    # ---- the mission restarted while at work (the game's clock back): no false "done"
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 65000)
    step(t, clk)
    put_task(gu.g, state=0)
    set_clock(gu.g, 300)
    step(t, clk)
    p = last_pk(gu, b'GTK')
    check(p[4] not in (ct.DONE, ct.LOST, ct.CUT) and any('went back' in x for x in said),
          'the game\'s clock gone back at the end: no "done", said so')
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    set_clock(gu.g, 65000)
    step(t, clk)
    set_clock(gu.g, 300)                                          # restarted, its group again at work (other start)
    put_task(gu.g, state=ct.AT_WORK, start=100, secs=30)
    step(t, clk)
    check(last_pk(gu, b'GTK')[4] == ct.WORK, '... and a new task at work after it: shown at work')

    # ---- review of 14/12/2026
    # 1. reads failing after the mark was written: put back at once, not left behind
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 50000, 'review 1: the mark written')
    gu.g.fail = (MASTER, MASTER + ct.ENT_N * 400)                 # (the entity table cannot be read any more)
    step(t, clk)
    check(stuck(gu.g) == 0 and t.held is None, 'review 1: the entity table unreadable: the mark put back at once')
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    gu.g.fail = (0, 0x500000)                                     # (nothing can be read: not even the mark)
    step(t, clk)
    step(t, clk)
    check(stuck(gu.g) == 50000 and t.held is not None, 'review 1: nothing readable: the mark kept to try again')
    gu.g.fail = (MASTER, MASTER + ct.ENT_N * 400)                 # (the mark readable again, the rest not)
    step(t, clk)
    check(stuck(gu.g) == 0 and t.held is None, '... put back as soon as it can be')
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    t.said_err = True
    t._read = lambda gid: (_ for _ in ()).throw(KeyError('x'))   # (an error tick does not catch: the finally)
    try:
        step(t, clk, ct.HOLD_WALL + 1)
    except KeyError:
        pass
    check(stuck(gu.g) == 0, 'review 1: any error, HOLD_WALL of the PC\'s clock gone: put back by the finally')
    # 2. the bridge ends while held: live_bridge.py's atexit drops it
    src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'live_bridge.py'), encoding='utf-8').read()
    check('atexit.register(lambda: guest and guest.task.drop())' in src, 'review 2: the bridge\'s exit puts the mark '
          'back (atexit, guest.task.drop)')
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    real_read = gu.g.read
    gu.g.read = lambda a, n: None                                 # (tnre: a failed read returns None, no raise)
    t.drop()
    check(t.held is not None and stuck(gu.g) == 50000, '... reads returning None: no raise, the mark kept to try again '
          '(not taken for the game\'s own value)')
    gu.g.read = real_read
    t.drop()
    check(t.held is None and stuck(gu.g) == 0, '... put back once the mark can be read')
    # (second review) a read returning None in tick: the mark kept, then put back
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    real_read = gu.g.read
    gu.g.read = lambda a, n: None
    step(t, clk)
    check(t.held is not None and stuck(gu.g) == 50000, 'review 2b: tick with reads None: the mark not dropped unseen')
    gu.g.read = real_read
    set_clock(gu.g, 50000 + ct.HOLD + 1)
    step(t, clk)
    check(t.held is None and stuck(gu.g) == 0, '... put back once reads come back')
    # (second review) a key pressed while reads fail: not kept for a later good look
    gu, clk, t, said = fresh(1.0)
    gu.g.fail = (MASTER, MASTER + ct.ENT_N * 400)
    t.key(ct.KEY, True, True)
    step(t, clk)
    gu.g.fail = None
    step(t, clk)
    check(stuck(gu.g) == 0 and t.held is None and not t.want, 'review 2b: a key pressed during failing reads: dropped, '
          'no mark at the next good look')
    # (second review) the hold moves to another brain while the old mark cannot be put back: no new mark
    gu, clk, t, said = fresh(1.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    B2 = BRAIN + 1
    put_ent(gu.g, GID, 100.0, 100.0, B2)                          # (his suit now on brain B2, same group)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * B2 + ct.B_GROUP] = GROUP
    gu.g.m[ct.BRAINS + ct.BRAIN_N * B2 + ct.B_INUSE] = 1
    put_task(gu.g, worker=B2, leader=B2)
    a1 = ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK
    a2 = ct.BRAINS + ct.BRAIN_N * B2 + ct.B_STUCK
    real_read = gu.g.read
    gu.g.read = lambda a, n: (_ for _ in ()).throw(OSError('x')) if a == a1 else real_read(a, n)
    # (the tick's own put-back fails too: A's mark cannot be read)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(t.held is not None and t.held[0] == BRAIN and stuck(gu.g) == 50000 and
          struct.unpack_from('<I', gu.g.m, a2)[0] == 0, 'review 2b: old brain\'s mark not put back: kept, no mark on '
          'the new brain')
    gu.g.read = real_read
    step(t, clk)
    check(stuck(gu.g) == 0, '... the old brain\'s mark put back once readable')
    # 4. the target's slot holds another kind of unit than when his task was first seen: no mark
    gu, clk, t, said = fresh(2.0)
    step(t, clk)
    put_ent(gu.g, TARGET, 102.0, 100.0, cls=0, typ=3)             # (destroyed, its slot reused by a new unit)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] == ct.NONE, 'review 4: target slot reused (another class / '
          'type): no mark, no task shown')
    put_task(gu.g, code=0x34)                                     # (a new order on the new unit: taken)
    step(t, clk)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 50000, '... a new order on that unit: its kind seen anew, the mark written')
    # (second review) target destroyed while at work, slot reused, same task ordered on the new unit: seen anew
    gu, clk, t, said = fresh(2.0)
    put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
    step(t, clk)
    put_ent(gu.g, TARGET, 102.0, 100.0, cls=0, typ=3)             # (destroyed while at work, slot reused)
    put_task(gu.g, state=ct.TO_UNIT)                              # (same code ordered on the new unit, one look)
    set_clock(gu.g, 50500)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 50500, 'review 4b: back from at work to "reach it" (a new order): the new unit taken')
    # 5. the order changes after the press, before the game's look: put back at once
    gu, clk, t, said = fresh(2.0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    put_ent(gu.g, TARGET + 1, 101.0, 100.0)
    put_task(gu.g, target=TARGET + 1)                             # (another target, still near)
    set_clock(gu.g, 50300)
    step(t, clk)
    check(stuck(gu.g) == 0 and t.held is None and last_pk(gu, b'GTK')[4] == ct.NEAR,
          'review 5: re-ordered within HOLD: the mark put back at once, no "not started"')
    gu, clk, t, said = fresh(1.0)
    put_task(gu.g, state=ct.TO_POINT, target=0, px=101, py=100)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 50000, 'review 5: a point task, pressed near: the mark written')
    put_task(gu.g, state=ct.TO_POINT, target=0, px=102, py=100)
    step(t, clk)
    check(stuck(gu.g) == 0, '... another point ordered: put back at once')
    # 7. the work cut in its last 300 ms: not "done"
    def at_work_then(state, clock_end, code=0x3D, start=50000, target=TARGET, last=79800):
        gu, clk, t, said = fresh(1.0)
        put_task(gu.g, state=ct.AT_WORK, start=50000, secs=30)
        set_clock(gu.g, last)
        step(t, clk)
        put_task(gu.g, state=state, code=code, start=start, secs=30, target=target)
        set_clock(gu.g, clock_end)
        step(t, clk)
        return t.end[0] if t.end else last_pk(gu, b'GTK')[4]   # (the end; a new task near shows itself)
    check(at_work_then(0, 79900) == ct.CUT, 'review 7: state 0 at 29.9 s of 30: cut short (no 300 ms tolerance)')
    check(at_work_then(ct.TO_UNIT, 80100, code=0x34) == ct.CUT, 'review 7: a new task just after the time but before '
          'the game\'s end was seen: cut short')
    check(at_work_then(ct.GAME_END, 80050) == ct.DONE, 'review 7: state 4 (only the game\'s end writes it): done')
    check(at_work_then(0, 80100) == ct.DONE, 'review 7: state 0, same code, target and start, after the time: done')
    check(at_work_then(0, 80100, code=0x0D) == ct.CUT, 'review 7: state 0 with another code: cut short')
    check(at_work_then(ct.TO_UNIT, 80200, code=0x34, last=80050) == ct.DONE, 'review 7: our last look at work '
          'already past the time: the game\'s end came first, done')
    # 8. the game's clock jumped forward (a save loaded): no end shown
    check(at_work_then(0, 79800 + 30000 + ct.JUMP + 1, last=79800) not in (ct.DONE, ct.LOST, ct.CUT),
          'review 8: the clock jumped by more than the task\'s time + 2 s: no end shown')
    check(ct.ended(30, 1000, 40000, False, 7000) is None and ct.ended(30, 1000, 31100, False, 31000) == ct.DONE,
          'review 8: ended() with the last look\'s clock: a jump is a restart, a step is not')
    # 10. a target index past the entity table: not read
    gu, clk, t, said = fresh(1.0)
    gu.nent = TARGET                                              # (the table ends before the target's slot)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK') is None, 'review 10: target index >= the table\'s size: '
          'not read, no task')
    # 11. his brain in group 0: no group of his, that record not read as his
    gu, clk, t, said = fresh(1.0)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_GROUP] = 0
    put_task(gu.g, group=0)
    t.key(ct.KEY, True, True)
    step(t, clk)
    check(stuck(gu.g) == 0 and any('no task' in x for x in said), 'review 11: group 0: no task, no mark')

    # ---- pure: the end, the clock
    check(ct.ended(30, 1000, 31001, False) == ct.DONE and ct.ended(30, 1000, 31001, True) == ct.LOST and
          ct.ended(30, 1000, 20000, False) == ct.CUT and ct.ended(30, 1000, 500, False) is None,
          'ended(): done / target lost / cut short / clock back')
    check(ct.ended(30, 1000, 31000, False) == ct.CUT, 'ended(): exactly the time is not over yet (the game: "> time", '
          '0x2559D3)')
    check(ct.since(0x10, 0xFFFFFFF0) == 0x20 and ct.since(5, 10) is None, 'since(): the wrap, a clock gone back')

    # ---- TN_COOP_TASK_KEY a key the guest already uses: back to K
    said2 = []
    check(all(ct._key('%X' % k, lambda *a, **kw: said2.append(a[0])) == 0x25 for k in (0x1C, 0x42, 0x02, 0x14, 0x29,
                                                                                    0x11, 0x06)) and said2,
          'TN_COOP_TASK_KEY=1C / 42 / 02 / 14 / 29 / 11 / 06: K instead, said')
    check(ct._key('26') == 0x26, 'a free key (L): taken')

    # ---- coop_guest.py's source: its keys all in TAKEN, GuestTask wired as coop_task expects
    here = os.path.dirname(os.path.abspath(__file__))

    def consts(name):
        tree = ast.parse(open(os.path.join(here, name), encoding='utf-8').read())
        out = {}
        for n in tree.body:
            if isinstance(n, ast.Assign):
                for tg in n.targets:
                    names = [tg] if isinstance(tg, ast.Name) else list(tg.elts) if isinstance(tg, ast.Tuple) else []
                    vals = [n.value] if isinstance(tg, ast.Name) else list(n.value.elts) \
                        if isinstance(n.value, ast.Tuple) else []
                    for nm, vl in zip(names, vals):
                        if isinstance(nm, ast.Name):
                            try:
                                out[nm.id] = ast.literal_eval(vl)
                            except ValueError:
                                pass
        return tree, out

    gtree, gc = consts('coop_guest.py')
    used = {gc['F8'], gc['DROPSHIP'], gc['STOP_KEY']} | set(gc['WEAPON_KEYS']) | set(gc['TARGET_KEYS']) | \
        set(gc['KEYS']) | set(gc['SHIFT'])
    used.add(consts('coop_crouch.py')[1]['KEY'])
    eq = consts('guest_equipment.py')[1]
    used |= {eq['KEY_5'], eq['CTRL']}
    check(used <= ct.TAKEN, 'every key coop_guest.py / coop_crouch.py / guest_equipment.py act on is in TAKEN '
          '(missing: %s)' % sorted('%02X' % k for k in used - ct.TAKEN))
    guest = next(n for n in gtree.body if isinstance(n, ast.ClassDef) and n.name == 'Guest')
    meth = {f.name: ast.get_source_segment(open(os.path.join(here, 'coop_guest.py'), encoding='utf-8').read(), f)
            for f in guest.body if isinstance(f, ast.FunctionDef)}
    attrs = {a.attr for f in ast.walk(guest) if isinstance(f, ast.Assign) for tg in f.targets
             for a in ast.walk(tg) if isinstance(a, ast.Attribute) and isinstance(a.value, ast.Name)
             and a.value.id == 'self'}
    check({'g', 'master', 'gid', 's', 'task'} <= attrs and 'task_port' in meth and 'host_port' in meth,
          'Guest has what GuestTask reads: self.g, self.master, self.gid, self.s, task_port(), host_port()')
    check('self.task = GuestTask(self' in meth['__init__'], 'GuestTask built in Guest.__init__')
    check('self.task.key(sc, down, active)' in meth['read_input'], 'his key handed to it in read_input')
    check(sum('self.task.tick(' in m for m in meth.values()) == 1, 'its tick called once, from the bridge\'s loop')
    check(sum('self.task.drop()' in m for m in meth.values()) >= 2 and 'self.task.drop()' in meth.get('let_go', ''),
          'drop() when he leaves (let_go) and when his suit changes')

    # ---- a key while not driving a suit: not kept for later
    gu, clk, t, said = fresh(1.0)
    gu.gid = 0
    t.key(ct.KEY, True, True)
    check(not t.want, 'his key with no suit: not kept')

    # ---- TN_COOP_TASK=0: nothing
    ct.ON = False
    gu, clk, t, said = fresh(1.0)
    check(t.key(ct.KEY, True, True) is False, 'TN_COOP_TASK=0: his key is not taken')
    step(t, clk)
    check(stuck(gu.g) == 0 and not gu.s.out and not gu.g.writes, '... nothing written, nothing sent')
    ct.ON = True
    print('%d failure(s)' % fails)
    return fails


if __name__ == '__main__':
    sys.exit(1 if main() else 0)

# Offline check of coop_task.py (no game, no port: a fake memory and a fake socket): the co-op guest's task key on a
# fake AI group. What is checked: who may use it (a task of the known codes, for his own brain, which leads its group),
# the distances (a unit: < 4 units; a point: whole-unit Manhattan <= 3), the stuck mark written only near and put back
# once the game's state turns to "at work", after HOLD with nothing started, or when he leaves the suit (and never put
# back over a value the game wrote since), the progress from the game's clock, the end (done / cut short), the packets
# to both windows, nothing at all with TN_COOP_TASK=0.
# python -I live/test_coop_task.py
import os, struct, sys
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

    def read(self, a, n):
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
        self.g, self.master, self.gid, self.s = Mem(), MASTER, GID, Sock()

    def task_port(self):
        return 47832

    def host_port(self):
        return 47821


def put_ent(g, e, x, y, brain=0):
    a = MASTER + ct.ENT_N * e
    g.m[a] = 1
    g.m[a + ct.E_BRAIN] = brain
    struct.pack_into('<ii', g.m, a + ct.E_X, int(x * 65536), int(y * 65536))


def put_task(g, state=ct.TO_UNIT, code=0x3D, worker=BRAIN, leader=BRAIN, target=TARGET, secs=30, start=0, px=0, py=0):
    a = ct.GROUPS + ct.GROUP_N * GROUP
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
    step(t, clk, ct.HOLD + 0.2)
    check(stuck(gu.g) == 0 and last_pk(gu, b'GTK')[4] == ct.NOT_STARTED, 'nothing started after HOLD: put back, '
          '"not started" shown')

    # ---- the game wrote its own mark meanwhile: left alone
    gu, clk, t, said = fresh(1.0)
    gu.g.m[ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK:ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK + 4] = \
        struct.pack('<I', 777)
    t.key(ct.KEY, True, True)
    step(t, clk)
    struct.pack_into('<I', gu.g.m, ct.BRAINS + ct.BRAIN_N * BRAIN + ct.B_STUCK, 999)
    step(t, clk, ct.HOLD + 0.2)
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

# Offline check of coop_guest.py relay for an online guest (no game, no port): the sky's offset (SKYO, with the
# bridge's still byte) goes when it changes at most 5 a second, at once when the byte changes, and unchanged again every
# 0.5 s (RELAY_KEEP: it goes unreliable, coop_net.gd send_fast, a lost one is soon replaced); the other tags unchanged
# every 2 s as before.
# python live/test_coop_sky_relay.py   (exit 0 = all passed)
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_sky_relay')
import coop_guest as cg
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Sock:
    def __init__(self):
        self.sent = []

    def sendto(self, pk, to):
        self.sent.append((now[0], pk))


now = [1000.0]
cg.time.time = lambda: now[0]
gu = cg.Guest.__new__(cg.Guest)
gu.remote, gu.relayed, gu.s = True, {}, Sock()


def sky(x, still):
    return b'SKYO' + struct.pack('<2f', x, 0.0) + struct.pack('<I', 7) + bytes([still])


def run(until, pk_at, force_at=()):
    """the bridge's reads ten times a second until `until`: pk_at(t) the packet, force when the byte changed"""
    while now[0] < until - 1e-9:
        t = round(now[0], 3)
        gu.relay(*pk_at(t), *([True] if t in force_at else []))
        now[0] = round(now[0] + 0.1, 3)


run(1003.0, lambda t: (sky(10.0, 1),))                     # paused: the same offset 3 s
skyo = [t for t, p in gu.s.sent if p[3:7] == b'SKYO']
gaps = [round(b - a, 3) for a, b in zip(skyo, skyo[1:])]
check(skyo and all(p.startswith(b'LIV') for _, p in gu.s.sent), "relayed as 'LIV' + the packet")
check(gaps and max(gaps) <= 0.5 + 1e-6, 'the same offset again every 0.5 s (gaps %s)' % gaps)
n = len(gu.s.sent)
run(1003.5, lambda t: (sky(10.0 + (t - 1003.0), 1),))      # changing: at most every 0.2 s
moving = [t for t, p in gu.s.sent[n:]]
check(all(round(b - a, 3) >= 0.2 - 1e-6 for a, b in zip(moving, moving[1:])), 'changing: at most 5 a second')
n = len(gu.s.sent)
gu.relay(sky(10.55, 0), True)                              # the byte changed: at once, even 0.1 s after the last
check(len(gu.s.sent) == n + 1 and gu.s.sent[-1][1][-1] == 0, 'the still byte changed: sent at once')

gu.relayed = {}
gu.s.sent = []
run(1010.0, lambda t: (b'WAYP' + struct.pack('<2fI', 1.0, 2.0, 3),))
wayp = [t for t, p in gu.s.sent]
wg = [round(b - a, 3) for a, b in zip(wayp, wayp[1:])]
check(wg and min(wg) >= 2.0 - 1e-6, 'WAYP unchanged: every 2 s as before (gaps %s)' % wg)

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)

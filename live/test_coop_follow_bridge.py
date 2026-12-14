# Offline check of the host bridge's side of the guest's map / HUD follow (review of 14/12/2026), no game, no port:
# coop_guest.py's 'CKQ' (his window has no cockpit picture in the mission: the cockpit at the next HUD tick, CKQ_GAP s
# apart at most, never taken as his return after an 'X') and coop_lobby.py's "msnsum" (the host's mission file's MD5,
# only for the mission editor's slots and the generator's files, read again when the file changes).
# python live/test_coop_follow_bridge.py
import os, sys, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_follow_bridge')
import coop_guest as cg
import coop_lobby as cl
test_guard.seal()

fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


class Rx:
    def __init__(self, pks):
        self.pks = list(pks)

    def recvfrom(self, n):
        if not self.pks:
            raise BlockingIOError
        return self.pks.pop(0), None


gu = cg.Guest.__new__(cg.Guest)
gu.tpl_t = 1e12
gu.joined = False
gu.x_t = -1e9
gu.rx = Rx([b'CKQ'])
gu.read_input(True)
check(gu.tpl_t == 0.0, "'CKQ': the cockpit sent at the next HUD tick")
check(not gu.joined, "... not taken for his return (only his 'R' or input does that)")
gu.tpl_t = 5.0
gu.rx = Rx([b'CKQ'])
gu.read_input(True)
check(gu.tpl_t == 5.0, "a second 'CKQ' within CKQ_GAP s: not taken")
gu.ckq_t -= cg.CKQ_GAP
gu.rx = Rx([b'CKQ'])
gu.read_input(True)
check(gu.tpl_t == 0.0, "... CKQ_GAP s later: taken")

check(cl.stamped('MISS18.RES') and cl.stamped('miss28.res') and cl.stamped('MISSFLAT.RES'), "stamped: editor slots, generator files")
check(not cl.stamped('MISS3.RES') and not cl.stamped('MISS21.RES'), "... not the campaign's (another language's copy differs)")
d = test_guard.path('data')
os.makedirs(d, exist_ok=True)
lb = cl.Lobby.__new__(cl.Lobby)
lb.data_dir = d
check(lb.msn_sum('MISS18.RES') == '', "no file: no stamp")
p = os.path.join(d, 'MISS18.RES')
with open(p, 'wb') as f:
    f.write(b'one mission')
check(lb.msn_sum('MISS18.RES') == hashlib.md5(b'one mission').hexdigest(), "the host's file: its MD5")
with open(p, 'wb') as f:
    f.write(b'another mission, longer')
check(lb.msn_sum('MISS18.RES') == hashlib.md5(b'another mission, longer').hexdigest(), "the file changed: read again")
with open(os.path.join(d, 'MISS3.RES'), 'wb') as f:
    f.write(b'campaign')
check(lb.msn_sum('MISS3.RES') == '' and lb.msn_sum('') == '', "a campaign mission, none: no stamp")
lb2 = cl.Lobby.__new__(cl.Lobby)
check(lb2.msn_sum('MISS18.RES') == '', "a Lobby with no game folder: no stamp")

print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)

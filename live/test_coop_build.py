# Test of live/coop_build.py without the game: a fake memory with the bytes TN+ coop builds leave at the pieces' sites
# (the game's own code, coop3 = the stable build, coop5, coop6, coop7), the verdict, the log line and the 'TNB' packet. Also:
# the sites agree with the bridge's own (coop_target.py, coop_guest.py), and the lines the launcher reads
# (TerraNovaUplink.cs TnpCoopWant: WANT, CAVE, Piece) still read as the table.   python live/test_coop_build.py
import json, os, re, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_build')
import coop_build as cb
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


class Mem:
    def __init__(self, cave=True, pace=False, **sites):
        self.b = {}
        if cave:
            self.put(cb.CAVE, b'\xe8\x1b\xc9\xe6\xff')         # (coop6's first bytes there; any non-zero)
        if pace:
            self.put(cb.CAVE + 0xB4, cb.PACE_SIG)              # (coop7: the record word saved, somewhere in the cave)
        for a, v in sites.values():
            self.put(a, v)

    def put(self, a, v):
        for i, x in enumerate(v):
            self.b[a + i] = x

    def read(self, a, n):
        return bytes(self.b.get(a + i, 0) for i in range(n))


def call(site, target):
    return b'\xe8' + struct.pack('<i', target - (site + 5))


GAME_SOUND = bytes.fromhex('668B1D50134400')                  # the game's own code at the sites (TNPlusCoop.cs Old)
GAME_VOICE = bytes.fromhex('E851F40300')                      # (a call too: to 0x2CEC20, not into the cave)
SOUND = (0x29055D, bytes.fromhex('E817AD1D009090'))           # coop4 and later (TNPlusCoop.cs New)
VOICE = (0x28F7CA, bytes.fromhex('E8C2BA1D00'))               # coop6
BUILDS = {
    'coop7': Mem(pace=True, s=SOUND, v=VOICE),
    'coop6': Mem(s=SOUND, v=VOICE),
    'coop5': Mem(s=SOUND, v=(0x28F7CA, GAME_VOICE)),
    'coop3': Mem(s=(0x29055D, GAME_SOUND), v=(0x28F7CA, GAME_VOICE)),
}


def judge(mem):
    said, sent = [], []
    b = cb.Build(mem, sent.append, lambda *a, **k: said.append(' '.join(map(str, a))))
    b.tick(100.0)                                             # (the cave just seen: not judged yet)
    first = (b.has('pace'), len(sent))
    b.tick(100.6)
    b.tick(101.2)                                             # (in place SETTLE s: judged)
    return b, said, sent, first


check('the sites are the bridge\'s own', cb.CAVE == __import__('coop_target').CAVE and
      cb.CAVE_END == __import__('coop_target').CAVE_END and
      [p.site for p in cb.PIECES if p.name == 'target'] == [__import__('coop_target').VOICE_PIECE] and
      [p.site for p in cb.PIECES if p.name == 'sound'] ==
      [int(re.search(r'(?m)^SND_PIECE = (0x[0-9A-Fa-f]+)', open(os.path.join(HERE, 'coop_guest.py'), encoding='utf-8').read()).group(1), 16)] and
      cb.PACE_SIG == __import__('coop_run').SIG and (cb.CAVE, cb.CAVE_END) == (__import__('coop_run').CAVE, __import__('coop_run').CAVE_END))
check('the calls into the cave as TN+ coop writes them', call(0x29055D, 0x46B279) == SOUND[1][:5] and call(0x28F7CA, 0x46B291) == VOICE[1])

for name, mem in BUILDS.items():
    b, said, sent, first = judge(mem)
    j = json.loads(sent[-1][3:].decode('utf-8')) if sent and sent[-1][:3] == b'TNB' else {}
    want_ok = name == 'coop7'
    check('%s: not judged before the cave has been in place %.0f s' % (name, cb.SETTLE), first == (None, 0), first)
    check('%s: %s' % (name, 'as expected' if want_ok else 'older'), j.get('ok') == want_ok and (b.has('pace') is True) == want_ok
          and j.get('want') == cb.WANT and j.get('v') == 1, j)
    if want_ok:
        check('%s: no text, a log line that says so' % name, j.get('host') == '' and j.get('guest') == '' and
              len(said) == 1 and 'as this Uplink expects' in said[0], said)
    else:
        check('%s: the host\'s line and the guest\'s notice name the newest missing piece' % name,
              'nobody can run' in j.get('host', '') and 'components\\tnplus_coop' in j.get('host', '') and
              'Shift cannot run' in j.get('guest', '') and 'Ask him to update it' in j.get('guest', ''), j)
        check('%s: the log line names what is missing' % name, len(said) == 1 and 'OLDER' in said[0] and 'pace (coop7)' in said[0]
              and (('target (coop6)' in said[0]) == (name in ('coop5', 'coop3'))) and (('sound (coop4)' in said[0]) == (name == 'coop3'))
              and j.get('missing') == {'coop6': ['pace'], 'coop5': ['target', 'pace'], 'coop3': ['sound', 'target', 'pace']}[name], said)
    n = len(sent)
    b.tick(102.0)
    b.tick(101.2 + cb.SEND_EVERY + 0.01)
    check('%s: again every %.0f s, the log line once' % (name, cb.SEND_EVERY), len(sent) == n + 1 and len(said) == 1, (len(sent) - n, said))

said, sent = [], []
b = cb.Build(Mem(cave=False), sent.append, lambda *a, **k: said.append(a))
for t in (100.0, 101.0, 102.0, 110.0):
    b.tick(t)
check('no co-op code in the game: nothing said, nothing sent', not said and not sent and b.has('target') is None)
mem = Mem(cave=False)
b = cb.Build(mem, sent.append, lambda *a, **k: said.append(a))
b.tick(100.0)
mem.put(cb.CAVE, b'\x01\x02\x03\x04')                         # (TN+ writes the cave, then its calls a moment later)
b.tick(100.5)
mem.put(SOUND[0], SOUND[1]); mem.put(VOICE[0], VOICE[1]); mem.put(cb.CAVE + 0xB4, cb.PACE_SIG)
b.tick(101.0)
b.tick(101.6)
check('the calls written just after the cave: judged as they are once settled', b.has('target') is True and b.has('pace') is True and len(said) == 1
      and 'as this Uplink expects' in str(said[0]), said)

# the launcher's reading of this file (TerraNovaUplink.cs TnpCoopWant): the same regular expressions
src = open(os.path.join(HERE, 'coop_build.py'), encoding='utf-8').read()
w = re.search(r'(?m)^WANT\s*=\s*(\d+)', src)
c = re.search(r'(?m)^CAVE\s*=\s*0x([0-9A-Fa-f]+)', src)
rows = re.findall(r'Piece\(\s*(\d+)\s*,\s*\'(\w+)\'\s*,\s*0x([0-9A-Fa-f]+)\s*,\s*"([^"]*)"', src)
check('the launcher reads WANT, CAVE and every Piece line', w and int(w.group(1)) == cb.WANT and c and int(c.group(1), 16) == cb.CAVE and
      [(int(r[0]), r[1], int(r[2], 16), r[3]) for r in rows] == [(p.level, p.name, p.site, p.host) for p in cb.PIECES], rows)
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

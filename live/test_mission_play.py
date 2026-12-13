# Test of mission_play.py's save without the game: made-up saves in a temporary TNOVA folder.
#   python live/test_mission_play.py
import hashlib
import os
import struct
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('mission_play')
import lgres
import mission_play as MP
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = 0


def check(ok, what):
    global fails
    fails += 0 if ok else 1
    print(('ok   ' if ok else 'FAIL ') + what)


def save(tnova, slot, name, mission, position):
    head = struct.pack('<6i', MP.MAGIC, mission, position, 8275, 37, 135)
    MP._raw_write(os.path.join(tnova, 'SAVE%02d.RES' % slot), [
        [1775, 0, 0, len(name) + 1, name.encode() + b'\0'],
        [1776, 0, 0, len(head), head],
        [1777, 1, 0, 384, bytes(range(112))],            # a packed resource: kept as stored, with its unpacked size
        [1778, 2, 0, 6, b'\0\0\x06\0\0\0']])


def md5s(tnova):
    return {f: hashlib.md5(open(os.path.join(tnova, f), 'rb').read()).hexdigest() for f in sorted(os.listdir(tnova)) if f.startswith('SAVE')}


with tempfile.TemporaryDirectory() as tmp:
    tnova = os.path.join(tmp, 'TNOVA')
    data = os.path.join(tnova, 'DATA')
    os.makedirs(data)
    for n in (37, 1, 30):
        open(os.path.join(data, 'MISS%d.RES' % n), 'wb').write(b'x')
    try:
        MP.make_save(tnova, 1)
        check(False, 'no save of the player: refused')
    except MP.PlayError as e:
        check('at least one save' in str(e), 'no save of the player: refused (%s)' % e)
    save(tnova, 1, 'Early', 37, 3)
    save(tnova, 2, 'Late', 30, 38)
    save(tnova, 4, 'COOP Mission 05', 3, 7)
    before = md5s(tnova)
    label, path = MP.make_save(tnova, 1)
    check(label == 'UPLINK Mission 03' and os.path.basename(path) == 'SAVE03.RES', 'a campaign mission: %s in %s' % (label, os.path.basename(path)))
    r = lgres.load(path)
    h = struct.unpack('<6i', r[1776][2])
    check(h[1] == 1 and h[2] == MP.CAMPAIGN.index(1) + 3 and h[0] == MP.MAGIC and h[3:] == (8275, 37, 135), 'its header is on mission 1: %s' % (h,))
    raw = {e[0]: e for e in MP._raw(path)}
    check(raw[1777][1] == 1 and raw[1777][3] == 384 and raw[1777][4] == bytes(range(112)), 'the packed resource is the most advanced save\'s, as stored')
    check({k: v for k, v in md5s(tnova).items() if k != 'SAVE03.RES'} == before, 'no other save changed')
    label2, path2 = MP.make_save(tnova, 30)
    check(path2 == path and label2 == 'UPLINK Mission %02d' % (MP.CAMPAIGN.index(30) + 1), 'the next one takes our own slot again')
    try:
        MP.make_save(tnova, 18)
        check(False, 'a new mission that is not installed: refused')
    except MP.PlayError as e:
        check('install the new mission first' in str(e), 'a new mission that is not installed: refused (%s)' % e)
    open(os.path.join(data, 'MISS18.RES'), 'wb').write(b'x')
    label3, path3 = MP.make_save(tnova, 18)
    h = struct.unpack('<6i', lgres.load(path3)[1776][2])
    check(label3 == 'UPLINK Mission new 18' and h[1] == 18 and h[2] == 38, 'a new mission keeps the save\'s campaign position: %s %s' % (label3, h[:3]))
    try:
        MP.make_save(tnova, 99)
        check(False, 'mission 99: refused')
    except MP.PlayError:
        check(True, 'mission 99: refused')
    os.remove(path3)
    for slot in (3, 5, 6, 7, 8, 9):
        save(tnova, slot, 'Mine %d' % slot, 37, 3)
    before = md5s(tnova)
    try:
        MP.make_save(tnova, 1)
        check(False, 'nine slots used: refused')
    except MP.PlayError as e:
        check('9 save slots' in str(e) and md5s(tnova) == before, 'nine slots used: refused, nothing written')
    lst = MP.saves(tnova)
    check(len(lst) == 9 and [s['ours'] for s in lst].count(True) == 1 and MP.ROW_Y(5) == 232 and MP.ROW_Y(9) == 393, 'the list of saves, and their rows')


def all_md5(top):
    return {os.path.relpath(os.path.join(d, f), top): hashlib.md5(open(os.path.join(d, f), 'rb').read()).hexdigest()
            for d, _, fs in os.walk(top) for f in fs}


# --overlay: the save goes into a folder laid over the game (the launcher's sandbox play); the game is never written
with tempfile.TemporaryDirectory() as tmp:
    tnova = os.path.join(tmp, 'game', 'TNOVA')
    os.makedirs(os.path.join(tnova, 'DATA'))
    open(os.path.join(tnova, 'DATA', 'MISS37.RES'), 'wb').write(b'x')
    sand = os.path.join(tmp, 'sandbox', 'TNOVA', 'DATA')       # the editor's copy: it has the new mission 18
    os.makedirs(sand)
    for n in (37, 18):
        open(os.path.join(sand, 'MISS%d.RES' % n), 'wb').write(b'y')
    over = os.path.join(tmp, 'editor_play', 'TNOVA')
    os.makedirs(over)
    for slot in (1, 2, 3, 5):
        save(tnova, slot, 'Mine %d' % slot, 37, slot)
    real = all_md5(os.path.join(tmp, 'game'))
    try:
        MP.make_save(tnova, 18, overlay=True, data_dir=sand)
        check(False, 'overlay with no folder: refused')
    except MP.PlayError as e:
        check('No overlay folder' in str(e), 'overlay with no folder: refused (%s)' % e)
    try:
        MP.make_save(tnova, 18, out_dir=tnova, overlay=True, data_dir=sand)
        check(False, 'overlay on the game\'s own folder: refused')
    except MP.PlayError as e:
        check('No overlay folder' in str(e), 'overlay on the game\'s own folder: refused')
    label, path = MP.make_save(tnova, 18, out_dir=over, data_dir=sand, overlay=True)
    check(path == os.path.join(over, 'SAVE04.RES') and label == 'UPLINK Mission new 18', 'overlay: the first free slot of the game (%s, %s)' % (label, os.path.basename(path)))
    h = struct.unpack('<6i', lgres.load(path)[1776][2])
    check(h[1] == 18 and h[2] == 5, 'overlay: its header is on mission 18, from the most advanced save: %s' % (h[:3],))
    label2, path2 = MP.make_save(tnova, 18, out_dir=over, data_dir=sand, overlay=True)
    check(path2 == path, 'overlay: the second run (--start) takes the same slot')
    check(all_md5(os.path.join(tmp, 'game')) == real, 'overlay: the game\'s files are untouched, byte for byte')
    os.remove(path)
    for slot in (4, 7, 8, 9):
        save(tnova, slot, 'Mine %d' % slot, 37, 3)
    save(tnova, 6, 'COOP Mission 05', 3, 7)
    real = all_md5(os.path.join(tmp, 'game'))
    label, path = MP.make_save(tnova, 37, out_dir=over, data_dir=sand, overlay=True)
    check(os.path.basename(path) == 'SAVE06.RES' and os.path.dirname(path) == over, 'overlay, nine slots used, one of ours: our slot (%s)' % os.path.basename(path))
    check(all_md5(os.path.join(tmp, 'game')) == real, 'overlay: the game\'s save in that slot is untouched')
    os.remove(path)
    save(tnova, 6, 'Mine 6', 37, 3)
    real = all_md5(os.path.join(tmp, 'game'))
    label, path = MP.make_save(tnova, 37, out_dir=over, data_dir=sand, overlay=True)
    check(os.path.basename(path) == 'SAVE09.RES', 'overlay, nine slots of the player: slot 9 (%s)' % os.path.basename(path))
    save(over, 9, 'COOP Mission 02', 1, 3)
    label, path = MP.make_save(tnova, 37, out_dir=over, data_dir=sand, overlay=True)
    check(lgres.load(path)[1775][2].startswith(b'UPLINK Mission 01'), 'overlay: a save of ours in the folder is replaced')
    rc = MP.main(['--game', os.path.join(tmp, 'game'), '--mission', '18', '--out', over, '--data', sand, '--overlay'])
    check(rc == 0 and lgres.load(path)[1775][2].startswith(b'UPLINK Mission new 18') and all_md5(os.path.join(tmp, 'game')) == real,
          'overlay: the command line the launcher runs (--out --data --overlay)')
    save(over, 9, 'Saved while testing', 37, 3)
    before = all_md5(tmp)
    try:
        MP.make_save(tnova, 37, out_dir=over, data_dir=sand, overlay=True)
        check(False, 'overlay: the folder\'s save that is not ours: refused')
    except MP.PlayError as e:
        check('not ours' in str(e) and all_md5(tmp) == before, 'overlay: the folder\'s save that is not ours: refused, nothing written')
    check(all_md5(os.path.join(tmp, 'game')) == real, 'overlay: the game\'s files are untouched at the end, byte for byte')
    try:
        MP.make_save(tnova, 18, out_dir=over, overlay=True)
        check(False, 'overlay: mission 18 looked for in the game when no --data: refused')
    except MP.PlayError as e:
        check('install the new mission first' in str(e), 'overlay: mission 18 looked for in the game when no --data: refused')

# ---------------------------------------------------------------- the running game's addresses, English and French exe
# (no game: a made-up memory holding the camera routine with each exe's operands, as read in both on 12/12/2026)
import ast
import game_addr

PIECES = ['8b15', 'c1fa108d04d50000000001d0c1e00201d005', '668b15', '668b401b01d066a3', '66a1', '66a3']
EN_OPS = (0x44134E, 0x3C3240, 0x441355, 0x38FAC4, 0x441357, 0x38FACE)
FR_OPS = (0x4413FE, 0x3C32F0, 0x441405, 0x38FB74, 0x441407, 0x38FB7E)
BASE, SIZE = 0x200000, 0x300000


def routine(ops):
    return b''.join(bytes.fromhex(h) + struct.pack('<I', v) for h, v in zip(PIECES, ops))


class Memory:
    """the game's memory 0x200000 - 0x500000, every write noted"""

    def __init__(self, ops=None, at=0x2A1000):
        self.m = bytearray(SIZE)
        self.writes = []
        if ops:
            self.m[at - BASE:at - BASE + len(routine(ops))] = routine(ops)

    def read(self, a, n):
        return bytes(self.m[a - BASE:a - BASE + n])

    def write(self, a, data):
        self.writes.append((a, bytes(data)))
        self.m[a - BASE:a - BASE + len(data)] = data


F = game_addr.FRENCH
check(MP.game_addresses(routine(EN_OPS)) == (0x359708, 0x3C3240, False), 'English exe: mission 0x359708, entities 0x3C3240, as before')
check(MP.game_addresses(routine(FR_OPS)) == (0x359724, 0x3C32F0, True), 'French exe: mission 0x359724, entities 0x3C32F0')
check(MP.game_addresses(routine(FR_OPS))[:2] == (F[0x359708], F[0x3C3240]), 'French exe: the addresses of game_addr.py\'s table')
check(MP.game_addresses(b'\0' * 64 + routine(EN_OPS) + b'\x90' * 9)[:2] == (MP.EN_MISSION, MP.EN_ENTITIES), 'the routine found inside other code')
check(MP.game_addresses(b'\x90' * 4096) is None, 'no camera routine: the code is not loaded (None)')
check(MP.game_addresses(routine((0x24134E, 0xC3240, 0x241355, 0x8FAC4, 0x241357, 0x8FACE))) is None, 'operands not relocated (a raw copy of the file): None')
check(MP.game_addresses(routine((0x24134E, 0xC3240, 0x241355, 0x8FAC4, 0x241357, 0x8FACE)) + routine(FR_OPS)) == (0x359724, 0x3C32F0, True),
      'a raw copy first, then the loaded code: the loaded code decides')
try:
    MP.game_addresses(routine((0x44134E, 0x3C3300, 0x441355, 0x38FAC4, 0x441357, 0x38FACE)))
    check(False, 'an exe that is neither: refused')
except MP.PlayError as e:
    check('Unknown game executable' in str(e), 'an exe that is neither: refused (%s)' % e)
check(MP.CODE[0] <= 0x2A1000 and MP.CODE[0] + MP.CODE[1] <= BASE + SIZE and MP.A_FRAMES == 0x466124
      and game_addr.ZONE[0] <= MP.A_FRAMES < game_addr.ZONE[1], 'the frame counter is in TN+\'s own zone (the same in both exes)')

for name, ops, a_mis, a_ent, other_mis, other_ent in (('English', EN_OPS, 0x359708, 0x3C3240, 0x359724, 0x3C32F0),
                                                      ('French', FR_OPS, 0x359724, 0x3C32F0, 0x359708, 0x3C3240)):
    mem = Memory(ops)
    gm = MP.Game(guest=mem)
    check(gm.code_loaded() and gm.french() == (name == 'French'), '%s exe: recognised by Game' % name)
    struct.pack_into('<I', mem.m, a_mis - BASE, 46)
    struct.pack_into('<I', mem.m, other_mis - BASE, 7)
    check(gm.mission() == 46, '%s exe: mission() reads %#x' % (name, a_mis))
    before = bytes(mem.m)
    gm.set_mission(18)
    want = bytearray(before)
    struct.pack_into('<I', want, a_mis - BASE, 18)
    check(mem.writes == [(a_mis, struct.pack('<I', 18))] and bytes(mem.m) == bytes(want),
          '%s exe: set_mission() writes 4 bytes at %#x and nothing else (%#x untouched)' % (name, a_mis, other_mis))
    check(gm.mission() == 18 and struct.unpack_from('<I', mem.m, other_mis - BASE)[0] == 7, '%s exe: read back at the same place' % name)
    mem.m[other_ent + 0x25 - BASE] = 1
    check(not gm.loaded(), '%s exe: loaded() is not fooled by a byte at %#x' % (name, other_ent + 0x25))
    mem.m[a_ent + 0x25 - BASE] = 1
    check(gm.loaded(), '%s exe: loaded() follows the byte at %#x' % (name, a_ent + 0x25))
    check(len(mem.writes) == 1, '%s exe: reading writes nothing' % name)

mem = Memory()                                   # the game's code not loaded yet
gm = MP.Game(guest=mem)
before = bytes(mem.m)
check(not gm.code_loaded(), 'code not loaded: code_loaded() is false')
for what, call in (('set_mission()', lambda: gm.set_mission(18)), ('mission()', gm.mission), ('loaded()', gm.loaded)):
    try:
        call()
        check(False, 'code not loaded: %s refused' % what)
    except MP.PlayError:
        check(True, 'code not loaded: %s refused' % what)
check(not mem.writes and bytes(mem.m) == before, 'code not loaded: nothing written')
r = routine(FR_OPS)
mem.m[0x2A1000 - BASE:0x2A1000 - BASE + len(r)] = r
check(gm.code_loaded() and gm.addresses() == (0x359724, 0x3C32F0, True), 'the code comes in afterwards: the French addresses')

mem = Memory((0x44134E, 0x3C3300, 0x441355, 0x38FAC4, 0x441357, 0x38FACE))
gm = MP.Game(guest=mem)
try:
    gm.set_mission(18)
    check(False, 'unknown exe: set_mission() refused')
except MP.PlayError:
    check(not mem.writes, 'unknown exe: set_mission() refused, nothing written')


class Never(MP.Game):                            # start() on a game whose code never comes: no key, no click, no write
    def keys(self, seq):
        raise AssertionError('a key was sent')

    def click(self, x, y, after=1.0):
        raise AssertionError('a click was sent')


mem = Memory()
_sleep = MP.time.sleep
MP.time.sleep = lambda s: None
try:
    MP.start(18, 9, Never(guest=mem))
    check(False, 'start() on a game that never loads: refused')
except MP.PlayError as e:
    check('did not finish loading' in str(e) and not mem.writes, 'start() on a game that never loads: refused, nothing written or clicked')
finally:
    MP.time.sleep = _sleep

# the code holds no game address of its own besides the two English ones, which only game_addresses() uses
src = open(MP.__file__, encoding='utf-8').read()
tree = ast.parse(src)
lits = [(n.value, n.lineno) for n in ast.walk(tree) if isinstance(n, ast.Constant) and type(n.value) is int
        and 0x200000 <= n.value < game_addr.ZONE[0]]
allowed = {0x244000: 'the code read\'s start', 0x300000: 'the relocated range', 0x359708: 'EN_MISSION', 0x3C3240: 'EN_ENTITIES'}
check(sorted(v for v, _ in lits) == sorted(allowed), 'mission_play.py: no other game address written in the code (%s)'
      % ', '.join('%#x line %d' % l for l in lits if l[0] not in allowed))
users = {}
for fn in ast.walk(tree):
    if isinstance(fn, (ast.FunctionDef, ast.Lambda)):
        for n in ast.walk(fn):
            if isinstance(n, ast.Name) and n.id in ('EN_MISSION', 'EN_ENTITIES'):
                users.setdefault(getattr(fn, 'name', 'lambda'), set()).add(n.id)
check(set(users) == {'game_addresses'}, 'the English addresses are used by game_addresses() only (%s)' % sorted(users))
check(all(F.get(v) is not None for v in (MP.EN_MISSION, MP.EN_ENTITIES)), 'both have their French entry in game_addr.py')
check('import live_bridge' not in src and 'import coop_' not in src, 'mission_play.py imports neither the bridge nor a co-op module')
print('%d failed' % fails)
sys.exit(1 if fails else 0)

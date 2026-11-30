# Test of mission_play.py's save without the game: made-up saves in a temporary TNOVA folder.
#   python live/test_mission_play.py
import hashlib
import os
import struct
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lgres
import mission_play as MP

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
print('%d failed' % fails)
sys.exit(1 if fails else 0)

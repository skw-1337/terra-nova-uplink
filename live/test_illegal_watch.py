# Test of illegal_watch.py (the game's illegal memory accesses, read from DOSBox's stderr.txt), with no game: a fake
# game folder, a clock of the test's, a fake memory reader and a fake free-space answer. No file; a file with no
# fault; a burst added in pieces (a line not finished, ANSI colours); the first line and its context; the summaries
# and their pace; the file written anew; DOSBox's limit of 1000; the memory file written once, not with the switch
# off, a full disk or a second burst; the old files removed; the switches; the scan of a whole file; a slice of the
# real log of 14/12/2026; the known end-of-mission reads of the click zones (the three real bursts of 14/12 and
# 17/12/2026, live/testdata/illegal_end_of_mission.txt): one line, no file, not a fault, and a fault again in the
# middle of a mission, with a write or other code in it, on the other exe, with no end_of_mission, or once the
# file's reads reach DOSBox's limit of 1000 (the end-of-mission freeze's signature: a fault, with its memory file).
#   python live/test_illegal_watch.py
import contextlib, io, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('illegal_watch')
os.environ.pop('TN_LOG_DIR', None); os.environ.pop('TN_GAME_DIR', None)
os.environ.pop('TN_ILLEGAL_WATCH', None); os.environ.pop('TN_ILLEGAL_DUMP', None)
import illegal_watch as iw
BOX = test_guard.seal()              # (illegal_watch.LOGS in that folder, else REFUSED)

ok_all = True


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


E = '\x1b[1;0m'
# a slice of the real log (C:\...\_DOSBOX\stderr.txt of 14/12/2026), its colours and line ends as DOSBox wrote them
REAL = (
    E + '\x1b[1;2m2026-12-14 14:18:41.838 | ' + E + 'DISPLAY: VESA 848x480 256-colour graphics mode 222h at 69.944 Hz VFR, scaled to 1696x960 pixels with 1:1 (1:1) pixel aspect ratio' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:20:59.424 | ' + E + 'Illegal read from 53525252, CS:IP      180:  2f24c6' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:20:59.424 | ' + E + 'Illegal read from 53525253, CS:IP      180:  2f24c6' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:20:59.424 | ' + E + 'Illegal read from 53525254, CS:IP      180:  2f24cb' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:20:59.562 | ' + E + 'Illegal read from 7000f4f7, CS:IP      180:  2f24d5' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:21:00.347 | ' + E + 'DISPLAY: VGA 320x200 256-colour graphics mode 13h at 70.086 Hz VFR, scaled to 1696x960 pixels with 1:0.90566 (53:48) pixel aspect ratio' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:21:12.317 | ' + E + 'Illegal write to 1e00255, CS:IP      180:  aa56db' + E + '\r\n' +
    E + '\x1b[1;2m2026-12-14 14:21:12.317 | ' + E + 'Illegal write to 1e00256, CS:IP      180:  aa56db' + E + '\r\n').encode()

game = test_guard.fake_game()
os.makedirs(os.path.join(game, '_DOSBOX'))
ERR = os.path.join(game, '_DOSBOX', 'stderr.txt')
LOGS = test_guard.path('logs')
T0 = 1797256859.0                    # (the test's clock; never the PC's)


def put(data, mode='ab'):
    with open(ERR, mode) as fh:
        fh.write(data)


def line(kind, adr, ip, t='2026-12-14 14:20:59.424', colour=True):
    s = '%s | %sIllegal %s %x, CS:IP      180:  %x' % (t, E if colour else '', 'read from' if kind == 'r' else 'write to', adr, ip)
    return ((E + '\x1b[1;2m' + s + E) if colour else s).encode() + b'\r\n'


class Rig:
    """a watch with the test's clock, memory, free space and log"""

    def __init__(self, free=10 << 30, **kw):
        self.said, self.now, self.ram_asked, self.ctx_asked, self.free = [], T0, 0, 0, free
        self.w = iw.IllegalWatch(path=kw.pop('path', ERR), log=lambda t: self.said.append(t), context=self.ctx, read=self.ram,
                                 logs=LOGS, clock=lambda: self.now, free=lambda d: self.free, **kw)

    def ctx(self):
        self.ctx_asked += 1
        return ['in a mission, mission file MISS12.RES', 'the bridge\'s last write to the game: 0x389bc0 (4 bytes), 0.210 s before']

    def ram(self):
        self.ram_asked += 1
        return b'TN' * 4096

    def step(self, dt=0.5):
        self.now += dt
        self.w.step()
        got, self.said = self.said, []
        return got


def files(name, ext=''):
    return sorted(f for f in (os.listdir(LOGS) if os.path.isdir(LOGS) else []) if f.startswith(name) and f.endswith(ext))


def wipe():
    for f in files(''):
        os.remove(os.path.join(LOGS, f))


try:
    # ---- parsing
    check('a line of the real log: time, kind, address, code', iw.parse(REAL.split(b'\n')[1]) ==
          ('2026-12-14 14:20:59.424', 'read', 0x53525252, '180:2f24c6'), iw.parse(REAL.split(b'\n')[1]))
    check('a write, and a line with no colours and no time', iw.parse(REAL.split(b'\n')[6])[1:] == ('write', 0x1e00255, '180:aa56db')
          and iw.parse(b'Illegal read from 95b0617, CS:IP      180:      11') == ('', 'read', 0x95b0617, '180:11'))
    check('another line of DOSBox: None', iw.parse(REAL.split(b'\n')[0]) is None and iw.parse(b'Illegal instruction') is None)

    # ---- no file, then a file with no fault
    r = Rig()
    check('no file: nothing said, nothing read', r.step() == [] and r.step() == [] and r.w.reads == 0)
    put(REAL.split(b'\n')[0] + b'\n', 'wb')
    check('a file with no fault: read once, nothing said', r.step() == [] and r.w.reads == 1 and r.step() == [] and r.w.reads == 1)
    check('nothing new: the file is not read again', r.step(5) == [] and r.w.reads == 1)

    # ---- a burst in pieces
    piece = line('r', 0x53525252, 0x2f24c6) + line('r', 0x53525253, 0x2f24c6) + line('r', 0x53525254, 0x2f24cb)
    put(piece[:40])                                              # (a line not finished)
    check('a line not finished: nothing yet', r.step() == [] and r.w.burst is None)
    put(piece[40:-9])                                            # (the first two lines whole, the third cut)
    said = r.step()
    check('the first access said at once, with DOSBox\'s time and ours', len(said) >= 1 and said[0].startswith(
        'game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-14 14:20:59.424, seen ') and
        said[0].endswith(')'), said[:1])
    check('... then the context, each line with the prefix', said[1:3] == [
        'game memory fault: at that moment: in a mission, mission file MISS12.RES',
        'game memory fault: at that moment: the bridge\'s last write to the game: 0x389bc0 (4 bytes), 0.210 s before'] and r.ctx_asked == 1, said[1:3])
    check('... and DOSBox\'s last line before it, colours out', said[3].startswith(
        'game memory fault: DOSBox said before: 2026-12-14 14:18:41.838 | DISPLAY: VESA 848x480') and '\x1b' not in ''.join(said), said[3:4])
    check('the copy of DOSBox\'s lines and the memory file are said', any('copied to dosbox_fault_' in l for l in said) and
          any('the game\'s memory saved to game_fault_' in l for l in said) and len(said) == 6, said[4:])
    check('every line starts with the prefix', all(l.startswith(iw.PREFIX) for l in said))
    check('the memory read once, the files written', r.ram_asked == 1 and len(files(iw.RAM_NAME, '.ram')) == 1 and
          len(files(iw.RAM_NAME, '.txt')) == 1 and len(files(iw.COPY_NAME, '.txt')) == 1, files(''))
    with open(os.path.join(LOGS, files(iw.RAM_NAME, '.ram')[0]), 'rb') as fh:
        check('the memory file: the bytes read', fh.read() == b'TN' * 4096)
    with open(os.path.join(LOGS, files(iw.RAM_NAME, '.txt')[0]), encoding='utf-8') as fh:
        t = fh.read()
    check('its .txt: the same lines', 'illegal read from 0x53525252' in t and 'mission file MISS12.RES' in t and '8192 bytes' in t)
    check('the burst so far: 2 accesses (the cut line waits)', r.w.burst.total == 2)

    # ---- the summaries' pace
    put(piece[-9:])
    check('0.5 s later, a third access: no summary yet (one every 2 s)', r.step() == [] and r.w.burst.total == 3)
    put(line('w', 0x1e00255, 0xaa56db)); r.step(); put(line('w', 0x1e00256, 0xaa56db)); r.step()
    put(line('w', 0x1e00257, 0xaa56db))
    said = r.step()
    check('2 s after the first line, still going: one summary', said == [
        'game memory fault: so far, 2.0 s: 6 illegal accesses (3 reads, 3 writes), code at 180:aa56db x3, 180:2f24c6 x2, '
        '180:2f24cb x1, first address 0x53525252, last 0x1e00257, DOSBox 2026-12-14 14:20:59.424 to 14:20:59.424'], said)
    check('silence: nothing for 1.5 s', r.step() + r.step() + r.step() == [])
    said = r.step()
    check('2 s of silence: the last summary, the burst over', len(said) == 1 and said[0].startswith(
        'game memory fault: burst over, 2.0 s: 6 illegal accesses (3 reads, 3 writes)') and r.w.burst is None, said)
    with open(os.path.join(LOGS, files(iw.COPY_NAME)[0]), encoding='utf-8') as fh:
        t = fh.read()
    check('the copy of stderr.txt written again at the burst\'s end: all its lines, no colours',
          t.count('Illegal') == 6 and '\x1b' not in t and t.startswith('2026-12-14 14:18:41.838 | DISPLAY'), t[:80])
    check('then quiet: nothing more said, the file not read', r.step(30) == [] and r.step(30) == [])

    # ---- a second burst: its first line and its copy, no second memory file
    reads = r.w.reads
    put(line('w', 0x1e39e36, 0xaa56db, '2026-12-14 14:21:12.453'))
    said = r.step(1)
    check('a second burst: its first line (named the second), its context again', said[0].startswith(
        'game memory fault: illegal write to 0x1e39e36, code at 180:aa56db (DOSBox 2026-12-14 14:21:12.453, seen ') and
        'burst 2 of this session' in said[0] and r.ctx_asked == 2 and r.w.reads == reads + 1, said)
    check('... no second memory file, a second copy of DOSBox\'s lines', r.ram_asked == 1 and len(files(iw.RAM_NAME, '.ram')) == 1
          and len(files(iw.COPY_NAME)) == 2 and not any('memory saved' in l or 'memory not' in l for l in said), (files(''), said))
    said = r.step(1) + r.step(1) + r.step(1)
    check('its end: one access', len(said) == 1 and 'burst over, 0.0 s: 1 illegal access (0 reads, 1 write)' in said[0], said)

    # ---- the file written anew (DOSBox started again)
    put(REAL.split(b'\n')[0] + b'\n', 'wb')
    check('the file written anew, shorter: read from its start, nothing said', r.step() == [] and r.w.off == len(REAL.split(b'\n')[0]) + 1)
    put(line('r', 0xffffffff, 0x2f24c6, '2026-12-14 15:00:00.001'))
    said = r.step()
    check('a fault in the new file: said (burst 3)', said and 'illegal read from 0xffffffff' in said[0] and 'burst 3' in said[0], said)
    r.step(3)

    # ---- the real slice, whole, in a file already there when the bridge starts; then live
    wipe()
    put(REAL, 'wb')
    r = Rig()
    said = r.step()
    check('accesses already in the file when the bridge starts: one line, no burst, no file', said == [
        'game memory fault: DOSBox\'s log already held 6 illegal accesses (4 reads, 2 writes), code at 180:2f24c6 x2, '
        '180:aa56db x2, 180:2f24cb x1, 180:2f24d5 x1, first address 0x53525252, last 0x1e00256, DOSBox 2026-12-14 14:20:59.424 '
        'to 14:21:12.317 when the bridge started'] and r.ram_asked == 0 and files('') == [], (said, files('')))
    put(b'', 'wb')
    r = Rig()
    r.step()
    put(REAL)
    said = r.step()
    check('the real slice as it comes: the first read said, DOSBox\'s line before it', said[0].startswith(
        'game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-14 14:20:59.424') and
        any('DOSBox said before: 2026-12-14 14:18:41.838 | DISPLAY: VESA 848x480' in l for l in said), said)
    said = r.step(2)
    check('... and its summary', said == [
        'game memory fault: burst over, 0.0 s: 6 illegal accesses (4 reads, 2 writes), code at 180:2f24c6 x2, 180:aa56db x2, '
        '180:2f24cb x1, 180:2f24d5 x1, first address 0x53525252, last 0x1e00256, DOSBox 2026-12-14 14:20:59.424 to 14:21:12.317'], said)

    # ---- DOSBox's limit of 1000
    wipe()
    put(b'', 'wb')
    r = Rig()
    r.step()
    put(b''.join(line('r', 0x53525252 + k, 0x2f24c6 + k % 7) for k in range(999)))
    r.step()
    said = r.step(2)
    check('999 reads: the limit not reached', len(said) == 1 and '999 illegal accesses' in said[0] and 'probably more' not in said[0]
          and 'and 3 more places' in said[0], said)
    put(line('r', 1, 0x2f24c6) + b''.join(line('w', 0x1e00255 + k, 0xaa56db) for k in range(40)))
    r.step()
    said = r.step(2)
    check('the 1000th read: the limit said for reads only', len(said) == 1 and said[0].endswith(
        '; DOSBox stops writing after 1000 reads: there were probably more') and '41 illegal accesses (1 read, 40 writes)' in said[0], said)

    # ---- the copy of a long file: its first 400 and last 200 lines
    with open(os.path.join(LOGS, files(iw.COPY_NAME)[-1]), encoding='utf-8') as fh:
        t = fh.read().splitlines()
    check('the copy of a long stderr.txt: 400 lines, a note, 200 lines', len(t) == 601 and t[400] == '... (440 lines left out) ...'
          and t[0].endswith('53525252, CS:IP      180:  2f24c6') and t[-1].endswith('1e0027c, CS:IP      180:  aa56db'), (len(t), t[400:401]))

    # ---- the memory file: not with a full disk, not with the switch off, not without a reader
    wipe()
    put(b'', 'wb')
    r = Rig(free=499 << 20)
    r.step(); put(line('r', 2, 3)); said = r.step()
    check('less than 500 MB free: no memory file, said, the memory not read', r.ram_asked == 0 and files(iw.RAM_NAME) == [] and
          'game memory fault: memory not saved: 499 MB free on the disk (less than 500)' in said, said)
    r.step(3); r.free = 10 << 30; put(line('r', 2, 3)); r.step()
    check('... and not at a later burst either (asked once a session)', r.ram_asked == 0 and files(iw.RAM_NAME) == [])
    put(b'', 'wb')
    r = Rig(env={'TN_ILLEGAL_DUMP': '0'})
    r.step(); put(line('r', 2, 3)); said = r.step()
    check('TN_ILLEGAL_DUMP=0: the lines, no memory file', r.ram_asked == 0 and files(iw.RAM_NAME) == [] and
          said[0].startswith('game memory fault: illegal read from 0x2, code at 180:3') and not any('memory' in l.split(': ', 1)[1] for l in said), said)
    put(b'', 'wb')
    r = Rig(env={'TN_ILLEGAL_WATCH': '0'})
    r.step(); put(line('r', 2, 3))
    check('TN_ILLEGAL_WATCH=0: silent, the file never looked at, nothing asked', r.step() == [] and r.step(5) == [] and
          r.w.reads == 0 and r.w.off == 0 and r.ctx_asked == 0 and r.ram_asked == 0 and r.w.path is None)
    r = Rig(path=None, env={})
    check('no game folder known (no TN_GAME_DIR): off, silent', r.w.on is False and r.step() == [])
    os.environ['TN_GAME_DIR'] = game
    check('TN_GAME_DIR: its _DOSBOX\\stderr.txt', iw.IllegalWatch(env={}).path == ERR)
    os.environ.pop('TN_GAME_DIR')

    # ---- a context or a memory read that fails: said, the watch goes on
    put(b'', 'wb')
    r = Rig()
    r.w.context = lambda: 1 / 0
    r.w.read = lambda: [][1]
    r.step(); put(line('w', 5, 6)); said = r.step()
    check('a context that fails and a memory not read: said, the first line still there', said[0].startswith(
        'game memory fault: illegal write to 0x5') and any('at that moment: not known (ZeroDivisionError' in l for l in said) and
        any('memory not saved (IndexError' in l for l in said), said)
    r.w.close()
    check('the bridge ending in a burst: it is summed up, once', len(r.said) == 1 and 'burst cut short' in r.said[0] and
          (r.w.close(), len(r.said))[1] == 1, r.said)

    # ---- the old files removed: the 3 newest memory files, the 5 newest copies, nothing else
    wipe()
    os.makedirs(LOGS, exist_ok=True)
    for k in range(5):
        for ext in ('.ram', '.txt'):
            open(os.path.join(LOGS, 'game_fault_2026-12-0%d_10-00-00%s' % (k + 1, ext)), 'w').close()
    for k in range(7):
        open(os.path.join(LOGS, 'dosbox_fault_2026-12-0%d_10-00-00.txt' % (k + 1)), 'w').close()
    for f in ('launcher.log', 'coop_host_2026-12-01_10-00-00.log', 'game_notes.ram', 'my_dosbox_fault_.txt'):
        open(os.path.join(LOGS, f), 'w').close()
    put(b'', 'wb')
    r = Rig()
    r.step(); put(line('r', 2, 3)); r.step()
    ram, cop = files(iw.RAM_NAME, '.ram'), files(iw.COPY_NAME)
    check('3 memory files kept, the newest (the new one and the two before)', len(ram) == 3 and ram[:2] == [
        'game_fault_2026-12-04_10-00-00.ram', 'game_fault_2026-12-05_10-00-00.ram'] and ram[2] > 'game_fault_2026-12-1', ram)
    check('... their .txt with them', [f[:-4] for f in files(iw.RAM_NAME, '.txt')] == [f[:-4] for f in ram], files(iw.RAM_NAME, '.txt'))
    check('5 copies kept', len(cop) == 5 and cop[0] == 'dosbox_fault_2026-12-04_10-00-00.txt', cop)
    check('no other file touched', all(os.path.isfile(os.path.join(LOGS, f)) for f in (
        'launcher.log', 'coop_host_2026-12-01_10-00-00.log', 'game_notes.ram', 'my_dosbox_fault_.txt')), files(''))

    # ---- its pace: the file looked at twice a second at most
    put(b'', 'wb')
    r = Rig()
    r.step()
    n = 0
    for k in range(480):                                         # (two seconds of bridge steps, a new line before each)
        put(line('r', k, 3)); r.now += 1 / 240.0; r.w.step(); n = r.w.reads
    check('480 steps in two seconds, a new line each time: the file read 4 times at most', 3 <= n <= 4, n)

    # ---- where the files go
    check('the folder of the files: sealed into the test\'s own', iw.LOGS.startswith(BOX) and LOGS.startswith(BOX), iw.LOGS)
    os.environ['TN_LOG_DIR'] = test_guard.path('elsewhere')
    check('TN_LOG_DIR first; else live\\logs out of the launcher', iw._logs_dir() == test_guard.path('elsewhere') and
          (os.environ.pop('TN_LOG_DIR'), iw._logs_dir())[1] == os.path.join(HERE, 'logs'), iw._logs_dir())

    # ---- the scan of a whole file (tools/illegal_scan.py)
    put(REAL, 'wb')
    n, text = iw.scan(ERR)
    check('the scan: how many, the two bursts', n == 6 and '6 illegal accesses (4 reads, 2 writes)' in text and
          text.endswith('2 bursts: 4 from 2026-12-14 14:20:59.424, 2 from 2026-12-14 14:21:12.317.'), text)
    tool = os.path.join(os.path.dirname(HERE), 'tools', 'illegal_scan.py')
    p = subprocess.run([sys.executable, tool, ERR], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('tools/illegal_scan.py: exit 1 and one paragraph', p.returncode == 1 and p.stdout.count('\n') == 1 and '6 illegal accesses' in p.stdout, (p.returncode, p.stdout, p.stderr))
    put(REAL.split(b'\n')[0] + b'\n', 'wb')
    p = subprocess.run([sys.executable, tool, ERR], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('... a clean file: exit 0', p.returncode == 0 and 'no illegal access' in p.stdout, (p.returncode, p.stdout, p.stderr))
    p = subprocess.run([sys.executable, tool, os.path.join(game, 'none.txt')], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('... no such file: exit 2', p.returncode == 2 and 'not read' in p.stdout, (p.returncode, p.stdout, p.stderr))

    # ---- the known end-of-mission reads of the freed click zones (the three real reports, as DOSBox wrote them)
    def reports():
        out, cur = {}, None
        with open(os.path.join(HERE, 'testdata', 'illegal_end_of_mission.txt'), encoding='utf-8') as fh:
            for l in fh.read().splitlines():
                if l.startswith('# report '):
                    cur = out.setdefault(l[9:28], [])
                elif cur is not None and l and not l.startswith('...'):
                    t, rest = l.split(' | ', 1)        # (coloured again as DOSBox writes them)
                    cur.append((E + '\x1b[1;2m' + t + ' | ' + E + rest + E + '\r\n').encode())
        return out

    REP = reports()
    check('the three real reports read: 542, 540 and 542 reads', sorted(REP) == [
        '2026-12-14_16-22-18', '2026-12-14_20-26-20', '2026-12-17_15-16-30'] and
        [sum(1 for l in REP[k] if b'Illegal read' in l) for k in sorted(REP)] == [542, 540, 542], {k: len(v) for k, v in REP.items()})
    KNOWN = 'game memory: known, harmless: the game reads freed click zones for a moment at the end of a mission ('
    state = {'end': True, 'asked': 0}

    def ending():
        state['asked'] += 1
        if state['end'] == 'fail':
            raise OSError('game gone')
        return state['end']

    def live(key, cut=300, **kw):
        """a watch already looking at an empty stderr.txt, then a real report's lines in two looks (as on 14/12)"""
        wipe()
        put(b'', 'wb')
        rig = Rig(**kw)
        rig.step()
        put(b''.join(REP[key][:cut]))
        said = rig.step()
        put(b''.join(REP[key][cut:]))
        return rig, said + rig.step() + rig.step(2) + rig.step(2)

    for key, n, c6, first, last in (('2026-12-14_16-22-18', 542, 182, '2026-12-14 16:22:18.969', '16:22:19.111'),
                                    ('2026-12-14_20-26-20', 540, 180, '2026-12-14 20:26:19.596', '20:26:19.735'),
                                    ('2026-12-17_15-16-30', 542, 182, '2026-12-17 15:16:30.415', '15:16:30.552')):
        state['end'], state['asked'] = True, 0
        r, said = live(key, end_of_mission=ending)
        check('report %s just after a mission: ONE line, at the burst\'s end' % key, said == [
            KNOWN + '%d reads, code at 180:2f24d5 x240, 180:2f24c6 x%d, 180:2f24cb x120, DOSBox %s to %s)' % (n, c6, first, last)], said)
        check('... no file, no memory read, no context asked, not counted as a fault or a burst, asked once if it ended',
              files('') == [] and r.ram_asked == 0 and r.ctx_asked == 0 and r.w.total == 0 and r.w.bursts == 0 and
              r.w.known_n == 1 and state['asked'] == 1, (files(''), r.ram_asked, r.ctx_asked, r.w.total, r.w.bursts, state))
    put(line('w', 0x1e00255, 0xaa56db, '2026-12-17 15:20:00.001'))
    said = r.step(1)
    check('a real fault after it: the session\'s first burst, its memory file (not used up by the known reads)',
          said and said[0].startswith('game memory fault: illegal write to 0x1e00255') and 'burst' not in said[0] and
          r.ram_asked == 1 and len(files(iw.RAM_NAME, '.ram')) == 1, (said, files('')))
    r.step(3)

    state['end'] = False
    r, said = live('2026-12-14_16-22-18', end_of_mission=ending)
    check('the same reads in the middle of a mission: a fault as before (first line, context, memory file, summary)',
          said[0].startswith('game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-14 16:22:18.969, seen ')
          and r.ctx_asked == 1 and r.ram_asked == 1 and len(files(iw.RAM_NAME, '.ram')) == 1 and r.w.total == 542 and
          not any(l.startswith('game memory: ') for l in said) and
          said[-1].startswith('game memory fault: burst over, ') and '542 illegal accesses (542 reads, 0 writes)' in said[-1], said)

    state['end'] = True
    r, said = live('2026-12-14_20-26-20', end_of_mission=lambda: None)
    check('end_of_mission says no (None): a fault', said[0].startswith('game memory fault: illegal read from 0x2b2a2b2a') and r.w.total == 540, said[:1])
    r, said = live('2026-12-14_20-26-20')
    check('no end_of_mission given: a fault, as before', said[0].startswith('game memory fault: illegal read from 0x2b2a2b2a') and
          r.ram_asked == 1 and r.w.known_n == 0, said[:1])
    state['end'] = 'fail'
    r, said = live('2026-12-14_20-26-20', end_of_mission=ending)
    check('end_of_mission that fails: a fault', said[0].startswith('game memory fault: illegal read from 0x2b2a2b2a') and r.w.known_n == 0, said[:1])
    state['end'] = True

    # a mixed burst: in the same look, then in a later look (a fault from its first access, every access counted)
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-17_15-16-30'][:50]) + line('w', 0x7000f4f7, 0x2f24d5, '2026-12-17 15:16:30.420'))
    said = r.step() + r.step(2) + r.step(2)
    check('the known reads and a write in one look: a fault', said[0].startswith(
        'game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-17 15:16:30.415') and
        r.ram_asked == 1 and r.w.known_n == 0 and any('(49 reads, 1 write)' in l for l in said), said)
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-17_15-16-30'][:300]))
    s1 = r.step()
    put(b''.join(REP['2026-12-17_15-16-30'][300:310]) + line('r', 0x7000f4f7, 0x2a0000, '2026-12-17 15:16:30.552'))
    s2 = r.step()
    s3 = r.step(2) + r.step(2)
    check('known reads, then other code in a later look: nothing said first, then the fault from its first access',
          s1 == [] and s2[0].startswith('game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-17 15:16:30.415, seen ')
          and r.ctx_asked == 1 and r.ram_asked == 1 and r.w.bursts == 1 and r.w.known_n == 0, (s1, s2[:1]))
    check('... its summary counts the reads taken for known ones too',
          len(s3) == 1 and '(310 reads, 0 writes)' in s3[0] and '180:2a0000 x1' in s3[0] and 'first address 0x53525252' in s3[0], s3)

    # a read just outside the routine; the French exe (its routine at 0x2F268C: the English code there is other code)
    for ip in (0x2f249b, 0x2f24e4):
        wipe(); put(b'', 'wb')
        r = Rig(end_of_mission=ending); r.step()
        put(b''.join(REP['2026-12-14_16-22-18'][:20]) + line('r', 0x53525300, ip, '2026-12-14 16:22:18.973'))
        said = r.step()
        check('a read by code at %#x (just outside the routine): a fault' % ip, said and said[0].startswith('game memory fault: ') and r.w.known_n == 0, said[:1])
    r, said = live('2026-12-14_16-22-18', end_of_mission=ending, french=True)
    check('the French exe: the English routine\'s reads are a fault there', said[0].startswith('game memory fault: illegal read from 0x53525252') and r.w.known_n == 0, said[:1])
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending, french=True); r.step()
    put(b''.join(line('r', 0x53525252 + k, (0x2f24c6, 0x2f24cb, 0x2f24d5)[k % 3] + 0x1f0) for k in range(30)))
    said = r.step() + r.step(2) + r.step(2)
    check('... and the same reads 0x1F0 further (its routine at 0x2F268C): known', said == [
        KNOWN + '30 reads, code at 180:2f26b6 x10, 180:2f26bb x10, 180:2f26c5 x10, DOSBox 2026-12-14 14:20:59.424 to 14:20:59.424)'] and files('') == [], said)

    # DOSBox's limit reached by the known reads: a FAULT with its memory file (the end-of-mission freeze TN+ guards
    # against begins the same way; the three real bursts were about 540 reads); one read short of it: still known
    CAPPED = iw.CAPPED_TEXT
    more = lambda n: b''.join(line('r', 0x7000f4f0, 0x2f24c6, '2026-12-14 16:22:19.111') for k in range(n))
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-14_16-22-18']) + more(457))
    said = r.step() + r.step(2) + r.step(2)
    check('the known reads one short of DOSBox\'s limit (999): still one known line, no file', len(said) == 1 and
          said[0].startswith(KNOWN + '999 reads, ') and files('') == [] and r.w.known_n == 1 and r.ram_asked == 0, said)
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-14_16-22-18']) + more(458))
    said = r.step() + r.step(2) + r.step(2)
    check('the known reads up to DOSBox\'s limit (1000) in one look: a fault from the first access, saying why',
          said[0].startswith('game memory fault: illegal read from 0x53525252, code at 180:2f24c6 (DOSBox 2026-12-14 16:22:18.969, seen ')
          and ('game memory fault: ' + CAPPED) in said and not any(l.startswith('game memory: known') for l in said)
          and r.w.known_n == 0 and r.w.bursts == 1 and r.w.total == 1000, said)
    check('... with the memory file and DOSBox\'s lines, and the limit in its summary', r.ram_asked == 1 and r.ctx_asked == 1 and
          len(files(iw.RAM_NAME, '.ram')) == 1 and len(files(iw.COPY_NAME, '.txt')) == 1 and
          any(CAPPED in l for l in open(os.path.join(LOGS, files(iw.RAM_NAME, '.txt')[0]), encoding='utf-8')) and
          said[-1].startswith('game memory fault: burst over, ') and '1000 illegal accesses (1000 reads, 0 writes)' in said[-1]
          and said[-1].endswith('DOSBox stops writing after 1000 reads: there were probably more'), (files(''), said[-1:]))
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-14_16-22-18']))
    s1 = r.step()
    put(more(458))
    s2 = r.step() + r.step(2) + r.step(2)
    check('the known reads, then the limit reached in a later look: nothing said first, then the fault from its first access',
          s1 == [] and s2[0].startswith('game memory fault: illegal read from 0x53525252, code at 180:2f24c6') and
          ('game memory fault: ' + CAPPED) in s2 and r.ram_asked == 1 and r.w.known_n == 0 and
          '1000 illegal accesses (1000 reads, 0 writes)' in s2[-1], (s1, s2))
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    state['end'] = False                                       # (an earlier burst in the middle of a mission: a fault)
    put(more(470)); r.step(); r.step(2); r.step(2)
    state['end'] = True
    r.w.bursts, r.ram_asked = 0, 0
    put(b''.join(REP['2026-12-14_20-26-20']))
    said = r.step() + r.step(2) + r.step(2)
    check('the known burst that takes the file\'s reads past the limit (470 + 540): a fault, DOSBox may have hidden more',
          said and said[0].startswith('game memory fault: illegal read from 0x2b2a2b2a') and ('game memory fault: ' + CAPPED) in said
          and r.w.known_n == 0, said)

    # the bridge ending in the known burst
    wipe(); put(b'', 'wb')
    r = Rig(end_of_mission=ending); r.step()
    put(b''.join(REP['2026-12-14_20-26-20']))
    r.step()
    r.w.close()
    check('the bridge ending in the known burst: its one line, once', len(r.said) == 1 and r.said[0].startswith(KNOWN + '540 reads') and
          (r.w.close(), len(r.said))[1] == 1, r.said)
finally:
    pass
print('OK' if ok_all else 'FAILED')
sys.exit(0 if ok_all else 1)

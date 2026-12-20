# The game's illegal memory accesses, seen as they happen (read only: nothing of the game is changed).
# DOSBox Staging writes 'Illegal read from X, CS:IP 180: Y' / 'Illegal write to X, ...' to its stderr.txt (the game's
# _DOSBOX folder, written anew at each start, its lines coloured with ANSI codes; it stops after 1000 lines of a kind)
# when the game's code reads or writes outside its memory. On 14/12/2026 the game died 13 s after 1000 such reads and
# nothing in Uplink had said a word. IllegalWatch follows that file (only its new bytes, looked at twice a second at
# most, opened for the time of one read) and says, each line starting with 'game memory fault: ':
#   - the first access of a burst at once (DOSBox's time and ours, kind, address, CS:IP), with what the caller knows
#     of the moment (context) and DOSBox's last lines before it;
#   - a summary every 2 s while it goes on and a last one after 2 s of silence (a burst ends there): how many of each
#     kind, the code addresses, the first and last address, whether DOSBox's limit of 1000 was reached.
# At the first fault of a session, once: the game's memory as the bridge reads it (about 30 MB) saved to
# game_fault_<date>.ram with a .txt of the same lines (the 3 newest kept; not with less than 500 MB free), and at
# each burst the first 400 and last 200 lines of stderr.txt, colours taken out, to dosbox_fault_<date>.txt (5 kept).
# Both go to LOGS: the launcher's components\logs when the bridge runs from it, live\logs otherwise, TN_LOG_DIR first.
# TN_ILLEGAL_WATCH=0: nothing at all (not even a look at the file). TN_ILLEGAL_DUMP=0: the lines, no memory file.
# One burst is known and harmless (three reports of 14/12 and 17/12/2026): as a mission ends the game frees the
# cockpit's click zones but tests the mouse against them for a moment more, and the hit test reads the freed memory
# (about 540 lines in about 0.15 s in the three reports, reads only, the game goes on). A burst of reads only, all
# from that routine (KNOWN_CODE), whose first access comes while no mission is played but one has just ended
# (end_of_mission()), is said in ONE line 'game memory: known, harmless: ...' at its end: no fault line, no file,
# the session's memory file kept for a real fault, not counted in the session's faults or bursts. A write or a read
# by other code in it before its end: a fault after all, said as any other from its first access. So is the same
# burst once the file's reads reach DOSBox's limit of 1000: the hit test reading on and on is also how the freeze
# TN+'s end-of-mission guard prevents begins, and past the limit DOSBox shows nothing more, so it is kept as a fault
# with its memory file.
#   python live/illegal_watch.py STDERR.TXT     the scan of a whole file (tools/illegal_scan.py): exit 1 with a
#                                               paragraph when it holds illegal accesses, 0 when not
import collections, os, re, shutil, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
PREFIX = 'game memory fault: '
CAP = 1000                          # DOSBox says no more of a kind after this many
RAM_NAME, COPY_NAME = 'game_fault_', 'dosbox_fault_'      # (only files with these names are ever removed)
ANSI = re.compile(rb'\x1b\[[0-9;]*m')
# the cockpit's click-zone hit test: [start, end) of its code by the exe that runs. It is the routine TN+ rewrites in
# place, same size (UIFIX_AT / UIFIX_NEW in its TNPlus.cs: 72 bytes, so 0x2F249C..0x2F24E4 and 0x2F268C..0x2F26D4).
# NOT at the same place in both exes: the English one has it at 0x2F249C only, the French one at 0x2F268C only (TN+
# tries both and patches the one that holds the game's bytes; at 0x2F268C the English exe holds other code). Checked
# on the code images of both exes; the same +0x1F0 as the JUMP wrapper in game_addr.py (0x2F0CA5 / FR 0x2F0E95). The
# watch does not use game_addr (it is set up before it and knows no co-op address): the bridge passes french=FR.
# The three real reports: code at 2f24c6, 2f24cb, 2f24d5 (English exe).
KNOWN_CODE = {'en': (0x2F249C, 0x2F24E4), 'fr': (0x2F268C, 0x2F26D4)}
KNOWN_SEG = 0x180                   # (the game's flat code selector)
KNOWN_TEXT = 'known, harmless: the game reads freed click zones for a moment at the end of a mission'
CAPPED_TEXT = ('the end-of-mission reads of the freed click zones reached DOSBox\'s limit of %d reads: not the short '
               'known burst (about 540 reads) but how the end-of-mission freeze begins, so a fault' % CAP)
LINE = re.compile(rb'(?:(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?)\s*\|\s*)?Illegal (read from|write to) ([0-9a-fA-F]+),'
                  rb'\s*CS:IP\s+([0-9a-fA-F]+):\s*([0-9a-fA-F]+)')


def _logs_dir():
    d = os.environ.get('TN_LOG_DIR')
    if d:
        return d
    comp = os.path.dirname(os.path.dirname(HERE))           # (the launcher: components\uplink\live -> components\logs)
    if os.path.basename(comp).lower() == 'components' and os.path.isdir(os.path.join(comp, 'logs')):
        return os.path.join(comp, 'logs')
    return os.path.join(HERE, 'logs')


LOGS = _logs_dir()                  # (test_guard.py seals it into the test's folder)


def default_path():
    d = os.environ.get('TN_GAME_DIR')
    return os.path.join(d, '_DOSBOX', 'stderr.txt') if d else None


def parse(line):
    """(DOSBox's time or '', 'read' / 'write', address, 'seg:off' of the code) of one line of stderr.txt, or None"""
    if b'Illegal' not in line:
        return None
    m = LINE.search(ANSI.sub(b'', line))
    if not m:
        return None
    return ((m.group(1) or b'').decode('ascii'), 'read' if m.group(2).startswith(b'read') else 'write',
            int(m.group(3), 16), '%x:%x' % (int(m.group(4), 16), int(m.group(5), 16)))


def plain(line):
    return ANSI.sub(b'', line).decode('utf-8', 'replace').strip()


class Tally:
    """the accesses of one burst (or of a whole file)"""

    def __init__(self):
        self.n = {'read': 0, 'write': 0}
        self.ips = collections.Counter()
        self.first = self.last = None                       # (time, kind, address, code)

    def add(self, f):
        self.n[f[1]] += 1
        self.ips[f[3]] += 1
        self.first = self.first or f
        self.last = f

    @property
    def total(self):
        return self.n['read'] + self.n['write']

    def text(self, capped=()):
        t = '%d illegal access%s (%d read%s, %d write%s)' % (
            self.total, '' if self.total == 1 else 'es', self.n['read'], '' if self.n['read'] == 1 else 's',
            self.n['write'], '' if self.n['write'] == 1 else 's')
        top = self.ips.most_common(4)
        t += ', code at ' + ', '.join('%s x%d' % c for c in top)
        if len(self.ips) > len(top):
            t += ' and %d more place%s' % (len(self.ips) - len(top), '' if len(self.ips) - len(top) == 1 else 's')
        t += ', first address %#x, last %#x' % (self.first[2], self.last[2])
        if self.first[0]:
            t += ', DOSBox %s to %s' % (self.first[0], self.last[0][11:] if self.last[0][:10] == self.first[0][:10] else self.last[0])
        if capped:
            t += '; DOSBox stops writing after %d %s: there were probably more' % (
                CAP, ' and '.join('%ss' % k for k in capped))
        return t


def _free(folder):
    return shutil.disk_usage(folder).free


def _stamp(t):
    return time.strftime('%Y-%m-%d_%H-%M-%S', time.localtime(t))


def prune(folder, name, ext, keep):
    """the files name*ext of the folder beyond the keep newest: removed (nothing else is ever touched)"""
    try:
        fs = sorted(f for f in os.listdir(folder) if f.startswith(name) and f.endswith(ext))   # (the date is in the name)
    except OSError:
        return []
    gone = []
    for f in fs[:-keep] if keep else fs:
        try:
            os.remove(os.path.join(folder, f)); gone.append(f)
        except OSError:
            pass
    return gone


def excerpt(path, head=400, tail=200):
    """the first head and last tail lines of stderr.txt, colours taken out (a list of str); a very long file: its
    first and last megabyte only"""
    size = os.path.getsize(path)
    with open(path, 'rb') as fh:
        if size <= 4 << 20:
            data, cut = fh.read(), False
        else:
            a = fh.read(1 << 20); fh.seek(size - (1 << 20)); data, cut = a + b'\n' + fh.read(), True
    lines = [plain(l) for l in data.split(b'\n')]
    lines = [l for l in lines if l]
    if cut or len(lines) > head + tail:
        lines = lines[:head] + ['... (%s lines left out) ...' % ('some' if cut else len(lines) - head - tail)] + lines[-tail:]
    return lines


class IllegalWatch:
    """step() once a bridge step (or less often): everything else is its own. path: stderr.txt (default: in
    TN_GAME_DIR); log(text): one line; context(): a string or a list of strings, asked at the first access of a burst
    only; read(): the game's memory (bytes), asked once at most; logs: the folder of the files (default LOGS);
    clock, free(folder): for the tests; end_of_mission(): True when no mission is played but one has just ended,
    asked at a burst's first access only and only when its accesses so far are all the hit test's reads (None: the
    known burst is never recognised, every burst is a fault); french: the French exe runs (KNOWN_CODE)"""

    def __init__(self, path=None, log=None, context=None, read=None, logs=None, clock=time.time, free=_free,
                 env=None, period=0.5, quiet=2.0, every=2.0, min_free=500 << 20, keep_ram=3, keep_copy=5,
                 end_of_mission=None, french=False):
        env = os.environ if env is None else env
        self.on = env.get('TN_ILLEGAL_WATCH', '1') != '0'
        self.dump = env.get('TN_ILLEGAL_DUMP', '1') != '0'
        self.path = (path or default_path()) if self.on else None
        self.on = self.on and bool(self.path)
        self.log = log or (lambda t: print(t, flush=True))
        self.context, self.read, self.logs, self.clock, self.free = context, read, logs, clock, free
        self.period, self.quiet, self.every = period, quiet, every
        self.min_free, self.keep_ram, self.keep_copy = min_free, keep_ram, keep_copy
        self.next = 0.0                                     # the next look at the file
        self.off, self.size, self.seen = 0, -1, False       # read up to here; the size last seen; looked at once
        self.kinds = {'read': 0, 'write': 0}                # this file's (DOSBox's limit is the file's)
        self.before = collections.deque(maxlen=3)           # DOSBox's last lines that are not accesses
        self.burst, self.burst_t, self.last_t, self.said_t, self.said_n = None, 0.0, 0.0, 0.0, 0
        self.bursts, self.total = 0, 0
        self.snapped = False                                # the memory file: asked for once a session
        self.copy = None                                    # this burst's copy of stderr.txt
        self.reads = 0                                      # (looks that read bytes: the tests)
        self.end_of_mission = end_of_mission
        self.known_code = KNOWN_CODE['fr' if french else 'en']
        self.known = None                                   # the known burst going: [its first access, DOSBox's
        self.known_n = 0                                    #  lines before it, seen at, Tally]; how many so far

    # ---------------------------------------------------------------- the file
    def _new_lines(self):
        """the whole lines added since the last look (bytes, colours still in); a file written anew: from its start"""
        try:
            size = os.path.getsize(self.path)
        except OSError:
            return []
        if size < self.off:                                 # (shorter than what was read: DOSBox started again)
            self.off, self.kinds = 0, {'read': 0, 'write': 0}
            self.before.clear()
        if size == self.off:
            return []
        try:
            with open(self.path, 'rb') as fh:               # (shared, and closed at once: DOSBox goes on writing)
                fh.seek(self.off)
                data = fh.read(min(size - self.off, 4 << 20))
        except OSError:
            return []
        self.reads += 1
        end = data.rfind(b'\n')
        if end < 0:
            if len(data) < 65536:
                return []                                   # (a line not finished: next time)
            end = len(data) - 1                             # (no line is that long: let go)
        self.off += end + 1
        return data[:end].split(b'\n')

    # ---------------------------------------------------------------- one step
    def step(self, now=None):
        if not self.on:
            return
        now = self.clock() if now is None else now
        if now < self.next:
            return
        self.next = now + self.period
        try:
            self._look(now)
        except Exception as ex:                             # (never the bridge's trouble; a SystemExit goes through)
            self.log(PREFIX + 'the watch failed (%r): turned off' % (ex,))
            self.on = False

    def _look(self, now):
        lines = self._new_lines()
        first_look, self.seen = not self.seen, True
        found, before = [], None
        for l in lines:
            f = parse(l)
            if f:
                if not found:
                    before = list(self.before)
                found.append(f)
                self.kinds[f[1]] += 1
            elif l.strip():
                self.before.append(plain(l)[:200])
        if found and first_look:
            # what the file held before the bridge looked: said in one line, no burst, no files (an old matter)
            old = Tally()
            for f in found: old.add(f)
            self.total += old.total
            self.log(PREFIX + 'DOSBox\'s log already held %s when the bridge started' % old.text(self._capped()))
            found = []
        if found and self.burst is None:
            if self.known is None and self._is_known(found) and self._ending():
                self.known = [found[0], before, now, Tally()]
            if self.known is not None:
                if self._is_known(found) and self.kinds['read'] < CAP:
                    for f in found: self.known[3].add(f)
                    self.last_t = now
                    found = []
                elif self._is_known(found):                 # (DOSBox's limit reached: the freeze's signature)
                    self._unknown([CAPPED_TEXT])
                else:                                       # (a write, or other code: a fault after all)
                    self._unknown()
        if found:
            if self.burst is None:
                self._start(found[0], before, now)
            for f in found: self.burst.add(f)
            self.total += len(found)
            self.last_t = now
        if self.known is not None and now - self.last_t >= self.quiet:
            self._known_end()
        if self.burst is not None:
            if now - self.last_t >= self.quiet:
                self._end(now)
            elif self.burst.total > self.said_n and now - self.said_t >= self.every:
                self._summary(now, 'so far')

    def _is_known(self, found):
        """every access a read by the click-zone hit test"""
        a, b = self.known_code
        for f in found:
            seg, off = (int(x, 16) for x in f[3].split(':'))
            if f[1] != 'read' or seg != KNOWN_SEG or not a <= off < b:
                return False
        return True

    def _ending(self):
        # Only at the end of a mission. The same reads while a mission is played stay a fault: the click zones are
        # in use then, so the hit test reading outside the game's memory means the live zone list is broken while the
        # player uses the cockpit (not the freed list of a mission that has ended), with the routine that can loop
        # forever on it (TN+'s end-of-mission freeze guard) just ahead.
        if self.end_of_mission is None:
            return False
        try:
            return bool(self.end_of_mission())
        except Exception:
            return False

    def _known_end(self):
        k, self.known = self.known[3], None
        self.known_n += 1
        self.log('game memory: %s (%d read%s, code at %s, DOSBox %s to %s)' % (
            KNOWN_TEXT, k.total, '' if k.total == 1 else 's', ', '.join('%s x%d' % c for c in k.ips.most_common(4)),
            k.first[0] or 'gave no time', k.last[0][11:] if k.last[0][:10] == k.first[0][:10] else (k.last[0] or '?')))

    def _unknown(self, why=()):
        """the burst taken for the known one holds something else, or has reached DOSBox's limit (why: the lines
        that say so): a fault, said from its first access as any other (its accesses so far in it; the memory file,
        if it is the session's first, read now)"""
        f, before, t0, k = self.known
        self.known = None
        self._start(f, before, t0, why)
        self.burst.n, self.burst.ips, self.burst.first, self.burst.last = dict(k.n), collections.Counter(k.ips), k.first, k.last
        self.total += k.total

    def _capped(self):
        return tuple(k for k in ('read', 'write') if self.kinds[k] >= CAP)

    def _start(self, f, before, now, why=()):
        self.burst, self.burst_t, self.said_t, self.said_n = Tally(), now, now, 0
        self.bursts += 1
        text = ['illegal %s 0x%x, code at %s (DOSBox %s, seen %s%s)' % (
            'read from' if f[1] == 'read' else 'write to', f[2], f[3], f[0] or 'gave no time',
            time.strftime('%H:%M:%S', time.localtime(now)) + ('.%03d' % (now % 1 * 1000)),
            '' if self.bursts == 1 else '; burst %d of this session' % self.bursts)]
        try:
            c = self.context() if self.context else None
        except Exception as ex:
            c = 'not known (%r)' % (ex,)
        for l in ([c] if isinstance(c, str) else list(c or ())):
            text.append('at that moment: %s' % l)
        for l in before or ():
            text.append('DOSBox said before: %s' % l)
        for l in why:
            text.append(l)
        for l in text:
            self.log(PREFIX + l)
        self.copy = None
        self._files(text, now)

    def _summary(self, now, word):
        self.log(PREFIX + '%s, %.1f s: %s' % (word, now - self.burst_t, self.burst.text(self._capped())))
        self.said_t, self.said_n = now, self.burst.total

    def _end(self, now):
        self._summary(self.last_t, 'burst over')
        self._copy(now)                                     # (the copy again, the burst whole in it)
        self.burst = None

    def close(self):
        """the bridge ends: a burst still going is summed up (no read of the game)"""
        if self.on and self.known is not None:
            try:
                self._known_end()
            except Exception:
                self.known = None
        if self.on and self.burst is not None:
            try:
                self._summary(self.clock(), 'burst cut short by the bridge\'s end')
                self._copy(self.clock())
            except Exception:
                pass
            self.burst = None

    # ---------------------------------------------------------------- the files
    def _folder(self):
        d = self.logs or LOGS
        os.makedirs(d, exist_ok=True)
        return d

    def _copy(self, now):
        """the first and last lines of stderr.txt beside the logs (this burst's file written again at its end)"""
        try:
            d = self._folder()
            new = self.copy is None
            self.copy = self.copy or os.path.join(d, COPY_NAME + _stamp(now) + '.txt')
            with open(self.copy, 'w', encoding='utf-8', newline='\r\n') as fh:
                fh.write('\n'.join(excerpt(self.path)) + '\n')
            prune(d, COPY_NAME, '.txt', self.keep_copy)
            return new
        except Exception as ex:
            self.log(PREFIX + 'DOSBox\'s lines not copied (%r)' % (ex,))
            return False

    def _files(self, text, now):
        if self._copy(now):
            self.log(PREFIX + 'DOSBox\'s lines copied to %s' % os.path.basename(self.copy))
        if self.snapped or not self.dump or self.read is None:
            return
        self.snapped = True                                 # (asked once, done or not)
        try:
            d = self._folder()
            free = self.free(d)
            if free < self.min_free:
                self.log(PREFIX + 'memory not saved: %d MB free on the disk (less than %d)' % (free >> 20, self.min_free >> 20))
                return
            t0 = time.perf_counter()
            ram = self.read()
            if not ram:
                self.log(PREFIX + 'memory not saved: not read')
                return
            base = os.path.join(d, RAM_NAME + _stamp(now))
            with open(base + '.ram', 'wb') as fh:
                fh.write(ram)
            with open(base + '.txt', 'w', encoding='utf-8', newline='\r\n') as fh:
                fh.write('\n'.join([PREFIX + l for l in text] + [
                    '%s.ram: the game\'s memory from address 0, %d bytes, read as the first lines were written'
                    % (os.path.basename(base), len(ram))]) + '\n')
            prune(d, RAM_NAME, '.ram', self.keep_ram)
            prune(d, RAM_NAME, '.txt', self.keep_ram)
            self.log(PREFIX + 'the game\'s memory saved to %s.ram (%d MB, %.2f s)' % (
                os.path.basename(base), len(ram) >> 20, time.perf_counter() - t0))
        except Exception as ex:
            self.log(PREFIX + 'memory not saved (%r)' % (ex,))


def scan(path):
    """a whole stderr.txt: (how many illegal accesses, a paragraph)"""
    all_, kinds, bursts, secs = Tally(), {'read': 0, 'write': 0}, [], {}
    with open(path, 'rb') as fh:
        for l in fh:
            f = parse(l)
            if not f:
                continue
            all_.add(f); kinds[f[1]] += 1
            t = secs.get(f[0][:19])
            if t is None:
                t = secs[f[0][:19]] = _secs(f[0])
            # (a burst here: accesses whose DOSBox times are not more than 2 s apart)
            if not bursts or t is None or bursts[-1][1] is None or t - bursts[-1][1] > 2:
                bursts.append([f[0], t, 0])
            bursts[-1][1] = t
            bursts[-1][2] += 1
    if not all_.total:
        return 0, '%s: no illegal access' % path
    capped = tuple(k for k in ('read', 'write') if kinds[k] >= CAP)
    return all_.total, '%s: %s. %d burst%s: %s.' % (
        path, all_.text(capped), len(bursts), '' if len(bursts) == 1 else 's',
        ', '.join('%d from %s' % (b[2], b[0] or '?') for b in bursts[:6]) + (' ...' if len(bursts) > 6 else ''))


def _secs(stamp):
    try:
        return time.mktime(time.strptime(stamp[:19], '%Y-%m-%d %H:%M:%S'))
    except ValueError:
        return None


def main(argv):
    if len(argv) != 2:
        print('usage: python illegal_watch.py STDERR.TXT   (exit 1: it holds illegal accesses; 0: none; 2: not read)')
        return 2
    try:
        n, text = scan(argv[1])
    except OSError as ex:
        print('%s: not read (%s)' % (argv[1], ex))
        return 2
    print(text)
    return 1 if n else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))

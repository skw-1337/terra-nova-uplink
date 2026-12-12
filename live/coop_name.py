# Coop: the guest's name on the host's HUD (COMM / STAT panels) in place of his teammate's pilot name (English exe).
# The game's pilots: 4 records of 0x32 bytes at 0x391e50 (+0 in use, +2 entity, +6 name index); the names are the
# strings of resource 364 (RESGAME.RES: a count, the offsets of the strings from the resource's start, the strings):
# index k = last name (COMM panel), k + 33 = nickname, k + 65 = full name (STAT), k + 98 = first and last name,
# k + 165 = last name again, k + 198 = first name (k < 32: Colin has no nickname).
# The guest's name is written in the coop data page (TN+ Coop exe) and the offsets of his pilot's six strings point
# there: the game takes a string as resource + offset and reads it up to its 0 (0x2E3194, 0x2E3110), and the lobby
# does the same on the outfitting screen (coop_lobby.py). His pilot's portrait gets the guest's face. Everything is
# put back when the guest leaves that suit.
# VOICE: the pilot keeps his own index. The game takes his radio voice from it too (0x2CE743 -> 0x2CDC34: index ->
# voice set -> speech line 3050 + 275 * (set - 1) + n, file SPEECH/RESBRKnn.RES, open for the squad's pilots only).
# Until 08/12/2026 his pilot got the index of a pilot who is not in the mission (the longest name, written over):
# every radio line of the guest's suit then asked for a file that is not open, the game started a sound with no data
# and never gave its slot back (16 slots: the host's sounds went one by one), and with many sounds at once the game's
# stereo code wrote outside its tables and the host's game closed. TN_COOP_NAME_BORROW=1 = a spare pilot's index
# again, for tests only.
import json, os, struct, time
from game_addr import ga

# what put() changed, kept on disk until restore(): a bridge closed hard (console closed, killed) leaves the game with
# the guest's name and face; the next bridge puts the originals back (only where memory still holds what we wrote)
UNDO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'logs', 'coop_names_undo.json')

PORTRAIT = bytes.fromhex('02000000' '15001b00' '1500')   # 33 pilot portraits, 21 x 27, one after the other
PW, PH, P_STEP, P_DATA = 21, 27, 0x253, 0x18         # record step; pixels from the header's type word
PAL = ga(0x44AE90)                                    # the game screen's palette

PILOTS, PILOT_N, PILOT_END = ga(0x391e50), 0x32, ga(0x391f18)
FIRST = b'N. ap Io\x00B. ap Io\x00'          # the first strings of resource 364
STR0 = 0x3a2                                 # where they start: a count word and 232 offsets before them
NAMES = 32                                   # pilots with every form of their name
FORMS = (0, 33, 65, 98, 165, 198)            # last, "nick", full, first last, last, first
NAME_AT, NAME_STEP = 0x46C500, 0x28          # the coop data page: his name, one string a form (the lobby's: 0x46C400)
BORROW = os.environ.get('TN_COOP_NAME_BORROW') == '1'   # (tests) a spare pilot's index, as before 08/12/2026: see VOICE


class NameTag:
    def __init__(self, g):
        self.g, self.strings, self.saved, self.faces = g, None, None, None
        self.want, self.want_t = None, 0.0     # a face not placed yet (the portraits load after the suit is taken)
        self.face_px = None                    # the face as written in the game's portrait (its colours), while it is
        self._undo_old_run()

    def _table(self):
        """(address, number of strings) of resource 364 in memory, found again when it moved (a new mission loads it
        again). Its strings are never written, so they tell it whatever its offsets say"""
        if self.strings:
            base, n = self.strings
            if self.g.read(base + STR0, len(FIRST)) == FIRST and self.g.read(base, 2) == struct.pack('<H', n):
                return self.strings
        self.strings = None
        for chunk in range(0x400000, 0x1000000, 0x100000):
            m = self.g.read(chunk, 0x100000)
            i = m.find(FIRST) if m else -1
            if i < 0:
                continue
            base = chunk + i - STR0                          # u16 count, count + 1 offsets, then the strings
            n = struct.unpack('<H', self.g.read(base, 2))[0]
            if n > 198 + NAMES and 2 + 4 * (n + 1) == STR0:
                self.strings = (base, n)
                return self.strings
        return None

    def _undo_old_run(self):
        try:
            u = json.load(open(UNDO))
        except (OSError, ValueError):
            return
        for a, old, new in u.get('bytes', []):
            if self.g.read(a, len(new) // 2) == bytes.fromhex(new):
                self.g.write(a, bytes.fromhex(old))
        rec, idx, now = u.get('pilot', (0, 0, 0))
        if rec and self.g.read(rec + 6, 1)[0] == now:
            self.g.write(rec + 6, bytes([idx]))
        self._undo_save(None)
        print('coop: names and faces from a closed session put back', flush=True)

    def _undo_save(self, u):
        try:
            if u is None:
                os.remove(UNDO)
            else:
                os.makedirs(os.path.dirname(UNDO), exist_ok=True)
                json.dump(u, open(UNDO, 'w'))
        except OSError:
            pass

    def _faces(self):
        """address of portrait 0 (the type word of its header), found again when it moved"""
        if self.faces and self.g.read(self.faces, len(PORTRAIT)) == PORTRAIT:
            return self.faces
        self.faces = None
        for chunk in range(0x400000, 0x2000000, 0x100000):
            m = self.g.read(chunk, 0x100000)
            i = m.find(PORTRAIT) if m else -1
            if i >= 0 and all(self.g.read(chunk + i + k * P_STEP, len(PORTRAIT)) == PORTRAIT for k in (1, 32)):
                self.faces = chunk + i
                return self.faces
        return None

    def _face(self, rgb):
        """21 x 27 RGB -> the game's colours (those the portraits use, so no HUD colour that blinks)"""
        pal = self.g.read(PAL, 768)
        f = self._faces()
        used = set(range(256))
        if f:
            used = set()
            for k in range(33):
                used |= set(self.g.read(f + k * P_STEP + P_DATA, PW * PH))
        cols = [(i, pal[3 * i], pal[3 * i + 1], pal[3 * i + 2]) for i in sorted(used)]
        out, memo = bytearray(), {}
        for j in range(PW * PH):
            c = tuple(rgb[3 * j:3 * j + 3])
            if c not in memo:
                memo[c] = min(cols, key=lambda q: (q[1] - c[0]) ** 2 * 3 + (q[2] - c[1]) ** 2 * 4 + (q[3] - c[2]) ** 2 * 2)[0]
            out.append(memo[c])
        return bytes(out)

    def _pilot(self, gid):
        for a in range(PILOTS, PILOT_END, PILOT_N):
            r = self.g.read(a, 8)
            if r[0] | r[1] and struct.unpack_from('<H', r, 2)[0] == gid:
                return a
        return 0

    def _forms(self, base, n, k, name):
        """the six strings of pilot k pointed at the guest's name: [(address, the game's bytes, ours)] and the
        strings for NAME_AT, or None when the table is not as expected (nothing is written then)"""
        offs = struct.unpack('<%dI' % (n + 1), self.g.read(base + 2, 4 * (n + 1)))
        end = offs[n]
        if not STR0 < end < 0x4000:
            return None
        sane = lambda o: STR0 <= o < end
        keep, texts = [], b''
        for j, f in enumerate(FORMS):
            i = k + f
            was = STR0                                       # the game's own offset: right after the string before
            if i:                                            # (not what the entry says now: the lobby's tag may still
                if not sane(offs[i - 1]):                    # be on it when a mission starts, coop_lobby.py)
                    return None
                s = self.g.read(base + offs[i - 1], 64)
                if b'\0' not in s:
                    return None
                was = offs[i - 1] + s.index(b'\0') + 1
            if sane(offs[i]) and offs[i] != was:
                return None
            own = [offs[p + f + 1] - offs[p + f] - 1 for p in range(NAMES)]
            fit = max([s for s in own if 0 < s < NAME_STEP] or [0])   # as long as the game's longest name of that
            text = (name if f != 33 else '"%s"' % name)[:fit].encode()   # form, no more: its buffers hold that
            if not text:
                return None
            texts += text + bytes(NAME_STEP - len(text))
            keep.append((base + 2 + 4 * i, struct.pack('<I', was),
                         struct.pack('<I', (NAME_AT + NAME_STEP * j - base) & 0xFFFFFFFF)))
        return keep, texts

    def put(self, gid, name, face=None):
        """the guest's name (and face: 21 x 27 RGB, his Steam avatar) on suit gid (restores the previous one first)"""
        self.restore()
        name = ''.join(c for c in name if 32 <= ord(c) < 127).strip()
        t = self._table()
        rec = self._pilot(gid) if gid else 0
        if not (name and t and rec):
            return False
        base, n = t
        own = self.g.read(rec + 6, 1)[0]
        k = own                                              # his pilot keeps his index: see VOICE
        if BORROW:
            used = {self.g.read(a + 6, 1)[0] for a in range(PILOTS, PILOT_END, PILOT_N) if self.g.read(a, 2) != b'\0\0'}
            k = min([i for i in range(NAMES) if i not in used] or [NAMES])
        r = self._forms(base, n, k, name) if k < NAMES else None
        if not r:
            return False
        keep, texts = r
        self.g.write(NAME_AT, texts)                         # (nothing points there yet)
        fa = self._faces() if face and len(face) == PW * PH * 3 else None
        self.want = (gid, name, face) if face and not fa else None
        if fa:                                               # his avatar in place of that pilot's portrait
            pa = fa + k * P_STEP + P_DATA
            keep.append((pa, self.g.read(pa, PW * PH), self._face(face)))
            self.face_px = keep[-1][2]                       # (the host's window finds it on the screen: coop_guest.py)
        for a, old, new in keep:
            self.g.write(a, new)
        if k != own:
            self.g.write(rec + 6, bytes([k]))
        self.saved = (rec, own, k, keep)
        self._undo_save({'bytes': [(a, old.hex(), new.hex()) for a, old, new in keep],
                         'pilot': (rec, own, k) if k != own else (0, 0, 0)})
        return True

    def retry(self):
        """the face again every 2 s until the game's portraits are there (at a mission's start they come later)"""
        if self.want and time.time() - self.want_t > 2.0:
            self.want_t = time.time()
            self.put(*self.want)

    def restore(self):
        self.want = None
        self.face_px = None
        if not self.saved:
            return
        rec, own, k, keep = self.saved
        self.saved = None
        self._undo_save(None)
        for a, old, new in keep:                             # only where memory still holds what put() wrote: the
            if self.g.read(a, len(new)) == new:              # resource may be gone, or loaded again as the game's own
                self.g.write(a, old)
        if k != own and self.g.read(rec + 6, 1) == bytes([k]):
            self.g.write(rec + 6, bytes([own]))

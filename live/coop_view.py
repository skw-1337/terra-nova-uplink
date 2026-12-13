# Online coop view (COOP_VERSION 4): the host's view packet (the viewer's live format: camera, then 32 bytes per
# entity, then 200 bytes per posed suit) turned into small messages for Steam, and back. scripts/coop_view.gd is the
# guest's decoder (same formats); Decoder here is its twin, for the tests (live/test_coop_view.py).
# Messages: a 3-byte tag, then zlib:
#   VKF keyframe (reliable, every KEY_EVERY s): u16 seq, u32 decor seq, camera (32 bytes as in the view), u16 n,
#       entity records, u16 nj, joint records. Holds every entity except the static decor.
#   VDL delta (unreliable): u16 keyframe seq, camera, u16 n, entity records that
#       differ from that keyframe (or are new), u16 n, indices gone since it, then the same for the joints. Always
#       against the LAST KEYFRAME, never the previous view: a lost delta breaks nothing.
#   VDP a delta too big for one unreliable Steam packet (MAX_PACKET), in parts: u16 id, u8 part, u8 parts, then that
#       part of the VDL's zlib data (no zlib of its own). The guest rebuilds the view once it has every part; a view
#       with a part lost is skipped.
#   VDC decor (reliable): u32 seq, u8 reset (1 = clear the table first), u16 n, entity records, u16 n, indices gone.
#       Decor = class 0 / 4 entities unchanged for STILL s: sent once, then only when they change.
# VKF and VDL end with the articulated parts' angles (the dropship's door): u16 n, then u16 index, u16 angle, u16 angle
# (all of them each time: a handful of objects). Older guests stop reading before them. Then, from newer hosts, the
# view's stamp as the view ends with it (coop_guest.py stamp: 'GSTP' + 16 bytes), which older guests never read; the
# guest's view then ends as the local one: articulated parts (even none), seen-from entity (the camera's), alarm 0,
# no limb references, the stamp.
# Entity record: u16 index, u8 flags, then (RAW) the view's 28 bytes, or u8 class, u8 type, position (int16 x, y, z
# in POS_STEP around POS_ORIGIN, or POS_F32: 3 float32), heading (u16 = the game's own angle word, or HEAD_F32:
# float32: dust and armour debris carry a number there). Joint record: u16 index, u8 flags, float32 feet height,
# 48 int16 in JOINT_STEP (or JOINT_F32: 48 float32): the 16 joints in the suit's frame, as in the view.
# A guest whose decor table does not match the keyframe's decor seq (it joined late) sends 'R': full decor again.
import math, struct, zlib

POS_STEP = 1 / 64                  # entity positions: +-512 units around the map centre, 1/64 unit steps
POS_ORIGIN = (256.0, 256.0, 0.0)
JOINT_STEP = 1 / 2048              # joints (suit frame, ground at 0): +-16 units, 1/2048 unit steps
KEY_EVERY = 1.0                    # s between keyframes
STILL = 0.5                        # s a class 0 / 4 entity stays unchanged before it goes to the decor
DECOR = (0, 4)
ACTIVE, POS_F32, HEAD_F32, RAW, HIT = 1, 2, 4, 8, 16   # HIT: a decor plant hit once (its burnt stump: active bit 1)
JOINT_F32 = 1
LEVEL = 6
MAX_PACKET = 1200                  # Steam P2P: the biggest unreliable packet
STAMP, STAMP_LEN = b'GSTP', 20     # the view's stamp (coop_guest.py), its last 20 bytes


def stamp_of(view):
    """the view's stamp (its last 20 bytes, 'GSTP' first), or b''"""
    return bytes(view[-STAMP_LEN:]) if len(view) >= 32 + STAMP_LEN and view[-STAMP_LEN:-STAMP_LEN + 4] == STAMP else b''


def parse(view):
    """The view packet -> (camera 32 bytes, {index: 28 bytes}, {index: 196 bytes}, articulated parts as in VKF), in
    the packet's order."""
    n = struct.unpack_from('<i', view, 24)[0]
    ents = {}
    for k in range(n):
        o = 32 + 32 * k
        ents[struct.unpack_from('<i', view, o)[0]] = view[o + 4:o + 32]
    jo = 32 + 32 * n
    joints = {}
    for k in range(struct.unpack_from('<i', view, jo)[0] if len(view) >= jo + 4 else 0):
        o = jo + 4 + 200 * k
        joints[struct.unpack_from('<i', view, o)[0]] = view[o + 4:o + 200]
    ao = jo + 4 + 200 * len(joints)
    arts = []
    if len(view) >= ao + 4:
        for k in range(struct.unpack_from('<i', view, ao)[0]):
            i, a0, a1 = struct.unpack_from('<iHH', view, ao + 4 + 8 * k)
            if 0 <= i < 65536:
                arts.append(struct.pack('<3H', i, a0, a1))
    return view[:32], ents, joints, struct.pack('<H', len(arts)) + b''.join(arts)


def build(cam, ents, joints, arts=b''):
    """parse() backwards, indices in order (the host sends them in table order). arts: the message's rest from its
    articulated parts on (their stamp after them: the view ends with it)."""
    n = struct.unpack_from('<H', arts)[0] if len(arts) >= 2 else 0
    st = arts[2 + 6 * n:2 + 6 * n + STAMP_LEN] if len(arts) >= 2 + 6 * n + STAMP_LEN else b''
    st = bytes(st) if st[:4] == STAMP else b''
    return (cam[:24] + struct.pack('<i', len(ents)) + cam[28:32] +
            b''.join(struct.pack('<i', i) + ents[i] for i in sorted(ents)) +
            struct.pack('<i', len(joints)) + b''.join(struct.pack('<i', i) + joints[i] for i in sorted(joints)) +
            (struct.pack('<i', n) + b''.join(struct.pack('<iHH', *struct.unpack_from('<3H', arts, 2 + 6 * k))
                                             for k in range(n)) if n or st else b'') +
            (cam[28:32] + struct.pack('<2i', 0, 0) + st if st else b''))


def f32(v):
    return struct.pack('<f', v)


def q_ent(i, rec):
    cls, typ, act = struct.unpack_from('<3i', rec)
    x, y, z, h = struct.unpack_from('<4f', rec, 12)
    if not (0 <= cls < 256 and 0 <= typ < 256 and 0 <= act <= 3) or not all(map(math.isfinite, (x, y, z, h))):
        return struct.pack('<HB', i, RAW) + rec
    flags = (ACTIVE if act & 1 else 0) | (HIT if act & 2 else 0)
    q = [round((v - c) / POS_STEP) for v, c in zip((x, y, z), POS_ORIGIN)]
    if all(-32768 <= v < 32768 for v in q):
        pos = struct.pack('<3h', *q)
    else:
        flags |= POS_F32
        pos = rec[12:24]
    u = round(h / (2 * math.pi) * 65536)
    if 0 <= u < 65536 and f32(u / 65536 * 2 * math.pi) == rec[24:28]:
        head = struct.pack('<H', u)
    else:
        flags |= HEAD_F32
        head = rec[24:28]
    return struct.pack('<HBBB', i, flags, cls, typ) + pos + head


def q_joint(i, rec):
    v = struct.unpack_from('<48f', rec, 4)
    q = [round(c / JOINT_STEP) if math.isfinite(c) else 1 << 20 for c in v]
    if all(-32768 <= c < 32768 for c in q):
        return struct.pack('<HB', i, 0) + rec[:4] + struct.pack('<48h', *q)
    return struct.pack('<HB', i, JOINT_F32) + rec


def d_ent(b, o):
    """An entity record at b[o:] -> (index, the view's 28 bytes, next offset)."""
    i, flags = struct.unpack_from('<HB', b, o)
    o += 3
    if flags & RAW:
        return i, bytes(b[o:o + 28]), o + 28
    cls, typ = b[o], b[o + 1]
    o += 2
    if flags & POS_F32:
        pos = bytes(b[o:o + 12])
        o += 12
    else:
        pos = b''.join(f32(c + q * POS_STEP) for c, q in zip(POS_ORIGIN, struct.unpack_from('<3h', b, o)))
        o += 6
    if flags & HEAD_F32:
        head = bytes(b[o:o + 4])
        o += 4
    else:
        head = f32(struct.unpack_from('<H', b, o)[0] / 65536 * 2 * math.pi)
        o += 2
    return i, struct.pack('<3i', cls, typ, (flags & ACTIVE) | (2 if flags & HIT else 0)) + pos + head, o


def d_joint(b, o):
    i, flags = struct.unpack_from('<HB', b, o)
    o += 3
    if flags & JOINT_F32:
        return i, bytes(b[o:o + 196]), o + 196
    return i, bytes(b[o:o + 4]) + struct.pack('<48f', *(q * JOINT_STEP for q in struct.unpack_from('<48h', b, o + 4))), o + 100


def _list(recs):
    return struct.pack('<H', len(recs)) + b''.join(recs)


def _gone(idx):
    return struct.pack('<H%dH' % len(idx), len(idx), *sorted(idx))


class Encoder:
    """Host side: encode(view, t) -> the messages to send for this view (decor first, then the keyframe or delta)."""

    def __init__(self, key_every=KEY_EVERY):
        self.key_every = key_every
        self.decor = {}                # index -> record, as the guest has it
        self.seen = {}                 # class 0 / 4 index -> [record, unchanged since]
        self.decor_seq = 0
        self.reset = True              # the first decor message clears the guest's table (the bridge restarted)
        self.kf = None                 # (seq, t, {index: record}, {index: joint record})
        self.kf_seq = 0
        self.part_id = 0

    def resync(self):                  # 'R' from the guest: full decor, then a keyframe
        self.reset = True

    def encode(self, view, t):
        cam, ents, joints, arts = parse(view)
        arts += stamp_of(view)         # (after the articulated parts: older guests never read it)
        recs = {i: q_ent(i, r) for i, r in ents.items() if 0 <= i < 65536}
        jrecs = {i: q_joint(i, r) for i, r in joints.items() if 0 <= i < 65536}
        decor = {}
        for i, r in recs.items():
            if struct.unpack_from('<i', ents[i])[0] not in DECOR:
                continue
            s = self.seen.get(i)
            if s is None or s[0] != r:
                self.seen[i] = s = [r, t]
            if t - s[1] >= STILL:
                decor[i] = r
        for i in [i for i in self.seen if i not in recs or struct.unpack_from('<i', ents[i])[0] not in DECOR]:
            del self.seen[i]
        out = []
        decor_seq = self.decor_seq
        if self.reset:
            self.decor_seq += 1
            out.append(b'VDC' + zlib.compress(struct.pack('<IB', self.decor_seq, 1) + _list(list(decor.values())) +
                                              _gone([]), LEVEL))
        else:
            up = [r for i, r in decor.items() if self.decor.get(i) != r]
            gone = [i for i in self.decor if i not in decor]
            if up or gone:
                self.decor_seq += 1
                out.append(b'VDC' + zlib.compress(struct.pack('<IB', self.decor_seq, 0) + _list(up) + _gone(gone), LEVEL))
        self.decor = decor
        dyn = {i: r for i, r in recs.items() if i not in decor}
        # a new decor: a keyframe with it (its deltas may only be read with that decor: one sent unreliable can
        # arrive before the decor, reliable, sent ahead of it, or one of the keyframe before after it)
        if self.reset or self.kf is None or t - self.kf[1] >= self.key_every or self.decor_seq != decor_seq:
            self.kf_seq = (self.kf_seq + 1) & 0xffff
            self.kf = (self.kf_seq, t, dyn, jrecs)
            out.append(b'VKF' + zlib.compress(struct.pack('<HI', self.kf_seq, self.decor_seq) + cam +
                                              _list([dyn[i] for i in sorted(dyn)]) +
                                              _list([jrecs[i] for i in sorted(jrecs)]) + arts, LEVEL))
        else:
            seq, _, kd, kj = self.kf
            z = zlib.compress(
                struct.pack('<H', seq) + cam +
                _list([r for i, r in sorted(dyn.items()) if kd.get(i) != r]) + _gone([i for i in kd if i not in dyn]) +
                _list([r for i, r in sorted(jrecs.items()) if kj.get(i) != r]) + _gone([i for i in kj if i not in jrecs]) +
                arts, LEVEL)
            if 3 + len(z) <= MAX_PACKET:
                out.append(b'VDL' + z)
            else:
                self.part_id = (self.part_id + 1) & 0xffff
                step = MAX_PACKET - 7
                n = (len(z) + step - 1) // step
                out += [b'VDP' + struct.pack('<HBB', self.part_id, k, n) + z[k * step:(k + 1) * step] for k in range(n)]
        self.reset = False
        return out


PART_KEEP, STALE_MS = 4, 2000       # (the guest's decoder, out of order messages: scripts/coop_view.gd order_on)
ROLLBACK_RUN = 3                    # (older views in a row, each newer than the last: the game's clock went back)


class Decoder:
    """Guest side (the twin of scripts/coop_view.gd): feed(message) -> the full view packet, or None; held(): None
    since the review of 13/12/2026 (the delta that came before its keyframe is given in place of the keyframe's view;
    kept for the callers) (order=False: as before 13/12/2026)"""

    def __init__(self, order=True):
        self.decor, self.decor_seq, self.decor_ok = {}, 0, False
        self.kf = None                 # (seq, {index: 28 bytes}, {index: 196 bytes}, decor seq it was made with)
        self.seen_any = False
        self.part_id, self.parts = -1, {}
        self.order = order
        self.parts_by, self.part_ids = {}, []
        self.held_msg, self.held_seq, self.held_out = None, -1, None
        self.last_clock = -1
        self.stale_n, self.stale_c = 0, -1
        self.n_stale = self.n_held = self.n_early = self.n_parts_lost = 0

    def held(self):
        h, self.held_out = self.held_out, None
        return h

    def counts(self):
        c = [self.n_stale, self.n_held, self.n_early, self.n_parts_lost]
        self.n_stale = self.n_held = self.n_early = self.n_parts_lost = 0
        return c

    def _given(self, pk, key=False):
        if not self.order or len(pk) < 52:
            return pk
        if pk[-20:-16] != STAMP:
            self.last_clock = -1
            return pk
        c = struct.unpack_from('<I', pk, len(pk) - 16)[0]
        if self.last_clock >= 0 and not key and 0 < ((self.last_clock - c) & 0xffffffff) < STALE_MS:
            up = (c - self.stale_c) & 0xffffffff
            self.stale_n = self.stale_n + 1 if self.stale_n > 0 and 0 < up < STALE_MS else 1
            self.stale_c = c
            if self.stale_n < ROLLBACK_RUN:
                self.n_stale += 1
                return None
        self.stale_n = 0           # (ROLLBACK_RUN of them: the game's clock went back, taken)
        self.last_clock = c
        return pk

    def waiting_decor(self):           # True: ask the host for the decor again ('R')
        return self.seen_any and not self.decor_ok

    def feed(self, msg):
        tag = msg[:3]
        if tag == b'VDP':
            pid, k, n = struct.unpack_from('<HBB', msg, 3)
            if self.order:             # (each delta's parts apart, the last PART_KEEP)
                if pid not in self.parts_by:
                    self.parts_by[pid] = {}
                    self.part_ids.append(pid)
                    while len(self.part_ids) > PART_KEEP:
                        gone = self.part_ids.pop(0)
                        if self.parts_by.pop(gone, None) is not None:
                            self.n_parts_lost += 1
                got = self.parts_by[pid]
            else:
                if pid != self.part_id:    # a new delta: the parts of the last one are dropped
                    self.part_id, self.parts = pid, {}
                got = self.parts
            got[k] = msg[7:]
            if len(got) < n:
                return None
            msg = b'VDL' + b''.join(got.get(j, b'') for j in range(n))
            if self.order:
                self.parts_by.pop(pid, None)
                self.part_ids.remove(pid)
            else:
                self.parts = {}
            tag = b'VDL'
        b = zlib.decompress(msg[3:])
        self.seen_any = True
        if tag == b'VDC':
            seq, reset = struct.unpack_from('<IB', b)
            if not reset and not (self.decor_ok and seq == self.decor_seq + 1):
                self.decor_ok = False  # one missed (joined late): wait for a full table
                return None
            if reset:
                self.decor = {}
            o = self._records(b, 5, self.decor, d_ent)
            for i in self._gone(b, o)[0]:
                self.decor.pop(i, None)
            self.decor_seq, self.decor_ok = seq, True
            return None
        if tag == b'VKF':
            seq, dseq = struct.unpack_from('<HI', b)
            if dseq != self.decor_seq:
                self.decor_ok = False
            cam, ents, joints = b[6:38], {}, {}
            o = self._records(b, 38, ents, d_ent)
            o = self._records(b, o, joints, d_joint)
            self.kf = (seq, ents, joints, dseq)
            if not self.decor_ok:
                return None
            kv = self._given(build(cam, {**self.decor, **ents}, joints, b[o:]), True)   # (made after every delta before it)
            if self.order and self.held_seq == seq and self.held_msg is not None:
                hm, self.held_msg, self.held_seq = self.held_msg, None, -1
                dv = self.feed(hm)           # (its delta that came first, newer: given in its place)
                if dv is not None:
                    self.n_held += 1
                    return dv
            elif self.held_msg is not None:
                self.n_early += 1            # (one of another keyframe: never comes now)
                self.held_msg, self.held_seq = None, -1
            return kv
        if tag == b'VDL':
            seq = struct.unpack_from('<H', b)[0]
            if self.order and self.kf is not None and seq == (self.kf[0] + 1) & 0xffff:
                self.held_msg, self.held_seq = msg, seq   # (made against the next keyframe, not here yet; newer)
                return None
            if self.kf is None or self.kf[0] != seq or not self.decor_ok or self.kf[3] != self.decor_seq:
                return None            # (a delta of a keyframe made with another decor: the decor came between)
            cam, ents, joints = b[2:34], dict(self.kf[1]), dict(self.kf[2])
            o = self._records(b, 34, ents, d_ent)
            gone, o = self._gone(b, o)
            for i in gone:
                ents.pop(i, None)
            o = self._records(b, o, joints, d_joint)
            gone, o = self._gone(b, o)
            for i in gone:
                joints.pop(i, None)
            return self._given(build(cam, {**self.decor, **ents}, joints, b[o:]))
        return None

    @staticmethod
    def _records(b, o, into, dec):
        n = struct.unpack_from('<H', b, o)[0]
        o += 2
        for _ in range(n):
            i, r, o = dec(b, o)
            into[i] = r
        return o

    @staticmethod
    def _gone(b, o):
        n = struct.unpack_from('<H', b, o)[0]
        return struct.unpack_from('<%dH' % n, b, o + 2), o + 2 + 2 * n

# Online co-op (coop_guest.py, --guest-remote): three of the bridge's packets about the picture made small enough for
# Steam, for a guest on another PC. His coop_net.gd (scripts/coop_fx_relay.gd) turns them back into the bridge's own
# packets for his viewer, which draws them as the host's window does. A guest on the same PC gets the bridge's
# packets as they are (coop_guest.py); an older guest drops these tags (coop_net.gd reads only the tags it knows).
#   ANM  the animated effects' frames ('ANIM', live_bridge.py animations): u16 n, then per effect u16 entity, u8 the
#        frame the game shows. Unreliable, with his views: when it changes, at most ANM_HZ a second (the game's
#        effects turn a frame every 67-100 ms), again every ANM_AGAIN s; an empty one with TAIL views at their end.
#   BLT  the SIR's lightning ('BOLT', live_bridge.py eclairs: 25 bytes a line; a shot's six of them grow over a few
#        of the game's pictures, then fade, up to ~500 lines at once): u8 id (one a state of it), u8 part, u8 parts,
#        then zlib of: u16 n chains, per chain u8 colour, u8 points, the first point 3 i32 (16.16, as the game holds its
#        nodes), each next point 3 i16 steps of 1/STEP unit from the one before (as rebuilt: no drift). The game's lines
#        run node to node along a chain: about 6 bytes a line instead of 25. Each part under one unreliable packet and
#        whole by itself: his side draws the parts of the newest state it has (a lost part: those lines missing for a
#        picture). With his views, when it changes, at most BLT_HZ a second; an empty one with TAIL views at its end.
#   TXL  the ground tiles as the game holds them ('TEXL', live_bridge.py tuiles_sol: its snow settling on them in
#        missions 17 and 30): u8 first tile, u8 count, u8 mode (0 the tiles, 1 XOR the ones sent before), zlib of
#        count x 4096 palette indices. Reliable (in order), at most TXL_HZ a second, only a pair the game changed since
#        the mission began (as first seen: his own files have those): whole the first time, then what changed; after
#        his 'R' (he joined or came back) whole again. Nothing at all in a mission without snow.
import operator, struct, zlib

ANM_HZ, ANM_AGAIN, TAIL = 20.0, 0.5, 3
ANM_MAX = 398                      # effects in one unreliable packet: (1200 - 5) / 3
STEP = 4096                        # BLT: a chain's steps, 1/4096 unit (+-8 units)
PACKET = 1200                      # Steam's biggest unreliable packet (coop_net.gd UNRELIABLE_MAX)
PART_RAW, PARTS_MAX = 1600, 16     # BLT: chains' bytes a part before zlib (split again if it still does not fit)
BLT_AGAIN = 0.15                   # an unchanged lightning sent again after that long (a part may have been lost)
BLT_HZ = 20.0                      # its states a second at most (the game makes one a picture; its end at once)
TXL_HZ = 10.0
WHOLE_HZ = 3.0                     # TXL: a pair sent whole (after his 'R': all of them, 3-4 KB each) at most this many a
                                   # second, what changed since first (10 a second it was 30 KB/s of the host's upload
                                   # for 4 s when he joined, on top of his cockpit and views: a queue on a slow link)
TILE = 4096
NEW_GROUND = 1024                  # bytes of a pair changed at once: another mission's ground, not snow (~60 a pass)


def anm(pk):
    """'ANIM' packet -> 'ANM' message"""
    n = min(struct.unpack_from('<H', pk, 4)[0], (len(pk) - 6) // 5, ANM_MAX)
    out = bytearray(b'ANM' + struct.pack('<H', n))
    for k in range(n):
        e, f = struct.unpack_from('<iB', pk, 6 + 5 * k)
        out += struct.pack('<HB', e & 0xFFFF, f)
    return bytes(out)


def anm_to_anim(msg):
    """'ANM' message -> 'ANIM' packet (tests; the guest's is scripts/coop_fx_relay.gd)"""
    n = struct.unpack_from('<H', msg, 3)[0]
    return b'ANIM' + struct.pack('<H', n) + b''.join(
        struct.pack('<iB', *struct.unpack_from('<HB', msg, 5 + 3 * k)) for k in range(n))


def chains(pk):
    """'BOLT' packet -> [[colour, [16.16 points]]]: its lines put back end to end"""
    n = min(struct.unpack_from('<H', pk, 4)[0], (len(pk) - 6) // 25)
    out = []
    for k in range(n):
        v = struct.unpack_from('<6fB', pk, 6 + 25 * k)
        a = tuple(round(c * 65536) for c in v[:3])
        b = tuple(round(c * 65536) for c in v[3:6])
        if out and out[-1][0] == v[6] and out[-1][1][-1] == a and len(out[-1][1]) < 255:
            out[-1][1].append(b)
        else:
            out.append([v[6], [a, b]])
    return out


def _chain(col, pts):
    """one chain's bytes: its first point, then steps from point to point (a line longer than a step can go: in
    steps along it); a chain of more than 255 points goes on as another"""
    u = 65536 // STEP
    out, at, steps, start = [], pts[0], [], pts[0]
    for p in pts[1:]:
        k = max(1, -(-max(abs(p[i] - at[i]) for i in range(3)) // (32000 * u)))   # (steps along a long line)
        a0 = at
        for j in range(1, k + 1):
            s = [round((a0[i] + (p[i] - a0[i]) * j // k - at[i]) / u) for i in range(3)]
            if len(steps) == 254:                      # (u8 points: the chain goes on as another)
                out.append(struct.pack('<BB3i', col, 255, *start) + b''.join(struct.pack('<3h', *d) for d in steps))
                start, steps = at, []
            steps.append(s)
            at = tuple(at[i] + s[i] * u for i in range(3))
    if steps:
        out.append(struct.pack('<BB3i', col, len(steps) + 1, *start) + b''.join(struct.pack('<3h', *d) for d in steps))
    return out


def _part(group):
    """a group of chains -> its zlib bodies, each under one packet with the 6 bytes before it (split if need be)"""
    z = zlib.compress(struct.pack('<H', len(group)) + b''.join(group), 6)
    if 6 + len(z) <= PACKET or len(group) < 2:
        return [z]
    return _part(group[:len(group) // 2]) + _part(group[len(group) // 2:])


def blt(pk, ident=0):
    """'BOLT' packet -> 'BLT' messages, each under PACKET bytes (an empty lightning: one empty message)"""
    groups, cur, size = [], [], 0
    for col, pts in chains(pk):
        for b in _chain(col, pts):
            if cur and size + len(b) > PART_RAW:
                groups.append(cur)
                cur, size = [], 0
            cur.append(b)
            size += len(b)
    groups.append(cur)
    zs = [z for g in groups for z in _part(g)][:PARTS_MAX]
    return [b'BLT' + bytes([ident & 0xFF, k, len(zs)]) + z for k, z in enumerate(zs)]


def blt_to_bolt(msgs):
    """'BLT' messages of one state -> 'BOLT' packet (tests; the guest's is scripts/coop_fx_relay.gd)"""
    lines = []
    for msg in msgs:
        d = zlib.decompress(msg[6:])
        n, o = struct.unpack_from('<H', d)[0], 2
        for _ in range(n):
            col, npt = struct.unpack_from('<BB', d, o)
            p = list(struct.unpack_from('<3i', d, o + 2))
            o += 14
            for _ in range(npt - 1):
                s = struct.unpack_from('<3h', d, o)
                o += 6
                q = [p[i] + s[i] * (65536 // STEP) for i in range(3)]
                lines.append(struct.pack('<6fB', *(v / 65536 for v in p + q), col))
                p = q
    return b'BOLT' + struct.pack('<H', len(lines)) + b''.join(lines)


def xor(a, b):
    return (int.from_bytes(a, 'little') ^ int.from_bytes(b, 'little')).to_bytes(len(a), 'little')


class FxRelay:
    """the host's side: fed the bridge's packets as they come, asked for what goes with each view and the tiles due"""

    def __init__(self):
        self.anim, self.anim_sent, self.anim_t, self.anim_tail = None, None, 0.0, 0
        self.bolt, self.bolt_tail, self.bolt_sent, self.bolt_t, self.bolt_id = None, 0, None, 0.0, 0
        self.tiles, self.tiles_due, self.tiles_t = {}, {}, 0.0   # first tile -> its pair as sent / waiting
        self.whole_t = -1.0                                      # (the last pair sent whole: WHOLE_HZ)
        self.base, self.seen = {}, {}                            # first tile -> its pair as the mission began / last
        self.sent, self.sent_t = {}, 0.0                         # tag -> bytes since sent_t (the bridge's log)

    def anims(self, pk):
        self.anim = pk

    def bolts(self, pk):
        self.bolt = pk

    def texl(self, pk):
        """a 'TEXL' pair from the bridge: to send once it differs from the mission's first and from what he has"""
        if len(pk) <= 6 or pk[5] != 2:
            return
        try:
            px = zlib.decompress(pk[6:])
        except zlib.error:
            return
        first = pk[4]
        if len(px) != 2 * TILE:
            return
        seen = self.seen.get(first)
        self.seen[first] = px
        if seen is None or sum(map(operator.ne, px, seen)) > NEW_GROUND:   # (first seen, another mission's ground)
            self.base[first] = px
            self.tiles.pop(first, None)
            self.tiles_due.pop(first, None)
            return
        if px != self.base[first] and self.tiles.get(first) != px:
            self.tiles_due[first] = px

    def resync(self):
        """his 'R' (he joined, came back, or lacks the decor): each pair whole again"""
        self.tiles.clear()

    def with_view(self, now):
        """the messages to send with a view now"""
        out = []
        if self.anim is not None:
            if struct.unpack_from('<H', self.anim, 4)[0] if len(self.anim) >= 6 else 0:
                self.anim_tail = TAIL
                if now - self.anim_t >= 1 / ANM_HZ - 0.005:
                    m = anm(self.anim)
                    if m != self.anim_sent or now - self.anim_t >= ANM_AGAIN:
                        self.anim_sent, self.anim_t = m, now
                        out.append(m)
            elif self.anim_tail > 0:
                self.anim_tail -= 1
                self.anim_sent, self.anim_t = b'ANM\0\0', now
                out.append(self.anim_sent)
        if self.bolt is not None:
            lit = struct.unpack_from('<H', self.bolt, 4)[0] if len(self.bolt) >= 6 else 0
            if lit or self.bolt_tail > 0:
                if lit:
                    self.bolt_tail = TAIL
                else:
                    self.bolt_tail -= 1
                if not lit or (now - self.bolt_t >= 1 / BLT_HZ - 0.005 and
                               (self.bolt != self.bolt_sent or now - self.bolt_t >= BLT_AGAIN)):
                    self.bolt_id = (self.bolt_id + 1) & 0xFF
                    self.bolt_sent, self.bolt_t = self.bolt, now
                    out += blt(self.bolt, self.bolt_id)
        return self.count(out)

    def tiles_now(self, now):
        """the tile pair to send now (reliable), in the order they changed, at most TXL_HZ a second; one he has: what
        changed (small), first; one sent whole at most WHOLE_HZ a second"""
        if not self.tiles_due or now - self.tiles_t < 1 / TXL_HZ:
            return []
        first = next((f for f in self.tiles_due if f in self.tiles), None)
        if first is None:
            if now - self.whole_t < 1 / WHOLE_HZ:
                return []
            first = next(iter(self.tiles_due))
            self.whole_t = now
        px = self.tiles_due.pop(first)
        old = self.tiles.get(first)
        self.tiles[first], self.tiles_t = px, now
        body = px if old is None else xor(px, old)
        return self.count([b'TXL' + bytes([first, 2, 0 if old is None else 1]) + zlib.compress(body, 6)])

    def count(self, msgs):
        for m in msgs:
            self.sent[m[:3]] = self.sent.get(m[:3], 0) + len(m)
        return msgs

    def report(self, now, every=60.0):
        """'ANM 1.2 KB/s, ...' over the last `every` s, then counted again (None: not due, or nothing sent)"""
        if not self.sent_t:
            self.sent_t = now
        if now - self.sent_t < every:
            return None
        dt, s = now - self.sent_t, self.sent
        self.sent, self.sent_t = {}, now
        if not s:
            return None
        return ', '.join('%s %.2f KB/s' % (k.decode(), v / dt / 1024) for k, v in sorted(s.items()))


if __name__ == '__main__':                            # python live/coop_fx_relay.py: round trips of the three messages
    import random
    rng = random.Random(5)
    fails = []
    for n in (0, 1, 37, 300):
        pk = b'ANIM' + struct.pack('<H', n) + b''.join(struct.pack('<iB', rng.randrange(300), rng.randrange(18)) for _ in range(n))
        if anm_to_anim(anm(pk)) != pk or len(anm(pk)) > PACKET:
            fails.append('ANIM %d' % n)
    worst, sizes, parts = 0.0, [], []
    for shot in range(200):
        lines, pts = [], []
        for c in range(rng.randrange(1, 13)):          # a SIR shot: chains of nodes, now and then a long stretch
            p = [rng.uniform(5, 500), rng.uniform(5, 500), rng.uniform(0, 40)]
            for k in range(rng.randrange(2, 80)):
                q = [p[i] + rng.uniform(-0.6, 0.6) * (30 if rng.random() < 0.03 else 1) for i in range(3)]
                lines.append((p, q, 0x2C + c))
                p = q
        pk = b'BOLT' + struct.pack('<H', len(lines)) + b''.join(struct.pack('<6fB', *a, *b, col) for a, b, col in lines)
        ms = blt(pk, shot)
        sizes += [len(m) for m in ms]
        parts.append(len(ms))
        if any(len(m) > PACKET for m in ms) or any(m[3:6] != bytes([shot & 0xFF, k, len(ms)]) for k, m in enumerate(ms)):
            fails.append('BLT parts %s' % [len(m) for m in ms])
        back = blt_to_bolt(ms)
        n = struct.unpack_from('<H', back, 4)[0]
        got = [struct.unpack_from('<6fB', back, 6 + 25 * k) for k in range(n)]
        if n < len(lines):
            fails.append('BLT lines %d < %d' % (n, len(lines)))
        # every line of the shot drawn: its two ends among the decoded points
        ends = [g[:3] for g in got] + [g[3:6] for g in got]
        for a, b, col in lines:
            for e in (a, b):
                d = min(max(abs(e[i] - x[i]) for i in range(3)) for x in ends)
                worst = max(worst, d)
    if blt(b'BOLT\0\0', 7) != [b'BLT' + bytes([7, 0, 1]) + zlib.compress(b'\0\0', 6)]:
        fails.append('BLT empty')
    if worst > 1.5 / STEP + 1e-4:
        fails.append('BLT ends off by %.6f' % worst)
    # the tiles: snow on a pair, more snow, his 'R', another mission's ground; his side rebuilt as coop_fx_relay.gd does
    r, his = FxRelay(), {}

    def feed(px, t):
        r.texl(b'TEXL' + bytes([10, 2]) + zlib.compress(px, 6))
        for m in r.tiles_now(t):
            body = zlib.decompress(m[6:])
            his[m[3]] = body if m[5] == 0 else xor(body, his[m[3]])
    g0 = bytes(rng.randrange(64) for _ in range(2 * TILE))
    g1 = bytearray(g0)
    feed(g0, 1.0)
    ok = 10 not in his                                 # (as the mission began: his own files have it)
    for step in range(5):
        for _ in range(60):
            g1[rng.randrange(2 * TILE)] = 29 + rng.randrange(4)
        feed(bytes(g1), 2.0 + step)
        ok = ok and his.get(10) == bytes(g1)
    r.resync()
    his.clear()
    feed(bytes(g1), 9.0)
    ok = ok and his.get(10) == bytes(g1)
    g2 = bytes(rng.randrange(64) for _ in range(2 * TILE))
    feed(g2, 10.0)                                     # another mission: nothing sent until its snow
    ok = ok and his.get(10) == bytes(g1)
    if not ok:
        fails.append('TXL')
    print('ANM ok, BLT 200 shots: %d-%d bytes a message, 1-%d messages a shot (ends within %.5f unit), TXL %s%s' % (
        min(sizes), max(sizes), max(parts), worst, 'ok' if ok else 'WRONG', ('; FAILS: %s' % fails) if fails else ''))
    raise SystemExit(1 if fails else 0)

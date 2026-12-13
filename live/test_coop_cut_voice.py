# Offline check of coop_guest.py's cut_own_line (no game, no port): the AI radio line of the squad suit a co-op guest
# drives is ended on the host's speakers through its driver sample only (position at its end, once a line), and
# nothing is written for another suit's line, a sound that is not speech, a sample not playing or out of bounds, a
# sample that would loop, nor with TN_COOP_CUT_OWN_VOICE=0. With TN_COOP_MUTE_OWN_SUIT=0 (sounds): still cut, still
# sent to his window, kept going there to its end; both off: nothing written.
# python live/test_coop_cut_voice.py
import os, struct, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_cut_voice')
import coop_guest as cg
import subtitles as st
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

PILOTS, SLOTS = 0x391E50, 0x442920
SAMPLE0 = 0x200000                                       # the driver's samples, 0x100 bytes each here


class Mem:
    def __init__(self):
        self.m = bytearray(0x500000)
        self.writes = []

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.writes.append((a, bytes(b)))
        self.m[a:a + len(b)] = b

    def put(self, a, b):                                 # (the test's own setting: not counted as the bridge's)
        self.m[a:a + len(b)] = b


def setup(sound=st.SOUND0 + 275 * 5 + 93, status=4, length=40000, pos=5000, loops=1):
    """Sara (pilot 6, entity 26, talker slot 1) says sound on channel 5 (driver sample 3); squadmate 2 (entity 27,
    slot 2) a line on channel 9 (sample 7). The guest drives entity 26."""
    g = Mem()
    for k, ent, pilot, slot, ch, drv, snd in ((1, 26, 6, 1, 5, 3, sound), (2, 27, 3, 2, 9, 7, st.SOUND0 + 275 * 2 + 183)):
        r = PILOTS + 0x32 * k
        g.put(r, b'\x01')
        g.put(r + 2, struct.pack('<H', ent))
        g.put(r + 6, bytes([pilot, slot]))
        g.put(SLOTS + st.SLOT * slot, bytes([pilot]) + struct.pack('<i', ch))
        v = cg.VOICES + cg.VOICE_N * ch
        g.put(v, struct.pack('<b', drv))
        g.put(v + 0x18, struct.pack('<H', snd))
        p = SAMPLE0 + 0x100 * drv
        g.put(cg.SAMPLES + 4 * drv, struct.pack('<i', p))
        for o, val in ((4, status), (0x10, length), (0x18, pos), (0x30, loops)):
            g.put(p + o, struct.pack('<i', val))
    s = st.Subtitles.__new__(st.Subtitles)
    s.g, s.french, s.log = g, False, lambda *a: None
    s.pilots, s.slots, s.channels, s.ok, s.lengths, s.said, s.n = PILOTS, SLOTS, cg.VOICES, True, {}, {}, 0
    gu = cg.Guest.__new__(cg.Guest)
    gu.g, gu.gid, gu.talkers, gu.line_cut, gu.private_said = g, 26, s, None, set()
    return g, gu


class Sock:
    def __init__(self):
        self.pk = []

    def sendto(self, pk, to):
        self.pk.append(pk)


class Stub:                                              # (his own sounds, the world's, his voice: none here)
    def __getattr__(self, name):
        return lambda *a, **k: [] if name in ('packets', 'voices', 'tick') else None


def run_sounds(gu, g):
    """coop_guest.sounds() once on that memory, all else stubbed: the 'SND' packet's 'S' / 'E' / 'A' records"""
    g.put(cg.VOICE_MAX, bytes([16]))
    for k in range(16):                                  # (the free channels: no driver sample)
        v = cg.VOICES + cg.VOICE_N * k
        if g.read(v + 0x18, 2) == b'\0\0':
            g.put(v, b'\xff')
    gu.s = gu.s if hasattr(gu, 's') else Sock()
    for name, val in (('snd_piece', False), ('squad', []), ('master', 0x300000), ('nent', 300), ('voices', {}),
                      ('voice_said', {}), ('raw_voices', {}), ('looped', None), ('voices_t', 0.0), ('remote', False),
                      ('state', cg.OK), ('step_ground', 0), ('line_kept', {}), ('world_snd', Stub()),
                      ('own_snd', Stub()), ('tgt', Stub()), ('voice', Stub())):
        if not hasattr(gu, name):
            setattr(gu, name, val)
    gu.suit = lambda e: 0x310000
    gu.own_steps = lambda me: []
    gu.voices_t = 0.0                                    # (the 'A' list each time)
    gu.s.pk.clear()
    gu.sounds(0)
    rec = {'S': [], 'E': [], 'A': None}
    for pk in gu.s.pk:
        p, n = 5, pk[4]
        for _ in range(n):
            if pk[p] == 0x45:
                rec['E'].append(pk[p + 1])
                p += 2
            elif pk[p] == 0x41:
                rec['A'] = {pk[p + 2 + 3 * i]: struct.unpack_from('<H', pk, p + 3 + 3 * i)[0] for i in range(pk[p + 1])}
                p += 2 + 3 * pk[p + 1]
            else:
                rec['S'].append(struct.unpack_from('<BH', pk, p + 1))
                p += 21
    return rec


def pos_of(g, drv):
    return struct.unpack('<i', g.read(SAMPLE0 + 0x100 * drv + 0x18, 4))[0]


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(('ok   ' if ok else 'FAIL ') + what)
        fails += 0 if ok else 1

    line = st.SOUND0 + 275 * 5 + 93
    g, gu = setup()
    gu.cut_own_line(5, line)
    check(g.writes == [(SAMPLE0 + 0x300 + 0x18, struct.pack('<i', 40000 - 1024))],
          "his suit's line: its sample's position put at its end, nothing else written (%s)" % g.writes)
    g.put(SAMPLE0 + 0x300 + 0x18, struct.pack('<i', 6000))   # (as if it were still playing)
    gu.cut_own_line(5, line)
    check(len(g.writes) == 1, 'the same line again next tick: not cut twice')
    gu.line_cut = None                                    # (a new line: the bridge forgets the last once he is silent)
    gu.cut_own_line(5, line)
    check(len(g.writes) == 2, 'a new line on that channel: cut again')

    g, gu = setup()
    gu.cut_own_line(9, st.SOUND0 + 275 * 2 + 183)
    check(not g.writes and pos_of(g, 7) == 5000, "another squadmate's line: nothing written")
    gu.gid = 0
    gu.cut_own_line(5, line)
    check(not g.writes, 'he drives no suit (left): nothing written')
    snd = st.SOUND0 + 275 * 2 + 183                      # (squadmate 2's voice on Sara's channel: the game gave it on)
    g, gu = setup(sound=snd)
    gu.cut_own_line(5, snd)
    check(not g.writes, "a line in another pilot's voice on her channel: nothing written")

    for pilot in (3, 1, 9, 0x12, 0x18, 0x20):            # (he drives squadmate 2, whoever its pilot: every voice)
        snd = st.SOUND0 + 275 * (st.voice(pilot) - 1) + 183
        g, gu = setup()
        g.put(PILOTS + 0x32 * 2 + 6, bytes([pilot]))
        g.put(SLOTS + st.SLOT * 2, bytes([pilot]))
        g.put(cg.VOICES + cg.VOICE_N * 9 + 0x18, struct.pack('<H', snd))
        gu.gid = 27
        gu.cut_own_line(9, snd)
        check(g.writes == [(SAMPLE0 + 0x700 + 0x18, struct.pack('<i', 40000 - 1024))],
              'he drives squadmate 2 (pilot 0x%02x, voice %d): its line cut (%s)' % (pilot, st.voice(pilot), g.writes))
        g.writes.clear()
        gu.cut_own_line(5, line)
        check(not g.writes, "  and Sara's line then left alone")

    g, gu = setup(sound=2046)
    gu.cut_own_line(5, 2046)
    check(not g.writes, 'not speech: nothing written')
    g, gu = setup()
    gu.cut_own_line(5, line + 1)
    check(not g.writes, 'the channel plays another sound than the one seen: nothing written')

    for what, kw in (('status 2 (done)', dict(status=2)), ('position 0 (starting)', dict(pos=0)),
                     ('position near its end', dict(pos=40000 - 2000)), ('position past its length', dict(pos=50000)),
                     ('a length too short', dict(length=1500, pos=100)), ('a negative position', dict(pos=-5)),
                     ('loops 0 (for ever)', dict(loops=0)), ('2 passes left', dict(loops=2))):
        g, gu = setup(**kw)
        gu.cut_own_line(5, line)
        check(not g.writes, '%s: nothing written' % what)

    g, gu = setup()
    g.put(cg.SAMPLES + 4 * 3, struct.pack('<i', 0))
    gu.cut_own_line(5, line)
    check(not g.writes, 'no sample pointer: nothing written')

    g, gu = setup()
    cg.CUT_OWN_VOICE = False
    try:
        gu.cut_own_line(5, line)
    finally:
        cg.CUT_OWN_VOICE = True
    check(not g.writes, 'switch off: nothing written')
    env = dict(os.environ, TN_COOP_CUT_OWN_VOICE='0')
    r = subprocess.run([sys.executable, '-c', 'import coop_guest as c; print(c.CUT_OWN_VOICE)'], cwd=HERE, env=env,
                       capture_output=True, text=True)
    check(r.stdout.strip().endswith('False'), 'TN_COOP_CUT_OWN_VOICE=0: the switch off (%s)' % r.stdout.strip()[-20:])

    # TN_COOP_MUTE_OWN_SUIT=0: the line is his to hear (sent to his window), still cut on the host's speakers
    mute0, cut0 = cg.MUTE_OWN_SUIT, cg.CUT_OWN_VOICE
    try:
        cg.MUTE_OWN_SUIT = False
        g, gu = setup()
        rec = run_sounds(gu, g)
        check(g.writes == [(SAMPLE0 + 0x300 + 0x18, struct.pack('<i', 40000 - 1024))],
              'MUTE_OWN_SUIT off: his suit\'s line still cut on the host (%s)' % g.writes)
        check((5, line) in rec['S'], 'MUTE_OWN_SUIT off: the line sent to his window (%s)' % rec['S'])
        check(5 in gu.line_kept, 'MUTE_OWN_SUIT off: kept for his window (%s)' % gu.line_kept)
        g.put(cg.VOICES + cg.VOICE_N * 5, b'\xff')      # (the game frees the channel once the cut sample ends)
        g.writes.clear()
        rec = run_sounds(gu, g)
        check(not rec['E'] and rec['A'] and rec['A'].get(5) == line and not g.writes,
              'channel freed on the host: no end sent, his window plays on (E %s, A %s)' % (rec['E'], rec['A']))
        gu.line_kept[5] = (line, 0.0)                    # (its time is up)
        rec = run_sounds(gu, g)
        check(rec['E'] == [5] and 5 not in gu.line_kept, 'then ended on his window (E %s)' % rec['E'])
        g, gu = setup()                                  # (he drives squadmate 2: Sara's line sent, not cut)
        gu.gid = 27
        rec = run_sounds(gu, g)
        check((9, st.SOUND0 + 275 * 2 + 183) in rec['S'] and (5, line) in rec['S'],
              'MUTE_OWN_SUIT off: his own and another squadmate\'s lines sent (%s)' % rec['S'])
        check(g.writes == [(SAMPLE0 + 0x700 + 0x18, struct.pack('<i', 40000 - 1024))] and list(gu.line_kept) == [9],
              '  only his own (squadmate 2) cut and kept (%s, %s)' % (gu.line_kept, g.writes))
        g, gu = setup()
        cg.CUT_OWN_VOICE = False
        rec = run_sounds(gu, g)
        check(not g.writes and (5, line) in rec['S'] and not gu.line_kept, 'both off: sent, nothing written, as before')
        cg.MUTE_OWN_SUIT, cg.CUT_OWN_VOICE = True, True
        g, gu = setup()
        rec = run_sounds(gu, g)
        check(len(g.writes) == 1 and (5, line) not in rec['S'] and not gu.line_kept,
              'MUTE_OWN_SUIT on: cut, not sent, not kept (%s)' % rec['S'])
    finally:
        cg.MUTE_OWN_SUIT, cg.CUT_OWN_VOICE = mute0, cut0
    print('%d failure(s)' % fails)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())

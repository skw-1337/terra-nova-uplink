# Offline check of subtitles.py for a co-op guest who drives a squadmate's suit (no game, no port): handle_of finds
# the channel of the clip that suit's talker slot plays, poll(mute=entity) makes no line for it (and ends one that was
# up) while the other squadmates' lines still come.
# python live/test_coop_mute.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_mute')
import subtitles as st
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

PILOTS, SLOTS, CHANNELS = 0x391E50, 0x442920, 0x370738


class Mem:
    def __init__(self):
        self.m = bytearray(0x500000)

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.m[a:a + len(b)] = b


def squadmate(g, k, ent, pilot, slot, handle, sound):
    r = PILOTS + 0x32 * k
    g.write(r, b'\x01')
    g.write(r + 2, struct.pack('<H', ent))
    g.write(r + 6, bytes([pilot, slot]))
    g.write(SLOTS + st.SLOT * slot, bytes([pilot]) + struct.pack('<i', handle))
    g.write(SLOTS + st.SLOT * slot + 6, struct.pack('<I', 1000 + k))
    g.write(CHANNELS + st.CHANNEL * handle + 0x18, struct.pack('<H', sound))


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        print(('ok   ' if ok else 'FAIL ') + what)
        fails += 0 if ok else 1

    g = Mem()
    s = st.Subtitles.__new__(st.Subtitles)
    s.g, s.french, s.log = g, False, lambda *a: None
    s.pilots, s.slots, s.channels, s.ok, s.lengths, s.said, s.n = PILOTS, SLOTS, CHANNELS, True, {}, {}, 0
    # Sara (pilot 6, entity 26) says "Enemy detected!" (clip 93) on channel 5; another squadmate (pilot 3, entity
    # 27) "All clear." (clip 183) on channel 9
    squadmate(g, 1, 26, 6, 1, 5, st.SOUND0 + 275 * 5 + 93)
    squadmate(g, 2, 27, 3, 2, 9, st.SOUND0 + 275 * 2 + 183)
    check(s.handle_of(26) == 5, "handle_of: the guest's suit's clip on channel %d" % s.handle_of(26))
    check(s.handle_of(27) == 9 and s.handle_of(30) == -1 and s.handle_of(0) == -1, 'handle_of: others, none')
    out = s.poll(10.0, True, mute=26)
    who = [pk[5] for pk in out]
    check(who == [2], 'his suit muted, the other squadmate still subtitled: %s' % who)
    s.said.clear()
    out = s.poll(20.0, True)
    check(sorted(pk[5] for pk in out) == [1, 2], 'no mute: both')
    out = s.poll(20.5, True, mute=26)
    ends = [pk for pk in out if pk[5] == 1]
    check(len(ends) == 1 and not ends[0][8] & 1, 'he takes the suit while its line is up: the line ended')
    print('%d failure(s)' % fails)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())

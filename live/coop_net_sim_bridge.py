# The host bridge's online side, simulated for live/test_coop_net.gd: a synthetic mission (test_coop_view.Mission,
# ~150 entities) encoded by coop_view.Encoder at 20 views a second and sent to the host window's coop_net.gd
# (127.0.0.1:47841), with a 'GHD' HUD packet every 0.5 s. 'R' on the control port (the test relays what coop_net.gd
# sends to the bridge's coop port): decor and keyframe again; 'VHZ' + u8: that many views a second at most (the
# host's link, coop_rate.gd, as coop_guest.py takes it); 'Q': stop. A lossless coop_view.Decoder follows every
# message: the views a guest may rebuild are written to --out as 'V <md5>' lines, the HUD packets as 'H <hex>'.
#   python live/coop_net_sim_bridge.py --out FILE [--seconds 60] [--view-port 47841] [--ctl 47851]
import hashlib, os, socket, struct, sys, time, zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import coop_view as cv
import coop_fx_relay as fxr
from test_coop_view import Mission


def fx_samples():
    """'F' on the control port: the effects' frames, a lightning and snow on two ground tiles as the bridge has them,
    through coop_fx_relay.py as coop_guest.py sends them online; with each message what the guest's viewer must get
    (written 'F' + the packet in hex; for tiles 'T' first, count, md5 of the tiles)"""
    r, out = fxr.FxRelay(), []
    live = lambda m: 'F ' + (fxr.anm_to_anim(m) if m[:3] == b'ANM' else fxr.blt_to_bolt([m])).hex()
    r.anims(b'ANIM' + struct.pack('<H', 3) + b''.join(struct.pack('<iB', e, f) for e, f in ((17, 2), (140, 0), (299, 11))))
    pts = [(250.0 + 0.11 * k, 260.0 - 0.07 * k, 3.0 + 0.02 * k) for k in range(12)]
    lines = [struct.pack('<6fB', *pts[k], *pts[k + 1], 0x3B) for k in range(11)]
    lines.append(struct.pack('<6fB', 250.0, 260.0, 3.0, 262.5, 255.25, 4.0, 0x2C))   # (longer than a step: in two)
    r.bolts(b'BOLT' + struct.pack('<H', len(lines)) + b''.join(lines))
    for m in r.with_view(10.0):
        out.append((m, live(m)))
    ground = bytes((i * 7 + i // 64) & 0x3F for i in range(2 * fxr.TILE))
    snow = bytearray(ground)
    for i in range(0, 2 * fxr.TILE, 97):
        snow[i] = 29 + i % 4
    for t, px in ((11.0, ground), (12.0, bytes(snow))):
        r.texl(b'TEXL' + bytes([6, 2]) + zlib.compress(px, 6))       # (the first: as the mission began, not sent)
        for m in r.tiles_now(t):
            out.append((m, 'T 6 2 %s' % hashlib.md5(px).hexdigest()))
    for i in range(1, 2 * fxr.TILE, 89):
        snow[i] = 30
    r.texl(b'TEXL' + bytes([6, 2]) + zlib.compress(bytes(snow), 6))
    for m in r.tiles_now(13.0):                                          # (what changed: XOR the last sent)
        out.append((m, 'T 6 2 %s' % hashlib.md5(bytes(snow)).hexdigest()))
    r.bolts(b'BOLT\0\0')
    r.anims(b'ANIM\0\0')
    for m in r.with_view(13.1):                                          # (their ends)
        out.append((m, live(m)))
    # a lightning of a whole SIR shot (~500 lines): in parts, each whole by itself; his viewer gets them all
    big = []
    for c in range(30):
        p = (300.0 + c, 200.0 - 0.5 * c, 10.0)
        for k in range(17):
            q = (p[0] + 0.21 + 0.01 * (k % 3), p[1] - 0.13 + 0.02 * (c % 5), p[2] + 0.05 * ((k * 7 + c) % 5 - 2))
            big.append(struct.pack('<6fB', *p, *q, 0x2C + c % 4))
            p = q
    r.bolts(b'BOLT' + struct.pack('<H', len(big)) + b''.join(big))
    ms = [m for m in r.with_view(13.5) if m[:3] == b'BLT']
    for k, m in enumerate(ms):
        out.append((m, ('B %d ' % len(ms) + fxr.blt_to_bolt(ms).hex()) if k == len(ms) - 1 else 'P'))
    r.bolts(b'BOLT\0\0')
    for m in r.with_view(13.6):
        out.append((m, live(m)))
    return out


def arg(name, default):
    return type(default)(sys.argv[sys.argv.index(name) + 1]) if name in sys.argv else default


OUT = arg('--out', '')
SECONDS = arg('--seconds', 60.0)
VIEW_PORT = arg('--view-port', 47841)
CTL = arg('--ctl', 47851)
HZ = 20

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
ctl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
ctl.bind(('127.0.0.1', CTL))
ctl.setblocking(False)
out = open(OUT, 'w') if OUT else sys.stdout
m = Mission(1, 70, 15, 10, 8, 3, 25)
me = m.suits[0]
enc, ref = cv.Encoder(), cv.Decoder()
t0 = time.time()
step, resyncs, msgs, hud_t, state = 0, 0, 0, 0.0, 0
cap, view_t = HZ, -1.0
while time.time() - t0 < SECONDS:
    quit_ = False
    while True:
        try:
            pk, _ = ctl.recvfrom(64)
        except (BlockingIOError, OSError):
            break
        if pk[:1] == b'R':
            enc.resync()
            resyncs += 1
        elif pk[:3] == b'VHZ' and len(pk) >= 4:
            cap = max(1, min(HZ, pk[3]))
        elif pk[:1] == b'Q':
            quit_ = True
        elif pk[:1] == b'F':
            for msg, want in fx_samples():
                s.sendto(msg, ('127.0.0.1', VIEW_PORT))
                out.write(want + '\n')
                out.flush()
                time.sleep(0.06)                             # (as with the views: in order through the jitter)
        elif pk[:1] == b'G':                                 # a lightning and effects whose ends never come (the
            for msg, _ in fx_samples()[:2]:                  # lightning's id newer than F's last, as one bridge's are)
                s.sendto(msg[:3] + bytes([100]) + msg[4:] if msg[:3] == b'BLT' else msg, ('127.0.0.1', VIEW_PORT))
    if quit_:
        break
    step += 1
    m.step(1 / 60)
    t = time.time() - t0
    if step % 3 == 0 and (cap >= HZ or t - view_t >= 1 / cap - 0.002):
        view_t = t
        for msg in enc.encode(m.view(me), t):
            s.sendto(msg, ('127.0.0.1', VIEW_PORT))
            msgs += 1
            v = ref.feed(msg)
            if v is not None:
                out.write('V %s\n' % hashlib.md5(v).hexdigest())
        if t - hud_t >= 0.5:
            hud_t, state = t, state + 1
            pk = b'GHD' + struct.pack('<BhhH', state & 3, 1000 - state, 1100, me)
            if state % 2:                                     # as the real one, whole: his squad, weapon and map marks,
                pk += struct.pack('<BBH', 0, 11, state * 911 & 0xFFFF) + bytes(38) + bytes([2]) + bytes(8) + bytes(30)   # the weapon box's
                pk += b'M' + struct.pack('<BBHB', 1, 5, 14, 3) + bytes(i * 7 & 255 for i in range(512)) + \
                    bytes([0, 0x44, 4]) + struct.pack('<2H', 6400 + state, 20000) + bytes([4, 0x9C, 4]) + \
                    struct.pack('<2H', 7000, 21000) + bytes([8, 0, 4]) + struct.pack('<2H', 7100, 21100)   # colour tables (about 650 bytes)
            s.sendto(pk, ('127.0.0.1', VIEW_PORT))
            out.write('H %s\n' % pk.hex())
            snd = b'SND' + bytes([101, 2]) + b'S' + struct.pack('<BHBBBH3f', state % 16, 2046, 2, 0, 90, me, 0, 0, 0) + \
                b'E' + bytes([(state + 15) % 16])              # the game's sounds (coop_guest.py sounds)
            s.sendto(snd, ('127.0.0.1', VIEW_PORT))
            out.write('H %s\n' % snd.hex())
        out.flush()
    time.sleep(max(0.0, t0 + step / 60 - time.time()))
out.write('END messages %d resyncs %d\n' % (msgs, resyncs))
out.close()

# The demo player: a demo watched as a film, with no game running.
#
# While a demo is recorded or played, the bridge keeps everything it tells Uplink (TN_TAPE: each packet with its time).
# That is the world's state picture by picture, not the player's keys: played back to an Uplink alone it can be paused,
# wound back, slowed down or sped up, which the game's own playback (keys fed to the game again) cannot do.
#
#   python demo_tape.py pack --raw FILE --out DEMODIR\tape.gz      the bridge's raw tape, cut to the mission and packed
#   python demo_tape.py finish --dir CLIPDIR                       a clip (Uplink's Record key): its tape.raw packed
#   python demo_tape.py play --tape DEMODIR\tape.gz --res 1280x720|native
#   python demo_tape.py slim --tape IN --out OUT                   a film made for the benchmark only (slim)
#
# play opens Uplink (as the bridge does, without the controls) and feeds it. Uplink's bar (scripts/demo_player.gd) sends
# its orders here (port 47826): 'TPAU' + 0/1, 'TSEK' + seconds (float), 'TSPD' + speed (float); this says where it is
# ('TAPE' + position, length (floats), paused (byte), speed (float)) ten times a second.
# A jump: Uplink is given again the last packet of each kind that comes all the time (the state, the particles, the
# HUD...), so the picture is whole at once; what comes once (the mission's name) is not sent twice.
import bisect
import gzip
import lzma
import os
import socket
import struct
import subprocess
import sys
import time
import zlib

UPLINK, ORDERS = ('127.0.0.1', 47821), ('127.0.0.1', 47826)
OFTEN = 20                                   # a kind of packet seen this many times comes "all the time"
PASSING = (b'BEAM', b'DEMO')                 # shots, the recorder's badge: never given again


def kind(port, pk):
    if port != UPLINK[1]:                                  # the HUD's channel: three letters (MOD, MIS, SCR, CUR...)
        return b'h' + pk[:3]
    t = pk[:4]
    if len(t) == 4 and all(65 <= c <= 90 or 48 <= c <= 57 for c in t):
        return t
    return b'raw<' if len(pk) < 200 else b'raw>'           # (the state itself has no name: floats first)


XZ = b'\xfd7zXZ\x00'                          # a packed film is gzip, or xz (the benchmark's, slim): told by its first bytes


def read(path, packed):
    if packed:
        with open(path, 'rb') as f:
            xz = f.read(6) == XZ
    d = ((lzma.open if xz else gzip.open)(path, 'rb') if packed else open(path, 'rb')).read()
    out, o = [], 0
    while o + 14 <= len(d):
        t, port, n = struct.unpack_from('<dHI', d, o)
        if o + 14 + n > len(d):
            break
        out.append((t, port, d[o + 14:o + 14 + n])); o += 14 + n
    return out


def pack(raw, out):
    """Cut to the mission (the menus before it are dropped, but for what came once: the mission's name...) and packed."""
    pk = read(raw, False)
    if not pk:
        raise SystemExit('ERROR: the tape is empty.')
    demo = next((t for t, port, p in pk if port == UPLINK[1] and p[:4] == b'DEMO' and len(p) == 9 and p[4]), None)
    start = demo - 1.0 if demo is not None else pk[0][0]   # (a clip: from its first packets, what it starts from)
    count, size = {}, {}
    for t, port, p in pk:
        k = kind(port, p); count[k] = count.get(k, 0) + 1; size[k] = size.get(k, 0) + len(p)
    once = lambda port, p: count[kind(port, p)] < OFTEN and kind(port, p) not in PASSING and not kind(port, p).startswith(b'raw')
    keep = [(max(t, start), port, p) for t, port, p in pk if t >= start or once(port, p)]
    last = {}                                             # before the mission: the last of what comes all the time on
    for t, port, p in pk:                                 # the HUD's channel (the screen's mode, the mission's name)
        if t < start and port != UPLINK[1] and not once(port, p) and kind(port, p) != b'hSCR': last[kind(port, p)] = (start, port, p)
    keep = sorted(list(last.values()) + keep, key=lambda x: x[0])
    # the HUD's pictures (HCM + PAL + HUZ, one number for the three, each whole): ten a second are enough for a film
    # (they are most of the tape's weight, already packed)
    kept_n, last_t, thin = set(), -1.0, []
    for t, port, p in keep:
        if port != UPLINK[1] and p[:3] in (b'HCM', b'PAL', b'HUZ') and len(p) >= 7:
            n = p[3:7]
            if n not in kept_n:
                if t - last_t < 0.1: continue
                kept_n.add(n); last_t = t
        thin.append((t, port, p))
    keep = thin
    with gzip.open(out + '.tmp', 'wb', compresslevel=6) as f:
        for t, port, p in keep:
            f.write(struct.pack('<dHI', t - start, port, len(p))); f.write(p)
    os.replace(out + '.tmp', out)
    print('tape: %d packets, %.1f s, %.1f MB' % (len(keep), keep[-1][0] - start, os.path.getsize(out) / 1e6))
    print('kinds:', ', '.join('%s %d (%d KB)' % (k.decode('latin-1'), n, size[k] // 1000) for k, n in sorted(count.items(), key=lambda x: -size[x[0]])[:16]))
    return keep[-1][0] - start


def finish_clip(d):
    """A clip's folder (the bridge's clip key): its tape.raw packed into tape.gz, its demo.json told the length and the
    size, the raw tape removed. Also the launcher's, for a clip Uplink's Quit or STOP cut before it was packed."""
    import json
    raw, gz, js = (os.path.join(d, n) for n in ('tape.raw', 'tape.gz', 'demo.json'))
    secs = pack(raw, gz)
    try: info = json.load(open(js, encoding='utf-8'))
    except (OSError, ValueError): info = {'name': os.path.basename(d), 'mission': 0, 'kind': 'clip'}
    info['seconds'] = round(secs, 1)
    info['bytes'] = os.path.getsize(gz)
    json.dump(info, open(js, 'w', encoding='utf-8'), indent=1)
    os.remove(raw)
    return info


def slim(src, out):
    """A film for the benchmark only (play --bench: the cockpit and the HUD hidden, the camera flown): what it never shows
    taken out, packed tighter (xz). The HUD's pictures ('HUZ': the game's cockpit screen) become blank ones under their
    own numbers (Uplink still counts them: its start and the game's colours wait for one), the cursor's ('CUR') go, and
    the ground tiles ('TEXL') go when none ever changes (no snow: the planet's own, which Uplink reads from the game).
    Never for a film that is watched: its cockpit would be empty."""
    pk = read(src, True)
    seen = {}
    for t, port, p in pk:
        if port == UPLINK[1] and p[:4] == b'TEXL' and len(p) > 6:
            px = zlib.decompress(p[6:])
            for k in range(p[5]):
                seen.setdefault(p[4] + k, set()).add(px[k * 4096:k * 4096 + 4096])
    snow = any(len(v) > 1 for v in seen.values())
    blank = zlib.compress(bytes(320 * 400 * 2), 9)
    keep, gone = [], {}
    for t, port, p in pk:
        k = kind(port, p)
        if k == b'hCUR' or (k == b'TEXL' and not snow):
            gone[k] = gone.get(k, 0) + 1
            continue
        if k == b'hHUZ' and len(p) >= 7:
            p = p[:7] + blank
        keep.append((t, port, p))
    with lzma.open(out + '.tmp', 'wb', preset=9 | lzma.PRESET_EXTREME) as f:
        for t, port, p in keep:
            f.write(struct.pack('<dHI', t, port, len(p))); f.write(p)
    os.replace(out + '.tmp', out)
    print('slim: %d -> %d packets (%s taken out, %d HUD pictures blank), %.1f MB' % (len(pk), len(keep),
          ', '.join('%s %d' % (k.decode('latin-1'), n) for k, n in gone.items()) or 'none',
          sum(1 for x in keep if kind(x[1], x[2]) == b'hHUZ'), os.path.getsize(out) / 1e6))
    return keep


def fail(why):
    """the reason on stdout, the line the launcher shows (it reads 'ERROR: ' lines there only), exit 1"""
    print('ERROR: ' + why, flush=True)
    sys.exit(1)


def play(path, res, bench=False):
    # bench: the film as a benchmark (Uplink alone measures its frames, demo_bench.gd: no game). The film waits, paused
    # at its start, until Uplink says its map is loaded ('TGO'), so the measure never starts on a half-loaded Uplink
    try:
        rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); rx.bind(ORDERS); rx.setblocking(False)
    except OSError:
        fail('Another film is still open (close its Uplink window first).')
    damaged = 'The %s could not be read (a damaged file): Settings > Repair installs it again.' % ('benchmark\'s film' if bench else 'film')
    try:
        pk = read(path, True)
    except (OSError, EOFError, lzma.LZMAError, zlib.error):
        fail(damaged)
    if len(pk) < 10:
        fail(damaged if bench else 'this demo has no film (tape.gz).')   # (the benchmark's: there, packed, but no film in it)
    T = [x[0] for x in pk]; P = [x[2] for x in pk]; PORT = [x[1] for x in pk]; K = [kind(x[1], x[2]) for x in pk]
    length = T[-1]
    where = {}
    for i, k in enumerate(K):
        where.setdefault(k, []).append(i)
    often = [k for k, v in where.items() if len(v) >= OFTEN and k not in PASSING]
    godot = os.environ.get('GODOT', r'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe')
    vpath = os.environ.get('TN_VIEWER', os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    pos = ['--position', os.environ['TN_POS']] if 'TN_POS' in os.environ else []
    size = ['--', '--live', '--native'] if res == 'native' else ['--resolution', res] + pos + ['--', '--live']
    if bench:
        env = dict(os.environ, TN_BENCH_FILM='1')
        env.pop('TN_TAPE_PLAY', None)
        cam = os.path.join(os.path.dirname(os.path.abspath(path)), 'camera.json')   # the film's own camera track
        if os.path.exists(cam): env['TN_BENCH_CAM'] = cam
        else: env.pop('TN_BENCH_CAM', None)
    else:
        env = dict(os.environ, TN_TAPE_PLAY='1')
        for v in ('TN_DEMO', 'TN_BENCH'):
            env.pop(v, None)
    mis = [i for i in range(len(P)) if K[i] == b'hMIS' and len(P[i]) > 7]          # the mission's name: given at the start
    name = P[mis[0]][7:].split(bytes(1))[0].decode('ascii', 'ignore').upper() if mis else None
    viewer = subprocess.Popen([godot, '--path', vpath] + size + (['--mission', name] if name else []) + ['--hud'], env=env)
    print('demo player: Uplink pid %d, %.1f s of film' % (viewer.pid, length), flush=True)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    at, idx, paused, speed = 0.0, 0, bench, 1.0
    go_by = time.perf_counter() + 15.0                   # (bench: Uplink never said 'TGO': the film starts anyway)
    last = time.perf_counter(); told = 0.0; clock0 = time.perf_counter()

    def send(i):
        p = P[i]
        if bench and K[i] == b'hMOV': return             # (the drop film's name: no cutscene in a benchmark)
        if speed != 1.0 and p[:4] == b'GTIM' and len(p) >= 20:      # (another speed: the game's clock would not fit the
            p = p[:16] + struct.pack('<I', int((time.perf_counter() - clock0) * 1000) & 0xffffffff) + p[20:]   # arrival)
        try: s.sendto(p, ('127.0.0.1', PORT[i]))
        except OSError: pass

    def jump(to):
        nonlocal at, idx
        old = idx
        at = max(0.0, min(length, to)); idx = bisect.bisect_right(T, at)
        again = set()
        for k in often:                                  # the last of each kind that comes all the time
            j = bisect.bisect_left(where[k], idx) - 1
            if j >= 0: again.add(where[k][j])
        if idx > old:                                    # forward: what came once on the way
            again.update(i for i in range(old, idx) if K[i] not in often and K[i] not in PASSING)
        for i in sorted(again): send(i)

    if not bench: time.sleep(1.0)                        # (Uplink's window: the first packets are not lost)
    setup = [i for i in range(len(P)) if T[i] <= 0.01 and PORT[i] != UPLINK[1]]   # what the film starts from (the screen's
    setup_until = time.perf_counter() + 12.0                                       # mode, the mission): said again while
    setup_t = 0.0                                                                  # Uplink loads
    while viewer.poll() is None:
        now = time.perf_counter(); dt = now - last; last = now
        while True:
            try: o, _ = rx.recvfrom(64)
            except (BlockingIOError, OSError): break
            if bench:
                if o[:3] == b'TGO' and paused and idx == 0:
                    paused = False; last = now = time.perf_counter(); dt = 0.0
                    print('demo player: Uplink is ready, the film starts', flush=True)
                continue
            if o[:4] == b'TPAU' and len(o) >= 5: paused = bool(o[4])
            elif o[:4] == b'TSEK' and len(o) >= 8: jump(struct.unpack('<f', o[4:8])[0])
            elif o[:4] == b'TSPD' and len(o) >= 8: speed = max(0.1, min(8.0, struct.unpack('<f', o[4:8])[0]))
            elif o[:4] == b'TREL' and len(o) >= 8: jump(at + struct.unpack('<f', o[4:8])[0])
        if not paused:
            at = min(length, at + dt * speed)
            while idx < len(T) and T[idx] <= at:
                send(idx); idx += 1
            if at >= length: paused = True               # (the end: it waits there)
        if bench:
            if paused and idx == 0:
                if now > go_by:
                    paused = False; last = now
                    print('demo player: no word from Uplink, the film starts', flush=True)
                elif now - setup_t > 0.5:                # (while it waits: the mission's name only, never the film's
                    setup_t = now                        # first screen mode, which is a menu's)
                    for i in setup:
                        if K[i] == b'hMIS': send(i)
        elif now < setup_until and now - setup_t > 1.5:
            setup_t = now
            for i in setup:
                if K[i] in (b'hMIS', b'hMOD'): send(i)
        if now - told > 0.1:
            told = now
            try: s.sendto(b'TAPE' + struct.pack('<ffBf', at, length, 1 if paused else 0, speed), UPLINK)
            except OSError: pass
        time.sleep(0.002)
    print('demo player: closed', flush=True)


if __name__ == '__main__':
    a = sys.argv[1:]
    opt = lambda n, d=None: a[a.index(n) + 1] if n in a and a.index(n) + 1 < len(a) else d
    if a[:1] == ['pack']: pack(opt('--raw'), opt('--out'))
    elif a[:1] == ['finish']: print('clip: %r' % (finish_clip(opt('--dir')),))
    elif a[:1] == ['play']: play(opt('--tape'), opt('--res', '1280x720'), '--bench' in a)
    elif a[:1] == ['slim']: slim(opt('--tape'), opt('--out'))
    else: print(__doc__ or 'usage: demo_tape.py pack | finish | play | slim'); sys.exit(2)

# Demos: the game's own recorder, driven from outside.
#
# Terra Nova 1.09 reads two lines in TNOVA\TN.CFG that its setup program never writes (config reader at 0x2ACE40):
#   rec 1         the mission is recorded into TNOVA\TNOVAnnn.REC (first free number), from its first picture
#   play NAME     the mission is played back from TNOVA\NAME (12 characters at most): the game takes its keys, mouse,
#                 joystick and clock from the file where it would read them (flags 0x35C02C recording, 0x35C02D
#                 playing), ignores the player's, and hands the controls back when the file ends
# Replayed hidden on 07/12/2026 (mission 2, TN+ alone and with Uplink): the player ends within 0.01 unit of where the
# recording left him, and two playbacks agree within 0.3 unit for all 28 units of the mission.
#
# What a playback needs to be the same game: the same mission started from the same save (pilots, suits, weapons),
# and nothing written into the game's state from outside. So a demo is a folder:
#   demo.rec     the game's recording
#   start.res    the save the mission was started from (mission_play.py's, set on the mission)
#   demo.json    {"mission", "uplink", "seconds", "name", "made", ...}
#   DATA\        (optional) mission files the game does not have: a scenario's own mission, laid over the game's
# and the launcher starts the game on a DOSBox overlay (as the mission editor's "Play this mission"): TN.CFG, the
# recording and the save are the overlay's, the game's folder is never written.
#
#   python demo.py record --game DIR --overlay DIR                      before the game starts: TN.CFG says "rec 1"
#   python demo.py play   --game DIR --overlay DIR --demo DEMODIR       TN.CFG says "play", the recording laid in
#   python demo.py collect --overlay DIR --demos DIR --mission N [--name NAME] [--seconds S] [--uplink V]
#                                                                       after the game: the recording becomes a demo
#   python demo.py list --demos DIR
# Every failure is a DemoError whose text can be shown as it is.
import json
import os
import re
import shutil
import sys
import time

PLAY_NAME = 'TNOVA000.REC'                  # what the game calls its first recording: a playback is laid under it
REC_RE = re.compile(r'(?i)^TNOVA\d{3}\.REC$')
CFG_RE = re.compile(r'(?i)^\s*(rec|record|play)(\s|$)')
MAGIC = b'\xf8\x04\xf9'                     # a recording's first bytes (0x299F20)


class DemoError(Exception):
    pass


def _tnova(overlay):
    d = os.path.join(overlay, 'TNOVA')
    os.makedirs(d, exist_ok=True)
    return d


def _cfg(game, overlay, line):
    """The game's TN.CFG with our line, written in the overlay (the game's own is read, never written)."""
    src = os.path.join(game, 'TNOVA', 'TN.CFG')
    if not os.path.isfile(src):
        raise DemoError('TNOVA\\TN.CFG is not in the game folder.')
    lines = [l for l in open(src, encoding='latin-1').read().splitlines() if l.strip() and not CFG_RE.match(l)]
    with open(os.path.join(_tnova(overlay), 'TN.CFG'), 'w', encoding='latin-1', newline='\r\n') as f:
        f.write('\n'.join(lines + [line]) + '\n')


def _clear(tnova):
    for f in os.listdir(tnova):
        if REC_RE.match(f):
            os.remove(os.path.join(tnova, f))


def is_recording(path):
    try:
        with open(path, 'rb') as f:
            return f.read(3) == MAGIC and os.path.getsize(path) > 0xB8
    except OSError:
        return False


def prepare_record(game, overlay):
    """Before the game starts: the overlay's TN.CFG asks for a recording. A recording of the game's own folder with
    the same number would stop ours being number 000: the game numbers past the files it sees, so none is assumed."""
    t = _tnova(overlay)
    _clear(t)
    _cfg(game, overlay, 'rec 1')


def prepare_play(game, overlay, demo_dir):
    """Before the game starts: the demo's recording laid in the overlay and TN.CFG asking for it. Returns the demo's
    description (demo.json) with 'base': its save, and 'data': its own mission files' folder or None."""
    info = read(demo_dir)
    rec = os.path.join(demo_dir, 'demo.rec')
    if not is_recording(rec):
        raise DemoError('This demo has no recording (demo.rec).')
    t = _tnova(overlay)
    _clear(t)
    shutil.copyfile(rec, os.path.join(t, PLAY_NAME))
    data = os.path.join(demo_dir, 'DATA')
    if os.path.isdir(data):
        to = os.path.join(t, 'DATA')
        os.makedirs(to, exist_ok=True)
        for f in os.listdir(data):
            shutil.copyfile(os.path.join(data, f), os.path.join(to, f))
    _cfg(game, overlay, 'play ' + PLAY_NAME)
    return info


def read(demo_dir):
    p = os.path.join(demo_dir, 'demo.json')
    try:
        info = json.load(open(p, encoding='utf-8'))
    except (OSError, ValueError):
        raise DemoError('Not a demo: %s' % demo_dir)
    if not isinstance(info, dict) or not isinstance(info.get('mission'), int):
        raise DemoError('This demo does not say its mission.')
    info['dir'] = demo_dir
    info['base'] = os.path.join(demo_dir, 'start.res')
    info['data'] = os.path.join(demo_dir, 'DATA') if os.path.isdir(os.path.join(demo_dir, 'DATA')) else None
    if not os.path.isfile(info['base']):
        raise DemoError('This demo has no starting save (start.res).')
    return info


def _safe(name):
    name = re.sub(r'[^A-Za-z0-9 _.\-]', '', name or '').strip(' .')[:40]
    return name


def collect(overlay, demos, mission, name=None, seconds=None, uplink=None, extra=None):
    """After the game: the overlay's recording, with the save the mission was started from, becomes a demo folder.
    Returns its path. Nothing recorded (the mission was never entered): DemoError."""
    t = os.path.join(overlay, 'TNOVA')
    recs = sorted(f for f in (os.listdir(t) if os.path.isdir(t) else []) if REC_RE.match(f) and is_recording(os.path.join(t, f)))
    if not recs:
        raise DemoError('Nothing was recorded: the recording starts with the mission, and no mission was started.')
    # the save the mission was started from: the copy mission_play.py kept beside TNOVA (the player may have saved over
    # its slot), else the oldest save of the overlay (one made in the game during the recording is newer)
    start = os.path.join(overlay, 'UPLINK_START.RES')
    saves = sorted((f for f in os.listdir(t) if re.match(r'(?i)^SAVE\d\d\.RES$', f)), key=lambda f: os.path.getmtime(os.path.join(t, f)))
    if not os.path.isfile(start):
        if not saves:
            raise DemoError('The save the mission was started from was not found in the overlay.')
        start = os.path.join(t, saves[0])
    stamp = time.strftime('%Y-%m-%d %H.%M.%S')
    name = _safe(name) or 'Mission %02d  %s' % (mission, stamp)
    d = os.path.join(demos, name)
    n = 1
    while os.path.exists(d):
        n += 1
        d = os.path.join(demos, '%s (%d)' % (name, n))
    os.makedirs(d)
    # (the first: the mission chosen in START AT. The overlay is emptied before each run; a player who goes on into the
    # next mission before STOP made a second recording, of another mission than the save and demo.json)
    shutil.copyfile(os.path.join(t, recs[0]), os.path.join(d, 'demo.rec'))
    shutil.copyfile(start, os.path.join(d, 'start.res'))
    info = {'name': os.path.basename(d), 'mission': int(mission), 'made': stamp, 'uplink': uplink or '',
            'bytes': os.path.getsize(os.path.join(d, 'demo.rec'))}
    if seconds:
        info['seconds'] = round(float(seconds), 1)
    pv = os.path.join(overlay, 'preview.jpg')               # (Uplink's picture of the start: the Recordings window)
    if os.path.isfile(pv):
        shutil.copyfile(pv, os.path.join(d, 'preview.jpg'))
    look = os.path.join(overlay, 'look.txt')                 # (the player's mouse turns, kept by the bridge)
    if os.path.isfile(look):
        shutil.copyfile(look, os.path.join(d, 'look.txt'))
    tape = os.path.join(overlay, 'tape.bin')                 # (the film of the mission, kept by the bridge: demo_tape.py)
    if os.path.isfile(tape) and os.path.getsize(tape) > 100000:
        try:
            import demo_tape
            demo_tape.pack(tape, os.path.join(d, 'tape.gz'))
        except (Exception, SystemExit) as e:
            print('the film was not kept: %r' % (e,))
    info.update(extra or {})
    json.dump(info, open(os.path.join(d, 'demo.json'), 'w', encoding='utf-8'), indent=1)
    return d


def listing(demos):
    out = []
    for f in sorted(os.listdir(demos)) if os.path.isdir(demos) else []:
        try:
            out.append(read(os.path.join(demos, f)))
        except DemoError:
            continue
    return out


def main(argv):
    def opt(name, default=None):
        return argv[argv.index(name) + 1] if name in argv and argv.index(name) + 1 < len(argv) else default
    try:
        cmd = argv[0] if argv else ''
        if cmd == 'record':
            prepare_record(opt('--game'), opt('--overlay'))
            print('recording asked')
        elif cmd == 'play':
            info = prepare_play(opt('--game'), opt('--overlay'), opt('--demo'))
            print('DEMO ' + json.dumps({k: info[k] for k in ('mission', 'base', 'data', 'name') if k in info}))
        elif cmd == 'collect':
            d = collect(opt('--overlay'), opt('--demos'), int(opt('--mission', '0')), opt('--name'), opt('--seconds'), opt('--uplink'),
                        {'routes': opt('--routes', '1')})
            print('DEMO ' + json.dumps({'dir': d}))
        elif cmd == 'list':
            for i in listing(opt('--demos')):
                print('%-44s mission %-3d %6s s  %s' % (i.get('name', ''), i['mission'], i.get('seconds', '?'), i.get('made', '')))
        else:
            print(__doc__ or 'usage: demo.py record | play | collect | list')
            return 2
        return 0
    except DemoError as e:
        print('ERROR: %s' % e)
        return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

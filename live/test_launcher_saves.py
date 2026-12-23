# Checks of what the launcher does with the player's saves (TerraNovaUplink.cs): START AT (PLAY and HOST) never writes over
# one of his, whatever its name; those he has played on count as his in START AT's list and in the Saves window, which
# always keeps a copy; Uninstall leaves his co-op saves and those copies, and says so.
# The launcher itself, built with the .NET Framework's csc into a folder under TEMP, with saves made here. Its windows, its
# questions, its search for the games of this PC and its STOP are stand-ins: nothing shows, no real save can be reached
# (run through live/silent_exe.py).
#   python live/test_launcher_saves.py [SOURCE.cs]     (exit 0 = all passed; no csc = skipped; SOURCE.cs: another version's)
import hashlib, os, random, re, shutil, stat, struct, subprocess, sys, tempfile, threading, time
import silent_exe
import lgres
import mission_play as MP

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', 'launcher', 'TerraNovaUplink.cs')
CSC = os.path.join(os.environ.get('WINDIR', r'C:\Windows'), 'Microsoft.NET', 'Framework64', 'v4.0.30319', 'csc.exe')
if not os.path.exists(CSC):
    print('skip: no csc (%s)' % CSC)
    sys.exit(0)

# play|host N [LINE]: START AT's save for mission N (LINE: the window of the saves is there; that line of it is clicked, then
# Delete; 0: Cancel). reached: how far his saves go, and if he has one. list: the Saves window. uninstall [old]: Uninstall
TEST = r'''
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

static class SavesTest
{
    [STAThread] static int Main(string[] a)
    {
        try { return Uplink.SavesRun(a); }
        catch (Exception e) { Console.WriteLine("EXCEPTION " + e.GetType().Name + ": " + e.Message); return 1; }
    }
}

static partial class Uplink
{
    // in the place of the launcher's: no window opens, no question is asked, no game of this PC is found, nothing is stopped
    class Form : System.Windows.Forms.Form
    {
        public new DialogResult ShowDialog(IWin32Window owner) { Opened(this); return DialogResult.Cancel; }
    }
    static class MessageBox
    {
        public static DialogResult Show(params object[] a) { Console.WriteLine("BOX " + One((string)a[1])); return DialogResult.Yes; }
    }
    static IEnumerable<string> Candidates() { yield break; }
    static void StopAll(bool patient = false) { }

    static string One(string s) { return s.Replace("\r", "").Replace("\n", " / "); }
    static int line;

    static void Opened(Form d)
    {
        ListBox list = null;
        Control del = null;
        foreach (Control c in d.Controls)
            if (c is ListBox) list = (ListBox)c;
            else if (c is Label) Console.WriteLine("SAYS " + One(c.Text));
            else if (c.Text == "Delete") del = c;
        foreach (object o in list.Items) Console.WriteLine("SLOT " + o);
        if (line <= 0) return;
        list.SelectedIndex = line - 1;
        if (!del.Enabled) { Console.WriteLine("GREY"); return; }
        typeof(Control).GetMethod("OnClick", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(del, new object[] { EventArgs.Empty });
    }

    internal static int SavesRun(string[] a)
    {
        Root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        Comp = Path.Combine(Root, "components");
        Ini = Path.Combine(Root, "TerraNovaUplink.ini");
        LogPath = Path.Combine(Root, "launcher.log");
        string g = Path.Combine(Root, "game");
        Set("game_dir", g);
        if (Game() != g) { Console.WriteLine("REFUSED: not the game made up here"); return 2; }
        if (a.Length > 2) line = int.Parse(a[2]);
        if (a.Length > 2 || a[0] == "list" || a[0] == "uninstall") form = new Form();     // (never shown)
        if (a[0] == "reached") Console.WriteLine(Reached(g) + " " + OwnSave(g));
        else if (a[0] == "list") Saves(null);
        else if (a[0] == "uninstall") { legacyEdits = a.Length > 1; Uninstall(); Console.WriteLine("STILL OPEN"); }   // (done: it ends the launcher)
        else Console.WriteLine(MakeSave(g, int.Parse(a[1]) - 1, a[0] == "host" ? COOP_SAVE : PLAY_SAVE) ?? "none");
        return 0;
    }
}
'''
fails = 0


def check(name, ok, more=''):
    global fails
    print(('ok    ' if ok else 'FAIL  ') + name + ('' if ok or more == '' else '   (%s)' % (more,)))
    fails += 0 if ok else 1


work = tempfile.mkdtemp(prefix='uplink_saves_')
try:
    src = open(SRC, encoding='utf-8-sig').read()
    for head in ('static IEnumerable<string> Candidates()', 'static void StopAll(bool patient = false)'):
        if src.count(head) != 1:
            print('FAIL  "%s" is not once in the launcher: this test could reach the games of this PC, nothing run' % head)
            sys.exit(1)
        src = src.replace(head, head.replace('(', 'Real(', 1))

    def build():
        d = tempfile.mkdtemp(dir=work)
        cs, launcher, exe = os.path.join(d, 'test.cs'), os.path.join(d, 'launcher.cs'), os.path.join(d, 'uplink_test.exe')
        open(cs, 'w', encoding='utf-8').write(TEST)
        open(launcher, 'w', encoding='utf-8', newline='').write(src)
        r = subprocess.run([CSC, '/nologo', '/target:exe', '/platform:anycpu', '/main:SavesTest', '/out:' + exe] +
                           ['/r:%s.dll' % n for n in ('System.Windows.Forms', 'System.Drawing', 'System.IO.Compression', 'System.IO.Compression.FileSystem', 'System.Management')] +
                           [launcher, cs], capture_output=True, text=True, creationflags=silent_exe.CREATE_NO_WINDOW)
        if r.returncode:
            print(r.stdout[-2000:])
        return exe if r.returncode == 0 else None

    run = silent_exe.Runner(build)
    if not run.exe:
        print('FAIL  the launcher with this test does not build')
        sys.exit(1)

    def at(*p):
        return os.path.join(os.path.dirname(run.exe), *p)

    def folders():
        return at('game', 'TNOVA'), at('components', 'tnplus_coop', 'coop_overlay', 'TNOVA')

    def sha(f):
        return hashlib.sha256(open(f, 'rb').read()).hexdigest()

    def save(where, slot, name, place, squad=None):
        """he saves, in the game alone or in co-op: under that name, at that mission of the campaign (squad: what is in it)"""
        head = struct.pack('<6i', MP.MAGIC, MP.CAMPAIGN[place - 1], place + 2, 8275, 37, 135)
        MP._raw_write(os.path.join(folders()[('game', 'coop').index(where)], 'SAVE%02d.RES' % slot), [
            [1775, 0, 0, len(name) + 1, name.encode() + b'\0'], [1776, 0, 0, len(head), head],
            [1777, 0, 0, 4, struct.pack('<i', place if squad is None else squad)]])

    def world(game=(), coop=()):
        """the two folders from nothing. game, coop: {slot: (name, mission)}"""
        for d in (at('game'), at('components')):
            shutil.rmtree(d, ignore_errors=True)
        for where, d, l in zip(('game', 'coop'), folders(), (dict(game), dict(coop))):
            os.makedirs(d)
            for slot, s in l.items():
                save(where, slot, *s)
        os.makedirs(at('game', 'TNOVA', 'DATA'))
        open(at('game', 'TNOVA', 'DATA', 'RESMISS.RES'), 'w').close()

    def forget():
        """as after 2.8.0, which kept no sum of the saves it made"""
        if os.path.exists(at('components', 'start_at.txt')):
            os.remove(at('components', 'start_at.txt'))

    def files():
        return {(k, f): sha(os.path.join(d, f)) for k, d in zip(('game', 'coop'), folders()) for f in sorted(os.listdir(d)) if f != 'DATA'}

    def said(*args):
        return run([str(a) for a in args], timeout=60).stdout.strip().splitlines()

    def start(who, mission, *window):
        """MakeSave: its answer, the files it wrote, those that are gone"""
        was = files()
        out = said(who, mission, *window)
        now = files()
        return (out or ['nothing'])[-1], [k for k in now if was.get(k) != now[k]], [k for k in was if k not in now]

    def inside(where):
        r = lgres.load(os.path.join(folders()[('game', 'coop').index(where[0])], where[1]))
        mission, place = struct.unpack('<3i', r[1776][2][:12])[1:]
        return r[1775][2].rstrip(b'\0').decode(), mission, place - 2, struct.unpack('<i', r[1777][2])[0]

    def slot(n, where='game'):
        return [(where, 'SAVE%02d.RES' % n)]

    # ---- PLAY
    world({1: ('SKW', 7), 2: ('THE BRIDGE', 12)})
    a, wrote, gone = start('play', 5)
    check('PLAY: a free slot, from the most advanced save', a == 'UPLINK Mission 05' and wrote == slot(3) and not gone and
          inside(wrote[0]) == (a, MP.CAMPAIGN[4], 5, 12), (a, wrote))
    a, wrote, gone = start('play', 9)
    check('... the same slot the next time', a == 'UPLINK Mission 09' and wrote == slot(3) and not gone, (a, wrote))
    # the game proposes a save's own name again: START AT 5, he plays on to mission 14 and saves there
    save('game', 3, 'UPLINK Mission 09', 14)
    was = files()
    a, wrote, gone = start('play', 6)
    check('that save once he has played on is his: another slot, from it', a == 'UPLINK Mission 06' and wrote == slot(4) and not gone and
          inside(wrote[0]) == (a, MP.CAMPAIGN[5], 6, 14) and files()[slot(3)[0]] == was[slot(3)[0]], (a, wrote))
    check("... START AT's list goes as far as he did", said('reached') == ['14 True'], said('reached'))
    l = said('list')
    check('... and the Saves window says at which mission it is', l[:5] == ['SLOT 1  SKW  (mission 07)', 'SLOT 2  THE BRIDGE  (mission 12)',
          'SLOT 3  UPLINK Mission 09  (mission 14)', 'SLOT 4  UPLINK Mission 06', 'SLOT 5  (empty)'], l)
    world({1: ('UPLINK Mission 05', 8)})
    check('it is the only one he has: enough for START AT', said('reached') == ['8 True'] and start('play', 2)[:2] == ('UPLINK Mission 02', slot(2)), said('reached'))
    world({1: ('UPLINK Mission 05', 5), 2: ('COOP Mission 04', 4), 3: ('LAB Mission 08', 8)})
    check('ours alone, as they were made: not his', said('reached') == ['1 False'] and start('play', 1) == ('none', [], []))
    world({1: ('UPLINK Mission 05 BIS', 5), 2: ('COOP Mission 4', 4), 3: ('UPLINK Mission', 3), 4: ('LAB Mission 07', 6), 5: ('uplink mission 05', 2)})
    check('names that only look like ours are his', said('reached') == ['6 True'] and start('play', 5)[1] == slot(6), said('reached'))
    # saved over before the mission, under the name that the game proposes: same name, same place, his squad and equipment
    world({1: ('SKW', 12)})
    first = start('play', 5)[1]
    save('game', 2, 'UPLINK Mission 05', 5, 77)
    was = files()
    a, wrote, gone = start('play', 6)
    check('one of ours that he saved over at the same mission: left alone, another slot', first == slot(2) and wrote == slot(3) and not gone, (a, wrote))
    check('... and that one is ours the next time', start('play', 7)[1] == slot(3) and all(files()[k] == was[k] for k in was))
    save('game', 1, 'SKW', 13)
    check('... also once he has gone on', start('play', 8)[1] == slot(3))
    sums = open(at('components', 'start_at.txt')).read().splitlines() if os.path.exists(at('components', 'start_at.txt')) else ['']
    check('... known by the sum of what was written (components\\start_at.txt, which the 2.9 reads too: a SHA-256 a line, the newest first)',
          sums[0] == files().get(slot(3)[0]) and all(re.match('[0-9a-f]{64}$', l) for l in sums), sums)

    # ---- a player who comes from 2.8.0, which kept no sums
    world({1: ('SKW', 12)})
    start('play', 5)
    forget()
    check('one that 2.8.0 made: written again while his own, that it comes from, is there as it was', start('play', 6)[1] == slot(2))
    forget()
    save('game', 1, 'SKW', 13)
    a, wrote, gone = start('play', 7)
    check('... else left alone: another slot', wrote == slot(3) and not gone, (a, wrote))
    world({1: ('FIRST', 1), 2: ('SKW', 12)})
    start('play', 5)
    forget()
    save('game', 1, 'UPLINK Mission 08', 9)                     # (his by now, under names that 2.8.0 gave)
    save('game', 4, 'UPLINK Mission 11', 11, 4242)
    save('game', 5, 'LAB Mission 02', 13)
    save('game', 6, 'COOP Mission 03', 4)
    was = files()
    a, wrote, gone = start('play', 6)
    check('several of them, some his by now: none of his is taken, only the one that is as it was made', wrote == slot(3) and not gone and
          all(files()[k] == was[k] for k in was if k != slot(3)[0]), (a, wrote))
    was = files()
    a, wrote, gone = start('host', 6)
    check('... nor by HOST', wrote == slot(7) and not gone and all(files()[k] == was[k] for k in was), (a, wrote))

    # ---- the nine slots used
    world({n: ('SAVE %d' % n, n) for n in range(1, 10)})
    check('nine of his: nothing written', start('play', 5) == ('none', [], []))
    names = {n: ('UPLINK Mission %02d' % n, n + n % 2, 500 + n) for n in range(1, 9)}    # (under START AT's names: the odd ones played on)
    names[9] = ('SKW', 7)
    world(names)
    was = files()
    check("eight of them under START AT's names, none known as its own: nothing written", start('play', 5) == ('none', [], []) and files() == was)
    out = said('play', 5, 0)
    check('... the window that asks to free one comes, Cancel changes nothing', any(l.startswith('SAYS All 9 save slots are used') for l in out) and
          len([l for l in out if l.startswith('SLOT ')]) == 9 and out[-1] == 'none' and files() == was, out)
    out = said('play', 5, 4)
    kept = at('components', 'save backups')
    copies = os.listdir(kept) if os.path.isdir(kept) else []
    check('... Delete says that a copy is kept, keeps it, and the start goes on in that slot', any(l.startswith('BOX Delete save 4  UPLINK Mission 04') and 'A copy is kept' in l for l in out) and
          out[-1] == 'UPLINK Mission 05' and len(copies) == 1 and sha(os.path.join(kept, copies[0])) == was[slot(4)[0]] and
          {k: v for k, v in files().items() if k != slot(4)[0]} == {k: v for k, v in was.items() if k != slot(4)[0]} and inside(slot(4)[0])[:3] == ('UPLINK Mission 05', MP.CAMPAIGN[4], 5), (out, copies))
    world(names)
    open(at('components', 'save backups'), 'w').close()          # (its folder can't be made)
    was = files()
    out = said('play', 5, 4)
    check('... no copy possible: nothing deleted', out[-1] == 'none' and files() == was, out)

    # ---- a slot that can't be written: nothing half written, nothing lost, said
    world({1: ('SKW', 12)})
    first, was = start('play', 5)[1], files()
    with open(os.path.join(folders()[0], 'SAVE02.RES'), 'rb'):               # (held by another program)
        a, wrote, gone = start('play', 6)
    check('its slot held by another program: no start, nothing changed', first == slot(2) and a == 'none' and files() == was, (a, wrote, gone))
    log = open(at('launcher.log'), encoding='utf-8').read()
    check('... and it says that the saves are as they were', 'Your saves are as they were.' in log.splitlines()[-1], log.splitlines()[-1:])
    os.makedirs(os.path.join(folders()[0], 'SAVE02.RES.new'))                # (as in a folder that takes no new file)
    a = said('play', 6)[-1]
    os.rmdir(os.path.join(folders()[0], 'SAVE02.RES.new'))
    check("the game's folder can't be written: the same", a == 'none' and files() == was, a)
    save('game', 3, 'UPLINK Mission 05', 5, 88)                 # (what the game writes in that slot while START AT waits for it)
    his = open(os.path.join(folders()[0], 'SAVE03.RES'), 'rb').read()
    os.remove(os.path.join(folders()[0], 'SAVE03.RES'))
    ours = os.path.join(folders()[0], 'SAVE02.RES')
    held = open(ours, 'rb')

    def saving():
        time.sleep(0.7)
        with open(ours, 'r+b') as game:
            game.truncate()
            game.write(his)
        held.close()
    other = threading.Thread(target=saving)
    other.start()
    a = said('play', 6)
    other.join()
    check('the game saves in that slot at that very moment: kept', open(ours, 'rb').read() == his, a)
    whole = open(os.path.join(folders()[0], 'SAVE01.RES'), 'rb').read()
    world({1: ('SKW', 12)})
    for n, size in (2, 100), (3, len(whole) - 20):
        open(os.path.join(folders()[0], 'SAVE%02d.RES' % n), 'wb').write(whole[:size])
    was = files()
    check('a save cut short is no free slot', start('play', 5)[1:] == (slot(4), []) and all(files()[k] == was[k] for k in was))

    # ---- HOST: its save goes into the game's folder too; the co-op games' own are in TN+'s overlay, never written
    world({1: ('SKW', 7)}, {1: ('WITH ANNA', 9), 2: ('COOP Mission 05', 8)})
    a, wrote, gone = start('host', 5)
    check('HOST: a free slot of the game', a == 'COOP Mission 05' and wrote == slot(2) and not gone, (a, wrote))
    check('... the same the next time', start('host', 6)[1:] == (slot(2), []))
    save('game', 2, 'COOP Mission 06', 9)
    was = files()
    a, wrote, gone = start('host', 7)
    check('that one played on in the game alone is his: another slot', wrote == slot(3) and not gone and all(files()[k] == was[k] for k in was), (a, wrote))
    for n in range(20):
        start('play', 1 + n)
    check('twenty starts of PLAY later it still knows its own', start('host', 8)[1] == slot(3) and len(files()) == len(was) + 2, sorted(files()))

    # ---- a player's life, made up at random (always the same ones): whatever he saves, under whatever name, and starts, none of his
    # saves is changed or gone, and START AT's own do not pile up. Every third life comes from 2.8.0 half way (no sums)
    rnd, n, bad, most = random.Random(23), 0, [], 0
    for life in range(12):
        world()
        theirs, put = {}, {}                                    # (file: its sum, what he saved there and what START AT did)
        for step in range(14):
            what, place = rnd.choice(('solo', 'solo', 'solo', 'coop', 'play', 'play', 'play', 'host', 'host')), rnd.randint(1, 20)
            k = slot(rnd.randint(1, 9), 'coop' if what == 'coop' else 'game')[0]
            n += 1
            if step == 7 and life % 3 == 0:
                forget()
                put = {}
            if what in ('solo', 'coop'):
                name = rnd.choice(('SKW', 'WITH ANNA', 'UPLINK Mission %02d' % place, 'COOP Mission %02d' % place, 'UPLINK Mission 05', 'LAB Mission %02d' % place))
                save(k[0], int(k[1][4:6]), name, place, 1000 + n)
                theirs[k] = files()[k]
                put.pop(k, None)
                continue
            a, wrote, gone = start(what, place)
            now = files()
            if gone or any(now.get(k) != theirs[k] for k in theirs) or any(k[0] == 'coop' for k in wrote):
                bad.append((life, step, what, place, a, wrote, gone))
                theirs = {k: v for k, v in theirs.items() if now.get(k) == v}
            put.update({k: now[k] for k in wrote})
            for name in ('UPLINK', 'COOP'):
                most = max(most, len([k for k in put if inside(k)[0].startswith(name)]))
    check('%d steps of made-up players: no save of theirs changed or gone' % n, not bad, bad[:3])
    check("... never more than one of START AT's own for PLAY, one for HOST", most == 1, most)

    # ---- Uninstall
    def tree(d):
        return {os.path.relpath(os.path.join(a, f), d).replace('\\', '/'): open(os.path.join(a, f), 'rb').read() for a, _, fs in os.walk(d) for f in fs}

    def installed(his=True):
        world({1: ('SKW', 7)}, {3: ('WITH ANNA', 9)} if his else {})
        for f in ['components/uplink/project.godot', 'components/tnplus/TNPlus.exe', 'components/tnplus_coop/TNPlus.exe', 'components/logs/launcher.log',
                  'components/python/Lib/numpy.pyd', 'components/python/python.exe',
                  'components/tnplus_coop/coop_overlay/TNOVA/TN.CFG', 'components/start_at.txt', 'components/editor_sandbox/gog/TNOVA/DATA/MISS16.RES',
                  'TerraNovaUplink.ini'] + ['components/save backups/SAVE01 2026-12-23 10-00-00.RES'] * his:
            os.makedirs(os.path.dirname(at(f)), exist_ok=True)
            open(at(f), 'w').write(f)
        return tree(at('components')), tree(at('game'))

    STAYS = 'Your co-op saves and the saves you deleted here stay, in the components folder.'
    comp, game = installed()
    his = {f: b for f, b in comp.items() if 'coop_overlay' in f or f.startswith('save backups')}
    out = said('uninstall')
    check('Uninstall: his co-op saves and the copies that Saves kept stay, byte for byte', tree(at('components')) == his and len(his) == 3, sorted(tree(at('components'))))
    check('... the rest is gone, the game is as it was', not os.path.exists(at('TerraNovaUplink.ini')) and tree(at('game')) == game and
          not any(os.path.exists(at('components', f)) for f in ('uplink', 'logs', 'editor_sandbox', 'tnplus')))
    check('... its question says what stays and where', len(out) == 2 and STAYS in out[0] and 'Your game is not touched' in out[0], out)
    check('... and its last words too', len(out) == 2 and out[1].startswith('BOX Done. ') and 'components folder' in out[1] and 'You can now delete' in out[1], out[1:])
    said('uninstall', 'old')
    check("... with an earlier beta's edits in the game: the same", tree(at('components')) == his)
    installed(False)
    renamed = at('components', 'save backups', 'before the last mission.RES')
    os.makedirs(os.path.dirname(renamed))
    open(renamed, 'w').write('his')
    out = said('uninstall')
    check('a copy that he gave a name of his own stays too', tree(at('components')) == {'save backups/before the last mission.RES': b'his'} and STAYS in out[0], out)
    comp, game = installed(False)
    ro = at('components', 'editor_sandbox', 'gog')
    os.chmod(ro, stat.S_IREAD)                                  # (Windows deletes no read-only folder)
    out = said('uninstall')
    check('no save there: nothing is left, a read-only folder neither, and nothing said about it', not os.path.exists(at('components')) and len(out) == 2 and
          not any('saves' in l for l in out) and out[1].startswith('BOX Done. You can now delete'), (out, sorted(tree(at('components')))))
    if os.path.exists(ro):
        os.chmod(ro, stat.S_IWRITE)
    comp, game = installed()
    with open(at('components', 'uplink', 'project.godot')):                  # (a file held)
        out = said('uninstall')
    check('a file held: said, never "Done" with half of it still there', len(out) == 3 and 'Not everything could be removed' in out[1] and out[2] == 'STILL OPEN' and
          os.path.exists(at('TerraNovaUplink.ini')) and all(tree(at('components')).get(f) == b for f, b in his.items()), out)
    out = said('uninstall')
    check('... again, and it is done', len(out) == 2 and out[1].startswith('BOX Done. ') and tree(at('components')) == his, out)
    installed()
    with open(at('components', 'python', 'Lib', 'numpy.pyd')):
        out = said('uninstall')
    check("... what is left then doesn't pass for an installation: PLAY brings everything again", out[-1] == 'STILL OPEN' and
          'uplink_sha = \n' in open(at('TerraNovaUplink.ini')).read() and not any(os.path.exists(at('components', *f.split('/')))
          for f in ('uplink/project.godot', 'python/python.exe', 'tnplus/TNPlus.exe', 'tnplus_coop/TNPlus.exe')), out)
    installed()
    far = os.path.join(work, 'elsewhere')
    os.makedirs(far)
    open(os.path.join(far, 'his.txt'), 'w').write('his')
    subprocess.run(['cmd', '/c', 'mklink', '/J', at('components', 'godot'), far], capture_output=True, stdin=subprocess.DEVNULL, creationflags=silent_exe.CREATE_NO_WINDOW)
    linked = os.path.exists(at('components', 'godot', 'his.txt'))
    said('uninstall')
    check('a link to another folder: the link alone goes', linked and not os.path.exists(at('components', 'godot')) and tree(far) == {'his.txt': b'his'})
finally:
    shutil.rmtree(work, ignore_errors=True)
print('test_launcher_saves: %s' % ('all passed' if not fails else '%d failed' % fails))
sys.exit(1 if fails else 0)

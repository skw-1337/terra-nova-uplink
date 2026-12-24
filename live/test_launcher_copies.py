# Checks of the copies that the launcher keeps of the player's saves (TerraNovaUplink.cs: components\save backups): made when an
# update tries the new launcher, before START AT and an update, after the game; only what is new, never half a copy, none ever
# deleted; the saves themselves only read. And Saves > Copies: what it lists, and Put back.
# The launcher itself, built with the .NET Framework's csc into a folder under TEMP, with a game's folder and saves made here.
# Its windows, its questions, its search for the games of this PC, its STOP and Explorer are stand-ins: nothing shows, no real
# save can be reached (run through live/silent_exe.py).
#   python live/test_launcher_copies.py [SOURCE.cs]     (exit 0 = all passed; no csc = skipped; SOURCE.cs: another version's)
import ctypes, hashlib, os, re, shutil, struct, subprocess, sys, tempfile, threading, time
import silent_exe
import mission_play as MP

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', 'launcher', 'TerraNovaUplink.cs')
CSC = os.path.join(os.environ.get('WINDIR', r'C:\Windows'), 'Microsoft.NET', 'Framework64', 'v4.0.30319', 'csc.exe')
if not os.path.exists(CSC):
    print('skip: no csc (%s)' % CSC)
    sys.exit(0)

# --selftest: the launcher's own Main (from components\updates\launcher: an update that tries it). keep: one round of copies.
# slow: two rounds, on a drive that takes 1.5 s for each save. start N: START AT's save. empty: components\editor_play emptied.
# window [COPY [no|open]]: Saves, Copies..., that copy picked and Put back clicked (no: No to every question; open: the game is open)
TEST = r'''
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

static class CopiesTest
{
    [STAThread] static int Main(string[] a)
    {
        try { return Uplink.CopiesRun(a); }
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
        public static DialogResult Show(params object[] a) { Console.WriteLine("BOX " + One((string)a[1])); return how == "no" ? DialogResult.No : DialogResult.Yes; }
    }
    static IEnumerable<string> Candidates() { yield break; }
    static void StopAll(bool patient = false) { }
    static bool GameOpen() { return how == "open"; }
    static void Explorer(string exe, string what) { Console.WriteLine("EXPLORER " + what); }

    static string One(string s) { return s.Replace("\r", "").Replace("\n", " / "); }
    static void Click(Control c) { typeof(Control).GetMethod("OnClick", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(c, new object[] { EventArgs.Empty }); }
    static string pick, how = "";

    static void Opened(Form d)
    {
        Dictionary<string, Control> by = new Dictionary<string, Control>();
        ListBox list = null;
        List<Label> says = new List<Label>();
        foreach (Control c in d.Controls)
            if (c is ListBox) list = (ListBox)c; else if (c is Label) says.Add((Label)c); else by[c.Text] = c;
        if (d.Text == "Saves")
        {
            if (!by.ContainsKey("Copies...")) { Console.WriteLine("NO COPIES BUTTON"); return; }
            Click(by["Copies..."]);
            foreach (object o in list.Items) Console.WriteLine("SLOT " + o);
            return;
        }
#if COPIES
        Console.WriteLine("TOP " + One(says[0].Text));
        foreach (SaveCopy c in list.Items)
        {
            bool ok = c.Read();
            Console.WriteLine("COPY " + string.Join("|", c.Slot, c.Name, c.Mission, c.Date.ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss"), c.Place, ok, c.At.Substring(CopiesDir.Length + 1)));
        }
        Click(by["Open the folder"]);
        if (pick != null)
        {
            for (int i = 0; i < list.Items.Count; i++) if (((SaveCopy)list.Items[i]).At.EndsWith("\\" + pick, StringComparison.OrdinalIgnoreCase)) list.SelectedIndex = i;
            Console.WriteLine("PUT BACK " + (list.SelectedIndex < 0 ? "not in the list" : by["Put back"].Enabled ? "yes" : "grey"));
            if (by["Put back"].Enabled) Click(by["Put back"]);
        }
        Console.WriteLine("SAYS " + One(says[1].Text));
#endif
    }

#if MOVES
    static bool MoveFileEx(string from, string to, int how)
    {
        Console.WriteLine("MOVE " + how + " " + Path.GetFileName(from) + " > " + Regex.Replace(Path.GetFileName(to), " .*", ""));
        return MoveFileExReal(from, to, how);
    }
#endif
#if COPIES
    static int slow;
    static byte[] ReadSave(string f, ref int wait, out DateTime date) { Thread.Sleep(slow); return ReadSaveReal(f, ref wait, out date); }
    static void Round(string g, int ms)
    {
        Stopwatch t = Stopwatch.StartNew();
        bool ok = KeepCopies(g, ms, "test");
        Console.WriteLine((ok ? "ALL " : "NOT ALL ") + t.ElapsedMilliseconds + " ms");
        Console.WriteLine("SAYS " + copiesSay);
    }
#endif

    internal static int CopiesRun(string[] a)
    {
        if (a[0] == "--selftest") { Main(); return 0; }
        Console.SetOut(new StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
        Root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        Comp = Path.Combine(Root, "components");
        Ini = Path.Combine(Root, "TerraNovaUplink.ini");
        LogPath = Path.Combine(Root, "launcher.log");
        LoadCfg();
        string g = Cfg("game_dir");
        if (Game() != g || !g.StartsWith(Root + "\\", StringComparison.OrdinalIgnoreCase)) { Console.WriteLine("REFUSED: not a game made up here"); return 2; }
        if (a[0] == "start") { Console.WriteLine(MakeSave(g, int.Parse(a[1]) - 1, PLAY_SAVE) ?? "none"); return 0; }
        if (a[0] == "empty") { Console.WriteLine(DeleteOwnDir(EditorPlayDir)); return 0; }
        if (a[0] == "window")
        {
            if (a.Length > 1) pick = a[1];
            if (a.Length > 2) how = a[2];
            form = new Form();                                // (never shown)
            Stopwatch t = Stopwatch.StartNew();
            Saves(null);
            Console.WriteLine("OPENED " + t.ElapsedMilliseconds + " ms");
            return 0;
        }
#if COPIES
        if (a[0] == "keep") Round(g, 20000);
        if (a[0] == "slow") { slow = 1500; Round(g, 400); Round(g, 400); copier.Join(); Console.WriteLine(copiesLog); }
#endif
        return 0;
    }
}
'''
fails = 0


def check(name, ok, more=''):
    global fails
    print(('ok    ' if ok else 'FAIL  ') + name + ('' if ok or more == '' else '   (%s)' % (more,)))
    fails += 0 if ok else 1


work = tempfile.mkdtemp(prefix='uplink_copies_')
try:
    src = open(SRC, encoding='utf-8-sig').read()
    for head in ('static IEnumerable<string> Candidates()', 'static void StopAll(bool patient = false)', 'static bool GameOpen()'):
        if src.count(head) != 1:
            print('FAIL  "%s" is not once in the launcher: this test could reach the games of this PC, nothing run' % head)
            sys.exit(1)
        src = src.replace(head, head.replace('(', 'Real(', 1))
    src = src.replace('Process.Start("explorer.exe"', 'Explorer("explorer.exe"').replace('static byte[] ReadSave(', 'static byte[] ReadSaveReal(')
    src = src.replace('static extern bool MoveFileEx(', 'static extern bool MoveFileExReal(')
    copies, moves = 'ReadSaveReal(' in src, 'MoveFileExReal(' in src

    def build():
        d = tempfile.mkdtemp(dir=work)
        cs, launcher, exe = os.path.join(d, 'test.cs'), os.path.join(d, 'launcher.cs'), os.path.join(d, 'uplink_test.exe')
        open(cs, 'w', encoding='utf-8').write(TEST)
        open(launcher, 'w', encoding='utf-8', newline='').write(src)
        r = subprocess.run([CSC, '/nologo', '/target:exe', '/platform:anycpu', '/main:CopiesTest', '/out:' + exe] + ['/define:COPIES'] * copies + ['/define:MOVES'] * moves +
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

    KEPT = ('components', 'save backups')
    NOON = 1796040000                                           # (30/11/2026, 12:00 UTC)
    COOP, EDIT = at('components', 'tnplus_coop', 'coop_overlay', 'TNOVA'), at('components', 'editor_play', 'TNOVA')
    GAME = at('GOG Games', 'Terra Nova', 'TNOVA')

    def data(f):
        return open(f, 'rb').read()

    def save(where, slot, name, place, day, squad=0):
        """the player saves in that folder: a name, a mission of the campaign, the day of December 2026 (squad: what is in it)"""
        head = struct.pack('<6i', MP.MAGIC, MP.CAMPAIGN[place - 1], place + 2, 8275, 37, 135)
        f = os.path.join(where, 'SAVE%02d.RES' % slot)
        MP._raw_write(f, [[1775, 0, 0, len(name) + 1, name.encode('cp850') + b'\0'], [1776, 0, 0, len(head), head], [1777, 0, 0, 4, struct.pack('<i', squad)]])
        os.utime(f, (NOON + day * 86400,) * 2)
        return data(f)

    def install(game=GAME, ini='mouse = 1.4\n'):
        """an installation from nothing, the game's folder it plays with"""
        for d in ('components', 'GOG Games', 'steamapps', 'TerraNovaUplink.ini', 'launcher.log'):
            shutil.rmtree(at(d), ignore_errors=True)
            if os.path.exists(at(d)):
                os.remove(at(d))
        os.makedirs(at('components', 'updates', 'launcher'))
        os.makedirs(COOP)
        another(game)
        plays(game, ini)

    def another(game):
        os.makedirs(os.path.join(game, 'DATA'))
        open(os.path.join(game, 'DATA', 'RESMISS.RES'), 'w').close()

    def plays(game, ini=''):
        open(at('TerraNovaUplink.ini'), 'w', encoding='utf-8').write('; Terra Nova Uplink\n' + ini + 'game_dir = ' + os.path.dirname(game) + '\n')

    def tree(but=None):
        """every file here, with what is in it and its date (but: a folder that is left out)"""
        out = {}
        for a, _, fs in os.walk(at()):
            for f in fs:
                p = os.path.relpath(os.path.join(a, f), at()).replace('\\', '/')
                if not (but and p.startswith(but)) and not re.match(r'(uplink_test\.exe|test\.cs|launcher\.cs|launcher\.log|components/updates/)', p):
                    out[p] = (data(os.path.join(a, f)), int(os.path.getmtime(os.path.join(a, f))))
        return out

    def kept(place=''):
        """the copies: {their path in save backups: what is in them}"""
        d, out = at(*KEPT, place), {}
        for a, _, fs in os.walk(d):
            out.update({os.path.relpath(os.path.join(a, f), d).replace('\\', '/'): data(os.path.join(a, f)) for f in fs if f != 'README.txt'})
        return out

    def said(*args):
        r = run([str(a) for a in args], timeout=120, text=False)
        return r.stdout.decode('utf-8').strip().splitlines() or ['nothing (exit %d)' % r.returncode]

    def update():
        """an update of the version before tries this launcher: its exit code, what it printed"""
        exe = at('components', 'updates', 'launcher', 'uplink_test.exe')
        shutil.copy(run.exe, exe)
        try:
            r = silent_exe.run_once(exe, ['--selftest'], 60)
        except silent_exe.Gone:                                 # (an antivirus: once more)
            run(['--selftest'])
            shutil.copy(run.exe, exe)
            r = silent_exe.run_once(exe, ['--selftest'], 60)
        return r.returncode, r.stdout.splitlines()

    def names(place, slot):
        return sorted(f for f in kept(place) if f.startswith('SAVE%02d ' % slot))

    COPY = r'SAVE0\d \d{4}-\d\d-\d\d \d\d-\d\d-\d\d\.RES'

    # ---- an update tries this launcher: the version before runs it with --selftest, then only asks to restart
    install()
    his = {1: save(GAME, 1, 'SKW', 12, 3), 5: save(GAME, 5, 'UPLINK Mission 05', 8, 4), 9: save(GAME, 9, 'BEFORE THE BRIDGE', 9, 5)}
    coop, edit = save(COOP, 1, 'WITH ANNA', 9, 6), None
    os.makedirs(EDIT)
    edit = save(EDIT, 2, 'MY MISSION', 4, 7)
    was = tree()
    code, out = update()
    now = kept()
    check('an update tries this launcher: it says its version first, exit code 0', code == 0 and re.match(r'Terra Nova Uplink \d+\.\d+\.\d+', out[0] if out else ''), (code, out))
    check('... every save is copied by then, in a folder for each place', sorted(re.sub(r' \d{4}.*', '', f) for f in now) ==
          ['Co-op/SAVE01', 'GOG/SAVE01', 'GOG/SAVE05', 'GOG/SAVE09', 'Mission editor/SAVE02'] and all(re.search('/' + COPY + '$', f) for f in now), sorted(now))
    check('... byte for byte, each with the day it was saved', sorted(now.values()) == sorted([*his.values(), coop, edit]) and
          sorted(int(os.path.getmtime(at(*KEPT, f))) for f in now) == [NOON + d * 86400 for d in range(3, 8)], sorted(now))
    check('... and nothing else is written: no setting, no other folder, no save touched', tree('components/save backups') == was)
    first = open(at(*KEPT, 'GOG', 'README.txt'), encoding='utf-8-sig').readline().strip() if now else ''
    check('... a README.txt says which folder they come from', first == GAME, first)
    code, out = update()
    check('... tried again: nothing new, no second copy', code == 0 and kept() == now, sorted(kept()))
    for f in now:
        os.remove(at(*KEPT, f))
    r = run(['--selftest'])
    check('--selftest anywhere else (a test, a build): its version, and nothing is written', r.returncode == 0 and r.stdout.startswith('Terra Nova Uplink ') and
          len(r.stdout.splitlines()) == 1 and kept() == {}, r.stdout)
    os.remove(at('TerraNovaUplink.ini'))
    check('... nor in a folder with no installation', update()[0] == 0 and kept() == {})
    install()
    save(COOP, 1, 'WITH ANNA', 9, 6)
    open(at('TerraNovaUplink.ini'), 'w').write('mouse = 1.4\n')
    code, out = update()
    check('no game known yet: the co-op saves alone, exit code 0', code == 0 and len(kept()) == 1 and 'Co-op' in ''.join(kept()), (code, out, sorted(kept())))
    open(at('TerraNovaUplink.ini'), 'w').write('game_dir = %s\n' % at('GOG Games', 'gone'))
    check('... nor a game that is no longer there: exit code 0, nothing made up in its place', update()[0] == 0 and len(kept()) == 1 and not os.path.exists(at('GOG Games', 'gone')))
    free = [c for c in 'QRSTUVWXYZ' if not os.path.exists(c + ':\\')]
    if free:
        open(at('TerraNovaUplink.ini'), 'w').write('game_dir = %s:\\Games\\Terra Nova\n' % free[-1])
        check('... nor one on a drive that is gone', update()[0] == 0 and len(kept()) == 1)
    deep = at('GOG Games', 'Jeux de L\u00e9a \u00e0 No\u00ebl')
    deep = os.path.join(deep, 'x' * (250 - len(deep) - len('\\\\TNOVA\\SAVE01.RES')), 'TNOVA')
    install(deep)
    one = save(deep, 1, 'SKW', 12, 3)
    code, out = update()
    first = open(at(*KEPT, 'GOG', 'README.txt'), encoding='utf-8-sig').readline().strip() if kept() else ''
    check('a game whose folder has accents and a very long name', code == 0 and list(kept().values()) == [one] and first == deep, (code, out))

    if not copies:
        print('FAIL  this launcher keeps no copies: the rest is not tried')
        sys.exit(1)

    # ---- PLAY, HOST, after the game: only what is new
    install()
    one, two = save(GAME, 1, 'SKW', 7, 1), save(GAME, 2, 'ANNA', 3, 2)
    out = said('keep')
    check('the first round copies them all', out[0].startswith('ALL ') and sorted(kept('GOG').values()) == sorted([one, two]), out)
    check('... and has it said once, with how many and where', out[1] == 'SAYS Your 2 saves are now copied to components\\save backups. Saves > Copies puts one back.', out[1:])
    said('keep')
    check('... the next one copies nothing', len(kept('GOG')) == 2, sorted(kept('GOG')))
    newer = save(GAME, 1, 'SKW', 8, 3)
    said('keep')
    now = [kept('GOG')[f] for f in names('GOG', 1)]
    check('a save written over: a copy of the new one, the one before stays', now == [one, newer] and len(names('GOG', 2)) == 1, sorted(kept('GOG')))
    save(GAME, 1, 'SKW', 7, 1)
    said('keep')
    check('... put back as it was by hand: a copy again, the newest last', [kept('GOG')[f] for f in names('GOG', 1)] == [one, newer, one])
    os.remove(os.path.join(GAME, 'SAVE02.RES'))
    said('keep')
    check('a save deleted in the game: its copy stays', len(names('GOG', 2)) == 1)
    before = kept('GOG')
    a = said('start', 5)[-1]
    said('keep')
    check("START AT's own save is no save of the player's: not copied", a == 'UPLINK Mission 05' and os.path.exists(os.path.join(GAME, 'SAVE02.RES')) and kept('GOG') == before, (a, sorted(kept('GOG'))))
    theirs = save(GAME, 2, 'UPLINK Mission 05', 5, 9, 77)
    said('keep')
    check('... saved over by the player under the same name: copied', [kept('GOG')[f] for f in names('GOG', 2)] == [two, theirs])
    install()
    os.makedirs(EDIT)
    made = save(EDIT, 3, 'UPLINK Mission 12', 12, 3)
    open(os.path.join(os.path.dirname(EDIT), 'UPLINK_START.RES'), 'wb').write(made)
    edit = save(EDIT, 2, 'MY MISSION', 4, 7)
    out = said('empty')
    check("the mission editor's play is emptied: the player's save in it is copied first, not the one the play began with",
          out == ['True'] and not os.path.exists(EDIT) and list(kept('Mission editor').values()) == [edit], (out, sorted(kept())))

    # ---- two copies of the game: a save of one never taken for the other's
    install()
    other, steam = at('GOG Games', 'Terra Nova FR', 'TNOVA'), at('steamapps', 'common', 'Terra Nova', 'TNOVA')
    saves = {}
    for g in (GAME, other, steam):
        if g != GAME:
            another(g)
        plays(g)
        saves[g] = save(g, 1, 'SKW', 5 + len(saves), 4)
        said('keep')
    check('three copies of the game: a folder for each', {f.split('/')[0]: b for f, b in kept().items()} == {'GOG': saves[GAME], 'GOG 2': saves[other], 'Steam': saves[steam]}, sorted(kept()))
    plays(other)
    said('keep')
    check('... the same one the next time', len(kept()) == 3, sorted(kept()))

    # ---- bad days: nothing stops, nothing half copied, no save touched, tried again
    class Held:
        """the file open in another program that shares nothing"""
        def __init__(self, f):
            self.k = ctypes.WinDLL('kernel32')
            self.k.CreateFileW.restype = ctypes.c_void_p
            self.h = ctypes.c_void_p(self.k.CreateFileW(ctypes.c_wchar_p(f), 0x80000000, 0, None, 3, 0, None))

        def __enter__(self):
            return self

        def __exit__(self, *a):
            self.k.CloseHandle(self.h)

    install()
    all3 = [save(GAME, n, 'SAVE %d' % n, n, n) for n in (1, 2, 3)]
    with Held(os.path.join(GAME, 'SAVE02.RES')):
        out = said('keep')
    check('a save held by another program: the others are copied, and it is said', out[0].startswith('NOT ALL') and out[1] ==
          'SAYS Some saves could not be copied (another program holds one). Uplink tries again at the next PLAY.' and sorted(kept('GOG').values()) == sorted([all3[0], all3[2]]), out)
    out = said('keep')
    check('... copied the next time', out[0].startswith('ALL ') and sorted(kept('GOG').values()) == sorted(all3), out)
    install()
    one = save(GAME, 1, 'SKW', 7, 1)
    open(at(*KEPT), 'w').close()                                # (its folder can't be made)
    was = tree()
    out = said('keep')
    check('the copies have no folder to go to: said, no save touched', out[0].startswith('NOT ALL') and 'could not be copied' in out[1] and tree() == was, out)
    check('... an update that tries this launcher goes on: exit code 0', update()[0] == 0)
    os.remove(at(*KEPT))
    with Held(os.path.join(GAME, 'SAVE01.RES')):
        out = update()
    check('... also with a save that is held', out[0] == 0 and kept('GOG') == {}, out)
    whole = save(GAME, 2, 'JUST NOW', 9, 1)
    f = os.path.join(GAME, 'SAVE02.RES')
    open(f, 'wb').write(whole[:len(whole) // 2])                # (the game is writing it: its end is not there yet)

    def rest():
        time.sleep(1)
        open(f, 'ab').write(whole[len(whole) // 2:])
    other = threading.Thread(target=rest)
    other.start()
    said('keep')
    other.join()
    check('a save that the game is writing right then: the whole one is copied', [kept('GOG')[n] for n in names('GOG', 2)] == [whole], names('GOG', 2))
    open(f, 'wb').write(whole[:100])
    os.utime(f, (NOON,) * 2)
    open(os.path.join(GAME, 'SAVE03.RES'), 'w').close()
    out = said('keep')
    check('a save cut short long ago is copied as it is, an empty one is not', [kept('GOG')[n] for n in names('GOG', 2)] == [whole, whole[:100]] and not names('GOG', 3) and out[0].startswith('ALL '), out)
    install()
    one = save(GAME, 1, 'SKW', 7, 1)
    said('keep')
    os.rename(at(*KEPT, 'GOG', names('GOG', 1)[0]), at(*KEPT, 'GOG', 'SAVE01 2091-01-01 00-00-00.RES'))
    newer = save(GAME, 1, 'SKW', 8, 3)
    said('keep')
    check('the clock was wrong for a while: the names stay in order', names('GOG', 1) == ['SAVE01 2091-01-01 00-00-00.RES', 'SAVE01 2091-01-01 00-00-01.RES'] and
          kept('GOG')[names('GOG', 1)[1]] == newer, names('GOG', 1))
    install()
    three = [save(GAME, n, 'SAVE %d' % n, n, n) for n in (1, 2, 3)]
    out = said('slow')
    took = [int(re.search(r'(\d+) ms', l).group(1)) for l in out if re.match('(NOT )?ALL ', l)]
    check("a drive that doesn't answer: not waited for, said", len(took) == 2 and out[0].startswith('NOT ALL') and took[0] < 1500 and "the drive doesn't answer" in out[1], out)
    check('... no second round is sent after it, and the first one ends well behind', len(took) == 2 and out[2].startswith('NOT ALL') and took[1] < 400 and
          out[-1] == 'copies of the saves (test): 3 saves, 3 new' and sorted(kept('GOG').values()) == sorted(three), out)
    install()
    ends = []
    for n in range(4):
        two = [save(GAME, k, 'SAVE %d' % k, 1 + n * 2 + k, n + k) for k in (1, 2)]
        both = [threading.Thread(target=lambda: ends.append(said('keep')[0])) for _ in range(2)]
        [t.start() for t in both]
        [t.join() for t in both]
    all_ = kept('GOG')
    check('two launchers at once, four times: each save is there, whole', all(e.startswith('ALL ') for e in ends) and len(ends) == 8 and len(set(all_.values())) == 8 and
          set(all_.values()) >= set(two) and all(re.match(COPY + '$', f) for f in all_), (ends, sorted(all_)))
    stray = [f for f in kept() if not re.search('/' + COPY + '$', f)]
    check('never a file left half made', not stray, stray)

    # ---- Saves > Copies
    def window(*args):
        """what the window lists: [slot, name, mission, saved on, place, readable, file], and the rest of what it said"""
        out = said('window', *args)
        return [l[5:].split('|') for l in out if l.startswith('COPY ')], [l for l in out if not l.startswith('COPY ')]

    def says(out):
        return (['nothing'] + [l[5:] for l in out if l.startswith('SAYS ')])[-1]

    install()
    rows, out = window()
    check('Saves has a button for the copies; none yet: said', rows == [] and says(out) == 'No copies yet.', out)
    save(GAME, 1, 'SKW', 12, 3)
    save(GAME, 3, 'L\u00c9A & NO\u00cbL', 7, 8)
    save(COOP, 2, 'WITH ANNA', 9, 5)
    said('keep')
    old = os.path.dirname(at(*KEPT, 'x'))
    os.rename(at(*KEPT, 'GOG', names('GOG', 1)[0]), os.path.join(old, 'SAVE01 2026-12-04 10-00-00.RES'))   # (as Delete puts one away)
    open(at(*KEPT, 'GOG', 'SAVE05 2026-12-01 10-00-00.RES'), 'w').write('not a save')
    os.utime(at(*KEPT, 'GOG', 'SAVE05 2026-12-01 10-00-00.RES'), (NOON,) * 2)
    rows, out = window()
    check('it lists them, the last saved first: slot, name, mission, date, where it is not the game in use', [r[:6] for r in rows] == [
          ['3', 'L\u00c9A & NO\u00cbL', 'mission 07', '2026-12-08 12:00:00', '', 'True'], ['2', 'WITH ANNA', 'mission 09', '2026-12-05 12:00:00', 'co-op', 'True'],
          ['1', 'SKW', 'mission 12', '2026-12-03 12:00:00', 'deleted', 'True'], ['5', '(unreadable)', '', '2026-11-30 12:00:00', '', 'False']], rows)
    check('... says over the list when they are made', any(l.startswith('TOP Uplink copies your saves before an update is installed') for l in out), out)
    check('... and Open the folder opens theirs', 'EXPLORER "%s"' % at(*KEPT) in out, out)
    was = tree()
    rows, out = window('GOG\\SAVE05 2026-12-01 10-00-00.RES')
    check('one that is not a save can be seen, not put back', 'PUT BACK grey' in out and says(out) == '' and tree() == was, out)

    install()
    his = {n: save(GAME, n, 'SAVE %d' % n, n, n) for n in (1, 2, 4)}
    said('keep')
    save(GAME, 2, 'UPLINK Mission 05', 5, 9)                    # (2.8.0's START AT wrote over it)
    was, copies_ = tree(), kept()
    rows, out = window('GOG\\' + names('GOG', 2)[0]) if names('GOG', 2) else ([], ['none'])
    f = os.path.join(GAME, 'SAVE03.RES')
    check('Put back: into the first empty slot, byte for byte, with its own date', os.path.exists(f) and data(f) == his[2] and int(os.path.getmtime(f)) == NOON + 2 * 86400 and
          says(out) == 'Put back in slot 3: SAVE 2.', out)
    check('... no other save changed, the copies stay', {k: v for k, v in tree().items() if not k.endswith('SAVE03.RES')} == was and kept() == copies_)
    check("... and the window of the saves shows it", any(l.startswith('SLOT 3  SAVE 2') for l in out), out)
    was = tree()
    rows, out = window('GOG\\' + names('GOG', 2)[0]) if names('GOG', 2) else ([], ['none'])
    check('... once more: it is there already, nothing written', says(out) == 'That save is there already, in slot 3.' and tree() == was, out)
    os.remove(f)
    rows, out = window('GOG\\' + names('GOG', 2)[0], 'open') if names('GOG', 2) else ([], ['none'])
    check('... with the game open: it says to start it again', says(out).endswith('The game is open: start it again to see it there.') and os.path.exists(f), out)
    os.remove(f)
    os.makedirs(f + '.new')                                     # (as in a folder that takes no new file)
    was = tree()
    rows, out = window('GOG\\' + names('GOG', 2)[0]) if names('GOG', 2) else ([], ['none'])
    os.rmdir(f + '.new')
    check("... the game's folder takes no file: said, the saves as they were", says(out).startswith('Not put back (') and says(out).endswith('Your saves are as they were.') and tree() == was, out)

    # the nine slots used
    install()
    lost = save(GAME, 3, 'LOST', 11, 1)
    said('keep')
    nine = {n: save(GAME, n, 'SAVE %d' % n, n, 2 + n) for n in range(1, 10)}
    pick = ('GOG\\' + names('GOG', 3)[0]) if names('GOG', 3) else 'none'
    was = tree()
    rows, out = window(pick, 'no')
    check('nine slots used: it asks before it takes the one the copy comes from; No: nothing changes', any(l.startswith('BOX All 9 save slots are used. /  / Put this save into slot 3?') for l in out) and tree() == was, out)
    rows, out = window(pick)
    check('... Yes: it is there, the one that was there is in the copies, the eight others as they were', data(os.path.join(GAME, 'SAVE03.RES')) == lost and nine[3] in kept('GOG').values() and
          all(data(os.path.join(GAME, 'SAVE%02d.RES' % n)) == nine[n] for n in nine if n != 3) and says(out) == 'Put back in slot 3: LOST.', out)
    check('... that one is on the disk in the copies before it leaves its slot (they can be on another drive than the game)', 'MOVE 10 SAVE03.RES > SAVE03' in out, out)
    if kept('GOG'):
        os.rename(at(*KEPT, pick), at(*KEPT, 'GOG', 'my best one.RES'))
    nine[3] = save(GAME, 3, 'SAVE 3 AGAIN', 3, 12)
    was = tree()
    rows, out = window('GOG\\my best one.RES')
    check('... a copy with a name of the player\'s own has no slot to go to: said, nothing changed', ['0', 'LOST', 'mission 11'] in [r[:3] for r in rows] and
          says(out) == 'All 9 save slots are used: free one first (Delete, in Saves).' and tree() == was, (rows, out))
    if kept('GOG'):
        shutil.rmtree(at(*KEPT, 'GOG'))
        open(at(*KEPT, 'GOG'), 'w').close()                     # (what is there can't be copied)
        open(os.path.join(at(*KEPT), 'SAVE03 2026-12-01 10-00-00.RES'), 'wb').write(lost)
    was = tree()
    rows, out = window('SAVE03 2026-12-01 10-00-00.RES')
    check('... no copy possible of the one that is there: not put back, nothing changed', says(out).startswith('Not put back (') and tree() == was, out)

    # co-op, another copy of the game
    install()
    save(GAME, 1, 'SKW', 12, 3)
    save(COOP, 2, 'WITH ANNA', 9, 5)
    said('keep')
    coop = save(COOP, 2, 'COOP Mission 03', 3, 9)
    pick = ('Co-op\\' + names('Co-op', 2)[0]) if names('Co-op', 2) else 'none'
    game = {k: v for k, v in tree().items() if k.startswith('GOG')}
    f, mark = os.path.join(COOP, 'SAVE03.RES'), os.path.join(COOP, 'DBOVERLAY_DEL_SAVE03.RES')
    open(mark, 'w').close()                                     # (a save deleted there in a co-op game)
    rows, out = window(pick)
    check("a co-op copy goes back to the co-op games, in a slot that is empty there and in the game, never into the game's folder", os.path.exists(f) and
          data(f) == kept().get(pick.replace('\\', '/')) and data(os.path.join(COOP, 'SAVE02.RES')) == coop and {k: v for k, v in tree().items() if k.startswith('GOG')} == game and
          says(out) == 'Put back in slot 3 of your co-op games: WITH ANNA.', out)
    check('... the mark of a save deleted there in a co-op game would hide it: it goes', not os.path.exists(mark))
    another(steam)
    plays(steam)
    pick = ('GOG\\' + names('GOG', 1)[0]) if names('GOG', 1) else 'none'
    rows, out = window(pick, 'no')
    check('a copy of another copy of the game: its line says which, it asks first', any(r[4] == 'GOG' for r in rows) and
          any(l.startswith('BOX This save comes from another copy of the game: / ' + GAME) for l in out) and not os.path.exists(os.path.join(steam, 'SAVE01.RES')), out)
    said('window', pick)
    check('... Yes: into the one in use', os.path.exists(os.path.join(steam, 'SAVE01.RES')))

    # ---- thousands of copies
    install()
    save(GAME, 1, 'SKW', 12, 3)
    said('keep')
    d = at(*KEPT, 'GOG')
    os.makedirs(d, exist_ok=True)
    for n in range(2000):
        open(os.path.join(d, 'SAVE0%d 2025-01-01 %02d-%02d-%02d.RES' % (1 + n % 9, n // 3600, n // 60 % 60, n % 60)), 'w').close()
    newer = save(GAME, 1, 'SKW', 13, 4)
    out = said('keep')
    ms = int(re.search(r'(\d+) ms', out[0] + ' 99999 ms').group(1))
    check('two thousand copies there: the round is quick, and still finds the newest', out[0].startswith('ALL ') and ms < 3000 and [kept('GOG')[f] for f in names('GOG', 1)][-1] == newer, out)
    rows, more = window()
    opened = int(re.search(r'OPENED (\d+) ms', '\n'.join(more) + '\nOPENED 99999 ms').group(1))
    check('... the window lists them all', len(rows) == 2002, (len(rows), opened))
    print('      (the round: %d ms; the window with every line read: %d ms)' % (ms, opened))

    # ---- where the launcher calls it
    def body(head):
        i = src.index(head)
        return src[i:src.index('\n    }', i)]

    live, back = body('static void Live(bool host, int playMission'), body('static void UpdRollbackCore()')
    first = src[src.index('static void Main()'):]
    check("PLAY and HOST: before the update and before START AT's save; again after the game", 0 < live.find('KeepCopies(Game()') < live.find('Install(host') < live.find('MakeSave(') < live.rfind('KeepCopies('), live.find('KeepCopies('))
    check('the first start of a version: before the window is made', 0 < first.find('KeepCopies(') < first.find('        Build();'))
    check('going back to an older version: before anything changes place', 0 < back.find('KeepCopies(') < back.find('URen('))
    away = body('static bool SaveAway(' if 'static bool SaveAway(' in src else 'static bool Saves(string why')
    check('a save deleted, or back in its slot when the other one could not be written: on the disk first too', 'MoveSave(f, to)' in away and 'File.Move(' not in away and
          body('static string PutBack(').count('MoveSave(') == 2 and 'File.Move(' not in body('static string PutBack('))
finally:
    shutil.rmtree(work, ignore_errors=True)

print('test_launcher_copies: %s' % ('all passed' if not fails else '%d failed' % fails))
sys.exit(1 if fails else 0)

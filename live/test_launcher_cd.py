# Checks of the launcher's "Set up a CD copy" (TerraNovaUplink.cs, the CD copy region): the parts that need no game
# and no window, taken from TerraNovaUplink.cs and built with the .NET Framework's csc into a folder under TEMP.
#   python live/test_launcher_cd.py
# Always: made-up files only (a small ISO 9660 image written here, as 2048-byte sectors, raw 2352 MODE1 and MODE2,
# and garbage; made-up exes and zips; TN.CFG texts; the conf files; folder trees shaped like the official DOSBox Staging
# zip, GOG's 1.08 and Steam's editions). The test program runs through live/silent_exe.py: nothing can show on a screen.
# With real files (never in the repository), each when set, else skipped:
#   UPLINK_CD_IMG    = the English CD as a raw .img (2352): converted, its ISO must be SHA-256 c26bc5a5...
#   UPLINK_CD_PATCH  = tnv109.zip (the official 1.09 patch): its exe must come out
#   UPLINK_CD_EXES   = a folder with EN108.EXE, EN.EXE (1.09), FR_CD.EXE: each must be classed (with UPLINK_TNP)
#   UPLINK_TNP       = the TNPlus.exe PLAY starts: its hash list classes the exes
#   UPLINK_CD_TNOVA  = the English install made from that CD (TNOVA, any level): what a copy adds, language match
#   UPLINK_CD_FR_ISO = the French CD as a 2048-byte ISO: recognised, its exe taken, an English install refused with it
#   UPLINK_DOSBOX    = a DOSBox Staging exe: its version must read 0.82 or later
# (exit 0 = all passed or skipped; no csc = skipped)
import hashlib, io, os, re, shutil, struct, subprocess, sys, tempfile, zipfile
import silent_exe

HERE = os.path.dirname(os.path.abspath(__file__))
L = os.path.join(HERE, '..', 'launcher')
CSC = os.path.join(os.environ.get('WINDIR', r'C:\Windows'), 'Microsoft.NET', 'Framework64', 'v4.0.30319', 'csc.exe')
fails = 0


def check(name, ok):
    global fails
    print(('ok    ' if ok else 'FAIL  ') + name)
    if not ok:
        fails += 1


up = open(os.path.join(L, 'TerraNovaUplink.cs'), 'rb').read()
co = open(os.path.join(L, 'TerraNovaCoop.cs'), 'rb').read()
check('TerraNovaUplink.cs and TerraNovaCoop.cs byte-identical', up == co)
src = up.decode('utf-8').replace('\r\n', '\n')
a = src.index('// A COPY FROM THE PLAYER\'S OWN CD')
region = src[a:src.index('// RELEASE CHANNELS (since 2.7.1)')]
pure = region[region.index('static partial class Uplink\n{\n') + len('static partial class Uplink\n{\n'):region.index('    // the folder picker / the file picker')]
urls = sorted(set(re.findall(r'https?://[^\s"]+', region)))
urls = [u for u in urls if u != 'https://github.com/']                  # (the launcher's own README: "https://github.com/" + UPLINK_REPO)
check('only the two pages are linked (the patch page, DOSBox Staging\'s), and the README', urls == ['https://www.dosbox-staging.org/download/windows/',
                                                                                     'https://www.patches-scrolls.de/patch/4169/7/'])
check('the README link is the launcher\'s own', region.count('"https://github.com/"') == region.count('"https://github.com/" + UPLINK_REPO + "#quick-start"'))
check('nothing downloaded from the CD code (no WebClient / Download)', 'WebClient' not in region and 'Download(' not in region and 'UFetch' not in region)
check('the owner\'s byte is nowhere in the CD code', 'FR_ODD_BYTE' not in region and '0XC3' not in region.upper() and 'E093C' not in region.upper())
check('no "abandon" word', 'abandon' not in region.lower())
check('the cards offer the helper, never for a Steam or GOG copy', 'failCd' in src and 'bool cd = copy && CdStore(Game()) == null;' in src
      and 'bool[] on = { failMode != null, true, !copy, repair, copy, cd };' in src)
ns = src[src.index('static FailInfo NoStartInfo('):src.index('static FailInfo NoStartInfo(') + 1200]
check('the cards promise nothing never tried ("can prepare a copy from your own CD", only for copies not from Steam or GOG)',
      'makes one that works' not in src and 'puts in the right one' not in src and 'Set up a CD copy can prepare a copy from your own CD.' in ns
      and 'CdStore(Game()) == null ?' in ns)
check('the patch step says where to click and where the zip is', 'click \\"patch 1.09\\", then Download; then Pick the zip in your Downloads' in region)
for doc in ('COOP.md', 'COOP.fr.md'):
    d = open(os.path.join(HERE, '..', doc), encoding='utf-8').read()
    check('%s promises no co-op with a CD copy (never tried)' % doc, 'plays co-op too' not in d and 'joue aussi en coop' not in d)
check('Change offers the helper', 'if (l[i] == CD_ITEM) { CdHelpOpen(); return; }' in src)
check('the screen says "your CD"', '"4   Your CD"' in region and 'image Windows mounted' in region)

if not os.path.exists(CSC):
    print('skip: no csc (%s)' % CSC)
    sys.exit(1 if fails else 0)

helpers = [re.search(r'(?m)^    const long EN_EXE = \d+;.*$', src).group(0), re.search(r'(?m)^    const long FR_EXE = \d+;.*$', src).group(0),
           re.search(r'(?m)^    const int FR_ODD_BYTE = .*$', src).group(0), re.search(r'(?m)^    static string Hex\(byte\[\] b\).*$', src).group(0),
           re.search(r'(?m)^    static bool IsGame\(string d\).*$', src).group(0), re.search(r'(?m)^    static bool IsSteam\(string d\).*$', src).group(0)]
for sig in ('    static string ShaOf(byte[] b)', '    static bool TnpKnows(byte[] tnp, byte[] exe)', '    static bool HasUtf16(byte[] b, string s)',
            '    static bool CanStart(string d)', '    static bool IsOldGog(string d)'):
    i = src.index(sig)
    helpers.append(src[i:src.index('\n    }\n', i) + 6])
main = r'''
    static void Log(string s) { Console.Error.WriteLine("log: " + s); }
    static void Main(string[] a)
    {
        string why;
        switch (a[0])
        {
            case "kind": Console.WriteLine(CdExeKind(File.ReadAllBytes(a[1]), a.Length > 2 ? File.ReadAllBytes(a[2]) : null)); break;
            case "scr": foreach (string[] f in CdScr(File.ReadAllText(a[1]))) Console.WriteLine(string.Join("|", f)); break;
            case "level": Console.WriteLine(CdLevel(File.ReadAllText(a[1]))); break;
            case "level2": Console.Write(CdLevel2(File.ReadAllText(a[1]))); break;
            case "tnbat": Console.Write(CD_TN_BAT); break;
            case "mix": Console.WriteLine(CdMixWhy(File.ReadAllBytes(a[1]), File.ReadAllBytes(a[2])) ?? "match"); break;
            case "missing":
                using (CdSrc c = CdOpenFile(a[1], out why))
                    foreach (KeyValuePair<IsoEntry, string> m in CdMissing(c, a[2])) Console.WriteLine(m.Value + "|" + m.Key.Size);
                break;
            case "addmissing":
                using (CdSrc c = CdOpenFile(a[1], out why))
                {
                    long d = 0;
                    foreach (KeyValuePair<IsoEntry, string> m in CdMissing(c, a[2])) IsoCopyFile(c, m.Key, Path.Combine(a[2], m.Value), ref d, null);
                    Console.WriteLine(d);
                }
                break;
            case "isoget": using (CdSrc c = CdOpenFile(a[1], out why)) File.WriteAllBytes(a[3], IsoBytes(c, a[2])); break;
            case "isobytes":
                using (CdSrc c = CdOpenFile(a[1], out why)) { byte[] b = IsoBytes(c, a[2]); Console.WriteLine(b == null ? "null" : b.Length + " " + ShaOf(b)); }
                break;
            case "patch": { byte[] x = CdPatchExe(a[1], out why); Console.WriteLine(x != null ? "ok " + ShaOf(x) : "no " + why); break; }
            case "layout": using (FileStream s = File.OpenRead(a[1])) { int off; int r = CdLayout(s, out off); Console.WriteLine(r + " " + off); } break;
            case "datafile": Console.WriteLine(CdDataFile(a[1], out why) ?? "null " + why); break;
            case "iso":
                using (CdSrc c = CdOpenFile(a[1], out why))
                {
                    if (c == null) { Console.WriteLine("null " + why); break; }
                    long last = 0; int calls = 0;
                    string sha = CdWriteIso(c, c.Sectors, a[2], delegate(long d) { calls++; bool up = d > last; last = d; return up; });
                    Console.WriteLine(sha + " " + c.Raw + " " + c.Off + " " + c.Sectors + " " + last + " " + (calls > 0 ? "progress" : "none"));
                }
                break;
            case "isocancel":
                using (CdSrc c = CdOpenFile(a[1], out why)) Console.WriteLine(CdWriteIso(c, c.Sectors, a[2], delegate(long d) { return false; }) ?? "stopped");
                break;
            case "nottn": using (CdSrc c = CdOpenFile(a[1], out why)) Console.WriteLine(c == null ? "null " + why : CdNotTn(c) ?? "ok"); break;
            case "movie":
                using (CdSrc c = CdOpenFile(a[1], out why)) Console.WriteLine(CdCopyDir(c, "MOVIE", a[2], null) + " " + IsoDirBytes(c, "MOVIE") + " " + IsoBlocks(c));
                break;
            case "conf": Console.Write(CdConfMain() + "=====\n" + CdConfLaunch() + "=====\n" + CdConfPortable()); break;
            case "cfg": Console.Write(CdFixCfg(File.ReadAllText(a[1]))); break;
            case "dosver": { Version v = CdDosboxVer(a[1]); Console.WriteLine(v == null ? "none" : v.ToString(3) + (v >= CD_DOSBOX_MIN ? " ok" : " old")); break; }
            case "dosexe": Console.WriteLine(CdDosboxExe(a[1]) ?? "none"); break;
            case "install": Console.WriteLine(CdInstallIn(a[1]) ?? "none"); break;
            case "tree": { long d = 0; Console.WriteLine(CdCopyTree(a[1], a[2], a[3] == "1", ref d, null) + " " + d + " " + CdTreeBytes(a[1], a[3] == "1")); break; }
            case "store": Console.WriteLine(CdStore(a[1]) ?? "none"); break;
            case "short": using (CdSrc c = CdOpenFile(a[1], out why)) Console.WriteLine(c == null ? "null " + why : CdNotTn(c) ?? CdShort(c) ?? "whole"); break;
            case "cfgbytes": File.WriteAllBytes(a[2], CdCfgBytes(File.ReadAllBytes(a[1]))); break;
            case "dosboxcopy": { long d = 0; Console.WriteLine(CdCopyDosbox(CdDosboxExe(a[1]), a[2], ref d, null)); break; }
            case "cdinstall": Console.WriteLine(CdInstall(a[1]) ? "cd" : "no"); break;
            case "place": Console.WriteLine(CdPlaceBad(a[1], a[2] == "-" ? null : a[2], a[3] == "-" ? null : a[3]) ?? "ok"); break;
            case "target": Console.WriteLine(CdDefaultTarget(a[1], d => a[2] == "1", t => CdPlaceBad(t, a[3] == "-" ? null : a[3], null))); break;
        }
    }
'''
tmp = os.path.realpath(tempfile.mkdtemp(prefix='uplink_test_cd_'))  # long names: GitHub's TEMP is C:\Users\RUNNER~1\..., and .NET's GetFullPath expands it
try:
    builds = []

    def build():
        d = os.path.join(tmp, 'b%d' % len(builds)); os.makedirs(d)
        cs = os.path.join(d, 't.cs')
        open(cs, 'w', encoding='utf-8').write('using System;\nusing System.Collections.Generic;\nusing System.Diagnostics;\nusing System.Globalization;\n'
                                               'using System.IO;\nusing System.IO.Compression;\nusing System.Runtime.InteropServices;\nusing System.Text;\n'
                                               'using System.Text.RegularExpressions;\nstatic class Uplink\n{\n' + '\n'.join(helpers) + '\n' + pure + main + '}\n')
        exe = os.path.join(d, 't.exe')
        r = subprocess.run([CSC, '/nologo', '/r:System.IO.Compression.dll', '/out:' + exe, cs], capture_output=True, text=True, timeout=300,
                           creationflags=silent_exe.CREATE_NO_WINDOW)
        builds.append(r.returncode)
        if r.returncode:
            print(r.stdout[-3000:])
        return exe if r.returncode == 0 and os.path.exists(exe) else None
    prog = silent_exe.Runner(build)
    check('the CD code builds on its own (csc)', prog.exe is not None)
    if not prog.exe:
        sys.exit(1)
    silent_exe.check_prove(check, prog.exe)
    silent_exe.check_retry(check, prog, ['tnbat'])

    def run(*args):
        return prog(list(args)).stdout.strip()

    def runb(*args):
        return prog(list(args), text=False).stdout

    def put(name, data, mode='wb'):
        p = os.path.join(tmp, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, mode).write(data)
        return p

    sha = lambda d: hashlib.sha256(d).hexdigest()

    # ---- a small ISO 9660 image: root with __FF.EXE, DATA\RESMISS.RES, MAPS, MOVIE (two files, one over 2 sectors), SOUND, SPEECH
    def dirrec(name, lba, size, isdir):
        n = name.encode('ascii')
        ln = 33 + len(n) + (1 - len(n) % 2)
        r = struct.pack('<BBII', ln, 0, lba, 0) + struct.pack('>I', lba)[0:0]
        r = bytes([ln, 0]) + struct.pack('<I', lba) + struct.pack('>I', lba) + struct.pack('<I', size) + struct.pack('>I', size) + bytes(7) + \
            bytes([2 if isdir else 0, 0, 0]) + struct.pack('<H', 1) + struct.pack('>H', 1) + bytes([len(n)]) + n
        return r + bytes(ln - len(r))

    # (the CD's copy list, as INSTALL.SCR writes it: source, name, destination, new name, flags, lowest install level)
    SCR = ('// Install script\r\n\r\n"", "", "\\data", "", 4, 0\r\n"", "", "\\speech", "", 4, 0\r\n\r\n"", "__ff.exe", "", "", 0, 2\r\n'
           '"\\instdata\\", "realtn.bat", "", "tn.bat", 0, 0\r\n"\\data\\", "resmiss.res", "\\data", "", 0, 0\r\n'
           '"\\data\\", "resgame.res", "\\data", "", 0, 0\r\n"\\data\\", "resbase.res", "\\data", "", 0, 1\r\n'
           '"\\speech\\", "resbrk01.res", "\\speech", "", 0, 2\r\n"\\sound", "x.res ", "\\sound", "", 0, 0\r\n'
           '"..\\", "evil.res", "\\..\\..", "", 0, 0\r\n"\\data\\", "abs.res", "c:\\windows", "", 0, 0\r\n')

    def make_iso(tn=True):
        files = {'__FF.EXE': bytes((i * 31 + 7) & 0xFF for i in range(3000)), 'DATA/RESMISS.RES': b'LG Res File v2' + bytes(100),
                 'MOVIE/A.SMK': bytes((i * 3) & 0xFF for i in range(5000)), 'MOVIE/B.SMK': b'B' * 10, 'SOUND/X.RES': b'x', 'SPEECH/Y.RES': b'y',
                 'INSTALL.SCR': SCR.encode('ascii'), 'DATA/RESGAME.RES': b'game', 'DATA/RESBASE.RES': bytes(range(256)) * 20,
                 'SPEECH/RESBRK01.RES': b's1' * 1500, 'MAPS/MAP1.RES': b'm', 'INSTDATA/REALTN.BAT': b'@echo off\r\n'}
        dirs = ['DATA', 'INSTDATA', 'MAPS', 'MOVIE', 'SOUND', 'SPEECH'] if tn else ['DATA', 'SOUND']
        if not tn:
            files = {k: v for k, v in files.items() if k.split('/')[0] in dirs + ['__FF.EXE']}
        lba = {'': 18}
        nxt = 19
        for d in dirs:
            lba[d] = nxt; nxt += 1
        flba = {}
        for k, v in files.items():
            flba[k] = nxt; nxt += (len(v) + 2047) // 2048
        total = nxt + 2
        img = bytearray(total * 2048)

        def dirblock(me, parent, entries):
            b = dirrec('\0', lba[me], 2048, True) + dirrec('\1', lba[parent], 2048, True)
            for e in entries:
                b += e
            return b
        root = [dirrec(d, lba[d], 2048, True) for d in dirs] + [dirrec(k + ';1', flba[k], len(v), False) for k, v in files.items() if '/' not in k]
        img[18 * 2048:18 * 2048 + 2048] = dirblock('', '', root).ljust(2048, b'\0')
        for d in dirs:
            ents = [dirrec(k.split('/')[1] + ';1', flba[k], len(v), False) for k, v in files.items() if k.startswith(d + '/')]
            img[lba[d] * 2048:lba[d] * 2048 + 2048] = dirblock(d, '', ents).ljust(2048, b'\0')
        for k, v in files.items():
            img[flba[k] * 2048:flba[k] * 2048 + len(v)] = v
        pvd = bytearray(2048)
        pvd[0] = 1; pvd[1:6] = b'CD001'; pvd[6] = 1
        pvd[80:84] = struct.pack('<I', total); pvd[84:88] = struct.pack('>I', total)
        pvd[128:130] = struct.pack('<H', 2048); pvd[130:132] = struct.pack('>H', 2048)
        pvd[156:156 + 34] = dirrec('\0', 18, 2048, True)
        img[16 * 2048:17 * 2048] = pvd
        term = bytearray(2048); term[0] = 255; term[1:6] = b'CD001'; term[6] = 1
        img[17 * 2048:18 * 2048] = term
        return bytes(img), files

    def raw(iso, mode):
        out = bytearray()
        for n in range(len(iso) // 2048):
            s = bytearray(2352)
            s[1:11] = b'\xff' * 10
            s[12:15] = bytes([n // 4500, (n // 75) % 60, n % 75])
            s[15] = mode
            o = 16 if mode == 1 else 24
            s[o:o + 2048] = iso[n * 2048:(n + 1) * 2048]
            s[o + 2048:] = bytes([(n * 7) & 0xFF]) * (2352 - o - 2048)   # (EDC / ECC: anything, not read)
            out += s
        return bytes(out)

    iso, files = make_iso()
    p2048 = put('cd/game.iso', iso)
    p2352 = put('cd/game.img', raw(iso, 1))
    pmode2 = put('cd/game_m2.bin', raw(iso, 2))
    pnoext = put('cd/disc_no_extension', raw(iso, 1))
    pmdf = put('cd/disc.mdf', iso)
    pjunk = put('cd/junk.iso', bytes((i * 131 + 17) & 0xFF for i in range(len(iso) * 2)))
    pcomp = put('cd/disc.nrg', b'NER5' + bytes(len(iso)))
    other, _ = make_iso(tn=False)
    pother = put('cd/other.iso', other)
    check('layout by content: 2048', run('layout', p2048) == '2048 0')
    check('layout by content: raw 2352 MODE1 (.img)', run('layout', p2352) == '2352 16')
    check('layout by content: raw 2352 MODE2 form 1 (.bin)', run('layout', pmode2) == '2352 24')
    check('layout by content: no extension', run('layout', pnoext) == '2352 16')
    check('layout by content: an .mdf that holds 2048 sectors', run('layout', pmdf) == '2048 0')
    check('layout: garbage is none', run('layout', pjunk) == '0 0')
    check('layout: a compressed image is none', run('layout', pcomp) == '0 0')
    check('a short file is none, no error', run('layout', put('cd/short.iso', b'CD001' * 10)) == '0 0')
    for name, p in (('2048', p2048), ('2352', p2352), ('MODE2', pmode2)):
        out = os.path.join(tmp, 'out_%s.iso' % name)
        got = run('iso', p, out).split()
        check('%s -> ISO: the same bytes as the 2048 image (SHA-256 back = the file\'s)' % name,
              len(got) == 6 and got[0] == sha(iso) and open(out, 'rb').read() == iso)
        check('%s -> ISO: progress said, up to every sector' % name, len(got) == 6 and got[4] == str(len(iso) // 2048) and got[5] == 'progress')
    check('a cancelled conversion says so', run('isocancel', p2352, os.path.join(tmp, 'cancel.iso')) == 'stopped')
    check('an existing ISO is never overwritten', run('iso', p2048, os.path.join(tmp, 'out_2048.iso')) == '')
    check('the Terra Nova CD is recognised (2048)', run('nottn', p2048) == 'ok')
    check('the Terra Nova CD is recognised (2352)', run('nottn', p2352) == 'ok')
    check('another CD is refused, with the reason', run('nottn', pother).startswith('This isn\'t the Terra Nova CD (no MAPS'))
    check('garbage: "mount it as a drive, or use the disc"', 'mount it as a drive, or use the disc' in run('nottn', pjunk))
    mv = os.path.join(tmp, 'movie_out')
    got = run('movie', p2352, mv).split()
    check('MOVIE read from the image: both files, same bytes',
          got[:1] == ['True'] and sorted(os.listdir(mv)) == ['A.SMK', 'B.SMK'] and open(os.path.join(mv, 'A.SMK'), 'rb').read() == files['MOVIE/A.SMK']
          and open(os.path.join(mv, 'B.SMK'), 'rb').read() == files['MOVIE/B.SMK'])
    check('MOVIE bytes and volume size read', got[1:] == [str(5010), str(len(iso) // 2048)])
    open(os.path.join(mv, 'B.SMK'), 'wb').write(b'mine')
    run('movie', p2352, mv)
    check('a MOVIE file already there is kept', open(os.path.join(mv, 'B.SMK'), 'rb').read() == b'mine')
    # .cue / .ccd next to the data
    cue = put('cd/game.cue', 'FILE "game.img" BINARY\r\n  TRACK 01 MODE1/2352\r\n    INDEX 01 00:00:00\r\n', 'w')
    check('.cue: the data file it names', os.path.normcase(os.path.normpath(run('datafile', cue))) == os.path.normcase(os.path.normpath(p2352)))
    check('.cue: the ISO made through it is right', run('iso', cue, os.path.join(tmp, 'cue.iso')).split()[:1] == [sha(iso)])
    ccd = put('cd/game.ccd', '[CloneCD]\r\nVersion=3\r\n', 'w')
    check('.ccd: the .img next to it', os.path.normcase(os.path.normpath(run('datafile', ccd))) == os.path.normcase(os.path.normpath(p2352)))
    multi = put('cd/multi.cue', 'FILE "a.bin" BINARY\r\n TRACK 01 MODE1/2352\r\nFILE "b.bin" BINARY\r\n TRACK 02 AUDIO\r\n', 'w')
    check('.cue with several files: mount it', run('datafile', multi) == 'null Several files: mount the image as a drive, or use the disc')

    # ---- exes and the patch
    EN = 1856641
    fake = put('exe/x.exe', b'MZ' + bytes(100))
    check('an unknown exe is "other"', run('kind', fake) == 'other')
    pz = os.path.join(tmp, 'exe', 'notpatch.zip')
    with zipfile.ZipFile(pz, 'w') as z:
        z.writestr('__FF.EXE', bytes(EN))
        z.writestr('TNV109.TXT', 'text')
    check('a zip without the 1.09 exe is refused', run('patch', pz).startswith('no That zip has no 1.09 exe'))
    check('another file is refused', run('patch', fake).startswith('no That file isn\'t the official 1.09 patch'))
    check('a missing file is refused, no crash', run('patch', os.path.join(tmp, 'nothing.zip')).startswith('no That file can\'t be read'))

    # ---- exes through TN+'s own hash list (TnpKnows), never a list of ours
    exe_a, exe_b = put('exe/a.exe', b'MZ' + bytes(range(256)) * 9), put('exe/b.exe', b'MZ' + bytes(300))
    tnp_fake = put('exe/TNPlus.exe', b'MZ junk ' + sha(open(exe_a, 'rb').read()).encode('utf-16-le') + b' junk')
    check('an exe TN+ names is "known" (whatever it is)', run('kind', exe_a, tnp_fake) == 'known')
    check('an exe TN+ does not name is "other"', run('kind', exe_b, tnp_fake) == 'other')

    # ---- the CD's copy list and what a Minimal / Normal install lacks
    scr = run('scr', put('cd/INSTALL.SCR', SCR.encode('ascii'))).splitlines()
    check('INSTALL.SCR: files with their TNOVA path and level, folders and paths out of TNOVA left out',
          scr == ['__FF.EXE|__FF.EXE|2', 'INSTDATA/REALTN.BAT|TN.BAT|0', 'DATA/RESMISS.RES|DATA\\RESMISS.RES|0', 'DATA/RESGAME.RES|DATA\\RESGAME.RES|0',
                  'DATA/RESBASE.RES|DATA\\RESBASE.RES|1', 'SPEECH/RESBRK01.RES|SPEECH\\RESBRK01.RES|2', 'SOUND/X.RES|SOUND\\X.RES|0'])
    mini = os.path.join(tmp, 'mini', 'TNOVA')                            # a Minimal install: level 0 files only, no exe
    put('mini/TNOVA/TN.CFG', b'sound_path c:\\tnova\\sound+D:\\sound\r\ntarg_dir c:\\tnova\r\ncd_dir D:\r\ninstall_level 0\r\n')
    put('mini/TNOVA/_TN.BAT', b'@echo off\r\nD:\\__ff.exe %1 %2 %3 %4 %5 %6\r\n'); put('mini/TNOVA/TN.BAT', b'x')
    put('mini/TNOVA/DATA/RESMISS.RES', files['DATA/RESMISS.RES']); put('mini/TNOVA/DATA/RESGAME.RES', b'game'); put('mini/TNOVA/SOUND/X.RES', b'x')
    os.makedirs(os.path.join(mini, 'SPEECH'), exist_ok=True)
    check('a Minimal install (no exe) is accepted', run('install', os.path.dirname(mini)) == mini)
    check('its level is read: 0', run('level', os.path.join(mini, 'TN.CFG')) == '0')
    got = run('missing', p2352, mini).splitlines()
    check('Minimal: the copy adds the level 1 and 2 files from the CD (not the exe: its own step)',
          got == ['DATA\\RESBASE.RES|%d' % len(files['DATA/RESBASE.RES']), 'SPEECH\\RESBRK01.RES|%d' % len(files['SPEECH/RESBRK01.RES'])])
    run('addmissing', p2352, mini)
    check('Minimal: the files added are the CD\'s, byte for byte', open(os.path.join(mini, 'DATA', 'RESBASE.RES'), 'rb').read() == files['DATA/RESBASE.RES']
          and open(os.path.join(mini, 'SPEECH', 'RESBRK01.RES'), 'rb').read() == files['SPEECH/RESBRK01.RES'])
    check('Minimal: nothing left to add after that', run('missing', p2048, mini) == '')
    check('nothing written outside TNOVA (a path out of it in the list is ignored)', not os.path.exists(os.path.join(tmp, 'evil.res')) and
          not any(f.lower() == 'evil.res' for r, _, fs in os.walk(tmp) for f in fs))
    lv = runb('level2', os.path.join(mini, 'TN.CFG'))
    check('TN.CFG: install_level 0 -> 2, nothing else', lv == b'sound_path c:\\tnova\\sound+D:\\sound\r\ntarg_dir c:\\tnova\r\ncd_dir D:\r\ninstall_level 2\r\n')
    lv = runb('level2', put('cfg/nolevel.cfg', b'cd_dir D:\r\n'))
    check('TN.CFG without install_level: install_level 2 added', lv == b'cd_dir D:\r\ninstall_level 2\r\n')
    check('_TN.BAT: the copy\'s own exe', runb('tnbat') == b'@echo off\r\nc:\\tnova\\__ff.exe %1 %2 %3 %4 %5 %6\r\n')
    check('the CD\'s exe read from the image', run('isobytes', p2352, '__FF.EXE') == '3000 ' + sha(files['__FF.EXE']))
    en_m, fr_m = put('mix/en.res', bytes(8312)), put('mix/fr.res', b'f' * 8336)
    check('same DATA file: they match', run('mix', en_m, en_m) == 'match')
    check('English install, French CD: refused in one line', run('mix', en_m, fr_m) == 'English game, French CD: use the CD it came from')
    check('French install, English CD: refused', run('mix', fr_m, en_m) == 'French game, English CD: use the CD it came from')
    check('another difference: refused', run('mix', en_m, put('mix/x.res', bytes(8311) + b'x')) == 'This CD doesn\'t match your game\'s files')

    # ---- TN.CFG
    steam = 'digi_num 3\r\nmidi_num 3\r\nsound_path c:\\tnova\\sound+D:\\sound\r\ntarg_dir c:\\tnova\r\ncd_dir D:\r\ninstall_level 2\r\n'
    got = runb('cfg', put('cfg/a.cfg', steam.encode(), 'wb'))
    check('TN.CFG already C:\\TNOVA and D: is left as it is', got == steam.encode())
    other_cfg = ('digi_num 3\r\nsound_path C:\\GAMES\\TNOVA\\sound+E:\\sound\r\nmovie_path c:\\games\\tnova\\movie+E:\\movie\r\ntarg_dir C:\\GAMES\\TNOVA\r\n'
                 'maps_path c:\\games\\tnova\\maps+E:\\maps\r\ncd_dir E:\r\ninstall_level 2\r\njoystick 3\r\nmidi_io 544\r\n')
    want = ('digi_num 3\r\nsound_path c:\\tnova\\sound+D:\\sound\r\nmovie_path c:\\tnova\\movie+D:\\movie\r\ntarg_dir c:\\tnova\r\n'
            'maps_path c:\\tnova\\maps+D:\\maps\r\ncd_dir D:\r\ninstall_level 2\r\njoystick 3\r\nmidi_io 544\r\n')
    got = runb('cfg', put('cfg/b.cfg', other_cfg.encode(), 'wb'))
    check('TN.CFG of C:\\GAMES\\TNOVA with the CD on E: -> C:\\TNOVA and D:, nothing else', got == want.encode())

    # ---- the conf files (TN+ reads cpu_cycles in the main one; the launcher the imgmount line of the launch one)
    main_c, launch_c, port_c = run('conf').split('=====\n')
    check('main conf: cpu_cycles as TN+ reads it', re.search(r'(?m)^\s*cpu_cycles\s*=\s*(\S+)', main_c) is not None)
    check('main conf: SB16 at 220 / 7 / 1 / 5, S3 SVGA', all(k in main_c for k in ('sbtype = sb16', 'sbbase = 220', 'irq = 7', 'dma = 1', 'hdma = 5', 'machine = svga_s3')))
    check('main conf: our own text (no Nightdive comment)', 'nightdive' not in main_c.lower() and main_c.startswith('# Terra Nova on DOSBox Staging'))
    check('launch conf: C: = the copy, D: = _ISO\\TNF108.ISO, the game started from C:\\TNOVA',
          [l for l in launch_c.splitlines() if not l.startswith('#')] == ['[autoexec]', 'mount C ".."', 'imgmount D "..\\_ISO\\TNF108.ISO" -t iso -fs iso',
                                                                         'C:', 'CD \\TNOVA', 'CLS', 'CALL TN.BAT', 'EXIT'])
    check('launch conf: one imgmount line, as the launcher reads it', len(re.findall(r'(?m)^\s*imgmount\s', launch_c)) == 1)
    check('portable conf: comments only', all(l.startswith('#') for l in port_c.splitlines() if l.strip()))

    # ---- the player's folders
    inst = os.path.join(tmp, 'player', 'TerraNov')
    put('player/TerraNov/TNOVA/TN.CFG', b'x'); put('player/TerraNov/TNOVA/__FF.EXE', b'x'); put('player/TerraNov/TNOVA/UNIVBE.DRV', b'vbe')
    put('player/TerraNov/TNOVA/DATA/RESMISS.RES', b'r'); put('player/TerraNov/TNOVA/SAVE01.RES', b's')
    check('install found from its parent', run('install', inst) == os.path.join(inst, 'TNOVA'))
    check('install found from TNOVA itself', run('install', os.path.join(inst, 'TNOVA')) == os.path.join(inst, 'TNOVA'))
    check('no install in another folder', run('install', tmp) == 'none')
    to = os.path.join(tmp, 'copy', 'TNOVA')
    got = run('tree', os.path.join(inst, 'TNOVA'), to, '0').split()
    check('TNOVA copied without UNIVBE.DRV, saves kept', sorted(os.listdir(to)) == ['DATA', 'SAVE01.RES', 'TN.CFG', '__FF.EXE'] and got[0] == 'True' and got[1] == got[2])
    dos = os.path.join(tmp, 'DOSBox Staging')
    for f, d in (('dosbox.exe', b'MZ'), ('SDL2.dll', b'd'), ('unins000.exe', b'u'), ('unins000.dat', b'u'), ('dosbox-staging.conf', b'[sdl]'),
                 ('resources/drives/y.conf', b'y'), ('capture/shot.png', b'p'), ('stderr.txt', b'e')):
        put(os.path.join('DOSBox Staging', f), d)
    check('DOSBox exe: dosbox.exe (official name)', run('dosexe', dos) == os.path.join(dos, 'dosbox.exe'))
    zipdir = os.path.join(tmp, 'unzipped')
    put('unzipped/dosbox-staging-windows-x64-v0.83.1/dosbox.exe', b'MZ')
    check('DOSBox exe: one folder down (an unzipped zip)', run('dosexe', zipdir) == os.path.join(zipdir, 'dosbox-staging-windows-x64-v0.83.1', 'dosbox.exe'))
    to = os.path.join(tmp, 'copy', '_DOSBOX')
    run('tree', dos, to, '1')
    got = sorted(os.path.relpath(os.path.join(r, f), to).replace('\\', '/') for r, _, fs in os.walk(to) for f in fs)
    check('DOSBox copied without its exe (written as dosbox-staging.exe apart), uninstaller, own conf, captures, logs',
          got == ['SDL2.dll', 'resources/drives/y.conf'])
    check('a made-up exe has no DOSBox version', run('dosver', fake) == 'none')

    # ---- the official DOSBox Staging zip, unzipped (one root folder dosbox-staging-v0.83.1: dosbox.exe and
    # dosbox_with_debugger.exe, DLLs, resources\, plugins\, doc\, no conf): picked as that folder or the one above it
    off = os.path.join(tmp, 'Downloads', 'dosbox-staging-windows-x64-v0.83.1')
    inner = os.path.join(off, 'dosbox-staging-v0.83.1')
    for f, d in (('dosbox.exe', b'MZ the exe'), ('dosbox_with_debugger.exe', b'MZ debugger'), ('SDL2.dll', b'sdl'), ('libfluidsynth-3.dll', b'fs'),
                 ('resources/freedos-cpi/ega.cpx', b'cpi'), ('plugins/readme.txt', b'pl'), ('doc/manual.txt', b'doc'), ('LICENSE.txt', b'gpl')):
        put(os.path.relpath(os.path.join(inner, f), tmp), d)
    os.makedirs(os.path.join(off, 'empty folder'), exist_ok=True)
    put(os.path.relpath(os.path.join(off, 'notes.txt'), tmp), b'n')
    check('official zip: its exe found from the folder it was unzipped into', run('dosexe', off) == os.path.join(inner, 'dosbox.exe'))
    check('official zip: ... and from its own folder (never dosbox_with_debugger.exe)', run('dosexe', inner) == os.path.join(inner, 'dosbox.exe'))
    two = os.path.join(tmp, 'two')
    put('two/a/dosbox.exe', b'MZ'); put('two/b/dosbox.exe', b'MZ')
    check('two DOSBox folders inside: none taken (the player picks one)', run('dosexe', two) == 'none')
    db = os.path.join(tmp, 'copy2', '_DOSBOX')
    check('official zip -> the copy\'s _DOSBOX: done', run('dosboxcopy', off, db) == 'True')
    got = sorted(os.path.relpath(os.path.join(r, f), db).replace('\\', '/') for r, _, fs in os.walk(db) for f in fs)
    check('... the whole folder (DLLs, resources, plugins), its exe as dosbox-staging.exe, our three conf files',
          got == ['LICENSE.txt', 'SDL2.dll', 'doc/manual.txt', 'dosbox-staging.conf', 'dosbox-staging.exe', 'dosbox_terranova_windows.conf',
                  'dosbox_terranova_windows_launch.conf', 'dosbox_with_debugger.exe', 'libfluidsynth-3.dll', 'plugins/readme.txt',
                  'resources/freedos-cpi/ega.cpx'])
    check('... dosbox-staging.exe is the player\'s dosbox.exe, byte for byte', open(os.path.join(db, 'dosbox-staging.exe'), 'rb').read() == b'MZ the exe')
    check('... its own dosbox-staging.conf next to the exe (portable: the player\'s settings are not read), comments only',
          all(l.startswith('#') for l in open(os.path.join(db, 'dosbox-staging.conf')).read().splitlines() if l.strip()))
    check('... the player\'s DOSBox folder untouched', sorted(os.listdir(inner)) == ['LICENSE.txt', 'SDL2.dll', 'doc', 'dosbox.exe', 'dosbox_with_debugger.exe',
                                                                                  'libfluidsynth-3.dll', 'plugins', 'resources'])
    # its version, read from the version block only (a DLL named dosbox.exe: never started)
    for ver, want in (('0.83.1.0', '0.83.1 ok'), ('0.81.2.0', '0.81.2 old')):
        vd = os.path.join(tmp, 'ver_' + ver); os.makedirs(vd)
        vcs = os.path.join(vd, 'v.cs')
        open(vcs, 'w').write('using System.Reflection;\n[assembly: AssemblyProduct("DOSBox Staging")]\n[assembly: AssemblyTitle("DOSBox Staging DOS Emulator")]\n'
                             '[assembly: AssemblyCompany("DOSBox Staging")]\n[assembly: AssemblyFileVersion("%s")]\nclass V { }\n' % ver)
        r = subprocess.run([CSC, '/nologo', '/target:library', '/out:' + os.path.join(vd, 'dosbox.exe'), vcs], capture_output=True, text=True, timeout=300,
                           creationflags=silent_exe.CREATE_NO_WINDOW)
        if r.returncode == 0 and os.path.exists(os.path.join(vd, 'dosbox.exe')):
            check('DOSBox Staging %s: version read from its version block: %s' % (ver, want), run('dosver', os.path.join(vd, 'dosbox.exe')) == want)
        else:
            check('a version block made for DOSBox Staging %s (csc)' % ver, False)

    # ---- Steam and GOG copies are never a CD install (GOG's 1.08: its Beta branch is the advice)
    def tree(root, files):
        for f in files:
            put(os.path.join(root, f), b'x')
        return os.path.normpath(os.path.join(tmp, root))
    gog108 = tree('gog108', ['dosboxTerraNova.conf', 'goggame-1434984562.info', 'DOSBOX/dosbox.exe', 'TN/TN.CFG', 'TN/DATA/RESMISS.RES', 'TN/__FF.EXE',
                             'CD/TNF108.ISO'])
    gogbeta = tree('gogbeta', ['goggame-1434984562.info', 'TNOVA/TN.CFG', 'TNOVA/DATA/RESMISS.RES', '_DOSBOX/dosbox-staging.exe',
                               '_DOSBOX/dosbox_terranova_windows.conf'])
    steamc = tree('steamapps/common/Terra Nova Strike Force Centauri', ['TNOVA/TN.CFG', 'TNOVA/DATA/RESMISS.RES', '_DOSBOX/dosbox-staging.exe'])
    steamnodos = tree('steamapps/common/TN2', ['TNOVA/TN.CFG', 'TNOVA/DATA/RESMISS.RES'])
    cdinst = tree('cdinst/GAMES', ['TNOVA/TN.CFG', 'TNOVA/DATA/RESMISS.RES', 'TNOVA/__FF.EXE'])
    check('GOG\'s 1.08 build: "gog108" (the Beta branch advice)', run('store', gog108) == 'gog108')
    check('GOG\'s Beta branch: a store copy', run('store', gogbeta) == 'store')
    check('Steam: a store copy', run('store', steamc) == 'store')
    check('Steam without its DOSBox: still a store copy', run('store', steamnodos) == 'store')
    check('a CD install: none of these', run('store', cdinst) == 'none' and run('store', os.path.join(cdinst, 'TNOVA')) == 'none')

    # ---- a game installed from a CD (Change > Another folder opens the helper on it; its card shows at once)
    check('a CD install is one; Steam, GOG\'s Beta and 1.08, a folder without TN.CFG are not',
          run('cdinstall', cdinst) == 'cd' and run('cdinstall', steamc) == 'no' and run('cdinstall', steamnodos) == 'no'
          and run('cdinstall', gogbeta) == 'no' and run('cdinstall', gog108) == 'no' and run('cdinstall', tree('notn', ['TNOVA/DATA/RESMISS.RES'])) == 'no')
    cdready = tree('cdready', ['TNOVA/TN.CFG', 'TNOVA/DATA/RESMISS.RES', '_DOSBOX/dosbox-staging.exe', '_DOSBOX/dosbox_terranova_windows.conf'])
    check('a CD copy already prepared (PLAY starts it): not one', run('cdinstall', cdready) == 'no')

    # ---- where the copy may go: never in his game, his DOSBox, a Steam or GOG game; the default next to the launcher
    dosd = tree('dosb/DOSBox Staging', ['dosbox.exe'])
    check('place: inside his game refused, the game itself too', run('place', os.path.join(cdinst, 'TNOVA', 'x'), cdinst, '-') == 'Pick a folder outside your game\'s folder'
          and run('place', cdinst, cdinst, '-') == 'Pick a folder outside your game\'s folder')
    check('place: next to his game is fine (a name that only starts the same too)', run('place', os.path.join(tmp, 'cdinst', 'GAMES2'), cdinst, dosd) == 'ok')
    check('place: inside DOSBox\'s folder refused', run('place', os.path.join(dosd, 'copy'), cdinst, dosd) == 'Pick a folder outside DOSBox\'s folder')
    check('place: inside a Steam or GOG game refused', run('place', os.path.join(steamc, 'copy'), '-', '-') == 'Pick a folder outside the Steam or GOG game'
          and run('place', os.path.join(gogbeta, 'a', 'b'), '-', '-') == 'Pick a folder outside the Steam or GOG game'
          and run('place', os.path.join(gog108, 'copy'), '-', '-') == 'Pick a folder outside the Steam or GOG game')
    lroot = tree('apps/Terra Nova Uplink', ['Terra Nova Uplink.exe'])
    sib = os.path.join(tmp, 'apps', 'Terra Nova (CD copy)')
    check('default place: next to the launcher\'s folder', run('target', lroot, '1', '-') == sib)
    check('default place: inside it when its parent takes no folder', run('target', lroot, '0', '-') == os.path.join(lroot, 'Terra Nova (CD copy)'))
    put(os.path.join(sib, 'x'), b'x')
    check('default place: the next free name when one is in use', run('target', lroot, '1', '-') == os.path.join(tmp, 'apps', 'Terra Nova (CD copy 2)'))
    check('default place: not in his game (his game is the launcher\'s parent): inside the launcher\'s folder... also his, so the first one shown',
          run('target', lroot, '1', os.path.join(tmp, 'apps')) == os.path.join(tmp, 'apps', 'Terra Nova (CD copy 2)'))
    os.makedirs(os.path.join(tmp, 'apps2', 'TNOVA'))
    lroot2 = tree('apps2/Uplink', ['Terra Nova Uplink.exe'])
    check('default place: not next to the launcher when that is inside his game folder... the launcher\'s own folder is too: first shown',
          run('target', lroot2, '1', os.path.join(tmp, 'apps2')) == os.path.join(tmp, 'apps2', 'Terra Nova (CD copy)'))
    lst = tree('steamapps/common/Terra Nova Strike Force Centauri/Uplink', ['Terra Nova Uplink.exe'])
    check('default place: a launcher kept in a Steam game folder: the first place, refused on screen (never written there)',
          run('target', lst, '1', '-') == os.path.join(steamc, 'Terra Nova (CD copy)') and run('place', os.path.join(steamc, 'Terra Nova (CD copy)'), '-', '-') != 'ok')
    check('the default place goes through CdPlaceBad, and so does the place the player picks', "CdDefaultTarget(Root, CanWrite, t => CdPlaceBad(t, mineDir, dd))" in src
          and "(why = CdPlaceBad(full, mineDir, dosExe != null ? Path.GetDirectoryName(dosExe) : null)) != null" in src)
    check('Change > Another folder on a CD install opens the helper; the card shows at once (quiet)', 'if (!CdInstall(Game())) return false;' in src
          and 'if (!loading) CdCard();' in src and 'FailShow(NoStartInfo("nodosbox"), Mode.Play, false, true)' in src)
    check('the ISO log line guesses nothing; the progress line counts bytes while the ISO is written',
          'another pressing' not in src and 'sha = CdWriteIso(c, c.Sectors, iso, s => g2(s * 2048));' in src)
    check('no "Drive E::"', '" + cdDrive + ": the Terra Nova CD"' not in src)

    # ---- an image cut short is refused when it is picked (the disc's own size, in its volume descriptor)
    check('a whole image: whole', run('short', p2048) == 'whole' and run('short', p2352) == 'whole')
    cut = put('cd/cut.iso', iso[:len(iso) - 2048])
    check('an image cut short (2048): refused, with the sizes', run('short', cut).startswith('This image is incomplete: '))
    cutraw = put('cd/cut.img', raw(iso, 1)[:-2352 * 2])
    check('an image cut short (raw 2352): refused', run('short', cutraw).startswith('This image is incomplete: '))

    # ---- TN.CFG byte for byte: only the lines changed differ, whatever other bytes it holds (no encoding change)
    odd = (b'digi_num 3\r\nplayer_name Ren\xe9 \xff\xfe\x80 \xc3\r\nsound_path C:\\GAMES\\TNOVA\\sound+E:\\sound\r\ntarg_dir C:\\GAMES\\TNOVA\r\n'
           b'cd_dir E:\r\ninstall_level 1\r\nlast \xe9\xe8')
    want = (b'digi_num 3\r\nplayer_name Ren\xe9 \xff\xfe\x80 \xc3\r\nsound_path c:\\tnova\\sound+D:\\sound\r\ntarg_dir c:\\tnova\r\n'
            b'cd_dir D:\r\ninstall_level 2\r\nlast \xe9\xe8')
    runb('cfgbytes', put('cfg/odd.cfg', odd), os.path.join(tmp, 'cfg', 'odd.out'))
    check('TN.CFG with bytes that are not text: kept byte for byte, only its paths and install_level changed',
          open(os.path.join(tmp, 'cfg', 'odd.out'), 'rb').read() == want)
    same = b'targ_dir c:\\tnova\r\ncd_dir D:\r\ninstall_level 2\r\nname \xff\xe9\r\n'
    runb('cfgbytes', put('cfg/same.cfg', same), os.path.join(tmp, 'cfg', 'same.out'))
    check('TN.CFG with nothing to change: the same bytes', open(os.path.join(tmp, 'cfg', 'same.out'), 'rb').read() == same)

    # ---- real files
    img = os.environ.get('UPLINK_CD_IMG')
    if img:
        out = os.path.join(tmp, 'real.iso')
        got = run('iso', img, out).split()
        check('real CD image -> ISO: SHA-256 c26bc5a5... (the English CD)', got[:1] == ['c26bc5a566d0ee734e944402a35f2f3c4574f7c731b35bc40234a3a0813d3bf7'])
        check('real CD image: the Terra Nova CD', run('nottn', img) == 'ok')
        mv = os.path.join(tmp, 'real_movie')
        got = run('movie', out, mv).split()
        check('real CD: MOVIE has 87 files', got[:1] == ['True'] and len(os.listdir(mv)) == 87)
        shutil.rmtree(mv, ignore_errors=True)
        run('isoget', out, 'INSTALL.SCR', os.path.join(tmp, 'real.scr'))
        rscr = [l.split('|') for l in run('scr', os.path.join(tmp, 'real.scr')).splitlines()]
        check('real CD: INSTALL.SCR read, 18 SPEECH files at level 2, the exe at 2', sum(1 for f in rscr if f[0].startswith('SPEECH/') and f[2] == '2') == 18
              and ['__FF.EXE', '__FF.EXE', '2'] in rscr)
        tn = os.environ.get('UPLINK_CD_TNOVA')
        if tn:
            lv1 = set(f[1] for f in rscr if f[2] == '1')
            for lvl in (2, 1, 0):                                          # Large: nothing to add; Normal: the level 2 files; Minimal: 1 and 2
                want = sum(1 for f in rscr if f[0] != '__FF.EXE' and int(f[2]) > lvl)
                sim = os.path.join(tmp, 'sim%d' % lvl, 'TNOVA')
                for r, _, fs in os.walk(tn):
                    for f in fs:
                        rel = os.path.relpath(os.path.join(r, f), tn).upper()
                        if rel.startswith('MOVIE\\') or rel == '__FF.EXE' or (lvl < 2 and rel.startswith('SPEECH\\')) or (lvl < 1 and rel in lv1): continue
                        put(os.path.join('sim%d' % lvl, 'TNOVA', rel), b'')       # (only being there counts)
                got = run('missing', out, sim).splitlines()
                check('real CD, a simulated level %d install: %d files to add from the CD' % (lvl, want), len(got) == want)
                shutil.rmtree(os.path.dirname(sim), ignore_errors=True)
            run('isoget', out, 'DATA/RESMISS.RES', os.path.join(tmp, 'cd_resmiss'))
            run('isoget', out, 'DATA/RESGAME.RES', os.path.join(tmp, 'cd_resgame'))
            check('real CD and the install made from it: they match (RESMISS, RESGAME)',
                  run('mix', os.path.join(tn, 'DATA', 'RESMISS.RES'), os.path.join(tmp, 'cd_resmiss')) == 'match'
                  and run('mix', os.path.join(tn, 'DATA', 'RESGAME.RES'), os.path.join(tmp, 'cd_resgame')) == 'match')
            fr = os.environ.get('UPLINK_CD_FR_ISO')
            if fr:
                run('isoget', fr, 'DATA/RESMISS.RES', os.path.join(tmp, 'fr_resmiss'))
                check('English install, real French CD: refused', run('mix', os.path.join(tn, 'DATA', 'RESMISS.RES'), os.path.join(tmp, 'fr_resmiss'))
                      == 'English game, French CD: use the CD it came from')
        else:
            print('skip  real install (set UPLINK_CD_TNOVA)')
        os.remove(out)
    else:
        print('skip  real CD image (set UPLINK_CD_IMG)')
    fr = os.environ.get('UPLINK_CD_FR_ISO')
    if fr:
        check('real French CD: layout 2048, the Terra Nova CD', run('layout', fr) == '2048 0' and run('nottn', fr) == 'ok')
        got = run('isobytes', fr, '__FF.EXE').split()
        check('real French CD: its exe read (1856813 bytes)', got[:1] == ['1856813'])
        tnp = os.environ.get('UPLINK_TNP')
        if tnp:
            run('isoget', fr, '__FF.EXE', os.path.join(tmp, 'fr_cd.exe'))
            check('real French CD: its exe is one the real TN+ takes', run('kind', os.path.join(tmp, 'fr_cd.exe'), tnp) == 'known')
    else:
        print('skip  real French CD (set UPLINK_CD_FR_ISO)')
    pz = os.environ.get('UPLINK_CD_PATCH')
    if pz:
        check('real tnv109.zip: the 1.09 exe comes out', run('patch', pz) == 'ok b762c54509f1716282c4d357a72013b8d84ba25f17b0483b733678ff81e63dd1')
    else:
        print('skip  real patch (set UPLINK_CD_PATCH)')
    ex, tnp = os.environ.get('UPLINK_CD_EXES'), os.environ.get('UPLINK_TNP')
    if ex and tnp:
        for n, k in (('EN108.EXE', 'en108'), ('EN.EXE', 'known'), ('FR_CD.EXE', 'known')):
            p = os.path.join(ex, n)
            if os.path.exists(p):
                check('real exe %s with the real TN+: %s' % (n, k), run('kind', p, tnp) == k)
            else:
                print('skip  %s (not in UPLINK_CD_EXES)' % n)
    else:
        print('skip  real exes (set UPLINK_CD_EXES and UPLINK_TNP)')
    db = os.environ.get('UPLINK_DOSBOX')
    if db:
        check('real DOSBox Staging: version 0.82 or later read without starting it', run('dosver', db).endswith(' ok'))
    else:
        print('skip  real DOSBox (set UPLINK_DOSBOX)')
finally:
    shutil.rmtree(tmp, ignore_errors=True)
print('RESULT: %s' % ('all passed' if not fails else '%d failed' % fails))
sys.exit(1 if fails else 0)

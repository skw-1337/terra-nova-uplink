# Checks of the launcher's TnpKnowsExe rule (TerraNovaUplink.cs TnpKnows): does the TN+ about to start the game know
# TNOVA\__FF.EXE? Its own code, taken from TerraNovaUplink.cs and built with the .NET Framework's csc into a folder
# under TEMP; hashes only, no game, no window (run through live/silent_exe.py: nothing can show on a screen).
#   python live/test_launcher_exe.py
# Always: made-up exes and made-up TN+ files (the French byte rule, English sizes kept, the exe's bytes untouched).
# With real files (never in the repository), when both are set, else skipped:
#   UPLINK_GAME_EXES = a folder with FR_CD.EXE (French CD __FF.EXE), FR_OWNER.EXE (the same with 0xC3 at 0xE093C),
#                      EN.EXE (English 1.09); optional FR_CD_READY.EXE, FR_OWNER_READY.EXE, EN_READY.EXE (each as TN+
#                      prepared it) and EN108.EXE (English CD 1.08, which no TN+ knows)
#   UPLINK_TNPLUS    = one or more TNPlus.exe, separated by ';'
# (exit 0 = all passed or skipped; no csc = skipped)
import hashlib, os, re, shutil, subprocess, sys, tempfile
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


def body(src, head):
    i = src.index(head)
    return src[i:src.index('\n    }\n', i) + 6]


up = open(os.path.join(L, 'TerraNovaUplink.cs'), 'rb').read()
co = open(os.path.join(L, 'TerraNovaCoop.cs'), 'rb').read()
check('TerraNovaUplink.cs and TerraNovaCoop.cs byte-identical', up == co)
src = up.decode('utf-8').replace('\r\n', '\n')
st = body(src, 'static void Start(Mode m)')
check('HOST switches only to a copy that can host and start', 'Installs().Find(d => CanHost(d) && CanStart(d))' in st and 'Find(CanHost)' not in st)
check('PLAY / HOST ask the TN+ about to start the game', 'if (!TnpKnowsExe(Game(), exe))' in src)
ns = body(src, 'static FailInfo NoStartInfo(')
check('the cards promise nothing ("for now")', 'for now' not in ns.lower())
if not os.path.exists(CSC):
    print('skip: no csc (%s)' % CSC)
    sys.exit(1 if fails else 0)
consts = [re.search(r'(?m)^    const long FR_EXE = \d+;', src).group(0), re.search(r'(?m)^    const int FR_ODD_BYTE = 0x[0-9A-Fa-f]+;', src).group(0)]
FR_EXE = int(re.search(r'FR_EXE = (\d+)', consts[0]).group(1))
ODD = int(re.search(r'FR_ODD_BYTE = (0x[0-9A-Fa-f]+)', consts[1]).group(1), 16)
code = [body(src, 'static bool TnpKnows(byte[] tnp, byte[] exe)'), body(src, 'static string ShaOf(byte[] b)'),
        body(src, 'static bool HasUtf16(byte[] b, string s)'), re.search(r'(?m)^    static string Hex\(byte\[\] b\).*$', src).group(0)]
main = '''
    // args: TN+ file, then exe files; prints 1 / 0 per exe, and "touched" if the call changed the exe's bytes
    static void Main(string[] a)
    {
        byte[] t = File.ReadAllBytes(a[0]);
        for (int i = 1; i < a.Length; i++)
        {
            byte[] e = File.ReadAllBytes(a[i]), keep = (byte[])e.Clone();
            bool k = TnpKnows(t, e);
            Console.WriteLine((k ? "1" : "0") + (Convert.ToBase64String(e) == Convert.ToBase64String(keep) ? "" : " touched"));
        }
    }
'''
tmp = tempfile.mkdtemp(prefix='uplink_test_exe_')
try:
    builds = []

    def build():
        d = os.path.join(tmp, 'b%d' % len(builds)); os.makedirs(d)
        cs = os.path.join(d, 't.cs')
        open(cs, 'w', encoding='utf-8').write('using System;\nusing System.IO;\nusing System.Text;\nstatic class Uplink\n{\n' +
                                               '\n'.join(consts) + '\n' + '\n'.join(code) + main + '}\n')
        exe = os.path.join(d, 't.exe')
        r = subprocess.run([CSC, '/nologo', '/out:' + exe, cs], capture_output=True, text=True, timeout=300, creationflags=silent_exe.CREATE_NO_WINDOW)
        builds.append(r.returncode)
        if r.returncode:
            print(r.stdout[-2000:])
        return exe if r.returncode == 0 and os.path.exists(exe) else None
    run = silent_exe.Runner(build)
    check('the rule builds on its own (csc)', run.exe is not None)
    if not run.exe:
        sys.exit(1)
    silent_exe.check_prove(check, run.exe)
    open(os.path.join(tmp, 'tn_empty'), 'wb').write(b'MZ')
    silent_exe.check_retry(check, run, [os.path.join(tmp, 'tn_empty')])

    def knows(tnp, exes):
        return run([tnp] + exes, timeout=120).stdout.splitlines()

    def put(name, data):
        p = os.path.join(tmp, name)
        open(p, 'wb').write(data)
        return p

    sha = lambda d: hashlib.sha256(d).hexdigest()
    utf16 = lambda *hs: b'MZ junk ' + b'\0'.join(h.encode('utf-16-le') for h in hs) + b' end'

    # ---- made-up files
    fr = bytearray((i * 13 + 1) & 0xFF for i in range(FR_EXE)); fr[ODD] = 0x53; fr = bytes(fr)
    frc = bytearray(fr); frc[ODD] = 0xC3; frc = bytes(frc)
    en = bytearray((i * 7 + 3) & 0xFF for i in range(1856641)); en[ODD] = 0x53; en = bytes(en)
    enc = bytearray(en); enc[ODD] = 0xC3; enc = bytes(enc)
    fr52 = bytearray(fr); fr52[ODD] = 0x52; fr52 = bytes(fr52)
    fr52c = bytearray(fr52); fr52c[ODD] = 0xC3; fr52c = bytes(fr52c)
    pf, pfc, pe, pf52, psh = put('fr', fr), put('frc', frc), put('en', en), put('fr52', fr52), put('short', b'MZ' + b'\x53' * 100)
    tn_frc = put('tn_frc', utf16(sha(frc)))
    tn_raw = put('tn_raw', utf16(sha(fr)))
    tn_enc = put('tn_enc', utf16(sha(enc)))
    tn_52 = put('tn_52', utf16(sha(fr52c)))
    tn_none = put('tn_none', utf16('0' * 64))
    check('French size, 0x53 there, TN+ names the hash with 0xC3: known', knows(tn_frc, [pf]) == ['1'])
    check('... and the 0xC3 copy itself: known', knows(tn_frc, [pfc]) == ['1'])
    check('own hash named: known', knows(tn_raw, [pf]) == ['1'])
    check('TN+ names neither: unknown', knows(tn_none, [pf, pfc]) == ['0', '0'])
    check('English size: its own hash only (the 0xC3 hash named, still unknown)', knows(tn_enc, [pe]) == ['0'])
    check('French size but not 0x53 there: unknown', knows(tn_52, [pf52]) == ['0'])
    check('a file shorter than the byte: unknown, no error', knows(tn_frc, [psh]) == ['0'])
    check("the exe's bytes never changed by the rule", all('touched' not in l for l in knows(tn_frc, [pf, pfc, pe, pf52, psh])))

    # ---- real files
    ge, tl = os.environ.get('UPLINK_GAME_EXES'), os.environ.get('UPLINK_TNPLUS')
    if not ge or not tl:
        print('skip  real exes (set UPLINK_GAME_EXES and UPLINK_TNPLUS)')
    else:
        want = {'FR_CD.EXE': '1', 'FR_OWNER.EXE': '1', 'EN.EXE': '1', 'FR_CD_READY.EXE': '1', 'FR_OWNER_READY.EXE': '1',
                'EN_READY.EXE': '1', 'EN108.EXE': '0'}
        have = [n for n in want if os.path.exists(os.path.join(ge, n))]
        for n in ('FR_CD.EXE', 'FR_OWNER.EXE', 'EN.EXE'):
            check('real exes: %s present' % n, n in have)
        # made from the real ones, in the temp folder: another byte of the CD exe changed (no TN+ knows it), and the
        # English exe with 0xC3 at the French byte (English keeps its own hash)
        extra = {}
        if 'FR_CD.EXE' in have:
            d = bytearray(open(os.path.join(ge, 'FR_CD.EXE'), 'rb').read()); d[0x1000] ^= 0xFF
            extra[put('FR_CD_OTHER_BYTE.EXE', bytes(d))] = '0'
        if 'EN.EXE' in have:
            d = bytearray(open(os.path.join(ge, 'EN.EXE'), 'rb').read()); d[ODD] = 0xC3
            extra[put('EN_C3.EXE', bytes(d))] = '0'
        files = [os.path.join(ge, n) for n in have] + list(extra)
        exp = [want[n] for n in have] + list(extra.values())
        for t in [p for p in tl.split(';') if p]:
            if not os.path.exists(t):
                check('TN+ file present: %s' % t, False)
                continue
            got = knows(t, files)
            for f, w, g in zip(files, exp, got):
                check('%s: %s %s' % (os.path.basename(os.path.dirname(t)) + '\\' + os.path.basename(t), os.path.basename(f),
                                     'known' if w == '1' else 'unknown'), g == w)
finally:
    shutil.rmtree(tmp, ignore_errors=True)
print('RESULT: %s' % ('all passed' if not fails else '%d failed' % fails))
sys.exit(1 if fails else 0)

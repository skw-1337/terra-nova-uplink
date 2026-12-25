# Pont vers Terra Nova Uplink (mode --live) : lit la camera du jeu qui tourne (lecture seule) et l'envoie en UDP
# (127.0.0.1:47821) : x, y, z (unites du jeu), cap camera et inclinaison (radians), champ horizontal (degres).
# Adresses retrouvees par la signature "camera" de TNPlus (id du joueur, table des objets, cap camera, tangage).
#   python live_bridge.py [--fov N|auto] [--eye 0.32] [--hz 120] [--once] [--launch [--res 1600x900 | --res native]]
#   --launch : retrouve la mission en cours (nom MISSnn.RES en memoire), lance Uplink dessus en mode
#   --live et le pilote jusqu'a sa fermeture.   (TNRE_PID = DOSBox du jeu s'il y en a plusieurs)
import math, os, re, select, socket, struct, sys, threading, time, zlib
import said
import tnre
said.keep_going()                        # (the launcher's window may be closed while the game is played)

# Windows gives a process waits of 15.6 ms unless it asks for finer ones: the loop below asks for 1 ms at a time and got
# 15.6, 65 turns a second against a game at 100 pictures (the laptop of 13/12/2026: everything on screen in steps, host
# and co-op guest; the tower had 90 to 200 turns, some other program's request counting for all before Windows 10 2004
# rules, or its own). 1 ms for this process, given back when it ends. TN_TIMER_1MS=0: as before.
# TEST ONLY (13/12/2026): TN_LOOP_QUANTUM_MS=15.625 makes every wait of the main loop end on the next multiple of that
# quantum of a free-running clock, as Windows' coarse timer does (the laptop), on a PC whose timer is fine (the tower),
# and leaves the 1 ms timer above off. Unset: no change.
LOOP_Q = max(0.0, float(os.environ.get('TN_LOOP_QUANTUM_MS') or 0)) / 1000.0
if os.name == 'nt' and os.environ.get('TN_TIMER_1MS') != '0' and not LOOP_Q:
    try:
        import ctypes, atexit as _atexit
        if ctypes.windll.winmm.timeBeginPeriod(1) == 0:
            _atexit.register(ctypes.windll.winmm.timeEndPeriod, 1)
    except Exception:
        pass
import hazing

g = tnre.Guest()
arg = lambda k, d: float(sys.argv[sys.argv.index(k) + 1]) if k in sys.argv else d
EYE, HZ = arg('--eye', 0.32), arg('--hz', 120.0)   # oeil : 0.32 au-dessus de l'entite du joueur (ajuste sur la poussiere d'un tir laser, a 0.5 px pres)
# --fov N: a fixed field at the normal zoom. The launchers up to 2.7 pass --fov 91.5 (the old calibration); that, and
# --fov auto, mean the game's own field (fov_now), read from its camera.
_fov = sys.argv[sys.argv.index('--fov') + 1] if '--fov' in sys.argv[:-1] else 'auto'
FOV = None if _fov in ('auto', '91.5') else float(_fov)
NENT = 300                               # entrees lues dans la table des entites
HUD, PLAY = '--hud' in sys.argv, '--play' in sys.argv   # avant --launch, qui les passe au visualiseur
CAM = None
if '--cam' in sys.argv:
    _c = [float(v) for v in sys.argv[sys.argv.index('--cam') + 1].split(',')]
    CAM = (_c[0], _c[1], _c[2], math.radians(_c[3]), math.radians(_c[4]))

# "8b15 (....) c1fa10 8d04d500000000 01d0 c1e002 01d0 05 (....) 668b15 (....) 668b401b 01d0 66a3 (....) 66a1 (....) 66a3 (....)"
SIG = re.compile(re.escape(bytes.fromhex('8b15')) + b'(....)' + re.escape(bytes.fromhex('c1fa108d04d50000000001d0c1e00201d005')) +
                 b'(....)' + re.escape(bytes.fromhex('668b15')) + b'(....)' + re.escape(bytes.fromhex('668b401b01d066a3')) +
                 b'(....)' + re.escape(bytes.fromhex('66a1')) + b'(....)' + re.escape(bytes.fromhex('66a3')) + b'(....)', re.S)
KNOWN_MASTERS = (0x3C3240, 0x3C32F0)    # entity table of the English (Steam / GOG) and the French exe


def read_camera():
    code = g.read(0x200000, 0x140000)
    caps = [([struct.unpack('<I', m.group(i))[0] for i in range(1, 7)], m.end()) for m in SIG.finditer(code)]
    return code, [c for c in caps if all(0x300000 <= v < 0x500000 for v in c[0])]   # le code reloge (pas une copie brute)


# An unknown entity table closes the player's game (exit 7 below): one wrong read while the game loads must not do it.
# The same unknown value has to come back on `hold` reads in a row (2 s); a known one, or no signature, is used at once.
# Still changing after `tries` reads: 'unsteady' (exit 1, the launcher tries again, as for a game not ready).
def settle_camera(read, known=KNOWN_MASTERS, hold=5, gap=0.5, tries=12, sleep=time.sleep):
    run, last = 0, None
    for n in range(tries):
        if n:
            sleep(gap)
        code, caps = read()
        if not caps or caps[0][0][1] in known:
            return code, caps, None
        run = run + 1 if caps[0][0][1] == last else 1
        last = caps[0][0][1]
        if run >= hold:
            return code, caps, 'unknown'
    return code, caps, 'unsteady'


# The game's program (0x244000 to 0x354FFF) is loaded whole, then the addresses in it are put right, 0x355000 added to
# each, page after page from the bottom up: the camera's routine (0x2695A0) has its own well before the rest. A read at
# that moment was kept for the whole session (23/12/2026, one start in eight on a full PC): no armour on a broken suit, no
# touched plants, no lamps, no photo mode, smoke and weather read at wrong places, and the game's own "Abort
# Mission?" box, not found, taken for a freeze. In both exes each page up to 0x340000 but one (0x2A9000) holds an address
# of the game's data, and none does before that: read again until they all do. No page more in `still` reads (3 s): taken
# as it is, as before.
_DATA = re.compile(rb'(?:[\xa1\xa3]|[\x89\x8b][\x05\x0d\x15\x1d\x2d\x35\x3d])..[\x35-\x47]\x00', re.S)   # mov, one of them


def whole_code(read, code, caps, known=KNOWN_MASTERS, gap=0.25, still=12, first=0x44000, page=0x1000, sleep=time.sleep):
    def to_come(c):
        return len(range(first, len(c), page)) - len({m.start() // page for m in _DATA.finditer(c, first)})
    left, n = to_come(code), 0
    while left > 1 and n < still and caps and caps[0][0][1] in known:
        sleep(gap)
        code, again = read()
        caps, now = again or caps, to_come(code)
        n = 0 if now < left else n + 1
        left = now
    return code, caps


code, caps, _settle = settle_camera(read_camera)
if _settle == 'unsteady':
    print('the game is still loading (entity table not steady): not ready yet', flush=True)
    sys.exit(1)
assert caps, 'signature camera introuvable'
_t0 = time.time()
code, caps = whole_code(read_camera, code, caps)
if time.time() - _t0 > 0.2: print('the game was still being loaded: %.1f s more until its code was ready' % (time.time() - _t0), flush=True)
cap = caps[0][0]
A_PID, A_MASTER, A_HEADYAW, A_CAMHEAD, A_PITCH, A_CAMPITCH = cap
print('camera : id %#x, objets %#x, cap camera %#x, tangage tete %#x, tangage camera %#x' % (A_PID, A_MASTER, A_CAMHEAD, A_PITCH, A_CAMPITCH))
# juste apres : la pente du sol que le jeu ajoute au tangage de la vue (test [drapeau] & 2, puis jnz : pas de pente ;
# ... ; mov si, [pente]). Pas trouvee : le tangage camera tel quel
_p = re.compile(re.escape(bytes.fromhex('f605')) + b'(....)' + re.escape(bytes.fromhex('020f85')) + b'.{4}.{0,40}?' +
                re.escape(bytes.fromhex('668b35')) + b'(....)', re.S).match(code, caps[0][1])
A_DRAPEAU, A_PENTE = (struct.unpack('<I', _p.group(1))[0], struct.unpack('<I', _p.group(2))[0]) if _p else (None, None)
# The main view's final heading and pitch, as the game drew them: saved at the end of its camera routine (EN 0x2695A0)
# after the slope, the shake (0x38FA74: a jolt for one frame when the player is hit) and its dead band
#   mov ax, [cap camera] / mov [cap garde], ax / mov ax, [tangage camera] / mov [tangage garde], ax / pop... / ret
_s = [[struct.unpack('<I', m.group(i))[0] for i in range(1, 5)] for m in re.finditer(
    re.escape(b'\x66\xa1') + b'(....)' + re.escape(b'\x66\xa3') + b'(....)' + re.escape(b'\x66\xa1') + b'(....)' +
    re.escape(b'\x66\xa3') + b'(....)' + re.escape(bytes.fromhex('5f5e5a595bc3')), code, re.S)]
_s = [v for v in _s if all(0x300000 <= a < 0x500000 for a in v) and v[0] == A_CAMHEAD and v[2] == A_CAMPITCH]
A_SAVH, A_SAVP = (_s[0][1], _s[0][3]) if len(_s) == 1 else (None, None)
# The death camera: the dword the game tests before placing the main view (0x26969A: not 0 = the player's suit burst,
# the view rides its torso piece; L4), next to the player's id and the camera block
#   mov ax, [id] / mov edx, [mort] / mov [entite vue], ax / test edx, edx / je ... / mov eax, camera / mov edx, cap / call
_s = [[struct.unpack('<I', m.group(i))[0] for i in range(1, 6)] for m in re.finditer(
    re.escape(b'\x66\xa1') + b'(....)' + re.escape(b'\x8b\x15') + b'(....)' + re.escape(b'\x66\xa3') + b'(....)' +
    re.escape(bytes.fromhex('85d274')) + b'.' + re.escape(b'\xb8') + b'(....)' + re.escape(b'\xba') + b'(....)\xe8', code, re.S)]
_s = [v for v in _s if all(0x300000 <= a < 0x500000 for a in v) and v[0] == A_PID + 2 and v[3] == A_CAMPITCH - 0x16]
A_DEATH = _s[0][1] if len(_s) == 1 else None
# ... and the death camera's direction: the torso piece's velocity, 3 x i32, rewritten every frame by the burst
# (its use in 0x28236c: mov edx, [vy] / mov eax, edx / imul edx / shrd eax, edx, 16 / mov edx, [vx])
_s = [[struct.unpack('<I', m.group(i))[0] for i in (1, 2)] for m in re.finditer(
    re.escape(b'\x8b\x15') + b'(....)' + re.escape(bytes.fromhex('89d0f7ea0facd0108b15')) + b'(....)', code, re.S)]
_s = [v for v in _s if all(0x300000 <= a < 0x500000 for a in v) and v[0] == v[1] + 4]
A_VEC = _s[0][1] if len(_s) == 1 else None
if A_VEC is None: A_DEATH = None
print('vue finale : cap %s, tangage %s ; camera de mort %s, vitesse %s' % tuple('%#x' % a if a else 'introuvable' for a in (A_SAVH, A_SAVP, A_DEATH, A_VEC)))
# exe francais (GOG francise) ou anglais (Steam / GOG anglais) : memes routines, donnees decalees de 0xB0 (pas
# toutes : game_addr.py)
FR = A_MASTER == 0x3C32F0
# Only those two exes: the addresses are known for them alone. Another one (the English 1.08 of a CD, a build not seen
# yet) has the same routines with its data elsewhere, and the English addresses would be written into the wrong places.
# The bridge stops and says so; exit code 7 tells the launcher not to try again
if A_MASTER not in KNOWN_MASTERS:            # (the same unknown value on 5 reads over 2 s: settle_camera)
    print("this version of the game is not one Uplink knows (entity table at %#x): Uplink needs the game of the Steam "
          "edition or GOG's Beta channel. The bridge stops." % A_MASTER, flush=True)
    sys.exit(7)
# the co-op modules (all imported after this line) take their addresses for this exe from game_addr.py
import game_addr
game_addr.use_french(FR)
SOLDATS = 0x3A56B8 if FR else 0x3A5608   # fiches soldats, 0x582 octets
# The game's keyboard library: the pointer to its structure is read by its handler ("mov bx, 0x188 / mov ds, bx /
# mov ebx, [ptr]": EN 0x45D62C, FR 0x45D6DC). In the structure: the state of each key, a byte at +0x410 + scancode
# (bit 0 = down). TN+'s key translation follows Shift, Ctrl and Alt on its own: its word PM (bit 0 left Shift, bit 1
# right Shift). Its data are there once it is installed (STATE = 2, SITE = the place in the game's keyboard handler
# that calls its routine MAP_FN); in a game it has not prepared, the same addresses are the game's memory pool.
_kb = re.search(re.escape(bytes.fromhex('66bb8801668edb8b1d')) + b'(....)', code, re.S)
KB_PTR = struct.unpack('<I', _kb.group(1))[0] if _kb else (0x45D6DC if FR else 0x45D62C)
KB_TNP_STATE, KB_TNP_PM = 0x469A14, 0x469A20
# its translation routine, which the game's handler calls once it is in place: 0x46AA92 in TN+ 1.2.x, 0x46AAAF in its
# co-op builds (1.2.3-coop5: a longer key code, "Alt + a moved key"). With the co-op build's address unknown here, a
# co-op host's moved keys were never read: the guest's "Call dropship" (and the wheel's orders, the photo mode's
# pause) went to the game's own key, which TN+ had turned off
KB_TNP_MAP_FN = (0x46AA92, 0x46AAAF)
KB_TNP_ACT = 0x469A30                     # its translated keys that are down: 128 words (bit 15 down, bit 11 Shift hidden)
# The run (TN_RUN = 1, the launcher's SHIFT choice; off: the game's own Bound). Terra Nova has no run: Shift with a
# move key is its Bound, a leap that way once four footsteps have gone by since the last one. The bridge then (1)
# keeps the Bound from starting: the end of its cooldown, which the game compares its clock with, is kept far in the
# future; (2) while a Shift is down for the game (its key state bytes: Uplink's Shift, or the key TN+ translates to
# it), multiplies the speed factor of the suit the controls drive by RUN_F. That factor is the dword the control
# routine multiplies the forward and strafe controls by (90.0 for the player's suit; the game's own "fast" switch
# sets the same dword to 200): heat, slopes and collisions go on limiting the suit as they do. 1.45: the pace the
# Bound gives on flat ground (measured 2.38 units a second, the Bound 2.44, walking 1.59; the game sets the dword once,
# from the suit's type). Never while one of the game's screens is up: a mission saved from the options would keep
# the raised value. Found in the control routine ("mov eax,
# [player]; sar eax, 16; imul eax, 0x582; mov edx, 0x20000; mov edi, 0x78; mov eax, [eax + factors]") and in the
# Bound's test ("mov eax, [clock]; cmp eax, [cooldown end]; jbe ...; cmp dword [footsteps], 4").
RUN = os.environ.get('TN_RUN', '') not in ('', '0')
SKIP_INTRO = os.environ.get('TN_SKIP_INTRO') == '1'      # the launcher's "Skip the intro videos" (see menu_step)
T_START = time.time()
RUN_F = 1.45
RUN_DIAG = float(os.environ.get('TN_RUN_DIAG') or 0.84)
def _run_adr(pat):
    """the addresses a code pattern holds, from the match where they are the game's data (its memory also has a copy
    of the code not relocated yet)"""
    for m in re.finditer(pat, code, re.S):
        v = [struct.unpack('<I', b)[0] for b in m.groups()]
        if all(0x300000 <= a < 0x500000 for a in v): return v
    return None


_rv = _run_adr(re.escape(bytes.fromhex('a1')) + b'(....)' + re.escape(bytes.fromhex('c1f81069c082050000ba00000200bf780000008b80')) + b'(....)')
_rb = _run_adr(re.escape(bytes.fromhex('a1')) + b'(....)' + re.escape(bytes.fromhex('3b05')) + b'(....)' + re.escape(bytes.fromhex('0f86')) + b'....' +
               re.escape(bytes.fromhex('833d')) + b'(....)' + re.escape(bytes.fromhex('04')))
A_RUN_WHO = _rv[0] + 2 if _rv else (0x441402 if FR else 0x441352)        # the driven suit's number (a word)
A_RUN_F = _rv[1] if _rv else (0x3A577E if FR else 0x3A56CE)             # its speed factor: + number * 0x582
A_RUN_BOUND = _rb[1] if _rb else (0x44140D if FR else 0x44135D)         # the end of the Bound's cooldown
course = {'adr': 0, 'base': 0, 'ecrit': None}
A_RUN_TNP = 0x469A08                      # TN+ doing the run itself (its "Run on Shift"): 0x5255 and a count that moves
tnp_run = {'v': 0, 't': 0.0}


def tnp_court():
    """TN+ has the run in hand: its mark is there and its count moved in the last second (a TN+ stopped dead leaves a
    mark that no longer moves)"""
    try:
        v = struct.unpack('<I', g.read(A_RUN_TNP, 4))[0]
    except BaseException:
        return False
    if v >> 16 != 0x5255: return False
    now = time.time()
    if v != tnp_run['v']: tnp_run['v'] = v; tnp_run['t'] = now
    return now - tnp_run['t'] < 1.0


def courir(avoid=None):
    """each turn of the main loop, in a mission: the Bound kept off, the speed factor raised while Shift is down.
    avoid: in co-op, the guest's suit record, which TN+ coop7's cave holds in the driven suit's word during his own
    control pass (coop_run.py): a read falling in it is not the host's suit, that turn is left"""
    if tnp_court(): course['ecrit'] = None; return                        # (TN+ does it: nothing of it is touched)
    try:
        kb = struct.unpack('<I', g.read(KB_PTR, 4))[0]
        if not 0 < kb < 0x400000: return
        qui = struct.unpack('<H', g.read(A_RUN_WHO, 2))[0]
        if qui == avoid: return
        adr = A_RUN_F + qui * 0x582
        if course['adr'] != adr: courir_fin(); course['adr'] = adr        # (another suit driven: the first one's own pace back)
        cur = struct.unpack('<i', g.read(adr, 4))[0]
        if not 0x10000 <= cur <= 0x2000000: return                        # (not a suit's factor: nothing is touched)
        if g.read(A_RUN_BOUND, 4) != b'\xff\xff\xff\x7f': g.write(A_RUN_BOUND, b'\xff\xff\xff\x7f')
        st = g.read(kb + 0x410 + 0x2A, 0x0D)                              # the two Shift keys' states (0x2A, 0x36)
        tenu = bool((st[0] | st[0x0C]) & 1) and not curseur['menu']
        if cur != course['ecrit']: course['base'] = cur                   # the game's own value (the first time, or changed by it)
        # (forward or back with a sidestep: the game adds the two, and with the factor raised the run went 1.4 times
        # faster sideways-forward than straight, 3.2 to 3.7 units a second against 2.3 to 2.7, measured 05/12/2026;
        # walking does not. The run's pace whichever way: the factor over the square root of 2 then)
        mv = g.read(kb + 0x410 + 0x11, 0x1E)                              # W 0x11 ... X 0x2D, Z 0x2C, C 0x2E: the game's own keys
        diag = bool((mv[0] | mv[0x2D - 0x11]) & 1) and bool((mv[0x2C - 0x11] | mv[0x2E - 0x11]) & 1)
        want = int(course['base'] * RUN_F * (RUN_DIAG if diag else 1.0)) if tenu else course['base']
        if cur != want: g.write(adr, struct.pack('<i', want))
        course['ecrit'] = want if tenu else None
    except BaseException:
        pass


def courir_fin():
    """the suit's own speed factor back if it is still this bridge's, the Bound free again"""
    if tnp_court(): course['ecrit'] = None; return
    try:
        if course['adr'] and course['ecrit'] is not None and struct.unpack('<i', g.read(course['adr'], 4))[0] == course['ecrit']:
            g.write(course['adr'], struct.pack('<i', course['base']))
        course['ecrit'] = None
        if g.read(A_RUN_BOUND, 4) == b'\xff\xff\xff\x7f': g.write(A_RUN_BOUND, bytes(4))
    except BaseException:
        pass


def tnp_touches():
    try:
        st, site = struct.unpack('<II', g.read(KB_TNP_STATE, 8))
        if st != 2 or not 0x200000 < site < 0x340000: return False
        c = g.read(site, 5)
        return c[0] == 0xE8 and (site + 5 + struct.unpack('<i', c[1:5])[0]) & 0xffffffff in KB_TNP_MAP_FN
    except BaseException:
        return False
import walk_anim
marche = walk_anim.WalkAnim()
MARCHE_LOIN = os.environ.get('TN_FARWALK') == '1'     # (TN_FARWALK=1 : marche apprise rejouee ; sinon pas de pose,
                                                      # le visualiseur les fait marcher : viewer.gd _gait)
LOURDES = {2, 5, 20, 23}                 # armures lourdes (SFC / Hegemony Heavy PBA : RESGAME 382) : plus grandes
OS_JAMBES = ((6, 4), (4, 2), (2, 0), (7, 5), (5, 3), (3, 1))          # hanche-genou-cheville-orteil, gauche puis droite
OS_BRAS = ((9, 10), (9, 11), (10, 12), (12, 14), (11, 13), (13, 15))  # cou-epaules, epaule-coude-main
# pieces articulees (porte du vaisseau, tourelles) : le jeu passe a son interpreteur de modeles deux mots de la fiche de
# l'objet (routine 0x293AA0 de l'exe anglais), fiche n = mot a +3 de l'entree : (debut, pas, decalage des deux mots)
FICHES_ART = {c: (b + (0xB0 if FR else 0), p, d) for c, (b, p, d) in
              {2: (0x3A19E8, 0x128, 0x124), 3: (0x39E590, 0x14F, 0x14B), 4: (0x39C750, 0x79, 0x70)}.items()}
arts_vus = set()                              # objets deja envoyes avec un angle (envoyes ensuite meme revenus a 0)
joints_prev = {}                          # entite -> (articulations brutes, x, y) du tour precedent
print('exe %s' % ('francais' if FR else 'anglais'))

# Mission file being played. FFLoadMission (EN 0x244BDC) builds its name in a buffer (sprintf "miss%d.res", or for a
# Random Scenario Builder mission the RESCUSTM 0x974 list item: missaim.res, missice.res...), then copies it to a
# second buffer: read that copy. Not a name there (main menu, unknown exe): the first such name in the game's data.
MIS_COPIE, MIS_SPRINTF = (0x37069E, 0x428BE0) if FR else (0x3705EE, 0x428B30)
MIS_RE = re.compile(rb'(?<![a-z0-9_])miss[a-z0-9]+\.res', re.I)


def fichier_mission():
    nom = g.read(MIS_COPIE, 16).split(b'\0', 1)[0]
    if MIS_RE.fullmatch(nom):
        return nom.decode('ascii', 'ignore').upper()
    noms = {0x340000 + m.start(): m.group() for m in MIS_RE.finditer(g.read(0x340000, 0x140000))}
    if not noms:
        return None
    return noms.get(MIS_SPRINTF, noms[min(noms)]).decode('ascii', 'ignore').upper()


viewer = None
if '--launch' in sys.argv:
    import os, subprocess
    mission = fichier_mission()                  # lance depuis les menus : None, la mission suit ('MIS')
    res = sys.argv[sys.argv.index('--res') + 1] if '--res' in sys.argv else '1600x900'
    godot = os.environ.get('GODOT', r'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe')
    vpath = os.environ.get('TN_VIEWER', os.path.dirname(os.path.dirname(os.path.abspath(__file__))))   # le depot
    print('mission', mission, '-> Uplink', res)
    pos = ['--position', os.environ['TN_POS']] if 'TN_POS' in os.environ else []   # tests : fenetre hors ecran
    # a size as large as the screen (1920 x 1080 chosen on a 1920 x 1080 screen): as a window, Windows keeps its
    # taskbar over it and the bottom of the picture is cut. Fullscreen then, as the "Fullscreen" choice
    if res != 'native' and 'TN_POS' not in os.environ:
        try:
            import ctypes
            try: ctypes.windll.shcore.SetProcessDpiAwareness(2)
            except OSError: pass
            lw, lh = (int(v) for v in res.lower().split('x'))
            if lw >= ctypes.windll.user32.GetSystemMetrics(0) and lh >= ctypes.windll.user32.GetSystemMetrics(1):
                print('Uplink: %s does not fit the screen as a window, fullscreen' % res, flush=True)
                res = 'native'
        except Exception:
            pass
    taille = ['--', '--live', '--native'] if res == 'native' else ['--resolution', res] + pos + ['--', '--live']   # native : plein ecran
    viewer = subprocess.Popen([godot, '--path', vpath] + taille + (['--mission', mission] if mission else []) + (['--hud'] if HUD else []) + (['--play'] if PLAY else []) +
                              (['--coop-host'] if '--guest-remote' in sys.argv else []))
    print('visualiseur pid %d' % viewer.pid, flush=True)
    if '--guest' in sys.argv:                   # coop: the guest's window (same Uplink, other ports, no HUD)
        import coop_guest
        gviewer = coop_guest.launch(godot, vpath, mission)
        print('guest window pid %d' % gviewer.pid, flush=True)

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
# TN_TAPE = a file: everything this bridge tells Uplink (the state, port 47821; the game's screen for the HUD and the
# mission's name, port 47823) is also kept there, each packet with its time (a double, the port, the length, the
# packet). Played back to an Uplink with no game behind it, that is a demo one can pause, wind back and look around
# in (demo_tape.py): a film of the world's state and not of the keys.
_tape_file = open(os.environ['TN_TAPE'], 'wb', buffering=1 << 20) if os.environ.get('TN_TAPE') else None


# The clip key (Uplink's "Record on/off", 'TREC' + 1 / 0 on its input port): a film of what Uplink is shown from that
# moment, kept as the demos' tape above but in a file of its own (TN_CLIP_DIR, the launcher's Demos\Clips: a folder per
# clip, tape.raw while it records, packed into tape.gz when it stops by demo_tape.finish_clip in a thread). It starts
# whole: the last packet of each kind that comes all the time, the screen's mode and the mission's name, are written
# first (as demo_tape's jump). Only in a mission (the film needs its mission); stopped when the mission ends, after
# CLIP_MAX seconds, or when Uplink quits (then the launcher packs what is left). Not during a demo (its own tape).
# News for Uplink (not on the film): 'TREC' + a code: 1 recording (+ its folder), 0 stopped (being saved), 2 saved + its size (KB,
# uint32) + its name, 3 not in a mission, 4 failed, 5 not during a demo, 6 stopped at the time limit
CLIP_DIR = os.environ.get('TN_CLIP_DIR', '') if '--play' in sys.argv else ''
CLIP_MAX = 20 * 60
_news = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)


class _Tape:
    # (the HUD's pictures, HCM + PAL + HUZ with one number for the three, are most of the weight: ten a second are
    # kept; the menus' pictures, SCR, are not: the film is the mission's)
    kept, last = b'', 0.0
    clip = None                     # the clip being recorded: its tape.raw
    clip_info = None                # its folder, name, mission's file and start
    seen, count = {}, {}            # the last packet of each kind, how many came (a clip starts from them)
    mis = (0.0, '')                 # the mission's name the HUD last told (every second in a mission), and when
    def __init__(self, sock):
        self.sock = sock
    @staticmethod
    def note(pk, port):
        if port == 47823:
            k = b'h' + bytes(pk[:3])
            if k == b'hSCR': return
            if k == b'hMIS' and len(pk) > 7:
                _Tape.mis = (time.time(), bytes(pk[7:]).split(bytes(1))[0].decode('ascii', 'ignore'))
        else:
            t = bytes(pk[:4])
            k = t if len(t) == 4 and all(65 <= c <= 90 or 48 <= c <= 57 for c in t) else (b'raw<' if len(pk) < 200 else b'raw>')
            if k in (b'BEAM', b'DEMO', b'NCLP'): return
        _Tape.seen[k] = (port, bytes(pk))
        _Tape.count[k] = _Tape.count.get(k, 0) + 1
    def sendto(self, pk, addr):
        if addr[1] in (47821, 47823):
            if CLIP_DIR: _Tape.note(pk, addr[1])
            c = _Tape.clip
            if _tape_file or c:
                keep = True
                if addr[1] == 47823:
                    tag = pk[:3]
                    if tag == b'SCR': keep = False
                    elif tag in (b'HCM', b'PAL', b'HUZ') and len(pk) >= 7 and pk[3:7] != _Tape.kept:
                        now = time.time()
                        if now - _Tape.last < 0.1: keep = False
                        else: _Tape.kept, _Tape.last = pk[3:7], now
                if keep:
                    # one write for the header and the packet: three threads send (state, HUD, menus), and two writes
                    # let another's header in between (the film cut short at that packet)
                    line = struct.pack('<dHI', time.time(), addr[1], len(pk)) + bytes(pk)
                    if _tape_file: _tape_file.write(line)
                    if c:
                        try: c.write(line)
                        except (ValueError, OSError): pass     # (closed meanwhile: the clip stopped)
        return self.sock.sendto(pk, addr)
    def __getattr__(self, n):
        return getattr(self.sock, n)


def clip_tell(code, extra=b''):
    try: _news.sendto(b'TREC' + bytes([code]) + extra, ('127.0.0.1', 47821))
    except OSError: pass


def clip_start():
    if not CLIP_DIR:
        return clip_tell(5 if os.environ.get('TN_DEMO') else 4)
    if _Tape.clip:
        return clip_tell(1)
    t, nom = _Tape.mis
    if not nom or time.time() - t > 3.0:
        return clip_tell(3)
    m = re.search(r'(\d+)', nom)
    name = '%s  %s' % ('Mission %d' % int(m.group(1)) if m else nom, time.strftime('%Y-%m-%d %H.%M.%S'))
    d = os.path.join(CLIP_DIR, name)
    try:
        os.makedirs(d, exist_ok=True)
        f = open(os.path.join(d, 'tape.raw'), 'wb', buffering=1 << 20)
        now = time.time()
        for k, (port, p) in list(_Tape.seen.items()):        # (what the film starts from: the screen's mode, the
            if _Tape.count.get(k, 0) >= 20 or k in (b'hMIS', b'hMOD'):   # mission's name, the last state, HUD...)
                f.write(struct.pack('<dHI', now, port, len(p)) + p)
        import json
        json.dump({'name': name, 'mission': int(m.group(1)) if m else 0, 'made': time.strftime('%Y-%m-%d %H.%M.%S'),
                   'uplink': os.environ.get('TN_UPLINK_VERSION', ''), 'kind': 'clip'},
                  open(os.path.join(d, 'demo.json'), 'w', encoding='utf-8'), indent=1)
    except OSError as ex:
        print('clip: could not start: %r' % (ex,), flush=True)
        return clip_tell(4)
    _Tape.clip_info = (d, name, nom, now)
    _Tape.clip = f
    print('clip: recording %s' % name, flush=True)
    clip_tell(1, d.encode('utf-8'))                       # (its folder: Uplink keeps a picture there, preview.jpg)


def clip_stop(code=0, pack=True):
    f = _Tape.clip
    if not f:
        return
    _Tape.clip = None
    d, name, nom, t0 = _Tape.clip_info
    try: f.close()
    except OSError: pass
    print('clip: stopped after %.0f s' % (time.time() - t0), flush=True)
    clip_tell(code)
    if not pack:
        return                                            # (Uplink quits: the launcher packs it, demo_tape finish)
    def packer():
        try:
            import demo_tape
            info = demo_tape.finish_clip(d)
            kb = int(info.get('bytes', 0)) // 1024
            clip_tell(2, struct.pack('<I', kb) + name.encode('utf-8'))
            print('clip: saved %s, %.0f s, %d KB' % (name, info.get('seconds', 0), kb), flush=True)
        except BaseException as ex:                       # (pack ends with SystemExit on an empty tape)
            print('clip: could not be saved: %r' % (ex,), flush=True)
            clip_tell(4)
    threading.Thread(target=packer, daemon=True).start()


import atexit
atexit.register(lambda: clip_stop(pack=False))      # (the bridge ending: the tape closed whole)


def clip_tick():
    """The clip stops by itself: the mission over (its name no longer told) or another, or the time limit"""
    if not _Tape.clip:
        return
    t, nom = _Tape.mis
    d, name, cnom, t0 = _Tape.clip_info
    now = time.time()
    if now - t > 20.0 or nom != cnom:
        clip_stop()
    elif now - t0 > CLIP_MAX:
        clip_stop(6)


if _tape_file or CLIP_DIR:
    s = _Tape(s)

# HUD (--hud) : l'ecran du jeu 320 x 400 (tampon factice du mode HD) avec la 3D rendue transparente, comme le fait
# le code HD pour poser sa 3D (un pixel de la fenetre 3D est de la 3D s'il est egal au pixel de l'image HD a la
# colonne double). Port 47823 : un paquet 'PAL' (palette 768 o + fenetre 3D FX0 FY0 FW FH en mots), puis 5 paquets
# 'HUD' de 80 lignes (index, alpha) par image, ~30 par seconde.
HUD = '--hud' in sys.argv
HB, SB, VA, FX, FY, FWV, FHV, FWWV, FSI = 0x466100, 0x46612C, 0x466134, 0x4661A8, 0x4661AC, 0x4661B0, 0x4661B4, 0x4661B8, 0x466208
PAL = 0x44AF40 if FR else 0x44AE90        # palette de l'ecran du jeu
VEG = 0x3C5ECC if FR else 0x3C5E1C        # carte de vegetation en cours (128 x 128) : un arbre detruit vide sa case
veg_prev, veg_t, veg_sent = None, 0.0, 0.0
# carte du sol de la mission (513 x 513 sommets de 3 octets : tuile, hauteur), pointee depuis les donnees fixes : le
# jeu allume le bit 0x40 de la tuile d'un sommet brule (arbre detruit, explosion) ; le pointeur valable est celui
# dont la hauteur sous le joueur est la sienne
SOL_PTRS = (0x36F5BA, 0x36FDC2) if FR else (0x36F50A, 0x36FD12)
BRULE = re.compile(b'[' + bytes([0x40]) + b'-' + bytes([0x7f]) + bytes([0xc0]) + b'-' + bytes([0xff]) + b']', re.S)
brule_prev, brule_t, brule_sent = None, 0.0, 0.0
# nuages : decalage de la texture du ciel (texels 16.16, u puis v), qui avance avec le vent ; la position du joueur
# s'y ajoute a l'affichage (plafond a la hauteur de la mission, 1 texel par unite) ; 0xC plus bas, la phase du
# balancement des nuages du desert (+193 par tic)
NUAGES = 0x427E6C if FR else 0x427DBC
# Sky pictures (the Earth, the moon: EN 0x2A80FC) keep the pixels they have in the game's own 320x400 display: what the
# viewer needs to give them the same angles ('SKYP' + f32 x 3, with SKYO): the main view's half width in that display
# (word 0x35C778: 320 full view, 298 or 318 the cockpit's 3D window), its rows per unit of tangent at the normal zoom
# (the main camera's fy, +0xC, over the helmet zoom) and the helmet zoom (1.5 ** level, high word of 0x38FBE0)
VUE_L = 0x35C798 if FR else 0x35C778
CAM_FY = 0x38FBE0 if FR else 0x38FB30
ZOOM_NIV = 0x38FC92 if FR else 0x38FBE2
skyp_last = [None]
def skyp(always=False):
    # Ten times a second, and at once when the helmet zoom or the view's width changes, just before the view's state
    # (the same picture of the viewer then has both): every tenth of a second only, the Earth was drawn a zoom step
    # too big, or too small, for up to that long at each step (the view zoomed already, its size not yet).
    try:
        fx0, niv = u16(VUE_L) / 2, u16(ZOOM_NIV)
        if not always and (fx0, niv) == skyp_last[0]: return
        zr = 1.5 ** niv if niv <= 3 else 1.0
        fy0 = d32(CAM_FY) / 65536 / zr
        if not 1.6 < fy0 / max(fx0, 1) < 1.7: fy0 = fx0 * 5 / 3         # (a camera being set up: a 4:3 view's)
        if 100 <= fx0 <= 170:
            s.sendto(b'SKYP' + struct.pack('<3f', fx0, fy0, zr), ('127.0.0.1', 47821))
            skyp_last[0] = (fx0, niv)
    except BaseException:
        pass
# the game's haze table (hazing.py): the k it is drawn with goes to the viewer's fog ('HAZE' + k f32, each second)
BRUME = hazing.table_address(code, 0x200000)
brume_t = 0.0
# The game's infrared vision (key I): its vision mode byte, 0 off, 1 switching on, 2 on, 3 switching off. The toggle
# (0x292180) flips 0 -> 1 or 2 -> 3, each HUD frame (0x2629ed) steps 1 -> 2 and 3 -> 0; the setter (EN 0x26b8f8, FR
# 0x26b908: cmp al, [mode]) takes the picture's colour ramp from its table (EN 0x35AECC, FR 0x35AEEC). On = 1 or 2,
# the game's own test (0x26b970). Checked in both exes' code. (The byte read before, 0x38A34E / 0x38A3FE, was the
# middle panel's fill type: right only while that panel showed the map in the cockpit view)
VISION = 0x35AE00 if FR else 0x35ADE0
# the player's waypoint (a click on the cockpit's map): x, y 16.16, x = 0: none. The game draws it in its own 3D (a
# purple wire pyramid and its distance: drawobj.c, routine 0x29BA3C of the English exe, 0x29BA2C of the French one),
# which the viewer does not show: it draws its own, turned by the game's own angle word: the routine draws the
# pyramid at that heading, then adds 1/256 of a turn (each 3D view it draws: "mov dh, [a + 1] / ... / mov ax, [a] /
# inc dh"; never reset, it keeps its phase from one waypoint to the next).
#   'WAYP' + x, y (f32) + the angle word (u32, 0..65535), 10 times a second
BALISE = 0x3900A0 if FR else 0x38FFF0
_s = [(struct.unpack('<I', m.group(1))[0], struct.unpack('<I', m.group(2))[0]) for m in re.finditer(
    re.escape(bytes.fromhex('8a35')) + b'(....)' + re.escape(bytes.fromhex('886424228854240166a1')) + b'(....)' +
    re.escape(bytes.fromhex('fec6')), code, re.S)]
_s = [b for a, b in _s if a == b + 1 and 0x300000 <= b < 0x500000]
BALISE_ANGLE = _s[0] if len(_s) == 1 else (0x41E2D8 if FR else 0x41E228)
# the main view's own entity (word): the player's, or his drone's while its picture is swapped with the HUD's (the
# VIEW button of the drone's camera panel: "DRONE VIEW" in red; the panel then shows the player's own view). The
# main camera is then the drone's: where it is, along its heading, with the pitch the game gives that view; the
# panel's (4) is the player's own, read in the shared viewpoint like the other side views
VUE_ENT = 0x38FC90 if FR else 0x38FBE0
# vues annexes du HUD (camera du soldat selectionne en bas a gauche : bouton VUE ; camera de la sonde a droite) : le
# jeu les dessine avec le point de vue partage de ses vues secondaires (0x41EB68 dans l'exe anglais, x, y, z 16.16),
# qui ne tient leur position que le temps de leur dessin (le reste du temps : celle du joueur). Lu en rafale a chaque
# tour ; son entite (mot a +0x5A : equipier ou sonde ; le joueur = la vue principale) dit laquelle. Cadres dans l'ecran 320 x 400 : VUE (17, 276)-(99, 380), sonde
# (217, 264)-(299, 368) (regions 1 et 3 de la table 0x389DF8).
#   'SUBV' + n (u8) + n x [panneau (u8 : 1 VUE, 2 cible, 3 sonde, 4 the player's own view in the drone's panel,
#   5 to 7 the 360 view's left, back and right cameras, 8 the player's own view in the map's panel; + 0x80: the
#   drone is coming back, its panel shows "DRONE / RECALLED" and no buttons, see RAPPEL),
#   entite (i32), x, y, z, cap, tangage, zoom (f32),
#   cadre x0, y0, x1, y1 (i16)] + the locked target's entity (u16; 0: none, or no target camera sent)
VUEPT = 0x41EC18 if FR else 0x41EB68
MODES = 0x38FCC2 if FR else 0x38FC12     # mode des panneaux du cockpit (octet, pas de 32) : 4 VUE, 0x15 camera de cible
CAMS = 0x3900C0 if FR else 0x390010      # cameras des panneaux (pas de 0xBA) : zoom 16.16 en tete
REGIONS = game_addr.ga(0x389DF8)         # table des cadres des panneaux du cockpit en cours (pointeurs ; x0, y0, x1, y1 a +8)
                                         # (French: 0x389EAC, +0xB4; 0x389EA8 read before is WIN3D's)
# the cockpit's three panels (left, middle, right), 32 bytes apart: mode (+0x12: 8 = the HUD's own view, swapped with
# what the panel showed; 13 to 15 = the 360 view's cameras, left, behind and right), the heading the panel adds to its
# view (+0x28, a word). A panel in mode 8 while the main view is still the player's: the map is in the HUD (the
# game's own picture: the HUD thread then sends the 3D window as it is, carte_hud)
PANNEAUX = MODES - 0x12
# the player's drone recalled (byte, English 0x3968B4, set by RECALL / Ctrl+Home 0x283AFC until it is put away): its
# panel (modes 0x11 and 0x13, 0x274F30) then draws its camera on the whole panel, "DRONE / RECALLED" in red (0x44)
# at 24, 24 over it and no button bar (the game's text was hidden under Uplink's camera, its buttons' place showed
# the game's own picture). The other red line there, the Explod-O-Drone's target lock (0x3968B5 and a target, 40, 15),
# comes with its buttons: the viewer lets the game's red letters through anywhere on that panel
RAPPEL = 0x3968B4 + (0xB0 if FR else 0)
carte_hud = False
echange_hud = False          # a panel shows the HUD's own view (mode 8): something is swapped with the HUD
hud_carte_n = 0              # pictures running whose 3D window is not the game's 3D (send_hud)


def cadres():
    """cadres des panneaux du bas (y0 > 200) du cockpit en cours, de gauche a droite (ils changent d'une armure a l'autre)"""
    out = []
    for k in range(8):
        p = struct.unpack('<I', g.read(REGIONS + 4 * k, 4))[0]
        if not 0x380000 <= p < 0x3A0000: continue
        r = struct.unpack('<4h', g.read(p + 8, 8))
        if r[1] > 200 and 40 < r[2] - r[0] < 120: out.append(r)
    return sorted(out)
OEIL = 0x38FBCC if FR else 0x38FB1C    # hauteur de l'oeil ajoutee par le jeu (16.16)
vues = {}                                 # panneau -> (temps, entite, x, y, z, cap)
nuages_t = 0.0
# SKYO's 17th byte, to an online co-op guest only: 1 the game stands still (its pause flag A_PAUSE, or its clock not
# moved for SKY_STILL s: a pause, one of its screens over the mission), 0 it runs. The viewer holds its sky on it
# (viewer.gd sky_flag): a co-op guest online only had his views' stamp and the offsets, relayed every 2 s while they do
# not change (coop_guest.py relay), and his clouds stopped in play and went on through a real pause (13/12/2026). An
# older viewer reads 16 bytes. The host's window and a local guest get the 16 bytes as before.
SKY_STILL = 0.25
clk_vu, clk_vu_t, nuages_fixe = None, 0.0, None
# grenade fumigene : a l'impact le jeu cree une entite 6/29 (la meme que la poussiere d'un tir laser) qui ne bouge pas
# et vit ~17 s ; le nuage est un systeme de particules du moteur (dessin : routine 0x29DF38 puis 0x2A56A8 de l'exe
# anglais). Fiche n = mot a +3 de l'entree : FUM_REC + n * 0x2C, poignee (int32) a +0xA (-1 : aucune). Variables du
# moteur (des pointeurs) : HANDLES[poignee] = numero du systeme si ; DESCS + si * 16 : centre x, y, z (16.16, = la
# position de l'entite), +0xE = 8 pour la fumee (7 : la poussiere rouge d'un laser, 8 particules, 0,4 s) ; ANGLES +
# si * 8 : trois angles u16, le troisieme = lacet (le nuage tourne sur lui-meme, ~36 deg/s) ; RANGES + si * 4 :
# premiere particule et (au mot suivant) fin ; PARTS + i * 12 : x, y, z (int16, 2048 = 1 unite, dans le repere tourne
# du systeme), +8 taille (24 a 127, grandit en montant), +9 couleur (253 : gris), +10 vie restante (~40 par seconde).
# Un nuage : ~190 particules au depart, de moins en moins (les dernieres vers 17-20 s), jusqu'a ~3,5 au-dessus du sol
# et ~1 a 2 unites autour. Adresses par signatures (exe anglais ou francais : donnees decalees de 0xB0)
FUM = {}
for _nom, _sig in (('REC', rb'\x8b\x50\x01\xc1\xfa\x10\x8d\x04\x95\x00\x00\x00\x00\x29\xd0\xc1\xe0\x02\x29\xd0\xbf(....)'
                            rb'\xc1\xe0\x02\x01\xc7\x83\x7f\x0a\xff'),
                   ('HANDLES DESCS', rb'\x56\x57\x55\x89\xc6\x85\xc0\x7c\x0b\xa1(....)\x83\x3c\xb0\x00\x7d\x07\x89\xf0\xe8....'
                                     rb'\xa1....\x8b\x34\xb0\x89\xf0\x8b\x3d(....)'),
                   ('RANGES PARTS', rb'\x0f\xb6\xe8\xa1(....)\x01\xc6\x8b\x46\x04\x8b\x1e\x8a\x4c\x24\x1c\x29\xd8\x8b\x15(....)'),
                   ('ANGLES', rb'\x8d\x1c\xd5\x00\x00\x00\x00\x8b\x15(....)\x01\xda\x0f\xbf\x1a')):
    _m = re.search(_sig, code, re.S)
    if _m:
        FUM.update({k: struct.unpack('<I', _m.group(j + 1))[0] for j, k in enumerate(_nom.split())})
if len(FUM) != 6:
    print('fumee : signatures introuvables (nuages non envoyes)', FUM)
    FUM = {}
# A dead soldier's suit bursts into armour pieces (a 6/33 pile entity). The game keeps each burst in one of 12 slots
# (in use: a byte each, set by the allocator 0x2823dc); slot k's record, BURST + k * 0x3A9, holds the suit (+0, dword)
# and the pile entity (+0x3A7, word); the pile's effect record (FUM REC + n * 0x2C) holds k at +0xA (its draw:
# 0x29ca48). EN 0x39250C / 0x392500, FR 0x3925BC / 0x3925B0, by signature
PILES = {}
for _nom, _sig in (('BURST', rb'\x8b\x4c\xa8\x0a\x88\x14\x24\x69\xd1\xa9\x03\x00\x00\x66\xa1....\x66\x8b\x0d....\x81\xc2(....)'),
                   ('FLAGS', rb'\x8a\x15(....)\x31\xc0\x84\xd2\x74.\x40\x83\xf8\x0c')):
    _m = [struct.unpack('<I', m.group(1))[0] for m in re.finditer(_sig, code, re.S)]
    _m = [a for a in _m if 0x300000 <= a < 0x500000]
    if len(_m) == 1:
        PILES[_nom] = _m[0]
if len(PILES) != 2 or 'REC' not in FUM:
    print('armures : signatures introuvables (morceaux sans armure)', PILES)
    PILES = {}
# A decor object's picture: its decor record (9 bytes, n = word +3 of its entry) holds at +6 the picture slot, 1 once
# a plant has been hit (its burnt stump; a second hit removes it). Written by the damage routine "mov byte [esi*8 +
# esi + etat], 1" (EN 0x28e242: 0x3BA086), read by the draw 0x29ad22. Sent as bit 1 of the entity's active int
_s = [struct.unpack('<I', m.group(1))[0] for m in re.finditer(rb'\xc6\x84\xc6(....)\x01', code, re.S)]
_s = [a for a in _s if 0x300000 <= a < 0x500000]
DECOR_ETAT = _s[0] if len(_s) == 1 else None
if DECOR_ETAT is None:
    print('decor : signature introuvable (plantes touchees dessinees intactes)')
fumee_t, fumee_prev, fx_prev = 0.0, False, ()
# un arbre qui saute (et une armure qui eclate) : boule de feu 6/23, puis le meme nuage qu'une grenade fumigene (meme
# systeme, ~190 particules, 1 a 15 s) au meme endroit. Uplink dessine deja la fumee d'un arbre (sa colonne noire) :
# un nuage ne pres d'une 6/23 vue dans les 3 s avant (ou juste apres) n'est pas envoye, il serait pris pour un ecran
EXPLOS = []                              # (temps, x, y) des 6/23 vues
SORTES = {}                              # entite -> [premiere vue, x, y, nuage d'arbre]
# meteo (neige, pluie) : octet 0x27 de l'en-tete de mission (ressource 178 du MISSnn.RES : 0 rien, 1 neige, 2 pluie),
# moins 1 = GENRE (0xFF : aucune) ; le mot suivant divise la surface de la vue en flocons (40 : mission 36, 80 : 21).
# Ce sont des points de l'ecran, pas des objets du monde : par vue (4 blocs de 0x33 octets a VUES) +9 couleur,
# +0xA/+0xB derive laterale min/max, +0xC/+0xD chute min/max, +0x12 tableau (6 octets : x, y en 1/16 de pixel,
# profondeur 16-32, forme), +0x16 nombre, +0x2A x0, y0, x1, y1 (la vue + 1/8 autour). Le jeu les fait tomber,
# trembler et glisser avec les mouvements de la camera, et les intercale dans son dessin par tranches de profondeur.
# Uplink dessine sa propre chute autour de sa camera : il lui faut le genre, la couleur, les vitesses et la densite.
# (ETAT : un etat du dessin, +0x20 non nul = pas de meteo dessinee ; SON : la boucle sonore de la pluie, inutilisee)
METEO = {}
for _nom, _sig in (('ETAT VUES', rb'\x83\xec\x0c\x89\xd3\x8b\x15(....)\x83\x7a\x20\x00\x0f\x85....\x89\xc2\xc1\xe0\x02'
                                  rb'\x29\xd0\x89\xc2\xc1\xe0\x04\xbe(....)'),
                   ('SON GENRE', rb'\x88\x04\x24\x89\xd6\x8b\x15(....)\xa2(....)\x85\xd2\x7c')):
    _m = re.search(_sig, code, re.S)
    if _m:
        METEO.update({k: struct.unpack('<I', _m.group(j + 1))[0] for j, k in enumerate(_nom.split())})
if len(METEO) != 4:
    print('meteo : signatures introuvables (neige non envoyee)', METEO)
    METEO = {}
# The ground tiles as the game holds them: while it snows (kind 1) its routine 0x2B0358 lays snow texels (palette
# 29-32) on them, one a tile every 45-70 ticks (and on their 16 x 16 copies, which its far ground is drawn with, at the
# same rate a texel). TUILES: its 64 pointers to them (EN 0x41DC40, FR 0x41DCF0: the cell drawer's "mov eax, [eax*4 +
# tuiles]"). Sent as 'TEXL' (first tile, count, the tiles' 4096 palette indices each, deflated), two tiles every
# tenth of a second, a pair only when it changed (or every 10 s): the viewer lays them on its ground.
_m = [struct.unpack('<I', m.group(1))[0] for m in re.finditer(
    rb'\xa8\x40\x74\x0a\x83\xe0\x3f\xe8....\xeb\x07\x8b\x04\x85(....)', code, re.S)]
TUILES = _m[0] if _m and all(a == _m[0] for a in _m) and 0x300000 <= _m[0] < 0x500000 else None
if TUILES is None:
    print('tuiles du sol : signature introuvable (neige au sol non envoyee)')
tuiles_t, tuiles_k, tuiles_prev = 0.0, 0, {}


def tuiles_sol():
    """Next two ground tiles as a 'TEXL' packet (None: nothing new to send)."""
    global tuiles_k
    ptrs = struct.unpack('<64I', g.read(TUILES, 256))
    first = tuiles_k
    tuiles_k = (tuiles_k + 2) % 64
    now = time.time()
    if not all(0x300000 <= ptrs[t] < 0x4000000 for t in (first, first + 1)):
        return None
    px = [g.read(ptrs[t], 4096) for t in (first, first + 1)]
    old = [tuiles_prev.get(t) for t in (first, first + 1)]
    if all(o is not None and o[0] == p and now - o[1] <= 10.0 for o, p in zip(old, px)):
        return None
    for t, p in zip((first, first + 1), px):
        tuiles_prev[t] = (p, now)
    return b'TEXL' + struct.pack('<BB', first, 2) + zlib.compress(px[0] + px[1], 6)


# The mission's alarm byte (EN 0x371174): set once when an enemy is alerted, cleared at each mission start. The lamps
# of type 57 light up with it (routine 0x29B4D0). Found by its setter (cmp [a],1 / je / mov [a],1 / call ...) and its
# getter (mov al,[a] / ret) right after; sent after the view's body (0 when not found)
ALARME = [struct.unpack('<I', _m.group(1))[0] for _m in re.finditer(
    rb'\x80\x3d(....)\x01\x74.\xc6\x05\1\x01\xe8....\x80\x3d....\x03\x72.\xe9....\x90\xa0\1\xc3', code, re.S)]
ALARME = next((a for a in ALARME if 0x300000 <= a < 0x500000), None)
if ALARME is None:
    print('alarme : signature introuvable (lampes de type 57 laissees eteintes)')


def meteo():
    """'WTHR' + genre (u8 : 0 neige, 1 pluie, 0xFF aucune ou pas dessinee), couleur (u8, palette du jeu), derive
    min/max, chute min/max (i8, en 1/16 de pixel par profondeur et par pas de 32 ms), flocons (u16) et surface de la
    vue (u32, pixels 320 x 200) : la vue principale (la plus large des quatre)."""
    genre = g.read(METEO['GENRE'], 1)[0]
    etat = struct.unpack('<I', g.read(METEO['ETAT'], 4))[0]
    best = None
    for i in range(4):
        w = g.read(METEO['VUES'] + 0x33 * i, 0x33)
        p, n = struct.unpack_from('<I', w, 0x12)[0], struct.unpack_from('<H', w, 0x16)[0]
        x0, y0, x1, y1 = struct.unpack_from('<4h', w, 0x2A)
        if p in (0, 0xFFFFFFFF) or not n or x1 <= x0 or y1 <= y0:
            continue
        if best is None or x1 - x0 > best[0]:
            best = (x1 - x0, w, n, (x1 - x0) * (y1 - y0))
    if genre == 0xFF or best is None or (0x300000 <= etat < 0x4000000 and g.read(etat + 0x20, 4) != b'\0\0\0\0'):
        return b'WTHR' + struct.pack('<BBbbbbHI', 0xFF, 0, 0, 0, 0, 0, 0, 0)
    _, w, n, aire = best
    return b'WTHR' + struct.pack('<BB4bHI', genre, w[9], *struct.unpack_from('<4b', w, 0xA), n, aire)


# A system of kind 8 (smoke) is a smoke grenade's cloud or a blown-up tree's (~190 particles at first, for 17 s), or
# one puff of the trail a shell or a missile leaves (16 particles, one second, eight of them along its flight from
# the gun on). The small ones were sent as clouds: the viewer made a thick screen of each, kept for 40 s, right in
# front of the player's eyes (an M-B Cannon's shot: the whole view grey). Told apart once, when first seen.
PETITES = {}


# The game's draw distances (routine 0x2A0E54): an entity is drawn when max(|dx|, |dy|) (whole cells, floored) x k is
# at most 4 x its type's distance, k = (half-angle of the main camera's view + 0x100) >> 11 (4 at the stock zoom). The
# table: 9 rows of 128 bytes (class), loaded from RESTNOBJ 1376 + class at 0x2A0D70 (TN+ scales it): read in memory.
# Sent as one bit per entity ('DRAW'); the viewer hides what the game does not draw when asked (TN_DRAW_DISTANCE=1).
PORTEES = next((a for a in (struct.unpack('<I', _m.group(1))[0] for _m in re.finditer(
    rb'\x31\xf6\x89\xf0\xbf(....)\x05\x60\x05\x00\x00', code, re.S)) if 0x300000 <= a < 0x500000), None)
if PORTEES is None:
    print('distances : signature introuvable (pas de DRAW)')
portees_t, portees_tab = 0.0, b''


def portee(tab, cx, cy, k, table):
    """bitset of the entities the game draws, seen from (cx, cy) (16.16 ints) with the view factor k"""
    bits = bytearray((NENT + 7) // 8)
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o]: continue
        c, t = tab[o + 1], tab[o + 2]
        x, y = struct.unpack_from('<ii', tab, o + 0x0F)
        dx = (((x - cx + 0x80000000) & 0xFFFFFFFF) - 0x80000000) >> 16    # (int32 difference, floored)
        dy = (((y - cy + 0x80000000) & 0xFFFFFFFF) - 0x80000000) >> 16
        d = max(abs(dx), abs(dy))
        if len(table) < 9 * 128: v = 1 << 20              # (no table: drawn whatever the distance)
        else: v = table[c * 128 + t] if c < 9 and t < 128 else 127
        if k == 0 or d * k <= 4 * v:
            bits[i >> 3] |= 1 << (i & 7)
    return bytes(bits)


# Each soldier's own size (0x2817B0, from a random value or the squad's table): its bone lengths in its record
# (SOLDATS + n * 0x582, 16.16): torso +0x2AB, upper arm +0x2BB, forearm +0x2BF, thigh +0x2C3, shin +0x2C7, and the
# legs' reach +0x2ED (0.9 x thigh + shin). Not for the mech (suit 11: its own values there).
taille_t = 0.0
allure_t = 0.0
echelle_vue = 0.0
tl = []


# Its walk as the game computes it (0x280a84, ported in scripts/suit_gait.gd for the suits the game does not pose): the
# record's values from +0xDE on, 16.16: torso +0x1CD, shoulders' height along it +0x1D1, shoulder and hip widths +0x1D5
# / +0x1D9, upper arm, forearm, thigh, shin +0x1DD.., ankle height +0x1ED, foot +0x1F1 / +0x1F5, the feet's lead
# +0x1F9, the paces' speeds +0x207 (walking) / +0x20B (long strides: 1.44 x sqrt(leg x gravity)), the stride +0x20F,
# the feet's gap +0x217, the entity above its feet +0x221, leg lengths +0x2F6 / +0x2FE; the toes' turn (word +0x205),
# the knees' side (+0x1FD) and flat feet (+0x201); and what its AI sets: the pelvis' height factor +0x213, the lean
# wanted (word +0x21D), the stance (byte +0x2BF: 0 standing, 1 crouching, 2 lying), and each arm's aim, which the game
# adds when it draws the suit (0x29C61E): turn from the heading and pitch (words +0x318 / +0x31A left, +0x314 / +0x316
# right), share (16.16, +0x320 left, +0x31C right; 0: the arm as it walks). Crouching or lying, the factor and lean it
# stood with are kept at +0x2C0 / word +0x2C4 (put back when it gets up).
ALLURE = (0x1CD, 0x1D1, 0x1D5, 0x1D9, 0x1DD, 0x1E1, 0x1E5, 0x1E9, 0x1ED, 0x1F1, 0x1F5, 0x1F9, None, 0x207, 0x20B, 0x20F, 0x217,
          0x221, 0x2F6, 0x2FE)


def tailles(tab):
    """[(entity, (thigh, shin, upper arm, forearm, torso, reach))] of the soldiers (suits 0-10) in the table, and
    their walks: [entity, knee side, flat feet, stance, 0, 20 values, height factor, lean wanted, 6 of aim,
    height factor and lean kept from before it crouched], packed"""
    out, allures, vus = [], [], []
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 1: continue
        nf = struct.unpack_from('<H', tab, o + 3)[0]
        if nf > 200: continue
        r = g.read(SOLDATS + nf * 0x582 + 0xDE, 0x324)
        if struct.unpack_from('<I', r, 0)[0] > 10: continue
        v = [struct.unpack_from('<i', r, a - 0xDE)[0] / 65536 for a in (0x2C3, 0x2C7, 0x2BB, 0x2BF, 0x2AB, 0x2ED)]
        if all(0.03 <= x <= 0.6 for x in v):
            out.append((i, tuple(v)))
            tour = lambda a: struct.unpack_from('<h', r, a)[0] / 65536 * 2 * math.pi
            w = [tour(0x205) if a is None else struct.unpack_from('<i', r, a)[0] / 65536 for a in ALLURE]
            if w[13] > 0 and w[14] > w[13] and 0.05 < w[18] < 2.0:
                vus.append((i, struct.unpack_from('<i', r, 5)[0], w[0] + w[18]))
                tr = lambda a: round(struct.unpack_from('<H', r, a)[0] / 256) / 256 * 2 * math.pi   # (to 1.4 degrees: the
                part = lambda a: round(max(0, min(65536, struct.unpack_from('<i', r, a)[0])) / 4096) / 16   # packet changes less)
                allures.append(struct.pack('<ibBBB30f', i, 1 if struct.unpack_from('<i', r, 0x1FD)[0] >= 0 else -1, 1 if r[0x201] else 0,
                                           r[0x2BF], 0, *w, struct.unpack_from('<i', r, 0x213)[0] / 65536, tour(0x21D),
                                           tr(0x318), tr(0x31A), part(0x320), tr(0x314), tr(0x316), part(0x31C),
                                           struct.unpack_from('<i', r, 0x2C0)[0] / 65536, tour(0x2C4)))
    return out, allures, vus


# A pirate's arms (suit 9): at its creation the game draws each arm (5 times in 13) with the captain's sprites
# (0x27F150): the high words of its segments' sprite references, +0x133 (right upper arm) and +0x193 (left), = 873
# (RESTNOBJ 800 + 7 x 10 + 3) for a captain's arm, 866 otherwise. Bit 0 right, bit 1 left. Kept for the pirate's life.
BRAS = {}


def bras(tab):
    """[(entity, mask)] of the pirates in the table"""
    out = []
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 1: continue
        nf = struct.unpack_from('<H', tab, o + 3)[0]
        if nf > 200: continue
        r = g.read(SOLDATS + nf * 0x582 + 0xDE, 0xC0)
        if struct.unpack_from('<I', r, 0)[0] != 9: continue
        w1, w2 = (struct.unpack_from('<H', r, a - 0xDE)[0] for a in (0x135, 0x195))
        if not (800 <= w1 <= 883 and 800 <= w2 <= 883): continue
        out.append((i, (1 if w1 == 873 else 0) | (2 if w2 == 873 else 0)))
    return out


def petite(i, nf, n):
    k = PETITES.get((i, nf))
    if k is None:
        if len(PETITES) > 600: PETITES.clear()
        k = PETITES[(i, nf)] = n <= 48
    return k


def fumees(tab):
    """Les nuages des grenades fumigenes en cours : 'SMKC' + nombre (u8), puis par nuage : entite (i32), centre x, y, z
    (3 f32), nombre de particules (u16), puis par particule x, y, z du monde (3 f32), taille (u8), vie (u8)."""
    d32 = lambda a: struct.unpack('<I', g.read(a, 4))[0]
    hd, ds, rg, pt, an = (d32(FUM[k]) for k in ('HANDLES', 'DESCS', 'RANGES', 'PARTS', 'ANGLES'))
    out = []
    now = time.time()
    EXPLOS[:] = [e for e in EXPLOS if now - e[0] < 4.0]
    for i in range(NENT):
        o = 0x25 * i
        if tab[o] and tab[o + 1] == 6 and tab[o + 2] == 23:
            EXPLOS.append((now,) + tuple(v / 65536 for v in struct.unpack_from('<2i', tab, o + 0xF)))
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 6 or tab[o + 2] != 29:
            continue
        nf = struct.unpack_from('<H', tab, o + 3)[0]
        h = struct.unpack('<i', g.read(FUM['REC'] + nf * 0x2C + 0xA, 4))[0]
        if not 0 <= h < 0x40:
            continue
        si = struct.unpack('<i', g.read(hd + 4 * h, 4))[0]
        if not 0 <= si < 0x40:
            continue
        de = g.read(ds + 16 * si, 16)
        if de[0xE] != 8:                      # la poussiere d'un laser (7) : dessinee comme avant
            continue
        cx, cy, cz = (v / 65536 for v in struct.unpack_from('<3i', de, 0))
        so = SORTES.get(i)
        if so is None or math.hypot(so[1] - cx, so[2] - cy) > 1.0:
            so = SORTES[i] = [now, cx, cy, False]
        so[3] = so[3] or any(-0.6 < so[0] - t < 3.0 and math.hypot(x - cx, y - cy) < 2.5 for t, x, y in EXPLOS)
        if so[3] or now - so[0] < 0.2:     # un arbre, ou pas encore sur (sa boule de feu vient avec, au plus tard juste apres)
            continue
        a0, a1 = struct.unpack('<2I', g.read(rg + 4 * si, 8))
        if not 0 <= a0 <= a1 <= a0 + 1024:
            continue
        if petite(i, nf, a1 - a0):         # a shell's or a missile's trail (16 particles, a second): not a screen of
            continue                       # smoke; drawn particle by particle ('PART', poussieres)
        lacet = struct.unpack('<3H', g.read(an + 8 * si, 6))[2] / 65536 * 2 * math.pi
        c, sn = math.cos(lacet), math.sin(lacet)
        raw = g.read(pt + 12 * a0, 12 * (a1 - a0))
        pts = []
        for k in range(0, len(raw), 12)[:160]:
            px, py, pz = struct.unpack_from('<3h', raw, k)
            pts.append(struct.pack('<3f2B', cx + (c * px + sn * py) / 2048, cy + (-sn * px + c * py) / 2048, cz + pz / 2048,
                                   raw[k + 8], raw[k + 10]))
        out.append(struct.pack('<i3fH', i, cx, cy, cz, len(pts)) + b''.join(pts))
    return out


# Les 6/29 n'ont pas toutes le meme systeme de particules (+0xE du descripteur) : 7 la poussiere rouge d'un tir,
# 8 la fumee (fumigene, arbre qui saute), 9 la trainee d'un jetpack (au pied d'un soldat en vol, plusieurs par seconde
# chez chacun ; mesure le 23/10/2026 : 445 en une minute, toutes au pied d'un soldat). Uplink ne dessine en poussiere
# rouge que la premiere : 'FX29' + nombre (u16) + (entite i32, sorte u8) des autres, a chaque changement, avant les
# entites. Lu une fois par entite (sa fiche ne change pas de sa vie)
# A first entry (-1, 9) says that this bridge sends a jetpack's particles too ('PART', poussieres): the viewer then
# draws them as the game does, not as smoke puffs of its own; (-2, 8) the same for the smoke grenades' clouds (their
# 'SMKC' then only says which 6/29 they are and where).
FX_SORTES = {}                           # (entite, fiche) -> sorte
FX_CHAUD = {}                            # (entity, record) -> (hot, times read): see the entities' state, bit 2


def sortes_29(tab):
    if not FUM: return ()
    hd = ds = None
    out, vus = [], set()
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 6 or tab[o + 2] != 29: continue
        cle = (i, struct.unpack_from('<H', tab, o + 3)[0])
        vus.add(cle)
        k = FX_SORTES.get(cle)
        if k is None:
            if hd is None:
                hd, ds = (struct.unpack('<I', g.read(FUM[n], 4))[0] for n in ('HANDLES', 'DESCS'))
            h = struct.unpack('<i', g.read(FUM['REC'] + cle[1] * 0x2C + 0xA, 4))[0]
            si = struct.unpack('<i', g.read(hd + 4 * h, 4))[0] if 0 <= h < 0x40 else -1
            if not 0 <= si < 0x40: continue     # pas encore de systeme : revu a l'image suivante
            k = FX_SORTES[cle] = g.read(ds + 16 * si + 0xE, 1)[0]
        if k != 7: out.append((i, k))
    for cle in [c for c in FX_SORTES if c not in vus]: del FX_SORTES[cle]
    return ((-1, 9), (-2, 8)) + tuple(out)


# Beams (class 6 type 28: a laser's, an ion rifle's, each bar of a pulsar's bolt...). The game draws one as a line
# from the entity to a second point kept in its record (FUM_REC + n * 0x2C: +0xC x, y, z 16.16; +0x18 its colour in
# the game's palette): a core in that colour (width 0xC0) inside a wider line six colours further (width 0x200);
# colour 0x28: a core 0x20 (width 0x50) inside 0x25 (width 0xC0). Its routine: 0x29DE8C of the English exe, the line
# itself 0x29D2B0. Uplink drew them from the entity alone (dots, or its own beam from the gun to the bolt).
#   'BEAM' + number (u16) + per beam: entity (i32), from x, y, z, to x, y, z (6 f32), colour (u8)
def rayons(tab):
    if not FUM: return []
    out = []
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 6 or tab[o + 2] != 28: continue
        # the game moves the entity and writes its second point anew with each of its pictures (four lines end to
        # end over what the bolt flew in that picture): both ends read together, and again if the entity moved
        # meanwhile; else a line ran from one picture's start to the next one's end (a long streak from the gun)
        for _ in range(3):
            e1 = g.read(A_MASTER + o, 0x25)
            r = g.read(FUM['REC'] + struct.unpack_from('<H', e1, 3)[0] * 0x2C + 0xC, 0xD)
            if g.read(A_MASTER + o, 0x25) == e1: break
        else:
            continue
        if not e1[0] or e1[1] != 6 or e1[2] != 28 or not r or len(r) < 0xD: continue
        x0, y0, z0 = (v / 65536 for v in struct.unpack_from('<3i', e1, 0xF))
        x1, y1, z1 = (v / 65536 for v in struct.unpack_from('<3i', r, 0))
        if not (0 < x1 < 600 and 0 < y1 < 600 and abs(x1 - x0) < 200 and abs(y1 - y0) < 200): continue
        out.append(struct.pack('<i6fB', i, x0, y0, z0, x1, y1, z1, r[0xC]))
    return out


beam_prev, beam_t = False, 0.0


# The pieces a blown-up building throws (class 6 type 32). The game draws each as a slab seen from both sides (its
# routine 0x29B730): a rectangle in one of its textures (index in its table at +0x26 of the effect's record; under 0:
# no texture, its colour 0x25), its half sizes a, b two numbers from 0 to 7 thirty-seconds of a unit taken from the
# entity's address (a = 0: no width, nothing shows; b = 0 still a 2a x 0.5 strip), turned by +0x1B and +0x1D only
# (+0x1F, a random constant, is sent but the game never reads it).
#   'DEBR' + number (u16), then per piece: entity (i32), texture (i32), a, b (float), the three angles (u16)
def debris(tab):
    if not FUM: return []
    out = []
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 6 or tab[o + 2] != 32: continue
        ptr = A_MASTER + o
        a, b = (((ptr >> 4) + 4) & 7) / 32.0, (((ptr >> 7) + 4) & 7) / 32.0
        r = g.read(FUM['REC'] + struct.unpack_from('<H', tab, o + 3)[0] * 0x2C + 0x26, 4)
        if not r or len(r) < 4: continue
        out.append(struct.pack('<ii2f3H', i, struct.unpack('<i', r)[0], a, b, *struct.unpack_from('<3H', tab, o + 0x1B)))
    return out


debris_prev = False


# Dust (class 6 type 29 whose particle system is of kind 7: what a laser, an ion rifle, a pulsar... leaves along its
# shot and at its impact, 8 to 32 particles for ~0.4 s). The game plots each particle as one pixel of its picture
# (its routine 0x2A59DC, kind 7) in a colour of its palette that moves as the particle ages: byte +9 of the particle
# + (the signed byte +0xB x its life at +0xA) >> 8 (an ion rifle: 61 - 100 x life / 256, the dark blues 56 to 61;
# red for a laser). The particle: x, y, z (int16 / 2048), three signed speeds, colour, life, step. Uplink drew red dots scattered at
# random around the entity, whatever the weapon. The engine keeps at most 0x40 systems and 0x400 particles: its
# tables are read whole, five reads whatever their number.
# The other trails are particles too, plotted by the same routine as discs that grow as they come near, through one of
# the game's translucency tables (byte +9: 248 a thin white veil ... 253 nearly black): kind 10 a railgun's thin
# smoke (64 particles, table 249), kind 8 the smoke of a shell or a missile (16 particles, table 250; see petite),
# kind 11 a thermal disruptor's haze (8 particles, which warp what is behind them). They were not drawn (10, 11) or
# drawn as a smoke screen (8). Kind 9, a jetpack's trail: the same discs, smaller (a disc 16 pixels wide at one unit
# against 40 for a shell's smoke: 0x2A5A7C); Uplink drew smoke puffs of its own, up to 1.4 units wide, which veiled
# the view when the player's own were next to the camera.
#   'PART' + number (u16) + per particle: world x, y, z (3 f32), colour (u8), kind (u8), 60 times a second
def poussieres(tab):
    if not FUM: return []
    quels = []
    for i in range(NENT):
        o = 0x25 * i
        if tab[o] and tab[o + 1] == 6 and tab[o + 2] == 29:
            cle = (i, struct.unpack_from('<H', tab, o + 3)[0])
            if FX_SORTES.get(cle) in (7, 8, 9, 10, 11): quels.append(cle)   # (its kind: sortes_29, just before)
    if not quels: return []
    hd, ds, rg, pt, an = (struct.unpack('<I', g.read(FUM[k], 4))[0] for k in ('HANDLES', 'DESCS', 'RANGES', 'PARTS', 'ANGLES'))
    t_hd, t_ds, t_rg, t_an = g.read(hd, 0x40 * 4), g.read(ds, 0x40 * 16), g.read(rg, 0x41 * 4), g.read(an, 0x40 * 8)
    t_pt = g.read(pt, 0x400 * 12)
    out = []
    for i, nf in quels:
        h = struct.unpack('<i', g.read(FUM['REC'] + nf * 0x2C + 0xA, 4))[0]
        if not 0 <= h < 0x40: continue
        si = struct.unpack_from('<i', t_hd, 4 * h)[0]
        sorte = t_ds[16 * si + 0xE]
        if not 0 <= si < 0x40 or sorte not in (7, 8, 9, 10, 11): continue
        a0, a1 = struct.unpack_from('<2I', t_rg, 4 * si)
        if not 0 <= a0 <= a1 <= 0x400: continue
        if sorte == 8 and not petite(i, nf, a1 - a0):
            # a cloud: a smoke grenade's is drawn as the game draws it, particle by particle (its discs, kind 8:
            # 0x2A5A4E); a blown-up tree's is not (the viewer's own column: fumees tells them apart, SORTES)
            so = SORTES.get(i)
            if so is None or so[3] or time.time() - so[0] < 0.2: continue
        cx, cy, cz = (v / 65536 for v in struct.unpack_from('<3i', t_ds, 16 * si))
        lacet = struct.unpack_from('<H', t_an, 8 * si + 4)[0] / 65536 * 2 * math.pi
        c, sn = math.cos(lacet), math.sin(lacet)
        for k in range(12 * a0, 12 * a1, 12):
            px, py, pz = struct.unpack_from('<3h', t_pt, k)
            col = t_pt[k + 9]
            if sorte == 7:
                pas = t_pt[k + 11] - 256 if t_pt[k + 11] > 127 else t_pt[k + 11]
                col = (col + (pas * t_pt[k + 10] >> 8)) & 0xFF
            out.append(struct.pack('<3fBB', cx + (c * px + sn * py) / 2048, cy + (-sn * px + c * py) / 2048, cz + pz / 2048, col, sorte))
    return out


part_prev, part_t, part_sent = False, 0.0, 0.0


# The animated effects (class 6 but the beams, the particles and the debris: sparks, blasts, fireballs, flames): the
# game keeps for each one a descriptor (pointer at +6 of its record) whose picture in turn is at +0x2F (resource <<
# 16 | frame). Uplink played each animation on its own clock from the moment it first saw the entity: ahead of the
# game whenever the game's own time ran slower (a heavy fight, a pause).
#   'ANIM' + number (u16) + per effect: entity (i32), frame (u8), with each update while there are some
ANIM_DESC = {}                            # (entity, record) -> its descriptor


def animations(tab):
    if not FUM: return []
    out, vus = [], set()
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 6 or tab[o + 2] in (0, 28, 29, 31, 32, 33): continue
        cle = (i, struct.unpack_from('<H', tab, o + 3)[0])
        vus.add(cle)
        d = ANIM_DESC.get(cle)
        if d is None:
            d = struct.unpack('<I', g.read(FUM['REC'] + cle[1] * 0x2C + 6, 4))[0]
            if not 0x100000 <= d < 0x4000000: continue      # (not set up yet: seen again at the next update)
            ANIM_DESC[cle] = d
        v = g.read(d + 0x2F, 4)
        if v and len(v) == 4: out.append(struct.pack('<iB', i, v[0]))
    for cle in [c for c in ANIM_DESC if c not in vus]: del ANIM_DESC[cle]
    return out


anim_prev = False


# The SIR's lightning (class 6 type 31, six of them for a shot, alive for a few pictures): no projectile, forked
# lines from the gun. The game keeps each one as chains of nodes (its routine 0x2B372C of the English exe, the walk
# 0x2B36A4): HEADS[+0xA of the effect's record] = its first chain; a chain (8 bytes): +2 first node, +4 last node,
# +6 next chain, +7 0 for the trunk, else a branch; a node (16 bytes): x, y, z (16.16), +0xC the next node. Each
# stretch between two nodes is a line one pixel wide, in a colour that fades with the effect's age (+0xE of its
# record): 0xF + a table's byte at 32 - 8 x age, one table for the trunk (it flickers), one for the branches (pale
# lilac to dark blue: the game's colours 45 to 59). Uplink drew an orange ball at each effect.
#   'BOLT' + number (u16) + per line: from x, y, z, to x, y, z (6 f32), colour (u8), while there are some
_m = re.search(rb'\x89\x14\x24\x0f\xb6\xb8(....)\x85\xff\x74.\x8a\x04\xfd(....)\x88\x44\x24\x04.{0,80}?\x81\xc2(....)\x05....\xff\x14\x24', code, re.S)
ECL = dict(zip(('HEADS', 'DRAPEAU', 'NOEUDS'), (struct.unpack('<I', v)[0] for v in _m.groups()))) if _m else {}
if not ECL: print('eclairs : signature introuvable (le SIR ne sera pas dessine)')
ECL_TRONC = bytes.fromhex('2c2b27272a2a2a2a282625262829' '2a2a282624242628282624212324' '22201e1e1e')
ECL_BRANCHE = bytes.fromhex('2c2c2c2c2c2c2c2b2b2b2b2b2a2a' '2a2a2a2929292928282827272625' '2423232323')
bolt_prev = False


def eclairs(tab):
    if not ECL or not FUM: return []
    quels = [i for i in range(NENT) if tab[0x25 * i] and tab[0x25 * i + 1] == 6 and tab[0x25 * i + 2] == 31]
    if not quels: return []
    chaines = g.read(ECL['DRAPEAU'] - 7, 8 * 256)
    noeuds = g.read(ECL['NOEUDS'], 16 * 520)
    heads = g.read(ECL['HEADS'], 64)
    out = []
    for i in quels:
        nf = struct.unpack_from('<H', tab, 0x25 * i + 3)[0]
        num, age = struct.unpack('<ii', g.read(FUM['REC'] + nf * 0x2C + 0xA, 8))
        if not 0 < num < 64: continue
        v = ((age << 13) + 0x80000000 & 0xffffffff) - 0x80000000          # as the game: 32 - 8 x age, never below 0
        k = max(0, min(32, 0x20 - int(v / 1024))) if age else 0x20
        c, tours = heads[num], 0
        while c and tours < 32:
            ch = chaines[8 * c:8 * c + 8]
            n, fin = struct.unpack_from('<2H', ch, 2)
            col = (ECL_TRONC[k] if ch[7] == 0 else ECL_BRANCHE[k]) + 0xF
            avant = None
            for _ in range(64):
                if n >= 520: break
                pt = tuple(q / 65536 for q in struct.unpack_from('<3i', noeuds, 16 * n))
                if avant is not None and all(0 < q < 600 for q in pt[:2] + avant[:2]):
                    out.append(struct.pack('<6fB', *avant, *pt, col))
                avant = pt
                if n == fin: break
                n = struct.unpack_from('<H', noeuds, 16 * n + 0xC)[0]
            c, tours = ch[6], tours + 1
    return out


def armures_piles():
    # the bursts in use: pile entity -> (slot, suit 0-10)
    if not PILES: return {}
    out = {}
    fl = g.read(PILES['FLAGS'], 12)
    for k in range(12):
        if not fl[k]: continue
        r = PILES['BURST'] + k * 0x3A9
        suit, ent = struct.unpack('<I', g.read(r, 4))[0], struct.unpack('<H', g.read(r + 0x3A7, 2))[0]
        if suit <= 10: out[ent] = (k, suit)
    return out


def armure_pile(i, nf, piles):
    # a pile's suit: its burst's, when its effect record points at that slot and the slot names it (a slot taken again
    # after 12 bursts drops its old pile a little later); -1: not known (the viewer guesses)
    p = piles.get(i)
    if p is None: return -1
    return p[1] if struct.unpack('<i', g.read(FUM['REC'] + nf * 0x2C + 0xA, 4))[0] == p[0] else -1
d32 = lambda a: struct.unpack('<i', g.read(a, 4))[0]
hud_t = 0.0

# Zoom du jeu (touches HUD zoom + / -) : la camera principale (0x38FB24 dans l'exe anglais, 0x38FBD4 en francais)
# tient un zoom effectif (TN+ y met deja son champ et la largeur de la vue), et chaque projection du jeu le multiplie
# par 1,1 (0x11999 : 0x29eb6f, 0x29e7b3) : tan(champ / 2) = 1 / (1,1 zoom) sur toute la largeur de l'image (vrai 16:9
# de TN+). L'angle a +0x18 (atan(1 / zoom)) n'est que celui du tri des objets.
A_ZOOM = 0x38FBD4 if FR else 0x38FB24     # (lance depuis les menus : pas encore de camera a reconnaitre)
FOV_SANS_ZOOM = 104.58                     # avant la camera (menus) : la vue du cockpit d'Uplink, 2 atan(1 / (1,1 * 596 / 848))
ZOOM_NORMAL = 0.88916                      # --fov N, comme avant : le champ a ce zoom (0xE3A0), suivant 1 / zoom


def fov_rest():
    # the field at the game's own zoom, the host's helmet zoom (+ / -) left out: a co-op guest's view (his own suit's)
    return FOV_SANS_ZOOM if FOV is None else FOV


def fov_now():
    # le champ du jeu au zoom lu ; --fov N : ce champ au zoom normal, suivant 1 / zoom (91.5 = auto, voir FOV)
    z = d32(A_ZOOM) / 65536 if A_ZOOM else 0
    if not 0.05 < z < 50: return FOV_SANS_ZOOM if FOV is None else FOV
    if FOV is not None: return math.degrees(2 * math.atan(math.tan(math.radians(FOV / 2)) * ZOOM_NORMAL / z))
    return math.degrees(2 * math.atan(1 / (1.1 * z)))
hud_n = 0
hud_copies = -1
COPIES = 0x46613C                          # compteur d'images affichees du code HD
DESSIN = 0x466104                          # non nul pendant que le jeu dessine son image 3D (81 % du temps)
joints_net = None                         # (table, {entite: articulations brutes}, instant, image) : la derniere lecture nette
# Each state with the game's own time ('GTIM', sent before it): the game's picture counter, when the bridge first saw
# that picture (its own clock, s) and the game's clock (ms: it advances once per mission frame, and the game moves
# everything by its step, a whole number of its timer's ticks of about 4.3 ms). The bridge reads the game 120 times a
# second, the game draws 25 to 60 pictures at uneven intervals: a viewer that eases its camera from one state to the
# next (TN_SMOOTH=2) times each state by the game's clock, not by the read that happened to catch it (up to 8 ms
# later, never the same) nor by the picture's real time (a tick more or less than the step the game moved by): timed
# by its arrival, the eased view sped up and slowed down by a third from one frame to the next.
A_CLOCK = 0x446B98 if FR else 0x446AE8    # (the GOG / Steam executables: Terra Nova Plus's aClock)
pic = [-1, 0.0]
# A posed suit was put where the last clean read of its joints found it (tab_j), with the state's clock of now (clk_tab):
# that read is up to REPRISE old when the bridge's waits are coarse (15.6 ms steps: 0.3 clean reads a tick), so the
# suit stood still in the state for up to 150 ms and then leapt, the co-op guest's own camera with it (coop_guest.py
# picture_eye), and its speed in the guest's window flickered (13/12/2026, hidden rig: the guest's suit not moving on
# 57 % of the game's steps it walked, posed enemies at 25-50 units placed 20-30 times a second, backward steps). Now
# put there only when the read is the table's own picture; otherwise on the table, with its clock (a stale pose slides
# for as long, its place no longer does). TN_COOP_POSE_PLACE=0: as before.
POSE_PLACE = os.environ.get('TN_COOP_POSE_PLACE') != '0'


def pic_watch(c):
    if c != pic[0]:
        pic[0], pic[1] = c, time.perf_counter()


# TEST ONLY (13/12/2026): TN_JITTER_BRIDGE=<file>: one line a tick (time, game clock, picture counter, age of the last
# clean read of the joints, guetter's calls and clean reads since the last tick, the suits whose pose was sent)
JIT_F = open(os.environ['TN_JITTER_BRIDGE'], 'w', buffering=1 << 16) if os.environ.get('TN_JITTER_BRIDGE') else None
jit_n = [0, 0]
REPRISE = 0.15                            # s : une lecture nette resservie au plus tant


DESSINEES = (4, 5, 10, 11, 12, 13, 14, 15)    # the joints the game writes only when it draws the suit
perimees = set()                           # suits moved since the game last drew them (their pose is not sent)


def dessinees(jr):
    return b''.join(jr[12 * k:12 * k + 12] for k in DESSINEES)


def joints_lus(t):
    lus = {}
    for i in range(NENT):
        o = 0x25 * i
        if not t[o] or t[o + 1] != 1: continue
        nf = struct.unpack_from('<H', t, o + 3)[0]
        if nf <= 200: lus[i] = g.read(SOLDATS + nf * 0x582 + 0x1AF, 192)
    return lus


def guetter():
    """Catch the gap after each of the game's 3D pictures: the suits' joints (192 bytes at +0x1AF of their records)
    and the entity table they go with, read once per picture while the game is not drawing (0x466104) and kept if it
    did not start again meanwhile (same picture counter). It rewrites the knees, shoulders, elbows and hands while it
    draws a suit; a read in the middle of that caught bones up to 3 times their length. Called every tick and while
    the bridge waits for the next one (never waits itself: a wait for the gap held every packet up to 60 ms)."""
    global joints_net
    c = d32(COPIES)
    pic_watch(c)
    jit_n[0] += 1
    if joints_net is not None and c == joints_net[3]:
        return                                # (this picture's already read)
    if d32(DESSIN):
        return
    t = g.read(A_MASTER, 0x25 * NENT)
    lus = joints_lus(t)
    if not d32(DESSIN) and d32(COPIES) == c:
        joints_net = (t, lus, time.time(), c)
        jit_n[1] += 1


def articulations(tab):
    """The joints and the entity table of the last clean read (guetter), kept REPRISE s; none since (a game that never
    leaves its drawing: no HD code): read now, the bone checks then leave out a torn suit."""
    guetter()
    if joints_net is not None and time.time() - joints_net[2] < REPRISE:
        return joints_net[0], joints_net[1]
    return tab, joints_lus(tab)

# Jouer depuis la fenetre du visualiseur (--play) : il renvoie clavier et souris sur le port 47824.
#   'K' + scancode (u16, 0xE0xx = touche etendue) + appui (u8) -> touche postee a la fenetre DOSBox (position physique,
#        donc presets / remappage de TNPlus inchanges ; Alt en WM_SYSKEY comme le ferait Windows)
#   'M' + dx, dy (i16)  -> regard comme le freelook de TNPlus : cap += dx * 12, tangage += dy * 8, borne a +/-0x2000
#        (45 deg : la borne du regard relatif du jeu, 0x2c9254),
#        curseur du jeu tenu au centre de la vue (ou partent les tirs)
#   'B' + bouton (1 gauche, 2 droit) + appui -> evenement dans la file de la lib souris du jeu (tir, verrouillage)
#   'P' + x, y (i16)  -> regard coupe (Y ou Pause dans le visualiseur) : curseur du jeu a cette position de son
#        ecran 320 x 400 (boutons du HUD, carte, visee libre)
#   'C' + bouton + appui + x, y -> clic a cette position
#   'F' + 1 / 0 -> the viewer's mouse is free in the 3D (its cursor mode), said twice a second: see curseur_mission
#   'R' + dx, dy (i16) -> the cursor moved by that much (game pixels) with a button held: see glisser
#   'HOST' -> bouton "Host online" du visualiseur : coop en ligne a partir de maintenant (comme --guest-remote)
#   'O' + number, order, who, kind (bytes), entity (u16), x, y (floats) -> the order wheel: a squad order (orders.py);
#        answered on the viewer's port by 'ORDR' + number, result (0: taken), the game's order code (u16)
#   'X' + 1 / 0 -> the viewer's photo mode: the mission paused / resumed with the game's own Pause (see photo_step)
PLAY = '--play' in sys.argv
SENS_X, SENS_Y, PITCH_MIN, PITCH_MAX = 12, 8, -0x2000, 0x2000
OWN_LOOK = os.environ.get('TN_OWN_LOOK') != '0'
# Demos (demo.py): the game records or plays back a mission by itself (TN.CFG rec / play). TN_DEMO = rec / play: the
# launcher started the game for one. The game's two flags, recording and playing, are found by the code that tests
# them where it takes the clock (EN 0x2DEA16: mov cl, [rec] / mov [..], eax / test cl, cl / je / mov edx, [..]); the
# playing flag is the next byte. Uplink is told ('DEMO' + 0 none / 1 recording / 2 playing + the game's clock).
# The player's turns: his mouse's are written by this bridge into the game ('M'), which the game's recorder never
# sees. While it records they are kept with the game's clock (TN_DEMO_LOOK, a text file: clock heading pitch), and
# while it plays they are written back at the same clock; his mouse is then left out, as the game leaves his keys.
DEMO = os.environ.get('TN_DEMO', '') if PLAY else ''
_d = [struct.unpack('<I', m.group(1))[0] for m in re.finditer(
    re.escape(bytes.fromhex('8a0d')) + b'(....)' + re.escape(bytes.fromhex('a3')) + b'....' + re.escape(bytes.fromhex('84c974')) + b'.' +
    re.escape(bytes.fromhex('8b15')), code, re.S)]
_d = [a for a in _d if 0x300000 <= a < 0x500000]
A_DEMO = _d[0] if len(_d) == 1 else None
demo = {'t': 0.0, 'rows': [], 'at': 0, 'kept': 0, 'flush': 0.0, 'state': 0, 'file': os.environ.get('TN_DEMO_LOOK', '')}
if DEMO:
    print('demo: %s, flags %s, turns %s' % (DEMO, '%#x' % A_DEMO if A_DEMO else 'NOT FOUND', demo['file'] or 'not kept'), flush=True)
    if DEMO == 'play' and demo['file'] and os.path.exists(demo['file']):
        try:
            demo['rows'] = [tuple(int(v) for v in l.split()) for l in open(demo['file']) if len(l.split()) == 3]
            print('demo: %d turns of the player to play back' % len(demo['rows']), flush=True)
        except (OSError, ValueError) as ex:
            print('demo: turns not read: %r' % (ex,), flush=True)


def demo_state():
    """0 no demo, 1 the game is recording, 2 it is playing back"""
    if not DEMO or A_DEMO is None: return 0
    try:
        f = g.read(A_DEMO, 2)
        return 1 if f[0] else 2 if f[1] else 0
    except BaseException:
        return 0


def demo_clock():
    return struct.unpack('<I', g.read(A_CLOCK, 4))[0]


def demo_turn(e):
    """a turn of the player's this bridge has just written, while the game records: kept with the game's clock"""
    if DEMO != 'rec' or demo['state'] != 1 or not demo['file']: return
    try:
        demo['rows'].append((demo_clock(), struct.unpack('<H', g.read(e + 0x1B, 2))[0], struct.unpack('<h', g.read(A_PITCH, 2))[0]))
    except BaseException:
        pass


def demo_tick(e):
    """each turn of the main loop: the state told to Uplink; recording: the kept turns written to their file now
    and then; playing: the turns due at the game's clock written into the game"""
    now = time.time()
    st = demo['state'] = demo_state()
    if now - demo['t'] > 0.1:
        demo['t'] = now
        try: s.sendto(b'DEMO' + bytes([st]) + struct.pack('<I', demo_clock()), ('127.0.0.1', 47821))
        except BaseException: pass
    if DEMO == 'rec' and demo['file'] and len(demo['rows']) > demo['kept'] and now - demo['flush'] > 0.25:   # (STOP ends the bridge
        # without a last write: every 2 s lost up to 2 s of turns at the end of a demo)
        demo['flush'] = now
        try:
            with open(demo['file'], 'a') as f:
                f.write(''.join('%d %d %d\n' % r for r in demo['rows'][demo['kept']:]))
            demo['kept'] = len(demo['rows'])
        except OSError:
            pass
    elif DEMO == 'play' and st == 2 and demo['at'] < len(demo['rows']):
        try:
            clk = demo_clock(); due = None
            while demo['at'] < len(demo['rows']) and demo['rows'][demo['at']][0] <= clk:
                due = demo['rows'][demo['at']]; demo['at'] += 1
            if due is not None and suit_en_jeu(e):
                g.write(e + 0x1B, struct.pack('<H', due[1])); g.write(A_PITCH, struct.pack('<h', due[2]))
        except BaseException:
            pass
HUD_SLIP = os.environ.get('TN_HUD_SLIP') != '0'
LOOK_DOWN = PLAY and os.environ.get('TN_FX_LOOK_DOWN') != '0'   # (an extra of Uplink's: on unless turned off)
if PLAY:
    import ctypes
    rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    rx.bind(('127.0.0.1', 47824))
    rx.setblocking(False)
    u32w = ctypes.windll.user32
    win = tnre.dosbox_window()
    import game_window
    game_window.left_behind(win, log=lambda m: print(m, flush=True))   # (first of all: a game heard and not seen)
    code2 = g.read(0x2f0000, 0x20000)
    m_lect, m_fil = [struct.unpack('<I', v)[0] for v in re.search(rb'\x0f\xbf\x35(....)\xc1\xe6\x04\x8d\xb6(....)', code2, re.S).groups()]
    m_taille = struct.unpack('<I', re.search(rb'\x0f\xbf\x3d(....)\xa1(....)\x47\xc1\xf8\x10', code2, re.S).group(2))[0] + 2
    m_horloge = struct.unpack('<I', re.search(rb'\x8b\x0d(....)\x8b\x09\x89\x8e', g.read(0x300000, 0x40000), re.S).group(1))[0]
    big = g.read(0x200000, 0x140000)
    reloge = lambda ms: [[struct.unpack('<I', v)[0] for v in m.groups()] for m in ms if all(0x300000 <= struct.unpack('<I', v)[0] < 0x500000 for v in m.groups())][0]
    m_warp, m_cur = reloge(re.finditer(rb'\x84\xd2\x0f\x85....\x80\x3d(....)\x00\x74\x23\x8b\x15(....)\xa1', big, re.S))   # souris : warp, curseur
    m_frame = reloge(re.finditer(rb'\x8b\x04\x24\x8b\x15(....)\xa3(....)\xa1', big, re.S))[1]                              # cadre du curseur
    alt = False
    print('jouer : fenetre DOSBox %#x, file souris %#x, curseur %#x, cadre %#x' % (win, m_fil, m_cur, m_frame))


# Where the game's cursor is kept in the look mode: the crosshair, where the shots go. The middle of the game's 3D
# window, 3 rows down: 160, 144 in the cockpit view (window 11, 42, 298 x 199), as always; 160, 210 in the full view
# (G: window 0, 16, 320 x 383), where it stayed at 160, 144, far above the middle of the picture. (The game projects
# about the middle of its window, row height >> 1.) Without TN+'s HD picture (no window to read): 36 % down
# the screen, the cockpit view's.
def centre():
    w, h = struct.unpack('<hh', g.read(m_frame, 4))
    if not (200 <= w <= 640 and 200 <= h <= 480): return (160, 72)
    if (w, h) == (320, 400):
        fx0, fy0, fw, fh = struct.unpack('<4i', g.read(FX, 16))
        if fx0 >= 0 and fy0 >= 0 and fw >= 100 and fh >= 100 and fx0 + fw <= 320 and fy0 + fh <= 400:
            return (fx0 + fw // 2, fy0 + fh // 2 + 3)
    return (w // 2, int(round(h * 0.36)))


def mouse_evt(ev, bt, pos=None):
    x, y = pos or centre()
    g.write(m_cur, struct.pack('<hh', x, y)); g.write(m_warp, b'\x01')
    w = struct.unpack('<H', g.read(m_lect - 4, 2))[0]
    n = struct.unpack('<H', g.read(m_taille, 2))[0]
    if not 0 <= w < n <= 1024: return                  # (not the queue's own numbers: nothing written by them)
    t = g.dword(g.dword(m_horloge))
    g.write(m_fil + 16 * w, struct.pack('<hhBIB', x, y, ev, t & 0xffffffff, bt).ljust(16, bytes(1)))
    g.write(m_lect - 4, struct.pack('<H', (w + 1) % n))


# touches tenues : Windows repete un appui maintenu (WM_KEYDOWN, bit 30 = deja enfoncee) apres ~250 ms, ~30 fois par
# seconde ; joue directement, DOSBox en recoit autant. Depuis Uplink il n'en recevait qu'un : un saut tente pendant
# une glissade en pente etait perdu tant qu'on ne rappuyait pas (le jeu ne voit que les appuis)
tenues = {}                                   # code -> [instant de l'appui, derniere repetition]


# ... but not a key TN+ has moved whose own code is one of the game's turn keys (Q, D on his AZERTY: strafe) when
# it became one of the game's move keys: now and then one of its repeats reached the game as it is, past TN+'s
# translation (seen 11/12/2026: the game's key queue went 2C 2C 1E 2C with TN+'s word for Q still 802C), and the
# suit turned until tour_garde let go. A move key held needs no repeat: the game reads its state. A command that
# acts on presses (the jump jets moved onto Q or the keypad's 4 / 6) keeps its repeats
MOVE_TARGETS = (0x11, 0x2D, 0x2C, 0x2E, 0x1E, 0x20)    # the game's forward, back, side steps, turns


def repeat_wanted(sc, tnp):
    if sc not in TURN_KEYS or not tnp: return True
    try:
        w = struct.unpack('<H', g.read(KB_TNP_ACT + 2 * sc, 2))[0]
    except BaseException:
        return True
    return not (w & 0x8000 and not w & 0x4000 and (w & 0x7F) in MOVE_TARGETS)


def repeter_touches():
    if ordres is not None and ordres.typing: return      # (an order's keys are going: nothing else is typed into the COMM menu)
    if skip_tient(): return                              # (a co-op video's skip vote: a key he held as it began skips nothing)
    now = time.time()
    tnp = None
    for sc, t in list(tenues.items()):
        if now - t[0] > 0.25 and now - t[1] > 0.033:
            t[1] = now
            if sc in TURN_KEYS and tnp is None:
                try: tnp = bool(tnp_touches()) and struct.unpack('<I', g.read(KB_TNP_ON, 4))[0] == 1
                except BaseException: tnp = False
            if repeat_wanted(sc, bool(tnp)): post_key(sc, True, True)


# The view that turned by itself as he walked (02/12/2026, once in co-op; the same on 18/11, then with Alt or Ctrl +
# Shift down as Q or D went down, fixed in TN+ since). TN+ translates the keys it moves only while its translation is
# on (KB_TNP_ON: TN+ itself turns it on, polling the mission every 0.25 s): a key pressed while it is off is marked
# raw (bit 14 of its word, KB_TNP_ACT) and goes to the game as it is, its repeats too, until it is let go. The game's
# own meaning of Q and D (scancodes 0x1E, 0x20) is turn left / right: held from a menu or from the mission's first
# quarter of a second, they turned the suit as long as they stayed down. Once the translation is on, a key he holds
# that TN+ moves (its plain entry in KB_TNP_TAB, bit 15) and that went raw is let go and pressed again: translated from
# then on (TN_RAW_KEYS=0: not)
KB_TNP_ON, KB_TNP_TAB = 0x469A10, 0x469B30
crues = {'t': 0.0, 'on': os.environ.get('TN_RAW_KEYS') != '0'}


def touches_crues():
    now = time.time()
    if not crues['on'] or not tenues or now - crues['t'] < 0.1: return
    crues['t'] = now
    try:
        if not tnp_touches() or struct.unpack('<I', g.read(KB_TNP_ON, 4))[0] != 1: return
        for sc in list(tenues):
            if not 0 < sc < 0x80 or sc in (0x1D, 0x2A, 0x36, 0x38): continue     # (not Shift, Ctrl, Alt)
            w = struct.unpack('<H', g.read(KB_TNP_ACT + 2 * sc, 2))[0]
            if w & 0x4000 and struct.unpack('<H', g.read(KB_TNP_TAB + 8 * sc, 2))[0] & 0x8000:
                with touches:
                    post_key(sc, False)
                    post_key(sc, True)
                print('keys: %s key %02X held from before TN+ translated the keys (the game took it as its own): '
                      'pressed again' % (time.strftime('%H:%M:%S'), sc), flush=True)
    except BaseException:
        pass


# ... and the next time it happens, what it was: the player's heading turned by more than 2 degrees within 0.3 s with
# no mouse move from his window ('M') meanwhile, said once in 10 s with TN+'s translation (on or off), its Shift /
# Ctrl / Alt word, the words of the two turn keys (Q, D: bit 14 raw, 15 translated), the game's own state of them and
# the keys he held through Uplink
cap_vu = {'e': None, 'hist': [], 'dit': 0.0, 'ep': None, 'k': 0.0, 'kc': ''}
# (13/12/2026: still there, 2 to 13 deg with no key held; the old line, muted 10 s after each, saw too little) each turn
# with no mouse move logged from its start to its end, with the game's arrow keys, the free cursor and the head and
# camera yaw too. TN_TURN_LOG=0: the old line.
CAP_LOG = os.environ.get('TN_TURN_LOG') != '0'
# A turn key held (the arrows, Q / D, the keypad's 4 / 6, a key TN+ moves onto them) or down in the game is a known
# cause, as the mouse is, up to 0.4 s after it (turn_cause.py; arrow turns were logged as phantom ones, 13/12/2026)
import turn_cause


def cap_cle():
    try:
        tnp = tnp_touches() and struct.unpack('<I', g.read(KB_TNP_ON, 4))[0] == 1
        word = (lambda k: struct.unpack('<H', g.read(KB_TNP_ACT + 2 * k, 2))[0]) if tnp else None
        kb = d32(KB_PTR)
        st = [g.read(kb + 0x410 + sc, 1)[0] & 1 for sc in turn_cause.TURN_KEYS] if 0 < kb < 0x400000 else []
        return turn_cause.turn_key(list(tenues) + list(joueur), word, st)
    except Exception:                         # (not BaseException: a SystemExit / Ctrl+C goes through)
        return ''


def cap_cause(now, turn):
    """a turn key held now or within 0.4 s (read each tick while a key is held, else only while the view turns)"""
    if tenues or joueur or turn > 2.0:
        c = cap_cle()
        if c: cap_vu['k'], cap_vu['kc'] = now, c
    return now - cap_vu['k'] < 0.4


def cap_seul(ent):
    now = time.time()
    if cap_vu['e'] != ent:
        cap_vu['e'], cap_vu['hist'], cap_vu['ep'] = ent, [], None
    h = u16(A_MASTER + 0x25 * ent + 0x1B)
    hist = cap_vu['hist']
    hist.append((now, h))
    while now - hist[0][0] > 0.3: hist.pop(0)
    if CAP_LOG:
        return cap_log(now, h, hist)
    turn = max(abs(((h - h0 + 0x8000) & 0xffff) - 0x8000) for _, h0 in hist) * 360 / 65536
    if cap_cause(now, turn) or now - regard['t'] < 0.4 or now - cap_vu['dit'] < 10.0: return
    if turn <= 2.0: return
    cap_vu['dit'] = now
    try:
        on, pm = struct.unpack('<II', g.read(KB_TNP_ON, 4) + g.read(KB_TNP_PM, 4)) if tnp_touches() else (-1, 0)
        ws = [struct.unpack('<H', g.read(KB_TNP_ACT + 2 * sc, 2))[0] for sc in (0x1E, 0x20)] if on >= 0 else []
        kb = d32(KB_PTR)
        st = [g.read(kb + 0x410 + sc, 1)[0] & 1 for sc in (0x1E, 0x20)] if 0 < kb < 0x400000 else []   # (as maj_tenir: it said [] on 05/12)
    except BaseException as ex:
        on, pm, ws, st = '?', 0, [], [repr(ex)]
    print('keys: %s the view turned %.1f deg in 0.3 s with no mouse move (TN+ translation %s, Shift/Ctrl/Alt %X, '
          'Q D words %s, Q D down in the game %s, held %s)' % (time.strftime('%H:%M:%S'), turn, on, pm,
                                                               ' '.join('%04X' % w for w in ws), st,
                                                               ' '.join('%02X' % k for k in tenues) or 'none'), flush=True)


def cap_extra():
    """what could turn the suit: TN+ words, the game's 4 turn keys, the cursor, head and camera yaw, the keys"""
    try:
        on, pm = struct.unpack('<II', g.read(KB_TNP_ON, 4) + g.read(KB_TNP_PM, 4)) if tnp_touches() else (-1, 0)
        ws = ' '.join('%04X' % struct.unpack('<H', g.read(KB_TNP_ACT + 2 * sc, 2))[0] for sc in (0x1E, 0x20)) if on >= 0 else '-'
        kb = d32(KB_PTR)
        st = [g.read(kb + 0x410 + sc, 1)[0] & 1 for sc in (0x1E, 0x20, 0x4B, 0x4D)] if 0 < kb < 0x400000 else []
        hy, ch = u16(A_HEADYAW), u16(A_CAMHEAD)
    except BaseException as ex:
        on, pm, ws, st, hy, ch = '?', 0, '-', [repr(ex)], -1, -1
    now = time.time()
    return ('TN+ translation %s, Shift/Ctrl/Alt %X, Q D words %s, game keys Q D left right %s, cursor free %s, last mouse '
            '%s, head %04X, camera %04X, own keys %s, held %s' % (on, pm, ws, st,
            ('%.1f s' % (now - curseur['libre'])) if curseur['libre'] else 'no',
            ('%.2f s ago' % (now - regard['t'])) if regard['t'] else 'none', hy & 0xFFFF, ch & 0xFFFF,
            ' '.join('%02X' % k for k in sorted(joueur)) or 'none', ' '.join('%02X' % k for k in tenues) or 'none'))


def cap_log(now, h, hist):
    """one line when a turn with no mouse move starts, one a second while it goes on, one at its end"""
    turn = max(abs(((h - h0 + 0x8000) & 0xffff) - 0x8000) for _, h0 in hist) * 360 / 65536
    mouse = now - regard['t'] < 0.4
    key = cap_cause(now, turn)
    ep = cap_vu['ep']
    if ep is None:
        if turn > 2.0 and not mouse and not key:
            cap_vu['ep'] = {'t': now, 'h0': hist[0][1], 'last': now, 'mid': now}
            print('keys: %s turn START %.1f deg in 0.3 s with no mouse move, heading %04X; %s'
                  % (time.strftime('%H:%M:%S'), turn, h, cap_extra()), flush=True)
        return
    if turn > 2.0 and not mouse and not key:
        ep['last'] = now
        if now - ep['mid'] >= 1.0:
            ep['mid'] = now
            print('keys: %s turn ON %.1f deg in 0.3 s; %s' % (time.strftime('%H:%M:%S'), turn, cap_extra()), flush=True)
    elif mouse or key or now - ep['last'] > 0.3:
        tot = (((h - ep['h0'] + 0x8000) & 0xffff) - 0x8000) * 360 / 65536
        print('keys: %s turn END after %.2f s, %+.1f deg in all%s; %s'
              % (time.strftime('%H:%M:%S'), now - ep['t'], tot, ' (the mouse moved)' if mouse else
                 ' (%s)' % cap_vu['kc'] if key else '', cap_extra()),
              flush=True)
        cap_vu['ep'] = None


# ... and on 05/12/2026 it turned again (three times in a minute, 6 to 18 degrees in 0.3 s, no mouse move, W alone or
# no key held through Uplink, TN+'s words of Q and D clear): whatever leaves one of the game's own turn keys down
# (Q, D, the left and right arrows: its own key bytes, KB_PTR) when no key held through Uplink is that key, or is
# translated to it by TN+, it is let go: in DOSBox (a key up) and in the game's byte, after 0.12 s of it, said in the
# log (TN_TURN_GUARD=0: not). The player turns with the mouse ('M': the heading itself), never with those keys
# unless he holds them.
TURN_KEYS = (0x1E, 0x20, 0x4B, 0x4D)
tour = {'t': 0.0, 'vu': {}, 'on': os.environ.get('TN_TURN_GUARD') != '0'}


def tour_garde():
    now = time.time()
    if not tour['on'] or now - tour['t'] < 0.05: return
    tour['t'] = now
    try:
        if ordres is not None and ordres.typing: return
        kb = struct.unpack('<I', g.read(KB_PTR, 4))[0]
        if not 0 < kb < 0x400000: return
        down = [sc for sc in TURN_KEYS if g.read(kb + 0x410 + sc, 1)[0] & 1]
        if not down:
            tour['vu'].clear(); return
        tnp = tnp_touches() and struct.unpack('<I', g.read(KB_TNP_ON, 4))[0] == 1
        mine, moved = set(), set()
        for h in list(tenues) + list(joueur):
            k = h & 0x7F
            w = struct.unpack('<H', g.read(KB_TNP_ACT + 2 * k, 2))[0] if tnp and not h & 0xE000 else 0
            mine.add(w & 0x7F if w & 0x8000 and not w & 0x4000 else k)
            if w & 0x8000 and not w & 0x4000: moved.add(k)
        for sc in list(tour['vu']):
            if sc not in down or sc in mine: tour['vu'].pop(sc)
        for sc in down:
            if sc in mine: continue
            if sc in moved:
                # the game's own key of a key he holds that TN+ moved (Q held for strafe, the game turning left): only
                # the game's byte is let go, at once; his key stays down, translated (posting its release stopped
                # the strafe he still held)
                v = g.read(kb + 0x410 + sc, 1)[0]
                g.write(kb + 0x410 + sc, bytes([v & 0xFE]))
                tour['vu'].pop(sc, None)
                print('keys: %s the game had its turn key %02X down from a key TN+ moves (held %s): the game\'s key let go, '
                      'the held key kept' % (time.strftime('%H:%M:%S'), sc, ' '.join('%02X' % k for k in tenues) or 'none'), flush=True)
                continue
            t0 = tour['vu'].setdefault(sc, now)
            if now - t0 < 0.12: continue
            tour['vu'].pop(sc)
            with touches:
                post_key(sc, False)
                if sc in (0x4B, 0x4D): post_key(0xE000 | sc, False)
            v = g.read(kb + 0x410 + sc, 1)[0]
            g.write(kb + 0x410 + sc, bytes([v & 0xFE]))
            print('keys: %s the game had its turn key %02X down with no key held for it (held %s): let go'
                  % (time.strftime('%H:%M:%S'), sc, ' '.join('%02X' % k for k in tenues) or 'none'), flush=True)
    except BaseException:
        pass


# Shift held (ticket #10). A Shift posted to DOSBox does not stay down: its SDL lets go of a Shift it does not find
# down on the real keyboard (a check it makes for a Windows oddity with the two Shift keys), and with the repeats
# above the game saw Shift pressed and released 30 times a second. Shift with a move key is the game's Bound (its key
# card: "SHIFT + any motion key"): a leap that way once four footsteps have gone by since the last one, 2.3 units a
# second against 1.6 walking. With Shift flickering the leaps came late, at odd moments. The game reads its own
# state of the key for it (KB_PTR): the bridge holds that byte itself while Uplink's Shift is down (written again
# four times a second: the game empties its keys now and then), and tells TN+'s key translation, so that the
# player's own chords with Shift still work. DOSBox gets no Shift any more.
maj = {}                                      # Uplink's Shift keys that are down: scancode -> when last written


def maj_tenir(sc, down, octet=True):
    try:
        kb = struct.unpack('<I', g.read(KB_PTR, 4))[0]
        if not 0 < kb < 0x400000: return
        if octet:
            v = g.read(kb + 0x410 + sc, 1)[0]
            if bool(v & 1) != down: g.write(kb + 0x410 + sc, bytes([v | 1 if down else v & 0xFE]))
        if tnp_touches():
            bit = 1 if sc == 0x2A else 2
            pm = g.read(KB_TNP_PM, 1)[0]
            if bool(pm & bit) != down: g.write(KB_TNP_PM, bytes([pm | bit if down else pm & ~bit & 0xFF]))
    except BaseException:
        pass


def maj_cache():
    """TN+'s key translation is hiding Shift from the game for a key that is down: a command the player put on a Shift
    chord, translated to its own plain key (Shift + S for Forward gives the game W alone). The game's Shift byte is
    then left as the translation put it (TN+ presses Shift again itself when that key is let go)."""
    try:
        if not tnp_touches(): return False
        act = g.read(KB_TNP_ACT, 256)
        return any(act[i] & 0x88 == 0x88 for i in range(1, 256, 2))
    except BaseException:
        return False


def maj_garder(now):
    for sc, t in maj.items():
        if now - t > 0.25:
            maj[sc] = now
            maj_tenir(sc, True, octet=not maj_cache())


def maj_lacher():
    for sc in list(maj):
        maj.pop(sc)
        maj_tenir(sc, False)


# DOSBox's own shortcuts never go to the hidden game: Alt + F4 closes its window (SDL: the game gone in the middle of a
# mission, measured 06/12/2026 with an Alt pressed 20 ms after an order of the wheel, whose keys are F1 - F7), Ctrl +
# F9 shuts it down, Ctrl + F1 opens its key mapper (the game frozen under Uplink), Alt + Enter puts it full screen
# over Uplink, Ctrl + F5 - F8 start its captures, Ctrl + F11 / F12 and Alt + F12 change its speed, Ctrl + Alt + Home
# restarts it. Nothing is taken from the game: with the editions' key map DOSBox keeps these for itself.
HOT_CTRL = {0x3B, 0x3C, 0x3E, 0x3F, 0x40, 0x41, 0x42, 0x43, 0x44, 0x57, 0x58}     # F1 F2 F4 - F12
HOT_ALT = {0x3E, 0x3F, 0x58, 0x1C, 0xE01C}                                       # F4 F5 F12 Enter
mods_jeu = set()                              # the Ctrl and Alt keys down in the game
hot_dit = [0.0]


def entree_retenue(sc, down=True):
    """Enter (or a key Terra Nova Plus gives the game as Enter) while one of the game's boxes waits in a mission: not
    sent (the box's Yes: quit to DOS, abort the mission; fail_box.py), its repeats and its release with it
    (fail_box.EnterGuard). N, Esc and the clicks still answer it. The box looked at only for an Enter key"""
    if not (PLAY and globals().get('fail_box') and fail_box.NO_ENTER and globals().get('BOX_DIALOG')): return False

    def mapped():
        try:
            if tnp_touches() and struct.unpack('<I', g.read(0x469A10, 4))[0]:
                md = 3 if mods_jeu & {0x38, 0xE038} else 2 if mods_jeu & {0x1D, 0xE01D} else 1 if maj else 0
                return struct.unpack('<H', g.read(0x469B30 + 2 * (sc * 4 + md), 2))[0]
        except Exception:
            pass
        return None
    if not entree_garde.key(sc, down, boite_attend, mapped): return False
    if down and time.time() - entree_dit[0] > 2.0:
        entree_dit[0] = time.time()
        print('game box: Enter not sent while the game\'s box waits (Esc or N answers No)', flush=True)
    return True


entree_dit = [0.0]
entree_garde = None                       # (fail_box.EnterGuard, made once fail_box is imported below)


def post_key(sc, down, rep=False):
    global alt
    if sc in (0x2A, 0x36):                    # Shift: held in the game itself, not through DOSBox
        if down: maj[sc] = time.time()
        else: maj.pop(sc, None)
        maj_tenir(sc, bool(down))
        return
    if down and sc not in (0x1D, 0xE01D, 0x38, 0xE038):
        ctrl_, alt_ = bool(mods_jeu & {0x1D, 0xE01D}), bool(mods_jeu & {0x38, 0xE038})
        if (alt_ and sc in HOT_ALT) or (ctrl_ and sc in HOT_CTRL) or (ctrl_ and alt_ and sc == 0xE047):
            if time.time() - hot_dit[0] > 5.0:
                hot_dit[0] = time.time()
                print('keys: %s + key %#x is a shortcut of DOSBox itself: not sent to the game'
                      % ('Ctrl + Alt' if ctrl_ and alt_ and sc == 0xE047 else 'Alt' if alt_ and sc in HOT_ALT else 'Ctrl', sc), flush=True)
            return
    if sc not in (0x1D, 0xE01D, 0x38, 0xE038) and entree_retenue(sc, down):
        return                                # (Enter held back to its release: fail_box.EnterGuard)
    if not rep:
        if down: tenues.setdefault(sc, [time.time(), 0.0])
        else: tenues.pop(sc, None)
    if sc in (0x1D, 0xE01D, 0x38, 0xE038):
        (mods_jeu.add if down else mods_jeu.discard)(sc)
        alt = bool(mods_jeu & {0x38, 0xE038})
    vk = u32w.MapVirtualKeyW(sc & 0xFF, 1) or 0
    if sc & 0xE000:
        vk = {0x48: 0x26, 0x50: 0x28, 0x4B: 0x25, 0x4D: 0x27, 0x49: 0x21, 0x51: 0x22, 0x47: 0x24, 0x4F: 0x23,
              0x52: 0x2D, 0x53: 0x2E, 0x1D: 0xA3, 0x38: 0xA5, 0x1C: 0x0D, 0x35: 0x6F}.get(sc & 0xFF, vk)
    lp = 1 | ((sc & 0xFF) << 16) | ((1 << 24) if sc & 0xE000 else 0) | ((1 << 29) if alt or sc in (0x38, 0xE038) else 0)
    if not down: lp |= 0xC0000000
    elif rep: lp |= 0x40000000
    sys_ = alt or sc in (0x38, 0xE038)
    msg = (0x104 if down else 0x105) if sys_ else (0x100 if down else 0x101)
    u32w.PostMessageW(ctypes.c_void_p(win), msg, vk, ctypes.c_ssize_t(lp - (1 << 32) if lp >= 1 << 31 else lp).value)


# The order wheel's orders (orders.py): given to the game with its own keys, on a thread of their own. The keys the
# player holds are known apart (joueur: the viewer's 'K' packets): his Shift, Ctrl and Alt are let go in the game for
# the time of an order's keys, and pressed again after only if he still holds them (touches: his own key and that
# second press never cross, a modifier let go meanwhile is not left down)
# A Ctrl or an Alt he presses WHILE the keys go is not sent on either (it made them Alt + F4: the game closed; or the
# order was not taken): it waits for their end (mods_pris, between the two calls of ordre_mods)
joueur = set()
touches = threading.Lock()
MODS = (0x1D, 0xE01D, 0x38, 0xE038)
mods_pris = [False]


def ordre_mods(rendre=None):
    with touches:
        if rendre is None:
            pris = [k for k in joueur if k in MODS + (0x2A, 0x36)]
            for k in pris: post_key(k, False)
            mods_pris[0] = True
            return pris
        mods_pris[0] = False
        for k in set(rendre) | {k for k in joueur if k in MODS}:
            if k in joueur and not (k in MODS and k in mods_jeu): post_key(k, True)


# The game's squad orders read and typed (orders.Orders): for the order wheel (the launcher's "Order wheel",
# TN_ORDER_WHEEL=1: its packets 'O', its status and the map's orders, nothing of them otherwise) and for strict
# orders (TN_STRICT_ORDERS=1, the launcher's switch, off without it; with or without the wheel: they read the
# player's own orders in the game's order block, its COMM panel and its Alt keys, see strict.py). One object for
# both: the keys of either are told from the player's by it (sent_n). Neither: `ordres` is None, and a reader of its own
# (`escouade`, no key ever typed with it) tells the plants patch who the squadmates are (unit_fix.squad).
import strict as strict_orders
ROUE, STRICT_ON = strict_orders.wanted(os.environ) if PLAY else (False, False)
ordres = None
if ROUE or STRICT_ON:
    import orders
    try:
        ordres = orders.Orders(g, code, A_MASTER, A_PID, post_key, tnp_touches, mods=ordre_mods, log=lambda *a: print(*a, flush=True))
    except Exception as ex:
        print('orders: %r' % (ex,), flush=True)
escouade = ordres
if PLAY and escouade is None:
    try:
        import orders
        escouade = orders.Orders(g, code, A_MASTER, A_PID, post_key, tnp_touches, mods=ordre_mods)
    except Exception as ex:
        print('squad: %r' % (ex,), flush=True)
ordres_t = unites_t = 0.0


def derniers_mots():
    """what the bridge was doing when the game closed by itself (tnre.py says it after its own line): the log has no
    other word of a game that ends with no shutdown"""
    mots = ['an order\'s keys were going' if ordres is not None and ordres.typing else 'no order\'s keys going']
    if mods_jeu: mots.append('Ctrl / Alt down in the game: %s' % ' '.join('%#x' % k for k in sorted(mods_jeu)))
    if vol is not None and getattr(vol, 'on', False): mots.append('noclip on')
    return ', '.join(mots)


tnre.last_words[0] = derniers_mots
# Strict orders (strict.py): the squad's last order kept in force against the game's own changes of mind, with
# TN_STRICT_ORDERS=1 (strict.wanted): the wheel's orders and the player's own (the game's COMM panel, its Alt keys),
# the co-op host's too; the wheel is not needed
strict = None
if ordres is not None and STRICT_ON:
    try:
        pace_on = os.environ.get('TN_ROUTES', '1') != '0' and os.environ.get('TN_SQUAD_GAIN', '1') != '0'
        if pace_on: import squad_pace          # (tests: TN_SQUAD_GAIN, TN_STRICT_LEAD, _SOON = 0)
        strict = strict_orders.Strict(ordres, log=lambda *a: print(*a, flush=True),
                                      human=lambda: guest.gid if guest and guest.state == 0 else 0,   # (co-op's guest)
                                      straight=os.environ.get('TN_ROUTES', '1') != '0',   # (far points: strict.py's top)
                                      lead=os.environ.get('TN_ROUTES', '1') != '0' and os.environ.get('TN_STRICT_LEAD', '1') != '0',
                                      soon=os.environ.get('TN_STRICT_SOON', '1') != '0',
                                      pace=squad_pace.Pace(g, A_MASTER) if pace_on else None,
                                      me=lambda: guest.host_id() if guest else u16(A_PID + 2))
    except Exception as ex:
        print('strict orders: %r' % (ex,), flush=True)
allure = None                             # none of it on: a squadmate an earlier bridge or a save left fast is put back
if PLAY and (strict is None or strict.pace is None):
    try:
        import squad_pace
        allure = squad_pace.Pace(g, A_MASTER)
    except Exception as ex:
        print('squad pace: %r' % (ex,), flush=True)
strict_t = [0.0, -1, False]               # its last look, the game's clock then, an error already told
# Noclip (noclip.py): the launcher's Cheats (TN_CHEATS=1), nothing of it otherwise. Its key is TN+'s noclip key
# (TN_KEY_NOCLIP: U unless the player changed it; TN+ itself only sees it with the game's own window in front), the
# keys that fly are the player's own for Forward, Back and the two Sidesteps (TN_NOCLIP_KEYS). A solo mission only.
# Its news for Uplink's window: 'NCLP' + a code (noclip.NEWS)
vol = None
VOL_KEY = 0
vol_presse = [False, False]               # its key was pressed; an error already told
if PLAY and os.environ.get('TN_CHEATS') == '1':
    try:
        import noclip
        try: VOL_KEY = int(os.environ.get('TN_KEY_NOCLIP') or '16', 16)
        except ValueError: VOL_KEY = 0x16
        vol = noclip.Noclip(g, noclip.keys_from(os.environ.get('TN_NOCLIP_KEYS')),
                            tell=lambda c: s.sendto(b'NCLP' + bytes([c]), ('127.0.0.1', 47821)), log=lambda *a: print(*a, flush=True))
        print('cheats: on (noclip on key %02X)' % VOL_KEY, flush=True)
    except Exception as ex:
        print('noclip: %r' % (ex,), flush=True)

# The order wheel on the game's map shown in the HUD (carte_hud: the full screen map): where the map is on the game's
# screen and what it shows, for the viewer to turn a click on it into a place of the world or a unit.
# The game's own click on that map (the HUD's handler, EN 0x26B064): on its box of switches (a word pair: its x, y
# in the HUD's window; 84 wide, 84 rows high in the 400-row mode, 44 otherwise) the click is the box's; anywhere
# else it puts the nav marker there, or answers an order of the COMM menu that waits for a place or a target (the
# low 6 bits of the order block's flags). The place: the map's view (a pointer, 0 while the map is not in the HUD):
# +0 / +4 the world x, y (16.16) of its top left corner, +0xA the world length of a pixel (16.16), +0x12 the canvas
# it is drawn on (a region's, at +0x22 of it: the region's x0, y0, x1, y1 at +8); a screen row counts for half a pixel
# in the 400-row mode (the shift's byte). What it shows of the units: the contacts' list (6 bytes each, the entity at
# +1, ended by 0; the game's own pick on the map, 0x2D35A0, reads the same).
#   'MAPV' + flags (u8: bit 0 the map is in the HUD, bit 1 the game itself waits for a click on it), x0, y0, x1, y1
#   (i16: the map on the game's screen), the world x, y of its corner and the world length of a column and of a row
#   (4 floats), the box of switches (x0, y0, x1, y1, i16), the contacts' count (u16) and entities
def _carte_adr():
    def f(*parts):
        pat = b''.join(b'(....)' if q is None else re.escape(bytes.fromhex(q)) for q in parts)
        for m in re.finditer(pat, code, re.S):
            v = [struct.unpack('<I', b)[0] for b in m.groups()]
            if all(0x300000 <= a < 0x500000 for a in v): return v
        return [None] * sum(1 for q in parts if q is None)
    # mov eax, [box] / mov [esp + 8], eax / xor eax, eax / mov al, [400 rows] / mov ebx, [esp + 8] / sar eax, 1 / add ebx, 0x54
    boite, mode = f('a1', None, '8944240831c0a0', None, '8b5c2408d1f883c354')
    # test byte [order flags], 0x3f / je / mov edx, [esp + 4] / mov eax, [the HUD's map] / call
    _, vue = f('f605', None, '3f74178b542404a1', None, 'e8')
    # mov cl, [shift] / movsx edx, di / sar edx, cl / imul edx, [eax + 0xa]   (the click's place, 0x27B240)
    dec, = f('8a0d', None, '0fbfd7d3fa0faf500a')
    # imul eax, eax, 6 / mov dx, [eax + contacts + 1] / inc bh / test dx, dx
    ct, = f('88f86bc006668b90', None, 'fec76685d2')
    return boite, mode, vue, dec, ct - 1 if ct else None


CARTE_BOITE, CARTE_400, CARTE_VUE, CARTE_DEC, CONTACTS = _carte_adr()
carte_dit = False
carte_t = 0.0


def carte_ordres():
    global carte_dit
    pk = None
    v = d32(CARTE_VUE) if carte_hud and None not in (CARTE_BOITE, CARTE_400, CARTE_VUE, CARTE_DEC, CONTACTS) else 0
    if 0x300000 <= v < 0x500000:
        vx, vy, _, pas, _, toile = struct.unpack('<iiHiiI', g.read(v, 0x16))
        if 0x300000 <= toile < 0x500000 and pas > 0:
            x0, y0, x1, y1 = struct.unpack('<4h', g.read(toile - 0x22 + 8, 8))
            dec = g.read(CARTE_DEC, 1)[0] & 3
            if 0 <= x0 < x1 <= 320 and 0 <= y0 < y1 <= 400:
                bx, by = struct.unpack('<2h', g.read(CARTE_BOITE, 4))
                bh = 84 if g.read(CARTE_400, 1)[0] >> 1 else 44
                ct = g.read(CONTACTS, 6 * 0xC0)
                ents = []
                for i in range(0xC0):
                    e = struct.unpack_from('<H', ct, 6 * i + 1)[0]
                    if not e: break
                    ents.append(e)
                attend = 2 if g.read(ordres.order + 2, 1)[0] & 0x3F else 0
                pk = b'MAPV' + struct.pack('<B4h4f4hH%dH' % len(ents), 1 | attend, x0, y0, x1, y1, vx / 65536, vy / 65536,
                                           pas / 65536, pas / 65536 / (1 << dec), x0 + bx, y0 + by, x0 + bx + 84, y0 + by + bh,
                                           len(ents), *ents)
    if pk is None and carte_dit:
        pk = b'MAPV' + bytes(35)
    carte_dit = pk is not None and pk[4] & 1 == 1
    if pk: s.sendto(pk, ('127.0.0.1', 47821))


# Squadmates' subtitles (subtitles.py; the launcher's "Subtitles": nothing of it otherwise): who speaks and what the
# clip he plays means, told to the viewer ('SUBT') when it starts and while it plays
sous_titres = None
sous_titres_faits = None                                # (made once: turned off and on again from Uplink's menu)
subs_guest_made = False                                 # (made for a co-op guest's window once)


def subs_switch(on):
    """Uplink's menu (Options: "Squadmates' subtitles", packet 'SUBS' + '1' / '0'): on or off while the game runs"""
    global sous_titres, sous_titres_faits
    if on and sous_titres_faits is None:
        import subtitles
        try:
            sous_titres_faits = subtitles.Subtitles(g, code, FR, os.environ.get('TN_GAME_DIR'), log=lambda *a: print(*a, flush=True))
        except Exception as ex:
            print('subtitles: %r' % (ex,), flush=True)
            return
    sous_titres = sous_titres_faits if on else None


if os.environ.get('TN_SUBTITLES') == '1':
    subs_switch(True)


# The viewer's photo mode ('X' + 1: wanted, + 0: left; said twice a second while it lasts). The mission is paused and
# resumed by the game's own Pause command: its key (P; the player's own key for it when Terra Nova Plus moved it) is
# pressed here, held until the game has taken it, and the game's pause flag tells what came of it. The flag: the byte
# its clock routines set and clear ("push edx / mov ah, 1 / mov dl, [x] / mov [paused], ah / test dl, dl / jne / mov
# eax, [ticks] / mov [since], eax": EN 0x35F3F4, FR 0x35F49C), which its main loop tests before it runs the mission.
# Paused, the game takes no other key (its handler lets only Pause through). A press whose effect is not seen is not
# followed by another for 0.6 s: two presses taken would pause and resume. Only a pause made here is resumed here: a
# mission the player paused himself stays his. The game's screen of a paused mission is not sent meanwhile (menu_step:
# the viewer goes on drawing its own scene).
#   'PHOT' + state (u8) on the viewer's port: 0 the game runs, 1 the key is on its way, 2 paused for the photo mode,
#   3 the game would not pause (no flag in this exe, no key for Pause, three presses not taken)
_ph = _run_adr(re.escape(bytes.fromhex('52b4018a15')) + b'(....)' + re.escape(bytes.fromhex('8825')) + b'(....)' +
               re.escape(bytes.fromhex('84d2750aa1')) + b'(....)' + re.escape(bytes.fromhex('a3')) + b'(....)' +
               re.escape(bytes.fromhex('5ac3')))
A_PAUSE = _ph[1] if _ph else None
PAUSE_KEY = 0x19                          # the game's own key for it: P
photo = {'want': False, 'ours': False, 'key': None, 'n': 0, 'hold': 0.0, 'was': False, 'fail': False, 'end': 0.0,
         'said': None, 'said_t': 0.0}
if PLAY: print('photo mode: pause flag %s' % ('%#x' % A_PAUSE if A_PAUSE else 'not found'), flush=True)
import coop_cursor_clean                  # the host's game cursor out of the guest's cockpit (coop_cursor_clean.py)
import fail_box                           # the game's own "Abort Mission?" box, which TN+'s wide display hides (fail_box.py)
entree_garde = fail_box.EnterGuard()
FAIL_BOX = fail_box.find(code) if fail_box.ON else None
if PLAY: print('fail box: %s' % (('%#x %#x' % FAIL_BOX) if FAIL_BOX else 'off' if not fail_box.ON else 'not found'), flush=True)
BOX_DIALOG = fail_box.find_dialog(code) if fail_box.ON else None      # the game's Yes / No dialog waiting (fail_box.py)
if PLAY: print('game boxes: screen rule %s, Enter held back %s, dialog %s' % ('on' if fail_box.GAME else 'off',
               'on' if fail_box.NO_ENTER else 'off', ('%#x %#x %#x' % BOX_DIALOG) if BOX_DIALOG else 'not found'), flush=True)


def en_mission_jeu():
    """the player's (the host's) entity in use: a mission is being played"""
    try:
        gu = globals().get('guest')
        pid = gu.host_id() if gu else struct.unpack('<H', g.read(A_PID + 2, 2))[0]
        return g.read(A_MASTER + pid * 0x25, 2) == b'\x01\x01'
    except Exception:                         # (not BaseException: a SystemExit / Ctrl+C goes through)
        return False


def boite_attend():
    """one of the game's Yes / No boxes waits for its answer over a mission (its 320 x 400 screen; the menus' and the
    options page's are on their 640 x 480 screens, seen whole). Its list not read to its end (dialog_waiting None): a
    box taken as waiting while the game is paused in the mission's video mode (the boxes pause it; Enter is their
    Yes), not while the mission runs (Enter is the dropship's key)"""
    try:
        mf = globals().get('m_frame')
        if not (bool(PLAY and BOX_DIALOG and mf) and struct.unpack('<hh', g.read(mf, 4)) == (320, 400)): return False
        w = fail_box.dialog_waiting(g.read, BOX_DIALOG)
        if w is None:
            ap = globals().get('A_PAUSE')
            return bool(ap) and fail_box.held(g.read, ap, (320, 400))
        return bool(w)
    except Exception:                         # (not BaseException: a SystemExit / Ctrl+C goes through)
        return False


def touche_du_jeu(sc):
    """the key (scancode, modifier: 0 none, 1 Shift, 2 Ctrl, 3 Alt) the player's keyboard has for the game's plain key
    sc: his own when Terra Nova Plus moved it (its table, as orders.py reads it); None: it has no place left"""
    try:
        if not tnp_touches() or not struct.unpack('<I', g.read(0x469A10, 4))[0]: return (sc, 0)
        tb = struct.unpack('<512H', g.read(0x469B30, 1024))
    except BaseException:
        return (sc, 0)
    for i, w in enumerate(tb):
        if w == 0x8000 | sc: return (i >> 2, i & 3)
    return (sc, 0) if tb[sc * 4] == 0 else None


# A co-op guest's key of the game pressed here ("Call dropship"): the host's own key for it, his modifiers up meanwhile
# (coop_keys.py); stepped from the loop (cle_invite.step)
cle_invite = None
if PLAY:                                  # (a guest may come later: the host window's "Host online", handle_input)
    import coop_keys
    cle_invite = coop_keys.GameKey(lambda sc, d: post_key(sc, d), touche_du_jeu, joueur, touches, tenues,
                                   busy=lambda: ordres is not None and ordres.typing,
                                   log=lambda *a: print(*a, flush=True))


def photo_tient(now):
    """the mission is (being) paused or resumed for the photo mode: not one of the game's screens"""
    return photo['want'] or photo['ours'] or photo['key'] is not None or now - photo['end'] < 1.0


def photo_presse(paused, now):
    k = touche_du_jeu(PAUSE_KEY)
    if k is None: return False
    mk = {1: 0x2A, 2: 0x1D, 3: 0x38}.get(k[1], 0)
    with touches:
        if mk: post_key(mk, True)
        post_key(k[0], True)
        tenues.pop(k[0], None)                           # (never repeated: a second press would undo the first)
    photo['key'], photo['was'], photo['n'] = (k[0], mk, now), paused, photo['n'] + 1
    return True


def photo_step(now, en_mission):
    ph = photo
    try:
        paused = bool(g.read(A_PAUSE, 1)[0]) if A_PAUSE else None
    except BaseException:
        paused = None
    if ph['key'] is not None:                            # its key is down: up once the game has taken it
        sc, mk, t0 = ph['key']
        if paused != ph['was'] or now - t0 > 0.15:
            with touches:
                post_key(sc, False)
                if mk: post_key(mk, False)
            ph['key'] = None
            ph['hold'] = 0.0 if paused != ph['was'] else now + 0.6
    elif ph['hold'] and (paused != ph['was'] or now >= ph['hold']):
        ph['hold'] = 0.0
    libre = ph['key'] is None and not ph['hold'] and not (ordres is not None and ordres.typing)
    if ph['want']:
        if paused is None:
            ph['fail'] = True
        elif paused:
            if ph['n']: ph['ours'] = True                # (paused by a press of this bridge)
            ph['n'] = 0
        elif libre and not ph['fail'] and en_mission:
            ph['ours'] = False
            if ph['n'] >= 3 or not photo_presse(paused, now): ph['fail'] = True
    else:
        ph['fail'] = False
        if ph['ours'] and paused is False:               # resumed
            ph['ours'], ph['n'], ph['end'] = False, 0, now
        elif ph['ours'] and libre:
            if ph['n'] >= 4 or not photo_presse(paused, now):
                ph['ours'], ph['n'], ph['end'] = False, 0, now    # (given up: the player's own Pause key resumes it)
        elif not ph['ours']:
            ph['n'] = 0
    st = 3 if ph['fail'] else 2 if ph['want'] and paused else 1 if ph['want'] or ph['ours'] or ph['key'] is not None else 0
    if st != ph['said'] or (now - ph['said_t'] > 0.25 and (st or now - ph['end'] < 1.0)):
        ph['said'], ph['said_t'] = st, now
        s.sendto(b'PHOT' + bytes([st]), ('127.0.0.1', 47821))


def photo_fin():
    """the bridge stops: a mission it paused for the photo mode is resumed"""
    try:
        if not (PLAY and photo['ours'] and A_PAUSE and g.read(A_PAUSE, 1)[0]): return
        if photo['key'] is None and not photo_presse(True, time.time()): return
        t0 = time.time()
        while time.time() - t0 < 0.4 and g.read(A_PAUSE, 1)[0]: time.sleep(0.005)
        post_key(photo['key'][0], False)
        if photo['key'][1]: post_key(photo['key'][1], False)
    except BaseException:
        pass


def quitter():
    """Uplink's Quit: the game closed as the launcher's STOP closes it (its windows asked to close, ended after 3 s),
    Uplink given a moment to close itself (then ended), and this bridge stops. The launcher, finding its bridge gone,
    closes what is left of what it started (Terra Nova Plus)."""
    import ctypes, subprocess
    import psutil
    from ctypes import wintypes as wt
    print('Uplink: Quit: closing the game (DOSBox %d), Uplink and the bridge' % g.pid, flush=True)
    try:
        p = psutil.Process(g.pid)
        u = ctypes.windll.user32
        u.PostMessageW.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p, ctypes.c_void_p]
        wins = []

        @ctypes.WINFUNCTYPE(wt.BOOL, ctypes.c_void_p, ctypes.c_void_p)
        def cb(h, _):
            q = wt.DWORD(); u.GetWindowThreadProcessId(h, ctypes.byref(q))
            if q.value == g.pid: wins.append(h)
            return True
        u.EnumWindows(cb, 0)
        for h in wins:
            u.PostMessageW(h, 0x0010, None, None)               # WM_CLOSE
        try:
            p.wait(3)
        except psutil.TimeoutExpired:
            print('the game did not close in 3 s: ended', flush=True)
            p.kill(); p.wait(3)
    except psutil.NoSuchProcess:
        pass
    except Exception as ex:
        print('closing the game:', repr(ex), flush=True)
    for w in (viewer, globals().get('gviewer')):
        if w is None: continue
        try:
            w.wait(4)
        except subprocess.TimeoutExpired:
            w.terminate()
    print('closed', flush=True)
    os._exit(0)                                         # (the atexit handlers write into the game: it is gone)


# The look mode's cursor: when the mouse last turned the head ('M'), the middle last written, when it was last looked at
regard = {'t': 0.0, 'centre': None, 'vu': 0.0, 'tot': None}
# his mouse's turn written into the game, and watched: a write the game took back is logged and written again once
# (heading_guard.py; TN_VIEW_HEADING_RETRY, TN_VIEW_LOST_LOG)
import heading_guard
cap_garde = heading_guard.HeadingGuard('host', lambda a: u16(a), lambda a, v: g.write(a, struct.pack('<H', v)),
                                       clock=lambda: d32(A_CLOCK), log=lambda *a: print(*a, flush=True))
# ... and the view sent after his turn while the game's camera keeps its saved values in its dead band (look_band.py;
# TN_VIEW_DEADBAND_HOLD, TN_VIEW_BAND_LOG)
import look_band
bande_regard = look_band.LookBand(log=lambda *a: print(*a, flush=True))


def suit_en_jeu(e):
    """the entity table entry at e is a suit in use (its first byte: in use; its second: the class, 1 a suit)"""
    r = g.read(e, 2)
    return bool(r) and r[0] != 0 and r[1] == 1


# The host can't start the mission while his co-op guest is not READY (coop_lobby.py start_hold): his left click on the
# game's Outfit Complete button, and Enter, kept from the game while the guard holds (their release with them), the
# refusal said to both windows (the lobby state, at once). Nothing without an online guest joined. True: kept; False:
# it goes; (x, y): a left release on the button whose press went (pressed beside it, dragged onto it), sent there
# instead, off the button
def boite_jeu():
    """one of the game's Yes / No boxes waits for its answer, on any screen (fail_box.dialog_waiting; not known: no):
    over the outfitting screen, Enter and the clicks are its own, never the READY guard's (coop_lobby.py box_up).
    Its read measured on missions' screens only: True on two reads in a row (a list changing between reads is no box),
    and the lobby logs each press it lets go"""
    if not (PLAY and globals().get('fail_box') and globals().get('BOX_DIALOG')): return False
    try:
        return (fail_box.dialog_waiting(g.read, BOX_DIALOG) is True
                and fail_box.dialog_waiting(g.read, BOX_DIALOG) is True)
    except Exception:                         # (not BaseException: a SystemExit / Ctrl+C goes through)
        return False


def depart_refuse(what, down):
    if guest is None or getattr(guest, 'lobby', None) is None:
        return False
    try:
        guest.lobby.box_up = boite_jeu
        kept = guest.lobby.start_input(what, bool(down))
    except Exception as ex:                       # (never a host's click lost to a fault of the guard: it goes)
        print('lobby: Outfit Complete guard: %r' % (ex,), flush=True)
        return False
    if kept is True and down:
        guest.lobby_t = 0.0                      # (both windows told now: the lobby state's 'refused', its chat)
    return kept


# A video of the game skipped by both co-op players (coop_skip.py): while its vote is open with an online guest who
# votes, the host's key presses and mouse buttons are not sent to the game (his own skip alone: any key or button ends
# a video there), SPACE / Enter / his left button is his vote; their releases, Shift, Ctrl and Alt still go. No guest:
# nothing kept, as before
def skip_tient():
    """the skip vote holds the host's presses back: the repeats of a key he still holds go neither (repeter_touches;
    one he pressed in the instant before the vote was seen: the game's video loop would take a repeat as a press)"""
    import coop_skip
    sv = coop_skip.of(guest)
    return sv is not None and sv.holding()


def skip_garde(sc=None, btn=None, down=True):
    import coop_skip
    sv = coop_skip.of(guest)
    if sv is None:
        return False
    return sv.host_key(sc, bool(down)) if btn is None else sv.host_button(btn, bool(down))


def handle_input():
    global guest
    look = False
    if cap_garde.vals:                                  # (his last turn: kept by the game? heading_guard.py)
        cap_garde.step(suit_en_jeu(cap_garde.addr - 0x1B))
    while True:
        try:
            pk, _ = rx.recvfrom(64)
        except (BlockingIOError, OSError):
            break
        if pk == b'QUIT':                               # Uplink's menu: Quit (uplink_menu.gd quit_game)
            clip_stop(pack=False)
            quitter()
        elif pk[:4] == b'GMKV' and len(pk) == 5:          # the viewer draws the game's marks itself (game_marks.gd)
            gm_viewer['t'], gm_viewer['v'] = time.time(), pk[4]
        elif pk[:4] == b'GPUN':                           # the graphics chip the viewer draws with (viewer.gd _chip_say)
            if gw is not None: gw.chip_is(pk[4:].decode('utf-8', 'replace'))
        elif pk == b'KINI':                               # Uplink's menu, Controls, Apply: the game's keys now (tnp_keys.py)
            import tnp_keys
            try:
                ok, why = tnp_keys.apply(g, tnp_keys.run_ini(g))
            except (OSError, ValueError, struct.error) as ex:
                ok, why = False, repr(ex)
            print('keys: %s' % why, flush=True)
            s.sendto(b'KAPL' + bytes([1 if ok else 0]) + why.encode('utf-8', 'replace')[:300], ('127.0.0.1', 47821))
        elif pk[:4] == b'LDWN' and len(pk) == 8:          # the host's look past the game's limit (viewer.gd _look_dn_send)
            if guest is not None:                         # for a guest who watches through his eyes (coop_guest.py)
                guest.host_look_down = (struct.unpack('<f', pk[4:8])[0], time.time())
        elif pk[:4] == b'TREC' and len(pk) == 5:          # Uplink's Record on/off key: a clip (clip_start)
            clip_start() if pk[4] else clip_stop()
        elif pk[:4] == b'SUBS' and len(pk) >= 5:         # Uplink's menu: the subtitles on / off
            if (pk[4:5] == b'1') != (sous_titres is not None):
                subs_switch(pk[4:5] == b'1')
                print('subtitles: %s (Uplink menu)' % ('on' if sous_titres is not None else 'off'), flush=True)
        elif pk[:1] == b'K' and len(pk) >= 4:
            sc, down = struct.unpack('<HB', pk[1:4])
            with touches:
                (joueur.add if down else joueur.discard)(sc)
                # (an order's keys are going: a Ctrl or an Alt waits for their end, see ordre_mods; an F1 - F7 of his
                # own would be a choice in the COMM menu they have open: not sent. A press while a video's
                # skip vote holds: his vote (skip_garde; releases always pass it, so the guard below sees
                # every release). Enter while the co-op guest is not READY on the outfitting screen: kept,
                # see depart_refuse)
                if skip_garde(sc=sc, down=down):
                    pass                                # (a video's skip vote: his vote, see skip_garde)
                elif depart_refuse(('K', sc), down) is True:
                    pass
                elif not (down and mods_pris[0] and (sc in MODS or 0x3B <= sc <= 0x41)):
                    post_key(sc, bool(down))
            if vol is not None and sc == VOL_KEY and down:
                vol_presse[0] = True
        elif pk[:1] == b'M' and len(pk) >= 5:
            dx, dy = struct.unpack('<hh', pk[1:5])
            if len(pk) >= 13:                           # his moves' totals so far (own_look.gd): a move lost on the way
                tot = struct.unpack('<ii', pk[5:13])    # is taken with the next, and each view says which it holds
                if regard['tot'] is not None:
                    d = [((t - t0 + 0x80000000) & 0xffffffff) - 0x80000000 for t, t0 in zip(tot, regard['tot'])]
                    if abs(d[0]) <= 8000 and abs(d[1]) <= 8000: dx, dy = d
                regard['tot'] = tot
            moi = guest.host_id() if guest else u16(A_PID + 2)
            e = A_MASTER + moi * 0x25
            # (only a suit in use: the player's entity word is no suit's while a mission ends or begins, and the
            # heading written "in its entry" then lands in whatever is there, up to 2 MB past the table)
            if DEMO == 'play' and demo['state'] == 2: dx = dy = 0      # (a demo playing: his mouse is left out)
            if dx and 0 < moi < 0x400 and suit_en_jeu(e):
                cap_garde.turn(e + 0x1B, dx * SENS_X)
            if dy:
                g.write(A_PITCH, struct.pack('<h', max(PITCH_MIN, min(PITCH_MAX, s16(A_PITCH) + dy * SENS_Y))))
            if dx or dy: demo_turn(e)
            look = True
            regard['t'] = time.time()
        elif pk[:1] == b'B' and len(pk) >= 3:
            btn, down = pk[1], pk[2]
            # (the cursor captured: the click goes at centre(), as mouse_evt puts it. The READY guard weighs it there
            # too, as a 'C' click: never on Outfit Complete today, but a press it kept has its release seen here)
            if skip_garde(btn=btn, down=down): garde = True     # (a video's skip vote: skip_garde)
            else: garde = depart_refuse(('C', btn, centre()), down) if btn == 1 else False
            if garde is True: pass
            elif btn == 1: mouse_evt(2 if down else 4, 1 if down else 0, garde or None)
            elif btn == 2: mouse_evt(8 if down else 16, 2 if down else 0)
        elif pk[:1] == b'P' and len(pk) >= 5:
            regard['t'] = 0.0                           # (the mouse is free: the cursor is the player's)
            g.write(m_cur, pk[1:5]); g.write(m_warp, b'\x01')
            with trace_lock: trace.append((time.time(), bytes(pk[1:5])))
        elif pk[:1] == b'F' and len(pk) in (2, 3):     # (+ the crosshair the viewer draws instead: 1 dot, 2 none)
            curseur['libre'] = time.time() if pk[1] else 0.0
            curseur['kind'] = pk[2] if len(pk) > 2 and pk[1] else 0
            # (free: his look is over. With a crosshair of the viewer's own (kind) it is said too, twice a second while
            # he looks: his turn goes on, or the view stepped back to the game's last picture each time)
            if pk[1] and not curseur['kind']: regard['t'] = 0.0
        elif pk[:1] == b'X' and len(pk) == 2:
            if bool(pk[1]) != photo['want']:
                photo['want'], photo['end'] = bool(pk[1]), time.time()
                if pk[1]: photo['fail'], photo['n'] = False, 0
                print('photo mode:', 'pause wanted' if pk[1] else 'left', flush=True)
        elif pk[:1] == b'R' and len(pk) >= 5:
            dx, dy = struct.unpack('<hh', pk[1:5])
            glisse['du'][0] += dx; glisse['du'][1] += dy
        elif pk[:1] == b'O' and len(pk) == 15 and ROUE and ordres is not None:
            num, order, who, kind, ent, ox, oy = struct.unpack('<4BH2f', pk[1:])
            # strict orders: "move there" for a squad on the move reaches the game as "hold position", and the
            # point is then written (strict.py, move_keys: the game's own order would end after one stretch)
            typed = order
            if strict is not None and order == strict_orders.MOVE and kind == 2 and 10 <= ox <= 502 and 10 <= oy <= 502:
                typed = strict.move_keys(who)
            def ordre_fini(res, oc, num=num, o=(order, who, ox, oy), typed=typed):
                s.sendto(b'ORDR' + struct.pack('<BBH', num, res, oc), ('127.0.0.1', 47821))
                if strict is not None and res == 0: strict.given(*o, typed=typed)      # (taken by the game: now kept in force)
            if typed == order: ordres.send(order, who, kind, ent, ox, oy, ordre_fini)
            else: ordres.send(typed, who, 0, 0, 0.0, 0.0, ordre_fini)
        elif pk[:4] == b'CHAT' and guest is not None:          # the host window's lobby chat
            guest.lobby.say('host', pk[4:].decode('utf-8', 'ignore'))
            guest.lobby_t = 0.0
        elif pk[:1] == b'C' and len(pk) >= 7:
            btn, down = pk[1], pk[2]
            pos = struct.unpack('<hh', pk[3:7])
            glisse['du'][0] = glisse['du'][1] = 0     # (a hold begins or ends there: nothing left of the last one)
            glisse['ecrit'] = None
            if btn == 2: glisse['ancre'], glisse['tenu'] = (bytes(pk[3:7]) if down else None), None
            # (the skip vote first: it keeps presses only, while a video plays; the READY guard sees every
            # release, so a press it kept has its release kept too)
            if skip_garde(btn=btn, down=down): garde = True     # (a video's skip vote: skip_garde)
            else: garde = depart_refuse(('C', btn, pos), down) if btn == 1 else False   # (Outfit Complete, guest not READY)
            if garde is True: pass
            elif btn == 1: mouse_evt(2 if down else 4, 1 if down else 0, garde or pos)
            elif btn == 2: mouse_evt(8 if down else 16, 2 if down else 0, pos)
        elif pk in (b'HOST', b'HOSTV') and guest is None:   # the viewer's "Host online" button: its coop_net.gd opens the lobby
            import coop_guest
            guest = coop_guest.Guest(g, A_MASTER, A_PID, NENT, EYE, SENS_X, fov_now, s, remote=True, versus=pk == b'HOSTV',
                                     view_hz=arg('--view-hz', COOP_VIEW_HZ),   # (as --guest-remote: 20 a second before)
                                     eye_fixed='--eye' in sys.argv, oeil=OEIL)
            guest.hud_src, guest.post_key, guest.fov_rest = (lambda: hud_last), (post_key if PLAY else None), fov_rest
            guest.game_key = cle_invite
            print('coop: hosting online', flush=True)
            import unit_fix                       # (a guest now: the plants patch off, as when one is there at start)
            unit_fix.coop_started(g)
        elif pk in (b'LOCK1', b'LOCK0') and guest is not None:   # the host window's lock of the guest's column
            guest.lobby.locked = pk == b'LOCK1'
            guest.lobby_t = 0.0
            print('lobby: column', 'locked' if guest.lobby.locked else 'unlocked', flush=True)
    if look:                                  # le curseur du jeu reste au centre : on vise ou on regarde
        x, y = centre()
        g.write(m_cur, struct.pack('<hh', x, y)); g.write(m_warp, b'\x01')
        regard['centre'] = (x, y)
    elif time.time() - regard['t'] < 60.0 and time.time() - regard['vu'] > 0.05:
        # ... and when the 3D window changes with the mouse still (G pressed: the cockpit view to the full view or
        # back): the crosshair stayed at the old window's middle, 3 rows in 10 above the middle of the full view,
        # until the mouse moved again. Looked at 20 times a second for a minute after the mouse last turned the head
        regard['vu'] = time.time()
        c = centre()
        if c != regard['centre']:
            g.write(m_cur, struct.pack('<hh', *c)); g.write(m_warp, b'\x01')
            regard['centre'] = c


# The right button held with the mouse free (the viewer's 'C' down ... 'C' up). On a map the game then keeps its
# cursor where the button went down: at each of its pictures it reads how far the mouse has gone from there, scrolls
# the map by that much and puts the cursor back. The viewer's positions ('P') made it scroll by the whole way from
# that point at each picture: faster and faster, and never back. The viewer now sends how much the mouse moved ('R'):
# it is added up here and written from where the game's cursor is. A write found pulled back to where the button went
# down: the game holds its cursor ('tenu'; the viewer is told, 'PIN', and takes the mouse); the next ones wait until
# the last is taken. A write still there after 0.1 s: the game lets its cursor go (the 3D view), they are written at
# once. What the screen's edge cuts off is kept for the next write (a map near the edge, a fast hand), unless nothing
# at all could be written. Up and down, two rows at a time: the game halves that way (its maps count 200 rows) and
# rounds down, so that one row up scrolled the map by two and one row down by none (measured: ten moves of one row
# down, nothing; ten up, twenty rows).
glisse = {'du': [0, 0], 'ecrit': None, 't': 0.0, 'ancre': None, 'tenu': None, 'dit': 0.0}


def glisser(now):
    gl, du = glisse, glisse['du']
    pair = lambda v: int(v / 2) * 2
    cur = None
    if gl['ecrit'] is not None and gl['ancre'] is not None:
        cur = g.read(m_cur, 4)
        if cur != gl['ecrit']:
            if cur == gl['ancre'] and not gl['tenu']:
                gl['tenu'], gl['dit'] = True, 0.0
                if os.environ.get('TN_DEBUG'): print('right button held: the game holds its cursor (a drag)', flush=True)
            gl['ecrit'] = None
        elif gl['tenu'] is None and now - gl['t'] >= 0.1:
            gl['tenu'] = False
            if os.environ.get('TN_DEBUG'): print('right button held: the cursor is free', flush=True)
    if gl['tenu'] and now - gl['dit'] > 0.1:          # (said again while it lasts)
        gl['dit'] = now
        s.sendto(b'PIN' + struct.pack('<IH', 1, 0), ('127.0.0.1', 47823))
    if not (du[0] or pair(du[1])): return
    if gl['ecrit'] is not None and gl['ancre'] is not None and gl['tenu'] is not False and now - gl['t'] < 0.1: return
    if cur is None: cur = g.read(m_cur, 4)
    cx, cy = struct.unpack('<hh', cur)
    w, h = struct.unpack('<hh', g.read(m_frame, 4))
    if not (200 <= w <= 640 and 200 <= h <= 480): w, h = 320, 400
    nx, ny = max(0, min(w - 1, cx + du[0])), cy + pair(max(0, min(h - 1, cy + du[1])) - cy)
    if (nx, ny) == (cx, cy):
        du[0], du[1] = 0, du[1] - pair(du[1])
        return
    new = struct.pack('<hh', nx, ny)
    g.write(m_cur, new); g.write(m_warp, b'\x01')
    glisse['ecrit'], glisse['t'] = new, now
    du[0] = max(-64, min(64, du[0] - (nx - cx))); du[1] = max(-64, min(64, du[1] - (ny - cy)))


hud_rate, hud_rect, hud_fixe = None, None, {}
hud_mobile = None                         # the HUD's pixels of the last picture that are not the frame's
hud_slip = {}                             # (send_hud: what of the 3D window is the cockpit's, not a mark)
# the colours of the game's brackets on the units it drew (0x26A188, colour from 0x27D458: coop_guest.py SQUAD_COL): the
# squadmates' (the table's entries 1-3; 0, the player's own, is the white of the HUD's dots), the hostiles', the
# vehicles', the buildings', the mission's special one, all-units mode and the target's green
SQUAD_COL = game_addr.ga(0x35B3ED)       # (French: +0x20, not the entity table's +0xB0)
hud_cadres = None
hud_last = None


# Uplink's own HUD colours (the viewer's, TN_HUD_COLOURS): where the energy bar and the armour indicator are on the
# game's screen. The game keeps its screen's regions in one array (English exe: 69 records of 0x62 bytes from
# 0x389F38, French + 0xB0: rectangle x0, y0, x1, y1 at +8, drawing routine at +0x1C), each view's regions after the
# record of its 3D window (routine 0x269028): the cockpit's, the full view's (G), the bare full screen's. In the list
# of the view shown (the record whose rectangle is the 3D window): the energy bar (0x26541C) and the armour indicator
# (0x2637DC), none in a view that has none. Read twice a second.
HUD_REGIONS, HUD_REGION_N, HUD_REGION_COUNT = 0x389F38, 0x62, 69
R_VIEW, R_ENERGY, R_ARMOUR = (0x269038, 0x26542C, 0x2637F4) if FR else (0x269028, 0x26541C, 0x2637DC)   # (the French exe's: its code is a few bytes further)
hud_places_last = (0.0, None, (0,) * 8)
hud_gauges = []                               # the shown view's gauges: their rectangles on the game's screen


def hud_places(win):
    """(energy bar x0, y0, x1, y1, armour indicator x0, y0, x1, y1) on the game's 320 x 400 screen, zeros: not shown"""
    global hud_places_last
    t, w, out = hud_places_last
    if w == win and time.time() - t < 0.5:
        return out
    raw = g.read(HUD_REGIONS + (0xB0 if FR else 0), HUD_REGION_N * HUD_REGION_COUNT)
    recs = [struct.unpack_from('<4h', raw, HUD_REGION_N * k + 8) + struct.unpack_from('<I', raw, HUD_REGION_N * k + 0x1C)
            for k in range(HUD_REGION_COUNT)]
    views = [k for k, r in enumerate(recs) if r[4] == R_VIEW]
    size = lambda r: (r[0], r[1], r[2] - r[0], r[3] - r[1])
    mine = [k for k in views if size(recs[k]) == win] or [k for k in views if recs[k][:2] == win[:2]]
    out = [0] * 8
    if mine and win[2] > 0:
        for x0, y0, x1, y1, fn in recs[mine[0] + 1:([k for k in views if k > mine[0]] + [HUD_REGION_COUNT])[0]]:
            if fn in (R_ENERGY, R_ARMOUR) and 0 <= x0 < x1 <= 320 and 0 <= y0 < y1 <= 400:
                o = 0 if fn == R_ENERGY else 4
                out[o:o + 4] = x0, y0, x1, y1
    # every region of this view but the 3D window itself: its gauges and pictures (send_hud: never a lock's mark)
    hud_places_last = (time.time(), win, tuple(out))
    global hud_gauges
    hud_gauges = []
    if mine and win[2] > 0:
        for x0, y0, x1, y1, fn in recs[mine[0] + 1:([k for k in views if k > mine[0]] + [HUD_REGION_COUNT])[0]]:
            if 0 <= x0 < x1 <= 320 and 0 <= y0 < y1 <= 400 and (x1 - x0) * (y1 - y0) < 0.25 * win[2] * win[3]:
                hud_gauges.append((x0, y0, x1, y1))
    return hud_places_last[2]


# The colour-blind mode's lock (viewer.gd cv_scan). The game writes one unit's text over its 3D (0x26A188): the lock
# (a word) or, with none, the unit its cursor is on. It gets that unit's box on the screen (0x29CCE0), keeps it with
# the unit (box x0, y0, x1, y1 in the 3D window, then the unit, 0: nothing drawn), then writes the name and distance
# in red, and for the lock a box and an armour bar too, around a point of the unit inside that box (0x29CBA4).
# Read with each picture, sent at the end of its 'PAL': the lock, that unit (u16), its box on the 320 x 400 screen
# (i16, the 3D window's corner added: words +8 and +0xA of the region the game keeps a pointer to). English: lock
# 0x35A93C, box 0x397F20, region 0x389DF4; French 0x35A95C, 0x397FD0, 0x389EA8.
def _lock_sig(hexes, check, fallback):
    pat = b''.join(b'(....)' if h is None else re.escape(bytes.fromhex(h)) for h in hexes)
    for m in re.finditer(pat, code, re.S):
        v = [struct.unpack('<I', b)[0] for b in m.groups()]
        if all(0x300000 <= a < 0x500000 for a in v) and check(v): return v[0]
    return fallback
#   mov di, [lock] / test di, di / je / mov [esp + 0x30], di / jmp / mov ax, [the unit under the cursor]
LOCK_WORD = _lock_sig(('668b3d', None, '6685ff740766897c2430eb3266a1'), lambda v: True, 0x35A95C if FR else 0x35A93C)
#   mov edi, box / mov [unit], ax / sar ebx, 16 / mov [...], ax
LOCK_TEXT = _lock_sig(('bf', None, '66a3', None, 'c1fb1066a3'), lambda v: v[1] == v[0] + 8,
                      0x397FD0 if FR else 0x397F20)
#   mov ecx, [3D window region] / mov eax, [ecx + 6] / mov edx, [ecx + 0xa] / sar eax, 16 / sar edx, 16
WIN3D = _lock_sig(('8b0d', None, '8b41068b510ac1f810c1fa10'), lambda v: True, 0x389EA8 if FR else 0x389DF4)


# The units the game bracketed in this picture (its list, filled while it draws its 3D: 0x26A11C): a count (dword, 64
# at most) and 10-byte records, the unit's box x0, y0, x1, y1 in the 3D window then the unit (u16). The brackets are
# drawn around a point of the unit inside that box (11 x 18 pixels, 0x26A380), the lock's box, armour bar and lines
# around the locked one's, its name in red beside it. English count 0x35BF80, list 0x397CA0; French 0x35BFA0, 0x397D50
HUD_MARKS = os.environ.get('TN_HUD_MARKS') != '0'
TARG_COUNT, TARG_LIST = (0x35BFA0, 0x397D50) if FR else (0x35BF80, 0x397CA0)


def hud_targets():
    """[(unit, x0, y0, x1, y1)] on the 320 x 400 screen: the units the game drew this picture, [] when not known"""
    try:
        n = struct.unpack('<I', g.read(TARG_COUNT, 4))[0]
        if not 0 < n <= 64: return []
        p = struct.unpack('<I', g.read(WIN3D, 4))[0]
        if not 0x300000 <= p < 0x500000: return []
        ox, oy = struct.unpack('<hh', g.read(p + 8, 4))
        raw = g.read(TARG_LIST, 10 * n)
        out = []
        for k in range(n):
            x0, y0, x1, y1, ent = struct.unpack_from('<4hH', raw, 10 * k)
            b = (x0 + ox, y0 + oy, x1 + ox, y1 + oy)
            if ent and x1 >= x0 and y1 >= y0 and all(-32000 <= v <= 32000 for v in b):
                out.append((ent,) + b)
        return out
    except (struct.error, OSError, OverflowError):
        return []


def hud_lock():
    try:
        lk = struct.unpack('<H', g.read(LOCK_WORD, 2))[0]
        x0, y0, x1, y1, who = struct.unpack('<4hH', g.read(LOCK_TEXT, 10))
        p = struct.unpack('<I', g.read(WIN3D, 4))[0]
        if not who or x1 < x0 or y1 < y0 or not 0x300000 <= p < 0x500000:
            return struct.pack('<HH4h', lk, 0, 0, 0, 0, 0)
        ox, oy = struct.unpack('<hh', g.read(p + 8, 4))
        return struct.pack('<HH4h', lk, who, x0 + ox, y0 + oy, x1 + ox, y1 + oy)
    except (struct.error, OSError, OverflowError):
        return b''


# A torn read that passes send_hud's 70 % check: the game's screen and its 3D picture read a picture apart, yet more
# than 70 % alike (the full view, a slow scene). The pixels where they differ are the game's 3D: shown over Uplink's
# view for that picture (seen: a 17-pixel line on a hill, 27 % of the full view differing where the pictures around
# it differed over 4 %). Refused like the pictures under 70 % when the share that differs jumps 8 points over its
# median of the last 15 pictures taken (one 3D window: started again when it changes). A new HUD element that big (a
# box of text over the 3D) is held back one picture at most: the picture after a refusal is always taken, its share
# is the one to go by from then on, and what differed in both, the same colour, is shown at once (send_hud). (The map
# in the HUD and the full view do not come here: the map is sent whole, the full view is another window.)
hud_jump = {'rect': None, 'last': [], 'held': None}


def hud_torn(win, same, rect):
    """True: refuse this picture (win: the screen's 3D window, same: where it equals the 3D picture); its win and same
    are then kept in hud_jump['held'] for the next picture"""
    import numpy as np
    j = hud_jump
    if j['rect'] != rect:
        j.update(rect=rect, last=[], held=None)
    diff = 1.0 - float(same.mean())
    jump = len(j['last']) >= 3 and diff - float(np.median(j['last'])) >= 0.08
    if jump and j['held'] is None:
        j['held'] = (win.copy(), same.copy())
        return True
    if jump:
        j['last'] = []                        # (still there after a refusal: a HUD element, its share is the new one)
    j['last'] = (j['last'] + [diff])[-15:]
    return False


# TN_HUD_DRAWN (12/12/2026): Uplink draws the game's marks over its 3D itself (brackets, the lock's ticks, its armour bar,
# its label: game_marks.gd, as the co-op guest's cockpit does), on the units as it draws them, every frame. Here the
# game's own are hidden in its picture by WHERE the game draws them (its list of bracketed units, its lock's box: alpha
# 0, in their colours only, never the cockpit's) and what they say goes to the viewer ('GMK', the end of 'PAL'). No
# place is ever taken from pixels: moved pixels came apart under fire (the impacts' and explosions' red is the label's,
# his third video, 11/12/2026). The viewer asks for it ('GMKV' every second): an old viewer keeps the game's marks.
import game_marks
HUD_DRAWN = PLAY and not FR and os.environ.get('TN_HUD_DRAWN') != '0'
HUD_SPEC = PLAY                        # the same for a watching co-op guest's copy alone, the French exe too (send_hud)
GM_LAB_W, GM_LAB_ROWS = 80, 120        # the label: its widest line, 10 lines of 12 rows
hud_gm = {'rect': None, 'held': {}, 'info': None, 'info_t': 0.0}
gm_viewer = {'t': 0.0, 'v': 0}
hud_me = 0


def _gm_lock_p(win, rect, box):
    """the game's point P of its lock (never in memory) from its armour bar: white 0x1D at P.x -/+ 7 on row P.y + 12,
    green 0x84 then red 0x44 between, P in the unit's box (+-1). (px, py, green length), or None. Up to 4 pixels of
    another colour may lie on the bar: the cockpit's aiming cross crosses it when the lock is under it (the bar was
    then never found, a building's mostly red bar drawn full and green, 20/12/2026); the green length is then taken
    in the middle of what the cross hides"""
    import numpy as np
    fx0, fy0, fw, fh = rect
    x0, y0, x1, y1 = box
    ya, yb = max(y0 + 11 - fy0, 0), min(y1 + 14 - fy0, fh)
    xa, xb = max(x0 - 8 - fx0, 0), min(x1 + 9 - fx0, fw)
    if ya >= yb or xb - xa < 15:
        return None
    sub = win[ya:yb, xa:xb]
    ys, xs = np.nonzero(sub == 0x1D)
    for yy, xx in zip(ys.tolist(), xs.tolist()):
        if xx + 14 >= sub.shape[1] or sub[yy, xx + 14] != 0x1D:
            continue
        seg = sub[yy, xx + 1:xx + 14]
        gn, rd = np.nonzero(seg == 0x84)[0], np.nonzero(seg == 0x44)[0]
        if not len(gn) or len(gn) + len(rd) < 9 or (len(rd) and gn[-1] > rd[0]):
            continue
        gr = (int(gn[-1]) + 1 + (int(rd[0]) if len(rd) else 13)) // 2
        px, py = xa + fx0 + xx + 7, ya + fy0 + yy - 12
        if x0 - 1 <= px <= x1 + 1 and y0 - 1 <= py <= y1 + 1:
            return px, py, min(gr, 12)
    return None


def _gm_tick_cols(at, px, py):
    """the colours of the game's four ticks round its point P (top, left, bottom, right, as objdmg_status_str gives
    them), each the most common armour colour along its whole line: the cockpit's aiming cross lies over their
    middles when the lock is under it, and one pixel there gave a building's red ticks green (20/12/2026)"""
    out = []
    for pts in ([(x, py - 10) for x in range(px - 3, px + 4)], [(px - 6, y) for y in range(py - 7, py + 7)],
                [(x, py + 9) for x in range(px - 3, px + 4)], [(px + 6, y) for y in range(py - 7, py + 7)]):
        n = {}
        for x, y in pts:
            v = at(x, y)
            if v in (0x84, 0x4E, 0x44):
                n[v] = n.get(v, 0) + 1
        out.append(max(n, key=lambda v: (n[v], v != 0x84)) if n else 0x84)
    return tuple(out)


def _gm_doubled(at, px, py):
    """the game's doubled ticks (its aim on the lock): a second line inside each tick (top and bottom x -/+ 2, sides
    y - 6 to y + 5), each taken when most of what the picture shows of it is in armour colours; doubled with 2 of
    the 4 (the aiming cross can lie over two). One pixel each was read before: the cross covered the left one and
    the ticks came out single (20/12/2026)"""
    arm, yes = (0x84, 0x4E, 0x44), 0
    for pts in ([(x, py - 9) for x in range(px - 2, px + 3)], [(px - 5, y) for y in range(py - 6, py + 6)],
                [(x, py + 8) for x in range(px - 2, px + 3)], [(px + 5, y) for y in range(py - 6, py + 6)]):
        v = [at(x, y) for x, y in pts]
        n = len(v) - v.count(-1)
        yes += n > 0 and 2 * sum(c in arm for c in v) > n
    return yes >= 2


def _gmk(flags, lk, who, lab, P, iff):
    return (b'GMK' + struct.pack('<BBHHBBBBB4BHhhB', 1, flags, lk, who, lab['cls'], lab['typ'], lab['kind'],
                                 lab['arg'], lab['bar'], *lab['cols'], lab['metres'],
                                 P[0] if P else -32768, P[1] if P else -32768, len(iff))
            + b''.join(struct.pack('<HBhh', e, c, x, y) for e, c, x, y in iff))


def hud_drawn_marks(scr, alpha, rect, lock, targs, carte):
    """the game's marks hidden in its picture (alpha 0) and what the viewer needs to draw them ('GMK'); b'': not done
    for this picture (the old way then)"""
    import numpy as np
    try:
        fx0, fy0, fw, fh = rect
        lk, who, lx0, ly0, lx1, ly1 = struct.unpack('<HH4h', lock) if len(lock) == 12 else (0,) * 6
        lab = dict(cls=0, typ=0, kind=0, arg=0, bar=0, cols=(0x84,) * 4, metres=0)
        flags, iff, P, lab_e = 1, [], None, 0
        if carte or not (0 < fw <= 320 and 0 < fh <= 400):
            return _gmk(flags | (2 if carte else 0), lk, 0, lab, None, [])
        st = hud_gm
        win = scr[fy0:fy0 + fh, fx0:fx0 + fw]
        wa = alpha[fy0:fy0 + fh, fx0:fx0 + fw]                  # (a view of alpha: written through)
        if st['rect'] != rect:
            br = hud_cadres.copy(); br[0x26] = True
            lkc = np.zeros(256, bool); lkc[[0x84, 0x4E, 0x44, 0x1D]] = True
            red = np.zeros(256, bool); red[0x44] = True
            st.update(rect=rect, base=win.copy(), bn=np.zeros((fh, fw), np.uint8), vu=np.zeros((fh, fw), bool),
                      lut=(br, lkc, red), n=0)
        br, lkc, red = st['lut']
        st['n'] += 1
        op = wa == 255                                          # (opaque: not the cursor's 254, not the 3D's 0)
        hide = np.zeros((fh, fw), bool)
        inr = np.zeros((fh, fw), bool)

        def area(x0, y0, x1, y1, lut):
            a0, b0 = max(x0 - fx0, 0), max(y0 - fy0, 0)
            a1, b1 = min(x1 - fx0 + 1, fw), min(y1 - fy0 + 1, fh)
            if a0 < a1 and b0 < b1:
                inr[b0:b1, a0:a1] = True
                hide[b0:b1, a0:a1] |= lut[win[b0:b1, a0:a1]]

        def at(x, y):
            return int(win[y - fy0, x - fx0]) if 0 <= x - fx0 < fw and 0 <= y - fy0 < fh else -1
        now = time.time()
        if st['info'] is None or now - st['info_t'] > 0.25:     # (who is whose, his suit's contacts: 4 times a second)
            st['info'] = (game_marks.pilots(g), game_marks.contacts(g, game_marks.suit(g, A_MASTER, hud_me)),
                          g.read(game_marks.IFF_ALL, 1)[0])
            st['info_t'] = now
        pil, cont, all_c = st['info']
        # 1. every listed unit's brackets but the lock's: around a point of it in its box
        for ent, x0, y0, x1, y1 in targs:
            if ent == lk or ent == hud_me:
                continue
            c = game_marks.bracket_colour(g, A_MASTER, ent, lk, pil, cont, all_c)
            if not c:
                continue
            area(x0 - 6, y0 - 10, x1 + 6, y1 + 9, br)
            if len(iff) < 64:
                iff.append((ent, c, (x0 + x1) // 2, (y0 + y1) // 2))
        # 2. the lock (its ticks, bar, label) or, with none, the unit under the freed cursor (its label)
        if who and (who == lk or lk == 0):
            lab_e = who
            rec = g.read(A_MASTER + 0x25 * who, 0x25)
            lab.update(cls=rec[1], typ=rec[2])
            mid = ((lx0 + lx1) // 2, (ly0 + ly1) // 2)
            held = st['held'].get(who)
            if held and now - held['t'] > 1.0:
                held = None
            if who == lk:
                flags |= 4
                q = _gm_lock_p(win, rect, (lx0, ly0, lx1, ly1))
                if q:
                    px, py, ln = q
                    P = (px, py)
                    cols = _gm_tick_cols(at, px, py)
                    held = dict(off=(px - mid[0], py - mid[1]), bar=ln, cols=cols, aim=_gm_doubled(at, px, py), t=now)
                    st['held'] = {who: held}
                    flags |= 32
                if held:
                    hx, hy = mid[0] + held['off'][0], mid[1] + held['off'][1]
                    m = 0 if P else 3                           # (held: the game rounds its point anew each picture)
                    area(hx - 7 - m, hy - 10 - m, hx + 7 + m, hy + 12 + m, lkc)
                    area(hx + 12 - m, hy - 5 - m, hx + 12 + GM_LAB_W + m, hy - 5 + GM_LAB_ROWS + m, red)
                    lab.update(bar=held['bar'], cols=held['cols'])
                    if held['aim']:
                        flags |= 16
                else:
                    area(lx0 - 7, ly0 - 10, lx1 + 7, ly1 + 12, lkc)
                    area(lx0 + 12, ly0 - 5, lx1 + 12 + GM_LAB_W, ly1 - 5 + GM_LAB_ROWS, red)
                    lab['bar'] = 12
            else:
                flags |= 128                                    # (no lock: the name and the distance only)
                area(lx0 + 12, ly0 - 5, lx1 + 12 + GM_LAB_W, ly1 - 5 + GM_LAB_ROWS, red)
            kind, arg = game_marks.name_source(rec, who, pil)
            dist, rng = game_marks.lock_values(g, A_MASTER, who, hud_me)
            lab.update(kind=kind, arg=arg, metres=min(65535, int(dist * 6)))
            if who == lk and 0 < rng < 2000 and dist >= rng:
                flags |= 8
        # 3. never the cockpit's: its gauges (1 pixel around), what the 3D never showed through (3 pixels deep), and
        #    what kept one colour 8 pictures or more while outside every mark's area (the aiming ring, the dashboard)
        hud_places(rect)
        prot = np.zeros((fh, fw), bool)
        for gx0, gy0, gx1, gy1 in hud_gauges:
            prot[max(0, gy0 - 1 - fy0):max(0, gy1 + 1 - fy0), max(0, gx0 - 1 - fx0):max(0, gx1 + 1 - fx0)] = True
        st['vu'] |= ~op
        sv = np.zeros((fh + 7, fw + 7), np.int32); sv[4:-3, 4:-3] = st['vu']; sv = sv.cumsum(0).cumsum(1)
        prot |= (sv[7:, 7:] - sv[:-7, 7:] - sv[7:, :-7] + sv[:-7, :-7]) == 0
        base, bn = st['base'], st['bn']
        prot |= (bn >= 8) & (win == base)
        out = ~inr
        same = out & op & (win == base)
        new = out & op & (win != base)
        gone = out & ~op
        bn[same] = np.minimum(bn[same], 249) + 1
        base[new] = win[new]; bn[new] = 1
        bn[gone] = np.maximum(bn[gone], 1) - 1
        if st['n'] < 30:                                        # (a new window: the cockpit not learnt yet, nothing hidden)
            return b''
        # the objectives' lines: white letters from column 15 on (the radio's from 28), at rows 45 to 141 of the window
        # as the mission has one to three of them. They end at column 250 with their state, in the green or the red of
        # these marks. A lock's label or the frame of a unit close by over it took it away with its own: COMPLETE,
        # FAILED and INCOMPLETE came out as their black edge alone (24/12/2026)
        mots = ((win[42:156, 15:27] == 0x1D) & op[42:156, 15:27] & st['vu'][42:156, 15:27]).any(1, keepdims=True)
        mots[1:-1] &= mots[:-2] | mots[2:]                      # (the lock's own bar: white too, but a single row)
        for k in (1, 2):                                        # (3 rows more on each side: an accent, a gap in a letter)
            mots[k:] |= mots[:-k]
            mots[:-k] |= mots[k:]
        # Only their letters are kept: white up to column 204, green or red from there on, with black or their own colour
        # all around. The marks have no black edge: the part of a lock's label that crossed the state's place was kept
        # as well, and the name came out twice, the game's a step behind Uplink's (25/12/2026)
        if mots.any():
            zone = win[42:156, 15:252]
            letters = zone == 0x1D
            letters[:, 190:] = (zone[:, 190:] == 0x44) | (zone[:, 190:] == 0x84)
            edged = np.pad(zone, 1)
            for dy in (0, 1, 2):
                for dx in (0, 1, 2):
                    v = edged[dy:dy + zone.shape[0], dx:dx + zone.shape[1]]
                    letters &= (v == 0) | (v == zone)
            prot[42:156, 15:252] |= mots & letters
        clr = hide & op & ~prot
        wa[clr] = 0
        if os.environ.get('TN_HUD_DRAWN_DEBUG'):
            ys, xs = np.nonzero(inr)
            esc = 0
            if len(ys):
                ring = np.zeros_like(inr)
                ring[max(ys.min() - 8, 0):ys.max() + 9, max(xs.min() - 8, 0):xs.max() + 9] = True
                esc = int((ring & ~inr & op & ~prot & (lkc[win] | br[win])).sum())
            print('gm: pic %d lk %d who %d P %s bar %d cols %s flags %d iff %d hidden %d prot_in %d escaped %d' % (
                hud_n, lk, who, P, lab['bar'], lab['cols'], flags, len(iff), int(clr.sum()),
                int((hide & op & prot).sum()), esc), flush=True)
        return _gmk(flags, lk, lab_e, lab, P, iff)
    except (struct.error, OSError, OverflowError, ValueError, IndexError, KeyError, TypeError):
        return b''


def send_hud():
    import numpy as np
    global hud_n, hud_copies, hud_rate, hud_rect, hud_mobile, hud_carte_n, hud_cadres
    if hud_cadres is None:
        hud_cadres = np.zeros(256, bool)
        hud_cadres[[c for c in g.read(SQUAD_COL + 1, 3) if c] + [0x44, 0x6E, 0x22, 0x63, 0x50, 0x4B, 0x36, 0x84]] = True
    sbuf = d32(SB)
    if sbuf <= 0: return False
    # l'ecran du jeu et l'image HD doivent etre de la MEME image : juste apres un affichage (compteur qui avance),
    # avant le rendu suivant (ACTIVE), et rien de change pendant la lecture ; sinon la 3D du jeu passerait au travers
    c = d32(COPIES)
    if c == hud_copies or d32(0x466104): return False
    hud_copies = c                            # une seule tentative par image (elle ne se represente pas)
    scr = np.frombuffer(g.read(sbuf, 640 * 400), np.uint8).reshape(400, 640)[:, :320]
    lock = hud_lock()                         # (the unit the game wrote its text for in this picture)
    targs = hud_targets() if HUD_MARKS or HUD_DRAWN or (HUD_SPEC and guest is not None and guest.spec_marks_on()) else []   # (the units it bracketed)
    camh = struct.unpack('<Hh', g.read(A_SAVH, 2) + g.read(A_SAVP, 2)) if A_SAVH is not None else None    # (the camera it drew this picture with)
    alpha = np.full((400, 320), 255, np.uint8)
    still = None
    fx0, fy0, fw, fh, fww, fside = d32(FX), d32(FY), d32(FWV), d32(FHV), d32(FWWV), d32(FSI)
    # the map in the HUD: nothing of the 3D there, the game's picture whole. The panels' modes alone do not tell it
    # (carte_hud: a panel in mode 8 and the main view not a drone's): a drone recalled while the player looks through
    # it leaves its panel in mode 8 with the main view back on the player (the game's own 3D was then sent whole, the
    # old pixels over Uplink's view), and the map called while he looks through the drone has the main view still on
    # it (every picture was then refused as torn until the game's state settled: the map came late). What the game
    # shows decides: its 3D window equal to its HD picture = the 3D, whatever the panels say; not equal twice running
    # with a panel swapped = the map
    carte = carte_hud
    if echange_hud and 0 < fw <= 320 and 0 < fh <= 400 and fww > 0:
        hd0 = np.frombuffer(g.read(d32(HB), fww * fh), np.uint8).reshape(fh, fww)
        if d32(COPIES) != c or d32(0x466104): return False
        cols0 = np.arange(fx0, fx0 + fw); idx0 = 2 * cols0 - 2 * fx0 + fside; ok0 = (idx0 >= 0) & (idx0 < fww)
        pareil = float((scr[fy0:fy0 + fh, fx0:fx0 + fw][:, ok0] == hd0[:, idx0[ok0]]).mean()) if ok0.any() else 0.0
        hud_carte_n = 0 if pareil >= 0.7 else hud_carte_n + 1
        carte = hud_carte_n >= 2
        if not carte and pareil < 0.7: return False     # (once: a torn read, or the first picture of the map)
    else:
        hud_carte_n = 0
    if carte and 0 < fw <= 320 and 0 < fh <= 400:
        pass
    elif 0 < fw <= 320 and 0 < fh <= 400 and fww > 0:
        hd = np.frombuffer(g.read(d32(HB), fww * fh), np.uint8).reshape(fh, fww)
        if d32(COPIES) != c or d32(0x466104): return False
        cols = np.arange(fx0, fx0 + fw)
        idx = 2 * cols - 2 * fx0 + fside
        ok = (idx >= 0) & (idx < fww)
        win = scr[fy0:fy0 + fh, fx0:fx0 + fw]
        same = np.zeros_like(win, bool)
        same[:, ok] = win[:, ok] == hd[:, idx[ok]]
        if same.mean() < 0.7: return False       # images qui ne correspondent pas : on garde le HUD precedent
        if hud_torn(win, same, (fx0, fy0, fw, fh)): return False       # (a torn read all the same: hud_torn)
        # taken after such a refusal: what differed in both pictures, the same colour, is a HUD element that came with
        # it (a message). The refused picture counts for it as if it had been taken (hud_rate, dn below): shown now,
        # not held back one more picture as one picture's difference is (eclair)
        tenu, hud_jump['held'] = hud_jump['held'], None
        reste = ~same & ~tenu[1] & (win == tenu[0]) if tenu is not None else np.zeros_like(same)
        # une ligne entiere de la 3D qui differe alors que ses voisines correspondent : l'ecran du jeu et l'image HD lus
        # a un instant d'ecart pour cette ligne (vu au lancement de la sonde, en combat), pas un element du HUD (aucun
        # ne traverse la fenetre) ; opaque, elle montrait une rangee de gros pixels du jeu en travers de la vue
        if fh > 6:
            ligne = same[:, fw // 6:5 * fw // 6].mean(1)
            seule = np.zeros(fh, bool)
            seule[2:-2] = (ligne[2:-2] < 0.2) & (ligne[:-4] > 0.8) & (ligne[4:] > 0.8) & (ligne[1:-3] > 0.8) |                           (ligne[2:-2] < 0.2) & (ligne[:-4] > 0.8) & (ligne[4:] > 0.8) & (ligne[3:-1] > 0.8)
            same[seule] = True
        # un pixel du cadre du cockpit tombe parfois par hasard sur la couleur de la 3D derriere lui : transparent une
        # image, il faisait des trous qui scintillent sur les bords du cadre. Transparent seulement apres 3 images de
        # suite egales a la 3D ; un element du HUD qui apparait (lock, reticule) reste opaque des la premiere.
        # Le cadre reste pourtant egal a la 3D tant qu'elle a sa couleur (le gris du cadre sur la brume de
        # l'horizon) : des pixels du cadre devenaient transparents en marchant. Un pixel qui ne change pas depuis 30
        # images et qui a differe de la 3D pendant ce temps fait partie du cadre (ou d'un element fixe du HUD) : opaque.
        if hud_rect != (fx0, fy0, fw, fh):
            hud_rect, hud_rate = (fx0, fy0, fw, fh), np.full((fh, fw), 0.6, np.float32)
            hud_mobile = np.zeros((fh, fw), bool)
            hud_fixe.update(val=win.copy(), n=np.zeros((fh, fw), np.int32), diff=np.zeros((fh, fw), bool),
                            seul=np.zeros((fh, fw), np.int32), dn=np.zeros((fh, fw), np.int32), d1=np.zeros((fh, fw), bool))
        bouge = win != hud_fixe['val']
        # a text that goes (the objectives, shown 4 s; the radio's lines) takes its black edge with it. The game draws
        # one pixel of black all round its letters, and its night sky is that black: when the words go the letters
        # change colour, their edge does not. The view had moved behind it: it was taken for the frame (below) and
        # stayed over Uplink's sky, black pieces of letters, until the view moved again (24/12/2026). Never in a
        # gauge: its black ground is its own
        parti = bouge & same & hud_fixe['d1']
        if parti.any():
            tour = np.zeros((fh + 2, fw + 2), bool)
            for dy in (0, 1, 2):
                for dx in (0, 1, 2): tour[dy:dy + fh, dx:dx + fw] |= parti
            tour = tour[1:-1, 1:-1] & same & (win == 0)
            for gx0, gy0, gx1, gy1 in hud_gauges:
                tour[max(0, gy0 - fy0):max(0, gy1 - fy0), max(0, gx0 - fx0):max(0, gx1 - fx0)] = False
            bouge |= tour
        hud_fixe['val'] = win.copy()
        hud_fixe['n'][bouge] = 0; hud_fixe['diff'][bouge] = False
        hud_fixe['n'] += 1
        # (the frame: what differed from the 3D in two pictures running, before this one. A torn read differs for one
        # picture: standing still in falling snow or turning slowly in smoke, it differs from the pictures around it
        # by under 3 % of the window, too little for hud_torn, and the pixels it showed different, unchanged for 30
        # pictures, were taken for the frame: the game's own 3D shown over Uplink's, for that picture (up to 480
        # pixels, simulated) and, standing still, for seconds until the view moved (hidden sessions: up to 1,500
        # pixels a picture; 4,900 after one bigger torn read). The frame's own pixels: opaque two pictures later)
        cadre = (hud_fixe['n'] > 30) & hud_fixe['diff']
        hud_fixe['diff'] |= ~same & hud_fixe['d1']
        hud_fixe['d1'] = ~same
        hud_rate[reste] *= 0.7                  # (the refused picture, for what differed in it and still does)
        # un pixel de 3D depuis plusieurs images qui differe une seule image : ecran et image HD lus a un instant
        # d'ecart (la vue qui bouge vite : saut, pente), pas un element du HUD ; opaque, il montrait l'image du jeu a
        # travers celle d'Uplink. Transparent pour cette image ; un vrai element du HUD s'affiche a la suivante
        eclair = ~same & (hud_rate > 0.9)
        # ...but a HUD element arriving there (a compass letter while the view turns in the full view) was held back one
        # picture too, and lost its leading side (#11). Shown at once when it is next to a HUD element that already
        # moves (opaque in the last picture, not the frame; sideways: 12 pixels, a row above and below) and its colour
        # is not one the 3D shows right around it (read an instant apart, the view moved a little). Anywhere else as
        # before: the game's snow flakes are such pixels too. (Too many at a time: a whole picture read apart.)
        ys, xs = np.nonzero(eclair)
        if 0 < len(ys) <= 4000:
            sat = np.zeros((fh + 1, fw + 1), np.int32); sat[1:, 1:] = hud_mobile.cumsum(0).cumsum(1)
            y0, y1, x0, x1 = np.clip(ys - 1, 0, fh), np.clip(ys + 2, 0, fh), np.clip(xs - 12, 0, fw), np.clip(xs + 13, 0, fw)
            pres = (sat[y1, x1] - sat[y0, x1] - sat[y1, x0] + sat[y0, x0]) == 0      # (no moving element near: as before)
            v = win[ys, xs]; ic = np.clip(idx, 0, fww - 1)
            # ... nor a bracket's colour: the brackets on a squadmate running close by move more than a row each picture
            # and were held back in every one of them (none shown while he ran past). Shown at once like the rest when
            # their colour is not in the 3D right around them
            pres &= ~hud_cadres[v]
            for dy in range(-3, 4):
                yy = np.clip(ys + dy, 0, fh - 1)
                for dx in range(-3, 4):
                    xx = np.clip(xs + dx, 0, fw - 1)
                    pres |= ok[xx] & (hd[yy, ic[xx]] == v)
            eclair[ys[~pres], xs[~pres]] = False
        hud_rate = hud_rate * 0.7 + same * 0.3
        # a pixel the game has just redrawn, now equal to its 3D: a HUD element moved off it (a compass letter while the
        # view turns in the full view, the lock box, the cursor). Clear at once: waiting for three pictures as for the
        # frame (whose pixels do not change) left a block of the game's own picture trailing behind each letter (#11)
        hud_rate[same & bouge] = np.maximum(hud_rate[same & bouge], 0.9)
        clair = ((same & (hud_rate > 0.6)) | eclair) & ~cadre
        # the 3D read an instant apart twice within a few pictures: the first time is cleared above, the second was not
        # (its rate still low), and the game's own pixels flashed over Uplink's view for a picture, 2 to 30 at a time:
        # dashes of one game pixel anywhere over the ground (measured standing still: 9 times in 35 s; lighter and more
        # of them in the game's smoke). Two kinds, both cleared until they have differed 4 pictures running (a HUD
        # element stays):
        # - a pixel that was clear, has no moving HUD element near (as above) and whose colour the 3D shows within 3
        #   pixels: the 3D itself, a moment apart
        hud_fixe['dn'] = np.where(same, 0, hud_fixe['dn'] + 1 + reste)      # (reste: the refused picture counts)
        ys, xs = np.nonzero(~clair & ~cadre & (hud_fixe['dn'] < 4))
        if 0 < len(ys) <= 4000:
            sat = np.zeros((fh + 1, fw + 1), np.int32); sat[1:, 1:] = hud_mobile.cumsum(0).cumsum(1)
            y0, y1, x0, x1 = np.clip(ys - 1, 0, fh), np.clip(ys + 2, 0, fh), np.clip(xs - 12, 0, fw), np.clip(xs + 13, 0, fw)
            loin = (sat[y1, x1] - sat[y0, x1] - sat[y1, x0] + sat[y0, x0]) == 0
            v = win[ys, xs]; ic = np.clip(idx, 0, fww - 1); vue = np.zeros(len(ys), bool)
            for dy in range(-3, 4):
                yy = np.clip(ys + dy, 0, fh - 1)
                for dx in range(-3, 4):
                    xx = np.clip(xs + dx, 0, fw - 1)
                    vue |= ok[xx] & (hd[yy, ic[xx]] == v)
            clair[ys[loin & vue], xs[loin & vue]] = True
        # - a pixel that differs all alone (at most one other within 5 of it, not the frame's), whatever its colour
        op = ~clair
        sat = np.zeros((fh + 11, fw + 11), np.int32); sat[6:-5, 6:-5] = op; sat = sat.cumsum(0).cumsum(1)
        seul = op & ~cadre & ((sat[11:, 11:] - sat[:-11, 11:] - sat[11:, :-11] + sat[:-11, :-11]) <= 2)
        hud_fixe['seul'] = np.where(seul, hud_fixe['seul'] + 1, 0)
        clair |= seul & (hud_fixe['seul'] < 4)
        alpha[fy0:fy0 + fh, fx0:fx0 + fw][clair] = 0
        hud_mobile = ~clair & ~cadre
        if (hud_fixe['n'] > 30).mean() > 0.01:
            still = cadre                     # (once the pictures are enough to tell: before, the opaque pixels do)
    else:
        fx0 = fy0 = fw = fh = 0
    # coop: the guest's cockpit is made from ours (coop_guest.py); still: what of the 3D window has not changed for 30
    # pictures and is not the 3D (the cockpit's frame, the crosshair, the armour indicator), None when not known
    global hud_last
    cur_at = curseur_place(scr) if (PLAY and not curseur['mission']) or guest is not None else None
    last = (scr.copy(), alpha.copy(), (fx0, fy0, fw, fh), g.read(PAL, 768), still)
    # (a watching guest: given only once the host's marks are hidden from it, below. His loop reads it from its own
    # thread: given here, every other packet he got still had the game's lock box, 13/12/2026)
    spec_now = guest is not None and guest.spec_marks_on()
    if not spec_now:
        # (his own cockpit: without the host's game cursor wherever it was left, coop_cursor_clean.py)
        hud_last = last
        if cur_at is not None:
            c_scr, c_alpha, c_still = coop_cursor_clean.erase(last[0], last[1], last[4], (fx0, fy0, fw, fh), cur_at)
            hud_last = (c_scr, c_alpha) + last[2:4] + (c_still,)
    if PLAY:
        curseur_hud(scr, alpha, cur_at)
    hud_n += 1
    pal = g.read(PAL, 768)
    if pal_fade(pal) < 0.999 and pal_ref is not None:
        pal = pal_ref                         # (fading: the viewer darkens the whole window itself, 'FAD')
    gmk = b''
    host_gm = HUD_DRAWN and time.time() - gm_viewer['t'] < 3.0 and gm_viewer['v'] >= 1
    if host_gm:
        gmk = hud_drawn_marks(scr, alpha, (fx0, fy0, fw, fh), lock, targs, carte)
    if guest is not None:                     # (the host's own dot or none in place of the game's crosshair: coop_spec_view.py)
        guest.host_cross = curseur['kind'] if curseur['mission'] else 0
    spec_a = alpha if gmk else None
    if not host_gm and HUD_SPEC and spec_now:
        # The host's own window keeps the game's marks (the French exe, an older viewer, no viewer): hidden from the
        # watching guest's copy alone, the host's picture as it was. Before, the guest then got them as the game's
        # pixels, pasted where the host's screen had them over his smoother view, 10 times a second at best
        # ("the locks are shaky in spectator", 12/12/2026). TN_COOP_SPEC_MARKS=0: not done (coop_guest.py)
        spec_a = alpha.copy()
        if not hud_drawn_marks(scr, spec_a, (fx0, fy0, fw, fh), lock, targs, carte):
            spec_a = None
    if spec_a is not None and spec_now:          # a guest who watches draws them himself (coop_guest.py spec_marks_on):
        a2 = last[1].copy()                      # hidden from what he gets of our screen
        a2[spec_a == 0] = 0
        last = (last[0], a2) + last[2:]
        lk_s = struct.unpack_from('<H', lock)[0] if len(lock) == 12 else 0
        guest.spec_lock = (time.time(), lk_s if 0 < lk_s < NENT else 0)   # (a word out of the table: no lock)
    if spec_now:
        hud_last = last
    # The game's marks on what it sees (its brackets, the lock's box, bar and lines) are drawn where its own picture
    # has the units: a picture behind the player's view, which turns at his window's rate (own_look.gd). They are
    # told apart here (alpha 253) and the camera of this picture goes with it ('HCM': heading, pitch as the game
    # saved them): the viewer draws them where his view has that direction now (viewer.gd _hud_slip). A mark: in the
    # 3D window, opaque, in one of the brackets' colours, and not the cockpit's. The cockpit's (276 pixels of the
    # dashboard in two of those colours, 05/12/2026): what kept its colour through 20 pictures in which the view
    # turned (a pixel's worth or more: a mark moved then), or has never changed since the window came (30 pictures
    # at least). Not "still for 30 pictures": the lock's lines, read at rest for a second, were then the cockpit's,
    # stayed behind in the next turn and the text came out in pieces. TN_HUD_SLIP=0: not.
    if not gmk and HUD_SLIP and camh is not None and 0 < fw <= 320 and 0 < fh <= 400 and not carte:
        win_s = scr[fy0:fy0 + fh, fx0:fx0 + fw]
        st = hud_slip
        if st.get('rect') != (fx0, fy0, fw, fh):
            st.update(rect=(fx0, fy0, fw, fh), val=win_s.copy(), age=np.zeros((fh, fw), np.int32),
                      turn=np.zeros((fh, fw), np.int32), n=0, cam=camh, nt=0, vu=np.zeros((fh, fw), bool))
        ch = win_s != st['val']
        st['val'] = win_s.copy()
        st['n'] += 1
        st['age'] += 1; st['age'][ch] = 0
        dh = abs(((camh[0] - st['cam'][0] + 0x8000) & 0xffff) - 0x8000); dpp = abs(camh[1] - st['cam'][1])
        st['cam'] = camh
        if dh >= 0x40 or dpp >= 0x40:
            st['turn'] += 1
            st['nt'] = st.get('nt', 0) + 1
        st['turn'][ch] = 0
        # (by unit, below: not "kept its colour through 20 turning pictures". A lock held on a unit in the middle of
        # the view keeps its box and the first letters of its name on the same pixels that long: those came out left
        # behind, the text in pieces, 11/12/2026 his second video. Around a unit the game bracketed, the rest is enough)
        fixe = (st['age'] >= st['n'] - 1) & (st['n'] >= 30)
        cockpit = (st['turn'] >= 20) | fixe
        wa = alpha[fy0:fy0 + fh, fx0:fx0 + fw]
        # a gauge of the cockpit that changes (the armour bar under fire: its red is a bracket's) was taken for a mark
        # and slid with the view until 20 more turning pictures. (Not "what kept its colour through 90 turning pictures
        # is the cockpit's for good": with a target locked and kept in the middle, the lock's box and the first letter
        # of its name sat on the same pixels that long, were the cockpit's from then on and came out in pieces.)
        # A mark is drawn over the 3D picture: where the picture has never shown through since the window came is
        # the cockpit's whatever it does (the weapon's logo when the weapon changes: its pixels trailed in a turn)
        if 'vu' not in st or st['vu'].shape != wa.shape: st['vu'] = np.zeros(wa.shape, bool)
        st['vu'] |= wa != 255
        # (deep in it only: nothing of the picture ever seen within 3 pixels. A lock box that has stood still since the
        # window came is thin lines over the picture: taken whole for the cockpit's, it came out double in the turn)
        sv = np.zeros((fh + 7, fw + 7), np.int32); sv[4:-3, 4:-3] = st['vu']; sv = sv.cumsum(0).cumsum(1)
        jamais = (sv[7:, 7:] - sv[:-7, 7:] - sv[7:, :-7] + sv[:-7, :-7]) == 0
        cockpit |= jamais
        fixe |= jamais
        # and the game's own gauges and pictures in this view (its list of screen regions, hud_places: the weapon's
        # picture over the radar, which flashes with each shot, the armour bar): theirs whatever they do, with a
        # pixel around ("the icon moves when I hold fire", "my life bar moved again", 06/12/2026)
        hud_places((fx0, fy0, fw, fh))
        for gx0, gy0, gx1, gy1 in hud_gauges:
            cockpit[max(0, gy0 - 1 - fy0):max(0, gy1 + 1 - fy0), max(0, gx0 - 1 - fx0):max(0, gx1 + 1 - fx0)] = True
            fixe[max(0, gy0 - 1 - fy0):max(0, gy1 + 1 - fy0), max(0, gx0 - 1 - fx0):max(0, gx1 + 1 - fx0)] = True
        mk = hud_cadres[win_s] & (wa == 255) & ~cockpit
        # the lock's box and its text (its sides: the armour's colour on that side, whole / worn / low, 0x286994; the
        # bar's white ends; the text's red): opaque, not the cockpit's for good. Not the 20-turning-pictures rule
        lock_mk = np.isin(win_s, (0x84, 0x4E, 0x44, 0x1D)) & (wa == 255) & ~fixe
        # (and the white dot at each end of the lock's armour bar, 0x1D: next to a mark on its row)
        nb = np.zeros_like(mk); nb[:, 1:] |= mk[:, :-1]; nb[:, :-1] |= mk[:, 1:]
        mk |= (win_s == 0x1D) & (wa == 255) & ~cockpit & nb
        # a new window (G, the map closed): what is the cockpit's in it (the aiming ring, drawn over the picture) is
        # not known before the view has turned through 20 pictures; no mark until then (they lag a moment, as before
        # this), instead of the ring drawn twice
        if st.get('nt', 0) < 20: mk[:] = False
        if st.get('nt', 0) < 20 or st['n'] < 30: lock_mk[:] = False   # (new window: what is the cockpit's not known yet)
        # Only what lies around a unit the game bracketed in this picture is one of its marks (11/12/2026: "the yellow
        # text at the top moves like the life bar did", a training hint in a squadmate's yellow; any text or gauge in
        # a bracket's colour slid with the view until the guesses above caught it). Each unit's marks are one group
        # (alpha 192 + its number, 48 at most): the viewer moves each whole with its unit as it draws it, every frame
        # ('MRK': the unit, its box as the game had it, the group's place on the screen). What is in no group stays
        # where the game drew it. TN_HUD_MARKS=0: as before (alpha 253, the view's turn only)
        if HUD_MARKS and lock:
            lk, who, lx0, ly0, lx1, ly1 = struct.unpack('<HH4h', lock)
            gid = np.full((fh, fw), -1, np.int16)
            groups = []
            def gate(x0, y0, x1, y1, want, k, base=None):
                x0, y0 = max(x0 - fx0, 0), max(y0 - fy0, 0)
                x1, y1 = min(x1 - fx0 + 1, fw), min(y1 - fy0 + 1, fh)
                if x0 >= x1 or y0 >= y1: return None
                z = gid[y0:y1, x0:x1]
                w_ = win_s[y0:y1, x0:x1]
                m = (mk if base is None else base)[y0:y1, x0:x1] & want(w_) & (z < 0)
                if not m.any(): return None
                z[m] = k
                ys, xs = np.nonzero(m)              # (and its top left pixel: where its shape starts)
                return [x0 + fx0, y0 + fy0, x1 - 1 + fx0, y1 - 1 + fy0], (x0 + fx0 + int(xs.min()), y0 + fy0 + int(ys.min()))
            # the units' own brackets first, the smallest box first (a unit's brackets are inside its own box: the one
            # that holds them most tightly is theirs, not a neighbour's whose bigger box overlaps), the red text of the
            # unit the game wrote it for last (its red is the hostiles' brackets' too)
            units = ([(who, lx0, ly0, lx1, ly1)] if who else []) + [t for t in targs if t[0] != who]
            units.sort(key=lambda t: (t[3] - t[1] + 1) * (t[4] - t[2] + 1))
            kw = -1
            for ent, x0, y0, x1, y1 in units:
                if len(groups) >= 48: break
                k = len(groups)
                # (the lock's box with its armour bar 12 rows under its middle and the white dots at its ends; the
                # brackets, 11 x 18 around a point of the unit inside its box)
                mark = gate(x0 - 8, y0 - 12, x1 + 8, y1 + 16, lambda v: v == v, k, lock_mk) if ent == lk else gate(x0 - 6, y0 - 10, x1 + 6, y1 + 10, hud_cadres.__getitem__, k)
                if mark is None and ent != who: continue
                # Where the shape starts (its top left pixel), against the unit's box: the game rounds each on its own,
                # a pixel apart one picture and not the next (11/12/2026, his video: the lock's box went 6 pixels left
                # and right of the crate he strafed past, 30 times a second). The viewer smooths that gap. Its top left:
                # the red text beside it is to its right and lower, it does not move it (its extent did: the distance's
                # digits, "LOCKED"). No shape (the text alone): the box's own corner, no gap to smooth
                at = mark[1] if mark else (x0, y0)
                if mark and ent == lk:
                    # the lock's own point P, from its armour bar: a white dot at each end (P.x - 7, P.x + 7) on row
                    # P.y + 12. Its top left pixel moved with what of it was drawn (a tick hidden by the picture's
                    # edge, by the cockpit): the box went up and down by three rows (his second video)
                    gx0, gy0, gx1, gy1 = mark[0]
                    a0, b0 = max(gx0 - fx0, 0), max(gy0 - fy0, 0)
                    dots = np.argwhere((win_s[b0:gy1 - fy0 + 1, a0:gx1 - fx0 + 1] == 0x1D) & (gid[b0:gy1 - fy0 + 1, a0:gx1 - fx0 + 1] == k))
                    best = None
                    sub = win_s[b0:gy1 - fy0 + 1, a0:gx1 - fx0 + 1]
                    for yy in (np.unique(dots[:, 0]) if len(dots) else ()):
                        row = set(dots[dots[:, 0] == yy][:, 1].tolist())
                        for xi in sorted(row):
                            # (the bar between them, and P inside the unit's box: not another unit's bar nearby)
                            if xi + 14 not in row or (sub[yy, xi + 1] not in (0x84, 0x4E, 0x44) and sub[yy, xi + 13] not in (0x84, 0x4E, 0x44)):
                                continue
                            px, py = xi + a0 + fx0 + 7, int(yy) + b0 + fy0 - 12
                            if x0 - 1 <= px <= x1 + 1 and y0 - 1 <= py <= y1 + 1:
                                best = (px - 7, py - 10)
                                break
                        if best: break
                    if best:
                        at = best                 # (where its top left is when it is drawn whole: P - (7, 10))
                groups.append([ent, x0, y0, x1, y1] + (mark[0] if mark else [32767, 32767, -32768, -32768]) + list(at))
                if ent == who: kw = k
            if kw >= 0:                           # its name, distance and "LOCKED", in red, beside its box
                q = gate(lx0 + 8, ly0 - 8, lx1 + 104, ly1 + 64, lambda v: v == 0x44, kw, lock_mk if lk == who else None)
                if q:
                    r = groups[kw]
                    r[5:9] = [min(r[5], q[0][0]), min(r[6], q[0][1]), max(r[7], q[0][2]), max(r[8], q[0][3])]
            keep = [k for k, r in enumerate(groups) if r[5] <= r[7]]      # (a unit with nothing drawn: none)
            if len(keep) < len(groups):           # (numbered again without them)
                lut = np.full(len(groups) + 1, -1, np.int16)
                lut[keep] = np.arange(len(keep), dtype=np.int16)
                gid = np.where(gid >= 0, lut[gid], -1).astype(np.int16)
                groups = [groups[k] for k in keep]
            wa[mk & (gid < 0)] = 255
            sel = gid >= 0
            wa[sel] = (192 + gid[sel]).astype(np.uint8)
            try:
                s.sendto(b'MRK' + struct.pack('<IB', hud_n, len(groups)) + b''.join(struct.pack('<H10h', *q) for q in groups),
                         ('127.0.0.1', 47823))
            except struct.error:
                pass
            if os.environ.get('TN_HUD_SLIP_DEBUG') == '2' and who:      # (tests: what of the lock's colours stays behind)
                a0, b0 = max(lx0 - 12 - fx0, 0), max(ly0 - 14 - fy0, 0)
                a1, b1 = min(lx1 + 110 - fx0, fw), min(ly1 + 66 - fy0, fh)
                lc = np.isin(win_s[b0:b1, a0:a1], (0x84, 0x4E, 0x44, 0x1D)) & (wa[b0:b1, a0:a1] >= 192)
                gg = gid[b0:b1, a0:a1]
                print('lock debug: picture %d lk %d who %d box %d,%d-%d,%d groups %d left %d grouped %d fixe %d notopaque %d anchor %s' % (
                    hud_n, lk, who, lx0, ly0, lx1, ly1, len(groups), int((lc & (gg < 0)).sum()), int((lc & (gg >= 0)).sum()),
                    int((np.isin(win_s[b0:b1, a0:a1], (0x84, 0x4E, 0x44, 0x1D)) & fixe[b0:b1, a0:a1]).sum()),
                    int((np.isin(win_s[b0:b1, a0:a1], (0x84, 0x4E, 0x44, 0x1D)) & (wa[b0:b1, a0:a1] < 192)).sum()),
                    [g_[9:11] for g_ in groups if g_[0] == lk]), flush=True)
            if os.environ.get('TN_HUD_SLIP_DEBUG') and hud_n % 60 == 0:
                print('marks debug: picture %d, units listed %d, groups %d, mark-coloured left alone %d, lock %d/%d' % (
                    hud_n, len(targs), len(groups), int((mk & ~sel).sum()), lk, who), flush=True)
        else:
            wa[mk] = 253
        s.sendto(b'HCM' + struct.pack('<IHh', hud_n, camh[0], camh[1]), ('127.0.0.1', 47823))
        if os.environ.get('TN_HUD_SLIP_DEBUG') and hud_n % 60 == 0:
            cc = hud_cadres[win_s] & (wa >= 253)
            print('slip debug: picture %d, bracket-coloured opaque %d, marks %d, cockpit %d, window %s, gauges %s' % (
                hud_n, int(cc.sum()), int((wa == 253).sum()), int((cc & cockpit).sum()), (fx0, fy0, fw, fh), hud_gauges), flush=True)
    s.sendto(b'PAL' + struct.pack('<I4h', hud_n, fx0, fy0, fw, fh) + pal + struct.pack('<8h', *hud_places((fx0, fy0, fw, fh)))
             + (((lock or bytes(12)) + gmk) if gmk else lock), ('127.0.0.1', 47823))
    # what is clear goes without its colour (the viewer never shows it): in the full view (G) the screen is all 3D, and
    # with its colours the packet went over what one packet holds (66 to 80 KB) as soon as the picture was busy (the
    # player in the air): not sent, the HUD stayed as it was until he landed. 6 KB without them
    rg = np.dstack([np.where(alpha == 0, np.uint8(0), scr), alpha]).tobytes()
    z = zlib.compress(rg, 1)                  # cockpit et fenetre transparente : ~10x plus petit, un seul paquet
    if len(z) > 65000: z = zlib.compress(rg, 6)   # (rare: packed harder, a few milliseconds)
    if len(z) > 65000: return True            # (Windows ne garde que 64 Ko en attente sur la socket)
    s.sendto(b'HUZ' + struct.pack('<I', hud_n) + z, ('127.0.0.1', 47823))
    return True
# Le curseur du jeu dans sa 3D (souris liberee, Y ou Pause) : dessine dans l'ecran du jeu, donc dans le HUD, mais les
# vues annexes de Godot (equipier, sonde, cible) le recouvraient. Ses pixels sont marques alpha 254 (opaques pour le
# HUD) et les vues annexes les laissent passer. Son image (descripteur juste avant sa position : pointeur, type 2
# brute / 4 RLE, largeur, hauteur, pas) est retrouvee dans l'ecran autour de sa position (pointe relevee une fois).
cur3d = {}


def curseur_hud(scr, alpha, at):
    """its pixels marked (at: curseur_place, found once for this picture)"""
    if curseur['mission'] or at is None: return          # (emptied: the viewer shows it itself, curseur_mission)
    x0, y0, m = at
    h, w = m.shape
    zone = alpha[y0:y0 + h, x0:x0 + w]
    zone[m & (zone == 255)] = 254


def curseur_place(scr):
    """where the game's cursor is drawn in its picture scr: (x0, y0, its opaque pixels' mask), None if not there"""
    import numpy as np
    try:
        rec = g.read(m_cur - 0x18, 0x1c)
        ptr, typ, _, w, h, row = struct.unpack_from('<IHHHHH', rec)
        if not (0x400000 <= ptr < 0x4000000 and 2 <= w <= 64 and 2 <= h <= 64 and row >= w and typ in (2, 4)): return
        cx, cy = struct.unpack_from('<hh', rec, 0x18)
        if ptr not in cur3d:
            idx = (np.frombuffer(g.read(ptr, row * h), np.uint8).reshape(h, row)[:, :w] if typ == 2
                   else rle_decode(g.read(ptr, 4096), w, h))
            if not idx.any(): return                     # (la fleche videe des menus)
            cur3d[ptr] = [idx, None, 0]
        idx, hot, essais = cur3d[ptr]
        if idx.shape != (h, w): return                   # (its record read while the game changed it)
        m = idx != 0
        def place(hx, hy):
            x0, y0 = cx - hx, cy - hy
            if x0 < 0 or y0 < 0 or x0 + w > 320 or y0 + h > 400: return None
            z = scr[y0:y0 + h, x0:x0 + w]
            return (x0, y0) if (z[m] == idx[m]).mean() > 0.9 else None
        at = place(*hot) if hot else None
        if at is None and hot is None:
            # its tip: the two words before its position in its record; else looked for in the picture, a few times
            # only (every place of it tried at each picture of the game cost a lot when it was not on screen)
            hx, hy = struct.unpack_from('<hh', rec, 0x10)
            if 0 <= hx < w and 0 <= hy < h:
                at = place(hx, hy)
                if at: cur3d[ptr][1] = (hx, hy)
            if at is None and essais < 3:
                cur3d[ptr][2] = essais + 1
                for hy in range(h):
                    for hx in range(w):
                        at = place(hx, hy)
                        if at: cur3d[ptr][1] = (hx, hy); break
                    if at: break
        if at is None: return None
        return at[0], at[1], m
    except Exception:
        return None


# The game's own fades (a mission that ends: its palette goes to black in ~0.7 s, then it empties its entities and
# leaves the 3D; also the death screen): 'FAD' + n (u32) + level (f32, 1 = the palette as it was in play, 0 = black),
# sent as soon as it changes (and 5 times a second while below 1), also when the game no longer draws its 3D (the
# fade goes on after its last picture). The level is the palette's brightness against the brightest one seen since
# the game came back to its 3D, channel by channel, the highest of the three (a red flash is no fade). A level that
# stays put part way (a brighter palette for a moment, a flash, then the usual one again) is no fade either: after
# 0.6 s the palette becomes the reference again (a fade goes on to black, it does not stop half way).
pal_ref, pal_ref_sum, fad_last, fad_t = None, None, 1.0, 0.0
fad_still = (1.0, 0.0)


def pal_fade(pal):
    global pal_ref, pal_ref_sum, fad_last, fad_t, fad_still
    sm = [sum(pal[c::3]) for c in range(3)]
    if pal_ref is None or sum(sm) >= sum(pal_ref_sum):
        pal_ref, pal_ref_sum = pal, sm
    lvl = min(1.0, max(sm[c] / pal_ref_sum[c] for c in range(3) if pal_ref_sum[c] > 0)) if any(pal_ref_sum) else 1.0
    now = time.time()
    if abs(lvl - fad_still[0]) > 0.01:
        fad_still = (lvl, now)
    elif 0.3 < lvl < 0.995 and now - fad_still[1] > 0.6:
        pal_ref, pal_ref_sum, lvl = pal, sm, 1.0
        fad_still = (1.0, now)
    if abs(lvl - fad_last) > 0.005 or (lvl < 0.999 and now - fad_t > 0.2):
        fad_last, fad_t = lvl, now
        s.sendto(b'FAD' + struct.pack('<If', hud_n, lvl), ('127.0.0.1', 47823))
    return lvl


def hud_loop():
    # a picture that fails is said once and left out: the thread used to end there, and the window stayed without a
    # cockpit until Uplink was started again
    t, said = 0.0, set()
    while True:
        try:
            if send_hud():
                continue
            if time.time() - t > 0.015:
                t = time.time()
                pal_fade(g.read(PAL, 768))
        except Exception as ex:
            import traceback
            k = (type(ex).__name__, traceback.extract_tb(ex.__traceback__)[-1].lineno)
            if k not in said and len(said) < 8:
                said.add(k)
                print('cockpit: a picture left out:', traceback.format_exc(), file=sys.stderr, flush=True)
            time.sleep(0.05)
        time.sleep(0.0005)


# Ecrans du jeu hors de sa 3D (menus, ecran de mort, briefing, video, pause) : le compteur d'images 3D (COPIES) ne
# bouge plus. La fenetre DOSBox est alors capturee (PrintWindow, meme cachee derriere le visualiseur) et envoyee au
# visualiseur en JPEG, qui l'affiche a la place de sa 3D (port 47823) :
#   'MOD' + n (u32) + mode (u8 : 0 = 3D, 1 = ecran du jeu) + cadre de la souris du jeu (i16 l, h) + curseur du
#   visualiseur (u8 : 1 = la fleche du jeu est videe, voir cursor_hide), 5 fois par seconde
#   'SCR' + image (u32) + morceau (u16) + nombre (u16) + [largeur, hauteur de l'ecran, x, y, l, h de la zone (u16) +
#   RGB zlib de la zone] (60 Ko par morceau) : la zone qui a change (le curseur qui bouge : un petit paquet), l'ecran
#   entier chaque seconde ou quand sa taille change, jusqu'a ~40 fois par seconde. Les morceaux d'un gros envoi sont
#   espaces : le tampon de reception de Windows (~64 Ko) debordait et le visualiseur n'avait jamais l'image entiere
#   l'ecran du jeu a sa definition (le cadre de sa souris, 640 x 480 dans les menus), chaque pixel repris au centre
#   de son bloc dans la fenetre DOSBox agrandie ; le visualiseur l'agrandit net
#   'MIS' + n (u32) + nom de la mission (MISSnn.RES), au retour dans la 3D : le visualiseur charge la nouvelle
def menu_loop():
    import ctypes, ctypes.wintypes as wt
    u32, g32 = ctypes.windll.user32, ctypes.windll.gdi32
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except OSError:
        pass
    hwnd = tnre.dosbox_window()

    class BIH(ctypes.Structure):
        _fields_ = [('biSize', wt.DWORD), ('biWidth', wt.LONG), ('biHeight', wt.LONG), ('biPlanes', wt.WORD),
                    ('biBitCount', wt.WORD), ('biCompression', wt.DWORD), ('biSizeImage', wt.DWORD), ('a', wt.LONG),
                    ('b', wt.LONG), ('c', wt.DWORD), ('d', wt.DWORD)]

    import numpy as np

    def grab():
        r = wt.RECT(); u32.GetClientRect(hwnd, ctypes.byref(r)); w, h = r.right, r.bottom
        if w < 16 or h < 16: return None
        hdc = u32.GetDC(hwnd); mdc = g32.CreateCompatibleDC(hdc); bmp = g32.CreateCompatibleBitmap(hdc, w, h)
        g32.SelectObject(mdc, bmp); u32.PrintWindow(hwnd, mdc, 3)
        bi = BIH(ctypes.sizeof(BIH), w, -h, 1, 32, 0, 0, 0, 0, 0, 0); buf = ctypes.create_string_buffer(w * h * 4)
        g32.GetDIBits(mdc, bmp, 0, h, buf, ctypes.byref(bi), 0)
        g32.DeleteObject(bmp); g32.DeleteDC(mdc); u32.ReleaseDC(hwnd, hdc)
        return np.frombuffer(buf, np.uint8).reshape(h, w, 4)[:, :, 2::-1]

    tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    if _tape_file or CLIP_DIR: tx = _Tape(tx)
    last_c, last_t, mode, n, img_n, prev, sent_t, mod_t = d32(COPIES), time.time(), 0, 0, 0, None, 0.0, 0.0
    fw, fh = 640, 480
    global menu_beat
    while True:
        menu_beat = time.time()
        try:
            last_c, last_t, mode, n, img_n, prev, sent_t, mod_t, fw, fh = menu_step(
                grab, tx, last_c, last_t, mode, n, img_n, prev, sent_t, mod_t, fw, fh)
        except Exception as ex:                   # une capture ratee (changement de mode video...) : on continue
            print('menus :', repr(ex), file=sys.stderr, flush=True); time.sleep(0.2)


# The game stopped for a moment (a busy PC, a disk that wakes up) is not one of its screens: half a second without a new
# 3D picture was enough for Uplink to go black, show the game's own picture and fade back in (22/12/2026, on a PC at its
# limit; made again by stopping the game for 2.4 s). A box or a pause sets the game's pause flag, its pages have another
# video mode: with neither, STALL_S before it counts as a screen.
STALL_S = 3.0


def game_stalls(frame):
    """the 3D stopped, and nothing else: the mission's own video mode and mouse frame, no pause, the mission still played"""
    try:
        return bool(PLAY and A_PAUSE) and tuple(frame) == (320, 400) and g.read(A_PAUSE, 1) == b'\x00' \
            and g.read(0x449, 1) == bytes([fail_box.MISSION_MODE]) and en_mission_jeu()
    except Exception:
        return False


def menu_step(grab, tx, last_c, last_t, mode, n, img_n, prev, sent_t, mod_t, fw, fh):
    global pal_ref
    import collections, os
    import numpy as np
    if True:
        c = d32(COPIES); now = time.time()
        if c != last_c: last_c, last_t = c, now
        if PLAY and photo_tient(now): last_t = now       # (paused for the viewer's photo mode: its 3D is not "stopped")
        # un ecran du jeu : sa 3D arretee, ou sa souris dans un cadre de menu (640 x 480 ; la 3D de TN+ tourne encore
        # au debut de certains ecrans, comme la base : leur image passait alors par le HUD, assombrie)
        fw, fh = struct.unpack('<hh', g.read(m_frame, 4)) if PLAY else (0, 0)   # sans --play : la 3D arretee seulement
        stop = now - last_t
        menu = fw >= 640 or stop > STALL_S or (stop > 0.5 and not (mode == 0 and game_stalls((fw, fh))))
        if mode == 0 and menu:
            mode = 1
            with cur_lock:
                curseur['menu'] = 1
                if PLAY and curseur['mission']: cursor_restore()   # (the 3D's cursors, emptied while the mouse was free)
        elif mode == 1 and not menu and now - last_t < 0.1:
            mode = 0
            pal_ref = None                         # (the fades measured against the mission's own palette, pal_fade)
            with cur_lock:
                curseur['menu'] = 0
                if PLAY: cursor_restore()              # la fleche du jeu, de retour pour la 3D
            menu_step.mis_t = 0.0
        if os.environ.get('TN_DEBUG') and mode != getattr(menu_step, 'dbg', None):
            menu_step.dbg = mode
            print('menus : mode %d (3D arretee %.1f s, cadre %d x %d)' % (mode, now - last_t, fw, fh), file=sys.stderr, flush=True)
        # the game's window is out of sight only while its 3D runs (game_window.py): back before the first photo below,
        # and as soon as the 3D stops, whatever follows
        if gw is not None:
            try: gw.turn(mode == 0 and now - last_t < 0.3 and fw < 640 and not photo_tient(now), devant_hw)
            except Exception as ex: gw_off(ex)
        # the game's pause alone (P, no Yes / No box: fail_box.plain_pause): Uplink keeps its 3D view with a "Paused"
        # note, told by the 'MOD' (its byte after the arrow's: 1 = the game's pause; an older viewer reads 13 bytes)
        pause = bool(mode == 1 and PLAY and A_PAUSE and fail_box.plain_pause(
            g.read, A_PAUSE, (fw, fh), BOX_DIALOG, FAIL_BOX, not photo_tient(now) and en_mission_jeu()))
        if now - mod_t > 0.2 or pause != getattr(menu_step, 'pause_dit', False):
            menu_step.own_dit = bool(PLAY and curseur['own'])
            tx.sendto(b'MOD' + struct.pack('<IBhhBB', n, mode, fw, fh, 1 if menu_step.own_dit else 0, 1 if pause else 0),
                      ('127.0.0.1', 47823)); n += 1; mod_t = now
        if pause != getattr(menu_step, 'pause_dit', False):
            menu_step.pause_dit = pause
            print('game pause: %s' % ('Uplink\'s view kept, "Paused" shown (%s)' % fail_box.describe(
                g.read, A_PAUSE, BOX_DIALOG, FAIL_BOX, CARTE_VUE) if pause else 'over'), flush=True)
        # cinematique en cours : le nom du dernier fichier ouvert par DOS (zone de DOS, vers 0x2B4E) est son .SMK
        # pendant qu'elle joue ; le visualiseur passe alors sa version HD (movies_hd\, faite chez le joueur) s'il l'a
        if now - getattr(menu_step, 'mov_t', 0.0) > 0.2:
            menu_step.mov_t = now
            mm = re.search(rb'([A-Z0-9_]{1,8})\.SMK\x00', g.read(0x2A00, 0x200) or b'') if mode == 1 else None
            nom = mm.group(1).decode() if mm else ''
            if nom != getattr(menu_step, 'mov', '') or now - getattr(menu_step, 'mov_sent', 0.0) > 1.0:
                menu_step.mov, menu_step.mov_sent = nom, now
                if os.environ.get('TN_DEBUG') and nom != getattr(menu_step, 'mov_dbg', None):
                    menu_step.mov_dbg = nom; print('cinematique : %r' % nom, file=sys.stderr, flush=True)
                tx.sendto(b'MOV' + struct.pack('<I', n) + nom.encode(), ('127.0.0.1', 47823))
            # The intro skipped (TN_SKIP_INTRO): Esc once on the Looking Glass logo (LGA) and once on the opening film
            # (OPENERA; OPENERF in the French game), at the game's start only. Never after the main menu has come: its own animation is a video too
            # (HISPLASA) and Esc there closes the game; and "Play Intro" is the player's wish. Once a video: a key that
            # is lost only lets it play.
            if SKIP_INTRO and PLAY and not getattr(menu_step, 'intro_over', False):
                if nom not in ('', 'LGA', 'OPENERA', 'OPENERF') or mode == 0 or now - T_START > 180.0:
                    menu_step.intro_over = True
                elif nom:
                    vues = menu_step.__dict__.setdefault('intro_vues', {})
                    vues.setdefault(nom, now)
                    if vues[nom] and now - vues[nom] > 0.6:
                        vues[nom] = 0
                        post_key(0x01, True); time.sleep(0.06); post_key(0x01, False)
                        print('intro: %s skipped' % nom, flush=True)
        if mode == 0:
            # la mission en cours, redite chaque seconde (le visualiseur ne recharge que si elle change) : un seul
            # envoi au retour dans la 3D pouvait se perdre, ou lire le nom de la mission d'avant
            if now - getattr(menu_step, 'mis_t', 0.0) > 1.0:
                menu_step.mis_t = now
                nom = fichier_mission()
                if nom:
                    tx.sendto(b'MIS' + struct.pack('<I', n) + nom.encode(), ('127.0.0.1', 47823))
            if getattr(menu_step, 'box_dit', False):   # (the 3D back: the box said closed, devant() at its usual pace)
                menu_step.box_dit, menu_step.box_t = False, 0.0
                print('game box: closed (the 3D back)', flush=True)
            time.sleep(0.05); return last_c, last_t, mode, n, img_n, None, sent_t, mod_t, fw, fh
        if pause:                                     # (the viewer shows its own view: no picture of the game sent)
            if getattr(menu_step, 'box_dit', False):
                menu_step.box_dit, menu_step.box_t = False, 0.0
                print('game box: closed (the game\'s pause alone)', flush=True)
            time.sleep(0.05); return last_c, last_t, mode, n, img_n, None, sent_t, mod_t, fw, fh
        # the game holds the mission itself (one of its boxes, its pause): its own 320 x 400 screen, where they are
        # drawn (fail_box.py). Not the photo mode's pause; after 0.15 s (a short pause as the cockpit is set up again;
        # counted again after the 3D ran in between). No pause flag in this exe: the fail box's own rule, as before
        if fail_box.GAME and A_PAUSE:
            box = fail_box.mission_screen(g.read, A_PAUSE, (fw, fh), PAL,
                                          PLAY and not photo_tient(now) and en_mission_jeu())
            if box is None: menu_step.box_t = 0.0
            elif not getattr(menu_step, 'box_t', 0.0) or now - getattr(menu_step, 'box_vu', 0.0) > 0.5:
                menu_step.box_t = now
            if box is not None: menu_step.box_vu = now
            if box is not None and now - menu_step.box_t < 0.15: box = None
        else:
            box = fail_box.screen(g.read, FAIL_BOX, (fw, fh), PAL) if FAIL_BOX else None
        if (box is not None) != getattr(menu_step, 'box_dit', False):
            menu_step.box_dit = box is not None
            print('game box: %s' % (('open, the game\'s own screen sent: %s' % fail_box.describe(
                g.read, A_PAUSE, BOX_DIALOG, FAIL_BOX, CARTE_VUE)) if box is not None else 'closed'), flush=True)
        if box is not None:
            tw, th, ech = 320, 400, box
        else:
            im = grab() if gw is None else gw.photo(grab)    # (never one of a window out of sight, nor its old picture)
            if im is None:
                time.sleep(0.1); return last_c, last_t, mode, n, img_n, prev, sent_t, mod_t, fw, fh
            H, W = im.shape[:2]
            tw, th = (fw, fh) if fw >= 640 and fh >= 400 else (W // 2, H // 2)   # (en mission en pause : moitie de la fenetre)
            ech = im[((np.arange(th) + 0.5) * H / th).astype(int)][:, ((np.arange(tw) + 0.5) * W / tw).astype(int)]
        if PLAY and (tw, th) == (fw, fh):
            cursor_hide(ech, tx, now)
            if curseur['own'] != getattr(menu_step, 'own_dit', None):
                # whose arrow it is, said at once when it changes (with the 'MOD' above it came up to 0.2 s later:
                # the game's arrow just emptied and the viewer's not shown yet, no arrow at all meanwhile)
                menu_step.own_dit = curseur['own']
                tx.sendto(b'MOD' + struct.pack('<IBhhBB', n, mode, fw, fh, 1 if curseur['own'] else 0, 0), ('127.0.0.1', 47823))
                n += 1
        x0, y0, x1, y1 = 0, 0, tw, th                     # tout l'ecran
        if prev is not None and prev.shape == ech.shape and now - sent_t < 1.0:
            ch = (ech != prev).any(2)
            if not ch.any():
                x1 = 0
            else:
                ys, xs = np.nonzero(ch.any(1))[0], np.nonzero(ch.any(0))[0]
                x0, y0, x1, y1 = int(xs[0]), int(ys[0]), int(xs[-1]) + 1, int(ys[-1]) + 1
        if x1 > x0:
            zone = np.ascontiguousarray(ech[y0:y1, x0:x1])
            data = struct.pack('<6H', tw, th, x0, y0, x1 - x0, y1 - y0) + zlib.compress(zone.tobytes(), 1)
            parts = [data[k:k + 60000] for k in range(0, len(data), 60000)]
            for k, part in enumerate(parts):
                if k: time.sleep(0.008)
                tx.sendto(b'SCR' + struct.pack('<IHH', img_n, k, len(parts)) + part, ('127.0.0.1', 47823))
            img_n += 1
            if (x0, y0, x1, y1) == (0, 0, tw, th): sent_t = now
            prev = ech.copy()
        # ~30 photos a second: each PrintWindow reads back the whole game window (Uplink's size since Terra Nova Coop
        # 0.9), ~80 a second loaded the PC enough to make the game itself lag in its menus (at start-up mostly); the
        # menu cursor is Uplink's own (no delay), the screens behind it change slowly
        time.sleep(max(0.0, 0.033 - (time.time() - now)))
    return last_c, last_t, mode, n, img_n, prev, sent_t, mod_t, fw, fh


# Le curseur des ecrans du jeu (menus, panneau d'options d'une mission) : le jeu le redessine a son rythme et DOSBox
# l'affiche avec ~60 ms de retard, puis la capture. Le visualiseur affiche donc la fleche du jeu lui-meme comme
# curseur de la souris (sans retard), et celle du jeu est rendue invisible : son image (descripteur juste avant la
# position du curseur : pointeur, type, ?, largeur, hauteur, pas), brute (type 2, les menus ; 0 transparent) videe,
# ou compressee (type 4, le panneau d'options : RLE) remplacee par un flux valide tout transparent (des
# zeros la cassaient : le jeu semait des morceaux de fleche). Remise en revenant dans la 3D et a l'arret (et au
# demarrage si un pont arrete net l'a laissee : fichier CUR_FILE). Sa pointe est relevee une fois sur l'image, la
# souris immobile (l'image a alors rattrape) ; ses couleurs suivent la palette du jeu.
#   'CUR' + n (u32) + largeur, hauteur, pointe x, y (i16) + RGBA
CUR_FILE = os.path.join(os.environ.get('TEMP', '.'), 'tn_curseurs.bin')
curseur = {'orig': {}, 'img': {}, 'pos': None, 'still': 0.0, 'cur_t': 0.0, 'vide': set(), 'non': set(), 'own': False,
           'last': None, 'libre': 0.0, 'mission': False, 'menu': 0, 'remis': {}, 'last3d': None, 't3d': 0.0, 'vu3d': 0.0,
           'c3d': {}, 'kind': 0}
cur_lock = threading.Lock()               # the menus' thread and the main loop both empty and put back cursors
import collections
trace, trace_lock = collections.deque(maxlen=64), threading.Lock()   # the cursor's last places ('P'): (when, x y)


def rle_decode(f, w, h):
    import numpy as np
    idx = np.zeros(w * h, np.uint8); i = o = 0; n = w * h
    while o < n and i < len(f):
        c = f[i]; i += 1
        if c == 0:
            cnt, v = f[i], f[i + 1]; i += 2; idx[o:o + cnt] = v; o += cnt
        elif c < 0x80:
            seg = f[i:i + c]; idx[o:o + len(seg)] = list(seg)[:n - o]; i += c; o += c
        elif c > 0x80:
            o += c & 0x7F
        else:
            wv = struct.unpack_from('<H', f, i)[0]; i += 2
            if wv == 0: break
            if wv & 0x8000 == 0: o += wv
            elif wv & 0x4000 == 0:
                k = wv & 0x3FFF; seg = f[i:i + k]; idx[o:o + len(seg)] = list(seg)[:n - o]; i += k; o += k
            else:
                k = wv & 0x3FFF; idx[o:o + k] = f[i]; i += 1; o += k
    return idx[:n].reshape(h, w)


def rle_vide(n):
    out = b''
    while n > 0:
        k = min(n, 127); out += bytes([0x80 | k]); n -= k
    return out + b'\x80\x00\x00'


def cursor_hide(ech, tx, now):
    import numpy as np
    st = curseur
    st['own'] = False
    rec = g.read(m_cur - 0x18, 0x14)
    ptr, typ, _, w, h, row = struct.unpack_from('<IHHHHH', rec)
    if not (0x400000 <= ptr < 0x4000000 and 4 <= w <= 64 and 4 <= h <= 64 and row >= w and typ in (2, 4))             or ptr in st['non']:
        return
    if ptr in st['orig'] and ptr not in st['vide'] and st.get('dim_' + str(ptr), (typ, w, h, row)) != (typ, w, h, row):
        # another picture at an address already seen here (another size or kind): what was known of it is forgotten
        # (not one this bridge has emptied: its copy is needed to put it back)
        st['orig'].pop(ptr); st['img'].pop(ptr, None)
    if ptr in st['orig']:
        orig, vide = st['orig'][ptr]
        cur = g.read(ptr, len(vide))
        if ptr in st['vide'] and cur != vide:            # le jeu l'a remise : on la lui laisse
            st['non'].add(ptr); st['vide'].discard(ptr)
            print('menus : le jeu remet sa fleche, laissee', file=sys.stderr, flush=True)
            return
    else:
        bm = g.read(ptr, row * h)
        brute = typ == 2                                 # type de l'image : 2 brute, 4 compressee (RLE)
        if not any(bm): return
        vide = bytes(row * h) if brute else rle_vide(w * h)
        orig = g.read(ptr, len(vide))
        idx = np.frombuffer(bm, np.uint8).reshape(h, row)[:, :w] if brute else rle_decode(g.read(ptr, 4096), w, h)
        if not idx.any(): return                         # (no pixel yet: the game is still loading it; read again next time)
        st['orig'][ptr] = (orig, vide); st['idx_' + str(ptr)] = idx; st['dim_' + str(ptr)] = (typ, w, h, row)
        cursor_note(ptr)
        with open(CUR_FILE, 'ab') as f:
            f.write(struct.pack('<IH', ptr, len(vide)) + orig + vide)
    orig, vide = st['orig'][ptr]
    pos = g.read(m_cur, 4)
    if pos != st['pos']: st['pos'], st['still'] = pos, now
    idx = st['idx_' + str(ptr)]
    pal = np.frombuffer(g.read(PAL, 768), np.uint8).reshape(256, 3)
    if ptr not in st['img']:
        if ptr in st['vide']: return
        m = idx != 0
        if not m.any(): return                       # (no pixel yet: a picture the game is still loading)
        hx, hy = struct.unpack_from('<hh', rec, 0x10)
        # The same arrow as one already taken: taken at once. Each of the game's screens loads its arrow again,
        # elsewhere and in its own palette's colours (the main menu's: 16, 87, 114; the Load Game screen's: 252 to
        # 254): the same shape, the same tip. Waiting to see it in the photograph took half a second through the fade
        # between two screens, the player back on the game's own late arrow meanwhile.
        if st.setdefault('connu', {}).get((w, h, m.tobytes())) == (hx, hy):
            st['img'][ptr] = (hx, hy)
    if ptr not in st['img']:
        if pal[idx[m]].max() < 40: return            # ecran en fondu (palette au noir) : fleche pas reconnaissable
        H, W = ech.shape[:2]
        vue = None
        # Its tip: in its record (the two words before its position, as for the 3D's cursors). The arrow is taken
        # once it is seen in the photograph, in its own colours, at one of the cursor's last places: the picture is
        # ~60 ms late and the mouse may be moving. (The tip used to be read off the photograph, the mouse still for a
        # quarter of a second: a player who kept moving had the game's late arrow for as long, at each new screen.)
        hx, hy = struct.unpack_from('<hh', rec, 0x10)
        if 0 <= hx < w and 0 <= hy < h:
            cols = pal[idx[m]].astype(int)
            with trace_lock: lieux = [p for t, p in trace if now - t < 0.4]
            for p in dict.fromkeys([pos] + lieux[::-1]):
                x0, y0 = struct.unpack('<hh', p)
                x0, y0 = x0 - hx, y0 - hy
                if x0 < 0 or y0 < 0 or x0 + w > W or y0 + h > H: continue
                if (np.abs(ech[y0:y0 + h, x0:x0 + w][m].astype(int) - cols).max(1) <= 16).mean() > 0.9:
                    vue = (hx, hy); break
        if vue is None:                              # (not seen that way: read off the photograph, the mouse still)
            if now - st['still'] < 0.25: return
            cx, cy = struct.unpack('<hh', pos)
            best = None
            for hy in range(0, 8):
                for hx in range(0, 8):
                    x0, y0 = cx - hx, cy - hy
                    if x0 < 0 or y0 < 0 or x0 + w > W or y0 + h > H: continue
                    zone = ech[y0:y0 + h, x0:x0 + w]
                    sc = 0
                    for v in np.unique(idx[m]):
                        cols = zone[idx == v].reshape(-1, 3)
                        u, c = np.unique(cols, axis=0, return_counts=True)
                        sc += c.max()
                    if best is None or sc > best[0]: best = (sc, hx, hy)
            if best is None or best[0] < 0.9 * m.sum(): return
            vue = best[1:]
        hx, hy = vue
        st['img'][ptr] = (hx, hy)
        st.setdefault('connu', {})[(w, h, m.tobytes())] = (hx, hy)
        print('menus : curseur releve (%d x %d, pointe %d, %d)' % (w, h, hx, hy), file=sys.stderr, flush=True)
        if os.environ.get('TN_DEBUG'):
            from PIL import Image
            Image.fromarray(pal[idx]).resize((w * 8, h * 8), 0).save(os.path.join(os.environ.get('TEMP', '.'), 'tn_curseur_%x.png' % ptr))
    if ptr not in st['vide']:
        g.write(ptr, vide)                                     # la fleche du jeu : invisible
        st['vide'].add(ptr)
    st['own'] = True
    # ses couleurs : la palette du jeu du moment (relevees une fois sur l'image, elles restaient celles de l'ecran
    # du releve : une fleche relevee pendant un fondu restait noire)
    r = np.zeros((h, w, 4), np.uint8)
    r[..., :3] = pal[idx]; r[..., 3] = np.where(idx != 0, 255, 0)
    if now - st['cur_t'] > 0.25 or st['last'] != (ptr, r.tobytes()):   # (often: a viewer that starts has none yet)
        st['cur_t'], st['last'] = now, (ptr, r.tobytes())
        hot = st['img'][ptr]
        tx.sendto(b'CUR' + struct.pack('<I4h', 0, r.shape[1], r.shape[0], *hot) + r.tobytes(), ('127.0.0.1', 47823))


# A cursor's picture is put back at the address it was emptied at, seconds or minutes later: only if that place is
# still the same picture. What the game keeps right before its pixels (the picture's own header in its resource: kind,
# width, height, tip) is noted when the copy is taken and must not have changed, and the pixels must still be the
# emptied ones. A block the game has freed and given to something else meanwhile is left alone, whatever it holds
# (it could be all zeros too: the pixels' test alone then let the picture be written in it).
cur_tete = {}                             # address -> the 0x18 bytes before the pixels, as they were


def cursor_note(ptr):
    cur_tete[ptr] = g.read(ptr - 0x18, 0x18)


def cursor_meme(ptr):
    t = cur_tete.get(ptr)
    return t is None or g.read(ptr - 0x18, 0x18) == t


def cursor_restore():
    for ptr in list(curseur['vide']):
        orig, vide = curseur['orig'][ptr]
        if g.read(ptr, len(vide)) == vide:
            if cursor_meme(ptr):
                g.write(ptr, orig)
            else:
                print('menus: the picture at %#x is no longer the cursor emptied there: left alone' % ptr, flush=True)
    curseur['vide'].clear(); curseur['non'].clear(); curseur['own'] = False
    curseur['mission'] = False; curseur['remis'].clear()


# The game's cursor in its 3D while the viewer's mouse is free (its cursor mode: 'F' packets). The game draws it in its
# own picture, which the viewer gets with the cockpit: it moved as often as the game draws (20 to 40 times a second
# on a modest PC), one game pixel at a time (5 window pixels) and late. As on the game's screens (cursor_hide) the
# viewer then shows the cursor's picture itself, as the mouse cursor (no delay), and the game's is emptied. The game
# keeps moving its own ('P' packets) and picks its picture by what is under it (the green sight over the 3D, the red
# cross over the cockpit): each one is sent when the game takes it. Its tip is in its record (two words right before
# its position). All put back as soon as the mouse looks around again (the sight at the view's centre is this
# cursor), on a game screen, and when the bridge stops.
#   'CUR' + 1 (u32: the 3D's cursor) + width, height, tip x, y (i16) + RGBA; width 0: none, the game draws its own
def curseur_mission(now):
    import numpy as np
    st = curseur
    with cur_lock:
        if now - st['libre'] > 1.5 or st['menu']:
            if st['mission']: cursor_restore()
            return
        st['mission'] = True
        rec = g.read(m_cur - 0x18, 0x14)
        ptr, typ, _, w, h, row = struct.unpack_from('<IHHHHH', rec)
        hot = struct.unpack_from('<hh', rec, 0x10)
        ok = (0x400000 <= ptr < 0x4000000 and typ == 2 and 4 <= w <= 64 and 4 <= h <= 64 and w <= row <= 128
              and 0 <= hot[0] < w and 0 <= hot[1] < h and ptr not in st['non'])
        known = st['c3d'].get(ptr) if ok else None       # (width, height, row) it was emptied with
        if known is not None and known != (w, h, row):
            return                                       # its record read while the game changed it: next turn
        if ok and ptr in st['vide'] and now - st['vu3d'] > 0.5:
            st['vu3d'] = now
            if g.read(ptr, row * h) != st['orig'][ptr][1]:   # the game wrote it again (reloaded): emptied again below
                st['vide'].discard(ptr)
                st['remis'][ptr] = st['remis'].get(ptr, 0) + 1
        if ok and ptr not in st['vide']:
            bm = g.read(ptr, row * h)
            if g.read(m_cur - 0x18, 0x14) != rec:
                return                                   # (the same: the record and its picture must go together)
            if not any(bm):
                if known is not None and len(st['orig'][ptr][1]) == row * h and cursor_meme(ptr):
                    st['vide'].add(ptr)                  # ours, emptied before: taken back, to be put back later
                else:
                    ok = False                           # (empty, and not by this bridge: left alone)
            elif st['remis'].get(ptr, 0) > 3:
                ok = False; st['non'].add(ptr)           # the game keeps putting it back: it is left its own
            else:
                if st['orig'].get(ptr, (None,))[0] != bm:    # (kept for a bridge stopped dead: cursor_repare)
                    with open(CUR_FILE, 'ab') as f:
                        f.write(struct.pack('<IH', ptr, row * h) + bm + bytes(row * h))
                st['orig'][ptr] = (bm, bytes(row * h))
                cursor_note(ptr)
                st['c3d'][ptr] = (w, h, row)
                st['idx_' + str(ptr)] = np.frombuffer(bm, np.uint8).reshape(h, row)[:, :w].copy()
                g.write(ptr, bytes(row * h)); st['vide'].add(ptr)
        if (ptr if ok else 0) == st['last3d'] and now - st['t3d'] <= 0.5:
            return
        st['last3d'], st['t3d'] = (ptr if ok else 0), now
        if not ok:
            s.sendto(b'CUR' + struct.pack('<I4h', 1, 0, 0, 0, 0), ('127.0.0.1', 47823))
            return
        # its colours: the game's palette of the moment (as cursor_hide)
        idx = st['idx_' + str(ptr)]
        pal = np.frombuffer(g.read(PAL, 768), np.uint8).reshape(256, 3)
        r = np.zeros((h, w, 4), np.uint8)
        r[..., :3] = pal[idx]; r[..., 3] = np.where(idx != 0, 255, 0)
        s.sendto(b'CUR' + struct.pack('<I4h', 1, w, h, *hot) + r.tobytes(), ('127.0.0.1', 47823))


def cursor_repare():
    """au demarrage : les fleches laissees invisibles par un pont arrete net, remises depuis les copies gardees
    (CUR_FILE), puis depuis les fichiers du jeu : une image de curseur de RESGAME / RESCUSTM (en-tete de 0x1c octets,
    puis ses pixels) retrouvee en memoire avec des pixels vides est remise, si c'est la seule de son en-tete a y manquer"""
    entete = re.compile(b'\x00\x00\x00\x00[\x02\x04]\x00\x01\x00', re.S)
    if os.path.exists(CUR_FILE):
        f = open(CUR_FILE, 'rb').read(); i = 0
        while i + 6 <= len(f):
            ptr, n = struct.unpack_from('<IH', f, i); orig, vide = f[i + 6:i + 6 + n], f[i + 6 + n:i + 6 + 2 * n]
            i += 6 + 2 * n
            # une fleche videe de ce jeu-ci : son en-tete juste avant (un autre jeu lance depuis peut avoir des zeros
            # a cette adresse, qu'il ne faut pas remplir)
            if len(vide) == n and entete.match(g.read(ptr - 0x1c, 0x1c) or b'') and g.read(ptr, n) == vide:
                g.write(ptr, orig); print('menus : fleche du jeu remise (%#x)' % ptr)
        os.remove(CUR_FILE)                          # (les fleches videes ensuite y seront notees a nouveau)
    dossier = jeu_data()
    if not dossier: return
    cand = {}
    for nom in ('RESGAME.RES', 'RESCUSTM.RES'):
        fn = os.path.join(dossier, nom)
        if not os.path.exists(fn): continue
        b = open(fn, 'rb').read()
        for m in entete.finditer(b):
            k = m.start(); typ = b[k + 4]; w, h, row = struct.unpack_from('<HHH', b, k + 8)
            if not (4 <= w <= 64 and 4 <= h <= 64 and row >= w): continue
            px = b[k + 0x1c:k + 0x1c + row * h] if typ == 2 else b[k + 0x1c:k + 0x1c + 4096]
            if typ == 4:                             # le flux compresse : jusqu'a sa fin (0x80 0 0)
                e = px.find(b'\x80\x00\x00'); px = px[:e + 3] if e >= 0 else b''
            if px: cand.setdefault(b[k:k + 0x1c], set()).add(px)
    for hdr, imgs in cand.items():
        n = max(len(px) for px in imgs)
        intactes, vides = set(), []
        for st in range(0x400000, 0x4000000, 0x100000):
            blk = g.read(st, 0x100000 + 0x1c + n)
            if not blk: continue
            k = blk.find(hdr)
            while 0 <= k < 0x100000:
                for px in imgs:
                    if blk[k + 0x1c:k + 0x1c + len(px)] == px: intactes.add(px); break
                else:
                    cur = blk[k + 0x1c:k + 0x1c + n]
                    if not any(cur) or (cur[0] >= 0x80 and b'\x80\x00\x00' in cur[:12]): vides.append(st + k + 0x1c)
                k = blk.find(hdr, k + 1)
        # une image videe : celle des fichiers qui manque en memoire (les autres de meme en-tete y sont intactes)
        reste = imgs - intactes
        if len(reste) == 1 and len(vides) == 1:
            g.write(vides[0], next(iter(reste)))
            print('menus : fleche du jeu remise depuis les fichiers (%#x)' % vides[0])


def jeu_data():
    """dossier TNOVA/DATA du jeu, d'apres l'executable de DOSBox (son dossier ou un parent)"""
    import ctypes
    k32 = ctypes.windll.kernel32
    h = k32.OpenProcess(0x1000, False, g.pid)
    buf = ctypes.create_unicode_buffer(1024); n = ctypes.c_ulong(1024)
    ok = k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)); k32.CloseHandle(h)
    if not ok: return None
    d = os.path.dirname(buf.value)
    for _ in range(3):
        if os.path.isdir(os.path.join(d, 'TNOVA', 'DATA')): return os.path.join(d, 'TNOVA', 'DATA')
        d = os.path.dirname(d)
    return None


# le visualiseur au premier plan : lance depuis TNPlus pendant que DOSBox a le focus, Windows le laissait derriere
# (DOSBox en plein ecran gardait alors la souris, cachee) ; ramene devant chaque fois que DOSBox reprend le focus
# (changement de mode video...), pas quand le joueur passe a une autre application
# + DOSBox's window raised over Uplink's without the focus (a video mode change, the game's boxes and pause; another
# program restoring windows): put right under it again, never activated (keep_front.py)
devant_t, devant_hw, devant_dos, devant_err = 0.0, None, None, [0.0]
import keep_front
def devant_ctx():
    """what the game was doing as DOSBox came in front, for keep_front's log line"""
    vm = g.read(0x449, 1) or b'?'
    out = ', video mode %s, %s' % (('%#x' % vm[0]) if vm != b'?' else '?', 'a game screen' if curseur.get('menu') else 'the 3D')
    jt = getattr(guest, 'join_t', None) if guest is not None else None
    if jt:
        out += ', guest %s %.1f s ago' % ('joined' if guest.joined else 'left', time.monotonic() - jt)
    return out


garde_devant = keep_front.KeepFront(lambda m: print(m, flush=True), ctx=devant_ctx)


def fenetre_de(pid, titree=False, u=None):
    """the main window of the process pid: of its visible top-level windows (titree: with a title, not an IME's), the
    largest with no owner and not a tool window, not a console (keep_front.main_window; the first one listed could be
    DOSBox's console or a popup of Godot's), or None"""
    import ctypes, ctypes.wintypes as wt
    u = u or tnre.u32
    u.GetWindow.restype = ctypes.c_void_p
    u.GetWindow.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    u.GetWindowLongW.argtypes = [ctypes.c_void_p, ctypes.c_int]
    trouve = []

    @ctypes.WINFUNCTYPE(wt.BOOL, ctypes.c_void_p, ctypes.c_void_p)
    def cb(h, _):
        q = wt.DWORD(); u.GetWindowThreadProcessId(h, ctypes.byref(q))
        if q.value == pid and u.IsWindowVisible(h):
            t = ctypes.create_unicode_buffer(256); u.GetWindowTextW(h, t, 256)
            c = ctypes.create_unicode_buffer(256); u.GetClassNameW(h, c, 256)
            r = wt.RECT(); u.GetWindowRect(h, ctypes.byref(r))
            trouve.append((h, t.value, c.value, max(0, r.right - r.left) * max(0, r.bottom - r.top),
                           bool(u.GetWindow(h, 4)), bool(u.GetWindowLongW(h, -20) & 0x80)))   # (GW_OWNER, WS_EX_TOOLWINDOW)
        return True
    u.EnumWindows(cb, 0)
    return keep_front.main_window(trouve, titree)


def devant():
    global devant_t, devant_hw, devant_dos
    import ctypes, ctypes.wintypes as wt
    u = tnre.u32
    u.GetWindow.restype = ctypes.c_void_p
    u.GetWindow.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    u.GetWindowLongW.argtypes = [ctypes.c_void_p, ctypes.c_int]
    u.IsWindow.argtypes = [ctypes.c_void_p]
    u.SetWindowPos.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint]
    devant_t = time.time()
    if devant_hw is None or not u.IsWindowVisible(devant_hw):
        devant_hw = fenetre_de(viewer.pid)
    if devant_dos is None or not u.IsWindow(devant_dos):
        devant_dos = fenetre_de(g.pid, True)
    fg = u.GetForegroundWindow()
    if devant_hw is None: return
    q = wt.DWORD(); t_fg = u.GetWindowThreadProcessId(fg, ctypes.byref(q)) if fg else 0
    # DOSBox's process has the focus (or nobody, as a window is being made again): Uplink's taken back. Another
    # application in front: left alone
    fg_dos = bool(fg) and fg != devant_hw and q.value == g.pid
    dos_vu = devant_dos is not None and u.IsWindowVisible(devant_dos)
    act = garde_devant.step(devant_t, devant_hw, devant_dos if dos_vu else None, fg_dos,
                            dos_vu and keep_front.over(devant_hw, devant_dos, lambda h: u.GetWindow(h, 3)),   # (GW_HWNDPREV)
                            dos_vu and bool(u.IsIconic(devant_dos)), bool(u.IsIconic(devant_hw)), not fg)
    if 'restack' in act:                      # DOSBox right under Uplink, at its place: no move, no size, not activated
        # (posted to DOSBox's thread, SWP_ASYNCWINDOWPOS: the bridge's loop never waits on DOSBox's window, busy
        # resetting itself at a video mode change; under barre_loop's lock; refused: kept off a while, keep_front.py)
        if not keep_front.restack(u, devant_dos, devant_hw, ctypes.c_void_p):
            garde_devant.refused(devant_t)
    if 'activate' in act:
        t_moi = tnre.k32.GetCurrentThreadId()
        if t_fg: u.AttachThreadInput(t_moi, t_fg, True)
        u.BringWindowToTop(devant_hw); u.SetForegroundWindow(devant_hw)
        if t_fg: u.AttachThreadInput(t_moi, t_fg, False)


# Uplink's window over the taskbar while it fills its screen and is in front (see above: devant). Windows does not
# always take Godot's fullscreen window for a fullscreen application, and the taskbar ("always on top") stayed over
# the bottom of the picture. In front: above the "always on top" windows; another window in front: ordinary again.
def barre_loop():
    import ctypes, ctypes.wintypes as wt
    u = ctypes.windll.user32
    u.SetWindowPos.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint]
    u.MonitorFromWindow.restype = ctypes.c_void_p
    u.MonitorFromWindow.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    u.GetMonitorInfoW.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    u.GetWindowLongW.argtypes = [ctypes.c_void_p, ctypes.c_int]
    u.GetWindow.restype = ctypes.c_void_p
    u.GetWindow.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    u.GetShellWindow.restype = ctypes.c_void_p

    def bureau(h):                                      # (explorer's desktop: never put Uplink under it, keep_front.py)
        c = ctypes.create_unicode_buffer(64)
        u.GetClassNameW(h, c, 64)
        return h == u.GetShellWindow() or c.value in keep_front.DESKTOP_CLASSES

    class MI(ctypes.Structure):
        _fields_ = [('cbSize', wt.DWORD), ('rcMonitor', wt.RECT), ('rcWork', wt.RECT), ('dwFlags', wt.DWORD)]
    sous = keep_front.UnderLog(lambda m: print(m, flush=True))   # (Uplink put under another window: keep_front.py)
    hw = None
    while True:
        time.sleep(0.25)
        try:
            if viewer is None or viewer.poll() is not None: return
            if hw is None or not u.IsWindowVisible(hw):
                hw = fenetre_de(viewer.pid, u=u)                         # (its main window, not a popup of Godot's)
                if hw is None: continue
            r = wt.RECT(); u.GetWindowRect(hw, ctypes.byref(r))
            mi = MI(); mi.cbSize = ctypes.sizeof(MI)
            if not u.GetMonitorInfoW(u.MonitorFromWindow(hw, 2), ctypes.byref(mi)): continue
            m = mi.rcMonitor
            plein = r.left <= m.left and r.top <= m.top and r.right >= m.right and r.bottom >= m.bottom
            fg = u.GetForegroundWindow()
            veut = plein and fg == hw
            # (another application in front, the launcher after an Alt+Tab: Uplink put right under it, not over it.
            # The game's window or Uplink's own: not, devant() deals with those)
            q = wt.DWORD()
            if fg: u.GetWindowThreadProcessId(fg, ctypes.byref(q))
            autre = fg if fg and q.value not in (g.pid, viewer.pid) else None
            # (no move, no size, never activated; its flag read and set under devant's lock: keep_front.py)
            # (and every turn while that window is under Uplink: a turn on the Alt+Tab switcher had left it over)
            if keep_front.set_topmost(u, hw, veut, ctypes.c_void_p, fg=autre, prev=lambda h: u.GetWindow(h, 3),
                                      desk=bureau):
                # (said: the program of the window brought in front (its exe's name, never the window's title: a
                # title can hold a mail's subject or a name, and host logs go into bug reports) and its class, at most
                # once every 5 s)
                nom = ''
                hp = ctypes.windll.kernel32.OpenProcess(0x1000, False, q.value)
                if hp:
                    b = ctypes.create_unicode_buffer(260); n = ctypes.c_ulong(260)
                    if ctypes.windll.kernel32.QueryFullProcessImageNameW(hp, 0, b, ctypes.byref(n)):
                        nom = os.path.basename(b.value)
                    ctypes.windll.kernel32.CloseHandle(hp)
                c = ctypes.create_unicode_buffer(256); u.GetClassNameW(autre, c, 256)
                sous.say(time.monotonic(), nom, c.value)
        except Exception:
            pass


if viewer is not None and 'TN_POS' not in os.environ:      # (not the tests' windows, kept off screen)
    threading.Thread(target=barre_loop, daemon=True).start()
import atexit
guest = None
# online: views a second to the guest at most, 40, or the launcher's coop_view_hz (41 to 120, with the host's window's
# coop_rate.gd: a fast link; unproven in a real session, off unless set)
try:
    COOP_VIEW_HZ = min(120.0, max(40.0, float(os.environ.get('TN_COOP_VIEW_HZ') or 40)))
except ValueError:
    COOP_VIEW_HZ = 40.0
if '--guest' in sys.argv or '--guest-remote' in sys.argv:   # coop (TN+ Coop build): a teammate played by a second player
    import coop_guest                           # (--guest-remote: online, through the host window's Steam link)
    guest = coop_guest.Guest(g, A_MASTER, A_PID, NENT, EYE, SENS_X, fov_now, s, remote='--guest-remote' in sys.argv,
                             view_hz=arg('--view-hz', COOP_VIEW_HZ),   # online: views a second to the guest
                             versus='--versus' in sys.argv,     # 1v1 (Terra Nova Coop's mode)
                             eye_fixed='--eye' in sys.argv, oeil=OEIL)   # (his suit's eye: the game's, as the host's)
    guest.hud_src, guest.post_key, guest.fov_rest = (lambda: hud_last), (post_key if PLAY else None), fov_rest
    guest.game_key = cle_invite               # (his "Call dropship": the host's own key, coop_keys.py)
# (here and no sooner: it reads guest and curseur. Started above them, it ended on its first picture when Uplink was
# started on a game already in a mission, on a busy PC: no cockpit at all, 22/12/2026)
if HUD:
    threading.Thread(target=hud_loop, daemon=True).start()
atexit.register(cursor_restore)
atexit.register(maj_lacher)               # (a Shift still down when the bridge stops: the player would bound on)
atexit.register(courir_fin)               # (the run: the suit's own pace and the Bound back)
atexit.register(photo_fin)                # (a mission paused for the photo mode: resumed)
# The squad's routes: the game's route finder prices each step by its slope from a table of 40 words, and that table
# jumps from 20 to 60 at 22.6 degrees: a slope the suits walk down without trouble costs fifteen times flat ground, and
# the teammates called back went round the hill (75 units for 22, measured). The table here rises evenly instead (the
# first ten prices and the slopes the game refuses are its own). It prices every unit's routes, the enemy's too.
# On unless TN_ROUTES=0 (the launcher's Squad page). Off for a day on 06/12/2026 when the game closed by itself in play:
# that was Terra Nova Plus's terrain (fixed in 1.2.10), not this table.
ROUTE_OLD = struct.pack('<40H', *([4] * 6 + [8, 12, 16, 20] + list(range(60, 102, 2)) + list(range(101, 110))))
ROUTE_NEW = ROUTE_OLD[:20] + struct.pack('<30H', *[24 + 3 * i for i in range(30)])
route = {'adr': 0}
TCAM_TABLE = os.environ.get('TN_TCAM_TABLE', '1') != '0'     # (the target camera aimed from the table: see 'SUBV')
def routes_set(on):
    """the slope prices of the route finder: softened (on) or the game's own; found by their content, any edition"""
    try:
        if not route['adr']:
            mem = g.read(0x340000, 0x40000)
            i = mem.find(ROUTE_OLD)
            if i < 0: i = mem.find(ROUTE_NEW)       # (a bridge stopped dead left its table)
            if i < 0: return False
            route['adr'] = 0x340000 + i
        if g.read(route['adr'], 80) in (ROUTE_OLD, ROUTE_NEW):
            g.write(route['adr'], ROUTE_NEW if on else ROUTE_OLD)
            return True
    except BaseException:
        pass
    return False


routes_set(os.environ.get('TN_ROUTES', '1') != '0')
atexit.register(lambda: routes_set(False))
# Units that get stuck (unit_fix.py): soldiers never stand on trees and bushes, the player's squadmates go through
# them; off unless asked for: two sidesteps before the stuck check's jump, formation places twice as far apart. Code
# written once per DOSBox session before its first mission and never taken out (the game's dynamic core keeps what it
# translated); the bridge's exit only turns the plants patch off.
# Host / solo only: not with a co-op guest, not while the game records or plays a demo (its AI as recorded).
# TN_UNIT_PLANTS = 0: not installed; TN_UNIT_UNSTICK / TN_UNIT_SPACING = 1: installed; TN_UNIT_SQUAD = 0: the squad as the others.
import unit_fix
if guest is None and not os.environ.get('TN_DEMO'):
    unit_fix.install(g)
else:
    unit_fix.disable(g, 'co-op guest' if guest is not None else 'demo')   # (P1 off if an earlier bridge left it on)
if not RUN: courir_fin()                  # (a bridge with the run on, stopped dead, left the Bound off: free again)
atexit.register(lambda: guest and guest.tag.restore())   # coop: the pilot's own name back in the game
atexit.register(lambda: guest and guest.run.back())       # coop: the guest's suit at its own pace again (coop_run.py)
atexit.register(lambda: guest and guest.crouch.drop())    # ... and standing again (coop_crouch.py)
atexit.register(lambda: guest and guest.task.drop())      # ... and his brain's stuck mark put back (coop_task.py)
import coop_guard                         # coop: TN+ coop's switch off as the bridge starts and ends (a bridge gone with
coop_guard.release(g, 'bridge start')     # a guest on left his teammate in the cave's hands, its AI off; only where
atexit.register(lambda: coop_guard.release(g, 'bridge exit'))   # the cave is)
if viewer is not None:                    # le jeu ferme (lecture ratee) ou le pont arrete : le visualiseur aussi
    atexit.register(lambda: viewer.poll() is None and viewer.terminate())
atexit.register(tnre.quiet)               # (last: runs first; a game gone, the handlers above read None as they expect)
# The game's window out of sight while Uplink draws the mission (game_window.py: on a small graphics chip, showing it
# slows the whole game down). TN_HIDE_WINDOW = auto (only where that is measured), 1 (always), 0 (never: the launcher
# says so for a game it did not start). Not without Uplink's own window in front of it. launcher_mark: the name of what
# each open launcher of that folder holds ('': not a game of its); all of them closed before Uplink's window, none is there
# to close the game with it: see the end of the loop
gw, launcher_mark = None, ''
if PLAY and viewer is not None and os.environ.get('TN_HIDE_WINDOW', 'auto') != '0':
    launcher_mark = os.environ.get('TN_LAUNCHER', '')
    try:
        gw = game_window.GameWindow(win, g.pid, '1' if os.environ.get('TN_HIDE_WINDOW') == '1' else 'auto',
                                    log=lambda m: print(m, flush=True), quiet=bool(DEMO), after=lambda: (launcher_mark, viewer.pid))
        atexit.register(gw.close)
    except Exception as ex:
        print('game window: off: %r' % (ex,), flush=True)


def gw_off(ex):
    """a fault in it: the window given back, and left alone for the rest of this game"""
    global gw
    w, gw = gw, None
    print('game window: off: %r' % (ex,), flush=True)
    if w is not None: threading.Thread(target=w.close, args=(60.0,), daemon=True).start()


if PLAY:
    cursor_repare()
menu_beat = time.time()
if HUD:
    threading.Thread(target=menu_loop, daemon=True).start()
u16 = lambda a: struct.unpack('<H', g.read(a, 2))[0]
s16 = lambda a: struct.unpack('<h', g.read(a, 2))[0]
i32 = lambda a: struct.unpack('<i', g.read(a, 4))[0]


# The main view's eye, from the player's entity (dx, dy, dz). The game's routine 0x27ec90 (EN) puts it on the line
# from the pelvis to the neck of the player's suit (joints 8 and 9 of its record, kept up to date even for the suit
# it is seen from), past the neck by k times that length, k by the suit (dword +0xDE, table 0x27ec64), then adds
# [0x38FB1C] to z. The torso leans forward, so the eye is a little ahead of the entity (0.019 standing, about 0.07
# crouched), 0.397 above it for a heavy suit. --eye N: that height straight above the entity for every suit.
EYE_AUTO = '--eye' not in sys.argv
oeil_vu = [(0.0, 0.0, EYE)]
EYE_K = {0: 0x4D65, 1: 0x5D17, 2: 0x4771, 10: 0x50D7}   # other suits (3-9, above 10, negative): 0x5174
import eye_hold
oeil_tenu = eye_hold.EyeHold()


def oeil(e, z):
    if not EYE_AUTO: return (0.0, 0.0, EYE)
    try:
        nf = u16(e + 3)
        S = SOLDATS + nf * 0x582
        k = EYE_K.get(i32(S + 0xDE), 0x5174)
        j8 = struct.unpack('<3i', g.read(S + 0x1AF + 8 * 12, 12))
        j9 = struct.unpack('<3i', g.read(S + 0x1AF + 9 * 12, 12))
        ent = struct.unpack('<3i', g.read(e + 0x0F, 12))
        oe = [j9[i] + (((j9[i] - j8[i]) * k) >> 16) for i in range(3)]
        oe[2] += d32(OEIL)
        d = tuple((oe[i] - ent[i]) / 65536 for i in range(3))
        torse = math.dist(j8, j9) / 65536
        if (nf <= 200 and 0.10 < torse < 0.45 and max(abs(j8[0] - ent[0]), abs(j8[1] - ent[1])) < 0.01 * 65536
                and math.hypot(d[0], d[1]) < 0.15 and 0.15 < d[2] < 0.9):
            # (else: the last good one, a record being rewritten; kept while the suit keeps its place, heading and
            # pitch: eye_hold.py)
            oeil_vu[0] = oeil_tenu.take(e, (ent, u16(e + 0x1B), s16(A_PITCH)), d)
    except BaseException:
        pass
    return oeil_vu[0]


def tangage():
    # tangage de la vue principale : le jeu y copie celui de la tete, calcule la pente du sol (un appel), puis l'y
    # ajoute. Lu entre les deux (sur une pente : une lecture sur quelques milliers), la vue sautait d'une image de la
    # pente (2-3 deg, au repos aussi) : egal a la tete, il prend la pente que le jeu va ajouter
    cam = s16(A_CAMPITCH)
    if A_PENTE is not None and cam == s16(A_PITCH) and not g.read(A_DRAPEAU, 1)[0] & 2:
        cam = ((cam + s16(A_PENTE) + 0x8000) & 0xffff) - 0x8000
    return cam


def camera_mort():
    # The death camera: once the player's suit has burst, the game's main view rides its flying torso piece until the
    # mission ends (~5 s; the dword stays set until the next mission loads). 0x2822f0: per axis P + (3 (P - Q)) / 5
    # (idiv: toward zero) from the piece's two points P, Q; 0x28236c: heading atan2(vy, vx) + 180 deg, pitch
    # -atan2(vz, horizontal) from its velocity; no eye, no head turn, no slope; [0x38FB1C] added to z. The shake (a
    # hit) on top, as the game: its saved final camera when it is that view's within 0x800. None: not dead (or values
    # that make no sense: the normal view)
    if A_DEATH is None: return None
    d = d32(A_DEATH) & 0xffffffff
    if not d: return None
    try:
        P = struct.unpack('<3i', g.read(d, 12))
        Q = struct.unpack('<3i', g.read(d + 12, 12))
        v = struct.unpack('<3i', g.read(A_VEC, 12))
    except BaseException:
        return None
    if not (all(abs(p - q) < 2 * 65536 for p, q in zip(P, Q)) and all(-256 * 65536 <= c < 768 * 65536 for c in P[:2])):
        return None
    c = [p + (abs(3 * (p - q)) // 5) * (1 if p >= q else -1) for p, q in zip(P, Q)]
    h = (math.atan2(v[1], v[0]) + math.pi) % (2 * math.pi)
    t = math.atan2(v[2], math.hypot(v[0], v[1]))         # (sent as the bridge's pitch: positive = up)
    if A_SAVH is not None:
        savh = u16(A_SAVH)
        if abs(((savh - round(h / (2 * math.pi) * 65536) + 0x8000) & 0xffff) - 0x8000) <= 0x800:
            h, t = savh / 65536 * 2 * math.pi, -s16(A_SAVP) / 65536 * 2 * math.pi
    return (c[0] / 65536, c[1] / 65536, (c[2] + d32(OEIL)) / 65536, h, t)


# The game left by its Exit: DOS is back (the edition's own text menu, "Press a number key", behind Uplink). Seen by
# the BIOS video mode (0x449 of DOS's memory): text (3) for a good second after a graphics mode was seen (at the very
# start the game's loader is still in text mode). The bridge stops then, and the launcher closes the game's window.
# The game's illegal memory accesses (illegal_watch.py: DOSBox's stderr.txt followed, read only): said in the log as
# they happen, with what the bridge knows of the moment, and the game's memory saved once. TN_ILLEGAL_WATCH=0: none
# of it. Its step: with the video mode's read below (4 times a second; it looks at the file twice a second).
ecran_vu = [None, time.time()]             # (the BIOS video mode last read, since when)


def faute_ctx():
    """what the bridge knows as the game's first illegal access is seen: asked once a burst, a few small reads"""
    out, now = [], time.time()

    def dit(f):
        try:
            out.append(f())
        except Exception as ex:               # (not BaseException: a game gone ends the bridge as elsewhere)
            out.append('not read (%s)' % type(ex).__name__)

    dit(lambda: '%s, mission file %s, the game\'s clock last moved %s' % (
        'in a mission' if en_mission_jeu() else 'not in a mission', fichier_mission() or 'not known',
        ('%.1f s ago' % (now - clk_vu_t)) if globals().get('clk_vu_t') else 'not yet'))

    def ecran():
        mf = globals().get('m_frame')
        fr = ('%d x %d' % struct.unpack('<hh', g.read(mf, 4))) if mf else 'not known'
        return 'video mode %s for %.1f s, the game\'s frame %s, Uplink showing %s' % (
            ('%#x' % ecran_vu[0]) if ecran_vu[0] is not None else '?', now - ecran_vu[1], fr,
            'the game\'s own screen' if curseur.get('menu') else 'its 3D view')
    dit(ecran)
    w = getattr(g, 'last_write', None)
    out.append(('the bridge\'s last write to the game: %#x (%d bytes), %.3f s before' % (w[0], w[1], now - w[2]))
               if w else 'the bridge has written nothing to the game')
    if PLAY and globals().get('fail_box'):
        dit(lambda: 'game box open %s, game pause shown %s; now: %s' % (
            'yes' if getattr(menu_step, 'box_dit', False) else 'no', 'yes' if getattr(menu_step, 'pause_dit', False) else 'no',
            fail_box.describe(g.read, A_PAUSE, BOX_DIALOG, FAIL_BOX, CARTE_VUE)))
    dit(derniers_mots)
    return out


def faute_fin_mission():
    """no mission is played but the game's clock (a mission's: it stands still in the menus) moved less than 5 s ago:
    a mission has just ended (illegal_watch.py: the game's known reads of its freed click zones then)"""
    return not en_mission_jeu() and bool(clk_vu_t) and time.time() - clk_vu_t < 5.0


faute = None
try:
    import illegal_watch
    faute = illegal_watch.IllegalWatch(context=faute_ctx, read=g.snapshot, end_of_mission=faute_fin_mission, french=FR)
    atexit.register(faute.close)               # (a burst still going as the bridge ends: summed up; no read of the game)
except Exception as ex:
    print('illegal watch: %r' % (ex,), flush=True)
# The 3D's index table cleaned once the game's Options screen has been drawn over it and left, in a mission or before
# one (options_clean.py: a mission's first frames read its pixels as vertex numbers). TN_OPTIONS_CLEAN=0: none of it.
opt_clean = None
try:
    import options_clean
    opt_clean = options_clean.OptionsClean(code, 0x200000, g.read, g.write, en_mission_jeu, lambda s: print(s, flush=True))
    print(opt_clean.describe(), flush=True)
except Exception as ex:
    print('options clean: %r' % (ex,), flush=True)
fin_t, fin_graph, fin_texte = 0.0, False, 0.0
n = 0
import bridge_beat                         # the loop's beat (bridge_beat.py)
fin_tour, sur_temps = bridge_beat.clock(), True
beat_st, reveil = bridge_beat.Beat(), None   # (the least wait grown with the work; when an early tick woke)
import coop_perf                          # (co-op: the host's game pictures a second and the loop's cost, coop_perf.py)
perf = coop_perf.CoopPerf(lambda *a: print(*a, flush=True))
while True:
    perf_t = time.perf_counter()
    beat_st.started(bridge_beat.clock())  # (the tick's work from here: bridge_beat.Beat)
    if opt_clean:
        try:
            opt_clean.step(time.time())
        except Exception as ex:               # (not BaseException: a game gone ends the bridge as elsewhere)
            print('options clean: %r' % (ex,), flush=True); opt_clean = None
    if time.time() - fin_t > 0.25:
        fin_t = time.time()
        md = g.read(0x449, 1)
        if md and md[0] != ecran_vu[0]: ecran_vu[0], ecran_vu[1] = md[0], fin_t
        if faute: faute.step(fin_t)
        if md and md[0] != 3:
            fin_graph, fin_texte = True, 0.0
        elif md and fin_graph:
            fin_texte = fin_texte or fin_t
            if fin_t - fin_texte > 1.2:
                print('the game has ended (back to DOS): closing', flush=True)
                sys.exit(0)
    pic_watch(d32(COPIES))
    pid = guest.host_id() if guest else u16(A_PID + 2)   # (never the guest's suit: coop_guest.host_entity)
    hud_me = pid
    e = A_MASTER + pid * 0x25
    for _ in range(3):                        # (the place and the clock of the same frame: read again if it ticked meanwhile)
        clk = d32(A_CLOCK)
        x, y, z = i32(e + 0x0F) / 65536, i32(e + 0x13) / 65536, i32(e + 0x17) / 65536
        if d32(A_CLOCK) == clk:
            break
    stamp = (pic[0], pic[1], clk)             # ('GTIM')
    if clk != clk_vu:
        clk_vu, clk_vu_t = clk, time.time()   # (the game's clock last moved: SKYO's still byte)
    if gw is not None:                        # (does the game run in slow motion? game_window.py)
        try: gw.clock(clk)
        except Exception as ex: gw_off(ex)
    eye = oeil(e, z)
    # cap de la vue principale = cap du joueur + tete, comme le jeu le calcule : la variable cap camera sert aussi aux
    # vues laterales (triple camera, cockpit) et la lire au mauvais moment faisait sauter la vue de 52 deg
    head = ((u16(e + 0x1B) + u16(A_HEADYAW)) & 0xffff) / 65536 * 2 * math.pi
    pitch = -tangage() / 65536 * 2 * math.pi           # le jeu : positif = vers le bas
    # entites du jeu (table de 0x25 octets) : classes 0 a 4 (decor, unites, vehicules, sondes, batiments), 5 = tirs
    # et 6 = eclats d'impact (ephemeres : envoyes seulement actifs)
    clk_tab = clk                             # (with a co-op guest: the table and the clock of the same frame, as above;
    for _ in range(3 if guest else 1):        # his view is stamped with it, coop_guest.py stamp. Read after clk, the
        clk_tab = d32(A_CLOCK) if guest else clk   # table was now and then a picture newer than its stamp)
        tab = g.read(A_MASTER, 0x25 * NENT)
        if not guest or d32(A_CLOCK) == clk_tab:
            break
    pic_tab = d32(COPIES)                     # (the game's picture of tab: POSE_PLACE)
    fx = sortes_29(tab)
    if fx != fx_prev:
        pk = b'FX29' + struct.pack('<H', len(fx)) + b''.join(struct.pack('<iB', *f) for f in fx)
        s.sendto(pk, ('127.0.0.1', 47821))
        if guest: guest.fx29(pk)               # (la fenetre de l'invite aussi)
        fx_prev = fx
    bm = rayons(tab)                          # the beams' two ends, before the entities; an empty packet at their end,
    if bm or beam_prev or time.time() - beam_t > 1.0:   # and every second (the viewer then knows the bridge sends them)
        beam_t = time.time()
        pk = b'BEAM' + struct.pack('<H', len(bm)) + b''.join(bm)
        if guest: pk = guest.beams(pk) or pk   # (the coop guest's window too; back with his gun's piece, which the
        s.sendto(pk, ('127.0.0.1', 47821))     # host's window draws as his does: coop_gun_flash.py)
    beam_prev = bool(bm)
    ec = eclairs(tab)                         # the SIR's lightning, and an empty packet at its end
    if ec or bolt_prev:
        pk = b'BOLT' + struct.pack('<H', len(ec)) + b''.join(ec[:2000])
        s.sendto(pk, ('127.0.0.1', 47821))
        if guest: guest.bolts(pk)              # (the guest's window too; online: coop_fx_relay.py)
    bolt_prev = bool(ec)
    db = debris(tab)                          # a blown-up building's pieces, and an empty packet at their end
    if db or debris_prev:
        pk = b'DEBR' + struct.pack('<H', len(db)) + b''.join(db)
        s.sendto(pk, ('127.0.0.1', 47821))
        if guest: guest.relay(pk, force=not db)   # (the guest's window too; online 10 a second, the last one always)
    debris_prev = bool(db)
    an = animations(tab)                      # the animated effects' frames, before the entities
    if an or anim_prev:
        pk = b'ANIM' + struct.pack('<H', len(an)) + b''.join(an)
        s.sendto(pk, ('127.0.0.1', 47821))
        if guest: guest.anims(pk)              # (the guest's window too; online: coop_fx_relay.py)
    anim_prev = bool(an)
    if FUM and time.time() - part_t > 0.016:  # the shots' dust: 60 times a second, an empty packet at its end and every second
        pts = poussieres(tab)
        if pts or part_prev or time.time() - part_sent > 1.0:
            part_sent = time.time()
            pk = b'PART' + struct.pack('<H', len(pts)) + b''.join(pts)
            s.sendto(pk, ('127.0.0.1', 47821))
            if guest: guest.dust(pk)           # (the coop guest's window too)
        part_prev, part_t = bool(pts), time.time()
    body = []
    if time.time() - allure_t > 0.25:          # each soldier's walk (the viewer: GAIT), 4 times a second (its stance
        allure_t = time.time()                 # changes); its own bone lengths (SLEN) and arms every second
        tl, al, vus = tailles(tab)
        # how tall the game draws a suit (pixels at 1 unit): from the ones it has just drawn, their size on its screen
        # (dword +5 of the suit's record, set by its draw 0x29C508, which picks the pose's detail from it) x how far
        # ahead of the player they are / their height (torso + legs); sent with GAIT, 0 until one is seen
        if 0 <= pid < NENT:
            px, py = struct.unpack_from('<ii', tab, 0x25 * pid + 0x0F)
            pc = struct.unpack_from('<H', tab, 0x25 * pid + 0x1B)[0] / 65536 * 2 * math.pi
            ech = []
            for i, vu, haut in vus:
                ex, ey = struct.unpack_from('<ii', tab, 0x25 * i + 0x0F)
                loin = ((ex - px) * math.cos(pc) + (ey - py) * math.sin(pc)) / 65536
                if vu >= 8 and loin > 2.0 and i != pid: ech.append(vu * loin / haut)
            if ech: echelle_vue = sorted(ech)[len(ech) // 2]
        if al:
            pk = b'GAIT' + struct.pack('<H', len(al)) + b''.join(al) + struct.pack('<f', echelle_vue)
            s.sendto(pk, ('127.0.0.1', 47821))
            if guest: guest.relay(pk)          # (the coop guest's window too)
    if time.time() - taille_t > 1.0:
        taille_t = time.time()
        if tl:
            pk = b'SLEN' + struct.pack('<H', len(tl)) + b''.join(struct.pack('<i6f', i, *v) for i, v in tl)
            s.sendto(pk, ('127.0.0.1', 47821))
            if guest: guest.relay(pk)          # (the coop guest's window too)
        ba = bras(tab)
        if ba:
            pk = b'ARMS' + struct.pack('<H', len(ba)) + b''.join(struct.pack('<iB', i, m) for i, m in ba)
            s.sendto(pk, ('127.0.0.1', 47821))
            if guest: guest.relay(pk)
    piles = decor = None
    chauds_vus = set()
    body_at = {}                              # entity -> its place in body (a suit posed below gets its pose's place)
    for i in range(NENT):
        o = 0x25 * i
        if tab[o + 1] > 6 or (tab[o + 1] >= 5 and tab[o] == 0): continue
        ex, ey, ez = struct.unpack_from('<iii', tab, o + 0x0F)
        if ex == 0 and ey == 0: continue
        eh = struct.unpack_from('<H', tab, o + 0x1B)[0] / 65536 * 2 * math.pi
        if tab[o + 1] == 6 and tab[o + 2] in (28, 29):   # poussiere : le cap porte le champ que le jeu retire au
            eh = float(struct.unpack_from('<H', tab, o + 7)[0])   # hasard (il disperse ses points autour d'elle)
        if tab[o + 1] == 6 and tab[o + 2] == 33:     # morceau d'armure : le cap porte l'armure du soldat mort
            if piles is None: piles = armures_piles()
            eh = float(armure_pile(i, struct.unpack_from('<H', tab, o + 3)[0], piles))
        actif = 1 if tab[o] else 0
        if tab[o + 1] == 6 and actif and FUM and tab[o + 2] not in (28, 29, 31, 32, 33):
            # an animated effect the game holds "hot" (flag 0x40 at +0x2A of its record, set where it is born: 0x28C860,
            # 0x28C9B6, 0x28BDBD): full bright, and through table 62 in infrared (its sprite draw 0x29BE78) -> bit 2.
            # Read twice per effect; an older viewer only tests this value against 0.
            cle = (i, struct.unpack_from('<H', tab, o + 3)[0])
            ch = FX_CHAUD.get(cle)
            if ch is None or ch[1] < 2:           # (read twice: the first may fall between its birth and its flag)
                if len(FX_CHAUD) > 2000: FX_CHAUD.clear()
                r = g.read(FUM['REC'] + cle[1] * 0x2C + 0x2A, 1)
                ch = FX_CHAUD[cle] = (bool(r and r[0] & 0x40), 1 if ch is None else 2)
            chauds_vus.add(cle)
            if ch[0]: actif |= 4
        if tab[o + 1] == 0 and actif and DECOR_ETAT is not None:   # decor : touche une fois -> bit 1 (sa souche)
            if decor is None: decor = g.read(DECOR_ETAT - 6, 256 * 9)
            nd = struct.unpack_from('<h', tab, o + 3)[0]
            if 0 <= nd < 256 and decor[9 * nd + 6]: actif |= 2
        body_at[i] = len(body)
        body.append(struct.pack('<4i4f', i, tab[o + 1], tab[o + 2], actif, ex / 65536, ey / 65536, ez / 65536, eh))
    for cle in [c for c in FX_CHAUD if c not in chauds_vus]: del FX_CHAUD[cle]
    # the main view through the player's drone (see VUE_ENT)
    vue = u16(VUE_ENT)
    sonde = vue != pid and 0 < vue < NENT and bool(tab[0x25 * vue]) and tab[0x25 * vue + 1] == 3
    # the cockpit's panels: one that shows the HUD's own view (mode 8) has swapped with it what it showed, the
    # drone's view (sonde) or the map
    pan = g.read(PANNEAUX, 0x70)
    pmode = [pan[0x12 + 32 * k] for k in range(3)]
    echange = next((k for k in range(3) if pmode[k] == 8), None)
    carte_hud = echange is not None and not sonde
    echange_hud = echange is not None
    if sonde: vues.pop(3, None)                   # (the drone's panel shows one or the other)
    if echange is None: vues.pop(4, None)
    if PORTEES:                               # what the game draws, every frame (its table re-read every 2 s)
        if time.time() - portees_t > 2.0:
            portees_t, portees_tab = time.time(), g.read(PORTEES, 9 * 128)
            if not any(portees_tab): portees_tab = b''   # (not loaded yet: all drawn, not none, see portee)
        ou = vue if sonde else pid
        if 0 <= ou < NENT:
            k = (u16(A_ZOOM + 0x18) + 0x100) >> 11 if A_ZOOM else 4
            s.sendto(b'DRAW' + struct.pack('<H', NENT) + portee(tab, *struct.unpack_from('<ii', tab, 0x25 * ou + 0x0F), k,
                     portees_tab), ('127.0.0.1', 47821))
    # animation des soldats : le jeu calcule a chaque image les 16 articulations de chaque armure affichee (fiche
    # soldat n = mot a +3 de l'entree, articulations a +0x1AF) ; envoyees dans le repere du soldat (droite, haut,
    # avant ; sol sous les pieds), comme les poses figees du visualiseur (poses.py), apres la hauteur de ses pieds
    joints = []
    refs = []
    figees = []                                   # armures que le jeu n'anime pas (loin) : pas de pose (voir MARCHE_LOIN)
    animees = {}
    tab_j, lus = articulations(tab)
    for i in range(NENT):
        o = 0x25 * i
        if not tab[o] or tab[o + 1] != 1: continue      # (le joueur aussi : il se voit dans les vues annexes)
        if i not in lus or not tab_j[o] or tab_j[o + 1] != 1: continue
        nf = struct.unpack_from('<H', tab, o + 3)[0]
        if nf > 200: continue
        jr = lus[i]
        j = [struct.unpack_from('<3i', jr, 12 * k) for k in range(16)]
        x0, y0 = struct.unpack_from('<ii', tab_j, o + 0x0F)
        mech = tab[o + 2] == 9                     # le mech (type 9, squelette 886) : 10 articulations, grande foulee
        used = j[:10] if mech else j
        if not mech:                              # (le joueur aussi : le jeu n'anime pas sa propre armure, vue de
            figees.append(i)                          # l'interieur ; son ombre et les vues annexes) retiree plus bas si le jeu l'anime
        if any(v == (0, 0, 0) for v in used):
            continue
        # pas affiche par le jeu : articulations pas a jour (Godot etirerait le maillage en gros bloc noir). Avant :
        # toutes a moins de 0,45 du centre, ce qui ecartait toujours les armures lourdes (plus grandes : jamais
        # animees). Maintenant : a jour si elles ont change depuis le tour precedent ou si l'unite n'a pas bouge,
        # dans une limite large (2 pour le mech et les lourdes, 1 sinon) ; la premiere fois, l'ancienne regle
        prev = joints_prev.get(i)
        joints_prev[i] = (jr, x0, y0)
        if not mech:
            # the knees, shoulders, elbows and hands are written only while the game draws the suit: the same bytes as
            # before with the suit somewhere else = it moved undrawn (out of the game's view or range), its pose is not
            # the game's any more, until the game writes them again. (The whole record was compared: the toes, ankles,
            # hips, pelvis and neck, rewritten every picture, always differed, the test never held; the viewer told by
            # bone lengths instead, which the Hog clones' legs, of no fixed length, never passed: they stood as statues)
            if prev is None: perimees.discard(i)
            elif dessinees(prev[0]) != dessinees(jr): perimees.discard(i)
            elif (prev[1], prev[2]) != (x0, y0): perimees.add(i)
            if i in perimees:
                continue
        lim = (2.0 if mech or tab[o + 2] in LOURDES else 1.0) * 65536
        # (a walker's knees are written only while the game draws it: one it does not draw keeps the ones it last drew,
        # up to 3 units off as it walks on. Left out of the distance tests, they no longer hold back its pose, legs and
        # all; the viewer puts them back from its hips and ankles, _mech_knees)
        checked = [v for k, v in enumerate(used) if k not in (4, 5)] if mech else used
        if any(math.hypot(v[0] - x0, v[1] - y0) > lim for v in checked):
            continue
        if not mech:                                  # squelette etire : le jeu ne pose plus l'armure (vue dezoomee,
            hz = max(v[2] for v in used) - min(v[2] for v in used)          # articulations laissees en route : 1,2 a 1,8
            larg = max(math.hypot(v[0] - used[0][0], v[1] - used[0][1]) for v in used)   # de large pour 0,5 de haut ;
            if larg > 1.4 * hz + 0.15 * 65536:        # posee : 0,1 a 0,5 de large, ~0,43 de haut)
                continue
            if hz > (0.95 if tab[o + 2] in LOURDES else 0.6) * 65536:   # ou etire en hauteur (immobile apres un dezoom :
                continue                              # 0,73 de haut pour 0,10 de large ; posee : 0,38 a 0,48)
            # longueur des os : le jeu recrit a chaque image orteils, chevilles, hanches, bassin et cou (0-3, 6-9), meme
            # d'une armure qu'il ne dessine pas, mais laisse genoux, epaules, coudes et mains (4, 5, 10-15) la ou il l'a
            # dessinee : les os entre les deux s'allongent quand elle marche (jusqu'a 1,27 pour 0,12 ; dessinee : 0,21 au
            # plus, meme lue entre deux images du jeu). Un os trop long : pas envoyee, la marche rejouee la prend
            os_max = (0.35 if tab[o + 2] in LOURDES else 0.25) * 65536
            bras_max = (0.35 if tab[o + 2] in LOURDES else 0.2) * 65536
            if any(math.dist(j[a], j[b]) > os_max for a, b in OS_JAMBES) or \
                    any(math.dist(j[a], j[b]) > bras_max for a, b in OS_BRAS):
                continue
        if prev is None:
            if any(math.hypot(v[0] - x0, v[1] - y0) > (0.9 if mech or tab[o + 2] in LOURDES else 0.45) * 65536 for v in checked):
                continue
        elif prev[0] == jr and (prev[1], prev[2]) != (x0, y0):
            continue                          # l'unite a bouge, ses articulations non : plus dessinee
        cap = struct.unpack_from('<H', tab_j, o + 0x1B)[0] / 65536 * 2 * math.pi
        av, dr = (math.cos(cap), math.sin(cap)), (-math.sin(cap), math.cos(cap))
        q = [((v[0] - x0) / 65536, (v[1] - y0) / 65536, v[2] / 65536) for v in j]
        sg = 1 if q[9][2] > q[8][2] else -1
        sol = min(w[2] * sg for w in q[:4])
        pose = [c for w in q for c in (w[0] * dr[0] + w[1] * dr[1], w[2] * sg - sol, w[0] * av[0] + w[1] * av[1])]
        joints.append(struct.pack('<if48f', i, sol * sg, *pose))
        if i != pid and i in body_at and tab_j is not tab and (not POSE_PLACE or joints_net[3] == pic_tab):
            # the suit where its pose was read (the same picture): a pose from a read before, on the entity's place
            # now, slid its planted feet forward until the next read
            bx, by, bz = struct.unpack_from('<iii', tab_j, o + 0x0F)
            body[body_at[i]] = body[body_at[i]][:16] + struct.pack('<4f', bx / 65536, by / 65536, bz / 65536, cap)
        # the limb drawer's reference vector of each of its 5 chains (record +0x26F, 12 bytes a chain: 0x2F7798 hands
        # skeleton +0x10 + 12 chain to 0x2F6C50, which picks each limb's view from it), in the same frame
        rv = struct.unpack('<15i', g.read(SOLDATS + nf * 0x582 + 0x26F, 60))
        refs.append(struct.pack('<if15f', i, -sg, *[c for k in range(5) for c in (
            (rv[3 * k] * dr[0] + rv[3 * k + 1] * dr[1]) / 65536, rv[3 * k + 2] * sg / 65536,
            (rv[3 * k] * av[0] + rv[3 * k + 1] * av[1]) / 65536)]))
        if i in figees:
            figees.remove(i)
            if i != pid:                              # (la pose figee du joueur n'apprend rien)
                animees[i] = (tab[o + 2], pose)
    # celles que le jeu anime apprennent la marche de leur type (debout seulement : pas accroupies ni a terre) ;
    # les autres la rejouent, posees sur leur entite (hauteur du jeu moins son decalage de dessin, comme ses pieds :
    # RESSIM 919, 9557 / 65536 pour une combinaison, 19660 / 65536 le marcheur, type 9)
    now_w = time.time()
    ou_unite = lambda i: (*(v / 65536 for v in struct.unpack_from('<ii', tab, 0x25 * i + 0x0F)),
                          struct.unpack_from('<H', tab, 0x25 * i + 0x1B)[0] / 65536 * 2 * math.pi)
    if animees and MARCHE_LOIN:
        hmax = max(max(p[1::3]) for _, p in animees.values())
        marche.learn({i: v for i, v in animees.items() if max(v[1][1::3]) > 0.8 * hmax}, ou_unite, now_w)
    for i in (figees if MARCHE_LOIN else []):
        o = 0x25 * i
        ux, uy, ucap = ou_unite(i)                 # (pas x, y : ceux de la camera, envoyes plus bas)
        # sa taille : la hauteur de sa derniere pose du jeu (articulations figees, mais a ses proportions)
        nf = struct.unpack_from('<H', tab, o + 3)[0]
        zs = [v / 65536 for v in struct.unpack('<48i', g.read(SOLDATS + nf * 0x582 + 0x1AF, 192))[2::3]] if nf <= 200 else []
        haut = max(zs) - min(zs) if zs and any(zs) else 0.0
        p = marche.pose(i, tab[o + 2], ux, uy, ucap, now_w, haut)
        if p:
            pieds = (struct.unpack_from('<i', tab, o + 0x17)[0] - (19660 if tab[o + 2] == 9 else 9557)) / 65536
            joints.append(struct.pack('<if', i, pieds) + p)
    if n % int(HZ * 5) == 0 and os.environ.get('TN_DEBUG_WALK'):
        print('marche : %d animees par le jeu, %d figees, %d rejouees' % (len(animees), len(figees),
              sum(1 for i in figees if i in marche.rep and marche.rep[i][2])), flush=True)
    if n % int(HZ * 5) == 0:
        marche.forget({i for i in range(NENT) if tab[0x25 * i] and tab[0x25 * i + 1] == 1})
    if JIT_F:                                 # (test only: TN_JITTER_BRIDGE, see guetter)
        JIT_F.write('B %.6f %.4f %d %d %.1f %d %d %s\n' % (time.perf_counter(), time.time(), clk, pic[0], 1000 * (time.time() - joints_net[2])
                    if joints_net else -1, jit_n[0], jit_n[1], ','.join(str(struct.unpack_from('<i', jb)[0]) for jb in joints)))
        jit_n[0] = jit_n[1] = 0
    arts = []
    fiches = {c: [] for c in FICHES_ART}
    for i in range(NENT):
        o = 0x25 * i
        if tab[o] and tab[o + 1] in FICHES_ART:
            nf = struct.unpack_from('<H', tab, o + 3)[0]
            if nf < 256: fiches[tab[o + 1]].append((i, nf))
    for c, lst in fiches.items():
        if not lst: continue
        b, p, d = FICHES_ART[c]
        top = max(nf for _, nf in lst)
        raw = g.read(b, p * top + d + 4)               # toutes les fiches de la classe d'un coup
        for i, nf in lst:
            a0, a1 = struct.unpack_from('<HH', raw, p * nf + d)
            if a0 or a1 or i in arts_vus:
                arts_vus.add(i)
                arts.append(struct.pack('<iHH', i, a0, a1))
    for _ in range(24):                   # vues annexes : leur point de vue, pris pendant leur dessin
        vp = g.read(VUEPT, 0x68)
        vx, vy, vz = (v / 65536 for v in struct.unpack_from('<3i', vp, 0))
        vi = struct.unpack_from('<H', vp, 0x5A)[0]           # l'entite de la vue (+0x5A)
        # celle du joueur : la camera de cible du panneau du bas a gauche (mode 0x15 : bouton viseur, une cible
        # verrouillee ; du joueur vers la cible, zoom = distance bornee a 1-16), sinon rien (tester la position la
        # confondait avec une vue annexe quand le joueur avancait, Z ; et ecartait une sonde posee a cote de lui)
        cible = vi == pid
        if sonde and vi == vue: continue      # (the drone: the main view now)
        # the player's own view, in the drone's panel while the drone has the main view: along his heading (and his
        # head's turn); the target camera, which is his too, looks at the target
        tete = False
        if echange is not None and cible:
            ecart = lambda a: abs(((struct.unpack_from('<H', vp, 0xC)[0] - a + 0x8000) & 0xffff) - 0x8000)
            tete = min(ecart(u16(e + 0x1B)), ecart(u16(e + 0x1B) + u16(A_HEADYAW))) < 0x100
        if cible and not tete and g.read(MODES, 1)[0] != 0x15: continue
        if cible and abs(vz - (z + d32(OEIL) / 65536 + 0.1875)) > 0.03 and not (TCAM_TABLE and
                abs(vz - (i32(e + 0x17) / 65536 + d32(OEIL) / 65536 + 0.1875)) <= 0.03): continue   # (une autre ecriture du joueur, a son
                                              # cap et 0,4 au-dessus de lui, se glisse entre : pas la camera de cible)
        if not 0 <= vi < NENT or not tab[0x25 * vi] or tab[0x25 * vi + 1] not in (1, 2, 3): continue
        # le jeu y ecrit lui-meme cap (+0xC) et tangage (+0x16, positif = vers le bas) de la vue (routine 0x275260 de
        # l'exe anglais : cap de l'unite + reglage du panneau + visee), hauteur = z de l'unite + [0x38FB1C] + 0,1875
        cap_v = struct.unpack_from('<H', vp, 0xC)[0] / 65536 * 2 * math.pi
        tang_v = -struct.unpack_from('<h', vp, 0x16)[0] / 65536 * 2 * math.pi
        # (the game puts every panel's view at the unit's z + [0x38FB1C] + 0.1875, whatever the suit: not at the
        # main view's eye. The height is that constant, not vz - ez_: two reads taken at different moments)
        haut_v = d32(OEIL) / 65536 + 0.1875
        panneau = (4 if tete else 2) if cible else (3 if tab[0x25 * vi + 1] == 3 else 1)
        zoom = 1.0 if panneau == 4 else d32(CAMS + (0xBA * 2 if panneau == 3 else 0)) / 65536
        if not 0.2 < zoom < 20: zoom = 1.0
        # garde l'ecart a l'unite (le point de vue n'est capte qu'au hasard du dessin : relu tel quel, la vue avancait
        # par saccades) ; la position est reprise a chaque tour dans la table, le cap de l'unite + l'ecart (la cible :
        # son cap tel quel, il vise la cible et non l'avant du joueur)
        ex_, ey_, ez_ = (v / 65536 for v in struct.unpack_from('<3i', tab, 0x25 * vi + 0x0F))
        ecap = struct.unpack_from('<H', tab, 0x25 * vi + 0x1B)[0] / 65536 * 2 * math.pi
        vues[panneau] = (time.time(), vi, vx - ex_, vy - ey_, haut_v, cap_v if panneau == 2 else cap_v - ecap, tang_v, zoom)
    # each view's panel: 0 left, 1 middle, 2 right (the player's own view, 4: in the panel that swapped with the HUD)
    ou = {1: 0, 2: 0, 3: 2, 4: 2 if echange is None else echange, 5: 0, 6: 1, 7: 2}
    sv = []
    # The target camera (2), on unless TN_TCAM_TABLE=0: aimed every tour from the table, as the game's routine 0x275260
    # aims it, from the player's x, y and z + its eye height to the locked target's x, y, z (its feet), the zoom its
    # distance kept within 1 to 16. Its viewpoint is caught only now and then, while the game draws the panel, and in
    # the air most catches failed the height test above: its heading and pitch, kept up to 0.4 s while the player rose
    # or fell, put the target off the middle and back again through a field of a few degrees, the panel shook (owner,
    # 12/12/2026). The catch now only says the panel shows it; kept 1.5 s while the panel is in that mode
    tlk = u16(LOCK_WORD) if 2 in vues else 0     # (sent with the panel either way: the viewer turns it, tcam_aim)
    if not (0 < tlk < NENT and tlk != pid and tab[0x25 * tlk]): tlk = 0
    tmode = TCAM_TABLE and tlk and g.read(MODES, 1)[0] == 0x15
    for k, v in vues.items():
        age = time.time() - v[0]
        if not tab[0x25 * v[1]]: continue
        if k == 2 and tmode and age <= 1.5:
            px_, py_, pz_ = (c / 65536 for c in struct.unpack_from('<3i', tab, 0x25 * v[1] + 0x0F))
            tx_, ty_, tz_ = (c / 65536 for c in struct.unpack_from('<3i', tab, 0x25 * tlk + 0x0F))
            dx_, dy_, dz_ = tx_ - px_, ty_ - py_, tz_ - (pz_ + v[4])
            dist = math.sqrt(dx_ * dx_ + dy_ * dy_ + dz_ * dz_)
            sv.append((k, (v[0], v[1], px_, py_, pz_ + v[4], math.atan2(dy_, dx_), math.atan2(dz_, max(dist, 0.001)),
                           min(max(dist, 1.0), 16.0))))
            continue
        if age > 0.4: continue
        if pmode[ou[k]] in (13, 14, 15): continue     # (its panel is one of the 360 view's now)
        # the drone's camera only while its panel shows it (mode 17; 16: LAUNCH DRONE, 18: its map, SELECT DESTINATION,
        # which came a second late: the camera was kept over it until its last capture was 0.4 s old and the viewer let go)
        if k == 3 and pmode[2] in (16, 18): continue
        ex_, ey_, ez_ = (c / 65536 for c in struct.unpack_from('<3i', tab, 0x25 * v[1] + 0x0F))
        ecap = struct.unpack_from('<H', tab, 0x25 * v[1] + 0x1B)[0] / 65536 * 2 * math.pi
        sv.append((k, (v[0], v[1], ex_ + v[2], ey_ + v[3], ez_ + v[4], v[5] if k == 2 else ecap + v[5], v[6], v[7])))
    autour = [k for k in range(3) if pmode[k] in (13, 14, 15)]
    cd = cadres() if sv or autour else []     # VUE : le panneau du bas le plus a gauche ; la sonde : le plus a droite
    cadre = lambda i: None if not cd else cd[0] if i == 0 else cd[-1] if i == 2 else (cd[1] if len(cd) >= 3 else None)
    if any(k == 2 and time.time() - v[0] > 0.4 for k, v in sv):
        c = cadre(0)
        fx0, fy0, fw, fh = struct.unpack('<4i', g.read(FX, 16))
        if c is None or (fx0 <= (c[0] + c[2]) // 2 < fx0 + fw and fy0 <= (c[1] + c[3]) // 2 < fy0 + fh):
            sv = [(k, v) for k, v in sv if not (k == 2 and time.time() - v[0] > 0.4)]
    # the 360 view: the player's view turned by each panel's heading (left, behind, right), his head with them
    # (the game's routine 0x275260 again: the unit's heading + the panel's + the head's, and the main view's pitch;
    # its height is every panel's, z + [0x38FB1C] + 0.1875, not the main view's eye;
    # the picture is then turned over, a mirror's: the viewer does it). Not in the full view (G: no cockpit, the
    # panels keep their mode and their frame, which then lies under the 3D window: the game draws none)
    if autour:
        fx0, fy0, fw, fh = struct.unpack('<4i', g.read(FX, 16))
        for k in autour:
            c = cadre(k)
            if c is None or (fx0 <= (c[0] + c[2]) // 2 < fx0 + fw and fy0 <= (c[1] + c[3]) // 2 < fy0 + fh): continue
            sv.append((5 + k, (0, pid, x, y, z + d32(OEIL) / 65536 + 0.1875, head + struct.unpack_from('<H', pan, 0x28 + 32 * k)[0] / 65536 * 2 * math.pi, pitch, 1.0)))
    # each view in its panel's frame (the player's own view is sent as 8 when its panel is not the drone's, which has
    # its own buttons); none: said too, the viewer takes them off
    sv = [(8 if k == 4 and ou[4] != 2 else k, v, cadre(ou[k])) for k, v in sv]
    rappel = any(k == 3 for k, v, c in sv) and g.read(RAPPEL, 1)[0] != 0
    sv = [(k | 0x80 if k == 3 and rappel else k, v, c) for k, v, c in sv]
    sv = [(k, v, c) for k, v, c in sv if c is not None]
    pk_sv = (b'SUBV' + bytes([len(sv)]) + b''.join(struct.pack('<Bi6f4h', k, v[1], *v[2:], *c) for k, v, c in sv)
             + struct.pack('<H', tlk if any(k == 2 for k, v, c in sv) else 0))
    s.sendto(pk_sv, ('127.0.0.1', 47821))
    if guest: guest.subv(pk_sv)               # (a guest who watches through his eyes: coop_guest.py subv)
    cam_h, cam_p = head, pitch
    # the main view's heading and pitch as the game drew them (its saved final camera: with the shake of a hit), when
    # the view is the player's own and not the death camera; a value off by more than the largest shake (0x800) is
    # one left from before (mission start, a reload): rebuilt then
    mort = camera_mort() if vue == pid and not CAM else None
    sav = None                                # (the saved camera's words, when it is this view's: look_band.py)
    if A_SAVH is not None and vue == pid and not mort:
        savh = u16(A_SAVH)
        if abs(((savh - u16(e + 0x1B) - u16(A_HEADYAW) + 0x8000) & 0xffff) - 0x8000) <= 0x800:
            cam_h, cam_p = savh / 65536 * 2 * math.pi, -s16(A_SAVP) / 65536 * 2 * math.pi
            sav = (savh, u16(A_SAVP))
    cam = (x + eye[0], y + eye[1], z + eye[2], cam_h, cam_p)
    # His look at once (own_look.gd, TN_OWN_LOOK=0: not). The game draws his mouse's turn a picture of its own later
    # (65 to 72 a second: the view turned by steps of 14 to 24 ms on a screen of 240 pictures a second, 05/12/2026).
    # The bridge writes his turn into the game itself ('M'): while his mouse moves (and 80 ms on), the view sent is
    # the game's heading and pitch as they are now, not as its last picture drew them, with his moves' totals taken so
    # far and what a mouse count turns; his window adds the moves it has sent since. With the mouse still: the game's
    # picture as ever (a hit's shake with it). His own view only (not the drone's, the death camera, a test camera).
    regard_cam = None
    if OWN_LOOK and PLAY and regard['tot'] is not None and vue == pid and not mort and not sonde and not CAM             and A_PENTE is not None:
        hp = s16(A_PITCH)
        u = 2 * math.pi / 65536
        # (the pitch: his head's as it is now with the ground's slope the game adds, see tangage; the camera's
        # own is the last picture's, a turn up or down would step back and forth)
        pv = hp if g.read(A_DRAPEAU, 1)[0] & 2 else ((hp + s16(A_PENTE) + 0x8000) & 0xffff) - 0x8000
        # (and after the 80 ms, while the game's camera keeps its saved values within its dead band: look_band.py)
        if bande_regard.live(time.time() - regard['t'] < 0.08, (round(head / u) & 0xffff, pv & 0xffff), sav):
            cam = (x + eye[0], y + eye[1], z + eye[2], head, -pv * u)
        regard_cam = b'HLK1' + struct.pack('<ii4f', regard['tot'][0], regard['tot'][1], SENS_X * u, SENS_Y * u,
                                           cam[4] - (PITCH_MAX - hp) * u, cam[4] + (hp - PITCH_MIN) * u)
    else:
        bande_regard.reset()                  # (not his own look now: nothing held over)
    cam_jeu = (x + eye[0], y + eye[1], z + eye[2], cam_h, cam_p)
    if mort:
        cam = cam_jeu = mort
    if sonde:
        # the drone's view as the game sets it (0x26952f): its entity's x, y, z, heading +0x1B and pitch +0x1D (positive
        # = down), nothing added (no eye, no ground slope: tangage()'s slope is the player's, frozen in this view)
        cam = (*(v / 65536 for v in struct.unpack_from('<3i', tab, 0x25 * vue + 0x0F)),
               struct.unpack_from('<H', tab, 0x25 * vue + 0x1B)[0] / 65536 * 2 * math.pi,
               -struct.unpack_from('<h', tab, 0x25 * vue + 0x1D)[0] / 65536 * 2 * math.pi)
    if CAM: cam = CAM                         # --cam x,y,z,cap_deg,tangage_deg : camera d'observation fixe (tests)
    alarm = g.read(ALARME, 1)[0] if ALARME else 0
    skyp()                                    # (the helmet zoom the sky's pictures are sized for: with the view's own)
    if stamp[0] >= 0:
        s.sendto(b'GTIM' + struct.pack('<IdI', stamp[0] & 0xffffffff, stamp[1], stamp[2] & 0xffffffff), ('127.0.0.1', 47821))
    s.sendto(struct.pack('<6f2i', *cam, fov_now(), len(body), pid) + b''.join(body) + struct.pack('<i', len(joints)) + b''.join(joints) +
             struct.pack('<i', len(arts)) + b''.join(arts) + struct.pack('<i', vue if sonde else pid) +
             struct.pack('<i', alarm) + struct.pack('<i', len(refs)) + b''.join(refs) + (regard_cam or b''), ('127.0.0.1', 47821))
    perf_s = time.perf_counter()
    if guest: guest.no_view = gw is not None and gw.guest_waits()          # (the game just out of slow motion: game_window.py)
    if guest: guest.step(body, joints, arts, cam if sonde or CAM else cam_jeu, vue if sonde else pid, alarm, clk_tab)   # (cam: what he sees with no
                                              # suit; clk_tab: the game's clock of tab, his view's stamp)
    if guest: perf.step(time.perf_counter() - perf_s, guest.state == 0 and getattr(guest, 'walking', False))
    if guest and PLAY:                        # his suit in an AI group of its own: coop_squad.py
        import coop_squad
        coop_squad.keep_apart(guest.gid if guest.state == 0 else 0, lambda: ordres or __import__('orders').Orders(
            g, code, A_MASTER, A_PID, post_key, tnp_touches, mods=ordre_mods, log=lambda *a: print(*a, flush=True)))
    if FUM and time.time() - fumee_t > 0.05:  # nuages de fumee : 20 fois par seconde, et un paquet vide a leur fin
        fumee_t = time.time()
        nuages = fumees(tab)
        if nuages or fumee_prev:
            s.sendto(b'SMKC' + bytes([len(nuages)]) + b''.join(nuages), ('127.0.0.1', 47821))
        fumee_prev = bool(nuages)
        if guest: guest.smoke(nuages)          # (the coop guest's window too)
    if '--once' in sys.argv or n % int(HZ * 2) == 0:
        print('x %.2f y %.2f z %.2f cap %.1f deg tangage %.1f deg' % (x, y, z, math.degrees(head), math.degrees(pitch)))
        if '--once' in sys.argv: break
    if HUD and time.time() - menu_beat > 3:     # fil des menus fige (capture bloquee) : un neuf prend la suite
        menu_beat = time.time()
        print('menus : fil relance', file=sys.stderr, flush=True)
        threading.Thread(target=menu_loop, daemon=True).start()
    if guest and sous_titres_faits is None and not subs_guest_made:   # a co-op guest has his own switch: the lines
        subs_guest_made = True                    # are always made for his window (the host's own shows them only
        host_on = sous_titres is not None         # if he wants them)
        subs_switch(True)
        subs_switch(host_on)
    if sous_titres_faits is not None and (sous_titres is not None or guest):
        try:
            if guest:                                 # (his suit's AI lines: not for him, coop_guest.py talkers)
                guest.talkers = sous_titres_faits
            for pk in sous_titres_faits.poll(time.time(), x + y > 0, guest.mute_gid() if guest else 0):
                if sous_titres is not None:
                    s.sendto(pk, ('127.0.0.1', 47821))
                if guest:                             # the coop guest's window too (online: 'LIV', see coop_net.gd)
                    guest.s.sendto(b'LIV' + pk if guest.remote else pk,
                                   ('127.0.0.1', coop_guest.REMOTE_VIEW if guest.remote else coop_guest.LIVE_PORT))
        except Exception as ex:
            if os.environ.get('TN_DEBUG'): print('subtitles:', repr(ex), flush=True)
    if PLAY:
        handle_input()
        clip_tick()
        photo_step(time.time(), x + y > 0 and not curseur['menu'])
        if cle_invite is not None and cle_invite.going():
            cle_invite.step()                     # (a co-op guest's key on its way: coop_keys.py)
        if ROUE and ordres is not None and time.time() - ordres_t > 0.2:   # the order wheel: the squad, the lock, who can be attacked
            ordres_t = time.time()
            try:
                s.sendto(ordres.status(tab, NENT, x + y > 0 and not curseur['menu']), ('127.0.0.1', 47821))
            except Exception as ex:
                if os.environ.get('TN_DEBUG'): print('orders:', repr(ex), flush=True)
        if time.time() - unites_t > 1.0:                  # the squadmates whom plants let through
            unites_t = time.time()
            try:
                if escouade is not None: unit_fix.squad([e for k, e, p in escouade.squad()[1]] if x + y > 0 else [])
                if allure is not None: allure.scan(set())
            except Exception as ex:
                if os.environ.get('TN_DEBUG'): print('units:', repr(ex), flush=True)
        if strict is not None and time.time() - strict_t[0] > 0.1:               # the squad's last order kept in force
            ck = d32(A_CLOCK)
            try:
                if ck < strict_t[1]: strict.back()                               # (a save loaded, the mission begun again)
                strict.tick(time.time(), x + y > 0, not curseur['menu'] and ck != strict_t[1])
            except Exception as ex:
                if not strict_t[2] or os.environ.get('TN_DEBUG'): print('strict orders: %r' % (ex,), flush=True)
                strict_t[2] = True
            strict_t[0], strict_t[1] = time.time(), ck
        if ROUE and ordres is not None and ordres.ok and time.time() - carte_t > 0.05:   # ... and the map in the HUD, for its orders
            carte_t = time.time()
            try:
                carte_ordres()
            except Exception as ex:
                if os.environ.get('TN_DEBUG'): print('orders, map:', repr(ex), flush=True)
        if vol is not None:                      # the launcher's Cheats: noclip (a solo mission)
            try:
                ici = 2 <= x <= 510 and 2 <= y <= 510
                if vol_presse[0]:
                    vol_presse[0] = False
                    vol.press(e, ici and not curseur['menu'], guest is None, time.time())
                vol.tick(e, ici, guest is None, joueur, time.time(), clk)
            except Exception as ex:
                if not vol_presse[1] or os.environ.get('TN_DEBUG'): print('noclip: %r' % (ex,), flush=True)
                vol_presse[1] = True
                vol.on = False
        repeter_touches()
        if x + y > 0 and not curseur['menu'] and not (DEMO == 'play' and demo['state'] == 2):
            # (in a mission: TN+'s keys, the view that turns by itself. Not while a demo plays: the keys are the file's)
            touches_crues()
            tour_garde()
            cap_seul(pid)
        glisser(time.time())
        maj_garder(time.time())
        if x + y > 0:                             # (in a mission: the player has a place)
            run7 = guest is not None and guest.run.cave7()
            if DEMO:
                demo_tick(A_MASTER + u16(A_PID + 2) * 0x25)
            if RUN and not DEMO:              # (a demo: the run's speed factor is this bridge's write, not recorded)
                # with a co-op guest and an older TN+ coop build, not: its second control pass took the host's speed
                # factor for the guest's suit, which then ran whenever the host held Shift; the game's own Bound is
                # left to both. TN+ coop7's pass drives his suit with its own (coop_run.py): the host runs as in solo
                if guest is None: courir()
                elif run7: courir(guest.run.avoid(guest.gid))
                else: courir_fin()
            if run7:                              # the guest's own run: his launcher's choice, his Shift (coop_run.py)
                guest.run.tick(guest.gid, guest.shift, curseur['menu'], tnp_court(), A_RUN_F, RUN_F)
        try:
            curseur_mission(time.time())
        except Exception as ex:                # (a read of the game gone wrong: the cursor stays the game's this turn)
            if time.time() - curseur.get('err_t', 0.0) > 5.0:
                curseur['err_t'] = time.time()
                print('curseur :', repr(ex), file=sys.stderr, flush=True)
    if time.time() - nuages_t > 0.1:
        nuages_t = time.time()
        try:
            fixe = bool(A_PAUSE and g.read(A_PAUSE, 1)[0]) or nuages_t - clk_vu_t >= SKY_STILL
        except Exception:
            fixe = nuages_t - clk_vu_t >= SKY_STILL
        pk = b'SKYO' + struct.pack('<2f', *(v / 65536 for v in struct.unpack('<2i', g.read(NUAGES, 8)))) + g.read(NUAGES - 0xC, 4)
        s.sendto(pk, ('127.0.0.1', 47821))    # (+ the desert clouds' sway phase, +193 a tick)
        if guest:                              # (the coop guest's window too: his sky, waypoint, haze; not the IR view.
            if guest.remote:                   # Online only, the still byte (SKY_STILL), at once when it changes: the
                guest.relay(pk + bytes([1 if fixe else 0]), fixe != nuages_fixe)   # host's window and a local guest
            else:                              # have the game's clock 10 times a second and keep their rules)
                guest.relay(pk)
        nuages_fixe = fixe
        s.sendto(b'IRVW' + bytes([1 if g.read(VISION, 1)[0] in (1, 2) else 0]), ('127.0.0.1', 47821))
        skyp(True)
        if LOOK_DOWN:                          # (Uplink's look past the game's limit, look_down.gd: the head's pitch)
            s.sendto(b'HPIT' + g.read(A_PITCH, 2), ('127.0.0.1', 47821))
        if ordres is None or not ordres.nav_set:     # (not while an order borrows the marker: it is not the player's)
            pk = b'WAYP' + struct.pack('<2fI', *(v / 65536 for v in struct.unpack('<2i', g.read(BALISE, 8))),
                                       struct.unpack('<H', g.read(BALISE_ANGLE, 2))[0])
            s.sendto(pk, ('127.0.0.1', 47821))
            if guest: guest.relay(pk)
        if BRUME and time.time() - brume_t > 1.0:
            brume_t = time.time()
            hk = hazing.radius(g.read(BRUME, 1024))
            if hk:
                s.sendto(b'HAZE' + struct.pack('<f', hk), ('127.0.0.1', 47821))
                if guest: guest.relay(b'HAZE' + struct.pack('<f', hk))
        if METEO:                             # neige / pluie : 16 octets, 10 fois par seconde
            wthr = meteo()
            s.sendto(wthr, ('127.0.0.1', 47821))
            if guest: guest.weather(wthr)     # (la fenetre de l'invite aussi)
        if TUILES and x + y > 0:              # the ground tiles (the snow settling on them)
            try:
                texl = tuiles_sol()
                if texl:
                    s.sendto(texl, ('127.0.0.1', 47821))
                    if guest: guest.tiles(texl)       # (the guest's window too; online: coop_fx_relay.py)
            except Exception as ex:
                if time.time() - tuiles_t > 5.0:
                    tuiles_t = time.time()
                    print('tuiles :', repr(ex), file=sys.stderr, flush=True)
    if time.time() - brule_t > 0.5:           # sommets brules : lus 2 fois par seconde, envoyes s'ils changent (et toutes les 2 s)
        brule_t = time.time()
        carte = None
        for a in SOL_PTRS:
            pc = struct.unpack('<I', g.read(a, 4))[0]
            if 0x400000 <= pc < 0x4000000 and 0 <= x < 512 and 0 <= y < 512:
                # hauteur sur 12 bits (bits 15:4, 1/24 d'unite) : le jeu retire le quart de tour et l'ombre (sar 4)
                h = (struct.unpack('<h', g.read(pc + 3 * (int(y) * 513 + int(x)) + 1, 2))[0] >> 4) / 24
                if abs(h - z) < 1.5:
                    carte = pc
                    break
        if carte is not None:
            tuiles = g.read(carte, 513 * 513 * 3)[0::3]
            br = [m.start() for m in BRULE.finditer(tuiles)][:15000]
            if br != brule_prev or brule_t - brule_sent > 2.0:
                s.sendto(b'SCOR' + struct.pack('<I%dI' % len(br), len(br), *br), ('127.0.0.1', 47821))
                brule_prev, brule_sent = br, brule_t
    if time.time() - veg_t > 0.25:            # vegetation : lue 4 fois par seconde, envoyee si elle change (et chaque seconde)
        veg_t = time.time()
        vg = g.read(VEG, 128 * 128)
        if vg != veg_prev or veg_t - veg_sent > 1.0:
            s.sendto(b'VEGM' + vg, ('127.0.0.1', 47821))
            veg_prev, veg_sent = vg, veg_t
    n += 1
    if guest:
        perf.loop(time.perf_counter() - perf_t)
        perf.tick(d32(COPIES), clk)
    if viewer is not None and viewer.poll() is not None:
        # (closed by the player, and no launcher of that folder is open: nobody else would close the game, left running
        # with its sound. Not after a crash of Uplink's: the launcher's next PLAY takes that game again)
        if launcher_mark and viewer.returncode == 0 and not game_window.launcher_open(launcher_mark):
            print('Uplink closed, its launcher before it', flush=True)
            if gw is not None: gw.close()
            clip_stop(pack=False)                 # (as its menu's Quit, handle_input: the end below runs no atexit)
            quitter()
        break
    # (4 times a second while the game shows one of its boxes or its pause: its 320 x 400 screen sent, menu_step)
    if viewer is not None and time.time() - devant_t > (0.25 if getattr(menu_step, 'box_dit', False) else 0.5):
        try:
            devant()
        except Exception as ex:               # (a window gone meanwhile: next turn)
            if time.time() - devant_err[0] > 10.0:
                devant_err[0] = time.time(); print('in front: %r' % (ex,), file=sys.stderr, flush=True)
    # (waiting: the gap after each of the game's pictures caught, guetter) until the next tick is due: on the beat
    # (bridge_beat.py: one period after the last one was due, its work included), or one period after the work
    if bridge_beat.BEAT:
        fin_tour, horloge = beat_st.next(fin_tour, bridge_beat.clock(), 1 / HZ, sur_temps, woke=reveil), bridge_beat.clock
    else:
        fin_tour, horloge = time.time() + 1 / HZ, time.time
    sur_temps, reveil = True, None
    while True:
        guetter()
        reste = fin_tour - horloge()
        if reste <= 0:
            break
        if LOOP_Q:                            # (test only: the coarse timer's wait, see LOOP_Q)
            q = time.perf_counter()
            q = (math.floor(q / LOOP_Q) + 1) * LOOP_Q - q
            if PLAY:
                if select.select([rx], [], [], q)[0]:
                    sur_temps, reveil = False, bridge_beat.clock()
                    break
            else:
                time.sleep(q)
            continue
        if PLAY:
            if select.select([rx], [], [], min(reste, 0.001))[0]:
                sur_temps, reveil = False, bridge_beat.clock()   # (woken early: bridge_beat.next_due)
                break                         # clavier / souris traites des leur arrivee
        else:
            time.sleep(min(reste, 0.001))

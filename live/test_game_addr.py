# game_addr.py, offline: every game address the co-op modules hold has its French entry (and goes through ga() when
# the French one differs), the English ones are unchanged, the French ones are where the map of 12/12/2026 put them
# (the ones that are not +0xB0 among them), and the co-op modules imported for the French exe take them.
#   python live/test_game_addr.py
import io, json, os, subprocess, sys, tokenize, ast

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('game_addr')
import game_addr
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

fails = []


def check(what, ok, info=''):
    print(('  ok    ' if ok else '  FAIL  ') + what + ('   (%s)' % info if info and not ok else ''))
    if not ok:
        fails.append(what)


MODULES = sorted(f[:-3] for f in os.listdir(HERE) if f.endswith('.py') and (
    f.startswith('coop_') or f in ('game_marks.py', 'guest_equipment.py', 'host_state.py')))
# bounds of reads and ranges (the same in both exes), not addresses of something
BOUNDS = {0x200000, 0x244000, 0x2F0000, 0x300000, 0x340000, 0x380000, 0x390000, 0x3A0000, 0x400000}
LO, HI = 0x200000, game_addr.ZONE[0]
FRENCH_LITERALS = {('coop_build', 0x2D399B)}    # a French address written as such (FRENCH_SITE, for the launcher)


def literals(path):
    """(value, line, inside ga()) of every int literal of the game's range in the code (not in comments)"""
    src = open(path, encoding='utf-8').read()
    in_ga = set()
    for n in ast.walk(ast.parse(src)):
        if isinstance(n, ast.Call) and getattr(n.func, 'id', None) == 'ga':
            for a in n.args:
                if isinstance(a, ast.Constant):
                    in_ga.add((a.lineno, a.col_offset))
    out = []
    for t in tokenize.generate_tokens(io.StringIO(src).readline):
        if t.type == tokenize.NUMBER:
            try:
                v = int(t.string, 0)
            except ValueError:
                continue
            if LO <= v < HI and v not in BOUNDS:
                out.append((v, t.start[0], t.start in in_ga))
    return out


def hex_strings(path):
    """game addresses (4 little-endian bytes) inside hex strings of the code: none should be outside TN+'s zone"""
    src = open(path, encoding='utf-8').read()
    out = []
    for t in tokenize.generate_tokens(io.StringIO(src).readline):
        if t.type == tokenize.STRING and 'fromhex' in src.splitlines()[t.start[0] - 1]:
            h = ''.join(c for c in t.string if c in '0123456789abcdefABCDEF')
            for k in range(0, len(h) - 7, 2):
                v = int.from_bytes(bytes.fromhex(h[k:k + 8]), 'little')
                if 0x300000 <= v < HI:
                    out.append((v, t.start[0]))
    return out


# 1. every address of the co-op modules has its French entry; a different one goes through ga()
for m in MODULES:
    lits = literals(os.path.join(HERE, m + '.py'))
    missing = [(hex(v), ln) for v, ln, _ in lits if v not in game_addr.FRENCH and (m, v) not in FRENCH_LITERALS]
    bare = [(hex(v), ln) for v, ln, w in lits if v in game_addr.FRENCH and game_addr.FRENCH[v] != v and not w]
    check('%s: every game address has a French entry' % m, not missing, missing)
    check('%s: every address the French exe has elsewhere goes through ga()' % m, not bare, bare)
    hs = hex_strings(os.path.join(HERE, m + '.py'))
    check('%s: no game address written inside a hex string' % m, not hs, [(hex(v), ln) for v, ln in hs])

# 2. the table: the English exe keeps every address, the French ones are near their English ones, data stays data
check('English exe: ga() gives every address back', all(game_addr.ga(a) == a for a in game_addr.FRENCH))
check('English exe: TN+ zone untouched', game_addr.ga(0x46B040) == 0x46B040 and game_addr.ga(0x46C000) == 0x46C000)
check('French entries within 0x200 of the English ones', all(abs(f - e) < 0x200 for e, f in game_addr.FRENCH.items()))
check('code stays code, data stays data', all((e < 0x300000) == (f < 0x300000) for e, f in game_addr.FRENCH.items()))
check('no entry in TN+ zone', not [a for a in game_addr.FRENCH if game_addr.ZONE[0] <= a < game_addr.ZONE[1]])
check('no two English addresses on the same French one', len(set(game_addr.FRENCH.values())) == len(game_addr.FRENCH))

# the French addresses measured on both executables (map of 12/12/2026): the islands that are not +0xB0, the
# master table, the cave's operands
KNOWN = {0x3C3240: 0x3C32F0, 0x3A5608: 0x3A56B8, 0x441352: 0x441402, 0x4465F0: 0x4466A0, 0x446690: 0x446740,
         0x359708: 0x359724, 0x35982D: 0x35984D, 0x35B3ED: 0x35B40D, 0x35CD9C: 0x35CDBC, 0x35DBE8: 0x35DC08,
         0x35ED3C: 0x35ED5C, 0x35F544: 0x35F5EC, 0x389DF8: 0x389EAC, 0x43D468: 0x43D51A, 0x380599: 0x380649,
         0x2D390B: 0x2D399B, 0x2D7960: 0x2D79F0, 0x2F0CA5: 0x2F0E95, 0x29055D: 0x29055D, 0x28F7CA: 0x28F7CA,
         0x44B9E4: 0x44BA94, 0x44F2EC: 0x44F39C}
bad = [(hex(e), hex(game_addr.FRENCH.get(e, 0)), hex(f)) for e, f in KNOWN.items() if game_addr.FRENCH.get(e) != f]
check('French addresses as measured', not bad, bad)

# 3. the order: the language once addresses were handed out is refused (they would stay English)
r = subprocess.run([sys.executable, '-c', 'import game_addr as g; g.ga(0x3A5608); g.use_french(True)'], cwd=HERE,
                   capture_output=True, text=True)
check('use_french after an address was taken: refused', r.returncode != 0 and 'RuntimeError' in r.stderr, r.stderr[-200:])
r = subprocess.run([sys.executable, '-c', 'import game_addr as g; g.use_french(True); print(hex(g.ga(0x3A5608)))'],
                   cwd=HERE, capture_output=True, text=True)
check('use_french first: French addresses', r.stdout.strip() == '0x3a56b8', r.stdout + r.stderr[-200:])
r = subprocess.run([sys.executable, '-c', 'import game_addr as g; g.use_french(True); g.ga(0x3A5609)'], cwd=HERE,
                   capture_output=True, text=True)
check('an address with no French entry: an error, not a guess', r.returncode != 0 and 'no French address' in r.stderr)

# 4. the co-op modules imported for the French exe (as live_bridge.py does: use_french first)
PROBE = '''
import json, sys, game_addr
game_addr.use_french(sys.argv[1] == "1")
import coop_guest, coop_lobby, coop_build, coop_run, game_marks, host_state, coop_zones, coop_world_sound, guest_equipment
print(json.dumps({
    "squad_col": coop_guest.SQUAD_COL, "colours": coop_guest.SQUAD_COLOURS, "marks_col": game_marks.SQUAD_COL,
    "regions": coop_guest.REGIONS, "groups": coop_guest.GROUPS, "pba": coop_guest.PBA, "pilots": coop_guest.PILOTS,
    "contacts2": coop_guest.CONTACTS_AT[2][0], "list_count": coop_lobby.LIST_COUNT, "mission": host_state.MISSION,
    "var20": host_state.SCRIPT_VAR20, "pace": coop_build.PACE_SIG.hex(), "run": coop_run.SIG.hex(),
    "brains": coop_zones.BRAINS, "tiles": coop_world_sound.TILES, "move": guest_equipment.MOVE,
    "cave": coop_guest.CAVE, "g_on": coop_guest.G_ON}))
'''
got = {}
for lang in ('0', '1'):
    r = subprocess.run([sys.executable, '-c', PROBE, lang], cwd=HERE, capture_output=True, text=True)
    check('co-op modules imported (%s exe)' % ('French' if lang == '1' else 'English'), r.returncode == 0, r.stderr[-300:])
    got[lang] = json.loads(r.stdout.strip().splitlines()[-1]) if r.returncode == 0 else {}
en, fr = got.get('0', {}), got.get('1', {})
want_en = {'squad_col': 0x35B3ED, 'colours': 0x35B3ED, 'marks_col': 0x35B3ED, 'regions': 0x389DF8, 'groups': 0x380599,
           'pba': 0x3A5608, 'pilots': 0x391E50, 'contacts2': 0x3A19E8, 'list_count': 0x43D468, 'mission': 0x359708,
           'var20': 0x35DBE8 + 80, 'pace': '66a15213440066a306c04600', 'run': '66a15213440066a306c04600',
           'brains': 0x3832F0, 'tiles': 0x35BFB4, 'move': 0x266618, 'cave': 0x46B040, 'g_on': 0x46C000}
want_fr = {'squad_col': 0x35B40D, 'colours': 0x35B40D, 'marks_col': 0x35B40D, 'regions': 0x389EAC, 'groups': 0x380649,
           'pba': 0x3A56B8, 'pilots': 0x391F00, 'contacts2': 0x3A1A98, 'list_count': 0x43D51A, 'mission': 0x359724,
           'var20': 0x35DC08 + 80, 'pace': '66a10214440066a306c04600', 'run': '66a10214440066a306c04600',
           'brains': 0x3833A0, 'tiles': 0x35BFD4, 'move': 0x266628, 'cave': 0x46B040, 'g_on': 0x46C000}
check('English exe: the addresses as before', en == want_en, {k: (en.get(k), v) for k, v in want_en.items() if en.get(k) != v})
check('French exe: the measured addresses (squad colours +0x20, panel regions +0xB4, the lobby count +0xB2...)',
      fr == want_fr, {k: (fr.get(k), v) for k, v in want_fr.items() if fr.get(k) != v})

# 5. live_bridge.py says the language before any co-op module is imported
src = open(os.path.join(HERE, 'live_bridge.py'), encoding='utf-8').read().splitlines()
at = next((i for i, l in enumerate(src) if l.startswith('game_addr.use_french(FR)')), None)
early = [(i + 1, l) for i, l in enumerate(src[:at or 0]) if l.lstrip().startswith(('import ', 'from ')) and any(
    m in l for m in MODULES + ['game_marks'])]
check('live_bridge.py: use_french(FR) at start', at is not None and at < 200)
check('live_bridge.py: no co-op module imported before it', not early, early)

# 6. the launcher's test of a French host (TerraNovaUplink.cs TnpCoopFrench reads this line): the French control pass
# site, in TN+ coop9.1's French row of its pieces
import re, coop_build
m = re.search(r'(?m)^FRENCH_SITE\s*=\s*0x([0-9A-Fa-f]+)', open(os.path.join(HERE, 'coop_build.py'), encoding='utf-8').read())
check('coop_build.py FRENCH_SITE as the launcher reads it: the French control pass call',
      m and int(m.group(1), 16) == coop_build.FRENCH_SITE == game_addr.FRENCH[0x2D390B])

print('%d failure(s)' % len(fails))
sys.exit(1 if fails else 0)

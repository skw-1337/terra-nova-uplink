# Terra Nova Plus's game keys applied in a running game (Uplink's Esc menu, Controls, "Apply"), 12/12/2026.
# TN+ reads its TNPlus.ini once, when the game starts, and writes its key translation table into the game then
# (TNPlusKeys.cs TryKeys: 128 keys x {none, Shift, Ctrl, Alt}, a word each, at 0x469B30; its keyboard code, called from
# the game's own keyboard handler, reads that table on every key). A key changed in Uplink's menu during a game waited
# for the next start ("when my friend remapped his keys in game it did not work"). Here the same table is worked out
# from the ini as TN+ does (a port of TN+ coop9's BuildGameKeys, LoadSettings' key lines, ParseGameKey,
# ResolveToolClashes and BuildKeyMap: checked against TN+'s own code, test_tnp_keys.py) and written over the one in
# place, only when TN+'s code is in place in this game (its state 1 or 2, its call site as TN+ writes it): it then
# translates with the new table from the next key on. The bridge reads that table itself for the orders and the
# guest's dropship key (orders.py key_for, live_bridge.py touche_du_jeu): they follow at once. TN+'s own copy of the
# keys stays as it started (its key releases on Alt+Tab, its noclip moves): the next start reads the ini again.
# Nothing is written in a game TN+ did not prepare (its table would be the game's memory pool there).
import os, struct

KB_STATE, KB_SITE, KB_MAP, KB_MAP_FN = 0x469A14, 0x469A18, 0x469B30, 0x46AAAF
KB_CODE, KB_CODE_HEAD = 0x46AA20, bytes.fromhex('833D149A46000175259CFA565751BE24')

# TN+'s commands (BuildGameKeys): id, own scancode, own modifier (0 none, 1 Shift, 2 Ctrl, 3 Alt), fixed
GAME_KEYS = [
    ('fwd', 0x11, 0, False), ('back', 0x2D, 0, False), ('turnl', 0x1E, 0, False), ('turnr', 0x20, 0, False),
    ('stop', 0x1F, 0, False), ('sidel', 0x2C, 0, False), ('sider', 0x2E, 0, False), ('jump', 0x39, 0, False),
    ('crouch', 0x29, 0, False), ('bound', 0x2A, 0, False),
    ('lookup', 0x13, 0, False), ('lookdn', 0x2F, 0, False), ('lookl', 0x10, 0, False), ('lookr', 0x12, 0, False),
    ('centre', 0x21, 0, False), ('v360', 0x30, 0, False), ('full', 0x22, 0, False), ('ir', 0x17, 0, False),
    ('zoomin', 0x0D, 0, False), ('zoomout', 0x0C, 0, False), ('mfd', 0x0F, 0, False),
    ('w1', 0x02, 0, False), ('w2', 0x03, 0, False), ('w3', 0x04, 0, False), ('w4', 0x05, 0, False),
    ('asf', 0x06, 0, False), ('tnext', 0x14, 0, False), ('tprev', 0x15, 0, False),
    ('sq1', 0x3B, 0, False), ('sq2', 0x3C, 0, False), ('sq3', 0x3D, 0, False),
    ('sqall', 0x3E, 0, False), ('drop', 0x1C, 0, False),
    ('o_attack', 0x1E, 3, False), ('o_cover', 0x2E, 3, False), ('o_caution', 0x20, 3, False), ('o_form', 0x21, 3, False),
    ('o_hold', 0x23, 3, False), ('o_follow', 0x32, 3, False), ('o_nav', 0x31, 3, False), ('o_pickup', 0x19, 3, False),
    ('o_retreat', 0x13, 3, False), ('o_status', 0x1F, 3, False), ('o_target', 0x14, 3, False),
    ('recentre', 0x31, 0, False), ('maphud', 0x32, 0, False), ('mapout', 0x33, 0, False), ('mapin', 0x34, 0, False),
    ('squadinfo', 0x43, 0, False), ('sensor', 0x44, 0, False), ('wrange', 0x57, 0, False), ('minfo', 0x58, 0, False),
    ('d_up', 0xC9, 2, False), ('d_down', 0xD1, 2, False), ('d_recall', 0xC7, 2, False),
    ('pause', 0x19, 0, False), ('objectives', 0x42, 0, False), ('help', 0x35, 0, False), ('exit', 0x2D, 3, False),
    ('options', 0x18, 0, True), ('abort', 0x01, 2, True)]
MOD_NAMES = ('', 'SHIFT', 'CTRL', 'ALT')
SPARE_KEYS = (0x25, 0x26, 0x27, 0x08, 0x09, 0x0A, 0x0B)


class Key:
    __slots__ = ('id', 'own_sc', 'own_mod', 'def_sc', 'def_mod', 'sc', 'mod', 'fixed')

    def __init__(self, id_, sc, mod, fixed):
        self.id, self.own_sc, self.own_mod, self.fixed = id_, sc, mod, fixed
        self.def_sc, self.def_mod, self.sc, self.mod = sc, mod, sc, mod

    @property
    def moved(self):
        return self.sc != self.own_sc or self.mod != self.own_mod


class Keys:
    """TN+'s keys as its LoadSettings leaves them (the key lines only)"""

    def __init__(self):
        self.keys = [Key(*k) for k in GAME_KEYS]
        c = self.find('centre')                    # (F is freelook's: Centre view comes without a key)
        c.def_sc = c.sc = 0
        self.tools = [0x21, 0x16, 0x24, 0x41]      # freelook, noclip, view distance, stereo swap
        self.version = 0

    def find(self, id_):
        for k in self.keys:
            if k.id == id_:
                return k
        return None

    def tool_owner(self, sc, except_=-1):
        for i, t in enumerate(self.tools):
            if i != except_ and t == sc:
                return i
        return -1

    def game_owner(self, sc, mod, except_=None):
        for k in self.keys:
            if k is not except_ and k.sc == sc and k.mod == mod:
                return k
        return None

    def parse_game_key(self, id_, v):
        k = self.find(id_)
        if k is None or k.fixed:
            return
        mod, s = 0, v.upper()
        for m in range(1, 4):
            if s.startswith(MOD_NAMES[m] + '+'):
                mod, s = m, s[len(MOD_NAMES[m]) + 1:]
        sc = int(s, 16)
        if k.id == 'bound' and mod != 0:
            return
        if 0 < sc < 0x80:
            k.sc, k.mod = sc, mod

    def resolve_tool_clashes(self):
        for k in self.keys:
            if not k.fixed and k.mod == 0 and k.sc < 0x80 and self.tool_owner(k.sc) >= 0:
                for f in SPARE_KEYS:
                    if self.tool_owner(f) < 0 and self.game_owner(f, 0) is None:
                        k.sc = f
                        break

    def load_lines(self, lines):
        keys_ver, saw_keys, saw_free, saw_centre = 0, False, False, False
        for line in lines:
            l = line.strip()
            if l.startswith(';') or '=' not in l:
                continue
            k = l[:l.index('=')].strip().lower()
            v = l[l.index('=') + 1:].strip()
            try:
                if k.startswith('key_') or k.startswith('keys_'):
                    saw_keys = True
                if k == 'key_freelook':
                    saw_free = True
                if k == 'key_game_centre':
                    saw_centre = True
                if k.startswith('key_game_'):
                    self.parse_game_key(k[9:], v)
                    continue
                if k == 'key_stereo':
                    self.tools[3] = int(v, 16)
                elif k == 'keys_version':
                    keys_ver = _int(v)                 # (C#'s int.TryParse: 0 when it is no number)
                elif k == 'key_freelook':
                    self.tools[0] = int(v, 16)
                elif k == 'key_noclip':
                    self.tools[1] = int(v, 16)
                elif k == 'key_distance':
                    self.tools[2] = int(v, 16)
            except ValueError:
                pass                               # (TN+: "Ignored bad setting")
        if keys_ver < 3 and self.tools[0] == 0x23:
            self.tools[0] = 0x15
        if keys_ver < 3 and self.tools[2] == 0x17:
            self.tools[2] = 0x24
        if saw_keys and keys_ver < 4:
            if not saw_free:
                self.tools[0] = 0x15
            c = self.find('centre')
            if not saw_centre:
                c.sc, c.mod = c.own_sc, c.own_mod
        self.resolve_tool_clashes()
        self.version = keys_ver
        return self

    def moved_count(self):
        return sum(1 for k in self.keys if k.moved)

    def key_map(self):
        """TN+'s BuildKeyMap: 512 words, 0x8000 | game key | its modifier << 8; 0x80FF a key taken away; 0x4000 an
        Alt chord of the game's own left on a moved key (tapped, then the plain translation)"""
        m = [0] * 512
        for k in self.keys:
            if k.moved and not k.fixed and 0 < k.sc < 0x80:
                m[k.sc * 4 + k.mod] = 0x8000 | k.own_sc | (k.own_mod << 8)
        for k in self.keys:
            if k.moved and k.own_sc < 0x80 and self.game_owner(k.own_sc, k.own_mod) is None:
                m[k.own_sc * 4 + k.own_mod] = 0x80FF
        for k in self.keys:
            if k.own_mod != 3 or k.moved or k.fixed or k.own_sc >= 0x80 or m[k.own_sc * 4 + 3] != 0:
                continue
            p = m[k.own_sc * 4]
            if p & 0x8000 and (p & 0xFF) != 0xFF and (p & 0x300) == 0:
                m[k.own_sc * 4 + 3] = 0x4000
        return struct.pack('<512H', *m)


def _int(v):
    try:
        return int(v)
    except ValueError:
        return 0


def load(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return Keys().load_lines(f.read().splitlines())


def run_ini(g, here=None):
    """the TNPlus.ini of the TN+ that runs this game: TN_TNP_RUN_INI, else the co-op build's when its code is in the
    game (coop_guest.py CAVE), else the main one's, both next to this Uplink (components\\tnplus_coop, \\tnplus)"""
    p = os.environ.get('TN_TNP_RUN_INI')
    if p:
        return p
    comp = os.path.dirname(os.path.dirname(os.path.abspath(here or os.path.dirname(os.path.abspath(__file__)))))
    coop = g.read(0x46B040, 4) != bytes(4)
    for d in (('tnplus_coop', 'tnplus') if coop else ('tnplus', 'tnplus_coop')):
        q = os.path.join(comp, d, 'TNPlus.ini')
        if os.path.exists(q):
            return q
    return None


def in_place(g):
    """TN+'s key code in this game, as TryKeys leaves it: its state 1 or 2, its call at the keyboard handler's site"""
    try:
        st, site = struct.unpack('<2I', g.read(KB_STATE, 8))
        if st not in (1, 2) or not 0x200000 < site < 0x340000:
            return False
        call = b'\xe8' + struct.pack('<i', KB_MAP_FN - (site + 5)) + b'\x90' * 6
        return g.read(site, 11) == call and g.read(KB_CODE, len(KB_CODE_HEAD)) == KB_CODE_HEAD
    except (OSError, struct.error):
        return False


def _not_in_place(g):
    """why TN+'s key code is not there, in the player's words (Uplink's menu shows it after Apply). TN+ puts it in a game
    only when some game key differed from the game's own when the game started (its TryKeys: none changed, nothing
    placed), or later if TN+ was not running yet"""
    try:
        st = struct.unpack('<I', g.read(KB_STATE, 4))[0]
    except (OSError, struct.error):
        st = -1
    if st == 0:
        return 'Terra Nova Plus has not set up its keys in this game (it does at the start, when a key differs from the game\'s own)'
    return 'TN+\'s key code is not in this game'


def apply(g, path):
    """the keys of path written into the running game: (True, what) or (False, why: at the next start)"""
    if not path or not os.path.exists(path):
        return False, 'no TNPlus.ini found'
    try:
        k = load(path)
    except OSError as ex:
        return False, 'TNPlus.ini unreadable (%s)' % ex
    if k.version < 4:
        return False, 'keys of an older TN+ (keys_version %d)' % k.version
    if not in_place(g):
        return False, _not_in_place(g)
    tab = k.key_map()
    if g.read(KB_MAP, 1024) == tab:
        return True, 'already in the game (%d moved)' % k.moved_count()
    g.write(KB_MAP, tab)
    return True, 'applied in the game (%d moved, %s)' % (k.moved_count(), os.path.basename(os.path.dirname(path)))

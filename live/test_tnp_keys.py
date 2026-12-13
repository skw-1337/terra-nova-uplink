# Offline check of tnp_keys.py (no game, no port): the key table worked out from a TNPlus.ini must be TN+'s own,
# byte for byte, or the game would translate keys wrongly after "Apply" (and the orders and the guest's dropship key,
# which read that table, would press the wrong key). test_tnp_keys.json: 84 inis (the key lines of real ones from
# co-op sessions, made-up ones: old key versions, clashes with TN+'s own keys, bad lines, the five layout presets,
# 60 random ones) with the table TN+ coop9's own code made of each (12/12/2026: its BuildGameKeys, ParseGameKey,
# ResolveToolClashes, BuildKeyMap and LoadSettings' key lines, compiled with csc from TerraNovaPlus ebf13f1). And
# apply() on a fake game memory: written only where TN+'s code is in place.
# python live/test_tnp_keys.py
import json, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('tnp_keys')
import tnp_keys as tk
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)


class Mem:
    def __init__(self):
        self.m = bytearray(0x480000)
        self.writes = 0

    def read(self, a, n):
        return bytes(self.m[a:a + n])

    def write(self, a, b):
        self.m[a:a + len(b)] = b
        self.writes += 1


def main():
    fails = 0

    def check(ok, what):
        nonlocal fails
        if not ok:
            print('FAIL ' + what)
        fails += 0 if ok else 1

    gold = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'test_tnp_keys.json')))
    for name, g in gold.items():
        want = [0] * 512
        for i, v in g['map'].items():
            want[int(i)] = v
        got = list(struct.unpack('<512H', tk.Keys().load_lines(g['ini']).key_map()))
        check(got == want, '%s: %s' % (name, [(i, hex(got[i]), hex(want[i])) for i in range(512) if got[i] != want[i]][:6]))
    print('%d / %d tables as TN+ makes them' % (len(gold) - fails, len(gold)))
    # apply(): only where TN+'s code is in place
    d = test_guard.path()                               # (removed at exit)
    ini = os.path.join(d, 'TNPlus.ini')
    open(ini, 'w').write('keys_version = 4\nkey_game_back = 1F\nkey_game_stop = 2D\n')
    g = Mem()
    ok, why = tk.apply(g, ini)
    check(not ok and g.writes == 0, 'nothing written without TN+\'s code (%s)' % why)
    check('has not set up' in why, 'TN+ never set up its keys here: said so (%s)' % why)
    site = 0x312345
    g.m[tk.KB_STATE:tk.KB_STATE + 8] = struct.pack('<2I', 1, site)
    g.m[site:site + 11] = b'\xe8' + struct.pack('<i', tk.KB_MAP_FN - (site + 5)) + b'\x90' * 6
    ok, why = tk.apply(g, ini)
    check(not ok and g.writes == 0, 'nothing written without its code bytes (%s)' % why)
    check('not in this game' in why, 'its code bytes missing: said so (%s)' % why)
    g.m[tk.KB_CODE:tk.KB_CODE + len(tk.KB_CODE_HEAD)] = tk.KB_CODE_HEAD
    ok, why = tk.apply(g, ini)
    tab = struct.unpack('<512H', g.read(tk.KB_MAP, 1024))
    check(ok and g.writes == 1 and tab[0x1F * 4] == 0x802D and tab[0x2D * 4] == 0x801F, 'written in place (%s)' % why)
    ok, why = tk.apply(g, ini)
    check(ok and g.writes == 1, 'the same table: not written again (%s)' % why)
    open(ini, 'w').write('key_game_back = 1F\n')
    ok, why = tk.apply(g, ini)
    check(not ok and g.writes == 1, 'keys of an older TN+: next start (%s)' % why)
    print('%d failure(s)' % fails)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())

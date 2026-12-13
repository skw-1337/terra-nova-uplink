# Test hors jeu de walk_anim.py (TN_FARWALK=1) : les poses simplifiees du jeu (armures lointaines, genoux a mi-chemin
# entre hanche et cheville) n'apprennent rien ; les poses entieres si. Ecrit seulement sous %APPDATA% (le mettre sur un
# dossier jetable) : le test le fait lui-meme, dans un dossier temporaire.
#   python live/test_walk_anim.py
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('walk_anim')
import walk_anim
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)
assert walk_anim.CACHE.startswith(test_guard.sandbox()), walk_anim.CACHE   # never the player's real walk_anim.json

fails = 0


def check(ok, what):
    global fails
    print(('ok:   ' if ok else 'FAIL: ') + what)
    fails += 0 if ok else 1


def pose(t, bent):
    """48 floats (16 articulations droite, haut, avant) d'une armure qui marche : genoux plies (bent) ou a mi-chemin"""
    p = [0.0] * 48
    for leg, side in ((0, -0.06), (1, 0.06)):
        ph = t * 2 * math.pi + leg * math.pi
        ank = (side, 0.04, 0.12 * math.sin(ph))
        hip = (side, 0.30, 0.0)
        mid = tuple((a + b) / 2 for a, b in zip(ank, hip))
        knee = (mid[0], mid[1], mid[2] + (0.05 + 0.03 * math.cos(ph) if bent else 0.0))
        for j, v in ((2 + leg, ank), (6 + leg, hip), (4 + leg, knee), (leg, (side, 0.0, ank[2] + 0.07))):
            p[3 * j:3 * j + 3] = v
    p[3 * 8 + 1] = 0.31
    return p


wa = walk_anim.WalkAnim()
wa.cycles.clear(); wa.idles.clear()
check(walk_anim.WalkAnim.simplifiee(pose(0.3, False)), 'genoux a mi-chemin : pose simplifiee du jeu')
check(not walk_anim.WalkAnim.simplifiee(pose(0.3, True)), 'genoux plies : pose entiere')

for bent, typ in ((False, 3), (True, 4)):
    t = 0.0
    while t < 4.0:
        x = t * 1.0
        wa.learn({7 if bent else 8: (typ, pose(x / 0.8, bent))}, lambda e, x=x: (x, 0.0, 0.0), t)
        t += 1 / 60                                    # (the bridge reads at 60 Hz and more)
check(3 not in wa.cycles, 'une armure lointaine (pose simplifiee) n\'apprend pas de cycle')
check(4 in wa.cycles, 'une armure proche (pose entiere) apprend son cycle (%s)' % (
    '%.2f unite' % wa.cycles[4][1] if 4 in wa.cycles else 'aucun'))
print('%d echec(s)' % fails)
sys.exit(1 if fails else 0)

# Offline check of coop_gun_flash.py (no game, no port): the guest's gun piece is added to his laser's chain when the
# chain's near end is level with his eye; one 0.13 below it (his eye gone up since the cave fired: jets, a jump) gets
# it only with the margin of his vertical speed (up_for), never past UP + UP_MORE; TN_COOP_GUN_FLASH_AIR=0: UP only.
# python live/test_coop_gun_flash.py
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import coop_gun_flash as gf

EYE = (100.0, 100.0, 10.0)
fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


def chain(dz):
    """a laser chain from 1.0 forward, 0.12 to his right, dz below his eye (heading 0: +x)"""
    a = (EYE[0] + 1.0, EYE[1] - 0.12, EYE[2] - dz)
    b = (EYE[0] + 1.25, EYE[1] - 0.12, EYE[2] - dz)
    return b'BEAM' + struct.pack('<H', 1) + struct.pack('<i6fB', 5, *a, *b, 0x44)


def added(dz, up=gf.UP):
    gf._last.clear()
    p = chain(dz)
    return len(gf.add(p, EYE, 0.0, 0.0, up)) > len(p)


check(added(0.0), 'level with his eye: the piece added')
check(not added(0.13), 'standing, 0.13 below: none (as before)')
check(added(0.13, gf.up_for(4.0)), 'going up 4 units a second: added')
check(not added(0.30, gf.up_for(30.0)), 'never more than UP + UP_MORE')
gf.AIR = False
check(gf.up_for(4.0) == gf.UP, 'TN_COOP_GUN_FLASH_AIR=0: UP only')
print('%d failure(s)' % fails)
sys.exit(1 if fails else 0)

# Checks, without the game, of the guard on Outfit Complete (coop_lobby.py start_hold / Lobby.start_input; owner's
# decision of 13/12/2026: the host can't start the mission while his co-op guest is not READY):
#   the decision alone (start_hold) over every case; the button's place on the game's 640 x 480 screen;
#   a lobby on a fake memory as the bridge drives it: the host's click on Outfit Complete (and Enter) kept from the game
#   while the guest is not READY, its release with it, other clicks never; the refusal said (log, chat, the state's
#   'refused' and 'hold'); READY then not READY again; another column (READY cleared); a retry of the mission (READY
#   cleared by follow); the guest gone while the host waits (lifted at once); a column of the mission before; a locked
#   column (READY still his); a one-man mission; a squad not known; the guard turned off.
# Run for the English game, then again for the French one (game_addr.use_french first, as live_bridge.py does: the
# lobby's addresses are the French exe's; the guard itself holds no address of its own).
#   python live/test_coop_ready_guard.py           (exit 0 = all passed; --french: the French run alone)
import io
import os
import struct
import subprocess
import sys
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
FR = '--french' in sys.argv
import game_addr  # noqa: E402
game_addr.use_french(FR)                 # (before any co-op module: their addresses taken at import)
import test_guard  # noqa: E402  (APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_ready_guard')
import coop_lobby  # noqa: E402
test_guard.seal()                        # (every known writer of those modules in that folder, else REFUSED)

coop_lobby.UNDO = test_guard.path('undo.json')
fails = []
LANG = 'FR' if FR else 'EN'


def check(what, ok):
    print(('ok    ' if ok else 'FAIL  ') + '[%s] %s' % (LANG, what))
    if not ok:
        fails.append(what)


# ---- 1. the decision alone
H = coop_lobby.start_hold
#        joined outfit squad col in_sq ready open
check('no guest joined: no guard', H(False, True, 4, 2, True, False, True, on=True) == '')
check('not on the outfitting screen: no guard', H(True, False, 4, 2, True, False, True, on=True) == '')
check('one-man mission: no guard, even with a column left over', H(True, True, 1, 2, True, False, True, on=True) == ''
      and H(True, True, 1, 0, False, False, True, on=True) == '')
check('his column, not READY: held (ready)', H(True, True, 4, 2, True, False, True, on=True) == 'ready')
check('his column, READY: free', H(True, True, 4, 2, True, True, True, on=True) == '')
check('no column yet, a mission for more: held (column)', H(True, True, 3, 0, False, False, True, on=True) == 'column')
check('no column yet, none he could take: free (never stuck)', H(True, True, 3, 0, False, False, False, on=True) == '')
check('no column yet, squad not known: free', H(True, True, 0, 0, False, False, True, on=True) == '')
check('his column, squad not known, not READY: held', H(True, True, 0, 2, True, False, True, on=True) == 'ready')
check('a column of the mission before (not this squad\'s): as none', H(True, True, 2, 3, False, False, True, on=True) == 'column')
check('guard off (TN_COOP_READY_GUARD=0): free', H(True, True, 4, 2, True, False, True, on=False) == '')

B = coop_lobby.on_outfit_button
check('Outfit Complete: mission_play.py\'s click (515, 445) and its corners on it',
      B((515, 445)) and B((447, 432)) and B((583, 457)))
check('Return To Base (above it), Review Text Briefing, the text box, the specs buttons: not on it',
      not B((520, 413)) and not B((520, 394)) and not B((300, 445)) and not B((520, 340)) and not B(None))

# ---- 2. a lobby on a fake memory
class Mem:
    def __init__(self):
        self.b = bytearray(0x480000)

    def read(self, a, n):
        return bytes(self.b[a:a + n])

    def write(self, a, d):
        self.b[a:a + len(d)] = d

    def u32(self, a, v):
        self.write(a, struct.pack('<I', v))


g = Mem()
SQ, N = coop_lobby.SQUAD, coop_lobby.SQUAD_N


def columns(n_on):
    for c in range(4):
        g.write(SQ + N * c, bytes([1 if c < n_on else 0]))
        g.write(SQ + N * c + 6, bytes([c * 2]))
        g.write(SQ + N * c + 8, bytes([1]))
        g.write(SQ + N * c + 9, bytes([4, 4, 4, 4]))


columns(4)
for pid in range(12):
    g.write(coop_lobby.ID2ROW + pid, bytes([pid]))
    g.write(coop_lobby.ROWS + coop_lobby.ROW_N * pid, bytes([pid]))
    g.write(coop_lobby.ROWS + coop_lobby.ROW_N * pid + 5, bytes([4]))
g.write(coop_lobby.LIST, bytes(range(12)) + bytes(4))
g.u32(coop_lobby.MISSION_NO, 27)
g.write(coop_lobby.BUILT, bytes([27]))
g.write(coop_lobby.N_SUITS, b'\x02')
g.write(coop_lobby.SUITS, bytes([1, 2]))
g.write(coop_lobby.N_WEAPONS, b'\x02')
g.write(coop_lobby.WEAPONS, bytes([4, 5]))
lob = coop_lobby.Lobby(g)
lob.squad_sizes = [0] + [4] * 47
lob.squad_sizes[39] = 1
lob.squad_sizes[20] = 2
lob.guest_name = 'Callum'
TASK_AT = 0x470000
BTN, ELSE = (515, 445), (300, 300)


def screen(outfit=False, played=False):
    g.u32(coop_lobby.TASK, TASK_AT if outfit else 0)
    g.write(TASK_AT + 0x24, struct.pack('<H', coop_lobby.WAKE))
    g.write(TASK_AT + 0x10, coop_lobby.OUTFIT_SIG)
    if not outfit:
        lob.outfit_t = 0.0
    out = io.StringIO()
    with redirect_stdout(out):
        lob.tick(played)
    return out.getvalue()


def click(pos=BTN, down=True):
    out = io.StringIO()
    with redirect_stdout(out):
        kept = lob.start_input(('C', 1, pos), down)
    click.log = out.getvalue()
    return kept


def key(sc, down=True):
    with redirect_stdout(io.StringIO()):
        return lob.start_input(('K', sc), down)


coop_lobby.READY_GUARD = True
lob.joined = False
screen(outfit=True)
lob.request({'act': 'join', 'col': 2}, False)
screen(outfit=True)
check('no online guest joined: Outfit Complete goes (%r)' % lob.hold, lob.hold == '' and not click() and not click(down=False))

lob.joined = True
log = screen(outfit=True)
check('guest joined, column 3, not READY: held (%r), said in the log' % lob.hold,
      lob.hold == 'ready' and 'held: the guest is not READY (column 3)' in log)
st = lob.state(False)
check('the state says it: hold "ready", refused 0', st.get('hold') == 'ready' and st.get('refused') == 0)
n_chat = len(lob.chat)
check('a click on Outfit Complete: kept from the game', click())
check('... said in the log', 'Outfit Complete refused (click): waiting for Callum to press READY' in click.log)
check('... its release kept too', click(down=False))
check('... said in the chat (both windows), the count in the state', len(lob.chat) == n_chat + 1 and
      'Waiting for Callum to press READY' in lob.chat[-1][2] and lob.state(False).get('refused') == 1)
check('a second try at once: kept, not said again in the chat', click() and click(down=False) and len(lob.chat) == n_chat + 1
      and lob.refused == 2)
check('a click elsewhere on the screen (a column, a list): goes', not click(ELSE) and not click(ELSE, False))
check('the right button on the button: goes', not lob.start_input(('C', 2, BTN), True) and not lob.start_input(('C', 2, BTN), False))
check('Enter and the keypad\'s Enter: kept, their release too', key(0x1C) and key(0x1C, False) and key(0xE01C) and key(0xE01C, False))
check('another key (Esc, a letter): goes', not key(0x01) and not key(0x01, False) and not key(0x1E))
check('a press of Enter held over: its repeat kept', key(0x1C) and key(0x1C) and key(0x1C, False))

# READY, then not READY again
lob.request({'act': 'ready', 'on': True}, False)
log = screen(outfit=True)
check('READY: free (%r), said in the log; the click goes' % lob.hold, lob.hold == '' and 'Outfit Complete free' in log
      and not click() and not click(down=False))
check('READY: the state says no hold', lob.state(False).get('hold') == '')
lob.request({'act': 'ready', 'on': False}, False)
screen(outfit=True)
check('not READY again: held again', lob.hold == 'ready' and click() and click(down=False))
check('a release whose press went before the guard came: goes', lob.start_input(('C', 1, BTN), False) is False)

# another column: READY cleared, held
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
lob.request({'act': 'join', 'col': 1}, False)
screen(outfit=True)
check('READY, then another column: READY cleared, held', not lob.ready and lob.hold == 'ready' and lob.col == 1)

# a retry: the mission played, then its outfitting screen again (Replay Mission): READY cleared by follow
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
check('READY on the screen: free', lob.hold == '')
screen(played=True)
check('in the mission: no guard (no outfitting screen)', lob.hold == '' and not click() and not click(down=False))
screen(outfit=True)
check('the retry\'s outfitting screen: READY cleared, held again', not lob.ready and lob.hold == 'ready')

# the guest gone while the host waits
lob.joined = False
log = screen(outfit=True)
check('the guest gone (his X): lifted at once, the click goes', lob.hold == '' and 'Outfit Complete free' in log
      and not click() and not click(down=False))
lob.joined = True
screen(outfit=True)
check('he is back: held again (his column, not READY)', lob.hold == 'ready')

# a press kept, then the guard lifted before its release: the release is still kept (the game never saw it go down)
check('a press kept ...', click())
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
check('... READY meanwhile: its release still kept, the next click goes', click(down=False) and not click() and not click(down=False))

# the column of the mission before: the next mission has 2 men (columns 1, 2), his column 3 is not this mission's
lob.request({'act': 'ready', 'on': False}, False)
lob.col = 2
g.u32(coop_lobby.MISSION_NO, 20)
columns(2)
screen(outfit=True)
check('mission 20 (2 men), his column 3 of the mission before: as none, held for a column (%r)' % lob.hold,
      lob.hold == 'column' and lob.state(False).get('col') == 0)
check('... he takes column 2: held for READY', lob.request({'act': 'join', 'col': 1}, False) == 'joined column 2'
      and (screen(outfit=True) or True) and lob.hold == 'ready')

# a locked column: READY still his
lob.locked = True
screen(outfit=True)
check('locked, not READY: held', lob.hold == 'ready')
check('locked: READY taken all the same', lob.request({'act': 'ready', 'on': True}, False) == 'ready'
      and (screen(outfit=True) or True) and lob.hold == '')
lob.locked = False

# a one-man mission (MISS39): no guard, whatever is left of the lobby
lob.request({'act': 'ready', 'on': False}, False)
g.u32(coop_lobby.MISSION_NO, 39)
columns(4)                                               # (the game's table left from the mission before)
screen(outfit=True)
check('one-man mission: no guard, the click goes', lob.hold == '' and not click() and not click(down=False))

# a squad not known (a generated mission): no column of his, no guard; his column, not READY: held
g.u32(coop_lobby.RSB_FLAG, 1)
lob.col, lob.ready = 0, False
screen(outfit=True)
check('generated mission, no column of his: no guard', lob.hold == '')
lob.request({'act': 'join', 'col': 3}, False)
screen(outfit=True)
check('generated mission, his column, not READY: held', lob.hold == 'ready')
g.u32(coop_lobby.RSB_FLAG, 0)

# no column he could take (every teammate's slot off in a mission for 4): never held (no way to be READY)
g.u32(coop_lobby.MISSION_NO, 27)
lob.col = 0
columns(1)
screen(outfit=True)
check('no column he could take: free', lob.hold == '')
columns(4)

# the outfitting screen gone (the host went back to the base): no guard there
lob.request({'act': 'join', 'col': 1}, False)
screen(outfit=True)
check('held on the screen ...', lob.hold == 'ready')
screen(outfit=False)
check('... the screen gone: free, the state says no hold', lob.hold == '' and lob.state(False).get('hold') == '')

# the screen seen a moment ago (busy with a redraw of ours): still kept; long ago: not
screen(outfit=True)
g.u32(coop_lobby.TASK, 0)                               # (the task not waiting this instant)
check('the screen busy a moment (seen 0 s ago): still kept', click() and click(down=False))
lob.outfit_t -= 2.0
check('not seen waiting for 2 s: goes', not click() and not click(down=False))

# the guard turned off
coop_lobby.READY_GUARD = False
screen(outfit=True)
check('TN_COOP_READY_GUARD=0: free, the click goes', lob.hold == '' and not click() and not click(down=False))
coop_lobby.READY_GUARD = True

# the log line of a start that got by (no guard) keeps its words (test_coop_lobby_fixed.py reads them)
lob.joined = False
screen(outfit=True)
log = screen(played=True)
check('a start with no guard: in the log as before, with why (%r)' % log.strip(),
      'NOT READY' in log and 'column 2' in log and 'no online guest joined' in log)

if not FR:                                               # the French run, in a python of its own (use_french first)
    r = subprocess.run([sys.executable, '-I', os.path.abspath(__file__), '--french'], capture_output=True, text=True)
    print(r.stdout.rstrip())
    if r.returncode != 0:
        fails.append('the French run (%d) %s' % (r.returncode, r.stderr[-300:]))
print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

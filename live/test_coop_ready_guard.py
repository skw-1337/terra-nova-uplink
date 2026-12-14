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

C = coop_lobby.col_counts
#        squad col in_sq on
check('his column, squad known, one of its columns: counts', C(4, 2, True, False) and C(4, 2, True, True))
check('his column, squad known, not one of its columns: does not', not C(2, 3, False, True))
check('squad not known, his column on in the game\'s table: counts', C(0, 3, True, True))
check('squad not known, his column off (left from the mission before): does not', not C(0, 3, True, False))
check('no column: never', not C(4, 0, True, True) and not C(0, 0, True, True))
off = coop_lobby.off_outfit_button((500, 445))
check('a release dragged onto the button goes off it, at its height (%r)' % (off,),
      not coop_lobby.on_outfit_button(off) and off[1] == 445 and 0 <= off[0] <= 639)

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
OVERRIDE_S = coop_lobby.OVERRIDE_S
coop_lobby.OVERRIDE_S = -1.0                             # (the host's override off here: checked on its own below, at
lob.joined = False                                       # set times, never by how fast this test runs)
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
r = lob.start_input(('C', 1, BTN), False)
check('a release whose press went before the guard came: goes, off the button (%r)' % (r,),
      isinstance(r, tuple) and not coop_lobby.on_outfit_button(r))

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
columns(3)                                               # (his column 4, left from the mission before, off in its table)
screen(outfit=True)
check('generated mission, his column off in the game\'s table: no guard (%r)' % lob.hold,
      lob.hold == '' and not click() and not click(down=False))
columns(4)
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

# a press kept whose release never came (window left with Enter down, cursor captured, a packet lost): never a later
# press eaten for it
screen(outfit=True)
lob.request({'act': 'ready', 'on': False}, False)
screen(outfit=True)
check('held again for the stale-press checks (%r)' % lob.hold, lob.hold == 'ready')
check('Enter kept, its release never comes', key(0x1C))
check('a left click kept, its release never comes', click())
check('... a click elsewhere meanwhile: goes (not eaten for the stale press)', not click(ELSE) and not click(ELSE, False))
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
check('... READY: the next Enter goes, its release too', lob.hold == '' and not key(0x1C) and not key(0x1C, False))
check('... the next left click goes, its release too', not click() and not click(down=False))
lob.request({'act': 'ready', 'on': False}, False)
screen(outfit=True)
key(0x1C)                                               # (kept, its release lost)
screen(played=True)
check('... in the mission (no guard): the stale Enter forgotten at the next press', not key(0x1C) and not key(0x1C, False))
screen(outfit=True)
n = lob.refused
check('a held Enter\'s repeats: kept, counted once', key(0x1C) and key(0x1C) and key(0x1C) and key(0x1C, False)
      and lob.refused == n + 1)

# a press beside the button dragged onto it: the release goes off the button
check('a left press beside the button: goes', click(ELSE) is False)
r = click(down=False)
check('... its release on the button: sent off the button (%r)' % (r,), isinstance(r, tuple)
      and not coop_lobby.on_outfit_button(r))
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
check('... READY: a release on the button goes as it is', click(ELSE) is False and click(down=False) is False)

# versus: no guard (his column means nothing there), the host's window warned as before (the state's 'guard' false)
lob.request({'act': 'ready', 'on': False}, False)
lob.versus = True
screen(outfit=True)
check('versus: no guard, the click goes (%r)' % lob.hold, lob.hold == '' and not click() and not click(down=False)
      and lob.state(False).get('guard') is False)
lob.versus = False
screen(outfit=True)
check('not versus: held again, the state says the guard is on', lob.hold == 'ready' and lob.state(False).get('guard') is True)

# the host's override (review of 14/12/2026: a guest away from his keyboard, or frozen, never READY)
coop_lobby.OVERRIDE_S = OVERRIDE_S


def at(what, down, t):
    out = io.StringIO()
    with redirect_stdout(out):
        r = lob.start_input(what, down, now=t)
    at.log = out.getvalue()
    return r


CB, EN = ('C', 1, BTN), ('K', 0x1C)
lob.refuse_t = None
check('held for the override checks (%r)' % lob.hold, lob.hold == 'ready')
n_chat, n_ref = len(lob.chat), lob.refused
check('a click: refused', at(CB, True, 100.0) is True and at(CB, False, 100.1) is True)
check('... a double click (0.3 s after): still refused', at(CB, True, 100.3) is True and at(CB, False, 100.35) is True)
lob.refuse_t = 100.0
lob._mouse_ptrs, lob.launch_wait_t = (lambda: (7, 9)), 99.0
check('... clicked again 1 s after the refusal: goes (the mission starts without him)',
      at(CB, True, 101.0) is False and lob.launch_t == 101.0 and 'forced by the host' in at.log
      and 'started without Callum' in at.log)
check('... its launch read like any let through (the queue\'s read index at the press, launch_seen)',
      lob.launch_rd == 7 and lob.launch_wait_t is None)
del lob._mouse_ptrs
check('... its release goes as it is, on the button', at(CB, False, 101.1) is False)
check('... the chat line', any('The host started without Callum: not READY' in c[2] for c in lob.chat[n_chat:]))
check('... counted in the state (forced)', lob.state(False).get('forced') == 1)
lob.launch_t = None
check('a refusal ...', at(CB, True, 200.0) is True and at(CB, False, 200.1) is True)
check('... clicked again past OVERRIDE_S: refused again (a new refusal)', at(CB, True, 203.5) is True
      and at(CB, False, 203.6) is True and lob.launch_t is None)
check('... and then once more within OVERRIDE_S: goes', at(CB, True, 204.6) is False and at(CB, False, 204.7) is False)
lob.launch_t = None
check('Enter refused, then Enter again 1 s later: goes', at(EN, True, 300.0) is True and at(EN, False, 300.1) is True
      and at(EN, True, 301.0) is False and at(EN, False, 301.1) is False)
lob.launch_t, lob.refuse_t = None, None
t = 400.0
ok = at(EN, True, t) is True
while t < 401.5:                                         # (Enter held 1.5 s: its repeats, ~30 a second)
    t += 0.033
    ok = ok and at(EN, True, t) is True
check('Enter held (its repeats past OVERRIDE_MIN): kept, never the override', ok and lob.launch_t is None)
at(EN, False, t)
lob.refuse_t = None
check('a click refused whose release is lost ...', at(CB, True, 500.0) is True)
check('... the next click 1 s later is a new press: the override (never a "repeat")', at(CB, True, 501.0) is False)
at(CB, False, 501.1)
lob.launch_t, lob.refuse_t = None, None
screen(outfit=True)
lob.forced_on = True
log = screen(played=True)
check('a forced start: in the log as the host\'s override (%r)' % log.strip(), 'NOT READY' in log and 'override' in log)
screen(outfit=True)
lob.request({'act': 'ready', 'on': False}, False)
screen(outfit=True)
check('held again for the box checks (%r)' % lob.hold, lob.hold == 'ready')

# one of the game's own Yes / No boxes over the outfitting screen: Enter and the clicks are its own
lob.box_up = lambda: True
lob.refuse_t = None
check('a game box up: Enter goes, its release too, no launch taken', at(EN, True, 600.0) is False and at(EN, False, 600.1) is False
      and lob.launch_t is None)
check('... and said in the log (each press it lets go: audited)', at(EN, True, 600.15) is False and 'game box is up' in at.log)
at(EN, False, 600.16)
check('a game box up: a click goes (the box\'s Yes / No)', at(CB, True, 600.2) is False and at(CB, False, 600.3) is False)
lob.box_up = lambda: 1 / 0
check('box_up failing: as no box (the guard as before)', at(EN, True, 601.0) is True and at(EN, False, 601.1) is True)
lob.box_up = None
lob.refuse_t = None

# his override answers only the refusal he was just shown: the hold gone or changed meanwhile, the next press weighed anew
check('a refusal ...', at(CB, True, 700.0) is True and at(CB, False, 700.1) is True and lob.refuse_t == 700.0)
lob.request({'act': 'ready', 'on': True}, False)
screen(outfit=True)
check('... the guest READY a moment: the refusal forgotten', lob.hold == '' and lob.refuse_t is None)
lob.request({'act': 'ready', 'on': False}, False)
screen(outfit=True)
n_forced = lob.forced
check('... READY off again, the host clicks 1.2 s after the refusal: refused (a new refusal, his toast again), not forced',
      lob.hold == 'ready' and at(CB, True, 701.2) is True and at(CB, False, 701.3) is True and lob.forced == n_forced
      and lob.launch_t is None)
lob.refuse_t = None

# the guard turned off
coop_lobby.READY_GUARD = False
screen(outfit=True)
check('TN_COOP_READY_GUARD=0: free, the click goes', lob.hold == '' and not click() and not click(down=False)
      and lob.state(False).get('guard') is False)
coop_lobby.READY_GUARD = True

# the log line of a start that got by (no guard) keeps its words (test_coop_lobby_fixed.py reads them)
lob.joined = False
screen(outfit=True)
log = screen(played=True)
check('a start with no guard: in the log as before, with why (%r)' % log.strip(),
      'NOT READY' in log and 'column 2' in log and 'no online guest joined' in log)

# the bridge (read, not run): in each of the host's 'K', 'B' and 'C' paths the skip vote first, then the guard; the 'B'
# path (cursor captured) weighs its left click too, at centre() where mouse_evt puts it
src = open(os.path.join(HERE, 'live_bridge.py'), encoding='utf-8').read()
hi = src[src.index('def handle_input'):]
for tag in ("pk[:1] == b'K'", "pk[:1] == b'B'", "pk[:1] == b'C'"):
    part = hi[hi.index(tag):]
    part = part[:part.index('\n        elif ', 10)]
    check('bridge %s: skip vote, then the READY guard' % tag, 'skip_garde(' in part and 'depart_refuse(' in part
          and part.index('skip_garde(') < part.index('depart_refuse('))
check("bridge 'B': its left click weighed at centre()", "depart_refuse(('C', btn, centre()), down)" in hi)
# (sweep of 14/12/2026) a press kept by the skip vote or the READY guard is never repeated once they let go: the
# repeats come from tenues alone, which only post_key fills, and post_key is reached after both guards only
kp = hi[hi.index("pk[:1] == b'K'"):]
kp = kp[:kp.index('\n        elif ', 10)]
check("bridge 'K': post_key only after the skip vote and the READY guard let the press go",
      kp.count('post_key(') == 1 and kp.index('skip_garde(') < kp.index('depart_refuse(') < kp.index('post_key('))
rt = src[src.index('def repeter_touches'):]
rt = rt[:rt.index('\ndef ')]
check('bridge: repeats taken from tenues only (not joueur, which every press of his goes in)',
      'tenues.items()' in rt and 'joueur' not in rt and 'skip_tient()' in rt)
pkd = src[src.index('def post_key'):]
pkd = pkd[:pkd.index('\ndef ')]
check('bridge: post_key puts a press in tenues only when it is sent', pkd.index('entree_retenue(sc, down)') < pkd.index('tenues.setdefault('))
check('bridge: the game\'s boxes given to the guard', 'guest.lobby.box_up = boite_jeu' in src)
bj = src[src.index('def boite_jeu'):]
bj = bj[:bj.index('\ndef ')]
check('bridge: a game box taken on two reads in a row only', bj.count('fail_box.dialog_waiting(g.read, BOX_DIALOG) is True') == 2)

if not FR:                                               # the French run, in a python of its own (use_french first)
    r = subprocess.run([sys.executable, '-I', os.path.abspath(__file__), '--french'], capture_output=True, text=True)
    print(r.stdout.rstrip())
    if r.returncode != 0:
        fails.append('the French run (%d) %s' % (r.returncode, r.stderr[-300:]))
print('%d failed' % len(fails) if fails else 'all passed')
sys.exit(1 if fails else 0)

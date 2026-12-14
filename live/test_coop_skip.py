# Test of live/coop_skip.py without the game: the vote to skip one of the game's videos in co-op. Solo and an older
# guest's window change nothing (the host's keys go to the game); with a guest who votes, the host's presses and buttons
# are kept from the game until both have pressed, then the skip key goes once; a vote's number ties each message to its
# video (repeats and late ones change nothing), a new video starts a new vote, the video ending by itself or its last
# frames close it, the guest leaving lets the host decide alone, a skip the game ignores is tried twice then said, a
# frame that stands still closes it; tick() sends the 'SKP' and posts Esc to the game through the bridge's post_key.
#   python live/test_coop_skip.py
import os, struct, sys, threading, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_guard  # noqa: E402  (first: APPDATA / LOCALAPPDATA in a folder of its own, live/test_guard.py)
test_guard.sandbox('coop_skip')
import coop_skip as cs
test_guard.seal()                    # (every known writer of those modules in that folder, else REFUSED)

ok_all = True
NONE, UNKNOWN = 0xFFFF, 0xFFFE


def check(name, ok, detail=''):
    global ok_all
    ok_all = ok_all and bool(ok)
    print(('  ok    ' if ok else '  FAIL  ') + name + (('   (%s)' % (detail,)) if detail != '' else ''))


def flags_of(pk):
    return cs.parse(pk)[1] if pk else None


def voter(now=0.0):
    """a vote whose guest's window has said it votes (its 2 s 'SKV' + 0 + 0)"""
    v = cs.Vote(start=0)
    v.guest_msg(cs.vote_packet(0, False), now)
    return v


SP, ENTER, ESC, W, LALT = 0x39, 0x1C, 0x01, 0x11, 0x38

print('packets')
pk = cs.packet(513, cs.OPEN | cs.HOST, 'BRIEF30A')
check('SKP is 15 bytes', len(pk) == 15, len(pk))
check('SKP read back', cs.parse(pk) == (513, cs.OPEN | cs.HOST, 'BRIEF30A'), cs.parse(pk))
check('a short name read back', cs.parse(cs.packet(1, 1, 'LNHA')) == (1, 1, 'LNHA'))
check('not a SKP: None', cs.parse(b'HST' + bytes(14)) is None and cs.parse(b'SKP') is None)
check('SKV as coop_skip.gd builds it', cs.vote_packet(0x1234, True) == b'SKV\x34\x12\x01' and cs.vote_packet(7, False) == b'SKV\x07\x00\x00')

print('solo, or a guest whose window does not vote')
for label, v, here in (('solo', cs.Vote(), False), ('older guest (no SKV)', cs.Vote(), True)):
    out, press = v.step(0.0, 'BRIEF30A', 10, 1194, here)
    check(label + ': no line shown (nobody to vote with)', flags_of(out) == 0 and v.open)
    check(label + ': SPACE goes to the game', v.host_key(SP, True) is False)
    check(label + ': Esc goes to the game', v.host_key(ESC, True) is False)
    check(label + ': a click goes to the game', v.host_button(1, True) is False)
    out, press = v.step(0.1, 'BRIEF30A', 12, 1194, here)
    check(label + ': no skip of ours (his own key skips, as before)', press is False and not v.host)

print('both players')
v = voter()
out, press = v.step(0.0, 'BRIEF30A', 3, 1194, True)
n1 = v.num
check('a vote opens for the briefing', flags_of(out) == cs.OPEN and n1 == 1, cs.parse(out))
check('the host\'s W kept from the game', v.host_key(W, True) is True and not v.host)
check('a release goes', v.host_key(W, False) is False)
check('Alt goes', v.host_key(LALT, True) is False)
check('the right button kept, not a vote', v.host_button(2, True) is True and not v.host)
check('SPACE kept: his vote', v.host_key(SP, True) is True and v.host)
out, press = v.step(0.1, 'BRIEF30A', 5, 1194, True)
check('his vote said at once', flags_of(out) == cs.OPEN | cs.HOST)
check('no skip yet: the guest has not pressed', press is False)
v.guest_msg(cs.vote_packet(n1 + 1, True), 0.15)
out, press = v.step(0.2, 'BRIEF30A', 6, 1194, True)
check('a vote of another number changes nothing', press is False and not v.guest)
v.guest_msg(cs.vote_packet(n1, False), 0.2)
check('"he only sees it" is no vote', not v.guest)
v.guest_msg(cs.vote_packet(n1, True), 0.25)
v.guest_msg(cs.vote_packet(n1, True), 0.26)          # (said again: the same)
out, press = v.step(0.3, 'BRIEF30A', 8, 1194, True)
check('both: the skip key goes', press is True)
check('both: said (sent, 2/2)', flags_of(out) == cs.OPEN | cs.HOST | cs.GUEST | cs.SENT, cs.parse(out))
out, press = v.step(0.4, 'BRIEF30A', 9, 1194, True)
check('once only', press is False)
check('his keys still kept while the game takes it', v.host_key(ESC, True) is True)
out, press = v.step(0.5, 'BRIEF30A', NONE, 0, True)
check('the video gone: the vote closed (flags 0 said)', flags_of(out) == 0)
check('his keys go again', v.host_key(ESC, True) is False and v.host_button(1, True) is False)
v.guest_msg(cs.vote_packet(n1, True), 0.6)           # (a late repeat of the old vote)
out, press = v.step(0.7, 'SOPHTA', 0, 206, True)
check('the next video: a new vote, nobody voted', v.num == n1 + 1 and flags_of(out) == cs.OPEN, cs.parse(out))
check('the old vote\'s late message counted for nothing', not v.guest)

print('the guest first')
v = voter()
v.step(0.0, 'SCEN12A', 2, 1056, True)
v.guest_msg(cs.vote_packet(v.num, True), 0.1)
out, press = v.step(0.2, 'SCEN12A', 4, 1056, True)
check('the guest\'s vote said (1/2)', flags_of(out) == cs.OPEN | cs.GUEST and press is False)
v.host_button(1, True)                               # (his left button: his vote too)
out, press = v.step(0.3, 'SCEN12A', 5, 1056, True)
check('the host\'s click: the skip goes', press is True and v.host)

print('the video ends by itself while they vote')
v = voter()
v.step(0.0, 'RETBASEA', 200, 249, True)
v.host_key(SP, True)
out, press = v.step(0.1, 'RETBASEA', 242, 249, True)
check('its last frames: the vote closes, nothing sent', press is False and flags_of(out) == 0)
check('his keys go (the next screen is his)', v.host_key(ENTER, True) is False)
v.guest_msg(cs.vote_packet(v.num, True), 0.2)
out, press = v.step(0.3, 'RETBASEA', 245, 249, True)
check('no vote reopened in its last frames, no skip', press is False and not v.open)
out, press = v.step(0.4, 'RETBASEA', NONE, 0, True)
check('a video opened near its end: no vote', not v.open)
v2 = voter()
out, press = v2.step(0.0, 'NIKDIE', 40, 43, True)
check('a vote never opens in a video\'s last frames', not v2.open and out is not None and flags_of(out) == 0)

print('the guest leaves')
v = voter()
v.step(0.0, 'LOPKA', 10, 404, True)
v.host_key(SP, True)
out, press = v.step(0.1, 'LOPKA', 12, 404, True)
check('waiting for him', press is False)
v.guest_left()
out, press = v.step(0.2, 'LOPKA', 13, 404, False)
check('gone: the host alone decides, his vote skips (and the line goes)', press is True and flags_of(out) == 0)
v = voter()
v.step(0.0, 'LOPKA', 10, 404, True)
v.guest_left()
v.step(0.1, 'LOPKA', 11, 404, True)
check('his window no longer heard after he left: nothing kept', v.host_key(SP, True) is False)
v = voter(0.0)
v.step(0.0, 'LOPKA', 10, 404, True)
check('heard: kept', v.holding())
v.step(cs.HEARD_S + 1.0, 'LOPKA', 160, 404, True)
check('his window silent past HEARD_S: nothing kept', not v.holding())

print('videos never voted on')
for name in ('HISPLASA', 'LGA', 'OPENERA', 'OPENERF'):
    v = voter()
    out, press = v.step(0.0, name, 5, 959, True)
    check(name + ': no vote, keys go', not v.open and v.host_key(ESC, True) is False)
v = voter()
v.step(0.0, 'BRIEF30A', 5, 1194, True)
v.step(0.1, 'HISPLASA', 1, 140, True)
check('the main menu\'s animation after a briefing: its vote closed', not v.open)

print('a video the game plays to its end')
v = voter()
v.step(0.0, 'SCEN18A', 10, 3129, True)
v.host_key(SP, True)
v.guest_msg(cs.vote_packet(v.num, True), 0.0)
_, p1 = v.step(0.1, 'SCEN18A', 11, 3129, True)
_, p2 = v.step(0.6, 'SCEN18A', 19, 3129, True)
_, p3 = v.step(1.2, 'SCEN18A', 28, 3129, True)
out, p4 = v.step(2.4, 'SCEN18A', 46, 3129, True)
check('sent, then once more after AGAIN_S', p1 and not p2 and p3 and not p4, (p1, p2, p3, p4))
check('then said: the game did not skip it', flags_of(out) & cs.CANT)
check('and the host\'s keys go for the rest of it', v.host_key(ESC, True) is False)
_, p5 = v.step(5.0, 'SCEN18A', 80, 3129, True)
check('never sent again', p5 is False)

print('the frame stands still, not known for a while, the same video again')
v = voter()
v.step(0.0, 'BRIEF12A', 100, 873, True)
v.step(1.0, 'BRIEF12A', 100, 873, True)
check('still a moment: still open', v.open)
v.step(cs.STUCK_S + 0.5, 'BRIEF12A', 100, 873, True)
check('still past STUCK_S: closed, keys go', not v.open and v.host_key(SP, True) is False)
v.step(cs.STUCK_S + 1.0, 'BRIEF12A', 100, 873, True)
check('not reopened while it stands still', not v.open)
v.step(cs.STUCK_S + 1.5, 'BRIEF12A', 101, 873, True)
v.step(cs.STUCK_S + 1.6, 'BRIEF12A', 102, 873, True)
check('it moves again: a vote again', v.open)
num = v.num
v.host_key(SP, True)
v.step(10.0, 'BRIEF12A', UNKNOWN, 0, True)
check('frame not known: the vote as it was', v.open and v.num == num and v.host)
v.step(10.1, 'BRIEF12A', 3, 873, True)
check('the same video from its start again: a new vote', v.num == num + 1 and not v.host)

print('what is said, and when')
v = voter()
outs = [v.step(t / 10.0, 'SNHHA', 10 + t, 186, True)[0] for t in range(12)]
sent = [o for o in outs if o is not None]
check('while open: about 4 a second', 4 <= len(sent) <= 6, len(sent))
outs = [v.step(2.0 + t / 10.0, 'SNHHA', NONE, 0, True)[0] for t in range(30)]
sent = [o for o in outs if o is not None]
check('closed: said a second more, then nothing', 3 <= len(sent) <= 6 and all(flags_of(o) == 0 for o in sent), len(sent))

print('another video while the frame is not known yet')
v = voter()
v.step(0.0, 'BRIEF30A', 100, 1194, True)
v.host_key(SP, True)
n = v.num
v.step(0.1, 'LNHA', UNKNOWN, 0, True)
check('the old vote closed at once, keys go', not v.open and v.host_key(W, True) is False)
v.step(0.2, 'LNHA', UNKNOWN, 0, True)
check('no new vote while its frame is not known', not v.open and v.num == n)
v.step(0.3, 'LNHA', 2, 150, True)
check('its frame known: a new vote, nobody voted', v.open and v.num == n + 1 and not v.host and v.name == 'LNHA')
v.step(0.4, '', UNKNOWN, 0, True)
check('no video named any more: closed', not v.open)

print('the host\'s state: never a vote in his menus, outfitting or the mission')
for st in cs.NO_VOTE_STATES:
    v = voter()
    v.step(0.0, 'SOPHTA', 10, 206, True, st)
    check('state %d: no vote, keys go' % st, not v.open and v.host_key(SP, True) is False)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True, 6)
check('BRIEFING: a vote', v.open)
v.step(0.1, 'BRIEF30A', 11, 1194, True, 2)
check('back to the main menu: closed', not v.open)
try:
    import host_state as _hs
    check('the states are host_state.py\'s', cs.NO_VOTE_STATES == (_hs.MENU, _hs.SAVES, _hs.OUTFIT, _hs.MISSION_ON, _hs.PAUSED))
except Exception as ex:
    check('the states are host_state.py\'s (not importable here: %r)' % (ex,), cs.NO_VOTE_STATES == (2, 3, 7, 9, 10))

print('the line only with a guest who votes')
v = cs.Vote(start=0)
out, _ = v.step(0.0, 'BRIEF30A', 10, 1194, False)
check('alone: flags 0, no line', flags_of(out) == 0)
v.guest_msg(cs.vote_packet(0, False), 0.1)
out, _ = v.step(0.2, 'BRIEF30A', 12, 1194, True)
check('he joins and votes: the line', flags_of(out) == cs.OPEN)
v.guest_left()
out, _ = v.step(0.3, 'BRIEF30A', 14, 1194, False)
check('he leaves: the line goes (flags 0 said at once)', flags_of(out) == 0)
outs = [v.step(0.3 + t / 10.0, 'BRIEF30A', 15 + t, 1194, False)[0] for t in range(1, 30)]
sent = [o for o in outs if o is not None]
check('said a second more, then nothing', 2 <= len(sent) <= 6 and all(flags_of(o) == 0 for o in sent), len(sent))

print('vote numbers across bridge restarts')
nums = {cs.Vote().num for _ in range(20)}
check('a new bridge does not start at the same number each time', len(nums) > 1, sorted(nums)[:5])
v = cs.Vote(start=0xFFFE)
v.step(0.0, 'A', 1, 100, True)
check('the number wraps to 0xFFFF then 1 (never 0)', v.num == 0xFFFF)
v.step(0.1, 'B', 1, 100, True)
check('... then 1', v.num == 1)

print('the skip key with the host\'s modifiers')
seq = []


def mods_fn(rendre=None):
    if rendre is None:
        seq.append('let go')
        return [LALT]
    seq.append(('again', tuple(rendre)))


cs.press_skip(lambda sc, d: seq.append((sc, d)), threading.Lock(), mods_fn)
time.sleep(0.2)
check('Alt let go, Esc down / up, Alt pressed again', seq == ['let go', (cs.SKIP_KEY, True), (cs.SKIP_KEY, False), ('again', (LALT,))], seq)

print('tick(): the bridge\'s side')
posted = []
touches = threading.Lock()


def post_key(sc, down):                 # (the bridge's own, as coop_skip.tick finds it in __main__)
    posted.append((sc, down))


class HS:
    def __init__(self):
        self.sent = []
        self.last_movie, self.last_frame, self.last_frames = 'BRIEF05A', 50, 880

    def send(self, pk):
        self.sent.append(pk)


class G:
    remote, joined = True, True


hs, g = HS(), G()
g.host_state = hs
cs.tick(hs, g, 0.0)
check('the vote made, no line yet (his window not heard)', cs.of(g) is hs.skip and hs.sent and flags_of(hs.sent[-1]) == 0)
hs.skip.guest_msg(cs.vote_packet(0, False), 0.0)
cs.tick(hs, g, 0.1)
check('heard: its line sent', flags_of(hs.sent[-1]) == cs.OPEN)
check('the host\'s SPACE kept (bridge: skip_garde)', hs.skip.host_key(SP, True) is True)
hs.skip.guest_msg(cs.vote_packet(hs.skip.num, True), 0.15)
hs.last_frame = 53
cs.tick(hs, g, 0.2)
time.sleep(0.2)
check('Esc down then up to the game', posted == [(cs.SKIP_KEY, True), (cs.SKIP_KEY, False)], posted)
check('Esc is the key', cs.SKIP_KEY == 0x01)
hs2, g2 = HS(), G()
g2.remote = False
g2.host_state = hs2
cs.tick(hs2, g2, 0.0)
check('local co-op (no coop_net.gd line): nothing', getattr(hs2, 'skip', None) is None and not hs2.sent)
check('no guest: of() is None', cs.of(None) is None)

print('never the host trapped (review of 14/12/2026)')
logs = []
v = voter()
v.log = logs.append
v.step(0.0, 'BRIEF30A', 10, 1194, True)
for t in range(1, 12):                                # (his frame read fails from here on; the guest's window still votes)
    v.guest_msg(cs.vote_packet(v.num if v.open else 0, False), t * 0.5)
    v.step(t * 0.5, 'BRIEF30A', UNKNOWN, 0, True)
check('frame never known again: closed after STUCK_S, keys go', not v.open and v.host_key(SP, True) is False)
v.step(6.5, 'BRIEF30A', UNKNOWN, 0, True)
check('... not reopened while it is not known', not v.open)
v.step(7.0, 'BRIEF30A', 10, 1194, True)
check('... known again at the same frame: still not reopened (as standing still)', not v.open)
v.step(7.1, 'BRIEF30A', 12, 1194, True)
check('... it moves: a vote again', v.open)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
check('holding while stepped', v.holding())
v.step_wall -= cs.STALL_S + 0.5
check('the vote no longer stepped (host_state stalled): nothing held back', not v.holding() and v.host_key(W, True) is False)

print('the host\'s override')
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
check('SPACE: his vote', v.host_key(SP, True) is True and v.host and not v.alone)
check('SPACE held (its repeat): no override', v.host_key(SP, True) is True and not v.alone)
v.host_key(SP, False)
out, press = v.step(0.2, 'BRIEF30A', 12, 1194, True)
check('no skip yet (the guest has not voted)', press is False)
check('SPACE again 0.2 s later (a quick double tap): his vote only, no override', v.host_key(SP, True) is True and not v.alone)
v.host_key(SP, False)
out, press = v.step(0.3, 'BRIEF30A', 13, 1194, True)
check('... no skip from it', press is False)
v.step(1.0, 'BRIEF30A', 20, 1194, True)
check('SPACE again 1 s after his first, within ALONE_S: he skips alone', v.host_key(SP, True) is True and v.alone)
out, press = v.step(1.1, 'BRIEF30A', 21, 1194, True)
check('the skip goes, both lines told (ALONE)', press is True and flags_of(out) & cs.ALONE and flags_of(out) & cs.SENT, cs.parse(out))
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
v.host_key(SP, True); v.host_key(SP, False)
v.step(3.0, 'BRIEF30A', 55, 1194, True)
check('SPACE again after ALONE_S: no override (his window starts again)', v.host_key(SP, True) is True and not v.alone)
v.host_key(SP, False)
check('... and once more at once: not yet (ALONE_MIN)', v.host_key(ENTER, True) is True and not v.alone)
v.host_key(ENTER, False)
v.step(4.0, 'BRIEF30A', 70, 1194, True)
check('... Enter 1 s after it: alone', v.host_key(ENTER, True) is True and v.alone)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
check('a double click: his vote only, no override', v.host_button(1, True) is True and v.host_button(1, False) is False
      and v.host_button(1, True) is True and not v.alone)
v.step(1.0, 'BRIEF30A', 25, 1194, True)
check('left button again 1 s later: alone', v.host_button(1, True) is True and v.alone)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
v.host_key(SP, True)                                   # (his release lost: Uplink's window left with SPACE down)
v.step(1.0, 'BRIEF30A', 25, 1194, True)
check('SPACE whose release was lost, pressed 1 s later: a new press, alone', v.host_key(SP, True) is True and v.alone)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
v.host_key(SP, True)
for i in range(1, 30):                                 # (SPACE held: Windows repeats it ~30 a second)
    v.step(i / 30.0, 'BRIEF30A', 10 + i // 2, 1194, True)
    v.host_key(SP, True)
check('SPACE held 1 s (its repeats): no override', v.host and not v.alone)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
check('Esc pressed: kept, no override yet', v.host_key(ESC, True) is True and not v.alone)
_, press = v.step(1.0, 'BRIEF30A', 25, 1194, True)
check('... held 1 s: not yet', press is False and not v.alone)
_, press = v.step(1.0 + cs.ESC_HOLD_S, 'BRIEF30A', 48, 1194, True)
check('... held ESC_HOLD_S: he skips alone', press is True and v.alone)
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
v.host_key(ESC, True); v.host_key(ESC, False)
_, press = v.step(2.0, 'BRIEF30A', 40, 1194, True)
check('Esc let go before ESC_HOLD_S: no override', press is False and not v.alone)

print('one video holds his presses HOLD_MAX s at most')
v = voter()
for t in range(0, 22):
    v.guest_msg(cs.vote_packet(v.num, False), float(t))
    out, _ = v.step(float(t), 'SCEN18A', 10 + 15 * t, 3129, True)
    if t == 19:
        check('19 s: still held', v.holding() and v.host_key(W, True) is True)
check('past HOLD_MAX: his presses go to the game, the line says so (FREE)', not v.holding() and v.host_key(SP, True) is False
      and flags_of(out) & cs.FREE, cs.parse(out))
v = voter()
for t in range(0, 26):                                # (a video starting again every 8 s, an AFK guest)
    v.guest_msg(cs.vote_packet(v.num, False), float(t))
    v.step(float(t), 'LOOPA', 10 + 15 * (t % 8), 1000, True)
check('a video that starts again: its held time carried over, free past HOLD_MAX', v.open and not v.holding()
      and v.host_key(W, True) is False)
v.step(30.0, '', NONE, 0, True)
v.guest_msg(cs.vote_packet(0, False), 39.9)
v.step(40.0, 'OTHER', 10, 1000, True)
check('another video later: held again', v.holding())

print('Alt + X always goes')
v = voter()
v.step(0.0, 'BRIEF30A', 10, 1194, True)
check('X alone: kept', v.host_key(cs.QUIT_KEY, True) is True)
v.host_key(cs.QUIT_KEY, False)
check('Alt then X: both go (the game quits)', v.host_key(LALT, True) is False and v.host_key(cs.QUIT_KEY, True) is False)
v.host_key(cs.QUIT_KEY, False); v.host_key(LALT, False)
check('Alt let go: X kept again', v.host_key(cs.QUIT_KEY, True) is True)

print('all passed' if ok_all else 'SOME FAILED')
sys.exit(0 if ok_all else 1)

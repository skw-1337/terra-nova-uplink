# Co-op: an unexpected error in the guest's code no longer stops the bridge, and with it the host's game.
# The bridge's main loop has no try: an exception in coop_guest.py (or a module it calls) ended the bridge, and the
# launcher closes the game it started once its bridge ends (HOST A GAME): the mission was lost for both players. A game
# left open (an attached game, a bridge killed) kept the guest's teammate in TN+ coop's hands (its cave runs the player's
# control pass for that suit, its AI off) with nobody to drive it.
# - protect(Guest): the methods the bridge calls are wrapped. An error goes to the co-op log with its traceback (the
#   first of each kind; then a count, once a minute) and the bridge goes on.
# - step (the guest's turn, each pass of the bridge): after ERRORS_MAX failed passes in a row his teammate is given back
#   to the game's AI (take(0), then release) and his turn rests a while (PAUSE_S, twice as long each time it happens
#   again, up to PAUSE_MAX) before it is tried again: an error that came from a state of the game it did not expect
#   lets him play on once that state has gone.
# - release(g): the cave's switch and commands back to 0 (G_ON, G_FIRE, G_JUMP, G_CTRL), only where the cave is (its code
#   tests G_ON first; without the co-op build these addresses are the game's own memory). The bridge calls it when it
#   starts (a bridge before it may have died with a guest on) and when it ends (atexit).
import os, struct, sys, time, traceback

G_ON, G_FIRE, G_JUMP, G_CTRL, CTRL_N = 0x46C000, 0x46C001, 0x46C004, 0x46C020, 0x28
CAVE = 0x46B040                         # TN+ coop's code (coop_guest.py CAVE)
CAVE_TEST = b'\x80\x3d\x00\xc0\x46\x00\x00'   # cmp byte [G_ON], 0: its first test, after one call (TNPlusCoop.cs)
ERRORS_MAX = 5
PAUSE_S, PAUSE_MAX = 10.0, 60.0
SAY_AGAIN = 60.0                        # the same error: counted, said again once a minute
# the Guest methods the bridge calls (live_bridge.py), and what one gives back when it fails (None: nothing)
CALLED = ('step', 'fx29', 'beams', 'bolts', 'anims', 'dust', 'relay', 'smoke', 'weather', 'tiles', 'host_id', 'subv')


def _say(msg):
    m = sys.modules.get('coop_guest')
    (getattr(m, 'print', None) or print)(msg, flush=True)   # (coop_guest.print: the console and the co-op log)


def cave_here(g):
    try:
        return CAVE_TEST in g.read(CAVE, 16)
    except Exception:
        return False


def release(g, why=''):
    """the guest's teammate back to the game's AI: the cave's switch off, its fire, jump and commands cleared. Only
    where the cave is. True when written"""
    try:
        if not cave_here(g):
            return False
        was = g.read(G_ON, 1)[0]
        g.write(G_ON, b'\x00')
        g.write(G_FIRE, b'\x00')
        g.write(G_JUMP, b'\x00')
        g.write(G_CTRL, bytes(CTRL_N))
        if why and was:
            _say('coop: %s: the co-op switch was on, turned off (the guest\'s teammate back to the game\'s AI)' % why)
        return True
    except Exception:
        return False


class _State:
    def __init__(self):
        self.errors = {}                  # (method, kind, place) -> [count, last said]
        self.row = 0                      # step: failed passes in a row
        self.pause_until = 0.0
        self.pause = PAUSE_S
        self.failing = False              # step failed since it last ran through
        self.total = 0


def _state(guest):
    st = guest.__dict__.get('_guard')
    if st is None:
        st = guest.__dict__['_guard'] = _State()
    return st


def _where(ex):
    tb = traceback.extract_tb(ex.__traceback__)
    return '%s:%d' % (os.path.basename(tb[-1].filename), tb[-1].lineno) if tb else '?'


def _failed(guest, st, name, ex):
    st.total += 1
    now = time.time()
    k = (name, type(ex).__name__, _where(ex))
    e = st.errors.setdefault(k, [0, 0.0])
    e[0] += 1
    if e[0] == 1:
        _say('coop: ERROR in the guest\'s %s (the bridge goes on): %r\n%s' % (
            name, ex, ''.join(traceback.format_exception(type(ex), ex, ex.__traceback__)).rstrip()))
        e[1] = now
    elif now - e[1] >= SAY_AGAIN:
        _say('coop: the same error in the guest\'s %s, %d times so far (%s): %r' % (name, e[0], k[2], ex))
        e[1] = now
    if name != 'step':
        return
    st.row += 1
    st.failing = True
    if st.row < ERRORS_MAX:
        return
    st.row = 0
    st.pause_until = now + st.pause
    _say('coop: %d errors in a row in the guest\'s turn: his teammate goes back to the game\'s AI, his turn tried again in '
         '%.0f s' % (ERRORS_MAX, st.pause))
    st.pause = min(PAUSE_MAX, st.pause * 2)
    try:
        guest.take(0)
    except Exception:
        pass
    release(guest.g)


def _wrap(name, fn):
    def guarded(self, *a, **k):
        st = _state(self)
        if name == 'step' and st.pause_until and time.time() < st.pause_until:
            return None
        try:
            r = fn(self, *a, **k)
        except Exception as ex:               # (SystemExit, KeyboardInterrupt: the bridge's own ways out, not caught)
            _failed(self, st, name, ex)
            if name == 'host_id':                # (the plain player word: the bridge needs an entity)
                return struct.unpack('<H', self.g.read(self.pid_addr + 2, 2))[0]
            return None
        if name == 'step':
            st.row = 0
            if st.failing:
                st.failing = False
                _say('coop: the guest\'s turn ran through again (%d errors so far)' % st.total)
        return r
    guarded.__name__, guarded.__doc__, guarded.__wrapped__ = fn.__name__, fn.__doc__, fn
    return guarded


def protect(cls, names=CALLED):
    """wrap the class's methods the bridge calls (once)"""
    for n in names:
        fn = cls.__dict__.get(n)
        if fn is not None and not hasattr(fn, '__wrapped__'):
            setattr(cls, n, _wrap(n, fn))
    return cls

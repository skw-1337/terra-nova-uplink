# Co-op: a key of the game pressed in the HOST's game for the guest (his "Call dropship", coop_guest.py
# call_dropship), the way the order wheel types its keys (orders.py tap):
#   - the key the host's keyboard has for the game's command: Terra Nova Plus lets him move a command to another key or
#     chord (its table in the game, the bridge's touche_du_jeu); the game's own key posted as it is reached another
#     command, or none, when he had moved it;
#   - his own Shift, Ctrl and Alt let go in the game for the time of the key, and pressed again after if he still holds
#     them: the game's key posted while he held Alt reached DOSBox as Alt + the key (Alt+Enter: DOSBox's full screen
#     switch, and no dropship), with Ctrl or Shift as another command of the game.
# The key is held HOLD seconds (the game sees it at its next picture), his modifiers come back GAP seconds after it
# is let go. Each step runs from the bridge's loop (step), never a wait in it. A press asked while an order of the wheel
# is being typed (busy) waits for it, up to WAIT seconds.
import time

HOLD, GAP, WAIT = 0.06, 0.06, 1.0
MODS = (0x1D, 0xE01D, 0x38, 0xE038, 0x2A, 0x36)       # Ctrl, Alt, Shift (left and right)
MOD_KEY = {1: 0x2A, 2: 0x1D, 3: 0x38}                  # TN+'s modifier of a key (1 Shift, 2 Ctrl, 3 Alt) -> its key


class GameKey:
    def __init__(self, post_key, key_for, held, lock, repeats=None, busy=lambda: False, log=print):
        """post_key(scancode, down): a key to the game (the bridge's); key_for(sc): the host's (scancode, modifier)
        for the game's plain key sc, None when it has none (touche_du_jeu); held: the keys the host holds now (the
        bridge's joueur, read live); lock: the bridge's key lock (touches); repeats: the bridge's held keys it repeats
        (tenues: this key is never repeated); busy(): an order's keys are being typed"""
        self.post_key, self.key_for, self.held, self.lock = post_key, key_for, held, lock
        self.repeats, self.busy, self.log = repeats, busy, log
        self.step_n, self.t, self.key, self.mod, self.away = 0, 0.0, 0, 0, []
        self.want, self.want_t = None, 0.0

    def press(self, sc):
        """the game's plain key sc pressed in the host's game as soon as it can be: True when it goes (or waits for
        an order's keys), False when the host's keyboard has no key for it any more, or a press is still going"""
        if self.step_n or self.want is not None:
            return False
        if self.key_for(sc) is None:
            return False
        self.want, self.want_t = sc, time.time()
        self.step(self.want_t)
        return True

    def going(self):
        return bool(self.step_n) or self.want is not None

    def step(self, now=None):
        """from the bridge's loop: the next step of the press on its way"""
        now = time.time() if now is None else now
        if self.want is not None and not self.step_n:
            if self.busy():
                if now - self.want_t > WAIT:
                    self.log('coop keys: key %#x dropped (an order\'s keys were going)' % self.want)
                    self.want = None
                return
            k = self.key_for(self.want)
            self.want = None
            if k is None:
                return
            self.key, self.mod = k[0], MOD_KEY.get(k[1], 0)
            with self.lock:
                self.away = [x for x in self.held if x in MODS]
                for x in self.away:                     # (his own Shift / Ctrl / Alt up: the key alone)
                    self.post_key(x, False)
                if self.mod:
                    self.post_key(self.mod, True)
                self.post_key(self.key, True)
                if self.repeats is not None:
                    self.repeats.pop(self.key, None)    # (never repeated: one press)
            self.step_n, self.t = 1, now
        elif self.step_n == 1 and now - self.t >= HOLD:
            with self.lock:
                self.post_key(self.key, False)
                if self.mod:
                    self.post_key(self.mod, False)
            self.step_n, self.t = 2, now
        elif self.step_n == 2 and now - self.t >= GAP:
            with self.lock:
                for x in self.away:                     # (those he still holds: pressed again)
                    if x in self.held:
                        self.post_key(x, True)
            self.step_n, self.away = 0, []

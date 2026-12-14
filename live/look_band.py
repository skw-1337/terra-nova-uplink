# The host's own look and the game camera's dead band (14/12/2026: "rarely, with no input, the view moves a few pixels
# by itself and stays"). live_bridge.py sends Uplink the game's heading and pitch as they are now while his mouse moves
# and 80 ms on (own_look.gd), then the game's saved final camera (savh / savp: what its last picture drew, a hit's
# shake with it). But the game's camera routine (__FF.EXE, EN 0x2695A0 region) keeps drawing its saved camera while the
# place is within 0x40 and the heading and the pitch within 15 units of it: a mouse's last count or two never reach
# the picture, and 80 ms after the mouse stopped the view sent stepped back by that leftover (12 units of yaw, 8 of
# pitch a count), and stayed.
# LookBand.live() says which to send: the live heading and pitch inside the window, and after it (TN_VIEW_DEADBAND_HOLD
# on, as it comes) as long as the saved camera stays within BAND of them, inside the dead band; a bigger difference (a
# hit's shake, the game turning the suit) goes back to the saved camera. Leaving the live values for the saved ones with
# a difference is logged ("own look: window closed, drawn view steps by", at most a line every EVERY_S; TN_VIEW_BAND_LOG=0:
# not). TN_VIEW_DEADBAND_HOLD=0: the saved camera right after the window, as before.
import os
import time

HOLD_ON = os.environ.get('TN_VIEW_DEADBAND_HOLD') != '0'
LOG_ON = os.environ.get('TN_VIEW_BAND_LOG') != '0'
BAND = 0x10
EVERY_S = 2.0


def sdiff(a, b):
    """a - b on the 16-bit circle"""
    return ((a - b + 0x8000) & 0xffff) - 0x8000


class LookBand:
    def __init__(self, hold=None, log_on=None, log=print, now=time.time):
        self.hold = HOLD_ON if hold is None else hold
        self.log_on = LOG_ON if log_on is None else log_on
        self.log, self.now = log, now
        self.on_live = False          # the last view sent was the live heading and pitch
        self.log_t, self.held = -1e9, 0
        self.holds = 0                # (tests: steps kept live past the window)

    def live(self, window, live, sav):
        """True: send the live heading and pitch. window: within 80 ms of his last turn; live: (heading word with the
        head's, pitch word, positive = down); sav: the saved camera's (savh, savp) words, None when not usable"""
        d = None if sav is None else (sdiff(sav[0], live[0]), sdiff(sav[1], live[1]))
        keep = window
        if not keep and self.hold and self.on_live and d is not None and abs(d[0]) < BAND and abs(d[1]) < BAND:
            keep = True
            self.holds += 1
        if not keep and self.on_live and d is not None and d != (0, 0) and self.log_on:
            t = self.now()
            if t - self.log_t >= EVERY_S:
                self.log('own look: window closed, drawn view steps by (%+d, %+d)%s' % (
                    d[0], d[1], ' [%d more since the last line]' % self.held if self.held else ''))
                self.log_t, self.held = t, 0
            else:
                self.held += 1
        self.on_live = keep
        return keep

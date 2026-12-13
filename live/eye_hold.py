# The view's eye held still while its suit stands still (live_bridge.py oeil: the host's and the solo player's view;
# coop_guest.py game_eye: the guest's). The eye is read from the suit's record, past its neck on the line from the
# pelvis (joints 8 and 9), read while the game may be posing the suit. Rarely, with nobody moving, the view moved by a
# few pixels by itself, on the host and on the guest alike (13/12/2026). Read in the code (not caught in a log): of
# what places the camera at rest, the place and the heading are whole words of the entity, the pitch a word, and the
# Godot side eases only when its target changes (live/test_view_still.gd); the eye is the one value made of several
# reads of a record the game rewrites, and its sanity window (0.15 to 0.9 up, 0.15 across) lets a record caught half
# written, or the pose's own small changes, through by a few centimetres. Now, while the suit keeps its place and its
# heading (and the host's pitch: whatever else it is given), the eye it has is kept:
#  - a change under DEAD is not taken at all;
#  - a bigger one (crouching, standing up: 0.14 at once) is taken once a later read agrees with it (within DEAD) and
#    the eye has been off what it has for CONFIRM s (a record half written lasts less than one of the game's pictures,
#    which come 65 to 98 a second). Another value meanwhile starts the candidate again. (Laptop review, 13/12/2026: by
#    the time alone, CONFIRM being shorter than the bridge's tick, two different torn reads in a row were taken);
#  - once one is taken, the next ones too, as soon as a second read agrees, for FOLLOW s after the last (a crouch or a
#    stand-up spread over a few pictures, 2 cm or more each: before, each new value started CONFIRM again and the eye
#    stayed up until the pose stopped, then jumped; a torn read alone is not taken there either);
#  - the suit moved or turned: the eye as read, at once (walking, jumping, turning: as before).
# TN_EYE_HOLD=0 (eye_hold = 0 in the launcher's settings): as before.
import os, time

ON = os.environ.get('TN_EYE_HOLD') != '0'
DEAD = 0.012                         # units, on any axis
CONFIRM = 0.012                      # s
FOLLOW = 0.05                        # s


class EyeHold:
    def __init__(self, on=ON, clock=time.monotonic):
        self.on, self.clock, self.st = on, clock, {}

    def take(self, key, where, off):
        """key: whose eye (an entity); where: what places the suit (compared whole: its raw place, heading...); off:
        the eye over it as read now (a tuple). Returns the eye to use"""
        off = tuple(off)
        if not self.on:
            return off
        now = self.clock()
        s = self.st.get(key)
        if s is None or s[0] != where:
            self.st[key] = [where, off, None, now, -1.0]
            return off
        held, cand = s[1], s[2]
        if max(abs(a - b) for a, b in zip(off, held)) < DEAD:
            s[2] = None                                     # (back to what it has: whatever was in between is gone)
            return held
        same = cand is not None and max(abs(a - b) for a, b in zip(off, cand)) < DEAD
        if same and (now < s[4] or now - s[3] >= CONFIRM):
            s[1], s[2], s[4] = off, None, now + FOLLOW      # (read again and lasted, or the pose on its way: taken)
            return off
        if cand is None:
            s[3] = now                                      # (off what it has from now on)
        s[2] = off                                          # (another value: the candidate starts again)
        return held

    def forget(self, key=None):
        if key is None:
            self.st.clear()
        else:
            self.st.pop(key, None)

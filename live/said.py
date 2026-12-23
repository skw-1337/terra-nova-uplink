# What the launcher reads of the Python programs it starts (their lines, through a pipe). Its window closed, the game goes
# on without it; but the pipe is cut then, and the next print stopped the program: the bridge (Uplink left on a still
# picture) or the one taking the menus to a mission (the player left halfway). keep_going(): such a line is dropped, and
# the program goes on.
import sys


class Lines:
    """stdout or stderr, whose lines nobody may be reading any more"""

    def __init__(self, f):
        self.f = f

    def write(self, s):
        try:
            return self.f.write(s)
        except (OSError, ValueError):
            return len(s)

    def flush(self):
        try:
            self.f.flush()
        except (OSError, ValueError):
            pass

    def __getattr__(self, name):
        return getattr(self.f, name)


def keep_going():
    sys.stdout, sys.stderr = (f if f is None or isinstance(f, Lines) else Lines(f) for f in (sys.stdout, sys.stderr))

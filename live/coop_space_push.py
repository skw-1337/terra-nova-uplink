# The co-op guest's push on a press of Space while he walks. OFF unless TN_COOP_SPACE_PUSH=1.
#
# The game's key handler (0x2D8568, read in Freefall), on each press of Space, lights the jets and, when its player
# stands with both feet down while a forward / back or a side-step command is held, kicks his body once: 60 along
# the ground (forward or back; sideways when he side-steps) and 40 up, half the Bound's 120 / 80, through the same
# routine. The bridge's jets (coop_guest.py jets) only have the lift. This kick goes through the same mailbox as his
# Bound (coop_guest.kick), with the Bound's own test of "both feet down".
# Not on by default: on the hidden rig (07/12/2026, mission 21) the HOST's own flat speed did not change in any
# clear way when Space was tapped while he walked (-0.19 to +0.23 units/s over some twenty taps, mean about +0.03: the noise
# of the measure), so there is nothing measured to set the guest's against; and with a looser ground test the
# guest gained 0.3 units/s at every tap, which the host does not.
import math, os

ON = os.environ.get('TN_COOP_SPACE_PUSH') == '1'
PUSH = (60, 40)                      # the kick: along the ground, up


def press(gu, fwd, side):
    """Space went down (gu: coop_guest.Guest; fwd, side: his move keys held, each -1 / 0 / 1)"""
    if not ON or not gu.gid or not (fwd or side):
        return False
    try:
        if gu.stance is None:                              # both feet down, as coop_guest.jump_ok has it for his Bound:
            down = gu.grounded(gu.gid)                     # the game's contact bytes, or, his feet not drawn on the
        else:                                              # host's screen, the stance after each of his footsteps
            down = gu.clock() <= gu.stance and gu.near_ground(gu.gid)
        if not down:
            return False
        a = math.copysign(math.pi / 2, side) if side else (0.0 if fwd > 0 else math.pi)
        h = gu.u16(gu.master + 0x25 * gu.gid + 0x1B) / 65536 * 2 * math.pi + a
        gu.kick(int(math.cos(h) * PUSH[0] * 65536), int(math.sin(h) * PUSH[0] * 65536), PUSH[1] << 16)
        return True
    except Exception:                                      # (a read of the game gone wrong: no push this time)
        return False

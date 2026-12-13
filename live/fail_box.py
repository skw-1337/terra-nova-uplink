# The game's own "Abort Mission?  Yes / No" box, opened by itself 5 s after a mission's objectives have failed (MISS16,
# campaign position 22: Clansman Petrovsk dead). The game pauses and waits for the answer; Terra Nova Plus's wide
# display does not draw the box (the game draws it in its 320 x 400 screen, inside the 3D window that TN+ covers with
# its own picture), so the player saw a frozen cockpit (12/12/2026). While the box is open, the bridge sends the
# game's own 320 x 400 screen (the box in it) in place of the photograph of the game's window; the player's click on
# Yes or No reaches the game as any click on its screens does.
#   The box's code (EN 0x283DC0): "mov byte [shown], 1 / call dialog / test eax, eax / je +0x17 / mov edi, 1 /
#   mov [aborted], edi ..."; [shown] is cleared when a mission starts. The dialog (EN 0x246094) clears [answered] as
#   it opens, then waits ("cmp byte [answered], 0 / jne / call wait / cmp byte [answered], 0 / je") until a button
#   sets it. Open = shown 1 and answered 0, in a mission (the mouse's frame 320 x 400: the menus' dialogs use the same
#   routine on their 640 x 480 screens, already photographed whole).
#   TN_FAIL_BOX=0: as before (the window's photograph only).
import os
import re
import struct

ON = os.environ.get('TN_FAIL_BOX', '1') != '0'
SB = 0x46612C                       # TN+'s HD code: the game's 320 x 400 screen (640 bytes a row, the first 320 used)

_SHOWN = re.escape(bytes.fromhex('c605')) + b'(....)' + re.escape(bytes.fromhex('01e8')) + b'....' + \
    re.escape(bytes.fromhex('85c07417bf01000000893d')) + b'(....)'
_ANSWERED = re.escape(bytes.fromhex('803d')) + b'(....)' + re.escape(bytes.fromhex('00750ee8')) + b'....' + \
    re.escape(bytes.fromhex('803d')) + b'(....)' + re.escape(bytes.fromhex('0074f2'))


def _data(pat, code):
    for m in re.finditer(pat, code, re.S):
        v = [struct.unpack('<I', b)[0] for b in m.groups()]
        if all(0x300000 <= a < 0x500000 for a in v): return v
    return None


def find(code):
    """(shown, answered) addresses in the game's code, or None (another exe: nothing done)"""
    s, a = _data(_SHOWN, code), _data(_ANSWERED, code)
    if not s or not a or a[0] != a[1]: return None
    return s[0], a[0]


def is_open(read, adr, frame):
    return bool(adr) and tuple(frame) == (320, 400) and read(adr[0], 1) == b'\x01' and read(adr[1], 1) == b'\x00'


def screen(read, adr, frame, pal_adr):
    """the game's 320 x 400 screen in RGB (400 x 320 x 3, numpy) while the box is open, else None"""
    if not ON or not is_open(read, adr, frame): return None
    import numpy as np
    sb = struct.unpack('<i', read(SB, 4))[0]
    if not 0x100000 <= sb < 0x4000000: return None      # (no HD screen: the game's window shows the box itself)
    px = read(sb, 640 * 400)
    pal = read(pal_adr, 768)
    if not px or len(px) < 640 * 400 or not pal or len(pal) < 768: return None
    scr = np.frombuffer(px, np.uint8).reshape(400, 640)[:, :320]
    return np.frombuffer(pal, np.uint8).reshape(256, 3)[scr]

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
# The game's other screens that hold a mission (13/12/2026, ZONES_GRISES_jeu): its Yes / No boxes "Exit Terra Nova?"
# (Alt+X) and "Abort Mission?" (Ctrl+Esc), and its own pause (P, "Paused"), are drawn in the same 320 x 400 screen, and
# were not seen either. The general rule (mission_screen): in a mission, while the game itself holds it (its pause flag,
# the photo mode's apart), in the mission's own video mode (0x8A: the help page H switches to another, 0x69, and its
# 320 x 400 screen then holds leftovers; the options page O is 640 x 480), the game's screen is sent. It covers the fail
# box too (the game pauses for it), so its "shown" flag, left set after a No, no longer matters.
#   TN_GAME_BOX=0: the fail box's own rule only (as fe9f7a9).
# A box waits for its answer (dialog_waiting): the dialog (EN 0x246094) puts its key handler (EN 0x245788: Y / Enter
# Yes, N / Esc No, its two buttons) first in the game's list of handlers (EN 0x446EF0: next, ..., +0xD the handler; the
# list's end is its own head + 8) and its answer takes it out (replaced by a do-nothing). The pause alone (P) has no
# such handler. While a box waits in a mission the bridge does not pass Enter on (it is the game's Yes: Alt+X then
# Enter quits to DOS, Ctrl+Esc then Enter aborts the mission, and Enter is also the key that calls the dropship).
#   TN_BOX_ENTER=0: Enter passed on as before.
#   The list not read to its end (a read that fails, a broken pointer, more than WALK handlers): not known (None), and
# taken as "a box may be up" (laptop review, 13/12/2026: a read error said "no box" and a real Yes / No box was hidden
# behind Uplink's "Paused"): the game's screen is sent, and Enter held while the game is paused.
#   One dialog for every box (checked in the EN and FR code images, 13/12/2026): the game has a single Yes / No routine
# (0x246094 in both), the only place its handler is installed; its seven callers include Alt+X's box (string
# 0x16F00B5, called from 12 key handlers), Ctrl+Esc's "Abort Mission?" and the failed mission's (0x16F00B9), two
# others (0x16D0010) and one more (0x16F00C8). find_dialog's handler therefore stands for all of them (test_fail_box.py, TN_CODE_IMAGES).
# The game's pause alone (P: no Yes / No box waits, plain_pause) is not sent as the game's screen (13/12/2026, laptop
# host: its raw 320 x 400 picture, pixelated terrain and the "Paused" box, in place of Uplink's HD view): Uplink keeps
# its 3D view with a small "Paused" note (the bridge's 'MOD' says so, viewer.gd). Only a real box (the fail box, Alt+X,
# Ctrl+Esc: dialog_waiting) brings the game's screen. No dialog found in this exe: the screen as before (a box could
# not be told from the pause). The options page (O, Uplink's "Game menu") is 640 x 480, outside this rule: it is
# photographed whole as the game's other menus, since the player must see it and click in it.
#   TN_PAUSE_VIEW=0 (pause_view = 0 in the launcher's settings): the pause sends the game's screen, as e293e80.
import os
import re
import struct

ON = os.environ.get('TN_FAIL_BOX', '1') != '0'
GAME = ON and os.environ.get('TN_GAME_BOX', '1') != '0'      # the general rule (mission_screen)
NO_ENTER = os.environ.get('TN_BOX_ENTER', '1') != '0'        # Enter held back while a box waits (dialog_waiting)
PAUSE_VIEW = os.environ.get('TN_PAUSE_VIEW', '1') != '0'     # the pause alone keeps Uplink's view (plain_pause)
MISSION_MODE = 0x8A                 # the BIOS video mode byte (0x449) in a mission's 3D (the help page: 0x69)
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


def _sb(read, pal_adr):
    """the game's 320 x 400 screen in RGB (400 x 320 x 3, numpy), or None (no HD screen)"""
    import numpy as np
    sb = struct.unpack('<i', read(SB, 4))[0]
    if not 0x100000 <= sb < 0x4000000: return None      # (no HD screen: the game's window shows the box itself)
    px = read(sb, 640 * 400)
    pal = read(pal_adr, 768)
    if not px or len(px) < 640 * 400 or not pal or len(pal) < 768: return None
    scr = np.frombuffer(px, np.uint8).reshape(400, 640)[:, :320]
    return np.frombuffer(pal, np.uint8).reshape(256, 3)[scr]


def screen(read, adr, frame, pal_adr):
    """the game's 320 x 400 screen in RGB (400 x 320 x 3, numpy) while the box is open, else None"""
    if not ON or not is_open(read, adr, frame): return None
    return _sb(read, pal_adr)


def held(read, pause_adr, frame):
    """the general rule's game side: the mouse's frame 320 x 400, the game's pause flag set, the mission's video mode"""
    try:
        return bool(pause_adr) and tuple(frame) == (320, 400) and read(pause_adr, 1) not in (b'', b'\x00', None) \
            and read(0x449, 1) == bytes([MISSION_MODE])
    except Exception:
        return False


def mission_screen(read, pause_adr, frame, pal_adr, in_mission=True):
    """the game's 320 x 400 screen while it holds a mission itself (a box, its pause), else None. in_mission: the
    caller's own checks (a mission is being played, the photo mode's pause is not this)"""
    if not GAME or not in_mission or not held(read, pause_adr, frame): return None
    return _sb(read, pal_adr)


def plain_pause(read, pause_adr, frame, dialog, fail_adr=None, in_mission=True):
    """the game holds the mission with its pause alone (P): the general rule's hold, and no Yes / No box waiting (the
    dialog's handler not in the list, the fail box not open). False when the dialog was not found (dialog None: a box
    can't be told from the pause), when its list could not be read to its end (dialog_waiting None: a box may be up,
    the game's screen is sent as before) or TN_PAUSE_VIEW=0"""
    if not (PAUSE_VIEW and GAME and in_mission and dialog) or not held(read, pause_adr, frame): return False
    try:
        return dialog_waiting(read, dialog) is False and not is_open(read, fail_adr, frame)
    except Exception:
        return False


WALK = 32                           # (dialog_waiting: the most handlers walked in the game's list)
_DIALOG = re.escape(b'\xb8') + b'(....)' + re.escape(bytes.fromhex('30ed31d231db882d')) + b'(....)' + re.escape(b'\x88\x2d') + \
    b'(....)' + re.escape(bytes.fromhex('31c9e8')) + b'(....)'
_HOOK = bytes.fromhex('5689c684c9740cb8')      # its handler's install: "push esi / mov esi, eax / test cl, cl / je / mov eax, [list]"


def find_dialog(code, base=0x200000):
    """(answer handler, answered flag, handlers' list head) of the game's Yes / No dialog, from its code read at base
    (EN 0x245788, 0x35979E, 0x446EF0; FR 0x2457D4, 0x3597BA, 0x446FA0), or None: "mov eax, handler / xor ch, ch /
    xor edx, edx / xor ebx, ebx / mov [answered], ch / mov [answered + n], ch / xor ecx, ecx / call install", the
    install's "mov eax, list" """
    for m in re.finditer(_DIALOG, code, re.S):
        h, a, a2, rel = [struct.unpack('<I', b)[0] for b in m.groups()]
        if not (0x200000 <= h < 0x340000 and 0x300000 <= a < 0x500000 and 0x300000 <= a2 < 0x500000): continue
        o = (m.end() + rel) & 0xFFFFFFFF          # (the call's target, in code)
        if o + 12 > len(code) or code[o:o + 8] != _HOOK: continue
        head = struct.unpack('<I', code[o + 8:o + 12])[0]
        if 0x300000 <= head < 0x500000: return h, a, head
    return None


def dialog_waiting(read, d):
    """the game's Yes / No dialog waits for its answer: its key handler in the game's list (any screen: the caller
    checks it is a mission's). True / False, or None when it can't be told (a read that fails, a pointer out of the
    game's memory, the list not ended in WALK steps; a mission's list holds 4 or 5: snapshots of 12/12/2026): the
    callers then take a box as possibly up (plain_pause sends the game's screen, Enter held while the game is paused).
    No dialog found in this exe: False (the callers check it themselves)"""
    if not d: return False
    h, ans, head = d
    try:
        a = read(ans, 1)
        if not a: return None
        if a != b'\x00': return False
        p = struct.unpack('<I', read(head, 4))[0]
        for _ in range(WALK):
            if p == head + 8: return False
            if not 0x1000 <= p < 0x4000000: return None
            if struct.unpack('<I', read(p + 0xD, 4))[0] == h: return True
            p = struct.unpack('<I', read(p, 4))[0]
    except Exception:
        return None
    return None


def is_enter(sc, mapped=None):
    """Enter, the keypad's Enter, or a key Terra Nova Plus gives the game as Enter (mapped: its table's word for that key
    with the modifiers held, 0x8000 | the game's key). (Not Ctrl+M: the game's own key table, EN 0x365708, has no Ctrl
    character for M, so the box reads 'm', not 13)"""
    return sc in (0x1C, 0xE01C) or mapped == 0x801C


def hold_enter(sc, frame, waiting, mapped=None):
    """the key is not sent to the game: Enter while one of its boxes waits for its answer over a mission (frame 320 x
    400; waiting: dialog_waiting). The pause alone (P) has no box: Enter goes (the dropship's key)"""
    return NO_ENTER and bool(waiting) and tuple(frame) == (320, 400) and is_enter(sc, mapped)


class EnterGuard:
    """Enter held back while a box waits, press by press (the bridge's post_key: entree_retenue). The game's boxes act
    on a key's press only: its key events are 0x100 for a press, 0x200 for a release (EN 0x2E382E, FR 0x2E396E), and the
    dialog's handler (EN 0x245788, FR 0x2457D4) answers 0x100 only (checked in the code images, 13/12/2026). A press
    held back is held to its release: its repeats (a box answered meanwhile by N, Esc or a click: Enter still down
    would have reached the game as a new press, the dropship's key) and its release (the game never had its press).
    A release of a press that went (before the box came) goes: the game's key is not left down. Cheap first: the box is
    looked at (waiting(), ~35 reads of the game) only for an Enter key (mapped(): TN+'s word for the key, a few reads)"""

    def __init__(self):
        self.held = set()

    def key(self, sc, down, waiting, mapped=lambda: None):
        """True: not sent to the game"""
        if not down:
            if sc in self.held:
                self.held.discard(sc)
                return True
            return False
        if sc in self.held:
            return True                                     # (a repeat of a press held back)
        if not NO_ENTER:
            return False
        m = mapped() if sc < 0x80 and sc != 0x1C else None
        if not is_enter(sc, m) or not waiting():
            return False
        self.held.add(sc)
        return True


def describe(read, pause_adr, dialog, fail_adr, map_adr):
    """what holds the mission, for the log as the general rule sends the game's screen: a Yes / No box waiting (the
    failed mission's when its flags say so) or no box (the game's pause P, or another of its screens that pauses it in
    the mission's video mode: not told apart offline), with the pause byte, the map's view and the video mode. To be
    checked on the rig (13/12/2026 review): the rule fires on any pause flag in mode 0x8A; whether the game's other
    screens over a mission (its big map, COMM, the mission's end, the death camera) set that flag is seen with this
    line, and the rule narrowed then if one does"""
    try:
        w = dialog_waiting(read, dialog)
        if w:
            what = 'the failed mission\'s box' if fail_adr and read(fail_adr[0], 1) == b'\x01' and \
                read(fail_adr[1], 1) == b'\x00' else 'a Yes / No box'
        elif w is None:
            what = 'a box not ruled out (the game\'s list of handlers not read to its end)'
        else:
            what = 'no box (the game\'s pause, or another screen that pauses it)'
        pb = read(pause_adr, 1) if pause_adr else b''
        mp = struct.unpack('<I', read(map_adr, 4))[0] if map_adr else 0
        vm = read(0x449, 1)
        return '%s; pause byte %s, map view %#x, video mode %s' % (
            what, ('%#x' % pb[0]) if pb else '?', mp, ('%#x' % vm[0]) if vm else '?')
    except Exception as ex:
        return 'not read (%s)' % type(ex).__name__

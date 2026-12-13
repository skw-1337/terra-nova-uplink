# What turns the player's suit that is not a phantom turn (live_bridge.py cap_seul, the "keys: ... turn START ... with
# no mouse move" lines). Before 13/12/2026 only his mouse ('M') counted: a turn with the arrow keys was logged as a
# turn with nothing behind it (host log 20:33:13, "game keys Q D left right [0,0,0,0]": the arrows go to the game as
# extended keys, E0 4B / E0 4D, which its byte of 4B / 4D does not show). A turn key is a known cause too:
#  - a key held through Uplink whose scancode is one of the game's turn keys (Q, D, the arrows, the keypad's 4 / 6,
#    extended or not), unless TN+ moves it to a key that is no turn (its word: bit 15 translated, bit 14 raw, low 7
#    the target, as live_bridge.py tour_garde reads it);
#  - a key TN+ moves onto one of them;
#  - one of the game's own turn key bytes down.
TURN_KEYS = (0x1E, 0x20, 0x4B, 0x4D)


def turn_key(held, word=None, game_down=()):
    """held: the scancodes held (0xE0xx: extended); word(sc): TN+'s word for a plain scancode, or None (no translation);
    game_down: the game's own state of its turn keys (truthy: down). The cause as a short text, or '' (none)"""
    if any(game_down):
        return 'game turn key down'
    for h in held:
        k = h & 0x7F
        if h & 0xE000:
            if k in (0x4B, 0x4D):
                return 'arrow %04X held' % h
            continue
        w = word(k) if word is not None else 0
        tgt = w & 0x7F if w and w & 0x8000 and not w & 0x4000 else k
        if tgt in TURN_KEYS:
            return 'turn key %02X held' % h if tgt == k else 'key %02X held (TN+: %02X)' % (h, tgt)
    return ''

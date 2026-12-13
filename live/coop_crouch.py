# The co-op guest's crouch (his Crouch key: the game's scancode 0x29, sent by his window through his key map).
#
# The game's own key (0x275AB4) toggles its player's suit by the posture byte of its record: standing, it calls
# 0x27E8FC (suit, lean 0xCCC, height factor 0x8000); else 0x27EA60, which puts back what was kept. Both only write
# the suit's record (legs record: suit +0xDE), and every soldier has one, so the bridge writes the same for his suit.
# Measured on the hidden co-op rig (07/12/2026, mission 21, English game, TN+ coop9), the host's own key against the
# same writes on the guest's suit:
#  - the host's key: +0x39D 0 -> 1, +0x2F1 0xE666 -> 0x8000 (old value kept at +0x39E), +0x2FB 0x333 -> 0xCCC (old
#    value kept at +0x3A2), +0x2FD 0; his eye (0x27EC90, from the record's joints 8 and 9) 0.371 -> 0.233 above his
#    entity and 0.018 -> 0.071 ahead, his body's collision centre (edms value 39) 0.187 -> 0.057;
#  - the guest's suit, same writes: eye 0.380 -> 0.240, collision centre 0.193 -> 0.062, at once, whether the host
#    looks at him or not (the joints and the centre follow by themselves each update: his view, read from them in
#    coop_guest.game_eye, goes down with nothing more to do, and his shots leave from there);
#  - walking: the game stands its player up as soon as he walks (0x281151), and the guest's suit too while the host's
#    screen draws it. Not drawn (the host looks away) it stayed crouched and walked on: the bridge stands him up
#    itself when he moves;
#  - the jets do not stand the host up (he comes down crouched): none here either;
#  - byte +0xE2 (1: the legs settle; the game writes it on both ways): back to 0 within 50 ms for a suit the host
#    draws, never for one he does not, and the bridge's Bound reads 1 there as "off the ground" (coop_guest.CONTACT):
#    put back to 0 here when the game has not done it after E2_WAIT.
# His suit stands up again when it stops being his (he took another one, left, the mission ended, the bridge stops),
# if the posture is still the one put here. A destroyed suit is left alone.
# TN_COOP_CROUCH=0: his key does nothing, as before.
# TN_COOP_CROUCH_HOLD=1 (off unless "1"; read by the host's bridge, which runs this): his key is held to crouch, as in
# Counter-Strike: pressed, he crouches if he stands (a press while down does nothing); let go, he stands up if this
# hold put him down and he is still crouched. Walking with it held stands him up as before (tick), and he crouches
# again once he has stood still HOLD_AGAIN with it still held and his suit not destroyed. His window lets his keys go
# when it loses the focus (viewer.gd _play_release_all: Alt-Tab), so he stands up then too. Known limit, as with the
# toggle: where Windows' layout has Alt Gr (AZERTY, QWERTZ, UK or international QWERTY, Colemak...) Alt Gr comes as
# left Ctrl + right Alt, so with Crouch on left Ctrl (the Counter-Strike presets) Alt Gr crouches.
import os, struct, time

ON = os.environ.get('TN_COOP_CROUCH') != '0'
HOLD = os.environ.get('TN_COOP_CROUCH_HOLD') == '1'
HOLD_AGAIN = 0.3                     # s standing still, his key still held, before he crouches again
KEY = 0x29                           # the game's Crouch
POSTURE, SETTLE = 0x39D, 0xE2        # suit record: 0 standing / 1 crouching / 2 lying; the legs' vertical state
FACTOR, FACTOR_KEPT = 0x2F1, 0x39E   # height factor (16.16) and the one it stood with
LEAN, LEAN_KEPT, HEAD_OFF = 0x2FB, 0x3A2, 0x2FD   # lean wanted (word), the one it stood with, the look's rest turn
CROUCH_LEAN, CROUCH_FACTOR = 0xCCC, 0x8000
E2_WAIT = 0.25                       # s


class GuestCrouch:
    def __init__(self, guest, say=print):
        self.guest, self.say = guest, say
        self.gid = 0                  # the suit crouched here (0: none)
        self.rec = 0                  # ... its record's address
        self.settle = None            # (address, when written): byte +0xE2 to put back to 0
        self.said_err = False
        self.hold = False             # HOLD: his key is down (pressed while he drove a suit, not let go yet)
        self.hold_gid = 0             # ... the suit it was pressed for
        self.hold_put = False         # ... this hold put that suit down (let go: up again)
        self.moved_t = 0.0            # ... the last time he walked with it held

    def _ok(self, gid):
        """gid is a soldier whose record is at self.rec (not a slot of the table used again)"""
        gu = self.guest
        return bool(gid) and gu.g.read(gu.master + 0x25 * gid, 2) == b'\x01\x01' and gu.suit(gid) == self.rec

    def key(self, sc, down, active):
        """his key: the game's toggle, on a press while he drives a suit (HOLD: down while held); True when it was
        his crouch key (the caller does not use it)"""
        if not ON or sc != KEY:
            return False
        if HOLD:
            self._hold_key(down, active)
            return True
        gu = self.guest
        if down and active and gu.gid:
            try:
                s = gu.suit(gu.gid)
                if gu.g.read(s + POSTURE, 1)[0]:
                    self.stand(s)
                    self.gid = 0
                    self.say('guest: stands up', flush=True)
                else:
                    self.crouch(s)
                    self.gid, self.rec = gu.gid, s
                    self.say('guest: crouches', flush=True)
            except Exception as ex:
                self._err(ex)
        return True

    def _hold_key(self, down, active):
        """HOLD: pressed, down if he stands; let go (also with no suit: a release always counts), up if this hold put
        him down and he still crouches as put here"""
        gu = self.guest
        try:
            if down:
                if self.hold or not (active and gu.gid):
                    return                                 # (a repeat, or no suit of his: nothing)
                self.hold, self.hold_gid, self.hold_put, self.moved_t = True, gu.gid, False, 0.0
                s = gu.suit(gu.gid)
                if gu.g.read(s + POSTURE, 1)[0] == 0:
                    self.crouch(s)
                    self.gid, self.rec, self.hold_put = gu.gid, s, True
                    self.say('guest: crouches (held)', flush=True)
                return
            was, put, self.hold, self.hold_put = self.hold, self.hold_put, False, False
            if was and put and gu.gid and gu.gid == self.hold_gid == self.gid:
                s = gu.suit(gu.gid)
                if s == self.rec and gu.g.read(s + POSTURE, 1)[0] == 1 and self._crouch_values(s):
                    self.stand(s)
                    self.gid = 0
                    self.say('guest: stands up (let go)', flush=True)
        except Exception as ex:
            self._err(ex)

    def _hold_again(self, moving):
        """HOLD, each turn: his key still held for this suit, he stands (his walk stood him up), has been still for
        HOLD_AGAIN and his suit is not destroyed: down again"""
        gu = self.guest
        if not (self.hold and gu.gid and gu.gid == self.hold_gid):
            return
        now = time.time()
        if moving:
            self.moved_t = now
            return
        if now - self.moved_t < HOLD_AGAIN:
            return
        s = gu.suit(gu.gid)
        if gu.g.read(s + POSTURE, 1)[0] == 0 and gu.armour(gu.gid) > 0:
            self.crouch(s)
            self.gid, self.rec, self.hold_put = gu.gid, s, True
            self.say('guest: crouches again (held, he stopped)', flush=True)

    def crouch(self, s):
        """the game's 0x27E8FC(suit, 0xCCC, 0x8000) on a standing suit, in its order"""
        g = self.guest.g
        was = g.read(s + SETTLE, 1)[0]
        g.write(s + POSTURE, b'\x01')
        self._settle(s, was)
        g.write(s + LEAN_KEPT, g.read(s + LEAN, 2))
        g.write(s + HEAD_OFF, bytes(2))
        g.write(s + LEAN, struct.pack('<H', CROUCH_LEAN))
        g.write(s + FACTOR_KEPT, g.read(s + FACTOR, 4))
        g.write(s + FACTOR, struct.pack('<i', CROUCH_FACTOR))

    def stand(self, s):
        """the game's 0x27EA60(suit): the posture it stood with back"""
        g = self.guest.g
        was = g.read(s + SETTLE, 1)[0]
        g.write(s + POSTURE, b'\x00')
        self._settle(s, was)
        g.write(s + HEAD_OFF, bytes(2))
        g.write(s + FACTOR, g.read(s + FACTOR_KEPT, 4))
        g.write(s + LEAN, g.read(s + LEAN_KEPT, 2))

    def _settle(self, s, was):
        """byte +0xE2 = 1 as the game writes it, when the suit stood on the ground (0); already off it: left as it is"""
        if was == 0:
            self.guest.g.write(s + SETTLE, b'\x01')
            self.settle = (s + SETTLE, time.time())

    def tick(self, moving):
        """each turn of the bridge while he drives a suit: up when he walks (the game does it only for a suit the
        host's screen draws), and byte +0xE2 back to 0 when the game left it"""
        if not ON:
            return
        gu = self.guest
        try:
            if self.settle and time.time() - self.settle[1] >= E2_WAIT:
                a, self.settle = self.settle[0], None
                if gu.g.read(a, 1)[0] == 1 and gu.gid and a == gu.suit(gu.gid) + SETTLE and gu.near_ground(gu.gid):
                    gu.g.write(a, b'\x00')
            if moving and gu.gid:
                s = gu.suit(gu.gid)
                if gu.g.read(s + POSTURE, 1)[0] == 1 and (self.gid == gu.gid or self._crouch_values(s)):
                    self.stand(s)
                    self.gid = 0
                    self.say('guest: stands up (he walks)', flush=True)
            if HOLD:
                self._hold_again(moving)
        except Exception as ex:
            self._err(ex)

    def _crouch_values(self, s):
        """a crouch of this key's kind (kept from a bridge started again): the same lean and factor"""
        g = self.guest.g
        return (struct.unpack('<H', g.read(s + LEAN, 2))[0] == CROUCH_LEAN and
                struct.unpack('<i', g.read(s + FACTOR, 4))[0] == CROUCH_FACTOR)

    def drop(self):
        """the suit is no longer his (another one, he left, the mission ended, the bridge stops): standing again, if it
        is still there, still a soldier with the same record, and still crouched as put here (HOLD: a key still held
        puts no other suit down; its release still comes and finds nothing to do)"""
        gid, self.gid, self.settle, self.hold_put = self.gid, 0, None, False
        if not gid:
            return
        try:
            gu = self.guest
            if self._ok(gid) and gu.armour(gid) > 0 and gu.g.read(self.rec + POSTURE, 1)[0] == 1 and self._crouch_values(self.rec):
                was = gu.g.read(self.rec + SETTLE, 1)[0]
                self.stand(self.rec)
                if was == 0:                               # (nobody ticks for this suit any more: as it was)
                    gu.g.write(self.rec + SETTLE, b'\x00')
                self.settle = None
        except BaseException:
            pass

    def _err(self, ex):
        if not self.said_err:                              # (a read of the game gone wrong: said once)
            self.said_err = True
            self.say('guest: his crouch: %r' % (ex,), flush=True)

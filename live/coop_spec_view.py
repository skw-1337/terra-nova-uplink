# Co-op: the guest without a suit (his suit destroyed, flown out, or none for him: coop_guest.py DOWN, EVAC, SPECTATE)
# watches through the host's eyes. His window had the host's cockpit and its panels ('GCK', 'GPN') but nothing of what
# the game draws for the host over its 3D: the crosshair, the armour indicator, the target's box and lines, the
# brackets, the messages; and while the host was in his full view (G) or on his map it kept the last cockpit, stale.
# Here: what the host's screen shows over the 3D, live, as the bridge's HUD thread has it for the host's own window
# (live_bridge.py send_hud: the screen and what is see-through in its 3D window), in tiles sent as they change:
#   'GPW' + 3D window x, y, width, height (<4h) + flags (u8) + count (<H) + count x (x, y, width, height <4h)
#         + zlib(for each tile: its pixels (the cockpit's palette numbers, 0 where see-through), then one byte a
#           pixel: 255 opaque, 0 see-through)
#   flags: 1 = start afresh (the layer is emptied first: the window or the mode changed, and now and then for a
#   packet that was lost), 2 = the whole screen (the host's full view: no cockpit under it), 4 = the host's map
# The cockpit view: the tiles of the 3D window only (the rest is the cockpit picture and 'GPN'). The full view: the
# whole screen. The host's map (in his HUD, the cockpit around it): the 3D window, opaque. An older window drops
# 'GPW' (coop_net.gd) and stays as it was; the cockpit picture is not touched by any of this.
import struct, time, zlib

TILE = 16
FAST, SLOW = 0.1, 2.0                     # between two packets; SLOW: online, his link full
BPS = 4000.0                              # ... and longer after a big one: under 4 KB a second (a target's box and
                                          # lines crossing the screen while the host turns: 1 KB a packet, 9 KB/s)
FRESH_MIN, FRESH_BPS = 5.0, 300.0         # afresh: every 5 s at least apart, and under 300 bytes a second
F_FRESH, F_WHOLE, F_MAP = 1, 2, 4


class SpecView:
    def __init__(self):
        self.said = False
        self.reset()

    def reset(self):
        """he has a suit again (or the mission ended): the next time starts afresh"""
        self.key, self.last, self.fresh_t, self.fresh_gap, self.sent_t, self.wait = None, {}, 0.0, FRESH_MIN, 0.0, 0.0

    def packet(self, src, big_map, slow=False, now=None):
        """the next 'GPW' packets for the bridge's last picture src (screen, alpha, 3D window, ...); none: nothing
        to send"""
        import numpy as np
        now = time.time() if now is None else now
        scr, alpha, (fx0, fy0, fw, fh) = src[:3]
        if fw < 100 or fh < 100 or fx0 < 0 or fy0 < 0 or fx0 + fw > 320 or fy0 + fh > 400:
            return []                                          # (a menu, the game's own full-screen pages)
        whole = fh > 300
        key = (fx0, fy0, fw, fh, bool(big_map))
        if key != self.key:
            self.key, self.last, self.fresh_t = key, {}, 0.0
        fresh = now - self.fresh_t > self.fresh_gap
        if not fresh and now - self.sent_t < max(self.wait, SLOW if slow else FAST):
            return []
        x0, y0, x1, y1 = (0, 0, 320, 400) if whole else (fx0, fy0, fx0 + fw, fy0 + fh)
        op = alpha != 0
        pix = np.where(op, scr, 0).astype(np.uint8)
        mask = np.where(op, 255, 0).astype(np.uint8)
        heads, data, last = [], [], {}
        for y in range(y0, y1, TILE):
            for x in range(x0, x1, TILE):
                xe, ye = min(x + TILE, x1), min(y + TILE, y1)
                if not op[y:ye, x:xe].any():                   # (see-through: as his layer is until told)
                    if not fresh and (x, y) in self.last:
                        heads.append(struct.pack('<4h', x, y, xe - x, ye - y))
                        data.append(bytes(2 * (xe - x) * (ye - y)))
                    continue
                px = pix[y:ye, x:xe].tobytes() + mask[y:ye, x:xe].tobytes()
                last[(x, y)] = px
                if fresh or self.last.get((x, y)) != px:
                    heads.append(struct.pack('<4h', x, y, xe - x, ye - y))
                    data.append(px)
        self.last = last
        if not heads and not fresh:
            return []
        flags = (F_WHOLE if whole else 0) | (F_MAP if big_map else 0)
        pks, parts = [], [(heads, data)]
        while parts:
            hs, ds = parts.pop(0)
            pk = b'GPW' + struct.pack('<4hBH', fx0, fy0, fw, fh, flags | (F_FRESH if fresh and not pks else 0),
                                      len(hs)) + b''.join(hs) + zlib.compress(b''.join(ds), 6)
            if len(pk) >= 60000 and len(hs) > 1:               # (more than one packet holds: in two halves)
                parts[:0] = [(hs[:len(hs) // 2], ds[:len(hs) // 2]), (hs[len(hs) // 2:], ds[len(hs) // 2:])]
            else:
                pks.append(pk)
        size = sum(len(pk) for pk in pks)
        self.sent_t, self.wait = now, 0.0 if fresh else size / BPS
        if fresh:
            self.fresh_t, self.fresh_gap = now, max(FRESH_MIN, size / FRESH_BPS)
        return pks

    def step(self, guest, big_map, to, slow):
        """one HUD turn while he watches the host"""
        src = guest.hud_src() if guest.hud_src else None
        if not src:
            return
        for pk in self.packet(src, big_map, slow):
            guest.s.sendto(pk, to)
            if not self.said:
                self.said = True
                print('coop: %s the host\'s screen over the 3D for his window, live (%d bytes)' % (
                    time.strftime('%H:%M:%S'), len(pk)), flush=True)

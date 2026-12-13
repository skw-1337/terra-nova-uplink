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
#   packet that was lost), 2 = the whole screen (the host's full view: no cockpit under it), 4 = the host's map,
#   8 = the host's window draws its own dot instead of the game's crosshair (TN_CROSSHAIR = dot: the game's cursor is
#   emptied, so none is in these pixels): the guest's window draws the dot on the host's aim pixel (an older one
#   ignores the bit)
# The cockpit view: the tiles of the 3D window only (the rest is the cockpit picture and 'GPN'). The full view: the
# whole screen. The host's map (in his HUD, the cockpit around it): the 3D window, opaque. An older window drops
# 'GPW' (coop_net.gd) and stays as it was; the cockpit picture is not touched by any of this.
import struct, time, zlib

TILE = 16
FAST, SLOW = 0.1, 2.0                     # between two packets; SLOW: online, his link full
BPS = 4000.0                              # ... and longer after a big one: under 4 KB a second (a target's box and
                                          # lines crossing the screen while the host turns: 1 KB a packet, 9 KB/s)
FRESH_MIN, FRESH_BPS = 5.0, 300.0         # afresh: every 5 s at least apart, and under 300 bytes a second
F_FRESH, F_WHOLE, F_MAP, F_DOT = 1, 2, 4, 8
# The small box under the 3D window (the selected weapon's picture, 146, 226 to 172, 252 in the usual cockpit, 8 rows
# higher in the recon's: coop_guest.py box_rect; the HUD's region 0x265094),
# washed for a moment when the host fires (not ready yet). The cockpit's 3D window ends at row 241: its top rows came
# here every 0.1 s, its bottom rows with the panels ('GPN') every 0.5 to 2 s, so the guest saw the flash lit in its top
# half only (12/12/2026). In the cockpit view the whole box is sent here too, opaque, in one piece over the tiles, as
# soon as it changes (and after any tile that covers part of it). TN_COOP_SPEC_BOX=0: not.
import os
BOX = (146, 226, 172, 252)
SPEC_BOX = os.environ.get('TN_COOP_SPEC_BOX') != '0'


class SpecView:
    def __init__(self):
        self.said = False
        self.reset()

    def reset(self):
        """he has a suit again (or the mission ended): the next time starts afresh"""
        self.key, self.last, self.fresh_t, self.fresh_gap, self.sent_t, self.wait = None, {}, 0.0, FRESH_MIN, 0.0, 0.0

    def packet(self, src, big_map, slow=False, now=None, cross=0, box=BOX):
        """the next 'GPW' packets for the bridge's last picture src (screen, alpha, 3D window, ...); none: nothing
        to send. cross: the host's own crosshair in place of the game's (live_bridge.py 'F': 1 the dot, 2 none). box:
        the small box where the host's cockpit has it (coop_guest.py box_rect: the recon's is 8 rows higher)"""
        import numpy as np
        now = time.time() if now is None else now
        scr, alpha, (fx0, fy0, fw, fh) = src[:3]
        if fw < 100 or fh < 100 or fx0 < 0 or fy0 < 0 or fx0 + fw > 320 or fy0 + fh > 400:
            return []                                          # (a menu, the game's own full-screen pages)
        whole = fh > 300
        dot = cross == 1 and not big_map
        key = (fx0, fy0, fw, fh, bool(big_map), dot, tuple(box))   # (a change: a packet afresh at once)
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
        if SPEC_BOX and not whole and not big_map:
            bx0, by0, bx1, by1 = box
            cover = any(x < bx1 and x + TILE > bx0 and y < by1 and y + TILE > by0
                        for x, y, _, _ in (struct.unpack('<4h', h) for h in heads))
            bop = np.ones((by1 - by0, bx1 - bx0), bool)        # (opaque below the 3D window; in it, what the HUD
            iy0, iy1 = max(by0, fy0), min(by1, fy0 + fh)       # draws only, as the tiles: never the game's own 3D
            ix0, ix1 = max(bx0, fx0), min(bx1, fx0 + fw)       # pixels over his, whatever the window's size)
            if iy0 < iy1 and ix0 < ix1:
                bop[iy0 - by0:iy1 - by0, ix0 - bx0:ix1 - bx0] = op[iy0:iy1, ix0:ix1]
            px = np.where(bop, scr[by0:by1, bx0:bx1], 0).astype(np.uint8).tobytes() + \
                np.where(bop, 255, 0).astype(np.uint8).tobytes()
            last[('box',)] = px
            if fresh or cover or self.last.get(('box',)) != px:
                heads.append(struct.pack('<4h', bx0, by0, bx1 - bx0, by1 - by0))
                data.append(px)
        self.last = last
        if not heads and not fresh:
            return []
        flags = (F_WHOLE if whole else 0) | (F_MAP if big_map else 0) | (F_DOT if dot else 0)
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
        box = guest.box_now() if hasattr(guest, 'box_now') else BOX
        for pk in self.packet(src, big_map, slow, cross=getattr(guest, 'host_cross', 0), box=box):
            guest.s.sendto(pk, to)
            if not self.said:
                self.said = True
                print('coop: %s the host\'s screen over the 3D for his window, live (%d bytes)' % (
                    time.strftime('%H:%M:%S'), len(pk)), flush=True)

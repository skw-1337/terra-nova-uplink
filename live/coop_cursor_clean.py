# The host's game cursor taken out of the co-op guest's copy of his screen (live_bridge.py send_hud -> coop_guest.py's
# cockpit picture). The game draws its cursor into its own picture wherever the host's mouse left it: in the look mode
# it is pinned at the view's middle (the sight, over the 3D, which the guest's cockpit leaves out), but with the
# host's window not started, away (another window in front) or its cursor not taken by the bridge, it stays where it
# was, the red cross over the dashboard, and the guest had it stuck in his cockpit (17/12/2026). Only the pixels the
# cursor's own picture has there, at the place the bridge found it (curseur_place): each one takes the value of its
# nearest pixel that is not the cursor's (the dashboard, the frame's edge, the 3D), screen, alpha and the frame's
# "still" mask alike. TN_COOP_CURSOR_CLEAN=0: not done.
import os

ON = os.environ.get('TN_COOP_CURSOR_CLEAN') != '0'


def _fill(planes, mask):
    """each True of mask (h x w) given, in every plane (same shape), the value of a pixel beside it that is not in mask:
    along its row first, from the nearer end of the run (a 1-pixel arm lying along an edge of the dashboard keeps that
    edge's colour, where its neighbours above and below are the colours on either side), then up / down for what no
    row can give; what has no such neighbour at all is left"""
    m = mask.copy()
    for _ in range(128):
        if not m.any():
            break
        moved = False
        for dirs in (((0, -1), (0, 1)), ((-1, 0), (1, 0))):
            while True:
                done = m.copy()
                for dy, dx in dirs:
                    src = slice(max(0, dy), m.shape[0] + min(0, dy)), slice(max(0, dx), m.shape[1] + min(0, dx))
                    dst = slice(max(0, -dy), m.shape[0] + min(0, -dy)), slice(max(0, -dx), m.shape[1] + min(0, -dx))
                    take = m[dst] & ~m[src] & done[dst]          # (a pixel takes one neighbour, the first that can give)
                    for p in planes:
                        p[dst][take] = p[src][take]
                    done[dst] &= ~take
                if (done == m).all():
                    break
                m, moved = done, True
            if moved:
                break                                        # (rows first again for what is left)
        if not moved:
            break
    return m


def erase(scr, alpha, still, win, at):
    """scr / alpha (400 x 320) and still (the 3D window's frame mask, win = (fx0, fy0, fw, fh), or None) with the
    cursor at = (x0, y0, mask) taken out: new arrays, the given ones untouched. at None: the same ones"""
    import numpy as np
    if at is None or not ON:
        return scr, alpha, still
    x0, y0, m = at
    h, w = m.shape
    H, W = scr.shape[:2]
    if x0 < 0 or y0 < 0 or x0 + w > W or y0 + h > H or not m.any():
        return scr, alpha, still
    # the box round it, one pixel more each side (its neighbours)
    bx0, by0, bx1, by1 = max(0, x0 - 1), max(0, y0 - 1), min(W, x0 + w + 1), min(H, y0 + h + 1)
    box = np.zeros((by1 - by0, bx1 - bx0), bool)
    box[y0 - by0:y0 - by0 + h, x0 - bx0:x0 - bx0 + w] = m
    scr, alpha = scr.copy(), alpha.copy()
    planes = [scr[by0:by1, bx0:bx1], alpha[by0:by1, bx0:bx1]]
    st_part = None
    if still is not None and win is not None:
        fx0, fy0, fw, fh = win
        if still.shape == (fh, fw):
            still = still.copy()
            st_full = np.zeros((H, W), bool)
            st_full[fy0:fy0 + fh, fx0:fx0 + fw] = still
            st_part = st_full[by0:by1, bx0:bx1].copy()
            planes.append(st_part)
    _fill(planes, box)
    if st_part is not None:
        fx0, fy0, fw, fh = win
        st_full[by0:by1, bx0:bx1] = st_part
        still[:] = st_full[fy0:fy0 + fh, fx0:fx0 + fw]
    return scr, alpha, still

# Co-op guest without a suit (his HUD state not 0: suit destroyed, flown out, or he watches the host): what the
# host's screen shows over its 3D, live, from the host's bridge ('GPW', live/coop_spec_view.py): the host's crosshair,
# his armour indicator, his target's box and lines, the brackets, the game's messages; in the host's full view (G) the
# whole of his screen (no cockpit under it), on his map the map in the cockpit's 3D window. A layer of its own over
# the cockpit picture (drawn by coop_hud.gd's panel, in the game's 320 x 400 screen), in the cockpit's palette; the
# 3D window follows the host's (his full view: the 3D over the whole window). Gone the moment he has a suit again.
extends RefCounted

const F_FRESH := 1
const F_WHOLE := 2
const F_MAP := 4
const F_DOT := 8                       # the host's window draws a dot instead of the game's crosshair (none in his pixels)

var img: Image
var tex: ImageTexture
var on := false                        # something of the host's screen is in the layer
var whole := false                     # the host's full view: the whole screen, the cockpit picture hidden
var dot := false                       # the host aims with his own dot (F_DOT): drawn here where his is
var win := Rect2()                     # the host's 3D window
var held := false                      # this window's own 3D window is put aside (own_win)
var own_win := Rect2()


# a 'GPW' packet; pal: the cockpit's palette (768 bytes)
func feed(hud: Node, pk: PackedByteArray) -> void:
	var pal: PackedByteArray = hud.cockpit_pal
	if pk.size() < 14 or pal.size() < 768:
		return
	var w := Rect2(pk.decode_s16(3), pk.decode_s16(5), pk.decode_s16(7), pk.decode_s16(9))
	var flags := pk[11]
	var n := pk.decode_u16(12)
	var at := 14 + 8 * n
	if pk.size() < at or w.size.x < 100 or w.size.y < 100:
		return
	var wh := (flags & F_WHOLE) != 0
	if img == null:
		img = Image.create(320, 400, false, Image.FORMAT_RGBA8)
	if (flags & F_FRESH) != 0 or w != win or wh != whole:
		img.fill(Color(0, 0, 0, 0))
	win = w
	whole = wh
	dot = (flags & F_DOT) != 0 and (flags & F_MAP) == 0
	on = true
	var raw := pk.slice(at).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE) if n > 0 else PackedByteArray()
	var o := 0
	for k in n:
		var x0 := pk.decode_s16(14 + 8 * k)
		var y0 := pk.decode_s16(16 + 8 * k)
		var tw := pk.decode_s16(18 + 8 * k)
		var th := pk.decode_s16(20 + 8 * k)
		var m := tw * th
		if tw <= 0 or th <= 0 or x0 < 0 or y0 < 0 or x0 + tw > 320 or y0 + th > 400 or o + 2 * m > raw.size():
			break
		var rgba := PackedByteArray()
		rgba.resize(m * 4)
		for i in m:
			var c := raw[o + i] * 3
			rgba[4 * i] = pal[c]
			rgba[4 * i + 1] = pal[c + 1]
			rgba[4 * i + 2] = pal[c + 2]
			rgba[4 * i + 3] = raw[o + m + i]
		o += 2 * m
		img.blit_rect(Image.create_from_data(tw, th, false, Image.FORMAT_RGBA8, rgba), Rect2i(0, 0, tw, th), Vector2i(x0, y0))
	if tex == null:
		tex = ImageTexture.create_from_image(img)
	else:
		tex.update(img)
	apply(hud)


# the host's 3D window and, in his full view, no cockpit picture: while this window has no suit
func apply(hud: Node) -> void:
	if not on or hud.state == 0:
		return
	if not held:
		held = true
		own_win = hud.win
	hud.win = win
	var vp := hud.get_parent()
	if vp and "hud_win" in vp:
		vp.hud_win = Rect2i(win)
	hud.cockpit.self_modulate = Color(1, 1, 1, 0 if whole else 1)


# he has a suit again: the layer gone, his own cockpit and window back
func leave(hud: Node) -> void:
	if not on:
		return
	on = false
	whole = false
	dot = false
	win = Rect2()
	if img:
		img.fill(Color(0, 0, 0, 0))
		tex.update(img)
	hud.cockpit.self_modulate = Color.WHITE
	if held:
		held = false
		hud.win = own_win
		var vp := hud.get_parent()
		if vp and "hud_win" in vp:
			vp.hud_win = Rect2i(own_win)
	if hud.views:
		hud.views.apply()                                # (his window's own 3D window and picture: coop_views.gd)


# on coop_hud.gd's panel, under what it writes (the lines of EVAC MODE)
func draw(hud: Node) -> void:
	if on and tex != null and hud.state != 0:
		hud.panel.draw_texture_rect(tex, hud._grect(0, 0, 320, 400), false)
		if dot:                                          # the host's dot, on his aim pixel (viewer.gd _cross_pixel:
			var c: Vector2 = hud._g(win.position.x + floorf(win.size.x / 2.0) + 0.5,   # the middle of his 3D window,
					win.position.y + floorf(win.size.y / 2.0) + 3.5)                  # 3 rows down)
			var d := maxf(4.0, roundf(hud.get_viewport().get_visible_rect().size.y / 180.0))
			hud.panel.draw_rect(Rect2(c - Vector2(d, d) / 2.0 - Vector2.ONE, Vector2(d, d) + Vector2(2, 2)), Color(0, 0, 0, 0.6))
			hud.panel.draw_rect(Rect2(c - Vector2(d, d) / 2.0, Vector2(d, d)), Color(0.25, 1.0, 0.35))

# Test of the guest's window taking the host's clock tile (scripts/coop_hud.gd _panels_live) without the game: 'GPC'
# (coop_guest.py clock_tile) is taken inside CLOCK_ZONE only, clear of the 3D window, with a suit of his or not; 'GPN'
# (the host's panels, spec_panels) only while he has no suit of his: a late one landing right after his suit came back
# is not drawn over his cockpit, even inside CLOCK_ZONE. TN_COOP_CLOCK_TILE=0 (clock_tiles false): no 'GPC'.
# The packets' routing (tag -> clock flag) is read from the dispatch. No port, no file written.
#   godot --headless --path . --script res://live/test_coop_clock_tile.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

var fails := 0
var checks := 0


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	_run()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# a 'GPN' / 'GPC' packet of one tile (x, y, w, h) filled with the palette index c
func _tile(tag: String, r: Rect2i, c: int) -> PackedByteArray:
	var pk := tag.to_ascii_buffer()
	pk.append(1)
	var head := PackedByteArray()
	head.resize(8)
	head.encode_s16(0, r.position.x)
	head.encode_s16(2, r.position.y)
	head.encode_s16(4, r.size.x)
	head.encode_s16(6, r.size.y)
	pk.append_array(head)
	var raw := PackedByteArray()
	raw.resize(r.size.x * r.size.y)
	raw.fill(c)
	pk.append_array(raw.compress(FileAccess.COMPRESSION_DEFLATE))
	return pk


func _hud(state: int) -> Node:
	var h: Node = load("res://scripts/coop_hud.gd").new()
	h.cockpit = TextureRect.new()
	var pal := PackedByteArray()
	pal.resize(768)
	for i in 256:
		pal[3 * i] = i
		pal[3 * i + 1] = 255 - i
		pal[3 * i + 2] = 7
	h.cockpit_pal = pal
	h.cockpit_img = Image.create_empty(320, 400, false, Image.FORMAT_RGBA8)
	h.cockpit.texture = ImageTexture.create_from_image(h.cockpit_img)
	h.win = Rect2(40, 40, 240, 200)
	h.state = state
	h.clock_tiles = true
	return h


func _red(h: Node, p: Vector2i) -> int:
	return h.cockpit_img.get_pixel(p.x, p.y).r8


func _run() -> void:
	var clock := Rect2i(60, 250, 30, 12)                 # (inside CLOCK_ZONE, below the 3D window)
	var panel := Rect2i(120, 270, 40, 20)                # (one of his panels, outside CLOCK_ZONE)
	var over := Rect2i(50, 236, 20, 10)                  # (inside CLOCK_ZONE but over the 3D window)
	var p_clock := Vector2i(61, 251)
	var p_panel := Vector2i(121, 271)
	var p_over := Vector2i(51, 237)

	var h := _hud(0)
	h._panels_live(_tile("GPN", clock, 9), false)
	_check(_red(h, p_clock) == 0, "his suit: a late GPN inside CLOCK_ZONE not drawn")
	h._panels_live(_tile("GPN", panel, 9), false)
	_check(_red(h, p_panel) == 0, "his suit: a GPN panel not drawn")
	h._panels_live(_tile("GPC", clock, 11), true)
	_check(_red(h, p_clock) == 11, "his suit: the GPC clock tile drawn")
	h._panels_live(_tile("GPC", panel, 12), true)
	_check(_red(h, p_panel) == 0, "a GPC tile outside CLOCK_ZONE skipped")
	h._panels_live(_tile("GPC", over, 13), true)
	_check(_red(h, p_over) == 0, "a GPC tile over the 3D window skipped")
	h.clock_tiles = false
	h._panels_live(_tile("GPC", clock, 14), true)
	_check(_red(h, p_clock) == 11, "TN_COOP_CLOCK_TILE=0: no GPC taken")
	h.cockpit.free()
	h.free()

	h = _hud(2)
	h._panels_live(_tile("GPN", panel, 21), false)
	_check(_red(h, p_panel) == 21, "watching the host: his GPN panels drawn")
	h._panels_live(_tile("GPN", clock, 22), false)
	_check(_red(h, p_clock) == 22, "watching the host: a GPN in CLOCK_ZONE drawn")
	h._panels_live(_tile("GPC", clock, 23), true)
	_check(_red(h, p_clock) == 23, "watching the host: a GPC clock tile drawn too")
	h.cockpit.free()
	h.free()

	var src := FileAccess.get_file_as_string("res://scripts/coop_hud.gd")
	_check(src.contains("elif tag == \"GPN\" and pk.size() > 4:\n\t\t\t_panels_live(pk, false)")
			or src.contains("elif tag == \"GPN\" and pk.size() > 4:\r\n\t\t\t_panels_live(pk, false)"), "GPN routed as panels")
	_check(src.contains("_panels_live(pk, true)"), "GPC routed as the clock")
	var net := FileAccess.get_file_as_string("res://scripts/coop_net.gd")
	_check(net.contains("tag == \"GPC\""), "coop_net.gd passes GPC to the HUD")

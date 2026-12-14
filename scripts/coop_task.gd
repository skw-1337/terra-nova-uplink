# Co-op: the guest's specialist task, shown in both windows (live/coop_task.py). The host's bridge reads it in the
# game (the AI group of the suit the guest drives: the task the host ordered, its state, the game's own timer) and
# sends 'GTK' to the guest's window (coop_hud.gd: online through the host window's coop_net.gd) and 'GTSK' to the
# host's (viewer.gd), 4 a second while there is something to show:
#   version 1 (u8) + state (u8: 0 none, 1 go there, 2 near: press the key, 3 at work, 4 done, 5 the key pressed but the
#   game did not start it, 6 cut short, 7 the time ran out but the game skipped it: target or worker gone) + the task's code (u8) + progress (u16, per mille) + seconds left (u16, tenths)
#   + the key's name (u8 length + ASCII)
# A small box at the top of the view, under the modes' notice (mode_toast.gd), never down on the crosshair: what the
# task is and what to do, and while the game counts the work its progress. The guest reads "REPAIR: WALK TO THE
# TARGET", "... PRESS K", "REPAIR: WORKING 40 % (12.5 S LEFT)"; the host reads the same about his teammate ("GUEST:
# ..."). Hidden when no packet came for STALE_S, in photo mode, and with state 0. TN_COOP_TASK=0 on the host: no
# packet, nothing shown. In English on every game, the French one too (skw, 14/12/2026).
# Its look is the game's own box in the view (its F9-F12 overlays): a translucent dark green panel (the game's green
# measured (0, 88-104, 0)), a thin light green line on top, white capitals in the game's HUD letters (RESHLMHI.RES
# 503, game_letters.gd: the window's own, asked of the first parent that has them; else a bold sans with no
# smoothing), the progress as two green bars of segments. Drawn in game pixels made bigger by whole numbers (sx, sy:
# the game's pixels are wider than tall), smaller ones when the box would not fit the window's width.
extends CanvasLayer

const PANEL := Color8(0, 104, 0, 209)     # (alpha 0.82)
const RULE := Color8(70, 176, 70)         # #46b046
const INK := Color(1, 1, 1)
const LIT := Color8(70, 176, 70)          # the bars' segments done
const UNLIT := Color8(0, 52, 0, 230)      # ... and still to do
const STALE_S := 1.5
const NAMES := {0x34: "Repair", 0x19: "Place charge", 0x42: "Place charge", 0x3C: "Electronics", 0x3D: "Electronics",
		9: "Fly aircraft"}
const PAD_X := 5                          # game pixels: the text's margins left and right
const PAD_Y := 3                          # ... above and below it (and between it and the bars)
const SEG_W := 3                          # the bars: SEGS segments SEG_W wide, SEG_GAP apart
const SEG_GAP := 1
const SEGS := 24
const BAR_H := 2                          # ... two rows BAR_H high, BAR_GAP apart
const BAR_GAP := 1
const FONT_PX := 9                        # the bold sans (no game letters): its size for one game pixel

var v: Node
var host := false                      # the host's window: about his teammate
var box: Control
var seen := -100.0
var clock := 0.0
var st := {"state": 0, "code": 0, "permille": 0, "left": 0, "key": "K"}
var letters: RefCounted = null         # the game's HUD letters (game_letters.gd), null: the bold sans
var letters_asked := false
var sans: SystemFont
var shown := ""                        # what the box says now (its capitals)
var bar_on := false                    # ... and its bars (per mille done)
var bar_pm := 0
var lay := {}                          # the box as last laid out (_layout)


# the packet's body from offset off (after its tag); false: too short or another version
static func parse(pk: PackedByteArray, off: int) -> Dictionary:
	if pk.size() < off + 8 or pk[off] != 1:
		return {}
	var n: int = pk[off + 7]
	if pk.size() < off + 8 + n:
		return {}
	return {"state": int(pk[off + 1]), "code": int(pk[off + 2]), "permille": pk.decode_u16(off + 3),
			"left": pk.decode_u16(off + 5), "key": pk.slice(off + 8, off + 8 + n).get_string_from_ascii()}


# what the box says for a state (host: about the guest), in English on every game; drawn in capitals
static func text(s: Dictionary, for_host: bool) -> String:
	var what: String = NAMES.get(int(s.get("code", 0)), "Task")
	var who := "Guest: " if for_host else ""
	match int(s.get("state", 0)):
		1:
			return who + what + (": he must walk to the target" if for_host else ": walk to the target")
		2:
			return who + what + (": near the target (his key %s)" % s["key"] if for_host else ": press %s" % s["key"])
		3:
			return who + what + ": working %d %% (%.1f s left)" % [int(s["permille"]) / 10, int(s["left"]) / 10.0]
		4:
			return who + what + ": done"
		5:
			return who + what + (": not started, closer to the target" if not for_host else ": not started yet")
		6:
			return who + what + ": cut short"
		7:
			return who + what + ": target lost, not done"
	return ""


func _ready() -> void:
	v = get_parent()
	layer = 20
	box = Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	box.visible = false
	box.draw.connect(_draw_box)
	add_child(box)
	sans = SystemFont.new()
	sans.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	sans.font_weight = 700
	sans.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	sans.hinting = TextServer.HINTING_NONE
	sans.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED


func feed(pk: PackedByteArray, off: int) -> void:
	var s := parse(pk, off)
	if s.is_empty():
		return
	st = s
	seen = clock
	_show()


# the game's HUD letters of this window: the first parent that has them (the guest's coop_hud.gd _game_letters, the
# host's viewer.gd _gm_font), asked once; null while they cannot be read (no game files: the bold sans)
func _letters() -> RefCounted:
	if not letters_asked:
		letters_asked = true
		var n := get_parent()
		while n != null:
			if n.has_method("_game_letters"):
				letters = n._game_letters()
				break
			if n.has_method("_gm_font"):
				letters = n._gm_font()
				break
			n = n.get_parent()
	return letters if letters != null and letters.ok() else null


# the game's letters for text t, or null (the bold sans): not when one of its letters is missing from the font (a
# '%', a bracket...: game_letters.gd would leave it out without a word)
func _letters_for(t: String) -> RefCounted:
	var lt := _letters()
	if lt != null and lt.has_method("has_all") and not lt.has_all(t):
		return null
	return lt


# where the crosshair is (window pixels, its row): the middle of the game's 3D window (viewer.gd hud_win, 320 x 400)
# and the middle of the window (the full view); the higher one
func _cross_y(vs: Vector2) -> float:
	var y := vs.y * 0.5
	var n := get_parent()
	while n != null:
		var hw = n.get("hud_win")
		if hw is Rect2i:
			if hw.size.y > 0:
				y = minf(y, (hw.position.y + hw.size.y * 0.5) * vs.y / 400.0)
			break
		n = n.get_parent()
	return y


# the box for a window of size vs: its rectangle, the text's and the bars' in it, the scale (sx, sy game pixels)
func _layout(vs: Vector2) -> Dictionary:
	var lt := _letters_for(shown)
	var sy := maxi(1, roundi(vs.y / 540.0))
	var out := {}
	while true:
		var sx := maxi(1, roundi(sy * 1.5))
		var tw: float
		var th: float
		var fs := FONT_PX * sy
		if lt != null:
			tw = lt.width(shown) * sx
			th = lt.height() * sy
		else:
			tw = ceilf(sans.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
			th = ceilf(sans.get_height(fs))
		var bw := float((SEGS * (SEG_W + SEG_GAP) - SEG_GAP) * sx)
		var bh := float((2 * BAR_H + BAR_GAP) * sy)
		var w := maxf(tw, bw if bar_on else 0.0) + 2 * PAD_X * sx
		var h := sy + PAD_Y * sy + th + PAD_Y * sy + ((bh + PAD_Y * sy) if bar_on else 0.0)
		out = {"sx": sx, "sy": sy, "fs": fs, "size": Vector2(w, h),
				"text": Rect2(roundf((w - tw) * 0.5), sy + PAD_Y * sy, tw, th),
				"bar": Rect2(roundf((w - bw) * 0.5), sy + 2 * PAD_Y * sy + th, bw, bh)}
		if w <= vs.x - 16 or sy == 1:
			break
		sy -= 1
	var sz: Vector2 = out["size"]
	var cross := _cross_y(vs)
	var gap := maxf(16.0 * out["sy"], vs.y * 0.035)       # (the crosshair's arms and some room)
	var top := roundf(vs.y * 0.16)
	if top + sz.y > cross - gap:
		top = maxf(roundf(vs.y * 0.01), roundf(cross - gap - sz.y))
	out["at"] = Vector2(roundf((vs.x - sz.x) * 0.5), top)
	out["cross"] = cross
	return out


func _show() -> void:
	if box == null:
		return
	var t := text(st, host)
	if t == "" or clock - seen > STALE_S or _photo():
		box.visible = false
		return
	var state := int(st["state"])
	shown = t.to_upper()
	bar_on = state == 3 or state == 4
	bar_pm = clampi(int(st["permille"]), 0, 1000) if state == 3 else 1000
	lay = _layout(get_viewport().get_visible_rect().size)
	box.position = lay["at"]
	box.size = lay["size"]
	box.visible = true
	box.queue_redraw()


func _draw_box() -> void:
	if lay.is_empty():
		return
	var sx: int = lay["sx"]
	var sy: int = lay["sy"]
	var sz: Vector2 = lay["size"]
	box.draw_rect(Rect2(Vector2.ZERO, sz), PANEL)
	box.draw_rect(Rect2(0, 0, sz.x, sy), RULE)
	var tr: Rect2 = lay["text"]
	var lt := _letters_for(shown)
	if lt != null:
		var pic: Texture2D = lt.pic(shown, INK)
		if pic:
			box.draw_texture_rect(pic, tr, false)
	else:
		box.draw_string(sans, Vector2(tr.position.x, tr.position.y + sans.get_ascent(lay["fs"])), shown,
				HORIZONTAL_ALIGNMENT_LEFT, -1, lay["fs"], INK)
	if not bar_on:
		return
	var br: Rect2 = lay["bar"]
	var lit := roundi(SEGS * bar_pm / 1000.0)
	for i in SEGS:
		var c: Color = LIT if i < lit else UNLIT
		var x := br.position.x + i * (SEG_W + SEG_GAP) * sx
		box.draw_rect(Rect2(x, br.position.y, SEG_W * sx, BAR_H * sy), c)
		box.draw_rect(Rect2(x, br.position.y + (BAR_H + BAR_GAP) * sy, SEG_W * sx, BAR_H * sy), c)


func _process(delta: float) -> void:
	clock += delta
	if box != null and box.visible and (clock - seen > STALE_S or _photo()):
		box.visible = false


func _photo() -> bool:
	if v == null:
		return false
	var p = v.get("photo_on")
	return p is bool and p

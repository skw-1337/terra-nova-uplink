# The game's marks over its 3D (0x26A188), drawn by Uplink on the host / solo (viewer.gd _gm_draw, TN_HUD_DRAWN): the
# brackets of the units it marks (0x26A380), its lock's four ticks (0x26A4F4), the lock's armour bar and its label
# (0x26A7C8), in the game's 320 x 400 units scaled by k (window pixels a game pixel) on a CanvasItem. The geometry is the
# game's (the decompilation's hudmain.c; the same as coop_hud.gd draws for the co-op guest).
extends RefCounted


static func gline(ci: CanvasItem, k: Vector2, ax: float, ay: float, bx: float, by: float, col: Color) -> void:
	var a := Vector2(minf(ax, bx), minf(ay, by))
	var b := Vector2(maxf(ax, bx), maxf(ay, by)) + Vector2.ONE
	ci.draw_rect(Rect2(a * k, (b - a) * k), col)


# a unit's brackets around cx, cy: x - 5 to x + 5, y - 9 to y + 8, each corner a quarter of the box (2 at least)
static func brackets(ci: CanvasItem, k: Vector2, cx: float, cy: float, col: Color) -> void:
	var x0 := cx - 5.0
	var x1 := cx + 5.0
	var y0 := cy - 9.0
	var y1 := cy + 8.0
	var aw := maxf(2.0, floorf((x1 - x0) / 4.0))
	var ah := maxf(2.0, floorf((y1 - y0) / 4.0))
	for c in [[x0, y0, 1, 1], [x1, y0, -1, 1], [x0, y1, 1, -1], [x1, y1, -1, -1]]:
		gline(ci, k, c[0], c[1], c[0] + c[2] * aw, c[1], col)
		gline(ci, k, c[0], c[1], c[0], c[1] + c[3] * ah, col)


# the lock's ticks: top at y - 10 and bottom at y + 9 (x - 3 to x + 3), sides at x -/+ 6 (y - 7 to y + 6), each in the
# colour of the target's armour on that side (cols: top, left, bottom, right); doubled inside while the aim is on it
static func ticks(ci: CanvasItem, k: Vector2, cx: float, cy: float, cols: Array, doubled: bool) -> void:
	gline(ci, k, cx - 3, cy - 10, cx + 3, cy - 10, cols[0])
	gline(ci, k, cx - 3, cy + 9, cx + 3, cy + 9, cols[2])
	gline(ci, k, cx - 6, cy - 7, cx - 6, cy + 6, cols[1])
	gline(ci, k, cx + 6, cy - 7, cx + 6, cy + 6, cols[3])
	if doubled:
		gline(ci, k, cx - 2, cy - 9, cx + 2, cy - 9, cols[0])
		gline(ci, k, cx - 2, cy + 8, cx + 2, cy + 8, cols[2])
		gline(ci, k, cx - 5, cy - 6, cx - 5, cy + 5, cols[1])
		gline(ci, k, cx + 5, cy - 6, cx + 5, cy + 5, cols[3])


# its armour bar on row by: white ends at x -/+ 7, green x - 6 to x + 6, the part lost in red from the right
static func bar(ci: CanvasItem, k: Vector2, cx: float, by: float, length: int, white: Color, green: Color, red: Color) -> void:
	gline(ci, k, cx - 7, by, cx - 7, by, white)
	gline(ci, k, cx + 7, by, cx + 7, by, white)
	gline(ci, k, cx - 6, by, cx + 6, by, green)
	if length < 12:
		gline(ci, k, cx - 6 + maxi(1, length), by, cx + 6, by, red)


# lines in the game's HUD letters (game_letters.gd), their top left at x, y, one every step rows
static func label(ci: CanvasItem, k: Vector2, letters: RefCounted, lines: PackedStringArray, x: float, y: float,
		col: Color, step := 12.0) -> void:
	if letters == null:
		return
	for i in lines.size():
		var t: Texture2D = letters.pic(lines[i], col)
		if t:
			ci.draw_texture_rect(t, Rect2(Vector2(x, y + step * i) * k, Vector2(t.get_width(), t.get_height()) * k), false)


# the game's text (RESGAME 370 #0, "%s\n\n%d m\n\n%s"): the name's spaces as new lines, as the game writes it
static func lines(fmt: String, name: String, metres: int, mark: String) -> PackedStringArray:
	var f := fmt if fmt.count("%s") == 2 and fmt.count("%d") == 1 and fmt.count("%") == 3 else "%s\n\n%d m\n\n%s"
	return (f % [name.replace(" ", "\n"), metres, mark]).split("\n", true)

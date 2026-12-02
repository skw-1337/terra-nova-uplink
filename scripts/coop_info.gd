# The co-op guest's objectives, map options and helmet zoom, as the game's own keys (a part of coop_hud.gd, its child;
# the guest's window only; read in the game's code, English exe, and on its screen in mission 30):
# - F8, Objectives (0x268414): the mission's three objective lines over the 3D window for 4 s (0xFA0 ms) or until F8
#   again, shown for 4 s as well when one changes state (0x29177c). Only the lines of 2 letters or more (0x26843c):
#   RESGAME 373 string mission x 3 + k - 1, after its prefix (370 strings 10-12, "Minimal / Expected / Complete
#   Objective: "), wrapped (0x2f3050: whole words, 250 - 15 - its state's width - 4 pixels) from x 15 of the 3D window,
#   the first at row 60 + 15 x (2 - lines) (RESHLMH? 766), 12 rows a line (the font's height); its state (370 strings
#   13-16 Complete, Incomplete, Failed, Aborted, else 369 string 54) on its last line, ending at x 250. The text in
#   white (0x1D), the state green (0x84) when complete, else red (0x44), each one outlined in black (0x268098: drawn 8
#   times a pixel around in colour 0, then in its colour). The states are the host's game's ([0x440978] + 0x809:
#   1 complete, 2 incomplete, 3 failed, 4 aborted), sent by his bridge (coop_guest.py M_OBJ).
# - F9-F12, the map options (0x276512-0x2765a3: bits 1 squad info, 2 sensor ranges, 4 weapon ranges, 8 mission info of
#   the byte 0x38FBFC; 8 at each mission's start, 0x267d52; F12 not in missions 46 and 47), on all his maps at once
#   (0x26caf0: the panels' maps too, read live). The full-screen map shows them in its legend box (0x26b4c0: 84 x 84 at
#   30, 30 of the 3D window, the map under it through the planet's green table RESPLNT 58, a line at row 8, the four
#   lines RESGAME 370 strings 6-9 in white at 9, 18 + 16 k, an "x" at 3 before each option on); a click on a line
#   turns it on or off (0x26b1d8: line (y - 10) / 16 of the box). On the map, for him and each squadmate (0x277f60,
#   the squad list 0x391E50): sensor ranges, two rings, the proximity sensor's in the unit's colour and the energy
#   sensor's two shades darker (range / 6.36 a unit); weapon range, a ring of the selected weapon's range (0x39511E),
#   in the colour last set (two shades darker after the sensor rings); squad info (0x278688): a line from 2 to 9 units
#   away and the pilot's name at its end, up for the northernmost, down for the southernmost, left / right for the
#   others by x (0x2788c8, again every 5 s), in his squad colour (0x35B3ED). Mission info: the mission's notes.
#   A ring of radius r (r = range x the map's pixels a unit, whole pixels) is drawn 2 r pixels across and 5 r / 3 rows
#   up and down (the game's own ellipse, measured on its panel map). The ranges, colours and pilots: M_RANGE.
# - + / -, the helmet zoom (0x26b800): levels 0-2 (3 when the player's entity is of type 0x0E: suit 0, "High Zoom" in
#   the suits' specs, RESPTERM 0x5AB string 0x174; the guest's suit is a squadmate's entity, of type 0 for that suit),
#   the camera's zoom 1, 1.5, 2.25, 3.375
#   times (0x35C94C), the game's sound 2025 when it changes; its digit (level + 1, red leds 0x44 / 0x49 at 68, 30:
#   region 0x389E98), the button lit 0.3 s (0x264c38 / 0x264d68: its red 0x46 as 0x43), and the compass brackets at
#   the view's half field (atan(1 / zoom), 64 pixels for 90 degrees, read live: 39, 30, 22). = and the numpad + in,
#   - and the numpad - out; with the map in the HUD as well (the game's: its map keeps its zoom, read live).
# - F6, a key the game does not use: the next squadmate (F8 before; the bridge's F8 is still that, for older hosts);
#   a right click on a squadmate's name in his COMM panel (mouse free): that one.
extends Node

const LGRes = preload("res://scripts/lgres.gd")
const ColourVision = preload("res://scripts/colour_vision.gd")
const OBJ_SHOW := 4.0
const OBJ_LEFT := 15.0
const OBJ_RIGHT := 250.0
const OBJ_TOP := 60.0
const OBJ_STEP := 15.0
const WHITE := 0x1D
const GREEN := 0x84
const RED := 0x44
const F_SQUAD := 1
const F_SENSOR := 2
const F_WEAPON := 4
const F_INFO := 8
const FLAGS_START := F_INFO
const K_OBJ := 0x42
const K_OPTIONS := [0x43, 0x44, 0x57, 0x58]   # F9 F10 F11 F12: bits 1 2 4 8
const K_ZIN := [0x0D, 0x4E]
const K_ZOUT := [0x0C, 0x4A]
const K_NEXT := 0x40                           # F6
const ZOOM := [1.0, 1.5, 2.25, 3.375]
const HIGH_ZOOM := [0x0E, 0x00]                # entity types of suit 0: the player's (the game's test), a squadmate's
const ZOOM_SOUND := 2025
const ZOOM_DIGIT := Vector2(68, 30)
const ZOOM_BTN := [Rect2i(40, 29, 24, 15), Rect2i(44, 45, 19, 16)]   # - and + (regions 0x389E04, 0x389E08)
const LEGEND_AT := Vector2(30, 30)
const LEGEND_SIZE := Vector2(84, 84)
const M_RANGE := 13                            # coop_guest.py's marks: a squad member's ranges, the objectives
const M_OBJ := 14
const RING := 6.36                             # metres a unit (0x60000 x 0x10f5b)
# a digit's leds (3 x 5, two rows each): the segments lit, and for each the pixels it lights
const SEGS := {"a": [[0, 0], [1, 0], [2, 0]], "b": [[2, 0], [2, 1], [2, 2]], "c": [[2, 2], [2, 3], [2, 4]],
	"d": [[0, 4], [1, 4], [2, 4]], "e": [[0, 2], [0, 3], [0, 4]], "f": [[0, 0], [0, 1], [0, 2]], "g": [[1, 2], [2, 2]]}
const DIGITS := {1: "bc", 2: "abged", 3: "abgcd", 4: "fgbc"}   # (1-3 read on the game's screen)

var hud: Node                                  # coop_hud.gd
var obj_until := -1.0
var obj_states := PackedByteArray()
var obj_mission := -1
var obj_clock := -1
var map_flags := FLAGS_START
var zoom_level := 0
var zoom_max := 2
var zoom_lit := [-1.0, -1.0]                   # until when the - / + button is lit
var ranges := []                               # [entity, squad colour, map colour, pilot, proximity, energy, weapon]
var label_dir := {}                            # entity -> 0 right, 1 down, 2 left, 3 up (0x2788c8)
var label_t := -100.0
var outlined := {}                             # text|colour -> its outlined picture
var map_tint := PackedByteArray()              # RESPLNT 58 of the mission's planet (the legend's box)
var tint_of := ""
var btn_px := [[], []]                         # the - and + buttons' red pixels in the cockpit picture (0x46 / 0x43)
var btn_host_lit := false                      # (the picture taken while the host's own button was lit)
var base_fov := 0.0                            # the field the bridge gave last (his suit's, unzoomed)


func _ready() -> void:
	hud = get_parent()


func _clock() -> float:
	return hud.clock


# ---------------------------------------------------------------- what the host's bridge says (coop_guest.py)
func feed(marks: Array) -> void:
	var rs := []
	for m in marks:
		var d: PackedByteArray = m[2]
		if m[0] == M_RANGE and d.size() >= 11:
			rs.append([d.decode_u16(0), d[2], d[3], d[4], d.decode_u16(5) / 64.0, d.decode_u16(7) / 64.0, d.decode_u16(9)])
		elif m[0] == M_OBJ and d.size() >= 9:
			var mission := d.decode_u16(0)
			var states := d.slice(2, 5)
			var clk := d.decode_u32(5)
			if mission != obj_mission or (obj_clock >= 0 and clk + 2000 < obj_clock):
				_mission_start()                       # (another mission, or the game's clock went back: started again)
				obj_states = states
			elif states != obj_states:
				for k in 3:                            # (0x29177c: a changed state shows them, its line there)
					if k < obj_states.size() and states[k] != obj_states[k] and _line(mission, k).length() >= 2:
						obj_until = _clock() + OBJ_SHOW
				obj_states = states
			obj_mission = mission
			obj_clock = clk
	ranges = rs


func _mission_start() -> void:
	map_flags = FLAGS_START
	zoom_level = 0
	obj_until = -1.0
	label_t = -100.0
	hud.map_dirty = true


# ---------------------------------------------------------------- his keys (the game's commands, his key map applied)
func key(sc: int, down: bool, raw: int) -> bool:
	if raw == K_NEXT and sc == K_NEXT:                 # F6 (not given a command of the game by his key map)
		for b in ([1] if down else [0]):
			hud.lobby.out.put_packet(PackedByteArray([0x4B, 0x42, 0, b]))   # (the bridge's next squadmate key)
		return true
	if not down:
		return sc == K_OBJ or sc in K_OPTIONS or sc in K_ZIN or sc in K_ZOUT
	if sc == K_OBJ:
		obj_until = -1.0 if obj_until > _clock() else _clock() + OBJ_SHOW
		return true
	var k := K_OPTIONS.find(sc)
	if k >= 0:
		toggle(k)
		return true
	if sc in K_ZIN or sc in K_ZOUT:
		zoom_by(1 if sc in K_ZIN else -1)
		return true
	return false


func toggle(k: int) -> void:
	if k == 3 and obj_mission in [46, 47]:
		return                                         # (0x2765a3: the training missions keep their mission info)
	map_flags ^= 1 << k
	hud.map_dirty = true
	if hud.panels:
		hud.panels.left_t = -1.0


# one zoom level in (1) or out (-1), as the game's (0x26b800): nothing past its ends, no sound then
func zoom_by(d: int) -> void:
	zoom_max = 3 if _own_type() in HIGH_ZOOM else 2
	var z := clampi(zoom_level + d, 0, zoom_max)
	zoom_lit[0 if d < 0 else 1] = _clock() + 0.3
	if z == zoom_level:
		return
	zoom_level = z
	if hud.sound == null:
		hud.sound = preload("res://scripts/coop_sound.gd").new()
		hud.add_child(hud.sound)
	hud.sound.play_own(ZOOM_SOUND, 64)


func _own_type() -> int:
	var vp: Node = hud.get_parent()
	if vp and "live_ents" in vp and vp.live_ents.has(hud.entity):
		return int(vp.live_ents[hud.entity][1])
	return -1


# the field the bridge gives (his suit's, without the host's zoom) narrowed by his zoom: tan(f / 2) over the zoom's
func zoomed_fov(f: float) -> float:
	base_fov = f
	if hud.state != 0 or zoom_level <= 0:
		return f
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(f) / 2.0) / ZOOM[zoom_level]))


# the compass brackets' distance from the strip's middle (pixels): the game's half field atan(1 / zoom) (its camera's
# word +0x18), the bridge's field being 2 atan(1 / (1.1 zoom))
func bracket_half() -> int:
	var f := base_fov if base_fov > 1.0 else 104.58
	var k: float = ZOOM[zoom_level] if hud.state == 0 else 1.0
	var z := 1.0 / (1.1 * tan(deg_to_rad(f) / 2.0)) * k
	return int(floorf(rad_to_deg(atan(1.0 / z)) * 64.0 / 90.0))


# ---------------------------------------------------------------- F6 / a COMM name: another squadmate
func take(row: int) -> void:
	if row < 0 or row >= hud.squad.size():
		return
	var e: int = hud.squad[row][0]
	if e <= 0 or e == hud.entity or row == 0:
		return                                         # (the host's row is his own suit)
	var b := PackedByteArray([0x54, 0, 0])             # 'T' + the entity: the bridge takes it if it may
	b.encode_u16(1, e)
	hud.lobby.out.put_packet(b)


# ---------------------------------------------------------------- the objectives (F8)
func _line(mission: int, k: int) -> String:
	return hud.panels.text(373, mission * 3 + k).strip_edges()


func _status(st: int) -> String:
	if st >= 1 and st <= 4:
		return hud.panels.text(370, 12 + st)
	return hud.panels.t369(54)


# the game's word wrap (0x2f3050): whole words as long as the line (spaces between them counted) fits in w
func _wrap(t: String, w: int) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for word in t.split(" ", false):
		var tryl := word if cur == "" else cur + " " + word
		if cur != "" and hud._glyphs_w(tryl) > w:
			out.append(cur)
			cur = word
		else:
			cur = tryl
	if cur != "":
		out.append(cur)
	return out


# a text in the game's letters with its black outline (0x268098), as a picture one pixel wider all round
func _outlined(t: String, col: Color) -> Texture2D:
	var key := t + "|" + col.to_html()
	if outlined.has(key):
		return outlined[key]
	if outlined.size() > 64:
		outlined.clear()
	var tex: Texture2D = null
	var p: Texture2D = hud._game_letters().pic(t, col)
	if p:
		var src := p.get_image()
		var img := Image.create(src.get_width() + 2, src.get_height() + 2, false, Image.FORMAT_RGBA8)
		for y in src.get_height():
			for x in src.get_width():
				if src.get_pixel(x, y).a > 0.5:
					for dy in 3:
						for dx in 3:
							if img.get_pixel(x + dx, y + dy).a < 0.5:
								img.set_pixel(x + dx, y + dy, Color.BLACK)
		for y in src.get_height():
			for x in src.get_width():
				var c := src.get_pixel(x, y)
				if c.a > 0.5:
					img.set_pixel(x + 1, y + 1, c)
		tex = ImageTexture.create_from_image(img)
	outlined[key] = tex
	return tex


func _otext(t: String, x: float, y: float, col: Color) -> void:
	var tex := _outlined(t, col)
	if tex:
		hud.panel.draw_texture_rect(tex, hud._grect(x - 1.0, y - 1.0, x - 1.0 + tex.get_width(), y - 1.0 + tex.get_height()), false)


func _draw_objectives() -> void:
	if obj_until <= _clock() or obj_mission < 0 or hud.hud_pal.size() < 256:
		return
	var win: Rect2 = hud.win if hud.win.size.x > 0 else Rect2(11, 42, 298, 199)
	if hud.views != null and hud.views.full_on():
		win = hud.views.FULL_WIN
	var lines := []
	for k in 3:
		if _line(obj_mission, k).length() >= 2:
			lines.append(k)
	var h: float = hud._game_letters().height()
	var y := win.position.y + OBJ_TOP + OBJ_STEP * (2 - lines.size())
	var x0 := win.position.x + OBJ_LEFT
	var x1 := win.position.x + OBJ_RIGHT
	for k in lines:
		var st: int = obj_states[k] if k < obj_states.size() else 0
		var stt := _status(st)
		var sw: int = hud._glyphs_w(stt)
		var rows := _wrap(hud.panels.text(370, 10 + k) + _line(obj_mission, k), int(x1 - x0) - (sw + 4))
		for i in rows.size():
			_otext(rows[i], x0, y + h * i, hud.hud_pal[WHITE])
		var sc: Color = ColourVision.idx(hud.hud_pal, GREEN if st == 1 else RED)
		_otext(stt, x1 - sw, y + h * maxi(0, rows.size() - 1), sc)
		y += h * rows.size()


# ---------------------------------------------------------------- the helmet zoom's digit and buttons
# the zoom buttons in the host's cockpit picture: their red pixels (the game swaps 0x46 and 0x43 in the button's
# region to light it: 0x2643f0), lit there when the host had just pressed one
func cockpit_indices(raw: PackedByteArray) -> void:
	btn_px = [[], []]
	btn_host_lit = false
	for b in 2:
		var r: Rect2i = ZOOM_BTN[b]
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c := raw[2 * (320 * y + x)]
				if c == 0x46 or c == 0x43:
					btn_px[b].append(Vector2i(x, y))
					btn_host_lit = btn_host_lit or c == 0x43


func _draw_zoom() -> void:
	var pal: PackedColorArray = hud.hud_pal
	var segs: String = DIGITS.get(zoom_level + 1, "")
	for y in 5:
		for x in 3:
			if y in [1, 3] and x == 1:
				continue                                # (the leds' background between the segments)
			var on := false
			for s in segs:
				if [x, y] in SEGS[s]:
					on = true
			hud.panel.draw_rect(hud._grect(ZOOM_DIGIT.x + x, ZOOM_DIGIT.y + 2 * y, ZOOM_DIGIT.x + x + 1, ZOOM_DIGIT.y + 2 * y + 2),
					pal[0x44 if on else 0x49])
	for b in 2:                                       # (his own: lit 0.3 s by his key, else as they rest)
		var lit: bool = zoom_lit[b] > _clock()
		if not lit and not btn_host_lit:
			continue
		for p in btn_px[b]:
			hud.panel.draw_rect(hud._grect(p.x, p.y, p.x + 1, p.y + 1), pal[0x43 if lit else 0x46])


# ---------------------------------------------------------------- the map options
func notes_on() -> bool:
	return map_flags & F_INFO != 0


# his maps' extra marks, drawn in their pictures (coop_hud.gd _map_image): fr the picture's top left corner in the
# world, step its world units a pixel
func paint_map(img: Image, fr: Vector2i, step: float) -> void:
	if map_flags & (F_SQUAD | F_SENSOR | F_WEAPON) == 0 or ranges.is_empty() or hud.hud_pal.size() < 256:
		return
	var vp: Node = hud.get_parent()
	if vp == null or not ("live_ents" in vp):
		return
	var pal: PackedColorArray = hud.hud_pal
	var per := 1.0 / step
	var at := {}
	for r in ranges:
		if vp.live_ents.has(r[0]):
			var e: Array = vp.live_ents[r[0]]
			at[r[0]] = Vector2(e[3], e[4])
	if map_flags & (F_SENSOR | F_WEAPON):
		var order := []                               # (his own suit first: the game's player, 0x277049)
		for r in ranges:
			if r[0] == hud.entity:
				order.push_front(r)
			else:
				order.append(r)
		for r in order:
			if not at.has(r[0]):
				continue
			var c := _px(at[r[0]], fr, step)
			var col: int = r[2]
			if map_flags & F_SENSOR:
				_ring(img, c, floori(r[4] / RING * per), pal[col])
				col += 2
				_ring(img, c, floori(r[5] / RING * per), pal[col])
			if map_flags & F_WEAPON and r[6] > 0:
				_ring(img, c, floori(r[6] * per), pal[col])
	if map_flags & F_SQUAD:
		if _clock() - label_t >= 5.0:
			label_t = _clock()
			_label_dirs(at)
		for r in ranges:
			if not at.has(r[0]) or not label_dir.has(r[0]):
				continue
			var d: int = label_dir[r[0]]
			var a := d * PI / 2.0
			var u := Vector2(cos(a), sin(a))
			var p0 := _px(at[r[0]] + u * 2.0, fr, step)
			var p1 := _px(at[r[0]] + u * 9.0, fr, step)
			var col: Color = pal[r[1]]
			hud._line(img, p0, p1, col)
			var nm := _name(r)
			var nb: PackedByteArray = hud._game_letters().bytes_of(nm)
			var w: int = hud._written(nb)
			var tx: int = p1.x + [2, 0, -2, 0][d] - ([0, w >> 1, w, w >> 1][d])
			var ty: int = p1.y + [-3, 2, -3, -8][d]
			hud._write(img, Vector2i(tx, ty), nb, col)


func _name(r: Array) -> String:
	if not hud.squad.is_empty() and hud.squad[0][0] == r[0]:
		return hud.mate_name if hud.mate_name != "Host" else "Player 1"   # (the host: as his COMM row names him)
	if r[0] == hud.entity:                         # his own suit: his name, as the host's game writes it there (its
		var me: String = hud.lobby.self_name if hud.lobby and "self_name" in hud.lobby else ""   # pilot record holds a
		return me if me != "" and me != "You" else "Player 2"   # spare pilot's name, coop_name.py, not in his files;
		# "You": his lobby's word for himself in local co-op, where the host's game writes "Player 2")
	return hud._pilot_name(r[3], r[0])


func _px(w: Vector2, fr: Vector2i, step: float) -> Vector2i:
	return Vector2i(floori((w.x - fr.x) / step), floori((w.y - fr.y) * 2.0 / step))


# the game's ring (its graphics driver's): 2 r pixels across each way, 5 r / 3 rows up and down
func _ring(img: Image, c: Vector2i, r: int, col: Color) -> void:
	if r <= 0:
		return
	var rx := 2.0 * r
	var ry := 5.0 * r / 3.0
	var n := maxi(16, int(TAU * maxf(rx, ry)))
	var last := Vector2i(-99999, -99999)
	for i in n:
		var t := TAU * i / n
		var p := Vector2i(c.x + roundi(rx * cos(t)), c.y + roundi(ry * sin(t)))
		if p != last:
			hud._dot(img, p.x, p.y, col)
			last = p


# 0x2788c8: up for the northernmost, down for the southernmost, then left for the one more to the west, right
func _label_dirs(at: Dictionary) -> void:
	label_dir = {}
	var ids := []
	for r in ranges:
		if at.has(r[0]):
			ids.append(r[0])
	if ids.is_empty():
		return
	var north: int = ids[0]
	var south: int = ids[0]
	for e in ids:
		if at[e].y < at[north].y:
			north = e
		if at[e].y > at[south].y:
			south = e
	var rest := []
	for e in ids:
		if e != north and e != south:
			rest.append(e)
	label_dir[north] = 3
	label_dir[south] = 1
	if rest.size() >= 1:
		var west: int = rest[0]
		var east := -1
		for k in range(1, rest.size()):
			if at[rest[k]].x < at[west].x:
				east = west
				west = rest[k]
			else:
				east = rest[k]
		label_dir[west] = 2
		if east >= 0:
			label_dir[east] = 0


# the full-screen map's legend (0x26b4c0): its box through the planet's greens (in the map's picture), then its line
# and texts
func tint_legend(img: Image, map_at: Vector2) -> void:
	var vp: Node = hud.get_parent()
	var path := str(vp.current.get("map_path", "")) if vp and "current" in vp else ""
	if path != tint_of:
		tint_of = path
		map_tint = PackedByteArray()
		if vp and "data" in vp and not vp.current.is_empty():
			var pl = LGRes.open(vp.data.resolve(vp.current["entry"]["file"], str(vp.current["map"].get("planet", ""))))
			if pl and pl.has(58):
				map_tint = pl.data(58)
	if map_tint.size() < 256 or hud.hud_pal.size() < 256:
		return
	var inv := {}
	for i in range(255, -1, -1):
		inv[hud.hud_pal[i].to_rgba32()] = i
	var r := Rect2i(Vector2i(LEGEND_AT - map_at), Vector2i(LEGEND_SIZE)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := img.get_pixel(x, y)
			var k: int = inv.get(Color(c.r, c.g, c.b, 1.0).to_rgba32(), -1)
			if k >= 0:
				img.set_pixel(x, y, hud.hud_pal[map_tint[k]])


func _draw_legend(win: Rect2) -> void:
	var pal: PackedColorArray = hud.hud_pal
	var o := win.position + LEGEND_AT
	var lc: Color = pal[map_tint[WHITE]] if map_tint.size() >= 256 else pal[WHITE]
	hud._gline(o.x, o.y + 8.0, o.x + 83.0, o.y + 8.0, lc)
	for k in 4:
		var y := o.y + 18.0 + 16.0 * k
		if map_flags & (1 << k):                       # its mark: a small cross 3 wide, 2 rows a step (read on the
			for c in [[0, 0], [2, 0], [1, 1], [0, 2], [2, 2]]:   # game's screen)
				hud.panel.draw_rect(hud._grect(o.x + 3.0 + c[0], y + 4.0 + 2.0 * c[1], o.x + 4.0 + c[0], y + 6.0 + 2.0 * c[1]), pal[WHITE])
		hud._gtext(hud.panels.text(370, 6 + k), o.x + 9.0, y, WHITE)


# a click on the legend (the mouse free, the map in the HUD): its line's option on or off
func legend_click(gp: Vector2) -> bool:
	if not hud.big_map or hud.win.size.x <= 0:
		return false
	var o: Vector2 = hud.win.position + LEGEND_AT
	if not Rect2(o, LEGEND_SIZE).has_point(gp):
		return false
	var k := floori((gp.y - o.y - 10.0) / 16.0)
	if k >= 0 and k < 4:
		toggle(k)
	return true


# ---------------------------------------------------------------- drawn each frame by coop_hud.gd _draw_panel
func draw(full: bool) -> void:
	if hud.hud_pal.size() < 256:
		return
	if not full:
		_draw_zoom()
	if hud.big_map:
		_draw_legend(hud.views.FULL_WIN if full else hud.win)
	_draw_objectives()

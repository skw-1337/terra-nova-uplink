# Test of the co-op task box (scripts/coop_task.gd), without the game: the bridge's 'GTK' / 'GTSK' packets (live/
# coop_task.py packet) read back, an older or short packet refused, what each state says to the guest and to the host,
# all in English (the French game too), the box shown, filled and hidden again in a window of its own (no port, no
# file), and its sizes at four window sizes, with the game's letters (a stand-in) and with the bold sans: its text and
# its bars never cut, inside the window, at the top of the view and above the crosshair.
#   APPDATA=<temp folder> godot --headless --audio-driver Dummy --path . --script res://live/test_coop_task.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const Task := preload("res://scripts/coop_task.gd")

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func pk(tag: String, state: int, code: int, pm: int, left: int, key := "K") -> PackedByteArray:
	var b := tag.to_ascii_buffer()
	var body := PackedByteArray([1, state, code, 0, 0, 0, 0, key.length()])
	body.encode_u16(3, pm)
	body.encode_u16(5, left)
	b.append_array(body)
	b.append_array(key.to_ascii_buffer())
	return b


func _initialize() -> void:
	if TestGuard.stop(self):                              # (Godot's user folder: a private one under TEMP, or a CI runner's)
		return
	var s := Task.parse(pk("GTK", 3, 0x34, 500, 100), 3)
	check(s.get("state") == 3 and s.get("code") == 0x34 and s.get("permille") == 500 and s.get("left") == 100
			and s.get("key") == "K", "the bridge's packet read back")
	var old := pk("GTK", 3, 0x34, 500, 100)
	old[3] = 2
	check(Task.parse(old, 3).is_empty(), "another version: refused")
	check(Task.parse(pk("GTK", 3, 0x34, 500, 100).slice(0, 9), 3).is_empty(), "a short packet: refused")
	check(Task.parse(pk("GTSK", 2, 0x3D, 0, 0, "F5"), 4).get("key") == "F5", "the host's 'GTSK' (offset 4), a longer key name")
	check(Task.text(Task.parse(pk("GTK", 1, 0x34, 0, 0), 3), false) == "Repair: walk to the target", "guest: go there")
	check(Task.text(Task.parse(pk("GTK", 2, 0x3D, 0, 0), 3), false) == "Electronics: press K", "guest: press his key")
	check(Task.text(Task.parse(pk("GTK", 3, 0x19, 400, 125), 3), false) == "Place charge: working 40 % (12.5 s left)",
			"guest: at work, the time left")
	check(Task.text(Task.parse(pk("GTSK", 3, 0x19, 400, 125), 4), true) == "Guest: Place charge: working 40 % (12.5 s left)",
			"host: about his teammate")
	check(Task.text(Task.parse(pk("GTK", 4, 0x34, 1000, 0), 3), false) == "Repair: done", "done")
	check(Task.text(Task.parse(pk("GTK", 5, 0x34, 0, 0), 3), false) == "Repair: not started, closer to the target", "not started")
	check(Task.text(Task.parse(pk("GTK", 6, 0x34, 0, 0), 3), false) == "Repair: cut short", "cut short")
	check(Task.text(Task.parse(pk("GTK", 7, 0x3D, 0, 0), 3), false) == "Electronics: target lost, not done",
			"the time up but the game skipped it: target lost")
	check(Task.text(Task.parse(pk("GTK", 0, 0, 0, 0), 3), false) == "", "state 0: nothing")
	check(Task.text(Task.parse(pk("GTK", 2, 0x77, 0, 0), 3), false) == "Task: press K", "an unknown code: \"Task\"")
	# English on every game, the French one too (skw, 14/12/2026): no French text left, nothing asks the language
	var src := FileAccess.get_file_as_string("res://scripts/coop_task.gd")
	check(not src.contains("NAMES_FR") and not src.contains("text_fr") and not src.contains("_own_french")
			and not src.contains("Réparation"), "no French texts in the box")
	for st in [1, 2, 3, 4, 5, 6, 7]:
		for h in [false, true]:
			var en := Task.text(Task.parse(pk("GTK", st, 0x34, 500, 10), 3), h)
			if en == "" or en.to_utf8_buffer().size() != en.length():
				check(false, "state %d (host %s): an English text" % [st, h])
	# the box in a window of its own: shown, filled and hidden again
	var t: CanvasLayer = Task.new()
	root.add_child(t)
	await process_frame
	t.feed(pk("GTK", 3, 0x34, 250, 200), 3)
	check(t.box.visible and t.bar_on and t.bar_pm == 250 and t.shown == "REPAIR: WORKING 25 % (20.0 S LEFT)",
			"at work: the box in capitals and its bars shown, 25 %")
	t.feed(pk("GTK", 2, 0x34, 0, 0), 3)
	check(t.box.visible and not t.bar_on and t.shown == "REPAIR: PRESS K", "press the key: the box, no bars")
	t.feed(pk("GTK", 4, 0x34, 1000, 0), 3)
	check(t.box.visible and t.bar_on and t.bar_pm == 1000, "done: the bars full")
	t.feed(pk("GTK", 0, 0, 0, 0), 3)
	check(not t.box.visible, "state 0: hidden")
	t.feed(pk("GTK", 1, 0x34, 0, 0), 3)
	t.clock += Task.STALE_S + 0.1
	t._process(0.0)
	check(not t.box.visible, "no packet for STALE_S: hidden")
	check(t._letters() == null, "no parent with the game's letters: the bold sans")
	check(t.sans.antialiasing == TextServer.FONT_ANTIALIASING_NONE, "... with no smoothing")
	check(Task.PANEL.g8 == 104 and Task.PANEL.r8 == 0 and Task.PANEL.b8 == 0 and absf(Task.PANEL.a - 0.82) < 0.01
			and Task.RULE.to_html(false) == "46b046", "the game's box colours: dark green 0.82, a #46b046 line")
	# its sizes at three window scales, the longest texts: never cut, inside the window, above the crosshair
	var longest := [pk("GTSK", 2, 0x19, 0, 0, "F12"), pk("GTSK", 3, 0x19, 999, 9999), pk("GTK", 5, 0x3C, 0, 0),
			pk("GTSK", 4, 9, 1000, 0)]
	var sizes := [Vector2(1280, 720), Vector2(1920, 1080), Vector2(3840, 2160), Vector2(800, 600)]
	var fake := GDScript.new()                            # (the game's letters: 4 game pixels a letter, 12 high)
	fake.source_code = "extends RefCounted\n\nfunc ok() -> bool:\n\treturn true\n\nfunc width(t: String) -> int:\n\treturn 5 * t.length()\n\nfunc height() -> int:\n\treturn 12\n\nfunc pic(t: String, c: Color) -> Texture2D:\n\treturn null\n"
	fake.reload()
	for with_letters in [false, true]:
		var tb: CanvasLayer = Task.new()
		root.add_child(tb)
		await process_frame
		if with_letters:
			tb.letters = fake.new()
			tb.letters_asked = true
		var scales := []
		for p in longest:
			tb.feed(p, 4 if p[1] == 84 and p[3] == 75 else 3)
			for vs in sizes:
				var l: Dictionary = tb._layout(vs)
				var sz: Vector2 = l["size"]
				var r := Rect2(l["at"], sz)
				var tr: Rect2 = l["text"]
				var what := "%s %dx%d (%s)" % [tb.shown, vs.x, vs.y, "game letters" if with_letters else "sans"]
				if not Rect2(Vector2.ZERO, sz).encloses(tr) or tr.size.x <= 0 or tr.size.y <= 0:
					check(false, "text cut: " + what)
				if tb.bar_on and not Rect2(Vector2.ZERO, sz).encloses(l["bar"]):
					check(false, "bars cut: " + what)
				if not Rect2(Vector2.ZERO, vs).encloses(r):
					check(false, "out of the window: " + what)
				if r.end.y > float(l["cross"]) - 16.0:
					check(false, "down on the crosshair: " + what)
				if r.position.y > vs.y * 0.2:
					check(false, "not at the top of the view: " + what)
				if tb.bar_on and tr.position.y + tr.size.y > (l["bar"] as Rect2).position.y:
					check(false, "the bars over the text: " + what)
				if p == longest[0]:
					scales.append(l["sy"])
		check(scales.size() == 4 and scales[0] < scales[1] and scales[1] < scales[2],
				"%s: bigger with the window (%s)" % ["game letters" if with_letters else "sans", scales])
		var l2: Dictionary = tb._layout(Vector2(1920, 1080))
		check((l2["size"] as Vector2).y < 1080 * 0.12, "small: under an eighth of the window's height at 1080p")
		tb.queue_free()
	# the crosshair of the game's 3D window (viewer.gd hud_win), high in a small cockpit window: the box goes up
	var vgs := GDScript.new()
	vgs.source_code = "extends Node\n\nvar hud_win := Rect2i(0, 0, 320, 120)\n"
	vgs.reload()
	var fv: Node = vgs.new()
	root.add_child(fv)
	var t4: CanvasLayer = Task.new()
	fv.add_child(t4)
	await process_frame
	t4.feed(pk("GTSK", 3, 0x19, 400, 125), 4)
	var l4: Dictionary = t4._layout(Vector2(1920, 1080))
	check(absf(float(l4["cross"]) - 60.0 * 1080 / 400.0) < 0.5 and Rect2(l4["at"], l4["size"]).end.y <= float(l4["cross"]) - 16.0
			and (l4["at"] as Vector2).y >= 0, "a crosshair high in the window: the box above it")
	fv.queue_free()
	# the real game_letters.gd on a font made here (the game's header, 7 rows high): ' ' to 'Z', each letter 4 columns,
	# but '%' and '(' with none (as if the game's font had no such letter): the box writes such a text in the sans,
	# never the game's letters short of a character; a text the font has all of in the game's letters
	var Letters := preload("res://scripts/game_letters.gd")
	var gl: RefCounted = Letters.new()
	var first := 32
	var last := 90
	var nl := last - first + 1
	var bits := 88 + 2 * (nl + 1)
	var font := PackedByteArray()
	font.resize(bits + 7 * 40)
	font.encode_s16(36, first)
	font.encode_s16(38, last)
	font.encode_s32(76, bits)
	font.encode_s16(80, 40)
	font.encode_s16(82, 7)
	var col := 0
	for i in nl + 1:
		font.encode_s16(84 + 2 * i, col)
		if i < nl and first + i != 0x25 and first + i != 0x28:
			col += 4
	gl.f = font
	check(gl.ok() and gl.has_all("REPAIR: DONE") and not gl.has_all("REPAIR: WORKING 40 % (12.5 S LEFT)")
			and not gl.has_all("A(B") and not gl.has_all("a"), "game_letters.has_all: a missing letter seen")
	var t5: CanvasLayer = Task.new()
	root.add_child(t5)
	await process_frame
	t5.letters = gl
	t5.letters_asked = true
	t5.feed(pk("GTK", 3, 0x34, 400, 125), 3)
	check(t5._letters_for(t5.shown) == null and t5.lay["text"].size.x > 0,
			"a text with a letter the game's font lacks ('%'): written in the sans")
	t5.feed(pk("GTK", 4, 0x34, 1000, 0), 3)
	check(t5._letters_for(t5.shown) == gl and is_equal_approx(t5.lay["text"].size.x, gl.width(t5.shown) * t5.lay["sx"]),
			"a text the font has all of: the game's letters")
	t5.queue_free()
	t.queue_free()
	print("%d failure(s)" % fails)
	quit(1 if fails else 0)

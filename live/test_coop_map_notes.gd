# Test of the guest's map notes in his own language (scripts/coop_hud.gd own_text, notes_of, _own_notes) without the
# game: the host's note (a French host: "-Point de / récupération") is drawn with the text his own mission file has
# for the note at that place and size ("-pickup / point"); a note his file does not have keeps the host's text. His
# mission file is a small one made in this run's private user folder (removed after). No port.
#   godot --headless --path . --script res://live/test_coop_map_notes.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)
const ResFile := preload("res://scripts/res_file.gd")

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


# a resource 175 record (55 bytes): kind, x, y, width, height (16.16), text
func _record(kind: int, x: int, y: int, w: int, h: int, text: PackedByteArray) -> PackedByteArray:
	var r := PackedByteArray()
	r.resize(55)
	r[0] = kind
	r[1] = 0xFF
	r.encode_s32(5, x)
	r.encode_s32(9, y)
	r.encode_s32(13, w)
	r.encode_s32(17, h)
	for k in mini(text.size(), 29):
		r[25 + k] = text[k]
	return r


# the host's mark for a note (coop_guest.py map_block): its box in words (16.16 >> 10), then its text
func _mark(x: int, y: int, w: int, h: int, text: PackedByteArray) -> PackedByteArray:
	var d := PackedByteArray()
	d.resize(8)
	for k in 4:
		d.encode_u16(2 * k, clampi([x, y, w, h][k] >> 10, 0, 0xFFFF))
	d.append_array(text)
	return d


func _run() -> void:
	var Hud: GDScript = load("res://scripts/coop_hud.gd")
	var fr := PackedByteArray([0x2D]) + "Point de\n r".to_ascii_buffer() + PackedByteArray([0x82]) + "cup".to_ascii_buffer() \
			+ PackedByteArray([0x82]) + "ration".to_ascii_buffer()
	var en := "-pickup\n  point".to_ascii_buffer()
	var X := 0x008C2000
	var Y := 0x00F8C000
	var recs := [_record(2, 0xB1E000, 0xD2C000, 0x20000, 0x20000, PackedByteArray()),
			_record(0, X, Y, 0x40000, 0x30000, en)]
	var notes: Array = Hud.notes_of(recs)
	_check(notes.size() == 1, "his file's text notes only (not its boxes)")
	var host := _mark(X, Y, 0x40000, 0x30000, fr)
	_check(Hud.own_text(host, notes) == en, "a French host's note: his own file's text (\"-pickup / point\")")
	var other := _mark(X + 0x10000, Y, 0x40000, 0x30000, fr)
	_check(Hud.own_text(other, notes) == fr, "a note his file does not have: the host's text")
	_check(Hud.own_text(host, []) == fr, "no file of his: the host's text")

	# his mission file read once, from the mission his window plays
	var dir := OS.get_user_data_dir().path_join("map_notes_test")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("MISS27.RES")
	var f := ResFile.empty()
	ResFile.add(f, 175, 0, 2, ResFile.compound(recs))
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_buffer(ResFile.build(f))
	out.close()
	var vp := Node.new()
	var s := GDScript.new()
	s.source_code = "extends Node\nvar current := {}\n"
	s.reload()
	vp.set_script(s)
	vp.current = {"entry": {"file": path}}
	var h: Node = Hud.new()
	vp.add_child(h)
	_check(Hud.own_text(host, h._own_notes()) == en, "his mission file read: his text")
	vp.current = {"entry": {"file": dir.path_join("MISS99.RES")}}
	_check(h._own_notes().is_empty(), "a mission file he does not have: none (the host's text)")
	vp.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)

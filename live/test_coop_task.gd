# Test of the co-op task box (scripts/coop_task.gd), without the game: the bridge's 'GTK' / 'GTSK' packets (live/
# coop_task.py packet) read back, an older or short packet refused, what each state says to the guest and to the host,
# and the box shown, filled and hidden again in a window of its own (no port, no file).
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
	check(Task.text(Task.parse(pk("GTK", 3, 0x19, 400, 125), 3), false) == "Place charge  40 %  (12.5 s)", "guest: at work")
	check(Task.text(Task.parse(pk("GTSK", 3, 0x19, 400, 125), 4), true) == "Guest: Place charge  40 %  (12.5 s)",
			"host: about his teammate")
	check(Task.text(Task.parse(pk("GTK", 4, 0x34, 1000, 0), 3), false) == "Repair: done", "done")
	check(Task.text(Task.parse(pk("GTK", 6, 0x34, 0, 0), 3), false) == "Repair: cut short", "cut short")
	check(Task.text(Task.parse(pk("GTK", 7, 0x3D, 0, 0), 3), false) == "Electronics: target lost, not done",
			"the time up but the game skipped it: target lost")
	check(Task.text(Task.parse(pk("GTK", 0, 0, 0, 0), 3), false) == "", "state 0: nothing")
	check(Task.text(Task.parse(pk("GTK", 2, 0x77, 0, 0), 3), false) == "Task: press K", "an unknown code: \"Task\"")
	# a French game: French texts
	check(Task.text(Task.parse(pk("GTK", 2, 0x34, 0, 0), 3), false, true) == "Réparation : appuyez sur K",
			"French: press his key")
	check(Task.text(Task.parse(pk("GTSK", 3, 0x19, 400, 125), 4), true, true) == "Invité : Pose de charge  40 %  (12,5 s)",
			"French: the host about his teammate, a decimal comma")
	check(Task.text(Task.parse(pk("GTK", 1, 0x3D, 0, 0), 3), false, true) == "Électronique : allez jusqu'à la cible",
			"French: go there")
	for st in [1, 2, 3, 4, 5, 6, 7]:
		for h in [false, true]:
			var en := Task.text(Task.parse(pk("GTK", st, 0x34, 500, 10), 3), h)
			var fr := Task.text(Task.parse(pk("GTK", st, 0x34, 500, 10), 3), h, true)
			if en == "" or fr == "" or en == fr:
				check(false, "French: state %d (host %s) has its own text" % [st, h])
	check(Task.text(Task.parse(pk("GTK", 0, 0, 0, 0), 3), false, true) == "", "French: state 0: nothing")
	var t: CanvasLayer = Task.new()
	root.add_child(t)
	await process_frame
	t.feed(pk("GTK", 3, 0x34, 250, 200), 3)
	check(t.box.visible and t.bar.visible and int(t.bar.value) == 250, "at work: the box and its bar shown, 25 %")
	t.feed(pk("GTK", 2, 0x34, 0, 0), 3)
	check(t.box.visible and not t.bar.visible, "press the key: the box, no bar")
	t.feed(pk("GTK", 0, 0, 0, 0), 3)
	check(not t.box.visible, "state 0: hidden")
	t.feed(pk("GTK", 1, 0x34, 0, 0), 3)
	t.clock += Task.STALE_S + 0.1
	t._process(0.0)
	check(not t.box.visible, "no packet for STALE_S: hidden")
	t.queue_free()
	# the window's language: asked of the first parent that has _own_french (the guest's box sits in coop_hud.gd,
	# the viewer's child)
	var gs := GDScript.new()                               # (a viewer whose game is French)
	gs.source_code = "extends Node\n\nfunc _own_french() -> bool:\n\treturn true\n"
	gs.reload()
	var fake_viewer: Node = gs.new()
	var mid := CanvasLayer.new()
	root.add_child(fake_viewer)
	fake_viewer.add_child(mid)
	var t2: CanvasLayer = Task.new()
	mid.add_child(t2)
	await process_frame
	t2.feed(pk("GTK", 2, 0x34, 0, 0), 3)
	check(t2.label.text == "Réparation : appuyez sur K", "a French viewer two levels up: the box in French")
	var t3: CanvasLayer = Task.new()
	root.add_child(t3)
	await process_frame
	t3.feed(pk("GTK", 2, 0x34, 0, 0), 3)
	check(t3.label.text == "Repair: press K", "no parent that knows: English")
	fake_viewer.queue_free()
	t3.queue_free()
	print("%d failure(s)" % fails)
	quit(1 if fails else 0)

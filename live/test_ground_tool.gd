# The mission editor's ground tool (tool 5, scripts/editor_terrain.gd, scripts/map_edit.gd) driven as a player would
# (real key and button events), on a COPY of the game and a fresh sandbox, as live/test_editor_session.gd:
# 5 (and the AZERTY key at that place), a raise stroke under the crosshair and its undo byte for byte, flatten,
# smooth, paint, plants; Ctrl+S writes <sandbox>/TNOVA/MAPS/UPL37.RES and the mission's resource 170 names it; the
# reload shows that ground; the viewer finds it in live mode on the copy (TN_SANDBOX_PLAY=1), the game does not; the
# share code imported again gives the same ground; Reset to the game's mission puts 170 back and the map file goes
# (not while another mission names it); a new mission on a flat ground made anew, removed with its map file. Also:
# the other button or Z while a stroke is held, a stroke at the border (the skirt), water painted (drawn, undone),
# a save that can't write the mission keeps its map file. The game folder byte for byte as before at the end.
#   set TN_GAME_DIR=<a FAKE game: a copy holding TNOVA\DATA and TNOVA\MAPS>
#   set TN_SANDBOX_DIR=<an empty folder, made fresh for each run>
#   set TN_GROUND_OUT=<a folder: the share code and the map file written there for the next run>
#   godot --headless --path . --script res://live/test_ground_tool.gd
#   -- --import       on a fresh sandbox: the share code of the run before imported, saved, the same ground
#   -- --light        the light levels of the game's own maps baked again from their heights (no editor)
extends SceneTree

const LGRes := preload("res://scripts/lgres.gd")
const ES := preload("res://scripts/editor_sandbox.gd")
const MapEdit := preload("res://scripts/map_edit.gd")
const ResFile := preload("res://scripts/res_file.gd")
const TNData := preload("res://scripts/tn_data.gd")

var fails := 0
var checks := 0
var sandbox := ""
var game := ""
var out_dir := ""
var game_sums := {}
var viewer: Node
var ed: Node
var file := ""


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


static func _real(p: String) -> bool:
	var low := p.to_lower()
	return p == "" or low.contains("program files") or low.contains("steamapps") or low.contains("gog")


func _initialize() -> void:
	game = OS.get_environment("TN_GAME_DIR").replace("\\", "/").trim_suffix("/")
	sandbox = OS.get_environment("TN_SANDBOX_DIR").replace("\\", "/").trim_suffix("/")
	out_dir = OS.get_environment("TN_GROUND_OUT").replace("\\", "/").trim_suffix("/")
	if _real(game) or not FileAccess.file_exists(game.path_join("TNOVA/DATA/RESMISS.RES")):
		print("TN_GAME_DIR must be a COPY of the game's data (TNOVA/DATA, TNOVA/MAPS), not the game: nothing done")
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	if "--light" in args:
		_light.call_deferred()
		return
	if _real(sandbox) or DirAccess.dir_exists_absolute(sandbox.path_join("TNOVA")) or ES.place_error(sandbox, game) != "" or _real(out_dir):
		print("TN_SANDBOX_DIR must be a new folder outside the game's, TN_GROUND_OUT a folder of the tests: nothing done")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	game_sums = _all_sums(game)
	Engine.max_fps = 60                              # (the brushes go by the time held, as in a real session)
	OS.set_environment("TN_EDITOR", "1")
	OS.set_environment("TN_PLAY_REQUEST", "")
	OS.set_environment("TN_SANDBOX_PLAY", "")
	viewer = load("res://main.tscn").instantiate()
	root.add_child(viewer)
	(_run_import if "--import" in args else _run).call_deferred()


func _all_sums(dir: String) -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(dir):
		out[dir.path_join(f)] = FileAccess.get_sha256(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.merge(_all_sums(dir.path_join(d)))
	return out


func _game_same() -> void:
	var now := _all_sums(game)
	var changed := []
	for p in now:
		if now[p] != game_sums.get(p, ""):
			changed.append(p.get_file())
	for p in game_sums:
		if not now.has(p):
			changed.append(p.get_file() + " (gone)")
	_check(changed.is_empty() and now.size() == game_sums.size(),
		"the fake game's DATA and MAPS are byte for byte as before (%d files): %s" % [now.size(), str(changed)])


func _last_note() -> String:
	var n: Node = ed.notes.get_child(ed.notes.get_child_count() - 1) if ed.notes.get_child_count() > 0 else null
	return n.get_child(0).text if n != null else ""


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


func _key(phys: Key, pressed: bool, ctrl := false, shift := false, code: Key = KEY_NONE) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = phys
	e.keycode = phys if code == KEY_NONE else code
	e.pressed = pressed
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	Input.parse_input_event(e)


func _tap(phys: Key, ctrl := false, shift := false, code: Key = KEY_NONE) -> void:
	_key(phys, true, ctrl, shift, code)
	await _frames(2)
	_key(phys, false, ctrl, shift, code)
	await _frames(2)


func _mouse(button: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = Vector2(1, 1)
	e.global_position = e.position
	Input.parse_input_event(e)


# a stroke: the button held for n frames, then released (the stroke ends, its light is baked)
func _stroke(button: MouseButton, n := 30) -> void:
	_mouse(button, true)
	await _frames(n)
	_mouse(button, false)
	await _frames(4)


func _look_at_ground(g: Vector2) -> void:
	var m: Dictionary = viewer.current["map"]
	var h: float = TNData.height_at(m, g.x, g.y)
	var cam: Camera3D = viewer.camera
	cam.global_position = Vector3(g.x - 8.0, h + 9.0, g.y - 8.0)
	cam.look_at(Vector3(g.x, h, g.y), Vector3.UP)
	await _frames(3)


# where the crosshair meets the ground now
func _aim() -> Vector2:
	var g = ed._ground_at(ed._aim_point())
	return g if g != null else Vector2(-1, -1)


func _wait_loaded(mission: String) -> void:
	for i in 1200:
		await process_frame
		if not viewer.current.is_empty() and ed != null and is_same(ed.seen, viewer.current) and ed.lg != null \
				and ed.path.get_file().to_upper() == mission.to_upper() and ed.nodes.size() == ed.recs.size():
			break
	await _frames(6)


func _load_wait(mission: String) -> void:
	var was = viewer.current
	viewer._load_by_label(mission)
	for i in 1200:
		await process_frame
		if not is_same(viewer.current, was):
			break
	await _wait_loaded(mission)


# the points of the disc (radius r around g)
static func _disc(g: Vector2, r: float) -> Array:
	var out := []
	for y in range(maxi(0, floori(g.y - r)), mini(512, ceili(g.y + r)) + 1):
		for x in range(maxi(0, floori(g.x - r)), mini(512, ceili(g.x + r)) + 1):
			if Vector2(x, y).distance_to(g) <= r:
				out.append(y * MapEdit.N + x)
	return out


static func _r170(p: String) -> String:
	return ResFile.data(ResFile.read(p), 170).get_string_from_ascii().strip_edges()


# the heights of a map file's ground (12 bits a point)
static func _heights_of(d86: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(MapEdit.N * MapEdit.N * 2)
	for i in MapEdit.N * MapEdit.N:
		out.encode_s16(2 * i, d86.decode_s16(3 * i + 1) >> 4)
	return out


func _end() -> void:
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


# ---------------------------------------------------------------- the session
func _run() -> void:
	for i in 600:
		await process_frame
		if viewer.editor != null and viewer.editor.lg != null and not viewer.current.is_empty():
			break
	ed = viewer.editor
	if ed == null or ed.lg == null:
		_check(false, "the map viewer has its editor, a mission is loaded")
		_end()
		return
	var sd := ES.data_of(sandbox)
	var sm := sd.get_base_dir().path_join("MAPS")
	if ed.path.get_file().to_upper() != "MISS37.RES":
		await _load_wait("MISS37.RES")
	file = ed.path
	_check(file == sd.path_join("MISS37.RES") and _r170(file) == "MAP37.RES", "MISS37 loaded from the sandbox, on MAP37.RES (%s)" % file)
	await _tap(KEY_F6)
	_check(ed.active, "F6: the build mode")

	# the tool: 5, and the key at that place on an AZERTY keyboard ("(" there)
	await _tap(KEY_5)
	_check(ed.tool == ed.TERRAIN and ed.tool_labels[4].text == "5 Ground", "5: the ground tool (\"%s\")" % ed.tool_labels[4].text)
	await _tap(KEY_1)
	await _tap(KEY_5, false, false, KEY_PARENLEFT)
	_check(ed.tool == ed.TERRAIN, "the same key on AZERTY (physical 5, gives \"(\"): the ground tool")
	var hint: String = ed._hint()
	_check(hint.contains("Left: raise") and hint.contains("R: brush") and hint.contains("T: material"), "its hint: \"%s\"" % hint)
	_check(ed._help().contains("1-5: tools") and ed._help().contains("Ground (5)"), "the help panel names it")
	_check(ed._tool_list().size() == 5 and ed.menu.tool_buttons.size() == 5, "five tools in the spawn menu's list")
	await _frames(3)
	_check(ed.terrain.panel.visible, "its panel is shown")

	# a spot on a slope near the middle (the flatten and smooth brushes have something to do there)
	var me = ed.terrain.ensure()
	_check(me != null and me.map_name == "MAP37.RES" and not me.is_changed(), "the ground of MAP37.RES opened, unchanged")
	if me == null:
		_end()
		return
	var spot := Vector2(256, 256)
	var best := -1.0
	for y in range(180, 340, 12):
		for x in range(180, 340, 12):
			var s := absf(me.height((y + 3) * 513 + x) - me.height((y - 3) * 513 + x)) + absf(me.height(y * 513 + x + 3) - me.height(y * 513 + x - 3))
			if s > best:
				best = s
				spot = Vector2(x, y)
	await _look_at_ground(spot)
	var g := _aim()
	_check(g.distance_to(spot) < 2.0, "the crosshair on the ground at %s (%s)" % [str(spot), str(g)])
	var ci := roundi(g.y) * 513 + roundi(g.x)
	var disc := _disc(g, 3.0)

	# raise: left held, the heights under the crosshair go up; undo: back byte for byte
	var d86 := (me.d86 as PackedByteArray).duplicate()
	var d83 := (me.d83 as PackedByteArray).duplicate()
	var vh := (viewer.current["map"]["detail"]["h"] as PackedFloat32Array).duplicate()
	var vl := (viewer.current["map"]["detail"]["level"] as PackedByteArray).duplicate()
	var h_before: float = TNData.height_at(viewer.current["map"], g.x, g.y)
	var undo_n: int = ed.undo.size()
	await _stroke(MOUSE_BUTTON_LEFT)
	var up := 0
	for i in disc:
		if me.h12(i) > (d86.decode_s16(3 * i + 1) >> 4):
			up += 1
	var lv_changed := 0
	for i in 513 * 513:
		if me.level(i) != ((d86[3 * i] >> 7) | ((d86[3 * i + 1] & 3) << 1)):
			lv_changed += 1
	_check(up == disc.size() and me.height(ci) > h12f(d86, ci) + 0.5,
		"raise: every point within 3 units of the crosshair went up (%d / %d), the middle by %.2f units" % [up, disc.size(), me.height(ci) - h12f(d86, ci)])
	_check(TNData.height_at(viewer.current["map"], g.x, g.y) > h_before + 0.5, "the view's ground went up too (%.2f -> %.2f)" % [h_before, TNData.height_at(viewer.current["map"], g.x, g.y)])
	_check(lv_changed > 0, "its light levels baked again around it (%d points)" % lv_changed)
	_check(ed.dirty and ed.undo.size() == undo_n + 1 and ed.undo[-1]["op"] == "terrain", "one stroke, one undo step, unsaved")
	await _tap(KEY_Z)
	_check(me.d86 == d86 and me.d83 == d83, "undo: the map's points back byte for byte (heights, tiles, light levels)")
	_check(viewer.current["map"]["detail"]["h"] == vh and viewer.current["map"]["detail"]["level"] == vl, "and the view's heights and levels too")

	# lower with the right button
	await _stroke(MOUSE_BUTTON_RIGHT, 20)
	_check(me.height(ci) < h12f(d86, ci) - 0.3, "right held: lower (%.2f)" % (me.height(ci) - h12f(d86, ci)))
	await _tap(KEY_Z)
	_check(me.d86 == d86, "undone")
	await _held_buttons(me, d86, ci)
	await _border_and_water(me, d86, g)

	# flatten: R twice, towards the height where the stroke starts
	await _tap(KEY_R)
	await _tap(KEY_R)
	_check(ed.terrain.KINDS[ed.terrain.kind] == "flatten", "R, R: flatten")
	var tgt: float = TNData.height_at(viewer.current["map"], g.x, g.y)
	var dev0 := 0.0
	for i in disc:
		dev0 += absf(me.height(i) - tgt)
	await _stroke(MOUSE_BUTTON_LEFT)
	var dev1 := 0.0
	for i in disc:
		dev1 += absf(me.height(i) - tgt)
	_check(dev0 > 1.0 and dev1 < dev0 * 0.5, "flatten: the points around the crosshair nearer the height it started on (%.1f -> %.1f)" % [dev0, dev1])

	# smooth
	await _tap(KEY_R)
	_check(ed.terrain.KINDS[ed.terrain.kind] == "smooth", "R: smooth")
	var sg := g + Vector2(14, 0)
	await _look_at_ground(sg)
	sg = _aim()
	var sdisc := _disc(sg, 4.0)
	var rough0 := _rough(me, sdisc)
	await _stroke(MOUSE_BUTTON_LEFT, 40)
	var rough1 := _rough(me, sdisc)
	_check(rough1 < rough0, "smooth: the ground there less rough (%.2f -> %.2f)" % [rough0, rough1])

	# paint: T picks a material (and the paint brush), one that is not under the crosshair
	var under: int = me.vmat[roundi(sg.y) * 513 + roundi(sg.x)]
	await _tap(KEY_T)
	for k in 12:
		if ed.terrain.mat != under:
			break
		await _tap(KEY_T)
	_check(ed.terrain.KINDS[ed.terrain.kind] == "paint" and ed.terrain.mat != under, "T: paint with %s (under the crosshair: %s)" % [me.mat_names[ed.terrain.mat], me.mat_names[under]])
	var pdisc := _disc(sg, 3.0)
	var tiles0 := []
	for i in pdisc:
		tiles0.append(me.tile(i))
	await _stroke(MOUSE_BUTTON_LEFT, 10)
	var painted := 0
	var retiled := 0
	for k in pdisc.size():
		painted += 1 if me.vmat[pdisc[k]] == ed.terrain.mat else 0
		retiled += 1 if me.tile(pdisc[k]) != tiles0[k] else 0
	var whole := true
	for i in pdisc:
		if i % 513 < 512 and i / 513 < 512:
			whole = whole and me.corners_of(i) == [me.vmat[i], me.vmat[i + 1], me.vmat[i + 514], me.vmat[i + 513]] \
				or me.shapes.get((me.vmat[i] << 24) | (me.vmat[i + 1] << 16) | (me.vmat[i + 514] << 8) | me.vmat[i + 513], []).is_empty()
	_check(painted == pdisc.size() and retiled > 0, "paint: the points under it take the material (%d / %d), %d tiles picked again" % [painted, pdisc.size(), retiled])
	_check(whole, "each cell's tile has the four corners painted (the planet's own edge tiles where it has them)")

	# plants: R, left adds the map's plant list, right takes plants away
	await _tap(KEY_R)
	_check(ed.terrain.KINDS[ed.terrain.kind] == "plants", "R: plants")
	var pg := g + Vector2(-16, 6)
	await _look_at_ground(pg)
	pg = _aim()
	var cells := []
	for gx in range(floori((pg.x - 5.0) / 4.0), floori((pg.x + 5.0) / 4.0) + 1):
		for gy in range(floori((pg.y - 5.0) / 4.0), floori((pg.y + 5.0) / 4.0) + 1):
			if Vector2(gx * 4 + 2, gy * 4 + 2).distance_to(pg) < 5.0:
				cells.append(gx * 128 + gy)
	var v: int = me.veg_lists[ed.terrain.veg_i][0] if not me.veg_lists.is_empty() else -1
	if v < 0:
		_check(false, "MAP37 has plant lists")
	else:
		await _stroke(MOUSE_BUTTON_LEFT, 40)
		var got := 0
		for c in cells:
			got += 1 if me.d83[c] == v else 0
		_check(got > 0, "plants: left held puts the map's list %d (%s) in cells around the crosshair (%d / %d)" % [v, str(me.veg_lists[ed.terrain.veg_i][1]), got, cells.size()])
		_check(viewer.current["map"]["veg_map"] == me.d83, "the view's plants are the map's")
		await _stroke(MOUSE_BUTTON_RIGHT, 20)
		var left := 0
		for c in cells:
			left += 1 if me.d83[c] != 0 else 0
		_check(left == 0, "right held: no plant left there")

	# save: the ground written as a map of its own in the sandbox's MAPS, named in resource 170
	var sum_saved: String = me.checksum()
	var heights_saved := _heights_of(me.d86)
	await _tap(KEY_S, true)
	var own := sm.path_join("UPL37.RES")
	_check(not ed.dirty and FileAccess.file_exists(own) and _r170(file) == "UPL37.RES", "Ctrl+S: %s written, MISS37's resource 170 names it (%s)" % [own, _r170(file)])
	var mk = JSON.parse_string(FileAccess.get_file_as_string(own + MapEdit.MARK)) if FileAccess.file_exists(own + MapEdit.MARK) else null
	_check(mk is Dictionary and mk.get("map") == "MAP37.RES", "its mark says it starts from MAP37.RES")
	_check(not FileAccess.file_exists(game.path_join("TNOVA/MAPS/UPL37.RES")) and not FileAccess.file_exists(sd.path_join("UPL37.RES"))
		and not FileAccess.file_exists(own + ".tmp"), "nothing in the game's MAPS, nothing in the sandbox's DATA, no .tmp left")
	var saved_bytes := FileAccess.get_file_as_bytes(own)
	var sf := ResFile.read(own)
	_check(_heights_of(ResFile.data(sf, 86)) == heights_saved and ResFile.data(sf, 83) == me.d83, "the file holds the ground as edited (heights, plants)")
	var tmpl := ResFile.read(game.path_join("TNOVA/MAPS/MAP37.RES"))
	var same_rest := true
	for e in tmpl.get("entries", []):
		if e["id"] != 86 and e["id"] != 83:
			same_rest = same_rest and ResFile.data(tmpl, e["id"]) == ResFile.data(sf, e["id"])
	same_rest = same_rest and tmpl.get("entries", []).size() == sf.get("entries", []).size() and tmpl.size() > 0
	_check(same_rest, "its other resources are MAP37's (planet, sun, plant lists, outer grid)")
	_game_same()
	var maps_before := _all_sums(sm)
	var pr: Dictionary = ES.prepare(sandbox, game.path_join("TNOVA/DATA"))
	_check(pr["error"] == "" and _all_sums(sm) == maps_before and maps_before.size() == 2, "the sandbox brought up to date (as at each start): its MAPS untouched (%d files)" % maps_before.size())

	# the viewer finds it: the map viewer (reload) and live mode on the copy
	var n: int = ed.recs.size()
	await _load_wait("MISS37.RES")
	var me2 = ed.terrain.ensure()
	var vh2: PackedFloat32Array = viewer.current["map"]["detail"]["h"]
	var same_view := true
	for i in range(0, 513 * 513, 7):
		same_view = same_view and is_equal_approx(vh2[i], (heights_saved.decode_s16(2 * i)) / 24.0)
	_check(me2 != null and _heights_of(me2.d86) == heights_saved and me2.checksum() == sum_saved and me2.map_name == "MAP37.RES",
		"reloaded: the ground read back from UPL37.RES, its heights equal, the same checksum (%s)" % sum_saved)
	_check(same_view and ed.recs.size() == n, "the view shows the edited ground (heights equal), the units as saved")
	var code: String = ed.export_code()
	var mod = ed.Mod.from_text(code)
	_check(code != "" and mod is Dictionary and mod.get("terrain") is Dictionary and mod["terrain"].get("sum") == sum_saved
		and mod["terrain"].get("map") == "MAP37.RES", "the share code has a terrain part on MAP37.RES, sum %s (%d characters)" % [sum_saved, code.length()])
	_put(out_dir.path_join("ground_code.txt"), code.to_utf8_buffer())
	_put(out_dir.path_join("UPL37.RES"), saved_bytes)
	_live_check(own, heights_saved)

	# Reset to the game's mission: 170 back, the map file gone
	await _reset()
	_check(_r170(file) == "MAP37.RES" and FileAccess.get_file_as_bytes(file) == FileAccess.get_file_as_bytes(game.path_join("TNOVA/DATA/MISS37.RES")),
		"Reset to the game's mission: MISS37 is the game's again, 170 names MAP37.RES")
	_check(not FileAccess.file_exists(own) and not FileAccess.file_exists(own + MapEdit.MARK), "and UPL37.RES and its mark are gone")
	var mg = ed.terrain.ensure()
	_check(mg != null and not mg.is_changed() and viewer.current["mission"]["map"].to_upper() == "MAP37.RES", "the view is on the game's map again")

	# the code imported on the game's mission: the same ground, saved: the same file
	var hg: float = TNData.height_at(viewer.current["map"], g.x, g.y)
	var vg := (viewer.current["map"]["detail"]["h"] as PackedFloat32Array).duplicate()
	_check(ed.import_text(code) == "", "the share code imported on MISS37 as the game has it")
	var mi = ed.terrain.me
	_check(mi != null and mi.checksum() == sum_saved and _heights_of(mi.d86) == heights_saved, "the same ground (checksum %s, heights equal)" % (mi.checksum() if mi != null else "?"))
	await _tap(KEY_Z)
	_check(ed.terrain.me != null and not ed.terrain.me.is_changed() and viewer.current["map"]["detail"]["h"] == vg,
		"undo: the import, the game's ground back (the view's heights all as before, %.2f at the crosshair)" % hg)
	_check(ed.import_text(code) == "", "imported again")
	ed.save()
	await _frames(2)
	_check(FileAccess.get_file_as_bytes(own) == saved_bytes and _r170(file) == "UPL37.RES", "saved: UPL37.RES byte for byte the first save's")

	# back to the game's ground, but the mission file can't be written: not saved, its map file kept (the file on disk
	# still names it); written: the map file goes after it
	await _tap(KEY_Z)                                # (the import undone: the game's ground)
	var block := file + ".tmp"
	DirAccess.make_dir_absolute(block)               # (a folder where the mission's .tmp goes: its write fails)
	ed.save()
	await _frames(2)
	var said := _last_note()
	var kept: bool = FileAccess.file_exists(own) and FileAccess.file_exists(own + MapEdit.MARK) and _r170(file) == "UPL37.RES"
	DirAccess.remove_absolute(block)
	_check(said.begins_with("Not saved") and kept, "the game's ground back, the mission can't be written (%s): UPL37.RES kept, MISS37 still names it" % said)
	ed.save()
	await _frames(2)
	_check(not ed.dirty and _r170(file) == "MAP37.RES" and not FileAccess.file_exists(own) and not FileAccess.file_exists(own + MapEdit.MARK),
		"saved: MISS37 on MAP37.RES, then UPL37.RES and its mark gone")
	_check(ed.import_text(code) == "", "imported again")
	ed.save()
	await _frames(2)
	_check(FileAccess.get_file_as_bytes(own) == saved_bytes and _r170(file) == "UPL37.RES", "saved again: UPL37.RES byte for byte the first save's")

	# Reset while another mission of the sandbox names that map: it stays, and goes once none does
	var p6 := sd.path_join("MISS6.RES")
	var m6 := FileAccess.get_file_as_bytes(p6)
	var r6 := ResFile.read(p6)
	ResFile.put(r6, 170, _name80("UPL37.RES"))
	_put(p6, ResFile.build(r6))
	await _reset()
	_check(_r170(file) == "MAP37.RES" and FileAccess.file_exists(own), "Reset while MISS6 names UPL37.RES too: the map file is kept")
	_put(p6, m6)
	_check(ed.terrain.drop_own(file) == "" and not FileAccess.file_exists(own), "MISS6 back on its own map: the map file goes")

	# a new mission on a flat ground made anew, then removed with its map
	await _new_flat()
	_game_same()
	_end()


# the other button pressed while one is held: the same stroke goes on; Z while a stroke is held: it ends there and
# is undone, holding on changes nothing more
func _held_buttons(me, d86: PackedByteArray, ci: int) -> void:
	var undo_n: int = ed.undo.size()
	_mouse(MOUSE_BUTTON_LEFT, true)
	await _frames(15)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	await _frames(15)
	var still: bool = ed.terrain.stroke == 1
	_mouse(MOUSE_BUTTON_RIGHT, false)
	await _frames(2)
	_mouse(MOUSE_BUTTON_LEFT, false)
	await _frames(4)
	_check(still and me.height(ci) > h12f(d86, ci) + 0.5 and ed.undo.size() == undo_n + 1,
		"right pressed while left raises: the raise goes on, one stroke (+%.2f)" % (me.height(ci) - h12f(d86, ci)))
	await _tap(KEY_Z)
	_check(me.d86 == d86, "and one undo puts all of it back")
	_mouse(MOUSE_BUTTON_LEFT, true)
	await _frames(15)
	var mid: float = me.height(ci) - h12f(d86, ci)
	await _tap(KEY_Z)
	var after_z: bool = me.d86 == d86 and ed.terrain.stroke == 0
	await _frames(10)
	_mouse(MOUSE_BUTTON_LEFT, false)
	await _frames(4)
	_check(mid > 0.3 and after_z and me.d86 == d86 and ed.undo.size() == undo_n,
		"Z with the button held (raised +%.2f): that stroke ended and undone, nothing more while held" % mid)


# a stroke at the map's border: its piece built again with the viewer's skirt; water painted on dry ground: the
# water drawn over it, gone when undone
func _border_and_water(me, d86: PackedByteArray, g: Vector2) -> void:
	var mat_det = viewer.ground_mats[0]
	var old := {}
	for c in viewer.world.get_children():
		old[c] = true
	await _look_at_ground(Vector2(3, 300))
	var bg := _aim()
	await _stroke(MOUSE_BUTTON_LEFT, 10)
	var skirted := false
	for c in viewer.world.get_children():
		if c is MeshInstance3D and not old.has(c) and c.material_override == mat_det and c.mesh != null:
			var ab: AABB = c.mesh.get_aabb()
			if ab.size.x <= 64.5 and absf(ab.position.x) < 0.5 and absf(ab.position.z - 256.0) < 0.5:
				skirted = c.mesh.surface_get_array_len(0) > 65 * 65
	_check(bg.x >= 0.0 and bg.x < 6.0 and skirted, "a stroke at the map's west border (%s): its piece built again with the viewer's skirt" % str(bg))
	await _tap(KEY_Z)
	_check(me.d86 == d86, "undone")
	var pl: Dictionary = viewer.current["map"]["planet_data"]
	var wm := -1
	if pl.get("ok", false) and pl.get("water_mask") != null:
		for mm in me.materials():
			var ts: Array = me.mat_tiles[mm[0]]
			if pl["water"][ts[0]] == 1:
				wm = mm[0]
	if wm < 0:
		print("(the planet of MAP37 has no water material: the water's rebuild not checked)")
		await _look_at_ground(g)
		return
	var wg := g
	for k in 40:
		var p := g + Vector2(-30 + 6 * (k % 10), 20 + 6 * (k / 10))
		var dry := true
		for dy in range(-5, 6):
			for dx in range(-5, 6):
				dry = dry and pl["water"][me.tile((roundi(p.y) + dy) * 513 + roundi(p.x) + dx)] == 0
		if dry:
			wg = p
			break
	var kind0: int = ed.terrain.kind
	var mat0: int = ed.terrain.mat
	ed.terrain.kind = ed.terrain.KINDS.find("paint")
	ed.terrain.mat = wm
	await _look_at_ground(wg)
	wg = _aim()
	old.clear()
	for c in viewer.world.get_children():
		old[c] = true
	var chunk := Vector2i(int(wg.x) / 64 * 64, int(wg.y) / 64 * 64)
	var pre := _water_in(chunk, ed.terrain._water_det(), {})   # (the map's own water in that piece)
	await _stroke(MOUSE_BUTTON_LEFT, 6)
	var wmat = ed.terrain._water_det()
	var drawn := _water_in(chunk, wmat, old)
	await _tap(KEY_Z)
	var back := _water_in(chunk, wmat, {})
	ed.terrain.kind = kind0
	ed.terrain.mat = mat0
	_check(drawn > pre and wmat != null, "water (%s) painted at %s: the water drawn over it (%d -> %d triangles in that piece)" % [me.mat_names[wm], str(wg), pre, drawn])
	_check(me.d86 == d86 and back == pre, "undone: the map's points back, that piece's water as before (%d triangles)" % back)
	await _look_at_ground(g)


# the water triangles over the piece at chunk (not counting the meshes of skip)
func _water_in(chunk: Vector2i, wmat, skip: Dictionary) -> int:
	var n := 0
	if wmat == null:
		return 0
	for c in viewer.world.get_children():
		if c is MeshInstance3D and not skip.has(c) and not c.is_queued_for_deletion() and c.material_override == wmat and c.mesh != null:
			var ab: AABB = c.mesh.get_aabb()
			if ab.size.x <= 64.5 and absf(ab.position.x - chunk.x) < 0.5 and absf(ab.position.z - chunk.y) < 0.5:
				n += c.mesh.surface_get_array_index_len(0) / 3
	return n


func _rough(me, disc: Array) -> float:
	var s := 0.0
	for i in disc:
		s += absf(4.0 * me.height(i) - me.height(i - 1) - me.height(i + 1) - me.height(i - 513) - me.height(i + 513))
	return s


static func h12f(d86: PackedByteArray, i: int) -> float:
	return (d86.decode_s16(3 * i + 1) >> 4) / 24.0


static func _name80(s: String) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(80)
	for i in s.length():
		b[i] = s.unicode_at(i)
	return b


func _put(p: String, d: PackedByteArray) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_buffer(d)
	f.close()


func _reset() -> void:
	ed._ask_revert()
	await _frames(2)
	ed.confirm.hide()
	var was = viewer.current
	ed.confirm.confirmed.emit()
	for i in 1200:
		await process_frame
		if not is_same(viewer.current, was):
			break
	await _wait_loaded("MISS37.RES")


# live mode on the copy (TN_SANDBOX_PLAY=1, what the launcher's Play this mission gives the bridge): the mission is
# read from the copy and its map found in the copy's MAPS; without it the game's files only (no UPL37 there)
func _live_check(own: String, heights: PackedByteArray) -> void:
	var keep = viewer.data
	OS.set_environment("TN_SANDBOX_DIR", sandbox)
	OS.set_environment("TN_SANDBOX_PLAY", "1")
	viewer.data = TNData.new()
	viewer.data.root = game
	viewer._use_sandbox(game, PackedStringArray(["--live"]))
	var d = viewer.data
	var entry := ""
	for e in d.mission_list():
		if str(e["file"]).get_file().to_upper() == "MISS37.RES":
			entry = e["file"]
	var mis: Dictionary = d.load_mission(entry) if entry != "" else {}
	var mp: String = d.resolve(entry, str(mis.get("map", ""))) if not mis.is_empty() else ""
	var m: Dictionary = d.load_map(mp, entry) if mp != "" else {}
	var ok: bool = not m.is_empty()
	if ok:
		var h: PackedFloat32Array = m["detail"]["h"]
		for i in range(0, 513 * 513, 11):
			ok = ok and is_equal_approx(h[i], heights.decode_s16(2 * i) / 24.0)
	_check(d.sandbox == sandbox and entry == ES.data_of(sandbox).path_join("MISS37.RES") and mp == own and ok,
		"live mode on the copy (TN_SANDBOX_PLAY=1): MISS37 from the copy names %s, found at %s, the edited heights" % [str(mis.get("map", "")), mp])
	OS.set_environment("TN_SANDBOX_PLAY", "")
	viewer.data = TNData.new()
	viewer.data.root = game
	viewer._use_sandbox(game, PackedStringArray(["--live"]))
	var d2 = viewer.data
	var g37 := game.path_join("TNOVA/DATA/MISS37.RES")
	_check(d2.sandbox == "" and d2.load_mission(g37).get("map", "").to_upper() == "MAP37.RES" and d2.resolve(g37, "UPL37.RES") == "",
		"live mode on the game itself: the game's MISS37 on MAP37.RES, no UPL37.RES to be found")
	viewer.data = keep


func _new_flat() -> void:
	var sd := ES.data_of(sandbox)
	var mp = ed.mpanel
	if not mp.visible:
		await _tap(KEY_M)
	var lk: OptionButton = mp.fields.get("new_like")
	var go: OptionButton = mp.fields.get("new_ground")
	_check(lk != null and go != null and go.item_count == 3, "MY MISSIONS: a Ground choice (%s)" % (str(go.item_count) if go != null else "none"))
	if lk == null or go == null:
		return
	for k in lk.item_count:
		if str(lk.get_item_metadata(k)) == "MISS37.RES":
			lk.select(k)
	go.select(1)
	mp.fields["new_name"].text = "FLAT TEST"
	var was = viewer.current
	mp.fields["new_create"].pressed.emit()
	for i in 1200:
		await process_frame
		if not is_same(viewer.current, was):
			break
	await _wait_loaded("MISS18.RES")
	var p18 := sd.path_join("MISS18.RES")
	var own := sd.get_base_dir().path_join("MAPS/UPL18.RES")
	var mk = JSON.parse_string(FileAccess.get_file_as_string(own + MapEdit.MARK)) if FileAccess.file_exists(own + MapEdit.MARK) else null
	_check(ed.path == p18 and _r170(p18) == "UPL18.RES" and FileAccess.file_exists(own) and mk is Dictionary and mk.get("map") == "MAP37.RES"
		and mk.get("gen") is Dictionary and mk["gen"].get("kind") == "flat", "a new mission on a flat ground: MISS18 names UPL18.RES, made on MAP37's planet (%s)" % _last_note())
	var h: PackedFloat32Array = viewer.current["map"]["detail"]["h"]
	_check(h[100 * 513 + 100] == h[400 * 513 + 300] and h[256 * 513 + 256] == h[100 * 513 + 100], "the view shows it flat")
	var me = ed.terrain.ensure()
	_check(me != null and me.gen.get("kind") == "flat" and me.is_changed(), "the ground tool opens it as a flat ground")
	_check(not FileAccess.file_exists(game.path_join("TNOVA/MAPS/UPL18.RES")), "nothing in the game's MAPS")
	was = viewer.current
	ed.remove_new(18)
	for i in 1200:
		await process_frame
		if not is_same(viewer.current, was) and ed.lg != null:
			break
	await _frames(6)
	_check(not FileAccess.file_exists(p18) and not FileAccess.file_exists(own) and not FileAccess.file_exists(own + MapEdit.MARK),
		"Remove my mission: MISS18 and its map UPL18.RES go")


# ---------------------------------------------------------------- the share code on a fresh sandbox
func _run_import() -> void:
	for i in 600:
		await process_frame
		if viewer.editor != null and viewer.editor.lg != null and not viewer.current.is_empty():
			break
	ed = viewer.editor
	var code := FileAccess.get_file_as_string(out_dir.path_join("ground_code.txt"))
	var first := FileAccess.get_file_as_bytes(out_dir.path_join("UPL37.RES"))
	if ed == null or code == "" or first.is_empty():
		_check(false, "the editor, and the share code of the run before in TN_GROUND_OUT")
		_end()
		return
	if ed.path.get_file().to_upper() != "MISS37.RES":
		await _load_wait("MISS37.RES")
	var sd := ES.data_of(sandbox)
	_check(ed.path == sd.path_join("MISS37.RES") and not DirAccess.dir_exists_absolute(sd.get_base_dir().path_join("MAPS"))
		or DirAccess.get_files_at(sd.get_base_dir().path_join("MAPS")).is_empty(), "a fresh sandbox: MISS37 from it, no map of its own")
	var want: String = ed.Mod.from_text(code)["terrain"]["sum"]
	_check(ed.import_text(code) == "", "the share code of the run before imported")
	var me = ed.terrain.me
	_check(me != null and me.checksum() == want, "the same ground: checksum %s (the code's %s)" % [me.checksum() if me != null else "?", want])
	ed.save()
	await _frames(2)
	var own := sd.get_base_dir().path_join("MAPS/UPL37.RES")
	_check(_r170(ed.path) == "UPL37.RES" and FileAccess.get_file_as_bytes(own) == first, "saved: UPL37.RES byte for byte the one of the run before")
	_game_same()
	_end()


# ---------------------------------------------------------------- the light levels of the game's maps
# Each map's levels baked again from its own heights and sun (map_edit.gd bake()) against the levels the game ships
func _light() -> void:
	var md := game.path_join("TNOVA/MAPS")
	var dd := game.path_join("TNOVA/DATA")
	var names := []
	for f in DirAccess.get_files_at(md):             # (the campaign's maps: MAPn.RES)
		if f.to_upper().begins_with("MAP") and f.to_upper().trim_prefix("MAP").trim_suffix(".RES").is_valid_int():
			names.append(f)
	names.sort()
	var want := int(OS.get_environment("TN_LIGHT_MAPS")) if OS.get_environment("TN_LIGHT_MAPS") != "" else 99
	var done := 0
	var good := 0
	var total := 0
	var same_all := 0
	var worst := 1.0
	for f in names:
		if done >= want:
			break
		var p := md.path_join(f)
		var planet := _planet_of(p)
		var me = MapEdit.open(p, dd.path_join(planet))
		if me.error != "":
			print("     %s: %s" % [f, me.error])
			continue
		if ResFile.data(ResFile.read(p), 82).size() < 12:
			print("     %s: no sun (resource 82): left out" % f)
			continue
		var before := PackedByteArray()
		before.resize(513 * 513)
		for i in 513 * 513:
			before[i] = me.level(i)
		var t0 := Time.get_ticks_msec()
		me.bake(Rect2i(0, 0, 513, 513), true)
		var same := 0
		for i in 513 * 513:
			same += 1 if me.level(i) == before[i] else 0
		var share := same / float(513 * 513)
		worst = minf(worst, share)
		total += 513 * 513
		same_all += same
		done += 1
		good += 1 if share >= 0.97 else 0
		print("%s %s (%s): %.2f %% of the points baked to the game's light level (%d ms)" % [
			"     " if share >= 0.97 else "LOW  ", f, planet, 100.0 * share, Time.get_ticks_msec() - t0])
	_check(good >= 10 and done >= 10, "%d of the %d campaign maps baked again give the game's light level for >= 97 %% of their points" % [good, done])
	_check(same_all >= 0.97 * total, "all of them: %.2f %% of the points the same (the worst map %.2f %%)" % [100.0 * same_all / maxf(1, total), 100.0 * worst])
	_end()


static func _planet_of(map_path: String) -> String:
	var d := ResFile.data(ResFile.read(map_path), 80)
	for i in d.size() - 12:
		if d.slice(i, i + 7).get_string_from_ascii().to_lower() == "resplnt":
			return d.slice(i, i + 12).get_string_from_ascii().to_upper()
	return "RESPLNT0.RES"

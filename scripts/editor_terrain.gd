# The mission editor's ground tool (tool 5): the brushes on the map the mission is played on, drawn as they go.
#   Left held: the brush where the crosshair meets the ground · Right held: its opposite (raise <-> lower; plants:
#   take them away; paint: the material under the crosshair is picked)
#   R / Shift+R: next / previous brush · T / Shift+T: next / previous material or plant list
#   Wheel: the brush's size · Shift + wheel: its strength
# Brushes: raise, lower, flatten (to the height where the stroke starts), smooth, paint (a ground material: the
# planet's own edge tiles where two meet, map_edit.gd), plants (the map's plant lists, resource 83).
# The changes go into the editor's undo (one stroke a step) and are saved with the mission: the ground is written
# as a map file of its own beside the game's (MAPS\UPLnn.RES, map_edit.gd), the mission's resource 170 names it;
# the game's own map is never written. The light levels around a stroke are baked again when it ends (the hills'
# shadows); while it lasts they follow the slopes only. Plants are drawn when their stroke ends. A changed border
# blends the outer grid's ring into it in the file (map_edit.gd outer_now(); the view shows the ring after a reload).
# Only in the sandbox copy (editor_sandbox.gd): the map file goes into <sandbox>/TNOVA/MAPS (own_dir()), which the
# launcher lays over the game's TNOVA\MAPS to play the mission. A map the game has only on its CD (Steam) is read
# from Uplink's copy of the CD's maps (tn_data.gd resolve()) and written whole: the game needs nothing else.
extends Node

const MapEdit := preload("res://scripts/map_edit.gd")
const TNData := preload("res://scripts/tn_data.gd")
const ResFile := preload("res://scripts/res_file.gd")
const EditorSandbox := preload("res://scripts/editor_sandbox.gd")
const Terrain := preload("res://scripts/terrain.gd")

const KINDS := ["raise", "lower", "flatten", "smooth", "paint", "plants"]
const KIND_NAMES := ["Raise", "Lower", "Flatten", "Smooth", "Paint ground", "Plants"]
const CHUNK := 64
const SYNC_MS := 90

var ed                                  # the mission editor
var viewer
var me = null                           # map_edit.gd for the mission loaded (made when first needed)
var me_for := ""                        # ... its mission file
var kind := 0
var radius := 6.0
var strength := 3.0                     # raise / lower: units a second at the middle; flatten / smooth: share a second
var mat := -1                           # paint: the material
var veg_i := 0                          # plants: index in me.veg_lists
var stroke := 0                         # 0 none, 1 left, 2 right
var target := 0.0                       # flatten: the height
var due := Rect2i()                     # changed, not drawn yet
var due_any := false
var sync_t := 0
var stroke_rect := Rect2i()
var stroke_any := false
var heights_before := {}                # node -> the ground's height under it when the stroke began
var last_plants := 0
var plants_due := false                 # plants changed by the stroke, not drawn yet
var drop_after := false                 # (save) the mission's own ground file to remove once the mission is written
var panel: PanelContainer
var info: Label
var ring: MeshInstance3D
var ring_mesh: ImmediateMesh


func setup(editor) -> void:
	ed = editor
	viewer = editor.viewer
	panel = PanelContainer.new()
	panel.position = Vector2(12, 58)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", editor.Menu._box(Color(0.05, 0.06, 0.08, 0.82), Color(0.3, 0.62, 0.95), 1, 8, 8))
	panel.visible = false
	editor.hud.add_child(panel)
	info = Label.new()
	info.add_theme_font_size_override("font_size", 15)
	panel.add_child(info)
	ring_mesh = ImmediateMesh.new()
	ring = MeshInstance3D.new()
	ring.mesh = ring_mesh
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(0.4, 0.85, 1.0)
	rm.no_depth_test = true
	rm.vertex_color_use_as_albedo = false
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)


func on() -> bool:
	return ed != null and ed.active and ed.tool == ed.TERRAIN and ed.lg != null


# ---------------------------------------------------------------- the map being changed
# the editor's map_edit.gd for the mission loaded (null when the ground can't be changed: error said)
func ensure():
	if me != null and me_for == ed.path:
		return me
	me = null
	var cur: Dictionary = viewer.current
	if cur.is_empty():
		return null
	var mis: Dictionary = cur["mission"]
	var now := str(mis.get("map", "")).to_upper()
	var base := now
	var gen := {}
	var own_path := ""
	if MapEdit.is_ours(now):
		own_path = viewer.data.resolve(ed.path, now)
		var mk := MapEdit.mark_of(own_path)
		if mk.is_empty():
			ed.notify("The ground %s has lost its note (%s): it can't be changed" % [now, MapEdit.MARK], ed.BAD)
			return null
		base = str(mk["map"]).to_upper()
		gen = mk.get("gen", {}) if mk.get("gen") is Dictionary else {}
	var tp: String = viewer.data.resolve(ed.path, base)
	var pp: String = viewer.data.resolve(ed.path, str(cur["map"]["planet"]))
	if tp == "" or pp == "":
		ed.notify("The ground can't be changed: %s or its planet is missing" % base, ed.BAD)
		return null
	var m = MapEdit.open(tp, pp)
	if m.error != "":
		ed.notify("The ground can't be changed: " + m.error, ed.BAD)
		return null
	if not gen.is_empty():
		# (only the base the changes count from: the ground itself is the file's, read below)
		var e: String = m.generate(str(gen.get("kind", "flat")), int(gen.get("seed", 1)), int(gen.get("h", 0)) / MapEdit.UNIT, int(gen.get("mat", 0)), false)
		if e != "":
			ed.notify("The ground can't be changed: " + e, ed.BAD)
			return null
	if own_path != "":
		var e: String = m.load_current(FileAccess.get_file_as_bytes(own_path))
		if e != "":
			ed.notify("The ground can't be changed: " + e, ed.BAD)
			return null
	me = m
	me_for = ed.path
	if mat < 0 or mat >= me.mat_tiles.size() or me.mat_tiles[mat].is_empty():
		mat = _common_material()
	veg_i = clampi(veg_i, 0, maxi(0, me.veg_lists.size() - 1))
	return me


# the ground most of the map's middle is (where the squad is usually dropped)
func _common_material() -> int:
	var count := {}
	for y in range(160, 353, 3):
		for x in range(160, 353, 3):
			var v: int = me.vmat[y * MapEdit.N + x]
			count[v] = count.get(v, 0) + 1
	var best := 0
	var bn := -1
	for m in count:
		if count[m] > bn and m < me.mat_tiles.size() and not me.mat_tiles[m].is_empty():
			best = m
			bn = count[m]
	return best


func loaded() -> void:                  # (the editor loaded another mission)
	me = null
	me_for = ""
	stroke = 0
	ring.visible = false


# ---------------------------------------------------------------- input (from the editor)
func press(button: int) -> void:
	if stroke != 0:                                  # (the other button while one is held: the stroke goes on)
		return
	if ensure() == null:
		return
	var g = ed._ground_at(ed._aim_point())
	if g == null:
		ed.notify("Aim at the ground", ed.HOT)
		return
	if button == MOUSE_BUTTON_RIGHT and KINDS[kind] == "paint":      # the material under the crosshair
		var i := clampi(roundi(g.y), 0, 512) * MapEdit.N + clampi(roundi(g.x), 0, 512)
		mat = me.vmat[i]
		ed.notify("Material picked: " + me.mat_names[mat])
		return
	if KINDS[kind] == "plants" and me.veg_lists.is_empty():
		ed.notify("This map has no plant lists", ed.HOT)
		return
	stroke = 1 if button == MOUSE_BUTTON_LEFT else 2
	target = TNData.height_at(viewer.current["map"], g.x, g.y)
	stroke_any = false
	heights_before.clear()
	var m: Dictionary = viewer.current["map"]
	for n in ed.nodes:
		if n != null and is_instance_valid(n):
			heights_before[n] = TNData.height_at(m, n.position.x, n.position.z)
	me.begin_journal()
	last_plants = 0


func wheel(up: bool, shift: bool) -> void:
	if shift:
		strength = clampf(strength * (1.25 if up else 0.8), 0.2, 30.0)
	else:
		radius = clampf(radius * (1.15 if up else 1.0 / 1.15), 1.0, 48.0)


func key(e: InputEventKey) -> bool:
	var pk := e.physical_keycode
	if pk == KEY_R:
		kind = (kind + (KINDS.size() - 1 if e.shift_pressed else 1)) % KINDS.size()
		ed.notify("Brush: " + KIND_NAMES[kind])
		return true
	if pk == KEY_T:
		if ensure() == null:
			return true
		if KINDS[kind] == "plants":
			if not me.veg_lists.is_empty():
				veg_i = (veg_i + (me.veg_lists.size() - 1 if e.shift_pressed else 1)) % me.veg_lists.size()
				ed.notify("Plants: " + str(me.veg_lists[veg_i][1]))
		else:
			var ms: Array = me.materials()
			var at := 0
			for k in ms.size():
				if ms[k][0] == mat:
					at = k
			at = (at + (ms.size() - 1 if e.shift_pressed else 1)) % ms.size()
			mat = ms[at][0]
			if KINDS[kind] != "paint":
				kind = KINDS.find("paint")
			ed.notify("Ground: " + str(ms[at][1]))
		return true
	return false


func hint() -> String:
	var k: String = KINDS[kind]
	var right: String = {"raise": "lower", "lower": "raise", "flatten": "flatten", "smooth": "smooth", "paint": "pick the material",
		"plants": "take plants away"}[k]
	return "Left: %s   ·   Right: %s   ·   %s: brush   ·   %s: material / plants   ·   Wheel: size (Shift: strength)   ·   %s: undo" % [
		KIND_NAMES[kind].to_lower(), right, ed._k(KEY_R), ed._k(KEY_T), ed._k(KEY_Z)]


# ---------------------------------------------------------------- each frame
func _process(dt: float) -> void:
	var o := on()
	panel.visible = o
	if not o:
		ring.visible = false
		if stroke != 0:
			_end_stroke()
		return
	var g = ed._ground_at(ed._aim_point())
	_draw_ring(g)
	_paint_panel()
	if stroke != 0:
		var held := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT if stroke == 1 else MOUSE_BUTTON_RIGHT)
		if not held or ed.menu_open:
			_end_stroke()
		elif g != null:
			_dab(g, dt)
	if due_any and Time.get_ticks_msec() - sync_t > SYNC_MS:
		_sync(due, false)
		due_any = false
		sync_t = Time.get_ticks_msec()


func _dab(g: Vector2, dt: float) -> void:
	var k: String = KINDS[kind]
	var value = 0
	var amount := strength * dt
	match k:
		"raise", "lower":
			if stroke == 2:
				k = "lower" if k == "raise" else "raise"
		"flatten", "smooth":
			amount = clampf(strength * dt, 0.0, 1.0)
			value = target
		"paint":
			value = mat
		"plants":
			if Time.get_ticks_msec() - last_plants < 150:
				return
			last_plants = Time.get_ticks_msec()
			value = 0 if stroke == 2 or me.veg_lists.is_empty() else int(me.veg_lists[veg_i][0])
	var r: Rect2i = me.dab(k, g.x, g.y, radius, amount, value)
	if r.size == Vector2i.ZERO:
		return
	if k == "plants":                                # (the ground itself unchanged: drawn when the stroke ends)
		plants_due = true
		return
	_due(r)


func _due(r: Rect2i) -> void:
	due = r if not due_any else due.merge(r)
	due_any = true
	stroke_rect = r if not stroke_any else stroke_rect.merge(r)
	stroke_any = true


func _end_stroke() -> void:
	stroke = 0
	if me == null:
		return
	var baked: Rect2i = me.bake_touched()               # the levels around it, the hills' shadows too
	if baked.size != Vector2i.ZERO:
		_due(baked)
	var j: Dictionary = me.end_journal()
	if due_any:
		_sync(due, true)                         # (the plants too)
		due_any = false
	elif plants_due:
		_plants_view()
	plants_due = false
	if j.is_empty():
		return
	ed._push({"op": "terrain", "j": j})
	ed.menu.set_file(ed.path.get_file(), ed.dirty)
	_lift_units()


# the editor's undo of one stroke
func undo(op: Dictionary) -> void:
	if me == null or me_for != ed.path:
		return
	var r: Rect2i = me.undo_journal(op["j"])
	if r.size != Vector2i.ZERO:
		heights_before.clear()
		var m: Dictionary = viewer.current["map"]
		for n in ed.nodes:
			if n != null and is_instance_valid(n):
				heights_before[n] = TNData.height_at(m, n.position.x, n.position.z)
		_sync(r, true)
		_lift_units()
	ed.notify("Undone: a stroke of the ground tool")


# ---------------------------------------------------------------- drawing the changes
# the viewer's copy of the ground (heights, tiles, levels) and its pieces in rect drawn again; full: the relief
# shading and the plants too
func _sync(rect: Rect2i, full: bool) -> void:
	var m: Dictionary = viewer.current["map"]
	var gr: Dictionary = m["detail"]
	var pl: Dictionary = m["planet_data"]
	var n := MapEdit.N
	rect = rect.grow(1).intersection(Rect2i(0, 0, n, n))
	var h: PackedFloat32Array = gr["h"]
	var tiles: PackedByteArray = gr["tile"]
	var lv: PackedByteArray = gr["level"]
	var col: PackedColorArray = gr["col"]
	var tc: PackedColorArray = pl["tile_color"]
	var count: int = pl["count"]
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * n + x
			h[i] = me.height(i)
			var t: int = me.tile(i)
			tiles[i] = t if t < count else 0
			lv[i] = me.level(i)
			col[i] = tc[tiles[i]]
	gr["h"] = h
	gr["tile"] = tiles
	gr["level"] = lv
	gr["col"] = col
	var lm := 0
	for y in 512:
		for x in 512:
			lm = maxi(lm, lv[y * n + x])
	gr["level_max"] = lm
	var mat_det = viewer.ground_mats[0] if not viewer.ground_mats.is_empty() else null
	if gr.has("tilemap"):                             # the rows' turns as the game's loader leaves them (0x29431C)
		var img: Image = gr["tilemap"]
		var qual: PackedByteArray = pl.get("qual", PackedByteArray())
		for y in range(rect.position.y, rect.end.y):
			var st: int = me.seed81
			for x in n:
				var i := y * n + x
				var t: int = me.tile(i)
				var r: int = me.turn(i)
				if st >= 0 and qual.size() == 64 and qual[t] == 1:
					st = (st * 2053 + 13849) & 0xFFFF
					r = st >> 14
				img.set_pixel(x, y, Color8(t if t < count else 0, r, 0))
		for sm in [mat_det, _water_det()]:
			if sm != null:
				var tex = sm.get_shader_parameter("tilemap")
				if tex is ImageTexture:
					tex.update(img)
	_rebuild(rect, mat_det)
	if full and mat_det != null:
		mat_det.set_shader_parameter("relief", ImageTexture.create_from_image(viewer._relief_image(h, n, 1.0)))
		_plants_view()


# the ground's pieces (64 x 64 points) that rect touches built again as viewer.gd builds them (terrain.gd: the skirt
# at the map's borders), and the water over them
func _rebuild(rect: Rect2i, mat_det) -> void:
	if mat_det == null:
		return
	var c0 := Vector2i(rect.position.x / CHUNK, rect.position.y / CHUNK)
	var c1 := Vector2i(mini((rect.end.x - 1) / CHUNK, 7), mini((rect.end.y - 1) / CHUNK, 7))
	var area := Rect2i(c0 * CHUNK, (c1 - c0 + Vector2i.ONE) * CHUNK)
	var wmat = _water_det()
	for c in viewer.world.get_children():
		if c is MeshInstance3D and c.mesh != null and (c.material_override == mat_det or (wmat != null and c.material_override == wmat)):
			var ab: AABB = c.mesh.get_aabb()
			if ab.size.x <= CHUNK + 0.5 and area.has_point(Vector2i(int(ab.position.x + 1.0), int(ab.position.z + 1.0))):
				c.queue_free()
	var m: Dictionary = viewer.current["map"]
	var gr: Dictionary = m["detail"]
	var at: int = viewer.world.get_child_count()
	Terrain.build(viewer.world, gr, 1.0, Vector2.ZERO, Rect2i(), mat_det, PackedByteArray(), 0.0 if m["outer"].is_empty() else 3.0, area)
	for i in range(at, viewer.world.get_child_count()):
		var gi = viewer.world.get_child(i)
		if gi is GeometryInstance3D:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var only := _water_only(gr, area)
	if not only.is_empty():
		if wmat == null:
			wmat = _water_det(true)
		if wmat != null:
			Terrain.build(viewer.world, gr, 1.0, Vector2.ZERO, Rect2i(), wmat, only, 0.0, area)


# the water's material over the detailed map (viewer.gd, step 1); make: made when the map had none there yet
func _water_det(make := false):
	for sm in viewer.water_mats:
		if is_equal_approx(float(sm.get_shader_parameter("step_size")), 1.0):
			return sm
	var pl: Dictionary = viewer.current["map"]["planet_data"]
	if not make or not pl.get("ok", false) or pl.get("water_mask") == null:
		return null
	var tint: Color = pl["water_tint"]
	if ed.path.get_file().to_upper() == "MISS2.RES":
		tint = Color8(128, 128, 128)              # (as viewer.gd: the game's mission 2)
	return viewer._water_mat(pl, viewer.current["map"]["detail"], Vector2.ZERO, 1.0, tint)


# the water cells of area (viewer.gd _water_cells, for those chunks only), empty: none
func _water_only(gr: Dictionary, area: Rect2i) -> PackedByteArray:
	var pl: Dictionary = viewer.current["map"]["planet_data"]
	if not pl.get("ok", false) or pl.get("water_mask") == null:
		return PackedByteArray()
	var water: PackedByteArray = pl["water"]
	var tiles: PackedByteArray = gr["tile"]
	var n: int = gr["n"]
	var out := PackedByteArray()
	out.resize(n * n)
	var any := false
	for y in range(area.position.y, mini(area.end.y, n)):
		for x in range(area.position.x, mini(area.end.x, n)):
			var i := y * n + x
			if water[tiles[i]] == 1:
				out[i] = 1
				any = true
	return out if any else PackedByteArray()


func _plants_view() -> void:
	var m: Dictionary = viewer.current["map"]
	m["veg_map"] = me.d83.duplicate()
	for c in viewer.world.get_children():
		if c.is_in_group("vegetation"):
			c.free()
	viewer._add_vegetation(m)


# the units and zone posts back on the ground after a stroke
func _lift_units() -> void:
	var m: Dictionary = viewer.current["map"]
	for n in heights_before:
		if n != null and is_instance_valid(n):
			n.position.y += TNData.height_at(m, n.position.x, n.position.z) - float(heights_before[n])
	heights_before.clear()
	for zi in viewer.zone_nodes:
		ed._place_zone(int(zi))


func _draw_ring(g) -> void:
	ring_mesh.clear_surfaces()
	if g == null:
		ring.visible = false
		return
	ring.visible = true
	var m: Dictionary = viewer.current["map"]
	ring_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for k in 49:
		var a := TAU * k / 48.0
		var p: Vector2 = g + Vector2(cos(a), sin(a)) * radius
		ring_mesh.surface_add_vertex(Vector3(p.x, TNData.height_at(m, p.x, p.y) + 0.15, p.y))
	ring_mesh.surface_end()


func _paint_panel() -> void:
	var lines := ["GROUND"]
	for i in KINDS.size():
		lines.append(("▶ " if i == kind else "   ") + KIND_NAMES[i])
	lines.append("Size %.1f   Strength %.1f" % [radius, strength])
	if me != null:
		if KINDS[kind] == "plants":
			lines.append("Plants: " + (str(me.veg_lists[veg_i][1]) if not me.veg_lists.is_empty() else "(none on this map)"))
		else:
			lines.append("Material: " + (me.mat_names[mat] if mat >= 0 and mat < me.mat_names.size() else "?"))
		lines.append("Map: " + (me.map_name if me.gen.is_empty() else "%s ground on %s" % [str(me.gen.get("kind")), me.planet]))
	info.text = "\n".join(lines)


# ---------------------------------------------------------------- saving, sharing
# (save) the ground written as a map of its own and named in the mission (lg: the editor's mission file, about to
# be written): "" or what went wrong. Untouched: nothing done.
func before_save(path: String, lg) -> String:
	drop_after = false
	if me == null or me_for != path:
		return ""
	var d := own_dir(path)
	if d == "":
		return "the mission is not in your sandbox copy"
	var own := d.path_join(MapEdit.file_for(path))
	if not me.is_changed():                          # back to the game's own map
		if MapEdit.is_ours(LGRes_text(lg.data(170))):
			if not lg.set_data(170, _name80(me.map_name)):
				return "the mission has no map name resource"
		drop_after = true                            # (its own file goes once the mission no longer names it: after_save)
		return ""
	var e: String = me.write(own)
	if e != "":
		return e
	if not lg.set_data(170, _name80(own.get_file())):
		return "the mission has no map name resource"
	return ""


# (save) the mission file written: the ground file it no longer names removed. "" or what went wrong
func after_save(path: String) -> String:
	if not drop_after:
		return ""
	drop_after = false
	return drop_own(path)


static func LGRes_text(b: PackedByteArray) -> String:
	return b.get_string_from_ascii()


# the sandbox's MAPS folder, where a mission of the sandbox has its own ground ("": the mission is not one of the
# sandbox's, nothing is written; never the game's MAPS)
func own_dir(mission_path: String) -> String:
	var sb: String = viewer.data.sandbox
	if sb == "":
		return ""
	var dd := EditorSandbox.data_of(sb)
	if _norm(mission_path.get_base_dir()) != _norm(dd):
		return ""
	var d := MapEdit.maps_dir(dd)
	DirAccess.make_dir_recursive_absolute(d)
	return d


static func _norm(p: String) -> String:
	return p.replace("\\", "/").simplify_path().trim_suffix("/").to_lower()


# the mission's own ground file (and its mark) removed, unless another mission of the sandbox names it: "" or what
# went wrong
func drop_own(mission_path: String) -> String:
	var d := own_dir(mission_path)
	if d == "":
		return ""
	var own := d.path_join(MapEdit.file_for(mission_path))
	if MapEdit.named_by(mission_path.get_base_dir(), own.get_file(), mission_path.get_file()) != "":
		return ""                                    # (still the ground of another mission: kept)
	return MapEdit.remove(own)


static func _name80(name: String) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(80)
	var b := name.to_ascii_buffer()
	for i in mini(79, b.size()):
		out[i] = b[i]
	return out


# the creation's terrain part ({} when the ground is the game's)
func part() -> Dictionary:
	var cur: Dictionary = viewer.current
	if cur.is_empty():
		return {}
	if me == null or me_for != ed.path:
		if not MapEdit.is_ours(str(cur["mission"].get("map", ""))):
			return {}
		if ensure() == null:
			return {}
	return me.part() if me.is_changed() else {}


func snapshot() -> Dictionary:
	return {"me": me, "for": me_for}


func restore(s: Dictionary) -> void:
	var had = me
	me = s.get("me")
	me_for = str(s.get("for", ""))
	if me == null and had != null:                   # (not made yet then: the ground as the mission's file has it)
		ensure()
	if me != null and me_for == ed.path:
		_sync(Rect2i(0, 0, MapEdit.N, MapEdit.N), true)
		_lift_units_all()


# a creation's terrain part put on the mission loaded (nothing written: the player saves). "" or why not.
func import_part(tp) -> String:
	var cur: Dictionary = viewer.current
	if not (tp is Dictionary) or tp.is_empty():      # a creation with no ground: the ground of the game's map
		var mine := MapEdit.is_ours(str(cur["mission"].get("map", "")))
		if not mine and (me == null or me_for != ed.path or not me.is_changed()):
			return ""
		if ensure() == null:
			return "the ground can't be read"
		var m0 = MapEdit.open(me.template_path, me.planet_path)
		if m0.error != "":
			return m0.error
		me = m0
		me_for = ed.path
		_sync(Rect2i(0, 0, MapEdit.N, MapEdit.N), true)
		_lift_units_all()
		return ""
	var mis_map := str(cur["mission"].get("map", "")).to_upper()
	var base := mis_map
	if MapEdit.is_ours(mis_map):
		var mk := MapEdit.mark_of(viewer.data.resolve(ed.path, mis_map))
		base = str(mk.get("map", "")).to_upper()
	if str(tp.get("map", "")).to_upper() != base:
		return "its ground was made on %s; this mission is on %s" % [str(tp.get("map", "")), base]
	var tpath: String = viewer.data.resolve(ed.path, base)
	var pp: String = viewer.data.resolve(ed.path, str(cur["map"]["planet"]))
	var m = MapEdit.open(tpath, pp)
	if m.error != "":
		return m.error
	var e: String = m.apply(tp)
	if e != "":
		return "its ground: " + e
	me = m
	me_for = ed.path
	mat = _common_material()
	_sync(Rect2i(0, 0, MapEdit.N, MapEdit.N), true)
	_lift_units_all()
	return ""


func _lift_units_all() -> void:                 # (the units are made again by the editor's _restore)
	for zi in viewer.zone_nodes:
		ed._place_zone(int(zi))


# (revert) the mission file is the original again: a ground of ours it no longer names goes; one it still names (a
# mission of one's own made on a new ground) is made again as it started
func reverted(path: String) -> void:
	me = null
	me_for = ""
	var d := own_dir(path)
	if d == "":
		return
	var r := ResFile.read(path)
	var now := ResFile.data(r, 170).get_string_from_ascii().to_upper()
	var own := d.path_join(MapEdit.file_for(path))
	if now != own.get_file().to_upper():
		var e := drop_own(path)
		if e != "":
			ed.notify("The mission is the game's again, but its ground file was not removed: " + e, ed.BAD)
		return
	var mk := MapEdit.mark_of(own)
	var g = mk.get("gen")
	if mk.is_empty() or not (g is Dictionary) or g.is_empty():
		return
	var tpath: String = viewer.data.resolve(path, str(mk["map"]))
	var m = MapEdit.open(tpath, viewer.data.resolve(path, _planet_of(tpath)))
	if m.error == "" and m.generate(str(g.get("kind", "flat")), int(g.get("seed", 1)), int(g.get("h", 0)) / MapEdit.UNIT, int(g.get("mat", 0))) == "":
		m.write(own)


static func _planet_of(map_path: String) -> String:
	var d := ResFile.data(ResFile.read(map_path), 80)
	for i in d.size() - 12:
		if d.slice(i, i + 7).get_string_from_ascii().to_lower() == "resplnt":
			return d.slice(i, i + 12).get_string_from_ascii().to_upper()
	return "RESPLNT0.RES"


# a brand new mission's ground made anew (kind "flat" / "hills") on the planet of the game's map it names: written as
# the mission's own map, the mission file (data_dir/file) set on it. "" or what went wrong.
func make_ground(data_dir: String, file: String, kind: String, seed: int) -> String:
	var mpath := data_dir.path_join(file)
	var d := own_dir(mpath)
	if d == "":
		return "the mission is not in your sandbox copy"
	var r := ResFile.read(mpath)
	if r.is_empty():
		return "%s can't be read" % file
	var base := ResFile.data(r, 170).get_string_from_ascii().to_upper()
	var tpath: String = viewer.data.resolve(mpath, base)
	if tpath == "":
		return "the map %s is missing" % base
	var m = MapEdit.open(tpath, viewer.data.resolve(mpath, _planet_of(tpath)))
	if m.error != "":
		return m.error
	me = m
	var e: String = m.generate(kind, seed, _mean_height(m), _common_material())
	me = null
	if e != "":
		return e
	var own := d.path_join(MapEdit.file_for(file))
	e = m.write(own)
	if e != "":
		return e
	ResFile.put(r, 170, _name80(own.get_file()))
	return ResFile.write(mpath, ResFile.build(r))


static func _mean_height(m) -> float:
	var s := 0.0
	var k := 0
	for y in range(224, 289, 8):
		for x in range(224, 289, 8):
			s += m.height(y * MapEdit.N + x)
			k += 1
	return roundf(s / k)

# Impact marks (an extra on top of the game's look: on unless TN_FX_MARKS=0). Where a shot hits the ground it leaves
# a mark that fits its weapon: a laser a thin burnt line along the way its beam went over the ground (its impacts of a
# held trigger joined), the energy bolts (pulsar, plasma, particle beam, ion rifle, disruptor) a small scorched
# spot, missiles, grenades and shells a wide burn, bullets small pocks. They fade out after a while and there are
# never more than MAX of them. Drawn over the ground by marks.gdshader; the game's own burnt squares (viewer.gd
# _live_scorch) stay the game's: a blast's burn is left out on a square the game burnt.
extends Node3D

const TNData = preload("res://scripts/tn_data.gd")
const MARKS = preload("res://marks.gdshader")
const GLOW = preload("res://marks_glow.gdshader")
const SMOKE_EVERY := 0.14      # s between two wisps of smoke off a laser's line (small, thin, gone in a second)
const MAX := 768
const HOLD := 45.0             # s a mark stays whole, then FADE s to go
const FADE := 20.0
# weapon (class 5 type) -> kind: 0 pock, 1 laser line, 2 scorched spot, 3 blast burn, -1 none (smoke grenade, EM)
const KIND := {2: -1, 3: 3, 4: 1, 5: 2, 6: 2, 7: 0, 8: -1, 9: 2, 10: 3, 11: 2, 12: -1, 13: 3, 14: 0, 22: 2, 25: 2, 23: 0}
# kind -> half width, half thickness of its box (world units: a suit is 0.4 tall), strength
const SIZE := {0: [0.022, 0.03, 0.85], 1: [0.03, 0.03, 0.95], 2: [0.07, 0.05, 0.9], 3: [0.45, 0.16, 0.8]}
const LINE_GAP := 0.4          # s: two laser impacts closer in time than this ...
const LINE_REACH := 1.3        # ... and nearer than this are joined by a line
const LINE_PIECE := 0.11       # a line follows the ground, and bends, in stretches of this length

var v: Node                    # the viewer
var shots: Node                # fx_shots.gd
var node: MultiMeshInstance3D
var mat: ShaderMaterial
var glow: ShaderMaterial        # a laser's line while it is hot (marks_glow.gdshader)
var smoked := -1000.0
var on_things := []           # marks on units and walls: [their MultiMeshInstance3D, when made]
const THINGS_MAX := 40
var next := 0                  # the ring's next slot
var used := 0
var newest := -1000.0
var lasers := []               # the last laser impacts: [position, time (s), joined on]
var recent := []               # the last marks: [kind, position, slot, time]
var burns := {}                # slot -> the map square of a blast's burn (left out where the game burns the square)
var map_ref = null
var scorch_ref := PackedByteArray()


func _ready() -> void:
	node = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mm.mesh = box
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	node.multimesh = mm
	mat = ShaderMaterial.new()
	mat.shader = MARKS
	mat.set_shader_parameter("hold", HOLD)
	mat.set_shader_parameter("fade", FADE)
	glow = ShaderMaterial.new()
	glow.shader = GLOW
	mat.next_pass = glow
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	node.visible = false
	add_child(node)
	shots.impact.connect(_on_impact)


func _process(_dt: float) -> void:
	var now: float = v._ticks() / 1000.0
	if v.current.get("map") != map_ref:                # another map: its ground has none of them
		map_ref = v.current.get("map")
		clear()
	if not node.visible:
		return
	if now - newest > HOLD + FADE:
		clear()
		return
	mat.set_shader_parameter("now", now)
	glow.set_shader_parameter("now", now)
	if not burns.is_empty() and v.scorch_prev != scorch_ref:   # the game burnt squares: its own picture there
		scorch_ref = v.scorch_prev
		for slot in burns.keys():
			if _game_burnt(burns[slot]):
				node.multimesh.set_instance_custom_data(slot, Color(0, -1000.0, 0, 0))
				burns.erase(slot)


func clear() -> void:
	for t in on_things:
		if is_instance_valid(t[0]):
			t[0].queue_free()
	on_things.clear()
	next = 0
	used = 0
	lasers.clear()
	recent.clear()
	burns.clear()
	node.multimesh.visible_instance_count = 0
	node.visible = false


func _game_burnt(cell: Vector2i) -> bool:
	var img: Image = v.burn_img
	return img != null and cell.x >= 0 and cell.y >= 0 and cell.x < img.get_width() and cell.y < img.get_height() \
			and img.get_pixel(cell.x, cell.y).r > 0.0


func _on_water(m: Dictionary, p: Vector3) -> bool:
	var pl: Dictionary = m.get("planet_data", {})
	var g: Dictionary = m["detail"]
	var water = pl.get("water")
	if water == null or not g.has("tile"):
		return false
	var n: int = g["n"]
	var tile: int = g["tile"][clampi(int(p.z), 0, n - 1) * n + clampi(int(p.x), 0, n - 1)]
	return tile < water.size() and water[tile] == 1


func _on_impact(typ: int, pos: Vector3, on_ground: bool, _dir: Vector3) -> void:
	var kind: int = KIND.get(typ, 0)
	if kind < 0 or v.current.is_empty():
		return
	if kind == 1:                                       # (how far the held beam goes: viewer.gd _beam_held_shot)
		v.held_reach = pos.distance_to(v.camera.global_position)
		v.held_reach_t = v._ticks()
	var m: Dictionary = v.current["map"]
	if not on_ground:
		if _on_thing(kind, pos, _dir):
			return
		# nothing of the game's there: the ground after all (on a slope the game's effect is often a little over it:
		# "sometimes the laser leaves no trace"), or a tree
		var gh: float = TNData.height_at(m, pos.x, pos.z)
		if pos.y - gh > 0.45 or pos.y - gh < -0.3:
			_on_plant(kind, pos, _dir)
			return
		pos.y = gh
	if pos.x < 1.0 or pos.z < 1.0 or pos.x > 511.0 or pos.z > 511.0 or _on_water(m, pos):
		if shots.debug:
			print("fx mark: none at ", pos, " (off the detailed map, or water)")
		return                                          # (the detailed map only; nothing stays on water)
	var now: float = v._ticks() / 1000.0
	var half: float = SIZE[kind][0]
	if kind == 1 and now - smoked >= SMOKE_EVERY:
		# the cut ground smokes a little: a wisp now and one off the hot line a moment later
		smoked = now
		for k in 2:
			if v.fx_smoke != null:
				v.fx_smoke.wisp(pos + Vector3(0.0, 0.04, 0.0), 0.5 * k * (0.6 + randf()))
				continue
			v._spawn_puff(pos + Vector3(0.0, 0.03, 0.0), 0.15 + 0.08 * randf(), 0.5 * k * (0.6 + randf()),
					Vector3(randf_range(-0.03, 0.03), 0.1 + 0.06 * randf(), randf_range(-0.03, 0.03)), 0.85, 0.4, true)
	# the same place again (a still aim): the mark there is made new, no pile of them
	for r in recent:
		if r[0] == kind and now - float(r[3]) < HOLD and (r[1] as Vector3).distance_to(pos) < half * 0.5:
			_date(r[2], now)
			r[3] = now
			if kind == 1:
				_laser(m, pos, now)
			return
	if kind == 3:
		var cell := Vector2i(int(pos.x), int(pos.z))
		if _game_burnt(cell):
			return
		burns[next] = cell
		scorch_ref = v.scorch_prev
	if kind == 1:
		_laser(m, pos, now)
		half *= 1.6                                     # (where the beam ends: a little wider than its line)
	var slot := _put(m, pos, Vector3.ZERO, half, half, SIZE[kind][1], 4 if kind == 1 else kind, float(SIZE[kind][2]),
			float(lasers[-1][4]) if kind == 1 else now)
	recent.append([kind, pos, slot, now])
	if shots.debug:
		print("fx mark: kind ", kind, " slot ", slot, " at ", pos)
	if recent.size() > 48:
		recent.pop_front()


# a laser's impact: joined to the one just before it nearby by a burnt line following the ground. The line bends
# through the impacts (a curve leaving each along the way the beam was already going), in short pieces: straight
# chords from impact to impact drew ruler lines and sharp corners where the aim had swept round ("too straight",
# 2026-12-05)
func _laser(m: Dictionary, pos: Vector3, now: float) -> void:
	var from = null
	var best := LINE_REACH
	for l in lasers:
		var d: float = (l[0] as Vector3).distance_to(pos)
		if not l[2] and now - float(l[1]) < LINE_GAP and d < best:
			best = d
			from = l
	var tail := [pos, now, false, null, now]            # (.. , when the line reaches it)
	lasers.append(tail)
	if lasers.size() > 24:
		lasers.pop_front()
	if from == null or best < 0.02:
		return
	from[2] = true
	var a: Vector3 = from[0]
	tail[3] = a
	var t1 := pos - a
	var t0 := t1
	if from[3] != null:                                 # the way it came to a: half the turn taken before a, half after
		t0 = (pos - (from[3] as Vector3)) * 0.5
		if t0.length() > best:
			t0 = t0.normalized() * best
		if t0.dot(t1) <= 0.0:                           # (a turn back on itself: no loop)
			t0 = t1
	var n := maxi(1, ceili(best / LINE_PIECE))
	var p0 := a
	# the line is drawn on from a to pos in the time the beam took (the shots' pace): it runs on, no jumps
	var took := clampf(now - float(from[1]), 0.0, LINE_GAP) if v.beam_held_on else 0.0
	tail[4] = now + took
	for k in range(1, n + 1):
		var u := float(k) / n
		var p1 := a.lerp(pos, u) + (t0 - t1) * (u * (1.0 - u) * (1.0 - u))    # (a's own direction, straight into pos)
		p1.y = TNData.height_at(m, p1.x, p1.z)
		_put(m, (p0 + p1) * 0.5, p1 - p0, (p1 - p0).length() * 0.5, SIZE[1][0], SIZE[1][1], 1, float(SIZE[1][2]),
				float(from[4]) + (float(tail[4]) - float(from[4])) * (u - 0.5 / n))
		p0 = p1


# A shot that stopped off the ground: on a unit or a wall. Its mark is a small box across the shot's way, there where
# the game showed the hit, held by what it hit (the nearest unit or building: it goes where that goes); a laser's
# glows first like its marks on the ground. The same shaders: whatever the view shows inside the box is burnt.
func _on_thing(kind: int, pos: Vector3, dir: Vector3) -> bool:
	if kind == 3 or dir.length() < 0.01:
		return true                                     # (a blast: the game's own burn and wreck)
	var now: float = v._ticks() / 1000.0
	var holder: Node3D = null
	var best := 2.5
	for nd in v.live_nodes + v.live_extra.values():
		if nd == null or not is_instance_valid(nd) or not (nd as Node3D).visible or (nd as Node3D).has_meta("player_body"):
			continue
		var d: float = (nd as Node3D).global_position.distance_to(pos)
		if d < best:
			best = d
			holder = nd
	if holder == null:
		return false
	_box(kind, pos, dir, holder, 0.3, now)
	return true


# A shot that stopped in the air on nothing of the game's units: a tree or a bush (pictures facing the view, no model:
# the shot stops on the plant's own shape, the picture stands through its middle). The same mark, alone in the world
# and deep along the shot's way, so that the picture is in it; a laser's smokes a little too.
func _on_plant(kind: int, pos: Vector3, dir: Vector3) -> void:
	if kind == 3 or dir.length() < 0.01:
		return
	var now: float = v._ticks() / 1000.0
	_box(kind, pos, dir, self, 1.6, now)
	if kind == 1 and v.fx_smoke != null and now - smoked >= SMOKE_EVERY:
		smoked = now
		v.fx_smoke.wisp(pos - dir.normalized() * 0.15, 0.0)


func _box(kind: int, pos: Vector3, dir: Vector3, holder: Node3D, deep: float, now: float) -> void:
	for t in on_things.slice(-8):                       # the same place again (a still aim): made new, no pile
		if is_instance_valid(t[0]) and (t[0] as Node3D).global_position.distance_to(pos) < 0.03:
			var c: Color = (t[0] as MultiMeshInstance3D).multimesh.get_instance_custom_data(0)
			c.g = now
			(t[0] as MultiMeshInstance3D).multimesh.set_instance_custom_data(0, c)
			t[1] = now
			newest = now
			return
	var up := -dir.normalized()
	var x := up.cross(Vector3.UP)
	if x.length() < 0.05:
		x = up.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(up).normalized()
	var half: float = [0.03, 0.05, 0.07][kind] * randf_range(0.85, 1.2)
	var mi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = node.multimesh.mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	mm.set_instance_custom_data(0, Color(4.0 if kind == 1 else float(kind), now, 51.0 + randf() * 40.0, 0.9))
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1.0
	holder.add_child(mi)
	mi.global_transform = Transform3D(Basis(x * half * 2.0, up * deep, z * half * 2.0), pos)
	on_things.append([mi, now])
	newest = now
	node.visible = true
	mat.set_shader_parameter("now", now)
	glow.set_shader_parameter("now", now)
	while on_things.size() > THINGS_MAX or (not on_things.is_empty() and now - float(on_things[0][1]) > HOLD + FADE):
		var old = on_things.pop_front()
		if is_instance_valid(old[0]):
			old[0].queue_free()
	if shots.debug:
		print("fx mark: on a thing, kind ", kind, " at ", pos, " held by ", holder.name)


func _date(slot: int, now: float) -> void:
	var c := node.multimesh.get_instance_custom_data(slot)
	c.g = now
	node.multimesh.set_instance_custom_data(slot, c)
	newest = now


# One mark: a box at pos on the ground, along "along" (zero: any way), half_x long, half_z wide, thick up and down
func _put(m: Dictionary, pos: Vector3, along: Vector3, half_x: float, half_z: float, thick: float, kind: int, strength: float, now: float) -> int:
	var e := clampf(maxf(half_x, half_z), 0.05, 0.5)
	var up := Vector3(TNData.height_at(m, pos.x - e, pos.z) - TNData.height_at(m, pos.x + e, pos.z), 2.0 * e,
			TNData.height_at(m, pos.x, pos.z - e) - TNData.height_at(m, pos.x, pos.z + e)).normalized()
	var x := along - up * along.dot(up)
	if x.length() < 1e-4:
		var turn := float((next * 7919 + int(pos.x * 131.0)) % 628) / 100.0
		x = Vector3(cos(turn), 0.0, sin(turn))
		x = x - up * x.dot(up)
	x = x.normalized()
	var z := x.cross(up).normalized()
	var slot := next
	next = (next + 1) % MAX
	used = mini(used + 1, MAX)
	if kind != 3:
		burns.erase(slot)
	var mm := node.multimesh
	mm.set_instance_transform(slot, Transform3D(Basis(x * half_x * 2.0, up * thick * 2.0, z * half_z * 2.0), pos))
	mm.set_instance_custom_data(slot, Color(float(kind), now, float((slot * 37) % 101) / 10.0, strength))
	mm.visible_instance_count = used
	node.visible = true
	newest = maxf(newest, now)                          # (a line's pieces are dated a moment ahead: _laser)
	return slot

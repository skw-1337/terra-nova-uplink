# Real smoke (an extra on top of the game's look: on unless TN_FX_SMOKE=0). The game's smoke screen (a smoke
# grenade's cloud: ~190 flat discs a tenth of a unit wide, 0x2A5A4E) and Uplink's wisps over a laser's hot line were
# thin and flat ("ridicule"). Here a cloud is Uplink's own billows in the volume of the game's (up to ~3.5 units
# high, 1 to 2 around its foot), as thick as the game's cloud has particles left and gone when it is: soft round
# puffs rolling and growing as they rise, lit from the sun's side, soft against the ground (smoke_real.gdshader).
# Cheap: every billow of every cloud in ONE MultiMesh, never more than MAX of them (PER_CLOUD a cloud), and those
# the eye is inside are not drawn at all: one veil over the view stands for them.
extends Node3D

const SMOKE = preload("res://smoke_real.gdshader")
const TNData = preload("res://scripts/tn_data.gd")
const MAX := 224
const PER_CLOUD := 44
const FULL := 190.0            # particles of the game's fresh cloud
const GONE_MS := 600           # a cloud the game no longer sends (no packet at all for that long): no new billows
const FADE := 1.0              # ... and its billows fade out in that many seconds: the game's cloud is gone (a guest's
                               # grenade cloud the game ended in 0.6 s stood 7 s in both windows, 20/12/2026). A cloud
                               # left out of a packet is gone at once (sent()): billows end within ~1.1 s of the game's.
var v: Node                    # the viewer
var node: MultiMeshInstance3D
var mat: ShaderMaterial
var veil: MeshInstance3D
var veil_mat: StandardMaterial3D
var bil := []                  # [pos, vel, born (s), life, size0, size1, seed, turn, opacity, cloud or -1]
var clouds := {}               # game entity -> [centre, particles, msec last sent, billows owed, alive count, gone (s) or -1]
var rng := RandomNumberGenerator.new()
var buf := PackedFloat32Array()
var last := 0.0
var wind := Vector3(0.10, 0.0, 0.05)
var map_ref = null


func _ready() -> void:
	node = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	node.multimesh = mm
	mat = ShaderMaterial.new()
	mat.shader = SMOKE
	mat.render_priority = 2
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = v.FX_LAYER
	node.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	node.visible = false
	add_child(node)
	buf.resize(MAX * 20)
	# the veil: a sheet right before the eye, as grey as the billows it stands for
	veil = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(4.0, 4.0)
	veil.mesh = qm
	veil_mat = StandardMaterial3D.new()
	veil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	veil_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	veil_mat.no_depth_test = true
	veil_mat.disable_fog = true
	veil_mat.render_priority = 3
	veil.material_override = veil_mat
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	veil.layers = v.FX_LAYER
	veil.position = Vector3(0.0, 0.0, -0.3)
	veil.visible = false
	v.camera.add_child(veil)


func clear() -> void:
	bil.clear()
	clouds.clear()
	node.visible = false
	veil.visible = false


# the game's clouds, as its bridge sends them (viewer.gd _live_smoke): where, and how many particles they have left
func cloud(idx: int, centre: Vector3, n: int) -> void:
	var c = clouds.get(idx)
	if c == null or (c[0] as Vector3).distance_to(centre) > 1.0:
		c = [centre, n, 0, 10.0, 0, -1.0]               # a new one: a first burst of billows
		clouds[idx] = c
	c[1] = n
	c[2] = v._ticks()
	c[5] = -1.0


# after each smoke packet (viewer.gd _live_smoke): its clouds are every cloud the game has now (the bridge's and the
# guest's packets list them all, an empty one when the last is over), so one left out ended in the game: its
# billows start fading now, not GONE_MS later (the host's cloud ended at +6.2 s and its billows went at +8.1 s)
func sent(ids: Dictionary) -> void:
	var now: float = v._ticks() / 1000.0
	for idx in clouds:
		var c: Array = clouds[idx]
		if int(idx) != 999999 and not ids.has(idx) and float(c[5]) < 0.0:
			c[2] = 0
			c[5] = now


# is this point inside a cloud drawn here (the game's own discs there are left out)
func covers(p: Vector3) -> bool:
	for c in clouds.values():
		var d: Vector3 = p - (c[0] as Vector3)
		if absf(d.y) < 6.0 and Vector2(d.x, d.z).length() < 3.5:
			return true
	return false


# a thin wisp (a laser's hot line)
func wisp(pos: Vector3, delay: float) -> void:
	if bil.size() >= MAX - 24:
		return
	var now: float = v._ticks() / 1000.0
	bil.append([pos, Vector3(rng.randf_range(-0.04, 0.04), rng.randf_range(0.16, 0.26), rng.randf_range(-0.04, 0.04)),
			now + delay, rng.randf_range(1.2, 1.8), 0.05, rng.randf_range(0.16, 0.24), rng.randf() * 10.0,
			rng.randf_range(-0.5, 0.5), 0.2, -1])
	node.visible = true


func _emit(idx: int, c: Array, now: float, first: bool) -> void:
	var a := rng.randf() * TAU
	var r := sqrt(rng.randf()) * (0.6 if first else 0.9)
	var out := Vector3(cos(a), 0.0, sin(a))
	var pos: Vector3 = (c[0] as Vector3) + out * r + Vector3(0.0, rng.randf_range(0.15, 0.45), 0.0)
	var vel := out * rng.randf_range(0.15, 0.55 if first else 0.4) + Vector3(0.0, rng.randf_range(0.25, 0.95), 0.0)
	bil.append([pos, vel, now, rng.randf_range(6.0, 9.0), rng.randf_range(0.9, 1.3), rng.randf_range(2.2, 3.0),
			rng.randf() * 10.0, rng.randf_range(-0.22, 0.22), rng.randf_range(0.8, 0.95), idx])
	c[4] += 1


func _process(_dt: float) -> void:
	var now: float = v._ticks() / 1000.0
	var dt := clampf(now - last, 0.0, 0.1)
	last = now
	if v.current.get("map") != map_ref:
		map_ref = v.current.get("map")
		clear()
	var ms: int = v._ticks()
	if float(v.smoke_test) != test_d:                  # (tests: viewer.smoke_test = a cloud that far ahead, a minute)
		test_d = float(v.smoke_test)
		test_t = ms
		var f: Vector3 = -v.camera.global_transform.basis.z
		test_at = v.camera.global_position + Vector3(f.x, 0.0, f.z).normalized() * test_d
		test_at.y = TNData.height_at(v.current["map"], test_at.x, test_at.z)
	if test_d > 0.0 and ms < test_t + 60000:
		cloud(999999, test_at, 190)
	for idx in clouds.keys():
		var c: Array = clouds[idx]
		if ms - int(c[2]) > GONE_MS:
			if int(c[4]) <= 0:
				clouds.erase(idx)
			elif float(c[5]) < 0.0:
				c[5] = now
			continue
		var thick := sqrt(clampf(float(c[1]) / FULL, 0.0, 1.0))
		c[3] = minf(float(c[3]) + PER_CLOUD * thick / 7.5 * dt, 12.0)   # (so many alive at once: a billow lasts ~7.5 s)
		while float(c[3]) >= 1.0 and int(c[4]) < PER_CLOUD and bil.size() < MAX:
			c[3] = float(c[3]) - 1.0
			_emit(idx, c, now, float(c[3]) > 2.0)
	if bil.is_empty():
		if node.visible:
			node.visible = false
			veil.visible = false
		return
	var cam: Transform3D = v.camera.global_transform
	var eye := cam.origin
	var fwd := -cam.basis.z
	var keep := []
	var order := []
	var inside := 0.0
	for b in bil:
		var age: float = now - float(b[2])
		var life: float = b[3]
		var fade := 1.0
		if int(b[9]) >= 0 and clouds.has(b[9]) and float(clouds[b[9]][5]) >= 0.0:
			fade = 1.0 - smoothstep(0.0, FADE, now - float(clouds[b[9]][5]))
		if age >= life or fade <= 0.0:
			if int(b[9]) >= 0 and clouds.has(b[9]):
				clouds[b[9]][4] -= 1
			continue
		keep.append(b)
		if age < 0.0:
			continue
		var u := age / life
		# rising and slowing, spreading, drifting with the wind
		var k := (1.0 - exp(-0.45 * age)) / 0.45
		var pos: Vector3 = (b[0] as Vector3) + (b[1] as Vector3) * k + wind * age
		var size: float = lerpf(b[4], b[5], 1.0 - (1.0 - u) * (1.0 - u))
		var op: float = float(b[8]) * smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.55, 1.0, u)) * fade
		var d := pos.distance_to(eye)
		inside += op * (1.0 - smoothstep(0.3 * size, 0.95 * size, d))
		order.append([(pos - eye).dot(fwd), pos, size, op, b[6], age, b[7], 0.74 + 0.26 * smoothstep(0.0, 0.5, u)])
	bil = keep
	order.sort_custom(func(x, y): return x[0] > y[0])   # (far ones first: they are see-through)
	var n := mini(order.size(), MAX)
	for i in n:
		var e: Array = order[i]
		var o := i * 20
		var p: Vector3 = e[1]
		var s: float = e[2]
		buf[o] = s
		buf[o + 1] = 0.0
		buf[o + 2] = 0.0
		buf[o + 3] = p.x
		buf[o + 4] = 0.0
		buf[o + 5] = s
		buf[o + 6] = 0.0
		buf[o + 7] = p.y
		buf[o + 8] = 0.0
		buf[o + 9] = 0.0
		buf[o + 10] = s
		buf[o + 11] = p.z
		buf[o + 12] = e[7]                              # (darker low in the cloud, under the others)
		buf[o + 13] = e[7]
		buf[o + 14] = e[7]
		buf[o + 15] = e[3]
		buf[o + 16] = e[4]
		buf[o + 17] = e[5]
		buf[o + 18] = e[6]
		buf[o + 19] = 0.0
	node.multimesh.buffer = buf
	node.multimesh.visible_instance_count = n
	node.visible = n > 0
	# the light: the sun's and the sky's on a pale grey smoke (dark at night)
	var sun_c: Color = v.sun.light_color * v.sun.light_energy
	var amb: Color = v.env.ambient_light_color * v.env.ambient_light_energy
	var grey := 0.8
	var lit := Vector3(sun_c.r + amb.r, sun_c.g + amb.g, sun_c.b + amb.b) * grey * lit_gain
	var shade := Vector3(amb.r, amb.g, amb.b) * grey * lit_gain * 0.62 + lit * 0.10
	lit = Vector3(minf(lit.x, 0.95), minf(lit.y, 0.95), minf(lit.z, 0.95))
	mat.set_shader_parameter("lit", lit)
	mat.set_shader_parameter("shade", shade)
	mat.set_shader_parameter("sun_view", cam.basis.inverse() * (v.sun_to as Vector3).normalized())
	mat.set_shader_parameter("ir_veil", v.ir_smoke if v.fx_ir else Color(0, 0, 0, 0))
	var va := clampf(inside * 0.7, 0.0, 0.85)
	veil.visible = va > 0.01
	if veil.visible:
		var mid := (lit + shade) * 0.5
		veil_mat.albedo_color = Color(Color(mid.x, mid.y, mid.z).linear_to_srgb(), va)


var lit_gain := 0.9
var test_d := 0.0
var test_t := -1
var test_at := Vector3.ZERO

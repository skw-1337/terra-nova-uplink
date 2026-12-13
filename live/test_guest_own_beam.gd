# Test of the co-op guest's own shot's flash (coop_motion.gd own_shot, TN_COOP_OWN_BEAM, 14/12/2026), without the game.
# His window turns with his mouse at once; the game fired his laser along his suit's heading of a round trip before.
# Here he has turned LAG_TURN on since the cave fired, his camera at his eye of now. The bridge's packet: the gun piece
# (coop_gun_flash.py: his gun of now -> the chain's near end, 1 unit ahead of the eye it fired from, 0.12 aside), the
# game's first chain end to end with it (3 pieces), a missed piece of that chain ('BEAX'), and a host's beam elsewhere.
#  - the flash is drawn in his camera: from his gun (GUN_AT) straight towards what his crosshair is on (his window's
#    pick: coop_fire_pick.gd aim_dist), as long as the game's first chain from his gun;
#  - the old piece (gun_beam: his gun of now -> the chain's near end in the world) was that far off his crosshair's
#    line (measured and printed: the bend he saw);
#  - the game's pieces of that first chain (and the missed one) are not drawn, the host's beam is;
#  - drawn OWN_MS, at least one frame, whatever the views do; watching the host (state != 0) or TN_COOP_OWN_BEAM=0:
#    the gun piece as before (gun_beam, in the world); an entity taken again by another piece is drawn again.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_guest_own_beam.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const LAG_TURN := 18.0                     # degrees he turned since the cave fired (180 degrees a second, 100 ms)
var fails := 0
var checks := 0
var done := false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	if TestGuard.stop(self):
		done = true


func _process(_delta: float) -> bool:
	if not done:
		done = true
		_all()
	return false


static func _w(g: Vector3) -> Vector3:      # the game's (x, y, z) in the viewer's world (viewer.gd 'BEAM': x, z, y)
	return Vector3(g.x, g.z, g.y)


static func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s


func _all() -> void:
	var v = load("res://scripts/viewer.gd").new()
	v.guest_win = true
	v.camera = Camera3D.new()
	v.world = Node3D.new()
	root.add_child(v.camera)
	root.add_child(v.world)
	v.clock_stop = 100000
	var m = load("res://scripts/coop_motion.gd").new()
	m.v = v
	v.coop_motion = m
	var hud: Node = _script("extends Node\nvar state := 0\nvar fire_pick = null\n").new()
	var fp: Node = _script("extends Node\nvar aim_dist := 150.0\nvar aim_t := -1000000\nvar ln := []\n" +
			"func line() -> Array:\n\treturn ln\n").new()
	hud.fire_pick = fp
	root.add_child(hud)
	root.add_child(fp)
	v.coop_hud_node = hud

	# his eye of now; the cave fired from a picture back along heading h_fire, he looks LAG_TURN further left now
	var eye := Vector3(100.0, 120.0, 10.0)             # game
	var h_fire := 0.7
	var h_now := h_fire + deg_to_rad(LAG_TURN)
	var yaw := atan2(-cos(h_now), -sin(h_now))          # (viewer.gd _cam_target)
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), _w(eye))
	v.cam_to = [_w(eye), yaw, 0.0]
	v.yaw = yaw
	v.pitch = 0.0
	var cam: Transform3D = v.camera.global_transform
	fp.ln = [cam.origin, -cam.basis.z]
	fp.aim_dist = 20.0                                   # (a unit 20 units away under his crosshair)
	fp.aim_t = Time.get_ticks_msec()

	var side := 2                                       # GUN_ID + 2: the game's (-sin h, cos h) side, his right
	var f := Vector3(cos(h_fire), sin(h_fire), 0.0)
	var r := Vector3(-sin(h_fire), cos(h_fire), 0.0)    # (his right in the game's frame)
	var f_now := Vector3(cos(h_now), sin(h_now), 0.0)
	var r_now := Vector3(-sin(h_now), cos(h_now), 0.0)
	var gun := eye + f_now * 0.04 + r_now * 0.12 + Vector3(0.0, 0.0, 0.01)
	var near := eye + f * 1.0 + r * 0.12
	var c1 := near + f * 0.25
	var c2 := c1 + f * 0.25
	var c3 := c2 + f * 0.25
	var c4 := c3 + f * 0.25                             # (the missed piece: c3 -> c4)
	var other := [_w(Vector3(130.0, 140.0, 11.0)), _w(Vector3(131.0, 141.0, 11.0)), 0x28]
	var gid: int = v.GUN_FLASH_ID + side
	v.beams = {gid: [_w(gun), _w(near), 0x28], 5: [_w(near), _w(c1), 0x28], 6: [_w(c1), _w(c2), 0x28],
			7: [_w(c2), _w(c3), 0x28], 9: other}
	v.beam_flash = [[gid, v.beams[gid], v._ticks(), false],
			[v.BEAM_MISSED_ID, [_w(c3), _w(c4), 0x28], v._ticks(), false]]
	v.beam_mode = true

	# the old piece, against his crosshair: how far it went off the line his flash takes
	var inv := cam.affine_inverse()
	var g0: Vector3 = m.own_gun(side)
	var aim_c: Vector3 = m._own_aim(cam)
	_check(aim_c.distance_to(Vector3(0.0, 0.0, -20.0)) < 1e-3, "his crosshair's point: 20 units ahead in his camera (%s)" % aim_c)
	var old_dir: Vector3 = (inv * _w(near)) - g0
	var bend := rad_to_deg(old_dir.angle_to(aim_c - g0))
	print("     the old gun piece (his gun of now -> the chain's near end in the world): %.1f degrees off his crosshair's line" % bend)
	_check(bend > 10.0, "the defect reproduced: the old piece bent %.1f degrees off (> 10)" % bend)

	v._beam_flashes()
	_check(m.owns.has(side), "his gun piece taken as his own flash")
	_check(not v.live_fx.has(-1) or not v.live_fx[-1].visible, "the gun piece not drawn in the world")
	_check(bool(v.beam_flash[1][3]), "the missed piece of that chain marked drawn (not drawn)")
	_check(not v.live_fx.has(-2) or not v.live_fx[-2].visible, "the missed piece not drawn")
	for idx in [5, 6, 7]:
		v._live_beam(idx, v.beams[idx])
		_check(not v.live_fx.has(idx) or not v.live_fx[idx].visible, "the game's first-chain piece %d not drawn" % idx)
	v._live_beam(9, other)
	_check(v.live_fx.has(9) and v.live_fx[9].visible, "the host's beam elsewhere drawn")
	var want_len := _w(gun).distance_to(_w(c4))
	_check(absf(float(m.owns[side][0]) - want_len) < 1e-3, "its length: the first chain from his gun, %.2f" % want_len)

	m.frame()
	var mi = m.own_mi.get(side)
	_check(mi != null and mi.visible and mi.get_parent() == v.camera, "drawn in his camera")
	var e: Array = m.own_ends(g0, aim_c, float(m.owns[side][0]))
	var dev := rad_to_deg(((e[1] as Vector3) - (e[0] as Vector3)).angle_to(aim_c - g0))
	_check((e[0] as Vector3).is_equal_approx(g0) and dev < 0.01, "from his gun straight towards his crosshair's point (%.3f degrees)" % dev)
	_check(absf((e[0] as Vector3).distance_to(e[1]) - want_len) < 1e-3, "as long as the game's first chain")

	# his view turns on: the flash turns with it (camera frame), nothing in the world to bend to
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.1, yaw + 0.2, 0.0)), _w(eye) + Vector3(0.0, 0.3, 0.0))
	fp.ln = [v.camera.global_transform.origin, -v.camera.global_transform.basis.z]
	var aim2: Vector3 = m._own_aim(v.camera.global_transform)
	_check(aim2.distance_to(Vector3(0.0, 0.0, -20.0)) < 1e-3, "turned and jumped: his crosshair's point still ahead in his camera")
	m.frame()
	_check(mi.visible, "still drawn within OWN_MS")

	# OWN_MS later: gone
	v.clock_stop += m.OWN_MS
	m.frame()
	_check(not mi.visible and not m.owns.has(side), "gone after %d ms" % m.OWN_MS)

	# at least one frame: a flash that came while no frame was drawn for longer than OWN_MS
	v.beam_flash = [[gid, v.beams[gid], v._ticks(), false]]
	v.beams[gid] = [_w(gun), _w(near), 0x28]
	v.beam_flash[0][1] = v.beams[gid]
	v._beam_flashes()
	v.clock_stop += 200
	m.frame()
	_check(mi.visible, "drawn one frame even when the frame came %d ms late" % 200)
	m.frame()
	_check(not mi.visible, "then gone")

	# the hidden pieces: over after OWN_HIDE_MS, and an entity taken again by another piece is drawn
	v.clock_stop += m.OWN_HIDE_MS
	_check(not m.own_hidden(5), "a hidden piece drawn again after %d ms" % m.OWN_HIDE_MS)
	v.beam_flash = [[gid, v.beams[gid], v._ticks(), false]]
	v._beam_flashes()
	v.beams[6] = [_w(c1) + Vector3(5, 0, 0), _w(c2) + Vector3(5, 0, 0), 0x28]
	_check(not m.own_hidden(6), "an entity taken again by another piece: drawn")
	_check(m.own_hidden(5), "the same piece still there: not drawn")

	# watching the host: the gun piece as before (in the world, gun_beam)
	for case in ["watching", "switch off"]:
		m.owns.clear()
		m.own_hide.clear()
		m.guns.clear()
		if case == "watching":
			hud.state = 1
		else:
			hud.state = 0
			m.own_on = false
		if v.live_fx.has(-1):
			v.live_fx[-1].queue_free()
			v.live_fx.erase(-1)
		v.beam_flash = [[gid, v.beams[gid], v._ticks(), false]]
		v._beam_flashes()
		_check(m.owns.is_empty() and v.live_fx.has(-1) and v.live_fx[-1].visible, "%s: the gun piece drawn in the world as before" % case)
	m.own_on = true

	# the pure helpers
	var pool := [[Vector3(0, 0, 0), Vector3(1, 0, 0)], [Vector3(1, 0, 0), Vector3(2, 0, 0)], [Vector3(5, 5, 5), Vector3(6, 5, 5)],
			[Vector3(2, 0, 0), Vector3(3, 0, 0)]]
	var got: Array = m.chain(Vector3(0, 0, 0), pool)
	got.sort()
	_check(got == [0, 1, 3], "chain: the pieces end to end, in any order, not the one apart (%s)" % [got])
	var z: Array = m.own_ends(Vector3(0.12, 0.01, -0.04), Vector3(0.12, 0.01, -0.04), 2.0)
	_check(((z[1] as Vector3) - (z[0] as Vector3)).is_equal_approx(Vector3(0, 0, -2.0)), "own_ends: no direction, straight ahead")

	for n in m.own_mi.values():
		n.queue_free()
	for n in v.live_fx.values():
		n.queue_free()
	hud.queue_free()
	fp.queue_free()
	v.camera.queue_free()
	v.world.queue_free()
	v.free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

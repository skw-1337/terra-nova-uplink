# Test of the co-op guest's own shot's flash (coop_motion.gd own_shot, TN_COOP_OWN_BEAM, 14/12/2026), without the game.
# His window turns with his mouse at once; the game fired his laser along his suit's heading of a round trip before.
# Here he has turned LAG_TURN on since the cave fired, his camera at his eye of now. The bridge's packet: the gun piece
# (coop_gun_flash.py: his gun of now -> the chain's near end, 1 unit ahead of the eye it fired from, 0.12 aside), the
# game's first chain end to end with it, a missed piece of that chain ('BEAX'), and a host's beam elsewhere.
# What is measured is what the viewer draws (_live_beam and _beam_ribbon recorded by a subclass of viewer.gd), his
# crosshair's line is the real coop_fire_pick.gd line():
#  - the old path (gun_beam + _guns, TN_COOP_OWN_BEAM=0): how far its piece went off his shot's line (the bend he saw);
#  - the flash: from his gun (GUN_AT in his suit's frame) straight towards where his shot goes: what his crosshair is
#    on (coop_fire_pick.gd aim_dist), or his lock while it is within the bridge's LOCK_KEEP of his view (the bridge
#    aims at it then, coop_guest.py step), as long as the game's first chain from his gun (6 units at most);
#  - free look (look_off) and the look down past the game's limit (look_dn.extra): his gun and his aim in his suit's
#    frame, not in his turned camera;
#  - the game's pieces of that first chain within the flash's length are not drawn while the flash is, the ones past it
#    are, and a piece that outlives the flash is drawn again; the host's beam is drawn;
#  - drawn OWN_MS, at least one frame; watching the host (state != 0) or TN_COOP_OWN_BEAM=0: the gun piece as before;
#  - 14/12/2026 review: the pieces it stands for stay hidden while the same pieces, up to OWN_HOLD; at LOCK_KEEP's edge
#    the game's first chain tells whether the bridge aimed at his lock; through his drone or in the photo mode: no
#    flash and nothing picked; his gamepad's fire sends picks too; chain() joins ends within CHAIN_TOL;
#  - a fight's 500 beams: a shot's cost (printed, a bound checked).
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_guest_own_beam.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const LAG_TURN := 18.0                     # degrees he turned since the cave fired (180 degrees a second, 100 ms)
const COST_MS := 4.0                       # a shot's own_shot with 500 beams about: at most this (headless)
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


# the game's first chain of a shot aimed at target (the world): 4 pieces of 0.25 from near (the game's), its points
static func _toward(near: Vector3, target: Vector3) -> Array:
	var d := (target - _w(near)).normalized()
	var g := Vector3(d.x, d.z, d.y)
	return [near, near + g * 0.25, near + g * 0.5, near + g * 0.75, near + g * 1.0]


static func _deg(a: Vector3, b: Vector3) -> float:
	return rad_to_deg(a.angle_to(b))


var v
var m
var hud: Node
var fp: Node
var gid := 0
var side := 2                               # GUN_ID + 2: the game's (-sin h, cos h) side, his right


# a shot: the gun piece gun -> pts[0], the game's first chain pts[0] -> pts[1] -> ... (6/28 entities 5, 6, ...), the
# last piece missed ('BEAX'); other: a host's beam elsewhere (entity 99)
func _shot(gun: Vector3, pts: Array, other: Array) -> void:
	v.beams = {gid: [_w(gun), _w(pts[0]), 0x28], 99: other}
	for i in pts.size() - 2:
		v.beams[5 + i] = [_w(pts[i]), _w(pts[i + 1]), 0x28]
	v.beam_flash = [[gid, v.beams[gid], v._ticks(), false],
			[v.BEAM_MISSED_ID, [_w(pts[pts.size() - 2]), _w(pts[pts.size() - 1]), 0x28], v._ticks(), false]]


func _reset() -> void:
	m.owns.clear()
	m.own_hide.clear()
	m.own_hide_pieces.clear()
	m.guns.clear()
	for n in v.live_fx.values():
		n.queue_free()
	v.live_fx.clear()
	v.drawn.clear()
	v.own_drawn = []
	for n in m.own_mi.values():
		n.visible = false


# the flash as drawn now: [gun end, far end] (the world), or [] when none
func _flash() -> Array:
	v.own_drawn = []
	m.frame()
	var mi = m.own_mi.get(side)
	return v.own_drawn if mi != null and mi.visible else []


func _all() -> void:
	v = _script("extends \"res://scripts/viewer.gd\"\nvar drawn := {}\nvar own_drawn := []\n" +
			"func _live_beam(idx: int, b: Array) -> void:\n\tdrawn[idx] = b\n\tsuper(idx, b)\n" +
			"func _beam_ribbon(mi: MeshInstance3D, b: Array, into: Transform3D) -> void:\n" +
			"\tif mi.get_parent() == camera:\n\t\town_drawn = [b[0], b[1]]\n\tsuper(mi, b, into)\n").new()
	v.guest_win = true
	v.camera = Camera3D.new()
	v.world = Node3D.new()
	root.add_child(v.camera)
	root.add_child(v.world)
	v.clock_stop = 100000
	m = load("res://scripts/coop_motion.gd").new()
	m.v = v
	v.coop_motion = m
	hud = _script("extends Node\nvar state := 0\nvar fire_pick = null\nvar equip = null\nvar lock := 0\nvar lock_pos := Vector3.ZERO\n" +
			"var node: Node3D = null\nfunc _drawn(_idx: int) -> Node3D:\n\treturn node\n").new()
	v.add_child(hud)                                     # (coop_fire_pick.gd: its hud's parent is the viewer)
	fp = load("res://scripts/coop_fire_pick.gd").new()   # (the real one: its line(), not the tree's)
	fp.hud = hud
	hud.fire_pick = fp
	v.coop_hud_node = hud
	gid = v.GUN_FLASH_ID + side
	v.beam_mode = true

	# his eye of now; the cave fired from a picture back along heading h_fire, he looks LAG_TURN further left now
	var eye := Vector3(100.0, 120.0, 10.0)             # game
	var h_fire := 0.7
	var h_now := h_fire + deg_to_rad(LAG_TURN)
	var yaw := atan2(-cos(h_now), -sin(h_now))          # (viewer.gd _cam_target)
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), _w(eye))
	v.cam_to = [_w(eye), yaw, 0.0]
	v.yaw = yaw
	v.pitch = 0.0
	fp.aim_dist = 20.0                                   # (a unit 20 units away under his crosshair)
	fp.aim_t = Time.get_ticks_msec()
	var l: Array = fp.line()
	var aim_w: Vector3 = l[0] + (l[1] as Vector3) * 20.0
	_check((aim_w - _w(eye)).normalized().is_equal_approx(-v.camera.global_transform.basis.z), "his crosshair's line (coop_fire_pick.gd line()): his camera's, no free look")

	var f := Vector3(cos(h_fire), sin(h_fire), 0.0)
	var r := Vector3(-sin(h_fire), cos(h_fire), 0.0)    # (his right in the game's frame)
	var f_now := Vector3(cos(h_now), sin(h_now), 0.0)
	var r_now := Vector3(-sin(h_now), cos(h_now), 0.0)
	var gun := eye + f_now * 0.04 + r_now * 0.12 + Vector3(0.0, 0.0, 0.01)
	var near := eye + f * 1.0 + r * 0.12
	var pts := [near, near + f * 0.25, near + f * 0.5, near + f * 0.75, near + f * 1.0]   # (3 pieces + a missed one)
	var other := [_w(Vector3(130.0, 140.0, 11.0)), _w(Vector3(131.0, 141.0, 11.0)), 0x28]

	# the old path (TN_COOP_OWN_BEAM=0: gun_beam, then _guns each frame), measured as drawn
	m.own_on = false
	_shot(gun, pts, other)
	v._beam_flashes()
	m.frame()
	var old: Array = v.drawn.get(-1, [])
	_check(old.size() == 3, "the old path: its gun piece drawn (_guns)")
	if old.size() == 3:
		var bend := _deg((old[1] as Vector3) - (old[0] as Vector3), aim_w - (old[0] as Vector3))
		print("     the old gun piece as drawn: %.1f degrees off the line to his crosshair's point" % bend)
		_check(bend > 10.0, "the defect reproduced on the old path: %.1f degrees off (> 10)" % bend)
	m.own_on = true
	_reset()

	# the flash
	_shot(gun, pts, other)
	v._beam_flashes()
	_check(m.owns.has(side), "his gun piece taken as his own flash")
	_check(not v.live_fx.has(-1) or not v.live_fx[-1].visible, "the gun piece not drawn in the world")
	_check(bool(v.beam_flash[1][3]), "the missed piece of that chain marked drawn (not drawn)")
	_check(not v.live_fx.has(-2) or not v.live_fx[-2].visible, "the missed piece not drawn")
	for idx in [5, 6, 7]:
		v._live_beam(idx, v.beams[idx])
		_check(not v.live_fx.has(idx) or not v.live_fx[idx].visible, "the game's first-chain piece %d not drawn" % idx)
	v._live_beam(99, other)
	_check(v.live_fx.has(99) and v.live_fx[99].visible, "the host's beam elsewhere drawn")
	var want_len := _w(gun).distance_to(_w(pts[4]))
	_check(absf(float(m.owns[side][0]) - want_len) < 1e-3, "its length: the first chain from his gun, %.2f" % want_len)
	var e := _flash()
	var gun_now: Vector3 = v.camera.global_transform * m.own_gun(side)
	_check(e.size() == 2 and mi_parent_ok(), "drawn in his camera")
	if e.size() == 2:
		var dev := _deg((e[1] as Vector3) - (e[0] as Vector3), aim_w - (e[0] as Vector3))
		_check((e[0] as Vector3).is_equal_approx(gun_now) and dev < 0.01, "from his gun straight towards his crosshair's point (%.3f degrees)" % dev)
		_check(absf((e[0] as Vector3).distance_to(e[1]) - want_len) < 1e-3, "as long as the game's first chain")

	# his view turns on: the flash turns with it, nothing in the world to bend to
	v.yaw = yaw + 0.2
	v.pitch = 0.1
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.1, yaw + 0.2, 0.0)), _w(eye) + Vector3(0.0, 0.3, 0.0))
	l = fp.line()
	e = _flash()
	_check(e.size() == 2 and _deg((e[1] as Vector3) - (e[0] as Vector3), (l[0] + (l[1] as Vector3) * 20.0) - (e[0] as Vector3)) < 0.01,
			"turned and jumped: still from his gun to his crosshair's point")
	v.clock_stop += m.OWN_MS
	_check(_flash().is_empty() and not m.owns.has(side), "gone after %d ms" % m.OWN_MS)
	_check(m.own_hidden(5) and m.own_hidden_piece(v.beam_flash[1][1]), "a first-chain piece still the same after the flash: still not drawn (no pop back from where the cave fired)")
	v.clock_stop += m.OWN_HOLD - m.OWN_MS
	_check(not m.own_hidden(5) and not m.own_hidden_piece(v.beam_flash[1][1]), "the same piece %d ms after the flash came: drawn again" % m.OWN_HOLD)
	v._live_beam(5, v.beams[5])
	_check(v.live_fx.has(5) and v.live_fx[5].visible, "... and drawn by the next view")
	v.yaw = yaw
	v.pitch = 0.0
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), _w(eye))

	# at least one frame: a flash that came while no frame was drawn for longer than OWN_MS, its pieces hidden till then
	_reset()
	_shot(gun, pts, other)
	v._beam_flashes()
	v.clock_stop += 200
	_check(m.own_hidden(5), "a frame %d ms late: its pieces still not drawn before the flash is" % 200)
	_check(not _flash().is_empty(), "drawn one frame even when the frame came %d ms late" % 200)
	_check(_flash().is_empty(), "then gone")
	_check(not m.own_hidden(5), "and its pieces drawn again")
	_shot(gun, pts, other)
	v._beam_flashes()
	v.beams[6] = [_w(pts[1]) + Vector3(5, 0, 0), _w(pts[2]) + Vector3(5, 0, 0), 0x28]
	_check(not m.own_hidden(6), "an entity taken again by another piece: drawn")
	_check(m.own_hidden(5), "the same piece still there: not drawn")

	# his lock: the bridge aims at it within LOCK_KEEP of his view (coop_guest.py step), the flash too
	fp.aim_t = Time.get_ticks_msec()
	l = fp.line()
	var at5: Vector3 = l[0] + (l[1] as Vector3).rotated(Vector3.UP, deg_to_rad(5.0)) * 30.0
	for case in [["lock_pos", null], ["its node", at5 - Vector3(0.0, m.LOCK_UP, 0.0)]]:
		_reset()
		hud.lock = 321
		hud.lock_pos = at5 if typeof(case[1]) == TYPE_NIL else at5 + Vector3(3.0, 0.0, 0.0)
		var nd: Node3D = null
		if typeof(case[1]) != TYPE_NIL:
			nd = Node3D.new()
			root.add_child(nd)
			nd.global_position = case[1]
		hud.node = nd
		_shot(gun, _toward(near, at5), other)              # (the bridge aimed at it: the game's chain goes there)
		v._beam_flashes()
		e = _flash()
		if e.size() == 2:
			var d := (e[1] as Vector3) - (e[0] as Vector3)
			_check(_deg(d, at5 - (e[0] as Vector3)) < 0.01, "a lock 5 degrees off his crosshair (%s): the flash goes at it (%.3f degrees)" % [case[0], _deg(d, at5 - (e[0] as Vector3))])
		else:
			_check(false, "a lock 5 degrees off his crosshair (%s): drawn" % case[0])
		if nd != null:
			nd.queue_free()
		hud.node = null
	_reset()
	hud.lock = 321
	hud.lock_pos = l[0] + (l[1] as Vector3).rotated(Vector3.UP, deg_to_rad(40.0)) * 30.0
	_shot(gun, pts, other)
	v._beam_flashes()
	e = _flash()
	_check(e.size() == 2 and _deg((e[1] as Vector3) - (e[0] as Vector3), aim_w - (e[0] as Vector3)) < 0.01,
			"a lock 40 degrees aside (past LOCK_KEEP): along his crosshair, as the bridge")
	# the edge of LOCK_KEEP: the bridge decided with his suit's heading of then, his window has turned on since; the
	# game's first chain tells which (it lies along the line the bridge aimed)
	var aim_dir: Vector3 = (aim_w - _w(near)).normalized()
	for case in [[28.0, false, "his window within LOCK_KEEP, the bridge aimed along his crosshair"],
			[33.0, true, "his window past LOCK_KEEP, the bridge aimed at his lock"]]:
		_reset()
		hud.lock = 321
		hud.lock_pos = l[0] + (l[1] as Vector3).rotated(Vector3.UP, deg_to_rad(case[0])) * 30.0
		_shot(gun, _toward(near, hud.lock_pos if case[1] else _w(near) + aim_dir * 20.0), other)
		v._beam_flashes()
		e = _flash()
		var want: Vector3 = hud.lock_pos if case[1] else aim_w
		_check(e.size() == 2 and _deg((e[1] as Vector3) - (e[0] as Vector3), want - (e[0] as Vector3)) < 0.01,
				"lock %.0f degrees off, %s: the flash %s" % [case[0], case[2], "at it" if case[1] else "along his crosshair"])
	# no chain of that shot (nothing end to end with his gun piece): his window's LOCK_KEEP, as before
	_reset()
	hud.lock = 321
	hud.lock_pos = at5
	_shot(gun, pts, other)
	v.beams = {gid: v.beams[gid], 99: other}
	v.beam_flash = [v.beam_flash[0]]
	v._beam_flashes()
	e = _flash()
	_check(e.size() == 2 and int(m.owns[side][4]) == -1 and _deg((e[1] as Vector3) - (e[0] as Vector3), at5 - (e[0] as Vector3)) < 0.01,
			"no chain to tell: a lock 5 degrees off, within LOCK_KEEP: at it")
	# third review: a lock up close (2.5 units from his eye), the game's chain aimed at its node (LOCK_UP under the
	# middle drawn, more than 10 degrees from there): still at his lock (LOCK_SLACK), not along his crosshair
	_reset()
	hud.lock = 321
	hud.node = null
	hud.lock_pos = l[0] + (l[1] as Vector3).rotated(Vector3.UP, deg_to_rad(5.0)) * 2.5
	var under: Vector3 = hud.lock_pos - Vector3(0.0, m.LOCK_UP, 0.0)
	_shot(gun, _toward(near, under), other)
	var off_mid := _deg(under - _w(near), hud.lock_pos - _w(near))
	v._beam_flashes()
	e = _flash()
	_check(off_mid > 10.0 and m.owns.has(side) and int(m.owns[side][4]) == 1 and e.size() == 2
			and _deg((e[1] as Vector3) - (e[0] as Vector3), hud.lock_pos - (e[0] as Vector3)) < 0.01,
			"a lock 2.5 units away, the chain %.1f degrees from its middle drawn: at it" % off_mid)
	hud.lock = 0

	# not his own eye's view (through his drone, the photo mode): no flash, the gun piece as before, nothing picked
	for case in ["drone view", "photo mode"]:
		_reset()
		var eq: Node = null
		if case == "drone view":
			eq = _script("extends Node\nvar s := {\"view\": 1}\n").new()
			hud.equip = eq
		else:
			v.photo_on = true
		_shot(gun, pts, other)
		v._beam_flashes()
		_check(m.owns.is_empty() and v.live_fx.has(-1) and v.live_fx[-1].visible, "%s: no flash, the gun piece as before" % case)
		v.current = {"map": {}}
		var pk: PackedByteArray = fp.pick()
		_check(pk.size() == 15 and pk == PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), "%s: nothing picked (zeros: the bridge aims along his view)" % case)
		v.current = {}
		hud.equip = null
		if eq != null:
			eq.free()
		v.photo_on = false
	_reset()
	_shot(gun, pts, other)
	v._beam_flashes()
	_check(m.owns.has(side), "his own eye again: the flash")
	# third review: his drone's VIEW or the photo mode right after a shot: the pieces the flash stood for drawn again at
	# once (no flash there), not OWN_HOLD later
	_check(m.own_hidden(5) and m.own_hidden_piece(v.beam_flash[1][1]), "his shot's first-chain pieces hidden")
	v.photo_on = true
	_check(not m.own_hidden(5) and not m.own_hidden_piece(v.beam_flash[1][1]) and m.own_hide.is_empty()
			and m.own_hide_pieces.is_empty(), "the photo mode right after his shot: those pieces drawn again at once")
	v.photo_on = false

	# fired from his gamepad (no left button): a pick is sent as for his left button (coop_fire_pick.gd firing)
	v.play_buttons.clear()
	_check(not fp.firing(v), "no button, no pad (headless): not firing")
	v.play_buttons[1] = true
	_check(fp.firing(v), "his left button: firing")
	v.play_buttons.clear()
	var pm: Node = _script("extends Node\nvar bits := 1\n").new()
	var pm_was = v.pad_map
	v.pad_map = pm
	print("     joypads connected: %s (the pad's fire bit is read only with one)" % [Input.get_connected_joypads()])
	if 0 in Input.get_connected_joypads():
		_check(fp.firing(v), "his pad's fire (pad_map bit 0): firing")
	v.pad_map = pm_was
	pm.free()

	# free look and the look down past the game's limit: his gun and his aim in his suit's frame
	_reset()
	var ld: Node = _script("extends Node\nvar extra := 0.0\n").new()
	ld.extra = -0.2
	v.look_dn = ld
	v.look_off = Vector2(0.5, 0.1)
	v.camera.rotation = Vector3(v.pitch + v.look_off.y + ld.extra, v.yaw + v.look_off.x, 0.0)   # (viewer.gd)
	l = fp.line()
	var body := Transform3D(Basis.from_euler(Vector3(v.pitch + ld.extra, v.yaw, 0.0)), v.camera.global_position)
	_check((l[1] as Vector3).is_equal_approx(-body.basis.z), "free look: his crosshair's line (line()) stays his suit's")
	_shot(gun, pts, other)
	v._beam_flashes()
	e = _flash()
	var at_fl: Vector3 = l[0] + (l[1] as Vector3) * 20.0
	_check(e.size() == 2 and (e[0] as Vector3).is_equal_approx(body * m.own_gun(side)), "free look: the flash starts at his gun in his suit's frame, not in his turned camera")
	_check(e.size() == 2 and _deg((e[1] as Vector3) - (e[0] as Vector3), at_fl - (e[0] as Vector3)) < 0.01, "free look: towards his crosshair's point")
	v.look_dn = null
	ld.free()
	v.look_off = Vector2.ZERO
	v.camera.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), _w(eye))

	# a first chain longer than the flash (8 units): 6 units drawn by the flash, the pieces past it the game's
	_reset()
	var lng := [near]
	for i in 8:
		lng.append(near + f * float(i + 1))
	_shot(gun, lng, other)
	v._beam_flashes()
	_check(absf(float(m.owns[side][0]) - m.OWN_LEN.y) < 1e-4, "a chain of 8 units: the flash %.1f units" % m.OWN_LEN.y)
	var hidden := []
	var shown := []
	for i in 7:
		v._live_beam(5 + i, v.beams[5 + i])
		var vis: bool = v.live_fx.has(5 + i) and v.live_fx[5 + i].visible
		var reach := maxf(_w(gun).distance_to(v.beams[5 + i][0]), _w(gun).distance_to(v.beams[5 + i][1]))
		if vis:
			shown.append(reach)
		else:
			hidden.append(reach)
	_check(not hidden.is_empty() and hidden.max() <= m.OWN_LEN.y + 0.02, "the pieces within it not drawn (ends at %s)" % [hidden])
	_check(not shown.is_empty() and shown.min() > m.OWN_LEN.y, "the pieces past it drawn (ends at %s)" % [shown])
	_check(not m.own_hidden_piece(v.beam_flash[1][1]) and v.live_fx.has(-2) and v.live_fx[-2].visible, "the missed piece past it drawn")

	# watching the host, the switch off: the gun piece as before (in the world, gun_beam)
	for case in ["watching", "switch off"]:
		_reset()
		if case == "watching":
			hud.state = 1
		else:
			hud.state = 0
			m.own_on = false
		_shot(gun, pts, other)
		v._beam_flashes()
		_check(m.owns.is_empty() and v.live_fx.has(-1) and v.live_fx[-1].visible, "%s: the gun piece drawn in the world as before" % case)
	m.own_on = true
	hud.state = 0

	# a fight: 500 beams about him, his shot among them
	_reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_shot(gun, pts, other)
	for i in 500:
		var a := _w(eye + Vector3(rng.randf_range(-60, 60), rng.randf_range(-60, 60), rng.randf_range(-2, 8)))
		v.beams[200 + i] = [a, a + Vector3(rng.randf_range(-1, 1), 0.0, rng.randf_range(-1, 1)), 0x28]
	var t0 := Time.get_ticks_usec()
	v._beam_flashes()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("     500 beams: the view's flashes with his shot in %.2f ms" % ms)
	_check(m.owns.has(side) and absf(float(m.owns[side][0]) - want_len) < 1e-3, "500 beams: his flash as before")
	_check(ms < COST_MS, "500 beams: %.2f ms (< %.0f)" % [ms, COST_MS])

	# the pure helpers
	var pool := [[Vector3(0, 0, 0), Vector3(1, 0, 0)], [Vector3(1, 0, 0), Vector3(2, 0, 0)], [Vector3(5, 5, 5), Vector3(6, 5, 5)],
			[Vector3(3, 0, 0), Vector3(2, 0, 0)]]
	var got: Array = m.chain(Vector3(0, 0, 0), pool)
	got.sort()
	_check(got == [0, 1, 3], "chain: the pieces end to end, in any order and way round, not the one apart (%s)" % [got])
	var pool2 := [[Vector3(0, 0, 0), Vector3(1, 0, 0)], [Vector3(1.012, 0, 0), Vector3(2, 0, 0)], [Vector3(2.05, 0, 0), Vector3(3, 0, 0)]]
	got = m.chain(Vector3(0.005, 0, 0), pool2)
	got.sort()
	_check(got == [0, 1], "chain: ends 0.012 apart joined (CHAIN_TOL %.2f), 0.05 apart not (%s)" % [m.CHAIN_TOL, got])
	var z: Array = m.own_ends(Vector3(0.12, 0.01, -0.04), Vector3(0.12, 0.01, -0.04), 2.0)
	_check(((z[1] as Vector3) - (z[0] as Vector3)).is_equal_approx(Vector3(0, 0, -2.0)), "own_ends: no direction, straight ahead")
	var oa: Vector2 = m.off_aim(Vector3(0, 0, -1), Vector3(0, 0, -1).rotated(Vector3.UP, 0.3))
	_check(absf(oa.x - 0.3) < 1e-4 and oa.y < 1e-4, "off_aim: across")

	for n in m.own_mi.values():
		n.queue_free()
	for n in v.live_fx.values():
		n.queue_free()
	fp.free()
	hud.free()
	v.camera.queue_free()
	v.world.queue_free()
	v.free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)


func mi_parent_ok() -> bool:
	var mi = m.own_mi.get(side)
	return mi != null and mi.visible and mi.get_parent() == v.camera

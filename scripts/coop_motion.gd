extends RefCounted
# The co-op guest's shots between two views of the host (his window only; made by viewer.gd _coop_motion). The shots
# in flight (class 5: the game's balls, missiles, grenades, tracers...) and the game's beams (6/28: a laser or ion
# bolt's line) were placed as each view came and stood until the next: measured 01/12/2026 on the hidden co-op rig,
# a beam stood still on 70-78 % of his frames on one PC and 87-89 % online, then jumped 5 to 8 times its mean step.
# Here each one goes from where it is drawn to its place in the new view over the time his camera takes to reach
# that view (viewer.gd _cam_target: the game's clock with a stamping host, else the views' mean gap): never past
# where the host's game has it, and always in step with his view. A shot new in a view is drawn as far from his
# camera as the game has it, then left in the world as his camera gets to that view (it came with the view his
# camera eases to). His own gun's beam (coop_gun_flash.py: the stretch from his gun the game never draws for him)
# stays on his gun as his view moves and turns. Only their pictures: what the host sends stays the truth.
# (WIP 75a16bf led them on past their place instead: its beams overshot by up to 2 units.) TN_COOP_SHOT_EASE=0: off.
# 12/12/2026 ("he jumps and fires his laser: the laser is broken"): the gun piece's far end stayed at the chain's place
# in the world while the chain itself, new in the view, was drawn shifted with his camera (from + lag, eased back):
# with his camera moving up or down the two came apart near his gun. That end now follows the chain's near end as it
# is drawn (_guns). And while he watches the host, a beam of the host's gun drawn on its own (viewer.gd _beam_flashes,
# _beam_follow) keeps its gun end on the eased camera too. TN_COOP_BEAM_FOLLOW=0: neither (as before).

const KINDS := [0, 6, 7, 8, 9, 12, 13, 14]       # viewer.gd _live_fx kinds: shots in flight and the game's beams
const JUMP := 6.0                                 # units: further between two views, a new shot in the same slot

var v: Node                                       # the viewer
var on := OS.get_environment("TN_COOP_SHOT_EASE") != "0"
var follow := OS.get_environment("TN_COOP_BEAM_FOLLOW") != "0"
var st := {}                                      # live_fx index -> [kind, from, to, t0, due, beam colour, on its way]
var guns := {}                                    # live_fx index of his gun's beam -> [its gun end in the view's
												  # camera frame, its far end, colour]
var gap := 25.0                                   # ms between two views that moved a shot (eased)
var last_t := -1.0


# where index idx is drawn now (fx_lights.gd: the light flying with it), else p
func drawn(idx: int, p: Vector3) -> Vector3:
	var s = st.get(idx)
	if s == null or int(s[0]) == 13:
		return p
	return _at(s, v._now_ease())


func _at(s: Array, now: float):
	var span := maxf(float(s[4]) - float(s[3]), 1.0)
	var fl = v.get("coop_feel")                       # (one on its way goes on past its place while the next view is
	var a := clampf((now - float(s[3])) / span, 0.0, fl.amax(span) if bool(s[6]) and fl != null else 1.0)   # late)
	if int(s[0]) == 13:
		return [(s[1][0] as Vector3).lerp(s[2][0], a), (s[1][1] as Vector3).lerp(s[2][1], a)]
	return (s[1] as Vector3).lerp(s[2], a)


# a view came and its shots were placed (viewer.gd after _live_units)
func capture() -> void:
	if not on:
		st.clear()
		guns.clear()
		return
	var now: float = v._now_ease()
	var due: float = float(v.state_due) if v.smooth_clock and float(v.state_due) > now else now + gap
	var lag: Vector3 = v.camera.position - (v.cam_to[0] as Vector3)   # (his camera's way left to this view's place)
	if lag.length() > 4.0:
		lag = Vector3.ZERO
	var keep := {}
	var moved := false
	for idx in v.live_fx:
		var mi = v.live_fx[idx]
		if not is_instance_valid(mi) or not mi.visible or not mi is MeshInstance3D:
			continue
		var kind: int = mi.get_meta("kind", -1)
		if not kind in KINDS:
			continue
		if kind == 13 and int(idx) < 0:
			continue                                    # (his gun's beam: gun_beam)
		var to
		if kind == 13:
			var b = v.beams.get(idx)
			if b == null:
				continue
			to = [b[0], b[1]]
		else:
			to = mi.position
		var was = st.get(idx)
		if was != null and int(was[0]) == kind and _same(was[2], to, kind):
			keep[idx] = was                             # (the same place again: its easing goes on)
			continue
		var from
		var on_way := false
		if was != null and int(was[0]) == kind and _near(was[2], to, kind):
			from = _at(was, now)                        # on from where it is drawn
			on_way = true
			moved = true
		elif kind == 13:
			from = [(to[0] as Vector3) + lag, (to[1] as Vector3) + lag]   # (new: with his camera, then left there)
		else:
			from = (to as Vector3) + lag
		keep[idx] = [kind, from, to, now, due, int(v.beams[idx][2]) if kind == 13 else 0, on_way]
	st = keep
	if moved:
		if last_t >= 0.0 and now - last_t > 0.0:
			gap = lerpf(gap, clampf(now - last_t, 8.0, 100.0), 0.15)
		last_t = now
	frame()


static func _near(a, b, kind: int) -> bool:
	if kind == 13:
		return (a[0] as Vector3).distance_to(b[0]) < JUMP and (a[1] as Vector3).distance_to(b[1]) < JUMP
	return (a as Vector3).distance_to(b) < JUMP


static func _same(a, b, kind: int) -> bool:
	if kind == 13:
		return (a[0] as Vector3).is_equal_approx(b[0]) and (a[1] as Vector3).is_equal_approx(b[1])
	return (a as Vector3).is_equal_approx(b)


# every frame: each one where its easing has it
func frame() -> void:
	if not on:
		return
	var now: float = v._now_ease()
	for idx in st:
		var mi = v.live_fx.get(idx)
		if not is_instance_valid(mi) or not mi.visible:
			continue
		var s: Array = st[idx]
		var p = _at(s, now)
		if int(s[0]) == 13:
			v._live_beam(idx, [p[0], p[1], s[5]])
		else:
			mi.position = p
	_guns()


# his gun's beam drawn (viewer.gd _beam_flashes): its gun end kept on his gun as his view goes on
func gun_beam(idx: int, b: Array) -> void:
	if not on:
		return
	guns[idx] = [_view_xf().affine_inverse() * (b[0] as Vector3), b[1], b[2], v.live_seen]   # (its index: this view's)


func _view_xf() -> Transform3D:                   # the camera of the view his gun came with (no free look)
	var fl = v.get("coop_feel")
	var yp := Vector2(float(v.cam_to[1]), float(v.cam_to[2]))
	if fl != null and fl.own:
		yp = fl.base                                   # (the view's own turn: his window's runs ahead of it)
	return Transform3D(Basis.from_euler(Vector3(yp.y, yp.x, 0.0)), v.cam_to[0])


func _guns() -> void:
	if guns.is_empty():
		return
	var cam := Transform3D(Basis.from_euler(Vector3(float(v.pitch), float(v.yaw), 0.0)), v.camera.position)
	var now: float = v._now_ease()
	for idx in guns.keys():
		var mi = v.live_fx.get(idx)
		var g: Array = guns[idx]
		if not is_instance_valid(mi) or not mi.visible or int(g[3]) != int(v.live_seen):
			guns.erase(idx)                             # (gone, or its index another beam's since a newer view)
			continue
		var far: Vector3 = g[1]
		if follow:                                      # (the chain it joins, where that is drawn now)
			for s in st.values():
				if int(s[0]) != 13:
					continue
				var end := 0 if (s[2][0] as Vector3).is_equal_approx(far) else (1 if (s[2][1] as Vector3).is_equal_approx(far) else -1)
				if end >= 0:
					far = _at(s, now)[end]
					break
		v._live_beam(idx, [cam * (g[0] as Vector3), far, g[2]])

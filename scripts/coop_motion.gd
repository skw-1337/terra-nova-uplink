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
# 13/12/2026 ("the laser's aim is a bit odd in the air when I watch him"): a beam new in a view was drawn shifted by
# HIS camera's way left (lag), right for a shot from the eye he sees through, not for the host's suit seen from his own
# suit: that suit is drawn eased too, 60 to 100 ms behind its place, and its laser left its gun by its speed x that
# (in the air, up to a unit or more). And a beam drawn once after it went (viewer.gd _beam_flashes, 'BEAX' online:
# up to 250 ms old) stood where the game had it while the camera was still behind that picture, or was pinned on the
# eye of the newest view. Now a new beam that starts at a gun is drawn from the picture it was fired in: the view
# whose eye is at its near end (GUN_NEAR; his window keeps the last HIST views), or the eased suit whose place in one
# of those views is (SUIT_UP, SUIT_NEAR), shifted by how far that eye or suit is drawn from there now, and left in the
# world by that picture's time; a picture the view is already past: none (where the game had it, or his camera's lag
# as before). The pieces end to end with it go with it, also a game entity taken again for a new piece at a gun.
# TN_COOP_BEAM_ANCHOR=0: as before.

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
var anchor := OS.get_environment("TN_COOP_BEAM_ANCHOR") != "0"
const HIST := 24                                  # views kept (40 a second online: 0.6 s; 'BEAX' is 250 ms at most)
const GUN_NEAR := 0.2                             # units: a beam's near end this near a view's eye (the gun: 0.13)
const SUIT_UP := 0.5                              # units: a suit's gun above its place
const SUIT_NEAR := 0.5                            # ... and a beam's near end this near it
const SUIT_LOOK := 9.0                            # units: suits looked at around a beam (its place now)
const SUIT_SEEN := 60.0                           # units: eased units kept, around his camera
var eyes := []                                    # the last views: [eye, when the camera is there]
var suits := {}                                   # eased unit's id -> [node, [[its place, due] of the last views]]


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
	if anchor:
		_hist(due)
	var keep := {}
	var moved := false
	var fresh := []                                   # (anchor) beams new in this view: [index, ends, colour]
	for idx in v.live_fx:
		var mi = v.live_fx[idx]
		if not is_instance_valid(mi) or not mi.visible or not mi is MeshInstance3D:
			continue
		var kind: int = mi.get_meta("kind", -1)
		if not kind in KINDS:
			continue
		var to
		var col := 0
		if kind == 13 and int(idx) < 0:
			# (his gun's beam: gun_beam; a beam drawn once after it went: from its picture, with anchor)
			if not anchor or (guns.has(idx) and int(guns[idx][3]) == int(v.live_seen)) or -1 - int(idx) >= v.beam_flash.size():
				continue
			var fb: Array = v.beam_flash[-1 - int(idx)][1]
			to = [fb[0], fb[1]]
			var fw = st.get(idx)
			if fw != null and int(fw[0]) == 13 and _same(fw[2], to, 13):
				keep[idx] = fw
			else:
				fresh.append([idx, to, int(fb[2])])
			continue
		if kind == 13:
			var b = v.beams.get(idx)
			if b == null:
				continue
			to = [b[0], b[1]]
			col = int(b[2])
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
			if kind == 13 and anchor:
				fresh.append([idx, to, col, from])      # (the game's entity taken again for a new piece at a gun: from
				continue                                # its picture too, _anchor_fresh; else on its way, as before)
		elif kind == 13:
			if anchor:
				fresh.append([idx, to, col])
				continue
			from = [(to[0] as Vector3) + lag, (to[1] as Vector3) + lag]   # (new: with his camera, then left there)
		else:
			from = (to as Vector3) + lag
		keep[idx] = [kind, from, to, now, due, col, on_way]
	if not fresh.is_empty():
		_anchor_fresh(fresh, keep, lag, due, now)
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


# (anchor) this view's eye and the eased suits' places, kept HIST views
func _hist(due: float) -> void:
	eyes.push_front([v.cam_to[0], due])
	if eyes.size() > HIST:
		eyes.pop_back()
	var seen := {}
	for node in v.smooth_nodes:
		if not is_instance_valid(node) or not node.has_meta("sm"):
			continue
		if node.position.distance_to(v.camera.position) > SUIT_SEEN:
			continue
		var sm: Array = node.get_meta("sm")
		var id: int = node.get_instance_id()
		seen[id] = true
		var s = suits.get(id)
		if s == null:
			s = [node, []]
			suits[id] = s
		var h: Array = s[1]
		if not h.is_empty() and (h[0][0] as Vector3).is_equal_approx(sm[1][0]):
			h[0][1] = due                               # (still there in this picture)
		else:
			h.push_front([sm[1][0], due])
			if h.size() > HIST:
				h.pop_back()
	for id in suits.keys():
		if not seen.has(id):
			suits.erase(id)


# (anchor) the beams new in this view: from the picture of the gun they start at, else as before
func _anchor_fresh(fresh: Array, keep: Dictionary, lag: Vector3, due: float, now: float) -> void:
	var refs := {}                                    # fresh's index -> [shift, when it is left in the world]
	for i in fresh.size():
		var r = _match(fresh[i][1], now)
		if r != null:
			refs[i] = r
	if not refs.is_empty():
		for _pass in 4:                               # (the pieces end to end with it: the same shot's line)
			var grew := false
			for i in fresh.size():
				if refs.has(i):
					continue
				for j in refs.keys():
					if _touch(fresh[i][1], fresh[j][1]):
						refs[i] = refs[j]
						grew = true
						break
			if not grew:
				break
	for i in fresh.size():
		var f: Array = fresh[i]
		var to: Array = f[1]
		var off := lag
		var d := due
		var r = refs.get(i)
		if r == null:
			if f.size() > 3:
				keep[f[0]] = [13, f[3], to, now, due, f[2], true]   # (on its way from where it is drawn)
				continue
			if int(f[0]) < 0:
				continue                                # (one drawn after it went, at no gun: where the game had it)
		else:
			off = r[0]
			d = r[1]
		keep[f[0]] = [13, [(to[0] as Vector3) + off, (to[1] as Vector3) + off], to, now, d, f[2], false]


# the gun a beam starts at: [how far its eye or suit is drawn from that picture's place now, that picture's due]
# Its first end only, the game's start: in the hidden tests the host's gun piece never had its gun at the other end
# (0 of about 40,000 drawn, 13/12/2026). Either end, an enemy's laser that hit the host or a squadmate in his middle
# (0.15 from the gun height) was taken as his own and drawn by how far his suit is drawn behind: its shooter's end
# off its gun, 1.2 units at 20 units/s (live/test_beam_foe.gd)
func _match(to: Array, now: float):
	var p0: Vector3 = to[0]
	var best = null
	var bd := GUN_NEAR
	for e in eyes:                                    # (the newest first; a picture the view is past: none of it)
		if float(e[1]) <= now:
			break
		var dd := p0.distance_to(e[0])
		if dd < bd:
			bd = dd
			best = [v.camera.position - (e[0] as Vector3), float(e[1])]
	if best == null:
		bd = SUIT_NEAR
		var up := Vector3(0.0, SUIT_UP, 0.0)
		for s in suits.values():
			var node = s[0]
			var h: Array = s[1]
			if not is_instance_valid(node) or h.is_empty() or (h[0][0] as Vector3).distance_to(p0) > SUIT_LOOK:
				continue
			for x in h:
				if float(x[1]) <= now:
					break
				var g: Vector3 = (x[0] as Vector3) + up
				var dd := p0.distance_to(g)
				if dd < bd:
					bd = dd
					best = [(node as Node3D).position - (x[0] as Vector3), float(x[1])]
	if best != null and (best[0] as Vector3).length() > 4.0:
		best[0] = Vector3.ZERO
	return best


static func _touch(a: Array, b: Array) -> bool:
	return (a[0] as Vector3).is_equal_approx(b[0]) or (a[0] as Vector3).is_equal_approx(b[1]) \
			or (a[1] as Vector3).is_equal_approx(b[0]) or (a[1] as Vector3).is_equal_approx(b[1])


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
# 13/12/2026 ("he jumps and fires: the laser is broken"): that gun end was the piece's world point seen from the view
# it came with. The piece's gun is where his gun was when the cave fired (coop_gun_flash.py), and the view is the
# game's state of when the bridge read the beams, a picture or more later: his eye had gone on by his speed x that (in
# a jump 3-5 units a second up, 0.1 to 0.3 unit), and the gun end, kept in that view's frame 0.04 in front of his eye,
# was pinned that far below (or behind) his gun: off his screen, the beam coming up from under it. His own gun piece
# (side: 1 or 2, coop_gun_flash.py GUN_ID + side) now starts at his gun in his camera's frame, where the game's
# player beam starts (0.04 forward, 0.12 aside, 0.01 up: coop_gun_flash.py, measured 18/11/2026); its far end is the
# chain's as drawn (_guns). GUN_ID + 1 is to the game's (sin h, -cos h) side: his left in this view (yaw = atan2(-cos h,
# -sin h), viewer.gd: the camera's right is the game's (-sin h, cos h)). TN_COOP_GUN_PIN=0: as before.
const GUN_AT := Vector3(0.12, 0.01, -0.04)        # his gun in his camera's frame (x: to his right, for side 2)
var gun_pin := OS.get_environment("TN_COOP_GUN_PIN") != "0"


func gun_beam(idx: int, b: Array, side := 0) -> void:
	if not on:
		return
	var g0: Vector3 = _view_xf().affine_inverse() * (b[0] as Vector3)
	if gun_pin and (side == 1 or side == 2):
		g0 = Vector3(GUN_AT.x * (-1.0 if side == 1 else 1.0), GUN_AT.y, GUN_AT.z)
	guns[idx] = [g0, b[1], b[2], v.live_seen]   # (its index: this view's)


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

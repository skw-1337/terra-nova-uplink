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
	_own_frame()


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


# His own shot's flash (14/12/2026, his top complaint after the 13/12 game: "the laser does not fire straight and is
# not smooth"). The host's log of that game: his shots went at the laser's full pace (up to 8 hits a second, 284 hits,
# 237 on the unit he had locked): what the game does was right, what his window drew was not. The flash at his gun
# was the gun piece (coop_gun_flash.py) from his gun, pinned in his camera of now (gun_beam), to the near end of the
# game's first chain of that shot, left in the world where the cave fired it: his window turns with his mouse at once
# (coop_feel.gd) while the game fired along his suit's heading of a round trip and a picture before (60 to 100 ms
# online), and that chain is only 1 to 2 units ahead of his eye. Turning at 180 degrees a second, 18 degrees: the
# chain's start half a unit aside in his view, the piece from his gun bent across the screen to it, then the chain
# going off on another line ("not straight"). And the piece stood until the next view came (10 to 60 ms, as the views
# came), not one picture of the game each time ("not smooth").
# Now, for his own suit's shots only (the bridge's gun piece GUN_ID + side tells one, his window draws nothing of it
# in the world): one straight line drawn every frame in his camera, from his gun (GUN_AT, the game's player beam)
# towards what his crosshair is on (coop_fire_pick.gd: the same point his shot is aimed at, coop_aim.py), as long as
# the game's first chain of that shot, for OWN_MS whatever his views do; the game's pieces of that first chain (the
# ones end to end with the gun piece) are not drawn, the flash stands for them. The rest of his bolt's trail, the
# impacts and the hits stay the game's, where the game has them. TN_COOP_OWN_BEAM=0: as before (gun_beam).
# 14/12/2026, review: (1) with a unit locked within LOCK_KEEP of his view the bridge aims every shot at it, not along
# his crosshair (coop_guest.py step: aim = target_pos(lock)): the flash goes there too, the lock as drawn here (its
# node, coop_hud.gd _draw_lock), else along his crosshair. (2) Only the game's pieces within the flash's length are not
# drawn, and only while the flash is: a longer chain, or a piece that outlives the flash, is drawn as the game has it.
# (3) His gun and his crosshair in his suit's frame (yaw, pitch and the look down past the game's limit, as
# coop_fire_pick.gd line() and _guns): free look turns his camera, not his gun nor where his shot goes. (4) Only the
# pieces near his gun are looked at for the chain (a fight's hundreds of beams are not).
# 14/12/2026, second review: (5) only in his own eye's view (coop_fire_pick.gd eye_view: not through his drone, not in
# the photo mode); else the gun piece as before. (6) Whether his shot went at his lock is the bridge's decision, taken
# with his suit's heading of then: near LOCK_KEEP's edge his window, turned on since, could take the other one. The
# game's first chain of that shot tells it (it lies along the line the bridge aimed): within LOCK_MATCH of the line to
# his lock, his lock; else along his crosshair; no chain: his window's LOCK_KEEP as above. (7) The game's pieces his
# flash stands for stay hidden after the flash while their entity is the same piece (the next view replaces them), up
# to OWN_HOLD: drawn again at the flash's end, they came back from where the cave fired, bent off his line, until that
# view. (8) Pieces end to end within CHAIN_TOL, not only exactly.
const OWN_MS := 30                                # ms his shot's flash is drawn (the game: one picture; at least a frame)
const OWN_HOLD := 150                             # ms the game's pieces it stands for stay hidden, the same pieces
const LOCK_MATCH := deg_to_rad(10.0)              # his first chain this near the line to his lock: aimed at it
const LOCK_SLACK := 0.5                           # units: ... plus atan(this / its distance) (third review: up close,
												  # LOCK_UP and the drawn node's lag alone are about 10 degrees)
const CHAIN_TOL := 0.02                           # units: two pieces' ends this near: end to end
const CoopFirePick := preload("res://scripts/coop_fire_pick.gd")
const OWN_LEN := Vector2(0.6, 6.0)                # units: its length (the game's first chain from his gun), least, most
const OWN_FRESH := 150                            # ms: his crosshair's distance (coop_fire_pick.gd) taken this fresh
const OWN_FAR := 150.0                            # ... else this far (coop_fire_pick.gd REACH)
const OWN_NEAR := 1.0                             # units: a piece looked at for the chain within OWN_LEN.y + this
const LOCK_KEEP := deg_to_rad(30.0)               # the bridge's: his lock aimed at within this much of his view across
const LOCK_KEEP_V := deg_to_rad(60.0)             # ... and up or down (coop_guest.py LOCK_KEEP, LOCK_KEEP_V)
const LOCK_UP := 0.35                             # its middle: this above its node (coop_guest.py target_pos, classes 1-3)
var own_on := OS.get_environment("TN_COOP_OWN_BEAM") != "0"
var owns := {}                                    # side (1, 2) -> [length, colour, msec born, frames drawn, at his lock:
												  # 1 yes, 0 no, -1 not known (his window's LOCK_KEEP)]
var own_mi := {}                                  # side -> its ribbon (a child of the camera)
var own_hide := {}                                # 6/28 entity -> [its two ends, msec until, side, msec born]: not drawn
var own_hide_pieces := []                         # [its two ends, msec until, side, msec born]: a missed one ('BEAX')


# his own shot's flash drawn by this file: while he drives his own suit (not watching the host)
func own_ready() -> bool:
	if not on or not own_on:
		return false
	var h = v.get("coop_hud_node")
	return h != null and is_instance_valid(h) and CoopFirePick.eye_view(v, h)


# the pieces end to end with near (transitively, within CHAIN_TOL): their indexes in pool ([[a, b], ...]); each once
static func chain(near: Vector3, pool: Array) -> Array:
	var got := {}
	var todo: Array = [near]
	while not todo.is_empty():
		var e: Vector3 = todo.pop_back()
		for i in pool.size():
			if got.has(i):
				continue
			if (pool[i][0] as Vector3).distance_to(e) <= CHAIN_TOL:
				got[i] = true
				todo.append(pool[i][1])
			elif (pool[i][1] as Vector3).distance_to(e) <= CHAIN_TOL:
				got[i] = true
				todo.append(pool[i][0])
	return got.keys()


# his flash: from his gun g towards aim (both in the same frame), length long
static func own_ends(g: Vector3, aim: Vector3, length: float) -> Array:
	var d := aim - g
	if d.length() < 1e-4:
		d = Vector3(0.0, 0.0, -1.0)
	return [g, g + d.normalized() * length]


# his gun in his suit's frame, side 1 (the game's (sin h, -cos h): his left) or 2 (his right)
static func own_gun(side: int) -> Vector3:
	return Vector3(GUN_AT.x * (-1.0 if side == 1 else 1.0), GUN_AT.y, GUN_AT.z)


# the angles (across, up or down) between the line dir and the direction d, as the bridge's off_aim
static func off_aim(dir: Vector3, d: Vector3) -> Vector2:
	var side := absf(Vector2(d.x, d.z).angle_to(Vector2(dir.x, dir.z)))
	var up := absf(atan2(d.y, Vector2(d.x, d.z).length()) - atan2(dir.y, Vector2(dir.x, dir.z).length()))
	return Vector2(side, up)


# his suit's frame (the world): at his eye, turned by his view and his look down, not by free look (look_off)
func _own_body() -> Transform3D:
	var ld = v.get("look_dn")
	var ex: float = float(ld.extra) if ld != null and is_instance_valid(ld) else 0.0
	return Transform3D(Basis.from_euler(Vector3(float(v.pitch) + ex, float(v.yaw), 0.0)), v.camera.global_position)


# a gun piece of his shot came (viewer.gd _beam_flashes, b: [his gun, the chain's near end, colour], the world): his
# flash from it, the game's first chain of that shot hidden as far as the flash goes. False: not taken (as before)
func own_shot(b: Array, side: int) -> bool:
	if not own_ready() or (side != 1 and side != 2):
		return false
	var now: int = v._ticks()
	var gun: Vector3 = b[0]
	var reach := OWN_LEN.y + OWN_NEAR
	var pool := []
	var keys := []
	for idx in v.beams:
		if int(idx) >= 0 and int(idx) < int(v.GUN_FLASH_ID):
			var a: Vector3 = v.beams[idx][0]
			var c: Vector3 = v.beams[idx][1]
			if minf(gun.distance_to(a), gun.distance_to(c)) <= reach:
				pool.append([a, c])
				keys.append(idx)
	var nb: int = pool.size()
	for f in v.beam_flash:                            # (the ones that came and went since his last view, not drawn yet)
		if int(f[0]) >= int(v.BEAM_MISSED_ID) and not bool(f[3]):
			var a: Vector3 = f[1][0]
			var c: Vector3 = f[1][1]
			if minf(gun.distance_to(a), gun.distance_to(c)) <= reach:
				pool.append([a, c])
				keys.append(null)
	var got := chain(b[1], pool)
	var far := gun.distance_to(b[1])
	var tip: Vector3 = b[1]                          # (the chain's end furthest from its near end: the line aimed)
	for i in got:
		far = maxf(far, maxf(gun.distance_to(pool[i][0]), gun.distance_to(pool[i][1])))
		for p in pool[i]:
			if (p as Vector3).distance_to(b[1]) > tip.distance_to(b[1]):
				tip = p
	var at_lock := -1
	var lk = _lock_at()
	if lk != null and tip.distance_to(b[1]) > 0.2:
		var to_lk: Vector3 = (lk as Vector3) - (b[1] as Vector3)
		var tol := LOCK_MATCH + atan(LOCK_SLACK / maxf(to_lk.length(), 0.01))
		at_lock = 1 if (tip - (b[1] as Vector3)).angle_to(to_lk) < tol else 0
	var length := clampf(far, OWN_LEN.x, OWN_LEN.y)
	for i in got:
		var p: Array = pool[i]
		if maxf(gun.distance_to(p[0]), gun.distance_to(p[1])) > length + 0.01:
			continue                                  # (past the flash's end: the game's, drawn)
		var h := [p[0], p[1], now + OWN_HOLD, side, now]
		if int(i) < nb:
			own_hide[keys[i]] = h
		else:
			own_hide_pieces.append(h)
	owns[side] = [length, int(b[2]), now, 0, at_lock]
	return true


# a hidden piece still stood for: within OWN_HOLD of its flash (own_hidden: while the same piece), or that flash not
# drawn yet (at least a frame)
func _own_hiding(h: Array, now: int) -> bool:
	if now < int(h[2]):
		return true
	var o = owns.get(int(h[3]))
	return o != null and int(o[2]) == int(h[4])


# not his own eye's view any more (his drone's VIEW, the photo mode: own_ready false, his flash not drawn there): the
# game's pieces it stood for drawn again at once, not OWN_HOLD later (third review)
func _own_unhide() -> bool:
	if own_ready():
		return false
	own_hide.clear()
	own_hide_pieces.clear()
	return true


# a 6/28 of the game his flash stands for (viewer.gd _live_beam): not drawn
func own_hidden(idx: int) -> bool:
	var h = own_hide.get(idx)
	if h == null or _own_unhide():
		return false
	var cur = v.beams.get(idx)
	if not _own_hiding(h, v._ticks()) or cur == null or not (cur[0] as Vector3).is_equal_approx(h[0]) \
			or not (cur[1] as Vector3).is_equal_approx(h[1]):
		own_hide.erase(idx)                          # (over, or the entity another piece now)
		return false
	return true


# a missed one ('BEAX', viewer.gd _beam_flashes) his flash stands for: not drawn
func own_hidden_piece(b: Array) -> bool:
	if own_hide_pieces.is_empty() or _own_unhide():
		return false
	var now: int = v._ticks()
	for h in own_hide_pieces:
		if _own_hiding(h, now) and (b[0] as Vector3).is_equal_approx(h[0]) and (b[1] as Vector3).is_equal_approx(h[1]):
			return true
	return false


# his lock's middle as drawn (its node, coop_hud.gd _draw_lock), null: none
func _lock_at():
	var h = v.get("coop_hud_node")
	var lk = h.get("lock") if h != null and is_instance_valid(h) else null
	if lk == null or int(lk) == 0:
		return null
	var n = h.call("_drawn", int(h.lock)) if h.has_method("_drawn") else null
	return (n as Node3D).global_position + Vector3(0.0, LOCK_UP, 0.0) if n != null else h.lock_pos


# where his shot goes (the world): his lock as drawn when the bridge aimed at it (at_lock: as his first chain says,
# -1 not known: within LOCK_KEEP of his view), else what his crosshair is on (coop_fire_pick.gd: its distance along his
# crosshair's line), else OWN_FAR along that line
func _own_aim(body: Transform3D, at_lock := -1) -> Vector3:
	var origin := body.origin
	var dir := -body.basis.z
	var h = v.get("coop_hud_node")
	var lk = _lock_at() if at_lock != 0 else null
	if lk != null:
		var off := off_aim(dir, (lk as Vector3) - origin)
		if at_lock == 1 or (off.x < LOCK_KEEP and off.y < LOCK_KEEP_V):
			return lk
	var dist := OWN_FAR
	var fp = h.get("fire_pick") if h != null and is_instance_valid(h) else null
	if fp != null and is_instance_valid(fp) and Time.get_ticks_msec() - int(fp.aim_t) < OWN_FRESH:
		dist = clampf(float(fp.aim_dist), 0.5, OWN_FAR)
	return origin + dir * dist


# every frame: his flashes, from his gun in his suit's frame, gone after OWN_MS (and a frame drawn)
func _own_frame() -> void:
	var now: int = v._ticks()
	for s in owns.keys():
		var o: Array = owns[s]
		var mi = own_mi.get(s)
		if (now - int(o[2]) >= OWN_MS and int(o[3]) >= 1) or not own_ready():
			owns.erase(s)
			if mi != null and is_instance_valid(mi):
				mi.visible = false
			continue
		if mi == null or not is_instance_valid(mi):
			mi = MeshInstance3D.new()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.mesh = ImmediateMesh.new()
			mi.layers = v.FX_LAYER
			mi.extra_cull_margin = 4.0
			v.camera.add_child(mi)
			own_mi[s] = mi
		var body := _own_body()
		var gun: Vector3 = body * own_gun(int(s))
		var e := own_ends(gun, _own_aim(body, int(o[4]) if o.size() > 4 else -1), float(o[0]))
		v._beam_ribbon(mi, [e[0], e[1], int(o[1])], v.camera.global_transform.affine_inverse())
		mi.transform = Transform3D.IDENTITY
		mi.visible = true
		o[3] = int(o[3]) + 1
	if not own_hide_pieces.is_empty():
		own_hide_pieces = own_hide_pieces.filter(func(h): return _own_hiding(h, now))

extends RefCounted
# The co-op guest's look keys and his Stop key (his window only; made by viewer.gd _guest_keys).
#
# The game's look keys turn its player's head: Look up / down (R / V, numpad 8 / 2), Look left / right (Q / E, numpad
# 4 / 6: the head goes aside and springs back when the key is let go) and Centre view (numpad 5; F is the freelook's).
# The head the game turns is the host's (one heading and one pitch for the whole game, 0x441355 / 0x441357): sent to
# the host as keys they would turn HIS view. So they stay in this window and act on the guest's own view:
#  - up / down: his pitch, through the same counts as his mouse (viewer.gd play_dy -> 'M', coop_feel.gd turns his
#    view at once and the host's bridge takes them as his look), at the game's rate (5 of its 65536 a millisecond,
#    times a ramp from 0.44 up to 1.25 by 0.0015 a millisecond held: 12 to 34 degrees a second) and to the game's
#    limit for these keys, 45 degrees up or down (his mouse goes a little further, as before);
#  - centre: his pitch back towards level at 5 of 65536 a millisecond while held, and his head back to the front;
#  - left / right: his head (viewer.gd look_off, the offset his Alt / middle button look uses: the suit does not
#    turn) towards 45 degrees aside at 10 of 65536 a millisecond, back the same way once let go.
# What the game's code says of them was read in Freefall (control pass 0x2C9180), not measured in the game.
# TN_COOP_LOOK_KEYS=0: off, the keys go to the host's bridge as before (which drops them).
#
# His Stop key (the game's 0x1F: forward at half speed) goes to the bridge as STOP, a code of its own: on the wire
# 0x1F has always been his Back (viewer.gd GUEST_KEYS; live/coop_guest.py STOP_KEY). TN_COOP_STOP=0: as before.
#
# His turn and sidestep keys, left where the game has them (A / D turn, Z / C step aside): they do what his Controls
# page says, as they already did once he had moved them (viewer.gd _play_scancode: the turns turn his view as his
# mouse does, the steps go to the bridge as its own step keys). Before, A / D went as they were, the bridge's steps,
# and Z / C did nothing. TN_COOP_STEP_KEYS=0: as before.

const STOP := 0x5F
const UP := 1
const DOWN := 2
const LEFT := 3
const RIGHT := 4
const CENTRE := 5
const CMDS := {0x13: UP, 0x48: UP, 0x2F: DOWN, 0x50: DOWN, 0x10: LEFT, 0x4B: LEFT, 0x12: RIGHT, 0x4D: RIGHT,
		0x21: CENTRE, 0x4C: CENTRE}
const RATE := 5.0 / 65536.0 * TAU * 1000.0         # rad a second (27.5 degrees)
const RAMP_FROM := 0.44
const RAMP_UP := 1.5                               # a second held
const RAMP_TO := 1.25
const LIMIT := PI / 4.0                            # the game's 0x2000
const HEAD_RATE := 10.0 / 65536.0 * TAU * 1000.0   # rad a second (55 degrees)

var v: Node                                        # the viewer
var on := OS.get_environment("TN_COOP_LOOK_KEYS") != "0"
var stop_on := OS.get_environment("TN_COOP_STOP") != "0"
var steps_on := OS.get_environment("TN_COOP_STEP_KEYS") != "0"
var held := {}                                     # the game's key (his command) -> what it does
var ramp := RAMP_FROM
var head_mine := false                             # his head is aside by these keys: brought back here


# a move key he did not change, as his command for the bridge: Stop its own code, Back the wire's 0x1F
func plain(sc: int) -> int:
	if not stop_on:
		return sc
	return STOP if sc == 0x1F else 0x1F if sc == 0x2D else sc


# a turn or sidestep key he did not change (the game's A / D, Z / C): true = taken as its command, as a moved key is
func as_command(sc: int) -> bool:
	return steps_on and sc in [0x1E, 0x20, 0x2C, 0x2E]


# his command for the bridge when the game's is Stop (a key he moved there)
func stop() -> int:
	return STOP if stop_on else 0


# his key (the game's scancode of its command): true when it is one of the look keys, kept in his window
func key(sc: int, pressed: bool) -> bool:
	if not on or not CMDS.has(sc):
		return false
	if pressed:
		held[sc] = CMDS[sc]
	else:
		held.erase(sc)
	return true


func release() -> void:
	held.clear()


func head_busy() -> bool:
	return head_mine


func _holds(what: int) -> bool:
	return held.values().has(what)


# each frame of his window, before his look is sent
func tick(delta: float) -> void:
	if not on or v == null or delta <= 0.0:
		return
	var k: float = v.coop_feel.k.y if v.coop_feel != null and v.coop_feel.stamped else 0.003   # rad a count (the bridge's)
	var dir := (1 if _holds(DOWN) else 0) - (1 if _holds(UP) else 0)        # (counts down, as his mouse's)
	var ang := 0.0
	if dir != 0:
		ramp = minf(ramp + RAMP_UP * delta, RAMP_TO)
		ang = RATE * ramp * delta
		ang = minf(ang, maxf(0.0, LIMIT + v.pitch if dir > 0 else LIMIT - v.pitch))
	else:
		ramp = RAMP_FROM
		if _holds(CENTRE) and v.pitch != 0.0:
			dir = 1 if v.pitch > 0.0 else -1
			ang = minf(RATE * delta, absf(v.pitch))
	if ang > 0.0:
		var counts := dir * ang / k
		if dir < 0 and v.look_dn != null:
			counts = v.look_dn.take(counts)                # (his view past the game's limit comes back first)
		v.play_dy += counts
	var free: bool = v.free_look or Input.is_physical_key_pressed(KEY_ALT)
	var side := (1 if _holds(LEFT) else 0) - (1 if _holds(RIGHT) else 0)
	if free:
		head_mine = false                                  # (his Alt / middle button look has it)
	elif side != 0 and not _holds(CENTRE):
		head_mine = true
		v.look_off = v.look_off.move_toward(Vector2(side * LIMIT, 0.0), HEAD_RATE * delta)
	elif head_mine:
		v.look_off = v.look_off.move_toward(Vector2.ZERO, HEAD_RATE * delta)
		head_mine = v.look_off != Vector2.ZERO
	else:
		return
	if not v.photo_on:
		v.camera.rotation = Vector3(v.pitch + v.look_off.y + (v.look_dn.extra if v.look_dn != null else 0.0),
				v.yaw + v.look_off.x, 0)

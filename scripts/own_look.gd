extends RefCounted
# The player's own look at once (the host's and the solo player's window; the co-op guest has coop_feel.gd).
# Measured on 05/12/2026 in his set-up: the game draws 65 to 72 pictures a second and his view turned only with them,
# by steps 14 to 24 ms apart on a screen of 240 pictures a second, 12.7 ms after his mouse (median). His mouse's
# turn is not the game's to work out: the bridge writes it into the game ('M'). So:
#  - each 'M' carries his moves' totals so far (look_sent); the bridge takes a lost move with the next one;
#  - while his mouse moves, each view is the game's heading and pitch as they are at that instant, stamped with the
#    totals the bridge had taken ('HLK1': totals, radians a count across and up / down, the pitch's limits);
#  - his view is that view turned by the moves he has sent since: drawn at once, at his window's own rate, and never
#    ahead of what the game will have (the same counts, the same limits).
# With the mouse still the views are the game's own pictures, as ever. No stamp (an older bridge, the drone's view,
# the death camera, TN_OWN_LOOK=0): the view as the game sends it. What the game says stays the truth.
const FAR := 20000                 # counts: totals further apart than this are not the same count (a new bridge)

var v: Node                        # the viewer
var on := OS.get_environment("TN_OWN_LOOK") != "0"
var tot := Vector2i(randi() & 0x3FFFFFFF, randi() & 0x3FFFFFFF)   # his moves' totals (int32, as in each 'M'); from anywhere:
                                   # a window that comes back to a bridge that stayed is not taken for the same count
var ack := Vector2i.ZERO           # ... as the last view had them
var own := false                   # the last view was stamped: his look is turned here
var base := Vector2.ZERO           # the last view's (yaw, pitch), as the viewer has them
var k := Vector2(12.0 / 65536.0 * TAU, 8.0 / 65536.0 * TAU)
var lim := Vector2(-PI / 2.0, PI / 2.0)


static func _wrap32(x: int) -> int:
	return ((x + 0x80000000) & 0xFFFFFFFF) - 0x80000000


# his 'M' (5 bytes) with his totals: 'M' dx dy (i16) totals (2 i32)
func look_sent(b: PackedByteArray, dx: int, dy: int) -> PackedByteArray:
	tot = Vector2i(_wrap32(tot.x + dx), _wrap32(tot.y + dy))
	if not on:
		return b
	b.resize(13)
	b.encode_s32(5, tot.x)
	b.encode_s32(9, tot.y)
	return b


# a view came (yaw, pitch: as the viewer reads them from it)
func view_in(pk: PackedByteArray, yaw: float, pitch: float) -> void:
	var n := pk.size()
	own = false
	if not on or n < 60 or pk.slice(n - 28, n - 24).get_string_from_ascii() != "HLK1":
		return
	ack = Vector2i(pk.decode_s32(n - 24), pk.decode_s32(n - 20))
	var kk := Vector2(pk.decode_float(n - 16), pk.decode_float(n - 12))
	var ll := Vector2(pk.decode_float(n - 8), pk.decode_float(n - 4))
	if not (kk.is_finite() and ll.is_finite()) or kk.x <= 0.0 or kk.y <= 0.0 or kk.x > 0.01 or kk.y > 0.01 or ll.x > ll.y:
		return
	k = kk
	lim = ll
	base = Vector2(yaw, pitch)
	own = true


func predicted() -> Vector2:
	var d := Vector2i(_wrap32(tot.x - ack.x), _wrap32(tot.y - ack.y))
	if absi(d.x) > FAR or absi(d.y) > FAR:
		return base
	# (the game's heading up: the viewer's yaw down; a count down: the pitch down, within the game's limits)
	return Vector2(base.x - d.x * k.x, clampf(base.y - d.y * k.y, minf(lim.x, base.y), maxf(lim.y, base.y)))


# his look drawn (after each _live_smooth)
func apply() -> void:
	if not own or v.photo_on:
		return
	var p := predicted()
	v.yaw = p.x
	v.pitch = p.y
	v.camera.rotation = Vector3(v.pitch + v.look_off.y + (v.look_dn.extra if v.look_dn != null else 0.0),
			v.yaw + v.look_off.x, 0)

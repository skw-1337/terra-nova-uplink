# Online co-op, the guest's side of live/coop_fx_relay.py (his coop_net.gd): the host's 'ANM', 'BLT' and 'TXL' turned
# back into the bridge's own packets for his viewer ('ANIM': the animated effects' frames, 'BOLT': the SIR's
# lightning, 'TEXL': the ground tiles as the game holds them, its snow), which draws them as the host's window does.
# 'ANM' and 'BLT' come unreliable: an end that never came is made here (an empty packet after a moment without them).
extends RefCounted

const STEP := 4096                   # BLT: a chain's steps, 1/4096 unit (as live/coop_fx_relay.py)
const TILE := 4096
const BOLT_END := 0.3                # s with no 'BLT' after one with lines: the lightning is over
const ANIM_END := 0.6                # s with no 'ANM' after one with effects: they are over
const BOLT_MAX := 2000               # lines a 'BOLT' holds (the viewer's limit)

var tiles := {}                      # first tile -> the pair as the host sent it (8192 palette indices)
var bolt_t := -1.0                   # clock of the last 'BLT' with lines (-1: none since its end)
var anim_t := -1.0
var bolt_id := -1                    # the lightning's state drawn now, and its parts come so far (part -> lines)
var bolt_parts := {}
var bolt_seen := -100.0              # clock of the last 'BLT' taken (an id older than the last: dropped, a second at most)


func _head(tag: String, n: int) -> PackedByteArray:
	var out := tag.to_ascii_buffer()
	out.resize(6)
	out.encode_u16(4, n)
	return out


# a message from the host -> the bridge's packet for his viewer (empty: nothing for it)
func to_live(tag: String, d: PackedByteArray, clock: float) -> PackedByteArray:
	if tag == "ANM":
		return _anim(d, clock)
	if tag == "BLT":
		return _bolt(d, clock)
	if tag == "TXL":
		return _tiles(d)
	return PackedByteArray()


# the packets due now that nothing came: an empty 'BOLT' / 'ANIM' when their end was lost
func tick(clock: float) -> Array:
	var out := []
	if bolt_t >= 0.0 and clock - bolt_t > BOLT_END:
		bolt_t = -1.0
		out.append(_head("BOLT", 0))
	if anim_t >= 0.0 and clock - anim_t > ANIM_END:
		anim_t = -1.0
		out.append(_head("ANIM", 0))
	return out


# 'ANM' u16 n, n x (u16 entity, u8 frame) -> 'ANIM' u16 n, n x (i32 entity, u8 frame)
func _anim(d: PackedByteArray, clock: float) -> PackedByteArray:
	if d.size() < 5 or d.size() != 5 + 3 * d.decode_u16(3):
		return PackedByteArray()
	var n := d.decode_u16(3)
	var out := _head("ANIM", n)
	out.resize(6 + 5 * n)
	for k in n:
		out.encode_s32(6 + 5 * k, d.decode_u16(5 + 3 * k))
		out[10 + 5 * k] = d[7 + 3 * k]
	anim_t = clock if n > 0 else -1.0
	return out


# 'BLT' u8 id, u8 part, u8 parts, zlib(u16 chains, per chain u8 colour, u8 points, 3 i32 the first (16.16), 3 i16
# steps to each next) -> 'BOLT' u16 n, n x (from x, y, z, to x, y, z f32, u8 colour): the lines of every part of the
# newest state come so far (an older state's part, late: dropped)
func _bolt(d: PackedByteArray, clock: float) -> PackedByteArray:
	if d.size() < 7:
		return PackedByteArray()
	var id: int = d[3]
	if bolt_id >= 0 and id != bolt_id and (id - bolt_id) & 0xFF >= 128 and clock - bolt_seen < 1.0:
		return PackedByteArray()
	bolt_seen = clock
	var b := d.slice(6).decompress_dynamic(1 << 20, FileAccess.COMPRESSION_DEFLATE)
	if b.size() < 2:
		return PackedByteArray()
	var lines := PackedByteArray()
	var o := 2
	for _c in b.decode_u16(0):
		if o + 14 > b.size():
			return PackedByteArray()
		var col: int = b[o]
		var pts: int = b[o + 1]
		var p := Vector3i(b.decode_s32(o + 2), b.decode_s32(o + 6), b.decode_s32(o + 10))
		o += 14
		if pts < 1 or o + 6 * (pts - 1) > b.size():
			return PackedByteArray()
		for _k in pts - 1:
			var q := p + Vector3i(b.decode_s16(o), b.decode_s16(o + 2), b.decode_s16(o + 4)) * (65536 / STEP)
			o += 6
			var at := lines.size()
			lines.resize(at + 25)
			lines.encode_float(at, p.x / 65536.0)
			lines.encode_float(at + 4, p.y / 65536.0)
			lines.encode_float(at + 8, p.z / 65536.0)
			lines.encode_float(at + 12, q.x / 65536.0)
			lines.encode_float(at + 16, q.y / 65536.0)
			lines.encode_float(at + 20, q.z / 65536.0)
			lines[at + 24] = col
			p = q
	if id != bolt_id:
		bolt_id = id
		bolt_parts.clear()
	bolt_parts[int(d[4])] = lines
	var all := PackedByteArray()
	var keys := bolt_parts.keys()
	keys.sort()
	for k in keys:
		all.append_array(bolt_parts[k])
	var n := mini(all.size() / 25, BOLT_MAX)
	var out := _head("BOLT", n)
	out.append_array(all.slice(0, 25 * n))
	bolt_t = clock if n > 0 else -1.0
	return out


# 'TXL' u8 first, u8 count, u8 mode (0 whole, 1 XOR the last sent), zlib -> 'TEXL' u8 first, u8 count, zlib(tiles)
func _tiles(d: PackedByteArray) -> PackedByteArray:
	if d.size() < 7:
		return PackedByteArray()
	var first: int = d[3]
	var count: int = d[4]
	var px := d.slice(6).decompress(count * TILE, FileAccess.COMPRESSION_DEFLATE)
	if count == 0 or px.size() != count * TILE:
		return PackedByteArray()
	if d[5] == 1:
		var old: PackedByteArray = tiles.get(first, PackedByteArray())
		if old.size() != px.size():
			return PackedByteArray()                  # (a change to a pair he does not have: it comes whole after his 'R')
		var a := px.to_int64_array()
		var was := old.to_int64_array()
		for i in a.size():
			a[i] = a[i] ^ was[i]
		px = a.to_byte_array()
	tiles[first] = px
	var out := "TEXL".to_ascii_buffer()
	out.append(first)
	out.append(count)
	out.append_array(px.compress(FileAccess.COMPRESSION_DEFLATE))
	return out

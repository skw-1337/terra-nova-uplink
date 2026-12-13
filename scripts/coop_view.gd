# Online coop view (COOP_VERSION 4), the guest's side: the host's keyframes (VKF), deltas (VDL, or VDP: in parts)
# and decor messages (VDC) turned back into the viewer's full live packet (camera, 32 bytes per entity, 200 bytes per posed suit), the
# packet the local coop sends to port 47831, so viewer.gd reads it as before. Formats: live/coop_view.py (its Decoder
# is this file's twin, checked byte for byte by live/test_coop_view.py).
extends RefCounted

const POS_STEP := 1.0 / 64.0
const OX := 256.0                    # POS_ORIGIN (doubles: a Vector3 would round them to float32)
const OY := 256.0
const OZ := 0.0
const JOINT_STEP := 1.0 / 2048.0
const ACTIVE := 1
const POS_F32 := 2
const HEAD_F32 := 4
const RAW := 8
const HIT := 16                      # a decor plant hit once: active bit 1
const JOINT_F32 := 1

var decor := {}                      # index -> 32-byte entity, as in the view
var decor_seq := 0
var decor_ok := false
var kf_seq := -1
var kf_decor := -1                   # the decor seq its keyframe was made with (a delta is read with that decor only)
var kf_ents := {}
var kf_joints := {}                  # index -> 200-byte joint block, as in the view
var seen_any := false
var part_id := -1                    # VDP: the delta in parts being rebuilt
var parts := {}
# Steam's unreliable packets may come out of order, and a reliable keyframe after the deltas made against it (13/12/2026,
# read in the code, not seen in a log: nothing counted them). Before: a delta made against a keyframe not here yet was
# dropped (each view until the keyframe came, once a second at most); a part of the next delta in parts dropped the one
# being rebuilt; and a delta that came after a newer one was shown, older, which made the viewer start its easing on the
# game's clock afresh (viewer.gd _state_clock: a clock that goes back). Now the newest delta of the next keyframe waits
# for it (held(); since the review below: in place of the keyframe's view), the parts of the last PART_KEEP deltas are kept apart, and a view
# whose stamp's clock is older than the last one given (by less than STALE_MS: a mission begun again goes back further)
# is dropped. Counted (counts(), the guest's log every 10 s). TN_COOP_VIEW_ORDER=0: as before.
# Review of 13/12/2026: a late keyframe and the newer delta held for it were given one right after the other (two
# views in one frame, the keyframe's older): now the delta's view only, in place of the keyframe's (n_held). A held
# delta replaced by a newer one is no longer counted as one whose keyframe never came (n_early over-reported). And a
# game clock that went back by less than STALE_MS (no keyframe to take it) dropped every delta until the next
# keyframe: ROLLBACK_RUN older views in a row, each newer than the one before, are taken as the clock gone back.
const PART_KEEP := 4
const STALE_MS := 2000
const ROLLBACK_RUN := 3
var order_on := OS.get_environment("TN_COOP_VIEW_ORDER") != "0"
var parts_by := {}                   # VDP id -> {part: bytes}, the last PART_KEEP ids
var part_ids: Array[int] = []        # (their order)
var held_msg := PackedByteArray()    # a delta (VDL) of the keyframe after ours, waiting for it
var held_seq := -1
var held_out := PackedByteArray()    # its view, once its keyframe came
var last_clock := -1                 # the stamp's clock of the last view given (-1: none, or no stamp)
var stale_n := 0                     # older views in a row, each newer than the one before (ROLLBACK_RUN)
var stale_c := -1
var n_stale := 0                     # counts since the last counts()
var n_held := 0
var n_early := 0                     # deltas of a keyframe not here, dropped (another came after, or it never came)
var n_parts_lost := 0


# true: our decor table is not the host's (joined late): ask for it again ('R')
func waiting_decor() -> bool:
	return seen_any and not decor_ok


# a VKF / VDL / VDP / VDC packet -> the full view packet, or empty
func feed(msg: PackedByteArray) -> PackedByteArray:
	var none := PackedByteArray()
	if msg.size() < 4:
		return none
	var tag := msg.slice(0, 3).get_string_from_ascii()
	if tag == "VDP":
		if msg.size() < 8:
			return none
		var pid := msg.decode_u16(3)
		var n := int(msg[6])
		var got: Dictionary
		if order_on:                                       # (each delta's parts apart, the last PART_KEEP)
			if not parts_by.has(pid):
				parts_by[pid] = {}
				part_ids.append(pid)
				while part_ids.size() > PART_KEEP:
					var gone: int = part_ids.pop_front()
					if parts_by.has(gone):
						n_parts_lost += 1
						parts_by.erase(gone)
			got = parts_by[pid]
		else:
			if pid != part_id:                             # a new delta: the parts of the last one are dropped
				part_id = pid
				parts = {}
			got = parts
		got[int(msg[5])] = msg.slice(7)
		if got.size() < n:
			return none
		msg = "VDL".to_ascii_buffer()
		for k in n:
			msg.append_array(got.get(k, PackedByteArray()))
		if order_on:
			parts_by.erase(pid)
			part_ids.erase(pid)
		else:
			parts = {}
		tag = "VDL"
	var b := msg.slice(3).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	if b.size() < 2:
		return none
	seen_any = true
	if tag == "VDC":
		var seq := b.decode_u32(0)
		var reset := b[4] != 0
		if not reset and not (decor_ok and seq == decor_seq + 1):
			decor_ok = false                                # one missed: wait for a full table
			return none
		if reset:
			decor = {}
		var o := _records(b, 5, decor, false)
		for i in _gone(b, o):
			decor.erase(i)
		decor_seq = seq
		decor_ok = true
		return none
	if tag == "VKF":
		kf_seq = b.decode_u16(0)
		kf_decor = b.decode_u32(2)
		if kf_decor != decor_seq:
			decor_ok = false
		kf_ents = {}
		kf_joints = {}
		var o := _records(b, 38, kf_ents, false)
		o = _records(b, o, kf_joints, true)
		if not decor_ok:
			return none
		var kv := _given(_build(b.slice(6, 38), kf_ents, kf_joints, b.slice(o)), true)   # (never older than a delta given: made after them)
		if order_on and held_seq == kf_seq and not held_msg.is_empty():
			var hm := held_msg                             # (its delta that came first, newer: given in its place)
			held_msg = PackedByteArray()
			held_seq = -1
			var dv := feed(hm)
			if not dv.is_empty():
				n_held += 1
				return dv
		elif not held_msg.is_empty():
			n_early += 1                                   # (one of another keyframe: never comes now)
			held_msg = PackedByteArray()
			held_seq = -1
		return kv
	if tag == "VDL":
		var ks := b.decode_u16(0)
		if order_on and kf_seq >= 0 and ks == ((kf_seq + 1) & 0xFFFF):
			held_msg = msg                                 # (made against the next keyframe, not here yet; newer than one held)
			held_seq = ks
			return none
		if ks != kf_seq or not decor_ok or kf_decor != decor_seq:
			return none                                     # (a delta of a keyframe made with another decor: the decor came between)
		var ents := kf_ents.duplicate()
		var joints := kf_joints.duplicate()
		var o := _records(b, 34, ents, false)
		var gone := _gone(b, o)
		for i in gone:
			ents.erase(i)
		o += 2 + 2 * gone.size()
		o = _records(b, o, joints, true)
		var jgone := _gone(b, o)
		for i in jgone:
			joints.erase(i)
		return _given(_build(b.slice(2, 34), ents, joints, b.slice(o + 2 + 2 * jgone.size())))
	return none


# the view held for its keyframe, once that keyframe's view was given (coop_net.gd: right after it), or empty
func held() -> PackedByteArray:
	var h := held_out
	held_out = PackedByteArray()
	return h


# what was dropped or caught up since the last call: [older views dropped, deltas given after their keyframe, deltas of
# a keyframe that did not come dropped, deltas in parts never whole]
func counts() -> Array[int]:
	var c: Array[int] = [n_stale, n_held, n_early, n_parts_lost]
	n_stale = 0
	n_held = 0
	n_early = 0
	n_parts_lost = 0
	return c


# a view about to be given: none if its stamp's clock is older than the last given one's (see order_on); a keyframe's
# always (made after every delta before it: older only when the game's clock went back, a mission begun again)
func _given(pk: PackedByteArray, key := false) -> PackedByteArray:
	if not order_on or pk.size() < 52:
		return pk
	var n := pk.size()
	if pk.slice(n - 20, n - 16).get_string_from_ascii() != "GSTP":
		last_clock = -1
		return pk
	var c := pk.decode_u32(n - 16)
	if last_clock >= 0 and not key:
		var back := (last_clock - c) & 0xFFFFFFFF
		if back > 0 and back < STALE_MS:
			var up := (c - stale_c) & 0xFFFFFFFF
			stale_n = stale_n + 1 if stale_n > 0 and up > 0 and up < STALE_MS else 1
			stale_c = c
			if stale_n < ROLLBACK_RUN:
				n_stale += 1
				return PackedByteArray()
	stale_n = 0                                        # (ROLLBACK_RUN of them: the game's clock went back, taken)
	last_clock = c
	return pk


func _records(b: PackedByteArray, o: int, into: Dictionary, joint: bool) -> int:
	var n := b.decode_u16(o)
	o += 2
	for k in n:
		var i := b.decode_u16(o)
		var f := b[o + 2]
		o += 3
		var r := PackedByteArray()
		r.resize(4)
		r.encode_s32(0, i)
		if joint:
			if f & JOINT_F32:
				r.append_array(b.slice(o, o + 196))
				o += 196
			else:
				r.append_array(b.slice(o, o + 4))           # feet height
				r.resize(200)
				for q in 48:
					r.encode_float(8 + 4 * q, b.decode_s16(o + 4 + 2 * q) * JOINT_STEP)
				o += 100
		elif f & RAW:
			r.append_array(b.slice(o, o + 28))
			o += 28
		else:
			r.resize(32)
			r.encode_s32(4, b[o])
			r.encode_s32(8, b[o + 1])
			r.encode_s32(12, (f & ACTIVE) | (2 if f & HIT else 0))
			o += 2
			if f & POS_F32:
				for q in 12:
					r[16 + q] = b[o + q]
				o += 12
			else:
				r.encode_float(16, OX + b.decode_s16(o) * POS_STEP)
				r.encode_float(20, OY + b.decode_s16(o + 2) * POS_STEP)
				r.encode_float(24, OZ + b.decode_s16(o + 4) * POS_STEP)
				o += 6
			if f & HEAD_F32:
				for q in 4:
					r[28 + q] = b[o + q]
				o += 4
			else:
				r.encode_float(28, b.decode_u16(o) / 65536.0 * 2.0 * PI)   # the game's angle word, as the host computes it
				o += 2
		into[i] = r
	return o


func _gone(b: PackedByteArray, o: int) -> Array[int]:
	var out: Array[int] = []
	for k in b.decode_u16(o):
		out.append(b.decode_u16(o + 2 + 2 * k))
	return out


# camera, then the decor and the keyframe / delta entities (these win), the joints, indices in order, and the
# articulated parts' angles (arts: u16 n, then u16 index, u16, u16; empty from an older host). From newer hosts the
# view's stamp follows them ('GSTP' + 16 bytes, coop_guest.py stamp): the view then ends as the local one, articulated
# parts (even none), the camera's entity, alarm 0, no limb references, the stamp (live/coop_view.py build)
func _build(cam: PackedByteArray, ents: Dictionary, joints: Dictionary, arts := PackedByteArray()) -> PackedByteArray:
	var all := decor.duplicate()
	all.merge(ents, true)
	var keys := all.keys()
	keys.sort()
	var pk := cam.duplicate()
	pk.encode_s32(24, keys.size())
	for i in keys:
		pk.append_array(all[i])
	var jk := joints.keys()
	jk.sort()
	var n := PackedByteArray()
	n.resize(4)
	n.encode_s32(0, jk.size())
	pk.append_array(n)
	for i in jk:
		pk.append_array(joints[i])
	var na := arts.decode_u16(0) if arts.size() >= 2 else 0
	var st := PackedByteArray()
	if arts.size() >= 2 + 6 * na + 20 and arts.slice(2 + 6 * na, 6 + 6 * na).get_string_from_ascii() == "GSTP":
		st = arts.slice(2 + 6 * na, 22 + 6 * na)
	if (na > 0 or not st.is_empty()) and arts.size() >= 2 + 6 * na:
		var a := PackedByteArray()
		a.resize(4 + 8 * na)
		a.encode_s32(0, na)
		for k in na:
			a.encode_s32(4 + 8 * k, arts.decode_u16(2 + 6 * k))
			a.encode_u16(8 + 8 * k, arts.decode_u16(4 + 6 * k))
			a.encode_u16(10 + 8 * k, arts.decode_u16(6 + 6 * k))
		pk.append_array(a)
	if not st.is_empty():
		var tail := cam.slice(28, 32)
		tail.resize(12)                                     # (alarm 0, no limb references)
		pk.append_array(tail)
		pk.append_array(st)
	return pk

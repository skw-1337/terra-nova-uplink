# Test of a building's pieces (6/32) when the bridge's closing empty 'DEBR' is lost (viewer.gd _live_debr,
# _shards_prune, SHARD_GONE, the 6/32 branch of _live_fx), without the game: the co-op guest kept three entries 56 s
# after a walker's wreck (MISS31, 20/12/2026), ready to dress a later piece of the same number with a dead one's
# texture and size. Pieces fly for 1 s with a DEBR each frame, then go and the closing DEBR is lost:
#  1. their entries are dropped SHARD_GONE after the pieces went, and kept until then for a late packet;
#  2. a later piece with a dead one's number, its own DEBR not yet come, gets no stale entry; its DEBR come, its own;
#  3. online, pieces at rest (their DEBR sent only every 2 s, the entities with every view): kept all along;
#  4. the closing DEBR received: empty at once.
# With the prune switched off (the old way: entries kept until the next DEBR) checks 1 and 2 fail.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_shards.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const Viewer = preload("res://scripts/viewer.gd")

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


# a 'DEBR' packet of the bridge with these pieces (no width: nothing built, nothing shown)
func _debr(ids: Array) -> PackedByteArray:
	var q := PackedByteArray()
	q.resize(6 + 22 * ids.size())
	q.encode_u32(0, 0x52424544)                      # "DEBR"
	q.encode_u16(4, ids.size())
	for k in ids.size():
		var o := 6 + 22 * k
		q.encode_s32(o, ids[k])
		q.encode_s32(o + 4, 3)
		q.encode_float(o + 8, 0.0)
		q.encode_float(o + 12, 0.1)
		q.encode_u16(o + 16, 100 * k)
		q.encode_u16(o + 18, 0)
		q.encode_u16(o + 20, 0)
	return q


# one entity packet: the 6/32 entities in it pass through _live_fx, then the prune (as _live_update does)
func _frame(v, t: int, ents: Array) -> void:
	v.clock_stop = t
	for i in ents:
		v._live_fx(i, [6, 32, 1, 10.0, 10.0, 1.0, 0])
	v._shards_prune(t)


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var v = Viewer.new()
	var ids := [120, 121, 122]
	var t := 10000
	while t < 11000:                                 # pieces flying for 1 s, a DEBR with each frame
		v.clock_stop = t
		v._live_debr(_debr(ids))
		_frame(v, t, ids)
		t += 33
	_check(v.shards.size() == 3, "pieces in flight: 3 entries (%d)" % v.shards.size())
	# 1. the pieces gone, the closing empty DEBR LOST, entity packets without them
	var gone_at := t
	var left_400 := -1
	var left_600 := -1
	while t < gone_at + 2000:
		_frame(v, t, [])
		if left_400 < 0 and t - gone_at >= 400:
			left_400 = v.shards.size()
		if left_600 < 0 and t - gone_at >= 600:
			left_600 = v.shards.size()
		t += 33
	_check(left_600 == 0, "closing DEBR lost: no entry left 600 ms after the pieces went (%d)" % left_600)
	_check(left_400 == 3, "... but kept for a late packet within %d ms (%d at 400 ms)" % [Viewer.SHARD_GONE, left_400])
	# 2. a new piece later takes number 121 and its first DEBR is lost too: nothing of the old one dresses it
	_frame(v, t, [121])
	_check(not v.shards.has(121), "a later piece with a dead one's number, its DEBR not yet come: no stale entry")
	v._live_debr(_debr([121]))
	_frame(v, t + 33, [121])
	_check(v.shards.has(121), "... its DEBR come: its entry")
	# 3. online: pieces at rest, their DEBR unchanged so sent only every 2 s, the entities with every view
	t += 66
	v._live_debr(_debr([121, 130]))
	var kept := true
	var t1 := t
	while t < t1 + 3000:
		if (t - t1) % 1980 < 33:
			v._live_debr(_debr([121, 130]))
		_frame(v, t, [121, 130])
		kept = kept and v.shards.size() == 2
		t += 33
	_check(kept, "pieces at rest, DEBR only every 2 s, entities every view: entries kept all along")
	# 4. the closing DEBR received: gone at once (as before)
	v._live_debr(_debr([]))
	_frame(v, t, [])
	_check(v.shards.is_empty() and v.shard_seen.is_empty(), "closing DEBR received: empty at once")
	v.free()
	print("%d / %d checks passed" % [checks - fails, checks])
	quit(1 if fails else 0)

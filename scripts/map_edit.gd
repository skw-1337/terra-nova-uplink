# A mission's ground, changed in the mission editor: the map file (MAPS\*.RES) as the game reads it.
#   86  513 x 513 points, 3 bytes each (docs/formats.md): tile (bits 5:0), light level (byte 0 bit 7, byte 1 bits
#       1:0), quarter turns (byte 1 bits 3:2), 12-bit height (byte 1 bits 7:4, byte 2) / 24 game units
#   85  the outer grid, 257 x 257 at 4 units from -256 (the game's loader copies every 4th detail point over its
#       middle, 0x294470: only its ring outside the detail map is its own; written when the detail map's border
#       changed, its ring blended into the new border: outer_now())
#   83  the plants: 128 x 128 cells of 4 x 4 units, column by column, value v > 0 = the map's list 119 + v
#   82  the sun: u16 azimuth, s16 elevation (1/65536 turn), 16.16 diffuse and ambient
# The ground is never relit by the game: each point's light level is baked in the file (0x2AE6AC draws 15.5 - 2 x
# level). It is baked here as the game's maps were (measured on 39 of its 45 lit maps: 99 % of the points the same):
# level = floor(8 x (1 - (ambient + diffuse x max(0, N.L) x lit))), 0..7, N from the neighbours' heights, lit = 0
# where a hill stands between the point and the sun (a ray towards it, 120 units at most).
# A tile is picked from the materials of its four corners (RESPLNT 52: four corner materials per tile, stored
# counter-clockwise from the top left; a quarter turn moves each one corner on, clockwise): painting a material on
# the points gives the planet's own shore and edge tiles where it has them (sand / water, grass / sand ...), a plain
# tile of the cell's main material where it has none.
#
# A creation's "terrain" part holds the changes only, no data of the game:
#   {"map": "MAP37.RES",                      the game's map it starts from (planet, plant lists, sun...)
#    "gen": {"kind": "flat"|"hills", "seed": 1, "h": 0, "mat": 2},   (optional) the ground made anew on its planet
#    "pts": "<base64 of gzip>",               the points changed: per point (index order) the index step (varint),
#                                             the height (s16, 1/24 unit) and tile | turns << 6
#    "veg": [[cell, v], ...],                 plant cells changed (cell = x x 128 + y)
#    "sum": "<8 hex>"}                        checksum of the resulting points and plants (is it the same here?)
# The light levels are not in it: they follow from the heights (baked again around the changes, the same way here
# and wherever the creation is opened).
extends RefCounted

const ResFile := preload("res://scripts/res_file.gd")
const AtomicFile := preload("res://scripts/atomic_file.gd")

const N := 513
const CN := 257
const UNIT := 24.0                     # height steps a game unit
const H_MIN := -2048
const H_MAX := 2047
const SHADOW_MAX := 120                # how far a hill's shadow is looked for (units)
const RING := 8                        # outer grid points (4 units each) over which a changed border blends into its ring
const MARK := ".uplink-new"            # beside a map file this module wrote: no other is ever replaced or removed
const PREFIX := "UPL"
# corner k of RESPLNT 52 sits, unturned, at position ORDER[k] (positions 0 top left, 1 top right, 2 bottom right,
# 3 bottom left: x to the right, y down); a quarter turn r moves it to (ORDER[k] + r) % 4
const ORDER := [0, 3, 2, 1]
const POS := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]

var map_name := ""                     # the game's map this ground starts from
var template := PackedByteArray()      # its file as the game has it
var template_path := ""                # where it was read, and its planet file
var planet_path := ""
var gen := {}                          # {} or how the ground was made anew
var d86 := PackedByteArray()           # now
var d85 := PackedByteArray()
var d83 := PackedByteArray()
var base86 := PackedByteArray()        # what the changes are counted from (the game's map, or the ground made anew)
var base83 := PackedByteArray()
var base85 := PackedByteArray()        # the outer grid the base has (the template's, or the one made anew)
var vmat :=PackedByteArray()          # a material per point (the top left corner of its cell)
var hf := PackedFloat32Array()         # heights as the brushes leave them (in steps, not rounded: slow brushes add up)
var touched := PackedByteArray()       # points a brush changed since the last bake
var lost_top := -1e9                   # the highest a point lowered since the last bake was (units): its old shadow
# the sun (resource 82)
var az := 0.0
var el := PI / 4.0
var dif := 0.702
var amb := 0.298
var r82 := PackedByteArray()
var seed81 := -1
# the planet
var planet := ""
var t43 := PackedByteArray()           # tile -> material
var t52 := PackedByteArray()           # tile -> its four corner materials
var plain_mask := 0                    # RESPLNT 72 dword 0: the materials whose plain tiles the loader turns at random
var tile_count := 64
var mat_names := PackedStringArray()
var mat_tiles := []                    # material -> its plain tiles
var shapes := {}                       # 4 corner materials (a << 24 | b << 16 | c << 8 | d, by position) -> [[tile, turn]]
var veg_lists := []                    # [[value, name, items]] the template's non-empty plant lists
var rng := RandomNumberGenerator.new()
var error := ""
var journal = null                     # while a stroke is recorded: {"p": {point: [3 bytes, material]}, "c": {cell: value}}


# ---------------------------------------------------------------- reading
# map_path: the game's map file; planet_file: its RESPLNTn.RES. error says why when either can't be read
static func open(map_path: String, planet_file: String):
	var me = load("res://scripts/map_edit.gd").new()
	me.error = me._read(map_path, planet_file)
	return me


func _read(map_path: String, planet_file: String) -> String:
	template_path = map_path
	planet_path = planet_file
	template = FileAccess.get_file_as_bytes(map_path)
	var f := ResFile.parse(template)
	if f.is_empty():
		return "%s can't be read" % map_path.get_file()
	map_name = map_path.get_file().to_upper()
	d86 = ResFile.data(f, 86)
	d85 = ResFile.data(f, 85)
	d83 = ResFile.data(f, 83)
	if d86.size() != N * N * 3 or d83.size() != 128 * 128:
		return "%s has no ground the editor can change" % map_name
	r82 = ResFile.data(f, 82)
	if r82.size() >= 4:
		az = r82.decode_u16(0) / 65536.0 * TAU
		el = r82.decode_s16(2) / 65536.0 * TAU
	if r82.size() >= 12:
		dif = r82.decode_s32(4) / 65536.0
		amb = r82.decode_s32(8) / 65536.0
		if r82.decode_s32(4) + r82.decode_s32(8) > 0x10000:
			amb = 1.0 - dif
	var r81 := ResFile.data(f, 81)
	seed81 = r81.decode_u16(0) if r81.size() >= 2 else -1
	var e := _read_planet(planet_path)
	if e != "":
		return e
	for v in range(1, 31):
		var items := ResFile.items(ResFile.data(f, 119 + v))
		if items.is_empty():
			continue
		var nm := ""
		var r84 := ResFile.data(f, 84)
		if r84.size() >= 16 * v:
			nm = r84.slice(16 * (v - 1), 16 * v).get_string_from_ascii().strip_edges()
		veg_lists.append([v, nm if nm != "" else "plants %d" % v, items.size()])
	base86 = d86.duplicate()
	base83 = d83.duplicate()
	base85 = d85.duplicate()
	_derive()
	return ""


func _read_planet(p: String) -> String:
	var f := ResFile.read(p)
	if f.is_empty():
		return "the planet file %s can't be read" % p.get_file()
	planet = p.get_file().to_upper()
	t43 = ResFile.data(f, 43)
	t52 = ResFile.data(f, 52)
	var t72 := ResFile.data(f, 72)
	var t51 := ResFile.data(f, 51)
	tile_count = mini(64, ResFile.data(f, 48).size() / 4096)
	if t43.size() < tile_count or t52.size() < 4 * tile_count or tile_count < 8:
		return "the planet file %s lacks its ground tables" % planet
	plain_mask = t72.decode_u32(0) if t72.size() >= 4 else 0
	var n_mat := 0
	for t in tile_count:
		n_mat = maxi(n_mat, t43[t] + 1)
	for m in n_mat:
		mat_names.append(t51.slice(16 * m, 16 * m + 16).get_string_from_ascii().strip_edges() if t51.size() >= 16 * m + 16 else "material %d" % m)
		mat_tiles.append([])
	for t in tile_count:
		var c := [t52[4 * t], t52[4 * t + 1], t52[4 * t + 2], t52[4 * t + 3]]
		if c[0] == c[1] and c[1] == c[2] and c[2] == c[3]:
			if c[0] < n_mat and t43[t] == c[0]:
				mat_tiles[c[0]].append(t)
		for r in 4:
			var key := _shape_key(c, r)
			if not shapes.has(key):
				shapes[key] = []
			shapes[key].append([t, r])
	return ""


# the corner materials of tile corners c turned r times, by position (top left, top right, bottom right, bottom left)
static func _shape_key(c: Array, r: int) -> int:
	var at := [0, 0, 0, 0]
	for k in 4:
		at[(ORDER[k] + r) % 4] = c[k]
	return (at[0] << 24) | (at[1] << 16) | (at[2] << 8) | at[3]


func corners_of(i: int) -> Array:
	var t := d86[3 * i] & 0x3F
	var r := (d86[3 * i + 1] >> 2) & 3
	var at := [0, 0, 0, 0]
	if 4 * t + 3 < t52.size():
		for k in 4:
			at[(ORDER[k] + r) % 4] = t52[4 * t + k]
	return at


func _derive() -> void:
	hf.resize(N * N)
	touched.resize(N * N)
	touched.fill(0)
	lost_top = -1e9
	for i in N * N:
		hf[i] = float(h12(i))
	_derive_materials()


func materials() -> Array:
	var out := []
	for m in mat_names.size():
		if not mat_tiles[m].is_empty():
			out.append([m, mat_names[m]])
	return out


# ---------------------------------------------------------------- a point
func h12(i: int) -> int:
	return d86.decode_s16(3 * i + 1) >> 4


func height(i: int) -> float:
	return h12(i) / UNIT


func _rec(i: int) -> void:
	if journal != null and not journal["p"].has(i):
		journal["p"][i] = [d86[3 * i], d86[3 * i + 1], d86[3 * i + 2], vmat[i]]


func set_h12(i: int, v: int) -> void:
	_rec(i)
	v = clampi(v, H_MIN, H_MAX)
	var old := h12(i)
	if v < old:
		lost_top = maxf(lost_top, old / UNIT)
	var w := (v << 4) | (d86[3 * i + 1] & 0xF)
	d86.encode_s16(3 * i + 1, w if w < 32768 else w - 65536)


func level(i: int) -> int:
	return (d86[3 * i] >> 7) | ((d86[3 * i + 1] & 3) << 1)


func _set_level(i: int, lv: int) -> void:
	if journal != null and level(i) != lv:
		_rec(i)
	d86[3 * i] = (d86[3 * i] & 0x7F) | ((lv & 1) << 7)
	d86[3 * i + 1] = (d86[3 * i + 1] & 0xFC) | ((lv >> 1) & 3)


func tile(i: int) -> int:
	return d86[3 * i] & 0x3F


func turn(i: int) -> int:
	return (d86[3 * i + 1] >> 2) & 3


func _set_tile(i: int, t: int, r: int) -> void:
	_rec(i)
	d86[3 * i] = (d86[3 * i] & 0x80) | (t & 0x3F)       # (burned bit 6 cleared: a new tile is not burnt)
	d86[3 * i + 1] = (d86[3 * i + 1] & 0xF3) | ((r & 3) << 2)


# ---------------------------------------------------------------- brushes
# One dab of a brush at (cx, cy) (map units), radius in units, strength in units (raise / lower: how much at the
# middle; flatten / smooth: the share moved towards the target, 0..1). Returns the points' rectangle it changed
# (Rect2i, empty: none). Kinds: "raise", "lower", "flatten" (towards target, in units), "smooth", "paint" (value =
# material), "plants" (value = plant list, 0 = none).
func dab(kind: String, cx: float, cy: float, radius: float, strength: float, value = 0) -> Rect2i:
	radius = clampf(radius, 0.5, 64.0)
	if kind == "plants":
		return _dab_plants(cx, cy, radius, int(value))
	var x0 := clampi(floori(cx - radius), 0, N - 1)
	var x1 := clampi(ceili(cx + radius), 0, N - 1)
	var y0 := clampi(floori(cy - radius), 0, N - 1)
	var y1 := clampi(ceili(cy + radius), 0, N - 1)
	if x1 < x0 or y1 < y0:
		return Rect2i()
	var r2 := radius * radius
	var changed := false
	var painted := []
	var avg := {}
	if kind == "smooth":                              # (each point towards the mean of its 3 x 3 before the dab)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var s := 0.0
				var k := 0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if x + dx >= 0 and x + dx < N and y + dy >= 0 and y + dy < N:
							s += hf[(y + dy) * N + x + dx]
							k += 1
				avg[y * N + x] = s / k
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d2 := (x - cx) * (x - cx) + (y - cy) * (y - cy)
			if d2 > r2:
				continue
			var w := 0.5 + 0.5 * cos(PI * sqrt(d2) / radius)     # 1 in the middle, 0 at the edge
			var i := y * N + x
			if kind == "paint":
				if vmat[i] != int(value):
					_rec(i)
					vmat[i] = int(value)
					touched[i] = 1
					painted.append(i)
					changed = true
				continue
			var v := hf[i]
			match kind:
				"raise":
					v += strength * UNIT * w
				"lower":
					v -= strength * UNIT * w
				"flatten":
					v += (float(value) * UNIT - v) * clampf(strength, 0.0, 1.0) * w
				"smooth":
					v += (float(avg[i]) - v) * clampf(strength, 0.0, 1.0) * w
			v = clampf(v, H_MIN, H_MAX)
			if v != hf[i]:
				hf[i] = v
				var iv := roundi(v)
				if iv != h12(i):
					set_h12(i, iv)
					touched[i] = 1
					changed = true
	if not changed:
		return Rect2i()
	var rect := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
	if kind == "paint":
		retile_points(painted)
	return rect


func _dab_plants(cx: float, cy: float, radius: float, v: int) -> Rect2i:
	var changed := Rect2i()
	for gx in range(maxi(0, floori((cx - radius) / 4.0)), mini(127, floori((cx + radius) / 4.0)) + 1):
		for gy in range(maxi(0, floori((cy - radius) / 4.0)), mini(127, floori((cy + radius) / 4.0)) + 1):
			var mx := gx * 4.0 + 2.0
			var my := gy * 4.0 + 2.0
			if (mx - cx) * (mx - cx) + (my - cy) * (my - cy) > radius * radius + 8.0:
				continue
			# a scattered look: only some cells of the disc get the plants (the game's own maps leave gaps too)
			if v != 0 and rng.randf() > 0.55:
				continue
			if d83[gx * 128 + gy] != v:
				if journal != null and not journal["c"].has(gx * 128 + gy):
					journal["c"][gx * 128 + gy] = d83[gx * 128 + gy]
				d83[gx * 128 + gy] = v
				var r := Rect2i(gx * 4, gy * 4, 5, 5)
				changed = r if changed.size == Vector2i.ZERO else changed.merge(r)
	return changed


# the tiles of the cells in rect picked again from the materials of their corners (only cells whose corners
# changed, or every one when all is true)
func retile(rect: Rect2i, all := false) -> void:
	for y in range(rect.position.y, mini(rect.end.y, N - 1)):
		for x in range(rect.position.x, mini(rect.end.x, N - 1)):
			var i := y * N + x
			var want := [vmat[i], vmat[i + 1], vmat[i + N + 1], vmat[i + N]]
			if not all and corners_of(i) == want:
				continue
			_pick_tile(i, want)
			touched[i] = 1


# the tiles of the cells with one of points (just painted) as a corner picked again, when their corners changed
# (cells the brush did not reach keep their tiles, even where they don't match the corners vmat gives)
func retile_points(points: Array) -> void:
	var cells := {}
	for i in points:
		var x: int = i % N
		var y: int = i / N
		for c in [Vector2i(x, y), Vector2i(x - 1, y), Vector2i(x, y - 1), Vector2i(x - 1, y - 1)]:
			if c.x >= 0 and c.y >= 0 and c.x < N - 1 and c.y < N - 1:
				cells[c.y * N + c.x] = true
	for ci in cells:
		var want := [vmat[ci], vmat[ci + 1], vmat[ci + N + 1], vmat[ci + N]]
		if corners_of(ci) != want:
			_pick_tile(ci, want)
			touched[ci] = 1


func _pick_tile(i: int, want: Array) -> void:
	var key: int = (want[0] << 24) | (want[1] << 16) | (want[2] << 8) | want[3]
	var c: Array = shapes.get(key, [])
	if c.is_empty():                                  # no such tile on this planet: the cell's main material, plain
		var count := {}
		for m in want:
			count[m] = count.get(m, 0) + 1
		var best: int = want[0]
		for m in count:
			if count[m] > count[best] or (count[m] == count[best] and m > best):
				best = m
		if best < mat_tiles.size() and not mat_tiles[best].is_empty():
			var ts: Array = mat_tiles[best]
			_set_tile(i, ts[rng.randi() % ts.size()], rng.randi() % 4)
		return
	var p: Array = c[rng.randi() % c.size()]
	_set_tile(i, p[0], p[1])


# ---------------------------------------------------------------- light
# the light levels of rect baked again (with the hills' shadows when shadows): see the top of the file
func bake(rect: Rect2i, shadows := true, H := PackedFloat32Array()) -> void:
	var L := Vector3(cos(el) * cos(az), cos(el) * sin(az), sin(el))
	var dirv := _sun_dir()
	var rise := tan(el) if el > 0.0 else 1e6
	if H.size() != N * N:
		H = heights()
	var top := -1e9
	for v in H:
		top = maxf(top, v)
	rect = rect.intersection(Rect2i(0, 0, N, N))
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * N + x
			var hc := H[i]
			var hl := H[i - 1] if x > 0 else hc
			var hr := H[i + 1] if x < N - 1 else hc
			var hu := H[i - N] if y > 0 else hc
			var hd := H[i + N] if y < N - 1 else hc
			var gx := (hr - hl) / (2.0 if x > 0 and x < N - 1 else 1.0)
			var gy := (hd - hu) / (2.0 if y > 0 and y < N - 1 else 1.0)
			var nz := 1.0 / sqrt(1.0 + gx * gx + gy * gy)
			var d := maxf(0.0, -gx * nz * L.x - gy * nz * L.y + nz * L.z)
			if d > 0.0 and shadows and dirv != Vector2.ZERO and _shadowed(H, x, y, hc, dirv, rise, top):
				d = 0.0
			_set_level(i, clampi(floori(8.0 * (1.0 - (amb + dif * d))), 0, 7))


# the heights in units, every point
func heights() -> PackedFloat32Array:
	var H := PackedFloat32Array()
	H.resize(N * N)
	for i in N * N:
		H[i] = (d86.decode_s16(3 * i + 1) >> 4) / UNIT
	return H


static func _shadowed(H: PackedFloat32Array, x: int, y: int, z0: float, dirv: Vector2, rise: float, top: float) -> bool:
	for t in range(1, SHADOW_MAX):
		var ray := z0 + t * rise
		if ray > top:
			return false
		var px := x + dirv.x * t
		var py := y + dirv.y * t
		if px < 0.0 or py < 0.0 or px > N - 1.001 or py > N - 1.001:
			return false
		var ix := int(px)
		var iy := int(py)
		var fx := px - ix
		var fy := py - iy
		var i := iy * N + ix
		var hh := (H[i] * (1.0 - fx) + H[i + 1] * fx) * (1.0 - fy) + (H[i + N] * (1.0 - fx) + H[i + N + 1] * fx) * fy
		if hh > ray + 0.02:
			return true
	return false


# the sun's direction on the map (x, y), zero when it stands straight up
func _sun_dir() -> Vector2:
	var lxy := Vector2(cos(el) * cos(az), cos(el) * sin(az))
	return lxy.normalized() if lxy.length() > 1e-6 else Vector2.ZERO


# how far from a change the levels can change (the shadows it casts, or no longer casts: the highest the ground was
# before a brush lowered it counts too), H: the heights now
func bake_margin(H := PackedFloat32Array()) -> int:
	if H.size() != N * N:
		H = heights()
	var lo := 1e9
	var hi := lost_top
	for v in H:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if el <= 0.0:
		return 2
	return mini(SHADOW_MAX, ceili((hi - lo) / tan(el))) + 2


# the levels around every point changed since the last call baked again; the rectangle baked (empty: none)
func bake_touched() -> Rect2i:
	var first := touched.find(1)
	if first < 0:
		return Rect2i()
	var y0 := first / N
	var y1 := touched.rfind(1) / N
	var x0 := N
	var x1 := -1
	for y in range(y0, y1 + 1):
		var row := touched.slice(y * N, y * N + N)
		var a := row.find(1)
		if a >= 0:
			x0 = mini(x0, a)
			x1 = maxi(x1, row.rfind(1))
	touched.fill(0)
	var H := heights()
	var m := bake_margin(H)
	lost_top = -1e9
	# a point is shaded by the ground towards the sun from it: a change shades (or no longer shades) only points on
	# its side away from the sun; 2 all round for the normals and the shadow ray's corners
	var d := _sun_dir()
	var r := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1).grow_individual(2 + ceili(m * maxf(0.0, d.x)),
		2 + ceili(m * maxf(0.0, d.y)), 2 + ceili(m * maxf(0.0, -d.x)), 2 + ceili(m * maxf(0.0, -d.y)))
	r = r.intersection(Rect2i(0, 0, N, N))
	bake(r, true, H)
	return r


# ---------------------------------------------------------------- a new ground
# kind "flat": everything at height h (units), material mat; "hills": rolling ground drawn from seed around h, mat
# on the gentle slopes, the planet's rock on the steep ones and its snow (when it has one) on the tops. light false:
# the light levels are not baked (only the base the changes count from is wanted: load_current() follows)
func generate(kind: String, seed: int, h: float, mat: int, light := true) -> String:
	if mat < 0 or mat >= mat_tiles.size() or mat_tiles[mat].is_empty():
		return "this planet has no ground of that kind"
	gen = {"kind": kind, "seed": seed, "h": roundi(h * UNIT), "mat": mat}
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed
	noise.frequency = 1.0 / 160.0
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var amp := 14.0 if kind == "hills" else 0.0
	var rock := _named(["rock", "chunks", "gravel"])
	var snow := _named(["snow", "dsnow"])
	var low := _named(["sand", "dust", "tundra"])
	var hg := func(wx: float, wy: float) -> float:
		if amp == 0.0:
			return h
		# a gentle middle (the drop zone's usual place) and hills around it
		var dc := Vector2(wx - 256.0, wy - 256.0).length()
		var k := clampf((dc - 40.0) / 120.0, 0.25, 1.0)
		return h + amp * k * noise.get_noise_2d(wx, wy)
	for y in N:
		for x in N:
			var i := y * N + x
			set_h12(i, roundi(float(hg.call(float(x), float(y))) * UNIT))
	for y in N:
		for x in N:
			var i := y * N + x
			var m := mat
			if kind == "hills":
				var hx := height(mini(i + 1, N * N - 1)) - height(maxi(i - 1, 0))
				var hy := height(mini(i + N, N * N - 1)) - height(maxi(i - N, 0))
				var slope := Vector2(hx, hy).length() / 2.0
				var hh := height(i) - h
				if slope > 0.55 and rock >= 0:
					m = rock
				elif hh > amp * 0.55 and snow >= 0:
					m = snow
				elif hh < -amp * 0.45 and low >= 0:
					m = low
			vmat[i] = m
	retile(Rect2i(0, 0, N, N), true)
	# the outer grid: the same ground at 4 units a point, plain tiles of the material under it
	if d85.size() == CN * CN * 3:
		for y in CN:
			for x in CN:
				var o := 3 * (y * CN + x)
				var v := clampi(roundi(float(hg.call(x * 4.0 - 256.0, y * 4.0 - 256.0)) * UNIT), H_MIN, H_MAX)
				var ts: Array = mat_tiles[mat]
				d85[o] = ts[rng.randi() % ts.size()]
				var w := (v << 4) | ((rng.randi() % 4) << 2)
				d85.encode_s16(o + 1, w if w < 32768 else w - 65536)
		if light:
			_bake_outer()
	# plants: on the hills, the template's lists scattered over the gentle ground; none on the flat
	d83.fill(0)
	if kind == "hills" and not veg_lists.is_empty():
		for gx in 128:
			for gy in 128:
				var i := (gy * 4 + 2) * N + gx * 4 + 2
				if vmat[i] == mat and rng.randf() < 0.08:
					d83[gx * 128 + gy] = veg_lists[rng.randi() % veg_lists.size()][0]
	if light:
		bake(Rect2i(0, 0, N, N), true)
	hf.resize(N * N)
	for i in N * N:
		hf[i] = float(h12(i))
	touched.fill(0)
	lost_top = -1e9
	base86 = d86.duplicate()
	base83 = d83.duplicate()
	base85 = d85.duplicate()
	return ""


func _named(names: Array) -> int:
	for nm in names:
		for m in mat_names.size():
			if mat_names[m].to_lower() == nm and not mat_tiles[m].is_empty():
				return m
	return -1


# the outer grid's light levels (of g, d85 when not given) baked from its slopes: every point, or only those of pts
# (outer point index -> true); returns the grid
func _bake_outer(pts := {}, g = null) -> PackedByteArray:
	var o85: PackedByteArray = d85 if g == null else g
	var L := Vector3(cos(el) * cos(az), cos(el) * sin(az), sin(el))
	for y in CN:
		for x in CN:
			var o := y * CN + x
			if not pts.is_empty() and not pts.has(o):
				continue
			var hh := func(xx: int, yy: int) -> float:
				xx = clampi(xx, 0, CN - 1)
				yy = clampi(yy, 0, CN - 1)
				return (o85.decode_s16(3 * (yy * CN + xx) + 1) >> 4) / UNIT
			var gx: float = (float(hh.call(x + 1, y)) - float(hh.call(x - 1, y))) / 8.0
			var gy: float = (float(hh.call(x, y + 1)) - float(hh.call(x, y - 1))) / 8.0
			var nz := 1.0 / sqrt(1.0 + gx * gx + gy * gy)
			var d := maxf(0.0, -gx * nz * L.x - gy * nz * L.y + nz * L.z)
			var lv := clampi(floori(8.0 * (1.0 - (amb + dif * d))), 0, 7)
			o85[3 * o] = (o85[3 * o] & 0x3F) | ((lv & 1) << 7)
			o85[3 * o + 1] = (o85[3 * o + 1] & 0xFC) | ((lv >> 1) & 3)
	if g == null:
		d85 = o85
	return o85


# the outer grid to write: the base's, its ring blended into the detail map's border where the border's heights
# changed (the game's loader copies the border over the ring's inner edge, 0x294468: without this, a step there).
# Empty: nothing to write (the template's own, a game map's border unchanged)
func outer_now() -> PackedByteArray:
	if base85.size() != CN * CN * 3:
		return PackedByteArray()
	var ch := {}                                      # outer point on the middle's edge -> its change (steps)
	for k in range(0, N, 4):
		for p in [Vector2i(k, 0), Vector2i(k, N - 1), Vector2i(0, k), Vector2i(N - 1, k)]:
			var i: int = p.y * N + p.x
			var c := h12(i) - (base86.decode_s16(3 * i + 1) >> 4)
			if c != 0:
				ch[Vector2i(64 + p.x / 4, 64 + p.y / 4)] = c
	if ch.is_empty() and gen.is_empty():
		return PackedByteArray()
	var out := base85.duplicate()
	var moved := {}
	if not ch.is_empty():
		for y in range(64 - RING, 193 + RING):
			for x in range(64 - RING, 193 + RING):
				var e := Vector2i(clampi(x, 64, 192), clampi(y, 64, 192))
				var d := maxi(absi(x - e.x), absi(y - e.y))
				if d == 0 or not ch.has(e):
					continue
				var o := 3 * (y * CN + x)
				var v := clampi((out.decode_s16(o + 1) >> 4) + roundi(ch[e] * (1.0 - d / float(RING))), H_MIN, H_MAX)
				var w := (v << 4) | (out[o + 1] & 0xF)
				out.encode_s16(o + 1, w if w < 32768 else w - 65536)
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if x + dx >= 0 and x + dx < CN and y + dy >= 0 and y + dy < CN:
							moved[(y + dy) * CN + x + dx] = true
	if not gen.is_empty():
		moved = {}                                    # (a ground made anew: all of its outer grid baked, as made)
	elif moved.is_empty():
		return PackedByteArray()
	return _bake_outer(moved, out)


# ---------------------------------------------------------------- the changes
func changed_points() -> int:
	var n := 0
	for i in N * N:
		if _diff(i):
			n += 1
	return n


func _diff(i: int) -> bool:
	return d86[3 * i] & 0x3F != base86[3 * i] & 0x3F or (d86[3 * i + 1] & 0xFC) != (base86[3 * i + 1] & 0xFC) \
		or d86[3 * i + 2] != base86[3 * i + 2] or (d86[3 * i + 1] & 0xF0) != (base86[3 * i + 1] & 0xF0)


func is_changed() -> bool:
	return not gen.is_empty() or d83 != base83 or changed_points() > 0


func checksum() -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	var pts := PackedByteArray()
	pts.resize(N * N * 3)
	for i in N * N:                                   # (heights, tiles and turns: the levels follow from them)
		pts[3 * i] = d86[3 * i] & 0x3F
		pts[3 * i + 1] = d86[3 * i + 1] & 0xFC
		pts[3 * i + 2] = d86[3 * i + 2]
	h.update(pts)
	h.update(d83)
	return h.finish().hex_encode().substr(0, 8)


# the terrain part of a creation (see the top)
func part() -> Dictionary:
	var raw := PackedByteArray()
	var last := -1
	var n := 0
	for i in N * N:
		if not ((d86[3 * i] & 0x3F) != (base86[3 * i] & 0x3F) or (d86[3 * i + 1] & 0xFC) != (base86[3 * i + 1] & 0xFC)
				or d86[3 * i + 2] != base86[3 * i + 2]):
			continue
		var step := i - last
		last = i
		while step >= 0x80:
			raw.append((step & 0x7F) | 0x80)
			step >>= 7
		raw.append(step)
		var w := h12(i)
		raw.append(w & 0xFF)
		raw.append((w >> 8) & 0xFF)
		raw.append(tile(i) | (turn(i) << 6))
		n += 1
	var out := {"map": map_name, "sum": checksum()}
	if not gen.is_empty():
		out["gen"] = gen.duplicate()
	if n > 0:
		out["pts"] = Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_GZIP))
		out["n"] = n
	var veg := []
	for c in 128 * 128:
		if d83[c] != base83[c]:
			veg.append([c, d83[c]])
	if not veg.is_empty():
		out["veg"] = veg
	return out


# a terrain part put on this map (just opened): "" or what went wrong. The levels around the changes are baked.
func apply(p: Dictionary) -> String:
	if str(p.get("map", "")).to_upper() != map_name:
		return "this ground was made on %s, not on %s" % [str(p.get("map", "")), map_name]
	var g = p.get("gen")
	if g is Dictionary:
		var e := generate(str(g.get("kind", "flat")), int(g.get("seed", 1)), int(g.get("h", 0)) / UNIT, int(g.get("mat", 0)))
		if e != "":
			return e
	if p.has("pts"):
		var z := Marshalls.base64_to_raw(str(p["pts"]))
		var raw := z.decompress_dynamic(N * N * 8, FileAccess.COMPRESSION_GZIP)
		var k := 0
		var i := -1
		var n := 0
		while k < raw.size():
			var step := 0
			var sh := 0
			while k < raw.size():
				var b := raw[k]
				k += 1
				step |= (b & 0x7F) << sh
				sh += 7
				if b < 0x80:
					break
			i += step
			if i < 0 or i >= N * N or k + 3 > raw.size():
				return "the ground's changes can't be read"
			var w := raw[k] | (raw[k + 1] << 8)
			set_h12(i, w if w < 32768 else w - 65536)
			if tile(i) != (raw[k + 2] & 0x3F) or turn(i) != (raw[k + 2] >> 6):   # (the same tile: its burnt bit kept)
				_set_tile(i, raw[k + 2] & 0x3F, raw[k + 2] >> 6)
			touched[i] = 1
			k += 3
			n += 1
		if p.has("n") and int(p["n"]) != n:
			return "the ground's changes are cut short"
	var veg = p.get("veg", [])
	if veg is Array:
		for c in veg:
			if c is Array and c.size() == 2 and int(c[0]) >= 0 and int(c[0]) < 128 * 128:
				d83[int(c[0])] = clampi(int(c[1]), 0, 30)
	for y in N:
		for x in N:
			hf[y * N + x] = float(h12(y * N + x))
	_derive_materials()
	bake_touched()
	if p.has("sum") and str(p["sum"]) != checksum():
		return "this ground does not come out the same here (another version of the game's map?)"
	return ""


# a point's material: the top left corner of its own cell (the last row and column: a corner of the cell before)
func _derive_materials() -> void:
	vmat.resize(N * N)
	for y in N:
		for x in N:
			var ci := mini(y, N - 2) * N + mini(x, N - 2)
			var at := corners_of(ci)
			var xl := 1 if x == N - 1 else 0
			var yl := 1 if y == N - 1 else 0
			vmat[y * N + x] = at[[[0, 1], [3, 2]][yl][xl]]


# ---------------------------------------------------------------- undo
func begin_journal() -> void:
	journal = {"p": {}, "c": {}}


# the stroke's record (empty: it changed nothing)
func end_journal() -> Dictionary:
	var j = journal
	journal = null
	return j if j != null and (not j["p"].is_empty() or not j["c"].is_empty()) else {}


# a stroke's record undone: the rectangle of the points put back (plants: their cells' points)
func undo_journal(j: Dictionary) -> Rect2i:
	var r := Rect2i()
	var any := false
	for i in j["p"]:
		var b: Array = j["p"][i]
		d86[3 * i] = b[0]
		d86[3 * i + 1] = b[1]
		d86[3 * i + 2] = b[2]
		vmat[i] = b[3]
		hf[i] = float(h12(i))
		var p := Rect2i(i % N, i / N, 1, 1)
		r = p if not any else r.merge(p)
		any = true
	for c in j["c"]:
		d83[c] = j["c"][c]
		var p := Rect2i((c / 128) * 4, (c % 128) * 4, 5, 5)
		r = p if not any else r.merge(p)
		any = true
	return r.intersection(Rect2i(0, 0, N, N))


# the ground of a map file of ours (written by write()) taken as it is now, over the base this one has
func load_current(d: PackedByteArray) -> String:
	var f := ResFile.parse(d)
	var a := ResFile.data(f, 86)
	var b := ResFile.data(f, 83)
	if a.size() != N * N * 3 or b.size() != 128 * 128:
		return "the ground file can't be read"
	d86 = a
	d83 = b
	var c := ResFile.data(f, 85)
	if c.size() == CN * CN * 3:
		d85 = c
	_derive()
	return ""


# ---------------------------------------------------------------- the file
# the map file as it is now: the template's with the ground, the outer grid and the plants of now
func file_bytes() -> PackedByteArray:
	var f := ResFile.parse(template)
	ResFile.put(f, 86, d86)
	ResFile.put(f, 83, d83)
	var o85 := outer_now()
	if not o85.is_empty():
		ResFile.put(f, 85, o85)
	return ResFile.build(f)


# the file name a mission's own ground takes (8.3 in capitals, a DOS name the game opens): UPL + the mission's name
# after MISS (MISS18.RES -> UPL18.RES, MISSCOAS.RES -> UPLCOAS.RES). The game's own missions name theirs in resource
# 170 with no folder (MAP37.RES): the game looks for them along TN.CFG's maps_path, C:\TNOVA\MAPS then the CD's \MAPS.
static func file_for(mission_file: String) -> String:
	var stem := mission_file.get_file().get_basename().to_upper()
	if stem.begins_with("MISS"):
		stem = stem.substr(4)
	return PREFIX + stem.substr(0, 5) + ".RES"


static func is_ours(name: String) -> bool:
	return name.get_file().to_upper().begins_with(PREFIX)


# the MAPS folder beside a mission folder: the sandbox's TNOVA/MAPS beside its TNOVA/DATA, laid over the game's
# C:\TNOVA\MAPS by the launcher. The caller makes sure data_dir is the sandbox's (editor_terrain.gd own_dir()).
static func maps_dir(data_dir: String) -> String:
	return data_dir.get_base_dir().path_join("MAPS")


# the first mission file of data_dir other than except_file whose resource 170 names map_file ("": none)
static func named_by(data_dir: String, map_file: String, except_file: String) -> String:
	var want := map_file.get_file().to_upper()
	for f in DirAccess.get_files_at(data_dir):
		var u := f.to_upper()
		if not (u.begins_with("MISS") and u.ends_with(".RES")) or u == except_file.get_file().to_upper():
			continue
		var r := ResFile.read(data_dir.path_join(f))
		if ResFile.data(r, 170).get_string_from_ascii().strip_edges().to_upper() == want:
			return f
	return ""


# written beside the game's maps under its own name: "" or what went wrong (a file not made by Uplink is never
# replaced)
func write(path: String) -> String:
	if FileAccess.file_exists(path) and not FileAccess.file_exists(path + MARK):
		return "%s is already there and is not one of Uplink's: left as it is" % path.get_file()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# the mark: the game's map it starts from and how it was made (mark_of(); the launcher never lays it over the game)
	var e := AtomicFile.replace(path + MARK, JSON.stringify({"by": "Terra Nova Uplink's mission editor", "map": map_name,
		"gen": gen}, "\t").to_utf8_buffer())
	if e != "":
		return e
	return ResFile.write(path, file_bytes())


# what the mark beside a map file of ours says: {"map": the game's map it starts from, "gen": {} or how it was made}
static func mark_of(path: String) -> Dictionary:
	if not FileAccess.file_exists(path + MARK):
		return {}
	var j = JSON.parse_string(FileAccess.get_file_as_string(path + MARK))
	return j if j is Dictionary and j.get("map") is String else {}


static func remove(path: String) -> String:
	if not FileAccess.file_exists(path):
		if FileAccess.file_exists(path + MARK):
			DirAccess.remove_absolute(path + MARK)
		return ""
	if not FileAccess.file_exists(path + MARK):
		return "%s is not one of Uplink's: left as it is" % path.get_file()
	if DirAccess.remove_absolute(path) != OK:
		return "%s could not be removed" % path.get_file()
	DirAccess.remove_absolute(path + MARK)
	return ""

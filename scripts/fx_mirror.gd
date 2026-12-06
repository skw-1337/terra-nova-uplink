# A real mirror for the water (an extra, a trial: on unless TN_FX_MIRROR=0). The modern water mirrored the far hills
# by turning the screen over about the horizon's row (water.gdshader): only what the view shows, so the reflection
# came and went as he nodded ("inconsistent"). Here a second camera, the view's own mirrored in the water's plane
# (the level most of the map's water lies at), draws the world at half the window's size without the sky; the water
# shows that picture, upside down, moved by its waves: the same reflection whatever the look. Water at another level
# (a pond up a hill) keeps the screen's mirror. Not in the old school look (the game's own mirror) nor in infrared.
extends Node

var v: Node                    # the viewer
var vp: SubViewport
var cam: Camera3D
var level := 0.0
var has_level := false
var map_ref = null
var scale := 0.5
var on := false


func _ready() -> void:
	vp = SubViewport.new()
	vp.world_3d = v.get_viewport().world_3d
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.positional_shadow_atlas_size = 0
	cam = Camera3D.new()
	vp.add_child(cam)
	add_child(vp)
	RenderingServer.frame_pre_draw.connect(_pre_draw)


# the level most of the detailed map's water cells lie at
func _find_level(m: Dictionary) -> void:
	has_level = false
	var grid: Dictionary = m.get("detail", {})
	var pl: Dictionary = m.get("planet_data", {})
	if grid.is_empty() or not pl.has("water"):
		return
	var tiles: PackedByteArray = grid["tile"]
	var h: PackedFloat32Array = grid["h"]
	var water: PackedByteArray = pl["water"]
	var n: int = grid["n"]
	var counts := {}
	var total := 0
	for i in mini(n * n, mini(tiles.size(), h.size())):
		if water[tiles[i]] == 1:
			var k := int(round(h[i] * 24.0))
			counts[k] = int(counts.get(k, 0)) + 1
			total += 1
	if total < 40:
		return
	var best := 0
	for k in counts:
		if int(counts[k]) > best:
			best = counts[k]
			level = k / 24.0
	has_level = true
	print("mirror: water level ", level, " (", best, " of ", total, " water cells)")


func _process(_dt: float) -> void:
	var m = v.current.get("map")
	if m != map_ref:
		map_ref = m
		if m != null:
			_find_level(m)
		else:
			has_level = false
	on = has_level and v.live and not v.ir_on and v._is_modern() and v.camera.global_position.y > level + 0.05
	var mode := SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if vp.render_target_update_mode != mode:
		vp.render_target_update_mode = mode
	var want := Vector2i((v.get_viewport().get_visible_rect().size * scale).round()).max(Vector2i(16, 16))
	if on and vp.size != want:
		vp.size = want
	for sm in v.water_mats:
		(sm as ShaderMaterial).set_shader_parameter("has_mirror", on)
		if on:
			(sm as ShaderMaterial).set_shader_parameter("mirror_tex", vp.get_texture())
			(sm as ShaderMaterial).set_shader_parameter("mirror_y", level)


# just before the frame is drawn: the view's camera is where it will be drawn from (his look at once: own_look.gd)
func _pre_draw() -> void:
	if not on or not is_instance_valid(v) or v.camera == null:
		return
	var c: Camera3D = v.camera
	var t := c.global_transform
	var o := t.origin
	o.y = 2.0 * level - o.y
	var r := t.basis.x
	var u := t.basis.y
	var b := t.basis.z
	# mirrored in the plane, its up turned over to stay a camera: its picture is the reflection upside down
	cam.global_transform = Transform3D(Basis(Vector3(r.x, -r.y, r.z), Vector3(-u.x, u.y, -u.z), Vector3(b.x, -b.y, b.z)), o)
	cam.projection = c.projection
	cam.keep_aspect = c.keep_aspect
	cam.near = c.near
	cam.far = c.far
	if c.projection == Camera3D.PROJECTION_FRUSTUM:
		cam.size = c.size
		cam.frustum_offset = Vector2(c.frustum_offset.x, -c.frustum_offset.y)
	else:
		cam.fov = c.fov
	cam.cull_mask = c.cull_mask & ~int(v.FX_LAYER)

# Test of the models' haze (tn_haze.gdshaderinc tn_haze_model, model.gdshader), without the game.
# The game hazes an object with its ring's level L (the ground's: 0 up to 20 units, then floor(16 (1 - exp(-(d - 20)
# / k))) up to 15), but draws it through one of four light tables only: none for L < 2, else the haze row 2, 4 or 6
# (0x2A23DB: min((L - 2) >> 1, 2); tables built by 0x299C24). Checks, for k = 99 (most missions), 37 (MISS2) and 180
# (Terra Nova Plus's FAR distance), every 0.25 unit from 0 to 600:
#  - the shader's smooth level stays within half a step of the game's (share within SHARE_TOL);
#  - a model is never hazier than the ground at the same distance, and never past level 6 (share 0.18);
#  - switched off (TN_OBJECT_HAZE=0: tn_haze_obj 15) it is the ground's haze exactly, as before;
#  - the shader files hold what this emulates (the function, the global, model.gdshader calling it);
#  - (13/12 review) the shaders compile: model.gdshader itself and a probe calling tn_haze_model as model.gdshader does
#    (Godot's parser on the dummy renderer: a shader that does not compile lists no uniforms; a probe with a wrong call
#    is checked to list none, so the check can fail);
#  - (13/12 review) the switch off for 0, off, false or no (viewer.gd env_on), not only for exactly "0";
#  - (13/12 review) one level for a whole object, from its origin (the game's: its ring's), not per pixel: a building
#    30 units deep at 120 units has the same haze at its near and far ends;
#  - (second review) that origin is each MultiMesh instance's (MODEL_MATRIX in vertex()), not the node's: the map's
#    buildings and walls are MultiMesh instances under one node at the world's origin.
# No port, no window, no file written.
#   godot --headless --audio-driver Dummy --path . --script res://live/test_object_haze.gd
extends SceneTree

const TestGuard := preload("res://live/test_guard.gd")   # (first: never the player's user folder, live/test_guard.gd)

const A := 0.019            # viewer.gd HAZE_SHARE_A / _B: share at level L = (A + B L) L
const B := 0.00185
const CAP := 6.0            # viewer.gd OBJECT_HAZE_MAX
const SHARE_TOL := 0.04     # half the game's jump from row 4 to row 6 (0.104 -> 0.181): a smooth curve's best

var fails := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("  FAIL  ", what)


func share(lv: float) -> float:
	return (A + B * lv) * lv


# the ground's continuous level (tn_haze, the shaders' l)
func ground_l(d: float, k: float) -> float:
	return clampf(16.0 * (1.0 - exp(-maxf(d - 20.0, 0.0) / k)) - 0.5, 0.0, 15.0)


# the shader's model level (tn_haze_model)
func model_h(d: float, k: float, cap: float) -> float:
	if cap >= 15.0:
		return ground_l(d, k)
	return clampf(ground_l(d, k) - 0.5, 0.0, cap)


# tn_haze_model's level for a pixel at wpos of an object at opos (camera at the origin): from opos (Chebyshev, xz)
func model_level(_wpos: Vector3, opos: Vector3, k: float, cap: float) -> float:
	return model_h(maxf(absf(opos.x), absf(opos.z)), k, cap)


# a shader compiles (the dummy renderer still parses it): it lists its uniforms, else none
func _uniforms(code: String) -> Array:
	var sh := Shader.new()
	sh.code = code
	var names := []
	for u in sh.get_shader_uniform_list():
		names.append(u["name"])
	return names


func _compiles() -> void:
	var mdl: Shader = load("res://model.gdshader")
	var names := []
	for u in mdl.get_shader_uniform_list():
		names.append(u["name"])
	_check(names.has("shade_idx") and names.has("pal_tex"), "model.gdshader compiles with tn_haze.gdshaderinc (%d uniforms)" % names.size())
	var head := "shader_type spatial;\nrender_mode unshaded, fog_disabled;\n#include \"res://tn_haze.gdshaderinc\"\nuniform float probe;\nvoid fragment() {\n"
	var good := _uniforms(head + "\tALBEDO = probe * tn_haze_model(vec3(0.5), (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, NODE_POSITION_WORLD, CAMERA_POSITION_WORLD, CAMERA_VISIBLE_LAYERS);\n}\n")
	var bad := _uniforms(head + "\tALBEDO = probe * tn_haze_model(vec3(0.5), NODE_POSITION_WORLD);\n}\n")
	_check(not bad.has("probe"), "a probe with a wrong call does not compile (the check can fail)")
	_check(good.has("probe"), "tn_haze_model(colour, pixel, object origin, camera, layers) compiles as model.gdshader calls it")


# the game's: the ring's level (live/hazing.py level) through the object draw's table choice
func game_l(d: float, k: float) -> int:
	if d <= 20.0:
		return 0
	return mini(15, int(16.0 * (1.0 - exp(-(d - 20.0) / k))))


func game_obj(d: float, k: float) -> int:
	var lv := game_l(d, k)
	if lv <= 1:
		return 0
	return 2 * mini((lv - 2) >> 1, 2) + 2


func _initialize() -> void:
	if TestGuard.stop(self):
		return
	var worst := 0.0
	for k in [99.0, 37.0, 180.0]:
		var d := 0.0
		while d <= 600.0:
			var s_model := share(model_h(d, k, CAP))
			var s_game := share(float(game_obj(d, k)))
			var s_ground := share(ground_l(d, k))
			worst = maxf(worst, absf(s_model - s_game))
			_check(absf(s_model - s_game) <= SHARE_TOL, "k %d d %.2f: model %.3f, game %.3f" % [k, d, s_model, s_game])
			_check(s_model <= s_ground + 1e-6, "k %d d %.2f: model %.3f hazier than the ground %.3f" % [k, d, s_model, s_ground])
			_check(s_model <= share(CAP) + 1e-6, "k %d d %.2f: model past level 6" % [k, d])
			_check(is_equal_approx(share(model_h(d, k, 15.0)), s_ground), "k %d d %.2f: off is not the ground's" % [k, d])
			d += 0.25
	# the files: what is emulated here is what the shaders do
	var inc := FileAccess.get_file_as_string("res://tn_haze.gdshaderinc")
	var mdl := FileAccess.get_file_as_string("res://model.gdshader")
	var proj := FileAccess.get_file_as_string("res://project.godot")
	var vw := FileAccess.get_file_as_string("res://scripts/viewer.gd")
	_check(inc.contains("global uniform float tn_haze_obj;"), "tn_haze.gdshaderinc: global tn_haze_obj")
	_check(inc.contains("float h = clamp(l - 0.5, 0.0, tn_haze_obj);"), "tn_haze.gdshaderinc: the model level")
	_check(inc.contains("if (tn_haze_obj >= 15.0"), "tn_haze.gdshaderinc: off = the ground's haze")
	_check(mdl.contains("ALBEDO = tn_haze_model("), "model.gdshader: uses tn_haze_model")
	_check(proj.contains("tn_haze_obj={"), "project.godot: declares the global tn_haze_obj")
	_check(vw.contains("const OBJECT_HAZE_MAX := %.1f" % CAP), "viewer.gd: OBJECT_HAZE_MAX")
	_check(vw.contains("\"tn_haze_obj\", OBJECT_HAZE_MAX if object_haze_on else 15.0"), "viewer.gd: sets tn_haze_obj")
	_check(vw.contains("var object_haze_on := env_on(\"TN_OBJECT_HAZE\")"), "viewer.gd: TN_OBJECT_HAZE switch")
	# (13/12 review) off for 0 but also for off / false / no, any case, spaces around (the launcher's ini, typed by hand)
	var Viewer = load("res://scripts/viewer.gd")
	for val in ["0", " 0", "off", "OFF", "false", "No "]:
		OS.set_environment("TN_HAZE_PROBE", val)
		_check(not Viewer.env_on("TN_HAZE_PROBE"), "TN_OBJECT_HAZE='%s': off" % val)
	for val in ["", "1", "on"]:
		OS.set_environment("TN_HAZE_PROBE", val)
		_check(Viewer.env_on("TN_HAZE_PROBE"), "TN_OBJECT_HAZE='%s': on" % val)
	OS.unset_environment("TN_HAZE_PROBE")
	_check(mdl.contains("wp, opos, CAMERA_POSITION_WORLD"), "model.gdshader: the level from the object's origin")
	# (second review) that origin from MODEL_MATRIX in vertex(): a MultiMesh instance's own (the map's buildings and
	# walls); NODE_POSITION_WORLD is the MultiMesh node's, at the world's origin for all of them
	_check(mdl.contains("opos = MODEL_MATRIX[3].xyz;") and not mdl.contains("wp, NODE_POSITION_WORLD"),
			"model.gdshader: the origin per MultiMesh instance (MODEL_MATRIX in vertex), not the node's")
	_check(inc.contains("vec2 dd = abs(opos.xz - cam.xz);"), "tn_haze.gdshaderinc: the model's level from opos")
	_compiles()
	# one level for the object: its near and far ends (wpos) hazed as its origin (opos)
	var k99 := 99.0
	var near_end := share(model_level(Vector3(0, 0, 105), Vector3(0, 0, 120), k99, CAP))
	var far_end := share(model_level(Vector3(0, 0, 135), Vector3(0, 0, 120), k99, CAP))
	var per_px := share(model_h(105.0, k99, CAP)) - share(model_h(135.0, k99, CAP))
	_check(absf(near_end - far_end) < 1e-6, "a building 30 deep at 120 units: one haze from end to end (%.3f, %.3f; per pixel it was %.3f apart)" % [
			near_end, far_end, absf(per_px)])
	# a few distances, k 99 (for the report)
	for d in [40.0, 60.0, 80.0, 100.0, 150.0, 200.0, 300.0]:
		print("  d %3d  ground %.2f  model before %.2f  model now %.2f  game's model %.2f" % [d, share(ground_l(d, 99.0)),
				share(ground_l(d, 99.0)), share(model_h(d, 99.0, CAP)), share(float(game_obj(d, 99.0)))])
	print("worst gap to the game's steps: %.3f" % worst)
	print("%d / %d checks pass" % [checks - fails, checks])
	quit(1 if fails else 0)

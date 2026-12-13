// A sprite of the map (plants, rocks, probes): upright, turned to face the camera about the vertical, leaning back
// towards it looking steeply down (steep_face.gdshaderinc: no thin line from overhead) (the
// StandardMaterial3D it replaces: billboard fixed Y, its scale kept, alpha cut at 0.5, unshaded), lit by the ground's
// light at its foot (viewer.gd _foot_light: albedo, or the instance colour of the vegetation's MultiMesh) and hazed
// as the game does (tn_haze.gdshaderinc).
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://tn_haze.gdshaderinc"
#include "res://steep_face.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_vcol = false;          // the instance colour (MultiMesh) as the light
// per_index (live): the sprite through the planet's shade rows (layer = file row), the row at its foot in row (or, with
// use_vcol, the instance colour's red x 15), in the game's colours (tn_game_colour); albedo is then unused
uniform bool per_index = false;
uniform sampler2DArray tex_rows : source_color, filter_linear_mipmap, repeat_enable;
uniform float row = 0.0;
uniform sampler2D tex_ir : source_color, filter_linear_mipmap, repeat_enable;   // the sprite through its IR table
uniform bool has_ir = false;

void vertex() {
	mat3 b = tn_steep_basis(MAIN_CAM_INV_VIEW_MATRIX);     // (leaning back looking steeply down: steep_face.gdshaderinc)
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(b[0], 0.0), vec4(b[1], 0.0), vec4(b[2], 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 c = texture(tex, UV) * albedo;
	bool ir = per_index && has_ir && tn_ir > 0.5;
	if (ir) {                            // infrared: unlit, through its table (no haze)
		c = texture(tex_ir, UV);
		c.rgb = tn_game_colour(tn_haze_srgb(c.rgb));
	} else if (per_index) {
		c = texture(tex_rows, vec3(UV, use_vcol ? floor(COLOR.r * 15.0 + 0.5) : row));
		c.rgb = tn_game_colour(tn_haze_srgb(c.rgb));
	} else if (use_vcol) {
		c *= COLOR;
	}
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ALBEDO = ir ? c.rgb : tn_haze(c.rgb * (1.0 + tn_shot_light(wp)), wp, CAMERA_POSITION_WORLD, CAMERA_VISIBLE_LAYERS);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}

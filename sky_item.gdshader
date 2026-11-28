// A picture of the sky (a cloudless sky's own: the night planet's moon, the Earth over the moon base; the moon in the
// light's direction), turned to face the camera (the StandardMaterial3D it replaces: billboard, alpha cut at 0.5,
// unshaded, no fog).
// - In the game's own colours whatever the view's adjustments (tn_game_colour): the night planet's darkened view
//   (brightness 0.72, contrast 1.12) showed its moon more than twice as dark as the game does.
// - Behind the horizon's glow of the modern look (sky.gdshader, HORIZON_GLOW): the glow is added over the picture and
//   the picture dims towards the horizon, as the stars fade into the glow. Drawn over the glow as it was, the moon's
//   dark side was darker than the sky around it: a ball hanging in front of the haze. The old school look has no
//   glow: the picture as it is, as in the game.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://tn_haze.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap;     // the palette's values (sRGB), alpha 0 outside the picture
uniform vec3 haze : source_color = vec3(0.0);     // the sky's haze colour, modern, desat, gain: as sky.gdshader's
uniform bool modern = false;
uniform float desat = 1.0;
uniform float gain = 1.0;
const float HORIZON_GLOW = 0.3;                   // sky.gdshader's
const float LOW_DIM = 0.55;                       // the share of the picture's light left at the horizon (modern look)

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(MAIN_CAM_INV_VIEW_MATRIX[0], MAIN_CAM_INV_VIEW_MATRIX[1],
			MAIN_CAM_INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 c = texture(tex, UV);
	vec3 col = tn_game_colour(c.rgb);
	if (modern) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float s = smoothstep(0.0, 0.18, normalize(wp - CAMERA_POSITION_WORLD).y);   // the sky's own: all glow at
		vec3 glow = haze * HORIZON_GLOW * (1.0 - s);                                  // the horizon, none 10 degrees up
		glow = mix(vec3(dot(glow, vec3(0.299, 0.587, 0.114))), glow, desat) * gain;
		col = col * mix(LOW_DIM, 1.0, s) + glow;
	}
	ALBEDO = col;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}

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

uniform sampler2D tex : filter_linear_mipmap, repeat_disable;   // the palette's values (sRGB), alpha 0 outside the picture
// (not repeated: the picture's bottom rows showed as a thin line over its top)
uniform vec3 haze : source_color = vec3(0.0);     // the sky's haze colour, modern, desat, gain: as sky.gdshader's
uniform bool modern = false;
uniform float desat = 1.0;
uniform float gain = 1.0;
const float HORIZON_GLOW = 0.3;                   // sky.gdshader's
const float LOW_DIM = 0.55;                       // the share of the picture's light left at the horizon (modern look)

// Geometry (a 1 x 1 quad, viewer.gd _sky_items_place): size = the picture's width and height in tangent units, at
// dist. game_place (live): placed in the main camera's view as the game's routine does (EN 0x2A80FC): its middle at
// fx tan(azimuth - heading) across and fy (tan(elevation - pitch) + drop) down from the view's centre (drop: the
// list's pictures, (eye's height + 64) / 384; 0 for the one on the light's side), in pixels of the game's
// 320x400 display whose 3D draws fx and fy times 1.1 per unit of tangent (0x29EB6F): 1 / 1.1 of those tangents
// here; not drawn more than 0x3000 (67.5 deg) to the side. Else (the map viewer): a billboard where the node is.
// pinned (live, the default): held at one place in the sky instead. The game's routine works in the screen's frame
// with a focal length 1.1 times shorter than its 3D's: as the view turns or tilts, its pictures slide against the
// ground and, here, against the stars (measured: the night planet's moon 1 to 3 degrees among the stars in a 30
// degree tilt, the Earth 1.3 degrees against the moon base in a 24 degree turn). Pinned, the picture stays in the
// direction the game shows it in when the view is level and turned to it, for an eye standing at the mission's drop
// zone (viewer.gd gives that height's drop: with the eye's own height the picture went down each time the player
// jumped or climbed, 4 degrees for 30 units), at the game's size anywhere on the screen; away from the view's middle
// or from the drop zone's height it is then up to a few degrees from where the game draws it.
uniform bool game_place = false;
uniform bool pinned = true;
uniform vec2 size = vec2(0.29, 0.28);
uniform float dist = 2400.0;
uniform vec2 dir = vec2(0.0);                     // azimuth (Godot: from +x towards +z), elevation (up), radians
uniform float drop = 0.0;
const float GAME_K = 1.1;
const float SIDE_MAX = 1.1780972;                 // 0x3000

void vertex() {
	if (game_place && pinned) {
		mat4 c = MAIN_CAM_INV_VIEW_MATRIX;
		vec3 w = vec3(cos(dir.x), (tan(dir.y) - drop) / GAME_K, sin(dir.x));   // its direction in the world
		vec3 v = vec3(dot(w, c[0].xyz), dot(w, c[1].xyz), dot(w, c[2].xyz));   // ... and in the view
		MODELVIEW_MATRIX = VIEW_MATRIX * c;
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
		if (v.z < -0.2 * length(v)) {                 // (in front, up to 78 degrees from the view's axis)
			VERTEX = (vec3(v.xy / -v.z, -1.0) + vec3(VERTEX.xy * size, 0.0)) * dist;
		} else {
			VERTEX = vec3(0.0, 0.0, dist);            // behind the eye: nothing drawn
		}
	} else if (game_place) {
		mat4 c = MAIN_CAM_INV_VIEW_MATRIX;
		vec2 right = normalize(c[0].xz);              // (the camera does not roll: its x axis stays level)
		vec2 fwd = vec2(right.y, -right.x);
		float pitch = asin(clamp(-c[2].y, -1.0, 1.0));
		vec2 d = vec2(cos(dir.x), sin(dir.x));
		float side = atan(dot(d, right), dot(d, fwd));
		float up = dir.y - pitch;
		MODELVIEW_MATRIX = VIEW_MATRIX * c;
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
		if (abs(side) < SIDE_MAX && abs(up) < 1.48) {
			VERTEX = (vec3(tan(side), tan(up) - drop, -GAME_K) + vec3(VERTEX.xy * size * GAME_K, 0.0)) * (dist / GAME_K);
		} else {
			VERTEX = vec3(0.0, 0.0, dist);            // behind the eye: nothing drawn
		}
	} else {
		VERTEX.xy *= size * dist;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(MAIN_CAM_INV_VIEW_MATRIX[0], MAIN_CAM_INV_VIEW_MATRIX[1],
				MAIN_CAM_INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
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

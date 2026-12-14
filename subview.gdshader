// A HUD side view (live mode): Godot's render of the squadmate's / probe's camera, with the game's infrared ramp when
// its IR view is on (as infrared.gdshader), and the old school look when it is on (as oldschool.gdshader).
shader_type canvas_item;

uniform bool ir = false;
// the game's HUD (palette index in red, as sent by the bridge) and this view's frame in its 320 x 400 screen: where
// the game draws over its small view this view lets the HUD through: a tooltip (black, index 0, with green letters
// next to it), the game's mouse cursor and, in the top label_rows rows, the game's labels (indices label_a / label_b: the probe's compass,
// lavender letters with a dark blue outline; the target camera's red name)
uniform sampler2D hud : filter_nearest;
uniform vec4 frame = vec4(0.0, 0.0, 320.0, 400.0);
uniform float label_rows = 0.0;
uniform float label_a = 47.0;
uniform float label_b = 59.0;
// and anywhere in the frame, the game's index alert (the drone's red messages; -1: none)
uniform float alert = -1.0;
// the drone panel's button bar: in the frame's bottom bar_rows rows, the game's bar (its fill 0x26, its labels 0x1D)
// let through in the columns where the fill reaches the frame's last row (none: the game drew no bar there)
uniform float bar_rows = 0.0;
// old school (F12): the game's pixel grid of this small view (one cell per pixel of its 320 x 400 screen, or the
// finer grid the player picked, viewer.gd old_sharp: cells across and down the view) and the planet's palette
uniform bool old = false;
uniform vec2 grid = vec2(0.0);
uniform sampler2D pal_tex : filter_nearest;
uniform int first_index = 17;
// the 360 view's panels: the camera's picture turned over, left to right (a mirror's)
uniform bool mirror = false;

float idx(vec2 p) {
	return floor(texture(hud, p / vec2(320.0, 400.0)).r * 255.0 + 0.5);
}

// The game's black (index 0) is let through only inside a tooltip: a black box framed by lines of index tip_edge (the
// HUD's green, 0x84), a framing line found within TIP_W columns on its left and right and TIP_H rows above and below
// (its inside next to it black). Any black before (13/12/2026: "the crates glitch in the target camera"): the game's
// own 3D under the panel has it too, a crate's dark faces, and its low, late picture showed through Uplink's view in
// black blocks. tip_edge < 0: any black, as before
uniform float tip_edge = 132.0;
const int TIP_W = 200;
const int TIP_H = 48;

bool tip_line(vec2 q, vec2 along, vec2 inward) {
	return idx(q) == tip_edge && idx(q + inward) == 0.0 && idx(q + along) == tip_edge && idx(q - along) == tip_edge;
}

// a black pixel within 2 of the game's text in this view (the drone's red messages, the compass letters in the top
// label_rows rows): the letters' own outline, let through as before 13/12 (14/12/2026: "DRONE RECALLED" and the
// compass cut). Not a crate's dark face: those are not next to these indices
bool near_text(vec2 p) {
	for (int dy = -2; dy <= 2; dy++) {
		for (int dx = -2; dx <= 2; dx++) {
			vec2 q = p + vec2(float(dx), float(dy));
			float k = idx(q);
			if (alert >= 0.0 && k == alert) {
				return true;
			}
			if (q.y < frame.y + label_rows && (k == label_a || k == label_b)) {
				return true;
			}
		}
	}
	return false;
}

bool over(vec2 p) {
	if (idx(p) != 0.0) {
		return false;
	}
	if (tip_edge < 0.0 || near_text(p)) {
		return true;
	}
	bool l = false;
	bool r = false;
	for (int i = 1; i <= TIP_W && !(l && r); i++) {
		vec2 o = vec2(float(i), 0.0);
		l = l || tip_line(p - o, vec2(0.0, 1.0), vec2(1.0, 0.0));
		r = r || tip_line(p + o, vec2(0.0, 1.0), vec2(-1.0, 0.0));
	}
	if (!(l && r)) {
		return false;
	}
	bool u = false;
	bool d = false;
	for (int i = 1; i <= TIP_H && !(u && d); i++) {
		vec2 o = vec2(0.0, float(i));
		u = u || tip_line(p - o, vec2(1.0, 0.0), vec2(0.0, 1.0));
		d = d || tip_line(p + o, vec2(1.0, 0.0), vec2(0.0, -1.0));
	}
	return u && d;
}

bool cursor(vec2 p) {
	// the game's mouse cursor, marked by the bridge (HUD alpha 254)
	return abs(texture(hud, p / vec2(320.0, 400.0)).g * 255.0 - 254.0) < 0.5;
}

vec3 ramp(float l) {
	const vec3 C[6] = {vec3(0.0), vec3(155.0, 75.0, 0.0) / 255.0, vec3(255.0, 139.0, 27.0) / 255.0,
			vec3(255.0, 171.0, 87.0) / 255.0, vec3(255.0, 207.0, 155.0) / 255.0, vec3(1.0)};
	const float T[6] = {0.0, 0.22, 0.42, 0.62, 0.82, 1.0};
	for (int i = 1; i < 6; i++) {
		if (l <= T[i]) {
			return mix(C[i - 1], C[i], (l - T[i - 1]) / (T[i] - T[i - 1]));
		}
	}
	return C[5];
}

vec3 nearest(vec3 c) {
	// nearest palette colour in luma / chroma, the hue weighing twice (as oldschool.gdshader)
	vec3 cy = vec3(dot(c, vec3(0.299, 0.587, 0.114)), 0.0, 0.0);
	cy.y = (c.b - cy.x) * 0.564;
	cy.z = (c.r - cy.x) * 0.713;
	float best = 1e9;
	vec3 out_col = c;
	for (int i = first_index; i < 256; i++) {
		vec3 p = texelFetch(pal_tex, ivec2(i, 0), 0).rgb;
		float py = dot(p, vec3(0.299, 0.587, 0.114));
		vec3 e = cy - vec3(py, (p.b - py) * 0.564, (p.r - py) * 0.713);
		float d = dot(e * e, vec3(1.0, 2.0, 2.0));
		if (d < best) {
			best = d;
			out_col = p;
		}
	}
	return out_col;
}

void fragment() {
	vec2 p = frame.xy + UV * frame.zw;
	if (over(p) || over(p + vec2(1.0, 0.0)) || over(p - vec2(1.0, 0.0)) || over(p + vec2(0.0, 1.0)) || over(p - vec2(0.0, 1.0))) {
		discard;
	}
	if (cursor(p)) {
		discard;
	}
	if (alert >= 0.0 && idx(p) == alert) {
		discard;
	}
	if (p.y >= frame.y + frame.w - bar_rows) {
		float k = idx(p);
		if ((k == 38.0 || k == 29.0) && idx(vec2(p.x, frame.y + frame.w - 0.5)) == 38.0) {
			discard;
		}
	}
	if (p.y < frame.y + label_rows) {
		float k = idx(p);
		if (k == label_a || k == label_b) {
			discard;
		}
	}
	vec3 c;
	vec2 uv = mirror ? vec2(1.0 - UV.x, UV.y) : UV;
	if (old) {
		// each cell the mean of what it covers, then the nearest colour of the planet's palette
		vec2 g = grid.x > 0.0 ? grid : frame.zw;
		vec2 cell = min(floor(uv * g), g - 1.0);
		vec2 spread = 0.25 * smoothstep(vec2(1.0), vec2(1.5), vec2(textureSize(TEXTURE, 0)) / g);
		c = vec3(0.0);
		for (int k = 0; k < 4; k++) {
			vec2 o = 0.5 + (vec2(float(k & 1), float(k >> 1)) * 2.0 - 1.0) * spread;
			c += texture(TEXTURE, (cell + o) / g).rgb;
		}
		c = nearest(c * 0.25);
	} else {
		c = texture(TEXTURE, uv).rgb;
	}
	if (ir) {
		c = ramp(clamp(dot(c, vec3(0.299, 0.587, 0.114)) * 1.15, 0.0, 1.0));
	}
	COLOR = vec4(c, 1.0);
}

// Real smoke (an extra: fx_smoke.gd). One soft billow per instance, facing the camera: a round puff whose edge is
// eaten by a slowly rolling noise, lit from the sun's side like a ball, fading where it meets the ground and as the
// eye enters it (a veil over the whole view stands for those: fx_smoke.gd). Instance colour: rgb its tint, a its
// opacity; custom data: x its seed, y its age (s), z how much it turns.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
#include "res://tn_haze.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 sun_view = vec3(0.3, 0.8, 0.5);    // towards the sun, in the camera's space
uniform vec3 lit = vec3(0.86);                  // the smoke in full light, and in its own shade (linear)
uniform vec3 shade = vec3(0.34);
uniform vec4 ir_veil = vec4(0.0);
varying vec4 col;
varying vec3 data;
varying float soft;
varying float vz;

void vertex() {
	vec3 o = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	float d = length(o);
	col = COLOR;
	data = INSTANCE_CUSTOM.xyz;
	col.a *= smoothstep(0.35 * s, 0.95 * s, d);     // the eye inside it: the veil's work
	soft = s * 0.45;
	vec3 v = o + vec3(VERTEX.xy * s, 0.0);
	vz = -v.z;
	POSITION = col.a < 0.004 ? vec4(2.0, 2.0, 2.0, 1.0) : PROJECTION_MATRIX * vec4(v, 1.0);
}

float sm_hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float sm_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(sm_hash(i), sm_hash(i + vec2(1.0, 0.0)), f.x), mix(sm_hash(i + vec2(0.0, 1.0)), sm_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	p.y = -p.y;
	float ca = cos(data.z * data.y);
	float sa = sin(data.z * data.y);
	vec2 q = mat2(vec2(ca, sa), vec2(-sa, ca)) * p;
	float r = length(p);
	// its lumps: three or four across it, rolling slowly; smaller ones on them
	vec2 nuv = q * 1.7 + vec2(data.x * 37.0, data.x * 61.0 - data.y * 0.10);
	float n = sm_noise(nuv);
	float n2 = sm_noise(nuv * 2.6 + vec2(3.1, data.y * 0.16));
	float body = r + (n - 0.5) * 0.62 + (n2 - 0.5) * 0.26;
	float dens = (1.0 - smoothstep(0.42, 0.86, body)) * (1.0 - smoothstep(0.86, 1.0, r));
	if (dens * col.a < 0.004) {
		discard;
	}
	// lit like a ball with those lumps on it: bright on the sun's side and on top, its own shade under it
	float z = sqrt(max(0.0, 1.0 - min(r * r, 1.0)));
	vec3 nrm = normalize(vec3(p * 0.9 + (vec2(n, n2) - 0.5) * 1.1, z * 0.8 + 0.2));
	float light = dot(nrm, normalize(sun_view)) * 0.55 + 0.45;
	light = clamp(light + (n - 0.5) * 0.35 + p.y * 0.12, 0.0, 1.0);
	vec3 c = mix(shade, lit, light * light * (3.0 - 2.0 * light)) * col.rgb;
	// soft against whatever is behind (the ground, a wall)
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float behind = -vp.z / vp.w - vz;
	ALBEDO = c;
	ALPHA = dens * col.a * clamp(behind / soft, 0.0, 1.0);
	if (ir_veil.a > 0.5 && tn_ir > 0.5) {
		ALBEDO = tn_game_colour(ir_veil.rgb);
	}
}

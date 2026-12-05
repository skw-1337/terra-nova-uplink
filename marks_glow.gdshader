// A laser's line while it is hot (fx_marks.gd, the second pass of marks.gdshader on the same boxes): the ground it
// has just cut glows bright orange, then cools to a dull red and goes out in a few seconds, leaving the scorch
// (marks.gdshader). Added light: only the laser's lines (kind 1) and the spots where its beam ended (kind 4), only while they are young.
shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://tn_haze.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float now = 0.0;
uniform float cool = 4.5;           // s from white-orange to nothing

varying flat vec4 mark;
varying flat mat4 to_box;
varying flat float widen;

float gl_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float gl_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(gl_hash(i), gl_hash(i + vec2(1.0, 0.0)), f.x), mix(gl_hash(i + vec2(0.0, 1.0)), gl_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	mark = INSTANCE_CUSTOM;
	to_box = inverse(MODEL_MATRIX);
	widen = 1.0;
	int k = int(INSTANCE_CUSTOM.x + 0.5);
	if ((k != 1 && k != 4) || now - INSTANCE_CUSTOM.y > cool) {
		VERTEX = vec3(0.0);                              // not a laser's, or cold: nothing to draw
	} else if (k == 1) {
		vec3 c = MODEL_MATRIX[3].xyz;
		vec3 up = normalize(MODEL_MATRIX[1].xyz);
		vec3 tc = CAMERA_POSITION_WORLD - c;
		float d = length(tc);
		float graze = max(abs(dot(up, tc / max(d, 1e-4))), 0.05);
		float px = d * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		widen = max(1.0, 1.0 * px / (graze * length(MODEL_MATRIX[2].xyz)));
		VERTEX.z *= widen;
	}
}

void fragment() {
	float age = now - mark.y;
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 wp = (INV_VIEW_MATRIX * vec4(vp.xyz / vp.w, 1.0)).xyz;
	vec3 b = (to_box * vec4(wp, 1.0)).xyz;
	vec2 q = b.xz * 2.0;
	float fw = clamp(fwidth(q.y), 1e-4, 4.0 * widen);
	if (age < 0.0 || age > cool || abs(b.x) > 0.5 || abs(b.y) > 0.5 || abs(b.z) > 0.5 * widen) {
		discard;
	}
	// the heat: all of it at once, half gone in the first second, the embers last (each place at its own pace)
	float n = gl_noise(wp.xz * 22.0 + mark.z);
	float heat = pow(1.0 - age / cool, 2.2 + 1.6 * n);
	float core = 0.2 + 0.2 * n;
	float line = (1.0 - smoothstep(core * 0.3, core + max(fw, 0.1), abs(q.y))) * min(1.0, 2.0 * core / fw);
	float halo = (1.0 - smoothstep(0.1, 1.0, abs(q.y))) * 0.35 * (1.0 - smoothstep(0.3, 0.8, fw));
	if (int(mark.x + 0.5) == 4) {                      // the spot where the beam ended: round
		float r = length(q);
		line = 1.0 - smoothstep(0.15 + 0.2 * n, 0.75, r);
		halo = (1.0 - smoothstep(0.2, 1.0, r)) * 0.35;
	}
	// hot: yellow-white in the core, orange, then a dull red as it cools
	vec3 col = mix(vec3(0.75, 0.1, 0.02), vec3(1.0, 0.5, 0.08), smoothstep(0.15, 0.7, heat));
	col = mix(col, vec3(1.0, 0.85, 0.45), smoothstep(0.75, 1.0, heat) * line);
	float flick = 0.85 + 0.15 * gl_noise(wp.xz * 40.0 + now * 6.0);
	float a = (line * 1.4 + halo * heat) * heat * flick / max(1.0, widen * 0.8);
	// embers: grains of the cut ground that stay lit a little longer than the line, and wink out one by one
	float grain = gl_noise(wp.xz * 70.0 + mark.z * 3.0);
	float life = 1.0 - age / cool;
	float ember = smoothstep(0.78, 0.9, grain) * smoothstep(0.0, 0.25, life - 0.55 * gl_noise(wp.xz * 31.0)) * (1.0 - smoothstep(0.2, 0.9, abs(q.y)));
	if (int(mark.x + 0.5) == 4) {
		ember *= 1.0 - smoothstep(0.3, 0.9, length(q));
	}
	col = mix(col, vec3(1.0, 0.45, 0.1), clamp(ember, 0.0, 1.0) * (1.0 - line * heat));
	a = max(a, ember * 0.9 * (1.0 - smoothstep(1.5, 4.0, widen)));
	a *= 1.0 - smoothstep(0.6, 1.0, abs(b.y) * 2.0);
	ALBEDO = col * clamp(a, 0.0, 1.6);
	if (tn_ir > 0.5) {
		// infrared: heat is what that view shows. The cut ground stands out white, and stays warm to the end
		float warm = pow(1.0 - age / cool, 0.8);
		ALBEDO = vec3(0.95, 0.95, 0.88) * clamp((line + halo * 0.7) * warm / max(1.0, widen * 0.8), 0.0, 1.2);
	}
}

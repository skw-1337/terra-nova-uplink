// Water, as the game draws it (0x2B219C, 0x2A84A4, span loop 0x32E145): over the ground mesh itself (it follows its
// slopes: no water level), on the water tiles of the planet (RESPLNT 40 / 43 / 67 / 69 / 72) and there only on their
// water texels (palette 162-175: the shore is the tile's own picture). Such a texel takes no ground light: the screen
// mirrored about a row just above the horizon, each colour index jittered by a pixel, faded by its screen row
// towards the planet's water tint.
// Modern look (old school off): the sky mirrored on moving waves instead (sky_common), on the same texels.
// One material per ground grid (its tile map), drawn over the water cells of that grid (Terrain.build: only).
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://sky_common.gdshaderinc"
#include "res://tn_haze.gdshaderinc"

uniform sampler2DArray tiles : source_color, filter_nearest, repeat_disable;
uniform sampler2DArray water_mask : filter_nearest, repeat_disable;   // palette index - 161 on water texels, else 0
uniform sampler2D tilemap : filter_nearest, repeat_disable;
uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform vec2 origin;
uniform float step_size;
uniform float grid_n;
uniform vec3 tint = vec3(0.314, 0.502, 0.627);   // the game's 0..255 / 255 (sRGB): (80, 128, 160) for RESPLNT 40 byte 1 = 0
uniform bool plain = false;                // infrared: the water tiles drawn as plain ground (the ground under it)
uniform float view_rows = 200.0;           // the game's screen height, for its 1-pixel steps (400 under the HUD)
// the game's 3D window in the window (shares of its height; --hud: rows of the 320 x 400 screen): a mirrored row
// above its top takes the texel's own colour, and the fade ends at its bottom (the game's canvas)
uniform float view_top = 0.0;
uniform float view_bottom = 1.0;
// modern look
uniform bool modern = false;
// a real mirror (fx_mirror.gd): the world drawn from under the water's plane at mirror_y, upside down, no sky (a 0)
uniform sampler2D mirror_tex : filter_linear, repeat_disable;
uniform bool has_mirror = false;
uniform float mirror_y = 0.0;
uniform sampler2D clouds : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D clouds_soft : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_clouds = true;
uniform vec3 haze : source_color = vec3(0.7, 0.76, 0.84);
uniform vec3 light : source_color = vec3(0.91, 0.94, 0.97);
uniform float cloud_px = 44.0;
uniform float cloud_par = 1.0;
uniform vec2 cloud_off = vec2(0.0);
uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7);
uniform float desat = 1.0;
uniform vec3 water_far : source_color = vec3(0.41, 0.54, 0.5);   // the mean colour of the water texels
// live, old school: the fade's result snapped to a palette colour as the game's fade tables are (0x2F1C64 builds them
// through the 2D library's inverse palette: the nearest colour in RGB, 5 bits a channel), and not hazed again
uniform sampler2D pal_tex : filter_nearest;   // 256 x 1, the planet's palette
uniform bool has_pal = false;
// old school, ripples (on unless the viewer says otherwise): the game's mirror and fade, but moved by slow crossing
// waves instead of a fresh random pixel of jitter per colour each frame, and towards the eye 2.7's water (the sky's
// clouds on those waves over a deep blue), row by row of the fade. The
// game's look alone (off) was a flat band of the tint that crawled as the view moved (2.8 beta 1, a tester); it is
// the Original graphics preset's, as the game of 1996 has no ripples (viewer.gd water_ripples).
uniform bool ripples = true;
uniform vec3 deep : source_color = vec3(0.08, 0.2, 0.4);
uniform float cloud_scale = 0.22;
global uniform float tn_time;              // seconds, the viewer's clock (it stops in the photo mode)
// The screen's mirror about the horizon (both looks' "the game's mirror" below) along the horizon's own line on the
// screen, not along the screen's rows: the camera rolled (the photo mode's Q / E) turned the reflection with the
// screen, the hills mirrored across a level line that no longer was the horizon (on unless TN_ROLL_HORIZON=0, viewer.gd
// sets tn_roll_fix; with no roll the same as before).
global uniform float tn_roll_fix;

varying vec3 wpos;
varying vec2 g;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	g = (wpos.xz - origin) / step_size;
	// a hair nearer the eye than the ground it lies on (the same triangles)
	vec3 to_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
	VERTEX += normalize(to_cam) * min(0.02, length(to_cam) * 0.001);
}

vec3 to_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// the horizon on the screen, in FRAGCOORD's pixels: p0 the point straight ahead on it, dir its direction (1, 0 when the
// camera does not roll, or with the fix off); hd the level direction ahead
void horizon_line(mat4 inv_view, mat4 view, mat4 proj, vec2 vp, out vec2 p0, out vec2 dir) {
	vec3 fwd = -inv_view[2].xyz;
	vec3 hd = normalize(vec3(fwd.x, 0.0, fwd.z) + vec3(1e-6, 0.0, 0.0));
	vec4 hp = proj * (view * vec4(hd, 0.0));
	p0 = (0.5 + 0.5 * hp.xy / hp.w) * vp;
	dir = vec2(1.0, 0.0);
	if (tn_roll_fix > 0.5) {
		vec3 rt = normalize(cross(hd, vec3(0.0, 1.0, 0.0)));           // level, to the right
		vec4 hq = proj * (view * vec4(normalize(hd + 0.2 * rt), 0.0));
		vec2 e = (0.5 + 0.5 * hq.xy / hq.w) * vp - p0;
		dir = length(e) > 1e-3 ? normalize(e) : dir;
	}
}

// a point of the screen into the horizon's frame (x along it, y across it, down; about p0) and back
vec2 to_horizon(vec2 p, vec2 p0, vec2 dir) {
	vec2 q = p - p0;
	return p0 + vec2(dot(q, dir), dot(q, vec2(-dir.y, dir.x)));
}

vec2 from_horizon(vec2 p, vec2 p0, vec2 dir) {
	vec2 q = p - p0;
	return p0 + dir * q.x + vec2(-dir.y, dir.x) * q.y;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 cell = clamp(floor(g), vec2(0.0), vec2(grid_n - 2.0));
	vec2 f = clamp(g - cell, 0.0, 0.9999);
	vec4 t = texture(tilemap, (cell + 0.5) / grid_n);
	float tile = floor(t.r * 255.0 + 0.5);
	int rot = int(floor(t.g * 255.0 + 0.5));
	vec2 uv = f;
	if (rot == 1) {
		uv = vec2(f.y, 1.0 - f.x);
	} else if (rot == 2) {
		uv = 1.0 - f;
	} else if (rot == 3) {
		uv = vec2(1.0 - f.y, f.x);
	}
	float idx = floor(texture(water_mask, vec3(uv, tile)).r * 255.0 + 0.5);
	if (idx < 0.5 || plain) {
		discard;
	}
	vec3 own = texture(tiles, vec3(uv, tile)).rgb;
	if (modern) {
		vec3 v = normalize(wpos - CAMERA_POSITION_WORLD);
		float dist = length(wpos - CAMERA_POSITION_WORLD);
		vec2 sm = tn_waves(wpos.xz, tn_time, dist);
		vec3 nm = normalize(vec3(-sm.x, 1.0, -sm.y));
		vec3 rm = reflect(v, nm);
		rm.y = max(rm.y, 0.07);
		vec3 skym = tn_sky(rm, wpos, clouds_soft, has_clouds, light, haze, cloud_px, cloud_par, cloud_off, vec3(0.0, -1.0, 0.0));
		skym = mix(vec3(dot(skym, vec3(0.299, 0.587, 0.114))), skym, desat);
		float fm = 0.04 + 0.96 * pow(1.0 - clamp(dot(-v, nm), 0.0, 1.0), 5.0);
		float km = clamp(0.2 + 0.55 * fm, 0.0, 0.75);
		ALBEDO = water_far * 0.5 * (1.0 - km) + skym * mix(vec3(1.0), water_far * 1.6, 0.35) * km +
				vec3(1.0, 0.95, 0.85) * pow(max(dot(rm, sun_dir), 0.0), 900.0) * 1.2;
		// 2.8: the hills on the far shore mirrored too, as the old school water has them (the game's mirror about the
		// horizon's row, moved by the waves), strongest at the horizon and gone some 50 rows of the game's window below
		// it; where that row shows the sky, it is the sky the waves already mirror
		vec2 p0;
		vec2 hdir;
		horizon_line(INV_VIEW_MATRIX, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE, p0, hdir);
		float px = VIEWPORT_SIZE.y / 200.0;
		float h = p0.y;
		vec2 fh = to_horizon(FRAGCOORD.xy, p0, hdir);   // (along the horizon's line: the camera may roll)
		float below = (fh.y - h) / px;
		vec2 src = from_horizon(vec2(fh.x, 2.0 * h - fh.y) + sm * vec2(30.0, 60.0) * px * clamp(below / 12.0, 0.15, 1.0), p0, hdir);
		ALBEDO = tn_haze(ALBEDO, wpos, CAMERA_POSITION_WORLD, CAMERA_VISIBLE_LAYERS);   // (here: the mirrored hills have theirs)
		// (the mirror has only what the view shows: as the horizon nears the top of the view in a nod down, it goes
		// out little by little, all of it together; before, it was cut row by row and gone at once: "inconsistent")
		float room = (h - view_top * VIEWPORT_SIZE.y) / px;
		if (has_mirror && abs(wpos.y - mirror_y) < 0.3) {
			vec2 muv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + sm * vec2(0.05, 0.16) * clamp(below / 12.0, 0.15, 1.0);
			vec4 mm = texture(mirror_tex, clamp(muv, vec2(0.002), vec2(0.998)));
			ALBEDO = mix(ALBEDO, tn_game_colour(mm.rgb) * 0.92, mm.a * clamp(0.55 + 0.45 * fm, 0.0, 0.9));
		} else if (below > 0.0 && room > 4.0) {
			vec3 hills = texture(screen, clamp(src, vec2(0.5, view_top * VIEWPORT_SIZE.y + 0.5), VIEWPORT_SIZE - 0.5) / VIEWPORT_SIZE).rgb;
			float mk = (1.0 - smoothstep(10.0, 55.0, below)) * clamp(0.55 + 0.45 * fm, 0.0, 0.9) * smoothstep(4.0, 45.0, room);
			ALBEDO = mix(ALBEDO, hills * 0.92, mk);
		}
	} else {
		// the mirror row H: the horizon's row less one row of the game's window (the game's camera has no roll; a rolled
		// one here: the same along the horizon's line, fc in its frame)
		vec2 p0;
		vec2 hdir;
		horizon_line(INV_VIEW_MATRIX, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE, p0, hdir);
		float px = VIEWPORT_SIZE.y / view_rows;                   // screen pixels per pixel of the game's window
		float h = p0.y - px;                                      // (FRAGCOORD: rows down from the top)
		vec2 fc = to_horizon(FRAGCOORD.xy, p0, hdir);
		// each of the 14 colour indices gets its own pixel of jitter (-1, 0, 1 on both axes), drawn again each frame
		float frame = floor(tn_time * 30.0);
		vec2 jit = floor(vec2(hash(vec2(idx, frame)), hash(vec2(idx + 17.0, frame))) * 3.0) - 1.0;
		// ripples: the slope of a few crossing waves on the water itself (2.7's), slow and smooth
		vec2 wp = wpos.xz;
		vec2 gr = 0.03 * vec2(cos(wp.x * 1.7 + tn_time * 1.3) + 0.6 * cos((wp.x + wp.y) * 2.9 - tn_time * 1.9),
				cos(wp.y * 2.1 - tn_time * 1.1) + 0.5 * cos((wp.x - wp.y) * 3.7 + tn_time * 2.3));
		if (ripples) {
			// the reflection distorted by the waves: about a pixel and a half of the game's window across, 4 down
			jit = gr / 0.03 * vec2(0.8, 2.2);
		}
		vec2 src = from_horizon(vec2(fc.x, 2.0 * h - fc.y) + jit * px, p0, hdir);
		vec3 ps = to_srgb(own);              // (the texel's own colour: the game's value as is)
		float top = view_top * VIEWPORT_SIZE.y;
		float bot = view_bottom * VIEWPORT_SIZE.y;
		if (src.y >= top) {
			ps = clamp(tn_view_srgb(texture(screen, clamp(src, vec2(0.5), VIEWPORT_SIZE - 0.5) / VIEWPORT_SIZE).rgb), 0.0, 1.0);
		}
		float lo = h - top < (bot - top) * 0.5 ? 2.0 * h - top - px : bot;
		// ripples: the bands' edges follow the waves (up to ~3 rows of the game's window), no ruler-straight line
		float fy = ripples ? fc.y + (gr.x + gr.y) / 0.03 * px * 1.6 : fc.y;
		float kc = fy < h ? 0.0 : clamp((fy - h) * 16.0 / max(lo - h, 1.0), 0.0, 15.999);
		float k = floor(kc);
		float fk = 0.25 + 0.046875 * k;
		// ripples: the fade is continuous and broken up by the waves (+/- 1.5 of its bands): the palette's steps (blue /
		// grey-green in turn, as in the game) then follow the waves, no straight bar, no flat lower edge to the hills'
		// reflection
		float kr = clamp(kc + (gr.x - gr.y) / 0.03 * 0.9, 0.0, 15.0);
		if (ripples) {
			fk = 0.25 + 0.046875 * kr;
		}
		// out = f C + (1 - f) P (2/3 + C / 768), C and P on 0..255 (0x2F1C64), in the game's (sRGB) values: P as
		// the screen shows it (the screen texture holds it before the view's adjustments), and the result shown
		// as is (tn_game_colour; the adjustments lifted and saturated the water)
		vec3 o = fk * tint + (1.0 - fk) * ps * (2.0 / 3.0 + tint * (255.0 / 768.0));
		vec3 c27 = vec3(0.0);
		float rk = 0.0;                      // its share: none at the horizon (the game's mirror), all at the fade's end
		if (ripples) {
			// 2.7's old school water: the clouds' texture mirrored on the waves, more of it at grazing angles, over a
			// deep blue
			vec3 v = normalize(wpos - CAMERA_POSITION_WORLD);
			vec3 n = normalize(vec3(-gr.x, 1.0, -gr.y));
			vec3 r = reflect(v, n);
			r.y = max(r.y, 0.02);
			vec3 sky = haze;
			if (has_clouds) {
				sky = mix(haze, texture(clouds, r.xz / max(r.y, 0.05) * cloud_scale).rgb, smoothstep(0.0, 0.28, r.y));
			}
			float fres = 0.08 + 0.92 * pow(1.0 - clamp(dot(-v, n), 0.0, 1.0), 4.0);
			c27 = mix(deep, sky, clamp(0.15 + 0.3 * fres, 0.0, 0.42));
			// in the water's own hue (the planet's tint): its brightness kept, the sky's lavender and the deep blue's
			// purple left out (the old school pass then picks the palette's blues)
			vec3 tl = to_linear(tint);
			float lw = dot(tl, vec3(0.2126, 0.7152, 0.0722));
			c27 = mix(c27, tl * dot(c27, vec3(0.2126, 0.7152, 0.0722)) / max(lw, 0.001), 0.85);
			// the game's mirror only near the horizon (its first bands: the hills' reflection); below, 2.7's water,
			// faded in smoothly (whole bands of the palette's fade, alternating blue / grey-green as in the game,
			// drew straight bars across the waves)
			rk = smoothstep(2.0, 9.0, kr);     // (the hills' reflection lies in the first 3 or 4 bands)
		}
		if (has_pal && tn_view_bcs.w > 0.5) {
			vec3 q = (floor(clamp(o, 0.0, 0.9999) * 32.0) * 8.0 + 4.0) / 255.0;   // the inverse palette's cell
			float best = 1e9;
			vec3 bc = o;
			for (int i = 0; i < 256; i++) {
				vec3 pc = texelFetch(pal_tex, ivec2(i, 0), 0).rgb;
				vec3 e = pc - q;
				float d = dot(e, e);
				if (d < best) {
					best = d;
					bc = pc;
				}
			}
			o = bc;
		}
		// (2.7's water as 2.7 drew it, through the view's adjustments; the old school pass puts it in the palette)
		ALBEDO = mix(tn_game_colour(o), c27, rk);
	}
	if (!modern && (!has_pal || tn_view_bcs.w < 0.5)) {
		ALBEDO = tn_haze(ALBEDO, wpos, CAMERA_POSITION_WORLD, CAMERA_VISIBLE_LAYERS);
	}
}

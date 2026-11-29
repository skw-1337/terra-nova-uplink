// The game's light on a suit's limb, per colour (limb.gdshader, legs.gdshader). The game sends each palette colour of
// a limb through one row of the planet's shade table (resource 53): its greys and its greens do not darken alike (in
// a low sun the greens go much darker). One gain per row for the whole suit, weighted by how often each colour shows
// (greys dominate), left the green parts bright. Here the gains of 7 colour classes per row (viewer.gd _limb_light:
// the same classes over the palette colours the limbs use): neutral, then six hues (red, yellow, green, cyan, blue,
// magenta); each texel (filtered, in linear light) takes a blend of the classes by its own saturation and hue.
uniform vec3 light_cls[112];      // row * 7 + class (rows 0-14; row 15 and up: as they are)

// a colour's class weights: x the neutral share, y the hue bucket below (0-5), z the share of the bucket above it
vec3 limb_class(vec3 c) {
	float mx = max(c.r, max(c.g, c.b));
	float mn = min(c.r, min(c.g, c.b));
	float d = mx - mn;
	float sat = d / max(mx, 1e-4);
	float h = 0.0;
	if (d > 1e-5) {
		if (mx == c.r) {
			h = mod((c.g - c.b) / d, 6.0);
		} else if (mx == c.g) {
			h = (c.b - c.r) / d + 2.0;
		} else {
			h = (c.r - c.g) / d + 4.0;
		}
	}
	return vec3(1.0 - smoothstep(0.15, 0.35, sat), floor(h), fract(h));
}

vec3 limb_gain(vec3 c, int row) {
	vec3 w = limb_class(c);
	int k = int(w.y) % 6;
	int base = row * 7;
	vec3 hue = mix(light_cls[base + 1 + k], light_cls[base + 1 + (k + 1) % 6], w.z);
	return mix(hue, light_cls[base], w.x);
}

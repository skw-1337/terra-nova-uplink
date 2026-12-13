// Sprites seen from high up (an extra: on unless TN_STEEP_SPRITES=0, viewer.gd sets tn_steep_face). The map's
// sprites (plants, rocks: sprite.gdshader) stand upright and turn about the vertical to face the camera; looking
// straight down (Uplink's look past the game's 45 degrees, the photo mode, the map viewer) such an upright quad is seen
// edge on, a thin line. The effects (anim.gdshader: blasts, fire) stood upright on the screen, as a stand of their full
// height on its foot: from overhead a fireball lay along the ground ahead of where it was. Past STEEP_FROM radians down
// (the game's head stops at 45 degrees: nothing changes up to there) both lean back as the view does:
// - the sprite turns about its foot towards the eye by the view's angle (at most STEEP_MAX: never flat on the ground,
//   where it would fight with it), its width still across the view: from overhead it shows nearly its whole height;
// - the effect's middle comes over its foot as a ball's would (its stand seen from above), the same size on the screen.
// And the effects stand upright with the world, as the plants do, when the camera rolls (the photo mode's Q / E):
// they stayed upright on the screen, leaning against everything else.
global uniform float tn_steep_face;

const float STEEP_FROM = 0.8;          // radians down (46 degrees): from here ...
const float STEEP_FULL = 1.2;          // ... to here (69 degrees) the lean grows to the view's own angle
const float STEEP_MAX = 1.31;          // the most a sprite leans back from upright (75 degrees)

// how far down the view looks (radians), from the camera's world transform
float tn_steep_pitch(mat4 cam) {
	return asin(clamp(cam[2].y, -1.0, 1.0));
}

// the share of the lean at that angle: 0 up to STEEP_FROM, 1 from STEEP_FULL
float tn_steep_w(float p) {
	return tn_steep_face * smoothstep(STEEP_FROM, STEEP_FULL, p);
}

// a map sprite's axes (columns: across, up, out of its face), for a camera's world transform. Off (tn_steep_face 0):
// the upright quad as before, turned about the vertical only.
mat3 tn_steep_basis(mat4 cam) {
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 r = cross(up, cam[2].xyz);
	if (tn_steep_face < 0.5) {
		return mat3(normalize(r), up, normalize(cross(cam[0].xyz, up)));
	}
	// across: level, from the view's backward axis (as before); near straight down, where that one is vertical and its
	// cross product with the vertical shrinks to nothing, from its right axis, turned to the same side (rolled past 90
	// degrees the right axis points the other way: added as it was, it cancelled the first one ~87 degrees down and
	// the sprites turned about, 13/12/2026 review; straight down, r is rounding noise: left as it is)
	float k = 1.0 - smoothstep(0.0, 0.3, length(r));
	vec3 xl = vec3(cam[0].x, 0.0, cam[0].z);
	xl *= dot(xl, r) < -1e-5 ? -1.0 : 1.0;
	r = normalize(r + k * 0.05 * xl + vec3(1e-7, 0.0, 0.0));
	vec3 f = cross(up, r);               // level, the way the view faces
	float p = tn_steep_pitch(cam);
	float t = min(p, STEEP_MAX) * tn_steep_w(p);
	vec3 u = cos(t) * up + sin(t) * f;
	return mat3(r, u, cross(r, u));
}

// an effect's corner in the view: o its anchor (view space), xy the corner on its quad (units, the pixels' aspect
// applied), mid the quad's middle above the anchor (the same units); view: VIEW_MATRIX, cam: INV_VIEW_MATRIX. Off: the
// quad upright on the screen, as before.
vec3 tn_steep_effect(vec3 o, vec2 xy, float mid, mat4 view, mat4 cam) {
	if (tn_steep_face < 0.5) {
		return o + vec3(xy, 0.0);
	}
	vec3 u = (view * vec4(tn_steep_basis(cam)[1], 0.0)).xyz;    // up, leaning as the sprites do, in the view
	vec2 d = length(u.xy) > 1e-5 ? normalize(u.xy) : vec2(0.0, 1.0);
	vec3 ud = vec3(d, 0.0);                                      // its up on the screen (the world's: the roll undone)
	vec3 rd = vec3(d.y, -d.x, 0.0);
	vec3 s = mix(ud, (view * vec4(0.0, 1.0, 0.0, 0.0)).xyz, tn_steep_w(tn_steep_pitch(cam)));   // its middle: from
	return o + rd * xy.x + ud * (xy.y - mid) + s * mid;           // upright on the screen to straight above its foot
}

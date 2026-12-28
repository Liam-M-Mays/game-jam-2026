shader_type canvas_item;
// Experiment: ground styles and animated water, only in AAP-Splendor128 colours. Time comes from frame_no (48 frames a loop).
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float noise_scale = 2.0;
uniform float noise_strength = 0.85;
uniform float row_shift = -1.0;
uniform float dark_below = 0.391;
uniform float light_above = 0.613;
uniform sampler2D river_tex : filter_nearest, repeat_disable;
uniform vec2 river_origin;
uniform bool has_river = false;
uniform int ground_style = 0;
uniform int water_style = 0;
uniform int water_ramp = 0;
uniform int bank_style = 0;
uniform int frame_no = 0;
varying vec2 yard_pos;

void vertex() {
	yard_pos = VERTEX * vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy));
}
vec3 hex(int h) { return vec3(float((h >> 16) & 255), float((h >> 8) & 255), float(h & 255)) / 255.0; }
uint hashu(ivec2 p, int k) {
	uint h = uint(p.x + 32768) * 374761393u + uint(p.y + 32768) * 668265263u + uint(k) * 2246822519u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return h ^ (h >> 16u);
}
float rnd(ivec2 p, int k) { return float(hashu(p, k) & 65535u) / 65535.0; }
ivec2 fdiv(ivec2 a, ivec2 b) { return ivec2(floor(vec2(a) / vec2(b) + 0.0001)); }
float field(vec2 c) {
	vec2 sh = vec2(c.x - floor(c.y * row_shift), c.y);
	vec2 sz = vec2(textureSize(noise_tex, 0));
	return 0.5 + (texture(noise_tex, (sh / noise_scale + 0.5 + sz * 0.5) / sz).r - 0.5) * noise_strength;
}
float field2(vec2 c) { return field(c * 0.7 + vec2(613.0, 287.0)); }
int band(float v) { return v < dark_below ? 0 : (v > light_above ? 2 : 1); }
// Blades of grass: each column looks a little further down, so the edge of a tone is ragged like grass.
float blade(ivec2 p) { return floor(rnd(ivec2(p.x, int(floor(float(p.y) / 9.0))), 7) * 3.99); }
// The grid cell a pixel is in, on the 8 x 5 grid that leans right.
ivec2 cell_of(ivec2 p) {
	int y = int(floor((float(p.y) + 2.5) / 5.0));
	return ivec2(int(floor((float(p.x + p.y) + 4.0) / 8.0)), y);
}
// Small marks: 1 tuft, 2 wide tuft, 3 flower, 4 pebble. Returns the part of the mark on this pixel, or 0.
int mark(ivec2 p, float density, out int kind, out float pick) {
	ivec2 size = ivec2(11, 8);
	ivec2 b = fdiv(p, size);
	ivec2 q = p - b * size - ivec2(int(rnd(b, 1) * 7.0), int(rnd(b, 2) * 5.0));
	pick = rnd(b, 5);
	kind = 0;
	if (rnd(b, 3) > density) return 0;
	float k = rnd(b, 4);
	kind = k < 0.5 ? 1 : (k < 0.8 ? 2 : (k < 0.93 ? 3 : 4));
	if (kind == 1) return (q == ivec2(0, 0) || q == ivec2(2, 0) || q == ivec2(1, 1)) ? 1 : 0;
	if (kind == 2) return (q == ivec2(0, 1) || q == ivec2(1, 0) || q == ivec2(1, 1) || q == ivec2(3, 0) || q == ivec2(3, 1)) ? 1 : 0;
	if (kind == 3) return q == ivec2(1, 0) ? 1 : (q == ivec2(1, 1) ? 2 : 0);
	return (q == ivec2(0, 0) || q == ivec2(1, 0)) ? 1 : ((q == ivec2(1, 1) || q == ivec2(2, 1)) ? 2 : 0);
}
vec3 flower(float pick) { return pick < 0.35 ? hex(0xfff089) : (pick < 0.7 ? hex(0xf1f2ff) : hex(0xeeb59c)); }

uniform sampler2D lands_tex : repeat_enable, filter_nearest;
uniform float lands_shift = 0.0;
float land_value(vec2 c) { return fract(texture(lands_tex, (c + 512.5) / 1024.0).r + lands_shift); }

vec3 ground(ivec2 p) {
	vec2 c = vec2(p);
	float v = field(c);
	int kind; float pick; int m;
	int b = band(field(c + vec2(0.0, blade(p))));
	if (ground_style == 0) { // now
		b = band(v);
		return b == 0 ? hex(0x5e935d) : (b == 1 ? hex(0x649962) : hex(0x6fa46c));
	}
	if (ground_style == 1) { // soft: one flat green, light and dark come from how many marks there are
		m = mark(p, b == 1 ? 0.18 : 0.62, kind, pick);
		if (m > 0 && kind <= 2) return b == 2 ? hex(0x86c69a) : hex(0x486859);
		if (m > 0 && kind == 3 && b == 2) return m == 1 ? flower(pick) : hex(0x486859);
		return hex(0x5d9b79);
	}
	if (ground_style == 2) { // deep grass: two close greens, light only in the marks
		m = mark(p, b == 2 ? 0.75 : 0.32, kind, pick);
		if (m > 0 && kind <= 2) return b == 0 ? hex(0x27412d) : (b == 2 ? hex(0x61a53f) : hex(0x3d6f43));
		if (m > 0 && kind == 3 && b == 2) return m == 1 ? flower(pick) : hex(0x27412d);
		return b == 0 ? hex(0x3d6f43) : hex(0x477238);
	}
	if (ground_style == 3) { // sunny clearings: three greens, the bright grass stands a little higher
		vec3 base = b == 0 ? hex(0x3d6f43) : (b == 1 ? hex(0x477238) : hex(0x61a53f));
		if (b < 2 && band(field(c + vec2(0.0, -1.0 + blade(p + ivec2(0, -1))))) == 2) return hex(0x27412d);
		m = mark(p, 0.3, kind, pick);
		if (m > 0 && kind <= 2) return b == 0 ? hex(0x27412d) : (b == 1 ? hex(0x61a53f) : hex(0x477238));
		if (m > 0 && kind == 3 && b == 2) return m == 1 ? flower(pick) : hex(0x477238);
		return base;
	}
	if (ground_style == 4) { // one tone a cell
		ivec2 g = cell_of(p);
		vec2 mid = vec2(float(8 * g.x - 5 * g.y), float(5 * g.y));
		float w = field(mid) + (rnd(g, 9) - 0.5) * 0.08;
		m = mark(p, 0.2, kind, pick);
		if (w < 0.40) return m > 0 && kind <= 2 ? hex(0x27412d) : hex(0x3d6f43);
		if (w < 0.60) return m > 0 && kind <= 2 ? hex(0x3d6f43) : hex(0x477238);
		return m > 0 && kind <= 2 ? hex(0x477238) : hex(0x61a53f);
	}
	// 5: kinds of land in patches: woods, meadow, grass, dry grass and bare earth
	float l = land_value(c + vec2(0.0, blade(p)));
	m = mark(p, 0.5, kind, pick);
	if (l < 0.28) { // woods
		if (m > 0 && kind <= 2) return hex(0x27412d);
		if (m > 0 && kind == 4) return hex(0x673931);
		return hex(0x3d6f43);
	}
	if (l < 0.55) { // grass
		if (m > 0 && kind <= 2) return hex(0x3d6f43);
		return hex(0x477238);
	}
	if (l < 0.76) { // meadow
		if (m > 0 && kind <= 2) return hex(0x477238);
		if (m > 0 && kind == 3) return m == 1 ? flower(pick) : hex(0x477238);
		return hex(0x61a53f);
	}
	if (l < 0.93) { // dry grass
		if (m > 0 && kind <= 2) return pick < 0.5 ? hex(0xc6b858) : hex(0x61683a);
		return hex(0x939446);
	}
	if (m > 0) return kind == 4 ? (m == 1 ? hex(0xa69e9a) : hex(0x595757)) : (pick < 0.4 ? hex(0x939446) : hex(0x673931));
	return hex(0x855f39);
}

vec4 river(ivec2 p) {
	ivec2 q = p - ivec2(river_origin);
	ivec2 size = textureSize(river_tex, 0);
	if (!has_river || q.x < 0 || q.y < 0 || q.x >= size.x || q.y >= size.y) return vec4(-99.0, 0.0, 99.0, 0.0);
	return texelFetch(river_tex, q, 0);
}
// 0 darkest to 4 foam
vec3 water_color(int i) {
	if (water_ramp == 0) return hex(i <= 0 ? 0x2b4e95 : (i == 1 ? 0x2789cd : (i == 2 ? 0x42bfe8 : (i == 3 ? 0x73efe8 : 0xf1f2ff))));
	if (water_ramp == 1) return hex(i <= 0 ? 0x494182 : (i == 1 ? 0x4572e3 : (i == 2 ? 0x8aa1f6 : (i == 3 ? 0xc9d4fd : 0xf1f2ff))));
	return hex(i <= 0 ? 0x465456 : (i == 1 ? 0x64878c : (i == 2 ? 0x8ac4c3 : (i == 3 ? 0xafe9df : 0xdceaee))));
}
// Noise that changes over time and comes back to its start after 48 frames.
float boil(ivec2 p, vec2 size, int k, float turns) {
	vec2 f = vec2(p) / size;
	ivec2 i = ivec2(floor(f));
	vec2 u = fract(f);
	u = u * u * (3.0 - 2.0 * u);
	float t = float(frame_no) / 48.0 * turns;
	float a = sin(TAU * (t + rnd(i, k)));
	float b = sin(TAU * (t + rnd(i + ivec2(1, 0), k)));
	float c = sin(TAU * (t + rnd(i + ivec2(0, 1), k)));
	float d = sin(TAU * (t + rnd(i + ivec2(1, 1), k)));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// A dash carried along the river. Lanes follow the river's bends; the middle runs twice as fast as the sides.
bool dash(float s, float across, float depth, float density, int k) {
	int lane = int(floor(across / 2.0));
	if (int(floor(across)) - lane * 2 != 0) return false;
	int speed = depth > 5.0 ? 2 : 1;
	int u = int(floor(s)) - frame_no * speed + int(rnd(ivec2(lane, 0), k) * 48.0);
	int slot = int(floor(float(u) / 24.0));
	int at = u - slot * 24;
	int id = slot - int(floor(float(slot) / 2.0)) * 2;
	if (rnd(ivec2(lane, id), k + 1) > density) return false;
	return at < 4 + int(rnd(ivec2(lane, id), k + 2) * 9.0);
}
bool glint(ivec2 p, float density) {
	ivec2 b = fdiv(p, ivec2(9, 7));
	if (rnd(b, 21) > density) return false;
	ivec2 q = p - b * ivec2(9, 7) - ivec2(2 + int(rnd(b, 22) * 5.0), 2 + int(rnd(b, 23) * 3.0));
	int t = (frame_no + int(rnd(b, 24) * 48.0)) % 48;
	if (t >= 9) return false;
	int reach = (t < 3 || t >= 6) ? 0 : 1;
	return (abs(q.x) + abs(q.y)) <= reach;
}
vec3 water(ivec2 p, vec4 r) {
	float depth = r.x;
	float edge = depth + boil(p, vec2(7.0, 5.0), 31, 1.0) * 1.2;
	int tone = edge < 3.0 ? 2 : (edge < 8.0 ? 1 : 0);
	if (water_style == 0) return water_color(1); // flat blue, to compare
	if (water_style == 1) { // shimmer: pixel noise
		float n = boil(p + ivec2(p.y, 0), vec2(9.0, 3.0), 41, 1.0) + 0.6 * boil(p, vec2(5.0, 2.0), 42, 2.0);
		int t = n > 1.05 ? 3 : (n > 0.45 ? 2 : (n < -0.75 ? 0 : 1));
		return water_color(t);
	}
	if (water_style == 2) { // current: dashes carried along the river
		bool lit = dash(r.y, r.z, depth, 0.5, 51);
		bool dark = dash(r.y + 13.0, r.z + 1.0, depth, 0.5, 61);
		return water_color(lit ? 2 : (dark ? 0 : 1));
	}
	if (water_style == 3) { // lapping: foam rings that run to the shore
		int base = depth < 4.0 ? 1 : (depth < 9.0 ? 1 : 0);
		float wob = boil(p, vec2(11.0, 7.0), 71, 1.0) * 1.3;
		float ring = fract((depth + wob) / 6.0 + float(frame_no) / 24.0);
		bool on = ring < 0.17 && rnd(ivec2(int(floor(r.y / 5.0)), int(floor(depth / 6.0))), 72) < (depth < 4.0 ? 0.85 : 0.5) && depth < 11.0;
		if (on) return water_color(depth + wob < 4.0 ? 4 : 2);
		return water_color(base);
	}
	// 4: together: depth, current, foam at the shore, glints
	float lap = depth + boil(p, vec2(6.0, 5.0), 81, 1.0) * 1.1;
	if (lap < 1.6) return boil(p, vec2(5.0, 4.0), 82, 1.0) > -0.05 ? water_color(4) : water_color(3);
	if (lap > 3.0 && lap < 4.0 && boil(p, vec2(6.0, 4.0), 83, 1.0) > 0.35) return water_color(3);
	if (glint(p, 0.22) && depth > 4.0) return water_color(4);
	if (dash(r.y, r.z, depth, 0.34, 51) && depth > 2.0) return water_color(tone + 1);
	return water_color(tone);
}

void fragment() {
	ivec2 p = ivec2(floor(yard_pos + 0.0001));
	vec4 r = river(p);
	vec3 col;
	if (r.x > 0.0) {
		// The far bank is a small earth wall, as the water lies lower than the grass.
		int up = 99;
		for (int k = 1; k <= 4; k++) if (river(p - ivec2(0, k)).x <= 0.0) { up = k; break; }
		if (bank_style == 1 && up <= 2) col = hex(0x8c5b3e);
		else if (bank_style == 1 && up == 3) col = hex(0x4f342f);
		else if (bank_style == 1 && up == 4) col = water_color(0);
		else col = water(p, r);
	} else {
		col = ground(p);
		float out_by = -r.x;
		if (bank_style == 1 && out_by < 1.5) col = hex(0x27412d);
		if (bank_style == 2) { // sand
			float w = 3.0 + 1.6 * sin(float(p.x + p.y) * 0.13) + rnd(p, 91) * 1.2;
			if (out_by < w) col = out_by < 1.5 ? hex(0xc68556) : (rnd(p, 92) < 0.08 ? hex(0xfcf7be) : hex(0xe2b27e));
		}
	}
	COLOR = vec4(col, 1.0);
}

shader_type canvas_item;
// Two biomes, one colour a cell. cell_map: r 0 light or 1 dark, g water (1 runs down, 2 runs left, 3 still).
uniform sampler2D cell_map : filter_nearest, repeat_disable;
uniform vec2 yard_at;
uniform bool cell_tones = true;
uniform int depth = 1;     // how many pixels the water lies below the grass, 0 to 2
uniform bool sand = false;
uniform int frame_no = 0;
varying vec2 yard_pos;

void vertex() { yard_pos = VERTEX * vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy)); }
vec3 hex(int h) { return vec3(float((h >> 16) & 255), float((h >> 8) & 255), float(h & 255)) / 255.0; }
float rnd(ivec2 p, int k) {
	uint h = uint(p.x + 32768) * 374761393u + uint(p.y + 32768) * 668265263u + uint(k) * 2246822519u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return float((h ^ (h >> 16u)) & 65535u) / 65535.0;
}
int fdiv(int a, int b) { return int(floor(float(a) / float(b) + 0.0001)); }
ivec2 cell_no(ivec2 p) { return ivec2(fdiv(p.x + p.y + 5, 8), fdiv(p.y + 3, 5)); }
ivec2 cell_of(ivec2 c) { return ivec2(texelFetch(cell_map, clamp(c, ivec2(0), textureSize(cell_map, 0) - 1), 0).rg * 255.0 + 0.5); }
ivec2 at(ivec2 p) { return cell_of(cell_no(p)); }
bool wet(ivec2 p) { return at(p).y > 0; }
// A spot up to 2 pixels to the side and 1 up or down, a different one for each pixel. This makes every rough edge.
ivec2 jitter(ivec2 p) { return p + ivec2(int(floor(rnd(p, 1) * 5.0)) - 2, int(floor(rnd(p, 2) * 3.0)) - 1); }

vec3 water(ivec2 p, int way) {
	if (way == 3) { // still: ripples come and go in place
		ivec2 b = ivec2(fdiv(p.x, 15), fdiv(p.y, 7));
		ivec2 q = p - b * ivec2(15, 7) - ivec2(5 + int(rnd(b, 32) * 6.0), 1 + int(rnd(b, 33) * 4.0));
		int t = (frame_no + int(rnd(b, 34) * 48.0)) % 48;
		int reach = t < 5 || t >= 25 ? 1 : (t < 10 || t >= 20 ? 2 : 4);
		return rnd(b, 31) < 0.6 && t < 30 && q.y == 0 && abs(q.x) <= reach ? hex(0x42bfe8) : hex(0x2789cd);
	}
	int along = way == 2 ? -p.x : p.y;
	int across = way == 2 ? p.y : p.x + p.y;
	int wide = way == 2 ? 3 : 5;
	int lane = fdiv(across, wide);
	if (across == lane * wide + 1) {
		int u = along - frame_no + int(rnd(ivec2(lane, way), 3) * 24.0);
		int slot = fdiv(u, 24);
		int id = slot - fdiv(slot, 2) * 2;
		int n = u - slot * 24 - int(rnd(ivec2(lane, id), 6) * 14.0);
		if (n >= 0 && n < 4 + int(rnd(ivec2(lane, id), 4) * 6.0) && rnd(ivec2(lane, id), 5) < 0.6) return hex(0x42bfe8);
	}
	return hex(0x2789cd);
}
void fragment() {
	ivec2 p = ivec2(floor(yard_pos + yard_at + 0.0001));
	ivec2 c = cell_no(p);
	ivec2 cell = cell_of(c);
	vec3 col;
	if (cell.y > 0) {
		col = water(p, cell.y);
		if (sand && !wet(jitter(p)) ) col = hex(0xc68556);
		// The far bank: a darker line of grass or sand, one of earth when the water is 2 down, then a line of shadow.
		int up = 9;
		for (int k = 3; k >= 1; k--) if (!wet(p - ivec2(0, k))) up = k;
		bool dark = at(p - ivec2(0, up == 9 ? 0 : up)).x == 1;
		if (depth > 0) {
			if (up == 1) col = sand ? hex(0xb47538) : (dark ? hex(0x27412d) : hex(0x477238));
			else if (up == 2 && depth == 2) col = sand ? hex(0x8c5b3e) : hex(0x673931);
			else if (up == depth + 1) col = hex(0x2b4e95);
		}
	} else {
		int b = at(jitter(p)).y == 0 ? at(jitter(p)).x : cell.x;
		bool tone = cell_tones && rnd(c, 8) < 0.42;
		col = b == 0 ? (tone ? hex(0x5a993a) : hex(0x61a53f)) : (tone ? hex(0x37653d) : hex(0x3d6f43));
		if (sand) {
			bool near = false;
			ivec2 j = jitter(p);
			for (int k = 0; k <= 2; k++) near = near || wet(p + ivec2(k, 0)) || wet(p - ivec2(k, 0)) || wet(j + ivec2(k, 0)) || wet(j - ivec2(k, 0));
			near = near || wet(p + ivec2(0, 1)) || wet(p - ivec2(0, 1)) || wet(j + ivec2(0, 1)) || wet(j - ivec2(0, 1)) || wet(j + ivec2(0, 2)) || wet(j - ivec2(0, 2));
			if (near) col = rnd(p, 61) < 0.10 ? hex(0xf6d896) : hex(0xe2b27e);
		}
	}
	COLOR = vec4(col, 1.0);
}

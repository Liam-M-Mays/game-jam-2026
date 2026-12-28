shader_type canvas_item;
// Experiment: the ground seen from the same angle as the buildings. Each cell has a biome and a height, and higher land
// shows its front side and its right side, as a building does. cell_map: r biome, g water (1 runs down, 2 runs left, 3 still, 4 still and deep).
uniform sampler2D cell_map : filter_nearest, repeat_disable;
uniform vec2 yard_at;
uniform int cell_style = 0;  // 0 plain, 1 faint lines, 2 a tone a cell, 3 raised tiles
uniform bool terraces = true; // false: all land is one height, only the river is lower
uniform int still_style = 0; // 0 ripples, 1 rings
uniform int frame_no = 0;
varying vec2 yard_pos;
const int TALLEST = 13;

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
int height_of(ivec2 cell) {
	if (cell.y > 0) return 0;
	if (!terraces) return 5;
	return cell.x == 4 ? 2 : (cell.x == 3 ? 12 : 6);
}
int height(ivec2 p) { return height_of(cell_of(cell_no(p))); }
// kind: 0 top, 1 a little darker, 2 rim in the light, 3 shadow at the foot of a wall
vec3 land(int b, int kind) {
	if (b == 0) return hex(kind == 0 ? 0x3d6f43 : (kind == 1 ? 0x37653d : (kind == 2 ? 0x61a53f : 0x27412d)));
	if (b == 1) return hex(kind == 0 ? 0x61a53f : (kind == 1 ? 0x5a993a : (kind == 2 ? 0x8fd032 : 0x477238)));
	if (b == 2) return hex(kind == 0 ? 0x939446 : (kind == 1 ? 0x888941 : (kind == 2 ? 0xc6b858 : 0x61683a)));
	if (b == 3) return hex(kind == 0 ? 0x807b7a : (kind == 1 ? 0x767170 : (kind == 2 ? 0xa69e9a : 0x595757)));
	return hex(kind == 0 ? 0x5d9b79 : (kind == 1 ? 0x55906f : (kind == 2 ? 0x86c69a : 0x486859)));
}
vec3 wall(int b, bool front) {
	if (b == 3) return front ? hex(0x595757) : hex(0x373334);
	return front ? hex(0x8c5b3e) : hex(0x673931);
}
// Still water: small marks that come and go in place, so nothing seems to flow.
vec3 still(ivec2 p, int depth) {
	ivec2 near = cell_of(cell_no(p + ivec2(int(floor(rnd(p, 1) * 5.0)) - 2, int(floor(rnd(p, 2) * 3.0)) - 1)));
	if (near.y >= 3) depth = near.y;
	vec3 base = depth == 4 ? hex(0x2b4e95) : hex(0x2789cd);
	vec3 lit = depth == 4 ? hex(0x2789cd) : hex(0x42bfe8);
	if (still_style == 0) {
		ivec2 b = ivec2(fdiv(p.x, 15), fdiv(p.y, 7));
		if (rnd(b, 31) > 0.6) return base;
		ivec2 q = p - b * ivec2(15, 7) - ivec2(5 + int(rnd(b, 32) * 6.0), 1 + int(rnd(b, 33) * 4.0));
		int t = (frame_no + int(rnd(b, 34) * 48.0)) % 48;
		if (t >= 30) return base;
		int reach = t < 5 || t >= 25 ? 1 : (t < 10 || t >= 20 ? 2 : 4);
		if (q.y == 0 && abs(q.x) <= reach) return (t >= 10 && t < 20 && abs(q.x) <= 1) ? (depth == 4 ? hex(0x42bfe8) : hex(0x73efe8)) : lit;
		return base;
	}
	// Rings are round on the ground, so on screen they lean the way the cells do.
	for (int oy = -1; oy <= 1; oy++) for (int ox = -1; ox <= 1; ox++) {
		ivec2 b = ivec2(fdiv(p.x, 30), fdiv(p.y, 18)) + ivec2(ox, oy);
		if (rnd(b, 41) > 0.5) continue;
		vec2 d = vec2(p - b * ivec2(30, 18) - ivec2(8 + int(rnd(b, 42) * 14.0), 5 + int(rnd(b, 43) * 8.0)));
		int t = (frame_no + int(rnd(b, 44) * 48.0)) % 48;
		if (t >= 28) continue;
		float r = length(vec2(d.x + d.y, d.y * 1.6));
		if (abs(r - (1.0 + float(t) * 0.36)) < 0.62 && (t < 16 || rnd(p, 45) > float(t - 16) / 12.0)) return lit;
	}
	return base;
}
vec3 water(ivec2 p, int way) {
	if (way >= 3) return still(p, way);
	int along = way == 2 ? -p.x : p.y;
	int across = way == 2 ? p.y : p.x + p.y;
	int wide = way == 2 ? 3 : 5;
	int lane = fdiv(across, wide);
	int off = across - lane * wide;
	if (off <= 1) {
		int u = along - frame_no + int(rnd(ivec2(lane, way), 3) * 24.0);
		int slot = fdiv(u, 24);
		int id = slot - fdiv(slot, 2) * 2;
		int at = u - slot * 24 - int(rnd(ivec2(lane, id), 6) * 14.0);
		if (at >= 0 && at < 4 + int(rnd(ivec2(lane, id), 4) * 6.0) && rnd(ivec2(lane, id), 5) < 0.6) return off == 0 ? hex(0x73efe8) : hex(0x42bfe8);
	}
	return hex(0x2789cd);
}
void fragment() {
	ivec2 p = ivec2(floor(yard_pos + yard_at + 0.0001));
	ivec2 c = cell_no(p);
	ivec2 cell = cell_of(c);
	int h = height_of(cell);
	vec3 col;
	// Is this pixel on the side of higher land behind it? Look up, as a wall hangs straight down from its edge.
	int above = 0;
	ivec2 from = p;
	for (int k = 1; k <= TALLEST + 2; k++) {
		int other = height(p - ivec2(0, k));
		if (other > h && other - h >= k - 2) { above = k; from = p - ivec2(0, k); break; }
	}
	int drop = above > 0 ? height(from) - h : 0;
	if (above > 0 && above <= drop) {
		int b = cell_of(cell_no(from)).x;
		bool last_row = from.y - fdiv(from.y + 3, 5) * 5 == 1;
		bool front = last_row && height(from + ivec2(-1, 1)) <= h;
		col = above == 1 ? land(b, 3) : wall(b, front);
	} else if (cell.y > 0) {
		col = above > 0 ? hex(0x2b4e95) : water(p, cell.y);
		// Light water laps along the near bank.
		if (above == 0 && (height(p + ivec2(0, 1)) > 0 || height(p + ivec2(1, 0)) > 0)) col = rnd(ivec2(fdiv(p.x + p.y * 3, 5), fdiv(frame_no, 8) % 6), 12) < 0.7 ? hex(0x73efe8) : hex(0x42bfe8);
	} else {
		int kind = 0;
		int row = p.y - c.y * 5 + 3;                     // 0 to 4 down the cell
		int column = p.x + p.y + 5 - c.x * 8;            // 0 to 7 across it
		if (cell_style == 1 && (row == 0 || column == 0)) kind = 1;
		if (cell_style == 2) kind = rnd(c, 8) < 0.42 ? 1 : 0;
		if (cell_style == 3 && (row == 4 || column == 7)) kind = 1;
		int b = cell.x;
		if (terraces || cell_style >= 0) {
			// Two biomes of one height mix a few pixels at their edge.
			ivec2 other = cell_of(cell_no(p + ivec2(int(floor(rnd(p, 1) * 5.0)) - 2, int(floor(rnd(p, 2) * 3.0)) - 1)));
			if (other.y == 0 && height_of(other) == h) b = other.x;
		}
		col = land(b, kind);
		if (above > 0) col = land(cell.x, 3);
		else if (height(p - ivec2(0, 1)) < h || height(p - ivec2(1, 0)) < h) col = land(cell.x, 2);
	}
	COLOR = vec4(col, 1.0);
}

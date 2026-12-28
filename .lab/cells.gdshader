shader_type canvas_item;
// Experiment: the ground is one colour a cell. cell_map holds each cell's biome (r) and water (g: 1 runs down, 2 runs left).
uniform sampler2D cell_map : filter_nearest, repeat_disable;
uniform sampler2D colors : filter_nearest, repeat_disable; // row 0: biomes. Rows 1 on: the colour between two biomes.
uniform vec2 yard_at;
uniform int edge_style = 1; // 0 clean, 1 small noise, 2 small fade
uniform int water_style = 0; // 0 streaks, 1 streaks and a light edge, 2 also a bank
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
// x: biome, y: water
ivec2 cell_at(ivec2 p) {
	ivec2 c = ivec2(fdiv(p.x + p.y + 5, 8), fdiv(p.y + 3, 5));
	return ivec2(texelFetch(cell_map, clamp(c, ivec2(0), textureSize(cell_map, 0) - 1), 0).rg * 255.0 + 0.5);
}
vec3 ground(ivec2 p, int here) {
	if (edge_style == 1) {
		// A pixel near the edge sometimes takes the colour of the cell next to it.
		ivec2 to = ivec2(int(floor(rnd(p, 1) * 5.0)) - 2, int(floor(rnd(p, 2) * 3.0)) - 1);
		ivec2 other = cell_at(p + to);
		if (other.y == 0) here = other.x;
	} else if (edge_style == 2) {
		// The two pixels along an edge take the colour between the two biomes.
		ivec2 around[4] = { ivec2(2, 0), ivec2(-2, 0), ivec2(0, 1), ivec2(0, -1) };
		for (int i = 0; i < 4; i++) {
			ivec2 other = cell_at(p + around[i]);
			if (other.y == 0 && other.x != here) return texelFetch(colors, ivec2(here, other.x + 1), 0).rgb;
		}
	}
	return texelFetch(colors, ivec2(here, 0), 0).rgb;
}
vec3 water(ivec2 p, int way) {
	// A few light streaks drift with the river. That is all.
	int along = way == 2 ? -p.x : p.y;
	int across = way == 2 ? p.y : p.x + p.y;
	int lane = fdiv(across, way == 2 ? 3 : 5);
	if (across == lane * (way == 2 ? 3 : 5) + 1) {
		int u = along - fdiv(frame_no, 2) + int(rnd(ivec2(lane, way), 3) * 24.0);
		int slot = fdiv(u, 24);
		int id = slot - fdiv(slot, 2) * 2;
		int at = u - slot * 24 - int(rnd(ivec2(lane, id), 6) * 16.0);
		if (at >= 0 && at < 3 + int(rnd(ivec2(lane, id), 4) * 4.0) && rnd(ivec2(lane, id), 5) < 0.4) return hex(0x42bfe8);
	}
	return hex(0x2789cd);
}
void fragment() {
	ivec2 p = ivec2(floor(yard_pos + yard_at + 0.0001));
	ivec2 cell = cell_at(p);
	vec3 col;
	if (cell.y > 0) {
		col = water(p, cell.y);
		if (water_style >= 1) {
			bool shore = cell_at(p + ivec2(1, 0)).y == 0 || cell_at(p - ivec2(1, 0)).y == 0 || cell_at(p + ivec2(0, 1)).y == 0 || cell_at(p - ivec2(0, 1)).y == 0;
			if (shore) col = hex(0x42bfe8);
		}
		if (water_style == 2) {
			if (cell_at(p - ivec2(0, 2)).y == 0) col = hex(0x673931);
			else if (cell_at(p - ivec2(0, 3)).y == 0) col = hex(0x2b4e95);
		}
	} else col = ground(p, cell.x);
	COLOR = vec4(col, 1.0);
}

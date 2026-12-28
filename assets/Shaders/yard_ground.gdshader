shader_type canvas_item;
// The ground: every grid cell is light or dark land, in one flat colour, and some cells are a little darker.
// YardGround gives it `lands`, a picture with one pixel a cell, holding a YardGround.Land.

uniform sampler2D lands : filter_nearest, repeat_disable, hint_default_black;
// One pixel a cell again: 0 dry, 1 to 8 a river that runs that way, clockwise from right, 9 a lake. See Water.
uniform sampler2D water : filter_nearest, repeat_disable, hint_default_black;
uniform vec3 water_color : source_color = vec3(0.1529, 0.5373, 0.8039);
uniform vec3 water_light : source_color = vec3(0.2588, 0.7490, 0.9098);
// The line of shadow on the water under the far bank, and the bank itself, on light and on dark land.
uniform vec3 water_shadow : source_color = vec3(0.1686, 0.3059, 0.5843);
uniform vec3 light_bank : source_color = vec3(0.2784, 0.4471, 0.2196);
uniform vec3 dark_bank : source_color = vec3(0.1529, 0.2549, 0.1765);
// How many art pixels the water runs in a second.
uniform float water_speed = 8.0;
// Where the grid's cell (0, 0) is, in this ground's art pixels.
uniform vec2 grid_origin = vec2(0.0);
uniform vec3 light_color : source_color = vec3(0.3294, 0.5647, 0.2118);
uniform vec3 light_shade : source_color = vec3(0.2980, 0.5176, 0.1922);
uniform vec3 dark_color : source_color = vec3(0.2392, 0.4353, 0.2627);
uniform vec3 dark_shade : source_color = vec3(0.2157, 0.3961, 0.2392);
// The share of cells drawn in the darker shade of their land.
uniform float shaded_cells : hint_range(0.0, 1.0) = 0.42;
// How far the two lands mix where they meet, in art pixels to the side and up or down.
uniform ivec2 edge_noise = ivec2(2, 1);

instance uniform vec2 yard_origin = vec2(0.0);

varying vec2 yard_pos;

void vertex() {
	vec2 world_scale = vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy));
	yard_pos = VERTEX * world_scale + yard_origin;
}

// A number from 0 to 1 that is always the same for the same spot and `k`.
float random(ivec2 at, int k) {
	uint h = uint(at.x + 32768) * 374761393u + uint(at.y + 32768) * 668265263u + uint(k) * 2246822519u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return float((h ^ (h >> 16u)) & 65535u) / 65535.0;
}

// The cell an art pixel is in. Cells are 8 by 5 and each row starts 5 further left, as in Grid.CELL_STEP and ROW_LEAN.
ivec2 cell_at(ivec2 pixel) {
	return ivec2(floor((vec2(float(pixel.x + pixel.y), float(pixel.y)) + vec2(5.0, 3.0)) / vec2(8.0, 5.0) + 0.0001));
}

// 0 light, 1 dark, 2 no cell there.
int land_of(ivec2 cell) {
	return int(texelFetch(lands, clamp(cell, ivec2(0), textureSize(lands, 0) - 1), 0).r * 255.0 + 0.5);
}

// What is on the water at a cell: see `water`.
int water_of(ivec2 cell) {
	return int(texelFetch(water, clamp(cell, ivec2(0), textureSize(water, 0) - 1), 0).r * 255.0 + 0.5);
}

// Spots around a pixel that say together whether it is water, so a shore curves and has no teeth where it runs
// against the cells' lean. Shores along the cells' own sides stay straight.
const ivec2 SHORE[12] = ivec2[12](ivec2(5, 0), ivec2(-5, 0), ivec2(0, 4), ivec2(0, -4), ivec2(3, 3), ivec2(-3, -3),
		ivec2(3, -3), ivec2(-3, 3), ivec2(2, 1), ivec2(-2, -1), ivec2(2, -1), ivec2(-2, 1));

// The water a pixel shows: 0 for dry land, else as `water`.
int shore_at(ivec2 pixel) {
	int found = water_of(cell_at(pixel));
	int wet = found > 0 ? 1 : 0;
	for (int i = 0; i < 12; i++) {
		int near = water_of(cell_at(pixel + SHORE[i]));
		if (near > 0) {
			wet++;
			if (found == 0) found = near;
		}
	}
	return wet > 6 ? found : 0;
}

int divide(int a, int b) {
	return int(floor(float(a) / float(b) + 0.0001));
}

// Water that is 1 pixel lower than the land. Streaks run down a river, and marks come and go in place on a lake.
vec3 water_at(ivec2 pixel, int way) {
	int now = int(mod(TIME * water_speed, 48.0));
	if (way == 9) {
		ivec2 patch_at = ivec2(divide(pixel.x, 15), divide(pixel.y, 7));
		ivec2 mark = pixel - patch_at * ivec2(15, 7) - ivec2(5 + int(random(patch_at, 32) * 6.0), 1 + int(random(patch_at, 33) * 4.0));
		int t = (now + int(random(patch_at, 34) * 48.0)) % 48;
		int reach = t < 5 || t >= 25 ? 1 : (t < 10 || t >= 20 ? 2 : 4);
		return random(patch_at, 31) < 0.6 && t < 30 && mark.y == 0 && abs(mark.x) <= reach ? water_light : water_color;
	}
	// How far along the river's way the pixel is, and which lane of streaks it is in.
	int side = (way - 1) % 4;
	int along = side == 0 ? pixel.x : pixel.y;
	int across = side == 0 ? pixel.y : (side == 1 ? pixel.x - pixel.y : (side == 2 ? pixel.x : pixel.x + pixel.y));
	int lane_width = side == 0 ? 3 : 5;
	if (way > 4) along = -along;
	int lane = divide(across, lane_width);
	if (across != lane * lane_width + 1) return water_color;
	int moved = along - now + int(random(ivec2(lane, way), 3) * 24.0);
	int slot = divide(moved, 24);
	int id = slot - divide(slot, 2) * 2;
	int from_start = moved - slot * 24 - int(random(ivec2(lane, id), 6) * 14.0);
	bool streak = from_start >= 0 && from_start < 4 + int(random(ivec2(lane, id), 4) * 6.0);
	return streak && random(ivec2(lane, id), 5) < 0.6 ? water_light : water_color;
}

void fragment() {
	ivec2 pixel = ivec2(floor(yard_pos + 0.0001)) - ivec2(round(grid_origin));
	int land = land_of(cell_at(pixel));
	// The world ends with its last cells, so the edge has their shape.
	if (land == 2) discard;
	int way = shore_at(pixel);
	if (way > 0) {
		// Under dry land right above, a line of bank and then one of shadow.
		if (shore_at(pixel - ivec2(0, 1)) == 0) {
			COLOR.rgb = land == 1 ? dark_bank : light_bank;
		} else {
			COLOR.rgb = shore_at(pixel - ivec2(0, 2)) == 0 ? water_shadow : water_at(pixel, way);
		}
	} else {
		bool shaded = random(cell_at(pixel), 0) < shaded_cells;
		// Each pixel looks at a spot near it, so where two lands meet the edge is rough and hides the cells' corners.
		vec2 reach = vec2(edge_noise);
		vec2 step_to = floor(vec2(random(pixel, 1), random(pixel, 2)) * (reach * 2.0 + 0.999)) - reach;
		int near = land_of(cell_at(pixel + ivec2(step_to)));
		if (near != 2) land = near;
		COLOR.rgb = land == 1 ? (shaded ? dark_shade : dark_color) : (shaded ? light_shade : light_color);
	}
}

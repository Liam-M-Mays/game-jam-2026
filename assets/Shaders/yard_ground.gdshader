shader_type canvas_item;
// The ground: every grid cell is light or dark land, in one flat colour, and some cells are a little darker.
// YardGround gives it `lands`, a picture with one pixel a cell: 0 is light land, anything else dark.

uniform sampler2D lands : filter_nearest, repeat_disable, hint_default_black;
// Where the grid's cell (0, 0) is, in this ground's art pixels.
uniform vec2 grid_origin = vec2(0.0);
uniform vec3 light_color : source_color = vec3(0.3804, 0.6471, 0.2471);
uniform vec3 light_shade : source_color = vec3(0.3529, 0.6, 0.2275);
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

bool is_dark(ivec2 cell) {
	return texelFetch(lands, clamp(cell, ivec2(0), textureSize(lands, 0) - 1), 0).r > 0.0;
}

void fragment() {
	ivec2 pixel = ivec2(floor(yard_pos + 0.0001)) - ivec2(round(grid_origin));
	bool shaded = random(cell_at(pixel), 0) < shaded_cells;
	// Each pixel looks at a spot near it, so where two lands meet the edge is rough and hides the cells' corners.
	vec2 reach = vec2(edge_noise);
	vec2 step_to = floor(vec2(random(pixel, 1), random(pixel, 2)) * (reach * 2.0 + 0.999)) - reach;
	bool dark = is_dark(cell_at(pixel + ivec2(step_to)));
	COLOR.rgb = dark ? (shaded ? dark_shade : dark_color) : (shaded ? light_shade : light_color);
}

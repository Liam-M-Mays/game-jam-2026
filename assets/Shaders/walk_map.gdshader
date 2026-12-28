// The dev tools' walk map (PathTools). One texel is one grid cell, holding what WalkGrid has there:
// 0 open ground, 1 a building, 2 water, 255 off the world, anything else a kind of road.
shader_type canvas_item;

uniform vec4 building_color : source_color = vec4(1.0, 0.1, 0.1, 0.6);
uniform vec4 water_color : source_color = vec4(0.1, 0.3, 1.0, 0.6);
uniform vec4 road_color : source_color = vec4(0.95, 0.65, 0.2, 0.55);
uniform vec4 off_color : source_color = vec4(0.0, 0.0, 0.0, 0.3);
// Every other open cell gets this, so the cells show.
uniform vec4 check_color : source_color = vec4(1.0, 1.0, 1.0, 0.08);

void fragment() {
	vec2 cell = floor(UV / TEXTURE_PIXEL_SIZE);
	int here = int(texture(TEXTURE, UV).r * 255.0 + 0.5);
	if (here == 255) {
		COLOR = off_color;
	} else if (here == 1) {
		COLOR = building_color;
	} else if (here == 2) {
		COLOR = water_color;
	} else if (here >= 3) {
		COLOR = road_color;
	} else {
		COLOR = mod(cell.x + cell.y, 2.0) > 0.5 ? check_color : vec4(0.0);
	}
}

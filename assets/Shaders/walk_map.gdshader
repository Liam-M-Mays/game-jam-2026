// The dev tools' walk map (PathTools). One texel is one fine cell of WalkGrid. TEXTURE is 1 where a
// fine cell is solid, road_tex where it has a road and off_tex where it is off the world.
shader_type canvas_item;

uniform sampler2D road_tex : filter_nearest;
uniform sampler2D off_tex : filter_nearest;
uniform vec4 base_color : source_color = vec4(1.0, 0.1, 0.1, 0.7);
uniform vec4 road_color : source_color = vec4(0.95, 0.65, 0.2, 0.45);
uniform vec4 off_color : source_color = vec4(0.0, 0.0, 0.0, 0.3);
// Every other free fine cell gets this, so the size of a fine cell shows.
uniform vec4 check_color : source_color = vec4(1.0, 1.0, 1.0, 0.06);

void fragment() {
	vec2 cell = floor(UV / TEXTURE_PIXEL_SIZE);
	if (texture(off_tex, UV).r > 0.0) {
		COLOR = off_color;
	} else if (texture(TEXTURE, UV).r > 0.0) {
		COLOR = base_color;
	} else if (texture(road_tex, UV).r > 0.0) {
		COLOR = road_color;
	} else if (mod(cell.x + cell.y, 2.0) > 0.5) {
		COLOR = check_color;
	} else {
		COLOR = vec4(0.0);
	}
}

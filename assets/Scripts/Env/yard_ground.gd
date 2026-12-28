extends Sprite2D
class_name YardGround
## The ground under the grid. Each cell is light land, where the small trees and rocks grow, or dark land,
## for the big ones. Grid asks `shade_at` once for each cell and hands the result to `show_lands`. The
## shader draws it, in the colours of the material. There is no ground picture.

## How quickly the land changes. A smaller number makes larger areas.
@export_range(0.0005, 0.05, 0.0001) var frequency := 0.0022
## How much the noise changes a cell's shade. On the giant this is what bends the dark rim.
@export_range(0.0, 1.0, 0.01) var noise_strength := 0.5
## Cells with a shade below this are dark land.
@export_range(0.0, 1.0, 0.01) var dark_below := 0.48

var _noise := FastNoiseLite.new()

## Sets the noise for a new world. The same seed always makes the same lands.
func start(world_seed : int) -> void:
	_noise.seed = world_seed & 0x7FFFFFFF
	_noise.frequency = frequency
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_octaves = 3

## The shade of the cell at `spot`, in art pixels from the grid's first cell: low is dark, high is light.
## `depth` is how far the cell is from the edge of the ground, 0 to 1, so an edge can be darker than the middle.
func shade_at(spot : Vector2, depth := 0.5) -> float:
	return depth + _noise.get_noise_2dv(spot) * noise_strength

## Draws the lands: `dark` has one byte a cell, row by row, `width` cells wide. 0 is light land.
func show_lands(dark : PackedByteArray, width : int, grid : Node2D) -> void:
	var picture := Image.create_from_data(width, dark.size() / width, false, Image.FORMAT_R8, dark)
	var map : ShaderMaterial = material.duplicate()
	map.set_shader_parameter("lands", ImageTexture.create_from_image(picture))
	map.set_shader_parameter("grid_origin", (to_local(grid.global_position) * scale).round())
	material = map
	$Yard.material = map

## Gives a round world its shape. `outline` is the world's edge in art pixels around this node, which sits
## in the middle of the world. The child Yard, a polygon, takes that shape.
func set_outline(outline : PackedVector2Array) -> void:
	$Yard.polygon = outline

extends Sprite2D
class_name YardGround
## The ground under the grid. Each cell is light land, where the small trees and rocks grow, or dark land,
## for the big ones. Grid asks `shade_at` once for each cell and hands the result to `show_lands`. The
## shader draws it, in the colours of the material. There is no ground picture.

## What a cell is. NONE is a spot with no cell, past the edge of a round world, where nothing is drawn.
enum Land { LIGHT, DARK, NONE }

## How quickly the land changes. A smaller number makes larger areas.
@export_range(0.0005, 0.05, 0.0001) var frequency := 0.0016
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

## The shade of the cell at `coords`: low is dark, high is light. The noise is read by cell, as if the ground were
## seen from right above, so each row moves along with the grid and the lands lean the way the cells do.
## `depth` is how far the cell is from the edge of the ground, 0 to 1, so an edge can be darker than the middle.
func shade_at(coords : Vector2i, depth := 0.5) -> float:
	return depth + _noise.get_noise_2dv(coords * Grid.CELL_STEP.x) * noise_strength

## The land of a cell with that shade.
func land_of(shade : float) -> Land:
	return Land.DARK if shade < dark_below else Land.LIGHT

## Draws `lands`: one Land for each spot of the grid, row by row, `width` cells wide.
func show_lands(lands : PackedByteArray, width : int, grid : Node2D) -> void:
	var picture := Image.create_from_data(width, lands.size() / width, false, Image.FORMAT_R8, lands)
	var map : ShaderMaterial = material.duplicate()
	map.set_shader_parameter("lands", ImageTexture.create_from_image(picture))
	map.set_shader_parameter("grid_origin", (to_local(grid.global_position) * scale).round())
	material = map
	$Yard.material = map

## Draws the water `cells` (see Water.cells) over the lands, `width` cells wide. Call it after `show_lands`.
func show_water(cells : PackedByteArray, width : int) -> void:
	var picture := Image.create_from_data(width, cells.size() / width, false, Image.FORMAT_R8, cells)
	(material as ShaderMaterial).set_shader_parameter("water", ImageTexture.create_from_image(picture))

## Gives a round world room to be drawn: `outline` goes round all its cells, in art pixels around this node,
## which sits in the middle of the world. The child Yard, a polygon, takes that shape, and the shader draws only the cells.
func set_outline(outline : PackedVector2Array) -> void:
	$Yard.polygon = outline

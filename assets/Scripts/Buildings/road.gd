extends Building
class_name Road
## A kind of road, like the dirt path. Its scene holds the kind's numbers and look, and is edited like
## any building's. Laid roads are data, not nodes: Grid keeps the kind of each road cell (see
## Grid.road_kind), RoadLayer draws them from this scene's texture and tint, and WalkGrid uses its speed
## and prefer to choose and time routes. A road is free and laid at once by dragging. It never stands on
## the grid as a building: it has no stages, workers or walk area, and nothing counts it as built.

## The part of the art the build menu shows: a middle piece with a link on each side.
const ICON_REGION := Rect2i(0, 1, 17, 3)

## How many times faster a meeple walks on it. Each road's scene sets its own.
@export var speed := 1.0
## A trip takes the roads when going by road takes at most this many times as long as walking
## straight. Above 1, meeples go a little out of their way to walk on it.
@export var prefer := 1.0
## The road's colour. Its art is white and drawn in this colour. The texture has its pieces where
## paths.png has them (see RoadLayer).
@export var tint := Color.WHITE

## Roads are laid by dragging over cells, not placed with one click.
func places_by_drag() -> bool:
	return true

## Roads are free.
func can_afford() -> bool:
	return true

## A road is never a building on the grid, so there is nothing to move. A stroke takes roads off.
func can_move() -> bool:
	return false

## Meeples walk on roads, never around them.
func blocks_walking() -> bool:
	return false

## Lays this kind of road on `at_cells` as data. The node itself is not kept.
func put_down(at_grid : Grid, at_cells : Array[Cell]) -> void:
	var kind := at_grid.road_kind(load(scene_file_path))
	for cell in at_cells:
		at_grid.add_road(cell, kind)
	queue_free()

## Its art in its tint, for the build menu.
func icon() -> Texture2D:
	var image := texture.get_image()
	if image == null:
		return super()
	if image.is_compressed():
		image.decompress()
	var piece := image.get_region(ICON_REGION)
	piece.convert(Image.FORMAT_RGBA8)
	for y in range(piece.get_height()):
		for x in range(piece.get_width()):
			piece.set_pixel(x, y, piece.get_pixel(x, y) * tint)
	return ImageTexture.create_from_image(piece)

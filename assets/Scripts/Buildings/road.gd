extends Building
class_name Road
## A kind of road, like the dirt path. Its scene holds the kind's numbers and look, and is edited like
## any building's. Laid roads are data, not nodes: Grid keeps the kind of each road cell (see
## Grid.road_kind), RoadLayer draws them from this scene's texture and tint, and WalkGrid uses its speed
## and prefer to choose and time routes. A road is free and laid at once by dragging. It never stands on
## the grid as a building: it has no stages, workers or walk area, and nothing counts it as built.

## The part of the art the build menu shows: a middle piece with a link on each side.
const ICON_REGION := Rect2i(0, 1, 17, 3)
## The slowest a road may be. A speed of 0 would leave meeples standing still on it.
const MIN_SPEED := 0.1

## How many times faster a meeple walks on it. Each road's scene sets its own. WalkGrid never goes below MIN_SPEED.
@export_range(0.1, 5.0, 0.05, "or_greater") var speed := 1.0
## A trip takes the roads when going by road takes at most this many times as long as walking
## straight. Above 1, meeples go a little out of their way to walk on it.
@export_range(1.0, 2.0, 0.01, "or_greater") var prefer := 1.0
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

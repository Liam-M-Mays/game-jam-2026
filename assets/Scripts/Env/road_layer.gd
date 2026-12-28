extends Node2D
class_name RoadLayer
## Draws every road of a grid in one node: above the grass, below the placement lights, buildings, trees and meeples.
## Each road cell draws the middle piece of its kind's art, plus a link to the road on its right and to the road below it,
## in its kind's tint (see Road). Roads join only those four ways, because the art has no piece for the down-right neighbour.

## Each piece of a road's texture, as paths.png has them, and where its top-left corner goes, in art pixels from the cell's position.
const MIDDLE := Rect2(5, 2, 5, 2)
const MIDDLE_AT := Vector2(-3, -1)
const RIGHT_LINK := Rect2(0, 2, 5, 2)
const RIGHT_LINK_AT := Vector2(1, -1)
const DOWN_LINK := Rect2(11, 1, 6, 3)
const DOWN_LINK_AT := Vector2(-6, 1)

var _grid : Grid
var _roads : Dictionary[Vector2i, int]
var _kinds : Array[Road]
var _scale : Vector2

## `roads` and `kinds` are the grid's own road kinds by coords and its copies of each kind's scene, so
## this layer always draws what the grid holds.
func _init(grid : Grid, roads : Dictionary[Vector2i, int], kinds : Array[Road], art_scale : Vector2) -> void:
	name = "RoadLayer"
	_grid = grid
	_roads = roads
	_kinds = kinds
	_scale = art_scale

func _draw() -> void:
	for coords : Vector2i in _roads:
		var road := _kinds[_roads[coords]]
		var at := _grid.cell_at_coords(coords).position
		_piece(road, at, MIDDLE, MIDDLE_AT)
		if _roads.has(coords + Vector2i(1, 0)):
			_piece(road, at, RIGHT_LINK, RIGHT_LINK_AT)
		if _roads.has(coords + Vector2i(0, 1)):
			_piece(road, at, DOWN_LINK, DOWN_LINK_AT)

func _piece(road : Road, cell_at : Vector2, region : Rect2, offset : Vector2) -> void:
	draw_texture_rect_region(road.texture, Rect2(cell_at + offset * _scale, region.size * _scale), region, road.tint)

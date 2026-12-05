@tool
extends Control
## A building's walk area, drawn big and painted with the mouse: the fine cells meeples walk around.
##
## It draws the finished picture where the game draws it from the building's first cell (only the part of
## its frame that has pixels, and no more than ABOVE pixels over the footprint, so the cells are drawn big),
## the footprint's grid cells, and the fine cells inside them, two across and two down each grid cell (see
## WalkGrid).
## The fine cells are found the way WalkGrid does it, for a building whose first cell is grid cell (0, 0).
## Each row of grid cells is 5 pixels right of the row above, so the fine cells of a lower row can sit up to
## 1.5 pixels off its grid cells. Left-click or drag paints, right-click or drag clears. One stroke is one save.

## A stroke ended and changed the walk area to [param cells].
signal painted(cells : Array[Vector2i])

## Not painting, painting or clearing.
enum Stroke { NONE, PAINT, CLEAR }

## The mouse is sampled this often along a drag, in screen pixels, so a fast drag skips no fine cell.
const DRAG_STEP := 2.0
## How much of a tall picture is shown over the footprint's back edge, in art pixels.
const ABOVE := 16.0

var _facts = null
var _zoom := 2
## The part of the sheet the finished picture's pixels are in, and where they are drawn in art pixels.
var _picture_region := Rect2()
var _picture_box := Rect2()
## The art pixel at the top-left corner of the view.
var _corner := Vector2.ZERO
var _cells : Array[Vector2i] = []
var _stroke := Stroke.NONE
var _stroke_changed := false
var _last_mouse := Vector2.ZERO
var _hover := Vector2i(-1, -1)
var _cell_color := Color.WHITE
var _block_color := Color.RED
var _line_color := Color.WHITE


## The fine cell, as WalkGrid counts them, that the walk area entry [param entry] blocks when the
## building's first cell is at [param first], in art pixels. The same sums as WalkGrid._area_ids: each
## row of grid cells finds its fine columns afresh from its first grid cell, by their centres.
static func fine_cell(first : Vector2, entry : Vector2i) -> Vector2i:
	var row := floori(entry.y / 2.0)
	var cell_box := Rect2(first + Vector2(WalkGrid.CELL_SIZE.y, WalkGrid.CELL_SIZE.y) * row + WalkGrid.ORIGIN, WalkGrid.CELL_SIZE)
	var corner := Vector2i(_first_centre(cell_box.position.x, WalkGrid.ORIGIN.x, WalkGrid.STEP.x),
		_first_centre(cell_box.position.y, WalkGrid.ORIGIN.y, WalkGrid.STEP.y))
	return corner + Vector2i(entry.x, entry.y - 2 * row)


## True when [param entry] is a fine cell of a footprint [param width] by [param depth] grid cells.
static func on_footprint(entry : Vector2i, width : int, depth : int) -> bool:
	return entry.x >= 0 and entry.y >= 0 and entry.x < 2 * width and entry.y < 2 * depth


## Every fine cell of a footprint [param width] by [param depth] grid cells, row by row.
static func every_cell(width : int, depth : int) -> Array[Vector2i]:
	var all : Array[Vector2i] = []
	for y in 2 * depth:
		for x in 2 * width:
			all.append(Vector2i(x, y))
	return all


static func _first_centre(edge : float, origin : float, step : float) -> int:
	return ceili((edge - origin) / step - 0.5)


## Shows the walk area of [param facts], fitting in about [param room] screen pixels. The colours are the
## editor theme's: [param cell] for the footprint, [param block] for blocked fine cells, [param line] for lines.
func show_facts(facts, room : Vector2, cell : Color, block : Color, line : Color) -> void:
	_facts = facts
	_cell_color = cell
	_block_color = block
	_line_color = line
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	_find_picture()
	var art := _art_box()
	_corner = art.position
	# An even zoom puts every fine cell edge, 3.5 art pixels apart, on a whole screen pixel.
	_zoom = clampi(floori(minf(room.x / maxf(art.size.x, 1.0), room.y / maxf(art.size.y, 1.0))), 2, 16)
	_zoom -= _zoom % 2
	custom_minimum_size = art.size * _zoom
	show_value(facts.walk_cells)


## Shows [param cells] as the walk area, unless a stroke is being painted.
func show_value(cells : Array) -> void:
	if _stroke != Stroke.NONE:
		return
	_cells.assign(cells)
	queue_redraw()


## The art pixels the view shows: the picture and the footprint, from the first cell's position.
func _art_box() -> Rect2:
	var box := _picture_box
	for cell in _footprint_boxes():
		box = cell if not box.has_area() else box.merge(cell)
	return box.grow(1.0)


## Finds where the finished picture is drawn, in art pixels from the first cell, as Sprite2D draws it,
## left with only the part of its frame that has pixels.
func _find_picture() -> void:
	_picture_region = Rect2()
	_picture_box = Rect2()
	if _facts.texture == null or _facts.stages < 1:
		return
	var frame : Rect2 = _facts.frame_rect(_facts.stage_frame(_facts.stages - 1))
	var used := Rect2(Vector2.ZERO, frame.size)
	var image : Image = _facts.texture.get_image()
	var inside := Rect2i(frame).intersection(Rect2i(Vector2i.ZERO, image.get_size())) if image != null else Rect2i()
	if inside.has_area() and not image.is_compressed():
		var pixels := image.get_region(inside).get_used_rect()
		if pixels.has_area():
			used = Rect2(Vector2(inside.position) - frame.position + Vector2(pixels.position), pixels.size)
	_picture_box = Rect2(_facts.offset - (frame.size / 2.0 if _facts.centered else Vector2.ZERO) + used.position, used.size)
	var cut := clampf(WalkGrid.ORIGIN.y - ABOVE - _picture_box.position.y, 0.0, used.size.y)
	used = used.grow_side(SIDE_TOP, -cut)
	_picture_box = _picture_box.grow_side(SIDE_TOP, -cut)
	_picture_region = Rect2(frame.position + used.position, used.size)


## The grid cells of the footprint, in art pixels from the first cell. Each row is 5 pixels right of the one above.
func _footprint_boxes() -> Array[Rect2]:
	var boxes : Array[Rect2] = []
	for row in _facts.depth:
		for column in _facts.footprint:
			var anchor := Vector2(WalkGrid.CELL_SIZE.x * column + WalkGrid.CELL_SIZE.y * row, WalkGrid.CELL_SIZE.y * row)
			boxes.append(Rect2(anchor + WalkGrid.ORIGIN, WalkGrid.CELL_SIZE))
	return boxes


## Where the walk area entry [param entry] is drawn, in art pixels.
func _fine_box(entry : Vector2i) -> Rect2:
	return Rect2(WalkGrid.ORIGIN + Vector2(fine_cell(Vector2.ZERO, entry)) * WalkGrid.STEP, WalkGrid.STEP)


func _screen(art : Rect2) -> Rect2:
	return Rect2((art.position - _corner) * _zoom, art.size * _zoom)


## The walk area entry under [param at], in screen pixels, or (-1, -1).
func _entry_at(at : Vector2) -> Vector2i:
	if _facts == null:
		return Vector2i(-1, -1)
	for entry in every_cell(_facts.footprint, _facts.depth):
		if _screen(_fine_box(entry)).has_point(at):
			return entry
	return Vector2i(-1, -1)


func _draw() -> void:
	if _facts == null:
		return
	for box in _footprint_boxes():
		draw_rect(_screen(box), Color(_cell_color, 0.12))
	if _picture_box.has_area():
		draw_texture_rect_region(_facts.texture, _screen(_picture_box), _picture_region, _facts.tint)
	for entry in every_cell(_facts.footprint, _facts.depth):
		var box := _screen(_fine_box(entry))
		if _cells.has(entry):
			# A cross as well as the colour, so a red cell still shows on red art, like the barn's.
			draw_rect(box, Color(_block_color, 0.6))
			draw_line(box.position, box.end, Color(_line_color, 0.7), 1.0)
			draw_line(Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y), Color(_line_color, 0.7), 1.0)
		draw_rect(box, Color(_line_color, 0.25), false, 1.0)
	for box in _footprint_boxes():
		draw_rect(_screen(box), _cell_color, false, 1.0)
	if _hover != Vector2i(-1, -1):
		draw_rect(_screen(_fine_box(_hover)), _line_color, false, 2.0)


func _gui_input(event : InputEvent) -> void:
	if _facts == null:
		return
	var button := event as InputEventMouseButton
	if button != null and (button.button_index == MOUSE_BUTTON_LEFT or button.button_index == MOUSE_BUTTON_RIGHT):
		var stroke := Stroke.PAINT if button.button_index == MOUSE_BUTTON_LEFT else Stroke.CLEAR
		if button.pressed and _stroke == Stroke.NONE:
			_stroke = stroke
			_stroke_changed = false
			_last_mouse = button.position
			_paint_at(button.position)
		elif not button.pressed and _stroke == stroke:
			_end_stroke()
		accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _stroke != Stroke.NONE:
			var steps := maxi(ceili(_last_mouse.distance_to(motion.position) / DRAG_STEP), 1)
			for step in range(1, steps + 1):
				_paint_at(_last_mouse.lerp(motion.position, float(step) / steps))
			_last_mouse = motion.position
		var hover := _entry_at(motion.position)
		if hover != _hover:
			_hover = hover
			queue_redraw()


func _notification(what : int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != Vector2i(-1, -1):
		_hover = Vector2i(-1, -1)
		queue_redraw()


func _paint_at(at : Vector2) -> void:
	var entry := _entry_at(at)
	if entry == Vector2i(-1, -1):
		return
	var has := _cells.has(entry)
	if _stroke == Stroke.PAINT and not has:
		_cells.append(entry)
	elif _stroke == Stroke.CLEAR and has:
		_cells.erase(entry)
	else:
		return
	_stroke_changed = true
	queue_redraw()


func _end_stroke() -> void:
	_stroke = Stroke.NONE
	if _stroke_changed:
		painted.emit(_cells.duplicate())


func _get_tooltip(at : Vector2) -> String:
	var entry := _entry_at(at)
	if entry == Vector2i(-1, -1):
		return tooltip_text
	var blocked := "Meeples walk around it. Right-click to clear it." if _cells.has(entry) else "Meeples walk over it. Left-click to paint it."
	return "Fine cell %d, %d of grid cell %d, %d. %s" % [entry.x % 2 + 1, entry.y % 2 + 1, floori(entry.x / 2.0) + 1, floori(entry.y / 2.0) + 1, blocked]

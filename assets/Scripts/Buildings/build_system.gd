extends Node2D
class_name BuildSystem

signal build_started(scene : PackedScene)
signal build_ended
signal building_placed(building : Building)
signal building_completed(building : Building)
signal placement_failed(reason : PlacementError, hint : String)

enum PlacementError { NONE, BLOCKED, CANT_AFFORD, OUT_OF_AREA }

## The preview's colour and the outline on the building being moved, so a move does not look like a new build.
const MOVE_TINT := Color(1.0, 0.8, 0.3)
const GROUP := &"build_system"

## Land a barn keeps for farms and silos: the barn being placed, or the land farms and silos can go on.
const AREA_COLOR := Color(1.0, 0.95, 0.6, 0.7)
## The land of the barns already built, while placing a barn, so they can be lined up.
const OTHER_AREA_COLOR := Color(1.0, 0.95, 0.6, 0.35)
const AREA_TAKEN_COLOR := Color(1.0, 0.35, 0.3, 0.7)
## A tree, rock or bush on that land, which meeples clear once the building is placed.
const AREA_CLEAR_COLOR := Color(1.0, 0.7, 0.3, 0.7)
## The cells right next to the building, so the player sees the grid around it.
const NEAR_COLOR := Color(Cell.HIGHLIGHT_COLOR, 0.5)
## The cells the building will stand on: green where it fits, red where it does not.
const FITS_COLOR := Color(0.45, 1.0, 0.45, 0.9)
const BLOCKED_COLOR := Color(1.0, 0.3, 0.25, 0.9)
const PAUSE_CLICK_MAX_DRAG := 6.0
## The cell under the mouse while laying roads: green where a road can go, red where it cannot, orange where one comes off.
const ROAD_ERASE_COLOR := Color(1.0, 0.7, 0.3, 0.9)
## How far apart, in the grid's units, a road drag is followed, so a fast drag leaves no gaps. Under half a cell's height.
const ROAD_STEP := 20.0

enum Stroke { NONE, PAINT, ERASE }

@export var grid : Grid

var _scene : PackedScene = null
var _preview : Building = null
var _lit : Array[Cell] = []
var _right_press_at := Vector2.ZERO
var _tooltip := ConstructionTooltip.new()
## The building the player is moving. It stands where it is until a click picks the new spot.
var _moving : Building = null
## True while a road from the build menu is being laid.
var _laying_roads := false
## The kind of road being laid (see Grid.road_kind).
var _road_kind := -1
## What the drag under way does: lay roads or take them off. It is decided by the cell it starts on.
var _stroke := Stroke.NONE
## Where the drag was last followed to, in world space.
var _stroke_at := Vector2.ZERO
var _stroke_cell : Cell = null
var _stroke_changed := false

func _ready() -> void:
	add_to_group(GROUP)
	add_child(_tooltip)

func start_build(scene : PackedScene) -> void:
	var preview : Building = scene.instantiate()
	if preview.places_by_drag():
		preview.free()
		start_roads(scene)
		return
	if preview.restricts_placement() and preview.placement_area(grid).is_empty():
		placement_failed.emit(PlacementError.OUT_OF_AREA, preview.placement_hint())
		preview.free()
		return
	_clear_preview()
	_scene = scene
	_preview = preview
	grid.add_child(_preview)
	_preview.show_as_preview()
	build_started.emit(scene)

func end_build() -> void:
	if not is_building():
		return
	_clear_preview()
	_scene = null
	build_ended.emit()

func is_building() -> bool:
	return _preview != null or _laying_roads

## Lays roads of the road scene `scene`, such as the dirt path. Roads are free, and meeples walk faster on them and
## go out of their way for them as far as it saves time. A drag that starts off this kind of road lays it, on grass or over another kind; one
## that starts on it takes it off. It stays on until Esc, a right click or the build button.
func start_roads(scene : PackedScene) -> void:
	var kind := grid.road_kind(scene)
	if kind < 0:
		return
	_clear_preview()
	_scene = scene
	_road_kind = kind
	_laying_roads = true
	build_started.emit(scene)

## The panel's Move button. Starts the same placing as a new building, with the same rules but free.
## A click puts a site there that builders build from the old building as they take it down.
## Escape or a right click cancels.
func start_move(building : Building) -> void:
	start_build(load(building.scene_file_path))
	if is_building():
		_moving = building
		_preview.material.set_shader_parameter("tint", MOVE_TINT)
		building.set_selected(true, MOVE_TINT)

## The placing rules come from the building being moved, so a barn may reuse its old plot area, or else from the preview.
func _rules() -> Building:
	return _moving if _moving != null else _preview

func _input(event : InputEvent) -> void:
	if is_building() and event.is_action_pressed("ui_cancel"):
		end_build()
		get_viewport().set_input_as_handled()

func _unhandled_input(event : InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_on_right_button(event)
	elif _laying_roads and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_on_road_button(event.pressed)
		get_viewport().set_input_as_handled()
	elif is_building() and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_try_place()
		get_viewport().set_input_as_handled()

func _on_right_button(event : InputEventMouseButton) -> void:
	if event.pressed:
		_right_press_at = event.position
	elif event.position.distance_to(_right_press_at) <= PAUSE_CLICK_MAX_DRAG:
		# With the Toggle style a right click also starts and stops panning, so it does not end road laying.
		if _moving != null or (_laying_roads and not Settings.toggle_actions()):
			end_build()
			return
		var site := ConstructionTooltip.site_under_mouse(get_tree())
		if site != null:
			site.toggle_paused()

func _process(_delta : float) -> void:
	if _laying_roads:
		_update_roads()
		return
	if not is_building():
		return
	var mouse := get_global_mouse_position()
	var anchor := grid.cell_at(mouse)
	_tooltip.note = _move_note() if _moving != null else _rules().note()
	_preview.visible = anchor != null
	if anchor == null:
		_show_lights({})
		return
	_preview.position = anchor.position
	var cells := _cells_at(mouse)
	var blocked := _placement_error(cells) != PlacementError.NONE
	_preview.set_preview_blocked(blocked)
	var lights := _area_lights(anchor)
	var under := grid.cells_under(mouse, _preview.footprint, _preview.footprint_depth)
	for cell in grid.cells_next_to(under):
		if not lights.has(cell):
			lights[cell] = NEAR_COLOR
	for cell in under:
		lights[cell] = BLOCKED_COLOR if blocked else FITS_COLOR
	_show_lights(lights)

## The land to show around the building: where a farm or silo may go, or a barn's plot area and the other barns' areas.
func _area_lights(anchor : Cell) -> Dictionary[Cell, Color]:
	var lights : Dictionary[Cell, Color] = {}
	if _preview.restricts_placement():
		for cell in _preview.placement_area(grid):
			lights[cell] = AREA_COLOR if cell.occupant == null else AREA_CLEAR_COLOR
		return lights
	if _preview is Barn:
		for barn : Barn in get_tree().get_nodes_in_group(Barn.GROUP):
			if barn != _moving:
				for cell in barn.area_at(grid, barn.cells[0]):
					lights[cell] = OTHER_AREA_COLOR
	var clears := _clears_land()
	for cell in _preview.area_at(grid, anchor):
		if cell.kept_for != null and cell.kept_for != _moving:
			lights[cell] = AREA_TAKEN_COLOR
		elif cell.occupant == null:
			lights[cell] = AREA_COLOR
		elif clears and cell.occupant is Standing:
			lights[cell] = AREA_CLEAR_COLOR
		else:
			lights[cell] = AREA_TAKEN_COLOR
	return lights

## A new barn, farm or silo may go over trees, rocks and bushes. A building being moved may not.
func _clears_land() -> bool:
	return _moving == null and _preview.clears_land()

## The cells the building would stand on, or none when it does not fit there.
func _cells_at(mouse : Vector2) -> Array[Cell]:
	if not _clears_land():
		return grid.free_cells_at(mouse, _preview.footprint, _preview.footprint_depth)
	var under := grid.cells_under(mouse, _preview.footprint, _preview.footprint_depth)
	if under.size() < _preview.footprint * _preview.footprint_depth \
			or not under.all(func(c : Cell) -> bool: return c.occupant == null or c.occupant is Standing):
		return []
	return under

func _show_lights(lights : Dictionary[Cell, Color]) -> void:
	for cell in _lit:
		if is_instance_valid(cell) and not lights.has(cell):
			cell.highlight(0.0)
	for cell in lights:
		cell.highlight(lights[cell].a, lights[cell])
	_lit.assign(lights.keys())

## What the cursor says while moving: that it is a move, that it costs nothing, and how to cancel.
func _move_note() -> String:
	var lines := ["[b]Moving %s[/b]" % _moving.display_name(), "Built from the old one: no cost", "Click to place, right-click or Esc to cancel"]
	if _moving is Barn:
		lines.append("Its farms and silos move with it")
	return "\n".join(lines)

func _placement_error(cells : Array[Cell]) -> PlacementError:
	if cells.is_empty():
		return PlacementError.BLOCKED
	if not _rules().can_place_at(grid, cells):
		return PlacementError.OUT_OF_AREA
	if _moving == null and not _preview.can_afford():
		return PlacementError.CANT_AFFORD
	return PlacementError.NONE

func _try_place() -> void:
	var cells := _cells_at(get_global_mouse_position())
	var error := _placement_error(cells)
	if error != PlacementError.NONE:
		_preview.reject()
		var hint := _rules().placement_hint() if error == PlacementError.OUT_OF_AREA else ""
		if error == PlacementError.BLOCKED and _moving != null:
			hint = "Can't move it there: the spot must be clear of trees, rocks and buildings"
		placement_failed.emit(error, hint)
		return
	if _moving != null:
		var moved := _moving.rebuild_at(grid, cells)
		moved.completed.connect(func(): building_completed.emit(moved))
		VillageAudio.play(&"hammer", moved.global_position)
		end_build()
		return
	var site : Building = _scene.instantiate()
	site.completed.connect(func(): building_completed.emit(site))
	site.put_down(grid, cells)
	VillageAudio.play(&"hammer", site.global_position)
	building_placed.emit(site)
	var next := site.build_after(_scene)
	end_build()
	if next != null:
		start_build(next)

## With the Hold style a drag lays roads while the button is down. With Toggle one click starts it and the next stops it.
func _on_road_button(pressed : bool) -> void:
	if pressed and _stroke == Stroke.NONE:
		_start_stroke()
	elif _stroke != Stroke.NONE and pressed == Settings.toggle_actions():
		_end_stroke()

func _start_stroke() -> void:
	var mouse := get_global_mouse_position()
	var cell := grid.cell_at(mouse)
	if cell == null:
		return
	_stroke = Stroke.ERASE if grid.road_kind_at(cell) == _road_kind else Stroke.PAINT
	_stroke_at = mouse
	_stroke_cell = null
	_stroke_changed = false
	_road_on(cell)

func _end_stroke() -> void:
	if _stroke_changed:
		VillageAudio.play(&"hammer", get_global_mouse_position())
	_stroke = Stroke.NONE
	_stroke_cell = null

func _update_roads() -> void:
	var mouse := get_global_mouse_position()
	# A Hold drag whose release was lost, to a pause or another window, ends when the button is up.
	if _stroke != Stroke.NONE and not Settings.toggle_actions() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_end_stroke()
	if _stroke != Stroke.NONE:
		_follow_stroke(mouse)
	_tooltip.note = _road_note()
	var cell := grid.cell_at(mouse)
	var lights : Dictionary[Cell, Color] = {}
	if cell != null:
		lights[cell] = _road_light(cell)
	_show_lights(lights)

## Lays or takes off roads on every cell the mouse crossed since the last frame.
func _follow_stroke(mouse : Vector2) -> void:
	var from := grid.to_local(_stroke_at)
	var to := grid.to_local(mouse)
	var steps := ceili(from.distance_to(to) / ROAD_STEP)
	for i in range(1, steps + 1):
		var cell := grid.cell_at(grid.to_global(from.lerp(to, float(i) / steps)))
		if cell != null and cell != _stroke_cell:
			_road_on(cell)
	_stroke_at = mouse

## Lays or takes off the road on `cell`. A road laid from a cell that touches it only on the slant also gets the
## cell between them, because roads join only left, right, up and down. A cell between that has a road already joins them.
## Taking off takes only this kind of road.
func _road_on(cell : Cell) -> void:
	if _stroke == Stroke.PAINT and _stroke_cell != null:
		var step := grid.coords_of(cell) - grid.coords_of(_stroke_cell)
		if absi(step.x) == 1 and absi(step.y) == 1:
			var between := grid.cell_at_coords(grid.coords_of(_stroke_cell) + Vector2i(step.x, 0))
			if between == null or not grid.can_have_road(between):
				between = grid.cell_at_coords(grid.coords_of(_stroke_cell) + Vector2i(0, step.y))
			if between != null and not grid.has_road(between) and grid.add_road(between, _road_kind):
				_stroke_changed = true
	var changed := false
	if _stroke == Stroke.PAINT:
		changed = grid.add_road(cell, _road_kind)
	elif grid.road_kind_at(cell) == _road_kind:
		changed = grid.remove_road(cell)
	_stroke_changed = _stroke_changed or changed
	_stroke_cell = cell

## The light on `cell` while laying roads. Taking off takes only this kind of road, so while taking off,
## a cell with another kind is lit as blocked.
func _road_light(cell : Cell) -> Color:
	var kind := grid.road_kind_at(cell)
	if _stroke != Stroke.PAINT and kind == _road_kind:
		return ROAD_ERASE_COLOR
	if _stroke == Stroke.ERASE:
		return ROAD_ERASE_COLOR if kind < 0 else BLOCKED_COLOR
	return FITS_COLOR if grid.has_road(cell) or grid.can_have_road(cell) else BLOCKED_COLOR

## How to lay roads with the player's Hold or Toggle setting. The build menu's road tooltips say the same.
static func road_how() -> String:
	if Settings.toggle_actions():
		return "Click to start a road and click again to end it. Start on this kind of road to take it off."
	return "Hold and drag to lay a road. Start on this kind of road to take it off."

func _road_note() -> String:
	var stop := "Esc to stop" if Settings.toggle_actions() else "Esc or right-click to stop"
	return "\n".join(["[b]%s[/b]" % grid.road_template(_road_kind).display_name(), "Free", road_how(), stop])

func _clear_preview() -> void:
	_show_lights({})
	_tooltip.note = ""
	_laying_roads = false
	_road_kind = -1
	_stroke = Stroke.NONE
	_stroke_cell = null
	if is_instance_valid(_moving):
		_moving.set_selected(false)
	_moving = null
	if _preview != null:
		_preview.queue_free()
		_preview = null

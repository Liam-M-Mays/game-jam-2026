extends DevTool
class_name PathTools
## The Paths tab of the dev menu: how meeples find their way.
##
## Two views, which stay on while the menu is closed:
## - Walk map: tints the fine cells of WalkGrid. Red on a building's walk area, brown on any kind of road, dark off the world.
## - All routes: draws the way ahead of every meeple on screen. See Meeple.add_way_lines.
## M, or the tab's button, adds SPAWN_COUNT meeples at the Town Hall.
## The Inspect tab shows one clicked meeple's way, and the Perf tab the route queue's numbers.

const SPAWN_KEY := KEY_M
const SPAWN_COUNT := 500

@export var walk_map_box : CheckBox
@export var routes_box : CheckBox
@export var spawn_button : Button
## Draws the walk map, with walk_map.gdshader. Behind the routes.
@export var walk_map : Sprite2D

@export_group("Look")
## How wide the lines are, in screen pixels.
@export var line_width := 1.5
## A meeple walking straight, with no route.
@export var straight_color := Color(1.0, 1.0, 1.0, 0.35)
## A leg of a route off the roads.
@export var route_color := Color(0.35, 0.85, 1.0, 0.85)
## A leg of a route along a road.
@export var road_color := Color(1.0, 0.7, 0.15, 0.95)
## A meeple holding still until its route comes.
@export var held_color := Color(1.0, 0.2, 0.2, 1.0)

var _map_changes := -1
var _solid_texture : ImageTexture
var _road_texture : ImageTexture
var _off_texture : ImageTexture

func _ready() -> void:
	walk_map.hide()
	walk_map_box.toggled.connect(func(on : bool) -> void: walk_map.visible = on)
	routes_box.toggled.connect(func(_on : bool) -> void: queue_redraw())
	spawn_button.pressed.connect(_spawn)

func add_commands(console : DevConsole) -> void:
	console.add_command("walkmap", "walkmap [on/off]", "Shows where meeples can walk: red is a building, brown a road.", switch_command.bind(walk_map_box))
	console.add_command("routes", "routes [on/off]", "Draws the way ahead of every meeple on screen.", switch_command.bind(routes_box))
	console.add_command("meeples", "meeples [count]", "Adds meeples at the Town Hall, 500 when no count is given.", _spawn_command)

func _unhandled_input(event : InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == SPAWN_KEY and not get_tree().paused:
		_spawn()
		get_viewport().set_input_as_handled()

func _process(_delta : float) -> void:
	if get_tree().paused:
		return
	if walk_map.visible:
		_update_walk_map()
	if routes_box.button_pressed:
		queue_redraw()

func _draw() -> void:
	if not routes_box.button_pressed:
		return
	var px := _screen_pixel()
	var view := _view_rect()
	var straight := PackedVector2Array()
	var route := PackedVector2Array()
	var road := PackedVector2Array()
	var held := PackedVector2Array()
	for meeple in grid.meeples():
		if meeple.way_box.intersects(view):
			meeple.add_way_lines(straight, route, road, held)
	_draw_lines(straight, straight_color, line_width * px)
	_draw_lines(route, route_color, line_width * px)
	_draw_lines(road, road_color, line_width * px)
	for at in held:
		draw_circle(at, 2.5 * px, held_color)

func _draw_lines(lines : PackedVector2Array, color : Color, width : float) -> void:
	if not lines.is_empty():
		draw_multiline(lines, color, width)

## The size of one screen pixel in Grid's space.
func _screen_pixel() -> float:
	return 1.0 / get_global_transform_with_canvas().get_scale().x

## The part of Grid's space on screen.
func _view_rect() -> Rect2:
	return get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()

## Makes the walk map's textures again when a walk area or a road came or went since they were made.
func _update_walk_map() -> void:
	var walk := grid.walk
	if walk == null or walk.changes == _map_changes:
		return
	_map_changes = walk.changes
	var layers := walk.map_layers()
	var size : Vector2i = layers["size"]
	if size.x <= 0 or size.y <= 0:
		return
	var solid := Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, layers["solid"])
	var road := Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, layers["road"])
	if _solid_texture == null or Vector2i(_solid_texture.get_size()) != size:
		_solid_texture = ImageTexture.create_from_image(solid)
		_road_texture = ImageTexture.create_from_image(road)
		_off_texture = ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, layers["off"]))
		walk_map.texture = _solid_texture
		var material := walk_map.material as ShaderMaterial
		material.set_shader_parameter("road_tex", _road_texture)
		material.set_shader_parameter("off_tex", _off_texture)
		var rect : Rect2 = layers["rect"]
		walk_map.position = rect.position
		walk_map.scale = rect.size / Vector2(size)
	else:
		_solid_texture.update(solid)
		_road_texture.update(road)

## Adds `count` meeples at the Town Hall, for stress tests. Returns false when there is no Town Hall.
func _spawn(count := SPAWN_COUNT) -> bool:
	var hall := TownHall.find_town_hall()
	if hall == null:
		return false
	for i in range(count):
		hall.spawn_meeple()
	return true

func _spawn_command(args : PackedStringArray) -> String:
	var count := SPAWN_COUNT
	if not args.is_empty():
		if not args[0].is_valid_int() or args[0].to_int() < 1:
			return DevConsole.ERROR + "the count must be a whole number above 0, like: meeples 200"
		count = args[0].to_int()
	if not _spawn(count):
		return DevConsole.ERROR + "there is no Town Hall to add meeples at."
	return "Added %d meeples at the Town Hall." % count

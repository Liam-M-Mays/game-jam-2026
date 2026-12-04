extends DevTool
class_name PathTools
## The Paths tab of the dev menu: how meeples find their way.
##
## Four views. Each view, and its text, stays on while the menu is closed.
## - Walk map: tints the fine cells of WalkGrid. Red on a building's base, brown on a road, dark off the world.
## - All routes: draws the way ahead of every meeple on screen. See Meeple.add_way_lines.
## - Click a meeple: a left click on a meeple shows its way, its target and what it is doing.
## - Stats: the route queue and the time Grid spends on routes.
## M, or the tab's button, adds SPAWN_COUNT meeples at the Town Hall.

const SPAWN_KEY := KEY_M
const SPAWN_COUNT := 500
## How near the mouse a meeple's body must be to be picked, in screen pixels.
const PICK_RADIUS := 16.0
## How often the stats are worked out, in seconds.
const STATS_INTERVAL := 0.5

@export var walk_map_box : CheckBox
@export var routes_box : CheckBox
@export var pick_box : CheckBox
@export var stats_box : CheckBox
@export var spawn_button : Button
@export var stats_label : Label
@export var meeple_label : Label
## Holds the stats and the picked meeple's text, apart from the menu, so they stay while it is closed.
@export var readout : Control
## The CanvasLayer of the readout.
@export var readout_layer : CanvasLayer
## Draws the walk map, with walk_map.gdshader. Behind the routes.
@export var walk_map : Sprite2D

@export_group("Look")
## How wide the lines are, in screen pixels.
@export var line_width := 1.5
@export var picked_width := 3.0
## A meeple walking straight, with no route.
@export var straight_color := Color(1.0, 1.0, 1.0, 0.35)
## A leg of a route off the roads.
@export var route_color := Color(0.35, 0.85, 1.0, 0.85)
## A leg of a route along a road.
@export var road_color := Color(1.0, 0.7, 0.15, 0.95)
## A meeple holding still until its route comes.
@export var held_color := Color(1.0, 0.2, 0.2, 1.0)
@export var target_color := Color(1.0, 1.0, 0.3, 1.0)

var _picked : Meeple = null
var _map_changes := -1
var _solid_texture : ImageTexture
var _road_texture : ImageTexture
var _off_texture : ImageTexture
var _stats_started := 0
var _stats_frames := 0
var _last_found := 0
var _last_usec := 0

func _ready() -> void:
	walk_map.hide()
	walk_map_box.toggled.connect(func(on : bool) -> void: walk_map.visible = on)
	routes_box.toggled.connect(func(_on : bool) -> void: queue_redraw())
	pick_box.toggled.connect(_on_pick_toggled)
	stats_box.toggled.connect(_on_stats_toggled)
	spawn_button.pressed.connect(_spawn)
	stats_label.hide()
	meeple_label.hide()
	readout.hide()

func _exit_tree() -> void:
	_pick(null)

func add_commands(console : DevConsole) -> void:
	console.add_command("walkmap", "walkmap [on/off]", "Shows where meeples can walk: red is a building, brown a road.", switch_command.bind(walk_map_box))
	console.add_command("routes", "routes [on/off]", "Draws the way ahead of every meeple on screen.", switch_command.bind(routes_box))
	console.add_command("pick", "pick [on/off]", "Lets a click on a meeple show its way and what it is doing.", switch_command.bind(pick_box))
	console.add_command("stats", "stats [on/off]", "Shows the FPS, the meeples and the route numbers.", switch_command.bind(stats_box))
	console.add_command("meeples", "meeples [count]", "Adds meeples at the Town Hall, 500 when no count is given.", _spawn_command)

func _unhandled_input(event : InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == SPAWN_KEY and not get_tree().paused:
		_spawn()
		get_viewport().set_input_as_handled()

func world_input(event : InputEvent, at : Vector2) -> bool:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT or not pick_box.button_pressed:
		return false
	var placing := get_tree().get_first_node_in_group(BuildSystem.GROUP) as BuildSystem
	if placing != null and placing.is_building():
		return false
	var meeple := _meeple_at(at)
	if meeple == null:
		return false
	_pick(meeple)
	return true

func _process(_delta : float) -> void:
	# The dev menu runs while the game is paused only to hide its menus then.
	readout_layer.visible = not get_tree().paused
	if get_tree().paused:
		return
	if walk_map.visible:
		_update_walk_map()
	if routes_box.button_pressed or _picked != null:
		queue_redraw()
	if stats_label.visible:
		_update_stats()
	if _picked != null:
		# The worker panel shares the outline and takes it off when it closes.
		_picked.set_highlighted(true)
		_update_meeple_label()

func _draw() -> void:
	var px := _screen_pixel()
	if routes_box.button_pressed:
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
	if _picked != null and not _picked.is_dead():
		var straight := PackedVector2Array()
		var route := PackedVector2Array()
		var road := PackedVector2Array()
		var held := PackedVector2Array()
		_picked.add_way_lines(straight, route, road, held)
		_draw_lines(straight, Color(straight_color, 1.0), picked_width * px)
		_draw_lines(route, Color(route_color, 1.0), picked_width * px)
		_draw_lines(road, Color(road_color, 1.0), picked_width * px)
		for at in held:
			draw_circle(at, 4.0 * px, held_color)
		draw_circle(_picked.target(), 4.0 * px, target_color, false, 1.5 * px)

func _draw_lines(lines : PackedVector2Array, color : Color, width : float) -> void:
	if not lines.is_empty():
		draw_multiline(lines, color, width)

## The size of one screen pixel in Grid's space.
func _screen_pixel() -> float:
	return 1.0 / get_global_transform_with_canvas().get_scale().x

## The part of Grid's space on screen.
func _view_rect() -> Rect2:
	return get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()

## Makes the walk map's textures again when a base or a road came or went since they were made.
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

## Works out the stats every STATS_INTERVAL of real time, so the game's speed does not change them.
func _update_stats() -> void:
	_stats_frames += 1
	var seconds := (Time.get_ticks_usec() - _stats_started) / 1000000.0
	if seconds < STATS_INTERVAL:
		return
	var found := grid.paths_found - _last_found
	var usec := grid.path_usec - _last_usec
	var lines : Array[String] = [
		"FPS: %d" % Engine.get_frames_per_second(),
		"Meeples: %d" % grid.meeples().size(),
		"Waiting for a route: %d" % grid.path_queue_size(),
		"Routes searched: %d a second" % roundi(found / seconds),
		"Route time: %.2f ms a frame (budget %.1f)" % [usec / 1000.0 / maxi(_stats_frames, 1), grid.path_budget_ms],
		"One route: %d µs on average" % (usec / found if found > 0 else 0),
	]
	stats_label.text = "\n".join(lines)
	_last_found = grid.paths_found
	_last_usec = grid.path_usec
	_stats_frames = 0
	_stats_started = Time.get_ticks_usec()

func _update_meeple_label() -> void:
	var lines : Array[String] = ["Picked meeple: %s" % _picked.way_state()]
	var job_name := "none"
	if _picked.job != null:
		job_name = _picked.job.get_script().get_global_name()
	lines.append("Job: %s" % job_name)
	lines.append("Works at: %s" % (_picked.workplace.display_name() if is_instance_valid(_picked.workplace) else "nowhere, a builder"))
	var place := grid.path_queue_place(_picked)
	if place >= 0:
		lines.append("Place in the route queue: %d of %d" % [place + 1, grid.path_queue_size()])
	meeple_label.text = "\n".join(lines)

## The living meeple whose body is nearest `at`, in Grid's space, within PICK_RADIUS. Null when there is none.
func _meeple_at(at : Vector2) -> Meeple:
	var best : Meeple = null
	var best_distance := PICK_RADIUS * _screen_pixel()
	for meeple in grid.meeples():
		var distance := meeple.centre().distance_to(at)
		if distance < best_distance and not meeple.is_dead():
			best = meeple
			best_distance = distance
	return best

## Outlines `meeple` and shows what it is doing. Null takes the outline off the one picked before.
func _pick(meeple : Meeple) -> void:
	if _picked != null:
		_picked.set_highlighted(false)
	_picked = meeple
	if _picked != null:
		_picked.set_highlighted(true)
		_update_meeple_label()
	meeple_label.visible = _picked != null
	_show_readout()
	queue_redraw()

func _show_readout() -> void:
	readout.visible = stats_label.visible or meeple_label.visible

func _on_stats_toggled(on : bool) -> void:
	stats_label.visible = on
	_show_readout()
	stats_label.text = "Stats: measuring"
	_stats_started = Time.get_ticks_usec()
	_stats_frames = 0
	_last_found = grid.paths_found
	_last_usec = grid.path_usec

func _on_pick_toggled(on : bool) -> void:
	if not on:
		_pick(null)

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

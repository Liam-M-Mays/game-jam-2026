extends GameTest
## How meeples find their way (#16). How fast a cell is walked is also what it costs, so a route is the
## quickest way: around a building, or through it when going around takes longer. Nothing walls a meeple in.

const HUT_SCENE := preload("res://assets/Scenes/Buildings/small_hut.tscn")
const BUILDING_SPEED := 0.25

## A square of cells with a walk grid, and no trees, rocks or start building.
class WalkTestGrid extends Grid:
	func _ready() -> void:
		building_speed = BUILDING_SPEED
		var template : Sprite2D = CELL.instantiate()
		_cell_scale = template.scale
		_cell_offset = template.offset
		_cell_layer = CellLayer.new(template)
		template.free()
		add_child(_cell_layer)
		_meeple_look = MEEPLE.instantiate()
		_build_cells()
		_build_walk()
		walk.finish_load()

	func _exit_tree() -> void:
		for meeple in _meeples:
			meeple.free_item()
		_meeples.clear()
		_meeple_look.free()
		_clear_drops()

	func at(x : int, y : int) -> Cell:
		return _cell_or_null(Vector2i(x, y))

	func hut(x : int, y : int) -> void:
		place(HUT_SCENE.instantiate(), [at(x, y)] as Array[Cell])

var _world : Node2D
var _grid : WalkTestGrid


func _set_up(size : int) -> void:
	await tree.process_frame
	_world = Node2D.new()
	tree.root.add_child(_world)
	_grid = WalkTestGrid.new()
	_grid.grid_size = size
	_world.add_child(_grid)


func after_each() -> void:
	JobSystem.reset()
	JobSystem.workers.clear()
	if is_instance_valid(_world):
		_world.free()
	Inventory.reset()


## How long `route` takes from `from`, by the speed of each of its pieces.
func _time(from : Vector2, route : Dictionary) -> float:
	var time := 0.0
	var points : PackedVector2Array = route["points"]
	for i in points.size():
		time += from.distance_to(points[i]) / _grid.walk.speeds[route["ground"][i]]
		from = points[i]
	return time


func test_a_route_goes_around_a_hut_but_through_a_long_wall() -> void:
	await _set_up(40)
	_grid.hut(20, 10)
	var around := _grid.walk.find_route(_grid.at(16, 10).position, _grid.at(24, 10).position)
	check(not around["ground"].has(WalkGrid.BUILDING), "it walks around a single hut")
	for x in range(1, 39):
		_grid.hut(x, 30)
	var from := _grid.at(20, 26).position
	var to := _grid.at(20, 34).position
	var through := _grid.walk.find_route(from, to)
	check(through["ground"].has(WalkGrid.BUILDING), "it walks through a long wall")
	check(_time(from, through) <= _grid.walk.line_time(from, to) + 0.1, "it is no slower than the straight line")


func test_nothing_walls_a_meeple_in() -> void:
	await _set_up(20)
	for x in range(8, 13):
		for y in range(8, 13):
			if x in [8, 12] or y in [8, 12]:
				_grid.hut(x, y)
	var meeple := _grid.spawn_meeple(_grid.at(10, 10).position)
	meeple.move_to(_grid.to_global(_grid.at(3, 10).position))
	for frame in range(1200):
		_grid._serve_paths()
		if meeple.has_arrived():
			break
		meeple.tick(1.0 / 60.0)
	check(meeple.has_arrived(), "it gets out of a closed ring of huts")


func test_a_path_down_the_grid_is_one_path() -> void:
	await _set_up(30)
	var walk := _grid.walk
	walk.add_road_kind(2.0)
	for y in range(5, 25):
		walk.set_road(Vector2i(15, y), 0)
	var way := walk.straight_way(_grid.at(15, 6).position, _grid.at(15, 23).position)
	check_eq(way["ground"], PackedByteArray([WalkGrid.ROAD]), "a walk along it is on the path all the way")


func test_a_path_is_worth_the_time_it_saves() -> void:
	await _set_up(44)
	var walk := _grid.walk
	walk.add_road_kind(3.0)
	# A path one side and back again: 6 rows up, 30 cells along and 6 rows down.
	for y in range(4, 11):
		walk.set_road(Vector2i(5, y), 0)
		walk.set_road(Vector2i(35, y), 0)
	for x in range(5, 36):
		walk.set_road(Vector2i(x, 4), 0)
	var from := _grid.at(5, 10).position
	var to := _grid.at(35, 10).position
	var route := walk.find_route(from, to)
	check(route["ground"].has(WalkGrid.ROAD), "at 3 times the speed it is worth the detour")
	check(_time(from, route) < walk.line_time(from, to), "and quicker than going straight")
	# The same path at barely more than walking speed is not worth it.
	walk.add_road_kind(1.05)
	for coords in [5, 35]:
		for y in range(4, 11):
			walk.set_road(Vector2i(coords, y), 1)
	for x in range(5, 36):
		walk.set_road(Vector2i(x, 4), 1)
	check(walk.find_route(from, to)["points"].size() <= 3, "at 1.05 times the speed it walks straight")


func test_a_short_trip_takes_the_path_beside_it() -> void:
	await _set_up(30)
	var walk := _grid.walk
	walk.add_road_kind(1.5)
	for x in range(10, 16):
		walk.set_road(Vector2i(x, 10), 0)
	var meeple := _grid.spawn_meeple(_grid.at(10, 9).position)
	meeple.move_to(_grid.to_global(_grid.at(15, 9).position))
	_grid._serve_paths()
	check(meeple._path_ground.has(WalkGrid.ROAD), "it steps over to a path one cell away")


func test_a_building_placed_in_the_way_sends_meeples_around_it() -> void:
	await _set_up(30)
	var idle := _grid.spawn_meeple(_grid.at(15, 10).position)
	idle.stop()
	var walking := _grid.spawn_meeple(_grid.at(8, 10).position)
	walking.move_to(_grid.to_global(_grid.at(22, 10).position))
	_grid.hut(15, 10)
	var inside := 0
	for frame in range(900):
		_grid._serve_paths()
		if not walking.has_arrived():
			walking.tick(1.0 / 60.0)
			if not _grid.walk.is_open(walking.position):
				inside += 1
		if not idle.has_arrived():
			idle.tick(1.0 / 60.0)
	check_eq(inside, 0, "the meeple on its way walks around the new hut")
	check(walking.has_arrived(), "and still gets there")
	check(_grid.walk.is_open(idle.position), "the meeple standing there walked off it")

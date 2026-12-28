extends GameTest
## How meeples find their way around buildings (#16). The shipped buildings never wall anything off;
## a walk area blocks just the fine cells it lists; a route never crosses a walk area; and a building
## placed on meeples sends them around it.

## Every building whose walk area meeples walk around, 1 and 2 cells wide.
const BLOCKING : Array[PackedScene] = [
	preload("res://assets/Scenes/Buildings/barn.tscn"),
	preload("res://assets/Scenes/Buildings/lumberjack.tscn"),
	preload("res://assets/Scenes/Buildings/miner.tscn"),
	preload("res://assets/Scenes/Buildings/windmill.tscn"),
	preload("res://assets/Scenes/Buildings/town_hall.tscn"),
	preload("res://assets/Scenes/Buildings/small_hut.tscn"),
	preload("res://assets/Scenes/Buildings/silo.tscn"),
	preload("res://assets/Scenes/Buildings/wood_pile.tscn"),
	preload("res://assets/Scenes/Buildings/stone_pile.tscn"),
]
## Any building two cells wide.
const WIDE_SCENE := preload("res://assets/Scenes/Buildings/miner.tscn")

## A square of cells with a walk grid, and no trees, rocks or start building.
class WalkTestGrid extends Grid:
	func _ready() -> void:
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

var _world : Node2D
var _grid : WalkTestGrid
var _rng := RandomNumberGenerator.new()


func _set_up(size : int) -> void:
	await tree.process_frame
	_rng.seed = 16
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


## Fills row `y` from `x` to `end` with buildings picked at random, side by side. One that is 2 cells deep
## reaches into the next row, and is left out where it does not fit.
func _fill_row(y : int, x : int, end : int, gap_chance := 0.0) -> Array[Building]:
	var placed : Array[Building] = []
	while x < end:
		var building : Building = BLOCKING[_rng.randi() % BLOCKING.size()].instantiate()
		if x + building.footprint > end or _rng.randf() < gap_chance:
			building.free()
			x += 1
			continue
		var cells := _grid._free_cells(Vector2i(x, y), building.footprint, building.footprint_depth)
		if cells.is_empty():
			building.free()
			x += 1
			continue
		_grid.place(building, cells)
		placed.append(building)
		x += building.footprint
	return placed


## Where a meeple sent to `building` stops, as move_to aims it.
func _goal_of(building : Building, from : Vector2) -> Vector2:
	return _grid.walk.reach_point(building.position + Meeple.SORT_BIAS, building.cells, from)


func test_shipped_buildings_never_wall_anything_off() -> void:
	await _set_up(16)
	var placed : Array[Building] = []
	for y in range(1, 15):
		placed.append_array(_fill_row(y, 0, 16))
	var walk := _grid.walk
	walk._relabel()
	var labels := {}
	for label in walk._run_label:
		labels[label] = true
	check_eq(labels.size(), 1, "every free spot is joined to every other")
	var region := walk._run_label[0]
	var cut_off := 0
	for building in placed:
		if walk._region(walk.cell_key(_goal_of(building, Vector2.ZERO))) != region:
			cut_off += 1
	check_eq(cut_off, 0, "every building can be reached")


func test_a_walk_area_blocks_just_the_fine_cells_it_lists() -> void:
	await _set_up(20)
	var walk := _grid.walk
	# Two of these lie off the 2 by 2 footprint and block nothing.
	var area : Array[Vector2i] = [Vector2i(0, 0), Vector2i(3, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(4, 0), Vector2i(0, -1)]
	var wrong := 0
	# Seven rows in a row, since each row of cells sits differently on the fine columns.
	for y in range(2, 9):
		var site : Building = WIDE_SCENE.instantiate()
		site.walk_cells = area
		site.footprint_depth = 2
		var cells : Array[Cell] = [_grid.at(5, y), _grid.at(6, y), _grid.at(5, y + 1), _grid.at(6, y + 1)]
		var before := walk._solid.duplicate()
		_grid.place(site, cells)
		var blocked := 0
		for k in range(before.size()):
			if walk._solid[k] == before[k]:
				continue
			blocked += 1
			# The fine cell's centre says which cell of the footprint it is in, and which quarter.
			var centre := walk._centre(Vector2i(k % walk._w + walk._i0, k / walk._w + walk._j0))
			var cell := _grid.cell_at(_grid.to_global(centre * walk._scale))
			var at := cells.find(cell)
			if at < 0:
				wrong += 1
				continue
			var anchor := cell.position / walk._scale
			var fine := Vector2i(2 * (at % 2) + (1 if centre.x >= anchor.x else 0), 2 * (at / 2) + (1 if centre.y > anchor.y else 0))
			if not area.has(fine):
				wrong += 1
		check_eq(blocked, 4, "row %d: only the four fine cells on the footprint are blocked" % y)
		_grid.lift(site)
		_grid.remove_child(site)
		site.free()
		check_eq(walk._solid, before, "row %d: lifting it frees them again" % y)
	check_eq(wrong, 0, "each blocked fine cell is the one the walk area lists")


func test_a_route_never_crosses_a_base_and_ends_on_its_building() -> void:
	await _set_up(24)
	var placed : Array[Building] = []
	for y in range(1, 23):
		placed.append_array(_fill_row(y, 0, 24, 0.3))
	var walk := _grid.walk
	var crossed := 0
	var missed := 0
	for trip in range(150):
		var cell := _grid.at(_rng.randi_range(0, 23), _rng.randi_range(0, 23))
		var from := walk.free_point(cell.position + Vector2(_rng.randf_range(-30, 30), _rng.randf_range(-20, 20)))
		if not walk.is_free(from):
			continue
		var building := placed[_rng.randi() % placed.size()]
		# Half the trips aim at the middle of the building's base, as a loose drop under it would.
		var aim := building.position + (Vector2(10, -12) if trip % 2 == 0 else Meeple.SORT_BIAS)
		var goal := walk.reach_point(aim, building.cells, from)
		var route := walk.find_route(from, goal)
		var points : PackedVector2Array = route["points"]
		var last := from
		for point in points:
			var steps := ceili(last.distance_to(point) / 2.5)
			for k in range(steps + 1):
				if not walk.is_free(last.lerp(point, float(k) / maxi(steps, 1))):
					crossed += 1
					break
			last = point
		if points.is_empty() or not building.cells.has(_grid.cell_at(_grid.to_global(last))):
			missed += 1
	check_eq(crossed, 0, "no leg of a route crosses a base")
	check_eq(missed, 0, "every route to a building ends on one of its cells")


func test_a_building_placed_on_meeples_sends_them_around_it() -> void:
	await _set_up(20)
	var cells : Array[Cell] = [_grid.at(8, 10), _grid.at(9, 10)]
	var anchor := cells[0].position
	var standing := _grid.spawn_meeple(anchor + Vector2(35, -12))
	var walking := _grid.spawn_meeple(anchor + Vector2(-300, -12))
	standing.move_to(_grid.to_global(anchor + Vector2(35, -80)))
	walking.move_to(_grid.to_global(anchor + Vector2(400, -12)))
	var site : Building = WIDE_SCENE.instantiate()
	_grid.place(site, cells)
	var walk := _grid.walk
	check(not walk.is_free(anchor + Vector2(35, -12)), "the site's base covers where the meeple stood")
	check(walk.is_free(standing.position), "the meeple on the site stepped off its base")
	var meeples : Array[Meeple] = [standing, walking]
	var inside := 0
	var arrived := 0
	for frame in range(900):
		_grid._serve_paths()
		for meeple in meeples:
			if meeple.has_arrived():
				continue
			meeple.tick(1.0 / 60.0)
			if not walk.is_free(meeple.position):
				inside += 1
			if meeple.has_arrived():
				arrived += 1
	check_eq(inside, 0, "neither meeple walks over the base")
	check_eq(arrived, 2, "both meeples still reach where they were going")
	after_each()

	# A wall of buildings with a gap, so the way from above it to below turns, then one put across a
	# leg after the first, which the meeple has not reached yet.
	await _set_up(30)
	walk = _grid.walk
	for x in range(2, 28, 2):
		if x != 14:
			_grid.place(WIDE_SCENE.instantiate(), [_grid.at(x, 14), _grid.at(x + 1, 14)] as Array[Cell])
	var meeple := _grid.spawn_meeple(_grid.at(4, 6).position)
	meeple.move_to(_grid.to_global(_grid.at(18, 24).position))
	_grid._serve_paths()
	var way := meeple._path.duplicate()
	var later := false
	for k in range(1, way.size()):
		for step in range(1, 10):
			var cell := _grid.cell_at(_grid.to_global(way[k - 1].lerp(way[k], step / 10.0)))
			var right := _grid.cell_at_coords(_grid.coords_of(cell) + Vector2i(1, 0)) if cell != null else null
			if cell == null or right == null or cell.occupant != null or right.occupant != null:
				continue
			var wide : Building = WIDE_SCENE.instantiate()
			_grid.place(wide, [cell, right] as Array[Cell])
			later = not walk.clear_line(way[k - 1], way[k]) and walk.clear_line(meeple.position, way[0])
			if later:
				break
			_grid.lift(wide)
			_grid.remove_child(wide)
			wide.free()
		if later:
			break
	check(later, "a building crosses a later leg of the way and not the first")
	inside = 0
	for frame in range(1800):
		_grid._serve_paths()
		if meeple.has_arrived():
			break
		meeple.tick(1.0 / 60.0)
		if not walk.is_free(meeple.position):
			inside += 1
	check_eq(inside, 0, "the meeple does not walk over a building put across a later leg")
	check(meeple.has_arrived(), "the meeple still gets there")


func test_a_trip_takes_the_faster_of_two_roads() -> void:
	await _set_up(44)
	var walk := _grid.walk
	walk.add_road_kind(1.5, 1.1)
	walk.add_road_kind(3.0, 1.0)
	var from := _grid.at(5, 10).position
	var to := _grid.at(35, 10).position
	var away := 3 * WalkGrid.CELL_SIZE.y * walk._scale.y
	# A ring of road: a slow and a fast road the same length, one above the trip and one below, joined
	# at both ends. Then the same with the two swapped.
	for fast_row in [6, 14]:
		for y in range(7, 14):
			walk.set_road(Vector2i(5, y), 0)
			walk.set_road(Vector2i(35, y), 0)
		for x in range(5, 36):
			walk.set_road(Vector2i(x, 6), 1 if fast_row == 6 else 0)
			walk.set_road(Vector2i(x, 14), 1 if fast_row == 14 else 0)
		var route := walk.find_route(from, to)
		var points : PackedVector2Array = route["points"]
		var road : PackedByteArray = route["road"]
		var went_up := false
		var went_down := false
		for point in points:
			went_up = went_up or point.y < from.y - away
			went_down = went_down or point.y > from.y + away
		check(road.has(2), "the trip walks part of the way on the fast road, row %d" % fast_row)
		check_eq([went_up, went_down], [fast_row == 6, fast_row == 14], "the trip goes round by the fast road, row %d" % fast_row)
	# One slow cell in the middle of the fast road slows only that piece, not the whole straight row.
	walk.set_road(Vector2i(20, 14), 0)
	var route := walk.find_route(from, to)
	var points : PackedVector2Array = route["points"]
	var road : PackedByteArray = route["road"]
	var fast_length := 0.0
	var at := from
	for i in range(points.size()):
		if road[i] == 2:
			fast_length += at.distance_to(points[i])
		at = points[i]
	check(fast_length > 25 * WalkGrid.CELL_SIZE.x * walk._scale.x, "the trip walks the rest of the fast road fast")

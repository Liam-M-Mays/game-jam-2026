extends GameTest
## How meeples find their way around buildings (#16). A building's base is kept inside its own cells,
## so buildings never wall anything off; a route never crosses a base; and a building placed on meeples
## sends them around it.

## Every building whose base meeples walk around, 1 and 2 cells wide.
const BLOCKING : Array[PackedScene] = [
	preload("res://assets/Scenes/Buildings/barn.tscn"),
	preload("res://assets/Scenes/Buildings/hut_build.tscn"),
	preload("res://assets/Scenes/Buildings/lumberjack.tscn"),
	preload("res://assets/Scenes/Buildings/miner.tscn"),
	preload("res://assets/Scenes/Buildings/windmill.tscn"),
	preload("res://assets/Scenes/Buildings/town_hall.tscn"),
	preload("res://assets/Scenes/Buildings/stone_hut.tscn"),
	preload("res://assets/Scenes/Buildings/small_hut.tscn"),
	preload("res://assets/Scenes/Buildings/silo.tscn"),
	preload("res://assets/Scenes/Buildings/wood_pile.tscn"),
	preload("res://assets/Scenes/Buildings/stone_pile.tscn"),
]
const HUT_SCENE := preload("res://assets/Scenes/Buildings/hut_build.tscn")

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


## Fills row `y` from `x` to `end` with buildings picked at random, side by side. A building's base is
## grown to `grow` art pixels past its cells on every side when `grow` is above 0.
func _fill_row(y : int, x : int, end : int, grow := 0.0, gap_chance := 0.0) -> Array[Building]:
	var placed : Array[Building] = []
	while x < end:
		var building : Building = BLOCKING[_rng.randi() % BLOCKING.size()].instantiate()
		if x + building.footprint > end or _rng.randf() < gap_chance:
			building.free()
			x += 1
			continue
		if grow > 0.0:
			var base : ReferenceRect = building.get_node("Base")
			base.offset_left = -4.0 - grow
			base.offset_top = -2.5 - grow
			base.offset_right = 7.0 * building.footprint - 4.0 + grow
			base.offset_bottom = 2.5 + grow
		var cells : Array[Cell] = []
		for i in range(building.footprint):
			cells.append(_grid.at(x + i, y))
		_grid.place(building, cells)
		placed.append(building)
		x += building.footprint
	return placed


## Where a meeple sent to `building` stops, as move_to aims it.
func _goal_of(building : Building, from : Vector2) -> Vector2:
	return _grid.walk.reach_point(building.position + Meeple.SORT_BIAS, building.cells, from)


func test_buildings_never_wall_anything_off() -> void:
	for grow in [0.0, 30.0]:
		await _set_up(16)
		var placed : Array[Building] = []
		for y in range(1, 15):
			placed.append_array(_fill_row(y, 0, 16, grow))
		var walk := _grid.walk
		walk._relabel()
		var labels := {}
		for label in walk._run_label:
			labels[label] = true
		check_eq(labels.size(), 1, "every free spot is joined to every other, with bases grown by %s" % grow)
		var region := walk._run_label[0]
		var cut_off := 0
		for building in placed:
			if walk._region(walk.cell_key(_goal_of(building, Vector2.ZERO))) != region:
				cut_off += 1
		check_eq(cut_off, 0, "every building can be reached, with bases grown by %s" % grow)
		after_each()


func test_a_route_never_crosses_a_base_and_ends_on_its_building() -> void:
	await _set_up(24)
	var placed : Array[Building] = []
	for y in range(1, 23):
		placed.append_array(_fill_row(y, 0, 24, 0.0, 0.3))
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
	var site : Building = HUT_SCENE.instantiate()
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

	# A wall of huts with a gap, so the way from above it to below turns, then a hut put across a
	# leg after the first, which the meeple has not reached yet.
	await _set_up(30)
	walk = _grid.walk
	for x in range(2, 28, 2):
		if x != 14:
			_grid.place(HUT_SCENE.instantiate(), [_grid.at(x, 14), _grid.at(x + 1, 14)] as Array[Cell])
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
			var hut : Building = HUT_SCENE.instantiate()
			_grid.place(hut, [cell, right] as Array[Cell])
			later = not walk.clear_line(way[k - 1], way[k]) and walk.clear_line(meeple.position, way[0])
			if later:
				break
			_grid.lift(hut)
			_grid.remove_child(hut)
			hut.free()
		if later:
			break
	check(later, "a hut crosses a later leg of the way and not the first")
	inside = 0
	for frame in range(1800):
		_grid._serve_paths()
		if meeple.has_arrived():
			break
		meeple.tick(1.0 / 60.0)
		if not walk.is_free(meeple.position):
			inside += 1
	check_eq(inside, 0, "the meeple does not walk over a hut put across a later leg")
	check(meeple.has_arrived(), "the meeple still gets there")

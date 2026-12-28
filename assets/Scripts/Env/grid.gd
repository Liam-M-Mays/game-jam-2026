extends Node2D
class_name Grid

const CELL := preload("res://assets/Scenes/Env/cell.tscn")
const MEEPLE := preload("res://assets/Scenes/Meeple/meeple.tscn")
const NEIGHBOURS : Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1),
]
## The two cells that touch a cell only at a corner, on the skewed grid. Not neighbours: nothing walks or grows across them.
const CORNERS : Array[Vector2i] = [Vector2i(1, -1), Vector2i(-1, 1)]
const CELL_OUTLINE : Array[Vector2] = [
	Vector2(2, 2), Vector2(5, -1), Vector2(5, -2), Vector2(-2, -2), Vector2(-5, 1), Vector2(-5, 2),
]
## The step from a cell to the one on its right, and to the row below, in art pixels. Each row also starts
## ROW_LEAN pixels further left than the row above it, so the grid leans right at the top, like the art.
const CELL_STEP := Vector2i(8, 5)
const ROW_LEAN := 5

@export var grid_size := 50
@export var ground_sprites : Array[Sprite2D] = []
@export var ground_cover : Sprite2D
@export var start_building : PackedScene
@export var spawnables : Array[PackedScene] = []
@export var generation_seed := 0
@export var respawn_interval := 2.0

@export var building_clearance := 4
## How fast meeples walk through a building, as a share of their speed on open ground. It is the cost too: at 0.3
## a building's cell counts as 3.3 cells, so they walk through one only when the way around is longer than that.
@export_range(0.05, 1.0, 0.05) var building_speed := 0.3
## How long finding meeples' routes may take each frame, in milliseconds. Meeples whose turn has not come
## walk straight meanwhile when the line is clear, else stand and wait, usually a frame or two.
@export var path_budget_ms := 1.0

@export_group("Round world")
## About how many cells a round world on the ground has. A dev setting. 0 keeps the cells on the
## ground sprites, as on the giant.
@export var world_cells := 0
## How far the edge of a round world goes in and out, as a share of its radius.
@export_range(0.0, 0.5) var edge_wobble := 0.08
## The ground of a round world. It moves to the middle of the world and takes its shape.
@export var round_ground : YardGround
@export_group("Water")
## How many rivers a round world has. The first crosses it and the others join it. Each has a side stream.
@export_range(0, 6) var rivers := 0
## About how wide a river is, in cells.
@export_range(1.0, 12.0, 0.5) var river_width := 3.5
## The share of a round world that is lakes and ponds.
@export_range(0.0, 0.3, 0.005) var lake_share := 0.0
## How fast meeples wade through water, as a share of their speed on open ground. It is the cost too, as with buildings.
@export_range(0.05, 1.0, 0.05) var water_speed := 0.3
@export_group("")

## A new village starts at least this many cells from water, and with some water no further than WATER_IN_REACH.
const WATER_CLEARANCE := 8
const WATER_IN_REACH := 26
const SPAWN_ATTEMPTS := 100
## How many cells right of a building a tree or rock can be and still reach under its art.
const PIN_REACH := 4
## The cells on the giant. A round world gets more of each kind by its size compared to this.
const GIANT_CELLS := 1818
## How many points along the edge of a round world get their own distance from the middle.
const EDGE_POINTS := 360
## How far the drawn area of a round world reaches past its edge, in art pixels, so its last cells are drawn whole.
const OUTLINE_ROOM := 32.0
## While more than this many meeples wait for a route, as after loading a save, finding routes may
## take BUSY_PATH_BUDGET_MS a frame, so the queue empties.
const PATH_BACKLOG := 30
const BUSY_PATH_BUDGET_MS := 6.0
## The side of a bucket of trees, rocks and bushes, in cells. See AreaIndex.
const STANDING_AREA_CELLS := 4
## Where dark and light land are on the spawn curves of trees, rocks and bushes. The big ones grow at the low end, the small ones at the high end.
const DARK_LAND := 0.15
const LIGHT_LAND := 0.85

class Spawnable:
	var scene : PackedScene
	var target : int
	var respawn_chance : float
	var footprint : int
	var curve : Curve
	var cluster_bonus : float
	var max_weight : float
	## A copy of the scene, out of the tree. Rows draw from its look and lumberjacks read its drops.
	var template : Harvestable
	## The click box around a tree or rock's position, read from the scene's Area2D.
	var hit_box : Rect2
	var count := 0
	## Where the trees, rocks or bushes of this kind stand, so the nearest is found without checking them all.
	var area : AreaIndex

var _cells : Array[Array] = []
var _cell_scale : Vector2
var _cell_offset : Vector2
var _edge_distance := {}
## The YardGround.Land of each spot of the grid, row by row. Empty when the ground is not a YardGround.
var _lands := PackedByteArray()
## The rivers and lakes, on each of whose cells it stands as the occupant. Null in a world with none.
var water : Water
var _rng := RandomNumberGenerator.new()
var _spawnables : Array[Spawnable] = []
var _spots : Array = []
var _respawn_timer := 0.0
var _coords_of := {}
var _keep_clear : Array[Cell] = []
var _building_cells : Array[Vector2i] = []
var _cell_layer : CellLayer
## The kind of road on each cell that has one, by coords. Meeples on a long trip go by road when it is
## about as quick, and walk faster on it (see WalkGrid). A building placed on a road takes it away, and
## trees, rocks and bushes do not grow there.
var _roads : Dictionary[Vector2i, int] = {}
## A copy of each kind of road's scene, out of the tree, by kind number. See road_kind.
var _road_kinds : Array[Road] = []
## Null on test grids that skip _ready.
var _road_layer : RoadLayer
var _meeple_look : MeepleLook
var _meeples : Array[Meeple] = []
## One copy of each drop scene, out of the tree. Every drop draws from the copy of its scene.
var _drop_looks : Dictionary[PackedScene, DropLook] = {}
var _awake : Array[Standing] = []
var _hovered : Array[Standing] = []
var _rows : Dictionary[float, StandingRow] = {}
var _reach_rows := 0
## Bushes that grow back while their row draws them.
var _regrowing : Array[Standing] = []
var _amount_scale := 1.0
var _round_middle := Vector2i.ZERO
var _round_radius := 0.0
## Where meeples can walk, and their routes. Null on test grids that skip _ready.
var walk : WalkGrid
## Meeples waiting for a route, served in turn at the start of each frame.
var _path_queue : Array[Meeple] = []
## How many routes have been searched for, and the time the route queue took in microseconds, since the world opened.
## The dev tools read them.
var paths_found := 0
var path_usec := 0
## The time the meeples took to move, work and draw, in microseconds, since the world opened. Measured in debug
## builds only, for the dev tools' Perf overlay.
var meeple_usec := 0
var _measure := OS.is_debug_build()

func _ready() -> void:
	var started := Time.get_ticks_usec()
	var loading := SaveGame.has_pending()
	if loading:
		generation_seed = SaveGame.pending_seed()
	_meeple_look = MEEPLE.instantiate()
	var template : Sprite2D = CELL.instantiate()
	_cell_scale = template.scale
	_cell_offset = template.offset
	_cell_layer = CellLayer.new(template)
	template.free()
	# Added before the cell layer, so placement lights draw over roads.
	_road_layer = RoadLayer.new(self, _roads, _road_kinds, _cell_scale)
	add_child(_road_layer)
	add_child(_cell_layer)
	if world_cells > 0:
		_seed_world()
		_build_round_world()
		_make_water(loading)
	else:
		_build_cells()
		_compute_edge_distance()
		_seed_world()
	_build_walk()
	if loading:
		_spawnables = _load_spawnables()
		_spots = _edge_distance.keys()
		SaveGame.restore_world(self)
	else:
		_place_start_building()
		_generate_resources()
	walk.finish_load()
	SaveGame.world_opened(self)
	if OS.is_debug_build():
		print("World built in %d ms, %d cells" % [(Time.get_ticks_usec() - started) / 1000, _coords_of.size()])

func _exit_tree() -> void:
	SaveGame.world_closed(self)
	_clear_drops()
	for meeple in _meeples:
		meeple.free_item()
	_meeples.clear()
	_path_queue.clear()
	JobSystem.workers.clear()
	_meeple_look.free()
	for road in _road_kinds:
		road.free()
	_road_kinds.clear()
	# Trees, rocks and bushes are RefCounted data in two reference loops: kind -> area -> item -> kind,
	# and item -> cell -> occupant -> item. Break both, or every item and its cells leak when the level closes.
	for s in _spawnables:
		s.template.free()
		s.area = null
	for cell : Cell in _coords_of:
		cell.occupant = null

## The seed this world was made from. The same seed makes the same cells and ground again.
func world_seed() -> int:
	return _rng.seed

## The grid numbers of `cell`, for saving.
func coords_of(cell : Cell) -> Vector2i:
	return _coords_of.get(cell, Vector2i(-1, -1))

## The cell at grid numbers `coords`, or null.
func cell_at_coords(coords : Vector2i) -> Cell:
	return _cell_or_null(coords)

## Every tree, rock and bush on the grid, once each.
func all_standing() -> Array[Standing]:
	var found : Array[Standing] = []
	var seen := {}
	for cell : Cell in _coords_of:
		var item := cell.occupant as Standing
		if item != null and not seen.has(item):
			seen[item] = true
			found.append(item)
	return found

## Puts a tree, rock or bush of `scene` back on the cells at `coords`, when loading a save.
## Null when that kind is not on this grid or its cells are taken.
func restore_standing(scene : PackedScene, coords : Vector2i) -> Standing:
	for kind in _spawnables:
		if kind.scene.resource_path != scene.resource_path:
			continue
		var cells := _free_cells(coords, kind.footprint)
		return _add_standing(kind, cells) if not cells.is_empty() else null
	return null

## Keeps the cells around the Town Hall free of new trees and rocks, as a new game does.
func keep_clear_around(building : Building) -> void:
	_keep_clear = cells_around(building)

## Adds a meeple at `at`, in this grid's space, and gives it to the jobs. One that would stand on a
## building's base steps off it.
func spawn_meeple(at : Vector2) -> Meeple:
	if walk != null:
		at = walk.open_point(at)
	var meeple := Meeple.new(self, _meeple_look, at)
	_meeples.append(meeple)
	JobSystem.add_worker(meeple)
	return meeple

## How far from a cell's position a point in that cell can be, in this grid's space, with room to spare.
func cell_reach() -> float:
	return (_cell_offset.length() + 10.0) * maxf(_cell_scale.x, _cell_scale.y)

## The side of a square `cells` cells wide, in this grid's space.
func area_size(cells : int) -> float:
	return CELL_STEP.x * cells * _cell_scale.x

## The free tree, rock or bush nearest `at`, in this grid's space, of a kind whose look `accept` takes.
## Null when there is none.
func nearest_standing(at : Vector2, accept : Callable) -> Standing:
	var best : Standing = null
	var best_distance := INF
	for kind in _spawnables:
		if kind.area == null or not accept.call(kind.template):
			continue
		var found : Standing = kind.area.best(at, func(item : Standing) -> float:
			return at.distance_squared_to(item.position) if item.is_free() else INF,
			func(away : float) -> float: return away * away, best_distance)
		if found != null:
			best = found
			best_distance = at.distance_squared_to(found.position)
	return best

## Adds a drop of `scene` at `at`, in this grid's space, and gives it to Inventory.
func add_drop(scene : PackedScene, at : Vector2) -> ResourceDrop:
	if not _drop_looks.has(scene):
		_drop_looks[scene] = scene.instantiate()
	var drop := ResourceDrop.new(self, _drop_looks[scene], at)
	Inventory.register(drop)
	return drop

func _clear_drops() -> void:
	Inventory.clear_drops()
	for look in _drop_looks.values():
		look.free()
	_drop_looks.clear()

func _unhandled_input(event : InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		for s in _hovered:
			s.node._on_clicked()

func cell_at(world_pos : Vector2) -> Cell:
	return _cell_or_null(_coords_at(world_pos))

## The cells whose outline touches a circle of `radius` around `world_pos`, in this grid's space.
func cells_near(world_pos : Vector2, radius : float) -> Array[Cell]:
	var found : Array[Cell] = []
	var center := _coords_at(world_pos)
	var local := to_local(world_pos)
	var rows := ceili(radius / (_cell_scale.y * CELL_STEP.y)) + 1
	var columns := ceili(radius / (_cell_scale.x * CELL_STEP.x)) + rows
	for dy in range(-rows, rows + 1):
		for dx in range(-columns, columns + 1):
			var cell := _cell_or_null(center + Vector2i(dx, dy))
			if cell != null and _touches(cell, local, radius):
				found.append(cell)
	return found

func _touches(cell : Cell, local : Vector2, radius : float) -> bool:
	var point := (local - cell.position) / _cell_scale
	var outline := PackedVector2Array(CELL_OUTLINE)
	if Geometry2D.is_point_in_polygon(point, outline):
		return true
	for i in range(outline.size()):
		var closest := Geometry2D.get_closest_point_to_segment(point, outline[i - 1], outline[i])
		if (closest - point).length() * _cell_scale.x <= radius:
			return true
	return false

func free_cells_at(world_pos : Vector2, width := 1, depth := 1) -> Array[Cell]:
	return _free_cells(_coords_at(world_pos), width, depth)

## Every cell a `width` by `depth` footprint at `world_pos` would stand on, taken or not.
func cells_under(world_pos : Vector2, width := 1, depth := 1) -> Array[Cell]:
	var found : Array[Cell] = []
	var coords := _coords_at(world_pos)
	for row in range(depth):
		for i in range(width):
			var cell := _cell_or_null(coords + Vector2i(i, row))
			if cell != null:
				found.append(cell)
	return found

## The cells that touch `group` on any side or corner, not counting the cells of `group` itself.
func cells_next_to(group : Array[Cell]) -> Array[Cell]:
	var found : Array[Cell] = []
	for cell in group:
		for offset in NEIGHBOURS + CORNERS:
			var near := _cell_or_null(_coords_of[cell] + offset)
			if near != null and not group.has(near) and not found.has(near):
				found.append(near)
	return found

func cells_around(obj : GridObject, radius := 1) -> Array[Cell]:
	var found : Array[Cell] = []
	for cell in obj.cells:
		var center : Vector2i = _coords_of.get(cell, Vector2i(-1, -1))
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				var offset := Vector2i(dx, dy)
				if _hex_distance(offset) > radius:
					continue
				var near := _cell_or_null(center + offset)
				if near != null and near.occupant == null and not found.has(near):
					found.append(near)
	return found

func cells_at_offsets(origin : Cell, offsets : Array[Vector2i]) -> Array[Cell]:
	var found : Array[Cell] = []
	for offset in offsets:
		var cell := _cell_or_null(_coords_of[origin] + offset)
		if cell != null:
			found.append(cell)
	return found

func place(obj : GridObject, cells : Array[Cell]) -> void:
	obj.grid = self
	obj.position = cells[0].position
	obj.cells = cells
	for cell in cells:
		cell.occupant = obj
	if obj.get_parent() == self:
		move_child(obj, -1)
	else:
		add_child(obj)
	if obj is Building:
		for cell in cells:
			_building_cells.append(_coords_of[cell])
			remove_road(cell)
	_sort_into_row(obj)
	if obj is Building:
		_wake_right_of(obj as Building)
	if walk != null and obj.blocks_walking():
		walk.add_building(obj)
		_make_way(obj)

## Meeples standing about on the new building `obj` walk off it, and meeples whose way crosses it find a new
## one. Only the meeples whose way is near it are asked.
func _make_way(obj : GridObject) -> void:
	var box := Rect2(obj.position, Vector2.ZERO)
	for cell in obj.cells:
		box = box.expand(cell.position)
	box = box.grow(cell_reach())
	for meeple in _meeples:
		if meeple.way_box.intersects(box):
			meeple.make_way(box)

## Every meeple on this grid, dead ones too until they have faded. Do not change the list.
func meeples() -> Array[Meeple]:
	return _meeples

## How many trees, rocks and bushes stand on this grid.
func standing_count() -> int:
	var count := 0
	for kind in _spawnables:
		count += kind.count
	return count

## How many meeples wait for a route.
func path_queue_size() -> int:
	return _path_queue.size()

## Where `meeple` is in the route queue, 0 first. -1 when it is not waiting.
func path_queue_place(meeple : Meeple) -> int:
	return _path_queue.find(meeple)

## Finds `meeple` a route when its turn comes, at the start of a frame. See WalkGrid.find_route.
func queue_path(meeple : Meeple) -> void:
	_path_queue.append(meeple)

## Serves the meeples waiting for a route, oldest first, until this frame's time for it is used up.
func _serve_paths() -> void:
	if _path_queue.is_empty():
		return
	var budget := BUSY_PATH_BUDGET_MS if _path_queue.size() > PATH_BACKLOG else path_budget_ms
	var started := Time.get_ticks_usec()
	var served := 0
	while served < _path_queue.size():
		if _path_queue[served].find_path():
			paths_found += 1
		served += 1
		if Time.get_ticks_usec() - started >= budget * 1000.0:
			break
	_path_queue = _path_queue.slice(served)
	path_usec += Time.get_ticks_usec() - started

## Puts `obj` before the objects on its row that stand right of it, so the ones on the left draw behind.
func _sort_into_row(obj : GridObject) -> void:
	var coords : Vector2i = _coords_of[obj.cells[0]]
	for x in range(coords.x + 1, grid_size):
		var cell := _cell_or_null(Vector2i(x, coords.y))
		var other : Object = cell.occupant if cell != null else null
		if other is Standing:
			other = (other as Standing).node
		var node := other as GridObject
		if node != null and node != obj and node.position.y == obj.position.y:
			move_child(obj, node.get_index())
			return

## The kind number of the road scene `scene`, for add_road, or -1 when its root is not a Road. The first
## time a kind is asked for, a copy of its scene is kept, for its look and numbers.
func road_kind(scene : PackedScene) -> int:
	for kind in range(_road_kinds.size()):
		if _road_kinds[kind].scene_file_path == scene.resource_path:
			return kind
	var node := scene.instantiate()
	var road := node as Road
	if road == null:
		node.free()
		return -1
	_road_kinds.append(road)
	if walk != null:
		walk.add_road_kind(road.speed)
	return _road_kinds.size() - 1

## The copy of the scene of road kind `kind`, out of the tree.
func road_template(kind : int) -> Road:
	return _road_kinds[kind]

## True when `cell` has a road of any kind.
func has_road(cell : Cell) -> bool:
	return _roads.has(_coords_of.get(cell, Vector2i(-1, -1)))

## The kind of road on `cell`, or -1 when it has none.
func road_kind_at(cell : Cell) -> int:
	return _roads.get(_coords_of.get(cell, Vector2i(-1, -1)), -1)

## True when a road may go on `cell`: nothing stands on it. Land kept for a barn's farms is fine; a building placed later takes the road away.
func can_have_road(cell : Cell) -> bool:
	return cell.occupant == null and _coords_of.has(cell)

## Lays a road of kind `kind` on `cell`, in place of a road of another kind. Returns false when it has
## that road already or cannot have one.
func add_road(cell : Cell, kind : int) -> bool:
	if not can_have_road(cell) or road_kind_at(cell) == kind:
		return false
	_roads[_coords_of[cell]] = kind
	if walk != null:
		walk.set_road(_coords_of[cell], kind)
	_redraw_roads()
	return true

## Takes the road off `cell`. Returns false when it had none.
func remove_road(cell : Cell) -> bool:
	var coords : Vector2i = _coords_of.get(cell, Vector2i(-1, -1))
	if not _roads.erase(coords):
		return false
	if walk != null:
		walk.set_road(coords, -1)
	_redraw_roads()
	return true

## The coords of every road, by the path of its kind's scene, for saving.
func saved_roads() -> Dictionary:
	var saved := {}
	for coords in _roads:
		var path := _road_kinds[_roads[coords]].scene_file_path
		if not saved.has(path):
			saved[path] = []
		saved[path].append(coords)
	return saved

## Puts back a saved road of kind `kind`, if its cell exists and nothing stands on it.
func restore_road(coords : Vector2i, kind : int) -> void:
	var cell := _cell_or_null(coords)
	if cell != null:
		add_road(cell, kind)

func _redraw_roads() -> void:
	if _road_layer != null:
		_road_layer.queue_redraw()

func remove(obj : GridObject) -> void:
	lift(obj)
	if obj is Harvestable:
		_forget((obj as Harvestable).standing)
	obj.queue_free()

## Takes `obj` off its cells but keeps the node. `place` puts it down again, on the same cells or new ones.
func lift(obj : GridObject) -> void:
	if walk != null:
		if obj.blocks_walking():
			walk.remove_building(obj)
	for cell in obj.cells:
		cell.occupant = null
		cell.highlight(0.0)
		if obj is Building:
			_building_cells.erase(_coords_of[cell])

## Makes the walk grid from the cells. Called once the cells are made, before anything is placed on them.
func _build_walk() -> void:
	walk = WalkGrid.new()
	for road in _road_kinds:
		walk.add_road_kind(road.speed)
	var all : Array[Vector2i] = []
	all.assign(_coords_of.values())
	walk.build(all, grid_size, _cell_scale, building_speed)
	if water != null:
		walk.add_water(water.cells, water_speed)

## Makes the water of a round world, or puts back the water of the save being loaded, and lets nothing else on its cells.
func _make_water(loading : bool) -> void:
	water = Water.new()
	if loading:
		water.restore(SaveGame.pending_water(), grid_size)
	else:
		water.make(_lands, grid_size, _rng.seed, rivers, river_width, lake_share)
	for cell : Cell in _coords_of:
		if water.is_wet(_coords_of[cell]):
			cell.occupant = water
	round_ground.show_water(water.cells, grid_size)

func _build_cells() -> void:
	for x in range(grid_size):
		var column : Array = []
		column.resize(grid_size)
		_cells.append(column)
		for y in range(grid_size):
			var pos := _cell_position(x, y)
			if _fits_ground(pos):
				_add_cell(x, y)

func _add_cell(x : int, y : int) -> void:
	var cell := Cell.new(_cell_position(x, y), _cell_layer)
	_cells[x][y] = cell
	_coords_of[cell] = Vector2i(x, y)

## Makes a round world of about `world_cells` cells, with an uneven edge. The test is on the cell numbers
## only, so it stays fast at any size. Each cell gets the shade of the ground in place of its distance to
## the edge, and is dark or light land by it (see YardGround).
func _build_round_world() -> void:
	# All of this is in cells, as if the world were seen from right above. The grid's lean then slants the whole world.
	var radius := sqrt(world_cells / PI)
	var noise := FastNoiseLite.new()
	noise.seed = _rng.seed
	var edge := PackedFloat32Array()
	for i in range(EDGE_POINTS):
		var direction := Vector2.from_angle(TAU * i / EDGE_POINTS)
		edge.append(radius * (1.0 + edge_wobble * noise.get_noise_2dv(direction * 150.0)))
	var reach := ceili(radius * (1.0 + edge_wobble))
	var inner := radius * (1.0 - edge_wobble)
	_round_middle = Vector2i(reach, reach)
	_round_radius = radius
	grid_size = reach * 2 + 1
	_lands.resize(grid_size * grid_size)
	_lands.fill(YardGround.Land.NONE)
	for x in range(grid_size):
		var column : Array = []
		column.resize(grid_size)
		_cells.append(column)
	for y in range(grid_size):
		for x in range(grid_size):
			var offset := Vector2(Vector2i(x, y) - _round_middle)
			var distance := offset.length()
			if distance < inner or distance < edge[_edge_point(offset)]:
				var shade := round_ground.shade_at(Vector2i(x, y))
				_add_cell(x, y)
				_edge_distance[Vector2i(x, y)] = shade
				_lands[x + y * grid_size] = round_ground.land_of(shade)
	var middle := to_global(_cell_position(_round_middle.x, _round_middle.y))
	round_ground.global_position = middle.round()
	# The outline's points are evenly spaced as seen on the screen, which the camera counts on.
	var outline := PackedVector2Array()
	for i in range(EDGE_POINTS):
		var direction := Vector2.from_angle(TAU * i / EDGE_POINTS)
		var on_grid := Vector2((direction.x + direction.y * ROW_LEAN / CELL_STEP.y) / CELL_STEP.x, direction.y / CELL_STEP.y)
		outline.append(direction * (edge[_edge_point(on_grid)] / on_grid.length() + OUTLINE_ROOM))
	round_ground.set_outline(outline)
	round_ground.show_lands(_lands, grid_size, self)
	_amount_scale = _coords_of.size() / float(GIANT_CELLS)

## Which of the world's EDGE_POINTS lies in the direction of `offset`, in cells from the middle.
func _edge_point(offset : Vector2) -> int:
	return posmod(roundi(offset.angle() / TAU * EDGE_POINTS), EDGE_POINTS)

func _cell_position(x : int, y : int) -> Vector2:
	return Vector2((x * CELL_STEP.x - y * ROW_LEAN) * _cell_scale.x, y * CELL_STEP.y * _cell_scale.y)

func _coords_at(world_pos : Vector2) -> Vector2i:
	var pos : Vector2 = to_local(world_pos) - _cell_offset * _cell_scale
	var y := roundi(pos.y / (_cell_scale.y * CELL_STEP.y))
	# The side of a cell leans all the way down, not in steps of a row.
	var x := roundi((pos.x + ROW_LEAN * _cell_scale.x * pos.y / (_cell_scale.y * CELL_STEP.y)) / (_cell_scale.x * CELL_STEP.x))
	return Vector2i(x, y)

func _cell_or_null(coords : Vector2i) -> Cell:
	if coords.x < 0 or coords.y < 0 or coords.x >= grid_size or coords.y >= grid_size:
		return null
	return _cells[coords.x][coords.y]

func _free_cells(coords : Vector2i, width : int, depth := 1) -> Array[Cell]:
	var cells : Array[Cell] = []
	for row in range(depth):
		for i in range(width):
			var cell := _cell_or_null(coords + Vector2i(i, row))
			if cell == null or cell.occupant != null:
				return []
			cells.append(cell)
	return cells

func _fits_ground(pos : Vector2) -> bool:
	if ground_sprites.is_empty():
		return true
	for point in CELL_OUTLINE:
		if not _is_ground(to_global(pos + point * _cell_scale)):
			return false
	return true

func _is_ground(world_pos : Vector2) -> bool:
	if ground_cover != null and ground_cover.is_pixel_opaque(ground_cover.to_local(world_pos)):
		return false
	for sprite in ground_sprites:
		if sprite.get_rect().has_point(sprite.to_local(world_pos)):
			return true
	return false

func _compute_edge_distance() -> void:
	_edge_distance.clear()
	var queue : Array[Vector2i] = []
	for x in range(grid_size):
		for y in range(grid_size):
			var coords := Vector2i(x, y)
			if _cell_or_null(coords) == null:
				continue
			for n in NEIGHBOURS:
				if _cell_or_null(coords + n) == null:
					_edge_distance[coords] = 0
					queue.append(coords)
					break
	var head := 0
	var max_dist := 0
	while head < queue.size():
		var coords := queue[head]
		head += 1
		var d : int = _edge_distance[coords]
		for n in NEIGHBOURS:
			var next := coords + n
			if _cell_or_null(next) != null and not _edge_distance.has(next):
				_edge_distance[next] = d + 1
				max_dist = maxi(max_dist, d + 1)
				queue.append(next)
	for coords in _edge_distance:
		_edge_distance[coords] = float(_edge_distance[coords]) / maxf(max_dist, 1.0)

func _place_start_building() -> void:
	if start_building == null:
		return
	var building : Building = start_building.instantiate()
	var spots := _edge_distance.keys()
	if world_cells > 0:
		spots = [_middle_of_light_area()]
	else:
		# Many cells are equally far from the edge, so the one nearest the middle goes first.
		var middle := Vector2.ZERO
		for coords : Vector2i in spots:
			middle += _cell_position(coords.x, coords.y) / spots.size()
		spots.sort_custom(func(a : Vector2i, b : Vector2i) -> bool:
			if _edge_distance[a] != _edge_distance[b]:
				return _edge_distance[a] > _edge_distance[b]
			return _cell_position(a.x, a.y).distance_squared_to(middle) < _cell_position(b.x, b.y).distance_squared_to(middle))
	for coords in spots:
		var cells := _free_cells(coords, building.footprint, building.footprint_depth)
		if not cells.is_empty():
			place(building, cells)
			building.complete()
			_keep_clear = cells_around(building)
			return
	building.free()

## The lightest cell in the inner half of a round world, which is the middle of a light area. It is off the water, but
## with some in reach where the world has any.
func _middle_of_light_area() -> Vector2i:
	var best := _lightest_cell(true)
	return best if best != Vector2i.ZERO else _lightest_cell(false)

func _lightest_cell(by_water : bool) -> Vector2i:
	var best := Vector2i.ZERO
	var best_shade := -INF
	for coords : Vector2i in _edge_distance:
		var shade : float = _edge_distance[coords]
		if shade > best_shade and Vector2(coords - _round_middle).length() < _round_radius * 0.5 \
				and not water.is_near(coords, WATER_CLEARANCE) and (not by_water or water.is_near(coords, WATER_IN_REACH)):
			best = coords
			best_shade = shade
	return best

func _seed_world() -> void:
	if generation_seed != 0:
		_rng.seed = generation_seed
	else:
		_rng.randomize()
	print("World seed: ", _rng.seed)
	if round_ground != null:
		round_ground.start(_rng.seed)
	if ground_sprites.is_empty() or not ground_sprites[0] is YardGround:
		return
	# On the giant the land is darker towards the edge of its back.
	var yard : YardGround = ground_sprites[0]
	yard.start(_rng.seed)
	_lands.resize(grid_size * grid_size)
	for y in range(grid_size):
		for x in range(grid_size):
			var shade := yard.shade_at(Vector2i(x, y), _edge_distance.get(Vector2i(x, y), 0.0))
			_lands[x + y * grid_size] = yard.land_of(shade)
	yard.show_lands(_lands, grid_size, self)

func _generate_resources() -> void:
	_spawnables = _load_spawnables()
	_spots = _edge_distance.keys()
	var queue : Array[Spawnable] = []
	for s in _spawnables:
		for i in range(s.target):
			queue.append(s)
	_shuffle(queue)
	for s in queue:
		_spawn(s)

func _load_spawnables() -> Array[Spawnable]:
	var list : Array[Spawnable] = []
	for scene in spawnables:
		if scene == null:
			continue
		var template = scene.instantiate()
		if template is Harvestable and template.target_count > 0:
			var s := Spawnable.new()
			s.scene = scene
			s.target = roundi(template.target_count * _amount_scale)
			s.respawn_chance = template.respawn_chance
			s.footprint = template.footprint
			s.curve = template.edge_distance_curve
			s.cluster_bonus = template.cluster_bonus
			s.max_weight = template.edge_distance_curve.max_value if template.edge_distance_curve != null else 1.0
			if s.cluster_bonus > 0.0:
				s.max_weight *= 1.0 + s.cluster_bonus * NEIGHBOURS.size() * s.footprint
			s.template = template
			var shape : CollisionShape2D = template.area.get_child(0)
			s.hit_box = template.transform * template.area.transform * shape.transform * shape.shape.get_rect()
			_reach_rows = maxi(_reach_rows, ceili(-s.hit_box.position.y / (_cell_scale.y * CELL_STEP.y)))
			list.append(s)
		else:
			template.free()
	return list

func _process(delta : float) -> void:
	_serve_paths()
	var started := Time.get_ticks_usec() if _measure else 0
	var i := 0
	while i < _meeples.size():
		if _meeples[i].tick(delta):
			i += 1
		else:
			_meeples.remove_at(i)
	if _measure:
		meeple_usec += Time.get_ticks_usec() - started
	_update_hover()
	_sleep_still()
	_regrow_asleep(delta)
	if _spawnables.is_empty():
		return
	_respawn_timer += delta
	if _respawn_timer < respawn_interval:
		return
	_respawn_timer -= respawn_interval
	_respawn()

func _respawn() -> void:
	var blocked := {}
	var blocked_ready := false
	for s in _spawnables:
		var missing := s.target - s.count
		if missing <= 0:
			continue
		if _rng.randf() >= s.respawn_chance * missing / float(s.target):
			continue
		if not blocked_ready:
			blocked = _cells_with_movers()
			blocked_ready = true
		var item := _spawn(s, blocked)
		if item != null:
			wake(item).grow_in()

func _cells_with_movers() -> Dictionary:
	var blocked := {}
	var spots : Array[Vector2] = []
	for worker in JobSystem.workers:
		spots.append(worker.global_position)
	for drop in Inventory.all_drops():
		spots.append(drop.global_position)
	for spot in spots:
		var cell := cell_at(spot)
		if cell != null:
			blocked[cell] = true
	return blocked

func _spawn(s : Spawnable, blocked := {}) -> Standing:
	if _spots.is_empty():
		return null
	var building_coords := _building_cells
	for i in range(SPAWN_ATTEMPTS):
		var coords : Vector2i = _spots[_rng.randi_range(0, _spots.size() - 1)]
		var cells := _free_cells(coords, s.footprint)
		if cells.is_empty() or cells.any(func(c : Cell) -> bool: return blocked.has(c) or _keep_clear.has(c) or c.kept_for != null or _roads.has(_coords_of[c])):
			continue
		var weight := _spawn_weight(s, coords) * _building_factor(s, coords, building_coords)
		if _rng.randf() * s.max_weight >= weight:
			continue
		return _add_standing(s, cells)
	return null

func _add_standing(kind : Spawnable, cells : Array[Cell]) -> Standing:
	var item := Standing.new()
	item.kind = kind
	item.cells = cells
	item.position = cells[0].position
	for cell in cells:
		cell.occupant = item
	kind.count += 1
	if kind.area == null:
		kind.area = AreaIndex.new(area_size(STANDING_AREA_CELLS))
	kind.area.add(item, item.position)
	if not _under_building(item):
		_row(item).add(item)
	else:
		wake(item)
	return item

func _forget(item : Standing) -> void:
	item.kind.area.remove(item, item.position)
	_awake.erase(item)
	_hovered.erase(item)
	item.kind.count -= 1

## Gives `item` its real scene, for as long as something happens to it. Returns the scene's node.
func wake(item : Standing) -> Harvestable:
	if item.node != null:
		return item.node
	_row(item).remove(item)
	var node : Harvestable = item.kind.scene.instantiate()
	node.standing = item
	node.grid = self
	node.position = item.position
	node.cells = item.cells
	add_child(node)
	_sort_into_row(node)
	item.node = node
	_awake.append(item)
	return node

## Hands the trees, rocks and bushes that are still again back to their rows.
func _sleep_still() -> void:
	for item in _awake.duplicate():
		if not _hovered.has(item) and item.node.is_still() and not _under_building(item):
			_awake.erase(item)
			item.node.queue_free()
			item.node = null
			_row(item).add(item)
			if item.stage > 0 and not _regrowing.has(item):
				_regrowing.append(item)

## Counts down the regrow timers of picked bushes that have no node, and redraws a row when one grows back.
func _regrow_asleep(delta : float) -> void:
	var i := 0
	while i < _regrowing.size():
		var item := _regrowing[i]
		if item.node != null or item.stage == 0:
			_regrowing.remove_at(i)
			continue
		if (item.kind.template as Bush).regrow(item, delta):
			_row(item).queue_redraw()
		i += 1

## The node that draws the still trees, rocks and bushes of `item`'s row. It goes first among the grid's
## children, so on a tie in y it draws behind buildings.
func _row(item : Standing) -> StandingRow:
	if not _rows.has(item.position.y):
		var row := StandingRow.new()
		row.position.y = item.position.y
		row.z_index = item.kind.template.z_index
		add_child(row)
		move_child(row, 0)
		_rows[item.position.y] = row
	return _rows[item.position.y]

## True when a building on the same row ends just left of `item` and its art reaches over it.
## Such a tree or rock keeps its node, so it still draws in front of the building as before.
func _under_building(item : Standing) -> bool:
	var coords : Vector2i = _coords_of[item.cells[0]]
	for x in range(coords.x - 1, coords.x - 1 - PIN_REACH, -1):
		var cell := _cell_or_null(Vector2i(x, coords.y))
		var building := cell.occupant as Building if cell != null else null
		if building != null and building.position.y == item.position.y:
			var item_left := item.position.x + item.kind.template.get_rect().position.x * item.kind.template.scale.x
			return building.position.x + building.get_rect().end.x * building.scale.x > item_left
	return false

func _wake_right_of(building : Building) -> void:
	var coords : Vector2i = _coords_of[building.cells[0]]
	var end := coords.x + building.footprint
	for x in range(end, end + PIN_REACH):
		var cell := _cell_or_null(Vector2i(x, coords.y))
		var item := cell.occupant as Standing if cell != null else null
		if item != null and _under_building(item):
			wake(item)

## While a building is being placed, trees, rocks and bushes do not light up under the mouse,
## so only the building's own cells show.
func _update_hover() -> void:
	var placing := get_tree().get_first_node_in_group(BuildSystem.GROUP) as BuildSystem
	var under : Array[Standing] = []
	if placing == null or not placing.is_building():
		under = _standing_under_mouse()
	for item in _hovered:
		if not under.has(item) and item.node != null:
			item.node._set_hovered(false)
	for item in under:
		if not _hovered.has(item):
			wake(item)._set_hovered(true)
	_hovered = under

## The trees, rocks and bushes whose click box holds the mouse, found through the cells under it.
## Tall ones reach up over the rows behind them, so this also looks a few rows further down.
func _standing_under_mouse() -> Array[Standing]:
	var found : Array[Standing] = []
	if get_viewport().gui_get_hovered_control() != null:
		return found
	var mouse := get_local_mouse_position()
	var center := _coords_at(get_global_mouse_position())
	for dy in range(-1, _reach_rows + 1):
		# Each row further down starts 5/8 of a cell further left.
		for dx in range(-3, 3 + maxi(dy, 0)):
			var cell := _cell_or_null(center + Vector2i(dx, dy))
			var item := cell.occupant as Standing if cell != null else null
			if item != null and not found.has(item) and item.kind.hit_box.has_point(mouse - item.position):
				found.append(item)
	return found

## Where the cell at `coords` is on the spawn curves: dark or light land, or how far it is from the edge without a YardGround.
func _land_at(coords : Vector2i) -> float:
	if _lands.is_empty():
		return _edge_distance[coords]
	return DARK_LAND if _lands[coords.x + coords.y * grid_size] == YardGround.Land.DARK else LIGHT_LAND

func _spawn_weight(s : Spawnable, coords : Vector2i) -> float:
	var weight := 1.0
	if s.curve != null:
		weight *= maxf(s.curve.sample(_land_at(coords)), 0.0)
	if s.cluster_bonus != 0.0:
		weight *= maxf(1.0 + s.cluster_bonus * _matching_neighbours(s, coords), 0.0)
	return weight

func _building_factor(s : Spawnable, coords : Vector2i, building_coords : Array[Vector2i]) -> float:
	if building_clearance <= 0 or building_coords.is_empty():
		return 1.0
	var nearest := building_clearance
	for i in range(s.footprint):
		for b in building_coords:
			nearest = mini(nearest, _hex_distance(coords + Vector2i(i, 0) - b))
	var t := float(nearest) / building_clearance
	return t * t

func _hex_distance(offset : Vector2i) -> int:
	return (absi(offset.x) + absi(offset.y) + absi(offset.x + offset.y)) / 2

func _matching_neighbours(s : Spawnable, coords : Vector2i) -> int:
	var found := 0
	for i in range(s.footprint):
		for n in NEIGHBOURS:
			var cell := _cell_or_null(coords + Vector2i(i, 0) + n)
			if cell != null and cell.occupant is Standing and (cell.occupant as Standing).kind == s:
				found += 1
	return found

func _shuffle(arr : Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

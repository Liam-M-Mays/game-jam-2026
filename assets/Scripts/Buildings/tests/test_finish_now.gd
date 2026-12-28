extends GameTest
## #174: the dev tools finish a site at once. The stock its hauls had claimed comes back, and no haul is left
## waiting for it, or the build menu and the HUD would show less than the village has.

const STATUE_SCENE := preload("res://assets/Scenes/Buildings/statue.tscn")

## A small square of cells with no trees, rocks or start building.
class SmallGrid extends Grid:
	func _ready() -> void:
		grid_size = 14
		var template : Sprite2D = CELL.instantiate()
		_cell_scale = template.scale
		_cell_offset = template.offset
		_cell_layer = CellLayer.new(template)
		template.free()
		add_child(_cell_layer)
		_build_cells()

	func _exit_tree() -> void:
		_clear_drops()

var _world : Node2D
var _grid : SmallGrid


## The runner starts tests from its own `_ready`, so the tree takes new nodes only after a frame.
func _set_up() -> void:
	await tree.process_frame
	Inventory.reset()
	JobSystem.reset()
	JobSystem.workers.clear()
	_world = Node2D.new()
	tree.root.add_child(_world)
	_grid = SmallGrid.new()
	_world.add_child(_grid)
	for i in range(10):
		_grid.add_drop(ResourceDrop.scene_of("wood"), Vector2.ZERO)
	for i in range(20):
		_grid.add_drop(ResourceDrop.scene_of("stone"), Vector2.ZERO)


func after_each() -> void:
	JobSystem.reset()
	JobSystem.workers.clear()
	_world.free()
	Inventory.reset()


func test_a_site_finished_at_once_gives_back_what_its_hauls_claimed() -> void:
	await _set_up()
	var statue : Building = STATUE_SCENE.instantiate()
	_grid.place(statue, _grid.free_cells_at(_grid.cell_at_coords(Vector2i(3, 3)).position, statue.footprint, statue.footprint_depth))
	statue.start_construction()
	check(Inventory.available("wood") < 10, "the site claimed some wood for its hauls")
	check(statue.finish_now(), "a site under construction can be finished")
	check(statue.is_in_group(Building.COMPLETED_GROUP), "it is finished")
	check_eq(JobSystem.job_count(), 0, "no haul waits for it")
	check_eq(Inventory.available("wood"), 10, "all the wood can be spent again")
	check_eq(Inventory.available("stone"), 20, "all the stone can be spent again")
	check(not statue.finish_now(), "a finished building is not finished again")

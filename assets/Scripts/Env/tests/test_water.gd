extends GameTest
## Water (#17): nothing is built on it, meeples wade through it slowly, and a save keeps it where it was.

const LEVEL := preload("res://assets/Scenes/Levels/ground.tscn")

var _level : Node


func before_each() -> void:
	SaveGame.path = "user://test_savegame.dat"


func after_each() -> void:
	SaveGame.delete_save()
	SaveGame.path = SaveGame.PATH
	SaveGame.set_pending({})
	if is_instance_valid(_level):
		_level.free()
	JobSystem.reset()
	Inventory.reset()


## Opens a small ground world with rivers and lakes.
func _open_level() -> Grid:
	_level = LEVEL.instantiate()
	var grid : Grid = _level.find_child("Grid", true, false)
	grid.world_cells = 8000
	tree.root.add_child(_level)
	return grid


func test_nothing_is_built_on_water_and_meeples_wade_slowly() -> void:
	await tree.process_frame
	var grid := _open_level()
	var wet := grid._coords_of.values().filter(func(c : Vector2i) -> bool: return grid.water.is_wet(c))
	check(wet.size() > 100, "the world has water")
	for coords : Vector2i in wet:
		var cell := grid.cell_at_coords(coords)
		if not grid._free_cells(coords, 1).is_empty() or grid.can_have_road(cell) or grid.walk.on(coords) != WalkGrid.WATER:
			check(false, "a building or a path fits on the water at %s" % coords)
			break
	check(is_equal_approx(grid.walk.speeds[WalkGrid.WATER], grid.water_speed), "wading has the speed set on the grid")
	check(not grid.walk.is_open(grid.cell_at_coords(wet[0]).position), "no meeple stands about in it")


func test_a_save_keeps_the_water() -> void:
	await tree.process_frame
	var grid := _open_level()
	SaveGame.world_opened(grid)
	var cells := grid.water.cells.duplicate()
	var data := SaveGame.gather(grid)
	_level.free()
	SaveGame.set_pending(data.duplicate(true))
	check(_open_level().water.cells == cells, "the water is where it was")
	_level.free()
	data.erase("water")
	SaveGame.set_pending(data)
	check_eq(_open_level().water.cells.count(Water.DRY), cells.size(), "a save from before there was water stays dry")

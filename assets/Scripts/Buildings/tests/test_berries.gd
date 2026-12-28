extends GameTest
## Berries (#196): the farmer picks a bush bit by bit and it stays grown. Harvesting early breaks it.

const FARM_SCENE := preload("res://assets/Scenes/Buildings/farm.tscn")
const BARN_SCENE := preload("res://assets/Scenes/Buildings/barn.tscn")

var _barn : Barn
var _farm : Farm


## A farm of a barn that grows berries, not on a grid.
func _set_up() -> void:
	await tree.process_frame
	_barn = BARN_SCENE.instantiate()
	_farm = FARM_SCENE.instantiate()
	tree.root.add_child(_barn)
	tree.root.add_child(_farm)
	_farm.barn = _barn
	_barn.add_plot(_farm)
	_farm.start_growing()
	_barn.set_crop(Farm.Crop.BERRIES)


func after_each() -> void:
	_farm.free()
	_barn.free()
	Inventory.reset()


func test_each_pick_gives_the_berries_it_takes_off_the_bush() -> void:
	await _set_up()
	check_eq(_farm.berries_showing.size(), _farm.hframes, "every picture of the bush has its number of berries")
	_farm._set_growth(_farm.grow_stages() - 1)
	check(not _farm.can_harvest_now(), "the farmer waits until the bush is full")
	_farm._set_growth(_farm.grow_stages())
	var picks := 0
	while _farm.can_harvest_now() and picks < 20:
		var before := _farm.berries()
		var food := Inventory.count("food")
		_farm.harvest_crop()
		picks += 1
		check_eq(Inventory.count("food") - food, before - _farm.berries(), "a pick gives what is gone from the bush")
	check(picks > 1, "it takes several picks")
	check_eq(_farm.berries(), 0, "the bush is picked empty")
	check(_farm._growth > 1, "and is still a grown bush")


func test_harvesting_early_gives_what_shows_and_breaks_the_bush() -> void:
	await _set_up()
	_farm._set_growth(_farm.grow_stages() - 1)
	var showing := _farm.berries()
	var food := Inventory.count("food")
	_farm.harvest_early()
	check_eq(Inventory.count("food") - food, showing, "it gives the berries that were showing")
	check_eq(_farm._growth, 0, "the bush starts again from bare ground")

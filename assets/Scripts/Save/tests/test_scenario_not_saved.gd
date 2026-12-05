extends GameTest
## #174: a dev scenario is never saved over the real save, the one the main menu's Continue loads, and its game
## over leaves the real save alone. Otherwise a test world of 10,000 meeples would quietly replace the player's village.

const LEVEL := preload("res://assets/Scenes/Levels/game.tscn")
const REAL_PATH := "user://test_scenario_real_save.dat"

var _level : Node


func before_each() -> void:
	SaveGame.path = REAL_PATH


func after_each() -> void:
	SaveGame.delete_save()
	SaveGame.path = SaveGame.PATH
	if is_instance_valid(_level):
		_level.free()
	JobSystem.reset()
	Inventory.reset()


func test_a_scenario_leaves_the_real_save_alone() -> void:
	await tree.process_frame
	_level = LEVEL.instantiate()
	tree.root.add_child(_level)
	var grid := _level.find_child("Grid", true, false) as Grid
	SaveGame.world_opened(grid)
	check(SaveGame.save_now(), "a normal game saves")
	var meeples := (SaveGame.read_save().get("meeples", []) as Array).size()
	SaveGame.open_scenario_next()
	SaveGame.world_opened(grid)
	check(SaveGame.is_scenario(), "the world that opens next is a scenario")
	grid.spawn_meeple(Vector2.ZERO)
	check(not SaveGame.save_now(), "a scenario does not save")
	check_eq((SaveGame.read_save().get("meeples", []) as Array).size(), meeples, "the real save still holds the old village")
	SaveGame._on_game_over()
	check(SaveGame.has_save(), "a scenario's game over keeps the real save")
	SaveGame.world_opened(grid)
	check(not SaveGame.is_scenario(), "the next world is a normal game again")

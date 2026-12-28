extends GameTest
## The dev tools' save slots: a copy holds the same village a real save would, and saving or reading a copy never
## touches the real save, the one the main menu's Continue loads.

const LEVEL := preload("res://assets/Scenes/Levels/game.tscn")
const REAL_PATH := "user://test_real_save.dat"
const COPY_PATH := "user://test_copy_save.dat"

var _level : Node


func before_each() -> void:
	SaveGame.path = REAL_PATH


func after_each() -> void:
	SaveGame.delete_save()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(COPY_PATH))
	SaveGame.path = SaveGame.PATH
	if is_instance_valid(_level):
		_level.free()
	JobSystem.reset()
	Inventory.reset()


func test_a_copy_leaves_the_real_save_alone() -> void:
	await tree.process_frame
	_level = LEVEL.instantiate()
	tree.root.add_child(_level)
	var grid := _level.find_child("Grid", true, false) as Grid
	SaveGame.world_opened(grid)
	check(not SaveGame.has_save(), "no real save to start with")
	check(SaveGame.save_copy(COPY_PATH), "the copy saves")
	check(not SaveGame.has_save(), "saving a copy writes no real save")
	var copy := SaveGame.read_copy(COPY_PATH)
	var now := SaveGame.gather(grid)
	check_eq((copy.get("meeples", []) as Array).size(), (now["meeples"] as Array).size(), "the copy holds the village's meeples")
	check_eq((copy.get("buildings", []) as Array).size(), (now["buildings"] as Array).size(), "and its buildings")
	check_eq(copy.get("level", ""), now["level"], "and its level")
	check(not SaveGame.has_save(), "reading a copy writes no real save")

extends GameTest
## #33: the editor cannot run the building scripts, so the building table works out a building's stages,
## costs and capacity from its scene. These tests check that it gets the same numbers as the game.

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")


func test_table_numbers_match_the_game() -> void:
	for path in Files.scene_paths():
		var root : Building = load(path).instantiate()
		var facts = Facts.read(path, root, true, 0)
		check_eq(facts.stages, root.last_stage() + 1, path + " stages")
		check_eq(facts.totals, root.costs, path + " costs")
		if root is Storage:
			check_eq(facts.holds, root.capacity(), path + " capacity")
		if root is TownHall:
			check_eq(facts.holds, root.max_level(), path + " levels")
		root.free()


func test_table_reads_the_build_menu_in_order() -> void:
	var want : Array[String] = []
	for scene in BuildMenu.BUILDINGS:
		want.append(scene.resource_path)
	check_eq(Files.menu_paths(), want)

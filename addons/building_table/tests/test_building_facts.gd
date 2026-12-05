extends GameTest
## #33: the editor cannot run the building scripts, so the building tabs work out a building's name, stages,
## costs and capacity from its scene. These tests check that they get the same answers as the game.

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const Edits := preload("res://addons/building_table/building_edits.gd")


func test_table_numbers_match_the_game() -> void:
	for path in Files.scene_paths():
		var root : Building = load(path).instantiate()
		var facts = Facts.read(path, root, true, 0)
		check_eq(facts.name, root.display_name(), path + " name")
		check_eq(BuildMenu.display_name(load(path)), root.display_name(), path + " name in the build menu")
		check_eq(facts.stages, root.last_stage() + 1, path + " stages")
		check_eq(facts.totals, root.costs, path + " costs")
		for stage in facts.stages:
			check_eq(facts.stage_frame(stage), root._stage_frame(stage), "%s picture of stage %d" % [path, stage + 1])
		if root is Storage:
			check_eq(facts.holds, root.capacity(), path + " capacity")
		if root is TownHall:
			check_eq(facts.holds, root.max_level(), path + " levels")
		root.free()
	var named : Building = load("res://assets/Scenes/Buildings/small_hut.tscn").instantiate()
	named.building_name = "Little Hut"
	var packed := PackedScene.new()
	packed.pack(named)
	check_eq(Facts.read("", named, true, 0).name, "Little Hut", "a set building_name in the tabs")
	check_eq(BuildMenu.display_name(packed), "Little Hut", "a set building_name in the build menu")
	named.free()


func test_table_reads_the_build_menu_in_order() -> void:
	var want : Array[String] = []
	for scene in BuildMenu.BUILDINGS:
		want.append(scene.resource_path)
	check_eq(Files.menu_paths(), want)


func test_a_shared_stage_cost_changes_for_every_stage_until_one_gets_its_own() -> void:
	var root : Building = load("res://assets/Scenes/Buildings/small_hut.tscn").instantiate()
	var shared := BuildFrame.new()
	shared.costs = {"wood": 1}
	root.frames = [shared, shared, shared, shared]
	Edits.set_stage_cost(root, 1, "wood", 2)
	check_eq(root.costs, {"wood": 8}, "every stage that shares the cost")
	check_eq(shared.costs, {"wood": 1}, "the loaded frame is left alone until the scene is saved")
	Edits.own_cost(root, 1)
	Edits.set_stage_cost(root, 1, "wood", 5)
	check_eq(root.frames[1].costs, {"wood": 5}, "the stage with its own cost")
	check_eq(root.frames[0].costs, {"wood": 2}, "a stage that still shares")
	check_eq(root.costs, {"wood": 11}, "the total")
	root.free()

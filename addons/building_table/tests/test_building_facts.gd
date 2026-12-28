extends GameTest
## #33: the editor cannot run the building scripts, so the building tabs work out a building's name, stages,
## costs, capacity, special values and walk area from its scene. These tests check that they get the same
## answers as the game.

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const Edits := preload("res://addons/building_table/building_edits.gd")
const WalkView := preload("res://addons/building_table/walk_view.gd")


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


func test_a_building_without_stage_pictures_counts_its_costs_as_stages() -> void:
	var root : Building = load("res://assets/Scenes/Buildings/small_hut.tscn").instantiate()
	check(root.stages_undrawn, "the small hut has no construction pictures yet")
	var before := root.last_stage()
	Edits.add_stage(root)
	check_eq([root.last_stage(), Edits.stage_count(root)], [before + 1, before + 2], "an added stage")
	Edits.remove_last_stage(root)
	check_eq(root.last_stage(), before, "taken away again")
	check_eq(root.build_frames, 0, "the sheet's own count is left alone")
	root.free()


func test_the_tabs_list_the_values_only_a_kind_of_building_has() -> void:
	var road = _facts_of("res://assets/Scenes/Buildings/dirt_path.tscn")
	check_eq(_special_names(road), ["speed", "prefer", "tint"], "a road's own values")
	check_eq(road.special[0].value, 1.5, "the dirt path's speed")
	check(road.unused.has("worker_slots") and road.unused.has("frames"), "a road has no workers or stages")
	check(road.warnings.is_empty(), "the dirt path has no warnings: %s" % [road.warnings])
	var pile = _facts_of("res://assets/Scenes/Buildings/wood_pile.tscn")
	check_eq(_special_names(pile), ["kind"], "a pile's Holds has its own row, so it is not listed twice")
	var hall = _facts_of("res://assets/Scenes/Buildings/town_hall.tscn")
	check_eq(_special_names(hall), ["meeple_capacity", "meeples_when_finished"], "the Town Hall's values, from Hut too")
	check_eq(_special_names(_facts_of("res://assets/Scenes/Buildings/statue.tscn")), [], "a plain building has none")


func test_the_walk_area_tab_blocks_the_fine_cells_the_game_blocks() -> void:
	var size := 12
	var all : Array[Vector2i] = []
	for y in size:
		for x in size:
			all.append(Vector2i(x, y))
	var walk := WalkGrid.new()
	walk.build(all, size, Vector2.ONE)
	var root : Building = load("res://assets/Scenes/Buildings/town_hall.tscn").instantiate()
	check_eq(_facts_of("res://assets/Scenes/Buildings/town_hall.tscn").walk_cells, root.walk_cells, "the tab reads the walk area")
	root.footprint_depth = 2
	root.walk_cells = WalkView.every_cell(root.footprint, root.footprint_depth)
	# Seven rows in a row cover every way a row's fine cells can sit against its grid cells.
	for y in range(1, 8):
		for x in [1, 4]:
			var first := Vector2(Grid.CELL_STEP.x * x - Grid.ROW_LEAN * y, Grid.CELL_STEP.y * y)
			root.cells.assign([Cell.new(first, null)])
			var want : Array[Vector2i] = walk._area_ids(root)
			var got : Array[Vector2i] = []
			for entry in root.walk_cells:
				got.append(WalkView.fine_cell(first, entry))
			check_eq(got, want, "fine cells of a building at %d, %d" % [x, y])
	root.free()


func _facts_of(path : String):
	var root : Node = load(path).instantiate()
	var facts = Facts.read(path, root, true, 0)
	root.free()
	return facts


func _special_names(facts) -> Array:
	var names := []
	for entry in facts.special:
		names.append(entry.name)
	return names

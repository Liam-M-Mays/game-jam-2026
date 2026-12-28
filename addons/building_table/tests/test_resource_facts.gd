extends GameTest
## #174: the Resources tab reads the trees, rocks, bushes and drops from their scenes. These tests check that
## it finds what the game uses, that every drop scene and ResourceDrop.SCENES agree, because a save
## brings a drop back by its kind alone, and that it finds the files that load a scene, which decides the
## "Nothing uses it" warning.

const Facts := preload("res://addons/building_table/resource_facts.gd")


func test_resources_tab_reads_what_the_game_uses() -> void:
	var read := Facts.read_all()
	check(not read.growers.is_empty(), "it finds the trees, rocks and bushes")
	for g in read.growers:
		var root : Harvestable = load(g.path).instantiate()
		check_eq(g.is_bush, root is Bush, g.path + " is a bush")
		check_eq(g.texture, root.texture_for(Standing.new()) if root is Bush else root.texture, g.path + " picture")
		root.free()
	var grid : Grid = load(Facts.GRID_SCENE).instantiate()
	check_eq(Facts.world_list().size(), grid.spawnables.size(), "the world list")
	grid.free()


func test_every_drop_scene_is_the_scene_of_its_kind() -> void:
	var read := Facts.read_all()
	check_eq(read.drops.size(), ResourceDrop.SCENES.size(), "one drop scene per kind")
	for d in read.drops:
		check_eq(ResourceDrop.SCENES.get(d.kind, ""), d.path, "the scene a save makes %s drops from" % d.kind)


func test_a_scene_used_by_path_or_uid_has_users() -> void:
	var wood := Facts.DROPS_FOLDER.path_join("wood.tscn")
	var paths : Array[String] = [wood]
	var users : Array = Facts.users_of(paths)[wood]
	check(users.has("res://assets/Scripts/Buildings/lumberjack.gd"), "a script that preloads it by its path")
	check(users.has(Facts.FOLDER.path_join("tree.tscn")), "a scene that loads it")
	check(not users.has(wood), "not the scene itself")
	var bush := Facts.FOLDER.path_join("george_bush.tscn")
	var bushes : Array[String] = [bush]
	check(Facts.users_of(bushes)[bush].has("res://assets/Scripts/Resources/tests/test_bush_empties.gd"),
		"a test that loads it, so the tab never says to delete a scene a test needs")

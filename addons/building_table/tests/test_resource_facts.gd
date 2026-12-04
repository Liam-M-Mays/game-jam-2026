extends GameTest
## #174: the Resources tab reads the trees, rocks, bushes and drops from their scenes. These tests check that
## it finds what the game uses, and that every drop scene and ResourceDrop.SCENES agree, because a save
## brings a drop back by its kind alone.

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

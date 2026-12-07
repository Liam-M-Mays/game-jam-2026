@tool
extends RefCounted
## What the Resources tab shows: the trees, rocks and bushes the world grows, the drops they leave, and the
## village's food rules, each with its warnings.
##
## Like building_facts.gd, it reads the numbers from the scenes' properties, because the editor does not
## run the game's scripts.

const FOLDER := "res://assets/Scenes/Resources"
const DROPS_FOLDER := "res://assets/Scenes/Resources/Drops"
## The scene with the world's list of things that grow, and how often it grows one back.
const GRID_SCENE := "res://assets/Scenes/Env/grid.tscn"
const RULES_PATH := "res://assets/Res/village_rules.tres"
const BUSH_SCRIPT := "res://assets/Scripts/Resources/bush.gd"
const HARVESTABLE_SCRIPT := "res://assets/Scripts/Resources/harvestable.gd"
const DROP_SCRIPT := "res://assets/Scripts/Resources/drop_look.gd"
## Folders the search for other users of a scene skips: the plugins and the art the game does not load.
## Tests are searched, so a scene only a test loads is never called unused, but they do not count as the game.
const SKIP_FOLDERS : Array[String] = ["addons", "ART", "builds"]
## The kinds of file the search for other users of a scene reads.
const USER_FILES : Array[String] = ["gd", "tscn", "tres"]


## One tree, rock or bush scene.
class Grower:
	var path := ""
	var name := ""
	var texture : Texture2D = null
	var is_bush := false
	## True when it is in the world's list, so the world grows it.
	var in_world := false
	## The game files, other than grid.tscn, that load it, like a script that preloads it. Tests are in
	## [member test_users] instead.
	var users : Array[String] = []
	## The tests that load it.
	var test_users : Array[String] = []
	var hits := 1
	var seconds_per_hit := 0.6
	var food_cost := 0
	## How many of each drop it leaves when broken, by drop scene path.
	var drops : Dictionary[String, int] = {}
	var drop_missing := false
	var count := 0
	var regrow_chance := 0.5
	var clumping := 0.0
	var food_per_pick := 0
	var regrow_time := 0.0
	var lives := 1
	## How many pictures a bush has: full, then each time it is picked.
	var pick_pictures := 0
	var warnings : Array[String] = []


## One kind of drop scene, like wood.
class DropKind:
	var path := ""
	var name := ""
	var kind := ""
	var texture : Texture2D = null
	var fly_min := 0.0
	var fly_max := 0.0
	var fly_time := 0.0
	## The names of the things that leave it.
	var dropped_by : Array[String] = []
	var warnings : Array[String] = []


## Reads every tree, rock and bush scene and every drop scene, sorted by file name. Returns
## {"growers": Array[Grower], "drops": Array[DropKind]}.
static func read_all() -> Dictionary:
	var drops : Array[DropKind] = []
	for path in _scenes_in(DROPS_FOLDER):
		var root := _open(path)
		if root != null and _is_or_extends(root.get_script(), DROP_SCRIPT):
			drops.append(_read_drop(path, root))
		if root != null:
			root.free()
	var kinds := {}
	for drop in drops:
		kinds[drop.path] = drop.kind
	var world := world_list()
	var paths := _scenes_in(FOLDER)
	var users := users_of(paths)
	var growers : Array[Grower] = []
	for path in paths:
		var root := _open(path)
		if root != null and _is_or_extends(root.get_script(), HARVESTABLE_SCRIPT):
			growers.append(_read_grower(path, root, world.has(path), users[path], kinds))
		if root != null:
			root.free()
	for drop in drops:
		for g in growers:
			if g.drops.get(drop.path, 0) > 0:
				drop.dropped_by.append("%s (%d)" % [g.name, g.drops[drop.path]])
		if drop.dropped_by.is_empty():
			drop.warnings.append("Nothing leaves it.")
	return {"growers": growers, "drops": drops}


## The scene paths in the world's list of things that grow.
static func world_list() -> Array[String]:
	var paths : Array[String] = []
	var root := _open(GRID_SCENE)
	if root == null:
		return paths
	for scene in root.get("spawnables"):
		if scene != null:
			paths.append(scene.resource_path)
	root.free()
	return paths


## For each scene path in [param paths], the game files and tests that load it by its path or its uid, other
## than the scene itself and grid.tscn. Returns {path: Array[String]}.
static func users_of(paths : Array[String]) -> Dictionary:
	var found := {}
	var keys := {}
	for path in paths:
		var none : Array[String] = []
		found[path] = none
		var quoted : Array[String] = ['"%s"' % path]
		var uid := ResourceLoader.get_resource_uid(path)
		if uid != ResourceUID.INVALID_ID:
			quoted.append('"%s"' % ResourceUID.id_to_text(uid))
		keys[path] = quoted
	for file in _game_files("res://"):
		if file == GRID_SCENE:
			continue
		var text := FileAccess.get_file_as_string(file)
		for path in paths:
			if file == path:
				continue
			for key in keys[path]:
				if text.contains(key):
					found[path].append(file)
					break
	return found


## How often, in seconds, the world checks whether to grow something back.
static func regrow_interval() -> float:
	var root := _open(GRID_SCENE)
	if root == null:
		return 0.0
	var seconds : float = root.get("respawn_interval")
	root.free()
	return seconds


## The village's food and growth rules, the same resource the game loads.
static func rules() -> Resource:
	return load(RULES_PATH)


## What does not add up in the village rules [param village].
static func rules_warnings(village : Resource) -> Array[String]:
	var found : Array[String] = []
	var starve : float = village.get("starve_below")
	var grow : float = village.get("grow_above")
	if starve >= grow:
		found.append("Meeples move in while food runs out: New meeples above (%d%%) should be more than Short of food below (%d%%)." % [grow, starve])
	if float(village.get("grow_min_delay")) > float(village.get("grow_max_delay")):
		found.append("The shortest wait for a new meeple is longer than the longest wait.")
	var stock : Dictionary = village.get("start_stock")
	for kind in stock:
		if kind != "food" and int(stock[kind]) > 0:
			found.append("It starts with %d %s in stock, but builders can only carry %s from drops in the world, so building sites wait for it forever. Take it out of start_stock in %s." % [stock[kind], kind, kind, RULES_PATH.get_file()])
	var start_food : int = stock.get("food", 0)
	var cap : int = village.get("base_food_cap")
	if start_food > cap:
		found.append("It starts with %d food but holds only %d without a silo." % [start_food, cap])
	return found


## The name a person reads for the scene at [param path], like "Big Tree".
static func name_of(path : String) -> String:
	return path.get_file().get_basename().replace("-", "_").capitalize()


static func _read_grower(path : String, root : Node, in_world : bool, users : Array[String], kinds : Dictionary) -> Grower:
	var g := Grower.new()
	g.path = path
	g.name = name_of(path)
	g.in_world = in_world
	for file in users:
		if file.contains("/tests/"):
			g.test_users.append(file)
		else:
			g.users.append(file)
	g.is_bush = _is_or_extends(root.get_script(), BUSH_SCRIPT)
	g.texture = root.get("texture")
	g.hits = root.get("wobbles_to_break")
	g.seconds_per_hit = root.get("wobble_interval")
	g.food_cost = root.get("food_cost")
	for scene in root.get("drops"):
		if scene == null:
			g.drop_missing = true
		else:
			g.drops[scene.resource_path] = root.get("drops")[scene]
	g.count = root.get("target_count")
	g.regrow_chance = root.get("respawn_chance")
	g.clumping = root.get("cluster_bonus")
	if g.is_bush:
		g.food_per_pick = root.get("food_per_harvest")
		g.regrow_time = root.get("regrow_time")
		g.lives = root.get("empties_to_destroy")
		var frames : SpriteFrames = root.get("frames")
		var animation : StringName = root.get("animation")
		if frames != null and frames.has_animation(animation):
			g.pick_pictures = frames.get_frame_count(animation)
			g.texture = frames.get_frame_texture(animation, 0)
	_warn_grower(g, kinds)
	return g


static func _warn_grower(g : Grower, kinds : Dictionary) -> void:
	if g.texture == null:
		g.warnings.append("Has no picture.")
	if not g.in_world and g.users.is_empty() and g.test_users.is_empty():
		g.warnings.append("Nothing uses it: the world does not grow it and no other game file loads it. Tick In world, or delete it.")
	elif not g.in_world and g.users.is_empty():
		g.warnings.append("Only tests use it (%s): the world does not grow it. Tick In world to grow it. Do not delete it, the tests need it." % ", ".join(Array(g.test_users).map(func(file : String) -> String: return file.get_file())))
	elif g.count > 0 and not g.in_world:
		g.warnings.append("Not in the world, so it never grows. Tick In world.")
	elif g.in_world and g.count < 1:
		g.warnings.append("In the world, but Count is 0, so it never grows.")
	if g.drop_missing:
		g.warnings.append("One of its drops has no scene.")
	var total := 0
	for drop_path in g.drops:
		total += g.drops[drop_path]
		if g.drops[drop_path] < 1:
			g.warnings.append("Drops 0 %s." % kinds.get(drop_path, name_of(drop_path)))
		elif not kinds.has(drop_path):
			g.warnings.append("Drops %s, which is not a drop scene in %s." % [drop_path.get_file(), DROPS_FOLDER.get_file()])
	if total == 0 and not g.is_bush:
		g.warnings.append("Leaves nothing when it breaks.")
	if g.is_bush:
		if g.food_per_pick < 1:
			g.warnings.append("Picking it gives no food.")
		if g.pick_pictures < 2:
			g.warnings.append("Needs at least 2 pictures in its frames: full, then picked bare.")


static func _read_drop(path : String, root : Node) -> DropKind:
	var d := DropKind.new()
	d.path = path
	d.name = name_of(path)
	d.kind = root.get("kind")
	d.texture = root.get("texture")
	d.fly_min = root.get("launch_distance_min")
	d.fly_max = root.get("launch_distance_max")
	d.fly_time = root.get("launch_duration")
	if not d.texture is AtlasTexture:
		d.warnings.append("Its picture must be a part of a sheet (an AtlasTexture), or the game cannot draw it.")
	if not ResourceDrop.SCENES.has(d.kind):
		d.warnings.append("The game has no \"%s\" drops: ResourceDrop.SCENES does not list that kind." % d.kind)
	elif ResourceDrop.SCENES[d.kind] != path:
		d.warnings.append("Saved games make %s drops from %s, not this scene." % [d.kind, ResourceDrop.SCENES[d.kind].get_file()])
	if d.fly_min > d.fly_max:
		d.warnings.append("Fly min is more than Fly max.")
	return d


static func _scenes_in(folder : String) -> Array[String]:
	var paths : Array[String] = []
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "tscn":
			paths.append(folder.path_join(file))
	paths.sort()
	return paths


## Every script, scene and resource file under [param folder], leaving out hidden folders and SKIP_FOLDERS.
static func _game_files(folder : String) -> Array[String]:
	var files : Array[String] = []
	for file in DirAccess.get_files_at(folder):
		if USER_FILES.has(file.get_extension()):
			files.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		if not sub.begins_with(".") and not SKIP_FOLDERS.has(sub):
			files.append_array(_game_files(folder.path_join(sub)))
	return files


static func _open(path : String) -> Node:
	var scene := load(path) as PackedScene
	return scene.instantiate() if scene != null else null


static func _is_or_extends(script : Script, target : String) -> bool:
	while script != null:
		if script.resource_path == target:
			return true
		script = script.get_base_script()
	return false

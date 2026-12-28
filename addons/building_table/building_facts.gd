@tool
extends RefCounted
## What the building tabs show for one building scene: its numbers, its look and its warnings.
##
## The editor does not run the game's building scripts, so a building's methods (last_stage, capacity,
## max_level, display_name) cannot be called here. These facts work the same numbers out from the scene's
## properties. test_building_facts.gd checks that they still match the game's own methods.

const STORAGE_SCRIPT := "res://assets/Scripts/Buildings/storage.gd"
const TOWN_HALL_SCRIPT := "res://assets/Scripts/Buildings/town_hall.gd"
const ROAD_SCRIPT := "res://assets/Scripts/Buildings/road.gd"
## The script every building extends. Its values, and those of the scripts under it, are the same for
## every building, so the Building details tab has its own rows for them.
const BUILDING_SCRIPT := "res://assets/Scripts/Buildings/building.gd"
const FACTS_SCRIPT := "res://addons/building_table/building_facts.gd"
const Files := preload("res://addons/building_table/building_files.gd")

## What a warning is about, so the Building details tab can show it next to that part.
const ABOUT_SHEET := "sheet"
const ABOUT_STAGES := "stages"
const ABOUT_RULES := "rules"
const ABOUT_WALK := "walk"
const ABOUT_SPECIAL := "special"
## Special values the tabs show in a richer row of their own: a pile's Holds and the Town Hall's meeple counts.
const SHOWN_ELSEWHERE : Array[String] = ["max_items", "meeples_required"]
## What a road does not use: it is free, laid at once by dragging, one cell at a time, and meeples walk over it.
## Its menu button always shows a piece of its art (Road.icon), so it has no menu icon either.
const ROAD_UNUSED : Array[String] = ["show_blueprint", "worker_slots", "footprint", "footprint_depth", "max_hauls",
	"frames", "min_to_start", "walk_cells", "icon_texture"]

var path := ""
## The name the player sees: building_name, or the file name when that is empty.
var name := ""
## The name from the file name alone.
var file_name := ""
## The building_name set in the scene, often empty.
var custom_name := ""
var description := ""
var icon : Texture2D = null
var in_menu := false
var stages := 0
## True while its construction pictures are not drawn yet: every stage shows the finished picture and a number (see Building).
var stages_undrawn := false
## The cost of each stage, one dictionary per stage. A stage with no frame costs nothing.
var stage_costs : Array[Dictionary] = []
## How many stages share each stage's frame resource, so editing one would change them all.
var stage_shared : Array[int] = []
var totals : Dictionary[String, int] = {}
var min_to_start : Dictionary[String, int] = {}
var unlock := 1
var workers := 0
var footprint := 1
var depth := 1
var max_hauls := 0
var show_blueprint := true
var is_storage := false
var is_town_hall := false
var is_road := false
## The class name of the building's script, like "Road", or "" when it has none.
var script_name := ""
## The properties this building does not use, so the tabs leave their boxes out. "frames" stands for the
## stages and their costs.
var unused : Array[String] = []
## The values the building's own script adds to Building, one dictionary each: "name", "title", "type",
## "hint", "hint_string", "value" and "tip" (its ## comment, or "").
var special : Array[Dictionary] = []
## The fine cells meeples walk around (GridObject.walk_cells), counted from the first cell.
var walk_cells : Array[Vector2i] = []
## Where the picture is drawn from the first cell, in art pixels, as Sprite2D's offset and centered.
var offset := Vector2.ZERO
var centered := true
## The colour a road's white art is drawn in. White for every other building.
var tint := Color.WHITE
## A storage's capacity, or the Town Hall's top level. 0 for other buildings.
var holds := 0
## The kind a storage holds, like "wood". Empty for other buildings.
var stores := ""
var max_items := 0
## The Town Hall's meeple counts, one per upgrade.
var meeples_required : Array[int] = []
var texture : Texture2D = null
var hframes := 1
var vframes := 1
var region_enabled := false
var region_rect := Rect2()
var reverse_frames := false
var warnings : Array[String] = []
## What each warning is about: one of the ABOUT_ topics.
var warning_topics : Array[String] = []


## Reads [param root], the root node of the building scene at [param scene_path].
## [param town_hall_levels] is the Town Hall's top level, 0 when it is unknown.
static func read(scene_path : String, root : Node, menu : bool, town_hall_levels : int) -> RefCounted:
	var facts = load(FACTS_SCRIPT).new()
	facts.path = scene_path
	facts.file_name = name_from_file(scene_path)
	facts.in_menu = menu
	facts._read(root, town_hall_levels)
	return facts


## The name a building gets from its scene file when it has no building_name, like "Small Hut" for
## small_hut.tscn. The same as Building.name_from_path in the game.
static func name_from_file(scene_path : String) -> String:
	return scene_path.get_file().get_basename().trim_suffix("_build").capitalize()


## Reads every building scene, in build menu order, then the rest by name.
static func read_all() -> Array:
	var menu := Files.menu_paths()
	var roots := {}
	var hall_levels := 0
	for scene_path in Files.scene_paths():
		var scene := load(scene_path) as PackedScene
		var root := scene.instantiate() if scene != null else null
		if root == null:
			continue
		roots[scene_path] = root
		var facts = read(scene_path, root, menu.has(scene_path), 0)
		if facts.is_town_hall:
			hall_levels = facts.holds
	var list := []
	for scene_path in roots:
		list.append(read(scene_path, roots[scene_path], menu.has(scene_path), hall_levels))
		roots[scene_path].free()
	list.sort_custom(func(a, b) -> bool: return _order(a, menu) < _order(b, menu))
	return list


## The Town Hall's top level, read from its scene. 0 when there is no Town Hall.
static func town_hall_levels() -> int:
	for scene_path in Files.scene_paths():
		var scene := load(scene_path) as PackedScene
		var root := scene.instantiate() if scene != null else null
		if root == null:
			continue
		var facts = read(scene_path, root, true, 0)
		root.free()
		if facts.is_town_hall:
			return facts.holds
	return 0


## The names of every kind of cost in [param list], sorted.
static func kinds_of(list : Array) -> Array[String]:
	var kinds : Array[String] = []
	for facts in list:
		for kind in facts.totals:
			if not kinds.has(kind):
				kinds.append(kind)
	kinds.sort()
	return kinds


## The kinds meeples can carry to a building site: the kinds that have a drop scene.
static func carried_kinds() -> Array[String]:
	var kinds : Array[String] = []
	for kind in ResourceDrop.SCENES:
		kinds.append(kind)
	kinds.sort()
	return kinds


static func _order(facts, menu : Array[String]) -> String:
	var at := menu.find(facts.path)
	return "%03d" % at if at >= 0 else "999" + facts.name


## The sum of every cost.
func total() -> int:
	var sum := 0
	for kind in totals:
		sum += totals[kind]
	return sum


## The warnings about [param topic].
func warnings_about(topic : String) -> Array[String]:
	var found : Array[String] = []
	for index in warnings.size():
		if warning_topics[index] == topic:
			found.append(warnings[index])
	return found


## The picture in the sheet that [param stage] shows. Stage 0 is the first one built.
func stage_frame(stage : int) -> int:
	if stages_undrawn:
		return 0
	return stages - 1 - stage if reverse_frames else stage


## The part of the sheet that holds picture [param index], in pixels. Empty when there is no sheet.
func frame_rect(index : int) -> Rect2:
	if texture == null:
		return Rect2()
	var sheet := region_rect if region_enabled else Rect2(Vector2.ZERO, texture.get_size())
	var size := sheet.size / Vector2(maxi(hframes, 1), maxi(vframes, 1))
	var cell := Vector2(index % maxi(hframes, 1), floori(float(index) / maxi(hframes, 1)))
	return Rect2(sheet.position + cell * size, size)


func _read(root : Node, town_hall_levels : int) -> void:
	var script : Script = root.get_script()
	is_storage = _is_or_extends(script, STORAGE_SCRIPT)
	is_town_hall = _is_or_extends(script, TOWN_HALL_SCRIPT)
	is_road = _is_or_extends(script, ROAD_SCRIPT)
	script_name = script.get_global_name() if script != null else ""
	if is_road:
		unused.assign(ROAD_UNUSED)
		tint = root.get("tint")
	elif is_town_hall:
		unused.append("required_town_hall_level")
	custom_name = root.get("building_name")
	name = custom_name if custom_name != "" else file_name
	description = root.get("description")
	icon = root.get("icon_texture")
	texture = root.get("texture")
	hframes = root.get("hframes")
	vframes = root.get("vframes")
	region_enabled = root.get("region_enabled")
	region_rect = root.get("region_rect")
	reverse_frames = root.get("reverse_frames")
	show_blueprint = root.get("show_blueprint")
	min_to_start.assign(root.get("min_to_start"))
	var build_frames : int = root.get("build_frames")
	var frames : Array = root.get("frames")
	stages_undrawn = root.get("stages_undrawn")
	stages = frames.size() if stages_undrawn else (build_frames if build_frames > 0 else hframes)
	for stage in stages:
		var frame : Resource = frames[stage] if stage < frames.size() else null
		var cost : Dictionary = frame.get("costs") if frame != null else {}
		stage_costs.append(cost)
		stage_shared.append(frames.count(frame) if frame != null else 0)
		for kind in cost:
			totals[kind] = totals.get(kind, 0) + int(cost[kind])
	unlock = root.get("required_town_hall_level")
	workers = root.get("worker_slots")
	footprint = root.get("footprint")
	depth = root.get("footprint_depth")
	max_hauls = root.get("max_hauls")
	walk_cells.assign(root.get("walk_cells"))
	offset = root.get("offset")
	centered = root.get("centered")
	special = _special_values(root)
	if is_storage:
		max_items = root.get("max_items")
		holds = max_items if max_items > 0 else hframes - stages
		stores = root.get("kind")
	elif is_town_hall:
		holds = hframes - (stages - 1)
		meeples_required.assign(root.get("meeples_required"))
	_warn(frames, town_hall_levels)


func _warn(frames : Array, town_hall_levels : int) -> void:
	if texture == null:
		_add(ABOUT_SHEET, "Has no sprite sheet.")
	else:
		# A sprite with a region cuts its frames from the region, not from the whole sheet.
		var width := int(region_rect.size.x) if region_enabled else texture.get_width()
		if width % hframes != 0:
			_add(ABOUT_SHEET, "The sheet is %d px wide, which does not split into %d pictures." % [width, hframes])
	if stages > hframes and not stages_undrawn:
		_add(ABOUT_SHEET, "It has %d stages but the sheet has only %d pictures." % [stages, hframes])
	if frames.size() > stages:
		_add(ABOUT_STAGES, "It has %d stage costs but only %d stages. The extra costs are never paid." % [frames.size(), stages])
	var free_stages := 0
	for cost in stage_costs:
		if cost.is_empty():
			free_stages += 1
	if free_stages > 0 and free_stages < stages:
		_add(ABOUT_STAGES, "%d of %d stages cost nothing." % [free_stages, stages])
	var carried := carried_kinds()
	for kind in totals:
		if not carried.has(kind):
			_add(ABOUT_STAGES, "Costs %s, but meeples can only carry %s." % [kind, " and ".join(carried)])
	for kind in min_to_start:
		if not totals.has(kind):
			_add(ABOUT_RULES, "Needs %s to start, but never costs %s." % [kind, kind])
	if is_storage and holds < 1:
		_add(ABOUT_RULES, "Holds nothing: the sheet has no fill pictures and Holds is 0.")
	if is_storage and not carried.has(stores):
		_add(ABOUT_SPECIAL, "Holds \"%s\", but meeples can only carry %s." % [stores, " and ".join(carried)])
	if is_town_hall:
		if meeples_required.size() < holds - 1:
			_add(ABOUT_RULES, "Has %d levels but meeple counts for only %d upgrades." % [holds, meeples_required.size()])
	elif town_hall_levels > 0 and unlock > town_hall_levels:
		_add(ABOUT_RULES, "Never unlocks: it needs Town Hall level %d, and the Town Hall stops at %d." % [unlock, town_hall_levels])
	if not in_menu and not is_town_hall:
		_add(ABOUT_RULES, "Not in the build menu.")
	var off_footprint := 0
	for cell in walk_cells:
		if cell.x < 0 or cell.y < 0 or cell.x >= 2 * footprint or cell.y >= 2 * depth:
			off_footprint += 1
	if off_footprint > 0 and not unused.has("walk_cells"):
		_add(ABOUT_WALK, "%d walk area cell%s off the footprint, so meeples walk there anyway. Fill footprint or Clear tidies it." % [off_footprint, " is" if off_footprint == 1 else "s are"])


func _add(topic : String, text : String) -> void:
	warnings.append(text)
	warning_topics.append(topic)


## The exported values that the building's script, and any script between it and Building, add. The editor
## holds a building's scene with a stand-in for its script, which keeps only exported values, so only
## those can be read.
static func _special_values(root : Node) -> Array[Dictionary]:
	var found : Array[Dictionary] = []
	var script : Script = root.get_script()
	if script == null:
		return found
	# The list runs from the building's own script down to GridObject, with a category line before each script.
	for property in script.get_script_property_list():
		if property.usage & PROPERTY_USAGE_CATEGORY:
			if property.hint_string == BUILDING_SCRIPT:
				break
			continue
		if not property.usage & PROPERTY_USAGE_EDITOR or SHOWN_ELSEWHERE.has(property.name):
			continue
		var words := String(property.name).replace("_", " ").strip_edges()
		var value : Variant = root.get(property.name)
		# A node goes with the scene's copy when it is freed, so keep where it is instead.
		if value is Node:
			value = root.get_path_to(value)
		found.append({"name": property.name, "title": words.left(1).to_upper() + words.substr(1), "type": property.type,
			"hint": property.hint, "hint_string": property.hint_string, "value": value,
			"tip": _doc_comment(script, property.name)})
	return found


## The ## comment above the variable [param property] in [param script] or a script it extends, as one
## line, or "".
static func _doc_comment(script : Script, property : String) -> String:
	var declared := RegEx.create_from_string("^@export[^\\n]*\\bvar\\s+%s\\b" % property)
	while script != null:
		var lines := script.source_code.split("\n")
		for index in lines.size():
			if declared.search(lines[index]) == null:
				continue
			var comment : Array[String] = []
			var above := index - 1
			while above >= 0 and lines[above].strip_edges().begins_with("##"):
				comment.push_front(lines[above].strip_edges().trim_prefix("##").strip_edges())
				above -= 1
			return " ".join(comment)
		script = script.get_base_script()
	return ""


static func _is_or_extends(script : Script, target : String) -> bool:
	while script != null:
		if script.resource_path == target:
			return true
		script = script.get_base_script()
	return false

@tool
extends RefCounted
## What the building table shows for one building scene: its numbers and its warnings.
##
## The editor does not run the game's building scripts, so a building's methods (last_stage, capacity,
## max_level) cannot be called here. These facts work the same numbers out from the scene's properties.
## test_building_facts.gd checks that they still match the game's own methods.

const STORAGE_SCRIPT := "res://assets/Scripts/Buildings/storage.gd"
const TOWN_HALL_SCRIPT := "res://assets/Scripts/Buildings/town_hall.gd"

var path := ""
var name := ""
var in_menu := false
var stages := 0
## The cost of each stage, one dictionary per stage. A stage with no frame costs nothing.
var stage_costs : Array[Dictionary] = []
## How many stages share each stage's frame resource, so editing one would change them all.
var stage_shared : Array[int] = []
var totals : Dictionary[String, int] = {}
var unlock := 1
var workers := 0
var footprint := 1
var depth := 1
var max_hauls := 0
var is_storage := false
var is_town_hall := false
## A storage's capacity, or the Town Hall's top level. 0 for other buildings.
var holds := 0
var max_items := 0
var warnings : Array[String] = []


## Reads [param root], the root node of the building scene at [param scene_path].
## [param town_hall_levels] is the Town Hall's top level, 0 when it is unknown.
static func read(scene_path : String, root : Node, menu : bool, town_hall_levels : int) -> RefCounted:
	var facts = load("res://addons/building_table/building_facts.gd").new()
	facts.path = scene_path
	facts.name = scene_path.get_file().get_basename().trim_suffix("_build").capitalize()
	facts.in_menu = menu
	facts._read(root, town_hall_levels)
	return facts


## The names of every kind of cost in [param list], sorted.
static func kinds_of(list : Array) -> Array[String]:
	var kinds : Array[String] = []
	for facts in list:
		for kind in facts.totals:
			if not kinds.has(kind):
				kinds.append(kind)
	kinds.sort()
	return kinds


## The sum of every cost.
func total() -> int:
	var sum := 0
	for kind in totals:
		sum += totals[kind]
	return sum


func _read(root : Node, town_hall_levels : int) -> void:
	var script : Script = root.get_script()
	is_storage = _is_or_extends(script, STORAGE_SCRIPT)
	is_town_hall = _is_or_extends(script, TOWN_HALL_SCRIPT)
	var hframes : int = root.get("hframes")
	var build_frames : int = root.get("build_frames")
	stages = build_frames if build_frames > 0 else hframes
	var frames : Array = root.get("frames")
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
	if is_storage:
		max_items = root.get("max_items")
		holds = max_items if max_items > 0 else hframes - stages
	elif is_town_hall:
		holds = hframes - (stages - 1)
	_warn(root, frames, hframes, town_hall_levels)


func _warn(root : Node, frames : Array, hframes : int, town_hall_levels : int) -> void:
	var texture : Texture2D = root.get("texture")
	if texture == null:
		warnings.append("Has no sprite sheet.")
	else:
		# A sprite with a region cuts its frames from the region, not from the whole sheet.
		var width := int((root.get("region_rect") as Rect2).size.x) if root.get("region_enabled") else texture.get_width()
		if width % hframes != 0:
			warnings.append("The sheet is %d px wide, which does not split into %d frames." % [width, hframes])
	if stages > hframes:
		warnings.append("build_frames is %d but the sheet has only %d frames." % [stages, hframes])
	if frames.size() > stages:
		warnings.append("Has %d stage costs but only %d stages: the last %d are never paid." % [frames.size(), stages, frames.size() - stages])
	var free_stages := 0
	for cost in stage_costs:
		if cost.is_empty():
			free_stages += 1
	if free_stages > 0 and free_stages < stages:
		warnings.append("%d of %d stages cost nothing." % [free_stages, stages])
	var min_to_start : Dictionary = root.get("min_to_start")
	for kind in min_to_start:
		if not totals.has(kind):
			warnings.append("Needs %s to start, but never costs %s." % [kind, kind])
	if is_storage and holds < 1:
		warnings.append("Holds nothing: the sheet has no fill frames and max_items is 0.")
	if is_town_hall:
		var counts : Array = root.get("meeples_required")
		if counts.size() < holds - 1:
			warnings.append("Has %d levels but meeple counts for only %d upgrades." % [holds, counts.size()])
	elif town_hall_levels > 0 and unlock > town_hall_levels:
		warnings.append("Never unlocks: it needs Town Hall level %d, and the Town Hall stops at %d." % [unlock, town_hall_levels])
	if not in_menu and not is_town_hall:
		warnings.append("Not in the build menu.")


static func _is_or_extends(script : Script, target : String) -> bool:
	while script != null:
		if script.resource_path == target:
			return true
		script = script.get_base_script()
	return false

@tool
extends RefCounted
## Changes to a building's root node that need more than one property set: stage costs and stages.
##
## Each stage's cost is a BuildFrame resource, and stages may share one. Changing a shared cost changes it
## for every stage that shares it, until one is given its own cost. These run on the root of an opened scene
## and do not save it; building_saver.gd does that.

const BUILD_FRAME_SCRIPT := "res://assets/Scripts/Buildings/build_frame.gd"


## How many stages [param root] has: build_frames, or every picture in the sheet when that is 0. While its
## construction pictures are not drawn, the list of costs says how many.
static func stage_count(root : Node) -> int:
	if root.get("stages_undrawn"):
		return (root.get("frames") as Array).size()
	var build_frames : int = root.get("build_frames")
	return build_frames if build_frames > 0 else int(root.get("hframes"))


## Sets one cost of one stage, and of every stage that shares its cost. A stage with no frame yet gets one,
## and so does every stage before it. A value of 0 takes the kind out.
static func set_stage_cost(root : Node, stage : int, kind : String, value : int) -> void:
	var frames := _frames(root)
	var frame := _shared_frame(frames, stage)
	var costs : Dictionary = frame.get("costs").duplicate()
	if value > 0:
		costs[kind] = value
	else:
		costs.erase(kind)
	frame.set("costs", costs)
	root.set("frames", frames)


## Gives [param stage] its own cost, a copy of the one it shares, so changing it leaves the others alone.
static func own_cost(root : Node, stage : int) -> void:
	var frames := _frames(root)
	_own_frame(frames, stage)
	root.set("frames", frames)


## Adds a stage at the end, costing what the last stage costs. It uses the next picture in the sheet.
static func add_stage(root : Node) -> void:
	var count := stage_count(root)
	var frames := _frames(root)
	var last := _own_frame(frames, count - 1) if count > 0 else null
	while frames.size() > count:
		frames.pop_back()
	var frame : Resource = last.duplicate() if last != null else load(BUILD_FRAME_SCRIPT).new()
	frames.append(frame)
	root.set("frames", frames)
	if not root.get("stages_undrawn"):
		root.set("build_frames", count + 1)


## Takes the last stage away, and its cost. The building is finished one picture sooner.
static func remove_last_stage(root : Node) -> void:
	var count := stage_count(root)
	if count <= 1:
		return
	var frames := _frames(root)
	while frames.size() > count - 1:
		frames.pop_back()
	root.set("frames", frames)
	if not root.get("stages_undrawn"):
		root.set("build_frames", count - 1)


## Gives every stage the cost of the first stage. They share one frame afterwards, so the scene stays short.
static func same_cost_everywhere(root : Node) -> void:
	var count := stage_count(root)
	var frames := _frames(root)
	var shared : Resource = _own_frame(frames, 0).duplicate()
	frames.clear()
	for stage in count:
		frames.append(shared)
	root.set("frames", frames)


## A copy of the root's frames list, which can be changed. A scene that never set frames hands back the
## script's default, which cannot.
static func _frames(root : Node) -> Array:
	return (root.get("frames") as Array).duplicate()


## The frame of [param stage] in [param frames], copied, with every stage that shared it now sharing the copy.
## The copy keeps the scene that was loaded untouched until it is saved. Added when missing.
static func _shared_frame(frames : Array, stage : int) -> Resource:
	while frames.size() <= stage:
		frames.append(load(BUILD_FRAME_SCRIPT).new())
	var old : Resource = frames[stage]
	if old == null:
		frames[stage] = load(BUILD_FRAME_SCRIPT).new()
		return frames[stage]
	var copy : Resource = old.duplicate()
	for index in frames.size():
		if frames[index] == old:
			frames[index] = copy
	return copy


## The frame of [param stage] in [param frames], made its own: added when missing, copied when shared.
static func _own_frame(frames : Array, stage : int) -> Resource:
	while frames.size() <= stage:
		frames.append(load(BUILD_FRAME_SCRIPT).new())
	var frame : Resource = frames[stage]
	if frame == null or frames.count(frame) > 1:
		frame = frame.duplicate() if frame != null else load(BUILD_FRAME_SCRIPT).new()
		frames[stage] = frame
	return frame

extends DevTool
class_name JobTools
## The Jobs tab of the dev menu: who does what.
##
## The top lines count the meeples: builders, idle builders and workers, and the jobs waiting. The list below
## has four groups: jobs waiting for a builder, builders on a job, idle builders, and buildings with workers. Each
## group's line counts its rows by kind. A click on a row moves the camera there, and a meeple's or a building's row
## also shows it in the Inspect tab's details. A click on a group's line folds it.
##
## The list is read again every REFRESH_SECONDS while the tab is open, but not while the mouse is over it, so a row
## holds still to be clicked. A group shows at most MAX_ROWS rows.

const REFRESH_SECONDS := 1.0
const MAX_ROWS := 40
## How long a ring marks the place of a waiting job the camera moved to, in seconds.
const MARK_SECONDS := 2.0
const MARK_COLOR := Color(1.0, 0.88, 0.35, 1.0)

@export var summary_label : Label
@export var list : Tree

## Which groups the player folded, by their key, so a refresh keeps them folded.
var _folded : Dictionary[String, bool] = {}
var _refresh_at := 0
var _mark_at := Vector2.INF
var _mark_until := 0
## The idle builder the `idle` command looked at last, so the next one is another.
var _last_idle := -1

func _ready() -> void:
	list.hide_root = true
	list.item_mouse_selected.connect(_on_row_clicked)
	list.item_collapsed.connect(_on_folded)

func add_commands(console : DevConsole) -> void:
	console.add_command("jobs", "jobs", "Counts the meeples and the jobs: waiting, under way, idle builders and workers.", _jobs_command)
	console.add_command("idle", "idle", "Moves the camera to the next idle builder and inspects it.", func(_args : PackedStringArray) -> String: return look_at_idle())

## Moves the camera to the next builder with nothing to do and inspects it. Returns what it did.
func look_at_idle() -> String:
	var idle := _idle_builders()
	if idle.is_empty():
		return "No builder is idle."
	_last_idle = (_last_idle + 1) % idle.size()
	_look_at({"meeple": idle[_last_idle]})
	return "Idle builder %d of %d. Type idle again for the next." % [_last_idle + 1, idle.size()]

func _process(_delta : float) -> void:
	if get_tree().paused:
		return
	if _mark_until > 0:
		queue_redraw()
		if Time.get_ticks_msec() > _mark_until:
			_mark_until = 0
	if not page.is_visible_in_tree() or Time.get_ticks_msec() < _refresh_at:
		return
	# The rows hold still under the mouse, so the one about to be clicked does not move away.
	if list.get_global_rect().has_point(list.get_global_mouse_position()):
		return
	_refresh_at = Time.get_ticks_msec() + int(REFRESH_SECONDS * 1000)
	_refresh()

func _draw() -> void:
	if _mark_until == 0:
		return
	var px := 1.0 / get_global_transform_with_canvas().get_scale().x
	var grow := fmod(Time.get_ticks_msec() / 600.0, 1.0)
	draw_circle(_mark_at, (10.0 + grow * 14.0) * px, Color(MARK_COLOR, 1.0 - grow), false, 3.0 * px)
	draw_circle(_mark_at, 3.0 * px, MARK_COLOR)

func _refresh() -> void:
	var builders := 0
	var idle := 0
	var workers := 0
	var working : Array[Meeple] = []
	for meeple in JobSystem.workers:
		if is_instance_valid(meeple.workplace):
			workers += 1
		else:
			builders += 1
			if meeple.job == null:
				idle += 1
			else:
				working.append(meeple)
	var waiting := JobSystem.waiting_jobs()
	summary_label.text = "%s: %s (%d idle), %s\n%s waiting, %s" % [_count(JobSystem.workers.size(), "meeple"),
			_count(builders, "builder"), idle, _count(workers, "worker"), _count(waiting.size(), "job"),
			_count(JobSystem.open_slot_count(), "empty worker slot")]
	list.clear()
	var root := list.create_item()
	_add_waiting(root, waiting)
	_add_working(root, working)
	_add_idle(root, _idle_builders())
	_add_workplaces(root)

func _add_waiting(root : TreeItem, waiting : Array[Job]) -> void:
	var group := _add_group(root, "waiting", "Waiting for a builder: %d %s" % [waiting.size(), _kinds_text(waiting)])
	for job in waiting.slice(0, MAX_ROWS):
		_add_row(group, job.describe(), {"at": _to_here(job.place())})
	_add_more(group, waiting.size())

func _add_working(root : TreeItem, working : Array[Meeple]) -> void:
	var jobs : Array[Job] = []
	for meeple in working:
		jobs.append(meeple.job)
	var group := _add_group(root, "working", "Builders on a job: %d %s" % [working.size(), _kinds_text(jobs)])
	for meeple in working.slice(0, MAX_ROWS):
		_add_row(group, meeple.job.describe(), {"meeple": meeple})
	_add_more(group, working.size())

func _add_idle(root : TreeItem, idle : Array[Meeple]) -> void:
	var group := _add_group(root, "idle", "Idle builders: %d" % idle.size())
	for meeple in idle.slice(0, MAX_ROWS):
		_add_row(group, "Nothing to do: %s" % meeple.way_state(), {"meeple": meeple})
	_add_more(group, idle.size())

func _add_workplaces(root : TreeItem) -> void:
	var places : Array[Building] = []
	var count := 0
	for node in get_tree().get_nodes_in_group(Building.COMPLETED_GROUP):
		var building := node as Building
		if building.worker_slots > 0 and building.worker_building() == building:
			places.append(building)
			count += building.workers.size()
	var group := _add_group(root, "workers", "Workers: %d in %d buildings" % [count, places.size()])
	for building in places.slice(0, MAX_ROWS):
		var row := _add_row(group, "%s: %d of %d workers" % [building.display_name(), building.workers.size(), building.worker_slots], {"building": building})
		for worker in building.workers:
			_add_row(row, worker.job.describe() if worker.job != null else "Nothing to do", {"meeple": worker})
	_add_more(group, places.size())

func _add_group(root : TreeItem, key : String, text : String) -> TreeItem:
	var item := list.create_item(root)
	item.set_text(0, text)
	item.set_custom_color(0, MARK_COLOR)
	item.set_metadata(0, {"group": key})
	item.collapsed = _folded.get(key, false)
	return item

func _add_row(parent : TreeItem, text : String, target : Dictionary) -> TreeItem:
	var item := list.create_item(parent)
	item.set_text(0, text)
	item.set_metadata(0, target)
	return item

## A last row that says how many more there are than the group shows.
func _add_more(group : TreeItem, total : int) -> void:
	if total > MAX_ROWS:
		var item := list.create_item(group)
		item.set_text(0, "...and %d more" % (total - MAX_ROWS))
		item.set_selectable(0, false)
	elif total == 0:
		var item := list.create_item(group)
		item.set_text(0, "none")
		item.set_selectable(0, false)

## "(10 haul, 4 chop)": how many jobs of each kind, from their class names.
## "1 meeple" or "3 meeples".
static func _count(count : int, word : String) -> String:
	return "%d %s%s" % [count, word, "" if count == 1 else "s"]

static func _kinds_text(jobs : Array[Job]) -> String:
	var counts : Dictionary[String, int] = {}
	for job in jobs:
		var kind : String = job.get_script().get_global_name().trim_suffix("Job").to_lower()
		counts[kind] = counts.get(kind, 0) + 1
	if counts.is_empty():
		return ""
	var parts := PackedStringArray()
	for kind in counts:
		parts.append("%d %s" % [counts[kind], kind])
	return "(%s)" % ", ".join(parts)

func _idle_builders() -> Array[Meeple]:
	var idle : Array[Meeple] = []
	for meeple in JobSystem.workers:
		if meeple.job == null and not is_instance_valid(meeple.workplace):
			idle.append(meeple)
	return idle

## A point in world space, in Grid's space.
func _to_here(world : Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * world

func _on_row_clicked(_at : Vector2, button : int) -> void:
	var item := list.get_selected()
	if item == null or button != MOUSE_BUTTON_LEFT:
		return
	var target : Dictionary = item.get_metadata(0) if item.get_metadata(0) is Dictionary else {}
	if target.has("group"):
		item.collapsed = not item.collapsed
		return
	_look_at(target)

func _on_folded(item : TreeItem) -> void:
	var target : Variant = item.get_metadata(0)
	if target is Dictionary and (target as Dictionary).has("group"):
		_folded[target["group"]] = item.collapsed

## Moves the camera to a row's meeple, building or place, and inspects the meeple or building.
func _look_at(target : Dictionary) -> void:
	var inspector := menu.find_tool(InspectTools) as InspectTools
	if target.has("meeple"):
		var meeple : Meeple = target["meeple"]
		menu.look_at_spot(meeple.centre())
		inspector.inspect_meeple(meeple)
	elif target.has("building") and is_instance_valid(target["building"]):
		var building : Building = target["building"]
		menu.look_at_spot(_to_here(building.global_position))
		inspector.inspect_building(building)
	elif target.has("at"):
		_mark_at = target["at"]
		_mark_until = Time.get_ticks_msec() + int(MARK_SECONDS * 1000)
		menu.look_at_spot(_mark_at)
		queue_redraw()

func _jobs_command(_args : PackedStringArray) -> String:
	_refresh()
	var lines := PackedStringArray([summary_label.text])
	var group := list.get_root().get_first_child()
	while group != null:
		lines.append(group.get_text(0))
		group = group.get_next()
	return "\n".join(lines)

@tool
extends VBoxContainer
## The Buildings tab in the editor's bottom panel: one row per building scene, with its numbers and warnings.
##
## The left table edits a building's own numbers, the right one the cost of each stage of the picked
## building. Every edit is saved to the scene file straight away. Double-click a row to open its scene.

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const BUILD_FRAME_SCRIPT := "res://assets/Scripts/Buildings/build_frame.gd"
const MAX_COST := 999
## The tab's smallest height, before the editor's scale. Tall enough for about ten rows.
const MIN_HEIGHT := 360.0

## One editable number column: its title, the property it sets, and its smallest and largest value.
const NUMBERS : Array[Dictionary] = [
	{"title": "Unlock", "property": "required_town_hall_level", "min": 1, "max": 10, "tip": "Town Hall level it needs"},
	{"title": "Workers", "property": "worker_slots", "min": 0, "max": 20, "tip": "Meeples that work here"},
	{"title": "Width", "property": "footprint", "min": 1, "max": 4, "tip": "Footprint, in cells"},
	{"title": "Depth", "property": "footprint_depth", "min": 1, "max": 4, "tip": "Footprint depth, in cells"},
	{"title": "Hauls", "property": "max_hauls", "min": 0, "max": 50, "tip": "Drops on their way at once"},
]

var _status : Label
var _table : Tree
var _stages : Tree
var _stages_title : Label
var _new_dialog : ConfirmationDialog
var _new_name : LineEdit
var _new_from : OptionButton
var _new_in_menu : CheckBox
var _facts : Array = []
var _kinds : Array[String] = []
var _picked := ""
var _refresh_queued := false


func _ready() -> void:
	name = "Buildings"
	custom_minimum_size.y = MIN_HEIGHT * EditorInterface.get_editor_scale()
	var bar := HBoxContainer.new()
	add_child(bar)
	var refresh_button := Button.new()
	refresh_button.text = "Refresh"
	refresh_button.pressed.connect(refresh)
	bar.add_child(refresh_button)
	var new_button := Button.new()
	new_button.text = "New building..."
	new_button.pressed.connect(_ask_new_building)
	bar.add_child(new_button)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	bar.add_child(_status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	_table = Tree.new()
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table.size_flags_stretch_ratio = 3.0
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.select_mode = Tree.SELECT_ROW
	_table.item_edited.connect(_on_table_edited)
	_table.item_selected.connect(_on_table_selected)
	_table.item_activated.connect(_on_table_activated)
	split.add_child(_table)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(side)
	_stages_title = Label.new()
	side.add_child(_stages_title)
	_stages = Tree.new()
	_stages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stages.hide_root = true
	_stages.column_titles_visible = true
	_stages.item_edited.connect(_on_stage_edited)
	side.add_child(_stages)
	_make_new_dialog()

	visibility_changed.connect(_on_visibility_changed)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(queue_refresh)
	refresh()


## Reads every building scene again and rebuilds both tables, on the next frame.
func queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	refresh.call_deferred()


## Reads every building scene again and rebuilds both tables.
func refresh() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	_facts = _read_all()
	_kinds = Facts.kinds_of(_facts)
	_fill_table()
	_fill_stages()


func _read_all() -> Array:
	var menu := Files.menu_paths()
	var roots := {}
	var hall_levels := 0
	for path in Files.scene_paths():
		var scene := load(path) as PackedScene
		var root := scene.instantiate() if scene != null else null
		if root == null:
			continue
		roots[path] = root
		var facts := Facts.read(path, root, menu.has(path), 0)
		if facts.is_town_hall:
			hall_levels = facts.holds
	var list := []
	for path in roots:
		list.append(Facts.read(path, roots[path], menu.has(path), hall_levels))
		roots[path].free()
	list.sort_custom(func(a, b) -> bool: return _order(a, menu) < _order(b, menu))
	return list


static func _order(facts, menu : Array[String]) -> String:
	var at := menu.find(facts.path)
	return "%03d" % at if at >= 0 else "999" + facts.name


func _columns() -> Array[String]:
	var titles : Array[String] = ["Building", "Menu"]
	for number in NUMBERS:
		titles.append(number.title)
	titles.append_array(["Stages", "Holds"])
	titles.append_array(_kinds)
	titles.append_array(["Total", "Warnings"])
	return titles


func _fill_table() -> void:
	var titles := _columns()
	var scale := EditorInterface.get_editor_scale()
	_table.clear()
	_table.columns = titles.size()
	for column in titles.size():
		_table.set_column_title(column, titles[column])
		_table.set_column_expand(column, column == titles.size() - 1)
		_table.set_column_custom_minimum_width(column, int((140 if column == 0 else 52) * scale))
	for index in NUMBERS.size():
		_table.set_column_title_tooltip_text(2 + index, NUMBERS[index].tip)
	_table.set_column_title_tooltip_text(2 + NUMBERS.size() + 1, "Storage: drops it holds. Town Hall: its top level.")
	var root := _table.create_item()
	var warning_icon := EditorInterface.get_editor_theme().get_icon(&"NodeWarning", &"EditorIcons")
	for facts in _facts:
		var row := _table.create_item(root)
		row.set_metadata(0, facts.path)
		row.set_text(0, facts.name)
		row.set_tooltip_text(0, facts.path)
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		row.set_checked(1, facts.in_menu)
		row.set_editable(1, not facts.is_town_hall)
		var values := [facts.unlock, facts.workers, facts.footprint, facts.depth, facts.max_hauls]
		for index in NUMBERS.size():
			_set_number(row, 2 + index, values[index], NUMBERS[index].min, NUMBERS[index].max)
		var column := 2 + NUMBERS.size()
		row.set_text(column, str(facts.stages))
		row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
		column += 1
		if facts.is_storage:
			_set_number(row, column, facts.holds, 0, MAX_COST)
			row.set_tooltip_text(column, "Drops it holds. Sets max_items; 0 counts the sheet's fill frames.")
		elif facts.is_town_hall:
			row.set_text(column, "%d levels" % facts.holds)
		column += 1
		for kind in _kinds:
			row.set_text(column, str(facts.totals.get(kind, 0)))
			row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
			column += 1
		row.set_text(column, str(facts.total()))
		row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
		column += 1
		if not facts.warnings.is_empty():
			row.set_icon(0, warning_icon)
			row.set_tooltip_text(0, "\n".join(facts.warnings))
			row.set_text(column, " ".join(facts.warnings))
			row.set_tooltip_text(column, "\n".join(facts.warnings))
		if facts.path == _picked:
			row.select(0)


func _set_number(row : TreeItem, column : int, value : int, low : int, high : int) -> void:
	row.set_cell_mode(column, TreeItem.CELL_MODE_RANGE)
	row.set_range_config(column, low, high, 1)
	row.set_range(column, value)
	row.set_editable(column, true)


func _fill_stages() -> void:
	_stages.clear()
	var facts = _picked_facts()
	if facts == null:
		_stages_title.text = "Pick a building to edit the cost of each stage."
		return
	_stages_title.text = "%s: cost of each stage" % facts.name
	_stages.columns = _kinds.size() + 2
	_stages.set_column_title(0, "Stage")
	for index in _kinds.size():
		_stages.set_column_title(1 + index, _kinds[index])
	_stages.set_column_title(_kinds.size() + 1, "Shared")
	var scale := EditorInterface.get_editor_scale()
	for column in _kinds.size() + 1:
		_stages.set_column_expand(column, false)
		_stages.set_column_custom_minimum_width(column, int(52 * scale))
	_stages.set_column_expand(_kinds.size() + 1, true)
	var root := _stages.create_item()
	for stage in facts.stages:
		var row := _stages.create_item(root)
		row.set_text(0, str(stage + 1))
		for index in _kinds.size():
			_set_number(row, 1 + index, facts.stage_costs[stage].get(_kinds[index], 0), 0, MAX_COST)
		if facts.stage_shared[stage] > 1:
			row.set_text(_kinds.size() + 1, "x%d" % facts.stage_shared[stage])
			row.set_tooltip_text(_kinds.size() + 1, "%d stages share this cost. Editing this stage gives it its own cost; the others keep theirs." % facts.stage_shared[stage])


func _picked_facts():
	for facts in _facts:
		if facts.path == _picked:
			return facts
	return null


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		queue_refresh()


func _on_table_selected() -> void:
	_picked = _table.get_selected().get_metadata(0)
	_fill_stages()


func _on_table_activated() -> void:
	EditorInterface.open_scene_from_path(_table.get_selected().get_metadata(0))


func _on_table_edited() -> void:
	var row := _table.get_edited()
	var column := _table.get_edited_column()
	var path : String = row.get_metadata(0)
	if column == 1:
		_show_result(_set_in_menu(path, row.is_checked(1)), "%s %s the build menu." % [path.get_file(), "added to" if row.is_checked(1) else "taken out of"])
		queue_refresh()
		return
	var value := int(row.get_range(column))
	if column >= 2 and column < 2 + NUMBERS.size():
		var property : String = NUMBERS[column - 2].property
		_change(path, func(root : Node) -> void: root.set(property, value), "%s = %d" % [property, value])
	elif column == 2 + NUMBERS.size() + 1:
		_change(path, func(root : Node) -> void: root.set("max_items", value), "max_items = %d" % value)


func _on_stage_edited() -> void:
	var row := _stages.get_edited()
	var column := _stages.get_edited_column()
	var stage := int(row.get_text(0)) - 1
	var kind := _kinds[column - 1]
	var value := int(row.get_range(column))
	_change(_picked, func(root : Node) -> void: _set_stage_cost(root, stage, kind, value), "stage %d %s = %d" % [stage + 1, kind, value])


## Sets one cost of one stage. A stage whose frame other stages share gets its own copy first.
## A stage with no frame yet gets one, and so does every stage before it.
static func _set_stage_cost(root : Node, stage : int, kind : String, value : int) -> void:
	# A scene that never set frames hands back the script's default, which cannot be changed: copy it.
	var frames : Array = (root.get("frames") as Array).duplicate()
	while frames.size() <= stage:
		frames.append(load(BUILD_FRAME_SCRIPT).new())
	var frame : Resource = frames[stage]
	if frame == null or frames.count(frame) > 1:
		frame = frame.duplicate() if frame != null else load(BUILD_FRAME_SCRIPT).new()
		frames[stage] = frame
	var costs : Dictionary = frame.get("costs").duplicate()
	if value > 0:
		costs[kind] = value
	else:
		costs.erase(kind)
	frame.set("costs", costs)
	root.set("frames", frames)


## Puts a scene in the build menu or takes it out. Build_Menu.gd open in the Script editor is left alone,
## because its unsaved text there could save over the change, or lose its own. Returns an error message, or "".
func _set_in_menu(path : String, on : bool) -> String:
	for script in EditorInterface.get_script_editor().get_open_scripts():
		if script.resource_path == Files.MENU_SCRIPT:
			return "Close %s in the Script editor first." % Files.MENU_SCRIPT.get_file()
	var error := Files.set_in_menu(path, on)
	EditorInterface.get_resource_filesystem().update_file(Files.MENU_SCRIPT)
	return error


## Changes the scene at [param path] with [param edit] and saves it. A scene open in the editor is reloaded,
## so the editor's copy does not save over the change later. One with unsaved changes is left alone.
func _change(path : String, edit : Callable, what : String) -> void:
	if EditorInterface.get_unsaved_scenes().has(path):
		_show_result("%s has unsaved changes in the editor. Save it first, then edit it here." % path.get_file(), "")
		queue_refresh()
		return
	var scene := load(path) as PackedScene
	var root := scene.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	edit.call(root)
	var error := scene.pack(root)
	root.free()
	if error == OK:
		error = ResourceSaver.save(scene, path)
	if error != OK:
		_show_result("Could not save %s: %s" % [path.get_file(), error_string(error)], "")
		queue_refresh()
		return
	if EditorInterface.get_open_scenes().has(path):
		EditorInterface.reload_scene_from_path(path)
	_show_result("", "%s: %s" % [path.get_file(), what])
	queue_refresh()


func _show_result(error : String, done : String) -> void:
	_status.text = error if error != "" else done
	_status.modulate = Color(1, 0.55, 0.45) if error != "" else Color.WHITE
	if error != "":
		push_warning("Building table: " + error)


func _make_new_dialog() -> void:
	_new_dialog = ConfirmationDialog.new()
	_new_dialog.title = "New building"
	_new_dialog.ok_button_text = "Make it"
	var box := VBoxContainer.new()
	_new_dialog.add_child(box)
	var name_label := Label.new()
	name_label.text = "Name"
	box.add_child(name_label)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "Bakery"
	box.add_child(_new_name)
	var from_label := Label.new()
	from_label.text = "Copy everything from"
	box.add_child(from_label)
	_new_from = OptionButton.new()
	box.add_child(_new_from)
	_new_in_menu = CheckBox.new()
	_new_in_menu.text = "Add it to the build menu"
	_new_in_menu.button_pressed = true
	box.add_child(_new_in_menu)
	var hint := Label.new()
	hint.text = "The new scene opens, so you can give it its own sprite sheet."
	hint.modulate = Color(1, 1, 1, 0.6)
	box.add_child(hint)
	_new_dialog.confirmed.connect(_make_new_building)
	_new_dialog.register_text_enter(_new_name)
	add_child(_new_dialog)


func _ask_new_building() -> void:
	_new_from.clear()
	for facts in _facts:
		if facts.is_town_hall:
			continue
		_new_from.add_item(facts.name)
		_new_from.set_item_metadata(_new_from.item_count - 1, facts.path)
		if facts.path == _picked:
			_new_from.select(_new_from.item_count - 1)
	_new_name.text = ""
	_new_dialog.popup_centered(Vector2i(360, 0))
	_new_name.grab_focus()


func _make_new_building() -> void:
	if _new_name.text.strip_edges() == "" or _new_from.selected < 0:
		_show_result("Give the building a name.", "")
		return
	var from : String = _new_from.get_selected_metadata()
	var to := Files.FOLDER.path_join(Files.file_name_for(_new_name.text))
	var error := Files.copy_scene(from, to)
	if error != "":
		_show_result(error, "")
		return
	EditorInterface.get_resource_filesystem().update_file(to)
	_picked = to
	_show_result("", "Made %s from %s." % [to.get_file(), from.get_file()])
	if _new_in_menu.button_pressed:
		error = _set_in_menu(to, true)
		if error != "":
			_show_result("Made %s, but did not add it to the build menu: %s" % [to.get_file(), error], "")
	EditorInterface.open_scene_from_path(to)
	queue_refresh()

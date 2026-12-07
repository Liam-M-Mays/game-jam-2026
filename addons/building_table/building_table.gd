@tool
extends VBoxContainer
## The Buildings tab, in Game data in the editor's bottom panel: one row per building scene, to compare them all.
##
## It edits a building's numbers and whether it is in the build menu, and shows its total cost and warnings.
## The Special column sums up the values only that kind of building has, like a road's speed. A cell a
## building does not use, like a road's workers, is left empty. Every edit is saved to the scene file
## straight away. The Building details tab edits one building's pictures, stages and text: pick a row and
## press Edit details, or double-click the row.

## The row of [param path] was picked.
signal picked(path : String)
## Edit details was pressed for [param path], or its row double-clicked.
signal open_requested(path : String)
## A change was saved to a building scene or to the build menu.
signal saved

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const Saver := preload("res://addons/building_table/building_saver.gd")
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
var _undo : Button
var _table : Tree
var _details_button : Button
var _new_dialog : ConfirmationDialog
var _new_name : LineEdit
var _new_from : OptionButton
var _new_in_menu : CheckBox
var _new_check : Label
var _facts : Array = []
var _kinds : Array[String] = []
var _picked := ""
var _refresh_queued := false


func _ready() -> void:
	name = "Buildings"
	custom_minimum_size.y = MIN_HEIGHT * EditorInterface.get_editor_scale()
	var bar := HBoxContainer.new()
	add_child(bar)
	var theme := EditorInterface.get_editor_theme()
	_details_button = Button.new()
	_details_button.text = "Edit details"
	_details_button.icon = theme.get_icon(&"Edit", &"EditorIcons")
	_details_button.tooltip_text = "Open the picked building in the Building details tab: its name, pictures and the cost of each stage. Double-clicking a row does the same."
	_details_button.disabled = true
	_details_button.pressed.connect(func() -> void: open_requested.emit(_picked))
	bar.add_child(_details_button)
	var new_button := Button.new()
	new_button.text = "New building..."
	new_button.icon = theme.get_icon(&"Add", &"EditorIcons")
	new_button.tooltip_text = "Make a new building by copying one you have."
	new_button.pressed.connect(_ask_new_building)
	bar.add_child(new_button)
	var refresh_button := Button.new()
	refresh_button.text = "Refresh"
	refresh_button.icon = theme.get_icon(&"Reload", &"EditorIcons")
	refresh_button.tooltip_text = "Read every building scene again. The table also does this by itself after a change."
	refresh_button.pressed.connect(refresh)
	bar.add_child(refresh_button)
	_undo = Saver.undo_button(_on_undone)
	bar.add_child(_undo)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.tooltip_text = "What was saved last."
	bar.add_child(_status)

	_table = Tree.new()
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.select_mode = Tree.SELECT_ROW
	_table.item_edited.connect(_on_table_edited)
	_table.item_selected.connect(_on_table_selected)
	_table.item_activated.connect(_on_table_activated)
	add_child(_table)
	_make_new_dialog()

	visibility_changed.connect(_on_visibility_changed)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(queue_refresh)
	refresh()


## Reads every building scene again and rebuilds the table, on the next frame.
func queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	refresh.call_deferred()


## Reads every building scene again and rebuilds the table.
func refresh() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	_facts = Facts.read_all()
	_kinds = Facts.kinds_of(_facts)
	_fill_table()
	Saver.update_undo_button(_undo)


func _columns() -> Array[String]:
	var titles : Array[String] = ["Building", "Menu"]
	for number in NUMBERS:
		titles.append(number.title)
	titles.append_array(["Stages", "Holds", "Special"])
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
		var width := 140 if column == 0 else 160 if titles[column] == "Special" else 76 if titles[column] == "Holds" else 52
		_table.set_column_custom_minimum_width(column, int(width * scale))
	_table.set_column_title_tooltip_text(0, "The name players see. Double-click a row to edit it in Building details.")
	_table.set_column_title_tooltip_text(1, "Ticked: it is in the game's build menu.")
	for index in NUMBERS.size():
		_table.set_column_title_tooltip_text(2 + index, NUMBERS[index].tip)
	var title_column := 2 + NUMBERS.size()
	_table.set_column_title_tooltip_text(title_column, "How many stages it is built in. Change them in Building details.")
	_table.set_column_title_tooltip_text(title_column + 1, "Storage: drops it holds. Town Hall: its top level.")
	_table.set_column_title_tooltip_text(title_column + 2, "Values only this kind of building has, like a road's speed. Change them in Building details.")
	title_column += 3
	for kind in _kinds:
		_table.set_column_title_tooltip_text(title_column, "The %s all its stages cost together. Change it per stage in Building details." % kind)
		title_column += 1
	_table.set_column_title_tooltip_text(title_column, "Everything all its stages cost together.")
	_table.set_column_title_tooltip_text(title_column + 1, "Problems found in the scene. Building details shows each next to what it is about.")
	var root := _table.create_item()
	var warning_icon := EditorInterface.get_editor_theme().get_icon(&"NodeWarning", &"EditorIcons")
	for facts in _facts:
		var row := _table.create_item(root)
		row.set_metadata(0, facts.path)
		row.set_text(0, facts.name)
		row.set_tooltip_text(0, "%s\nDouble-click to edit its details." % facts.path)
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		row.set_checked(1, facts.in_menu)
		row.set_editable(1, not facts.is_town_hall)
		row.set_tooltip_text(1, "The Town Hall is placed at the start, so it is never in the menu." if facts.is_town_hall else "Tick to put it in the build menu.")
		var values := [facts.unlock, facts.workers, facts.footprint, facts.depth, facts.max_hauls]
		for index in NUMBERS.size():
			if facts.unused.has(NUMBERS[index].property):
				row.set_tooltip_text(2 + index, "%s does not use this." % facts.name)
				continue
			_set_number(row, 2 + index, values[index], NUMBERS[index].min, NUMBERS[index].max)
			row.set_tooltip_text(2 + index, NUMBERS[index].tip)
		var column := 2 + NUMBERS.size()
		var staged : bool = not facts.unused.has("frames")
		if staged:
			row.set_text(column, str(facts.stages))
			row.set_tooltip_text(column, "Built in %d stages." % facts.stages)
			row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			row.set_tooltip_text(column, "Laid at once and free: no stages or costs.")
		column += 1
		if facts.is_storage:
			_set_number(row, column, facts.holds, 0, MAX_COST)
			row.set_tooltip_text(column, "Drops it holds. Sets max_items; 0 counts the sheet's fill frames.")
		elif facts.is_town_hall:
			row.set_text(column, "%d levels" % facts.holds)
			row.set_tooltip_text(column, "The Town Hall has %d levels." % facts.holds)
		column += 1
		var special := _special_text(facts)
		row.set_text(column, ", ".join(special))
		row.set_tooltip_text(column, "\n".join(special) if not special.is_empty() else "Nothing only this kind of building has.")
		column += 1
		for kind in _kinds:
			if staged:
				row.set_text(column, str(facts.totals.get(kind, 0)))
				row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
				row.set_tooltip_text(column, "%d %s over all stages." % [facts.totals.get(kind, 0), kind])
			column += 1
		if staged:
			row.set_text(column, str(facts.total()))
			row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
			row.set_tooltip_text(column, "Everything together.")
		column += 1
		if not facts.warnings.is_empty():
			row.set_icon(0, warning_icon)
			row.set_tooltip_text(0, "%s\n%s" % [facts.path, "\n".join(facts.warnings)])
			row.set_text(column, " ".join(facts.warnings))
			row.set_tooltip_text(column, "\n".join(facts.warnings))
		if facts.path == _picked:
			row.select(0)


## The special values of [param facts] that read well as a number, a tick or a word, like "Speed 1.5".
static func _special_text(facts) -> Array[String]:
	var parts : Array[String] = []
	for entry in facts.special:
		var value : Variant = entry.value
		if value is float:
			parts.append("%s %s" % [entry.title, String.num(value, 2)])
		elif value is int or value is bool or value is String or value is StringName:
			parts.append("%s %s" % [entry.title, value])
	return parts


func _set_number(row : TreeItem, column : int, value : int, low : int, high : int) -> void:
	row.set_cell_mode(column, TreeItem.CELL_MODE_RANGE)
	row.set_range_config(column, low, high, 1)
	row.set_range(column, value)
	row.set_editable(column, true)


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		queue_refresh()


func _on_table_selected() -> void:
	_picked = _table.get_selected().get_metadata(0)
	_details_button.disabled = false
	picked.emit(_picked)


func _on_table_activated() -> void:
	open_requested.emit(_table.get_selected().get_metadata(0))


func _on_table_edited() -> void:
	var row := _table.get_edited()
	var column := _table.get_edited_column()
	var path : String = row.get_metadata(0)
	var building := row.get_text(0)
	if column == 1:
		_show_result(Saver.set_in_menu(path, row.is_checked(1)), "%s %s the build menu." % [building, "added to" if row.is_checked(1) else "taken out of"])
		saved.emit()
		queue_refresh()
		return
	var value := int(row.get_range(column))
	if column >= 2 and column < 2 + NUMBERS.size():
		var property : String = NUMBERS[column - 2].property
		_change(path, func(root : Node) -> void: root.set(property, value), "Saved %s: %s = %d" % [building, NUMBERS[column - 2].title, value])
	elif column == 2 + NUMBERS.size() + 1:
		_change(path, func(root : Node) -> void: root.set("max_items", value), "Saved %s: Holds = %d" % [building, value])


## Changes the scene at [param path] with [param edit] and saves it, and says so in the status line.
func _change(path : String, edit : Callable, done : String) -> void:
	_show_result(Saver.change(path, edit), done)
	saved.emit()
	queue_refresh()


func _on_undone(error : String) -> void:
	_show_result(error, "Undone. The file is back as it was before the last change.")
	saved.emit()
	queue_refresh()


func _show_result(error : String, done : String) -> void:
	_status.text = error if error != "" else done
	_status.modulate = Color(1, 0.55, 0.45) if error != "" else Color.WHITE
	Saver.update_undo_button(_undo)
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
	_new_name.tooltip_text = "The name players see. The new scene's file is named after it, like bakery.tscn."
	_new_name.text_changed.connect(func(_text : String) -> void: _check_new_name())
	box.add_child(_new_name)
	_new_check = Label.new()
	_new_check.tooltip_text = "Make it stays off until the name is free."
	_new_check.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_new_check)
	var from_label := Label.new()
	from_label.text = "Copy everything from"
	box.add_child(from_label)
	_new_from = OptionButton.new()
	_new_from.tooltip_text = "The new building starts as a copy of this one: its sheet, stages, costs and rules."
	_new_from.item_selected.connect(func(_index : int) -> void: _check_new_name())
	box.add_child(_new_from)
	_new_in_menu = CheckBox.new()
	_new_in_menu.text = "Add it to the build menu"
	_new_in_menu.button_pressed = true
	_new_in_menu.tooltip_text = "Put it at the end of the build menu straight away."
	box.add_child(_new_in_menu)
	var hint := Label.new()
	hint.text = "It opens in Building details, so you can give it its own sprite sheet."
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
	_check_new_name()
	_new_dialog.popup_centered(Vector2i(360, 0))
	_new_name.grab_focus()


## What is wrong with the typed name, or "" when a building can be made with it.
func _new_name_problem() -> String:
	var typed := _new_name.text.strip_edges()
	if typed == "" or Files.file_name_for(typed) == ".tscn":
		return "Type a name."
	var file := Files.file_name_for(typed)
	if FileAccess.file_exists(Files.FOLDER.path_join(file)):
		return "%s already exists. Pick another name." % file
	if _new_from.selected < 0:
		return "Pick a building to copy."
	return ""


## Shows under the name box what the typed name makes, or why it cannot, and turns Make it on or off.
func _check_new_name() -> void:
	var problem := _new_name_problem()
	_new_check.text = problem if problem != "" else "Makes %s." % Files.file_name_for(_new_name.text)
	_new_check.modulate = Color(1, 0.55, 0.45) if problem != "" else Color(1, 1, 1, 0.6)
	_new_dialog.get_ok_button().disabled = problem != ""


func _make_new_building() -> void:
	if _new_name_problem() != "":
		return
	var typed := _new_name.text.strip_edges()
	var from : String = _new_from.get_selected_metadata()
	var to := Files.FOLDER.path_join(Files.file_name_for(typed))
	var error := Files.copy_scene(from, to)
	if error != "":
		_show_result(error, "")
		return
	EditorInterface.get_resource_filesystem().update_file(to)
	_picked = to
	# The copy has the name of the building it came from. It gets the typed name, or none when the file
	# name already reads as the typed name.
	var wanted := typed if typed != Facts.name_from_file(to) else ""
	error = Saver.change(to, func(root : Node) -> void: root.set("building_name", wanted))
	_show_result(error, "Made %s from %s. Undo takes it back." % [typed, _new_from.get_item_text(_new_from.selected)])
	# Undo moves the new file to the trash and, when it was added to the build menu, puts Build_Menu.gd back too.
	Saver.forget()
	if _new_in_menu.button_pressed and error == "":
		error = Saver.set_in_menu(to, true)
		if error != "":
			_show_result("Made %s, but did not add it to the build menu: %s" % [typed, error], "")
	Saver.remember_made(to)
	Saver.update_undo_button(_undo)
	saved.emit()
	open_requested.emit(to)
	queue_refresh()

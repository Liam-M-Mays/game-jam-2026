@tool
extends VBoxContainer
## The Resources tab, in Game data in the editor's bottom panel, with three pages:
##
## - Trees, rocks, bushes: one row per scene in Scenes/Resources, to compare how they grow, how hard they
##   are to break and what they leave. New resource... copies one, and Change picture... gives one a new look.
## - Drops: one row per drop scene, like wood and stone.
## - Village rules: the food and growth numbers in village_rules.tres.
##
## Every edit is saved to the file straight away, the line at the top says what was saved, and Undo puts
## the last one back.

const Facts := preload("res://addons/building_table/resource_facts.gd")
const Saver := preload("res://addons/building_table/building_saver.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const PictureDialog := preload("res://addons/building_table/picture_dialog.gd")
const MIN_HEIGHT := 360.0
## How tall a picture in a row is drawn, at most, before the editor's scale.
const PICTURE_HEIGHT := 30.0
## How wide a picture in a row is drawn, at most, before the editor's scale.
const PICTURE_WIDTH := 80.0
## A drop is a few pixels, so it is blown up at most this much, before the editor's scale.
const MAX_ZOOM := 12
const WARNING_COLOR := Color(1, 0.72, 0.4)
const DIM := Color(1, 1, 1, 0.6)
const ERROR_COLOR := Color(1, 0.55, 0.45)

## The number columns of the Trees, rocks, bushes table, in order. A column per drop kind goes after them.
## "field" is the Grower variable that holds the value.
const GROWER_NUMBERS : Array[Dictionary] = [
	{"title": "Count", "property": "target_count", "field": "count", "min": 0, "max": 500, "step": 1,
		"tip": "How many the world grows at the start and tries to keep. The round ground world scales it to its size."},
	{"title": "Regrow %", "property": "respawn_chance", "field": "regrow_chance", "min": 0, "max": 100, "step": 1, "percent": true,
		"tip": "The chance, at each regrow check, that one grows back while some are missing. The fewer are missing, the lower it is."},
	{"title": "Clumping", "property": "cluster_bonus", "field": "clumping", "min": -1, "max": 5, "step": 0.1,
		"tip": "Above 0 they grow next to each other in clumps. Below 0 they spread apart. 0 does not care about neighbours."},
	{"title": "Hits", "property": "wobbles_to_break", "field": "hits", "min": 1, "max": 50, "step": 1,
		"tip": "Hits a meeple needs to break it. A bush takes these hits only when it is cleared away."},
	{"title": "Hit time", "property": "wobble_interval", "field": "seconds_per_hit", "min": 0.05, "max": 10, "step": 0.05,
		"tip": "Seconds between two hits, or two picks of a bush."},
	{"title": "Food cost", "property": "food_cost", "field": "food_cost", "min": 0, "max": 99, "step": 1,
		"tip": "Food the village spends when the meeple is done with it."},
]
## The columns of the Bush table, under it: what only bushes have.
const BUSH_NUMBERS : Array[Dictionary] = [
	{"title": "Pick food", "property": "food_per_harvest", "field": "food_per_pick", "min": 0, "max": 99, "step": 1,
		"tip": "Food each pick gives."},
	{"title": "Regrow time", "property": "regrow_time", "field": "regrow_time", "min": 0.5, "max": 600, "step": 0.5,
		"tip": "Seconds until a picked bush grows back one picture."},
	{"title": "Lives", "property": "empties_to_destroy", "field": "lives", "min": 1, "max": 50, "step": 1,
		"tip": "How many times it can be picked bare before it dies."},
]
const DROP_NUMBERS : Array[Dictionary] = [
	{"title": "Fly min", "property": "launch_distance_min", "field": "fly_min", "min": 0, "max": 500, "step": 1,
		"tip": "The shortest distance it flies when it pops out, in pixels."},
	{"title": "Fly max", "property": "launch_distance_max", "field": "fly_max", "min": 0, "max": 500, "step": 1,
		"tip": "The longest distance it flies when it pops out, in pixels."},
	{"title": "Fly time", "property": "launch_duration", "field": "fly_time", "min": 0.05, "max": 5, "step": 0.05,
		"tip": "Seconds it takes to land."},
]

var _scale := 1.0
var _status : Label
var _open_button : Button
var _new_button : Button
var _picture_button : Button
var _new_dialog : ConfirmationDialog
var _new_name : LineEdit
var _new_from : OptionButton
var _new_in_world : CheckBox
var _new_count : Label
var _new_check : Label
var _picture_dialog : ConfirmationDialog
var _undo : Button
var _pages : TabContainer
var _growers_tree : Tree
var _bushes_tree : Tree
var _drops_tree : Tree
var _growers_problems : VBoxContainer
var _drops_problems : VBoxContainer
var _interval : SpinBox
var _rules_warnings : VBoxContainer
## Each rules box, with a Callable that reads its value from the rules resource.
var _rules_bound : Array = []
var _growers : Array = []
var _drops : Array = []
var _picked := ""
var _refresh_queued := false


func _ready() -> void:
	name = "Resources"
	_scale = EditorInterface.get_editor_scale()
	custom_minimum_size.y = MIN_HEIGHT * _scale
	var bar := HBoxContainer.new()
	add_child(bar)
	_open_button = Button.new()
	_open_button.icon = _icon(&"PackedScene")
	_open_button.pressed.connect(_open_picked)
	bar.add_child(_open_button)
	_new_button = Button.new()
	_new_button.text = "New resource..."
	_new_button.icon = _icon(&"Add")
	_new_button.tooltip_text = "Make a new tree, rock or bush: a copy of one there is, with its own name and file."
	_new_button.pressed.connect(_ask_new_resource)
	bar.add_child(_new_button)
	_picture_button = Button.new()
	_picture_button.text = "Change picture..."
	_picture_button.icon = _icon(&"Texture2D")
	_picture_button.pressed.connect(_ask_picture)
	bar.add_child(_picture_button)
	var refresh_button := Button.new()
	refresh_button.text = "Refresh"
	refresh_button.icon = _icon(&"Reload")
	refresh_button.tooltip_text = "Read every file again. The tab also does this by itself after a change."
	refresh_button.pressed.connect(refresh)
	bar.add_child(refresh_button)
	_undo = Saver.undo_button(func(error : String) -> void:
		_show(error, "Undone: the last change is taken back.")
		queue_refresh())
	bar.add_child(_undo)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.tooltip_text = "What was saved last."
	bar.add_child(_status)

	_pages = TabContainer.new()
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_pages)
	_pages.add_child(_growers_page())
	_pages.add_child(_drops_page())
	_pages.add_child(_rules_page())
	_pages.set_tab_title(0, "Trees, rocks, bushes")
	_pages.set_tab_title(1, "Drops")
	_pages.set_tab_title(2, "Village rules")
	var tab_bar := _pages.get_tab_bar()
	tab_bar.set_tab_tooltip(0, "What the world grows: how many, where, how hard to break and what they leave.")
	tab_bar.set_tab_tooltip(1, "What trees and rocks leave behind: how far it flies and what leaves it.")
	tab_bar.set_tab_tooltip(2, "The village's food and growth numbers, from %s." % Facts.RULES_PATH.get_file())
	_pages.tab_changed.connect(func(_tab : int) -> void: _update_open_button())
	_make_new_dialog()
	_picture_dialog = PictureDialog.new()
	_picture_dialog.picked.connect(func(path : String, edit : Callable) -> void:
		_save_scene(path, "Saved %s: new picture" % Facts.name_of(path), edit))
	add_child(_picture_dialog)
	_update_open_button()

	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			queue_refresh())
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(queue_refresh)
	refresh()


## Reads every file again and updates the tab, on the next frame.
func queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	refresh.call_deferred()


## Reads every file again and updates the tab.
func refresh() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	var read := Facts.read_all()
	_growers = read.growers
	_drops = read.drops
	if not _interval.get_line_edit().has_focus():
		_show_value(_interval, Facts.regrow_interval())
	_fill_growers()
	_fill_drops()
	_update_rules()
	_update_open_button()
	Saver.update_undo_button(_undo)


# --- Trees, rocks, bushes ---


func _growers_page() -> Control:
	var page := _page()
	var top := HBoxContainer.new()
	page.add_child(top)
	var every := Label.new()
	every.text = "Regrow check every"
	top.add_child(every)
	_interval = SpinBox.new()
	_interval.min_value = 0.1
	_interval.max_value = 600
	_interval.step = 0.1
	_interval.suffix = "s"
	_interval.select_all_on_focus = true
	_interval.custom_minimum_size.x = 90 * _scale
	_interval.tooltip_text = "How often the world checks whether to grow back a missing tree, rock or bush. Saved in %s." % Facts.GRID_SCENE.get_file()
	every.tooltip_text = _interval.tooltip_text
	every.mouse_filter = Control.MOUSE_FILTER_PASS
	_interval.value_changed.connect(func(value : float) -> void:
		_save_scene(Facts.GRID_SCENE, "Saved the world: Regrow check every %s s" % str(value), func(root : Node) -> void: root.set("respawn_interval", value)))
	top.add_child(_interval)
	top.add_child(_hint("Click a number to change it. It saves straight away. Hover a title to see what it means."))
	_growers_problems = VBoxContainer.new()
	page.add_child(_growers_problems)
	_growers_tree = _make_tree()
	page.add_child(_growers_tree)
	_bushes_tree = _make_tree()
	page.add_child(_bushes_tree)
	return page.get_parent()


func _fill_growers() -> void:
	var columns : Array[Dictionary] = []
	columns.assign(GROWER_NUMBERS)
	for drop in _drops:
		columns.append({"title": drop.kind.capitalize(), "drop": drop.path, "min": 0, "max": 50, "step": 1,
			"tip": "How many %s drops it leaves when it breaks." % drop.kind})
	var titles : Array[String] = ["Name", "In world"]
	var tips : Array[String] = ["The scene's file name. Double-click a row to open its scene.",
		"Ticked: the world grows it. This is the list in %s." % Facts.GRID_SCENE.get_file()]
	for spec in columns:
		titles.append(spec.title)
		tips.append(spec.tip)
	var root := _start_tree(_growers_tree, titles, tips)
	var bush_titles : Array[String] = ["Bush"]
	var bush_tips : Array[String] = ["Bushes are picked for food, a picture at a time, and grow back."]
	for spec in BUSH_NUMBERS:
		bush_titles.append(spec.title)
		bush_tips.append(spec.tip)
	var bush_root := _start_tree(_bushes_tree, bush_titles, bush_tips)
	for g in _growers:
		var row := _growers_tree.create_item(root)
		_name_cell(row, g.path, g.name, g.texture, g.warnings)
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		row.set_checked(1, g.in_world)
		row.set_editable(1, true)
		row.set_metadata(1, {"world": true})
		row.set_tooltip_text(1, "Tick so the world grows it, untick so it never does.")
		for index in columns.size():
			var spec : Dictionary = columns[index]
			_number_cell(row, 2 + index, spec, g.drops.get(spec.drop, 0) if spec.has("drop") else g.get(spec.field))
		if not g.is_bush:
			continue
		var bush_row := _bushes_tree.create_item(bush_root)
		_name_cell(bush_row, g.path, g.name, g.texture, g.warnings)
		bush_row.set_tooltip_text(0, bush_row.get_tooltip_text(0) + "\nIt has %d pictures, from full to picked bare." % g.pick_pictures)
		for index in BUSH_NUMBERS.size():
			_number_cell(bush_row, 1 + index, BUSH_NUMBERS[index], g.get(BUSH_NUMBERS[index].field))
	_bushes_tree.visible = bush_root.get_child_count() > 0
	_fill_problems(_growers_problems, _growers)
	_fit_height.call_deferred(_growers_tree)
	_fit_height.call_deferred(_bushes_tree)


## Saves the cell at [param column] of [param row], in any table of the tab, after it was changed.
func _cell_changed(row : TreeItem, column : int) -> void:
	var path : String = row.get_metadata(0)
	var spec : Dictionary = row.get_metadata(column)
	if spec.has("world"):
		var on := row.is_checked(column)
		_save_scene(Facts.GRID_SCENE, "%s %s the world." % [row.get_text(0), "added to" if on else "taken out of"],
			func(grid : Node) -> void: _set_in_world(grid, path, on))
		return
	var value : Variant = _value_of(row, column, spec)
	var shown := String.num(row.get_range(column), step_decimals(spec.step)) + ("%" if spec.get("percent", false) else "")
	var done := "Saved %s: %s = %s" % [row.get_text(0), spec.title, shown]
	if spec.has("drop"):
		_save_scene(path, done, func(root : Node) -> void: _set_drop(root, spec.drop, int(value)))
	else:
		_save_scene(path, done, func(root : Node) -> void: root.set(spec.property, value))


static func _set_in_world(grid : Node, path : String, on : bool) -> void:
	var list : Array[PackedScene] = []
	for scene in grid.get("spawnables"):
		if scene != null and scene.resource_path != path:
			list.append(scene)
	if on:
		list.append(load(path))
	grid.set("spawnables", list)


static func _set_drop(root : Node, drop_path : String, count : int) -> void:
	var drops : Dictionary[PackedScene, int] = {}
	for scene in root.get("drops"):
		if scene != null and scene.resource_path != drop_path:
			drops[scene] = root.get("drops")[scene]
	if count > 0:
		drops[load(drop_path) as PackedScene] = count
	root.set("drops", drops)


# --- Drops ---


func _drops_page() -> Control:
	var page := _page()
	page.add_child(_hint("Click a number to change it. The kind is what the game counts it as, so it is set in code."))
	_drops_problems = VBoxContainer.new()
	page.add_child(_drops_problems)
	_drops_tree = _make_tree()
	page.add_child(_drops_tree)
	return page.get_parent()


func _fill_drops() -> void:
	var titles : Array[String] = ["Drop", "Kind", "Left by"]
	var tips : Array[String] = ["The scene's file name. Double-click a row to open its scene.",
		"What the game counts it as, like wood. It must match ResourceDrop.SCENES.",
		"What leaves it when it breaks, and how many."]
	for spec in DROP_NUMBERS:
		titles.append(spec.title)
		tips.append(spec.tip)
	var root := _start_tree(_drops_tree, titles, tips)
	_drops_tree.set_column_custom_minimum_width(2, int(170 * _scale))
	for d in _drops:
		var row := _drops_tree.create_item(root)
		_name_cell(row, d.path, d.name, d.texture, d.warnings)
		row.set_text(1, d.kind)
		row.set_tooltip_text(1, "The game counts it as %s." % d.kind)
		var by := ", ".join(d.dropped_by) if not d.dropped_by.is_empty() else "nothing"
		row.set_text(2, by)
		row.set_tooltip_text(2, "Left by %s. Change it on the Trees, rocks, bushes page." % by)
		for index in DROP_NUMBERS.size():
			_number_cell(row, 3 + index, DROP_NUMBERS[index], d.get(DROP_NUMBERS[index].field))
	_fill_problems(_drops_problems, _drops)
	_fit_height.call_deferred(_drops_tree)


# --- Village rules ---


func _rules_page() -> Control:
	var scroll := ScrollContainer.new()
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	page.add_child(_hint("These numbers are for every village. Click one to change it. It saves straight away."))
	_rules_warnings = VBoxContainer.new()
	page.add_child(_rules_warnings)
	var parts := HFlowContainer.new()
	parts.add_theme_constant_override("h_separation", int(8 * _scale))
	parts.add_theme_constant_override("v_separation", int(8 * _scale))
	page.add_child(parts)

	# Only food can start as a number in stock: wood and stone must lie in the world as drops to be carried.
	var start := _part(parts, "Start of the game")
	var start_food := _rules_spin(start, "Start food", 0, 999, 1, "",
		"How much food a new game starts with. Wood and stone are not here: builders carry them from drops in the world.",
		func(village : Resource) -> float: return float((village.get("start_stock") as Dictionary).get("food", 0)))
	start_food.value_changed.connect(func(value : float) -> void:
		_save_rules("Start food = %d" % int(value), func(village : Resource) -> void: _set_start(village, "food", int(value))))
	var food := _part(parts, "Food")
	_rules_number(food, "Food without a silo", "base_food_cap", 0, 999, 1, "",
		"The food the village can hold before it builds a silo.")
	_rules_number(food, "Food each meeple needs", "food_per_meeple", 0.1, 50, 0.1, "",
		"How much food one meeple needs for a full food bar.")
	var death := _rules_spin(food, "Death chance with no food", 0, 100, 0.1, "%",
		"The chance that a meeple dies each time it works (a hit, a farm harvest, a delivery) while the village has no food.",
		func(village : Resource) -> float: return snappedf(float(village.get("death_chance_per_action")) * 100.0, 0.1))
	death.value_changed.connect(func(value : float) -> void:
		_save_rules("Death chance with no food = %s%%" % str(value), func(village : Resource) -> void: village.set("death_chance_per_action", value / 100.0)))

	var growth := _part(parts, "Food bar and growth")
	_rules_number(growth, "Short of food below", "starve_below", 0, 100, 1, "%",
		"Under this much of the food bar, the bar turns red and warns that food is running out.")
	_rules_number(growth, "New meeples above", "grow_above", 0, 100, 1, "%",
		"Over this much of the food bar, a new meeple can move into a hut with room.")
	_rules_number(growth, "Shortest wait", "grow_min_delay", 0, 600, 0.5, "s",
		"A new meeple moves in after a random wait between the shortest and the longest wait.")
	_rules_number(growth, "Longest wait", "grow_max_delay", 0, 600, 0.5, "s",
		"A new meeple moves in after a random wait between the shortest and the longest wait.")
	return scroll


func _update_rules() -> void:
	var village := Facts.rules()
	if village == null:
		_show("Could not open %s." % Facts.RULES_PATH, "")
		return
	for bound in _rules_bound:
		var spin : SpinBox = bound[0]
		if not spin.get_line_edit().has_focus():
			_show_value(spin, bound[1].call(village))
	for child in _rules_warnings.get_children():
		_rules_warnings.remove_child(child)
		child.queue_free()
	for text in Facts.rules_warnings(village):
		_rules_warnings.add_child(_warning_line(text))


func _rules_number(grid : GridContainer, text : String, property : String, low : float, high : float, step : float, suffix : String, tip : String) -> void:
	var spin := _rules_spin(grid, text, low, high, step, suffix, tip, func(village : Resource) -> float: return float(village.get(property)))
	var whole := step >= 1.0
	spin.value_changed.connect(func(value : float) -> void:
		_save_rules("%s = %s%s" % [text, String.num(value, step_decimals(step)), suffix], func(village : Resource) -> void: village.set(property, int(value) if whole else value)))


func _rules_spin(grid : GridContainer, text : String, low : float, high : float, step : float, suffix : String, tip : String, value_of : Callable) -> SpinBox:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.suffix = suffix
	spin.select_all_on_focus = true
	spin.custom_minimum_size.x = 90 * _scale
	spin.tooltip_text = tip
	grid.add_child(spin)
	_rules_bound.append([spin, value_of])
	return spin


static func _set_start(village : Resource, kind : String, value : int) -> void:
	var stock : Dictionary[String, int] = {}
	stock.assign(village.get("start_stock"))
	if value > 0:
		stock[kind] = value
	else:
		stock.erase(kind)
	village.set("start_stock", stock)


# --- Small builders ---


## A page that scrolls as a whole. Returns the box to add to; the page itself is its parent.
func _page() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", int(6 * _scale))
	scroll.add_child(page)
	return page


## A table whose cells save when they are changed, and whose rows open their scene on a double-click.
func _make_tree() -> Tree:
	var tree := Tree.new()
	tree.hide_root = true
	tree.scroll_vertical_enabled = false
	tree.item_edited.connect(func() -> void: _cell_changed(tree.get_edited(), tree.get_edited_column()))
	tree.item_selected.connect(func() -> void: _pick(tree))
	tree.item_activated.connect(_open_picked)
	tree.column_titles_visible = true
	tree.select_mode = Tree.SELECT_ROW
	tree.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return tree


## Clears [param tree] and gives it these columns. Returns the hidden root to add rows to.
func _start_tree(tree : Tree, titles : Array[String], tips : Array[String]) -> TreeItem:
	tree.clear()
	tree.columns = titles.size()
	for column in titles.size():
		tree.set_column_title(column, titles[column])
		tree.set_column_title_tooltip_text(column, tips[column])
		tree.set_column_expand(column, false)
		var width := 185 if column == 0 else 60
		tree.set_column_custom_minimum_width(column, int(width * _scale))
	return tree.create_item()


## The first cell of a row: the picture and name, in the warning colour when something does not add up.
func _name_cell(row : TreeItem, path : String, text : String, texture : Texture2D, warnings : Array[String]) -> void:
	row.set_metadata(0, path)
	row.set_text(0, text)
	row.set_icon(0, _row_picture(texture))
	row.set_tooltip_text(0, "%s\nDouble-click to open its scene." % path)
	if not warnings.is_empty():
		row.set_custom_color(0, WARNING_COLOR)
		row.set_tooltip_text(0, "%s\n%s" % [row.get_tooltip_text(0), "\n".join(warnings)])
	if path == _picked:
		row.select(0)


func _number_cell(row : TreeItem, column : int, spec : Dictionary, value : float) -> void:
	row.set_cell_mode(column, TreeItem.CELL_MODE_RANGE)
	row.set_range_config(column, spec.min, spec.max, spec.step)
	row.set_range(column, value * 100.0 if spec.get("percent", false) else value)
	row.set_editable(column, true)
	row.set_tooltip_text(column, spec.tip)
	row.set_metadata(column, spec)


## Makes [param tree] as tall as its rows, so the page scrolls instead of the table.
func _fit_height(tree : Tree) -> void:
	var root := tree.get_root()
	if root == null or root.get_child_count() == 0:
		return
	var last := root.get_child(root.get_child_count() - 1)
	tree.custom_minimum_size.y = tree.get_item_area_rect(last).end.y + 12 * _scale


## Lists what does not add up in [param list] (growers or drops), one line each, above its table. The
## names of those rows are in the warning colour too.
func _fill_problems(box : VBoxContainer, list : Array) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	for item in list:
		for text in item.warnings:
			box.add_child(_warning_line("%s: %s" % [item.name, text]))
	box.visible = box.get_child_count() > 0


func _warning_line(text : String) -> Control:
	var row := HBoxContainer.new()
	var icon := TextureRect.new()
	icon.texture = _icon(&"NodeWarning")
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(icon)
	var label := Label.new()
	label.text = text
	label.modulate = WARNING_COLOR
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


## The value of an edited number cell, as the property stores it: a whole number, or a 0 to 1 chance.
static func _value_of(row : TreeItem, column : int, spec : Dictionary) -> Variant:
	var value := row.get_range(column)
	if spec.get("percent", false):
		return value / 100.0
	if float(spec.step) >= 1.0:
		return int(value)
	return value


## Shows [param value] in [param spin] without saving it again.
static func _show_value(spin : SpinBox, value : float) -> void:
	spin.set_value_no_signal(value)
	var text := String.num(spin.value, step_decimals(spin.step))
	spin.get_line_edit().text = text + " " + spin.suffix if spin.suffix != "" else text


func _hint(text : String) -> Label:
	var label := Label.new()
	label.text = text
	label.modulate = DIM
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


## A titled box in [param parent], like the parts of the Building details tab. Returns its two-column grid.
func _part(parent : Control, title : String) -> GridContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.04)
	style.set_corner_radius_all(int(4 * _scale))
	style.set_content_margin_all(8 * _scale)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size.x = 300 * _scale
	parent.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_override("font", EditorInterface.get_editor_theme().get_font(&"bold", &"EditorFonts"))
	heading.add_theme_font_size_override("font_size", int(16 * _scale))
	box.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	return grid


## [param texture] cut to its pixels and blown up by a whole number, so it stays sharp in a row.
func _row_picture(texture : Texture2D) -> Texture2D:
	var image : Image = texture.get_image() if texture != null else null
	if image == null or image.is_empty():
		return _icon(&"NodeWarning")
	if image.is_compressed():
		image.decompress()
	var used := image.get_used_rect()
	if used.has_area():
		image = image.get_region(used)
	var zoom := floori(minf(PICTURE_HEIGHT * _scale / image.get_height(), PICTURE_WIDTH * _scale / image.get_width()))
	zoom = clampi(zoom, 1, int(MAX_ZOOM * _scale))
	image.resize(image.get_width() * zoom, image.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(image)


func _icon(icon_name : StringName) -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon(icon_name, &"EditorIcons")


# --- Picking and opening ---


func _pick(tree : Tree) -> void:
	_picked = tree.get_selected().get_metadata(0)
	for other in [_growers_tree, _bushes_tree, _drops_tree]:
		if other != tree:
			other.deselect_all()
	_update_open_button()


func _update_open_button() -> void:
	var growers_page := _pages.current_tab == 0
	_new_button.visible = growers_page
	_picture_button.visible = growers_page
	var grower := _picked_grower()
	_picture_button.disabled = grower == null
	_picture_button.tooltip_text = "Give %s a new picture, or for a bush a new row of pictures." % grower.name if grower != null else "Pick a tree, rock or bush row first."
	if _pages.current_tab == 2:
		_open_button.text = "Show in Inspector"
		_open_button.icon = _icon(&"Object")
		_open_button.disabled = false
		_open_button.tooltip_text = "Open %s in the Inspector, to see every value it has." % Facts.RULES_PATH.get_file()
		return
	var row := _picked_row()
	_open_button.text = "Open scene"
	_open_button.icon = _icon(&"PackedScene")
	_open_button.disabled = row == null
	_open_button.tooltip_text = "Open the picked row's scene, to move its collision box or change where it grows (its curve). Double-clicking a row does the same." if row != null else "Pick a row first."


func _open_picked() -> void:
	if _pages.current_tab == 2:
		EditorInterface.edit_resource(Facts.rules())
		return
	if _picked_row() != null:
		EditorInterface.open_scene_from_path(_picked_row().get_metadata(0))


## The picked tree, rock or bush when the Trees, rocks, bushes page is showing, or null.
func _picked_grower() -> Facts.Grower:
	if _pages.current_tab != 0 or _picked_row() == null:
		return null
	for g in _growers:
		if g.path == _picked:
			return g
	return null


func _ask_picture() -> void:
	var grower := _picked_grower()
	if grower != null:
		_picture_dialog.open(grower.path, grower.name, grower.is_bush)


## The picked row on the page that is showing, or null.
func _picked_row() -> TreeItem:
	var trees : Array = [_growers_tree, _bushes_tree] if _pages.current_tab == 0 else [_drops_tree]
	for tree : Tree in trees:
		if tree.get_selected() != null:
			return tree.get_selected()
	return null


# --- New resource ---


func _make_new_dialog() -> void:
	_new_dialog = ConfirmationDialog.new()
	_new_dialog.title = "New resource"
	_new_dialog.ok_button_text = "Make it"
	var box := VBoxContainer.new()
	_new_dialog.add_child(box)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "Pine tree"
	_new_name.tooltip_text = "Its name. The new scene's file is named after it, like pine_tree.tscn, beside the others in %s." % Facts.FOLDER.trim_prefix("res://")
	_new_name.text_changed.connect(func(_text : String) -> void: _check_new_name())
	box.add_child(_dialog_label("Name", _new_name.tooltip_text))
	box.add_child(_new_name)
	_new_check = Label.new()
	_new_check.tooltip_text = "Make it stays off until the name is free."
	_new_check.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_new_check)
	_new_from = OptionButton.new()
	_new_from.tooltip_text = "The new one starts as a copy of this one: its picture, numbers, drops, click box and where it grows."
	_new_from.item_selected.connect(func(_index : int) -> void: _check_new_name())
	box.add_child(_dialog_label("Copy everything from", _new_from.tooltip_text))
	box.add_child(_new_from)
	_new_in_world = CheckBox.new()
	_new_in_world.text = "Grow it in the world"
	_new_in_world.tooltip_text = "Ticked: add it to the world's list in %s, so new games grow it. The same as ticking In world." % Facts.GRID_SCENE.get_file()
	_new_in_world.toggled.connect(func(_on : bool) -> void: _check_new_name())
	box.add_child(_new_in_world)
	_new_count = Label.new()
	_new_count.modulate = DIM
	_new_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapping label needs a width, or the window works out its height from one word a line.
	_new_count.custom_minimum_size.x = 340 * _scale
	_new_count.tooltip_text = "Count is how many the world grows. The copy starts with the same Count. Change it in the table after."
	_new_count.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_new_count)
	var hint := Label.new()
	hint.text = "Next you pick its picture, so it does not look like the one it copies."
	hint.modulate = DIM
	box.add_child(hint)
	_new_dialog.confirmed.connect(_make_new_resource)
	_new_dialog.register_text_enter(_new_name)
	add_child(_new_dialog)


func _ask_new_resource() -> void:
	_new_from.clear()
	for g in _growers:
		_new_from.add_item(g.name)
		_new_from.set_item_icon(_new_from.item_count - 1, _row_picture(g.texture))
		_new_from.set_item_metadata(_new_from.item_count - 1, g.path)
		if g.path == _picked:
			_new_from.select(_new_from.item_count - 1)
	_new_name.text = ""
	_new_in_world.set_pressed_no_signal(true)
	_check_new_name()
	_new_dialog.popup_centered(Vector2i(int(360 * _scale), 0))
	_new_name.grab_focus()


## What is wrong with the typed name, or "" when a resource can be made with it.
func _new_name_problem() -> String:
	var typed := _new_name.text.strip_edges()
	if typed == "" or Files.file_name_for(typed) == ".tscn":
		return "Type a name."
	var file := Files.file_name_for(typed)
	for other in DirAccess.get_files_at(Facts.FOLDER):
		# big-tree.tscn and big_tree.tscn would both show as "Big Tree", so that is taken too.
		if other.get_extension() == "tscn" and (other == file or Facts.name_of(other) == Facts.name_of(file)):
			return "%s is already called %s. Pick another name." % [other, Facts.name_of(other)]
	if _new_from.selected < 0:
		return "Pick one to copy."
	return ""


## Shows under the name box what the typed name makes, or why it cannot, and turns Make it on or off.
func _check_new_name() -> void:
	var problem := _new_name_problem()
	var empty := _new_name.text.strip_edges() == ""
	_new_check.text = problem if problem != "" else "Makes %s." % Files.file_name_for(_new_name.text)
	# Nothing typed yet is not a mistake, so it is not in the error colour.
	_new_check.modulate = ERROR_COLOR if problem != "" and not empty else DIM
	_new_dialog.get_ok_button().disabled = problem != ""
	var from := _new_from_grower()
	_new_count.visible = from != null
	if from == null:
		return
	if not _new_in_world.button_pressed:
		_new_count.text = "New games will not grow it. Tick In world in the table later to grow it."
	elif from.count > 0:
		_new_count.text = "New games will grow %d of it, as well as the %d %s. Change its Count after to grow fewer." % [from.count, from.count, from.name]
	else:
		_new_count.text = "Its Count is 0, like %s, so set Count after or it never grows." % from.name


## The tree, rock or bush picked in Copy everything from, or null.
func _new_from_grower() -> Facts.Grower:
	if _new_from.selected < 0:
		return null
	for g in _growers:
		if g.path == _new_from.get_selected_metadata():
			return g
	return null


func _make_new_resource() -> void:
	if _new_name_problem() != "":
		return
	var typed := _new_name.text.strip_edges()
	var from : String = _new_from.get_selected_metadata()
	var to := Facts.FOLDER.path_join(Files.file_name_for(typed))
	var error := Files.copy_scene(from, to)
	if error != "":
		_show(error, "")
		return
	EditorInterface.get_resource_filesystem().update_file(to)
	_picked = to
	var count := _new_from_grower().count if _new_from_grower() != null else 0
	var done := "Made %s from %s. Undo takes it back." % [Facts.name_of(to), _new_from.get_item_text(_new_from.selected)]
	# Undo moves the new file to the trash and, when it was added to the world, puts grid.tscn back too.
	Saver.forget()
	if _new_in_world.button_pressed:
		error = Saver.change(Facts.GRID_SCENE, func(grid : Node) -> void: _set_in_world(grid, to, true))
		if error != "":
			error = "Made %s, but did not add it to the world: %s" % [Facts.name_of(to), error]
		done = "Made %s. New games grow %d of it (Count). Undo takes it back." % [Facts.name_of(to), count]
	Saver.remember_made(to)
	_show(error, done)
	refresh()
	var copied := false
	for g in _growers:
		if g.path == to:
			copied = true
			_picture_dialog.open(g.path, g.name, g.is_bush)
	if not copied:
		_show("Made %s, but could not read it back." % to.get_file(), "")


## A label for a box in the New resource window, with the box's tooltip.
func _dialog_label(text : String, tip : String) -> Label:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


# --- Saving ---


## Changes the scene at [param path] with [param edit], saves it and says [param done] in the status line.
func _save_scene(path : String, done : String, edit : Callable) -> void:
	_show(Saver.change(path, edit), done)
	queue_refresh()


## Changes the village rules with [param edit], saves them and says so in the status line. The editor keeps
## one copy of the rules, so the Inspector shows the change too.
func _save_rules(what : String, edit : Callable) -> void:
	var village := Facts.rules()
	edit.call(village)
	Saver.remember(Facts.RULES_PATH)
	var error := ResourceSaver.save(village, Facts.RULES_PATH)
	village.emit_changed()
	_show("Could not save %s: %s" % [Facts.RULES_PATH.get_file(), error_string(error)] if error != OK else "",
		"Saved village rules: %s" % what)
	queue_refresh()


func _show(error : String, done : String) -> void:
	_status.text = error if error != "" else done
	# The line is cut short when the panel is narrow, so the whole text is in its tooltip.
	_status.tooltip_text = _status.text if _status.text != "" else "What was saved last."
	_status.modulate = ERROR_COLOR if error != "" else Color.WHITE
	Saver.update_undo_button(_undo)
	if error != "":
		push_warning("Resources: " + error)

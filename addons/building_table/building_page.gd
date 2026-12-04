@tool
extends VBoxContainer
## The Building details tab in the editor's bottom panel: one building, with its pictures.
##
## It edits the name and text, the game rules, the sprite sheet, and the cost of each stage under that
## stage's picture. Every edit is saved to the scene straight away, and the line at the top says what was
## saved. Warnings show in the part of the page they are about.

## A change was saved to a building scene or to the build menu.
signal saved

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const Edits := preload("res://addons/building_table/building_edits.gd")
const Saver := preload("res://addons/building_table/building_saver.gd")
const SheetView := preload("res://addons/building_table/sheet_view.gd")
## How tall a stage picture is drawn, before the editor's scale.
const PICTURE_HEIGHT := 110.0
## How tall the whole sheet is drawn, at most, before the editor's scale.
const SHEET_HEIGHT := 150.0
## The width of the name, rules and sheet parts, before the editor's scale.
const SECTION_WIDTH := 330.0
const MIN_HEIGHT := 360.0
const MAX_COST := 999
const WARNING_COLOR := Color(1, 0.72, 0.4)
const DIM := Color(1, 1, 1, 0.6)
const ERROR_COLOR := Color(1, 0.55, 0.45)
const SHARED_COLOR := Color(0.55, 0.75, 1)

var _path := ""
var _facts = null
var _all : Array = []
## Cost kinds picked with "Add a cost", shown on every stage before any stage pays them.
var _added_kinds : Array[String] = []
var _layout := ""
var _refresh_queued := false
var _scale := 1.0
var _picker : OptionButton
var _status : Label
var _scroll : ScrollContainer
var _body : VBoxContainer
## Each control that shows a value, with a Callable that reads that value from the facts.
var _bound : Array = []
## Each warning box, with the topic it shows.
var _warning_boxes : Array = []
var _total_label : Label
## The part of a picture that any stage draws on, so the stage pictures are cut the same way and stay big.
var _crop := Rect2()


func _ready() -> void:
	name = "Building details"
	_scale = EditorInterface.get_editor_scale()
	custom_minimum_size.y = MIN_HEIGHT * _scale
	var bar := HBoxContainer.new()
	add_child(bar)
	var pick_label := Label.new()
	pick_label.text = "Building"
	bar.add_child(pick_label)
	_picker = OptionButton.new()
	_picker.tooltip_text = "Pick the building to edit. Picking a row in the Buildings tab picks it here too."
	_picker.custom_minimum_size.x = 180 * _scale
	_picker.item_selected.connect(func(index : int) -> void: show_building(_picker.get_item_metadata(index)))
	bar.add_child(_picker)
	var open_button := Button.new()
	open_button.text = "Open scene"
	open_button.icon = _icon(&"PackedScene")
	open_button.tooltip_text = "Open this building's scene in the editor, to move its collision box or add nodes."
	open_button.pressed.connect(_open_scene)
	bar.add_child(open_button)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.tooltip_text = "What was saved last."
	bar.add_child(_status)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", int(8 * _scale))
	_scroll.add_child(_body)
	visibility_changed.connect(_on_visibility_changed)
	refresh()


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		queue_refresh()


func _open_scene() -> void:
	if _path != "":
		EditorInterface.open_scene_from_path(_path)


## Shows the building scene at [param path].
func show_building(path : String) -> void:
	if path == _path:
		return
	_path = path
	_added_kinds.clear()
	_layout = ""
	_scroll.scroll_vertical = 0
	_scroll.scroll_horizontal = 0
	queue_refresh()


## Reads the building again on the next frame, and updates the page.
func queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	refresh.call_deferred()


## Reads the building again and updates the page. The page is built anew only when its layout changed,
## so a box being edited keeps its place and focus.
func refresh() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	_all = Facts.read_all()
	_facts = null
	for facts in _all:
		if facts.path == _path:
			_facts = facts
	if _facts == null and not _all.is_empty():
		_facts = _all[0]
		_path = _facts.path
	_fill_picker()
	var layout := _layout_of(_facts)
	if layout != _layout:
		_layout = layout
		_rebuild()
	_update_values()


func _fill_picker() -> void:
	_picker.clear()
	for facts in _all:
		_picker.add_item(facts.name)
		_picker.set_item_metadata(_picker.item_count - 1, facts.path)
		if not facts.warnings.is_empty():
			_picker.set_item_icon(_picker.item_count - 1, _icon(&"NodeWarning"))
		if facts.path == _path:
			_picker.select(_picker.item_count - 1)


## Everything that changes which boxes the page has. A change to anything else only updates values.
func _layout_of(facts) -> String:
	if facts == null:
		return "none"
	return str([facts.path, facts.stages, _kinds(), facts.texture, facts.icon, facts.hframes, facts.vframes,
		facts.region_enabled, facts.reverse_frames, facts.stage_shared, facts.is_storage, facts.holds,
		facts.min_to_start.keys(), facts.meeples_required.size()])


## The cost kinds the stages show: the ones this building uses, and any added with "Add a cost".
func _kinds() -> Array[String]:
	var kinds : Array[String] = []
	for kind in _facts.totals:
		kinds.append(kind)
	for kind in _added_kinds:
		if not kinds.has(kind):
			kinds.append(kind)
	kinds.sort()
	return kinds


func _rebuild() -> void:
	var focused := _focused_id()
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_bound.clear()
	_warning_boxes.clear()
	if _facts == null:
		var empty := Label.new()
		empty.text = "No building scenes in %s." % Files.FOLDER
		_body.add_child(empty)
		return
	_body.add_child(_stages_part())
	var parts := HFlowContainer.new()
	parts.add_theme_constant_override("h_separation", int(8 * _scale))
	parts.add_theme_constant_override("v_separation", int(8 * _scale))
	_body.add_child(parts)
	parts.add_child(_sheet_part())
	parts.add_child(_about_part())
	parts.add_child(_rules_part())
	_restore_focus.call_deferred(focused)


func _update_values() -> void:
	if _facts == null:
		return
	for bound in _bound:
		var control : Control = bound[0]
		var value = bound[1].call()
		if control is SpinBox:
			if not control.get_line_edit().has_focus():
				control.set_value_no_signal(value)
				control.get_line_edit().text = str(value)
		elif control is CheckBox:
			control.set_pressed_no_signal(value)
		elif control is LineEdit or control is TextEdit:
			if not control.has_focus() and control.text != value:
				control.text = value
	for entry in _warning_boxes:
		_fill_warnings(entry[0], entry[1])
	if _total_label != null:
		_total_label.text = "All stages together cost %s." % _cost_text(_facts.totals)


# --- The parts of the page ---


func _about_part() -> Control:
	var box := _part("Name and text", "")
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = _facts.file_name
	name_edit.text = _facts.custom_name
	name_edit.tooltip_text = "The name players see. Leave it empty to use the file name, \"%s\". The file keeps its name, so saves still work." % _facts.file_name
	name_edit.text_submitted.connect(func(_text : String) -> void: name_edit.release_focus())
	name_edit.focus_exited.connect(func() -> void:
		var wanted := name_edit.text.strip_edges()
		if wanted != _facts.custom_name:
			_save("name = \"%s\"" % (wanted if wanted != "" else _facts.file_name), func(root : Node) -> void: root.set("building_name", wanted)))
	_bind(name_edit, "name_edit", func() -> String: return _facts.custom_name)
	_row(box, "Name", name_edit)
	var text_edit := TextEdit.new()
	text_edit.text = _facts.description
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_edit.custom_minimum_size = Vector2(0, 70 * _scale)
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.tooltip_text = "The text in the build menu's tooltip. It is saved when you click somewhere else."
	text_edit.focus_exited.connect(func() -> void:
		if text_edit.text != _facts.description:
			_save("description", func(root : Node) -> void: root.set("description", text_edit.text)))
	_bind(text_edit, "description", func() -> String: return _facts.description)
	_row(box, "Description", text_edit)
	var icon_row := HBoxContainer.new()
	var preview := _picture(_menu_icon(), 48.0)
	preview.tooltip_text = "How the build menu button looks."
	icon_row.add_child(preview)
	var icon_picker := _texture_picker(_facts.icon, "icon_texture", "menu icon")
	icon_picker.tooltip_text = "The picture on the build menu button. Empty uses the finished stage from the sprite sheet."
	icon_row.add_child(icon_picker)
	_row(box, "Menu icon", icon_row)
	return box.get_meta("part")


func _rules_part() -> Control:
	var box := _part("Game rules", Facts.ABOUT_RULES)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	var menu := CheckBox.new()
	menu.text = "In the build menu"
	menu.disabled = _facts.is_town_hall
	menu.tooltip_text = "The Town Hall is placed at the start, so it is never in the menu." if _facts.is_town_hall else "Show it in the game's build menu. New ones go at the end of the list."
	menu.toggled.connect(func(on : bool) -> void:
		_show(Saver.set_in_menu(_path, on), "%s %s the build menu." % [_facts.name, "added to" if on else "taken out of"])
		saved.emit()
		queue_refresh())
	_bind(menu, "menu", func() -> bool: return _facts.in_menu)
	grid.add_child(menu)
	var blueprint := CheckBox.new()
	blueprint.text = "Ghost of next stage"
	blueprint.tooltip_text = "While it is built, show the next stage as a see-through ghost behind it."
	blueprint.toggled.connect(func(on : bool) -> void: _save_property("show_blueprint", on))
	_bind(blueprint, "show_blueprint", func() -> bool: return _facts.show_blueprint)
	grid.add_child(blueprint)
	_number(grid, "Unlocks at Town Hall level", "required_town_hall_level", 1, 10, func() -> int: return _facts.unlock,
		"The Town Hall level the village needs before this can be built.")
	_number(grid, "Workers", "worker_slots", 0, 20, func() -> int: return _facts.workers,
		"How many meeples work here once it is finished.")
	_number(grid, "Width, in cells", "footprint", 1, 4, func() -> int: return _facts.footprint,
		"How many grid cells wide it is.")
	_number(grid, "Depth, in cells", "footprint_depth", 1, 4, func() -> int: return _facts.depth,
		"How many grid cells deep it is.")
	_number(grid, "Drops on the way at once", "max_hauls", 0, 50, func() -> int: return _facts.max_hauls,
		"How many drops may be carried here at the same time while it is built. 0 asks for one stage at a time.")
	for kind in _start_kinds():
		var spin := _spin(0, MAX_COST, func() -> int: return _facts.min_to_start.get(kind, 0), "start_" + kind)
		spin.tooltip_text = "How much %s the village needs in stock before it can be placed." % kind
		spin.value_changed.connect(func(value : float) -> void:
			_save("%s to start = %d" % [kind, int(value)], func(root : Node) -> void: _set_min_to_start(root, kind, int(value))))
		_grid_row(grid, "%s to start" % kind.capitalize(), spin)
	if _facts.is_storage:
		var fill : int = _facts.hframes - _facts.stages
		_number(grid, "Holds", "max_items", 0, MAX_COST, func() -> int: return _facts.max_items,
			"How many drops the pile holds. 0 uses the number of fill pictures in the sheet, now %d." % fill)
	if _facts.is_town_hall:
		for level in range(2, _facts.holds + 1):
			var spin := _spin(0, 999, func() -> int: return _meeples_for(level), "level_%d" % level)
			spin.tooltip_text = "How many meeples the village needs to upgrade the Town Hall to level %d." % level
			spin.value_changed.connect(func(value : float) -> void:
				_save("meeples for level %d = %d" % [level, int(value)], func(root : Node) -> void: _set_meeples(root, level, int(value))))
			_grid_row(grid, "Meeples for level %d" % level, spin)
	return box.get_meta("part")


func _sheet_part() -> Control:
	var box := _part("Sprite sheet", Facts.ABOUT_SHEET)
	box.get_meta("part").custom_minimum_size.x = SECTION_WIDTH * 1.4 * _scale
	var picker := _texture_picker(_facts.texture, "texture", "sprite sheet")
	picker.tooltip_text = "The picture with every stage side by side. Drag a PNG here from the FileSystem, or click to pick one."
	_row(box, "Sheet", picker)
	if _facts.texture != null and _facts.texture.resource_path != "":
		var where := Label.new()
		where.text = _facts.texture.resource_path.get_file()
		where.tooltip_text = _facts.texture.resource_path
		where.modulate = DIM
		where.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(where)
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var view : Control = SheetView.new()
	scroll.add_child(view)
	view.show_facts(_facts, _sheet_zoom())
	scroll.custom_minimum_size.y = view.custom_minimum_size.y + 14 * _scale
	box.add_child(scroll)
	var legend := Label.new()
	legend.text = "Green: build stages. Blue: %s. Dark: not used." % ("fill as the pile fills" if _facts.is_storage else "Town Hall levels" if _facts.is_town_hall else "extra")
	legend.modulate = DIM
	legend.mouse_filter = Control.MOUSE_FILTER_PASS
	legend.tooltip_text = "Hover a picture in the sheet to see what it is."
	box.add_child(legend)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	_number(grid, "Pictures across", "hframes", 1, 256, func() -> int: return _facts.hframes,
		"How many pictures are side by side in the sheet. Each stage, fill or level uses one.")
	var reverse := CheckBox.new()
	reverse.text = "Stages run right to left"
	reverse.tooltip_text = "Stage 1 is the right-most stage picture, and the finished building the left-most."
	reverse.toggled.connect(func(on : bool) -> void: _save_property("reverse_frames", on))
	_bind(reverse, "reverse_frames", func() -> bool: return _facts.reverse_frames)
	grid.add_child(reverse)
	var region := CheckBox.new()
	region.text = "Use part of the sheet"
	region.tooltip_text = "Cut the pictures from one box of the sheet (the yellow box), not from all of it."
	region.toggled.connect(func(on : bool) -> void: _save_property("region_enabled", on))
	_bind(region, "region_enabled", func() -> bool: return _facts.region_enabled)
	grid.add_child(region)
	if _facts.region_enabled:
		var parts := HBoxContainer.new()
		var names := ["x", "y", "width", "height"]
		for index in 4:
			var spin := _spin(0, 8192, func() -> int: return int(_region_value(_facts.region_rect, index)), "region_%d" % index)
			spin.tooltip_text = "The box's %s, in pixels of the sheet." % names[index]
			spin.custom_minimum_size.x = 64 * _scale
			spin.value_changed.connect(func(value : float) -> void:
				_save("region %s = %d" % [names[index], int(value)], _set_region.bind(index, value)))
			var label := Label.new()
			label.text = names[index].left(1).to_upper()
			label.tooltip_text = spin.tooltip_text
			label.mouse_filter = Control.MOUSE_FILTER_PASS
			parts.add_child(label)
			parts.add_child(spin)
		box.add_child(parts)
	return box.get_meta("part")


func _stages_part() -> Control:
	var box := _part("Stages and their cost", Facts.ABOUT_STAGES)
	var line := HBoxContainer.new()
	box.add_child(line)
	var count := Label.new()
	count.text = "1 stage." if _facts.stages == 1 else "%d stages." % _facts.stages
	line.add_child(count)
	_total_label = Label.new()
	_total_label.modulate = DIM
	line.add_child(_total_label)
	var bar := HFlowContainer.new()
	box.add_child(bar)
	var add := Button.new()
	add.text = "Add stage"
	add.icon = _icon(&"Add")
	var spare : int = _facts.hframes * maxi(_facts.vframes, 1) - _facts.stages
	add.disabled = spare < 1
	add.tooltip_text = "Add a stage at the end, costing what the last stage costs. It uses the next picture in the sheet." if spare > 0 else "The sheet has no spare picture. Raise \"Pictures across\" first, or pick a wider sheet."
	if _facts.is_storage or _facts.is_town_hall:
		add.tooltip_text += " It takes the first %s picture." % ("fill" if _facts.is_storage else "Town Hall level")
	add.pressed.connect(func() -> void: _save("added stage %d" % (_facts.stages + 1), func(root : Node) -> void: Edits.add_stage(root)))
	bar.add_child(add)
	var remove := Button.new()
	remove.text = "Remove last stage"
	remove.icon = _icon(&"Remove")
	remove.disabled = _facts.stages <= 1
	remove.tooltip_text = "Take the last stage and its cost away. The building is finished one picture sooner."
	remove.pressed.connect(func() -> void: _save("removed stage %d" % _facts.stages, func(root : Node) -> void: Edits.remove_last_stage(root)))
	bar.add_child(remove)
	var same := Button.new()
	same.text = "Stage 1 cost for all"
	same.icon = _icon(&"Duplicate")
	same.disabled = _facts.stages <= 1
	same.tooltip_text = "Give every stage the cost of stage 1. They share it afterwards, until you change one."
	same.pressed.connect(func() -> void: _save("every stage costs %s" % _cost_text(_facts.stage_costs[0]), func(root : Node) -> void: Edits.same_cost_everywhere(root)))
	bar.add_child(same)
	var add_kind := OptionButton.new()
	add_kind.tooltip_text = "Show another kind of cost on every stage, so you can set it."
	add_kind.add_item("Add a cost...")
	for kind in _addable_kinds():
		add_kind.add_item(kind.capitalize())
		add_kind.set_item_metadata(add_kind.item_count - 1, kind)
	add_kind.disabled = add_kind.item_count == 1
	add_kind.item_selected.connect(func(index : int) -> void:
		if index > 0:
			_added_kinds.append(add_kind.get_item_metadata(index))
			_layout = ""
			queue_refresh())
	bar.add_child(add_kind)
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", int(6 * _scale))
	scroll.add_child(strip)
	_crop = _stage_crop()
	var kinds := _kinds()
	var biggest := 0.0
	for stage in _facts.stages:
		var card := _stage_card(stage, kinds)
		strip.add_child(card)
		biggest = maxf(biggest, card.get_combined_minimum_size().y)
	scroll.custom_minimum_size.y = biggest + 14 * _scale
	return box.get_meta("part")


func _stage_card(stage : int, kinds : Array[String]) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _card_style())
	var card := VBoxContainer.new()
	panel.add_child(card)
	var title := Label.new()
	title.text = "Stage %d" % (stage + 1) if stage < _facts.stages - 1 else "Stage %d, finished" % (stage + 1)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(title)
	var picture := _picture(_stage_picture(stage), PICTURE_HEIGHT)
	picture.tooltip_text = "Picture %d of the sheet." % (_facts.stage_frame(stage) + 1)
	card.add_child(picture)
	for kind in kinds:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = kind.capitalize()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(label)
		var spin := _spin(0, MAX_COST, func() -> int: return _facts.stage_costs[stage].get(kind, 0), "stage_%d_%s" % [stage, kind])
		spin.tooltip_text = "How much %s stage %d needs." % [kind, stage + 1]
		label.tooltip_text = spin.tooltip_text
		spin.value_changed.connect(func(value : float) -> void:
			_save("stage %d %s = %d" % [stage + 1, kind, int(value)], func(root : Node) -> void: Edits.set_stage_cost(root, stage, kind, int(value))))
		row.add_child(spin)
		card.add_child(row)
	if kinds.is_empty():
		var free := Label.new()
		free.text = "Free"
		free.modulate = DIM
		free.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(free)
	if _facts.stage_shared[stage] > 1:
		var shared := Label.new()
		shared.text = "Shares its cost (x%d)" % _facts.stage_shared[stage]
		shared.modulate = SHARED_COLOR
		shared.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		shared.mouse_filter = Control.MOUSE_FILTER_PASS
		shared.tooltip_text = "%d stages use the same cost. Changing this stage gives it its own cost; the others keep theirs." % _facts.stage_shared[stage]
		card.add_child(shared)
	return panel


# --- Small builders ---


## A titled part of the page, with a box for its warnings. Returns the box to add rows to; the part itself
## is its "part" meta.
func _part(title : String, topic : String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _part_style())
	panel.custom_minimum_size.x = SECTION_WIDTH * _scale
	var box := VBoxContainer.new()
	panel.add_child(box)
	box.set_meta("part", panel)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_override("font", EditorInterface.get_editor_theme().get_font(&"bold", &"EditorFonts"))
	heading.add_theme_font_size_override("font_size", int(16 * _scale))
	box.add_child(heading)
	if topic != "":
		var warnings := VBoxContainer.new()
		box.add_child(warnings)
		_warning_boxes.append([warnings, topic])
	return box


func _fill_warnings(box : VBoxContainer, topic : String) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	for text in _facts.warnings_about(topic):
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
		label.custom_minimum_size.x = 200 * _scale
		row.add_child(label)
		box.add_child(row)


func _row(box : VBoxContainer, text : String, control : Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 90 * _scale
	label.tooltip_text = control.tooltip_text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	box.add_child(row)


func _grid_row(grid : GridContainer, text : String, control : Control) -> void:
	var label := Label.new()
	label.text = text
	label.tooltip_text = control.tooltip_text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_child(label)
	grid.add_child(control)


## A number box in [param grid] that saves [param property] when it changes.
func _number(grid : GridContainer, text : String, property : String, low : int, high : int, value_of : Callable, tip : String) -> void:
	var spin := _spin(low, high, value_of, property)
	spin.tooltip_text = tip
	spin.value_changed.connect(func(value : float) -> void: _save_property(property, int(value)))
	_grid_row(grid, text, spin)


func _spin(low : int, high : int, value_of : Callable, id : String) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = 1
	spin.rounded = true
	spin.select_all_on_focus = true
	spin.custom_minimum_size.x = 80 * _scale
	spin.set_value_no_signal(value_of.call())
	_bind(spin, id, value_of)
	return spin


func _bind(control : Control, id : String, value_of : Callable) -> void:
	control.set_meta("edit_id", id)
	_bound.append([control, value_of])


func _texture_picker(current : Texture2D, property : String, what : String) -> EditorResourcePicker:
	var picker := EditorResourcePicker.new()
	picker.base_type = "Texture2D"
	picker.edited_resource = current
	picker.custom_minimum_size.x = 160 * _scale
	picker.resource_changed.connect(func(resource : Resource) -> void:
		var path_text := resource.resource_path.get_file() if resource != null and resource.resource_path != "" else "none"
		_save("%s = %s" % [what, path_text], func(root : Node) -> void: root.set(property, resource)))
	return picker


## A crisp picture, [param height] tall before the editor's scale, with whole-pixel zoom.
func _picture(texture : Texture2D, height : float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var size := texture.get_size() if texture != null else Vector2(16, 16)
	var zoom := maxf(1.0, floorf(height * _scale / maxf(size.y, 1.0)))
	rect.custom_minimum_size = Vector2(maxf(size.x * zoom, 90 * _scale), size.y * zoom)
	return rect


func _stage_picture(stage : int) -> Texture2D:
	if _facts.texture == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = _facts.texture
	var frame : Rect2 = _facts.frame_rect(_facts.stage_frame(stage))
	atlas.region = Rect2(frame.position + _crop.position, _crop.size) if _crop.has_area() else frame
	return atlas


## The smallest box, inside one picture, that holds every pixel of every stage picture. Empty when the sheet
## cannot be read.
func _stage_crop() -> Rect2:
	var image : Image = _facts.texture.get_image() if _facts.texture != null else null
	if image == null or image.is_compressed():
		return Rect2()
	var bounds := Rect2i()
	for stage in _facts.stages:
		var frame := Rect2i(_facts.frame_rect(_facts.stage_frame(stage)))
		frame = frame.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		if not frame.has_area():
			continue
		var used : Rect2i = image.get_region(frame).get_used_rect()
		if used.has_area():
			bounds = used if not bounds.has_area() else bounds.merge(used)
	return Rect2(bounds)


## What the build menu button shows: the icon, or the finished stage.
func _menu_icon() -> Texture2D:
	if _facts.icon != null:
		return _facts.icon
	return _stage_picture(_facts.stages - 1) if _facts.stages > 0 else null


func _sheet_zoom() -> int:
	if _facts.texture == null:
		return 1
	var frame : Vector2 = _facts.frame_rect(0).size
	var by_frame := floorf(PICTURE_HEIGHT * 0.6 * _scale / maxf(frame.y, 1.0))
	var by_sheet := floorf(SHEET_HEIGHT * _scale / maxf(_facts.texture.get_height(), 1.0))
	return int(clampf(minf(by_frame, by_sheet), 1.0, 12.0))


func _part_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.04)
	style.set_corner_radius_all(int(4 * _scale))
	style.set_content_margin_all(8 * _scale)
	return style


func _card_style() -> StyleBoxFlat:
	var style := _part_style()
	style.bg_color = Color(0, 0, 0, 0.18)
	style.set_content_margin_all(6 * _scale)
	return style


func _icon(icon_name : StringName) -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon(icon_name, &"EditorIcons")


# --- Saving ---


func _save_property(property : String, value : Variant) -> void:
	_save("%s = %s" % [property, str(value)], func(root : Node) -> void: root.set(property, value))


## Saves [param edit] to the building's scene and says so in the status line.
func _save(what : String, edit : Callable) -> void:
	if _path == "":
		return
	_show(Saver.change(_path, edit), "Saved %s: %s" % [_path.get_file(), what])
	saved.emit()
	queue_refresh()


func _show(error : String, done : String) -> void:
	_status.text = error if error != "" else done
	_status.modulate = ERROR_COLOR if error != "" else Color.WHITE
	if error != "":
		push_warning("Building details: " + error)


static func _set_min_to_start(root : Node, kind : String, value : int) -> void:
	var needs : Dictionary = (root.get("min_to_start") as Dictionary).duplicate()
	if value > 0:
		needs[kind] = value
	else:
		needs.erase(kind)
	root.set("min_to_start", needs)


static func _set_meeples(root : Node, level : int, value : int) -> void:
	var counts : Array = (root.get("meeples_required") as Array).duplicate()
	while counts.size() < level - 1:
		counts.append(counts.back() if not counts.is_empty() else 0)
	counts[level - 2] = value
	root.set("meeples_required", counts)


func _meeples_for(level : int) -> int:
	var counts : Array[int] = _facts.meeples_required
	return counts[level - 2] if level - 2 < counts.size() else 0


func _start_kinds() -> Array[String]:
	var kinds := _kinds()
	for kind in _facts.min_to_start:
		if not kinds.has(kind):
			kinds.append(kind)
	return kinds


func _addable_kinds() -> Array[String]:
	var kinds : Array[String] = []
	for kind in Facts.carried_kinds() + Facts.kinds_of(_all):
		if not kinds.has(kind) and not _kinds().has(kind):
			kinds.append(kind)
	kinds.sort()
	return kinds


static func _cost_text(costs : Dictionary) -> String:
	if costs.is_empty():
		return "nothing"
	var parts : Array[String] = []
	for kind in costs:
		parts.append("%d %s" % [costs[kind], kind])
	return ", ".join(parts)


static func _set_region(root : Node, index : int, value : float) -> void:
	root.set("region_rect", _with_region_value(root.get("region_rect"), index, value))


static func _region_value(rect : Rect2, index : int) -> float:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y][index]


static func _with_region_value(rect : Rect2, index : int, value : float) -> Rect2:
	match index:
		0: rect.position.x = value
		1: rect.position.y = value
		2: rect.size.x = value
		_: rect.size.y = value
	return rect


# --- Keeping focus when the page is built anew ---


func _focused_id() -> String:
	var node : Node = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	while node != null and node != self:
		if node.has_meta("edit_id"):
			return node.get_meta("edit_id")
		node = node.get_parent()
	return ""


func _restore_focus(id : String) -> void:
	if id == "":
		return
	for bound in _bound:
		var control : Control = bound[0]
		if control.get_meta("edit_id") == id:
			if control is SpinBox:
				control.get_line_edit().grab_focus()
			else:
				control.grab_focus()
			return

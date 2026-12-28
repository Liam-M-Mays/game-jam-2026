@tool
extends VBoxContainer
## The Building details tab, in Game data in the editor's bottom panel: one building, with its pictures.
##
## It edits the name and text, the game rules, the values only this kind of building has, the walk area,
## the sprite sheet, and the cost of each stage under that stage's picture. The stages are on the left, in
## rows that wrap, and the rest on the right. Rows a building does not use are left out, like a road's
## workers and stages. Each side scrolls by itself. Every edit is saved to the scene straight away, the
## line at the top says what was saved, and Undo puts the last one back. Warnings show in the part of the
## page they are about.

## A change was saved to a building scene or to the build menu.
signal saved

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const Edits := preload("res://addons/building_table/building_edits.gd")
const Saver := preload("res://addons/building_table/building_saver.gd")
const SheetView := preload("res://addons/building_table/sheet_view.gd")
const WalkView := preload("res://addons/building_table/walk_view.gd")
## How tall a stage picture is drawn, before the editor's scale.
const PICTURE_HEIGHT := 72.0
## How tall the whole sheet is drawn, at most, before the editor's scale.
const SHEET_HEIGHT := 150.0
## How tall the walk area is drawn, at most, before the editor's scale.
const WALK_HEIGHT := 200.0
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
var _undo : Button
var _confirm : ConfirmationDialog
## What the confirm dialog runs when it is answered with yes.
var _confirmed_action := Callable()
var _body : HBoxContainer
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
	_undo = Saver.undo_button(_on_undone)
	bar.add_child(_undo)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.tooltip_text = "What was saved last."
	bar.add_child(_status)
	_body = HBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", int(8 * _scale))
	add_child(_body)
	_confirm = ConfirmationDialog.new()
	_confirm.title = "Are you sure?"
	_confirm.confirmed.connect(func() -> void: _confirmed_action.call())
	add_child(_confirm)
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
	Saver.update_undo_button(_undo)


func _fill_picker() -> void:
	_picker.clear()
	for facts in _all:
		_picker.add_item(facts.name)
		_picker.set_item_metadata(_picker.item_count - 1, facts.path)
		if not facts.warnings.is_empty():
			_picker.set_item_icon(_picker.item_count - 1, _icon(&"NodeWarning"))
		if facts.path == _path:
			_picker.select(_picker.item_count - 1)


## Everything that changes which boxes the page has, or what its pictures show. A change to anything else
## only updates values.
func _layout_of(facts) -> String:
	if facts == null:
		return "none"
	return str([facts.path, facts.stages, facts.stages_undrawn, _kinds(), facts.texture, facts.icon, facts.hframes, facts.vframes,
		facts.region_enabled, facts.region_rect, facts.tint, facts.reverse_frames, facts.stage_shared, facts.is_storage, facts.holds,
		facts.min_to_start.keys(), facts.meeples_required.size(), facts.unused, _special_layout(facts),
		facts.footprint, facts.depth, facts.offset, facts.centered])


## The names, types and ranges of the special values, which decide their boxes. Their values do not.
static func _special_layout(facts) -> Array:
	var layout := []
	for entry in facts.special:
		layout.append([entry.name, entry.type, entry.hint, entry.hint_string])
	return layout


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
	_total_label = null
	if _facts == null:
		var empty := Label.new()
		empty.text = "No building scenes in %s." % Files.FOLDER
		_body.add_child(empty)
		return
	_column(true).add_child(_picture_part() if _facts.unused.has("frames") else _stages_part())
	var side := _column(false)
	side.add_child(_about_part())
	side.add_child(_rules_part())
	if not _facts.special.is_empty():
		side.add_child(_special_part())
	if not _facts.unused.has("walk_cells"):
		side.add_child(_walk_part())
	side.add_child(_sheet_part())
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
				control.get_line_edit().text = String.num(control.value, step_decimals(control.step))
		elif control is CheckBox:
			control.set_pressed_no_signal(value)
		elif control is LineEdit or control is TextEdit:
			if not control.has_focus() and control.text != value:
				control.text = value
		elif control is OptionButton:
			control.select(control.get_item_index(value))
		elif control is ColorPickerButton:
			control.color = value
		elif control is Label:
			control.text = value
		elif control.has_method("show_value"):
			control.show_value(value)
	for entry in _warning_boxes:
		_fill_warnings(entry[0], entry[1])
	if _total_label != null:
		var cost := _cost_text(_facts.totals)
		_total_label.text = "1 stage. It costs %s." % cost if _facts.stages == 1 else "%d stages. Together they cost %s." % [_facts.stages, cost]


# --- The parts of the page ---


## A column of the page that scrolls up and down by itself. The left one, [param wide], takes the room the
## right one does not need. Returns the box to add parts to.
func _column(wide : bool) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if wide:
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		scroll.custom_minimum_size.x = (SECTION_WIDTH + 16) * _scale
	_body.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", int(8 * _scale))
	scroll.add_child(column)
	return column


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
			_save("Name = %s" % (wanted if wanted != "" else _facts.file_name), func(root : Node) -> void: root.set("building_name", wanted)))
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
			_save("Description", func(root : Node) -> void: root.set("description", text_edit.text)))
	_bind(text_edit, "description", func() -> String: return _facts.description)
	_row(box, "Description", text_edit)
	var icon_row := HBoxContainer.new()
	var preview := _picture(_menu_icon(), 48.0)
	preview.tooltip_text = "How the build menu button looks."
	icon_row.add_child(preview)
	if _facts.unused.has("icon_texture"):
		preview.tooltip_text += " A road's button always shows a piece of its art, in its tint."
	else:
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
	if not _facts.unused.has("show_blueprint"):
		var blueprint := CheckBox.new()
		blueprint.text = "Ghost of next stage"
		blueprint.tooltip_text = "While it is built, show the next stage as a see-through ghost behind it."
		blueprint.toggled.connect(func(on : bool) -> void: _save_check(blueprint.text, "show_blueprint", on))
		_bind(blueprint, "show_blueprint", func() -> bool: return _facts.show_blueprint)
		grid.add_child(blueprint)
	else:
		grid.add_child(Control.new())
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
			_save("%s to start = %d" % [kind.capitalize(), int(value)], func(root : Node) -> void: _set_min_to_start(root, kind, int(value))))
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
				_save("Meeples for level %d = %d" % [level, int(value)], func(root : Node) -> void: _set_meeples(root, level, int(value))))
			_grid_row(grid, "Meeples for level %d" % level, spin)
	return box.get_meta("part")


func _sheet_part() -> Control:
	var box := _part("Sprite sheet", Facts.ABOUT_SHEET)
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
	var undrawn := CheckBox.new()
	undrawn.text = "Stage pictures not drawn yet"
	undrawn.tooltip_text = "While it is built it shows the finished picture, faded, with the number of stages left. Turn it off once the sheet has a picture for every stage."
	undrawn.toggled.connect(func(on : bool) -> void: _save_check(undrawn.text, "stages_undrawn", on))
	_bind(undrawn, "stages_undrawn", func() -> bool: return _facts.stages_undrawn)
	grid.add_child(undrawn)
	var reverse := CheckBox.new()
	reverse.text = "Stages run right to left"
	reverse.tooltip_text = "Stage 1 is the right-most stage picture, and the finished building the left-most."
	reverse.toggled.connect(func(on : bool) -> void: _save_check(reverse.text, "reverse_frames", on))
	_bind(reverse, "reverse_frames", func() -> bool: return _facts.reverse_frames)
	grid.add_child(reverse)
	var region := CheckBox.new()
	region.text = "Use part of the sheet"
	region.tooltip_text = "Cut the pictures from one box of the sheet (the yellow box), not from all of it."
	region.toggled.connect(func(on : bool) -> void: _save_check(region.text, "region_enabled", on))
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
				_save("Box %s = %d" % [names[index], int(value)], _set_region.bind(index, value)))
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
	_total_label = Label.new()
	box.add_child(_total_label)
	var bar := HFlowContainer.new()
	box.add_child(bar)
	var add := Button.new()
	add.text = "Add stage"
	add.icon = _icon(&"Add")
	var spare : int = _facts.hframes * maxi(_facts.vframes, 1) - _facts.stages
	# With no construction pictures, a stage needs no picture of its own.
	add.disabled = spare < 1 and not _facts.stages_undrawn
	add.tooltip_text = "Add a stage at the end, costing what the last stage costs. It uses the next picture in the sheet." if spare > 0 else "The sheet has no spare picture. Raise \"Pictures across\" first, or pick a wider sheet."
	if _facts.stages_undrawn:
		add.tooltip_text = "Add a stage at the end, costing what the last stage costs. Its picture is not drawn yet, so it shows a number."
	elif _facts.is_storage or _facts.is_town_hall:
		add.tooltip_text += " It takes the first %s picture." % ("fill" if _facts.is_storage else "Town Hall level")
	add.pressed.connect(func() -> void: _save("Added stage %d" % (_facts.stages + 1), func(root : Node) -> void: Edits.add_stage(root)))
	bar.add_child(add)
	var remove := Button.new()
	remove.text = "Remove last stage"
	remove.icon = _icon(&"Remove")
	remove.disabled = _facts.stages <= 1
	remove.tooltip_text = "Take the last stage and its cost away. The building is finished one picture sooner. It asks first."
	remove.pressed.connect(func() -> void:
		var last : int = _facts.stages
		_ask("Remove stage %d and its cost (%s)?" % [last, _cost_text(_facts.stage_costs[last - 1])], "Remove it",
			func() -> void: _save("Removed stage %d" % last, func(root : Node) -> void: Edits.remove_last_stage(root))))
	bar.add_child(remove)
	var same := Button.new()
	same.text = "Stage 1 cost for all"
	same.icon = _icon(&"Duplicate")
	same.disabled = _facts.stages <= 1
	same.tooltip_text = "Give every stage the cost of stage 1. They share it afterwards, so changing one changes them all. It asks first."
	same.pressed.connect(func() -> void:
		var cost := _cost_text(_facts.stage_costs[0])
		_ask("Make all %d stages cost what stage 1 costs (%s)? Their own costs are replaced." % [_facts.stages, cost], "Change all",
			func() -> void: _save("Every stage costs %s" % cost, func(root : Node) -> void: Edits.same_cost_everywhere(root))))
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
	var cards := HFlowContainer.new()
	cards.add_theme_constant_override("h_separation", int(6 * _scale))
	cards.add_theme_constant_override("v_separation", int(6 * _scale))
	box.add_child(cards)
	_crop = _stage_crop()
	var kinds := _kinds()
	for stage in _facts.stages:
		cards.add_child(_stage_card(stage, kinds))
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
		var sharing : int = _facts.stage_shared[stage]
		spin.tooltip_text = "How much %s stage %d needs." % [kind, stage + 1]
		if sharing > 1:
			spin.tooltip_text += " %d stages share this cost, so it changes for all of them." % sharing
		label.tooltip_text = spin.tooltip_text
		spin.value_changed.connect(func(value : float) -> void:
			var what := "Stage %d %s = %d" % [stage + 1, kind.capitalize(), int(value)]
			if sharing > 1:
				what += ", and for the %d stages that share its cost" % (sharing - 1)
			_save(what, func(root : Node) -> void: Edits.set_stage_cost(root, stage, kind, int(value))))
		spin.custom_minimum_size.x = 60 * _scale
		row.add_child(spin)
		card.add_child(row)
	if kinds.is_empty():
		var free := Label.new()
		free.text = "Free"
		free.modulate = DIM
		free.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(free)
	if _facts.stage_shared[stage] > 1:
		var shared := Button.new()
		shared.text = "Shared by %d" % _facts.stage_shared[stage]
		shared.icon = _icon(&"Unlinked")
		shared.flat = true
		shared.add_theme_color_override("font_color", SHARED_COLOR)
		shared.tooltip_text = "%d stages use the same cost, so changing it here changes it for all of them. Click to give stage %d its own cost, to change it alone." % [_facts.stage_shared[stage], stage + 1]
		shared.pressed.connect(func() -> void: _save("Stage %d has its own cost" % (stage + 1), func(root : Node) -> void: Edits.own_cost(root, stage)))
		card.add_child(shared)
	return panel


## The values only this kind of building has: the ones its script adds to Building. Numbers, ticks, text,
## choices and colours can be changed here. The rest, like scenes and lists, are shown as they are; Open scene
## changes them in the Inspector.
func _special_part() -> Control:
	var title := "%s values" % _facts.script_name.capitalize() if _facts.script_name != "" else "Special values"
	var box := _part(title, Facts.ABOUT_SPECIAL)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	for index in _facts.special.size():
		var entry : Dictionary = _facts.special[index]
		var control := _special_control(entry, index)
		var tip : String = entry.tip if entry.tip != "" else "The %s value of %s." % [String(entry.name).replace("_", " "), _facts.name]
		control.tooltip_text = tip if control.tooltip_text == "" else tip + " " + control.tooltip_text
		_grid_row(grid, entry.title, control)
	return box.get_meta("part")


## The box that shows and edits special value [param index] of the building, as its type needs.
func _special_control(entry : Dictionary, index : int) -> Control:
	var value_of := func() -> Variant: return _facts.special[index].value if index < _facts.special.size() else null
	var what : String = entry.title
	var property : String = entry.name
	match int(entry.type):
		TYPE_INT, TYPE_FLOAT:
			if entry.type == TYPE_INT and entry.hint == PROPERTY_HINT_ENUM:
				var choice := OptionButton.new()
				for item in _enum_items(entry.hint_string):
					choice.add_item(item[0], item[1])
				choice.select(choice.get_item_index(entry.value))
				choice.item_selected.connect(func(at : int) -> void:
					_save("%s = %s" % [what, choice.get_item_text(at)], func(root : Node) -> void: root.set(property, choice.get_item_id(at))))
				_bind(choice, "special_" + property, value_of)
				return choice
			var spin := _value_spin(entry)
			spin.set_value_no_signal(entry.value)
			_bind(spin, "special_" + property, value_of)
			var whole : bool = entry.type == TYPE_INT
			spin.value_changed.connect(func(value : float) -> void:
				var saved_value : Variant = int(value) if whole else value
				_save("%s = %s" % [what, String.num(value, step_decimals(spin.step))], func(root : Node) -> void: root.set(property, saved_value)))
			return spin
		TYPE_BOOL:
			var check := CheckBox.new()
			check.text = "On"
			check.button_pressed = entry.value
			check.toggled.connect(func(on : bool) -> void: _save_check(what, property, on))
			_bind(check, "special_" + property, value_of)
			return check
		TYPE_STRING, TYPE_STRING_NAME:
			var line := LineEdit.new()
			line.text = str(entry.value)
			line.text_submitted.connect(func(_text : String) -> void: line.release_focus())
			line.focus_exited.connect(func() -> void:
				if line.text != str(value_of.call()):
					var typed := line.text
					_save("%s = %s" % [what, typed], func(root : Node) -> void: root.set(property, typed)))
			_bind(line, "special_" + property, func() -> String: return str(value_of.call()))
			return line
		TYPE_COLOR:
			var picker := ColorPickerButton.new()
			picker.color = entry.value
			picker.custom_minimum_size = Vector2(80, 0) * _scale
			picker.tooltip_text = "Click to pick a colour. It is saved when the picker closes."
			picker.popup_closed.connect(func() -> void:
				if picker.color != value_of.call():
					var picked := picker.color
					_save("%s = #%s" % [what, picked.to_html(false)], func(root : Node) -> void: root.set(property, picked)))
			_bind(picker, "special_" + property, value_of)
			return picker
	var label := Label.new()
	label.text = _value_text(entry.value)
	label.modulate = DIM
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 120 * _scale
	label.tooltip_text = "Change it in the Inspector: Open scene, then pick the root node."
	_bind(label, "special_" + property, func() -> String: return _value_text(value_of.call()))
	return label


## A number box for a special value, with the range and step its @export_range gives, if any.
func _value_spin(entry : Dictionary) -> SpinBox:
	var spin := SpinBox.new()
	spin.select_all_on_focus = true
	spin.custom_minimum_size.x = 80 * _scale
	var whole : bool = entry.type == TYPE_INT
	spin.step = 1.0 if whole else 0.01
	spin.rounded = whole
	spin.min_value = minf(0.0, float(entry.value))
	spin.max_value = 9999.0
	spin.allow_greater = true
	var parts : PackedStringArray = String(entry.hint_string).split(",")
	if entry.hint == PROPERTY_HINT_RANGE and parts.size() >= 2:
		spin.min_value = parts[0].to_float()
		spin.max_value = parts[1].to_float()
		spin.allow_greater = parts.has("or_greater")
		spin.allow_lesser = parts.has("or_less")
		if parts.size() >= 3 and parts[2].is_valid_float():
			spin.step = parts[2].to_float()
	return spin


## The choices of an enum hint like "Small,Big:5", as [text, value] pairs.
static func _enum_items(hint_string : String) -> Array:
	var items := []
	var next := 0
	for part in hint_string.split(","):
		var pieces := part.split(":")
		if pieces.size() > 1:
			next = pieces[1].to_int()
		items.append([pieces[0], next])
		next += 1
	return items


## A special value as short text: a scene or picture by its file, a node by its name, a list by its length.
static func _value_text(value : Variant) -> String:
	if value is Resource:
		return value.resource_path.get_file() if value.resource_path != "" else value.get_class()
	if value is NodePath:
		return "the node %s" % value if not value.is_empty() else "none"
	if value is Array or value is Dictionary:
		if value.is_empty():
			return "none"
		var shown := str(value.slice(0, 3) if value is Array else value.keys().slice(0, 3)).trim_prefix("[").trim_suffix("]")
		return "%d: %s%s" % [value.size(), shown, ", ..." if value.size() > 3 else ""]
	if value is float:
		return String.num(value, 2)
	if value is Color:
		return "#" + value.to_html(false)
	return str(value)


## Paints the fine cells meeples walk around.
func _walk_part() -> Control:
	var box := _part("Walk area", Facts.ABOUT_WALK)
	var hint := Label.new()
	hint.text = "Meeples walk around red cells. Left-click or drag to paint, right-click or drag to clear. A closed ring of red can trap meeples."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 200 * _scale
	hint.modulate = DIM
	hint.mouse_filter = Control.MOUSE_FILTER_PASS
	hint.tooltip_text = "Each grid cell has 2 by 2 fine cells. Each row of cells is 5 pixels right of the row above, so lower rows' fine cells can sit a little off the cell lines. The game finds them the same way."
	box.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var view : Control = WalkView.new()
	view.tooltip_text = "The finished picture over its footprint. Hover a fine cell to see what it does."
	scroll.add_child(view)
	var theme := EditorInterface.get_editor_theme()
	view.show_facts(_facts, Vector2(SECTION_WIDTH - 24, WALK_HEIGHT) * _scale, theme.get_color(&"accent_color", &"Editor"),
		theme.get_color(&"error_color", &"Editor"), theme.get_color(&"font_color", &"Label"))
	view.painted.connect(func(cells : Array[Vector2i]) -> void: _save_walk(cells, "painted"))
	_bind(view, "walk_area", func() -> Array[Vector2i]: return _facts.walk_cells)
	scroll.custom_minimum_size.y = view.custom_minimum_size.y + 14 * _scale
	box.add_child(scroll)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	var clear := Button.new()
	clear.text = "Clear"
	clear.icon = _icon(&"Clear")
	clear.tooltip_text = "Clear every red cell, so meeples walk over the whole building."
	var none : Array[Vector2i] = []
	clear.pressed.connect(func() -> void: _save_walk(none, "cleared"))
	bar.add_child(clear)
	var fill := Button.new()
	fill.text = "Fill footprint"
	fill.icon = _icon(&"Add")
	fill.tooltip_text = "Make every fine cell of the footprint red, so meeples walk around the whole building."
	fill.pressed.connect(func() -> void: _save_walk(WalkView.every_cell(_facts.footprint, _facts.depth), "filled"))
	bar.add_child(fill)
	var count := Label.new()
	count.modulate = DIM
	count.mouse_filter = Control.MOUSE_FILTER_PASS
	count.tooltip_text = "How many fine cells of the footprint are red."
	_bind(count, "walk_count", func() -> String:
		var on := 0
		for cell in _facts.walk_cells:
			if WalkView.on_footprint(cell, _facts.footprint, _facts.depth):
				on += 1
		return "%d of %d red" % [on, 4 * _facts.footprint * _facts.depth])
	bar.add_child(count)
	return box.get_meta("part")


## Saves [param cells] as the walk area, sorted row by row so the scene file stays tidy.
func _save_walk(cells : Array[Vector2i], how : String) -> void:
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a : Vector2i, b : Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	_save("Walk area %s, %d red" % [how, sorted.size()], func(root : Node) -> void: root.set("walk_cells", sorted))


## The picture of a building that has no stages, like a road: it is laid at once and is free.
func _picture_part() -> Control:
	var box := _part("Picture", Facts.ABOUT_STAGES)
	_crop = _stage_crop()
	var picture := _picture(_stage_picture(_facts.stages - 1), PICTURE_HEIGHT)
	picture.tooltip_text = "The part of the sheet it is drawn from."
	box.add_child(picture)
	var note := Label.new()
	note.text = "Laid at once and free, so it has no build stages or costs."
	note.modulate = DIM
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.mouse_filter = Control.MOUSE_FILTER_PASS
	note.tooltip_text = "A %s is laid by dragging over cells in the game." % _facts.script_name.to_lower() if _facts.script_name != "" else "It is laid by dragging over cells in the game."
	box.add_child(note)
	return box.get_meta("part")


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
## A building that does not use [param property] gets no box.
func _number(grid : GridContainer, text : String, property : String, low : int, high : int, value_of : Callable, tip : String) -> void:
	if _facts.unused.has(property):
		return
	var spin := _spin(low, high, value_of, property)
	spin.tooltip_text = tip
	spin.value_changed.connect(func(value : float) -> void:
		_save("%s = %d" % [text, int(value)], func(root : Node) -> void: root.set(property, int(value))))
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
		_save("%s = %s" % [what.capitalize(), path_text], func(root : Node) -> void: root.set(property, resource)))
	return picker


## A crisp picture, [param height] tall before the editor's scale, with whole-pixel zoom. A wide one, like a
## road's, is kept to three times as wide as that.
func _picture(texture : Texture2D, height : float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.modulate = _facts.tint
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var size := texture.get_size() if texture != null else Vector2(16, 16)
	var zoom := maxf(1.0, floorf(minf(height * _scale / maxf(size.y, 1.0), 3.0 * height * _scale / maxf(size.x, 1.0))))
	rect.custom_minimum_size = Vector2(maxf(size.x * zoom, 64 * _scale), size.y * zoom)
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


## What the build menu button shows: the icon, or the finished stage. A road shows a piece of its art, as Road.icon does.
func _menu_icon() -> Texture2D:
	if _facts.is_road and _facts.texture != null:
		var piece := AtlasTexture.new()
		piece.atlas = _facts.texture
		piece.region = Rect2(Road.ICON_REGION)
		return piece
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


## Saves a checkbox, called [param text] on the page, that sets [param property].
func _save_check(text : String, property : String, on : bool) -> void:
	_save("%s %s" % [text, "on" if on else "off"], func(root : Node) -> void: root.set(property, on))


## Saves [param edit] to the building's scene and says so in the status line. [param what] is said the
## way the page shows it, like "Workers = 2".
func _save(what : String, edit : Callable) -> void:
	if _path == "":
		return
	_show(Saver.change(_path, edit), "Saved %s: %s" % [_facts.name if _facts != null else _path.get_file(), what])
	saved.emit()
	queue_refresh()


## Asks [param question] in a small window, and runs [param action] when it is answered [param yes].
func _ask(question : String, yes : String, action : Callable) -> void:
	_confirm.dialog_text = question
	_confirm.ok_button_text = yes
	_confirmed_action = action
	_confirm.popup_centered()


func _on_undone(error : String) -> void:
	_show(error, "Undone. The file is back as it was before the last change.")
	saved.emit()
	queue_refresh()


func _show(error : String, done : String) -> void:
	_status.text = error if error != "" else done
	_status.modulate = ERROR_COLOR if error != "" else Color.WHITE
	Saver.update_undo_button(_undo)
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

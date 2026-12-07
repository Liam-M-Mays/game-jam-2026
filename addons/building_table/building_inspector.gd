@tool
extends EditorInspectorPlugin
## Shows a building's warnings at the top of the Inspector when the root node of a building scene is picked,
## with a button to open it in the Building details tab.

## The button asks to show [param path] in the Building details tab.
signal open_requested(path : String)

const Facts := preload("res://addons/building_table/building_facts.gd")
const Files := preload("res://addons/building_table/building_files.gd")
const WARNING_COLOR := Color(1, 0.72, 0.4)


func _can_handle(object : Object) -> bool:
	var node := object as Node
	return node != null and node == EditorInterface.get_edited_scene_root() \
		and node.scene_file_path.begins_with(Files.FOLDER + "/")


func _parse_begin(object : Object) -> void:
	var node := object as Node
	var path := node.scene_file_path
	var facts = Facts.read(path, node, Files.menu_paths().has(path), Facts.town_hall_levels())
	var scale := EditorInterface.get_editor_scale()
	var box := VBoxContainer.new()
	var theme := EditorInterface.get_editor_theme()
	if facts.warnings.is_empty():
		var fine := Label.new()
		fine.text = "Building: no problems found."
		fine.modulate = Color(1, 1, 1, 0.6)
		box.add_child(fine)
	else:
		var heading := Label.new()
		heading.text = "Building: %d problem%s" % [facts.warnings.size(), "" if facts.warnings.size() == 1 else "s"]
		heading.add_theme_font_override("font", theme.get_font(&"bold", &"EditorFonts"))
		heading.modulate = WARNING_COLOR
		box.add_child(heading)
		for text in facts.warnings:
			var row := HBoxContainer.new()
			var icon := TextureRect.new()
			icon.texture = theme.get_icon(&"NodeWarning", &"EditorIcons")
			icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			row.add_child(icon)
			var label := Label.new()
			label.text = text
			label.modulate = WARNING_COLOR
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.custom_minimum_size.x = 120 * scale
			row.add_child(label)
			box.add_child(row)
	var button := Button.new()
	button.text = "Edit in Building details"
	button.tooltip_text = "Open the Building details tab for %s: its pictures, stage costs and rules." % facts.name
	button.pressed.connect(func() -> void: open_requested.emit(path))
	box.add_child(button)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6 * scale
	box.add_child(gap)
	add_custom_control(box)

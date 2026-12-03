@tool
extends EditorPlugin
## Adds the Buildings tab to the editor's bottom panel. See building_table.gd.

const TABLE := preload("res://addons/building_table/building_table.gd")

var _table : Control


func _enter_tree() -> void:
	_table = TABLE.new()
	add_control_to_bottom_panel(_table, "Buildings")
	scene_saved.connect(_on_scene_saved)


func _exit_tree() -> void:
	remove_control_from_bottom_panel(_table)
	_table.queue_free()


func _on_scene_saved(path : String) -> void:
	if path.begins_with(TABLE.Files.FOLDER):
		_table.queue_refresh()

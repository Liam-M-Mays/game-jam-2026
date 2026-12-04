@tool
extends EditorPlugin
## Adds the Buildings and Building details tabs to the editor's bottom panel, and a building's warnings to
## the Inspector. See building_table.gd, building_page.gd and building_inspector.gd.

const TABLE := preload("res://addons/building_table/building_table.gd")
const PAGE := preload("res://addons/building_table/building_page.gd")
const INSPECTOR := preload("res://addons/building_table/building_inspector.gd")

var _table : Control
var _page : Control
var _inspector : EditorInspectorPlugin


func _enter_tree() -> void:
	_table = TABLE.new()
	add_control_to_bottom_panel(_table, "Buildings")
	_page = PAGE.new()
	add_control_to_bottom_panel(_page, "Building details")
	_inspector = INSPECTOR.new()
	add_inspector_plugin(_inspector)
	_table.picked.connect(_page.show_building)
	_table.open_requested.connect(_open_details)
	_inspector.open_requested.connect(_open_details)
	_table.saved.connect(_page.queue_refresh)
	_page.saved.connect(_table.queue_refresh)
	scene_saved.connect(_on_scene_saved)


func _exit_tree() -> void:
	remove_inspector_plugin(_inspector)
	remove_control_from_bottom_panel(_table)
	remove_control_from_bottom_panel(_page)
	_table.queue_free()
	_page.queue_free()


func _open_details(path : String) -> void:
	_page.show_building(path)
	make_bottom_panel_item_visible(_page)


func _on_scene_saved(path : String) -> void:
	if path.begins_with(TABLE.Files.FOLDER):
		_table.queue_refresh()
		_page.queue_refresh()

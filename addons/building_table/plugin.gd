@tool
extends EditorPlugin
## Adds the Buildings, Building details and Resources tabs to the editor's bottom panel, and a building's
## warnings to the Inspector. See building_table.gd, building_page.gd, resource_table.gd and
## building_inspector.gd.

const TABLE := preload("res://addons/building_table/building_table.gd")
const PAGE := preload("res://addons/building_table/building_page.gd")
const INSPECTOR := preload("res://addons/building_table/building_inspector.gd")
const RESOURCES := preload("res://addons/building_table/resource_table.gd")

var _table : Control
var _page : Control
var _inspector : EditorInspectorPlugin
var _resources : Control


func _enter_tree() -> void:
	_table = TABLE.new()
	add_control_to_bottom_panel(_table, "Buildings")
	_page = PAGE.new()
	add_control_to_bottom_panel(_page, "Building details")
	_resources = RESOURCES.new()
	add_control_to_bottom_panel(_resources, "Resources")
	_inspector = INSPECTOR.new()
	add_inspector_plugin(_inspector)
	_table.picked.connect(_page.show_building)
	_table.open_requested.connect(_open_details)
	_inspector.open_requested.connect(_open_details)
	_table.saved.connect(_page.queue_refresh)
	_page.saved.connect(_table.queue_refresh)
	scene_saved.connect(_on_scene_saved)
	resource_saved.connect(_on_resource_saved)


func _exit_tree() -> void:
	remove_inspector_plugin(_inspector)
	remove_control_from_bottom_panel(_table)
	remove_control_from_bottom_panel(_page)
	remove_control_from_bottom_panel(_resources)
	_table.queue_free()
	_page.queue_free()
	_resources.queue_free()


func _open_details(path : String) -> void:
	_page.show_building(path)
	make_bottom_panel_item_visible(_page)


func _on_scene_saved(path : String) -> void:
	if path.begins_with(TABLE.Files.FOLDER):
		_table.queue_refresh()
		_page.queue_refresh()
	if path.begins_with(RESOURCES.Facts.FOLDER) or path == RESOURCES.Facts.GRID_SCENE:
		_resources.queue_refresh()


func _on_resource_saved(resource : Resource) -> void:
	if resource.resource_path == RESOURCES.Facts.RULES_PATH:
		_resources.queue_refresh()

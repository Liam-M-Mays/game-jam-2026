@tool
extends EditorPlugin
## Adds one Game data tab to the editor's bottom panel, with three pages in it: Buildings, Building details
## and Resources. Also shows a building's warnings in the Inspector. See building_table.gd, building_page.gd,
## resource_table.gd and building_inspector.gd.

const TABLE := preload("res://addons/building_table/building_table.gd")
const PAGE := preload("res://addons/building_table/building_page.gd")
const INSPECTOR := preload("res://addons/building_table/building_inspector.gd")
const RESOURCES := preload("res://addons/building_table/resource_table.gd")

## The name of the one tab in the bottom panel.
const DOCK_NAME := "Game data"

var _dock : TabContainer
var _table : Control
var _page : Control
var _inspector : EditorInspectorPlugin
var _resources : Control


func _enter_tree() -> void:
	_dock = TabContainer.new()
	_dock.name = DOCK_NAME
	_table = TABLE.new()
	_table.name = "Buildings"
	_dock.add_child(_table)
	_page = PAGE.new()
	_page.name = "Building details"
	_dock.add_child(_page)
	_resources = RESOURCES.new()
	_resources.name = "Resources"
	_dock.add_child(_resources)
	var tabs := _dock.get_tab_bar()
	tabs.set_tab_tooltip(0, "Every building in one table, to compare and change their numbers.")
	tabs.set_tab_tooltip(1, "One building: its stage pictures and costs, sprite sheet, name, rules, special values and walk area.")
	tabs.set_tab_tooltip(2, "Trees, rocks, bushes, drops and the village's food rules.")
	add_control_to_bottom_panel(_dock, DOCK_NAME)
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
	remove_control_from_bottom_panel(_dock)
	_dock.queue_free()


func _open_details(path : String) -> void:
	_page.show_building(path)
	make_bottom_panel_item_visible(_dock)
	_dock.current_tab = _page.get_index()


func _on_scene_saved(path : String) -> void:
	if path.begins_with(TABLE.Files.FOLDER):
		_table.queue_refresh()
		_page.queue_refresh()
	if path.begins_with(RESOURCES.Facts.FOLDER) or path == RESOURCES.Facts.GRID_SCENE:
		_resources.queue_refresh()


func _on_resource_saved(resource : Resource) -> void:
	if resource.resource_path == RESOURCES.Facts.RULES_PATH:
		_resources.queue_refresh()

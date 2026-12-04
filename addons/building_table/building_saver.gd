@tool
extends RefCounted
## Saves a change to a scene (a building, a tree or a drop), or to the build menu, from the editor.

const Files := preload("res://addons/building_table/building_files.gd")


## Opens the scene at [param path], runs [param edit] on its root node and saves it. Returns an error message,
## or "". A scene open in the editor is reloaded, so the editor's copy does not save over the change later.
## One with unsaved changes is left alone.
static func change(path : String, edit : Callable) -> String:
	if EditorInterface.get_unsaved_scenes().has(path):
		return "%s has unsaved changes in the editor. Save it first, then edit it here." % path.get_file()
	var scene := load(path) as PackedScene
	if scene == null:
		return "Could not open %s." % path.get_file()
	var root := scene.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	edit.call(root)
	var error := scene.pack(root)
	root.free()
	if error == OK:
		error = ResourceSaver.save(scene, path)
	if error != OK:
		return "Could not save %s: %s" % [path.get_file(), error_string(error)]
	if EditorInterface.get_open_scenes().has(path):
		EditorInterface.reload_scene_from_path(path)
	return ""


## Puts a scene in the build menu or takes it out. Build_Menu.gd open in the Script editor is left alone,
## because its unsaved text there could save over the change, or lose its own. Returns an error message, or "".
static func set_in_menu(path : String, on : bool) -> String:
	for script in EditorInterface.get_script_editor().get_open_scripts():
		if script.resource_path == Files.MENU_SCRIPT:
			return "Close %s in the Script editor first." % Files.MENU_SCRIPT.get_file()
	var error := Files.set_in_menu(path, on)
	EditorInterface.get_resource_filesystem().update_file(Files.MENU_SCRIPT)
	return error

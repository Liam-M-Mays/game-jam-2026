@tool
extends RefCounted
## Saves a change to a scene (a building, a tree or a drop), or to the build menu, from the editor.
##
## It keeps the text one file had before the last change, so every tab's Undo button can put it back. When the
## last change also made a new file, Undo moves that file to the trash.

const Files := preload("res://addons/building_table/building_files.gd")

## The file the last change was saved to, or "" when there is nothing to undo.
static var _undo_path := ""
## The text that file had before the last change.
static var _undo_text := ""
## A file the last change made, which Undo moves to the trash, or "".
static var _undo_made := ""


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
		remember(path)
		error = ResourceSaver.save(scene, path)
	if error != OK:
		return "Could not save %s: %s" % [path.get_file(), error_string(error)]
	if EditorInterface.get_open_scenes().has(path):
		EditorInterface.reload_scene_from_path(path)
	return ""


## Puts a scene in the build menu or takes it out. Build_Menu.gd open in the Script editor is left alone,
## because its unsaved text there could save over the change, or lose its own. Returns an error message, or "".
static func set_in_menu(path : String, on : bool) -> String:
	if _menu_script_open():
		return "Close %s in the Script editor first." % Files.MENU_SCRIPT.get_file()
	remember(Files.MENU_SCRIPT)
	var error := Files.set_in_menu(path, on)
	EditorInterface.get_resource_filesystem().update_file(Files.MENU_SCRIPT)
	return error


## Keeps the text [param path] has now, so Undo can put it back. Call it just before saving that file.
static func remember(path : String) -> void:
	_undo_path = path
	_undo_text = FileAccess.get_file_as_string(path)
	_undo_made = ""


## Makes the last change one that also made the new file [param path], so Undo moves that file to the trash
## after it puts back the file it remembers, if any. Call it after the change is saved.
static func remember_made(path : String) -> void:
	_undo_made = path


## Forgets the last change, so Undo has nothing to put back.
static func forget() -> void:
	_undo_path = ""
	_undo_text = ""
	_undo_made = ""


## True when there is a change to undo.
static func can_undo() -> bool:
	return _undo_path != "" or _undo_made != ""


## What Undo would do, for its tooltip.
static func undo_tip() -> String:
	if _undo_made != "":
		var also := " and put %s back as it was" % _undo_path.get_file() if _undo_path != "" else ""
		return "Move %s to the trash%s. Works once." % [_undo_made.get_file(), also]
	if _undo_path == "":
		return "Nothing to undo yet. Undo puts back the last change any of these tabs saved."
	return "Put %s back as it was before the last change. Works once." % _undo_path.get_file()


## Puts the file of the last change back as it was before it, and reloads it in the editor. A file the last
## change made goes to the trash. Returns an error message, or "".
static func undo() -> String:
	var path := _undo_path
	var made := _undo_made
	if path == "" and made == "":
		return "Nothing to undo."
	if path != "" and EditorInterface.get_unsaved_scenes().has(path):
		return "%s has unsaved changes in the editor. Save it first, then undo." % path.get_file()
	if path == Files.MENU_SCRIPT and _menu_script_open():
		return "Close %s in the Script editor first." % path.get_file()
	if made != "" and EditorInterface.get_open_scenes().has(made):
		return "Close %s in the editor first, then undo." % made.get_file()
	if path != "":
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return "Could not write %s: %s" % [path.get_file(), error_string(FileAccess.get_open_error())]
		file.store_string(_undo_text)
		file.close()
	forget()
	if path != "":
		if path.get_extension() != "gd":
			var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
			if reloaded != null:
				reloaded.emit_changed()
		EditorInterface.get_resource_filesystem().update_file(path)
		if EditorInterface.get_open_scenes().has(path):
			EditorInterface.reload_scene_from_path(path)
	if made != "":
		var error := OS.move_to_trash(ProjectSettings.globalize_path(made))
		EditorInterface.get_resource_filesystem().update_file(made)
		if error != OK:
			return "Could not move %s to the trash: %s" % [made.get_file(), error_string(error)]
	return ""


## A button for a tab's top bar that runs [method undo]. [param done] is called with undo's error message,
## or "", after it ran.
static func undo_button(done : Callable) -> Button:
	var button := Button.new()
	button.text = "Undo"
	var theme := EditorInterface.get_editor_theme()
	button.icon = theme.get_icon(&"UndoRedo" if theme.has_icon(&"UndoRedo", &"EditorIcons") else &"Reload", &"EditorIcons")
	button.pressed.connect(func() -> void: done.call(undo()))
	update_undo_button(button)
	return button


## Turns [param button] on when there is a change to undo, and sets its tooltip.
static func update_undo_button(button : Button) -> void:
	button.disabled = not can_undo()
	button.tooltip_text = undo_tip()


static func _menu_script_open() -> bool:
	for script in EditorInterface.get_script_editor().get_open_scripts():
		if script.resource_path == Files.MENU_SCRIPT:
			return true
	return false

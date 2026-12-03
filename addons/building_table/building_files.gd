@tool
extends RefCounted
## The files behind the building table: the building scenes, and the list of buildings in the build menu.
##
## The build menu's list is the BUILDINGS array at the top of Build_Menu.gd, one preload per line.
## Adding or taking out a building edits those lines, so the menu keeps its order and its hotkeys.

const FOLDER := "res://assets/Scenes/Buildings"
const MENU_SCRIPT := "res://Build_Menu.gd"
const MENU_START := "const BUILDINGS: Array[PackedScene] = ["
const MENU_END := "]"


## Every building scene in the buildings folder, sorted by file name.
static func scene_paths() -> Array[String]:
	var paths : Array[String] = []
	for file in DirAccess.get_files_at(FOLDER):
		if file.get_extension() == "tscn":
			paths.append(FOLDER.path_join(file))
	paths.sort()
	return paths


## The scenes in the build menu, in menu order.
static func menu_paths() -> Array[String]:
	var paths : Array[String] = []
	var lines := _menu_lines()
	var block := _menu_block(lines)
	for index in range(block.x + 1, block.y):
		var found := _preload_path(lines[index])
		if found != "":
			paths.append(found)
	return paths


## Puts [param scene_path] in the build menu, at the end, or takes it out. Returns an error message, or "".
static func set_in_menu(scene_path : String, on : bool) -> String:
	var lines := _menu_lines()
	var block := _menu_block(lines)
	if block.x < 0 or block.y < 0:
		return "Could not find the BUILDINGS list in %s." % MENU_SCRIPT
	var at := -1
	for index in range(block.x + 1, block.y):
		if _preload_path(lines[index]) == scene_path:
			at = index
	if on and at < 0:
		var last := block.y - 1
		if last > block.x and lines[last].strip_edges().begins_with("preload(") and not lines[last].strip_edges().ends_with(","):
			lines[last] += ","
		lines.insert(block.y, '\tpreload("%s"),' % scene_path)
	elif not on and at >= 0:
		lines.remove_at(at)
	else:
		return ""
	return _write(MENU_SCRIPT, "\n".join(lines))


## A file name for a building called [param building_name], like "stone_hut.tscn".
static func file_name_for(building_name : String) -> String:
	return building_name.strip_edges().to_snake_case().validate_filename() + ".tscn"


## Copies the scene at [param from] to [param to] with a new uid and a root node named after the new file.
## Returns an error message, or "".
static func copy_scene(from : String, to : String) -> String:
	if FileAccess.file_exists(to):
		return "%s already exists." % to.get_file()
	var text := FileAccess.get_file_as_string(from)
	if text == "":
		return "Could not read %s." % from.get_file()
	var lines := text.split("\n")
	var uid_start := lines[0].find(' uid="')
	if uid_start >= 0:
		var uid_end := lines[0].find('"', uid_start + 6)
		var uid := ResourceUID.id_to_text(ResourceUID.create_id())
		lines[0] = lines[0].substr(0, uid_start) + ' uid="%s"' % uid + lines[0].substr(uid_end + 1)
	for index in lines.size():
		if lines[index].begins_with("[node ") and not lines[index].contains(" parent="):
			var name_start := lines[index].find('name="') + 6
			var name_end := lines[index].find('"', name_start)
			lines[index] = lines[index].substr(0, name_start) + to.get_file().get_basename() + lines[index].substr(name_end)
			break
	return _write(to, "\n".join(lines))


static func _menu_lines() -> PackedStringArray:
	return FileAccess.get_file_as_string(MENU_SCRIPT).split("\n")


## The line numbers of the list's opening and closing lines, or -1.
static func _menu_block(lines : PackedStringArray) -> Vector2i:
	var start := lines.find(MENU_START)
	if start < 0:
		return Vector2i(-1, -1)
	for index in range(start + 1, lines.size()):
		if lines[index].strip_edges() == MENU_END:
			return Vector2i(start, index)
	return Vector2i(start, -1)


## The path in a line like [code]preload("res://..."),[/code], or "" for any other line, a comment too.
static func _preload_path(line : String) -> String:
	line = line.strip_edges()
	if not line.begins_with('preload("'):
		return ""
	var start := 9
	return line.substr(start, line.find('"', start) - start)


static func _write(file_path : String, text : String) -> String:
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		return "Could not write %s: %s" % [file_path.get_file(), error_string(FileAccess.get_open_error())]
	file.store_string(text)
	return ""

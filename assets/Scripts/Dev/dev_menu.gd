extends Node2D
class_name DevMenu
## The dev menu, in debug builds only. An exported game frees it at once, with every tool in it.
##
## The ` key (left of 1) opens the menu, a panel of tabs: one tab per tool in TOOLS. / opens the dev console,
## where every tool adds its commands. A hint at the top right says so, so nobody has to remember the keys.
## The menus hide while the game is paused, so they never cover the pause menu.
##
## What a tool did goes into the console. While the console is closed, it also shows for a few seconds in the
## status line at the bottom, in red for an error, so no press looks like it did nothing.
##
## Mouse clicks over the world go to the tools first, in `_input`, before the game sees them. A tool that keeps
## a click from the game (see DevTool.world_input) stops it there: no building is placed or picked, no tree clicked.
##
## It sits under Grid in grid.tscn, so the tools under it draw in Grid's space over everything on the grid.

## The tools, one tab each, in tab order. To add a tool, make a scene whose root extends DevTool and add it here.
const TOOLS : Array[PackedScene] = [
	preload("res://assets/Scenes/Dev/path_tools.tscn"),
	preload("res://assets/Scenes/Dev/time_tools.tscn"),
	preload("res://assets/Scenes/Dev/cheat_tools.tscn"),
	preload("res://assets/Scenes/Dev/spawn_tools.tscn"),
	preload("res://assets/Scenes/Dev/job_tools.tscn"),
	preload("res://assets/Scenes/Dev/inspect_tools.tscn"),
	preload("res://assets/Scenes/Dev/perf_tools.tscn"),
	preload("res://assets/Scenes/Dev/save_tools.tscn"),
	preload("res://assets/Scenes/Dev/scenario_tools.tscn"),
]
## The key left of 1: ` on most keyboards, § on a European Mac. Not F3: on a Mac that key shows Mission Control.
const MENU_KEYS : Array[Key] = [KEY_QUOTELEFT, KEY_SECTION]
const CONSOLE_KEY := KEY_SLASH
## How long what a tool did stays in the status line, in seconds of real time.
const SAY_SECONDS := 5.0
const STATUS_COLOR := Color("ffe08a")

## Everything the menu shows. Hidden while the game is paused.
@export var ui : CanvasLayer
@export var panel : Control
@export var tabs : TabContainer
@export var console : DevConsole
@export var console_button : Button
@export var close_button : Button
## A line at the bottom of the screen that tells what a click in the world does now.
@export var status_box : Control
@export var status_label : Label
## The column at the top left that holds the tools' readouts (see DevTool.readout).
@export var readouts : Container

var grid : Grid
var tools : Array[DevTool] = []
## The tool that holds the mouse: its clicks go to it first. Esc or a right click lets go.
var _mouse_tool : DevTool = null
var _eat_right_release := false
## What a click in the world does now, for the status line, and what a tool just did with when it goes, in msec.
var _tool_status := ""
var _said := ""
var _said_until := 0

func _ready() -> void:
	if not OS.is_debug_build():
		hide()
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		queue_free()
		return
	grid = get_parent() as Grid
	panel.hide()
	status_box.hide()
	console_button.pressed.connect(open_console)
	close_button.pressed.connect(panel.hide)
	for scene in TOOLS:
		_add_tool(scene.instantiate() as DevTool)
	console.add_command("menu", "menu [on/off]", "Opens or closes the dev menu. The key left of 1 does too.", _menu_command)
	for tool in tools:
		tool.add_commands(console)

func _add_tool(tool : DevTool) -> void:
	tool.menu = self
	tool.grid = grid
	add_child(tool)
	tools.append(tool)
	var page := tool.page
	page.get_parent().remove_child(page)
	page.name = tool.title
	tabs.add_child(page)
	if tool.readout != null:
		tool.readout.get_parent().remove_child(tool.readout)
		readouts.add_child(tool.readout)

func _process(_delta : float) -> void:
	# The dev menu runs while the game is paused only to hide its menus then.
	ui.visible = not get_tree().paused
	if _said_until != 0 and Time.get_ticks_msec() >= _said_until:
		_said_until = 0
		_show_status()

## Opens the console and gives it the keyboard.
func open_console() -> void:
	console.open()

## The tool made from `script`, like `find_tool(InspectTools)`. Null when there is none.
func find_tool(script : Script) -> DevTool:
	for tool in tools:
		if tool.get_script() == script:
			return tool
	return null

## Moves the camera so `at`, in Grid's space, is in the middle of the screen.
func look_at_spot(at : Vector2) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera != null:
		camera.global_position = get_global_transform() * at

## Shows the dev menu at the tab of `tool`.
func show_tab(tool : DevTool) -> void:
	panel.show()
	tabs.current_tab = tools.find(tool)

## Gives `tool` the mouse: its clicks over the world come to it first, and Esc or a right click lets go.
## `status` says what a click does now, at the bottom of the screen.
func take_mouse(tool : DevTool, status : String) -> void:
	if _mouse_tool != null and _mouse_tool != tool:
		_mouse_tool.let_go_of_mouse()
	_mouse_tool = tool
	set_status(status)

## `tool` no longer holds the mouse.
func release_mouse(tool : DevTool) -> void:
	if _mouse_tool == tool:
		_mouse_tool = null
		set_status("")

## Shows `text` at the bottom of the screen, or hides the line when it is empty.
func set_status(text : String) -> void:
	_tool_status = text
	_show_status()

## Tells what a tool did: a line in the console, to read back later, and while the console is closed, the status
## line for a few seconds. Text that starts with DevConsole.ERROR shows in red.
func say(text : String) -> void:
	if text.is_empty():
		return
	var error := text.begins_with(DevConsole.ERROR)
	console.say(text, DevConsole.ERROR_COLOR if error else Color.WHITE)
	if console.is_open():
		return
	_said = text
	_said_until = Time.get_ticks_msec() + roundi(SAY_SECONDS * 1000.0)
	_show_status()

## The status line shows what a tool just did, for a few seconds, then again what a click in the world does.
func _show_status() -> void:
	var saying := _said_until != 0
	var text := _said if saying else _tool_status
	status_label.text = text
	var error := saying and text.begins_with(DevConsole.ERROR)
	status_label.add_theme_color_override("font_color", DevConsole.ERROR_COLOR if error else STATUS_COLOR)
	status_box.visible = not text.is_empty()

func _input(event : InputEvent) -> void:
	if get_tree().paused:
		return
	# Esc closes the console, also when a click left its line without the keyboard.
	if console.is_open() and event.is_action_pressed("ui_cancel"):
		console.close()
		get_viewport().set_input_as_handled()
		return
	if _mouse_tool != null and event.is_action_pressed("ui_cancel"):
		_let_go()
		get_viewport().set_input_as_handled()
		return
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var button := mouse as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_RIGHT and not button.pressed and _eat_right_release:
		_eat_right_release = false
		get_viewport().set_input_as_handled()
		return
	# A click on a menu or the HUD is theirs.
	if get_viewport().gui_get_hovered_control() != null:
		return
	if _mouse_tool != null and button != null and button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		_let_go()
		_eat_right_release = true
		get_viewport().set_input_as_handled()
		return
	var at := get_global_transform_with_canvas().affine_inverse() * mouse.position
	if _mouse_tool != null:
		if _mouse_tool.world_input(event, at):
			_keep_from_game()
		return
	for tool in tools:
		if tool.world_input(event, at):
			_keep_from_game()
			return

## Stops a click a tool took from reaching the game. A click on the world also ends typing in a box of the menu,
## as InputMode would have done had it seen the click.
func _keep_from_game() -> void:
	get_viewport().gui_release_focus()
	get_viewport().set_input_as_handled()

func _unhandled_input(event : InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or get_tree().paused:
		return
	if key.physical_keycode in MENU_KEYS:
		panel.visible = not panel.visible
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == CONSOLE_KEY:
		open_console()
		get_viewport().set_input_as_handled()

func _let_go() -> void:
	var tool := _mouse_tool
	release_mouse(tool)
	tool.let_go_of_mouse()

func _menu_command(args : PackedStringArray) -> String:
	var on : Variant = DevTool.parse_switch(args, panel.visible)
	if on == null:
		return DevConsole.ERROR + "say on or off, or nothing to flip it."
	panel.visible = on
	return "Dev menu: %s" % ("open" if on else "closed")

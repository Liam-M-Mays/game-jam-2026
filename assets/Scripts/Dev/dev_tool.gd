extends Node2D
class_name DevTool
## One tab of the dev menu, in debug builds only. Make a scene whose root has a script that extends this,
## give it a `page` (the tab's controls) and a `title`, and add the scene to DevMenu.TOOLS. DevMenu moves
## the page into its tabs and asks the tool for its console commands.
##
## A tool sits under DevMenu, which sits under Grid, so `_draw` draws in Grid's space over the world.

## The tab's name.
@export var title := ""
## The tab's controls. DevMenu moves them into its tabs.
@export var page : Control
## Optional: a panel that stays on screen while the menu is closed, like the Perf overlay. DevMenu moves it into
## the column of readouts at the top left, under the HUD, so readouts of different tools never cover each other.
@export var readout : Control

## Set before the tool enters the tree.
var menu : DevMenu
var grid : Grid

## Adds this tool's commands to `console`. DevMenu calls it once, after the tool is ready.
func add_commands(_console : DevConsole) -> void:
	pass

## A mouse event over the world, not over a menu. `at` is the mouse in Grid's space. Return true to keep
## the event from the game: no building is placed or picked, and no tree is clicked.
func world_input(_event : InputEvent, _at : Vector2) -> bool:
	return false

## Esc or a right click while this tool holds the mouse (see DevMenu.take_mouse). Stop what it was doing.
func let_go_of_mouse() -> void:
	pass

## A console command that turns `box` on or off, or flips it when nothing follows the command's name.
## Bind the box: `switch_command.bind(box)`.
func switch_command(args : PackedStringArray, box : BaseButton) -> String:
	var on : Variant = parse_switch(args, box.button_pressed)
	if on == null:
		return DevConsole.ERROR + "say on or off, or nothing to flip it."
	box.button_pressed = on
	return "%s: %s" % [(box as Button).text if box is Button else box.name, "on" if on else "off"]

## Turns `on` into true or false from a console argument: on, off, yes, no, 1, 0, true, false. With no argument it
## flips `now`. Null when the argument is none of those.
static func parse_switch(args : PackedStringArray, now : bool) -> Variant:
	if args.is_empty():
		return not now
	match args[0].to_lower():
		"on", "yes", "1", "true":
			return true
		"off", "no", "0", "false":
			return false
	return null

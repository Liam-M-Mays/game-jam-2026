extends PanelContainer
class_name DevConsole
## The dev console, in debug builds only. / opens it, Esc or its Close button closes it. Each dev tool adds its own
## commands with `add_command`. Tab completes a command or its first word, Up and Down bring back earlier lines.
## While it is open it keeps the keyboard, so game keys do nothing (see InputMode.is_typing): a click elsewhere
## drops the focus, and the console takes it back, unless another text box took it.

## A command's text starts with this when something went wrong. The console shows it in red.
const ERROR := "Error: "
const ERROR_COLOR := Color("ff7b6b")
const ECHO_COLOR := Color(1, 1, 1, 0.55)
const HELP_COLOR := Color("ffe08a")
const MAX_HISTORY := 50

## One command: its name, how to type it, one line on what it does, and what runs it.
class Command:
	var name : String
	var usage : String
	var help : String
	## Takes the words after the name and returns the text to show.
	var run : Callable
	## What Tab offers for the first word after the name.
	var choices : PackedStringArray

@export var output : RichTextLabel
@export var input : LineEdit
@export var close_button : Button

var _commands : Dictionary[String, Command] = {}
var _history : PackedStringArray = []
## Where Up and Down are in the history. History size means the line being typed.
var _history_at := 0

func _ready() -> void:
	hide()
	input.text_submitted.connect(_on_submitted)
	input.gui_input.connect(_on_input_key)
	close_button.pressed.connect(close)
	add_command("help", "help [command]", "Lists every command, or tells more about one.", _help)
	add_command("cls", "cls", "Empties this console.", _cls)
	say("Type help to see every command. Tab completes. Esc closes.", HELP_COLOR)

## Adds a command. `run` takes the words after the name as a PackedStringArray and returns the text to show:
## start it with ERROR when it went wrong. `choices` are what Tab offers for the first word.
func add_command(command_name : String, usage : String, help : String, run : Callable, choices := PackedStringArray()) -> void:
	var command := Command.new()
	command.name = command_name
	command.usage = usage
	command.help = help
	command.run = run
	command.choices = choices
	_commands[command_name] = command

## Shows the console and gives it the keyboard.
func open() -> void:
	show()
	input.grab_focus()

## Hides the console and gives the keyboard back to the game.
func close() -> void:
	input.release_focus()
	hide()

func _process(_delta : float) -> void:
	# Takes the keyboard back after a click elsewhere, so typed words never reach the game as keys.
	if is_visible_in_tree() and get_viewport().gui_get_focus_owner() == null:
		input.grab_focus()

## True while the console is shown.
func is_open() -> bool:
	return visible

## Adds a line to the console's text, in `color`.
func say(text : String, color := Color.WHITE) -> void:
	if text.is_empty():
		return
	output.push_color(color)
	output.add_text(text + "\n")
	output.pop()

## Runs one line as if it were typed, and returns what it showed. Names are not case sensitive.
func run(line : String) -> String:
	var words := line.strip_edges().split(" ", false)
	if words.is_empty():
		return ""
	var command_name := words[0].to_lower()
	if not _commands.has(command_name):
		return ERROR + "there is no command \"%s\". Type help to see them all." % command_name
	return _commands[command_name].run.call(words.slice(1))

## The command names that start with `start`, sorted.
func names_starting(start : String) -> PackedStringArray:
	var found := PackedStringArray()
	for command_name in _commands:
		if command_name.begins_with(start.to_lower()):
			found.append(command_name)
	found.sort()
	return found

func _on_submitted(line : String) -> void:
	input.clear()
	if line.strip_edges().is_empty():
		return
	if _history.is_empty() or _history[-1] != line:
		_history.append(line)
		if _history.size() > MAX_HISTORY:
			_history.remove_at(0)
	_history_at = _history.size()
	say("> " + line, ECHO_COLOR)
	var result := run(line)
	if result.begins_with(ERROR):
		say(result, ERROR_COLOR)
	else:
		say(result)

func _on_input_key(event : InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	match key.keycode:
		KEY_TAB:
			_complete()
		KEY_UP:
			_step_history(-1)
		KEY_DOWN:
			_step_history(1)
		KEY_ESCAPE:
			close()
		_:
			return
	accept_event()

func _step_history(step : int) -> void:
	if _history.is_empty():
		return
	_history_at = clampi(_history_at + step, 0, _history.size())
	input.text = _history[_history_at] if _history_at < _history.size() else ""
	input.caret_column = input.text.length()

## Completes the command name, or the first word after it. When more than one fits, shows them all
## and completes as far as they agree.
func _complete() -> void:
	var text := input.text
	var words := text.split(" ")
	var options := PackedStringArray()
	if words.size() == 1:
		options = names_starting(words[0])
	elif words.size() == 2 and _commands.has(words[0].to_lower()):
		for choice in _commands[words[0].to_lower()].choices:
			if choice.begins_with(words[1].to_lower()):
				options.append(choice)
	if options.is_empty():
		return
	var last := words[-1]
	var common := _common_start(options)
	if options.size() == 1:
		common += " "
	elif common.length() <= last.length():
		say("  ".join(options), HELP_COLOR)
	words[-1] = common
	input.text = " ".join(words)
	input.caret_column = input.text.length()

static func _common_start(options : PackedStringArray) -> String:
	var common := options[0]
	for option in options:
		while not option.begins_with(common):
			common = common.left(-1)
	return common

func _help(args : PackedStringArray) -> String:
	if not args.is_empty():
		var command_name := args[0].to_lower()
		if not _commands.has(command_name):
			return ERROR + "there is no command \"%s\"." % command_name
		var command := _commands[command_name]
		var text := "%s\n  %s" % [command.usage, command.help]
		if not command.choices.is_empty():
			text += "\n  Choices: " + ", ".join(command.choices)
		return text
	var names : Array = _commands.keys()
	names.sort()
	# Each command on its own line, what it does under it, so the eye never has to cross a wide gap.
	for command_name : String in names:
		var command := _commands[command_name]
		say(command.usage, HELP_COLOR)
		output.push_indent(1)
		output.add_text(command.help + "\n")
		output.pop()
	return "Type help and a command's name to see more about it."

func _cls(_args : PackedStringArray) -> String:
	output.clear()
	return ""

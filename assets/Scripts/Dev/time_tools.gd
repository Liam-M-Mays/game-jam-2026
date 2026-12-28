extends DevTool
class_name TimeTools
## The Time tab of the dev menu: hold the game still, step it one frame at a time, or run it fast.
##
## It sets GameState's dev speed (GameState.set_dev_speed), so the HUD's speed button shows the true speed.
## The F key and the speed button go back to the player's speeds. This pause is not the pause menu: the menus,
## the camera and the dev tools all keep working.

const SPEEDS : Array[float] = [1.0, 2.0, 4.0, 8.0, 16.0]
const MAX_SPEED := 64.0

@export var speed_label : Label
@export var pause_button : Button
@export var step_button : Button
## Holds one button per speed in SPEEDS, in the same order.
@export var speed_buttons : Container

## The dev speed to go back to after a pause, or -1 for the player's speed.
var _speed_before_pause := -1.0
## Frames still to run before the game holds still again.
var _steps_left := 0

func _ready() -> void:
	pause_button.pressed.connect(_on_pause_pressed)
	step_button.pressed.connect(step.bind(1))
	for i in range(SPEEDS.size()):
		var button := speed_buttons.get_child(i) as Button
		button.pressed.connect(_on_speed_pressed.bind(button, SPEEDS[i]))
	GameState.speed_changed.connect(_show_speed)
	_show_speed(GameState.speed)

func _exit_tree() -> void:
	if GameState.speed_changed.is_connected(_show_speed):
		GameState.speed_changed.disconnect(_show_speed)
	# The main menu and the next game run at the player's speed.
	if GameState.has_dev_speed():
		GameState.set_dev_speed(-1.0)

func add_commands(console : DevConsole) -> void:
	console.add_command("pause", "pause", "Holds the game still. The camera and menus keep working.", _pause_command)
	console.add_command("resume", "resume", "Runs the game again after pause.", _resume_command)
	console.add_command("speed", "speed <number or normal>", "Runs the game at this speed, like speed 8. normal goes back to the F key's speeds.", _speed_command, PackedStringArray(["1", "2", "4", "8", "16", "normal"]))
	console.add_command("step", "step [frames]", "Runs one frame, or this many, then holds still.", _step_command)

## True while the dev tools hold the game still.
func is_paused() -> bool:
	return GameState.has_dev_speed() and GameState.speed == 0.0

func pause() -> void:
	if is_paused():
		return
	_speed_before_pause = GameState.speed if GameState.has_dev_speed() else -1.0
	GameState.set_dev_speed(0.0)

func resume() -> void:
	if not is_paused():
		return
	_steps_left = 0
	GameState.set_dev_speed(_speed_before_pause)

## Runs the game at `value`, or at the player's speed when `value` is below 0.
func set_speed(value : float) -> void:
	_steps_left = 0
	GameState.set_dev_speed(value)

## Runs `frames` frames at normal speed, then holds still. Pauses first when the game is running.
func step(frames : int) -> void:
	pause()
	_steps_left = frames
	Engine.time_scale = 1.0

func _process(delta : float) -> void:
	if _steps_left <= 0 or get_tree().paused:
		return
	if not is_paused():
		_steps_left = 0
		return
	# Only a frame that moved the game counts: the one the step was asked in may already have run with no time.
	if delta > 0.0:
		_steps_left -= 1
		if _steps_left == 0:
			Engine.time_scale = 0.0

func _show_speed(value : float) -> void:
	var paused := is_paused()
	if paused:
		speed_label.text = "Game speed: held still"
	elif GameState.has_dev_speed():
		speed_label.text = "Game speed: x%s (dev)" % _speed_text(value)
	else:
		speed_label.text = "Game speed: x%s (normal)" % _speed_text(value)
	pause_button.text = "Resume" if paused else "Pause"
	step_button.disabled = not paused
	for i in range(SPEEDS.size()):
		var button := speed_buttons.get_child(i) as Button
		button.set_pressed_no_signal(GameState.has_dev_speed() and value == SPEEDS[i])

static func _speed_text(value : float) -> String:
	return str(value).trim_suffix(".0")

## A speed button pressed in runs at its speed. Pressed again, it goes back to the player's speed.
func _on_speed_pressed(button : Button, value : float) -> void:
	set_speed(value if button.button_pressed else -1.0)

func _on_pause_pressed() -> void:
	if is_paused():
		resume()
	else:
		pause()

func _pause_command(_args : PackedStringArray) -> String:
	pause()
	return "Paused. Type step to run one frame, resume to go on."

func _resume_command(_args : PackedStringArray) -> String:
	resume()
	return "Running at x%s." % _speed_text(GameState.speed)

func _speed_command(args : PackedStringArray) -> String:
	if args.is_empty():
		return DevConsole.ERROR + "say a speed, like: speed 8"
	if args[0].to_lower() == "normal":
		set_speed(-1.0)
		return "Back to the normal speed, x%s." % _speed_text(GameState.speed)
	if not args[0].is_valid_float() or args[0].to_float() <= 0.0 or args[0].to_float() > MAX_SPEED:
		return DevConsole.ERROR + "the speed must be a number above 0 and up to %d, like: speed 8" % MAX_SPEED
	set_speed(args[0].to_float())
	return "Running at x%s." % _speed_text(GameState.speed)

func _step_command(args : PackedStringArray) -> String:
	var frames := 1
	if not args.is_empty():
		if not args[0].is_valid_int() or args[0].to_int() < 1:
			return DevConsole.ERROR + "the frames must be a whole number above 0, like: step 10"
		frames = args[0].to_int()
	step(frames)
	return "Running %d %s, then holding still." % [frames, "frame" if frames == 1 else "frames"]

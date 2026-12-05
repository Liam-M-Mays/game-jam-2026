extends Camera2D
class_name CameraControls

@export var move_speed: float = 1000.0
@export var min_zoom: float = 0.3
@export var max_zoom: float = 3.0
@export var zoom_speed: float = 0.1
@export var key_zoom_speed: float = 2.0

var _panning := false
var _last_frame_usec := 0

func _process(_delta: float) -> void:
	# Real time, not game time: the camera moves the same at any game speed, and while the dev tools hold the game still.
	var delta := _real_delta()
	var move := Vector2(
		_key_axis(KEY_A, KEY_D),
		_key_axis(KEY_W, KEY_S)
	)
	position += move.normalized() * move_speed * Settings.multiplier(&"camera_sensitivity") * delta / zoom.x
	var zoom_input := _key_axis(KEY_Q, KEY_E)
	if zoom_input != 0.0:
		zoom_by(pow(key_zoom_speed, zoom_input * delta * Settings.multiplier(&"zoom_sensitivity")))

## The seconds since the last frame, at most a tenth of a second, whatever the game's speed.
func _real_delta() -> float:
	var now := Time.get_ticks_usec()
	var seconds := 0.0 if _last_frame_usec == 0 else minf((now - _last_frame_usec) / 1000000.0, 0.1)
	_last_frame_usec = now
	return seconds

## Typing in a text box, like the dev console, does not move the camera.
func _key_axis(negative: Key, positive: Key) -> float:
	if InputMode.is_typing():
		return 0.0
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if not Settings.toggle_actions():
				_panning = event.pressed
			elif event.pressed:
				_panning = not _panning
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			zoom_to_mouse(1.0 + _zoom_step())
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			zoom_to_mouse(1.0 / (1.0 + _zoom_step()))
	elif event is InputEventMouseMotion and _panning:
		position -= _drag_direction(event.relative) * Settings.multiplier(&"mouse_sensitivity") / zoom
	elif event is InputEventMagnifyGesture:
		zoom_to_mouse(event.factor)
	elif event is InputEventPanGesture:
		zoom_to_mouse(pow(1.0 + _zoom_step(), -event.delta.y))

func is_zoomed_out() -> bool:
	return is_equal_approx(zoom.x, min_zoom)

func zoom_by(factor: float) -> void:
	var new_zoom = clamp(zoom.x * factor, min_zoom, max_zoom)
	zoom = Vector2(new_zoom, new_zoom)

func zoom_to_mouse(factor: float) -> void:
	var mouse_pos = get_global_mouse_position()
	zoom_by(factor)
	position += mouse_pos - get_global_mouse_position()

func _zoom_step() -> float:
	return zoom_speed * Settings.multiplier(&"zoom_sensitivity")

func _drag_direction(relative: Vector2) -> Vector2:
	if Settings.get_value(&"invert_x"):
		relative.x = -relative.x
	if Settings.get_value(&"invert_y"):
		relative.y = -relative.y
	return relative

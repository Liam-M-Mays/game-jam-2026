extends Node

enum ToastKind { INFO, TIP, WARNING, FACT }

signal hunger_changed(value: float)
signal starved
signal toast_requested(text: String, kind: int)
signal speed_changed(speed: float)

const MAX_HUNGER := 100.0
const TOAST_REPEAT_COOLDOWN := 3.0
const SPEEDS: Array[float] = [1.0, 1.5, 2.0, 3.0]

var _last_toast_time := {}
var _tips_shown := {}
var _speed_index := 0
## A speed the dev tools set, off the SPEEDS list, or -1 when they set none. 0 holds the game still.
var _dev_speed := -1.0

## The speed the game runs at: the dev tools' speed when they set one, or else the player's.
var speed: float:
	get:
		return _dev_speed if _dev_speed >= 0.0 else SPEEDS[_speed_index]

var hunger := MAX_HUNGER:
	set(value):
		var had_food := hunger > 0.0
		hunger = clampf(value, 0.0, MAX_HUNGER)
		hunger_changed.emit(hunger)
		if had_food and hunger == 0.0:
			starved.emit()


func _ready() -> void:
	_connect_backend.call_deferred()


func _connect_backend() -> void:
	Inventory.changed.connect(_update_hunger)
	JobSystem.changed.connect(_update_hunger)
	_update_hunger()


func _update_hunger() -> void:
	var meeples := JobSystem.workers.size()
	var value := MAX_HUNGER
	if meeples > 0:
		value = Inventory.count("food") / (meeples * Population.rules.food_per_meeple) * MAX_HUNGER
	value = clampf(value, 0.0, MAX_HUNGER)
	if not is_equal_approx(value, hunger):
		hunger = value


func new_game() -> void:
	Inventory.reset()
	JobSystem.reset()
	_last_toast_time.clear()
	_tips_shown.clear()
	set_speed_index(0)
	_update_hunger()


func speed_index() -> int:
	return _speed_index

## The one-time tips already shown, so a saved game does not show them again.
func tips_shown() -> Array:
	return _tips_shown.keys()

func restore_tips_shown(ids: Array) -> void:
	for id in ids:
		_tips_shown[id] = true

## Sets the player's speed, and ends a speed the dev tools set.
func set_speed_index(index: int) -> void:
	_speed_index = clampi(index, 0, SPEEDS.size() - 1)
	_dev_speed = -1.0
	_apply_speed()


## The F key and the HUD's speed button. While the dev tools set a speed, it goes back to the player's speed first.
func cycle_speed() -> void:
	if has_dev_speed():
		set_speed_index(_speed_index)
	else:
		set_speed_index((_speed_index + 1) % SPEEDS.size())


## Runs the game at `value` for the dev tools: any speed, or 0 to hold it still. Below 0 goes back to the player's speed.
func set_dev_speed(value: float) -> void:
	_dev_speed = value if value >= 0.0 else -1.0
	_apply_speed()


## True while the dev tools set the speed.
func has_dev_speed() -> bool:
	return _dev_speed >= 0.0


func _apply_speed() -> void:
	Engine.time_scale = speed
	speed_changed.emit(speed)


func toast(text: String, kind: int = ToastKind.INFO) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_toast_time.get(text, -INF) < TOAST_REPEAT_COOLDOWN:
		return
	_last_toast_time[text] = now
	toast_requested.emit(text, kind)


func tip(text: String) -> void:
	if Settings.get_value(&"tips"):
		toast(text, ToastKind.TIP)


func tip_once(id: String, text: String) -> void:
	if _tips_shown.has(id):
		return
	_tips_shown[id] = true
	tip(text)


func fact(text: String) -> void:
	if Settings.get_value(&"fun_facts"):
		toast(text, ToastKind.FACT)


func warn(text: String) -> void:
	if Settings.get_value(&"tips"):
		toast(text, ToastKind.WARNING)

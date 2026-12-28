extends PanelContainer
class_name WorkerPanel
## Opens when a finished building is clicked. Its arrows add or remove a worker, between 0 and the
## building's `worker_slots`, and a building with no slots hides them. Its Remove button asks first.
## A barn's also has what its farms grow, and a berry bush's can be harvested early.
## Its Move button picks the building up to place it again. While it is open, the building's workers are outlined.
## Escape or a click anywhere else closes it.

const GROUP := &"worker_panel"

@export var title : Label
@export var note_label : Label
@export var count_label : Label
@export var remove_button : Button
@export var add_button : Button
@export var arrows : Control
@export var remove_building_button : Button
@export var move_button : Button
@export var confirm_row : Control
@export var confirm_label : Label
@export var confirm_button : Button
@export var keep_button : Button
@export var crop_row : Control
@export var wheat_button : Button
@export var berries_button : Button
@export var harvest_button : Button

var _building : Building = null
## The building the arrows set. A farm or a silo gives its barn, and a hut gives null.
var _workers_of : Building = null
## The meeples outlined now: the workers of `_workers_of`.
var _outlined : Array[Meeple] = []

func _ready() -> void:
	add_to_group(GROUP)
	hide()
	remove_button.pressed.connect(_on_arrow_pressed.bind(false))
	add_button.pressed.connect(_on_arrow_pressed.bind(true))
	remove_building_button.pressed.connect(_show_confirm.bind(true))
	keep_button.pressed.connect(_show_confirm.bind(false))
	confirm_button.pressed.connect(_on_confirm_pressed)
	move_button.pressed.connect(_on_move_pressed)
	wheat_button.pressed.connect(_on_crop_pressed.bind(Farm.Crop.WHEAT))
	berries_button.pressed.connect(_on_crop_pressed.bind(Farm.Crop.BERRIES))
	harvest_button.pressed.connect(_on_harvest_pressed)

## Shows the panel for `building`. Buildings call this through the group when clicked.
func open(building : Building) -> void:
	close()
	_building = building
	_workers_of = building.worker_building()
	_building.set_selected(true)
	title.text = building.display_name()
	note_label.text = building.note()
	note_label.visible = not note_label.text.is_empty()
	arrows.visible = _workers_of != null
	remove_building_button.disabled = not building.can_remove()
	remove_building_button.tooltip_text = "" if building.can_remove() else "The %s cannot be removed" % building.display_name()
	move_button.disabled = not building.can_move()
	move_button.tooltip_text = "" if building.can_move() else building.move_hint()
	crop_row.visible = building is Barn
	if building is Barn:
		var chosen := berries_button if (building as Barn).crop == Farm.Crop.BERRIES else wheat_button
		chosen.set_pressed_no_signal(true)
	harvest_button.visible = building is Farm and (building as Farm).crop() == Farm.Crop.BERRIES
	_show_confirm(false)
	if _workers_of != null:
		_workers_of.workers_changed.connect(_outline_workers)
	_outline_workers()
	_refresh()
	show()

## Hides the panel and takes the selection off its building.
func close() -> void:
	if is_instance_valid(_building):
		_building.set_selected(false)
	if is_instance_valid(_workers_of) and _workers_of.workers_changed.is_connected(_outline_workers):
		_workers_of.workers_changed.disconnect(_outline_workers)
	_set_outlined([] as Array[Meeple])
	_building = null
	_workers_of = null
	hide()

func _unhandled_input(event : InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		close()

## The bush grows and is picked while the panel is open, so its button keeps up.
func _process(_delta : float) -> void:
	if visible and harvest_button.visible and is_instance_valid(_building):
		var farm := _building as Farm
		harvest_button.disabled = not farm.can_harvest_early()
		harvest_button.text = "Harvest now (%d)" % farm.berries()

func _on_crop_pressed(crop : Farm.Crop) -> void:
	var barn := _building as Barn
	if barn.crop != crop:
		barn.set_crop(crop)

func _on_harvest_pressed() -> void:
	(_building as Farm).harvest_early()

func _on_arrow_pressed(add : bool) -> void:
	if add:
		_workers_of.add_worker_slot()
	else:
		_workers_of.remove_worker_slot()
	_refresh()

func _show_confirm(on : bool) -> void:
	confirm_label.text = _building.remove_question()
	remove_building_button.visible = not on
	move_button.visible = not on
	confirm_row.visible = on

func _on_confirm_pressed() -> void:
	var building := _building
	close()
	building.remove_building()

func _on_move_pressed() -> void:
	var building := _building
	close()
	get_tree().call_group(BuildSystem.GROUP, &"start_move", building)

func _outline_workers() -> void:
	var workers : Array[Meeple] = []
	if _workers_of != null:
		workers = _workers_of.workers
	_set_outlined(workers)

func _set_outlined(meeples : Array[Meeple]) -> void:
	for meeple in _outlined:
		if not meeples.has(meeple):
			meeple.set_highlighted(false)
	for meeple in meeples:
		meeple.set_highlighted(true)
	_outlined = meeples.duplicate()

func _refresh() -> void:
	if _workers_of == null:
		return
	count_label.text = "%d / %d" % [_workers_of.wanted_workers, _workers_of.worker_slots]
	remove_button.disabled = _workers_of.wanted_workers <= 0
	add_button.disabled = _workers_of.wanted_workers >= _workers_of.worker_slots

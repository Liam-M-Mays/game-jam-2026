extends Control
class_name ScenarioPicker
## The main menu's list of dev scenarios, in debug builds only. The main menu's Dev scenarios button opens it.
## A press starts the scenario (see DevScenarios). Close or Esc hides it.

@export var list : ScenarioList
@export var close_button : Button

func _ready() -> void:
	hide()
	list.picked.connect(_on_picked)
	close_button.pressed.connect(hide)

## Shows the list.
func open() -> void:
	show()

func _on_picked(id : String) -> void:
	if DevScenarios.open(id):
		hide()

func _unhandled_input(event : InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()

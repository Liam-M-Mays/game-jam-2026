extends VBoxContainer
class_name ScenarioList
## The list of dev scenarios, one button each under its heading, made from DevScenarios. The main menu's
## scenario picker and the Scenarios tab of the dev menu both show it. A press says which scenario was picked.

signal picked(id : String)

const TITLE_COLOR := Color("ffe08a")
const ABOUT_SIZE := 16
const BUTTON_WIDTH := 240
const ROW_BUTTON_WIDTH := 76

func _ready() -> void:
	for group_index in range(DevScenarios.GROUPS.size()):
		_add_group(group_index)

func _add_group(group_index : int) -> void:
	var group : Dictionary = DevScenarios.GROUPS[group_index]
	var title := Label.new()
	title.text = group["title"]
	title.add_theme_color_override("font_color", TITLE_COLOR)
	add_child(title)
	var scenarios := DevScenarios.SCENARIOS.filter(func(s : Dictionary) -> bool: return s["group"] == group_index)
	if group["row"]:
		var row := HBoxContainer.new()
		for scenario : Dictionary in scenarios:
			row.add_child(_button(scenario, ROW_BUTTON_WIDTH))
		add_child(row)
		add_child(_about(group["about"]))
		return
	for scenario : Dictionary in scenarios:
		var row := HBoxContainer.new()
		row.add_child(_button(scenario, BUTTON_WIDTH))
		var about := _about(scenario["about"])
		about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(about)
		add_child(row)

func _button(scenario : Dictionary, width : int) -> Button:
	var button := Button.new()
	button.text = scenario["button"]
	var world := "the giant" if scenario["level"] == DevScenarios.GIANT else "the ground world"
	button.tooltip_text = "%s\nOpens it on %s. It is never saved over your real save.\nConsole: scenario %s" % [scenario["about"], world, scenario["id"]]
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.x = width
	var id : String = scenario["id"]
	button.pressed.connect(func() -> void: picked.emit(id))
	return button

func _about(text : String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", ABOUT_SIZE)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 200
	return label

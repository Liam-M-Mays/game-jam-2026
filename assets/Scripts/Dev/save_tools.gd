extends DevTool
class_name SaveTools
## The Saves tab of the dev menu: quick save slots apart from the real save, and a way to delete the real save.
##
## Each slot is a file of its own in user://, written and read by SaveGame (save_copy, load_copy), so a slot keeps
## everything the real save keeps, also when the save grows. Loading a slot opens the world it was saved in, on
## the giant or on the ground, whichever scene is open now. The real save, which the main menu's Continue loads,
## is left alone: only Delete changes it, after a second click to make sure.

const SLOTS := 3
const SLOT_PATH := "user://dev_slot_%d.dat"

@export var slot_rows : Container
@export var real_label : Label
@export var delete_button : Button
## Shown after Delete is pressed: a question and Yes and No.
@export var confirm_box : Control
@export var yes_button : Button
@export var no_button : Button

## Where slot N goes, with %d for N. A test points it somewhere else.
var slot_path := SLOT_PATH
## Per slot: the label that says what is in it, and its Load button.
var _slot_labels : Array[Label] = []
var _load_buttons : Array[Button] = []

func _ready() -> void:
	for i in range(1, SLOTS + 1):
		_add_slot_row(i)
	delete_button.pressed.connect(_ask_delete)
	yes_button.pressed.connect(func() -> void: menu.say(delete_real_save()))
	no_button.pressed.connect(_hide_confirm)
	page.visibility_changed.connect(_on_page_shown)
	_hide_confirm()

func add_commands(console : DevConsole) -> void:
	var numbers := PackedStringArray()
	for i in range(1, SLOTS + 1):
		numbers.append(str(i))
	console.add_command("save", "save <1-%d>" % SLOTS, "Saves the game into a dev slot. The real save is left alone.", _save_command, numbers)
	console.add_command("load", "load <1-%d>" % SLOTS, "Loads a dev slot, on the giant or the ground, wherever it was saved.", _load_command, numbers)
	console.add_command("slots", "slots", "Lists the dev slots and the real save.", _slots_command)
	console.add_command("wipesave", "wipesave yes", "Deletes the real save, the one Continue loads. Type yes after it to be sure.", _wipe_command, PackedStringArray(["yes"]))

## Saves the open world into `slot`. Returns what it did.
func save_slot(slot : int) -> String:
	if slot < 1 or slot > SLOTS:
		return DevConsole.ERROR + "the slot must be from 1 to %d." % SLOTS
	if not SaveGame.save_copy(slot_path % slot):
		return DevConsole.ERROR + "could not save into slot %d." % slot
	_show_slots()
	return "Saved into slot %d." % slot

## Loads `slot`, opening its world. Returns what it did.
func load_slot(slot : int) -> String:
	if slot < 1 or slot > SLOTS:
		return DevConsole.ERROR + "the slot must be from 1 to %d." % SLOTS
	if SaveGame.read_copy(slot_path % slot).is_empty():
		return DevConsole.ERROR + "slot %d is empty, or from an older game." % slot
	# Held still while the screen fades, as the pause menu's Retry does, so the old world does not run on the new stock.
	get_tree().paused = true
	if not SaveGame.load_copy(slot_path % slot):
		get_tree().paused = false
		return DevConsole.ERROR + "could not load slot %d." % slot
	return "Loading slot %d." % slot

## Deletes the real save, the one the main menu's Continue loads. Returns what it did.
func delete_real_save() -> String:
	_hide_confirm()
	if not SaveGame.has_save():
		_show_real_save()
		return "There is no real save to delete."
	SaveGame.delete_save()
	_show_real_save()
	return "Deleted the real save. Going back to the menu or quitting saves this game again."

func _add_slot_row(slot : int) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	row.add_child(label)
	var save_button := _button("Save", "Saves the game into slot %d, over what is in it. The real save is left alone." % slot)
	save_button.pressed.connect(func() -> void: menu.say(save_slot(slot)))
	row.add_child(save_button)
	var load_button := _button("Load", "Loads slot %d. It opens the world it was saved in, on the giant or the ground." % slot)
	load_button.pressed.connect(func() -> void: menu.say(load_slot(slot)))
	row.add_child(load_button)
	slot_rows.add_child(row)
	_slot_labels.append(label)
	_load_buttons.append(load_button)

func _button(text : String, tooltip : String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.x = 90
	return button

func _on_page_shown() -> void:
	if page.is_visible_in_tree():
		_show_slots()
		_show_real_save()

## Reads each slot and says what is in it.
func _show_slots() -> void:
	for i in range(SLOTS):
		var text := _slot_text(i + 1)
		_slot_labels[i].text = text
		_load_buttons[i].disabled = text.ends_with("empty")

func _slot_text(slot : int) -> String:
	var path := slot_path % slot
	var data := SaveGame.read_copy(path)
	if data.is_empty():
		return "%d: empty" % slot
	var level : String = data.get("level", "")
	var world := "Ground" if level.get_file().begins_with("ground") else "Giant"
	return "%d: %s, %d meeples, %s" % [slot, world, (data.get("meeples", []) as Array).size(), _time_of(path)]

func _show_real_save() -> void:
	if SaveGame.has_save():
		real_label.text = "Continue loads the save from %s" % _time_of(SaveGame.path)
	else:
		real_label.text = "No real save: Continue is hidden"
	delete_button.disabled = not SaveGame.has_save()

## When the file at `path` was written, in local time, like "18:30, 4 Dec".
static func _time_of(path : String) -> String:
	var bias : int = Time.get_time_zone_from_system().get("bias", 0)
	var unix : int = FileAccess.get_modified_time(path) + bias * 60
	var when := Time.get_datetime_dict_from_unix_time(unix)
	const MONTHS : Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%02d:%02d, %d %s" % [when["hour"], when["minute"], when["day"], MONTHS[when["month"] - 1]]

func _ask_delete() -> void:
	delete_button.hide()
	confirm_box.show()

func _hide_confirm() -> void:
	confirm_box.hide()
	delete_button.show()

func _slot_of(args : PackedStringArray) -> int:
	if args.is_empty() or not args[0].is_valid_int():
		return -1
	return args[0].to_int()

func _save_command(args : PackedStringArray) -> String:
	return save_slot(_slot_of(args))

func _load_command(args : PackedStringArray) -> String:
	return load_slot(_slot_of(args))

func _slots_command(_args : PackedStringArray) -> String:
	var lines := PackedStringArray()
	for i in range(1, SLOTS + 1):
		lines.append("Slot " + _slot_text(i))
	_show_real_save()
	lines.append(real_label.text)
	return "\n".join(lines)

func _wipe_command(args : PackedStringArray) -> String:
	if args.is_empty() or args[0].to_lower() != "yes":
		return "This deletes the real save, the one Continue loads. To be sure, type: wipesave yes"
	return delete_real_save()

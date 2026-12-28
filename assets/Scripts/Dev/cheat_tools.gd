extends DevTool
class_name CheatTools
## The Cheats tab of the dev menu: resources, building sites, the Town Hall's level and the build menu's locks.
##
## Everything goes through the game's own functions (Inventory.add, Storage.add_stock, Grid.add_drop,
## Building.finish_now, TownHall.upgrade), so the counts, caps, HUD and saves stay right.

## What the resource list offers, in its order.
const KINDS : Array[String] = ["wood", "stone", "food", "all"]
## How often instant building looks for new sites, in milliseconds of real time.
const INSTANT_EVERY_MS := 100

@export var kind_list : OptionButton
@export var amount_box : SpinBox
@export var add_button : Button
@export var fill_food_button : Button
@export var finish_button : Button
@export var instant_box : CheckBox
@export var unlock_box : CheckBox
@export var level_box : SpinBox
@export var level_button : Button
@export var level_label : Label

var _last_instant := 0

func _ready() -> void:
	add_button.pressed.connect(func() -> void: menu.say(give(KINDS[kind_list.selected], int(amount_box.value))))
	fill_food_button.pressed.connect(func() -> void: menu.say(fill_food()))
	finish_button.pressed.connect(func() -> void: menu.say(finish_sites()))
	unlock_box.toggled.connect(_set_unlocked)
	level_button.pressed.connect(func() -> void: menu.say(set_hall_level(int(level_box.value))))
	_show_hall_level.call_deferred()

func _exit_tree() -> void:
	# The next game starts with the build menu locked again.
	BuildMenu.unlock_all = false

func add_commands(console : DevConsole) -> void:
	console.add_command("give", "give <wood/stone/food/all> <amount>", "Adds resources. Wood and stone fill the piles first, the rest lands by the Town Hall.", _give_command, PackedStringArray(KINDS))
	console.add_command("food", "food", "Fills the food store up to its cap.", func(_args : PackedStringArray) -> String: return fill_food())
	console.add_command("finish", "finish", "Finishes every building site at once, for free.", func(_args : PackedStringArray) -> String: return finish_sites())
	console.add_command("instant", "instant [on/off]", "Builds every new site the moment it is placed, for free.", switch_command.bind(instant_box))
	console.add_command("unlock", "unlock [on/off]", "Unlocks every building in the build menu, whatever the Town Hall's level.", switch_command.bind(unlock_box))
	console.add_command("hall", "hall <level>", "Sets the Town Hall's level.", _hall_command, PackedStringArray(["1", "2", "3", "4", "5"]))

func _process(_delta : float) -> void:
	if get_tree().paused:
		return
	var hall := TownHall.find_town_hall()
	if hall != null:
		level_label.text = "Now level %d of %d" % [hall.level(), hall.max_level()]
	else:
		level_label.text = "No Town Hall"
	# Real time, so it keeps up at any game speed.
	if instant_box.button_pressed and Time.get_ticks_msec() - _last_instant >= INSTANT_EVERY_MS:
		_last_instant = Time.get_ticks_msec()
		_finish_all()

## Adds `amount` of `kind` ("all" for each kind) and returns what it did.
func give(kind : String, amount : int) -> String:
	if amount <= 0:
		return DevConsole.ERROR + "the amount must be above 0."
	if kind == "all":
		var lines : PackedStringArray = []
		for each in ["wood", "stone", "food"]:
			lines.append(give(each, amount))
		return "\n".join(lines)
	if kind == "food":
		var before := Inventory.count("food")
		Inventory.add("food", amount)
		var added := Inventory.count("food") - before
		if added < amount:
			return "Added %d food. The food store is full at %d: build silos for more room." % [added, Inventory.food_cap()]
		return "Added %d food." % added
	if not ResourceDrop.SCENES.has(kind):
		return DevConsole.ERROR + "there is no resource \"%s\". Try wood, stone, food or all." % kind
	var left := amount
	for pile : Storage in get_tree().get_nodes_in_group(Storage.GROUP):
		if pile.kind == kind and left > 0:
			left -= pile.add_stock(left)
	var piled := amount - left
	if left == 0:
		return "Added %d %s to the piles." % [amount, kind]
	var hall := TownHall.find_town_hall()
	if hall == null:
		return "Added %d %s to the piles. No Town Hall to drop the other %d by." % [piled, kind, left]
	var at := hall.position + Hut.DOOR_OFFSET
	var spread := grid.area_size(2) + sqrt(left) * 4.0
	var scene := ResourceDrop.scene_of(kind)
	for i in range(left):
		var drop := grid.add_drop(scene, at + Vector2.from_angle(randf() * TAU) * randf_range(0.0, spread))
		drop.launch()
	return "Added %d %s: %d to the piles, %d on the ground by the Town Hall." % [amount, kind, piled, left]

## Fills the food store to its cap and returns what it did.
func fill_food() -> String:
	var added := Inventory.food_cap() - Inventory.count("food")
	if added <= 0:
		return "The food store is already full at %d." % Inventory.food_cap()
	Inventory.add("food", added)
	return "Added %d food. The food store is full at %d." % [added, Inventory.food_cap()]

## Finishes every building site at once, also the ones waiting for their land, which it clears. Returns what it did.
func finish_sites() -> String:
	var counts := _finish_all()
	if counts.x == 0 and counts.y == 0:
		return "No building sites to finish."
	var text := "Finished %d %s." % [counts.x, "site" if counts.x == 1 else "sites"]
	if counts.y > 0:
		text += " %d could not start on their land." % counts.y
	return text

## Sets the Town Hall's level, up through its own upgrades so the HUD and the build menu hear of it. Returns what it did.
func set_hall_level(target : int) -> String:
	var hall := TownHall.find_town_hall()
	if hall == null:
		return DevConsole.ERROR + "there is no finished Town Hall."
	if target < 1 or target > hall.max_level():
		return DevConsole.ERROR + "the level must be from 1 to %d." % hall.max_level()
	while hall.level() < target:
		hall.upgrade()
	if hall.level() > target:
		hall.restore_level(target)
		# The build menu and the HUD look again.
		Inventory.mark_changed()
	_show_hall_level()
	return "The Town Hall is level %d." % hall.level()

## Puts the Town Hall's level and its top level in the level box.
func _show_hall_level() -> void:
	var hall := TownHall.find_town_hall()
	if hall != null:
		level_box.max_value = hall.max_level()
		level_box.set_value_no_signal(hall.level())

## Finishes the sites under construction, and the sites waiting for their land once it is cleared.
## Returns how many were finished (x) and how many still could not start (y).
func _finish_all() -> Vector2i:
	var counts := Vector2i.ZERO
	for node in get_tree().get_nodes_in_group(Building.CONSTRUCTION_GROUP):
		if (node as Building).finish_now():
			counts.x += 1
	for child in grid.get_children():
		var waiting := child as Building
		if waiting == null or not waiting.is_waiting_for_land():
			continue
		for cell in waiting.cells:
			if cell.occupant is Standing:
				grid.wake(cell.occupant as Standing).remove_now()
		# Now, not on its land timer, which does not run while the Time tab holds the game still.
		waiting.check_land()
		if waiting.finish_now():
			counts.x += 1
		else:
			counts.y += 1
	return counts

func _set_unlocked(on : bool) -> void:
	BuildMenu.unlock_all = on
	# The build menu looks again.
	Inventory.mark_changed()

func _give_command(args : PackedStringArray) -> String:
	if args.size() < 2:
		return DevConsole.ERROR + "say what and how much, like: give wood 100"
	if not args[1].is_valid_int():
		return DevConsole.ERROR + "the amount must be a whole number, like: give wood 100"
	return give(args[0].to_lower(), args[1].to_int())

func _hall_command(args : PackedStringArray) -> String:
	if args.is_empty() or not args[0].is_valid_int():
		return DevConsole.ERROR + "say a level, like: hall 3"
	return set_hall_level(args[0].to_int())

extends DevTool
class_name SpawnTools
## The Spawn tab of the dev menu: put things in the world with the mouse, or clear them away with a brush.
##
## Place: pick a thing and how many, press the button, then left click the ground. The click puts them there,
## as many times as you click. Clear: press the button, then left click or drag over the ground. It takes away the
## trees, rocks, bushes and loose drops in its circle, and the meeples too when the box says so.
## Esc or a right click stops either. While one is on, no click reaches the game.
##
## It uses the game's own spawn paths: Grid.spawn_meeple, Grid.restore_standing and Grid.add_drop to add, and
## Harvestable.remove_now, ResourceDrop.consume and Meeple.die to take away, so the meeples, the Standing data,
## the AreaIndex and Inventory stay right.

## Names for the trees, rocks and bushes the game started with, so their console words stay the same.
## A tree, rock or bush made later (the editor's New resource) gets its word and name from its file name.
const KNOWN_NAMES : Dictionary[String, Dictionary] = {
	"tree": {"word": "tree", "name": "Tree", "plural": "trees"},
	"big-tree": {"word": "bigtree", "name": "Big tree", "plural": "big trees"},
	"rock": {"word": "rock", "name": "Rock", "plural": "rocks"},
	"big-rock": {"word": "bigrock", "name": "Big rock", "plural": "big rocks"},
	"george_bush": {"word": "bush", "name": "Berry bush", "plural": "berry bushes"},
}
## How far out, in cells, placing looks for free ground.
const MAX_REACH_CELLS := 30
const BRUSH_COLOR := Color(1.0, 0.45, 0.35, 0.9)
const PLACE_COLOR := Color(0.5, 1.0, 0.5, 0.9)

enum Mode { OFF, PLACE, CLEAR }

@export var thing_list : OptionButton
@export var amount_box : SpinBox
@export var place_button : Button
@export var radius_box : SpinBox
@export var meeples_box : CheckBox
@export var clear_button : Button

## What can be placed: the word the console takes, the name the list shows, its plural, and a tree, rock or bush
## scene or a drop kind. Meeples first, then every tree, rock and bush the world grows (Grid.spawnables), then drops.
var things : Array[Dictionary] = []
var _mode := Mode.OFF
## Where the clear brush last cleared, in Grid's space, so a drag clears again only once it has moved on.
var _last_clear := Vector2.INF
## The mouse on screen when it was last over the world, not a menu. The brush is drawn there.
var _mouse_screen := Vector2.INF

func _ready() -> void:
	things = _list_things()
	for thing in things:
		thing_list.add_item(thing["name"])
	place_button.toggled.connect(func(on : bool) -> void: _set_mode(Mode.PLACE if on else Mode.OFF))
	clear_button.toggled.connect(func(on : bool) -> void: _set_mode(Mode.CLEAR if on else Mode.OFF))
	thing_list.item_selected.connect(func(_index : int) -> void: _show_status())
	amount_box.value_changed.connect(func(_value : float) -> void: _show_status())
	radius_box.value_changed.connect(func(_value : float) -> void: _show_status())
	meeples_box.toggled.connect(func(_on : bool) -> void: _show_status())

func add_commands(console : DevConsole) -> void:
	console.add_command("spawn", "spawn <thing> [count]", "Then each left click on the ground puts that many there. Esc stops.", _spawn_command, _words())
	console.add_command("clear", "clear [size] [meeples]", "Then left click or drag to clear trees, rocks, bushes and drops in a circle this many cells wide. Add meeples to take them too.", _clear_command)
	console.add_command("stop", "stop", "Stops placing or clearing with the mouse.", _stop_command)

func let_go_of_mouse() -> void:
	_set_mode(Mode.OFF)

func world_input(event : InputEvent, at : Vector2) -> bool:
	if _mode == Mode.OFF:
		return false
	_mouse_screen = (event as InputEventMouse).position
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			if _mode == Mode.PLACE:
				menu.say(place(_thing_word(), int(amount_box.value), at))
			else:
				_last_clear = at
				menu.say(clear(at, int(radius_box.value), meeples_box.button_pressed))
		# The release too, so nothing in the game sees half a click.
		return true
	var motion := event as InputEventMouseMotion
	if motion != null and _mode == Mode.CLEAR and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		if at.distance_to(_last_clear) >= grid.area_size(1):
			_last_clear = at
			clear(at, int(radius_box.value), meeples_box.button_pressed)
	return false

func _process(_delta : float) -> void:
	if _mode != Mode.OFF:
		queue_redraw()

func _draw() -> void:
	if _mode == Mode.OFF or _mouse_screen == Vector2.INF or get_viewport().gui_get_hovered_control() != null:
		return
	var px := 1.0 / get_global_transform_with_canvas().get_scale().x
	# From the screen each time, so the brush stays under the mouse while the camera moves.
	var mouse := get_global_transform_with_canvas().affine_inverse() * _mouse_screen
	if _mode == Mode.CLEAR:
		draw_arc(mouse, _brush_radius(int(radius_box.value)), 0.0, TAU, 48, BRUSH_COLOR, 2.0 * px)
	else:
		draw_circle(mouse, 4.0 * px, PLACE_COLOR, false, 2.0 * px)

## Puts `count` of the thing named `word` (see things) near `at`, in Grid's space. Returns what it did.
func place(word : String, count : int, at : Vector2) -> String:
	var thing := _thing(word)
	if thing.is_empty():
		return DevConsole.ERROR + "there is no thing called \"%s\". Try: %s" % [word, ", ".join(_words())]
	if count < 1:
		return DevConsole.ERROR + "the count must be above 0."
	if grid.cell_at(grid.to_global(at)) == null:
		return DevConsole.ERROR + "that is not on the ground. Click on the ground."
	var placed := 0
	if thing.has("scene"):
		placed = _place_standing(load(thing["scene"]), count, at)
	elif thing.has("drop"):
		var scene := ResourceDrop.scene_of(thing["drop"])
		for i in range(count):
			grid.add_drop(scene, at).launch()
		placed = count
	else:
		var spread := grid.area_size(1) * sqrt(count) * 0.5
		for i in range(count):
			grid.spawn_meeple(at + Vector2.from_angle(randf() * TAU) * randf_range(0.0, spread))
		placed = count
	if placed == 0:
		return DevConsole.ERROR + "no free ground near there for %s." % thing["plural"]
	return "Placed %d %s." % [placed, thing["plural"] if placed > 1 else thing["name"].to_lower()]

## Takes away the trees, rocks, bushes and loose drops within `size` cells of `at`, in Grid's space, and the
## meeples too with `meeples`. Drops a meeple carries or a job has claimed stay. Returns what it did.
func clear(at : Vector2, size : int, meeples : bool) -> String:
	var radius := _brush_radius(size)
	var standing := 0
	var seen := {}
	for cell in grid.cells_near(grid.to_global(at), radius):
		var item := cell.occupant as Standing
		if item != null and not seen.has(item):
			seen[item] = true
			grid.wake(item).remove_now()
			standing += 1
	var drops := 0
	for drop in Inventory.all_drops().duplicate():
		if not drop.claimed and drop.position.distance_to(at) <= radius:
			drop.consume()
			drops += 1
	var dead := 0
	if meeples:
		for meeple in grid.meeples():
			if not meeple.is_dead() and meeple.centre().distance_to(at) <= radius:
				meeple.die()
				dead += 1
	var text := "Cleared %d trees, rocks or bushes and %d drops" % [standing, drops]
	return text + (", and %d meeples." % dead if meeples else ".")

## The clear brush's radius in Grid's space for a brush `size` cells across.
func _brush_radius(size : int) -> float:
	return grid.area_size(size) * 0.5

## Puts up to `count` trees, rocks or bushes of `scene` on the free cells nearest `at`, in Grid's space,
## leaving roads and land kept for a building alone. Returns how many it put.
func _place_standing(scene : PackedScene, count : int, at : Vector2) -> int:
	var placed := 0
	var tried := {}
	var reach := grid.area_size(1)
	while placed < count and reach <= grid.area_size(MAX_REACH_CELLS):
		var cells := grid.cells_near(grid.to_global(at), reach)
		cells.sort_custom(func(a : Cell, b : Cell) -> bool: return a.position.distance_squared_to(at) < b.position.distance_squared_to(at))
		for cell in cells:
			if placed >= count:
				break
			if tried.has(cell):
				continue
			tried[cell] = true
			if cell.occupant != null or cell.kept_for != null or grid.has_road(cell):
				continue
			if grid.restore_standing(scene, grid.coords_of(cell)) != null:
				placed += 1
		reach += grid.area_size(1)
	return placed

func _set_mode(mode : Mode) -> void:
	_mode = mode
	place_button.set_pressed_no_signal(mode == Mode.PLACE)
	clear_button.set_pressed_no_signal(mode == Mode.CLEAR)
	place_button.text = "Stop placing" if mode == Mode.PLACE else "Place with the mouse"
	clear_button.text = "Stop clearing" if mode == Mode.CLEAR else "Clear with the mouse"
	queue_redraw()
	if mode == Mode.OFF:
		menu.release_mouse(self)
	else:
		_show_status()

func _show_status() -> void:
	if _mode == Mode.PLACE:
		menu.take_mouse(self, "Place %s: left click the ground.\nEsc or a right click stops." % _how_many(things[thing_list.selected], int(amount_box.value)))
	elif _mode == Mode.CLEAR:
		var also := " Meeples too!" if meeples_box.button_pressed else ""
		menu.take_mouse(self, "Clear brush, %d cells wide: click or drag on the ground.%s\nEsc or a right click stops." % [int(radius_box.value), also])

## "1 tree" or "10 trees".
## Meeples, every tree, rock and bush in Grid.spawnables that the world grows, and the drops.
## Grid.restore_standing places only those, so a scene the world does not grow is left out.
func _list_things() -> Array[Dictionary]:
	var list : Array[Dictionary] = [{"word": "meeple", "name": "Meeple", "plural": "meeples"}]
	for scene in grid.spawnables:
		if scene == null:
			continue
		var template := scene.instantiate()
		var grows := template is Harvestable and (template as Harvestable).target_count > 0
		template.free()
		if not grows:
			continue
		var file := scene.resource_path.get_file().get_basename()
		var thing : Dictionary = KNOWN_NAMES.get(file, {}).duplicate()
		if thing.is_empty():
			var name := file.replace("-", " ").replace("_", " ").capitalize()
			thing = {"word": file.replace("-", "").replace("_", "").to_lower(), "name": name, "plural": name.to_lower() + "s"}
		thing["scene"] = scene.resource_path
		list.append(thing)
	list.append({"word": "wood", "name": "Wood drop", "plural": "wood drops", "drop": "wood"})
	list.append({"word": "stone", "name": "Stone drop", "plural": "stone drops", "drop": "stone"})
	return list

static func _how_many(thing : Dictionary, count : int) -> String:
	return "%d %s" % [count, thing["plural"] if count != 1 else thing["name"].to_lower()]

func _thing(word : String) -> Dictionary:
	for thing in things:
		if thing["word"] == word.to_lower():
			return thing
	return {}

func _thing_word() -> String:
	return things[thing_list.selected]["word"]

func _words() -> PackedStringArray:
	var words := PackedStringArray()
	for thing in things:
		words.append(thing["word"])
	return words

func _spawn_command(args : PackedStringArray) -> String:
	if args.is_empty():
		return DevConsole.ERROR + "say what to place, like: spawn tree 10. Things: %s" % ", ".join(_words())
	var index := things.find(_thing(args[0]))
	if index < 0:
		return DevConsole.ERROR + "there is no thing called \"%s\". Try: %s" % [args[0], ", ".join(_words())]
	var count := 1
	if args.size() > 1:
		if not args[1].is_valid_int() or args[1].to_int() < 1:
			return DevConsole.ERROR + "the count must be a whole number above 0, like: spawn tree 10"
		count = args[1].to_int()
	thing_list.select(index)
	amount_box.value = count
	_set_mode(Mode.PLACE)
	var text := "Now left click the ground to place %s. Esc or right click stops." % _how_many(things[index], int(amount_box.value))
	return text + _capped_text(count, amount_box)

func _clear_command(args : PackedStringArray) -> String:
	if not args.is_empty():
		if not args[0].is_valid_int() or args[0].to_int() < 1:
			return DevConsole.ERROR + "the size must be a whole number of cells above 0, like: clear 5"
		radius_box.value = args[0].to_int()
	meeples_box.button_pressed = args.size() > 1 and args[1].to_lower() == "meeples"
	_set_mode(Mode.CLEAR)
	var text := "Now left click or drag on the ground to clear, %d cells wide. Esc or right click stops." % int(radius_box.value)
	if not args.is_empty():
		text += _capped_text(args[0].to_int(), radius_box)
	return text

## " (500 is the most at once.)" when `wanted` was over `box`'s top value, so the box holds less. Empty otherwise.
static func _capped_text(wanted : int, box : SpinBox) -> String:
	if wanted <= box.max_value:
		return ""
	return " (%d is the most at once.)" % int(box.max_value)

func _stop_command(_args : PackedStringArray) -> String:
	_set_mode(Mode.OFF)
	return "Stopped."

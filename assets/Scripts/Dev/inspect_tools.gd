extends DevTool
class_name InspectTools
## The Inspect tab of the dev menu: what one building or one meeple is doing.
##
## Press Pick, then left click a building or a meeple. Its details show at the top left and stay while the menu
## is closed. A building shows its stage, what it is missing, what it was given and what is on the way, what it
## stores, and its workers with their jobs. A meeple shows its job, what it carries and its way. The picked meeple
## is outlined and its way drawn; the picked building gets a box around it. The Jobs tab picks through here too.

## How near the mouse a meeple's body must be to be picked, in screen pixels.
const PICK_RADIUS := 16.0
## How often the details are read again, in seconds of real time.
const REFRESH_SECONDS := 0.25
const PICK_STATUS := "Left click a building or a meeple to inspect it. Esc or a right click stops."

@export var pick_button : Button
@export var hall_button : Button
@export var clear_button : Button
## In the readout: the name of what is picked, its details, and a button that lets go of it.
@export var title_label : Label
@export var details_label : Label
@export var close_button : Button

@export_group("Look")
@export var box_color := Color(1.0, 0.88, 0.35, 1.0)
@export var way_width := 3.0
@export var straight_color := Color(1.0, 1.0, 1.0, 1.0)
@export var route_color := Color(0.35, 0.85, 1.0, 1.0)
@export var road_color := Color(1.0, 0.7, 0.15, 1.0)
@export var held_color := Color(1.0, 0.2, 0.2, 1.0)
@export var target_color := Color(1.0, 1.0, 0.3, 1.0)

var _meeple : Meeple = null
var _building : Building = null
var _refresh_at := 0

func _ready() -> void:
	readout.hide()
	pick_button.toggled.connect(_on_pick_toggled)
	hall_button.pressed.connect(func() -> void: menu.say(inspect_hall()))
	clear_button.pressed.connect(clear)
	close_button.pressed.connect(clear)

func _exit_tree() -> void:
	clear()

func add_commands(console : DevConsole) -> void:
	console.add_command("inspect", "inspect [on/off/hall/clear]", "on: then left click a building or meeple to see what it is doing. hall: the Town Hall. clear: lets go.",
			_inspect_command, PackedStringArray(["on", "off", "hall", "clear"]))

## Shows what `meeple` is doing, outlines it and draws its way.
func inspect_meeple(meeple : Meeple) -> void:
	clear()
	_meeple = meeple
	_meeple.set_highlighted(true)
	_show()

## Shows what `building` is doing and draws a box around it.
func inspect_building(building : Building) -> void:
	clear()
	_building = building
	_show()

## Shows the Town Hall. Returns what it did.
func inspect_hall() -> String:
	var hall := TownHall.find_town_hall()
	if hall == null:
		return DevConsole.ERROR + "there is no Town Hall."
	inspect_building(hall)
	menu.look_at_spot(_spot_of(hall))
	return "Inspecting the Town Hall. Its details are at the top left."

## Lets go of what is picked and hides the details.
func clear() -> void:
	if _meeple != null:
		_meeple.set_highlighted(false)
	_meeple = null
	_building = null
	readout.hide()
	queue_redraw()

func let_go_of_mouse() -> void:
	pick_button.set_pressed_no_signal(false)

func world_input(event : InputEvent, at : Vector2) -> bool:
	if not pick_button.button_pressed:
		return false
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT:
		return false
	if click.pressed:
		var meeple := _meeple_at(at)
		var building := _building_at(at) if meeple == null else null
		if meeple != null:
			inspect_meeple(meeple)
		elif building != null:
			inspect_building(building)
	# The release too, so nothing in the game sees half a click.
	return true

func _process(_delta : float) -> void:
	if get_tree().paused:
		return
	if _building != null and (not is_instance_valid(_building) or _building.is_queued_for_deletion()):
		clear()
	if _meeple == null and _building == null:
		return
	if _meeple != null:
		# The worker panel shares the outline and takes it off when it closes.
		_meeple.set_highlighted(true)
	queue_redraw()
	if Time.get_ticks_msec() >= _refresh_at:
		_show()

func _show() -> void:
	_refresh_at = Time.get_ticks_msec() + int(REFRESH_SECONDS * 1000)
	var lines : PackedStringArray
	if _meeple != null:
		title_label.text = _meeple_title(_meeple)
		lines = _meeple_lines(_meeple)
	else:
		title_label.text = _building.display_name()
		lines = _building_lines(_building)
	details_label.text = "\n".join(lines)
	readout.show()
	queue_redraw()

func _draw() -> void:
	var px := 1.0 / get_global_transform_with_canvas().get_scale().x
	if _meeple != null and not _meeple.is_dead():
		var straight := PackedVector2Array()
		var route := PackedVector2Array()
		var road := PackedVector2Array()
		var held := PackedVector2Array()
		_meeple.add_way_lines(straight, route, road, held)
		for pair : Array in [[straight, straight_color], [route, route_color], [road, road_color]]:
			if not (pair[0] as PackedVector2Array).is_empty():
				draw_multiline(pair[0], pair[1], way_width * px)
		for at in held:
			draw_circle(at, 4.0 * px, held_color)
		draw_circle(_meeple.target(), 4.0 * px, target_color, false, 1.5 * px)
	if _building != null and is_instance_valid(_building):
		var to_here := get_global_transform().affine_inverse() * _building.get_global_transform()
		var rect := _building.get_rect()
		var corners := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y), rect.position])
		draw_polyline(to_here * corners, box_color, 2.0 * px)

# --- What the readout says ----------------------------------------------------------------------

func _meeple_title(meeple : Meeple) -> String:
	if meeple.is_dead():
		return "Meeple: dead"
	if is_instance_valid(meeple.workplace):
		return "Meeple: works at the %s" % meeple.workplace.display_name()
	return "Meeple: builder"

func _meeple_lines(meeple : Meeple) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("Job: %s" % (meeple.job.describe() if meeple.job != null else "nothing to do"))
	lines.append("Carrying: %s" % _drops_text(meeple.carried_drops()))
	lines.append("Way: %s" % meeple.way_state())
	var place := grid.path_queue_place(meeple)
	if place >= 0:
		lines.append("Route queue: %d of %d waiting" % [place + 1, grid.path_queue_size()])
	lines.append("Village food: %d%% (one bar for every meeple)" % roundi(GameState.hunger / GameState.MAX_HUNGER * 100.0))
	return lines

func _building_lines(building : Building) -> PackedStringArray:
	var lines := PackedStringArray()
	if building.is_coming_down():
		lines.append("Coming down for a move: %d drops still in it" % building.left_total())
	elif building.is_waiting_for_land():
		lines.append("Waiting for its land to be cleared")
	elif building.is_under_construction():
		lines.append("Being built: %d of %d stages done%s" % [building.built_stage() + 1, building.last_stage() + 1, ", PAUSED" if building.is_paused() else ""])
		lines.append("Next stage still needs: %s" % _amounts_text(building.next_stage_needs(), "nothing"))
		var missing := building.missing()
		if not missing.is_empty():
			lines.append("Missing, none to take: %s" % _amounts_text(missing, ""))
		lines.append("Given so far: %s" % _amounts_text(building.construction_state()["banked"], "nothing"))
		lines.append("On the way: %s" % _amounts_text(building.incoming(), "nothing"))
		lines.append("Builders bringing drops: %d" % _builders_bringing(building))
	else:
		lines.append("Finished")
	if building is TownHall:
		var hall := building as TownHall
		lines.append("Level %d of %d" % [hall.level(), hall.max_level()])
	if building is Hut and building.is_in_group(Building.COMPLETED_GROUP):
		var room := (building as Hut).meeple_capacity
		lines.append("Home for %d %s" % [room, "meeple" if room == 1 else "meeples"])
	if building is Storage and building.is_in_group(Building.COMPLETED_GROUP):
		var pile := building as Storage
		lines.append("Stores: %d of %d %s" % [pile.held(), pile.capacity(), pile.kind])
	if building is Silo and building.is_in_group(Building.COMPLETED_GROUP):
		lines.append("Adds %d to the food store's cap (now %d of %d food)" % [(building as Silo).food_capacity, Inventory.count("food"), Inventory.food_cap()])
	if building is Farm and building.is_in_group(Building.COMPLETED_GROUP):
		var farm := building as Farm
		var growth : Dictionary = farm.growth_state()
		var crop_name : String = Farm.Crop.find_key(farm.crop()).capitalize()
		lines.append("%s: ripe" % crop_name if farm.is_ripe() else "%s: %d of %d grown" % [crop_name, growth.get("growth", 0), farm.grow_stages()])
	if building is Barn:
		lines.append("Plots: %d farms and silos" % (building as Barn).plots.size())
	var workplace := building.worker_building()
	if workplace != null:
		lines.append("Workers: %d of %d wanted, %d %s" % [workplace.workers.size(), workplace.wanted_workers, workplace.worker_slots,
				"slot" if workplace.worker_slots == 1 else "slots"])
		for worker in workplace.workers:
			lines.append("  - %s" % (worker.job.describe() if worker.job != null else "nothing to do"))
	return lines

## How many builders are bringing drops to `site`, on the way to the drops or carrying them.
func _builders_bringing(site : Building) -> int:
	var count := 0
	for worker in JobSystem.workers:
		if worker.job is HaulJob and (worker.job as HaulJob).site == site:
			count += 1
	return count

## "3 wood, 2 stone", or `none` when there are none.
static func _amounts_text(amounts : Dictionary, none : String) -> String:
	var parts := PackedStringArray()
	for kind : String in amounts:
		if amounts[kind] > 0:
			parts.append("%d %s" % [amounts[kind], kind])
	return ", ".join(parts) if not parts.is_empty() else none

static func _drops_text(drops : Array) -> String:
	var amounts := {}
	for drop : ResourceDrop in drops:
		amounts[drop.kind] = amounts.get(drop.kind, 0) + 1
	return _amounts_text(amounts, "nothing")

# --- Picking ------------------------------------------------------------------------------------

## The living meeple whose body is nearest `at`, in Grid's space, within PICK_RADIUS. Null when there is none.
func _meeple_at(at : Vector2) -> Meeple:
	var best : Meeple = null
	var best_distance := PICK_RADIUS / get_global_transform_with_canvas().get_scale().x
	for meeple in grid.meeples():
		var distance := meeple.centre().distance_to(at)
		if distance < best_distance and not meeple.is_dead():
			best = meeple
			best_distance = distance
	return best

## The building whose picture or cells are under `at`, in Grid's space. When pictures overlap, the one in front.
func _building_at(at : Vector2) -> Building:
	var global := get_global_transform() * at
	var cell := grid.cell_at(global)
	var best : Building = null
	for child in grid.get_children():
		var building := child as Building
		if building == null or building.cells.is_empty() or building.is_queued_for_deletion() or building.texture == null:
			continue
		var local := building.to_local(global)
		var on_picture := building.get_rect().has_point(local) and building.is_pixel_opaque(local)
		if not on_picture and not (cell != null and cell.occupant == building):
			continue
		if best == null or building.global_position.y > best.global_position.y:
			best = building
	return best

## Where `building` stands, in Grid's space.
func _spot_of(building : Building) -> Vector2:
	return get_global_transform().affine_inverse() * building.global_position

func _on_pick_toggled(on : bool) -> void:
	if on:
		menu.take_mouse(self, PICK_STATUS)
	else:
		menu.release_mouse(self)

func _inspect_command(args : PackedStringArray) -> String:
	var word := args[0].to_lower() if not args.is_empty() else "on"
	match word:
		"hall":
			return inspect_hall()
		"clear":
			clear()
			return "Let go of what was inspected."
		"on":
			pick_button.button_pressed = true
			return "Left click a building or a meeple. Esc stops."
		"off":
			pick_button.button_pressed = false
			return "Clicks go to the game again. The details stay until: inspect clear"
	return DevConsole.ERROR + "say on, off, hall or clear."

extends DevTool
class_name ScenarioTools
## The Scenarios tab of the dev menu: ready-made test worlds (see DevScenarios), and the one that builds them.
##
## A press opens a scenario: the game you are in is saved first, as going back to the menu does, and a new game
## starts in the scenario's level. When that world is made, this tool builds the scenario in it with the game's
## own functions: TownHall.restore_level, Grid.place and Building.complete as a save does, Storage.add_stock,
## Inventory.add, CheatTools.give and Grid.spawn_meeple. Buildings go near the Town Hall, the nearest first, with
## a free cell around each, and the trees, rocks and bushes under them are cleared.
##
## A soak, started from the command line (-- --scenario=<id> --soak-minutes=<n>), prints a line every half minute
## and quits when the time is up, for the soak script (.github/ci/run_soak.sh).

## The order buildings are placed in, nearest the Town Hall first. Barns come first, as they need the most room.
## The statue comes late, so its tall picture does not hide the village. Farms and silos go last, around a barn.
const PLACE_ORDER : Array[String] = ["barn", "windmill", "stone_hut", "lumberjack", "miner", "small_hut",
		"wood_pile", "stone_pile", "statue", "farm", "silo"]
## How far from the Town Hall, in cells, buildings may go.
const SEARCH_CELLS := 40
const SOAK_REPORT_SECONDS := 30.0

@export var list : ScenarioList
## Says whether the open world is a scenario.
@export var now_label : Label

## When the soak started and ends, in milliseconds of real time. 0 when there is no soak.
var _soak_start := 0
var _soak_end := 0
var _soak_reports := 0
var _soak_frames := 0
var _lowest_fps := INF

func _ready() -> void:
	list.picked.connect(func(id : String) -> void: menu.say(open_scenario(id)))
	page.visibility_changed.connect(_show_now)
	if not DevScenarios.pending.is_empty():
		_build_pending.call_deferred()

func add_commands(console : DevConsole) -> void:
	console.add_command("scenario", "scenario [name]", "Opens a ready-made test world, like: scenario hall3. With no name it lists them all.",
			_scenario_command, DevScenarios.ids())

func _process(_delta : float) -> void:
	if _soak_end == 0:
		return
	var now := Time.get_ticks_msec()
	_soak_frames += 1
	# The first seconds are left out of the lowest FPS: the world was just made.
	if now - _soak_start > 5000:
		_lowest_fps = minf(_lowest_fps, Engine.get_frames_per_second())
	if now - _soak_start >= roundi(SOAK_REPORT_SECONDS * 1000.0) * (_soak_reports + 1):
		_soak_reports += 1
		print("Soak: %d s, %d meeples, %d FPS" % [(now - _soak_start) / 1000, JobSystem.workers.size(), Engine.get_frames_per_second()])
	if now >= _soak_end:
		print("Soak done: %d s, %d frames, %d meeples, lowest FPS %d" % [(now - _soak_start) / 1000, _soak_frames,
				JobSystem.workers.size(), 0 if _lowest_fps == INF else roundi(_lowest_fps)])
		_soak_end = 0
		get_tree().quit()

## Opens the scenario with `id`. The game you are in is saved first, unless it is a scenario too. Returns what it did.
func open_scenario(id : String) -> String:
	var scenario := DevScenarios.find(id)
	if scenario.is_empty():
		return DevConsole.ERROR + "there is no scenario \"%s\". Type scenario to see them all." % id
	if SceneFader.is_busy():
		return DevConsole.ERROR + "the screen is still changing. Try again in a moment."
	SaveGame.save_now()
	# Held still while the screen fades, as the pause menu's Retry does, so the old world does not run on the new stock.
	get_tree().paused = true
	DevScenarios.open(id)
	return "Opening %s." % DevScenarios.full_name(scenario)

## Builds `scenario` in the open world, which should be new. Returns what it did.
func build(scenario : Dictionary) -> String:
	var hall := TownHall.find_town_hall()
	if hall == null:
		return DevConsole.ERROR + "there is no Town Hall to build around."
	hall.restore_level(scenario["hall"])
	var spots := _spots_near(hall)
	var village : Dictionary = scenario["village"]
	var missed := PackedStringArray()
	var placed := 0
	for building_name in PLACE_ORDER:
		for i in range(village.get(building_name, 0)):
			if _place(_scene_named(building_name), spots):
				placed += 1
			else:
				missed.append(building_name.replace("_", " "))
	var fill : float = scenario.get("piles", 0.0)
	for pile : Storage in get_tree().get_nodes_in_group(Storage.GROUP):
		pile.add_stock(roundi(pile.capacity() * fill))
	var food : Variant = scenario.get("food", 0)
	var food_wanted : int = Inventory.food_cap() if food is String else food
	if food_wanted > Inventory.count("food"):
		Inventory.add("food", food_wanted - Inventory.count("food"))
	if scenario.get("remove_silo", false):
		var silos := get_tree().get_nodes_in_group(Silo.GROUP)
		if not silos.is_empty():
			(silos[0] as Silo).remove_building()
			placed -= 1
	var cheats := menu.find_tool(CheatTools) as CheatTools
	for kind in ["wood", "stone"]:
		if scenario.get(kind, 0) > 0 and cheats != null:
			cheats.give(kind, scenario[kind])
	_add_meeples(hall, scenario["meeples"] - JobSystem.workers.size())
	Inventory.mark_changed()
	var meeples := JobSystem.workers.size()
	var buildings := placed + 1
	var text := "%s is ready: %d %s, %d %s, %d food of %d." % [DevScenarios.full_name(scenario), meeples,
			"meeple" if meeples == 1 else "meeples", buildings, "building" if buildings == 1 else "buildings",
			Inventory.count("food"), Inventory.food_cap()]
	if not missed.is_empty():
		text += " No room for: " + ", ".join(missed)
	return text

func _build_pending() -> void:
	var scenario := DevScenarios.find(DevScenarios.pending)
	DevScenarios.pending = ""
	if scenario.is_empty():
		return
	var started := Time.get_ticks_msec()
	var text := build(scenario)
	menu.say(text)
	print("Dev scenario %s, built in %d ms. %s" % [scenario["id"], Time.get_ticks_msec() - started, text])
	GameState.toast("Dev scenario: " + DevScenarios.full_name(scenario))
	_show_now()
	if DevScenarios.soak_seconds > 0.0:
		_soak_start = Time.get_ticks_msec()
		_soak_end = _soak_start + roundi(DevScenarios.soak_seconds * 1000.0)
		DevScenarios.soak_seconds = 0.0

## Every grid spot within SEARCH_CELLS of the Town Hall, the nearest first.
func _spots_near(hall : TownHall) -> Array[Vector2i]:
	var middle := grid.coords_of(hall.cells[0])
	var distance := {}
	for dx in range(-SEARCH_CELLS, SEARCH_CELLS + 1):
		for dy in range(-SEARCH_CELLS, SEARCH_CELLS + 1):
			var coords := middle + Vector2i(dx, dy)
			var cell := grid.cell_at_coords(coords)
			if cell != null:
				distance[coords] = cell.position.distance_squared_to(hall.position)
	var spots : Array[Vector2i] = []
	spots.assign(distance.keys())
	spots.sort_custom(func(a : Vector2i, b : Vector2i) -> bool: return distance[a] < distance[b])
	return spots

func _scene_named(building_name : String) -> PackedScene:
	for scene in BuildMenu.BUILDINGS:
		if scene.resource_path.get_file().get_basename() == building_name:
			return scene
	return null

## Puts a finished building of `scene` at the first of `spots` it fits, or in a barn's plot area for a farm or a
## silo. False when there is no room.
func _place(scene : PackedScene, spots : Array[Vector2i]) -> bool:
	if scene == null:
		return false
	var building : Building = scene.instantiate()
	var cells : Array[Cell] = []
	if building is BarnPlot:
		cells = _plot_cells(building as BarnPlot)
	else:
		for coords in spots:
			cells = _fits(building, coords)
			if not cells.is_empty():
				break
	if cells.is_empty():
		building.free()
		return false
	var land : Array[Cell] = cells.duplicate()
	if building is Barn:
		land.append_array((building as Barn).area_at(grid, cells[0]))
	_clear_land(land)
	building.build_order = JobSystem.next_build_order()
	grid.place(building, cells)
	if building is Barn:
		(building as Barn).restore_plot_area()
	elif building is BarnPlot:
		(building as BarnPlot).join_barn_at(cells)
	building.complete()
	return true

## The cells `building` would stand on at `coords`, when they and a barn's plot area are open land with a free cell
## around them. Empty when it does not fit there.
func _fits(building : Building, coords : Vector2i) -> Array[Cell]:
	var origin := grid.cell_at_coords(coords)
	var offsets : Array[Vector2i] = []
	for row in range(building.footprint_depth):
		for i in range(building.footprint):
			offsets.append(Vector2i(i, row))
	var cells := grid.cells_at_offsets(origin, offsets)
	if cells.size() != offsets.size():
		return []
	var land : Array[Cell] = cells.duplicate()
	if building is Barn:
		var area := (building as Barn).area_at(grid, origin)
		if area.size() != (building as Barn).plot_offsets.size():
			return []
		land.append_array(area)
	for cell in land:
		if not _is_open(cell):
			return []
	for cell in grid.cells_next_to(land):
		if cell.occupant is Building or cell.kept_for != null:
			return []
	return cells

## A cell a barn has room for `plot` on, or none.
func _plot_cells(plot : BarnPlot) -> Array[Cell]:
	for barn : Barn in get_tree().get_nodes_in_group(Barn.GROUP):
		if not barn.has_room_for(plot):
			continue
		for cell in barn.plot_area():
			var cells : Array[Cell] = [cell]
			if plot.can_place_at(grid, cells):
				return cells
	return []

## Land with no building on it and kept for no barn. A tree, rock or bush may stand there: it is cleared.
static func _is_open(cell : Cell) -> bool:
	return (cell.occupant == null or cell.occupant is Standing) and cell.kept_for == null

func _clear_land(cells : Array[Cell]) -> void:
	for cell in cells:
		if cell.occupant is Standing:
			grid.wake(cell.occupant as Standing).remove_now()

## Adds `count` meeples on the ground in a circle around the Town Hall's door, wider the more there are.
func _add_meeples(hall : TownHall, count : int) -> void:
	var door := hall.position + Hut.DOOR_OFFSET
	var spread := grid.area_size(2) + grid.area_size(1) * sqrt(maxf(count, 0.0)) * 0.6
	for i in range(count):
		var at := door
		for attempt in range(8):
			var spot := door + Vector2.from_angle(randf() * TAU) * spread * sqrt(randf())
			if grid.cell_at(grid.to_global(spot)) != null:
				at = spot
				break
		grid.spawn_meeple(at)

func _show_now() -> void:
	if SaveGame.is_scenario():
		now_label.text = "You are in a test world, from a scenario or a dev slot. It is never saved over your real save."
	else:
		now_label.text = "You are in a normal game. Opening a scenario saves it first."

func _scenario_command(args : PackedStringArray) -> String:
	if not args.is_empty():
		return open_scenario(args[0])
	var lines := PackedStringArray(["Type scenario and a name, like: scenario hall3"])
	for scenario in DevScenarios.SCENARIOS:
		lines.append("  %s: %s" % [scenario["id"], scenario["about"]])
	return "\n".join(lines)

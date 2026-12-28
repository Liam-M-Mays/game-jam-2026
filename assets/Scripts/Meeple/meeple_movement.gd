extends RefCounted
class_name Meeple
## One meeple as plain data. Grid owns it, ticks it once a frame and gives it one canvas item to draw on.
## Positions are in Grid's space, apart from `global_position`.

const WANDER_ATTEMPTS := 8
const CARRY_FRAMES := { "wood": 2, "stone": 4 }
const CARRY_HEAD_OFFSET := -0.5
const DOUBLE_CARRY_FRAMES := { "wood": 3, "stone": 5 }
const DOUBLE_CARRY_HEAD_OFFSET := -1.0
const SORT_BIAS := Vector2(0, 3)
const IDLE_CHECK_INTERVAL := 0.5
const WANDER_JITTER := Vector2(12, 6)
const FEET_OFFSET := Vector2(0, 1)
## How fast it moves over to the right of its way, or to its own spot as it stands, in Grid's space a second.
const LANE_SPEED := 60.0
## From the middle of a cell to where a meeple is drawn with its feet on the middle of the road there.
const ROAD_MIDDLE := Vector2(-5, -10)
## A straight way over open ground alone.
const ON_GRASS : PackedByteArray = [WalkGrid.OPEN]
const TOPPLE_REBOUND := 0.2
const TOPPLE_REBOUND_TIME := 0.08
## How fast the bounce clock runs per second of game time. The jam's bounce ran this fast at speed x1.
const BOUNCE_RATE := 1000.0 / 60.0
## A standing meeple only redraws when its stretch moves by this much, so it costs no call most frames.
const STAND_STRETCH_STEP := 0.01

var grid : Grid
var job : Job
## The building this meeple works for. Null for a builder, who takes only the player's jobs.
var workplace : Building
var position : Vector2
## A box around the rest of its way, in Grid's space, so Grid asks only the meeples near a new base to make way.
var way_box := Rect2()
var global_position : Vector2:
	get:
		return grid.to_global(position)

var _look : MeepleLook
var _item : RID
## Two canvas items behind `_item` that draw the outline, while the meeple is highlighted. Empty otherwise.
var _outline : Array[RID] = []
var _frame := 0
var _head_offset := 0.0
var _body_color := Color.from_hsv(randf(), 0.8, 0.9)
var _rotation := 0.0
var _stretch := 1.0
var _bounce := 0.0
var _target : Vector2
## The way to `_target`: the points to walk to in turn, the last one `_target`, and for each, what it walks
## over on the way to it (see WalkGrid). Empty when it walks straight to `_target` over open ground, which is most trips.
var _path := PackedVector2Array()
var _path_ground := PackedByteArray()
## How many times faster it walks on each kind of ground: the walk grid's speeds when the way was found.
var _speeds := PackedFloat32Array()
var _path_i := 0
## The cell of the goal the path was asked for, so asking again for a goal in the same cell keeps the path.
var _goal_cell := WalkGrid.NOWHERE
## True while it waits in Grid's queue for a route. Until then it walks straight to the target when
## no building is in the way.
var _waiting := false
## True while it waits for a route and a building is in the way. It stands still.
var _hold := false
var _stop_cells : Array[Cell] = []
## How close to its target a meeple must be before it can stand on one of `_stop_cells`.
var _stop_reach := -1.0
var _wandering := false
var _wander_home : Vector2
var _wander_pause := 0.0
var _wander_building : Building = null
var _idle_check := 0.0
var _dead_time := -1.0
## Set by a job when this meeple did some work this frame, so Population can ask whether it dies of hunger.
var _worked := false
## Where it is drawn, away from `position`: a little to the right of its way, so two that meet pass each other. Each
## meeple keeps its own distance, so a group going the same way spreads out.
var _lane := Vector2.ZERO
var _lane_goal := Vector2.ZERO
## Its own distance to the right as it walks, and its own spot as it stands.
var _keep_right := 0.0
var _own_spot := Vector2.ZERO
var _feet : Vector2
var _arm : Vector2
var _lying := 0.0
var _fall_from := 0.0

func _init(owner : Grid, look : MeepleLook, at : Vector2) -> void:
	grid = owner
	_look = look
	position = at
	_target = at
	_bounce = randf() * TAU / look.stretch_speed
	_keep_right = look.keep_right + randf() * look.spread
	_own_spot = Vector2.from_angle(randf() * TAU) * randf() * look.spread * Vector2(1.0, 0.5)
	_lane = _own_spot
	_lane_goal = _own_spot
	_box_way()
	_item = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(_item, owner.get_canvas_item())
	RenderingServer.canvas_item_set_z_index(_item, look.z_index)
	carry()
	_show()

func body_color() -> Color:
	return _body_color

## Gives the meeple back the colour it had in a save.
func restore_body_color(color : Color) -> void:
	_body_color = color
	_redraw()

## Frees the canvas item. Grid calls this when it leaves the game.
func free_item() -> void:
	set_highlighted(false)
	if _item.is_valid():
		RenderingServer.free_rid(_item)
	_item = RID()

## Outlines the meeple, the way a selected building is outlined. Only the few meeples this is on pay for it.
func set_highlighted(on : bool) -> void:
	if on == not _outline.is_empty() or (on and not _item.is_valid()):
		return
	if not on:
		for item in _outline:
			RenderingServer.free_rid(item)
		_outline.clear()
		return
	for i in range(2):
		var item := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(item, _item)
		RenderingServer.canvas_item_set_draw_behind_parent(item, true)
		_outline.append(item)
	_redraw()

## Walks to `world_pos`, around buildings. It stops there, or as soon as it stands on one of `stop_cells`.
func move_to(world_pos : Vector2, stop_cells : Array[Cell] = []) -> void:
	_stop_cells = stop_cells
	_walk_to(grid.to_local(world_pos) + SORT_BIAS)
	_stop_reach = -1.0
	for cell in stop_cells:
		_stop_reach = maxf(_stop_reach, _target.distance_to(cell.position) + grid.cell_reach())

func stop() -> void:
	_target = position
	_stop_cells = []
	_stop_reach = -1.0
	_clear_path()
	_waiting = false
	_hold = false
	_goal_cell = WalkGrid.NOWHERE
	_box_way()

## Sets `to`, in Grid's space, as the target, and finds the way there: straight when nothing could be
## quicker, else from Grid's queue. A goal in the same cell as before keeps the way.
func _walk_to(to : Vector2) -> void:
	var walk := grid.walk
	if walk == null:
		_target = to
		_clear_path()
		_waiting = false
		return
	to = walk.world_point(to)
	var cell := walk.cell_of(to)
	if cell == _goal_cell and (_waiting or _path_i < _path.size() or _target.distance_to(position) > 1.0):
		_target = to
		if _path_i < _path.size():
			_path[_path.size() - 1] = to
		_box_way()
		return
	_goal_cell = cell
	_target = to
	_clear_path()
	var straight := walk.straight_way(position, to)
	if straight["ground"] != ON_GRASS:
		_take_way(straight)
	_hold = straight["ground"].has(WalkGrid.BUILDING) or straight["ground"].has(WalkGrid.WATER)
	if walk.may_find_quicker(position, to, walk.line_time(position, to)):
		if not _waiting:
			_waiting = true
			grid.queue_path(self)
	else:
		_waiting = false
		_hold = false
	_box_way()
	_turn()

## Walks the way `way` that the walk grid found. See WalkGrid.find_route.
func _take_way(way : Dictionary) -> void:
	_path = way["points"]
	_path_ground = way["ground"]
	_speeds = grid.walk.speeds
	_path_i = 0

func _clear_path() -> void:
	_path = PackedVector2Array()
	_path_ground = PackedByteArray()
	_path_i = 0

## Moves to the right-hand side of the way it now walks.
func _turn() -> void:
	var ahead := (_path[_path_i] if _path_i < _path.size() else _target) - position
	if ahead.length_squared() <= 1.0:
		return
	_lane_goal = Vector2(-ahead.y, ahead.x).normalized() * _keep_right
	if _path_i < _path.size() and _path_ground[_path_i] >= WalkGrid.ROAD:
		_lane_goal = _lane_goal * _look.road_share + ROAD_MIDDLE

## Grid calls this when this meeple's turn in the route queue comes. One that got there walking
## straight meanwhile needs none. Returns true when it searched for a route.
func find_path() -> bool:
	if not _waiting or _dead_time >= 0.0:
		return false
	_waiting = false
	_hold = false
	if _target.distance_to(position) <= 1.0:
		return false
	_take_way(grid.walk.find_route(position, _target))
	_box_way()
	_turn()
	return true

## Sets `way_box` around the meeple, its target and the points of its way still ahead.
func _box_way() -> void:
	var box := Rect2(position, Vector2.ZERO).expand(_target)
	for k in range(_path_i, _path.size()):
		box = box.expand(_path[k])
	way_box = box.grow(1.0)

## True once it has died. It lies on the ground a moment before it is gone.
func is_dead() -> bool:
	return _dead_time >= 0.0

## The middle of its body, in Grid's space. The dev tools pick a meeple by it.
func centre() -> Vector2:
	return position + _lane + _look.offset * _look.scale

## Adds the legs of its way still ahead to the dev tools' lines, two points a leg: to `straight` when
## it walks straight with no route, to `route` or `road` for the legs of a route, off or along a road.
## One waiting for a route where the line is blocked adds its position to `held`. One standing adds nothing.
func add_way_lines(straight : PackedVector2Array, route : PackedVector2Array, road : PackedVector2Array,
		held : PackedVector2Array) -> void:
	if _dead_time >= 0.0:
		return
	if _hold:
		held.append(position)
		return
	if _target.distance_to(position) <= 1.0:
		return
	var from := position
	for k in range(_path_i, _path.size()):
		var lines := road if _path_ground[k] >= WalkGrid.ROAD else route
		lines.append(from)
		lines.append(_path[k])
		from = _path[k]
	if _path_i >= _path.size():
		straight.append(position)
		straight.append(_target)

## Where it is going, in Grid's space: the end of its way.
func target() -> Vector2:
	return _target

## What it is doing with its way, in a few words, for the dev tools.
func way_state() -> String:
	if _dead_time >= 0.0:
		return "dead"
	if _hold:
		return "holding: waiting for a route, a building or water is in the way"
	if _target.distance_to(position) <= 1.0:
		return "wandering, standing" if _wandering else "standing"
	var doing := "wandering" if _wandering else "walking"
	if _waiting:
		return doing + " straight while it waits for a route"
	if _path_i >= _path.size():
		return doing + " straight, no route needed"
	var over := ""
	if _path_ground[_path_i] == WalkGrid.BUILDING:
		over = " through a building"
	elif _path_ground[_path_i] == WalkGrid.WATER:
		over = " through water"
	elif _path_ground[_path_i] >= WalkGrid.ROAD:
		over = " on a road"
	return "%s a route%s, %d of %d points left" % [doing, over, _path.size() - _path_i, _path.size()]

## Asks for a new way to the same target, after a building was put in the way.
func _find_new_way() -> void:
	_goal_cell = WalkGrid.NOWHERE
	_walk_to(_target)

## Grid calls this when a building is placed, with a box around it in Grid's space. A meeple standing about on it
## walks off, and one whose way crosses it finds a new way. One still waiting for a route stops walking
## straight until its route comes.
func make_way(box : Rect2) -> void:
	if _dead_time >= 0.0:
		return
	if job == null and has_arrived():
		if not grid.walk.is_open(position):
			_walk_to(grid.walk.open_point(position))
		return
	if not _way_crosses(box):
		return
	if _waiting:
		_clear_path()
		_hold = true
		_box_way()
	elif not has_arrived():
		_find_new_way()

## True when a leg of the way still ahead passes through `box` and through a building. With no path,
## the way is the straight line to the target.
func _way_crosses(box : Rect2) -> bool:
	var from := position
	for k in range(_path_i, _path.size()):
		if _leg_crosses(box, from, _path[k]):
			return true
		from = _path[k]
	return _path_i >= _path.size() and _leg_crosses(box, position, _target)

func _leg_crosses(box : Rect2, from : Vector2, to : Vector2) -> bool:
	return box.intersects(Rect2(from, Vector2.ZERO).expand(to).grow(1.0)) and not grid.walk.clear_line(from, to)

## True at the target, or on one of the cells `move_to` gave. It looks up the cell only when the meeple
## is near enough to be on one, because that lookup is the cost of thousands of walking meeples.
func has_arrived() -> bool:
	var distance := _target.distance_to(position)
	if distance <= 1:
		return true
	if distance <= _stop_reach and grid.cell_at(global_position) in _stop_cells:
		stop()
		return true
	return false

func abandon_job() -> void:
	JobSystem.requeue(job, self)
	job = null
	stop()
	JobSystem.worker_freed(self)

## True when a player's job may take this meeple: it is an alive builder with no job, or one carrying
## a loose drop to a pile, or one walking to an extra haul (see HaulJob.gives_way). The player's job comes first.
func is_free() -> bool:
	return _dead_time < 0.0 and workplace == null and (job == null or job is StoreJob or (job is HaulJob and (job as HaulJob).gives_way()))

## Starts `new_job`. JobSystem calls this when it matches the two. A builder on a store trip or an extra haul drops it.
func take_job(new_job : Job) -> void:
	if job != null:
		job.abort(self)
		if job is HaulJob and (job as HaulJob).gives_way():
			JobSystem.give_back(job as HaulJob)
	job = new_job
	_wandering = false
	job.start(self)

## Lets go of an extra haul whose drop it has not picked up, so a newly placed site gets the builder and the stock.
func drop_extra_haul() -> void:
	var haul := job as HaulJob
	haul.abort(self)
	job = null
	JobSystem.give_back(haul)
	stop()
	JobSystem.worker_freed(self)

## Sends a worker back to being a builder. Its building's remove arrow calls this.
func leave_workplace() -> void:
	if job != null:
		job.abort(self)
	job = null
	workplace = null
	stop()
	JobSystem.worker_freed(self)

func die() -> void:
	VillageAudio.play(&"hurt", global_position)
	_clear_path()
	_waiting = false
	if job != null and (workplace != null or job is StoreJob):
		job.abort(self)
	elif job != null:
		JobSystem.requeue(job, self)
	job = null
	if workplace != null:
		workplace.lose_worker(self)
	JobSystem.remove_worker(self)
	_stretch = 1.0
	position += _lane
	_lane = Vector2.ZERO
	_arm = FEET_OFFSET * _look.scale
	_feet = position + _arm.rotated(_rotation)
	_fall_from = _rotation
	_lying = (1.0 if randf() < 0.5 else -1.0) * PI * 0.5
	_dead_time = 0.0

## The drops in its hands, so a save keeps them with its job and not on the ground.
func carried_drops() -> Array[ResourceDrop]:
	return job.carried() if job != null else []

func carry(kind := "", amount := 1) -> void:
	if amount >= 2 and DOUBLE_CARRY_FRAMES.has(kind):
		_frame = DOUBLE_CARRY_FRAMES[kind]
		_head_offset = DOUBLE_CARRY_HEAD_OFFSET
	else:
		_frame = CARRY_FRAMES.get(kind, 0)
		_head_offset = CARRY_HEAD_OFFSET if CARRY_FRAMES.has(kind) else 0.0
	_redraw()

func _redraw() -> void:
	_look.draw(_item, _body_color, _frame, _head_offset)
	if not _outline.is_empty():
		_look.draw_outline(_outline, _body_color, _frame, _head_offset)

## Moves, works and draws for one frame. Returns false once a dead meeple has faded out and freed its item.
func tick(delta : float) -> bool:
	if _dead_time >= 0.0:
		return _tick_dead(delta)
	_bounce += delta * BOUNCE_RATE
	var moving := not has_arrived() and not _hold
	if moving:
		# Along the path, faster on a road, or straight to the target when there is no path. Not a
		# function of its own, because thousands of meeples do this every frame.
		var distance := delta * (_look.wander_speed if _wandering else _look.speed)
		if _path_i < _path.size():
			var next := _path[_path_i]
			var ground := _path_ground[_path_i]
			if ground != WalkGrid.OPEN:
				distance *= _speeds[ground]
			position = position.move_toward(next, distance)
			if position.distance_to(next) <= 1.0:
				_path_i += 1
				_turn()
		else:
			position = position.move_toward(_target, distance)
		if _lane != _lane_goal:
			_lane = _lane.move_toward(_lane_goal, delta * LANE_SPEED)
		_stretch = 1 + sin(_bounce * _look.stretch_speed) * _look.y_stretch
		_rotation = deg_to_rad(sin(_bounce * _look.wobble_speed) * _look.wobble)
		_show()
	else:
		var stretch := 1 + snappedf(sin(_bounce * _look.stretch_speed) * _look.y_stretch * 0.5, STAND_STRETCH_STEP)
		if stretch != _stretch or _rotation != 0.0 or _lane != _own_spot:
			_lane_goal = _own_spot
			_lane = _lane.move_toward(_own_spot, delta * LANE_SPEED)
			_stretch = stretch
			_rotation = 0.0
			_show()
	_work(delta)
	return true

func _show() -> void:
	var scale := Vector2(_look.scale.x, _look.scale.y * _stretch)
	RenderingServer.canvas_item_set_transform(_item, Transform2D(_rotation, scale, 0.0, position + _lane))

func _tick_dead(delta : float) -> bool:
	_dead_time += delta
	var fall_end := _look.topple_time + TOPPLE_REBOUND_TIME * 2
	if _dead_time - delta <= fall_end:
		_rotation = _topple_angle(minf(_dead_time, fall_end))
		position = _feet - _arm.rotated(_rotation)
		_show()
	var fade := (_dead_time - fall_end - _look.corpse_linger) / _look.fade_time
	if fade >= 1.0:
		free_item()
		return false
	if fade > 0.0:
		RenderingServer.canvas_item_set_modulate(_item, Color(1, 1, 1, 1.0 - fade))
	return true

func _topple_angle(t : float) -> float:
	var rebound := _lying - signf(_lying) * TOPPLE_REBOUND
	if t < _look.topple_time:
		var x := t / _look.topple_time
		return lerpf(_fall_from, _lying, x * x)
	t -= _look.topple_time
	if t < TOPPLE_REBOUND_TIME:
		return lerpf(_lying, rebound, sin(t / TOPPLE_REBOUND_TIME * PI * 0.5))
	t -= TOPPLE_REBOUND_TIME
	return lerpf(rebound, _lying, 1.0 - cos(minf(t / TOPPLE_REBOUND_TIME, 1.0) * PI * 0.5))

func _work(delta : float) -> void:
	if job == null:
		job = _ask_for_work(delta)
		if job == null:
			_wander(delta)
			return
		_wandering = false
		job.start(self)
	if job.update(self, delta):
		if workplace == null:
			if not job is StoreJob:
				JobSystem.finish(job)
			JobSystem.worker_freed(self)
		job = null
	if _worked:
		_worked = false
		Population.after_work(self)

## A job calls this after each action: a hit on a tree, rock or bush, a farm harvest, a delivery to a site.
func did_work() -> void:
	_worked = true

## A worker asks its building for the next task at most every IDLE_CHECK_INTERVAL. A builder with
## nothing to do looks as often for a loose drop to carry to a pile.
func _ask_for_work(delta : float) -> Job:
	_idle_check -= delta
	if _idle_check > 0.0:
		return null
	# A little more or less each time, so workers who started together do not all ask in the same frame.
	_idle_check = IDLE_CHECK_INTERVAL * randf_range(0.5, 1.5)
	if workplace == null:
		return Storage.find_trip(self)
	return workplace.find_work(self)

func _wander(delta : float) -> void:
	if not has_arrived():
		return
	if not _wandering:
		_wandering = true
		_wander_home = position
		_wander_building = _nearest_building()
		_wander_pause = randf_range(_look.wander_pause_min, _look.wander_pause_max)
	_wander_pause -= delta
	if _wander_pause > 0:
		return
	_wander_pause = randf_range(_look.wander_pause_min, _look.wander_pause_max)
	if workplace != null:
		_wander_building = _work_area_building()
	elif not is_instance_valid(_wander_building) or randf() < _look.building_hop_chance:
		_wander_building = _pick_building()
	_stop_cells = []
	_stop_reach = -1.0
	if _wander_building != null:
		var spot = _spot_near(_wander_building)
		if spot != null:
			_walk_to(spot)
			return
	for i in range(WANDER_ATTEMPTS):
		var spot := _wander_home + Vector2.from_angle(randf() * TAU) * randf_range(_look.wander_radius * 0.25, _look.wander_radius)
		if grid.cell_at(grid.to_global(spot)) != null and _can_stand(spot):
			_walk_to(spot)
			return

## A spot around `building` to wander to: one in a straight line if it finds one, else the nearest,
## which it walks to around the buildings in the way.
func _spot_near(building : Building):
	var cells := grid.cells_around(building, _look.wander_ring)
	cells.shuffle()
	var fallback = null
	var fallback_dist := INF
	for i in range(mini(cells.size(), WANDER_ATTEMPTS)):
		var jitter := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * WANDER_JITTER
		var spot : Vector2 = cells[i].position + jitter
		if not _can_stand(spot):
			continue
		if grid.walk == null or grid.walk.clear_line(position, spot):
			return spot
		var dist := position.distance_squared_to(spot)
		if dist < fallback_dist:
			fallback_dist = dist
			fallback = spot
	return fallback

func _can_stand(spot : Vector2) -> bool:
	return grid.walk == null or grid.walk.is_open(spot)

## The building a worker with nothing to do stays near: its workplace, or for a barn, the barn or one of its farms and silos.
func _work_area_building() -> Building:
	if workplace is Barn and randf() < 0.5:
		var plots := (workplace as Barn).plots.filter(func(p : BarnPlot) -> bool: return is_instance_valid(p))
		if not plots.is_empty():
			return plots.pick_random()
	return workplace

func _nearest_building() -> Building:
	var best : Building = null
	var best_dist := INF
	for building in grid.get_tree().get_nodes_in_group(Building.COMPLETED_GROUP):
		var dist := global_position.distance_squared_to(building.global_position)
		if dist < best_dist:
			best_dist = dist
			best = building
	return best

func _pick_building() -> Building:
	var buildings := grid.get_tree().get_nodes_in_group(Building.COMPLETED_GROUP)
	if buildings.is_empty():
		return null
	var weights : Array[float] = []
	var total := 0.0
	for building in buildings:
		var steps := global_position.distance_to(building.global_position) / 100.0
		var weight := 1.0 / (1.0 + steps * steps)
		weights.append(weight)
		total += weight
	var roll := randf() * total
	for i in range(buildings.size()):
		roll -= weights[i]
		if roll <= 0.0:
			return buildings[i]
	return buildings.back()

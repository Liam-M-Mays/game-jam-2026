extends RefCounted
class_name WalkGrid
## Where meeples can walk, how fast, and the routes they take. Grid owns one, as `walk`.
##
## It works in whole grid cells. Every cell is open ground, a building, water or a kind of road, and each of those
## has one number: how many times faster than on open ground a meeple walks there (see `speeds`). That number is
## also its cost: a cell walked at a third of the speed counts three times as long. So a route is simply the
## quickest way, a building or water is walked through only when going around takes longer, and nothing can wall meeples in.
##
## A trip is straight when no other way is quicker. Otherwise it is searched on the cells and pulled straight
## wherever that is no slower. Roads are a small graph of their own as well, so a long trip finds one that is
## some way off without a search of all the ground between.
##
## The public functions take and give Grid's space. Inside, a point is often in cells: x and y are its cell
## and how far into it, so the leaning cells are upright squares and a straight line stays straight.

## What is on a cell. A road's byte is ROAD plus its kind.
const OPEN := 0
const BUILDING := 1
const WATER := 2
const ROAD := 3
## Off the world.
const NONE := 255
## The cost the search gives open ground. Below 1 the search trusts its guess of what is left more: it is much
## faster and a little less exact, and pulling the way straight hides that.
const WEIGHT := 0.8
## Roads join the roads left, right, above and below, as RoadLayer draws them.
const ROAD_LINKS : Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## The side of a bucket of road cells, in cells, for finding the nearest road.
const ROAD_BUCKET := 8
## How far from the start and from the goal a trip looks for a road, in cells.
const ROAD_REACH := 12.0
## How many rings of cells a search for the nearest open cell looks through.
const OPEN_RINGS := 8
## A cell that is not anywhere.
const NOWHERE := Vector2i(-1000000, -1000000)

## How many times faster than on open ground a meeple walks, by what is on the cell: OPEN, BUILDING, WATER, then
## each kind of road. A meeple keeps a reference to read as it walks.
var speeds := PackedFloat32Array([1.0, 1.0, 1.0])
## Goes up by one whenever a building or a road comes or goes, so the dev tools know to draw the walk map again.
var changes := 0

## The speed of the fastest kind of road, or 1.
var _fastest := 1.0
var _size := 0
## From Grid's space to cells, and back.
var _to_cells : Transform2D
var _from_cells : Transform2D
## One cell's width in Grid's space.
var _cell_length := 1.0
## What is on each cell, row by row.
var _on := PackedByteArray()
var _astar := AStarGrid2D.new()
## The runs of cells side by side in each row, and the part of the world each run is in. Two parts that do not
## touch, as on the giant, have no way between them.
var _row_runs := PackedInt32Array()
var _run_a := PackedInt32Array()
var _run_b := PackedInt32Array()
var _run_part := PackedInt32Array()
var _road_graph := AStar2D.new()
var _road_buckets : Dictionary[Vector2i, Array] = {}
var _road_groups_dirty := true
## The middles of the road cells in each bucket, by the group of joined roads they are in, for finding the nearest
## road. Made again, when asked for, after a road comes or goes.
var _road_spots : Dictionary[Vector2i, Dictionary] = {}

## Makes the walk grid of a world whose cells are at `cells`, on a grid `grid_size` cells wide whose cells are
## drawn at `cell_scale`. Meeples walk through buildings at `building_speed` times their speed.
func build(cells : Array[Vector2i], grid_size : int, cell_scale : Vector2, building_speed : float) -> void:
	_size = grid_size
	speeds[BUILDING] = building_speed
	var step := Vector2(Grid.CELL_STEP) * cell_scale
	_from_cells = Transform2D(Vector2(step.x, 0.0), Vector2(-Grid.ROW_LEAN * cell_scale.x, step.y), Vector2.ZERO)
	_from_cells = _from_cells.translated_local(Vector2(-0.5, -0.5))
	_to_cells = _from_cells.affine_inverse()
	_cell_length = step.x
	_on.resize(_size * _size)
	_on.fill(NONE)
	for at in cells:
		_on[at.x + at.y * _size] = OPEN
	_find_parts()
	_astar.region = Rect2i(0, 0, _size, _size)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	_astar.fill_solid_region(_astar.region, true)
	_astar.fill_weight_scale_region(_astar.region, WEIGHT)
	for row in range(_size):
		for run in range(_row_runs[row], _row_runs[row + 1]):
			_astar.fill_solid_region(Rect2i(_run_a[run], row, _run_b[run] - _run_a[run], 1), false)

## Puts water on the cells that have it in `cells` (see Water.cells). Meeples wade at `speed` times their speed.
func add_water(cells : PackedByteArray, speed : float) -> void:
	speeds[WATER] = speed
	for i in range(cells.size()):
		if cells[i] != Water.DRY:
			_set_on(Vector2i(i % _size, i / _size), WATER)
	changes += 1

## Works out which roads are joined, so the first trips after loading do not wait for it.
func finish_load() -> void:
	_group_roads()

## Puts the building `obj` on its cells. Grid calls this when it places one that meeples walk around.
func add_building(obj : GridObject) -> void:
	for cell in obj.cells:
		_set_on(cell_of(cell.position), BUILDING)
	changes += 1

## Takes `obj` off its cells again. Grid calls this when it lifts a building.
func remove_building(obj : GridObject) -> void:
	for cell in obj.cells:
		var at := cell_of(cell.position)
		if on(at) == BUILDING:
			_set_on(at, OPEN)
	changes += 1

## Adds a kind of road that meeples walk `speed` times faster on. Kinds are numbered from 0 in the order they
## are added. Grid adds each kind the first time it is used.
func add_road_kind(speed : float) -> void:
	speeds.append(maxf(speed, Road.MIN_SPEED))
	var fastest := maxf(_fastest, speed)
	if fastest == _fastest:
		return
	_fastest = fastest
	for id in _road_graph.get_point_ids():
		_road_graph.set_point_weight_scale(id, _fastest / speeds[_on[id]])

## Lays a road of kind `kind` on the cell at `coords`, or takes its road up when `kind` is -1.
func set_road(coords : Vector2i, kind : int) -> void:
	var id := coords.x + coords.y * _size
	_set_on(coords, ROAD + kind if kind >= 0 else OPEN)
	changes += 1
	if kind >= 0 and _road_graph.has_point(id):
		_road_graph.set_point_weight_scale(id, _fastest / speeds[ROAD + kind])
		return
	var bucket := Vector2i(floori(coords.x / float(ROAD_BUCKET)), floori(coords.y / float(ROAD_BUCKET)))
	if kind >= 0:
		_road_graph.add_point(id, _middle(coords), _fastest / speeds[ROAD + kind])
		for link in ROAD_LINKS:
			if _has_road(coords + link):
				var next := coords + link
				_road_graph.connect_points(id, next.x + next.y * _size)
		if not _road_buckets.has(bucket):
			_road_buckets[bucket] = []
		_road_buckets[bucket].append(coords)
	elif _road_graph.has_point(id):
		_road_graph.remove_point(id)
		_road_buckets[bucket].erase(coords)
		if _road_buckets[bucket].is_empty():
			_road_buckets.erase(bucket)
	_road_groups_dirty = true

# ------------------------------------------------------------------------------------------------ questions

## The cell that `at` is in.
func cell_of(at : Vector2) -> Vector2i:
	return Vector2i((_to_cells * at).floor())

## What is on the cell at `coords`: OPEN, BUILDING, WATER, ROAD plus a kind, or NONE.
func on(coords : Vector2i) -> int:
	if coords.x < 0 or coords.y < 0 or coords.x >= _size or coords.y >= _size:
		return NONE
	return _on[coords.x + coords.y * _size]

## True when a meeple may stand and wait at `at`: on the world and not in a building or in water.
func is_open(at : Vector2) -> bool:
	var here := on(cell_of(at))
	return here != BUILDING and here != WATER and here != NONE

## The point nearest `at` where a meeple may stand and wait: `at` itself, or a spot just inside the nearest open
## cell. `at` when there is none near.
func open_point(at : Vector2) -> Vector2:
	return at if is_open(at) else _nearest_point(at, false)

## The point nearest `at` that is on the world.
func world_point(at : Vector2) -> Vector2:
	return at if on(cell_of(at)) != NONE else _nearest_point(at, true)

## True when the straight line from `from` to `to` crosses no building or water and stays on the world.
func clear_line(from : Vector2, to : Vector2) -> bool:
	for run in _line(from, to):
		var here := int(run.y)
		if here == BUILDING or here == WATER or here == NONE:
			return false
	return true

## How long the straight line from `from` to `to` takes to walk, as the length of open ground that takes as
## long. INF when it leaves the world.
func line_time(from : Vector2, to : Vector2) -> float:
	return _time_of(_line(from, to), from.distance_to(to))

## The way from `from` to `to` in one straight line, with its ground: see find_route.
func straight_way(from : Vector2, to : Vector2) -> Dictionary:
	var points := PackedVector2Array()
	var ground := PackedByteArray()
	_add_legs(from, to, points, ground)
	return {"points": points, "ground": ground}

## True when another way than the straight line, which takes `time` (see line_time), might be quicker: a
## building, water or the edge of the world is in the way, or a road is near enough to help.
func may_find_quicker(from : Vector2, to : Vector2, time : float) -> bool:
	return time > from.distance_to(to) * 1.001 or not _roads_for(from, to, time).is_empty()

## The quickest way from `from` to `to`: `points` to walk to in turn, the last one `to`, and for each, `ground`:
## what the meeple walks over on the way to it, which gives its speed (see `speeds`). When `to` cannot be
## reached, the way is straight to it.
func find_route(from : Vector2, to : Vector2) -> Dictionary:
	var way := PackedVector2Array([from, to])
	var time := line_time(from, to)
	var a := cell_of(from)
	var b := cell_of(to)
	if a != b and _part(a) >= 0 and _part(a) == _part(b):
		if time > from.distance_to(to) * 1.001:
			var around := _pulled(_search(from, to))
			var around_time := _way_time(around)
			if around_time < time:
				way = around
				time = around_time
		for ends in _roads_for(from, to, time):
			var by_road := _pulled(_by_road(from, to, cell_of(ends[0]), cell_of(ends[1])))
			var road_time := _way_time(by_road)
			if road_time < time:
				way = by_road
				time = road_time
	var points := PackedVector2Array()
	var ground := PackedByteArray()
	for i in range(1, way.size()):
		_add_legs(way[i - 1], way[i], points, ground)
	return {"points": points, "ground": ground}

## What is on every cell, for the dev tools' walk map: `on`, one byte a cell in rows of `size` cells, and
## `place`, which puts a picture of one pixel a cell over the world, in Grid's space.
func map() -> Dictionary:
	return {"size": _size, "on": _on, "place": _from_cells}

# ------------------------------------------------------------------------------------------------ lines

## What the straight line from `from` to `to` walks over, in order. Each entry is a run on one kind of ground:
## x is how far along the line it ends, 0 to 1, and y is what is there.
func _line(from : Vector2, to : Vector2) -> PackedVector2Array:
	var a := _to_cells * from
	var d := _to_cells * to - a
	var x := floori(a.x)
	var y := floori(a.y)
	var step_x := 1 if d.x > 0.0 else -1
	var step_y := 1 if d.y > 0.0 else -1
	# How far along the line the next cell to the side and the next row start, and how far apart they are.
	var each_x := absf(1.0 / d.x) if d.x != 0.0 else INF
	var each_y := absf(1.0 / d.y) if d.y != 0.0 else INF
	var next_x := ((x + 1 - a.x) if d.x > 0.0 else (a.x - x)) * each_x if d.x != 0.0 else INF
	var next_y := ((y + 1 - a.y) if d.y > 0.0 else (a.y - y)) * each_y if d.y != 0.0 else INF
	var runs := PackedVector2Array()
	var here := on(Vector2i(x, y))
	while true:
		var at := minf(next_x, next_y)
		if at >= 1.0:
			break
		if next_x < next_y:
			x += step_x
			next_x += each_x
		else:
			y += step_y
			next_y += each_y
		var there := _on[x + y * _size] if x >= 0 and y >= 0 and x < _size and y < _size else NONE
		if there != here:
			# A line that only touches a cell's corner has not been on it.
			if at > 0.0001 and (runs.is_empty() or at - runs[-1].x > 0.0001):
				runs.append(Vector2(at, here))
			here = there
	runs.append(Vector2(1.0, here))
	return runs

func _time_of(runs : PackedVector2Array, length : float) -> float:
	var time := 0.0
	var before := 0.0
	for run in runs:
		if run.y == NONE:
			return INF
		time += (run.x - before) / speeds[int(run.y)]
		before = run.x
	return time * length

func _way_time(way : PackedVector2Array) -> float:
	var time := 0.0
	for i in range(1, way.size()):
		time += line_time(way[i - 1], way[i])
	return time

## Adds the straight line from `from` to `to`, cut where the ground changes, so each piece has one speed.
func _add_legs(from : Vector2, to : Vector2, points : PackedVector2Array, ground : PackedByteArray) -> void:
	for run in _line(from, to):
		points.append(from.lerp(to, run.x) if run.x < 1.0 else to)
		ground.append(OPEN if run.y == NONE else int(run.y))

## `way` without the points it is no slower to go straight past.
func _pulled(way : PackedVector2Array) -> PackedVector2Array:
	if way.size() < 3:
		return way
	# How long it takes to get to each point along the way.
	var times := PackedFloat32Array([0.0])
	for i in range(1, way.size()):
		times.append(times[i - 1] + line_time(way[i - 1], way[i]))
	var pulled := PackedVector2Array([way[0]])
	var a := 0
	while a < way.size() - 1:
		# It looks 2, 4, 8 points ahead until going straight there is slower, then halves the gap.
		var good := a + 1
		var bad := a + 2
		while bad < way.size() and line_time(way[a], way[bad]) <= times[bad] - times[a] + 0.01:
			good = bad
			bad = a + (bad - a) * 2
		bad = mini(bad, way.size())
		while bad - good > 1:
			var between := (good + bad) / 2
			if line_time(way[a], way[between]) <= times[between] - times[a] + 0.01:
				good = between
			else:
				bad = between
		pulled.append(way[good])
		a = good
	return pulled

# ------------------------------------------------------------------------------------------------ routes

## The way from `from` to `to` cell by cell, as the points where it turns or the ground changes.
func _search(from : Vector2, to : Vector2) -> PackedVector2Array:
	var way := PackedVector2Array([from])
	var ids := _astar.get_id_path(cell_of(from), cell_of(to))
	for k in range(1, ids.size() - 1):
		if ids[k] - ids[k - 1] != ids[k + 1] - ids[k] or on(ids[k]) != on(ids[k + 1]):
			way.append(_middle(ids[k]))
	way.append(to)
	return way

## The quickest way from `from` to `to` along the roads between the road cells `enter` and `leave`. It joins and
## leaves the road where that is quickest, not at those cells: it is often better to cut ahead to a spot further along.
func _by_road(from : Vector2, to : Vector2, enter : Vector2i, leave : Vector2i) -> PackedVector2Array:
	# The faster roads cost less in the graph, so this is the quickest way along them.
	var along := _road_graph.get_point_path(enter.x + enter.y * _size, leave.x + leave.y * _size)
	var walked := 0.0
	var first := 0
	var best_first := INF
	var last := 0
	var best_last := INF
	for i in range(along.size()):
		if i > 0:
			walked += along[i - 1].distance_to(along[i]) / speeds[on(cell_of(along[i]))]
		# Joining here takes the walk to it, and saves the road before it. Leaving here is the other way round.
		var join := from.distance_to(along[i]) - walked
		if join < best_first:
			best_first = join
			first = i
		var off := walked + along[i].distance_to(to)
		if off < best_last:
			best_last = off
			last = i
	if first >= last:
		return PackedVector2Array([from, to])
	var way := _leg_to_road(from, along[first])
	for i in range(first + 1, last):
		# In between, only the corners and the points where the kind of road changes.
		if not (along[i] - along[i - 1]).is_equal_approx(along[i + 1] - along[i]) or on(cell_of(along[i])) != on(cell_of(along[i + 1])):
			way.append(along[i])
	way.append_array(_leg_to_road(along[last], to))
	return way

func _leg_to_road(from : Vector2, to : Vector2) -> PackedVector2Array:
	return PackedVector2Array([from, to]) if clear_line(from, to) else _search(from, to)

## Every road that might get from `from` to `to` in less than `time`: for each, the middle of its
## cell nearest the start and of its cell nearest the goal. Roads that are not joined are tried one by one.
func _roads_for(from : Vector2, to : Vector2, time : float) -> Array[Array]:
	var found : Array[Array] = []
	if _road_buckets.is_empty() or _fastest <= 1.0:
		return found
	if _road_groups_dirty:
		_group_roads()
	# Going to a road and from it must take less than the whole trip does now.
	var reach := minf(ROAD_REACH * _cell_length, time)
	var starts := _roads_near(from, reach)
	if starts.is_empty():
		return found
	var goals := _roads_near(to, reach)
	var length := from.distance_to(to)
	for group : int in starts:
		if not goals.has(group) or starts[group] == goals[group]:
			continue
		# At best only the ground up to the road and from it is walked at normal speed.
		var off := from.distance_to(starts[group]) + goals[group].distance_to(to)
		if off + maxf(length - off, 0.0) / _fastest < time:
			found.append([starts[group], goals[group]])
	return found

## The middle of the cell nearest `at` of each road within `reach`, by the road's group.
func _roads_near(at : Vector2, reach : float) -> Dictionary[int, Vector2]:
	var nearest : Dictionary[int, Vector2] = {}
	var distances : Dictionary[int, float] = {}
	var coords := cell_of(at)
	var rows := ceili(reach / _from_cells.y.y)
	# A row further down starts further left, so the columns to look through reach further the more rows there are.
	var columns := ceili((reach + rows * absf(_from_cells.y.x)) / _cell_length)
	# From the middle of a bucket to its furthest corner.
	var half := (_from_cells.x - _from_cells.y).length() * ROAD_BUCKET * 0.5
	var own := Vector2i(floori(coords.x / float(ROAD_BUCKET)), floori(coords.y / float(ROAD_BUCKET)))
	# Its own bucket first, as a road found near rules out most of the others.
	_nearest_in(own, at, 0.0, reach, nearest, distances)
	for by in range(floori((coords.y - rows) / float(ROAD_BUCKET)), floori((coords.y + rows) / float(ROAD_BUCKET)) + 1):
		for bx in range(floori((coords.x - columns) / float(ROAD_BUCKET)), floori((coords.x + columns) / float(ROAD_BUCKET)) + 1):
			var bucket := Vector2i(bx, by)
			if bucket != own and _road_spots.has(bucket):
				var middle := _from_cells * ((Vector2(bucket) + Vector2(0.5, 0.5)) * ROAD_BUCKET)
				_nearest_in(bucket, at, middle.distance_to(at) - half, reach, nearest, distances)
	return nearest

## Looks through `bucket`, which is at least `least` away from `at`, for road cells nearer than those found so far.
func _nearest_in(bucket : Vector2i, at : Vector2, least : float, reach : float, nearest : Dictionary[int, Vector2],
		distances : Dictionary[int, float]) -> void:
	var groups : Dictionary = _road_spots.get(bucket, {})
	for group : int in groups:
		var best : float = distances.get(group, reach)
		if least >= best:
			continue
		for spot : Vector2 in groups[group]:
			var distance := spot.distance_to(at)
			if distance < best:
				best = distance
				nearest[group] = spot
				distances[group] = distance

func _group_roads() -> void:
	_road_spots.clear()
	var groups : Dictionary[Vector2i, int] = {}
	var group := 0
	for bucket in _road_buckets:
		for coords : Vector2i in _road_buckets[bucket]:
			if not groups.has(coords):
				groups[coords] = group
				var queue : Array[Vector2i] = [coords]
				while not queue.is_empty():
					var at : Vector2i = queue.pop_back()
					for link in ROAD_LINKS:
						var next := at + link
						if not groups.has(next) and _has_road(next):
							groups[next] = group
							queue.append(next)
				group += 1
			var spots : Dictionary = _road_spots.get_or_add(bucket, {})
			spots.get_or_add(groups[coords], []).append(_middle(coords))
	_road_groups_dirty = false

func _has_road(coords : Vector2i) -> bool:
	var here := on(coords)
	return here >= ROAD and here != NONE

# ------------------------------------------------------------------------------------------------ cells

func _middle(coords : Vector2i) -> Vector2:
	return _from_cells * (Vector2(coords) + Vector2(0.5, 0.5))

func _set_on(coords : Vector2i, what : int) -> void:
	if on(coords) == NONE:
		return
	_on[coords.x + coords.y * _size] = what
	_astar.set_point_weight_scale(coords, WEIGHT / speeds[what])

## A spot just inside the nearest cell that is on the world and, unless `anywhere`, not a building or water.
func _nearest_point(at : Vector2, anywhere : bool) -> Vector2:
	var p := _to_cells * at
	var home := Vector2i(p.floor())
	var best := at
	var best_distance := INF
	for ring in range(1, OPEN_RINGS + 1):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var coords := home + Vector2i(dx, dy)
				var here := on(coords)
				if here == NONE or ((here == BUILDING or here == WATER) and not anywhere):
					continue
				var spot := _from_cells * p.clamp(Vector2(coords) + Vector2(0.1, 0.1), Vector2(coords) + Vector2(0.9, 0.9))
				# On a tie the one in front wins.
				var distance := at.distance_squared_to(spot) - dy * 0.001
				if distance < best_distance:
					best_distance = distance
					best = spot
		if best_distance < INF:
			return best
	return at

## The part of the world the cell at `coords` is in, or -1 off the world.
func _part(coords : Vector2i) -> int:
	if on(coords) == NONE:
		return -1
	var low := _row_runs[coords.y]
	var high := _row_runs[coords.y + 1] - 1
	while low <= high:
		var middle := (low + high) / 2
		if _run_b[middle] <= coords.x:
			low = middle + 1
		elif _run_a[middle] > coords.x:
			high = middle - 1
		else:
			return _run_part[middle]
	return -1

## Finds the runs of cells in each row and joins the runs that touch in the row above into parts. It runs once:
## buildings only slow meeples down, so they never cut the world up.
func _find_parts() -> void:
	_row_runs.resize(_size + 1)
	var parent := PackedInt32Array()
	var above := 0
	var above_end := 0
	for row in range(_size):
		var first := _run_a.size()
		_row_runs[row] = first
		var start := row * _size
		var end := start + _size
		var i := start
		var p := above
		while i < end:
			var a := _on.find(OPEN, i)
			if a < 0 or a >= end:
				break
			var b := _on.find(NONE, a)
			if b < 0 or b > end:
				b = end
			var k := _run_a.size()
			_run_a.append(a - start)
			_run_b.append(b - start)
			parent.append(k)
			while p < above_end and _run_b[p] <= a - start:
				p += 1
			var q := p
			while q < above_end and _run_a[q] < b - start:
				parent[_root(parent, k)] = _root(parent, q)
				q += 1
			i = b
		above = first
		above_end = _run_a.size()
	_row_runs[_size] = _run_a.size()
	for k in range(_run_a.size()):
		_run_part.append(_root(parent, k))

func _root(parent : PackedInt32Array, k : int) -> int:
	while parent[k] != k:
		k = parent[k]
	return k

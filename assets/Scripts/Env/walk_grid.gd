extends RefCounted
class_name WalkGrid
## Where meeples can walk, and the routes they take. Grid owns one, as `walk`.
##
## The world is cut into fine cells of 4 by 2.5 art pixels: two across a grid cell and two down it.
## The fine cells of a grid cell are the ones whose centres are inside it. A fine cell is solid when it
## is off the world or in a building's walk area: the fine cells of its footprint that its walk_cells
## list (see GridObject). The shipped buildings block only part of their front row, so between two of
## them there is always a free fine cell, but a walk area may block any fine cells of its footprint,
## and buildings can then wall meeples in.
##
## A trip walks straight when nothing is in the way. Otherwise it is searched on the fine cells and
## pulled straight wherever the line is clear. A long trip goes by road when walking to the road,
## along it and off it is about as quick as walking straight. Each kind of road has its own speed and
## prefer (see Road). Roads are a small graph of their own, where a faster road costs less.
##
## The maths here is in art pixels. The public functions take and give Grid's space, which is art
## pixels times the cell scale.

## The size of a fine cell, in art pixels.
const STEP := Vector2(4.0, 2.5)
## The top-left corner of fine cell (0, 0), in art pixels. A grid cell's area starts 4 pixels left of
## its position and 2.5 above it, so fine rows start on the edges of the grid rows.
const ORIGIN := Vector2(-4.0, -2.5)
## The cost of every fine cell. Below 1 the search trusts its guess of what is left more: it is much
## faster and a little less straight, and the pulling straight hides that.
const WEIGHT := 0.8
## The size of a grid cell, in art pixels.
const CELL_SIZE := Vector2(Grid.CELL_STEP)
## About how far one cell is from the next, in art pixels, for distances counted in cells.
const CELL_LENGTH := 7.0
## Roads join the roads left, right, above and below, as RoadLayer draws them.
const ROAD_LINKS : Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## The side of a bucket of road cells, in cells, for finding the nearest road.
const ROAD_BUCKET := 8
## How far from the start and from the goal a trip looks for a road, in cells.
const ROAD_REACH := 10.0
## Trips shorter than this many cells never look for a road.
const ROAD_MIN_TRIP := 12.0
## How many rings of fine cells a search for the nearest free fine cell looks through.
const FREE_RINGS := 12
## A fine cell that is not anywhere.
const NOWHERE := Vector2i(-1000000, -1000000)
## A world with fewer fine cells than this, like the giant's, works out its parts again after every
## walk area that comes or goes. It takes a few milliseconds there.
const SMALL_WORLD := 200000

## How many times faster a meeple walks on a leg of a route, by the leg's road byte: 1 off the roads,
## then the speed of each kind of road, kind 0 first. A meeple keeps a reference to read as it walks.
var leg_speeds := PackedFloat32Array([1.0])
## The prefer of each kind of road, by road byte, as leg_speeds.
var _prefers := PackedFloat32Array([1.0])
## The speed of the fastest kind of road, and the largest prefer of any kind.
var _fastest := 1.0
var _most_prefer := 1.0

var _scale := Vector2.ONE
var _grid_size := 0
var _astar := AStarGrid2D.new()
## The fine cells, as ids: the first column and row, and how many there are.
var _i0 := 0
var _j0 := 0
var _w := 0
var _h := 0
## One byte per fine cell: 1 when solid. Line of sight reads only this, never the cells.
var _solid := PackedByteArray()
## One byte per fine cell: 1 when off the world.
var _off := PackedByteArray()
## One byte per fine cell: 0 off the roads, else 1 + the kind of road on it. Legs of a route carry the same byte.
var _road := PackedByteArray()
## The solid fine cells of each walk area, by the instance id of its building.
var _bases : Dictionary[int, Array] = {}
## The free runs of fine cells in each row and the part of the world each run is in. They are made
## again, when next asked for, after a walk area comes or goes that might cut a part off or join two
## (see _may_cut). Otherwise the runs from before still answer right.
var _labels_dirty := true
var _row_runs := PackedInt32Array()
var _run_a := PackedInt32Array()
var _run_b := PackedInt32Array()
var _run_label := PackedInt32Array()
var _road_graph := AStar2D.new()
var _road_buckets : Dictionary[Vector2i, Array] = {}
## Which roads are joined, by cell. Made again, when asked for, after a road comes or goes.
var _road_groups : Dictionary[Vector2i, int] = {}
var _road_groups_dirty := true
## Goes up by one whenever a walk area or a road comes or goes, so the dev tools know to draw the walk map again.
var changes := 0

## Makes the fine cells of a world whose grid cells are at `cells`, on a grid `grid_size` cells wide
## whose cells are drawn at `cell_scale`.
func build(cells : Array[Vector2i], grid_size : int, cell_scale : Vector2) -> void:
	_scale = cell_scale
	_grid_size = grid_size
	if cells.is_empty():
		return
	var keys := PackedInt32Array()
	keys.resize(cells.size())
	# The box around the cells' anchors (see _anchor), worked out in place, as this runs for every cell.
	var x_min := 1 << 30
	var x_max := -x_min
	var y_min := x_min
	var y_max := -x_min
	for k in range(cells.size()):
		var coords := cells[k]
		keys[k] = coords.y * grid_size + coords.x
		var x := Grid.CELL_STEP.x * coords.x - Grid.ROW_LEAN * coords.y
		if x < x_min:
			x_min = x
		if x > x_max:
			x_max = x
		if coords.y < y_min:
			y_min = coords.y
		if coords.y > y_max:
			y_max = coords.y
	var low := Vector2(x_min, Grid.CELL_STEP.y * y_min)
	var high := Vector2(x_max, Grid.CELL_STEP.y * y_max)
	keys.sort()
	# One solid fine cell all round, so a line between two fine cells inside never leaves the arrays.
	_i0 = _fine_x(low.x + ORIGIN.x) - 1
	_j0 = _fine_y(low.y + ORIGIN.y) - 1
	_w = _fine_x(high.x + ORIGIN.x + CELL_SIZE.x) + 2 - _i0
	_h = _fine_y(high.y + ORIGIN.y + CELL_SIZE.y) + 1 - _j0
	_astar.region = Rect2i(_i0, _j0, _w, _h)
	_astar.cell_size = STEP
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	_astar.fill_solid_region(_astar.region, true)
	_astar.fill_weight_scale_region(_astar.region, WEIGHT)
	var ones := PackedByteArray()
	ones.resize(_w)
	ones.fill(1)
	var zeros := PackedByteArray()
	zeros.resize(_w)
	_solid = PackedByteArray()
	_road.resize(_w * _h)
	_road.fill(0)
	# Each row of cells, as runs of cells side by side, frees its two fine rows.
	var k := 0
	var fine_row := 0
	while k < keys.size():
		var y := keys[k] / grid_size
		var spans := PackedInt32Array()
		while k < keys.size() and keys[k] / grid_size == y:
			var first := keys[k] % grid_size
			var last := first
			k += 1
			while k < keys.size() and last + 1 < grid_size and keys[k] == y * grid_size + last + 1:
				last += 1
				k += 1
			var left := _anchor(Vector2i(first, y)).x + ORIGIN.x
			spans.append(_first_centre(left, ORIGIN.x, STEP.x) - _i0)
			spans.append(_first_centre(left + CELL_SIZE.x * (last - first + 1), ORIGIN.x, STEP.x) - _i0)
		var top := _fine_y(CELL_SIZE.y * y + ORIGIN.y) - _j0
		while fine_row < top:
			_solid.append_array(ones)
			fine_row += 1
		for j in range(top, top + 2):
			var at := 0
			for s in range(0, spans.size(), 2):
				if spans[s] > at:
					_solid.append_array(ones.slice(0, spans[s] - at))
				_solid.append_array(zeros.slice(0, spans[s + 1] - spans[s]))
				_astar.fill_solid_region(Rect2i(_i0 + spans[s], _j0 + j, spans[s + 1] - spans[s], 1), false)
				at = spans[s + 1]
			_solid.append_array(ones.slice(0, _w - at))
		fine_row = top + 2
	while fine_row < _h:
		_solid.append_array(ones)
		fine_row += 1
	_off = _solid.duplicate()
	_labels_dirty = true

## Works out which parts of the world are joined, so the first trips after loading do not wait for it.
func finish_load() -> void:
	_relabel()
	_group_roads()

## Makes the walk area of `obj` solid, if it has one. Grid calls this when it places `obj`.
func add_base(obj : GridObject) -> void:
	remove_base(obj)
	if not obj.blocks_walking() or obj.cells.is_empty():
		return
	var ids := _area_ids(obj)
	if ids.is_empty():
		return
	_bases[obj.get_instance_id()] = ids
	_set_solid(ids, true)
	_labels_dirty = _labels_dirty or _may_cut(ids)

## Frees the walk area of `obj` again. Grid calls this when it lifts `obj`.
func remove_base(obj : GridObject) -> void:
	var id := obj.get_instance_id()
	if _bases.has(id):
		var ids : Array[Vector2i] = []
		ids.assign(_bases[id])
		_set_solid(ids, false)
		_labels_dirty = _labels_dirty or _may_cut(ids)
		_bases.erase(id)

## The box around the fine cells the walk area of `obj` makes solid, in Grid's space. Empty when it blocks nothing.
func base_box(obj : GridObject) -> Rect2:
	var cells : Array[Vector2i] = []
	cells.assign(_bases.get(obj.get_instance_id(), []))
	if cells.is_empty():
		return Rect2()
	var ids := _ids_box(cells)
	var corner := ORIGIN + Vector2(ids.position) * STEP
	return Rect2(corner * _scale, Vector2(ids.size) * STEP * _scale)

## Adds a kind of road whose meeples walk `speed` times faster and go `prefer` times as long to use it.
## Kinds are numbered from 0 in the order they are added. Grid adds each kind the first time it is used.
func add_road_kind(speed : float, prefer : float) -> void:
	speed = maxf(speed, Road.MIN_SPEED)
	leg_speeds.append(speed)
	_prefers.append(prefer)
	_most_prefer = maxf(_most_prefer, prefer)
	var fastest := speed if leg_speeds.size() == 2 else maxf(_fastest, speed)
	if fastest == _fastest:
		return
	_fastest = fastest
	for id in _road_graph.get_point_ids():
		_road_graph.set_point_weight_scale(id, _road_weight(_road_graph.get_point_position(id)))

## Lays a road of kind `kind` on the cell at `coords`, or takes its road up when `kind` is -1.
func set_road(coords : Vector2i, kind : int) -> void:
	var at := _anchor(coords)
	var ids := _box_ids(Rect2(at + ORIGIN, CELL_SIZE))
	for j in range(ids.position.y, ids.end.y):
		for i in range(ids.position.x, ids.end.x):
			if _inside(Vector2i(i, j)):
				_road[_index(Vector2i(i, j))] = kind + 1
	var on := kind >= 0
	var id := _road_id(coords)
	var bucket := Vector2i(floori(coords.x / float(ROAD_BUCKET)), floori(coords.y / float(ROAD_BUCKET)))
	if on and _road_graph.has_point(id):
		_road_graph.set_point_weight_scale(id, _road_weight(at))
		return
	if on:
		_road_graph.add_point(id, at, _road_weight(at))
		for link in ROAD_LINKS:
			if _has_road(coords + link):
				_road_graph.connect_points(id, _road_id(coords + link))
		if not _road_buckets.has(bucket):
			_road_buckets[bucket] = []
		_road_buckets[bucket].append(coords)
	elif _road_graph.has_point(id):
		_road_graph.remove_point(id)
		_road_buckets[bucket].erase(coords)
		if _road_buckets[bucket].is_empty():
			_road_buckets.erase(bucket)
	_road_groups_dirty = true
	changes += 1

## The fine cells as three layers of one byte each, for the dev tools' walk map: `solid` (1 on a walk
## area or off the world), `off` (1 off the world) and `road` (0 off the roads, else 1 + the kind of
## road), each `size` cells across and down, in rows.
## `rect` is the area they cover, in Grid's space. Do not change the layers.
func map_layers() -> Dictionary:
	var corner := (ORIGIN + Vector2(_i0, _j0) * STEP) * _scale
	return {
		"size": Vector2i(_w, _h),
		"rect": Rect2(corner, Vector2(_w, _h) * STEP * _scale),
		"solid": _solid,
		"off": _off,
		"road": _road,
	}

## True when a meeple may stand at `at`, in Grid's space.
func is_free(at : Vector2) -> bool:
	return _is_free(_cell(at / _scale))

## The point nearest `at`, in Grid's space, where a meeple may stand: `at` itself when it is free,
## else the nearest point of the nearest free fine cell. `at` when there is none near.
func free_point(at : Vector2) -> Vector2:
	var p := at / _scale
	var f := _nearest_free(_cell(p), p)
	if f == NOWHERE or f == _cell(p):
		return at
	var corner := ORIGIN + Vector2(f) * STEP
	var inner := Rect2(corner, STEP).grow(-0.1)
	return p.clamp(inner.position, inner.end) * _scale

## Where a meeple stands to reach `goal`, in Grid's space: `goal` when it is free. Else the free fine
## cell among `stop_cells` nearest `from`, else the free fine cell nearest `goal`.
func reach_point(goal : Vector2, stop_cells : Array[Cell], from : Vector2) -> Vector2:
	var g := goal / _scale
	if _is_free(_cell(g)):
		return goal
	var p := from / _scale
	var best := NOWHERE
	var best_distance := INF
	for cell in stop_cells:
		var ids := _box_ids(Rect2(cell.position / _scale + ORIGIN, CELL_SIZE))
		for j in range(ids.position.y, ids.end.y):
			for i in range(ids.position.x, ids.end.x):
				var f := Vector2i(i, j)
				var distance := _centre(f).distance_squared_to(p)
				if distance < best_distance and _is_free(f):
					best = f
					best_distance = distance
	if best == NOWHERE:
		best = _nearest_free(_cell(g), g)
	return goal if best == NOWHERE else _centre(best) * _scale

## A key for the fine cell at `at`, in Grid's space. Two points with the same key are in the same fine cell.
func cell_key(at : Vector2) -> Vector2i:
	return _cell(at / _scale)

## True when going from `from` to `to`, in Grid's space, by road might be quicker than walking
## straight, so the trip needs a route even when the line is clear.
func may_take_road(from : Vector2, to : Vector2) -> bool:
	return not _road_ends(from / _scale, to / _scale).is_empty()

## True when the straight line from `from` to `to`, in Grid's space, crosses no base and stays on the world.
func clear_line(from : Vector2, to : Vector2) -> bool:
	return _los(from / _scale, to / _scale)

## The road byte of the line from `from` to `to`, in Grid's space: 0 when it leaves the roads, else 1 +
## the kind of road on it that meeples walk slowest on. See leg_speeds.
func road_on_line(from : Vector2, to : Vector2) -> int:
	return _road_on_line(from / _scale, to / _scale)

## The way from `from` to `to`, in Grid's space: `points` to walk to in turn, the last one where the
## meeple stops, and for each, `road` the road byte of the way to it (see road_on_line). When `to`
## cannot be reached from `from`, the way is straight to `to`, as before meeples found their way.
func find_route(from : Vector2, to : Vector2) -> Dictionary:
	var a := from / _scale
	var b := to / _scale
	var points := PackedVector2Array()
	var road := PackedByteArray()
	if not _road_route(a, b, points, road):
		_fine_route(a, b, points, road)
	for i in range(points.size()):
		points[i] *= _scale
	return {"points": points, "road": road}

## True when the straight line from `a` to `b`, in art pixels, crosses no solid fine cell. A step
## that crosses a corner checks both fine cells beside it, as the search does.
func _los(a : Vector2, b : Vector2) -> bool:
	var fa := (a - ORIGIN) / STEP
	var fb := (b - ORIGIN) / STEP
	var start := Vector2i(floori(fa.x), floori(fa.y))
	if not _inside(start) or not _inside(Vector2i(floori(fb.x), floori(fb.y))):
		return false
	var d := fb - fa
	var n := ceili(maxf(absf(d.x), absf(d.y)))
	var px := start.x
	var py := start.y
	for k in range(1, n + 1):
		var x := floori(fa.x + d.x * k / n)
		var y := floori(fa.y + d.y * k / n)
		if _solid[(x - _i0) + (y - _j0) * _w] == 1:
			return false
		if x != px and y != py:
			if _solid[(x - _i0) + (py - _j0) * _w] == 1 or _solid[(px - _i0) + (y - _j0) * _w] == 1:
				return false
		px = x
		py = y
	return true

# ------------------------------------------------------------------------------------------------ routes

## The road cells where a trip from `from` to `to`, in art pixels, would join and leave the roads,
## when going by road might be quicker than walking straight. Empty otherwise. It guesses the way along
## the roads as straight, on the fastest road, with the largest prefer, so it never turns down a road
## trip that _road_route would take.
func _road_ends(from : Vector2, to : Vector2) -> Array[Vector2i]:
	var direct := from.distance_to(to)
	if direct < ROAD_MIN_TRIP * CELL_LENGTH or _road_buckets.is_empty():
		return []
	var enter := _nearest_road(from)
	if enter == NOWHERE:
		return []
	var leave := _nearest_road(to)
	if leave == NOWHERE or enter == leave:
		return []
	if _road_groups_dirty:
		_group_roads()
	if _road_groups[enter] != _road_groups[leave]:
		return []
	var off_road := from.distance_to(_anchor(enter)) + _anchor(leave).distance_to(to)
	if off_road + _anchor(enter).distance_to(_anchor(leave)) / _fastest > direct * _most_prefer:
		return []
	return [enter, leave]

## Adds the way from `from` to `to` by road to `points` and `road`, in art pixels, and returns true, when
## it takes at most `prefer` times as long as walking straight. `prefer` is the largest of the kinds the
## way uses, so a road that meeples go out of their way for draws them even onto a joining road.
## A piece of road counts at the speed of the road cell it goes to.
func _road_route(from : Vector2, to : Vector2, points : PackedVector2Array, road : PackedByteArray) -> bool:
	var ends := _road_ends(from, to)
	if ends.is_empty():
		return false
	# The faster roads cost less in the graph (see _road_weight), so this is the quickest way along them.
	var along := _road_graph.get_point_path(_road_id(ends[0]), _road_id(ends[1]))
	if along.size() < 2:
		return false
	var kinds := PackedByteArray()
	kinds.resize(along.size())
	var time := 0.0
	var prefer := 1.0
	if leg_speeds.size() == 2:
		# One kind of road, the usual case: no need to look up each cell.
		kinds.fill(1)
		for i in range(1, along.size()):
			time += along[i - 1].distance_to(along[i])
		time /= leg_speeds[1]
		prefer = maxf(prefer, _prefers[1])
	else:
		for i in range(along.size()):
			# The road byte of the fine cell under the point, as _road[_index(_cell(p))] without the calls.
			var x := floori((along[i].x - ORIGIN.x) / STEP.x) - _i0
			var y := floori((along[i].y - ORIGIN.y) / STEP.y) - _j0
			kinds[i] = _road[x + y * _w]
			prefer = maxf(prefer, _prefers[kinds[i]])
			if i > 0:
				time += along[i - 1].distance_to(along[i]) / leg_speeds[kinds[i]]
	var off_road := from.distance_to(_anchor(ends[0])) + _anchor(ends[1]).distance_to(to)
	if off_road + time > from.distance_to(to) * prefer:
		return false
	_fine_route(from, along[0], points, road)
	# Keep the road's corners and the points where the kind of road changes, then go straight wherever
	# the line stays on this leg's kind of road or a faster one. A piece counts as the road it goes to.
	var corners := PackedInt32Array([0])
	for i in range(1, along.size() - 1):
		if along[i] - along[i - 1] != along[i + 1] - along[i] or kinds[i] != kinds[i + 1]:
			corners.append(i)
	corners.append(along.size() - 1)
	var a := 0
	while a < corners.size() - 1:
		var kind := kinds[corners[a] + 1]
		var q := a + 1
		while q + 1 < corners.size() and kinds[corners[q] + 1] == kind \
				and _road_on_line(along[corners[a]], along[corners[q + 1]]) == kind:
			q += 1
		points.append(along[corners[q]])
		road.append(kind)
		a = q
	_fine_route(along[along.size() - 1], to, points, road)
	return true

## Adds the way from `from` to `to` off the roads to `points` and `road`, in art pixels.
func _fine_route(from : Vector2, to : Vector2, points : PackedVector2Array, road : PackedByteArray) -> void:
	var from_cell := _cell(from)
	var to_cell := _cell(to)
	var s := _nearest_free(from_cell, from)
	var g := _nearest_free(to_cell, to)
	if s == NOWHERE or g == NOWHERE:
		_add_leg(from, to, points, road)
		return
	var start := from
	if s != from_cell:
		start = _centre(s)
		_add_leg(from, start, points, road)
	var goal := to if g == to_cell else _centre(g)
	if _los(start, goal) or _region(s) != _region(g):
		_add_leg(start, goal, points, road)
		return
	var ids := _astar.get_id_path(s, g)
	if ids.size() < 2:
		_add_leg(start, goal, points, road)
		return
	# The search's turns, then pulled straight wherever the line is clear.
	var way := PackedVector2Array([start])
	for k in range(1, ids.size() - 1):
		if ids[k] - ids[k - 1] != ids[k + 1] - ids[k]:
			way.append(_centre(ids[k]))
	way.append(goal)
	var a := 0
	while a < way.size() - 1:
		var q := _farthest_in_sight(way, a)
		_add_leg(way[a], way[q], points, road)
		a = q

## A point of `way` after `a` that can be seen from `a`, as far along as a few checks find. It looks
## 2, 4, 8 points ahead until one is hidden, then halves the gap. The next point is always in sight:
## the search's steps between two turns are a straight line.
func _farthest_in_sight(way : PackedVector2Array, a : int) -> int:
	var seen := a + 1
	var hidden := a + 2
	while hidden < way.size() and _los(way[a], way[hidden]):
		seen = hidden
		hidden = a + (hidden - a) * 2
	hidden = mini(hidden, way.size())
	while hidden - seen > 1:
		var middle := (seen + hidden) / 2
		if _los(way[a], way[middle]):
			seen = middle
		else:
			hidden = middle
	return seen

func _add_leg(from : Vector2, to : Vector2, points : PackedVector2Array, road : PackedByteArray) -> void:
	points.append(to)
	road.append(_road_on_line(from, to))

## The road byte of the line from `a` to `b`, in art pixels: 0 when it leaves the road fine cells, else
## 1 + the kind of road on it that meeples walk slowest on.
func _road_on_line(a : Vector2, b : Vector2) -> int:
	var fa := (a - ORIGIN) / STEP
	var fb := (b - ORIGIN) / STEP
	var start := Vector2i(floori(fa.x), floori(fa.y))
	var end := Vector2i(floori(fb.x), floori(fb.y))
	if not _inside(start) or not _inside(end):
		return 0
	var slowest := _road[_index(start)]
	var last := _road[_index(end)]
	if slowest == 0 or last == 0:
		return 0
	if leg_speeds[last] < leg_speeds[slowest]:
		slowest = last
	var d := fb - fa
	var n := ceili(maxf(absf(d.x), absf(d.y)))
	for k in range(1, n):
		var here := _road[(floori(fa.x + d.x * k / n) - _i0) + (floori(fa.y + d.y * k / n) - _j0) * _w]
		if here == 0:
			return 0
		if here != slowest and leg_speeds[here] < leg_speeds[slowest]:
			slowest = here
	return slowest

## The road cell nearest `at`, within ROAD_REACH cells, or NOWHERE.
func _nearest_road(at : Vector2) -> Vector2i:
	var y := roundi(at.y / CELL_SIZE.y)
	var coords := Vector2i(roundi((at.x + Grid.ROW_LEAN * y) / CELL_SIZE.x), y)
	var home := Vector2i(floori(coords.x / float(ROAD_BUCKET)), floori(coords.y / float(ROAD_BUCKET)))
	var reach := ROAD_REACH * CELL_LENGTH
	var best := NOWHERE
	var best_distance := reach * reach
	for ring in range(ceili(ROAD_REACH / ROAD_BUCKET) + 2):
		for by in range(home.y - ring, home.y + ring + 1):
			for bx in range(home.x - ring, home.x + ring + 1):
				if maxi(absi(bx - home.x), absi(by - home.y)) != ring:
					continue
				for road_cell : Vector2i in _road_buckets.get(Vector2i(bx, by), []):
					var distance := _anchor(road_cell).distance_squared_to(at)
					if distance < best_distance:
						best_distance = distance
						best = road_cell
		# Every road in the next ring is at least this far away.
		var next := ring * ROAD_BUCKET * CELL_SIZE.y
		if best != NOWHERE and best_distance < next * next:
			break
	return best

func _group_roads() -> void:
	_road_groups.clear()
	var group := 0
	for bucket in _road_buckets.values():
		for coords : Vector2i in bucket:
			if _road_groups.has(coords):
				continue
			_road_groups[coords] = group
			var queue : Array[Vector2i] = [coords]
			while not queue.is_empty():
				var at : Vector2i = queue.pop_back()
				for link in ROAD_LINKS:
					var next := at + link
					if not _road_groups.has(next) and _has_road(next):
						_road_groups[next] = group
						queue.append(next)
			group += 1
	_road_groups_dirty = false

# ------------------------------------------------------------------------------------------------ regions

func _region(f : Vector2i) -> int:
	if not _is_free(f):
		return -1
	if _labels_dirty:
		_relabel()
	var label := _label_at(f)
	# A fine cell a walk area freed since the runs were made. Such an area was a box with free fine
	# cells all round it, else the runs would be made again, so the first fine cell in a run below it
	# is in the same part.
	var below := f
	while label < 0 and _is_free(below):
		below.y += 1
		label = _label_at(below)
	if label < 0:
		_relabel()
		label = _label_at(f)
	return label

## The label of the run that holds `f`, or -1.
func _label_at(f : Vector2i) -> int:
	if not _inside(f):
		return -1
	var x := f.x - _i0
	var lo := _row_runs[f.y - _j0]
	var hi := _row_runs[f.y - _j0 + 1] - 1
	while lo <= hi:
		var mid := (lo + hi) / 2
		if _run_b[mid] <= x:
			lo = mid + 1
		elif _run_a[mid] > x:
			hi = mid - 1
		else:
			return _run_label[mid]
	return -1

## Finds the free runs of each fine row and joins the runs that touch in the row above. Runs that are
## joined are one part of the world, and a search from one part to another is never started.
func _relabel() -> void:
	_row_runs.resize(_h + 1)
	_run_a.clear()
	_run_b.clear()
	var parent := PackedInt32Array()
	var above := 0
	var above_end := 0
	for j in range(_h):
		var first := _run_a.size()
		_row_runs[j] = first
		var row := j * _w
		var end := row + _w
		var i := row
		var p := above
		while i < end:
			var a := _solid.find(0, i)
			if a < 0 or a >= end:
				break
			var b := _solid.find(1, a)
			if b < 0 or b > end:
				b = end
			var k := _run_a.size()
			_run_a.append(a - row)
			_run_b.append(b - row)
			parent.append(k)
			while p < above_end and _run_b[p] <= a - row:
				p += 1
			var q := p
			while q < above_end and _run_a[q] < b - row:
				var root_q := _root(parent, q)
				var root_k := _root(parent, k)
				if root_q != root_k:
					parent[root_k] = root_q
				q += 1
			i = b
		above = first
		above_end = _run_a.size()
	_row_runs[_h] = _run_a.size()
	_run_label.resize(_run_a.size())
	for k in range(_run_a.size()):
		_run_label[k] = _root(parent, k)
	_labels_dirty = false

func _root(parent : PackedInt32Array, k : int) -> int:
	while parent[k] != k:
		parent[k] = parent[parent[k]]
		k = parent[k]
	return k

# ------------------------------------------------------------------------------------------------ fine cells

## The position of the grid cell at `coords`, in art pixels. The same as Grid's cell positions.
func _anchor(coords : Vector2i) -> Vector2:
	return Vector2(CELL_SIZE.x * coords.x - Grid.ROW_LEAN * coords.y, CELL_SIZE.y * coords.y)

func _road_id(coords : Vector2i) -> int:
	return coords.x + coords.y * _grid_size

## The cost of each step onto the road at `at`, in art pixels, in the road graph: the fastest road's speed
## over this road's speed. Never below 1, so the search stays exact, and the cost of a way is its
## time times the fastest speed.
func _road_weight(at : Vector2) -> float:
	return _fastest / leg_speeds[_road[_index(_cell(at))]]

## True when the cell at `coords` has a road. A cell off the grid has none, though its id may be another cell's.
func _has_road(coords : Vector2i) -> bool:
	return coords.x >= 0 and coords.y >= 0 and coords.x < _grid_size and coords.y < _grid_size \
			and _road_graph.has_point(_road_id(coords))

func _fine_x(x : float) -> int:
	return floori((x - ORIGIN.x) / STEP.x)

func _fine_y(y : float) -> int:
	return floori((y - ORIGIN.y) / STEP.y)

func _cell(p : Vector2) -> Vector2i:
	return Vector2i(_fine_x(p.x), _fine_y(p.y))

func _centre(f : Vector2i) -> Vector2:
	return ORIGIN + (Vector2(f) + Vector2(0.5, 0.5)) * STEP

func _index(f : Vector2i) -> int:
	return (f.x - _i0) + (f.y - _j0) * _w

func _inside(f : Vector2i) -> bool:
	return f.x >= _i0 and f.y >= _j0 and f.x < _i0 + _w and f.y < _j0 + _h

func _is_free(f : Vector2i) -> bool:
	return _inside(f) and _solid[_index(f)] == 0

## The first fine id whose centre is at or after `edge`, along one axis.
func _first_centre(edge : float, origin : float, step : float) -> int:
	return ceili((edge - origin) / step - 0.5)

## The fine cells whose centres are inside `box`, in art pixels.
func _box_ids(box : Rect2) -> Rect2i:
	var x0 := _first_centre(box.position.x, ORIGIN.x, STEP.x)
	var y0 := _first_centre(box.position.y, ORIGIN.y, STEP.y)
	var x1 := _first_centre(box.end.x, ORIGIN.x, STEP.x)
	var y1 := _first_centre(box.end.y, ORIGIN.y, STEP.y)
	return Rect2i(x0, y0, maxi(x1 - x0, 0), maxi(y1 - y0, 0))

## The fine cells the walk area of `obj` makes solid. walk_cells counts two fine columns and two
## fine rows per cell from the first cell. Each row of cells is 5 pixels left of the row above, so the
## fine columns of each row are found afresh from that row's first cell, and a walk area lands on the
## same part of each cell wherever the building stands. Fine cells off the footprint are left out.
func _area_ids(obj : GridObject) -> Array[Vector2i]:
	var first := obj.cells[0].position / _scale
	var ids : Array[Vector2i] = []
	for c in obj.walk_cells:
		if c.x < 0 or c.y < 0 or c.x >= 2 * obj.footprint or c.y >= 2 * obj.footprint_depth:
			continue
		var row := c.y / 2
		var corner := _box_ids(Rect2(first + Vector2(-Grid.ROW_LEAN, CELL_SIZE.y) * row + ORIGIN, CELL_SIZE)).position
		var f := corner + Vector2i(c.x, c.y - 2 * row)
		if _inside(f) and _off[_index(f)] == 0 and not ids.has(f):
			ids.append(f)
	return ids

## The smallest box of fine cells that holds all of `ids`, which is not empty.
func _ids_box(ids : Array[Vector2i]) -> Rect2i:
	var box := Rect2i(ids[0], Vector2i.ONE)
	for f in ids:
		box = box.merge(Rect2i(f, Vector2i.ONE))
	return box

func _set_solid(ids : Array[Vector2i], on : bool) -> void:
	changes += 1
	for f in ids:
		_astar.set_point_solid(f, on)
		_solid[_index(f)] = 1 if on else 0

## True when making the fine cells `ids` solid, or freeing them, might cut a part of the world off or
## join two, so the parts must be worked out again. A box of fine cells with free fine cells all round
## it cannot. In a small world it is always true, since working the parts out there is quick.
func _may_cut(ids : Array[Vector2i]) -> bool:
	if _w * _h < SMALL_WORLD:
		return true
	var box := _ids_box(ids)
	if box.get_area() != ids.size():
		return true
	var ring := box.grow(1)
	for j in range(ring.position.y, ring.end.y):
		for i in range(ring.position.x, ring.end.x):
			var f := Vector2i(i, j)
			if not box.has_point(f) and (not _inside(f) or _solid[_index(f)] == 1):
				return true
	return false

## The free fine cell nearest the point `p`, searching rings around `f`. NOWHERE when there is none near.
func _nearest_free(f : Vector2i, p : Vector2) -> Vector2i:
	if _is_free(f):
		return f
	for ring in range(1, FREE_RINGS + 1):
		var best := NOWHERE
		var best_distance := INF
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var n := f + Vector2i(dx, dy)
				if not _is_free(n):
					continue
				# The distance to the nearest point of that fine cell. On a tie the one in front wins.
				var corner := ORIGIN + Vector2(n) * STEP
				var distance := p.distance_squared_to(p.clamp(corner, corner + STEP)) - dy * 0.001
				if distance < best_distance:
					best_distance = distance
					best = n
		if best != NOWHERE:
			return best
	return NOWHERE

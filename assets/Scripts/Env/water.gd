extends RefCounted
class_name Water
## The rivers and lakes of a world: which cells are water, and which way it runs. Grid makes one and puts it on each
## of its water cells as their occupant, so nothing can be built, laid, dropped or grown there. The ground's
## shader draws it (see YardGround) and WalkGrid makes meeples slow in it.
##
## All of it is worked out in cells, as if the world were seen from right above, the way the light and dark land
## are. The grid's lean then slants the water along with them.

## No water. From 1 to 8 the water runs one of 8 ways on the screen, clockwise from right. STILL is a lake.
const DRY := 0
const STILL := 9
## How far a river goes between two looks at where it is, in cells.
const RIVER_STEP := 0.5
## How far to the side a river swings from its way across the world, in radians.
const SWING := 1.25
## How quickly a river's bends and its width change. A smaller number makes longer bends.
const BEND_FREQUENCY := 0.022
const WIDTH_FREQUENCY := 0.05
## The size of the lakes. A smaller number makes larger ones.
const LAKE_FREQUENCY := 0.011
## A lake or pond of fewer cells than this is left out.
const LAKE_LEAST_CELLS := 30
const NEAR : Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## What is on each spot of the grid, row by row: DRY, a way from 1 to 8, or STILL.
var cells := PackedByteArray()

var _size := 0
var _lands : PackedByteArray
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()

## Makes the water of a world `size` cells wide whose ground is `lands` (see YardGround.Land). `rivers` rivers run
## through it, about `width` cells wide, each with a side stream. The first crosses the world and the others join it.
## About `lake_share` of the ground is lakes and ponds. The same seed makes the same water.
func make(lands : PackedByteArray, size : int, world_seed : int, rivers : int, width : float, lake_share : float) -> void:
	_size = size
	_lands = lands
	_rng.seed = world_seed
	_noise.seed = world_seed & 0x7FFFFFFF
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cells.resize(size * size)
	cells.fill(DRY)
	var middle := Vector2.ONE * size * 0.5
	var heading := _rng.randf() * TAU
	for i in range(rivers):
		# It heads from one edge to the other, some way off the middle, each next one at another angle.
		var ahead := Vector2.from_angle(heading + PI * i / rivers + _rng.randf_range(-0.3, 0.3))
		var pass_by := middle + ahead.orthogonal() * _rng.randf_range(-0.3, 0.3) * size
		var course := _river(pass_by - ahead * size * 0.6, pass_by + ahead * size * 0.6, width, width)
		if course.size() > 20:
			var join := course[_rng.randi_range(course.size() / 3, course.size() * 2 / 3)]
			var side := ahead.rotated((1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(0.8, 1.3))
			_river(join - side * size * _rng.randf_range(0.2, 0.35), join, width * 0.35, width * 0.7)
	_lakes(lake_share)

## True when there is water at `coords`.
func is_wet(coords : Vector2i) -> bool:
	return _has(coords) and cells[coords.x + coords.y * _size] != DRY

## True when there is water within `reach` cells of `coords`. It looks at every other cell.
func is_near(coords : Vector2i, reach : int) -> bool:
	for y in range(-reach, reach + 1, 2):
		for x in range(-reach, reach + 1, 2):
			if x * x + y * y <= reach * reach and is_wet(coords + Vector2i(x, y)):
				return true
	return false

## The water for a save, packed small.
func saved() -> PackedByteArray:
	return cells.compress(FileAccess.COMPRESSION_ZSTD)

## Puts back the water of a save, on a grid `size` cells wide. A save from before there was water has none.
func restore(packed : PackedByteArray, size : int) -> void:
	_size = size
	cells = packed.decompress(size * size, FileAccess.COMPRESSION_ZSTD) if not packed.is_empty() else PackedByteArray()
	if cells.size() != size * size:
		cells.resize(size * size)
		cells.fill(DRY)

func _has(coords : Vector2i) -> bool:
	return coords.x >= 0 and coords.y >= 0 and coords.x < _size and coords.y < _size

func _is_land(coords : Vector2i) -> bool:
	return _has(coords) and _lands[coords.x + coords.y * _size] != YardGround.Land.NONE

## Runs a river from `from` to `to` in slow bends, `first` cells wide at the start and `last` at the end. It stops where
## it leaves the world or meets water that was there before it. Returns the points of its middle that are on the world.
func _river(from : Vector2, to : Vector2, first : float, last : float) -> PackedVector2Array:
	var course := PackedVector2Array()
	var line := _rng.randf() * 10000.0
	var length := from.distance_to(to)
	var at := from
	var before := cells.duplicate()
	for i in range(ceili(length * 4.0 / RIVER_STEP)):
		var left := at.distance_to(to)
		if left < 1.0:
			break
		_noise.fractal_octaves = 2
		_noise.frequency = BEND_FREQUENCY
		# The bends fade out near the end, so it gets there.
		var swing := _noise.get_noise_2d(i * RIVER_STEP, line) * 2.0 * SWING * minf(left / 12.0, 1.0)
		var step := (to - at).normalized().rotated(swing) * RIVER_STEP
		at += step
		if not _is_land(Vector2i(at)):
			if course.size() > length * 0.5:
				break
			continue
		if before[int(at.x) + int(at.y) * _size] != DRY:
			break
		course.append(at)
		_noise.frequency = WIDTH_FREQUENCY
		var wide := lerpf(first, last, 1.0 - left / length) * (1.0 + 0.5 * _noise.get_noise_2d(line, i * RIVER_STEP))
		_dig(at, maxf(wide * 0.5, 0.75), _way_of(step))
	return course

## Makes the cells within `radius` of `at` water that runs `way`.
func _dig(at : Vector2, radius : float, way : int) -> void:
	for y in range(floori(at.y - radius), ceili(at.y + radius) + 1):
		for x in range(floori(at.x - radius), ceili(at.x + radius) + 1):
			var coords := Vector2i(x, y)
			if (Vector2(coords) + Vector2(0.5, 0.5)).distance_to(at) <= radius and _is_land(coords):
				cells[x + y * _size] = way

## Which of the 8 ways on the screen a step of `step` cells goes, from 1.
func _way_of(step : Vector2) -> int:
	var seen := Vector2(step.x * Grid.CELL_STEP.x - step.y * Grid.ROW_LEAN, step.y * Grid.CELL_STEP.y)
	return posmod(roundi(seen.angle() / (TAU / 8.0)), 8) + 1

## Fills the lowest `share` of the ground, by the same kind of noise as the light and dark land, with still water.
func _lakes(share : float) -> void:
	if share <= 0.0:
		return
	_noise.fractal_octaves = 3
	_noise.frequency = LAKE_FREQUENCY
	var heights := PackedFloat32Array()
	heights.resize(_size * _size)
	var sorted := PackedFloat32Array()
	for y in range(_size):
		for x in range(_size):
			var i := x + y * _size
			heights[i] = INF
			if _lands[i] != YardGround.Land.NONE:
				heights[i] = _noise.get_noise_2d(x + 5000.0, y)
				sorted.append(heights[i])
	sorted.sort()
	var level := sorted[clampi(int(sorted.size() * share), 0, sorted.size() - 1)]
	var seen := PackedByteArray()
	seen.resize(_size * _size)
	for start in range(heights.size()):
		if heights[start] >= level or seen[start] == 1:
			continue
		seen[start] = 1
		var lake := PackedInt32Array([start])
		var next := 0
		while next < lake.size():
			var coords := Vector2i(lake[next] % _size, lake[next] / _size)
			next += 1
			for side in NEAR:
				var near := coords + side
				var i := near.x + near.y * _size
				if _has(near) and seen[i] == 0 and heights[i] < level:
					seen[i] = 1
					lake.append(i)
		if lake.size() >= LAKE_LEAST_CELLS:
			for i in lake:
				cells[i] = STILL

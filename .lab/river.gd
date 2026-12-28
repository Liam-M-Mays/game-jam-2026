extends RefCounted
## Experiment: makes a river as a map of art pixels: depth from the shore (+ in water), way along, way across.
const REACH := 46.0
var origin : Vector2i
var size : Vector2i
var lines : Array = []   # each: {points: PackedVector2Array, widths: PackedFloat32Array}
var ponds : Array = []   # Vector4 x, y, rx, ry
var islands : Array = []
var cells := false
var path := {}

## A river that only runs along the grid's own two directions, so its banks follow the cells.
func walk_cells(from : Vector2, rows : int, wide : int, noise_seed : int) -> void:
	cells = true
	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed
	var at := cell_at(Vector2i(from))
	var points := PackedVector2Array()
	var left := rng.randi_range(4, 7)
	for k in rows:
		for i in wide: path[at + Vector2i(i, 0)] = true
		points.append(Vector2(8 * at.x - 5 * at.y + 4 * (wide - 1), 5 * at.y))
		at.y += 1
		left -= 1
		if left <= 0:
			left = rng.randi_range(5, 9)
			var go := -rng.randi_range(2, 5)
			for step in absi(go):
				at.x += signi(go)
				for i in wide:
					for deep in 3: path[at + Vector2i(i, deep)] = true
				points.append(Vector2(8 * at.x - 5 * (at.y + 1) + 4 * (wide - 1), 5 * (at.y + 1)))
			at.y += 2
	var widths := PackedFloat32Array(); widths.resize(points.size()); widths.fill(4.0 * wide)
	lines.append({"points": points, "widths": widths})

func line(a : Vector2, b : Vector2, bend : float, waves : float, w0 : float, w1 : float, noise_seed : int, sway := 0.25) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = 1.0
	noise.fractal_octaves = 2
	var points := PackedVector2Array()
	var widths := PackedFloat32Array()
	var side := (b - a).normalized().orthogonal()
	var n := ceili(a.distance_to(b) / 5.0)
	for i in n + 1:
		var t := float(i) / n
		var hold := minf(1.0, minf(t, 1.0 - t) * 6.0)
		points.append(a.lerp(b, t) + side * noise.get_noise_1d(t * waves) * bend * 2.2 * hold)
		widths.append(lerpf(w0, w1, t) * (1.0 + sway * noise.get_noise_1d(50.0 + t * waves * 2.5) * 2.0))
	lines.append({"points": points, "widths": widths})

func bake() -> ImageTexture:
	var count := size.x * size.y
	var edge := PackedFloat32Array(); edge.resize(count); edge.fill(-99.0)
	var near := PackedFloat32Array(); near.resize(count); near.fill(1e9)
	var along := PackedFloat32Array(); along.resize(count)
	var across := PackedFloat32Array(); across.resize(count); across.fill(99.0)
	var start := 0.0
	for l in lines:
		var pts : PackedVector2Array = l.points
		var wid : PackedFloat32Array = l.widths
		var s := start
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var ab := b - a
			var len := ab.length()
			var dir := ab / len
			var box := Rect2(a, Vector2.ZERO).expand(b).grow(REACH)
			for y in range(maxi(int(box.position.y) - origin.y, 0), mini(int(box.end.y) - origin.y, size.y)):
				for x in range(maxi(int(box.position.x) - origin.x, 0), mini(int(box.end.x) - origin.x, size.x)):
					var p := Vector2(origin.x + x + 0.5, origin.y + y + 0.5)
					var t := clampf((p - a).dot(dir), 0.0, len)
					var d := p.distance_to(a + dir * t)
					var k := x + y * size.x
					edge[k] = maxf(edge[k], lerpf(wid[i], wid[i + 1], t / len) - d)
					if d < near[k]:
						near[k] = d
						along[k] = s + t
						across[k] = dir.cross(p - a)
			s += len
		start += 1000.0
	var water := PackedByteArray(); water.resize(count)
	for y in size.y:
		for x in size.x:
			var k := x + y * size.x
			var p := Vector2(origin.x + x + 0.5, origin.y + y + 0.5)
			var on := edge[k] > 0.0
			for q : Vector4 in ponds:
				on = on or pow((p.x - q.x) / q.z, 2) + pow((p.y - q.y) / q.w, 2) < 1.0 + 0.16 * sin(p.angle_to_point(Vector2(q.x, q.y)) * 3.0) + 0.1 * sin(p.angle_to_point(Vector2(q.x, q.y)) * 7.0)
			for q : Vector4 in islands:
				on = on and pow((p.x - q.x) / q.z, 2) + pow((p.y - q.y) / q.w, 2) > 1.0
			water[k] = 1 if on else 0
	if cells:
		for y in size.y:
			for x in size.x:
				water[x + y * size.x] = 1 if path.has(cell_at(origin + Vector2i(x, y))) else 0
	var inside := _distance(water, 0)
	var outside := _distance(water, 1)
	var data := PackedFloat32Array(); data.resize(count * 4)
	for k in count:
		data[k * 4] = inside[k] if water[k] == 1 else -outside[k]
		data[k * 4 + 1] = along[k]
		data[k * 4 + 2] = across[k]
	return ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAF, data.to_byte_array()))

## The grid cell a pixel is in: 8 by 5, leaning right.
static func cell_at(p : Vector2i) -> Vector2i:
	return Vector2i(floori((p.x + p.y + 4.0) / 8.0), floori((p.y + 2.5) / 5.0))

## How far each pixel is from the nearest pixel whose value is `target`.
func _distance(water : PackedByteArray, target : int) -> PackedFloat32Array:
	var d := PackedFloat32Array(); d.resize(water.size())
	for k in water.size():
		d[k] = 0.0 if water[k] == target else 999.0
	var w := size.x
	for y in size.y:
		for x in w:
			var k := x + y * w
			var v := d[k]
			if v == 0.0: continue
			if x > 0: v = minf(v, d[k - 1] + 1.0)
			if y > 0:
				v = minf(v, d[k - w] + 1.0)
				if x > 0: v = minf(v, d[k - w - 1] + 1.41)
				if x < w - 1: v = minf(v, d[k - w + 1] + 1.41)
			d[k] = v
	for y in range(size.y - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var k := x + y * w
			var v := d[k]
			if v == 0.0: continue
			if x < w - 1: v = minf(v, d[k + 1] + 1.0)
			if y < size.y - 1:
				v = minf(v, d[k + w] + 1.0)
				if x < w - 1: v = minf(v, d[k + w + 1] + 1.41)
				if x > 0: v = minf(v, d[k + w - 1] + 1.41)
			d[k] = v
	return d

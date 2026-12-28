extends Node
const PAL := "res://.lab/pal.hex"
enum { FOREST, MEADOW, DRY, ROCKY, MARSH }
const COLORS : Array[Color] = [Color("3d6f43"), Color("61a53f"), Color("939446"), Color("807b7a"), Color("5d9b79")]
## How likely each kind is on each biome, in the enum's order.
const GROWS := {
	"tree.tscn": [0.35, 0.5, 0.12, 0.05, 0.3], "big-tree.tscn": [1.0, 0.06, 0.03, 0.0, 0.25],
	"rock.tscn": [0.15, 0.3, 0.4, 1.0, 0.1], "big-rock.tscn": [0.06, 0.03, 0.12, 1.0, 0.03], "george_bush.tscn": [0.3, 0.6, 0.1, 0.0, 0.8],
}
var VIEW := Vector2i(384, 216)
var grid : Grid
var yard : Node2D
var cam : Camera2D
var mat : ShaderMaterial
var biome := {}
var water := {}
var home : Vector2i
var out := "user://lab/"
var lake : Vector2i

func grab(name : String, size := VIEW) -> void:
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(size.x, size.y, Image.INTERPOLATE_NEAREST)
	img.save_png(out + name + ".png")

func look(at : Vector2, view : Vector2i) -> void:
	VIEW = view
	cam.global_position = at.round()
	cam.zoom = Vector2.ONE * (get_viewport().get_visible_rect().size.x / view.x)
	cam.reset_smoothing()

func at_of(c : Vector2i) -> Vector2: return Vector2(8 * c.x - 5 * c.y, 5 * c.y)

## Two very slow noises, warm and wet, read once per cell. Together they say the biome, so areas are large
## and dry land never touches a marsh.
func make_biomes(noise_seed : int) -> void:
	var warm := FastNoiseLite.new(); warm.seed = noise_seed; warm.frequency = 0.0011; warm.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; warm.fractal_octaves = 3
	var wet := FastNoiseLite.new(); wet.seed = noise_seed + 100; wet.frequency = 0.0010; wet.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; wet.fractal_octaves = 3
	for c : Vector2i in grid._coords_of.values():
		# High and low land is read once for a block of cells, so its sides run along the grid in long straight pieces.
		var block := at_of(Vector2i(floori(c.x / 7.0) * 7 + 3, floori(c.y / 6.0) * 6 + 3))
		var p := at_of(c)
		var b := wet.get_noise_2dv(p)
		var kind := MEADOW
		if b > 0.06: kind = FOREST
		elif warm.get_noise_2dv(p) > 0.16: kind = DRY
		if wet.get_noise_2dv(block) > 0.30: kind = MARSH
		elif warm.get_noise_2dv(block) < -0.22 and wet.get_noise_2dv(block) <= 0.06: kind = ROCKY
		biome[c] = kind

## Still water: a few boxes of cells laid over each other. Cells far enough from the shore are deep.
func pool(at : Vector2i, boxes : Array) -> void:
	var made := {}
	for box : Rect2i in boxes:
		for x in range(box.position.x, box.end.x):
			for y in range(box.position.y, box.end.y): made[at + Vector2i(x, y)] = 3
	for c : Vector2i in made:
		var deep := true
		for x in range(-3, 4):
			for y in range(-2, 3): deep = deep and made.has(c + Vector2i(x, y))
		water[c] = 4 if deep else 3

func high(c : Vector2i) -> int:
	return 0 if water.has(c) else [6, 6, 6, 12, 2][biome.get(c, MEADOW)]

## A river of cells. It only runs down the grid's lean or straight left, so its sides stay straight.
func make_river(from : Vector2i, steps : int, wide : int, river_seed : int, lake_at := -1) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = river_seed
	var at := from
	var down := rng.randi_range(8, 16)
	for k in steps:
		for i in wide: water[at + Vector2i(i, 0)] = 1
		at.y += 1
		down -= 1
		if k == lake_at:
			for y in range(-6, 7):
				for x in range(-9 + absi(y) / 2, 10 - absi(y) / 2): water[at + Vector2i(x, y)] = 1
		if down <= 0:
			down = rng.randi_range(8, 20)
			var go := rng.randi_range(4, 14)
			for x in range(-go, wide):
				for y in wide: water[at + Vector2i(x, y)] = 2
			at += Vector2i(-go, wide)

func upload() -> void:
	var n := grid.grid_size
	var img := Image.create_empty(n, n, false, Image.FORMAT_RG8)
	for c : Vector2i in biome: img.set_pixel(c.x, c.y, Color8(biome[c], water.get(c, 0), 0))
	mat.set_shader_parameter("cell_map", ImageTexture.create_from_image(img))
	var pal : Array[Color] = []
	for line in FileAccess.get_file_as_string(PAL).split("\n"): if line.strip_edges().length() == 6: pal.append(Color(line.strip_edges()))
	var k := COLORS.size()
	var table := Image.create_empty(k, k + 1, false, Image.FORMAT_RGB8)
	for x in k:
		table.set_pixel(x, 0, COLORS[x])
		for y in k:
			var mid := COLORS[x].lerp(COLORS[y], 0.5)
			var best := pal[0]
			for q in pal: if _far(q, mid) < _far(best, mid): best = q
			table.set_pixel(x, y + 1, best)
	mat.set_shader_parameter("colors", ImageTexture.create_from_image(table))

func _far(a : Color, b : Color) -> float: return pow(a.r - b.r, 2) * 0.3 + pow(a.g - b.g, 2) * 0.59 + pow(a.b - b.b, 2) * 0.2

func grow(rng : RandomNumberGenerator) -> void:
	for item : Standing in grid.all_standing(): grid.remove(grid.wake(item))
	for i in 3: await get_tree().process_frame
	var spots : Array = biome.keys()
	for s in grid._spawnables:
		var table : Array = GROWS[s.scene.resource_path.get_file()]
		var made := 0
		for k in s.target * 6:
			if made >= s.target: break
			var c : Vector2i = spots[rng.randi() % spots.size()]
			if rng.randf() > table[biome[c]]: continue
			var cells := grid._free_cells(c, s.footprint)
			if cells.is_empty() or (c - home).length() < 5: continue
			var wet := false
			for x in range(-1, 3): wet = wet or water.has(c + Vector2i(x, 0)) or water.has(c + Vector2i(x, -1))
			# Nothing grows where the side of higher land hangs down.
			for x in range(-1, 3):
				for y in [1, 2]: wet = wet or high(c + Vector2i(x, -y)) > high(c)
			if wet: continue
			grid._add_standing(s, cells)
			made += 1

func put(path : String, at : Vector2i) -> Building:
	var b : Building = load("res://assets/Scenes/Buildings/%s.tscn" % path).instantiate()
	var cells : Array[Cell] = []
	for i in b.footprint:
		var c := grid.cell_at_coords(at + Vector2i(i, 0))
		if c == null or c.occupant is Building: b.free(); return null
		if c.occupant is Standing: grid.remove(grid.wake(c.occupant))
		cells.append(c)
	grid.place(b, cells)
	b.complete()
	return b

func _ready() -> void:
	SaveGame.path = "user://test_only.dat"
	get_tree().create_timer(90).timeout.connect(get_tree().quit)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	var seed_no := int(OS.get_environment("LAB_SEED")) if OS.has_environment("LAB_SEED") else 12345
	var scene : Node = load("res://assets/Scenes/Levels/ground.tscn").instantiate()
	scene.find_child("Grid", true, false).generation_seed = seed_no
	add_child(scene)
	grid = scene.find_child("Grid", true, false)
	scene.get_node("HUD").queue_free()
	yard = scene.get_node("Yard/Yard")
	cam = get_viewport().get_camera_2d()
	cam.set_process(false); cam.position_smoothing_enabled = false
	mat = ShaderMaterial.new(); mat.shader = load("res://.lab/deep.gdshader")
	mat.set_shader_parameter("yard_at", yard.global_position)
	yard.material = mat
	var t0 := Time.get_ticks_msec()
	make_biomes(seed_no)
	print("biomes for ", biome.size(), " cells in ", Time.get_ticks_msec() - t0, " ms")
	# Home: the meadow cell nearest the middle with only meadow round it.
	var hall := TownHall.find_town_hall()
	var middle := yard.global_position
	var best := INF
	for c : Vector2i in biome:
		var d := at_of(c).distance_to(middle)
		if d < best and biome[c] == MEADOW:
			var ok := true
			for o in [Vector2i(9, 0), Vector2i(-9, 0), Vector2i(5, 10), Vector2i(-5, -10)]: ok = ok and biome.get(c + o, -1) == MEADOW
			if ok: best = d; home = c
	grid.lift(hall); grid.place(hall, [grid.cell_at_coords(home), grid.cell_at_coords(home + Vector2i(1, 0))] as Array[Cell])
	# The river passes right of home, from the top edge to the bottom edge of the world.
	# It starts at the top right edge: the same river is moved up its own line until it leaves the world.
	make_river(Vector2i.ZERO, 420, 4, 11, 190)
	var pass_by := home + Vector2i(24, 0)
	var mark := Vector2i(9999, 0)
	for c : Vector2i in water: if c.y == 170 and c.x < mark.x: mark = c
	var moved := {}
	for c : Vector2i in water: moved[c - mark + pass_by] = water[c]
	water = moved
	pool(home + Vector2i(-6, 11), [Rect2i(0, 0, 9, 4), Rect2i(2, -1, 5, 6)])
	lake = home
	for c : Vector2i in water: if water[c] == 1 and c.y == home.y + 44: lake = c; break
	pool(lake, [Rect2i(-13, -5, 24, 10), Rect2i(-7, -8, 21, 8), Rect2i(-15, 0, 18, 9)])
	upload()
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	await grow(rng)
	for i in 5: put("small_hut", home + Vector2i(-7 + i, 4)); put("small_hut", home + Vector2i(-7 + i, 5))
	put("lumberjack", home + Vector2i(-6, -4)); put("miner", home + Vector2i(-9, 0))
	var barn := put("barn", home + Vector2i(-11, -6))
	if barn: for o in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)]: put("farm", home + Vector2i(-11, -6) + o).frame = 4
	for i in 45: await get_tree().process_frame
	get_tree().paused = true
	for item in grid._hovered: if item.node != null: item.node._set_hovered(false)
	var views := {"home": at_of(home) + Vector2(-15, 0)}
	for want : int in [ROCKY, MARSH]:
		var near := INF
		for c : Vector2i in biome:
			var other : int = biome.get(c + Vector2i(0, 1), want)
			if biome[c] == want and (want == ROCKY and other != ROCKY and other != MARSH and biome.get(c + Vector2i(1, 0), want) != want or want == MARSH and biome.get(c - Vector2i(0, 1), want) != want):
				var d := at_of(c).distance_to(at_of(home))
				if d < near and not water.has(c + Vector2i(6, 0)): near = d; views["edge%d" % want] = at_of(c) + Vector2(-20, 5)
	var by := home
	var gap := INF
	for c : Vector2i in water:
		if water[c] == 2 and biome.has(c) and at_of(c).distance_to(at_of(home) + Vector2(110, 10)) < gap: gap = at_of(c).distance_to(at_of(home) + Vector2(110, 10)); by = c
	views["river"] = at_of(by)
	var styles := {"1": [1, true], "2": [2, true]}
	for v : String in views:
		look(views[v], Vector2i(240, 135)); await get_tree().process_frame
		for n : String in styles:
			mat.set_shader_parameter("cell_style", styles[n][0]); mat.set_shader_parameter("terraces", styles[n][1])
			grab("d_%s_%s" % [v, n])
	look(at_of(home) + Vector2(20, 0), Vector2i(768, 432)); await get_tree().process_frame
	mat.set_shader_parameter("cell_style", 1); grab("d_wide")
	mat.set_shader_parameter("cell_style", 2); grab("d_wide2")
	mat.set_shader_parameter("cell_style", 1)
	for w : Array in [["river", views["river"]], ["pond", at_of(home) + Vector2(-60, 35)], ["lake", at_of(lake) + Vector2(5, 0)]]:
		look(w[1], Vector2i(240, 135)); await get_tree().process_frame
		for still in (1 if w[0] == "river" else 2):
			mat.set_shader_parameter("still_style", still)
			for f in 48:
				mat.set_shader_parameter("frame_no", f); grab("d_%s%d_%02d" % [w[0], still, f])
	get_tree().quit()

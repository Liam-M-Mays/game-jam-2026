extends Node
## A test of how water could look, not part of the game. It lays a river, a lake and a pond on the ground world,
## saves pictures to user://lab/ and quits. It never touches the saved village.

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

## The game's own light and dark land.
func make_biomes(_noise_seed : int) -> void:
	for c : Vector2i in grid._coords_of.values(): biome[c] = grid._lands[c.x + c.y * grid.grid_size]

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
		water[c] = 3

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

## Hands the shader one pixel a cell: red is dark land, green is water (1 runs down, 2 runs left, 3 is still).
func upload() -> void:
	var n := grid.grid_size
	var img := Image.create_empty(n, n, false, Image.FORMAT_RG8)
	for c : Vector2i in biome: img.set_pixel(c.x, c.y, Color8(biome[c], water.get(c, 0), 0))
	mat.set_shader_parameter("cell_map", ImageTexture.create_from_image(img))

## Uses the game's own spawning. The big trees and rocks already grow where this number is low, and the small ones where it is high.
func grow() -> void:
	for item : Standing in grid.all_standing(): grid.remove(grid.wake(item))
	for i in 3: await get_tree().process_frame
	for c : Vector2i in water:
		for x in range(-1, 2):
			if grid.cell_at_coords(c + Vector2i(x, 0)) != null: grid._keep_clear.append(grid.cell_at_coords(c + Vector2i(x, 0)))
	grid._generate_resources()
	for i in 3: await get_tree().process_frame

func put(path : String, at : Vector2i) -> Building:
	var b : Building = load("res://assets/Scenes/Buildings/%s.tscn" % path).instantiate()
	for c in grid.cells_under(grid.to_global(grid.cell_at_coords(at).position), b.footprint, b.footprint_depth):
		if c.occupant is Standing: grid.remove(grid.wake(c.occupant))
	var cells := grid._free_cells(at, b.footprint, b.footprint_depth)
	if cells.is_empty(): b.free(); return null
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
	mat = ShaderMaterial.new(); mat.shader = load("res://.lab/water.gdshader")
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
		if d < best and biome[c] == 0:
			var ok := true
			for o in [Vector2i(9, 0), Vector2i(-9, 0), Vector2i(5, 10), Vector2i(-5, -10)]: ok = ok and biome.get(c + o, -1) == 0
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
	pool(home + Vector2i(12, -9), [Rect2i(0, 0, 9, 4), Rect2i(2, -1, 5, 6)])
	lake = home
	for c : Vector2i in water: if water[c] == 1 and c.y == home.y + 44: lake = c; break
	pool(lake, [Rect2i(-13, -5, 24, 10), Rect2i(-7, -8, 21, 8), Rect2i(-15, 0, 18, 9)])
	upload()
	await grow()
	for i in 5: put("small_hut", home + Vector2i(-7 + i, 4)); put("small_hut", home + Vector2i(-7 + i, 5))
	put("lumberjack", home + Vector2i(-6, -4)); put("miner", home + Vector2i(-9, 0))
	var barn := put("barn", home + Vector2i(-11, -6))
	if barn: for o in [Vector2i(-1, 1), Vector2i(-1, 2), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2)]: put("farm", home + Vector2i(-11, -6) + o).frame = 4
	for i in 45: await get_tree().process_frame
	get_tree().paused = true
	for item in grid._hovered: if item.node != null: item.node._set_hovered(false)
	var by := home
	var gap := INF
	for c : Vector2i in water:
		if water[c] == 2 and biome.has(c) and at_of(c).distance_to(at_of(home) + Vector2(110, 10)) < gap: gap = at_of(c).distance_to(at_of(home) + Vector2(110, 10)); by = c
	for v : Array in [["river", at_of(by) + Vector2(-10, -22)], ["lake", at_of(lake) + Vector2(5, 0)]]:
		look(v[1], Vector2i(240, 135)); await get_tree().process_frame
		for f in 48:
			mat.set_shader_parameter("frame_no", f); grab("w_%s_%02d" % [v[0], f])
	get_tree().quit()

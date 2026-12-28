extends Node
## Renders the options at art scale: one image pixel is one art pixel.
const River := preload("res://.lab/river.gd")
var VIEW := Vector2i(384, 216)
var grid : Grid
var yard : Node2D
var cam : Camera2D
var mat : ShaderMaterial
var out := "user://lab/"

func put(path : String, at : Vector2i) -> Building:
	var b : Building = load("res://assets/Scenes/Buildings/%s.tscn" % path).instantiate()
	var cells : Array[Cell] = []
	for i in b.footprint:
		var c := grid.cell_at_coords(at + Vector2i(i, 0))
		if c.occupant is Standing: grid.remove(grid.wake(c.occupant))
		cells.append(c)
	grid.place(b, cells)
	b.complete()
	return b

func grab() -> Image:
	RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(VIEW.x, VIEW.y, Image.INTERPOLATE_NEAREST)
	return img

func use_river(r : RefCounted) -> void:
	mat.set_shader_parameter("has_river", r != null)
	if r == null: return
	var t0 := Time.get_ticks_msec()
	mat.set_shader_parameter("river_tex", r.bake())
	mat.set_shader_parameter("river_origin", Vector2(r.origin))
	print("river baked in ", Time.get_ticks_msec() - t0, " ms")

func rivers(mid : Vector2) -> Dictionary:
	var made := {}
	for name in ["meander", "lake", "braided", "cells"]:
		var r := River.new()
		r.size = Vector2i(VIEW.x + 40, VIEW.y + 40)
		r.origin = Vector2i(mid) - r.size / 2
		var at := func(x : float, y : float) -> Vector2: return mid + Vector2(x, y)
		match name:
			"meander":
				r.line(at.call(165, -135), at.call(25, 135), 26.0, 5.0, 8.0, 12.0, 4)
			"cells":
				r.walk_cells(at.call(195, -130), 60, 3, 5)
			"lake":
				r.line(at.call(150, -135), at.call(105, 10), 14.0, 4.0, 5.0, 8.0, 9)
				r.line(at.call(215, 20), at.call(110, 22), 9.0, 4.0, 3.0, 5.0, 12)
				r.line(at.call(100, 30), at.call(20, 135), 12.0, 4.0, 8.0, 10.0, 21)
				var c : Vector2 = at.call(112, 18)
				r.ponds.append(Vector4(c.x, c.y, 44, 27))
			"braided":
				r.line(at.call(175, -135), at.call(20, 135), 18.0, 4.0, 13.0, 19.0, 4, 0.35)
				for spot in [0.33, 0.47, 0.62, 0.74]:
					var pts : PackedVector2Array = r.lines[0].points
					var q := pts[int(spot * pts.size())]
					r.islands.append(Vector4(q.x + 3, q.y, 8.0 + 6.0 * sin(spot * 20.0) * 0.5, 5.0))
		made[name] = r
	return made

func _ready() -> void:
	SaveGame.path = "user://test_only.dat"
	get_tree().create_timer(100).timeout.connect(get_tree().quit)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	var scene : Node = load("res://assets/Scenes/Levels/ground.tscn").instantiate()
	scene.find_child("Grid", true, false).generation_seed = int(OS.get_environment("LAB_SEED")) if OS.has_environment("LAB_SEED") else 12345
	add_child(scene)
	grid = scene.find_child("Grid", true, false)
	scene.get_node("HUD").queue_free()
	yard = scene.get_node("Yard/Yard")
	if OS.get_environment("LAB_VIEW") == "near": VIEW = Vector2i(256, 144)
	var hall := TownHall.find_town_hall()
	var h := grid.coords_of(hall.cells[0])
	for i in 5: put("small_hut", h + Vector2i(-7 + i, 4)); put("small_hut", h + Vector2i(-7 + i, 5))
	put("lumberjack", h + Vector2i(-6, -4)); put("miner", h + Vector2i(-9, 0))
	var barn := put("barn", h + Vector2i(-11, -6))
	for o in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)]: put("farm", grid.coords_of(barn.cells[0]) + o).frame = 4
	for i in 50: await get_tree().process_frame
	get_tree().paused = true
	for item in grid._hovered:
		if item.node != null: item.node._set_hovered(false)
	cam = get_viewport().get_camera_2d()
	cam.set_process(false)
	var old : ShaderMaterial = yard.material
	mat = ShaderMaterial.new()
	mat.shader = load("res://.lab/lab.gdshader")
	mat.set_shader_parameter("noise_tex", old.get_shader_parameter("noise_tex"))
	yard.material = mat
	cam.position_smoothing_enabled = false
	cam.global_position = (hall.global_position + Vector2(20, 5)).round()
	cam.zoom = Vector2.ONE * (get_viewport().get_visible_rect().size.x / VIEW.x)
	cam.reset_smoothing()
	await get_tree().process_frame
	var mid := cam.global_position - yard.global_position
	var made := rivers(mid)
	var jobs := OS.get_environment("LAB").split(",")
	if jobs.has("ground"):
		var wide := VIEW
		for g in 5:
			mat.set_shader_parameter("ground_style", g)
			grab().save_png(out + "ground_%d.png" % g)
	clear_water(made)
	for i in 3: await get_tree().process_frame
	if jobs.has("shape"):
		set_all({"ground_style": 2, "water_style": 4, "bank_style": 1})
		for name in made:
			use_river(made[name])
			grab().save_png(out + "shape_%s.png" % name)
	if jobs.has("lake"):
		set_all({"ground_style": 2, "bank_style": 1, "water_style": 4})
		use_river(made["lake"])
		for f in 48:
			mat.set_shader_parameter("frame_no", f)
			grab().save_png(out + "lake_%02d.png" % f)
		mat.set_shader_parameter("frame_no", 0)
	if jobs.has("water"):
		set_all({"ground_style": 2, "bank_style": 1})
		use_river(made["meander"])
		for w in [1, 2, 3, 4]:
			mat.set_shader_parameter("water_style", w)
			for f in 48:
				mat.set_shader_parameter("frame_no", f)
				grab().save_png(out + "water_%d_%02d.png" % [w, f])
	if jobs.has("color"):
		set_all({"ground_style": 2, "water_style": 4})
		use_river(made["meander"])
		for ramp in 3:
			for bank in 3:
				set_all({"water_ramp": ramp, "bank_style": bank})
				grab().save_png(out + "color_%d_%d.png" % [ramp, bank])
	if jobs.has("lands"):
		await grow_on_lands(hall)
		set_all({"ground_style": 5, "has_river": false})
		grab().save_png(out + "ground_5.png")
	get_tree().quit()

## Patches of land from cell noise with bent borders. The woods get the trees and rocks, as the dark grass does now.
func grow_on_lands(hall : Building) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 31
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.frequency = 0.013
	noise.domain_warp_enabled = true
	noise.domain_warp_amplitude = 28.0
	noise.domain_warp_frequency = 0.02
	noise.domain_warp_fractal_octaves = 3
	var img := noise.get_image(1024, 1024, false, false, true)
	mat.set_shader_parameter("lands_tex", ImageTexture.create_from_image(img))
	var value := func(at : Vector2) -> float:
		var q := Vector2i((at - yard.global_position).floor()) + Vector2i(512, 512)
		return img.get_pixel(posmod(q.x, 1024), posmod(q.y, 1024)).r
	var shift := fposmod(0.62 - value.call(hall.global_position), 1.0)
	mat.set_shader_parameter("lands_shift", shift)
	for item : Standing in grid.all_standing(): grid.remove(grid.wake(item))
	for i in 3: await get_tree().process_frame
	for cell : Cell in grid._coords_of:
		var l := fposmod(value.call(grid.to_global(cell.position)) + shift, 1.0)
		grid._edge_distance[grid._coords_of[cell]] = 0.15 if l < 0.28 else (0.5 if l < 0.55 else (0.7 if l < 0.9 else 0.4))
	grid._generate_resources()
	for i in 3: await get_tree().process_frame

func set_all(values : Dictionary) -> void:
	for k in values: mat.set_shader_parameter(k, values[k])

## Takes the trees and rocks off every pixel that is water in any of the rivers.
func clear_water(made : Dictionary) -> void:
	var maps := []
	for name in made:
		var r = made[name]
		maps.append([r.origin, r.bake().get_image()])
	for item : Standing in grid.all_standing():
		var p := grid.to_global(item.position) - yard.global_position
		for m in maps:
			var q := Vector2i(p) - (m[0] as Vector2i)
			for dx in [0, 5, 9]:
				var img : Image = m[1]
				if q.x + dx >= 0 and q.y >= 0 and q.x + dx < img.get_width() and q.y < img.get_height() and img.get_pixel(q.x + dx, q.y).r > -5.0 and item.kind != null and grid.cell_at_coords(grid.coords_of(item.cells[0])).occupant == item:
					grid.remove(grid.wake(item))
					break

extends Sprite2D
class_name GridObject

const OUTLINE_SHADER := preload("res://assets/Shaders/outline.gdshader")
const FLASH_DURATION := 0.12
const SHAKE_DURATION := 0.3
const SHAKE_DISTANCE := 1.5
const REJECT_COLOR := Color(1, 0.15, 0.15)
const HOVER_CELL_ALPHA := 0.5

@export var area : Area2D
@export_range(1, 4) var footprint := 1
@export_range(1, 4) var footprint_depth := 1
@export var effect_offset := Vector2.ZERO
@export var hoverable := true

var grid : Grid
var cells : Array[Cell] = []

var _base_scale : Vector2
var _base_offset : Vector2
var _tweens := {}
## The box meeples walk around, read from the "Base" child. See walk_base.
var _walk_base := Rect2()
var _walk_base_read := false

func _ready() -> void:
	_base_scale = scale
	_base_offset = offset
	material = ShaderMaterial.new()
	material.shader = OUTLINE_SHADER
	_refresh_region()
	texture_changed.connect(_refresh_region)
	frame_changed.connect(_refresh_region)
	area.input_event.connect(_on_area_input_event)
	area.mouse_entered.connect(_set_hovered.bind(true))
	area.mouse_exited.connect(_set_hovered.bind(false))
	# The Base is only read, once. Freeing it now, not at the end of the frame, saves a node per
	# building while a save loads.
	walk_base()
	var base := get_node_or_null(^"Base")
	if base != null:
		base.free()

func _on_clicked() -> void:
	pass

## The box at the foot of the art that meeples walk around, in art pixels from the first cell's position.
## It is the ReferenceRect child named "Base", drawn only in the editor. With no Base, meeples walk over it.
## WalkGrid keeps the box inside the object's own cells, whatever it says.
func walk_base() -> Rect2:
	if not _walk_base_read:
		_walk_base_read = true
		var base := get_node_or_null(^"Base") as ReferenceRect
		# The offsets, not position and size: those are only worked out once the rect is in the tree.
		if base != null:
			_walk_base = Rect2(base.offset_left, base.offset_top, base.offset_right - base.offset_left, base.offset_bottom - base.offset_top)
	return _walk_base

## True when meeples walk around this object's base.
func blocks_walking() -> bool:
	return walk_base().has_area()

func set_selected(on : bool, tint := Color.WHITE) -> void:
	material.set_shader_parameter("selected", on)
	material.set_shader_parameter("select_tint", tint)

func flash(color := Color.WHITE) -> void:
	_start_flash(color).tween_property(material, "shader_parameter/flash", 0.0, FLASH_DURATION)

func reject() -> void:
	flash(REJECT_COLOR)
	offset.x = _base_offset.x
	var tween := _tween(&"shake")
	var step := SHAKE_DURATION / 5.0
	for x in [1.0, -1.0, 0.5, -0.5, 0.0]:
		tween.tween_property(self, "offset:x", _base_offset.x + x * SHAKE_DISTANCE, step)

func spawn_effect(scene : PackedScene, z_offset := 0) -> void:
	var effect : AnimatedSprite2D = scene.instantiate()
	effect.position = position + (_base_offset + effect_offset) * _base_scale
	effect.scale = _base_scale
	effect.z_index = z_index + z_offset
	effect.animation_finished.connect(effect.queue_free)
	get_parent().add_child(effect)
	effect.play()

func _start_flash(color : Color) -> Tween:
	material.set_shader_parameter("flash_color", color)
	material.set_shader_parameter("flash", 1.0)
	return _tween(&"flash")

func _tween(key : StringName) -> Tween:
	if _tweens.has(key):
		_tweens[key].kill()
	_tweens[key] = create_tween()
	return _tweens[key]

func _set_hovered(on : bool) -> void:
	if not hoverable:
		return
	material.set_shader_parameter("hovered", on)
	for cell in cells:
		cell.highlight(HOVER_CELL_ALPHA if on else 0.0)

func _on_area_input_event(_viewport : Viewport, event : InputEvent, _shape_idx : int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_clicked()

func _refresh_region() -> void:
	if texture == null:
		material.set_shader_parameter("region_rect", Vector4(0, 0, 1, 1))
		return
	var r := _frame_uv_rect(frame)
	material.set_shader_parameter("region_rect", Vector4(r.position.x, r.position.y, r.end.x, r.end.y))

func _outline_also_around(index : int) -> void:
	material.set_shader_parameter("shape_offset", _frame_uv_rect(index).position - _frame_uv_rect(frame).position)

func _frame_uv_rect(index : int) -> Rect2:
	var size : Vector2 = texture.get_size()
	var sheet := region_rect if region_enabled else Rect2(Vector2.ZERO, size)
	var cell := sheet.size / Vector2(hframes, vframes)
	var coords := Vector2(index % hframes, floori(float(index) / hframes))
	var r := Rect2(sheet.position + cell * coords, cell)
	if texture is AtlasTexture and texture.atlas:
		r.position += texture.region.position
		size = texture.atlas.get_size()
	return Rect2(r.position / size, r.size / size)

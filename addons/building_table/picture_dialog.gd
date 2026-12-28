@tool
extends ConfirmationDialog
## The Change picture window of the Resources tab: gives a tree, rock or bush scene a new picture.
##
## A tree or rock has one picture: a whole image, or one box of a sprite sheet, like the trees cut from
## Starter_sprites.png. A bush has a row of pictures side by side, full first and picked bare last. They are
## cut from the image, or from one box of it, into equal parts.

## Sent when Use it is pressed. [param edit] puts the new picture on the root node of the scene at [param path].
signal picked(path : String, edit : Callable)

const ERROR_COLOR := Color(1, 0.55, 0.45)
const DIM := Color(1, 1, 1, 0.6)
## How tall the preview is drawn, at most, before the editor's scale.
const PREVIEW_HEIGHT := 72.0
## The biggest the preview is drawn, before the editor's scale. A bigger picture is shown smaller, so the
## window always fits on the screen.
const PREVIEW_MAX := Vector2(380, 240)
const MAX_ZOOM := 12

var _scale := 1.0
var _path := ""
var _is_bush := false
var _animation := &"default"
## The AtlasTexture file the picture came from. It is kept when its box is not changed, so the scene goes on
## using that file instead of a copy of it.
var _source : AtlasTexture
var _picker : EditorResourcePicker
var _use_part : CheckBox
var _part_row : HBoxContainer
## The box's x, y, width and height, in pixels of the picture.
var _part_boxes : Array[SpinBox] = []
var _count_row : HBoxContainer
var _count : SpinBox
var _preview : TextureRect
var _check : Label


func _init() -> void:
	ok_button_text = "Use it"
	_scale = EditorInterface.get_editor_scale()
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 380 * _scale
	add_child(box)
	box.add_child(_label("Picture", "The picture the game draws."))
	_picker = EditorResourcePicker.new()
	_picker.base_type = "Texture2D"
	_picker.tooltip_text = "Drag a picture here from the FileSystem dock, or use the arrow to load one. Keep the game's pictures in assets/, not ART/."
	_picker.resource_changed.connect(_on_picture_changed)
	box.add_child(_picker)

	_use_part = CheckBox.new()
	_use_part.text = "Use part of the picture"
	_use_part.tooltip_text = "Cut it from one box of a sprite sheet, the way the trees and rocks are cut from Starter_sprites.png."
	_use_part.toggled.connect(func(_on : bool) -> void: _update())
	box.add_child(_use_part)
	_part_row = HBoxContainer.new()
	box.add_child(_part_row)
	var names : Array[String] = ["x", "y", "width", "height"]
	for index in names.size():
		_part_row.add_child(_label(names[index].capitalize() if index > 1 else names[index].to_upper(), "The box's %s, in pixels of the picture." % names[index]))
		var spin := SpinBox.new()
		spin.min_value = 0 if index < 2 else 1
		spin.max_value = 8192
		spin.select_all_on_focus = true
		spin.tooltip_text = "The box's %s, in pixels of the picture." % names[index]
		spin.value_changed.connect(func(_value : float) -> void: _update())
		_part_row.add_child(spin)
		_part_boxes.append(spin)

	_count_row = HBoxContainer.new()
	box.add_child(_count_row)
	var count_tip := "How many pictures are side by side: full first, then one less each pick, then picked bare."
	_count_row.add_child(_label("Pictures side by side", count_tip))
	_count = SpinBox.new()
	_count.min_value = 2
	_count.max_value = 20
	_count.select_all_on_focus = true
	_count.tooltip_text = count_tip
	_count.value_changed.connect(func(_value : float) -> void: _update())
	_count_row.add_child(_count)

	_preview = TextureRect.new()
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.tooltip_text = "What the game will draw."
	box.add_child(_preview)
	_check = Label.new()
	_check.tooltip_text = "Use it stays off until the picture fits."
	_check.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_check)
	var hint := _label("A new size may need a new click box: open the scene after.",
		"Open scene shows its collision box (Area2D), which is where a click picks it.")
	hint.modulate = DIM
	box.add_child(hint)
	confirmed.connect(_use)


## Shows the window for the tree, rock or bush scene at [param path], called [param label], with its
## picture now.
func open(path : String, label : String, is_bush : bool) -> void:
	_path = path
	_is_bush = is_bush
	_source = null
	title = "Picture of %s" % label
	var root := (load(path) as PackedScene).instantiate()
	if is_bush:
		_animation = root.get("animation")
		var frames : SpriteFrames = root.get("frames")
		var count := frames.get_frame_count(_animation) if frames != null and frames.has_animation(_animation) else 0
		var first : Texture2D = frames.get_frame_texture(_animation, 0) if count > 0 else null
		_count.set_value_no_signal(maxi(count, 2))
		if first is AtlasTexture:
			var part : Rect2 = first.region
			_show_picture(first.atlas, Rect2(part.position, Vector2(part.size.x * count, part.size.y)))
		else:
			_show_picture(first, Rect2())
	else:
		var texture : Texture2D = root.get("texture")
		if texture is AtlasTexture:
			_source = texture
			_show_picture(texture.atlas, texture.region)
		else:
			_show_picture(texture, Rect2())
	root.free()
	popup_centered()


## A bush's pictures: [param count] equal parts of the box [param part] of [param sheet], left to right, as the
## animation [param animation].
static func cut_row(sheet : Texture2D, part : Rect2, count : int, animation : StringName) -> SpriteFrames:
	var frames := SpriteFrames.new()
	if not frames.has_animation(animation):
		frames.add_animation(animation)
	var size := Vector2(floorf(part.size.x / count), part.size.y)
	for index in count:
		var picture := AtlasTexture.new()
		picture.atlas = sheet
		picture.region = Rect2(part.position + Vector2(size.x * index, 0), size)
		frames.add_frame(animation, picture)
	return frames


func _on_picture_changed(resource : Resource) -> void:
	_source = null
	if resource is AtlasTexture:
		if resource.resource_path != "":
			_source = resource
		_show_picture(resource.atlas, resource.region)
	else:
		_show_picture(resource as Texture2D, Rect2())


## Puts [param sheet] in the picker and [param part] in the box. An empty part means the whole picture.
func _show_picture(sheet : Texture2D, part : Rect2) -> void:
	_picker.edited_resource = sheet
	var whole := Rect2(Vector2.ZERO, sheet.get_size()) if sheet != null else Rect2()
	var used := part.has_area() and part != whole
	_use_part.set_pressed_no_signal(used)
	var shown := part if used else whole
	var values : Array[float] = [shown.position.x, shown.position.y, shown.size.x, shown.size.y]
	for index in _part_boxes.size():
		_part_boxes[index].set_value_no_signal(values[index])
	_update()


func _sheet() -> Texture2D:
	return _picker.edited_resource as Texture2D


## The box the picture is cut from, in pixels of the sheet.
func _part() -> Rect2:
	var sheet := _sheet()
	if not _use_part.button_pressed:
		return Rect2(Vector2.ZERO, sheet.get_size()) if sheet != null else Rect2()
	return Rect2(_part_boxes[0].value, _part_boxes[1].value, _part_boxes[2].value, _part_boxes[3].value)


## What is wrong with the picture as set, or "" when it can be used.
func _problem() -> String:
	var sheet := _sheet()
	if sheet == null:
		return "Pick a picture."
	var part := _part()
	if not Rect2(Vector2.ZERO, sheet.get_size()).encloses(part):
		return "The box goes outside the picture, which is %d x %d pixels." % [sheet.get_width(), sheet.get_height()]
	if _is_bush and int(part.size.x) % int(_count.value) != 0:
		return "%d pixels across do not split into %d equal pictures." % [part.size.x, _count.value]
	return ""


func _update() -> void:
	for spin in _part_boxes:
		spin.editable = _use_part.button_pressed
	_count_row.visible = _is_bush
	var problem := _problem()
	get_ok_button().disabled = problem != ""
	_check.modulate = ERROR_COLOR if problem != "" else DIM
	_preview.texture = null
	_preview.custom_minimum_size = Vector2.ZERO
	if problem != "":
		_check.text = problem
		return
	var part := _part()
	if _is_bush:
		_check.text = "%d pictures, each %d x %d pixels." % [_count.value, part.size.x / _count.value, part.size.y]
	else:
		_check.text = "One picture, %d x %d pixels." % [part.size.x, part.size.y]
	var shown := AtlasTexture.new()
	shown.atlas = _sheet()
	shown.region = part
	_preview.texture = shown
	# A small picture is blown up by a whole number so it stays sharp. One too big for the window is shrunk.
	var largest := PREVIEW_MAX * _scale
	var zoom := float(clampi(floori(PREVIEW_HEIGHT * _scale / part.size.y), 1, MAX_ZOOM))
	var fit := minf(largest.x / part.size.x, largest.y / part.size.y)
	if fit < 1.0:
		zoom = fit
		_check.text += " Shown smaller here."
	elif zoom > fit:
		zoom = float(floori(fit))
	_preview.custom_minimum_size = (part.size * zoom).floor()
	_fit.call_deferred()


## Shrinks the window to what it holds again, after a big picture made it grow.
func _fit() -> void:
	if visible:
		reset_size()


func _use() -> void:
	if _problem() != "":
		return
	var sheet := _sheet()
	var part := _part()
	if _is_bush:
		var frames := cut_row(sheet, part, int(_count.value), _animation)
		var first := frames.get_frame_texture(_animation, 0)
		picked.emit(_path, func(root : Node) -> void:
			root.set("frames", frames)
			root.set("texture", first))
		return
	var texture := sheet
	if _use_part.button_pressed:
		if _source != null and _source.atlas == sheet and _source.region == part:
			texture = _source
		else:
			var cut := AtlasTexture.new()
			cut.atlas = sheet
			cut.region = part
			texture = cut
	# A tree or rock with several looks draws from those, so one picked picture takes their place.
	picked.emit(_path, func(root : Node) -> void:
		root.set("texture", texture)
		if "looks" in root:
			root.set("looks", [] as Array[Texture2D]))


func _label(text : String, tip : String) -> Label:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label

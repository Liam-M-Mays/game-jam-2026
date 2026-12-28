@tool
extends Control
## The whole sprite sheet of one building, drawn big, with a box around each picture.
##
## The pictures the stages use are marked with their stage number. The others are dimmed and named: a pile's
## fill pictures, the Town Hall's levels, or unused. Hover a picture to read what it is.

const STAGE_COLOR := Color(0.45, 0.85, 0.5)
const EXTRA_COLOR := Color(0.55, 0.7, 1.0)
const UNUSED_COLOR := Color(1, 1, 1, 0.25)
const REGION_COLOR := Color(1, 0.8, 0.3)

var _facts = null
var _zoom := 1
var _label_height := 0.0


## Shows the sheet of [param facts], each pixel drawn [param zoom] times as big.
func show_facts(facts, zoom : int) -> void:
	_facts = facts
	_zoom = maxi(zoom, 1)
	_label_height = get_theme_default_font().get_height(get_theme_default_font_size()) + 2.0
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var size_now := Vector2.ZERO
	if facts != null and facts.texture != null:
		size_now = facts.texture.get_size() * _zoom
	custom_minimum_size = size_now + Vector2(0, _label_height)
	tooltip_text = "Hover a picture to see which stage uses it."
	queue_redraw()


func _draw() -> void:
	if _facts == null or _facts.texture == null:
		return
	var top := Vector2(0, _label_height)
	draw_texture_rect(_facts.texture, Rect2(top, _facts.texture.get_size() * _zoom), false, _facts.tint)
	if _facts.region_enabled:
		draw_rect(_screen(_facts.region_rect), REGION_COLOR, false, 2.0)
	var font := get_theme_default_font()
	var font_size := get_theme_default_font_size()
	for index in _facts.hframes * maxi(_facts.vframes, 1):
		var box := _screen(_facts.frame_rect(index))
		var role := _role(index)
		if role.color == UNUSED_COLOR:
			draw_rect(box, Color(0, 0, 0, 0.55))
		draw_rect(box.grow(-1.0), role.color, false, 2.0)
		if role.short != "" and box.position.y - _label_height < 1.0:
			var text_width := font.get_string_size(role.short, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			if text_width <= box.size.x:
				var at := Vector2(box.position.x + (box.size.x - text_width) / 2.0, font.get_ascent(font_size))
				draw_string(font, at, role.short, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, role.color)


func _get_tooltip(at_position : Vector2) -> String:
	if _facts == null or _facts.texture == null:
		return "No sprite sheet."
	for index in _facts.hframes * maxi(_facts.vframes, 1):
		var box := _screen(_facts.frame_rect(index))
		if Rect2(box.position.x, 0, box.size.x, box.end.y).has_point(at_position):
			return "Picture %d: %s" % [index + 1, _role(index).long]
	return tooltip_text


## Where the sheet rectangle [param rect], in pixels of the sheet, is drawn.
func _screen(rect : Rect2) -> Rect2:
	return Rect2(rect.position * _zoom + Vector2(0, _label_height), rect.size * _zoom)


## What picture [param index] is for: a short label, a sentence, and its colour.
func _role(index : int) -> Dictionary:
	if _facts.stages_undrawn:
		if index == 0:
			return {"short": "all", "long": "every stage, until its pictures are drawn", "color": STAGE_COLOR}
		return {"short": "", "long": "not used", "color": UNUSED_COLOR}
	for stage in _facts.stages:
		if _facts.stage_frame(stage) == index:
			var finished := " (finished)" if stage == _facts.stages - 1 else ""
			return {"short": str(stage + 1), "long": "stage %d%s" % [stage + 1, finished], "color": STAGE_COLOR}
	if index >= _facts.stages:
		var extra : int = index - _facts.stages + 1
		if _facts.is_storage:
			return {"short": "", "long": "fill %d, shown as the pile fills" % extra, "color": EXTRA_COLOR}
		if _facts.is_town_hall:
			return {"short": "L%d" % (extra + 1), "long": "Town Hall level %d" % (extra + 1), "color": EXTRA_COLOR}
	return {"short": "", "long": "not used", "color": UNUSED_COLOR}

extends GridObject
class_name Harvestable

const BREAK_EFFECT := preload("res://assets/Scenes/Effects/break.tscn")
const BREAK_HOLD := 0.06
const WOBBLE_DURATION := 0.25
const SQUASH_DURATION := 0.2
const GROW_DURATION := 0.5

@export var wobble_interval := 0.6
@export var wobbles_to_break := 4
@export var wobble_angle := 3.0
@export var squash_amount := 0.15
@export var drops : Dictionary[PackedScene, int] = {}
@export var food_cost := 0
@export var hit_sound := &""
## Pictures to choose from, all the same size, so not every one looks alike. Empty: always `texture`.
@export var looks : Array[Texture2D] = []

@export_group("Spawning")
@export var target_count := 0
@export_range(0.0, 1.0, 0.01) var respawn_chance := 0.5
@export var edge_distance_curve : Curve
@export var cluster_bonus := 0.0

## Names that its scene's file name does not give.
const NAMES := {"george_bush": "Berry bush"}

## Its data on the grid. The wobble count lives there, so it stays while the tree is drawn by its row.
var standing : Standing
var _job : Job = null

func _ready() -> void:
	if not looks.is_empty():
		texture = texture_for(standing)
	super()
	# The grid finds trees and rocks under the mouse through its cells, and hovers and clicks them.
	area.input_pickable = false

## True when nothing is happening to it, so the grid can draw it with its row again.
func is_still() -> bool:
	return _job == null and _tweens.values().all(func(tween : Tween) -> bool: return not tween.is_running())

## The picture of `item`, the same with and without a node. Its spot picks one of `looks`, so it stays
## the same after a save without being kept in it.
func texture_for(item : Standing) -> Texture2D:
	return texture if looks.is_empty() else looks[hash(item.position) % looks.size()]

func grow_in() -> void:
	scale = _base_scale * Vector2(0.4, 0.05)
	var tween := _tween(&"squash").set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", _base_scale, GROW_DURATION)

func _on_clicked() -> void:
	if _job is HarvestJob:
		cancel_job()
	elif _job != null:
		reject()
		GameState.warn("A lumberjack or miner is already working on this")
	elif can_harvest():
		var job := HarvestJob.new(self)
		JobSystem.add(job)
		_set_job(job)

## Cancels the job the player gave it and takes the mark off. A building waiting for this land
## to be cleared is told, so it can give up.
func cancel_job() -> void:
	# Clear all can reach a job that a cancelled building already took off.
	if _job == null:
		return
	JobSystem.cancel(_job)
	_set_job(null)
	for cell in cells:
		if cell.kept_for is Building:
			(cell.kept_for as Building).land_not_cleared(cell)

## True while a player's job or a clearing mark is on it.
func is_marked() -> bool:
	return _job is HarvestJob

## Marks it to be cut down so a building can stand here, the same as a player's click.
## Nothing changes when a job has it already.
func mark_for_clearing() -> void:
	if _job == null and can_harvest():
		var job := HarvestJob.new(self)
		JobSystem.add(job)
		_set_job(job)

## Puts back the player's job or clearing mark a save had on it.
func restore_mark(_clearing : bool) -> void:
	mark_for_clearing()

## True when a bush is being cut down rather than picked. Only bushes are ever picked.
func is_clearing() -> bool:
	return true

## Takes it off the grid at once, with no drops. A job on it ends. Land kept for a building stays kept,
## so a building waiting for this land goes ahead. The dev tools' clear brush uses this.
func remove_now() -> void:
	if _job != null:
		JobSystem.cancel(_job)
		_set_job(null)
	grid.remove(self)

## Its name, from its scene's file name: "Tree", "Big rock". The dev tools show it.
func display_name() -> String:
	var file := scene_file_path.get_file().get_basename()
	if NAMES.has(file):
		return NAMES[file]
	var words := file.replace("-", " ").replace("_", " ")
	return words.left(1).to_upper() + words.substr(1)

func can_harvest() -> bool:
	return standing.wobbles < wobbles_to_break

func is_free() -> bool:
	return _job == null and can_harvest()

func claim(job : Job) -> void:
	_job = job

func release(job : Job) -> void:
	if _job == job:
		_job = null

func harvest() -> bool:
	var done := _hit()
	if done:
		_set_job(null)
	return done

func _hit() -> bool:
	standing.wobbles += 1
	if standing.wobbles < wobbles_to_break:
		_react()
		return false
	_shatter()
	return true

func _shatter() -> void:
	standing.wobbles = wobbles_to_break
	VillageAudio.play(hit_sound, global_position)
	_squash()
	var tween := _start_flash(Color.WHITE)
	tween.tween_interval(BREAK_HOLD)
	tween.tween_callback(_break)

func _react() -> void:
	VillageAudio.play(hit_sound, global_position)
	_squash()
	flash()
	var tween := _tween(&"wobble")
	var step := WOBBLE_DURATION / 4
	tween.tween_property(self, "rotation_degrees", wobble_angle, step)
	tween.tween_property(self, "rotation_degrees", -wobble_angle, step * 2)
	tween.tween_property(self, "rotation_degrees", 0.0, step)

func _squash() -> void:
	scale = _base_scale * Vector2(1.0 + squash_amount, 1.0 - squash_amount)
	var tween := _tween(&"squash").set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", _base_scale, SQUASH_DURATION)

func _set_job(job : Job) -> void:
	_job = job
	set_selected(job != null)

func _break() -> void:
	spawn_effect(BREAK_EFFECT)
	grid.remove(self)
	for scene in drops:
		for i in range(drops[scene]):
			grid.add_drop(scene, position + Vector2(_base_offset.x * _base_scale.x, 0)).launch()

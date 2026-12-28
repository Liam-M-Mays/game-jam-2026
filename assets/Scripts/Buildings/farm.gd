extends BarnPlot
class_name Farm
## Grows the crop its barn is set to. Wheat is cut when it is ripe and starts again from bare ground. A berry bush
## stays grown: the farmer picks its berries bit by bit until none are left, and new ones grow on it.

## What a barn's farms can grow.
enum Crop { WHEAT, BERRIES }

@export var grow_time := 12.0
## The food in one harvest of wheat.
@export var food_per_harvest := 1
## How long one harvest of wheat takes, or one pick of berries.
@export var harvest_time := 1.5
## The pictures of a berry bush as it grows, side by side, one for each number in `berries_showing`.
@export var berry_sheet : Texture2D
## How many berries each picture of the bush shows. Each berry is one food.
@export var berries_showing : Array[int] = []

var _growing := false
var _growth := 0
var _grow_timer := 0.0
var _crop := Crop.WHEAT
## True from the first pick of a ripe bush until it is empty, so a farmer who had to stop comes back to finish.
var _picking := false
@onready var _wheat_sheet := texture
@onready var _wheat_frames := hframes

## Meeples walk over a farm as over grass.
func blocks_walking() -> bool:
	return false

func grow_stages() -> int:
	return hframes - (last_stage() + 1)

func is_ripe() -> bool:
	return _growing and _growth >= grow_stages()

func can_harvest_now() -> bool:
	return (is_ripe() or (_picking and berries() > 0)) and not Inventory.food_full()

func crop() -> Crop:
	return _crop

## How many berries the bush shows now. 0 for wheat.
func berries() -> int:
	return berries_showing[_growth] if _growing and _crop == Crop.BERRIES else 0

## Changes what grows here. The old crop goes, and the new one starts from bare ground.
func set_crop(new_crop : Crop) -> void:
	if new_crop == _crop:
		return
	_crop = new_crop
	_picking = false
	frame = 0
	texture = berry_sheet if _crop == Crop.BERRIES else _wheat_sheet
	hframes = berries_showing.size() if _crop == Crop.BERRIES else _wheat_frames
	if _growing:
		_set_growth(0)

## A farm finished before its barn stays bare until the barn is finished too.
func complete() -> void:
	super()
	if barn == null or barn.is_in_group(COMPLETED_GROUP):
		start_growing()

func start_growing() -> void:
	if _growing:
		return
	if barn != null:
		set_crop(barn.crop)
	_growing = true
	_set_growth(0)

## What a save keeps of a farm: whether it grows, how far, the time towards the next stage, and whether its
## berries are being picked. Its barn keeps the crop.
func growth_state() -> Dictionary:
	return {"growing": _growing, "growth": _growth, "timer": _grow_timer, "picking": _picking}

func restore_growth(state : Dictionary) -> void:
	if not state.get("growing", false):
		return
	_growing = true
	_set_growth(state.get("growth", 0))
	_grow_timer = state.get("timer", 0.0)
	_picking = state.get("picking", false)

func _process(delta : float) -> void:
	if not _growing or is_ripe():
		return
	_grow_timer += delta
	if _grow_timer >= grow_time:
		_grow_timer = 0.0
		_set_growth(_growth + 1)

## Cuts ripe wheat, or picks a few berries: as many as the bush then shows fewer.
func harvest_crop() -> void:
	if not can_harvest_now():
		return
	if _crop == Crop.BERRIES:
		var before := berries()
		_set_growth(_growth - 1)
		_picking = berries() > 0
		_take(before - berries())
	else:
		_set_growth(0)
		_take(food_per_harvest)

## True when the panel's Harvest now can be pressed: the bush shows berries and there is room for food.
func can_harvest_early() -> bool:
	return berries() > 0 and not Inventory.food_full()

## Takes every berry the bush shows at once. That breaks the bush, and it grows again from bare ground.
func harvest_early() -> void:
	if not can_harvest_early():
		return
	var taken := berries()
	_picking = false
	_set_growth(0)
	_take(taken)

func _take(food : int) -> void:
	Inventory.add("food", food)
	VillageAudio.play(&"grass", global_position)
	flash()

func _set_growth(stage : int) -> void:
	_growth = clampi(stage, 0, grow_stages())
	_grow_timer = 0.0
	_show_frame(last_stage() + _growth)

extends Job
class_name ChopJob

var target : Harvestable
var _timer := 0.0

func _init(target_tree : Harvestable) -> void:
	target = target_tree
	target.claim(self)

func place() -> Vector2:
	return target.global_position

func describe() -> String:
	return "Chop a %s" % (target.display_name().to_lower() if is_instance_valid(target) else "tree")

func start(worker : Meeple) -> void:
	worker.move_to(target.global_position, target.cells)

func update(worker : Meeple, delta : float) -> bool:
	# Queued for deletion: the dev tools' clear brush took it away this frame.
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		abort(worker)
		return true
	if not worker.has_arrived():
		return false
	_timer += delta
	if _timer < target.wobble_interval:
		return false
	_timer -= target.wobble_interval
	var done := target.harvest()
	worker.did_work()
	if not done:
		return false
	Inventory.spend("food", target.food_cost)
	target = null
	return true

func abort(_worker : Meeple) -> void:
	_timer = 0.0
	if is_instance_valid(target):
		target.release(self)
	target = null

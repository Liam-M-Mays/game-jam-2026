extends DevTool
class_name PerfTools
## The Perf tab of the dev menu: an overlay at the top left with how fast the game runs and where each frame's
## time goes. It stays on while the menu is closed, and it is worked out again every UPDATE_SECONDS of real time,
## so the game's speed does not change it.
##
## The time of a frame is split into parts, each an average over those frames:
## - Meeples: Grid moving every meeple, its work, and its draw calls (Grid.meeple_usec).
## - Routes: Grid's route queue (Grid.path_usec).
## - Jobs: JobSystem matching jobs and meeples (JobSystem.match_usec).
## - Other scripts: the rest of every _process. It runs from the tree's process_frame signal to this tool's own
##   _process, which runs last (see _ready).
## - Drawing: the renderer's time on the CPU (RenderingServer's measured render time). The GL Compatibility
##   renderer, which this game uses, does not measure it, so there Drawing is left out and counts in Rest.
## - Rest: what is left of the frame: waiting for the screen, physics and the engine's own work.
## Meeples and Jobs are measured in debug builds only, as the dev tools are.

const UPDATE_SECONDS := 0.5
## The bar is this long in milliseconds, or the frame's time when that is longer. A line marks 60 FPS.
const BAR_MS := 33.3
const SIXTY_FPS_MS := 1000.0 / 60.0

## The parts of a frame, in the order the bar shows them: a name, a colour, and what it is, for the tab.
const PARTS : Array[Array] = [
	["Meeples", Color("7fd46b"), "moving, working, drawing"],
	["Routes", Color("5cc8ff"), "finding ways"],
	["Jobs", Color("ffb347"), "matching jobs"],
	["Other scripts", Color("c99bff"), "the rest of the code"],
	["Drawing", Color("ff7b8a"), "the renderer"],
	["Rest", Color(1, 1, 1, 0.25), "the screen, the engine"],
]
const DRAWING := 4
const REST := 5

@export var overlay_box : CheckBox
@export var numbers_label : Label
@export var bar : Control
@export var parts_label : RichTextLabel
## On the tab: what each part of the bar is, in its colour.
@export var legend_label : RichTextLabel

## Per frame since the last update: how many frames, and the time of each part summed, in microseconds.
var _frames := 0
var _since := 0
var _last_frame := 0
var _worst_usec := 0
var _process_usec := 0.0
var _process_started := 0
var _draw_usec := 0.0
var _start_meeple := 0
var _start_path := 0
var _start_match := 0
var _start_found := 0
## The last numbers worked out: frame milliseconds and each part's milliseconds, in PARTS order.
var _frame_ms := 0.0
var _part_ms : Array[float] = []
## False on the GL Compatibility renderer, which does not measure the renderer's time.
var _drawing_measured := RenderingServer.get_current_rendering_method() != "gl_compatibility"

func _ready() -> void:
	# Last of every node's _process, so the time from process_frame to here is all of them.
	process_priority = 1000000
	get_tree().process_frame.connect(func() -> void: _process_started = Time.get_ticks_usec())
	readout.hide()
	overlay_box.toggled.connect(_set_overlay)
	bar.draw.connect(_draw_bar)
	_fill_legend()

func _exit_tree() -> void:
	_measure_drawing(false)

func add_commands(console : DevConsole) -> void:
	console.add_command("perf", "perf [on/off]", "Shows the FPS, the counts and where each frame's time goes, at the top left.", switch_command.bind(overlay_box))

func _set_overlay(on : bool) -> void:
	readout.visible = on
	_measure_drawing(on)
	numbers_label.text = "Measuring..."
	_part_ms.clear()
	bar.queue_redraw()
	parts_label.text = ""
	_start_window()

func _measure_drawing(on : bool) -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)

func _start_window() -> void:
	_frames = 0
	_worst_usec = 0
	_process_usec = 0.0
	_draw_usec = 0.0
	_since = Time.get_ticks_usec()
	_last_frame = _since
	_start_meeple = grid.meeple_usec
	_start_path = grid.path_usec
	_start_match = JobSystem.match_usec
	_start_found = grid.paths_found

func _process(_delta : float) -> void:
	if not readout.visible or get_tree().paused:
		return
	var now := Time.get_ticks_usec()
	_frames += 1
	_worst_usec = maxi(_worst_usec, now - _last_frame)
	_last_frame = now
	_process_usec += now - _process_started
	# For the frame before this one.
	var viewport := get_viewport().get_viewport_rid()
	_draw_usec += (RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu()) * 1000.0
	if now - _since >= UPDATE_SECONDS * 1000000.0:
		_update(now)

func _update(now : int) -> void:
	var frames := maxi(_frames, 1)
	var seconds := (now - _since) / 1000000.0
	_frame_ms = seconds * 1000.0 / frames
	var meeples := (grid.meeple_usec - _start_meeple) / 1000.0 / frames
	var routes := (grid.path_usec - _start_path) / 1000.0 / frames
	var jobs := (JobSystem.match_usec - _start_match) / 1000.0 / frames
	var scripts := maxf(_process_usec / 1000.0 / frames - meeples - routes - jobs, 0.0)
	var drawing := _draw_usec / 1000.0 / frames
	var rest := maxf(_frame_ms - meeples - routes - jobs - scripts - drawing, 0.0)
	_part_ms.assign([meeples, routes, jobs, scripts, drawing, rest])
	var found := grid.paths_found - _start_found
	var route_usec := grid.path_usec - _start_path
	var alive := JobSystem.workers.size()
	var lines := PackedStringArray([
		"FPS %d   frame %.1f ms   worst %.1f ms" % [Engine.get_frames_per_second(), _frame_ms, _worst_usec / 1000.0],
		"Meeples %d%s   drops %d loose, %d in piles" % [alive, _dying_text(alive), Inventory.all_drops().size(), _piled()],
		"Trees, rocks and bushes %d" % grid.standing_count(),
		"Routes: %d waiting, %d a second, %.2f ms each" % [grid.path_queue_size(), roundi(found / seconds), route_usec / 1000.0 / found if found > 0 else 0.0],
	])
	numbers_label.text = "\n".join(lines)
	parts_label.clear()
	var shown := 0
	for i in _shown_parts():
		if shown > 0:
			# Two parts a line.
			parts_label.add_text("\n" if shown % 2 == 0 else "     ")
		parts_label.push_color(_part_color(i))
		parts_label.add_text("%s %.1f ms" % [_part_name(i), _part_ms[i]])
		parts_label.pop()
		shown += 1
	bar.queue_redraw()
	_start_window()

## The parts the overlay names, in PARTS order: all but Drawing where it is not measured.
func _shown_parts() -> Array[int]:
	var parts : Array[int] = []
	for i in range(PARTS.size()):
		if i != DRAWING or _drawing_measured:
			parts.append(i)
	return parts

## A part's name. Rest holds the drawing too where that is not measured.
func _part_name(i : int) -> String:
	if i == REST and not _drawing_measured:
		return "Drawing and rest"
	return PARTS[i][0]

## A part's colour for text: Rest's grey on the bar is too faint to read, so its text is white.
func _part_color(i : int) -> Color:
	return Color.WHITE if i == REST else PARTS[i][1]

## Writes what each part of the bar is on the tab, one line each, in its colour.
func _fill_legend() -> void:
	legend_label.clear()
	legend_label.add_text("The bar splits a frame into parts:\n")
	for i in _shown_parts():
		legend_label.push_color(_part_color(i))
		var about : String = PARTS[i][2]
		if i == REST and not _drawing_measured:
			about = "the renderer, the screen, the engine"
		legend_label.add_text("%s: %s\n" % [_part_name(i), about])
		legend_label.pop()
	legend_label.add_text("The white line is 60 FPS.")

## " (+3 dead)" while dead meeples still lie on the ground.
func _dying_text(alive : int) -> String:
	var dying := grid.meeples().size() - alive
	return " (+%d dead)" % dying if dying > 0 else ""

## The drops kept in piles, as counts.
func _piled() -> int:
	var count := 0
	for pile : Storage in get_tree().get_nodes_in_group(Storage.GROUP):
		count += pile.held()
	return count

func _draw_bar() -> void:
	var size := bar.size
	bar.draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	if _part_ms.is_empty():
		return
	var scale_ms := maxf(BAR_MS, _frame_ms)
	var x := 0.0
	for i in range(PARTS.size()):
		var width := size.x * _part_ms[i] / scale_ms
		bar.draw_rect(Rect2(x, 0.0, width, size.y), PARTS[i][1])
		x += width
	var sixty := size.x * SIXTY_FPS_MS / scale_ms
	bar.draw_line(Vector2(sixty, -3.0), Vector2(sixty, size.y + 3.0), Color.WHITE, 2.0)

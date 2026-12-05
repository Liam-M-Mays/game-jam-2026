extends RefCounted
class_name DevScenarios
## Ready-made test worlds for the dev build: a Town Hall level N village, N meeples, every building, and so on.
##
## `open` starts a new game in the scenario's level and remembers which scenario it is. When that world is made,
## the Scenarios tab of the dev menu (ScenarioTools) builds the village in it with the game's own functions, so a
## scenario keeps working when the save format changes. A scenario is never saved over the real save
## (SaveGame.open_scenario_next).
##
## To add a scenario, add an entry to SCENARIOS. Its keys:
## - id: the word the console and the command line take. group: its heading in GROUPS. button: its button's text.
## - about: one line on what it is for. level: GROUND or GIANT.
## - hall: the Town Hall's level. village: how many of each building, by the scene's file name, from BuildMenu.
## - meeples: how many meeples in all, the ones the homes bring included.
## - Optional: food ("full", or a number), piles (how full the piles are, 0 to 1), wood and stone (loose drops by
##   the Town Hall), remove_silo (removes one silo at the end, so food is over the cap).

const GROUND := "res://assets/Scenes/Levels/ground.tscn"
const GIANT := "res://assets/Scenes/Levels/game.tscn"

## The command-line words that open a scenario at once, and then quit after some minutes, like:
## -- --scenario=meeples5000 --soak-minutes=3
const SCENARIO_ARG := "--scenario="
const SOAK_ARG := "--soak-minutes="

## The headings, in order. A group with a `row` shows its buttons side by side, under its own line of text.
const GROUPS : Array[Dictionary] = [
	{"title": "Town Hall level", "row": true, "about": "A village a player would have at that level: homes, piles, farms and workplaces."},
	{"title": "Many meeples", "row": true, "about": "A level 5 village with this many meeples, to test speed. Food runs out fast."},
	{"title": "Villages", "row": false},
	{"title": "Problems to look at", "row": false},
	{"title": "On the giant", "row": false},
]

## What a village has at each Town Hall level, from 1 to 5.
const VILLAGES : Array[Dictionary] = [
	{"small_hut": 2},
	{"small_hut": 4, "wood_pile": 1, "stone_pile": 1, "barn": 1, "farm": 2},
	{"small_hut": 5, "stone_hut": 1, "wood_pile": 2, "stone_pile": 2, "barn": 1, "farm": 3, "lumberjack": 1, "miner": 1},
	{"small_hut": 4, "stone_hut": 3, "wood_pile": 3, "stone_pile": 3, "barn": 1, "farm": 3, "silo": 1, "lumberjack": 2, "miner": 2},
	{"small_hut": 4, "stone_hut": 5, "wood_pile": 4, "stone_pile": 4, "windmill": 1, "barn": 2, "farm": 8, "silo": 2, "lumberjack": 2, "miner": 2},
]
## How many meeples a village has at each Town Hall level: enough to have reached it, and homes for all of them.
const VILLAGE_MEEPLES : Array[int] = [3, 5, 9, 14, 20]

const SCENARIOS : Array[Dictionary] = [
	{"id": "hall1", "group": 0, "button": "1", "about": "Town Hall level 1: 2 huts and 3 meeples.", "level": GROUND, "hall": 1, "village": VILLAGES[0], "meeples": VILLAGE_MEEPLES[0], "food": 10},
	{"id": "hall2", "group": 0, "button": "2", "about": "Town Hall level 2: piles, a barn with farms, 5 meeples.", "level": GROUND, "hall": 2, "village": VILLAGES[1], "meeples": VILLAGE_MEEPLES[1], "food": 10, "piles": 0.5},
	{"id": "hall3", "group": 0, "button": "3", "about": "Town Hall level 3: a lumberjack, a miner, a stone hut, 9 meeples.", "level": GROUND, "hall": 3, "village": VILLAGES[2], "meeples": VILLAGE_MEEPLES[2], "food": 15, "piles": 0.5},
	{"id": "hall4", "group": 0, "button": "4", "about": "Town Hall level 4: a silo and more of everything, 14 meeples.", "level": GROUND, "hall": 4, "village": VILLAGES[3], "meeples": VILLAGE_MEEPLES[3], "food": "full", "piles": 0.5},
	{"id": "hall5", "group": 0, "button": "5", "about": "Town Hall level 5: a windmill, 2 barns, 20 meeples.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": VILLAGE_MEEPLES[4], "food": "full", "piles": 0.5},
	{"id": "meeples500", "group": 1, "button": "500", "about": "500 meeples in a level 5 village.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": 500, "food": "full", "piles": 1.0},
	{"id": "meeples1000", "group": 1, "button": "1,000", "about": "1,000 meeples in a level 5 village.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": 1000, "food": "full", "piles": 1.0},
	{"id": "meeples2500", "group": 1, "button": "2,500", "about": "2,500 meeples in a level 5 village.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": 2500, "food": "full", "piles": 1.0},
	{"id": "meeples5000", "group": 1, "button": "5,000", "about": "5,000 meeples in a level 5 village.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": 5000, "food": "full", "piles": 1.0},
	{"id": "meeples10000", "group": 1, "button": "10,000", "about": "10,000 meeples in a level 5 village.", "level": GROUND, "hall": 5, "village": VILLAGES[4], "meeples": 10000, "food": "full", "piles": 1.0},
	{"id": "everything", "group": 2, "button": "Every building", "about": "One of each building, finished, at Town Hall level 5.", "level": GROUND, "hall": 5,
		"village": {"small_hut": 1, "stone_hut": 1, "wood_pile": 1, "stone_pile": 1, "lumberjack": 1, "miner": 1, "windmill": 1, "statue": 1, "barn": 1, "farm": 1, "silo": 1},
		"meeples": 5, "food": "full", "piles": 0.5},
	{"id": "rich", "group": 2, "button": "Rich start", "about": "A new game with 500 wood, 500 stone and full food.", "level": GROUND, "hall": 1, "village": {}, "meeples": 1, "food": "full", "wood": 500, "stone": 500},
	{"id": "foodcap", "group": 3, "button": "Food over the cap", "about": "60 food with room for 40, after a silo was removed (#157).", "level": GROUND, "hall": 4,
		"village": {"small_hut": 4, "stone_hut": 3, "wood_pile": 1, "stone_pile": 1, "barn": 1, "farm": 3, "silo": 2}, "meeples": 14, "food": "full", "piles": 0.5, "remove_silo": true},
	{"id": "crowded", "group": 3, "button": "Too few homes", "about": "30 meeples with homes for 4, as after removing huts (#158).", "level": GROUND, "hall": 2, "village": {"small_hut": 3}, "meeples": 30, "food": "full"},
	{"id": "giant", "group": 4, "button": "Giant village", "about": "A Town Hall level 3 village on the giant.", "level": GIANT, "hall": 3, "village": VILLAGES[2], "meeples": VILLAGE_MEEPLES[2], "food": 15, "piles": 0.5},
	{"id": "giant1000", "group": 4, "button": "Giant 1,000", "about": "1,000 meeples in a level 3 village on the giant.", "level": GIANT, "hall": 3, "village": VILLAGES[2], "meeples": 1000, "food": "full", "piles": 1.0},
]

## The scenario the next world builds, or empty. Static, so it lives through the change of scene.
static var pending := ""
## How long the game runs once the scenario is built, before it quits, in seconds of real time. 0 runs on.
## Set from the command line for the soak script, which watches the log.
static var soak_seconds := 0.0
## The scenario the open test world was built from, for the game-over menu's Retry. Empty for a world loaded
## from a dev slot.
static var current := ""
## True once the command line's scenario was taken, so going back to the main menu does not open it again.
static var _command_line_taken := false

## The scenario with `id`, or an empty Dictionary.
static func find(id : String) -> Dictionary:
	for scenario in SCENARIOS:
		if scenario["id"] == id.to_lower():
			return scenario
	return {}

## Every scenario's id, in order.
static func ids() -> PackedStringArray:
	var list := PackedStringArray()
	for scenario in SCENARIOS:
		list.append(scenario["id"])
	return list

## The scenario's full name, like "Town Hall level 3" or "5,000 meeples".
static func full_name(scenario : Dictionary) -> String:
	match scenario["group"]:
		0:
			return "Town Hall level " + scenario["button"]
		1:
			return scenario["button"] + " meeples"
	return scenario["button"]

## Starts a new game in the scenario's level and builds the scenario there. False when there is no such scenario,
## debug tools are off, or the screen is still changing. The real save is left alone.
static func open(id : String) -> bool:
	var scenario := find(id)
	if scenario.is_empty() or not OS.is_debug_build() or SceneFader.is_busy():
		return false
	pending = scenario["id"]
	current = pending
	GameState.new_game()
	SaveGame.open_scenario_next()
	SceneFader.change_scene(scenario["level"])
	return true

## Starts the open test world again, for the game-over menu's Retry: the scenario it was built from, or a blank
## test world in the same level when it was loaded from a dev slot. Either way it is never saved over the real save.
static func retry() -> void:
	if SceneFader.is_busy() or (not current.is_empty() and open(current)):
		return
	GameState.new_game()
	SaveGame.open_scenario_next()
	SceneFader.change_scene()

## The scenario the command line names (-- --scenario=<id>), the first time only, so going back to the main menu
## does not open it again. Empty when there is none.
static func take_command_line_scenario() -> String:
	if _command_line_taken:
		return ""
	_command_line_taken = true
	return command_line_value(SCENARIO_ARG)

## What the command line says after `prefix`, like "meeples5000" for --scenario=, or empty.
## Only in a debug build: an exported game takes no dev words.
static func command_line_value(prefix : String) -> String:
	if not OS.is_debug_build():
		return ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""

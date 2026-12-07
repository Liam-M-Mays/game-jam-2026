# Architecture (as built)

**What this is:** diagrams of the code as it stands, not a plan. They are kept up to date on `master`. They were first drawn from `master` at commit `3c9e6c8` on Nov 9, 2026.

**Keep it true:** when a pull request changes the structure, update the matching diagram in the same pull request. The diagrams are plain text, so the change shows up in the diff.

This file is the source of truth. Older copies of the diagrams exist as Figma boards. They are a snapshot from Nov 9, 2026 and are no longer updated:

- [Architecture board (FigJam)](https://www.figma.com/board/VJ8tnLiibSX9ivptyp2nuX)
- [UML class diagrams (Figma)](https://www.figma.com/design/x7lqHkZwWVC6byvmSV2T8q?node-id=1-2)

## Contents

- [The three layers](#the-three-layers)
- [System map](#system-map)
- [Economy loop](#economy-loop)
- [Scene tree of the game scene](#scene-tree-of-the-game-scene)
- [Scene tree of the ground scene](#scene-tree-of-the-ground-scene)
- [From click to finished building](#from-click-to-finished-building)
- [Meeple job lifecycle](#meeple-job-lifecycle)
- [How meeples find their way](#how-meeples-find-their-way)
- [Dev tools](#dev-tools)
- [Building construction lifecycle](#building-construction-lifecycle)
- [Game flow between screens](#game-flow-between-screens)
- [Editor tools](#editor-tools)
- [Class diagrams](#class-diagrams)

## The three layers

| Layer | What is in it | Where |
| --- | --- | --- |
| World scene | The grid, everything on it, meeples, drops, `BuildSystem`. On the giant all of it hangs under the giant's torso node. On the ground it sits on a round world | `assets/Scenes/Levels/game.tscn`, `assets/Scenes/Levels/ground.tscn`, `assets/Scripts/` |
| Global singletons | `JobSystem`, `Inventory`, `Population` hold the simulation. `GameState` holds hunger, toasts and speed. `Settings` holds the player's options, `SaveGame` saves and loads the village, `SceneFader` fades between screens and `InputMode` lets the menus work with a controller. `Music` and `VillageAudio` are support. Their food and growth numbers are a `VillageRules` resource tuned in the editor | The `[autoload]` section of `project.godot`; `assets/Res/village_rules.tres` |
| UI scenes | Main menu and HUD | `Main_Menu.tscn`, `assets/hud.tscn`, scripts at the project root |

The world registers with the singletons, and the singletons tell the UI what changed through signals. Four spots break that direction, and the system map shows them as thick arrows.

## System map

Solid arrows are direct calls. Dotted arrows are signals. Thick arrows are simulation code that depends on `GameState`, the same object that drives the HUD.

```mermaid
flowchart LR
    player(["Player"])

    subgraph uiIn ["UI: input side"]
        mainMenu["Main menu"]
        buildMenu["HUD build button and Build menu"]
    end

    subgraph world ["World: game scene on the giant"]
        buildSystem["BuildSystem: placement mode"]
        grid["Grid: cells, map generation, where meeples can walk (WalkGrid)"]
        harvestable["Trees, rocks, bushes"]
        drop["Resource drops"]
        building["Buildings"]
        meeple["Meeples"]
    end

    subgraph globals ["Global singletons (autoloads)"]
        jobSystem["JobSystem: waiting jobs, workers, nearest first, oldest site's hauls first"]
        inventory["Inventory: stock, drops, pile counts, reservations"]
        population["Population: growth, starvation"]
        gameState["GameState: hunger, toasts, speed"]
        audio["Music and UI sounds"]
        settings["Settings: saved player options"]
        saveGame["SaveGame: one saved village"]
    end

    subgraph uiOut ["UI: display side"]
        hud["HUD counters and hunger bar"]
        toastFeed["Toast feed"]
    end

    player -->|"Clicks"| buildMenu
    player -->|"Clicks"| harvestable
    mainMenu -->|"new_game"| gameState
    buildMenu -->|"start_build"| buildSystem
    buildSystem -->|"Places site"| grid
    grid -->|"Spawns"| harvestable
    harvestable -->|"Breaks into"| drop
    harvestable -->|"Queues job"| jobSystem
    building -->|"Posts haul jobs"| jobSystem
    building -->|"Reserves"| inventory
    drop -->|"Registers"| inventory
    jobSystem -->|"Gives jobs once a frame"| meeple
    meeple -->|"Delivers to"| building
    building -->|"Huts spawn"| meeple
    population -->|"Starves or grows"| meeple
    gameState -->|"Reads food"| inventory
    population ==>|"Reads hunger"| gameState
    building ==>|"Calls warn"| gameState
    harvestable ==>|"Calls warn"| gameState
    audio ==>|"Resets speed"| gameState
    inventory -.->|"changed, at most every 150 ms"| hud
    jobSystem -.->|"changed, at most every 150 ms"| hud
    gameState -.->|"hunger_changed"| hud
    gameState -.->|"toast_requested"| toastFeed
```

## Economy loop

The rules as coded today, with the real numbers.

```mermaid
flowchart LR
    tree["Trees and rocks"]
    bush["Berry bushes"]
    farm["Farms, placed next to a barn"]
    drops["Wood and stone drops on the ground"]
    piles["Wood pile and stone pile"]
    site["Construction sites"]
    huts["Huts and Town Hall"]
    food[("Food stock, cap 20 plus 20 per silo")]
    hunger{"Hunger: food per meeple"}
    meeples["Meeples"]
    hall["Town Hall level"]
    unlocks["New buildings unlock"]

    tree -->|"Harvest costs 1 food, a big one 2"| drops
    drops -->|"Hauled one by one"| site
    drops -->|"Carried by free builders"| piles
    piles -->|"Hauled up to two at a time"| site
    site -->|"Completes"| huts
    bush -->|"Pick: plus 2"| food
    farm -->|"Harvest: plus 3"| food
    food --> hunger
    meeples --> hunger
    hunger -->|"Above 50: grow"| meeples
    food -->|"None: a working meeple may die, 2% per action"| meeples
    huts -->|"Housing capacity"| meeples
    meeples -->|"4, 8, 12, 16 meeples"| hall
    hall --> unlocks
    unlocks --> site
```

## Scene tree of the game scene

How `assets/Scenes/Levels/game.tscn` is nested. The whole village sits under the giant's torso, so it rides the walk cycle.

```mermaid
flowchart TD
    game["Game: root of Levels/game.tscn"]
    walk["Node2D2: giant drift (walk.gd)"]
    step["Node2D: giant step bob (Giant_step.gd)"]
    head["Head, EyeBlack (Giant_step.gd), Left Eye, Right Eye (Blink.gd)"]
    arms["Arm Foreground, Arm Background (Giant_arm_step.gd)"]
    torso["Torso sprite"]
    yard["Yard: procedural ground (yard_ground.gd)"]
    camera["Camera2D (giant_camera.gd)"]
    back["Back: y-sorted container"]
    grid["Grid (grid.gd)"]
    cells["2,091 cells: plain data, no node"]
    roadLayer["RoadLayer: draws the roads in one node, under the lit cells, each in its kind's art (road_layer.gd)"]
    cellLayer["CellLayer: draws the lit cells in one node (cell_layer.gd)"]
    devMenu["DevMenu: dev menu, console and tools, debug builds only (dev_menu.tscn)"]
    rows["StandingRow per grid row: draws the still trees, rocks and bushes of that row (standing_row.gd)"]
    objects["Buildings, and the trees, rocks and bushes that are hovered, hit, chosen or growing"]
    meeples["Meeples: plain data, one canvas item each, no node"]
    drops["Drops on the ground: plain data, one canvas item each, no node"]
    buildSystem["BuildSystem (build_system.gd)"]
    tooltip["ConstructionTooltip, created in code"]
    parallax["5 parallax background layers"]
    hud["HUD: instance of hud.tscn"]
    hudKids["Counters, jobs plate with Clear all, workers and builders plate, hunger bar, build button, worker panel, build menu, pause menu, speed button, toast feed, death screen, settings menu"]
    giantAudio["GiantAudio (giant_audio.gd)"]

    game --> walk
    walk --> step
    walk --> arms
    step --> head
    step --> torso
    torso --> yard
    torso --> camera
    torso --> back
    back --> grid
    back --> buildSystem
    grid --> cells
    grid --> roadLayer
    grid --> cellLayer
    grid --> devMenu
    grid --> rows
    grid --> objects
    grid --> meeples
    grid --> drops
    buildSystem --> tooltip
    game --> parallax
    game --> hud
    hud --> hudKids
    game --> giantAudio
```

## Scene tree of the ground scene

How `assets/Scenes/Levels/ground.tscn` is nested. The same Grid, BuildSystem and HUD, with no giant. The Grid's `world_cells` sets the size of the round world, and the Grid moves the Yard to the world's middle and gives its polygon the world's edge.

```mermaid
flowchart TD
    ground["Ground: root of Levels/ground.tscn (ground_level.gd)"]
    world["World: y-sorted container, scale 0.1"]
    grid["Grid (grid.gd), world_cells = 100,000"]
    buildSystem["BuildSystem (build_system.gd)"]
    yard["Yard: noise for the round world (yard_ground.gd)"]
    shape["Yard: Polygon2D in the world's shape, drawn with yard_ground.gdshader"]
    camera["Camera2D (ground_camera.gd): view held inside the world"]
    hud["HUD: instance of hud.tscn"]

    ground --> world
    world --> grid
    world --> buildSystem
    ground --> yard
    yard --> shape
    ground --> camera
    ground --> hud
```

## From click to finished building

The order of calls when the player builds a Small Hut. Solid arrows are calls, dashed arrows are return values and signals.

```mermaid
sequenceDiagram
    participant Player
    participant BuildMenu
    participant BuildSystem
    participant Building
    participant Inventory
    participant JobSystem
    participant Meeple
    participant HUD
    participant GameState
    participant ToastFeed

    Player->>BuildMenu: Click Small Hut
    BuildMenu->>BuildSystem: start_build(scene)
    Player->>BuildSystem: Left click on free cells
    BuildSystem->>Building: put_down: grid.place, start_construction
    Building->>Inventory: reserve(wood)
    Building->>Inventory: claim_closest(wood), in HaulJob.new
    Building->>JobSystem: add(HaulJob)
    JobSystem->>Meeple: take_job(HaulJob), nearest free meeple next frame, or now for a store trip it took over
    Meeple->>Building: deliver(wood)
    Building-->>BuildSystem: completed
    BuildSystem-->>HUD: building_completed
    HUD->>GameState: toast(Small Hut finished)
    GameState-->>ToastFeed: toast_requested
```

## Meeple job lifecycle

From `meeple_movement.gd` and `job_system.gd`. A meeple is either a builder or a worker of one building. Once a frame, `JobSystem.match_jobs` gives each new job to the nearest free builder. A new haul gives that builder the oldest site's waiting haul instead, so it never jumps an older site. Then each builder that became free takes a waiting job: the nearest haul of the oldest site (`Building.build_order`, taken when the player places the building) that has one waiting, unless a job that is not a haul, such as a marked tree, is nearer. A construction site asks for its next stage in full, leaving the stock that older sites miss for theirs, and for whole later stages while they fit under `Building.max_hauls` drops on the way and the stock can pay for them after every other site's next stage. The cap holds only while other work waits: when no job is waiting and builders stand idle, `JobSystem` asks the sites, oldest first, for that many more drops (`Building.ask_past_cap`). Those hauls are marked `HaulJob.extra`. They come after every other haul, a newly placed site gives back every one whose drop nobody picked up yet (`JobSystem.drop_extra_hauls`), and a builder walking to one still counts as free, so any other job takes it and the haul goes back to its site. There is no job limit. A worker asks its building for work with `find_work` at most every half second, and never takes the player's jobs. A builder with no job looks as often for a loose drop to carry to a pile (`Storage.find_trip`): the drop nearest to it, to the nearest pile of its kind with room. The piles have no worker slots. A builder on such a store trip still counts as free, so a player's job takes it and it puts the drop down. A new haul for a site takes over a store trip instead (`JobSystem.nearest_store_trip`, `StoreJob.hand_over`) when that trip's drop is nearer to the site than any loose drop or pile drop: the same meeple carries it straight to the site. A click on a finished building opens the `WorkerPanel`. Its arrows set the workers of the building's `worker_building()`: a farm or silo gives its barn, and a building with no slots, like a hut, hides them. The add arrow opens a slot, which the nearest free builder takes. The remove arrow drops a slot nobody took yet, or sends a worker back to being a builder. A finished building fills all its slots by itself, so the nearest free builders become its workers (`Building.STARTS_FULL`). A dead worker's slot opens again. While the panel is open, the building's workers are outlined like a selected building: only those meeples get two extra canvas items with the outline shader (`Meeple.set_highlighted`), and the panel follows `Building.workers_changed`.

The panel's Remove button asks first, then calls `Building.remove_building()`. What the building cost pops out as drops, the way a tree's drops do (a site pops out only what was delivered). Its workers go back to being builders, its hauls are recalled, and it leaves every group at once. A pile also drops what it held, and a haul that claimed a drop in it takes one of the dropped drops instead (`JobSystem.hauls_from`, `HaulJob.take_spilled`). A barn removes its farms and silos first. A removed hut leaves its meeples, so the village can be over its room. The Town Hall answers false to `can_remove()`, and its button is dimmed.

The panel's Move button calls `BuildSystem.start_move(building)`. The player places a copy with the same rules as a new building, for free; the old building stays where it is, so the copy cannot overlap it. A click calls `Building.rebuild_at(grid, cells)`: the old building shuts down like a removed one (workers back to builders, out of every group, a pile drops what it held) and puts a new site on the new cells. That site's hauls take their drops from the old building, not the stock (`HaulJob.new(site, kind, from)`, `Building.take_down`), up to `max_hauls` on the way like any site, and past it when builders are idle. The old building shows the highest stage what is left in it still pays for, so it comes down from the top as the copy goes up, and it goes once it is empty. A moved hut brings no new meeples, and a moved Town Hall keeps its level (`carry_over`). A barn comes down with its farms and silos, and each goes up again in the same place in the new plot area. A farm or silo answers false to `can_move()`, so it only moves with its barn. A save keeps both halves of a move: the old building with what is left in it, and the site, which finds it again on loading (`SaveGame`, `Building.restore_from`). Every unfinished building keeps its `build_order` in the save.

The HUD's wood, stone and food counters show `Inventory.available(kind)`, the same number placing and the Build menu check (`Building.can_afford`). It leaves out drops a site has claimed. It keeps drops a builder is carrying to a pile, because a site's haul can take that store trip over. A pile whose free drops are all still on their way (`Storage.spare` is 0) is a haul's last choice; a haul that claimed one waits at the pile for it, and takes it from the ground if the store trip is dropped (`Storage.trip_dropped`).

The HUD's jobs plate shows how many of the player's jobs wait for a meeple (`JobSystem.waiting_player_jobs`). Its Clear all button, or the C key, cancels them (`JobSystem.clear_waiting_player_jobs`). A meeple already on its way to a job keeps it. Under it, a second plate shows how many meeples are workers in a building's slot (`JobSystem.count_in_slots`) and how many are builders. It refreshes on `JobSystem.changed`, at most every 150 ms. When the last builder goes into a slot, the builders number turns red and one warning toast says so.

```mermaid
stateDiagram-v2
    direction LR
    Wandering: Builder, wandering near buildings
    QueuedJob: Queued job - harvest, haul
    WorkerWandering: Worker, wandering
    StoreTrip: Builder, carrying a loose drop to a pile
    Work: Work for its building - chop, farm
    Dead: Dead - topples and fades out

    [*] --> Wandering: spawned by a hut
    Wandering --> QueuedJob: nearest to a new job, or takes a waiting job (oldest site's haul first)
    QueuedJob --> Wandering: job done or cancelled
    Wandering --> WorkerWandering: nearest builder to an open slot
    WorkerWandering --> Work: its building has work
    Work --> WorkerWandering: task done
    Wandering --> StoreTrip: no job, a loose drop and a pile with room
    StoreTrip --> Wandering: drop stored, or put down
    StoreTrip --> QueuedJob: a new job takes it, or a site's haul takes over its drop
    QueuedJob --> Dead: no food, died after an action, job requeued
    Work --> Dead: no food, died after an action, slot opens
    Dead --> [*]
```

## How meeples find their way

From `walk_grid.gd`, `grid.gd` and `meeple_movement.gd`. Grid owns a `WalkGrid`, made from the cells in `_ready` on both worlds. It cuts the world into fine cells of 3.5 by 2.5 art pixels, two across and two down each grid cell, and keeps an `AStarGrid2D` of them plus one byte per fine cell for quick line checks. A grid cell's fine cells are the four whose centres are inside it. A fine cell is solid when it is off the world or in a building's walk area. The walk area is `GridObject.walk_cells`, an export in each building's scene: the fine cells of its footprint that block, two columns and two rows per cell, counted from the building's first (back-left) cell. Each row of cells sits 5 pixels further right on the fine columns, so `WalkGrid` finds each row's fine columns from that row's first cell, and a walk area covers the same part of each cell wherever the building stands. Fine cells off the footprint block nothing. Of the buildings only farms have no walk area, so meeples walk over them, as over trees, rocks and bushes. The shipped buildings block only part of their front row and leave its last fine column free, so there is always a gap between two of them; a walk area may block any fine cells of its footprint, and then buildings can wall meeples in. A site blocks from the moment `Grid.place` puts it down, so a ghost waiting for its land does not.

A meeple's `move_to` aims at a free spot: the goal itself, or when that is on a walk area, the free spot on the building's cells nearest the meeple. When the straight line there is clear and no road could be quicker, it walks straight at once. Otherwise it waits in Grid's queue, which `_process` serves first each frame, for at most `Grid.path_budget_ms` (6 ms while more than 30 meeples wait, as after loading a save). While it waits it walks straight when the line is clear, and stands still when it is not. The route is searched on the fine cells, then pulled straight wherever the line is clear. A trip of 12 cells or more goes by road when walking to the nearest road, along it and off it takes at most `prefer` times as long as walking straight. Roads are a small `AStar2D` of their own. Each kind of road is a `Road` scene, like `dirt_path.tscn`, with its own `speed` (how many times faster a meeple walks on it) and `prefer`. A road cell costs the fastest kind's speed over its own speed in the road graph, so the search finds the quickest way along the roads; the trip then counts each piece of road at its own speed and uses the largest `prefer` of the kinds on its way. Each leg of a route carries a road byte, 0 off the roads, else 1 + the kind of road it walks slowest on, and a meeple walks a leg `WalkGrid.leg_speeds[byte]` times faster. A route's road legs end where the kind of road changes, so a slow cell slows only its own piece. A goal in another part of the world, as on the giant's separate patches, is walked to in a straight line, as before. Asking again for a goal in the same fine cell keeps the route, so a re-aim at a flying drop costs nothing.

When `Grid.place` puts down a walk area, meeples standing on it step to the nearest free spot (`Meeple.make_way`), and meeples with any leg still ahead that crosses it ask for a new route. Grid asks only the meeples whose `way_box`, a box around the rest of their way, meets the walk area, so placing a building among thousands of meeples stays cheap.

To see all this in the game, run a debug build, press the ` key (left of 1) and open the Paths tab of the dev menu (see [Dev tools](#dev-tools)). `PathTools` has two views: the walk map (`walk_map.gdshader` tints the fine cells, red on a walk area, brown on a road of any kind, dark off the world) and every meeple's way ahead (`Meeple.add_way_lines`). M adds 500 meeples at the Town Hall. The Inspect tab shows one clicked meeple's way and state (`Meeple.way_state`), and the Perf tab the route numbers from `Grid.paths_found` and `Grid.path_usec`.

## Dev tools

From `assets/Scripts/Dev/`. Only a debug build has them: `DevMenu` sits under Grid in `grid.tscn`, so both game scenes get it, and an exported game frees it, with every tool, in `_ready`. A hint under the HUD's speed button says which keys open it, in words ("key left of 1"), not as a bare `` ` ``.

- The ` key opens the dev menu, a panel of tabs. Each tab is a tool: a scene whose root extends `DevTool`, listed once in `DevMenu.TOOLS`. `DevMenu` moves the tool's `page` (its controls) into the tabs, and the tool's own node stays under `DevMenu`, so it can draw in Grid's space over the world. To add a tool, make its scene and script and add the scene to `TOOLS`.
- The / key opens `DevConsole`, at the bottom left, clear of the Build button. Esc or its Close button closes it. Each tool adds its commands in `add_commands`; `help` lists them all. While the console is open it keeps the keyboard (a click elsewhere drops it, and the console takes it back), so `InputMode.is_typing()` is true, and the game keys that a text box cannot stop (the build menu's number keys, the camera's WASD and QE) do nothing.
- What a tool did goes through `DevMenu.say`: a line in the console, and while the console is closed, the status line at the bottom for a few seconds, in red for an error.
- Mouse clicks over the world reach `DevMenu._input` before the game. It hands them to the tool that holds the mouse (`take_mouse`), or else to each tool's `world_input`. A tool that takes a click marks it handled, so no building is placed or picked and no tree is clicked. Esc or a right click lets go of the mouse.
- The tools use the game's own functions, so counts, caps, the HUD and saves stay right. Time sets `GameState.set_dev_speed` (0 holds the game still; the F key and the HUD's button go back to the player's speeds). Cheats use `Inventory.add`, `Storage.add_stock`, `Grid.add_drop`, `Building.finish_now`, `TownHall.upgrade` and `BuildMenu.unlock_all`. Spawn uses `Grid.spawn_meeple`, `Grid.restore_standing` and `Grid.add_drop`, and its clear brush `Harvestable.remove_now`, `ResourceDrop.consume` and `Meeple.die`.
- A tool can have a `readout`, a panel that stays on screen while the menu is closed. `DevMenu` moves every readout into one column at the top left, under the HUD, so they never cover each other. The line that says what a click does now sits at the bottom, above the Build button.
- Jobs reads `JobSystem.waiting_jobs()`, `JobSystem.workers` and each building's `workers`, and words each job with `Job.describe()`. A click on a row moves the camera there (`DevMenu.look_at_spot`) and hands a meeple or building to Inspect (`DevMenu.find_tool`).
- Inspect picks a meeple by its body, or a building by its picture or its cells, and reads `Building.missing()`, `next_stage_needs()`, `construction_state()`, `incoming()`, the pile, silo, farm and barn numbers, and the workers' jobs.
- Perf splits a frame's time into parts: `Grid.meeple_usec` (meeples), `Grid.path_usec` (routes), `JobSystem.match_usec` (job matching), the rest of `_process` (from the tree's `process_frame` signal to Perf's own `_process`, which runs last), the renderer's measured CPU time, and what is left. The GL Compatibility renderer the game uses does not measure the renderer's time, so there the overlay shows "Drawing and rest" as one part. Grid and JobSystem measure only in debug builds.
- Saves keeps three slots in `user://dev_slot_N.dat` through `SaveGame.save_copy`, `load_copy` and `read_copy`, the same gather and restore as the real save, so a slot keeps everything the save keeps. Loading a slot saves the normal game you are in first, then opens the level the slot was saved in as a test world, like a scenario: `load_copy` calls `SaveGame.open_scenario_next`, so it is never saved over the real save. Delete asks once more before it calls `SaveGame.delete_save`.
- Scenarios opens ready-made test worlds: a Town Hall level 1 to 5 village, 500 to 10,000 meeples, every building, a rich start, food over the cap (#157), too few homes (#158), and two on the giant. `DevScenarios` (`dev_scenarios.gd`) lists them as data; `ScenarioList` makes their buttons, for this tab and for the main menu's Dev scenarios button (`ScenarioPicker`, debug builds only). `DevScenarios.open` starts a new game in the scenario's level and keeps the scenario's id in a static variable; when that world is made, `ScenarioTools` builds it with the game's own functions: `TownHall.restore_level`, `Grid.place` and `Building.complete` as a save does, `Storage.add_stock`, `Inventory.add`, `CheatTools.give` and `Grid.spawn_meeple`. Code, not save files, so a scenario keeps working when the save changes shape. `SaveGame.open_scenario_next` marks the world: it is never saved over the real save, its game over deletes nothing, and the opening tutorial is skipped. Opening a scenario from a normal game saves that game first. After a test world's game over, Retry (`DevScenarios.retry`) builds the same scenario again, or a blank test world for one loaded from a slot, so it stays unsaved.
- The command line opens a scenario at once: `-- --scenario=hall3`, on the first visit to the main menu only (`DevScenarios.take_command_line_scenario`). With `--soak-minutes=3` it prints a line every 30 seconds and quits after that long, for the local soak script (see [ci.md](ci.md#soak-test-local-only)).

```mermaid
flowchart LR
    grid["Grid (grid.gd)"]
    menu["DevMenu (dev_menu.tscn): ` key, tabs, hint, status line, say()"]
    console["DevConsole: / key, Esc or Close, help, Tab, history"]
    paths["Paths (path_tools.tscn): walk map, routes, add 500 meeples"]
    time["Time (time_tools.tscn): hold still, step, x1 to x16"]
    cheats["Cheats (cheat_tools.tscn): resources, finish sites, instant build, unlock, Town Hall level"]
    spawn["Spawn (spawn_tools.tscn): place with the mouse, clear brush"]
    jobs["Jobs (job_tools.tscn): waiting jobs, builders, idle, workers"]
    inspect["Inspect (inspect_tools.tscn): one building or meeple, readout"]
    perf["Perf (perf_tools.tscn): FPS, counts, frame time by part, readout"]
    saves["Saves (save_tools.tscn): 3 slots, delete the real save"]
    scenarios["Scenarios (scenario_tools.tscn): builds the scenario a new world was opened for"]
    scenarioData["DevScenarios: the list, open(id), retry(), command line"]
    picker["Main menu: Dev scenarios button, ScenarioPicker"]
    readouts["Readouts column, top left"]
    game["GameState, Inventory, Storage, Building, TownHall, BuildMenu"]
    jobSystem["JobSystem"]
    saveGame["SaveGame: save_copy, load_copy, read_copy"]

    grid --> menu
    menu --> console
    menu --> readouts
    menu --> paths
    menu --> time
    menu --> cheats
    menu --> spawn
    menu --> jobs
    menu --> inspect
    menu --> perf
    menu --> saves
    menu --> scenarios
    paths -. commands .-> console
    time -. commands .-> console
    cheats -. commands .-> console
    spawn -. commands .-> console
    jobs -. commands .-> console
    inspect -. commands .-> console
    perf -. commands .-> console
    saves -. commands .-> console
    scenarios -. commands .-> console
    inspect -. readout .-> readouts
    perf -. readout .-> readouts
    jobs -- "a clicked row" --> inspect
    time --> game
    cheats --> game
    spawn --> grid
    jobs --> jobSystem
    inspect --> game
    perf --> grid
    perf --> jobSystem
    saves -- "a slot loads as a test world, not saved" --> saveGame
    scenarios --> scenarioData
    picker --> scenarioData
    scenarioData -- "new world, not saved" --> saveGame
    scenarios --> game
    scenarios --> grid
```

## Building construction lifecycle

These states have no names in code. They come from four flags, the land timer and two groups in `building.gd`.

```mermaid
stateDiagram-v2
    direction LR
    Preview: Preview ghost following the mouse
    WaitingForLand: Ghost on its cells, trees, rocks and bushes marked to be cleared
    Completed: Completed - in group completed_buildings

    [*] --> Preview: BuildSystem.start_build
    Preview --> [*]: Esc or end_build
    Preview --> UnderConstruction: click on free cells and can afford
    Preview --> WaitingForLand: a barn, farm or silo clicked over trees, rocks or bushes, and can afford
    WaitingForLand --> UnderConstruction: land cleared
    WaitingForLand --> [*]: a clearing job cancelled, or removed

    state UnderConstruction {
        [*] --> Hauling
        Hauling --> Blocked: next stage not covered
        Blocked --> Hauling: resources become available
        Hauling --> Paused: right-click
        Paused --> Hauling: right-click
    }

    UnderConstruction --> Completed: last stage paid for
    Completed --> [*]
```

## Game flow between screens

```mermaid
stateDiagram-v2
    direction LR
    MainMenu: Main menu - Main_Menu.tscn
    Playing: Playing - Levels/game.tscn
    Ground: Playing on the ground - Levels/ground.tscn
    Paused: Paused - tree paused
    GameOver: Game over - death screen
    SettingsScreen: Settings - UI/settings_menu.tscn

    [*] --> MainMenu
    MainMenu --> Playing: Start calls new_game
    MainMenu --> Ground: Ground world button calls new_game
    MainMenu --> Playing: Continue loads the save
    MainMenu --> Ground: Dev scenarios, debug builds only
    Playing --> Paused: Esc
    Paused --> Playing: Resume
    Paused --> MainMenu: Menu button saves first
    MainMenu --> SettingsScreen: Settings button
    Paused --> SettingsScreen: Settings button
    SettingsScreen --> MainMenu: Back from the main menu
    SettingsScreen --> Paused: Back from the pause menu
    SettingsScreen --> MainMenu: Return to main menu, in a game
    Playing --> GameOver: all meeples died
    GameOver --> Playing: Retry reloads the scene
    Ground --> GameOver: all meeples died
    GameOver --> Ground: Retry reloads the scene, or rebuilds a dev scenario
    GameOver --> MainMenu: Menu button
    MainMenu --> [*]: Quit
    Paused --> [*]: Quit
    GameOver --> [*]: Quit
    SettingsScreen --> [*]: Quit game
```

## Editor tools

Editor plugins live in `addons/`, the folder Godot loads them from. They run only in the editor, never in the game.

The building table (`addons/building_table/`, #33) adds one **Game data** tab to the bottom panel, with three pages in it, and a warning box to the Inspector. The first two pages are for buildings. They read every scene in `assets/Scenes/Buildings/` and the `BUILDINGS` list in `Build_Menu.gd`. Edits are saved to those files straight away, and each page has an Undo button that puts back the file of the last change, once (`building_saver.gd` keeps its text from before). When that change also made a new file, like New building... or New resource..., Undo moves the new file to the trash too.

- **Buildings** (`building_table.gd`) compares every building in one table: its numbers, whether it is in the build menu, its total cost, a Special column that sums up the values only its kind has (a road's speed and prefer, a silo's food capacity), and its warnings. New building... copies a scene, so a copy of a road is a road.
- **Building details** (`building_page.gd`) edits one building. On the left are the stages: each stage's picture cut from the sprite sheet with its cost under it. A road has no stages, so its left side is one Picture part instead. On the right are the name, text and menu icon, the game rules, the special values, the walk area, and the whole sprite sheet with each picture marked (`sheet_view.gd`). Each warning shows in the part it is about. Stages that share one cost change together; "Shared by N" gives one stage its own cost. Picking a row in Buildings picks the building here; Edit details or a double-click opens the page.
  - **Special values** ("Road values", "Barn values"): every exported value the building's script, and any script between it and `Building`, adds. They are found from the script's property list, not by name, so a new kind of building shows its values with no change here. Numbers (with the step and range of an `@export_range`), ticks, text, choices and colours can be changed; scenes, lists and nodes are shown as text. A pile's Holds and the Town Hall's meeple counts keep their own rows. The ## comment above a value is its tooltip.
  - **Walk area** (`walk_view.gd`): the finished picture over the footprint's grid cells and their fine cells, drawn where the game draws them for a building on grid cell (0, 0). Left-click or drag paints fine cells red, right-click or drag clears them, and Clear and Fill footprint set them all. One stroke is one save to `walk_cells`, so Undo takes back a whole stroke. `fine_cell` in `walk_view.gd` finds the fine cells with the same sums as `WalkGrid._area_ids`.
  - Rows a building does not use are left out, in both pages: the facts list them in `unused`. The Town Hall has no Unlock. A road (`Road`) has no stages, costs, workers, hauls, footprint, walk area, ghost or menu icon: it is free, laid at once by dragging, and its button shows a piece of its art. Its art is drawn in its tint.
- **Inspector**: picking the root node of a building scene shows its warnings at the top of the Inspector (`building_inspector.gd`), with a button to open it in Building details.

The third page, **Resources** (`resource_table.gd`, #174), is for the things the world grows and drops. It has three pages of its own:

- **Trees, rocks, bushes**: one row per scene in `assets/Scenes/Resources/`, with its picture. It edits whether the world grows it (the `spawnables` list in `assets/Scenes/Env/grid.tscn`), how many, how often it grows back and whether it clumps, how many hits it takes, its food cost and how many of each drop it leaves. A second small table holds what only bushes have: food per pick, regrow time and lives. The regrow check time at the top is the grid's `respawn_interval`. **New resource...** copies a tree, rock or bush scene beside the others, with a new uid and its own root name (`building_files.gd` `copy_scene`, the same as New building), and by default adds it to the `spawnables` list so the world grows it. It refuses a name that would show the same as a scene there is (`big_tree.tscn` beside `big-tree.tscn` both read "Big Tree"), and it says how many the copy will grow, because it keeps the Count of the one it copies. Undo takes it back. Then **Change picture...** opens (`picture_dialog.gd`): a tree or rock gets one picture, a whole image or a box of a sheet; a bush gets its `SpriteFrames` cut from a row of equal pictures. A picture too big for the window is shown smaller there.
- **Drops**: one row per scene in `assets/Scenes/Resources/Drops/`, with what leaves it and how far and how long it flies.
- **Village rules**: the numbers in `assets/Res/village_rules.tres`, the same `VillageRules` resource `Inventory` and `Population` load. Only food can be set to start in stock: wood and stone must lie in the world as drops for builders to carry, so stock of them that is only a number is a warning.

Problems are listed above each table and the name of each row they are about turns orange: something that never grows, a scene nothing uses (not in the world's list and no file outside `addons/` loads it by path or uid; one only tests load says so, and not to delete it), a drop count of 0, a drop scene `ResourceDrop.SCENES` does not point to, fly min over fly max, new meeples moving in while food is short. Edits save straight away, the same way as the building tabs: a scene with unsaved changes in the editor is left alone, and an open one is reloaded.

```mermaid
flowchart LR
    Plugin[plugin.gd<br/>adds the Game data tab and the Inspector box] --> Table[building_table.gd<br/>Buildings page]
    Plugin --> Page[building_page.gd<br/>Building details page]
    Plugin --> Inspector[building_inspector.gd<br/>warnings in the Inspector]
    Plugin --> Resources[resource_table.gd<br/>Resources page]
    Resources --> ResourceFacts[resource_facts.gd<br/>trees, rocks, bushes, drops, rules and their warnings]
    Resources --> Saver
    Resources --> Picture[picture_dialog.gd<br/>Change picture window]
    Resources --> Files
    ResourceFacts -. reads .-> ResourceScenes[(assets/Scenes/Resources/*.tscn<br/>Drops/*.tscn, grid.tscn)]
    Resources -. saves .-> Rules[(village_rules.tres)]
    Page --> Sheet[sheet_view.gd<br/>the whole sheet, marked]
    Page --> Walk[walk_view.gd<br/>the walk area, painted]
    Table --> Facts[building_facts.gd<br/>numbers, look and warnings of one scene]
    Page --> Facts
    Inspector --> Facts
    Page --> Edits[building_edits.gd<br/>stage costs, adding and removing stages]
    Table --> Saver[building_saver.gd<br/>opens, edits and saves a scene, and undoes the last change]
    Page --> Saver
    Saver --> Files[building_files.gd<br/>scene list, menu list, copying a scene]
    Facts -. reads .-> Scenes[(assets/Scenes/Buildings/*.tscn)]
    Saver -. saves .-> Scenes
    Saver -. saves .-> ResourceScenes
    Files -. edits the BUILDINGS list .-> Menu[(Build_Menu.gd)]
```

The editor does not run the game's building scripts, so `building_facts.gd` works out names, stages, costs, capacity and Town Hall levels from the scene's properties. The editor keeps only a building script's exported values, so the special values and the walk area must be `@export`s to show. `addons/building_table/tests/test_building_facts.gd` checks that these match the game's own `display_name()`, `last_stage()`, `costs`, `capacity()` and `max_level()`, that changing a shared stage cost changes it for every stage that shares it, until one is given its own, that a road lists its speed, prefer and tint as special values, and that the walk area page blocks the same fine cells as `WalkGrid` in every row phase. `test_resource_facts.gd` checks that the Resources tab finds the bushes and pictures the game uses, and that every drop scene is the scene `ResourceDrop.SCENES` makes its kind from, because a save brings a drop back by its kind alone.

A building's name is its optional `building_name`, or its file name when that is empty, so renaming a building never renames its file: saves and the build menu keep finding the scene by its path.

## Class diagrams

Three diagrams cover the game scripts but six tiny ones: `walk.gd`, `Blink.gd`, `menu_meeple.gd`, `resource_ui.gd`, `mouse.gd` (the cell cursor) and `village_rules.gd` (the numbers resource). Of the dev tools only `DevMenu`, `DevTool` and the tools that read the world most are drawn; the flowchart in [Dev tools](#dev-tools) has them all. The test runner (`assets/Scripts/Dev/test_runner/`) and the tests are left out too.

How to read them:

- A solid arrow with a triangle means "extends".
- A dotted arrow means "holds or uses".
- `+` is public, `#` is meant to be overridden. Private members are left out.
- `<<autoload>>` is a global singleton, `<<resource>>` is a data resource, `<<unnamed>>` is a script without a `class_name`.
- `<<scene>>` is the root script of a scene that the game reads once as a template (`MeepleLook` is `meeple.tscn`, `DropLook` is a drop scene in `Scenes/Resources/Drops`).

### Class diagram 1: world objects

Everything that sits on the grid: the grid itself, harvestables, drops and all building types.

```mermaid
classDiagram
    direction TB
    class Grid {
        +grid_size: int = 50
        +world_cells: int, 0 on the giant
        +edge_wobble: float
        +round_ground: YardGround
        +start_building: PackedScene
        +spawnables: Array[PackedScene]
        +generation_seed: int
        +respawn_interval: float
        +cell_at(world_pos): Cell
        +cells_near(world_pos, radius)
        +free_cells_at(pos, width, depth)
        +cells_under(pos, width, depth)
        +cells_next_to(cells)
        +cells_around(obj, radius)
        +cells_at_offsets(origin, offsets)
        +place(obj, cells)
        +remove(obj)
        +lift(obj)
        +spawn_meeple(at): Meeple
        +add_drop(scene, at): ResourceDrop
        +wake(item): Harvestable
        +nearest_standing(at, accept): Standing
        +road_kind(scene): int / road_template(kind): Road
        +has_road(cell) / road_kind_at(cell) / can_have_road(cell)
        +add_road(cell, kind) / remove_road(cell)
        +saved_roads() / restore_road(coords, kind)
        +walk: WalkGrid
        +path_budget_ms: float = 1.0
        +queue_path(meeple)
        +meeples() / path_queue_size() / path_queue_place(meeple)
        +paths_found / path_usec / meeple_usec: int, for the dev tools
        +standing_count(): int
    }
    class WalkGrid {
        +leg_speeds: PackedFloat32Array
        +build(cells, grid_size, cell_scale)
        +add_base(obj) / remove_base(obj)
        +add_road_kind(speed, prefer)
        +set_road(coords, kind)
        +find_route(from, to): points and road legs
        +road_on_line(from, to): road byte
        +reach_point(goal, stop_cells, from)
        +may_take_road(from, to) / clear_line(from, to)
        +is_free(at) / free_point(at)
        +changes: int / map_layers(), for the dev tools
    }
    class DevMenu {
        <<scene>>
        +debug builds only
        +TOOLS: one tab per DevTool scene
        +take_mouse(tool, status) / release_mouse(tool)
        +find_tool(script): DevTool
        +look_at_spot(at)
    }
    class DevTool {
        +title / page / readout
        +add_commands(console)
        +world_input(event, at): bool
    }
    class PathTools {
        +walk map, routes
    }
    class InspectTools {
        +inspect_meeple(meeple) / inspect_building(building)
    }
    class PerfTools {
        +frame time by part
    }
    class AreaIndex {
        +add(item, at) / remove(item, at) / move(item, from, to)
        +best(from, score, bound): the lowest score, looking near first
    }
    class Standing {
        +kind: Spawnable
        +cells: Array[Cell]
        +position: Vector2
        +wobbles: int
        +stage / regrow_timer / emptied: bushes only
        +node: Harvestable
        +is_free(): bool
    }
    class StandingRow {
        +add(item) / remove(item)
    }
    class Cell {
        +position: Vector2
        +occupant: GridObject or Standing
        +kept_for: Building or null
        +highlight(alpha, color)
    }
    class CellLayer {
        +set_lit(cell, color)
    }
    class RoadLayer {
        +MIDDLE, RIGHT_LINK, DOWN_LINK: pieces of a road's art
    }
    class GridObject {
        +area: Area2D
        +footprint, footprint_depth: int
        +hoverable: bool
        +grid: Grid
        +cells: Array[Cell]
        +set_selected(on, tint)
        +flash(color)
        +reject()
        +spawn_effect(scene)
        +walk_cells: Array[Vector2i]
        +blocks_walking(): bool
        #_on_clicked()
    }
    class BuildSystem {
        +signal build_started(scene)
        +signal build_ended
        +signal building_placed(building)
        +signal building_completed(building)
        +signal placement_failed(reason, hint)
        +grid: Grid
        +start_build(scene)
        +end_build()
        +start_move(building)
        +start_roads(scene)
        +is_building(): bool
    }
    class ResourceDrop {
        +kind: String
        +claimed: bool
        +position: Vector2
        +global_position: Vector2
        +scene_of(kind)$: PackedScene
        +launch()
        +show() / hide()
        +consume()
        +is_in_world(): bool
    }
    class DropLook {
        <<scene>>
        +kind: String
        +launch_distance_min / max: float
        +launch_duration: float
        +draw(item)
    }
    class Harvestable {
        +wobbles_to_break: int
        +wobble_interval: float
        +drops: Dictionary[PackedScene, int]
        +food_cost: int
        +target_count: int
        +respawn_chance: float
        +can_harvest(): bool
        +is_free(): bool
        +claim(job) / release(job)
        +standing: Standing
        +harvest(): bool
        +grow_in()
        +texture_for(item): Texture2D
        +is_still(): bool
        +cancel_job()
        +remove_now(): dev tools' clear brush
        +display_name(): String
        +is_marked(): bool
        +mark_for_clearing()
    }
    class Building {
        +signal completed
        +signal missing_changed
        +signal workers_changed
        +frames: Array[BuildFrame]
        +min_to_start: Dictionary[String, int]
        +required_town_hall_level: int
        +building_name: String
        +description: String
        +worker_slots: int
        +max_hauls: int
        +build_order: int
        +workers: Array[Meeple]
        +wanted_workers: int
        +costs: Dictionary (computed)
        +put_down(grid, cells)
        +start_construction()
        +ask_past_cap(extra): int
        +give_back(haul)
        +deliver(kind)
        +complete()
        +toggle_paused()
        +can_afford()
        +places_by_drag(): bool
        +missing() / next_stage_needs()
        +find_work(worker): Job
        +add_worker(meeple) / lose_worker(meeple)
        +worker_building(): Building
        +add_worker_slot() / remove_worker_slot()
        +can_remove(): bool
        +remove_building()
        +can_move(): bool
        +rebuild_at(grid, cells): Building
        +carry_over(old)
        +take_down(kind): ResourceDrop
        +moved_from(): Building / is_coming_down(): bool
        +icon(): Texture2D
        +display_name(): String
        +name_from_path(path) static
        +can_place_at() / placement_area()
        +area_at(grid, anchor): Array[Cell]
        +build_after(scene): PackedScene
        +note(): String
        +clears_land(): bool
        +is_waiting_for_land(): bool
        +mark_land(grid, cells)
        +land_not_cleared(cell)
        +cancel_waiting(say)
        +finish_now(): bool, for the dev tools
        +check_land(): for the dev tools
        +incoming(): Dictionary[String, int]
    }
    class BuildFrame {
        <<resource>>
        +costs: Dictionary[String, int]
        +total(): int
    }
    class Bush {
        +food_per_harvest: int
        +regrow_time: float
        +empties_to_destroy: int
        +regrow(item, delta): bool
        +texture_for(item): Texture2D
        +can_harvest(): bool
        #_hit(): bool
    }
    class Hut {
        +meeple_capacity: int
        +meeples_when_finished: int
        +spawn_meeple()
        +complete()
    }
    class Storage {
        +kind: String
        +max_items: int
        +capacity(): int
        +held(): int
        +has_room(): bool
        +store(drop)
        +add_stock(amount): int, for the dev tools
        +claim() / unclaim()
        +spare(): int
        +unclaimed(): int
        +take(): ResourceDrop
        +find_trip(builder)$: StoreJob
        +make_store_job(drop): StoreJob
        +trip_ended() / trip_dropped(drop)
        +remove_building()
    }
    class Road {
        +speed: float
        +prefer: float
        +tint: Color
        +places_by_drag(): true
        +icon(): its art in its tint
    }
    class Lumberjack {
        +chops: PackedScene
        +find_work(worker): ChopJob
    }
    class Barn {
        +base_slots: int = 3
        +plot_offsets: Array[Vector2i]
        +plots: Array[BarnPlot]
        +farm_scene: PackedScene
        +slots(): int
        +has_room_for(plot): bool
        +find_work(worker): FarmJob
        +add_plot(plot)
        +plot_on(cell): BarnPlot
        +plot_area(): Array[Cell]
        +in_plot_range(cells): bool
        +remove_building()
    }
    class BarnPlot {
        +barn: Barn
        +restricts_placement(): bool
        +placement_area(grid)
        +can_place_at(grid, cells)
        +placement_hint(): String
    }
    class Windmill {
        +extra_barn_slots: int = 1
        +spin_speed: float
        +wheel: Sprite2D
        +complete()
    }
    class StoneHut {
    }
    class TownHall {
        +signal upgraded(new_level)
        +meeples_required: Array[int]
        +level() / max_level()
        +can_upgrade(): bool
        +upgrade(): bool
        +meeples_for_next_level(): int
        +find_town_hall() static
        +current_level() static
        +can_remove(): false
    }
    class Farm {
        +grow_time: float
        +food_per_harvest: int
        +harvest_time: float
        +is_ripe() / can_harvest_now()
        +harvest_crop()
        +grow_stages(): int
        +start_growing()
    }
    class Silo {
        +food_capacity: int = 20
        +complete()
    }
    GridObject <|-- Harvestable
    GridObject <|-- Building
    Harvestable <|-- Bush
    Building <|-- Hut
    Building <|-- Storage
    Building <|-- Lumberjack
    Building <|-- Barn
    Building <|-- BarnPlot
    Building <|-- Windmill
    Building <|-- Road
    Hut <|-- StoneHut
    Hut <|-- TownHall
    BarnPlot <|-- Farm
    BarnPlot <|-- Silo
    Grid ..> Cell : one per spot, 2,091 on the giant, about 100,000 on the ground
    Cell ..> GridObject : occupant
    Cell ..> Standing : occupant
    Grid ..> Standing : trees, rocks, bushes
    Grid ..> AreaIndex : one per kind of tree, rock or bush
    Standing ..> StandingRow : drawn by, while still
    Standing ..> Harvestable : node, while awake
    Cell ..> CellLayer : lit by
    Grid ..> RoadLayer : road kinds by coords, drawn by
    Grid ..> Road : one copy per kind, out of the tree
    Grid ..> WalkGrid : walk, where meeples can go and their routes
    WalkGrid ..> GridObject : walks around its walk_cells
    Grid *-- DevMenu : dev tools, debug builds only
    DevMenu *-- DevTool : one per tab
    DevTool <|-- PathTools
    DevTool <|-- InspectTools
    DevTool <|-- PerfTools
    PathTools ..> WalkGrid : reads walk and meeples
    InspectTools ..> Building : reads stage, stock, workers
    PerfTools ..> Grid : reads the timings and counts
    Harvestable ..> ResourceDrop : breaks into
    ResourceDrop ..> DropLook : reads look and numbers
    Building ..> BuildFrame : cost per stage
    BuildSystem ..> Building : previews and places
    Barn ..> BarnPlot : plots
```

### Class diagram 2: jobs, meeples and the simulation singletons

How work gets done: the waiting jobs, the five job types, the meeple that runs them, and the two singletons that hold the economy and the population.

```mermaid
classDiagram
    direction TB
    class JobSystem {
        <<autoload>>
        +signal changed
        +workers: Array[Meeple]
        +add(job)
        +match_jobs()
        +worker_freed(worker)
        +finish(job)
        +requeue(job, worker)
        +cancel(job)
        +open_slot(building) / close_slot(building)
        +take_partner(job): HaulJob
        +give_back(haul) / drop_extra_hauls()
        +note_build_order(order)
        +recall_hauls(site)
        +hauls_from(pile): Array[HaulJob]
        +store_trip_started(trip) / store_trip_ended(trip)
        +nearest_store_trip(kind, pos): StoreJob
        +job_count(): int
        +waiting_player_jobs(): int
        +clear_waiting_player_jobs()
        +count_in_slots(): int
        +waiting_jobs(): Array[Job] / open_slot_count(): int
        +match_usec: int, for the dev tools
        +reset()
    }
    class Job {
        +cancelled: bool
        +place(): Vector2
        +describe(): String
        +start(worker)
        +update(worker, delta): bool
        +abort(worker)
    }
    class Meeple {
        +job: Job
        +workplace: Building
        +grid: Grid
        +position: Vector2
        +way_box: Rect2
        +global_position: Vector2
        +tick(delta): bool
        +move_to(pos, stop_cells)
        +find_path()
        +make_way(box)
        +stop()
        +leave_workplace()
        +has_arrived(): bool
        +carry(kind, amount)
        +abandon_job()
        +is_free(): bool
        +take_job(job)
        +did_work()
        +set_highlighted(on)
        +die()
        +is_dead() / centre() / target()
        +add_way_lines(...) / way_state(), for the dev tools
    }
    class MeepleLook {
        <<scene>>
        +speed: int
        +wander_radius: float
        +draw(item, body_color, frame, head_offset_y)
        +draw_outline(items, body_color, frame, head_offset_y)
    }
    class Population {
        <<autoload>>
        +signal all_meeples_died
        +huts: Array[Hut]
        +rules: VillageRules
        +after_work(meeple)
        +capacity(): int
        +add_hut(hut) / remove_hut(hut)
    }
    class Inventory {
        <<autoload>>
        +signal changed
        +count(kind): int
        +available(kind): int
        +add(kind, n) / spend(kind, n)
        +reserve(kind, n)
        +claim_closest(kind, pos, nearer_than): ResourceDrop or Storage or null
        +has_loose(): bool
        +nearest_loose(kind, pos): ResourceDrop
        +drop_moved(drop, from, to)
        +food_cap() / food_full()
        +room(kind): int
        +register(drop) / unregister(drop)
        +clear_drops()
        +reset()
    }
    class HarvestJob {
        +target: Harvestable
    }
    class HaulJob {
        +site: Building
        +kind: String
        +carrier: Meeple
        +extra: bool
        +gives_way(): bool
    }
    class ChopJob {
        +target: Harvestable
    }
    class FarmJob {
        +farm: Farm
    }
    class StoreJob {
        +site: Storage
        +meeple: Meeple
        +hand_over(): ResourceDrop
    }
    Job <|-- HarvestJob
    Job <|-- HaulJob
    Job <|-- ChopJob
    Job <|-- FarmJob
    Job <|-- StoreJob
    JobSystem ..> Job : pending and active
    Inventory ..> AreaIndex : one per kind of drop
    Meeple ..> Job : runs one job
    Meeple ..> MeepleLook : reads look and numbers
    Population ..> Meeple : starves
```

### Class diagram 3: UI, audio, camera and the giant

The remaining singletons and everything the player sees. The arrow from `UISounds` to `GameState` is a rule hiding inside an audio script: a warning toast resets the game speed.

```mermaid
classDiagram
    direction TB
    class GameState {
        <<autoload>>
        +signal hunger_changed(value)
        +signal starved
        +signal toast_requested(text, kind)
        +signal speed_changed(speed)
        +hunger: float
        +speed: float
        +SPEEDS = 1, 1.5, 2, 3
        +new_game()
        +toast(text, kind)
        +tip(text) / fact(text) / warn(text)
        +cycle_speed()
        +set_speed_index(i)
        +set_dev_speed(value) / has_dev_speed()
    }
    class UISounds {
        <<unnamed>>
    }
    class Music {
        <<autoload>>
        +MENU_SCENE, GAME_SCENE, GROUND_SCENE: String
        +play_success_riff()
        +fade_out_game_over(seconds)
    }
    class VillageAudio {
        <<autoload>>
        +LIBRARY: axe, pickaxe, grass, hammer, log, hurt
        +VOICE_COUNT = 6
        +play(sound_name, at)
    }
    class SaveGame {
        <<autoload>>
        +signal saved
        +has_save(): bool
        +continue_game(): bool
        +save_now(): bool
        +save_and_quit()
        +delete_save()
        +save_copy(path) / load_copy(path) / read_copy(path): dev slots
        +open_scenario_next() / is_scenario(): dev scenarios are not saved
        +restore_world(grid)
        +is_continued(): bool
    }
    class Settings {
        <<autoload>>
        +changed(key) signal
        +get_value(key)
        +set_value(key, value)
        +reset(keys)
        +multiplier(key) float
    }
    class SceneFader {
        <<autoload>>
        +FADE_SECONDS = 0.35
        +change_scene(target)
        +is_busy(): bool
    }
    class InputMode {
        <<autoload>>
        +signal changed(using_mouse)
        +DEFAULT_FOCUS: group name
        +using_mouse: bool
        +focus_default()
        +is_typing(): bool
    }
    class SettingsMenu {
        +signal closed
        +TABS: display, audio, controls, gameplay, other
        +in_game: bool
        +open() / close()
        +open_credits()
        +default_focus_target(): Control
    }
    class SettingsButton {
        +menu: SettingsMenu
        +gray: bool
    }
    class UiArt {
        +BUTTONS, FRAMES
        +apply(button, name) static
        +button(name) static
        +frame(name, margins, padding) static
    }
    class PixelStyle {
        +PX = 4
        +colors: PANEL, BUTTON, TEXT and more
        +box(fill, rings) static
        +stylebox(texture, rings) static
        +style_button(button) static
    }
    class MainMenu {
        <<unnamed>>
        +start_button, ground_button, credits_button, quit_button
        +settings_menu: SettingsMenu
    }
    class HUD {
        <<unnamed>>
        +build_system: BuildSystem
        +build_menu: BuildMenu
        +pause_menu, death_screen: PauseMenu
        +camera: CameraControls
        +labels, hunger_bar, speed_button
        +jobs_label, clear_jobs_button
        +workers_label, builders_label
        +OPENING_TIPS, TIPS, FUN_FACTS
    }
    class BuildMenu {
        +BUILDINGS: 12 PackedScenes, the dirt path last
        +HOTKEYS: 1 to 0 and minus
        +build_system: BuildSystem
        +open() / close()
        +unlocked_names(level)
        +unlock_all: static, for the dev tools
        +display_name(scene) static
        +a road entry: start_build, which lays roads (places_by_drag)
    }
    class WorkerPanel {
        +GROUP: worker_panel
        +open(building) / close()
    }
    class PauseMenu {
        +restart_on_resume: bool
        +resume_button, menu_button, quit_button
        +open() / close()
        +fade_in(seconds, black_seconds)
    }
    class ToastFeed {
        +max_toasts: int = 9
        +lifetime: float = 30
        +push(text, kind)
    }
    class HungerBar {
        <<unnamed>>
        +food_plate, food_label
    }
    class ConstructionTooltip {
        +describe(site) static
        +describe_pile(pile) static
        +site_under_mouse(tree) static
        +pile_under_mouse(tree) static
    }
    class CameraControls {
        +move_speed, min_zoom, max_zoom
        +moves in real time, not game time
        +zoom_by(factor)
        +zoom_to_mouse(factor)
        +is_zoomed_out(): bool
    }
    class GiantPart {
        +signal lifted(index)
        +signal landed(index)
        +lift_time, hang_time, slam_time
        +settle_time, pause_time
        +lands_on(index): bool
        #_pose(index, t): Vector2
    }
    class GiantAudio {
        <<unnamed>>
        +camera: CameraControls
        +feet: Array[GiantPart]
        +crumble_points: Array[Node2D]
    }
    class YardGround {
        +preset, frequency, preview_seed
        +generate(world_seed, is_ground)
        +generate_round(world_seed, outline)
        +shade_at(world_pos): float
        +band_at(world_pos)  (unused)
    }
    class MenuMeepleSpawner {
        +front_layer: Node2D
        +min_delay, max_delay
    }
    class GiantCamera {
        +wide_position: Vector2
    }
    class GroundCamera {
        <<unnamed>>
        +world_edge: Polygon2D
    }
    class GroundLevel {
        <<unnamed>>
        +camera: Camera2D
    }
    class GiantStep {
        <<unnamed>>
        +step_height, sway
    }
    class GiantArmStep {
        <<unnamed>>
        +shift_distance, bob_height
        +starts_shifted: bool
    }
    CameraControls <|-- GiantCamera
    CameraControls <|-- GroundCamera
    GiantPart <|-- GiantStep
    GiantPart <|-- GiantArmStep
    UISounds ..> GameState : resets speed
    Music ..> UISounds : owns
    MainMenu ..> GameState : new_game
    HUD ..> GameState : toasts, hunger
    HUD ..> BuildMenu : opens
    GiantAudio ..> GiantPart : listens to feet
    SettingsButton ..> SettingsMenu : opens
    SettingsButton ..> UiArt : button art
    SettingsMenu ..> Settings : reads and saves
    SettingsMenu ..> UiArt : button art
    SettingsMenu ..> PixelStyle : drawn pieces
    SettingsMenu ..> SceneFader : return to main menu
    SettingsMenu ..> InputMode : default focus
    MainMenu ..> SettingsMenu : credits
    MainMenu ..> SceneFader : change_scene
    PauseMenu ..> SceneFader : change_scene
    HUD ..> SceneFader : is_busy
    MainMenu ..> InputMode : default focus
    PauseMenu ..> InputMode : default focus
```


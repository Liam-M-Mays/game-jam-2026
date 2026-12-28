# Art overhaul: what is replaced and what is not

Part of #173. The new art is in `ART/ART_Rework/` (#182). Update this page when a sprite is swapped.

## The new grid

The new art is drawn for a different cell, so the grid changed with it.

| | Old | New |
|---|---|---|
| Cell size, in art pixels | 7 x 5 | 8 x 5 |
| Lean | Left at the top | Right at the top |
| Side of a building you see | Left | Right |
| Cell picture | `Grid_outline.png` | `assets/Art/Environment/cell.png` |

The numbers are `CELL_STEP` and `ROW_LEAN` in `assets/Scripts/Env/grid.gd`.

## The ground

The ground has no picture. `assets/Shaders/yard_ground.gdshader` draws it from code, in two lands:

| Land | What grows there | Colours |
|---|---|---|
| Light | Small trees and rocks | `549036`, and `4c8431` for the shaded cells |
| Dark | Big trees and rocks | `3d6f43`, and `37653d` for the shaded cells |

- `3d6f43` is from the AAP-Splendor128 palette, which the new sprites use too. The others are in-between colours. The palette's bright green, `61a53f`, is the shaded side of the trees, so the grass is a little darker to keep them apart.
- Each cell is one land. Slow noise picks it, and on the giant the edge of its back is dark as well. The noise is read by cell, not by screen position, so the lands lean the way the cells do.
- The ground world is a rough circle of cells lying on the ground, so on the screen it is a slanted oval. It ends with its last cells, so its edge has their shape.
- Where the lands meet, a few pixels mix. This hides the cells' corners.
- To change it: the colours, `shaded_cells` and `edge_noise` are in `assets/Res/yard_ground.tres`. The size of the areas is `frequency` on the Yard node of each level.
- Water is not in yet (#17). A raised version of the ground is kept as an idea in #184.

## Replaced

| In the game | New file in `assets/Art/` | Construction stages |
|---|---|---|
| Small hut | `Buildings/hut.png` | Number for now |
| Barn, now 2 x 2 cells | `Buildings/barn.png` | Number for now |
| Silo | `Buildings/silo.png` | Number for now |
| Lumberjack | `Buildings/lumberjack.png`, the second of its 2 directions | Number for now |
| Miner | `Buildings/miner.png`, the first of its 2 directions | Number for now |
| Farm (wheat) | `Buildings/wheat.png` | None needed |
| Small tree, big tree | `Environment/trees.png`, `big_trees.png`, 4 looks each | None needed |
| Small rock, big rock | `Environment/rocks.png`, `big_rocks.png`, 4 looks each | None needed |
| Grid cell | `Environment/cell.png` | None needed |

The old files are in `ART/Replaced/`. The small tree and small rock sheets are 1 pixel wider here than in #182, so they split evenly into 4.

## Not replaced: old art, flipped

Each frame is mirrored in the file itself, so it leans the same way as the new grid. When new art arrives, replace the file.

| In the game | File in `assets/Art/` |
|---|---|
| Town Hall, 5 levels | `Buildings/Townhall_upgrades.png` |
| Wood pile | `Buildings/wood_pile_sheet.png` |
| Stone pile | `Buildings/stone_pile_sheet.png` |
| Windmill | `Buildings/Windmill_build.png` |
| Statue | `Buildings/erection_sheet.png` |
| Wild bush | `Environment/George_Bush.png` |
| Dirt path | `Environment/paths.png`, also 1 pixel longer between cells, as cells are 1 pixel wider |

Not flipped, because they do not stand on the grid's lean: meeples, the giant, dropped wood and stone, effects, the sky and the menus.

## Taken out

- **Stone hut:** it was never meant to be in the game. Its art is in `ART/Replaced/`.
- **The old house (`hut_build.tscn`) and `Starter_sprites.png`:** the game no longer used them.

## New art the game does not use yet

It stays in `ART/ART_Rework/` until its logic is agreed in an issue.

| Sprite in #182 | What it waits for |
|---|---|
| Longhouse, 2 directions | Deciding which home it is. Its sheet also has to be split evenly |
| L-shaped house, 4 directions | Turning buildings, and an L-shaped footprint |
| Berries, 9 stages | A second farm crop. This is a farm plot; the wild bush stays its own thing |
| Tavern, furnace, animal fence | Their rules |
| Second direction of the lumberjack and the miner | Turning buildings |

The white and grey roofs are most likely meant to be coloured by the game.

## Construction stages

No construction pictures are drawn until a building's design is final. Until then the building shows its finished picture faded, with the number of stages left to build on it. It counts down: a barn shows 5, 4, 3, 2, 1 and is then done.

- A building does this when `stages_undrawn` is on in its scene. The `frames` list still sets the number of stages and what each one costs.
- When the pictures are drawn: put them in the building's sheet, set `hframes`, and turn `stages_undrawn` off.

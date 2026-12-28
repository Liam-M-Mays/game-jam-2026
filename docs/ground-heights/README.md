# Ground with heights, biomes and water: a concept

**Pinned on 2026-12-28, not agreed and not in the game.** Claude (an AI agent) came up with the raised land while trying out ways to change the ground art for Liam. Liam liked it and asked to keep it for later. It lives only on the branch `feature/ground-heights-concept`.

![Two ways to show the cells](cell-styles.png)
![Zoomed out](zoomed-out.png)
![The river](river.gif)
![Lakes and ponds](lakes-and-ponds.gif)

## The idea

- Every grid cell has a **biome** (forest, meadow, dry grass, rocky, marsh) and may be **water**.
- Every biome has a **height**. Rocky land is high, marsh is low, water is lowest.
- Higher land shows a **front side** and a darker **right side**, the same two sides the new building art shows.
- Cells are visible, as faint lines or as slightly different tones.
- Rivers flow. Lakes and ponds have ripples that come and go in place.

There are no image files for the ground. A shader works out every pixel from the cell data and a short list of colours. The colours are from the AAP-Splendor128 palette, except the darker cell tones, which are in-between shades because the palette has none that close.

## How the code works

| File in `.lab/` | What it does |
|---|---|
| `deep.gd`, `deep.tscn` | Makes the biomes, river, lake and pond, lays out a test village and saves pictures |
| `deep.gdshader` | Draws the ground and water |
| `cells.*` | The version before it: biomes with no heights |
| `lab.*`, `river.gd` | The first round: ground textures and freely winding rivers |
| `pal.hex` | The AAP-Splendor128 colours |

**1. Biomes (`make_biomes`).** Two slow noises, "warm" and "wet", are read once per cell, and together they pick the biome. High and low land is read once per block of 7 x 6 cells, so cliffs run along the grid in long straight pieces.

**2. Water (`make_river`, `pool`).** A river is a list of cells. It only runs down the grid's lean or straight left, because those directions have straight sides. A lake is a few boxes of cells laid over each other. Cells far from the shore are marked deep.

**3. One small map (`upload`).** Biome and water go into an image with one pixel per grid cell. That is the only thing the shader reads, so changing a cell means changing one pixel.

**4. The shader, for each pixel:**
1. Find its cell: `x = floor((px + py + 5) / 8)`, `y = floor((py + 3) / 5)`. This is the 8 x 5 grid that leans right.
2. Look straight up, a pixel at a time. If higher land is close enough, this pixel is on its side. It is the front when the edge above is the bottom of a cell, else the right side.
3. Else, if the cell is water, draw water: streaks that move along the river, or ripples that stay in place.
4. Else draw the biome's colour, with a light rim on back edges and a few mixed pixels where two level biomes meet.

All movement comes from `frame_no`. In the game that would be the shader's `TIME`, in steps.

## See it yourself

Open the project in Godot, open `.lab/deep.tscn` from the file dialog and run it. It saves pictures to `user://lab/` and quits. It never touches your saved village.

## What is not solved

- Height is only drawn. Meeples walk over cliffs and water, and buildings can stand on a cliff edge.
- Rivers only run from top right to bottom left. The other diagonal goes against the lean and comes out jagged.
- Speed on a full map is not measured, and it was not tried on the giant.

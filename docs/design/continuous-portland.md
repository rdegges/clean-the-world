# One continuous Portland

**Status:** proposed, second version. The first version was a map of 768 m that stayed in memory. This one is a city of 50 km² that streams. This page is the plan. No code for it exists yet.

Portland becomes one large map that you cross without a loading screen, like the city of an open-world game. The river, the bridges, the street grid, the hills and the landmarks are where a local expects them.

## Scale

**The map has the true scale, 1 : 1. It is 6,144 m from west to east and 8,192 m from north to south.** That is 50 km² with the river. Players estimate the land of [GTA V at 50 km² and of GTA VI at 83 km²](https://waypost.gg/gta-6/map-size).

| | Today | First version of this plan | Now |
|---|---|---|---|
| Size | 132 × 206 m | 768 × 768 m | 6,144 × 8,192 m |
| Scale | about 1 : 9 along the river | 1 : 4.5 to 1 : 9 | 1 : 1 |
| Sprint across, west to east (6.7 m/s) | 20 s | 2 min | 15 min |
| Drive across, north to south (25 m/s) | | | 5.5 min |

The area runs from latitude 45.4795 to 45.5532 and from longitude −122.7220 to −122.6432. It holds the West Hills with Washington Park, the Pearl, Downtown and South Waterfront. East of the river are the Rose Quarter, the Central Eastside and Ladd's Addition. Every bridge from Fremont to Ross Island is on it.

Why this size:

- **Map data fits without distortion.** A shortened city needs streets that are bent and houses that are left out by hand. At 1 : 1, the real street plan is the level.
- **The robot fits.** HOD-7 is made for real street widths, doors and cars.
- **Numbers stay exact enough.** Godot recommends at most [4,096 m from the origin](https://docs.godotengine.org/en/stable/tutorials/physics/large_world_coordinates.html) for a first-person game in single precision. This game has a first-person view. With the origin in the middle, the map uses exactly that range. No custom engine build is necessary.

Mount Tabor, Laurelhurst Park, the St. Johns Bridge and the Sellwood Bridge lie outside. Chunks store positions relative to themselves, so the map can grow later. Beyond 4,096 m, the world must move its origin with the player.

## Where the geography comes from

**Decision: OpenStreetMap for streets, water, parks, rails and building outlines. USGS elevation for the ground.** Drawing 50 km² by hand is not practical.

On 30 December 2026, OpenStreetMap had this in the area:

| Data | Count |
|---|---|
| Buildings | 29,026 |
| Buildings with a number of floors | 19,494 |
| Buildings with a height | 11,215 |
| Street segments for cars | 6,134 |
| Parks | 65 |

A building without a height gets one from its type and its neighbors. The [USGS elevation data](https://www.usgs.gov/3d-elevation-program/about-3dep-products-services) is free of restrictions. Building outlines of the City of Portland are the fallback.

**Licence duties.** OpenStreetMap data is under the [ODbL](https://opendatacommons.org/licenses/odbl/1-0). The [guideline for games](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines) permits the credit in a menu or on a credits page. The pull request that adds the data also adds all of this:

- "Map data © OpenStreetMap contributors, Open Database License" on the title screen, and a new Credits page in the menu with the link to openstreetmap.org/copyright
- The same text in `README.md` and `THIRD_PARTY.md`
- The extract, our corrections to it and the scripts that process it, in this public repository. The data files are under the ODbL. The code, the models and the game stay under the MIT licence

This is our reading of the licence, not legal advice.

**What is not copied:** landmarks are generic stand-ins that we model. They have the type and the place of the real one, such as a brick square with steps, twin glass spires or an aerial tram. They have no real logos, signs or artwork, and shops have no real names.

## Streaming

A frame costs what is near the player, not what is in the city. No system may loop over the whole city.

### Baked chunks

The city is a grid of 48 × 64 chunks of 128 m. A script in `tools/` bakes each chunk before release: ground, streets, houses, props, trash and collision shapes. The game generates nothing while you play. It only reads chunks.

128 m is the compromise. The densest chunk stays small enough to load in pieces, and few chunks change when you cross a border.

Baked files do not go into git. CI bakes the chunks whose input changed, keeps the rest in a cache, and packs them for a release.

### Rings around the player

Distances are from the player to the nearest edge of a chunk. The gap between loading and unloading stops a chunk from flickering at a border.

| Ring | Load | Unload | Unit | What it holds |
|---|---|---|---|---|
| **Live** | 160 m | 224 m | about 11 chunks | Each piece of trash, physics, helper robots, animals, fine healing |
| **Near** | 384 m | 480 m | about 41 chunks | Full houses, street props, trees, large wrecks, heaps as one mesh |
| **Mid** | 1,280 m | 1,536 m | about 100 tiles of 256 m | Merged houses with simple fronts, coarse ground, tree groups as cards |
| **Far** | always in memory | never | 192 tiles of 512 m | House shapes, hills, river, bridges, landmarks as simple meshes |

### Detail levels

| | Live | Near | Mid | Far |
|---|---|---|---|---|
| Ground | 1 m grid | 2 m | 8 m | 32 m |
| Houses | Full, with ruin and rebuild | Full | One mesh and material for each tile | Boxes with a window pattern, about 3,000 triangles for each tile |
| Trash | Items | Heap mesh, and items of the two largest tiers | Heap mesh in three stages: full, half, gone | Color from the healing map |
| Trees | Full | Fewer leaves | Cards | Color of the ground |

Landmarks and bridges have their own far mesh, because they are how you find your way. Fog and rain cover the change from mid to far. The far city is the skyline, so the separate backdrop of today goes away.

### Loading without a hitch

1. A scheduler sorts chunks by distance and by the direction of travel.
2. One worker thread reads and prepares a chunk. Godot [recommends one loading thread](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html). At most four requests are open at a time, because Godot 4.8 can [freeze with many](https://github.com/godotengine/godot/issues/125989).
3. The main thread adds the chunk in small jobs: ground, collision, houses, then trash. A clock stops the work when the streaming time of the frame is used up.
4. The coarser level stays visible until the finer one is complete. A late chunk looks plain, but it is never a hole.
5. Removal uses the same queue and the same clock. Buffers come from pools.
6. All materials and their shader pipelines are loaded with the game, not with a chunk.

At 25 m/s, the player needs about 5 s for one chunk. In that time, about seven chunks enter the near ring and four enter the live ring. This gives a limit of 40 ms of main-thread time for each chunk and ring, spread over many frames.

If the collision of a chunk is not ready, a vehicle slows down before the border. This must not occur on the benchmark route.

### Trash

The waterfront of today has about 23,000 items on 0.03 km². The same density everywhere would be about 42 million items, which nobody can clean. So trash comes in two forms:

- **Cleanup sites:** heaps and wrecks at squares, parks, crossings and landmarks. A chunk with a site has at most 2,000 items. A district has about 5,000, as many as today.
- **Street litter:** 200 to 400 items in other chunks, and wrecks that block a street or a bridge.

You restore a district when you clear 90 % of its sites. Then the healing runs through all of its streets and takes the litter with it. About 24 districts make about five times the cleaning of today.

About 11 live chunks hold at most 22,000 items, which is what the game handles today.

### What happens to unloaded places

Nothing ticks there. The game keeps a small record for each touched chunk, and works out the rest when you return.

| | While unloaded | When it loads again |
|---|---|---|
| **Broken trash** | One bit for each item of the chunk, about 250 bytes at most | The items are left out |
| **Falling trash** | Settles before the chunk unloads | Lies where it settled |
| **Loose scrap** | Packed into bundles, as today when you leave a city | The bundles lie there |
| **Healing** | One value for each 16 m cell of the whole city, 196,608 cells, always in memory | The fine map of 2 m cells is rebuilt from it. Growth is calculated from the time that passed |
| **Helper robots and cranes** | A rate for each district: items for each minute, with the Watts they earn | The same number of items is gone, always in the same order |
| **District progress** | A counter for each district, never a sum over items | |

The fine healing map covers 512 m around the player and moves along. The far city reads the coarse map, so a restored district is green from the hills.

## Getting around

On foot, 50 km² is too large. Four ways of travel come in this order:

1. **On foot:** 4.3 m/s, and 6.7 m/s in a sprint. This stays right for one district.
2. **The hauler:** an electric salvage truck that you repair in the first district. It drives at up to 25 m/s and carries several loads. It rolls over small trash, but heaps and wrecks stop it. So a street that you clear is a road that you gain.
3. **Relay Pads:** fast travel between restored districts, as today.
4. **City transit, later:** the light rail returns when the districts along it are restored. The aerial tram and a river boat follow.

**Field depots.** Today, the base is the only place to unload. At this scale, that would be a drive after every few minutes of work. Each district gets one depot that pays the same for scrap and charges the battery. Machines, blocks, Chips and upgrades stay at the base, so it is still worth the trip.

The city map gets zoom levels and a marker that you can set. The compass shows districts within 1 km, and the marker.

## Old saves

**Every old save loads.** The bigger base that is under construction moves to its new place with everything in it.

The five districts of today are real places that lie 1.4 km apart, from Salmon Street Springs to the Steel Bridge. Today they share 206 m. At true scale their trash cannot stay where it is, so the pieces cannot keep their numbers. The save is converted once:

| Kept exactly | Converted |
|---|---|
| Watts, Cores, Chips, OS, upgrades, machines, stored blocks | A district that is partly clean keeps its share: 60 % clean stays 60 % clean, from the middle outward |
| Restored districts, memories, species, opened time capsules, open shifts | Loose scrap is paid out at its value |
| The way to the next city | HOD-7 starts at the base |

- The five districts keep their names and their order. All new districts start buried.
- Later shifts and the next city need the same five districts as today. Nobody loses a shift that is open.
- The old file is kept as a backup before the conversion.
- If a later version changes the trash of a chunk, the same rule by share applies to that chunk alone.
- CI loads saves of v0.43: a new game, one that is half done, a restored city, and a later shift.

## Performance target

The bar is the Steam Machine: 6 cores of Zen 4, a GPU with 28 compute units, [8 GB of video memory and 16 GB of memory](https://www.digitalfoundry.net/reviews/steam-machine-beautiful-hardware-console-performance-at-a-price).

**1920 × 1080, Ultra, native resolution, one player, 60 frames per second on the whole benchmark route:**

| Number | Limit |
|---|---|
| Frame time, 99th percentile | 16.67 ms |
| Frames above 16.67 ms | 2 for each minute at most |
| Longest frame, with streaming | 25 ms |
| GPU time, 99th percentile | 14 ms |
| Main thread, 99th percentile | 12 ms |
| Streaming on the main thread | 2 ms (99th percentile), 4 ms at most |
| Video memory | 5.5 GB |
| Memory of the game | 4 GB |
| Growth of memory in 10 minutes on a loop | 100 MB |
| Live chunks that are not ready within 64 m of the player | 0 |
| Start of a saved game | 10 s |
| Fast travel | 3 s |
| Installed size | 2.5 GB |

These are targets, not results. The repository has no recorded Steam Machine result for the game of today, so the first step is to measure it.

### How it is measured

**The route.** `./benchmark route` replays a recorded path, always the same, with a fixed seed and a prepared save. The path follows a clock and not an autopilot, so two builds draw the same views.

| Part | Length | What it tests |
|---|---|---|
| Walk along the waterfront | 60 s | Normal play |
| Break a large heap | 30 s | Physics and effects |
| Drive over the Burnside Bridge, through Downtown and back, at 25 m/s | 120 s | Streaming at full speed |
| Turn around and drive back at once | 20 s | Loading in the wrong direction |
| Four jumps by fast travel | 30 s | Loading from nothing |
| Look over the city from a height | 20 s | Far city |
| The drive again, five times | 10 min | Growth of memory |

**The tool.** A new `tools/bench-steam-machine` does these steps over SSH:

1. It builds the package with `tools/steam-machine` and copies it to a folder of its own. It does not touch the installed game or its saves.
2. It starts the route in Game Mode with the frame limit off. It records the SteamOS build, driver, clock speeds and power mode.
3. It runs the route three times with a warm cache, after one run with a cold cache.
4. It copies the results back, deletes the folder and writes a table.

**What each pull request records.** The table goes into the pull request, and the numbers go to `bench/results/<commit>.json`:

- Frame time: median, 99th and 99.9th percentile, longest frame, frames above the limit
- GPU, main-thread and streaming time: 99th percentile and maximum
- Draw calls and triangles: maximum
- Memory from `/proc`, video memory from Godot and from the AMD driver: maximum
- Chunks loaded, chunks late, megabytes read
- Start time, fast travel time, package size

The table shows the worst of the three warm runs beside the last merged result. A pull request that touches the world does not go in if it misses a limit. If the 99th percentile gets more than 5 % worse, the text must give the reason.

CI has no such GPU. It checks what does not depend on one: items, triangles and bytes for each chunk against their limits, and a headless drive that counts late chunks. Numbers from another computer are marked as such and do not count.

Split screen has no target yet, as today.

## Phases

### Phase 1: a streamed slice that you can play

**1,536 × 1,792 m, 168 chunks:** the waterfront from the Steel Bridge to the Hawthorne Bridge. Downtown is in it up to the brick square, and the Eastside along the river. It has four bridges and seven districts: the five of today, Downtown and the Central Eastside. The far city around it is complete, so the skyline is right from the start.

It comes in this order, each as its own pull request:

1. **The benchmark route and its tool,** with a result for the game of today
2. **A streaming test with gray boxes** at the full number of houses and items. **This is the gate:** it must meet the frame and streaming limits on the Steam Machine before anybody builds art for it
3. **Map data,** the bake script, credits and attribution
4. **Ground, river, streets and bridges,** streamed
5. **Houses and the far city**
6. **Trash, healing and saves** for each chunk, with the conversion of old saves
7. **The hauler, field depots** and the larger city map
8. **Landmarks and districts:** names, memories, time capsules and camera flights

The game of today stays playable on `main` until step 8. The new city is behind a developer switch until then.

### After that

| Phase | Content |
|---|---|
| **2. The central city** | The Pearl, Rose Quarter, South Waterfront and Ladd's Addition. All bridges. Cranes. Light rail |
| **3. The whole map** | West Hills, Washington Park and the remaining neighborhoods, up to 50 km². Aerial tram and boat |
| **4. The next city** | The same tools with another extract |

## What happens to #93

[#93](https://github.com/rdegges/clean-the-world/pull/93) let a city be larger than 256 m. It is closed, because its base does not fit:

- It samples the whole city when it loads and keeps every tile in memory. At this size, that is 50 million cells.
- Its save format numbers the trash of one core and then of whole districts. Here, every chunk has its own record.

Some of its parts return, one chunk at a time: ground tiles, physics height maps, pile tops that meet at the seams, trash groups in sectors, and the way home. The unfinished map of 768 m is not published. Some of its landmark and bridge models can be used again after a change of size.

## Risks

- **Adding chunks may be too slow in GDScript.** The gray-box test shows it early. The fallback is a small native extension for the loader and the trash.
- **Real data has gaps.** Heights are missing and bridges overlap. A list of corrections in the repository repairs them, and the far city gets a look from above for each release.
- **Large can mean empty.** Sites, blocked streets and landmarks must give a reason to stop every 100 to 200 m. The slice is the test for this.
- **Checking takes longer.** The bake must reuse unchanged chunks, or CI becomes too slow.

## Open decisions

| # | Question | Proposal |
|---|---|---|
| 1 | Is true scale with 50 km² right, or must Mount Tabor and St. Johns be in from the start? | 50 km². Growing later is possible |
| 2 | Is it acceptable that a partly clean district keeps its share and not its exact pieces? | Yes. The alternative is a small copy of the old waterfront inside a city of true scale |
| 3 | Trash at sites with light litter between them, or dense everywhere? | Sites |
| 4 | A truck to drive, and a depot in each district? Today, the base is the only place to unload | Both. The scale needs them |
| 5 | May the benchmark tool copy test builds to the Steam Machine and run them? | Yes, in a folder of its own. Without it, no result counts |
| 6 | May two players in split screen go anywhere? That can double the streaming | They stay within 300 m of each other |
| 7 | Is OpenStreetMap with its attribution on the title screen acceptable? | Yes |

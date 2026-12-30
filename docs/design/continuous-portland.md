# One continuous Portland

**Status:** proposed. This page is the plan. The code follows in separate pull requests.

Each city becomes one large map that you can cross on foot without a loading screen, like the city of an open-world game. It is loosely true to the real place: the river, the bridges, the street grid, the hills and the landmarks are where a local expects them. Portland is the first.

## Today

Portland is a strip of the west bank, 132 × 206 m, in a world square of 256 m. It has five districts. The east bank, the towers and Mount Hood are scenery behind an invisible wall.

The number 256 is fixed in the terrain, the healing map, five shaders and the city map. The cost of some parts grows with the whole city and not with what is near the player.

## The map

The world square grows to 768 m, nine times the area. HOD-7 crosses it in two to three minutes.

```
                 Fremont Bridge
   The Pearl         \  \        Albina
                Broadway Bridge
 West       Old Town  |  |  Rose Quarter
 Hills   ------- Steel Bridge -------
         ------ Burnside Bridge -----
          Downtown  [base]   Central Eastside
         ----- Morrison Bridge ------
         ----- Hawthorne Bridge -----
                      |  |       Ladd's Addition
              Marquam Bridge
              Tilikum Crossing
           South Waterfront \  \   (OMSI side)
                 Ross Island Bridge
```

- **The river divides the city.** The Willamette runs from south to north through the whole map, with the bend at the Fremont Bridge.
- **Bridges are the only way across.** You can walk over them. Trash on a bridge blocks it until you clear a way.
- **Seven new districts** join the five of today: Downtown, the Pearl, the West Hills, South Waterfront, the Rose Quarter, the Central Eastside and Ladd's Addition.
- **Each district has its own street plan.** Downtown has short square blocks, the Eastside has long blocks with warehouses, and Ladd's Addition has its diagonal cross with a rose garden in the middle.

### Scale

A map at full scale would be several kilometres of streets that all need trash to clean. Open-world games shorten distances and keep the order of places. This map does the same: about 1 : 4.5 outside the waterfront, and about 1 : 9 along it, where today's map already has that scale. Houses, streets and bridges keep roughly their real size, so there are fewer blocks, not smaller ones.

`cities/portland_geo.gd` turns metres east and north of the real river into map metres, with a table of fixed points: Fremont, Broadway, Steel, Burnside, Morrison, Hawthorne, Marquam, Tilikum and Ross Island Bridge. A landmark is placed by its real position. A smoke test makes sure that the order and the side of the river are right.

## Where the geography comes from

**Decision: the map is drawn by hand from published coordinates of about 30 places. It uses no OpenStreetMap data.**

| Source | For | Against |
|---|---|---|
| Hand-drawn, with coordinates as anchors | No licence duties. Fits a map that is shortened anyway. Same rule as all other assets: made by code in this repository | Side streets are only typical, not exact |
| OpenStreetMap | Exact streets and outlines | The extract stays under the ODbL and needs attribution in the game and the README. Most of the detail is lost at 1 : 4.5 |
| US Census TIGER, USGS | Public domain | Large files and a build step, for detail that we would drop |

If a later city needs real outlines, TIGER and USGS come first. If OpenStreetMap is used after all, the credits screen and the README must name it before the data ships.

**Landmarks are stand-ins.** They have the type and the place of the real one, such as a brick square with steps, twin glass spires, or an aerial tram. They have no copied logos, signs or artwork.

## How it runs at 1080p60

The target stays the one in [STEAM_MACHINE.md](../STEAM_MACHINE.md): 1920 × 1080, Ultra, one player. The rule for every part is that **the cost of a frame depends on what is near, not on the size of the city.**

| Part | Today | On the large map |
|---|---|---|
| Terrain | One mesh | Tiles of 128 m. A tile far away uses a mesh with fewer triangles |
| Houses | One node for each | Unchanged up to about 150 m. Beyond that, one simple mesh for each tile |
| Street props | Cells of 48 m | The same cells, and a visibility range |
| Trash | Every group is tested against the camera | Groups lie in sectors of 64 m. A sector that is far away is switched off with one test |
| Pile heights | One texture, uploaded as a whole after each hit | One layer for each tile. Only a tile that changed is uploaded |
| Physics ground | One height field | One for each tile |
| Healing | 128 × 128 cells, 512 in each frame | 384 × 384 cells. The cells near the player come first |
| Shadows, fog, weather | Follow the camera | Unchanged |

**Everything stays in memory in the first step.** Items are plain arrays, and 40,000 of them take a few megabytes. Loading and dropping tiles would make physics, helper robots and saves much more complex, and at this size it brings nothing. It becomes necessary above about 1.5 km, so the tiles are the unit for it from the start.

**Measuring:** `tools/benchmark` gets scenes on a bridge, Downtown and in the air. Each change is compared with `main` on the same computer. The target itself needs a run on a Steam Machine.

## What happens to what exists

**The waterfront stays where it is.** The five districts, the base and everything between them keep their coordinates. The city grows around them. The base stays the only place to unload, and the larger base that is in progress moves along, because it is placed from `CityDef.base`.

**Old saves load without a loss.** A save marks broken trash by its number, and the numbers come from the order in which a random generator places the items. So:

1. The waterfront is built and filled first, exactly as today. Its items keep their numbers. A test compares a digest with v0.43.
2. The rest of the city is built after that. Each new district has its own random generator and its own entry in the save (`blocks`). Another district can therefore be added later without a change to any other.
3. A save without that entry starts the new districts buried and leaves the rest as it was.

**A restored Portland stays restored.** Later shifts, and the way to Los Angeles, need the same districts as today: the five of the waterfront, or three of them. The new districts are extra ground with their own Cores, memories and time capsules. Nobody loses a shift that is already open.

**The city average changes.** Sky and skyline follow the healing of the whole city, and that is now a larger city. For a player who restored the waterfront, `heal` is therefore lower than before. Two rules keep the reward: the air follows the place where the player stands, as it does in part today, and income from living land counts the waterfront as before and the new districts on top.

## Steps

| Step | What you can do after it |
|---|---|
| **1. The city opens** | Walk from the waterfront over the bridges, Downtown and up the West Hills. Seven new districts to clean. City map and compass for the larger city |
| **2. Life between the districts** | Cranes to find in the new districts. Landmarks that you can enter or climb. Trams and boats that move when a district is restored. A second place to unload may be needed, which is a decision of its own |
| **3. The edges** | Mount Tabor, Laurelhurst Park, St. Johns Bridge, Sellwood. Above 1.5 km, tiles load and drop as you move |
| **4. The next city** | Los Angeles or San Francisco with the same tools: a table of fixed points, a river or a coast, street plans and landmarks |

Step 1 comes as two pull requests. The first lets a city be larger than 256 m and changes nothing that you can see. The second builds the larger Portland.

## Risks

- **Walking is long.** Relay Pads help, but only after a district is restored. If step 1 shows that hauling from the West Hills is a chore, step 2 needs a second place to unload.
- **Loading takes longer.** The aim is at most 1.5 times today's time.
- **The balance shifts.** More districts give more Cores and Watts. The numbers of the waterfront do not change, and the new districts lie further out and hold tougher trash.

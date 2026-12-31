# One continuous Portland

**Status:** design plan. The restoration projects below are proposed additions to the playable city.

Portland becomes one large map that you cross without a loading screen, like the city of an open-world game. The river, the bridges, the street grid, the hills and the landmarks are where a local expects them. Trash lies almost everywhere, and every neighborhood still looks like itself.

## Scale

**The map has the true scale, 1 : 1. It is 14,848 m from west to east and 12,800 m from north to south.** That is 190 km² with the river and the hills. Players estimate the whole map of [GTA VI at 175 km²](https://gta-6-map.com/guides/map-size), and the land of [GTA V at 50 km²](https://waypost.gg/gta-6/map-size).

| | Today | Second version of this plan | Now |
|---|---|---|---|
| Size | 132 × 206 m | 6,144 × 8,192 m | 14,848 × 12,800 m |
| Area | 0.03 km² | 50 km² | 190 km² |
| Chunks of 128 m | | 3,072 | 11,600 |
| Buildings in the map data | | 29,026 | 146,946 |

The area runs from latitude 45.479 to 45.594 and from longitude −122.775 to −122.585. **St. Johns with its bridge and Mount Tabor are in it from the start.** So are Forest Park, the West Hills, Swan Island, Laurelhurst and the center. Sellwood lies just outside in the south.

At 1 : 1, the real street plan is the level. A shortened city needs streets that are bent and houses that are left out by hand. HOD-7 is also made for real street widths, doors and cars.

**What the larger area costs:**

| | Effect |
|---|---|
| **Frame time** | Almost none. The rings around the player hold as much as before. Only the far city grows, from 192 to 725 tiles |
| **Exact positions** | New work. The corners are 7.4 km from the middle. Godot recommends at most [4,096 m from the origin](https://docs.godotengine.org/en/stable/tutorials/physics/large_world_coordinates.html) for a first-person game. So the origin moves with the player |
| **Installed size** | About 3.5 GB by a rough estimate, and the limit goes from 2.5 to 5 GB |
| **Bake time** | Almost four times as many chunks. CI bakes only those that changed, and the whole city runs apart from pull requests |
| **Handmade content** | The largest cost. Data and rules make streets, houses and trash. Landmarks, stories and camera flights need hands |

**Moving origin.** When the player is more than 2 km from the origin, the whole loaded world moves back by whole chunks in one frame. Saves and chunks store places relative to a fixed point, so nothing in them changes. Shaders that read the healing map get the offset.

## Where the geography comes from

**Decision: OpenStreetMap for streets, water, parks, rails and building outlines. USGS elevation for the ground.** Drawing 190 km² by hand is not practical.

On 30 December 2026, OpenStreetMap had this in the area:

| Data | Count |
|---|---|
| Buildings | 146,946 |
| Buildings with a number of floors | 117,998 |
| Buildings with a height | 86,873 |
| Street segments for cars | 14,849 |
| Parks | 147 |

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

The city is a grid of 116 × 100 chunks of 128 m. A script in `tools/` bakes each chunk before release: ground, streets, houses, props, trash and collision shapes. The game generates nothing while you play. It only reads chunks.

128 m is the compromise. The densest chunk stays small enough to load in pieces, and few chunks change when you cross a border.

Baked files do not go into git. CI bakes the chunks whose input changed, keeps the rest in a cache, and packs them for a release.

### Rings around the player

Distances are from the player to the nearest edge of a chunk. The gap between loading and unloading stops a chunk from flickering at a border.

| Ring | Load | Unload | Unit | What it holds |
|---|---|---|---|---|
| **Live** | 160 m | 224 m | about 11 chunks | The data of each piece of trash, physics, helper robots, animals, fine healing |
| **Near** | 384 m | 480 m | about 41 chunks | Full houses, street props, trees, large wrecks, trash as a carpet |
| **Mid** | 1,280 m | 1,536 m | about 100 tiles of 256 m | Merged houses with simple fronts, coarse ground, tree groups as cards |
| **Far** | always in memory | never | 725 tiles of 512 m | House shapes, hills, river, bridges, landmarks as simple meshes |

Inside the live ring, trash is drawn piece by piece only up to 96 m. See [Trash](#trash).

### Detail levels

| | Live | Near | Mid | Far |
|---|---|---|---|---|
| Ground | 1 m grid | 2 m | 8 m | 32 m |
| Houses | Full, with ruin and rebuild | Full | One mesh and material for each tile | Boxes with a window pattern, about 3,000 triangles for each tile |
| Trash | Items up to 96 m, then carpet | Carpet, and items of the two largest tiers | Coarse carpet | Color and roughness of the ground |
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

**Trash is dense in most places, but not everywhere the same.** Today's waterfront has 0.85 items on each square meter. Four classes set the amount on open ground, which means not under houses:

| Class | Items per m² | Where |
|---|---|---|
| **Heavy** | 0.85, as today | Waterfront, Downtown, squares, freeways, rail yards, the ends of bridges |
| **Dense** | 0.50 | Most streets, yards and parking lots |
| **Medium** | 0.25 | Quiet residential streets, parks, the slopes of Mount Tabor |
| **Light** | 0.05 | Forest Park, the steep West Hills, the river banks |

A typical chunk has about 5,000 items, and none has more than 14,000. The whole city has about 50 million. This is an estimate, and the first bake gives the number.

**Trash patches make this possible.** Nobody can place or store 50 million single items. A patch is a square of 32 m with a baked pile. Each neighborhood has its own set of about 40 patches, about 1,000 in all.

- A chunk names 16 patches with their rotation, and which items do not fit because of a house or a tree. That is about 1 KB. The heaps at landmarks are placed by hand. Each piece has a [permanent name](#permanent-names).
- Items are sorted by place in the bake. So loading copies whole blocks and does no work for each item.
- Up to 96 m, each piece is drawn and can be hit. Beyond that, the patch is one simple mesh, the carpet. All copies of a patch share it.
- A carpet has 16 fields of 8 m. A field sinks away when its trash is gone, so the street that you cleared is also clear from far away.

**What cleans a district.** With 50 million items, "clear 90 % of everything" can never be done. Each of about 36 districts has four to six **hearts**: a square, a main crossing, a park, the foot of a landmark. Together they hold 3,000 items near the base and up to 12,000 far away. When the hearts are 90 % clean, the district is **cleaned**. The healing runs through all of its streets and takes the rest of its trash along. All other trash still pays, and it opens streets for trucks. What opens the next city is an [open question](#decisions).

### Every neighborhood keeps its look

The trash must not turn the city into one brown carpet. Four rules protect the look:

- **Roofs, upper floors and landmarks stay free.** Heaps beside houses stay below the second floor. From each main street, at least one landmark is in view.
- **The place shows through:** its houses, trees, street plan and ground come from the real map.
- **The trash belongs to the place.** Each set of patches has its own things, its own heap shapes and one leading color.
- **The amount changes along the way.** Narrow streets, open squares and clear views follow each other every 100 to 200 m.

| Neighborhood | The place | Its trash |
|---|---|---|
| Waterfront and Old Town | Promenade, cherry trees, brick fronts | Today's mix, and sunken boats at the wall |
| Downtown | Towers, short blocks, brick square | Office furniture, glass and scaffolds, in canyons between towers |
| The Pearl | Warehouses, small parks | Crates, shop fittings, copper pipes |
| Northwest industrial, Swan Island | Tanks, docks, ship cradles | Containers, pipes, ship plates |
| Albina and the rail yards | Rails, silos | Freight cars, rails, cable drums |
| Central Eastside | Low halls, viaducts | Pallets, drums, machines |
| Ladd's Addition, Laurelhurst | Diagonal streets, old trees, porches | Furniture, bicycles, garden things |
| Mount Tabor | Volcano, reservoirs, firs | Fallen trees, and reservoirs full of plastic |
| West Hills, Forest Park | Steep roads, forest | Little: cars off the road, landslides |
| South Waterfront | Glass towers, tram | Facade parts, building machines |
| St. Johns | Small main street, a tall green bridge with pointed towers | Cables, river barges, fishing gear |

### What happens to unloaded places

Nothing ticks there. The game keeps a small record for each touched place, and works out the rest when you return.

| | While unloaded | When it loads again |
|---|---|---|
| **Broken trash** | One bit for each item of a touched cell of 32 m, about 120 bytes at most. A clean cell is one flag | The items are left out |
| **Falling trash** | Settles before the chunk unloads | Lies where it settled |
| **Loose scrap** | Packed into bundles, as today when you leave a city | The bundles lie there |
| **Healing** | One value for each 16 m cell of the whole city, 742,400 cells, always in memory | The fine map of 2 m cells is rebuilt from it. Growth is calculated from the time that passed |
| **Helper robots and cranes** | A rate for each place: items for each minute | The same number of items is gone, always in the same order |
| **Trucks on their own** | A position on a route, calculated from the clock | The truck stands or drives where the clock says |
| **District progress** | A counter for each district, never a sum over items | |

The fine healing map covers 512 m around the player and moves along. The far city reads the coarse map, so a cleaned district is green from Mount Tabor.

## Restoring a district

**Cleaned** earns the Core payout and Relay Pad as soon as the hearts reach 90 %. **Restored** means the district is also finished with its major repairs. It earns the district gift. Show both on the map, for example “Cleaned · 2 of 3 repairs”. If the last repair comes first, award the gift when the hearts catch up. Keep existing travel and shift unlocks tied to cleanup. A player can keep cleaning for hours without building anything.

Give each district three to five projects, including one landmark you can recognize from a distance. Choose them for the neighborhood. The first test is a single school roof. Leave the full district goal off the map until all its projects are playable.

### A school roof

1. **Find the school.** Clear the entrance to uncover the work site. The bare brackets on the roof hint at what belongs there. You can start now, even if the rest of the district is buried.
2. **Pick a load.** The site and its map marker show what's missing. Try 10 glass blocks, 5 metal ingots and 3 crates of parts. Track the job and the survey pulse picks out useful piles. A heap of broken windows is suddenly worth a detour.
3. **Bring it home.** The Glass Furnace, Foundry and Disassembler already make everything on the list. Burn a block for Watts or set it aside for the roof. Deliver what you have in small loads. Later, helpers load the truck and Autopilot brings the order out on its return trip from the base.
4. **Switch it on.** HOD-7 starts the work at the school. Little robots climb the wall, panels unfold into place, a relay clicks and the classroom lights come on. The roof earns Watts in daylight. From the street after dark you can still see which school you fixed.

### What belongs where

| Project | What you bring from the base | What changes |
|---|---|---|
| Downtown school solar array | Glass blocks, metal ingots, crates of parts | Lit classrooms and daytime Watts |
| Community garden in a residential street | Compost bricks, polymer bales | Planted beds speed up nearby regrowth |
| Waterfront water treatment plant | Metal ingots, polymer bales, crates of parts | Pumps clear an inlet and fish return |
| Charging station on a long truck route | Metal ingots, crates of parts | HOD-7 can recharge beside the road |
| Downtown streetlights | Glass blocks, crates of parts | A whole walking route lights up at dusk |
| Mount Tabor greenhouse | Glass blocks, metal ingots, compost bricks | New plants spread into the park and attract wildlife |
| St. Johns drawbridge | Metal ingots, crates of parts | The span comes down and trucks gain a shortcut |
| Central Eastside recycling facility | Metal ingots, polymer bales | Faster local collection for trucks heading to the central base |
| Wind turbine by the river | Metal ingots, crates of parts | Turning blades generate Watts even at night |
| Downtown electric tram | Metal ingots, crates of parts, glass blocks | A tram runs between stops and you can ride it |

Let a few repairs work together. A solar roof can power the waterfront pumps. Fish gather in the clear water, then a heron comes to feed. Show the cable and the dark pump light before the connection is made. Keep chains local and short so the player can see the cause and the effect.

### Keeping repairs fun

- Use two or three existing machine outputs per job. Match the first jobs to machines the player can afford. No intermediate recipes, upkeep or recurring repairs.
- Check the worst case where every usable block was burned and cleanup swept away the last pile. Let the base reclaim missing supplies from swept trash on demand, even after the district is clean. Make this a fallback for outstanding repairs only, with no resale for Watts.
- Count each delivery once, including in split screen. Only the player starts the final repair. Unloaded sites keep their appearance and benefits from the saved state. Compute power from elapsed daylight or running time without simulating each building.

## The base

**There is one base, in the middle of the city. All machines and all processing are there. There are no depots in the districts.**

**It stands in Waterfront Park, just south of the Burnside Bridge.** That is 1.8 km from the exact middle of the map. Reasons:

- **The roads meet there.** The river divides the city, so the best place is beside the bridges. Steel, Burnside, Morrison and Hawthorne Bridge are all within 1 km. The exact middle of the map is a hillside of houses and rails at the Fremont Bridge.
- **It is open ground** in the real city, between the river and a wide street. The base and its trucks have room.
- **It is the place of today.** The opening, the lessons and the first district stay where they are.

| From the base to | Straight line | By truck, about |
|---|---|---|
| Steel Bridge | 0.7 km | 40 s |
| Laurelhurst Park | 3.5 km | 3 min |
| Mount Tabor | 5.9 km | 5 min |
| St. Johns | 10.2 km | 9 min |

The times count on cleared streets at 25 m/s, and on a way that is 1.3 times the straight line.

**The larger base of [#94](https://github.com/rdegges/clean-the-world/pull/94) is this base.** It needs no change for this plan. Its concrete of 19.2 × 19.2 m is placed from `CityDef.base` and moves as one piece. This plan adds a truck bay beside it, on the street side, next to the Drop-off machine. A truck tips its load into the same machine, so the conveyor, the lanes and the presses work as they do now.

## Hauling and getting around

On foot, HOD-7 walks at 4.3 m/s and sprints at 6.7 m/s. That is right for one neighborhood, and too slow for a city.

### The truck loop

1. **Fill.** You break trash as today. When your hopper is full, you empty it into the truck beside you. Helper robots do the same. A truck holds about 20 hoppers.
2. **Drive.** You take the truck to the base. It drives at up to 25 m/s on a clear street, and at about 8 m/s through small trash, which it pushes aside. Heaps and wrecks stop it.
3. **Tip.** At the bay, the load goes into the Drop-off machine and through the conveyor.
4. **Return** with an empty truck and new upgrades.

**So a street that you clear is a road that you gain.** The main streets have a lane with only small trash, so you can always reach each neighborhood. The short way is often blocked.

The truck also charges the battery, because the base can be far away. If HOD-7 runs flat, the winch pulls it to the truck, or to the base if that is nearer.

### From driver to dispatcher

A new branch of the upgrade web, **Fleet**, turns the work of your hands into work that runs by itself:

| Step | What it brings |
|---|---|
| **Salvage truck** | You find a wreck near the base and repair it. You drive it yourself |
| **Bed, motor, plow** | More load, more speed, and a plow that breaks larger trash |
| **Autopilot** | The truck learns one route. You set a **pickup** in a cleared street, and it drives between there and the base |
| **Dispatcher** | More trucks, each with a route that you draw on the city map |
| **Loader** | Helper robots, and later cranes, fill a waiting truck by themselves |

- A pickup is only a marker on the street. It holds the scrap that waits, and it processes and pays nothing.
- An automatic truck needs a cleared street all the way. This is the reason to open routes to St. Johns or Mount Tabor.
- Watts come when the truck tips its load at the base, not when it is filled.
- Near a player, a truck really drives. Elsewhere, only the clock counts: length of the route, speed and load.

Watts, prices and sizes of loads need play tests. The numbers here are a first guess.

### Fast travel

**Relay Pads move HOD-7, and not the scrap of the city.** A cleaned district has a pad, as today.

- A pad charges and leads to the other pads and to the base.
- **A pad no longer unloads.** Today it does, and that would be a depot in every district. The text of the upgrade changes with it.
- You keep what is in your hopper when you travel. That is one load of 20 in a truck, so trucks stay the way to move a lot.
- A truck cannot use a pad. It stays where you parked it. With Autopilot, you can call it to you.

So the usual trip is: drive out, fill the truck, send it home, and travel to the next place by pad.

Light rail, the aerial tram and a boat come later as rides with a view. The city map gets zoom levels, truck routes and a marker that you can set. The compass shows districts within 1 km, and the marker.

### Split screen

Two players stay within 300 m of each other, so their rings overlap. At 250 m, both see a warning, and at 300 m, neither can go farther out. A second seat in the truck and fast travel take both along.

## Progression

A bigger map needs a stronger player, or it is only more of the same work. **The rule: every few hours, you clean in a new way. What was hard before is then easy.** All numbers in this part are a first guess, for play tests to change.

### What is missing today

Today's upgrades are 72, with 399 ranks and a total price of 5.3 million Watts. They raise the damage of plain punches from 1.7 to about 165 for each second, which is about 100 times. By our estimate, that is enough damage for most of the city.

So the city does not need much harder punches. It needs **reach**: more ground at once, more hands, and more scrap on the road. Most new upgrades go there.

### Five stages

A stage is not a menu. It is the time in which one new way of cleaning takes over.

| Stage | HOD-7 | Robots | Trucks | Base |
|---|---|---|---|---|
| **1. Hands** | Fists, Ground Slam, dash | Single helpers | Your first truck, by hand | OS 1 and 2, first machines |
| **2. Truck** | Kinetic Wave, Magnet Cannon, **Sweeper** | A full team around you, up to 24 | Larger bed, motor, plow | OS 3 and 4, all machines of today |
| **3. Crew** | **Breaching Charge** | **Crews** that work at a place without you, and **cranes** | **Autopilot** on one route | OS 5, faster machines |
| **4. Fleet** | **Resonator** | **Heavy robots** for large wrecks | **Dispatcher:** up to 4 trucks, and garbage trucks that collect along cleared streets | OS 6 and 7, a second truck bay |
| **5. City works** | Every tool with a second form | Up to 12 crews, sent from the city map | **Convoys** of up to 12 trucks, and a barge on the river | OS 8, the base runs by itself |

The new tools:

- **Sweeper:** hold a button and walk. It takes all small trash in an arc of 5 m, without single punches.
- **Breaching Charge:** you place it on something huge, step back and set it off. The right place matters, as with weak points.
- **Resonator:** a slow, heavy pulse that breaks everything up to a car within 25 m. It needs 90 s to charge again.

### Larger things to break

The toughness of a thing is the same in the whole city. A trash can in St. Johns breaks like one at the base. Far districts are harder because they have **larger things**, and fewer small ones. Three new tiers come after the six of today:

| Tier | Toughness | Example | Broken by |
|---|---|---|---|
| 6, today's largest | 900 | Bus, fallen viaduct | Fists |
| 7 | 3,200 | Rail car, silo | Late fists, Breaching Charge |
| 8 | 11,000 | Barge, piece of a tower | Breaching Charge, or a crane that you steer |
| 9 | 40,000 | Ship cradle, collapsed bridge ramp | Several of them together |

They are placed by hand, one to five in a district, at its hearts. You see them early and can come back later. That gives you a goal on the horizon.

You can go anywhere from the start. No district is locked. Only its largest things wait for the right tool.

### Deeper upgrade trees

The web grows from 72 to about 170 upgrades, and from 399 to about 800 ranks. The five branches of today stay, and what players know about them stays true.

- **Fleet** is the new, sixth branch: trucks, routes and cranes.
- **Each branch gets two outer rings.** Ring 1 is the branch of today. Ring 2 opens with OS 5, and ring 3 with OS 7. The game shows only the open rings and the outline of the next, so the web stays easy to read with a controller.
- **At least one third of the new upgrades add an ability or change how something works.** Today, 18 of 72 are single steps like that. More percent alone is not progress that you feel.
- **A second fork in each branch.** Today you choose once, for example Sledge or Flurry. In ring 3, you choose again.
- **District gifts.** Each restored district gives one small bonus that fits the place. St. Johns makes trucks faster on bridges. Mount Tabor makes solar cells stronger. The gifts make the order of districts your own choice.
- **OS 5 to 8** cost 8, 10, 12 and 14 Cores. A district pays 1 Core in stages 1 and 2, 2 in stages 3 and 4, and 3 in stage 5. The Disassembler makes the rest from Chips, as today.

HOD-7 and the robots change their looks with each stage, as they do now with upgrades.

### Robots, crews and cranes

- **Crews:** you send a group of five robots to a place on the city map. It clears trash there while you are elsewhere, at a rate for the unloaded place.
- **Robots prepare, you finish.** Crews break trash up to tier 5. In a heart, crews and cranes stop when it is 85 % clean. The last part is yours, so a district is never cleaned without you.
- **At most 24 robots walk near a player.** All others are only numbers until you come close.

**Cranes are the step from stage 2 to stage 3.** You do not buy the first one. You find it.

1. **Discover.** About eight cranes stand in the city, all away from the base: at docks, rail yards and building sites. You see the arm above the roofs.
2. **Clear.** The crane is buried. You dig out its foot and its cab.
3. **Power.** You pay Watts to start it. The price rises with each crane.
4. **Let it work.** By itself, it breaks what is in reach up to tier 6 and puts the scrap down as bundles. It works on while you are away. You can also climb into the cab and steer it, and then it breaks up to tier 8.
5. **Upgrade in Fleet.** Longer arm, stronger claw, and at last the Loader: the crane fills waiting trucks by itself.

A crane with a truck on Autopilot is the first complete chain that needs no hands. This is the moment at which the game changes from work to management. Cranes stay where they are, so routes and districts around them become more valuable.

### Pace

| Stage | Districts | Items in the hearts of one | Hours for one | Items for each minute | Done by robots and cranes | Watts earned in the stage |
|---|---|---|---|---|---|---|
| 1. Hands | 3 | 3,000 | 1.0 | 45 | 5 % | 0.1 million |
| 2. Truck | 6 | 5,000 | 1.1 | 70 | 15 % | 1 million |
| 3. Crew | 9 | 8,000 | 1.2 | 100 | 30 % | 10 million |
| 4. Fleet | 10 | 10,000 | 1.2 | 125 | 45 % | 50 million |
| 5. City works | 8 | 12,000 | 1.0 | 180 | 55 % | 150 million |
| **All** | **36** | | **about 40 hours** | | | **about 210 million** |

- **The work for one district grows four times, and the time stays about one hour.** That is the whole idea of the curve.
- "Items for each minute" is an average over all time, with walking, driving and menus. In a heap, it is much faster.
- The hours count only the hearts. Measure restoration time separately, including delivery trips and Watts spent on repairs instead of upgrades. Streets, capsules, species and wrecks in between are extra.
- 800 ranks in 40 hours is one upgrade every three minutes. A new tool, robot, machine, truck or crane comes about every 30 minutes.
- Prices follow the Watts that a stage earns. The tree of today is paid off during stage 3.

**Rules that protect the fun:**

- At any time, something that you want costs at most ten minutes of play.
- Hauling is at most a quarter of the time. If play tests show more, trucks come earlier or carry more.
- Your own hands always matter: near you, one player is worth more than one crew.
- Crews and trucks earn while the game is closed, as robots do now, with the same limits. They cannot finish cleanup or start a repair then.

**How we check it:** a script plays the economy without graphics and prints the hours for each stage. CI fails if a stage takes 25 % more or less than planned, or if the next upgrade is out of reach for too long. The game writes the time for each district into a local file for play tests. It sends nothing.

### What it costs in frame time

A wide tool can break 1,700 items at once. So wide effects run as a wave of at most 600 items each second. The nearest 60 pieces for each second fall with physics, and the others turn to dust and bundles and are counted together. This work belongs to the 5 ms for trash. The benchmark route uses the Resonator in heavy trash.

## Saves

**Saves from before this map do not carry over.** They come from test versions only. There is no conversion and no code for the old format. The save file gets a new schema number. If the game finds a file with an older number, it starts a new game and says so once. Settings are in their own file and stay.

**From then on, the map can grow and change without breaking a save.** Today a save marks trash by its place in one long list, so each change to the city moves the numbers. The new save names each thing by where it is in the world.

### Permanent names

| Thing | Its name | Example |
|---|---|---|
| **Place** | The number of a cell of 32 m, counted east and south from a fixed point on Earth | cell 23, 52 |
| **Piece of trash** | Cell, patch, and slot in that patch | cell 23, 52, patch `oldtown_07`, slot 412 |
| **Piece in a heap made by hand** | Name of the heap, and slot | `burnside_ramp`, slot 88 |
| **District, heart, landmark, project, time capsule** | A short text, never a number in a list | `st_johns` |
| **Street with a truck route** | The cells that the route passes | |

The fixed point is latitude 45.5365, longitude −122.68. Cells go in all directions from it and can have negative numbers. So the map can grow on any side. Chunks are not part of a name, so their size and the streaming rings can change too.

The rules that keep the names true:

1. **The patch of a cell is chosen by a fixed seed** made from the cell number, its neighborhood and the shift. The same cell always gets the same patch.
2. **A touched cell remembers its patch.** The save stores the name of the patch beside the bits of the slots that are gone. If a later version chooses another patch for that cell, the save keeps the old one.
3. **Slots are never used again.** A patch can get new pieces at the end of its list, and a removed piece leaves an empty slot. A patch that changes more gets a new name, and the old one stays in the game.
4. **The map only hides slots.** If a house in the map data moves, other pieces of the patch fit or do not fit. The number of a slot does not change.
5. **A new district** starts buried where the player was not. Cells that were cleaned before stay clean.

OpenStreetMap numbers are not used as names, because they change when somebody edits the map there.

### What is in the file

- The schema number, and the version of the game that wrote it
- For each touched cell: patch and one bit for each slot, about 120 bytes at most. A clean cell is one flag
- For each district, keep the heart count, cleanup and gift flags. Treat the old restored flag as cleaned and preserve earned rewards.
- For each project, save discovery, deliveries by material, completion and the last power payout. Test reloading before and after activation for lost materials or duplicate payouts.
- The coarse healing map, bundles, trucks and routes
- Everything about the player and the base, as today

Only cells that changed since the last save are packed again. The file can grow to several megabytes in a long game, so it is binary and written in a thread.

If the schema must change after this, the new version has to read the old one. The reset happens once.

**Tests in CI:** a list of all patches with their slots is in the repository, and a check refuses a change to a slot that exists. A second test makes a save, bakes the map again with more chunks, a moved house and a new district, and compares what is gone.

## Performance target

The bar is the Steam Machine: 6 cores of Zen 4, a GPU with 28 compute units, [8 GB of video memory and 16 GB of memory](https://www.digitalfoundry.net/reviews/steam-machine-beautiful-hardware-console-performance-at-a-price).

**1920 × 1080, Ultra, native resolution, one player, 60 frames per second on the whole benchmark route:**

| Number | Limit |
|---|---|
| Frame time, 99th percentile | 16.67 ms |
| Frames above 16.67 ms | 2 for each minute at most |
| Longest frame, with streaming and a move of the origin | 25 ms |
| GPU time, 99th percentile | 14 ms |
| Main thread, 99th percentile | 12 ms |
| Streaming on the main thread | 2 ms (99th percentile), 4 ms at most |
| Video memory | 5.5 GB |
| Memory of the game | 4 GB |
| Growth of memory in 10 minutes on a loop | 100 MB |
| Live chunks that are not ready within 64 m of the player | 0 |
| Start of a saved game | 10 s |
| Fast travel | 3 s |
| Installed size | 5 GB |

**What dense trash changes.** The limits for time and memory stay. The amounts below keep trash inside them. Before, one live ring held at most 22,000 items. With dense trash, it holds four to seven times as many, so only the nearest are drawn one by one.

| Trash | Typical | Limit |
|---|---|---|
| Items with data in the live ring | 55,000 | 150,000 |
| Items drawn one by one, up to 96 m | 14,000 | 30,000 |
| Large wrecks drawn beyond 96 m | 1,000 | 3,000 |
| Carpet patches in the near ring | 450 | 700 |
| Triangles of all carpets | 0.6 million | 1 million |
| Memory for item data | 10 MB | 25 MB |
| Video memory for all patches | 50 MB | 150 MB |

The game of today has about 23,000 items in its whole city, so the limit for single pieces is a little above what it handles now.

How a frame is divided:

| GPU | ms | Main thread | ms |
|---|---|---|---|
| Single pieces of trash | 3.5 | Trash, physics and effects | 5 |
| Trash carpets | 1.5 | Players, robots, trucks | 2 |
| Ground, houses, props | 3.5 | Streaming | 2 |
| Shadows | 2 | Drawing commands | 3 |
| Light, reflections, smoothing | 3 | | |
| Reserve | 0.5 | | |
| **Sum** | **14** | **Sum** | **12** |

If a part is over its limit, these are the steps, in this order: draw single pieces only up to 80 m, make carpets coarser, lower "heavy" from 0.85 to 0.7. The frame rate does not give way.

### How it is measured

**The route.** `./benchmark route` replays a recorded path, always the same, with a fixed seed and a prepared save. The path follows a clock and not an autopilot, so two builds draw the same views.

| Part | Length | What it tests |
|---|---|---|
| Walk along the waterfront | 60 s | Normal play in heavy trash |
| Break a large heap | 30 s | Physics and effects |
| Drive over the Burnside Bridge, through Downtown and back, at 25 m/s | 120 s | Streaming at full speed, densest chunks |
| Turn around and drive back at once | 20 s | Loading in the wrong direction |
| Push through a trashed street at 8 m/s | 30 s | Many breaks and streaming together |
| Resonator in heavy trash, with 24 robots around | 30 s | The largest number of breaks at once |
| Drive from Downtown to St. Johns | 8 min | Long way, change of neighborhoods, moves of the origin |
| Four jumps by fast travel | 30 s | Loading from nothing |
| Look over the city from Mount Tabor | 20 s | Far city |
| The first drive again, five times | 10 min | Growth of memory |

Until the map is there, the gray-box test runs the same route on simple shapes.

**The tool.** A new `tools/bench-steam-machine` copies test builds to the Steam Machine and runs them, which is agreed. It does these steps over SSH:

1. It builds the package with `tools/steam-machine` and copies it to a folder of its own. It does not touch the installed game or its saves.
2. It starts the route in Game Mode with the frame limit off. It records the SteamOS build, driver, clock speeds and power mode.
3. It runs the route three times with a warm cache, after one run with a cold cache.
4. It copies the results back, deletes the folder and writes a table.

**What each pull request records.** The table goes into the pull request, and the numbers go to `bench/results/<commit>.json`:

- Frame time: median, 99th and 99.9th percentile, longest frame, frames above the limit
- GPU, main-thread and streaming time: 99th percentile and maximum
- Draw calls and triangles: maximum
- Memory from `/proc`, video memory from Godot and from the AMD driver: maximum
- Items loaded and drawn, chunks loaded, chunks late, megabytes read
- Start time, fast travel time, package size

The table shows the worst of the three warm runs beside the last merged result. A pull request that touches the world does not go in if it misses a limit. If the 99th percentile gets more than 5 % worse, the text must give the reason.

CI has no such GPU. It checks what does not depend on one: items, triangles and bytes for each chunk against their limits, and a headless drive that counts late chunks. Numbers from another computer are marked as such and do not count.

Split screen has no target yet, as today. Because the players stay within 300 m, it loads at most twice the live ring.

## Phases

### Phase 1: the whole map, with one finished part

The bake makes the whole city, so all 190 km² are there from the first version: ground, river, bridges, streets, houses, trash and the skyline. You can drive to St. Johns and up Mount Tabor.

**The finished part is 1,536 × 1,792 m, 168 chunks:** the waterfront from the Steel Bridge to the Hawthorne Bridge. Downtown is in it up to the brick square, and the Eastside along the river. It has the base, four bridges and seven districts: the five of today, Downtown and the Central Eastside. Only here are landmarks, hearts, memories and camera flights complete.

It comes in this order, each as its own pull request:

1. **The benchmark route and its tool,** with a result for the game of today
2. **A streaming test with gray boxes** at the full number of houses and items, with a moving origin. **This is the gate:** it must meet the limits on the Steam Machine before anybody builds art for it. It met them on December 31, 2026, see [the results](../STEAM_MACHINE.md#measure-a-commit-on-a-steam-machine)
3. **Map data,** the bake script, credits and attribution
4. **Ground, river, streets and bridges,** streamed
5. **Houses and the far city**
6. **Trash patches** and the looks of the first neighborhoods. The other neighborhoods get the closest set for now
7. **Healing and the new save format** with permanent names. Older saves reset here
8. **The truck,** the bay at the base, the first Fleet upgrades and the larger city map
9. **Stages 1 and 2:** Sweeper, tier 7, larger truck, district gifts, and the script that checks the pace
10. **Landmarks and districts** of the finished part, including a playable school roof to test the first repair

The game of today stays playable on `main` until step 10. The new city is behind a developer switch until then.

The seven finished districts are about 7 hours of play: all of stage 1 and most of stage 2. That is enough to test the pace before the rest is built. The upgrade web gets its rings only in phase 2, because ring 1 is enough for seven districts.

### After that

| Phase | Places | Progression |
|---|---|---|
| **2. Center** | The Pearl, Rose Quarter, South Waterfront, Ladd's Addition and their neighbors | Rest of stage 2, and stage 3: ring 2 of the web, Breaching Charge, crews, cranes, Autopilot, Loader |
| **3. East and north** | Laurelhurst and Mount Tabor, Albina, Swan Island and St. Johns. Light rail and boat | Stage 4: Resonator, heavy robots, Dispatcher, garbage trucks |
| **4. West** | West Hills, Washington Park, Forest Park. Aerial tram | Stage 5: ring 3, convoys, the barge |
| **5. The next city** | The same tools with another extract | Prices and toughness of all later cities must be set again, because Portland is now much longer |

## What happens to #93

[#93](https://github.com/rdegges/clean-the-world/pull/93) let a city be larger than 256 m. It is closed, because its base does not fit:

- It samples the whole city when it loads and keeps every tile in memory. At this size, that is 190 million cells.
- Its save format numbers the trash of one core and then of whole districts. Here, every place has its own permanent name.

Some of its parts return, one chunk at a time: ground tiles, physics height maps, pile tops that meet at the seams, trash groups in sectors, and the way home. The unfinished map of 768 m is not published. Some of its landmark and bridge models can be used again after a change of size.

## Risks

- **Loading dense trash may be too slow in GDScript.** The gray-box test shows it early. The fallback is a small native extension for the loader and the trash.
- **The change from single pieces to carpet can be visible.** Dust, fog and large wrecks cover it, and pieces fade over 10 m.
- **Patches can repeat.** 40 for each neighborhood, four rotations and the cuts around houses hide it. Heaps made by hand break it up.
- **A map this large can feel empty of things to do.** Hearts, blocked routes and landmarks must give a reason to stop. The finished part is the test for this.
- **Forty hours can become routine.** Each stage must feel different to play. If a play test of stage 1 and 2 is not fun, the later stages wait.
- **Automation can take the fun away.** Robots leave the end of each heart to you, and trucks need streets that you opened.
- **Real data has gaps.** Heights are missing and bridges overlap. A list of corrections in the repository repairs them, and the far city gets a look from above for each release.
- **The bake can take too long for CI.** Pull requests bake only changed chunks. The whole city runs at night and for releases.

## Decisions

The decisions of 30 December 2026 use the updated term “cleaned” below. The restoration projects and numbers are proposals.

| Question | Answer |
|---|---|
| Scale | The full map now, with Mount Tabor and St. Johns |
| Trash | Dense in most places, not uniform, and each area keeps its own look |
| Hauling | One central base for all processing. Trucks that you unlock, drive, and later automate. No depots |
| Test builds on the Steam Machine | Yes, in a folder of their own |
| Split screen | The players stay within 300 m of each other |
| What cleans a district | Its hearts are 90 % clean |
| Progression | Scaled up with the map: deeper trees, stronger tools and robots, more tiers of trucks and automation |
| Old saves | They reset once. No conversion. New saves use permanent names, so the map can change later |
| OpenStreetMap | Yes, with attribution on the title screen, in the README and in `THIRD_PARTY.md` |

**Still open.** Phase 1 can start without these answers:

| # | Question | Proposal | Needed before |
|---|---|---|---|
| 1 | Is about 40 hours for all districts the right length? | Yes, and the pace of stages 1 and 2 is tested first | Phase 2 |
| 2 | Can robots and cranes clean a district alone? | No. They stop at 85 % of a heart, and the rest is yours | Phase 2 |
| 3 | When does the next city open? Today, three cleaned districts are enough, which is now after 3 of 40 hours | Decide when the next city is built | Phase 5 |

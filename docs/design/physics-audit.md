# Physics audit and repair plan

Reviewed revision `28bf6fc`. Portland uses MetroWorld by default. Classic cities share the player, bots and much of the trash code, but build their floors and bodies differently. Paths below are relative to [game/scripts](../../game/scripts). Line numbers refer to the reviewed revision.

**First fix what can be crossed, then how the machine leans.** A collector should roll over cans, slow down on a continuous bank, go around a sheer face, and stop on a stable patch to work. Capping the animation alone would leave it driving through the same face. Keep responsive character controls, Jolt for moving junk and cheap simulation for loose scrap. Turning every visible piece into a permanently active body would jeopardize the 1080p60 target and make dense piles harder to navigate.

## Changes under test for 0.58.0

[Travel](../../game/scripts/world/travel.gd) checks movement in segments up to 16 cm. The player and wheeled helpers use it with different step and slope limits. Rotated trash boxes block movement even before Portland creates a rigid body. Bridge support uses the height of the actor asking. A second player walking onto the bridge should leave a robot below it on the lower road.

The following images isolate the rotation from the ledge test. Each controller was run at X 820, Z 1659 for 60 physics ticks. The collector was then moved to the same clear display position in the yard, preserving its rotation. These show the pose only. The ledge is partly hidden by terrain when viewed in place.

| Before, 77.34° | After, 25.00° |
| --- | --- |
| ![Collector with its wheels up the side](../img/collector-lean-1.jpg) | ![Collector with its wheels beneath the chassis](../img/collector-lean-2.jpg) |

Run `godot --headless --path game -- --city-test --contact-test` after baking Portland. The checks cover the ledge, a straight and diagonal dash against a keg, stepping, jumping, starting in overlap and collision alignment after a collapse. The full city test runs the same checks. Launch the game with `-- --contacts` to see nearby movement, support height, bridge level, lean and block reasons. A vertical correction over 60 cm prints a short history.

The controller still approximates the footprint with a radius and samples the surface at a few points. Feet use bounded stance corrections. The trailer uses rear probes. Called ground bots can use their thrusters when driving fails. Check the transition into and out of these assists in play. Smooth wheel contact at a curb, the feel of a jump and frame pacing on the Steam Machine still need hands-on validation.

## What the headless tests showed

I used temporary probes in a Docker copy of the Portland city test with Godot 4.8, a fresh game and the existing map bake. These exercise game functions at sampled positions. They do not measure how often autonomous bots choose those routes. The probes and generated assets stayed outside the checkout.

| Probe | Result | What it establishes |
| --- | --- | --- |
| Call Bot._ground across a 321×321 grid at 1 m intervals centred on X 752, Z 1715. Keep dry points with more than 1 cm of pile. | 599 of 45,577 eligible samples requested over 45° of lean. At X 820, Z 1659, starting upright and calling _ground 60 times at 1/60 s produced **77.34°**. | A near-sideways pose is reproducible without a crash. The east and west floors were 3.80 and 7.06 m. Underlying ground accounted for 3.09 m of that 3.26 m difference. Changing only the trash generator would miss it. |
| Isolate the Portland beer keg in the item grid on flat ground at X 792, Z 1648. Use its nominal 0.758 m height, radius from item data, player radius 0.45 m and step 0.55 m. Query at X offsets −0.6, −0.3, 0, 0.3 and 0.6 m. | **No lateral correction or rise** at all five positions. | The 0.606 m effective top exceeds step height, yet tier 2 cannot block. This is a specific walk-through case. A small object should roll, compress or stop the player if they cannot step onto it. |
| Sample the 30 m square around the first test heap at 0.25 m spacing. Try 0.25 m moves in four directions from local floor height and apply the 60 Hz correction. | Maximum lean 29.87°. None of 58,564 proposed moves returned a rise of 0.7 m or more. The pile floor at the corrected point differed from the original sample by up to **0.33 m**. | The first heap alone misses the steep-face failure. The correction can leave the wrong floor under the actor. These isolated calls do not prove a visible snap during a full walk. |
| Break 351 pieces at that heap, wait for settling and compare each nearby stationary Jolt body's origin with TrashBodies._at within 25 m. | Heap fell from 2.47 m to zero. **28 of 54** static origins differed by over 5 cm. Maximum difference **0.52 m**. | Collision and item positions can disagree after cleanup. This directly measures the mismatch. Retest after synchronizing _sank to isolate how much that path explains. |

The short probes exited early and emitted Godot cleanup warnings. The longer instrumented run continued through the manual truck check. This audit does not certify the full regression suite, on-screen animation or Steam Machine performance.

## Findings in order of impact

### 1. Ground bots accept vertical faces

In [Bot._drive and _ground](../../game/scripts/bots/bot_manager.gd#L448), the picker, breaker and sower write X/Z directly. A single ray 0.6 m high checks layer 1 every sixth rendered frame. It can steer around a wall, but misses the body's width, BIG, LAND and the abstract pile. Water gets a veto. Step height, traction, drop distance and clearance do not. At 30 fps the ray interval is 200 ms, at 120 fps it is 50 ms.

The centre eases toward the new floor. Four more heights, always 0.5 m from the centre along world axes, set the entire bot's up vector. A 4 m difference over 1 m asks for 76° of tilt. Smoothing delays that pose and eventually reaches it. A wheel at a lip can thus turn the whole chassis on its side. No actual rollover is required. Uneven contact on larger upgrades is estimated from the same one-metre span.

* Rally paths exist, but ordinary collection, following and returning home mostly pursue a point. [Rally spread](../../game/scripts/bots/rally.gd#L109) and the [breaker's camera dodge](../../game/scripts/bots/bot_manager.gd#L599) write position separately. Both could bypass a fix confined to driving.
* The stuck timer counts time more than 3 m away even while making progress. A 1.45 m/s picker on a clear 50 m trip can hit the 22 s relocation threshold. Breakers can drop a target after 9 s. Conversely, a nearby blocked bot can reset the timer every tick. The separate long-distance catch-up at line 356 chooses a dry spot without checking support or clearance.
* Arrival uses horizontal distance. A breaker can qualify to hit a target on another level. A picker can arrive in plan view while its 3D collection radius misses. Early returns during idle or arrival can skip support updates as a pile sinks.

### 2. Player movement has several independent answers for the floor

[Player._physics_process](../../game/scripts/player/player.gd#L228) slides against layer 1, then asks [TrashField.collide](../../game/scripts/world/trash_field.gd#L1203) for a floor and a lateral correction. At 60 Hz it applies 23% of that correction. Four height probes each push at most 0.117 m per tick after scaling. A 17 m/s dash can travel 0.283 m in one tick. Opposite pushes can cancel, and exact overlap has no escape direction. These are ways through a barrier, not proof of which one occurred in a specific play session.

* The pile centre is accepted as floor before checking walkability. The nominal step is 0.55 m at normal size. The face probes allow an extra 0.95 m before pushing. A rise of 0.7 m or more under the centre snaps the player up. Smaller rises leave the physical root partly inside the surface during smoothing. The floor is not recomputed after a push, water rollback or co-op distance rollback. Vertical jump and dive motion is applied separately from the slide, so the slide does not sweep the ascent against a ceiling.
* Tier 1 is ignored. Tier 2 offers a low top but never blocks laterally, even when too high to step on. Tier 3+ uses a circle at 80% radius, 80% nominal height and a fixed 1.7 m vertical check. The player's capsule height scales with upgrades. Rotated long objects can have exposed ends and invisible corners. Moving items can shove but cannot support. Registered wrecks and stationary slabs skip this loop, so check their independent world colliders before adding any duplicate blockers.
* [Contact](../../game/scripts/world/contact.gd) has mesh-aware strike points. [Jolt](../../game/scripts/world/trash_bodies.gd#L103) uses oriented boxes. Damage can squash the rendered object independently of movement. A fist, a foot and a thrown object can all encounter different surfaces. Use cheap oriented shapes for movement and reserve detailed mesh work for close contact.

### 3. Several systems can select somebody else's bridge

[MetroTrash.floor_height](../../game/scripts/world/metro/metro_trash.gd#L332) selects a nearby player's elevation using a query seeded with player one's Y. The same X/Z can mean a street or a bridge depending on where the players stand. This affects bots, loose pieces, bundles, camera limits and some support checks. [CityStream.deck](../../game/scripts/world/metro/city_stream.gd#L345) already accepts a height limit. The truck samples below its own height. Reuse that idea, replacing the generic 1.5 m allowance with the caller's reach and previous surface. Test two players vertically aligned, swapping seats and walking away while a stationary bot remains below.

### 4. Flight, fleet and interaction shortcuts

| System | Current behavior and risk | Recommended change |
| --- | --- | --- |
| [Hauler](../../game/scripts/bots/bot_manager.gd#L661) | Steers toward a camera-aware station or home, then clamps Y to floor + 2.4 m. A cliff can produce an instant rise. No swept route around walls or under a deck. Transfer checks proximity to the station. | Sweep a rotor-sized volume ahead, constrain climb and braking, detour or hover when blocked. Check the hopper-to-claw transfer path and delivery range. Keep camera avoidance as a preference. |
| [Truck crew](../../game/scripts/world/truck_tools.gd#L131) and [route crew](../../game/scripts/world/truck_routes.gd#L209) | Dock pickers move straight toward orbit points, flying variants change target height. Route collectors interpolate to the pile. Neither uses Bot._drive. | Share ground and flight validation near players, with an explicit launch and docking arc. Preserve remote job timing and cargo accounting. |
| [Truck](../../game/scripts/world/truck.gd#L382) | Four wheel heights and bounded lean are a good precedent. Three forward samples test steps, a separate strip handles plowing, and the trailer follows a fixed offset with yaw lag. Turning corners, reversing and cresting can leave parts unsupported or clipping. | Sweep front and rear corners through turns, sample trailer wheels and limit hitch angle. Recheck support after rollback. Verify manual and autopilot travel, plow tiers and narrow gaps. |
| [Truck weapons](../../game/scripts/world/truck_tools.gd#L177) and [blasts](../../game/scripts/world/blasts.gd#L76) | Scheduled impacts use preset points. Radius effects can reach around cover. | Sweep visible direct shots to first impact. Give artillery an arc. Specify which shockwaves and magnets intentionally cross obstructions before changing their balance. |
| [Carry](../../game/scripts/player/carry.gd#L139) | Held cargo has collision disabled. Release uses a centre ray and radius allowance, while the preview casts a shape and throws use continuous detection. A corner can start embedded. | Sweep the oriented load from its last clear pose, test initial overlap, shorten reach or refuse release if trapped. Start preview and launch at the same safe pose. Test first person and two simultaneous throws. |

### 5. A collapsing pile has several clocks

[Portland's generator](../../tools/map/blocks.py#L146) places individual pieces around a continuous surface, with large items partly buried. The visible carpet uses 24 subdivisions across 32 m. [CityStream](../../game/scripts/world/metro/city_stream.gd#L388) samples height and remaining share. [MetroBodies](../../game/scripts/world/metro/metro_bodies.gd#L83) builds a 33×33 Jolt heightmap asynchronously, installing at most one completed patch per call. A valid old body counts as ready while a replacement is pending. The mathematical floor and triangles can differ in both shape and age.

[MetroTrash._sank](../../game/scripts/world/metro/metro_trash.gd#L310) lowers attached items. A previously materialized static neighbor can retain its old Jolt transform. _give_body returns early for an existing body and _start sets velocity without resynchronizing its transform. Check for invisible support and pieces jumping back up on wake. Also check a patch unloading with pending wakes, since _waiting is separate from the queues checked by _in_use.

[TrashBodies._move](../../game/scripts/world/trash_bodies.gd#L283) estimates impacts from velocity change. Ordinary falls damage nearby lower tiers, even without a confirmed contact pair. The 12 s forced rest can freeze unsupported motion. Preserve material response, the 150 awake budget and two reserved hand slots. Record actual hit pairs and relative normal speed on hard impacts where available. Keep deliberate area damage separate. Count forced rests, sunk recoveries and queue delays. Require support or an explicit recovery before freezing a moving item.

[ScrapSim](../../game/scripts/world/scrap_sim.gd#L216) bounces against a point floor with no wall sweep. Sleeping pieces skip the floor check entirely, while [bundles](../../game/scripts/world/scrap_bundles.gd#L202) already fall after support loss. Recheck sleeping scrap in changed patches, wake only pieces that lost support and slide them downhill. Keep the cheap pickup arc but give it a clear path around solid walls. Check conservation across collection, bundling, water recovery, unload and reload. Saved bundles currently store X/Z and amounts, so stacked decks need a backward-compatible surface hint.

### 6. Visuals and special movement

* [Robot legs](../../game/scripts/player/rig.gd#L338) follow a speed-driven gait. The feet have no individual ground targets. Landing compression reads the previous character velocity's Y, while gravity lives in Player._vy. Pass the actual landing speed before it is zeroed. Drive gait from resolved travel, pin each foot during stance, lift over the next lip and fit hips within leg reach. Preserve kneeling, winching, jumping and first-person framing.
* [Camera](../../game/scripts/player/cam_rig.gd#L138), [dive](../../game/scripts/player/dive.gd#L74) and [winch](../../game/scripts/player/winch.gd#L167) use their own floor checks. Use the owner's surface and validate clearance along motion. Retain camera fading, scripted travel and rescue. Verify safe endpoints after truck exit, pad travel, revival, co-op joining and loading. Avoid applying walking constraints during a cinematic.
* [Crane](../../game/scripts/world/metro/crane.gd#L372) uses a scripted grab and drop. Check cable and cargo clearance near obstructions and keep distant production equivalent. Wildlife, hopper contents, belt pieces, shards and wreck bursts are visual or scripted motion. Keep them cheap. Check close-up clipping and keep decorative debris out of navigation. Use soft separation for players and bots so helpers cannot trap a player at a door.

## Implementation sequence

Proposed tuning values below are starting points for playtests. Scale probe spacing with actual model dimensions. Tune the largest upgrades and a full hopper separately.

1. **Capture failures and fix static support.** Add an opt-in contact overlay with the proposed and accepted paths, support samples, selected level, step, slope, wall normal, bot pitch and roll, blocked reason and patch revision. Log a short per-tick trace around abrupt corrections. Update any existing static body when its attached item sinks, resync before wake, and discard obsolete patch work and queued IDs on unload. Compare positions before and after every test collapse.
2. **Build one shared query for the next step.** Give it the previous feet position and surface, intended displacement, footprint, height and movement limits. Return the accepted motion, support point, normal, surface ID, obstacle and reason for rejection. Keep Classic and Metro floor providers. Use the trash spatial grid and oriented extents for inert pieces because Portland only creates Jolt bodies near activity. Index broad objects across all touched cells or expand the query by their maximum extent. Filter buried portions and held items. Use existing layer 1 sweeps for buildings. Never depend on whether a nearby throw happened to create a body.
3. **Ship the collector as the first test case.** Run movement on the 60 Hz physics tick. Cache AI goals and interpolate visible poses separately. Sample centre and actual contact points in local axes. Group contacts on the same reachable surface. Reject a discontinuity before fitting a plane. A stable centre and contacts on both sides should carry the body. Slow down uphill, brake near drops, slide along a wall or request a route. If the floor disappears, fall with gravity. Use suspension travel and limited angular speed on the model. A temporary tilt cap can ship early together with a blocked-step check.
4. **Make pathfinding agree.** Have [WayFinder](../../game/scripts/player/way_finder.gd#L7) and [MetroFinder](../../game/scripts/world/metro/metro_finder.gd#L132) consume the same profile and conservative edge tests on snapshots. Their one-metre grid can miss narrow obstacles. Revalidate shortcuts and the next segment locally, including diagonal corners. Replan affected segments after a collapse. Measure progress along the path, try another approach, then release an unreachable job. Reserve relocation for genuine recovery with a clear landing. Apply the same checks to spread, camera dodge, following, work and return. Check 3D tool reach and line of sight from a valid stance.
5. **Move the player onto the same support rules.** Sweep the full motion, including dash, lunge, blast, jump and dive. Resolve initial overlap, slide along blockers and test upward clearance, forward travel and a supported landing for each step. Subdivide height queries for fast movement. Recheck after every correction. Keep the physical root on support and smooth the visible rig separately. Retain jump buffering, coyote time and intentional jump shortcuts. Give nearby falling heavy objects a bounded deflection response without pinning the player.
6. **Extend to flight, truck crew, cargo and presentation.** Share clearance queries with separate motion limits. Prioritize visible intersections and unreachable jobs. Then tune load response, wheel compression, foot placement, sound and dust from actual contacts. Profile before adding distant detail.

| Encounter | Player | Ground collector | Drone |
| --- | --- | --- | --- |
| Cans, paper, loose rewards | Keep stride, kick or compress nearby litter, no camera bob per can | Roll over or gather | Ignore individual specks |
| Isolated solid object | Start with existing 0.55 m step at normal size, require headroom and a landing | Start at 0.20 m or less if the wheel is smaller, steer around taller edges | Clear full rotor and load envelope |
| Continuous bank | Try 38° sustained climb, slow near limit, permit jumping | Try 25° uphill, 18° cross-slope, 25° maximum chassis lean and 90°/s rotation | Look ahead at least braking distance plus reaction travel |
| Cliff, gap or overhang | Block ascent, slide sideways, fall when leaving support | Stop before unsupported edge, reroute, fall if undermined | Climb early, go around or wait |
| Slumping heap | Follow small changes, become airborne on large drops | Keep stable contacts or settle under gravity | Descend gradually with clearance |

Keep a small hysteresis band around slope and step limits so a bot does not alternate between drive and stop. Tune against the distribution of reachable jobs. A strict slope cap that strands most of a district is a failed change.

## How to decide whether a fix is ready

Add a small repeatable course and extend [metro_test.gd](../../game/scripts/dev/metro_test.gd) and [smoke.gd](../../game/scripts/dev/smoke.gd). Run the course in Docker and GitHub Actions alongside `tools/smoke` and `tools/stream-city --check`. Existing tests cover pile loss, travel, throws, crane paths and delivery. An endpoint check can pass even when the journey clips through a wall.

| Course | Failure criteria |
| --- | --- |
| Flat street with litter, tall tier 2, long diagonal tier 3, damaged appliance, parked wreck | Camera hops on cans, a solid end is passable, or a clear corner blocks. Test normal and largest rigs, walk, sprint, dash, lunge and oblique approaches. |
| Steps just below and above limits, diagonal ridge, ramp, narrow crest, pit and low ceiling | Unauthorized step, climb through a ceiling, unsupported hovering, sustained penetration over 3 cm, or repeated grounded/airborne toggles on a smooth descent. |
| Empty and loaded picker, breaker and sower on a bank, against a cliff and on a 50 m open trip | Excess tilt, teleport despite progress, work through a wall, or failure to route around a reachable obstacle. Run normal work, rally, crowding, return and camera dodge. |
| Two bridge levels, one player above another, water edge, chunk seam | A stationary subject changes level when the other player moves. A drone clips a deck or an unloaded chunk is assumed safe. |
| Remove support below idle bots, both players, sleeping scrap and a rolling wreck | Floating rewards, old collision boxes, upward pops on wake, duplicate material, indefinite queues or changed cargo after save/load. |
| Truck reversing and turning, dock deployment, drone pickup under cover, throw against a doorway | Trailer cuts through a corner, drone teleports upward, cargo crosses a solid wall or preview misses the first obstruction. |

Repeat at 30, 60 and 120 rendered fps with fixed 60 Hz physics, then add frame stalls. Compare blocked decisions and reachable destinations, peak lean, vertical correction, arrival time, recovery count and units delivered per minute. Capture side and low rear views in normal play and slow motion. Test co-op and the busiest unlocked fleet during a collapse. Measure median, p95 and p99 physics time, frame time and query counts against the same build and route on the Steam Machine. Keep the 16.7 ms frame target and check for streaming stalls. Cap route searches per tick and reuse query buffers before reducing nearby contact quality.

# Steam Machine rendering and validation

The release target is native 1920×1080 at 60 FPS on Ultra with TAA and Forward+ Vulkan. This is stricter than [Valve's Steam Machine compatibility baseline](https://partner.steamgames.com/doc/steamhardware/compat). A result on another GPU cannot certify that target. The target and the benchmark cover one player. Split screen draws the city twice and has no measured target yet.

## Reproduce a run

1. In the repository, run `tools/import` and then `tools/steam-machine` with a Vulkan device accessible to Docker. This preset uses a graphical export under Xvfb to support [Godot shader baking](https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html). Baking packages SPIR-V. The Steam Machine driver still creates device-specific pipelines.
2. Extract `build/dist/steam-machine.tar.gz` on the target. Run `./benchmark` from the extracted folder with a 1080p display mode. The runner isolates settings and saves, requests uncapped rendering and checks the actual viewport, renderer, scale, preset and TAA. It writes PNGs, results.log and summary.txt under `$XDG_STATE_HOME/clean-the-world/benchmark` or `~/.local/state/clean-the-world/benchmark`.
3. Keep the first run and repeat twice with warm caches. Copy the outputs after each run because the next run replaces them. Record GPU, SteamOS build, driver, frame limiter, refresh rate and power settings. Compare the same camera views. Gameplay uses an autopilot, so its route can vary with physics timing.
4. The summary reports on target only if every measured frame in every scene takes at most 1/60 second. Review p99, worst frame, over-budget count and 1% low FPS (reciprocal of the mean of the slowest 1% of intervals, rounded up to a whole number of frames). These are wall-clock frame intervals. GPU and render CPU timings are point samples. The script returns a failure for invalid runs and reports a valid below-target run in the summary.

Use `tools/benchmark` for the same scene sequence in the local Docker editor build. Its virtual display and driver affect throughput. For driver-level attribution on AMD, use the [RDNA performance guide](https://gpuopen.com/learn/rdna-performance-guide/) to investigate shader register pressure, texture traffic and occupancy before drawing conclusions from triangle counts.

## Benchmark route

`./benchmark route` replays the same way through the city in every build, about 25 minutes long. The way is in the baked city and follows its streets: a walk, a collapsing heap, drives at 25 m/s, a push through trash, a wide tool that breaks 600 pieces each second, a long way through many districts, jumps, a look from above, and ten minutes of driving in a circle to find memory that grows. The robot follows the physics clock along fixed points and not an autopilot, so two builds draw the same views. `./benchmark route walk,heap` plays only some parts. `tools/benchmark route` does the same in Docker.

For each part, `route.json` and the `ROUTE` lines in the log have:

- the frame interval as median, 99th and 99.9th percentile and maximum, and the number of frames above 16.67 ms
- the GPU time of the frame, and the time that the main thread really ran (from `/proc/self/schedstat`, so waiting for the GPU does not count)
- the most draw calls and triangles in one frame, the resident memory and the video memory that Godot reports

On the device, run it from the extracted package as in the steps above. Results from another computer do not count towards the target.

## Measure a commit on a Steam Machine

`tools/bench-steam-machine [ssh host] [parts]` does the whole run over SSH. It builds the package and copies it to its own folder on the machine. It replays the route once with cold caches and three times with warm caches. Then it writes one file to `bench/results/`, prints a table with the worst warm runs, and lists each limit that a part missed.

- The machine must be awake and in Game Mode. `tools/steam-machine-idle` looks for a running game or a waiting deploy first. If somebody starts a game during the run, the benchmark stops at once.
- It does not touch the installed game, its saves or its settings. It deletes its folder at the end.
- `RUNS="cold"` makes one run. `CITY=1` measures the streamed Portland alone, without the game on top.
- `tools/bench_table.py <folder> <result> <older result>` shows an older result beside the new one.

Results of December 31, 2026, SteamOS 3.9.10, 1080p Ultra, worst of three warm runs in milliseconds. The long drive ran once, with cold caches:

| City | 99 % of frames | Longest frame | GPU 99 % | Main thread 99 % | Frames above 16.67 | Limits |
|---|---|---|---|---|---|---|
| The streamed test city, eight parts | 14.4 | 15.7 | 13.8 | 4.2 | 0 | all met |
| The streamed test city, long drive | 13.6 | 20.3 | 13.3 | 3.6 | 3 of 101,455 | all met |
| The game, version 0.45.0 | 19.1 | 32.3 | 13.9 | 16.9 | 1 to 42 in each part | missed in the jumps and the push. One long frame in each part |
| The game in the streamed Portland, one warm run | 15.7 | 31.6 | 12.5 | 14.0 | 0 to 10 in each part | missed by one long frame in the jumps (31.6) and the heap (25.1), and by the main thread in the resonator part (14.0) |

So the whole game in the streamed city is faster than version 0.45.0 in the small one. The main thread needs the most time when much trash breaks at once: the resonator part breaks 4,600 items in half a minute.

## The streamed Portland

Portland is [one continuous city](design/continuous-portland.md) of 190 km², with the real streets, ground, rivers, bridges and houses from [the map data](../map/portland/README.md). `tools/bake-city` makes it in `game/city` (about 1 GB, one minute), and each package has it. `tools/import` runs that when the map data or the bake scripts change.

`tools/stream-city` drives through it without the game on top. `tools/stream-city drive,push shot:8` runs only two parts and saves a picture of the first after 8 seconds.

- `tools/map/bake.py` and `tools/map/blocks.py` make the chunks, the trash, the districts, the roads for trucks and the far city from the map data. The bake fails if one chunk has more than 14,000 items, 120,000 triangles, or too many bytes.
- `game/scripts/world/metro/city_stream.gd` streams it. One thread reads and prepares. The main thread adds and removes in small jobs until 1 ms of the frame is used.
- `game/scripts/world/metro/metro_world.gd` is the city for the rest of the game. `metro_trash.gd` gives the trash near the players to the normal rules for breaking, piles and scrap.
- `game/scripts/dev/stream_run.gd` follows the route and prints a `STREAM` line for each part, with the numbers of the benchmark route, the streaming time, late chunks and the items. `over_limit` names each limit of the plan that the part missed.

CI runs `tools/stream-city --check`. It has no GPU, so it checks the size of the chunks, and that no chunk within 64 m of the player is late on a drive at 25 m/s and after four long jumps. Then `game/scripts/dev/metro_test.gd` plays: it breaks a pile, crosses the river, repairs and drives the truck, restores a district, saves and loads.

## Render paths

- Before drawing, the camera tests groups of stationary, non-shadow-casting debris against its four side planes. Each 3.5 m cell uses the combined mesh bounds of its members, including damage poses and a margin for jitter. Both the depth and opaque passes draw the same compacted instance list. The original batch bounds keep detail selection stable across camera turns. Moving and newly uncovered items leave the static groups and can extend the batch bounds. Gameplay still sees offscreen items.
- Repeated street props and wreckage use 48 m cells so frustum and occlusion tests can reject offscreen groups in both geometry passes. Save IDs follow the original authoring order. When wreckage breaks or finishes sinking, only its draw slot is recycled.
- Street strips share indexed vertices within each face. Pile meshes omit the zero-area triangles at the center of the innermost ring. The ground and pile shaders reuse the three coordinates on each axis when calculating nine neighboring sites.
- Surface variants share the same material layers. Facades and rebuilding buildings compile ivy shading. Packed scrap projects the dominant axis with explicit gradients and preserves blended diagonal faces. This follows [Godot's GPU optimization guidance](https://docs.godotengine.org/en/stable/tutorials/performance/gpu_optimization.html) on texture reads and shader complexity.
- Foliage builds a dormant index list for each near and far mesh. A batch switches to the full mesh as soon as a contributing heal texel becomes nonzero. Dry twigs and the full mesh bounds survive the switch. Keep the threshold in sync with the leaf vertex shader.
- Each terrain tile tracks the occluders affected by height changes. Invalidate before the GPU texture upload, then refit one settled heap per frame after a 350 ms quiet period. This bounds rebuild work during chain reactions.
- The first generated shard mesh is assigned to a pooled hidden instance during loading so Godot sees its layout and material before the first hit. Check first-hit frame times separately from steady-state performance.
- The loading camera submits disposable copies of the shard, particle and number effects behind a black cover for two draws per session. This front-loads pipeline work without breaking an item or consuming any gameplay pool entries.
- Shard meshes store a shared local bounding radius per fragment of scrap. The vertex shader skips unselected and expired shards, tests the moving sphere against the screen and transforms visible pieces directly to view space. Keep the time limits aligned with the shader's fade and collection curves.
- The height field records which slab supplies each sample. Lifting that slab queues a rescan in a bounded FIFO with one slot per cell. Other slabs can leave without changing the maximum. The smoke test compares settled samples against a full rebuild after a collapse.
- Physics updates the spatial index every tick. Loose scrap and rigid trash queue their stable IDs once per rendered frame. The draw step reads the latest pose and current slot after any removals or swaps.
- The sky skips cloud noise below the horizon where cloud opacity is zero. Global lighting is reapplied when the recovery blend or quality changes. Local rain and moving clouds still update independently. The built-in SSAO and SSIL sampling settings are unchanged.

## Memory and collapse profiling

The benchmark samples opening, normal salvage, a forced collapse, the restored park and the river. The collapse uses four waves of up to twelve nearby targets, spaced 350 ms apart, followed by three seconds of settling. It exercises the real damage, rigid body, collection and rendering paths. Secondary impacts can break additional items. Compare runs with similar activity counts because the autopilot and falling debris vary with timing.

- `frames.csv` records each interval in milliseconds, Godot static memory in bytes, Linux resident memory in KiB, engine object count and cumulative bundle models created. Each scene starts at frame zero. A value of −1 marks an unavailable memory counter. Release builds typically lack the static memory counter. Use the Docker editor run to inspect it.
- `MEMORY` in the log reports peaks, largest positive changes between samples, the worst frame index and maximum simultaneous awake bodies and shard effects. Match that index to the CSV before attributing a slow frame to memory pressure. Heap and resident memory are net observations. Short-lived allocations can be freed between samples. GPU memory and individual allocator calls are outside these counters.
- `ACTIVITY` reports items broken, physics wakes, shard bursts and replacements of the oldest active burst when all slots are occupied. New bundle models after loading indicate a pool miss. A separate pickup identity prevents stale bot or in-flight references from redirecting to another bundle.
- Profiling buffers are reserved before capture and written after each sample window. Normal play runs without this instrumentation. The test fails if a sample window exceeds 8,192 frames.

The gameplay buffers retain capacity across frames. Read only the prefix returned by `near_into`. Callers that can trigger another spatial search use separate scratch storage. The terrain image updates changed pixels in place, then uploads the height texture once per active frame. The renderer may still copy this texture internally.

## GPU pass timing

After import, run `tools/gpu-profile` for a fixed native Ultra opening view in the editor. It writes the full timestamp log and a PNG in `build/gpu-profile`. The console summary uses the last profile before the screenshot readback. Compare the same driver and camera with a warm shader cache. Check draw calls and wall-clock intervals alongside individual passes. Reducing GPU time can still lose throughput if extra draw submissions cost more CPU time.

The surface shader always samples the first contributing triplanar axis and keeps the original blend weights and cutoff for additional projections. Constant zero or one recovery maps bypass filtered texture reads until the first mixed upload. Indexed fracture meshes share only matching positions, normals, colors and material codes within one shard. The smoke test verifies that triangle vertices share a motion seed and fit their GPU culling bounds.

## Specialized Linux lighting

The Steam Machine package, normal Linux exports, `tools/direct` and `tools/gpu-profile` use game-specific builds of the Godot 4.8 lighting shaders. The editor installed on the host, source assets, Windows and macOS runtimes are unchanged. Launching the project directly in stock Godot uses the reference renderer.

`tools/lighting.py` reads three compressed GLSL resources from Godot's Linux executable. It verifies each against the original Godot 4.8 source digest, replaces those resources in a new copy and checks the decompressed results. Compressed and uncompressed sizes stay fixed. This is specific to Godot's [4.8 shader build format](https://github.com/godotengine/godot/blob/4.8-stable/glsl_builders.py). Review the matching engine sources and repeat validation before updating the pinned version. Unknown resources stop the build.

The Forward+ fragment shader skips the local reflection probe list when it is empty throughout the game. Sky and screen-space reflections still run. The build checks scripts and text scenes for `ReflectionProbe` and `reflection_probe_create`. Direct references, binary scenes and native extensions restore the original traversal. If you add dynamically named classes or load external scenes, update `uses_probes` before shipping. Run `tools/run python3 -B tools/test_lighting.py` to check the shader layout and fallback cases against the pinned editor.

The compute shaders use constant indices for the existing three mirrored pairs in [SSAO](https://github.com/godotengine/godot/blob/4.8-stable/servers/rendering/renderer_rd/shaders/effects/ssao.glsl) and five in [SSIL](https://github.com/godotengine/godot/blob/4.8-stable/servers/rendering/renderer_rd/shaders/effects/ssil.glsl). Runtime quality selection retains the original path for other settings. The basic AO pass returns full visibility directly where the existing fade factor is zero. Indirect lighting still computes its alpha channel there. Sample weights, reconstruction, blur passes, temporal history and render scale are unchanged.

Run `tools/lighting-check` after import to capture the two debug buffers and the combined color image at fixed timesteps. The check flags any channel difference larger than one 8-bit step. Inspect failures on the same device for changes in animation or driver rounding. Use `tools/benchmark` separately for uncapped frame intervals.

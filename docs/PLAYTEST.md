# Does Portland stay interesting?

Use the diary to find moments worth asking about. A long trip to see the river can be the best part of a session. Faster clearing alone cannot answer whether players want to come back.

## Record one session

Ask everyone playing for permission. In Portland open **Pause → Playtest diary → Start recording**. Return to the same panel to optionally describe a trip. Choose **Stop and save diary** before leaving. Returning to the title also stops recording. A new game or restart always begins with recording off.

![An active local session and its optional question](img/diary.jpg)

The game writes one playtest-*.jsonl file to its Godot user data directory, normally `~/.local/share/godot/app_userdata/Clean the World/` on Linux. The filename includes the start time. The file contains the game version, elapsed times, city, shift, seat numbers for visits, gameplay events and fixed-choice answers. No names, raw input, coordinates or free text. Nothing uploads. Delete the individual diary file to remove it. Keep the game save. Only copy files with permission.

## Compare sessions

Put approved copies in the ignored build folder. Run from the project root.

```sh
tools/run python3 -B tools/diary.py build/playtest-*.jsonl
tools/run python3 -B tools/test_diary.py
```

The report lists individual sessions and groups completed sessions by version. Separate cohorts and builds into different runs. Review the median and the longest wait for the first hit, including the slowest session. Sessions missing a stop event stay out of group statistics. Inspect visits with no hit separately. A missing time is unknown.

- **Exploration.** Visits sample a cleanup site about once per second and on direct player hits. First hit means the first positive damage credited to that player on the same site during a visit. A discovery is a newly marked job, capsule or chosen local reward. An unfinished attempt means an interaction without a recorded completion in that session. Ask what interrupted it.
- **Work.** Damage earns a fraction of the item's mass, capped by remaining HP. Crane lifts count remaining material. Player, crew, machine and environmental contributions are estimates. Blasts and collisions can lose their original source. Restoration events are the authoritative district outcomes. One-second cargo totals measure transfers at each hopper, picker and truck. Adding them together double-counts transfers.
- **Driving.** An empty trip runs from boarding to parking, covers at least 50 m and carries no recorded truck cargo. Check repeated trips against the optional answers and observations. Answers are timestamped separately. A scenic detour can be deliberate.
- **Upgrades.** Preview means focused in the web or planner. Accidental focus is possible. Ask which choice the player deferred and why. Record regrets separately from unused Cores.

## Repeat the route

Run `tools/import` then `tools/run godot --headless --path game -- --city-test --diary-route`. This uses a test save. The route runs from the yard to the bridge camera, across to Lloyd and out to the community garden. Sample every 4 m within 3 m of the road center. Count each streamed slot once. Site opportunities include intersected patches and benches within 70 m.

The January 1 sample covered 5.30 km. Two sites were near the first leg and one more near the second. The final 3.22 km added none. Try a signed turn toward a nearby cleanup on that leg in a future comparison. Check whether people choose it and remember it.

| Build | Total including repair | Required ranks | Bed | Road scrap kept | Eligible mass |
| --- | --- | --- | ---: | ---: | ---: |
| Stock | 40 W | Repair only | 280 | 30% | 3,069 |
| Side Scoops | 316 W | Longer Bed ×2, Side Scoops | 600 | 40% | 3,069 |
| Plow | 1,040 W + 1 Core | Longer Bed, Rebuilt Motor ×2, Plow | 420 | 30% | 4,073 |
| Reinforced Ram | 1,320 W + 1 Core | Longer Bed, Rebuilt Motor ×2, Plow, Reinforced Chassis, Reinforced Ram | 462 | 30% | 6,083 |

These are tier eligibility estimates at speed. Steering, damage, bed limits and unloads affect actual yield. No maxed build enters this comparison. Run max-rank stress tests separately.

## Human sessions still needed

1. Invite five first-time players for the opening, five returning players for two 45-minute sessions a day apart, and three long-session players with late saves. Get consent before recording. Keep facilitator notes separate from diary files.
2. Compare with the unchanged v0.46.0 baseline after verifying map and save compatibility. Use isolated profiles and matched starting progress. Never open a newer save in an older build. Use a stopwatch and observation sheet on builds without a diary. Counterbalance build order for returning players. Keep first impressions separate from repeat play.
3. Start with “What would you like to do next?” Give no choices until they answer. Let them roam first. Then try the same route on matched saves, rotating the truck builds. Mark voluntary stops, empty returns, abandoned jobs, and times when navigation or costs are unclear.
4. At the first Core, ask what spending it delays and where another comes from. Aim for four of five to answer without hints. Next day, ask what they remember, where they would go and whether they want to return before showing the map.
5. Compare discovery counts, first-hit delays, voluntary returns and stated reasons alongside throughput. Treat faster cleanup paired with fewer discoveries or less interest in returning as a failed experiment. Revisit the worst session before changing prices. This small study cannot establish a 40-hour campaign length.

## Progression comparisons

At each restoration, compare the diary checkpoints for elapsed play, district count, gross lifetime Watts, current balances and skill spending since recording began. Compare changes between checkpoints within a single shift. Refunds change the balance and leave gross spending intact. Keep the same starting save for hand tools, truck and helper runs. Check time spent travelling and unloading before attributing slow progress to prices.

The garden turnoff is on by default. Append `-- --no-garden-detour` for the control run. Drive south from Lloyd toward the community garden. The hint appears once near the turn for Lloyd’s Skaters’ Court if unfinished. The estimate covers roads to the stop and onward, excluding walking. Compare with a run without the flag and alternate the order between players. Check whether participants can stay on the main road without confusion.

The upgrade panel previews the Core balance after buying. Ask players which purchase they would defer and where they would earn the next Core.

| Before | After |
|---|---|
| ![Ground Slam price](img/core-before.png) | ![Ground Slam with the balance and a source for the next Core](img/core-after.png) |

## Opening and co-op checks

Use fresh saves. Let the player decide what to break. Mark the first satisfying hit, the fountain, first purchase, each permanent plaza change, first shutdown, first truck ride and any moment they choose to stop. Ask what they expected the power warning to mean. Record whether the light trail got them to charge and whether sprinting helped.

Use the report’s first_s values for the first recorded break, fountain, purchase, Overdrive, truck boarding, Alder Court milestones and shutdown, in seconds since recording began. A missing event is unknown. Ask whether that first break felt satisfying.

Aim for a satisfying break within 20 seconds, a visible restoration within two minutes, a purchase within three and three permanent changes within ten. Check the percentage of new players shutting down in ten minutes across a larger sample. The target is below 10%. Record unscripted discoveries, whether they can name a next goal, and who voluntarily continues after 30 minutes. The test route and automated checks cannot establish these outcomes.

For pairs, try a team lift, catching a thrown appliance, launching a partner into a dive, sharing power, landing a double slam and driving while the passenger fires. Swap seats. Note accidental actions, missed prompts and moments when either player has nothing to do.

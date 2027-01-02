# Clean the World

You are one small robot in a city buried under garbage. Break it, haul it, press it into power, and build a better robot. As the trash goes, the city comes back: grass, blossom, blue water, animals.

For one player, or two in split screen. Open source, made with [Godot](https://godotengine.org).

| Before | After |
|---|---|
| ![First person: both fists in front of a canyon of trash](docs/img/ruin.jpg) | ![The rebuilt robot in a green park with cherry blossom](docs/img/park.jpg) |

The robot grows with your upgrades:

![Five stages of the robot, from a small salvage unit to a horned giant](docs/img/robot.jpg)

Every upgrade adds a part you can see, on your robot and on the helper bots. The upgrade screen shows the robot before and after each purchase:

![The robot before and after a Wider Hopper upgrade, with the new parts marked](docs/img/upgrade.jpg)

## Status

**Early preview.** One of six cities is playable: Portland, all 190 km² of it, with its real streets, river, bridges and hills. Los Angeles, San Francisco, Miami, Washington D.C. and Hong Kong come next. Balance is a first draft.

## Play

1. Download the package for your system from [Releases](https://github.com/rdegges/clean-the-world/releases).
2. Extract it.
3. Start the program:
   - **Linux:** run `clean-the-world.x86_64` or `clean-the-world.arm64`.
   - **Steam Machine:** extract `steam-machine.tar.gz` and add `clean-the-world.x86_64` to Steam. Keep the adjacent BIN and PCK files in place. Run `./benchmark` from the extracted directory for the [native 1080p Ultra test](docs/STEAM_MACHINE.md).
   - **Windows:** run `clean-the-world.exe`. The file is not signed, so SmartScreen shows a warning.
   - **macOS:** open `Clean the World.app`. The app is not notarized. If macOS blocks it, go to System Settings, Privacy & Security, and select Open Anyway.

You need a GPU with Vulkan (Linux, Windows) or Metal (macOS). If the game is slow, open Settings and set Graphics to Low. If the picture is too dark on your TV, raise Brightness there.

Break 16 pieces of street trash within 48 m of the charging pad center to bring the fountain back to life. Both players help. Earn a Chip and try the upgraded slam, wave, dash and magnet for 30 seconds on foot. Head to Alder Court in Waterfront Park and clear scrap there to light the lamp at 40 units, uncover the bench at 75, grow flowers at 125 and attract a robin at 200. Choose habitat or salvage at 300. At 500, the plaza gets a canopy and planters. Every unit still counts toward Waterfront Park.

**Break a pile.** Hold punch to attack. Every third consecutive hit deals triple damage and knocks more debris away. Press again when the ring turns green on the third swing for a wider hit. Land a haymaker on a large wreck’s weak point to shear off at least a quarter of its health. Watch for the next weak point as the wreck comes apart. Circuit-rich electronics can discharge into nearby trash and ignite fuel. Launch a hissing gas cylinder with a heavy blow, throw a tire at the base of a stack, or shatter a glass panel to damage nearby junk.

**Overdrive.** Rapid breaks fill the meter faster. A full meter gives you eight seconds of double damage and an automatic magnet. Each player has their own meter.

**Battery.** A new cell lasts about 70 seconds walking or 50 seconds sprinting on flat ground. Standing still costs nothing. Attacks use extra power. The warning estimates the return trip to a charger, allowing extra distance for detours. Follow the light trail home. Restored districts recharge you anywhere. Each robot keeps its cargo on its first shutdown in a city. Later shutdowns leave half the load behind unless you have Black Box.

**Unload.** Sprint across the steel plate at the Drop-off for an instant handoff. For a bonus, stop there instead. Press punch as the ring closes on each landing to speed up the next armful and earn up to 15% more. Every fifth time you bring the furnace to full heat, the sorting line finds a Chip. The sorting line sends material to your machines or to the Reclaimer for Watts.

**Uptime** earns 10% more Watts per hour of active play up to 50% after five hours. Shutdowns keep the bonus. Menus and 30 seconds without input pause the clock. Check the pause menu for active time and the current bonus. In split screen the compound averages the two bonuses.

### Controls

| Action | Controller | Keyboard and mouse |
|---|---|---|
| Move, look | Sticks | WASD, mouse |
| Punch | RT | Left mouse button |
| Ground slam (hold) | RB | Right mouse button |
| Magnet cannon (hold) | LT | F |
| Survey pulse, call bots (hold) | LB | Q |
| Kinetic wave | Y | R |
| Interact | X | E |
| Jump, dash | A, B | Space, Ctrl |
| Sprint | L3 | Shift |
| First or third person | R3 | V |
| Camera distance | D-pad left, right | Wheel |
| Recall, map | D-pad up, down | B, M |
| Upgrades | View / Back | Tab |
| Pin an upgrade as your goal, in the upgrade web | Y | P |
| Pause | Menu | Esc |
| Menus: move, select, back | D-pad or left stick, A, B | Arrow keys, Enter, Esc |

Interact picks up a piece of trash in front of you, up to the size of a television or a drum. Interact or punch throws it where the reticle points. It hurts what it hits, and fuel, gas, oil and toxic drums blow up where they land.

Press punch in the air to dive onto trash fist first. The higher the fall, the harder it hits.

The starter robot can slam, dash, fire a short wave and pull scrap from 5 m away. Upgrades improve their reach or power. Burst Thrusters lets a dash break light trash. Ground Slam also lets you lift larger loose items. Recall still needs Homing Beacon.

![The four starter upgrades and a preview of the next rank](docs/img/first-upgrades.png)

**First upgrades.** Preview the next rank on a rotating model before you buy. Choose Heavier Fists, Wider Hopper, Magnet Coil or Picker Bots. Select **Open full upgrade web** at any time to keep using the full tree. It also opens automatically on your next visit after buying two different upgrades.

The survey pulse lights up the trash around you for a few seconds. The colour shows the material that makes up most of an item's worth: green for organics, blue for polymers, orange for metals, mint for glass, yellow for circuits. The brighter the mark, the more the item is worth. What blinks red explodes when you break it, and a shaft of light marks a buried time capsule.

**Chips** build helper robots and most machines of the compound, together with Watts. Now and then you find one in what you break: every 60 units of circuits hold one, and the first comes after 20. Look for phones, computers, televisions and wrecks. The Disassembler makes more of them from sorted e-waste (see [The Compound](#the-compound)).

**Cores** open special upgrades and the next tier of the OS. Each restored district gives 1, and a whole city 2 more. You can also assemble one from 12 Chips on the Compound screen, once you have the Disassembler.

**Your goal** appears under your Watts. Pin an upgrade and the HUD tracks the next purchase you need. Open the web to find that step and see the remaining cost of the whole route. For example, Ground Slam needs five ranks of Heavier Fists. Holding Buy stops at the required rank. Without a pin the game suggests the cheapest available upgrade.

The first upgrades show what changes on your next trip. Heavier Fists uses the object in your sights or a practice example. Cell Bank estimates walking time after a full recharge.

With **Rhythm Drive** or **Flurry**, keep landing punches or dives to build bonus damage. Each connected attack adds one step, even if it hits several pieces. Twelve consecutive hits fill the meter. Pause between hits and it fades. A shutdown clears it.

**Plan this trip.** In the upgrade web, click Plan this trip, press V or click the right stick. Choose a goal with up and down. Compare upgrades with left and right. The price includes missing ranks, truck repairs and OS tiers. Pin one goal with P or Y. Press Enter or A to find it in the web. Buying still takes a separate press.

- **Break this wreck** uses the target under the reticle, or a 70 HP practice pile. Hit counts assume normal punches without combos or critical hits. Scrap per punch assumes an intact object and excludes collection and travel.
- **Stay out longer** estimates walking time on the current ground, away from chargers. A bigger cell helps most once you fill it.
- **Bring more home** shows separate hopper and truck capacities. Side Scoops show how much scrap the truck keeps.
- **Try a doctrine** runs a practice pile without spending resources. Select your first installed doctrine and press E or X twice to undo it once. You get back its Watts, Chips and Cores. A full Rewire uses up this option. Older saves without purchase order can undo one installed doctrine of your choice.

![The upgrade web and the trip planner](docs/img/trip-planner.jpg)

**Core practice.** In Portland, open Plan this trip and press Q or either bumper. Choose Ground Slam, Plow or the next OS with the arrows. Press P or Y to borrow the upgrade and its missing ranks in a simulated drill. Press again to return it. The planner shows what you would spend and which district is closest to earning another Core. Enter or A takes you to the upgrade web.

![Ground Slam on loan in the practice yard](docs/img/core-practice.jpg)

**The OS** of HOD-7 lies in the middle of the upgrade web. A newer one lets the sorting line catch more scrap, and allows more ranks for your helper robots. You keep it when you rewire.

| OS | Price | Stations catch | Ranks of robot upgrades | Picker Bots |
|---|---|---|---|---|
| 1 | free | 60% | 50% | 3 |
| 2 | 2 Cores | 70% | 70% | 4 |
| 3 | 4 Cores | 80% | 85% | 5 |
| 4 | 6 Cores | 90% | all | 6 |

![The OS in the middle of the upgrade web, with what the next tier brings](docs/img/os.jpg)

![A Chip found in a broken computer](docs/img/chips.jpg)

**Your first hauling crew.** Buy a Picker Bot, Bigger Bins and Hauler Drones for a total of 205 W and 3 Chips. Pickers gather loose scrap. Drones empty your hopper once it passes 45% full. Park the truck nearby and get out to shorten their trips. Pickers compare routes to scrap and back around obstacles. Both pickers and drones can use the base, outposts with bin service, or a parked truck with room for their load. In split screen, the first drone upgrade gives each player a drone and bot bins hold 25% more. Later ranks add one shared drone each.

The first 50, 250 and 1,000 units cleared in Portland earn 10, 25 and 50 W. Clearing your first street section and your first block earns one Chip each. Both players share these rewards.

In **Pause → Crew**, cycle through the robots and choose their names, paint and toppers. A robot with its original fittings brings back a duck on its twentieth delivery. Every twentieth delivery by a Picker Bot or Hauler Drone turns up a Chip.

**Solar Pickers** unlock after the first Bigger Bins upgrade. Each rank gives Swarm Pickers 5% more driving and unloading speed while charged. The hood charges under open sky, faster as the city heals. The second rank doubles charging speed. Rear batteries extend the reserve from 6 seconds to 18 and then 30. In shade, a drained Picker keeps working at normal speed.

![Pickers before and after the arm upgrades, then lifting scrap into the bin](docs/img/solar-pickers.jpg)

To call your bots, aim at a piece of trash and hold the survey button. Breaker and Picker Bots run there and work on it, and on what lies around it, for 20 seconds. A marker shows the place.

Portland has 36 districts, from the waterfront to Mount Tabor and St. Johns. Each has a few main places, orange on the map. When 90% of the trash there is gone, the whole district comes back to life.

**Local milestones.** Outside the first Alder Court project, the following thresholds apply. Each of Portland’s 179 cleanup sites has its own meter. Zoom in and pan the map to see the site closest to the center. Each meter counts the share of that site’s original scrap mass you and your helpers have cleared.

- At 25%, a bench appears. At 50%, press Interact by the bench to choose one service for the shift. A habitat helps nearby plants grow faster and recharges your battery. A salvage stop takes your hopper loads.
- At 90%, a lit canopy covers the bench. Restoring a district finishes its sites and leaves unclaimed choices available.
- At 80% district progress, the HUD points toward the remaining patch with the most scrap. The district still awards its milestone Watts, Core and journal memory on the original schedule.

![Waterfront Park before cleanup and after restoring the Alder Court habitat](docs/img/local-bloom.jpg)

![The choice at the bench](docs/img/local-choice.jpg)

**Local services.** Restore a district and repair its outpost to use its specialty where available.

| Outpost | Service |
|---|---|
| Waterfront Park and Lloyd | Ride a paddle ferry across the Willamette. Bring both robots within 12 m with hands free. Interact again to dock early. |
| Cully | Exchange 100 spare Watts for a Chip |
| University Park | Borrow powered tools for two minutes |
| Northwest Industrial | Start Overdrive |
| Forest Park | Encourage wildlife and local growth |
| Brooklyn | Unload a parked truck within 45 m |

![Crossing the Willamette](docs/img/boat.png)

### City construction

Buy these projects in order at any completed outpost. Both robots share the benefits across shifts.

| Restored districts | Cost | Project |
|---|---|---|
| 3 | 200 W | Rail and freight connects completed stops to the yard. Park an empty-cab truck within 14 m of a completed stop to unload it automatically. Haulers gain cargo platforms and carry twice as much. |
| 9 | 600 W | Recycling works doubles machine and Reclaimer speed. With a full hopper, hold Magnet and tap Punch to shred half the load and send it home. |
| 18 | 1,500 W | Heavy construction gives haymakers two hydraulic follow-up hits. Fully charge a slam to call Atlas every 12 seconds. In the truck, cycle to the claw with Scan and fire with Slam. |

![The recycling works at the yard](docs/img/factory.png)

Between Lloyd and the community garden, look for a windmill charger, a crew locker with three Chips and a seed library that helps the surrounding area grow back. Approach each one on foot and press Interact.

**District outposts.** Finish a local job or clear 25% of a district. Find the outpost on the map, clear the scrap under its roof and press Interact. Choose a charger to stay out longer or a bin relay to empty your hopper into the compound. Park within 14 m and select **Unload parked truck** at a bin relay to send a whole truckload at once.

![St. Johns before and after installing the charger](docs/img/outpost.jpg)

![The choice between a charger and a bin relay](docs/img/outpost-choice.jpg)

- Restore the district to get both services. At the roof, select **Start here next time**. Select **Start at home** there to reset it. A saved truck ride takes priority, including the passenger in split screen.
- With Relay Pads, travel between the Drop-off and repaired outposts in restored districts. Visit each roof in person to repair it, including in old saves.
- Park your truck within 14 m and get out. Each restored outpost offers one parcel per shift. Drive it back to the home bay for 12 W.

**The truck** stands as a wreck beside the Drop-off machine. Repair it for 40 W. Before repair, select a Fleet upgrade to pin the truck and set aside 40 W. To spend that money on a different upgrade, confirm the purchase twice. Unpin Fleet to spend it on a crane or machine. After repair your pin follows the upgrade you chose. Stand beside it to fill it and to charge, and press Interact to drive. The large streets have a lane that is free enough for it. Back at its bay, it tips the load onto the sorting line. The Fleet upgrades give it a longer bed, a better motor, scoops and a plow. If your battery runs out, the winch brings you to the truck, or to the base if that is nearer.

**Lost your truck?** On foot, follow the truck icon and distance below the compass. An arrow tells you which way to turn when the truck is outside the compass strip. For a tow, go to the glowing truck at the bay beside the Drop-off and press Interact. Recovery is available when the repaired truck is empty of riders and more than 60 m from the bay. A tow costs 10 W plus 1 W per full 10 m from the bay, capped at 10% of your balance rounded down. If you have less than 10 W, towing is free. If there’s a fee or cargo, review the warning and press again within five seconds to confirm. Scrap stays where the truck was parked. You lose any compacted blocks and the parcel bonus.

**Ways to work.** The first weak spot you punch highlights buried time capsules within 65 m. You can still clean every district by hand.

| When | What to try |
|---|---|
| Driving | Switch tools with Survey. Hold Slam to sweep a 5 m arc ahead of the bumper. The Sweeper skips glass, volatile pieces and dense piles. Stop short so the wheels miss them too. The trial covers 12 pieces per shift. Side Scoops keeps the tool. |
| Beside an empty cab | Aim at trash and hold Survey. A loaner collects loose scrap along the lit lane for 20 seconds while you clear the path. Keep the truck parked. Hauler Drones unlock repeat calls. |
| At a cleared crane | Hold Survey at the foot for one free grab. Power the crane, empty the pile and park 5–12 m away. Use the switch as the claw swings out to aim the drop toward your truck. Stay within 6 m of the drop to load. |
| After linking two cranes | Find and open a time capsule for one extra Core per shift. If every capsule is already open, linking the second site pays it. |
| At a repaired outpost | Pause automatic breaking in that district. Breaker bots, cranes and automatic truck crushers leave the work to you. Collection and manual tools still work. |

![Truck controls before and during the Sweeper trial](docs/img/sweeper.jpg)

**Truck storage.** Wider Hopper changes the robot’s load. Longer Bed changes the truck’s. Before equipment, the bed holds 280 units at repair and then 420, 600, 850, 1,200, 1,700, 2,300, 3,100 and 4,200. The chassis, compactor and trailer can increase it further.

- Click the left stick or press Shift to pause automatic road pickup and bumper magnets. Pickers, a fired vortex and scrap already in flight still work.
- At rank 2, stand within 5.5 m of either side of the parked truck to unload. Excess scrap stays in the hopper.
- At rank 4, stop outside the bay and press D-pad up or B. One detachable bin can carry up to 700 units. The crew delivers it after 90 seconds of play in that city. Drive away to see the bin and its timer.
- If your older save has Wider Hopper or Longer Bed, your next Rewire refunds all Watts, Chips and Cores spent on upgrades. It resets the web and keeps your OS. Cargo above the new limit stays aboard until you unload.

![Dropping a bin and leaving it for pickup](docs/img/freight-bin.jpg)

**Truck upgrades.** Buy Longer Bed and Reinforced Chassis in Fleet. The five paths can all be installed together. OS 2 through 4 open later tools. The driver controls the equipment in split screen.

| Repaired truck | Fully equipped truck |
|---|---|
| ![Before upgrades](docs/img/truck-before.jpg) | ![After upgrades](docs/img/truck-after.jpg) |

| Path | What it does |
|---|---|
| Magnets | Pull scrap from the roadside. The crusher breaks small items, and Industrial Vortex sweeps a 26 m circle for six seconds. |
| Robotics | Park and honk to deploy up to six pickers. Rapid Deployment sends them out automatically. They return when you drive away. |
| Demolition | Ram bigger piles or fire ahead. Choose a cannon, explosive or cluster charge, sonic wave or siege blast. These tools target trash. |
| Hauling | Add a compactor and trailer. The sorter sends the selected share directly to each available machine. The mobile press packs 20 units into 10 units of bed space. Unload at the bay as usual. |
| Logistics | Follow directions to cleanup sites or powered cranes. With Autopilot, leave the cab when the truck is full and it returns home. Extra haulers run between powered cranes and the bay. Auto favors the fullest pile. Pick a crane to give it priority. |

| Action | Controller | Mouse and keyboard |
|---|---|---|
| Next truck tool | LB | Q |
| Fire selected tool | RB | Right mouse |
| Horn and manual crew deployment | Y | R |
| Change priority crane | B | Ctrl |
| Summon an empty cab to a road on foot | Hold LB facing away from trash | Hold Q facing away from trash |

![The five Fleet paths](docs/img/fleet-web.jpg)

The truck stores 100 power and recovers 6 per second. The numbers next to Fire show available power and shot cost. At OS 4, combine paths for the Implosion Bomb, Magnetic Drones, Bombardier Bots, Vacuum Compactor, Cleanup Convoy or Scrap Artillery. Artillery also spends 10 units of cargo per shot.

**Night crew detours.** Look for a blinking light or listen for a signal on the way from the waterfront to Lloyd. Get within 14 m or use the survey pulse to mark a stop on the map. Use Interact on foot with empty hands. You can find these stops in any order, even if the street is still covered in scrap.

- The outlet adds a charging stop to your low-battery trail.
- Restore the camera under the Steel Bridge. In solo play, open Photo mode beside it for a view toward the river.
- Raise the arrow in Lloyd to light up a 70 m service lane and trace it on the map. You can clear the lane as you go.

![The three roadside lights before and after repairs](docs/img/waterfront-detours.jpg)

**Neighborhood jobs.** Follow the amber symbols on the Portland map. Clear scrap at each marker and use Interact on foot with your hands free. If a piece is hard to see, Interact marks it. The jobs are optional, and both players share progress. The journal keeps a story from each place.

- **River pipe.** Follow the sign from valve to valve. Open all three to bring back the water and poppies. Stop anywhere along the pipe to charge.
- **Old Town bell.** Catch the counterweight over the blue stripe. It steadies after two misses. Ring the repaired bell to survey at least 48 m around it. It takes six seconds to settle.
- **Pearl siding.** Bring one unit each of metal and glass in your hopper. Sort them at the matching bays in either order. When the painted car rolls in, you can ship future loads straight to the compound.

![River pipe, bell and siding before and after repairs](docs/img/neighborhood-jobs.jpg)

**Community garden.** Look for a sprout east of the river. Clear the path between the four raised beds. Use Interact to send 4 compost bricks and 2 polymer bales from the compound, then plant the beds. Cleared ground within 80 m grows back twice as fast.

| Empty beds | Planted garden |
|---|---|
| ![Before planting](docs/img/garden-before.jpg) | ![Garden in bloom](docs/img/garden-after.jpg) |

**Portland projects.** Open Map → World map → Portland projects. Any three restored districts and either the river pipe or the Lloyd arrow light both banks. At nine, find one capsule or repair the bridge camera to connect Pearl siding to the Relay network. At eighteen, grow a habitat or plant the community garden to light the Old Town beacon. At thirty-six, festival lanterns and two illustrated postcards celebrate the whole city. Earlier work counts, and each project stands on its own.

![Portland projects after three districts](docs/img/portland-projects.jpg)

### Landmark projects

![Lloyd Arcade before the freight belt starts](docs/img/arcade.png)

Clear a quarter of the marked site, then interact beneath the sign. The journal keeps each crew’s account of how the city filled up.

| District | What comes back |
|---|---|
| Old Town | Engine House 7 adds a water jet to the truck tool selector. Aim with the camera to clear light debris and water the ground. |
| Lloyd | The arcade freight belt sends a hopper load home. |
| Pearl | A salvage scout follows each robot and extends automatic collection by 2.5 m. |
| Goose Hollow | The stadium scores 10 points per tier for each player break within 45 m during a 30-second round. Return for another attempt. |
| Washington Park | Wildlife exhibits reappear as the pile shrinks. Open the corridor to encourage local growth. |
| South Waterfront | Raise a sunken launch and bring fish back to the ferry channel. |
| Central Eastside | The experimental magnet reaches 3 m farther and pulls in every direction. |
| Downtown | Take the lift to the rooftop planters. Use the center plate to come back down. |

After restoring all 36 districts, return to the yard fountain and press Interact for a celebration. Open the Washington Park wildlife corridor first to release a pair of condors during the celebration. In solo play the camera circles the fountain and returns to the opening view over the restored city. Press any button after the first second to skip.

**Optional shifts.** Try growing three habitats on even shifts or opening three salvage stops on odd shifts after the first. See progress on the projects screen. Return to the original city from the world map whenever you like.

**School solar array.** Follow the sun on the Portland map southwest of the base. Clear the switch box outside the school. Use Interact there to send up to 10 glass blocks, 5 metal ingots and 3 crates of parts from the compound racks. You can send a few at a time. Anything in a player’s hands stays there. After the first request, the survey pulse highlights materials you still need. Interact again when the order is full to unfold the panels and light the classrooms. The school earns 2 W per second and stays lit on later shifts. If all 36 districts are clean, an empty delivery recovers missing supplies from swept scrap.

| Empty brackets | Solar panels and lit classrooms |
|---|---|
| ![School roof before repairs](docs/img/solar-before.jpg) | ![School roof after repairs](docs/img/solar-after.jpg) |

**Scrap cranes** stand under the trash in eight places, all far from the base. Go near one to find it. Dig out its foot, then power it: 1,500 W for the first, more for each further one. From then on it lifts trash out of the circle around it, one claw every 36 seconds, and piles the scrap up beside it. It works on while you are elsewhere in the city, but not while the game is closed. When the pile has 240 scrap, it waits until you take some away. Your hopper fills beside the pile, and a truck parked there takes many loads at once. A crane never finishes a district: that part is yours.

The map shows the city you are in: its districts, how much trash is left and where, the truck, the cranes you found, and the scrap you left behind. The other cities are on the world map, one button further.

The compass at the top of the view shows the districts too. Each is a ring that fills as you clear it, and becomes a leaf when it is restored. The one you look at has its name and distance.

When all districts of Portland are restored, the world map offers a second shift: the city buried again in new piles, tougher and worth more. You keep your upgrades, Cores, Chips and journal. The restored city stays as it is, and you can go back to it at any time. More shifts follow, each one tougher. Each replaces the finished shift before it, but never the city you restored first.

The journal in the pause menu keeps what you found: memories, time capsules, animals that returned and every kind of trash broken so far.

Animals run from a moving robot. Stand still in a healed place, and one may come to you. Press Interact to greet it. The journal notes where you first met each kind. Stay a little longer, and a songbird may land on your hopper.

![The map of Portland: its streets and river, the districts, and the places to clear in orange](docs/img/map.jpg)

With a controller, *Aim help* slows the right stick over small things, and a punch steps up to a piece just out of reach. You can switch it off in Settings.

**Steam Controller, Steam Machine and Steam Deck:** add the game to Steam as a non-Steam game and start it from there. In Game Mode it always runs full screen. Steam Input then presents the controller as a standard gamepad. The *Gamepad with Camera Controls* template suits the right trackpad.

If the game says **No gamepad detected**, turn the controller off and back on while the game is open. If the sticks still do nothing, open the game's controller settings in Steam and select a Gamepad layout.

### The Compound

![The Compound screen: a row for each machine with its input, batch, rack and lane settings, or its price](docs/img/compound.jpg)

The conveyor from the Drop-off machine to the Reclaimer has a lane for each kind of scrap: organics, steel, non-ferrous metal, polymers, glass and e-waste. Stand at the lit desk beside the Drop-off machine and press Interact, or select **Compound** in the pause menu. Each machine has a row. Before you build it, the row shows its price, in red if you are short of something. Afterwards it shows the input, the batch, the rack and the lanes that feed the machine. Up and down choose a row or lane, left and right change the setting of the lane:

- **Burn:** all of it goes to the Reclaimer for Watts.
- **Half:** half of what the station catches goes to the machine. Every lane starts with this.
- **Machine:** all that the station catches goes to the machine.

What a station misses, and what a machine has no room for, burns for full Watts. A newer OS makes all stations miss less. You can install it on this screen too.

**The machines** are built on the same screen. It closes after a purchase, and the camera shows how the machine is put together. Any button skips that, and in split screen the camera stays with the players. Each has its own bay beside the conveyor, and three bays are still free. Each presses the scrap of its lanes into solid blocks, which pile up on its rack:

| Machine | Price | Takes | Makes |
|---|---|---|---|
| Composter | 400 W | 20 organics, 20 s | a compost brick, and biogas |
| Foundry | 800 W, 4 Chips | 20 steel or non-ferrous metal, 30 s | a metal ingot |
| Shredder | 1,400 W, 6 Chips | 20 polymers, 15 s | a polymer bale |
| Glass Furnace | 2,200 W, 8 Chips | 20 glass, 30 s | a glass block |
| Disassembler | 3,200 W, 3 Chips | 10 e-waste, 25 s | a crate of parts, and 1 Chip |

![The five machines in their bays beside the conveyor, with blocks on their racks](docs/img/yard.jpg)

The Disassembler is the steady source of Chips. Set the lane of the e-waste to **Machine** to get the most, and burn its crates to keep the rack free.

**Burn a block** when you need the Watts. Look at a rack and press Interact to take one. Carry it to the Reclaimer at the end of the conveyor, where a hearth lights up on each side, and press Interact or punch to throw it in. Anywhere else, the same buttons send it back to its rack. A block pays exactly what its scrap was worth when it entered the machine, however long you wait. The Composter pays a quarter of that at once, as biogas, and its brick keeps the rest.

A rack holds 12 blocks. From 9 on, its edges glow, and up close a label shows what waits there. When the rack or the input of a machine is full, its scrap burns for full Watts.

![HOD-7 at the Reclaimer, about to burn a glass block](docs/img/blocks.jpg)

### Photo mode

Pause and select **Photo mode**. The city stands still, and you fly a camera around the robot. Press **V** or click the **right stick** for a wide city view with your robot in the foreground. Press again to return to your previous shot. You can zoom and roll the camera in either view. The buttons are on the screen, and you can hide them. Photos are saved without them as PNG files in the folder `Clean the World` in your Pictures folder. The game shows the full path. Photo mode is for one player only.

### Split screen co-op

![Two robots side by side, each with half of the screen](docs/img/coop.jpg)

Two people can clean one city together on the same screen. Select **Split screen co-op** on the title screen. Each player presses A on their own controller or Enter on the keyboard to join, starting with player 1. In Steam Game Mode, use Shift + Enter to join with the keyboard. Press B or Esc to leave your seat. Press A or Enter again to start.

- If A acts like Enter on a wireless Steam Controller, hold Menu for one second to switch to gamepad mode, then press A. Do this only on the affected controller.
- Co-op continues your saved city, or starts a new one if there is no save. You can go on alone later.
- Watts, Cores, Chips and upgrades are shared. Each robot has its own battery, hopper and camera.
- Pause, upgrades, the map and the Compound screen stop the game for both players. Whoever opens the upgrades chooses them.
- If a controller disconnects, the game pauses. Reconnect it, or press A on another one to take over.
- In co-op, controllers aim with the right stick. The game cannot tell whose trackpad moved the mouse, so trackpad motion turns the keyboard player's camera, or nothing if both players use controllers.
- Check Pause to compare both players’ longest break streaks in this city.
- Interact within 4 m of a partner who needs charge to share power while you have more than 40% left.
- Hold Magnet within 4 m of your partner while they pick up a heavy loose object. Keep close until they throw for extra range. Without the Ground Slam upgrade the load drops if you let go.
- Hold Magnet to catch a partner’s throw. Punch to throw it again.
- Land slams within 0.45 seconds of each other and within 7 m for a bigger shockwave. Jump just before a nearby partner slams to get launched for a dive.
- The truck passenger controls the tools with Survey and Slam. Aim directional shots with the camera.
- Stay within 300 m of each other. Fast travel takes both of you along, and the truck has a second seat.
- The game draws the city twice. If it is slow, set Graphics lower.

**Playtest diary.** In Portland, choose Pause → Playtest diary → Start recording. Everyone on this device shares the diary. Ask first. You can answer a question about your last drive or stop at any time. The game keeps a local file and uploads nothing. See the [playtest guide](docs/PLAYTEST.md) to read or delete a diary.

## Develop

Everything runs in a container, so you need only Docker or Podman and Python 3. The first command builds the image.

```sh
tools/import                       # bake Portland from its map data, import assets, show script errors
tools/smoke                        # end-to-end check, no display needed
tools/export "Linux x86_64"        # package into build/dist (no argument: every platform)
tools/direct build/shots portland wait:2 shot:start   # scripted run with screenshots
```

You can also open `game/` in Godot 4.8.

Models come from Python scripts in `tools/blender`, textures from `tools/textures`, music and sound from `tools/audio`. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts fit together.

## Licence

[MIT](LICENSE) for code and assets. The Barlow Condensed font and Godot Engine have their own licences: see [THIRD_PARTY.md](THIRD_PARTY.md).

Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), Open Database License. The files in [`map/portland`](map/portland) are under that licence and not under MIT, except for the heights, which come from the U.S. Geological Survey and are in the public domain.

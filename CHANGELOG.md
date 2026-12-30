# Changelog

Notable changes per release. Older releases are on the [releases page](https://github.com/rdegges/clean-the-world/releases).

## [Unreleased]

- **Changed:** internally, a city can be larger than 256 m. Ground, pile tops, trash and healing are now divided into tiles, so that a frame costs what is near you and not what is in the city. Portland looks and plays as before, and saves load as before.

## [0.43.0] - 2026-12-30

HOD-7 shows more of itself: a winch drags it home when the battery dies, Ground Slam builds up power as you hold it, and it fidgets when you leave it alone. The compass names the districts, a nearly full rack glows, and the settings are on four tabs.

- **Added:** you see how HOD-7 gets home when its battery dies. It slumps, a cable takes its foot, and it is dragged away on its back with sparks and dust. Then it drops onto the steel plate of the Drop-off machine and reboots. The time it takes, the load you lose and the battery you wake up with are the same as before.
- **Added:** you can see, hear and feel Ground Slam charge. A hum rises, dust and sparks fly to the fists, and the controller rumbles. When the charge is full, a ping plays, the rings flash white, and the camera and the arms tremble until you let go. The slam leaves a glowing crack for about two seconds. "Camera shake" scales the tremble of the camera. Battery cost, timing and damage are the same as before.
- **Added:** Kinetic Wave answers when it is not ready, or when the battery cannot power it. You hear a dull click, and its icon shakes with a red border.
- **Added:** HOD-7 fidgets when you leave the controls alone. After 7 seconds it wipes its lens, looks at its fists, taps a foot, shakes out the hopper or follows a bird. In rain it may hold out a palm, and on healed land it may look at the sky. Any input ends the act at once. It happens only in third person, and does not change battery use or charging.
- **Changed:** the compass shows each district as a ring that fills as you clear it, and as a leaf when it is restored. The unrestored district nearest the centre of your view has its name and distance.
- **Added:** a rack with 9 or more blocks glows at the edges in the colour of its material, brightest when it is full at 12. Within 12 m, a label shows what waits there and what it pays, for example "12 metal ingots, 180 W". You do not see the labels while you carry a block. Two soft notes play when a machine fills its rack.
- **Changed:** the settings are on four tabs: Sound, Picture, Controls and Comfort. Switch with LB and RB, or Q and E. The text is larger, and one line explains the setting in focus. Sound effects plays a punch at each step, and Rumble shakes the controller when you turn it on.
- **Added:** "Reset this tab" puts the settings of the open tab back to their defaults. On Picture, that includes full screen.
- **Changed:** two settings that did nothing, `gyro` and `hold_punch`, are gone from the settings file. Older settings files load as before.

![HOD-7 left alone: before, then with a palm out in the rain, and shaking out its hopper](docs/img/idle_acts.jpg)

## [0.42.0] - 2026-12-30

The base shows what your work brings: the furnace heats up as you unload, Watts fly to your counter, and new machines are put together in front of you. A line on the HUD names the upgrade you work toward.

- **Added:** unloading on the beat heats up the Reclaimer. Each press in a row brings more fire, more sparks and a faster ram, and the throat of the Drop-off machine glows along. A whole load on the beat ends in a flame from the chimney. A miss lets out steam, and the heat is gone. The bonus and the unloading speed are the same as before.
- **Added:** a new machine is put together in its bay. The Compound screen closes after a purchase, and the parts drop in with dust and sparks until the light turns green. With one player, the camera flies there and back, and any button skips it after the first second. In split screen, the camera stays with the players. The machine takes scrap from the moment you pay.
- **Added:** a line under your Watts names the upgrade you work toward, with a bar that fills as you earn. It reads "Ready" when you can buy the upgrade. Pin the one you want in the upgrade web with Y or P, or the game picks the cheapest. It replaces the count of ready upgrades. In split screen, both players share one pin.
- **Changed:** on a controller, hold Y in the upgrade web for Rewire as before. A short tap now pins.
- **Changed:** the Compound screen has one row per machine, with larger text. Before you build a machine, its row shows the price, in red if you are short of something. Afterwards it shows the input, the batch, the rack and the lanes that feed the machine. The setting of a lane is hidden until its machine is built. Prices and rules are the same as before.
- **Added:** Watts fly from the Reclaimer to your counter as amber sparks, and "+N W" adds up beside the total. The counter pops when you reach 10, 100, 1000 and so on. You see the sparks within 30 m of the Reclaimer. The amounts, and the moment they are paid, are the same as before.
- **Changed:** the save holds the pinned upgrade. Older saves load as before.

![The Foundry is put together in its bay: the parts fall in, sparks fly, and the light turns green](docs/img/machine_arrival.jpg)

## [0.41.0] - 2026-12-30

HOD-7 and the world around it react more: the robot shows a full hopper, its thrusters burn, a songbird may visit, and helper robots celebrate a restored district.

- **Added:** you can see and hear a full hopper. When it fills, the load hops, a horn sounds, the exhausts puff and the controller rumbles. While it is full, the tail lights blink amber, the top pieces rock as you walk, and the home icon on the compass pulses. How much fits is the same as before.
- **Added:** a songbird may land on HOD-7. Stand still for 6 seconds on ground that is at least half healed, and a robin or goldfinch may fly over, sit on the robot and sing. It stays up to 24 seconds, and rides along for a while if you walk slowly. A punch, a jump or a dash scares it away. It comes only in third person, at most once every 90 seconds, and pays nothing.
- **Changed:** Burst Thrusters burn. A dash has two flames, a trail of embers, scorched ground, a wider view, rumble and a sound of its own. A dash that is not ready, or that the battery cannot power, sputters. Speed, damage, battery cost and cooldown are the same as before.
- **Changed:** a dash throws light trash to the sides instead of ahead of you, and a little harder.
- **Changed:** the first lessons follow what you do. The first delivery that pays ends the lessons on collecting and carrying, even if the hopper was not full. The lesson on upgrades comes as soon as you have 8 Watts and no upgrade yet. A finished lesson shows a green check mark for a moment.
- **Added:** two hints that show once: the survey after 25 broken pieces, and the dive punch when you first stand on a pile. They do not appear if you already used the move, or in older saves.
- **Added:** helper robots within 40 m celebrate for 3 seconds when a district is restored, and for half a second when it reaches 25, 50 and 75%. Each type has its own move, and together they chirp a tune. Then they continue their work where they stopped.

![A dash with Burst Thrusters, with the flames and the trail of embers](docs/img/dash.jpg)

## [0.40.0] - 2026-12-30

The big moments are bigger: wrecks burst apart, a restored district sends its scrap home, and the music makes room for both.

- **Changed:** the music dips for a moment when something big happens near you: hard slams and dive punches, explosions, restored districts, and breaks of the biggest wrecks. While the game is paused, the music is muffled and the ambience is quieter. Settings opens the sound again, so you can hear the volumes you set.
- **Changed:** quick pickups still climb in pitch, and then play a repeating phrase of ten notes, with a soft chord every 15 pickups.
- **Added:** you can feel a low battery. Below 30%, the edge of the view pulses amber with a heartbeat, and the headlamp flickers, faster as the power runs out. A charging ring or a Relay Pad wipes the glow away. "Camera shake" scales the flicker, and "battery never runs out" turns all of it off. The battery itself works as before.
- **Changed:** when you restore a district, the scrap that still lies there flies to the Drop-off machine by itself, and a line shows how much came home. The price is the same, and it rides the conveyor like any other load, so a large harvest pays out over a few minutes. Scrap you lost in your last shutdown stays where it is.
- **Added:** the biggest trash, such as cars, buses and collapsed walls, bursts apart when it breaks. Panels fly, dust rolls out, and a scorch mark or dust stays on the ground for 8 seconds. The name of the wreck and its scrap show for a moment, unless "damage numbers" is off. The scrap and Watts are the same as before.
- **Added:** a large progress bar for the district you are in, which moves with every break and shows tenths of a percent. From 80%, it glows green and says "Life returns at 90%". After 6 seconds without progress, it folds into the small row.
- **Changed:** the small district bars now run from 0 to 100% with a mark at 90%, as on the city map. Before, they were full at 90%.

![A crushed car stack just after the last punch, before and after this version](docs/img/wreck_burst.jpg)

## v0.39.0

The base is now one line: a new Drop-off machine at one end, the Reclaimer at the other, and a conveyor between them.

- **Added:** the Drop-off machine, where you now unload. It has the steel plate, the charging ring and the timed presses that the Reclaimer had. Helper robots deliver to a tray beside it.
- **Changed:** scrap rides a conveyor past the sorting stations and the machines into the Reclaimer. It becomes Watts only there, so the first payout of a delivery comes about 5 seconds later. Prices are the same, and leaving the city pays for what is still on the belt.
- **Changed:** blocks burn at the two lit hearths beside the Reclaimer, and no longer on the steel plate.
- **Added:** three free bays along the conveyor, for machines to come.
- **Added:** every third punch that lands in a row is an overhand haymaker, in third and first person. It looks, sounds and feels heavier, but has the same damage, timing and battery cost.
- **Changed:** when you look down in third person, the camera moves aside and slightly up, so HOD-7 does not cover the target or its name. Where a wall or a tall pile leaves no room, it stays closer to its usual place.
- **Changed:** helper robots keep out of the view. Haulers wait beside and above the camera, robots on the ground steer around the line between it and HOD-7, and what is still in the way fades to 25%. In split screen, it fades only for the player whose view it blocks.
- **Added:** a card after Continue shows the Watts your city gathered while you were away, and how much of the city is restored. The amount is the same as before.
- **Changed:** the save format is the same, and older saves load as before. Scrap on the belt is saved too. A bundle of scrap that would lie inside a machine is moved beside the base.

![The new base: the Drop-off machine, the conveyor and the Reclaimer at the end](docs/img/yard.jpg)

## v0.38.0

The last step of the Recycling Compound: Cores now also buy a better OS for HOD-7, which runs the sorting line and the helper robots.

- **Added:** four tiers of the OS. The first is free, and the others cost 2, 4 and 6 Cores. Install them in the middle of the upgrade web or on the Compound screen. An installed tier stays, also after Rewire.
- **Added:** you can assemble a Core from 12 Chips on the Compound screen, once the Disassembler is built. Restored districts give Cores as before: 1 each, and 2 more for the whole city.
- **Balance:** the stations of the sorting line catch 60% with OS 1, 70% with OS 2, 80% with OS 3 and 90% with OS 4. More scrap reaches the machines, so they make more blocks and Chips, and fewer Watts are paid at once. The price of scrap and what blocks pay are unchanged.
- **Balance:** the upgrades of the Swarm branch now need a newer OS for their higher ranks. OS 1 allows about half of the ranks, OS 2 70%, OS 3 85% and OS 4 all. Picker Bots, for example, stop at 3, 4, 5 and 6. No other branch is limited, and all prices are the same as before.
- **Added:** the overlay says when the next OS can be installed, and counts it as a ready upgrade. The upgrade web marks robots that wait for it with a lock.
- **Changed:** the Compound screen shows your Cores, and no longer lists the pick station, which has no use.
- **Changed:** the save holds the OS. Older saves keep their Cores, robots, upgrades and machines. They start with the lowest OS that allows the ranks they already have, so nothing is lost, even after Rewire.

![The OS in the middle of the upgrade web](docs/img/os.jpg)

## v0.37.0

Chips: a second currency, found in electronics, that builds helper robots and machines.

- **Added:** Chips lie in the circuits you break. The first comes after 20 units of circuits, and then one after every 60, whoever breaks them. What sinks into the ground of a restored district gives none.
- **Added:** the Disassembler makes 1 Chip with each crate of parts, on top of the Watts in the crate. Crates that were made before this version give none.
- **Balance:** helper robots now cost Chips besides Watts. Each rank of Picker Bots costs 1 Chip times the rank, Breaker Bots and Sower Bots 2, and Hauler Drones 4. Doctrine: Hive costs 10. All other upgrades cost the same as before.
- **Balance:** four machines now cost Chips besides Watts: the Disassembler 3, the Foundry 4, the Shredder 6 and the Glass Furnace 8. The Composter still costs only Watts. The price of scrap and what blocks pay are unchanged.
- **Added:** the overlay, the upgrade screen and the Compound screen show your Chips. Prices show what is missing: Watts, Chips or both. A find has its own sound, light and message, and the first one is explained.
- **Changed:** Rewire gives back all Chips of the robots, as it does with Cores.
- **Changed:** the save holds your Chips. Older saves start with none, and keep every robot and machine they have.

![A Chip found in a broken computer](docs/img/chips.jpg)

## v0.36.0

Blocks burn, and the other four machines of the Recycling Compound arrive.

- **Added:** you can burn blocks. Look at the rack of a machine and press Interact to take one, carry it to the steel plate, and press Interact or punch to throw it into the Reclaimer. Anywhere else, the same buttons send the block back to its rack. In co-op, each player carries a block of their own.
- **Added:** the Foundry (800 W) turns steel and non-ferrous metal into ingots, the Shredder (1,400 W) polymers into bales, the Glass Furnace (2,200 W) glass into glass blocks, and the Disassembler (3,200 W) e-waste into crates of parts. They stand behind the sorting line, and their racks are below the belt, on the side of the steel plate.
- **Added:** the Compound screen builds all five machines and shows the input, batch, blocks and Watts of each.
- **Balance:** a block pays exactly the Watts that were locked when its scrap entered the machine. Waiting for the next shift does not raise them, and no setting of a lane pays more than Burn. Only the Composter makes biogas: a quarter of the Watts comes from it and the rest from the brick, so a Composter no longer costs you income once you burn its bricks.
- **Changed:** the gates of the steel, non-ferrous, polymer, glass and e-waste lanes open to the back of the line, where their machines stand.
- **Changed:** a block in the hands still counts as lying on its rack until it burns, so quitting, travelling or shutting down never loses it. Saves from v0.35 and before load as they are, and bricks made there can be burned.

![The five machines beside the sorting line, with blocks on their racks](docs/img/machines.jpg)

## v0.35.0

The first machine you can build: the Composter-Digester. It turns organics into solid compost bricks.

- **Added:** the Composter, for 400 W on the Compound screen. It stands between the sorting line and the Reclaimer, with a turning drum, a gas dome, a light and a rack.
- **Added:** compost bricks. The Composter takes organics as the lane is set (Burn, Half or Machine), and turns 20 units into a brick in 20 seconds. Up to 120 units wait at its input, and 12 bricks fit on the rack.
- **Added:** the Compound screen shows the input, the running batch, the bricks and the Watts they keep.
- **Balance:** scrap keeps the price of the moment it enters the Composter. When a batch is done, biogas pays 25% of that price, and the brick keeps the other 75%. Bricks cannot be burned yet, so for now the Composter lowers your income while its rack fills. Without it, or with the lane on Burn, you earn exactly as many Watts as before.
- **Changed:** the gate of the organics opens once the Composter is built. It shuts when the input or the rack is full, and all organics then burn for full Watts.
- **Changed:** the save holds the Composter with its scrap, batch and bricks, which come along to other cities and shifts. Older saves load as before.

![The Composter beside the sorting line, with bricks on its rack](docs/img/composter.jpg)

## v0.34.0

The sorting line gets its stations and settings. There are still no machines, so it earns exactly as many Watts as before.

- **Added:** a lane for each kind of scrap, set to Burn, Half or Machine. Half is the default. The settings are saved, and older saves start with Half.
- **Added:** the Compound screen, with the stations, their capture rates, the settings, the machines, and how many of the Watts burn. Open it with Interact at the lit desk by the intake of the line, or from the pause menu. It stops the game for both players in co-op, who share the settings.
- **Added:** metals are sorted into steel (80%) and non-ferrous (20%), and circuits are called e-waste on the line. What you collect and carry stays the same.
- **Changed:** a station catches 60% of its scrap. What it misses burns for full Watts, as does all that a machine cannot take.
- **Changed:** on the belt, a piece shines in the colour of its station once it is caught. Each lane has its own gate in that colour. Its lamp is green when open, red when the machine is full, amber when set to Burn, and dark without a machine.

![The Compound screen](docs/img/compound.jpg)

## v0.33.0

First step of the Recycling Compound. It earns exactly as many Watts as before.

- **Fixed:** "Save and quit to title" and closing the window no longer lose scrap. What the press holds is paid, and what the robots and bots carry waits in a glowing bundle where they stood, as when you travel.
- **Fixed:** an autosave now also keeps the scrap in hoppers, in the air and in the press, so a crash after it does not lose them.
- **Fixed:** travelling keeps an armful that is still flying to the press, and what the bots carry.
- **Added:** a sorting line beside the Reclaimer. What you, your bots and the Relay Pads deliver rides past seven stations. All of it still goes to the Reclaimer.
- **Added:** `sorters.json` and `machines.json`, which describe the stations and the machines to come. The numbers for the machines are a first draft, and nothing uses them yet.
- **Added:** a `compound` entry in the save. Older saves load as before.

![The sorting line to the left of the Reclaimer](docs/img/sorter.jpg)

## v0.32.0

The baseline for this file: Portland is playable, alone or in split screen, with upgrades, helper bots, later shifts, the journal and photo mode.

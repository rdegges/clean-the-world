# Decisions

Why the project is built the way it is. The [decision log](#decision-log) lists every decision with its date. The sections before it explain the larger ones, newest first. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts work.

## One continuous Portland

The plan is in [docs/design/continuous-portland.md](docs/design/continuous-portland.md). The city, its trash, the truck and the new saves are in the game. Robot crews, cranes, more trucks and the landmarks of each district come next.

**Saves from before the large map reset.** They come from test versions only. A conversion would need code and tests for a format that nobody else uses, and the five old districts do not fit into a city of true scale. The save gets a new schema number, and an older file starts a new game.

**A save names trash by its place in the world, not by its number in a list.** Today, one more item anywhere moves all numbers after it, so each change to the city risks every save. The new name is a cell of 32 m counted from a fixed point on Earth, a patch of trash, and a slot in that patch. A touched cell remembers its patch, and slots are never used again. So the map can grow, chunks can change their size, and districts can be added, while saves stay valid.

**OpenStreetMap numbers are not used as names.** They change when somebody edits the map there.

**A district is restored when its hearts are 90 % clean.** Hearts are its four to six main places, such as a square or a large crossing. Trash is dense almost everywhere, about 50 million items by estimate, so "clear 90 % of everything" can never be done. The rest of the trash goes with the healing, and until then it still pays and blocks streets.

**Progression grows with the map.** The work for one district grows about four times from the base to the edge, and the time for it stays about one hour. This comes from wider tools, crews, cranes and trucks, and not from harder punches: the damage of today's full tree is already enough for most of the city. The upgrade web gets two outer rings and a sixth branch, Fleet. The toughness of a thing is the same in the whole city, so that a stronger robot also feels stronger. Far districts have larger things instead.

**All processing happens at one base.** Trucks bring the scrap, first by hand and later by themselves. A place to unload in each district would make the base and the way there unimportant. That is why Relay Pads will no longer unload.

## A larger base around a court

**The line turns a corner.** The base was to feel like a place, with larger machines and a longer conveyor. A straight line had no room to grow: a tree stands 13 m behind the middle of the base, and trash begins there. So after the last bay the belt turns to the east and climbs to the Reclaimer. That doubles it to about 23 m, and the bend encloses a court. From there you see the whole line at once: the Drop-off machine, the bays, the belt and the fire of the Reclaimer.

**One number makes the machines larger.** The Drop-off machine, the Reclaimer, the five machines, their blocks and the cross-section of the belt stand at 1.4 times the size of their models (`Yard.SIZE`). Their scripts still count in the space of the model, so a new machine is built like the others and fits its bay. The charging ring grows by the same factor, from 5 to 7 m.

**The belt runs faster, so that the longer ride costs little.** At 3.3 m/s instead of 2.2 m/s, scrap reaches the Reclaimer after about 7 seconds instead of 5. Prices do not change.

**The trash does not move.** Saves name each piece of trash by its number, and any change to where trash may lie would give all of them new numbers. The base therefore covers only ground that is free in every one of the first eight shifts, and is still built after the trash. The charging ring may reach over loose trash at its north edge.

**The court is only scenery** (`world/court.gd`): a cabin, masts with lamps, a fence and bales. It has walls but no function, and all of it but the bales is one mesh.

## Drop-off machine and yard

**The base is a line: Drop-off, Conveyor, Sorter and machines, Reclaimer.** Until v0.38 you unloaded into the Reclaimer, and the sorting line stood beside it. The machine that burns scrap was therefore both the first and the last stop. Now each part has one job, and scrap passes them in this order:

1. The **Drop-off machine** (`world/dropoff.gd`) takes scrap in. It has the steel plate, the charging ring, the rhythm of the presses and the tray of the helper robots.
2. The **conveyor** (`world/sort_belt.gd`) is the spine of the yard. It carries the scrap past everything else.
3. The **sorting stations and machines** (`world/compound.gd`, `world/plant.gd`) stand along it and take their share.
4. The **Reclaimer** (`world/reclaimer.gd`) stands at the end. It burns the rest, and the blocks, for Watts.

**The rest has to ride before it burns.** Scrap reaches the Reclaimer about 7 seconds after it lands on the belt (`SortBelt.RIDE`), and only then becomes Watts. Before, the belt was decoration and the Watts did not wait for it. The machines take their share at the Drop-off machine already, because the books are simpler that way: `Compound.route()` divides a delivery once.

**Leaving never costs what is on the belt.** `Compound.queue` still counts all scrap that is bound for the Reclaimer, on the belt or in front of it. So the save format did not change. After loading, that scrap waits at the Reclaimer.

**The yard is data.** `data/yard.json` has eight bays, four on each side of the belt, and the place of each station. Five bays have a machine and three are free, with a sign. A new machine needs these four things, and nothing else has to move:

1. Its entry in `data/machines.json`, and the name of its product in `Data.BLOCKS`.
2. A gate that feeds it, in `data/sorters.json`. The Pick station is still free for this.
3. Its id in a free bay in `data/yard.json`, beside that station.
4. A script `scripts/world/<id>.gd` that extends `Plant`. The belt loads it by its name.

A Greenhouse, for example, would take organics at one of the last bays. `Yard.problems()` finds a machine without a bay, bays that overlap, and a gate too far from its machine. The game checks this when it starts, and `tools/smoke` checks the Greenhouse example.

**Blocks burn at the Reclaimer, not at the Drop-off machine.** It has a hearth on each side of the belt, so nobody has to walk around the line. The hearths light up while someone carries a block.

**Old saves fit.** The yard stands where trash was never placed, and it is built after the trash, so the layout of every city is the same as before. Scrap that lay where a machine now stands is moved beside the yard when the city loads.

## Recycling Compound (since v0.33)

**One drop-off, and a sorter that does the rest.** You unload at one steel plate, and a belt splits the load by material. Nobody has to sort a hopper by hand or walk from machine to machine. The idea comes from the game SCRAPSCRAP, together with the loop it leads to: machines turn sorted scrap into solid blocks that you can see and move.

**The compound comes in steps.** v0.33 has the sorter, the data and the save entry. v0.34 adds the stations and the settings of the lanes. v0.35 adds the first machine, the Composter, and its bricks. v0.36 adds the other four machines, and burning blocks in the Reclaimer. v0.37 adds Chips. v0.38 adds the OS that Cores pay for, which completes it.

**Five materials outside, six streams on the belt.** Metals become 80% steel and 20% non-ferrous at the sorter, and circuits become e-waste. The trash catalogue cannot tell steel from aluminium, and hoppers, bots, bundles and saves all count five materials. Splitting at the sorter leaves them, and the trash in old saves, as they are.

**Stations miss some scrap.** Each catches 60% at first, and up to 90% with a newer OS. What they miss is never lost, it burns for full Watts.

**Three settings instead of sliders.** Burn, Half and Machine can be told apart at a glance and chosen with the D-pad. The desk uses Interact, because no button of the controller is free.

**Guardrails for the economy.**

- `Game.unit_value()` stays the only price of scrap. The sorter adds no price of its own.
- No setting of a lane pays more Watts than Burn.
- A machine that is full or not built never blocks the line. Its share goes on to the Reclaimer for the usual Watts.
- Scrap keeps the price of the moment it enters a machine. Without this, scrap from the first shift could wait in a machine and be worth six times as much in the second.
- The biogas of a batch and the Watts in its block add up to that price, never to more. Only the Composter makes biogas, so the blocks of the other machines keep all of it.
- A block pays the Watts it keeps and nothing on top: no beat bonus, and no upgrade or shift bought since.
- What a machine has taken is not paid back, not even from a batch that is half done.
- No unit is lost or counted twice: not on the belt, in a full machine, or on the way through a save.
- `tools/smoke` checks these rules. A step that changes the balance must say so in the changelog.

**The pieces on the belt are only for show.** `Compound` keeps the real amounts and how long each load still rides, and `SortBelt` draws them. It reuses 48 meshes without physics bodies, apart from the 900 pieces of loose scrap, and stands still when no player is near. This protects the 1080p60 target in [docs/STEAM_MACHINE.md](docs/STEAM_MACHINE.md).

**The machines have no bodies either.** You can walk through them. They stand in the bays on both sides of the belt, where trash is never placed. Their racks are on the outer side, so you can reach them without crossing the belt.

**A block is carried by hand, one at a time.** It uses Interact and punch like the trash you pick up, because no button of the controller is free. Unlike trash it cannot be left lying around. Anywhere but at the Reclaimer it goes back to its rack, so there are no lost blocks to find, save or draw.

**A block belongs to its rack until it burns.** `Compound` only notes which blocks are in the hands of a robot, and the save does not know about it. Quitting, travelling, a shutdown or a crash on the way to the fire puts the block back, and the save format stays that of v0.35. The place on the rack stays taken meanwhile, so a block can always go back.

**Prices of the machines rise from 400 to 3,200 W.** Each costs at most twice as much as the one before. They are a first draft, like the rest of the balance.

**Chips are for things that work on their own.** Helper robots and machines cost Chips besides Watts, and since v0.38 a Core can be assembled from them. Nothing else costs Chips. This gives e-waste a purpose of its own, like the floppy disks in SCRAPSCRAP. Chips cannot be sold or bought, so they are no way around `Game.unit_value()`.

**Chips in the city come from a counter, not from luck.** Every 60 units of circuits that break hold one. A find is still a surprise, because the counter is not shown, but nobody can have bad luck, and loading a save changes nothing. Bots and explosions count too, or a Breaker Bot would use up Chips that its owner could have found.

**Chips can never lock a save.** All that follows from these rules, and `tools/smoke` checks it:

- Packed scrap holds circuits too, so cleaning anywhere brings Chips in the end. The first is due after 20 units, which lie within about 50 pieces of the base.
- The first Picker Bot costs 1 Chip. The Composter and all upgrades that build no robot cost none.
- Whoever spends all Chips finds more. Portland holds about 80, and every shift buries it again.

**The Disassembler costs the most Watts and the fewest Chips.** It is the way to more Chips, so its price must not stand in its way. All robots and machines together cost 154 Chips, about twice what Portland holds, so the line has to make the rest.

**A Chip comes on top of the crate.** The crate keeps all its Watts. What limits Chips is the e-waste, 25 seconds a batch, and the rack: 12 crates that nobody burns stop the machine.

**Old saves pay nothing later.** Robots and machines from before v0.37 stay, without a debt and without a gift of Chips. Rewire pays Chips back for old robots too, so that they can be bought again.

**Cores open tiers, they do not buy strength.** Watts pay for ranks and Chips for things that work on their own. A Core opens something new: a special upgrade, as before, or the next tier of the OS. The idea comes from the RAM and the Scrap OS updates of SCRAPSCRAP. Cores were in the game already, so there is no fourth currency.

**The OS has four tiers, for 0, 2, 4 and 6 Cores.** One clean city gives 7 Cores, enough for the second and the third tier, or for special upgrades instead. That choice is intended. The prices are a first draft.

**Each tier does two things.** All stations catch 10% more, so the whole line gets better at once, and the robots of the Swarm branch may have more ranks. The limits are a share of the ranks each upgrade has anyway (`Data.OS_TIERS`). There are no ranks beyond those of v0.37, because each needs a part on the robots, and more robots would put the 1080p60 target at risk.

**A newer OS adds no price.** It moves scrap from the fire to the machines, which keep its Watts in blocks. So a player who never burns blocks earns less with a newer OS, and can set the lanes to Burn. What a newer OS brings is Chips and stored blocks.

**A Core can be assembled from 12 Chips.** A district is a big step, and this gives the Compound a way of its own to the next tier. 12 Chips are 5 minutes of the Disassembler. It works in one direction only, and no Watts are involved.

**Assembling needs the Disassembler.** Otherwise somebody could turn the Chips for that machine into Cores.

**The OS can never lock a save.** `tools/smoke` checks these rules:

- Districts give Cores and need no OS. Every shift brings more of them, and the Disassembler alone leads to the newest OS too.
- Every upgrade can be started with OS 1, and the limits of OS 1 are high enough for all that other upgrades ask for.
- Rewire gives back the Cores of upgrades but not of the OS, so it never closes a tier.

**Old saves get the OS that their robots need.** With OS 1, a player with six Picker Bots would keep them, but could not buy them again after Rewire. All others start with OS 1. This gives some players Cores for free, which is better than taking robots away.

**The OS lies in the middle of the upgrade web.** The place was empty, the D-pad gets there from every branch, and it needs no new button. The Compound screen has it too, because the capture rates are shown there.

**The line is built after the trash.** Trash is placed from a seed and avoids what already stands there. Anything built earlier would move it, and old saves would clear the wrong items.

## Decision log

One entry for each decision, oldest first. Dates are in UTC, as in the [changelog](CHANGELOG.md). Up to v0.43.0, they are the day the change was merged or released. The sections above explain the base and the compound in detail.

- **December 28, 2026 -- Make all assets by code.** Models, textures, music and sound come from scripts in `tools/`, so there is no third-party art to license.
- **December 28, 2026 -- Run the toolchain in a container.** Docker or Podman and Python 3 are enough to build and test.
- **December 28, 2026 -- Keep trash as plain data, not nodes.** A city holds thousands of items, about 23,000 in Portland today. MultiMeshes draw them, and since v0.4.0 only what falls becomes a rigid body.
- **December 29, 2026 -- Make native 1080p60 on Ultra on the Steam Machine the performance bar.** It is stricter than Valve's compatibility baseline. A result on another GPU does not count, so the package has a benchmark to run on the device ([docs/STEAM_MACHINE.md](docs/STEAM_MACHINE.md)).
- **December 29, 2026 -- Share one save between solo and split screen.** Watts, Cores and upgrades belong to both players, so they can continue a city together and go on alone later. Each robot keeps its own battery, hopper and camera.
- **December 29, 2026 -- Keep time capsules out of the list of trash.** A save names trash by its number. With capsules in that list, old saves would clear the wrong items.
- **December 29, 2026 -- Bury a copy of the city for later shifts, and never the restored one.** A restored Portland left nothing to do. A second shift gives a reason to go on, and the city the player restored first stays restored.
- **December 29, 2026 -- Keep real amounts and show apart.** `CityWorld` and `Player` keep the books, and the effects only follow them, so a dropped effect never costs the player anything. The date is when this was written down. The decision is older.
- **December 29, 2026 -- Unload in one place, and let a line sort the scrap.** Nobody has to sort a hopper by hand or walk from machine to machine. The compound comes in steps, from v0.33 to v0.38.
- **December 29, 2026 -- Build the base after the trash.** Trash is placed from a seed and avoids what already stands there. Anything built earlier would move it, and old saves would clear the wrong items.
- **December 29, 2026 -- Give each lane three settings: Burn, Half and Machine.** Unlike sliders, they can be told apart at a glance and chosen with the D-pad. None pays more Watts than Burn.
- **December 30, 2026 -- Lock the price of scrap when it enters a machine.** Otherwise scrap from the first shift could wait in a machine and be worth six times as much in the second.
- **December 30, 2026 -- Carry blocks by hand, one at a time.** It uses Interact and punch, because no button of the controller is free. A block belongs to its rack until it burns, so none can be lost.
- **December 30, 2026 -- Add Chips for robots and machines, and count them out instead of rolling dice.** They give e-waste a purpose of its own. With a counter, nobody has bad luck, and loading a save changes nothing.
- **December 30, 2026 -- Let Cores open tiers of an OS instead of selling strength.** Watts pay for ranks, and Chips for things that work on their own. Cores were in the game already, so there is no fourth currency.
- **December 30, 2026 -- Lay the base out as a line, with a Drop-off machine at one end and the Reclaimer at the other.** The Reclaimer was both the first and the last stop. Now each part has one job, and a new machine needs only a free bay in `data/yard.json`.
- **December 30, 2026 -- Set the version in a pull request of its own when a release holds several changes.** Until v0.38, the pull request of a feature set it. The five changes of v0.39 were made side by side, so the version and the changelog came after them.
- **December 30, 2026 -- Build one continuous Portland at true scale.** Randall chose the full city now, with Mount Tabor and St. Johns from the start, and not a smaller map that grows later. It streams in chunks with levels of detail, so a frame costs what is near the player and not what is in the city. [#92](https://github.com/rdegges/clean-the-world/pull/92) has the plan. The city, its trash, the truck and the new saves are in the game. Robot crews, cranes, more trucks and the landmarks of each district come next.
- **December 30, 2026 -- Make trash dense nearly everywhere, but not uniform.** It varies by neighborhood, and each area keeps its own look under it, so the map stays unique while there is work to do. This replaces the first idea of cleanup sites with light litter between them.
- **December 30, 2026 -- Keep one base in the middle of the city, and bring scrap to it with trucks.** All big machines and all processing are there, and districts get no depots. Today, Relay Pads in restored districts still take scrap. You unlock garbage and salvage trucks, drive them by hand first, and automate them later through skills.
- **December 30, 2026 -- Name cleared trash by its place in the world, and let old saves reset.** An ID is stable and anchored to the world, for example a chunk ID with a deterministic seed, or an OpenStreetMap feature or street. The plan in [#92](https://github.com/rdegges/clean-the-world/pull/92) sets the exact form. Then a larger map, other streaming or new districts never break a save again. Saves from before come only from tests, so there is no backward compatibility and no migration. A new version of the save schema marks the reset.
- **December 30, 2026 -- Take the geography from OpenStreetMap.** At true scale, the real street plan is the level, and drawing it by hand is not practical. The data is under the ODbL, so the title screen, the README and `THIRD_PARTY.md` credit it once it is in the game.
- **December 30, 2026 -- Let the benchmark tool copy test builds to the Steam Machine.** Only results from the device count. The builds go into a folder of their own, away from the installed game.
- **December 30, 2026 -- Keep split-screen players within 300 m of each other.** Two players far apart could double what the game has to stream.
- **December 31, 2026 -- Restore a district when its hearts are 90 % clean.** Hearts are its four to six main places. The plan expects about 50 million pieces of trash, so "clear 90 % of everything" could never be done. The healing takes the rest along.
- **December 31, 2026 -- Scale progression up with the map.** Deeper upgrade trees, wider tools, robot crews, cranes, and more tiers of trucks and automation. The work for one district grows about four times from the base to the edge, and the time for it stays about one hour.
- **December 31, 2026 -- Make the base larger, and turn the line around a court.** The base should feel like a place, not a row of machines. A straight line had no room to grow, and the trash must not move because old saves name it by number.
- **December 31, 2026 -- Give everybody the large Portland before its landmarks are built.** Randall asked for the map as a release as soon as it can be played. The plan had it behind a switch until seven districts had their landmarks. Those now come in later releases. The first Fleet upgrades come with the city, because the truck needs a reason to grow.
- **December 31, 2026 -- Put the baked city into every package.** It is 1 GB, so a download grows from 160 MB to about 1.1 GB. The bake takes a minute and needs Python, so the game cannot make it at its first start.
- **December 31, 2026 -- Power the cranes with Watts, and let them make nothing.** Chips and Cores already pay for things that only they can buy, and a new resource would need its own source. Watts are what the player has more and more of. A crane takes real trash out of its circle and pays nothing for breaking it: its scrap is worth something only at the Drop-off machine. It leaves the hearts of a district alone from 85 % on, so it cannot restore one by itself.
- **December 31, 2026 -- Limit a crane by its pile.** It holds 240 scrap, a little less than the first truck (280), and fills in about 12 minutes. So a crane is worth a trip with the truck now and then, and it does not replace play. It does not work while the game is closed. The first one costs 1,500 W, and each further one 1.9 times as much, so that eight cranes last for the whole game. To steer a crane from its cab, and the crane upgrades in Fleet, come later.

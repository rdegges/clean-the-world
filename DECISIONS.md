# Decisions

Why the project is built the way it is. Newest first. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts work.

## Recycling Compound (since v0.33)

**One drop-off, and a sorter that does the rest.** You unload at the same steel plate as always, and a belt splits the load by material. Nobody has to sort a hopper by hand or walk from machine to machine. The idea comes from the game SCRAPSCRAP, together with the loop it leads to: machines turn sorted scrap into solid blocks that you can see and move.

**The compound comes in steps.** v0.33 has the sorter, the data and the save entry. v0.34 adds the stations and the settings of the lanes. v0.35 adds the first machine, the Composter, and its bricks. v0.36 adds the other four machines, and burning blocks in the Reclaimer. v0.37 adds Chips.

**Five materials outside, six streams on the belt.** Metals become 80% steel and 20% non-ferrous at the sorter, and circuits become e-waste. The trash catalogue cannot tell steel from aluminium, and hoppers, bots, bundles and saves all count five materials. Splitting at the sorter leaves them, and the trash in old saves, as they are.

**Stations miss some scrap.** Each catches 60%, which leaves room for better stations later. What they miss is never lost, it burns for full Watts.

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

**The belt is only for show.** `Compound` keeps the real amounts, and `SortBelt` draws them. It reuses 48 meshes without physics bodies, apart from the 900 pieces of loose scrap, and stands still when no player is near. This protects the 1080p60 target in [docs/STEAM_MACHINE.md](docs/STEAM_MACHINE.md).

**The machines have no bodies either.** You can walk through them. They stand where trash is never placed: the Composter between the line and the Reclaimer, the others behind the line. Their racks are below the belt, on the side of the steel plate, so nobody has to walk around the line for a block.

**A block is carried by hand, one at a time.** It uses Interact and punch like the trash you pick up, because no button of the controller is free. Unlike trash it cannot be left lying around. Anywhere but on the steel plate it goes back to its rack, so there are no lost blocks to find, save or draw.

**A block belongs to its rack until it burns.** `Compound` only notes which blocks are in the hands of a robot, and the save does not know about it. Quitting, travelling, a shutdown or a crash on the way to the fire puts the block back, and the save format stays that of v0.35. The place on the rack stays taken meanwhile, so a block can always go back.

**Prices of the machines rise from 400 to 3,200 W.** Each costs at most twice as much as the one before. They are a first draft, like the rest of the balance.

**Chips are for things that work on their own.** Helper robots and machines cost Chips besides Watts, and nothing else does. This gives e-waste a purpose of its own, like the floppy disks in SCRAPSCRAP. Chips cannot be sold or bought, so they are no way around `Game.unit_value()`.

**Chips in the city come from a counter, not from luck.** Every 60 units of circuits that break hold one. A find is still a surprise, because the counter is not shown, but nobody can have bad luck, and loading a save changes nothing. Bots and explosions count too, or a Breaker Bot would use up Chips that its owner could have found.

**Chips can never lock a save.** All that follows from these rules, and `tools/smoke` checks it:

- Packed scrap holds circuits too, so cleaning anywhere brings Chips in the end. The first is due after 20 units, which lie within about 50 pieces of the Reclaimer.
- The first Picker Bot costs 1 Chip. The Composter and all upgrades that build no robot cost none.
- Whoever spends all Chips finds more. Portland holds about 80, and every shift buries it again.

**The Disassembler costs the most Watts and the fewest Chips.** It is the way to more Chips, so its price must not stand in its way. All robots and machines together cost 154 Chips, about twice what Portland holds, so the line has to make the rest.

**A Chip comes on top of the crate.** The crate keeps all its Watts. What limits Chips is the e-waste, 25 seconds a batch, and the rack: 12 crates that nobody burns stop the machine.

**Old saves pay nothing later.** Robots and machines from before v0.37 stay, without a debt and without a gift of Chips. Rewire pays Chips back for old robots too, so that they can be bought again.

**The line is built after the trash.** Trash is placed from a seed and avoids what already stands there. Anything built earlier would move it, and old saves would clear the wrong items.

## Earlier

**All assets are made by code.** Models, textures, music and sound come from scripts in `tools/`, so there is no third-party art to license.

**Trash is plain data, not nodes.** A city holds about 12,000 items. MultiMeshes draw them, and only what falls becomes a rigid body.

**Real amounts and show are separate.** `CityWorld` and `Player` keep the books, and the effects only follow them. A dropped effect never costs the player anything.

**The toolchain runs in a container.** Docker or Podman and Python 3 are enough to build and test.

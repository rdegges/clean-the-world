# Decisions

Why the project is built the way it is. Newest first. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts work.

## Recycling Compound (since v0.33)

**One drop-off, and a sorter that does the rest.** You unload at the same steel plate as always, and a belt splits the load by material. Nobody has to sort a hopper by hand or walk from machine to machine. The idea comes from the game SCRAPSCRAP, together with the loop it leads to: machines turn sorted scrap into solid blocks that you can see and move.

**The compound comes in steps.** v0.33 has the sorter, the data and the save entry. v0.34 adds the stations and the settings of the lanes. v0.35 adds the first machine, the Composter, and its bricks. Burning bricks comes next.

**Five materials outside, six streams on the belt.** Metals become 80% steel and 20% non-ferrous at the sorter, and circuits become e-waste. The trash catalogue cannot tell steel from aluminium, and hoppers, bots, bundles and saves all count five materials. Splitting at the sorter leaves them, and the trash in old saves, as they are.

**Stations miss some scrap.** Each catches 60%, which leaves room for better stations later. What they miss is never lost, it burns for full Watts.

**Three settings instead of sliders.** Burn, Half and Machine can be told apart at a glance and chosen with the D-pad. The desk uses Interact, because no button of the controller is free.

**Guardrails for the economy.**

- `Game.unit_value()` stays the only price of scrap. The sorter adds no price of its own.
- No setting of a lane pays more Watts than Burn.
- A machine that is full or not built never blocks the line. Its share goes on to the Reclaimer for the usual Watts.
- Scrap keeps the price of the moment it enters a machine. Without this, scrap from the first shift could wait in a machine and be worth six times as much in the second.
- The biogas of a batch and the Watts in its brick add up to that price, never to more.
- What a machine has taken is not paid back, not even from a batch that is half done.
- No unit is lost or counted twice: not on the belt, in a full machine, or on the way through a save.
- `tools/smoke` checks these rules. A step that changes the balance must say so in the changelog.

**The belt is only for show.** `Compound` keeps the real amounts, and `SortBelt` draws them. It reuses 48 meshes without physics bodies, apart from the 900 pieces of loose scrap, and stands still when no player is near. This protects the 1080p60 target in [docs/STEAM_MACHINE.md](docs/STEAM_MACHINE.md).

**The Composter has no bodies either.** You can walk through it. It stands where trash is never placed, between the line and the Reclaimer.

**The line is built after the trash.** Trash is placed from a seed and avoids what already stands there. Anything built earlier would move it, and old saves would clear the wrong items.

## Earlier

**All assets are made by code.** Models, textures, music and sound come from scripts in `tools/`, so there is no third-party art to license.

**Trash is plain data, not nodes.** A city holds about 12,000 items. MultiMeshes draw them, and only what falls becomes a rigid body.

**Real amounts and show are separate.** `CityWorld` and `Player` keep the books, and the effects only follow them. A dropped effect never costs the player anything.

**The toolchain runs in a container.** Docker or Podman and Python 3 are enough to build and test.

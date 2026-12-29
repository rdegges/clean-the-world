# Changelog

Notable changes per release. Older releases are on the [releases page](https://github.com/rdegges/clean-the-world/releases).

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

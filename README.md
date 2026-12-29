# Clean the World

You are one small robot in a city buried under garbage. Break it, haul it, press it into power, and build a better robot. As the trash goes, the city comes back: grass, blossom, blue water, animals.

Single-player, open source, made with [Godot](https://godotengine.org).

| Before | After |
|---|---|
| ![First person: both fists in front of a canyon of trash](docs/img/ruin.jpg) | ![The rebuilt robot in a green park with cherry blossom](docs/img/park.jpg) |

The robot grows with your upgrades:

![Five stages of the robot, from a small salvage unit to a horned giant](docs/img/robot.jpg)

## Status

**Early preview (v0.4).** One of six cities is playable: Portland, at Tom McCall Waterfront Park. Los Angeles, San Francisco, Miami, Washington D.C. and Hong Kong come next. Balance is a first draft.

## Play

1. Download the package for your system from [Releases](https://github.com/rdegges/clean-the-world/releases).
2. Extract it.
3. Start the program:
   - **Linux:** run `clean-the-world.x86_64` or `clean-the-world.arm64`.
   - **Steam Machine:** extract `steam-machine.tar.gz` and add `clean-the-world.x86_64` to Steam. Keep the adjacent PCK file in place. Run `./benchmark` from the extracted directory for the [native 1080p Ultra test](docs/STEAM_MACHINE.md).
   - **Windows:** run `clean-the-world.exe`. The file is not signed, so SmartScreen shows a warning.
   - **macOS:** open `Clean the World.app`. The app is not notarized. If macOS blocks it, go to System Settings, Privacy & Security, and select Open Anyway.

You need a GPU with Vulkan (Linux, Windows) or Metal (macOS). If the game is slow, open Settings and set Graphics to Low.

Your first battery lasts about 30 seconds. It charges inside the lit ring around the Reclaimer. To unload, stand still on the steel plate in front of it.

### Controls

| Action | Controller | Keyboard and mouse |
|---|---|---|
| Move, look | Sticks | WASD, mouse |
| Punch | RT | Left mouse button |
| Ground slam (hold) | RB | Right mouse button |
| Magnet cannon (hold) | LT | F |
| Survey pulse | LB | Q |
| Kinetic wave | Y | R |
| Interact | X | E |
| Jump, dash | A, B | Space, Ctrl |
| Sprint | L3 | Shift |
| First or third person | R3 | V |
| Camera distance | D-pad left, right | Wheel |
| Recall, map | D-pad up, down | B, M |
| Upgrades | View / Back | Tab |
| Pause | Menu | Esc |
| Menus: move, select, back | D-pad or left stick, A, B | Arrow keys, Enter, Esc |

Some actions need an upgrade first.

**Steam Controller, Steam Machine and Steam Deck:** add the game to Steam as a non-Steam game and start it from there. In Game Mode it always runs full screen. Steam Input then presents the controller as a standard gamepad. The *Gamepad with Camera Controls* template suits the right trackpad.

## Develop

Everything runs in a container, so you need only Docker or Podman and Python 3. The first command builds the image.

```sh
tools/import                       # import assets, show script errors
tools/smoke                        # end-to-end check, no display needed
tools/export "Linux x86_64"        # package into build/dist (no argument: every platform)
tools/direct build/shots portland wait:2 shot:start   # scripted run with screenshots
```

You can also open `game/` in Godot 4.8.

Models come from Python scripts in `tools/blender`, textures from `tools/textures`, music and sound from `tools/audio`. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts fit together.

## Licence

[MIT](LICENSE) for code and assets. The Barlow Condensed font and Godot Engine have their own licences: see [THIRD_PARTY.md](THIRD_PARTY.md).

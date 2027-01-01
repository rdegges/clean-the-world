# Map data of Portland

The base for the [continuous map](../../docs/design/continuous-portland.md). The game does not read these files. `tools/map/bake.py` builds the [streamed city](../../docs/STEAM_MACHINE.md#the-streamed-portland) from them.

| File | What it is | Source and licence |
|---|---|---|
| `streets.json.gz` | Streets, paths and steps | © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) |
| `land.json.gz` | Water, parks, woods, rails, land use | the same |
| `buildings.json.gz` | Outlines, floors and heights of buildings, without names | the same |
| `places.json.gz` | Names and borders of neighborhoods | the same |
| `height.png` | Height of the ground each 8 m, in steps of 1 cm from −50 m | USGS 3D Elevation Program, public domain |

The four `.json.gz` files are a database under the ODbL, not under the MIT licence of this repository. If you change and publish them, use the same licence and name the source.

The map is 14,848 m wide and 12,800 m high around latitude 45.5365, longitude −122.68. Coordinates are decimeters east and south of that point. A line starts with its first corner, and each other corner is the step from the one before it. `tools/map/portland.py` reads all of this in meters.

`tools/run python3 tools/map/import_osm.py` downloads everything again. `tools/run python3 tools/map/check.py map.jpg` checks it and draws this picture:

![The map data](../../docs/img/portland_map.jpg)

## Landmark geometry

The bake uses the building outlines above at all viewing distances. These extra details use [OpenStreetMap contributor data](https://www.openstreetmap.org/copyright) under ODbL 1.0, checked January 1, 2027. The materials, clock face, balconies and fountain shelves are artistic approximations. Building names stay out of the game.

- [Tanner Place](https://www.openstreetmap.org/way/156415912) has six floors and an open courtyard. [Jamison Square’s fountain](https://www.openstreetmap.org/node/1704927312) lies across NW Johnson Street.
- [Union Station](https://www.openstreetmap.org/way/156423744) uses the location and orientation of its [clock tower](https://www.openstreetmap.org/way/421660583). The tower height is approximate.
- [Moda Center](https://www.openstreetmap.org/way/24635906) has a 9.64 m curved roof within its 21.32 m height.
- The [convention center](https://www.openstreetmap.org/way/25667700) uses its [14 m hall](https://www.openstreetmap.org/way/450247885) and two 76.52 m glass tips ([northwest](https://www.openstreetmap.org/way/450247879), [southeast](https://www.openstreetmap.org/way/450247878)).

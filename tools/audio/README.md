# Audio

All music, sound effects and ambience are synthesised by the Python code in this directory. There are no samples, soundfonts or downloads. Random seeds are fixed, so a build gives the same sound each time.

## Regenerate

Run these commands from the repository root:

```sh
CTW_TIMEOUT=1700 tools/run python3 -B tools/audio/music.py    # all tracks, or names: portland_0 miami title
tools/run python3 -B tools/audio/sfx.py                       # all effects, or name prefixes: hit_ slam
tools/run python3 -B tools/audio/amb.py                       # all ambience, or names: surf birds
tools/run python3 -B tools/audio/check.py --pitch             # measure every file; compare harmony with the score
```

Output goes to `game/assets/audio/{music,sfx,amb}`. `check.py` exits with an error if a file is missing or out of range.

## Files

| File | Contents |
| --- | --- |
| `portland.py` | The title, the four Portland moods and the bridge: notes, form, dynamics. Run it to lint the harmony. |
| `film.py` | The players and the room for `portland.py`: felt piano, string sections, tempo map, pedal, mix. |
| `scores.py`, `music.py` | Notes and arrangements of the other five cities and the finale. `music.py` renders every track. |
| `theory.py` | Notation parser, voice leading, counterpoint. |
| `instruments.py` | Harp, drum and the older instruments that the other cities use. |
| `sfx.py`, `amb.py` | Sound effects and ambience loops. |
| `dsp.py` | Circular filters, reverb and tape, loudness, limiter, Ogg encoder. |

Set `CTW_AUDIO_OUT` to render to a different directory.

## Music in the game

Each city has four moods: `_0` ruin, `_1` ember, `_2` thaw, `_3` bloom. Only one mood plays at a time (`game/scripts/core/sfx.gd`). To change mood, the game waits for the start of a phrase, stops the old piece so that only its reverb rings, plays `<city>_bridge.ogg` if it exists, and then starts the new piece from its beginning.

`music.py` writes the phrase starts to `cues.json`. A track with no cues can change at each eighth of its length.

### Title and Portland

One theme (A-D-F, then down) and one group of players: felt piano, muted strings, harp, a low drum. Each piece is heard alone, so it has its own key, tempo and form. Each file starts with 0.6 s of room before the first beat.

| Track | Key | Tempo | Length | Form |
| --- | --- | --- | --- | --- |
| title | D minor, a view of D major | 49 to 63 | 168.8 s | Drone, piano alone, cello joins, strings, major, piano alone |
| portland_0 | D minor | 46 to 52 | 153.6 s | Pieces of the theme, silence, a drone that comes and goes |
| portland_1 | D minor, reaching F major | 53 to 63 | 147.5 s | A walking left hand; the second half of the theme is found |
| portland_2 | F major | 70 to 80 | 151.9 s | Running piano; theme in the cellos, then the violins |
| portland_3 | D major | 72 to 85 | 156.2 s | Full theme, a quiet middle, last statement in octaves |

### Other cities and the finale

The four files of a city have the same sample count, tempo and bar grid.

| Track | Key | Tempo | Form | Length | Theme and colour |
| --- | --- | --- | --- | --- | --- |
| los_angeles | E minor to G major | 61.7 | 32 bars, 3/4 | 93.31 s | Turning carousel waltz; detuned reed organ, surf, music box |
| san_francisco | C# minor to E major | 55.6 | 24 bars, 4/4 | 103.68 s | Wide E-B leap; foghorn brass, bowed cables |
| miami | F minor to A flat major | 77.1 | 32 bars, 4/4 | 99.65 s | Off-beat C-E flat-G; tape electric piano, slow pulse |
| washington_dc | G minor to B flat major | 60.7 | 24 bars, 4/4 | 94.92 s | Stepwise hymn; strings, distant drum heartbeat |
| hong_kong | B minor to D major, pentatonic | 80.0 | 32 bars, 4/4 | 96.00 s | Falling F#-E-D-B; plucked strings, neon synth |
| finale | C minor, C major, E flat major | 61.9 | 30 bars and tail | 124.42 s | Main theme transformed; does not loop |

## Godot

`sfx.gd` sets `loop` for music and ambience when it loads them, and for `servo_loop`, `magnet_loop` and `press_loop`.

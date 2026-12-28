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
| `scores.py` | The written music: chords, themes and fragments. Run it to lint the harmony. |
| `theory.py` | Notation parser, voice leading, counterpoint. |
| `instruments.py` | Felt piano, tape electric piano, plucked strings, bowed strings, choir, brass, organ, synth, drums. |
| `music.py` | Arrangement and mix for each track. |
| `sfx.py`, `amb.py` | Sound effects and ambience loops. |
| `dsp.py` | Circular filters, reverb and tape, loudness, limiter, Ogg encoder. |

## Music

Each city has four moods: `_0` ruin, `_1` ember, `_2` thaw, `_3` bloom. The four files of a city have the same sample count, tempo, rubato and bar grid. Start them together and crossfade between them at any time. Each bar has a dark chord and a light chord that share most of their notes, so a crossfade stays in tune.

| Track | Key | Tempo | Form | Length | Theme and colour |
| --- | --- | --- | --- | --- | --- |
| portland | D minor to F major | 57.8 | 24 bars, 4/4 | 99.65 s | Rising A-C-F reach; rain, felt piano, low cello |
| los_angeles | E minor to G major | 61.7 | 32 bars, 3/4 | 93.31 s | Turning carousel waltz; detuned reed organ, surf, music box |
| san_francisco | C# minor to E major | 55.6 | 24 bars, 4/4 | 103.68 s | Wide E-B leap; foghorn brass, bowed cables |
| miami | F minor to A flat major | 77.1 | 32 bars, 4/4 | 99.65 s | Off-beat C-E flat-G; tape electric piano, slow pulse |
| washington_dc | G minor to B flat major | 60.7 | 24 bars, 4/4 | 94.92 s | Stepwise hymn; strings, distant drum heartbeat |
| hong_kong | B minor to D major, pentatonic | 80.0 | 32 bars, 4/4 | 96.00 s | Falling F#-E-D-B; plucked strings, neon synth |
| title | C minor, brief C major | 55.6 | 24 bars, 4/4 | 103.68 s | Main theme |
| finale | C minor, C major, E flat major | 61.9 | 30 bars and tail | 124.42 s | Main theme transformed; does not loop |

## Godot

Set `loop` on for all music except `finale`, for all ambience, and for `servo_loop`, `magnet_loop` and `press_loop`.

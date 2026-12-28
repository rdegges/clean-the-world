"""All composed material. `dark` and `light` are two harmonisations of the same bars: each dark chord is
(almost) contained in its light partner, so any crossfade between moods stays consonant.
Notation: NOTE:beats, '|' = bar line, 'r' = rest, '.' = empty bar."""
from theory import line, chords, lint

SCORES = {
    "portland": dict(
        key="D minor -> F major", bpm=58, beats=4, bars=24, phrase=16,
        dark="Dm|Am|Dm|Dm|Am|Gm|Gm|Am| Dm|Am|Bb|Dm/A|Gm|Dm/F|Gm|C5| Dm|Am|Dm|Dm|Am|Gm|Gm|Am",
        light="Fadd9|C/E|Dm7|Bbmaj9|F/A|Bb|Gm7|C| Dm7|Am7|Bbmaj7|F/A|Gm7|Dm/F|Ebmaj7|C7sus4 C| Fadd9|C/E|Dm7|Bbmaj9|F/A|Bbmaj7|Gm7|Csus4 C",
        theme="""r:1 A4:1 C5:1 F5:1|E5:2.5 D5:.5 C5:1|D5:3 A4:1|C5:2 A4:2|r:1 A4:1 C5:1 G5:1|F5:2.5 E5:.5 D5:1|D5:1.5 F5:.5 Bb4:2|C5:1 G4:3|
                 F5:1.5 E5:.5 D5:1 A4:1|C5:1.5 D5:.5 E5:2|D5:1.5 C5:.5 Bb4:1 A4:1|C5:1 A4:3|Bb4:1 D5:1 G5:2|F5:1.5 E5:.5 F5:1 A5:1|G5:2 F5:1 D5:1|D5:1 F5:1 E5:2|
                 r:1 A4:1 C5:1 F5:1|E5:1.5 F5:.5 G5:2|D5:1 F5:1 A5:2|A5:1 G5:1 F5:2|r:1 C5:1 F5:1 A5:1|Bb5:2 A5:1 F5:1|G5:2 F5:1 D5:1|F5:1 E5:3""",
        frag="""r:1 A4:1 C5:2|.|.|r:2 A4:2|.|r:2 D4:2|.|.|r:1 A4:1 C5:1 F5:1|E5:4|.|.|.|r:2 D5:1 A4:1|.|.|r:1 A4:3|.|r:3 F4:1|E4:4|.|r:1 A4:1 C5:2|.|.""",
        ember="""r:1 A4:1 C5:1 F5:1|E5:2.5 D5:.5 C5:1|D5:4|.|r:1 A4:1 C5:1 G5:1|F5:4|.|r:2 C5:1 G4:1|.|.|D5:1.5 C5:.5 Bb4:1 A4:1|C5:1 A4:3|.|.|r:2 D5:2|E5:4|
                 r:1 A4:1 C5:1 F5:1|E5:2.5 D5:.5 C5:1|D5:4|.|r:1 C5:1 E5:1 A5:1|G5:4|.|r:2 E5:2"""),
    "los_angeles": dict(
        key="E minor -> G major", bpm=62, beats=3, bars=32, phrase=12,
        dark="Em|Bm|Em|Em|Bm|Am|D5|Bm| Em|Bm|Em|Em/B|Am|Em/G|Am|D5| Em|Bm|Em|Em|Bm|Am|D5|Bm| Em|D5|Bm|Em|Am|Em/B|Am|Bm",
        light="G|D/F#|Em7|Cmaj7|G/B|Am7|Dsus4|D| Em7|Bm7|Cmaj7|G/B|Am7|Em/G|Fmaj7|Dsus4 D D| G|D/F#|Em7|Cmaj7|G/B|Am7|Dsus4|D| Cmaj7|D/C|Bm7|Em7|Am7|G/B|Cadd9|D",
        theme="""D5:1 B4:.5 D5:.5 G5:1|F#5:1.5 E5:.5 D5:1|E5:1 B4:.5 E5:.5 G5:1|E5:2 B4:1|D5:1 B4:.5 D5:.5 B5:1|A5:1.5 G5:.5 E5:1|G5:1 A4:1 D5:1|E5:1 D5:2|
                 G5:2 F#5:1|D5:2 B4:1|E5:1 D5:1 B4:1|D5:3|C5:1 E5:1 A5:1|G5:2 E5:1|A5:1.5 G5:.5 E5:1|G5:1 F#5:2|
                 D5:1 B4:.5 D5:.5 G5:1|F#5:1 G5:.5 F#5:.5 D5:1|E5:1 G5:.5 E5:.5 B5:1|G5:2 E5:1|D5:1 G5:.5 A5:.5 B5:1|C6:1 B5:.5 A5:.5 E5:1|G5:1 A5:2|F#5:3|
                 E5:1 G5:1 B5:1|A5:2 F#5:1|D5:1 F#5:1 A5:1|G5:3|E5:1 C5:1 E5:1|D5:1 G5:2|G5:1 E5:1 D5:1|A4:3""",
        frag="""D5:1 B4:.5 D5:.5 G5:1|F#5:3|.|.|.|.|r:1 A4:1 D5:1|.|.|.|E5:1 D5:1 B4:1|.|.|.|.|.|D5:1 B4:.5 D5:1.5|.|.|.|D5:1 B4:.5 D5:.5 F#5:1|.|.|.|.|.|D5:1 F#5:2|.|.|.|r:1 E5:1 D5:1|A4:3""",
        ember="""D5:1 B4:.5 D5:.5 G5:1|F#5:1.5 E5:.5 D5:1|E5:1 B4:.5 E5:.5 G5:1|E5:3|.|.|G5:1 A4:1 D5:1|D5:3|.|D5:2 B4:1|E5:1 D5:1 B4:1|D5:3|.|G5:2 E5:1|.|.|
                 D5:1 B4:.5 D5:.5 G5:1|F#5:1 G5:.5 F#5:.5 D5:1|E5:1 G5:.5 E5:.5 B5:1|G5:3|.|.|G5:1 A5:2|F#5:3|.|.|D5:1 F#5:1 A5:1|G5:3|.|.|G5:1 E5:1 D5:1|A4:3"""),
    "san_francisco": dict(
        key="C# minor -> E major", bpm=56, beats=4, bars=24, phrase=16,
        dark="C#m|C#m/G#|F#m|F#m|C#m|G#m|F#m|B5| C#m|G#m|F#m|C#m/G#|F#m|C#m|F#m|B5| C#m|C#m/G#|F#m|F#m|C#m|G#m|F#m|B5",
        light="E|E/G#|Amaj7|Aadd9|C#m7|B|F#m7|Bsus4 B| C#m7|G#m7|Amaj9|E/G#|F#m9|C#m/E|Dmaj7|Bsus4 B| E|E/G#|Amaj7|Amaj9|C#m7|B|F#m7|Bsus4 B",
        theme="""E4:2 B4:2|G#4:3 F#4:1|E4:2 C#5:2|B4:3 A4:1|G#4:1 B4:1 E5:2|D#5:3 C#5:1|C#5:1 A4:1 F#4:2|E4:1 F#4:3|
                 G#5:2 F#5:1 E5:1|D#5:3 B4:1|C#5:1 E5:1 G#5:2|F#5:1 E5:3|A4:1 C#5:1 A5:2|G#5:2 E5:1 C#5:1|F#5:2 E5:1 C#5:1|E5:2 D#5:2|
                 E4:1 B4:1 E5:2|G#5:3 F#5:1|E5:2 A5:2|G#5:3 E5:1|B5:2 G#5:1 E5:1|F#5:3 D#5:1|C#5:1 E5:1 A4:2|E5:1 B4:3""",
        frag="""E4:2 B4:2|.|.|.|.|.|r:2 F#4:2|.|G#4:3 E4:1|D#4:4|.|.|.|.|r:2 C#4:2|.|E4:2 B4:2|G#4:4|.|.|.|.|.|r:2 F#4:2""",
        ember="""E4:2 B4:2|G#4:3 F#4:1|E4:4|.|G#4:1 B4:1 E5:2|D#5:4|.|r:1 F#4:3|.|D#5:3 B4:1|C#5:4|.|A4:1 C#5:1 A5:2|G#5:4|.|.|E4:2 B4:2|G#4:3 F#4:1|E4:2 C#5:2|B4:4|G#4:1 B4:1 E5:2|D#5:4|.|r:1 B4:3"""),
    "miami": dict(
        key="F minor -> Ab major", bpm=78, beats=4, bars=32, phrase=16,
        dark="Fm|Fm|Fm|Fm|Bbm|Bbm|Bbm|Eb5| Bbm|Eb5|Cm|Fm|Bbm|Bbm|Bbm|Eb5| Fm|Fm|Fm|Fm|Bbm|Bbm|Bbm|Eb5| Bbm|Eb5|Fm|Fm/C|Bbm|Bbm|Eb5|Cm",
        light="Abmaj7|Abmaj7|Fm9|Fm9|Dbmaj9|Dbmaj9|Bbm9|Eb7sus4| Dbmaj7|Eb/Db|Cm7|Fm7|Bbm7|Bbm9|Gbmaj7|Eb7sus4| Abmaj7|Abmaj7|Fm9|Fm9|Dbmaj9|Dbmaj9|Bbm9|Eb7sus4| Dbmaj9|Eb|Fm7|Ab/C|Dbmaj9|Bbm7|Eb7sus4|Eb",
        theme="""r:.5 C5:1 Eb5:.5 G5:1.5 F5:.5|Eb5:2.5 r:1.5|r:.5 C5:1 Eb5:.5 Ab5:1.5 G5:.5|Eb5:1.5 C5:2.5|r:.5 Db5:1 F5:.5 Ab5:1.5 G5:.5|F5:2.5 Eb5:.5 C5:1|Db5:1.5 C5:.5 Bb4:2|Ab4:1 Bb4:3|
                 Ab5:2.5 G5:.5 F5:1|G5:2.5 F5:.5 Eb5:1|Eb5:1.5 C5:.5 G4:2|Ab4:1 C5:1 Eb5:2|Db5:1.5 F5:.5 Ab5:2|F5:2.5 Eb5:.5 Db5:1|Bb4:1 Db5:1 F5:2|Eb5:3 r:1|
                 r:.5 C5:1 Eb5:.5 G5:1.5 Ab5:.5|Bb5:1.5 Ab5:.5 G5:1 Eb5:1|r:.5 C5:1 Eb5:.5 Ab5:1.5 Bb5:.5|C6:2 Ab5:1 G5:1|r:.5 Db5:1 F5:.5 Ab5:1.5 C6:.5|Ab5:2.5 F5:1.5|Db5:1.5 F5:.5 Bb5:2|Ab5:1 Bb5:3|
                 Ab5:3 F5:1|G5:3 Eb5:1|Ab5:1.5 G5:.5 Eb5:1 C5:1|Eb5:4|F5:1.5 Eb5:.5 C5:1 Ab4:1|Db5:2 F5:2|Eb5:1 Db5:1 Bb4:2|G4:1 Bb4:3""",
        frag="""r:.5 C5:1 Eb5:2.5|.|.|r:2 C5:2|.|.|r:2 Bb4:2|.|Ab4:4|.|.|.|.|F4:2.5 Eb4:.5 Db4:1|.|.|r:.5 C5:1 Eb5:.5 G5:2|Eb5:4|.|.|r:.5 Db5:3.5|.|.|.|.|.|Ab4:1.5 G4:.5 Eb4:2|.|.|.|r:2 Bb4:2|.""",
        ember="""r:.5 C5:1 Eb5:.5 G5:1.5 F5:.5|Eb5:4|r:.5 C5:1 Eb5:.5 Ab5:1.5 G5:.5|Eb5:1.5 C5:2.5|.|.|Db5:1.5 C5:.5 Bb4:2|.|Ab5:2.5 G5:.5 F5:1|G5:4|.|r:1 C5:1 Eb5:2|.|F5:2.5 Eb5:.5 Db5:1|.|.|
                 r:.5 C5:1 Eb5:.5 G5:1.5 F5:.5|Eb5:4|r:.5 C5:1 Eb5:.5 Ab5:1.5 G5:.5|Eb5:1.5 C5:2.5|r:.5 Db5:1 F5:.5 Ab5:2|F5:4|.|Ab4:1 Bb4:3|.|.|Ab5:1.5 G5:.5 Eb5:1 C5:1|Eb5:4|.|.|Eb5:1 Db5:1 Bb4:2|."""),
    "washington_dc": dict(
        key="G minor -> Bb major", bpm=61, beats=4, bars=24, phrase=16,
        dark="Gm Dm|Gm Gm|Gm/D Cm|Dm|Gm Dm/F|Cm Gm|Cm|F5| Gm|Dm|Gm|Gm/D|Cm|Gm/Bb|Cm|F5| Gm Dm|Gm Gm|Gm/D Cm|Dm|Gm Dm/F|Cm Gm|Cm|F5",
        light="Bb F/A|Gm Eb|Bb/D Eb|F|Gm Dm/F|Eb Bb/D|Cm7|Fsus4 F| Gm7|Dm7|Ebmaj7|Bb/D|Cm7|Gm/Bb|Abmaj7|Fsus4 F| Bb F/A|Gm Eb|Bb/D Eb|F|Gm Dm/F|Eb Bb/D|Cm7|Fsus4 F",
        theme="""Bb4:1 D5:1 C5:1 A4:1|Bb4:2 G4:2|F4:1 Bb4:1 Eb5:1 D5:1|C5:4|D5:1.5 Eb5:.5 F5:1 A4:1|G5:1 Eb5:1 D5:1 Bb4:1|C5:1.5 D5:.5 Eb5:1 G4:1|Bb4:2 A4:2|
                 D5:2 G5:2|F5:1.5 D5:.5 A4:2|Bb4:1 D5:1 G5:2|F5:3 D5:1|Eb5:1 D5:1 C5:2|Bb4:1 D5:1 G5:2|G5:1 Eb5:1 C5:2|Bb4:2 C5:2|
                 Bb4:1 D5:1 F5:1 C5:1|D5:1 G5:1 Bb5:2|F5:1 Bb5:1 G5:1 Eb5:1|F5:3 C5:1|D5:1.5 Eb5:.5 F5:1 A5:1|Bb5:1 G5:1 F5:1 D5:1|Eb5:1.5 D5:.5 C5:1 G4:1|Bb4:1 C5:3""",
        frag="""Bb4:1 D5:1 C5:2|.|.|r:2 A4:2|.|.|r:2 Eb5:1 G4:1|.|.|.|Bb4:1 D5:1 G4:2|.|.|.|r:2 C5:2|.|Bb4:1 D5:1 C5:1 A4:1|Bb4:2 G4:2|.|.|.|.|Eb4:1.5 D4:.5 C4:2|.""",
        ember="""Bb4:1 D5:1 C5:1 A4:1|Bb4:2 G4:2|F4:1 Bb4:1 Eb5:1 D5:1|A4:4|.|.|C5:1.5 D5:.5 Eb5:1 G4:1|.|D5:2 G5:2|F5:1.5 D5:.5 A4:2|.|.|Eb5:1 D5:1 C5:2|.|.|.|
                 Bb4:1 D5:1 C5:1 A4:1|Bb4:2 G4:2|F4:1 Bb4:1 Eb5:1 D5:1|C5:4|D5:1.5 Eb5:.5 F5:1 A5:1|Bb5:1 G5:1 D5:2|.|r:2 C5:2"""),
    "hong_kong": dict(
        key="B minor -> D major (pentatonic)", bpm=80, beats=4, bars=32, phrase=16,
        dark="Bm|F#m|Bm|F#m|Em|Bm/F#|Em|A5| Em|A5|F#m|Bm|Em|Bm|Em|A5| Bm|F#m|Bm|F#m|Em|Bm/F#|Em|A5| Em|A5|F#m|Bm|Em|Bm|Em|F#m",
        light="Dadd9|A/C#|Bm7|F#m7|Gmaj7|D/F#|Em7|Asus4| Gmaj7|A|F#m7|Bm7|Em9|Gmaj7|Cmaj7|A7sus4| Dadd9|A/C#|Bm7|F#m7|Gmaj7|D/F#|Em7|Asus4| Gmaj9|A/G|F#m7|Bm7|Gmaj7|D/F#|Em7|A",
        theme="""F#5:1.5 E5:.5 D5:1 B4:1|A4:.5 B4:.5 E5:3|D5:1.5 E5:.5 F#5:1 A5:1|F#5:.5 E5:.5 A4:3|B4:1.5 D5:.5 F#5:1 E5:1|D5:.5 E5:.5 A4:3|B4:1 D5:.5 E5:.5 G5:1 E5:1|E5:1 B4:.5 A4:2.5|
                 B5:2 A5:1 F#5:1|A5:1.5 F#5:.5 E5:2|F#5:1 A5:.5 F#5:.5 E5:1 C#5:1|B4:1 D5:1 F#5:2|G5:1 F#5:.5 E5:.5 B4:2|D5:1 F#5:1 B5:2|B5:1 G5:1 E5:2|D5:1 E5:3|
                 F#5:1 E5:.5 D5:.5 E5:1 F#5:1|A5:1 E5:3|D5:.5 E5:.5 F#5:1 A5:1 B5:1|A5:1 F#5:1 E5:2|B5:1.5 A5:.5 F#5:1 D5:1|A5:1 F#5:.5 E5:.5 D5:2|E5:1 G5:.5 E5:.5 B4:2|D5:.5 E5:.5 A4:3|
                 B4:1 D5:1 F#5:1 B5:1|A5:3 E5:1|F#5:1.5 E5:.5 C#5:1 A4:1|B4:1 D5:3|B4:.5 D5:.5 F#5:1 A5:2|F#5:1.5 E5:.5 D5:2|E5:1 D5:.5 B4:.5 G4:2|A4:4""",
        frag="""F#5:1.5 E5:.5 D5:2|.|.|r:2 A4:2|.|.|.|E4:1 B3:.5 A3:2.5|.|.|F#4:1 E4:3|.|.|.|B4:1 G4:1 E4:2|.|F#5:1.5 E5:.5 D5:1 B4:1|A4:4|.|.|.|D5:.5 E5:.5 A4:3|.|.|.|.|.|B4:4|.|F#4:1.5 E4:.5 D4:2|.|.""",
        ember="""F#5:1.5 E5:.5 D5:1 B4:1|A4:.5 B4:.5 E5:3|.|F#5:.5 E5:.5 A4:3|B4:1.5 D5:.5 F#5:1 E5:1|D5:4|.|.|B5:2 A5:1 F#5:1|A5:1.5 F#5:.5 E5:2|.|B4:1 D5:1 F#5:2|.|.|B5:1 G5:1 E5:2|.|
                 F#5:1.5 E5:.5 D5:1 B4:1|A4:.5 B4:.5 E5:3|D5:1.5 E5:.5 F#5:1 A5:1|F#5:.5 E5:.5 A4:3|.|A5:1 F#5:.5 E5:.5 D5:2|E5:1 G5:.5 E5:.5 B4:2|.|.|A5:3 E5:1|.|B4:1 D5:3|.|F#5:1.5 E5:.5 D5:2|.|A4:4"""),
    "title": dict(
        key="C minor, glimpse of C major", bpm=56, beats=4, bars=24, phrase=16,
        dark="Cm|Cm|Ab|Abmaj7|Fm|Cm/Eb|Gsus4|Gm| Ab|Eb/G|Fm7|Cm7|Abmaj7|Bb|Eb|Bb/D| Abmaj7|Eb/G|Fm7|Bbsus4 Bb|Cadd9|C|Fm/C|Gsus4",
        theme="""r:2 G4:1 C5:1|Eb5:3 D5:1|C5:3 G4:1|Bb4:1 C5:3|r:1 Ab4:1 C5:1 F5:1|Eb5:3 D5:1|C5:2 D5:2|Bb4:4|
                 Eb5:2 C5:1 Eb5:1|G5:3 F5:1|Eb5:1 F5:1 Ab5:2|G5:3 Eb5:1|C5:1 Eb5:1 C6:2|Bb5:2 F5:2|G5:3 Eb5:1|F5:4|
                 C5:1 Eb5:1 G5:2|Bb5:3 G5:1|Ab5:2 G5:1 F5:1|Eb5:2 D5:2|E5:4|r:2 G4:1 C5:1|Ab4:4|G4:4"""),
    "finale": dict(
        key="C minor -> C major -> Eb major", bpm=62, beats=4, bars=30, phrase=16,
        dark="""Ab|Eb/G|Fm7|Gsus4 G| Cadd9|G/B|Am7|Fmaj7|C/E|F|Dm7|Gsus4 G| Am7|Em7|Fmaj7|C/E|Dm7|Am/C|Bbmaj7|Bbsus4 Bb|
                Ebadd9|Bb/D|Cm7|Abmaj7|Eb/G Ab|Bbsus4 Bb|Abmaj7|Bbsus4|Eb|Ebadd9""",
        theme="""r:2 G4:1 C5:1|Eb5:3 D5:1|C5:3 Ab4:1|C5:2 B4:2|G4:1 C5:1 E5:2|D5:3 G4:1|C5:1 E5:1 G5:2|E5:3 C5:1|G4:1 C5:1 G5:2|A5:1.5 G5:.5 F5:2|F5:1 E5:1 D5:1 A4:1|C5:2 D5:2|
                 E5:2 C5:1 E5:1|G5:3 D5:1|C5:1 E5:1 A5:2|G5:3 E5:1|F5:1 A5:1 C6:2|A5:3 E5:1|D5:1 F5:1 A5:2|Eb5:2 F5:2|
                 Bb4:1 Eb5:1 G5:2|F5:3 Bb4:1|Eb5:1 G5:1 Bb5:2|G5:2 C6:2|Bb5:2 Ab5:2|G5:1 F5:3|r:1 Eb5:1 C5:1 Eb5:1|F5:2 Eb5:2|r:2 Bb4:1 Eb5:1|G5:4"""),
}
CITIES = ["portland", "los_angeles", "san_francisco", "miami", "washington_dc", "hong_kong"]


def parsed(name):
    s = dict(SCORES[name])
    for k in ("dark", "light"):
        if k in s:
            s[k] = chords(s[k], s["beats"])
            assert abs(s[k][-1][0] + s[k][-1][1] - s["bars"] * s["beats"]) < 1e-6, (name, k, "bar count")
    s.setdefault("light", s["dark"])
    for k in ("theme", "frag", "ember"):
        if k in s:
            s[k] = line(s[k], s["beats"], s["bars"])
    return s


if __name__ == "__main__":
    n = 0
    for c in SCORES:
        s = parsed(c)
        errs = lint(s["theme"], s["light"], f"{c} theme/light")
        for k in ("frag", "ember"):
            if k in s:
                errs += lint(s[k], s["dark"], f"{c} {k}/dark")
        if c in CITIES:
            # clash budget between the two harmonisations: semitones only as major-7th colour
            for d in s["dark"]:
                for l in s["light"]:
                    if l[0] < d[0] + d[1] and d[0] < l[0] + l[1]:
                        for p in set(d[2]) - set(l[2]):
                            if any((q - p) % 12 == 11 for q in l[2]):
                                errs.append(f"{c}: beat {d[0]} dark {d[4]} rubs light {l[4]}")
        n += len(errs)
        print(c, "ok" if not errs else "\n  ".join([""] + errs))
    raise SystemExit(n > 0)

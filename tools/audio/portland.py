"""The Portland score: title, four moods and the bridge between them. One theme, one room, one small group of players.

The theme climbs from the fifth over the root to the third (A D F) and sinks back. In the ruin it is only a memory in
D minor; it finds its second half in the ember, crosses to F major in the thaw, and stands in D major in the bloom.
Each piece is heard alone, so tempo, form and harmony are its own."""
import numpy as np
from dsp import SR, rng_for
from film import Piece, bowed, piano
import instruments as I
import theory as th

# ---- the theme, first in D minor
A1 = "r:2 A4:1 D5:1|F5:3 E5:1|D5:3 A4:1|C5:1 D5:3|r:1 Bb4:1 D5:1 G5:1|F5:3 E5:1|D5:2 E5:2|C5:4"
A2 = "r:2 A4:1 D5:1|F5:3 E5:1|D5:3 A4:1|C5:1 D5:3|r:1 Bb4:1 D5:1 G5:1|F5:3 D5:1|E5:1 F5:1 G5:2|E5:4"
A1_H = "Dm|Dm|Bb|Bbmaj7|Gm7|Dm/F|Asus4|Am"
A2_H = "Dm|Dm/F|Bb|Bbmaj7|Gm7|Bbmaj7|C|C"
B1 = "F5:2 D5:1 F5:1|A5:3 G5:1|F5:1 G5:1 Bb5:2|A5:3 F5:1|D5:1 F5:1 D6:2|C6:2 G5:2|A5:3 F5:1|G5:4"
B1_H = "Bb|F/A|Gm7|Dm7|Bbmaj7|C|F|C/E"
# the answering cello
A2_C = "F3:2 E3:2|D3:1 F3:1 A3:2|Bb3:2 F3:2|D3:1 F3:1 A3:2|Bb3:3 G3:1|F3:1 A3:1 D4:2|C4:2 G3:2|G3:1 E3:1 C3:2"
B1_C = "D3:2 F3:2|C3:1 F3:1 A3:2|Bb3:2 G3:2|F3:1 A3:1 D4:2|F3:2 D4:2|E4:2 C4:2|C4:1 A3:1 F3:2|G3:2 C3:2"
# in D major
J1 = "r:2 A4:1 D5:1|F#5:3 E5:1|D5:3 A4:1|B4:1 D5:3|r:1 B4:1 D5:1 G5:1|F#5:3 E5:1|D5:2 E5:2|C#5:3 A4:1"
J2 = "r:2 A4:1 D5:1|F#5:3 E5:1|D5:3 A4:1|B4:1 D5:3|r:1 B4:1 D5:1 G5:1|F#5:3 D5:1|E5:1 F#5:1 G5:2|E5:4"
J1_H = "D|D/F#|Bm7|G|Em7|D/F#|Asus4|A"
J2_H = "D|D/F#|Bm7|G|Em7|Bm|Em7|A"
JB = "F#5:2 D5:1 F#5:1|A5:3 G5:1|G5:1 A5:1 B5:2|A5:3 F#5:1|D5:1 F#5:1 D6:2|C#6:2 A5:2|A5:3 F#5:1|E5:4"
JB_H = "Gmaj7|D/F#|Em7|Bm7|G|A|D/F#|Asus4 A"
J1_C = "F#3:4|A3:2 D4:2|D4:2 B3:2|G3:1 B3:1 D4:2|B3:3 G3:1|A3:1 D4:1 F#4:2|D4:2 A3:2|E3:1 A3:1 C#4:2"
J2_C = "F#3:4|A3:2 D4:2|D4:2 B3:2|G3:1 B3:1 D4:2|B3:3 G3:1|D4:1 B3:1 F#3:2|G3:1 B3:1 E4:2|C#4:2 A3:2"
JB_C = "G3:1 B3:1 D4:2|D4:2 A3:2|G3:1 B3:1 E4:2|D4:2 B3:2|B3:1 D4:1 G4:2|E4:2 C#4:2|D4:1 A3:1 F#3:2|A3:2 C#4:2"


def j(*x):
    return "|".join(x)


def up(ev, n):
    return [(b, d, m + n) for b, d, m in ev]


def title():
    """The whole theme in the minor, a short view of D major, and the ruin again."""
    glimpse_h = "D|D/F#|G|Gm|Dm/A|Asus4"
    p = Piece("title", 40, [(1, 54), (5, 57), (13, 60), (21, 63), (28, 58), (29, 55), (35, 52), (41, 49)],
              j("D5|D5|Bb|Asus4", A1_H, A2_H, B1_H, glimpse_h, "Dm|Dm|Bb|Gm7|Dm/A|Asus4"),
              [1, 5, 9, 13, 17, 21, 25, 29, 33, 35, 39])
    p.stem("melody", "piano", -20.0, .34)
    p.play("melody", p.part(A1, 5), [(5, .40), (6, .50), (9, .42), (10, .52), (13, .36)])
    p.play("melody", p.part(A2, 13), [(13, .46), (18, .60), (21, .58)])
    p.play("melody", p.part(B1, 21), [(21, .56), (25, .74), (26, .72), (29, .42)])
    p.play("melody", p.part("r:2 A4:1 D5:1|F#5:4|r:1 B4:1 D5:1 G5:1|Bb5:2 A5:1 G5:1|F5:3 E5:1|D5:4", 29), [(29, .44), (30, .56), (32, .6), (35, .32)])
    p.play("melody", p.part("r:2 A4:1 D5:1|F5:4|r:2 D5:1 C5:1|Bb4:4|r:2 A4:1 D5:1|E5:4", 35), [(35, .34), (37, .36), (41, .24)])
    p.stem("hand", "piano", -26.0, .30)
    p.low("hand", [(1, 0, "D2 A2", 4), (2, 2, "D3", 2), (3, 0, "Bb1 F2", 4), (4, 0, "A1 E2", 4)], [(1, .42), (5, .36)])
    p.figure("hand", (5, 12), (3, 50, 65), ["1:b - 0 1", "1:b 0 2 -", "1:b - 1 0", "1:b 0 - -"], [(5, .34), (10, .42), (13, .34)])
    p.figure("hand", (13, 20), (3, 50, 66), [".5:b - 0 1 2 - 1 -", ".5:b - 1 2 0 - - -", ".5:b - 0 2 1 - 0 -", ".5:b 0 1 - 2 - - -"], [(13, .36), (18, .48), (21, .44)])
    p.figure("hand", (21, 28), (4, 50, 67), [".5:b 0 1 2 3 2 1 2", ".5:b 0 2 1 3 - 2 -", ".5:b 1 2 3 2 1 0 1", ".5:b 0 1 3 2 - 1 -"], [(21, .44), (25, .6), (27, .56), (29, .34)])
    p.figure("hand", (29, 34), (3, 52, 67), [".5:b - 0 - 1 - 2 -", ".5:b - 1 - 2 - - -"], [(29, .34), (32, .44), (35, .3)])
    p.figure("hand", (35, 40), (3, 50, 65), ["1:b - 1 -", "1:b - - -"], [(35, .3), (41, .2)])
    p.stem("ground", "basses", -28.0, .15)
    p.roots("ground", (1, 4), [(1, .0), (2, .5), (4, .5), (5, .1)], 36)
    p.roots("ground", (13, 34), [(13, .15), (19, .5), (21, .5), (25, .8), (28, .6), (29, .35), (33, .5), (35, .0)], 36, breaths=(21, 29))
    p.stem("cellos", "cellos", -23.5, .42)
    p.bow("cellos", "cellos", p.part(j(A2_C, B1_C), 13), [(13, .2), (15, .45), (18, .62), (21, .5), (25, .82), (27, .7), (29, .3)], breaths=(15, 17, 21, 25))
    p.bow("cellos", "cellos", p.part("F#3:2 D3:2|A3:4|B3:2 G3:2|Bb3:4|A3:4|E3:2 D3:2", 29), [(29, .3), (32, .6), (34, .4), (35, .0)], breaths=(31, 33))
    p.stem("violas", "violas", -26.5, .5)
    p.pad("violas", "violas", (17, 34), (3, 55, 70), [(17, .0), (19, .35), (21, .4), (25, .72), (28, .5), (30, .42), (32, .6), (34, .25), (35, .0)], breaths=(21, 25, 29, 33))
    p.stem("violins", "violins", -24.0, .5)
    p.bow("violins", "violins", p.part(B1, 21), [(21, .25), (23, .5), (25, .85), (26, .8), (28, .5), (29, .1)], breaths=(23, 25, 27))
    p.bow("violins", "violins", p.part("r:4|A4:2 D5:2|D5:4|D5:4|D5:4|E5:2 D5:2", 29), [(30, .1), (32, .5), (34, .25), (35, .0)])
    p.stem("air", "air", -36.0, .9)
    p.bow("air", "air", p.part("A5:4|A5:4", 2), [(2, 0), (3, .5), (4, 0)])
    p.bow("air", "air", p.part("A5:4|A5:4", 37), [(37, 0), (38, .5), (39, 0)])
    return p, -17.2, []


def ruin():
    """Mostly silence. A drone that comes and goes, and one hand that remembers three notes."""
    p = Piece("portland_0", 32, [(1, 50), (9, 52), (17, 50), (25, 51), (33, 46)],
              "D5|D5|Dm|Dm|Bb|Bb|D5|Am|Dm|Dm|D5|Gm|Dm/F|Bbmaj7|Asus4|Am|"
              "D5|Dm|Bb|Bb|Gm7|Dm/F|Asus4|Am|D5|Dm|Bb|Gm|Dm/A|Asus4|D5|D5",
              [1, 4, 7, 9, 11, 12, 15, 17, 19, 21, 25, 27, 29, 31])
    p.stem("melody", "piano", -21.0, .55)
    p.play("melody", p.part("r:4|r:2 A4:1 D5:1|F5:4|r:3 E5:1|D5:4|r:4|r:2 A4:1 D5:1|E5:4|r:2 C5:1 A4:1|D5:4|r:4|"
                            "r:1 Bb4:1 D5:1 G5:1|F5:3 E5:1|D5:4|r:2 E5:2|C5:4", 1),
           [(1, .34), (3, .42), (6, .3), (8, .38), (10, .3), (13, .5), (17, .28)], hold=1.0, spread=.02)
    p.play("melody", p.part("r:2 A5:2|r:4|r:2 F5:2|D5:4|r:4|r:2 D5:2|E5:4|r:4|r:2 A4:1 D5:1|F5:4|r:2 D5:1 C5:1|Bb4:4|r:4|r:2 A4:1 D5:1|E5:4|r:4", 17),
           [(17, .2), (20, .26), (25, .36), (27, .4), (29, .28), (31, .26)], hold=1.0, spread=.02)
    p.stem("low", "piano", -24.5, .4)
    p.low("low", [(1, 0, "D2", 4), (3, 0, "D2 A2", 4), (5, 0, "Bb1 F2", 4), (8, 0, "A1 E2", 4), (9, 2, "D3", 2), (10, 0, "D2", 4),
                  (12, 0, "G2 D3", 4), (13, 0, "F2", 4), (14, 0, "Bb1 F2", 4), (15, 0, "A1 E2", 4), (17, 0, "D2 A2", 4), (19, 0, "Bb1 F2", 4),
                  (21, 0, "G2", 4), (23, 0, "A1 E2", 4), (25, 0, "D2 A2", 4), (27, 0, "Bb1 F2", 4), (28, 0, "G2", 4), (30, 0, "A1 E2", 4), (31, 2, "D2", 4)],
          [(1, .4), (13, .52), (17, .42), (23, .46), (33, .3)])
    # the drone: a slow breath, never a wall
    p.stem("drone", "basses", -25.5, .25)
    for a, z in ((1, 5), (8, 13), (17, 22), (26, 31)):
        lv = [(a, 0), ((a + z) / 2, .55), (z, .45), (z + 1, 0)]
        p.bow("drone", "basses", [((a - 1) * 4, (z - a + 1) * 4, 38)], lv, att=3, rel=2.0, bright=-.06)
        p.bow("drone", "basses", [((a - 1) * 4, (z - a + 1) * 4, 26)], lv, att=3, rel=2.0, bright=-.08, vib=0)
    p.stem("cellos", "cellos", -25.0, .6)
    p.bow("cellos", "cellos", p.part("D3:4|C3:4", 5), [(5, 0), (6, .35), (7, 0)], bright=-.05)
    p.bow("cellos", "cellos", p.part("Bb2:4|A2:4|F3:4|E3:2 D3:2|C3:4", 12), [(12, 0), (14, .5), (16, .25), (17, 0)], bright=-.04)
    p.bow("cellos", "cellos", p.part("r:2 A2:1 D3:1|F3:3 E3:1|D3:3 A2:1|C3:1 D3:3|r:1 Bb2:1 D3:1 G3:1|F3:3 E3:1|D3:4|C3:4", 17),
          [(17, .2), (18, .5), (20, .35), (22, .7), (25, .0)], breaths=(19, 21))
    p.bow("cellos", "cellos", p.part("D3:4|D3:4|A2:4|A2:2 D3:2", 27), [(27, 0), (28, .32), (31, 0)], bright=-.05)
    p.stem("violas", "violas", -30.0, .8)
    p.pad("violas", "violas", (13, 16), (2, 53, 65), [(13, 0), (14.5, .4), (17, 0)], bright=-.05)
    p.pad("violas", "violas", (21, 24), (2, 53, 65), [(21, 0), (22.5, .5), (25, 0)], bright=-.05)
    p.stem("air", "air", -35.0, 1.0)
    for a in (6, 11, 25, 31):
        p.bow("air", "air", [((a - 1) * 4, 8, 81)], [(a, 0), (a + 1, .5), (a + 2, 0)])
    return p, -18.2, [("hs", 2600, -2.0)]


def ember():
    """A small left hand starts to walk. The second half of the theme is found, and with it the first major chord."""
    p = Piece("portland_1", 36, [(1, 56), (5, 58), (13, 60), (21, 63), (28, 60), (30, 57), (37, 53)],
              j("Dm|Bbmaj7|F/A|C", A1_H, A2_H, B1_H, "Dm|Bbmaj7|F/A|C|Dm|Bbmaj7|Gm7|Asus4"),
              [1, 3, 5, 9, 13, 17, 21, 25, 29, 31, 33, 35])
    p.stem("melody", "piano", -20.0, .36)
    p.play("melody", p.part(A1, 5), [(5, .40), (6, .50), (9, .42), (10, .52), (13, .38)])
    p.play("melody", p.part("r:2 A4:1 D5:1|F5:4|r:2 D5:1 A4:1|C5:1 D5:3|r:1 Bb4:1 D5:1 G5:1|F5:3 D5:1|E5:1 F5:1 G5:2|E5:4", 13), [(13, .4), (18, .54), (21, .5)])
    p.play("melody", p.part(B1, 21), [(21, .5), (25, .68), (27, .56), (29, .4)])
    p.play("melody", p.part("r:2 A4:1 D5:1|F5:4|r:2 C5:1 A4:1|G4:4|r:2 A4:1 D5:1|F5:3 E5:1|D5:4|r:2 E5:2", 29), [(29, .36), (30, .44), (33, .34), (37, .24)])
    p.stem("hand", "piano", -25.0, .3)
    p.figure("hand", (1, 4), (3, 50, 65), [".5:b - 0 - 1 - 2 -", ".5:b - 1 - 2 - 0 -"], [(1, .3), (3, .4), (5, .34)])
    p.figure("hand", (5, 12), (3, 50, 65), [".5:b - 0 - 1 - 2 -", ".5:b - 0 1 - 2 - -", ".5:b - 1 - 2 - 0 -", ".5:b - 0 - 1 - - -"], [(5, .33), (10, .42), (13, .33)])
    p.figure("hand", (13, 20), (3, 50, 66), [".5:b - 0 1 2 - 1 -", ".5:b 0 1 - 2 - 0 -", ".5:b - 1 2 0 - 1 -", ".5:b 0 2 - 1 - - -"], [(13, .35), (18, .46), (21, .4)])
    p.figure("hand", (21, 28), (4, 50, 67), [".5:b 0 1 2 3 - 2 1", ".5:b 0 2 1 3 - 1 -", ".5:b 1 2 3 2 - 1 0", ".5:b 0 1 3 2 - - -"], [(21, .4), (25, .54), (28, .46), (29, .34)])
    p.figure("hand", (29, 36), (3, 50, 65), [".5:b - 0 - 1 - 2 -", ".5:b - 1 - 2 - - -", ".5:b - 0 - 1 - - -", "1:b - 1 -"], [(29, .34), (37, .22)])
    p.stem("ground", "basses", -27.5, .15)
    p.roots("ground", (9, 32), [(9, 0), (12, .4), (13, .3), (20, .5), (25, .75), (29, .4), (33, .0)], 36, breaths=(13, 21, 29))
    p.stem("cellos", "cellos", -23.0, .42)
    p.bow("cellos", "cellos", p.part(j(A2_C, B1_C), 13), [(13, .15), (15, .42), (18, .58), (21, .48), (25, .8), (27, .68), (29, .25)], breaths=(15, 17, 21, 25))
    p.bow("cellos", "cellos", p.part("F3:4|F3:2 D3:2|C3:4|E3:4|F3:2 E3:2|D3:4|D3:4", 29), [(29, .25), (31, .4), (35, .15), (36, 0)], breaths=(31, 33))
    p.stem("violas", "violas", -26.0, .52)
    p.pad("violas", "violas", (17, 30), (3, 55, 70), [(17, 0), (19, .32), (21, .35), (25, .7), (28, .45), (31, 0)], breaths=(21, 25, 29))
    p.stem("violins", "violins", -26.0, .55)
    p.bow("violins", "violins", p.part("D5:4|C5:4|D5:2 F5:2|F5:4|F5:4|G5:2 E5:2|C5:4|C5:4", 21), [(21, 0), (23, .32), (25, .7), (27, .5), (29, 0)], breaths=(23, 25, 27))
    p.stem("air", "air", -37.0, .9)
    p.bow("air", "air", [(32 * 4, 8, 81)], [(33, 0), (34, .5), (35, 0)])
    return p, -17.7, [("hs", 3000, -.5)]


def thaw():
    """F major, in motion. The cellos own the theme, then hand it to the violins."""
    q1 = "r:2 C4:1 F4:1|A4:3 G4:1|F4:3 C4:1|D4:1 F4:3|r:1 D4:1 F4:1 Bb4:1|A4:3 G4:1|F4:2 G4:2|E4:4"
    q2 = "r:2 C5:1 F5:1|A5:3 G5:1|F5:3 C5:1|D5:1 F5:3|r:1 D5:1 F5:1 Bb5:1|A5:3 F5:1|G5:1 A5:1 Bb5:2|G5:4"
    q1h, q2h = "F|F/A|Dm7|Bb|Gm7|F/A|Csus4|C", "F|F/A|Dm7|Bb|Gm7|Dm7|Gm7|C"
    q2c = "A3:2 F3:2|C3:1 F3:1 A3:2|A3:2 F3:2|Bb3:2 D3:2|G3:3 Bb3:1|A3:2 D3:2|Bb3:2 G3:2|E3:2 G3:2"
    p = Piece("portland_2", 48, [(1, 74), (5, 76), (21, 79), (29, 74), (33, 77), (41, 80), (45, 74), (49, 70)],
              j("F|Bb/F|F|Bb/F", q1h, q2h, B1_H, "Dm7|Bbmaj7|F/A|C", q2h, "Bbmaj7|C|F/A|Bb", "F|Bb/F|F|Csus4"),
              [1, 3, 5, 9, 13, 17, 21, 25, 29, 31, 33, 37, 41, 45, 47])
    p.stem("hand", "piano", -23.0, .28)
    run = [".5:b 0 2 1 3 1 2 1", ".5:b 0 1 2 3 2 1 -", ".5:b 1 2 1 3 2 0 1", ".5:b 0 2 1 3 - 2 -"]
    p.figure("hand", (1, 4), (4, 53, 70), [".5:b - 0 1 2 - 1 -", ".5:b - 1 2 3 - 1 -"], [(1, .3), (4, .42), (5, .38)])
    p.figure("hand", (5, 20), (4, 53, 70), run, [(5, .36), (10, .46), (13, .4), (18, .52), (21, .46)])
    p.figure("hand", (21, 28), (4, 53, 70), run, [(21, .46), (25, .6), (28, .48), (29, .36)])
    p.figure("hand", (29, 32), (3, 53, 67), [".5:b - 0 - 1 - 2 -", ".5:b - 1 - 2 - - -"], [(29, .34), (33, .38)])
    p.figure("hand", (33, 44), (4, 53, 70), run, [(33, .42), (41, .62), (44, .5), (45, .42)])
    p.figure("hand", (45, 48), (4, 53, 70), [".5:b - 0 1 2 - 1 -", ".5:b - 1 2 0 - - -"], [(45, .38), (49, .24)])
    p.stem("melody", "piano", -21.0, .34)
    p.play("melody", p.part(q2, 13), [(13, .46), (18, .6), (21, .54)])
    p.play("melody", p.part("r:2 A4:1 D5:1|F5:3 D5:1|C5:4|r:2 G4:1 C5:1", 29), [(29, .4), (30, .48), (33, .4)])
    p.play("melody", p.part("D5:1 F5:1 D6:2|C6:2 G5:2|A5:3 F5:1|D5:4|r:2 C5:1 F5:1|D5:4|r:2 C5:1 A4:1|G4:4", 41), [(41, .62), (43, .54), (45, .42), (49, .26)])
    p.stem("cellos", "cellos", -20.5, .4)
    p.bow("cellos", "cellos", p.part(q1, 5), [(5, .35), (6, .6), (8, .45), (10, .75), (12, .5), (13, .3)], breaths=(7, 9, 11))
    p.bow("cellos", "cellos", p.part(j(q2c, B1_C), 13), [(13, .25), (18, .42), (21, .4), (25, .65), (29, .2)], breaths=(15, 17, 21, 25))
    p.bow("cellos", "cellos", p.part("F3:4|D3:4|F3:2 A3:2|G3:4", 29), [(29, .2), (31, .4), (33, .3)])
    p.bow("cellos", "cellos", p.part(j(q2c, "D3:1 F3:1 D4:2|G3:2 E3:2|A3:2 F3:2|F3:4"), 33), [(33, .3), (38, .5), (41, .65), (44, .35), (45, 0)], breaths=(35, 37, 41, 43))
    p.stem("ground", "basses", -25.5, .15)
    p.roots("ground", (9, 28), [(9, 0), (11, .4), (13, .4), (21, .5), (25, .75), (28, .45), (29, 0)], 36, breaths=(13, 21))
    p.roots("ground", (33, 48), [(33, .3), (37, .5), (42, .75), (45, .4), (49, 0)], 36, breaths=(41, 45))
    p.stem("violas", "violas", -26.0, .5)
    p.pad("violas", "violas", (13, 28), (3, 55, 69), [(13, 0), (16, .4), (21, .38), (25, .7), (28, .4), (29, 0)], breaths=(17, 21, 25))
    p.pad("violas", "violas", (33, 46), (3, 55, 69), [(33, .15), (37, .45), (42, .75), (45, .3), (47, 0)], breaths=(37, 41, 45))
    p.stem("violins", "violins", -22.5, .5)
    p.bow("violins", "violins", p.part(B1, 21), [(21, .3), (23, .5), (25, .82), (27, .6), (29, .15)], breaths=(23, 25, 27))
    p.bow("violins", "violins", p.part(j(q2, "D5:1 F5:1 D6:2|C6:2 G5:2|A5:3 F5:1|D5:4"), 33), [(33, .3), (38, .6), (41, .72), (42, .85), (45, .1)], breaths=(35, 37, 39, 41, 43))
    p.stem("harp", "harp", -28.0, .5)
    p.figure("harp", (17, 28), (4, 60, 77), [".5:- - 0 - 2 - 3 -", ".5:- - 1 - 3 - - -", ".5:- - 0 - 1 - 3 -", ".5:- - 2 - 3 - 4 -"], [(17, .35), (25, .6), (29, .4)], bass=48, inst=I.harp)
    p.figure("harp", (37, 44), (4, 60, 77), [".5:- - 0 - 2 - 3 -", ".5:- - 1 - 3 - 4 -"], [(37, .4), (42, .6), (45, .35)], bass=48, inst=I.harp)
    return p, -17.2, []


def bloom():
    """D major. The same players, all of them now, and the theme whole. It stands up; it does not shout."""
    p = Piece("portland_3", 52, [(1, 76), (5, 78), (13, 80), (21, 84), (28, 80), (29, 72), (37, 82), (45, 85), (49, 78), (53, 72)],
              j("D|G/D|D|G/D", J1_H, J2_H, JB_H, "Bm7|G|D/F#|A|Bm7|Em7|G|Asus4 A", J2_H, "G|A|D/F#|G", "D|G/D|D|Asus4"),
              [1, 3, 5, 9, 13, 17, 21, 25, 29, 33, 37, 41, 45, 49, 51])
    p.stem("melody", "piano", -21.0, .34)
    p.play("melody", p.part(J1, 5), [(5, .46), (6, .56), (9, .5), (10, .6), (13, .5)])
    p.play("melody", p.part(J2, 13), [(13, .5), (18, .62), (21, .6)])
    p.play("melody", p.part("r:2 F#5:1 D5:1|B4:4|r:2 A4:1 D5:1|C#5:4|r:2 F#5:1 A5:1|G5:3 E5:1|D5:4|r:2 A4:1 C#5:1", 29), [(29, .4), (33, .46), (34, .54), (37, .42)])
    p.play("melody", p.part(j(J2, "D5:1 F#5:1 D6:2|C#6:2 A5:2|A5:3 F#5:1|D5:4"), 37), [(37, .56), (42, .7), (46, .8), (49, .5)])
    p.play("melody", p.part("r:2 A4:1 D5:1|B4:4|r:2 A4:1 F#4:1|E4:4", 49), [(49, .46), (53, .28)])
    p.stem("hand", "piano", -24.0, .28)
    run = [".5:b 0 2 1 3 1 2 1", ".5:b 0 1 2 3 2 1 2", ".5:b 1 2 1 3 2 0 1", ".5:b 0 2 1 3 2 1 -"]
    p.figure("hand", (1, 4), (4, 54, 71), [".5:b - 0 1 2 - 3 -", ".5:b - 1 2 3 - 1 -"], [(1, .36), (4, .46), (5, .4)])
    p.figure("hand", (5, 20), (4, 54, 71), run, [(5, .4), (10, .5), (13, .44), (18, .56), (21, .52)])
    p.figure("hand", (21, 28), (4, 54, 71), run, [(21, .54), (25, .7), (28, .55), (29, .36)])
    p.figure("hand", (29, 36), (3, 54, 69), ["1:b 0 1 2", "1:b - 1 -", "1:b 0 2 1", "1:b - 2 -"], [(29, .34), (34, .44), (37, .44)])
    p.figure("hand", (37, 48), (4, 54, 71), run, [(37, .5), (45, .72), (48, .55), (49, .44)])
    p.figure("hand", (49, 52), (4, 54, 71), [".5:b - 0 1 2 - 3 -", ".5:b - 1 2 0 - - -"], [(49, .4), (53, .26)])
    p.stem("violins", "violins", -20.8, .5)
    p.bow("violins", "violins", p.part(j(J2, JB), 13), [(13, .3), (15, .5), (18, .7), (21, .6), (25, .92), (27, .75), (29, .2)], breaths=(15, 17, 19, 21, 23, 25, 27))
    p.bow("violins", "violins", p.part("r:4|D5:4|D5:4|E5:4|D5:2 F#5:2|G5:3 E5:1|D5:4|D5:2 C#5:2", 29), [(30, .1), (34, .5), (36, .3), (37, .3)], breaths=(33, 35))
    p.bow("violins", "violins", p.part(j(J2, "D5:1 F#5:1 D6:2|C#6:2 A5:2|A5:3 F#5:1|D5:4"), 37), [(37, .45), (42, .75), (46, .95), (48, .6), (49, .1)], breaths=(39, 41, 43, 45, 47))
    p.stem("tenor", "violas", -25.0, .5)      # the theme an octave down, under the last statement
    p.bow("tenor", "violas", up(p.part(j(J2, "D5:1 F#5:1 D6:2|C#6:2 A5:2|A5:3 F#5:1|D5:4"), 37), -12), [(37, .4), (42, .7), (46, .9), (49, .1)], breaths=(39, 41, 43, 45, 47))
    p.stem("violas", "violas", -25.5, .5)
    p.pad("violas", "violas", (9, 48), (3, 57, 71), [(9, 0), (12, .4), (13, .35), (18, .5), (25, .75), (28, .5), (29, .3), (34, .5), (37, .4), (46, .8), (48, .4), (49, 0)], breaths=(13, 17, 21, 25, 29, 33, 37, 41, 45))
    p.stem("cellos", "cellos", -22.5, .42)
    p.bow("cellos", "cellos", p.part(j(J1_C, J2_C, JB_C), 5), [(5, .15), (10, .5), (13, .4), (18, .6), (25, .82), (28, .5), (29, .25)], breaths=(7, 9, 13, 17, 21, 25))
    p.bow("cellos", "cellos", p.part(j("D3:2 F#3:2|G3:4|F#3:2 A3:2|C#4:2 E3:2|D3:2 B3:2|B3:2 G3:2|B3:2 D4:2|D4:2 C#4:2", J2_C, "B3:1 D4:1 G4:2|E4:2 C#4:2|D4:1 A3:1 F#3:2|G3:4"), 29),
          [(29, .3), (34, .58), (37, .4), (42, .65), (46, .85), (48, .4), (49, 0)], breaths=(31, 33, 37, 41, 45))
    p.stem("ground", "basses", -24.5, .15)
    p.roots("ground", (5, 52), [(5, 0), (9, .4), (18, .55), (25, .8), (28, .5), (29, .3), (37, .5), (46, .85), (49, .4), (53, 0)], 36, breaths=(13, 21, 29, 37, 45))
    p.stem("harp", "harp", -26.0, .5)
    p.figure("harp", (13, 28), (4, 62, 79), [".5:- - 0 - 2 - 3 -", ".5:- - 1 - 3 - 4 -", ".5:- - 0 - 1 - 3 -", ".5:- - 2 - 3 - 5 -"], [(13, .35), (25, .65), (29, .4)], bass=50, inst=I.harp)
    p.figure("harp", (37, 48), (4, 62, 79), [".5:- 0 1 2 3 - 4 -", ".5:- 0 2 3 4 - 3 -"], [(37, .4), (46, .7), (49, .4)], bass=50, inst=I.harp)
    p.stem("drum", "drum", -29.0, .5)
    soft = lambda m, v, d, r: np.stack([I.drum(v, r, round(float(I.mtof(m)), 1), tau=.6)] * 2)
    beat = [((b - 1) * 4 + o, 1, 38 if o == 0 else 33, a) for b in list(range(21, 28)) + list(range(41, 48)) for o, a in (((0, 1),) if b % 2 else ((0, .8), (3, .5)))]
    p.play("drum", beat, [(21, .3), (25, .6), (28, .4), (41, .35), (46, .7), (48, .5)], soft)
    return p, -16.9, [("hs", 3500, .8)]


def bridge():
    """Seven seconds of open D, A and E, which belong to every mood: a breath in, one far piano note, and gone."""
    n = int(7.5 * SR)
    r = rng_for("bridge")
    s = np.zeros((2, n + 6 * SR), np.float32)     # room for tails, cut below
    dyn = lambda t: np.interp(t, [0, .3, 3.1, 4.2, 6.2], [0, .08, .72, .5, 0])
    for sec, m, t0 in (("cellos", 38, .1), ("cellos", 45, .2), ("violas", 57, .6), ("violas", 62, .5), ("violins", 69, 1.0), ("violins", 74, 1.3), ("violins", 76, 1.9)):
        bowed(s, [(t0, 5.4, m, {38: .7, 45: .6}.get(m, 1.0))], sec, r, dyn, att=1.4, rel=.5)
    x = piano(81, .3, 3, r)
    s[:, int(3.3 * SR):][:, :x.shape[1]] += .5 * x[:, :s.shape[1] - int(3.3 * SR)]
    return s[:, :n]


PIECES = {"title": title, "portland_0": ruin, "portland_1": ember, "portland_2": thaw, "portland_3": bloom}


def lint(p):
    """Semitones and minor ninths held together for a beat or more, and long notes outside their chord."""
    out, ev = [], p.events
    for i, (s1, b1, d1, m1) in enumerate(ev):
        for s2, b2, d2, m2 in ev[:i]:
            if abs(m1 - m2) in (1, 13, 25) and min(b1 + d1, b2 + d2) - max(b1, b2) >= 1:
                out.append(f"bar {int(max(b1, b2) // 4) + 1}: {s1} {m1} rubs {s2} {m2}")
        if d1 >= 3 and s1 not in ("air", "drone") and m1 % 12 not in th.at(p.ch, b1)[2]:
            out.append(f"bar {int(b1 // 4) + 1}: {s1} {m1} is not in {th.at(p.ch, b1)[4]}")
    return out


if __name__ == "__main__":
    import film
    film.SCORE_ONLY = True
    for name, f in PIECES.items():
        p = f()[0]
        print(f"{name}: {p.bars} bars, {p.n / SR:.1f} s, {len(p.events)} notes", *lint(p), sep="\n  ")

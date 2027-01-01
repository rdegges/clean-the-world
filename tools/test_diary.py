import unittest
from diary import summarize


def event(kind, detail="", actor="", value=0, play=0):
    return dict(event=kind, detail=detail, actor=actor, value=value, play=play, cores=1)


class DiaryTest(unittest.TestCase):
    def test_players_and_incomplete_sessions(self):
        result = summarize([
            event("start", "test"), event("enter", "a", "0", play=1),
            event("enter", "b", "1", play=3), event("first_hit", "a", "0", play=4),
            event("first_hit", "b", "1", play=8), event("attempt", "bell"),
            event("attempt", "pipe"), event("complete", "bell"),
            event("discovery", "a"), event("discovery", "a"),
        ])
        self.assertEqual(result["median_hit_s"], 4)
        self.assertEqual(result["unfinished_attempts"], ["pipe"])
        self.assertEqual(result["discoveries"], 1)
        self.assertFalse(result["complete"])

    def test_short_drives_and_transfers(self):
        rows = [event("start", "test")]
        for distance, loaded in [(20, False), (80, True), (60, False)]:
            rows.extend([event("board"), event("empty", actor="machine", value=distance)])
            if loaded:
                rows.append(event("load", actor="machine", value=1))
            rows.append(event("park"))
        result = summarize(rows + [event("stop")])
        self.assertEqual(result["empty_trips"], 1)
        self.assertEqual(result["totals"]["empty/machine"], 160)
        self.assertTrue(result["complete"])


if __name__ == "__main__":
    unittest.main()

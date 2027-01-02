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

    def test_opening(self):
        result = summarize([event("start"), event("break", actor="1", play=8),
                            event("break", actor="0", play=12), event("fountain", play=75),
                            event("discovery", "waterfront/0/40", play=200), event("stop")])
        self.assertEqual(result["first_s"], {"break": 8, "fountain": 75, "waterfront/0/40": 200})

    def test_checkpoint(self):
        restored = dict(event("restore", play=60), earned=38, watts=30, chips=1, districts=1, shift=1)
        result = summarize([event("start"), event("skill_watts", "d_pow", "player", 8), restored])
        self.assertEqual(result["checkpoints"][0]["skill_spend"], 8)
        self.assertEqual(result["checkpoints"][0]["watts"], 30)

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

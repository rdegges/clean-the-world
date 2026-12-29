"""Check the Forward+ specialization against the pinned editor's real shader."""
import shutil
import tempfile
import unittest
import zlib
from pathlib import Path

from lighting import SHADERS, build, forward


class ForwardTest(unittest.TestCase):
    def test_cluster_selection(self):
        engine = Path(shutil.which("godot"))
        data = engine.read_bytes()
        start = data.index(bytes.fromhex(SHADERS["Forward+"][0]))
        source = zlib.decompress(data[start:start + 65536])[:-1].decode()
        with tempfile.TemporaryDirectory() as folder:
            game = Path(folder)
            build(engine, game / "runtime")
            self.assertEqual(forward(source, game), source)
            (game / "project.godot").touch()
            fast = forward(source, game)
            self.assertEqual(source.split("\0")[0], fast.split("\0")[0])
            self.assertNotIn("cluster_get_item_range(cluster_reflection", fast)
            for kind in ("omni", "spot", "area", "decal"):
                self.assertIn("cluster_get_item_range(cluster_" + kind, fast)

            scene = game / "world.tscn"
            scene.write_text('[node name="Room" type="ReflectionProbe"]')
            self.assertEqual(forward(source, game), source)
            scene.unlink()
            script = game / "spawn.gd"
            script.write_text("var probe = RenderingServer.reflection_probe_create()")
            self.assertEqual(forward(source, game), source)
            script.unlink()
            (game / "unknown.scn").touch()
            self.assertEqual(forward(source, game), source)


if __name__ == "__main__":
    unittest.main()

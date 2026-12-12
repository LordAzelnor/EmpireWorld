import importlib.util
import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


script = Path(__file__).resolve().parents[1] / "deploy/staging/auto-update.py"
spec = importlib.util.spec_from_file_location("staging_update", script)
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class PublishedWebTest(unittest.TestCase):
    route = "/jeu/abcdef/"
    html = b'<canvas></canvas><script>new Engine({"executable":"index"})</script>'

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        web = patch.object(staging, "WEB", root)
        web.start()
        self.addCleanup(web.stop)
        self.index = root / self.route.strip("/") / "index.html"
        self.index.parent.mkdir(parents=True)
        self.index.write_bytes(self.html)

    def response(self, body, route=None, cache="no-store"):
        response = io.BytesIO(body)
        response.geturl = lambda: staging.ORIGIN + (route or self.route)
        response.headers = {"Cache-Control": cache}
        return response

    def test_both_entry_points_serve_export(self):
        with patch.object(staging, "urlopen", side_effect=[self.response(self.html) for _ in range(2)]) as get:
            self.assertTrue(staging.web_ready(self.route))
            self.assertEqual([call.args[0] for call in get.call_args_list],
                             [staging.ORIGIN + "/", staging.ORIGIN + "/jeu/0/index.html"])

    def test_stale_content_wrong_redirect_and_cache_are_rejected(self):
        for invalid in [self.response(self.html + b"!"), self.response(self.html, "/jeu/old/"),
                        self.response(self.html, cache="public")]:
            with self.subTest(response=invalid):
                with patch.object(staging, "urlopen", side_effect=[self.response(self.html), invalid]):
                    self.assertFalse(staging.web_ready(self.route))

    def test_empty_or_unexported_page_is_rejected(self):
        for body in [b"", b"<script>new Engine($GODOT_CONFIG)</script>"]:
            with self.subTest(body=body):
                self.index.write_bytes(body)
                self.assertFalse(staging.web_ready(self.route))


if __name__ == "__main__":
    unittest.main()
